import json,sys
print(f"{'teste':16}{'net':>8}{'ops':>5}{'PF':>6}{'acerto':>7}{'ganhoM':>7}{'perdaM':>8}{'pior':>7}{'EODn':>5}{'EOD$':>8}{'dneg':>5}{'h1':>8}{'h2':>8}")
for l in open(sys.argv[1],encoding='utf-8'):
    r=json.loads(l)
    if 'erro' in r: print(r['name'],r); continue
    print(f"{r['name']:16}{r['net']:8.0f}{r['trades']:5}{(r['pf'] or 0):6.2f}{r['hit']:7.1f}{r['avgw']:7.1f}{r['avgl']:8.1f}{r['worst']:7.0f}{r['eod_n']:5}{r['eod_sum']:8.0f}{r['days_neg']:5}{r['h1']:8.0f}{r['h2']:8.0f}")
