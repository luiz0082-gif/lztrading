import sys, os, glob
import numpy as np, pandas as pd
sys.path.insert(0, os.path.dirname(__file__))
import mba_report as r
LIVE = r"C:\Users\luiz_\AppData\Roaming\MetaQuotes\Terminal\Common\Files\MarketBehaviorAnalyzer\Raw_Trading_Ltd\XAUUSD\LIVE"
D = r"C:\Users\luiz_\AppData\Roaming\MetaQuotes\Terminal\010E047102812FC0C18890992854220E\MQL5\Files\MicroMomentum"
T = pd.read_pickle(r"C:\Users\luiz_\AppData\Local\Temp\mm_ic_trades.pkl")
fin = T.set_index("ticket")["net"].to_dict(); dirs = T.set_index("ticket")["dir"].to_dict()
parts = []
for f in glob.glob(D + r"\XAUUSD_10[56]0\*\S*\positions.csv"):
    try:
        d = pd.read_csv(f, usecols=["t_server", "ticket", "net", "cur_price", "hold_ms"])
    except Exception: continue
    parts.append(d[d.net <= -4])
P = pd.concat(parts)
P["t"] = pd.to_datetime(P.t_server, format="%Y.%m.%d %H:%M:%S.%f", errors="coerce")
P = P.dropna(subset=["t"]).sort_values(["ticket", "t"])
P = P[P.ticket.isin(fin)]
def runs(tf, m):
    c = r.load_candles(LIVE, tf)
    col = np.where(c.close > c.open, 1, np.where(c.close < c.open, -1, 0))
    run = np.zeros(len(c), int)
    for i in range(len(c)):
        if col[i] == 0: run[i] = 0
        elif i and col[i] == col[i - 1] * 1 and run[i - 1] != 0 and np.sign(run[i - 1]) == col[i]: run[i] = run[i - 1] + col[i]
        else: run[i] = col[i]
    return c["t"].to_numpy() + np.timedelta64(m, "m"), run   # valido a partir do fechamento
tm, rm = runs("M15", 15); th, rh = runs("H1", 60)
def val(ts, rn, t):
    k = np.searchsorted(ts, t.to_numpy(), side="right") - 1
    return np.where(k >= 0, rn[np.clip(k, 0, None)], 0)
P["rm"] = val(tm, rm, P.t); P["rh"] = val(th, rh, P.t)
P["dir"] = P.ticket.map(dirs)
def forte(mn, hn, modo):
    if modo == "and": return (P.rm.abs() >= mn) & (P.rh.abs() >= hn) & (np.sign(P.rm) == np.sign(P.rh))
    return ((P.rm.abs() >= mn) | (P.rh.abs() >= hn))
tot = T.net.sum(); print(f"base: n={len(T)} net={tot:+.2f} piores={sorted(T.net)[:6]}")
for modo, mn, hn in (("and", 5, 2), ("or", 5, 3), ("or", 4, 2), ("and", 3, 2)):
    for X in (5, 10, 15, 20):
        m = forte(mn, hn, modo); sgn = np.where(np.sign(P.rm) != 0, np.sign(P.rm), np.sign(P.rh))
        ag = P[m & (sgn == -P.dir) & (P.net <= -X)].groupby("ticket").first()
        delta = float(ag.net.sum() - np.sum([fin[i] for i in ag.index])) if len(ag) else 0
        print(f"{modo} M15>={mn} H1>={hn} X=${X}: fecharia {len(ag)} pos; efeito {delta:+.2f}; antes {float(np.sum([fin[i] for i in ag.index])):+.2f} -> depois {ag.net.sum() if len(ag) else 0:+.2f}  net total {tot+delta:+.2f}")
