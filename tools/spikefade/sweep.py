"""Varredura paralela do SpikeFade em 3 harnesses ocultos (C:\ClearMM_Tester, _TB, _TC), simbolo WINZ26_R (ticks reais).
Uso: python sweep.py jobs.json results.jsonl   (jobs = [{tag, base, over, a, b}])"""
import os, re, sys, json, time, glob, shutil, subprocess, threading, queue
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'vp'))
from vp_run import read16, write16, parse
ROOT = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..'))
EAD = os.path.join(ROOT, 'MQL5', 'Experts', 'B3_SpikeFade_HFT')
HARN = [(r'C:\ClearMM_Tester', 3584), (r'C:\ClearMM_TB', 224), (r'C:\ClearMM_TC', 14)]
DEP, DELAY = 10000, 50
ENUMS = {'SF_ENTRY_PAUSE': 0, 'SF_ENTRY_CONFIRM': 1, 'SF_STOP_PTS': 0, 'SF_STOP_MONEY': 1}

def defaults():
    d = {}
    srcs = [os.path.join(EAD, 'B3_SpikeFade_HFT.mq5'), os.path.join(ROOT, 'MQL5', 'Include', 'LZ', 'LZB3Eod.mqh')]
    for s in srcs:
        for l in open(s, encoding='utf-8-sig'):
            m = re.match(r'^input\s+(\S+)\s+(Inp\w+)\s*=\s*([^;]+);', l)
            if m:
                v = m.group(3).strip()
                d[m.group(2)] = ENUMS.get(v, v)
    return d

def preset(base):
    d = {}
    for l in open(os.path.join(EAD, 'presets', base + '.set')):
        if '=' in l and not l.startswith(';'):
            k, v = l.strip().split('=', 1); d[k] = v
    return d

def csv_stats(files):
    import csv
    rows = []
    for f in files:
        rows += list(csv.DictReader(open(f, encoding='latin-1'), delimiter=';'))
    if not rows: return {}
    p = [float(x['profit_pts']) for x in rows]; n = [float(x['profit_money_net']) for x in rows]
    fl = [float(x['profit_pts']) for x in rows if x['leg'] == 'FLIP']
    fa = [float(x['profit_pts']) for x in rows if x['leg'] == 'FADE']
    return dict(worst=round(min(n), 0), maemax=round(max(float(x['mae_pts']) for x in rows)), nloss=sum(1 for v in p if v < 0),
                fade_n=len(fa), fade_pts=round(sum(fa)), flip_n=len(fl), flip_pts=round(sum(fl)),
                eod=sum(1 for x in rows if x['exit_reason'] in ('EOD', 'LIMITE_DIA')))

def run(h, mask, job):
    tag = job['tag']
    full = defaults(); full.update(preset(job['base'])); full.update({k: str(v) for k, v in job.get('over', {}).items()})
    full['InpUseStopLoss'] = job.get('over', {}).get('InpUseStopLoss', 'false')
    txt = ''.join('%s=%s\r\n' % (k, v) for k, v in full.items())
    write16(os.path.join(h, 'mql5', 'Profiles', 'Tester', tag + '.set'), txt)
    shutil.copy(os.path.join(EAD, 'B3_SpikeFade_HFT.ex5'), os.path.join(h, 'mql5', 'experts', 'B3_SpikeFade_HFT.ex5'))
    for g in glob.glob(os.path.join(h, 'Tester', 'Agent-*', 'MQL5', 'Files', 'SpikeFade_*csv')):
        try: os.remove(g)
        except OSError: pass
    ini = ('[Common]\r\nProxyEnable=1\r\nProxyType=0\r\nProxyAddress=127.0.0.1:9\r\n'
           '[Tester]\r\nExpert=B3_SpikeFade_HFT.ex5\r\nExpertParameters=%s.set\r\nSymbol=WINZ26_R\r\nPeriod=M1\r\nModel=4\r\n'
           'ExecutionMode=%d\r\nOptimization=0\r\nFromDate=%s\r\nToDate=%s\r\nForwardMode=0\r\nDeposit=%d\r\nCurrency=BRL\r\nLeverage=100\r\n'
           'Visual=0\r\nReport=%s\r\nReplaceReport=1\r\nShutdownTerminal=1\r\n') % (tag, job.get('delay', DELAY), job['a'], job['b'], DEP, tag)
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
        if time.time() - t0 > 3600: p.kill(); return dict(tag=tag, err='timeout')
    if not os.path.exists(rep): return dict(tag=tag, err='sem relatorio')
    r = parse(rep, DEP)
    files = glob.glob(os.path.join(h, 'Tester', 'Agent-*', 'MQL5', 'Files', 'SpikeFade_*operacoes.csv'))
    res = dict(tag=tag, a=job['a'], b=job['b'], over=job.get('over', {}), base=job['base'], ops=r['trades'], net=round(r['net']), pf=round(r['pf'], 2),
               win=round(r['win']), dd=round(r['dd']), days={k[5:]: round(v) for k, v in sorted(r['days'].items())}, secs=round(time.time() - t0))
    res.update(csv_stats(files))
    for g in glob.glob(os.path.join(h, 'Tester', 'Agent-*', 'MQL5', 'Files', 'SpikeFade_*csv')):
        try: os.remove(g)
        except OSError: pass
    for ext in ('.htm', '.png', '-holding.png', '-hst.png', '-mfemae.png', '.ini'):
        try: os.remove(os.path.join(h, tag + ext))
        except OSError: pass
    return res

def worker(q, h, mask, out, lock):
    time.sleep(35 * HARN.index((h, mask)))   # escalona a partida dos terminais
    while True:
        try: job = q.get_nowait()
        except queue.Empty: return
        try:
            res = run(h, mask, job)
            if res.get('ops') == 0 and not res.get('err'):   # agentes dos 3 harnesses disputam a porta 3000: reexecuta
                time.sleep(20 + 15 * HARN.index((h, mask))); res = run(h, mask, job)
        except Exception as e: res = dict(tag=job['tag'], err=repr(e))
        with lock:
            open(out, 'a').write(json.dumps(res) + '\n')
            print(res.get('tag'), res.get('net'), res.get('pf'), res.get('ops'), res.get('err', ''), flush=True)

if __name__ == '__main__':
    jobs = json.load(open(sys.argv[1])); out = sys.argv[2]
    q = queue.Queue(); [q.put(j) for j in jobs]
    lock = threading.Lock(); ts = [threading.Thread(target=worker, args=(q, h, m, out, lock)) for h, m in HARN]
    [t.start() for t in ts]; [t.join() for t in ts]
    print('FIM', flush=True)
