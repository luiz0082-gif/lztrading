"""Espaco de busca do hackbot (WIN M1, Clear). Todas as variaveis de operacao variam juntas; so inputs que o EA tem.
Fixos: 1 contrato, compra E venda, painel/desenho, magic, RestrictToWIN, horario de fechamento 17:45, desvio.
Venda espelha a compra no RSI (RSISellMax = 100 - RSIBuyMin, RSISellMin = 100 - RSIBuyMax).
Enums como inteiros: fn 0=SMA 1=EMA 2=SMMA; hacker_sel 1."""
import random, sys, os
T, F = 'true', 'false'
H = os.path.dirname(os.path.abspath(__file__))
BASE = dict(ShowPanel=F, PanelX=10, PanelY=25, StartPaused=F, ShowSignals=F, hacker_sel=1, ShowNeutral=F, HistoryBars=500,
            period=20, fn=0, source1=1, EmaFastP=9, EmaSlowP=21, SlopeBars=3, ADXPeriod=14, ADXMin=20.0, RSIBuyMin=52.0, RSIBuyMax=68.0,
            RSISellMax=48.0, RSISellMin=32.0, CCIMax=180.0, BodyMinPct=50.0, Cooldown=5, AllowBuy=T, AllowSell=T,
            UseAdxFilter=T, ADXMax=60.0, ADXRiseBars=2, ADXRiseMin=0.0, DIMinSpread=5.0,
            StopOffsetPts=0.0, MaxStopPts=0.0, TP_Points=50.0, UseTrailing=T, TrailStartPts=30.0, TrailDistPts=30.0, TrailStepPts=10.0,
            UseRiskPercent=F, RiskPercent=0.5, FixedLot=1.0, MaxSpreadPts=10.0, DeviationPts=20,
            MaxTradesDay=0, MaxDailyLoss=0.0, MaxDailyGain=0.0, UseTimeFilter=T, StartHour=9, StartMin=5, EndHour=17, EndMin=0,
            CloseEOD=T, CloseHour=17, CloseMin=45, DayMode=0, DayStartHour=0, DayStartMin=0,
            RestrictToWIN=T, MagicNumber=20260404, TradeComment='astrahvh_WIN')
SP = {'period': [9, 14, 20, 30], 'fn': [0, 1, 2], 'EmaFastP': [5, 9, 13], 'EmaSlowP': [21, 34, 50], 'SlopeBars': [1, 3, 5],
      'ADXPeriod': [10, 14, 20], 'ADXMin': [15, 20, 25, 30], 'RSIBuyMin': [50, 52, 55], 'RSIBuyMax': [65, 68, 75, 85],
      'CCIMax': [100, 180, 250, 400], 'BodyMinPct': [30, 50, 70], 'Cooldown': [0, 3, 5, 10],
      'UseAdxFilter': [T, F], 'ADXMax': [0, 45, 60], 'ADXRiseBars': [0, 1, 2, 4], 'DIMinSpread': [0, 5, 10],
      'StopOffsetPts': [0, 10, 25, 50], 'MaxStopPts': [0, 100, 150, 250], 'TP_Points': [30, 50, 80, 120, 200],
      'UseTrailing': [T, F], 'TrailStartPts': [20, 30, 50, 80], 'TrailDistPts': [15, 30, 50], 'TrailStepPts': [5, 10, 20],
      'Start': [(9, 5), (9, 30), (10, 0)], 'End': [(12, 0), (16, 0), (17, 0)],
      'MaxDailyLoss': [0, 300, 600], 'MaxDailyGain': [0, 200, 500], 'MaxSpreadPts': [10, 20]}


def fix(c):
    c['RSISellMax'] = 100 - float(c['RSIBuyMin']); c['RSISellMin'] = 100 - float(c['RSIBuyMax'])
    if float(c['ADXMax']) and float(c['ADXMax']) <= float(c['ADXMin']): c['ADXMax'] = 0
    if int(c['EmaSlowP']) <= int(c['EmaFastP']): c['EmaSlowP'] = 34
    return c


def expand(g):
    c = dict(BASE)
    for k, v in g.items():
        if k == 'Start': c['StartHour'], c['StartMin'] = v
        elif k == 'End': c['EndHour'], c['EndMin'] = v
        else: c[k] = v
    return fix(c)


def line(c): return '|'.join(f'{k}={v}' for k, v in c.items())


def sample(n, seed):
    random.seed(seed); out = [expand({})]           # caso 1 = padrao do EA
    while len(out) < n: out.append(expand({k: random.choice(v) for k, v in SP.items()}))
    return out


def genes(c):
    g = {k: c[k] for k in SP if k in c}
    g['Start'] = (int(c['StartHour']), int(c['StartMin'])); g['End'] = (int(c['EndHour']), int(c['EndMin'])); return g


def mutate(c0, n, seed, rate=0.15):
    random.seed(seed); out = []; g0 = genes(c0)
    for _ in range(n):
        g = dict(g0)
        for k, v in SP.items():
            if random.random() < rate:
                i = v.index(g[k]) if g[k] in v else 0
                g[k] = v[max(0, min(len(v) - 1, i + random.choice([-1, 1])))]
        out.append(expand(g))
    return out


def parse(l):
    c = {}
    for kv in l.strip().split('|'):
        k, v = kv.split('=', 1)
        c[k] = (tuple(map(int, v.strip('()').split(','))) if v.startswith('(') else (float(v) if v.replace('.', '', 1).lstrip('-').isdigit() and '.' in v else (int(v) if v.lstrip('-').isdigit() else v)))
    return c


if __name__ == '__main__':
    n, seed, out = int(sys.argv[1]), int(sys.argv[2]), sys.argv[3]
    open(out, 'w').write('\n'.join(line(c) for c in sample(n, seed)) + '\n'); print(out, n)
