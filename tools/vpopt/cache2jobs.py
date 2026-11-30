r"""Extrai os parametros das passadas do cache .opt do MT5 (layout: sentinela + 67 colunas de 8 bytes) e gera jobs OOS/IS para vp_batch."""
import struct, json, sys
F=r'C:\ClearMM_Tester\Tester\cache\VantagePulse_B3_v1.09.WINZ26_R.M1.20261013.20261105.41.2323849D2009A5CB2A1C25A1E0D3E9C0.opt'
d=open(F,'rb').read(); mx=struct.pack('<d',1.7976931348623157e308)
pos=[];i=d.find(mx)
while i>=0: pos.append(i); i=d.find(mx,i+1)
INT={9:'InpFastWindowMs',10:'InpMidWindowMs',11:'InpSlowWindowMs',12:'InpMinFastTicks',13:'InpMinMidTicks',24:'InpCooldownMs',25:'InpMaxSpreadPoints',35:'InpStopType',38:'InpTimeExitSeconds'}
BOOL={21:'InpUseReportedTradeFlags',26:'InpUseTakeProfit',28:'InpUseTrailing',32:'InpUseOppositeSignalExit',37:'InpUseTimeExit'}
DBL={14:'InpMinFastMovePoints',15:'InpMinMidMovePoints',16:'InpMinFastEfficiency',17:'InpMinDirectionalConsistency',18:'InpMinSignalScore',19:'InpMaxMidCounterMovePts',20:'InpMaxSlowCounterMovePts',22:'InpMinMidRegimeEfficiency',23:'InpMinSlowRegimeEfficiency',27:'InpTakeProfitPoints',29:'InpTrailArmPoints',30:'InpTrailDistancePoints',31:'InpTrailPeakPercent',33:'InpOppositeExitScore',34:'InpOppositeExitMinPoints',36:'InpStopPoints',39:'InpTimeExitMinPoints'}
rows=[]
for p in pos:
    if p+536>len(d): continue
    q=struct.unpack_from('<67q',d,p); f=struct.unpack_from('<67d',d,p)
    o={}
    for c,k in INT.items(): o[k]=q[c]
    for c,k in BOOL.items(): o[k]='true' if q[c] else 'false'
    for c,k in DBL.items(): o[k]=round(f[c],4)
    rows.append((f[1],q[41],o))
rows.sort(key=lambda r:-r[0])
seen=set(); top=[]
for cr,pid,o in rows:
    key=json.dumps(o,sort_keys=True)
    if key in seen: continue
    seen.add(key); top.append((cr,pid,o))
json.dump([dict(crit=c,pid=p,over=o) for c,p,o in top],open('cache_passes.json','w'))
print(len(rows),len(top))
N=int(sys.argv[1]) if len(sys.argv)>1 else 40
a,b,pref=sys.argv[2],sys.argv[3],sys.argv[4]
jobs=[dict(tag='%s%03d'%(pref,i),a=a,b=b,over=o) for i,(c,p,o) in enumerate(top[:N])]
json.dump(jobs,open('jobs_%s.json'%pref,'w'))
for i,(c,p,o) in enumerate(top[:6]): print(i,c,{k:v for k,v in o.items()})
