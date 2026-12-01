# XAUUSD_MicroImpulse_v110 (versão 1.10)

Arquivo **separado** da v1.00: `XAUUSD_MicroImpulse_v110.mq5`. A v1.00 continua em `XAUUSD_MicroImpulse.mq5`, intacta, nos mesmos terminais.

Correção da v1.00 conforme o documento **"XAUUSD Micro Impulse: Especificação de Correção e Reconstrução do Núcleo, versão 1.1"** (01/12/2026).

## Situação real (sem contradição)

| Item | Situação |
|---|---|
| v1.00 | Compilada. **Testada no Strategy Tester** em 01/12 (cópia isolada da IC): todas as configurações negativas (`tools/gopt/RELATORIO_MICROIMPULSE_2026-12-01.md`). Nunca rodou em demo. |
| v1.10 | Compilada com 0 erros e 0 avisos na IC e na FP (01/12/2026). **Ainda não testada**: as fases A–E da seção 11 do documento não foram rodadas. |
| Lucro | Nada comprovado. A seção 12 do documento exige markout líquido positivo fora da amostra antes de qualquer conclusão. |

## Fonte canônica e arquivos

- **Base:** v1.00, blob `8c3cb814` (commit `b18df42`). Projeto, IC, FP e GitHub eram idênticos; `b18a3f02` é o mesmo fonte em CRLF. Detalhes em `ref_v100/FONTE_CANONICA.md`. A v1.00 está guardada intacta em `ref_v100/`.
- **Fonte 1.10:** `XAUUSD_MicroImpulse_v110.mq5`, sha256 `b5826013…5936faa9a`. Hashes completos em `build/HASHES_v110.txt`.
- **EX5:** gerados do mesmo fonte em cada terminal:
  - `build/XAUUSD_MicroImpulse_v110_IC.ex5` (sha256 `e1030579…627c83c00`)
  - `build/XAUUSD_MicroImpulse_v110_FP.ex5` (sha256 `bfc4df83…4565ad119f`)
- **Logs de compilação:** `build/compile_v110_IC.log` e `build/compile_v110_FP.log`.

| Local | Caminho | Versão |
|---|---|---|
| Projeto | `MQL5/Experts/XAUUSD_MicroImpulse/XAUUSD_MicroImpulse_v110.mq5` | 1.10 |
| IC Markets | `%APPDATA%\MetaQuotes\Terminal\010E0471...\MQL5\Experts\XAUUSD_MicroImpulse\XAUUSD_MicroImpulse_v110.mq5` + 3 presets v110 em `MQL5\Presets` e `Profiles\Tester` | 1.10 |
| FP Markets | `%APPDATA%\MetaQuotes\Terminal\5194A13C...\MQL5\Experts\XAUUSD_MicroImpulse\XAUUSD_MicroImpulse_v110.mq5` + 3 presets v110 | 1.10 |

A v1.00 (`XAUUSD_MicroImpulse.mq5`) e os presets dela continuam nos terminais, sem alteração. As duas versões podem rodar juntas: a 1.10 usa outro magic padrão (30113110), outra pasta de CSV e outra trava diária.

## BUG-01 a BUG-12

| ID | Status | O que foi feito |
|---|---|---|
| BUG-01 | Corrigido | `ViewWindow`: a velocidade só existe com tempo de mercado observado > 0 (`time_msc`). Se a janela inteira cai no mesmo milissegundo, a velocidade fica **indisponível** (`vel_valid=0`, "NA" no CSV). O fallback de 10 ms ou da duração nominal foi removido. A sequência direcional (`run_up/run_dn`) é uma medida separada, por evento. |
| BUG-02 | Corrigido | Cada janela registra a duração **nominal** e a **efetiva** (CSV `*_nom_ms` / `*_eff_ms`). Quando o mínimo de mudanças estende a janela, a efetiva aparece maior que a nominal. |
| BUG-03 | Corrigido | `PushTick` separa os contadores: `quote_updates` (toda cotação válida, mesmo sem mudança de preço), `price_changes`, `up_steps`/`down_steps`, `same_ms`, `dup_exact` (só a duplicata exata é descartada), inválidos e fora de ordem. Last, volume e flags são gravados como o feed manda; o EA não fabrica volume. |
| BUG-04 | Corrigido | Entrada = gatilho rápido (deslocamento ≥ X pts na janela rápida **ou** N mudanças seguidas no mesmo sentido) + **uma** confirmação (aceleração favorável **ou** persistência). As janelas de 250/500 ms viraram contexto e telemetria. O score 0–100 é auxiliar, com veto só no modo experimental `MI_SCORE_VETO`. |
| BUG-05 | Corrigido | O movimento esperado linear virou telemetria; o gate é opcional e vem desligado. Cada sinal novo (entrando ou não) ganha markout a 50/100/250/500/1000 ms no CSV `signals_*.csv`: executável e mid, MFE/MAE em 1 s e líquido estimado. |
| BUG-06 | Corrigido | `ManagePosition` usa sempre a cotação atual de `SymbolInfoTick` para P&L e proteção. Com features inválidas ou feed velho, avalia só as proteções duras e o piso já conquistado; sem cotação válida, não inventa preço. |
| BUG-07 | Corrigido | Camadas separadas: a **invalidação rápida** (gatilho rápido virou contra, sem perda mínima fixa); o **Hard Max Adverse** em pontos e em dinheiro, independente de score e aceleração; o **stop de emergência no servidor**; e o **Daily Risk Lock**, persistido até o próximo dia do servidor. |
| BUG-08 | Corrigido | `IngestTicks` processa o lote em ordem e mede ticks do lote, intervalo do lote, tempo de ingestão e idade do feed. Lote atrasado acima de `InpMaxBacklogMs` ou feed velho = sem entrada naquele tick. A decisão usa a cotação atual (`SymbolInfoTick`). |
| BUG-09 | Corrigido (continua experimental) | SERVER_OCO enumera **todas** as pendentes do EA. Lado órfão ou excesso de pendentes desmonta o par; ordem inesperada leva a SAFE_LOCK. Modificação e remoção registram o retcode. Execução dupla: SAFE_LOCK fecha a mais nova. Sem teste próprio em hedging/netting ainda. |
| BUG-10 | Corrigido | `InpMaxCyclesPerMinute = 0` (desligado) e fora do sinal. Novo limitador operacional `InpMaxRequestsPerSec`, que nunca bloqueia fechamento. O cooldown após operação foi removido: rearma na cotação seguinte com flat confirmado. A pausa acontece só após recusa. |
| BUG-11 | Corrigido | Distância do trailing por `InpTrailVolMode`, com range (padrão), RMS normalizado por 1 s ou dispersão robusta (mediana de \|passo\| × √n). Limitada entre `InpTrailMinDistance` e `InpTrailMaxDistance`. As três medidas e a distância usada vão para o CSV. O piso nunca recua. |
| BUG-12 | Parcial | O valor do ponto vem das propriedades reais do símbolo. A comissão real é medida nos deals: no init (histórico de 30 dias) e a cada ciclo. Divergência acima de 20% contra o input gera log (`COMMISSION_CHECK`/`COMMISSION_DIVERGENT`). **Pendente:** conferir contra o extrato real de IC e FP, o que depende de rodar o EA. |

## Como entra e como sai (1.10)

- **Estados:** ARMED_BOTH (compra e venda virtuais) → ENTRY_SENT (um lado, sem segundo envio) → POSITION → CLOSE_SENT → RECONCILE → ARMED_BOTH na próxima cotação válida. Qualquer divergência leva a SAFE_LOCK, que só retoma com conta limpa **e** sem request pendente.
- **Saídas, em ordem de prioridade:**
  1. limite diário;
  2. Hard Max Adverse (300 pts);
  3. piso do trailing cruzado pela cotação executável;
  4. **estagnação:** o preço passa `InpStagnationMs` (5 s) sem fazer novo pico, **com ou sem trailing armado**. Se o lucro líquido for positivo, sai com o lucro (`STAGNATION_PROFIT`); se não, sai porque o impulso não continuou (`STAGNATION_TIMEOUT`). Usa só o preço, então funciona mesmo sem features válidas;
  5. exaustão forte (com lucro);
  6. invalidação rápida (antes de armar o trailing).
- **Proteção no servidor:** stop de emergência a 1.500 pts, **ligado por padrão**. A regra de proteção 8.3 do documento manda que nenhuma posição dependa só do terminal. Isso muda o padrão do projeto (SL desligado) por ordem do operador ao pedir que o documento fosse seguido.
- **Custos:**
  - **P&L executável:** compra fecha no bid e venda no ask, então o spread já está no preço. Desconta comissão e uma reserva de slippage de saída.
  - **Markout:** desconta comissão e slippage de ida e volta.
  - Estimativa e comissão real ficam em colunas separadas.

## Telemetria (`MQL5/Files/XAUUSD_MicroImpulse_v110/`)

| Arquivo | Conteúdo |
|---|---|
| `<símbolo>_<magic>_events_AAAAMMDD.csv` | **Por evento:** timestamp de mercado (ms) e contador local (µs); feed (bid/ask/mid, spread e mediana, flags, last/volume, contadores, idade, lote); 3 janelas com nominal/efetiva, n, deslocamento, velocidade ou NA e eficiência; aceleração ou NA; sequência; taxas; gatilhos e features que dispararam; score; custo; código exato do bloqueio. |
| `..._signals_AAAAMMDD.csv` | **Cada sinal novo:** entrou ou não e por quê; gatilho; contexto; markout executável e mid em 50/100/250/500/1000 ms; MFE/MAE em 1 s; líquido estimado. |
| `..._cycles_AAAAMM.csv` | **Cada ciclo:** gatilho, preços, slippage, volume pedido e executado, MFE/MAE/pico, piso, distância e medida de vol, motivo e recuo da saída, velocidade e exaustão na saída, bruto, comissão real e estimada, swap, taxa, líquido, latências, request/ordem/deal. |

O CSV é gravado no OnTimer. Se o buffer encher, a perda é contada e registrada (`TELEMETRY_LOSS`), nunca silenciosa.

## Presets (`presets/`, todos EXPERIMENTAIS e não testados)

| Arquivo | Magic | Uso |
|---|---|---|
| `XAUUSD_MI_v110_FASE_B_OBSERVADOR.set` | 30113110 | Fase B: modo observador, só sinais e markout, **sem ordens** |
| `XAUUSD_MI_v110_CONSERVADOR_EXPERIMENTAL.set` | 30113111 | gatilho 20 pts/4 seguidas, persistência 0,70, spread 12, trailing 15 |
| `XAUUSD_MI_v110_AGRESSIVO_EXPERIMENTAL.set` | 30113112 | gatilho 10 pts/2 seguidas, persistência 0,55, spread 15, trailing 6 |

## Instalação

1. Anexar ao gráfico do XAUUSD **exato** da corretora (com sufixo), em qualquer timeframe. Se `InpSymbol` for diferente do gráfico, o EA recusa iniciar.
2. Conferir no log:
   - `INIT | SIMBOLO ...`: point, tick size, tick value, valor do ponto por lote, comissão em pontos, HEDGING/NETTING e sessões;
   - `COMMISSION_CHECK`.
3. Fase B antes de operar: usar o preset `FASE_B_OBSERVADOR` e analisar `signals_*.csv`.
4. **VPS:** perto do servidor da corretora (Londres/LD4 para IC e FP). Acompanhar a latência no painel.

## Procedimento de emergência

| Situação | O que fazer |
|---|---|
| Posição contra e o EA não saiu | Botão **FECHAR TUDO** no painel (fecha e pausa), ou fechar manualmente; o EA registra `MANUAL_CLOSE`. |
| SAFE LOCK | Entradas paradas. Ver o motivo no painel e no log. O EA retoma sozinho depois de 5 s com a conta limpa e sem request pendente. |
| Terminal ou VPS caiu | O stop de emergência no servidor (1.500 pts) limita a perda. Ao voltar, o EA reconcilia a conta e adota a posição do magic. |
| Spread disparando ou notícia | PAUSAR (bloqueia entradas; no OCO retira as pendentes). |
| LIMITE DIA | Sem novos ciclos até o próximo dia do servidor, mesmo recarregando o EA. |

## Não concluído (entregáveis da seção 15)

- CSV de sinais/shadow com markout real: o EA grava, mas **não foi rodado** (Fase B).
- Relatórios de tester, comparativos por período, walk-forward e demo (fases A, C, D e E).
- Testes de execução parcial, OCO, desconexão, timeout e reentrada.
- Comissão real conferida contra o extrato de IC e FP (BUG-12).
