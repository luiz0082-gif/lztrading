# Execução autônoma de testes MT5 em segundo plano

## Objetivo

Executar campanhas locais de compilação e Strategy Tester sem capturar o controle da estação do usuário e sem depender de uma sessão de GPT/Claude aberta. O runner local deve continuar após o encerramento da conversa, salvar o estado e produzir artefatos consultáveis.

## Arquitetura alvo

1. **Orquestrador local:** recebe campanha aprovada, janela de execução, orçamento de recursos e caminho do projeto.
2. **Validador/preflight:** verifica caminhos reais, hashes, permissões, build MT5, disponibilidade dos dados e isolamento da instância.
3. **Fila persistente:** mantém manifesto de jobs, dependências, prioridade, estado e tentativas.
4. **Worker MT5 isolado:** executa compilação/tester em instância dedicada, sem reutilizar o terminal operacional.
5. **Processador determinístico:** agrega relatórios/CSV, calcula métricas e reconcilia custos.
6. **Armazenamento de resultados:** preserva logs brutos, checkpoints, métricas e relatório final.
7. **Interface de consulta:** permite verificar status e abrir relatório sem exigir que o GPT tenha ficado ativo durante a execução.

## Regras de execução

- Supervisor não interativo; janela do Strategy Tester autorizado pode permanecer visível, sem automação de mouse/teclado nem manipulação das janelas do usuário.
- Não roubar foco, maximizar, minimizar, mover ou fechar janelas.
- Usar terminal e data folder exclusivos para testes. Nunca executar em terminal usado para operação real.
- Não compartilhar cache, arquivos temporários ou agentes do Strategy Tester entre workers concorrentes.
- Concorrência sequencial por padrão. Só paralelizar após teste comprovado de isolamento.
- Aplicar limites configuráveis de CPU, memória, disco e duração.
- Respeitar estritamente a janela autorizada pelo usuário.
- Cancelamento cooperativo, timeout, encerramento seguro e detecção de processos órfãos.
- Persistir estado antes/depois de cada job; checkpoint deve ser gravado de forma atômica.
- Na retomada, validar hashes e artefatos existentes; não repetir jobs concluídos sem autorização.
- Relatórios brutos são imutáveis. Processamento deve usar cópias.
- Nenhuma conexão com conta real, envio de ordens reais, edição do EA ou publicação automática.

## Independência de GPT/Claude

Durante a campanha, o runner não chama modelos de linguagem, APIs de IA ou ferramentas de chat para executar a fila, calcular métricas, monitorar jobs ou decidir o próximo teste. Essas tarefas são locais e determinísticas. Portanto, a execução local não consome créditos de uso do GPT.

A análise assistida pelo Claude/GPT ocorre depois, quando o usuário solicita e fornece/acessa os resultados. Confirmar PID e identidade do supervisor e worker, lock por campanha, logs, checkpoint e destino de report.md antes de encerrar a atividade do agente. Não consultar progresso repetidamente. Usar os executáveis MT5/MetaEditor existentes autorizados, sem exigir novo aplicativo. Auditar tools/gopt antes de reutilizar, inclusive deadline por lote, retomada e processos órfãos. Nenhum runner pode retomar após o prazo autorizado. Não presumir que uma conversa ficará aguardando em segundo plano nem que o ChatGPT notificará espontaneamente ao término. Notificação proativa requer serviço/automação externa configurada.

## Estados obrigatórios

- QUEUED
- PREFLIGHT
- RUNNING
- CHECKPOINTED
- COMPLETED
- PARTIAL
- FAILED
- CANCELLED
- BLOCKED_BY_UI_INTERFERENCE
- BLOCKED_BY_ISOLATION
- BLOCKED_BY_TIME_WINDOW

Cada execução deve registrar run_id, job_id, PID, comando/configuração, diretório de dados, hash do EA/preset, início/fim, duração, exit code, logs, arquivos gerados e estado.

## Estrutura de saída sugerida

Cada campanha deve criar diretório exclusivo, por exemplo:

- campaign.json
- queue.json
- status.json
- checkpoints/
- logs/
- raw/
- processed/
- report.md

Não gravar grandes históricos, caches ou logs de alta frequência em pasta sincronizada pelo OneDrive sem decisão explícita. Preferir diretório local dedicado, fora da sincronização, depois de confirmar o caminho real.

## Critérios de aceite antes de considerar implementado

- [ ] Descoberta dos caminhos reais do terminal, MetaEditor e data folders.
- [ ] Instância de teste isolada comprovada, sem conta real e sem interferência no terminal operacional.
- [ ] Execução por CLI/processo não interativo demonstrada na build MT5 instalada.
- [ ] Teste comprova que a janela ativa permanece sob controle do usuário.
- [ ] Runner persiste fila e checkpoints e retoma sem duplicar jobs concluídos.
- [ ] Logs, PID, exit code e relatórios são preservados.
- [ ] Cancelamento e timeout não deixam processos órfãos.
- [ ] Limites de recursos e janela de execução são respeitados.
- [ ] Processamento de resultados funciona sem chamadas de IA.
- [ ] Teste de falha/retomada concluído e documentado.

## Estado atual

Esta documentação define o comportamento exigido. Ela **não comprova que o runner já foi implementado**. O README e o PLANS devem continuar marcando a automação como pendente até que os critérios acima tenham evidência local. A build e o comportamento do MT5 instalado ainda precisam ser verificados no computador do usuário.


## Autorização de plataforma: perguntar antes de cada campanha

Não selecionar nem iniciar plataforma automaticamente. Antes de cada campanha, solicitar confirmação explícita do usuário para a instalação/corretora exata.

Mapeamento sugerido na pergunta (não é autorização):
- B3: Clear MT5.
- Forex: IC Markets MT5.

A confirmação é válida somente para a campanha identificada. Não reutilizar autorização de campanha anterior nem inferir autorização porque um terminal está aberto ou conectado.

Registrar mercado, ativo, corretora, servidor, instalação, conta/modo de teste, diretório de dados, símbolos, janela autorizada e limites de recursos. Para B3, confirmar separadamente quais séries serão usadas: símbolo customizado com histórico real (padrão principal), símbolo da corretora e/ou contínuo.

Pode-se usar a instalação autorizada como fonte de especificações, histórico e servidor, mas o Strategy Tester deve executar em instância isolada com diretório de dados próprio. Nunca executar o tester no terminal que o usuário está utilizando para operar. Se isolamento não puder ser comprovado, não executar e pedir orientação; não trocar de corretora por conta própria.

Autorização de plataforma não autoriza ordens reais nem alterações em posições/configurações operacionais. Todos os jobs são testes históricos/simulados.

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
