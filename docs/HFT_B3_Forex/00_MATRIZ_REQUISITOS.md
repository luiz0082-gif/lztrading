# Matriz de requisitos — HFT B3 (Order Flow Intelligence) e HFT Forex (Adaptive Tick Momentum)

Leitura completa dos 11 arquivos da especificação concluída (pasta `HFT_Fibonacci_Multimercado_Especificacoes`). Este documento é o Prompt 0 da própria especificação (`08_PROMPTS_PARA_CLAUDE.md`): matriz de requisitos, conflitos/limitações, separação do que é implementável em MQL5 puro vs. o que depende de captura/validação empírica no broker real, árvore final de arquivos e sequência de construção. **Nenhum código é escrito nesta etapa.**

## 1. Escopo e isolamento dos dois produtos

| Produto | Arquivo-fonte | Mercado | Núcleo |
|---|---|---|---|
| `B3_OFI_HFT` | 01, 02, 03 | WIN / WDO (B3, um símbolo por instância) | OFI canônico (Cont-Kukanov-Stoikov), book imbalance, microprice, fluxo agressor, resposta de preço |
| `FX_AdaptiveTickMomentum_HFT` | 04, 05 | XAUUSD / EURUSD / GBPUSD / USDJPY (um símbolo por instância) | Velocidade/aceleração de ticks Bid-Ask, eficiência direcional, volatilidade, regime |

Sem compartilhamento de motor de sinal, risco ou execução entre os dois. Utilitários genéricos (CSV writer, normalização de preço/volume, telemetria base) podem ir em `MQL5/Include/LZHFTCommon/` **somente** se forem estritamente mecânicos (sem decisão de estratégia), conforme `docs/ARQUITETURA.md` (Core vs específico). Nenhum dos dois reaproveita EAs já existentes no repositório (EA_HFT, B3Agendado, etc.) — são produtos novos e independentes.

## 2. Requisitos por produto, citando arquivo/seção de origem

### B3_OFI_HFT

| Requisito | Fonte | Implementável só em MQL5? | Observação |
|---|---|---|---|
| Gate de capacidade do símbolo (FULL/DOM_ONLY/TICK_ONLY/INVALID) | 01 §2 | Sim | `MarketBookAdd`/`MarketBookGet`/flags de tick — resultado real depende do feed do broker, não é garantido a priori |
| Drenagem de ticks via `CopyTicks` com cursor, sem assumir 1 tick = 1 `OnTick` | 01 §3, 10 nota 1-2 | Sim | Comportamento de coalescência de `NewTick` é documentado pela própria MQL5 |
| Book imbalance L1/L3/L5, OFI canônico (6 ramos), microprice, aggressor flow, absorção, liquidity vacuum | 01 §5 | Sim (cálculo) | Qualidade depende de o broker expor DOM e `TICK_FLAG_BUY/SELL` reais — **precisa validação empírica por servidor** |
| Regimes, scores Long/Short, Fibonacci auxiliar opcional | 01 §6-10 | Sim | Pesos/thresholds são sementes de pesquisa, não parâmetros comprovados |
| Saídas (FIXED_NET_TARGET/ORDER_FLOW_REVERSAL/MOMENTUM_FADE/HYBRID) | 01 §11 | Sim | Alvo em ticks/dinheiro via `SYMBOL_TRADE_TICK_SIZE`/`TICK_VALUE` |
| Máquina de estados, execução assíncrona + reconciliação por `OnTradeTransaction` | 02 §3-5 | Sim | Netting vs hedging deve ser detectado em runtime, não hardcoded |
| Guarda de perda diária, kill switches, `MaxDailyLossPct` obrigatório > 0 para real | 02 §6, 07 §4, 09 | Sim | Alinhado ao perfil do operador do projeto (SL de preço off por padrão, guardas monetárias obrigatórias) — `CLAUDE.md` já exige isso |
| `B3_DOM_Recorder` + replay determinístico para Strategy Tester | 03 | Sim (coleta/replay) | **Limite incontornável**: Strategy Tester não tem histórico retrospectivo de DOM; qualquer "backtest de OFI" sem captura prévia gravada é inconclusivo — isso vai para o relatório final, não pode ser escondido |
| Testes unitários do OFI (6 ramos) | 01 §5.2, 07 §6 | Sim | Casos sintéticos, sem depender do broker |

### FX_AdaptiveTickMomentum_HFT

| Requisito | Fonte | Implementável só em MQL5? | Observação |
|---|---|---|---|
| Drenagem de ticks, Bid/Ask real (nunca Mid como preço executável) | 04 §3-4 | Sim | — |
| Mid return multi-horizonte, velocidade, aceleração, eficiência direcional, persistência, volatilidade robusta, spread/custo, choque | 04 §5 | Sim | Janelas sugeridas (100ms–10s) precisam ser validadas contra a frequência real do feed de cada broker/símbolo — pode invalidar janelas curtas automaticamente |
| Regimes, score direcional, Fibonacci auxiliar opcional | 04 §6-9 | Sim | Mesma ressalva de pesos/thresholds como sementes |
| Breakout / pullback / reversão curta como módulos separados | 04 §8 | Sim | — |
| Execução Bid/Ask real, netting/hedging, reconciliação | 05 §2-5 | Sim | — |
| Guarda diária, `ForceCloseBeforeWeekend`, sessão por símbolo | 05 §6-9 | Sim | Horário sempre do servidor, nunca fuso fixo |
| Filtro manual de notícias via CSV (opcional, offline) | 04 §11, 05 §7 | Sim | Não há dependência de API de notícias online — correto, compatível com "sem API externa obrigatória" |

### Comuns aos dois (07, 09, `CLAUDE.md`)

- `AllowLiveTrading=false` por padrão; menus de input numerados (docs/INPUTS.md); Stop Loss com grupo próprio, implementado e desativado por padrão; Profit/Alvo nunca no mesmo grupo de Risco; guarda de perda diária obrigatória e com limite > 0 para liberar conta real; sem martingale/grid/piramidagem; uma posição por símbolo/magic; telemetria completa (CSV `market_events/decisions/orders/deals/trades/health`); compilação real reportada, nunca declarada sem evidência.

## 3. Conflitos e limitações identificados (não resolvidos por código)

1. **DOM histórico no Strategy Tester** (03 §1, §6): não existe nativamente. Sem `B3_DOM_Recorder` rodando em conta real/demo por um período, o motor B3 completo não pode ser validado por backtest — só o `B3_OFI_HFT` em modo tick-only degradado seria testável no tester, e isso deve aparecer rotulado como degradado, nunca como OFI completo.
2. **Agressor explícito depende do broker** (01 §4.2, 10 ref. 13): `TICK_FLAG_BUY/SELL` só é confiável se o servidor realmente preencher a flag. Isso só se descobre em runtime/validação empírica — o EA deve se adaptar (`EXPLICIT_FLAG` vs `QUOTE_RULE`/`TICK_RULE` inferido), não pode ser decidido agora.
3. **Forex não tem DOM global** (04 §1, 10 ref. 15): qualquer DOM oferecido pela corretora é proprietário e parcial; o motor Forex não deve (e não vai) depender de profundidade de livro como sinal primário.
4. **Faixas de frequência (00 §2) são apenas intervalos exploratórios**, não metas. Nenhum filtro será calibrado para "bater" essas faixas.
5. **Pesos/thresholds dos scores (01 §7, 04 §7) são sementes de pesquisa**: serão expostos como inputs, documentados como não comprovados, nunca apresentados como parâmetro validado.
6. **Compilação real**: este ambiente não tem MetaEditor/terminal MT5 anexado. Todo código será entregue completo e compilável "de olho", mas a compilação real, os testes no Strategy Tester e o forward demo precisam ser executados pelo usuário no terminal MT5 dele — isso será declarado explicitamente em cada entrega, nunca afirmado como já feito.
7. **Perfil de risco do projeto (`CLAUDE.md`) já é mais estrito que o mínimo da especificação**: SL sempre implementado e sempre off por padrão (compatível), guarda diária obrigatória (compatível) — nenhum ajuste necessário, os dois documentos convergem.

## 4. Árvore final de arquivos

```
MQL5/
├── Include/
│   └── B3OFIHFT/
│       ├── Config.mqh
│       ├── TickDrain.mqh
│       ├── BookSnapshot.mqh
│       ├── BookFeatures.mqh
│       ├── OFICalculator.mqh
│       ├── AggressorFlow.mqh
│       ├── PriceResponse.mqh
│       ├── RegimeClassifier.mqh
│       ├── SignalEngine.mqh
│       ├── FibonacciContext.mqh
│       ├── EntryEngine.mqh
│       ├── ExitEngine.mqh
│       ├── ExecutionEngine.mqh
│       ├── PositionManager.mqh
│       ├── RiskManager.mqh
│       ├── SessionManager.mqh
│       ├── Telemetry.mqh
│       ├── StateMachine.mqh
│       └── Panel.mqh
│   └── FXAdaptiveTickMomentum/
│       ├── Config.mqh
│       ├── TickDrain.mqh
│       ├── QuoteFeatures.mqh
│       ├── MomentumEngine.mqh
│       ├── VolatilityEngine.mqh
│       ├── SpreadEngine.mqh
│       ├── RegimeClassifier.mqh
│       ├── SignalEngine.mqh
│       ├── FibonacciContext.mqh
│       ├── EntryEngine.mqh
│       ├── ExitEngine.mqh
│       ├── ExecutionEngine.mqh
│       ├── PositionManager.mqh
│       ├── RiskManager.mqh
│       ├── SessionManager.mqh
│       ├── ManualNewsFilter.mqh
│       ├── Telemetry.mqh
│       ├── StateMachine.mqh
│       └── Panel.mqh
├── Experts/
│   ├── B3_OFI_HFT/
│   │   ├── B3_OFI_HFT.mq5
│   │   ├── README.md
│   │   └── presets/ (WIN.set, WDO.set)
│   ├── B3_DOM_Recorder/
│   │   ├── B3_DOM_Recorder.mq5
│   │   └── README.md
│   └── FX_AdaptiveTickMomentum_HFT/
│       ├── FX_AdaptiveTickMomentum_HFT.mq5
│       ├── README.md
│       └── presets/ (XAUUSD.set, EURUSD.set, GBPUSD.set, USDJPY.set)
└── Scripts/
    └── B3_DOM_Replay/ (leitor/replay para Strategy Tester — ligado ao B3_OFI_HFT via Include/B3OFIHFT/BookSnapshot.mqh)

docs/HFT_B3_Forex/
├── 00_MATRIZ_REQUISITOS.md   (este arquivo)
├── B3_MANUAL.md
├── FOREX_MANUAL.md
└── RELATORIO_RELEASE.md      (gerado ao final, por produto)
```

CSVs seguem exatamente o schema de `09_CONFIGURACAO_TELEMETRIA_E_ACEITE.md §4` (`market_events.csv`, `decisions.csv`, `orders.csv`, `deals.csv`, `trades.csv`, `health.csv`), gravados em `Files/B3_OFI_HFT/` e `Files/FX_AdaptiveTickMomentum_HFT/`.

## 5. Sequência obrigatória de construção (00 §6 + 08)

1. **Este documento** (Prompt 0 — concluído).
2. `B3_DOM_Recorder` + leitor de replay (Prompt 1) — pré-requisito para validar OFI completo.
3. `B3_OFI_HFT` em modo somente análise, depois execução demo (Prompt 2).
4. `FX_AdaptiveTickMomentum_HFT` em modo somente análise, depois execução demo (Prompt 3).
5. Auditoria cruzada dos dois + recorder/replay (Prompt 4).
6. Relatório de release por produto, com status NÃO PRONTO/PESQUISA/DEMO/CANDIDATO A REAL — nunca "lucrativo" ou "HFT profissional" sem evidência (Prompt 5).

Cada etapa é um commit próprio. Nenhuma etapa declara compilação, teste ou resultado que não foi de fato executado neste ambiente — o que não puder ser executado aqui (compilação no MetaEditor, Strategy Tester, forward demo) será listado como pendência explícita do usuário no terminal MT5 dele.

## 6. Decisão

Como os dois produtos foram solicitados juntos, mas a especificação exige não misturar a construção, a ordem acima será seguida literalmente: recorder B3 → B3_OFI_HFT → FX_AdaptiveTickMomentum_HFT. Cada entrega é extensa (vários `.mqh` por produto); serão feitas em commits incrementais sucessivos nesta mesma sessão, não em um único arquivo monolítico.
