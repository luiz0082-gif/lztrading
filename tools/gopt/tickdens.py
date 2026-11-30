"""Mede a densidade de ticks por minuto no tester da Clear (EA LZDiag/TickDensity, nao opera)."""
import os, subprocess, sys
import gopt as G
for sym in sys.argv[2:]:
    ini = os.path.expandvars(r'%TEMP%\td.ini')
    f = os.path.join(G.COMMON, 'TICKDENS.txt')
    if os.path.exists(f): os.remove(f)
    open(ini, 'w', encoding='utf-16').write('[Tester]\nExpert=LZDiag\\TickDensity.ex5\nSymbol=' + sym + '\nPeriod=M1\nModel=4\nExecutionMode=10\nOptimization=0\n'
        'FromDate=' + sys.argv[1] + '\nToDate=2026.11.20\nDeposit=100000\nCurrency=BRL\nLeverage=100\nVisual=0\nShutdownTerminal=1\n')
    subprocess.Popen([G.TERM['clear'][1] + r'\terminal64.exe', '/config:' + ini]).wait(300)
    print(sym, open(f).read() if os.path.exists(f) else 'SEM RESULTADO')
