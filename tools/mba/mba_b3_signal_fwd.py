#!/usr/bin/env python3
"""Qualidade do SINAL de impulso (sem gestao de posicao): apos o sinal, o preco continua ou reverte? Excursoes favoravel/adversa em janelas de tempo.
  python tools/mba/mba_b3_signal_fwd.py --sym WINZ26 --cache <pasta> --thr 50 --win 1000"""
import argparse, glob, os, sys, numpy as np, pandas as pd
sys.path.insert(0, 'tools/mba'); import mba_b3_calib as c
sys.stdout.reconfigure(encoding='utf-8')
ap = argparse.ArgumentParser(); ap.add_argument('--sym'); ap.add_argument('--cache'); ap.add_argument('--thr', type=float); ap.add_argument('--win', type=int, default=1000); ap.add_argument('--lat', type=int, default=50)
a = ap.parse_args(); fees = c.FEES[a.sym]; brl = c.BRL[a.sym]; H = [250, 500, 1000, 2000, 5000, 10000, 30000]
rows = []
for f in sorted(glob.glob(os.path.join(a.cache, f'{a.sym}_*.npz'))):
    D = c.Day(f); t, bid, ask, n = D.t, D.bid, D.ask, D.n; hi, lo, cnt = D.win(a.win); up = bid - lo; dn = hi - bid; sp = ask - bid
    buy = (up >= a.thr) & (dn <= up * .35) & (cnt >= 4); sell = (dn >= a.thr) & (up <= dn * .35) & (cnt >= 4); both = buy & sell; buy = np.where(both, up >= dn, buy); sell = np.where(both, ~buy, sell)
    mv = np.where(buy, up, dn); sig = (buy | sell) & (mv >= 1.5 * sp)
    cand = np.nonzero(sig)[0]; last = -10**12; day = os.path.basename(f)[len(a.sym) + 1:-4]
    for k in cand:
        if t[k] - last < 1000: continue
        last = t[k]; d_ = 1 if buy[k] else -1
        e = min(np.searchsorted(t, t[k] + a.lat, side='right') - 1, n - 1); entry = ask[e] if d_ > 0 else bid[e]
        r = dict(dia=day, d=d_, mv=mv[k], hh=t[k] // 3600000)
        for h in H:
            j = np.searchsorted(t, t[e] + h, side='right') - 1
            if j <= e or t[e] + h > t[-1]: r[f'ret{h}'] = np.nan; r[f'mfe{h}'] = np.nan; r[f'mae{h}'] = np.nan; continue
            cur = (bid[e:j + 1] if d_ > 0 else ask[e:j + 1]); pts = (cur - entry) * d_
            r[f'ret{h}'] = pts[-1] - fees; r[f'mfe{h}'] = pts.max(); r[f'mae{h}'] = -pts.min()
        rows.append(r)
R = pd.DataFrame(rows); R['fase'] = np.where(R.dia <= '2026-10-20', 'desc', 'valid')
print(f"{a.sym} thr={a.thr} win={a.win}ms lat={a.lat}ms sinais(1/s)={len(R)} dias={R.dia.nunique()}  | retorno LIQUIDO seguindo o sinal, medio (pts) e % positivos; MFE/MAE medianos")
for h in H:
    x = R.dropna(subset=[f'ret{h}'])
    print(f"+{h/1000:5.2f}s  n={len(x):5d}  desc={x[x.fase=='desc'][f'ret{h}'].mean():7.2f}  valid={x[x.fase=='valid'][f'ret{h}'].mean():7.2f}  %pos={100*(x[f'ret{h}']>0).mean():5.1f}  MFEmed={x[f'mfe{h}'].median():6.1f}  MAEmed={x[f'mae{h}'].median():6.1f}  P(MFE>=thr/2)={100*(x[f'mfe{h}']>=a.thr/2).mean():5.1f}%  P(MAE>=thr)={100*(x[f'mae{h}']>=a.thr).mean():5.1f}%")
R.to_pickle(os.path.join(a.cache, f'fwd_{a.sym}_{int(a.thr)}_{a.win}.pkl'))
