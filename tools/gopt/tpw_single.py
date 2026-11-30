"""Teste individual (sem otimizacao) de cada linha de um arquivo de casos, com relatorio HTML proprio.
uso: hkb_single.py <casos.txt> <nomes> <per> <de> <ate> <prefixo>"""
import os, sys, re, html, glob, shutil, subprocess, time, collections
import gopt as G
cf, nf, per, frm, to, pre = sys.argv[1:7]
L = [l for l in open(cf).read().split('\n') if l]; N = open(nf).read().split('\n')
d = G.tdir('clear'); out = os.path.join(G.HERE, 'tpw', 'single'); os.makedirs(out, exist_ok=True)
G.close('clear'); time.sleep(3)
res = []
for i, l in enumerate(L):
    open(G.COMMON + r'\GOPT_tpw_cases.txt', 'w').write(l + '\n')
    open(d + r'\MQL5\Profiles\Tester\gopt1.set', 'w', encoding='utf-16').write(f'XCase=1\nXPer={per}\n')
    rep = f'{pre}_{N[i].replace(".", "_")}'
    ini = os.path.expandvars(r'%TEMP%\hkb1.ini')
    open(ini, 'w', encoding='utf-16').write('[Tester]\nExpert=TakeProfitWIN\\TakeProfit_WIN_V_GOPT.ex5\nExpertParameters=gopt1.set\nSymbol=WINZ26\nPeriod=M1\nModel=4\n'
        f'ExecutionMode=10\nOptimization=0\nFromDate={frm}\nToDate={to}\nDeposit=100000\nCurrency=BRL\nLeverage=100\nVisual=0\nReport={rep}\nReplaceReport=1\nShutdownTerminal=1\n')
    subprocess.Popen([G.TERM['clear'][1] + r'\terminal64.exe', '/config:' + ini]).wait(600)
    for f in glob.glob(d + '\\' + rep + '*'): shutil.move(f, os.path.join(out, os.path.basename(f)))
    t = open(os.path.join(out, rep + '.htm'), encoding='utf-16').read()
    deals = []
    for r in re.findall(r'<tr[^>]*>(.*?)</tr>', t, re.S):
        c = [html.unescape(re.sub('<[^>]+>', '', x)).strip() for x in re.findall(r'<td[^>]*>(.*?)</td>', r, re.S)]
        if len(c) >= 13 and re.match(r'\d{4}\.\d\d\.\d\d', c[0]) and c[4] in ('in', 'out'): deals.append(c)
    o = [x for x in deals if x[4] == 'out']; pl = [float(x[10].replace(' ', '')) for x in o]
    day = collections.defaultdict(float)
    for x, p in zip(o, pl): day[x[0][:10]] += p
    g = sum(p for p in pl if p > 0); ls = -sum(p for p in pl if p < 0)
    line = (f'{N[i]:10s} lucro {sum(pl):+8.0f} ops {len(pl):5d} acerto {sum(p > 0 for p in pl) / max(1, len(pl)):.0%} pf {g / max(1, ls):.2f} '
            f'pior op {min(pl or [0]):+5.0f} pior dia {min(day.values() or [0]):+6.0f} dias neg {sum(v < 0 for v in day.values())}/{len(day)}')
    print(line, flush=True); res.append(line)
open(os.path.join(out, pre + '_resumo.txt'), 'w').write('\n'.join(res) + '\n')
