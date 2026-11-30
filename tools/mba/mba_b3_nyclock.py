#!/usr/bin/env python3
"""MBA_B3 - varredura alinhada ao RELOGIO DE NOVA YORK (minutos desde a abertura do pregao de NY, 09:30 ET).

  python tools/mba/mba_b3_nyclock.py --cache <cache> --sym WINSN --out docs/relatorios/mba/b3/nyclock

Por que: o horario de Brasilia nao muda, mas Nova York muda. Com horario de verao nos EUA a abertura de NY cai as 10:30 BRT; sem ele, as 11:30 BRT.
Uma varredura no relogio de Brasilia mistura os dois regimes e pode borrar efeitos ligados a NY (dados dos EUA 08:30 ET, abertura 09:30 ET).
Aqui cada dia e deslocado para que x = 0 seja a abertura de NY (regra do horario de verao dos EUA: 2o domingo de marco a 1o domingo de novembro).
Entradas: x de -60 a +300 min (08:30 ET a 14:30 ET), saida a mercado em x = +330 (15:00 ET: 16:00 BRT no verao dos EUA, 17:00 BRT no resto; sempre antes de 17:55 BRT).
Mesmas regras de mba_b3_windows.py (janelas 15/30 min, familia ALVO sem stop e familia HORIZONTE, excesso vs demais janelas do dia, descoberta 60% / validacao 40%,
Faixa A com FDR e Faixa B exploratoria, placebo embaralhando janelas no dia). Resultado liquido = custo base (WIN 10 pts / WDO 1.0).
"""
import argparse, os, sys
import numpy as np, pandas as pd
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from mba_b3_slots import CFG, HZ, wilson
from mba_b3_windows import agg, tiers
import warnings
warnings.filterwarnings("ignore")
sys.stdout.reconfigure(encoding="utf-8")

NW = 630            # largura da grade deslocada: x = -150 .. +479 minutos
X0 = 150            # coluna de x=0
ENT_LO, ENT_HI = 90, 450
EXIT_COL = 480      # x = +330


def us_dst(d):
    y = d.year
    mar = pd.Timestamp(y, 3, 1); start = mar + pd.Timedelta(days=(6 - mar.dayofweek) % 7 + 7)
    nov = pd.Timestamp(y, 11, 1); end = nov + pd.Timedelta(days=(6 - nov.dayofweek) % 7)
    return start <= d < end


def shifted(z):
    days = pd.to_datetime(z["days"].astype(str), format="%Y%m%d")
    dst = np.array([us_dst(d) for d in days])
    out = {}
    for k in ("O", "H", "L", "C", "V"):
        M = z[k]; S = np.full((M.shape[0], NW), np.nan)
        for i in range(M.shape[0]):
            sh = 60 if dst[i] else 0                       # DST: abertura de NY em 10:30 BRT = coluna 90 -> x=0 em X0=150 => desloca +60
            S[i, sh:sh + M.shape[1]] = M[i]
        out[k] = S
    return out, dst


def scan(O, H, L, C, ok, ks, cost):
    nd = O.shape[0]; ns = ENT_HI - ENT_LO + 1; nk = len(ks)
    res = np.full((2, nk, ns, nd), np.nan, np.float32); hit = np.zeros((2, nk, ns, nd), bool)
    hz = np.full((len(HZ), ns, nd), np.nan, np.float32)
    for si, s in enumerate(range(ENT_LO, ENT_HI + 1)):
        o = O[:, s]
        v = ok & np.isfinite(o) & np.isfinite(C[:, EXIT_COL])
        Hs, Ls = H[:, s:EXIT_COL + 1], L[:, s:EXIT_COL + 1]
        U = np.fmax.accumulate(Hs, axis=1) - o[:, None]; D = o[:, None] - np.fmin.accumulate(Ls, axis=1)
        e = C[:, EXIT_COL] - o
        for hi, h in enumerate(HZ):
            if s + h - 1 <= EXIT_COL:
                hz[hi, si] = np.where(v, C[:, s + h - 1] - o, np.nan)
        for side, (F, end) in enumerate(((U, e), (D, -e))):
            for ki, k in enumerate(ks):
                reach = F >= k
                any_ = reach.any(axis=1)
                hit[side, ki, si] = any_ & v
                res[side, ki, si] = np.where(v, np.where(any_, k, end), np.nan)
    return res, hit, hz


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--cache", required=True); ap.add_argument("--sym", required=True); ap.add_argument("--out", required=True)
    ap.add_argument("--placebo", type=int, default=40)
    a = ap.parse_args()
    os.makedirs(a.out, exist_ok=True)
    z = np.load(os.path.join(a.cache, f"mat_{a.sym}.npz"))
    cfg = CFG[a.sym]; ks = cfg["ks"]; cost = cfg["costs"][1]
    M, dst = shifted(z)
    ok, split = z["ok"], z["split"]
    res, hit, hz = scan(M["O"], M["H"], M["L"], M["C"], ok, ks, cost)
    print(f"{cfg['name']} (relogio de NY): dias {int(ok.sum())}; regime EUA com horario de verao {int((ok & dst).sum())} dias, sem {int((ok & ~dst).sum())} dias; entradas x = -60..+300")
    rows = []
    rng = np.random.default_rng(404)
    for width in (15, 30):
        nw = (ENT_HI - ENT_LO + 1 + width - 1) // width
        names = [f"x={ENT_LO - X0 + w * width:+d}..{min(ENT_HI - X0, ENT_LO - X0 + w * width + width - 1):+d}" for w in range(nw)]
        Rw = agg(res, width); A, B, q, Mt = tiers(Rw, cost, split)
        vw = np.isfinite(Rw[0, 0]); plA = []; plB = []
        for it in range(a.placebo):
            Rp = Rw.copy()
            for d in range(Rw.shape[3]):
                vs = np.nonzero(vw[:, d])[0]
                if len(vs) > 1: Rp[:, :, vs, d] = Rw[:, :, rng.permutation(vs), d]
            Ap, Bp, _, _ = tiers(Rp, cost, split); plA.append(int(Ap.sum())); plB.append(int(Bp.sum()))
        print(f"  [alvo, janela {width}] hipoteses {A.size}: A {int(A.sum())} | B {int(B.sum())} || placebo A {np.mean(plA):.2f}/{np.max(plA)} B {np.mean(plB):.2f}/{np.max(plB)}")
        Hh = agg(hz, width); Rh = np.stack([Hh, -Hh]); A2, B2, q2, M2 = tiers(Rh, cost, split)
        vw2 = np.isfinite(Rh[0, 0]); pl2A = []; pl2B = []
        for it in range(a.placebo):
            Rp = Rh.copy()
            for d in range(Rh.shape[3]):
                vs = np.nonzero(vw2[:, d])[0]
                if len(vs) > 1: Rp[:, :, vs, d] = Rh[:, :, rng.permutation(vs), d]
            Ap, Bp, _, _ = tiers(Rp, cost, split); pl2A.append(int(Ap.sum())); pl2B.append(int(Bp.sum()))
        print(f"  [horizonte, janela {width}] hipoteses {int(np.isfinite(q2).sum())}: A {int(A2.sum())} | B {int(B2.sum())} || placebo A {np.mean(pl2A):.2f}/{np.max(pl2A)} B {np.mean(pl2B):.2f}/{np.max(pl2B)}")
        for fam, Mx, qx, Ax, Bx, params in (("alvo", Mt, q, A, B, ks), ("horizonte", M2, q2, A2, B2, HZ)):
            for side in range(2):
                for pi, par in enumerate(params):
                    for w in range(nw):
                        if Mx["n_d"][side, pi, w] < 30: continue
                        rows.append(dict(sym=cfg["name"], familia=fam, janela_min=width, lado="COMPRA" if side == 0 else "VENDA", parametro=par, janela_ny=names[w],
                                         liq_d=Mx["mean_d"][side, pi, w], t_d=Mx["t_d"][side, pi, w], q_d=qx[side, pi, w], exc_d=Mx["exc_d"][side, pi, w], t_exc_d=Mx["t_exc_d"][side, pi, w],
                                         liq_v=Mx["mean_v"][side, pi, w], t_v=Mx["t_v"][side, pi, w], exc_v=Mx["exc_v"][side, pi, w], faixa_a=bool(Ax[side, pi, w]), faixa_b=bool(Bx[side, pi, w])))
    df = pd.DataFrame(rows)
    df.to_csv(os.path.join(a.out, f"{a.sym}_nyclock_completo.csv"), index=False, encoding="utf-8")
    top = df.sort_values("t_exc_d", ascending=False).head(10)
    print("  10 maiores t de excesso na descoberta e a validacao:")
    print(top[["familia", "janela_min", "lado", "parametro", "janela_ny", "liq_d", "t_exc_d", "liq_v", "t_v", "q_d"]].round(3).to_string(index=False))
    for fam, g in df.groupby(["familia", "janela_min"]):
        c = g[["exc_d", "exc_v"]].corr().iloc[0, 1]
        print(f"  corr(excesso desc, excesso val) {fam}: {c:+.3f}")
    # perfil de atividade pelo relogio de NY (amplitude M1 media por janela de 30 min)
    rng1 = np.where(ok[:, None], M["H"] - M["L"], np.nan)
    pr = []
    for x0 in range(-150, 330, 30):
        c0 = x0 + X0
        pr.append(dict(janela_ny=f"x={x0:+d}..{x0 + 29:+d}", amplitude_M1_verao_EUA=float(np.nanmean(rng1[ok & dst][:, c0:c0 + 30])), amplitude_M1_sem_verao_EUA=float(np.nanmean(rng1[ok & ~dst][:, c0:c0 + 30]))))
    P = pd.DataFrame(pr); P.to_csv(os.path.join(a.out, f"{a.sym}_nyclock_perfil.csv"), index=False, encoding="utf-8")
    print("  amplitude media M1 por janela de 30 min do relogio de NY (x = minutos desde 09:30 ET):")
    print(P.round(2).to_string(index=False))


if __name__ == "__main__":
    main()
