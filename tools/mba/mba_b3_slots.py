#!/usr/bin/env python3
"""MBA_B3 - varredura de TODOS os horarios exatos (HH:MM) do pregao, COMPRA e VENDA, sem stop.

  python tools/mba/mba_b3_slots.py --cache <cache> --sym WINSN --out docs/relatorios/mba/b3/slots

EXPERIMENTO (definicao formal)
  unidade   : (dia, minuto de entrada s, lado). Um dia contribui com 1 observacao por (s, lado, alvo): as observacoes de dias diferentes
              sao independentes; minutos vizinhos do MESMO dia sao altamente correlacionados (tratado pelo placebo e pela FDR).
  entrada   : preco de ABERTURA da barra M1 do minuto s (primeiro negocio do minuto). Estimativa de trajetoria, nao execucao comprovada.
  saida A   : alvo de +k pontos a favor (primeiro minuto cuja maxima/minima cruza o alvo) OU saida a mercado no fechamento da janela
              (17:55, fecha a barra 17:54). Sem stop. "alcancou" = o preco cruzou a distancia em algum instante da janela.
  saida B   : retorno em horizonte fixo (1,3,5,10,15,30,60,120,240 min), so se o horizonte cabe antes das 17:55.
  custo     : constante por operacao (ida e volta) em pontos: WIN 5/10/20 (1 tick = spread minimo; 2 ticks = base; ~spread medio dos ticks),
              WDO 0.5/1.0/1.5. Corretagem/emolumentos desconhecidos (nao incluidos). Cenario BASE = o do meio.
  MAE       : pior excursao contra a posicao ate o alvo ser tocado (inclui a barra do toque: conservador, a ordem intrabarra e desconhecida).
  descoberta: primeiros 60% dos dias utilizaveis; validacao: 40% finais (nunca usada para escolher).
  excesso   : resultado do horario menos a media dos demais horarios do MESMO dia/lado/alvo (remove a tendencia do dia/periodo).
  APROVADO  : (descoberta) media liquida > 0 com FDR Benjamini-Hochberg q<=0.05 sobre TODAS as hipoteses (horario x lado x alvo) E excesso>0 com t>=2;
              (validacao) media liquida > 0 com t>=1.65 E excesso > 0.  PLACEBO: embaralha os horarios dentro de cada dia (N vezes) e conta
              quantos "aprovados" o acaso produz com a mesma regra.
"""
import argparse, math, os, sys
import numpy as np
import pandas as pd
from scipy import stats

sys.stdout.reconfigure(encoding="utf-8")
T0, NCOL = 540, 570
EXIT_COL = 534                       # fecha a barra de 17:54 (preco das 17:55)
LAST_ENTRY = 510                     # 17:30
HZ = [1, 3, 5, 10, 15, 30, 60, 120, 240]
CFG = {"WINSN": dict(ks=[50, 100, 150, 200, 300, 400, 500, 750, 1000], costs=[5, 10, 20], unit=1.0, name="WIN$N"),
       "WDOSN": dict(ks=[1, 2, 3, 4, 5, 7.5, 10, 15], costs=[0.5, 1.0, 1.5], unit=1.0, name="WDO$N")}


def hhmm(col):
    m = T0 + col
    return f"{m // 60:02d}:{m % 60:02d}"


def wilson(k, n, z=1.96):
    if n == 0: return (np.nan, np.nan)
    p = k / n
    d = 1 + z * z / n
    c = (p + z * z / (2 * n)) / d
    h = z * math.sqrt(p * (1 - p) / n + z * z / (4 * n * n)) / d
    return (c - h, c + h)


def bh(p):
    """Benjamini-Hochberg: devolve q-values (so sobre p finitos; NaN permanece NaN)."""
    p = np.asarray(p, float)
    q = np.full_like(p, np.nan)
    fin = np.isfinite(p)
    pf = p[fin]
    n = len(pf)
    if n == 0:
        return q
    idx = np.argsort(pf)
    ranked = pf[idx] * n / (np.arange(n) + 1)
    ranked = np.minimum.accumulate(ranked[::-1])[::-1]
    qf = np.empty(n)
    qf[idx] = np.minimum(ranked, 1)
    q[fin] = qf
    return q


def compute(cache, sym, with_targets=True, ks=None):
    z = np.load(os.path.join(cache, f"mat_{sym}.npz"))
    O, H, L, C = z["O"], z["H"], z["L"], z["C"]
    ok, split = z["ok"], z["split"]
    cfg = CFG[sym]; ks = ks or cfg["ks"]
    nd = O.shape[0]; ns = LAST_ENTRY + 1
    nk = len(ks)
    # [lado(0 compra,1 venda), k, slot, dia]
    hit = np.zeros((2, nk, ns, nd), bool); thit = np.full((2, nk, ns, nd), np.nan, np.float32)
    mae = np.full((2, nk, ns, nd), np.nan, np.float32); res = np.full((2, nk, ns, nd), np.nan, np.float32)
    end = np.full((2, ns, nd), np.nan, np.float32)                 # resultado bruto ao fechar a janela (compra, venda)
    upm = np.full((ns, nd), np.nan, np.float32); dnm = np.full((ns, nd), np.nan, np.float32)  # excursoes maximas ate a saida
    hz = np.full((len(HZ), ns, nd), np.nan, np.float32)           # retorno bruto (compra) no horizonte
    valid = np.zeros((ns, nd), bool)
    for s in range(ns):
        o = O[:, s]
        v = ok & np.isfinite(o)
        valid[s] = v
        Hs, Ls = H[:, s:EXIT_COL + 1], L[:, s:EXIT_COL + 1]
        U = np.maximum.accumulate(Hs, axis=1) - o[:, None]
        D = o[:, None] - np.minimum.accumulate(Ls, axis=1)
        e = C[:, EXIT_COL] - o
        end[0, s] = np.where(v, e, np.nan); end[1, s] = np.where(v, -e, np.nan)
        upm[s] = np.where(v, U[:, -1], np.nan); dnm[s] = np.where(v, D[:, -1], np.nan)
        for hi, h in enumerate(HZ):
            if s + h - 1 <= EXIT_COL:
                hz[hi, s] = np.where(v, C[:, s + h - 1] - o, np.nan)
        if not with_targets:
            continue
        for side, (F, A) in enumerate(((U, D), (D, U))):
            for ki, k in enumerate(ks):
                reach = F >= k
                any_ = reach.any(axis=1)
                idx = reach.argmax(axis=1)
                r = np.arange(nd)
                hit[side, ki, s] = any_ & v
                thit[side, ki, s] = np.where(any_ & v, idx + 1, np.nan)
                mae[side, ki, s] = np.where(any_ & v, A[r, idx], np.nan)
                res[side, ki, s] = np.where(v, np.where(any_, k, end[side, s]), np.nan)
    return dict(z=z, hit=hit, thit=thit, mae=mae, res=res, end=end, upm=upm, dnm=dnm, hz=hz, valid=valid, ks=ks, cfg=cfg, ns=ns)


def tstats(x, mask):
    """x [..., dia]; mask [dia] -> n, mean, sd, t, p(unilateral mean>0)."""
    xs = np.where(mask, x, np.nan)
    n = np.sum(np.isfinite(xs), axis=-1)
    mean = np.nanmean(xs, axis=-1)
    sd = np.nanstd(xs, axis=-1, ddof=1)
    t = mean / (sd / np.sqrt(np.maximum(n, 1)))
    p = stats.t.sf(t, np.maximum(n - 1, 1))
    p = np.where(n >= 30, p, np.nan)
    return n, mean, sd, t, p


def evaluate(R, cost, split, valid, shuffle_rng=None):
    """R: resultado bruto [lado,k,slot,dia]. Devolve metricas de descoberta e validacao para o cenario de custo dado."""
    net = R - cost
    # excesso = resultado - media dos outros horarios do mesmo dia/lado/alvo
    cnt = np.sum(np.isfinite(R), axis=2, keepdims=True)
    tot = np.nansum(R, axis=2, keepdims=True)
    other_mean = (tot - np.where(np.isfinite(R), R, 0)) / np.maximum(cnt - 1, 1)
    exc = R - other_mean
    out = {}
    for name, sp in (("d", 0), ("v", 1)):
        m = (split == sp)
        out[name] = {"net": tstats(net, m), "exc": tstats(exc, m)}
    return out


def table(S, side, cost, ki):
    pass


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--cache", required=True)
    ap.add_argument("--sym", required=True)
    ap.add_argument("--out", required=True)
    ap.add_argument("--placebo", type=int, default=20)
    a = ap.parse_args()
    os.makedirs(a.out, exist_ok=True)
    S = compute(a.cache, a.sym)
    cfg, ks, ns = S["cfg"], S["ks"], S["ns"]
    split, valid = S["z"]["split"], S["valid"]
    days = S["z"]["days"]
    R = S["res"]
    print(f"{cfg['name']}: dias utilizaveis {int(S['z']['ok'].sum())} (descoberta {int((S['z']['ok'] & (split == 0)).sum())}, validacao {int((S['z']['ok'] & (split == 1)).sum())}); slots {ns}; hipoteses por cenario {2 * len(ks) * ns}")
    rows = []
    base_cost = cfg["costs"][1]
    summary = {}
    for ci, cost in enumerate(cfg["costs"]):
        E = evaluate(R, cost, split, valid)
        nd_, mean_d, sd_d, t_d, p_d = E["d"]["net"]
        nx_, mean_x, sd_x, t_x, p_x = E["d"]["exc"]
        nv, mean_v, sd_v, t_v, p_v = E["v"]["net"]
        _, mean_xv, _, t_xv, _ = E["v"]["exc"]
        q = bh(p_d.reshape(-1)).reshape(p_d.shape)
        passed = (q <= 0.05) & (mean_d > 0) & (t_x >= 2) & (mean_x > 0) & (mean_v > 0) & (t_v >= 1.65) & (mean_xv > 0)
        disc_only = (q <= 0.05) & (mean_d > 0) & (t_x >= 2)
        # placebo: embaralha os slots dentro de cada dia (so entre slots validos do dia)
        rng = np.random.default_rng(12345 + ci)
        pl_pass, pl_disc = [], []
        for it in range(a.placebo):
            Rp = R.copy()
            for d in range(R.shape[3]):
                vs = np.nonzero(valid[:, d])[0]
                if len(vs) > 1:
                    perm = rng.permutation(vs)
                    Rp[:, :, vs, d] = R[:, :, perm, d]
            Ep = evaluate(Rp, cost, split, valid)
            _, md, _, td, pd_ = Ep["d"]["net"]; _, mx, _, tx, _ = Ep["d"]["exc"]; _, mv, _, tv, _ = Ep["v"]["net"]; _, mxv, _, _, _ = Ep["v"]["exc"]
            qp = bh(pd_.reshape(-1)).reshape(pd_.shape)
            pl_pass.append(int(((qp <= 0.05) & (md > 0) & (tx >= 2) & (mx > 0) & (mv > 0) & (tv >= 1.65) & (mxv > 0)).sum()))
            pl_disc.append(int(((qp <= 0.05) & (md > 0) & (tx >= 2)).sum()))
        summary[cost] = dict(real_pass=int(passed.sum()), real_disc=int(disc_only.sum()), pl_pass_mean=float(np.mean(pl_pass)), pl_pass_max=int(np.max(pl_pass)),
                             pl_disc_mean=float(np.mean(pl_disc)), pl_disc_max=int(np.max(pl_disc)))
        print(f"  custo {cost}: aprovados reais {passed.sum()} (so descoberta {disc_only.sum()}) | placebo aprovados media {np.mean(pl_pass):.1f} max {np.max(pl_pass)} | placebo so-descoberta media {np.mean(pl_disc):.1f} max {np.max(pl_disc)}")
        if cost == base_cost:
            keep = (q <= 0.20) | passed | ((mean_d > 0) & (mean_v > 0) & (t_d >= 2.5) & (t_v >= 1.65))
            for side in range(2):
                for ki, k in enumerate(ks):
                    for s in range(ns):
                        if not (keep[side, ki, s]): continue
                        rows.append(dict(sym=cfg["name"], lado="COMPRA" if side == 0 else "VENDA", alvo=k, entrada=hhmm(s), n_d=int(nd_[side, ki, s]), n_v=int(nv[side, ki, s]),
                                         media_liq_d=mean_d[side, ki, s], t_d=t_d[side, ki, s], q_bh_d=q[side, ki, s], exc_d=mean_x[side, ki, s], t_exc_d=t_x[side, ki, s],
                                         media_liq_v=mean_v[side, ki, s], t_v=t_v[side, ki, s], exc_v=mean_xv[side, ki, s], aprovado=bool(passed[side, ki, s])))
            # tabela completa (todas as hipoteses, cenario base)
            full = []
            for side in range(2):
                for ki, k in enumerate(ks):
                    for s in range(ns):
                        h = S["hit"][side, ki, s]; v = valid[s]
                        for nm, sp in (("d", 0), ("v", 1)):
                            m = v & (split == sp)
                            n = int(m.sum()); kh = int((h & m).sum())
                            lo, hi = wilson(kh, n)
                            th = S["thit"][side, ki, s][m & h]; ma = S["mae"][side, ki, s][m & h]
                            full.append(dict(sym=cfg["name"], lado="COMPRA" if side == 0 else "VENDA", alvo=k, entrada=hhmm(s), periodo="descoberta" if sp == 0 else "validacao",
                                             n=n, alcancou=kh, pct_alcance=100 * kh / n if n else np.nan, pct_min95=100 * lo, pct_max95=100 * hi,
                                             min_ate_alvo_mediana=np.nanmedian(th) if len(th) else np.nan, mae_mediana=np.nanmedian(ma) if len(ma) else np.nan,
                                             mae_p90=np.nanpercentile(ma, 90) if len(ma) else np.nan,
                                             res_bruto_medio=np.nanmean(R[side, ki, s][m]), res_liq_medio=np.nanmean(R[side, ki, s][m]) - cost,
                                             perda_media_sem_alvo=np.nanmean(S["end"][side, s][m & ~h]) if (m & ~h).any() else np.nan,
                                             pior_dia=np.nanmin(R[side, ki, s][m]) if n else np.nan))
            pd.DataFrame(full).to_csv(os.path.join(a.out, f"{a.sym}_slots_alvo_completo.csv"), index=False, encoding="utf-8")
    cand = pd.DataFrame(rows, columns=["sym", "lado", "alvo", "entrada", "n_d", "n_v", "media_liq_d", "t_d", "q_bh_d", "exc_d", "t_exc_d", "media_liq_v", "t_v", "exc_v", "aprovado"])
    cand.sort_values(["aprovado", "t_v"], ascending=False).to_csv(os.path.join(a.out, f"{a.sym}_slots_candidatos.csv"), index=False, encoding="utf-8")
    pd.DataFrame(summary).T.to_csv(os.path.join(a.out, f"{a.sym}_slots_resumo_placebo.csv"), encoding="utf-8")
    # ---- horizonte fixo: retorno por horario (compra = +r, venda = -r), excesso vs outros horarios do dia
    hrows = []
    for hi, h in enumerate(HZ):
        X = S["hz"][hi]                                     # [slot, dia]  retorno bruto da compra
        cnt = np.sum(np.isfinite(X), axis=0, keepdims=True); tot = np.nansum(X, axis=0, keepdims=True)
        other = (tot - np.where(np.isfinite(X), X, 0)) / np.maximum(cnt - 1, 1)
        exc = X - other
        for side, sg in ((0, 1), (1, -1)):
            for nm, sp in (("d", 0), ("v", 1)):
                m = (split == sp)
                n, mean, sd, t, p = tstats(sg * X - cfg["costs"][1], m)
                n2, mx, sx, tx, px = tstats(sg * exc, m)
                for s in range(ns):
                    if n[s] >= 30:
                        hrows.append(dict(sym=cfg["name"], horizonte_min=h, lado="COMPRA" if side == 0 else "VENDA", entrada=hhmm(s), periodo=nm, n=int(n[s]),
                                          media_liq=mean[s], t=t[s], p=p[s], excesso=mx[s], t_exc=tx[s], pct_favoravel=float(np.mean((sg * X[s])[m & np.isfinite(X[s])] > 0))))
    H = pd.DataFrame(hrows)
    H.to_csv(os.path.join(a.out, f"{a.sym}_horizonte_completo.csv"), index=False, encoding="utf-8")
    print("tabela de horizontes:", len(H), "linhas")


if __name__ == "__main__":
    main()
