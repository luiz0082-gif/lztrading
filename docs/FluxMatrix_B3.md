# FluxMatrix B3 v3.00

Adaptação do FluxMatrix PRO v2.11 para futuros da B3 (foco WIN e WDO). **A lógica de sinal, o grid de recovery, o TP e o trailing são os mesmos do PRO.** Só mudou o que a B3 exige.

Arquivos: `MQL5/Experts/FluxMatrix_B3/` (`FluxMatrix_B3.mq5`, `.ex5`, `FluxMatrix_B3_WIN.set`, `FluxMatrix_B3_WDO.set`). Telemetria e estado em `MQL5\Files\FluxMatrix_B3\` (pasta própria, não mistura com o PRO).

## O que mudou em relação ao PRO

| Tema | PRO (ouro) | B3 |
|---|---|---|
| Símbolo | um nome + sufixo | lista de prefixos `InpAllowedSymbols` (`WIN,WDO`; acrescente outros) |
| Conta | só hedging | hedging **ou** netting/exchange. Em netting o nível do grid, a pior entrada e o último lote vêm das entradas (deals IN) da posição |
| Unidade de "ponto" | `SYMBOL_POINT` | `InpUnitMode`: ponto / tick / custom. WIN: ponto = R$ 0,20. WDO: custom 0,1 = R$ 1,00 |
| Volume | lote 0,01 | contratos inteiros; `InpMaxBasketVolume` em contratos |
| TP / SL | normalizado por dígitos | normalizado pelo **tick** do contrato (WIN 5 pts, WDO 0,5 pt) |
| Preenchimento | fixo | IOC > FOK > RETURN, com retentativa se a corretora recusar (retcode 10030) |
| Notícias | moedas do símbolo | `InpNewsCurrencies` (padrão `BRL,USD`) |
| Vencimento | — | não abre cesto novo a ≤ 1 dia do vencimento (WINZ26, WDOX26; WIN$N não tem) |
| Fim do pregão | — | aviso no log/telemetria com cesto aberto a ≤ 30 min do fim |
| Janela de entradas | desligada | ligada, 09:15–17:00 (hora do servidor); só bloqueia **entradas** |
| Proteção monetária | todas off | alerta de perda a 3% ligado (só avisa); o resto off |
| Cálculo de lucro | `OrderCalcProfit` | idem, com reserva por tick × valor do tick se a corretora falhar |

Stop loss: o EA não usa SL fixo. O trailing grava um SL de proteção de lucro na posição, como no PRO. Nenhum fechamento forçado por padrão.

## Riscos que continuam valendo

- Martingale sem stop: o pior caso (3 níveis, mult 2) é 15 contratos contra a posição. No WIN, 15 contratos andando 500 pts contra custam R$ 1.500; no WDO, a mesma coisa em 5 pts de dólar custa R$ 750 por contrato × 15.
- Com 1 contrato o volume do nível seguinte é truncado ao step: só cresce se `InpMultiplier` ≥ 2.
- Cesto aberto no fim do pregão: a corretora pode zerar a posição (confirme o horário na sua corretora) ou ela passa a exigir margem cheia. O EA só avisa; não fecha.
- Netting: se você operar manualmente o mesmo contrato, a posição se funde com a do EA.
- Custos: WIN ida e volta ~R$ 2,6 (spread de 1 tick + taxas); WDO ~R$ 11. TP de 100 pts no WIN = R$ 20 por contrato; no WDO 15 unidades = R$ 15.
- No tester da Clear o `last` fica congelado e `POSITION_PROFIT` fica errado: não confie em resultado monetário de backtest ali (ver B3Agendado).

## Status de validação

Compilado sem erros nem avisos (Clear, MetaEditor). **Não foi testado** em Strategy Tester, demo nem conta real. Os valores dos presets foram escalados pelo ATR M1 da B3 (relatório MBA WIN/WDO), não otimizados. Nada aqui prova vantagem estatística.

Para validar antes de operar: carregar em demo (hedging na Clear), conferir a linha `B3_SYMBOL_SPEC` no log (tick, valor do tick, step, vencimento, modo da conta), esperar a primeira entrada e conferir TP no tick correto, e forçar um recovery em demo para confirmar o nível do grid.
