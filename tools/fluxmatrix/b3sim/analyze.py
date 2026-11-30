import sys, numpy as np, pandas as pd
pd.set_option("display.width", 250); pd.set_option("display.max_columns", 40); pd.set_option("display.max_rows", 200)
sym, seed = sys.argv[1], sys.argv[2]
df = pd.read_csv(f"sweep_{sym}_{seed}.csv")
nm = ["trend","minliq","minflow","dom","mincomb","gmode","gfix","gatr","gmin","gmax","levels","mult","lot","tp0","tpb","tron","act","dist","step","lock","path","slip","cut","minatr","maxatr"]
for i, n in enumerate(nm): df[n] = df[f"p{i}"]
df["tr_min"] = df[["tr_adv","tr_fav"]].min(1); df["va_min"] = df[["va_adv","va_fav"]].min(1); df["tot_min"] = df[["pnl_adv","pnl_fav"]].min(1)
df["worst"] = df[["worst_adv","worst_fav"]].min(1); df["dd"] = df[["dd_adv","dd_fav"]].max(1)
print(sym, "configs", len(df))
print("positivas nos DOIS caminhos, treino:", (df.tr_min > 0).mean().round(3), " validacao:", (df.va_min > 0).mean().round(3),
      " ambas:", ((df.tr_min > 0) & (df.va_min > 0)).mean().round(4))
print("\n== mediana de tot_min por fator (R$ no pior dos dois caminhos, 693 dias) ==")
for f in ["tron","levels","mult","trend","gmode","cut"]:
    print(df.groupby(f).tot_min.median().round(0).to_dict(), f)
df["tpbin"] = pd.qcut(df.tp0, 5, duplicates="drop")
print(df.groupby("tpbin", observed=True).tot_min.median().round(0))
df["distbin"] = pd.qcut(df.dist.where(df.tron > 0), 4, duplicates="drop")
print(df[df.tron > 0].groupby("distbin", observed=True).tot_min.median().round(0))
good = df[(df.tr_min > 0) & (df.va_min > 0)].copy()
good["score"] = good.tr_min.clip(lower=0) ** 0.5 * good.va_min.clip(lower=0) ** 0.5
cols = ["trend","minliq","minflow","dom","mincomb","gmode","gfix","gatr","gmin","gmax","levels","mult","tp0","tpb","tron","act","dist","lock","cut","tr_adv","tr_fav","va_adv","va_fav","worst","dd","n_adv","hit_adv","forced_adv","cuts_adv"]
print("\n== TOP 15 por score (treino E validacao positivos nos dois caminhos) ==")
print(good.sort_values("score", ascending=False)[cols].head(15).round(2).to_string())
print("\n== TOP 15 com perda maxima de cesto >= -R$300 no pior caminho ==")
g2 = good[good.worst >= -300]
print(g2.sort_values("score", ascending=False)[cols].head(15).round(2).to_string())
print("\n== TOP 10 sem martingale (levels=0) ==")
g3 = good[good.levels == 0]
print(g3.sort_values("score", ascending=False)[cols].head(10).round(2).to_string())
