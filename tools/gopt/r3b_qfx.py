"""Continua a rodada 3: espera o lote de 173 (ja rodando no tester), coleta, monta combinacoes das melhorias (etapa 2),
roda na janela 1, e leva finalistas das duas etapas para 30 dias. Reabre a Clear no fim."""
import lab, gopt as G, os, glob, time, itertools, random, datetime as dt
os.environ['GOPT_DELAY'] = '100'
H = lab.H; COM = G.COMMON
def until(hh, mm): return (dt.datetime.now().replace(hour=hh, minute=mm, second=0) - dt.datetime.now()).total_seconds()
def collect(out):
    rows = [open(f).read().strip() for f in glob.glob(COM + r'\GOPT_qfx_*_*.txt') if not f.endswith('_cases.txt')]
    hdr = 'case;per;profit;outs;win;pf;dd;minfloat;eot;neot;closed;comm;vol;maxpos;days;negdays;worstday;big;nbig'
    open(out, 'w').write(hdr + '\n' + '\n'.join(sorted(rows, key=lambda r: [int(x) for x in r.split(';')[:2]]))); return len(rows)
os.makedirs(os.path.join(H, 'qfx3'), exist_ok=True)
f1 = os.path.join(H, 'qfx3_s1.txt'); L1 = lab.lines(f1); N1 = open(f1 + '.names').read().split('\n')
c1 = os.path.join(H, 'qfx3', 's1_1.csv'); lab.run('qfx', f1, [1], max(3, until(14, 57) / 60), c1)
n = sum(1 for _ in open(c1)) - 1
print('etapa 1:', n, 'de', len(L1), time.strftime('%H:%M'), flush=True)
rows, pers = lab.rank([c1]); lab.show(rows, pers, 30, N1)
open(os.path.join(H, 'qfx3', 'rank_s1.txt'), 'w').write('\n'.join(f"{N1[r['case'] - 1]};{r['prof'][0]:.0f};{r['ops']};{r['wr']:.2f};{r['worst']:.0f};{r['nbig']}" for r in rows))
P = {r['case']: r['prof'][0] for r in rows}; b = lab.parse(L1[0]); base = P.get(1, 0)
# mudancas que melhoraram o base, cada uma como diff de chaves
imp = sorted([c for c in P if c > 1 and P[c] > base], key=lambda c: -P[c])
diffs = []
for c in imp:
    d = {k: v for k, v in lab.parse(L1[c - 1]).items() if b.get(k) != v}
    if d and all(set(d) != set(x) for x, _ in diffs): diffs.append((d, N1[c - 1]))
print('melhorias sobre o base:', len(diffs), [n for _, n in diffs[:12]], flush=True)
cases, names = [], []
def add(parts):
    c = dict(b); nm = []
    for d, n in parts:
        if any(k in c and c[k] != b[k] for k in d): return   # conflito de chave
        c.update(d); nm.append(n)
    if c not in cases and len(nm) > 1: cases.append(c); names.append('+'.join(nm))
top = diffs[:12]
for k in (2, 3):
    for combo in itertools.combinations(top[:7], k): add(combo)
random.seed(27)
while len(cases) < 110 and len(top) >= 4:
    add(random.sample(top, random.choice([k for k in (3, 4, 5, 6) if k <= len(top)])))
    if len(top) < 6 and len(cases) >= 2 ** len(top) - len(top) - 1: break
f2 = os.path.join(H, 'qfx3_s2.txt'); open(f2, 'w').write('\n'.join(lab.line(c) for c in cases) + '\n'); open(f2 + '.names', 'w').write('\n'.join(names))
print('etapa 2:', len(cases), 'combinacoes', time.strftime('%H:%M'), flush=True)
fin = []
if cases:
    c2 = os.path.join(H, 'qfx3', 's2_1.csv'); lab.run('qfx', f2, [1], max(3, until(15, 5) / 60), c2)
    r2, _ = lab.rank([c2]); lab.show(r2, pers, 20, names)
    fin += [(lab.line(cases[r['case'] - 1]), names[r['case'] - 1], r['prof'][0]) for r in r2 if not r['neg']][:5]
fin += [(L1[r['case'] - 1], N1[r['case'] - 1], r['prof'][0]) for r in rows if not r['neg']][:5]
fin.append((L1[0], 'AJ_base', base))
seen, F3 = set(), []
for l, nm, p in fin:
    if l not in seen: seen.add(l); F3.append((l, nm))
f3 = os.path.join(H, 'qfx3_fin.txt'); open(f3, 'w').write('\n'.join(l for l, _ in F3) + '\n'); open(f3 + '.names', 'w').write('\n'.join(n for _, n in F3))
print('finalistas 30d:', [n for _, n in F3], time.strftime('%H:%M'), flush=True)
c3 = os.path.join(H, 'qfx3', 'fin_30d.csv'); lab.run('qfx', f3, [3], max(3, until(15, 17) / 60), c3)
r3, p3 = lab.rank([c3]); lab.show(r3, p3, 12, [n for _, n in F3])
G.open_term('clear'); print('FIM', time.strftime('%H:%M'), flush=True)
