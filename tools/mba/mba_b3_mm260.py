#!/usr/bin/env python3
"""Port da logica da MicroMomentum v2.60 (MicroMomentum_v260.mq5) para replay em ticks reais da B3, TUDO EM PONTOS DE INDICE (WIN: 1 pt = R$0,20; WDO: 1 pt = R$10).

Fiel ao EA (linhas do .mq5):
  Analyze (721-765): janela de InpMaxMilliseconds (inclusive) no BID, n>=MinTicks, up=(bid-lo), dn=(hi-bid), pullback<=MaxPullbackPct, fraco_vs_spread (mv < 1.5*spread).
  TrendUpdate (771-792): ER de 10 fechamentos M1 + bid vivo; contra-tendencia exige impulso x1.5 (TryEntry 1038-1043) e escape CT mais cedo (4 s).
  ComputeState (844-883): 1 posicao, cooldown 1000 ms apos ENTRADA e apos SAIDA, max 4 entradas por vela M1, spread max.
  ManageExits (1650-1692): TP_POINTS (pts >= TP, fecha a mercado no tick), RECOIL (net>0 e recuo >= N desde o extremo), ESCAPE anti-preso (hold>=N s, pior net <= -arm, net>=0), SL desligado.
  Entrada a mercado: compra no ask, venda no bid; saida: compra fecha no bid, venda no ask. net = (pts - taxas)*R$/pt.
NAO reproduzido: pullback virtual/pendente (desligados por padrao), meta/stop diario, ordens do servidor, latencia real (parametro --lat aproxima), margem.
  python tools/mba/mba_b3_mm260.py --root <corretora> --sym WINZ26 --from 2026-10-14 --out docs/relatorios/mba/b3/hft
"""
import argparse, glob, os, sys
import numpy as np, pandas as pd
sys.stdout.reconfigure(encoding="utf-8")
FEES = {"WINZ26": 2.5, "WDOX26": 0.135}; BRL = {"WINZ26": 0.2, "WDOX26": 10.0}
# parametros em pontos de indice (o EA usa SYMBOL_POINT: WIN=5, WDO=0.5; aqui ja convertido)
BASE = dict(win_ms=1000, min_ticks=4, pb=35.0, disp_spread=1.5, cool=1000, per_candle=4, trend=True, bars=10, er=0.35, ct_mult=1.5,
            recoil=True, escape_s=8, ct_escape_s=4, esc_min=0.0)
SYM = {"WINZ26": dict(imp=[50, 100], tp=[50, 105], max_spread=10, recoil_pts=20, esc_arm=3.0),
       "WDOX26": dict(imp=[2, 3], tp=[1, 2.5], max_spread=1.0, recoil_pts=1.0, esc_arm=15.0)}


def load(root, sym, d_from, last):
    fs = sorted(glob.glob(os.path.join(root, sym, "LIVE", "RAW_TICKS", "raw_ticks_part*.csv")))
    d = pd.concat([pd.read_csv(f, usecols=["time_msc", "bid", "ask"]) for f in fs], ignore_index=True)
    d = d.drop_duplicates().sort_values("time_msc", kind="stable").reset_index(drop=True)
    d["ts"] = pd.to_datetime(d["time_msc"], unit="ms")
    d = d[(d.ts >= pd.Timestamp(d_from)) & (d.ts.dt.normalize() <= pd.Timestamp(last)) & (d.bid > 0) & (d.ask >= d.bid)]
    return d


def run_day(x, P, sc, lat, fees, brl):
    t = x.time_msc.to_numpy(); bid = x.bid.to_numpy(); ask = x.ask.to_numpy(); n = len(t)
    s = pd.Series(bid, index=pd.to_datetime(t, unit="ms"))
    r = s.rolling(f"{P['win_ms']}ms", closed="both")
    hi = r.max().to_numpy(); lo = r.min().to_numpy(); cnt = r.count().to_numpy()
    up = bid - lo; dn = hi - bid; sp = ask - bid
    thr = sc["imp"]
    buy = (up >= thr) & (dn <= up * P["pb"] / 100) & (cnt >= P["min_ticks"])
    sell = (dn >= thr) & (up <= dn * P["pb"] / 100) & (cnt >= P["min_ticks"])
    both = buy & sell; buy = np.where(both, up >= dn, buy); sell = np.where(both, ~buy, sell)
    mv = np.where(buy, up, dn)
    sig = (buy | sell) & ~((P["disp_spread"] > 0) & (mv < P["disp_spread"] * sp))
    sig &= sp <= sc["max_spread"]
    cand = np.nonzero(sig)[0]
    # velas M1 e fechamentos
    mi = t // 60000
    um, first = np.unique(mi, return_index=True)
    last_i = np.append(first[1:], n) - 1
    closes = bid[last_i]; pos_of = np.searchsorted(um, mi)
    out = []; cool_until = -1; ci = 0; trades_candle = {}
    end_ms = t[-1]
    while ci < len(cand):
        k = cand[ci]; ci += 1
        if t[k] < cool_until: ci = np.searchsorted(cand, np.searchsorted(t, cool_until)); continue
        if trades_candle.get(mi[k], 0) >= P["per_candle"]: continue
        d_ = 1 if buy[k] else -1; mvk = mv[k]
        ct = False
        if P["trend"]:
            p = pos_of[k]
            if p >= P["bars"]:
                c = closes[p - P["bars"]:p]
                net_ = bid[k] - c[0]; path = np.abs(np.diff(c)).sum() + abs(bid[k] - c[-1])
                er = abs(net_) / path if path > 0 else 0
                tdir = (1 if net_ > 0 else -1) if er >= P["er"] else 0
                ct = tdir != 0 and d_ == -tdir
        if ct and mvk < thr * P["ct_mult"]: continue
        e = k if lat == 0 else min(np.searchsorted(t, t[k] + lat, side="right") - 1, n - 1)
        entry = ask[e] if d_ > 0 else bid[e]
        trades_candle[mi[k]] = trades_candle.get(mi[k], 0) + 1
        t0 = t[e]; ext = entry if False else (bid[e] if d_ > 0 else ask[e]); trough = -1e18; mae = 0.0
        trough_net = 1e18; why = ""; j = e
        while True:
            j += 1
            if j >= n: why = "FIM_DIA"; j = n - 1; break
            cur = bid[j] if d_ > 0 else ask[j]
            pts = (cur - entry) * d_
            net = (pts - fees) * brl
            if pts < -mae: mae = -pts
            if net < trough_net: trough_net = net
            if d_ > 0:
                if cur > ext: ext = cur
            else:
                if cur < ext: ext = cur
            hold = t[j] - t0
            if pts >= sc["tp"]: why = "TP"; break
            if P["recoil"] and net > 0 and ((ext - cur) if d_ > 0 else (cur - ext)) >= sc["recoil_pts"]: why = "RECOIL"; break
            if P["escape_s"] > 0:
                es = P["ct_escape_s"] if (ct and P["ct_escape_s"] > 0) else P["escape_s"]
                if hold >= es * 1000 and trough_net <= -sc["esc_arm"] and net >= P["esc_min"]: why = "ESCAPE"; break
        x_ = j if lat == 0 or why == "FIM_DIA" else min(np.searchsorted(t, t[j] + lat, side="right") - 1, n - 1)
        cur = bid[x_] if d_ > 0 else ask[x_]
        pnl = (cur - entry) * d_ - fees
        out.append((why, pnl, mae, (t[x_] - t0) / 1000, d_, ct))
        cool_until = t[x_] + P["cool"]
        ci = np.searchsorted(cand, x_ + 1)
        if why == "FIM_DIA": break
    return out


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--root", required=True); ap.add_argument("--sym", required=True); ap.add_argument("--out", required=True)
    ap.add_argument("--from", dest="d_from", default="2026-10-14"); ap.add_argument("--last-day", default="2026-10-20")
    ap.add_argument("--lats", default="0,250")
    a = ap.parse_args(); sym = a.sym; fees = FEES[sym]; brl = BRL[sym]; S = SYM[sym]
    d = load(a.root, sym, a.d_from, a.last_day)
    d["day"] = d.ts.dt.normalize(); d["mod"] = d.ts.dt.hour * 60 + d.ts.dt.minute
    days = {}
    for dy, x in d.groupby("day"):
        x = x[(x["mod"] >= 545) & (x["mod"] < 1070)].reset_index(drop=True)
        if len(x) >= 5000: days[str(dy.date())] = x
    variants = {"A_so_TP": dict(recoil=False, escape_s=0, trend=False),
                "B_v260_completo": dict()}
    rows = []
    for vn, ov in variants.items():
        P = dict(BASE); P.update(ov)
        for lat in [int(v) for v in a.lats.split(",")]:
            for imp in S["imp"]:
                for tp in S["tp"]:
                    sc = dict(imp=imp, tp=tp, max_spread=S["max_spread"], recoil_pts=S["recoil_pts"], esc_arm=S["esc_arm"])
                    for dy, x in days.items():
                        for why, pnl, mae, dur, d_, ct in run_day(x, P, sc, lat, fees, brl):
                            rows.append(dict(variante=vn, lat=lat, imp=imp, tp=tp, dia=dy, saida=why, pnl=pnl, mae=mae, dur=dur, lado=d_))
    R = pd.DataFrame(rows); O = []
    for (vn, lat, imp, tp), g in R.groupby(["variante", "lat", "imp", "tp"]):
        dd = g.groupby("dia").pnl.sum()
        ex = g.saida.value_counts();
        O.append(dict(variante=vn, lat_ms=lat, impulso=imp, tp=tp, trades=len(g), pct_TP=100 * (g.saida == "TP").mean(), pct_recoil=100 * (g.saida == "RECOIL").mean(), pct_escape=100 * (g.saida == "ESCAPE").mean(), pct_fim_dia=100 * (g.saida == "FIM_DIA").mean(),
                      pnl_medio_pts=g.pnl.mean(), pnl_medio_brl=g.pnl.mean() * brl, pnl_total_brl=g.pnl.sum() * brl, pior_trade_brl=g.pnl.min() * brl, mae_max_brl=g.mae.max() * brl, dur_med_s=g.dur.median(), dias_pos=int((dd > 0).sum()), dias=len(dd), pior_dia_brl=dd.min() * brl))
    O = pd.DataFrame(O)
    os.makedirs(a.out, exist_ok=True); O.to_csv(os.path.join(a.out, f"{sym}_mm260.csv"), index=False, float_format="%.3f")
    pd.set_option("display.width", 300); pd.set_option("display.max_columns", 30)
    print(f"{sym}: port MicroMomentum v2.60 em pontos; taxas {fees} pts; dias {list(days)}")
    print(O.round(2).to_string(index=False))


if __name__ == "__main__":
    main()
