r"""MicroMomentum v2.92 no XAUUSD (IC): busca evolutiva + validacao, prazo 21:30 (27/11).
Copia portatil isolada C:\IC_QFX_Tester (nao mexe nos terminais abertos). Ticks reais, comissao IC, atraso 130 ms, US$ 100 mil 1:500.
Todas as configuracoes entram na busca, exceto SL da posicao/SL do cesto (perfil sem stop), fechamento na meta/stop diario
(sem fechamento forcado), janelas de horario em texto, telemetria, painel e magic.
Pontos de partida: preset ENCERRAMENTOv2 e a configuracao do relatorio abr-ago (+40k).
Janelas: 0=16-27/11 1=02-13/11 2=19-31/10 3=01/09-17/10 4=agosto (cesto preso de 05/08)."""
import os, json, random, time, threading, datetime as dt, csv, shutil
import gopt as G

os.environ['GOPT_ENV'] = 'Deposit=100000|Currency=USD|Leverage=500|'
H = os.path.dirname(os.path.abspath(__file__)); OUT = os.path.join(H, 'mm292'); os.makedirs(OUT, exist_ok=True)
NL = chr(10); T, F = 'true', 'false'; DEP = 100000.0
BASE = json.load(open(os.path.join(H, 'mm292_base.json')))
meta = json.load(open(os.path.join(H, 'mm292.meta.json')))
for t, n, v in meta['inputs']:
    if n not in BASE: BASE[n] = v.strip('"')
BASE.update(InpMPEnable='false', InpMasterTF='15')
for k in list(BASE):
    if BASE[k] in ('PERIOD_M15',): BASE[k] = '15'
    if BASE[k] == 'true' or BASE[k] == 'false': pass
REL = dict(BASE, InpLadderLevels='5', InpLadderMaxLot='0.05', InpMaxOpenPositions='2', InpEscapeSec='8', InpMPEnable='true',
           InpMPNearPts='500', InpMPStepPts='800', InpMPMaxExtraPts='3200', InpMPMaxWaitMin='120', InpMPArmPts='800',
           InpMPSpeedPts='500', InpMPSpeedMs='3000', InpMPRecalcSec='5')
SP = {
    'InpDirMode': [0, 0, 1, 2], 'InpMinPointsDisplacement': [15, 20, 30, 45, 60, 90], 'InpMaxMilliseconds': [300, 500, 1000, 2000, 4000],
    'InpMinTicksInWindow': [2, 3, 4, 6, 10], 'InpMaxPullbackPct': [20, 35, 50, 70], 'InpMinDispToSpread': [0, 1, 1.5, 2.5, 4],
    'InpCooldownMs': [0, 500, 1000, 3000, 10000], 'InpMaxTradesPerCandle': [1, 2, 3, 4, 8], 'InpMaxOpenPositions': [1, 2, 3], 'InpAllowHedge': [T, F],
    'InpLotSize': [0.01, 0.02, 0.05], 'InpLadderEnable': [T, T, F], 'InpLadderUnitLot': [0.01, 0.01, 0.02], 'InpLadderLevels': [3, 5, 10, 15, 20],
    'InpLadderMaxLot': [0.05, 0.1, 0.5, 1, 2],
    'InpRecEnable': [T, T, F], 'InpRecMaxLevels': [1, 2, 3, 4, 6, 8], 'InpRecDistPts': [60, 120, 200, 350, 600], 'InpRecDistMult': [1, 1.3, 1.6, 2],
    'InpRecLotMult': [1, 1.2, 1.5, 2], 'InpRecTPPoints': [20, 30, 45, 80, 150], 'InpRecMaxTotalLots': [0.5, 1, 2, 5, 10],
    'InpMasterEnable': [T, T, F], 'InpMasterMaxTries': [1, 2], 'InpMasterByTrend': [T, F], 'InpMasterByPoints': [T, F], 'InpMasterPointsFar': [1500, 2200, 2800, 4000, 6000],
    'InpMasterByTime': [T, F], 'InpMasterWaitMin': [15, 30, 60, 120], 'InpMasterTF': [5, 15, 16385], 'InpMasterStretchATR': [1.5, 2.5, 3.5],
    'InpMasterFadeBars': [1, 2, 3, 5], 'InpMasterFadeRangeATR': [0.6, 1, 1.5], 'InpMasterRetraceATR': [0.3, 0.5, 1], 'InpMasterReachPts': [80, 150, 300],
    'InpMasterMaxLotMult': [1, 1.5, 2, 3], 'InpMasterMaxTotalLots': [2, 5, 10], 'InpMasterRetryAdvPts': [1500, 3200, 5000],
    'InpMPEnable': [F, T], 'InpMP1Pts': [1500, 2200, 3000, 4500], 'InpMP2Pts': [3000, 4500, 7000], 'InpMPAdaptive': [T, F], 'InpMPNearPts': [200, 400, 800],
    'InpMPStepPts': [300, 500, 1000], 'InpMPMaxExtraPts': [1500, 3000, 6000], 'InpMPMaxWaitMin': [0, 120, 240, 480], 'InpMPCoolMin': [10, 30, 60],
    'InpMPCancelOnCrash': [T, F], 'InpMPArmPts': [400, 800, 1500], 'InpMPSpeedPts': [0, 300, 500, 1000], 'InpMPSpeedMs': [1000, 3000, 6000],
    'InpMPSpeedCoolSec': [30, 90, 300], 'InpMPRecalcSec': [0, 5, 15],
    'InpTPMode': [1, 1, 2], 'InpTPMoney': [1, 2, 5], 'InpTPPoints': [20, 40, 60, 80, 120, 200], 'InpServerSideStops': [T, F],
    'InpEodEnable': [T, F], 'InpEodStart': ['21:30', '22:30', '23:00'], 'InpEodEnd': ['00:30', '01:00', '02:00'], 'InpEodMaster': [T, F], 'InpEodRetracePts': [50, 100, 200],
    'InpProfitStyle': [0, 0, 1], 'InpTrailActPts': [40, 80, 150], 'InpTrailDistPts': [15, 30, 60],
    'InpRecoilEnable': [T, F], 'InpRecoilPoints': [10, 20, 35, 60], 'InpRecoilMinProfit': [0, 0.5, 1], 'InpMaxHoldSec': [0, 60, 300, 1800],
    'InpEscapeSec': [0, 4, 8, 20], 'InpCTEscapeSec': [0, 2, 4, 8], 'InpEscapeArmMoney': [0.1, 0.3, 1], 'InpEscapeMinMoney': [0, 0.1, 0.5],
    'InpTrendEnable': [T, F], 'InpTrendBars': [5, 10, 15, 30], 'InpTrendMinER': [0.2, 0.35, 0.5], 'InpCTImpulseMult': [1, 1.5, 2, 3],
    'InpMaxImpulsePts': [0, 150, 300, 600], 'InpStackGateMoney': [0, 1, 5, 20], 'InpStackMinGapMs': [0, 1000, 5000, 30000],
    'InpPullbackEntry': [T, F, F], 'InpPullbackPct': [20, 30, 50], 'InpPullbackInvalidPct': [50, 70, 90], 'InpPullbackWaitMs': [500, 1500, 4000],
    'InpSlipHighPts': [0, 10, 30], 'InpSlipEscapeSec': [1, 3, 6],
    'InpMaxSpreadPoints': [10, 15], 'InpDailyGoalEnable': [T, F], 'InpDailyGoalMoney': [100, 300, 800, 2000], 'InpDailyStopEnable': [F, F, T],
    'InpDailyStopMoney': [500, 1500, 5000], 'InpMaxConsecLosses': [0, 3, 5], 'InpPauseMinutes': [5, 15, 60],
    'InpSessionEnable': [T, F], 'InpSessionStartHour': [1, 3, 8], 'InpSessionEndHour': [18, 21, 23], 'InpDeviationPoints': [10, 20, 40], 'InpRetries': [0, 1, 2],
}
FIXED = dict(InpBasketSLEnable=F, InpSLMode='0', InpCloseOnDailyLimit=F, InpEnableTelemetry=F, InpLogEveryTick=F, InpShowPanel=F,
             InpApplyTheme=F, InpDrawMarks=F, InpAllowWindowsEnable=F, InpBlockWindows='')
for b in (BASE, REL): b.update(FIXED)
USE = {k: 0 for k in SP}
HDR = 'case;per;profit;outs;win;pf;dd;minfloat;eot;neot;closed;comm;vol;maxpos;days;negdays;worstday;big;nbig'


def line(c): return '|'.join(f'{k}={v}' for k, v in c.items())
def key(c): return line(c)
def fix(c): c.update(FIXED); return c


def rand():
    c = dict(random.choice([BASE, REL])); c.update({k: str(random.choice(v)) for k, v in SP.items()}); return fix(c)


def mut(c, rate):
    n = dict(c); force = set(sorted(SP, key=lambda k: USE[k] + random.random() * 3)[:2])
    for k, v in SP.items():
        if k in force or random.random() < rate:
            USE[k] += 1; vs = [str(x) for x in v]
            if n.get(k) not in vs or random.random() < 0.3 or vs[0] in (T, F): n[k] = random.choice(vs)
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
    if len(cases) == 1: cases = cases + [cases[0]]   # otimizacao com 1 caso nao roda
    f = os.path.join(OUT, f'run{RUNS:02d}.txt'); open(f, 'w').write(NL.join(line(c) for c in cases) + NL)
    out = os.path.join(OUT, f'gopt_mm292_{"".join(map(str, pers))}.csv')
    try: G.run('icq', 'mm292', 'XAUUSD', 'M1', pers, max(0.7, tmo), f)
    except AssertionError as e:
        log('aviso', e); kill_mine(); time.sleep(3)
        rows = [open(os.path.join(G.COMMON, x)).read().strip() for x in os.listdir(G.COMMON) if x.startswith('GOPT_mm292_') and not x.endswith('cases.txt')]
        open(out, 'w').write(HDR + NL + NL.join(rows))
    shutil.copy(out, os.path.join(OUT, f'res{RUNS:02d}.csv'))
    res = {}
    for r in csv.DictReader(open(out), delimiter=';'):
        i = int(r['case']) - 1
        if i < len(cases): res.setdefault(i, {})[int(r['per'])] = {x: float(y) for x, y in r.items()}
    return res


def net(r): return r['profit'] - max(0.0, r['eot'])   # ganho em aberto no fim nao conta; cesto preso no prejuizo conta


def fitness(d, pers):
    ps = [net(d[p]) for p in pers]
    deep = max(-min(d[p]['minfloat'], -d[p]['dd']) for p in pers)   # pior queda de patrimonio/float
    sc = (sum(ps) / len(ps) + min(ps)) / 2 - 0.5 * deep
    if deep > 0.3 * DEP: sc -= 100000   # passou de 30% da conta: reprovado
    if min(d[p]['outs'] for p in pers) < 30: sc -= 50000
    return sc


def fmt(d, pers):
    o = sum(d[p]['outs'] for p in pers)
    return (' / '.join(f'{net(d[p]):+9.0f}' for p in pers) + f" | ops {int(o)} acerto {sum(d[p]['win'] for p in pers) / max(1, o):.0%} | "
            f"queda max {max(d[p]['dd'] for p in pers):.0f} float min {min(d[p]['minfloat'] for p in pers):.0f} pior dia {min(d[p]['worstday'] for p in pers):.0f} aberto fim {sum(d[p]['eot'] for p in pers):.0f}")


def save(name, obj): json.dump(obj, open(os.path.join(OUT, name), 'w'))


def main():
    random.seed(2713); threading.Thread(target=low_priority, daemon=True).start()
    seen = {}; total = 0; gen = 0; size = 96; rate = None
    while left(20, 40) > 2:   # ---- fase A: janela 0 (16-27/11) ----
        elite = sorted(seen.values(), key=lambda x: -x['sc'])[:30]
        batch, keys = [], set(seen)
        if gen == 0:
            for b in (BASE, REL): batch.append(dict(b)); keys.add(key(b))
        while len(batch) < size:
            u = random.random()
            if len(elite) < 10 or u < (0.55 if gen < 2 else 0.3): c = rand() if random.random() < 0.6 else mut(random.choice([BASE, REL]), 0.15)
            elif u < 0.65: c = mut(cross(*random.sample([e['c'] for e in elite], 2)), 0.05)
            else: c = mut(random.choice(elite[:12])['c'], random.choice([0.03, 0.08, 0.15]))
            if key(c) not in keys: keys.add(key(c)); batch.append(c)
        t0 = time.time(); res = evaluate(batch, [0], min(left(20, 40), 12)); el = (time.time() - t0) / 60
        for i, d in res.items():
            if 0 in d: seen[key(batch[i])] = dict(c=batch[i], d=d, sc=fitness(d, [0]))
        total += len(res); gen += 1
        rate = len(res) / max(0.1, el); size = int(max(48, min(600, rate * min(8.0, max(2.0, left(20, 40) - 0.3)) * 0.92)))
        best = max(seen.values(), key=lambda x: x['sc'])
        log(f'ger {gen}: {len(res)}/{len(batch)} em {el:.1f} min | total {total} | positivos {sum(net(x["d"][0]) > 0 for x in seen.values())} '
            f'| aprovados (queda<30%) {sum(x["sc"] > -50000 for x in seen.values())} | melhor {fmt(best["d"], [0])}')
        for nm, b in (('preset', BASE), ('relatorio', REL)):
            if gen == 1 and key(b) in seen: log(f'  {nm}:', fmt(seen[key(b)]['d'], [0]))
        save('faseA.json', sorted(seen.values(), key=lambda x: -x['sc'])[:300])
    top = sorted(seen.values(), key=lambda x: -x['sc']); sel, sig = [], set()   # ---- fase B ----
    for x in top:
        k = (round(net(x['d'][0])), x['d'][0]['outs'])
        if k not in sig: sig.add(k); sel.append(x)
    sel = sel[:int(max(24, min(120, (rate or 20) * 16 / 2.2)))]
    res = evaluate([x['c'] for x in sel], [1, 2], left(20, 58)); three = []
    for i, d in res.items():
        if 1 in d and 2 in d:
            dd = {**sel[i]['d'], **d}; three.append(dict(c=sel[i]['c'], d=dd, sc=fitness(dd, [0, 1, 2])))
    total += sum(len(v) for v in res.values()); three.sort(key=lambda x: -x['sc']); save('faseB.json', three)
    log(f'fase B: {len(three)} em 3 janelas; positivas nas 3: {sum(all(net(x["d"][p]) > 0 for p in (0, 1, 2)) for x in three)}')
    for x in three[:5]: log('  B', fmt(x['d'], [0, 1, 2]))
    if three and left(21, 10) > 3:   # ---- fase C ----
        neigh, keys = [], {key(x['c']) for x in three}
        want = int(max(24, min(200, (rate or 20) * left(21, 10) / 3.2)))
        while len(neigh) < want:
            a = random.choice(three[:6])['c']
            c = mut(a, random.choice([0.03, 0.06])) if random.random() < 0.75 else mut(cross(a, random.choice(three[:6])['c']), 0.02)
            if key(c) not in keys: keys.add(key(c)); neigh.append(c)
        res = evaluate(neigh, [0, 1, 2], left(21, 10)); total += sum(len(v) for v in res.values())
        for i, d in res.items():
            if all(p in d for p in (0, 1, 2)): three.append(dict(c=neigh[i], d=d, sc=fitness(d, [0, 1, 2])))
        three.sort(key=lambda x: -x['sc']); save('faseC.json', three[:300])
        log(f'fase C: positivas nas 3: {sum(all(net(x["d"][p]) > 0 for p in (0, 1, 2)) for x in three)}')
        for x in three[:5]: log('  C', fmt(x['d'], [0, 1, 2]))
    fin, sig = [], set()   # ---- fase D: setembro-outubro e agosto ----
    for x in three:
        k = tuple((round(net(x['d'][p])), x['d'][p]['outs']) for p in (0, 1, 2))
        if k not in sig: sig.add(k); fin.append(x)
        if len(fin) >= 10: break
    cases = [x['c'] for x in fin] + [dict(BASE), dict(REL)]; extra = {}
    for p, hh, mm in ((3, 21, 21), (4, 21, 29)):
        if left(hh, mm) < 1: continue
        r = evaluate(cases, [p], left(hh, mm))
        for i, d in r.items():
            if i < len(fin): fin[i]['d'].update(d)
            elif i < len(cases): extra.setdefault(i - len(fin), {}).update(d)
        save('final.json', dict(fin=fin, extra=extra, total=total, uso=USE))
    open(os.path.join(OUT, 'final_cases.txt'), 'w').write(NL.join(line(x['c']) for x in fin) + NL)
    for p, nm in ((3, 'SET-OUT (01/09-17/10)'), (4, 'AGOSTO')):
        log('=====', nm)
        for j, b in (('preset', 0), ('relatorio', 1)):
            if b in extra and p in extra[b]: log(j, fmt(extra[b], [p]))
        for j, x in enumerate(fin):
            if p in x['d']: log(f'F{j + 1:02d}', fmt(x['d'], [p]))
    log('FIM | passagens:', total, '| configuracoes mexidas:', sum(v > 0 for v in USE.values()), 'de', len(USE))


if __name__ == '__main__':
    try: main()
    finally: kill_mine()
