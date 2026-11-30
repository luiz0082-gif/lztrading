r"""Testes da AURELIS_B3 (WINZ26 M1, ticks reais) em harnesses ocultos (C:\ClearMM_TB / C:\ClearMM_TC), janelas curtas.
Inputs-base = os do backtest do usuario (MQL5\Profiles\Tester\AURELIS_B3.WINZ26.M1.20261026_20261114.400.ini); cada job so troca o que esta em 'over'.
Copia o CSV de eventos de cada teste para out/ NA HORA (o testador apaga a pasta do agente no teste seguinte).
Uso: python aur_batch.py jobs.json res.jsonl"""
import os, sys, json, time, shutil, subprocess, threading, queue, glob
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, '..', 'vp')); sys.path.insert(0, os.path.join(HERE, '..', 'vpopt'))
from vp_run import write16, read16, parse
from vp_batch import _hider
TERM = r'C:\Users\luiz_\AppData\Roaming\MetaQuotes\Terminal\698B86206820B42976F30D28CAC50412'
BASE_INI = os.path.join(TERM, 'MQL5', 'Profiles', 'Tester', 'AURELIS_B3.WINZ26.M1.20261026_20261114.400.ini')
EX5 = os.path.join(TERM, 'MQL5', 'Experts', 'AURELIS_B3', 'AURELIS_B3.ex5')
OUT = os.path.join(HERE, 'out')
HARN = [(r'C:\ClearMM_TB', 224), (r'C:\ClearMM_TC', 14)]
DEP = 700

def base_inputs():
    d = {}
    for l in read16(BASE_INI).splitlines():
        if l.startswith('Inp') and '=' in l:
            k, v = l.split('=', 1); d[k] = v.split('||')[0].strip()
    return d

def run(h, mask, job):
    tag = job['tag']
    inp = base_inputs(); inp.update({k: str(v) for k, v in job.get('over', {}).items()})
    if job.get('setfile'): shutil.copy(job['setfile'], os.path.join(h, 'mql5', 'Profiles', 'Tester', tag + '.set'))
    else: write16(os.path.join(h, 'mql5', 'Profiles', 'Tester', tag + '.set'), ''.join('%s=%s\r\n' % kv for kv in inp.items()))
    dst = os.path.join(h, 'mql5', 'experts', 'AURELIS_B3'); os.makedirs(dst, exist_ok=True)
    shutil.copy(EX5, os.path.join(dst, 'AURELIS_B3.ex5'))
    ini = ('[Common]\r\nProxyEnable=1\r\nProxyType=0\r\nProxyAddress=127.0.0.1:9\r\n'
           '[Tester]\r\nExpert=AURELIS_B3\\AURELIS_B3.ex5\r\nExpertParameters=%s.set\r\nSymbol=WINZ26\r\nPeriod=%s\r\nModel=4\r\nExecutionMode=10\r\n'
           'Optimization=0\r\nFromDate=%s\r\nToDate=%s\r\nForwardMode=0\r\nDeposit=%d\r\nCurrency=BRL\r\nLeverage=100\r\nVisual=0\r\n'
           'Report=%s\r\nReplaceReport=1\r\nShutdownTerminal=1\r\n') % (tag, job.get('period', 'M1'), job['a'], job['b'], job.get('dep', DEP), tag)
    ip = os.path.join(h, tag + '.ini'); write16(ip, ini)
    rep = os.path.join(h, tag + '.htm')
    if os.path.exists(rep): os.remove(rep)
    for f in glob.glob(os.path.join(h, 'Tester', 'Agent-*', 'MQL5', 'Files', 'AURELIS_*Events.csv')):
        try: os.remove(f)
        except OSError: pass
    si = subprocess.STARTUPINFO(); si.dwFlags |= subprocess.STARTF_USESHOWWINDOW; si.wShowWindow = 0
    t0 = time.time()
    p = subprocess.Popen([os.path.join(h, 'terminal64.exe'), '/portable', '/config:' + ip], startupinfo=si, creationflags=0x00004000 | 0x08000000)
    try:
        import ctypes; ctypes.windll.kernel32.SetProcessAffinityMask(int(p._handle), mask)
    except Exception: pass
    t_rep = None
    while p.poll() is None:
        time.sleep(2)
        if os.path.exists(rep) and t_rep is None: t_rep = time.time()
        if t_rep and time.time() - t_rep > 12: p.kill(); break
        if time.time() - t0 > 1500: p.kill(); return dict(tag=tag, err='timeout')
    os.makedirs(OUT, exist_ok=True)
    for f in glob.glob(os.path.join(h, 'Tester', 'Agent-*', 'MQL5', 'Files', 'AURELIS_*Events.csv')):
        if job.get('keep', True): shutil.copy(f, os.path.join(OUT, tag + '_events.csv'))
        break
    if not os.path.exists(rep): return dict(tag=tag, err='sem relatorio', secs=round(time.time() - t0))
    if job.get('keep', True): shutil.copy(rep, os.path.join(OUT, tag + '.htm'))
    r = parse(rep, job.get('dep', DEP))
    for ext in ('.htm', '.png', '-holding.png', '-hst.png', '-mfemae.png', '.ini'):
        try: os.remove(os.path.join(h, tag + ext))
        except OSError: pass
    return dict(tag=tag, over=job.get('over', {}), a=job['a'], b=job['b'], ops=r['trades'], net=round(r['net']), pf=round(r['pf'], 2),
                win=round(r['win'], 1), avgw=round(r['avgw'], 1), avgl=round(r['avgl'], 1), dd=round(r['dd']),
                days={k[5:]: round(v) for k, v in sorted(r['days'].items())}, hours={k: [round(v[0]), v[1]] for k, v in sorted(r['hours'].items())},
                maxhold=r['maxhold'], secs=round(time.time() - t0))

def worker(q, h, mask, out, lock, idx):
    time.sleep(20 * idx)
    while True:
        try: job = q.get_nowait()
        except queue.Empty: return
        try: res = run(h, mask, job)
        except Exception as e: res = dict(tag=job['tag'], err=repr(e))
        with lock:
            open(out, 'a').write(json.dumps(res) + '\n')
            print(res.get('tag'), res.get('net'), res.get('pf'), res.get('ops'), res.get('secs'), res.get('err', ''), flush=True)

if __name__ == '__main__':
    jobs = json.load(open(sys.argv[1])); out = sys.argv[2]
    threading.Thread(target=_hider, daemon=True).start()
    q = queue.Queue(); [q.put(j) for j in jobs]; lock = threading.Lock()
    ts = [threading.Thread(target=worker, args=(q, h, m, out, lock, i)) for i, (h, m) in enumerate(HARN[:max(1, min(len(jobs), 2))])]
    [t.start() for t in ts]; [t.join() for t in ts]
    print('FIM', flush=True)
