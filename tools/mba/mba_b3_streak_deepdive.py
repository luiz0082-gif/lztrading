#!/usr/bin/env python3
"""MBA_B3 - aprofundamento do candidato "REVERTER apos n barras M5 da mesma cor" (WIN$N).

  python tools/mba/mba_b3_streak_deepdive.py --cache <cache> --out docs/relatorios/mba/b3/extra

Regra (conhecida no fechamento da barra M5 anterior): se as ultimas n barras M5 (09:00..17:55) sao todas altas, VENDE; todas baixas, COMPRA, na abertura da barra
seguinte; sai h minutos depois a mercado (sem stop, sem alvo). Resultado = sinal*(saida-entrada) - custo.
Verificacoes impressas: eventos por dia, dose-resposta (n=3..8), sensibilidade ao custo, por ano, por periodo do dia, por regime de horario de verao dos EUA,
distribuicao de perda (pior evento, percentis), comparacao com o retorno INCONDICIONAL das mesmas barras (excesso), placebo de datas (embaralhar os dias),
e o mesmo teste no contrato WINZ26 (amostra nova, contrato especifico) e no WDO$N.
"""
import argparse, os, sys
import numpy as np, pandas as pd
sys.path.insert(0, os.path.dirname(__file__))
from mba_b3_struct import Day
from mba_b3_slots import CFG
from scipy import stats
import warnings
warnings.filterwarnings("ignore")
sys.stdout.reconfigure(encoding="utf-8")
NB = 107


def us_dst(d):
    y = d.year
    mar = pd.Timestamp(y, 3, 1); start = mar + pd.Timedelta(days=(6 - mar.dayofweek) % 7 + 7)
    nov = pd.Timestamp(y, 11, 1); end = nov + pd.Timedelta(days=(6 - nov.dayofweek) % 7)
    return start <= d < end


def events(D, n, h, fade=True):
    """DataFrame de eventos: dia, barra, hora, sinal, bruto (sinal*(saida-entrada)), bruto_incond (compra), mae (pior excursao contra ate a saida)."""
    o5 = D.O[:, 0:535:5][:, :NB]; c5 = D.C[:, 4:535:5][:, :NB]
    col = np.sign(c5 - o5)
    out = []
    for i in np.nonzero(D.ok)[0]:
        for b in range(n, NB - h // 5):
            w = col[i, b - n:b]
            if (w == 1).all() or (w == -1).all():
                sig = -w[0] if fade else w[0]
                s0 = b * 5
                ent = D.O[i, s0]; ex = D.C[i, s0 + h - 1]
                if not (np.isfinite(ent) and np.isfinite(ex)): continue
                hi = np.nanmax(D.H[i, s0:s0 + h]); lo = np.nanmin(D.L[i, s0:s0 + h])
                mae = (ent - lo) if sig > 0 else (hi - ent)
                out.append((i, b, s0, sig, sig * (ex - ent), ex - ent, mae))
    return pd.DataFrame(out, columns=["dia", "barra", "min", "sinal", "bruto", "compra_bruto", "mae"])


def day_stats(E, D, cost, mask_days):
    g = E[E.dia.isin(np.nonzero(mask_days)[0])].groupby("dia")["bruto"].mean() - cost
    if len(g) < 20: return (len(g), np.nan, np.nan)
    return (len(g), g.mean(), g.mean() / (g.std(ddof=1) / np.sqrt(len(g))))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--cache", required=True); ap.add_argument("--out", required=True)
    a = ap.parse_args()
    os.makedirs(a.out, exist_ok=True)
    D = Day(a.cache, "WINSN"); cost = CFG["WINSN"]["costs"][1]
    dts = pd.to_datetime(D.days.astype(str), format="%Y%m%d")
    yr = dts.year.to_numpy(); dst = np.array([us_dst(d) for d in dts])
    print(f"WIN$N custo base {cost} pts; dias descoberta/validacao {int((D.ok & (D.split==0)).sum())}/{int((D.ok & (D.split==1)).sum())}")
    # ---- dose-resposta
    print("\n1) DOSE-RESPOSTA (REVERTER, h=15 min): resultado liquido medio por dia (media dos eventos do dia)")
    rows = []
    for n in (3, 4, 5, 6, 7, 8):
        E = events(D, n, 15)
        tot = len(E)
        r = {"n_barras": n, "eventos": tot, "dias_com_evento": E.dia.nunique(), "eventos_por_dia_com_evento": round(tot / max(E.dia.nunique(), 1), 2)}
        for nm, k in (("desc", 0), ("val", 1), ("todos", None)):
            m = (D.ok & (D.split == k)) if k is not None else D.ok
            nn, mu, t = day_stats(E, D, cost, m)
            r.update({f"dias_{nm}": nn, f"liq_{nm}": round(mu, 1), f"t_{nm}": round(t, 2)})
        rows.append(r)
    print(pd.DataFrame(rows).to_string(index=False))
    # ---- sensibilidade ao custo (n=6)
    print("\n2) CUSTO (n=6, REVERTER): resultado liquido medio por dia, todos os dias")
    for h in (5, 15, 30):
        E = events(D, 6, h)
        s = []
        for c in (0, 5, 10, 15, 20, 30):
            nn, mu, t = day_stats(E, D, c, D.ok)
            s.append(f"custo {c}: {mu:6.1f} (t={t:4.1f})")
        print(f"  h={h:2d} min | bruto medio por evento {E.bruto.mean():6.1f} pts | " + " | ".join(s))
    # ---- por ano / periodo do dia / regime EUA (n=6, h=15)
    E = events(D, 6, 15)
    E["ano"] = yr[E.dia]; E["dst"] = dst[E.dia]
    E["hora"] = (540 + E["min"]) // 60
    E["liq"] = E.bruto - cost
    def grp(col, label):
        g = E.groupby(col).agg(eventos=("liq", "size"), dias=("dia", "nunique"), liq_medio=("liq", "mean"), pct_favoravel=("bruto", lambda x: 100 * (x > 0).mean()))
        # t por dia
        tt = {}
        for k_, x in E.groupby(col):
            d = x.groupby("dia")["liq"].mean()
            tt[k_] = d.mean() / (d.std(ddof=1) / np.sqrt(len(d))) if len(d) > 2 else np.nan
        g["t_dia"] = pd.Series(tt)
        print(f"\n3) {label} (n=6, REVERTER, h=15):"); print(g.round(2).to_string())
    grp("ano", "POR ANO"); grp("hora", "POR HORA DO DIA (BRT, hora de entrada)"); grp("dst", "REGIME DOS EUA (True = horario de verao)")
    # ---- risco: distribuicao
    print("\n4) RISCO (n=6, REVERTER, h=15, sem stop): distribuicao do resultado liquido por evento (pts) e da pior excursao contra a posicao")
    print("  liquido percentis 1/5/25/50/75/95/99:", np.round(np.percentile(E.liq, [1, 5, 25, 50, 75, 95, 99]), 1).tolist(), "| pior:", round(E.liq.min(), 1), "| melhor:", round(E.liq.max(), 1))
    print("  excursao contra (MAE) percentis 50/90/99/max:", np.round(np.percentile(E.mae, [50, 90, 99]), 1).tolist(), round(E.mae.max(), 1))
    print(f"  taxa de acerto bruta: {100*(E.bruto>0).mean():.1f}%  | eventos {len(E)} em {E.dia.nunique()} dias")
    # ---- excesso vs incondicional: para o MESMO conjunto de barras de entrada, retorno medio da COMPRA em 15 min (deriva)
    unc = []
    for i in np.nonzero(D.ok)[0]:
        for s0 in range(30, 500, 5):
            ent = D.O[i, s0]; ex = D.C[i, s0 + 14]
            if np.isfinite(ent) and np.isfinite(ex): unc.append(ex - ent)
    print(f"\n5) DERIVA: retorno medio incondicional (compra, 15 min, todas as barras M5) = {np.mean(unc):+.2f} pts por operacao. Eventos de alta (vende): compra_bruto medio {E[E.sinal<0].compra_bruto.mean():+.1f}; eventos de baixa (compra): {E[E.sinal>0].compra_bruto.mean():+.1f}")
    # ---- placebo: embaralhar quais dias recebem os eventos
    rng = np.random.default_rng(11)
    okd = np.nonzero(D.ok)[0]
    obs = day_stats(E, D, cost, D.ok)[1]
    sims = []
    # placebo de datas: trocar o dia de cada evento por outro dia aleatorio mantendo o minuto e o sinal (entra no mesmo horario, direcao igual, outro dia)
    for it in range(300):
        perm = rng.permutation(okd)
        mp = dict(zip(okd, perm))
        vals = []
        for dia, grp_ in E.groupby("dia"):
            j = mp[dia]
            res = []
            for _, r in grp_.iterrows():
                s0 = int(r["min"])
                ent = D.O[j, s0]; ex = D.C[j, s0 + 14]
                if np.isfinite(ent) and np.isfinite(ex): res.append(r["sinal"] * (ex - ent) - cost)
            if res: vals.append(np.mean(res))
        sims.append(np.mean(vals))
    sims = np.array(sims)
    print(f"\n6) PLACEBO de datas (mesmos horarios e direcoes aplicados a OUTROS dias, 300x): real {obs:.1f} | placebo media {sims.mean():.1f} +- {sims.std():.1f} | percentil do real: {100*(sims<obs).mean():.1f}%")
    # ---- outros ativos / contrato (amostra nova)
    for sym, label in (("WDOSN", "WDO$N (outro ativo)"),):
        D2 = Day(a.cache, sym); c2 = CFG[sym]["costs"][1]
        r = []
        for n in (5, 6, 7):
            E2 = events(D2, n, 15)
            nn, mu, t = day_stats(E2, D2, c2, D2.ok)
            r.append(f"n={n}: eventos {len(E2)}, liq medio/dia {mu:.2f} (t={t:.2f})")
        print(f"\n7) {label}, REVERTER h=15, custo {c2}: " + " | ".join(r))


if __name__ == "__main__":
    main()
