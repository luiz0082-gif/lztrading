# MicroMomentum v2.60 (ouro, IC) — o que deu errado em 26–30/10/2026

Fontes: `trades.csv`/`params.csv`/`positions.csv`/`bars.csv` de todas as pastas `MicroMomentum/XAUUSD_*` do terminal IC (1.339 trades, 30/09–30/10, dedup por ticket), logs do Experts 25–30/10, presets do terminal, candles M15 do MBA (2024–2026) e sinais do HFTShadow (23–30/10). Resultados normalizados a lote 0,01 quando indicado. Scripts: `tools/mba/mm_ic_load.py`, `mm_ic_config_sim.py`, `mm_ic_recuperaria.py`. Nenhum EA foi alterado.

## 1. O que aconteceu (fatos)
- Semana: 78 trades, −US$ 142 (normalizado 0,01; −US$ 197 real). 90% de acerto; o prejuízo vem de 6 posições: −72,24 (27/10), −72,30 (30/10, lote 0,02), −64,46 (26/10, lote 0,05), −35,33, −27,51, −16,76.
- Todas as 6 foram fechadas à mão (terminal ou botão do painel), depois de 3 min a 20 h abertas.
- Configuração diferente das semanas boas. 13–20/10: janelas ligadas em 100% dos trades, meta diária US$ 15 ligada, lote 0,01, 3 posições, ~6 sessões na semana. 26–30/10: janelas ligadas em 33% dos trades, meta ligada em 49%, lote 0,01/0,02/0,05, TP em pontos 50–120, recuo 30–100, ~35 sessões (18 só em 28/10). O preset salvo `micromomentum_v260_ic_janelas_permitidas_03.set` (29/10 19:25) tem janelas **false**, meta **false**, lote 0,02, TP 80 pts, recuo 55 — foi a sessão do −72,30.
- 5 das 6 perdas grandes entraram **fora** das janelas 07–09/14–16/17–18 UTC (00:39, 01:17, 02:10, 18:43, 22:59 UTC). A exceção é a venda de 27/10 às 08:56 UTC (dentro da janela, contra a alta).
- Com 1 posição, cada posição presa parou o EA: 29/10 inteiro (posição de 02:10 UTC até 19:03 do PC) e 30/10 até 05:42 do PC.

## 2. Onde o EA ganha (fato, 30/09–30/10, normalizado 0,01)
| Cenário | 30/09–12/10 | 13–23/10 | 26–30/10 |
|---|---|---|---|
| Como rodou | −154,8 | +166,8 | −142,2 |
| Só dentro das janelas | **+182,2** (pior −0,47) | **+145,5** | −43,7 (1 trade: −72,2) |
| Janelas + meta US$ 15 | +81,3, 0 dias negativos | +94,7, 0 dias negativos | −43,7 |
| Fora das janelas | **−337,0** | +21,2 | **−98,5** |
Melhores meias-horas: 14:00 UTC (149 trades, +159), 13:00, 14:30, 15:00, 07:00. Piores: 01:00–02:00 UTC (−714), 08:30 (−65), 22:30 (−33). Nesta semana, dentro das 14:00 UTC: 11 trades, 11 ganhos.

## 3. A posição presa quase sempre volta (fato)
Das 15 perdas > US$ 5 desde 13/10, **13 voltaram ao preço do TP depois do fechamento manual**: 6 em menos de 3 h, as outras em 0,6–2,8 dias. Exceções: a compra de 4057,88 (29/10) e a de 4024,27 (30/10) não voltaram até 30/10 18:26. Os sinais do HFTShadow no ouro (21.241, 23–30/10) têm retorno líquido médio negativo em 10 s e 30 s para todos os tipos (momentum e desequilíbrio): o ganho do MM não vem de prever a direção, vem do alvo pequeno e de esperar o preço voltar. Fechar a posição no prejuízo realiza justamente a perda que a estratégia "carrega". Esse é o risco real de operar sem stop: −7.300 pts (US$ 73 a 0,01) por até 3 dias de exposição.

## 4. Mudança de horário dos EUA em 1/11 (fato + inferência)
Volatilidade M15 por horário UTC (normalizada pela mediana), dois verões e dois invernos: o pico de 13:30–14:00 UTC no verão vai para 14:30–15:15 UTC no inverno (todo o bloco da tarde anda +1 h). Hoje as janelas estão em UTC: a partir de 2/11 a janela 14–16 UTC vai pegar o pré-mercado e perder metade do bloco ativo. As mesmas horas em **hora do servidor** (10–12, 17–19, 20–21) andam junto: no inverno viram 08–10, 15–17 e 18–19 UTC (Londres também abre às 08:00 UTC desde 25/10).

## 5. O que foi testado e não serve (fato)
- Filtro de entrada por impulso maior, ticks ou spread: o resultado da semana muda por causa de 1 trade (o −72 de 27/10); no total, todos tiram lucro (impulso ≥ 35: −60% do lucro dentro da janela). Não recomendado.
- Leitura M15/H1 contra tendência (v2.70) e fechar no prejuízo em tendência forte: já testados, pioram (ver relatórios anteriores).
- Estilo da B3 (saída por tempo/trailing): não melhora no ouro.

## 6. Proposta (só configuração, sem mudar código)
1. Preset `presets/MicroMomentum_v260_IC_servidor.set` (formato nativo, booleanos aplicam): exatamente a configuração das semanas boas (`_02`: lote 0,01, 3 posições, TP US$ 1,20, recuo 100, pendente, meta diária US$ 15, stop diário US$ 30), com as janelas em hora do servidor `10:00-12:00;17:00-19:00;20:00-21:00` (= 07–09/14–16/17–18 UTC hoje).
2. Não mexer na configuração durante a semana; cada mudança é um experimento novo.
3. Decidir com antecedência o que fazer com uma posição presa (esperar ou fechar com limite em dinheiro), porque o resultado da estratégia depende disso.

## 7. Limites
Amostra de 1 mês e várias versões; o efeito da hora do servidor depois de 2/11 só será medido na semana que vem; simulações de janela/meta removem trades, mas não criam os trades que um slot livre permitiria; o MBA parou de gravar candles em 28/10 21:37 do PC.

## 8. Entrou "contra a tendência"? (fato, `tools/mba/mm_ic_direcao.py`, M1 do próprio EA)
- A parcela de entradas com o preço tendo andado > 100 pts contra a direção do trade nos 60 min anteriores foi 40% nesta semana, contra 37–54% nas semanas anteriores. O EA não passou a entrar mais contra a tendência.
- As 6 perdas grandes entraram **a favor** do movimento anterior, depois de ele já ter andado muito (60 min antes: +7 a +28 US$ na direção do trade; 28/10 21:43: +US$ 29,7 em 15 min) e pegaram a virada. Na tela isso aparece como "posição contra a tendência", porque a tendência nova é a da reversão.
- Entradas depois de movimento esticado a favor (60 min > 500 pts): +240 (30/09–12/10), +63 (13–23/10), **−143 (26–30/10)**. Nas semanas anteriores esse mesmo tipo de entrada ganhava; vetar isso teria tirado lucro. Não é regra estável, é o regime desta semana: viradas fortes (27/10 +US$ 44; 29/10 −47; 30/10 −116 com ER H1 0,68, o dia mais direcional do mês).
- Trades por semana: 78 (contra 165–298), duração mediana 3,2 min (contra 1,3–1,5): menos trades vencedores para compensar.

## 9. Horários em HORA LOCAL (Brasília; servidor = local + 6 h até 1/11, + 5 h depois) e leitura da força no preenchimento
Resultado líquido a 0,01 por hora local (30/09–30/10, todas as versões): 11h–12h59 **+264** (323 trades, 7 perdas); 04h–04h59 **+49** (55 trades, 95% de acerto); 05h **−50** (um trade de −72); 13h–14h59 **+56** (153 trades, só 71–72% de acerto, a mais fraca); 22h **−683** (fase A, versões antigas, de madrugada). Depois de 1/11 o bloco forte desloca +1 h (12h–14h local) e Londres abre às 05h local.

**Leitura da força (`tools/mba/mm_ic_tickfeat.py`, 636 trades com ticks do EA):** das 10 perdas de 13/10 em diante (< −US$ 3), 9 entraram com o preço andando CONTRA o trade no último segundo (mv1000 ≤ ~0), ou seja, a ordem pendente (limit no recuo) foi preenchida quando a força já tinha virado. Entradas pendentes com mv1000 ≥ 10 pts: 54 trades, **+US$ 52, 1 perda, 0 de 9 dias negativos**; com mv1000 < 10: 166 trades, **−US$ 37, 9 perdas, 5 de 12 dias negativos**. Faixas 10–15, 15–20, 20–30 e 30+ pts: todas positivas (+25 a +29 cada). Limites: limiar escolhido depois de ver os dados; só 636 dos 1.339 trades têm ticks; a versão de mercado (sem pendente) também não teve perdas grandes nas fases A e B (entrada no pico, mas com força viva).

## 10. Simulação em ticks (MBA, 05–28/10; `tools/mba/mm_gold_calib.py`, grade em `mm_gold_grid.json`)
Motor adaptado do replay da B3 (preços em pontos, tp 128 bruto = US$ 1,20 líquido a 0,01, taxa 8 pts, latência 300 ms, recuo 100, pendente 30%/8 pts/1,5 s/40 pts, janelas do servidor 10–12, 17–19, 20–21). **Fidelidade limitada:** os dias são independentes (posição aberta no fim do dia é marcada a mercado), então a cauda fica pior que a real (o replay deixa ~1 posição presa por dia; a real recuperou a maioria em dias seguintes ou foi fechada à mão); entradas fechadas por TP/recuo (+US$ 1,02 por trade) batem com o real (+US$ 1,1). Compare só entre variantes.
| Variante (3 janelas) | Fechados | US$/trade | Presos no fim do dia | Flutuante dos presos |
|---|---|---|---|---|
| Pendente atual | 177 | 1,02 | 14 | −417 |
| Entrada a mercado | 223 | 1,02 | 14 | −371 |
| Pendente só com força viva (≥5 / 10 / 15 / 20 pts no último 1 s) | 181 / 161 / 224 / 212 | 1,00–1,05 | 11 / 10 / 11 / 11 | −282 / −283 / −250 / −243 |
| Entrada na retomada (+8 / +15 / +25 pts) | 220 / 204 / 196 | 1,01–1,05 | 13 / 13 / 11 | −376 / −399 / −318 |
| Pendente, 3 posições | 656 | 1,03 | 43 | −1.046 |
| Pendente, sem janelas | 408 | 1,05 | 18 | −700 |
O filtro de força viva no preenchimento reduz presos em ~20–30% e a cauda em ~35–40%, sem mudar o ganho por trade, mas **não é implementável como regra**: a força no instante do preenchimento só é conhecida depois do preenchimento; o equivalente implementável (entrar na retomada) quase não ajuda. Posições: 3 posições triplicam os presos (43 contra 14) e a exposição, em troca de 3,7× mais trades fechados.
