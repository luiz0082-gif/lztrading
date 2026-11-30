r"""Testes simples do VantagePulse nos 3 harnesses ocultos em paralelo, sempre com TODAS as chaves (o tester guarda inputs antigos).
Uso: python vp_batch.py jobs.json res.jsonl ; job = {tag, ex: 'VantagePulse_B3_v1.09', a, b, over: {}, delay?, keep?}"""
import os, sys, json, time, shutil, subprocess, threading, queue
from vp_common import write16, parse, base_inputs, STUDY_FIXED, TERM_EXP, OUT
HARN = [(r'C:\ClearMM_TB', 224), (r'C:\ClearMM_TC', 14), (r'C:\ClearMM_Tester', 3584)]  # Tester por ultimo: outro processo (VectraGuard) tambem o usa
DEP = 50000

def run(h, mask, job):
    tag = job['tag']; ex = job.get('ex', 'VantagePulse_B3_v1.09')
    inp = base_inputs(); inp.update(STUDY_FIXED); inp.update({k: str(v) for k, v in job.get('over', {}).items()})
    dst_set = os.path.join(h, 'mql5', 'Profiles', 'Tester', tag + '.set')
    if job.get('setfile'): shutil.copy(job['setfile'], dst_set)  # verificacao: roda o proprio arquivo de preset
    else: write16(dst_set, ''.join('%s=%s\r\n' % kv for kv in inp.items()))
    shutil.copy(os.path.join(TERM_EXP, ex + '.ex5'), os.path.join(h, 'mql5', 'experts', ex + '.ex5'))
    ini = ('[Common]\r\nProxyEnable=1\r\nProxyType=0\r\nProxyAddress=127.0.0.1:9\r\n'
           '[Tester]\r\nExpert=%s.ex5\r\nExpertParameters=%s.set\r\nSymbol=WINZ26_R\r\nPeriod=M1\r\nModel=4\r\nExecutionMode=%d\r\n'
           'Optimization=0\r\nFromDate=%s\r\nToDate=%s\r\nForwardMode=0\r\nDeposit=%d\r\nCurrency=BRL\r\nLeverage=100\r\nVisual=0\r\n'
           'Report=%s\r\nReplaceReport=1\r\nShutdownTerminal=1\r\n') % (ex, tag, job.get('delay', 50), job['a'], job['b'], DEP, tag)
    ip = os.path.join(h, tag + '.ini'); write16(ip, ini)
    rep = os.path.join(h, tag + '.htm')
    if os.path.exists(rep): os.remove(rep)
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
        if time.time() - t0 > 5400: p.kill(); return dict(tag=tag, err='timeout')
    if not os.path.exists(rep): return dict(tag=tag, err='sem relatorio', secs=round(time.time() - t0))
    r = parse(rep, DEP)
    if job.get('keep'):
        os.makedirs(OUT, exist_ok=True); shutil.copy(rep, os.path.join(OUT, tag + '.htm'))
    for ext in ('.htm', '.png', '-holding.png', '-hst.png', '-mfemae.png', '.ini'):
        try: os.remove(os.path.join(h, tag + ext))
        except OSError: pass
    return dict(tag=tag, over=job.get('over', {}), a=job['a'], b=job['b'], delay=job.get('delay', 50), ops=r['trades'], net=round(r['net']),
                pf=round(r['pf'], 2), win=round(r['win'], 1), avgw=round(r['avgw'], 1), avgl=round(r['avgl'], 1), dd=round(r['dd']),
                days={k[5:]: round(v) for k, v in sorted(r['days'].items())}, maxhold=r['maxhold'], secs=round(time.time() - t0))


def _hider():
    """Esconde continuamente janelas dos terminais/agentes dos harnesses (pastas ClearMM_), nunca dos terminais do usuario."""
    import ctypes
    from ctypes import wintypes
    u, k = ctypes.windll.user32, ctypes.windll.kernel32
    cache = {}
    def owned(pid):
        if pid in cache: return cache[pid]
        h = k.OpenProcess(0x1000, False, pid); ok = False
        if h:
            buf = ctypes.create_unicode_buffer(520); n = wintypes.DWORD(520)
            if k.QueryFullProcessImageNameW(h, 0, buf, ctypes.byref(n)): ok = buf.value.lower().startswith('c:\\clearmm_')
            k.CloseHandle(h)
        cache[pid] = ok; return ok
    CB = ctypes.WINFUNCTYPE(wintypes.BOOL, wintypes.HWND, wintypes.LPARAM)
    def cb(hwnd, _):
        pid = wintypes.DWORD(); u.GetWindowThreadProcessId(hwnd, ctypes.byref(pid))
        if u.IsWindowVisible(hwnd) and owned(pid.value): u.ShowWindow(hwnd, 0)
        return True
    f = CB(cb)
    while True:
        u.EnumWindows(f, 0); time.sleep(0.15)

def worker(q, h, mask, out, lock, idx):
    time.sleep(35 * idx)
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
    n = max(1, min(len(jobs), int(sys.argv[3]) if len(sys.argv) > 3 else 3))
    ts = [threading.Thread(target=worker, args=(q, h, m, out, lock, i)) for i, (h, m) in enumerate(HARN[:n])]
    [t.start() for t in ts]; [t.join() for t in ts]
    print('FIM', flush=True)
