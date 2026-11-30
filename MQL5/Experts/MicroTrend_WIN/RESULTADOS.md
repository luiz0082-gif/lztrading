# MicroTrend WIN: resultados de tester (09/11/2026)

Clear (demo), WINZ26 M1, 04/10–05/11/2026, ticks reais (Model=4), depósito R$ 100.000, 1 contrato, parâmetros padrão de cada versão. TP/SL de servidor na v2.00 (como estava); virtuais na v2.01. Comissão e slippage zerados no tester.

| | v2.00 | v2.01 |
|---|---|---|
| Líquido (R$) | −4.908 | +1.363 |
| Operações | 3.512 | 499 |
| Acerto | 17,0% | 44,3% |
| Fator de lucro | 0,35 | 1,55 |
| Média ganho / perda (R$) | 4,48 / −2,60 | 17,31 / −8,86 |
| Maior perda (R$) | −75 | −35 |
| Rebaixamento do saldo | 4,91% | 0,18% |

## v2.01 por motivo de saída (trades.csv, 499 linhas, IDs únicos)

| exit_reason | n | líquido R$ | MFE médio (pts) | MAE médio (pts) |
|---|---|---|---|---|
| TP | 136 | +3.757 | 101 | −9 |
| BREAKEVEN | 147 | −174 | 69 | −10 |
| SIGNAL_EXIT (invalidação) | 213 | −2.158 | 9 | −51 |
| EMERGENCY | 2 | −64 | 0 | −160 |
| TRAIL | 1 | +2 | 110 | 0 |
| TIME_EXIT | 0 | 0 | | |

## Observações

- A invalidação é o principal gerador de perda (213 saídas, −R$ 2.158); mediana de MFE 0: o rompimento falho vai contra desde o início. Perda média de ~50 pts (limite 30 pts do nível + até 15 de chase + spread).
- Dias com 30 operações: 15 de 21. O limite `InpMaxTradesPerDay=30` bloqueou 2.854 sinais (`MAX_TRADES_DAY`), então ele limita o resultado. Perda diária bloqueou 1.846 (`DAILY_LOSS_REACHED`); 5 dias terminaram com 4–8 operações por isso.
- 09–11 h: +R$ 1.427 em 469 operações; 12 h em diante: −R$ 64 em 30.
- BUY +904 / SELL +459.
- Bloqueios: SPREAD_HIGH 3.962, VOLATILITY_LOW 1.353, COOLDOWN 572, CHASE_TOO_FAR 436, MAX_ENTRIES_BAR 32.
- Integridade: 24.116 eventos, 499 SIGNAL/ORDER_SEND/ORDER_PLACED/POSITION_OPEN/POSITION_CLOSE, sem ERROR/WARNING, sem event_id duplicado.

## Limites

- Uma janela só (21 pregões), sem fora da amostra. Os valores novos foram definidos antes de ver o resultado, mas nada foi validado em outra janela.
- Sem comissão/emolumentos: ~R$ 0,5–1 por contrato por operação ≈ R$ 250–500 sobre 499 operações. Slippage de entrada 0 no tester (execução otimista).
- Rebaixamento do capital líquido relatado pelo tester: 59,55% (R$ 85 mil) com saldo caindo só 0,18%. Incompatível com as posições (duram segundos); tratar como artefato do `last` da Clear, não como risco real. Não investigado.
- A v2.00 rodou com o deslocamento de 3 h (janela 12–20 h do servidor) e SL de 40 pts, como estava; a diferença v2.00→v2.01 mistura todas as correções, não isola cada uma.

## Sensibilidade e fora da amostra (10/11/2026, `tools/microtrend/grade1.json` → `res1.csv`)

Mesmos critérios (WINZ26 M1, ticks reais, 1 contrato, sem custos/slippage, CSV desligado). Uma variação por vez sobre a v2.01.

| Teste | Período | Líquido R$ | Ops | Acerto % | PF |
|---|---|---|---|---|---|
| **v2.01 fora da amostra** | 01/06–03/10 | **+9** | 671 | 38,6 | 1,00 |
| v2.01 base | 04/10–05/11 | +1.363 | 499 | 44,3 | 1,55 |
| invalidação 60 | idem | +567 | 368 | 47,8 | 1,23 |
| invalidação 100 | idem | +60 | 294 | 52,7 | 1,02 |
| sem invalidação | idem | −67 | 284 | 52,8 | 0,98 |
| TP 200 | idem | +1.356 | 465 | 40,0 | 1,57 |
| TP 300 | idem | +796 | 383 | 38,4 | 1,39 |
| BE 80 / trail 120 | idem | +991 | 485 | 35,7 | 1,33 |
| sem BE/trail | idem | +518 | 424 | 30,2 | 1,17 |
| chase 5 | idem | +642 | 489 | 40,3 | 1,26 |
| sem cooldown | idem | +1.295 | 445 | 42,5 | 1,57 |
| sem limite 30 ops/dia | idem | +996 | 1.093 | 41,4 | 1,18 |
| inv 60 + TP 200 | idem | +547 | 333 | 42,6 | 1,23 |
| inv 100 + TP 300 | idem | +40 | 253 | 45,5 | 1,02 |

Leitura:
- Fora da amostra a v2.01 fica em zero (+R$ 9 em 671 ops, antes de custos). O +R$ 1.363 de outubro não se repetiu: não é evidência de borda.
- Nenhuma variação superou a base na janela de outubro; a base reproduziu +1.363 exatamente. Portanto nenhum parâmetro testado justifica uma v2.02.
- Afrouxar a invalidação (60, 100, desligada) leva o resultado a ~0: o ganho vem de cortar rápido os rompimentos falhos, não de o rompimento prever direção.
- Com comissão/emolumentos (~R$ 250–500 por 500 operações) e slippage, o resultado fica negativo nas duas janelas.
- Limite: o relatório não traz o rebaixamento do saldo no parser (dd vazio); maior perda por operação −R$ 33 a −R$ 63.

## Diagnóstico por operação e filtro de ATR (10/11/2026)

Reexecução da v2.01 com CSV ligado nas duas janelas (mesmos resultados: +1.363 e +9, o CSV não altera o comportamento). Dados em `tools/microtrend/data/`. Hipótese montada só com outubro e conferida no fora da amostra.

- **O fora da amostra positivo vem só de outubro:** +R$ 409 em outubro, −R$ 400 de junho a setembro (671 operações no total). Fora de outubro a v2.01 não tem borda antes de custos.
- **ATR de entrada é o único fator que separou nas duas janelas:** o tercil mais baixo (ATR ≤ 226 pts) rende pouco em outubro (+113) e perde fora (−178); os dois tercis de cima ganham nas duas. Horário e direção não se sustentaram (fora da amostra SELL −451, BUY +460; em outubro BUY +904, SELL +459).
- **Teste do filtro (só `InpMinATRPoints`, sem tocar código):**

| `InpMinATRPoints` | Fora da amostra (R$ / ops / PF) | Outubro (R$ / ops / PF) |
|---|---|---|
| 25 (padrão) | +9 / 671 / 1,00 | +1.363 / 499 / 1,55 |
| 226 | +195 / 204 / 1,17 | +1.786 / 400 / 1,96 |
| 250 | +1 / 137 / 1,00 | +1.736 / 345 / 2,07 |

- **Leitura:** 226 melhora as duas janelas, mas 250 zera o fora da amostra: a superfície não é suave, o ganho é pequeno (~R$ 1 por operação, antes de comissão e slippage, que custam algo parecido) e o valor 226 foi escolhido olhando outubro. Não promovido a padrão; fica como candidato a teste em demo/outras janelas. Sem evidência de borda de entrada.
