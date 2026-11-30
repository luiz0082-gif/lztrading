#!/usr/bin/env python3
"""MBA_B3 - MARKOUT de execucao passiva (formador de mercado) e volatilidade em segundos, nos contratos WINZ26 e WDOX26.

  python tools/mba/mba_b3_markout.py --root <pasta da corretora> --sym WINZ26 --from 2026-10-14 --out docs/relatorios/mba/b3/hft

Para cada NEGOCIO com lado agressor definido no preco do melhor lado (compra agressora no ask, venda agressora no bid), uma ordem PASSIVA nesse preco teria sido executada
(limite superior: ignora a fila). Markout em h segundos = ganho da posicao passiva (compra passiva no bid; venda passiva no ask) medido ate o ponto medio de t+h:
  compra passiva: mid(t+h) - preco ; venda passiva: preco - mid(t+h).
Media do markout = (meio spread capturado) - (selecao adversa). Liquido por execucao = markout - taxas/2 (metade das taxas de ida e volta, por perna).
Tambem: distribuicao do |delta ponto medio| em 1 s (em ticks), e markout por tamanho do negocio (pequeno/medio/grande) e por dia.
LIMITES: sem tamanho das ofertas/fila nos ticks, a probabilidade real de execucao e a posicao na fila nao sao observaveis; o resultado e um LIMITE SUPERIOR do formador de mercado.
"""
import argparse, glob, os, sys
import numpy as np, pandas as pd
import warnings
warnings.filterwarnings("ignore")
sys.stdout.reconfigure(encoding="utf-8")
FEES = {"WINZ26": 2.5, "WDOX26": 0.135}
TICK = {"WINZ26": 5.0, "WDOX26": 0.5}
BRL = {"WINZ26": 0.2, "WDOX26": 10.0}
HZ = [1, 5, 30, 120]


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--root", required=True); ap.add_argument("--sym", required=True); ap.add_argument("--out", required=True)
    ap.add_argument("--from", dest="d_from", default="2026-10-06"); ap.add_argument("--last-day", default="2026-10-20")
    a = ap.parse_args()
    sym = a.sym; tick = TICK[sym]; fees = FEES[sym]; brl = BRL[sym]
    fs = sorted(glob.glob(os.path.join(a.root, sym, "LIVE", "RAW_TICKS", "raw_ticks_part*.csv")))
    d = pd.concat([pd.read_csv(f, usecols=["time_msc", "bid", "ask", "last", "volume_real", "trade_side"], dtype={"time_msc": "int64", "bid": "float64", "ask": "float64", "last": "float64", "volume_real": "float64", "trade_side": "category"}) for f in fs], ignore_index=True)
    d = d.drop_duplicates(["time_msc", "bid", "ask", "last", "volume_real"]).sort_values("time_msc", kind="stable").reset_index(drop=True)
    d["ts"] = pd.to_datetime(d["time_msc"], unit="ms")
    d = d[(d["ts"] >= pd.Timestamp(a.d_from)) & (d["ts"].dt.normalize() <= pd.Timestamp(a.last_day)) & (d["bid"] > 0) & (d["ask"] >= d["bid"])].reset_index(drop=True)
    d["day"] = d["ts"].dt.normalize(); d["mod"] = d["ts"].dt.hour * 60 + d["ts"].dt.minute
    rows = []
    sec_move = []
    for dy, x in d.groupby("day"):
        x = x.reset_index(drop=True)
        if len(x) < 5000: continue
        t = x["time_msc"].to_numpy(); bid = x["bid"].to_numpy(); ask = x["ask"].to_numpy(); mid = (bid + ask) / 2
        last = x["last"].to_numpy(); vol = x["volume_real"].to_numpy(); side = x["trade_side"].astype(str).to_numpy(); mod = x["mod"].to_numpy()
        is_t = np.isin(side, ["BUY", "SELL"]) & (mod >= 545) & (mod < 1070)
        # negocio no melhor lado: compra agressora no ask, venda agressora no bid
        at_ask = is_t & (side == "BUY") & (np.abs(last - ask) < 1e-9); at_bid = is_t & (side == "SELL") & (np.abs(last - bid) < 1e-9)
        idx = np.nonzero(at_ask | at_bid)[0]
        for hz in HZ:
            ix = np.searchsorted(t, t[idx] + hz * 1000, side="right") - 1
            okk = (t[idx] + hz * 1000 <= t[-1]) & (ix > idx)
            ii, jj = idx[okk], ix[okk]
            passive_buy = at_bid[ii]                                   # vendedor agressor bateu no bid: compra passiva a esse preco
            price = last[ii]
            mk = np.where(passive_buy, mid[jj] - price, price - mid[jj])
            sz = vol[ii]
            for lab, m in (("todos", np.ones(len(ii), bool)), ("pequeno (1-2)", sz <= 2), ("medio (3-9)", (sz >= 3) & (sz <= 9)), ("grande (>=10)", sz >= 10)):
                if m.sum() == 0: continue
                rows.append(dict(dia=str(dy.date()), h_s=hz, tamanho=lab, n=int(m.sum()), markout_soma=float(mk[m].sum()), markout_pos=int((mk[m] > 0).sum())))
        # variacao do ponto medio em 1 s (em ticks)
        grid = (t[0] // 86400000) * 86400000 + np.arange(545 * 60, 1070 * 60) * 1000
        grid = grid[(grid >= t[0]) & (grid <= t[-1] - 1000)]
        g0 = np.searchsorted(t, grid, side="right") - 1; g1 = np.searchsorted(t, grid + 1000, side="right") - 1
        sec_move.append(np.abs(mid[g1] - mid[g0]) / tick)
    R = pd.DataFrame(rows)
    O = []
    for (h, lab), g in R.groupby(["h_s", "tamanho"]):
        n = g["n"].sum(); mk = g["markout_soma"].sum() / n
        pdm = (g["markout_soma"] / g["n"]);
        O.append(dict(h_s=h, tamanho=lab, execucoes=int(n), dias=len(g), markout_medio_pts=mk, markout_liq_pts=mk - fees / 2, markout_liq_brl=(mk - fees / 2) * brl, pct_positivos=100 * g["markout_pos"].sum() / n, dias_com_markout_liq_pos=int(((g["markout_soma"] / g["n"]) - fees / 2 > 0).sum())))
    O = pd.DataFrame(O)
    os.makedirs(a.out, exist_ok=True)
    O.to_csv(os.path.join(a.out, f"{sym}_markout.csv"), index=False, float_format="%.4f")
    sm = np.concatenate(sec_move)
    pd.set_option("display.width", 200)
    print(f"{sym}: execucoes passivas potenciais (negocios no melhor lado) = {int(R[R.h_s == 1][R.tamanho == 'todos']['n'].sum()):,} em {R.dia.nunique()} dias; meio spread = {tick / 2} pts; taxas por perna = {fees / 2} pts")
    print(O.round(3).to_string(index=False))
    print(f"variacao do ponto medio em 1 s: |delta| = 0 ticks em {100 * np.mean(sm < 0.25):.1f}% dos segundos; >= 1 tick em {100 * np.mean(sm >= 0.99):.1f}%; >= 2 ticks em {100 * np.mean(sm >= 1.99):.1f}%; >= 5 ticks em {100 * np.mean(sm >= 4.99):.2f}%")


if __name__ == "__main__":
    main()
