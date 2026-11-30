# MERIDIAN B3 v1.00 — Noise-Band Intraday Momentum Engine

Arquivos: `MQL5/Experts/Meridian_B3/Meridian_B3.mq5` (fonte único), `presets/Meridian_B3_WIN_BASE.set`,
`tools/meridian/mrd_clear.py` (roda o tester da Clear e resume pelo CSV do EA), relatório do tester em
`docs/relatorios/meridian/MRD_BASE_20260302.htm`.

Dependência única: `<Trade\Trade.mqh>` (biblioteca padrão do MT5). Sem DLL, sem API, sem Python em execução.

## 1. Auditoria dos adversários (fatos lidos no código)

| | MM B3 v1.12 | MM B3 v1.20 | MM B3 v1.30 | FluxMatrix B3 v3.00 |
|---|---|---|---|---|
| Sinal | impulso do bid: ≥ 50 pts em 1 s, recuo ≤ 35 % | igual | igual | varredura de liquidez + fluxo de candle + EMA200, nota ≥ 65 |
| Tendência | ER de 10 velas M1; contra exige impulso × 1,5 (não bloqueia) | igual | igual | filtro EMA200 rígido |
| Saída | TP fixo, recuo, tempo e escape **só no lucro**; nunca fecha negativo | igual + SL em R$ por posição | alvo do cesto no preço médio; stop do cesto só após a última perna | TP/trailing por posição e por cesto |
| Lote | fixo | **escada 1→10 contratos**, +1 a cada entrada | escada + **recovery** até 4 pernas a 150 pts | **martingale ×2**, 3 níveis (1+2+4+8) |
| Stop | desligado | R$ por posição (preset do sábado) | R$ do cesto | proteções monetárias desligadas |

Limitações e bugs observados:
- **Sinal sem direção própria.** O impulso usa só o bid e os extremos de 1 s. As pesquisas do projeto (23/10) mostram que o ganho vem do formato (alvo pequeno, sem stop), não da previsão.
- **Sinal velho ao retomar** (12/11, v1.12): o buffer de ticks enche durante a pausa; ao retomar, entrou 9 ms depois num repique antigo. Segue presente em v1.12/v1.20/v1.30.
- **Filtro de tendência binário**: ER 0,346 contra mínimo 0,35 deixou passar compra em queda.
- **Risco de cauda aberto**: sem stop a posição fica presa (−1.175 pts no caso real). Na v1.20 a escada multiplica isso por até 10; na v1.30 o cesto chega a 50 contratos.
- **Tester da Clear**: stop/TP de servidor disparam falso (`TP_SERVIDOR_SUSPEITO`), o que infla resultados dos MM testados com saída no servidor.
- FluxMatrix: grade esgotada fica sem saída; `BuildSetupDiagnosis` e `MonitorTakeProfitMoney` nunca são chamadas (auditoria de 09/10).

Componentes que merecem respeito: buffer circular de ticks, telemetria CSV completa, confirmação de execução, anti-preso
(sair no zero a zero após excursão negativa) e o líquido calculado por pontos no tester.

Não analisado: relatórios de backtest dos MM (não havia arquivos de relatório disponíveis; o resultado de "R$ 20 mil/mês" não foi verificado).

## 2. Decisão: caminho B

- **Caminho A (novo HFT)** contraria a evidência do próprio projeto: custo a mercado no WIN ≈ 13 pts por operação contra ganho bruto de
  1–2,5 pts (21/10); 0 de 480 sinais de fluxo positivos (23/10); B3_OFI_HFT com fator de lucro 0,62 em 3 meses; TickRider negativo.
- **Caminho B (substituto do Flux Matrix sem martingale)** busca movimentos de centenas de pontos, onde 13 pts de custo pesam pouco.

## 3. Estratégia (hipótese, não fato)

- **Tese:** preço fora da faixa de ruído do horário tende a continuar no mesmo sentido até o fim do pregão (momentum intradiário).
- **Dados:** candles M1 fechados do símbolo; ticks para execução e proteção.
- **Faixa de ruído:** para cada minuto `m`, `ruido(m)` = média, nos últimos 14 pregões, de `|fechamento(m)/abertura − 1|`.
  `superior = max(abertura, fech. anterior) × (1 + ruido)`; `inferior = min(abertura, fech. anterior) × (1 − ruido)`.
- **Gatilho:** na grade de 5 min, fechamento M1 acima da superior (compra) ou abaixo da inferior (venda), do lado certo do VWAP,
  excesso ≤ 1,5 largura de ruído e nota ≥ mínima do regime.
- **Nota (0–100):** rompimento 30 · estrutura (VWAP, abertura, fech. anterior) 20 · eficiência do pregão 20 · microfluxo de ticks 20 ·
  volatilidade 10 · −5 por rompimento que já falhou no dia.
- **Regime:** amplitude do dia ÷ amplitude normal do horário e eficiência do pregão → LATERAL, DIRECIONAL, ALTA_VOL, BAIXA_VOL.
  Só desloca a nota mínima, dentro de −15 a +25. Determinístico, sem aprendizado (2 operações/dia não dão amostra para aprender).
- **Entrada:** a mercado; se o microfluxo dos últimos 15 s estiver limpo contra, espera até 20 s; cancela se o preço voltar para a faixa.
- **Invalidação (saída lógica):** fechamento M1 volta para dentro da faixa ou cruza o VWAP, na grade de 5 min.
- **Outras saídas:** fim de dia 17:30; emergência R$ 200 por operação; limite diário; opcionais desligados: TP, break-even, trailing por ATR, saída por falta de progresso.
- **Sem:** martingale, grade, recovery, aumento de lote após perda.
- **Falsificação:** fator de lucro < 1,1 ou resultado dependente de menos de 5 operações em janela nova; perda maior que a emergência de forma recorrente (derrapagem).

## 4. Risco

| Proteção | Efeito | Padrão |
|---|---|---|
| Emergência por operação (R$) | fecha a mercado | ligada, R$ 200 |
| Stop Loss de preço (virtual ou servidor) | fecha | **desligado** |
| Limite de perda diária (com flutuante) | fecha e bloqueia o dia | ligado, R$ 300 |
| Trava de drawdown desde o pico | bloqueia entradas até RESET DD | ligada, 10 % |
| Perdas seguidas | pausa entradas | 3 perdas, 120 min |
| Máx. operações/dia, espera de reentrada | bloqueia entradas | 4 e 15 min |
| Spread, pico de spread, buraco de ticks | bloqueia entradas | 15 pts, 3×, 20 s |
| Posição externa em conta netting, margem, negociação bloqueada | bloqueia entradas | ligados |

Operar sem Stop Loss de preço: a emergência e o limite diário são executados pelo EA. Sem terminal/VPS ou em gap, a perda pode passar
dos valores. O stop de servidor existe (`InpUseStopLoss=true`, `InpSLServer=true`) e fica desligado por padrão; no tester da Clear ele dispara falso.

## 5. Arquitetura (um arquivo, seções)

Tick Engine (buffer circular, velocidade, aceleração, eficiência, agressor) · Market Data (perfil de ruído, contexto do dia, VWAP, ATR) ·
Regime · Signal/Entry (nota, espera do microfluxo) · Exit (por tick e por candle) · Risk · Execution (retcodes, repetição, confirmação) ·
Position (reconciliação, resultado pelos negócios do histórico) · Logger (4 CSVs) · Painel · Controller (`OnTick`).

CSVs em `MQL5\Files\Meridian_B3\<símbolo>_<magic>\`: `events.csv`, `decisions.csv` (toda avaliação, com as 5 notas, regime, spread e motivo),
`trades.csv` (MFE/MAE, motivo de saída, líquido próprio e da corretora), `summary.csv` (dia, rejeições por motivo).

## 6. Backtest executado (Clear, ticks reais)

Configuração: `WIN$N`, M1, "cada tick baseado em ticks reais", 02/03/2026 a 11/11/2026, depósito R$ 20.000, 1 contrato, preset BASE sem ajuste,
taxas R$ 0,50 por operação já descontadas, saídas virtuais.

| Métrica | Valor |
|---|---|
| Operações | 164 (74 compras, 90 vendas) |
| Líquido | **+R$ 3.909** (corretora: +R$ 3.991 antes das taxas) |
| Fator de lucro | 1,55 |
| Acerto | 29 % |
| Ganho médio / perda média | R$ 228,6 / −R$ 60,9 (3,75 : 1) |
| Expectativa por operação | +R$ 23,8 |
| Pior operação | −R$ 202,5 |
| Drawdown máximo (fechado) | R$ 1.800 (9 % do depósito) |
| Recovery factor | 2,17 |
| Maior sequência de perdas | 12 |
| Dias com operação / positivos | 91 / 34 |
| Pior dia / melhor dia | −R$ 302 / +R$ 777 |

Por mês: mar +1.150 · abr +278 · mai +510 · jun −477 · jul +2.004 · ago +452 · set −95 · out −296 · nov +383 (6 de 9 positivos).
Março–junho (primeiro período olhado): +R$ 1.461. Julho–novembro (não usado em nenhuma escolha): +R$ 2.448.

Por saída: fim de dia 32 ops, +R$ 9.581 · volta para a faixa 86 ops, −R$ 4.852 · VWAP 42 ops, −R$ 211 · emergência 2 ops, −R$ 403.
Por regime na entrada: DIRECIONAL 80 ops, +R$ 3.670 · LATERAL 80 ops, +R$ 356.

Ressalvas:
- **Concentração:** as 5 maiores operações somam R$ 3.456; sem elas o líquido cai para R$ 454. É perfil de seguidor de tendência: depende de poucos dias fortes.
- Tester da Clear é otimista (sem fila, sem derrapagem). A amostra é de 164 operações e um único caminho.
- Um teste anterior no WINZ26 (15/10–11/11) deu −R$ 142 em 24 operações.
- Não houve walk-forward nem teste de sensibilidade completo. Uma bateria parcial (mar–jun) mostrou grade de 30 min pior que a de 5 min.

## 7. Como rodar o primeiro backtest

Strategy Tester da Clear: EA `Meridian_B3\Meridian_B3`, símbolo `WIN$N` (ou o contrato vigente), M1, "Cada tick baseado em ticks reais",
depósito R$ 20.000, preset `Meridian_B3_WIN_BASE.set`. Manter `InpSLServer=false` e `InpNetFromPoints=true`.
Por linha de comando (terminal da Clear fechado): `python tools/meridian/mrd_clear.py "WIN$N" "BASE|" "2026.03.02:2026.11.11"`.

Parâmetros que mais importam: `InpBandMult`, `InpEntryGridMin`/`InpExitGridMin`, `InpMinScore`, `InpExitOnBand`/`InpExitOnVwap`,
`InpTradeLossCapMoney`, `InpDailyLossMoney`, `InpLots`.

Próximos testes, nesta ordem: (1) janela nova quando houver (dez/2026); (2) sensibilidade de `InpBandMult` 0,8–1,2 e nota 40–60;
(3) derrapagem de 1 tick por lado; (4) demo no WIN por 20 pregões antes de conta real.
