r"""MicroMomentum v2.60 no XAUUSD (IC): busca evolutiva + validacao, prazo 21:30 (27/11).
Copia portatil isolada C:\IC_QFX_Tester (nao mexe nos terminais abertos). Ticks reais, comissao IC, atraso 130 ms, US$ 10 mil 1:500.
Todas as configuracoes entram na busca, exceto SL (desligado), fechar posicoes na meta/stop diario (sem fechamento forcado),
telemetria, painel e magic. Lote 0,01-0,10: valores em dinheiro ficam em base 0,01 e escalam com o lote; ranking por 0,01.
Pontos de partida: presets v260 da IC (servidor e _02). Janelas: 0=16-27/11 1=02-13/11 2=19-31/10 3=01/09-17/10 4=agosto."""
import os, json, random, time, threading, datetime as dt, csv, shutil
import gopt as G

os.environ['GOPT_ENV'] = 'Deposit=10000|Currency=USD|Leverage=500|'
TAG = 'mm260'
H = os.path.dirname(os.path.abspath(__file__)); OUT = os.path.join(H, TAG); os.makedirs(OUT, exist_ok=True)
NL = chr(10); T, F = 'true', 'false'; DEP = 10000.0
meta = json.load(open(os.path.join(H, TAG + '.meta.json')))
ENUMV = {'DIR_BOTH': '0', 'DIR_BUY': '1', 'DIR_SELL': '2', 'EXIT_OFF': '0', 'EXIT_POINTS': '1', 'EXIT_MONEY': '2', 'PEND_LIMIT': '0', 'PEND_STOP': '1', 'TB_UTC': '0', 'TB_SERVER': '1'}
CODE = {n: ENUMV.get(v.strip('"'), v.strip('"')) for t, n, v in meta['inputs']}
PDIR = os.path.join(G.tdir('ic'), 'MQL5', 'Presets')
SEEDS = []
for p in ('MicroMomentum_v260_IC_servidor.set', 'micromomentum_v260_ic_janelas_permitidas_02.set', 'MicroMomentum_v260_IC_janelas_permitidas.set'):
    c = dict(CODE)
    for l in open(os.path.join(PDIR, p), encoding='utf-16').read().replace(chr(13), '').split(NL):
        if '=' in l and not l.startswith(';'):
            k, v = l.split('=', 1)
            if k in c: c[k] = v.split('||')[0]
    SEEDS.append((p.lower().replace('micromomentum_v260_', '').replace('.set', ''), c))
MONEY = ['InpTPMoney', 'InpRecoilMinProfit', 'InpEscapeArmMoney', 'InpEscapeMinMoney', 'InpStackGateMoney', 'InpDailyGoalMoney', 'InpDailyStopMoney', 'InpSLMoney']
WIN_SRV = ['10:00-12:00;17:00-19:00;20:00-21:00', '10:00-12:00;17:00-19:00', '17:00-19:00;20:00-21:00', '10:00-12:00;16:00-19:00;20:00-21:00',
           '09:00-12:00;16:00-21:00', '10:00-11:00;17:00-18:00', '03:00-06:00;10:00-12:00;17:00-21:00']
SP = {
    'InpLotSize': [0.01, 0.02, 0.05, 0.10], 'InpDirMode': [0, 0, 1, 2], 'InpMinPointsDisplacement': [15, 20, 30, 45, 60, 90, 130],
    'InpMaxMilliseconds': [300, 500, 1000, 1500, 2500, 4000], 'InpMinTicksInWindow': [2, 3, 4, 6, 10], 'InpMaxPullbackPct': [15, 25, 35, 50, 70],
    'InpMinDispToSpread': [0, 1, 1.5, 3, 5], 'InpCooldownMs': [0, 500, 1000, 4000, 15000], 'InpMaxTradesPerCandle': [1, 2, 3, 4, 8],
    'InpMaxOpenPositions': [1, 2, 3, 6], 'InpAllowHedge': [T, F],
    'InpTPMode': [1, 2, 2], 'InpTPMoney': [0.4, 0.8, 1.2, 2, 4], 'InpTPPoints': [30, 60, 120, 200, 350], 'InpServerSideStops': [T, F],
    'InpRecoilEnable': [T, F], 'InpRecoilPoints': [10, 25, 50, 100, 200], 'InpRecoilMinProfit': [0, 0.15, 0.3, 0.45, 1], 'InpMaxHoldSec': [0, 60, 300, 1800],
    'InpEscapeSec': [0, 4, 8, 20, 60], 'InpCTEscapeSec': [0, 2, 4, 8], 'InpEscapeArmMoney': [0.1, 0.3, 1], 'InpEscapeMinMoney': [0, 0.1, 0.5],
    'InpTrendEnable': [T, F], 'InpTrendBars': [5, 10, 15, 30], 'InpTrendMinER': [0.2, 0.35, 0.5], 'InpCTImpulseMult': [1, 1.5, 2, 3],
    'InpMaxImpulsePts': [0, 100, 200, 400], 'InpBlockWindows': ['', '', '15:25-15:40', '01:00-02:00;04:00-05:00'],
    'InpStackGateMoney': [0, 1, 5, 20], 'InpStackMinGapMs': [0, 1000, 5000, 30000],
    'InpPullbackEntry': [T, F, F], 'InpPullbackPct': [20, 30, 50], 'InpPullbackInvalidPct': [50, 70, 90], 'InpPullbackWaitMs': [500, 1500, 4000],
    'InpSlipHighPts': [0, 10, 20, 40], 'InpSlipEscapeSec': [1, 3, 6],
    'InpPendEnable': [T, T, F], 'InpPendMode': [0, 0, 1], 'InpPendLimitPct': [15, 30, 50], 'InpPendMinOffsetPts': [4, 8, 15, 30], 'InpPendStopPts': [5, 10, 20],
    'InpPendTtlMs': [500, 1500, 4000], 'InpPendCancelPts': [20, 40, 80], 'InpPendRearmMs': [0, 300, 1000], 'InpPendSafetyExpirySec': [60, 180, 600],
    'InpAllowWindowsEnable': [F, F, T], 'InpAllowWindows': WIN_SRV,
    'InpMaxSpreadPoints': [10, 15], 'InpDailyGoalEnable': [T, F], 'InpDailyGoalMoney': [15, 30, 100, 300], 'InpDailyStopEnable': [T, F],
    'InpDailyStopMoney': [30, 100, 300], 'InpMaxConsecLosses': [0, 3, 5], 'InpPauseMinutes': [5, 15, 30, 60],
    'InpSessionEnable': [T, F, F], 'InpSessionStartHour': [1, 3, 8], 'InpSessionEndHour': [18, 21, 23], 'InpDeviationPoints': [10, 15, 20, 40], 'InpRetries': [0, 1, 2],
}
# janelas da busca em hora do servidor (o preset _02 em UTC so entra como ponto de partida)
FIXED = dict(InpSLMode='0', InpCloseOnDailyLimit=F, InpEnableTelemetry=F, InpLogEveryTick=F, InpShowPanel=F, InpApplyTheme=F, InpDrawMarks=F)
for _, c in SEEDS: c.update(FIXED)
for nm, c in list(SEEDS)[:1]: SEEDS.append((nm + '_sem_janelas', dict(c, InpAllowWindowsEnable=F)))   # mesma config, 24 h
BASES = [c for _, c in SEEDS]
USE = {k: 0 for k in SP}
HDR = 'case;per;profit;outs;win;pf;dd;minfloat;eot;neot;closed;comm;vol;maxpos;days;negdays;worstday;big;nbig'


def line(c): return '|'.join(f'{k}={v}' for k, v in c.items())
def key(c): return line(c)
def lot_k(c): return float(c['InpLotSize']) / 0.01


def to_run(c):
    r = dict(c); k = lot_k(c)
    for m in MONEY: r[m] = f'{float(c[m]) * k:g}'
    return r


def norm(v, k):
    v = dict(v)
    for x in ('profit', 'dd', 'minfloat', 'eot', 'closed', 'comm', 'worstday', 'big'): v[x] /= k
    v['lot'] = k * 0.01; return v


def fix(c):
    c.update(FIXED)
    if c['InpAllowWindowsEnable'] == T and c['InpAllowWindows'] in WIN_SRV: c['InpAllowTimeBase'] = '1'
    return c


def rand():
    c = dict(random.choice(BASES)); c.update({k: str(random.choice(v)) for k, v in SP.items()}); return fix(c)


def mut(c, rate):
    n = dict(c); force = set(sorted(SP, key=lambda k: USE[k] + random.random() * 3)[:2])
    for k, v in SP.items():
        if k in force or random.random() < rate:
            USE[k] += 1; vs = [str(x) for x in v]
            if n.get(k) not in vs or random.random() < 0.3 or vs[0] in (T, F) or k in ('InpAllowWindows', 'InpBlockWindows'): n[k] = random.choice(vs)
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


def kill_mine(): G.ps("Get-Process metatester64,terminal64 -EA SilentlyContinue|?{$_.Path -like 'C:\\IC_QFX_Tester\\*'}|Stop-Process -Force")


RUNS = 0
def evaluate(cases, pers, tmo):
    global RUNS; RUNS += 1
    if len(cases) == 1: cases = cases + [cases[0]]
    f = os.path.join(OUT, f'run{RUNS:02d}.txt'); open(f, 'w').write(NL.join(line(to_run(c)) for c in cases) + NL)
    out = os.path.join(OUT, f'gopt_{TAG}_{"".join(map(str, pers))}.csv')
    try: G.run('icq', TAG, 'XAUUSD', 'M1', pers, max(0.7, tmo), f)
    except AssertionError as e:
        log('aviso', e); kill_mine(); time.sleep(3)
        rows = [open(os.path.join(G.COMMON, x)).read().strip() for x in os.listdir(G.COMMON) if x.startswith(f'GOPT_{TAG}_') and not x.endswith('cases.txt')]
        open(out, 'w').write(HDR + NL + NL.join(rows))
    shutil.copy(out, os.path.join(OUT, f'res{RUNS:02d}.csv'))
    res = {}
    for r in csv.DictReader(open(out), delimiter=';'):
        i = int(r['case']) - 1
        if i < len(cases): res.setdefault(i, {})[int(r['per'])] = norm({x: float(y) for x, y in r.items()}, lot_k(cases[i]))
    return res


def net(r): return r['profit'] - max(0.0, r['eot'])


def fitness(d, pers):
    ps = [net(d[p]) for p in pers]
    deep = max(max(-d[p]['minfloat'], d[p]['dd']) for p in pers)
    sc = (sum(ps) / len(ps) + min(ps)) / 2 - 0.5 * deep
    if deep > 300: sc -= 100000          # base 0,01: US$ 300 = 30% de US$ 10 mil com lote 0,10
    if min(d[p]['outs'] for p in pers) < 20: sc -= 50000
    return sc


def fmt(d, pers):
    o = sum(d[p]['outs'] for p in pers)
    return (' / '.join(f'{net(d[p]):+8.2f}' for p in pers) + f" (por 0,01) | ops {int(o)} acerto {sum(d[p]['win'] for p in pers) / max(1, o):.0%} | "
            f"queda {max(d[p]['dd'] for p in pers):.2f} float {min(d[p]['minfloat'] for p in pers):.2f} pior dia {min(d[p]['worstday'] for p in pers):.2f} aberto fim {sum(d[p]['eot'] for p in pers):.2f}")


def save(name, obj): json.dump(obj, open(os.path.join(OUT, name), 'w'))


def main():
    random.seed(2716); threading.Thread(target=low_priority, daemon=True).start()
    seen = {}; total = 0; gen = 0; size = 120; rate = None
    while left(20, 45) > 2:   # ---- fase A: janela 0 (16-27/11) ----
        elite = sorted(seen.values(), key=lambda x: -x['sc'])[:30]
        batch, keys = [], set(seen)
        if gen == 0:
            for b in BASES: batch.append(dict(b)); keys.add(key(b))
        while len(batch) < size:
            u = random.random()
            if len(elite) < 10 or u < (0.55 if gen < 2 else 0.3): c = rand() if random.random() < 0.6 else mut(random.choice(BASES), 0.15)
            elif u < 0.65: c = mut(cross(*random.sample([e['c'] for e in elite], 2)), 0.05)
            else: c = mut(random.choice(elite[:12])['c'], random.choice([0.03, 0.08, 0.15]))
            if key(c) not in keys: keys.add(key(c)); batch.append(c)
        t0 = time.time(); res = evaluate(batch, [0], min(left(20, 45), 12)); el = (time.time() - t0) / 60
        for i, d in res.items():
            if 0 in d: seen[key(batch[i])] = dict(c=batch[i], d=d, sc=fitness(d, [0]))
        total += len(res); gen += 1
        rate = len(res) / max(0.1, el); size = int(max(48, min(800, rate * min(10.0, max(2.0, left(20, 45) - 0.3)) * 0.92)))
        best = max(seen.values(), key=lambda x: x['sc'])
        log(f'ger {gen}: {len(res)}/{len(batch)} em {el:.1f} min | total {total} | positivos {sum(net(x["d"][0]) > 0 for x in seen.values())} '
            f'| melhor lote {best["c"]["InpLotSize"]} {fmt(best["d"], [0])}')
        if gen == 1:
            for nm, b in SEEDS:
                if key(b) in seen: log(f'  preset {nm}:', fmt(seen[key(b)]['d'], [0]))
        save('faseA.json', sorted(seen.values(), key=lambda x: -x['sc'])[:300])
    top = sorted(seen.values(), key=lambda x: -x['sc']); sel, sig = [], set()   # ---- fase B ----
    for x in top:
        k = (round(net(x['d'][0]), 1), x['d'][0]['outs'])
        if k not in sig: sig.add(k); sel.append(x)
    sel = sel[:int(max(24, min(150, (rate or 20) * 13 / 2.2)))]
    res = evaluate([x['c'] for x in sel], [1, 2], left(21, 0)); three = []
    for i, d in res.items():
        if 1 in d and 2 in d:
            dd = {**sel[i]['d'], **d}; three.append(dict(c=sel[i]['c'], d=dd, sc=fitness(dd, [0, 1, 2])))
    total += sum(len(v) for v in res.values()); three.sort(key=lambda x: -x['sc']); save('faseB.json', three)
    log(f'fase B: {len(three)} em 3 janelas; positivas nas 3: {sum(all(net(x["d"][p]) > 0 for p in (0, 1, 2)) for x in three)}')
    for x in three[:5]: log('  B lote', x['c']['InpLotSize'], fmt(x['d'], [0, 1, 2]))
    if three and left(21, 11) > 3:   # ---- fase C ----
        neigh, keys = [], {key(x['c']) for x in three}
        want = int(max(24, min(250, (rate or 20) * left(21, 11) / 3.2)))
        while len(neigh) < want:
            a = random.choice(three[:6])['c']
            c = mut(a, random.choice([0.03, 0.06])) if random.random() < 0.75 else mut(cross(a, random.choice(three[:6])['c']), 0.02)
            if key(c) not in keys: keys.add(key(c)); neigh.append(c)
        res = evaluate(neigh, [0, 1, 2], left(21, 11)); total += sum(len(v) for v in res.values())
        for i, d in res.items():
            if all(p in d for p in (0, 1, 2)): three.append(dict(c=neigh[i], d=d, sc=fitness(d, [0, 1, 2])))
        three.sort(key=lambda x: -x['sc']); save('faseC.json', three[:300])
        log(f'fase C: positivas nas 3: {sum(all(net(x["d"][p]) > 0 for p in (0, 1, 2)) for x in three)}')
        for x in three[:5]: log('  C lote', x['c']['InpLotSize'], fmt(x['d'], [0, 1, 2]))
    fin, sig = [], set()   # ---- fase D: setembro-outubro e agosto ----
    for x in three:
        k = tuple((round(net(x['d'][p]), 1), x['d'][p]['outs']) for p in (0, 1, 2))
        if k not in sig: sig.add(k); fin.append(x)
        if len(fin) >= 10: break
    cases = [x['c'] for x in fin] + [dict(b) for b in BASES]; extra = {}
    for p, hh, mm in ((3, 21, 22), (4, 21, 29)):
        if left(hh, mm) < 1: continue
        r = evaluate(cases, [p], left(hh, mm))
        for i, d in r.items():
            if i < len(fin): fin[i]['d'].update(d)
            elif i < len(cases): extra.setdefault(i - len(fin), {}).update(d)
        save('final.json', dict(fin=fin, extra=extra, total=total, uso=USE))
    open(os.path.join(OUT, 'final_cases.txt'), 'w').write(NL.join(line(x['c']) for x in fin) + NL)
    for p, nm in ((3, 'SET-OUT (01/09-17/10)'), (4, 'AGOSTO')):
        log('=====', nm)
        for b, (j, _) in enumerate(SEEDS):
            if b in extra and p in extra[b]: log('preset', j, fmt(extra[b], [p]))
        for j, x in enumerate(fin):
            if p in x['d']: log(f'F{j + 1:02d} lote {x["c"]["InpLotSize"]}', fmt(x['d'], [p]))
    log('FIM | passagens:', total, '| configuracoes mexidas:', sum(v > 0 for v in USE.values()), 'de', len(USE))


if __name__ == '__main__':
    try: main()
    finally: kill_mine()
