r"""FX_QuantumFlux_HFT no XAUUSD (IC): busca evolutiva + validacao, prazo 19:15 (27/11). Reaproveita a rodada 1 (qfxg/rodada1).
Roda SO na copia portatil C:\IC_QFX_Tester (nao mexe nos terminais abertos). Comissao e atraso 130 ms do tester.
Todas as configuracoes entram na busca (inclusive lote 0,01-0,10), exceto stop (desligado), painel e CSV.
Valores em dinheiro (limite diario, meta, TP em dinheiro) ficam em base 0,01 e escalam com o lote; o ranking e por 0,01.
Janelas: 0=23-27/11 1=16-20/11 2=09-13/11 3=30 dias 4=05-16/10."""
import os, json, random, time, threading, datetime as dt, csv
import gopt as G

H = os.path.dirname(os.path.abspath(__file__)); OUT = os.path.join(H, 'qfxg'); os.makedirs(OUT, exist_ok=True)
NL = chr(10)
meta = json.load(open(os.path.join(H, 'qfxg.meta.json')))
BASE = {n: v.strip('"') for t, n, v in meta['inputs'] if t != 'color' and not t.startswith('ENUM')}
BASE.update(InpPanelEnabled='false', InpCsvTelemetryEnabled='false', InpUseStopLoss='false', InpUseStopLossMoney='false',
            InpUseHardBrokerSL='false', InpUseAsyncOrders='false', InpFlowSource='0')
MONEY = ['InpDailyLossLimitMoney', 'InpDailyProfitTargetMoney', 'InpTakeProfitMoney']
T, F = 'true', 'false'
S = ['InpEnableS1_Acceleration', 'InpEnableS2_MicroTrend', 'InpEnableS3_Breakout', 'InpEnableS4_LiquiditySweep',
     'InpEnableS5_Absorption', 'InpEnableS6_ShortReversal', 'InpEnableS7_FlowImbalance']
SP = {
    'InpInternalPtsScale': [0.5, 1, 2, 3, 5], 'InpMaxSpreadPoints': [15, 20, 30, 40, 60], 'InpMinEntryCooldownMs': [0, 500, 5000, 30000, 120000, 300000],
    'InpTakeProfitPoints': [30, 50, 85, 150, 250, 400, 700, 1200], 'InpEarlyLockTriggerPts': [20, 40, 80, 150, 300, 600],
    'InpProfitLockTriggerPts': [35, 60, 100, 200, 400, 800], 'InpProfitLockMaxPullbackPts': [10, 25, 50, 100, 200], 'InpCostBufferPoints': [10, 20, 30, 60],
    'InpExitOnFlowReversal': [T, F], 'InpExitOnAccelLoss': [T, F], 'InpEnableThesisInvalidation': [T, F],
    'InpThesisInvalidGraceMs': [1500, 5000, 15000, 60000], 'InpInvalidationMinAdvPts': [15, 50, 100, 200, 400, 800],
    'InpStructureBreakBufferPts': [15, 50, 100, 300], 'InpStagnationSeconds': [0, 45, 120, 600], 'InpMaxHoldTimeSeconds': [0, 60, 180, 600, 1800, 7200],
    'InpDailyLossLimitMoney': [0, 20, 40, 80], 'InpDailyProfitTargetMoney': [0, 0, 20, 50], 'InpMaxConsecutiveLosses': [0, 3, 4, 6],
    'InpLossStreakPauseMinutes': [1, 10, 30], 'InpStartTime': ['01:05', '03:00', '10:00', '15:30'], 'InpEndNewEntriesTime': ['12:00', '18:00', '20:00', '22:50'],
    'InpFastWindowMs': [400, 800, 1500, 3000, 8000], 'InpSlowWindowMs': [2000, 3000, 6000, 15000, 40000], 'InpMinVelocityPtsSec': [10, 25, 50, 100, 200],
    'InpMinAccelPtsSec2': [5, 18, 36, 80], 'InpMinTradeFreqPerSec': [1, 3, 6, 10], 'InpMinDeltaImbalance': [0.2, 0.38, 0.5, 0.65, 0.8],
    'InpAbsorptionVolMultiplier': [1.5, 2.0, 3.0], 'InpMinAbsorptionContracts': [4, 8, 15, 30], 'InpAbsorptionMaxDispPts': [5, 10, 25],
    'InpAbsorptionZonePts': [10, 20, 50], 'InpAbsorptionRejectPts': [5, 10, 25], 'InpStructureLookbackTicks': [100, 200, 400, 1000, 3000],
    'InpSweepMaxOvershootPts': [15, 30, 60, 150], 'InpMaxExtensionPoints': [60, 110, 250, 600, 1500], 'InpMinScoreToEnter': [55, 62, 68, 75, 82, 90],
    'InpEnableAdaptiveWeights': [T, F], 'InpMinTradesForAdaptation': [5, 10, 30],
    # demais configuracoes
    'InpContracts': [0.01, 0.02, 0.05, 0.10], 'InpMaxPositions': [1, 1, 2, 3], 'InpMaxSlippagePoints': [5, 15, 30, 60],
    'InpTakeProfitMoney': [0, 0, 0.5, 1, 2], 'InpRoundTripCostPerContract': [0, 7, 14], 'InpEnablePartialTP': [T, F],
    'InpPartialTriggerPts': [20, 40, 100, 250], 'InpPartialClosePercent': [30, 50, 70], 'InpForceCloseTime': ['00:00', '00:00', '21:00', '23:00'],
    'InpFlowSource': [0, 2], 'InpAutoRealTradeTimeoutMs': [5000, 30000, 120000], 'InpAllowTickRuleFallback': [T, F], 'InpS7RequireRealDOM': [T, F],
}
for s in S: SP[s] = [T, F]
USE = {k: 0 for k in SP}   # quantas vezes cada configuracao foi mexida (as menos mexidas tem prioridade)
HDR = 'case;per;profit;outs;win;pf;dd;minfloat;eot;neot;closed;comm;vol;maxpos;days;negdays;worstday;big;nbig'


def line(c): return '|'.join(f'{k}={v}' for k, v in c.items())
def key(c): return line(c)
def lot_k(c): return float(c['InpContracts']) / 0.01


def to_run(c):
    r = dict(c); k = lot_k(c)
    for m in MONEY: r[m] = f'{float(c[m]) * k:g}'
    return r


def fix(c):
    if all(c[s] == F for s in S): c[random.choice(S)] = T
    if int(c['InpSlowWindowMs']) <= int(c['InpFastWindowMs']): c['InpSlowWindowMs'] = str(int(c['InpFastWindowMs']) * 4)
    return c


def rand():
    c = dict(BASE); c.update({k: str(random.choice(v)) for k, v in SP.items()})
    on = random.sample(S, random.choice([1, 1, 2, 2, 3, 5, 7]))   # modos: sozinho, pares, trios, varios, todos
    c.update({s: (T if s in on else F) for s in S}); return fix(c)


def mut(c, rate):
    n = dict(c)
    force = set(sorted(SP, key=lambda k: USE[k] + random.random() * 3)[:2])   # sempre mexe em 2 das menos mexidas
    for k, v in SP.items():
        if k in force or random.random() < rate:
            USE[k] += 1; vs = [str(x) for x in v]
            if k in S or n.get(k) not in vs or random.random() < 0.3: n[k] = random.choice(vs)
            else: n[k] = vs[max(0, min(len(vs) - 1, vs.index(n[k]) + random.choice([-1, 1])))]
    return fix(n)


def cross(a, b): return fix({k: (a[k] if random.random() < 0.5 else b[k]) for k in a})
def now(): return dt.datetime.now()
def left(h, m): return (now().replace(hour=h, minute=m, second=0, microsecond=0) - now()).total_seconds() / 60
def log(*a): print(now().strftime('%H:%M:%S'), *a, flush=True)


def low_priority():
    while True:
        G.ps("Get-Process metatester64,terminal64 -EA SilentlyContinue|?{$_.Path -like 'C:\\IC_QFX_Tester\\*'}|%{try{$_.PriorityClass='BelowNormal'}catch{}}")
        time.sleep(20)


def kill_mine():
    G.ps("Get-Process metatester64,terminal64 -EA SilentlyContinue|?{$_.Path -like 'C:\\IC_QFX_Tester\\*'}|Stop-Process -Force")


def norm(v, k):
    v = dict(v)
    for x in ('profit', 'dd', 'minfloat', 'eot', 'closed', 'comm', 'worstday', 'big'): v[x] /= k   # tudo em base 0,01
    v['lot'] = k * 0.01; return v


RUNS = 10
def evaluate(cases, pers, tmo):
    global RUNS; RUNS += 1
    f = os.path.join(OUT, f'run{RUNS:02d}.txt'); open(f, 'w').write(NL.join(line(to_run(c)) for c in cases) + NL)
    out = os.path.join(OUT, f'gopt_qfxg_{"".join(map(str, pers))}.csv')
    try: G.run('icq', 'qfxg', 'XAUUSD', 'M1', pers, max(0.7, tmo), f)
    except AssertionError as e:
        log('aviso', e); kill_mine(); time.sleep(3)
        rows = [open(os.path.join(G.COMMON, x)).read().strip() for x in os.listdir(G.COMMON) if x.startswith('GOPT_qfxg_') and not x.endswith('cases.txt')]
        open(out, 'w').write(HDR + NL + NL.join(rows))
    import shutil; shutil.copy(out, os.path.join(OUT, f'res{RUNS:02d}.csv'))
    res = {}
    for r in csv.DictReader(open(out), delimiter=';'):
        i = int(r['case']) - 1
        if i >= len(cases): continue
        res.setdefault(i, {})[int(r['per'])] = norm({x: float(y) for x, y in r.items()}, lot_k(cases[i]))
    return res


def net(r): return r['profit'] - max(0.0, r['eot'])   # ganho em posicao aberta no fim nao conta; perda conta


def fitness(d, pers, minops=15):
    ps = [net(d[p]) for p in pers]; ops = min(d[p]['outs'] for p in pers)
    risk = max(max(-d[p]['worstday'], -d[p]['minfloat'], d[p]['dd'] * 0.6) for p in pers)
    sc = (sum(ps) / len(ps) + min(ps)) / 2 - 0.25 * risk
    if ops < minops: sc -= 1000 + (minops - ops)
    return sc


def fmt(d, pers):
    o = sum(d[p]['outs'] for p in pers)
    return (' / '.join(f'{net(d[p]):+8.2f}' for p in pers) + f" (por 0,01) | ops {int(o)} acerto {sum(d[p]['win'] for p in pers) / max(1, o):.0%} | "
            f"dd {max(d[p]['dd'] for p in pers):.2f} flut {min(d[p]['minfloat'] for p in pers):.2f} pior dia {min(d[p]['worstday'] for p in pers):.2f}")


def save(name, obj): json.dump(obj, open(os.path.join(OUT, name), 'w'))


def seeds(seen):
    L1 = [l for l in open(os.path.join(OUT, 'rodada1', 'run01.txt')).read().split(NL) if l.strip()]
    for r in open(os.path.join(OUT, 'rodada1', 'parcial.csv')).read().split(NL):
        if not r.strip(): continue
        v = dict(zip(HDR.split(';'), map(float, r.split(';'))))
        c = dict(BASE); c.update(dict(x.split('=', 1) for x in L1[int(v['case']) - 1].split('|')))
        for k in SP:
            if k not in c: c[k] = str(SP[k][0])
        c['InpContracts'] = '0.01'; c['InpTakeProfitMoney'] = '0'; c['InpFlowSource'] = '0'
        d = {0: norm(v, 1.0)}; seen[key(c)] = dict(c=c, d=d, sc=fitness(d, [0]))


def main():
    random.seed(2712); threading.Thread(target=low_priority, daemon=True).start()
    seen = {}; total = 0
    try: seeds(seen); log('rodada 1 reaproveitada:', len(seen), 'casos')
    except Exception as e: log('aviso rodada 1', e)
    gen = 0; size = 120; rate = None
    # ---- fase A: evolucao na janela 0 (23-27/11) ----
    while left(18, 47) > 1.5:
        elite = sorted(seen.values(), key=lambda x: -x['sc'])[:30]
        batch, keys = [], set(seen)
        if gen == 0: b = dict(BASE); b['InpContracts'] = '0.01'; batch.append(b); keys.add(key(b))
        while len(batch) < size:
            u = random.random()
            if len(elite) < 10 or u < (0.6 if gen < 2 else 0.3): c = rand()
            elif u < 0.65: c = mut(cross(*random.sample([e['c'] for e in elite], 2)), 0.05)
            else: c = mut(random.choice(elite[:12])['c'], random.choice([0.03, 0.08, 0.15]))
            if key(c) not in keys: keys.add(key(c)); batch.append(c)
        t0 = time.time(); res = evaluate(batch, [0], min(left(18, 47), 7)); el = (time.time() - t0) / 60
        for i, d in res.items():
            if 0 in d: seen[key(batch[i])] = dict(c=batch[i], d=d, sc=fitness(d, [0]))
        total += len(res); gen += 1
        rate = len(res) / max(0.1, el); size = int(max(48, min(600, rate * min(4.0, max(1.5, left(18, 47) - 0.3)) * 0.92)))
        best = max(seen.values(), key=lambda x: x['sc'])
        log(f'ger {gen}: {len(res)}/{len(batch)} em {el:.1f} min | total {total} | positivos {sum(net(x["d"][0]) > 0 for x in seen.values())} | melhor lote {best["c"]["InpContracts"]} {fmt(best["d"], [0])}')
        save('faseA.json', sorted(seen.values(), key=lambda x: -x['sc'])[:300])
    # ---- fase B: melhores em mais 2 semanas ----
    top = sorted(seen.values(), key=lambda x: -x['sc']); sel, sig = [], set()
    for x in top:
        k = (round(net(x['d'][0]), 2), x['d'][0]['outs'])
        if k not in sig: sig.add(k); sel.append(x)
    sel = sel[:int(max(20, min(150, (rate or 40) * 6 / 2.6)))]
    res = evaluate([x['c'] for x in sel], [1, 2], left(18, 55)); three = []
    for i, d in res.items():
        if 1 in d and 2 in d:
            dd = {**sel[i]['d'], **d}; three.append(dict(c=sel[i]['c'], d=dd, sc=fitness(dd, [0, 1, 2])))
    total += sum(len(v) for v in res.values()); three.sort(key=lambda x: -x['sc']); save('faseB.json', three)
    log(f'fase B: {len(three)} em 3 semanas; positivas nas 3: {sum(all(net(x["d"][p]) > 0 for p in (0, 1, 2)) for x in three)}')
    for x in three[:5]: log('  B lote', x['c']['InpContracts'], fmt(x['d'], [0, 1, 2]))
    # ---- fase C: vizinhas das melhores ----
    if three and left(19, 3) > 2:
        neigh, keys = [], {key(x['c']) for x in three}
        want = int(max(30, min(240, (rate or 40) * left(19, 3) / 3.8)))
        while len(neigh) < want:
            a = random.choice(three[:6])['c']
            c = mut(a, random.choice([0.03, 0.06])) if random.random() < 0.75 else mut(cross(a, random.choice(three[:6])['c']), 0.02)
            if key(c) not in keys: keys.add(key(c)); neigh.append(c)
        res = evaluate(neigh, [0, 1, 2], left(19, 3)); total += sum(len(v) for v in res.values())
        for i, d in res.items():
            if all(p in d for p in (0, 1, 2)): three.append(dict(c=neigh[i], d=d, sc=fitness(d, [0, 1, 2])))
        three.sort(key=lambda x: -x['sc']); save('faseC.json', three[:300])
        log(f'fase C: positivas nas 3 semanas: {sum(all(net(x["d"][p]) > 0 for p in (0, 1, 2)) for x in three)}')
        for x in three[:5]: log('  C lote', x['c']['InpContracts'], fmt(x['d'], [0, 1, 2]))
    # ---- fase D: finalistas em 30 dias e em outubro ----
    fin, sig = [], set()
    for x in three:
        k = tuple((round(net(x['d'][p]), 0), x['d'][p]['outs']) for p in (0, 1, 2))
        if k not in sig: sig.add(k); fin.append(x)
        if len(fin) >= 11: break
    b = dict(BASE); b['InpContracts'] = '0.01'; cases = [x['c'] for x in fin] + [b]
    r3 = evaluate(cases, [3], left(19, 9)); base_d = dict(r3.get(len(cases) - 1, {}))
    for i, d in r3.items():
        if i < len(fin): fin[i]['d'].update(d)
    log('30 dias:', len(r3), 'de', len(cases)); save('faseD30.json', dict(fin=fin, padrao=base_d))
    r4 = evaluate(cases, [4], left(19, 14)) if left(19, 14) > 0.8 else {}
    for i, d in r4.items():
        if i < len(fin): fin[i]['d'].update(d)
        else: base_d.update(d)
    save('final.json', dict(fin=fin, padrao=base_d, total=total, uso=USE))
    open(os.path.join(OUT, 'final_cases.txt'), 'w').write(NL.join(line(x['c']) for x in fin) + NL)
    for p, nm in ((3, '30 DIAS'), (4, 'OUTUBRO')):
        log('=====', nm)
        if p in base_d: log('padrao', fmt(base_d, [p]))
        for j, x in enumerate(fin):
            if p in x['d']: log(f'F{j + 1:02d} lote {x["c"]["InpContracts"]}', fmt(x['d'], [p]))
    log('FIM | passagens avaliadas:', total, '| configuracoes mexidas:', sum(v > 0 for v in USE.values()), 'de', len(USE))


if __name__ == '__main__':
    try: main()
    finally: kill_mine()
