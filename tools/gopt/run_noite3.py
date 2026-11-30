"""Fila 3 (27/11 ~04:40): PriceAction M1 e M5, PH BOT so com stop, e por ultimo os individuais das 4 melhores do QuantumFlux.
Etapas encurtadas para caber ate 08:30."""
import lab, os, shutil, time
def T(): return time.strftime('%H:%M')
for tag, seed in (('pam1', 24), ('pam5', 25)):
    print('=====', tag, T(), flush=True)
    try: lab.full(tag, 2000, seed, 30, tmo2=12, tmo4=30, nb=24, nfin=6)
    except Exception as e: print('ERRO', tag, repr(e), flush=True)
    print('=====', tag, 'fim', T(), flush=True)
print('===== phb2', T(), flush=True)
try:
    if os.path.isdir('phb/single'): shutil.move('phb/single', 'phb/single_semstop_artefato')
    lab.pipe('phb', 'phb_s1sl.txt', 'phb/s1sl_0.csv', tmo2=12, tmo4=25, nfin=6)
except Exception as e: print('ERRO phb2', repr(e), flush=True)
print('===== phb2 fim', T(), flush=True)
print('===== qfx singles', T(), flush=True)
try:
    L = lab.lines('qfx_fin.txt'); N = open('qfx_fin.txt.names').read().split('\n')
    open('qfx_fin4.txt', 'w').write('\n'.join(L[:4] + [L[-1]]) + '\n'); open('qfx_fin4.txt.names', 'w').write('\n'.join(N[:4] + [N[-1]]))
    lab.single('qfx', 'qfx_fin4.txt', 'qfx_fin4.txt.names', 3, '2026.10.26', '2026.11.26', 'S30')
    lab.single('qfx', 'qfx_fin4.txt', 'qfx_fin4.txt.names', 4, '2026.10.06', '2026.10.17', 'SOUT')
except Exception as e: print('ERRO qfx', repr(e), flush=True)
print('===== FIM', T(), flush=True)
