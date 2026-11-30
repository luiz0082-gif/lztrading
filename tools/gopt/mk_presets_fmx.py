"""Presets das 4 melhores do FluxMatrix_PRO v2.10 (busca gopt 26/11, IC XAUUSD M1).
Valores de operacao = exatamente as linhas de fmx_fin.txt testadas. So voltam ao padrao do EA: log, painel e CSV; magic proprio.
Confere campo a campo relendo cada .set."""
import os, re
H = os.path.dirname(os.path.abspath(__file__)); R = os.path.dirname(os.path.dirname(H))
IC = os.path.expandvars(r'%APPDATA%\MetaQuotes\Terminal\010E047102812FC0C18890992854220E\MQL5')
src = open(IC + r'\Experts\FluxMatrix_PRO.mq5', encoding='utf-8', errors='ignore').read()
code = {k: v.strip().strip('"') for k, v in re.findall(r'^\s*input\s+(?!group)[\w:]+\s+(Inp\w+)\s*=\s*("[^"]*"|[^;/]+?)\s*;', src, re.M)}
LIVE = ('InpVerboseLogs', 'InpShowPanel', 'InpEnableCsvTelemetry', 'InpCsvBarsEveryBar')
L = [l for l in open(os.path.join(H, 'fmx_fin.txt')).read().split('\n') if l]
P = [(7, 'FMX_XAU_M1_GOPT1_4niveis_alvo150_ate16h.set', 26112681),
     (10, 'FMX_XAU_M1_GOPT2_grade800-2500_teto1lote.set', 26112682),
     (8, 'FMX_XAU_M1_GOPT3_4niveis_grade800-1500_teto5lotes.set', 26112683),
     (2, 'FMX_XAU_M1_GOPT4_6niveis_meta50_ate11h.set', 26112684)]
D = [IC + r'\Presets', IC + r'\Profiles\Tester', R + r'\MQL5\Experts\FluxMatrix\presets_v210']
for line, fname, magic in P:
    tested = dict(x.split('=', 1) for x in L[line - 1].split('|'))
    assert set(tested) == set(code), set(tested) ^ set(code)
    v = {**tested, **{k: code[k] for k in LIVE}, 'InpMagicNumber': str(magic)}
    for d in D:
        os.makedirs(d, exist_ok=True); q = os.path.join(d, fname)
        open(q, 'w', encoding='utf-16').write('\n'.join(f'{x}={y}' for x, y in v.items()) + '\n')
        back = dict(l.split('=', 1) for l in open(q, encoding='utf-16').read().split('\n') if l)
        dif = {x for x in tested if back.get(x) != tested[x]}
        assert set(back) == set(code) and dif <= {'InpMagicNumber', *LIVE}, (q, dif)
    print(f'OK {fname} magic {magic} | lote {v["InpInitialLot"]} mult {v["InpMultiplier"]} niveis {v["InpMaxRecoveryLevels"]} '
          f'grade {v["InpGridMinPoints"]}-{v["InpGridMaxPoints"]} teto {v["InpMaxBasketVolume"]} meta {v["InpDailyProfitTarget"]} | mudou so: {sorted(k for k in v if v[k] != tested[k])}')
