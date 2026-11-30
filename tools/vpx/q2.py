C = [('base', {}), ('tp550', {'InpTakeProfitPoints': 550}), ('tp550_t60', {'InpTakeProfitPoints': 550, 'InpTimeExitSeconds': 60})]
P = [('2026.04.01', '2026.05.31'), ('2026.08.01', '2026.11.12')]
QUEUE = [('%s|%s' % (t, a), a, b, o) for (a, b) in P for t, o in C]
