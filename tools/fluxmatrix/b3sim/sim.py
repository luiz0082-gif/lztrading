"""Motor de cestos do FluxMatrix B3 sobre candles M1 (entrada na abertura da barra seguinte ao sinal).

Espaco "f" (favoravel): COMPRA f=bid; VENDA f=-(bid+spread). Toda entrada paga o spread (f_entrada = f_agora + spread).
Saidas (TP, trailing, corte) acontecem em f. Lucro (R$) = (f_saida*vol - custo)*R$/preco - taxas*contratos.

Caminho dentro da barra e' desconhecido: pathMode 0 = adverso primeiro (pessimista), 1 = favoravel primeiro (otimista).
Cesto que sobra no fim do dia e' fechado a mercado (FORCADO), porque a serie continua tem salto de rolagem e o EA
nao deve ser julgado por ficar para o dia seguinte; o numero de forcados e' reportado.
"""
import numpy as np
from numba import njit, prange

# indices dos parametros
(P_TREND, P_MINLIQ, P_MINFLOW, P_DOM, P_MINCOMB, P_GMODE, P_GFIX, P_GATR, P_GMIN, P_GMAX, P_LEVELS, P_MULT, P_LOT,
 P_TP0, P_TPB, P_TRON, P_ACT, P_DIST, P_STEP, P_LOCK, P_PATH, P_SLIP, P_CUT, P_MINATR, P_MAXATR, P_NP) = range(26)

# saidas escalares por config
(O_N, O_WIN, O_LOSS, O_PNL, O_WORST, O_MAXDD, O_WORSTMAE, O_MAXLVL, O_FORCED, O_CUT, O_ENTRIES, O_NO) = range(12)


@njit(cache=True)
def _run(cfg, op, hi, lo, cl, mod, day_idx, last_of_day, atr, liqB, liqS, flB, flS, tbh, tsh, tbs, tss,
         spread, mpp, tax, entry_from, entry_to, ndays, day_pnl):
    n = len(cl)
    out = np.zeros(O_NO)
    trend = int(cfg[P_TREND])
    levels = int(cfg[P_LEVELS])
    active = False
    dirn = 0
    vol = 0.0; cost = 0.0; worst = 0.0; level = 0; lastlot = 0.0
    sl = -1e18; trail_on = False
    cum = 0.0; peak = 0.0
    basket_mae = 0.0
    slip = cfg[P_SLIP]
    for i in range(300, n):
        entered_now = False
        if not active:
            j = i - 1
            if day_idx[i] != day_idx[j] or mod[i] < entry_from or mod[i] > entry_to:
                continue
            b_ok = False; s_ok = False
            if liqB[j] > 0 and liqB[j] >= cfg[P_MINLIQ] and flB[j] >= cfg[P_MINFLOW] and flB[j] >= flS[j] + cfg[P_DOM]:
                b_ok = True if trend == 2 else (tbh[j] if trend == 0 else tbs[j])
            if liqS[j] > 0 and liqS[j] >= cfg[P_MINLIQ] and flS[j] >= cfg[P_MINFLOW] and flS[j] >= flB[j] + cfg[P_DOM]:
                s_ok = True if trend == 2 else (tsh[j] if trend == 0 else tss[j])
            cb = 0.4 * liqB[j] + 0.6 * flB[j]
            cs = 0.4 * liqS[j] + 0.6 * flS[j]
            d = 0
            if b_ok and cb >= cfg[P_MINCOMB] and ((not s_ok) or cb >= cs):
                d = 1
            elif s_ok and cs >= cfg[P_MINCOMB]:
                d = -1
            if d == 0:
                continue
            if cfg[P_MINATR] > 0 and atr[j] < cfg[P_MINATR]:
                continue
            if cfg[P_MAXATR] > 0 and atr[j] > cfg[P_MAXATR]:
                continue
            active = True; dirn = d
            lot = cfg[P_LOT]
            fnow = op[i] if d > 0 else -(op[i] + spread)
            fe = fnow + spread + slip
            vol = lot; cost = lot * fe; worst = fe; level = 0; lastlot = lot
            sl = -1e18; trail_on = False; basket_mae = 0.0
            out[O_ENTRIES] += 1
            entered_now = True
        # ---- processa a barra i com o cesto ativo ----
        if dirn > 0:
            fo = op[i]; fh = hi[i]; fl = lo[i]; fc = cl[i]
        else:
            fo = -(op[i] + spread); fh = -(lo[i] + spread); fl = -(hi[i] + spread); fc = -(cl[i] + spread)
        if cfg[P_PATH] < 0.5:
            p1 = fl; p2 = fh
        else:
            p1 = fh; p2 = fl
        closed = False
        exit_f = 0.0
        reason = 0   # 1 TP, 2 trailing, 3 forcado, 4 corte
        cur = fo
        for seg in range(3):
            tgt = p1 if seg == 0 else (p2 if seg == 1 else fc)
            # repete eventos dentro do segmento
            guard = 0
            while guard < 20 and not closed:
                guard += 1
                avg = cost / vol
                tp_d = cfg[P_TP0] if level == 0 else cfg[P_TPB]
                tp = avg + tp_d if tp_d > 0 else 1e18
                if tgt < cur:
                    # descendo: SL (trailing), grid, corte
                    ev = cur; kind = 0
                    if sl > -1e17 and sl >= tgt:
                        ev = min(sl, cur); kind = 2
                    gd = 0.0
                    if level < levels:
                        a = atr[i - 1]
                        if cfg[P_GMODE] > 0.5:
                            gd = a * cfg[P_GATR]
                            if cfg[P_GMIN] > 0 and gd < cfg[P_GMIN]: gd = cfg[P_GMIN]
                            if cfg[P_GMAX] > 0 and gd > cfg[P_GMAX]: gd = cfg[P_GMAX]
                        else:
                            gd = cfg[P_GFIX]
                        g = min(worst - gd - spread, cur)
                        if g >= tgt and (kind == 0 or g > ev):
                            ev = g; kind = 1
                    if cfg[P_CUT] > 0:
                        # nivel em que a perda flutuante chega ao corte
                        fcut = min((cost - cfg[P_CUT] / mpp) / vol, cur)
                        if fcut >= tgt and (kind == 0 or fcut > ev):
                            ev = fcut; kind = 4
                    if kind == 0:
                        cur = tgt
                        fl_now = (cur * vol - cost) * mpp
                        if -fl_now > basket_mae: basket_mae = -fl_now
                        break
                    cur = ev
                    fl_now = (cur * vol - cost) * mpp
                    if -fl_now > basket_mae: basket_mae = -fl_now
                    if kind == 2:
                        closed = True; exit_f = ev - slip; reason = 2
                    elif kind == 4:
                        closed = True; exit_f = ev - slip; reason = 4
                    else:
                        lot = lastlot * cfg[P_MULT]
                        if lot < 1.0: lot = 1.0
                        lot = np.floor(lot + 1e-9)
                        fe = ev + spread + slip
                        vol += lot; cost += lot * fe; lastlot = lot; level += 1
                        if fe < worst: worst = fe
                        sl = -1e18; trail_on = False
                else:
                    # subindo: TP, trailing
                    if tp <= tgt:
                        closed = True; exit_f = tp; reason = 1; cur = tp
                        break
                    cur = tgt
                    if cfg[P_TRON] > 0.5:
                        fav = cur - avg
                        if trail_on or fav >= cfg[P_ACT]:
                            trail_on = True
                            ns = cur - cfg[P_DIST]
                            lk = avg + cfg[P_LOCK]
                            if ns < lk: ns = lk
                            if sl < -1e17 or ns >= sl + cfg[P_STEP]:
                                if ns > sl: sl = ns
                    break
            if closed:
                break
        if not closed and last_of_day[i]:
            closed = True; exit_f = fc - slip; reason = 3
        if closed:
            tot = (exit_f * vol - cost) * mpp - tax * vol
            out[O_N] += 1
            if tot > 0: out[O_WIN] += 1
            else: out[O_LOSS] += 1
            out[O_PNL] += tot
            if tot < out[O_WORST]: out[O_WORST] = tot
            if basket_mae > out[O_WORSTMAE]: out[O_WORSTMAE] = basket_mae
            if level > out[O_MAXLVL]: out[O_MAXLVL] = level
            if reason == 3: out[O_FORCED] += 1
            if reason == 4: out[O_CUT] += 1
            day_pnl[day_idx[i]] += tot
            cum += tot
            if cum > peak: peak = cum
            if peak - cum > out[O_MAXDD]: out[O_MAXDD] = peak - cum
            active = False; dirn = 0; vol = 0.0; cost = 0.0
    return out


@njit(parallel=True, cache=True)
def run_many(cfgs, op, hi, lo, cl, mod, day_idx, last_of_day, atr, liqB, liqS, flB, flS, tbh, tsh, tbs, tss,
             spread, mpp, tax, entry_from, entry_to, ndays):
    N = cfgs.shape[0]
    res = np.zeros((N, O_NO))
    dp = np.zeros((N, ndays))
    for k in prange(N):
        res[k] = _run(cfgs[k], op, hi, lo, cl, mod, day_idx, last_of_day, atr, liqB, liqS, flB, flS, tbh, tsh, tbs, tss,
                      spread, mpp, tax, entry_from, entry_to, ndays, dp[k])
    return res, dp
