"""Espaco de busca do TakeProfit_WIN_EA v1.15 (WIN M1, Clear). So inputs que o EA tem; todas variam juntas.
Fixos: 1 contrato, magic, slippage, painel, OnlyOneTrade, fechamento 17:45. Enums como inteiros:
InpStrategy 0=S1 1=S2 2=as duas; InpPrice 1=fechamento 5=mediana 6=tipico."""
import random, sys, os, json
T, F = 'true', 'false'
H = os.path.dirname(os.path.abspath(__file__))
ENUM = {'InpStrategy': {'STRAT_1': '0', 'STRAT_2': '1', 'STRAT_BOTH': '2'}, 'InpPrice': {'PRICE_CLOSE': '1', 'PRICE_MEDIAN': '5', 'PRICE_TYPICAL': '6'}}


def base():
    m = json.load(open(os.path.join(H, 'tpw.meta.json')))
    b = {}
    for t, n, v in m['inputs']:
        v = v.strip('"'); b[n] = ENUM.get(n, {}).get(v, v)
    b.update(InpShowPanel=F, InpPanelRGB=F)
    return b


SP = {'InpStrategy': [0, 1, 2], 'InpS2FullyOutside': [T, F], 'InpS2MaxWickPct': [10, 20, 35, 50],
      'InpMAPeriod': [10, 20, 30, 50], 'InpRangePeriod': [7, 14, 21], 'InpMultiplier': [0.8, 1.0, 1.2, 1.5, 2.0], 'InpPrice': [1, 5, 6],
      'InpStopLoss': [0, 150, 250, 400], 'InpTakeProfit': [100, 150, 250, 400, 600],
      'InpUseBreakEven': [T, F], 'InpBreakEvenPts': [30, 50, 80, 120], 'InpUseTrailing': [T, F], 'InpTrailStepPts': [10, 15, 25, 40],
      'InpUseDailyLimits': [T, F], 'InpDailyGoal': [0, 100, 200, 400], 'InpDailyMaxLoss': [0, 100, 200, 400], 'InpCloseOnLimit': [T, F],
      'InpStartTime': ['09:05', '09:15', '09:30', '10:00'], 'InpEndTime': ['12:00', '16:00', '17:00'], 'InpUsePause': [T, F],
      'InpOnePerBreakout': [T, F], 'InpCooldownBars': [0, 3, 5, 10, 20], 'InpMaxSpread': [20, 40]}


def line(c): return '|'.join(f'{k}={v}' for k, v in c.items())


def sample(n, seed):
    random.seed(seed); b = base(); out = [dict(b)]          # caso 1 = padrao do EA
    while len(out) < n:
        c = dict(b); c.update({k: str(random.choice(v)) for k, v in SP.items()}); out.append(c)
    return out


def mutate(c0, n, seed, rate=0.15):
    random.seed(seed); out = []
    for _ in range(n):
        c = dict(c0)
        for k, v in SP.items():
            if random.random() < rate:
                vs = [str(x) for x in v]; i = vs.index(c[k]) if c[k] in vs else 0
                c[k] = vs[max(0, min(len(vs) - 1, i + random.choice([-1, 1])))]
        out.append(c)
    return out


if __name__ == '__main__':
    n, seed, out = int(sys.argv[1]), int(sys.argv[2]), sys.argv[3]
    open(out, 'w').write('\n'.join(line(c) for c in sample(n, seed)) + '\n'); print(out, n)
