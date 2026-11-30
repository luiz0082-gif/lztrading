# MicroMomentum v2.92 — teste de 01/04 a 24/08/2026 (XAUUSD)

Data do relatório: 2026-11-02. Análise somente de leitura dos CSVs do tester; nenhum código foi alterado.

## 1. Identificação da rodada

| Item | Valor |
|---|---|
| EA | MicroMomentum v2.92 (magic 2921), pasta `MicroMomentum_V292\XAUUSD_2921` |
| Terminal | IC Markets demo (`010E047102812FC0C18890992854220E`) |
| Símbolo / TF | XAUUSD, M1; ponto 0,01; contrato 100 |
| Período | 01/04/2026 a 24/08/2026 (parada manual pelo usuário), 106 dias de telemetria |
| Depósito inicial | US$ 106.000 (primeiro registro de `account.csv`), alavancagem 1:500 |
| Timezone | hora do servidor (tabelas por hora usam a hora do servidor) |
| Modelagem / spread / comissão | **não conferidos nesta análise** (registrar na próxima rodada) |
| Hash do código | não registrado |

Parâmetros relevantes (de `params.csv`): escada 0,01–0,05 lot (5 níveis), recovery 4 pernas a 120 pts, TP do cesto 45 pts, TP da posição 80 pts, `InpMaxOpenPositions=2`, `InpEscapeSec=8`, Master 2 tentativas (gatilhos tendência/pontos 2800/tempo 30 min, M15, teto 1,5×, total 10 lot), Master pendente ligado (`mp_near 500`, `mp_step 800`, `mp_max_extra 3200`, `mp_max_wait 120`, zona de armar 800, guarda de velocidade 500 pts/3 s, recálculo 5 s), SL da posição e SL do cesto **desligados**, janela de encerramento 22:30–01:00, sessão 1–23 h.

## 2. Resultado

- 41.535 operações, 17.433 cestos (união de posições sobrepostas; confere com os 17.433 `REC_BASKET_END`).
- Saldo de US$ 106.000 para US$ 146.084,67: **+US$ 40.087 realizado**.
- **Um cesto SELL ficou aberto de 05/08 03:22 até o corte**: 8 posições, 0,67 lot, preço médio 4261,02, float −US$ 25.412 (pior −US$ 26.188 em 24/08 09:18). Patrimônio no corte US$ 120.672, ou seja, **+US$ 14.672 sobre o depósito**.
- Depois de 05/08 o EA praticamente não operou: o saldo ficou congelado em 146.084,67 de 10/08 em diante.
- Realizado por mês (por mês de abertura do cesto): abr US$ 15.132; mai US$ 10.002; jun US$ 7.141; jul US$ 6.974; ago US$ 838.
- Margem não foi o risco: nível de margem ~21.000% no corte. O risco é de patrimônio (cada US$ 1 no ouro = US$ 67 sobre 0,67 lot).

## 3. Ranking por hora de abertura do cesto (hora do servidor)

Net = soma realizada dos cestos abertos na hora. "Cauda" = soma do pior float dos cestos que passaram de −US$ 3.000.

| Hora | Cestos | Net (US$) | Por cesto | Cauda (US$) |
|---|---:|---:|---:|---:|
| 16h | 1.144 | 3.412 | 2,98 | −9.701 |
| 02h | 767 | 2.217 | 2,89 | −9.559 |
| 17h | 1.275 | 3.496 | 2,74 | 0 |
| 15h | 985 | 2.582 | 2,62 | −46.241 |
| 10h | 669 | 1.729 | 2,59 | −19.684 |
| 21h | 683 | 1.712 | 2,51 | −10.072 |
| 04h | 1.265 | 3.169 | 2,50 | −8.872 |
| 01h | 1.058 | 2.634 | 2,49 | 0 |
| 14h | 630 | 1.530 | 2,43 | 0 |
| 03h | 1.108 | 2.631 | 2,37 | −28.203 (−53.600 com o cesto preso) |
| 18h | 839 | 1.948 | 2,32 | 0 |
| 05h | 833 | 1.787 | 2,15 | 0 |
| 08h | 684 | 1.465 | 2,14 | 0 |
| 19h | 631 | 1.262 | 2,00 | 0 |
| 13h | 595 | 1.166 | 1,96 | 0 |
| 09h | 959 | 1.775 | 1,85 | 0 |
| 06h | 623 | 1.153 | 1,85 | 0 |
| 12h | 542 | 978 | 1,80 | 0 |
| 20h | 787 | 1.376 | 1,75 | 0 |
| 11h | 652 | 1.019 | 1,56 | −3.601 |
| 07h | 401 | 614 | 1,53 | −3.269 |
| 22h | 303 | 432 | 1,43 | 0 |

Leitura: o ganho por cesto varia pouco (US$ 1,43 a 2,98) e o horário não separa os cestos perigosos. Os 17 cestos fundos (16 fechados mais o preso) começam em 02h, 03h, 04h, 07h, 10h, 11h, 15h, 16h e 21h. Hora 03h com o cesto preso passa de +US$ 2.631 para cerca de −US$ 22.800.

## 4. Cestos fundos (float pior que −US$ 3.000)

Excursão contra (MAE) = distância da primeira entrada ao extremo adverso do preço durante o cesto. O float vem de amostras de `account.csv` e pode subestimar o pior real.

| Início | Dir. | MAE (pts) | Dias aberto | Pior float (US$) |
|---|---|---:|---:|---:|
| 02/04 16:45 | SELL | 9.848 | 0,1 | −4.954 |
| 09/04 10:51 | SELL | 8.815 | 0,6 | −4.980 |
| 13/04 03:45 | SELL | 20.973 | 8,6 | −10.567 |
| 28/04 04:45 | BUY | 17.738 | 2,3 | −5.680 |
| 06/05 02:03 | SELL | 19.535 | 1,7 | −9.559 |
| 12/05 07:21 | BUY | 9.134 | 0,6 | −3.269 |
| 15/05 03:15 | BUY | 20.464 | 5,6 | −10.828 |
| 28/05 15:24 | SELL | 21.505 | 4,0 | −24.249 |
| 05/06 15:50 | BUY | 41.662 | 10,0 | −21.993 |
| 17/06 21:53 | BUY | 9.920 | 0,1 | −6.509 |
| 18/06 16:55 | BUY | 13.957 | 3,5 | −4.747 |
| 23/06 04:10 | BUY | 9.674 | 0,5 | −3.192 |
| 23/06 21:01 | BUY | 6.242 | 0,3 | −3.563 |
| 24/06 11:46 | BUY | 12.159 | 1,2 | −3.601 |
| 01/07 10:33 | SELL | 24.214 | 7,3 | −14.704 |
| 21/07 03:08 | SELL | 16.099 | 2,5 | −6.808 |
| **05/08 03:22** | **SELL** | **58.478** | **aberto** | **−26.188** |

Os 16 primeiros fecharam no lucro quando o preço voltou à média. O de 05/08 teve MAE 1,4× o pior anterior e 3,6× a mediana (16.099 pts).

## 5. O cesto preso de 05/08

1. 03:22–03:34: 6 vendas (0,01–0,02 lot) entre 4075 e 4081; recovery em 4/4 pernas. Preço médio 4077,89 com 0,11 lot.
2. Rali contínuo do ouro de 4070 a 4250 em ~18 h, sem recuo relevante (~17.500 pts contra a média).
3. Master pendente colocada às 04:49 em 4102,74 (lote 0,16; ideal 2,49) foi afastada duas vezes por tendência contra forte e cancelada às 05:30 (preço a 1.602 pts, fora da zona de armar).
4. 08:00: `MP_PASSED` (o preço passou o ponto programado). A pendente só entra se o preço voltar; ele não voltou. O cesto ficou ~14 h sem Master.
5. 22:30:17 (início da janela de encerramento): com a pendente desligada, o Master antigo disparou **a mercado** em 4253,34 (0,16 lot; ideal 18,27), no topo do movimento.
6. 07/08 12:43: Master 2/2 pendente preenchido a 4314,45 (0,40 lot; ideal 33,80). O EA ficou sem recursos; o preço seguiu até 4660.
7. Para fechar, o preço precisa cair de ~4639 para 4260,57 (~3.800 pts, −8%).

## 6. Achados sobre o comportamento do EA

- O Master é sempre limitado pelo teto (ideal 2,5 a 34 lot contra 0,16 a 0,40 usado): em cesto fundo só soma exposição e não muda o desfecho. A decisão sobre não abrir o Master quando o ideal for muito maior que o teto **continua pendente**.
- Pendente passada fica sem Master em tendência forte (buraco de desenho da v2.90–v2.96).
- O Master a mercado dentro da janela de encerramento contradiz a intenção da pendente (falha de desenho a decidir).
- Não há saída por regra para o cesto contra a tendência; fechar no prejuízo está fora por decisão do usuário. Hedge (v2.93+) existe, mas não está validado no tester.

## 7. Limitações

- Rodada única, sem fora da amostra: nenhum filtro de hora deve ser derivado só destes 17 cestos fundos (risco de overfitting).
- O float mínimo é amostrado; modelagem, spread e comissão do tester não foram conferidos; hash do código não registrado.
- A rodada parou em 24/08: não se sabe se o cesto de 05/08 fecharia depois.
- Os CSVs brutos do tester (75 GB) **já não existem** na pasta do tester no momento deste relatório; o que resta é este relatório e o extrato `MICROMOMENTUM-V292-ABR-AGO-2026-CESTOS.csv` (17.433 cestos: início, fim, duração, net, posições, lote máximo, pior float amostrado). O float por tick não pode ser recalculado.

## 8. Próximo passo registrado

Comparar a v2.96 com os mesmos parâmetros usando o preset `MicroMomentum_v296_XAUUSD_COMPARA_v292.set` (v296 + valores da rodada v292: escada 5 níveis, `MaxOpenPositions=2`, `EscapeSec=8`, MP near 500/step 800/extra 3200/wait 120). Janelas sugeridas: 28/05–15/06, 01/07–10/07 e 03/08–24/08; a rodada completa é a única comparação definitiva. Métricas a comparar: realizado, pior float, MAE, entradas do Master e do Master 3, tempo de cesto aberto.
