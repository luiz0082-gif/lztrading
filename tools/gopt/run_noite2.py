"""Depois da fila principal: PH BOT refeito so com stop > 0 (o EA nao fecha no fim do dia; sem stop fica exposto a noite)."""
import lab, os, shutil
if os.path.isdir('phb/single'): shutil.move('phb/single', 'phb/single_semstop_artefato')
lab.pipe('phb', 'phb_s1sl.txt', 'phb/s1sl_0.csv')
print('PHB2 FIM', flush=True)
