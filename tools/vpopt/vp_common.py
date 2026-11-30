r"""Base comum do estudo VantagePulse v1.09: preset de referencia (todas as chaves) e utilitarios."""
import os, sys
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'vp'))
from vp_run import write16, read16, parse
PROJ = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..')
BASE_SET = os.path.join(PROJ, 'MQL5', 'Experts', 'VantagePulse_B3', 'presets', 'VantagePulse_B3_v108_CALIB_SEMSTOP_TEMPO60.set')
TERM_EXP = r'C:\Users\luiz_\AppData\Roaming\MetaQuotes\Terminal\698B86206820B42976F30D28CAC50412\MQL5\Experts'
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'out')
# fixos do estudo: tester rapido, sem telemetria pesada, 1 contrato, stops virtuais, fechamento 17:30 (regra B3 do projeto)
STUDY_FIXED = {'InpShowPanel': 'false', 'InpEnableCSV': 'false', 'InpVerboseBlocks': 'false', 'InpDiagnosticEveryMs': '0',
               'InpAuditTradeDetail': 'false', 'InpLots': '1.0', 'InpLadderEnable': 'false', 'InpVirtualStops': 'true',
               'InpEodHour': '17', 'InpEodMinute': '30', 'InpUseDailyLossLimit': 'false', 'InpCostPerContractRT': '0.0'}

def base_inputs():
    d = {}
    for l in read16(BASE_SET).splitlines():
        l = l.strip()
        if l and not l.startswith(';') and '=' in l:
            k, v = l.split('=', 1); d[k] = v.split('||')[0]
    return d
