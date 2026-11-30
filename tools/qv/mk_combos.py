import json, random
random.seed(20261124)
N=24
on=lambda k,v:{k:str(v)}
D={
'TF':["M1"],
'VELAS':[on("InpLookback",v) for v in (3,5,8,10,15,20,30)],
'ESTIC':[{"InpUseMinDepth":"false"}]+[{"InpUseMinDepth":"true","InpMinDepth":str(v)} for v in (0.5,1.0,1.5,2.0,2.6)],
'RASO':[{"InpUseMinMove":"false"},{"InpUseMinMove":"false"}]+[{"InpUseMinMove":"true","InpMinMove":str(v)} for v in (0.3,0.5,0.8,1.2)],
'4A':[{"InpNetDirection":"true"},{"InpNetDirection":"false"}],
'ALVO':[{"InpUseTrailing":"false","InpUseTakePoints":"true","InpFixTakeWDO":str(v)} for v in (1.5,3,5,7,10,15)]+[{"InpTakeWDO":str(v),"InpPullWDO":"0.5"} for v in (1.5,3,5,8)],
'STOP':[{}]*3+[{"InpUseStopLoss":"true"}]+[{"InpUseStopPoints":"true","InpStopPointsWDO":str(v)} for v in (6,10,15,25)]+[{"InpUseStopMoney":"true","InpStopMoney":str(v)} for v in (100,200)],
'SINAL':[{"InpNewSignal":"0"},{"InpNewSignal":"0"},{"InpNewSignal":"1","InpMaxPositions":"3"},{"InpNewSignal":"2"}],
'HORA':[{},{"InpEndHour":"12","InpEndMinute":"30"},{"InpEndHour":"15","InpEndMinute":"0"},{"InpStartHour":"10","InpStartMinute":"0"},{"InpStartHour":"10","InpStartMinute":"0","InpEndHour":"15","InpEndMinute":"0"}],
'DIA':[{},{},{"InpUseDailyGoal":"true","InpDailyGoal":"150"},{"InpUseDailyGoal":"true","InpDailyGoal":"400"},{"InpUseDailyLoss":"true","InpDailyLoss":"200"}],
}
col={}
for k,v in D.items():
    c=[i%len(v) for i in range(N)]; random.shuffle(c); col[k]=c
g=json.load(open('tools/qv/grade_v2wdo15.json')); tests=[]
for i in range(N):
    p={}; lab={}
    for k,v in D.items():
        x=v[col[k][i]]; lab[k]=x if k=='TF' else ('-' if not x else ' '.join(f"{a[3:]}={b}" for a,b in x.items()))
        if k!='TF': p.update(x)
    tests.append({"name":f"C{i+1:02}","params":p,"period":lab['TF'],"lab":lab})
g['tests']=tests; g['base'].update({"InpAllowBuy":"true","InpAllowSell":"true"}); json.dump(g,open('tools/qv/grade_combo24.json','w'),indent=1)
print(len(tests),tests[0])
