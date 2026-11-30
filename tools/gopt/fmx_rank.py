"""Ranking do FluxMatrix por mes: lucro total, meses negativos, pior flutuante (minfloat) e casos presos no fim (eot).
uso: fmx_rank.py <csv> [<csv>...] [--top N] [--out casos.txt --from casos_origem.txt]"""
import sys, csv, collections
a = sys.argv[1:]; top = 20; out = src = None
if '--top' in a: i = a.index('--top'); top = int(a[i + 1]); del a[i:i + 2]
if '--out' in a: i = a.index('--out'); out = a[i + 1]; del a[i:i + 2]
if '--from' in a: i = a.index('--from'); src = a[i + 1]; del a[i:i + 2]
R = collections.defaultdict(dict)
for f in a:
    for r in csv.DictReader(open(f), delimiter=';'): R[int(r['case'])][int(r['per'])] = r
pers = sorted({p for v in R.values() for p in v})
rows = []
for c, d in R.items():
    if set(d) != set(pers): continue
    prof = [float(d[p]['profit']) for p in pers]; mf = min(float(d[p]['minfloat']) for p in pers)
    eot = sum(float(d[p]['eot']) for p in pers); neg = sum(x < 0 for x in prof); ops = sum(int(d[p]['outs']) for p in pers)
    tot = sum(prof); score = tot / max(200.0, -mf)   # lucro por unidade do pior flutuante
    rows.append((score, c, tot, neg, mf, eot, ops, prof))
rows.sort(key=lambda r: (r[3] > 0, -r[0]))
print(f'{len(rows)} casos completos; meses {pers}')
print('caso | total | meses neg | pior flutuante | fim preso | ops | lucro/risco | por mes')
for s, c, tot, neg, mf, eot, ops, prof in rows[:top]:
    print(f'{c} | {tot:.0f} | {neg} | {mf:.0f} | {eot:.0f} | {ops} | {s:.2f} | ' + ' '.join(f'{x:.0f}' for x in prof))
if 1 in R and set(R[1]) == set(pers):
    r = [x for x in rows if x[1] == 1][0]; print('AO VIVO (caso 1): posicao', rows.index(r) + 1, f'total {r[2]:.0f} neg {r[3]} pior {r[4]:.0f}')
if out:
    L = [l for l in open(src).read().split('\n') if l]
    sel = [c for _, c, *_ in rows[:top]]
    open(out, 'w').write('\n'.join(L[c - 1] for c in sel) + '\n'); open(out + '.map', 'w').write('\n'.join(map(str, sel)))
    print('gravado', out)
