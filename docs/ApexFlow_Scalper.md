# ApexFlow Scalper v1.05

Fonte: `MQL5/Experts/ApexFlow_Scalper/ApexFlow_Scalper.mq5` (usa `MQL5/Include/LZ/LZPanel.mqh`).
Origem: PDF "ApexFlow Scalper — Especificação Técnica (MQL5)" de 21/10/2026.

## Histórico de versões (cada correção muda a versão)
| Versão | Mudança |
|---|---|
| v1.00 | implementação da especificação (antes rotulada "v0.1.0") |
| v1.01 | circuit breaker não arma mais com "mercado fechado"/"trade desabilitado" (retcodes 10018/10017...): espera 60 s |
| v1.02 | painel e TP em dinheiro passam a usar P/L líquido (lucro + swap + comissão da entrada); bloco "Lucro/Perda do dia" |
| v1.03 | telemetria: evento `DEAL_OUT` com o P/L real de cada fechamento (TP do servidor, EA, manual); retcode 10036 (posição já fechada pelo TP) deixa de ser erro; fechamento não é mais retentado a cada tick (backoff); BLOCK não é regravado quando só o número do motivo muda (antes 157 mil linhas / 20 MB) |
| v1.04 | limite de perda diária conta só o P/L gerado **hoje** (fechado hoje + flutuante de posições abertas hoje); novo teto de perda flutuante **total** (`InpUseOpenLossCap`, US$ 100) cobre posições antigas. Antes, posições presas de dias anteriores mantinham o limite diário estourado e travavam o EA por dias |
| v1.05 | filtro opcional `InpUseCandleFilter` (bloqueia entrada quando a vela M1 atual já esticou contra a direção, > `InpCandleAgainstATR`·ATR). **Desligado por padrão**: em 99.536 sinais reais o filtro não mudou a taxa de adverso fundo (32,5% vs 32,6%) e a esticada forte contra não prevê pior resultado |

A versão aparece no `#property version`, no painel, no log INIT e no CSV. Presets `*_v010_*` valem para v1.00+ (só parâmetros).

## Tese (hipótese, não fato)
Sequência curta de mudanças de bid na mesma direção, com velocidade mínima (pontos/s) dentro de regime
operável (spread, ATR M1, horário), tende a continuar o bastante para cobrir spread + TP pequeno.
**Não validada.** Falsificação: backtest com ticks reais sem expectativa positiva após spread/comissão;
inversão do sinal (placebo) com resultado igual ou melhor; resultado dependente de uma única janela.

## Fluxo por tick (tudo em OnTick)
tick → buffer → registro de posições → **saídas (independem de sinal)** → RiskGuard + regime → sinal → CanOpenNew → ordem a mercado.

## Decisões tomadas nas "Questões em Aberto" (revisar)
| Questão | Decisão | Motivo |
|---|---|---|
| Risco global entre ativos | `InpUseAccountCap=true`, teto 12 posições com o mesmo magic (todos os símbolos) | só funciona se as instâncias usarem o **mesmo magic**; com magics distintos não há limite cruzado |
| Saída por tempo / desvio | **desligadas** por padrão | perfil sem SL e regra "sem fechamento forçado"; aviso no INIT se tudo estiver desligado |
| TP pontos + TP dinheiro | o primeiro que bater fecha | como na spec |
| Magic | 26102101 | não colide com os magics do projeto |
| SL | implementado (grupo 08), **desligado** | regra do operador |
| Notícias | calendário MQL5, **desligado** por padrão | não funciona no tester; falha vira aviso, nunca erro silencioso |
| Conta | exige **hedging** | posições individuais por direção; netting aborta no INIT |

## Interpretações que a spec deixava abertas
- "Ticks consecutivos": mudanças de **bid** na mesma direção; ticks sem mudança de bid não contam nem quebram. Janela máxima `InpSignalMaxWindowMs` (não perseguir sequência antiga).
- `ThresholdVelocidade`: pontos por segundo entre o primeiro e o último tick da sequência.
- Trailing: spec trazia só *start* e *step*; adicionado `InpTrailDistPts` (distância atrás do pico). Trailing é **virtual** (fecha a mercado) — não protege se o terminal cair. Estado persistido em GlobalVariables.
- `InpSendBrokerTP`: TP em pontos também vai na ordem (proteção de corrente se o terminal cair). Fechamento por TP em pontos no EA continua ativo.
- Scaling-in: lucro mínimo da última posição da direção = `2 × spread atual + InpScaleMarginPts`. Posição perdedora nunca libera entrada.
- CRiskGuard bloqueia só novas entradas; nunca fecha posição. Circuit breaker (erros de envio consecutivos) idem; rearma reanexando o EA.
- Bordas de sessão (`InpUseSessionEdge`) usam `SymbolInfoSessionTrade`; sessão de 24 h bloqueia a virada do dia.

## Telemetria
Log com níveis (`InpLogLevel`), parâmetros efetivos no INIT agrupados pelos mesmos menus, CSV de eventos
`MQL5/Files/ApexFlow_Scalper_<símbolo>_<magic>.csv` (schema 1: INIT, BLOCK, ENTRY, EXIT [pedido do EA], DEAL_OUT [P/L real], ORDER_ERROR, ORDER_REJECT, EXIT_ERROR, BREAKER, DEINIT).

## Estado de validação
- v1.05 compilada em IC, FP e Exness: 0 erros, 0 avisos. Não testada em tester/demo.
- **Não** testado no Strategy Tester nem em demo. Defaults de XAUUSD são ponto de partida, não calibração.
- Pendentes da spec: backtest com ticks reais; forward demo cobrindo evento de alto impacto; calibração por ativo (tabela da spec).

## Risco sem SL
Exposição aberta até TP/trailing/manual (tempo/desvio são opt-in). Gap, queda de conexão, margem insuficiente
e evento macro não têm stop. Mitigações ativas: lote fixo conservador, teto por direção e da conta, limite de
perda diária (bloqueia entradas), circuit breaker, TP no servidor.

## Por que nenhum parâmetro conserta a expectativa (estudo 2026-10-27)
`tools/mba/mba_afs_entry_quality.py`, 99.536 sinais A (ticks reais, custo FP 25 pts, latência 100 ms, janela 15 min, TP 45 sem SL): TP antes de adverso de 150 pts em **67,1%**; teórico de passeio aleatório (70 vs 150) = 68,2%. Adverso fundo 32,6%. Nenhuma feature da vela (direção, posição no range, extensão, tendência de 5 barras) separa entrada boa de presa; efeito aparente de "vela esticada contra" mudou de sinal entre metades (IC95 dos dias [-29,5; +56,6]). Expectativa ≈ 0,671·45 − 0,326·150 − custo ≈ −27 pts/trade. O alto acerto é a assinatura de payoff assimétrico (ganho pequeno, perda grande, sem SL), não de edge. Só reduzir custo ou ter um preditor real muda a conta.
