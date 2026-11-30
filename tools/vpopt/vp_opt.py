r"""Otimizacao genetica do VantagePulse v1.09 no harness oculto C:\ClearMM_Tester (todos os agentes), WINZ26_R ticks reais.
Uso: python vp_opt.py <tag> <de> <ate> [grade=1]
Criterio = OnTester da v1.09 (liquido - R$0,50/contrato/op - 0,5 x DD; <30 ops descartado)."""
import os, sys, time, shutil, subprocess, re, csv
from vp_common import write16, base_inputs, STUDY_FIXED, TERM_EXP, OUT
H = r'C:\ClearMM_Tester'
EX = 'VantagePulse_B3_v1.09'
GRID1 = {   # nome: (inicio, passo, fim)
    'InpFastWindowMs': (250, 250, 1500), 'InpMidWindowMs': (1000, 1500, 7000), 'InpSlowWindowMs': (4000, 3000, 16000),
    'InpMinFastTicks': (3, 2, 9), 'InpMinMidTicks': (6, 4, 18), 'InpMinFastMovePoints': (10, 10, 60), 'InpMinMidMovePoints': (20, 20, 80),
    'InpMinFastEfficiency': (0.05, 0.1, 0.45), 'InpMinDirectionalConsistency': (0.45, 0.05, 0.70), 'InpMinSignalScore': (40, 5, 85),
    'InpMaxMidCounterMovePts': (5, 5, 25), 'InpMaxSlowCounterMovePts': (15, 15, 75),
    'InpMinMidRegimeEfficiency': (0.0, 0.05, 0.2), 'InpMinSlowRegimeEfficiency': (0.0, 0.05, 0.15),
    'InpCooldownMs': (200, 600, 2000), 'InpMaxSpreadPoints': (5, 5, 15),
    'InpTakeProfitPoints': (40, 60, 280), 'InpTrailArmPoints': (10, 15, 70), 'InpTrailDistancePoints': (5, 5, 25), 'InpTrailPeakPercent': (20, 20, 60),
    'InpOppositeExitScore': (50, 10, 90), 'InpOppositeExitMinPoints': (0, 5, 10),
    'InpTimeExitSeconds': (10, 30, 130), 'InpTimeExitMinPoints': (0, 5, 10),
    'InpStopType': (0, 1, 1), 'InpStopPoints': (50, 50, 300),
}
BOOLS1 = ['InpUseTakeProfit', 'InpUseTrailing', 'InpUseOppositeSignalExit', 'InpUseTimeExit', 'InpUseReportedTradeFlags']
GRIDS = {'1': (GRID1, BOOLS1)}

def main():
    tag, a, b = sys.argv[1], sys.argv[2], sys.argv[3]
    grid, bools = GRIDS[sys.argv[4] if len(sys.argv) > 4 else '1']
    inp = base_inputs(); inp.update(STUDY_FIXED)
    lines = []
    for k, v in inp.items():
        if k in grid or k in bools: continue
        lines.append('%s=%s' % (k, v))
    for k, (s, st, e) in grid.items(): lines.append('%s=%s||%s||%s||%s||Y' % (k, s, s, st, e))
    for k in bools: lines.append('%s=true||false||0||true||Y' % k)
    write16(os.path.join(H, 'mql5', 'Profiles', 'Tester', tag + '.set'), '\r\n'.join(lines) + '\r\n')
    shutil.copy(os.path.join(TERM_EXP, EX + '.ex5'), os.path.join(H, 'mql5', 'experts', EX + '.ex5'))
    ini = ('[Common]\r\nProxyEnable=1\r\nProxyType=0\r\nProxyAddress=127.0.0.1:9\r\n'
           '[Tester]\r\nExpert=%s.ex5\r\nExpertParameters=%s.set\r\nSymbol=WINZ26_R\r\nPeriod=M1\r\nModel=4\r\n'
           'ExecutionMode=50\r\nOptimization=2\r\nOptimizationCriterion=6\r\nFromDate=%s\r\nToDate=%s\r\nForwardMode=0\r\n'
           'Deposit=50000\r\nCurrency=BRL\r\nLeverage=100\r\nVisual=0\r\nReport=%s\r\nReplaceReport=1\r\nShutdownTerminal=1\r\n') % (EX, tag, a, b, tag)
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
        try:  # copia de seguranca do cache de resultados (o relatorio final pode nao sair)
            import glob
            c = sorted(glob.glob(os.path.join(H, 'Tester', 'cache', 'VantagePulse*.opt')), key=os.path.getmtime)
            if c:
                os.makedirs(OUT, exist_ok=True)
                dst = os.path.join(OUT, tag + '_cache_backup.opt')
                if not os.path.exists(dst) or os.path.getmtime(c[-1]) > os.path.getmtime(dst): shutil.copy(c[-1], dst)
        except Exception: pass
        if t_rep and time.time() - t_rep > 30: p.kill(); break
    os.makedirs(OUT, exist_ok=True)
    if not os.path.exists(rep): print('SEM RELATORIO - cache salvo em out/%s_cache_backup.opt (extrair com cache2jobs.py)' % tag, round(time.time() - t0)); return
    shutil.copy(rep, os.path.join(OUT, tag + '.xml'))
    raw = open(rep, 'rb').read()
    txt = raw.decode('utf-16') if raw[:2] in (b'\xff\xfe', b'\xfe\xff') else raw.decode('utf-8', 'ignore')
    rows = [re.findall(r'<Data[^>]*>(.*?)</Data>', r, re.S) for r in re.findall(r'<Row[^>]*>(.*?)</Row>', txt, re.S)]
    with open(os.path.join(OUT, tag + '_passes.csv'), 'w', newline='') as f:
        w = csv.writer(f, delimiter=';'); [w.writerow(r) for r in rows]
    print('FIM', tag, 'passadas', len(rows) - 1, 'segundos', round(time.time() - t0))

if __name__ == '__main__':
    main()
