#!/usr/bin/env python3
"""MBA_B3 - sequencias M5 (REVERTER): TODOS os sinais x so o 1o sinal do dia, estatistica por EVENTO com erro-padrao agrupado por dia.

  python tools/mba/mba_b3_streak_first.py <cache>

Esta e a versao que desmontou o falso positivo da "media das medias por dia" (que dava o mesmo peso a dias com 1 evento e a dias de tendencia com dezenas).
"""
import os, sys
import numpy as np, pandas as pd
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from mba_b3_struct import Day
from mba_b3_streak_deepdive import events
from mba_b3_slots import CFG
import warnings
warnings.filterwarnings("ignore")
sys.stdout.reconfigure(encoding="utf-8")
cache = sys.argv[1]
for sym in ("WINSN", "WDOSN"):
    D = Day(cache, sym); cost = CFG[sym]["costs"][1]
    print("=====", sym, "custo", cost)
    rows = []
    for n in (4, 5, 6, 7):
        for h in (5, 15, 30):
            E = events(D, n, h)
            E["liq"] = E.bruto - cost
            first = E.sort_values(["dia", "barra"]).groupby("dia").head(1)
            for lab, X in (("TODOS os sinais", E), ("so o 1o sinal do dia", first)):
                r = dict(n_barras=n, h=h, regra=lab, eventos=len(X))
                for nm, k in (("desc", 0), ("val", 1)):
                    x = X[D.split[X.dia] == k]
                    m = x["liq"].mean(); e = x["liq"] - m
                    se = np.sqrt((e.groupby(x["dia"]).sum() ** 2).sum()) / len(x)
                    r[f"liq_{nm}"] = round(m, 1); r[f"t_{nm}"] = round(m / se, 2); r[f"n_{nm}"] = len(x)
                rows.append(r)
    pd.set_option("display.width", 220)
    print(pd.DataFrame(rows).to_string(index=False))
