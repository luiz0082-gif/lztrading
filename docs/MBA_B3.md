# MBA_B3 — coletor de pesquisa para a B3 (B3-1.00)

Fork do MarketBehaviorAnalyzer v1.23 para a bolsa brasileira. **Não negocia**: nenhuma ordem é enviada, portanto não há grupos de Profit, Risco ou Stop Loss (a regra "SL desativado por padrão" não se aplica a um coletor).

Código: `MQL5/Experts/MBA_B3/` (`MBA_B3_EA.mq5` + `MBA_B3_Core.mqh`). O MBA de ouro/forex (`MQL5/Experts/MarketBehaviorAnalyzer/`) **não foi alterado**.
Não há script de histórico para a B3: o EA faz o backfill sozinho (mesmo mecanismo da v1.23).

## Como usar

- **Uma instância por símbolo** (um gráfico por ativo). A unidade econômica de risco/coleta é o símbolo do gráfico.
- Futuros: WIN e WDO (use o contrato vigente, por exemplo `WINZ26`, ou a série contínua que a corretora oferecer). Ações: um gráfico por papel (PETR4, VALE3...).
- Saída: `Common\Files\MarketBehaviorAnalyzer_B3\<corretora>\<símbolo>\LIVE\...` (mesma árvore do MBA: CANDLES, EVENTS, FORWARD, FORWARD_TIME, TICKS, RAW_TICKS, DOM, NEWS, META, LOGS, RUNS).
- Schema `B3-1` (string). **Não misturar** com pastas do MBA de ouro (schema `3`); a pasta raiz padrão já é separada.
- Auditoria: `tools/mba/mba_audit.py --live <pasta LIVE> --schema B3-1` aceita o schema, mas **não foi testado** com dados B3 e suas verificações podem assumir colunas do MBA de forex.

## O que muda em relação ao MBA de ouro/forex

| Tema | MBA ouro/forex | MBA_B3 |
|---|---|---|
| Relógio de análise | UTC | **BRT (UTC−3, sem horário de verão)**. `hour`, `minute`, `slot_hhmm`, `week_start`, `session` estão em BRT; `utc_time` continua gravado |
| Fuso do servidor | regra de fechamento de NY (UTC+2/+3) | offset do servidor lido do terminal; AUTO nunca usa a regra de NY |
| Histórico anterior a 17/02/2019 | — | o Brasil tinha horário de verão; `utc_basis` recebe o sufixo `_PRE2019_BR_DST_UNHANDLED` (**não corrigido**, só sinalizado) |
| Sessão | ASIA/LONDON/NY por horas fixas | rótulos pelo pregão do próprio símbolo (`SymbolInfoSessionTrade`): `PRE_ABERTURA`, `ABERTURA`, `MEIO_PREGAO`, `FECHAMENTO`, `POS_FECHAMENTO`, `FORA_DO_PREGAO`; janelas por input |
| Relógio do pregão | — | `min_since_open`, `min_to_close`, `min_since_ny_open` (abertura do pregão de NY às 09:30 ET, regra do horário de verão dos EUA) |
| Níveis de "sessão" | blocos de FX | máxima/mínima desde a abertura do pregão do dia |
| Volume | `tick_volume` | adiciona `real_volume_avg` e `real_volume_ratio` (volume real da bolsa) |
| Fluxo | contagem de ticks | **negócios com agressor** (`TICK_FLAG_BUY/SELL`): `trade_count`, `traded_volume`, `buy_volume`, `sell_volume`, `delta_volume`, `delta_ratio`, `aggressor_coverage`, `vwap` por candle e por linha de TICKS |
| RAW_TICKS | `tick_direction` por preço médio | `tick_direction` só entre negócios + coluna `trade_side` (`BUY`/`SELL`/`UNKNOWN`/`NONE`) |
| Auditoria OHLC | só gráfico por Bid | gráfico por **Last** compara com os preços dos negócios; por Bid compara com o Bid |
| Contrato | — | `contract_expiry`, `days_to_expiry`, `near_expiry` (`TRUE/FALSE/NA/UNKNOWN`) em cada candle |
| Unidade de preço | `_Point` | input `InpUnitMode`: `POINT`, `TICK` ou `CUSTOM`; registrada em `META/symbol_spec` |
| Book (DOM) | desligado | **ligado por padrão**, com topo do livro: `best_bid_size`, `best_ask_size`, `top5_*`, `top5_imbalance` |
| Calendário | `USD` | `BRL,USD`, importância ≥ 2 |
| Inputs | lista plana | grupos numerados `01 … 10` |

## Unidade de preço (obrigatório conferir)

Todas as colunas `*_points` usam `MBA_Unit()`. Ponto, tick e valor monetário **não são equivalentes** na B3:

- **WIN**: tipicamente ponto = 1 ponto de índice e tick = 5 pontos. `POINT` mede em pontos de índice.
- **WDO**: ponto e tick dependem da especificação da corretora (cotação com 3 casas, tick 0,5). Para medir em "pontos" de dólar (1,0 = R$ 10 por contrato) use `CUSTOM` com `InpCustomUnit=1.0`.
- Os alvos `InpTimeFwdTargetP1..P3` estão na unidade escolhida. O padrão 100/200/300 foi pensado para o WIN em pontos de índice; **ajuste para o WDO**.
- Confira a linha de `META/symbol_spec` (colunas `point`, `tick_size`, `tick_value`, `price_unit`, `price_unit_value`) antes de qualquer análise. Distância de preço e resultado financeiro são cálculos separados.

## Contratos futuros e rolagem

- `near_expiry=TRUE` quando `days_to_expiry <= InpNearExpiryDays` (padrão 5). **Esse limiar é uma suposição**; a janela real de rolagem de liquidez deve ser verificada por contrato.
- Em série contínua, o vencimento lido agora não descreve candles antigos: nesses casos `days_to_expiry` fica vazio e `near_expiry=UNKNOWN`. Saltos de preço na troca de contrato não são removidos.
- Pesquisa anterior do projeto indicou que padrões ligados à rolagem eram artefato (ver análise do AUDUSD). Exclua candles `near_expiry=TRUE/UNKNOWN` ou analise-os separadamente.

## Ações

Cada papel exige sua própria instância. Não há ajuste de proventos/desdobramentos: o histórico é o que a corretora entrega. Leilões de abertura/fechamento e mercado fracionário (sufixo `F`) não são separados: apenas aparecem nos rótulos de horário e nos ticks.

## Limitações conhecidas e hipóteses não verificadas

1. **Não foi executado em nenhum terminal.** Só foi compilado (MetaEditor, IC Markets: 0 erros, 0 avisos). Nenhum CSV B3 foi gerado ou auditado.
2. **Achado na Clear (20/10/2026):** nos ticks históricos das séries contínuas `WIN$`/`WDO$` todos os negócios vêm com `flags=1336` (BUY) e sem Bid/Ask, mesmo com o preço caindo; ou seja, o lado do agressor não é real nesse histórico. O coletor agora grava `aggressor_status` (`OK`, `ONE_SIDED_SUSPECT`, `LOW_COVERAGE`, `NO_TRADES`) e só preenche `delta_*` quando é `OK`; `buy_volume`/`sell_volume` brutos são mantidos. Os ticks ao vivo e os do contrato específico (ex.: `WINZ26`) ainda não foram verificados. Que o terminal da corretora entregue `TICK_FLAG_BUY/SELL` nos negócios é uma hipótese. `aggressor_coverage` (fração do volume com lado definido) mede isso; se for baixa, `delta_*` não é confiável.
3. Que os horários de `SymbolInfoSessionTrade` estejam no relógio do servidor, e que o servidor seja BRT, é hipótese; confira a linha `INFO:SessionBounds` em `LOGS/errors` (mostra abertura/fechamento em BRT) e `server_utc_offset_sec`.
4. A profundidade do histórico (candles e ticks) depende da corretora; `InpTickHistoryDays=120` ainda limita o fluxo de ordens a barras recentes.
5. O volume do book pode ser inútil se a corretora entregar dado saturado ou sintético (problema visto no ouro); verifique se `total_*_volume` varia.
6. Pregão estendido, leilões e feriados da B3 não têm calendário próprio: a cobertura esperada deve ser decidida na análise, sem tratar lacunas como "ausência de movimento".
7. Comissão e custos da B3 (corretagem, emolumentos) ficam em `InpCommissionPerLotDeclared` (0 = desconhecida).

## Antes de confiar nos dados

1. Rodar em conta demo B3 por pelo menos 1 pregão e conferir `LOGS/errors`, `META/symbol_spec` e `META/data_quality`.
2. Conferir `aggressor_coverage` e a auditoria OHLC (`ohlc_vs_ticks`).
3. Só então analisar com o protocolo `.claude/skills/mba-research/SKILL.md` (BRT, treino/validação cronológicos, controle de testes múltiplos).

## Análise dos dados (WIN/WDO, 24/01/2024–19/10/2026)

- Relatório: `docs/relatorios/RELATORIO-MBA-B3-WIN-WDO-2026-10-20.md`. Séries recomendadas para pesquisa: `WIN$N` / `WDO$N` (por liquidez, sem ajuste) para candles e horário; contratos específicos (`WINZ26`, `WDOX26`) para fluxo (agressor) e book. As séries `$N` trazem o agressor sempre como compra e o book vazio.
- Pipeline reproduzível: `python tools/mba/mba_b3_run_all.py --root "<Common>/Files/MarketBehaviorAnalyzer_B3/<corretora>" --cache <pasta_temporaria>` (logs em `docs/relatorios/mba/b3/logs/`). Scripts `tools/mba/mba_b3_*.py`; verificação independente em `mba_b3_verify.py`.
- Fatos do mercado observados nos dados: sessão regular real 09:00–18:24 (WIN) e 18:29 (WDO); WIN tem R$ 0,20 por ponto e tick de 5 pontos; WDO tem R$ 10 por ponto de 1,0 e tick de 0,5; a série contínua tem salto de rolagem (WIN nas quartas de vencimento dos meses pares, WDO no último pregão do mês).
- Pendência do coletor (rótulos apenas): quando o terminal não informa as sessões do símbolo, o fechamento padrão é 18:00 (`InpFallbackCloseBRTMin=1080`), mas o real é 18:25 (WIN) / 18:30 (WDO).
- **Reanálise no formato do ouro (20/10/2026):** `docs/relatorios/WIN-TABELA-COMPLETA-2026-10-20.docx` e `WDO-TABELA-COMPLETA-2026-10-20.docx` (tabela completa por horário em grades de 1 a 60 min, espera do alvo sem temporizador, condições intraday de M1 a H1, com placebo). Teste adiante: `tools/mba/mba_b3_forward.py` com a lista congelada em `docs/relatorios/mba/b3/forward/`.
