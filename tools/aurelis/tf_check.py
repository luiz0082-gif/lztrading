import csv, collections, os
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'out')
for tag in ['B_M1_1c', 'B_M5_3c', 'B_M5_5c', 'B_M15_3c']:
    f = os.path.join(OUT, tag + '_events.csv')
    if not os.path.exists(f): print(tag, 'sem csv'); continue
    rows = list(csv.reader(open(f, encoding='utf-8-sig', errors='replace'), delimiter=';'))
    h = rows[0]; R = [dict(zip(h, r)) for r in rows[1:]]
    print(tag, 'linhas', len(R), 'timeframe(col)', dict(collections.Counter(r['timeframe'] for r in R)))
    sent = [r for r in R if r['reason_code'] == 'ORDER_SENT' or r['decision'] in ('TRADE', 'ENTER', 'ORDER_SENT')]
    print('  ORDER_SENT por timeframe', dict(collections.Counter(r['timeframe'] for r in R if r['reason_code'] == 'ORDER_SENT')))
    print('  setup_type nas entradas', dict(collections.Counter(r['setup_type'] for r in R if r['reason_code'] == 'ORDER_SENT').most_common(6)))
    print('  decisoes', dict(collections.Counter(r['decision'] for r in R).most_common(5)))
