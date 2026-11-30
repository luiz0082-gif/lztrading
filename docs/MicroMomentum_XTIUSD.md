# MicroMomentum v2.94 — preset XTIUSD (petróleo WTI, IC Raw)

Arquivo: `MQL5/Experts/MicroMomentum/presets/MicroMomentum_v294_XTIUSD.set`. É o preset do ouro (`..._XAUUSD_FREIO_EMERGENCIA.set`) com os valores em pontos e lotes reescalados. A lógica do EA não foi alterada. Não foi compilado nem testado no Strategy Tester.

## Contrato (ListSymbols, ICMarketsSC-Demo)
- ponto 0,001; contrato 100 barris; 1 ponto = US$ 0,10 por lote; **100 pontos = US$ 10 por lote**.
- lote mínimo e passo 0,01; spread típico 20 pontos (US$ 2 por lote por operação).

## Medições (ticks e candles do MBA, 05–17/10/2026 e candles recentes)
| | XTIUSD | XAUUSD |
|---|---|---|
| spread (pts) | 20 | 9–10 |
| ticks/s (dia útil) | 0,76 | 6,6 |
| faixa mediana M1 / M15 / D1 (pts) | 70 / 310 / 3.210 | 136 / 583 / 9.265 |

O petróleo anda cerca de metade do ouro em pontos e paga o dobro de spread: o custo relativo ao movimento é cerca de 4× pior. O alvo precisa ficar bem acima do spread.

Teste de continuação (impulso em 1 s, entrada no ask/bid, 120 s depois):
- Impulso ≥ 60 pts: ~90 eventos/dia, atinge +100 pts em 39%, +150 em 27%, mas vai a −150 em 39%. Resultado médio líquido em 120 s: −29 pts.
- Impulsos maiores revertem mais (≥ 100 pts: −53 pts em média).
- **Não há evidência de edge de momentum no petróleo.** O preset só deixa os parâmetros coerentes com o contrato; não cria lucro.

## Valores alterados
| Input | Ouro | Petróleo | Motivo |
|---|---|---|---|
| InpLotSize | 0,03 | 0,10 | 100 pts = US$ 1 (ouro: US$ 3) |
| InpLadderUnitLot / Levels / MaxLot | 0,02 / 10 / 2,0 | 0,05 / 5 / 0,5 | exposição menor, sem SL |
| InpMinPointsDisplacement | 30 | 60 | ~2× o spread do ouro; ~90 sinais/dia |
| InpMinTicksInWindow | 4 | 3 | petróleo tem 1/9 da densidade de ticks |
| InpTPPoints | 80 | 150 | ≥ 7× o spread |
| InpRecoilPoints | 35 | 80 | |
| InpRecDistPts / RecTPPoints / RecMaxLevels | 120 / 45 / 4 | 250 / 100 / 3 | |
| InpRecMaxTotalLots | 10,0 | 1,0 | |
| InpMasterPointsFar / RetryAdvPts | 2800 / 3200 | 1000 / 1100 | proporção da faixa diária |
| InpMasterMaxLotMult / MaxTotalLots | 1,5 / 10,0 | 1,5 / 1,5 | |
| InpCrashMinRangePts / MovePts | 600 / 4000 | 300 / 1400 | |
| InpEmEnable | true | **false** | último recurso; ligar só por decisão explícita |
| InpMaxSpreadPoints | 10 | 30 | spread normal é 20 |
| InpEscapeArmMoney | 0,3 | 0,6 | o spread já custa US$ 0,20 com 0,10 lote |
| InpDailyStopEnable / Money | false / 50 | true / 30 | sem SL: limite diário bloqueia novas entradas |
| InpMagicNumber | 2941 | 2942 | |

Mantidos: SL desligado (`InpSLMode=0`, `InpBasketSLEnable=false`), hedge desligado, sem fechamento forçado (`InpCloseOnDailyLimit=false`).

## Riscos e pendências
- Sem SL, o cesto com recovery aumenta a posição contra o movimento. Um dia p90 (~4.240 pts) custa ~US$ 424 por lote aberto.
- `InpEodStart/End` (22:30–01:00, servidor) vêm do ouro; o horário de pausa do petróleo na IC não foi verificado.
- Vencimentos: `XTIUSD` é spot; `WTI_Z6` / `WTI_X6_CFD` são futuros e têm especificação diferente (lote mínimo 1,0).
- Critério de falsificação: se no Strategy Tester (ticks reais, spread real, vários meses) o líquido não for positivo fora da amostra, o preset não serve.

## Versão Ava Trade (`CrudeOIL`) — a usada no tester do usuário
Arquivo: `presets/MicroMomentum_v292_AVA_CrudeOIL.set` (chaves da v2.92, instalada no terminal Ava). O XTIUSD acima é da IC e **não** serve para a Ava.

Contrato da Ava (lido do cabeçalho do gráfico e da cotação): 1 lote = 1.000 barris, 2 casas decimais (ponto 0,01), spread 3 pts (US$ 0,03), preço ~102,90.
Não verificados: lote mínimo/passo e valor do tick (assumido US$ 0,01 por barril por ponto, moeda de lucro USD).

Conversão: mesmo mercado (WTI), então os preços em dólares do preset IC foram mantidos e os pontos divididos por 10; o lote foi dividido por 10 (1 lote Ava = 10× o contrato IC). Spread em dólares é parecido (US$ 0,03 Ava vs 0,02 IC).
Principais: lote 0,01 (10 barris; 100 pts = US$ 10), escada +0,01 até 0,05, impulso 6 pts, TP 15 pts, recoil 8, recovery 25 pts / 3 pernas / cesto máx. 0,10, Master longe 100 pts. Stop diário US$ 30 ligado; SL e SL do cesto desligados. Magic 2943. Os inputs de freio de crash, hedge e Master 3 não existem na v2.92 e foram omitidos.
Cópias do arquivo: pasta do projeto, `Terminal\9B10...\MQL5\Profiles\Tester` e `...\MQL5\Presets`.
