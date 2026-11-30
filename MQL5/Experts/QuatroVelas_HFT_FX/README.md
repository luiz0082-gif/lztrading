# QuatroVelas_HFT_FX v1.00 (forex e ouro)

**Estado:** versão forex da QuatroVelas_HFT_B3 v1.00. Compilada; NUNCA rodada no testador nem em conta. Valores não calibrados; tudo é hipótese.

**Tese (do usuário):** após topo/fundo + 4 velas o mercado anda; operar a perna e o repique em série até lateralizar ou formar fundo/topo.

**Regras:** iguais às da B3 (sinal, perna/repique, fim do movimento). Mudanças para forex:
- Distâncias em PONTOS do símbolo (`_Point`). Ouro: 100 pontos = US$ 1 com 0,01 lote. Padrões (ouro): passo 50 / volta 150 / alvo 100 / trailing 200 e 50 / spread 60 / stop 2000 pts. Dinheiro: moeda por 0,01 lote. (25/11: trocado de pips/preço para pontos.)
- Dinheiro por 0,01 lote, líquido de swap e `InpCommissionLot` (7 por lote; 0 em conta sem comissão). Alvo e trailing só fecham com lucro líquido; em conta com comissão, um alvo menor que o custo espera o preço andar mais.
- Horário 01:05–23:00 do servidor, sexta até 20:00 (só entradas). Fechamento diário existe, desligado.
- Virada do dia não encerra o movimento; buraco de mercado (pausa, fim de semana) encerra.
- Movimento continua após recarga de até 30 min no mesmo timeframe.

**Risco:** sem SL e sem fechamento diário: até 15 posições de 0,01 (10 por lado) podem ficar dias abertas, com swap, gap e margem. Ouro com 10 x 0,01 do mesmo lado: cada 1000 pts contra = US$ 100. Perda diária (100) só bloqueia entradas; a conta inclui a comissão completa das abertas, um pouco conservadora. Saídas virtuais: terminal desligado = sem saída.

**Custo:** no ouro, comissão 0,07 + spread contra alvo 1,0; medir antes de qualquer conclusão. Nos estudos de ticks anteriores (docs/memória do projeto) não houve sinal de fluxo positivo após custo.

**Invalidação da hipótese:** líquido negativo fora da amostra; lucro concentrado em 2–3 dias ou em posições encerradas no fim do teste; placebo invertido igual; ganho que some com atraso.

**Limites:** OnTick; ordens assíncronas; latência real não medida; exige hedging. Aviso: o relógio interno é o tempo do tick (sem tick, timeouts não avançam).

CSV: `MQL5/Files/LZ/QuatroVelas_HFT_FX/` (`events`, `decisions`, `trades`), schema `QVHFX1`. Magic 26112540.

**Presets (25/11, XAUUSD M1, gerados por `tools/qv/mk_presets_hft.py` = valores testados):** `presets/QVHFX_XAU_M1_1_3porlado_trail1500_500`, `_2_3porlado_alvo1500`, `_3_3porlado_alvo1000_passo500_volta600_raso1` (magics 26112541-43; também na IC e FP). Perda diária DESLIGADA como no teste. Resultado (US$, 28/10-10/11 / 11-25/11 / 14-27/10): +28/+222/+30, +27/+110/+29, +96/-24/+205 — perto de zero, sem edge. Nesses números já entram as 6 posições presas fechadas no fim de cada teste: -590 a -1.560 por período; o lucro vem das fechadas e as presas devolvem quase tudo.
