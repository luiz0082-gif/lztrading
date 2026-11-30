#!/usr/bin/env python3
"""Contexto de TFs maiores (M5, M15, H1) no instante da entrada vs resultado do trade do replay. NAO e filtro: so mede se entrar CONTRA o rumo do TF maior piora o trade.
Direcao do TF = sinal de (preco - fechamento de N barras atras) se a eficiencia (|liquido|/caminho) >= ER; senao neutro. Barras vem dos ticks gravados (bid), sessoes 09:05-17:50.
  python tools/mba/mba_b3_htf_context.py --sym WINZ26 --cache <pasta> --res ctxw.pkl [--tail 100]"""
import argparse, glob, os, sys, json, numpy as np, pandas as pd
sys.stdout.reconfigure(encoding='utf-8')
ap = argparse.ArgumentParser(); ap.add_argument('--sym'); ap.add_argument('--cache'); ap.add_argument('--res'); ap.add_argument('--tail', type=float, default=100); ap.add_argument('--er', type=float, default=0.3); a = ap.parse_args()
T = []; B = []
for f in sorted(glob.glob(os.path.join(a.cache, f'{a.sym}_*.npz'))):
    z = np.load(f); T.append(z['t']); B.append(z['bid'])
t = np.concatenate(T); b = np.concatenate(B); s = pd.Series(b, index=pd.to_datetime(t, unit='ms'))
bars = {tf: s.resample(tf).last().dropna() for tf in ('5min', '15min', '1h')}
R = pd.read_pickle(a.res); C = json.load(open(a.res + '.cfg.json')); R['tag'] = [C[i]['tag'] for i in R.cid]
R['brl_t'] = R.brl


def direction(tf, N, t0, price):
    cl = bars[tf]; idx = cl.index.searchsorted(pd.to_datetime(t0, unit='ms'), side='left')   # barras fechadas antes do instante (o indice e o inicio da barra; a barra atual esta em idx-?)
    # a ultima barra cujo inicio < t0 e a barra em formacao; usa fechamentos das N barras anteriores a ela
    cur = idx - 1
    if cur - N < 0: return 0, np.nan
    c = cl.iloc[cur - N:cur].to_numpy(); net = price - c[0]; path = np.abs(np.diff(c)).sum() + abs(price - c[-1])
    er = abs(net) / path if path > 0 else 0
    return (int(np.sign(net)) if er >= a.er else 0), er


for tag, g in R.groupby('tag', sort=False):
    print(f'\n== {a.sym} {tag}: {len(g)} trades; cauda = trade pior que -R$ {a.tail:.0f}')
    rows = []
    for tf, N in (('5min', 6), ('15min', 6), ('1h', 4)):
        dirs = [direction(tf, N, tt, pr)[0] for tt, pr in zip(g.t0, g.entry)]
        g = g.assign(**{f'dir_{tf}': dirs})
    for tf in ('5min', '15min', '1h'):
        al = np.where(g[f'dir_{tf}'] == 0, 'neutro', np.where(g[f'dir_{tf}'] == g.lado, 'a favor', 'CONTRA'))
        for lab in ('a favor', 'neutro', 'CONTRA'):
            x = g[al == lab]
            if len(x): rows.append(dict(tf=tf, ctx=lab, n=len(x), total=x.brl.sum(), medio=x.brl.mean(), cauda=int((x.brl < -a.tail).sum()), pct_cauda=100 * (x.brl < -a.tail).mean(), mae_med=x.mae_brl.median(), pct_tp=100 * (x.saida == 'TP').mean(), dias_neg=0))
    D = pd.DataFrame(rows); pd.set_option('display.width', 200); print(D.round(2).to_string(index=False))
    # contra em M15 E H1 ao mesmo tempo
    both = (g['dir_15min'] == -g.lado) & (g['dir_1h'] == -g.lado); anyc = (g['dir_15min'] == -g.lado) | (g['dir_1h'] == -g.lado)
    for nm, m in (('contra M15 e H1', both), ('contra M15 ou H1', anyc), ('nenhum contra', ~anyc)):
        x = g[m]; print(f'  {nm:18s} n={len(x):4d} total={x.brl.sum():7.0f} medio={x.brl.mean():6.2f} cauda={int((x.brl < -a.tail).sum())} ({100*(x.brl < -a.tail).mean():.1f}%) pior={x.brl.min():.0f} dias+= {int((x.groupby("dia").brl.sum() > 0).sum())}/{x.dia.nunique()}')
    g['fase'] = np.where(g.dia <= '2026-10-20', 'desc', 'valid')
    for ph in ('desc', 'valid'):
        x = g[(g.fase == ph) & anyc]; y = g[(g.fase == ph) & ~anyc]
        print(f'  {ph}: contra M15|H1 n={len(x)} medio={x.brl.mean():.2f} cauda%={100*(x.brl<-a.tail).mean():.1f} | nenhum contra n={len(y)} medio={y.brl.mean():.2f} cauda%={100*(y.brl<-a.tail).mean():.1f}')
