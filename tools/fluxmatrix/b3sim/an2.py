import sys, numpy as np, pandas as pd
pd.set_option("display.width", 260); pd.set_option("display.max_columns", 50)
sym, seed = sys.argv[1], sys.argv[2]
df = pd.read_csv(f"sweep2_{sym}_{seed}.csv")
nm = ["trend","minliq","minflow","dom","mincomb","gmode","gfix","gatr","gmin","gmax","levels","mult","lot","tp0","tpb","tron","act","dist","step","lock","path","slip","cut"]
for i, n in enumerate(nm): df[n] = df[f"p{i}"]
F = [f"f{f}_{p}" for f in range(3) for p in (0, 1)]
df["minfold"] = df[F].min(axis=1); df["tot_min"] = df[[f"f0_0",f"f1_0",f"f2_0"]].sum(axis=1).clip(upper=None)
df["tot_adv"] = df[["f0_0","f1_0","f2_0"]].sum(axis=1); df["tot_fav"] = df[["f0_1","f1_1","f2_1"]].sum(axis=1)
df["tot_min"] = df[["tot_adv","tot_fav"]].min(axis=1)
df["worst"] = df[["worst_0","worst_1"]].min(axis=1); df["dd"] = df[["dd_0","dd_1"]].max(axis=1)
df["n"] = df[["n_0","n_1"]].min(axis=1)
print(sym, len(df), "| positivas nas 3 dobras nos 2 caminhos (derrapagem 1 tick):", int((df.minfold > 0).sum()), f"({(df.minfold>0).mean()*100:.2f}%)")
ok = df[df.minfold > 0].copy()
cols = ["trend","minliq","minflow","dom","mincomb","gmode","gfix","gatr","gmin","gmax","levels","mult","tp0","tpb","tron","act","dist","lock","cut","f0_0","f1_0","f2_0","f0_1","f1_1","f2_1","worst","dd","n"]
def show(t, title, k=12, by="minfold"):
    print("\n==", title, "(", len(t), ")"); 
    if len(t): print(t.sort_values(by, ascending=False)[cols].head(k).round(1).to_string())
show(ok[(ok.cut == 0) & (ok.levels == 0)], "SEM corte e SEM martingale")
show(ok[(ok.cut == 0) & (ok.levels > 0)], "SEM corte, COM martingale (1-2 niveis)")
show(ok[(ok.cut > 0) & (ok.levels == 0)], "COM corte, sem martingale")
show(ok[(ok.cut > 0) & (ok.levels > 0)], "COM corte e martingale")
print("\n== resumo por classe (mediana) entre as positivas ==")
ok["classe"] = np.where(ok.cut > 0, "corte", "sem_corte") + "|lv" + ok.levels.astype(int).astype(str)
print(ok.groupby("classe").agg(n=("minfold","size"), pior_cesto=("worst","median"), dd=("dd","median"), lucro=("tot_min","median")).round(0))
