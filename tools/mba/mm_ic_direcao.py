"""Entrada vs tendencia previa (M1 do proprio EA + MBA) por semana; regime diario."""
import glob, pandas as pd, numpy as np
D = r"C:\Users\luiz_\AppData\Roaming\MetaQuotes\Terminal\010E047102812FC0C18890992854220E\MQL5\Files\MicroMomentum"
B = []
for f in glob.glob(D + r"\XAUUSD_*\*\S*\bars.csv"):
    try: B.append(pd.read_csv(f, usecols=["bar_time", "open", "high", "low", "close"]))
    except Exception: pass
B = pd.concat(B).drop_duplicates("bar_time"); B["t"] = pd.to_datetime(B.bar_time, format="mixed"); B = B.sort_values("t").set_index("t")
print("barras M1:", B.index.min(), B.index.max(), len(B))
T = pd.read_pickle(r"C:\Users\luiz_\AppData\Local\Temp\mm_ic_all.pkl").copy()
T["n01"] = T.net / T.volume * 0.01
T["u"] = T.ot - pd.Timedelta(hours=3); m = T.u.dt.hour * 60 + T.u.dt.minute
T["janela"] = ((m >= 420) & (m < 540)) | ((m >= 840) & (m < 960)) | ((m >= 1020) & (m < 1080))
T["sem"] = T.ot.dt.to_period("W-SUN").astype(str).str[5:10]
cl = B.close
for k in (5, 15, 60, 240):
    t0 = T.ot.dt.floor("min")
    prev = cl.reindex(t0 - pd.Timedelta(minutes=k), method="ffill").to_numpy()
    T[f"d{k}"] = (T.open_price.to_numpy() - prev) * 100 * T.dir.to_numpy()   # pts a favor da direcao do trade (+ = tendencia a favor)
T["preso"] = (T.hold_ms > 30 * 60000) | (T.n01 < -3)
def tab(x):
    r = {}
    for k in (5, 15, 60, 240):
        c = x[f"d{k}"].dropna()
        r[f"contra{k}%"] = round(100 * (c < -100).mean(), 0)
    r["n"] = len(x); r["net01"] = round(x.n01.sum(), 1); r["presos"] = int(x.preso.sum())
    r["med_hold_min"] = round(x.hold_ms.median() / 60000, 1)
    return pd.Series(r)
print("\n% de entradas com o preco tendo andado >100 pts CONTRA a direcao do trade nos ultimos k min")
print(T.groupby(["sem"]).apply(tab).to_string())
print("\nso dentro das janelas"); print(T[T.janela].groupby("sem").apply(tab).to_string())
print("\nresultado por 'contra 60 min' (todos os dados)")
T["c60"] = pd.cut(T.d60, [-1e9, -300, -100, 100, 300, 1e9], labels=["contra>300", "contra100-300", "neutro", "favor100-300", "favor>300"])
print(T.groupby("c60").agg(n=("n01", "size"), net=("n01", "sum"), presos=("preso", "sum"), pior=("n01", "min")).round(1).to_string())
T.to_pickle(r"C:\Users\luiz_\AppData\Local\Temp\mm_ic_dir.pkl")
# regime diario
H = B.close.resample("1h").last().dropna()
dd = pd.DataFrame({"rng": B.high.resample("1D").max() - B.low.resample("1D").min(), "net": B.close.resample("1D").last() - B.open.resample("1D").first()})
er = H.groupby(H.index.date).apply(lambda s: abs(s.iloc[-1] - s.iloc[0]) / s.diff().abs().sum() if len(s) > 3 else np.nan)
dd["ER_H1"] = er.reindex(dd.index.date).to_numpy()
print("\nregime diario (ouro, US$):"); print(dd.dropna().round(2).loc["2026-09-29":].to_string())
