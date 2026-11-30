# B3 — Viabilidade de HFT/scalping em WIN e WDO (2026-10-21)

Dados: ticks reais do MBA_B3 (Clear), contratos WINZ26 (5 pregões líquidos, 14–20/10/2026, 11,25 M ticks) e WDOX26 (10 pregões, 1,38 M ticks; markout passivo nos mesmos 5 dias). Janela 09:05–17:50 BRT. **Amostra curta: tudo é exploratório.**
Scripts: `tools/mba/mba_b3_hft.py` (execução a mercado) e `tools/mba/mba_b3_markout.py` (execução passiva). Logs em `docs/relatorios/mba/b3/logs/hft_*.txt` e `markout_*.txt`; tabelas em `docs/relatorios/mba/b3/hft/`.

## 1. Microestrutura (fato medido)
| | WINZ26 | WDOX26 |
|---|---|---|
| negócios/s | ~65 | ~3,9 |
| tamanho mediano | 3 contratos | — |
| spread | 1 tick (5 pts) em 96% do tempo | 0,5 pt em 99,8% |
| \|Δ ponto médio\| em 1 s | ≥1 tick em 73%, ≥5 ticks em 9,6% | ≥1 tick em 12%, ≥2 ticks em 0,7% |

O WIN é rápido e o WDO é lento e "travado" no spread mínimo. Isso define tudo abaixo.

## 2. Execução a mercado (compra no ask, venda no bid, com taxas) — inviável
- Custo de ida e volta: WIN ≈ 13,1 pts (R$ 2,62 por contrato); WDO ≈ 1,1 pt (R$ 11).
- Ganho bruto do ponto médio a favor do sinal de fluxo (agressor/imbalance) nos decis extremos: WIN +1 a +2,5 pts; WDO ≈ +0,03 pt.
- Líquido seguindo o sinal: WIN −5 a −8 pts (0 dias positivos); WDO ≈ −0,6 pt. Latência de 100–500 ms piora 1–2 pts.
- Único ponto marginal: WIN sv10 decil topo, h=30 s, *contra* o sinal (+0,4 a +0,9 pt; 2–4 de 5 dias). Amostra pequena, tratar como ruído até confirmar.

## 3. Execução passiva (limite no melhor preço) — o único caminho com sinal
Para cada negócio no melhor lado, uma ordem passiva ali teria sido executada (limite superior: ignora fila). Markout = ganho até o ponto médio em t+h menos o preço; líquido desconta metade das taxas por perna.

| | execuções | markout bruto | líquido (pts) | líquido (R$/contrato) | dias positivos |
|---|---|---|---|---|---|
| WIN h=1 s, todos | 5,88 M | +1,10 | **−0,16** | −0,03 | 0/5 |
| WIN h=1 s, pequeno (1–2) | 3,09 M | +1,38 | +0,13 | +0,03 | 4/5 |
| WIN h=30 s, todos | 5,88 M | +1,15 | −0,10 | −0,02 | 0/5 |
| WIN h=120 s, todos | 5,88 M | +0,72 | −0,53 | −0,11 | 0/5 |
| WDO h=1 s, todos | 549 mil | +0,182 | **+0,115** | **+1,15** | 5/5 |
| WDO h=1 s, pequeno | 320 mil | +0,224 | +0,156 | +1,56 | 5/5 |
| WDO h=30 s, todos | 580 mil | +0,179 | +0,111 | +1,11 | 5/5 |
| WDO h=120 s, todos | 580 mil | +0,159 | +0,092 | +0,92 | 5/5 |

Leitura:
- **WIN:** o meio spread (2,5 pts) é quase todo comido pela seleção adversa e pelas taxas. Líquido ≈ zero ou negativo; nada robusto. Negócios grandes têm markout pior (informados).
- **WDO:** o markout líquido é positivo em todos os tamanhos pequeno/médio e em 5/5 dias, e se mantém até 120 s. É coerente com o mecanismo: spread de 1 tick que quase nunca muda → quem fica na fila captura o spread.

## 4. Por que isso ainda NÃO é um edge (limites honestos)
1. **Fila:** os ticks não trazem tamanho das ofertas. Assumi execução sempre que há negócio no preço; na prática só se executa quem está à frente da fila, e a ordem tende a ser executada justamente quando o preço vai contra (seleção adversa maior do que a medida). O +R$ 1,15 é um **teto**, não uma estimativa.
2. **Risco de inventário e sem stop:** o markout é medido ao ponto médio, sem custo de zerar. Zerar a mercado custa meio spread (R$ 2,50 no WDO) e anula o ganho; só zerar passivamente preserva. Operando sem stop, carregar posição aberta contra tendência é o risco real.
3. **Concorrência:** em WDO há formadores com latência de microssegundos; o MT5 via corretora de varejo não compete por prioridade de fila.
4. **Amostra:** 5 pregões, um único regime. Sem fora da amostra.
5. Book (DOM) só foi coletado desde 20/10; não houve simulação de fila com tamanho de oferta.

## 5. Conclusão
- Scalping/HFT **a mercado: inviável** nos dois contratos (custo de 5 a 30 vezes o ganho bruto).
- **Passivo no WDO** é a única hipótese com sinal (positivo em 5/5 dias, teto ≈ R$ 1,15 por contrato-execução). Não é edge comprovado.
- **Passivo no WIN:** sem evidência.
- Hipótese a falsificar: um EA que cota passivamente no WDO e zera passivamente teria PnL líquido > 0 com fila realista. Critério de falsificação: PnL líquido por execução ≤ 0 em demo com fila real, ou fill-rate/seleção adversa tal que o markout condicionado à execução fique abaixo de R$ 0,50.

## 6. Próximos passos possíveis (precisam de decisão)
- Simular fila usando o book (DOM) coletado a partir de 20/10 (cresce a cada pregão).
- EA demo de cotação passiva no WDO só para medir fill-rate e markout reais (sem stop, com limite monetário e de inventário).

## 7. Port da MicroMomentum v2.60 em pontos (replay em ticks, 14–20/10/2026)
Script `tools/mba/mba_b3_mm260.py` (porta Analyze, TrendUpdate/contra-tendência, ComputeState, TP_POINTS, RECOIL e ESCAPE do `MicroMomentum_v260.mq5`; SL desligado; pullback virtual/pendente, meta/stop diário e margem NÃO reproduzidos). Logs `logs/mm260_*.txt`, tabelas `hft/*_mm260.csv`. A variante A (só TP) reproduz o replay simplificado (49 vs 48 trades no WDO), o que valida o port.
Parâmetros de recoil/escape/spread foram convertidos por escala e **não otimizados**: WIN recoil 20 pts, arma do escape R$ 3, spread máx. 10; WDO recoil 1 pt, arma R$ 15, spread máx. 1.

**WIN (impulso 50 pts):** A só TP 50 → 298 trades, 98% TP, +R$ 8,5/trade, 5/5 dias, pior trade −R$ 268, MAE máx. R$ 590. v2.60 completo → 391 trades, só 26% TP (21% recoil, 52% escape), +R$ 2,4/trade (+12 pts), 5/5 dias; com latência 250 ms cai para +R$ 1,1/trade e 3/5 dias (pior dia −R$ 333).
**WDO (impulso 2 pts):** A TP 1 pt → 49 trades, 96% TP, +R$ 8,7/trade, 5/5 dias; TP 2,5 pts pior trade −R$ 531. v2.60 completo TP 1 → 47 trades, +R$ 6,2, 5/5 dias; TP 2,5 → −R$ 5/trade.
Conclusão: o ganho está no TP curto sem stop (cauda de perda pesada); recoil e escape reduzem a cauda mas também o ganho e o acerto de TP, e a latência corrói o WIN. Amostra 5 pregões, exploratório; sem fora da amostra.

## 8. Strategy Tester (MT5, ticks reais da Clear) do MicroMomentum_B3 v1.00 no WINZ26, 14–20/10/2026
Terminal Clear (servidor DEMO), modelo "todos os ticks com base em ticks reais" (100%, 9,12 M ticks), preset WIN (impulso 50, TP 50, recoil 20, escape arma R$ 3), 1 contrato, sem meta/stop diário. Relatórios e trades em `docs/relatorios/mba/b3/tester/`; leitor `tools/mba/mba_b3_tester_report.py`.
Duas armadilhas do tester encontradas (e tratadas):
1. **Ticks cruzados (ask < bid)**: 63.886 de 12,9 M ticks (0,5%) no feed. O TP no servidor do tester dispara neles e gera "TP" falso (216 de 433 trades fecharam em ≤ 1 s com −10 a +5 pts). O EA agora ignora ticks cruzados; o tester ainda os usa no TP do servidor, então a comparação foi feita com `InpServerSideStops=false`.
2. **`POSITION_PROFIT` inválido no tester da B3** (−R$ 42.108 no 1º tick, depois 0,00 com a posição −2.230 pts): recoil, escape e metas por dinheiro nunca disparavam. O fork passou a calcular o P/L flutuante por pontos × R$/ponto (`InpNetFromPoints=true`).
O tester não aplica taxas na conta DEMO; descontei R$ 0,50 por trade depois, como no replay.

| | Replay Python (v2.60 completo, lat 0) | Strategy Tester (B3 v1.00) |
|---|---|---|
| trades | 391 | 203 |
| TP / recoil / escape / FIM_DIA | 25,8% / 21,2% / 51,7% / 1,3% | 57,6% / 8,9% / 31,5% / 2,0% |
| líquido médio por trade | +R$ 2,41 | +R$ 4,87 |
| líquido total (5 pregões) | +R$ 942 | +R$ 990 |
| dias positivos | 5/5 | 4/5 (16/10: −R$ 76) |
| pior trade | −R$ 301 | −R$ 357 (FIM_DIA, 4 trades presos de −920 pts em média) |
| MAE máx. | R$ 624 | R$ 586 |

Leitura: a direção e a ordem de grandeza batem (positivo, ~R$ 1.000 em 5 pregões, cauda de ~R$ 300–600 por contrato), mas **não é reprodução ponto a ponto**: o tester usa o histórico de ticks do servidor (9,1 M ticks) e o replay usa a gravação ao vivo do MBA (12,9 M); o tester gera menos entradas e mais TPs. Os 4 trades de FIM_DIA (−R$ 184 em média) respondem por mais que o ganho de um dia inteiro; sem stop, é onde está o risco. Continua sendo 5 pregões, sem fora da amostra, sem comissão real e sem fila/latência de corretora.

### 8.1 WDOX26 no Strategy Tester (mesmas condições, preset WDO: impulso 2, TP 1, recoil 1, escape arma R$ 15)
207 trades (replay: 47), 2,42 M ticks no tester contra ~0,7 M gravados no MBA para os mesmos 5 dias: o histórico do servidor tem muito mais atualizações de cotação, e um impulso de 2 pts (4 ticks de 0,5) dispara com oscilação de book sem negócio. Saídas: 185 ESCAPE (≈ 0 pt, −R$ 0,32 líquido), 17 TP (+R$ 13,9), 3 FIM_DIA (−R$ 146 em média), 2 ESCAPE_CT. **Líquido total −R$ 264 (−R$ 1,28/trade), 1/5 dias claramente positivo, pior trade −R$ 231.** O replay (+R$ 6,2/trade, 5/5 dias) **não se reproduz** no tester. Hoje o WDO não tem evidência a favor com esse preset; o resultado do replay depende de qual fluxo de ticks o EA vê. O tester de alta frequência também é menos fiel (sem fila, sem latência real), então esses números dizem pouco sobre o desempenho ao vivo.
