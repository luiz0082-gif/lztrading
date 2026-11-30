import json, csv, statistics, collections, os
HERE = os.path.dirname(os.path.abspath(__file__))
R = [json.loads(l) for l in open(os.path.join(HERE, 'resrand100.jsonl'))]
ok = [r for r in R if 'net' in r]
for r in ok:
    r['nd'] = len(r['days']); r['dpos'] = sum(v > 0 for v in r['days'].values())
    r['opsd'] = r['ops'] / max(1, r['nd'])
    r['score'] = r['net'] - 0.5 * r['dd'] if r['ops'] >= 60 else -1e9
ok.sort(key=lambda r: -r['score'])
BASE = 1785  # ponto de partida M5 3c (B2_M5_3c, mesma janela)
with open(os.path.join(HERE, 'relatorio_rand100.csv'), 'w', newline='', encoding='utf-8') as f:
    w = csv.writer(f, delimiter=';')
    keys = list(json.loads(open(os.path.join(HERE, 'jobs_rand100.json')).read())[0]['over'].keys())
    w.writerow(['rank', 'tag', 'ops', 'ops_dia', 'net', 'pf', 'acerto', 'ganho_medio', 'perda_media', 'dd', 'dias_pos', 'dias', 'score'] + keys)
    for i, r in enumerate(ok, 1):
        w.writerow([i, r['tag'], r['ops'], round(r['opsd'], 1), r['net'], r['pf'], r['win'], r['avgw'], r['avgl'], r['dd'], r['dpos'], r['nd'], round(r['score'])] + [r['over'].get(k, '') for k in keys])
nets = [r['net'] for r in ok]
print('n', len(ok), 'positivas', sum(n > 0 for n in nets), 'acima do base (+%d)' % BASE, sum(n > BASE for n in nets))
print('net min/mediana/media/max', min(nets), statistics.median(nets), round(statistics.mean(nets)), max(nets))
print('ops/dia mediana', round(statistics.median(r['opsd'] for r in ok), 1), 'ganho medio mediano', round(statistics.median(r['avgw'] for r in ok), 1))
print('TOP 8 por score (net - 0,5 dd):')
for r in ok[:8]:
    print(' ', r['tag'], 'ops', r['ops'], round(r['opsd'], 1), '/dia net', r['net'], 'pf', r['pf'], 'win', r['win'], 'gm', r['avgw'], 'pm', r['avgl'], 'dd', r['dd'], 'dias+', r['dpos'], '/', r['nd'])
print('PIORES 3:', [(r['tag'], r['net']) for r in ok[-3:]])
# efeito medio de cada valor de parametro
eff = collections.defaultdict(list)
for r in ok:
    for k, v in r['over'].items(): eff[(k, v)].append(r['net'])
print('EFEITO (media do net por valor; so parametros variados):')
byp = collections.defaultdict(list)
for (k, v), L in eff.items(): byp[k].append((v, round(statistics.mean(L)), len(L)))
for k, L in sorted(byp.items()):
    if len(L) > 1 and k not in ('InpTradeStartMinute', 'InpTradeEndMinute', 'InpDailyTargetMoneyEnabled'):
        spread = max(x[1] for x in L) - min(x[1] for x in L)
        print(' ', k, 'amplitude', spread, sorted(L, key=lambda x: str(x[0])))
json.dump(ok[0]['over'], open(os.path.join(HERE, 'best_over.json'), 'w')); print('MELHOR', ok[0]['tag'])
