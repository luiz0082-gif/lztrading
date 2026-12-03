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

- Processo não interativo, sem automação de mouse/teclado e sem manipulação de janelas.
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
