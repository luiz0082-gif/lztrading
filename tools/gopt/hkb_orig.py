"""Roda cada config no EA ORIGINAL do amigo (stop/alvo no servidor), teste individual.
uso: hkb_orig.py <casos> <nomes> <de> <ate> <prefixo>"""
import os, sys, re, html, glob, shutil, subprocess, time, collections
import gopt as G
cf, nf, frm, to, pre = sys.argv[1:6]
L = [l for l in open(cf).read().split('\n') if l]; N = open(nf).read().split('\n')
d = G.tdir('clear'); out = os.path.join(G.HERE, 'hkb', 'single'); os.makedirs(out, exist_ok=True)
G.close('clear'); time.sleep(3)
for i, l in enumerate(L):
    nm = 'HKB_' + N[i].replace('.', '_')
    open(os.path.join(d, 'MQL5', 'Profiles', 'Tester', nm + '.set'), 'w', encoding='utf-16').write('\n'.join(l.split('|')) + '\n')
    rep = pre + '_' + N[i].replace('.', '_'); ini = os.path.expandvars(r'%TEMP%\hkb2.ini')
    open(ini, 'w', encoding='utf-16').write('[Tester]\nExpert=hackbot\\hackbot.ex5\nExpertParameters=' + nm + '.set\nSymbol=WINZ26\nPeriod=M1\nModel=4\n'
        f'ExecutionMode=10\nOptimization=0\nFromDate={frm}\nToDate={to}\nDeposit=100000\nCurrency=BRL\nLeverage=100\nVisual=0\nReport={rep}\nReplaceReport=1\nShutdownTerminal=1\n')
    subprocess.Popen([G.TERM['clear'][1] + r'\terminal64.exe', '/config:' + ini]).wait(600)
    for f in glob.glob(os.path.join(d, rep + '*')): shutil.move(f, os.path.join(out, os.path.basename(f)))
    t = open(os.path.join(out, rep + '.htm'), encoding='utf-16').read(); deals = []
    for r in re.findall(r'<tr[^>]*>(.*?)</tr>', t, re.S):
        c = [html.unescape(re.sub('<[^>]+>', '', x)).strip() for x in re.findall(r'<td[^>]*>(.*?)</td>', r, re.S)]
        if len(c) >= 13 and re.match(r'\d{4}\.\d\d\.\d\d', c[0]) and c[4] in ('in', 'out'): deals.append(c)
    o = [x for x in deals if x[4] == 'out']; pl = [float(x[10].replace(' ', '')) for x in o]
    day = collections.defaultdict(float)
    for x, p in zip(o, pl): day[x[0][:10]] += p
    print(f'{N[i]:10s} ORIGINAL lucro {sum(pl):+8.0f} ops {len(pl):5d} acerto {sum(p > 0 for p in pl) / max(1, len(pl)):.0%} '
          f'pior op {min(pl or [0]):+5.0f} pior dia {min(day.values() or [0]):+6.0f} dias neg {sum(v < 0 for v in day.values())}/{len(day)}', flush=True)
