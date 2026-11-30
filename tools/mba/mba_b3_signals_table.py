#!/usr/bin/env python3
"""Tabela de SINAIS (1 por segundo, sem posicao/cooldown) com desfecho de duas barreiras, para dar poder estatistico ao mba_b3_sustenta.py:
favoravel = TP pts a favor ; adversa = ADV pts contra ; o que vier primeiro dentro de HOR s (sem stop real, so medida). 'mae' recebe ADV+1 se a adversa veio primeiro, senao 0.
  python tools/mba/mba_b3_signals_table.py --sym WINZ26 --cache <pasta> --thr 50 --win 1000 --tp 80 --adv 60 --hor 120 --out sinais_win.pkl"""
import argparse, glob, os, sys, json, numpy as np, pandas as pd
sys.path.insert(0, 'tools/mba'); import mba_b3_calib as c
ap = argparse.ArgumentParser(); ap.add_argument('--sym'); ap.add_argument('--cache'); ap.add_argument('--thr', type=float); ap.add_argument('--win', type=int); ap.add_argument('--tp', type=float); ap.add_argument('--adv', type=float); ap.add_argument('--hor', type=int, default=120); ap.add_argument('--lat', type=int, default=50); ap.add_argument('--out'); a = ap.parse_args()
fees = c.FEES[a.sym]; rows = []
for f in sorted(glob.glob(os.path.join(a.cache, f'{a.sym}_*.npz'))):
    D = c.Day(f); t, bid, ask, n = D.t, D.bid, D.ask, D.n; hi, lo, cnt = D.win(a.win); up = bid - lo; dn = hi - bid; sp = ask - bid; day = os.path.basename(f)[len(a.sym) + 1:-4]
    buy = (up >= a.thr) & (dn <= up * .35) & (cnt >= 4); sell = (dn >= a.thr) & (up <= dn * .35) & (cnt >= 4); both = buy & sell; buy = np.where(both, up >= dn, buy); sell = np.where(both, ~buy, sell)
    mv = np.where(buy, up, dn); sig = (buy | sell) & (mv >= 1.5 * sp); last = -10**12
    for k in np.nonzero(sig)[0]:
        if t[k] - last < 1000: continue
        last = t[k]; d = 1 if buy[k] else -1; e = min(np.searchsorted(t, t[k] + a.lat, side='right') - 1, n - 1); entry = ask[e] if d > 0 else bid[e]
        j = int(np.searchsorted(t, t[e] + a.hor * 1000, side='right')); seg = (bid[e + 1:j] if d > 0 else ask[e + 1:j]); pts = (seg - entry) * d
        if len(pts) < 5 or t[e] + a.hor * 1000 > t[-1]: continue
        fi = np.argmax(pts >= a.tp) if (pts >= a.tp).any() else 10**9; ai = np.argmax(pts <= -a.adv) if (pts <= -a.adv).any() else 10**9
        if fi == 10**9 and ai == 10**9: continue
        adv_first = ai < fi
        rows.append(dict(cid=0, dia=day, saida='ADV' if adv_first else 'TP', pnl=(-a.adv if adv_first else a.tp) - fees, mae=(a.adv + 1) if adv_first else 0.0, dur=0.0, lado=d, ct=False, impulso=mv[k], t0=int(t[e]), entry=float(entry), brl=(-a.adv if adv_first else a.tp) - fees, mae_brl=0.0))
R = pd.DataFrame(rows); R['tag'] = 'sinais'; R.to_pickle(a.out); json.dump([dict(tag='sinais')], open(a.out + '.cfg.json', 'w'))
print(a.sym, 'sinais resolvidos', len(R), '| adversa primeiro:', f"{100*(R.saida=='ADV').mean():.1f}%")
