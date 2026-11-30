# Relatório completo e explicativo do MBA (MarketBehaviorAnalyzer) — 12/11/2026

> **O que este documento é.** (1) Um inventário auditado de todos os CSV do MBA que existem hoje em disco (metadados: pasta, tipo, tamanho, datas, cabeçalho). (2) Uma explicação, em linguagem simples, do que cada arquivo significa. (3) Uma consolidação do que os estudos anteriores do projeto concluíram com esses dados.
> **O que ele NÃO é.** Não rodei estatística nova nesta sessão: as conclusões abaixo vêm dos relatórios já existentes em `docs/relatorios/` (citados em cada seção). Contagens de linhas não foram refeitas (os arquivos somam ≈ 47 GB); usei tamanho em disco e data de modificação.
> **Estado:** nenhum CSV foi apagado. Este relatório foi escrito antes de qualquer limpeza.

---

## 1. Resumo executivo (leia só isto se tiver pressa)

**Fatos observados**
1. O MBA ocupa **≈ 47 GB em ≈ 2.600 arquivos CSV (soma do inventário por pasta)** na pasta `Common\Files` do MT5: ≈ 24 GB de forex/metais/índices/petróleo (`MarketBehaviorAnalyzer`) e ≈ 23 GB de B3 (`MarketBehaviorAnalyzer_B3`, incluindo 2 GB de um arquivo de teste de 20/10).
2. Só **um coletor ainda está gravando**: o do **ouro (XAUUSD) na corretora Raw/IC** (último arquivo modificado em 12/11/2026). Todos os outros ativos de forex pararam de ser coletados em **16–27/10/2026**; a coleta B3 parou entre **03 e 06/11/2026**.
3. Os dados brutos de **USDJPY, EURJPY, GBPJPY, USDCHF e DXY já não estão mais nesta pasta** (o próprio relatório de 18/10 avisa que "os dados brutos saíram da pasta"). As conclusões sobre eles só existem nos relatórios e CSVs derivados em `docs/relatorios/mba/`; **não dá para refazer** esses estudos sem recoletar.
4. Resultado de todos os estudos feitos com esses dados (ver seção 6): **o relógio prevê bem o quanto o preço anda (volatilidade), mas quase não prevê a direção**. Fora do ouro, nenhum padrão direcional passou em todos os controles.

**Inferências estatísticas (já feitas nos relatórios de origem)**
- Ouro, **VENDA 12:15–12:29 (servidor)**: único padrão direcional que passou em descoberta, validação cronológica, correção de múltiplos testes e confirmação em M1/M5 — mas com cauda grande de perda e dependente do fuso de Londres (teste de falsificação marcado para 26–30/10 e ainda não confirmado neste relatório).
- B3 (WIN/WDO): ≈ 78 mil hipóteses testadas, **0 padrões confirmados**; só atividade/volatilidade é estável.

**Hipóteses ainda não testadas / limitações**
- Nenhum padrão foi validado em backtest com ticks reais, comissão e slippage. **Nada aqui prova lucratividade.**

---

## 2. O que é o MBA e como ler a pasta (explicação simples)

O MBA é um **coletor**: ele não negocia. A cada candle fechado, grava uma "ficha" do que aconteceu e, depois, o que o preço fez nos minutos/candles seguintes. A ideia é ter uma base para perguntar "isso se repete?".

**Caminho:** `%APPDATA%\MetaQuotes\Terminal\Common\Files\MarketBehaviorAnalyzer\<corretora>\<símbolo>\LIVE\<tipo>\…`
(B3: `MarketBehaviorAnalyzer_B3\Clear__XP_Investimentos_CCTV\<símbolo>\…`)

| Subpasta (tipo) | O que contém, em português | Para que serve | Tamanho típico |
|---|---|---|---|
| **CANDLES** | Uma linha por candle (OHLC, volume, spread, offset de fuso por linha, origem `LIVE` ou `BACKFILL_SERVER`) em cada timeframe (M1…D1) | Base de preço; cobertura e qualidade | 0,2–0,7 GB por ativo |
| **EVENTS** | Para cada candle: contexto conhecido *antes* (estrutura anterior, níveis, notícias) e características do próprio candle (corpo, pavio, ATR, ticks) | Procurar condições que antecedem movimentos | 0,25–0,75 GB por ativo |
| **FORWARD** | O que o preço fez nos N candles seguintes (retorno, melhor/pior excursão) | Resultado de cada evento por barras | até 2 GB (ouro, WIN, WDO) |
| **FORWARD_TIME** | Idem, mas por **tempo** (1, 3, 5, 10, 15, 30, 60, 120, 240 min) e com tempo até tocar alvos | Estudo de alcance por pontos e horizonte | 2–4,6 GB (ouro, WIN, WDO) |
| **TICKS** | Resumo de ticks **por candle** (quantidade, spread, desequilíbrio) | Custo real (spread) e atividade | 20–40 MB |
| **RAW_TICKS** | Cada tick cronológico (bid/ask) | Única fonte confiável de execução (ask para compra, bid para venda) | 55 MB a 5,6 GB |
| **NEWS** | Calendário econômico (importância, previsão, divulgado) | Reação a notícias | ≈ 1,2 MB |
| **DOM** | Livro de ofertas (desligado por padrão; quase vazio) | — | ≈ 0 |
| **META / LOGS / RUNS** | Qualidade da coleta (`data_quality`), especificação do contrato (`symbol_spec`), erros e execuções | Auditoria | < 6 MB |

Chaves e anti-vazamento (do `docs/MBA.md`): o mesmo evento nunca vira duas linhas (`event_key` = corretora|símbolo|timeframe|hora da barra|origem); colunas *antes do evento* ficam separadas das que descrevem o próprio candle, para não usar o futuro na previsão.

---

## 3. Inventário por série (estado em 12/11/2026)

### 3.1 Forex, metais, índices, petróleo — `MarketBehaviorAnalyzer`

Corretora **First_Prudential_Markets_Lim** (≈ conta FP) e **Raw_Trading_Ltd** (≈ conta IC Markets; correspondência inferida pelos nomes dos terminais, não declarada nos arquivos que li).

| Ativo | Corretora | Total CSV | CANDLES | EVENTS | RAW_TICKS | Outros | Período dos arquivos | Situação |
|---|---|---:|---:|---:|---:|---|---|---|
| XAUUSD (ouro) | Raw/IC | **9,6 GB** | 252 MB | 273 MB | 2,6 GB | FORWARD 1,8 GB, **FORWARD_TIME 4,6 GB**, TICKS 41 MB | 16/10 → **12/11** | **coleta ativa** |
| XAGUSD (prata) | Raw/IC | 1,5 GB | 621 MB | 686 MB | 185 MB | TICKS 32 MB | 17–18/10 | parada |
| US30 | Raw/IC | 0,7 GB | 233 MB | 251 MB | 161 MB | TICKS 35 MB | 16–18/10 | parada |
| US500 | Raw/IC | 1,4 GB | 614 MB | 678 MB | 84 MB | TICKS 33 MB | 18/10 | parada |
| USTEC | Raw/IC | 1,7 GB | 625 MB | 682 MB | 362 MB | TICKS 35 MB | 18/10 | parada |
| DE40 | Raw/IC | 1,4 GB | 597 MB | 654 MB | 119 MB | TICKS 34 MB | 18/10 | parada |
| XBRUSD (Brent) | Raw/IC | 1,3 GB | 572 MB | 635 MB | 79 MB | TICKS 30 MB | 18/10 | parada |
| XTIUSD (WTI) | Raw/IC | 1,4 GB | 611 MB | 678 MB | 85 MB | TICKS 32 MB | 18/10 | parada |
| AUDUSD | FP | 1,5 GB | 690 MB | 751 MB | 55 MB | TICKS 35 MB | 18/10 | parada |
| BTCUSD | FP | 0,8 GB | 321 MB | 345 MB | 103 MB | TICKS 9 MB | 18/10 | parada |
| EURUSD | FP | 1,6 GB | 693 MB | 756 MB | 102 MB | TICKS 37 MB | 22–27/10 | parada |
| NZDUSD_r | FP | 0,95 GB | 411 MB | 449 MB | 81 MB | TICKS 9 MB | 18/10 | parada |
| XAUUSD | FP | 0,09 GB | 0,7 MB | 0,8 MB | 87 MB | — | 18/10 | quase só ticks (candles mínimos) |

Observações explicativas:
- **Só o ouro Raw tem FORWARD/FORWARD_TIME** (os dois arquivos mais pesados). Os demais ativos têm apenas CANDLES/EVENTS/TICKS/RAW_TICKS: o "o que aconteceu depois" dos outros ativos foi calculado dos candles pelos scripts `tools/mba/mba_reach_*.py`.
- Datas "18/10" são a data da última modificação (momento em que o coletor foi parado), **não** o período dos candles: os candles de timeframes maiores cobrem anos (M15 desde 01/2024; M5 desde 05/2025; M1 variável — ver seção 4).
- O XAUUSD da FP tem 0,7 MB de candles: é uma coleta mínima, não a base do ouro; a base do ouro é a Raw/IC.

### 3.2 B3 — `MarketBehaviorAnalyzer_B3` (Clear / XP)

| Série | Total | CANDLES | EVENTS | FORWARD | FORWARD_TIME | RAW_TICKS | Período |
|---|---:|---:|---:|---:|---:|---:|---|
| WIN$N (mini-índice, série contínua por liquidez) | 10,2 GB | 346 MB | 301 MB | 2,0 GB | 2,0 GB | 5,6 GB | 20/10 → 06/11 |
| WDO$N (mini-dólar, contínua) | 5,1 GB | 346 MB | 304 MB | 2,0 GB | 2,0 GB | 425 MB | 20/10 → 06/11 |
| WINZ26 (contrato do vencimento) | 5,2 GB | 31 MB | 28 MB | 185 MB | 177 MB | 4,7 GB | 20/10 → 05/11 |
| WDOX26 (contrato do vencimento) | 0,7 GB | 20 MB | 18 MB | 119 MB | 113 MB | 396 MB | 20/10 → 03/11 |
| **Arquivo teste1 (20/10 10:09)**, 4 séries | 2,0 GB | — | — | — | — | — | 20/10 (snapshot antigo) |

- `$N` = série **contínua** (histórico longo, sem ajuste); `Z26`/`X26` = contrato específico de vencimento (histórico curto, ticks reais).
- Situação: **parada** (última modificação 03–06/11). Há também pastas de EAs que gravam seus próprios dados no terminal Clear; elas estão no relatório geral de CSV, não aqui.

---

## 4. Qualidade e cobertura dos dados (auditoria já feita no estudo de 17/10)

Fonte: `INVESTIGACAO-ALCANCE-HORARIO-MBA-2026-10-17.md` (seção A) e `docs/MBA.md`. **Não reauditei linha por linha nesta sessão.**

| Verificação | Resultado reportado |
|---|---|
| Duplicatas, linhas fora de ordem, OHLC incoerente | **Nenhuma** nos 10 ativos analisados |
| Alinhamento M15 × M1 agregado | 100% |
| M15 | 708–712 dias (desde 01/2024) na maioria dos ativos |
| M5 | ≈ 369–370 dias |
| **M1** | **só 140–158 dias (a partir de março/abril de 2026) em 7 dos 10 ativos**; ouro 146 dias (26/03→16/10); prata, EURJPY e GBPJPY têm 708–711 dias |
| Causa do M1 curto | bug do teto de catch-up (corrigido na v1.23.1), **não** limite da corretora; o histórico ainda não foi refeito |
| Spread por tick | só existe em 12–62% das barras; o resto usa perfil por horário |
| Rolagem (23:00–01:15 servidor) | bid distorcido pelo spread; **gera "padrões" falsos** em todo ativo de FX |

Consequência prática: resultados **minuto a minuto** de 7 ativos são exploratórios (um regime, ~85 dias de descoberta e ~57 de validação); só valem se confirmados em M5/M15.

Fuso: o servidor é UTC+3 no horário de verão americano e UTC+2 no resto; cada linha traz o `server_utc_offset_sec`. Londres = servidor −2 h (verão) e NY = servidor −7 h. O coletor v1.23 grava o horário original do servidor e o UTC calculado por regra, com `dst_rule_mismatch` quando o relógio ao vivo discorda.

---

## 5. Como cada pergunta foi respondida (método, sem jargão)

1. **Entrada:** sempre na abertura da barra do horário; compra no *ask*, venda no *bid* (preço executável).
2. **Alcance:** "o preço chegou a +k pontos em algum momento dentro de 60 ou 240 minutos?" (não exige fechar acima).
3. **Quando alvo e limite caem no mesmo candle:** ordem desconhecida → contado como **perda** (conservador).
4. **Descoberta × validação:** os primeiros 60% dos dias descobrem; os 40% finais só confirmam.
5. **Testes múltiplos:** com ~1 milhão de combinações, algumas passam por sorte; usa-se correção Benjamini–Hochberg e **placebo** (embaralhar horários/datas). Um padrão só conta se passa **mais vezes que o placebo**.
6. **Custos:** spread medido, swap e comissão (esta última **não incluída**, pois a conta não declarava).

Dois erros metodológicos encontrados e corrigidos nos estudos (importantes para qualquer reanálise): (a) tirar média *por dia* vazava o futuro e fazia o ouro parecer ter 635 padrões estruturais — por entrada, são 0; (b) a venda tem de pagar o spread da barra de **saída**.

---

## 6. O que os dados mostraram

### 6.1 Forex, metais, índices e petróleo (período 01/2024 → 10/2026)

| Ativo | Custo (spread ÷ ATR M5) | Resultado dos horários puros vs. acaso | Candidato (hora do servidor) | Confiança |
|---|---|---|---|---|
| **XAUUSD** | 0,02 | 32 vs. 6 → acima do acaso | **Venda 12:15–12:29**; compras 01:00–01:15 (alvo 500); 23:00 (3 h) — esta última **não confirmada** | **A**, com cauda grande (pior dia −17.707 pts) |
| XAGUSD | 0,21 | 0 vs. 1 | nenhum | C |
| USDJPY / EURJPY / GBPJPY | 0,07 / n.d. / n.d. | acaso a marginal | compra de manhã na Ásia com H4/semanal em baixa; **compra 22:10–22:35** nos três ao mesmo tempo | B (um fator comum, não 3 confirmações) |
| USDCHF, NZDUSD | 0,22 / 0,26 | acaso | venda 10–11h; venda 01–02h às segundas | B− |
| AUDUSD, DXY | 0,63 / 1,19 | nada | fraco, spread alto demais | C |
| US30, USTEC, US500 | 0,05 / 0,055 / 0,15 | acima do acaso, mas **só compras** | efeito é a alta do período + cauda enorme (pior dia até −146 mil pts) | C |
| DE40 | 0,05 | 55 vs. 32 | **compra 09:00 por 45 min** (M30) | B+ (hipótese a conferir) |
| XTIUSD / XBRUSD | 0,16 / 0,08 | acima do acaso | venda 02h (semanal em alta) / venda 05–09h (ATR alto) | B |
| BTCUSD | 0,11 | — | nada | C (descartado) |

Estudos posteriores (nada superou o ouro): AUDUSD, BTCUSD e DXY **sem padrão operável** (os padrões de AUDUSD eram artefato do spread de rolagem); mineração DXY: 0 padrões; estudo de alcance em 10 ativos: **só ouro 12:15 VENDA e iene 22:1x COMPRA (marginal, ≈ zero após comissão)**.

**Achados gerais (fatos + inferências):**
- **Volatilidade é previsível pelo relógio:** no ouro, 300 pts em 60 min têm 72–74% de alcance às 15–17h e 34% às 23h. Útil para escolher alvo e para saber **quando não operar**; não dá direção.
- **Rolagem é armadilha sistemática:** qualquer varredura com velas de bid acha "padrões" entre 23:00 e 01:15. Excluir ou usar *ask* de `RAW_TICKS`.
- **Alvo pequeno sem stop acerta 90–99%**, mas a média é decidida pela cauda (pior operação −960 a −13.920 pts).
- **Corrida simétrica** (alvo k contra limite k): nenhum ativo passa de 50% depois do spread.
- **Gap de segunda:** em FX 70–84% dos gaps são para baixo = viés de bid deprimido na abertura; só vale investigar no ouro e no US30, com ask.
- **Leve reversão diária** no ouro, prata e US30 (53–56%): fraca, não significativa após correção.

**Hipótese em aberto (não resolvida por falta de dado confirmado aqui):** o ouro 12:15 VENDA segue Londres (10:15) ou o relógio do servidor? O teste natural era 26–30/10 (Londres no inverno, servidor ainda +3 → o padrão deveria aparecer às 13:15–13:29). O LondonDrop EA demo (`docs/LondonDrop.md`) é o instrumento desse teste; o resultado **não foi consolidado neste relatório**. Nos CSV de resultado do LondonDrop (IC) vi 12 operações com −US$ 192,64 e 83% de acerto — amostra pequena demais para concluir.

### 6.2 B3 — WIN e WDO (24/01/2024 → 19/10/2026)

Fonte: `RELATORIO-MBA-B3-WIN-WDO-2026-10-20.md`.

**Fatos**
- 673 (WIN) e 676 (WDO) dias utilizáveis; ≈ 385 mil candles M1 cada; sessão real 09:00–18:24 (WIN) e 18:29 (WDO).
- **≈ 78 mil hipóteses testadas; Faixa A (confirmada): 0; Faixa B (exploratória): 0.** O placebo aprova ≈ 0 → o procedimento não inventa padrões.
- **Poder do teste:** só detecta efeitos ≥ 0,3 desvio-padrão por operação (≈ 35–55 pts no WIN; 1,3–2 pts no WDO). Efeitos menores podem existir e não seriam vistos com 2,7 anos.
- **Estável e útil (não direcional):** perfil de atividade idêntico entre descoberta e validação (correlação 0,99); 10:00–11:00 é a janela mais ativa e 13:00–17:00 a mais parada; volatilidade agrupa; FOMC move 2,7–3,6× o normal, Payroll/CPI 1,9–2,9×.
- **"Pegar pontos" sem stop não é lucrativo:** COMPRA de 200 pts em 60 min às 09:30 alcança 72%, mas os dias sem alvo perdem muito mais; pior caso −R$ 4.720 por contrato de WIN, excursão contra a posição até 28.345 pts.

**Candidatos fracos (hipóteses, não regras)**
- WIN: a direção dos primeiros 5–15 min tende a persistir até 17:55 (+176 pts/dia, t=3,3, mas 53–55% de acerto, q=0,31 após FDR, 2024 ≈ 0).
- WDO: compra no fim da tarde, efeito bruto +0,35 a +0,65 pt ≈ custo de 1 tick (0,5 pt) → some após custos.

**Cobertura B3 após a coleta de 20/10 a 06/11:** os dados novos (WINZ26, WDOX26, ticks) permitiram calibrar os EAs B3 (`docs/CALIBRACAO_EAs_B3_2026-11-04.md`); não houve nova varredura estatística formal após 20/10.

---

## 7. Armadilhas que o histórico do MBA ensinou (checklist para o futuro)
1. Nunca tirar média por dia em sinais condicionais (vaza o futuro).
2. Sempre pagar o spread da barra de saída na venda.
3. Excluir 23:00–01:15 do servidor ou usar ticks com ask.
4. Nunca tratar candles sobrepostos como observações independentes.
5. Nunca comparar ativos em pontos absolutos (100 pts de ouro = US$ 1,00; 100 pts de FX são ~10 pips).
6. Ranking sem validação fora da amostra é exploratório.
7. Antes de dizer "sem movimento", conferir cobertura (M1 curto em 7 ativos).

---

## 8. O que existe e o que se perde se os CSV brutos forem apagados

**Permanece no repositório (não está nas pastas do MT5):**
- Todos os relatórios `docs/relatorios/*MBA*`, tabelas `.docx` por ativo e os CSVs derivados em `docs/relatorios/mba/` (famílias, univariadas, perfis por hora, cobertura, resumo de mineração por ativo, estudo de alcance em `mba/reach/`).
- Scripts reproduzíveis em `tools/mba/`.

**Se perde (irrecuperável sem recoletar):**
- A possibilidade de **refazer ou ampliar** qualquer estudo: novas condições, novos alvos, nova correção de fuso/rolagem com `ask` (os `RAW_TICKS` de 2,6 GB do ouro, 5,6 GB do WIN etc.).
- O **teste prospectivo** do ouro (continua a coleta do XAUUSD Raw; apagar agora corta a série em andamento e o backfill de 1000 dias de M1 levaria horas por símbolo).
- O **M1 completo** que ainda não foi refeito pela v1.23.1.
- A auditoria linha a linha (duplicatas, gaps) — só ficam os resumos.
- Para EURJPY, GBPJPY, USDJPY, USDCHF e DXY isso **já aconteceu**: os brutos já não existem.

Recomendação (não executada): se a limpeza for feita, manter ao menos `XAUUSD` Raw (coleta ativa) e os `RAW_TICKS` do ouro, ou arquivar em disco externo/compactado antes de apagar. O espaço do MBA que **não** é ticks (CANDLES+EVENTS) é ≈ 12 GB e compacta bem em `.zip`.

---

## 9. Limitações deste relatório
1. Nenhuma estatística nova foi calculada; as conclusões são as dos relatórios de 06–20/10/2026.
2. Contagem de linhas, duplicatas e gaps **não foram refeitas** para os arquivos atuais (≈ 47 GB); só metadados de arquivo (pasta, tamanho, datas de modificação, cabeçalho).
3. Datas de modificação indicam quando o coletor parou, não o intervalo de mercado coberto.
4. Mapeamento corretora↔conta (Raw = IC, First Prudential = FP) é inferência pelos nomes de pasta e terminais.
5. O resultado do teste prospectivo do ouro (26–30/10) não foi lido de dados nesta sessão.
6. Nada foi compilado, backtestado ou executado em tester nesta tarefa.

## 10. Anexo — glossário rápido
- **Ponto:** menor passo de preço do símbolo (ouro 0,01; WIN 1 ponto = R$ 0,20/contrato; WDO 1 ponto = R$ 10/contrato).
- **ATR:** amplitude média recente (régua de volatilidade).
- **MFE/MAE:** maior excursão a favor / contra desde a entrada.
- **FDR / Benjamini–Hochberg:** correção para quando se testa muita coisa e algo passa por sorte.
- **Placebo:** repetir o teste com dados embaralhados; se o placebo "acha" tanto quanto o real, o padrão não vale.
- **Rolagem:** virada do dia de 23:00 a 01:15 (servidor), quando o spread explode e o bid afunda.
- **Censura:** evento cuja janela termina sem dado completo; não é fracasso automático.
