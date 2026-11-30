import sys, pickle, numpy as np, pandas as pd
sys.path.insert(0,".")
from sched import run_sched
from common import CACHE
pd.set_option("display.width",250); pd.set_option("display.max_columns",30)
sys.stdout.reconfigure(encoding="utf-8")
d = pd.read_pickle(f"{CACHE}/WINSN.pkl").reset_index(drop=True)
day = pd.factorize(d.day)[0].astype(np.int64); mod = d["mod"].values.astype(np.int64)
op, hi, lo, cl = [d[c].values.astype(np.float64) for c in ("open","high","low","close")]
T = pickle.load(open(CACHE.replace("cache","wintabs.pkl"),"rb"))
def num(s):
    s=str(s).replace("%","").replace(".","").replace(",",".").replace("−","-").strip()
    try: return float(s)
    except: return np.nan
fr=[]
for i,g in ((15,60),(16,30),(17,15)):
    x=T[i]; df=pd.DataFrame(x[1:],columns=x[0]); df["grade"]=g; fr.append(df)
df=pd.concat(fr,ignore_index=True)
for c in ["% alvo","Média/dia","Méd. desc.","Méd. valid.","Alvo","% p/ empatar"]: df[c]=df[c].map(num)
df["mod"]=df.Entrada.map(lambda s:int(s[:2])*60+int(s[3:5])); df["side"]=np.where(df.Lado=="COMPRA",1.0,-1.0)
df=df.drop_duplicates(["mod","side","Alvo"])
h=df[df["% alvo"]>=85].copy()
print("linhas >=85%:",len(h))
def sim(rows, mode=0, levels=0, mult=2, dist=300, gap=5, slip=0, cut=0):
    r=run_sched(op,hi,lo,cl,mod,day,rows["mod"].values.astype(np.int64),rows.side.values,rows.Alvo.values.astype(np.float64),
                mode,levels,float(mult),float(dist),gap,5.0,float(slip),0.5,0.2,1075,float(cut))
    return r
# validacao: cada linha sozinha, sem recuperacao, comparar media/dia da tabela (pts liquidos, custo 10 pts = R$2)
chk=[]
for _,r in h.sort_values("Média/dia",ascending=False).head(6).iterrows():
    one=pd.DataFrame([r]); nb,nw,pnl,worst,dd,fo,ml,pd_=sim(one)
    chk.append((r.Entrada,r.Lado,int(r.Alvo),int(nb),round(nw/max(nb,1)*100,1),round(pnl/0.2/max(nb,1),1),r["Média/dia"],round(worst)))
print("VALIDACAO sem recuperacao (nosso pts/trade liq. de spread+taxa vs tabela, que desconta 10 pts):")
for c in chk: print(" ",c)

# ---- portfolio: para cada (horario,lado) o MAIOR alvo com >=85% ----
best = h.sort_values("Alvo").groupby(["mod","side"]).tail(1).sort_values("mod").reset_index(drop=True)
print("\nhorarios/lados >=85% (maior alvo por horario):", len(best), "| alvo mediano", best.Alvo.median())
nd = day.max() + 1
def rep(name, rows, **kw):
    nb,nw,pnl,worst,dd,fo,ml,pd_ = sim(rows, **kw)
    half = nd // 2
    print(f"{name:42s} ops {nb:5d} acerto {nw/max(nb,1)*100:5.1f}% total R$ {pnl:9.0f} (1a metade {pd_[:half].sum():8.0f} | 2a {pd_[half:].sum():8.0f}) pior cesto {worst:7.0f} dd {dd:7.0f} fechados 17:55 {fo:4d} nivel max {ml}")
for slip in (0, 5):
    print(f"\n--- derrapagem {slip} pts ---")
    rep("sem recuperacao", best, slip=slip)
    for dist in (200, 400, 600):
        rep(f"recup. por PONTOS {dist} (2 niveis x2)", best, mode=1, levels=2, mult=2, dist=dist, slip=slip)
    for gap in (3, 5, 10, 20):
        rep(f"recup. por VELA gap {gap} (2 niveis x2)", best, mode=2, levels=2, mult=2, gap=gap, slip=slip)
    for lv in (1, 3):
        rep(f"recup. por VELA gap 5 ({lv} niveis x2)", best, mode=2, levels=lv, mult=2, gap=5, slip=slip)
    rep("sem recuperacao, corte R$ 150", best, slip=slip, cut=150)
    rep("sem recuperacao, corte R$ 300", best, slip=slip, cut=300)
# so as 10 linhas positivas em desc e valid
pos = h[(h["Méd. desc."]>0)&(h["Méd. valid."]>0)&(h["Média/dia"]>0)].sort_values("Alvo").groupby(["mod","side"]).tail(1).sort_values("mod")
print("\n--- so linhas com media>0 nas duas metades (", len(pos), ") derrapagem 5 ---")
rep("sem recuperacao", pos, slip=5)
rep("recup. por VELA gap 5 (2 niveis x2)", pos, mode=2, levels=2, mult=2, gap=5, slip=5)
rep("recup. por PONTOS 400 (2 niveis x2)", pos, mode=1, levels=2, mult=2, dist=400, slip=5)
