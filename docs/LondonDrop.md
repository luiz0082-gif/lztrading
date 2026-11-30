# LondonDrop — documento da estratégia (hipótese em teste)

EA: `MQL5/Experts/LondonDrop/LondonDrop.mq5` · Versão 1.02 · **EA de demonstração/teste. Nenhuma lucratividade está provada.**
Origem: `docs/relatorios/RELATORIO-MBA-ANALISE-COMPLETA-2026-10-13.md` e a varredura de horários de 2026-10-13.

## 1. Tese e mecanismo esperado

**Tese.** O ouro (XAUUSD) tende a cair no candle M5 das 10:25 de Londres e arredores (09:50–10:25), em dias úteis.

**Mecanismo esperado (hipótese, não testada).** Possível relação com o leilão de ouro das 10:30 de Londres. Não há evidência causal; o horário acompanha o relógio de Londres (muda 1 h em UTC com o horário de verão do Reino Unido).

## 2. O que foi observado (fatos medidos)

- Candle M5 de 10:25 de Londres: média −123 pts, 70% dos 367 dias negativos, t = −8,8, FWER p = 0,001 (IC e FP). Por ano (M15 de 10:15): 2024 −24, 2025 −57, 2026 −237 pts.
- Venda às 10:20/10:25 de Londres, meta 350 pts, saída em 60 min (IC, 367 dias, spread real por horário + 2 pts de slippage): média líquida +147 a +158 pts/dia, pior dia −2.004 a −2.128, drawdown −2.537 a −2.872.
- Segurar até 23:30 sem proteção: pior dia −16.264 pts. Com trailing ativando em 150 pts: −6.105 (10:25) / −3.194 (10:20), média +135 a +166 (versão otimista) e +128 a +143 (conservadora).
- Metas ≥ 500 pts (incluindo 1.500 pts = US$ 15 em 0,01 lote) **não têm suporte**: nenhum horário valida e a média líquida é ≤ 0.
- Comprar, outros horários e outros padrões: reprovados na varredura.

## 3. Regra operacional (padrões do EA)

| Item | Valor padrão | Onde configurar |
|---|---|---|
| Direção | E1 VENDA; E2 COMPRA; E3 VENDA (cada entrada tem a sua) | 03 e 03B |
| Entradas (v1.03) | **E1** venda 10:20, **E2** compra 23:00 e **E3** venda 02:20, todas no relógio de Londres, cada uma com `true/false`, direção, relógio e tolerância (somente a E2 tem: 120 s; E1 e E3 sem tolerância). Servidor = Londres + 2 h (salvo 25/10 a 01/11, quando é + 3 h); Brasília = Londres − 4 h até 25/10 e − 3 h depois | 03 e 03B |
| Operações por dia | 3 (uma por entrada; posições independentes, podem coexistir) | 11 |
| Lote | 0,01 (fixo) ou calculado pela meta (opcional) | 07 |
| Alvo | US$ 5,00 por operação (500 pts em 0,01 lote), enviado ao servidor | 09 |
| Meta diária | **desligada** por padrão (valor 15 = 3 alvos, se ligar) | 09 |
| Trailing | **desligado por padrão** (opcional). Estilo PieceTrend: ativa em 150 pts, distância D = 0,60·A·(máx/A)^0,82, vira SL no servidor; o TP é retirado ao ativar (por isso fechava ganhos em centavos) | 10 |
| Stop loss | **desativado** (existe e é opcional) | 08 |
| Saída por tempo | 23:30 do servidor (obrigatória, ligada); saída por tempo máximo de posição opcional | 09 |

Ligação entre setores feita no código: a meta em dinheiro (09) vira pontos pelo lote (07); o modo de lote `BY_TARGET` usa a meta do setor 09.

## 4. Invalidação e bloqueios

O EA **não entra** (e registra o motivo no CSV) quando: spread > 25 pts, tick velho (> 15 s), notícia USD de alta importância a ±10 min da entrada, dia da semana/data bloqueada, meta diária atingida, perda diária ou semanal acima do limite, circuit breaker ativo, pausa manual ou kill switch, margem insuficiente, janela de entrada perdida, negociação desabilitada.

## 5. Custos assumidos nos testes

Barras de bid; spread mediano por horário dos últimos 120 dias (≈ 8–10 pts) + 2 pts de slippage; sem comissão e sem swap (o fechamento antes de 00:00 do servidor evita o swap). **O spread real em horário de notícia pode ser maior.**

## 6. Riscos

**Operar sem stop loss.** A perda não é limitada por ordem de stop. O risco vem de dias de tendência contra a venda.
- Pior dia observado na janela de 60 min: −2.128 pts. Segurando até 23:30 sem proteção: −16.337 pts (US$ 163 em 0,01 lote).
- Perda flutuante máxima observada (entrada 10:25, saída 60 min): 2.379 pts. Entrada 09:50, saída 240 min: 5.468 pts.
- O stop de desastre no servidor (setor 08) e a saída de emergência por perda (setor 07) são opcionais e estão desligados.
- O trailing depende de o preço **atingir a ativação**; dias que andam contra desde a abertura não são protegidos por ele.
- O programa depende de terminal e conexão ativos; se o terminal cair, só o TP e o trailing já enviados ao servidor continuam valendo. A saída das 23:30 e o trailing virtual param.
- Gap de fim de semana e swap não são cobertos pela saída das 23:30 se o EA estiver parado.

## 7. Hipóteses não verificadas

- Que o efeito continue depois de 25/10/2026 (mudança de horário do Reino Unido), em outros regimes de volatilidade e fora de 2025–2026.
- Que a execução real (spread, slippage, requotes) bata com os custos assumidos.
- Que o trailing se comporte em tempo real como na simulação (a simulação usa barras M5/M1; a ordem dos preços dentro da barra é desconhecida).
- Que o efeito tenha causa em fluxo ligado ao leilão do ouro.

## 8. Critérios de falsificação (teste em demo, a partir da entrada em operação)

Avaliar após 40 sessões úteis (ou 8 semanas), sem mudar a regra no meio:
- **Rejeitar** se a média líquida por operação for ≤ +30 pts (≈ US$ 0,30 em 0,01 lote) ou se menos de 52% dos dias forem positivos, ou se o pior dia superar −4.000 pts.
- **Rejeitar** se, depois de 25/10, o ganho médio no candle das 10:25 de Londres ficar acima de −30 pts (efeito sumiu) ou se o padrão aparecer no horário de UTC fixo (não acompanha Londres).
- **Aprovar para lote real pequeno** somente se a média ≥ +100 pts, ≥ 60% de dias positivos e drawdown ≤ −3.500 pts.

## 9. Telemetria

CSV em `MQL5\Files\LondonDrop\` (separador `;`, ANSI): `LondonDrop_events_AAAA-MM.csv`, `_trades_`, `_daily_`, `_decisions_`. Schema `LD1`. Os motivos de bloqueio estão em `reason_code` (por exemplo `SPREAD_HIGH`, `NEWS_NEAR`, `DAILY_TARGET_REACHED`).

## 10. Versão

**1.02 (2026-10-13):** padrões alterados após a operação de 13/10/2026 (fechou com US$ 0,63 pelo trailing e o ouro caiu mais ~3.700 pts depois): trailing **desligado**, saída de emergência por perda flutuante **ligada em US$ 15** (1.500 pts em 0,01 lote). Preset `LondonDrop_BOM_TP5_emerg15.set`. Em 367 dias (M5, entrada 12:20 do servidor, TP 500 pts, saída 23:30): média +192 pts/dia, 84% dos dias positivos, pior dia −1.500 pts (emergência), drawdown −6.000 pts, TP batido em 309 dias, emergência acionada em 56. No M1 de 2026 (145 dias): média +197. Sem emergência: média +195, 93% positivos, mas pior dia −16.337 pts.

**1.01 (2026-10-13):** corrige bug do horário de entrada. A janela era comparada no relógio de Londres, mas o dia do servidor vira às 00:00 (Londres ainda em 22h/23h do dia anterior); por isso, depois do primeiro dia, todo dia era marcado `SKIP:MISSED_WINDOW` na virada do dia e nenhuma operação era feita (visto no Strategy Tester: 0 operações). Agora o horário de entrada é convertido para hora do servidor (com o deslocamento do relógio escolhido) e comparado no relógio do servidor.


1.00: primeira versão. Compilada sem erros nem avisos. **Não foi executada em terminal nem em Strategy Tester.**

## 3B. Horários de entrada (v1.03, 2026-10-19)

| Entrada | Direção | Londres | Servidor hoje (UTC+3) | Brasília até 25/10 | Brasília depois de 25/10 |
|---|---|---|---|---|---|
| E1 | VENDA | 10:20 | 12:20 | 06:20 | 07:20 |
| E2 | COMPRA | 23:00 | 01:00 | 19:00 | 20:00 |
| E3 | VENDA | 02:20 | 04:20 | 22:20 | 23:20 |

- Cada entrada tem `true/false` próprio (`InpUseEntry1`, `InpUseEntry2`, `InpUseEntry3`), todas ligadas por padrão, e **tolerância própria** para abrir depois do horário (`Inp...WindowSeconds`). A tolerância de **2 min (120 s) vale somente para a abertura do servidor (E2, 01:00)**: o mercado do ouro reabre e o spread demora a normalizar, então a E2 pode abrir até 01:02. **E1 e E3 não têm tolerância** (`0`): vale só a primeira avaliação a partir do horário (aceita até 2 s de atraso do tick/relógio); se spread, tick velho ou notícia bloquearem naquele momento, o horário do dia é perdido.
- Relógio de cada entrada (`InpEntryClock`, `InpEntry2Clock`, `InpEntry3Clock`): **LONDRES** (com horário de verão do Reino Unido automático; padrão), SERVIDOR, UTC, LOCAL (relógio do PC) ou CUSTOM (UTC + `InpCustomUtcOffsetMin`, padrão −180 = Brasília fixo). Em 25/10/2026 o Reino Unido volta ao horário de inverno: com o relógio LONDRES as entradas ficam nos mesmos horários de Londres e só a hora local muda (+1 h). Se o padrão que você observou estiver preso à hora do servidor ou de Brasília, escolha SERVIDOR ou CUSTOM naquela entrada.
- **Domingo (abertura semanal):** a compra E2 de domingo é válida. Domingo 23:00 de Londres = domingo 19:00 local = segunda 01:00 do servidor. `InpTradeSunday` (ligado por padrão) libera o domingo no calendário de Londres, mas só a partir das 22:00 de Londres (antes disso o mercado está fechado, então E1 e E3 nunca operam no domingo). Sábado continua desligado.
- **Nenhuma entrada é pulada por haver outra posição aberta.** Cada entrada abre e gerencia a sua própria posição (TP, emergência, trailing, saída das 23:30 do servidor): a compra da E2 pode ficar aberta enquanto a venda da E3 abre, o que exige conta **HEDGING** (com mais de uma entrada ligada o EA recusa iniciar em conta netting). O magic da entrada n é o magic base + (n − 1): a E1 mantém o magic de antes. Limites (perda diária, semanal, circuit breaker, meta diária, 3 operações por dia) valem para a soma das três; a emergência (−US$ 15) vale por posição; o botão FECHAR AGORA fecha todas.
- O comentário da ordem e o `trade_id` levam o número da entrada (`LondonDrop_E2`, `..._E2`), e o `decision_id` também.
- **Evidência (MBA, ouro IC, sem stop, saída 23:30):** a E2 (compra 01:00 do servidor; M15, 23/01/2024 a 16/10/2026, 682 dias, alvo 500 pts como o TP de US$ 5, spread 20 pts) atinge o alvo em 88,4% dos dias, média +41,5 pts/dia (+66,7 na descoberta, +3,6 na validação; positiva em 2 dos 3 anos), perda média nos dias sem alvo −3.458 e pior dia −17.465. A E3 (venda exatamente às 04:20 do servidor; M5, 15/05/2025 a 16/10/2026, 369 dias, spread 20 pts): alvo de 300 pts 94,9% (+24 pts/dia), 400 pts 93,0% (+22), **500 pts 89,7% (−41 pts/dia)**, com perda média nos dias sem alvo de −4.755 e pior dia de −18.085 no alvo de 500. Com o TP de US$ 5 (500 pts) a média da E3 nessa janela é levemente negativa; alvos de 300 a 400 pts ficaram levemente positivos. A janela da E3 tem 17 meses (um regime): tratar E2 e E3 como hipóteses a validar em demo.

**Defesas desligadas por padrão (2026-10-19).** No código do EA, nenhum stop nem trava vem ligado: stop loss, stop de desastre, tempo máximo, trailing, emergência por perda flutuante (`InpUseEmergencyClose`), limite semanal, circuit breaker (e seu drawdown), limite de perda diária, meta diária e "não entrar perto da saída" estão todos `false`. Permanecem ligados só a **saída obrigatória das 23:30 do servidor** (regra intraday) e os filtros de entrada (spread, tick velho, notícia). Os valores numéricos (US$ 15 de emergência, 25 de perda diária, 50 de semanal, etc.) continuam lá para quando você ligar cada um. Risco real: sem nenhuma defesa, uma posição contra o mercado só fecha no alvo ou às 23:30 do servidor.
