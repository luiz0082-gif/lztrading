#!/usr/bin/env python3
"""MBA_B3 - VIABILIDADE DE HFT/SCALPING EM TICK nos contratos WINZ26 e WDOX26 (RAW_TICKS do coletor: bid, ask, last, volume, lado agressor).

  python tools/mba/mba_b3_hft.py --root <pasta da corretora> --sym WINZ26 --out docs/relatorios/mba/b3/hft [--from 2026-10-06]

1) MICROESTRUTURA: ticks e negocios por dia, negocios por segundo por hora, tamanho do negocio, spread PONDERADO PELO TEMPO (em ticks), % do tempo em 1 tick.
2) FLUXO -> PRECO em segundos: em cada segundo do pregao (09:05-17:50 BRT), sinais com a janela anterior (1, 3, 10 s): volume com sinal (compra agressora - venda agressora),
   razao de desequilibrio e variacao do ponto medio. Alvo: variacao do ponto medio ate t + latencia + h (h = 1, 3, 10, 30 s).
3) EXECUCAO REALISTA: entrada a mercado no preco EXECUTAVEL (compra no ask, venda no bid) apos a LATENCIA (0, 50, 100, 250, 500, 1000 ms) e saida a mercado (venda no bid / compra no ask)
   h segundos depois; custo = spread de entrada + spread de saida (os observados) + taxas (WIN R$ 0,50 = 2,5 pts; WDO R$ 1,35 = 0,135 pt). Resultado liquido por decil do sinal.
4) Efeito da latencia sobre o ganho bruto (ponto medio) do decil extremo.
Amostra: so os dias de ticks brutos disponiveis (coletor desde 2026-10-06): poucos dias -> exploratorio; SE agrupado por dia (n pequeno de dias).
"""
import argparse, glob, os, sys
import numpy as np, pandas as pd
import warnings
warnings.filterwarnings("ignore")
sys.stdout.reconfigure(encoding="utf-8")
FEES = {"WINZ26": 2.5, "WDOX26": 0.135}
TICK = {"WINZ26": 5.0, "WDOX26": 0.5}
BRL = {"WINZ26": 0.2, "WDOX26": 10.0}
LAT = [0, 50, 100, 250, 500, 1000]
HZ = [1, 3, 10, 30]
WIN_S = [1, 3, 10]


def load(root, sym, d_from):
    fs = sorted(glob.glob(os.path.join(root, sym, "LIVE", "RAW_TICKS", "raw_ticks_part*.csv")))
    parts = []
    for f in fs:
        d = pd.read_csv(f, usecols=["time_msc", "bid", "ask", "last", "volume_real", "trade_side"], dtype={"time_msc": "int64", "bid": "float64", "ask": "float64", "last": "float64", "volume_real": "float64", "trade_side": "category"})
        parts.append(d)
    d = pd.concat(parts, ignore_index=True)
    d = d.drop_duplicates(["time_msc", "bid", "ask", "last", "volume_real"]).sort_values("time_msc", kind="stable").reset_index(drop=True)
    d["ts"] = pd.to_datetime(d["time_msc"], unit="ms")
    d = d[d["ts"] >= pd.Timestamp(d_from)]
    return d.reset_index(drop=True)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--root", required=True); ap.add_argument("--sym", required=True); ap.add_argument("--out", required=True)
    ap.add_argument("--from", dest="d_from", default="2026-10-06")
    ap.add_argument("--last-day", default="2026-10-20")
    a = ap.parse_args()
    os.makedirs(a.out, exist_ok=True)
    sym = a.sym; tick = TICK[sym]; fees = FEES[sym]; brl = BRL[sym]
    d = load(a.root, sym, a.d_from)
    d = d[d["ts"].dt.normalize() <= pd.Timestamp(a.last_day)]
    ok = (d["bid"] > 0) & (d["ask"] > 0) & (d["ask"] >= d["bid"])
    d = d[ok].reset_index(drop=True)
    d["day"] = d["ts"].dt.normalize()
    d["mod"] = d["ts"].dt.hour * 60 + d["ts"].dt.minute
    days = sorted(d["day"].unique())
    print(f"{sym}: ticks {len(d):,}; dias {len(days)} ({days[0].date()} .. {days[-1].date()}); fees {fees} pts; tick {tick}")
    # ---------------- 1) microestrutura
    rows = []
    for dy in days:
        x = d[(d["day"] == dy) & (d["mod"] >= 545) & (d["mod"] < 1070)]
        if len(x) < 1000: continue
        tr = x[x["trade_side"].isin(["BUY", "SELL", "UNKNOWN"])]
        t = x["time_msc"].to_numpy(); sp = (x["ask"] - x["bid"]).to_numpy()
        dt = np.diff(t, append=t[-1]); dt = np.minimum(dt, 60000)           # tempo que cada cotacao ficou valida (limitado a 60 s)
        tw = (sp * dt).sum() / dt.sum()
        pct1 = dt[sp <= tick + 1e-9].sum() / dt.sum()
        rows.append(dict(dia=str(dy.date()), ticks=len(x), negocios=len(tr), neg_por_s=len(tr) / ((x["time_msc"].iloc[-1] - x["time_msc"].iloc[0]) / 1000), tam_mediano=float(tr["volume_real"].median()) if len(tr) else np.nan,
                         tam_p99=float(tr["volume_real"].quantile(.99)) if len(tr) else np.nan, spread_tempo_pts=tw, spread_tempo_ticks=tw / tick, pct_tempo_1tick=100 * pct1))
    M = pd.DataFrame(rows)
    M.to_csv(os.path.join(a.out, f"{sym}_microestrutura_dia.csv"), index=False, float_format="%.3f")
    pd.set_option("display.width", 220)
    print("\n1) MICROESTRUTURA por dia (09:05-17:50 BRT):")
    print(M.round(2).to_string(index=False))
    print(f"   medias: negocios por segundo {M['neg_por_s'].mean():.2f}; spread ponderado pelo tempo {M['spread_tempo_ticks'].mean():.2f} ticks; % do tempo no spread de 1 tick {M['pct_tempo_1tick'].mean():.1f}%")
    # ---------------- 2/3) fluxo -> preco com latencia (duas passagens: limiares pooled, depois somas por dia)
    SIG = ["sv1", "sv3", "sv10", "imb3", "mom1", "mom3"]
    LATS = [0, 100, 250, 500, 1000]
    HZS = [1, 3, 10, 30]
    store = []
    for dy in days:
        x = d[(d["day"] == dy)].reset_index(drop=True)
        if len(x) < 5000: continue
        t = x["time_msc"].to_numpy(); bid = x["bid"].to_numpy(); ask = x["ask"].to_numpy(); mid = (bid + ask) / 2
        side = x["trade_side"].astype(str).to_numpy(); vol = x["volume_real"].to_numpy()
        sv = np.where(side == "BUY", vol, np.where(side == "SELL", -vol, 0.0)); av = np.where(np.isin(side, ["BUY", "SELL"]), vol, 0.0)
        csv_ = np.concatenate([[0], np.cumsum(sv)]); cav = np.concatenate([[0], np.cumsum(av)])
        base = (t[0] // 86400000) * 86400000
        grid = base + np.arange(545 * 60, 1070 * 60) * 1000
        grid = grid[(grid >= t[0]) & (grid <= t[-1])]
        gi = np.searchsorted(t, grid, side="right")
        F = {}
        for w in (1, 3, 10):
            gj = np.searchsorted(t, grid - w * 1000, side="right")
            F[f"sv{w}"] = csv_[gi] - csv_[gj]
            if w == 3:
                den = cav[gi] - cav[gj]; F["imb3"] = np.where(den > 0, (csv_[gi] - csv_[gj]) / np.maximum(den, 1e-9), 0.0)
            if w in (1, 3):
                F[f"mom{w}"] = mid[np.maximum(gi - 1, 0)] - mid[np.maximum(gj - 1, 0)]
        store.append((str(dy.date()), t, bid, ask, mid, grid, gi, F))
    thr = {k: np.percentile(np.concatenate([st[7][k] for st in store]), [10, 90]) for k in SIG}
    acc = {}
    for dy, t, bid, ask, mid, grid, gi, F in store:
        for lat in LATS:
            ie = np.searchsorted(t, grid + lat, side="right") - 1
            for hz in HZS:
                ix = np.searchsorted(t, grid + lat + hz * 1000, side="right") - 1
                okk = (ie >= 0) & (grid + lat + hz * 1000 <= t[-1]) & (ie < ix)
                buy_net = (bid[ix] - ask[ie]) - fees; sell_net = (bid[ie] - ask[ix]) - fees
                dmid = mid[ix] - mid[np.maximum(gi - 1, 0)]; sp_in = ask[ie] - bid[ie]
                for k in SIG:
                    lo, hi = thr[k]
                    for lab, m, dr in (("decil_topo", F[k] >= hi, 1), ("decil_fundo", F[k] <= lo, -1)):
                        mm = m & okk
                        n = int(mm.sum())
                        if n == 0: continue
                        seg = buy_net[mm] if dr > 0 else sell_net[mm]; rev = sell_net[mm] if dr > 0 else buy_net[mm]
                        key = (lat, hz, k, lab)
                        r = acc.setdefault(key, {"n": 0, "dm": 0.0, "seg": 0.0, "rev": 0.0, "sp": 0.0, "days": {}})
                        r["n"] += n; r["dm"] += float((dmid[mm] * dr).sum()); r["seg"] += float(seg.sum()); r["rev"] += float(rev.sum()); r["sp"] += float(sp_in[mm].sum())
                        dd = r["days"].setdefault(dy, [0, 0.0, 0.0]); dd[0] += n; dd[1] += float(seg.sum()); dd[2] += float(rev.sum())
    out = []
    for (lat, hz, k, lab), r in acc.items():
        if r["n"] < 500: continue
        pdseg = [v[1] / v[0] for v in r["days"].values()]; pdrev = [v[2] / v[0] for v in r["days"].values()]
        out.append(dict(lat_ms=lat, h_s=hz, sinal=k, grupo=lab, n=r["n"], dias=len(r["days"]), dmid_a_favor_bruto=r["dm"] / r["n"], seguir_liq=r["seg"] / r["n"], seguir_dias_pos=int(sum(1 for v in pdseg if v > 0)),
                        reverter_liq=r["rev"] / r["n"], reverter_dias_pos=int(sum(1 for v in pdrev if v > 0)), spread_entrada_medio=r["sp"] / r["n"]))
    O = pd.DataFrame(out)
    O.to_csv(os.path.join(a.out, f"{sym}_fluxo_preco_latencia.csv"), index=False, float_format="%.4f")
    print("\n2/3) FLUXO -> PRECO, execucao a mercado (compra no ask / venda no bid) com taxas; resultado liquido por operacao (pts) nos decis extremos")
    show = O[(O.sinal.isin(["sv1", "sv3", "imb3", "mom1", "mom3"])) & (O.h_s.isin([1, 3, 10])) & (O.lat_ms.isin([0, 100, 500]))].sort_values(["sinal", "grupo", "h_s", "lat_ms"])
    print(show[["sinal", "grupo", "h_s", "lat_ms", "n", "dias", "dmid_a_favor_bruto", "spread_entrada_medio", "seguir_liq", "seguir_dias_pos", "reverter_liq", "reverter_dias_pos"]].round(2).to_string(index=False))
    best = O.sort_values("seguir_liq", ascending=False).head(5)
    bestr = O.sort_values("reverter_liq", ascending=False).head(5)
    print("\nmaiores resultados liquidos SEGUINDO o sinal:\n", best[["sinal", "grupo", "h_s", "lat_ms", "n", "dmid_a_favor_bruto", "seguir_liq", "seguir_dias_pos", "dias"]].round(2).to_string(index=False))
    print("maiores resultados liquidos CONTRA o sinal:\n", bestr[["sinal", "grupo", "h_s", "lat_ms", "n", "dmid_a_favor_bruto", "reverter_liq", "reverter_dias_pos", "dias"]].round(2).to_string(index=False))
    sp_ref = float(O["spread_entrada_medio"].mean())
    print(f"\ncusto de ida e volta a mercado (referencia): spread medio de entrada {sp_ref:.2f} pts + spread de saida ~ igual + taxas {fees} pts => ~{2 * sp_ref + fees:.1f} pts = R$ {(2 * sp_ref + fees) * brl:.2f} por contrato")


if __name__ == "__main__":
    main()
