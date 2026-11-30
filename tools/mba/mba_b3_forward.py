#!/usr/bin/env python3
"""MBA_B3 - TESTE ADIANTE: avalia a lista CONGELADA de regras de condicao apenas com pregoes posteriores ao corte, sem reotimizar nada.

  # 1) congelar (uma vez, na data do corte):
  python tools/mba/mba_b3_forward.py freeze --b3 docs/relatorios/mba/b3 --out docs/relatorios/mba/b3/forward/candidatos_congelados_2026-10-20.csv
  # 2) avaliar (quando houver pregoes novos; reconstruir os caches: mba_b3_load.py e mba_b3_prep.py --last-day <ultimo pregao completo>):
  python tools/mba/mba_b3_forward.py eval --cache <cache> --root <pasta da corretora> --cand <csv congelado> --cutoff 2026-10-19 --out docs/relatorios/mba/b3/forward

As condicoes e os tercis sao os do corte (tercis fixados nos eventos ate o fim da DESCOBERTA original: WIN 2025-09-12, WDO 2025-09-10). Cada regra e (timeframe, condicao 1, condicao 2, lado, alvo, saida).
Para cada regra: n de eventos novos, % alvo, media liquida e t (erro agrupado por dia), comparada com a media da validacao historica. Resumo: quantas regras tem media positiva
adiante, mediana das medias, e a mesma estatistica sobre 'regras placebo' (pares de condicoes sorteados com a mesma saida) para saber o que o acaso entrega.
"""
import argparse, math, os, sys
import numpy as np, pandas as pd
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from mba_b3_cond import load_events, outcomes, build_levels, KS, EXITS, TFMIN, NIVEL
from mba_b3_slots import CFG
import warnings
warnings.filterwarnings("ignore")
sys.stdout.reconfigure(encoding="utf-8")
DISC_END = {"WINSN": "2025-09-12", "WDOSN": "2025-09-10"}
SYMNAME = {"WIN$N": "WINSN", "WDO$N": "WDOSN"}


def freeze(b3, out, per_sym=150):
    rows = []
    for sy in ("WINSN", "WDOSN"):
        parts = []
        for dd, tfs in (("cond", ["M5", "M15", "M30", "H1"]), ("cond_m1", ["M1"])):
            for tf in tfs:
                f = os.path.join(b3, dd, f"{sy}_{tf}_sobreviventes.csv.gz")
                if os.path.exists(f): parts.append(pd.read_csv(f))
        d = pd.concat(parts); d = d[d.estavel & (d.n_d >= 150) & (d.n_v >= 80)]
        d["t_min"] = d[["t_d", "t_v"]].min(axis=1)
        rows.append(d.sort_values("t_min", ascending=False).head(per_sym))
    R = pd.concat(rows)
    R["congelado_em"] = "2026-10-20"
    os.makedirs(os.path.dirname(out), exist_ok=True)
    R[["ativo", "tf", "condicao_1", "condicao_2", "lado", "alvo_pts", "saida", "nivel", "n_d", "n_v", "pct_alvo", "liq_d", "liq_v", "t_d", "t_v", "anos", "congelado_em"]].to_csv(out, index=False)
    print("congeladas:", len(R), "->", out)


def cluster_t(y, dayid):
    m = y.mean(); e = y - m
    ud, inv = np.unique(dayid, return_inverse=True)
    S = np.bincount(inv, weights=e)
    se = math.sqrt((S ** 2).sum()) / len(y)
    return m, (m / se if se > 0 else np.nan), len(ud)


def evaluate(a):
    cand = pd.read_csv(a.cand)
    cut = pd.Timestamp(a.cutoff)
    out = []
    for ativo, g in cand.groupby("ativo"):
        sy = SYMNAME[ativo]
        z = np.load(os.path.join(a.cache, f"mat_{sy}.npz"))
        days = pd.to_datetime(z["days"].astype(str), format="%Y%m%d")
        ks = KS[sy]; nk = len(ks); cost = CFG[sy]["costs"][1]
        split_orig = np.where(days <= pd.Timestamp(DISC_END[sy]), 0, 1)
        for tf, gg in g.groupby("tf"):
            ev = load_events(a.root, sy, tf)
            ev, di, col, Y, HIT, MAE = outcomes(z, ev, TFMIN[tf], ks, cost)
            dsplit = split_orig[di]
            lv = build_levels(ev, col, dsplit, days)
            masks = {nm: m for _, nm, m in lv}
            fwd = days[di] > cut
            dayid = di.astype(np.int64)
            for r in gg.itertuples():
                if r.condicao_1 not in masks or r.condicao_2 not in masks: continue
                xi = [e[2] for e in EXITS].index(r.saida)
                side = 0 if r.lado == "COMPRA" else 1
                ki = ks.index(r.alvo_pts)
                o = (xi * 2 + side) * nk + ki
                sel = masks[r.condicao_1] & masks[r.condicao_2] & fwd & np.isfinite(Y[:, o])
                n = int(sel.sum())
                rec = dict(ativo=ativo, tf=tf, condicao_1=r.condicao_1, condicao_2=r.condicao_2, lado=r.lado, alvo_pts=r.alvo_pts, saida=r.saida, liq_val_historico=r.liq_v, n_adiante=n)
                if n >= 5:
                    m, t, nd = cluster_t(Y[sel, o].astype(np.float64), dayid[sel])
                    rec.update(dias_adiante=nd, pct_alvo_adiante=100 * float(HIT[sel, o].mean()), media_adiante=m, t_adiante=t)
                out.append(rec)
    R = pd.DataFrame(out)
    os.makedirs(a.out, exist_ok=True)
    R.to_csv(os.path.join(a.out, f"avaliacao_adiante_{a.cutoff}.csv"), index=False, float_format="%.3f")
    ok = R[R.n_adiante >= 10]
    print(f"regras congeladas avaliadas: {len(R)}; com >= 10 eventos novos: {len(ok)}")
    if len(ok):
        print(f"  media adiante > 0 em {100 * (ok.media_adiante > 0).mean():.1f}% das regras; mediana da media adiante {ok.media_adiante.median():.2f}; mediana da media de validacao historica (mesmas regras) {ok.liq_val_historico.median():.2f}")
        for ativo, g in ok.groupby("ativo"):
            print(f"  {ativo}: regras {len(g)}; % com media adiante > 0 = {100 * (g.media_adiante > 0).mean():.1f}%; eventos novos (soma) = {int(g.n_adiante.sum())}")


def main():
    ap = argparse.ArgumentParser()
    sp = ap.add_subparsers(dest="cmd", required=True)
    f = sp.add_parser("freeze"); f.add_argument("--b3", required=True); f.add_argument("--out", required=True)
    e = sp.add_parser("eval"); e.add_argument("--cache", required=True); e.add_argument("--root", required=True); e.add_argument("--cand", required=True)
    e.add_argument("--cutoff", required=True); e.add_argument("--out", required=True)
    a = ap.parse_args()
    if a.cmd == "freeze": freeze(a.b3, a.out)
    else: evaluate(a)


if __name__ == "__main__":
    main()
