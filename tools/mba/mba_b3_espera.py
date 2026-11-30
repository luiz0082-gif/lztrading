#!/usr/bin/env python3
"""MBA_B3 - "ESPERA O ALVO" (sem stop e SEM horario de saida): por horario de entrada, lado e alvo (lucro minimo, medio e alto), estilo das tabelas de espera do XAU.

  python tools/mba/mba_b3_espera.py --cache <cache> --sym WINSN --out docs/relatorios/mba/b3/espera --grid 15

Entra na abertura do minuto do horario (grade em minutos) e FICA ate o preco TOCAR o alvo (maxima/minima da barra M1), por ate 10 pregoes. Nao ha temporizador.
Colunas: % que bateu no proprio dia, em 1, 2, 5 e 10 pregoes seguintes (acumulado); tempo mediano ate o alvo (minutos de pregao e pregoes);
media liquida por operacao se a saida a mercado ocorrer no fim do pregao D (D = 0, 1, 5; quem nao bateu fecha no ultimo preco do pregao D; custo base descontado);
MAE (quanto andou contra ate o alvo, ou ate o fim da janela se nao bateu): mediana, p90 e maximo, em pontos e em R$ por contrato.
Janelas que cruzam ROLAGEM de contrato sao TRUNCADAS na rolagem e a observacao so entra nos prazos que ficam completos antes dela (censura, nunca sucesso/fracasso automatico).
Criterio ESTAVEL (do usuario) para a media no prazo D=1: media>0 na descoberta e na validacao, t>=2,5 e >=1,65 (com n efetivo = dias/(D+1) pela sobreposicao das janelas), e media>0 em todos os anos.
Placebo: embaralha os horarios dentro de cada dia e conta quantos passam no mesmo criterio.
"""
import argparse, math, os, sys
import numpy as np, pandas as pd
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from mba_b3_slots import CFG, hhmm, wilson
import warnings
warnings.filterwarnings("ignore")
sys.stdout.reconfigure(encoding="utf-8")

KS = {"WINSN": [50, 100, 150, 200, 300, 400, 500, 750, 1000, 1500, 2000, 3000],
      "WDOSN": [1, 2, 3, 4, 5, 7.5, 10, 15, 20, 30, 50]}
LEVEL = {"WINSN": ["minimo"] * 3 + ["medio"] * 4 + ["alto"] * 5, "WDOSN": ["minimo"] * 3 + ["medio"] * 4 + ["alto"] * 4}
BRL = {"WINSN": 0.2, "WDOSN": 10.0}
DS = [0, 1, 2, 5, 10]


def level(sym, k):
    r = k * (0.2 if sym == "WINSN" else 10.0)
    return "minimo" if r < 30 else ("medio" if r <= 100 else "alto")


def tstat(x, neff_div=1.0):
    x = x[np.isfinite(x)]
    if len(x) < 6 or x.std() == 0: return np.nan
    return x.mean() / (x.std(ddof=1) / math.sqrt(len(x) / neff_div))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--cache", required=True); ap.add_argument("--sym", required=True); ap.add_argument("--out", required=True)
    ap.add_argument("--grid", type=int, default=15); ap.add_argument("--placebo", type=int, default=30)
    ap.add_argument("--cost", type=float, default=None); ap.add_argument("--targets", default=None); ap.add_argument("--tag", default="")
    a = ap.parse_args()
    os.makedirs(a.out, exist_ok=True)
    z = np.load(os.path.join(a.cache, f"mat_{a.sym}.npz"))
    O, H, L, C = z["O"], z["H"], z["L"], z["C"]
    ok, roll, gapday, nobars, last, split = z["ok"], z["roll"], z["gapday"], z["nobars"], z["last"], z["split"]
    nd = O.shape[0]; cfg = CFG[a.sym]; cost = a.cost if a.cost is not None else cfg["costs"][1]; ks = [float(x) if "." in x else int(x) for x in a.targets.split(",")] if a.targets else KS[a.sym]; nk = len(ks); name = cfg["name"]; brl = BRL[a.sym]
    years = pd.to_datetime(z["days"].astype(str), format="%Y%m%d").year.to_numpy()
    slots = list(range(0, 511, a.grid)); nsl = len(slots)
    Dmax = max(DS)
    # saidas por (lado, k, slot, dia): sessao do toque (-1 = nao tocou), minutos de pregao ate o toque, MAE por prazo, resultado por prazo
    hit_sess = np.full((2, nk, nsl, nd), -1, np.int16); hit_min = np.full((2, nk, nsl, nd), np.nan, np.float32)
    avail = np.full((nsl, nd), -1, np.int16)                                   # pregoes adicionais completos disponiveis (censura por rolagem)
    res = np.full((len(DS), 2, nk, nsl, nd), np.nan, np.float32); mae = np.full((len(DS), 2, nk, nsl, nd), np.nan, np.float32)
    for i in range(nd):
        if not ok[i]: continue
        sess = [i]
        for j in range(i + 1, min(nd, i + Dmax + 1)):
            if roll[j] or nobars[j] or gapday[j]: break
            sess.append(j)
        navail = len(sess) - 1
        Hn = [H[j, :last[j] + 1] for j in sess[1:]]; Ln = [L[j, :last[j] + 1] for j in sess[1:]]
        lens = [len(x) for x in Hn]
        for si, s in enumerate(slots):
            o = O[i, s]
            if not np.isfinite(o): continue
            h0 = H[i, s:last[i] + 1]; l0 = L[i, s:last[i] + 1]
            Hs = np.concatenate([h0] + Hn) if Hn else h0; Ls = np.concatenate([l0] + Ln) if Ln else l0
            bounds = np.cumsum([len(h0)] + lens)                                # fim (exclusivo) de cada pregao dentro do caminho
            U = np.fmax.accumulate(Hs) - o; Dn = o - np.fmin.accumulate(Ls)
            avail[si, i] = navail
            ends = [C[sess[min(d, navail)], last[sess[min(d, navail)]]] for d in DS]
            for side, (F, A) in enumerate(((U, Dn), (Dn, U))):
                for ki, k in enumerate(ks):
                    idx = np.searchsorted(F, k, side="left")
                    if idx < len(F):
                        hs = int(np.searchsorted(bounds, idx, side="right"))
                        hit_sess[side, ki, si, i] = hs; hit_min[side, ki, si, i] = idx + 1
                    else:
                        hs = 10**6
                    for di_, d in enumerate(DS):
                        if d > navail and hs > d: continue                      # prazo incompleto e sem toque: censurado
                        cut = bounds[min(d, navail)] - 1
                        if hs <= d:
                            res[di_, side, ki, si, i] = k - cost
                            mae[di_, side, ki, si, i] = A[idx]
                        else:
                            e = (ends[di_] - o) if side == 0 else (o - ends[di_])
                            res[di_, side, ki, si, i] = e - cost
                            mae[di_, side, ki, si, i] = A[cut]
    isd = split == 0
    rows, summ = [], []
    rng = np.random.default_rng(3)
    def stable_matrix(Pm, neff):
        out = np.zeros(Pm.shape[0], bool)
        for s in range(Pm.shape[0]):
            x = Pm[s]; f = np.isfinite(x)
            d, v = x[f & isd], x[f & ~isd]
            if len(d) < 30 or len(v) < 20: continue
            if d.mean() > 0 and v.mean() > 0 and tstat(d, neff) >= 2.5 and tstat(v, neff) >= 1.65:
                if all((x[f & (years == y)].mean() > 0) for y in np.unique(years[f]) if (f & (years == y)).sum() > 0): out[s] = True
        return out
    for side in range(2):
        for ki, k in enumerate(ks):
            P1 = res[1, side, ki]; stab = stable_matrix(P1, 2.0)
            plc = []
            vcols = [np.nonzero(np.isfinite(P1[:, d]))[0] for d in range(nd)]
            for _ in range(a.placebo):
                Q = P1.copy()
                for d, vs in enumerate(vcols):
                    if len(vs) > 1: Q[vs, d] = P1[rng.permutation(vs), d]
                plc.append(int(stable_matrix(Q, 2.0).sum()))
            summ.append(dict(ativo=name, grade_min=a.grid, lado="COMPRA" if side == 0 else "VENDA", alvo_pts=k, nivel=level(a.sym, k), horarios=nsl, estaveis_espera_1d=int(stab.sum()),
                             placebo_media=float(np.mean(plc)), placebo_p95=float(np.percentile(plc, 95)), placebo_max=int(max(plc))))
            for si, s in enumerate(slots):
                valid0 = np.isfinite(res[0, side, ki, si])
                if valid0.sum() < 100: continue
                hs = hit_sess[side, ki, si]; hm = hit_min[side, ki, si]
                rec = dict(ativo=name, grade_min=a.grid, entrada=hhmm(s), lado="COMPRA" if side == 0 else "VENDA", alvo_pts=k, nivel=level(a.sym, k), dias=int(valid0.sum()))
                for di_, d in enumerate(DS):
                    vd = np.isfinite(res[di_, side, ki, si])
                    got = (hs >= 0) & (hs <= d) & vd
                    rec[f"pct_ate_{d}d"] = 100 * got.sum() / max(vd.sum(), 1)
                    x = res[di_, side, ki, si]
                    rec[f"media_{d}d"] = float(np.nanmean(x)) if vd.any() else np.nan
                    rec[f"mae_p90_{d}d"] = float(np.nanpercentile(mae[di_, side, ki, si], 90)) if vd.any() else np.nan
                    rec[f"mae_max_{d}d"] = float(np.nanmax(mae[di_, side, ki, si])) if vd.any() else np.nan
                got10 = (hs >= 0) & np.isfinite(res[-1, side, ki, si])
                rec["min_mediana_pregao"] = float(np.nanmedian(hm[got10])) if got10.any() else np.nan
                rec["pregao_mediana"] = float(np.nanmedian(hs[got10])) if got10.any() else np.nan
                x1 = res[1, side, ki, si]; f1 = np.isfinite(x1)
                rec["media_desc_1d"] = float(np.nanmean(x1[f1 & isd])); rec["media_val_1d"] = float(np.nanmean(x1[f1 & ~isd]))
                rec["t_desc_1d"] = tstat(x1[f1 & isd], 2.0); rec["t_val_1d"] = tstat(x1[f1 & ~isd], 2.0)
                rec["anos_1d"] = "; ".join(f"{y}:{np.nanmean(x1[f1 & (years == y)]):+.0f}" for y in np.unique(years[f1]))
                rec["pior_resultado_1d"] = float(np.nanmin(x1)); rec["pior_resultado_1d_brl"] = float(np.nanmin(x1)) * brl
                rec["mae_max_10d_brl"] = rec["mae_max_10d"] * brl
                rec["estavel_1d"] = bool(stab[si])
                rows.append(rec)
        print(f"  {'COMPRA' if side == 0 else 'VENDA'} pronto", flush=True)
    R = pd.DataFrame(rows); Sm = pd.DataFrame(summ)
    R.to_csv(os.path.join(a.out, f"{a.sym}_espera_{a.grid}min{a.tag}.csv.gz"), index=False, float_format="%.2f")
    Sm.to_csv(os.path.join(a.out, f"{a.sym}_espera_{a.grid}min_resumo_placebo{a.tag}.csv"), index=False, float_format="%.2f")
    print(f"{name}: custo {cost}; grade {a.grid} min; linhas {len(R)}")
    print(Sm.groupby(["lado", "nivel"]).agg(estaveis=("estaveis_espera_1d", "sum"), placebo=("placebo_media", "sum")).round(1).to_string())
    print("TOTAL estaveis (espera 1 pregao):", int(Sm.estaveis_espera_1d.sum()), "| placebo medio:", round(float(Sm.placebo_media.sum()), 1))


if __name__ == "__main__":
    main()
