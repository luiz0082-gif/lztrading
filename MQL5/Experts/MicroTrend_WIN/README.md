# MicroTrend WIN v2.01

EA WIN M1: rompimento da máxima/mínima do candle anterior + alinhamento EMA 9/21 + filtro de ATR. Entrada por tick, uma posição por vez.

## O que mudou da v2.00 para a v2.01 (controle de perdas)

Diagnóstico feito pelo código (não havia log nem CSV da v2.00 para medir; ver "Não verificado").

| Problema na v2.00 | Correção v2.01 |
|---|---|
| `InpServerOffsetHours=3`: na Clear o servidor já é Brasília, então a "janela B3 09–17" virava 12–20 h do servidor (perdia a manhã e operava no fim do pregão) | offset padrão **0** |
| SL de 40 pts ligado por padrão (viola o perfil sem SL; 40 pts ≈ ruído de 1 candle do WIN) | `InpUseStopLoss=false` |
| Sem SL, nada limitava a perda | saída de emergência por R$ (25), invalidação do rompimento, saída por tempo, perda diária |
| Reentrada imediata após perda no mesmo candle (até 3x) | cooldown 90 s pós-perda, 2 entradas/candle |
| Perseguia o preço depois do rompimento | `InpMaxChasePoints` 15 pts (`CHASE_TOO_FAR`) |
| Spread 3 ticks (15 pts) = 37% do alvo curto | spread máx. 2 ticks |
| TP/SL/trailing de servidor (artefato no tester da Clear) | TP/SL/trava virtuais via `LZB3Virtual.mqh` (`InpStopsServidor=false`) |
| Sem fechamento do dia | `LZB3Eod.mqh` 17:30 |

Risco real sem SL: a posição fica exposta até TP, invalidação, tempo, emergência ou 17:30. Todas as saídas são **por software**: sem terminal/VPS conectado não protegem.

## CSV (padrão `docs/CSV.md`, schema 1.0, delimitador `;`)

`MQL5/Files/LZTrading/MicroTrend_WIN/events/MicroTrend_WIN_events_YYYY-MM.csv`
`MQL5/Files/LZTrading/MicroTrend_WIN/trades/MicroTrend_WIN_trades_YYYY-MM.csv`

- Append mensal; cabeçalho único; se o cabeçalho não bater, grava em arquivo `_v<versão>`.
- EVENTS: `INIT, DEINIT, MARKET_STATE, SIGNAL, BLOCK, ORDER_SEND, ORDER_REJECTED, ORDER_PLACED, POSITION_OPEN, POSITION_MODIFY, POSITION_CLOSE, RISK, WARNING, ERROR, DAY_RESET`.
- BLOCK sempre com `reason_code`: `VOLATILITY_LOW, SPREAD_HIGH, MAX_POSITIONS, MAX_ENTRIES_BAR, SESSION_ENDING, DAILY_LOSS_REACHED, DAILY_TARGET_REACHED, MAX_TRADES_DAY, COOLDOWN, CHASE_TOO_FAR, STOPS_INVALID, BROKER_REJECT`. Registrado no máximo uma vez por candle/motivo/direção.
- TRADES: uma linha por operação, `exit_reason` em `TP, SL, TRAIL, BREAKEVEN, TIME_EXIT, EMERGENCY, SIGNAL_EXIT (invalidação), SESSION_CLOSE, MANUAL, UNKNOWN`, com MFE/MAE em pontos e R$.
- Campos específicos: `atr_points, atr_ref_points, ema_fast, ema_slow, old_sl, new_sl, profit_points, trail_*` (events); `entry_slippage_points, spread_entry_ticks, atr_entry_points, break_level, mfe_points, mae_points, be_done, trail_done, emergency_loss_money, net_points` (trades). `profit_points` e `*_points` em pontos; dinheiro em R$ com ponto decimal.
- Ausência = campo vazio. `risk_money/planned_rr/realized_r` ficam vazios com SL desligado.
- Um arquivo por EA e mês; várias instâncias do mesmo EA gravariam no mesmo arquivo (use o `instance_id` para separar).

## Não verificado

- Compilou com 0 erros e 0 avisos; **não foi rodado** no tester nem em demo. Os CSV nunca foram gerados.
- Os valores novos (emergência R$ 25, invalidação 30 pts, 8 min, cooldown 90 s, chase 15 pts) são hipóteses de proteção, não resultado de calibração. Rodar o tester (ticks reais, WINZ26) e analisar o `trades.csv` por `exit_reason` antes de ajustar.
- Se o servidor do operador não for Brasília, ajustar `InpServerOffsetHours` (o INIT imprime servidor × B3 calculado).
- Perda diária usa deals do histórico; no tester da Clear o `DEAL_PROFIT` pode vir desalinhado do bid/ask (ver memória do tester).
