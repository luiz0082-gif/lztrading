import numpy as np, pandas as pd
from common import cfg, COLS, SYM, CACHE
from sim import *
from sig import compute_signals
from tsim import run_many_t, P_LAT
class TD: pass
def tload(sym):
    code = "WINZ26" if sym == "WIN" else "WDOX26"
    z = np.load(f"{CACHE}/ticks_{code}.npz"); bars = pd.read_pickle(f"{CACHE}/bars_{code}.pkl").reset_index(drop=True)
    d = TD(); d.sym = sym; d.c = SYM[sym]
    d.ms = z["ms"]; d.bid = z["bid"]; d.ask = z["ask"]; d.day = z["day"]; d.bar = z["bar"]
    d.nd = int(d.day.max() + 1)
    d.last = np.r_[d.day[1:] != d.day[:-1], True]
    bd = bars.day.values.astype(np.int64)
    d.bmod = bars["mod"].values.astype(np.int64); d.bday = bd
    nd = d.nd
    lo = bars.groupby("day").low.min().values; hi = bars.groupby("day").high.max().values
    pdl = np.zeros(nd + 1); pdh = np.zeros(nd + 1)
    for k in range(1, nd): pdl[k] = lo[k - 1]; pdh[k] = hi[k - 1]
    d.sig = compute_signals(bars.open.values, bars.high.values, bars.low.values, bars.close.values, bars.tv.values, bd, pdl, pdh, d.c["eqmin"])
    return d
def trun(d, cfgs, entry_from=555, entry_to=1075):
    atr, ema, liqB, liqS, flB, flS, tbh, tsh, tbs, tss = d.sig
    return run_many_t(np.ascontiguousarray(cfgs, dtype=np.float64), d.ms, d.bid, d.ask, d.day, d.bar, d.last, d.bmod, d.bday,
                      atr, liqB, liqS, flB, flS, tbh, tsh, tbs, tss, d.c["mpp"], d.c["tax"], entry_from, entry_to, d.nd)
