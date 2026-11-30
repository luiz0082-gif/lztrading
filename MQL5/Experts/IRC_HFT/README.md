# IRC HFT — Impulse Reversal & Continuation (WIN / WDO) — v1.00

Scalper de microestrutura baseado em ticks, implementado conforme a `ESPECIFICACAO_IRC_HFT_WIN_WDO_v1.0` (14/11/2026).

São dois executáveis independentes, `IRC_HFT_WIN` e `IRC_HFT_WDO`. Eles usam o mesmo núcleo de módulos, mas cada um tem perfil, magic e CSV próprios. Ao serem compilados, cada um embute o seu perfil por meio das macros `IRC_D_*`.

**A estratégia NÃO está comprovada.** Os resultados abaixo vêm de poucos dias de teste e não autorizam conta real.

## Pernas

1. **Fade.**
   - Detecta um impulso anormal na janela curta.
   - Espera a pausa: nenhum extremo novo durante pelo menos `PauseMinMs`.
   - Exige retração mínima e pressão contrária (proporção, quantidade de eventos e velocidade).
   - Entra a mercado contra o impulso.
2. **Continuation.**
   - Enquanto o Fade está aberto, o EA já lê a estrutura da correção.
   - Depois do fechamento **confirmado** do Fade com lucro (bruto e líquido estimado), procura a retomada do impulso original.
   - A retomada exige três coisas: o fundo (ou topo) confirmado, a referência congelada após um micro-recuo, e o rompimento dessa referência com velocidade e pressão.
   - O EA não persegue o preço: se ele romper e se afastar sem confirmar, a referência é refeita.
3. **Limite por episódio:** no máximo 1 Fade e 1 Continuation.

## Saída (sem TP fixo)

O lucro é marcado pelo preço executável: compra pelo Bid, venda pelo Ask.

O rastreamento arma quando o MFE atinge `TrailActivationTicks`. A partir daí há três gatilhos, cada um com seu próprio input liga/desliga:

| Gatilho | Quando fecha |
|---|---|
| `MFE_GIVEBACK` | O preço devolve `GivebackTicks` do MFE e isso se repete por `GivebackConfirmTicks` atualizações (histerese). |
| `PROFIT_STALL` | Não há MFE novo por `ProfitStallMs` e o lucro está acima do mínimo. |
| `COUNTER_PRESSURE` | Há pressão contrária forte na janela e a posição ainda está positiva. |

Outros motivos de saída registrados:
- `OPTIONAL_STOP_LOSS`: SL da corretora, só se ligado.
- `DAILY_LOSS_LIMIT`: limite diário.
- `EOD_CLOSE`: fechamento das 17:30.
- `EXTERNAL_CLOSE`: posição fechada fora do EA.

**Com a posição negativa, nada fecha por lógica de lucro.** O SL vem desligado e não existe limite de perda escondido.

## Regras do projeto aplicadas além da especificação

Estas duas regras vêm do projeto e estão documentadas aqui porque a especificação não as tinha:

- **Fechamento do dia às 17:30** (`LZB3Eod.mqh`). Novas entradas param 5 minutos antes.
- **Limite de perda diária (menu 10).** Vem ligado, em R$300, contando o realizado mais o aberto. Ao ser atingido, bloqueia entradas e fecha a posição; pode ser desligado.

Uma terceira mudança é minha, não do projeto nem da especificação:

- **Teto de notícia `InpMaxImpulseTicks`.** WIN 80 ticks (400 pontos); WDO 30 ticks. Um impulso maior que isso não recebe Fade.

## Arquivos

| Arquivo | Função |
|---|---|
| `Experts/IRC_HFT/IRC_HFT_WIN.mq5`, `IRC_HFT_WDO.mq5` | Perfis (macros) e eventos do MT5 |
| `Include/IRC_HFT/IRC_Types.mqh` | Enums, structs, estado global, `IRC_NowMsc` |
| `IRC_Config.mqh` | Inputs em 13 menus numerados |
| `IRC_SymbolProfile.mqh` | Metadados do símbolo, tick size/valor, validação do contrato, normalização |
| `IRC_Telemetry.mqh` | CSVs de eventos, operações e feed |
| `IRC_TickFeed.mqh` | Série de sinal LAST/MID, validação do feed, qualidade, livro opcional, log bruto |
| `IRC_TickCursor.mqh` | `CopyTicks` com cursor (ms + contagem no mesmo ms), backlog, auditoria diária |
| `IRC_MarketMetrics.mqh` | Deslocamento, caminho, eficiência, velocidade, pressão, baseline por mediana |
| `IRC_ImpulseDetector.mqh` | Critérios do impulso |
| `IRC_ExhaustionDetector.mqh` | Pausa, retração e pressão contrária |
| `IRC_ContinuationDetector.mqh` | Micro-pivôs causais da retomada |
| `IRC_ProfitManager.mqh` | MFE/MAE, três gatilhos de saída, custos estimados |
| `IRC_PositionReconciler.mqh` | Posição própria x terceiros, execuções da posição |
| `IRC_ExecutionManager.mqh` | Portão de entrada, envio assíncrono, fechamento com reenvio, SL opcional, limite diário |
| `IRC_Persistence.mqh` | Global Variables (conta+servidor+símbolo+magic), arquivo de estado, trava de instância |
| `IRC_StateMachine.mqh` | 17 estados, transições, reconciliação, recuperação |
| `IRC_Panel.mqh` | Painel informativo (`Comment`) |
| `IRC_Main.mqh` | Init, tick, timer, transações, livro |
| `LZ/LZB3Eod.mqh` | Já existente: fechamento das 17:30 |

Ferramentas:
- `tools/irc/compile_irc.ps1`: copia os fontes para o terminal Clear e compila os dois EAs.
- `tools/irc/irc_run.py`: testes nos harnesses ocultos; saída em `tools/irc/out/<tag>/`.

## Instalação

1. Copie `MQL5/Include/IRC_HFT/*.mqh`, `MQL5/Include/LZ/LZB3Eod.mqh` e `MQL5/Experts/IRC_HFT/*.mq5` para a pasta de dados do terminal.
2. Compile os dois EAs, ou rode `tools/irc/compile_irc.ps1`.
3. Anexe cada EA a um gráfico próprio: WIN em um, WDO em outro. Use magic diferentes se rodar mais de uma instância.
4. Por padrão, `InpEnableTrading=false`: o EA só detecta e registra (Fase 1). Para operar no tester ou em demo, use os presets `presets/IRC_<ATIVO>_fase2_fade.set` ou `..._fase4_fade_continuation.set`.
5. Em conta real, as entradas ficam bloqueadas até `InpAllowLiveAccount=true`.

## Estados

`BOOT → WARMUP → IDLE → IMPULSE_TRACKING → EXHAUSTION_WAIT → FADE_ENTRY_PENDING → FADE_MANAGEMENT → FADE_EXIT_PENDING → CONTINUATION_SCAN → CONTINUATION_ENTRY_PENDING → CONTINUATION_MANAGEMENT → CONTINUATION_EXIT_PENDING → COOLDOWN → IDLE`

Estados de exceção: `FEED_RECOVERY` (backlog), `RECOVERY_REQUIRED` (posição própria sem contexto), `OWNERSHIP_CONFLICT` (posição ou ordem de terceiros, ou instância duplicada) e `DISABLED` (símbolo ou contrato inválido).

Nenhum estado de exceção fecha uma posição aberta: eles só bloqueiam novas entradas.

## Netting / Exchange x Hedging

A posição própria é identificada por símbolo + magic, e a posição em gestão pelo ticket.

- **Netting/Exchange:** existe uma posição por símbolo, então o EA exige exclusividade. Uma posição de outro magic gera `OWNERSHIP_CONFLICT`. Se o volume crescer sem ordem do EA, é registrado `VOLUME_GREW_EXTERNALLY`.
- **Hedging:** se houver mais de uma posição com o mesmo magic, o EA registra conflito.

O fechamento usa `PositionClose(ticket)`. Um reenvio só acontece por recusa do servidor ou por timeout, e nunca com uma ordem própria em voo.

## CSV (`MQL5/Files/IRC_HFT/<ATIVO>/`)

- `IRC_<A>_events.csv` (schema `IRCE1`): as colunas da seção 16.1, mais `schema`, `book_imbalance` e `detail`.
- `IRC_<A>_trades.csv` (schema `IRCT1`): as colunas da seção 16.2, mais `symbol`, `magic`, `decision_price`, `decision_time` e `signal_price_mode`.
  - `commission_money` é o valor registrado pela corretora. Quando ela não registra nada, o líquido usa a comissão estimada.
  - `net_profit_estimated = bruto + comissão − outros custos estimados − slippage estimado`.
- `IRC_<A>_feed.csv` (schema `IRCF1`): ticks, pontos da série, LAST, bid/ask, repetições no mesmo ms, maior intervalo, spread médio e máximo, lotes, backlog, erros, flags BUY/SELL e eventos do livro, agregados a cada `InpFeedReportSec`.
- `IRC_<A>_rawticks.csv` (schema `IRCR1`): só com `InpDebugRawTickLog=true`; grava a série ao redor de impulsos e entradas.
- `IRC_<A>_state_<magic>.txt`: estado da última abertura ou fechamento, para auditoria.

## Testes realizados (14/11/2026)

**Ambiente:** Clear (tester), conta hedging, depósito R$10.000, atraso de 50 ms, 1 contrato, custos estimados WIN R$0,50 ida e volta.

**Símbolo:** `WINZ26_R`, símbolo custom com ticks 100% reais. O tester da Clear gera ticks sintéticos para os símbolos originais.

**Compilação:** WIN e WDO com 0 erros e 0 avisos (build 6304, MetaEditor da Clear).

### Validação de dados (Fase 0)

- WIN: tick 5, R$1,00 por tick, confere com a referência B3. A série escolhida foi LAST: 99,99% dos ticks do pregão trazem LAST e flags BUY/SELL.
- Correção feita durante os testes: a validação do feed decidia a série com 4 ticks do leilão de abertura, que têm bid e ask cruzados. Agora exige 500 ticks válidos.

### Auditoria do cursor no tester

O EA processou entre 30 e 355 ticks a menos por dia do que o `CopyTicksRange` informa (cerca de 2,3 a 2,8 milhões por dia, ou seja, até 0,013%).

No tester, o modo `InpTesterUseEventTick=true` usa o tick de cada `OnTick`, porque `CopyTicks` a cada tick deixava o teste ~100x mais lento (8 horas por dia). A diferença cresce com o número de ordens: em um dia sem ordens ficou em −3. Isso é compatível com o tester não gerar `OnTick` durante o atraso simulado de execução, mas é uma hipótese, não algo confirmado.

Ao vivo, o caminho é sempre `CopyTicks` com cursor. Ele **não foi testado ao vivo**.

### WIN, 26 a 30/10/2026 (5 pregões), comparação da especificação

| Teste | Operações | Líquido (relatório) | Fade | Continuation |
|---|---|---|---|---|
| A: só Fade | 106 | −R$190 (PF 0,75) | 104 ganhos / 2 perdas; −190 ticks brutos; pior −R$439 (MAE 439 ticks) | — |
| C: Fade + Continuation | 114 | −R$157 (PF 0,79) | igual a A | 8 / 8 ganhos, +33 ticks |

- O Fade acerta 98% das operações, mas duas que não devolveram (26/10 e 28/10) levaram ao limite diário. O resultado é o mesmo padrão do SpikeFade: sem SL, a cauda decide.
- A Continuation acrescentou +R$33 em 8 operações, uma amostra pequena demais para tirar conclusão.
- O principal motivo de rejeição é a eficiência baixa (cerca de 35 mil vezes): a série LAST oscila entre o bid e o ask, o que infla o caminho.
- Um dia isolado (27/10) deu +R$247: 44 Fades, todos ganhos.

### Calibração WIN (14/11/2026)

**Método:**
- **Rodada 1:** 46 variações, cada uma mudando um único parâmetro, em 3 janelas (26–30/10, 3–9/11, 21–23/10), num total de 13 pregões.
- **Rodada 2:** 17 combinações nas mesmas 3 janelas.
- **Teste final:** 15 pregões, de 21/10 a 11/11.

O líquido estimado desconta R$0,50 por operação.

**Achados:**
- **Ruído:** em 5 dias, o resultado depende de cair ou não uma operação perdedora (cerca de −R$440).
- **Parâmetros sem efeito:** devolução do MFE, extensão máxima, lucro mínimo e teto. A estagnação de 250 ms fecha antes de qualquer um deles agir.
- **Único filtro estável:** a proporção mínima de alterações contrárias (`InpMinCounterRatio`). Com 0,70 e 0,75, nenhum Fade grande perdeu; com 0,80 e 0,90 o resultado volta a ficar negativo.

**15 pregões (21/10–11/11, 50 ms, 1 contrato):**

| Configuração | Operações | Bruto | Líquido est. | PF | Dias + | Pior op. | MAE máx. |
|---|---|---|---|---|---|---|---|
| Padrão da especificação | 211 | +R$288 | +R$182 | 1,37 | 12/15 | −R$439 | 439 ticks |
| **contrária 0,70** (`presets/IRC_WIN_calibrado_cr70.set`) | 151 | +R$831 | +R$756 | 34 | 14/15 | −R$25 | 398 ticks |
| contrária 0,75 | 109 | +R$622 | +R$568 | 26 | 14/15 | −R$25 | 398 ticks |
| contrária 0,75 + estagnação 1 s | 108 | +R$697 | +R$643 | 23 | 14/15 | −R$25 | 398 ticks |
| eficiência 0,35 + estagnação 1 s | 816 | +R$1.497 | +R$1.089 | 1,54 | 7/15 | −R$407 | 506 ticks |
| contrária 0,70, **atraso de 150 ms** | 145 | +R$608 | +R$536 | 4,5 | 13/15 | −R$135 | 398 ticks |

**Por que isso NÃO comprova o resultado de 0,70:**
- O filtro foi escolhido olhando os mesmos dias do teste. Ele elimina justamente as 2 operações perdedoras de 26/10 e 28/10.
- Só 2 pregões (10 e 11/11) ficaram fora das janelas de calibração, e neles o resultado foi −R$25 e +R$13.
- O dia 26/10 sozinho rendeu +R$353, ou 42% do total.
- Houve uma operação que chegou a 398 ticks contra (R$398 aberto) e voltou: a cauda continua lá, apenas não fechou no prejuízo nesses dias.
- Precisa de ticks reais novos (fora da amostra) e de conta demo antes de qualquer conclusão.

### Otimização genética (14/11/2026)

- `tools/irc/opt_run.py`: 20 parâmetros (18 numéricos + 2 bool), ~40 milhões de combinações. Algoritmo genético com 4.245 passadas em 3h52, 12 agentes.
- Dentro da amostra: 21/10–04/11 (10 pregões), critério = líquido estimado − 0,5 × rebaixamento. Saída: `tools/irc/out/OPT1_IS_passes.csv`.
- Dentro da amostra, os 20 melhores fizeram +R$ 4.100 a 4.600 em 10 pregões, PF 2,8–4,3, 420–600 operações.
- Todos convergiram para filtros frouxos: janela 300 ms, deslocamento 4, eficiência 0,3, pausa máxima 800, trailing 10–12. Vários desses valores estão na **borda da grade**.

Fora da amostra (05–11/11, 5 pregões, 50 ms, 1 contrato):

| Config | Dentro (10 d) | Fora (5 d) | Rebaixamento | Pior operação |
|---|---|---|---|---|
| r01 (melhor) | +4.392 | **+551** (150 ms: +547) | 478 | −360 |
| r09 | +4.095 | +571 (150 ms: +155) | 478 | −360 |
| r07 | +4.190 | +423 (150 ms: +389) | 402 | −315 |
| outros 15 de 20 | +4.100 a 4.600 | **−76 a −865** | 600–985 | −320 a −567 |
| padrão da spec | — | +129 | 25 | −25 |
| cr70 | — | +49 | 25 | −25 |

Leitura:

- **Sobreajuste clássico.** 15 dos 20 melhores perdem fora da amostra.
- Os 5 que ganham caem para cerca de 1/4 do ritmo de dentro da amostra.
- O perfil é sempre o mesmo: 96% de acerto e 4 perdas por semana de −R$ 220 a −360 cada (MAE até 570 ticks, sem SL). Essas 4 perdas comem cerca de 40% do lucro, e vários dias param no limite diário de −R$ 300.
- O lucro maior não veio de um edge melhor. Veio de operar mais com filtros frouxos e aceitar a cauda.

Preset `presets/IRC_WIN_otim_r01_estudo.set`: verificado rodando o próprio arquivo, que deu os mesmos +551. É **só para estudo**, não para conta real.

### Otimização 2: corte de cauda virtual (14–15/11/2026)

Entradas novas no menu 11, **todas desligadas por padrão**:

- `InpUseVirtualStop` / `InpVirtualStopTicks`: fecha a mercado quando a perda chega a N ticks pelo preço executável. É virtual porque os stops de servidor são falsos no tester da Clear. **Não protege se o terminal ou a VPS cair.**
- `InpUseMaxHoldExit` / `InpMaxHoldMs`: saída por tempo.

Com tudo desligado, o comportamento é idêntico ao anterior. A configuração padrão deu os mesmos +129 nos 5 pregões fora da amostra.

Otimização OPT2:

- 8.708 passadas em 7h33, nos mesmos 10 pregões dentro da amostra.
- Corte sempre ligado, com distância de 20 a 200 ticks. Bordas da grade 1 alargadas.
- Dentro da amostra, o top 20 fez +4.950 a 6.140 em 10 pregões.
- Todos escolheram corte de 160 a 200 ticks. Ninguém escolheu a saída por tempo.

Fora da amostra (05–11/11, 5 pregões, 50 ms):

- **19 dos 20 positivos** (na OPT1 eram 5 de 20), de −179 a +924, mediana em torno de +670.
- Pior operação entre −160 e −205 (antes −360 a −567). Rebaixamento de 360 a 650.
- 05/11 responde por grande parte do lucro de vários deles.

Finalista r16 (corte 180):

- **+924**, os 5 dias positivos, rebaixamento 361, pior operação −181.
- Com 150 ms de atraso: +910.

Sensibilidade do r16 (5 pregões fora da amostra):

| Variação | Resultado |
|---|---|
| corte 100 / 140 / **180** / 220 / 260 | +95 / +102 / **+924** / +234 / +208 |
| eficiência 0,2 | +983 |
| contra 0,60 | +823 |
| trailing 14 | +687 |
| deslocamento 6 | −182 |

Leitura:

- O corte resolve a cauda: as perdas de −360 a −570 somem e quase tudo fica positivo fora da amostra.
- Mas os +924 são um **pico estreito** no valor de 180. Os vizinhos ficam em +100 a +230.
- A expectativa honesta é a média da vizinhança: cerca de +300 por 5 pregões, ou **R$ 60 por dia com 1 contrato**. Ainda sem custo real de corretagem e sem demo.

Preset `presets/IRC_WIN_otim2_corte180_estudo.set`: verificado rodando o arquivo, que deu os mesmos +924. É **estudo**.

### Presets com mais entradas (15/11/2026)

Configurações escolhidas na OPT2 por volume de operações, validadas em 05–11/11 com 50 ms e 1 contrato. "Líquido est." desconta R$ 0,50 por operação.

**Agressivo**: `IRC_WIN_agressivo_140ops_estudo.set`

- Corte 140 ticks, rastreamento armado com 4 ticks, devolução de 2 ticks, sem continuação.
- Fora da amostra: +1.463 com 709 operações (~140/dia), líquido est. +1.108, rebaixamento 270, 1 dia negativo de 5.
- Vizinhança:

| Variação | Resultado |
|---|---|
| corte 120 / 140 / 160 | +744 / +1.463 / +1.256 |
| rastreamento armado com 6 ticks | +1.029 |
| contra 0,60 | +566 |
| 150 ms de atraso | +818 |

- Todas as variações positivas.
- 15 dias (inclui a amostra): +4.428, 2.974 operações, 4 de 15 dias negativos, rebaixamento 1.055.
- Os custos pesam: com ~200 operações por dia, cada R$ 0,50 por operação são cerca de R$ 100 por dia.

**Moderado**: `IRC_WIN_moderado_80ops_estudo.set`

- Corte 140 ticks, rastreamento armado com 8 ticks.
- Fora da amostra: +1.025 com 422 operações (~84/dia).
- 15 dias: +6.341 com 1.990 operações.
- Mais sensível a atraso: com 150 ms, +568.

Os dois presets foram verificados rodando o próprio arquivo, que deu os mesmos resultados. São **estudo**: o corte é virtual e ainda falta demo.

### IRC WIN ALAV 1.10: alavancagem por escada (17/11/2026)

Arquivo novo `IRC_HFT_WIN_ALAV.mq5` (magic 7140111, CSV e estado em `MQL5/Files/IRC_HFT/WIN_ALAV`, separados do EA sem alavancagem). O `IRC_HFT_WIN.mq5` não mudou de comportamento.

Menu 14 (só existe no ALAV). A base de contratos é `InpLots`:

| Modo | Regra |
|---|---|
| Fixo | `InpLots` em toda entrada |
| Escada após ganho | +passo a cada saída com lucro; volta à base em qualquer perda |
| **Escada por entrada (padrão)** | +passo a cada entrada confirmada; ao passar do teto, volta à base |
| Pelo saldo | 1 contrato a cada R$ `InpLevBalancePerCtr` de saldo, até o teto |

Também há teto por entrada (padrão 10), passo, reinício a cada dia (a recarga do EA no mesmo dia mantém o nível, persistido em Global Variables) e conferência de margem: se o nível não cabe em até 90% da margem livre, usa a base e a escada volta a ela. Recusa `NO_MONEY` da corretora também volta à base. Cada mudança de nível vira o evento `LEVERAGE` no CSV de eventos.

Não é martingale: o nível nunca sobe por causa de perda.

**Risco em dinheiro:**

- No teto, um corte virtual de 140 ticks custa até **R$ 1.400** por operação, e a operação presa pode ficar minutos aberta.
- Por isso o limite diário do ALAV nasce em **R$ 1.500**. Com R$ 300, uma operação de 10 contratos seria cortada com 30 ticks contra.
- O corte é virtual: **não protege se o terminal cair**.

Preset `presets/IRC_WIN_ALAV_agressivo_ESCADA10_estudo.set`: base do preset agressivo + escada por entrada 1 a 10 + limite diário R$ 1.500.

**Estado de validação:** compilou 0 erros e 0 avisos. WIN e WDO originais também compilam 0/0 com as mudanças nos includes. **Nenhum teste foi rodado**: o preset não foi verificado e os resultados do preset agressivo (+1.463 em 5 pregões) valem para 1 contrato, não para a escada.

### Gravação de todos os ticks em CSV (17/11/2026)

Menu 15, valendo para WIN, WDO e WIN ALAV:

- `InpTickRecord` (padrão **ligado**): grava **todos** os ticks que o EA lê ao vivo, um arquivo por dia em `MQL5/Files/IRC_HFT/<chave>/ticks/IRC_<chave>_ticks_<aaaammdd>.csv`. A chave é `WIN`, `WDO` ou `WIN_ALAV`.
- Colunas, iguais às do script `LZ_TickDump` (schema `TDK1`): `time_msc; hora; bid; ask; last; volume; volume_real; flags`.
- A escrita é em lote, a cada 2.000 ticks ou `InpTickRecordFlushMs` (1 s), e não atrasa o EA.
- Falha ao abrir ou gravar o arquivo nunca bloqueia o EA: ele registra no log e tenta de novo em 30 s.
- No Strategy Tester não grava.
- Tamanho: **cerca de 100 a 130 MB por dia de pregão**, ou 2 a 3 GB por mês. O EA não apaga arquivos antigos.

Motivo: o tester da Clear descarta os ticks reais do WINZ26 (`all the real ticks discarded within a day`, porque faltam barras de 1 minuto entre 18:25 e 23:59) e gera ticks sintéticos sem LAST, então o backtest não reproduz o ao vivo. Os CSVs gravados passam a ser a base para reproduzir o dia. Compilou 0/0, **ainda não foi visto gravando ao vivo**.

### Convivência com outros EAs no mesmo símbolo (18/11/2026)

Antes o IRC bloqueava as entradas (`POSITION_CONFLICT` / `ORDER_CONFLICT`, "CONFLITO" no painel) sempre que outro EA, com outro magic, tinha posição ou ordem pendente no símbolo. Isso derrubava as entradas quando o MicroMomentum (magic 3001) ou o VectraB3 (4001) estavam no mesmo WINZ26.

Menu 12, novo input `InpBlockOnForeign`, **desligado por padrão**:

- `false`: o IRC ignora posições e ordens de outros magics e só gerencia as próprias. Vale **só em conta HEDGING** (cada EA tem as próprias posições).
- Em conta **netting** o IRC continua bloqueando, porque as posições se fundem e ele não saberia qual é a dele.
- `true`: comportamento antigo.

O INIT registra no log se está convivendo. Vale para WIN, WDO e WIN ALAV. Compilou 0/0, **ainda não foi visto em operação**.

Atenção: a posição agregada do símbolo passa a ser a soma de todos os EAs. O limite diário e o corte virtual do IRC contam só as operações dele.

### Trava de instância corrigida (18/11/2026)

Sintoma: ao recompilar ou reiniciar o terminal, o painel avisava "outra instância com o mesmo símbolo e magic já está ativa" sem haver outra.

Causas: (1) a trava guardava o ID do gráfico (64 bits) numa variável global `double`, que perde precisão, então a comparação e a limpeza não batiam; (2) só se checava se o gráfico dono da trava existia, não se o EA dele ainda estava rodando. Trava deixada por uma instância encerrada ou por um ID parecido bloqueava a nova.

Agora:

- o ID é guardado exato (52 bits);
- quem está rodando renova um batimento a cada 5 s;
- só bloqueia se outro gráfico estiver vivo **e** com batimento de até 15 s. Trava antiga é ignorada, e o log diz `TRAVA antiga ignorada`.

Duas instâncias de verdade, com o mesmo símbolo e magic, continuam bloqueando. Compilou 0/0 em WIN, WDO e ALAV.

### WDO agressivo (19/11/2026)

Preset `presets/IRC_WDO_agressivo_estudo.set`, derivado do preset agressivo do WIN e escalado para o WDO (tick 0,5 = R$ 5 por contrato). **Não foi testado**: o WDO ainda não tem backtest com ticks reais.

| Parâmetro | WDO padrão | WDO agressivo |
|---|---|---|
| Janela do impulso | 700 ms | 700 |
| Deslocamento / caminho / velocidade | 5 / 6 / 7 | **2 / 3 / 2,5** |
| Velocidade relativa / eficiência | 1,8 / 0,70 | 1,0 / 0,10 |
| Impulso máximo | 30 ticks | 45 |
| Pausa | 200 a 1.800 ms | 200 a 3.500 |
| Recuo mínimo / contra (razão, eventos) | 1 / 0,60 / 2 | 1 / **0,50 / 1** |
| Devolução / estagnação | 1 tick / 300 ms | 2 ticks / 1.500 ms |
| Corte virtual | desligado | **45 ticks = R$ 225 por contrato** |
| Continuação | ligada | desligada |

**Correção de 19/11:** a primeira versão tinha janela de 400 ms, deslocamento 3 e velocidade 10 ticks/s, que é impossível (3 ticks em 400 ms dá no máximo 7,5 ticks/s), e caminho 9 com o WDO andando a ~5 negócios/s. Ao vivo, de 15:17 a 15:20, nunca disparou: o maior deslocamento em 400 ms foi 2 ticks.

**Versão 3 (19/11, pedido do usuário: ainda travado):** deslocamento mínimo 2 ticks, caminho 3, velocidade 2,5, mínimo de 3 alterações e piso do baseline 1,0. Nos 8,4 min de ticks reais do WDO gravados hoje à tarde isso dá ~136 impulsos por hora, contra ~29 da versão anterior. Mais entradas, mas com movimento de 1 ponto, perto do custo (spread 1 tick + R$ 1,20); **sem backtest**.

O corte de 45 ticks equivale a cerca de 0,4% do preço, como os 140 ticks do WIN. Pela regra de dinheiro (R$ 140 do WIN) seriam 28 ticks, mais apertado. No WIN o resultado foi muito sensível a essa distância, então é o primeiro parâmetro a testar.

### WDO

Só teste funcional: inicializa, valida o contrato e roda a máquina de estados. A Clear não tem histórico de ticks reais do WDO no harness, e os ticks gerados pelo tester (2× o histórico, sem LAST) não servem para avaliar o detector. **Não há resultado econômico de WDO.**

## O que NÃO foi testado (casos da seção 20)

Executados no tester:
- Casos 1, 2 (60 Fade BUY e 46 Fade SELL), 4, 6, 7, 13, 15, 16 e 17: aparecem no `events.csv` e no `trades.csv`.
- Caso 14 **não ocorreu**: em 5 dias nenhuma saída foi por `MFE_GIVEBACK`. A estagnação de 250 ms fecha antes de a devolução se confirmar.
- Caso 18: o máximo de 2 por episódio é garantido pela própria estrutura do código.
- Caso 19: o painel e o log mostram SL OFF.
- Caso 25: validação do símbolo.

Não executados:
- Caso 14: devolução do MFE (ver acima).
- Caso 9: backlog real.
- Caso 10: auditoria ao vivo do cursor.
- Casos 11 e 26: fill parcial e fechamento parcial.
- Caso 12: requisição pendente sob latência real.
- Caso 20: SL ON.
- Casos 21 e 22: reinício com posição própria ou externa.
- Caso 23: conta real bloqueada.
- Caso 27: desconexão.
- Caso 28: troca de vencimento.
- Livro de ofertas: o tester não tem livro.

Esses casos exigem conta demo ao vivo (Fase 6).

## Riscos

- **SL desligado:** uma entrada contra uma explosão que continua fica exposta sem limite automático (gap, margem, desconexão). As únicas proteções são o limite diário e o fechamento das 17:30.
- **Saídas virtuais:** são ordens a mercado enviadas pelo EA. Se o terminal ou a VPS cair, não protegem nada.
- **Custos:** são estimativas (`InpOtherRoundTripCostsPerContract`). Confirme a corretagem e os emolumentos reais antes de qualquer conclusão.
