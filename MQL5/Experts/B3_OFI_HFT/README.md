# B3_OFI_HFT

Motor de microestrutura para WIN/WDO: Order Flow Imbalance canônico, book imbalance (L1/L3/L5), microprice, fluxo agressor (quando o feed expõe `TICK_FLAG_BUY/SELL`) e resposta de preço. Fibonacci é auxiliar e desligado por padrão. **Independente do produto Forex** — nenhuma classe é compartilhada.

## Arquitetura

```
Include/B3OFIHFT/
  Config.mqh            enums, SB3Params, SB3FeatureSet (vocabulario comum)
  Normalization.mqh      Z-score movel winsorizado (OFI_Z, AggressorDelta_Z)
  MarketData.mqh         MarketBookGet + CopyTicks incremental, capacidade de dados
  BookFeatures.mqh       Depth Imbalance L1/L3/L5, Microprice Displacement
  OFICalculator.mqh      OFI canonico (Cont-Kukanov-Stoikov), 6 ramos
  AggressorFlow.mqh      fluxo agressor explicito/inferido
  PriceResponse.mqh      velocidade/aceleracao/eficiencia, absorcao, vacuo de liquidez
  RegimeClassifier.mqh   classificacao continua de regime
  FibonacciContext.mqh   swing congelado + niveis (auxiliar, opcional)
  SignalEngine.mqh       LongScore/ShortScore, cobertura minima, histerese/cooldown
  EntryEngine.mqh        continuacao / rompimento / reversao / reentrada + filtros obrigatorios
  ExitEngine.mqh         FIXED_NET_TARGET / ORDER_FLOW_REVERSAL / MOMENTUM_FADE / HYBRID
  RiskManager.mqh        guarda de perda diaria, kill switches, consecutive errors
  SessionManager.mqh     sessao real do simbolo, janela manual, troca de contrato, ForceFlat
  ExecutionEngine.mqh    MqlTradeRequest nativo, normalizacao, OrderCheck, retcodes
  PositionManager.mqh    reconciliacao real por simbolo/magic, netting/hedging
  StateMachine.mqh       transicoes explicitas e validadas
  Telemetry.mqh          market_events/decisions/orders/deals/trades/health (CSV)
  Panel.mqh              painel leve, so em OnTimer

Experts/B3_OFI_HFT/B3_OFI_HFT.mq5   EA principal (wiring)
```

`TickDrain.mqh`/`BookSnapshot.mqh` da árvore original da especificação foram consolidados dentro de `MarketData.mqh` (mesma responsabilidade mecânica, um único ponto de captura de book+ticks). `Normalization.mqh` e `PriceResponse.mqh` foram adicionados como utilitários mecânicos adicionais, necessários para as fórmulas de `01_B3_ORDER_FLOW_INTELLIGENCE.md §5.5–5.7` e §7, e não representam decisão de estratégia.

## Instalação

1. Anexar ao gráfico do contrato exato (ex.: `WINZ26`/`WDOZ26` — preencher o nome real do contrato vigente, não há suposição de nome universal).
2. Carregar um preset de `presets/` como ponto de partida (valores de pesquisa, **não comprovados**).
3. Manter `InpAllowLiveTrading=false` até validar em Strategy Tester com dados do `B3_DOM_Recorder` e depois em demo.
4. Para liberar `InpAllowLiveTrading=true`, o EA exige `InpEnableDailyLossGuard=true` e `InpMaxDailyLossPct>0` ou `InpMaxDailyLossMoney>0` — caso contrário recusa a inicialização.

## Modos de capacidade de dados

`FULL` (DOM + agressor explícito) / `DOM_ONLY` (sem agressor confiável) / `TICK_ONLY` (degradado, só com `InpAllowDegradedTickMode=true`) / `INVALID` (bloqueia entradas). O painel e `market_events.csv` sempre mostram o modo vigente.

## Limitações declaradas

- Sem `B3_DOM_Recorder` gravando o período, o Strategy Tester **não** tem histórico de DOM — qualquer backtest de OFI completo sem captura prévia é inconclusivo (ver `docs/HFT_B3_Forex/00_MATRIZ_REQUISITOS.md`).
- Pesos do score e thresholds (`InpWeight*`, `InpLongScoreThreshold`, etc.) são sementes de pesquisa, não parâmetros validados.
- `tick_source=EXPLICIT_FLAG` só existe se o broker realmente preencher a flag; o EA nunca promove inferência (`QUOTE_RULE`) a confiança de agressor explícito.
- Compilação real confirmada (0 erros/0 warnings, MetaEditor da Clear, 2026-11-10). Strategy Tester e forward demo **ainda não foram executados**.

## Pendências explícitas

- Compilar no MetaEditor e revisar warnings.
- Rodar `B3_DOM_Recorder` por um período representativo do WIN e do WDO antes de qualquer afirmação sobre a qualidade real do OFI.
- Walk-forward e stress de custos conforme `06_RESEARCH_BACKTEST_VALIDACAO.md`.
