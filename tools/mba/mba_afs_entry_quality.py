#!/usr/bin/env python3
"""ApexFlow: o que separa entrada boa de entrada que fica presa? Eventos do sinal A (ticks reais Raw, XAUUSD) com
custo FP (spread 25 fixo, latencia 100 ms). Resultado por evento (janela 15 min, sem SL): TP (45 pts liquidos) antes de adverso>=150 pts."""
import sys, glob, numpy as np, pandas as pd
sys.stdout.reconfigure(encoding='utf-8')
B="C:/Users/luiz_/AppData/Roaming/MetaQuotes/Terminal/Common/Files/MarketBehaviorAnalyzer/Raw_Trading_Ltd/XAUUSD/LIVE/RAW_TICKS"
d=pd.concat([pd.read_csv(f,usecols=['time_msc','bid','ask']) for f in sorted(glob.glob(B+"/raw_ticks_part*.csv"))])
d=d.drop_duplicates(['time_msc','bid','ask']).sort_values('time_msc',kind='stable'); d=d[(d.bid>0)&(d.ask>d.bid)]
t=d.time_msc.to_numpy(np.int64); mid=((d.bid+d.ask)/2).to_numpy()/0.01; bid=d.bid.to_numpy()/0.01; n=len(t)
mn=t//60000; df=pd.DataFrame({'mn':mn,'m':mid}); g=df.groupby('mn').m
o=g.transform('first').to_numpy(); hi=g.cummax().to_numpy(); lo=g.cummin().to_numpy()
M=df.groupby('mn').agg(h=('m','max'),l=('m','min'),c=('m','last'),o=('m','first')); M['pc']=M.c.shift(1)
M['tr']=np.maximum.reduce([M.h-M.l,(M.h-M.pc).abs().fillna(0),(M.l-M.pc).abs().fillna(0)]); M['atr']=M.tr.rolling(14,min_periods=14).mean().shift(1)  # ATR so de barras fechadas
atr=M.atr.reindex(mn).to_numpy(); 
# trend de 5 barras fechadas M1: close[-1]-close[-6]
M['tr5']=M.c.shift(1)-M.c.shift(6); tr5=M.tr5.reindex(mn).to_numpy()
# eventos sinal A
ch=np.flatnonzero(np.diff(bid)!=0)+1; sg=np.sign(np.diff(bid)[ch-1]); k=np.arange(3,len(ch))
same=(sg[k]==sg[k-1])&(sg[k-1]==sg[k-2])&(sg[k-2]==sg[k-3]); span=t[ch[k]]-t[ch[k-3]]
vel=np.abs(bid[ch[k]]-bid[ch[k-3]])/np.maximum(span,1)*1000; ok=same&(span<=1500)&(vel>=20)
ev=ch[k][ok]; sd=sg[k][ok]
keep=[];last=-10**15
for i,x in enumerate(ev):
    if t[x]-last>=10000: keep.append(i); last=t[x]
ev=ev[keep]; sd=sd[keep].astype(int); print('eventos (>=10s entre si):',len(ev))
HALF=12.5; COST=25; TP=45; ADV=150; WIN_MS=15*60*1000; LAT=100
res=[]
for i,s in zip(ev,sd):
    j0=np.searchsorted(t,t[i]+LAT); 
    if j0>=n-2 or np.isnan(atr[i]) or atr[i]<=0: res.append(None); continue
    j1=np.searchsorted(t,t[j0]+WIN_MS); 
    if j1>=n: res.append(None); continue
    e=mid[j0]; path=(mid[j0:j1]-e)*s            # favoravel>0 (em pontos de mid)
    tp=np.flatnonzero(path>=TP+COST); ad=np.flatnonzero(path<=-ADV)
    ft=tp[0] if len(tp) else 10**9; fa=ad[0] if len(ad) else 10**9
    out=1 if ft<fa else (-1 if fa<10**9 else 0)   # 1=TP antes do adverso, -1=adverso fundo primeiro, 0=aberta
    # features no instante do sinal (vela corrente)
    rng=max(hi[i]-lo[i],1e-9)
    res.append((t[i],s,out,path.min(),path[-1]-COST,(mid[i]-o[i])*s/atr[i],((mid[i]-lo[i])/rng if s>0 else (hi[i]-mid[i])/rng),(hi[i]-lo[i])/atr[i],tr5[i]*s/atr[i] if not np.isnan(tr5[i]) else np.nan))
R=pd.DataFrame([r for r in res if r],columns=['t','s','out','mae','fin','f_candle','f_pos','f_ext','f_trend5'])
R['day']=pd.to_datetime(R.t,unit='ms').dt.normalize(); R['half']=(R.day>=sorted(R.day.unique())[len(R.day.unique())//2]).astype(int)
R.to_pickle('docs/relatorios/mba/xau_trend_pullback/afs_entry_quality.pkl')
print('N',len(R),' resultado: TP-antes',(R.out==1).mean().round(3),' adverso-fundo',(R.out==-1).mean().round(3),' aberta',(R.out==0).mean().round(3),' fin_med(pts liq.)',R.fin.mean().round(1))
pd.set_option('display.width',200)
for f in ['f_candle','f_pos','f_ext','f_trend5']:
    q=pd.qcut(R[f],5,duplicates='drop'); 
    T=R.groupby(q,observed=True).agg(N=('out','size'),tp=('out',lambda x:(x==1).mean()),deep=('out',lambda x:(x==-1).mean()),mae_med=('mae','median'),fin=('fin','mean')).round(3)
    T2=R.assign(q=q).pivot_table(index='q',columns='half',values='out',aggfunc=lambda x:(x==-1).mean(),observed=True).round(3)
    print('\n==',f); print(T.join(T2.add_prefix('deep_h')))
