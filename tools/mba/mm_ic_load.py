"""Consolida trades/params do MicroMomentum (ouro, IC) de todas as versoes/magics.
Saida: pickle com trades (dedup por ticket) + params efetivos da sessao (ultimo valor por chave)."""
import glob, os, sys
import pandas as pd

D = r"C:\Users\luiz_\AppData\Roaming\MetaQuotes\Terminal\010E047102812FC0C18890992854220E\MQL5\Files\MicroMomentum"
OUT = sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.environ.get("TEMP", "."), "mm_ic_all.pkl")

trades, params = [], {}
for f in glob.glob(D + r"\XAUUSD_*\*\S*\trades.csv"):
    parts = f.split(os.sep)
    magic, day, sess = parts[-4].split("_")[1], parts[-3], parts[-2]
    try:
        t = pd.read_csv(f)
    except Exception:
        continue
    if t.empty:
        continue
    t["magic"], t["day_dir"], t["sess"] = magic, day, sess
    trades.append(t)
for f in glob.glob(D + r"\XAUUSD_*\*\S*\params.csv"):
    parts = f.split(os.sep)
    key = (parts[-4].split("_")[1], parts[-2])
    try:
        p = pd.read_csv(f)
    except Exception:
        continue
    cur = params.setdefault(key, {})
    for k, v in zip(p["key"], p["value"]):
        cur[str(k)] = str(v)

T = pd.concat(trades, ignore_index=True, sort=False)
T = T.sort_values("seq").drop_duplicates("ticket", keep="last")
T["ot"] = pd.to_datetime(T["open_time"], format="mixed")
T["ct"] = pd.to_datetime(T["close_time"], format="mixed")
P = pd.DataFrame.from_dict(params, orient="index")
P.index.names = ["magic", "sess"]
T = T.merge(P.reset_index(), on=["magic", "sess"], how="left", suffixes=("", "_p"))
T.to_pickle(OUT)
print(OUT, T.shape, T.ot.min(), T.ot.max())
print(T.groupby("magic").agg(n=("net", "size"), net=("net", "sum"), ini=("ot", "min"), fim=("ot", "max")).to_string())
