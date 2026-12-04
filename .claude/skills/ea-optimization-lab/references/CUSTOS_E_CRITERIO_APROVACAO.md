# Custos e critério de aprovação — WIN / Clear

## Regra definida pelo usuário

**Piso obrigatório de aprovação: R$ 1,50 de lucro líquido por operação completa, por contrato WIN.**

A regra é aplicada ao ciclo entrada + saída, por contrato. Se houver execução parcial, consolidar os fills que pertencem ao mesmo ciclo antes de calcular o resultado unitário.

## Cálculo

Para cada ciclo:

Lucro líquido = resultado financeiro bruto realizado - total das taxas B3 (incluindo emolumentos e registro) - corretagem efetivamente cobrada - demais custos cobrados. Slippage já refletido nos preços de execução não deve ser descontado novamente; se estimado separadamente, mostrar em coluna própria e evitar dupla contagem.

- Corretagem zero não significa custo total zero.
- Não assumir que uma taxa aproximada informada em conversa representa o custo atual, nem confundir custo por lado com custo por ciclo.
- A fonte prioritária é o extrato/nota de corretagem da conta e a tabela vigente da B3/corretora, com data e unidade documentadas.
- Quando o tester não representar um custo, adicioná-lo no pós-processamento sem alterar o relatório bruto. Identificar claramente o que foi observado e o que foi estimado.
- Se faltarem dados para calcular o líquido de forma confiável, o resultado fica pendente, nunca aprovado com base apenas no bruto.

## Aprovação

Uma configuração WIN não atende ao critério se a expectativa líquida por contrato-ciclo ficar abaixo de R$ 1,50, contando todos os ciclos inclusive perdas. Reportar separadamente a proporção de ciclos individuais que alcançam o piso; não excluir operações abaixo dele. O lucro líquido total da campanha não substitui esse requisito unitário.

Reportar pelo menos:
- quantidade de ciclos completos;
- lucro líquido por ciclo e por contrato;
- percentual de ciclos com líquido >= R$ 1,50;
- média, mediana, percentis e pior ciclo;
- custos totais e custo médio por ciclo;
- slippage e premissas de execução;
- resultado agregado e drawdown.

O piso de R$ 1,50 é um filtro mínimo definido pelo usuário, não um TP, regra de fechamento do EA, garantia de lucro ou autorização para alterar a estratégia.

## Escopo

Este valor aplica-se ao WIN na Clear, conforme a decisão registrada. Não transferir automaticamente para WDO, BIT, Forex, XAUUSD ou outros símbolos. Cada mercado precisa de custos e piso próprios.

Qualquer alteração do piso exige autorização explícita e deve ser registrada antes de iniciar nova campanha, nunca depois de observar resultados.
