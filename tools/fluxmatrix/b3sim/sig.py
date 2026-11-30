"""Replica, em candles M1 fechados, o motor de sinal do FluxMatrix (liquidez + fluxo de candle + tendencia).

Convencao: o indice j e' a barra FECHADA (shift 1 no EA). A entrada acontece na abertura da barra j+1.
Nada aqui usa dado futuro. Parametros do motor ficam nos defaults do EA (swing 2, 180/60/120, ATR 14, EMA 200...).
"""
import numpy as np
from numba import njit


@njit(cache=True)
def _atr_sma(h, l, c, n):
    m = len(c)
    tr = np.zeros(m)
    for i in range(1, m):
        tr[i] = max(h[i] - l[i], abs(h[i] - c[i - 1]), abs(l[i] - c[i - 1]))
    atr = np.zeros(m)
    s = 0.0
    for i in range(1, m):
        s += tr[i]
        if i > n:
            s -= tr[i - n]
        if i >= n:
            atr[i] = s / n
    return atr


@njit(cache=True)
def _ema(c, n):
    m = len(c)
    e = np.zeros(m)
    a = 2.0 / (n + 1.0)
    e[0] = c[0]
    for i in range(1, m):
        e[i] = a * c[i] + (1 - a) * e[i - 1]
    return e


@njit(cache=True)
def _consider(direction, level, base, lo1, hi1, cl1, atr, eqmin, sw_min, sw_max, near_k):
    if level <= 0.0 or atr <= 0.0:
        return 0.0
    min_sweep = atr * sw_min
    max_sweep = atr * sw_max
    near = max(atr * near_k, eqmin)
    score = 0.0
    if direction > 0:
        pen = level - lo1
        if lo1 < level and cl1 > level and pen >= min_sweep and pen <= max_sweep:
            score = base
        elif abs(lo1 - level) <= near and cl1 > level:
            score = min(base, 50.0)
        elif abs(cl1 - level) <= near:
            score = min(base, 30.0)
    else:
        pen = hi1 - level
        if hi1 > level and cl1 < level and pen >= min_sweep and pen <= max_sweep:
            score = base
        elif abs(hi1 - level) <= near and cl1 < level:
            score = min(base, 50.0)
        elif abs(cl1 - level) <= near:
            score = min(base, 30.0)
    return score


@njit(cache=True)
def _liq(direction, i, lo, hi, cl, atr, pd_level, eqmin, depth, lookback, fast, slow, eq_atr, sw_min, sw_max, near_k):
    # shift s <-> indice i+1-s
    lo1 = lo[i]
    hi1 = hi[i]
    cl1 = cl[i]
    best = _consider(direction, pd_level, 90.0, lo1, hi1, cl1, atr, eqmin, sw_min, sw_max, near_k)
    maxshift = max(lookback, depth + 5)
    swings = np.zeros(40)
    cnt = 0
    for s in range(depth + 1, maxshift + 1):
        k = i + 1 - s
        if k - depth < 0:
            break
        ok = True
        if direction > 0:
            v = lo[k]
            for d in range(1, depth + 1):
                if v >= lo[k + d] or v >= lo[k - d]:
                    ok = False
                    break
        else:
            v = hi[k]
            for d in range(1, depth + 1):
                if v <= hi[k + d] or v <= hi[k - d]:
                    ok = False
                    break
        if ok and cnt < 40:
            swings[cnt] = v
            cnt += 1
    # equal liquidity
    if cnt >= 2:
        tol = max(eqmin, atr * eq_atr)
        sp = lo1 if direction > 0 else hi1
        bd = 1e18
        bl = 0.0
        for a in range(cnt - 1):
            for b in range(a + 1, cnt):
                if abs(swings[a] - swings[b]) <= tol:
                    lv = (swings[a] + swings[b]) * 0.5
                    dd = abs(sp - lv)
                    if dd < bd:
                        bd = dd
                        bl = lv
        if bl > 0.0:
            sc = _consider(direction, bl, 100.0, lo1, hi1, cl1, atr, eqmin, sw_min, sw_max, near_k)
            if sc > best:
                best = sc
    for q in range(cnt):
        sc = _consider(direction, swings[q], 80.0, lo1, hi1, cl1, atr, eqmin, sw_min, sw_max, near_k)
        if sc > best:
            best = sc
    # extremos 60 / 120 (shift 2 .. 1+lookback)
    for lb in (fast, slow):
        lb = max(lb, 5)
        lvl = 0.0
        for s in range(2, 2 + lb):
            k = i + 1 - s
            if k < 0:
                break
            v = lo[k] if direction > 0 else hi[k]
            if v <= 0.0:
                continue
            if lvl == 0.0:
                lvl = v
            elif direction > 0 and v < lvl:
                lvl = v
            elif direction < 0 and v > lvl:
                lvl = v
        sc = _consider(direction, lvl, 70.0, lo1, hi1, cl1, atr, eqmin, sw_min, sw_max, near_k)
        if sc > best:
            best = sc
    return best


@njit(cache=True)
def _flow(direction, i, op, hi, lo, cl, tv, lb, vol_lb, vol_full):
    # barra 1 = i
    o = op[i]; c = cl[i]; h = hi[i]; l = lo[i]
    rng = h - l
    body = 0.0; loc = 0.0; wick = 0.0
    if rng > 0:
        dir_ok = (c > o) if direction > 0 else (c < o)
        if dir_ok:
            r = abs(c - o) / rng
            body = 30.0 if r >= 0.70 else 25.0 if r >= 0.55 else 18.0 if r >= 0.40 else 10.0 if r >= 0.25 else 0.0
        lc = (c - l) / rng if direction > 0 else (h - c) / rng
        loc = 20.0 if lc >= 0.85 else 15.0 if lc >= 0.70 else 10.0 if lc >= 0.60 else 5.0 if lc >= 0.50 else 0.0
        upper = h - max(o, c); lower = min(o, c) - l
        w = lower if direction > 0 else upper
        opp = upper if direction > 0 else lower
        r = w / rng
        if r >= 0.45 and w > opp * 1.25:
            wick = 15.0
        elif r >= 0.30 and w > opp:
            wick = 12.0
        elif r >= 0.20:
            wick = 8.0
        elif r >= 0.12:
            wick = 4.0
    bull = 0.0; bear = 0.0
    for s in range(1, lb + 1):
        k = i + 1 - s
        if cl[k] > op[k]:
            bull += cl[k] - op[k]
        elif cl[k] < op[k]:
            bear += op[k] - cl[k]
    tot = bull + bear
    pers = 0.0
    if tot > 0:
        ratio = (bull if direction > 0 else bear) / tot
        pers = 15.0 if ratio >= 0.80 else 12.0 if ratio >= 0.68 else 8.0 if ratio >= 0.58 else 4.0 if ratio >= 0.52 else 0.0
    c1 = cl[i]; h1 = hi[i]; l1 = lo[i]
    c2 = cl[i - 1]; h2 = hi[i - 1]; l2 = lo[i - 1]
    h3 = hi[i - 2]; l3 = lo[i - 2]
    micro = 0.0
    if direction > 0:
        if c1 > h2: micro = 10.0
        elif l1 > l2 and c1 > c2: micro = 8.0
        elif l2 > l3 and c1 > c2: micro = 5.0
    else:
        if c1 < l2: micro = 10.0
        elif h1 < h2 and c1 < c2: micro = 8.0
        elif h2 < h3 and c1 < c2: micro = 5.0
    vs = 0.0
    v1 = tv[i]
    if v1 > 0:
        a = 0.0; n = 0
        for s in range(2, 2 + vol_lb):
            v = tv[i + 1 - s]
            if v > 0:
                a += v; n += 1
        if n > 0 and a > 0:
            a /= n
            ratio = v1 / a
            vs = 10.0 if ratio >= vol_full else 7.0 if ratio >= 1.10 else 4.0 if ratio >= 1.0 else 0.0
    return body + loc + wick + pers + micro, vs


@njit(cache=True)
def compute_signals(op, hi, lo, cl, tv, day_idx, pd_low, pd_high, eqmin):
    n = len(cl)
    atr = _atr_sma(hi, lo, cl, 14)
    ema = _ema(cl, 200)
    liqB = np.zeros(n); liqS = np.zeros(n)
    flB = np.zeros(n); flS = np.zeros(n)
    trB_hard = np.zeros(n, dtype=np.bool_); trS_hard = np.zeros(n, dtype=np.bool_)
    trB_soft = np.zeros(n, dtype=np.bool_); trS_soft = np.zeros(n, dtype=np.bool_)
    for i in range(260, n):
        if day_idx[i] == 0 or atr[i] <= 0:
            continue
        # D1: dia anterior
        pdl = pd_low[day_idx[i]]
        pdh = pd_high[day_idx[i]]
        liqB[i] = _liq(1, i, lo, hi, cl, atr[i], pdl, eqmin, 2, 180, 60, 120, 0.08, 0.03, 0.80, 0.10)
        liqS[i] = _liq(-1, i, lo, hi, cl, atr[i], pdh, eqmin, 2, 180, 60, 120, 0.08, 0.03, 0.80, 0.10)
        b, vs = _flow(1, i, op, hi, lo, cl, tv, 3, 20, 1.20)
        s_, _v = _flow(-1, i, op, hi, lo, cl, tv, 3, 20, 1.20)
        flB[i] = min(100.0, b + vs)
        flS[i] = min(100.0, s_ + vs)
        trB_soft[i] = cl[i] > ema[i]
        trS_soft[i] = cl[i] < ema[i]
        okb = True; oks = True
        for s in range(1, 6):
            k = i + 1 - s
            if lo[k] <= ema[k]:
                okb = False
            if hi[k] >= ema[k]:
                oks = False
        trB_hard[i] = okb
        trS_hard[i] = oks
    return atr, ema, liqB, liqS, flB, flS, trB_hard, trS_hard, trB_soft, trS_soft
