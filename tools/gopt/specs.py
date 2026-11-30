"""Espacos de busca por EA: cada input que muda as operacoes recebe uma lista de valores; todos variam juntos.
Fixos = so o que nao muda as operacoes (magic, painel, CSV, log, comissao, envio de ordens) + compra E venda sempre juntas."""
import random

T, F = 'true', 'false'

# ---------------- QuatroVelas_HFT_FX (XAUUSD M1, pontos: 100 pts = US$ 1 com 0.01) ----------------
HFX_FIX = {'InpAllowBuy': T, 'InpAllowSell': T, 'InpDeviation': '20', 'InpCommissionLot': '7.0', 'InpAsync': T, 'InpUseRejectPause': T,
           'InpMaxRejects': '5', 'InpRejectPauseSec': '60', 'InpLot': '0.01', 'InpShowPanel': F, 'InpCsv': F, 'InpLogOrders': F}
HFX = {
    'InpLookback': [2, 3, 4, 5, 6, 8, 10, 15, 20], 'InpNetDirection': [T, F],
    'InpUseMinDepth': [F, F, T], 'InpMinDepth': [1.0, 1.5, 2.0, 2.6, 3.5],
    'InpUseMinMove': [T, F], 'InpMinMove': [0.2, 0.3, 0.5, 0.8, 1.0, 1.5],
    'InpStepPoints': [20, 30, 50, 75, 100, 150, 200, 300, 500], 'InpTurnPoints': [50, 100, 150, 200, 300, 500, 800],
    'InpMinIntervalMs': [0, 500, 1000, 3000, 10000, 30000, 60000],
    'InpUseMaxSpread': [T, T, F], 'InpMaxSpreadPoints': [30, 40, 60, 80, 120],
    'InpEndOnReversal': [T, F], 'InpEndRetrace': [0.8, 1.0, 1.5, 2.0, 3.0],
    'InpEndOnLateral': [T, F], 'InpLatBars': [3, 5, 8, 12], 'InpLatMult': [1.0, 1.5, 2.0, 3.0],
    'InpEndOnPivot': [T, F], 'InpUseMaxMinutes': [F, T], 'InpMaxMinutes': [10, 20, 30, 60, 120, 240],
    'InpCloseAtEnd': [F, F, F, T],
    'InpStartHour': [1, 1, 3, 8, 10, 14], 'InpStartMinute': [0, 5, 30], 'InpEndHour': [16, 18, 20, 22, 23, 23], 'InpEndMinute': [0, 30],
    'InpUseFridayStop': [T, F], 'InpFridayHour': [16, 18, 20, 22], 'InpFridayMinute': [0],
    'InpEodAtivo': [F, F, T], 'InpEodHora': [20, 21, 22, 23], 'InpEodMinuto': [0, 30, 45], 'InpEodSoSexta': [F, T],
    'InpMaxPositions': [2, 4, 6, 10, 15, 20, 30], 'InpMaxPerSide': [1, 2, 3, 5, 8, 10, 15],
    'InpUseMaxFloat': [F, T], 'InpMaxFloat': [25, 50, 100, 200, 400],
    'InpUseStopPoints': [F, F, T], 'InpStopPoints': [200, 300, 500, 800, 1200, 2000, 3000, 5000],
    'InpUseStopMoney': [F, F, T], 'InpStopMoney': [1, 2, 3, 5, 8, 12, 20],
    'InpTakePoints': [30, 50, 75, 100, 150, 200, 300, 500, 800, 1200, 1500, 2000, 3000],
    'InpTakeMoney': [0.3, 0.5, 1, 2, 3, 5, 10],
    'InpTrailOnPoints': [50, 100, 150, 200, 300, 500, 800, 1500], 'InpPullPoints': [20, 30, 50, 100, 200, 300, 500],
    'InpUseDailyGoal': [F, F, T], 'InpDailyGoal': [20, 50, 100, 200, 500],
    'InpUseDailyLoss': [F, T], 'InpDailyLoss': [50, 100, 200, 400, 800],
    'InpUseMaxTrades': [F, F, T], 'InpMaxTrades': [20, 50, 100, 200, 400],
}


def hfx_fix(c):
    # perna/repique: pelo menos um; saida no lucro: pelo menos uma
    c['InpTradeTrend'], c['InpTradePullback'] = random.choice([(T, T), (T, T), (T, F), (F, T)])
    c['InpUseTakePoints'], c['InpUseTakeMoney'], c['InpUseTrailing'] = random.choice(
        [(T, F, F), (T, F, F), (F, T, F), (F, F, T), (F, F, T), (T, F, T)])
    if int(c['InpMaxPerSide']) > int(c['InpMaxPositions']): c['InpMaxPerSide'] = c['InpMaxPositions']
    if float(c['InpPullPoints']) >= float(c['InpTrailOnPoints']): c['InpPullPoints'] = str(max(10, int(float(c['InpTrailOnPoints']) // 2)))
    if int(c['InpEndHour']) <= int(c['InpStartHour']): c['InpEndHour'] = '23'
    return c


SPECS = {'hfx': (HFX, HFX_FIX, hfx_fix)}


def sample(tag, n, seed, seeds=()):
    sp, fix, fx = SPECS[tag]; random.seed(seed); out = [dict(s) for s in seeds]
    while len(out) < n:
        c = {k: str(random.choice(v)) for k, v in sp.items()}
        out.append(fx({**c, **fix}))
    return out


def mutate(tag, base, n, seed, rate=0.15):
    """vizinhos de uma configuracao boa: troca ~15% dos valores por um valor vizinho da lista"""
    sp, fix, fx = SPECS[tag]; random.seed(seed); out = []
    for _ in range(n):
        c = dict(base)
        for k, v in sp.items():
            if random.random() < rate:
                vals = [str(x) for x in v]
                if c.get(k) in vals:
                    i = vals.index(c[k]); c[k] = vals[max(0, min(len(vals) - 1, i + random.choice([-1, 1])))]
                else: c[k] = random.choice(vals)
        if 'InpUseTrailing' in base and random.random() < 0.1:
            c['InpUseTakePoints'], c['InpUseTakeMoney'], c['InpUseTrailing'] = random.choice([(T, F, F), (F, T, F), (F, F, T), (T, F, T)])
        out.append(fx(c, False) if tag != 'hfx' else _keep_exit(c))
    return out


def _keep_exit(c):
    if int(c['InpMaxPerSide']) > int(c['InpMaxPositions']): c['InpMaxPerSide'] = c['InpMaxPositions']
    if float(c['InpPullPoints']) >= float(c['InpTrailOnPoints']): c['InpPullPoints'] = str(max(10, int(float(c['InpTrailOnPoints']) // 2)))
    if int(c['InpEndHour']) <= int(c['InpStartHour']): c['InpEndHour'] = '23'
    return c


def write(cases, path, inputs):
    names = {n for _, n, _ in inputs}
    with open(path, 'w') as f:
        for c in cases:
            assert set(c) <= names, set(c) - names
            f.write('|'.join(f'{k}={v}' for k, v in c.items()) + '\n')


import specs_b3
specs_b3.register(SPECS)
