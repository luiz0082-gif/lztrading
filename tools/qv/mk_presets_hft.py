"""Presets QuatroVelas_HFT_FX (XAUUSD M1) a partir dos casos testados em hft50_f2.json (casos 2, 1 e 4).
Os casos estao em preco (InpTakeXAU...); o EA usa pontos: converte x100 (ouro: 100 pts = US$ 1 com 0.01).
Confere campo a campo contra os inputs do EA."""
import os, re, sys, json
H = os.path.dirname(os.path.abspath(__file__)); R = os.path.dirname(os.path.dirname(H))
T = os.path.expandvars(r'%APPDATA%\MetaQuotes\Terminal')
src = open(R + '/MQL5/Experts/QuatroVelas_HFT_FX/QuatroVelas_HFT_FX.mq5', errors='ignore').read()
code = {k: v.strip().strip('"') for k, v in re.findall(r'^input\s+(?!group)\w+\s+(Inp\w+)\s*=\s*("[^"]*"|[^;]+);', src, re.M)}
M = {'InpTakeXAU': 'InpTakePoints', 'InpStepXAU': 'InpStepPoints', 'InpTurnXAU': 'InpTurnPoints', 'InpMaxSpreadXAU': 'InpMaxSpreadPoints',
     'InpStopPointsXAU': 'InpStopPoints', 'InpTrailOnXAU': 'InpTrailOnPoints', 'InpPullXAU': 'InpPullPoints'}
def conv(d): return {M.get(k, k): (str(round(float(v) * 100)) if k in M else v) for k, v in d.items()}
cases = json.load(open(H + '/hft50_f2.json'))
# resultado em US$ por periodo (28/10-10/11, 11-25/11, 14-27/10), do qvh50_f2.csv
P = [(2, 'trail1500_500'), (1, 'alvo1500'), (4, 'alvo1000_passo500_volta600_raso1')]
test_fixed = {'InpShowPanel': 'false', 'InpCsv': 'false', 'InpUseDailyLoss': 'false'}   # o que o TESTE forcava
live = {'InpShowPanel': 'true', 'InpCsv': 'true'}
D = sys.argv[1:] or [R + '/MQL5/Experts/QuatroVelas_HFT_FX/presets', T + r'\010E047102812FC0C18890992854220E\MQL5\Presets', T + r'\5194A13C185A318E8062DFAE26191AE3\MQL5\Presets']
for j, (c, nome) in enumerate(P):
    p = cases[c - 1]['p']; assert p.get('TF', '1') == '1'
    tested = {**code, **test_fixed, **conv(p)}
    assert set(tested) == set(code), set(tested) ^ set(code)
    v = {**tested, **live, 'InpMagic': str(26112541 + j)}
    f = f'QVHFX_XAU_M1_{j + 1}_3porlado_{nome}.set'
    for d in D:
        os.makedirs(d, exist_ok=True); q = os.path.join(d, f)
        open(q, 'w', encoding='utf-16').write('\n'.join(f'{x}={y}' for x, y in v.items()) + '\n')
        back = dict(l.split('=', 1) for l in open(q, encoding='utf-16').read().split('\n') if l)
        dif = {x for x in tested if back.get(x) != tested[x]}
        assert set(back) == set(code) and dif <= {'InpMagic', *live}, dif
    print(f, v['InpMagic'], {k: v[k] for k in ('InpMaxPerSide', 'InpMaxPositions', 'InpUseTakePoints', 'InpTakePoints', 'InpUseTrailing', 'InpTrailOnPoints', 'InpPullPoints', 'InpStepPoints', 'InpTurnPoints', 'InpMinMove', 'InpUseDailyLoss')})
