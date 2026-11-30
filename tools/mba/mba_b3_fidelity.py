#!/usr/bin/env python3
"""Fidelidade do replay: para cada trade REAL da demo, simula a saida do replay a partir da MESMA entrada (hora e preco reais) com os parametros da sessao (params.csv) e compara com a saida real.
  python tools/mba/mba_b3_fidelity.py --cache <pasta today> --day 20261023"""
import argparse, glob, io, os, re, sys, numpy as np, pandas as pd
sys.path.insert(0, "tools/mba"); import mba_b3_calib as c
ap = argparse.ArgumentParser(); ap.add_argument("--cache"); ap.add_argument("--day"); ap.add_argument("--fees", type=float, default=0.0); a = ap.parse_args()
root = rf"C:\Users\luiz_\AppData\Roaming\MetaQuotes\Terminal\698B86206820B42976F30D28CAC50412\MQL5\Files\MicroMomentum_B3\WINZ26_3001\{a.day}"
d8 = f"{a.day[:4]}-{a.day[4:6]}-{a.day[6:]}"; D = c.Day(os.path.join(a.cache, f"WINZ26_{d8}.npz")); t, bid, ask, n = D.t, D.bid, D.ask, D.n
def prm(p):
    d = {}
    for ln in io.open(p, encoding="utf-8", errors="ignore").read().splitlines():
        m = re.findall(r'"([^"]*)"', ln)
        if len(m) >= 2 and m[0].startswith("Inp"): d[m[0]] = m[1]
    return d
def fl(P, k, dflt=0.0):
    try: return float(P.get(k, dflt))
    except Exception: return dflt
def wall(s): return int((pd.Timestamp(s.replace(".", "-", 2)) - pd.Timestamp("1970-01-01")).total_seconds() * 1000)
rows = []
for sd in sorted(glob.glob(root + r"\S*")):
    tf = sd + r"\trades.csv"
    if not os.path.exists(tf) or os.path.getsize(tf) < 100: continue
    P = prm(sd + r"\params.csv"); T = pd.read_csv(tf)
    tpm = P.get("InpTPMode", ""); tp = fl(P, "InpTPPoints", 80) if tpm == "EXIT_POINTS" else fl(P, "InpTPMoney", 15) / 0.2
    trail = P.get("InpTrailEnable", "false") == "true"; rec = P.get("InpRecoilEnable", "false") == "true"
    for _, r in T.iterrows():
        e = int(np.searchsorted(t, wall(r.open_time))); dd = int(r.dir); entry = float(r.open_price); real_pts = float(r.pts)
        if e >= n - 5 or r.exit_reason in ("MANUAL_TERMINAL", "FECHAR_TUDO_PAINEL", "META_DIARIA", "STOP_DIARIO"): 
            rows.append(dict(sess=os.path.basename(sd), hora=r.open_time[11:19], real=r.exit_reason, real_pts=real_pts, sim="-", sim_pts=np.nan)); continue
        arm = fl(P, "InpTrailArmPts", fl(P, "InpRecoilArmPts", 20)) if trail else fl(P, "InpRecoilArmPts", 0); pull = fl(P, "InpTrailDistPts", fl(P, "InpRecoilPoints", 20)) if trail else fl(P, "InpRecoilPoints", 20)
        pct = (fl(P, "InpTrailPctPeak", 0) if trail else fl(P, "InpRecoilPctPeak", 0)) / 100.0; recoil_on = (trail or rec)
        minprofit_pts = 0.0 if trail else fl(P, "InpRecoilMinProfit", 0) / 0.2
        esc_s = fl(P, "InpEscapeSec", 0); arm_esc = fl(P, "InpEscapeArmMoney", 3) / 0.2; hold_s = fl(P, "InpMaxHoldSec", 0); hold_min = fl(P, "InpEscapeMinMoney", 0) / 0.2
        t0 = t[e]; peak = -1e9; trough = 1e18; why = "FIM"; j = n - 1
        cur = (bid[e + 1:] if dd > 0 else ask[e + 1:]); pts = (cur - entry) * dd; pk = np.maximum.accumulate(np.maximum(pts, peak)); net = pts * 0.2 - a.fees * 0.2; trg = np.minimum.accumulate(net)
        idx = {}
        m = pts >= tp
        if m.any(): idx["TP"] = int(np.argmax(m))
        if recoil_on:
            need = np.maximum(pull, pct * pk) if pct > 0 else pull; m = (net > minprofit_pts * 0.2) & ((pk - pts) >= need) & (pk >= arm) & (net > 0)
            if m.any(): idx["TRAIL/RECUO"] = int(np.argmax(m))
        if esc_s > 0:
            m = ((t[e + 1:] - t0) >= esc_s * 1000) & (trg <= -arm_esc * 0.2) & (net >= 0)
            if m.any(): idx["ESCAPE"] = int(np.argmax(m))
        if hold_s > 0:
            m = ((t[e + 1:] - t0) >= hold_s * 1000) & (net >= hold_min * 0.2)
            if m.any(): idx["TEMPO"] = int(np.argmax(m))
        if idx:
            why = min(idx, key=lambda q: idx[q]); j = idx[why]
        xi = min(e + 1 + j + (np.searchsorted(t, t[min(e + 1 + j, n - 1)] + 50) - (e + 1 + j) if why != "TP" else 0), n - 1)
        sp_ = (bid[xi] if dd > 0 else ask[xi]); sim_pts = (sp_ - entry) * dd if why != "TP" else tp
        rows.append(dict(sess=os.path.basename(sd), hora=r.open_time[11:19], real=r.exit_reason, real_pts=real_pts, sim=why, sim_pts=round(float(sim_pts), 1), real_dur_s=round(r.hold_ms / 1000, 1), sim_dur_s=round((t[min(e + 1 + j, n - 1)] - t0) / 1000, 1)))
R = pd.DataFrame(rows); pd.set_option("display.width", 220); print(R.to_string(index=False))
ok = R[R.sim != "-"].copy(); ok["dif"] = ok.sim_pts - ok.real_pts
print(f"\ntrades comparaveis: {len(ok)} | pts real medio {ok.real_pts.mean():.1f} | pts simulado medio {ok.sim_pts.mean():.1f} | diferenca media {ok.dif.mean():.1f} pts | |dif|<=15 pts em {100*(ok.dif.abs()<=15).mean():.0f}%")
