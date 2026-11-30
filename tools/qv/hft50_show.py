import json,sys,csv
f,cf=sys.argv[1:3]; C=json.load(open(cf)); R={}
for r in csv.DictReader(open(f),delimiter=';'): R[int(r['case']),int(r['per'])]=r
ps=sorted({k[1] for k in R}); 
nm={0:'B 28/10-10/11',1:'A 11-25/11',2:'C 14-27/10'}
rows=[]
for i,c in enumerate(C,1):
    rows.append((min(float(R[i,p]['profit']) for p in ps if (i,p) in R),i,c['n']))
for m,i,n in sorted(rows,reverse=True):
    print(f"{i:2} {n:34}",*[f"| {nm[p][0]} {float(R[i,p]['profit']):8.0f} n={R[i,p]['trades']:>5} pf={float(R[i,p]['pf']):.2f} dd={float(R[i,p]['dd']):.0f}% preso={R[i,p]['neot']}/{float(R[i,p]['eot']):.0f} max={R[i,p]['maxpos']}" for p in ps if (i,p) in R])
