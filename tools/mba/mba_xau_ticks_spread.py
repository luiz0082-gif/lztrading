#!/usr/bin/env python3
"""XAUUSD ticks reais (Raw Trading, RAW_TICKS): existe edge direcional em 1-30 s depois de custo (spread real + latencia)?
Sinais: A = sequencia tipo EA (>=4 mudancas de bid mesmo sentido, <=1500ms, >=20 pts/s); S = spike |dBid| >= X pts em W ms.
Cada sinal: CONT (a favor) e FADE (contra). Entrada no ask/bid do tick em t+L; saida no bid/ask do tick em t+L+h. Cooldown 1 s."""
import sys, glob, numpy as np, pandas as pd
sys.stdout.reconfigure(encoding='utf-8')
B="C:/Users/luiz_/AppData/Roaming/MetaQuotes/Terminal/Common/Files/MarketBehaviorAnalyzer/Raw_Trading_Ltd/XAUUSD/LIVE/RAW_TICKS"
fs=sorted(glob.glob(B+"/raw_ticks_part*.csv")); print('arquivos',len(fs))
d=pd.concat([pd.read_csv(f,usecols=['time_msc','bid','ask','flags','source'],dtype={'source':str}) for f in fs])
print('linhas',len(d),'fontes',d.source.value_counts().to_dict())
d=d.drop_duplicates(['time_msc','bid','ask']).sort_values('time_msc',kind='stable'); d=d[(d.bid>0)&(d.ask>d.bid)]
t=d.time_msc.to_numpy(np.int64); bid=d.bid.to_numpy()/0.01; ask=d.ask.to_numpy()/0.01; n=len(t)
dt=pd.to_datetime(t,unit='ms'); day=pd.factorize(dt.normalize())[0]; days=pd.DatetimeIndex(dt.normalize()).unique()
print('ticks',n,'de',dt[0],'a',dt[-1],'dias',len(days),'spread med/p90 pts',np.median(ask-bid),np.percentile(ask-bid,90))
gaps=np.diff(t); print('gaps>10s:',(gaps>10000).sum(),' >5min:',(gaps>300000).sum(),' mediana intervalo ms',np.median(gaps))
half=len(days)//2; first=day<half
def thin(ix,gap=1000):
    out=[];last=-10**15
    for i in ix:
        if t[i]-last>=gap: out.append(i); last=t[i]
    return np.array(out,int)
# sinal A
ch=np.flatnonzero(np.diff(bid)!=0)+1; sg=np.sign(np.diff(bid)[ch-1]); k=np.arange(3,len(ch))
same=(sg[k]==sg[k-1])&(sg[k-1]==sg[k-2])&(sg[k-2]==sg[k-3])
span=t[ch[k]]-t[ch[k-3]]; mv=np.abs(bid[ch[k]]-bid[ch[k-3]]); vel=mv/np.maximum(span,1)*1000
okA=same&(span<=1500)&(vel>=20)&((t[ch[k]]-t[ch[k]-1])>=0)
sigA=thin(ch[k][okA]); sideA=np.sign(bid[sigA]-bid[np.maximum(sigA-1,0)])  # placeholder, recalculado abaixo
sideA=sg[k][okA][np.isin(ch[k][okA],sigA)]
sigs={'A_ea':(sigA,sideA)}
for W in (500,2000):
    j=np.searchsorted(t,t-W,side='left'); mvW=bid-bid[np.minimum(j,n-1)]
    for X in (20,40,80):
        trig=np.flatnonzero((np.abs(mvW)>=X)&(np.r_[False,np.abs(mvW[:-1])<X]))
        ix=thin(trig); sigs[f'S_W{W}_X{X}']=(ix,np.sign(mvW[ix]))
# baseline aleatorio
rnd=thin(np.arange(60,n-1,50)); rs=np.random.default_rng(3).choice([-1,1],len(rnd)); sigs['RANDOM']=(rnd,rs)
def fwd(ix,sd,L,h):
    j0=np.searchsorted(t,t[ix]+L,side='left'); j1=np.searchsorted(t,t[ix]+L+h,side='left'); ok=j1<n
    ix,sd,j0,j1=ix[ok],sd[ok],j0[ok],j1[ok]
    lg=sd>0; net=np.where(lg,bid[j1]-ask[j0],bid[j0]-ask[j1]); return ix,net
def stats(ix,net):
    if len(net)<200: return None
    dd=day[ix]; u=np.unique(dd); rng=np.random.default_rng(1); by=[net[dd==x] for x in u]
    bs=[np.concatenate([by[q] for q in rng.integers(0,len(by),len(by))]).mean() for _ in range(300)]
    return net.mean(),np.percentile(bs,2.5),np.percentile(bs,97.5)

sp=ask-bid
print('spread pts pctis:',{q:float(np.percentile(sp,q)) for q in (1,5,10,25,50,75,90)},'pct<=5:',float((sp<=5).mean()),'pct<=7:',float((sp<=7).mean()))
def fwd2(ix,sd,L,h,maxsp):
    j0=np.searchsorted(t,t[ix]+L,side='left'); j1=np.searchsorted(t,t[ix]+L+h,side='left'); ok=(j1<n)
    j0c=np.minimum(j0,n-1); ok&=(sp[j0c]<=maxsp)
    ix,sd,j0,j1=ix[ok],sd[ok],j0[ok],j1[ok]; lg=sd>0
    net=np.where(lg,bid[j1]-ask[j0],bid[j0]-ask[j1])
    mid0=(bid[j0]+ask[j0])/2; mid1=(bid[j1]+ask[j1])/2; gr=np.where(lg,mid1-mid0,mid0-mid1)
    return ix,net,gr,sp[j0],sp[j1]
rows=[]
for name in ('A_ea','S_W500_X20','S_W500_X40'):
    ix,sd=sigs[name]
    for L in (0,250):
        for h in (1000,3000,10000):
            for ms in (99,7,5):
                i2,net,gr,s0,s1=fwd2(ix,sd,L,h,ms)
                for per,msk in (('h1',first[i2]),('h2',~first[i2])):
                    st=stats(i2[msk],net[msk])
                    if st: rows.append((name,L,h//1000,ms,per,int(msk.sum()),st[0],st[1],st[2],gr[msk].mean(),s0[msk].mean(),s1[msk].mean()))
R=pd.DataFrame(rows,columns=['sinal','lat','h_s','max_sp','per','N','net','lo','hi','gross_mid','sp_in','sp_out']).round(2)
R.to_csv('docs/relatorios/mba/xau_trend_pullback/ticks_hft_xau_spread.csv',index=False)
pd.set_option('display.width',220); pd.set_option('display.max_rows',500)
w=R.pivot_table(index=['sinal','lat','h_s','max_sp'],columns='per',values=['net','lo','N','gross_mid','sp_out']).round(1); w.columns=['_'.join(c) for c in w.columns]
print(w.to_string())
print('NET>0 nos 2 periodos:'); print(w[(w.net_h1>0)&(w.net_h2>0)].to_string())
