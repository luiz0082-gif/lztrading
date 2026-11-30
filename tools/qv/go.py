"""go.py rodada.json out.jsonl : roda grade curta na Clear do usuario e imprime tabela. item: {name,tf,sym,p}"""
import json,sys,os,time
sys.path.insert(0,os.path.dirname(os.path.abspath(__file__)))
import qv_user as u
H=os.path.dirname(os.path.abspath(__file__))
base=json.load(open(os.path.join(H,'base_user.json')))
CS=os.path.expandvars(r'%APPDATA%\MetaQuotes\Terminal\Common\Files\QV_teste.csv')
def one(it,out):
    b=dict(base,InpTag=it['name'],InpCsv='false',InpShowPanel='false')
    g=dict(expert=r'QuatroVelas_B3\QuatroVelas_B3_v2_TESTE.ex5',symbol=it['sym'],base=b)
    g['from']=it.get('from','2026.10.30'); g['to']=it.get('to','2026.11.25')
    r=u.run(g,dict(name=it['name'],period=it['tf'],params=it['p']))
    for l in open(CS,errors='ignore'):
        c=l.strip().split(';')
        if c[0]==it['name']: r['maxopen'],r['minfl'],r['mineq']=int(c[1]),float(c[2]),float(c[3])
    r.update(tf=it['tf'],sym=it['sym'],win=g['from']+'-'+g['to'])
    open(out,'a').write(json.dumps(r)+'\n'); return r
def show(r):
    if 'net' not in r: print(r); return
    d=r['daylist']; 
    print(f"{r['name']:8}{r['tf']} net {r['net']:>8.0f} (24/11 {d.get('2026.11.24',0):>6.0f}) ops {r['trades']:>4} pf {r['pf']} ac {r['hit']} pior {r['worst']:.0f} neg {r['days_neg']}/{r['days']} h1 {r['h1']:.0f} h2 {r['h2']:.0f} fl {r.get('minfl')} dia {r.get('mineq')} ab {r.get('maxopen')} {r['secs']}s {' '.join(k[3:]+'='+str(v) for k,v in r['params'].items())}",flush=True)
if __name__=='__main__':
    out=sys.argv[2]; done={json.loads(l)['name'] for l in open(out)} if os.path.exists(out) else set()
    for it in json.load(open(sys.argv[1])):
        if it['name'] in done: continue
        show(one(it,out)); time.sleep(1)
