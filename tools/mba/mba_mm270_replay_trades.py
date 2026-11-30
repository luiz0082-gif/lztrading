"""Aplica a regra M15+H1 da MicroMomentum v2.70 aos trades reais v2.50/v2.60 (IC, ouro).
Regra: M15(8 velas, ER>=0.35) e H1(6 velas, ER>=0.35) na mesma direcao; entrada contra ela
so passa se impulso >= 30*1.5*2 = 90 pts. Ponta viva = open_price da entrada."""
import sys, os
import numpy as np, pandas as pd
sys.path.insert(0, os.path.dirname(__file__))
import mba_report as r

LIVE = r"C:\Users\luiz_\AppData\Roaming\MetaQuotes\Terminal\Common\Files\MarketBehaviorAnalyzer\Raw_Trading_Ltd\XAUUSD\LIVE"
T = pd.read_pickle(r"C:\Users\luiz_\AppData\Local\Temp\mm_ic_trades.pkl")
T["ot"] = pd.to_datetime(T["open_time"], format="mixed")
THR = 30 * 1.5 * 2.0


def prep(tf):
    c = r.load_candles(LIVE, tf)
    return c["t"].to_numpy(), c["close"].to_numpy(), pd.Timedelta(minutes={"M15": 15, "H1": 60}[tf]).to_timedelta64()


def htf(cd, t, px, n, minER=0.35):
    ts, cl, dur = cd
    # velas fechadas: inicio + duracao <= t
    k = np.searchsorted(ts + dur, np.datetime64(t), side="right")
    if k < n:
        return 0, np.nan
    c = cl[k - n:k]
    net = px - c[0]
    path = np.abs(np.diff(c)).sum() + abs(px - c[-1])
    if path <= 0:
        return 0, 0
    er = abs(net) / path
    return (0 if er < minER else (1 if net > 0 else -1)), er


m15, h1 = prep("M15"), prep("H1")
rows = []
for _, x in T.iterrows():
    d15, e15 = htf(m15, x.ot, x.open_price, 8)
    dh, eh = htf(h1, x.ot, x.open_price, 6)
    h = d15 if (d15 != 0 and d15 == dh) else 0
    imp = x.entry_up_pts if x.dir > 0 else x.entry_dn_pts
    cth = h != 0 and x.dir == -h
    rows.append((h, cth, imp, cth and imp < THR))
T[["htf", "cth", "imp", "barrado"]] = pd.DataFrame(rows, index=T.index)
T["preso30"] = T.hold_ms > 30 * 60 * 1000
T["preso10"] = T.hold_ms > 10 * 60 * 1000

print(f"trades={len(T)}  com tendencia M15+H1 alinhada={int((T.htf != 0).sum())}  contra={int(T.cth.sum())}  barrados={int(T.barrado.sum())}  (limite {THR:.0f} pts)")


def resume(g, nome):
    if len(g) == 0:
        print(f"{nome}: 0"); return
    print(f"{nome}: n={len(g)} net=US${g.net.sum():+.2f} medio={g.net.mean():+.3f} presos>10min={int(g.preso10.sum())} >30min={int(g.preso30.sum())} pior_MAE={g.mae_pts.min():.0f} pts TP%={100*g.exit_reason.isin(['TP_MONEY','TP_SERVIDOR','TP_POINTS']).mean():.0f}")


resume(T, "TODOS     ")
resume(T[T.barrado], "BARRADOS  ")
resume(T[~T.barrado], "PASSARIAM ")
resume(T[T.cth & ~T.barrado], "contra mas impulso forte (passam)")
resume(T[(T.htf != 0) & ~T.cth], "a favor da tendencia maior")
resume(T[T.htf == 0], "sem tendencia maior")
print("\nBarrados individuais (presos >10 min ou perdedores):")
b = T[T.barrado].sort_values("ot")
for _, x in b.iterrows():
    print(f"{x.ot:%m-%d %H:%M} {'C' if x.dir>0 else 'V'} imp={x.imp:.0f} net={x.net:+.2f} hold={x.hold_ms/60000:.0f}min mae={x.mae_pts:.0f} {x.exit_reason}")
print("\nPor dia, barrados:")
print(b.groupby(b.ot.dt.date).agg(n=("net", "size"), net=("net", "sum"), presos30=("preso30", "sum")).to_string())

print("\nPresos >30 min: contexto M15/H1 no instante da entrada")
for _, x in T[T.preso30].sort_values("ot").iterrows():
    d15, e15 = htf(m15, x.ot, x.open_price, 8); dh, eh = htf(h1, x.ot, x.open_price, 6)
    print(f"{x.ot:%m-%d %H:%M} {'C' if x.dir>0 else 'V'} imp={x.imp:.0f} M15={d15:+d}(er {e15:.2f}) H1={dh:+d}(er {eh:.2f}) hold={x.hold_ms/60000:.0f}min net={x.net:+.2f} {'BARRADO' if x.barrado else ''}")
x_t = pd.Timestamp("2026-10-27 11:56:38"); px = 3991.39
for nm, cd, n in (("M15", m15, 8), ("H1", h1, 6)):
    print("trade de hoje (venda 3991,39):", nm, htf(cd, x_t, px, n))
print("trades de hoje no pickle:", int((T.ot >= '2026-10-27').sum()), T.ot.max())
