#!/usr/bin/env python3
"""MBA_B3 - estudos complementares: (1) sequencias de barras de 5 min (exaustao/continuacao), (2) preenchimento do gap de abertura, (3) agrupamento de volatilidade.

  python tools/mba/mba_b3_extra.py --cache <cache> --out docs/relatorios/mba/b3/extra

(1) Evento = apos n barras M5 consecutivas da mesma cor (n=3..6), entrada na abertura da barra M5 seguinte; saida h min depois (5/15/30), SEGUIR ou REVERTER.
    Varios eventos por dia -> cada dia contribui com a MEDIA dos seus eventos; teste t entre dias; descoberta/validacao; FDR sobre todas as hipoteses; custo base.
(2) Gap = abertura - fechamento do pregao anterior (dias de rolagem excluidos). Probabilidade de o preco voltar ao fechamento anterior ate 17:55 e na 1a hora,
    por direcao e tercil de tamanho; comparada com um passeio aleatorio de mesma volatilidade (simulacao) para saber se "gap fecha" e mais do que o acaso.
(3) Volatilidade: correlacao de postos entre a amplitude do dia e a do dia anterior / media de 5 dias; amplitude esperada por tercil da amplitude anterior.
"""
import argparse, os, sys
import numpy as np, pandas as pd
sys.path.insert(0, os.path.dirname(__file__))
from mba_b3_struct import Day, EXIT
from mba_b3_slots import CFG, tstats, bh
from scipy import stats
import warnings
warnings.filterwarnings("ignore")
sys.stdout.reconfigure(encoding="utf-8")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--cache", required=True); ap.add_argument("--out", required=True)
    a = ap.parse_args()
    os.makedirs(a.out, exist_ok=True)
    allrows = []
    for sym in ("WINSN", "WDOSN"):
        D = Day(a.cache, sym); cost = CFG[sym]["costs"][1]; name = CFG[sym]["name"]
        nd = D.nd
        # ---------- (1) sequencias M5 (CORRIGIDO: estatistica POR EVENTO com erro-padrao agrupado por dia; a media de medias por dia da versao inicial
        #            dava peso igual a dias com 1 evento e a dias de tendencia com dezenas de eventos e produziu um falso positivo)
        nb = 107
        o5 = D.O[:, 0:535:5][:, :nb]; c5 = D.C[:, 4:535:5][:, :nb]
        col = np.sign(c5 - o5)
        for n in (3, 4, 5, 6):
            for h in (5, 15, 30):
                for dr, sg0 in (("SEGUIR", 1), ("REVERTER", -1)):
                    ev = []
                    for i in range(nd):
                        if not D.ok[i]: continue
                        for b in range(n, nb - h // 5):
                            w = col[i, b - n:b]
                            if (w == 1).all() or (w == -1).all():
                                sig = w[0] * sg0
                                ent = D.O[i, b * 5]; ex = D.C[i, b * 5 + h - 1]
                                if np.isfinite(ent) and np.isfinite(ex): ev.append((i, b, sig * (ex - ent) - cost))
                    E_ = pd.DataFrame(ev, columns=["dia", "b", "liq"])
                    for rule in ("todos os sinais", "so o 1o sinal do dia"):
                        X = E_ if rule == "todos os sinais" else E_.sort_values(["dia", "b"]).groupby("dia").head(1)
                        rec = dict(sym=name, familia="SEQUENCIA M5", regra=f"{n} barras iguais, {rule}", direcao=dr, horizonte=f"{h}min", eventos_total=len(X))
                        for nm, k in (("d", 0), ("v", 1)):
                            x = X[D.split[X.dia] == k]
                            if len(x) < 30:
                                rec.update({f"n_{nm}": len(x), f"liq_{nm}": np.nan, f"t_{nm}": np.nan, f"p_{nm}": np.nan}); continue
                            m_ = x["liq"].mean(); e_ = x["liq"] - m_
                            se = np.sqrt((e_.groupby(x["dia"]).sum() ** 2).sum()) / len(x)
                            t = m_ / se
                            rec.update({f"n_{nm}": len(x), f"liq_{nm}": m_, f"t_{nm}": t, f"p_{nm}": float(stats.t.sf(t, max(x["dia"].nunique() - 1, 1)))})
                        allrows.append(rec)
        # ---------- (2) gap
        g = np.where(D.roll | ~np.isfinite(D.gap), np.nan, D.gap)
        pc = D.o0 - D.gap                                                  # fechamento do pregao anterior
        okg = D.ok & np.isfinite(g) & (g != 0)
        gp = np.abs(g)
        qs = np.nanpercentile(gp[D.ok & (D.split == 0)], [33.3, 66.7])
        rows = []
        rng = np.random.default_rng(3)
        # volatilidade do dia: desvio dos retornos M1 ate 17:55 (para o passeio aleatorio de comparacao)
        r1 = np.diff(D.C[:, :EXIT + 1], axis=1)
        sd1 = np.nanstd(r1, axis=1)
        for lab, lo, hi in (("pequeno", 0, qs[0]), ("medio", qs[0], qs[1]), ("grande", qs[1], np.inf), ("todos", 0, np.inf)):
            for dirn, sgn in (("gap de ALTA", 1), ("gap de BAIXA", -1)):
                m = okg & (gp >= lo) & (gp < hi) & (np.sign(g) == sgn)
                idx = np.nonzero(m)[0]
                if len(idx) < 20: continue
                fill_day = []; fill_1h = []; sim_day = []; sim_1h = []
                for i in idx:
                    lvl = pc[i]
                    path_h = D.H[i, :EXIT + 1]; path_l = D.L[i, :EXIT + 1]
                    if sgn > 0:            # gap de alta: preenche se a minima chegar ao fechamento anterior
                        hit = np.nanmin(path_l) <= lvl; hit1 = np.nanmin(path_l[:60]) <= lvl
                    else:
                        hit = np.nanmax(path_h) >= lvl; hit1 = np.nanmax(path_h[:60]) >= lvl
                    fill_day.append(hit); fill_1h.append(hit1)
                    # passeio aleatorio de mesma volatilidade, partindo da abertura, 200 simulacoes
                    steps = rng.normal(0, sd1[i], (200, EXIT))
                    paths = D.o0[i] + np.cumsum(steps, axis=1)
                    if sgn > 0:
                        sim_day.append((paths.min(axis=1) <= lvl).mean()); sim_1h.append((paths[:, :60].min(axis=1) <= lvl).mean())
                    else:
                        sim_day.append((paths.max(axis=1) >= lvl).mean()); sim_1h.append((paths[:, :60].max(axis=1) >= lvl).mean())
                rows.append(dict(sym=name, gap=lab, direcao=dirn, n=len(idx), pct_fecha_no_dia=100 * np.mean(fill_day), pct_passeio_aleatorio_dia=100 * np.mean(sim_day),
                                 pct_fecha_1h=100 * np.mean(fill_1h), pct_passeio_aleatorio_1h=100 * np.mean(sim_1h), gap_mediano=float(np.median(gp[idx]))))
        G = pd.DataFrame(rows)
        G.to_csv(os.path.join(a.out, f"{sym}_gap_fill.csv"), index=False, encoding="utf-8")
        print(f"\n=== {name}: GAP (sem rolagem): probabilidade de voltar ao fechamento anterior vs passeio aleatorio de mesma volatilidade")
        print(G.round(1).to_string(index=False))
        # ---------- (3) volatilidade
        rng_day = D.rng_day
        prev = np.full(nd, np.nan); prev5 = np.full(nd, np.nan)
        okidx = np.nonzero(D.ok)[0]
        for k_, i in enumerate(okidx):
            if k_ >= 1: prev[i] = rng_day[okidx[k_ - 1]]
            if k_ >= 5: prev5[i] = np.mean(rng_day[okidx[k_ - 5:k_]])
        m = D.ok & np.isfinite(prev) & np.isfinite(prev5)
        r_prev = stats.spearmanr(rng_day[m], prev[m]).correlation; r_p5 = stats.spearmanr(rng_day[m], prev5[m]).correlation
        q = np.nanpercentile(prev5[m], [33.3, 66.7])
        terc = np.digitize(prev5, q)
        print(f"{name} VOLATILIDADE: correlacao de postos amplitude(dia) x amplitude(dia anterior) = {r_prev:.2f}; x media 5 dias anteriores = {r_p5:.2f}")
        print("   amplitude media do dia por tercil da media dos 5 dias anteriores:", {int(k): round(float(np.nanmean(rng_day[m & (terc == k)])), 1) for k in (0, 1, 2)})
    R = pd.DataFrame(allrows)
    R["q_d"] = bh(R["p_d"].to_numpy())
    R["A"] = (R.q_d <= 0.05) & (R.liq_d > 0) & (R.liq_v > 0) & (R.t_v >= 1.65)
    R["B"] = (R.t_d >= 3) & (R.liq_v > 0) & (R.t_v >= 1.65)
    R.to_csv(os.path.join(a.out, "sequencias_m5.csv"), index=False, encoding="utf-8")
    print(f"\nSEQUENCIAS M5: hipoteses {len(R)}; FAIXA A {int(R.A.sum())}; FAIXA B {int(R.B.sum())}")
    print(R.sort_values("t_d", ascending=False).head(8)[["sym", "regra", "direcao", "horizonte", "n_d", "liq_d", "t_d", "n_v", "liq_v", "t_v", "q_d"]].round(3).to_string(index=False))
    print("corr(liq descoberta, liq validacao):", round(R[["liq_d", "liq_v"]].corr().iloc[0, 1], 3))


if __name__ == "__main__":
    main()
