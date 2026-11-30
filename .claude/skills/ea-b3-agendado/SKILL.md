---
name: ea-b3-agendado
description: Implementar, revisar e testar um EA MQL5 para ordens agendadas de futuros B3 (WIN/WDO), com horários configuráveis, bloqueio de posição, TP opcional, stop-loss desligado por padrão, meta diária e fechamento final configurável.
---

# Skill: EA B3 agendado para WIN/WDO

## Quando usar

Use esta skill sempre que o trabalho envolver construir, corrigir, revisar ou testar o EA agendado para WIN/WDO da B3.

## Leitura obrigatória

Antes de alterar código, leia `docs/B3Agendado/SPEC_EA_B3.md` e `docs/B3Agendado/PLANO_DE_TESTES.md`. O EA está em `MQL5/Experts/B3Agendado/` (README com resultados de teste). Esta skill não substitui a especificação; ela define o procedimento de trabalho.

## Procedimento

1. **Inspecionar antes de editar.** Identifique se já existe EA, `.mq5`, includes, scripts de build, configurações ou instruções. Não sobrescreva artefatos existentes sem comparar o conteúdo.
2. **Confirmar o ambiente.** Alvo é MT5/MQL5; símbolos são contratos negociáveis do broker, não necessariamente strings literais `WIN` e `WDO`. Não alegar compilação a partir de uma leitura estática.
3. **Implementar arquitetura simples e auditável.** Uma instância por gráfico/contrato; agenda configurável por strings `HH:MM`; `OnTimer` para processar agendamentos e `OnTick` para lógica de saída que depende do preço; reconciliar operações e retcodes.
4. **Preservar as regras de fechamento.** Stop-loss desligado por padrão. Se estiver desligado, enviar SL igual a zero e jamais encerrar por perda, sinal contrário, duração da posição, fim da janela de entrada, reinicialização ou regra inventada. Só usar saídas explicitamente ativadas na especificação.
5. **Preservar os horários.** WDO Sell `09:10,10:50`; WDO Buy `09:05,10:05,11:00,13:50,14:20`; WIN Buy `09:15,09:30,09:45,10:30,10:45,12:30`; WIN Sell vazio até receber novos horários.
6. **Evitar entradas duplicadas.** Controle de idempotência por data/horário/direção/símbolo/Magic; coordenar `OnTimer`, `OnTick`, reinícios e resultados ambíguos de execução. Nunca executar horário perdido de forma tardia.
7. **Validar os contratos.** Ler propriedades do símbolo para volume, tick size, point, sessões, política de preenchimento e regras de stops. Não usar o mesmo valor de tick para WIN e WDO por pressuposto.
8. **Validar cada operação.** Conferir retcodes da solicitação, confirmar posição/deal e registrar rejeições. Booleano `true` da função de negociação não é confirmação suficiente.
9. **Testar em etapas.** Revisão de código, compilação real quando disponível, Strategy Tester, testes de reinicialização e conta demo. Não declarar teste executado sem evidência.
10. **Relatar exatamente o que foi feito.** Listar arquivos criados/alterados, parâmetros, resultados observados, limitações da plataforma/corretora e pendências. Separar “implementado”, “compilado”, “testado no simulador” e “validado em demo”.

## Checklist de revisão

- [ ] `EnableStopLoss=false` por padrão e SL=0 enquanto estiver desativado.
- [ ] Nenhuma saída automática além das saídas explícitas ativadas.
- [ ] Force close 17:30 ativado por padrão, desligável por parâmetro.
- [ ] Janela de entradas 09:00 inclusiva até 17:00 exclusiva.
- [ ] Uma posição por símbolo + Magic Number; agenda coincidente é ignorada, não enfileirada.
- [ ] Horários processados uma única vez por dia, inclusive após reinício.
- [ ] TP por pontos usa preço/tick do símbolo; TP monetário usa moeda da conta.
- [ ] TP por pontos + dinheiro: primeiro atingido encerra.
- [ ] Meta diária bloqueia novas entradas e só fecha posição se opção correspondente estiver ligada.
- [ ] Fechamento verifica `ResultRetcode()` e confirma que a posição realmente foi encerrada.
- [ ] Símbolos de vencimento, nomes customizados e propriedades de volume tratados.
- [ ] Logs identificam horário, sinal, ordem, retcode, fechamento e motivo de bloqueio.
- [ ] Não há grid, martingale, trailing, break-even, entradas por indicador ou horários inventados.
- [ ] Plano de testes documentado com resultados verdadeiros, sem afirmações não verificadas.

## Condutas proibidas

- Não inventar horários de WIN venda.
- Não ativar stop-loss ou meta com valor financeiro fictício.
- Não acrescentar trailing stop, break-even, saída por sinal contrário ou saída por tempo sem pedido explícito.
- Não tratar o fim das entradas às 17:00 como ordem de fechamento.
- Não afirmar que a posição está fechada apenas porque uma função retornou `true`.
- Não afirmar compilação, backtest ou validação de corretora que não tenha sido executada.
