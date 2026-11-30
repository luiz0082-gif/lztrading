"""Rodada 3 QuantumFlux (27/11 14:30-15:20): casos estruturados (sem sorteio) em volta do preset ao vivo GOPT1_AJ.
1) modos S1-S7: cada um sozinho, todos os pares, todos | 2) grade de saidas | 3) cada configuracao por todos os valores.
Janela 1 (19-26/11) -> top 8 em 30 dias (janela 3) -> presets. WINZ26_R, atraso 100 ms, custo R$0,50."""
import lab, os, itertools, time, sys
os.environ['GOPT_DELAY'] = '100'
T, F = 'true', 'false'
H = lab.H
L = lab.lines(os.path.join(H, 'qfx_fin.txt')); N = open(os.path.join(H, 'qfx_fin.txt.names')).read().split('\n')
b = lab.parse(L[N.index('c1148.1')])
b.update(InpEarlyLockTriggerPts='30', InpInvalidationMinAdvPts='80', InpThesisInvalidGraceMs='8000')   # = preset AJ ao vivo
S = ['InpEnableS1_Acceleration', 'InpEnableS2_MicroTrend', 'InpEnableS3_Breakout', 'InpEnableS4_LiquiditySweep',
     'InpEnableS5_Absorption', 'InpEnableS6_ShortReversal', 'InpEnableS7_FlowImbalance']
cases, names = [dict(b)], ['AJ_base']
def add(c, n):
    if c not in cases: cases.append(c); names.append(n)
for k in (1, 2, 7):
    for combo in itertools.combinations(range(7), k):
        c = dict(b); c.update({s: (T if i in combo else F) for i, s in enumerate(S)})
        add(c, 'modo_' + ''.join(f'S{i + 1}' for i in combo) if k < 7 else 'modo_todos')
for el, adv, gr, tp in itertools.product([20, 30, 50], [40, 80, 150], [3000, 8000, 15000], [85, 200]):
    c = dict(b); c.update(InpEarlyLockTriggerPts=str(el), InpInvalidationMinAdvPts=str(adv), InpThesisInvalidGraceMs=str(gr),
                         InpTakeProfitPoints=str(tp), InpCostBufferPoints='10')
    add(c, f'saida_el{el}_adv{adv}_gr{gr}_tp{tp}')
sp = dict(lab.SPECS['qfx']['sp']); sp.update(lab.SPECS['qfx2']['sp'])
sp.update({'InpAbsorptionMaxDispPts': [5, 10, 20], 'InpAbsorptionZonePts': [10, 20, 40], 'InpAbsorptionRejectPts': [5, 10, 20],
           'InpAllowTickRuleFallback': [T, F], 'InpS7RequireRealDOM': [T, F], 'InpMinTradesForAdaptation': [5, 10, 30],
           'InpMaxSlippagePoints': [5, 15, 30], 'InpEnablePartialTP': [T, F], 'InpProfitLockMaxPullbackPts': [5, 10, 15, 25, 40]})
for k, vals in sp.items():
    if k in S or k not in b: continue
    for v in vals:
        v = (T if v else F) if isinstance(v, bool) else v
        c = dict(b); c[k] = str(v); add(c, f'{k[3:]}={v}')
f1 = os.path.join(H, 'qfx3_s1.txt'); open(f1, 'w').write('\n'.join(lab.line(c) for c in cases) + '\n')
open(f1 + '.names', 'w').write('\n'.join(names)); print('casos', len(cases), time.strftime('%H:%M'), flush=True)
if len(sys.argv) > 1 and sys.argv[1] == 'dry': sys.exit()
os.makedirs(os.path.join(H, 'qfx3'), exist_ok=True)
c1 = os.path.join(H, 'qfx3', 's1_1.csv'); lab.run('qfx', f1, [1], float(os.environ.get('R3_T1', 24)), c1)
rows, pers = lab.rank([c1]); lab.show(rows, pers, 40, names)
open(os.path.join(H, 'qfx3', 'rank_s1.txt'), 'w').write('\n'.join(f"{names[r['case'] - 1]};{r['prof'][0]:.0f};{r['ops']};{r['wr']:.2f};{r['worst']:.0f};{r['nbig']}" for r in rows))
fin, seen = [], set()
for r in rows:
    if r['neg'] or round(r['prof'][0]) in seen: continue
    seen.add(round(r['prof'][0])); fin.append(r['case'])
    if len(fin) >= 8: break
if 1 not in fin: fin.append(1)
f3 = os.path.join(H, 'qfx3_fin.txt'); open(f3, 'w').write('\n'.join(lab.line(cases[c - 1]) for c in fin) + '\n')
open(f3 + '.names', 'w').write('\n'.join(names[c - 1] for c in fin))
c3 = os.path.join(H, 'qfx3', 'fin_30d.csv'); lab.run('qfx', f3, [3], float(os.environ.get('R3_T3', 14)), c3)
rows, pers = lab.rank([c3]); lab.show(rows, pers, 10, [names[c - 1] for c in fin])
print('FIM', time.strftime('%H:%M'), flush=True)
