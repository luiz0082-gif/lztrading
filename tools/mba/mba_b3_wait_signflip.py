#!/usr/bin/env python3
"""MBA_B3 - placebo "flip de sinais" do estudo de espera (WIN$N).

  python tools/mba/mba_b3_wait_signflip.py <cache>

Embaralha o SINAL de cada retorno de 1 minuto (martingala com a mesma volatilidade e os mesmos pavios) e roda o mesmo estudo de espera de alvo sem stop.
Resultado esperado: liquido NEGATIVO nos dois lados (custo + sobreposicao do alvo). O resultado REAL so tem valor comparado a este placebo.
"""
import os, sys
import numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from mba_b3_wait import windows

sys.stdout.reconfigure(encoding="utf-8")
cache = sys.argv[1]
z = np.load(os.path.join(cache, "mat_WINSN.npz"))
O, H, L, C = z["O"], z["H"], z["L"], z["C"]
ok, roll, last, first = z["ok"], z["roll"], z["last"], z["first"]
nd, nc = O.shape
rets = np.full((nd, nc), np.nan)
prevc = np.nan
for i in range(nd):
    if not ok[i] or last[i] < 0:
        continue
    row = C[i]
    for j in range(first[i], last[i] + 1):
        if j == first[i]:
            g = 0.0 if (roll[i] or not np.isfinite(prevc)) else (O[i, first[i]] - prevc)
            rets[i, j] = g + (row[j] - O[i, first[i]])
        else:
            rets[i, j] = row[j] - row[j - 1]
    prevc = row[last[i]]
wu = np.maximum(O, C) - H
wl = np.minimum(O, C) - L
rng = np.random.default_rng(5)
res_all = {}
for mode in ("real", "signflip"):
    accum = {}
    for it in range(1 if mode == "real" else 6):
        if mode == "real":
            O2, H2, L2, C2, ok2, last2 = O, H, L, C, ok, last
            roll2, nob, gp = roll, z["nobars"], z["gapday"]
        else:
            r = np.where(np.isfinite(rets), rets * rng.choice([-1, 1], size=rets.shape), np.nan)
            Cn = np.full_like(C, np.nan); On = np.full_like(C, np.nan)
            price = 150000.0
            for i in range(nd):
                if not ok[i] or last[i] < 0:
                    continue
                for j in range(first[i], last[i] + 1):
                    prev = price; price = prev + r[i, j]
                    On[i, j] = prev; Cn[i, j] = price
            Hn = np.maximum(On, Cn) - wu; Ln = np.minimum(On, Cn) - wl
            O2, H2, L2, C2 = On, Hn, Ln, Cn
            ok2 = ok & (last >= 0); last2 = last; roll2 = np.zeros(nd, bool); nob = ~ok2; gp = np.zeros(nd, bool)
        recs = windows(O2, H2, L2, C2, ok2, roll2, gp, nob, last2, [200, 500], 10, [1, 5], list(range(0, 511, 60)))
        for (D, s, side, k), v in recs.items():
            accum.setdefault((D, side, k), []).extend([x[4] for x in v])
    res_all[mode] = {key: np.mean(val) for key, val in accum.items()}
for key in sorted(res_all["real"]):
    D, side, k = key
    print(f"espera {D}d {'COMPRA' if side == 0 else 'VENDA '} alvo {k}: real {res_all['real'][key]:8.1f} | flip de sinais (media de 6) {res_all['signflip'][key]:8.1f}")
