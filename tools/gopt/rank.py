"""Ranking dos resultados: le os csv do gopt e os casos; mostra/seleciona.
uso: rank.py <csv> [<csv> ...] --cases <casos.txt> [--top N] [--out casos_sel.txt] [--need-all]
Com varios csv/janelas: exige lucro em todas as janelas (need-all) e ordena pelo PIOR resultado entre elas."""
import sys, csv, argparse

ap = argparse.ArgumentParser()
ap.add_argument('csvs', nargs='+'); ap.add_argument('--cases'); ap.add_argument('--top', type=int, default=30)
ap.add_argument('--out'); ap.add_argument('--min-outs', type=int, default=10); ap.add_argument('--need-all', action='store_true')
a = ap.parse_args()
R = {}
for f in a.csvs:
    for r in csv.DictReader(open(f), delimiter=';'):
        R.setdefault(int(r['case']), {})[int(r['per'])] = r
pers = sorted({p for d in R.values() for p in d})
lines = [l for l in open(a.cases).read().split('\n') if l.strip()] if a.cases else []
rows = []
for c, d in R.items():
    if any(p not in d for p in pers): continue
    pr = [float(d[p]['profit']) for p in pers]
    outs = min(int(d[p]['outs']) for p in pers)
    if outs < a.min_outs: continue
    if a.need_all and min(pr) <= 0: continue
    rows.append((min(pr), sum(pr), c, d))
rows.sort(key=lambda x: (x[0], x[1]), reverse=True)
print(f'{len(R)} casos, {len(rows)} passam; janelas {pers}')
print('caso | ' + ' | '.join(f'J{p} lucro ops pf dd presas(n) negdias' for p in pers))
for mn, sm, c, d in rows[:a.top]:
    print(c, '|', ' | '.join(f"{float(d[p]['profit']):.0f} {d[p]['outs']} {d[p]['pf']} {float(d[p]['dd']):.0f} {float(d[p]['eot']):.0f}({d[p]['neot']}) {d[p]['negdays']}/{d[p]['days']}" for p in pers))
if a.out:
    with open(a.out, 'w') as f:
        for mn, sm, c, d in rows[:a.top]: f.write(lines[c - 1] + '\n')
    with open(a.out + '.map', 'w') as f:
        f.write('\n'.join(str(c) for _, _, c, _ in rows[:a.top]))
    print('gravado', a.out)
