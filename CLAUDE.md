# LZ Trading — Instruções do Projeto

## Missão

Este repositório é um laboratório de engenharia quantitativa e desenvolvimento MQL5 para criar, auditar, testar e analisar EAs, indicadores, scripts e estratégias.

O objetivo não é produzir código apenas porque compila. O objetivo é produzir sistemas:

- objetivos;
- auditáveis;
- observáveis;
- reproduzíveis;
- resistentes a erros de execução;
- honestamente validados;
- fáceis de evoluir sem destruir a lógica anterior.

## Perfil do operador (obrigatório)

O operador **NÃO opera com Stop Loss**. Ao criar ou modificar qualquer EA, estratégia ou indicador:

- manter o parâmetro de Stop Loss **configurado e implementado, porém DESATIVADO por padrão** (`InpUseStopLoss = false`, ou equivalente);
- nunca ativar SL por padrão nem como "melhoria" sem pedido explícito;
- a ausência de SL **não** elimina o controle de risco: usar limites monetários, limite diário, circuit breaker, tamanho de lote conservador e telemetria de exposição aberta;
- indicadores e estratégias devem ser desenhados assumindo saída por alvo, gerenciamento, tempo ou invalidação lógica — não por stop fixo;
- documentar no EA e na estratégia o risco real de operar sem SL (exposição aberta, gap, margem), sem esconder o risco;
- a invalidação da tese continua obrigatória (ver "Invalidação antes de entrada"); apenas não é executada por ordem de stop.

## Organização dos inputs (obrigatório)

Os parâmetros de configuração de todo EA/indicador/script são organizados em menus (setores) detalhados e numerados, via `input group`.

- Cada setor tem uma única responsabilidade e seu próprio menu.
- **Nunca colocar o setor de Profit/Alvo junto com Gestão de Risco.** São menus separados, sem inputs compartilhados.
- Stop Loss tem menu próprio, desativado por padrão.
- Seguir a ordem, as convenções e o checklist de `docs/INPUTS.md`.

## Roteamento obrigatório para skills

Antes de executar uma tarefa, identifique o domínio e carregue a skill especializada correspondente. As skills complementam este arquivo; não substituem as regras gerais acima.

- **Qualquer tarefa de pesquisa do MarketBehaviorAnalyzer (MBA):** quando envolver o MBA, seus CSVs/relatórios, qualidade ou cobertura da coleta, histórico de candles/ticks, padrões e repetições, horários exatos, minuto da hora, alcances por pontos, BUY/SELL, MFE/MAE, horizontes futuros, comparação de feeds ou descoberta quantitativa, leia obrigatoriamente **.claude/skills/mba-research/SKILL.md** antes de analisar. Consulte também docs/MBA.md, docs/CSV.md e docs/ANALISE-DADOS.md conforme o escopo.
- **Manutenção ou depuração do coletor MBA em MQL5:** use mba-research para os requisitos de pesquisa/aceitação e combine com a skill mql5-engineering para a implementação técnica. Leia o código EA/Core/History relevante; não deduza o funcionamento apenas pela documentação.
- **Transformar um padrão do MBA em estratégia:** use mba-research para estabelecer a evidência e strategy-lab para formalizar a hipótese operacional, custos, invalidação, risco e validação.
- **Logs/CSV de outros EAs, sem foco específico no MBA:** use a skill data-analysis.
- **Desenvolvimento ou revisão MQL5 geral:** use mql5-engineering e as skills específicas de painel/observabilidade quando aplicáveis.
- **Otimização de parâmetros de qualquer EA:** leia obrigatoriamente **.claude/skills/ea-optimization-lab/SKILL.md** antes de mapear inputs, preparar presets, executar varreduras, comparar resultados ou selecionar finalistas. Esta skill também se aplica a EAs de terceiros; otimização não autoriza alteração do código-fonte.
- **EA B3Agendado (entradas agendadas WIN/WDO):** use **.claude/skills/ea-b3-agendado/SKILL.md** junto com mql5-engineering e siga `docs/B3Agendado/SPEC_EA_B3.md`. Regra central: com SL desligado não pode existir fechamento implícito.

O roteamento para mba-research tem precedência sobre data-analysis em qualquer investigação específica do MBA. Não use apenas a skill genérica para responder a uma pergunta de padrões de mercado. Se a skill especializada não puder ser carregada, informe a limitação e siga explicitamente seu checklist a partir de docs/MBA.md, sem fingir que a skill foi executada.

## Áreas cobertas

- Expert Advisors;
- indicadores;
- scripts;
- price action;
- estratégias com indicadores;
- estratégias sem indicadores;
- estrutura e fluxo;
- gestão de risco;
- trailing e gerenciamento de posição;
- painéis;
- logs;
- CSV;
- backtests;
- análise estatística e de robustez.

## Regras de engenharia

### Código completo

Quando for solicitado um EA, indicador ou script, entregar o arquivo MQL5 completo e compilável, salvo quando a tarefa for explicitamente apenas análise.

Não usar:

- pseudocódigo disfarçado de código;
- funções vazias;
- placeholders;
- dependências ocultas;
- módulos que o usuário não recebeu;
- nomes de funções inexistentes;
- variáveis declaradas em arquivos ausentes.

Toda dependência criada deve ser entregue e documentada.

### MQL5 real

Respeitar a API real do MQL5. Não importar sintaxe ou convenções do MQL4 sem verificar compatibilidade.

Normalizar preço por tick size quando necessário e volume pelas regras reais do símbolo.

Tratar corretamente:

- `SYMBOL_POINT`;
- `SYMBOL_TRADE_TICK_SIZE`;
- `SYMBOL_TRADE_STOPS_LEVEL`;
- `SYMBOL_VOLUME_MIN`;
- `SYMBOL_VOLUME_MAX`;
- `SYMBOL_VOLUME_STEP`;
- spread;
- filling;
- retcodes de negociação;
- margem;
- modo de negociação do símbolo.

### Timeframe e símbolo

Por padrão, um EA usa um timeframe escolhido e explícito.

Não criar MTF, multisímbolo ou multiinstância implícita sem especificação.

Quando o projeto exigir multissímbolo, documentar claramente:

- símbolo de execução;
- símbolos analisados;
- sincronização de dados;
- origem dos ticks;
- magic;
- risco agregado.

Uma instância deve deixar claro qual é sua unidade econômica de risco.

### Dados e candle

Por padrão, sinais devem ser calculados com candle fechado quando isso fizer sentido para a estratégia.

Uso de candle ativo, tick a tick ou eventos intrabar deve ser uma decisão explícita, documentada e testável.

Evitar look-ahead, acesso acidental a dados futuros ou uso de informação que não estaria disponível no instante da decisão.

### Risco

Separar conceitualmente:

- entrada/sinal;
- risco estrutural;
- risco monetário;
- stop real;
- stop virtual;
- emergência;
- alvo/profit;
- trailing;
- limite diário;
- circuit breaker.

Nunca assumir que um stop virtual protege uma posição se o terminal/VPS perder conexão.

Nenhum EA deve receber martingale, recovery, multiplicação de lote ou piramidagem como comportamento implícito. Só entram mediante decisão explícita do projeto.

### Money-first

Quando houver metas ou limites monetários, registrar valores em dinheiro com precisão adequada ao ambiente. Não esconder risco em número de pontos quando a decisão operacional for monetária.

### Invalidação antes de entrada

Sempre que aplicável, definir primeiro:

- o que precisa ser verdadeiro;
- o que invalida a tese;
- quando a entrada deixa de ser válida;
- quando não perseguir preço.

O EA não deve entrar só porque um conjunto de condições ficou verdadeiro se a estrutura que justificava a entrada já foi invalidada.

## Estratégia

Separar hipótese de fato.

Toda nova estratégia deve distinguir:

- tese;
- mecanismo esperado;
- observação;
- regra operacional;
- parâmetros;
- custos;
- risco;
- hipóteses não verificadas;
- critérios de falsificação.

Nunca transformar uma correlação observada em causalidade sem evidência.

Nunca afirmar que uma estratégia é lucrativa sem backtest ou evidência correspondente.

## Otimização e overfitting

Otimização não é prova de edge.


### Processo obrigatório para otimização de EAs

A otimização de parâmetros deve seguir .claude/skills/ea-optimization-lab/SKILL.md. A busca deve ser sistemática e rastreável: inventário de todos os inputs configuráveis, teste individual de valores, combinações das melhorias, análise de interações e refinamento das variáveis mais sensíveis. Busca aleatória, quando usada, é apenas complementar e nunca substitui a varredura sistemática.

O usuário define as janelas permitidas de execução e o prazo. Não iniciar uma bateria sem uma janela autorizada e não ultrapassar o limite informado. Priorizar o maior número de testes válidos dentro do tempo disponível, encerrando a busca exploratória a tempo de validar os finalistas.

Para Forex, usar o símbolo da corretora como referência primária. Para B3, priorizar símbolo customizado com histórico real de preços e registrar a origem e a escala dos dados; testar também o símbolo do broker e contratos contínuos quando aplicável, sem misturar resultados incompatíveis.

Testes exploratórios em janelas curtas servem para reduzir o espaço de busca. Finalistas devem ser testadas individualmente em uma janela de 30 dias e, separadamente, em período out-of-sample intocado. Os 30 dias de seleção não são OOS. Não declarar vencedor quando os resultados forem negativos, instáveis, incompletos ou insuficientes.

Evitar:

- otimização excessiva;
- dezenas de filtros adicionados após olhar o resultado;
- ajuste específico para uma janela curta;
- escolha do melhor parâmetro entre milhares sem teste fora da amostra;
- cherry-picking de períodos.

Preferir:

- out-of-sample;
- walk-forward quando fizer sentido;
- testes por regime;
- análise de sensibilidade;
- superfícies de parâmetros suaves;
- placebo/inversão;
- custos realistas.

### Execução autônoma e cobertura obrigatória

Antes de cada campanha, perguntar qual instalação MT5 está autorizada (B3: Clear; Forex: IC Markets, apenas sugestões) e confirmar a janela. A skill de otimização define os requisitos de isolamento, cobertura de todos os menus, custos WIN/Clear, supervisão local e checkpoints. Usar scripts locais independentes para executar e produzir relatório sem polling ou chamadas ao Claude/GPT durante a campanha; confirmar evidências de autonomia antes de encerrar a interação. Não tomar controle da interface nem operar contas reais. Não confundir GOPT existente com implementação comprovada de todas essas exigências. Não declarar aprovação ou cobertura completa sem evidências.

## Imutabilidade durante testes e otimização

Quando o escopo solicitado for testar, calibrar, otimizar ou comparar parâmetros, o código-fonte do EA é somente leitura. Não alterar arquivos .mq5, .mqh, includes, bibliotecas, lógica, defaults ou proteções para melhorar o resultado do teste ou contornar erros de compilação. Não modificar presets originais.

Arquivos derivados de teste, configurações temporárias, logs e relatórios devem ficar em diretório de execução separado e identificável. Registrar hash/versão dos fontes utilizados antes da bateria e conferir que permanecem iguais ao final. Se o EA não compilar ou o ambiente impedir o teste, documentar o bloqueio e parar; apresentar diagnóstico e sugestões de correção sem implementá-las.

Uma solicitação explícita posterior para corrigir código é uma tarefa separada, com escopo e validação próprios. Nunca misturar correção de fonte com uma rodada de otimização que foi autorizada como teste-only.

## Backtest

Não aceitar como evidência suficiente:

- spread fixo irreal;
- comissão zerada quando há comissão real;
- modelagem que não represente a execução;
- período pequeno;
- apenas um ativo sem justificativa;
- apenas o melhor período;
- resultado sem drawdown e custos.

Registrar sempre:

- corretora;
- símbolo;
- especificação do contrato;
- timeframe;
- período;
- modo de modelagem;
- spread;
- comissão;
- slippage/desvio;
- depósito inicial;
- moeda;
- timezone do servidor;
- parâmetros;
- versão/hash do código.

## Telemetria obrigatória

EA de produção deve possuir observabilidade proporcional à complexidade.

No mínimo, registrar:

- INIT;
- parâmetros efetivos;
- estado do mercado;
- decisão de sinal;
- bloqueios e motivos;
- ordem enviada;
- retcode;
- abertura;
- modificação;
- fechamento;
- risco;
- lucro;
- limites diários;
- erros;
- estado do gerenciamento de posição.

Ver `docs/TELEMETRIA.md`.

## CSV

Separar:

1. CSV CORE — campos comuns a todos os sistemas;
2. CSV específico — variáveis próprias da estratégia;
3. CSV de eventos, quando a densidade do log justificar;
4. arquivo de resumo por operação/período, quando útil.

Cabeçalho deve ser estável. Mudanças incompatíveis exigem versão do schema.

Nunca registrar senhas, tokens ou credenciais.

## Painel

O painel deve ser operacional, não apenas decorativo.

**Padrão obrigatório de painel:** todo EA novo usa o Modelo 1 ou 2 (`MQL5/Include/LZ/LZPanelM1Host.mqh` / `LZPanelM2Host.mqh`), com texto em português, sem texto cortado, sem `Comment()` e sem painel próprio. Ao atualizar um EA existente, trocar só o painel, no mesmo arquivo e sem subir versão, e entregar também na pasta de dados do terminal Clear já compilado. Regras completas em `docs/PAINEL_M1_M2.md`.

Prioridades:

1. estado atual;
2. risco;
3. posição;
4. sinal;
5. motivo de bloqueio;
6. meta/perda;
7. telemetria.

O usuário deve conseguir descobrir rapidamente por que o EA está operando ou não está operando.

Ver `docs/PAINEL.md`.

## Análise de logs e CSV

Nunca interpretar um CSV apenas pela aparência.

Primeiro:

1. identificar cabeçalho e schema;
2. confirmar timezone;
3. identificar duplicatas;
4. verificar linhas incompletas;
5. contar eventos;
6. separar trades e eventos;
7. validar tipos numéricos;
8. procurar gaps;
9. depois analisar desempenho.

Ao encontrar uma anomalia, distinguir:

- bug;
- comportamento esperado;
- dado inválido;
- execução ruim;
- característica da estratégia.

## Mudança em EA existente

Antes de modificar:

1. ler o código inteiro quando necessário;
2. entender inputs;
3. entender fluxo de entrada;
4. entender gerenciamento;
5. entender telemetria;
6. identificar estado persistente;
7. identificar dependências;
8. preservar o comportamento não solicitado.

Não reescrever um EA inteiro para resolver um problema localizado.

## Presets

Preset não é código.

Quando o usuário pedir preset, modificar parâmetros e não a lógica do EA, salvo solicitação explícita.

Ao propor preset, explicar:

- objetivo;
- risco;
- condições de operação;
- trade-offs;
- parâmetros críticos.

## Naming e versões

Manter o nome definido pelo projeto.

Não renomear EA, inputs, arquivos ou magic sem necessidade.

Quando existir versão formal, atualizar de forma consistente e registrar a mudança.

## Segurança operacional

Nenhuma alteração deve:

- esconder erro de ordem;
- ignorar retcode;
- remover limite de perda sem autorização;
- desligar proteções silenciosamente;
- apagar telemetria existente;
- fazer o EA continuar operando após falha crítica sem decisão explícita.

## Validação final

Antes de declarar terminado:

- compilar;
- revisar warnings;
- executar testes disponíveis;
- conferir logs;
- verificar dependências;
- revisar inputs;
- revisar risco;
- registrar o que não pôde ser testado.

Não afirmar que compilou ou backtestou se isso não foi realmente executado.

## Documentação

Estratégias importantes devem ter documentação própria.

Mudanças arquiteturais devem atualizar os MDs correspondentes.

O documento não substitui o código, e o código não substitui o registro da hipótese.


## Otimização nativa e autonomia

Priorizar o Strategy Tester nativo MT5, com várias baterias locais consecutivas e agentes locais paralelos quando seguro. Permitir que o gráfico de passagens fique visível para consulta do usuário, sem roubar foco ou controlar a interface. A visibilidade não autoriza manter Claude/GPT/Codex ativo: supervisor local independente, sem chamadas à IA durante os testes, com prazo, checkpoints e relatório local. A autorização da plataforma permanece obrigatória por campanha. GOPT é complemento ou alternativa justificada, e a cobertura individual completa continua obrigatória. Validar o comportamento real no Windows antes de declarar implementado.


## Preflight de memória de pesquisa obrigatório

Antes de toda nova campanha, aplicar integralmente `.claude/skills/ea-optimization-lab/references/MEMORIA_DE_PESQUISA.md` (dentro da Skill, consultar references/MEMORIA_DE_PESQUISA.md). Inventariar todos os presets do EA na corretora autorizada, processar CSVs completos e logs relevantes do EA/MT5/Strategy Tester, ler pesquisas anteriores e executar primeiro o EA original com defaults verificados, sem preset ou alteração de inputs. Aproveitar histórico de positivos e negativos; deduplicar casos completos somente sob identidade verificável de ambiente, parâmetros e dados. Usar tools/research_memory.py como utilitário local de inventário e índice SQLite de resultados exatos (inventory OUTPUT.jsonl ROOTS..., store DATABASE CONTEXT.json RESULT.json EVIDENCE, lookup DATABASE CONTEXT.json). O utilitário não faz associação automática por EA, análise semântica dos logs, normalização dos inputs ou integração automática com os runners: essas etapas devem ser verificadas/implementadas antes de alegar autonomia completa. Nunca modificar fontes ou presets originais, nem consultar IA durante a execução local. Não interromper campanhas em andamento.
