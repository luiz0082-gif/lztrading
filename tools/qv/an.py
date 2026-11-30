import json,sys
g={t['name']:t for f in sys.argv[2:] for t in json.load(open(f))['tests']}
R=[json.loads(l) for l in open(sys.argv[1])]
for r in sorted(R,key=lambda r:-r.get('net',-9e9)):
    if 'erro' in r or not r.get('trades'): print(r['name'],r.get('erro','0 ops'),g[r['name']].get('lab')); continue
    l=g[r['name']].get('lab',{}); s=' | '.join(f"{v}".replace('Use','').replace('InpX','') for v in l.values())
    print(f"{r['name']} {r['net']:7.0f} ops{r['trades']:4} PF{(r['pf'] or 0):5.2f} ac{r['hit']:5.0f} pior{r['worst']:6.0f} eod{r['eod_n']:3} neg{r['days_neg']:2}/{r['days']} h1{r['h1']:6.0f} h2{r['h2']:6.0f} {s}")
print('--- efeito medio por nivel')
import collections
for k in next(iter(g.values()))['lab']:
    d=collections.defaultdict(list)
    for r in R:
        if 'net' in r or r.get('trades')==0: d[g[r['name']]['lab'][k]].append(r.get('net',0))
    print(k,'; '.join(f"{a}: {sum(v)/len(v):.0f} (n{len(v)})" for a,v in sorted(d.items(),key=lambda x:-sum(x[1])/len(x[1]))))
