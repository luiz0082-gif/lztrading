# QuatroVelas_B3 v1.00 (WIN/WDO)

Compilado (0 erros, 0 avisos). **Sem teste no tester, em gráfico ou em demo.** Padrão definido pelo operador a partir de marcações manuais (24/11/2026); a vantagem ainda não foi medida.

## Regra
- Só velas fechadas; ativo e timeframe do gráfico. Vela 1 = início da virada; a entrada é a mercado na abertura da vela seguinte à 4ª.
- Topo/fundo: corpo mais extremo contra as `InpLookback` (10) velas anteriores. Pode estar na vela 1 ou, com `InpPivotPrev`, na vela logo antes dela (de cor contrária). As velas 2 a 4 não podem passar desse corpo.
- `InpFirstColor`: vela 1 na cor do sentido. As velas 2 a 4 podem ter qualquer cor.
- `InpNetDirection`: a 4ª vela fecha no sentido (venda: abaixo da abertura da vela 1; compra: acima).
- Topo/fundo esticado (`InpMinDepth` = 2,6): nas velas anteriores o preço precisa ter andado 2,6× a amplitude média até o corpo do topo/fundo, ou dele até o fechamento da 4ª vela (vale o maior). Estimado por poucos prints de 24/11; é hipótese.
- Topo/fundo raso (`InpUseMinMove`, `InpMinMove` = 0,8): do corpo do topo/fundo ao fechamento da 4ª vela o preço precisa andar 0,8× a amplitude média da vela 1 e das anteriores. Valor estimado pelos prints de WDO M1 de 24/11 (uma entrada ruim, poucas marcações); é hipótese. Bloqueios vão para o CSV de decisões.
- Uma tentativa por sinal: se bloqueado, não persegue o preço. Sinal que fechou em outro dia é descartado.

## Saída
| | Take (ativa) | Recuo (fecha) |
|---|---|---|
| WIN | 60 | 25 (configurável) |
| WDO | 1,5 | 0,5 (configurável) |

O take não fecha: ativa o trailing, que segue o melhor preço. Take e recuo são livres (maiores que 0). Com os valores padrão (R$ 5 de recuo), o pior fechamento planejado é +35 (WIN) ou +1,0 (WDO), antes de custos e slippage. Se um gap passar para o prejuízo com o trailing ativo, não fecha e espera o take de novo.

Também há take FIXO e stop, em pontos e em R$ por contrato, cada um com liga/desliga (todos desligados por padrão; virtuais).

Stop Loss (vela 1): desligado; se ligado, virtual, na máxima (venda) ou mínima (compra) da vela 1. Fechamento às 17:30 (servidor), inclusive no prejuízo; últimos 5 minutos sem entradas.

Novo sinal com operação aberta (`InpNewSignal`): ignorar (padrão), abrir outra (só hedging, até `InpMaxPositions`) ou fechar no prejuízo/lucro e inverter.

## Risco
Sem SL, a perda fica aberta até o lucro ou até 17:30 e pode superar muitos ganhos. Saídas virtuais: terminal desligado = sem saída. Perda diária R$ 500 (realizado + flutuante) só bloqueia entradas, não fecha. Sem martingale.

## Falsificação
Considerar reprovado se, fora da amostra e com custos, o resultado líquido não superar o de entradas aleatórias com a mesma saída.

## CSV
`MQL5/Files/LZ/QuatroVelas_B3/` em `events`, `trades` e `decisions` (sinais, inclusive bloqueados). Schema `QV1`, separador `;`, hora do servidor.

## v2 (QuatroVelas_B3_v2, magic 26112402)
Muda só a contagem: vela 1 = última vela contrária (queda no fundo, alta no topo; doji conta), vela 2 = primeira na cor da virada, velas 3 e 4 de qualquer cor. Entra no fechamento da 4ª. Topo/fundo = corpo da vela 1 ou da vela 2. `InpNetDirection` compara a 4ª com o fechamento da vela 1. Stop da vela 1 = máxima/mínima dessa nova vela 1. Filtros, saídas e riscos iguais aos da v1. CSV em `LZ/QuatroVelas_B3_v2/`, schema `QV2`. Compilada, sem teste.
