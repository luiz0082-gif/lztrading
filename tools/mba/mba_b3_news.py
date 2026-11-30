#!/usr/bin/env python3
"""MBA_B3 - estudo de eventos do calendario economico (USD/BRL) sobre WIN$N e WDO$N, dentro do pregao 09:00-17:55 BRT.

  python tools/mba/mba_b3_news.py --cache <cache> --news <pasta NEWS do contrato> --out docs/relatorios/mba/b3/news

HORARIO: event_time_utc do coletor -> BRT = UTC-3 (sem horario de verao). Verificacao impressa: horario BRT do Payroll por regime de horario de verao dos EUA.
UNIDADE: instantes de divulgacao (varios indicadores no mesmo minuto formam UM evento; grupo = primeiro nome que casa na lista de prioridade).
MEDIDAS (a partir da abertura do minuto da divulgacao, so dias utilizaveis, janela que cabe antes das 17:55):
  - REACAO DE VOLATILIDADE: |retorno em h min| / mediana de |retorno em h min| NO MESMO MINUTO DO DIA nos dias sem evento de importancia 3 (razao; teste t em log).
  - REACAO DIRECIONAL: retorno em h min vs SINAL DA SURPRESA (atual - previsao) do indicador principal do grupo; testa se o preco SEGUE a surpresa (sinal*retorno > 0).
    Como o sinal economico depende do indicador (inflacao acima = juros altos), a direcao e testada nos DOIS sentidos e a hipotese e (grupo, ativo, h, sentido).
FDR (BH) sobre todas as hipoteses direcionais; descoberta (60% dos eventos) x validacao (40% finais, por data).
"""
import argparse, glob, os, re, sys, unicodedata
import numpy as np, pandas as pd
sys.path.insert(0, os.path.dirname(__file__))
from mba_b3_struct import Day, EXIT
from mba_b3_slots import tstats, bh
import warnings
warnings.filterwarnings("ignore")
sys.stdout.reconfigure(encoding="utf-8")

PRIO = [("NFP", r"payroll"), ("DESEMPREGO/GANHOS", r"taxa de desemprego|ganho medio por hora"), ("CPI", r"indice de precos ao consumidor|nucleo do indice de precos ao consumidor"),
        ("PPI", r"precos ao produtor"), ("PCE", r"despesas de consumo pessoal"), ("FOMC JUROS", r"taxa-alvo de fundos"), ("FOMC COLETIVA", r"coletiva de imprensa do comite"),
        ("POWELL", r"powell"), ("VAREJO EUA", r"vendas no varejo"), ("ISM", r"\bism\b|instituto de gestao de fornecimento|gestores de compras .* ism|gerentes de compras nao-manufatureiros"),
        ("PMI", r"gerentes de compras|\bpmi\b"), ("PIB EUA", r"\bpib\b|produto interno bruto"), ("JOBLESS", r"subsidio de desemprego"), ("ADP", r"adp"), ("JOLTS", r"jolts"),
        ("ESTOQUE PETROLEO", r"estoques de petroleo"), ("LEILAO TREASURY", r"leilao"), ("CONFIANCA CONSUMIDOR", r"confianca do consumidor"), ("BENS DURAVEIS", r"bens duraveis"),
        ("CASAS", r"casas"), ("FED FILADELFIA/CHICAGO", r"filadelfia|chicago")]


def norm(s):
    return unicodedata.normalize("NFKD", str(s)).encode("ascii", "ignore").decode().lower()


def us_dst(d):
    y = d.year
    mar = pd.Timestamp(y, 3, 1); start = mar + pd.Timedelta(days=(6 - mar.dayofweek) % 7 + 7)
    nov = pd.Timestamp(y, 11, 1); end = nov + pd.Timedelta(days=(6 - nov.dayofweek) % 7)
    return start <= d < end


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--cache", required=True); ap.add_argument("--news", required=True); ap.add_argument("--out", required=True)
    a = ap.parse_args()
    os.makedirs(a.out, exist_ok=True)
    n = pd.concat([pd.read_csv(f, encoding="utf-8", encoding_errors="replace", low_memory=False) for f in sorted(glob.glob(os.path.join(a.news, "news_part*.csv")))])
    n = n[n["currency"].isin(["USD", "BRL"])].copy()
    n["t_utc"] = pd.to_datetime(n["event_time_utc"], format="%Y.%m.%d %H:%M:%S")
    n["t"] = n["t_utc"] - pd.Timedelta(hours=3)                          # BRT
    n["nm"] = n["event_name"].map(norm)
    n["fc"] = pd.to_numeric(n["forecast_value"], errors="coerce"); n["ac"] = pd.to_numeric(n["actual_value"], errors="coerce")
    # evento = instante; grupo = primeiro padrao da lista de prioridade
    def grp(g):
        for nm, pat in PRIO:
            m = g[g["nm"].str.contains(pat, regex=True)]
            if len(m): return nm, m
        return None, None
    ev = []
    for (t, cur), g in n[n["importance"] >= 2].groupby(["t", "currency"]):
        if cur == "USD":
            nm, m = grp(g[g["importance"] == 3] if (g["importance"] == 3).any() else g)
            if nm is None: continue
            main_row = m[m["fc"].notna() & m["ac"].notna()]
            sur = np.nan
            if len(main_row):
                r = main_row.iloc[0]; sur = np.sign(r["ac"] - r["fc"])
            ev.append(dict(t=t, cur=cur, grupo=nm, surpresa=sur, nome=m.iloc[0]["event_name"]))
        else:
            nmx = g.iloc[0]["event_name"]; m = g[g["nm"].str.contains("ipca|copom|pib|producao industrial|vendas no varejo|caged|selic", regex=True)]
            if len(m):
                main_row = m[m["fc"].notna() & m["ac"].notna()]
                sur = np.sign(main_row.iloc[0]["ac"] - main_row.iloc[0]["fc"]) if len(main_row) else np.nan
                ev.append(dict(t=t, cur=cur, grupo="BR " + ("IPCA" if "ipca" in m.iloc[0]["nm"] else "outros"), surpresa=sur, nome=m.iloc[0]["event_name"]))
    E = pd.DataFrame(ev)
    E["day"] = E["t"].dt.normalize(); E["mod"] = E["t"].dt.hour * 60 + E["t"].dt.minute
    nfp = E[E.grupo == "NFP"].copy(); nfp["dst"] = nfp["day"].map(us_dst)
    print("Verificacao de horario: Payroll em BRT por regime dos EUA ->", nfp.groupby("dst")["mod"].agg(lambda x: x.map(lambda v: f"{v//60:02d}:{v%60:02d}").value_counts().to_dict()).to_dict())
    print("eventos por grupo (todos):", E.groupby("grupo").size().sort_values(ascending=False).to_dict())
    rows = []
    for sym in ("WINSN", "WDOSN"):
        D = Day(a.cache, sym)
        dayidx = {int(d): i for i, d in enumerate(D.days)}
        ok = D.ok
        evdays = set(E[E.cur == "USD"].merge(n[n.importance == 3][["t"]].drop_duplicates(), on="t")["day"].dt.strftime("%Y%m%d").astype(int))
        noev = np.array([ok[i] and (int(D.days[i]) not in evdays) for i in range(D.nd)])
        for h in (1, 5, 15, 30, 60):
            base = np.nanmedian(np.abs(np.where(noev[:, None], np.nan, np.nan)), axis=0)       # placeholder
            absr = np.full((D.nd, 570), np.nan)
            for m0 in range(0, 535 - h + 1):
                absr[:, m0] = np.abs(D.C[:, m0 + h - 1] - D.O[:, m0])
            basemed = np.nanmedian(np.where(noev[:, None], absr, np.nan), axis=0)
            for _, e in E.iterrows():
                di = dayidx.get(int(e["day"].strftime("%Y%m%d")))
                if di is None or not ok[di]: continue
                m0 = int(e["mod"]) - 540
                if m0 < 0 or m0 + h - 1 > EXIT: continue
                o = D.O[di, m0]; c = D.C[di, m0 + h - 1]
                if not (np.isfinite(o) and np.isfinite(c)): continue
                rows.append(dict(sym=sym, grupo=e["grupo"], cur=e["cur"], t=e["t"], h=h, ret=c - o, absr=abs(c - o), base=basemed[m0], surpresa=e["surpresa"], split=int(D.split[di])))
    R = pd.DataFrame(rows)
    R["ratio"] = R["absr"] / R["base"].replace(0, np.nan)
    R.to_csv(os.path.join(a.out, "eventos_detalhe.csv"), index=False, encoding="utf-8")
    # ---- reacao de volatilidade
    vr = []
    for (sym, g, h), x in R.groupby(["sym", "grupo", "h"]):
        r = np.log(x["ratio"].replace(0, np.nan).dropna())
        if len(r) < 8: continue
        t = r.mean() / (r.std(ddof=1) / np.sqrt(len(r)))
        vr.append(dict(sym=sym, grupo=g, h=h, n=len(r), razao_mediana=float(np.exp(r.median())), razao_media_geom=float(np.exp(r.mean())), t_log=t))
    V = pd.DataFrame(vr)
    V.to_csv(os.path.join(a.out, "volatilidade_por_grupo.csv"), index=False, encoding="utf-8")
    pd.set_option("display.width", 220)
    print("\nREACAO DE VOLATILIDADE (razao |retorno| / mediana do mesmo minuto em dia sem evento); h=15 min; ordenado por razao:")
    print(V[V.h == 15].sort_values("razao_media_geom", ascending=False).round(2).head(16).to_string(index=False))
    # ---- reacao direcional a surpresa
    dr = []
    for (sym, g, h), x in R[R.surpresa.notna() & (R.surpresa != 0)].groupby(["sym", "grupo", "h"]):
        for sent, sg in (("SEGUE a surpresa", 1), ("CONTRA a surpresa", -1)):
            y = sg * x["surpresa"] * x["ret"]
            d_ = y[x["split"] == 0]; v_ = y[x["split"] == 1]
            if len(d_) < 10: continue
            td = d_.mean() / (d_.std(ddof=1) / np.sqrt(len(d_)))
            tv = v_.mean() / (v_.std(ddof=1) / np.sqrt(len(v_))) if len(v_) >= 5 else np.nan
            from scipy import stats
            dr.append(dict(sym=sym, grupo=g, h=h, sentido=sent, n_d=len(d_), n_v=len(v_), media_d=d_.mean(), t_d=td, p_d=float(stats.t.sf(td, len(d_) - 1)), media_v=v_.mean() if len(v_) else np.nan, t_v=tv))
    Dr = pd.DataFrame(dr)
    Dr["q_d"] = bh(Dr["p_d"].to_numpy())
    Dr["A"] = (Dr.q_d <= 0.05) & (Dr.media_d > 0) & (Dr.media_v > 0) & (Dr.t_v >= 1.65)
    Dr["B"] = (Dr.t_d >= 3) & (Dr.media_v > 0) & (Dr.t_v >= 1.65)
    Dr.to_csv(os.path.join(a.out, "direcional_por_grupo.csv"), index=False, encoding="utf-8")
    print(f"\nREACAO DIRECIONAL: hipoteses {len(Dr)}; FAIXA A {int(Dr.A.sum())}; FAIXA B {int(Dr.B.sum())}")
    print(Dr.sort_values("t_d", ascending=False).head(12).round(3).to_string(index=False))
    print("corr(media descoberta, media validacao) entre hipoteses:", round(Dr[["media_d", "media_v"]].corr().iloc[0, 1], 3))


if __name__ == "__main__":
    main()
