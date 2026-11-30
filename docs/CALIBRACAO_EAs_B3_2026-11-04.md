# Calibração dos EAs B3 — avaliação de 04/11/2026

Fonte: log do tester da Clear de 04/11 (`Agent-127.0.0.1-3000/logs/20261104.log`, 12 rodadas em WIN$N, 01–30/10/2026, quase todas interrompidas pelo operador) e o código dos EAs. Os CSVs dessas rodadas foram sobrescritos pelo tester; só o log sobrou. Nada aqui é prova de lucro.

## 1. Achados que invalidam testes anteriores
1. **Ordem stop de servidor enche melhor que o nível (artefato do tester).** No EA_HFT, em 100% das 967 execuções de pendente (3 rodadas), o preço de execução foi melhor que o nível da ordem: média +269 a +381 pts (R$ 54 a 76 por ordem; sell stop 186435 executado a 186730). Na rodada 1 isso soma R$ 18,2 mil de "ganho" contra R$ 1,9 mil de resultado líquido. Num mercado real a execução é no nível ou pior. **Conclusão: o resultado do EA_HFT no tester até hoje não mede borda.**
   Correção: `InpPendentesServidor=false` (padrão) → pendentes virtuais; o EA dispara a mercado quando bid/ask cruza o nível.
2. **TP/SL de servidor também disparam falso** (`last` desalinhado do bid/ask). Correção: `LZB3Virtual.mqh` + input `InpStopsServidor=false` → TP/SL/trailing virtuais, conferidos por bid/ask, em EA_HFT, EMA Martingale, FluxoVelas, PriceAction, Aurelis e PieceTrend. (Nexus, GPA, WSB, HFT_RETAIL e PDA já usam saída por software ou têm TP em dinheiro; o trailing de servidor deles ainda não foi virtualizado.)
3. **PDA: 51 de 51 entradas bloqueadas** por `PDA_MARGIN_SAFETY_BLOCKED Reason=INVALID_MARGIN_DATA` (o OrderCheck da Clear devolve margem 0). Correção: `AllowMissingMarginData=true` (com margem informada o gate continua valendo). Também: equity do tester era R$ 500.

## 2. Fechamento às 17:30
`LZB3Eod.mqh` nos 11 EAs. **Provado só no EA_HFT** (log: 3 posições fechadas a mercado às 17:30 em cada um dos dias 02, 05, 06 e 07/10, `retcode=10009`). Os demais compilam com o hook, sem teste.

## 3. Por EA
| EA | O que o log/código mostra | Calibração sugerida (próximo teste) |
|---|---|---|
| **EA_HFT_B3** | Parte do ganho era o artefato do item 1. Saídas por TP ~R$ 32/op e trailing; 12 fechamentos às 17:30 somaram −R$ 6.029 contra +R$ 7.964 das saídas por alvo/trailing (rodada 1, 6 pregões): o risco está nas posições presas do dia. `TempoMax 30 min` piorou muito (45 saídas, média −R$ 186). | Rodar de novo com pendentes virtuais (os números antigos não valem). Depois calibrar: `InpMaxPosicoes` (3 empilha a perda), `InpLucroPorOrdem`, recuo do trailing (0,25 vs 0,35), limite por posição em R$. Não usar saída por tempo. |
| **Nexus** | Teste de out/2026 em M5: alvo R$ 24 sem stop, +R$ 732 em 32 operações (0 perdas fechadas); alvo R$ 80 com stop R$ 90 deu −R$ 290. M1 pior que M5. | Rodar M5 com o preset `TP24_SEMSL` (e `_MAIS`) por 2–3 meses; medir drawdown máximo e posições abertas no fim do dia. |
| **PDA** | Gate de margem bloqueava tudo (corrigido). A rodada (M5) percorreu o mês inteiro em 30 s: 55 sinais 5/5 de 01 a 29/10 (~2,5 por pregão), 51 viraram intenção e todas foram barradas na margem. Preset ainda com os parâmetros do ouro no motor (Abismo 34, Pulso 13, Sombra 0,38, RangeMin/Max). | Rodar de novo; calibrar `MinScore`, `RangeMin/Max`, `CooldownBars` e o alvo (NET_MONEY) por ATR do WIN, em M5. Precisa de teste longo. |
| **FluxoVelas** | O log mostra INIT OK nas duas rodadas (`FluxoVelas v5.12-B3 ativo`); as janelas do tester foram fechadas após 5 s e 73 s. Não achei erro de carga. O tester descartou ticks reais em 16 dias do mês (`ticks discarded`), então a geração de ticks é lenta. | Rodar sem modo visual, modelo "OHLC de 1 minuto" ou "Todos os ticks", 1 semana primeiro. |
| **PriceAction** | 0 entradas em 3 dias. Funil de 1508 velas M1: tendência ok 67%, ER ok 40%, zona ok 14%, padrão (pin bar) ok 9%; 22 setups armados, 15 expiraram sem gatilho (corpo alto/sombra baixa). | Preset novo `_MAIS` (sombra mín 0,40, corpo máx 0,45, sombra oposta máx 0,30, janela de setup 5 velas, ER mín 0,22, zona 0,80 ATR). Testar M1 e M5. |
| **EMA Martingale** | Sem rodada com resultado no log. Código: TP e trailing eram de servidor (corrigido para virtual). Cesto até 15 contratos sem stop: risco de cauda. | Rodar 2–3 meses; medir pior cesto aberto e o fechamento das 17:30 sobre cestos no prejuízo; calibrar `GridDistance`, `Multiplier`, `MaxMartingale` por ATR. |
| **PieceTrend** | Sem rodada B3 no log. Código: usava POSITION_PROFIT (inválido no tester) nas metas e no trailing em R$ → corrigido (lucro por bid/ask) + TP/SL virtuais. | Rodar 2–3 meses em M5/M15; ler o CSV `PieceTrend_*_CORE` para ver o funil (os filtros foram afrouxados sem calibrar). |
| **Aurelis** | Sem rodada B3 no log. Código: TP/SL e BE/trailing eram de servidor (corrigido para virtual); saída por perda de R$ 100 (já era por software). | Rodar M5; calibrar `MinSetupScore`, `TriggerMode`, alvo estrutural, BE/trailing em R$. |

## 4. Protocolo para calibrar com honestidade
- Um parâmetro por vez, janela de descoberta e janela posterior fora da amostra; sem escolher o melhor de muitos.
- Sempre registrar: contratos, resultado **incluindo o fechamento das 17:30**, drawdown máximo, pior posição, nº de operações.
- Tester da Clear: ticks de WIN$N fora de 2026 são gerados; a execução aqui é otimista (sem fila, sem slippage). Validar em demo ao vivo antes de qualquer conclusão.

## 5. Resultados em WINZ26 com ticks reais (rodadas do operador, 04/11/2026) e presets CAL2
Reconstruídos do log do tester (deals e fechamentos; sem custos; 1 contrato). Os CSVs dos EAs foram sobrescritos por rodadas seguintes.

**EA_HFT_B3** (preset `_CAL`: SL virtual 850, 3 posições, janela 09:05–17:25; WINZ26, ago–out/2026, 41 pregões): 287 operações, **+R$ 2.336** (~R$ 57/dia, 28 de 41 dias positivos), fator de lucro 1,88, ~7 operações/dia (o tester com pendente de servidor mostrava ~54/dia: era o artefato). Saídas: alvo 110 ops +R$ 3.222; trailing 139 ganhos +R$ 1.486; **12 stops de 850 pts −R$ 1.750**; 8 perdas de fechamento por limite diário −R$ 680; 4 fechamentos das 17:30 −R$ 231. Ganhos duram ~65 s (p90 14 min), perdas ~21 min (mediana). **Por hora de abertura:** 09–12h = +R$ 2.440 (207 ops); 13–17h = −R$ 104 (80 ops; 15h −R$ 322).
→ `EA_HFT_B3_*_CAL2`: mesma proteção + janela 09:05–13:00.

**PriceAction_B3** (preset `_MAIS`; WINZ26, ago–out): 100 operações, **+R$ 969**, fator de lucro 1,84, 35 de 40 dias positivos, 2,5 ops/dia. O mês de outubro fez +R$ 1.257 (72 ops). Os ganhos saem em ~100 s (BE/trailing); **todo o prejuízo vem de 3 posições que ficaram 6–7 h contra e foram fechadas às 17:30: −R$ 344, −R$ 423, −R$ 386 (−1.720 a −2.115 pts)**. Sem elas o resultado seria +R$ 2.122. O risco previsto era ≤ R$ 100, mas o stop estrutural não era enviado (invalidação só no papel).
→ `EA_PriceAction_B3_*_CAL2`: `_MAIS` + stop estrutural virtual ligado (`InpUsarStopLoss=true`) com teto de R$ 150 por entrada. Risco: ganhos longos (6 de 94 passam de 50 min) podem ser cortados; conferir no teste.

Limites: 41 pregões, 1 contrato, sem custos, só WIN. A janela do HFT é escolha feita olhando o resultado (4 horas de 3 meses): precisa de confirmação em dados novos (novembro).

## 6. Mais ajustes a partir do log (04/11/2026, noite)
- **Causa provável de EAs "que não abrem"**: timer de 250 ms no tester (Aurelis, FluxoVelas, PieceTrend, GPA, WallStreet, HFT_RETAIL): o tempo simulado ficava em 00:00 (Fluxo 576 s parado). Agora o timer é de 30 s no tester. Sem rodada de confirmação.
- **EMA Martingale** (WINZ26, jun–out, 164 cestos, +R$ 7.839; WIN$N +R$ 13.350): cestos de 1 a 3 pernas deram +R$ 12,1 mil; **os de 4 pernas (15 contratos) deram −R$ 4,3 mil (11 cestos) e −R$ 5,7 mil (9 cestos em WIN$N)**: 3 cestos fecharam às 17:30 com −R$ 4.510, −R$ 3.078 e −R$ 2.888 no WINZ26. Parar na 3ª perna (7 contratos) reduz a cauda e perde parte do alvo dos cestos que se recuperam; estimativa +R$ 1,4 mil e +R$ 1,8 mil nos dois conjuntos. Um stop depois da 3ª perna foi descartado: 11 dos 16 cestos que chegaram à 3ª perna foram mais 300 pts contra, e 8 deles se recuperaram. → `EA_EMA_Martingale_B3_*_CAL2` (grid 300 + `InpMaxMartingale=2`, teto 7 contratos).
- **PDA** (WINZ26 M5, 01–24/09, 17 operações, −R$ 274): 12 ganhos de R$ 24 (rápidos) e 5 perdas que ficaram 3–6 h e fecharam às 17:30 (−R$ 189, −R$ 299, −R$ 53, −R$ 11, −R$ 10). Amostra pequena. → novo input `VirtualStopMoney` (saída por software pela perda projetada; padrão 0 = desligado) e `PDA_B3_M5_*_CAL` com R$ 100. Com R$ 100 as duas maiores caudas teriam custado R$ 100 cada (R$ +288 no total).
- **WallStreetBreaker**: só 8 operações nas rodadas (interrompidas): sem base para ajustar.
