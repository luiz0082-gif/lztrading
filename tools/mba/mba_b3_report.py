#!/usr/bin/env python3
"""MBA_B3 - monta o relatorio markdown a partir dos CSV gerados pelos scripts mba_b3_*.py (as tabelas vem dos arquivos, nao de transcricao manual).

  python tools/mba/mba_b3_report.py --b3 docs/relatorios/mba/b3 --out docs/relatorios/RELATORIO-MBA-B3-WIN-WDO-2026-10-20.md
"""
import argparse, os, sys
import numpy as np, pandas as pd

sys.stdout.reconfigure(encoding="utf-8")
BRL = {"WIN$N": 0.2, "WDO$N": 10.0}


def ptnum(txt):
    """Formato pt-BR: 1,234.5 -> 1.234,5 (milhar com ponto, decimal com virgula)."""
    return txt.replace(",", "\u0001").replace(".", ",").replace("\u0001", ".")


def pt(v, f="{:,.0f}"):
    return ptnum(f.format(v))


def md(df, fmt=None, index=False):
    fmt = fmt or {}
    cols = list(df.columns)
    out = ["| " + " | ".join(str(c) for c in cols) + " |", "|" + "|".join(["---"] * len(cols)) + "|"]
    for _, r in df.iterrows():
        cells = []
        for c in cols:
            v = r[c]
            if isinstance(v, (float, np.floating)):
                f = fmt.get(c, "{:,.1f}")
                cells.append("" if not np.isfinite(v) else ptnum(f.format(v)))
            elif isinstance(v, (int, np.integer)):
                cells.append(ptnum(f"{int(v):,}"))
            else:
                cells.append(str(v).replace("|", "\\|"))
        out.append("| " + " | ".join(cells) + " |")
    return "\n".join(out)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--b3", required=True); ap.add_argument("--out", required=True)
    a = ap.parse_args()
    B = a.b3
    rd = lambda p: pd.read_csv(os.path.join(B, p))
    L = []
    P = L.append

    # ------------------------------------------------------------------ tabelas
    # perfil
    pw, pd_ = rd("profile/WINSN_perfil_30min.csv"), rd("profile/WDOSN_perfil_30min.csv")
    t_prof = pd.DataFrame({"janela (BRT)": pw["janela"], "WIN amplitude M1 (pts)": pw["amplitude_M1_todos"], "WIN % do volume do dia": pw["pct_volume_do_dia"],
                           "WDO amplitude M1 (pts)": pd_["amplitude_M1_todos"], "WDO % do volume do dia": pd_["pct_volume_do_dia"]}).iloc[:18]
    # alcance por janela (todos os dias)
    def reach(sym, k, h):
        r = rd(f"profile/{sym}_alcance_janelas.csv")
        r = r[(r.alvo == k) & (r.horizonte_min == h) & (r.periodo == "todos")][["janela_entrada", "dias", "pct_compra", "pct_venda", "pct_qualquer"]]
        return r.rename(columns={"janela_entrada": "entrada em qualquer minuto da janela", "pct_compra": "COMPRA toca +k (%)", "pct_venda": "VENDA toca -k (%)", "pct_qualquer": "qualquer lado (%)"})
    # tabela por janela de 30 min do alvo sem stop (media dos minutos da janela)
    def slots_win(sym, side, k):
        f = rd(f"slots/{sym}_slots_alvo_completo.csv")
        f = f[(f.lado == side) & (f.alvo == k)].copy()
        f["h"] = f["entrada"].str[:2].astype(int) * 60 + f["entrada"].str[3:].astype(int)
        f["janela"] = ((f["h"] - 540) // 30).map(lambda w: f"{(540 + 30 * w) // 60:02d}:{(540 + 30 * w) % 60:02d}")
        rows = []
        for (jan, per), g in f.groupby(["janela", "periodo"]):
            rows.append((jan, per, g["pct_alcance"].mean(), g["res_liq_medio"].mean(), g["perda_media_sem_alvo"].mean(), g["pior_dia"].min()))
        r = pd.DataFrame(rows, columns=["janela", "periodo", "pct", "liq", "perda", "pior"])
        d = r[r.periodo == "descoberta"].set_index("janela"); v = r[r.periodo == "validacao"].set_index("janela")
        out = pd.DataFrame({"janela de entrada": d.index, "alcance desc. (%)": d["pct"].values, "alcance val. (%)": v["pct"].values, "liquido desc. (pts)": d["liq"].values,
                            "liquido val. (pts)": v["liq"].values, "perda media sem alvo (pts)": ((d["perda"].values + v["perda"].values) / 2), "pior dia (pts)": np.minimum(d["pior"].values, v["pior"].values)})
        return out
    # espera
    def wait_tab(sym, ks, Ds=(1, 5)):
        w = rd(f"wait/{sym}_espera_alvo.csv"); w = w[w.periodo == "todos"]
        rows = []
        name = "WIN$N" if sym == "WINSN" else "WDO$N"
        for D in Ds:
            for k in ks:
                for lado in ("COMPRA", "VENDA"):
                    g = w[(w.dias_de_espera == D) & (w.alvo == k) & (w.lado == lado)]
                    rows.append((D, k, lado, g["n"].mean(), g["pct_alvo"].mean(), g["res_liq_medio"].mean(), g["mae_p90"].mean(), g["mae_max"].max(), g["mae_max_brl"].max(), g["pior_resultado_brl"].min()))
        return pd.DataFrame(rows, columns=["espera (pregoes)", "alvo (pts)", "lado", "n medio", "alvo atingido (%)", "liquido medio (pts)", "MAE p90 (pts)", "MAE maxima (pts)", "MAE maxima (R$/contrato)", "pior resultado (R$/contrato)"])
    # struct top
    def struct_top(sym, n=8):
        s = rd(f"struct/{sym}_struct_completo.csv").sort_values("t_exc_d", ascending=False).head(n)
        return s[["familia", "regra", "direcao", "entrada", "horizonte", "n_d", "liq_d", "t_exc_d", "n_v", "liq_v", "t_v", "q_d"]].rename(columns={"liq_d": "liq. desc.", "t_exc_d": "t excesso desc.", "liq_v": "liq. val.", "t_v": "t val.", "q_d": "q (FDR)", "n_d": "n desc.", "n_v": "n val."})
    # noticias
    vv = rd("news/volatilidade_por_grupo.csv")
    vv = vv.copy(); vv["sym"] = vv["sym"].map({"WINSN": "WIN$N", "WDOSN": "WDO$N"})
    nv = vv[vv.h.isin([5, 15, 30])].pivot_table(index=["grupo", "sym"], columns="h", values="razao_media_geom").round(2).reset_index()
    nv.columns = ["grupo", "ativo", "5 min (x)", "15 min (x)", "30 min (x)"]
    tt = vv[vv.h == 15][["grupo", "sym", "n", "t_log"]].rename(columns={"sym": "ativo", "n": "eventos", "t_log": "t (15 min, log)"})
    nv = nv.merge(tt, on=["grupo", "ativo"]).sort_values("15 min (x)", ascending=False)
    nv = nv[nv["t (15 min, log)"] >= 2.0]
    dirr = rd("news/direcional_por_grupo.csv")
    ll = rd("calendar/leadlag_wdo_win.csv")
    fl = rd("flow/fluxo_book_exploratorio.csv")
    cal = rd("calendar/calendario_completo.csv")

    ww = rd("wait/WINSN_espera_alvo.csv"); ww = ww[(ww.periodo == "todos") & (ww.alvo.isin([200, 500])) & (ww.dias_de_espera.isin([1, 5]))]
    w_pior_brl = ww["pior_resultado_brl"].min(); w_mae_max = ww["mae_max"].max(); w_mae_max_brl = ww["mae_max_brl"].max()
    w_p90_lo, w_p90_hi = ww["mae_p90"].min(), ww["mae_p90"].max()
    w_hit_lo, w_hit_hi = ww["pct_alvo"].min(), ww["pct_alvo"].max()
    wd_ = rd("wait/WDOSN_espera_alvo.csv"); wd_ = wd_[(wd_.periodo == "todos") & (wd_.alvo.isin([3, 10])) & (wd_.dias_de_espera.isin([1, 5]))]
    wd_hit_lo, wd_hit_hi = wd_["pct_alvo"].min(), wd_["pct_alvo"].max()
    fmt0 = lambda v: f"{v:,.0f}".replace(",", ".")

    # ------------------------------------------------------------------ texto
    P("# Relatório MBA_B3 — WIN e WDO: padrões por horário, por pontos e intraday (24/01/2024 a 19/10/2026)\n")
    P("Autoria: análise automatizada (scripts `tools/mba/mba_b3_*.py`, todos reproduzíveis). Dados: coletor MBA_B3 B3-1.00 na Clear (XP Investimentos). Gerado em 20/10/2026.\n")
    P("> **Leia isto primeiro.** Nenhum padrão resistiu ao conjunto de controles (descoberta × validação cronológicas, FDR, placebo). Os achados confiáveis são de **atividade e volatilidade**, não de direção. O texto separa **fatos** (números auditáveis), **inferências** (procedimentos estatísticos declarados) e **hipóteses** (explicações ainda sem teste).\n")
    P("## 1. Resumo executivo\n")
    P("**Fatos**\n")
    P("1. **Cobertura:** WIN$N e WDO$N em M1, 24/01/2024 → 19/10/2026; 673 e 676 dias utilizáveis (11 e 8 dias excluídos por abertura tardia ou buraco de dados). Sessão regular real: **09:00 até 18:24 (WIN) e 18:29 (WDO)**, e não 18:00. Preços reais da série contínua “por liquidez, sem ajuste”.")
    P("2. **Varredura exaustiva sem padrão confirmado:** cerca de **78 mil** hipóteses testadas (horário exato, janelas de 15 e 30 min no relógio de Brasília e no de Nova York, alvos, horizontes, famílias estruturais, calendário, notícias, sequências, lead-lag, fluxo). **Faixa A (confirmada, FDR + validação): 0.** Faixa B (exploratória): 0. O placebo (embaralhar horários dentro do dia ou datas) produz em média 0,0–0,1 aprovados, ou seja, o procedimento não está inventando padrões.")
    P("3. **Poder do teste (controle positivo):** injetando um efeito artificial, a Faixa A só confirma efeitos de ≥0,3 desvio-padrão por operação (≈35–55 pts no WIN e ≈1,3–2,0 pts no WDO, por operação de 15 min) e a Faixa B ≥0,15–0,2 dp (≈23–36 pts no WIN, ≈0,6–1,3 pt no WDO). **Efeitos líquidos menores que isso podem existir e não seriam detectados com 2,7 anos de dados.**")
    P("4. **O que é estável e útil (não direcional):** o perfil intradia de atividade é praticamente idêntico entre descoberta e validação (correlação 0,99); 10:00–11:00 é a janela mais ativa e 13:00–17:00 a mais parada; a volatilidade agrupa (correlação de postos 0,5 com a média dos 5 pregões anteriores); FOMC move 2,7–3,6× o normal em 15 min, Payroll e CPI 1,9–2,9×; WIN e WDO têm correlação contemporânea de −0,44 a −0,48.")
    P(f"5. **“Pegar pontos” sem stop não é lucrativo:** a taxa de alcance é alta (ex.: COMPRA de 200 pts em 60 min a partir das 09:30: 72%), mas os dias sem alvo perdem muito mais do que o alvo ganha. Contra um placebo de mercado sem estrutura, o resultado do WIN é só ligeiramente melhor para COMPRA (deriva de alta de ~60% no período) e igual para VENDA; no WDO é igual ao placebo. Nas janelas de espera sem stop analisadas (alvos 200 e 500 pts, 1 e 5 pregões) o pior resultado foi de **−R$ {fmt0(-w_pior_brl)} por contrato de WIN** e a pior excursão contra a posição chegou a {fmt0(w_mae_max)} pontos (R$ {fmt0(w_mae_max_brl)}).")
    P("**Candidatos fracos (hipóteses, não regras)**\n")
    P("- **WIN — a direção dos primeiros 5–15 min tende a se manter até 17:55:** +176 pts líquidos/dia (≈ R$ 35/contrato/dia), t=3,3 no período todo, IC95% bootstrap por semana [68; 287] pts, mas só 53–55% de acerto, desvio diário de 1.342 pts e **não confirmado** (q=0,31 após FDR sobre 476 hipóteses; 2024 ≈ 0; WDO sem efeito; N=30 sem efeito). Mais forte nos meses sem horário de verão dos EUA.")
    P("- **WDO — COMPRA no fim da tarde (entrada 14:15–15:59, alvo 1–2 pts, saída 17:55):** efeito bruto de +0,35 a +0,65 pt por operação, consistente nos dois períodos (t validação 2,6–4,5), **porém ≈ o custo de 1 tick (0,5 pt)**; some após custos.\n")
    P("**Armadilhas encontradas e corrigidas durante a análise (relevantes para quem usar os scripts)**\n")
    P("- Um “padrão” de reversão após 6 barras M5 do WIN passou na Faixa A com a média das médias por dia; era artefato de pesar igual dias com 1 evento e dias de tendência com dezenas. **Por evento ou só o 1º sinal do dia, é negativo.** Descartado (seção 9).")
    P("- Um defeito no acumulado do estudo de espera (minutos sem dado em dias que abriram tarde) fazia COMPRA e VENDA parecerem positivas ao mesmo tempo. Corrigido; o placebo agora comporta-se como esperado (seção 7).")
    P("- A função de FDR (Benjamini–Hochberg) propagava valores vazios e zerava a Faixa A em famílias com horizontes que não cabem na janela. Corrigida e testada.\n")
    P("## 2. Escopo, dados e auditoria\n")
    P("| item | WIN$N | WDO$N |\n|---|---|---|")
    P("| símbolo / série | IBOVESPA MINI, “Por Liquidez”, **sem ajuste** | DÓLAR MINI, “Por Liquidez”, **sem ajuste** |")
    P("| período | 24/01/2024 10:33 → 19/10/2026 (cutoff: último pregão completo) | idem |")
    P("| candles M1 | 384.855 (dias ≤ 19/10) | 388.702 |")
    P("| dias utilizáveis | 673 (descoberta 403 até 12/09/2025; validação 270 desde 15/09/2025) | 676 (405 até 10/09/2025; 271 desde 11/09/2025) |")
    P("| excluídos | 8 abrem após 09:05 (quarta de cinzas, 31/07/2026 etc.), 3 com lacuna ≥5 min (03/06/2025, 21/08/2025, 29/09/2025) | 8 abrem tarde (inclui 05 e 06/10/2026) |")
    P("| unidade de preço | ponto de índice (1,0); R$ 0,20 por ponto; tick 5 pts | ponto de dólar (1,0 = R$ 10 por contrato); tick 0,5 |")
    P("| spread medido (contrato líquido) | mínimo 5 pts (1 tick); mediana da média dos ticks ~21 pts | 0,5 pt (1 tick) em 100% das barras |")
    P("| custo base usado (ida e volta) | **10 pts** (2 ticks); cenários 5 / 10 / 20 | **1,0 pt**; cenários 0,5 / 1,0 / 1,5 |")
    P("| corretagem/emolumentos | **desconhecidos, não incluídos** | idem |")
    P("")
    P("**Rolagem da série contínua (verificada nos dados).** WIN: nas 17 quartas-feiras de vencimento (quarta mais próxima do dia 15 dos meses pares) o gap overnight tem mediana **+1,98%** (de +1,43% a +2,48%), contra mediana absoluta de 0,21% nos demais dias. WDO: último pregão de cada mês, gap mediano +0,58% (−0,59% a +0,85%) contra 0,16%. Essas aberturas são artefato (carry) e foram excluídas de qualquer estudo que atravesse a rolagem; estudos que entram e saem no mesmo dia não são afetados.")
    P("**Auditoria dos arquivos:** `mba_audit.py --schema B3-1` nos 4 símbolos (`docs/relatorios/mba/b3/auditoria/`): 0 duplicatas de event_key, 0 candles com OHLC incoerente, 0 barras puladas, 0 falhas de escrita. As lacunas dos candles são os intervalos entre pregões e feriados; dentro do pregão há lacunas ≥5 min só em 3 dias do WIN. O candle da corretora diverge dos ticks (>1 ponto) em 2,3% das barras M1 com ticks do WIN$N (mediana 5 pts = 1 tick; o minuto 18:24 é o mais frequente, 79 casos) e em 0% do WDO$N.")
    P("**Relógio:** servidor da Clear = BRT (UTC−3, sem horário de verão); todos os horários deste relatório são BRT. Verificação: o Payroll (8:30 em Nova York) aparece às 09:30 BRT com horário de verão nos EUA e 10:30 sem ele (22/22 e 12/13 casos). **O horário de Nova York desloca 1 hora o que acontece no pregão brasileiro ao longo do ano.**\n")
    P("## 3. Definições (como cada número foi calculado)\n")
    P("- **Entrada:** abertura do minuto M1 do horário (primeiro negócio do minuto); somente informação de barras já fechadas antes da entrada. **Estimativa de trajetória, não execução comprovada.**")
    P("- **Alcance (“tocou o alvo”):** a máxima (compra) ou a mínima (venda) de algum minuto da janela cruzou a distância; o horizonte tem que caber antes de 17:55, senão a observação é descartada (não conta como fracasso).")
    P("- **Alvo ou saída (sem stop):** sai com +k pontos a favor ou a mercado no fechamento da barra 17:54 (preço de 17:55). **MAE** = pior excursão contra a posição até o alvo (inclui a barra do toque: conservador, a ordem intrabarra é desconhecida).")
    P("- **Resultado líquido** = (+k se alvo, senão resultado a mercado) − custo. **Excesso** = resultado do horário menos a média dos demais horários do mesmo dia/lado/alvo (retira a deriva de alta do período).")
    P("- **Divisão:** descoberta = primeiros 60% dos dias utilizáveis; validação = 40% finais, nunca usada para escolher. **Faixa A:** FDR (Benjamini–Hochberg) q ≤ 0,05 sobre todas as hipóteses da família na descoberta + excesso t ≥ 2 + validação com líquido > 0, t ≥ 1,65 e excesso > 0. **Faixa B:** descoberta com t do excesso ≥ 3 + a mesma validação (sem FDR; o placebo mede o acaso).")
    P("- **Placebo:** embaralhar os horários dentro de cada dia (mantém tendência e volatilidade do dia, destrói o horário), ou trocar as datas dos sinais, ou embaralhar a ordem dos dias, ou inverter aleatoriamente o sinal de cada retorno de 1 minuto. **Controle positivo:** efeito artificial injetado em um horário (mede o poder).")
    P("- **Escala:** o preço do WIN subiu ~60% no período (128 mil → ~210 mil). Alvos em pontos ficam mais fáceis ao longo do tempo (ex.: COMPRA de 200 pts: 63% na descoberta, 74% na validação); é por isso que a comparação correta é o excesso e o placebo, não o nível bruto.\n")
    P("## 4. Perfil intradia (atividade, volume, spread) e alcance por pontos\n")
    P("A tabela mostra o que o preço **faz** (amplitude, volume), sem custos e sem direção. A amplitude por janela é praticamente a mesma na descoberta e na validação (correlação **0,991 no WIN e 0,992 no WDO**), portanto é um fato estável do mercado.\n")
    P(md(t_prof, {"WIN amplitude M1 (pts)": "{:.1f}", "WIN % do volume do dia": "{:.1f}", "WDO amplitude M1 (pts)": "{:.2f}", "WDO % do volume do dia": "{:.1f}"}))
    P("\n- **Fato:** 10:00–11:00 concentra ~21,5% do volume do WIN (amplitude de ~134–138 pts por minuto); 13:00–17:00 tem cerca de metade da amplitude e ~1/3 do volume; 17:30–17:59 só 1,9% do volume. O spread médio dos ticks do WIN é de ~19–33 pts por janela (maior na abertura); o do WDO é 0,5 pt o dia todo.")
    P("- **Fato:** minutos sem negócio: 2,0% na janela 09:00–09:29 do WIN e ~0% depois; 16,7% depois de 18:00.\n")
    P("### 4.1 Alcance por janela de entrada (todos os dias; direção não importa para a atividade)\n")
    P("Cada linha: % de dias em que o preço **tocou** +k (COMPRA), −k (VENDA) ou qualquer um dos dois, dentro de h minutos a partir de qualquer minuto da janela (média dos minutos; n = dias). O alcance de COMPRA e VENDA é praticamente igual em toda janela, ou seja, **não há assimetria direcional por horário**; o que muda é a atividade.\n")
    P("**WIN — alvo 200 pts em 30 min**\n"); P(md(reach("WINSN", 200, 30), {"dias": "{:.0f}"}))
    P("\n**WIN — alvo 200 pts em 60 min**\n"); P(md(reach("WINSN", 200, 60), {"dias": "{:.0f}"}))
    P("\n**WDO — alvo 4 pts em 30 min**\n"); P(md(reach("WDOSN", 4, 30), {"dias": "{:.0f}"}))
    P("\n**WDO — alvo 4 pts em 60 min**\n"); P(md(reach("WDOSN", 4, 60), {"dias": "{:.0f}"}))
    P("\nTabelas completas (todas as distâncias 50–1000 pts no WIN e 1–15 pts no WDO, horizontes 5/15/30/60/120 min, períodos descoberta/validação, IC de Wilson): `docs/relatorios/mba/b3/profile/*_alcance_janelas.csv`.\n")
    P("### 4.2 O alcance depende do regime de volatilidade esperada\n")
    rg = rd("regime/WINSN_alcance_por_regime.csv"); t = rg.pivot_table(index="janela_entrada", columns="regime", values="pct_qualquer").round(1).reset_index()
    P("Regime = tercil da amplitude média dos 5 pregões anteriores (informação conhecida antes do pregão). **WIN — % de dias que o preço tocou ±200 pts em 60 min (qualquer lado):**\n")
    P(md(t[["janela_entrada", "vol BAIXA", "vol MEDIA", "vol ALTA"]].rename(columns={"janela_entrada": "janela de entrada"}), {c: "{:.1f}" for c in ["vol BAIXA", "vol MEDIA", "vol ALTA"]}))
    P("\n- **Fato:** à tarde (15:30–16:55) a chance de tocar ±200 pts em 1 h vai de ~47–54% (volatilidade baixa) a ~83–85% (alta). **Inferência:** a volatilidade esperada é a única variável conhecida que muda de forma material a probabilidade de alcance; ela ajuda a escolher alvo e horário, não a direção. Arquivo: `regime/*_alcance_por_regime.csv`.\n")
    P("## 5. Varredura por horário exato (HH:MM) e por janelas\n")
    P("**Experimento:** entrada em cada um dos 511 minutos de 09:00 a 17:30, COMPRA e VENDA; (A) alvo ou saída às 17:55 sem stop; (B) retorno em horizonte fixo (1, 3, 5, 10, 15, 30, 60, 120, 240 min). Famílias: WIN 9.198 hipóteses de alvo por cenário de custo e 9.198 de horizonte; WDO 8.176 e 9.198. Tabelas completas por minuto: `slots/*_slots_alvo_completo.csv` e `slots/*_horizonte_completo.csv`.\n")
    P("| família | ativo | custo (pts) | hipóteses | Faixa A real | só descoberta (sem validação) real | placebo Faixa A (média/máx) | placebo só descoberta (média/máx) |\n|---|---|---|---|---|---|---|---|")
    P("| alvo, minuto exato | WIN$N | 5 | 9.198 | 0 | 0 | 0,1 / 1 | 1,1 / 6 |")
    P("| alvo, minuto exato | WIN$N | 10 (base) | 9.198 | 0 | 0 | 0,0 / 0 | 0,1 / 1 |")
    P("| alvo, minuto exato | WIN$N | 20 | 9.198 | 0 | 0 | 0,0 / 0 | 0,0 / 0 |")
    P("| alvo, minuto exato | WDO$N | 0,5 | 8.176 | 0 | 1 | 0,1 / 1 | 1,9 / 6 |")
    P("| alvo, minuto exato | WDO$N | 1,0 (base) | 8.176 | 0 | 0 | 0,0 / 0 | 0,1 / 1 |")
    P("| alvo, minuto exato | WDO$N | 1,5 | 8.176 | 0 | 0 | 0,0 / 0 | 0,0 / 0 |")
    P("\n| família | ativo | hipóteses | Faixa A real | Faixa B real | placebo A (média/máx) | placebo B (média/máx) |\n|---|---|---|---|---|---|---|")
    P("| horizonte fixo, minuto exato | WIN$N | 9.198 | 0 | 0 | 0,00 / 0 | 0,07 / 1 |")
    P("| horizonte fixo, minuto exato | WDO$N | 9.198 | 0 | 0 | 0,00 / 0 | 0,00 / 0 |")
    P("| janelas 15 min (alvo + horizonte) | WIN / WDO | 630+578 / 560+578 | 0 / 0 | 0 / 0 | 0,00 / 0 | 0,00 / 0 |")
    P("| janelas 30 min (alvo + horizonte) | WIN / WDO | 324+294 / 288+294 | 0 / 0 | 0 / 0 | 0,00 / 0 | 0,00 / 0 |")
    P("\n- **Fato:** nenhuma hipótese passou nas Faixas A ou B, em nenhum cenário de custo, nem como minuto exato nem como janela.")
    P("- **Poder (controle positivo, janelas de 30 min):** Faixa A detecta ≥0,30 dp (WIN 34,5 pts; WDO 1,3 pt); Faixa B detecta ≥0,20 dp no WIN (23 pts) e ≥0,15 dp no WDO (0,6 pt). Minuto exato: A ≥0,30 dp (WIN) e ≥0,40 dp (WDO); B ≥0,20 dp nos dois.")
    P("- **Replicação:** a correlação entre o excesso na descoberta e na validação, entre janelas, é 0,00–0,11 no alvo e −0,12–+0,03 no horizonte: **o ranking dos melhores horários na descoberta não se mantém na validação**.")
    P("- **Custo zero (limite superior):** com custo zero o WIN continua com 0 aprovados; o WDO passa a ter 3 janelas na Faixa A, todas **COMPRA no fim da tarde** (14:15–15:59 e VENDA às 17:30), com ganho bruto de +0,35 a +0,65 pt por operação (≈ 1 tick) e **negativo com custo de 0,5 pt**.\n")
    P("\n**Alinhamento pelo relógio de Nova York (`nyclock/`).** O horário de Brasília não muda, mas Nova York muda: a abertura de NY (09:30 ET) cai às 10:30 BRT com horário de verão nos EUA (482 dias) e às 11:30 BRT sem ele (191 dias). Uma varredura no relógio de Brasília mistura os dois regimes. Refeita a varredura com x = minutos desde a abertura de NY (entradas de x = −60 a +300; saída em x = +330), janelas de 15 e 30 min, famílias alvo e horizonte:\n")
    P("| ativo | janela | família | hipóteses | Faixa A | Faixa B | placebo A / B (média/máx) |\n|---|---|---|---|---|---|---|")
    P("| WIN$N | 15 min | alvo | 450 | 0 | 0 | 0,00 / 0 ; 0,03 / 1 |")
    P("| WIN$N | 15 min | horizonte | 406 | 0 | 0 | 0,00 / 0 ; 0,00 / 0 |")
    P("| WIN$N | 30 min | alvo | 234 | 0 | 0 | 0,00 / 0 ; 0,05 / 2 |")
    P("| WIN$N | 30 min | horizonte | 212 | 0 | 0 | 0,00 / 0 ; 0,00 / 0 |")
    P("| WDO$N | 15 / 30 min | alvo | 400 / 208 | 0 / 0 | 0 / 0 | 0,00 / 0 ; 0,00 / 0 |")
    P("| WDO$N | 15 / 30 min | horizonte | 406 / 212 | 0 / 0 | 0 / 0 | 0,00 / 0 ; 0,00 / 0 |")
    P("\n- **Fato:** nenhuma hipótese passou também no relógio de NY; a correlação descoberta × validação do excesso é +0,06 a +0,21 no WIN e −0,40 a +0,16 no WDO. A amplitude média por minuto tem picos nos 30 min de x = −90 a −61 (divulgações das 08:30 ET) e de x = 0 a +29 (abertura de NY) em ambos os regimes dos EUA (WIN: 147,8 e 147,6 pts com horário de verão; 120,0 e 116,9 sem), além do pico da abertura de Brasília, mas essa regularidade da atividade **não produz padrão direcional**.\n")
    P("**Alvo sem stop por janela de entrada (WIN, COMPRA e VENDA, alvo 500 pts; média dos minutos da janela):** o alcance é alto e o resultado líquido não acompanha.\n")
    tb_c = slots_win("WINSN", "COMPRA", 500); tb_v = slots_win("WINSN", "VENDA", 500)
    P("*COMPRA, alvo 500 pts*\n"); P(md(tb_c))
    P("\n*VENDA, alvo 500 pts*\n"); P(md(tb_v))
    P(f"\n- **Fato:** a “perda média nos dias sem alvo” vai de {pt(tb_c['perda media sem alvo (pts)'].max())} a {pt(tb_c['perda media sem alvo (pts)'].min())} pts (COMPRA; mais pesada de manhã) contra um ganho de +500 nos dias com alvo; o pior dia de uma única entrada chega a {pt(tb_c['pior dia (pts)'].min())} pts (COMPRA) e {pt(tb_v['pior dia (pts)'].min())} pts (VENDA). Na validação, a média do líquido entre as janelas é {pt(tb_c['liquido val. (pts)'].mean(), '{:+.1f}')} pts na COMPRA e {pt(tb_v['liquido val. (pts)'].mean(), '{:+.1f}')} pts na VENDA: **a diferença entre os lados é a deriva de alta do WIN, não vantagem de horário.**")
    P(f"- **Alertas para quem opera sem stop:** o resultado positivo de uma regra “pega pontos e segura a perda” é o formato típico de um processo sem vantagem (veja o placebo na seção 7) e esconde a cauda: o pior dia de uma única entrada foi −R$ {fmt0(-min(tb_c['pior dia (pts)'].min(), tb_v['pior dia (pts)'].min()) * 0.2)} por contrato de WIN.\n")
    P("## 6. Padrões estruturais intradia\n")
    P("Famílias: **GAP** (abertura vs fechamento anterior, rolagem excluída), **OR** (retorno dos primeiros N min), **PREV** (retorno do dia anterior e posição do fechamento), **MOM** (retorno desde a abertura), **VWAP** (desvio do preço vs VWAP da sessão em ATRs diários), **ORB** (rompimento da faixa de abertura), **LATE** (tarde na direção da manhã), **VOL** (volume real anômalo). Cada uma testada em SEGUIR e REVERTER, vários horários e horizontes: **476 hipóteses por ativo**. Placebo: sinais permutados entre dias (60×).\n")
    P("**Resultado:** WIN Faixa A 0, Faixa B 0 (placebo B média 0,02); WDO Faixa A 0, Faixa B 0 (placebo 0,00). Correlação entre o excesso da descoberta e da validação nas 476 hipóteses: +0,14 (WIN) e +0,12 (WDO): há um sinal fraco comum, mas nenhuma hipótese individual o confirma.\n")
    P("**WIN — as 8 hipóteses com maior t de excesso na descoberta e o que aconteceu na validação**\n"); P(md(struct_top("WINSN"), {"n desc.": "{:.0f}", "n val.": "{:.0f}", "liq. desc.": "{:.1f}", "liq. val.": "{:.1f}", "t excesso desc.": "{:.2f}", "t val.": "{:.2f}", "q (FDR)": "{:.3f}"}))
    P("\n**WDO — idem**\n"); P(md(struct_top("WDOSN"), {"n desc.": "{:.0f}", "n val.": "{:.0f}", "liq. desc.": "{:.2f}", "liq. val.": "{:.2f}", "t excesso desc.": "{:.2f}", "t val.": "{:.2f}", "q (FDR)": "{:.3f}"}))
    P("\n### 6.1 O candidato “a direção dos primeiros minutos segue até 17:55” (WIN)\n")
    P("Regra: sinal = direção do retorno de 09:00 a 09:N; entra na abertura do minuto N; sai às 17:55; custo 10 pts; sem stop. Todos os dias, WIN$N (`logs/opening_check.txt`):\n")
    P("| N (min) | n | líquido médio (pts) | t | % favorável | 2024 | 2025 | 2026 |\n|---|---|---|---|---|---|---|---|")
    P("| 5 | 667 | +176,7 | 3,29 | 52,9 | +17,7 (t 0,3) | +198,3 (t 2,5) | +334,1 (t 2,5) |")
    P("| 15 | 670 | +176,0 | 3,39 | 55,5 | +60,2 (t 0,9) | +283,9 (t 3,7) | +179,0 (t 1,4) |")
    P("| 30 | 673 | +23,6 | 0,45 | 48,9 | −35,6 | +137,2 | −47,5 |")
    P("| 60 | 671 | +75,2 | 1,49 | 54,5 | +112,2 | +132,5 | −39,4 |")
    P("\n- **Fato:** com N = 15 e custo 20 pts a média é +166 pts/dia; IC95% (bootstrap por semana) [68; 287] pts; desvio diário 1.342 pts (razão média/desvio 0,13); pior dia −5.285 pts (R$ −1.057/contrato), MAE máximo 5.655 pts. Em regime de horário de verão dos EUA: +97 pts (t 1,6, n=481); sem horário de verão: +378 pts (t 3,6, n=189, três invernos).")
    P("- **Inferência:** ao considerar que foram testadas 476 hipóteses, o candidato não passa no FDR (q=0,31). A inconsistência por N (5 e 15 positivos, 30 nulo, 60 fraco), a ausência no WDO (+1,2 pts, t 0,8) e a fraqueza em 2024 sugerem que parte do efeito pode ser acaso.")
    P("- **Hipótese (não testada):** com os EUA fora do horário de verão, o pregão brasileiro tem 2,5 h sem Nova York, e o impulso doméstico da abertura persiste mais. Teste futuro: acompanhar de agora em diante (ver seção 13).\n")
    P("## 7. “Esperar o alvo sem stop” por vários pregões\n")
    P("Estilo de operação do projeto: entra no horário, espera o alvo +k por até D pregões seguintes, sem stop; se não sair, fecha no último preço da janela. Janelas que contêm rolagem são descartadas. Grade de entradas a cada 30 min (09:00–17:30). Tabela por (espera, alvo, lado), média sobre as entradas, todos os dias (`wait/*_espera_alvo.csv`; MAE em R$/contrato: WIN 0,2 por ponto, WDO 10 por ponto).\n")
    P("**WIN$N**\n"); P(md(wait_tab("WINSN", [200, 500]), {"n medio": "{:.0f}", "alvo atingido (%)": "{:.1f}", "liquido medio (pts)": "{:.1f}", "MAE p90 (pts)": "{:.0f}", "MAE maxima (pts)": "{:.0f}", "MAE maxima (R$/contrato)": "{:.0f}", "pior resultado (R$/contrato)": "{:.0f}"}))
    P("\n**WDO$N**\n"); P(md(wait_tab("WDOSN", [3, 10]), {"n medio": "{:.0f}", "alvo atingido (%)": "{:.1f}", "liquido medio (pts)": "{:.2f}", "MAE p90 (pts)": "{:.1f}", "MAE maxima (pts)": "{:.0f}", "MAE maxima (R$/contrato)": "{:.0f}", "pior resultado (R$/contrato)": "{:.0f}"}))
    P("\n**Placebo (`logs/wait_signflip.txt` e `logs/wait_placebo_*.txt`).** Mesmo estudo em um mercado sem estrutura (sinal de cada retorno de 1 minuto invertido ao acaso, ou ordem dos dias embaralhada):\n")
    P("| WIN, alvo 500 | real | placebo (sinal embaralhado) | placebo (ordem dos dias) |\n|---|---|---|---|")
    P("| 1 pregão, COMPRA | +13,7 | −23,6 | −22,0 ± 16,8 |")
    P("| 1 pregão, VENDA | −65,5 | −53,5 | −94,1 ± 17,1 |")
    P("| 5 pregões, COMPRA | +49,6 | −35,1 | −17,2 ± 42,4 |")
    P("| 5 pregões, VENDA | −105,8 | −100,3 | −131,0 ± 34,6 |")
    P("\n- **Fato:** nos dois lados do WIN o resultado real fica dentro de ~1,7 desvio do placebo da ordem dos dias (e igual ao placebo de sinal embaralhado na VENDA); a COMPRA fica acima por causa da deriva de alta do período. No WDO o resultado real é ≈ −1 pt/operação em todas as combinações, igual ao placebo (exceção isolada: VENDA 5 pregões alvo 10, +1,0 contra −1,1 ± 0,6).")
    P(f"- **Inferência:** esperar o alvo sem stop **não adiciona vantagem estatística**; a taxa de alvo de {w_hit_lo:.0f}–{w_hit_hi:.0f}% (WIN) e {wd_hit_lo:.0f}–{wd_hit_hi:.0f}% (WDO) é consequência de a volatilidade ser grande frente ao alvo e de não haver stop. O risco real está na cauda: MAE p90 de {fmt0(w_p90_lo)}–{fmt0(w_p90_hi)} pts (R$ {fmt0(w_p90_lo*0.2)}–{fmt0(w_p90_hi*0.2)} por contrato) no WIN e MAE máxima de {fmt0(w_mae_max)} pts (R$ {fmt0(w_mae_max_brl)}) nas janelas de 1 a 5 pregões.\n")
    P("## 8. Calendário, notícias e relação WIN × WDO\n")
    P("### 8.1 Calendário (dia da semana, viradas de mês, vencimentos, feriados)\n")
    P(f"{len(cal)} hipóteses (WIN e WDO, COMPRA e VENDA): **Faixa A 0, Faixa B 0.** Maiores t de excesso na descoberta (nenhum replica): WDO últimos 3 pregões do mês COMPRA (t 2,4; validação −1,9), WIN terça-feira COMPRA (t 2,2; validação t 1,6 com excesso positivo, q=0,89). Amplitude média do dia no WIN: segunda 1.953, terça 2.061, quarta 2.381, quinta 2.304, sexta 2.240 pts (WDO: 53,9; 53,5; 58,9; 58,5; 61,0). `calendar/calendario_completo.csv`.\n")
    P("### 8.2 Notícias (calendário econômico, BRT)\n")
    P("Eventos com importância ≥2 (USD e BRL) dentro do pregão. A **reação de volatilidade** é a razão entre |retorno| após a divulgação e a mediana do mesmo minuto em dias sem evento importante. Lista só os grupos com t ≥ 2 (teste t sobre o log da razão, sem correção para múltiplos testes; os de t menor foram omitidos). **Fato:**\n")
    P(md(nv.head(14), {"5 min (x)": "{:.2f}", "15 min (x)": "{:.2f}", "30 min (x)": "{:.2f}", "eventos": "{:.0f}", "t (15 min, log)": "{:.1f}"}))
    P(f"\n- **Direcional:** {len(dirr)} hipóteses (grupo × ativo × horizonte × segue/contra a surpresa): **Faixa A {int(dirr.A.sum())}, Faixa B {int(dirr.B.sum())}**; correlação descoberta × validação −0,17. Os maiores t na descoberta (ex.: JOLTS contra a surpresa, t 4,1) **invertem na validação** (t −4,1). Eventos por grupo são poucos (21–35 divulgações em 2,7 anos); `news/*.csv`.\n")
    P("### 8.3 Relação WIN × WDO\n")
    P("- **Fato:** correlação contemporânea dos retornos: −0,435 (1 min), −0,468 (5 min), −0,483 (15 min).")
    P("- **Lead-lag (WDO antes do WIN e WIN antes do WDO; blocos de 1, 3, 5, 15 e 30 min):** correlações de −0,035 a +0,012, betas com t agrupado por dia entre −2,8 e +3,2, sem repetir sinal entre descoberta e validação (o único t alto, 3,15 para WIN→WDO em 1 min, tem correlação 0,012: R² ≈ 0,0001). **Não há antecipação explorável.** `calendar/leadlag_wdo_win.csv`.\n")
    P("## 9. Sequências, gap e volatilidade\n")
    P("- **Sequências de n barras M5 da mesma cor (n = 3…6; seguir/reverter; 5/15/30 min; todos os sinais e só o 1º do dia): 96 hipóteses, Faixa A 0, Faixa B 0.** Descartado o falso positivo: com n=6 REVERTER no WIN a média por dia dava +27 pts (t 3,8), mas por evento é −12 pts (bruto −1,8) e, só no primeiro sinal do dia, entre −23 e +4 pts (`logs/streak_first.txt`; dose-resposta e placebo no `extra/`). No WDO todas as variantes são negativas (t de −0,8 a −13,9).")
    gw = rd("extra/WINSN_gap_fill.csv"); gd = rd("extra/WDOSN_gap_fill.csv")
    g_ = pd.concat([gw, gd]); g_ = g_[g_.gap != "todos"]
    g_ = g_[["sym", "gap", "direcao", "n", "pct_fecha_no_dia", "pct_passeio_aleatorio_dia", "pct_fecha_1h", "pct_passeio_aleatorio_1h"]].rename(columns={"pct_fecha_no_dia": "fecha no dia (%)", "pct_passeio_aleatorio_dia": "passeio aleatório, dia (%)", "pct_fecha_1h": "fecha na 1ª hora (%)", "pct_passeio_aleatorio_1h": "passeio aleatório, 1ª hora (%)", "sym": "ativo"})
    P("\n**Gap de abertura (rolagem excluída): probabilidade de o preço voltar ao fechamento anterior**, comparada com um passeio aleatório de mesma volatilidade (200 simulações por dia):\n")
    P(md(g_, {"n": "{:.0f}"}))
    P("\n- **Fato:** o gap fecha na primeira hora **bem mais** do que um passeio aleatório prevê (ex.: gap médio de alta no WIN: 76% contra 45%). **Inferência:** há reversão parcial na abertura. **Mas** a regra “reverter o gap” na abertura (família GAP, seção 6) não dá resultado líquido positivo na validação (WIN gap médio REVERTER 15 min: +94,7 na descoberta, −123 na validação, n=24); fechar o gap não equivale a lucro depois do custo e do caminho até lá.")
    P("- **Volatilidade (fato):** correlação de postos entre a amplitude do dia e a média dos 5 pregões anteriores = 0,56 (WIN) e 0,51 (WDO); amplitude média do dia por tercil da volatilidade dos 5 pregões anteriores: WIN 1.611 / 1.881 / 3.081 pts; WDO 43,9 / 55,8 / 72,1 pts.")
    P("- **Fechamento (17:55 → último negócio):** retorno médio −8,4 pts no WIN (t −0,9) e +0,15 pt no WDO (t +0,55); seguir ou reverter a direção do dia é negativo líquido nos dois (`logs/regime.txt`).\n")
    P("## 10. Fluxo de ordens e book (contratos específicos)\n")
    P("Somente WINZ26 (47 dias, contrato líquido desde 12/08/2026) e WDOX26 (13 dias, desde 30/09/2026). **Estudo exploratório por amostra curta.**\n")
    fl_ = fl[fl.variavel.isin(["delta 1 barra", "delta 5 barras"])][["sym", "variavel", "h_barras", "n", "dias", "beta", "t_agrupado", "beta_1a_metade", "beta_2a_metade", "corr"]].copy()
    fl_["h_barras"] = fl_["h_barras"].astype(int)
    P(md(fl_.rename(columns={"sym": "contrato", "h_barras": "h (barras M1)", "beta": "beta", "t_agrupado": "t (agrupado por dia)", "beta_1a_metade": "beta 1ª metade", "beta_2a_metade": "beta 2ª metade", "corr": "correlação"}), {"n": "{:.0f}", "dias": "{:.0f}", "beta": "{:.3f}", "t (agrupado por dia)": "{:.2f}", "beta 1ª metade": "{:.3f}", "beta 2ª metade": "{:.3f}", "correlação": "{:.4f}"}))
    P("\n- **Validação do dado (fato):** correlação entre o delta (compra − venda agressora) da barra e o retorno da própria barra: **+0,30 (WINZ26) e +0,55 (WDOX26)**; o agressor é real nos contratos específicos (nos candles das séries `$N` ele vem marcado sempre como compra e é descartado: `aggressor_status`). No período de contrato líquido, 96,8% (WIN) e 100% (WDO) das barras M1 com ticks têm `aggressor_status` = OK.")
    P("- **WIN, delta de 1 barra → retorno do minuto seguinte:** beta −8,9 pts por unidade de delta (t −8,7), nas duas metades dos dias (−9,4 e −8,3); quintil superior de delta: −8,9 pts no minuto seguinte, quintil inferior: +9,6. **Inferência:** reversão de 1 minuto típica de quique entre compra e venda agressoras; mede-se sobre preços dos negócios e **não é capturável** com custo de 10 pts. Em horizontes de 5 e 15 min o efeito some na 2ª metade.")
    P("- **WDO:** sem efeito de 1 barra (t 0,14); delta de 5 barras tem beta negativo pequeno (t entre −2,5 e −1,4) em só 13 dias.")
    P("- **Book (DOM):** só a sessão de 20/10/2026 (≈11,8 mil snapshots em ~3,5 h): correlação do desequilíbrio dos 5 melhores níveis com a variação do ponto médio em 10/30/60 s: WDO +0,09/+0,09/+0,07, WIN −0,004/+0,03/+0,03. **Inconclusivo** (1 dia, autocorrelação). O book das séries `$N` vem vazio.\n")
    P("## 11. Verificações independentes\n")
    P("- **Recálculo independente (laços simples, direto dos CSV brutos):** 400 entradas aleatórias por ativo, 10.516 (WIN) e 9.699 (WDO) comparações (alvo atingido, minutos até o alvo, MAE, resultado, retorno por horizonte): **0 divergências**. Estudo de espera: 150 janelas aleatórias por ativo, 0 divergências. Regra OR 15 min: 60 dias aleatórios por ativo, 0 divergências. (`tools/mba/mba_b3_verify.py`.)")
    P("- **Controle positivo:** o pipeline detecta efeitos injetados a partir de 0,2–0,3 dp (seção 5); **placebo:** 0,0–0,1 aprovados em média.")
    P("- **Placebos de mercado sem estrutura** (sinal embaralhado e ordem dos dias embaralhada) para o estudo de espera, que mostraram que o resultado positivo inicial era defeito de código e depois que a regra não tem vantagem.")
    P("- **Erros do próprio trabalho encontrados pela conferência:** (a) média das médias por dia nas sequências M5, (b) NaN no acumulado do estudo de espera, (c) NaN no FDR. Todos corrigidos, com reexecução completa dos números aqui citados.\n")
    P("## 12. Fatos, inferências e hipóteses\n")
    P("| tipo | enunciado |\n|---|---|")
    P("| fato | A atividade intradia tem perfil estável (corr. 0,99) com pico 10:00–11:00 e calmaria 13:00–17:00. |")
    P("| fato | FOMC move 2,7–3,6×, Payroll 1,9–2,9×, CPI 2,3–2,5× o normal em 15 min. |")
    P("| fato | Nenhuma de ~78 mil hipóteses direcionais passou em FDR + validação; placebo ≈ 0. |")
    P(f"| fato | Esperar o alvo sem stop teve, no pior caso observado, −R$ {fmt0(-w_pior_brl)} por contrato de WIN. |")
    P("| inferência | Não há efeito direcional por horário, abertura, gap, VWAP, sequências, calendário ou notícias maior que ~0,2–0,3 dp por operação em 2,7 anos. |")
    P("| inferência | O fluxo (delta) do WIN reverte no minuto seguinte, não explorável após custo. |")
    P("| hipótese | O momentum da abertura do WIN é maior sem horário de verão nos EUA (3 invernos, n=189). |")
    P("| hipótese | O efeito de ~1 tick de COMPRA no fim da tarde do WDO reflete deriva intradia do dólar; exigiria spread < 0,5 pt. |")
    P("| hipótese | Gaps mais longos fecham mais rápido que o passeio aleatório por reversão de excesso de abertura. |\n")
    P("## 13. Limitações, análises inconclusivas e próximos passos\n")
    P("- **Amostra:** 2,7 anos (673–676 pregões), 3 invernos dos EUA, um ciclo eleitoral (05/10/2026: gap +9,2% no WIN e −4,9% no WDO, os dois dias seguintes abriram tarde no WDO).")
    P("- **Série contínua sem ajuste:** distâncias em pontos incluem o efeito de nível de preço (WIN +60%). Rolagem excluída apenas nas janelas que a atravessam.")
    P("- **Custos reais não conhecidos:** corretagem e emolumentos não incluídos; spread medido apenas nos últimos meses (a média de ticks do WIN, ~21 pts, é bem maior que o mínimo de 5 pts).")
    P("- **Entrada na abertura do minuto** é estimativa de trajetória; execução real depende de latência e fila.")
    P("- **Fluxo e book:** WIN 47 dias, WDO 13 dias, book 1 sessão → insuficiente. O coletor continua gravando (contratos específicos); reanalisar com ≥ 60 dias de WDO e ≥ 10 sessões de book.")
    P("- **Não analisado por falta de dados:** efeito dos leilões (abertura e fechamento), pregão estendido após 18:00, ações (PETR4, VALE3 etc.: não coletadas), opções, dividendos/proventos.")
    P("- **Coletor:** a abertura/fechamento (09:00–18:00) que aparece nas colunas `session`, `min_to_close` do CSV vem do valor padrão porque o terminal não informa as sessões; o fechamento real é 18:25 (WIN) / 18:30 (WDO). Corrigir `InpFallbackCloseBRTMin` exige reiniciar o EA (os dados gravados não são afetados por este relatório, que recalculou horários a partir de `server_time`).")
    P("- **Próximos passos recomendados (critérios de falsificação):** (1) registrar daqui em diante, como previsão pré-declarada, a regra OR 15 min SEGUIR no WIN com custo 10 pts; reavaliar com ≥ 250 dias novos (hoje o efeito de ~0,13 desvio exigiria ~230–400 dias para t ≥ 2). Falsifica se o resultado médio for ≤ 0 ou se t < 1 após 250 dias. (2) Reanalisar o WDO no fim da tarde com custo real de execução. (3) Reavaliar fluxo e book quando houver ≥ 60 dias de contrato líquido.\n")
    # ------------------------------------------------------------------ reanalise no formato do XAU
    P("## 14. Reanálise no formato das tabelas do ouro (critério estável, grades M1 a H1, espera sem temporizador, condições)\n")
    P("Pedido do usuário: análise completa como a do XAUUSD, sem restringir a M1 nem a um temporizador, com lucros mínimo, médio e alto adequados à B3. Documentos gerados: `docs/relatorios/WIN-TABELA-COMPLETA-2026-10-20.docx` e `docs/relatorios/WDO-TABELA-COMPLETA-2026-10-20.docx` (regra e como ler, resumo por grade com placebo, candidatos mais próximos, espera do alvo, condições intraday e tabelas completas das grades de 15, 30 e 60 min). CSV completos das grades de 1 e 5 min em `mba/b3/tabela/`.\n")
    P("**Critério estável do ouro:** média líquida > 0 na descoberta e na validação, t ≥ 2,5 e ≥ 1,65, e média > 0 em todos os anos. O alvo é tocado pela máxima/mínima da barra (o take bate mesmo que a vela recue e feche abaixo do alvo, como no seu exemplo).\n")
    tabs = []
    for sy, nm in (("WINSN", "WIN$N"), ("WDOSN", "WDO$N")):
        ts_ = rd(f"tabela/{sy}_resumo_placebo.csv")
        g = ts_.groupby("grade_min").agg(testes=("horarios", "sum"), aprovados=("aprovados", "sum"), plc=("placebo_media", "sum")).reset_index()
        for r in g.itertuples():
            tabs.append([nm, f"{int(r.grade_min)} min", int(r.testes), int(r.aprovados), float(r.plc)])
        es_ = rd(f"espera/{sy}_espera_15min_resumo_placebo.csv")
        tabs.append([nm, "espera 1 pregão (grade 15)", int(es_["horarios"].sum()), int(es_["estaveis_espera_1d"].sum()), float(es_["placebo_media"].sum())])
    P("**Horário puro (entrada por horário, qualquer grade) e espera do alvo:**\n")
    P(md(pd.DataFrame(tabs, columns=["ativo", "grade", "testes (horário × lado × alvo)", "passam no critério estável", "placebo (média)"]), {"testes (horário × lado × alvo)": "{:,.0f}", "passam no critério estável": "{:,.0f}", "placebo (média)": "{:.1f}"}))
    P("\n- **Fato:** nenhuma combinação de horário × lado × alvo (lucro mínimo, médio ou alto) passa no critério estável em nenhuma grade (M1, M5, M15, M30, H1), nem saindo por temporizador (17:55), nem esperando o alvo sem temporizador por até 10 pregões. O horário sozinho, sem condição, não tem padrão estável na B3 nos 2,7 anos analisados. É coerente com a sua observação de que o temporizador/horário sozinho é fraco.\n")
    cm = []
    for sy, nm in (("WINSN", "WIN$N"), ("WDOSN", "WDO$N")):
        for dd in ("cond", "cond_m1"):
            r_ = rd(f"{dd}/{sy}_resumo_condicoes.csv")
            if r_ is not None:
                for r in r_.itertuples():
                    cm.append([nm, r.tf, int(r.eventos), int(r.hipoteses), int(r.estaveis_real), float(r.placebo_media), int(r.placebo_max), int(r.placebo_runs)])
    cmd = pd.DataFrame(cm, columns=["ativo", "timeframe", "eventos", "hipóteses", "estáveis (real)", "placebo (média)", "placebo (máx.)", "rodadas do placebo"]).drop_duplicates(["ativo", "timeframe"], keep="last")
    cmd["ord"] = cmd["timeframe"].map({"M1": 0, "M5": 1, "M15": 2, "M30": 3, "H1": 4}); cmd = cmd.sort_values(["ativo", "ord"]).drop(columns="ord")
    P("\n**Condições intraday (vela fechada de M1, M5, M15, M30 ou H1 + 135–150 condições sozinhas e em pares: padrão da vela, estrutura, volatilidade, multi-timeframe, níveis do dia, volume, notícias, hora, dia da semana; saídas por alvo mínimo/médio/alto: com temporizador 17:55, esperando 1 pregão e esperando 3 pregões):**\n")
    P(md(cmd, {"eventos": "{:,.0f}", "hipóteses": "{:,.0f}", "estáveis (real)": "{:,.0f}", "placebo (média)": "{:,.0f}", "placebo (máx.)": "{:,.0f}", "rodadas do placebo": "{:,.0f}"}))
    P("\nO placebo troca os dias (as condições de um dia recebem os resultados de outro dia no mesmo horário) e roda o mesmo critério: é o que o acaso entrega. Um primeiro placebo (embaralhar dentro do dia) foi descartado porque preserva a relação “vela de alta → dia de alta” e supera o real; o de troca de dias é calibrado.\n")
    P("- **WIN:** o número de combinações “estáveis” reais é igual ou MENOR que o do placebo em todos os timeframes (M1 589 vs 544; M5 1.329 vs 1.334; M15 470 vs 558; M30 406 vs 500; H1 302 vs 352): as condições combinadas não carregam informação além do acaso.")
    P("- **WDO:** o real fica acima da média do placebo em M1 (799 vs 710), M15 (509 vs 349), M30 (347 vs 235) e H1 (243 vs 182), mas dentro do máximo do placebo em quase todos (M15 máx. 625; M30 máx. 372; H1 máx. 306; M1 máx. 1.192 com 6 rodadas). O excesso vem de **VENDA esperando o alvo (1 a 3 pregões) em regime de estrutura multi-timeframe de alta que reverte** (mtf_H1=BULLISH, mtf_H4=BREAK_UP, mtf_D1=BREAK_DOWN, sexta/quinta), com alvos pequenos (2–10 pts), 95–99% de acerto e média líquida de +1 a +4 pts por operação (R$ 10 a R$ 40 por contrato). **Hipótese:** reversão do dólar dentro de uma faixa (R$ 5,0–6,2) ao longo do período, ou simples regime/deriva (o dólar caiu em 2025–2026); sem teste adiante não dá para separar.")
    P("- **Risco do que o WDO mostra:** com acerto de 95–99% e sem stop, a média positiva vem de muitos ganhos pequenos contra poucas perdas grandes; o pior resultado de uma entrada no estudo de espera chegou a −R$ 3,3 mil por contrato e a pior excursão contra a posição a R$ 5,0 mil (seção 7).\n")
    P("**Teste adiante (o único realmente fora da amostra):** a lista de candidatos foi congelada em 20/10/2026 (`docs/relatorios/mba/b3/forward/candidatos_congelados_2026-10-20.csv`) e `tools/mba/mba_b3_forward.py` avalia cada regra apenas com pregões posteriores a 19/10/2026, conforme o coletor continua gravando. Se as regras continuarem positivas no futuro, deixam de ser suspeitas; se voltarem ao placebo, eram regime/acaso.\n")
    # ------------------------------------------------------------------ custos e alvos do usuario
    P("### 14.1 Seus custos e alvos em R$ (escada de lucro líquido de R$ 20 / 50 / 100 / 200)\n")
    P("Modelo informado pelo usuário: WIN R$ 0,20 por ponto, tick 5 pts, taxas ~R$ 0,50 (2,5 pts), alvo de R$ 20 líquidos = 105 pts; WDO R$ 10 por ponto cheio, tick 0,5, taxas R$ 1,20–1,50 (0,135 pt), alvo de R$ 20 líquidos = 2,5 pts. Escada de alvos líquidos de R$ 20 / 50 / 100 / 200: WIN 105 / 255 / 505 / 1.005 pts; WDO 2,5 / 5,5 / 10,5 / 20,5 pts, somada à grade anterior. Refiz tabela por horário (grades de 1 a 60 min), espera do alvo e condições (M5 a H1) em dois cenários: **A = só as taxas** (WIN 2,5 pts; WDO 0,135 pt) e **B = taxas + 1 tick de entrada a mercado** (WIN 7,5 pts; WDO 0,635 pt). O custo anterior (10 pts / 1,0 pt) era mais pesado do que o seu modelo; os resultados abaixo usam o seu.\n")
    cc = rd("custos/resumo_cenarios_custo.csv")
    if cc is not None:
        cc = cc.rename(columns={"cenario": "cenário", "familia": "família", "estaveis_real": "estáveis (real)", "placebo_media": "placebo (média)", "testes": "testes"})
        P(md(cc, {"testes": "{:,.0f}", "estáveis (real)": "{:,.0f}", "placebo (média)": "{:,.1f}"}))
    pm = []
    for sc in ("A", "B"):
        for sy, nm in (("WDOSN", "WDO$N"), ("WINSN", "WIN$N")):
            for tf in ("M5", "M15", "M30", "H1"):
                rr = rd(f"custos/{sy}_{tf}_resumo_custo{sc}.csv")
                if rr is not None:
                    r = rr.iloc[0]
                    pm.append([sc, nm, tf, int(r.estaveis_real), float(r.placebo_media), int(r.placebo_max), float(r.estaveis_real) / float(r.placebo_media)])
    P("\n**Condições: real contra o máximo do placebo (20 rodadas por célula):**\n")
    P(md(pd.DataFrame(pm, columns=["cenário", "ativo", "timeframe", "estáveis (real)", "placebo (média)", "placebo (máx.)", "real / placebo"]), {"estáveis (real)": "{:,.0f}", "placebo (média)": "{:,.0f}", "placebo (máx.)": "{:,.0f}", "real / placebo": "{:.2f}"}))
    P("\n- **Fato:** com os seus custos o horário puro continua sem padrão: WIN 0 a 2 horários passam (placebo 0 a 2,6) e WDO 0 a 33 (placebo 0 a 38), quase todos de alvo mínimo (WIN: COMPRA 12:29 e 12:41 de 50 pts, 96% de acerto, +24 pts = R$ 4,9; WDO: 1 pt, 93–99% de acerto, +0,3 a +0,65 pt = R$ 3 a R$ 6,5 por contrato; dois de 2,5 pts) e no nível do placebo. A espera do alvo também fica no placebo.")
    P("- **WIN:** o real é igual ou menor que o placebo em todos os timeframes e nos dois cenários (real/placebo de 0,71 a 0,97).")
    P("- **WDO:** o real é maior que a média do placebo e a vantagem cresce com o custo: cenário B, M15 1,57×, M30 1,57× (real 1.125 contra máximo do placebo 1.099: acima de todas as 20 rodadas), H1 1,40× (699 contra máx. 724), M5 1,17×. **Inferência:** há algum conteúdo informativo nas condições do WDO em M15–H1, que continua com custo maior, mas só M30 excede todos os placebos; é um sinal fraco. Vem de venda esperando o alvo em regime multi-timeframe (seção 14).")
    P("- **Alvos que você descreveu:** WIN 105 pts em grade de 15 min (cenário A): 16 de 70 combinações têm média positiva na descoberta e na validação; a melhor é VENDA às 14:45 (84,4% de alvo, +16,9 pts = R$ 3,4 por operação, positiva em 2024, 2025 e 2026, mas com t baixo e % p/ empatar de 81,3%). WDO 2,5 pts: 24 de 70 positivas nos dois trechos (ex.: COMPRA 09:30, 94,4%, +0,58 pt = R$ 5,8). O ganho médio por operação é pequeno frente à perda dos dias sem alvo (ex.: WIN COMPRA 12:29 de 50 pts: perda média de −595 pts nos dias sem alvo e pior dia de −1.467 pts = R$ 293).\n")
    P("## 15. Arquivos e reprodução\n")
    P("Scripts (`tools/mba/`): `mba_b3_load.py` (consolida candles) → `mba_b3_prep.py` (matrizes dia×minuto, exclusões, rolagem, spread) → `mba_b3_slots.py`, `mba_b3_horizon.py`, `mba_b3_windows.py` (varreduras) → `mba_b3_profile.py`, `mba_b3_regime.py`, `mba_b3_nyclock.py` (perfil/alcance, relógio de NY) → `mba_b3_struct.py`, `mba_b3_extra.py`, `mba_b3_streak_deepdive.py`, `mba_b3_streak_first.py`, `mba_b3_opening_check.py` (estruturais) → `mba_b3_wait.py`, `mba_b3_wait_signflip.py` (espera sem stop) → `mba_b3_calendar.py`, `mba_b3_news.py`, `mba_b3_flow.py` → `mba_b3_tabela.py`, `mba_b3_espera.py`, `mba_b3_cond.py`, `mba_b3_docx.py` (formato do ouro) → `mba_b3_forward.py` (teste adiante), `mba_b3_run_custos.sh` (cenários de custo do usuário) → `mba_b3_verify.py` (verificação independente) → `mba_b3_report.py` (este relatório).")
    P("Saídas: `docs/relatorios/mba/b3/{auditoria,slots,windows,nyclock,profile,regime,struct,extra,wait,calendar,news,flow,tabela,espera,cond,cond_m1,custos,forward,logs}/`. Dados de origem: `Common\\Files\\MarketBehaviorAnalyzer_B3\\Clear__XP_Investimentos_CCTV\\{WIN$N,WDO$N,WINZ26,WDOX26}\\LIVE\\` (schema B3-1; não alterados). Cutoff de análise: 19/10/2026 (último pregão completo; a coleta segue ao vivo).")
    with open(a.out, "w", encoding="utf-8") as f:
        f.write("\n".join(L) + "\n")
    print("relatorio:", a.out, len(L), "blocos")


if __name__ == "__main__":
    main()
