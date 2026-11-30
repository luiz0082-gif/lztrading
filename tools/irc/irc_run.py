r"""Testes do IRC HFT nos harnesses ocultos (C:\ClearMM_Tester, _TB, _TC), em paralelo.
Uso: python irc_run.py jobs.json results.jsonl
job = {tag, ea: "WIN"|"WDO", symbol, a, b, over: {input: valor}, delay?}
Os inputs nao listados ficam no padrao do EA. Coleta: relatorio .htm, trades/events/feed CSV e log do agente."""
import os, sys, csv, json, time, glob, shutil, subprocess, threading, queue, collections
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'vp'))
from vp_run import write16, parse

TERM = r'C:\Users\luiz_\AppData\Roaming\MetaQuotes\Terminal\698B86206820B42976F30D28CAC50412\MQL5\Experts\IRC_HFT'
HARN = [(r'C:\ClearMM_Tester', 3584), (r'C:\ClearMM_TB', 224), (r'C:\ClearMM_TC', 14)]
DEP, DELAY = 10000, 50
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'out')


def agent_files(h, ea):
    return glob.glob(os.path.join(h, 'Tester', 'Agent-*', 'MQL5', 'Files', 'IRC_HFT', ea, '*'))


def read_csv(files, suffix):
    rows = []
    for f in files:
        if f.endswith(suffix):
            rows += list(csv.DictReader(open(f, encoding='latin-1'), delimiter=';'))
    return rows


def stats(tr, ev):
    s = {}
    for leg in ('FADE', 'CONTINUATION'):
        r = [x for x in tr if x['leg_type'] == leg]
        g = [float(x['gross_profit_ticks']) for x in r]
        n = [float(x['net_profit_estimated']) for x in r]
        s[leg] = dict(n=len(r), win=sum(1 for v in g if v > 0), gross_ticks=round(sum(g), 1), gross_money=round(sum(float(x['gross_profit_money']) for x in r), 2),
                      net_est=round(sum(n), 2), worst=round(min(n), 2) if n else None, mae_max=round(max((float(x['mae_ticks']) for x in r), default=0), 1),
                      hold_med=sorted(int(x['hold_time_ms']) for x in r)[len(r) // 2] if r else None,
                      exits=dict(collections.Counter(x['exit_reason'] for x in r)))
    s['events'] = dict(collections.Counter(x['event_type'] for x in ev))
    s['reasons_end'] = dict(collections.Counter(x['reason_code'] for x in ev if x['event_type'] == 'EPISODE_END'))
    s['rejects'] = dict(collections.Counter(x['reason_code'] for x in ev if x['event_type'] in ('IMPULSE_REJECTED', 'ENTRY_BLOCKED')))
    s['audit'] = [x['detail'] for x in ev if x['event_type'] == 'AUDIT_TICK_CURSOR']
    s['series'] = [x['reason_code'] for x in ev if x['event_type'] == 'FEED_VALIDATION']
    return s


def run(h, mask, job):
    tag, ea = job['tag'], job['ea']
    over = dict(job.get('over', {}))
    txt = ''.join('%s=%s\r\n' % (k, v) for k, v in over.items())
    write16(os.path.join(h, 'mql5', 'Profiles', 'Tester', tag + '.set'), txt)
    exn = 'IRC_HFT_%s.ex5' % ea
    shutil.copy(os.path.join(TERM, exn), os.path.join(h, 'mql5', 'experts', exn))
    for g in agent_files(h, ea):
        try: os.remove(g)
        except OSError: pass
    for g in glob.glob(os.path.join(h, 'Tester', 'Agent-*', 'logs', '*.log')):
        try: os.remove(g)
        except OSError: pass
    ini = ('[Common]\r\nProxyEnable=1\r\nProxyType=0\r\nProxyAddress=127.0.0.1:9\r\n'
           '[Tester]\r\nExpert=%s\r\nExpertParameters=%s.set\r\nSymbol=%s\r\nPeriod=M1\r\nModel=4\r\n'
           'ExecutionMode=%d\r\nOptimization=0\r\nFromDate=%s\r\nToDate=%s\r\nForwardMode=0\r\nDeposit=%d\r\nCurrency=BRL\r\nLeverage=100\r\n'
           'Visual=0\r\nReport=%s\r\nReplaceReport=1\r\nShutdownTerminal=1\r\n') % (exn, tag, job['symbol'], job.get('delay', DELAY), job['a'], job['b'], job.get('dep', DEP), tag)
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
    dst = os.path.join(OUT, tag); os.makedirs(dst, exist_ok=True)
    files = agent_files(h, ea)
    for f in files: shutil.copy(f, dst)
    for g in glob.glob(os.path.join(h, 'Tester', 'Agent-*', 'logs', '*.log')): shutil.copy(g, os.path.join(dst, 'agent_' + os.path.basename(g)))
    if not os.path.exists(rep): return dict(tag=tag, err='sem relatorio', secs=round(time.time() - t0))
    shutil.copy(rep, dst)
    r = parse(rep, job.get('dep', DEP))
    res = dict(tag=tag, ea=ea, symbol=job['symbol'], a=job['a'], b=job['b'], over=over, ops=r['trades'], net=round(r['net']), pf=round(r['pf'], 2),
               win=round(r['win']), dd=round(r['dd']), days={k[5:]: round(v) for k, v in sorted(r['days'].items())}, secs=round(time.time() - t0))
    res.update(stats(read_csv(files, '_trades.csv'), read_csv(files, '_events.csv')))
    for ext in ('.htm', '.png', '-holding.png', '-hst.png', '-mfemae.png', '.ini'):
        try: os.remove(os.path.join(h, tag + ext))
        except OSError: pass
    return res


def worker(q, h, mask, out, lock):
    time.sleep(35 * HARN.index((h, mask)))
    while True:
        try: job = q.get_nowait()
        except queue.Empty: return
        try:
            res = run(h, mask, job)
            if res.get('ops') == 0 and not res.get('events') and not res.get('err'):
                time.sleep(20 + 15 * HARN.index((h, mask))); res = run(h, mask, job)
        except Exception as e: res = dict(tag=job['tag'], err=repr(e))
        with lock:
            open(out, 'a').write(json.dumps(res) + '\n')
            print(res.get('tag'), res.get('net'), res.get('pf'), res.get('ops'), res.get('err', ''), flush=True)


if __name__ == '__main__':
    jobs = json.load(open(sys.argv[1])); out = sys.argv[2]
    q = queue.Queue(); [q.put(j) for j in jobs]
    lock = threading.Lock()
    ts = [threading.Thread(target=worker, args=(q, h, m, out, lock)) for h, m in HARN[:max(1, min(len(jobs), 3))]]
    [t.start() for t in ts]; [t.join() for t in ts]
    print('FIM', flush=True)
