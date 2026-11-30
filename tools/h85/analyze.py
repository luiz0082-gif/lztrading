"""Analise da telemetria do WIN_Horarios85 (schema H85-2): saidas, recuo/piso, por horario e simulacao de stop pelo MAE.
Uso: python analyze.py <pasta com CSVs> [R$ por ponto por contrato, padrao 0.20]
Stop simulado: operacao cujo MAE <= -X teria saido em -X (sem slippage); as demais ficam iguais.
Exato quanto ao caminho (o MAE foi medido com a posicao aberta), mas ignora salto alem do stop."""
import collections, glob, os, re, sys

def load(folder):
    rows = []
    for f in sorted(glob.glob(os.path.join(folder, '**', '*.csv'), recursive=True)):
        for l in open(f, encoding='latin1'):
            if l.startswith('H85-'): rows.append(l.rstrip('\r\n').split(';'))
    return rows

def main(folder, rpp=0.20):
    rows = load(folder)
    ex = [r for r in rows if r[2] == 'EXIT_CONFIRMED']
    if not ex: print('sem saidas'); return
    pts = lambda r: float(r[10])
    print('operacoes', len(ex), '| pts', sum(map(pts, ex)), '| R$ %.0f' % sum(float(r[11]) for r in ex),
          '| dias', len({r[1][:10] for r in ex}))
    rs = collections.Counter(r[13].split(' ')[0] for r in ex); print('motivos', dict(rs))
    rec = [r for r in ex if r[13].startswith('RECUO')]
    eod = [r for r in ex if not r[13].startswith('RECUO')]
    print('recuo: n %d pts %+.0f | outras: n %d pts %+.0f' % (len(rec), sum(map(pts, rec)), len(eod), sum(map(pts, eod))))
    if rec:
        fixed = sum(int(r[5]) for r in rec)
        print('TP fixo no alvo nas mesmas: %+.0f pts -> ganho do recuo %+.0f pts' % (fixed, sum(map(pts, rec)) - fixed))
        sh = []
        for r in rec:
            m = re.search(r'piso=(-?\d+)', r[13]); sh.append(int(m[1]) - pts(r))
        print('saida - piso: media %+.1f | abaixo do piso %d | abaixo do piso >5 %d' %
              (-sum(sh) / len(sh), sum(s > 0 for s in sh), sum(s > 5 for s in sh)))
        print('saidas por recuo abaixo de 50 pts:', sum(pts(r) < 50 for r in rec), [(r[1], r[3], r[10], r[13]) for r in rec if pts(r) < 50][:15])
    days = collections.defaultdict(float)
    for r in ex: days[r[1][:10]] += float(r[11])
    print('dias + %d / - %d | pior dia R$ %.0f' % (sum(v > 0 for v in days.values()), sum(v < 0 for v in days.values()), min(days.values())))
    print('por horario (n, sem alvo, R$):')
    s = collections.defaultdict(lambda: [0, 0, 0.0])
    for r in ex:
        k = r[3] + ' ' + r[4]; s[k][0] += 1; s[k][1] += not r[13].startswith('RECUO'); s[k][2] += float(r[11])
    for k in sorted(s): print('  ', k, s[k])
    tc = [r for r in rows if r[2] == 'TREND_CHOSEN']; print('11:45 escolhas', dict(collections.Counter(r[4] for r in tc)))
    if len(ex[0]) < 19 or ex[0][17] == '': return
    mae = [float(r[17]) for r in ex]; mfe = [float(r[16]) for r in ex]
    win = [float(r[17]) for r in ex if pts(r) > 0]
    q = lambda a, p: sorted(a)[min(len(a) - 1, int(p * len(a)))]
    print('MAE das vencedoras: mediana %.0f P75 %.0f P90 %.0f P95 %.0f pior %.0f' % (q(win, .5), q(win, .25), q(win, .10), q(win, .05), min(win)))
    print('MAE das perdedoras:', sorted(float(r[17]) for r in ex if pts(r) <= 0))
    base = sum(map(pts, ex))
    print('stop simulado (pts totais | vencedoras cortadas | perdedoras limitadas | R$):')
    for X in (100, 150, 200, 300, 400, 500, 600, 800, 1000, 1200, 1500, 2000):
        tot = 0; cut = 0; lim = 0
        for r in ex:
            m, p = float(r[17]), pts(r)
            if m <= -X:
                tot += -X
                if p > 0: cut += 1
                else: lim += 1
            else: tot += p
        print('  SL %5d: %+7.0f pts (%+6.0f vs sem stop) | cortadas %3d | limitadas %3d | R$ %+.0f' % (X, tot, tot - base, cut, lim, tot * rpp))

if __name__ == '__main__':
    main(sys.argv[1], float(sys.argv[2]) if len(sys.argv) > 2 else 0.20)
