#!/usr/bin/env python3
"""MBA_B3 - "ESPERA ALVO" SEM STOP por varios dias: entra no horario, espera o alvo +k por ate D pregoes seguintes (alem do resto do dia de entrada).

  python tools/mba/mba_b3_wait.py --cache <cache> --sym WINSN --out docs/relatorios/mba/b3/wait

Definicao: entrada na abertura do minuto s (grade de 30 min, 09:00..17:30); janela = ate o ultimo negocio do D-esimo pregao seguinte.
  alvo +k a favor (COMPRA/VENDA). Sem stop: se o alvo nao sai ate o fim da janela, fecha a mercado no ultimo preco (mark-to-market).
  JANELAS QUE CONTEM ROLAGEM DE CONTRATO SAO DESCARTADAS (o salto da serie continua nao e movimento de mercado), assim como janelas com
  dia sem dados utilizaveis. Preco da serie sem ajuste, "por liquidez".
  Risco sem stop: MAE = pior excursao contra a posicao ate o alvo (ou ate o fim da janela se nao saiu), em pontos e em R$ por contrato
  (WIN R$0.20/ponto; WDO R$10/ponto de 1.0). Resultado liquido = (+k se alvo, senao mark-to-market) - custo base.
  Controle de deriva: a serie do WIN subiu ~60% no periodo (COMPRA favorecida, VENDA desfavorecida): comparar lados e janelas.
"""
import argparse, os, sys
import numpy as np, pandas as pd
sys.path.insert(0, os.path.dirname(__file__))
from mba_b3_slots import CFG, hhmm, wilson, tstats
import warnings
warnings.filterwarnings("ignore")
sys.stdout.reconfigure(encoding="utf-8")
BRL = {"WINSN": 0.2, "WDOSN": 10.0}
KS = {"WINSN": [100, 200, 300, 500, 1000], "WDOSN": [2, 3, 5, 10]}


def windows(O, H, L, C, ok, roll, gapday, nobars, last, ks, cost, Ds, slots):
    nd = O.shape[0]
    recs = {}
    for D in Ds:
        for i in range(nd - D):
            if not ok[i]: continue
            win = range(i + 1, i + D + 1)
            if any(roll[j] or nobars[j] or gapday[j] for j in win): continue
            Hn = np.concatenate([H[j, :last[j] + 1] for j in win]); Ln = np.concatenate([L[j, :last[j] + 1] for j in win])
            cn = C[i + D, last[i + D]]
            for s in slots:
                o = O[i, s]
                if not np.isfinite(o): continue
                Hs = np.concatenate([H[i, s:last[i] + 1], Hn]); Ls = np.concatenate([L[i, s:last[i] + 1], Ln])
                U = np.fmax.accumulate(Hs) - o; Dn = o - np.fmin.accumulate(Ls)          # fmax/fmin ignoram minutos sem dado (dia que abriu tarde)
                for side, (F, A, end) in enumerate(((U, Dn, cn - o), (Dn, U, o - cn))):
                    for k in ks:
                        idx = np.searchsorted(F, k, side="left")
                        hit = idx < len(F)
                        mae = A[idx] if hit else A[-1]
                        res = (k if hit else end) - cost
                        recs.setdefault((D, s, side, k), []).append((i, hit, (idx + 1) if hit else np.nan, mae, res, A[-1]))
    return recs


def shuffled(z, rng):
    """Embaralha a ordem dos dias (blocos = gap overnight + trajetoria do dia). Preserva a estrutura intradia e destroi a dependencia entre dias."""
    O, H, L, C = z["O"], z["H"], z["L"], z["C"]
    ok, roll, last, first = z["ok"], z["roll"], z["last"], z["first"]
    nd = O.shape[0]
    good = np.nonzero(ok & (last >= 0))[0]
    gap = np.where(roll, 0.0, np.nan_to_num(z["gap"]))                 # gap de rolagem removido (artefato)
    perm = rng.permutation(good)
    O2 = np.full_like(O, np.nan); H2 = np.full_like(H, np.nan); L2 = np.full_like(L, np.nan); C2 = np.full_like(C, np.nan)
    ok2 = np.zeros(nd, bool); last2 = np.full(nd, -1); price = 150000.0 if O.max() > 1000 else 5000.0
    for j, src in enumerate(perm):
        o0 = O[src, first[src]]
        off = price + gap[src] - o0
        for M, M2 in ((O, O2), (H, H2), (L, L2), (C, C2)):
            M2[j] = M[src] + off
        price = C2[j, last[src]]
        ok2[j] = True; last2[j] = last[src]
    return O2, H2, L2, C2, ok2, last2


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--cache", required=True); ap.add_argument("--sym", required=True); ap.add_argument("--out", required=True)
    ap.add_argument("--placebo-shuffle", type=int, default=0)
    a = ap.parse_args()
    os.makedirs(a.out, exist_ok=True)
    z = np.load(os.path.join(a.cache, f"mat_{a.sym}.npz"))
    O, H, L, C = z["O"], z["H"], z["L"], z["C"]
    ok, roll, split, gapday, nobars, last = z["ok"], z["roll"], z["split"], z["gapday"], z["nobars"], z["last"]
    cfg = CFG[a.sym]; cost = cfg["costs"][1]; ks = KS[a.sym]; brl = BRL[a.sym]
    slots = list(range(0, 511, 30))
    Ds = [1, 2, 5]
    rows = []
    recs = windows(O, H, L, C, ok, roll, gapday, nobars, last, ks, cost, Ds, slots)
    if a.placebo_shuffle:
        rng = np.random.default_rng(31)
        nd0 = O.shape[0]
        sl2 = list(range(0, 511, 60))
        def summ(recs_):
            out = {}
            for (D, s, side, k), v in recs_.items():
                out.setdefault((D, side, k), []).extend([r[4] for r in v])
            return {key: np.mean(val) for key, val in out.items()}
        real = summ(windows(O, H, L, C, ok, roll, gapday, nobars, last, ks, cost, Ds, sl2))
        acc = {}
        for it in range(a.placebo_shuffle):
            O2, H2, L2, C2, ok2, last2 = shuffled(z, rng)
            r2 = summ(windows(O2, H2, L2, C2, ok2, np.zeros(nd0, bool), np.zeros(nd0, bool), ~ok2, last2, ks, cost, Ds, sl2))
            for key, val in r2.items(): acc.setdefault(key, []).append(val)
        print(f"PLACEBO (ordem dos dias embaralhada, {a.placebo_shuffle}x) - resultado liquido medio por trade, REAL vs PLACEBO(media, desvio):")
        for key in sorted(real):
            if key[0] in (1, 5) and key[2] in (ks[1], ks[3]):
                v = np.array(acc[key])
                print(f"  espera {key[0]}d {'COMPRA' if key[1]==0 else 'VENDA '} alvo {key[2]}: real {real[key]:8.1f} | placebo {v.mean():8.1f} +- {v.std():6.1f}  (z={(real[key]-v.mean())/max(v.std(),1e-9):5.1f})")
        return
    for (D, s, side, k), v in recs.items():
        arr = np.array(v, float)
        di = arr[:, 0].astype(int)
        for per, mk in (("todos", np.ones(len(di), bool)), ("descoberta", split[di] == 0), ("validacao", split[di] == 1)):
            n = int(mk.sum())
            if n < 20: continue
            hit = arr[mk, 1].astype(bool)
            lo, hi = wilson(int(hit.sum()), n)
            t, = [np.nan]
            res = arr[mk, 4]
            tt = res.mean() / (res.std(ddof=1) / np.sqrt(n)) if n > 1 and res.std() > 0 else np.nan
            rows.append(dict(sym=cfg["name"], dias_de_espera=D, entrada=hhmm(s), lado="COMPRA" if side == 0 else "VENDA", alvo=k, periodo=per, n=n,
                             pct_alvo=100 * hit.mean(), pct_min95=100 * lo, pct_max95=100 * hi,
                             barras_ate_alvo_mediana=float(np.nanmedian(arr[mk, 2])) if hit.any() else np.nan,
                             mae_mediana=float(np.median(arr[mk, 3])), mae_p90=float(np.percentile(arr[mk, 3], 90)), mae_p99=float(np.percentile(arr[mk, 3], 99)), mae_max=float(arr[mk, 3].max()),
                             mae_p90_brl=float(np.percentile(arr[mk, 3], 90)) * brl, mae_max_brl=float(arr[mk, 3].max()) * brl,
                             res_liq_medio=float(res.mean()), t=float(tt), res_liq_medio_brl=float(res.mean()) * brl,
                             pct_sem_alvo=100 * (1 - hit.mean()), perda_media_sem_alvo=float(np.mean(res[~hit])) if (~hit).any() else np.nan,
                             pior_resultado=float(res.min()), pior_resultado_brl=float(res.min()) * brl))
    R = pd.DataFrame(rows)
    R.to_csv(os.path.join(a.out, f"{a.sym}_espera_alvo.csv"), index=False, encoding="utf-8")
    pd.set_option("display.width", 250); pd.set_option("display.max_columns", 40)
    print(f"{cfg['name']}: custo base {cost}; linhas {len(R)}; janelas com rolagem descartadas")
    kmid = ks[2]
    for D in Ds:
        t = R[(R.dias_de_espera == D) & (R.alvo == kmid) & (R.periodo == "todos")]
        g = t.groupby("lado").agg(n=("n", "mean"), pct_alvo=("pct_alvo", "mean"), res_liq=("res_liq_medio", "mean"), mae_p90=("mae_p90", "mean"), mae_max=("mae_max", "max"), pior=("pior_resultado", "min")).round(1)
        print(f"\nespera {D} pregao(oes), alvo {kmid} (media sobre as entradas da grade de 30 min):")
        print(g.to_string())
    # estabilidade: resultado liquido medio por periodo
    for D in Ds:
        for k in (ks[1], ks[3]):
            t = R[(R.dias_de_espera == D) & (R.alvo == k)]
            g = t.groupby(["lado", "periodo"])["res_liq_medio"].mean().round(1).unstack()
            print(f"D={D} alvo {k}: resultado liquido medio por periodo\n{g.to_string()}")


if __name__ == "__main__":
    main()
