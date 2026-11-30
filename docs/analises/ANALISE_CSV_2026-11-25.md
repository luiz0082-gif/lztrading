# Análise dos CSVs — B3 (Clear) e IC Markets, 16/11 a 25/11/2026

25/11 está **parcial** (dados até cerca de 15h). Valores da B3 em R$, da IC em US$. São operações em gráfico (não são de tester). A maior parte é demo.

## 0. O que mais pesou (antes de falar em sinal)

### B3: troca de conta demo ↔ real no mesmo terminal, com posições abertas
- O terminal Clear alternou entre demo e real várias vezes por dia.
- **9 posições demo atravessaram uma troca para a conta real e somaram −R$ 7.842 brutos.** As outras 632 posições demo pareadas com exatidão somaram −R$ 5.494.
- Em 24/11, às 09:37:51, o VantagePulse tentou sair no alvo virtual e recebeu `10027 auto trading disabled by client`. Um segundo depois o terminal passou para a conta real. A posição demo ficou sem gestão e foi fechada às 11:03 com **−R$ 1.225**.
- Também entre as órfãs de 24/11: LuckyRoulette −R$ 1.280 e −R$ 835 (esta aberta às 11:03:40 e atravessou as trocas seguintes), e duas compras de WDO (1 e 3 contratos) com −R$ 1.215 e −R$ 3.150. **Essas duas não aparecem no log de nenhum EA** (provavelmente manuais; confirmar).
- **EAs operaram na conta REAL.** O MicroMomentum_B3 fez 23 operações (−R$ 202) em 16, 18, 23 e 25/11, confirmadas pelo diário.
- O VantagePulse repetiu a saída recusada em laço: 929 vezes em 23/11 e 1.892 em 24/11, sempre `10027`.

### IC: três recuperações com lote crescente na mesma conta de ouro
| EA | Progressão | Pior observado |
|---|---|---|
| EMA Martingale | ×2 | 8 pernas, 2,55 lotes, flutuante −US$ 1.756 |
| VantagePulse REC | crescente (0,64 → 0,96 → 1,44 → 2,16) | nível 7; em 23/11, cesta de 5,04 lotes; `daily_net` mínimo −US$ 4.479 (20/11) |
| FluxMatrix PRO | recuperação em até 6 pernas | MAE registrado 9.298,7 numa cesta |

- Margem livre chegou a **−US$ 3.334** (20/11) e **−US$ 1.752** (23/11). Nível de margem mínimo registrado: 115%.
- Patrimônio mínimo: US$ 2.011 contra saldo de US$ 3.739 (20/11). Em 23/11 caiu a US$ 7.470 com saldo na casa de US$ 20–21 mil.
- **1.579 ordens recusadas por falta de margem.** EMA Martingale: lote 0,27 em 17/11 (389) e lote 2,56 em 23/11 (1.190), repetidas em rajada, sem espera entre tentativas.
- VantagePulse REC: 2.599 bloqueios `REC_BLOCK` (a maioria por margem; parte pelo crash guard).
- **Não explicado:** o saldo vai de US$ 3.455 para US$ 20.218 em 20/11, mas FluxMatrix (+551), EMA (+279) e VP REC (−1.005 bruto) não somam isso. Preciso do relatório de histórico da conta.

## 1. B3 — resultado por EA

"Acerto necessário" = acerto de equilíbrio com o ganho médio e a perda média observados. Bruto: os CSVs registram comissão zero.

| EA / ativo | Ops | Acerto | Necessário | Resultado | FL | Ganho médio | Perda média | Pior |
|---|--:|--:|--:|--:|--:|--:|--:|--:|
| MicroMomentum WDO | 168 | 92,9% | 91,8% | +735 | 1,55 | 13 | 149 | −315 |
| MicroMomentum WIN | 232 | 89,2% | 91,6% | −137 | 0,90 | 6 | 67 | −193 |
| VectraB3 WDO | 156 | 83,3% | 84,2% | +85 | 1,02 | 38 | 205 | −1.000 |
| VectraB3 WIN | 32 | 81,2% | 91,0% | −396 | 0,51 | 16 | 163 | −335 |
| IRC_HFT WDO | 41 | 85,4% | 95,1% | −500 | 0,45 | 12 | 228 | −240 |
| IRC_HFT WIN | 41 | 90,2% | 95,8% | −129 | 0,55 | 4 | 95 | −143 |
| LuckyRoulette WDO (sorteio) | 8 | 62,5% | 96,9% | −2.045 | 0,05 | 23 | 720 | −1.280 |
| LuckyRoulette WIN (sorteio) | 57 | 22,8% | 22,4% | +13 | 1,19 | 6 | 2 | −7 |
| QuatroVelas v1 + v2 | 10 | 100% | — | +96 | — | — | — | +4 (menor) |
| shodawngrid WIN | 5 | 40% | 79% | −18 | 0,18 | 2 | 7 | −10 |

**VantagePulse B3** não tem CSV de operações; calculei pelo diário: 40 posições, 78% de acerto, −R$ 1.521 (−R$ 296 sem a posição órfã de 24/11).

**Padrão comum:** ganho pequeno e frequente, perda rara e 5 a 30 vezes maior. O acerto alto vem do formato da saída e não prova que a entrada acerta.

## 2. B3 — os sinais acertam?

**Método:** retorno do preço médio (mid) a favor do sinal, medido nos ticks gravados pelos próprios EAs, independente da saída usada. Comparação com 3.000 entradas em instantes e lados sorteados.

| Sinal | n | 1 s | 5 s | 15 s | 60 s | 300 s | Spread |
|---|--:|--:|--:|--:|--:|--:|--:|
| MMB3 WIN (pts) | 322 | +3,4 | +4,0 | 0,0 | −5,3 | −16,1 | 5 |
| Sorteio WIN | 3000 | −0,5 | −1,2 | −1,8 | +0,3 | +4,8 | 5 |
| MMB3 WDO (pts) | 450 | +0,01 | +0,09 | +0,11 | +0,01 | 0,00 | 0,5 |
| VectraB3 WDO | 139 | +0,12 | +0,28 | +0,43 | +0,75 | −0,27 | 0,5 |
| Sorteio WDO | 3000 | +0,01 | +0,01 | +0,04 | +0,08 | −0,24 | 0,5 |

- **MMB3 WIN: não é assertivo o bastante.** Há uma continuação pequena de 1 a 5 s, menor que o spread, que some em 15 s e depois vira contra.
- **MMB3 WDO: igual ao sorteio.**
- **VectraB3 WDO:** o melhor dos três, mas são 3 pregões e 109 dos 139 sinais são de 23/11. É indício fraco, que em 15 s não cobre o spread.
- Na grade de alvo e stop (entrada no ask ou bid, limite de 30 min), as entradas do MMB3 deram média negativa em todas as combinações.
- **Por que não (inferência):** o gatilho exige um movimento já feito (cerca de 50 pontos em 1 s no WIN). A entrada paga o spread depois do impulso, e o que sobra de continuação não paga esse custo.
- **Por que parece que acertam:** alvo curto, sem stop. O preço volta o bastante na maioria das vezes. O LuckyRoulette_FX, com entradas sorteadas no ouro, teve 95% de acerto (seção 4).
- Filtros de tendência (`trend_er`, a favor ou neutro), horário e lado não mostraram separação estável.
- **Hipótese a testar:** no WDO, os sinais do MMB3 **rejeitados** por `contra_tendencia_fraco` (n=199) foram melhores que os aceitos: +0,63 em 60 s e +1,34 em 300 s, com 60 s positivo nos 4 dias. As janelas se sobrepõem, então o erro real é maior que o calculado. No WIN isso não se repetiu.

## 3. B3 — dá para calibrar?

Simulação sobre o caminho real de cada posição do MMB3 (`positions.csv`, 378 de 400). Só muda a saída; não simula as entradas seguintes que mudariam.

**WIN:** as variantes de tempo (15 s a 600 s) e de limite em R$ (20 a 150) ficaram **todas negativas**; o limite de R$ 300 não muda nada (−137). Algumas reduzem o rebaixamento, nenhuma cria resultado. **Calibrar a saída não resolve o WIN.**

**WDO:**
| Variante | Resultado | Pior operação | Rebaixamento |
|---|--:|--:|--:|
| Como foi | +735 | −315 | −720 |
| Tempo 15 s | −45 | −55 | −260 |
| Tempo 300 s | +920 | −135 | −295 |
| Limite R$ 60 por contrato | +610 | −70 | −185 |
| Limite R$ 150 por contrato | +870 | −160 | −355 |

- São candidatos, não conclusão: só 4 pregões, boa parte da melhora vem de 19/11, e escolhi olhando o resultado.
- Tempo curto (15–30 s) destrói o resultado.
- O stop continua desligado por padrão; o limite em dinheiro é só uma variante de teste.
- **Maior obstáculo:** em 45 sessões com operações, 27 parâmetros variaram (TP, SL, tempo máximo, recuo, trailing). A amostra mistura configurações. Para calibrar, congelar um preset por pelo menos 10 pregões.

**VectraB3 WDO:** 21 saídas `SL_POINTS` somaram −R$ 4.860; todas as outras, +R$ 4.945. Operações com menos de 30 s: +R$ 3.820; de 2 a 10 min: −R$ 2.315 (em parte é efeito da própria saída: o ganho sai rápido). A maior perda (−R$ 1.000) foi no degrau de 10 contratos. Não proponho filtro de entrada; o que falta é o A/B do gerenciamento de saída.

**IRC_HFT:** só opera `FADE`. Poucas saídas `VIRTUAL_STOP` (6, −R$ 1.193) apagam as demais. Com os custos estimados pelo próprio EA, o total vai de −R$ 629 para −R$ 699.

**QuatroVelas e shodawngrid:** amostra pequena demais.

### Indicador VectraGuard_B3 (sinais)
- **Defeito de registro:** os CSVs repetem sinais. O `WINZ26_M5` tem 9.117 linhas, 8.592 delas desde 16/11, para **37 sinais únicos**. Sem remover as repetições, qualquer estatística sai distorcida.
- Sem repetições, desde 16/11: WIN M5 +0,31 R líquido (37); WIN M1 0,00 R (132); WIN M15 +0,54 (8); WDO M1 +0,13 (104); WDO M5 +0,28 (35); WDO M15 −0,34 (7).
- Quase todos são `historico` (calculados sobre o gráfico passado). Os "ao vivo" únicos são pouquíssimos. Não serve como validação.

## 4. IC — XAUUSD e outros

**FluxMatrix PRO** — 106 cestas, 105 positivas, +US$ 3.822,52.
- **59% do resultado vem de uma cesta:** +2.254,70, 6 pernas, MAE 9.298,7, fechada manualmente (`USER_CLOSE_ALL`) em 24/11.
- 74 cestas de 1 perna somam só +292,50.
- O risco assumido naquela cesta foi cerca de 4 vezes o que ela devolveu.
- O score de entrada não separou: faixas de score maiores não renderam mais.

**EMA Martingale** (CSV desde 18/11) — 76 cestas, +US$ 1.364,29 líquidos; comissão −65,86.
- A 1ª perna isolada soma −14,20 em 76 (74% de acerto). A medida é enviesada, porque as pernas extras só existem quando a 1ª vai contra, mas não mostra vantagem no cruzamento.
- 3 cestas (7 e 8 pernas) respondem por +975 do total, com flutuante de até −1.756.

**VantagePulse REC** — pelo CSV do próprio EA (bruto / comissão): 18/11 +71 / −2; 19/11 +815 / −54; 20/11 −1.005 / −217; 23/11 +1.539 / −65; 25/11 +543 / −25. Soma bruta cerca de +1.963, líquida cerca de +1.599. Um único dia (20/11) chegou a −4.479 no `daily_net`. Houve 4 `CRASH_DETECTED` e 5 stops de servidor recusados.

**VantagePulse XAU sem recuperação** (16–18/11): bruto +433, comissão −53, acerto de 89% a 100% por dia. São 3 dias, com saídas curtas.

**LuckyRoulette_FX** (sorteio): 57 operações, **95% de acerto**, +US$ 233,63 líquidos. É o grupo de controle: acerto alto no ouro, sem stop, sai até com entrada aleatória.

**VectraGuard FX** (sem repetições, desde 16/11): XAUUSD M1 +0,04 R contra custo de 0,03 (75), ou seja, zero; XAUUSD M5 +0,05 R (45); BTCUSD −0,49 (14); XAGUSD −0,34 (14); USTEC +0,77 (14). Amostras de 14 não permitem escolher ativo.

## 5. Qualidade dos dados
- O CSV `MicroMomentum_B3_v112` duplica o CSV por sessão (152 de 154 operações). Usei só um.
- MMB3 por sessão: 282 posições conferidas com o diário, **sem nenhuma divergência**.
- 3 tickets têm uma linha provisória `DESCONHECIDO_hist_pendente` e outra corrigida. Usei a última.
- 4 linhas corrompidas no CSV de operações do v112.
- Vários `ticks.csv` do MMB3 por sessão só têm cabeçalho. Os ticks não cobrem todos os pregões; os sinais sem tick ficaram fora da seção 2.
- VantagePulse B3 não grava CSV de operações. O log de 24/11 mostra `dur_ms` negativo.
- IRC não grava o ticket da posição.
- O pareamento pelo diário é completo só em parte (na B3, 806 posições fechadas, 73 abertas ou sem par e 34 parciais). Posições com fechamento do servidor são aproximadas; nas somas de órfãs usei só fechamentos explícitos. **Na IC o pareamento não serve para totais.**
- Diário da IC em hora do computador; CSVs em hora do servidor (+5 h).
- Não analisados a fundo, por atividade mínima ou formato próprio: AURELIS, B3_OFI_HFT, SpikeFade, GPA, QuantumVortex, Meridian (0 operações no resumo), FluxMatrix_B3, EMA_Martingale_B3, WIN_Horarios85, WIN_MicroMomento85, PH BOT, MarketBehaviorAnalyzer.

## 6. O que fazer, em ordem
1. **Conta real em instalação separada do MT5.** Não trocar de conta num terminal com EAs carregados ou posições abertas. Não exige código.
2. **Saída recusada (`10027`) e falta de margem:** alerta visível e espera crescente entre tentativas (VantagePulse e EMA Martingale).
3. **IC:** decidir quantas recuperações podem dividir a conta e qual o teto de lote e de flutuante somado. Hoje nenhum EA enxerga a exposição dos outros.
4. **VectraGuard:** corrigir a repetição de sinais no CSV.
5. **VantagePulse B3:** gravar CSV de operações.
6. **Calibração:** MMB3 WDO em demo com preset congelado, comparando o atual com tempo máximo de 300 s (input já existente), por 10 pregões ou mais. No WIN, não gastar tempo com saída.
7. **Hipótese:** acompanhar em dias novos os sinais contra a tendência rejeitados no WDO, sem mudar o EA.

**Limite geral:** são de 3 a 7 pregões por EA. Nada aqui prova vantagem estatística.
