# LuckyRoulette v1.00 (B3: WIN/WDO)

EA de impulso: gira uma roleta e abre ordem por sorteio. Compilado; **sem teste no tester nem em demo**.

**Tese:** nenhuma. É entrada aleatória, portanto sem vantagem esperada; depois de spread e custos o esperado é negativo. Serve como experimento e como placebo para comparar com outros EAs.
Falsificação: só haveria indício de vantagem se, com muitas sementes (`InpSeed`), a maioria ficasse positiva após custos, fora da amostra.

## Como funciona
- A cada 5–20 s (sorteado) há um giro; 40% de chance de entrar.
- Humor: IMPULSIVO 35% (cara ou coroa), ONDA 45% (a favor da vela ativa), TEIMOSO 20% (contra a vela ativa).
- Alvo sorteado por posição: R$ 8 a 30 por contrato, bruto, medido por bid/ask. Persistido por ticket (recarga não zera).
- EMBOLSO (ligado): com R$ 5 ou mais de lucro por contrato, 10% de chance por giro de fechar no lucro.
- TRAVA (ligada): arma com R$ 10 por contrato; fecha se devolver 40% do pico, nunca com menos de R$ 4 no momento da decisão.
- TEMPO_LUCRO (ligado): R$ 5 ou mais por 45 s seguidos, sem ter armado a trava, fecha no lucro.
- Unidade: `InpTargetUnit` (alvo) e `InpProfitUnit` (embolso, trava, tempo no lucro) escolhem moeda por contrato (padrão) ou pontos de preço; cada unidade tem campos próprios (`...Pts`).
- Fecha tudo às 17:30 (hora do servidor).

## Padrões
| Item | Padrão |
|---|---|
| Posições simultâneas | 1 (mais de 1 só em conta hedging; em netting fica em 1) |
| Lote | 1 a 1 contrato |
| Stop Loss | **desligado** (virtual, R$ 60/contrato se ligado) |
| Mudar de ideia / tempo máximo (fecham no prejuízo) | desligados |
| Perda diária | ligada, R$ 150 (realizado + flutuante): **bloqueia entradas, não fecha a posição aberta** |
| Fechar ao bater a perda diária | desligado |
| Pausa por perdas | 4 seguidas = 30 min |
| Operações por dia | 60 |

## Risco real sem SL
Uma posição perdedora fica aberta até o alvo ou até 17:30, e a perda pode passar muito dos R$ 150. Alvos e stop são virtuais: terminal/VPS desconectado = sem alvo, sem stop e sem fechamento às 17:30. Há risco de gap e de margem. Muitas vitórias pequenas e poucas perdas grandes é o perfil esperado: acerto alto não significa lucro.

A pausa do painel bloqueia só novas entradas. FECHAR TUDO fecha e pausa. Em conta netting o EA não entra se houver posição manual ou de outro EA no ativo.

## CSV
`MQL5/Files/LZ/LuckyRoulette/` em `events`, `trades` e `decisions` (cada giro, inclusive os bloqueados). Schema `LR1`, separador `;`, hora do servidor. A semente usada fica registrada.
