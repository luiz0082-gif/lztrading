import json,os
d='MQL5/Experts/QuatroVelas_B3/presets/'
src=[l for l in open(d+'QuatroVelas_B3_WIN.set',encoding='utf-16').read().splitlines()]
P={'A_semRaso':{'InpUseMinMove':'false'},
   'B_stopVela1':{'InpUseStopLoss':'true'},
   'C_semRaso_stopVela1':{'InpUseMinMove':'false','InpUseStopLoss':'true'}}
for n,ov in P.items():
    out=[]
    for l in src:
        if '=' in l and not l.startswith(';'):
            k=l.split('=',1)[0]
            if k in ov: l=f'{k}={ov[k]}'
        out.append(l)
    out[0]='; QuatroVelas_B3 v1.00 - WIN M1 - '+n
    open(d+f'QuatroVelas_B3_WIN_{n}.set','w',encoding='utf-16',newline='').write('\r\n'.join(out)+'\r\n')
g=json.load(open('tools/qv/grade_win15.json')); g['from']='2026.10.15'; g['to']='2026.11.24'; g['tests']=[]
for n in P:
    f=open(d+f'QuatroVelas_B3_WIN_{n}.set',encoding='utf-16').read().splitlines()
    b={l.split('=',1)[0]:l.split('=',1)[1] for l in f if '=' in l and not l.startswith(';')}
    b['InpShowPanel']='false'; b['InpCsv']='false'
    g['tests'].append({'name':'P_'+n,'params':b})
json.dump(g,open('tools/qv/grade_win_presets.json','w'),indent=1)
