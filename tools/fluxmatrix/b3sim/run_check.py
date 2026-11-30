import sys, numpy as np, pandas as pd, time
sys.path.insert(0, ".")
from sig import compute_signals
from sim import *
CACHE = sys.argv[1]
def prep(name):
    d = pd.read_pickle(f"{CACHE}/{name}.pkl").reset_index(drop=True)
    d["day_idx"] = pd.factorize(d["day"])[0]
    nd = d.day_idx.max() + 1
    g = d.groupby("day_idx")
    pdl = np.zeros(nd + 1); pdh = np.zeros(nd + 1)
    lo_d = g["low"].min().values; hi_d = g["high"].max().values
    for k in range(1, nd):
        pdl[k] = lo_d[k - 1]; pdh[k] = hi_d[k - 1]
    last = (d.day_idx.values != np.r_[d.day_idx.values[1:], -1])
    return d, nd, pdl, pdh, last
if __name__ == "__main__":
    d, nd, pdl, pdh, last = prep("WINSN")
    t = time.time()
    arrs = compute_signals(d.open.values, d.high.values, d.low.values, d.close.values, d.tick_volume.values.astype(np.float64),
                           d.day_idx.values.astype(np.int64), pdl, pdh, 15.0)
    print("sinais:", round(time.time() - t, 1), "s")
    atr, ema, liqB, liqS, flB, flS, tbh, tsh, tbs, tss = arrs
    print("ATR mediana", np.median(atr[atr > 0]), "p10/p90", np.percentile(atr[atr > 0], [10, 90]))
    # sanidade: 2026-10-01 com config v2 (trend SOFT, liq40, flow55, dom10, comb60)
    m = (d.day == pd.Timestamp("2026-10-01")).values
    idx = np.where(m)[0]
    ent = []
    for i in idx:
        j = i - 1
        b = liqB[j] > 0 and liqB[j] >= 40 and flB[j] >= 55 and flB[j] >= flS[j] + 10 and tbs[j] and (0.4*liqB[j]+0.6*flB[j]) >= 60
        s = liqS[j] > 0 and liqS[j] >= 40 and flS[j] >= 55 and flS[j] >= flB[j] + 10 and tss[j] and (0.4*liqS[j]+0.6*flS[j]) >= 60
        if b or s: ent.append((d.ts[i].strftime("%H:%M"), "B" if b else "S"))
    print("01/10 sinais (SOFT/55/60):", len(ent), ent[:40])
