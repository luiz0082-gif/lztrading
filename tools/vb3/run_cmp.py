"""Comparativo MM v1.20 (set WIN_SABADO do usuario, exato) x VectraB3 v1.02 (set equivalente) nos 2 periodos de 15 dias.
Plataforma do usuario: fecha o terminal Clear uma vez, roda oculto, copia relatorio + telemetria, reabre."""
import glob, json, os, shutil, subprocess, sys, time
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, '..', 'vp'))
from vp_run import parse, write16, read16
from userplat import EXE, DATA, PRESETS, PROFILES, TST, close_terminal, reopen

OUT = os.path.join(HERE, 'out_cmp')
SYMBOL, DEPOSIT, EXEC = 'WINZ26_R', 50000, 12
PERIODS = [('A', '2026.10.13', '2026.10.28'), ('B', '2026.10.28', '2026.11.12')]   # ToDate exclusivo
SYSTEMS = [
    dict(sys='MM120', expert='MicroMomentum\\MicroMomentum_B3_v120.ex5', preset='MicroMomentum_B3_v120_WIN_SABADO.set', tel='MicroMomentum_B3'),
    dict(sys='VB3', expert='VectraB3\\VectraB3.ex5', preset='VectraB3_v102_WIN_SET_USUARIO.set', tel='VectraB3'),
]

def run_one(i, s, per):
    label = '%s_%s' % (s['sys'], per[0]); name = 'VB3_CMP_%02d' % i
    tdirs = lambda: glob.glob(os.path.join(TST, 'Agent-*', 'MQL5', 'Files', s['tel']))
    for d in tdirs(): shutil.rmtree(d, ignore_errors=True)
    raw = read16(os.path.join(PRESETS, s['preset']))           # set copiado inteiro (todas as chaves, inclusive vazias)
    for dst in (PRESETS, PROFILES): write16(os.path.join(dst, name + '.set'), raw)
    ini = ('[Tester]\r\nExpert=%s\r\nExpertParameters=%s.set\r\nSymbol=%s\r\nPeriod=M1\r\nModel=4\r\nExecutionMode=%d\r\nOptimization=0\r\n'
           'FromDate=%s\r\nToDate=%s\r\nForwardMode=0\r\nDeposit=%d\r\nCurrency=BRL\r\nLeverage=100\r\nVisual=0\r\nReport=%s\r\n'
           'ReplaceReport=1\r\nShutdownTerminal=1\r\n') % (s['expert'], name, SYMBOL, EXEC, per[1], per[2], DEPOSIT, name)
    ip = os.path.join(DATA, name + '.ini'); write16(ip, ini); rep = os.path.join(DATA, name + '.htm')
    if os.path.exists(rep): os.remove(rep)
    t0 = time.time(); p = subprocess.Popen([EXE, '/config:' + ip]); t_rep = None
    while p.poll() is None:
        time.sleep(5)
        if os.path.exists(rep) and t_rep is None: t_rep = time.time()
        if t_rep and time.time() - t_rep > 30: p.kill(); break
        if time.time() - t0 > 3 * 3600: p.kill(); break
    od = os.path.join(OUT, label); shutil.rmtree(od, ignore_errors=True); os.makedirs(od)
    res = None
    if os.path.exists(rep):
        res = parse(rep, DEPOSIT); res['secs'] = time.time() - t0; shutil.copy(rep, os.path.join(od, 'report.htm'))
    for d in tdirs(): shutil.copytree(d, os.path.join(od, 'telemetry'), dirs_exist_ok=True)
    for q in [ip, rep] + [os.path.join(x, name + '.set') for x in (PRESETS, PROFILES)] + glob.glob(os.path.join(DATA, name + '*.png')):
        try:
            if os.path.exists(q): os.remove(q)
        except OSError: pass
    json.dump({'sys': s, 'period': per, 'report': res}, open(os.path.join(od, 'run.json'), 'w'), indent=1, default=str)
    return label, res

if __name__ == '__main__':
    os.makedirs(OUT, exist_ok=True)
    print('fechando terminal Clear...', flush=True); close_terminal()
    try:
        i = 0
        for per in PERIODS:
            for s in SYSTEMS:
                label, r = run_one(i, s, per); i += 1
                print('FIM', label, 'SEM RELATORIO' if not r else 'ops %d liquido %.0f PF %.2f dias+ %d/%d pior dia %.0f queda %.0f %.0fs' % (
                    r['trades'], r['net'], r['pf'], sum(v > 0 for v in r['days'].values()), len(r['days']),
                    min(r['days'].values()) if r['days'] else 0, r['dd'], r['secs']), flush=True)
    finally:
        print('reabrindo terminal Clear', flush=True); reopen()
    print('TUDO_FIM', flush=True)
