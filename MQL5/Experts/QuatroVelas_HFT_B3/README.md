# QuatroVelas_HFT_B3 v1.00

**Estado:** compilado (0 erros, 0 avisos) na Clear; NUNCA rodado no testador nem em conta. Tudo abaixo é hipótese.

**Tese (do usuário):** após topo/fundo + 4 velas o mercado anda; operar a perna e o repique em série até lateralizar ou formar fundo/topo.
**Escolhas do usuário (25/11/2026):** vende a perna e compra o repique (espelho no fundo); perdedora fica até lucro ou 17:30; ritmo micro.

**Regras**
- Sinal: CheckDir da QuatroVelas v2 (velas fechadas), filtros no ajuste-base do usuário (lookback 2, raso 0,5). Liga o MOVIMENTO.
- Perna/repique: preço médio (bid+ask)/2. Volta de TURN a partir do extremo troca o lado. Cada avanço de STEP além da âncora = 1 entrada; avanço bloqueado não é perseguido.
- Fim: fundo/topo (vela contrária fecha a 1,5x a amplitude média do extremo), lateral (5 velas sem novo extremo e faixa <= 2x a média), rompe o pivô do sinal (tick), sinal contrário, virada do dia, tempo (off).
- Saída: alvo fixo WDO 1,0 / WIN 30 pts, virtual. Trailing, stops e "fechar no fim" existem, desligados.
- Movimento persiste em GlobalVariable; recarga no mesmo dia e timeframe continua.

**Risco:** sem SL; até 15 posições (WDO: cada ponto contra = R$ 150 com 15 do mesmo lado; limite por lado 10). Perda diária só bloqueia entradas. Queda de conexão/terminal = sem saída.
**Invalidação da hipótese:** resultado líquido de custo negativo fora da amostra; lucro concentrado em 2-3 dias; inverter a direção (placebo) dar igual; alvo de 1 tick inviável após custo e atraso.
**Limites:** OnTick (o terminal pode agrupar ticks); ordens assíncronas; latência real não medida; exige hedging.
