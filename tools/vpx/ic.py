"""Backtests do VantagePulse XAUUSD NA PLATAFORMA DO USUARIO (IC Markets instalado). Fecha o IC uma vez, roda, reabre."""
import os, re, subprocess, sys, time, shutil
EXE = r"C:\Program Files\MetaTrader 5 IC Markets Global\terminal64.exe"
H = '010E047102812FC0C18890992854220E'
DATA = os.path.join(os.environ['APPDATA'], 'MetaQuotes', 'Terminal', H)
PRESETS = os.path.join(DATA, 'MQL5', 'Presets'); PROFILES = os.path.join(DATA, 'MQL5', 'Profiles', 'Tester')
BASE = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', 'MQL5', 'Experts', 'VantagePulse_XAUUSD', 'presets', 'VantagePulse_XAUUSD_v100_SEM_STOP.set')
def read16(p):
    b = open(p, 'rb').read(); return b.decode('utf-16' if b[:2] in (b'\xff\xfe', b'\xfe\xff') else 'utf-8', errors='ignore')
def write16(p, s): open(p, 'wb').write(b'\xff\xfe' + s.encode('utf-16-le'))
def kv(path):
    d = {}
    for l in read16(path).splitlines():
        m = re.match(r'^(Inp\w+)=([^|\r\n]*)', l)
        if m: d[m.group(1)] = m.group(2).strip()
    return d
def close_terminal():
    subprocess.run(['powershell', '-NoProfile', '-Command',
      "$p=Get-Process terminal64 -ErrorAction SilentlyContinue | Where-Object { $_.Path -like 'C:\Program Files\MetaTrader 5 IC Markets Global\*' }; "
      "foreach($x in $p){ [void]$x.CloseMainWindow(); if(-not $x.WaitForExit(40000)){ Stop-Process -Id $x.Id -Force } }; Start-Sleep 3"], capture_output=True)
def kill_all():
    subprocess.run(['powershell','-NoProfile','-Command',"Get-Process terminal64,metatester64 -ErrorAction SilentlyContinue | Where-Object { $_.Path -like '*IC Markets*' } | Stop-Process -Force; Start-Sleep 2"],capture_output=True)
def reopen(): subprocess.Popen([EXE])
def run(tag, a, b, over=None, base=BASE, deposit=1000, expert='VantagePulse_XAUUSD\VantagePulse_XAUUSD_v1.00.ex5', timeout=5400, keep=None):
    d = kv(base); d.update({k: str(v) for k, v in (over or {}).items()})
    sn = tag + '_set.set'
    txt = '; tmp\r\n' + '\r\n'.join('%s=%s' % kv_ for kv_ in d.items()) + '\r\n'
    for dst in (PRESETS, PROFILES): write16(os.path.join(dst, sn), txt)
    ini = ('[Tester]\r\nExpert=%s\r\nExpertParameters=%s\r\nSymbol=XAUUSD\r\nPeriod=M1\r\nModel=4\r\nExecutionMode=12\r\nOptimization=0\r\n'
           'FromDate=%s\r\nToDate=%s\r\nForwardMode=0\r\nDeposit=%d\r\nCurrency=USD\r\nLeverage=500\r\nVisual=0\r\nReport=%s\r\nReplaceReport=1\r\nShutdownTerminal=1\r\n') % (expert, sn, a, b, deposit, tag)
    ip = os.path.join(DATA, tag + '.ini'); write16(ip, ini)
    rep = os.path.join(DATA, tag + '.htm')
    if os.path.exists(rep): os.remove(rep)
    t0 = time.time(); p = subprocess.Popen([EXE, '/config:' + ip]); t_rep = None
    while p.poll() is None:
        time.sleep(3)
        if os.path.exists(rep) and t_rep is None: t_rep = time.time()
        if t_rep and time.time() - t_rep > 25: p.kill(); break
        if time.time() - t0 > timeout: p.kill(); break
    ok = os.path.exists(rep)
    if ok and keep: shutil.copy(rep, keep)
    for ext in ('.png', '-holding.png', '-hst.png', '-mfemae.png', '.ini'):
        q = os.path.join(DATA, tag + ext)
        if os.path.exists(q):
            try: os.remove(q)
            except OSError: pass
    for dst in (PRESETS, PROFILES):
        try: os.remove(os.path.join(dst, sn))
        except OSError: pass
    return (rep if ok else None), time.time() - t0
if __name__ == '__main__':
    close_terminal()
    r, s = run('VPX_base', '2026.10.01', '2026.10.31', keep=os.path.join(os.path.dirname(os.path.abspath(__file__)), 'base_oct.htm'))
    print(r, s, flush=True)
    reopen()
