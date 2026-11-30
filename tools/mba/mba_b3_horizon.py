#!/usr/bin/env python3
"""MBA_B3 - retorno em horizonte fixo por horario exato (compra = +r, venda = -r), com FDR, validacao, placebo e CONTROLE POSITIVO.

  python tools/mba/mba_b3_horizon.py --cache <cache> --sym WINSN --out docs/relatorios/mba/b3/slots

Hipoteses: horizonte x lado x horario de entrada (9 x 2 x ~500). Mesmas regras de aprovacao do mba_b3_slots.py (excesso vs outros horarios do dia).
CONTROLE POSITIVO: injeta em UM horario de entrada um efeito artificial (media +0.10 desvios-padrao do retorno, em todos os dias) e
verifica se o pipeline o aprova: mostra o poder do teste (se nao detectasse, "zero aprovados" nao significaria nada).
"""
import argparse, os, sys
import numpy as np, pandas as pd
sys.path.insert(0, os.path.dirname(__file__))
from mba_b3_slots import compute, tstats, bh, HZ, CFG, hhmm

sys.stdout.reconfigure(encoding="utf-8")


def pipeline(X, cost, split):
    """X [h, slot, dia] retorno bruto da COMPRA. Devolve aprovados [lado,h,slot] e metricas."""
    out = {}
    for side, sg in ((0, 1.0), (1, -1.0)):
        Y = sg * X
        cnt = np.sum(np.isfinite(Y), axis=1, keepdims=True); tot = np.nansum(Y, axis=1, keepdims=True)
        other = (tot - np.where(np.isfinite(Y), Y, 0)) / np.maximum(cnt - 1, 1)
        exc = Y - other
        d_net = tstats(Y - cost, split == 0); d_exc = tstats(exc, split == 0)
        v_net = tstats(Y - cost, split == 1); v_exc = tstats(exc, split == 1)
        out[side] = (d_net, d_exc, v_net, v_exc)
    # FDR sobre todas as hipoteses (lado, h, slot)
    p = np.stack([out[0][0][4], out[1][0][4]])
    q = bh(p.reshape(-1)).reshape(p.shape)
    ap = np.zeros(p.shape, bool); apb = np.zeros(p.shape, bool)
    for side in (0, 1):
        d_net, d_exc, v_net, v_exc = out[side]
        ap[side] = (q[side] <= 0.05) & (d_net[1] > 0) & (d_exc[3] >= 2) & (d_exc[1] > 0) & (v_net[1] > 0) & (v_net[3] >= 1.65) & (v_exc[1] > 0)
        # FAIXA B (candidato fraco, exploratorio): descoberta t_excesso>=3 e liquido>0; validacao liquido>0 com t>=1.65 e excesso>0. Sem FDR: o placebo mede o acaso.
        apb[side] = (d_net[1] > 0) & (d_exc[3] >= 3.0) & (d_exc[1] > 0) & (v_net[1] > 0) & (v_net[3] >= 1.65) & (v_exc[1] > 0)
    return ap, apb, q, out


def main():
    ap_ = argparse.ArgumentParser()
    ap_.add_argument("--cache", required=True); ap_.add_argument("--sym", required=True); ap_.add_argument("--out", required=True)
    ap_.add_argument("--placebo", type=int, default=30)
    a = ap_.parse_args()
    S = compute(a.cache, a.sym, with_targets=False)
    cfg = S["cfg"]; X = S["hz"]; split = S["z"]["split"]; valid = S["valid"]; ns = S["ns"]
    cost = cfg["costs"][1]
    ap, apb, q, out = pipeline(X, cost, split)
    print(f"{cfg['name']} horizontes: hipoteses {ap.size}; FAIXA A (FDR) reais = {int(ap.sum())}; FAIXA B (exploratoria) reais = {int(apb.sum())}  (custo {cost})")
    rows = []
    for side in (0, 1):
        d_net, d_exc, v_net, v_exc = out[side]
        for hi, h in enumerate(HZ):
            for s in range(ns):
                if d_net[0][hi, s] >= 30 and (q[side, hi, s] <= 0.5 or (d_net[1][hi, s] > 0 and d_net[3][hi, s] >= 2.5)):
                    rows.append(dict(sym=cfg["name"], lado="COMPRA" if side == 0 else "VENDA", horizonte_min=h, entrada=hhmm(s), n_d=int(d_net[0][hi, s]), n_v=int(v_net[0][hi, s]),
                                     liq_d=d_net[1][hi, s], t_d=d_net[3][hi, s], q=q[side, hi, s], exc_d=d_exc[1][hi, s], t_exc_d=d_exc[3][hi, s],
                                     liq_v=v_net[1][hi, s], t_v=v_net[3][hi, s], exc_v=v_exc[1][hi, s], aprovado=bool(ap[side, hi, s]), faixa_b=bool(apb[side, hi, s])))
    pd.DataFrame(rows, columns=["sym", "lado", "horizonte_min", "entrada", "n_d", "n_v", "liq_d", "t_d", "q", "exc_d", "t_exc_d", "liq_v", "t_v", "exc_v", "aprovado", "faixa_b"]).sort_values("t_d", ascending=False).to_csv(
        os.path.join(a.out, f"{a.sym}_horizonte_candidatos.csv"), index=False, encoding="utf-8")
    # placebo: embaralha os horarios dentro do dia
    rng = np.random.default_rng(777)
    res = []
    for it in range(a.placebo):
        Xp = X.copy()
        for d in range(X.shape[2]):
            vs = np.nonzero(valid[:, d])[0]
            if len(vs) > 1:
                perm = rng.permutation(vs)
                Xp[:, vs, d] = X[:, perm, d]
        r_ = pipeline(Xp, cost, split)
        res.append((int(r_[0].sum()), int(r_[1].sum())))
    ra = [x[0] for x in res]; rb = [x[1] for x in res]
    print(f"  placebo (embaralhar horarios no dia, {a.placebo}x): FAIXA A media {np.mean(ra):.2f} max {np.max(ra)} | FAIXA B media {np.mean(rb):.2f} max {np.max(rb)}")
    # controle positivo
    sd = np.nanstd(X[HZ.index(15)][:, split == 0])
    for eff in (0.10, 0.20, 0.25, 0.30, 0.40):
        Xi = X.copy()
        s0 = 120                                                                   # 11:00
        Xi[HZ.index(15), s0] = np.where(np.isfinite(Xi[HZ.index(15), s0]), Xi[HZ.index(15), s0] + eff * sd + cost, np.nan)
        api, apib = pipeline(Xi, cost, split)[:2]
        print(f"  controle positivo: efeito +{eff:.2f} dp ({eff * sd:.1f} pts liquidos) em COMPRA 11:00 h=15 -> FAIXA A detecta: {bool(api[0, HZ.index(15), s0])} | FAIXA B detecta: {bool(apib[0, HZ.index(15), s0])}")


if __name__ == "__main__":
    main()
