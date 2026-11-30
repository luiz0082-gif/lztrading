import json,sys,collections
R=[json.loads(l) for l in open(sys.argv[1])]
t=collections.defaultdict(dict)
for r in R:
    p=r['tag'].split('_',2); t[p[2]][p[1]]=r
COST=0.5
rows=[]
for k,d in t.items():
    s=0;cells=[];ok=True;worst=0;ops=0;fw=0;fn=0;cn=0;cg=0
    for w in ('W1','W2','W3'):
        r=d.get(w)
        if not r or r.get('err') or r.get('ops') is None: cells.append('   falhou     ');ok=False;continue
        e=r['net']-COST*r['ops']; s+=e; ops+=r['ops']
        F=r.get('FADE',{});C=r.get('CONTINUATION',{})
        if F.get('worst') is not None: worst=min(worst,F['worst'])
        if C.get('worst') is not None: worst=min(worst,C['worst'])
        fn+=F.get('n',0);fw+=F.get('win',0);cn+=C.get('n',0);cg+=C.get('gross_ticks',0)
        cells.append('%6.0f %4d'%(e,r['ops']))
    rows.append((s,k,cells,worst,ops,fw,fn,cn,cg,ok))
rows.sort(reverse=True)
print('%-10s %-12s %-12s %-12s | %7s  pior   fade(g/n)  cont(n,ticks)'%('var','W1','W2','W3','soma'))
for s,k,c,wo,ops,fw,fn,cn,cg,ok in rows:
    print('%-10s %s | %7.0f %6.0f  %4d/%-4d  %3d %5.0f'%(k,' | '.join(c),s,wo,fw,fn,cn,cg))
