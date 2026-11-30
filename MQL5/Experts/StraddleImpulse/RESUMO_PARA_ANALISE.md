# StraddleImpulseTest_XAUUSD_M1 — resumo completo (09/11/2026)

## 1. Objetivo
Reconstruir, por engenharia reversa, o EA "GOLD HAMMER HFT EA v1.10" (vídeo do TikTok @polonezu247) em XAUUSD M1 e testar se a lógica tem vantagem após custos. Nenhum código-fonte original foi visto.

## 2. O vídeo (65 s, frames extraídos com ffmpeg)
- É uma **visualização do Strategy Tester** ("Strategy Tester Visualization: GOLD_Hammer_HFT_EA on XAUUSD,M1"), data 01/10/2026, **não conta real**.
- Painel: lote 1,0 | SL 90 pts | TP 2000 pts | spread 5 pts | trailing ON (início 60 pts + comissão, distância 40, passo 5) | BE OFF | impulso: 20 amostras, janela 100 ms, Move/Speed/Strength 0,0 | **Daily P/L 6.679,82 / Target 10.000** | **Cumulative P/L (13 a 54) / Target 100** | saldo ~US$ 5.700.
- Ordens com comentário "GOLD HFT BUY STOP / SELL STOP"; Daily P/L de US$ 6,7 mil numa manhã em conta de US$ 5,7 mil é típico de simulação otimista.

## 3. O que foi construído
- `v0.1` (recebido): straddle Buy Stop acima/Sell Stop abaixo do preço (distância 150 pts, chute), SL 90, TP 2000, trailing, OCO, filtro de sessão/spread/limite diário, motor de impulso (move/speed/strength). **Não compilava**: `ChartIndicatorsDeleteAll` não existe em MQL5.
- `v0.1.1`: erro de compilação corrigido + correções só de tester (tempo do impulso por `time_msc` do tick, em vez de `GetTickCount` que no tester é relógio real; `HistorySelect` no máx. a cada 5 s; timer 60 s no tester; painel desligado sem visual). Estratégia inalterada.
- `v0.2` (tudo desligado por padrão): `InpMinMovePts` (movimento mínimo na janela), `InpMaxMovePts` (mercado quieto), `InpCooldownSec`, `InpMaxStraddlesDay`, `InpFadeMode` (ordens limit contra o movimento), `InpRegimeMinATRH1` e `InpVolMinRatio` (regime volátil).
- Arquivos: `MQL5/Experts/StraddleImpulse/` (v0.1 original, v0.1.1, v0.2, `.ex5`, `RESULTADOS.md`).

## 3.1 Como foi testado
- Compilação com o MetaEditor do IC. Backtests em terminal **IC isolado** (`C:\VectraGuard_MT5_Tester`, portátil, servidor ICMarketsSC-Demo) via `terminal64.exe /portable /config:x.ini`, **XAUUSD M1, modelo 4 (ticks reais, "100% de ticks reais")**, ticks de 01/04 a 31/10/2026. Depósito US$ 10.000 no primeiro teste e US$ 1.000.000 nas calibrações (para não quebrar a conta). Lote 0,10; comissão real do IC (US$ 0,35 por lado) aparece no relatório.
- Resultados lidos do relatório HTML do tester. Contas por hora/mês/dia feitas por mim somando as linhas de negociação do relatório.
- Metodologia: descoberta em abril–julho, validação em agosto–outubro (não usada na escolha), grades pequenas definidas antes.

## 4. Resultados (todos em ticks reais, com comissão)
| Teste | Resultado |
|---|---|
| Base v0.1.1, US$ 10 mil | conta a US$ 75 em 9/04 (6.604 ops em 7 dias) |
| Base, US$ 1 mi, 7 meses | 93.046 ops, líquido **−US$ 42.632**, FL 0,91, payoff −US$ 0,46/op, 57% de acerto, duração média 19 s. **Preço +US$ 22.500; comissão −US$ 65.132** |
| Base por mês (preço, sem comissão) | abr −2,4k; mai +5,2k; jun +12,6k; jul +5,7k; ago +6,0k; set +0,1k; out −4,7k |
| Base por hora do servidor | 16h e 17h ≈ +US$ 15 mil dos +22,5 mil; ~US$ 0,50–0,56 de preço/op contra US$ 0,70 de comissão (negativo mesmo ali) |
| Sensibilidade ±20% (distância 120/180, SL 72/108, início do trailing 48/72) | −US$ 36 mil a −US$ 49 mil; FL 0,89–0,92; menos operações = perde menos |
| Pausa 0/120/600 s × movimento mín. 0/40/80 pts (abr–jul) | todos negativos (−US$ 18,7 mil a −US$ 0,6 mil); melhor 600 s/40 pts −US$ 643; **validação ago–out −US$ 3.452** (FL 0,83) |
| Distância 150/300/500 × SL 90/200/400, pausa 600 s | todos negativos; melhor 300/90 −US$ 309; **validação −US$ 3.113** (FL 0,83); SL maior piora sempre |
| Fade (limit contra o movimento), 8 combinações | muito pior: FL 0,66–0,86; −US$ 7 mil a −US$ 12 mil |
| Abertura NY (16–18h) / Londres (10–12h) × movimento máx. 0/15/30 pts, pausa 120 s | NY ≤ 15 pts −US$ 9 (FL 1,00); demais −US$ 0,8 a −1,4 mil. **Validação NY ≤ 15: +US$ 174** (2.703 ops, FL 1,01, +US$ 0,06/op): empate estatístico (erro padrão ~US$ 0,2) |
| Regime volátil do repo Nyao (ATR H1 ≥ 20 ou 34 × aceleração M1 ≥ 2×; SL/distância/trailing 100 pts, sem TP) | −US$ 37.277 / −2.678 / −10.040 / **−989** (482 ops, FL 0,78) |

## 5. Pesquisa na internet e GitHub
- "Gold Hammer HFT EA" e o perfil do TikTok: **nada encontrado**. Só dezenas de EAs de ouro semelhantes no MQL5 Market, com resultados do próprio vendedor.
- [M1 Gold Scalper EA](https://www.mql5.com/en/market/product/163733): Buy Stop/Sell Stop a cada barra M1, 30 pts, expira em 2 min; SL 500/TP 400; sem números de desempenho; avaliações ruins (forward em demo não bate com o backtest).
- [Gold Breakout Straddle](https://www.mql5.com/en/blogs/post/773794): 91 operações, FL 3,31, 86% de acerto; sem período, depósito nem custos.
- [Nyao Straddle](https://github.com/elrizwiraswara/nyao_scalper_mt5) (BSD): straddle US$ 1, SL e trailing US$ 1, sem TP, só com ATR(14) H1 ≥ US$ 34 e ATR(7) M1 ≥ 2× a média; autor diz que **82% do lucro de +239% veio de um único evento** (queda do ouro jan–fev/2026), que o tester enche ordens sem atraso e que 2022–2024 não teve operações.

## 6. O que não foi possível / limites
- **Nenhuma configuração lucrativa após custos.** A lógica rende ~US$ 0,24–0,56 de preço/op contra ~US$ 0,70 de comissão; lote maior não muda a razão.
- Não testado: conta **sem comissão** (terminal isolado é raw/com comissão); janeiro–março/2026 (exige baixar ticks; é onde o Nyao obteve seu lucro); spread/slippage/latência reais (o tester não modela; para um EA de 19 s/op, tende a piorar o resultado); a **"Cumulative P/L Target 100"** do vídeo (semântica é palpite: provável fechamento do ciclo ao acumular US$ 100 no lote 1,0); straddle "mastigado" (duas pernas na mesma sessão); notícias de alto impacto; sessões Ásia/Londres/NY separadas; só 7 meses de dados.
- Escolhas com viés de olhar resultado: janela de NY (16–18h) e horas escolhidas pós-fato; só a validação ago–out é independente.

## 7. Perguntas para o analista
1. A conclusão "preço ~US$ 0,24/op < comissão ~US$ 0,70/op" está correta metodologicamente, ou o tester (ordens stop com ticks reais, sem atraso) distorce o preço?
2. O vídeo é simulação; o que a "Cumulative P/L Target" e a "Daily Target 10.000" provavelmente fazem, e vale testar?
3. Existe uma classe de lógica de entrada (além de breakout, fade, regime e sessões) que mereça teste?
4. Como testar de forma confiável dado que o tester não modela slippage/latência e só há 7 meses de ticks?
