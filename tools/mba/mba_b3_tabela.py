#!/usr/bin/env python3
"""MBA_B3 - TABELA COMPLETA no formato das tabelas do XAU: todos os horarios de entrada x lado x alvo (lucro minimo, medio e alto), grade configuravel.

  python tools/mba/mba_b3_tabela.py --cache <cache> --sym WINSN --out docs/relatorios/mba/b3/tabela --grids 1 5 15 30 60

Regra: entra na ABERTURA do minuto do horario (grade de g minutos: 1, 5, 15, 30, 60); sai quando o preco TOCA o alvo a favor (maxima/minima da barra M1, ou seja, o take
bate mesmo que a vela recue e feche abaixo) ou a mercado as 17:55 (fecha a barra 17:54). Sem stop. 1 operacao por dia por horario.
Custo por operacao (WIN 10 pts / WDO 1,0 pt) ja descontado em "media". % p/ empatar = taxa de alvo que zera a media dado o ganho liquido e a perda media dos dias sem alvo.
Criterio ESTAVEL (o mesmo das tabelas do XAU): media > 0 na descoberta (60% iniciais) E na validacao (40% finais), t >= 2,5 na descoberta e >= 1,65 na validacao, e media > 0 em TODOS os anos.
PLACEBO: embaralha os horarios dentro de cada dia (N vezes) e conta quantos horarios passam no MESMO criterio: e o numero esperado ao acaso.
"""
import argparse, math, os, sys
import numpy as np, pandas as pd
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from mba_b3_slots import compute, CFG, hhmm, wilson
import warnings
warnings.filterwarnings("ignore")
sys.stdout.reconfigure(encoding="utf-8")

KS_FULL = {"WINSN": [50, 100, 150, 200, 300, 400, 500, 750, 1000, 1500, 2000, 3000],
           "WDOSN": [1, 2, 3, 4, 5, 7.5, 10, 15, 20, 30, 50]}
LEVEL = {"WINSN": {50: "minimo", 100: "minimo", 150: "minimo", 200: "medio", 300: "medio", 400: "medio", 500: "medio", 750: "alto", 1000: "alto", 1500: "alto", 2000: "alto", 3000: "alto"},
         "WDOSN": {1: "minimo", 2: "minimo", 3: "minimo", 4: "medio", 5: "medio", 7.5: "medio", 10: "medio", 15: "alto", 20: "alto", 30: "alto", 50: "alto"}}


def level(sym, k):
    """Nivel do alvo pelo valor liquido em R$ por contrato: minimo < 30, medio 30-100, alto > 100 (WIN R$ 0,20/ponto; WDO R$ 10/ponto)."""
    r = k * (0.2 if sym == "WINSN" else 10.0)
    return "minimo" if r < 30 else ("medio" if r <= 100 else "alto")


def tstat(x):
    x = x[np.isfinite(x)]
    return x.mean() / (x.std(ddof=1) / math.sqrt(len(x))) if len(x) > 5 and x.std() > 0 else np.nan


def approve_matrix(P, isd, years):
    """P [slot, dia] (NaN fora). Retorna bool [slot] segundo o criterio estavel."""
    out = np.zeros(P.shape[0], bool)
    uy = np.unique(years)
    for s in range(P.shape[0]):
        x = P[s]
        f = np.isfinite(x)
        d, v = x[f & isd], x[f & ~isd]
        if len(d) < 30 or len(v) < 20: continue
        md, mv = d.mean(), v.mean()
        if md > 0 and mv > 0 and tstat(d) >= 2.5 and tstat(v) >= 1.65:
            ok = True
            for y in uy:
                xy = x[f & (years == y)]
                if len(xy) and xy.mean() <= 0: ok = False; break
            out[s] = ok
    return out


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--cache", required=True); ap.add_argument("--sym", required=True); ap.add_argument("--out", required=True)
    ap.add_argument("--grids", type=int, nargs="*", default=[1, 5, 15, 30, 60])
    ap.add_argument("--placebo", type=int, default=50)
    ap.add_argument("--cost", type=float, default=None, help="custo por operacao em pontos (padrao: cenario base)")
    ap.add_argument("--targets", default=None, help="alvos separados por virgula (padrao: grade KS_FULL)")
    ap.add_argument("--tag", default="", help="sufixo dos arquivos de saida")
    a = ap.parse_args()
    os.makedirs(a.out, exist_ok=True)
    cfg = CFG[a.sym]; ks = [float(x) if "." in x else int(x) for x in a.targets.split(",")] if a.targets else KS_FULL[a.sym]
    cost = a.cost if a.cost is not None else cfg["costs"][1]; name = cfg["name"]
    S = compute(a.cache, a.sym, with_targets=True, ks=ks)
    z = S["z"]; split = z["split"]; ok = z["ok"]
    days = pd.to_datetime(z["days"].astype(str), format="%Y%m%d")
    years = days.year.to_numpy()
    isd = (split == 0)
    ns = S["ns"]
    rng = np.random.default_rng(7)
    allrows, summ = [], []
    print(f"{name}: custo {cost}; alvos {ks}; dias {int(ok.sum())} (desc {int((ok & isd).sum())} / val {int((ok & ~isd).sum())})")
    for g in a.grids:
        slots = list(range(0, ns, g))
        for side in range(2):
            for ki, k in enumerate(ks):
                R = S["res"][side, ki][slots]                       # [slot, dia] bruto
                H = S["hit"][side, ki][slots].astype(float)
                T = S["thit"][side, ki][slots]
                valid = np.isfinite(R)
                P = R - cost
                P[~valid] = np.nan
                end = S["end"][side][slots]
                adv = (S["dnm"] if side == 0 else S["upm"])[slots]
                mae_ = np.where(S["hit"][side, ki][slots], S["mae"][side, ki][slots], adv)
                appr = approve_matrix(P, isd, years)
                # placebo
                plc = []
                vcols = [np.nonzero(valid[:, d])[0] for d in range(P.shape[1])]
                for _ in range(a.placebo):
                    Q = P.copy()
                    for d, vs in enumerate(vcols):
                        if len(vs) > 1: Q[vs, d] = P[rng.permutation(vs), d]
                    plc.append(int(approve_matrix(Q, isd, years).sum()))
                summ.append(dict(ativo=name, grade_min=g, lado="COMPRA" if side == 0 else "VENDA", alvo_pts=k, nivel=level(a.sym, k), horarios=len(slots), aprovados=int(appr.sum()),
                                 placebo_media=float(np.mean(plc)), placebo_p95=float(np.percentile(plc, 95)), placebo_max=int(max(plc)),
                                 alcance_medio_pct=float(100 * np.nanmean(H)), media_todos_horarios=float(np.nanmean(P))))
                for si, s in enumerate(slots):
                    x = P[si]; f = np.isfinite(x)
                    if f.sum() < 100: continue
                    h = H[si][f] > 0
                    lo, hi = wilson(int(h.sum()), int(f.sum()))
                    xd, xv = x[f & isd], x[f & ~isd]
                    loss = x[f][~h]
                    L = loss.mean() if len(loss) else np.nan
                    gain = k - cost
                    be = (-L / (gain - L)) * 100 if (len(loss) and np.isfinite(L) and gain - L != 0) else np.nan
                    ys = {int(y): float(np.nanmean(x[f & (years == y)])) for y in np.unique(years[f])}
                    allrows.append(dict(ativo=name, grade_min=g, entrada=hhmm(s), lado="COMPRA" if side == 0 else "VENDA", alvo_pts=k, nivel=level(a.sym, k), dias=int(f.sum()),
                                        pct_alvo=100 * h.mean(), wilson95=100 * lo, pct_desc=100 * np.mean(H[si][f & isd] > 0), pct_val=100 * np.mean(H[si][f & ~isd] > 0),
                                        media_dia=np.nanmean(x), media_desc=xd.mean(), media_val=xv.mean(), t_desc=tstat(xd), t_val=tstat(xv),
                                        dias_sem_alvo=int((~h).sum()), perda_media_sem_alvo=L, pior_dia=np.nanmin(x), mae_medio=float(np.nanmean(mae_[si][f])),
                                        pct_p_empatar=be, min_mediana=float(np.nanmedian(T[si][f & (H[si] > 0)])) if (H[si][f] > 0).any() else np.nan,
                                        anos="; ".join(f"{y}:{v:+.0f}" for y, v in ys.items()), estavel=bool(appr[si])))
        print(f"  grade {g} min pronta", flush=True)
    R = pd.DataFrame(allrows)
    R.to_csv(os.path.join(a.out, f"{a.sym}_tabela_completa{a.tag}.csv.gz"), index=False, float_format="%.2f")
    Sm = pd.DataFrame(summ)
    Sm.to_csv(os.path.join(a.out, f"{a.sym}_resumo_placebo{a.tag}.csv"), index=False, float_format="%.2f")
    tot = Sm.groupby("grade_min").agg(testes=("horarios", "sum"), aprovados=("aprovados", "sum"), placebo_media=("placebo_media", "sum"), placebo_p95=("placebo_p95", "sum"))
    print(tot.round(1).to_string())
    print("aprovados por lado/nivel (todas as grades):")
    print(Sm.groupby(["lado", "nivel"]).agg(aprovados=("aprovados", "sum"), placebo=("placebo_media", "sum")).round(1).to_string())


if __name__ == "__main__":
    main()
