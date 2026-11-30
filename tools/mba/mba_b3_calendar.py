#!/usr/bin/env python3
"""MBA_B3 - efeitos de calendario no dia (dia da semana, virada de mes, vencimentos, vespera/pos feriado) e relacao WIN x WDO (lead-lag).

  python tools/mba/mba_b3_calendar.py --cache <cache> --out docs/relatorios/mba/b3/calendar

Calendario: resultado liquido (abertura -> 17:55, COMPRA e VENDA) por grupo de dias vs resto; excesso = grupo - resto (remove deriva).
  Vencimentos: WIN = quarta-feira mais proxima do dia 15 dos meses pares (e semana desse vencimento); WDO = primeiro pregao do mes; opcoes
  sobre acoes = 3a sexta-feira do mes (dia e semana). Feriado: pregao imediatamente antes/depois de um intervalo de >= 2 dias uteis sem pregao.
Lead-lag: retornos percentuais em blocos nao sobrepostos de k minutos; regressao de y(t..t+k) em x(t-k..t) com erro-padrao agrupado por dia.
"""
import argparse, os, sys
import numpy as np, pandas as pd
sys.path.insert(0, os.path.dirname(__file__))
from mba_b3_struct import Day, EXIT
from mba_b3_slots import tstats, bh, CFG, wilson
import warnings
warnings.filterwarnings("ignore")
sys.stdout.reconfigure(encoding="utf-8")


def third_friday(y, m):
    d = pd.Timestamp(y, m, 1)
    f = d + pd.Timedelta(days=(4 - d.dayofweek) % 7)
    return f + pd.Timedelta(days=14)


def wed_near_15(y, m):
    d = pd.Timestamp(y, m, 15)
    cands = [d + pd.Timedelta(days=o) for o in range(-3, 4) if (d + pd.Timedelta(days=o)).dayofweek == 2]
    return min(cands, key=lambda c: abs((c - d).days))


def groups(dts):
    n = len(dts)
    g = {}
    dow = dts.dayofweek.to_numpy()
    for i, nm in enumerate(["segunda", "terca", "quarta", "quinta", "sexta"]):
        g[f"dia da semana: {nm}"] = dow == i
    ym = dts.to_period("M")
    last = np.array([i == n - 1 or ym[i] != ym[i + 1] for i in range(n)])
    first = np.array([i == 0 or ym[i] != ym[i - 1] for i in range(n)])
    g["ultimo pregao do mes"] = last
    g["primeiro pregao do mes"] = first
    g["3 ultimos pregoes do mes"] = np.array([any(last[min(n - 1, i + k)] and ym[min(n - 1, i + k)] == ym[i] for k in range(3)) for i in range(n)])
    g["3 primeiros pregoes do mes"] = np.array([any(first[max(0, i - k)] and ym[max(0, i - k)] == ym[i] for k in range(3)) for i in range(n)])
    # vencimentos
    wed = set(wed_near_15(y, m) for y in (2024, 2025, 2026) for m in (2, 4, 6, 8, 10, 12))
    g["dia do vencimento do WIN"] = np.array([d in wed for d in dts])
    wk = {(w - pd.Timedelta(days=w.dayofweek)) for w in wed}
    g["semana do vencimento do WIN"] = np.array([(d - pd.Timedelta(days=d.dayofweek)) in wk for d in dts])
    tf = set(third_friday(y, m) for y in (2024, 2025, 2026) for m in range(1, 13))
    g["3a sexta-feira (opcoes)"] = np.array([d in tf for d in dts])
    tfw = {(w - pd.Timedelta(days=w.dayofweek)) for w in tf}
    g["semana de vencimento de opcoes"] = np.array([(d - pd.Timedelta(days=d.dayofweek)) in tfw for d in dts])
    # feriados: intervalos de >= 2 dias uteis sem pregao
    bd = np.busday_count(dts[:-1].values.astype("datetime64[D]"), dts[1:].values.astype("datetime64[D]"))
    pre = np.r_[bd > 1, False]
    post = np.r_[False, bd > 1]
    g["vespera de feriado"] = pre
    g["pregao apos feriado"] = post
    return g


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--cache", required=True); ap.add_argument("--out", required=True)
    a = ap.parse_args()
    os.makedirs(a.out, exist_ok=True)
    rows = []
    for sym in ("WINSN", "WDOSN"):
        D = Day(a.cache, sym)
        cost = CFG[sym]["costs"][1]
        dts = pd.to_datetime(D.days.astype(str), format="%Y%m%d")
        ret = D.cl - D.o0                                           # compra, abertura -> 17:55
        rngd = D.rng_day
        sp = D.split
        gr = groups(dts)
        for nm, m0 in gr.items():
            m0 = m0 & D.ok & np.isfinite(ret)
            if m0.sum() < 20: continue
            rest = D.ok & np.isfinite(ret) & ~m0
            for lado, sg in (("COMPRA", 1), ("VENDA", -1)):
                y = sg * ret - cost
                rec = dict(sym=CFG[sym]["name"], grupo=nm, lado=lado)
                for per, k in (("d", 0), ("v", 1)):
                    mk = (sp == k)
                    n, mean, sd, t, p = tstats(np.where(m0, y, np.nan)[None, :], mk)
                    mu_rest = np.nanmean(np.where(rest & mk, sg * ret, np.nan))
                    exc = np.where(m0, sg * ret - mu_rest, np.nan)
                    n2, mx, sx, tx, px = tstats(exc[None, :], mk)
                    rec.update({f"n_{per}": int(n[0]), f"liq_{per}": mean[0], f"t_{per}": t[0], f"p_{per}": p[0], f"exc_{per}": mx[0], f"t_exc_{per}": tx[0]})
                # amplitude do dia (volatilidade) do grupo vs resto
                rec["amplitude_grupo"] = float(np.nanmean(np.where(m0, rngd, np.nan))); rec["amplitude_resto"] = float(np.nanmean(np.where(rest, rngd, np.nan)))
                rows.append(rec)
    df = pd.DataFrame(rows)
    # FDR sobre p da descoberta (resultado liquido >0) e criterio de validacao
    df["q_d"] = bh(df["p_d"].to_numpy())
    df["A"] = (df.q_d <= 0.05) & (df.liq_d > 0) & (df.t_exc_d >= 2) & (df.exc_d > 0) & (df.liq_v > 0) & (df.t_v >= 1.65) & (df.exc_v > 0)
    df["B"] = (df.liq_d > 0) & (df.t_exc_d >= 3) & (df.exc_d > 0) & (df.liq_v > 0) & (df.t_v >= 1.65) & (df.exc_v > 0)
    df.to_csv(os.path.join(a.out, "calendario_completo.csv"), index=False, encoding="utf-8")
    pd.set_option("display.width", 250); pd.set_option("display.max_columns", 40)
    print(f"hipoteses de calendario: {len(df)}; FAIXA A {int(df.A.sum())}; FAIXA B {int(df.B.sum())}")
    cols = ["sym", "grupo", "lado", "n_d", "liq_d", "t_exc_d", "n_v", "liq_v", "t_v", "q_d", "A", "B"]
    print(df.sort_values("t_exc_d", ascending=False)[cols].head(14).round(3).to_string(index=False))
    # amplitude por dia da semana (descritivo)
    for sym in ("WINSN", "WDOSN"):
        D = Day(a.cache, sym); dts = pd.to_datetime(D.days.astype(str), format="%Y%m%d")
        s = pd.Series(D.rng_day[D.ok], index=dts[D.ok]); print(sym, "amplitude media do dia por dia da semana:", s.groupby(s.index.dayofweek).mean().round(1).to_dict())
    # ---------------- lead-lag WIN x WDO ----------------
    Dw, Dd = Day(a.cache, "WINSN"), Day(a.cache, "WDOSN")
    assert (Dw.days == Dd.days).all()
    ok = Dw.ok & Dd.ok
    ll = []
    for k in (1, 3, 5, 15, 30):
        xs, ys, xs2, ys2, dayid = [], [], [], [], []
        for i in np.nonzero(ok)[0]:
            cw = Dw.C[i, :EXIT + 1]; cd = Dd.C[i, :EXIT + 1]
            nb = (EXIT + 1) // k
            bw = cw[k - 1::k][:nb]; bd_ = cd[k - 1::k][:nb]                     # fechamento de cada bloco
            rw = np.diff(np.r_[cw[0], bw]) / bw.clip(1) * 100; rd = np.diff(np.r_[cd[0], bd_]) / bd_.clip(1) * 100
            xs.append(rd[:-1]); ys.append(rw[1:]); xs2.append(rw[:-1]); ys2.append(rd[1:]); dayid.append(np.full(len(rd) - 1, i))
        X = np.concatenate(xs); Y = np.concatenate(ys); X2 = np.concatenate(xs2); Y2 = np.concatenate(ys2); G = np.concatenate(dayid)
        for lab, xx, yy in (("WDO(t-k) -> WIN(t)", X, Y), ("WIN(t-k) -> WDO(t)", X2, Y2)):
            m = np.isfinite(xx) & np.isfinite(yy)
            xx, yy, gg = xx[m], yy[m], G[m]
            b = (xx * yy).sum() / (xx * xx).sum()
            res = yy - b * xx
            # erro padrao agrupado por dia
            sc = pd.Series(xx * res).groupby(gg).sum()
            se = np.sqrt((sc ** 2).sum()) / (xx * xx).sum()
            r = np.corrcoef(xx, yy)[0, 1]
            # por periodo
            half = {}
            for nm, mk in (("d", Dw.split[gg] == 0), ("v", Dw.split[gg] == 1)):
                xx2, yy2, g2 = xx[mk], yy[mk], gg[mk]
                b2 = (xx2 * yy2).sum() / (xx2 * xx2).sum(); res2 = yy2 - b2 * xx2
                se2 = np.sqrt((pd.Series(xx2 * res2).groupby(g2).sum() ** 2).sum()) / (xx2 * xx2).sum()
                half[nm] = (b2, b2 / se2)
            ll.append(dict(bloco_min=k, relacao=lab, n=len(xx), corr=r, beta=b, t_agrupado=b / se, beta_d=half["d"][0], t_d=half["d"][1], beta_v=half["v"][0], t_v=half["v"][1]))
    L = pd.DataFrame(ll)
    L.to_csv(os.path.join(a.out, "leadlag_wdo_win.csv"), index=False, encoding="utf-8")
    print("\nlead-lag (retorno % em blocos nao sobrepostos; beta e t agrupados por dia):")
    print(L.round(4).to_string(index=False))
    # correlacao contemporanea
    for k in (1, 5, 15):
        a_ = []; b_ = []
        for i in np.nonzero(ok)[0]:
            cw = Dw.C[i, :EXIT + 1]; cd = Dd.C[i, :EXIT + 1]
            a_.append(np.diff(cw[k - 1::k])); b_.append(np.diff(cd[k - 1::k]))
        a_ = np.concatenate(a_); b_ = np.concatenate(b_)
        mk = np.isfinite(a_) & np.isfinite(b_); a_, b_ = a_[mk], b_[mk]
        print(f"correlacao contemporanea WIN x WDO, bloco {k} min: {np.corrcoef(a_, b_)[0, 1]:+.3f}")


if __name__ == "__main__":
    main()
