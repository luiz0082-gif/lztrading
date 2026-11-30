"""Presets das 4 melhores do hackbot (busca 26/11, Clear WINZ26 M1, copia com stop/alvo virtuais).
Valores de operacao = exatamente as linhas testadas de hkb_fin.txt. So voltam ao padrao do EA: painel e desenho; magic proprio.
Confere campo a campo relendo cada .set e contra os inputs do fonte original."""
import os, re
H = os.path.dirname(os.path.abspath(__file__)); R = os.path.dirname(os.path.dirname(H))
CL = os.path.expandvars(r'%APPDATA%\MetaQuotes\Terminal\698B86206820B42976F30D28CAC50412\MQL5')
src = open(CL + r'\Experts\hackbot\hackbot.mq5', encoding='utf-8', errors='ignore').read()
code = {n: v.strip() for n, v in re.findall(r'^\s*input\s+(?!group)[\w:]+\s+(\w+)\s*=\s*("[^"]*"|[^;]+?)\s*;', src, re.M)}
LIVE = {'ShowPanel': 'true', 'ShowSignals': 'true'}
L = [l for l in open(os.path.join(H, 'hkb_fin.txt')).read().split('\n') if l]
P = [(3, 'HACKBOT_WIN_M1_GOPT1_trail20-15_alvo200.set', 26112691),
     (1, 'HACKBOT_WIN_M1_GOPT2_trail30-15_ema1_alvo200.set', 26112692),
     (4, 'HACKBOT_WIN_M1_GOPT3_trail20-15_alvo120_10h.set', 26112693),
     (7, 'HACKBOT_WIN_M1_GOPT4_trail20-15_alvo200_cci400.set', 26112694)]
D = [CL + r'\Presets', CL + r'\Profiles\Tester', R + r'\MQL5\Experts\hackbot\presets']
for line, fname, magic in P:
    tested = dict(x.split('=', 1) for x in L[line - 1].split('|'))
    assert set(tested) == set(code), set(tested) ^ set(code)
    v = {**tested, **LIVE, 'MagicNumber': str(magic)}
    for d in D:
        os.makedirs(d, exist_ok=True); q = os.path.join(d, fname)
        open(q, 'w', encoding='utf-16').write('\n'.join(f'{x}={y}' for x, y in v.items()) + '\n')
        back = dict(l.split('=', 1) for l in open(q, encoding='utf-16').read().split('\n') if l)
        dif = {x for x in tested if back.get(x) != tested[x]}
        assert set(back) == set(code) and dif <= {'MagicNumber', *LIVE}, (q, dif)
    print(f'OK {fname} magic {magic} | TP {v["TP_Points"]} trail {v["TrailStartPts"]}/{v["TrailDistPts"]}/{v["TrailStepPts"]} stop+{v["StopOffsetPts"]} '
          f'{v["StartHour"]}:{v["StartMin"]}-{v["EndHour"]}:{v["EndMin"]} | mudou so: {sorted(k for k in v if v[k] != tested[k])}')
