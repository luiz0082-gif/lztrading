# Protocolo de cobertura exaustiva de parâmetros

## Objetivo

Impedir que uma campanha seja apresentada como otimização completa quando apenas uma seleção pequena de inputs foi variada. O laboratório deve descobrir, inventariar, testar e contabilizar o espaço de parâmetros operacionais expostos pelo EA, dentro da janela autorizada.

Este protocolo complementa a seção 4 da Skill `ea-optimization-lab`. Em caso de conflito, prevalecem as restrições de segurança, a janela autorizada e os parâmetros explicitamente fixados pelo usuário.

## 1. Descoberta de todos os menus e inputs

Inspecionar o código-fonte em modo somente leitura e construir um inventário de **todos** os inputs externos, incluindo grupos/menus, enums, booleanos, números, horários, sessões, modos, filtros, gestão de posição, execução e risco.

Para cada input registrar:
- nome técnico exatamente como declarado;
- rótulo/comentário e grupo/menu;
- tipo e unidade;
- valor padrão;
- limites válidos e restrições;
- dependências/condições de ativação;
- se altera comportamento operacional ou apenas apresentação;
- se é testável no Strategy Tester;
- classificação: variável, fixado pelo usuário/especificação, condicional, não testável ou exclusivamente visual.

Não omitir inputs porque parecem secundários. Não tratar opções visuais como variáveis de estratégia: cores, fontes, dimensões, posição de painel, ícones e decoração podem ser inventariados, mas ficam fora da otimização de desempenho, salvo pedido explícito.

## 2. Teste de cada opção individual

Antes das combinações:

- **Booleanos:** testar `false` e `true` para cada input elegível, individualmente, mantendo os demais no baseline.
- **Enums/listas/modos:** testar cada opção válida, uma por vez. Não testar apenas a opção padrão ou as mais promissoras.
- **Números inteiros:** definir faixa válida e passo. Quando a faixa for pequena, testar todos os valores. Quando extensa, usar grade coarse-to-fine documentada e não declarar exaustividade.
- **Números reais:** definir mínimo, máximo, incremento e precisão compatíveis com a unidade e com o significado do parâmetro. Evitar valores sem sentido ou fora das restrições.
- **Horários e sessões:** cobrir opções e limites válidos, respeitando calendário e horário de negociação.
- **Inputs condicionais:** testar as opções dependentes quando o recurso pai estiver ligado; registrar que ficam inativos quando o pai estiver desligado.
- **Inputs fixados pelo usuário/especificação:** não variar na matriz principal. Podem ser avaliados em cenário separado somente com autorização explícita.
- **Inputs sem controle pelo tester:** marcar como não testáveis nessa infraestrutura e explicar o método alternativo necessário.

O teste individual deve alterar apenas o input sob avaliação em relação ao baseline. Se for necessário alterar outros inputs para ativar uma função, registrar como teste condicional separado.

## 3. Combinações e interação entre variáveis

Após a varredura individual:

1. Ranquear valores e opções por métricas previamente definidas, sem escolher apenas pelo lucro bruto.
2. Combinar valores promissores de menus diferentes.
3. Testar interações entre parâmetros que isoladamente apresentaram efeito, além de parâmetros com dependência lógica.
4. Priorizar combinações fatoriais completas quando o espaço for executável dentro do orçamento de tempo.
5. Quando inviável, usar desenho pairwise/fatorial fracionário ou busca sistemática coarse-to-fine, documentando a cobertura e as interações não testadas.
6. Não substituir a busca sistemática por sorteio aleatório. Amostragem aleatória/seeded pode complementar exploração, sempre com seed, universo e cobertura registrados.
7. Refinar regiões promissoras e testar vizinhanças para medir estabilidade, evitando eleger um pico isolado.

Não é obrigatório executar o produto cartesiano integral de todos os inputs quando isso ultrapassar o orçamento autorizado ou gerar cenários logicamente inválidos. É obrigatório calcular e reportar o tamanho do espaço teórico, o número efetivamente executado, a cobertura, o método de redução e as lacunas.

## 4. Controle de explosão combinatória e janela de execução

Antes de executar, gerar:
- total de inputs elegíveis;
- quantidade de valores/opções por input;
- total estimado de testes individuais;
- tamanho teórico das grades combinadas;
- estimativa de duração baseada em benchmark real;
- plano de prioridade e reserva para finalistas/relatório.

A janela de execução definida pelo usuário é o limite absoluto. Dentro dela, maximizar o número de testes válidos sem comprometer integridade, isolamento, checkpoints e relatório. Não reduzir silenciosamente a cobertura para caber: registrar o que foi priorizado e o que ficou pendente.

Se a janela for curta, executar primeiro baseline e cobertura individual ampla; depois combinações de maior valor informativo; em seguida refinamento e finalistas conforme o tempo restante. A etapa de 30 dias para finalistas e o OOS permanecem requisitos separados e não podem ser simulados por um teste curto.

## 5. Regras de validade e comparabilidade

- Uma variável por teste na fase individual; todos os outros inputs elegíveis permanecem no baseline.
- Manter símbolo, período histórico, timeframe, dados, custos, modelo de ticks, spread e premissas constantes dentro de uma comparação.
- Rejeitar ou classificar separadamente combinações inválidas, impossíveis ou redundantes.
- Detectar inputs duplicados, sem efeito observável, condicionais, ignorados ou que não chegam à lógica de execução, sem concluir que há bug sem evidência.
- Não modificar código para expor inputs ocultos. Registrar como limitação e sugerir uma alteração separada.
- Preservar cada preset e resultado com ID único e hash.

## 6. Evidências e arquivos obrigatórios

A campanha deve produzir/atualizar:

- `parameter_inventory.csv`: todos os inputs, menus, tipos, opções, faixas, passos, dependências e classificação;
- `individual_coverage.csv`: cada input/valor/opção, preset, resultado, estado e motivo de não execução;
- `combination_plan.csv`: combinações planejadas, método, número de fatores, valores e prioridade;
- `coverage_summary.json`: universo teórico, testes planejados/executados/falhos/pendentes, percentuais por etapa e lacunas;
- `results.csv`: resultados com parâmetros completos;
- `report.md`: metodologia, cobertura, limitações, ranking e diagnóstico.

Cada item deve ter estado explícito: `PLANNED`, `RUNNING`, `COMPLETED`, `FAILED`, `SKIPPED`, `BLOCKED` ou `PENDING`.

## 7. Linguagem obrigatória no relatório

Usar uma destas classificações:

- **COBERTURA EXAUSTIVA DO INPUT:** todas as opções/valores do universo definido foram testados individualmente.
- **COBERTURA AMOSTRADA:** uma grade representativa foi executada; informar faixa, passo e valores omitidos.
- **COMBINAÇÃO PARCIAL:** parte das combinações foi executada; informar o desenho e as interações ausentes.
- **COBERTURA NÃO CONCLUÍDA:** a janela/infraestrutura impediu concluir uma ou mais etapas.

Nunca escrever “testamos todas as configurações do EA” se apenas algumas grades ou variáveis selecionadas foram testadas. Distinguir sempre cobertura individual, cobertura combinatória e validação das finalistas.

## 8. Seleção e finalistas

As finalistas devem vir de regiões promissoras e diversificadas, não apenas dos maiores resultados isolados. Preservar as regras da Skill para testes históricos de 30 dias, validação OOS independente, métricas de risco e piso líquido de WIN/Clear. A cobertura de inputs não substitui robustez nem validação fora da amostra.
