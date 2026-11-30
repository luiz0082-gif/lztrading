"""Espaco de busca do FluxMatrix_PRO v2.10 (XAUUSD M1, IC). Todas as variaveis que mudam operacoes variam juntas.
Fixos: identidade/magic, compra E venda, lote 0.02 (so escala lucro e risco), log/painel/CSV, noticias (o tester ignora),
nivel de margem minimo 0 (como ao vivo). Sem stop: o EA v2.10 nao tem stop."""
import os, json, random

T, F = 'true', 'false'
H = os.path.dirname(os.path.abspath(__file__))

FMX = {
    'InpTrendFilterMode': [0, 0, 1, 2], 'InpTrendEMAPeriod': [100, 200, 200, 300], 'InpTrendConfirmBars': [1, 3, 5, 8], 'InpATRPeriod': [7, 14, 14, 21],
    'InpSwingDepth': [1, 2, 2, 3], 'InpLiquidityLookback': [90, 180, 300], 'InpExtremeLookbackFast': [30, 60, 90], 'InpExtremeLookbackSlow': [90, 120, 240],
    'InpEqualLiquidityATR': [0.05, 0.08, 0.12], 'InpEqualLiquidityMinPoints': [20, 30, 50], 'InpSweepMinATR': [0.01, 0.03, 0.06],
    'InpSweepMaxATR': [0.5, 0.8, 1.2], 'InpLiquidityNearATR': [0.05, 0.1, 0.2], 'InpMinEntryLiquidityScore': [40, 55, 70],
    'InpFlowLookback': [2, 3, 5], 'InpUseTickVolume': [T, F], 'InpVolumeLookback': [10, 20, 40], 'InpVolumeFullScoreRatio': [1.1, 1.2, 1.5],
    'InpMinFlowScore': [50, 60, 70, 80], 'InpFlowDominance': [5, 10, 15, 25], 'InpMinCombinedScore': [60, 65, 70, 75, 80],
    'InpMultiplier': [1.0, 1.3, 1.5, 2.0, 2.0], 'InpMaxRecoveryLevels': [2, 3, 4, 5, 6, 8, 10],
    'InpRecoveryGridMode': [0, 1, 1], 'InpGridDistancePoints': [200, 400, 600, 1000], 'InpGridATRMultiplier': [1.5, 2.0, 2.5, 3.0, 4.0],
    'InpGridMinPoints': [200, 300, 400, 500, 800], 'InpGridMaxPoints': [800, 1000, 1500, 2500],
    'InpTakeProfitUnit': [0, 1], 'InpInitialTakeProfitPoints': [150, 200, 300, 400, 600], 'InpBasketTakeProfitPoints': [150, 250, 400, 800, 1200],
    'InpInitialTakeProfitMoney': [2, 4, 6, 10], 'InpBasketTakeProfitMoney': [5, 12, 20, 40],
    'InpTrailingStopEnabled': [T, T, F], 'InpTrailingUnit': [0, 1],
    'InpTrailingActivationPoints': [100, 200, 300, 500], 'InpTrailingDistancePoints': [50, 80, 150, 250], 'InpTrailingStepPoints': [10, 20, 30], 'InpTrailingMinLockPoints': [20, 30, 50],
    'InpTrailingActivationMoney': [2, 3, 5], 'InpTrailingDistanceMoney': [1.0, 1.5, 3.0],
    'InpBasketTrailingActivationPoints': [200, 500, 1000], 'InpBasketTrailingDistancePoints': [100, 250, 500], 'InpBasketTrailingStepPoints': [20, 50], 'InpBasketTrailingMinLockPoints': [30, 50],
    'InpBasketTrailingActivationMoney': [5, 10, 20], 'InpBasketTrailingDistanceMoney': [2.5, 5, 10],
    'InpTrailMinDistancePoints': [25, 35, 50],
    'InpMaxBasketVolume': [1, 2, 5, 50], 'InpMaxSpreadATRPercent': [15, 20, 25, 35],
    'InpUseTradingDays': [F, F, T], 'InpTradeFriday': [T, F],
    'InpUseTradingHours': [F, F, T], 'InpTradingStartHour': [1, 6, 8], 'InpTradingEndHour': [11, 16, 20],
    'InpBlockMinutesAfterOpen': [15, 30, 60], 'InpBlockMinutesBeforeClose': [30, 60],
    'InpDailyProfitTarget': [50, 100, 200, 400, 1000],
}


def base():
    return json.load(open(os.path.join(H, 'fmx_live.json')))


def fmx_fix(c, *_):
    if int(c['InpGridMaxPoints']) < int(c['InpGridMinPoints']): c['InpGridMaxPoints'] = c['InpGridMinPoints']
    if float(c['InpTrailingDistancePoints']) >= float(c['InpTrailingActivationPoints']): c['InpTrailingDistancePoints'] = str(int(float(c['InpTrailingActivationPoints']) // 2))
    if float(c['InpBasketTrailingDistancePoints']) >= float(c['InpBasketTrailingActivationPoints']): c['InpBasketTrailingDistancePoints'] = str(int(float(c['InpBasketTrailingActivationPoints']) // 2))
    if int(c['InpTradingEndHour']) <= int(c['InpTradingStartHour']): c['InpTradingEndHour'] = '20'
    return c


def register(SPECS):
    SPECS['fmx'] = (FMX, None, fmx_fix)


def sample(n, seed):
    random.seed(seed); b = base(); out = [dict(b)]   # caso 1 = configuracao ao vivo
    while len(out) < n:
        c = dict(b); c.update({k: str(random.choice(v)) for k, v in FMX.items()}); out.append(fmx_fix(c))
    return out


def mutate(bc, n, seed, rate=0.15):
    random.seed(seed); out = []
    for _ in range(n):
        c = dict(bc)
        for k, v in FMX.items():
            if random.random() < rate:
                vals = sorted({str(x) for x in v}, key=lambda s: float(s) if s not in (T, F) else (s == T))
                if c.get(k) in vals:
                    i = vals.index(c[k]); c[k] = vals[max(0, min(len(vals) - 1, i + random.choice([-1, 1])))]
                else: c[k] = random.choice(vals)
        out.append(fmx_fix(c))
    return out


def write(cases, path):
    names = set(base())
    with open(path, 'w') as f:
        for c in cases:
            assert set(c) <= names, set(c) - names
            f.write('|'.join(f'{k}={v}' for k, v in c.items()) + '\n')
