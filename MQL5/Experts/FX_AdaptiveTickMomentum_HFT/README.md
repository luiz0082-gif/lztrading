# FX_AdaptiveTickMomentum_HFT

Motor de momentum adaptativo por ticks Bid/Ask para XAUUSD/EURUSD/GBPUSD/USDJPY: velocidade, aceleração, eficiência direcional, persistência, volatilidade realizada e spread/custo. Fibonacci é auxiliar e desligado por padrão. **Independente do produto B3** — nenhuma classe é compartilhada.

## Arquitetura

```
Include/FXAdaptiveTickMomentum/
  Config.mqh            enums, SFXParams, SFXFeatureSet
  TickDrain.mqh          CopyTicks incremental + ring buffer de ticks
  QuoteFeatures.mqh      pip size, CFXMidRing (historico de mid/bid/ask)
  MomentumEngine.mqh     retorno/velocidade/aceleracao/eficiencia/persistencia
  VolatilityEngine.mqh   desvio padrao winsorizado + classificacao + salto
  SpreadEngine.mqh       percentil movel de spread, razao spread/volatilidade, custo
  RegimeClassifier.mqh   classificacao continua de regime
  FibonacciContext.mqh   swing congelado + niveis (auxiliar, opcional)
  SignalEngine.mqh       LongScore/ShortScore, cobertura minima, histerese/cooldown
  EntryEngine.mqh        breakout / pullback / reversao curta + filtros obrigatorios
  ExitEngine.mqh         FIXED / ADAPTIVE_VOL / MOMENTUM_LOSS / ACCEL_REVERSAL / TIME_STOP / HYBRID
  RiskManager.mqh        guarda de perda diaria, kill switches
  SessionManager.mqh     sessao real do simbolo, fim de semana, troca de simbolo
  ManualNewsFilter.mqh   bloqueio manual via CSV (sem API de noticias online)
  ExecutionEngine.mqh    compra no Ask, vende no Bid, sempre; MqlTradeRequest nativo
  PositionManager.mqh    reconciliacao real por simbolo/magic
  StateMachine.mqh       transicoes explicitas e validadas
  Telemetry.mqh          market_events/decisions/orders/deals/trades/health (CSV)
  Panel.mqh              painel leve, so em OnTimer

Experts/FX_AdaptiveTickMomentum_HFT/FX_AdaptiveTickMomentum_HFT.mq5   EA principal (wiring)
```

## Instalação

1. Anexar ao gráfico do símbolo exato (com o sufixo real do seu broker, ex.: `XAUUSD`, `EURUSD.`, etc. — não há suposição de sufixo universal).
2. Carregar um preset de `presets/` como ponto de partida (valores de pesquisa, **não comprovados**).
3. Se quiser usar o filtro manual de notícias, criar o CSV em `MQL5/Files/FX_AdaptiveTickMomentum_HFT/manual_news.csv` com colunas `start_time,end_time,reason,symbols,timezone_server` (horário do servidor) e habilitar `InpEnableManualNewsFilter=true`. Um CSV malformado com o filtro habilitado **bloqueia a inicialização** — não falha silenciosamente.
4. Manter `InpAllowLiveTrading=false` até validar em Strategy Tester (ticks reais) e depois em demo.
5. Para liberar `InpAllowLiveTrading=true`, o EA exige `InpEnableDailyLossGuard=true` e `InpMaxDailyLossPct>0` ou `InpMaxDailyLossMoney>0`.

## Limitações declaradas

- Spot Forex é OTC/fragmentado: o feed é o da corretora, não um livro global. O motor não usa, e não finge usar, DOM consolidado.
- `tick_volume` nunca é tratado como volume negociado global.
- Janelas de momentum (`InpMomentumWindowShortMs`/`...MediumMs`) podem ser inválidas automaticamente se a frequência real do feed for baixa — isso aparece em `feature_coverage` nos CSVs.
- Pesos do score e thresholds são sementes de pesquisa, não parâmetros validados.
- Compilação real confirmada (0 erros/0 warnings, MetaEditor da IC Markets, 2026-11-10). Strategy Tester e forward demo **ainda não foram executados**.

## Pendências explícitas

- Compilar no MetaEditor e revisar warnings.
- Validar frequência real de ticks do broker/servidor pretendido antes de confiar nas janelas curtas.
- Walk-forward e stress de custos conforme `06_RESEARCH_BACKTEST_VALIDACAO.md`.
