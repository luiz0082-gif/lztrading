"""Para cada perda grande fechada a mao: o preco voltou ao TP depois? (bars.csv do proprio EA, M1)."""
import glob, pandas as pd
D = r"C:\Users\luiz_\AppData\Roaming\MetaQuotes\Terminal\010E047102812FC0C18890992854220E\MQL5\Files\MicroMomentum"
B = []
for f in glob.glob(D + r"\XAUUSD_10[56]0\*\S*\bars.csv"):
    try: B.append(pd.read_csv(f, usecols=["bar_time", "high", "low"]))
    except Exception: pass
B = pd.concat(B).drop_duplicates("bar_time"); B["t"] = pd.to_datetime(B.bar_time, format="mixed"); B = B.sort_values("t")
print("barras ate", B.t.max())
T = pd.read_pickle(r"C:\Users\luiz_\AppData\Local\Temp\mm_ic_all.pkl")
L = T[(T.net < -5) & (T.ot >= "2026-10-13")].sort_values("ot")
for _, x in L.iterrows():
    tp = x.tp if x.tp > 0 else x.open_price + x.dir * 1.2
    a = B[B.t > x.ct]
    hit = a[a.high >= tp] if x.dir > 0 else a[a.low <= tp]
    quando = hit.t.iloc[0] if len(hit) else None
    dias = (quando - x.ct).total_seconds() / 86400 if quando is not None else None
    print(f"{x.ot:%m-%d %H:%M} {'C' if x.dir>0 else 'V'} entrada {x.open_price:.2f} tp {tp:.2f} fechou {x.ct:%m-%d %H:%M} net {x.net:+.2f} -> voltou ao TP: {quando} ({'' if dias is None else f'{dias:.1f} d depois'})")
