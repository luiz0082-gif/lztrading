import re
from ic import read16
def num(s): return float(s.replace(' ','').replace('\xa0','')) if s not in ('','-') else 0.0
def parse(path):
    t = read16(path)
    rows = re.findall(r'<tr[^>]*>(.*?)</tr>', t, flags=re.S)
    deals = []
    for r in rows:
        c = [re.sub(r'<[^>]+>', '', x).strip() for x in re.findall(r'<t[dh][^>]*>(.*?)</t[dh]>', r, flags=re.S)]
        if len(c) >= 12 and re.match(r'\d{4}\.', c[0]) and c[3] != 'balance': deals.append(c)
    # P/L liquido por trade (entrada+saida): comissao da entrada vai junto da saida seguinte
    trades = []; pend = 0.0
    for c in deals:
        net = num(c[8]) + num(c[9]) + num(c[10])
        if c[4] == 'in': pend += net
        else: trades.append((c[0], net + pend)); pend = 0.0
    x = re.sub(r'<[^>]+>', ' ', t); x = re.sub(r'\s+', ' ', x)
    g = lambda pat: (re.search(pat, x).group(1) if re.search(pat, x) else None)
    p = [v for _, v in trades]; w = [v for v in p if v > 0]; l = [v for v in p if v < 0]
    months = {}
    for d, v in trades: months[d[:7]] = months.get(d[:7], 0) + v
    days = {}
    for d, v in trades: days[d[:10]] = days.get(d[:10], 0) + v
    eqdd = g(r'Rebaixamento M.ximo do Capital L.quido: ([0-9 .]+)')
    return dict(n=len(p), net=sum(p), pf=(sum(w) / -sum(l)) if l else 99, win=100 * len(w) / max(1, len(p)),
                worst=min(p) if p else 0, avgw=sum(w) / max(1, len(w)), avgl=sum(l) / max(1, len(l)),
                eqdd=num(eqdd) if eqdd else None, maxhold=g(r'Tempo m.ximo de dura.{1,3}o da posi.{1,3}o: ([0-9:]+)'),
                months=months, posdays=sum(1 for v in days.values() if v > 0), ndays=len(days), worstday=min(days.values()) if days else 0)
def fmt(r):
    if not r: return 'SEM RELATORIO'
    return 'n %5d net %8.1f PF %.2f acerto %.0f%% medG %.2f medP %.2f pior %.1f DDeq %s maxhold %s dias+ %d/%d piorDia %.1f' % (
        r['n'], r['net'], r['pf'], r['win'], r['avgw'], r['avgl'], r['worst'], r['eqdd'], r['maxhold'], r['posdays'], r['ndays'], r['worstday'])
