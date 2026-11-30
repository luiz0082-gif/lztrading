# StraddleImpulseTest_XAUUSD_M1 — resultados de pesquisa (09/11/2026)

Terminal isolado IC (`C:\VectraGuard_MT5_Tester`, ICMarketsSC-Demo), XAUUSD M1, **ticks reais**, lote 0,10, comissão real (≈ US$ 0,70 por operação, ida e volta), depósito grande para não quebrar a conta. Dados: 01/04 a 31/10/2026.

| Teste | Resultado |
|---|---|
| v0.1.1 base, 7 meses | 93.046 ops, líquido **−US$ 42.632**, FL 0,91. Preço **+US$ 22.500**; comissão **−US$ 65.132** |
| v0.1.1 base, depósito US$ 10.000 | conta a US$ 75 em 9/04 (6.604 ops em 7 dias) |
| Sensibilidade ±20% (distância, SL, início do trailing) | −US$ 36 mil a −US$ 49 mil; FL 0,89–0,92. Menos operações = perde menos |
| v0.2 pausa × movimento mínimo (abr–jul, 9 casos) | todos negativos; melhor 600 s/40 pts: −US$ 643. **Validação ago–out: −US$ 3.452** (FL 0,83) |
| v0.2 distância × SL, pausa 600 s (abr–jul, 9 casos) | todos negativos; melhor 300/90: −US$ 309. **Validação: −US$ 3.113** (FL 0,83). SL maior piora sempre |
| Inversão (fade, ordens limit contra o movimento, 8 casos) | todos muito piores: FL 0,66–0,86, −US$ 7 mil a −US$ 12 mil |

Por hora do servidor (7 meses, sem filtro), o melhor trecho (16h–17h) dá +US$ 0,50 a 0,56 de preço por operação contra US$ 0,70 de comissão: negativo mesmo ali.
Conclusão: com o custo do IC (raw + comissão) a lógica do straddle não paga o custo; lote maior não muda a razão preço/comissão. Nenhum parâmetro testado passou na validação.

## Rodada 3: janelas de abertura (Londres 10–12h, NY 16–18h do servidor) × mercado quieto (`InpMaxMovePts`), pausa 120 s
Descoberta (abr–jul): NY sem filtro −US$ 867; **NY com movimento ≤ 15 pts −US$ 9 (FL 1,00)**; NY ≤ 30 pts −US$ 1.410; Londres −US$ 810 / −1.359 / −1.054. O resultado não é monótono no filtro (15 pts ≈ 0, 30 pts −1.410): é ruído.
Validação (ago–out) do melhor (NY, ≤ 15 pts): 2.703 ops, líquido **+US$ 174**, FL 1,01, +US$ 0,06 por operação, 58,8% de acerto. É break-even: o erro padrão da média por operação (~US$ 0,2) é maior que o valor, e slippage/latência não modelados tornariam o resultado negativo. Não é uma vantagem operável.

## Rodada 4: regime volátil do repositório Nyao Straddle (pesquisa na internet, 09/11/2026)
Fontes: [nyao_scalper_mt5](https://github.com/elrizwiraswara/nyao_scalper_mt5) (straddle US$ 1, SL e trailing US$ 1, sem TP, só com ATR(14) do H1 ≥ US$ 34 e ATR(7) do M1 ≥ 2× a média de 288 barras; o autor diz que 82% do lucro veio da queda de jan–fev/2026 e que o tester não modela atraso), [M1 Gold Scalper EA](https://www.mql5.com/en/market/product/163733), [Gold Breakout Straddle](https://www.mql5.com/en/blogs/post/773794). Nada sob o nome "Gold Hammer HFT EA" ou @polonezu247.
Vídeo: é uma **visualização do Strategy Tester** (01/10/2026), lote 1,0, spread de 5 pts, SL 90, TP 2000, trailing 60+comissão/40/5, "Cumulative P/L / Target 100" e "Daily P/L / Target 10000".
Teste (abr–jul, lote 0,10, distância/SL/trailing = 100 pts, sem TP): ATR H1 ≥ 20 sem aceleração −US$ 37.277 (57.978 ops); H1 ≥ 20 + aceleração 2× −US$ 2.678 (5.769 ops, FL 0,92); H1 ≥ 34 sem aceleração −US$ 10.040 (FL 0,76); **H1 ≥ 34 + aceleração 2× −US$ 989** (482 ops, FL 0,78, payoff −US$ 2,05). Nenhum positivo; sem validação, porque nada passou na descoberta.
