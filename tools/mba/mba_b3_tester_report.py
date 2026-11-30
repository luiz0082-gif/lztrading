#!/usr/bin/env python3
"""Resume o relatorio HTML do Strategy Tester (MT5): pareia deals in/out, lucro liquido por trade, por dia, por motivo de saida.
  python tools/mba/mba_b3_tester_report.py <report.htm> [--brl-per-pt 0.2]"""
import re, sys, collections
import pandas as pd
p = sys.argv[1]; brl = float(sys.argv[sys.argv.index("--brl-per-pt") + 1]) if "--brl-per-pt" in sys.argv else 0.2
b = open(p, "rb").read()
s = b.decode("utf-16") if b[:2] in (b"\xff\xfe", b"\xfe\xff") else b.decode("utf-8", errors="ignore")
rows = re.findall(r"<tr[^>]*>(.*?)</tr>", s, flags=re.S)
tab = [[re.sub(r"<[^>]+>", "", c).strip() for c in re.findall(r"<t[dh][^>]*>(.*?)</t[dh]>", r, flags=re.S)] for r in rows]
num = lambda x: float(x.replace(" ", "").replace("\xa0", "")) if x.strip() not in ("", "-") else 0.0
D = [r for r in tab if len(r) >= 13 and re.match(r"\d{4}\.\d\d\.\d\d \d\d:\d\d:\d\d", r[0]) and r[4] in ("in", "out")]
T = []; cur = None
for r in D:
    if r[4] == "in": cur = r
    elif cur is not None:
        e, x = cur, r
        side = 1 if e[3] == "buy" else -1
        pts = (num(x[6]) - num(e[6])) * side
        com = num(e[8]) + num(x[8]); prof = num(x[10]) + num(e[10]); net = prof + com  # comissao e swap por deal
        t0 = pd.Timestamp(e[0].replace(".", "-")); t1 = pd.Timestamp(x[0].replace(".", "-"))
        T.append(dict(dia=t0.date(), t0=t0, dur=(t1 - t0).total_seconds(), lado=side, pts=pts, comissao=com, lucro=prof, liquido=net, saida=("TP_servidor" if x[12].startswith("tp ") else ("SL_servidor" if x[12].startswith("sl ") else "EA_fecha(recoil/escape/FIM_DIA)"))))
        cur = None
T = pd.DataFrame(T)
print("trades:", len(T), "| comissao media/trade R$", round(T.comissao.mean(), 2), "| pts medio", round(T.pts.mean(), 1))
print("liquido total R$", round(T.liquido.sum(), 2), "| medio R$", round(T.liquido.mean(), 2), "| bruto (sem comissao) medio R$", round(T.lucro.mean(), 2))
print("acerto (liquido>0): %.1f%%" % (100 * (T.liquido > 0).mean()), "| pior trade R$", T.liquido.min(), "| pior trade pts", T.pts.min(), "| dur mediana s", T.dur.median(), "| dur max s", T.dur.max())
dd = T.groupby("dia").agg(trades=("liquido", "size"), liquido=("liquido", "sum"), pior=("liquido", "min"))
print(dd.round(2).to_string())
print(T.groupby("saida").agg(n=("liquido", "size"), liq_medio=("liquido", "mean")).round(2).to_string())
T.to_csv(p.replace(".htm", "_trades.csv"), index=False)
