"""Robustez da OOSA038: atraso 150 ms, treino (IS), e vizinhos (+/- 1 passo de cada parametro) fora da amostra."""
import json
J = json.load(open('jobs_OOSA.json'))
base = J[38]['over']
print(json.dumps(base))
OOS = ('2026.11.05', '2026.11.12'); IS = ('2026.10.13', '2026.11.05')
jobs = [dict(tag='R38_oos_base', a=OOS[0], b=OOS[1], over=base),
        dict(tag='R38_oos_lat150', a=OOS[0], b=OOS[1], over=base, delay=150),
        dict(tag='R38_is_base', a=IS[0], b=IS[1], over=base)]
STEP = {'InpFastWindowMs': 250, 'InpMidWindowMs': 1500, 'InpSlowWindowMs': 3000, 'InpMinFastTicks': 2, 'InpMinMidTicks': 4,
        'InpMinFastMovePoints': 10, 'InpMinMidMovePoints': 20, 'InpMinFastEfficiency': 0.1, 'InpMinDirectionalConsistency': 0.05,
        'InpMinSignalScore': 5, 'InpMaxMidCounterMovePts': 5, 'InpMaxSlowCounterMovePts': 15, 'InpMinMidRegimeEfficiency': 0.05,
        'InpMinSlowRegimeEfficiency': 0.05, 'InpCooldownMs': 600, 'InpMaxSpreadPoints': 5, 'InpTakeProfitPoints': 60,
        'InpTrailArmPoints': 15, 'InpTrailDistancePoints': 5, 'InpTrailPeakPercent': 20, 'InpStopPoints': 50, 'InpTimeExitSeconds': 30}
n = 0
for k, st in STEP.items():
    for sgn, nm in ((-1, 'm'), (1, 'p')):
        v = base[k] + sgn * st
        if v <= 0 and k not in ('InpMinMidRegimeEfficiency', 'InpMinSlowRegimeEfficiency'): continue
        if v < 0: continue
        o = dict(base); o[k] = type(base[k])(round(v, 4)) if isinstance(base[k], int) else round(v, 4)
        jobs.append(dict(tag='R38n%02d%s' % (n, nm), a=OOS[0], b=OOS[1], over=o, note=k)); n += 1
json.dump(jobs, open('jobs_R38.json', 'w'))
print(len(jobs))
