---
name: ea-optimization-lab
description: Use when mapping EA inputs, preparing controlled parameter sweeps, optimizing .set configurations, comparing Strategy Tester runs, selecting finalists, or assessing robustness for Forex and B3 EAs. Test-only: source code must remain unchanged.
---

# EA Optimization Lab

## Mission and hard boundary

Optimize configurations, not source code. This skill is for systematic testing of existing EAs and selection or rejection of parameter sets. It does not authorize implementation changes.

The following are immutable throughout an optimization run:
- EA source files (.mq5);
- include files and libraries (.mqh and related source);
- strategy logic, defaults, filters, execution and position-management code;
- original user presets and production presets.

Do not patch, refactor, simplify, disable protections, change defaults, or alter logic to make a configuration pass. Do not modify source to fix compilation or tester problems. If compilation or execution fails, record the exact error, stop the affected test path, and report the diagnosis plus proposed corrections separately. Suggestions are allowed; implementation is not.

Generated test presets, parameter manifests, logs and reports are derived artifacts. Store them in a separate, uniquely named run directory. Never overwrite the original source or preset directory. Record source and preset hashes before testing and verify source hashes again at the end.

## Authorization, execution window and deadline

Before running the tester, identify the user's expressly authorized execution window and deadline.

- Do not start a test battery without a defined allowed time window.
- Record the relevant timezone and whether the window refers to local, broker, or terminal time.
- Never run outside the authorized interval or continue beyond the deadline.
- Plan the battery so the broad search uses the available time efficiently and finalist validation can be completed when the user has included it in the authorized window.
- Within the permitted period, prioritize the largest number of valid and useful tests, not merely the largest number of cases launched.
- Reserve time for sanity checks, result export, and a concise final report.
- If the remaining time cannot support the next test reliably, do not launch it. Mark it pending.

If the user did not state an execution window or a deadline, ask for the missing authorization before running tests. Static inspection and planning may proceed without launching the tester.

## Phase 1 — Baseline and environment audit

Before creating a search space:

1. Identify the exact EA, version, source path, source hash and dependency graph.
2. Read the complete input declarations and every numbered input group/menu.
3. Inventory all configurable inputs, types, defaults, enumerations, min/max constraints, dependencies and conditional controls.
4. Identify original presets supplied by the user and previous tested configurations. Preserve them unchanged.
5. Verify that every proposed parameter exists in the tested EA version. Do not invent inputs or map a similarly named variable without verifying semantics.
6. Record broker, account currency, symbol specification, timeframe, date range, modelling mode, spread, commission, swap, slippage/deviation assumptions, deposit, leverage and terminal/server timezone.
7. Perform a baseline run and, where possible, repeat the same baseline to check tester determinism.
8. Confirm data coverage, missing history, gaps, tick quality and symbol mapping before interpreting results.

Do not start a broad sweep until the baseline and execution environment are understood.

## Phase 2 — Build the parameter matrix

Create a complete manifest of the EA's configurable inputs, grouped by the EA's input menus. For each input record:
- exact input name and display group;
- data type and default value;
- allowed values or valid range;
- proposed test values and step;
- whether it is strategic, risk, execution, schedule, or presentation/telemetry;
- whether it interacts with another parameter;
- the reason for fixing or varying it.

Do not silently omit a configurable menu or a user-requested value. Enumerations and booleans must include all relevant choices. For numeric values, include the requested endpoints and a declared, reproducible grid of intermediate values. Add midpoints or finer steps where sensitivity warrants them. Continuous ranges have infinitely many values; never claim that literally every real number was tested. State the grid and resolution actually used.

Inputs that only affect panel rendering or diagnostic verbosity may be fixed for tester efficiency only when they do not alter strategy, execution, or risk. Record such fixed values and restore the intended operational settings in the finalist configuration where applicable. Never disable a strategy or risk control simply to improve the score.

## Phase 3 — Systematic search

Use a staged, reproducible search. The systematic stages are primary:

1. **Seeds:** test the EA defaults and relevant original/user presets as separate baselines.
2. **One-variable-at-a-time:** from the selected baseline, test every planned value of every variable individually. Include numeric intermediate points from the declared grid.
3. **Rank local effects:** record which variables improve, degrade, or do not materially change the baseline. Identify sensitivity and possible plateaus; do not rank only by gross net profit.
4. **Cumulative combinations:** combine the individually improving changes in a documented order and test whether their gains accumulate.
5. **Pairwise interactions:** test combinations among the strongest or most sensitive variables, including cases where an individually weak value may work in combination.
6. **Refinement:** repeat the one-variable and combination passes around the best stable configuration until the result stops improving, the search is sufficiently covered, or the authorized time runs out.
7. **Sensitive-variable grid:** run a complete Cartesian grid for the most influential variables when the grid size fits the remaining time and compute budget. State the exact number of combinations and dimensions.
8. **Directed combinatorial search:** use only as a complement to the systematic passes. It must not replace the full requested value coverage or be presented as exhaustive.

Avoid a blind full Cartesian product over every input when it creates an unmanageable search. Explain the combinatorial size and the systematic coverage actually completed. Deduplicate equivalent configurations and maintain a ledger of cases that were completed, failed, skipped, or left pending.

## Phase 4 — Instrument-specific testing

### Forex

Use the broker's actual symbol as the primary reference, with its real contract specification, tick size, point, spread and commission. Do not silently substitute a generic or synthetic symbol. Document suffixes and broker-specific naming.

### B3 — WIN/WDO and other contracts

Prioritize a custom symbol populated with real price data as the primary research/test source when that is the user's intended dataset. Record the custom symbol name, source, date coverage, point/tick size, contract multiplier, tick value, expiry/roll treatment and any transformations used.

Also test the broker's tradable symbol and continuous contracts when applicable and when data exists. Keep those results separate from the custom-symbol results; differences in feed, contract roll, liquidity and specifications must not be collapsed into one ranking. Do not assume WIN and WDO share the same point, tick or money conversion.

A price-distance result is not a financial result. Convert to money only using the actual contract specifications, contract quantity, spread, fees and other relevant costs.

## Phase 5 — Ranking and diagnostics

Report each completed run with, as available:
- net result after costs;
- drawdown, including relative and absolute measures;
- profit factor and expectancy;
- number of trades and trades per day;
- win/loss distribution and average win/loss;
- worst day and losing streak;
- MFE/MAE and holding time;
- commission, spread and slippage sensitivity;
- margin usage and exposure;
- rejected orders, missed executions and relevant operational errors;
- stability across individual test windows and market regimes.

Use multi-criteria ranking. A single optimization score may help order candidates but cannot be the final decision rule. Do not promote a configuration that earns more by taking unacceptable drawdown, increasing exposure, barely trading, or exploiting a data or modelling defect.

Analyze parameter plateaus and neighboring configurations. A broad stable region is generally more credible than one isolated optimum. Identify fragile settings, regime dependency, overtrading and configurations that do not trade.

## Phase 6 — Finalists, 30-day validation and OOS

Short historical windows are for broad exploration and elimination, not proof of robustness.

- Select a diverse set of finalists, avoiding near-duplicate parameter sets with effectively identical behavior.
- Test each finalist individually over the requested 30-day validation window.
- Test finalists separately on a later, untouched out-of-sample period that was not used to select values.
- The 30-day validation window is not automatically OOS. Label the periods explicitly and preserve chronological separation.
- Where the dataset allows, add walk-forward or rolling-window checks and regime-specific analysis.
- Do not tune against the OOS results and then continue calling that same period out-of-sample. Once used for tuning, it is no longer untouched.
- If a finalist fails OOS or is unstable, report that failure. Do not replace it silently with a new candidate selected from the OOS period.

If the available data or authorized execution window does not permit the full finalist protocol, state exactly which stage was not completed.

## Phase 7 — Robustness and execution realism

Where data and tester capability permit, test sensitivity to:
- spread and commission;
- slippage/deviation and execution delay;
- different market sessions and volatility regimes;
- nearby parameter values;
- different historical windows;
- feed or symbol source;
- missing ticks, gaps and low-liquidity periods.

Use real ticks when available and appropriate. Do not describe an OHLC approximation as tick-accurate execution. Do not infer order-book queue position, institutional latency or true HFT performance from ordinary MT5 tester data.

Consider walk-forward, bootstrap or Monte Carlo methods when the number and quality of observations support them. State the assumptions and limitations. Do not use resampling to disguise a small or biased dataset.

## Phase 8 — No-winner outcome

A positive preset is not guaranteed. If no configuration meets the quality criteria:

1. state plainly that no robust winner was found;
2. identify which input groups and values were tested;
3. list configurations that failed or degraded the baseline and the measured reason;
4. distinguish strategy weakness, parameter sensitivity, data limitations, tester limitations and execution-cost problems;
5. explain whether the EA trades too rarely, overtrades, has negative expectancy, suffers from adverse excursion, or depends on a narrow regime, only when the evidence supports that diagnosis;
6. suggest specific strategy, logic, risk or code changes as recommendations for a separate task;
7. do not implement those changes in this test-only workflow.

Never fabricate a winning preset or promote an incomplete test as a result.

## Required artifacts and final report

Save artifacts under an isolated run folder with an identifier and timestamps. Include:
- EA name/version and source hash;
- environment and data manifest;
- full input/parameter manifest;
- tested values and grid resolution;
- search stages and exact case counts;
- execution window, timezone and deadline;
- completed/failed/skipped/pending case ledger;
- baseline, exploratory and finalist results;
- explicit 30-day and OOS windows;
- selected configurations or a no-winner conclusion;
- original-versus-derived preset mapping;
- limitations and suggested next steps.

The final report must answer:
1. What was tested, and what was not?
2. Which menus, variables and values were covered?
3. How many configurations completed successfully?
4. Which configurations improved or degraded the baseline?
5. Which finalists passed the 30-day and separate OOS checks?
6. What costs and execution assumptions were used?
7. Did source hashes remain unchanged?
8. Was a robust winner found?

Clearly label facts, interpretations and recommendations. Do not claim compilation, backtests, full coverage or OOS validation without evidence. Report exact paths to the generated artifacts.

## Final integrity checklist

- [ ] Authorized execution window and deadline were respected.
- [ ] All source and original preset files remained unchanged.
- [ ] Every tested input exists in the exact EA version.
- [ ] All menus and requested choices were mapped; omissions are explained.
- [ ] Numeric grids and intermediate steps are documented.
- [ ] Baseline and repeatability were checked where possible.
- [ ] Systematic one-variable, cumulative and interaction stages were performed.
- [ ] Directed/random search was only supplementary.
- [ ] Broker/custom/continuous symbols were kept distinct.
- [ ] Costs, symbol specifications and test modelling were recorded.
- [ ] Exploratory, 30-day and OOS periods were kept separate.
- [ ] Incomplete tests were not ranked as completed.
- [ ] No-winner conclusions and negative results were preserved.
- [ ] Source hashes were checked again at the end.


## Protocolo obrigatório de execução local e cobertura (2026-12-03)

- Antes de cada campanha, perguntar e obter autorização explícita para a instalação MT5 exata e janela de execução. B3: sugerir Clear; Forex: sugerir IC Markets. Não inferir autorização de terminal aberto nem reutilizar consentimento. Usar instalação existente autorizada ou instância de teste isolada dela, nunca interferir em terminal operacional, jamais enviar ordens reais. Se isolamento não for comprovado, bloquear.
- Ler references/PROTOCOLO_COBERTURA_EXAUSTIVA.md, references/EXECUCAO_SEGUNDO_PLANO.md e references/CUSTOS_E_CRITERIO_APROVACAO.md da skill. Todos os menus operacionais devem ser inventariados; testar cada booleano elegível em true/false, cada ENUM e cada valor da grade numérica definida, individualmente antes de combinações. Excluir apenas itens puramente visuais da busca por desempenho; preservar parâmetros protegidos e registrar impedimentos técnicos. Testar dependências em contexto ativo. Não substituir cobertura por algumas grades selecionadas. Reportar denominadores, cobertura individual e combinatória separadamente, falhas e pendências.
- Priorizar otimização nativa do MT5; reutilizar tools/gopt como complemento ou alternativa justificada quando compatível. Antes de iniciar, auditar a matriz real de SPECS contra todos os inputs e conferir prazo, isolamento, custos e checkpoints. O sweep existente não prova cobertura integral; seu timeout e orçamento por lote precisam ser verificados contra o deadline absoluto. Não usar um script que possa ultrapassar o prazo sem supervisão local segura. Não alterar fontes dos EAs nem presets originais.
- Preparar plano, critérios e fila uma vez; delegar execução, seleção determinística, combinações, refinamento, finalistas de 30 dias e OOS separado ao processo local independente. Sem chamadas ao Claude/GPT, polling do agente, loops de conversa, subagentes ou ferramentas de IA durante os testes. Não manter uma sessão de IA esperando o processo. Confirmar PID, identidade do processo, manifesto, log, checkpoint e destino do relatório antes de encerrar a interação. Não interromper campanhas válidas existentes; evitar duplicação com lock exclusivo. O supervisor deve respeitar a janela autorizada, inclusive na retomada. Se autonomia não estiver demonstrada, informar bloqueio em vez de fingir execução independente.
- Sem controle de mouse/teclado, sem roubar foco, sem fechar ou modificar janelas do usuário. Testar apenas em ambiente autorizado e comprovadamente seguro. Relatório local ao terminar, com estado final e evidências; análise assistida pelo Claude em uma única consulta posterior, quando solicitada. Notificação automática somente se infraestrutura própria estiver configurada; não prometer retorno espontâneo.
- WIN/Clear: referência de custo por ciclo deve ser reconciliada com nota de negociação e especificação do símbolo. Piso de R$ 1,50 líquido por ciclo/contrato conforme regra atual do DevLab; registrar também bruto e distribuição de ganhos/perdas. Aplicar o piso à expectativa líquida por contrato-ciclo da configuração e informar percentual de ciclos que atingem R$ 1,50; não excluir perdas ou ganhos pequenos do cálculo. Não é TP nem autorização para modificar saídas. Se custo não validado, aprovação pendente. Outros ativos têm critérios próprios. Não duplicar emolumentos/registro nem spread/slippage já refletidos nos fills.

## Otimização nativa MT5 e acompanhamento visual (obrigatório quando compatível)

- Priorizar o Strategy Tester nativo do MetaTrader 5 em modo de otimização não visual (simulação sem animação de operações), usando seu gráfico de otimização e tabela de resultados para acompanhamento opcional pelo usuário. A janela do terminal de testes pode permanecer visível; visibilidade não significa controle da interface nem atividade da IA.
- O usuário pode alternar livremente para o gráfico das passagens (bolinhas) e consultar o andamento. Não forçar foco, não simular mouse/teclado, não maximizar/minimizar ou fechar janelas do usuário. A mera abertura de uma janela autorizada, sem interferência, não é motivo de aborto. Se houver roubo de foco ou interferência real, interromper somente o job próprio de forma segura e registrar BLOCKED_BY_UI_INTERFERENCE.
- Usar os executáveis MT5/MetaEditor existentes, na instalação autorizada por campanha (B3: sugerir Clear; Forex: sugerir IC Markets), em instância de teste isolada do terminal operacional. Nunca iniciar ou selecionar plataforma sem autorização explícita, nem enviar ordens reais.
- Preparar as configurações do tester, presets derivados e fila local uma única vez. Executar várias baterias consecutivas automaticamente, aproveitando os agentes locais do MT5 para passagens paralelas quando o isolamento, memória, CPU e prazo permitirem. Medir capacidade real e preservar recursos para o usuário; não presumir que todos os núcleos estão disponíveis. Não habilitar agentes remotos/cloud pagos sem autorização.
- Fase individual: congelar os demais parâmetros e variar um input operacional por vez, usando otimização completa/lenta (grade exaustiva nativa) quando a faixa definida for viável. Cobrir cada opção ENUM, ambos os booleanos elegíveis e cada valor da grade numérica documentada, incluindo parâmetros condicionais em contexto ativo. Excluir somente apresentação/identidade puramente visual e respeitar parâmetros protegidos. Para conjuntos discretos irregulares, usar lotes/presets ou runner equivalente; não aproximar silenciosamente valores. Uma otimização genética não comprova cobertura exaustiva.
- Após a cobertura individual, executar baterias de combinações dirigidas, grades de parâmetros sensíveis, refinamento e interações entre menus. Otimização genética/amostragem dirigida pode complementar, jamais substituir a cobertura individual exigida. Registrar universo, passagens únicas concluídas, duplicatas, falhas, resultados recuperados de cache e pendências; não confundir quantidade de passagens com quantidade de configurações distintas. Preservar custos reais, métricas líquidas, finalistas individuais de 30 dias e OOS independente.
- O gráfico é telemetria visual, não prova de lucratividade ou robustez. Exportar resultados e logs por bateria, com IDs, parâmetros, período, símbolo, modelagem, custos e estado; verificar artefatos antes de selecionar finalistas. Não depender de leitura visual das bolinhas para decisões. Não alterar fontes dos EAs nem presets originais.
- GOPT ou outros runners existentes continuam permitidos como complemento ou alternativa justificada quando a otimização nativa não representar corretamente a matriz. Verificar previamente se o harness altera código, se há cobertura integral, prazo absoluto, custos, isolamento e recuperação. Não usar variante com lógica alterada em tarefa exclusivamente de teste.
- Claude, GPT e Codex devem encerrar sua atividade após preparar, iniciar e verificar o handoff para o supervisor local. Nenhuma chamada a modelos, polling do agente, subagentes ou manutenção da sessão de chat durante a campanha. O supervisor local executa toda a fila, seleção, refinamento, finalistas, OOS, checkpoints, cancelamento e relatório determinístico, mesmo sem chat aberto. Confirmar PID e identidade do supervisor, lock exclusivo, logs, checkpoint, prazo e destino do relatório. Não prometer retorno espontâneo sem mecanismo externo autorizado; análise por IA ocorre apenas após o término, quando solicitada.
- Prazo absoluto vale para todas as baterias, inclusive finalistas, retomadas e processos filhos. Não iniciar lote que não caiba na janela; encerrar apenas processos próprios quando necessário. Se não houver infraestrutura comprovada para execução autônoma, isolamento ou acompanhamento sem interferência, informar o bloqueio; não substituir por execução monitorada continuamente pelo modelo.


## Preflight de memória de pesquisa obrigatório

Antes de toda nova campanha, aplicar integralmente `.claude/skills/ea-optimization-lab/references/MEMORIA_DE_PESQUISA.md` (dentro da Skill, consultar references/MEMORIA_DE_PESQUISA.md). Inventariar todos os presets do EA na corretora autorizada, processar CSVs completos e logs relevantes do EA/MT5/Strategy Tester, ler pesquisas anteriores e executar primeiro o EA original com defaults verificados, sem preset ou alteração de inputs. Aproveitar histórico de positivos e negativos; deduplicar casos completos somente sob identidade verificável de ambiente, parâmetros e dados. Usar tools/research_memory.py como utilitário local de inventário e índice SQLite de resultados exatos (inventory OUTPUT.jsonl ROOTS..., store DATABASE CONTEXT.json RESULT.json EVIDENCE, lookup DATABASE CONTEXT.json). O utilitário não faz associação automática por EA, análise semântica dos logs, normalização dos inputs ou integração automática com os runners: essas etapas devem ser verificadas/implementadas antes de alegar autonomia completa. Nunca modificar fontes ou presets originais, nem consultar IA durante a execução local. Não interromper campanhas em andamento.


## Integração do histórico ao GOPT

Consultar docs/RESEARCH_MEMORY_INTEGRATION.md. tools/gopt/lab.py consulta índice antes de rodar e arquiva cada janela, inclusive faltantes; sweep.py usa identidade completa, evita repetir resultados verificados, exige todas as janelas no ranking e exporta fila para validação no original. LAB_RESEARCH_MEMORY e LAB_CAMPAIGN_OUTPUT são obrigatórios. Não usar GOPT bruto para contornar preflight; antes de campanhas, validar segurança do runner legado, autorização, isolamento, equivalência e prazo. O executor de finalistas no original permanece pendente. Não interromper campanhas existentes.
