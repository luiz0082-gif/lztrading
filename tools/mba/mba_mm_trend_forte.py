import sys, os
import numpy as np, pandas as pd
sys.path.insert(0, os.path.dirname(__file__))
import mba_report as r
LIVE = r"C:\Users\luiz_\AppData\Roaming\MetaQuotes\Terminal\Common\Files\MarketBehaviorAnalyzer\Raw_Trading_Ltd\XAUUSD\LIVE"
T = pd.read_pickle(r"C:\Users\luiz_\AppData\Local\Temp\mm_ic_trades.pkl")
T["ot"] = pd.to_datetime(T["open_time"], format="mixed")
def L(tf, m):
    c = r.load_candles(LIVE, tf); return c["t"].to_numpy(), c["open"].to_numpy(), c["close"].to_numpy(), np.timedelta64(m, "m")
M, H = L("M15", 15), L("H1", 60)
def streak(cd, t, px, kmax):
    ts, o, c, dur = cd
    k = np.searchsorted(ts + dur, np.datetime64(t), side="right")
    s = 0; d = 0
    for i in range(k - 1, max(k - 1 - kmax, -1), -1):
        di = 1 if c[i] > o[i] else (-1 if c[i] < o[i] else 0)
        if di == 0 or (d and di != d): break
        d = di; s += 1
    # deslocamento nas ultimas 8 M15 / 6 H1
    return d, s
def disp(cd, t, px, n):
    ts, o, c, dur = cd
    k = np.searchsorted(ts + dur, np.datetime64(t), side="right")
    return px - c[k - n - 1] if k > n else np.nan
rows = []
for _, x in T.iterrows():
    dm, sm = streak(M, x.ot, x.open_price, 12); dh, sh = streak(H, x.ot, x.open_price, 8)
    rows.append((dm, sm, dh, sh, disp(M, x.ot, x.open_price, 8), disp(H, x.ot, x.open_price, 4)))
T[["dm", "sm", "dh", "sh", "d8m", "d4h"]] = rows
T["preso30"] = T.hold_ms > 30 * 60000
def rep(nome, mask):
    g = T[mask]
    if len(g) == 0: print(nome, "n=0"); return
    print(f"{nome}: n={len(g)} net={g.net.sum():+.2f} presos30={int(g.preso30.sum())} piorMAE={g.mae_pts.min():.0f}")
for smin, hmin in ((3, 2), (4, 2), (5, 2), (4, 3), (6, 3)):
    forte = (T.dm != 0) & (T.dm == T.dh) & (T.sm >= smin) & (T.sh >= hmin)
    rep(f"forte M15>={smin} velas & H1>={hmin} velas: TODAS", forte)
    rep("   contra", forte & (T.dir == -T.dm))
    rep("   a favor", forte & (T.dir == T.dm))
print("deslocamento 8xM15 (pts), contra x favor:")
for lim in (300, 500, 800):
    big = (T.d8m.abs() >= lim) & (np.sign(T.d8m) == np.sign(T.d4h)) & (T.d4h.abs() >= lim)
    rep(f"  |8xM15|>={lim} e 4xH1 mesma dir  contra", big & (T.dir == -np.sign(T.d8m)))
    rep("                                     a favor", big & (T.dir == np.sign(T.d8m)))
