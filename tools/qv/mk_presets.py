"""Gera os .set dos melhores testes a partir dos parametros gravados em v110.jsonl e confere um a um."""
import json, os, re
H = os.path.dirname(os.path.abspath(__file__)); ROOT = os.path.dirname(os.path.dirname(H))
base = json.load(open(os.path.join(H, 'base_user.json')))
res = {d['name']: d for d in map(json.loads, open(os.path.join(H, 'v110.jsonl')))}
P = [('DM1_14', 'QV2T_WDO_M1_equilibrado'), ('DM1_13', 'QV2T_WDO_M1_agressivo'), ('DM5_35', 'QV2T_WDO_M5_stop400'),
     ('DM5_31', 'QV2T_WDO_M5_manha_stop300'), ('WM1_26', 'QV2T_WIN_M1_take500'), ('WM1_24', 'QV2T_WIN_M1_leve5'), ('WM5_24', 'QV2T_WIN_M5_lb10')]
live = {'InpShowPanel': 'true', 'InpCsv': 'true', 'InpTag': ''}   # nao mexem nas operacoes
src = open(os.path.join(ROOT, 'MQL5/Experts/QuatroVelas_B3/QuatroVelas_B3_v2_TESTE.mq5'), encoding='utf-8-sig', errors='ignore').read()
for inc in re.findall(r'#include\s*[<"]([^>"]+)[>"]', src):
    f = os.path.join(ROOT, 'MQL5/Include', inc.replace(chr(92), '/'))
    if os.path.exists(f): src += open(f, encoding='utf-8-sig', errors='ignore').read()
inputs = re.findall(r'^\s*input\s+(?!group)\w+\s+(Inp\w+)', src, re.M)
print('inputs no codigo:', len(inputs), '| sem valor no preset:', [i for i in inputs if i not in base])
dst = [os.path.join(ROOT, 'MQL5/Experts/QuatroVelas_B3/presets'),
       os.path.expandvars(r'%APPDATA%\MetaQuotes\Terminal\698B86206820B42976F30D28CAC50412\MQL5\Presets')]
for n, (t, f) in enumerate(P):
    r = res[t]; magic = str(26112601 + n)
    v = {**base, **r['params'], **live, 'InpMagic': magic}
    for d in dst:
        p = os.path.join(d, f + '.set')
        open(p, 'w', encoding='utf-16').write('\n'.join(f'{k}={x}' for k, x in v.items()) + '\n')
        back = dict(l.split('=', 1) for l in open(p, encoding='utf-16').read().split('\n') if l)
        tested = {**base, **r['params']}
        dif = sorted(k for k in set(back) | set(tested) if back.get(k) != tested.get(k))
        assert set(dif) <= set(live) | {'InpMagic'}, (f, dif)
    print(f"{f:28} {t} {r['sym']} {r['tf']} lucro {r['net']:.0f} magic {magic} difere do teste so em {dif} | {r['params']}")
