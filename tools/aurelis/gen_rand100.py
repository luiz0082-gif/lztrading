"""Gera 100 combinacoes aleatorias (seed fixa) de parametros gerais da AURELIS_B3 para M5 com 3 contratos.
Janela de busca: 2026.10.26 - 2026.11.14 (14 pregoes). Os limites em R$ valem para 3 contratos (R$0,60 por ponto)."""
import json, random
random.seed(20261117)
SPACE = {
    'InpMinSetupScore': ['55.0', '62.0', '70.0'],
    'InpMinTargetATR': ['0.6', '0.8', '1.2'],
    'InpMinSpaceATR': ['0.6', '0.8', '1.2'],
    'InpMinEfficiency': ['0.35', '0.45', '0.55'],
    'InpMinImpulseATR': ['0.6', '0.8', '1.0'],
    'InpMaxPullback': ['0.7', '0.78', '0.85'],
    'InpMaxLossMoney': ['60.0', '100.0', '150.0', '200.0'],
    'InpBreakEvenStartMoney': ['8.0', '16.0', '24.0', '40.0'],
    'InpTrailStartMoney': ['16.0', '24.0', '40.0', '60.0'],
    'InpTrailTiers': ['16:60;32:60;64:50;160:40;320:35;640:30', '24:60;48:60;96:50;240:40;480:35;960:30', '40:55;80:50;160:45;400:40;800:35;1600:30'],
    'InpMaxHoldMinutesM5': ['60', '120', '180'],
    'InpTrailingOverrideTP': ['true', 'false'],
    'InpRRMultiple': ['1.5', '2.0', '3.0'],
    'InpCooldownM5Minutes': ['0', '5', '10', '15'],
    'InpMaxSpreadPointsM5': ['10', '20', '30'],
    'InpDailyTargetMoney': ['150.0', '300.0', '600.0', 'OFF'],
    'InpTradeEndHour': ['15', '16', '17'],
    'InpTradeStartHour': ['9', '10'],
}
seen = set(); jobs = []
while len(jobs) < 100:
    o = {k: random.choice(v) for k, v in SPACE.items()}
    if o['InpDailyTargetMoney'] == 'OFF':
        o['InpDailyTargetMoneyEnabled'] = 'false'; o['InpDailyTargetMoney'] = '150.0'
    else:
        o['InpDailyTargetMoneyEnabled'] = 'true'
    if o['InpTradeStartHour'] == '9': o['InpTradeStartMinute'] = '15'
    else: o['InpTradeStartMinute'] = '0'
    o['InpTradeEndMinute'] = '15' if o['InpTradeEndHour'] == '17' else '0'
    o['InpContracts'] = '3'
    key = json.dumps(o, sort_keys=True)
    if key in seen: continue
    seen.add(key)
    jobs.append(dict(tag='R%03d' % len(jobs), a='2026.10.26', b='2026.11.14', period='M5', dep=5000, over=o, keep=False))
json.dump(jobs, open('jobs_rand100.json', 'w'))
print(len(jobs))
