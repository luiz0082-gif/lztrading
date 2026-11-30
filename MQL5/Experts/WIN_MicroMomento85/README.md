# WIN_MicroMomento85_ALAV_REC 1.00: alavancagem + recovery (16/11/2026)

Arquivo separado: `WIN_MicroMomento85_ALAV_REC.mq5`, base ALAV 1.02. Usa magic `20261119`, comentário `MM85R` e CSV `MM85R_*`, então não se mistura com as outras versões. O ALAV sem recovery continua igual.

**Como o recovery funciona** (menu 07, ligado, vale para todas as entradas):
- **Cesta:** a posição original e as entradas de recovery do mesmo lado formam uma cesta.
- **Gatilho:** se o preço andar **300 pts contra a última entrada** da cesta, o EA entra de novo no mesmo lado. O volume de cada nível é `InpRecBaseContracts` (1) × 2^nível: +2, +4, +8.
- **Limites:** até **3 entradas de recovery** por cesta e **25 contratos** na cesta (a entrada original conta). Só **1 cesta em recovery por vez** (`InpRecMaxBaskets`), para não multiplicar as presas ao mesmo tempo. Também vale o teto de 30 contratos abertos somados da escada.
- **Saída da cesta:** quando o **preço médio** da cesta tiver **+50 pts**, com o mesmo recuo colado (arma +10, recuo 15, folga 5). O alvo da entrada original deixa de valer.
- **Stop:** com stop ligado, vale para a cesta inteira, medido a partir do preço médio (pontos e dinheiro). O stop por tempo não se aplica a cestas.
- **Escada de contratos:** as saídas de cestas em recovery **não mexem na escada**. O recovery também respeita a conferência de margem; se não couber, não entra e registra `RECOVERY_CAP`.
- **Entradas novas:** as posições de recovery contam nos limites de 6 posições abertas e 3 por lado, então reduzem as entradas novas do HFT enquanto a cesta existe.
- **Sem recovery nos últimos 30 min** antes do fechamento nem depois das 17:00. **Às 17:30 tudo fecha**, com lucro ou prejuízo.
- **Conta netting:** o recovery fica desligado, porque as entradas se fundiriam na mesma posição.
- **Reinício:** o nível é gravado antes do envio, então recarregar o EA não duplica a entrada.

**Risco:** uma cesta cheia chega a 25 contratos. Com o preço médio a −1.000 pts às 17:30, isso é uma perda de **R$ 5.000** numa operação, fora a escada de entradas novas. O stop da cesta, ligado a 750 pts da média, limita isso, mas realiza a perda.

**Preset:** `presets/WIN_MicroMomento85_ALAV_REC_SEMMETA_SL750_ESCADA10.set` (seus melhores ajustes: escada por entrada, teto 10, stop de 750 pts e sem meta, mais o recovery padrão).

**Status:** compilado com 0 erros e 0 avisos (MetaEditor da Clear). **Não testado.** O preset não foi verificado em tester.

# WIN_MicroMomento85_ALAV 1.02: stop que aperta com o tempo (16/11/2026)

Menu 08, **desligado por padrão** (`InpSLTimeTighten`). Ligado, o stop por pontos cai em degraus conforme a posição fica aberta: depois de `InpSLStage1Min` (10) minutos passa a `InpSLStage1Pts` (300), e depois de `InpSLStage2Min` (30) minutos passa a `InpSLStage2Pts` (150). Nunca fica mais largo que o stop base. Motivos no log: `SL_TEMPO_1` e `SL_TEMPO_2`. Desligado, o comportamento é idêntico ao da 1.01. A 1.01 ficou em `WIN_MicroMomento85_ALAV_v101_backup.mq5`.

**Teste na cópia isolada `C:\ClearMM_Tester`** (WINZ26, 01/10 a 13/11, depósito de R$ 700, escada por entrada, teto 10, sem meta, sem custos). A base de ticks da cópia **não é idêntica à do terminal do usuário** (controle com stop 750: R$ 31.925 na cópia contra R$ 37.154 no terminal do usuário). Por isso só vale a comparação entre os testes da cópia:

| Teste | Lucro | Queda | Dias +/− | Presas 17:30 |
|---|---|---|---|---|
| C0 stop 750, sem tempo | R$ 31.925 | R$ 16.707 | 16/14 | 10 |
| C1 stop 600, sem tempo | R$ 26.863 | R$ 14.322 | — | — |
| V1 750, 10 min → 300, 30 min → 150 | R$ 5.060 | R$ 15.911 | 14/16 | 0 |
| V2 750, 10 min → 300 | R$ 5.520 | R$ 16.100 | 14/16 | 0 |
| V3 750, 5 min → 300, 20 min → 150 | R$ 9.133 | R$ 20.218 | 14/16 | 0 |
| V4 750, 10 min → 500, 30 min → 250 | R$ 18.485 | R$ 10.984 | 15/15 | 0 |
| V5 600, 10 min → 300, 30 min → 150 | R$ 18.305 | R$ 10.466 | 18/12 | 0 |

**Conclusão: o stop por tempo não melhora o resultado.** Zera as presas de 17:30, mas realiza como perda posições que ainda voltariam, e o lucro cai de 32% a 84%. A razão lucro/queda fica igual ou pior que a do controle. Ficou implementado e desligado.

# WIN_MicroMomento85_ALAV 1.01: margem (16/11/2026)

Antes de cada entrada, o EA confere se o nível da escada cabe na **margem livre**. Usa no máximo `InpLevMarginUsePct` = 90% da margem livre.
- **Cálculo da margem:** vem da corretora (`OrderCalcMargin`). Se ela não informar, dá para ligar a margem manual por contrato (`InpLevUseManualMargin`, R$ 150).
- **Nível não cabe** (`InpLevMarginMode`):
  - **Volta para 1 (padrão):** a escada volta à base e entra com 1 contrato.
  - **Usa o que cabe:** entra com o maior número de contratos que cabe (ex.: 10 não cabe → entra com 7).
- **Recusa da corretora:** se a corretora recusar a ordem por falta de dinheiro (`NO_MONEY`), a escada também volta para 1.
- **Nem 1 contrato cabe:** a entrada é bloqueada (`SEM_MARGEM_NEM_PARA_BASE`).
- **Log:** `MARGIN_FALLBACK` mostra quantos contratos não couberam, quanto precisava e quanto havia livre.
- **Limite conhecido:** no tester da Clear o `OrderCalcMargin` devolveu 0 em testes anteriores. Nesse caso a conferência deixa passar, e só a recusa da corretora ou a margem manual funcionam.
- **Status:** compilado com 0 erros e 0 avisos, **não testado**. A 1.00 ficou em `WIN_MicroMomento85_ALAV_v100_backup.mq5`.

# WIN_MicroMomento85_ALAV 1.00: com alavancagem (16/11/2026)

Arquivo separado: `WIN_MicroMomento85_ALAV.mq5`. É a base v1.01 mais o menu **06 ALAVANCAGEM**.
- Usa magic `20261118`, comentário `MM85A` e CSV `MM85A_*`, então não se mistura com a versão sem alavancagem.
- **Tipos** (`InpLevMode`, cada operador escolhe):
  - **FIXO:** `InpContracts` em toda entrada.
  - **ESCADA APÓS GANHO** (padrão): cada saída com lucro sobe `InpLevStep` (1) na próxima entrada, até o teto. A saída sem lucro volta para a base.
  - **ESCADA POR ENTRADA:** cada entrada sobe o passo e volta à base quando passa do teto.
  - **PELO SALDO:** 1 contrato a cada `InpLevBalancePerCtr` (R$ 5.000) de saldo.
- **Tetos:** **10 contratos por entrada** (`InpLevMaxContracts`) e **30 contratos abertos somados** (`InpMaxOpenContracts`). Uma entrada que passaria do teto de abertos é bloqueada.
- **Estado da escada:** fica gravado (`LEV`), então recarregar o EA não zera. Volta à base no início de cada dia (`InpLevResetOnDay`).
- **Log e painel:** o log registra `LEVERAGE` a cada mudança de nível. O painel mostra o tipo, os contratos da próxima entrada e os abertos/teto.
- **Risco:** uma presa de −1.650 pts com 10 contratos = **−R$ 3.300**. Com 30 abertos somados, a perda pode passar disso.
- **Preset:** `presets/WIN_MicroMomento85_ALAV_META300_ESCADA10.set` (base META300 + escada após ganho, teto 10).
- **Status:** compilado com 0 erros e 0 avisos. **Não testado**, e o preset **não foi verificado**: o usuário opera ao vivo no terminal da Clear.

# WIN_MicroMomento85 v1.01

## v1.01 (16/11/2026): meta diária pelo realizado

**O problema:** no teste do usuário de 01/10, o realizado passou de R$ 300 e o EA continuou abrindo operações. A meta somava realizado + flutuante, e 5 posições presas (cerca de −R$ 1.650 às 15:20) deixavam o total abaixo da meta.

**Agora:**
- **O realizado sozinho sempre bate a meta:** bloqueia novas entradas e registra `DAILY_TARGET_HIT`.
- **`InpDailyTargetFloating` (false):** deixa a meta bater também por realizado + flutuante.
- **`InpDailyTargetCloseOpen` agora nasce false.** Ligado, fecharia as presas no prejuízo assim que a meta batesse. Desligado, as abertas seguem até o alvo ou até 17:30.
- **Painel:** mostra "Meta R$ X pelo realizado: faltam R$ Y / BATIDA".
- **Backup:** a v1.00 ficou em `WIN_MicroMomento85_v100_backup.mq5`.

**Atenção no testador:** ele guarda os inputs da rodada anterior. Confira `InpDailyTargetCloseOpen` antes de rodar.

**Teste do usuário, 01/10, v1.00, visual, parado às 15:20:**
- 113 entradas: 102 vendas e 11 compras.
- 108 saídas, todas com lucro: +R$ 1.000.
- 5 presas, de −1.570 a −1.750 pts cada. As 3 compras das 09:50 foram contra a queda do dia.

HFT de micro momento no WIN. Só opera **dentro de janelas de 15 minutos** que começam nos horários do estudo (`docs/relatorios/WIN-TABELA-COMPLETA-2026-10-20.docx`). Os dois horários das 11:45 viram uma janela só.

| Janela | Janela | Janela |
|---|---|---|
| 09:15–09:30 | 09:45–10:00 | 10:00–10:15 |
| 11:45–12:00 | 12:00–12:15 | 12:30–12:45 |
| 13:45–14:00 | 14:15–14:30 | 14:45–15:00 |

> **Não há evidência de lucro.** EA novo, não testado. As janelas vêm do estudo de alvo por horário, que mediu outra coisa (alvo em uma entrada), não micro momento.

## Sinal (menu 03), a cada tick

- **Preço:** usa o meio entre bid e ask.
- **Compra:** nos últimos **2.000 ms** o preço subiu **≥ 25 pts** (5 ticks), com **≥ 5 ticks**, e nos últimos **500 ms** subiu **≥ 5 pts**. Ou seja, o movimento continua.
- **Venda:** o mesmo, para baixo.
- **Intervalo:** pelo menos **2.000 ms** entre entradas.
- **Lados:** compra e venda (`InpSides`). Também dá para escolher só compra ou só venda.

## Entradas (menus 02 e 05)

- **Janelas:** só dentro de uma janela ativa e antes das 17:00.
- **Fim da janela:** só para **novas** entradas. As posições abertas continuam até o alvo.
- **Limites:**
  - até **6 posições abertas** ao mesmo tempo, **3 por lado**;
  - até **40 entradas por janela**, contagem que sobrevive a reinício.
- **Conta netting:** uma posição por vez, e um sinal oposto não inverte a posição.
- **Spread máximo:** 10 pts. **Cotação velha:** acima de 5 s, bloqueia.

## Saídas (menu 06)

- **Alvo mínimo de 30 pts por entrada.** Quando passa do alvo por 10, o piso trava. Depois segue com **recuo colado de 15 pts**, e a ordem sai 5 pts antes do piso.
- **TP por dinheiro:** desligado.
- **Stop loss (menu 07):** **desligado**. Quando ligado, tem pontos (300) e dinheiro (R$ 60), cada um com sua chave.
- **Meta diária (menu 08) e perda diária (menu 05):** implementadas e desligadas.
- **Fechamento do pregão (menu 09):** às **17:30 tudo fecha**, sem chave para desligar. Fecha antes se a sessão terminar mais cedo. Posição de dia anterior fecha assim que o EA rodar.
- **Filtro de salto anormal (500 pts):** essa cotação não arma o piso nem dispara saída.

## Risco

- **Sem stop:** uma entrada a favor do momento que reverte fica aberta até voltar ao alvo ou até 17:30.
- **Acúmulo:** até 6 posições podem acumular contra.
- **Saídas virtuais:** as saídas são do EA, então com o terminal desligado nada fecha.
- **Ticks em tempo real:** o `OnTick` pode pular ticks quando o terminal está ocupado.
- **Tester:** o resultado depende da qualidade dos ticks do testador.

## Log

- **CSV:** `MQL5\Files\WIN_MicroMomento85\MM85_<símbolo>_<magic>_<aaaamm>.csv`, schema `MM85-1`, com MFE, MAE e segundos por saída.
- **Detalhe do sinal:** cada entrada grava o deslocamento, a janela, o número de ticks e o trecho final.
- **Sinais bloqueados:** `InpLogSignals` (desligado) registra os bloqueios.
- **Painel:**
  - janela ativa e contagem de entradas;
  - momento ao vivo e último bloqueio;
  - posições com pico e piso;
  - resultado do dia.

## Status

| Etapa | Situação |
|---|---|
| Compilado | v1.00 e v1.01: 0 erros, 0 avisos (MetaEditor da Clear, 16/11/2026) |
| Tester | v1.00: só 01/10, rodado pelo usuário no visual; v1.01 não testada |
| Demo | não |

Instalado só no terminal da Clear: `...\698B86206820B42976F30D28CAC50412\MQL5\Experts\WIN_MicroMomento85\`.
