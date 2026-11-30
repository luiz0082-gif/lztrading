"""Gera o preset de estudo da OOSA038 (VantagePulse v1.09) e o job de verificacao que roda o PROPRIO arquivo .set."""
import json, os
from vp_common import write16, base_inputs, STUDY_FIXED, PROJ

over = json.load(open('jobs_OOSA.json'))[38]['over']
inp = base_inputs(); inp.update(STUDY_FIXED); inp.update({k: str(v) for k, v in over.items()})
name = 'VantagePulse_B3_v109_ESTUDO_OOSA038_DEMO.set'
dst = os.path.join(PROJ, 'MQL5', 'Experts', 'VantagePulse_B3', 'presets', name)
hdr = ['; VantagePulse B3 v1.09 - PRESET DE ESTUDO (OOSA038) - SOMENTE DEMO',
       '; Origem: otimizacao genetica VPO1_IS (WINZ26_R, ticks reais, treino 13/10-05/11/2026), candidata 38 das 40 melhores.',
       '; Treino: +R$6.572 / 818 ops / PF 3,05.  Fora da amostra 05-11/11: +R$555 / 187 ops / PF 1,50 (150 ms: +R$562).',
       '; FRAGIL: das 19 variacoes de 1 parametro que mudam o resultado, 10 positivas e 9 negativas. 1 positiva em 40 candidatas.',
       '; Stop loss DESLIGADO (InpStopType=0). Posicoes chegaram a 7-8 h abertas ate o fechamento 17:30. Sem edge comprovado.',
       '; Valores EXATOS dos testes: lote 1, sem escada, SL/TP virtuais, fecha 17:30, limite diario OFF, custo 0, painel/CSV OFF.',
       '; Para operar em demo ligue InpShowPanel/InpEnableCSV e InpUseDailyLossLimit (nao alteram a logica de entrada).']
write16(dst, '\r\n'.join(hdr) + '\r\n' + ''.join('%s=%s\r\n' % kv for kv in inp.items()))
print(dst)
json.dump([dict(tag='V38_oos', a='2026.11.05', b='2026.11.12', over={}, setfile=dst),
           dict(tag='V38_is', a='2026.10.13', b='2026.11.05', over={}, setfile=dst)], open('jobs_V38.json', 'w'))
