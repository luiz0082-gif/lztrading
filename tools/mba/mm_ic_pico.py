"""Entrada no topo/fundo recente: distancia da entrada ao extremo dos ultimos N min (M1 do EA), por periodo."""
import glob, pandas as pd, numpy as np
D = r"C:\Users\luiz_\AppData\Roaming\MetaQuotes\Terminal\010E047102812FC0C18890992854220E\MQL5\Files\MicroMomentum"
B = []
for f in glob.glob(D + r"\XAUUSD_*\*\S*\bars.csv"):
    try: B.append(pd.read_csv(f, usecols=["bar_time", "high", "low", "close"]))
    except Exception: pass
B = pd.concat(B).drop_duplicates("bar_time"); B["t"] = pd.to_datetime(B.bar_time, format="mixed"); B = B.sort_values("t").set_index("t")
T = pd.read_pickle(r"C:\Users\luiz_\AppData\Local\Temp\mm_ic_dir.pkl").copy()
T["per"] = np.where(T.ot < "2026-10-13", "A", np.where(T.ot < "2026-10-26", "B", "C"))
for N in (10, 30, 60):
    hi = B.high.rolling(f"{N}min").max().shift(1); lo = B.low.rolling(f"{N}min").min().shift(1)   # so barras ja fechadas
    t0 = T.ot.dt.floor("min")
    H = hi.reindex(t0, method="ffill").to_numpy(); L = lo.reindex(t0, method="ffill").to_numpy()
    # pts a partir do extremo a favor: compra perto da maxima, venda perto da minima
    T[f"ext{N}"] = np.where(T.dir > 0, (H - T.open_price.to_numpy()), (T.open_price.to_numpy() - L)) * 100
    T[f"pos{N}"] = np.where(T.dir > 0, (T.open_price - L) / (H - L), (H - T.open_price) / (H - L))   # 1 = no extremo a favor
T.to_pickle(r"C:\Users\luiz_\AppData\Local\Temp\mm_ic_pico.pkl")
def linha(m, nome):
    s = " | ".join(f"{p}: n={int((m & (T.per==p)).sum()):3d} net={T[m & (T.per==p)].n01.sum():+7.1f} presos={int(T[m & (T.per==p)].preso.sum()):2d} pior={T[m & (T.per==p)].n01.min() if (m & (T.per==p)).any() else 0:+6.1f}" for p in "ABC")
    print(f"{nome:26s} {s}")
for N in (30, 60):
    print(f"--- extremo dos ultimos {N} min; pos = 1 quando a entrada esta NO extremo a favor")
    for lim in (0.95, 0.9, 0.8):
        linha(T[f"pos{N}"] >= lim, f"pos{N}>={lim} (no pico)")
        linha(T[f"pos{N}"] < lim, f"pos{N}<{lim} (resto)")
for N in (30, 60):
    print(f"--- distancia ate o extremo (pts) {N} min")
    for lim in (50, 100, 200):
        linha(T[f"ext{N}"] <= lim, f"ext{N}<={lim} (colado no pico)")
