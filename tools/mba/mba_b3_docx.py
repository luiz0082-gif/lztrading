#!/usr/bin/env python3
"""MBA_B3 - gera o DOCX (OOXML puro, sem bibliotecas) no formato das tabelas do XAU para WIN$N e WDO$N.

  python tools/mba/mba_b3_docx.py --b3 docs/relatorios/mba/b3 --sym WINSN --out docs/relatorios/WIN-TABELA-COMPLETA-2026-10-20.docx

Conteudo: regra e como ler; resumo por grade (1/5/15/30/60 min) com placebo; candidatos mais proximos do criterio estavel; ESPERA O ALVO sem stop e sem horario;
condicoes intraday (eventos x contexto) por timeframe com placebo; tabela completa (grades 15, 30 e 60 min); limites. Tudo vem dos CSV gerados por mba_b3_tabela/espera/cond.
"""
import argparse, os, sys, zipfile
import numpy as np, pandas as pd

sys.stdout.reconfigure(encoding="utf-8")
PAGE_W, PAGE_H, MARG = 16838, 11906, 567
CONTENT_W = PAGE_W - 2 * MARG
BODY = []
BRL = {"WINSN": 0.2, "WDOSN": 10.0}
NAME = {"WINSN": "WIN$N", "WDOSN": "WDO$N"}
DESC = {"WINSN": "Mini Índice Bovespa (R$ 0,20 por ponto; tick 5 pts), série contínua por liquidez sem ajuste",
        "WDOSN": "Mini Dólar (R$ 10 por ponto de 1,0; tick 0,5), série contínua por liquidez sem ajuste"}
COST = {"WINSN": 10, "WDOSN": 1.0}


def fmt(v, d=0, pct=False):
    if v is None or (isinstance(v, (float, np.floating)) and not np.isfinite(v)):
        return ""
    if isinstance(v, str):
        return v
    s = f"{v:,.{d}f}".replace(",", "X").replace(".", ",").replace("X", ".")
    return s + ("%" if pct else "")


def esc(s):
    return str(s).replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;")


def run(text, bold=False, italic=False, sz=None, color=None):
    rpr = ""
    if bold: rpr += "<w:b/>"
    if italic: rpr += "<w:i/>"
    if color: rpr += f'<w:color w:val="{color}"/>'
    if sz: rpr += f'<w:sz w:val="{sz}"/><w:szCs w:val="{sz}"/>'
    return f'<w:r>{"<w:rPr>" + rpr + "</w:rPr>" if rpr else ""}<w:t xml:space="preserve">{esc(text)}</w:t></w:r>'


def para(text="", style=None, bold=False, italic=False, sz=None, align=None, after=80, before=0, keep_next=False, color=None):
    ppr = ""
    if style: ppr += f'<w:pStyle w:val="{style}"/>'
    if keep_next: ppr += "<w:keepNext/>"
    ppr += f'<w:spacing w:before="{before}" w:after="{after}"/>'
    if align: ppr += f'<w:jc w:val="{align}"/>'
    BODY.append(f"<w:p><w:pPr>{ppr}</w:pPr>{run(text, bold, italic, sz, color)}</w:p>")


def h1(t): para(t, style="Heading1", keep_next=True, after=120, before=240)
def h2(t): para(t, style="Heading2", keep_next=True, after=80, before=200)
def bullet(t): para("•  " + t, after=40)
def note(t): para(t, italic=True, sz=16, color="595959", after=100)
def page_break(): BODY.append('<w:p><w:r><w:br w:type="page"/></w:r></w:p>')


def table(header, rows, weights=None, sz=14, fills=None, right_from=None):
    n = len(header)
    weights = weights or [max(len(str(header[i])) * 0.6, 4) for i in range(n)]
    tot = float(sum(weights))
    widths = [max(380, int(CONTENT_W * w / tot)) for w in weights]
    widths[-1] += CONTENT_W - sum(widths)
    grid = "".join(f'<w:gridCol w:w="{w}"/>' for w in widths)

    def cell(text, w, head=False, fill=None, right=False):
        shd = f'<w:shd w:val="clear" w:color="auto" w:fill="{fill}"/>' if fill else ""
        jc = '<w:jc w:val="center"/>' if head else ('<w:jc w:val="right"/>' if right else "")
        rr = run(text, bold=head, sz=sz, color="FFFFFF" if head else None)
        return f'<w:tc><w:tcPr><w:tcW w:w="{w}" w:type="dxa"/>{shd}<w:vAlign w:val="center"/></w:tcPr><w:p><w:pPr><w:spacing w:before="20" w:after="20"/>{jc}</w:pPr>{rr}</w:p></w:tc>'

    out = ['<w:tbl><w:tblPr><w:tblW w:w="%d" w:type="dxa"/><w:tblLayout w:type="fixed"/>' % CONTENT_W,
           '<w:tblBorders><w:top w:val="single" w:sz="4" w:space="0" w:color="A6A6A6"/><w:left w:val="single" w:sz="4" w:space="0" w:color="A6A6A6"/>'
           '<w:bottom w:val="single" w:sz="4" w:space="0" w:color="A6A6A6"/><w:right w:val="single" w:sz="4" w:space="0" w:color="A6A6A6"/>'
           '<w:insideH w:val="single" w:sz="4" w:space="0" w:color="D9D9D9"/><w:insideV w:val="single" w:sz="4" w:space="0" w:color="D9D9D9"/></w:tblBorders>',
           '<w:tblCellMar><w:left w:w="50" w:type="dxa"/><w:right w:w="50" w:type="dxa"/></w:tblCellMar></w:tblPr>', f"<w:tblGrid>{grid}</w:tblGrid>"]
    out.append('<w:tr><w:trPr><w:cantSplit/><w:tblHeader/></w:trPr>' + "".join(cell(h, widths[i], head=True, fill="1F3864") for i, h in enumerate(header)) + "</w:tr>")
    for ri, r in enumerate(rows):
        cells = []
        for ci in range(n):
            f = (fills or {}).get((ri, ci)) or ("F2F2F2" if ri % 2 else None)
            cells.append(cell(r[ci] if ci < len(r) else "", widths[ci], fill=f, right=(right_from is not None and ci >= right_from)))
        out.append('<w:tr><w:trPr><w:cantSplit/></w:trPr>' + "".join(cells) + "</w:tr>")
    out.append("</w:tbl>")
    BODY.append("".join(out))
    BODY.append('<w:p><w:pPr><w:spacing w:before="0" w:after="60"/></w:pPr></w:p>')


def rd(path):
    return pd.read_csv(path) if os.path.exists(path) else None


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--b3", required=True); ap.add_argument("--sym", required=True); ap.add_argument("--out", required=True)
    a = ap.parse_args()
    s, B = a.sym, a.b3
    name, brl, cost = NAME[s], BRL[s], COST[s]
    T = rd(f"{B}/tabela/{s}_tabela_completa.csv.gz"); TS = rd(f"{B}/tabela/{s}_resumo_placebo.csv")
    E = rd(f"{B}/espera/{s}_espera_15min.csv.gz"); ES = rd(f"{B}/espera/{s}_espera_15min_resumo_placebo.csv")
    parts = [rd(f"{B}/cond_m1/{s}_resumo_condicoes.csv"), rd(f"{B}/cond/{s}_resumo_condicoes.csv")]
    parts = [x for x in parts if x is not None]
    CS = pd.concat(parts, ignore_index=True) if parts else None
    if CS is not None:
        CS = CS.drop_duplicates("tf", keep="last")
        CS = CS.sort_values("tf", key=lambda c: c.map({t: i for i, t in enumerate(["M1", "M5", "M15", "M30", "H1"])}))

    para(f"{name} — padrões intraday: por horário, por pontos e por condição", style="Title", after=60)
    para(f"Tabela completa · Clear (XP Investimentos) · {DESC[s]} · M1 a H1 · 24/01/2024 a 19/10/2026 · horários de Brasília (BRT)", sz=22, after=120)
    para("Gerado em 20/10/2026. Resultados retrospectivos, sem corretagem/emolumentos. Custo por operação descontado: " + (f"{cost} pts (2 ticks)" if s == "WINSN" else f"{cost} pt (2 ticks)") + ".", italic=True, sz=16, color="595959", after=120)

    h1("1. Regra e como ler")
    for t in [
        "Entrada na ABERTURA do minuto do horário (grades de 1, 5, 15, 30 e 60 minutos: o padrão pode estar em qualquer vela, M1 a H1). Saída pelo TOQUE do alvo a favor (máxima ou mínima da barra de 1 min: o take bate mesmo que a vela recue e feche abaixo do alvo). Sem stop.",
        "Duas saídas: (A) com temporizador: alvo ou saída a mercado às 17:55 (30 min antes do fim do pregão); (B) ESPERA O ALVO, sem temporizador e sem stop, por até 10 pregões (seção 4). O temporizador só aparece na primeira porque a sua prática é esperar o alvo.",
        "Alvos de lucro mínimo, médio e alto na escala do ativo: " + ("WIN: mínimo 50/100/150, médio 200/300/400/500, alto 750/1000/1500/2000/3000 pts." if s == "WINSN" else "WDO: mínimo 1/2/3, médio 4/5/7,5/10, alto 15/20/30/50 pts de dólar (1,0 = R$ 10 por contrato)."),
        "% alvo = % dos dias em que o alvo foi tocado. Wilson 95% = limite inferior estatístico. % desc. / % valid. = taxa na descoberta (60% iniciais dos dias, até set/2025) e na validação (40% finais).",
        "Média/dia = resultado líquido médio por operação, já com custo. Dias s/ alvo = dias em que o alvo não foi tocado e a operação fechou no fim da janela; Perda média s/ alvo = resultado médio desses dias.",
        "% p/ empatar = taxa de alvo necessária para a média zerar dada a perda média dos dias sem alvo. Se % alvo < % p/ empatar, perde dinheiro. MAE = quanto o preço andou contra a posição até o alvo (ou até o fim da janela): é o risco sem stop.",
        "Critério ESTÁVEL (o mesmo das tabelas do ouro): média > 0 na descoberta E na validação, t ≥ 2,5 na descoberta e ≥ 1,65 na validação, e média > 0 em TODOS os anos (2024, 2025, 2026).",
        "PLACEBO: embaralha os horários dentro de cada dia e conta quantos passam no MESMO critério; é o número que o acaso produz. Para as condições (seção 5), o placebo troca os dias (condições de um dia recebem os resultados de outro).",
        f"Nível do preço: o {name} é uma série contínua sem ajuste; alvos em pontos ficam mais fáceis ao longo do tempo (o WIN subiu ~60% no período) e COMPRA é favorecida pela alta. Rolagens são excluídas das janelas de espera.",
    ]:
        bullet(t)

    h1("2. Resumo: quantos horários passam no critério estável, por grade, comparado ao acaso")
    g = TS.groupby("grade_min").agg(testes=("horarios", "sum"), aprovados=("aprovados", "sum"), placebo_media=("placebo_media", "sum"), placebo_p95=("placebo_p95", "sum")).reset_index()
    table(["Grade (min)", "Testes (horário × lado × alvo)", "Passam no critério estável", "Placebo: média esperada ao acaso", "Placebo: p95 (soma)"],
          [[fmt(r.grade_min), fmt(r.testes), fmt(r.aprovados), fmt(r.placebo_media, 1), fmt(r.placebo_p95, 1)] for r in g.itertuples()], weights=[3, 6, 5, 6, 5], sz=16)
    nivel = TS.groupby(["lado", "nivel"]).agg(aprov=("aprovados", "sum"), plc=("placebo_media", "sum")).reset_index()
    table(["Lado", "Nível do alvo", "Aprovados (todas as grades)", "Placebo (média)"], [[r.lado, r.nivel, fmt(r.aprov), fmt(r.plc, 1)] for r in nivel.itertuples()], weights=[3, 3, 5, 4], sz=16)
    note("Leitura: aprovados reais comparados ao placebo mostram se o horário sozinho carrega informação. 'Passam' = média positiva nos dois trechos E em todos os anos com t mínimo.")

    h1("3. Candidatos mais próximos do critério estável (horário puro)")
    X = T[T.grade_min == 15].copy()
    X["pior_trecho"] = X[["media_desc", "media_val"]].min(axis=1)
    X["t_min"] = X[["t_desc", "t_val"]].min(axis=1)
    Y = X[(X.media_desc > 0) & (X.media_val > 0)].sort_values("t_min", ascending=False)
    para(f"Grade de 15 min: {len(X)} combinações (horário × lado × alvo); {len(Y)} têm média positiva na descoberta e na validação; {int(X.estavel.sum())} passam em tudo.", after=60)
    top = Y.head(30)
    hdr = ["Entrada", "Lado", "Alvo", "Nível", "Dias", "% alvo", "Wilson 95%", "% desc.", "% valid.", "Média/dia", "Méd. desc.", "Méd. valid.", "t desc.", "t valid.", "Dias s/ alvo", "Perda média s/ alvo", "Pior dia", "MAE médio", "% p/ empatar", "Anos"]
    rows = [[r.entrada, r.lado, fmt(r.alvo_pts, 1 if r.alvo_pts % 1 else 0), r.nivel, fmt(r.dias), fmt(r.pct_alvo, 1, True), fmt(r.wilson95, 1, True), fmt(r.pct_desc, 1, True), fmt(r.pct_val, 1, True), fmt(r.media_dia, 1), fmt(r.media_desc, 1), fmt(r.media_val, 1),
             fmt(r.t_desc, 1), fmt(r.t_val, 1), fmt(r.dias_sem_alvo), fmt(r.perda_media_sem_alvo), fmt(r.pior_dia), fmt(r.mae_medio), fmt(r.pct_p_empatar, 0, True), r.anos] for r in top.itertuples()]
    table(hdr, rows, weights=[3.5, 4, 3, 3.5, 3, 3.5, 4, 3.5, 3.5, 4, 4, 4, 3, 3, 3.5, 5, 4.5, 4, 4, 9], sz=12)
    note("Ordenado pelo menor t entre descoberta e validação. Nenhuma linha passa no critério completo; as listadas são as que mais se aproximam e dependem do viés de alta do período.")

    h1("4. ESPERA O ALVO: sem stop e sem horário de saída (até 10 pregões)")
    for t in [
        "Entra na abertura do minuto do horário e fica até o preço tocar o alvo. Colunas: % que bateu no próprio dia (0 d) e em até 1, 2, 5 e 10 pregões seguintes; média líquida se a saída a mercado fosse no fim do pregão D (quem não bateu fecha no último preço); MAE máximo em R$ por contrato.",
        "Janelas que cruzam a rolagem do contrato são truncadas e a observação só entra nos prazos completos antes dela (censura). Placebo e critério iguais; o t usa n efetivo = dias/(D+1) pela sobreposição das janelas.",
    ]:
        bullet(t)
    eg = ES.groupby(["lado", "nivel"]).agg(est=("estaveis_espera_1d", "sum"), plc=("placebo_media", "sum")).reset_index()
    table(["Lado", "Nível", "Estáveis (espera 1 pregão)", "Placebo (média)"], [[r.lado, r.nivel, fmt(r.est), fmt(r.plc, 1)] for r in eg.itertuples()], weights=[3, 3, 5, 4], sz=16)
    Z = E.copy(); Z["t_min"] = Z[["t_desc_1d", "t_val_1d"]].min(axis=1)
    Zp = Z[(Z.media_desc_1d > 0) & (Z.media_val_1d > 0)].sort_values("t_min", ascending=False).head(30)
    para(f"{len(Z)} combinações; {int(((Z.media_desc_1d > 0) & (Z.media_val_1d > 0)).sum())} com média positiva na descoberta e na validação (espera de 1 pregão); {int(Z.estavel_1d.sum())} passam no critério estável.", after=60)
    hdr = ["Entrada", "Lado", "Alvo", "Nível", "Dias", "% 0 d", "% 1 d", "% 2 d", "% 5 d", "% 10 d", "Min. mediana", "Pregão mediano", "Média 0 d", "Média 1 d", "Média 5 d", "Méd. desc. 1 d", "Méd. valid. 1 d", "MAE máx. (R$)", "Pior resultado 1 d (R$)", "Anos (1 d)"]
    rows = [[r.entrada, r.lado, fmt(r.alvo_pts, 1 if r.alvo_pts % 1 else 0), r.nivel, fmt(r.dias), fmt(r.pct_ate_0d, 1, True), fmt(r.pct_ate_1d, 1, True), fmt(r.pct_ate_2d, 1, True), fmt(r.pct_ate_5d, 1, True), fmt(r.pct_ate_10d, 1, True),
             fmt(r.min_mediana_pregao), fmt(r.pregao_mediana, 0), fmt(r.media_0d, 1), fmt(r.media_1d, 1), fmt(r.media_5d, 1), fmt(r.media_desc_1d, 1), fmt(r.media_val_1d, 1), fmt(r.mae_max_10d_brl), fmt(r.pior_resultado_1d_brl), r.anos_1d] for r in Zp.itertuples()]
    table(hdr, rows, weights=[3.5, 4, 3, 3.5, 3, 3.5, 3.5, 3.5, 3.5, 3.5, 4, 4, 3.5, 3.5, 3.5, 4, 4, 4.5, 5, 9], sz=12)
    note("Mais próximos do critério (menor t entre os trechos). Média positiva com 2024 negativo ou com t baixo = efeito da deriva de alta, não do horário.")

    h1("5. Condições intraday: padrão da vela, estrutura, volume, multi-timeframe, níveis, notícias (sozinhas e em pares)")
    if CS is not None and len(CS):
        for t in [
            "Evento = vela fechada de M1, M5, M15, M30 ou H1; entrada na abertura seguinte. Cerca de 135–150 condições (direção, 17 padrões de candle, estrutura, volatilidade, 6 estados multi-timeframe, notícias, dia da semana, hora, vencimento e tercis de corpo, pavios, posição do fechamento, range/ATR, volume e distâncias a máximas/mínimas), sozinhas ou em PARES.",
            "Saídas por lado e alvo (mínimo/médio/alto): E1 = alvo ou 17:55; E2 = alvo esperando 1 pregão; E3 = alvo esperando 3 pregões (sem temporizador). Média e t com erro agrupado por dia; critério estável do usuário; placebo por troca de dias.",
        ]:
            bullet(t)
        table(["Timeframe", "Eventos", "Condições", "Hipóteses testadas", "Passaram na triagem", "Estáveis (real)", "Placebo: média", "Placebo: máximo"],
              [[r.tf, fmt(r.eventos), fmt(r.niveis), fmt(r.hipoteses), fmt(r.sobreviventes_triagem), fmt(r.estaveis_real), fmt(r.placebo_media, 1), fmt(r.placebo_max)] for r in CS.itertuples()], weights=[3, 4, 3, 5, 5, 4, 4, 4], sz=16)
        note("Leitura: se 'Estáveis (real)' não supera o placebo, as condições combinadas não carregam informação além do acaso. O BH por hipótese não é usado como prova porque as janelas de espera se sobrepõem entre dias (t inflado); o placebo é a régua.")
        tops = []
        for tf in CS["tf"]:
            d = rd(f"{B}/cond/{s}_{tf}_sobreviventes.csv.gz")
            if d is None: d = rd(f"{B}/cond_m1/{s}_{tf}_sobreviventes.csv.gz")
            if d is not None and len(d): tops.append(d)
        if tops:
            D = pd.concat(tops); D = D[D.estavel]
            D["t_min"] = D[["t_d", "t_v"]].min(axis=1)
            D = D.sort_values("t_min", ascending=False).head(40)
            hdr = ["TF", "Condição 1", "Condição 2", "Lado", "Alvo", "Saída", "Eventos desc.", "Eventos valid.", "% alvo", "Média desc.", "Média valid.", "t desc.", "t valid.", "MAE médio", "Anos"]
            rows = [[r.tf, r.condicao_1, r.condicao_2, r.lado, fmt(r.alvo_pts, 1 if r.alvo_pts % 1 else 0), r.saida, fmt(r.n_d), fmt(r.n_v), fmt(r.pct_alvo, 1, True), fmt(r.liq_d, 1), fmt(r.liq_v, 1), fmt(r.t_d, 1), fmt(r.t_v, 1), fmt(r.mae_medio), r.anos] for r in D.itertuples()]
            table(hdr, rows, weights=[2, 8, 8, 3.5, 3, 6, 3.5, 3.5, 3.5, 3.5, 3.5, 3, 3, 3.5, 8], sz=12)
            note("As 40 de maior t mínimo entre as que passam no critério estável (de milhares). São candidatas para conferir no gráfico, não evidência: o placebo produz quantidade equivalente.")
    else:
        para("Mineração de condições não disponível para este ativo.", italic=True)

    # ------------------------------------------------------------------ custos e alvos do usuario
    h1("6. Seus custos e alvos em R$: escada de lucro líquido de R$ 20 / 50 / 100 / 200 por contrato")
    for t in [
        "Modelo do usuário: " + ("WIN R$ 0,20 por ponto, tick 5 pts; taxas ~R$ 0,50 (2,5 pts). Alvo para R$ 20 líquidos: 105 pts (R$ 21 brutos). Escada: 105 / 255 / 505 / 1.005 pts para R$ 20 / 50 / 100 / 200 líquidos." if s == "WINSN" else "WDO R$ 10 por ponto cheio, tick 0,5; taxas ~R$ 1,20–1,50 (0,135 pt). Alvo para R$ 20 líquidos: 2,5 pts (R$ 25 brutos). Escada: 2,5 / 5,5 / 10,5 / 20,5 pts para R$ 20 / 50 / 100 / 200 líquidos."),
        "Cenário A = só as taxas que você descreveu (" + ("2,5 pts" if s == "WINSN" else "0,135 pt") + "). Cenário B = taxas + 1 tick de custo de entrada a mercado (" + ("7,5 pts" if s == "WINSN" else "0,635 pt") + "). O cenário base anterior (" + ("10 pts" if s == "WINSN" else "1,0 pt") + ") é o mais pesado e fica nas seções anteriores.",
        "Resultado: os custos menores não mudam a conclusão. Todas as comparações abaixo usam o mesmo placebo e o mesmo critério estável.",
    ]:
        bullet(t)
    ladder = [105, 255, 505, 1005] if s == "WINSN" else [2.5, 5.5, 10.5, 20.5]
    for sc, lab in (("A", "Cenário A (só taxas)"), ("B", "Cenário B (taxas + 1 tick de entrada)")):
        CT = rd(f"{B}/custos/{s}_tabela_completa_custo{sc}.csv.gz"); CTS = rd(f"{B}/custos/{s}_resumo_placebo_custo{sc}.csv")
        if CT is None or CTS is None:
            continue
        h2(lab)
        g2 = CTS.groupby("grade_min").agg(testes=("horarios", "sum"), aprov=("aprovados", "sum"), plc=("placebo_media", "sum"), p95=("placebo_p95", "sum")).reset_index()
        table(["Grade (min)", "Testes", "Passam no critério estável", "Placebo (média)", "Placebo p95 (soma)"], [[fmt(r.grade_min), fmt(r.testes), fmt(r.aprov), fmt(r.plc, 1), fmt(r.p95, 1)] for r in g2.itertuples()], weights=[3, 4, 5, 4, 4], sz=16)
        ES2 = rd(f"{B}/custos/{s}_espera_15min_resumo_placebo_custo{sc}.csv")
        if ES2 is not None:
            para(f"Espera do alvo sem temporizador (grade 15 min, prazo de 1 pregão): {int(ES2.estaveis_espera_1d.sum())} passam no critério estável; placebo médio {ES2.placebo_media.sum():.1f}.", after=60)
        CCS = []
        for tf in ("M5", "M15", "M30", "H1"):
            r_ = rd(f"{B}/custos/{s}_{tf}_resumo_custo{sc}.csv")
            if r_ is not None: CCS.append(r_.iloc[0])
        if CCS:
            table(["Condições: timeframe", "Eventos", "Hipóteses", "Estáveis (real)", "Placebo (média)", "Placebo (máx.)"],
                  [[r.tf, fmt(r.eventos), fmt(r.hipoteses), fmt(r.estaveis_real), fmt(r.placebo_media, 0), fmt(r.placebo_max)] for r in CCS], weights=[4, 4, 4, 4, 4, 4], sz=16)
        LT = CT[(CT.grade_min == 15) & (CT.alvo_pts.isin(ladder))].sort_values(["alvo_pts", "lado", "entrada"])
        para(f"Escada de lucro líquido, grade de 15 min ({len(LT)} linhas). Média em pts e em R$ por contrato (já com o custo do cenário).", bold=True, sz=18, after=40)
        hdr = ["Alvo (pts)", "Lado", "Entrada", "Dias", "% alvo", "% desc.", "% valid.", "Média/dia (pts)", "Média/dia (R$)", "Méd. desc.", "Méd. valid.", "t desc.", "t valid.", "Perda média s/ alvo (pts)", "Pior dia (R$)", "MAE médio (R$)", "% p/ empatar", "Anos", "Estável"]
        rows = [[fmt(r.alvo_pts, 1 if r.alvo_pts % 1 else 0), r.lado, r.entrada, fmt(r.dias), fmt(r.pct_alvo, 1, True), fmt(r.pct_desc, 1, True), fmt(r.pct_val, 1, True), fmt(r.media_dia, 1), fmt(r.media_dia * brl, 2),
                 fmt(r.media_desc, 1), fmt(r.media_val, 1), fmt(r.t_desc, 1), fmt(r.t_val, 1), fmt(r.perda_media_sem_alvo), fmt(r.pior_dia * brl), fmt(r.mae_medio * brl), fmt(r.pct_p_empatar, 0, True), r.anos, "sim" if r.estavel else ""] for r in LT.itertuples()]
        table(hdr, rows, weights=[3, 4, 3.5, 3, 3.5, 3.5, 3.5, 4, 4, 3.5, 3.5, 3, 3, 5, 4.5, 4, 4, 9, 3], sz=12)
        ES = CT[CT.estavel].sort_values(["grade_min", "alvo_pts", "lado", "entrada"])
        if len(ES):
            para(f"Combinações que passam no critério estável neste cenário ({len(ES)}; compare com o placebo da tabela acima):", bold=True, sz=18, after=40)
            rows = [[fmt(r.grade_min), r.entrada, r.lado, fmt(r.alvo_pts, 1 if r.alvo_pts % 1 else 0), fmt(r.pct_alvo, 1, True), fmt(r.media_dia, 2), fmt(r.media_dia * brl, 2), fmt(r.media_desc, 2), fmt(r.media_val, 2), fmt(r.t_desc, 1), fmt(r.t_val, 1), fmt(r.perda_media_sem_alvo), fmt(r.pior_dia * brl), fmt(r.pct_p_empatar, 0, True), r.anos] for r in ES.itertuples()]
            table(["Grade", "Entrada", "Lado", "Alvo", "% alvo", "Média (pts)", "Média (R$)", "Méd. desc.", "Méd. valid.", "t desc.", "t valid.", "Perda média s/ alvo", "Pior dia (R$)", "% p/ empatar", "Anos"], rows, weights=[2.5, 3.5, 4, 3, 3.5, 3.5, 3.5, 3.5, 3.5, 3, 3, 5, 4.5, 4, 9], sz=12)
        note("Média positiva com taxa de alvo de 90–99% e perda média grande nos dias sem alvo é o formato de quem recebe pouco com frequência e perde muito raramente: a média só vale se superar o placebo e se a perda rara couber na sua margem.")

    h1("7. Tabela completa: todos os horários × lado × alvo (grades 60, 30 e 15 min)")
    for g in (60, 30, 15):
        Xg = T[T.grade_min == g].sort_values(["lado", "alvo_pts", "entrada"])
        h2(f"Grade de {g} min — {len(Xg)} linhas")
        hdr = ["Entrada", "Lado", "Alvo", "Nível", "Dias", "% alvo", "Wilson 95%", "% desc.", "% valid.", "Média/dia", "Méd. desc.", "Méd. valid.", "Dias s/ alvo", "Perda média s/ alvo", "Pior dia", "MAE médio", "% p/ empatar", "Min. mediana", "Anos", "Estável"]
        rows = [[r.entrada, r.lado, fmt(r.alvo_pts, 1 if r.alvo_pts % 1 else 0), r.nivel, fmt(r.dias), fmt(r.pct_alvo, 1, True), fmt(r.wilson95, 1, True), fmt(r.pct_desc, 1, True), fmt(r.pct_val, 1, True), fmt(r.media_dia, 1), fmt(r.media_desc, 1), fmt(r.media_val, 1),
                 fmt(r.dias_sem_alvo), fmt(r.perda_media_sem_alvo), fmt(r.pior_dia), fmt(r.mae_medio), fmt(r.pct_p_empatar, 0, True), fmt(r.min_mediana), r.anos, "sim" if r.estavel else ""] for r in Xg.itertuples()]
        table(hdr, rows, weights=[3.5, 4, 3, 3.5, 3, 3.5, 4, 3.5, 3.5, 4, 4, 4, 3.5, 5, 4.5, 4, 4, 3.5, 9, 3], sz=12)
    note("As grades de 1 e de 5 minutos (milhares de linhas) estão nos CSV: docs/relatorios/mba/b3/tabela/. Todos os números das seções 2–6 vêm desses arquivos.")

    h1("8. Limites e avisos")
    for t in [
        "Retrospectivo (2024 a 2026), com custo estimado e sem corretagem/emolumentos; o resultado real depende de latência e fila de execução. A entrada na abertura do minuto é estimativa de trajetória.",
        "Sem stop: a perda dos dias sem alvo pode ser várias vezes o ganho; veja Pior dia, MAE e o pior resultado em R$ por contrato.",
        "A série contínua é sem ajuste e inclui o efeito de nível (WIN +60% no período): COMPRA é favorecida; padrões de COMPRA em todo horário refletem a tendência, não o horário.",
        "Muitos testes: o número que passa no critério estável precisa ser comparado ao placebo da mesma tabela; sem superar o placebo é acaso.",
        "Fluxo de ordens (agressor) e book só existem nos contratos específicos (WINZ26, WDOX26) e ainda não têm amostra suficiente; não entram aqui.",
    ]:
        bullet(t)

    NS = ('xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"')
    sect = (f'<w:sectPr><w:footerReference w:type="default" r:id="rId3"/><w:pgSz w:w="{PAGE_W}" w:h="{PAGE_H}" w:orient="landscape"/>'
            f'<w:pgMar w:top="{MARG}" w:right="{MARG}" w:bottom="{MARG + 200}" w:left="{MARG}" w:header="300" w:footer="300" w:gutter="0"/></w:sectPr>')
    document = f'<?xml version="1.0" encoding="UTF-8" standalone="yes"?><w:document {NS}><w:body>{"".join(BODY)}{sect}</w:body></w:document>'
    styles = f'''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<w:styles {NS}><w:docDefaults><w:rPrDefault><w:rPr><w:rFonts w:ascii="Arial" w:hAnsi="Arial" w:cs="Arial" w:eastAsia="Arial"/><w:sz w:val="19"/><w:szCs w:val="19"/><w:lang w:val="pt-BR"/></w:rPr></w:rPrDefault>
<w:pPrDefault><w:pPr><w:spacing w:after="80" w:line="252" w:lineRule="auto"/></w:pPr></w:pPrDefault></w:docDefaults>
<w:style w:type="paragraph" w:default="1" w:styleId="Normal"><w:name w:val="Normal"/><w:qFormat/></w:style>
<w:style w:type="paragraph" w:styleId="Title"><w:name w:val="Title"/><w:basedOn w:val="Normal"/><w:qFormat/><w:rPr><w:b/><w:color w:val="1F3864"/><w:sz w:val="40"/><w:szCs w:val="40"/></w:rPr></w:style>
<w:style w:type="paragraph" w:styleId="Heading1"><w:name w:val="heading 1"/><w:basedOn w:val="Normal"/><w:next w:val="Normal"/><w:qFormat/><w:pPr><w:keepNext/><w:outlineLvl w:val="0"/></w:pPr><w:rPr><w:b/><w:color w:val="1F3864"/><w:sz w:val="30"/><w:szCs w:val="30"/></w:rPr></w:style>
<w:style w:type="paragraph" w:styleId="Heading2"><w:name w:val="heading 2"/><w:basedOn w:val="Normal"/><w:next w:val="Normal"/><w:qFormat/><w:pPr><w:keepNext/><w:outlineLvl w:val="1"/></w:pPr><w:rPr><w:b/><w:color w:val="2F5496"/><w:sz w:val="26"/><w:szCs w:val="26"/></w:rPr></w:style>
</w:styles>'''
    footer = f'<?xml version="1.0" encoding="UTF-8" standalone="yes"?><w:ftr {NS}><w:p><w:pPr><w:jc w:val="center"/></w:pPr><w:r><w:rPr><w:sz w:val="16"/></w:rPr><w:t xml:space="preserve">MBA_B3 — {name} · página </w:t></w:r><w:r><w:rPr><w:sz w:val="16"/></w:rPr><w:fldChar w:fldCharType="begin"/></w:r><w:r><w:rPr><w:sz w:val="16"/></w:rPr><w:instrText xml:space="preserve"> PAGE </w:instrText></w:r><w:r><w:rPr><w:sz w:val="16"/></w:rPr><w:fldChar w:fldCharType="end"/></w:r></w:p></w:ftr>'
    ctypes = ('<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/>'
              '<Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/><Override PartName="/word/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.styles+xml"/>'
              '<Override PartName="/word/settings.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.settings+xml"/><Override PartName="/word/footer1.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.footer+xml"/>'
              '<Override PartName="/docProps/core.xml" ContentType="application/vnd.openxmlformats-package.core-properties+xml"/></Types>')
    rels = ('<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/>'
            '<Relationship Id="rId2" Type="http://schemas.openxmlformats.org/package/2006/relationships/metadata/core-properties" Target="docProps/core.xml"/></Relationships>')
    docrels = ('<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>'
               '<Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/settings" Target="settings.xml"/><Relationship Id="rId3" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/footer" Target="footer1.xml"/></Relationships>')
    settings = f'<?xml version="1.0" encoding="UTF-8" standalone="yes"?><w:settings {NS}><w:zoom w:percent="100"/><w:defaultTabStop w:val="720"/></w:settings>'
    core = (f'<?xml version="1.0" encoding="UTF-8" standalone="yes"?><cp:coreProperties xmlns:cp="http://schemas.openxmlformats.org/package/2006/metadata/core-properties" xmlns:dc="http://purl.org/dc/elements/1.1/" xmlns:dcterms="http://purl.org/dc/terms/" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance">'
            f'<dc:title>{name} — tabela completa</dc:title><dc:creator>MBA_B3</dc:creator><dcterms:created xsi:type="dcterms:W3CDTF">2026-10-20T00:00:00Z</dcterms:created></cp:coreProperties>')
    os.makedirs(os.path.dirname(os.path.abspath(a.out)), exist_ok=True)
    with zipfile.ZipFile(a.out, "w", zipfile.ZIP_DEFLATED) as z:
        z.writestr("[Content_Types].xml", ctypes); z.writestr("_rels/.rels", rels); z.writestr("word/document.xml", document)
        z.writestr("word/styles.xml", styles); z.writestr("word/settings.xml", settings); z.writestr("word/footer1.xml", footer)
        z.writestr("word/_rels/document.xml.rels", docrels); z.writestr("docProps/core.xml", core)
    print("OK", a.out, f"{os.path.getsize(a.out) / 1024:.0f} KB")


if __name__ == "__main__":
    main()
