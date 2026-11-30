"""Presets das 2 melhores configuracoes de cada EA (busca gopt de 25-26/11/2026).
Valores de operacao = exatamente a coluna `config` dos RESUMO_*.csv (o que foi testado).
So mudam os inputs que nao alteram operacoes: magic, painel, CSV/telemetria, tema, marcas (voltam ao padrao do EA).
Confere campo a campo: cada .set relido tem todos os inputs do EA e os valores testados."""
import os, re
H = os.path.dirname(os.path.abspath(__file__)); R = os.path.dirname(os.path.dirname(H))
T = os.path.expandvars(r'%APPDATA%\MetaQuotes\Terminal')
IC, FP, CL = (T + '\\' + x + r'\MQL5' for x in ('010E047102812FC0C18890992854220E', '5194A13C185A318E8062DFAE26191AE3', '698B86206820B42976F30D28CAC50412'))


def inputs(src):
    s = open(src, errors='ignore').read()
    return {k: v.strip().strip('"') for k, v in re.findall(r'^input\s+(?!group)\w+\s+(Inp\w+)\s*=\s*("[^"]*"|[^;/]+?)\s*;', s, re.M)}


def config(csv, key):
    for l in open(csv, encoding='utf-8', errors='ignore').read().split('\n')[1:]:
        c = l.split(';')
        if c and c[0] == key: return dict(x.split('=', 1) for x in c[-1].split('|'))
    raise KeyError(key)


EAS = [  # (src do EA, csv, [(id, arquivo, magic)], chaves "ao vivo" que voltam ao padrao, input de magic, pastas)
    (R + r'\MQL5\Experts\QuatroVelas_HFT_FX\QuatroVelas_HFT_FX.mq5', H + r'\hfx\RESUMO_hfx.csv',
     [('6', 'QVHFX_XAU_M1_GOPT1_perna_alvo500_stop1200pts_20usd.set', 26112651),
      ('2', 'QVHFX_XAU_M1_GOPT2_perna_alvo500_stop1200pts_20usd_ate2030.set', 26112652)],
     ('InpShowPanel', 'InpCsv', 'InpLogOrders'), 'InpMagic',
     [R + r'\MQL5\Experts\QuatroVelas_HFT_FX\presets', IC + r'\Presets', FP + r'\Presets']),
    (CL + r'\Experts\QuatroVelas_HFT_B3\QuatroVelas_HFT_B3.mq5', H + r'\hb3\RESUMO_hb3_final.csv',
     [('F1', 'QVHB3_WIN_M1_GOPT1_repique_trail150_40_semstop.set', 26112661),
      ('F2', 'QVHB3_WIN_M1_GOPT2_repique_alvoR40_perdadia500_semstop.set', 26112662)],
     ('InpShowPanel', 'InpCsv', 'InpLogOrders'), 'InpMagic',
     [R + r'\MQL5\Experts\QuatroVelas_HFT_B3\presets', CL + r'\Presets']),
    (CL + r'\experts\MicroMomentum\MicroMomentum_B3_v112.mq5', H + r'\mm112\RESUMO_mm112.csv',
     [('r1-2', 'MicroMomentum_B3_v112_WIN_GOPT1_TP20_trail_semstop.set', 26112673),
      ('r2-11', 'MicroMomentum_B3_v112_WIN_GOPT2_meta100_tendencia_semstop.set', 26112672)],
     ('InpShowPanel', 'InpEnableTelemetry', 'InpLogEveryTick', 'InpApplyTheme', 'InpDrawMarks', 'InpPanelX', 'InpPanelY'), 'InpMagicNumber',
     [R + r'\MQL5\Experts\MicroMomentum\presets', CL + r'\Presets']),
]

for src, csv, items, live_keys, mk, dirs in EAS:
    code = inputs(src)
    for key, fname, magic in items:
        tested = config(csv, key)
        assert set(tested) <= set(code) and set(code) - set(tested) <= {mk}, (fname, set(tested) ^ set(code))
        v = {**tested, **{k: code[k] for k in live_keys}, mk: str(magic)}
        for d in dirs:
            os.makedirs(d, exist_ok=True); q = os.path.join(d, fname)
            open(q, 'w', encoding='utf-16').write('\n'.join(f'{x}={y}' for x, y in v.items()) + '\n')
            back = dict(l.split('=', 1) for l in open(q, encoding='utf-16').read().split('\n') if l)
            dif = {x for x in tested if back.get(x) != tested[x]}
            assert set(back) == set(code) and dif <= {mk, *live_keys}, (q, dif)
        print(f'OK {fname}  magic {magic}  {len(v)} inputs  mudou so: {sorted(k for k in v if v[k] != tested.get(k))}  -> {len(dirs)} pastas')
