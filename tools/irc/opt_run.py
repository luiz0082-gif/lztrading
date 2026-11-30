r"""Otimizacao genetica do IRC HFT no harness oculto C:\ClearMM_Tester (todos os nucleos), ticks reais WINZ26_R.
Uso: python opt_run.py <tag> <de> <ate> [genetic=2|full=1]
Grade em GRID abaixo. Criterio = OnTester do EA (liquido estimado - 0,5 x rebaixamento; <30 ops descartado).
Saida: tools/irc/out/<tag>.xml e <tag>_passes.csv (todas as passadas)."""
import os, sys, time, shutil, subprocess, re, csv
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'vp'))
from vp_run import write16

H = r'C:\ClearMM_Tester'
TERM = r'C:\Users\luiz_\AppData\Roaming\MetaQuotes\Terminal\698B86206820B42976F30D28CAC50412\MQL5\Experts\IRC_HFT'
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'out')

FIXED = {'InpEnableTrading': 'true', 'InpCSVEnabled': 'false', 'InpLogRejections': 'false', 'InpAuditTickCursor': 'false',
         'InpPanelEnabled': 'false'}
# nome: (inicio, passo, fim)
GRID = {
    'InpImpulseWindowMs': (300, 200, 1100),
    'InpMinImpulseDisplacementTicks': (4, 2, 12),
    'InpMinImpulsePathTicks': (6, 2, 14),
    'InpMinImpulseVelocityTicksPerSecond': (5, 5, 20),
    'InpMinDirectionalEfficiency': (0.3, 0.1, 0.8),
    'InpMinRelativeVelocity': (1.0, 0.5, 3.0),
    'InpPauseMinMs': (100, 100, 600),
    'InpPauseMaxMs': (800, 700, 2900),
    'InpMinRetracementTicks': (1, 1, 3),
    'InpMinCounterRatio': (0.55, 0.05, 0.85),
    'InpMinCounterEvents': (1, 1, 4),
    'InpMinCounterVelocityTicksPerSecond': (0, 2, 6),
    'InpTrailActivationTicks': (2, 2, 12),
    'InpGivebackTicks': (1, 1, 4),
    'InpProfitStallMs': (250, 500, 2750),
    'InpMinProfitToCloseTicks': (1, 1, 4),
    'InpContinuationWindowMs': (1500, 1000, 4500),
    'InpMaxImpulseTicks': (40, 40, 120),
}
BOOLS = ['InpUseCounterPressureExit', 'InpEnableContinuation']

# grade 2: corte de cauda virtual sempre ligado (otimiza a distancia) + saida por tempo opcional; bordas da grade 1 alargadas
GRID2 = dict(GRID)
GRID2.update({
    'InpImpulseWindowMs': (100, 200, 900),
    'InpMinImpulseDisplacementTicks': (2, 2, 10),
    'InpMinDirectionalEfficiency': (0.1, 0.1, 0.7),
    'InpTrailActivationTicks': (4, 2, 16),
    'InpVirtualStopTicks': (20, 20, 200),
    'InpMaxHoldMs': (10000, 20000, 90000),
})
FIXED2 = dict(FIXED, InpUseVirtualStop='true')
BOOLS2 = BOOLS + ['InpUseMaxHoldExit']


def main():
    global GRID, FIXED, BOOLS
    tag, a, b = sys.argv[1], sys.argv[2], sys.argv[3]
    mode = int(sys.argv[4]) if len(sys.argv) > 4 else 2
    if len(sys.argv) > 5 and sys.argv[5] == '2': GRID, FIXED, BOOLS = GRID2, FIXED2, BOOLS2
    lines = ['%s=%s' % (k, v) for k, v in FIXED.items()]
    for k, (s, st, e) in GRID.items():
        lines.append('%s=%s||%s||%s||%s||Y' % (k, s, s, st, e))
    for k in BOOLS:
        lines.append('%s=true||false||0||true||Y' % k)
    write16(os.path.join(H, 'mql5', 'Profiles', 'Tester', tag + '.set'), '\r\n'.join(lines) + '\r\n')
    shutil.copy(os.path.join(TERM, 'IRC_HFT_WIN.ex5'), os.path.join(H, 'mql5', 'experts', 'IRC_HFT_WIN.ex5'))
    ini = ('[Common]\r\nProxyEnable=1\r\nProxyType=0\r\nProxyAddress=127.0.0.1:9\r\n'
           '[Tester]\r\nExpert=IRC_HFT_WIN.ex5\r\nExpertParameters=%s.set\r\nSymbol=WINZ26_R\r\nPeriod=M1\r\nModel=4\r\n'
           'ExecutionMode=50\r\nOptimization=%d\r\nOptimizationCriterion=6\r\nFromDate=%s\r\nToDate=%s\r\nForwardMode=0\r\n'
           'Deposit=10000\r\nCurrency=BRL\r\nLeverage=100\r\nVisual=0\r\nReport=%s\r\nReplaceReport=1\r\nShutdownTerminal=1\r\n') % (tag, mode, a, b, tag)
    ip = os.path.join(H, tag + '.ini'); write16(ip, ini)
    rep = os.path.join(H, tag + '.xml')
    if os.path.exists(rep): os.remove(rep)
    si = subprocess.STARTUPINFO(); si.dwFlags |= subprocess.STARTF_USESHOWWINDOW; si.wShowWindow = 0
    t0 = time.time()
    p = subprocess.Popen([os.path.join(H, 'terminal64.exe'), '/portable', '/config:' + ip], startupinfo=si, creationflags=0x00004000 | 0x08000000)
    t_rep = None
    while p.poll() is None:
        time.sleep(20)
        if os.path.exists(rep) and t_rep is None: t_rep = time.time()
        if t_rep and time.time() - t_rep > 30: p.kill(); break
    os.makedirs(OUT, exist_ok=True)
    if not os.path.exists(rep):
        print('SEM RELATORIO', round(time.time() - t0)); return
    shutil.copy(rep, os.path.join(OUT, tag + '.xml'))
    rows = parse_xml(rep)
    with open(os.path.join(OUT, tag + '_passes.csv'), 'w', newline='') as f:
        w = csv.writer(f, delimiter=';'); [w.writerow(r) for r in rows]
    print('FIM', tag, 'passadas', len(rows) - 1, 'segundos', round(time.time() - t0))


def parse_xml(path):
    raw = open(path, 'rb').read()
    txt = raw.decode('utf-16') if raw[:2] in (b'\xff\xfe', b'\xfe\xff') else raw.decode('utf-8', 'ignore')
    rows = []
    for row in re.findall(r'<Row[^>]*>(.*?)</Row>', txt, re.S):
        cells = re.findall(r'<Data[^>]*>(.*?)</Data>', row, re.S)
        rows.append(cells)
    return rows


if __name__ == '__main__':
    main()
