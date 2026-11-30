#!/usr/bin/env python3
"""MBA_B3 - fluxo de ordens (agressor) e book nos CONTRATOS ESPECIFICOS (WINZ26, WDOX26). Amostra curta: estudo EXPLORATORIO.

  python tools/mba/mba_b3_flow.py --cache <cache> --root <pasta da corretora> --out docs/relatorios/mba/b3/flow

Janela de uso: so o periodo em que o contrato era o LIQUIDO (WINZ26 desde 2026-08-12; WDOX26 desde 2026-09-30); antes o vencimento distante e ilíquido.
Barras M1 com aggressor_status = OK (compra/venda definidas) e ticks reconstruidos (120 dias).
1) VALIDACAO DO DADO: correlacao entre delta_ratio da barra e o retorno da propria barra (close-open). Se o agressor fosse falso/aleatorio seria ~0.
2) PREDICAO: delta acumulado (1 e 5 barras) vs retorno das proximas h barras; quintis; erro-padrao agrupado por dia; metade inicial x final dos dias.
3) BOOK (DOM): imbalance topo-5 vs variacao do ponto medio em 10/30/60 s (somente o dia de hoje: 1 sessao -> inconclusivo por construcao).
"""
import argparse, glob, os, sys
import numpy as np, pandas as pd
sys.path.insert(0, os.path.dirname(__file__))
import warnings
warnings.filterwarnings("ignore")
sys.stdout.reconfigure(encoding="utf-8")
LIQ = {"WINZ26": "2026-08-12", "WDOX26": "2026-09-30"}
LAST = "2026-10-19"


def clustered_beta(x, y, g):
    m = np.isfinite(x) & np.isfinite(y)
    x, y, g = x[m], y[m], g[m]
    x = x - x.mean()
    b = (x * y).sum() / (x * x).sum()
    res = y - y.mean() - b * x
    se = np.sqrt((pd.Series(x * res).groupby(g).sum() ** 2).sum()) / (x * x).sum()
    return b, b / se, len(x), len(np.unique(g))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--cache", required=True); ap.add_argument("--root", required=True); ap.add_argument("--out", required=True)
    a = ap.parse_args()
    os.makedirs(a.out, exist_ok=True)
    rows = []
    for sym in ("WINZ26", "WDOX26"):
        d = pd.read_pickle(os.path.join(a.cache, f"{sym}_M1.pkl"))
        d = d[(d["day"] >= pd.Timestamp(LIQ[sym])) & (d["day"] <= pd.Timestamp(LAST)) & (d["mod"] >= 540) & (d["mod"] < 1075) & (d["dow"] < 5)].copy()
        print(f"=== {sym}: dias {d['day'].nunique()} (contrato liquido), barras M1 {len(d)}; com ticks {int(d['tick_ok'].sum())}")
        print("  aggressor_status:", d[d["tick_ok"]]["aggressor_status"].value_counts().to_dict())
        ok = d[d["tick_ok"] & (d["aggressor_status"] == "OK")].copy()
        ok["dr"] = pd.to_numeric(ok["delta_ratio"], errors="coerce")
        ok["ret_bar"] = ok["close"] - ok["open"]
        c0 = ok[["dr", "ret_bar"]].dropna()
        print(f"  1) validacao: corr(delta_ratio da barra, close-open da barra) = {c0.corr().iloc[0,1]:+.3f}  (n={len(c0)})")
        # series por dia, barras consecutivas
        dd = d.sort_values("ts").reset_index(drop=True)
        dd["dr"] = pd.to_numeric(dd["delta_ratio"], errors="coerce"); dd["tv"] = pd.to_numeric(dd["traded_volume"], errors="coerce")
        dd["dv"] = pd.to_numeric(dd["delta_volume"], errors="coerce")
        dd.loc[~(dd["tick_ok"] & (dd["aggressor_status"] == "OK")), ["dr", "dv", "tv"]] = np.nan
        g = dd["day"]
        for h in (1, 5, 15):
            dd[f"y{h}"] = dd.groupby("day")["close"].shift(-h) - dd["close"]
        dd["x1"] = dd["dr"]
        dd["dv5"] = dd.groupby("day")["dv"].transform(lambda s: s.rolling(5, min_periods=5).sum())
        dd["tv5"] = dd.groupby("day")["tv"].transform(lambda s: s.rolling(5, min_periods=5).sum())
        dd["x5"] = dd["dv5"] / dd["tv5"]
        cut = np.sort(dd["day"].unique())[len(np.unique(dd["day"])) // 2]
        for xn in ("x1", "x5"):
            for h in (1, 5, 15):
                m = dd[[xn, f"y{h}", "day"]].dropna()
                if len(m) < 500: continue
                # ruido minimo: barras sobrepostas (h>1) -> erro-padrao agrupado por dia ja considera a dependencia
                b, t, n, nday = clustered_beta(m[xn].to_numpy(), m[f"y{h}"].to_numpy(), m["day"].astype("int64").to_numpy())
                m1 = m[m["day"] < cut]; m2 = m[m["day"] >= cut]
                b1, t1, _, _ = clustered_beta(m1[xn].to_numpy(), m1[f"y{h}"].to_numpy(), m1["day"].astype("int64").to_numpy())
                b2, t2, _, _ = clustered_beta(m2[xn].to_numpy(), m2[f"y{h}"].to_numpy(), m2["day"].astype("int64").to_numpy())
                q = pd.qcut(m[xn], 5, labels=False, duplicates="drop")
                top = m[q == q.max()][f"y{h}"].mean(); bot = m[q == q.min()][f"y{h}"].mean()
                rows.append(dict(sym=sym, variavel=("delta 1 barra" if xn == "x1" else "delta 5 barras"), h_barras=h, n=n, dias=nday, beta=b, t_agrupado=t, beta_1a_metade=b1, t_1=t1, beta_2a_metade=b2, t_2=t2,
                                 ret_prox_quintil_topo=top, ret_prox_quintil_fundo=bot, corr=m[[xn, f"y{h}"]].corr().iloc[0, 1]))
        # 3) book
        fs = sorted(glob.glob(os.path.join(a.root, sym, "LIVE", "DOM", "dom_snapshots_part*.csv")))
        bk = pd.concat([pd.read_csv(f) for f in fs])
        bk["t"] = pd.to_datetime(bk["event_time"], format="%Y.%m.%d %H:%M:%S")
        bk = bk[(bk["best_bid"] > 0) & (bk["best_ask"] > 0)].drop_duplicates("t").sort_values("t")
        bk["mid"] = (bk["best_bid"] + bk["best_ask"]) / 2
        bk["day"] = bk["t"].dt.normalize()
        print(f"  3) book: {len(bk)} snapshots, dias {bk['day'].nunique()} ({bk['t'].min()} .. {bk['t'].max()})")
        s_ = bk.set_index("t")["mid"]
        for sec in (10, 30, 60):
            fut = s_.reindex(s_.index + pd.Timedelta(seconds=sec), method="nearest", tolerance=pd.Timedelta(seconds=2))
            bk[f"d{sec}"] = fut.to_numpy() - s_.to_numpy()
            m = bk[["top5_imbalance", f"d{sec}", "day"]].dropna()
            if len(m) > 500:
                b, t, n, nday = clustered_beta(m["top5_imbalance"].to_numpy(), m[f"d{sec}"].to_numpy(), m["day"].astype("int64").to_numpy())
                rows.append(dict(sym=sym, variavel="book imbalance top5", h_barras=f"{sec}s", n=n, dias=nday, beta=b, t_agrupado=t, corr=m.corr().iloc[0, 1]))
    R = pd.DataFrame(rows)
    R.to_csv(os.path.join(a.out, "fluxo_book_exploratorio.csv"), index=False, encoding="utf-8")
    pd.set_option("display.width", 250); pd.set_option("display.max_columns", 30)
    print(R.round(4).to_string(index=False))


if __name__ == "__main__":
    main()
