# Resumo completo da sessão (02/11 a 09/11/2026) — para análise externa

Operador: Luiz Zanon. Projeto: laboratório MQL5 (EAs, indicadores, calibração) em `.../EA MT5/lztrading`. Regras do projeto: SL implementado mas **desligado por padrão**; contratos inteiros na B3; inputs em grupos; nada de afirmar lucro sem teste; resposta em português. Claude (assistente) executou tudo; **nenhum EA foi validado em conta demo/real**. Tudo abaixo vem de logs do Strategy Tester ou de leitura de código.

## 1. Ambiente
- Terminais MT5 em `%APPDATA%\MetaQuotes\Terminal\<hash>`: Clear/XP (`698B…`, B3: WIN/WDO), IC Markets (`010E…`), FP Markets (`5194…`, origem dos EAs de ouro), Exness, Ava. Terminal **isolado** IC em `C:\VectraGuard_MT5_Tester` (portátil, ticks reais de XAUUSD abr–nov/2026), usado para backtests em linha de comando (`terminal64.exe /portable /config:x.ini`).
- Clear: WIN$N/WDO$N (séries contínuas), WINZ26/WDOX26 (contratos reais). Especificação: WIN ponto 1, tick 5, R$ 0,20/ponto; WDO ponto 0,001, tick 0,5, R$ 5/tick. Servidor = horário de Brasília. Tester não cobra comissão.
- Ferramentas: scripts Python de patch (`b3lib.py`), compilação via MetaEditor em linha de comando, gerador de presets `tools/b3presets/make_b3_presets.py`.

## 2. O que foi feito, em ordem

### 2.1 FluxMatrix_B3 e MicroMomentum_B3
- Campo de contratos virou `int` (usuário digitava 20 e o campo "cortava o zero"); mínimo de TP de 80 pts no WIN (checagem no INIT que gera INIT_FAILED com todos os valores no log). MicroMomentum_B3 v1.12: `InpLotSize` inteiro. FluxMatrix_B3 compilou 0/0.
- Mais tarde mexi no timer e na telemetria do FluxMatrix_B3; o usuário disse que **não era para mexer**; **revertido** (código e .ex5 de volta ao original, 0/0).

### 2.2 Adaptação de 5 EAs para WIN/WDO (pastas `*_B3`)
EA_EMA_Martingale, GalacticPriceAction, HFT_RETAIL v2.72, Nexus_Guard_Pro, PieceTrend. Padrão aplicado: contratos `int`; símbolos WIN/WDO por prefixo; SL desligado; preço no tick size; notícias do calendário removidas; janela de horário B3; magic próprio; lucro por bid/ask (POSITION_PROFIT é inválido no tester da Clear); TP em pontos; limites em R$. Presets `_WIN`/`_WDO` gerados com escala de pontos correta (WDO = ×1000 em "pontos").
- Problemas encontrados/corrigidos: backtest do HFT_RETAIL não rodava (símbolo `AUTO`), lucro contabilizado errado, filtros de sessão de forex removidos; Nexus não fechava posição aberta (TP de servidor não dispara no tester da Clear → saída por software `TARGET_SW`/`STOP_SW`); PieceTrend e Nexus restritivos demais (filtros afrouxados sem calibração).

### 2.3 Nexus: ajustes pedidos pelo usuário
- Afrouxou filtros (score 72→62, janelas de estrutura/reteste maiores etc.). Criados botões desativáveis para cada trava (drawdown, perda diária %, perdas seguidas, disjuntor flutuante, margem, limite de operações por dia). Presets separados (o usuário pediu para **não sobrescrever** presets em uso): `_SL90`, `_SL90_TP200/300/400`, `TP24_SEMSL`, `TP24_SEMSL_MAIS`, `_CAL`.
- Simulação de alvos (40 sinais, velas M1): parecia mostrar que alvo grande era melhor; **estava otimista** (entrada deslocada, stop primeiro). Teste real: alvo R$ 80 com stop R$ 90 em M1 deu 3 ganhos/6 perdas (−R$ 300, 1 dia) e em M5 −R$ 290 (41 ops, 49% de acerto). Alvo R$ 24 sem stop em M5: **+R$ 732 em 32 operações, 0 perdas fechadas, mas uma posição ficou 4,7 dias aberta e uma chegou a −R$ 182**.
- Usuário queria ~R$ 150/dia; o EA fazia ~2 operações/dia e ~R$ 50 nos dias ativos. Sugerido testar MicroMomentum B3 (não rodado); 3 contratos (R$ 500 de risco) foi recusado pelo usuário como perigoso.

### 2.4 Adaptação de mais 6 EAs (03/11)
Aurelis, EA_HFT (era de ouro), PDA XAUUSD M5, WallStreetBreaker, FluxoVelas, EA_PriceAction V2.10. Mudanças: contratos inteiros, prefixo WIN/WDO, SL off, janela B3, valores em R$, TP/SL e lucro por software, remoção de itens de forex/ouro (notícias externas FED/BLS/GDELT do PDA e calendário MT5, sessões Londres/NY). Presets `_WIN`/`_WDO`. Decisões minhas (reversíveis): WSB sem piramidagem e sem saída por perda; PriceAction com stop estrutural só como invalidação e time stop desligado; PDA com gate de margem em 150%.
- EA_HFT: janelas A/B de hora cheia trocadas por uma janela 09:05–13:00 (a pedido: 09:05–17:50, depois 17:25 por causa do fechamento); grid de pendentes stop original.

### 2.5 Fechamento às 17:30 em todos os EAs
Include `LZB3Eod.mqh` nos 11 EAs (fecha posições e cancela pendentes às 17:30; sem novas entradas a partir de 17:25; input `InpEodFechaPosicoes`). **Bug meu:** fechava 1 posição por tick por causa de pausa de 400 ms (no tester ticks passam rápido) → deixou posições passarem a noite no EA_HFT (−R$ 1.443 numa). Corrigido (1 rodada/segundo do servidor fechando todas). Provado em log só no EA_HFT (3 posições fechadas às 17:30 em vários dias). Usuário confirmou que "WIN e WDO não se dorme posicionado".

### 2.6 Descobertas sobre o tester da Clear (importantes)
1. **Ordem stop pendente de servidor enche melhor que o nível**: em 967 execuções do EA_HFT, 100% melhores que o preço da ordem, média +269 a +381 pts (R$ 54–76/ordem; R$ 18 mil de "ganho" numa rodada de R$ 1,9 mil líquidos). Resultados antigos do HFT eram artefato. Correção: pendentes virtuais (`InpPendentesServidor=false`, disparo por bid/ask).
2. **TP/SL de servidor disparam falso** (preço `last` desalinhado do bid/ask). Correção: include `LZB3Virtual.mqh` e `InpStopsServidor=false` em EA_HFT, EMA, Fluxo, PriceAction, Aurelis, PieceTrend (Nexus/GPA/WSB/HFT_RETAIL/PDA com saída por software parcial; trailing de servidor deles não virtualizado).
3. **OrderCheck da Clear devolve margem 0**: o PDA barrou 51/51 entradas (`INVALID_MARGIN_DATA`). Correção: `AllowMissingMarginData=true`.
4. **Timer de 250 ms trava o tester** (Aurelis, FluxoVelas, PieceTrend, GPA, WSB, HFT_RETAIL ficavam com tempo simulado parado em 00:00; Fluxo 576 s). Correção: timer de 30 s no tester. **Hipótese por correlação, sem rodada de confirmação** (o PDA, sem timer no tester, rodou o mês em 30 s).
5. WIN$N (série contínua): ticks reais descartados em 12–16 dias do mês; o modelo cai para ticks gerados (spread 0). Para tick real só WINZ26 (só ele e o contínuo ficam visíveis; WINV26 não).

### 2.7 Calibração
- Bateria `tools/b3calib/` (24 execuções WINZ26) **gerada, não rodada** (terminal Clear aberto; usuário preferiu "você ajusta e eu testo"). Presets `_CAL`, `_CAL2`, `_MAIS` criados a partir de logs reais em WINZ26 (ago–out, sem custos):
  - **EA_HFT `_CAL` (SL virtual 850)**: 287 ops, **+R$ 2.336** (~R$ 57/dia, 28/41 dias positivos), FL 1,88, ~7 ops/dia. Por hora de abertura: 09–12h +R$ 2.440; 13–17h −R$ 104. 12 stops de 850 pts = −R$ 1.750. → `_CAL2` janela até 13:00 (escolha feita olhando o resultado; precisa de dados novos).
  - **PriceAction `_MAIS`**: 100 ops, **+R$ 969**, FL 1,84; todo o prejuízo = 3 posições que ficaram 6–7 h contra e fecharam às 17:30 (−R$ 344, −423, −386); sem elas +R$ 2.122. → `_CAL2` com stop estrutural virtual (teto R$ 150).
  - **EMA Martingale**: WINZ26 jun–out, 164 cestos, +R$ 7.839; cestos de 1–3 pernas +R$ 12,1 mil; **os de 4 pernas (15 contratos) −R$ 4,3 mil** (e −R$ 5,7 mil em WIN$N); 3 cestos fecharam às 17:30 com −R$ 4.510/−3.078/−2.888. → `CAL2` para na 3ª perna (7 contratos). Stop após a 3ª perna foi descartado por conta (11 de 16 cestos foram mais 300 pts contra e 8 se recuperaram).
  - **PDA** (WINZ26 M5, set): 17 ops, −R$ 274, 12 ganhos de R$ 24 e 5 perdas que ficaram 3–6 h; novo `VirtualStopMoney` (padrão 0) e preset `_CAL` com R$ 100 (estimativa +R$ 288 nessa amostra).
  - Aurelis, FluxoVelas, PieceTrend, WallStreet: **sem dados de operação** (rodadas interrompidas/travadas); só correções de código.
- Usuário relatou que "maioria não abre no backtest"; o log mostrou quase todas as rodadas fechadas pelo usuário entre 18 s e 90 s, algumas sem sair do primeiro dia simulado.

## 3. Projeto paralelo: StraddleImpulseTest_XAUUSD_M1 (XAUUSD, IC Markets)
Reengenharia reversa de um vídeo do TikTok ("GOLD HAMMER HFT EA v1.10", @polonezu247). O vídeo é uma **visualização do Strategy Tester** (01/10/2026), lote 1,0, spread 5 pts, SL 90, TP 2000, trailing 60+comissão/40/5, "Cumulative P/L Target 100", "Daily P/L Target 10000", impulso 20 amostras/100 ms.
- Arquivo recebido (`v0.1`) **não compilava** (`ChartIndicatorsDeleteAll` não existe em MQL5). `v0.1.1`: corrigido + correções de tester (tempo do impulso por `time_msc`, `HistorySelect` por tick, timer, painel). `v0.2`: inputs de custo (movimento mínimo, pausa, máx. straddles/dia), modo fade, filtro de mercado quieto, filtros de regime volátil; todos desligados por padrão.
- Backtests no tester real (ticks reais, comissão do IC ≈ US$ 0,70/op em 0,10 lote), abr–out/2026:
  - Base: 93.046 ops, líquido **−US$ 42.632**, FL 0,91; preço **+US$ 22.500**, comissão **−US$ 65.132**. Com US$ 10 mil a conta quebrou em 9/04.
  - Sensibilidade ±20% (distância, SL, trailing): −US$ 36 a −49 mil; FL 0,89–0,92.
  - Pausa × movimento mínimo (abr–jul): todos negativos; melhor validou em **−US$ 3.452** (FL 0,83).
  - Distância × SL: todos negativos; melhor validou em **−US$ 3.113**.
  - Fade (limit contra o movimento): muito pior (FL 0,66–0,86).
  - Abertura NY (16–18h) + mercado quieto (≤15 pts): descoberta −US$ 9; validação **+US$ 174** (2.703 ops, FL 1,01, +US$ 0,06/op): **empate estatístico**, não vantagem.
  - Regime volátil do repo Nyao Straddle (ATR H1 ≥ 34 + aceleração 2×): −US$ 989 (482 ops, FL 0,78); demais combinações piores.
- Pesquisa web/GitHub: "Gold Hammer HFT EA" não existe em fonte pública; achados: M1 Gold Scalper EA (MQL5 Market, straddle por barra; avaliações negativas), Gold Breakout Straddle (91 ops, FL 3,31, sem período/custos), repositório Nyao Straddle (BSD; autor admite 82% do lucro de um único evento, jan–fev/2026, e que o tester enche ordens sem atraso).

## 4. O que não foi conseguido / limites
- Nenhum EA B3 validado em demo/real; nenhum resultado é prova de vantagem. Backtests sem comissão/slippage/fila.
- Straddle: **sem configuração lucrativa** após custos; a lógica gera ~US$ 0,24–0,56 de preço por operação contra ~US$ 0,70 de comissão. Não testado: conta sem comissão, janeiro–março/2026 (exige baixar ticks), spread/slippage reais, "Cumulative P/L target" do vídeo (semântica é palpite), straddle "mastigado", notícias, sessões Ásia/Londres/NY.
- Aurelis/Fluxo/PieceTrend/WSB: nunca produziram operações em teste; a causa do travamento é hipótese.
- A bateria b3calib não foi rodada. WDO quase sem análise. HFT_RETAIL/GPA/WSB sem rodada útil.
- Escolhas com viés de olhar resultado: janela 09:05–13:00 do HFT (`_CAL2`), horas 16–18h do straddle.

## 5. Perguntas para o analista
1. A reconstrução de P&L pelo log (pareando "deal … based on order #K" com "exchange … close #K", 1 ponto = R$ 0,20) está metodologicamente sólida? Onde pode estar errada?
2. As hipóteses estruturais do straddle (breakout, fade, regime volátil, sessões) esgotam o espaço razoável, ou há uma classe de lógica que valha testar? O que o campo "Cumulative P/L target" do vídeo provavelmente faz?
3. EMA Martingale parar na 3ª perna e PDA com stop virtual de R$ 100 são ajustes defensáveis ou overfitting em amostra pequena?
4. Como validar os EAs da B3 de forma confiável dado que o tester da Clear tem artefatos de execução e ticks reais só em WINZ26?
