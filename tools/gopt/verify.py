"""Roda UMA configuracao no EA ORIGINAL (teste unico) e mostra o lucro do relatorio, para conferir com a copia _GOPT.
uso: verify.py <term> <ea_rel.ex5> <casos.txt> <linha> <simbolo> <from> <to> <rep>"""
import sys, os, re, time, subprocess, glob, shutil
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import gopt
term, ea, cf, ln, sym, frm, to, rep = sys.argv[1:9]
line = [l for l in open(cf).read().split('\n') if l][int(ln) - 1]
kv = [x.split('=', 1) for x in line.split('|')]
d = gopt.tdir(term)
gopt.close(term); time.sleep(3)
st = ''.join(f'{k}={v}\n' for k, v in kv)
open(d + r'\MQL5\Profiles\Tester\gverify.set', 'w', encoding='utf-16').write(st)
ini = os.path.expandvars(rf'%TEMP%\gverify.ini')
open(ini, 'w', encoding='utf-16').write(f'[Tester]\nExpert={ea}\nExpertParameters=gverify.set\nSymbol={sym}\nPeriod=M1\nModel=4\nExecutionMode={gopt.ENV[term][0]}\n'
    f'Optimization=0\nFromDate={frm}\nToDate={to}\nForwardMode=0\n' + gopt.ENV[term][1].replace('|', '\n') + f'Visual=0\nReport={rep}\nReplaceReport=1\nShutdownTerminal=1\n')
q = subprocess.Popen([gopt.TERM[term][1] + r'\terminal64.exe', '/config:' + ini], creationflags=0x00000008)
q.wait(3600)
out = os.path.join(gopt.HERE, 'verify'); os.makedirs(out, exist_ok=True)
for f in glob.glob(d + rf'\{rep}*'): shutil.copy(f, out)
h = [f for f in glob.glob(out + rf'\{rep}.htm*')]
t = open(h[0], encoding='utf-16', errors='ignore').read() if h else ''
t = re.sub(r'\s+', ' ', re.sub('<[^>]+>', ' ', t))
for k in ('Lucro Líquido Total', 'Total Net Profit', 'Total de Negociações', 'Total Trades'):
    i = t.find(k)
    if i >= 0: print(t[i:i + 60])
print(rep, 'ok' if h else 'SEM RELATORIO')
