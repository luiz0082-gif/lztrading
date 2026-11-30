#!/usr/bin/env python3
"""[OURO] copia adaptada de mba_b3_calib.py: precos em PONTOS (preco*100), janelas de entrada em minutos do servidor (wins), filtro de forca no preenchimento (fill_min) e entrada na retomada (resume_pts).
Motor de replay do MicroMomentum_B3 (entrada + TP + recoil + escape) em ticks reais, tudo em PONTOS DE INDICE, para calibrar WIN e WDO.
Logica de entrada/saida igual a v2.60/B3 (ver mba_b3_mm260.py) com:
  - latencia de ordem a mercado (entrada, recoil, escape) em ms; TP resposto no servidor = ordem limite (preenche em entrada+TP, sem latencia) ou TP pelo EA (a mercado);
  - trava de lucro nova (candidata): recoil so ARMA depois que o lucro maximo atingiu `arm` pts; sai quando recua max(`pull`, `pct`*pico) desde o pico; opcional.
  - taxas por contrato (WIN 2,5 pts; WDO 0,135 pt).
Dias: cache em --cache. Uso (exemplos):
  python tools/mba/mba_b3_calib.py prep --root <corretora> --sym WINZ26 --cache <pasta> --from 2026-10-14
  python tools/mba/mba_b3_calib.py run  --sym WINZ26 --cache <pasta> --grid grid.json --out resultado.csv
"""
import argparse, glob, json, os, sys, itertools
import numpy as np, pandas as pd
from multiprocessing import Pool
sys.stdout.reconfigure(encoding="utf-8")
FEES = {"XAUUSD": 8.0}; BRL = {"XAUUSD": 0.01}
DEF = dict(win_ms=1000, thr=50, pb=35.0, disp_spread=1.5, min_ticks=4, cool=1000, per_candle=4, max_spread=10, trend=True, bars=10, er=0.35, ct_mult=1.5,
           tp=50, server_tp=True, recoil=True, recoil_pts=20, recoil_min_pts=0.0, arm=0.0, pct=0.0,
           escape_s=8, ct_escape_s=4, esc_arm_pts=15.0, esc_min_pts=0.0, lat=50, zone_room=0.0, drift5=1e18, pb_pct=0.0, pb_wait=1500, pb_inval=100.0, lock_arm=1e18, lock_floor=0.0, pend_pct=0.0, pend_min=0.0, pend_ttl=1500, pend_cancel=1e18, tick=1.0, hold_s=0, hold_min_pts=0.0, max_open=1, hold2_s=0, hold2_min_pts=0.0, fade=False, delay=0, gate_pts=1e18, seq_k=0, crange=1e18, r5=1e18, r30=1e18, wins=None, fill_min=-1e18, resume_pts=0.0)


def prep(a):
    fs = sorted(glob.glob(os.path.join(a.root, a.sym, "LIVE", "RAW_TICKS", "raw_ticks_part*.csv")))
    d = pd.concat([pd.read_csv(f, usecols=["time_msc", "bid", "ask"]) for f in fs], ignore_index=True)
    d = d.drop_duplicates("time_msc").sort_values("time_msc", kind="stable").reset_index(drop=True)
    d["ts"] = pd.to_datetime(d["time_msc"], unit="ms")
    d = d[(d.ts >= pd.Timestamp(a.d_from)) & (d.bid > 0) & (d.ask >= d.bid)]
    d["day"] = d.ts.dt.normalize()
    os.makedirs(a.cache, exist_ok=True)
    for dy, x in d.groupby("day"):
        if len(x) < 20000: continue
        z = np.zeros(len(x))
        np.savez(os.path.join(a.cache, f"{a.sym}_{dy.date()}.npz"), t=x.time_msc.to_numpy(np.int64), bid=np.round(x.bid.to_numpy(np.float64) * 100), ask=np.round(x.ask.to_numpy(np.float64) * 100), sv=z, av=z)
        print(a.sym, dy.date(), len(x))


def build_zones(cache, sym, mult=1.2):
    fs = sorted(glob.glob(os.path.join(cache, f"{sym}_*.npz")))
    T = np.concatenate([np.load(f)["t"] for f in fs]); B = np.concatenate([np.load(f)["bid"] for f in fs])
    ser = pd.Series(B, index=pd.to_datetime(T, unit="ms")); o = ser.resample("5min").ohlc().dropna()
    atr = (o.high - o.low).rolling(14, min_periods=8).mean().shift(1).to_numpy(); oo, hh, ll, cc = (o[x].to_numpy() for x in ("open", "high", "low", "close")); out = []
    ep = pd.Timestamp("1970-01-01"); one = pd.Timedelta("1ms")
    end = np.asarray((o.index + pd.Timedelta("5min") - ep) // one, dtype=np.int64)
    idx = np.asarray((o.index - ep) // one, dtype=np.int64)
    for i in range(14, len(o)):
        if not np.isfinite(atr[i]) or abs(cc[i] - oo[i]) < mult * atr[i]: continue
        tipo = 1 if cc[i] > oo[i] else -1; zl, zh = ll[i - 1], hh[i - 1]
        later_h = hh[i + 1:]; later_l = ll[i + 1:]
        hit = np.nonzero(later_h >= zl)[0] if tipo < 0 else np.nonzero(later_l <= zh)[0]
        tocada = idx[i + 1 + hit[0]] if len(hit) else 2**62
        out.append((tipo, end[i], tocada, zl, zh))
    Z = np.array(out, dtype=np.float64); np.save(os.path.join(cache, f"{sym}_zones.npy"), Z); return Z


ZONES = {}


def zone_room(sym_cache, t_ms, p, d):
    Z = ZONES[sym_cache]
    m = (Z[:, 1] <= t_ms) & (Z[:, 2] > t_ms) & (Z[:, 1] >= t_ms - 86400000)
    z = Z[m]
    if d > 0:
        z = z[z[:, 0] < 0]; ahead = z[:, 3] - p; ahead = np.where(p > z[:, 4], np.inf, np.where(p >= z[:, 3], 0.0, ahead))
    else:
        z = z[z[:, 0] > 0]; ahead = p - z[:, 4]; ahead = np.where(p < z[:, 3], np.inf, np.where(p <= z[:, 4], 0.0, ahead))
    return float(ahead.min()) if len(ahead) else float("inf")


class Day:
    def __init__(self, path):
        z = np.load(path); self.t, self.bid, self.ask = z["t"], z["bid"], z["ask"]; self.n = len(self.t)
        self.zkey = os.path.basename(path).split("_")[0]
        _s = pd.Series(self.bid); _g = _s.groupby(self.t // 60000)
        self.mrng = (_g.cummax() - _g.cummin()).to_numpy()
        _ser = pd.Series(self.bid, index=pd.to_datetime(self.t, unit="ms")); _r5 = _ser.rolling("300000ms", closed="both"); self.r5 = (_r5.max() - _r5.min()).to_numpy(); _r30 = _ser.rolling("1800000ms", closed="both"); self.r30 = (_r30.max() - _r30.min()).to_numpy()
        self.roll = {}
        mi = self.t // 60000; um, first = np.unique(mi, return_index=True); last = np.append(first[1:], self.n) - 1
        self.mod = (self.t // 60000) % 1440
        self.mi = mi; self.closes = self.bid[last]; self.pos_of = np.searchsorted(um, mi)

    def win(self, ms):
        if ms not in self.roll:
            s = pd.Series(self.bid, index=pd.to_datetime(self.t, unit="ms")); r = s.rolling(f"{ms}ms", closed="both")
            self.roll[ms] = (r.max().to_numpy(), r.min().to_numpy(), r.count().to_numpy())
        return self.roll[ms]


def run_day(day, P, fees, brl):
    t, bid, ask, n = day.t, day.bid, day.ask, day.n
    hi, lo, cnt = day.win(P["win_ms"]); up = bid - lo; dn = hi - bid; sp = ask - bid; thr = P["thr"]
    buy = (up >= thr) & (dn <= up * P["pb"] / 100) & (cnt >= P["min_ticks"]); sell = (dn >= thr) & (up <= dn * P["pb"] / 100) & (cnt >= P["min_ticks"])
    both = buy & sell; buy = np.where(both, up >= dn, buy); sell = np.where(both, ~buy, sell)
    mv = np.where(buy, up, dn)
    sig = (buy | sell) & ~((P["disp_spread"] > 0) & (mv < P["disp_spread"] * sp)) & (sp <= P["max_spread"])
    if P["wins"]:
        inw = np.zeros(n, bool)
        for a_, b_ in P["wins"]: inw |= (day.mod >= a_) & (day.mod < b_)
        sig = sig & inw
    cand = np.nonzero(sig)[0]; out = []; cool = -1; ci = 0; per = {}; rearm = -1; opens = []
    lat = P["lat"]; tp = P["tp"]
    while ci < len(cand):
        k = cand[ci]; ci += 1
        if t[k] < cool: ci = np.searchsorted(cand, np.searchsorted(t, cool)); continue
        if per.get(day.mi[k], 0) >= P["per_candle"]: continue
        if P["max_open"] > 1:
            opens = [(x, dd_, en_) for x, dd_, en_ in opens if x > t[k]]
            if len(opens) >= P["max_open"]: continue
            if P["gate_pts"] < 1e17 and any((((bid[k] if dd_ > 0 else ask[k]) - en_) * dd_) <= -P["gate_pts"] for _, dd_, en_ in opens): continue
        forced = 0; mvk = mv[k]
        if P["pb_pct"] > 0:
            if t[k] < rearm: continue
            jw = int(np.searchsorted(t, t[k] + P["pb_wait"], side="right")); seg = bid[k:jw]
            d0 = 1 if buy[k] else -1; ext0 = np.maximum.accumulate(seg) if d0 > 0 else np.minimum.accumulate(seg); pull_ = (ext0 - seg) if d0 > 0 else (seg - ext0)
            need = P["pb_pct"] / 100.0 * mv[k]; inv = P["pb_inval"] / 100.0 * mv[k]
            hit = np.nonzero(pull_ >= need)[0]; rearm = t[jw - 1] if jw - 1 < n else t[-1]
            if not len(hit): continue
            invl = np.nonzero(pull_ >= inv)[0]
            if len(invl) and invl[0] < hit[0]: continue
            if P["resume_pts"] > 0:
                h0 = int(hit[0]); sg = seg[h0:]; run_ = np.minimum.accumulate(sg) if d0 > 0 else np.maximum.accumulate(sg)
                bounce = (sg - run_) if d0 > 0 else (run_ - sg); rr_ = np.nonzero(bounce >= P["resume_pts"])[0]
                if not len(rr_): continue
                invl2 = np.nonzero(pull_[h0:] >= inv)[0]
                if len(invl2) and invl2[0] < rr_[0]: continue
                forced = d0; k = k + h0 + int(rr_[0]); rearm = t[k]
            else:
                forced = d0; k = k + int(hit[0]); rearm = t[k]
        d_ = forced if forced else (1 if buy[k] else -1); ct = False; pend_e = -1; pend_px = 0.0
        if P["fade"]: d_ = -d_
        if P["trend"]:
            p = day.pos_of[k]
            if p >= P["bars"]:
                c = day.closes[p - P["bars"]:p]; net_ = bid[k] - c[0]; path = np.abs(np.diff(c)).sum() + abs(bid[k] - c[-1]); er = abs(net_) / path if path > 0 else 0
                tdir = (1 if net_ > 0 else -1) if er >= P["er"] else 0; ct = tdir != 0 and d_ == -tdir
        if ct and mvk < thr * P["ct_mult"]: continue
        if day.mrng[k] >= P["crange"] or day.r5[k] >= P["r5"] or day.r30[k] >= P["r30"]: continue
        if P["seq_k"] > 0:
            pp = day.pos_of[k]
            if pp >= P["seq_k"] + 1:
                cl = day.closes[pp - P["seq_k"] - 1:pp]; df = np.diff(cl)
                if (d_ > 0 and (df < 0).all()) or (d_ < 0 and (df > 0).all()): continue
        if P["max_open"] > 1 and any(dd_ != d_ for _, dd_, _e in opens): continue
        e = k if (lat + P["delay"]) == 0 else min(np.searchsorted(t, t[k] + lat + P["delay"], side="right") - 1, n - 1)
        entry = ask[e] if d_ > 0 else bid[e]
        if P["zone_room"] > 0 and zone_room(day.zkey, int(t[e]), entry, d_) < P["zone_room"]: continue
        if P["drift5"] < 1e17:
            j5 = np.searchsorted(t, t[e] - 300000); 
            if d_ * (bid[e] - bid[j5]) >= P["drift5"]: continue
        if P["pend_pct"] > 0:
            if t[k] < rearm: continue
            off = max(P["pend_min"], P["pend_pct"] / 100.0 * mvk); tk = P["tick"]
            if d_ > 0: px = np.floor((ask[e] - off) / tk) * tk
            else: px = np.ceil((bid[e] + off) / tk) * tk
            jw = int(np.searchsorted(t, t[e] + P["pend_ttl"], side="right")); rearm = t[min(jw, n - 1)]
            if d_ > 0:
                fl = np.nonzero(ask[e + 1:jw] <= px)[0]; fled = np.nonzero(ask[e + 1:jw] >= ask[e] + P["pend_cancel"])[0]
            else:
                fl = np.nonzero(bid[e + 1:jw] >= px)[0]; fled = np.nonzero(bid[e + 1:jw] <= bid[e] - P["pend_cancel"])[0]
            if not len(fl): continue
            if len(fled) and fled[0] < fl[0]: continue
            e = e + 1 + int(fl[0]); entry = px; rearm = t[e]
            if P["fill_min"] > -1e17:
                j1 = np.searchsorted(t, t[e] - 1000)
                if (bid[e] - bid[j1]) * d_ < P["fill_min"]: continue
        per[day.mi[k]] = per.get(day.mi[k], 0) + 1; t0 = t[e]
        ext = ((bid[e] if d_ > 0 else ask[e]) - entry) * d_; trough = 1e18; peak = ext; mae = 0.0
        s0 = e + 1; why = "FIM_DIA"; j = n - 1; es_ms = (P["ct_escape_s"] if (ct and P["ct_escape_s"] > 0) else P["escape_s"]) * 1000
        CH = 60000
        while s0 < n:
            s1 = min(n, s0 + CH); cur = bid[s0:s1] if d_ > 0 else ask[s0:s1]; pts = (cur - entry) * d_
            pk = np.maximum.accumulate(np.maximum(pts, peak)); net = (pts - fees) * brl; trg = np.minimum.accumulate(np.minimum(net, trough))
            idx = {}
            m = pts >= tp
            if m.any(): idx["TP"] = int(np.argmax(m))
            if P["recoil"]:
                need = np.maximum(P["recoil_pts"], P["pct"] * pk) if P["pct"] > 0 else P["recoil_pts"]
                m = (pts > P["recoil_min_pts"]) & (net > 0) & ((pk - pts) >= need) & (pk >= P["arm"])
                if m.any(): idx["RECOIL"] = int(np.argmax(m))
            if P["hold_s"] > 0:
                m = ((t[s0:s1] - t0) >= P["hold_s"] * 1000) & (pts - fees >= P["hold_min_pts"])
                if m.any(): idx["TEMPO"] = int(np.argmax(m))
            if P["hold2_s"] > 0:
                m = ((t[s0:s1] - t0) >= P["hold2_s"] * 1000) & (pts - fees >= P["hold2_min_pts"])
                if m.any(): idx["TEMPO2"] = int(np.argmax(m))
            if P["lock_arm"] < 1e17:
                m = (pk >= P["lock_arm"]) & (pts <= P["lock_floor"])
                if m.any(): idx["LOCK"] = int(np.argmax(m))
            if P["escape_s"] > 0:
                m = ((t[s0:s1] - t0) >= es_ms) & (trg <= -P["esc_arm_pts"] * brl) & (pts - fees >= P["esc_min_pts"])
                if m.any(): idx["ESCAPE"] = int(np.argmax(m))
            if idx:
                why = min(idx, key=lambda q: (idx[q], {"TP": 0, "RECOIL": 1, "LOCK": 1, "TEMPO": 2, "TEMPO2": 2, "ESCAPE": 2}[q])); j = s0 + idx[why]; mae = max(mae, -float(pts[:idx[why] + 1].min())); break
            mae = max(mae, -float(pts.min())); peak = float(pk[-1]); trough = float(trg[-1]); s0 = s1
        if why == "TP" and P["server_tp"]:
            pnl = tp - fees; xi = j
        else:
            xi = j if (lat == 0 or why == "FIM_DIA") else min(np.searchsorted(t, t[j] + lat, side="right") - 1, n - 1)
            cur = bid[xi] if d_ > 0 else ask[xi]; pnl = (cur - entry) * d_ - fees
        out.append((why, pnl, mae, (t[xi] - t0) / 1000.0, d_, ct, mvk, int(t0), float(entry)))
        if P["max_open"] > 1:
            opens.append((t[xi], d_, entry)); cool = t[e] + P["cool"]
            if why == "FIM_DIA": pass
            continue
        cool = t[xi] + P["cool"]; ci = np.searchsorted(cand, xi + 1)
        if why == "FIM_DIA": break
    return out


def work(args):
    path, cfgs, fees, brl, day = args; D = Day(path); res = []
    zp = os.path.join(os.path.dirname(path), D.zkey + "_zones.npy"); ZONES[D.zkey] = np.load(zp) if os.path.exists(zp) else np.zeros((0, 5))
    for cid, P in cfgs:
        for why, pnl, mae, dur, d_, ct, mv, t0, entry in run_day(D, P, fees, brl):
            res.append((cid, day, why, pnl, mae, dur, d_, ct, mv, t0, entry))
    return res


def run(a):
    build_zones(a.cache, a.sym)
    grid = json.load(open(a.grid)); fees = FEES[a.sym]; brl = BRL[a.sym]
    cfgs = []
    for cid, g in enumerate(grid):
        P = dict(DEF); P.update(g); cfgs.append((cid, P))
    files = sorted(glob.glob(os.path.join(a.cache, f"{a.sym}_*.npz")))
    jobs = [(f, cfgs, fees, brl, os.path.basename(f)[len(a.sym) + 1:-4]) for f in files]
    with Pool(min(len(jobs), a.procs)) as pool: rr = pool.map(work, jobs)
    R = pd.DataFrame([x for r in rr for x in r], columns=["cid", "dia", "saida", "pnl", "mae", "dur", "lado", "ct", "impulso", "t0", "entry"])
    R["brl"] = R.pnl * brl; R["mae_brl"] = R.mae * brl
    R.to_pickle(a.out); json.dump([c for _, c in cfgs], open(a.out + ".cfg.json", "w"))
    print("configs", len(cfgs), "trades", len(R))


if __name__ == "__main__":
    ap = argparse.ArgumentParser(); sp = ap.add_subparsers(dest="cmd")
    p = sp.add_parser("prep"); p.add_argument("--root", required=True); p.add_argument("--sym", required=True); p.add_argument("--cache", required=True); p.add_argument("--from", dest="d_from", default="2026-10-14")
    r_ = sp.add_parser("run"); r_.add_argument("--sym", required=True); r_.add_argument("--cache", required=True); r_.add_argument("--grid", required=True); r_.add_argument("--out", required=True); r_.add_argument("--procs", type=int, default=8)
    a = ap.parse_args()
    prep(a) if a.cmd == "prep" else run(a)
