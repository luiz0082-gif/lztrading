"""Converte os presets antigos do FluxMatrix em casos (inputs que faltam = config ao vivo; log/painel/CSV desligados)."""
import os, json
H = os.path.dirname(os.path.abspath(__file__)); W = r'C:\Users\luiz_\OneDrive\Área de Trabalho Luiz'; DL = r'C:\Users\luiz_\Downloads'
P = W + r'\EA & INDICADOR\EA MT5\lztrading\MQL5\Experts\FluxMatrix'
F = [W + r'\fluxmatrix-principal.set', W + r'\fluxmatrix-principal2.set', W + r'\FluxMatrixPRO_Grid_Fixed 01.set', W + r'\FluxMatrixPRO_Grid_ATR 01.set',
     DL + r'\FluxMatrix_PRO_Delivery\FluxMatrix_PRO.set', DL + r'\FluxMatrix_PRO_Delivery_v2\FluxMatrix_PRO.set', DL + r'\FluxMatrix_PRO_Delivery_v2\FluxMatrix_PRO2.set',
     DL + r'\FluxMatrix_PRO_Delivery_PARITY_v3\FluxMatrix_PRO.set', P + r'\FluxMatrix_PRO_Base10k.set', P + r'\FluxMatrix_PRO_Seguro5k.set']
base = json.load(open(os.path.join(H, 'fmx_live.json'))); out = []; names = []
for f in F:
    b = open(f, 'rb').read(); t = b.decode('utf-16') if b[:2] in (b'\xff\xfe', b'\xfe\xff') else b.decode('utf-8', 'ignore')
    d = {}
    for l in t.splitlines():
        if l.startswith('Inp') and '=' in l: k, v = l.split('=', 1); d[k] = v.split('||')[0].strip()
    c = dict(base); used = [k for k in d if k in base]; c.update({k: d[k] for k in used})
    c.update({'InpVerboseLogs': 'false', 'InpShowPanel': 'false', 'InpEnableCsvTelemetry': 'false', 'InpCsvBarsEveryBar': 'false'})
    out.append('|'.join(f'{k}={v}' for k, v in c.items())); names.append(os.path.basename(os.path.dirname(f)) + '/' + os.path.basename(f))
    print(f'{names[-1]}: {len(used)} inputs do preset | lote {c["InpInitialLot"]} mult {c["InpMultiplier"]} niveis {c["InpMaxRecoveryLevels"]} grade {c["InpGridMinPoints"]}-{c["InpGridMaxPoints"]}')
open(os.path.join(H, 'fmx_presets.txt'), 'w').write('\n'.join(out) + '\n'); open(os.path.join(H, 'fmx_presets.names'), 'w').write('\n'.join(names))
