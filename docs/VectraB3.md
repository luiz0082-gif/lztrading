# VectraB3 v1.02

## Teste funcional (14/11/2026, tester da plataforma do usuário, WINZ26_R ticks 100% reais, preset WIN_ESCADA_LUCRO, depósito de pesquisa R$ 50.000, sem custos)
Verificador `tools/vb3/check_vb3.py` (runner `tools/vb3/run_vb3.py`, saída em `tools/vb3/out/`): **sem falhas funcionais** nos dois períodos — parâmetros = preset, CSV = relatório, regras de TP/trailing/tempo, horários, fechamento 17:30, escada nível a nível, cooldown, limite por vela, sem erros no log.
| Período | Pregões | Ops | Líquido | Dias + | Pior dia | Trades fechados no FIM_DIA (posição presa) |
|---|---|---|---|---|---|---|
| 13–27/10 | 10 | 727 | +R$ 6.916 | 8/10 | −5.559 (26/10) | 8, somam −R$ 11.583 (pior −6.426: 3 ctr, −10.710 pts, 7,7 h) |
| 28/10–11/11 | 10 | 560 | −R$ 60 | 6/10 | −3.434 (09/11) | 9, somam −R$ 13.551 (pior −3.950: 10 ctr) |
Todas as outras saídas foram positivas. O resultado é decidido pelas posições presas que só saem às 17:30. Painel não verificado (teste sem modo visual).

## Histórico
- **1.02 (14/11/2026, achados do teste):** a virada de dia agora é checada a cada tick antes de qualquer entrada (antes, a escada usava o nível de ontem na 1ª entrada do dia e perdia o 1º lucro); temporizadores internos (cache de margem/permissão, limites diários, CSV de conta, painel) usam o tempo simulado no tester (GetTickCount64 é tempo real e lá distorcia tudo).
- **1.01 (14/11/2026, revisão de código):** limite diário em modo "só bloqueia" libera se o gatilho foi só o flutuante e o dia recuperou 20% (perda realizada no limite trava o dia); tentativas de envio = 1 + `InpRetries` (antes eram 2 + `InpRetries`); fechamento das 17:30 também roda no timer; `FIM_DIA` só marcado quando o fechamento fecha posições; corrida TP servidor × TP virtual registrada como INFO, não ERROR; pirâmide em conta netting não herda o contexto da entrada errada; grupo de fechamento do dia aparece depois dos setores 01–14; arquivo com BOM UTF-8. Inputs não mudaram: os presets `v100` continuam válidos.
- **1.00 (14/11/2026):** primeira versão.

Scalper de micro-impulso para WIN/WDO (B3), conceito herdado do MicroMomentum (MM) v1.20, código próprio.
Arquivo: `MQL5/Experts/VectraB3/VectraB3.mq5` (compilado, 0 erros, 0 avisos). Presets em `MQL5/Experts/VectraB3/presets/`.

## Estado de validação (honesto)
- Compilado. **Não rodado** no Strategy Tester nem em conta (demo ou real). Nenhum resultado de lucro é afirmado.
- Instalado só no terminal da Clear (Experts, Presets e Profiles\Tester).
- Os pontos marcados como **hipótese** abaixo precisam de comparação A/B contra o MM nos mesmos dados.

## Tese e mecanismo
- **Tese (decisão do usuário):** o MM é validado em conta real; o ganho vem do formato do pagamento (muitos ganhos pequenos, alvo longo com trailing, sem stop) e do volume com escada. O VectraB3 mantém esse núcleo e **não filtra entradas**.
- **Observação dos relatórios do projeto (fatos, não do VectraB3):** o sinal de impulso, seguido isoladamente, tem retorno médio negativo depois do custo; o resultado positivo vem do formato do pagamento. A cauda (posição presa) domina o risco. Ver `docs/relatorios/B3-MICROMOMENTUM-CALIBRACAO-2026-10-23.md`.

## Sinal (igual ao MM)
Na janela de `InpWindowMs` (1000 ms) do bid: alta/queda ≥ `InpImpulsePts` (WIN 50, WDO 1), ≥ 4 ticks, pullback ≤ 35% do impulso, impulso ≥ 1,5 × spread. Ordem a mercado a favor do impulso. Sem filtro de tendência, zona ou esticamento.
Diferença de código (correção, não filtro): ticks anteriores à última saída ou à retomada de pausa não entram na janela (impulso velho).

## Alavancas de ganho (hipóteses a testar contra o MM)
1. **Reentrada rápida após lucro:** cooldown 250 ms após saída com lucro (MM: 1000 ms) e até 8 entradas por vela (MM: 4).
2. **Escada `ON_WIN`:** sobe só após operação fechada com lucro; perda volta ao nível 1; reinicia a cada dia. Modo `EVERY_ORDER` reproduz o MM (sobe a cada ordem enviada). Níveis 1→10 (+1), +5 até 60, +10 acima.
3. **Pirâmide opcional (desligada):** nova entrada na mesma direção só se **todas** as abertas estiverem com lucro ≥ `InpPyramidMinProfitPts`. Em conta netting soma volume na mesma posição (aviso no INIT).
4. **WIN e WDO:** uma instância por gráfico (WIN magic 4001, WDO 4002), cada uma com escada, limites diários e exposição próprios. Não há risco agregado entre as duas instâncias.

## Saídas (igual ao MM, exceto onde indicado)
TP em pontos ou R$ (também enviado ao servidor em conta real; desligado automaticamente no tester). Trailing: arma com pico ≥ 15 pts, distância max(6 pts, 40% do pico). Saída por tempo só no lucro (120 s, R$ 5). Anti-preso (escape) disponível, **desligado** como no preset real do usuário. Nunca fecha no prejuízo por tempo. SL implementado (virtual, pontos ou R$), **desligado por padrão**.

## Risco
- Sem SL: risco real é exposição aberta, gap e margem. Uma posição presa com 10 contratos custa ~10× a de 1 contrato (ver MM: trades presos de −R$ 333 a −R$ 432 por contrato).
- Limite diário de perda (inclui flutuante): R$ 1.500 por padrão; por padrão **só bloqueia novas entradas** (`InpDailyLimitClose=false`, para não fechar no prejuízo). Ligue `InpDailyLimitClose` para fechar tudo.
- Teto de contratos por ordem (100) e de contratos abertos somados (100).
- Fechamento obrigatório até 17:30 (`LZB3Eod.mqh`), sem novas entradas 5 min antes; entradas até 17:25.
- Preset "IGUAL_MM" desliga o limite diário, como o preset real do usuário.

## O que o VectraB3 NÃO tem do MM (decisão de simplificar)
Contexto de tendência M1 (exigência de impulso ×1,5 contra a tendência), entrada por pullback/pendente, filtros de pilha, anti-slippage, janelas bloqueadas, rotação de CSV por tamanho, 11 CSVs (5 aqui), painel com barras. Se algum fizer falta, entra por pedido.

## Telemetria
`MQL5\Files\VectraB3\<SIMBOLO>_<magic>\<yyyymmdd>\S<hhmmss>\`: `events.csv`, `trades.csv` (nível da escada, MFE/MAE, pts em 1/3/5 s, motivo de saída), `signals.csv` (ENTER/SKIP com motivo), `params.csv` (parâmetros efetivos, schema `VB3-1`), `account.csv` (a cada 5 s).
Limite: o modo "sombra" prometido (resultado futuro de sinais **não** operados) não foi implementado; só há o registro dos sinais e os pts em 1/3/5 s das operações feitas.

## Limitações conhecidas
- Tester da Clear: ticks sintéticos e TP/SL de servidor a preço falso (por isso TP de servidor desligado no tester); não cobra custos; ver `docs` e memória do projeto antes de interpretar qualquer backtest.
- Estado da escada é salvo em variável global do terminal (não persiste no tester) e reinicia a cada dia.
- Validação sugerida: comparar `WIN_IGUAL_MM` × `WIN_ESCADA_LUCRO` × MM v1.20 nos mesmos dias, com custos reais, e depois demo.

## Comparativo com o MM v1.20 no set do usuário (14/11/2026, WINZ26_R ticks 100% reais, R$ 50.000 de pesquisa, sem custos)
Runner `tools/vb3/run_cmp.py`, saída `tools/vb3/out_cmp/`. MM rodou com o `MicroMomentum_B3_v120_WIN_SABADO.set` exato (params.csv conferido: SL R$ 150, TP 160, recuo 40%, escada 1–10). VectraB3 com `VectraB3_v102_WIN_SET_USUARIO.set` (SL R$ 150 virtual, escada a cada ordem, cooldown 1000, 4/vela).
| | 13–27/10 | 28/10–11/11 |
|---|---|---|
| MM v1.20 | 3.903 ops, **−R$ 9.772**, PF 0,91, 2/10 dias + | 1.893 ops, **−R$ 2.820**, PF 0,94, 2/10 |
| VectraB3 | 4.229 ops, **−R$ 29.936**, PF 0,78, 1/10 | 2.129 ops, **−R$ 5.836**, PF 0,89, 3/10 |
Com SL de R$ 150 o ganho das saídas de lucro não cobre os stops (~19% das operações): MM A +R$ 93 mil em lucros × −R$ 103 mil em stops. O VectraB3 perdeu mais que o MM: stops todos virtuais (média −R$ 167 contra −R$ 105 do stop de servidor do MM, que no tester executa no preço exato) e sem a exigência de impulso ×1,5 contra a tendência. Conclusão: nesta base o VectraB3 NÃO supera o MM.
