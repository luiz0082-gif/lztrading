"""Carrega candles M1 do coletor MBA_B3 (WIN$N, WDO$N) e grava cache npz para o simulador."""
import sys, os, numpy as np, pandas as pd
sys.path.insert(0, os.path.join(os.path.dirname(__file__), "..", "..", "mba"))
from mba_b3_load import load_symbol
ROOT = r"C:\Users\luiz_\AppData\Roaming\MetaQuotes\Terminal\Common\Files\MarketBehaviorAnalyzer_B3\Clear__XP_Investimentos_CCTV"
OUT = sys.argv[1]
os.makedirs(OUT, exist_ok=True)
for s in ["WIN$N", "WDO$N"]:
    d, dup, foreign = load_symbol(os.path.join(ROOT, s, "LIVE"))
    d = d[(d["mod"] >= 540) & (d["mod"] <= 1105) & (d["dow"] < 5)].copy()
    print(s, len(d), d.ts.min(), d.ts.max(), "dias", d.day.nunique(), "dup", dup, "foreign", foreign)
    g = d.groupby("day").size()
    print(" barras/dia mediana", g.median(), "min", g.min(), "max", g.max())
    print(" spread medio pts", d.bar_spread_points.describe().round(2).to_dict())
    print(" gaps", d.gap_bars.describe().round(2).to_dict() if "gap_bars" in d else "")
    name = s.replace("$", "S")
    d[["ts","day","mod","open","high","low","close","tick_volume","real_volume","bar_spread_points","spread_avg_points","days_to_expiry"]].to_pickle(os.path.join(OUT, name + ".pkl"))
