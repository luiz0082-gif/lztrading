# Relatório de release — B3_OFI_HFT, FX_AdaptiveTickMomentum_HFT, B3_DOM_Recorder

**Versão:** 1.00 — primeira entrega completa de código-fonte.
**Hash do código:** não aplicável ainda (commit ainda não criado nesta sessão).

## Status

| Produto | Status |
|---|---|
| `B3_DOM_Recorder` | **NÃO PRONTO** — compilado com 0 erros/0 warnings (MetaEditor da Clear, 2026-11-10); nenhum teste funcional executado |
| `B3_OFI_HFT` | **NÃO PRONTO** — compilado com 0 erros/0 warnings (MetaEditor da Clear, 2026-11-10); nenhum teste funcional/Strategy Tester executado |
| `FX_AdaptiveTickMomentum_HFT` | **NÃO PRONTO** — compilado com 0 erros/0 warnings (MetaEditor da IC Markets, 2026-11-10); nenhum teste funcional/Strategy Tester executado |

Compilação real confirmada via `MetaEditor64.exe /compile` nos dois terminais (logs gerados e lidos, não apenas assumidos). Durante a primeira compilação, dois problemas reais foram corrigidos:
- **B3_OFI_HFT / MarketData.mqh**: uso de variável local declarada como referência (`const SB3BookSnapshot &cur = ...`), que o MQL5 não permite (referências só são válidas em parâmetros de função, não em variáveis locais) — corrigido para cópia por valor.
- **B3_DOM_Recorder**: dois warnings de conversão `long`→`double` ao copiar `volume` do book para arrays `double` — corrigidos com cast explícito `(double)`.

Nenhum dos três recebe rótulo "lucrativo", "validado" ou "HFT profissional": não há evidência de desempenho, apenas código compilado. `AllowLiveTrading=false` em todos.

## O que foi entregue

- Matriz de requisitos e árvore de arquivos (`00_MATRIZ_REQUISITOS.md`).
- `B3_DOM_Recorder.mq5`: captura online de DOM + ticks, schema versionado, relatório de qualidade por sessão (A/B/C/INVALID).
- `B3_OFI_HFT`: 18 módulos `.mqh` + EA principal. OFI canônico com os 6 ramos, book imbalance L1/L3/L5, microprice, fluxo agressor explícito/inferido, absorção, liquidity vacuum, regimes, score Long/Short, Fibonacci auxiliar, 3 estratégias de entrada + reentrada, 4 modos de saída, guarda de perda diária, kill switches, máquina de estados, execução com `MqlTradeRequest` nativo, reconciliação por `OnTradeTransaction`, CSVs completos (`market_events/decisions/orders/deals/trades/health`), painel leve. Presets de pesquisa para WIN e WDO.
- `FX_AdaptiveTickMomentum_HFT`: 19 módulos `.mqh` + EA principal. Momentum/velocidade/aceleração/eficiência/persistência, volatilidade realizada com detecção de salto, spread/custo, regimes, score Long/Short, Fibonacci auxiliar, breakout/pullback/reversão + reentrada, 6 modos de saída (incl. híbrido), guarda de perda diária, kill switches, fechamento pré-fim de semana, filtro manual de notícias via CSV validado, execução Bid/Ask real, reconciliação, CSVs completos, painel leve. Presets de pesquisa para XAUUSD, EURUSD, GBPUSD e USDJPY.

## O que NÃO foi feito (pendências explícitas do usuário)

1. ~~**Compilação real no MetaEditor**~~ — feita em 2026-11-10 via linha de comando (`MetaEditor64.exe /compile`) nos terminais da Clear e da IC Markets. 0 erros/0 warnings nos três programas.
2. **Captura real de DOM/ticks** — o `B3_DOM_Recorder` precisa rodar em conta demo/real no servidor pretendido antes de qualquer afirmação sobre `B3_DATA_FULL` vs `DOM_ONLY` vs `TICK_ONLY` ser alcançável na prática.
3. **Testes unitários do OFI** (seis ramos, casos sintéticos) — especificados em `01 §5.2` e `07 §6`, ainda não implementados como scripts de teste separados.
4. **Strategy Tester** — nenhum backtest foi executado. Para o B3, só é válido com dados gravados pelo recorder (replay). Para o Forex, com "Every tick based on real ticks" e verificação de que os dados realmente são ticks reais.
5. **Walk-forward, OOS, stress de custos, ablação Fibonacci** — protocolo descrito em `06_RESEARCH_BACKTEST_VALIDACAO.md`, não executado.
6. **Forward demo** (mínimo 20 sessões por ativo) — não iniciado.
7. **Auditoria cruzada formal** (Prompt 4 da especificação) — uma revisão de código foi feita durante a implementação (nomes de struct, assinaturas, riscos de `ZeroMemory` em structs com `string`, normalização de preço/volume, warnings previsíveis), mas não substitui compilar de fato e rodar os testes no MetaEditor.

## Decisões de engenharia registradas

- `TickDrain.mqh`/`BookSnapshot.mqh` do B3 foram consolidados em `MarketData.mqh`; `Normalization.mqh` e `PriceResponse.mqh` foram adicionados como utilitários mecânicos (ver READMEs de cada produto).
- Guarda de perda diária usa `ACCOUNT_EQUITY`; em conta compartilhada com outras posições/EAs, o número pode não isolar perfeitamente o resultado deste EA — documentado nos comentários de `RiskManager.mqh` de ambos os produtos.
- Nos dois produtos, `AllowLiveTrading=true` é recusado no `OnInit` se `EnableDailyLossGuard=false` ou se `MaxDailyLossPct<=0` e `MaxDailyLossMoney<=0`.

## Diagnóstico pós-backtest (2026-11-10) — achados reais e correções

O usuário rodou os dois no Strategy Tester com `AllowLiveTrading=true` e nenhum operou. Em vez de supor, abri os CSVs de telemetria que os próprios EAs gravaram (`Common\Files\...`) e identifiquei duas causas reais, distintas uma da outra:

1. **B3_OFI_HFT ficou 100% do tempo em `WARMUP`.** O Strategy Tester padrão do MT5 não gera `OnBookEvent` em backtest comum (limite documentado desde o início, `03_B3_DOM_CAPTURE_REPLAY.md`), então `SnapshotsSeen()` nunca passava de 1 e o gate de warmup (que exigia 50 snapshots de book) nunca liberava. Corrigido: `ComputeCapability()` agora detecta quando o book não está realmente atualizando (`SnapshotsSeen()<=1`) e cai para `TICK_ONLY` (modo degradado) em vez de fingir `DOM_ONLY`; o gate de warmup passou a exigir só ticks nesse modo. Presets WIN/WDO atualizados com `InpRequireDOM=false` + `InpAllowDegradedTickMode=true` (documentado no próprio `.set` que isso é só para teste sem replay de DOM real).
2. **FX_AdaptiveTickMomentum_HFT fez uma operação e nunca mais operou.** O `decisions.csv`/`orders.csv` mostraram que a entrada e a saída foram enviadas e confirmadas (`retcode=10009`/DONE), mas o EA ficou travado em `POSITION_OPEN` por mais de 536 mil logs seguidos. Causa: `CloseByVolume` mandava só "o lado oposto" sem informar qual posição fechar — em conta **hedging**, isso abre uma posição nova em vez de fechar a existente. Corrigido nos dois produtos: `ExecutionEngine` agora fecha por `position` (ticket), que funciona em netting e hedging. Também adicionei uma rede de segurança nos dois EAs: se `OnTradeTransaction` não processar o fechamento por qualquer motivo, a reconciliação de posição em `OnTick` agora detecta e recupera o estado sozinha (gravando o trade a partir do histórico de deals), em vez de ficar presa.

Os três programas foram recompilados depois dessas correções: **0 erros, 0 warnings** nos dois terminais. O usuário rodou de novo e trouxe prints: o FX ainda travou em `POSITION_OPEN` após 1 trade, e o B3 saiu do `WARMUP` mas ficou sempre bloqueado por spread "infinito". Dois novos achados, lendo os CSVs de novo:

3. **`OnTradeTransaction` nunca processa o deal** (confirmado: `deals.csv` sempre vazio nos dois produtos, em duas rodadas). Causa provável: `HistoryDealGetInteger` lido antes do cache de histórico sincronizar para aquele deal especifico, fazendo o filtro de magic falhar sempre. Corrigido com `HistorySelect(0, TimeCurrent())` logo no início do handler, nos dois EAs.
4. **A rede de segurança de reconciliação funcionava, mas a máquina de estados não permitia `POSITION_OPEN → COOLDOWN` diretamente** (só via `EXIT_REQUESTED/EXIT_PENDING`), então o fechamento era detectado e o trade gravado (`EXECUTED_RECONCILED` no `trades.csv`), mas o estado ficava preso mostrando `POSITION_OPEN` mesmo com a posição já fechada. Corrigido: essa transição direta agora é permitida (ela representa exatamente o caso de a reconciliação detectar um fechamento real antes da transação ser processada).
5. **B3 em modo degradado (`TICK_ONLY`) tratava spread e preço-médio como indisponíveis sempre**, porque vinham só do book. Como o book nunca atualiza no Strategy Tester padrão, isso bloqueava por spread "infinito" para sempre. Corrigido: spread e resposta de preço agora usam o Bid/Ask do tick como alternativa quando não há book — isso não depende de DOM. OFI, Depth Imbalance e Microprice continuam corretamente indisponíveis nesse modo (eles exigem book de verdade).

Recompilado de novo: 0 erros/0 warnings nos dois terminais.

## Validação real via Strategy Tester headless (2026-11-10)

Em vez de pedir para o usuário rodar de novo manualmente, os backtests foram executados diretamente por linha de comando (`terminal64.exe /config:...`, ticks reais, "every tick based on real ticks") e os relatórios/CSVs foram lidos e conferidos:

- **B3_OFI_HFT** (WINZ26, M1, 2026.10.04–2026.11.05, modo degradado `TICK_ONLY`): mais dois bugs reais achados e corrigidos lendo a telemetria —
  1. `RegimeClassifier` forçava `STALE_OR_GAP` sempre que o book não era válido, mesmo em modo degradado onde isso é esperado. Corrigido (parâmetro `require_book`).
  2. `AggressorFlow`/classificação por regra de cotação dependia do snapshot de book para achar o preço médio de referência, quando o próprio tick já traz Bid/Ask. Corrigido em `MarketData.mqh`.
  - Mesmo corrigido, a cobertura máxima de score alcançável sem DOM real é **0,30** (só Aggressor Delta + Tick Momentum; OFI/Depth/Microprice somam 0,70 de peso e exigem book real) — nunca passa do limiar padrão de 0,60. O usuário optou por baixar `InpMinFeatureCoverage` para 0,25 nos presets WIN/WDO, documentado no próprio `.set` como modo "momentum + fluxo agressor por tick", explicitamente **não** é mais OFI completo.
  - Com isso: **2 operações completas executadas de verdade** no backtest (compra→venda e compra→venda, saídas por `FIXED_NET_TARGET` e `MOMENTUM_FADE`), `deals.csv` com registro real, saldo da corretora batendo com a telemetria. Resultado líquido −R$3,00 (amostra irrelevante, só confirma a execução).
- **FX_AdaptiveTickMomentum_HFT** (XAUUSD, M1, 2026.10.01–2026.10.31): após as mesmas correções de `OnTradeTransaction`/máquina de estados, **2 operações completas** (compra e venda, direções diferentes — confirma que o EA reabre normalmente após fechar), `deals.csv` populado, saídas por `MOMENTUM_LOSS` e `ACCEL_REVERSAL`. Resultado líquido −US$0,25 (mesma ressalva de amostra).

## Bug crítico de reentrada e resultado estatístico real (2026-11-10/11)

Rodando os dois EAs em período mais longo (B3: 3 meses WINZ26; FX: 7 meses XAUUSD), ambos pararam de operar depois de exatamente 2 trades, não importa quanto o teste durasse. Causa real: `g_reentries_done` era incrementado a cada fechamento de posição e **nunca resetado**, então com `InpMaxReentries=2` o EA ficava bloqueado por `COOLDOWN` para sempre após o segundo trade da vida inteira (confirmado lendo `decisions.csv`: 3,76 milhões de momentos com score acima do limiar e cobertura válida, todos bloqueados por esse motivo). Corrigido: o contador zera a cada encerramento confirmado, em vez de só incrementar. Isso não tinha relação com o problema de DOM/OFI.

Depois da correção, recompilado e rodado de novo, com resultado estatisticamente relevante pela primeira vez:

| | B3_OFI_HFT (modo degradado, 3 meses WINZ26) | FX_AdaptiveTickMomentum_HFT (7 meses XAUUSD) |
|---|---|---|
| Operações | 32.605 | 63.834 |
| Lucro líquido | −R$19.050,00 | −US$6.669,04 |
| Fator de Lucro | 0,62 | 0,34 |
| Taxa de acerto | 33,1% | ~28% |
| Rebaixamento máximo | 64,7% do capital líquido | 66,7% do capital |

**Veredito honesto**: com os parâmetros atuais (sementes de pesquisa nunca calibradas), os dois produtos **perdem dinheiro** de forma estatisticamente clara. Isso não é falha de engenharia — é a resposta real à pergunta "esses parâmetros têm vantagem?". Confirma que calibração/otimização de verdade (fora da amostra, com custos reais) é pré-requisito antes de qualquer consideração de demo ou conta real.

Também foi testado (e confirmado, não é mais suposição) que `B3_OFI_HFT` com `InpRequireDOM=true` e sem modo degradado produz **0 operações** no Strategy Tester, mesmo após a correção do reentries — confirmando que a falta de DOM histórico é um limite estrutural do ambiente de teste, não um bug de código.

**Pendência explícita que segue em aberto**: testar o OFI completo do B3 exige DOM real, que só existe em conexão ao vivo/demo (o Strategy Tester nunca fornece book histórico). Isso será feito quando a conta demo da Clear estiver disponível — rodar o EA direto no gráfico, não no tester, ou gravar DOM real com o `B3_DOM_Recorder` para construir depois uma ponte de replay (ainda não implementada). Calibração/otimização de parâmetros para os dois produtos também fica pendente.

## Próximos passos recomendados (ordem)

1. Compilar os três no MetaEditor do usuário e corrigir qualquer erro/warning real do compilador (pode haver detalhes de API que só aparecem na compilação real).
2. Rodar `B3_DOM_Recorder` no servidor/contrato pretendido e gerar o primeiro relatório de qualidade de captura real.
3. Escrever e rodar os testes unitários do OFI com casos sintéticos.
4. Rodar Strategy Tester (B3 via replay; Forex via ticks reais) em modo somente análise (`AllowLiveTrading=false`) e revisar os CSVs gerados.
5. Só então considerar demo, e demo antes de qualquer conta real.
