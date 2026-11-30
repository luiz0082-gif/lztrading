"""WIN_MicroMomento85_ALAV: bateria no harness ISOLADO C:\\ClearMM_Tester (oculto, baixa prioridade, 3 nucleos,
sem tocar no terminal Clear do usuario). Usa os mesmos inputs/testes de run_mm85_suite.py.
Base de ticks do WINZ26 copiada da base do tester do usuario (Tester\\...\\bases\\ClearInvestimentos-DEMO).
Uso: python run_mm85_iso.py C0 V1 V2 ...   (prefixos dos rotulos de TESTS)"""
import ctypes, glob, json, os, shutil, subprocess, sys, time
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
sys.path.insert(0, os.path.join(HERE, '..', 'vp'))
import run_mm85_suite as S
from vp_run import parse, write16

T = r"C:\ClearMM_Tester"
SET_DIR = os.path.join(T, "mql5", "Profiles", "Tester")
OUT = os.path.join(HERE, 'out_mm85_iso')

def agent_dirs():
    return glob.glob(os.path.join(T, 'Tester', 'Agent-*', 'MQL5', 'Files', 'WIN_MicroMomento85'))

def run_one(i, t):
    name = 'MM85I_%02d' % i
    for d in agent_dirs(): shutil.rmtree(d, ignore_errors=True)   # so telemetria deste harness
    it = S.intended(t['ov'])
    write16(os.path.join(SET_DIR, name + '.set'), '; teste ' + t['label'] + '\r\n' + '\r\n'.join(k + '=' + v for k, v in it.items()) + '\r\n')
    ini = ('[Common]\r\nProxyEnable=1\r\nProxyType=0\r\nProxyAddress=127.0.0.1:9\r\n'
           '[Tester]\r\nExpert=WIN_MicroMomento85\\WIN_MicroMomento85_ALAV.ex5\r\nExpertParameters=%s.set\r\nSymbol=%s\r\nPeriod=M5\r\nModel=4\r\n'
           'ExecutionMode=%d\r\nOptimization=0\r\nFromDate=%s\r\nToDate=%s\r\nForwardMode=0\r\nDeposit=%d\r\nCurrency=BRL\r\n'
           'Leverage=100\r\nVisual=0\r\nReport=%s\r\nReplaceReport=1\r\nShutdownTerminal=1\r\n') % (name, S.SYMBOL, S.EXEC, S.A, S.B, S.DEPOSIT, name)
    ip = os.path.join(T, name + '.ini'); write16(ip, ini)
    rep = os.path.join(T, name + '.htm')
    if os.path.exists(rep): os.remove(rep)
    si = subprocess.STARTUPINFO(); si.dwFlags |= subprocess.STARTF_USESHOWWINDOW; si.wShowWindow = 0
    t0 = time.time()
    p = subprocess.Popen([os.path.join(T, 'terminal64.exe'), '/portable', '/config:' + ip], startupinfo=si, creationflags=0x00004000 | 0x08000000)
    try: ctypes.windll.kernel32.SetProcessAffinityMask(int(p._handle), 3584)
    except Exception: pass
    t_rep = None
    while p.poll() is None:
        time.sleep(3)
        if os.path.exists(rep) and t_rep is None: t_rep = time.time()
        if t_rep and time.time() - t_rep > 15: p.kill(); break
        if time.time() - t0 > 2400: p.kill(); break
    od = os.path.join(OUT, t['label']); shutil.rmtree(od, ignore_errors=True); os.makedirs(od)
    res = None
    if os.path.exists(rep):
        res = parse(rep, S.DEPOSIT); res['secs'] = time.time() - t0
        shutil.copy(rep, os.path.join(od, 'report.htm'))
    for d in agent_dirs(): shutil.copytree(d, os.path.join(od, 'telemetry'), dirs_exist_ok=True)
    for lg in glob.glob(os.path.join(T, 'Tester', 'Agent-*', 'logs', time.strftime('%Y%m%d') + '.log')):
        try: shutil.copy(lg, os.path.join(od, 'agent_' + lg.split(os.sep)[-3] + '.log'))
        except OSError: pass
    for q in [ip, rep, os.path.join(SET_DIR, name + '.set')] + glob.glob(os.path.join(T, name + '*.png')):
        try:
            if os.path.exists(q): os.remove(q)
        except OSError: pass
    json.dump({'test': t, 'intended': it, 'report': res}, open(os.path.join(od, 'run.json'), 'w'), indent=1, default=str)
    return res

if __name__ == '__main__':
    want = sys.argv[1:]
    todo = [t for t in S.TESTS if not want or any(t['label'].startswith(w) for w in want)]
    os.makedirs(OUT, exist_ok=True)
    for i, t in enumerate(todo):
        print('INICIO', t['label'], time.strftime('%H:%M:%S'), flush=True)
        r = run_one(i, t)
        print('FIM', t['label'], 'SEM RELATORIO' if not r else 'ops %d liquido %.0f PF %.2f DD %.0f %.0fs' % (r['trades'], r['net'], r['pf'], r['dd'], r['secs']), flush=True)
    print('TUDO_FIM', flush=True)
