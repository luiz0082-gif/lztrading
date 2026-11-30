"""WIN_MicroMomento85_ALAV: bateria de testes na plataforma do usuario (terminal Clear), COM AUTORIZACAO
explicita do usuario na mensagem (16/11/2026, 5 testes). Fecha o terminal uma vez, roda a fila oculta,
copia telemetria/relatorio e REABRE o terminal no final.
Base: inputs do teste do usuario das 13:25 (base_user_1325.json) + padrao do .mq5 nas chaves ausentes.
Uso: python run_mm85_suite.py"""
import glob, json, os, re, shutil, subprocess, sys, time
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, '..', 'vp'))
from vp_run import parse, write16
from userplat import EXE, DATA, PRESETS, PROFILES, TST, close_terminal, reopen

SRC = os.path.join(HERE, '..', '..', 'MQL5', 'Experts', 'WIN_MicroMomento85', 'WIN_MicroMomento85_ALAV.mq5')
BASE = os.path.join(HERE, 'base_user_1325.json')
OUT = os.path.join(HERE, 'out_mm85')
ENUMS = {'MM_LEV_FIXO': '0', 'MM_LEV_GANHO': '1', 'MM_LEV_ENTRADA': '2', 'MM_LEV_SALDO': '3', 'MM_AMBOS': '0',
         'MM_SO_COMPRA': '1', 'MM_SO_VENDA': '2', 'MM_MARGEM_BASE': '0', 'MM_MARGEM_MAXIMO': '1'}
TESTS = [
    dict(label='C0_controle_SL750_v102_sem_tempo', ov={}),
    dict(label='V1_SL750_tempo_10min300_30min150', ov={'InpSLTimeTighten': 'true', 'InpSLStage1Min': 10, 'InpSLStage1Pts': 300, 'InpSLStage2Min': 30, 'InpSLStage2Pts': 150}),
    dict(label='V2_SL750_tempo_10min300_so_um_degrau', ov={'InpSLTimeTighten': 'true', 'InpSLStage1Min': 10, 'InpSLStage1Pts': 300, 'InpSLStage2Min': 30, 'InpSLStage2Pts': 300}),
    dict(label='V3_SL750_tempo_5min300_20min150', ov={'InpSLTimeTighten': 'true', 'InpSLStage1Min': 5, 'InpSLStage1Pts': 300, 'InpSLStage2Min': 20, 'InpSLStage2Pts': 150}),
    dict(label='V4_SL750_tempo_10min500_30min250', ov={'InpSLTimeTighten': 'true', 'InpSLStage1Min': 10, 'InpSLStage1Pts': 500, 'InpSLStage2Min': 30, 'InpSLStage2Pts': 250}),
    dict(label='C1_controle_SL600_sem_tempo', ov={'InpSLPoints': 600}),
    dict(label='V5_SL600_tempo_10min300_30min150', ov={'InpSLPoints': 600, 'InpSLTimeTighten': 'true', 'InpSLStage1Min': 10, 'InpSLStage1Pts': 300, 'InpSLStage2Min': 30, 'InpSLStage2Pts': 150}),
]
SYMBOL, A, B, DEPOSIT, EXEC = 'WINZ26', '2026.10.01', '2026.11.14', 700, 11

def intended(ov):
    d = {}
    for l in open(SRC, encoding='latin1'):
        m = re.match(r'^\s*input\s+\w+\s+(Inp\w+)\s*=\s*([^;]+);', l)
        if m:
            v = m.group(2).strip().strip('"'); d[m.group(1)] = ENUMS.get(v, v)
    base = json.load(open(BASE))
    for k in d:
        if k in base: d[k] = base[k]
    for k, v in ov.items():
        assert k in d, k
        d[k] = str(v)
    return d

def agent_dirs():
    return glob.glob(os.path.join(TST, 'Agent-*', 'MQL5', 'Files', 'WIN_MicroMomento85'))

def run_one(i, t):
    name = 'MM85S_%02d' % i
    for d in agent_dirs():   # nunca apagar telemetria do usuario sem guardar copia
        if os.listdir(d):
            bk = os.path.join(OUT, '_backup_telemetria', time.strftime('%Y%m%d_%H%M%S'), os.path.basename(os.path.dirname(os.path.dirname(os.path.dirname(d)))))
            shutil.copytree(d, bk, dirs_exist_ok=True)
        shutil.rmtree(d, ignore_errors=True)
    it = intended(t['ov'])
    txt = '; teste ' + t['label'] + '\r\n' + '\r\n'.join(k + '=' + v for k, v in it.items()) + '\r\n'
    for dst in (PRESETS, PROFILES): write16(os.path.join(dst, name + '.set'), txt)
    ini = ('[Tester]\r\nExpert=WIN_MicroMomento85\\WIN_MicroMomento85_ALAV.ex5\r\nExpertParameters=%s.set\r\nSymbol=%s\r\nPeriod=M5\r\nModel=4\r\n'
           'ExecutionMode=%d\r\nOptimization=0\r\nFromDate=%s\r\nToDate=%s\r\nForwardMode=0\r\nDeposit=%d\r\nCurrency=BRL\r\n'
           'Leverage=100\r\nVisual=0\r\nReport=%s\r\nReplaceReport=1\r\nShutdownTerminal=1\r\n') % (name, SYMBOL, EXEC, A, B, DEPOSIT, name)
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
    json.dump({'test': t, 'intended': it, 'report': res}, open(os.path.join(od, 'run.json'), 'w'), indent=1, default=str)
    return res

if __name__ == '__main__':
    os.makedirs(OUT, exist_ok=True)
    for t in TESTS:
        it = intended(t['ov']); print(t['label'], len(it), {k: it[k] for k in ('InpSLPoints', 'InpSLTimeTighten', 'InpSLStage1Min', 'InpSLStage1Pts', 'InpSLStage2Min', 'InpSLStage2Pts', 'InpLevMode', 'InpLevMaxContracts', 'InpUseStopLoss', 'InpUseDailyTarget', 'InpUseDailyLoss')}, flush=True)
    print('fechando terminal Clear...', flush=True); close_terminal()
    try:
        for i, t in enumerate(TESTS):
            print('INICIO', t['label'], time.strftime('%H:%M:%S'), flush=True)
            r = run_one(i, t)
            print('FIM', t['label'], 'SEM RELATORIO' if not r else 'ops %d liquido %.0f PF %.2f %.0fs' % (r['trades'], r['net'], r['pf'], r['secs']), flush=True)
    finally:
        print('reabrindo terminal Clear', flush=True); reopen()
    print('TUDO_FIM', flush=True)
