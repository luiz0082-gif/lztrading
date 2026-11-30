"""Confere a telemetria de um teste do VectraB3 contra as regras do codigo (teste FUNCIONAL, nao de lucro).
Uso: python check_vb3.py <pasta out/LABEL>"""
import csv, glob, json, os, sys
from collections import Counter, defaultdict
from datetime import datetime

def rows(path):
    with open(path, encoding='latin-1', newline='') as f:
        return list(csv.DictReader(f))

def ts(s):
    return datetime.strptime(s[:23], '%Y.%m.%d %H:%M:%S.%f')

def ladder_lots(levels=10, start=1, cap=100):
    out, v = [], start
    for _ in range(levels):
        if v > cap: break
        out.append(v); v = v + 1 if v < 10 else (v + 5 if v < 60 else v + 10)
    return out

def check(od):
    run = json.load(open(os.path.join(od, 'run.json')))
    files = lambda n: sorted(glob.glob(os.path.join(od, 'telemetry', '**', n), recursive=True))
    tr = [r for f in files('trades.csv') for r in rows(f)]
    ev = [r for f in files('events.csv') for r in rows(f)]
    sg = [r for f in files('signals.csv') for r in rows(f)]
    pr = {r['key']: r['value'] for f in files('params.csv') for r in rows(f)}
    ac = [r for f in files('account.csv') for r in rows(f)]
    I = run['intended']; rep = run['report'] or {}
    fails, notes = [], []
    print('=' * 100); print('TESTE', run['test']['label'], '| sessoes CSV:', len(files('events.csv')), '| relatorio:', 'ok' if rep else 'AUSENTE')

    # 1. parametros efetivos = preset
    m = {'03.impulse_pts': 'InpImpulsePts', '03.window_ms': 'InpWindowMs', '03.cooldown_ms': 'InpCooldownMs', '03.cooldown_win_ms': 'InpCooldownWinMs',
         '03.max_trades_candle': 'InpMaxTradesPerCandle', '09.tp_pts': 'InpTPPoints', '10.trail_arm': 'InpTrailArmPts', '10.trail_dist': 'InpTrailDistPts',
         '10.trail_pct': 'InpTrailPctPeak', '07.ladder_levels': 'InpLadderLevels', '11.stop_money': 'InpDailyStopMoney', '09.hold_profit_sec': 'InpHoldProfitSec'}
    bad = [(k, pr.get(k), I[v]) for k, v in m.items() if k not in pr or abs(float(pr[k]) - float(I[v])) > 1e-9]
    if pr.get('07.ladder_mode') != 'LAD_ON_WIN': bad.append(('07.ladder_mode', pr.get('07.ladder_mode'), 'LAD_ON_WIN'))
    if pr.get('08.use_sl') != '0': bad.append(('08.use_sl', pr.get('08.use_sl'), '0'))
    (fails if bad else notes).append('PARAMETROS: ' + ('DIVERGEM ' + str(bad) if bad else 'iguais ao preset (%d conferidos); simbolo %s, TP servidor efetivo=%s' % (len(m) + 2, pr.get('symbol'), pr.get('06.server_tp_effective'))))

    # 2. contagem: CSV x relatorio
    n_rep = rep.get('trades')
    (notes if n_rep == len(tr) else fails).append('OPERACOES: trades.csv %d x relatorio %s' % (len(tr), n_rep))
    if not tr:
        fails.append('NENHUMA OPERACAO'); return fails, notes
    net = sum(float(r['net']) for r in tr)
    notes.append('LIQUIDO trades.csv %+.2f x relatorio %+.2f' % (net, rep.get('net', float('nan'))))

    # 3. motivos de saida e regras de cada saida
    rc = Counter(r['exit_reason'] for r in tr)
    notes.append('MOTIVOS: ' + ', '.join('%s %d' % kv for kv in rc.most_common()))
    tp = float(I['InpTPPoints'])
    v_tp = [r for r in tr if r['exit_reason'] == 'TP_POINTS' and float(r['pts']) < tp - 25]
    v_tr = [r for r in tr if r['exit_reason'] == 'TRAILING' and float(r['net']) <= 0]
    v_tm = [r for r in tr if r['exit_reason'] == 'TEMPO_LUCRO' and (int(r['hold_ms']) < 120000 or float(r['net']) < 0)]
    neg = Counter(r['exit_reason'] for r in tr if float(r['net']) < 0)
    for nm, v in (('TP_POINTS abaixo de TP-25 pts', v_tp), ('TRAILING com liquido <= 0', v_tr), ('TEMPO_LUCRO antes de 120 s ou negativo', v_tm)):
        (fails if v else notes).append('%s: %d' % (nm, len(v)) + ('' if not v else ' ex.: ' + str([(x['open_time'], x['pts'], x['net']) for x in v[:3]])))
    neg_ok = {'FIM_DIA', 'LIMITE_DIARIO'}
    bad_neg = {k: c for k, c in neg.items() if k not in neg_ok}
    (fails if bad_neg else notes).append('SAIDAS NEGATIVAS por motivo: %s (permitidas so FIM_DIA/LIMITE_DIARIO; trailing/tempo podem sair ~0 por latencia)' % dict(neg))

    # 4. horarios: entradas 09:05-17:25, nada aberto depois das 17:30
    late_in = [r for r in tr if not ('09:05' <= r['open_time'][11:16] < '17:25')]
    late_out = [r for r in tr if r['close_time'][11:19] > '17:31:00']
    (fails if late_in else notes).append('ENTRADAS fora de 09:05-17:25: %d' % len(late_in))
    (fails if late_out else notes).append('FECHAMENTOS depois de 17:31: %d' % len(late_out) + ('' if not late_out else ' ' + str([(x['close_time'], x['exit_reason']) for x in late_out[:3]])))
    eod = [r for r in tr if r['exit_reason'] == 'FIM_DIA']
    notes.append('FIM_DIA: %d (horarios %s)' % (len(eod), sorted({r['close_time'][11:16] for r in eod})))

    # 5. escada ON_WIN: volume = nivel; sequencia por dia (lucro sobe, perda volta a 1, novo dia volta a 1)
    lad = ladder_lots(int(I['InpLadderLevels']), int(I['InpLotStart']), int(I['InpLadderMaxLots']))
    prim = sorted([r for r in tr if r['is_add'] == '0'], key=lambda r: r['open_time'])
    v_vol = [r for r in prim if float(r['volume']) != lad[int(r['lad_level']) - 1]]
    v_seq = []
    for a, b in zip(prim, prim[1:]):
        if a['open_time'][:10] != b['open_time'][:10]:
            exp = 1
        else:
            la, na = int(a['lad_level']), float(a['net'])
            exp = (la + 1 if la < len(lad) else 1) if na > 0 else (1 if na < 0 else la)
        if int(b['lad_level']) != exp: v_seq.append((b['open_time'], a['lad_level'], a['net'], b['lad_level'], exp))
    (fails if v_vol else notes).append('ESCADA volume = nivel: %d divergencias' % len(v_vol))
    (fails if v_seq else notes).append('ESCADA sequencia ON_WIN: %d divergencias' % len(v_seq) + ('' if not v_seq else ' ex.: ' + str(v_seq[:3])))
    notes.append('ESCADA uso por nivel: ' + str(sorted(Counter(int(r['lad_level']) for r in prim).items())))

    # 6. uma posicao por vez, cooldown e limite por vela
    over, cd = 0, []
    for a, b in zip(prim, prim[1:]):
        if ts(b['open_time']) < ts(a['close_time']): over += 1
        gap = (ts(b['open_time']) - ts(a['close_time'])).total_seconds() * 1000
        need = int(I['InpCooldownWinMs']) if float(a['net']) > 0 else int(I['InpCooldownMs'])
        if 0 <= gap < need - 5: cd.append((b['open_time'], round(gap), need))
    (fails if over else notes).append('POSICOES sobrepostas (piramide desligada): %d' % over)
    (fails if cd else notes).append('COOLDOWN violado: %d' % len(cd) + ('' if not cd else ' ex.: ' + str(cd[:3])))
    pc = Counter(r['open_time'][:16] for r in tr)
    mx = max(pc.values())
    (fails if mx > int(I['InpMaxTradesPerCandle']) else notes).append('MAX entradas numa vela M1: %d (limite %s)' % (mx, I['InpMaxTradesPerCandle']))

    # 7. eventos
    lv = Counter(r['level'] for r in ev); codes = Counter(r['code'] for r in ev if r['level'] in ('ERROR', 'WARN'))
    notes.append('EVENTOS: %s | WARN/ERROR: %s' % (dict(lv), dict(codes)))
    errs = [r for r in ev if r['level'] == 'ERROR']
    if errs: fails.append('ERROS: %d ex.: %s' % (len(errs), [(e['code'], e['msg'][:90]) for e in errs[:3]]))
    lu = Counter(r['code'] for r in ev if r['code'].startswith('LADDER') or r['code'].startswith('DAILY') or r['code'] == 'NEW_DAY')
    notes.append('EVENTOS escada/dia: %s' % dict(lu))

    # 8. sinais e conta
    sc = Counter((r['action'], r['reason']) for r in sg)
    notes.append('SINAIS: ' + ', '.join('%s/%s %d' % (a, b, c) for (a, b), c in sc.most_common(8)))
    (notes if ac else fails).append('ACCOUNT.CSV linhas: %d' % len(ac))

    # 9. resumo de desempenho (so informativo)
    days = defaultdict(float)
    for r in tr: days[r['close_time'][:10]] += float(r['net'])
    wt = min(tr, key=lambda r: float(r['net']))
    notes.append('DIAS: %d, positivos %d, pior %+.0f, melhor %+.0f | pior trade %+.0f (%s ctr, %s, MAE %s pts, %s s) | maior hold %.0f s' % (
        len(days), sum(v > 0 for v in days.values()), min(days.values()), max(days.values()), float(wt['net']), wt['volume'], wt['exit_reason'],
        wt['mae_pts'], int(wt['hold_ms']) / 1000, max(int(r['hold_ms']) for r in tr) / 1000))
    notes.append('POR DIA: ' + ' '.join('%s %+.0f' % (k[5:], v) for k, v in sorted(days.items())))
    return fails, notes

if __name__ == '__main__':
    for od in sys.argv[1:]:
        f, n = check(od)
        for x in n: print('  ok  ', x)
        for x in f: print('  FALHA', x)
        print('  RESULTADO FUNCIONAL:', 'SEM FALHAS' if not f else '%d FALHA(S)' % len(f))
