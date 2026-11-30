import sys, numpy as np, pandas as pd
sys.path.insert(0, ".")
from sig import compute_signals
from sim import *
CACHE = r"C:\Users\luiz_\AppData\Local\Temp\claude\C--Users-luiz--OneDrive--rea-de-Trabalho-Luiz-EA---INDICADOR-EA-MT5-lztrading\f215ac89-bd0a-4ae2-91c9-fd85a3c7ac2d\scratchpad\cache"
SYM = {  # spread(price), R$ por 1.0 de preco por contrato, taxas R$ ida-e-volta por contrato, eqmin (preco)
    "WIN": dict(file="WINSN", spread=5.0, mpp=0.2, tax=0.5, eqmin=15.0),
    "WDO": dict(file="WDOSN", spread=0.5, mpp=10.0, tax=1.35, eqmin=0.2),
}
class Data: pass
def load(sym):
    c = SYM[sym]
    d = pd.read_pickle(f"{CACHE}/{c['file']}.pkl").reset_index(drop=True)
    d["day_idx"] = pd.factorize(d["day"])[0]
    nd = int(d.day_idx.max() + 1)
    g = d.groupby("day_idx")
    lo_d = g["low"].min().values; hi_d = g["high"].max().values
    pdl = np.zeros(nd + 1); pdh = np.zeros(nd + 1)
    for k in range(1, nd):
        pdl[k] = lo_d[k - 1]; pdh[k] = hi_d[k - 1]
    di = d.day_idx.values.astype(np.int64)
    last = di != np.r_[di[1:], -1]
    arrs = compute_signals(d.open.values, d.high.values, d.low.values, d.close.values,
                           d.tick_volume.values.astype(np.float64), di, pdl, pdh, c["eqmin"])
    D = Data(); D.d = d; D.nd = nd; D.di = di; D.last = last; D.sig = arrs; D.c = c
    D.mod = d["mod"].values.astype(np.int64)
    D.days = pd.Series(d.day.values).groupby(di).first().values
    return D
def run(D, cfgs, entry_from=555, entry_to=1075):
    cfgs = np.ascontiguousarray(cfgs, dtype=np.float64)
    atr, ema, liqB, liqS, flB, flS, tbh, tsh, tbs, tss = D.sig
    d = D.d
    return run_many(cfgs, d.open.values, d.high.values, d.low.values, d.close.values, D.mod, D.di, D.last,
                    atr, liqB, liqS, flB, flS, tbh, tsh, tbs, tss, D.c["spread"], D.c["mpp"], D.c["tax"],
                    entry_from, entry_to, D.nd)
def cfg(**k):
    a = np.zeros(P_NP)
    base = dict(trend=1, minliq=40, minflow=55, dom=10, mincomb=60, gmode=1, gfix=300, gatr=1.5, gmin=100, gmax=300,
                levels=2, mult=2, lot=1, tp0=80, tpb=80, tron=1, act=40, dist=25, step=8, lock=10, path=0, slip=0,
                cut=0, minatr=0, maxatr=0)
    base.update(k)
    m = dict(trend=P_TREND, minliq=P_MINLIQ, minflow=P_MINFLOW, dom=P_DOM, mincomb=P_MINCOMB, gmode=P_GMODE, gfix=P_GFIX,
             gatr=P_GATR, gmin=P_GMIN, gmax=P_GMAX, levels=P_LEVELS, mult=P_MULT, lot=P_LOT, tp0=P_TP0, tpb=P_TPB,
             tron=P_TRON, act=P_ACT, dist=P_DIST, step=P_STEP, lock=P_LOCK, path=P_PATH, slip=P_SLIP, cut=P_CUT,
             minatr=P_MINATR, maxatr=P_MAXATR)
    for key, v in base.items(): a[m[key]] = v
    return a
COLS = ["n","win","loss","pnl","worst","maxdd","mae","maxlvl","forced","cut","entries"]
def table(res, dp, D, split=0.58):
    df = pd.DataFrame(res[:, :len(COLS)], columns=COLS)
    k = int(D.nd * split)
    df["pnl_tr"] = dp[:, :k].sum(1); df["pnl_va"] = dp[:, k:].sum(1)
    df["hit"] = df.win / df.n.clip(lower=1)
    df["days_pos"] = (dp > 0).sum(1) / np.maximum((dp != 0).sum(1), 1)
    return df
