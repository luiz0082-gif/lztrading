#!/usr/bin/env python3
"""MBA_B3 - checagem do candidato "a direcao dos primeiros N minutos segue ate a saida" (WIN$N e WDO$N).

  python tools/mba/mba_b3_opening_check.py <cache>

Regra: sinal = sinal do retorno de 09:00 ate 09:N; entra na abertura do minuto N; sai a mercado em 17:55 / 15:00 / 14:00; custo base; sem stop.
Mostra, por N e saida: n, liquido medio, t (todos os dias), % favoravel, por ano, sem 1%+1% extremos, e por regime de horario de verao dos EUA.
"""
import os, sys
import numpy as np, pandas as pd
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from mba_b3_struct import Day, EXIT
from mba_b3_slots import CFG
from scipy import stats
import warnings
warnings.filterwarnings("ignore")
sys.stdout.reconfigure(encoding="utf-8")
cache = sys.argv[1]


def us_dst(d):
    y = d.year
    mar = pd.Timestamp(y, 3, 1); start = mar + pd.Timedelta(days=(6 - mar.dayofweek) % 7 + 7)
    nov = pd.Timestamp(y, 11, 1); end = nov + pd.Timedelta(days=(6 - nov.dayofweek) % 7)
    return start <= d < end


for sym in ("WINSN", "WDOSN"):
    D = Day(cache, sym); cost = CFG[sym]["costs"][1]
    print("=====", sym, "custo", cost)
    dts = pd.to_datetime(D.days.astype(str), format="%Y%m%d")
    year = dts.year.to_numpy()
    for N in (5, 15, 30, 60):
        ret = D.C[:, N - 1] - D.o0
        sg = np.where(np.isfinite(ret), np.sign(ret), 0)
        ent = D.O[:, N]
        for exit_col, lab in ((EXIT, "17:55"), (359, "15:00"), (299, "14:00")):
            out = sg * (D.C[:, exit_col] - ent)
            net = out - cost
            m = D.ok & (sg != 0) & np.isfinite(net)
            t_all = stats.ttest_1samp(net[m], 0).statistic
            row = f"N={N:2d} saida {lab}: n={m.sum()} liq medio {net[m].mean():9.2f} t={t_all:5.2f} %fav={100*(out[m]>0).mean():4.1f}"
            ys = []
            for y in (2024, 2025, 2026):
                mm = m & (year == y)
                ys.append(f"{y}:{net[mm].mean():8.1f}(n={mm.sum()},t={stats.ttest_1samp(net[mm],0).statistic:4.1f})")
            lo, hi = np.percentile(net[m], [1, 99])
            mm = m & (net > lo) & (net < hi)
            print(row + " | " + " ".join(ys) + f" | sem 1%+1% extremos: {net[mm].mean():8.1f}")
    dst = np.array([us_dst(d) for d in dts])
    N = 15
    ret = D.C[:, N - 1] - D.o0; sg = np.where(np.isfinite(ret), np.sign(ret), 0); ent = D.O[:, N]
    net = sg * (D.C[:, EXIT] - ent) - cost
    for lab, mk in (("EUA em horario de verao", dst), ("EUA fora do horario de verao", ~dst)):
        m = D.ok & (sg != 0) & np.isfinite(net) & mk
        print(f"  N=15 saida 17:55 {lab}: n={m.sum()} liq {net[m].mean():.2f} t={stats.ttest_1samp(net[m],0).statistic:.2f}")

# ---- risco da regra OR15 (WIN$N): distribuicao, MAE e IC por bootstrap em blocos semanais
D = Day(cache, "WINSN"); cost = 10; N = 15
ret = D.C[:, N - 1] - D.o0; sg = np.where(np.isfinite(ret), np.sign(ret), 0); ent = D.O[:, N]
net = sg * (D.C[:, EXIT] - ent) - cost
m = D.ok & (sg != 0) & np.isfinite(net)
x = net[m]; days = pd.to_datetime(D.days.astype(str), format="%Y%m%d")[m]
mae = []
for i in np.nonzero(m)[0]:
    hi = np.nanmax(D.H[i, N:EXIT + 1]); lo = np.nanmin(D.L[i, N:EXIT + 1])
    mae.append((ent[i] - lo) if sg[i] > 0 else (hi - ent[i]))
mae = np.array(mae)
wk = days.to_period("W").astype(str)
rng = np.random.default_rng(1)
u = np.unique(wk); groups = [x[wk == k] for k in u]
bs = [np.concatenate([groups[j] for j in rng.integers(len(groups), size=len(groups))]).mean() for _ in range(4000)]
print(f"\nRISCO da regra OR15 SEGUIR, saida 17:55, custo {cost} pts, WIN$N: n={len(x)} dias")
print(f"  media {x.mean():.1f} pts = R$ {x.mean()*0.2:.2f}/contrato/dia | IC95% bootstrap por semana [{np.percentile(bs,2.5):.1f}, {np.percentile(bs,97.5):.1f}] pts")
print(f"  percentis 1/5/25/50/75/95/99 do resultado liquido (pts): {np.round(np.percentile(x,[1,5,25,50,75,95,99]),0).tolist()}")
print(f"  pior dia {x.min():.0f} pts = R$ {x.min()*0.2:.0f}; melhor {x.max():.0f}")
print(f"  excursao contra a posicao ate 17:55 (MAE): mediana {np.median(mae):.0f}, p90 {np.percentile(mae,90):.0f}, p99 {np.percentile(mae,99):.0f}, max {mae.max():.0f} pts (R$ {mae.max()*0.2:.0f}/contrato)")
print(f"  desvio-padrao diario {x.std():.0f} pts; razao media/desvio {x.mean()/x.std():.3f}; com custo 20 pts: media {x.mean()-10:.1f}")
