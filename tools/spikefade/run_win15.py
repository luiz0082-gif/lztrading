"""SpikeFade WIN: 2 testes de 15 pregoes no harness oculto C:\ClearMM_Tester, simbolo custom WINZ26_R (ticks 100% reais)."""
import os, re, sys, time, ctypes, subprocess, glob, shutil
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'vp'))
from vp_run import read16, write16, parse, T
ROOT = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..'))
PRE = os.path.join(ROOT, 'MQL5', 'Experts', 'B3_SpikeFade_HFT', 'presets')
OUT = os.path.join(ROOT, 'MQL5', 'Experts', 'B3_SpikeFade_HFT', 'testes')
os.makedirs(OUT, exist_ok=True)
FROM, TO, DEP, DELAY = '2026.10.21', '2026.11.12', 10000, 50

def run(tag, preset):
    txt = open(os.path.join(PRE, preset + '.set')).read()
    write16(os.path.join(T, 'MQL5', 'Profiles', 'Tester', tag + '.set'), txt.replace('\n', '\r\n'))
    ini = ('[Common]\r\nProxyEnable=1\r\nProxyType=0\r\nProxyAddress=127.0.0.1:9\r\n'
           '[Tester]\r\nExpert=B3_SpikeFade_HFT.ex5\r\nExpertParameters=%s.set\r\nSymbol=WINZ26_R\r\nPeriod=M1\r\nModel=4\r\n'
           'ExecutionMode=%d\r\nOptimization=0\r\nFromDate=%s\r\nToDate=%s\r\nForwardMode=0\r\nDeposit=%d\r\nCurrency=BRL\r\nLeverage=100\r\n'
           'Visual=0\r\nReport=%s\r\nReplaceReport=1\r\nShutdownTerminal=1\r\n') % (tag, DELAY, FROM, TO, DEP, tag)
    ip = os.path.join(T, tag + '.ini'); write16(ip, ini)
    rep = os.path.join(T, tag + '.htm')
    if os.path.exists(rep): os.remove(rep)
    si = subprocess.STARTUPINFO(); si.dwFlags |= subprocess.STARTF_USESHOWWINDOW; si.wShowWindow = 0
    t0 = time.time()
    p = subprocess.Popen([os.path.join(T, 'terminal64.exe'), '/portable', '/config:' + ip], startupinfo=si, creationflags=0x00004000 | 0x08000000)
    t_rep = None
    while p.poll() is None:
        time.sleep(3)
        if os.path.exists(rep) and t_rep is None: t_rep = time.time()
        if t_rep and time.time() - t_rep > 15: p.kill(); break
        if time.time() - t0 > 5400: p.kill(); print(tag, 'TIMEOUT', flush=True); return None
    if not os.path.exists(rep): print(tag, 'SEM RELATORIO', flush=True); return None
    shutil.copy(rep, os.path.join(OUT, tag + '.htm'))
    r = parse(rep, DEP); r['secs'] = time.time() - t0
    for g in glob.glob(os.path.join(T, 'Tester', 'Agent-*', 'MQL5', 'Files', 'SpikeFade_*csv')):
        shutil.copy(g, os.path.join(OUT, tag + '_' + os.path.basename(g)))
        try: os.remove(g)
        except OSError: pass
    return r

for tag, preset in (('SF_WIN_mod_15d', 'SpikeFade_WIN_moderado'), ('SF_WIN_agr_15d', 'SpikeFade_WIN_agressivo')):
    r = run(tag, preset)
    if r:
        d = r['days']
        print('%s: ops %d | liquido %.0f | PF %.2f | acerto %.0f%% | medG %.1f medP %.1f | queda max %.0f | saldo min %.0f | dias+ %d/%d | %.0fs' % (
            tag, r['trades'], r['net'], r['pf'], r['win'], r['avgw'], r['avgl'], r['dd'], r['minbal'], sum(1 for v in d.values() if v > 0), len(d), r['secs']), flush=True)
        print('  por dia:', {k[5:]: round(v) for k, v in sorted(d.items())}, flush=True)
print('FIM', flush=True)
