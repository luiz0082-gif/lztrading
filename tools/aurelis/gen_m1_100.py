"""100 combinacoes aleatorias (seed fixa) para AURELIS_B3 em M1 com 1 contrato. Janela 2026.10.26-2026.11.13. Limites em R$ valem para 1 contrato (R$0,20/ponto)."""
import json, random
random.seed(20261118)
SPACE = {
 'InpMinSetupScore': ['55.0','62.0','70.0'], 'InpMinTargetATR': ['0.6','0.8','1.2'], 'InpMinSpaceATR': ['0.6','0.8','1.2'],
 'InpMinEfficiency': ['0.35','0.45','0.55'], 'InpMinImpulseATR': ['0.6','0.8','1.0'], 'InpMaxPullback': ['0.7','0.78','0.85'],
 'InpMaxLossMoney': ['40.0','70.0','100.0','150.0'], 'InpBreakEvenStartMoney': ['8.0','16.0','24.0'],
 'InpTrailStartMoney': ['8.0','16.0','24.0','40.0'],
 'InpTrailTiers': ['16:60;32:60;64:50;160:40;320:35;640:30','24:60;48:60;96:50;240:40;480:35;960:30','8:60;16:60;32:50;80:40;160:35;320:30'],
 'InpMaxHoldMinutesM1': ['15','30','45','90'], 'InpTrailingOverrideTP': ['true','false'], 'InpRRMultiple': ['1.5','2.0','3.0'],
 'InpCooldownM1Minutes': ['0','3','6','10'], 'InpMaxSpreadPointsM1': ['10','15','25'],
 'InpDailyTargetMoney': ['100.0','200.0','400.0','OFF'], 'InpTradeEndHour': ['15','16','17'], 'InpTradeStartHour': ['9','10'],
}
seen=set(); jobs=[]
while len(jobs)<100:
    o={k:random.choice(v) for k,v in SPACE.items()}
    if o['InpDailyTargetMoney']=='OFF': o['InpDailyTargetMoneyEnabled']='false'; o['InpDailyTargetMoney']='150.0'
    else: o['InpDailyTargetMoneyEnabled']='true'
    o['InpTradeStartMinute']='15' if o['InpTradeStartHour']=='9' else '0'
    o['InpTradeEndMinute']='15' if o['InpTradeEndHour']=='17' else '0'
    o['InpContracts']='1'
    k=json.dumps(o,sort_keys=True)
    if k in seen: continue
    seen.add(k); jobs.append(dict(tag='M%03d'%len(jobs),a='2026.10.26',b='2026.11.13',period='M1',dep=700,over=o,keep=False))
json.dump(jobs,open('jobs_m1_100.json','w')); print(len(jobs))
