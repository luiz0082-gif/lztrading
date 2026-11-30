# MicroMomentum v2.50 e v2.60 na IC Markets — posições presas e fuso (2026-10-27)

Fontes: `MQL5/Files/MicroMomentum/XAUUSD_1050` (v2.50) e `XAUUSD_1060` (v2.60) no terminal IC (`010E0471...`): 282 trades de `trades.csv` (13–27/10), `params.csv` de 57 sessões, logs do Experts de 22–27/10, candles M15 do MBA (IC, 2024–2026, com `utc_time`) e o código `MicroMomentum_v250/v260.mq5`. Lote 0,01 (US$ 0,01 por ponto). Nada foi alterado. Análise exploratória; amostras de 26–27/10 são pequenas.

## 1. O fuso não mudou no dia 25 (fato)
- Em 65.461 candles M15 e em todos os trades, `servidor − UTC = +3 h` e `servidor − PC (BRT) = +6 h` de 14/10 até 27/10, sem salto.
- O que mudou em 25/10 foi o **horário de verão europeu** (Londres UTC+1 → UTC+0): a abertura de Londres passou de 07:00 para 08:00 UTC. O servidor da IC segue o fechamento de Nova York e só muda quando o horário de verão dos EUA acabar: **1º/11** (Nova York abre às 14:30 UTC em vez de 13:30; servidor UTC+3 → UTC+2 a partir de 2/11).
- v2.50 e v2.60 usam janelas em **UTC** (`TimeGMT()`): 07–09, 14–16 e 17–18 UTC. O log mostra a janela abrindo às 07:00:00 UTC (04:00 do PC) em 26/10 e 27/10, como devia. Janelas em hora do servidor (ex.: LondonDrop, padrões "12:15 servidor") sofrerão o deslocamento em 2/11.

## 2. Desempenho por fase e por janela (fato)
| | v2.50 13–20/10 | v2.60 13–20/10 | v2.50 21–23/10 | v2.60 21–23/10 | v2.60 26–27/10 |
|---|---|---|---|---|---|
| trades | 77 | 69 | 12 | 97 | 27 |
| líquido US$ | 41,35 | 79,46 | 15,89 | 44,99 | −8,65 |
| presos > 10 min | 19,5% | 18,8% | 66,7% | 18,6% | 22,2% |
| presos > 60 min | 11,7% | 7,2% | 8,3% | 3,1% | 11,1% |
O v2.50 não aparece depois de 23/10 (só o v2.60 roda). Em 13–20/10 os dois tiveram o mesmo perfil de trades presos (~19%).
**Dentro × fora das janelas UTC do preset:** dentro (231 trades): 15,2% presos > 10 min, 5,6% > 60 min, MAE mediano −101 pts; **fora (51 trades): 49,0%, 15,7%, −211 pts**. A janela filtra quem fica preso. Nos últimos dias o filtro esteve desligado ou instável: `InpAllowWindowsEnable` mudou entre true e false pelo menos 5 vezes entre 23 e 27/10 (sessões S190342, S225555, S131230, S003332 no v2.60 e S190429 no v2.50) e 43 dos 51 trades fora da janela são de 21/10 em diante (23:03 a 01:55 UTC, abertura do domingo/segunda).
**Por bloco:** 07–09 UTC: 47 trades, 21% presos; 14–16 UTC: 180 trades, 13% presos; 17–18 UTC: 4 trades; fora: 51 trades, 49%.

## 3. Os "presos" (fato)
17 episódios com posição > 30 min: 7 em 13–20/10 (~6 dias úteis) e 10 em 21–27/10 (~5 dias úteis). Em média 1,94 posições presas por episódio; 5 episódios com 3 ou mais posições ao mesmo tempo (`InpMaxOpenPositions=3` abre três entradas quase juntas: 16/10 17:06–17:07, 19/10 17:49–17:53, 14/10 10:06–10:13). Em 23/10 o limite passou a 2 e depois a 1, e em 27/10 está em 1.
Os mais pesados recentes: 26/10 14:06 UTC venda presa **18,3 h** (MAE −3.263 pts = US$ 32,6, saiu em `TP_MONEY`); 26/10 07:58 UTC venda presa 194 min (MAE −1.214, fechada à mão); 25/10 23:43 UTC compra presa 92 min (fora da janela); 26/10 01:17 UTC compra presa 38 min (fora da janela, fechada à mão).

## 4. Há efeito do fim do horário de verão europeu? (hipótese, evidência fraca)
- Plausível pelo calendário: a janela 07–09 UTC era "07:00 = abertura de Londres"; desde 26/10 a hora 07:00–08:00 UTC é pré-abertura. Em 26/10 houve 4 entradas nessa hora (07:04, 07:31, 07:47, 07:58 UTC): 2 ficaram presas (25 min e 194 min).
- Os dados históricos não mostram um deslocamento claro: razão entre o range M15 das 08h e das 07h UTC (3 semanas antes × 3 semanas depois do fim do DST europeu): 2024 0,83 → 0,97; 2025 1,13 → 1,09; 2026 0,97 → 1,19 (só 2 dias). Spread médio por hora UTC praticamente igual antes e depois (8,3 → 8,2 às 07h; 8,1 → 8,7 às 08h). A parcela do range diário dentro de 07–09 UTC: 8,6% → 9,9% (2024), 9,2% → 8,2% (2025).
- Conclusão: o efeito de fuso **não se sustenta com esses dados**; o que explica melhor o aumento de presos é a janela desligada/instável e as várias mudanças de configuração. A mudança de 1/11 (EUA) é a que mexe na janela 14–16 UTC (abertura de Nova York passa de 13:30 para 14:30 UTC), mas ainda não aconteceu.

## 5. Configuração instável (fato)
Entre 23 e 27/10, o v2.60 teve pelo menos 14 sessões com mudanças em `InpAllowWindowsEnable`, `InpTPMode` (dinheiro ↔ pontos), `InpRecoilPoints` (100 ↔ 80), `InpPendEnable` (liga/desliga ordem pendente LIMIT), `InpMaxOpenPositions` (3 → 2 → 1 → 2 → 1) e meta/stop diário (US$ 15/30 → 45/500 → 20/20). Em 24 e 26/10 (sessões S165955 e S200054) o filtro de janelas estava desligado. Comparar o desempenho "nos mesmos horários" entre esses dias sem fixar a configuração mistura os efeitos.

## 6. O que não foi possível verificar
Não há `trades.csv` do v2.50 depois de 23/10; sem ticks da IC por trade, não reconstruí a trajetória intradia dos presos; o efeito do fuso em 2/11 só poderá ser medido depois da mudança; a amostra de 26–27/10 (27 trades, 15 dentro da janela) é pequena.
