# Análise profunda dos CSVs — 16 a 25/11/2026

Complementa e **corrige** `ANALISE_CSV_2026-11-25.md`. B3 em R$, IC em US$. 25/11 parcial.
Cada item separa **fato** (medido), **inferência** (explicação provável) e **hipótese** (a testar).

## Como foi feito
- **B3:** 8,2 milhões de ticks gravados pelos EAs (WIN: 18, 23, 24, 25/11; WDO: 19, 23, 24, 25/11). 500 operações refeitas tick a tick. Cerca de 70 variáveis por sinal: retorno, fluxo comprador/vendedor (volume e nº de negócios), velocidade, eficiência do movimento em 1 s a 900 s, grandes lotes, posição na faixa, VWAP, abertura, spread, aceleração, horário.
- Cada variável foi testada em 4 horizontes, por hora e por dia. São 276 testes por ativo, dos quais cerca de 1 passaria por acaso com |t|>3.
- **IC:** 11.123 candles M1 gravados pelo FluxMatrix (12 a 25/11), funil de sinais, estado de risco, e eventos do EMA e do VantagePulse.

---
# PARTE 1 — B3

## 1.1 Boa parte do lucro da demo no WDO não existiria no mercado
Comparei cada saída com o livro: o preço de venda/compra chegou ao alvo enquanto a posição esteve aberta (tolerância de 1 s)?

| WDO, operações com tick | MicroMomentum | VectraB3 |
|---|--:|--:|
| Operações | 143 | 141 |
| Resultado demo | +1.125 | +800 |
| Ganho em que **o livro nunca chegou ao alvo** | 945 | 2.050 |
| … deste, nem o último negócio chegou | 320 | 570 |
| As ordens `TP_SERVIDOR` desse grupo, se o alvo só valesse com o livro chegando (limite de 10 min) | 190 | 790 |
| **Resultado estimado corrigido** | **≈ +370** | **≈ −460** |

- São só saídas por **TP no servidor**. RECOIL, TEMPO_MAX, TRAILING e TP_POINTS (feitas pelo EA) têm o livro confirmando em 100% ou quase.
- 24 fechamentos foram quase imediatos: o código já marca `TP_SERVIDOR_SUSPEITO` (menos de 300 ms). Esse rótulo pega só a ponta: a maior parte está em `TP_SERVIDOR` comum.
- Inferência: o servidor demo dispara o TP pelo último negócio (`last`) ou por cotação que o terminal não recebe. Na conta real, uma ordem limitada em que só o `last` encostou depende da fila, então parte poderia executar. A estimativa é conservadora nesse ponto.
- Efeito: **a sequência de acertos, o degrau da escada do Vectra e qualquer calibração feita sobre esses resultados estão contaminados**, inclusive o "tempo 300 s = +920" do relatório anterior, que **retiro**.
- No WIN o efeito é pequeno: R$ 83 de R$ 481 de ganho.

## 1.2 Por que o sinal do MicroMomentum não acerta
**Fato:** no mercado inteiro (44 mil amostras, não só sinais), o movimento dos últimos 1 a 3 s tende a **voltar**.

| Variável → próximos 5 s | WDO (correlação, t) | WIN (correlação, t) |
|---|--:|--:|
| Retorno 1 s | −0,057 (−6,3) | — |
| Retorno 3 s | −0,045 (−4,7) | −0,035 (−4,2) |
| Posição na faixa de 60 s (topo = 1) | — | −0,045 (−4,7) |
| Fluxo agressor 1 s | **+0,039 (+5,4)** | +0,032 (+3,0) |
| Fluxo agressor 60 s | — | −0,031 (−4,2) |

Mesmo sinal nos 4 dias em todas.
- O gatilho do EA é comprar depois de o preço subir na janela de 1 s. **O preço é a variável que volta; o fluxo é a que continua** no WDO, e o EA só usa preço.
- Porém o efeito é pequeno: nos 2% mais extremos, 0,1 a 1,0 tick, contra spread de 1 tick. Explica por que falha, mas **não vira estratégia sozinho**.

**Atraso (WIN):** 20 ms depois do sinal o preço já está 0,7 tick pior, ou seja, 3,5 dos 4 pontos que o sinal parecia ter. Latência real: mediana 79 ms, 10% acima de 1,5 s, máxima de 34 s (19/11). No fechamento, até 69 s. O WDO quase não perde com atraso (0,05 a 0,1 tick).

**Entrada limitada não resolve:** preencheria 44% a 74% no WIN com −3,9 a −4,5 ticks em 60 s (seleção adversa); no WDO, −0,03 a −1,2.

## 1.3 Variáveis que separam perda de ganho
Comparei os 15% de operações com pior excursão contra o resto.
- **Nenhuma variável separa de forma confiável.** MMB3 WDO: 1 de ~70 acima do acaso; MMB3 WIN, Vectra e IRC: zero.
- Consequência prática: **filtro de entrada não vai eliminar as perdas grandes** com as variáveis atuais.
- Único indício repetido (z entre 1,7 e 2,9 em IRC, MMB3 e Vectra no WDO): perdas aparecem quando o fluxo de 300–900 s já estava a favor da entrada, isto é, **entrar tarde num movimento de fluxo**. Fraco.

## 1.4 Dois candidatos que testei e reprovei
1. **Fluxo de 15 min ao contrário (WDO).** Parecia o melhor: correlação −0,16 em 300 s, mesmo sinal nos 4 dias, +5,5 ticks no extremo. Com limiar vindo de outros dias, sem sobreposição e pagando spread: +0,68 tick, **t = 0,6** (104 entradas). Não passa.
2. **Sinais rejeitados por `contra_tendencia_fraco`.** No WDO, sem sobreposição: −2,4, −3,0 e −2,0 ticks em 23, 24 e 25/11. **A hipótese do relatório anterior está refutada no WDO.** No WIN foram positivos nos 4 dias (+26, +22, +29, +3 ticks em 300 s), mas são 24 casos. Só vale observar.

## 1.5 Execução e saídas
- **Escorregamento é desprezível na mediana** (0 tick). O problema do WIN é a cauda: −60 a +40 pontos.
- `BLOCK_SPREAD` no WIN: 2.320 entradas e saídas do bloqueio por spread acima de 10; a maioria dura instantes.
- **Pós-saída:** depois do RECOIL no WIN o preço ainda anda mediana de +23 ticks a favor em 2 min, mas também −15 contra. Não há prova de saída cedo demais.
- **Stop do Vectra WDO (`SL_POINTS`, 19 com tick):** MFE mediana 0, isto é, **metade nunca andou a favor**; duração mediana 164 s. Em 37% o preço voltou ao zero em até 10 min. O stop está cortando mais perda verdadeira que falsa.
- **Perdedores do MMB3 WDO** (6 casos): nenhum chegou a +2 ticks; andaram contra logo e ficaram de 1 a 3,5 horas.
- **Sequência:** MMB3 no WDO, reentrada em menos de 10 s: 86 ops, −R$ 60. De 10 a 30 s: 54 ops, +R$ 550. No WIN, menos de 10 s: −R$ 159; de 10 a 30 s: +R$ 319. O mesmo sentido nos dois ativos, então é **o melhor candidato de calibração com input existente (intervalo entre entradas)**. Escolhido olhando o resultado e contaminado pelo item 1.1 no WDO.

## 1.6 EAs brigando entre si no WDO
Sobreposições com lados **opostos** no mesmo ativo:

| Par | Opostos | Mesmo lado |
|---|--:|--:|
| MicroMomentum × Vectra | 79 | 97 |
| IRC × Vectra | 59 | 42 |
| IRC × MicroMomentum | 42 | 32 |
| LuckyRoulette × MicroMomentum | 40 | 28 |
| LuckyRoulette × Vectra | 14 | 8 |

- IRC é `FADE`; MMB3 e Vectra são momento: por construção se anulam, e você paga dois spreads para ficar zerado. Em conta netting (caso da real) um EA fecharia a posição do outro.
- Quando MMB3 e Vectra sinalizam em até 5 s (36 de 135 sinais do Vectra), 29 são do mesmo lado. É a mesma aposta em dobro.

## 1.7 Defeitos encontrados
1. **LuckyRoulette fecha no prejuízo com motivo "ALVO".** 44 de 57 operações no WIN fecharam em até 2 s (−R$ 41). Exemplo: compra 166.280, alvo sorteado 147 pontos, fechou a 166.275 no mesmo segundo.
   - Causa, lida no código: `Manage()` seleciona a posição; `PlanGet()` (linha 533) grava um evento; `Event()` chama `Floating()`, que percorre todas as posições e **deixa selecionada a de outro ativo**; `SelectedPts()` (534) usa então o preço do WDO (≈5.950) contra o WIN (≈166.000) e conclui que o alvo foi batido. Só com alvo em **pontos** (em moeda o valor já foi lido antes). Em todos os 44 casos havia compra de WDO aberta. Não reproduzi em teste.
   - **O mesmo código está no LuckyRoulette_FX** (586–587). As 28 saídas "ALVO" dele devem ser revistas.
2. **Pausa do painel não chega ao EA.** 644 tentativas do MicroMomentum (361 WDO, 283 WIN) foram barradas com `LZ: pausado pelo painel` e retcode **10006**, que significa rejeição da corretora. O EA não sabe que está pausado e continua disparando. Engana qualquer contagem de rejeição.
3. `LuckyRoulette` no WDO não tem controle de exposição: 2 saídas manuais somam −R$ 2.115.
4. VantagePulse B3: 2.820 tentativas de saída recusadas com `10027` (conta trocada) e `dur_ms` negativo.

---
# PARTE 2 — IC MARKETS (XAUUSD)

## 2.1 A conta foi salva por aporte
- **Saldo 20/11, explicado:** os dois saltos (+7.497,69 entre 03:17 e 03:37, e +9.366,04 entre 04:17 e 04:27, hora do servidor) não correspondem a operações. São compatíveis com **depósitos de 7.500 e 10.000** menos a perda de 616 e custos. Confirme no histórico.
- Descontando 17.500, o trading de 20/11 foi cerca de **−US$ 737**. De 18/11 (2.670) a 25/11 (25.912), o ganho de trading é cerca de **+US$ 5.742**, dos quais +2.255 vêm de uma cesta.
- **Duas pernas do VantagePulse REC (0,96 e 0,64 lote, −2.094 e −2.624) foram fechadas sem pedido do terminal**, com o EA acusando "ordem própria ativa". É compatível com **stop out da corretora** (margem).

## 2.2 FluxMatrix: limites de risco foram abertos com a cesta perdendo
| Servidor | Volume máx. | Margem mín. | Flutuante na hora |
|---|--:|--:|--:|
| 17/11 03:05 | 0,30 | 200% | −14 |
| 20/11 03:05 | 0,30 | **0%** | ~0 (margem em 132%) |
| 20/11 13:02 | 1,00 | 0% | −1.052 |
| 23/11 13:40 | 10,00 → 0,30 → **5,20** | 0% | −788 |
| 23/11 17:19 | **50,00** | 0% | **−9.668** |

- Em 23/11 a cesta chegou a **−US$ 14.891 de flutuante**, margem em **68%** e livre em −2.926. Fechou em 24/11 com +2.255, manualmente.
- Sem a abertura do limite o EA teria parado em 0,30 lote. O resultado positivo é da decisão, não do sinal.
- `RECOVERY_BLOCKED`: 2.702 de 2.721 são `ORDER_FAILURE_COOLDOWN`.

## 2.3 Os sinais no ouro descontando a queda
O ouro caiu de ~3.890 para ~3.500: em média **−2,40 por hora**. Quase todo "acerto" de venda vem disso. Retorno em 60 min, em US$ por onça:

| Sinal | n | Bruto | **Sem a tendência** | Leitura |
|---|--:|--:|--:|---|
| Varredura de topo (SELL) | 275 | +2,21 | **−0,19** | zero |
| Varredura de fundo (BUY) | 301 | −2,28 | **+0,12** | zero |
| FluxMatrix aprovados | 130 | +2,95 | +1,86 (erro 1,26) | vem de 19 e 20/11; 16, 23 e 25/11 negativos |
| EMA cruzamento aceito | 76 | +3,35 | +2,33 (erro 2,04) | não significativo; 25/11: −12,6 |
| EMA rejeitado (`NO_TREND`) | 120 | −1,33 | −0,77 | filtro sem prejuízo visível |
| VantagePulse v1.00 | 130 | +1,09 | +0,95 (erro 1,09) | zero |
| VantagePulse REC | 258 | −1,04 | **−0,77** (erro 1,06) | zero |
| Entrada das pernas de recuperação | 149 | −1,28 | −0,39 | em 5 min: **−2,97** |

- **As varreduras do FluxMatrix, 94 de 130 vendas, não têm informação** além da direção do mercado. `EntryScore` e `Flow` também não: correlação do fluxo com o futuro de +0,01 a −0,03.
- **Cada perna nova entra com o preço ainda indo contra**: −3 US$ nos 5 min seguintes, quase 2/3 do degrau de 5 US$. Hipótese: esperar alguns minutos ou um candle a favor antes da perna pioraria menos a cesta. É calibrável e testável no tester.
- Em 2 pernas o espaço real foi de 3.476 e 2.878 pontos em vez de 500: depois de bloqueio ou parada, a recuperação retomou **muito longe** e com lote cheio.
- Score do VantagePulse: só o terço mais alto do REC (acima de 74) ficou positivo (+2,15, n=86); no v1.00 isso não se repetiu. Não usar.

## 2.4 Execução
Latência mediana de **385 ms**; preenchimento 0,07 US$ pior que a cotação, p90 0,37. Para VantagePulse isso é da ordem do spread (0,08). O terminal sugere VPS com 7,9 ms.

---
# PARTE 3 — O que calibrar, em ordem de evidência

| # | Ação | Base | Tipo |
|---|---|---|---|
| 1 | Corrigir a seleção de posição no LuckyRoulette e no FX | causa no código | defeito |
| 2 | Pausa do painel bloquear também o sinal, com retcode próprio | 644 tentativas | defeito |
| 3 | Na demo da Clear, TP por conta do EA (bid/ask), **não** do servidor | item 1.1 | medição |
| 4 | Não rodar IRC junto com MMB3/Vectra no mesmo ativo | 101 sobreposições opostas | operação |
| 5 | Travar `MaxBasketVolume` e `MinMarginLevel` do FluxMatrix com cesta aberta | item 2.2 | risco |
| 6 | Recuperação: não retomar longe do degrau; atraso/confirmação antes da perna | item 2.3 | hipótese forte |
| 7 | MMB3: intervalo mínimo entre entradas ≥ 10 s | item 1.5, 2 ativos | hipótese |
| 8 | MMB3 WIN: observar sinais contra a tendência | 24 casos | observação |

**Não adianta calibrar:** filtro de entrada do MMB3 por horário, tendência ou spread; tempo e limite no WIN; `EntryScore` e `Flow` do FluxMatrix; score do VantagePulse.

## Limites
- 3 a 4 pregões com tick por ativo na B3 e 10 dias na IC, em regime de queda. Servem para **reprovar** hipóteses; não provam vantagem.
- O WIN de 23 a 25/11 tem 68% dos sinais casados com o tick exato; o resto ficou de fora da análise por sinal.
- A taxa de preço no livro usa bid/ask recebidos pelo terminal. Cotações que o terminal não recebeu não aparecem.
- Custos B3 não constam nos CSVs (comissão zero): o resultado real seria pior.
- Não li a fundo EAs com poucas operações: AURELIS, OFI, SpikeFade, GPA, QuantumVortex, WIN_Horarios85, WIN_MicroMomento85.
