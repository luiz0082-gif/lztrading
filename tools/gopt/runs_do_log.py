"""Resume os testes do log do tester (EA, simbolo, periodo, nº de negocios, resultado aproximado pelos precos dos negocios)."""
import re, sys
runs = []; cur = None
for l in open(sys.argv[1], encoding='utf-8', errors='ignore'):
    m = re.search(r'(\S+),M\d+: testing of (\S+) from (\S+ \S+) to (\S+ \S+)', l)
    if m:
        cur = dict(sym=m.group(1), ea=re.split(r'[\\/]', m.group(2))[-1], frm=m.group(3), to=m.group(4), deals=[], last=''); runs.append(cur); continue
    m = re.search(r'(\d{4}\.\d\d\.\d\d \d\d:\d\d:\d\d)\s+deal performed \[#\d+ (buy|sell) ([\d.]+) \S+ at ([\d.]+)\]', l)
    if m and cur: cur['deals'].append((m.group(2), float(m.group(3)), float(m.group(4)))); cur['last'] = m.group(1)
    if 'final balance' in l and cur: cur['fb'] = l.strip().split('final balance')[-1]
for r in runs:
    pos = 0.0; avg = 0.0; pnl = 0.0; n = 0
    for side, v, p in r['deals']:
        s = 1 if side == 'buy' else -1
        if pos == 0 or (pos > 0) == (s > 0):
            avg = (avg * abs(pos) + p * v) / (abs(pos) + v); pos += s * v
        else:
            q = min(v, abs(pos)); pnl += (p - avg) * q * (1 if pos > 0 else -1); pos += s * v; n += 1
            if pos == 0: avg = 0
    print(f"{r['sym']:9s} {r['ea']:28s} {r['frm'][:10]}->{r['to'][:10]} negocios {len(r['deals']):5d} ate {r['last']} | aprox R$ {pnl * 0.2:+9.0f} | aberto {pos:g} {r.get('fb', '')}")
