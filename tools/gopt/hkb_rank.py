"""Ranking do hackbot: le os csv de uma etapa, ordena por janelas negativas, depois lucro / max(300, -pior dia).
uso: hkb_rank.py <csv1[,csv2..]> <casos.txt> [top] [saida_casos]"""
import sys, csv, collections
fs, cf = sys.argv[1].split(','), sys.argv[2]
top = int(sys.argv[3]) if len(sys.argv) > 3 else 15
cases = [l for l in open(cf).read().split('\n') if l.strip()]
R = collections.defaultdict(dict)
for f in fs:
    for r in csv.DictReader(open(f), delimiter=';'):
        R[int(r['case'])][int(r['per'])] = r
pers = sorted({p for v in R.values() for p in v})
rows = []
for c, d in R.items():
    if len(d) < len(pers): continue
    prof = [float(d[p]['profit']) for p in pers]; worst = min(float(d[p]['worstday']) for p in pers)
    ops = sum(int(d[p]['outs']) for p in pers); neg = sum(x <= 0 for x in prof)
    wr = sum(int(d[p]['win']) for p in pers) / max(1, ops)
    rows.append((neg, -sum(prof) / max(300, -worst), c, prof, worst, ops, wr, sum(int(d[p]['negdays']) for p in pers), sum(int(d[p]['days']) for p in pers)))
rows.sort()
print(f'{len(rows)} casos completos em {pers}; positivos em todas: {sum(r[0] == 0 for r in rows)}')
for r in rows[:top]:
    print(f'caso {r[2]:4d} | lucro {" / ".join(f"{x:+8.0f}" for x in r[3])} | pior dia {r[4]:+7.0f} | ops {r[5]:5d} acerto {r[6]:.0%} | dias neg {r[7]}/{r[8]}')
base = [r for r in rows if r[2] == 1]
if base: print('padrao do EA (caso 1):', base[0][3], 'pior dia', base[0][4], 'ops', base[0][5])
if len(sys.argv) > 4:
    sel = [r[2] for r in rows[:top]]
    open(sys.argv[4], 'w').write('\n'.join(cases[c - 1] for c in sel) + '\n')
    open(sys.argv[4] + '.map', 'w').write('\n'.join(map(str, sel)))
