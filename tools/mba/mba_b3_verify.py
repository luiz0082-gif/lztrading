#!/usr/bin/env python3
"""MBA_B3 - VERIFICACAO INDEPENDENTE dos calculos: recalcula, com lacos simples direto dos CSV brutos de candles, uma amostra aleatoria de entradas e compara
com os valores produzidos pelo pipeline vetorizado (mba_b3_prep / mba_b3_slots).

  python tools/mba/mba_b3_verify.py --root <pasta da corretora> --cache <cache> --sym WINSN --n 400

Confere: alvo atingido (sim/nao), minutos ate o alvo, MAE ate o alvo, resultado ao fechar a janela (17:55), e o retorno em horizonte fixo.
Regras identicas as documentadas: entrada = abertura do minuto, alvo por maxima/minima do minuto, sem stop, saida no fechamento da barra 17:54, minuto sem negocio = preco anterior.
Imprime o numero de divergencias (esperado: 0).
"""
import argparse, glob, os, sys
import numpy as np, pandas as pd
sys.path.insert(0, os.path.dirname(__file__))
from mba_b3_slots import compute, CFG, HZ, hhmm

sys.stdout.reconfigure(encoding="utf-8")
SYM = {"WINSN": "WIN$N", "WDOSN": "WDO$N"}


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--root", required=True); ap.add_argument("--cache", required=True); ap.add_argument("--sym", required=True); ap.add_argument("--n", type=int, default=400)
    a = ap.parse_args()
    S = compute(a.cache, a.sym)
    z = S["z"]; ks = S["ks"]; days = z["days"]; ok = z["ok"]
    live = os.path.join(a.root, SYM[a.sym], "LIVE", "CANDLES")
    raw = pd.concat([pd.read_csv(f, usecols=["server_time", "open", "high", "low", "close"], low_memory=False) for f in sorted(glob.glob(os.path.join(live, "candles_M1_part*.csv")))])
    raw["ts"] = pd.to_datetime(raw["server_time"], format="%Y.%m.%d %H:%M:%S")
    raw = raw.drop_duplicates("ts").sort_values("ts")
    bydate = {k: v for k, v in raw.groupby(raw["ts"].dt.strftime("%Y%m%d").astype(int))}
    rng = np.random.default_rng(2026)
    cand = [(i, s) for i in np.nonzero(ok)[0] for s in range(0, 511)]
    pick = [cand[j] for j in rng.choice(len(cand), size=a.n, replace=False)]
    bad = 0; checks = 0
    for (i, s) in pick:
        g = bydate[int(days[i])]
        # grade de minutos do dia (09:00 = 0) com preco anterior nos buracos
        o = {}; h = {}; l = {}; c = {}
        for _, r in g.iterrows():
            m = r["ts"].hour * 60 + r["ts"].minute - 540
            if 0 <= m < 570: o[m] = r["open"]; h[m] = r["high"]; l[m] = r["low"]; c[m] = r["close"]
        first = min(o); last_m = max(o)
        prev = None
        for m in range(first, last_m + 1):
            if m in o: prev = c[m]
            else: o[m] = h[m] = l[m] = c[m] = prev
        if s not in o: continue
        entry = o[s]
        # janela s..534
        up = 0.0; dn = 0.0; res = {}
        hit = {(sd, k): None for sd in (0, 1) for k in ks}
        for m in range(s, 535):
            up = max(up, h[m] - entry); dn = max(dn, entry - l[m])
            for sd, (F, A) in enumerate(((up, dn), (dn, up))):
                for k in ks:
                    if hit[(sd, k)] is None and F >= k: hit[(sd, k)] = (m - s + 1, A)
        end_buy = c[534] - entry
        for sd in (0, 1):
            for ki, k in enumerate(ks):
                checks += 1
                v_hit = S["hit"][sd, ki, s, i]; v_t = S["thit"][sd, ki, s, i]; v_mae = S["mae"][sd, ki, s, i]; v_res = S["res"][sd, ki, s, i]
                h_ = hit[(sd, k)]
                exp_res = k if h_ else (end_buy if sd == 0 else -end_buy)
                same = (bool(v_hit) == (h_ is not None))
                if h_ is not None: same &= (abs(v_t - h_[0]) < 1e-6) and (abs(v_mae - h_[1]) < 1e-3)
                same &= abs(v_res - exp_res) < 1e-3
                if not same:
                    bad += 1
                    if bad <= 5: print("DIVERGENCIA", days[i], hhmm(s), sd, k, "pipeline:", v_hit, v_t, v_mae, v_res, "| independente:", h_, exp_res)
        for hi, hh in enumerate(HZ):
            if s + hh - 1 <= 534:
                checks += 1
                if abs(S["hz"][hi, s, i] - (c[s + hh - 1] - entry)) > 1e-3:
                    bad += 1; print("DIVERGENCIA horizonte", days[i], hhmm(s), hh)
    print(f"{CFG[a.sym]['name']}: {len(pick)} entradas aleatorias, {checks} comparacoes, divergencias = {bad}")


def verify_wait(root, cache, sym, n=150):
    """Verificacao independente do estudo de espera (mba_b3_wait): recalcula janelas de varios pregoes direto dos CSV brutos."""
    from mba_b3_wait import windows, KS
    z = np.load(os.path.join(cache, f"mat_{sym}.npz"))
    O, H, L, C = z["O"], z["H"], z["L"], z["C"]
    ok, roll, gapday, nobars, last = z["ok"], z["roll"], z["gapday"], z["nobars"], z["last"]
    days = z["days"]; cfg = CFG[sym]; cost = cfg["costs"][1]; ks = KS[sym]
    slots = list(range(0, 511, 30)); Ds = [1, 2, 5]
    recs = windows(O, H, L, C, ok, roll, gapday, nobars, last, ks, cost, Ds, slots)
    live = os.path.join(root, SYM[sym], "LIVE", "CANDLES")
    raw = pd.concat([pd.read_csv(f, usecols=["server_time", "open", "high", "low", "close"], low_memory=False) for f in sorted(glob.glob(os.path.join(live, "candles_M1_part*.csv")))])
    raw["ts"] = pd.to_datetime(raw["server_time"], format="%Y.%m.%d %H:%M:%S"); raw = raw.drop_duplicates("ts").sort_values("ts")
    bydate = {k: v for k, v in raw.groupby(raw["ts"].dt.strftime("%Y%m%d").astype(int))}
    def day_bars(j):
        g = bydate[int(days[j])]; o = {}; h = {}; l = {}; c = {}
        for _, r in g.iterrows():
            m = r["ts"].hour * 60 + r["ts"].minute - 540
            if 0 <= m < 570: o[m] = r["open"]; h[m] = r["high"]; l[m] = r["low"]; c[m] = r["close"]
        f, la = min(o), max(o); prev = None
        for m in range(f, la + 1):
            if m in o: prev = c[m]
            else: o[m] = h[m] = l[m] = c[m] = prev
        return o, h, l, c, la
    keys = [k for k in recs]
    rng = np.random.default_rng(5)
    bad = 0; checks = 0
    for _ in range(n):
        (D, s, side, k) = keys[rng.integers(len(keys))]
        v = recs[(D, s, side, k)]
        row = v[rng.integers(len(v))]
        i = int(row[0])
        o_, h_, l_, c_, la = day_bars(i)
        entry = o_[s]
        seq_h = [h_[m] for m in range(s, la + 1)]; seq_l = [l_[m] for m in range(s, la + 1)]; end_close = None
        for j in range(i + 1, i + D + 1):
            oj, hj, lj, cj, laj = day_bars(j)
            seq_h += [hj[m] for m in sorted(hj)]; seq_l += [lj[m] for m in sorted(lj)]; end_close = cj[laj]
        hit = None; up = 0.0; dn = 0.0
        for t in range(len(seq_h)):
            up = max(up, seq_h[t] - entry); dn = max(dn, entry - seq_l[t])
            F, A = (up, dn) if side == 0 else (dn, up)
            if F >= k: hit = (t + 1, A); break
        end = (end_close - entry) if side == 0 else (entry - end_close)
        exp = (k if hit else end) - cost
        checks += 1
        if bool(row[1]) != (hit is not None) or abs(row[4] - exp) > 1e-3 or (hit is not None and abs(row[3] - hit[1]) > 1e-3):
            bad += 1
            if bad <= 5: print("DIVERGENCIA espera", days[i], D, hhmm(s), side, k, row, "indep:", hit, exp)
    print(f"{cfg['name']} ESPERA: {checks} janelas aleatorias recalculadas, divergencias = {bad}")


if __name__ == "__main__":
    if "--wait" in sys.argv:
        ap2 = argparse.ArgumentParser()
        ap2.add_argument("--root", required=True); ap2.add_argument("--cache", required=True); ap2.add_argument("--sym", required=True); ap2.add_argument("--n", type=int, default=150); ap2.add_argument("--wait", action="store_true")
        b = ap2.parse_args()
        verify_wait(b.root, b.cache, b.sym, b.n)
    else:
        main()
