#!/usr/bin/env python3
"""Resume o resultado de mba_b3_calib.py: por configuracao, descoberta (dias <= 2026-10-20) x validacao (>= 2026-10-21).  python mba_b3_calib_report.py <res.pkl> [--top 25] [--sort total_desc]"""
import sys, json, pandas as pd, numpy as np
sys.stdout.reconfigure(encoding="utf-8")
p = sys.argv[1]; top = int(sys.argv[sys.argv.index("--top") + 1]) if "--top" in sys.argv else 25
R = pd.read_pickle(p); cfg = json.load(open(p + ".cfg.json"))
R["fase"] = np.where(R.dia <= "2026-10-20", "desc", "valid")
rows = []
for cid, g in R.groupby("cid"):
    r = dict(cid=cid)
    for f in ("desc", "valid", "tudo"):
        x = g if f == "tudo" else g[g.fase == f]
        dd = x.groupby("dia").brl.sum()
        r.update({f"{f}_n": len(x), f"{f}_medio": x.brl.mean() if len(x) else np.nan, f"{f}_total": x.brl.sum(), f"{f}_dias_pos": f"{int((dd > 0).sum())}/{len(dd)}"})
    x = g
    r.update(pct_tp=100 * (x.saida == "TP").mean(), pct_recoil=100 * (x.saida == "RECOIL").mean(), pct_escape=100 * (x.saida == "ESCAPE").mean(), pct_fim=100 * (x.saida == "FIM_DIA").mean(),
             pior_trade=x.brl.min(), mae_max=x.mae_brl.max(), dur_med=x.dur.median(), pior_dia=x.groupby("dia").brl.sum().min())
    r["cfg"] = {k: v for k, v in cfg[cid].items() if cfg[cid][k] != json.load(open(p + ".cfg.json"))[0].get("__x", None)}
    rows.append(r)
S = pd.DataFrame(rows)
keys = [k for k in cfg[0] if len({json.dumps(c[k]) for c in cfg}) > 1]
for k in keys: S[k] = [cfg[c][k] for c in S.cid]
sortk = sys.argv[sys.argv.index("--sort") + 1] if "--sort" in sys.argv else "desc_total"
S = S.sort_values(sortk, ascending=False)
pd.set_option("display.width", 320); pd.set_option("display.max_columns", 60)
cols = keys + ["desc_n", "desc_medio", "desc_total", "desc_dias_pos", "valid_n", "valid_medio", "valid_total", "valid_dias_pos", "pct_tp", "pct_recoil", "pct_escape", "pct_fim", "pior_trade", "mae_max", "dur_med"]
print(S[cols].head(top).round(2).to_string(index=False))
S.to_csv(p.replace(".pkl", "_resumo.csv"), index=False, float_format="%.3f")
