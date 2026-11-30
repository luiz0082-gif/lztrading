A, B = '2026.06.01', '2026.07.31'
V = [('base', {})]
for k, vs in [('InpTakeProfitPoints', [400, 550, 1000, 1500]), ('InpTimeExitSeconds', [10, 60, 120]), ('InpTimeExitMinPoints', [12, 30, 50]),
  ('InpTrailArmPoints', [80, 200]), ('InpTrailDistancePoints', [20, 50]), ('InpMinFastMovePoints', [45, 90, 120]),
  ('InpMinSignalScore', [45, 55]), ('InpMaxSpreadPoints', [15, 40]), ('InpFastWindowMs', [500, 1500]),
  ('InpDailyLossLimitMoney', [10, 20]), ('InpOppositeExitScore', [90])]:
    for v in vs: V.append(('%s=%s' % (k, v), {k: v}))
V.append(('trailOFF', {'InpUseTrailing': 'false'})); V.append(('timeOFF', {'InpUseTimeExit': 'false'})); V.append(('oppOFF', {'InpUseOppositeSignalExit': 'false'}))
for pts in (250, 400, 600): V.append(('stop%d' % pts, {'InpStopType': 1, 'InpStopPoints': pts}))
for k in ('InpDailyLossLimitMoney=10', 'InpDailyLossLimitMoney=20'):
    n, v = k.split('='); V.append(('dl' + v, {'InpUseDailyLossLimit': 'true', n: v}))
V = [x for x in V if not x[0].startswith('InpDailyLossLimitMoney')]
QUEUE = [(t, A, B, o) for t, o in V]
