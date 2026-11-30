# B3Agendado v1.04 — EA de entradas agendadas para WIN/WDO

**v1.04 (25/10/2026): cada horário é uma operação.** `InpPositionMode` substitui `InpAllowStacking`:
- **`INDEPENDENTE`** (padrão): cada horário abre uma posição própria, com TP a partir do **próprio preço de entrada** e TP em R$ pelo próprio lucro. Horários de compra e venda convivem. A meta diária e o fechamento das 17:30 valem para todas as posições. Só funciona em conta **hedging**; em netting o EA avisa e opera uma posição por vez.
- `UMA POSIÇÃO`: o comportamento antigo.
- `SOMA`: o modo da v1.02, com TP sobre o preço médio do grupo.

`InpTPTriggerByLastTrade` (ligado) também dispara o TP quando **um negócio sai no alvo**, como uma ordem limitada seria executada. Duas condições protegem esse disparo:
- o último negócio precisa estar a no máximo 2 ticks do bid/ask, o que descarta o `last` congelado;
- o preço de saída precisa estar a no máximo 1 tick do alvo, para a saída não ficar abaixo de TP − 5 pts.

**S18**, cenário do usuário em v1.04 (WINZ26 M5, ticks reais, 14 a 23/10, TP 80 pts, meta R$ 90, sem SL):
- **43 ganhas, 1 perdida e 1 no zero; saldo +R$ 392** (lucro +R$ 730, perda −R$ 338), sem custos.
- A única perda foi 21/10 10:45, que o diagnóstico de velas confirma que nunca chegou ao alvo; saiu às 17:30 com −1.690 pts.
- A meta de R$ 90 fecha as operações ainda abertas quando bate. Por isso aparecem saídas de +0 a +50 pts e alguns 12:30 não entram.
- 8 pregões não são evidência estatística.

**Teste longo (WIN$N contínuo, ticks reais, 01/04 a 23/10/2026, 141 pregões, 846 horários; cada horário independente, TP 80, saída às 17:30, sem meta, sem custos):**
- **Entrada imediata:** 787 ganhas e 59 perdidas (93% de acerto), mas **saldo −R$ 828**. Lucro +R$ 14.442, perda −R$ 15.270.
- **Por mês:** abr −1.261, mai −1.354, jun −448, jul +1.040, ago −1.158, set +1.799, out +554.
- **Recuo só no topo** (50/80/100 pts, topo ≥ 67% ou ≥ 80%, espera até 17h ou 15 min): **todas as 12 variações pioram**, de −R$ 1.179 a −R$ 2.649. Com recuo 50 no topo ≥ 67%, 90 operações melhoram e 102 pioram.
- **O ganho dos 8 pregões de outubro foi sorte.**
- **A estratégia base não mostrou vantagem positiva no período.**

Arquivos em `tests/diag/` (`sim_recuo_WIN_N_*.csv`, `zona_WIN_N_*.csv`).

**Quanto vai contra (MAE) e stop, mesmo histórico** (simulado pelo MAE, sem slippage nem custos):
- **Vencedoras:** média 203 pts contra, mediana 75, P90 535, P95 880.
- **Perdedoras:** média 1.740 pts contra.
- **Stop de 100–200 pts** (R$ 20–40): +R$ 448 a +R$ 750 no período, positivo nos dois semestres. Mas são cerca de R$ 0,50–0,90 por operação antes de custos e slippage: margem que não sobrevive aos custos reais.
- **Stop de 300 pts ou mais:** negativo.
- **SL continua desligado por padrão** (perfil do operador); isto é só análise.

**Atenção aos dados:** os ticks do WIN$N e do WINZ26 diferem em alguns pontos. Por isso uma mesma operação de borda pode mudar de resultado entre as duas séries: 19/10 10:45 deu +R$ 15 no WINZ26 e −R$ 288 no WIN$N.

O diagnóstico velas × ticks está em `tests/diag/`: velas e bid batem, com 5 a 15 pts de diferença, e 45 dos 48 horários atingem +80 pts. A v1.03 ficou em `B3Agendado_v103_backup.mq5`.

**v1.03 (25/10/2026): painel gráfico.** Fica em `B3A_Panel.mqh`, que **precisa estar na mesma pasta** do `.mq5`. É desenhado em canvas (CCanvas), com 640 px de largura e duas colunas, e é só exibição: nenhuma decisão de negociação depende dele. Prints reais do tester visual estão em `tests/panel/`.
- **Resultado do dia, líquido e só do que já fechou:** ganhas, perdidas, assertividade, lucro, perda e saldo.
  - "Operação" = cada entrada agendada.
  - Ao fechar a posição, o resultado exato dela é repartido entre as entradas: pelo preço de cada uma, e as comissões por volume.
- **Meta diária** em barra, e **semana, mês e ano** em R$ líquido, com a assertividade do mês.
- **Em andamento:** OP 01, OP 02… com horário, direção, contratos, preço e R$ estimado líquido.
  - "Estimado" porque usa a comissão de entrada repetida na saída e o custo extra.
  - Com TP por pontos, aparece a barra do **alvo do grupo** (preço médio + TP).
- **Informação da operação:**
  - **fase do pregão** pelo relógio da agenda: Abertura 09:00–10:30, Manhã, Meio-dia, Tarde, Fechamento;
  - **zona do preço no range do dia até a entrada**, com medidor mín→máx (terço inferior, médio, superior, ou na máxima/mínima);
  - distância da abertura.

  As zonas são descritivas, não são sinal. O cálculo usa só barras M1 fechadas antes da entrada.
- **Novos inputs:**
  - `InpExtraCostPerContractSide`: R$ por contrato por lado não lançado pela corretora (corretagem/emolumentos). Vale para o painel **e para a meta**.
  - `InpShowPanel`, `InpPanelX`/`InpPanelY`, `InpPanelAnimate`.
  - `InpPanelHideTradeHistory`: esconde as setas de negociação do gráfico, que ficam por cima do painel.
  - `InpStatsAllSymbols`: soma todos os ativos do magic, igual à meta.
  - `InpShowComment`: o texto antigo, agora `false`.
- **Desempenho:**
  - As estatísticas só são recalculadas quando sai um negócio, na virada do dia ou a cada 60 s.
  - A animação roda num timer de 100 ms e só redesenha enquanto uma barra se move. A lógica de negociação segue rodando uma vez por segundo.
  - No tester sem gráfico o painel fica desligado.
- **A conta demo da Clear é HEDGING** (log do terminal: "demo account - hedging mode"). Com a soma ligada, cada entrada é uma posição. TP e meta valem para o grupo e, quando disparam, fecham todas; a "última saída" mostra o resultado somado do grupo.
- **TP no servidor desligado no TESTER.** O TP gravado na posição disparava pelo `last` congelado dos dados da Clear e fechava cada operação no segundo da entrada (resultado R$ 0 ou −R$ 2). Em conta real/demo ele continua sendo enviado.
- **S17**, cenário do usuário (WINZ26 M5, ticks reais, 14–22/10, TP 80 pts, meta R$ 90, sem SL, fecha 17:30):
  - **28 ganhas** (R$ 16 a 31 cada, total +R$ 494) e **3 perdidas** (−R$ 1.075), todas no fechamento das 17:30.
  - **Saldo −R$ 581**, sem custos (o tester não tem comissão configurada).
  - A meta bateu em 3 dos 7 dias.
  - 7 pregões não são evidência de nada; o resultado mostra a assimetria de alvo pequeno sem stop.
- **Regressão:** S1, S5 e S15 deram os mesmos números da v1.02. A v1.02 ficou em `B3Agendado_v102_backup.mq5`.

**v1.02 (25/10/2026):** opção de **somar contratos na mesma direção** com posição aberta (`InpAllowStacking`, **desligada** por padrão). Ligada, cada horário na mesma direção acrescenta `InpContracts`. Horário na direção oposta é ignorado (`SKIPPED_OPPOSITE_POSITION`): nunca reduz nem inverte a posição. Sem limite de contratos por padrão; há teto opcional (`InpStackUseMaxContracts` + `InpStackMaxContracts`). As saídas passam a valer para o grupo: TP por pontos sobre o **preço médio**, TP R$ e meta sobre o lucro somado, fechamento 17:30 fecha tudo. Quando uma saída dispara com várias posições (conta hedging), todas são fechadas. A v1.01 ficou em `B3Agendado_v101_backup.mq5`.

**v1.01 (25/10/2026):** sexta-feira aceita novas entradas só até **12:30 inclusive** (`InpFridayCutoffEnable=true`, `InpFridayLastEntryTime=12:30`). O corte **não fecha posição**: a posição aberta segue até TP, meta ou fechamento 17:30. Horários depois do corte na sexta são registrados como `SKIPPED_FRIDAY_CUTOFF`. A v1.00 ficou em `B3Agendado_v100_backup.mq5`.

Implementação do kit `EA_B3_CLAUDE_KIT` (especificação em [docs/B3Agendado/SPEC_EA_B3.md](../../../docs/B3Agendado/SPEC_EA_B3.md), plano em [docs/B3Agendado/PLANO_DE_TESTES.md](../../../docs/B3Agendado/PLANO_DE_TESTES.md)).

O EA envia **ordens a mercado em horários fixos** (HH:MM). Não usa indicadores, não otimiza horários, não tem grid, martingale, recuperação, piramidagem, trailing, break-even, reversão nem saída por tempo em posição.

> **Não há evidência de lucratividade.** Os testes abaixo são **funcionais** (verificam regras), cobrem só 7 pregões e não medem expectativa. Nenhum resultado aqui deve ser lido como edge.

## Instalação

1. Copie `B3Agendado.mq5` para `MQL5\Experts\B3Agendado\` do terminal B3 (já está no terminal da **Clear**: `%APPDATA%\MetaQuotes\Terminal\698B86206820B42976F30D28CAC50412\MQL5\Experts\B3Agendado\`, v1.00 compilada).
2. Compile no MetaEditor desse terminal (resultado esperado: 0 erros, 0 avisos).
3. Abra o gráfico do **contrato vigente** (ex.: `WINZ26`, `WDOX26`). Não use `WIN$`/`WDO$N` (série contínua, não negociável).
4. Anexe **uma instância por contrato**. Ligue o Algo Trading.
5. Confira no Experts o evento `INIT_CLOCK` (horário do servidor, local e da agenda) antes de operar.

## Agenda padrão (exatamente a da especificação)

| Perfil | Compra | Venda |
|---|---|---|
| WDO | 09:05, 10:05, 11:00, 13:50, 14:20 | 09:10, 10:50 |
| WIN | 09:15, 09:30, 09:45, 10:30, 10:45, 12:30 | (vazio) |

A agenda de cada perfil fica em inputs próprios (`InpWINBuyTimes`, `InpWINSellTimes`, `InpWDOBuyTimes`, `InpWDOSellTimes`), então dá para trocar o perfil sem reescrever horários. Formato estrito `HH:MM` separado por vírgula. Valor inválido, duplicado ou o mesmo minuto em compra e venda **impede a inicialização** com mensagem no log.

## Parâmetros (menus)

| Menu | Input | Padrão | Observação |
|---|---|---|---|
| 01 Identificação | `InpMagicNumber` | 20261025 | Mesmo magic em WIN e WDO = meta diária combinada; magics diferentes = metas separadas |
| | `InpOrderComment` | `B3A` | Comentário vira `B3A 0905C` / `B3A 0910V` |
| 02 Símbolo | `InpAssetProfile` | AUTO | AUTO procura `WIN`/`WDO` no nome; se falhar, escolha WIN ou WDO |
| | `InpPointUnit` | 1 ponto = 1,0 no preço | Padrão B3: WIN 100 pts = 100 no preço (R$ 20/contrato); WDO 5 pts = 5,0 (R$ 50/contrato) |
| 03 Agenda | `InpEnableBuy` / `InpEnableSell` | true / true | |
| 04 Filtros | `InpMaxSpreadPoints` | 0 (desligado) | Mesma unidade de pontos |
| | `InpMaxQuoteAgeSeconds` | 15 | Cotação mais velha que isso bloqueia a entrada |
| 05 Relógio | `InpScheduleClockMode` | SERVIDOR | ou horário local do PC |
| | `InpServerToScheduleOffsetMinutes` | 0 | Ajuste manual se o servidor não estiver em Brasília |
| | `InpEntryStartTime` / `InpEntryEndTime` | 09:00 / 17:00 | 09:00 inclusivo, 17:00 **exclusivo** |
| | `InpEntryWindowSeconds` | 5 | Tolerância após o HH:MM (1–59 s). Passou disso: `SKIPPED_EXPIRED_WINDOW`, nunca entra atrasado |
| | `InpFridayCutoffEnable` | true | Sexta encerra novas entradas mais cedo (pelo dia da semana do relógio da agenda) |
| | `InpFridayLastEntryTime` | 12:30 | Último horário de entrada na sexta, **inclusivo**; não fecha posição |
| 06 Execução | `InpMaxDeviationPoints` | 50 | Em SYMBOL_POINT; em execução bolsa o servidor ignora |
| | `InpFillingMode` | AUTO | Se a corretora recusar o preenchimento (nada executado), tenta o próximo na mesma tentativa |
| | `InpConfirmTimeoutSeconds` | 20 | Prazo para confirmar a entrada |
| | `InpCloseRetrySeconds` | 5 | Intervalo entre tentativas de fechamento |
| 07 Risco | `InpContracts` | 1 | Validado contra min/max/step; **não arredonda** |
| | `InpAllowStacking` | **false** | Somar contratos na mesma direção com posição aberta |
| | `InpStackUseMaxContracts` / `InpStackMaxContracts` | false / 10 | Teto opcional de contratos abertos; desligado = limite só pela margem |
| 08 Stop Loss | `InpEnableStopLoss` | **false** | Com false o EA envia SL = 0 sempre |
| | `InpStopLossPoints` | 0 | Só com SL ativo |
| 09 Profit | `InpEnableTPPoints` / `InpTPPoints` | false / 0 | Compra fecha quando **bid** ≥ abertura + alvo; venda quando **ask** ≤ abertura − alvo |
| | `InpTPPointsServerSide` | true | Também grava o TP na posição (servidor). Ver alerta sobre o `last` abaixo |
| | `InpEnableTPMoney` / `InpTPMoney` | false / 0 | Em moeda da conta (R$) |
| 10 Fechamento | `InpEnableForceClose` | **true** | Fecha a posição do EA às 17:30, com lucro ou prejuízo |
| | `InpForceCloseTime` | 17:30 | Após esse horário também não abre nada até o dia seguinte |
| 11 Meta | `InpEnableDailyTarget` / `InpDailyTargetMoney` | false / 0 | |
| | `InpDailyTargetIncludesFloating` | true | Realizado + flutuante; false = só realizado |
| | `InpClosePositionOnDailyTarget` | true | false = só bloqueia novas entradas |
| 12 Painel | `InpShowComment` | true | Diagnóstico no gráfico |
| 13 CSV | `InpEnableCSVLog` | true | `MQL5\Files\B3Agendado\B3A_<símbolo>_<magic>_<aaaamm>.csv`, separador `;`, schema `B3A-1` |

Ativar TP, SL ou meta com valor 0 também impede a inicialização: não existe "ligado mas inativo".

## Como o EA decide (resumo auditável)

- **Uma tentativa por horário por dia.** O estado de cada horário é gravado em GlobalVariable (`B3A_<conta>_<magic>_<símbolo>_<aaaammdd>_<HHMM><B|S>`) **antes** de enviar a ordem. Reiniciar o EA, o terminal ou trocar parâmetros não repete o horário. Se o terminal cair no meio do envio, o EA procura posição/deal ao voltar; sem evidência, marca `ORDER_AMBIGUOUS` e não reenvia.
- **Bloqueios definitivos** (encerram o horário): agenda desligada, fora da janela 09:00–17:00, depois das 17:30, meta batida, posição/ordem/fechamento do EA em andamento (`SKIPPED_POSITION_OPEN`, sem fila), posição de outro dono no símbolo em conta netting.
- **Bloqueios transitórios** (tenta de novo dentro dos 5 s): terminal desconectado, Algo Trading desligado, mercado fora da sessão, cotação inválida/antiga, spread, margem. Esgotou a janela: `SKIPPED_EXPIRED_WINDOW` com o último motivo.
- **Saídas possíveis** (nada além disso fecha posição): TP por pontos, TP monetário, meta diária com fechamento ligado, fechamento 17:30 ligado — ou ação externa (manual, SL/TP no servidor, corretora). O EA registra `POSITION_CLOSED` com o motivo do deal quando o fechamento não foi pedido por ele.
- **Confirmação real.** `true` do `CTrade` não basta: o EA confere o retcode e depois confirma a posição aberta/fechada (`ORDER_CONFIRMED`, `EXIT_CONFIRMED`). Retcode ambíguo vira reconciliação, nunca reenvio às cegas.

Eventos do log: `ORDER_REQUESTED`, `ORDER_CONFIRMED`, `ORDER_REJECTED`, `ORDER_AMBIGUOUS`, `EXIT_REQUESTED`, `EXIT_CONFIRMED`, `EXIT_REJECTED`, `EXIT_DEFERRED`, `SKIPPED_*`, `ENTRY_BLOCKED`, `DAILY_TARGET_HIT`, `TP_SL_SET`, `POSITION_CLOSED`, `DAY_ROLL`, `INIT*`, `DEINIT`.

## Riscos que você precisa saber

- **Sem stop loss** a posição fica exposta a qualquer movimento contrário, gap, leilão e chamada de margem até uma saída habilitada. Com a configuração padrão (sem TP), **só o primeiro horário do dia executa** (WDO 09:05, WIN 09:15): a posição fica aberta até 17:30 e todos os outros horários são ignorados por posição aberta. Isso é a regra da especificação, não defeito.
- **Soma de contratos (se ligada):** sem stop e sem teto, a posição cresce a cada horário na mesma direção (WIN até 6 contratos/dia, WDO até 5 compras). O EA bloqueia a entrada se a margem calculada passar da margem livre, mas **no tester da Clear `OrderCalcMargin` devolveu 0**, então esse limite não foi exercitado. Valide em demo se a margem da B3 aparece; se vier 0 também lá, quem barra é só o servidor (rejeição da ordem). Considere usar o teto de contratos.
- **TP monetário, meta diária e fechamento 17:30 dependem do terminal ligado e conectado.** Terminal desligado = nada disso acontece.
- **Lucro "realizável".** Na B3 o MT5 calcula `POSITION_PROFIT` pelo último negócio (`last`). Nos ticks da Clear usados no tester o `last` estava congelado (210690 em 14/10) ou zerado (de 15/10 em diante), e o lucro informado pelo MT5 chegou a +65 numa posição que fechou em −5. Por isso o TP monetário e a meta usam o lucro calculado no preço de saída executável (bid na compra, ask na venda) × valor do tick. Não inclui corretagem e emolumentos que a corretora não lança nos deals: **não é líquido garantido**.
- **TP no servidor e o `last`.** No tester o TP gravado na posição disparou no mesmo segundo da entrada, pelo `last` defasado, e fechou no zero a zero ou com −R$ 2 (cenário S4). Em conta real o `last` é negociado de verdade, mas isso precisa ser validado em demo. **Em backtest com estes dados, use `InpTPPointsServerSide=false`.**
- **Conta netting.** Não opere manualmente nem com outro EA no mesmo símbolo: a posição se mistura. O EA bloqueia entradas se houver posição de outro magic no símbolo e nunca a fecha.
- **Vencimento.** Não há troca automática de contrato: troque o gráfico para o novo vencimento. A persistência é por símbolo, então o contrato novo começa sem histórico do dia.

## Testes executados (Strategy Tester, Clear demo, ticks reais, 14–22/10/2026)

**A conta do tester da Clear é HEDGING:** cada soma vira uma posição separada. A conta real da B3 é netting, com uma posição só e preço médio. A lógica de grupo cobre os dois casos, mas o netting só será exercitado em demo ou conta real.

Ambiente: MetaEditor/terminal da Clear (build local), `WDOX26`/`WINZ26` M1, Model 4 (ticks reais), depósito R$ 100.000, **sem comissão configurada no tester**. Configs em `tests/*.ini` e `tests/B3A_*.set`, eventos em `tests/logs/`.

| ID plano | Cenário | Esperado | Observado | Status |
|---|---|---|---|---|
| A1 | Compilação (MetaEditor Clear) | 0 erros | 0 erros, 0 avisos (`compile_v100_Clear.log`) | PASS |
| A2/A3 | Perfil AUTO em WINZ26/WDOX26 | WIN/WDO | `INIT perfil=WIN` / `perfil=WDO` | PASS (tester) |
| A4 | Símbolo com nome fora do padrão | AUTO falha com mensagem | lógica implementada, não executada | NOT RUN |
| A5 | Log de relógios | servidor/local/agenda/offset | `INIT_CLOCK` com os 4 valores | PASS (tester; em tempo real NOT RUN) |
| B6/B7 | Todos os horários WDO | cada um executa ≤1 vez | 09:05, 09:10V, 10:05, 10:50V, 11:00, 13:50, 14:20 executados (S3/S10/S11) | PASS |
| B8 | Todos os horários WIN | idem | 09:15, 09:30, 09:45, 10:30, 10:45, 12:30 executados (S4/S9) | PASS |
| B9 | WIN venda vazia | nenhuma venda | `venda=''`, 0 vendas | PASS |
| B10 | Vários ticks no minuto | ≤1 ordem por horário/dia | 0 duplicatas em 11 cenários (159 ordens) | PASS |
| B11/E33 | Reinício após horário processado | sem duplicata | persistência implementada; tester não reinicia o EA no meio | NOT RUN |
| B12 | Iniciar depois da janela | não entra atrasado | fim de semana: bloqueio → `SKIPPED_EXPIRED_WINDOW` no 5º segundo, 0 entradas atrasadas; início tardio do EA não testado | PARCIAL |
| B13 | Horário com posição aberta | ignorado, sem fila | `SKIPPED_POSITION_OPEN` (42 em S1), nenhum executado depois | PASS |
| B14 | 09:00 inclusivo / 17:00 exclusivo | 17:00 e 17:45 bloqueados | S7: 17:00 e 17:45 → `SKIPPED_OUTSIDE_ENTRY_WINDOW`; 09:00 passou da janela e parou na cotação cruzada do leilão (bid 232420 > ask 190165) | PASS |
| B15 | Mercado fechado / cotação antiga | bloqueio com motivo | sábado: `MERCADO_FECHADO_FORA_DA_SESSAO`; `COTACAO_ANTIGA` e `COTACAO_INVALIDA` registrados; margem/volume inválido não testados | PARCIAL |
| C16 | SL desligado | SL = 0 | `SL=0` em todas as ordens; nenhum `TP_SL_SET` em S1 | PASS |
| C17/C18 | Sem saídas ocultas | só 17:30 fecha | S1/S2: 14 saídas, todas `FORCE_CLOSE` | PASS |
| C19 | TP por pontos | compra pelo bid, venda pelo ask | S9: 30 TPs compra (R$ 20–32 por 100 pts); S11: 4 TPs em venda pelo ask | PASS |
| C20 | TP monetário | fecha no alvo | S10: 9 fechamentos com R$ 50–55 | PASS |
| C21 | Os dois TPs | primeiro atingido fecha, sem duplicar | S3 (R$30 < 5 pts): só `TP_MONEY`; S11 (3 pts < R$50): só `TP_POINTS`; pedidos = confirmações | PASS |
| C22 | SL ativo | SL enviado no tick | S6: SL 5028,000 (10 pts) enviado; 3 fechamentos `DEAL_REASON_SL` | PASS |
| C23 | Fechamento 17:30 | tenta, retcode, confirma | S1/S2: `EXIT_REQUESTED`→`EXIT_CONFIRMED` às 17:30:00, retcode verificado | PASS |
| C24 | 17:30 desligado | não fecha por tempo | S6: posição de 14/10 atravessou 5 dias (`POSITION_CARRIED`) | PASS |
| C25 | Fechamento rejeitado | não registra "fechado" | rejeição não reproduzível no tester | NOT RUN |
| D26 | Meta desligada | sem bloqueio | S1: nenhum evento de meta | PASS |
| D27 | Meta só realizado | soma realizada | não executado | NOT RUN |
| D28/D29 | Meta realizado+flutuante, fechar | fecha e bloqueia o dia | S5: `DAILY_TARGET_HIT` 103,00 ≥ 100 → `EXIT_CONFIRMED`; 22 horários `SKIPPED_DAILY_TARGET` | PASS |
| D30 | Meta sem fechar | só bloqueia | não executado | NOT RUN |
| D31 | Duas instâncias, mesmo magic | meta combinada | precisa de terminal real | NOT RUN |
| D32 | Reinício após meta | bloqueio permanece | persistido em GlobalVariable; não testado | NOT RUN |
| E34 | Retcode de rejeição | classificado como rejeitado | nenhuma rejeição ocorreu nos testes | NOT RUN |
| E35 | Posições manuais/outro magic | não geridas | lógica filtra símbolo+magic; não testado | NOT RUN |
| E36 | Netting | documentado | aviso no INIT e neste README | PASS (doc) |
| E37 | Estado entre backtests | não contamina | S1 rodado 3 vezes com o mesmo resultado (7 entradas); prefixo `B3AT_` apagado no início/fim | PASS |
| E38 | CSV | eventos com data/hora e motivo | 147 linhas, 29 colunas em todas, schema `B3A-1` | PASS |
| — (v1.01) | Sexta até 12:30 inclusive | 12:30 entra; 12:31, 13:00, 13:50, 14:20 bloqueados; posição não fecha no corte | S12 (sexta 16/10): 12:30 executou, 12:31 e 13:00 → `SKIPPED_FRIDAY_CUTOFF`; na quinta 15/10 os mesmos horários executaram. S1/S11: 13:50 e 14:20 de sexta bloqueados; a posição de 09:05 só fechou às 17:30 | PASS |
| — (v1.02) | Soma WIN sem TP | 6 entradas/dia, todas fechadas às 17:30 | S13: 42 entradas (6×7 dias), 42 fechamentos `FORCE_CLOSE` | PASS |
| — (v1.02) | Soma WDO com vendas na agenda | compras somam, vendas ignoradas | S14: 33 entradas de compra, 14 `SKIPPED_OPPOSITE_POSITION` (09:10/10:50) | PASS |
| — (v1.02) | Soma + TP 100 pts no preço médio | grupo fecha junto | S15 15/10: médio 208252,5, bid 208355 → 2 posições fechadas (+73 e −32 = +41, = 2 × 102,5 pts × R$0,20) | PASS |
| — (v1.02) | Teto de 3 contratos | 4º horário bloqueado | S16: `SKIPPED_MAX_CONTRACTS` "3 abertos + 1 > limite 3" | PASS |
| — (v1.02) | Regressão com soma desligada | igual à v1.01 | S1/S2/S5/S11: mesmos números de entradas/saídas da v1.01 | PASS |
| — (v1.02) | Limite pela margem | bloqueia sem margem | tester da Clear reporta margem 0; não exercitado | NOT RUN |
| — | Horário inválido (`9:05`) | INIT falha | `INIT_ERROR: WDO COMPRA: valor inválido '9:05'` | PASS |
| F39–F42 | Conta demo | — | mercado fechado (domingo); nada operado em demo | NOT RUN |

## Pendências antes de conta real

1. Rodar em **demo da Clear** por alguns pregões e conferir: horário do servidor = Brasília (`INIT_CLOCK`), entradas no segundo certo, fechamento 17:30.
2. Reiniciar o terminal logo após um horário executado e confirmar que não duplica (B11/E33/D32).
3. Validar o **TP no servidor** em demo (se dispara no preço certo com `last` real) ou desligá-lo.
4. Conferir com a corretora: contrato/vencimento, tick, valor do ponto, corretagem e emolumentos (não entram no lucro realizável).
5. Testar duas instâncias (WIN + WDO) com o mesmo magic para a meta combinada.
