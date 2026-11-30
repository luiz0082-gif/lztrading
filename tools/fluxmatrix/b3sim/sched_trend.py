import sys, pickle, numpy as np, pandas as pd
sys.path.insert(0,".")
from sched import run_sched
from common import CACHE
sys.stdout.reconfigure(encoding="utf-8")
d = pd.read_pickle(f"{CACHE}/WINSN.pkl").reset_index(drop=True)
day = pd.factorize(d.day)[0].astype(np.int64); mod = d["mod"].values.astype(np.int64)
op, hi, lo, cl = [d[c].values.astype(np.float64) for c in ("open","high","low","close")]
nd = day.max()+1
# tendencias (todas calculadas so com barras fechadas ate i-1; usado trend[i-1])
def ema(x,n):
    a=2/(n+1); e=np.zeros_like(x); e[0]=x[0]
    for i in range(1,len(x)): e[i]=a*x[i]+(1-a)*e[i-1]
    return e
e200=ema(cl,200); e50=ema(cl,50)
t_ema200=np.sign(cl-e200)
t_ema50=np.sign(cl-e50)
dayopen=pd.Series(op).groupby(day).transform("first").values
t_day=np.sign(cl-dayopen)
t_30=np.zeros(len(cl)); t_30[30:]=np.sign(cl[30:]-cl[:-30])   # retorno dos ultimos 30 min
TR={"EMA200":t_ema200,"EMA50":t_ema50,"vs abertura do dia":t_day,"retorno 30min":t_30}
T = pickle.load(open(CACHE.replace("cache","wintabs.pkl"),"rb"))
def num(s):
    s=str(s).replace("%","").replace(".","").replace(",",".").replace("−","-").strip()
    try: return float(s)
    except: return np.nan
fr=[]
for i in (15,16,17):
    x=T[i]; fr.append(pd.DataFrame(x[1:],columns=x[0]))
df=pd.concat(fr,ignore_index=True)
for c in ["% alvo","Alvo"]: df[c]=df[c].map(num)
df["mod"]=df.Entrada.map(lambda s:int(s[:2])*60+int(s[3:5])); df["side"]=np.where(df.Lado=="COMPRA",1.0,-1.0)
h=df[df["% alvo"]>=85].drop_duplicates(["mod","side","Alvo"])
best=h.sort_values("Alvo").groupby(["mod","side"]).tail(1).sort_values("mod").reset_index(drop=True)
slots=best.groupby("mod").agg(tpb=("Alvo",lambda s:0.0)).reset_index()
tpB={};tpS={}
for _,r in best.iterrows():
    (tpB if r.side>0 else tpS)[int(r["mod"])]=r.Alvo
mods=sorted(set(best["mod"].astype(int)))
print("horarios distintos:",len(mods)," linhas horario/lado:",len(best))
def run(rows_mod,rows_side,rows_tp,rows_tpneg,trend,filt,levels,dist,slip):
    return run_sched(op,hi,lo,cl,mod,day,np.array(rows_mod,dtype=np.int64),np.array(rows_side,dtype=np.float64),np.array(rows_tp,dtype=np.float64),
                     1 if levels>0 else 0,levels,2.0,float(dist),5,5.0,float(slip),0.5,0.2,1075,0.0,trend,np.array(rows_tpneg,dtype=np.float64),filt)
half=nd//2
def show(name,r):
    nb,nw,pnl,worst,dd,fo,ml,pdy=r
    print(f"  {name:44s} ops {nb:5d} acerto {nw/max(nb,1)*100:5.1f}% R$ {pnl:9.0f} (1a {pdy[:half].sum():8.0f} | 2a {pdy[half:].sum():8.0f}) pior {worst:7.0f} dd {dd:7.0f} 17:55={fo}")
rm=list(best["mod"].astype(int)); rs=list(best.side); rt=list(best.Alvo); rz=[0.0]*len(rm)
# modo "tendencia": 1 linha por horario; alvo do lado da tendencia se existir, senao o do outro lado
um=mods; ut=[tpB.get(m,tpS.get(m,100.0)) for m in um]; un=[tpS.get(m,tpB.get(m,100.0)) for m in um]; us=[0.0]*len(um)
for slip in (0,5):
  for levels,dist in ((0,0),(2,200),(2,400)):
    print(f"\n=== derrapagem {slip} pts | recuperacao {'nenhuma' if levels==0 else f'por pontos {dist} (2 niveis x2)'} ===")
    show("A) lado da tabela, sem filtro", run(rm,rs,rt,rz,t_ema200,0,levels,dist,slip))
    for nm,tr in TR.items():
        show(f"B) lado da tabela SO se a favor da tendencia [{nm}]", run(rm,rs,rt,rz,tr,1,levels,dist,slip))
        show(f"C) SEMPRE na tendencia [{nm}] (alvo da tabela)", run(um,us,ut,un,tr,2,levels,dist,slip))
        show(f"D) lado da tabela SO se CONTRA a tendencia [{nm}]", run(rm,rs,rt,rz,tr,3,levels,dist,slip))

print("\n\n######## POR ANO: C) sempre na tendencia do dia (vs abertura), derrapagem 5 pts ########")
yr = pd.Series(d.day.values).groupby(day).first().dt.year.values
mo = pd.Series(d.day.values).groupby(day).first().dt.to_period("Q").astype(str).values
for levels,dist in ((0,0),(2,200)):
    r = run(um,us,ut,un,t_day,2,levels,dist,5)
    pdy=r[7]; print("recuperacao", "nenhuma" if levels==0 else "por pontos 200 (2 niveis x2)", "| total", round(r[2]), "| pior cesto", round(r[3]), "| dd", round(r[4]))
    print("  por ano:", {int(y): round(pdy[yr==y].sum()) for y in sorted(set(yr))})
    print("  por trimestre:", {q: round(pdy[mo==q].sum()) for q in sorted(set(mo))})
    print("  dias positivos:", round((pdy[pdy!=0]>0).mean()*100,1), "%  | pior dia R$", round(pdy.min()))
# placebo: tendencia invertida
r = run(um,us,ut,un,-t_day,2,2,200,5); print("PLACEBO tendencia invertida (rec 200, 5 pts): total", round(r[2]), "pior", round(r[3]))
# sem filtro de horario? mesma regra em horarios aleatorios (placebo de horario): 61 horarios aleatorios entre 09:15-17:25
rng=np.random.default_rng(5); tot=[]
for k in range(30):
    ms=sorted(rng.choice(np.arange(555,1045,5),size=len(um),replace=False))
    rr=run(ms,[0.0]*len(ms),[100.0]*len(ms),[100.0]*len(ms),t_day,2,2,200,5); tot.append(rr[2])
print("PLACEBO horarios aleatorios (mesma regra, alvo 100, rec 200, 5 pts), 30 sorteios: media", round(np.mean(tot)), "min", round(min(tot)), "max", round(max(tot)))

print("\n######## PLACEBO SEM RECUPERACAO (tendencia do dia, alvo 100, derrapagem 5 pts) ########")
rng=np.random.default_rng(7); tot=[]
for k in range(60):
    ms=sorted(rng.choice(np.arange(555,1045,5),size=len(um),replace=False))
    rr=run(ms,[0.0]*len(ms),[100.0]*len(ms),[100.0]*len(ms),t_day,2,0,0,5); tot.append(rr[2])
tot=np.array(tot); print("horarios aleatorios: media", round(tot.mean()), "min", round(tot.min()), "max", round(tot.max()), "| tabela real:", 5997, "| percentil da tabela:", round((tot<5997).mean()*100), "%")
