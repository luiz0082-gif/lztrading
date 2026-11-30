"""Entradas por horario (tabela WIN) com TP fixo e recuperacao: nenhuma / por pontos / por vela. Candles M1 da serie WIN$N.
Entrada na abertura do minuto (paga spread + derrapagem), alvo pelo toque da maxima/minima (pessimista: recuperacao so no fechamento da vela),
fecha o que sobra as 17:55 (como a tabela). Custo: taxas R$ 0,50/contrato.
modo 0 = sem recuperacao | 1 = por pontos (distancia fixa da pior entrada, no toque) | 2 = por vela (fechamento abaixo da pior entrada
e pelo menos GAP velas desde a ultima perna).
"""
import numpy as np
from numba import njit, prange


@njit(cache=True)
def run_sched(op, hi, lo, cl, mod, day, ent_mod, ent_side, ent_tp, mode, levels, mult, dist, gap, spread, slip, tax, mpp, eod_mod, cut, trend, ent_tpneg, filt):
    n = len(cl)
    ndays = day[n - 1] + 1
    pnl_day = np.zeros(ndays)
    nbask = 0; nwin = 0; worst = 0.0; forced = 0; maxlvl = 0
    i = 0
    cum = 0.0; peak = 0.0; maxdd = 0.0
    k_prev_day = -1
    done_mod = -1
    while i < n:
        # procura entrada neste dia
        d = day[i]
        # indice do horario de entrada
        hit = -1
        for e in range(len(ent_mod)):
            if mod[i] == ent_mod[e] and (i == 0 or day[i - 1] == d):
                hit = e
                break
        if hit < 0:
            i += 1
            continue
        side = ent_side[hit]
        tp = ent_tp[hit]
        tr = trend[i - 1] if i > 0 else 0.0
        if side == 0.0:
            side = tr
            if side == 0.0:
                i += 1
                continue
            tp = ent_tp[hit] if side > 0 else ent_tpneg[hit]
        elif filt == 1 and tr != side:
            i += 1
            continue
        elif filt == 3 and tr == side:
            i += 1
            continue
        # f-space: compra f=bid; venda f=-(bid+spread)
        if side > 0:
            fe = op[i] + spread + slip
        else:
            fe = -op[i] + slip   # vende no bid
        vol = 1.0; cost = fe; w = fe; lvl = 0; lastlot = 1.0; last_leg_bar = i
        closed = False; exit_f = 0.0; reason = 0
        j = i
        mae = 0.0
        while j < n and day[j] == d:
            if side > 0:
                fh = hi[j]; fl = lo[j]; fc = cl[j]
            else:
                fh = -(lo[j] + spread); fl = -(hi[j] + spread); fc = -(cl[j] + spread)
            avg = cost / vol
            fl_loss = (fl * vol - cost) * mpp
            if cut > 0 and fl_loss <= -cut:
                closed = True; exit_f = (cost - cut / mpp) / vol - slip; reason = 4
                break
            if mode == 1 and lvl < levels:
                # recuperacao por pontos no toque (caminho adverso primeiro)
                while lvl < levels and fl <= w - dist - spread:
                    ev = w - dist - spread
                    lot = np.floor(max(1.0, lastlot * mult) + 1e-9)
                    fen = ev + spread + slip
                    vol += lot; cost += lot * fen; lastlot = lot; lvl += 1; w = min(w, fen)
                avg = cost / vol
            tpf = avg + tp
            if fh >= tpf:
                closed = True; exit_f = tpf; reason = 1
                break
            if mode == 2 and lvl < levels and j > last_leg_bar + gap - 1:
                if fc < w - 0.0 and j > i:
                    lot = np.floor(max(1.0, lastlot * mult) + 1e-9)
                    fen = fc + spread + slip
                    vol += lot; cost += lot * fen; lastlot = lot; lvl += 1; w = min(w, fen); last_leg_bar = j
            if mod[j] >= eod_mod or j == n - 1 or day[j + 1] != d:
                closed = True; exit_f = fc - slip; reason = 3
                break
            j += 1
        if not closed:
            j = min(j, n - 1)
            exit_f = (cl[j] if side > 0 else -(cl[j] + spread)) - slip; reason = 3
        tot = (exit_f * vol - cost) * mpp - tax * vol
        nbask += 1
        if tot > 0: nwin += 1
        if tot < worst: worst = tot
        if reason == 3: forced += 1
        if lvl > maxlvl: maxlvl = lvl
        pnl_day[d] += tot
        cum += tot
        if cum > peak: peak = cum
        if peak - cum > maxdd: maxdd = peak - cum
        i = min(j, n - 1) + 1
    return nbask, nwin, cum, worst, maxdd, forced, maxlvl, pnl_day
