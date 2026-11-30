#!/usr/bin/env python3
"""MBA_B3 - varredura por JANELAS de entrada (15 e 30 min): menos hipoteses e mais poder que o minuto exato.

  python tools/mba/mba_b3_windows.py --cache <cache> --sym WINSN --out docs/relatorios/mba/b3/windows

Para cada dia, o resultado de uma janela = media dos resultados das entradas em cada minuto da janela (entrada "em qualquer minuto da janela").
Duas familias: (1) ALVO ou saida 17:55 sem stop (alvo k) e (2) retorno em horizonte fixo. Mesmas regras do mba_b3_slots.py
(excesso vs demais janelas do dia, descoberta 60% / validacao 40%, FDR, FAIXA A confirmada / FAIXA B exploratoria, placebo e controle positivo).
"""
import argparse, os, sys
import numpy as np, pandas as pd
sys.path.insert(0, os.path.dirname(__file__))
from mba_b3_slots import compute, tstats, bh, evaluate, HZ, CFG, hhmm, wilson

sys.stdout.reconfigure(encoding="utf-8")
import warnings
warnings.filterwarnings("ignore")


def agg(arr, width):
    ns = arr.shape[-2]
    return np.stack([np.nanmean(arr[..., w:w + width, :], axis=-2) for w in range(0, ns, width)], axis=-2)


def tiers(R, cost, split):
    """R [lado,k,win,dia] bruto. Retorna A, B (bool), q, metricas."""
    E = evaluate(R, cost, split, None)
    nd_, mean_d, _, t_d, p_d = E["d"]["net"]; _, mx, _, tx, _ = E["d"]["exc"]
    nv, mean_v, _, t_v, _ = E["v"]["net"]; _, mxv, _, _, _ = E["v"]["exc"]
    q = bh(p_d.reshape(-1)).reshape(p_d.shape)
    A = (q <= 0.05) & (mean_d > 0) & (tx >= 2) & (mx > 0) & (mean_v > 0) & (t_v >= 1.65) & (mxv > 0)
    B = (mean_d > 0) & (tx >= 3) & (mx > 0) & (mean_v > 0) & (t_v >= 1.65) & (mxv > 0)
    return A, B, q, dict(n_d=nd_, mean_d=mean_d, t_d=t_d, exc_d=mx, t_exc_d=tx, n_v=nv, mean_v=mean_v, t_v=t_v, exc_v=mxv)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--cache", required=True); ap.add_argument("--sym", required=True); ap.add_argument("--out", required=True)
    ap.add_argument("--placebo", type=int, default=40)
    a = ap.parse_args()
    os.makedirs(a.out, exist_ok=True)
    S = compute(a.cache, a.sym)
    cfg, ks, ns = S["cfg"], S["ks"], S["ns"]
    split, valid = S["z"]["split"], S["valid"]
    cost = cfg["costs"][1]
    print(f"{cfg['name']}  custo base {cost}  dias utilizaveis desc/val: {int((S['z']['ok'] & (split == 0)).sum())}/{int((S['z']['ok'] & (split == 1)).sum())}")
    allrows = []
    for width in (15, 30):
        nw = (ns + width - 1) // width
        names = [f"{hhmm(w * width)}-{hhmm(min(ns - 1, w * width + width - 1))}" for w in range(nw)]
        # --- familia 1: alvo
        Rw = agg(S["res"], width)                                       # [lado,k,win,dia]
        Hw = agg(S["hit"].astype(float), width)
        A, B, q, M = tiers(Rw, cost, split)
        rng = np.random.default_rng(99 + width)
        plA, plB = [], []
        vw = np.isfinite(Rw[0, 0])                                      # [win,dia]
        for it in range(a.placebo):
            Rp = Rw.copy()
            for d in range(Rw.shape[3]):
                vs = np.nonzero(vw[:, d])[0]
                if len(vs) > 1:
                    Rp[:, :, vs, d] = Rw[:, :, rng.permutation(vs), d]
            Ap, Bp, _, _ = tiers(Rp, cost, split)
            plA.append(int(Ap.sum())); plB.append(int(Bp.sum()))
        print(f"  [alvo, janela {width} min] hipoteses {A.size}: FAIXA A {int(A.sum())} | FAIXA B {int(B.sum())} || placebo A media {np.mean(plA):.2f} max {np.max(plA)} | B media {np.mean(plB):.2f} max {np.max(plB)}")
        for side in range(2):
            for ki, k in enumerate(ks):
                for w in range(nw):
                    if M["n_d"][side, ki, w] < 30: continue
                    allrows.append(dict(sym=cfg["name"], familia="alvo", janela_min=width, lado="COMPRA" if side == 0 else "VENDA", parametro=k, janela=names[w],
                                        liq_d=M["mean_d"][side, ki, w], t_d=M["t_d"][side, ki, w], q_d=q[side, ki, w], exc_d=M["exc_d"][side, ki, w], t_exc_d=M["t_exc_d"][side, ki, w],
                                        liq_v=M["mean_v"][side, ki, w], t_v=M["t_v"][side, ki, w], exc_v=M["exc_v"][side, ki, w],
                                        pct_alvo_d=100 * np.nanmean(np.where(split == 0, Hw[side, ki, w], np.nan)), pct_alvo_v=100 * np.nanmean(np.where(split == 1, Hw[side, ki, w], np.nan)),
                                        faixa_a=bool(A[side, ki, w]), faixa_b=bool(B[side, ki, w])))
        # --- familia 2: horizonte
        X = agg(S["hz"], width)                                          # [h,win,dia] retorno da compra
        Rh = np.stack([X, -X])[:, :, :, :]                               # [lado,h,win,dia]
        A2, B2, q2, M2 = tiers(Rh, cost, split)
        pl2A, pl2B = [], []
        vw2 = np.isfinite(Rh[0, 0])
        for it in range(a.placebo):
            Rp = Rh.copy()
            for d in range(Rh.shape[3]):
                vs = np.nonzero(vw2[:, d])[0]
                if len(vs) > 1:
                    Rp[:, :, vs, d] = Rh[:, :, rng.permutation(vs), d]
            Ap, Bp, _, _ = tiers(Rp, cost, split)
            pl2A.append(int(Ap.sum())); pl2B.append(int(Bp.sum()))
        print(f"  [horizonte, janela {width} min] hipoteses {int(np.isfinite(q2).sum())}: FAIXA A {int(A2.sum())} | FAIXA B {int(B2.sum())} || placebo A media {np.mean(pl2A):.2f} max {np.max(pl2A)} | B media {np.mean(pl2B):.2f} max {np.max(pl2B)}")
        for side in range(2):
            for hi, h in enumerate(HZ):
                for w in range(nw):
                    if M2["n_d"][side, hi, w] < 30: continue
                    allrows.append(dict(sym=cfg["name"], familia="horizonte", janela_min=width, lado="COMPRA" if side == 0 else "VENDA", parametro=h, janela=names[w],
                                        liq_d=M2["mean_d"][side, hi, w], t_d=M2["t_d"][side, hi, w], q_d=q2[side, hi, w], exc_d=M2["exc_d"][side, hi, w], t_exc_d=M2["t_exc_d"][side, hi, w],
                                        liq_v=M2["mean_v"][side, hi, w], t_v=M2["t_v"][side, hi, w], exc_v=M2["exc_v"][side, hi, w], pct_alvo_d=np.nan, pct_alvo_v=np.nan,
                                        faixa_a=bool(A2[side, hi, w]), faixa_b=bool(B2[side, hi, w])))
        # --- controle positivo (efeito injetado em 1 janela, familia horizonte 15 min)
        sd = np.nanstd(X[HZ.index(15)][:, split == 0])
        w0 = (120 // width)
        for eff in (0.10, 0.15, 0.20, 0.30):
            Xi = X.copy()
            Xi[HZ.index(15), w0] = Xi[HZ.index(15), w0] + eff * sd + cost
            Ai, Bi, _, _ = tiers(np.stack([Xi, -Xi]), cost, split)
            print(f"    controle positivo (janela {width}): +{eff:.2f} dp ({eff * sd:.1f} pts) -> A {bool(Ai[0, HZ.index(15), w0])} B {bool(Bi[0, HZ.index(15), w0])}")
    df = pd.DataFrame(allrows)
    df.to_csv(os.path.join(a.out, f"{a.sym}_janelas_completo.csv"), index=False, encoding="utf-8")
    top = df[(df.faixa_a | df.faixa_b)].sort_values("t_exc_d", ascending=False)
    top.to_csv(os.path.join(a.out, f"{a.sym}_janelas_candidatos.csv"), index=False, encoding="utf-8")
    print("candidatos A/B:", len(top))
    if len(top):
        print(top.head(20).round(3).to_string())


if __name__ == "__main__":
    main()
