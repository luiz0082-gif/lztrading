# LuckyRoulette_FX v1.00 (forex e metais)

Versão forex do `LuckyRoulette` (a da B3 continua separada). Compilado; **sem teste no tester nem em demo**.

**Tese:** nenhuma. Entrada sorteada, sem vantagem esperada; depois de spread, comissão e swap o esperado é negativo. Serve como experimento/placebo. Falsificação: só haveria indício de vantagem com a maioria das sementes (`InpSeed`) positiva após custos, fora da amostra.

## O que muda em relação à B3
| Item | Forex |
|---|---|
| Lote | 0,01 por padrão |
| Moeda | por 0,01 lote, **líquida** de swap e de `InpCommissionLot` (ida e volta por lote; use 0 em conta sem comissão) |
| Pontos | points do MT5, brutos (ouro com 2 casas: 100 = 1 dólar; com 3 casas: 1000 = 1 dólar) |
| Spread | filtro em pontos |
| Horário | entradas 01:05–23:30 do servidor, pode virar a meia-noite; sexta sem novas entradas desde 21:00 |
| Fechamento às 17:30 | não existe. `InpUseDailyClose` e `InpUseFridayClose` ficam **desligados** (fecham no prejuízo) |
| Hedging | `InpMaxPositions` acima de 1 funciona em conta hedging |

Roleta, trava, embolso, tempo no lucro, limites diários e CSV são os mesmos da B3.
Os valores padrão servem ao ouro; para outros pares, refaça alvos, trava e spread.

## Risco real sem SL
A posição perdedora fica aberta até o alvo, atravessando noites e o fim de semana: swap, gap e margem. A perda diária (30 por padrão, na moeda da conta) só bloqueia novas entradas. Alvo, trava e stop são virtuais: terminal/VPS fora do ar = sem saída. Em XAUUSD, 0,01 lote vale 1 dólar a cada 1,00 de preço; um movimento contrário de 100 dólares custa 100 dólares.

## Preset
`presets/LuckyRoulette_FX_XAUUSD.set`: M1, 2 casas, conta USD, magic 26112401, alvo 1–4, trava arma em 1,5, spread máximo 25 pontos. Referência: registros da IC demo em 24/11/2026 (spread de 5 a 11 pontos nas amostras vistas, ATR M1 perto de 2,0, comissão de 0,07 por 0,01 lote). Não foi otimizado.

## CSV
`MQL5/Files/LZ/LuckyRoulette_FX/` em `events`, `trades` e `decisions`. Schema `LRFX1`, separador `;`, hora do servidor.
