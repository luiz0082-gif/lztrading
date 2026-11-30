import json, os
H=os.path.dirname(os.path.abspath(__file__)); L=[]
P3=dict(InpMaxPerSide='3',InpMaxPositions='6'); V6=dict(InpStepXAU='5',InpTurnXAU='6'); R1=dict(InpMinMove='1.0')
st=lambda v: dict(InpUseStopPoints='true',InpStopPointsXAU=str(v)); tk=lambda v: dict(InpTakeXAU=str(v))
TR=dict(InpUseTakePoints='false',InpUseTrailing='true',InpTrailOnXAU='15',InpPullXAU='5'); CE=dict(InpCloseAtEnd='true'); EOD=dict(InpEodAtivo='true',InpEodHora='22',InpEodMinuto='45')
M5=dict(TF='5'); M15=dict(TF='15')
def t(n,*ds):
    p={}; [p.update(d) for d in ds]; L.append({'n':n,'p':p})
t('3/lado alvo 15',P3,tk(15)); t('3/lado trailing 15/5',P3,TR); t('3/lado alvo 5 M5',P3,tk(5),M5); t('3/lado raso1 volta6 alvo 10',P3,R1,V6,tk(10))
t('stop 20 alvo 15',st(20),tk(15)); t('stop 30 alvo 5',st(30),tk(5)); t('stop 20 alvo 5 M5 volta6',st(20),tk(5),M5,V6); t('stop 20 trailing15/5 M5 volta6',st(20),TR,M5,V6); t('stop 50 alvo 10',st(50),tk(10))
t('fecha no fim M5 volta6 alvo 15',CE,M5,V6,tk(15)); t('fecha no fim M15 volta6 60s alvo 25',CE,M15,V6,dict(InpMinIntervalMs='60000'),tk(25))
t('22:45 3/lado alvo 15',EOD,P3,tk(15)); t('stop 20 raso1 so perna M15 v6 alvo 25',st(20),R1,dict(InpTradePullback='false'),M15,V6,tk(25)); t('stop 20 3/lado raso1 volta6 alvo 10',st(20),P3,R1,V6,tk(10))
json.dump(L,open(H+'/hft50_f2.json','w'),indent=1); print(len(L))
