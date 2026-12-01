# WIN_QuantumFlux_HFT: versões

| Arquivo | Versão | Magic | Comentário | CSV (Telemetry_HFT) | Estado |
|---|---|---|---|---|---|
| `WIN_QuantumFlux_HFT_v301.mq5` | 3.01 | 882026 | QFluxHFT | QFluxWIN_<símbolo>_… | trava de ordem em andamento na conta real; compilado, sem teste na real |
| `WIN_QuantumFlux_HFT_ALAV.mq5` | ALAV-1.00 | 26113001 | QFluxA | QFluxWINA_<símbolo>_<magic>_… | compilado 0/0 na Clear (30/11/2026), **nunca testado** |
| `WIN_QuantumFlux_HFT_REC.mq5` | REC-1.00 | 26113002 | QFluxR | QFluxWINR_<símbolo>_<magic>_… | compilado 0/0 na Clear (30/11/2026), **nunca testado** |

As três ficam na pasta `MQL5\Experts` da Clear (raiz, junto da v3.01) e neste projeto. Nas duas versões novas, sinais, estratégias, saídas e a trava da v3.01 são os mesmos. Os presets `QFLUX_WIN_M1_*` funcionam nelas (os nomes dos inputs não mudaram), mas o magic do preset substitui o padrão.

## ALAV-1.00: alavancagem (menu 8)

| Input | Padrão | O que faz |
|---|---|---|
| `InpLevMode` | APOS VENCEDORA | **FIXO** = InpContracts sempre. **APOS VENCEDORA** = +passo depois de cada operação com lucro líquido > 0; perda volta à base; para no teto. **A CADA ORDEM** = +passo a cada entrada executada, ganhando ou perdendo; passou do teto, volta à base. |
| `InpContracts` | 1 | base (início da escada) |
| `InpLevStep` | 1 | passo |
| `InpLevMaxContracts` | 10 | teto por entrada |
| `InpLevResetOnDay` | true | volta à base no primeiro tick de um dia novo (recarga no mesmo dia não zera) |
| `InpLevCheckMargin` / `InpLevMarginMode` / `InpLevMarginUsePct` | on / volta à base / 90% | se o nível não couber na margem livre: volta à base ou usa o máximo que cabe. Recusa NO_MONEY da corretora também volta à base. |
| `InpLevUseManualMargin` / `InpLevManualMarginPerCtr` | off / R$ 150 | margem por contrato digitada, se a corretora não informar |

- O nível fica em GlobalVariable `QFXA_<símbolo>_<magic>_LEV`. No testador começa sempre na base.
- O resultado da operação para a escada vem do histórico da posição (lucro + comissão + swap + taxa).
- O painel LZ mostra `ESCADA x/10`, a próxima entrada e o motivo da última mudança. O CSV registra os eventos `LEVERAGE`.
- **Risco:** no teto, cada ponto vale 10×. Sem stop, uma operação presa perde 10× mais. **A perda diária (R$ 300) e o stop em R$ não crescem com a escada:** com 10 contratos, R$ 300 são só 150 pts. Ajuste-os ao teto.

## REC-1.00: sem alavancagem, com recovery por cesta (menus 8 e 9)

Toda entrada usa InpContracts. Se a posição andar `InpRecStepPts` contra o preço da última perna, abre outra perna **na mesma direção** com InpContracts × multiplicador^nível.

| Input | Padrão | Observação |
|---|---|---|
| `InpRecEnable` | true | só em conta HEDGING; em netting desliga sozinho e o EA vira a v3.01 |
| `InpRecStepPts` | 150 | distância contra a ÚLTIMA perna |
| `InpRecMultiplier` | 2 | pernas 1, 2, 4, 8… |
| `InpRecMaxLevels` | 3 | pernas além da 1ª entrada |
| `InpRecMaxBasketContracts` | 15 | teto somado (1+2+4+8 = 15) |
| `InpRecTargetPts` / `InpRecPullbackPts` | 40 / 10 | com 2+ pernas, a cesta sai quando o preço médio ganha 40 pts e depois recua 10 do pico (sai com pelo menos +30 sobre o médio). Recuo 0 = fecha no alvo. |
| `InpRecDisableLossExits` | true | desliga as saídas por PREJUÍZO da 1ª perna (invalidação de tese, estagnação, tempo máximo no negativo) para a cesta poder trabalhar. As saídas no lucro continuam. |
| `InpRecNoNewLegAfter` | 17:00 | sem pernas novas depois desse horário |
| `InpRecRequireFlow` | false | só abre perna com o delta rápido a favor |
| Menu 9: `InpRecUseBasketStopPts` / `InpRecUseBasketStopMoney` | **off** (600 pts / R$ 500) | stop da cesta sobre o preço médio ou o flutuante somado |

- Exige `InpMaxPositions = 1`, ou seja, uma cesta por vez.
- A cesta é recalculada das posições abertas a cada tick: uma recarga não perde o estado.
- Usa a mesma trava de ordem em andamento da v3.01 e não abre perna enquanto há fechamento pedido.
- O fechamento compulsório (`InpForceCloseTime`) fecha a cesta inteira.
- Com 2+ pernas, o stop por perna da v3.01 (`InpMaxLossPoints`) não vale. Só valem os stops da cesta.
- O painel LZ mostra `RECOVERY n/3` com a cesta, o preço médio e os pontos. O CSV registra `REC_LEG_*`, `REC_TARGET_ARMED` e `REC_BASKET_CLOSE`.
- **Risco (martingale):** a exposição cresce quando o mercado vai contra. Numa tendência de mais de 450 pts sem volta, a cesta chega a 15 contratos e só sai no alvo ou no fechamento compulsório (17:35). Com o médio a uns 300 pts de distância, isso dá cerca de R$ 900 por cesta, e mais se continuar. Valores de 150/×2/3/15/40 são escolha minha, não do operador, e não foram testados.

## O que falta

Nenhuma das duas foi rodada (nem testador nem demo). Antes de usar: backtest no WINZ26 comparando contra a v3.01 com o mesmo preset; olhar operação por operação (pior cesta, pior escada); depois demo.

## WIN_QuantumFlux_HFT_v301_TRAVA (01/12/2026)

Cópia do v301 com duas entradas novas: `InpServerBreakEven` (desligada por padrão) põe o stop na corretora no 0x0 depois que a trava de lucro arma; `InpServerBreakEvenOffsetPts` desloca esse stop.

Teste no tester da Clear, ticks reais de 26, 27 e 30/11, 1 contrato, custo de R$0,50 por operação:

| Versão | Operações | Com custo | Chegaram a +15 pts e fecharam negativas |
|---|---|---|---|
| v301 original (arma +20, piso +10) | 5.571 | +6.210 | 662 (−R$7.425) |
| TRAVA com os mesmos ajustes | 5.604 | +6.194 | 704 (−R$7.815) |
| B: arma +15, piso +5 | 6.611 | +6.010 | 576 (−R$5.652) |
| C: arma +15, piso +10 | 6.398 | +5.843 | 638 (−R$7.223) |
| D: arma +10, piso +5 | 7.283 | +5.670 | 408 (−R$4.626) |
| E: B com stop 0x0 na corretora | 6.921 | +7.154 | 586 (−R$5.845) |

- Nenhuma versão garante saída no 0x0.
- Original e TRAVA com os mesmos ajustes não deram resultado idêntico (número de operações diferente). A repetição ainda não foi feita: **não usar em conta real antes disso**.
- E não é confiável: o tester da Clear simula mal stop na corretora. Falta conferir na demo.
- Sem stop de servidor inicial; a saída por perda máxima (200 pts) e o limite diário continuam como no preset.
