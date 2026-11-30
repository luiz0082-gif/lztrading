"""Simulador tick a tick (bid/ask reais) do cesto FluxMatrix B3. Mesma logica do sim.py, sem suposicao de caminho no candle.

f = preco favoravel: COMPRA entra no ask e marca no bid; VENDA entra no bid e marca no ask (f = -preco).
Acoes a mercado (entrada, perna do grid, stop do trailing, corte) usam o tick LAT ms depois da decisao + derrapagem.
TP e' ordem limitada: preenche no preco do TP quando o lado de saida o alcanca.
"""
import numpy as np
from numba import njit, prange
from sim import (P_TREND, P_MINLIQ, P_MINFLOW, P_DOM, P_MINCOMB, P_GMODE, P_GFIX, P_GATR, P_GMIN, P_GMAX, P_LEVELS, P_MULT,
                 P_LOT, P_TP0, P_TPB, P_TRON, P_ACT, P_DIST, P_STEP, P_LOCK, P_PATH, P_SLIP, P_CUT, P_MINATR, P_MAXATR, P_NP,
                 O_N, O_WIN, O_LOSS, O_PNL, O_WORST, O_MAXDD, O_WORSTMAE, O_MAXLVL, O_FORCED, O_CUT, O_ENTRIES, O_NO)
P_LAT = P_PATH   # reaproveita a coluna "path" como latencia em ms


@njit(cache=True)
def _fill_idx(ms, day, t, lat):
    j = t
    n = len(ms)
    tgt = ms[t] + lat
    while j + 1 < n and day[j + 1] == day[t] and ms[j] < tgt:
        j += 1
    return j


@njit(cache=True)
def _run_t(cfg, ms, bid, ask, day, bar, last_tick, bmod, bday, atr, liqB, liqS, flB, flS, tbh, tsh, tbs, tss,
           mpp, tax, entry_from, entry_to, ndays, day_pnl):
    out = np.zeros(O_NO)
    n = len(ms)
    trend = int(cfg[P_TREND]); levels = int(cfg[P_LEVELS]); slip = cfg[P_SLIP]; lat = cfg[P_LAT]
    active = False; dirn = 0
    vol = 0.0; cost = 0.0; worst = 0.0; level = 0; lastlot = 0.0
    sl = -1e18; trail_on = False; mae = 0.0
    cum = 0.0; peak = 0.0
    for t in range(1, n):
        b = bar[t]
        if not active:
            if b == bar[t - 1]:
                continue
            j = b - 1
            if j < 260 or bday[j] != bday[b] or bmod[b] - bmod[j] != 1 or bmod[b] < entry_from or bmod[b] > entry_to:
                continue
            b_ok = False; s_ok = False
            if liqB[j] > 0 and liqB[j] >= cfg[P_MINLIQ] and flB[j] >= cfg[P_MINFLOW] and flB[j] >= flS[j] + cfg[P_DOM]:
                b_ok = True if trend == 2 else (tbh[j] if trend == 0 else tbs[j])
            if liqS[j] > 0 and liqS[j] >= cfg[P_MINLIQ] and flS[j] >= cfg[P_MINFLOW] and flS[j] >= flB[j] + cfg[P_DOM]:
                s_ok = True if trend == 2 else (tsh[j] if trend == 0 else tss[j])
            cb = 0.4 * liqB[j] + 0.6 * flB[j]; cs = 0.4 * liqS[j] + 0.6 * flS[j]
            d = 0
            if b_ok and cb >= cfg[P_MINCOMB] and ((not s_ok) or cb >= cs): d = 1
            elif s_ok and cs >= cfg[P_MINCOMB]: d = -1
            if d == 0: continue
            if cfg[P_MINATR] > 0 and atr[j] < cfg[P_MINATR]: continue
            if cfg[P_MAXATR] > 0 and atr[j] > cfg[P_MAXATR]: continue
            k = _fill_idx(ms, day, t, lat)
            fe = (ask[k] if d > 0 else -bid[k]) + slip
            active = True; dirn = d
            vol = cfg[P_LOT]; cost = vol * fe; worst = fe; level = 0; lastlot = vol
            sl = -1e18; trail_on = False; mae = 0.0
            out[O_ENTRIES] += 1
            continue
        # ---- cesto ativo ----
        if dirn > 0:
            fx = bid[t]; fen = ask[t]
        else:
            fx = -ask[t]; fen = -bid[t]
        avg = cost / vol
        fl_now = (fx * vol - cost) * mpp
        if -fl_now > mae: mae = -fl_now
        closed = False; exit_f = 0.0; reason = 0
        tp_d = cfg[P_TP0] if level == 0 else cfg[P_TPB]
        if tp_d > 0 and fx >= avg + tp_d:
            closed = True; exit_f = avg + tp_d; reason = 1
        if not closed and cfg[P_CUT] > 0 and fl_now <= -cfg[P_CUT]:
            k = _fill_idx(ms, day, t, lat)
            fk = bid[k] if dirn > 0 else -ask[k]
            closed = True; exit_f = fk - slip; reason = 4
        if not closed and sl > -1e17 and fx <= sl:
            k = _fill_idx(ms, day, t, lat)
            fk = bid[k] if dirn > 0 else -ask[k]
            closed = True; exit_f = fk - slip; reason = 2
        if not closed and level < levels:
            gd = 0.0
            if cfg[P_GMODE] > 0.5:
                gd = atr[b - 1] * cfg[P_GATR]
                if cfg[P_GMIN] > 0 and gd < cfg[P_GMIN]: gd = cfg[P_GMIN]
                if cfg[P_GMAX] > 0 and gd > cfg[P_GMAX]: gd = cfg[P_GMAX]
            else:
                gd = cfg[P_GFIX]
            if fen <= worst - gd:
                k = _fill_idx(ms, day, t, lat)
                fe = (ask[k] if dirn > 0 else -bid[k]) + slip
                lot = np.floor(max(1.0, lastlot * cfg[P_MULT]) + 1e-9)
                vol += lot; cost += lot * fe; lastlot = lot; level += 1
                if fe < worst: worst = fe
                sl = -1e18; trail_on = False
        if not closed and cfg[P_TRON] > 0.5 and level >= 0:
            avg = cost / vol
            fav = fx - avg
            if trail_on or fav >= cfg[P_ACT]:
                trail_on = True
                ns = fx - cfg[P_DIST]
                lk = avg + cfg[P_LOCK]
                if ns < lk: ns = lk
                if sl < -1e17 or ns >= sl + cfg[P_STEP]:
                    if ns > sl: sl = ns
        if not closed and last_tick[t]:
            closed = True; exit_f = fx; reason = 3
        if closed:
            tot = (exit_f * vol - cost) * mpp - tax * vol
            out[O_N] += 1
            if tot > 0: out[O_WIN] += 1
            else: out[O_LOSS] += 1
            out[O_PNL] += tot
            if tot < out[O_WORST]: out[O_WORST] = tot
            if mae > out[O_WORSTMAE]: out[O_WORSTMAE] = mae
            if level > out[O_MAXLVL]: out[O_MAXLVL] = level
            if reason == 3: out[O_FORCED] += 1
            if reason == 4: out[O_CUT] += 1
            day_pnl[day[t]] += tot
            cum += tot
            if cum > peak: peak = cum
            if peak - cum > out[O_MAXDD]: out[O_MAXDD] = peak - cum
            active = False; dirn = 0; vol = 0.0; cost = 0.0
    return out


@njit(parallel=True, cache=True)
def run_many_t(cfgs, ms, bid, ask, day, bar, last_tick, bmod, bday, atr, liqB, liqS, flB, flS, tbh, tsh, tbs, tss,
               mpp, tax, entry_from, entry_to, ndays):
    N = cfgs.shape[0]
    res = np.zeros((N, O_NO))
    dp = np.zeros((N, ndays))
    for k in prange(N):
        res[k] = _run_t(cfgs[k], ms, bid, ask, day, bar, last_tick, bmod, bday, atr, liqB, liqS, flB, flS, tbh, tsh, tbs, tss,
                        mpp, tax, entry_from, entry_to, ndays, dp[k])
    return res, dp
