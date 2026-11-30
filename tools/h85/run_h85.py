"""WIN_Horarios85: testes na plataforma do usuario (terminal Clear). Fecha o terminal uma vez, roda a fila oculta,
copia a telemetria (MQL5\\Files\\WIN_Horarios85 do agente) e o relatorio, e REABRE o terminal no final.
Todos os inputs vem dos valores padrao do .mq5 (passados explicitamente: o tester guarda inputs da rodada anterior).
Uso: python run_h85.py"""
import glob, json, os, re, shutil, subprocess, sys, time
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, '..', 'vp'))
from vp_run import parse, write16
from userplat import EXE, DATA, PRESETS, PROFILES, TST, close_terminal, reopen

OUT = os.path.join(HERE, 'out')
EXPDIR = os.path.join(HERE, '..', '..', 'MQL5', 'Experts', 'WIN_Horarios85')
ENUMS = {'H85_COMPRA': '0', 'H85_VENDA': '1', 'H85_TR_MOMENTUM': '0', 'H85_TR_EMA': '1', 'H85_TR_ABERTURA': '2',
         'H85_NEU_PULAR': '0', 'H85_NEU_COMPRA': '1', 'H85_NEU_VENDA': '2'}
# ToDate e exclusivo na pratica
# Simbolo de teste: WINZ26 (grafico da corretora). NAO usar WINZ26_R (decisao do usuario, 15/11/2026).
TESTS = [
    dict(label='D_REC100_WINZ26', ea='WIN_Horarios85_REC', sym='WINZ26', a='2026.10.01', b='2026.11.14', ov={}),
]
DEPOSIT, EXEC = 50000, 11

def defaults(ea='WIN_Horarios85'):
    d = {}
    for l in open(os.path.join(EXPDIR, ea + '.mq5'), encoding='latin1'):
        m = re.match(r'^\s*input\s+\w+\s+(Inp\w+)\s*=\s*([^;]+);', l)
        if m:
            v = m.group(2).strip().strip('"')
            d[m.group(1)] = ENUMS.get(v, v)
    return d

def agent_dirs():
    return glob.glob(os.path.join(TST, 'Agent-*', 'MQL5', 'Files', 'WIN_Horarios85'))

def run_one(i, t):
    name = 'H85_UP_%02d' % i
    for d in agent_dirs(): shutil.rmtree(d, ignore_errors=True)
    ea = t.get('ea', 'WIN_Horarios85'); intended = defaults(ea); intended.update({k: str(v) for k, v in t['ov'].items()})
    txt = '; teste WIN_Horarios85\r\n' + '\r\n'.join(k + '=' + v for k, v in intended.items()) + '\r\n'
    for dst in (PRESETS, PROFILES): write16(os.path.join(dst, name + '.set'), txt)
    ini = ('[Tester]\r\nExpert=WIN_Horarios85\\%s.ex5\r\nExpertParameters=%s.set\r\nSymbol=%s\r\nPeriod=M5\r\nModel=4\r\n'
           'ExecutionMode=%d\r\nOptimization=0\r\nFromDate=%s\r\nToDate=%s\r\nForwardMode=0\r\nDeposit=%d\r\nCurrency=BRL\r\n'
           'Leverage=100\r\nVisual=0\r\nReport=%s\r\nReplaceReport=1\r\nShutdownTerminal=1\r\n') % (ea, name, t['sym'], EXEC, t['a'], t['b'], DEPOSIT, name)
    ip = os.path.join(DATA, name + '.ini'); write16(ip, ini)
    rep = os.path.join(DATA, name + '.htm')
    if os.path.exists(rep): os.remove(rep)
    t0 = time.time(); p = subprocess.Popen([EXE, '/config:' + ip]); t_rep = None
    while p.poll() is None:
        time.sleep(5)
        if os.path.exists(rep) and t_rep is None: t_rep = time.time()
        if t_rep and time.time() - t_rep > 30: p.kill(); break
        if time.time() - t0 > 2 * 3600: p.kill(); break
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
    print('inputs:', [defaults(x.get('ea', 'WIN_Horarios85')) for x in TESTS], flush=True)
    print('fechando terminal Clear...', flush=True); close_terminal()
    try:
        for i, t in enumerate(TESTS):
            print('INICIO', t['label'], time.strftime('%H:%M:%S'), flush=True)
            r = run_one(i, t)
            print('FIM', t['label'], 'SEM RELATORIO' if not r else 'ops %d liquido %.0f PF %.2f %.0fs' % (r['trades'], r['net'], r['pf'], r['secs']), flush=True)
    finally:
        print('reabrindo terminal Clear', flush=True); reopen()
    print('TUDO_FIM', flush=True)
