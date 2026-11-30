# 5 EAs adaptados para B3 (WIN/WDO) — 02/11/2026

Origem: terminal `010E0471...\MQL5\Experts`. Os originais não foram alterados. Cada EA virou uma pasta `*_B3` em `MQL5/Experts/` e foi compilado e instalado só no terminal Clear (0 erros, 0 avisos). **Nenhum foi testado em tester ou demo.**

## Mudanças comuns
- **Contratos inteiros**: grupo próprio de inputs (`InpContracts` / `InpInitialLot` / `InpLots`), tipo `int`. Digitar 2 ou 20 funciona.
- **Só WIN/WDO**: input `InpAllowedSymbols="WIN,WDO"` (prefixo). Outro símbolo → `INIT_FAILED`.
- **Sem stop loss por padrão** (perfil do operador). Cada EA registra o aviso de risco aberto no INIT.
- **Preço no tick size** (WIN 5 pts, WDO 0,5 pt): TP/SL/trailing passam por normalização ao tick, não só `_Digits`.
- **Notícias do calendário MT5 desligadas** (não cobrem a B3).
- **Janela de horário B3** (hora do servidor Clear = Brasília).
- **Contratos em dinheiro**: TP em R$ não escala com o número de contratos; com N contratos o alvo em pontos encolhe N vezes (PieceTrend, Nexus). Usar TP em pontos quando o EA oferece (EMA, GPA, HFT).

## Por EA
| EA (pasta) | Base | Mudanças específicas |
|---|---|---|
| `EMA_Martingale_B3/EA_EMA_Martingale_B3.mq5` v2.00 | EA_EMA_Martingale v1.12 | Martingale com piso inteiro, teto de 15 contratos, 3 pernas extras (era 10). **Netting**: pernas rastreadas por estado (GlobalVariable) em vez de posições. Stop final opcional (`InpUseStopMaxMartingale=false`). Retcode logado (ORDER_SENT/ORDER_FAILED/MODIFY_FAILED). Janela de entrada 09:15–17:00. Filling IOC/FOK/RETURN pelo símbolo. |
| `GalacticPriceAction_B3/GalacticPriceAction_B3.mq5` 5.01-B3 | GPA 5.01 | `InpSLMode=SL_NONE`, TP novo `TP_POINTS` (120 pts), trailing em pontos (ativa 80, distância 40), break-even desligado (exige SL), filtro de horário 09:15–17:00, magic 26110202. |
| `HFTRetail_B3/HFT_RETAIL_B3.mq5` v2.72-B3 | HFT_RETAIL v270 | Símbolo padrão `WINZ26`, TP em pontos (100), limite diário de perda ligado (R$ 100), janelas A 10–12 e B 14–17, volume por piso ao step, magic 26110203. Requer `Include/LZ/LZPanel.mqh` (copiado para a Clear). |
| `NexusGuardPro_B3/Nexus_Guard_Pro_B3.mq5` | Nexus Guard Pro 1.00 | Lote fixo, `PROTECTION_NONE`, risk cap off, disjuntor de perda flutuante ligado (R$ 150, **pausa entradas, não fecha**), sem time stop, 1 posição, alvo R$ 24 + trailing em pontos, `InpTradingEnabled` continua `false` (ligar no painel ou no input). |
| `PieceTrend_B3/PieceTrend_B3.mq5` 1.20-B3 | PieceTrend 1.20 | TP R$ 24, trailing arma em R$ 16, limite diário de perda R$ 100 ligado, desvio mínimo 30 pts, filling pelo símbolo. |

## Pendências e riscos conhecidos
- Nenhum teste em tester/demo. Validar primeiro o log de INIT de cada EA (símbolo, tick, passo de volume).
- **EMA Martingale**: martingale sem stop. O teto de 15 contratos limita a exposição, mas um cesto contra a tendência fica aberto. Caminho netting não testado.
- **HFT_RETAIL**: filtros de atividade (150 pts em 120 s) e spread foram calibrados para ouro; em WDO (ponto 0,5) podem bloquear tudo ou nada. O estudo HFT em ticks do projeto não achou borda de fluxo na B3.
- **GPA**: `InpMinATRM1Points=40` em pontos do símbolo; em WDO o equivalente é o dobro.
- **Nexus**: com `PROTECTION_NONE` e risk cap off o painel mostrará "RISCO ELEVADO". É esperado.
- Cópias: IC, FP e Exness **não** receberam estes EAs.
- Nenhuma afirmação de lucratividade: os sinais são os originais, sem backtest na B3.

## Presets WIN e WDO (03/11/2026)
Os padrões do código seguem a escala do WIN. Para o WDO a escala de pontos é outra, então **use sempre o preset do ativo**.
- Escala da Clear (symbol_spec do MBA_B3): WIN point 1, tick 5 (1 ponto = R$ 0,20/contrato). WDO point 0,001, tick 0,5 (1 tick = 500 pontos = R$ 5; 1,0 de preço = 1000 pontos = R$ 10).
- Mercado (693 pregões de M1): WIN ATR M1 mediana 69 pts; WDO 2,0 de preço (2000 pts).
- Gerador: `tools/b3presets/make_b3_presets.py` (lê todos os inputs do .mq5 e sobrescreve só os de escala). Presets em `MQL5/Experts/<EA>_B3/presets/` e em `MQL5\Presets` da Clear: `<EA>_WIN.set` e `<EA>_WDO.set` para os 5 EAs.
- Valores de escala escolhidos: take, trailing, grid, spread máximo, faixa de atividade e desvio. Foram dimensionados pela volatilidade medida, **não otimizados** e sem backtest.
- Fora do preset (mantêm o padrão): `InpTrailTiers` e as cores do GPA.

## Segundo lote: 6 EAs (03/11/2026)
Origem: terminais `5194A13C...` (Aurelis, EA_HFT, PDA, WallStreet, PriceAction) e `010E0471...` (FluxoVelas). Originais intocados. Cada um virou pasta `*_B3` em `MQL5/Experts/`, compilado (0 erros, 0 avisos) e instalado só na Clear, com presets `_WIN` e `_WDO` (também em `MQL5\Presets` da Clear). **Nenhum foi testado em tester ou demo.**

| EA (pasta) | Magic | Mudanças específicas |
|---|---|---|
| `AURELIS_B3/AURELIS_B3.mq5` | base 26110300 (+TF) | Contratos int; sem filtro de notícias de moeda (constantes fixas); horário 09:15–17:15 ligado; spreads em pontos WIN; BE/trailing/tiers em R$ e pontos escalados; meta diária R$ 150; saída por perda R$ 100 (já existia, por software); TP/SL por software. |
| `EA_HFT_B3/EA_HFT_B3.mq5` | 26110205 | Contratos int; janelas A 10–12 e B 14–17 (hora cheia, servidor); limites em R$ (meta 150, perda 100); `Filtro News` virou `Pausa por choque` (ATR, sem calendário); TP/SL por software; P/L realizável. Conta netting: aviso no INIT (TPs por ordem se fundem). |
| `PDA_B3/PDA_B3_M5.mq5` | (sem magic próprio; estado/ComentArio `PDA_B3_`) | Contratos int; trava a símbolo WIN/WDO; **news externas e calendário removidos** (eram FED/BLS/BEA/GDELT, do ouro); janela de operação 09:15–17:15 no gate de ambiente; alvo R$ 24 (software), stop NONE; lucro realizável. `ExecutionMode` vem DISABLED no código (preset liga). Real exige a confirmação `PDA_B3_REAL_26082505`. Margem pós-trade 150% (era 500%). |
| `WallStreetBreaker_B3/WallStreetBreaker_B3.mq5` | 26110206 | Contratos int; valores em R$; **piramidagem desligada** (lote 0,6× vira 1 contrato); saída por perda de emergência **desligada** (só TP/trail/meta fecham); horário 9–17; spread 30 pts. |
| `FluxoVelas_B3/FluxoVelas_B3.mq5` | 26110207 | Contratos int; SL desligado; TP em dinheiro R$ 24 (RR exigia SL); janela 9–17; perda diária R$ 100, meta R$ 150; log de todos os ticks desligado (volume na B3). |
| `PriceAction_B3/EA_PriceAction_B3.mq5` | 26110208 | Contratos int; modo "lote fixo + stop estrutural" com `InpUsarStopLoss=false`: o stop estrutural é a **invalidação** (define o risco previsto e recusa entrada acima de R$ 100), mas não é enviado à corretora; alvo R$ 24, BE R$ 10, trailing R$ 18/9; time stop e fecha-no-fim-da-janela **desligados**. |

Comum: `InpAllowedSymbols="WIN,WDO"`; SL desligado; TP/SL de software (o `last` congelado da Clear impede o TP do servidor no tester); lucro flutuante pelo bid/ask e tick size (POSITION_PROFIT é inválido no tester da Clear).

Risco e pendências: nenhum teste. PDA: gate de margem em 150% pode bloquear se o OrderCheck do tester devolver margin_level 0. WSB e PriceAction com trailing/BE movem SL no servidor (não dispara no tester da Clear). PDA/Aurelis/PriceAction têm saídas por tempo/estrutura herdadas. Cópias: IC, FP e Exness não receberam estes EAs.

## Fechamento obrigatório do dia 17:30 (03/11/2026)
Pedido do operador: todos os EAs fecham as operações até 17:30 (hora do servidor), antes de a corretora encerrar o dia. Implementado em `MQL5/Include/LZ/LZB3Eod.mqh` (copiado para a Clear), incluído nos **11 EAs** adaptados (Nexus, HFT_RETAIL, PieceTrend, GPA, EMA Martingale, Aurelis, EA_HFT, PDA, WallStreet, Fluxo, PriceAction).
- Inputs (grupo "FECHAMENTO DO DIA (B3)"): `InpEodAtivo=true`, `InpEodHora=17`, `InpEodMinuto=30`, `InpEodSemEntradasMin=5`.
- A partir de 17:25 não abre nada novo (cada EA usa o próprio gate de entrada). A partir de 17:30 fecha a mercado as posições do EA (símbolo + magic), cancela pendentes e encerra o tick; log `LZ_EOD`.
- O fechamento é a mercado: não é stop e pode ter derrapagem; em dia de baixa liquidez pode demorar mais de um tick (tenta de novo a cada 400 ms).
- EA_HFT_B3: a janela de sessão passou a terminar às 17:25 (era 17:50).
- Os inputs do fechamento ficam num include: não aparecem nos presets `.set` (valem os padrões). Para mudar, altere o input na janela do EA.
- Fora desta mudança: `FluxMatrix_B3`, `MicroMomentum_B3` e `B3Agendado` têm lógica própria de fim de dia e não foram alterados.
