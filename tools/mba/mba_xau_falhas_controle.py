#!/usr/bin/env python3
"""Controle do estudo de fatores das falhas XAUUSD: o efeito do ATR e do tempo (ano) explica as distancias a S/R? Estratifica por ano e por ATR.
  python tools/mba/mba_xau_falhas_controle.py   (usa docs/relatorios/mba/xau_horarios/falhas_contexto_X.pkl)"""
import sys, numpy as np, pandas as pd
from scipy import stats
sys.stdout.reconfigure(encoding='utf-8')
OUT = 'docs/relatorios/mba/xau_horarios/'
X = pd.read_pickle(OUT + 'falhas_contexto_X.pkl'); X['ano'] = pd.to_datetime(X.data).dt.year
X['alvo_em_atr'] = X.alvo * 100 * 0.01 / (X.atr_diario_pts * 0.01) * 1.0   # alvo (pts) / ATR diario (pts)
X['alvo_em_atr'] = X.alvo / X.atr_diario_pts
print('FALHA POR ANO (todas as combinacoes)'); print(X.groupby('ano').agg(n=('fail', 'size'), falhas=('fail', 'sum'), taxa=('fail', lambda s: 100 * s.mean()), atr_med_pts=('atr_diario_pts', 'median')).round(2))
X['atr_t'] = X.groupby('ano').atr_diario_pts.transform(lambda s: pd.qcut(s.rank(method='first'), 3, labels=['baixo', 'medio', 'alto']))
print('\nFALHA POR TERCIL DE ATR DENTRO DE CADA ANO'); print(X.groupby(['ano', 'atr_t'], observed=True).agg(n=('fail', 'size'), taxa=('fail', lambda s: 100 * s.mean())).round(2).unstack())
print('\nFALHA POR alvo/ATR (quanto do range diario o alvo exige)')
X['aq'] = pd.qcut(X.alvo_em_atr.rank(method='first'), 5, labels=['1 menor', '2', '3', '4', '5 maior'])
print(X.groupby('aq', observed=True).agg(n=('fail', 'size'), taxa=('fail', lambda s: 100 * s.mean()), alvo_atr_med=('alvo_em_atr', 'median')).round(3))
# Estratificado: dentro de cada (combinacao x ano x tercil ATR), a feature ainda separa falha de acerto?  (Mantel-Haenszel-like: AUC medio dentro das celulas, ponderado)
FE = [c for c in X.columns if c not in ('slot', 'alvo', 'data', 'fail', 'ano', 'atr_t', 'aq', 'alvo_em_atr')]
res = []
cells = [(k, g) for k, g in X.groupby(['slot', 'alvo', 'ano', 'atr_t'], observed=True) if g.fail.sum() >= 3 and (~g.fail).sum() >= 10]
for fe in FE:
    num = den = 0.0; zs = []; aucs = []; ws = []
    for k, g in cells:
        v = g[fe].to_numpy(float); y = g.fail.to_numpy(bool); m = np.isfinite(v)
        if y[m].sum() < 3 or (~y[m]).sum() < 5: continue
        u = stats.mannwhitneyu(v[m][y[m]], v[m][~y[m]]); n1, n0 = y[m].sum(), (~y[m]).sum(); a = u.statistic / (n1 * n0)
        mu = n1 * n0 / 2; sd = np.sqrt(n1 * n0 * (n1 + n0 + 1) / 12); zs.append((u.statistic - mu)); den += sd ** 2; aucs.append(a); ws.append(n1 * n0)
    if den > 0:
        z = np.sum(zs) / np.sqrt(den); res.append(dict(feature=fe, auc_estrat=float(np.average(aucs, weights=ws)), z=z, p=2 * (1 - stats.norm.cdf(abs(z))), celulas=len(aucs)))
R = pd.DataFrame(res).sort_values('p'); n = len(R); R['q_bh'] = np.minimum.accumulate((R.p * n / (np.arange(n) + 1))[::-1])[::-1].clip(upper=1)
R.to_csv(OUT + 'falhas_contexto_estratificado.csv', index=False, float_format='%.4f')
print('\nESTRATIFICADO (controla combinacao, ano e ATR):', n, 'features;', 'celulas', R.celulas.max())
print(R.round(4).head(15).to_string(index=False))
