# Plano de testes — EA B3 WIN/WDO

Não considerar o EA pronto só porque o arquivo parece correto. Registrar os resultados reais dos testes no arquivo de entrega ou num relatório separado.

## A. Compilação e inicialização

1. Compilar no MetaEditor. Resultado esperado: zero erros; avisos relevantes avaliados e documentados.
2. Anexar ao gráfico WIN com vencimento válido. Confirmar perfil/símbolo identificados corretamente.
3. Anexar ao gráfico WDO com vencimento válido. Confirmar perfil/símbolo identificados corretamente.
4. Testar símbolo com nome customizado/sufixo. Se a detecção AUTO falhar, perfil explícito deve funcionar e o log deve explicar a escolha.
5. Verificar log com hora servidor, hora local e hora aplicada à agenda. Confirmar que o usuário consegue reconciliar o horário antes de operar em demo.

## B. Agenda de entradas

6. Em Strategy Tester ou ambiente de teste controlado, verificar cada ocorrência WDO Sell: 09:10 e 10:50.
7. Verificar cada ocorrência WDO Buy: 09:05, 10:05, 11:00, 13:50 e 14:20.
8. Verificar cada ocorrência WIN Buy: 09:15, 09:30, 09:45, 10:30, 10:45 e 12:30.
9. Verificar que WIN Sell não faz entrada com agenda vazia.
10. Confirmar que uma ocorrência gera no máximo uma entrada, mesmo com vários ticks naquele minuto.
11. Reiniciar/remover e anexar o EA no mesmo minuto após uma ocorrência processada. Confirmar que não há duplicidade.
12. Deixar o EA iniciar após expirar a janela de 5 segundos. Confirmar que não executa a entrada atrasada.
13. Configurar duas ocorrências muito próximas e manter posição aberta na segunda. Confirmar que a segunda é registrada como ignorada, sem fila para execução posterior.
14. Confirmar 09:00 é permitido e 17:00 é limite exclusivo para novas entradas. Horários depois de 17:00 devem ser bloqueados.
15. Tentar operar com mercado fechado, cotação antiga, margem insuficiente ou volume inválido. Confirmar bloqueio e log específico.

## C. Gestão de posição e saídas

16. Com stop-loss desativado, abrir posição em teste e inspecionar a ordem/posição: SL deve ser zero.
17. Com stop-loss desativado, deixar o preço andar contra a posição. Confirmar que EA não encerra por perda, sinal contrário ou duração.
18. Deixar TP por pontos e TP monetário desativados. Confirmar que nenhum desses gatilhos fecha a posição.
19. Ativar somente TP por pontos com valor de teste. Confirmar cálculo correto para compra (Bid) e venda (Ask), conforme tick-size do símbolo.
20. Ativar somente TP monetário. Confirmar gatilho, retcode e fechamento realmente confirmado.
21. Ativar ambos os TPs. Confirmar que o primeiro atingido encerra a posição, sem fechar duas vezes.
22. Ativar SL e definir uma distância válida em teste. Confirmar que só então o EA envia SL e que o nível respeita tick size/regras do símbolo.
23. Com `EnableForceClose=true`, simular posição aberta na aproximação de 17:30. Confirmar tentativa no horário correto, retcode verificado e bloqueio de novas entradas após o corte.
24. Com `EnableForceClose=false`, confirmar que 17:30 não gera fechamento por tempo.
25. Simular rejeição do pedido de fechamento. Confirmar que o EA não registra “fechado” falsamente e continua a tentar apenas conforme política controlada.

## D. Meta diária

26. Com meta diária desligada, confirmar que não ativa bloqueio.
27. Com meta diária ativa e modo realizado, confirmar soma apenas de operações realizadas do EA.
28. Com meta diária ativa e `DailyTargetIncludesFloating=true`, confirmar o modo realizado + flutuante conforme definido.
29. Com `ClosePositionOnDailyTarget=true`, confirmar que a posição do EA é encerrada ao atingir a meta e novas entradas ficam bloqueadas até o próximo dia.
30. Com `ClosePositionOnDailyTarget=false`, confirmar que novas entradas são bloqueadas, mas a posição existente não é encerrada pela meta.
31. Em duas instâncias WIN/WDO com mesmo Magic Number, confirmar a regra de meta combinada. Repetir com Magic Numbers diferentes para confirmar escopo separado.
32. Reiniciar o terminal após atingir a meta. Confirmar que o bloqueio permanece no mesmo dia.

## E. Persistência e erros de execução

33. Simular/reproduzir reinício antes, durante e após uma entrada. Não deve ocorrer ordem duplicada.
34. Verificar retcodes de rejeição e confirmar que o EA classifica como rejeitada, não executada.
35. Confirmar que ordens/posições manuais e de outros Magic Numbers não são fechadas nem geridas pelo EA.
36. Validar comportamento em conta netting e documentar restrições de mistura com operação manual/outro EA no mesmo símbolo.
37. Confirmar que estado persistente de um backtest não contamina um novo teste.
38. Verificar CSV/log: todos os bloqueios, entradas, retcodes, saídas e falhas têm data/hora e razão.

## F. Validação em demo antes de conta real

39. Deixar cada instância rodar em conta demo por sessões suficientes para confirmar correspondência real do horário.
40. Confirmar contrato/vencimento, lote, tick-size, valor do ponto, moeda da conta, comissão e taxas com a corretora.
41. Testar explicitamente fechamento às 17:30 numa sessão normal, mantendo MT5 conectado.
42. Validar comportamento após queda de conexão e recuperação. Não assumir que o EA pode fechar posição enquanto terminal/servidor está indisponível.

## Formato de relatório de testes

Para cada cenário, registrar: ID, ambiente (compilação/tester/demo), configuração relevante, procedimento, resultado esperado, resultado observado, evidência/log e status (`PASS`, `FAIL`, `NOT RUN`). Não marcar `PASS` sem evidência observável.
