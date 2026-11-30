#!/usr/bin/env python3
"""XAUUSD M1 (Raw Trading, 2026-03..10): tendencia M5 + recuo + retomada. Mede retorno liquido a horizonte fixo.
Hipotese H: entrar na retomada apos recuo em tendencia tem retorno liquido (apos custo) > baseline 'em tendencia' > 0.
Falsificacao: retorno liquido <= 0 apos custo OU nao melhor que baseline/placebo OU nao se repete na validacao."""
import sys, itertools, numpy as np, pandas as pd
sys.path.insert(0,'tools/mba'); import mba_report as r
sys.stdout.reconfigure(encoding='utf-8')
import glob
BR,SYM=sys.argv[1],sys.argv[2]; START=sys.argv[3] if len(sys.argv)>3 else '2026-01-01'
B=f"C:/Users/luiz_/AppData/Roaming/MetaQuotes/Terminal/Common/Files/MarketBehaviorAnalyzer/{BR}/{SYM}/LIVE"
_raw=pd.read_csv(glob.glob(B+"/CANDLES/candles_M1_part001.csv")[0],nrows=200,dtype=str)
DEC=int(_raw.close.str.split(".").str[1].str.len().max()); PT=10.0**(-DEC)
m=r.load_candles(B,'M1'); m=m[m.t>=START].set_index('t').sort_index()
SPM=float(m.spread_avg_points.dropna().median()); COSTS=(round(SPM,1),round(2*SPM,1))   # 1x e 2x spread mediano (pts do simbolo)
m=m[~m.index.duplicated()]
o,h,l,c=[m[k].to_numpy()/PT for k in ('open','high','low','close')]   # em pontos de 0.01
t=m.index.to_numpy(); n=len(m)
# ATR M1(14)
pc=np.r_[c[0],c[:-1]]; tr=np.maximum.reduce([h-l,np.abs(h-pc),np.abs(l-pc)]); atr1=pd.Series(tr).rolling(14,min_periods=14).mean().to_numpy()
# M5 a partir do M1 (barras fechadas), EMA20/50, ATR5
m5=m.resample('5min',label='left',closed='left').agg({'open':'first','high':'max','low':'min','close':'last'}).dropna()
c5=m5.close.to_numpy()/PT; e20=pd.Series(c5).ewm(span=20,adjust=False).mean().to_numpy(); e50=pd.Series(c5).ewm(span=50,adjust=False).mean().to_numpy()
h5=m5.high.to_numpy()/PT; l5=m5.low.to_numpy()/PT; pc5=np.r_[c5[0],c5[:-1]]
atr5=pd.Series(np.maximum.reduce([h5-l5,np.abs(h5-pc5),np.abs(l5-pc5)])).rolling(14,min_periods=14).mean().to_numpy()
idx5=m5.index.to_numpy()
# estado M5 conhecido no minuto i: ultima barra M5 cuja abertura+5min <= t_i
pos5=np.searchsorted(idx5, t - np.timedelta64(5,'m'), side='right')-1
def trend_state(k):
    s=np.zeros(n,int)
    ok=pos5>=55
    j=np.clip(pos5,0,len(c5)-1)
    up=(e20[j]>e50[j])&(c5[j]>e50[j])&((e50[j]-e50[np.clip(j-6,0,None)])>0)&((e20[j]-e50[j])>=k*atr5[j])
    dn=(e20[j]<e50[j])&(c5[j]<e50[j])&((e50[j]-e50[np.clip(j-6,0,None)])<0)&((e50[j]-e20[j])>=k*atr5[j])
    s[ok&up]=1; s[ok&dn]=-1; return s
day=pd.DatetimeIndex(t).normalize(); days=np.array(sorted(set(day))); cut=days[int(len(days)*0.6)]
dayid=pd.factorize(day)[0]
def setups(ts,D,sw=30,rec=10):
    """indices i (fechamento da barra de gatilho); entrada em open[i+1]."""
    out=[]; last=-10**9
    for i in range(sw+14,n-1):
        s=ts[i]
        if s==0 or i-last<15 or np.isnan(atr1[i]): continue
        if (t[i+1]-t[i])>np.timedelta64(2,'m'): continue
        w0=i-sw
        if s==1:
            k=w0+int(np.argmax(h[w0:i+1])); lo=l[k:i+1]; depth=h[k]-lo.min(); kl=k+int(np.argmin(lo))
            trig=c[i]>h[i-1] and c[i]>o[i] and (i-kl)<=rec
        else:
            k=w0+int(np.argmin(l[w0:i+1])); hi=h[k:i+1]; depth=hi.max()-l[k]; kh=k+int(np.argmax(hi))
            trig=c[i]<l[i-1] and c[i]<o[i] and (i-kh)<=rec
        if trig and depth>=D*atr1[i] and k<i-1: out.append(i); last=i
    return np.array(out,int)
def baseline(ts,gap=15):
    out=[]; last=-10**9
    for i in range(60,n-1):
        if ts[i]!=0 and i-last>=gap and (t[i+1]-t[i])<=np.timedelta64(2,'m'): out.append(i); last=i
    return np.array(out,int)
def outcome(ix,ts,H,cost,flip=False):
    keep=ix[ix+1+H<n]; e=o[keep+1]; x=c[keep+H]            # sai no fechamento da barra i+H
    ok=(t[keep+H]-t[keep+1])<=np.timedelta64(H+3,'m'); keep=keep[ok]; e=e[ok]; x=x[ok]
    sd=ts[keep]*(-1 if flip else 1); net=sd*(x-e)-cost
    mae=np.array([(sd[j]*(e[j]-(l[k+1:k+1+H].min() if sd[j]==1 else h[k+1:k+1+H].max())))*1 for j,k in enumerate(keep)])
    mae=np.array([(e[j]-l[k+1:k+1+H].min()) if sd[j]==1 else (h[k+1:k+1+H].max()-e[j]) for j,k in enumerate(keep)])
    return keep,net,mae
def summ(keep,net,mae):
    if len(net)<30: return dict(N=len(net))
    d=dayid[keep]; ud=np.unique(d); rng=np.random.default_rng(1)
    by=[net[d==u] for u in ud]; boots=[np.concatenate([by[j] for j in rng.integers(0,len(by),len(by))]).mean() for _ in range(400)]
    return dict(N=len(net),mean=net.mean(),med=np.median(net),pos=(net>0).mean(),lo=np.percentile(boots,2.5),hi=np.percentile(boots,97.5),mae90=np.percentile(mae,90))
rows=[]; K=(0.0,0.5); DS=(1,2,3); HS=(15,30,60)
for k in K:
    ts=trend_state(k)
    base_ix=baseline(ts)
    for D in DS:
        ix=setups(ts,D)
        for H in HS:
            for cost in COSTS:
                for name,ixx,flip in (('SETUP',ix,False),('PLACEBO_INV',ix,True),('BASE_TREND',base_ix,False)):
                    for per in ('treino','valid'):
                        sel=ixx[(t[ixx]<np.datetime64(cut))] if per=='treino' else ixx[(t[ixx]>=np.datetime64(cut))]
                        kp,nt,ma=outcome(sel,ts,H,cost,flip)
                        rows.append(dict(k=k,D=D,H=H,cost=cost,grupo=name,periodo=per,**summ(kp,nt,ma)))
R=pd.DataFrame(rows); R.insert(0,'sym',SYM); R.to_csv(f'docs/relatorios/mba/xau_trend_pullback/multi_{SYM}.csv',index=False)
print(SYM,'ponto',PT,'spread_med',SPM,'atr1_med',np.nanmedian(atr1),'dias',len(days),days[0].date(),days[-1].date(),'corte treino/valid',pd.Timestamp(cut).date(),'combos testados',len(R)//ds if (ds:=1) else 0)
pd.set_option('display.width',200)
for cost in COSTS:
    print(f'\n=== custo {cost} pts (liquido, pontos 0.01) ===')
    p=R[R.cost==cost].pivot_table(index=['k','D','H'],columns=['grupo','periodo'],values='mean')
    print(p.round(1).to_string())
print('\nN setups (k,D):'); print(R[(R.grupo=='SETUP')&(R.cost==25)&(R.H==15)].pivot_table(index=['k','D'],columns='periodo',values='N').to_string())
