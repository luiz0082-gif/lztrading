"""Presets das 4 melhores do TakeProfit_WIN_EA v1.15 (busca 26/11, Clear WINZ26 M1, copia com SL/TP virtuais).
Valores de operacao = exatamente as linhas testadas de tpw_fin.txt. So voltam ao padrao do EA: painel e efeito RGB; magic proprio.
Confere campo a campo relendo cada .set e contra os inputs do fonte original."""
import os, re
H = os.path.dirname(os.path.abspath(__file__)); R = os.path.dirname(os.path.dirname(H))
CL = os.path.expandvars(r'%APPDATA%\MetaQuotes\Terminal\698B86206820B42976F30D28CAC50412\MQL5')
src = open(CL + r'\Experts\TakeProfitWIN\TakeProfit_WIN_EA.mq5', encoding='utf-8', errors='ignore').read()
code = {n for n in re.findall(r'^\s*input\s+(?!group)[\w:]+\s+(\w+)\s*=', src, re.M)}
LIVE = {'InpShowPanel': 'true', 'InpPanelRGB': 'true'}
L = [l for l in open(os.path.join(H, 'tpw_fin.txt')).read().split('\n') if l]
P = [(1, 'TAKEPROFIT_WIN_M1_GOPT1_E2_canal08_alvo250_ate17h.set', 26112695),
     (2, 'TAKEPROFIT_WIN_M1_GOPT2_E2_canal08_alvo250_ate16h.set', 26112696),
     (5, 'TAKEPROFIT_WIN_M1_GOPT3_E1E2_canal08_alvo400_pausa.set', 26112697),
     (6, 'TAKEPROFIT_WIN_M1_GOPT4_E2_canal08_alvo400_pausa.set', 26112698)]
D = [CL + r'\Presets', CL + r'\Profiles\Tester', R + r'\MQL5\Experts\TakeProfitWIN\presets']
for line, fname, magic in P:
    tested = dict(x.split('=', 1) for x in L[line - 1].split('|'))
    assert set(tested) == code, set(tested) ^ code
    v = {**tested, **LIVE, 'InpMagicNumber': str(magic)}
    for d in D:
        os.makedirs(d, exist_ok=True); q = os.path.join(d, fname)
        open(q, 'w', encoding='utf-16').write('\n'.join(f'{x}={y}' for x, y in v.items()) + '\n')
        back = dict(l.split('=', 1) for l in open(q, encoding='utf-16').read().split('\n') if l)
        dif = {x for x in tested if back.get(x) != tested[x]}
        assert set(back) == code and dif <= {'InpMagicNumber', *LIVE}, (q, dif)
    print(f'OK {fname} magic {magic} | estrategia {v["InpStrategy"]} mult {v["InpMultiplier"]} SL {v["InpStopLoss"]} TP {v["InpTakeProfit"]} '
          f'BE {v["InpBreakEvenPts"]}/{v["InpTrailStepPts"]} {v["InpStartTime"]}-{v["InpEndTime"]} pausa {v["InpUsePause"]} meta {v["InpUseDailyLimits"]} | mudou so: {sorted(k for k in v if v[k] != tested[k])}')
