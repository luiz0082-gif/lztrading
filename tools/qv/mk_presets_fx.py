"""Presets QuatroVelas_FX XAUUSD a partir dos relatorios de tools/qv/fxopt; confere campo a campo."""
import os, re, sys, xml.etree.ElementTree as E
H=os.path.dirname(os.path.abspath(__file__)); R=os.path.dirname(os.path.dirname(H))
N='{urn:schemas-microsoft-com:office:spreadsheet}'
src=open(R+'/MQL5/Experts/QuatroVelas_FX/QuatroVelas_FX.mq5',encoding='utf-8-sig',errors='ignore').read()
code={k:x.strip().strip('"') for k,x in re.findall(r'^input\s+(?!group)\w+\s+(Inp\w+)\s*=\s*("[^"]*"|[^;]+);',src,re.M)}
code['InpNewSignal']='1'
fixed=dict(l.split('=',1) for l in re.search(r'\$set=@"\r?\n(.*?)\r?\n"@',open(H+'/fxopt.ps1',encoding='utf-8-sig').read(),re.S).group(1).split('\n'))
fixed={k:x.strip().split('||')[0] for k,x in fixed.items()}
# relatorios antigos estao em preco (InpTakeXAU...); o EA agora usa pontos: converte x100 (ouro: 100 pts = US$ 1)
M={'InpMaxSpreadXAU':'InpMaxSpreadPoints','InpStopPointsXAU':'InpStopPoints','InpTakeXAU':'InpTakeTrailPoints','InpFixTakeXAU':'InpFixTakePoints','InpPullXAU':'InpPullPoints'}
def conv(d): return {M.get(k,k):(str(round(float(v)*100)) if k in M else v) for k,v in d.items()}
fixed=conv(fixed)
assert set(fixed)<=set(code)
def load(s):
    rows=[[c.find(N+'Data').text for c in r.findall(N+'Cell')] for r in E.parse(f'{H}/fxopt/qvfx_{s}.xml').iter(N+'Row')]
    i=rows[0].index('InpLookback'); return rows[0][i:],{tuple(r[i:]):r for r in rows[1:]}
P=[('M1',k,n) for k,n in [(('2','true','false','18','80'),'1'),(('2','true','false','13','60'),'2'),(('2','false','false','13','80'),'3')]]
P+=[('M5',k,n) for k,n in [(('2','false','false','18','80'),'1'),(('2','false','false','18','60'),'2'),(('2','true','false','18','60'),'3')]]
live={'InpShowPanel':'true','InpCsv':'true'}
D=sys.argv[1:] or [R+'/MQL5/Experts/QuatroVelas_FX/presets',os.path.expandvars(r'%APPDATA%\MetaQuotes\Terminal\010E047102812FC0C18890992854220E\MQL5\Presets')]   # uso opcional: pastas de saida (teste)
os.makedirs(D[0],exist_ok=True)
for j,(tf,k,n) in enumerate(P):
    h,a=load(tf+'A'); _,b=load(tf+'B'); tested={**code,**fixed,**conv(dict(zip(h,k)))}
    v={**tested,**live,'InpMagic':str(26112531+j)}
    f=f"QVFX_XAU_{tf}_{n}_take{int(k[3])*100}pts_dev{k[4]}_min{'ON' if k[1]=='true' else 'OFF'}.set"
    for d in D:
        p=os.path.join(d,f); assert not os.path.exists(p),p
        open(p,'w',encoding='utf-16').write('\n'.join(f'{x}={y}' for x,y in v.items())+'\n')
        back=dict(l.split('=',1) for l in open(p,encoding='utf-16').read().split('\n') if l)
        dif={x for x in tested if back.get(x)!=tested[x]}; assert set(back)==set(code) and dif<={'InpMagic',*live}
    print(f,v['InpMagic'],a[k][2],b[k][2],sorted(dif))
print(v)
