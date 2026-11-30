"""VectraB3: testes funcionais na plataforma do usuario (terminal Clear). Fecha o terminal uma vez, roda a fila oculta,
copia a telemetria do EA (MQL5\\Files\\VectraB3 do agente do tester) e o relatorio, e REABRE o terminal no final.
Uso: python run_vb3.py  -> escreve tools/vb3/out/<label>/ e imprime resumo."""
import glob, json, os, shutil, subprocess, sys, time
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, '..', 'vp'))
from vp_run import parse, write16, read16
from userplat import EXE, DATA, PRESETS, PROFILES, TST, close_terminal, reopen, kv

OUT = os.path.join(HERE, 'out')
PRESET = 'VectraB3_v100_WIN_ESCADA_LUCRO.set'
TESTS = [
    # ToDate do tester e exclusivo na pratica (o dia final nao opera): 13-28 cobre 13..27/10; 28-12 cobre 28/10..11/11
    dict(label='A_20261013_20261027', a='2026.10.13', b='2026.10.28'),
    dict(label='B_20261028_20261111', a='2026.10.28', b='2026.11.12'),
]
SYMBOL, DEPOSIT, EXEC = 'WINZ26_R', 50000, 12

def agent_dirs():
    return glob.glob(os.path.join(TST, 'Agent-*', 'MQL5', 'Files', 'VectraB3'))

def run_one(i, t):
    name = 'VB3_UP_%02d' % i
    for d in agent_dirs(): shutil.rmtree(d, ignore_errors=True)
    intended = kv(os.path.join(PRESETS, PRESET))
    txt = '; teste funcional VectraB3\r\n' + '\r\n'.join(k + '=' + v for k, v in intended.items()) + '\r\n'
    for dst in (PRESETS, PROFILES): write16(os.path.join(dst, name + '.set'), txt)
    ini = ('[Tester]\r\nExpert=VectraB3\\VectraB3.ex5\r\nExpertParameters=%s.set\r\nSymbol=%s\r\nPeriod=M1\r\nModel=4\r\n'
           'ExecutionMode=%d\r\nOptimization=0\r\nFromDate=%s\r\nToDate=%s\r\nForwardMode=0\r\nDeposit=%d\r\nCurrency=BRL\r\n'
           'Leverage=100\r\nVisual=0\r\nReport=%s\r\nReplaceReport=1\r\nShutdownTerminal=1\r\n') % (name, SYMBOL, EXEC, t['a'], t['b'], DEPOSIT, name)
    ip = os.path.join(DATA, name + '.ini'); write16(ip, ini)
    rep = os.path.join(DATA, name + '.htm')
    if os.path.exists(rep): os.remove(rep)
    t0 = time.time(); p = subprocess.Popen([EXE, '/config:' + ip]); t_rep = None
    while p.poll() is None:
        time.sleep(5)
        if os.path.exists(rep) and t_rep is None: t_rep = time.time()
        if t_rep and time.time() - t_rep > 30: p.kill(); break
        if time.time() - t0 > 3 * 3600: p.kill(); break
    od = os.path.join(OUT, t['label']); shutil.rmtree(od, ignore_errors=True); os.makedirs(od)
    res = None
    if os.path.exists(rep):
        res = parse(rep, DEPOSIT); res['secs'] = time.time() - t0
        shutil.copy(rep, os.path.join(od, 'report.htm'))
    for d in agent_dirs(): shutil.copytree(d, os.path.join(od, 'telemetry'), dirs_exist_ok=True)
    for q in [ip, rep] + [os.path.join(x, name + '.set') for x in (PRESETS, PROFILES)] + glob.glob(os.path.join(DATA, name + '*.png')):
        try:
            if os.path.exists(q): os.remove(q)
        except OSError: pass
    json.dump({'test': t, 'intended': intended, 'report': res}, open(os.path.join(od, 'run.json'), 'w'), indent=1, default=str)
    return res

if __name__ == '__main__':
    os.makedirs(OUT, exist_ok=True)
    print('fechando terminal Clear...', flush=True); close_terminal()
    try:
        for i, t in enumerate(TESTS):
            print('INICIO', t['label'], time.strftime('%H:%M:%S'), flush=True)
            r = run_one(i, t)
            print('FIM', t['label'], 'SEM RELATORIO' if not r else 'ops %d liquido %.0f PF %.2f %.0fs' % (r['trades'], r['net'], r['pf'], r['secs']), flush=True)
    finally:
        print('reabrindo terminal Clear', flush=True); reopen()
    print('TUDO_FIM', flush=True)
