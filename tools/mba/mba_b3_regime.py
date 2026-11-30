#!/usr/bin/env python3
"""MBA_B3 - (a) forca bruta (custo ZERO) dos padroes de horario/janela, (b) alcance por REGIME de volatilidade, (c) fechamento 17:55-fim do pregao.

  python tools/mba/mba_b3_regime.py --cache <cache> --out docs/relatorios/mba/b3/regime

(a) mesma varredura de janelas (15/30 min, alvo e horizonte) com custo 0: mostra se existe efeito BRUTO antes de custo (limite superior do que um custo menor faria).
(b) regime = tercil da media de amplitude dos 5 pregoes anteriores (conhecido antes do pregao; tercis fixados na descoberta). Para cada janela de entrada de 30 min
    e horizonte 60 min: % de dias em que o preco tocou +k (compra), -k (venda) e qualquer um, dentro de cada regime. Mostra o quanto a volatilidade ESPERADA muda a chance de alcance.
(c) retorno do fim do pregao regular (17:55) ate o ultimo negocio do dia (18:24 WIN / 18:29 WDO), por direcao do dia anterior ate 17:55 (seguir/reverter), custo base.
"""
import argparse, os, sys
import numpy as np, pandas as pd
sys.path.insert(0, os.path.dirname(__file__))
from mba_b3_struct import Day, EXIT
from mba_b3_slots import compute, CFG, hhmm, wilson, tstats, bh
from mba_b3_windows import agg, tiers
from scipy import stats
import warnings
warnings.filterwarnings("ignore")
sys.stdout.reconfigure(encoding="utf-8")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--cache", required=True); ap.add_argument("--out", required=True)
    a = ap.parse_args()
    os.makedirs(a.out, exist_ok=True)
    for sym in ("WINSN", "WDOSN"):
        cfg = CFG[sym]; name = cfg["name"]
        S = compute(a.cache, sym)
        split = S["z"]["split"]; ns = S["ns"]; ks = S["ks"]
        print(f"\n===== {name}")
        # ---------- (a) custo zero
        from mba_b3_slots import HZ
        for width in (15, 30):
            Rw = agg(S["res"], width)
            A, B, q, M = tiers(Rw, 0.0, split)
            X = agg(S["hz"], width); Rh = np.stack([X, -X]); A2, B2, q2, M2 = tiers(Rh, 0.0, split)
            print(f"  (a) custo ZERO, janela {width} min: alvo A={int(A.sum())} B={int(B.sum())} | horizonte A={int(A2.sum())} B={int(B2.sum())}")
        # ---------- (b) regime
        D = Day(a.cache, sym)
        prev5 = np.full(D.nd, np.nan); okidx = np.nonzero(D.ok)[0]
        for k_, i in enumerate(okidx):
            if k_ >= 5: prev5[i] = np.mean(D.rng_day[okidx[k_ - 5:k_]])
        q1, q2_ = np.nanpercentile(prev5[D.ok & (D.split == 0)], [33.3, 66.7])
        reg = np.where(prev5 < q1, 0, np.where(prev5 < q2_, 1, 2)); reg = np.where(np.isfinite(prev5), reg, -1)
        rows = []
        h = 60
        kmid = ks[3]
        for w0 in range(0, 510, 30):
            slots = [s for s in range(w0, min(w0 + 30, 511)) if s + h - 1 <= EXIT]
            if not slots: continue
            Uu = []; Dd = []
            for s in slots:
                o = D.O[:, s]
                Uu.append(np.nanmax(D.H[:, s:s + h], axis=1) - o); Dd.append(o - np.nanmin(D.L[:, s:s + h], axis=1))
            Uu = np.array(Uu); Dd = np.array(Dd)
            for r in (0, 1, 2):
                m = D.ok & (reg == r)
                n = int(m.sum())
                pu = np.nanmean(Uu >= kmid, axis=0)[m]; pdn = np.nanmean(Dd >= kmid, axis=0)[m]; pe = np.nanmean((Uu >= kmid) | (Dd >= kmid), axis=0)[m]
                rows.append(dict(sym=name, janela_entrada=f"{hhmm(w0)}-{hhmm(slots[-1])}", regime=["vol BAIXA", "vol MEDIA", "vol ALTA"][r], dias=n, alvo=kmid, horizonte_min=h,
                                 pct_compra=100 * np.nanmean(pu), pct_venda=100 * np.nanmean(pdn), pct_qualquer=100 * np.nanmean(pe)))
        Rg = pd.DataFrame(rows)
        Rg.to_csv(os.path.join(a.out, f"{sym}_alcance_por_regime.csv"), index=False, encoding="utf-8")
        t = Rg.pivot_table(index="janela_entrada", columns="regime", values="pct_qualquer").round(1)
        print(f"  (b) % de dias que o preco tocou +/-{kmid} pts em {h} min (qualquer lado) por regime de volatilidade esperada (todas as janelas):")
        print(t.to_string())
        # ---------- (c) fechamento
        cost = cfg["costs"][1]
        last = S["z"]["last"]
        ret_day = D.cl - D.o0                                    # 09:00 -> 17:55
        close_ret = np.array([D.C[i, last[i]] - D.C[i, EXIT] if last[i] > EXIT else np.nan for i in range(D.nd)])
        m = D.ok & np.isfinite(close_ret) & np.isfinite(ret_day)
        print(f"  (c) 17:55 -> ultimo negocio ({'18:24' if sym=='WINSN' else '18:29'}): retorno medio {np.nanmean(close_ret[m]):+.2f} pts (t={stats.ttest_1samp(close_ret[m],0).statistic:+.2f}), n={int(m.sum())}")
        for lab, sg in (("SEGUIR a direcao do dia", np.sign(ret_day)), ("REVERTER a direcao do dia", -np.sign(ret_day))):
            y = sg * close_ret - cost
            for nm, k in (("descoberta", 0), ("validacao", 1)):
                mm = m & (D.split == k) & (sg != 0)
                print(f"      {lab} [{nm}]: liq medio {np.nanmean(y[mm]):+.2f} (t={stats.ttest_1samp(y[mm],0).statistic:+.2f}, n={int(mm.sum())})")


if __name__ == "__main__":
    main()
