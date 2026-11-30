# QuatroVelas_FX v1.00 (forex e ouro)

Versao forex da `QuatroVelas_B3_v2_TESTE`: mesmo sinal (topo/fundo + 4 velas) e mesmo trailing por faixas. Compilada; **sem teste**. Os resultados de WDO/WIN nao valem aqui: sem evidencia de lucro em forex.

- Distancias em PONTOS do simbolo (`_Point`). Ouro: 100 pontos = US$ 1 de preco = US$ 1 com 0,01 lote. Valores em dinheiro: moeda por 0,01 lote. (25/11: trocado de pips/preco para pontos; presets convertidos x100 e renomeados `take1800pts` etc.)
- Dinheiro: moeda da conta, por 0.01 lote, liquido de swap e de `InpCommissionLot` (7 por lote; use 0 em conta sem comissao).
- Padroes nao calibrados: take que ativa 1000 pts, take fixo 1500, recuo 300, stop 2000, spread maximo 60 pts, entradas 01:05-23:00 do servidor, sexta ate 20:00.
- Fechamento do dia (grupo 05B) desligado. Stops (grupo 08) desligados.
- Perda diaria 100 (ligada) so bloqueia entradas.

## Risco sem SL
Ate 15 posicoes podem ficar abertas sem limite de tempo: noite, fim de semana, swap, gap e margem. Com 15 x 0.01 no ouro, cada US$ 10 contra = US$ 150. Alvo e trailing sao virtuais: terminal/VPS fora do ar = sem saida.

## Invalidacao
Nao entra apos buraco de mercado (fim de semana), com spread alto, fora do horario ou se a 4a vela perder o topo/fundo.

## Falsificacao
Descartar se perder apos custos no periodo fora da amostra, ou se o lucro vier de 1-2 dias.

CSV: `MQL5/Files/LZ/QuatroVelas_FX/` (`events`, `trades`, `decisions`), schema `QVFX1`.
