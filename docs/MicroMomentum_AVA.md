# MicroMomentum v2.94 na Ava Trade (MT5) — CrudeOIL, US_30, EURUSD

Instalado em `Terminal\9B10...\MQL5\Experts\MicroMomentum_v294.mq5/.ex5` (o .ex5 é o compilado do projeto, não recompilado no terminal Ava). Presets em `MQL5/Experts/MicroMomentum/presets/` e copiados para `MQL5\Profiles\Tester` e `MQL5\Presets` do terminal Ava. Nenhum foi testado no Strategy Tester.

Todos: lote 0,01, escada +0,01 até 0,05, cesto de recovery até 3 pernas e 0,10 de lote total, Master 3 (emergência) desligado, SL e SL do cesto desligados, hedge desligado, sem fechamento forçado, stop diário ligado (só bloqueia novas entradas). Base: preset do ouro v294; só pontos, lotes e dinheiro foram reescalados.

| Preset | Magic | Impulso | TP | Recoil | Recovery dist/alvo | Stop diário |
|---|---|---|---|---|---|---|
| `v294_AVA_CrudeOIL` | 2943 | 6 | 15 | 8 | 25 / 10 | US$ 30 |
| `v294_AVA_US_30` | 2944 | 12 | 35 | 15 | 40 / 20 | US$ 10 |
| `v294_AVA_EURUSD` | 2945 | 30 | 90 | 30 | 100 / 40 | US$ 10 |

## Base de cada ativo
- **CrudeOIL**: contrato lido do gráfico (1 lote = 1.000 barris, ponto 0,01, spread 3). Valores convertidos dos ticks da IC (mesmo mercado). Detalhes em `MicroMomentum_XTIUSD.md`.
- **US_30**: preço ~51.900, spread 5 pontos (visto na Observação do Mercado). Faixas do US30 da IC (MBA): M1 mediana 10 / p90 23,5 pts; M15 40; D1 579 / 976. Spread de 5 pts é metade da faixa mediana de M1, então o custo pesa muito: TP ≥ 7× o spread.
- **EURUSD**: **sem medição própria**. Os candles do MBA/FP para EURUSD estão arredondados em 2 casas e são inutilizáveis. Valores baseados em ordem de grandeza típica (spread ~1,2 pip, M15 ~12 pips, dia ~70 pips) e no spread dos outros pares da Ava.

## Pendências (valores assumidos, não verificados)
- Especificação dos símbolos na Ava: valor do tick, lote mínimo/passo e contrato de US_30 e EURUSD. Rodar o script `ListSymbols` no terminal Ava (instalado em Scripts\ListSymbols) gera `Common\Files\ListSymbols_<servidor>.csv`; com ele os lotes e o dinheiro por ponto são conferidos.
- Horário do encerramento do dia (`InpEodStart/End` 22:30–01:00, servidor) vem do ouro da IC; o fuso do servidor Ava e o horário de cada ativo não foram verificados.
- Não há evidência de edge para nenhum dos três; a análise de ticks do petróleo mostrou reversão após impulso.

## US_30 — primeiro teste (01/06 a 29/06/2026, parcial, ticks da Ava, preset v294_AVA_US_30)
- Contrato medido nos trades: **US$ 10 por ponto por lote** (0,01 lote = US$ 0,10/pt; 100 pts = US$ 10). A suposição de US$ 1/pt do preset estava errada; o stop diário de US$ 10 equivale a ~100 pts em 0,01 lote.
- 228 posições, 127 cestos de recovery (101 fecharam no alvo do cesto), líquido +US$ 1.671, pior flutuação de uma posição −US$ 290,70.
- **Master disparou 1 vez** (09/06 00:05, gatilho FECHAMENTO da janela EOD): lote 0,25 (ideal 1,29, limitado pelo teto), fechou no TP com +US$ 92,50, mas com flutuação de −US$ 185 antes. Gatilhos por tendência, pontos e tempo: 0 disparos. Master 3 desligado, 0 eventos.
- 13 DAILY_STOP_HIT (limite apertado demais para US$ 0,10/pt); 25 CRASH_FREEZE; 770 ENTRY_REJECTED por `market closed` (10018), 2 CLOSE_FAILED pelo mesmo motivo (22:28, antes da pausa).
- Resultado de 1 mês de simulação, sem custos além do spread do tester, sem out-of-sample: não é evidência de edge.

## v2.95 — encerramento obrigatório (não ficar posicionado no fechamento)
Arquivos: `MicroMomentum_v295.mq5/.ex5` (compilado no MetaEditor da Ava: 0 erros, 1 aviso de descrição longa) e presets `v295_AVA_CrudeOIL`, `v295_AVA_US_30`, `v295_AVA_EURUSD`. Não testado no Strategy Tester.

Problema medido no teste do US_30 (junho): a janela do preset (22:30–01:00 servidor) vinha do ouro da IC e não cobria o fechamento real. Nas barras do tester a pausa diária é 20:59–22:01 e a sexta fecha 20:58 (servidor, horário de verão dos EUA); 770 ordens foram rejeitadas por `market closed` e 2 fechamentos falharam às 22:28. O Master só disparou 1 vez em 21 dias.

O que a v2.95 faz (`InpEodForce=true`, `InpEodAuto=true`):
- **Janela pelo fim real da sessão** (`SymbolInfoSessionTrade`, em hora do servidor, acompanha o horário de verão): abre `InpEodMinBefore` (120 min) antes da pausa diária e `InpEodFriMinBefore` (240 min) antes do fechamento de fim de semana. Sem entradas novas na janela.
- **Cesto aberto na janela**: recovery com distância × `InpEodRecDistMult` (0,5); freio de crash e bloqueios de meta/stop diário **não** travam o cesto; recovery travado por teto de lote passa ao Master; o Master dispara assim que o recovery esgota (gatilho `ENCERRAMENTO`, sem esperar retorno), 2 tentativas, com teto de lote próprio (`InpEodMasterMaxLotMult` 3,0 e `InpEodMasterMaxTotalLots` 0,30 nos presets).
- **Fecha no lucro**: na janela, o cesto/posições fecham a mercado quando o líquido passa de `InpEodCloseProfitMoney` (0). Nunca fecha no prejuízo.
- **Se terminar a janela posicionado**: evento `EOD_POSICIONADO` (nível ERROR) no log e na telemetria.
- Modo manual: `InpEodAuto=false` usa `InpEodStart/End`.

Limites e riscos (sem SL e sem fechamento forçado no prejuízo, como combinado):
- Não há garantia de zerar: se o preço não voltar até o fechamento, o cesto fica aberto (sexta: o fim de semana inteiro). O Master 3 (`InpEmEnable`) continua desligado; ligá-lo é a única camada extra.
- Aumentar lote perto do fechamento aumenta a exposição ao gap/spread: 0,30 lote em US_30 ou petróleo = US$ 3 por ponto (100 pontos = US$ 300).
- O limite de spread (`InpMaxSpreadPoints`) continua valendo; spread alto perto do fechamento pode impedir o Master.
