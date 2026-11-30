"""Verifica um preset do WIN_MicroMomento85 rodando O PROPRIO ARQUIVO .set no tester da plataforma do usuario.
Fecha o terminal Clear, roda oculto, copia telemetria/relatorio e reabre o terminal.
Uso: python run_preset_mm85.py <arquivo.set em MQL5\\Profiles\\Tester> <de AAAA.MM.DD> <ate AAAA.MM.DD exclusivo>"""
import glob, os, shutil, subprocess, sys, time
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, '..', 'vp'))
from vp_run import parse, write16
from userplat import EXE, DATA, TST, close_terminal, reopen

PRESET, A, B = sys.argv[1], sys.argv[2], sys.argv[3]
SYMBOL, DEPOSIT, EXEC = 'WINZ26', 50000, 11
OUT = os.path.join(HERE, 'out', 'MM85_' + os.path.splitext(PRESET)[0] + '_' + A.replace('.', '') + '_' + B.replace('.', ''))

def agent_dirs():
    return glob.glob(os.path.join(TST, 'Agent-*', 'MQL5', 'Files', 'WIN_MicroMomento85'))

if __name__ == '__main__':
    name = 'MM85_PRESETCHK'
    ini = ('[Tester]\r\nExpert=WIN_MicroMomento85\\WIN_MicroMomento85.ex5\r\nExpertParameters=%s\r\nSymbol=%s\r\nPeriod=M5\r\nModel=4\r\n'
           'ExecutionMode=%d\r\nOptimization=0\r\nFromDate=%s\r\nToDate=%s\r\nForwardMode=0\r\nDeposit=%d\r\nCurrency=BRL\r\n'
           'Leverage=100\r\nVisual=0\r\nReport=%s\r\nReplaceReport=1\r\nShutdownTerminal=1\r\n') % (PRESET, SYMBOL, EXEC, A, B, DEPOSIT, name)
    ip = os.path.join(DATA, name + '.ini'); write16(ip, ini)   # .ini criado ANTES de abrir o terminal
    rep = os.path.join(DATA, name + '.htm')
    if os.path.exists(rep): os.remove(rep)
    for d in agent_dirs(): shutil.rmtree(d, ignore_errors=True)
    print('fechando terminal Clear...', flush=True); close_terminal()
    try:
        t0 = time.time(); p = subprocess.Popen([EXE, '/config:' + ip]); t_rep = None
        while p.poll() is None:
            time.sleep(3)
            if os.path.exists(rep) and t_rep is None: t_rep = time.time()
            if t_rep and time.time() - t_rep > 20: p.kill(); break
            if time.time() - t0 > 3600: p.kill(); break
        shutil.rmtree(OUT, ignore_errors=True); os.makedirs(OUT)
        if os.path.exists(rep):
            r = parse(rep, DEPOSIT); shutil.copy(rep, os.path.join(OUT, 'report.htm'))
            print('ops %d liquido %.0f PF %.2f %.0fs' % (r['trades'], r['net'], r['pf'], time.time() - t0), flush=True)
        else:
            print('SEM RELATORIO', flush=True)
        for d in agent_dirs(): shutil.copytree(d, os.path.join(OUT, 'telemetry'), dirs_exist_ok=True)
        for q in (ip, rep):
            if os.path.exists(q): os.remove(q)
    finally:
        print('reabrindo terminal Clear', flush=True); reopen()
    print('SAIDA', OUT, flush=True)
