# WIN_Horarios85 v1.02 (e versão REC com recovery)

## WIN_Horarios85_REC 1.00: com recovery (martingale), 15/11/2026

Arquivo separado: `WIN_Horarios85_REC.mq5`. A v1.02 sem recovery continua igual.
- Usa magic `20261116` e comentário `H85R`, então não se mistura com a v1.02.
- O CSV é `H85R_<símbolo>_<magic>_<aaaamm>.csv`.

**Como funciona** (menu 08 RECOVERY, ligado, vale para todas as operações):
- **Cesta:** cada horário abre uma cesta.
- **Novas entradas:** se o preço andar **300 pts contra a última entrada** (`InpRecStepPts`), o EA entra de novo **no mesmo lado**. Os contratos seguem contratos × 2^nível (`InpRecMultiplier`): 1 → +2 → +4 → +8.
- **Limites:** até **3 entradas extras** (`InpRecMaxLevels`) e **15 contratos** na cesta (`InpRecMaxTotalContracts`).
- **Saída com recovery:** quando o **preço médio** tiver **+50 pts** (`InpRecTargetPts`, nunca abaixo do piso de 50), com o mesmo recuo colado. Sem recovery, a saída continua sendo o alvo do horário.
- **Corte de novas entradas:** nenhuma entrada de recovery depois das 17:00 nem nos 30 min antes do fechamento.
- **17:30:** a cesta inteira fecha, com o resultado que tiver. Não há chave para desligar.
- **Nível sem duplicar:** o nível é gravado antes do envio, então reiniciar o EA não duplica a entrada. Se a corretora rejeitar, o nível é desfeito e o EA tenta de novo no próximo passo.
- **Conta netting:** a cesta é a própria posição, e o preço médio vem da corretora.

**Risco:** sem stop, a exposição cresce justamente quando o preço vai contra.
- Cesta completa: 15 contratos. Com o médio a −1.000 pts às 17:30, a perda é **−R$ 3.000** numa única operação.
- Vários horários podem estar em recovery ao mesmo tempo.
- Considere ligar a perda diária (menu 06).

**Status:** compilado com 0 erros e 0 avisos no MetaEditor da Clear.

**Teste WINZ26, 01/10–13/11/2026** (plataforma do usuário, R$ 50 mil, sem custos, padrões acima). Saída em `tools/h85/out/D_REC100_WINZ26/`.

| | v1.02 sem recovery | **REC 1.00** |
|---|---|---|
| Operações (cestas) | 269 | 269 cestas, 367 ordens |
| Resultado | +R$ 2.093 | **+R$ 11.604** |
| PF | 1,59 | 2,58 |
| Dias + / − | 22 / 8 | **29 / 1** |
| Pior dia | −R$ 488 | **−R$ 2.564** (23/10) |
| Drawdown | — | R$ 3.409 |
| Cestas fechadas às 17:30 | 19 | **1** |

- **Cestas por nível:**
  - sem recovery: 206 cestas, +R$ 4.619;
  - nível 1: 40 cestas, +R$ 2.184;
  - nível 2: 11 cestas, +R$ 1.320;
  - nível 3 (15 contratos): 12 cestas, +R$ 3.481.
- **Só uma cesta perdeu de verdade:** 23/10, 14:15 venda, com os 3 níveis e 15 contratos. Fechou às 17:30 com **−R$ 3.202**.
- **Perfil típico de martingale:** quase todas as cestas ganham pouco, e uma perde o equivalente a semanas de ganho.

## v1.02 (15/11/2026)

- **Filtro de salto anormal** (menu 05, `InpUseJumpFilter` = true, `InpMaxJumpPts` = 500):
  - Uma cotação que pula mais de 500 pts desde a anterior não vira pico, não arma o piso e não dispara saída. Fica registrada como `QUOTE_IGNORED`.
  - Se a cotação seguinte confirmar o nível, ela passa a valer.
  - O fechamento do pregão e a saída de posição de dia anterior não passam pelo filtro.
- **Coluna `segundos` do CSV corrigida:** era sempre 0 na v1.01. Agora usa o horário em milissegundos dos deals de entrada e de saída; −1 = não medido.
- **Compilado:** 0 erros, 0 avisos (MetaEditor da Clear).
- **Teste WINZ26, 01/10–13/11/2026** (plataforma do usuário, 1 contrato, R$ 50 mil, sem custos): **+R$ 2.093**, 269 operações, PF 1,59, 22 dias + / 8 −, pior dia −R$ 488.
  - Idêntico à v1.01: o filtro não disparou nenhuma vez no WINZ26 (0 `QUOTE_IGNORED`).
  - Segundos por operação: mínimo 5 s, mediana 136 s, máximo 27.900 s (presa até 17:30).
- **Testes:** só no **WINZ26**, o gráfico da corretora. O WINZ26_R não é usado (decisão do usuário).
- A v1.01 ficou em `WIN_Horarios85_v101_backup.mq5`.

## v1.01 (15/11/2026)

- **Folga de saída** (`InpExitBufferPts` = 5): a ordem sai 1 tick antes do piso. Assim, um salto de 1 tick ainda executa no piso. A trava passa a armar em alvo + 10 (`InpArmPts`).
- **MFE/MAE** por operação no `EXIT_CONFIRMED` (CSV schema `H85-2`).
  - A coluna `segundos` saiu sempre 0, **por um defeito**; corrigir na próxima versão.
- **Horário repetido:** a cotação é conferida antes de decidir a tendência.
- A v1.00 ficou em `WIN_Horarios85_v100_backup.mq5`. Runner em `tools/h85/run_h85.py` e análise em `tools/h85/analyze.py`.

### Testes na plataforma do usuário

Condições: Clear demo, 1 contrato, R$ 50 mil, sem custos, 11 ms, inputs padrão. Saídas em `tools/h85/out/`.

| Teste | Ticks | Dias | Ops | Resultado | Dias +/− | Pior dia |
|---|---|---|---|---|---|---|
| v1.00 (usuário) WINZ26 01/10–13/11 | 76% gerados pelo tester | 30 | 269 | +R$ 1.694 | 22/8 | −536 |
| **B** v1.01 WINZ26 01/10–13/11 | 76% gerados | 30 | 269 | **+R$ 2.093** | 22/8 | −488 |

O teste no símbolo customizado WINZ26_R foi **descartado pelo usuário** e não vale como referência.

Resultados do teste **B (WINZ26)**:
- **Recuo colado:** contra um TP fixo no alvo, ganhou +6.950 pts (+R$ 1.390).
- **Fechamento das 17:30 sem alvo:** 19 operações, −17.835 pts. É a maior perda.
- **Saídas por recuo abaixo de 50 pts:** 13, contra 24 da v1.00.
- **Stop simulado pelo MAE:**
  - **Nenhum stop de 100 a 1.500 pts melhora.** Pioram de −1.880 a −8.945 pts.
  - Só 2.000 pts (corta as 3 piores) dá +500 pts.
  - MAE das vencedoras: mediana −80, P90 −470, P95 −750, pior −1.725.

EA de entradas agendadas no WIN. Usa os 10 horários do relatório `docs/relatorios/WIN-TABELA-COMPLETA-2026-10-20.docx` em que o alvo mínimo foi tocado em 85% ou mais dos dias e a média ficou positiva.

> **Não há evidência de lucro.** No estudo (673 pregões, 2024–2026), a média desses 10 horários ficou entre +1,9 e +12,2 pts por operação, já com 10 pts de custo. Isso é ruído perto do custo, e foram escolhidos depois de olhar 117 candidatos (risco de seleção). Os dias sem alvo perderam de −250 a −2.000 pts em média.

## Agenda padrão (todos ativos)

| # | Horário | Lado | Alvo mínimo | % alvo no estudo |
|---|---|---|---|---|
| 1 | 09:15 | Compra | 150 | 90,2% |
| 2 | 09:45 | Venda | 50 | 96,9% |
| 3 | 10:00 | Venda | 50 | 96,9% |
| 4 | 11:45 | Compra | 100 | 90,5% |
| 5 | 11:45 | Venda | 50 | 95,4% |
| 6 | 12:00 | Compra | 100 | 88,9% |
| 7 | 12:30 | Compra | 50 | 95,2% |
| 8 | 13:45 | Venda | 100 | 86,5% |
| 9 | 14:15 | Venda | 100 | 85,3% |
| 10 | 14:45 | Venda | 100 | 85,1% |

Cada horário é uma operação independente, com alvo próprio. Em conta **netting** só cabe uma posição por vez: um horário com posição aberta é pulado (`NETTING_POSICAO_ABERTA`).

## Horários iguais (11:45)

Quando dois horários ativos caem no mesmo minuto, o EA mede a tendência em **barras M1 já fechadas**, sem olhar o futuro, e executa só o lado a favor. O outro fica como `outro lado escolhido`.
- Padrão `MOMENTUM 30 min`: fechamento da barra anterior menos o fechamento de 30 minutos antes. Positivo → compra; negativo → venda.
- Alternativas: EMA 9/21 em M1, ou preço contra a abertura do dia.
- Sem tendência (movimento ≤ `InpTrendMinPts`): pula o horário por padrão. Também dá para escolher compra ou venda fixa.

Horário único executa sem análise.

## Saída com lucro (menu 07)

1. A operação espera o **alvo mínimo do horário** (50, 100 ou 150 pts). Nenhum alvo fica abaixo do piso `InpMinExitPts` = 50.
2. Quando o preço passa do alvo por `InpArmPts` (5 pts = 1 tick), o **piso trava** no alvo mínimo.
3. Daí em diante o piso sobe com o pico: **piso = máx(alvo mínimo, pico − 25 pts)**. A saída acontece quando o preço volta ao piso.
4. Exemplo, alvo 50: o preço vai a 55 → piso 50. Vai a 120 → piso 95. Volta a 95 → sai com +95.

O pico e o alvo de cada posição ficam gravados (GlobalVariable). Reiniciar o EA não zera o piso.

Também há TP fixo por pontos e TP por dinheiro por operação, ambos desligados. O TP em R$ não pode ser menor que o valor do piso de 50 pts; nesse caso o EA não inicia.

**Limites do piso:** o piso é virtual, ou seja, o EA envia a ordem a mercado.
- Com o terminal desligado, nada fecha.
- Se o preço saltar vários ticks de uma vez, a saída pode executar abaixo do piso.
- Lucro em pontos é medido no preço executável: bid na compra, ask na venda.

## Stop loss (menu 08): desligado

`InpUseStopLoss=false`. Quando ligado, cada tipo tem chave própria:
- por pontos (1000)
- por dinheiro por operação (R$ 200)
- opção de gravar o stop por pontos no servidor (`InpSLServerSide`, desligada; no tester da Clear o stop no servidor dispara errado pelo `last`)

## Meta e risco

- **Meta diária (menu 09):** desligada. Ligada, soma realizado + flutuante (ou só realizado), bloqueia novas entradas e fecha as abertas, se configurado.
- **Perda diária (menu 06):** desligada, R$ 300 quando ligada. Bloqueia e fecha.
- **Máximo de posições abertas:** desligado.
- **Custo extra:** `InpExtraCostPerSide` é o custo por contrato por lado, para meta e perda.
- Lucro e flutuante são calculados no bid/ask × valor do tick, não pelo `POSITION_PROFIT`, que na B3 usa o `last`.

## Fechamento do pregão (menu 10): sempre ativo

- **17:30:** todas as posições do EA são fechadas, sem opção de desligar.
- **Sessão mais curta:** se a corretora informar fim de sessão mais cedo, fecha 10 minutos antes (`InpUseSessionEnd`).
- **Posição de dia anterior:** se o terminal estava desligado no fechamento, é fechada assim que o EA rodar (`DIA_ANTERIOR`).
- **Novas entradas:** nenhuma depois das 17:00 ou do horário de fechamento.

## Entradas

- **Horário:** só no HH:MM do servidor, com tolerância de 5 s. Passou disso, o horário expira e o EA **nunca entra atrasado**.
- **Uma tentativa por horário por dia.** O estado é gravado antes do envio. Reiniciar não reenvia. Resultado ambíguo também não reenvia.
- **Retcode verificado:** recotação ou preço mudado tentam de novo dentro da tolerância. Rejeição é registrada.

## Log e CSV

- **Print:** `H85 | EVENTO | ...`
- **CSV:** `MQL5\Files\WIN_Horarios85\H85_<símbolo>_<magic>_<aaaamm>.csv`, schema `H85-1`.
- **Eventos:** `INIT*`, `ORDER_REQUESTED/OK/RETRY/REJECTED/AMBIGUOUS`, `ENTRY_FILLED`, `ENTRY_BLOCKED`, `TREND_CHOSEN/NOT_CHOSEN`, `SKIPPED*`, `EXIT_SENT/REJECTED/CONFIRMED` (com motivo: `RECUO_COLADO pico/piso`, `ALVO_MINIMO`, `TP_*`, `SL_*`, `META_DIARIA`, `PERDA_DIARIA`, `FECHAMENTO_PREGAO`, `DIA_ANTERIOR`, `EXTERNO`), `DAILY_TARGET_HIT`, `DAILY_LOSS_HIT`, `DAY_ROLL`.

O painel em texto mostra:
- o estado, o resultado do dia, a meta e o limite de perda, se o stop está ligado e o horário de fechamento;
- cada horário com o seu status;
- a decisão de tendência;
- cada posição com pontos, R$, pico e piso.

## Status

| Etapa | Situação |
|---|---|
| Código | v1.01 |
| Compilado | **0 erros, 0 avisos** (v1.00 e v1.01, MetaEditor da Clear, 15/11/2026) |
| Testado no Strategy Tester | v1.01: 2 testes (ver acima) |
| Demo | **NÃO** |

Instalado em `%APPDATA%\MetaQuotes\Terminal\698B86206820B42976F30D28CAC50412\MQL5\Experts\WIN_Horarios85\`.

## Pendências

1. **Teste funcional no tester da Clear** (ticks reais, WINZ26 ou WIN$N). Conferir:
   - entradas no segundo certo;
   - escolha das 11:45;
   - piso e recuo;
   - fechamento às 17:30;
   - reinício sem duplicar.
2. **Teste de resultado no período fora do estudo** (depois de 19/10/2026), com custo real.
3. **Demo:** horário do servidor = Brasília (`INIT_CLOCK`), fechamento confirmado.
