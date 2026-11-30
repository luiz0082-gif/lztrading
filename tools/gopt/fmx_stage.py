"""Etapas 3-5 do FluxMatrix: vizinhas das 4 melhores (J0 e J2), 12 finalistas em 30 dias (J4) e agosto (J5, fora)."""
import os, sys, csv, subprocess, json
import specs_fmx as S
E = {**os.environ, 'GOPT_ENV': 'Deposit=25000|Currency=USD|Leverage=100|'}
def run(per, cf, tmin): subprocess.run([sys.executable, 'gopt.py', 'run', 'ic', 'fmx', 'XAUUSD', 'M1', str(per), str(tmin), cf], env=E)
def rd(f): return {int(r['case']): r for r in csv.DictReader(open(f), delimiter=';')} if os.path.exists(f) else {}
def dec(l): return dict(x.split('=', 1) for x in l.split('|'))
s1 = [l for l in open('fmx_s1.txt').read().split('\n') if l]
ok = [int(x) for x in open('fmx_s3_ids.txt').read().split()]          # robustas nas 3 janelas, ja ordenadas
cand = {f's1-{k}': dec(s1[k - 1]) for k in ok}
viz = []
for j, k in enumerate(ok[:4]): viz += [(f'v{k}-{i}', c) for i, c in enumerate(S.mutate(dec(s1[k - 1]), 12, 700 + j), 1)]
S.write([c for _, c in viz], 'fmx_s3.txt')
run(0, 'fmx_s3.txt', 8); os.replace('fmx/gopt_fmx_0.csv', 'fmx/gopt_fmx_0_viz.csv')
run(2, 'fmx_s3.txt', 8); os.replace('fmx/gopt_fmx_2.csv', 'fmx/gopt_fmx_2_viz.csv')
a, b = rd('fmx/gopt_fmx_0_viz.csv'), rd('fmx/gopt_fmx_2_viz.csv')
sc = []
for i, (n, c) in enumerate(viz, 1):
    if i in a and i in b:
        p = [float(a[i]['profit']), float(b[i]['profit'])]; mf = min(float(a[i]['minfloat']), float(b[i]['minfloat']))
        print(n, ' '.join(f'{x:.0f}' for x in p), f'{mf:.0f}')
        if min(p) > 0: sc.append((sum(p) / max(200, -mf), n, c))
sc.sort(key=lambda x: -x[0])
fin = list(cand.items())[:8] + [(n, c) for _, n, c in sc[:4]]
fin = fin[:12]
S.write([c for _, c in fin], 'fmx_fin.txt'); open('fmx_fin.names', 'w').write('\n'.join(n for n, _ in fin))
run(4, 'fmx_fin.txt', 10)
run(5, 'fmx_fin.txt', 10)
x, y = rd('fmx/gopt_fmx_4.csv'), rd('fmx/gopt_fmx_5.csv')
print('\nFINALISTAS | 30d 26/10-25/11: lucro ops pior_flut presas_fim dias_neg pior_dia | AGOSTO (fora): lucro pior_flut presas_fim')
for i, (n, c) in enumerate(fin, 1):
    r, q = x.get(i), y.get(i)
    f = lambda r, k: (r[k] if r else '-')
    print(f'{i} {n} | {f(r,"profit")} {f(r,"outs")} {f(r,"minfloat")} {f(r,"eot")} {f(r,"negdays")}/{f(r,"days")} {f(r,"worstday")} | {f(q,"profit")} {f(q,"minfloat")} {f(q,"eot")}')
