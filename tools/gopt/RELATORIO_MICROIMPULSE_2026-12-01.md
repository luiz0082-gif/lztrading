# XAUUSD_MicroImpulse 1.00 — busca de 01/12/2026 (10:13–14:08)

Cópia isolada C:\IC_QFX_Tester, ticks reais, atraso 130 ms. Nenhum preset gerado: nada deu lucro com frequência de HFT.

## Montagem final (as anteriores foram descartadas)
- 1 hora por dia (14h–15h do servidor), em 25/11 e 18/11. Um dia inteiro com alta frequência não terminava (>12 min).
- Saídas rápidas sempre ligadas: estagnação, perda adversa máxima, exaustão e perda adaptativa. Limite diário ligado em 1.000 (em 30 ele travava todo dia).
- Corte HFT: pelo menos 500 operações por hora a partir da etapa de custo pago.
- Falhas da manhã: busca com limite diário de 30 (tudo travava), teste sem limite que não terminou, rodadas no modo 1 com poucas operações (fora do objetivo).

## Etapas
| Etapa | Casos | Resultado |
|---|---|---|
| Partida (saídas rápidas) | 9 | melhor −177 / −109 (2.501 ops) |
| Cada linha (51 linhas) | 138 de 140 | nenhuma com muitas ops deu lucro; melhor −89 / −52 (1.381 ops) |
| Custo pago (folga 8–64, trailing 5–60) | 25 | −72 / −52 (1.241 ops) |
| Lote 0,02 / 0,05 / 0,10 | 18 | prejuízo cresce junto com o lote; comissão 0,07 por 0,01 (0,08 no lote 0,01) |
| Combinações | 12 | sem melhora |
| Sorteio dirigido | 120 | melhor −0,076 por operação a cada 0,01 lote; ainda negativo |
| Conferência 12/11, 10/11, 09/10 | 6 | todas negativas nos 3 dias; −0,098 a −0,123 por op a cada 0,01 lote |
| Outros horários (3h, 8h, 10h, 12h, 16h, 18h), lote 0,01 | 24 | nenhum positivo; −0,106 a −0,140 por op |

## Leitura
- Antes da comissão, as configurações na conferência e nos horários ainda perdem 0,03 a 0,06 por operação (0,01 lote). Comissão zero não bastaria.
- Mudar parâmetros muda quantas vezes o EA opera, não o sinal do resultado por operação.
- Hipótese (não testada): a lógica de entrada por microimpulso não tem vantagem no ouro da IC. Próximo passo seria medir, nos ticks, o movimento depois de cada sinal antes de mexer no código.
- Limites: poucos dias, 1 hora por dia; não cobre todas as combinações.
