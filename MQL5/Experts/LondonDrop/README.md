# LondonDrop v1.03

EA de **demo/teste** para ouro: até três entradas por dia no horário de Londres (padrão: venda 10:20, compra 23:00 e venda 02:20, cada uma com `true/false`, direção e escolha de fuso; tolerância de 2 min só na abertura do servidor), sem stop loss por padrão, meta em dinheiro (TP US$ 5), saída de emergência em perda de US$ 15 e saída obrigatória às 23:30 do servidor. O trailing no estilo PieceTrend existe mas vem desligado.

Tese, regra, custos, riscos e critérios de falsificação: [`docs/LondonDrop.md`](../../../docs/LondonDrop.md).

## Instalação rápida
1. Copiar `LondonDrop.mq5` para `MQL5\Experts\LondonDrop\` do terminal e compilar.
2. Anexar ao gráfico do **XAUUSD** (qualquer timeframe), conta **demo**, com "Permitir negociação algorítmica".
3. Presets em `presets/`: **`LondonDrop_BOM_TP5_emerg15.set`** (igual ao padrão do EA), `_sem_emergencia`, `_US15_lote003` (US$ 15 com 0,03 lote) e `_ANTIGO_trailing150` (não recomendado).

## Inputs (grupos numerados, tudo opcional)
| Grupo | Conteúdo principal |
|---|---|
| 01 Identificação | liga/desliga ordens, magic, instância |
| 02 Símbolo | exige ouro (XAU/GOLD) |
| 03 Estratégia | entrada 1: liga/desliga, direção, relógio, hora e minuto, tolerância; dias da semana; datas a pular |
| 03B Entradas 2 e 3 | cada uma com liga/desliga, direção, relógio (Londres/servidor/UTC/local do PC/UTC+deslocamento), hora, minuto e tolerância (padrão 120 s) |
| 04 Filtros | spread, idade do tick, notícia (calendário) |
| 05 Horários | regra servidor→UTC, deslocamento do relógio CUSTOM, não entrar perto da saída |
| 06 Execução | desvio, tentativas, espera |
| 07 Risco | lote (fixo ou pela meta), lote máximo, margem, emergência por perda flutuante, limite semanal, circuit breaker |
| 08 Stop Loss | **desativado**; stop opcional e stop de desastre opcional |
| 09 Profit/Alvo | TP (dinheiro ou pontos), meta diária, saída 23:30, tempo máximo de posição |
| 10 Posição | trailing (ativação em pontos ou dinheiro, ratio, expoente, servidor/virtual) |
| 11 Limites diários | operações por dia (padrão 3), perda diária |
| 12 Painel | mostrar, posição, minimizar |
| 13 Telemetria | CSV, heartbeat, log |
| 14 Avançado | debug |

## Relação lote × dinheiro
Com 0,01 lote, 1 ponto = US$ 0,01. Meta de US$ 5 = 500 pts; US$ 15 = 1.500 pts (sem suporte nos dados). Para US$ 15 com 500 pts use 0,03 lote (`InpLotFixed=0.03`, `InpTakeProfitMoney=15`) ou `InpLotMode=BY_TARGET` com a meta de US$ 15 e `InpLotTargetPoints=500`.

## Painel
Estado, relógios (Londres e servidor), posição, gestão (TP, trailing, SL, saída), risco (dia, semana, limites, circuit breaker), telemetria. Botões: **PAUSAR ENTRADAS/RETOMAR**, **FECHAR AGORA**, **RESETAR CB**, **−/+** minimizar.

## Kill switch
Variável global do terminal `LondonDrop_<magic>_KILL`: `1` bloqueia novas entradas; `2` também fecha a posição aberta.

## CSV
`MQL5\Files\LondonDrop\` — `events`, `trades`, `daily`, `decisions` (separador `;`, schema `LD1`).
Campos de `trades`: tempos em servidor e Londres, preços, TP/SL inicial e final, lucro bruto/comissão/swap/líquido, MFE/MAE em dinheiro e pontos, trailing ativado, motivo de saída (`TP`, `TRAIL`, `TIME_EXIT`, `EMERGENCY`, `DAILY_LOSS`, `KILL_SWITCH`, `MANUAL`, `SL`...).

## Não verificado
Compilado, **não executado** em terminal nem no Strategy Tester. A primeira execução deve ser em demo, observando o painel, o log Experts e o CSV `events`.

## v1.03 — três horários de entrada (2026-10-19)
| Entrada | Direção | Londres | Servidor hoje (UTC+3) | Brasília até 25/10 | Brasília depois de 25/10 |
|---|---|---|---|---|---|
| E1 | VENDA | 10:20 | 12:20 | 06:20 | 07:20 |
| E2 | COMPRA | 23:00 | 01:00 | 19:00 | 20:00 |
| E3 | VENDA | 02:20 | 04:20 | 22:20 | 23:20 |

Todas ligadas por padrão. **A tolerância de 2 min (120 s) vale somente para a abertura do servidor (E2, até 01:02 do servidor)**; E1 e E3 não têm tolerância (`0`): vale só a primeira avaliação a partir do horário, até 2 s de atraso de tick/relógio. **Domingo vale:** a compra E2 de domingo 19:00 local (23:00 de Londres, segunda 01:00 do servidor, abertura semanal) é válida; `InpTradeSunday` (ligado) libera o domingo no calendário de Londres só a partir das 22:00 de Londres. **Nenhuma entrada é pulada por haver outra posição aberta:** cada entrada abre e gerencia a sua própria posição (a E2 pode seguir aberta enquanto a E3 abre), o que exige conta **HEDGING** (o EA recusa iniciar em conta netting com mais de uma entrada ligada). Magic da entrada n = magic base + (n − 1), então a E1 mantém o magic anterior; limites de perda/meta/circuit breaker somam as três, a emergência de −US$ 15 vale por posição e FECHAR AGORA fecha todas; a saída das 23:30 do servidor vale para cada posição. Ao ligar 3 entradas, `InpMaxTradesPerDay` passou para 3 e a meta diária para US$ 15 (3 alvos); os presets antigos (`BOM_*`, `ANTIGO_*`) têm 1 operação por dia e meta de US$ 5, então só a primeira entrada abre: use `presets/LondonDrop_v103_3horarios.set`. Painel: linha ENTRADAS com as três (`*` = decidida hoje), linha PROXIMA com a contagem regressiva e o mesmo horário no servidor e na hora local do PC, e a linha POSICAO lista as posições abertas (E1/E2/E3, P/L de cada uma e total). O comentário da ordem e o `trade_id` levam `_E1`, `_E2` ou `_E3`.

**Defesas desligadas por padrão (2026-10-19).** No código do EA, nenhum stop nem trava vem ligado: stop loss, stop de desastre, tempo máximo, trailing, emergência por perda flutuante (`InpUseEmergencyClose`), limite semanal, circuit breaker (e seu drawdown), limite de perda diária, meta diária e "não entrar perto da saída" estão todos `false`. Permanecem ligados só a **saída obrigatória das 23:30 do servidor** (regra intraday) e os filtros de entrada (spread, tick velho, notícia). Os valores numéricos (US$ 15 de emergência, 25 de perda diária, 50 de semanal, etc.) continuam lá para quando você ligar cada um. Risco real: sem nenhuma defesa, uma posição contra o mercado só fecha no alvo ou às 23:30 do servidor.
