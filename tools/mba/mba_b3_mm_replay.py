#!/usr/bin/env python3
"""Replay em ticks da logica de ENTRADA do MicroMomentum (impulso >= N pts em <= janela ms, >= 4 ticks) em WIN/WDO, TUDO EM PONTOS.
Entrada a mercado (compra no ask / venda no bid), saida por TP em pontos (ordem limite: sai exatamente em entrada+TP), SEM stop, 1 posicao por vez,
cooldown 1 s apos a saida, encerra o dia 17:50 (marca a mercado). Taxas por contrato em pontos descontadas. NAO inclui o filtro de pullback maximo,
recoil, escape nem tendencia do EA (aproximacao da entrada; ver relatorio).
  python tools/mba/mba_b3_mm_replay.py --root <corretora> --sym WINZ26 --from 2026-10-14 --out docs/relatorios/mba/b3/hft
"""
import argparse, glob, os, sys
import numpy as np, pandas as pd
sys.stdout.reconfigure(encoding="utf-8")
FEES = {"WINZ26": 2.5, "WDOX26": 0.135}; BRL = {"WINZ26": 0.2, "WDOX26": 10.0}
GRID = {"WINZ26": dict(imp=[50, 100, 200], tp=[50, 105, 200]), "WDOX26": dict(imp=[2, 3, 5], tp=[1, 2.5, 5])}
WIN_MS = 1000; MINTICKS = 4; COOL = 1000


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--root", required=True); ap.add_argument("--sym", required=True); ap.add_argument("--out", required=True)
    ap.add_argument("--from", dest="d_from", default="2026-10-14"); ap.add_argument("--last-day", default="2026-10-20")
    a = ap.parse_args(); sym = a.sym; fees = FEES[sym]; brl = BRL[sym]
    fs = sorted(glob.glob(os.path.join(a.root, sym, "LIVE", "RAW_TICKS", "raw_ticks_part*.csv")))
    d = pd.concat([pd.read_csv(f, usecols=["time_msc", "bid", "ask"]) for f in fs], ignore_index=True)
    d = d.drop_duplicates().sort_values("time_msc", kind="stable").reset_index(drop=True)
    d["ts"] = pd.to_datetime(d["time_msc"], unit="ms")
    d = d[(d.ts >= pd.Timestamp(a.d_from)) & (d.ts.dt.normalize() <= pd.Timestamp(a.last_day)) & (d.bid > 0) & (d.ask >= d.bid)]
    d["day"] = d.ts.dt.normalize(); d["mod"] = d.ts.dt.hour * 60 + d.ts.dt.minute
    rows = []
    for dy, x in d.groupby("day"):
        x = x[(x["mod"] >= 545) & (x["mod"] < 1070)]
        if len(x) < 5000: continue
        t = x.time_msc.to_numpy(); bid = x.bid.to_numpy(); ask = x.ask.to_numpy(); mid = (bid + ask) / 2; n = len(t)
        j0 = np.searchsorted(t, t - WIN_MS, side="left"); cnt = np.arange(n) - j0 + 1
        disp = mid - mid[j0]
        for imp in GRID[sym]["imp"]:
            cand = np.nonzero((np.abs(disp) >= imp) & (cnt >= MINTICKS))[0]
            for tp in GRID[sym]["tp"]:
                i = 0; ci = 0; tl = []
                while ci < len(cand):
                    k = cand[ci]
                    if k < i: ci += 1; continue
                    side = 1 if disp[k] > 0 else -1
                    if side > 0:
                        e = ask[k]; hit = np.nonzero(bid[k + 1:] >= e + tp)[0]; path = bid[k + 1:]
                        mae = None
                    else:
                        e = bid[k]; hit = np.nonzero(ask[k + 1:] <= e - tp)[0]; path = ask[k + 1:]
                    if len(hit):
                        h = hit[0]; seg = path[:h + 1]
                        mae = (e - seg.min()) if side > 0 else (seg.max() - e)
                        pnl = tp - fees; dur = (t[k + 1 + h] - t[k]) / 1000; nxt = k + 1 + h
                        closed = 1
                    else:
                        last = path[-1] if len(path) else e
                        pnl = ((last - e) if side > 0 else (e - last)) - fees; closed = 0; dur = (t[-1] - t[k]) / 1000
                        mae = ((e - path.min()) if side > 0 else (path.max() - e)) if len(path) else 0; nxt = n
                    tl.append((closed, pnl, max(mae, 0), dur, side))
                    i = nxt; ci = np.searchsorted(cand, np.searchsorted(t, t[min(nxt, n - 1)] + COOL))
                for c, p, m, du, s in tl:
                    rows.append(dict(dia=str(dy.date()), imp=imp, tp=tp, closed=c, pnl=p, mae=m, dur=du, side=s))
    R = pd.DataFrame(rows)
    O = []
    for (imp, tp), g in R.groupby(["imp", "tp"]):
        dd = g.groupby("dia").pnl.sum()
        O.append(dict(impulso_pts=imp, tp_pts=tp, trades=len(g), pct_tp=100 * g.closed.mean(), pnl_medio_pts=g.pnl.mean(), pnl_medio_brl=g.pnl.mean() * brl, pnl_total_pts=g.pnl.sum(),
                      pior_trade_pts=g.pnl.min(), mae_medio=g.mae.mean(), mae_max=g.mae.max(), dur_med_s=g.dur.median(), dias_pos=int((dd > 0).sum()), dias=len(dd), pior_dia_pts=dd.min()))
    O = pd.DataFrame(O)
    os.makedirs(a.out, exist_ok=True); O.to_csv(os.path.join(a.out, f"{sym}_mm_replay.csv"), index=False, float_format="%.3f")
    pd.set_option("display.width", 250)
    print(f"{sym}: fees {fees} pts; janela {WIN_MS} ms; sem stop; dia encerra 17:50"); print(O.round(2).to_string(index=False))


if __name__ == "__main__":
    main()
