# FluxMatrix B3 — simulação de parâmetros (30/10/2026)

**Conclusão: nenhuma configuração testada tem vantagem robusta depois de custos e derrapagem. Nada foi promovido a preset.**

## Método
- Dados: candles M1 reais do coletor MBA_B3, WIN$N e WDO$N, 24/01/2024 a 30/10/2026, 693 pregões (~390 mil barras cada).
- Motor de sinal (liquidez + fluxo de candle + tendência) replicado do EA em `tools/fluxmatrix/b3sim/sig.py`. Conferência com o seu teste de 01/10: as entradas do tester (09:02, 09:03, 10:01, 10:03, 10:04, 10:21, 10:22, 10:34, 10:38, 10:45, 10:46, 10:48, 10:50, 10:52…) aparecem na réplica.
- Cestos (grid, martingale, TP, trailing, corte opcional) em `sim.py`: entrada na abertura da barra seguinte ao sinal, spread pago em toda entrada (WIN 5 pts, WDO 0,5 pt), taxas WIN R$ 0,50 e WDO R$ 1,35 por contrato ida e volta, cesto aberto no fim do dia fechado a mercado.
- Dentro do candle a ordem dos preços é desconhecida. Dois caminhos: **adverso primeiro** (pessimista) e **favorável primeiro** (otimista). A verdade fica no meio.
- Etapa 1: 120 mil configurações por ativo, sem derrapagem. Etapa 2: 100 mil por ativo, até 2 níveis, derrapagem de 1 tick nas ordens a mercado, 3 dobras temporais.
- **Limite do método:** candles M1 não resolvem TP e trailing de 40 a 100 pts. Falta tick a tick. O custo real de execução (derrapagem) também não é conhecido.

## Resultados
- Etapa 2 com derrapagem de 1 tick: **WDO 0 de 100 mil** configurações positivas nas 3 dobras nos dois caminhos; **WIN 1 de 100 mil** (levels 2, TP 275 pts, trailing 250/20; pior cesto −R$ 8,5 mil).
- Total positivo nos dois caminhos: WIN 1,7%, WDO 0%.
- Preset atual do WIN (2 níveis, TP 80, trailing 40/25): acerto 98–99%, mas com derrapagem de 1 tick e caminho favorável perde R$ 64 mil em 693 dias, pior cesto −R$ 6,6 mil, drawdown R$ 78 mil.
- WIN sem martingale, TP 80 com trailing: +R$ 5 a 10 mil sem derrapagem, −R$ 8 a 11 mil com 1 tick, pior cesto −R$ 1 mil.
- WIN sem martingale, TP 200, trailing 60/20: +R$ 21 a 23 mil sem derrapagem, +R$ 1 a 2 mil com 1 tick, −R$ 10 a 13 mil com 2 ticks.
- Em quase todas as classes, mais níveis de martingale pioram a mediana e a cauda.

## O que isso significa
- Acerto de 95–99% não é lucro: o resultado depende da cauda de perda e do custo por operação.
- O trailing funciona como configurado. Com ativação baixa e distância curta ele fecha a cestos em ganho pequeno, perto do custo.
- Resultado compatível com o que o projeto já achou na B3 (sem padrão direcional operável, B3Agendado com 93% de acerto e saldo negativo).

## Próximos passos possíveis
1. Tick a tick: exportar ticks do WIN/WDO e repetir só as 3 a 5 candidatas.
2. Medir derrapagem e spread reais em demo antes de qualquer teste maior.
3. Decidir se um corte de perda em R$ é aceitável (hoje o perfil do operador é sem SL).

## Atualização: ticks reais (bid/ask), 30/10/2026
- Ticks exportados da Clear: WINZ26 06/08 a 30/10 (56 pregões, ~4 mi de ticks), WDOX26 28/08 a 30/10 (44 pregões). Ticks com bid ≥ ask (15–25%) e preços fora do normal foram descartados. Spread válido: 1 tick em ~48% do tempo, 2 ticks em ~18%.
- Simulador tick a tick: `tsim.py`, `tcommon.py`, `tsweep.py`. Derrapagem e latência (200 ms) nas ordens a mercado.
- Candidatas vindas dos candles (inclusive a "robusta") **perdem** em ticks reais, até sem derrapagem. Preset atual do WIN: −R$ 14 a 24 mil em 56 dias. WDO preset atual: −R$ 16 a 47 mil em 44 dias.
- Varredura de 60 mil configurações por ativo, com 1 tick e 200 ms: WIN 319 positivas nas duas metades (0,5%); WDO 0.
- Classe que sobrevive no WIN: sem filtro de tendência, **sem martingale**, take largo (160 pts ou mais), trailing desligado ou largo. Melhor sem martingale: take 160, +R$ 3,2 mil em 56 dias, pior cesto −R$ 1,1 mil. Quase todo dia sobra um cesto aberto no fim, e o resultado conta o fechamento forçado.
- Amostra curta (56 dias, um regime) e escolhida entre 60 mil: pode ser sorte. WDO: nenhuma configuração positiva com derrapagem.

## Horários do WIN com acerto ≥ 85% (tabela WIN-TABELA-COMPLETA-2026-10-20), recuperação por vela vs por pontos
- Tabelas 15–17 (grades 60/30/15 min): 1.488 linhas horário×lado×alvo; 218 têm acerto ≥ 85%. Dessas, só 19 têm média líquida positiva, 10 positivas na descoberta e na validação, 2 positivas em todos os anos. Mediana líquida: −11,6 pts por operação; perda média nos dias sem alvo: −934 pts (R$ 187); pior dia mediano −3.355 pts. O próprio documento: 0 horários estáveis em 12.264 testes de 1 min, contra 0,5 esperado por acaso.
- Réplica da tabela em `sched.py`/`sched_run.py` (candles M1 WIN$N, 693 pregões): acerto 90,1% no 09:15 compra 150 (tabela 90,2%).
- Carteira com o maior alvo ≥ 85% por horário e lado (61 horários/lados, alvo mediano 100 pts), um cesto por vez, fecha 17:55:
  - sem recuperação: −R$ 7 mil (sem derrapagem), −R$ 14 mil (5 pts);
  - recuperação por pontos 200/400/600 (2 níveis ×2): +R$ 28 mil / +R$ 2 mil / −R$ 16 mil sem derrapagem; +R$ 3 mil / −R$ 33 mil / −R$ 37 mil com 5 pts; sempre negativa na 1ª metade; pior cesto −R$ 6 mil;
  - **recuperação por vela** (fecha abaixo da pior entrada, espaçamento 3/5/10/20 velas): −R$ 50 mil a −R$ 73 mil sem derrapagem, −R$ 87 mil a −R$ 95 mil com 5 pts; 3 níveis: −R$ 131 mil / −R$ 202 mil. Pior que por pontos em todas as variantes.
  - corte R$ 150 / 300: −R$ 12,6 mil / −R$ 8,3 mil.
- Só as 7 linhas com média > 0 nas duas metades: sem recuperação +R$ 3,3 mil (1ª metade −R$ 0,1 mil), com recuperação por vela +R$ 9,2 mil mas pior cesto −R$ 5,7 mil. Seleção feita no mesmo período: não vale como prova.
- Operar o lado contrário no horário quando a favor da tendência: não testado.

## Lado da tabela × tendência no momento (`sched_trend.py`, candles M1, 693 pregões, 61 horários/lados ≥ 85%)
- Tendência do momento = sinal de (fechamento − abertura do dia), usando só barras fechadas. Também testadas: EMA200, EMA50, retorno de 30 min.
- **Contra a tendência** (lado da tabela só quando é contra): negativo em todas as variantes (sem recuperação, derrapagem 5 pts: −R$ 18 mil).
- **Lado da tabela sem filtro**: −R$ 14 mil sem recuperação (5 pts).
- **Sempre na tendência do dia**, alvo da tabela, sem recuperação: +R$ 12 mil (0 pts) / +R$ 6,0 mil (5 pts); positivo nos 3 anos (1,7 / 2,8 / 1,5 mil); pior cesto −R$ 1,5 mil; 57% dos dias positivos.
- Com recuperação por pontos 200 (2 níveis ×2), 5 pts: +R$ 94 mil, pior cesto −R$ 10,4 mil, pior dia −R$ 10 mil. **Não confiável**: placebo com horários aleatórios e a mesma regra deu +R$ 78 mil em média (mín +R$ 41 mil), e com a tendência invertida +R$ 38 mil. O ganho vem da estrutura alvo 100 + recuperação 200 no simulador de candles, que em ticks reais se mostrou otimista.
- Sem recuperação, placebo de horários aleatórios (60 sorteios, tendência do dia, alvo 100, 5 pts): média +R$ 1,3 mil (−R$ 6,8 mil a +R$ 10,1 mil). A tabela real (+R$ 6,0 mil) fica no percentil 88: **os horários da tabela não se distinguem do acaso**. A tendência do dia, sim, parece ajudar um pouco (o acaso com tendência é positivo; contra a tendência é negativo).
