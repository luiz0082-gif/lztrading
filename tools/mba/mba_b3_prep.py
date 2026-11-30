#!/usr/bin/env python3
"""MBA_B3 - monta as matrizes dia x minuto (09:00..18:29 BRT) usadas por todas as analises e documenta as exclusoes.

  python tools/mba/mba_b3_prep.py --cache <cache_dir> --last-day 2026-10-19

Entrada : <cache>/{WINSN,WDOSN,WINZ26,WDOX26}_M1.pkl  (mba_b3_load.py)
Saida   : <cache>/mat_{WINSN,WDOSN}.npz  com
  days (YYYYMMDD int), O,H,L,C (float [nd,570]), V (volume real), miss (barra sem negocio = preco repetido, True),
  ok (dia utilizavel), roll (dia de troca de contrato na serie continua), flags de exclusao e o perfil de spread medido em ticks
  (do contrato especifico: WINZ26 para WIN, WDOX26 para WDO), por minuto do dia.

DEFINICOES (todas conferidas contra os dados, ver relatorio):
  - grade de minutos: 540 (09:00) .. 1109 (18:29); minuto sem negocio = preco do minuto anterior (O=H=L=C), marcado em `miss`.
  - dia INUTILIZAVEL: abre depois das 09:05 (quarta-feira de cinzas / dia parcial), ou tem lacuna >= 5 min entre 09:00 e 18:00 (buraco de dados), ou nao tem barras.
  - dia de ROLAGEM na serie continua "por liquidez, sem ajuste": o preco abre em outro contrato (salto vs fechamento anterior).
        WIN : quarta-feira mais proxima do dia 15 dos meses pares (vencimento).    WDO : ultimo pregao de cada mes.
    Rolagem so contamina o gap overnight e retornos entre dias; estudos que entram e saem no mesmo dia nao sao afetados.
  - divisao cronologica: descoberta = primeiros 60% dos dias utilizaveis, validacao = 40% finais (a mesma para todos os estudos).
"""
import argparse, os, sys
import numpy as np
import pandas as pd

sys.stdout.reconfigure(encoding="utf-8")
T0, NCOL = 540, 570
CONTRACT = {"WINSN": "WINZ26", "WDOSN": "WDOX26"}


def wed_near_15(y, m):
    d = pd.Timestamp(y, m, 15)
    best = None
    for off in range(-3, 4):
        c = d + pd.Timedelta(days=off)
        if c.dayofweek == 2 and (best is None or abs(off) < abs(best[0])):
            best = (off, c)
    return best[1]


def build(cache, sym, last_day):
    d = pd.read_pickle(os.path.join(cache, f"{sym}_M1.pkl"))
    d = d[(d["day"] <= pd.Timestamp(last_day)) & (d["dow"] < 5) & (d["mod"] >= T0) & (d["mod"] < T0 + NCOL)].copy()
    days = np.array(sorted(d["day"].unique()))
    nd = len(days)
    di = {t: i for i, t in enumerate(days)}
    ix = d["day"].map(di).to_numpy()
    ic = (d["mod"] - T0).to_numpy()
    M = {k: np.full((nd, NCOL), np.nan) for k in ("O", "H", "L", "C", "V")}
    for k, col in (("O", "open"), ("H", "high"), ("L", "low"), ("C", "close"), ("V", "real_volume")):
        M[k][ix, ic] = d[col].to_numpy(float)
    has = np.isfinite(M["C"])
    # primeiro/ultimo minuto com barra por dia
    first = np.array([np.argmax(has[i]) if has[i].any() else -1 for i in range(nd)])
    last = np.array([NCOL - 1 - np.argmax(has[i][::-1]) if has[i].any() else -1 for i in range(nd)])
    # lacunas internas (minutos sem barra entre first e last)
    gap_in = np.zeros(nd, int); gap_max = np.zeros(nd, int); gap_0900_1800 = np.zeros(nd, int)
    for i in range(nd):
        if first[i] < 0: continue
        seg = ~has[i, first[i]:last[i] + 1]
        gap_in[i] = seg.sum()
        run = m = 0
        for v in seg:
            run = run + 1 if v else 0
            m = max(m, run)
        gap_max[i] = m
        s2 = ~has[i, max(first[i], 0):min(last[i], 539) + 1]          # ate 17:59
        run = m2 = 0
        for v in s2:
            run = run + 1 if v else 0
            m2 = max(m2, run)
        gap_0900_1800[i] = m2
    # preenche minutos sem negocio com o preco anterior (dentro do pregao do dia)
    C = M["C"].copy()
    for i in range(nd):
        if first[i] < 0: continue
        row = C[i]
        for j in range(first[i] + 1, last[i] + 1):
            if not np.isfinite(row[j]): row[j] = row[j - 1]
    miss = ~has
    for k in ("O", "H", "L"):
        M[k] = np.where(has, M[k], C)
    M["C"] = C
    M["V"] = np.where(has, M["V"], 0.0)
    for k in M:
        for i in range(nd):
            if last[i] >= 0 and last[i] + 1 < NCOL:
                M[k][i, last[i] + 1:] = np.nan                       # depois do ultimo minuto do dia: sem dado
    # ---- exclusoes
    opens_late = first > 5
    gapday = gap_0900_1800 >= 5
    nobars = first < 0
    ok = ~(opens_late | gapday | nobars)
    # ---- rolagem
    dd = pd.DatetimeIndex(days)
    roll = np.zeros(nd, bool)
    if sym == "WINSN":
        for y in (2024, 2025, 2026):
            for m in (2, 4, 6, 8, 10, 12):
                t = wed_near_15(y, m)
                if t in di: roll[di[t]] = True
    else:
        ym = dd.to_period("M")
        for i in range(nd - 1):
            if ym[i] != ym[i + 1]: roll[i] = True
    # gap overnight (aberto do dia vs ultimo close do dia anterior)
    o0 = np.array([M["O"][i, first[i]] if first[i] >= 0 else np.nan for i in range(nd)])
    cl = np.array([M["C"][i, last[i]] if last[i] >= 0 else np.nan for i in range(nd)])
    gap = o0 - np.r_[np.nan, cl[:-1]]
    gap_pct = gap / np.r_[np.nan, cl[:-1]] * 100
    # ---- perfil de spread medido (contrato especifico, SO no periodo em que ele e o contrato liquido: o vencimento distante e ilíquido e tem spread largo)
    #      WIN: WINZ26 liquido desde a rolagem de 2026-08-12; WDO: WDOX26 desde o ultimo pregao de setembro (2026-09-30). Blocos de 15 min.
    prof = np.full(NCOL, np.nan); prof_n = np.zeros(NCOL, int)
    liq_from = {"WINSN": "2026-08-12", "WDOSN": "2026-09-30"}[sym]
    cp = os.path.join(cache, f"{CONTRACT[sym]}_M1.pkl")
    if os.path.exists(cp):
        c = pd.read_pickle(cp)
        c = c[c["tick_ok"] & c["spread_avg_points"].notna() & (c["mod"] >= T0) & (c["mod"] < T0 + NCOL) & (c["day"] >= pd.Timestamp(liq_from)) & (c["day"] <= pd.Timestamp(last_day))]
        blk = (c["mod"] - T0) // 15
        g = c.groupby(blk)["spread_avg_points"]
        med = g.median().reindex(range(NCOL // 15 + 1)); cnt = g.size().reindex(range(NCOL // 15 + 1)).fillna(0)
        prof = np.array([med.get(j // 15, np.nan) for j in range(NCOL)], float)
        prof_n = np.array([cnt.get(j // 15, 0) for j in range(NCOL)], int)
    # ---- divisao cronologica
    idx_ok = np.nonzero(ok)[0]
    cut = idx_ok[int(len(idx_ok) * 0.6)]
    split = np.where(np.arange(nd) < cut, 0, 1)                       # 0 descoberta, 1 validacao
    np.savez_compressed(os.path.join(cache, f"mat_{sym}.npz"), days=np.array([int(t.strftime("%Y%m%d")) for t in dd]),
                        O=M["O"], H=M["H"], L=M["L"], C=M["C"], V=M["V"], miss=miss, ok=ok, roll=roll, opens_late=opens_late,
                        gapday=gapday, nobars=nobars, gap=gap, gap_pct=gap_pct, split=split, first=first, last=last,
                        spread_prof=prof, spread_prof_n=prof_n, dow=dd.dayofweek.to_numpy())
    print(f"=== {sym}: dias {nd}; utilizaveis {ok.sum()}; abre tarde {opens_late.sum()}; lacuna>=5min {gapday.sum()}; rolagens {roll.sum()}")
    print("   dias excluidos:", [str(days[i])[:10] + ("(tarde)" if opens_late[i] else "") + ("(lacuna)" if gapday[i] else "") for i in np.nonzero(~ok)[0]])
    print(f"   descoberta: {int((ok & (split == 0)).sum())} dias ate {str(days[cut - 1])[:10]}; validacao: {int((ok & (split == 1)).sum())} dias desde {str(days[cut])[:10]}")
    r = gap_pct[roll & ok]; n = gap_pct[~roll & ok]
    print(f"   gap overnight % em dia de rolagem: mediana {np.nanmedian(r):.3f}, min {np.nanmin(r):.3f}, max {np.nanmax(r):.3f}; fora de rolagem: mediana abs {np.nanmedian(np.abs(n)):.3f}, p99 {np.nanpercentile(np.abs(n), 99):.3f}")
    print(f"   spread medido no contrato liquido (pts): 09:00-09:15 {prof[0]:.2f} | 10:00-17:00 mediana {np.nanmedian(prof[60:480]):.2f} | 17:45 {prof[525]:.2f} | 18:15 {prof[555]:.2f}; barras por bloco {int(np.median(prof_n[prof_n>0]))}")
    return days, roll, gap_pct


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--cache", required=True)
    ap.add_argument("--last-day", default="2026-10-19")
    a = ap.parse_args()
    for s in ("WINSN", "WDOSN"):
        build(a.cache, s, a.last_day)


if __name__ == "__main__":
    main()
