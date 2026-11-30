# Tarefa pendente: rodada 2 da busca (PH BOT, PriceAction) + MicroMomentum v2.60 ouro

Criada em 27/11/2026 às 08:30. Situação: **parada**, aguardando a Clear ser liberada para teste. O usuário opera ao vivo na Clear, então só se fecha a plataforma com autorização dele na mensagem do dia.

## Pedido do usuário

O QuantumFlux saiu desta lista em 27/11, a pedido do usuário.

- **PH BOT:** procurar uma solução. Em M1 ele não saiu do empate.
- **PriceAction M1:** ser scalper de verdade, com **pelo menos 20 operações por dia**. Se não houver melhora, não vale manter.
- **PriceAction M5:** buscar lucro maior por operação.

## O que já está pronto

Tudo fica em `tools/gopt`:

- **Ferramenta `lab.py`:** faz sorteio, janela curta, mais 2 janelas, vizinhas, finalistas em 30 dias e outubro, relatórios e presets.
  - Símbolo padrão: **WINZ26_R**. No testador da Clear, o WINZ26 e o WIN$N têm ticks gerados.
- **Ranking pelo resultado líquido.** Desconta:
  - custo de R$0,50 por contrato (ida e volta);
  - fechamentos de "end of test";
  - operações suspeitas: preço impossível acima de R$1.000 por contrato, saídas antes das 09:00 e saídas no leilão depois das 18:20.
  - Isso vem das colunas `big` e `nbig`, que o `gopt.py` grava no OnTester.
- **Atraso de execução:** 100 ms (`GOPT_DELAY`).
- **Cópias de teste recompiladas na Clear:**
  - `PHBOT\PHBOT_V_GOPT`
  - `PriceAction_B3\EA_PriceAction_B3_GOPT`
- **Fila `run_r2.py`:** roda `phb5`, `phb15`, `pam1s` e `pam5b`. Leva umas 4 a 5 horas.
  - `pam1s`: exige pelo menos 20 operações por dia (`LAB_MINOPD=20`).

## O que já rodou na rodada 2

Peneira do PH BOT na janela de 10 a 19/11. Resultados em `phb5/s1_0.csv` e `phb15/s1_0.csv`.

| Tempo gráfico | Combinações positivas | Melhores (líquido, 7 dias) | Operações suspeitas | Padrão do EA |
|---|---|---|---|---|
| M5 | 455 de 1.500 | +R$1.444 a +R$1.508, 11 a 13 operações por dia | 0 | −R$424 |
| M15 | 448 de 1.500 | +R$600 a +R$1.200, 2 a 3 operações por dia | — | +R$24 |

## Como continuar

1. Para não repetir a peneira do PH BOT, rodar `lab.pipe('phb5', 'phb5_s1.txt', 'phb5/s1_0.csv')` e o mesmo para `phb15`, com `GOPT_DELAY=100`.
2. Depois rodar `lab.full` para `pam1s` e `pam5b` com os parâmetros de `run_r2.py`, ou rodar o `run_r2.py` sem os dois `phb`.
3. Para cada finalista, conferir os relatórios em `<tag>/single/`. Procurar operações com preço impossível, como a de 26/10 a 210.000 e a de 15/10 a 231.995.
4. Gerar os presets com `lab.py presets`, usando só os valores testados.
5. Se o PH BOT em M5 for aprovado, apagar o preset antigo `PHBOT_WIN_M1_GOPT1_c1564_24.set`. Ele é marginal: −R$70 em outubro sem a operação do leilão.
6. Reabrir a Clear no fim (`python gopt.py open clear`).

## Pendente separado: MicroMomentum v2.60 no ouro (IC)

Incluído em 27/11 a pedido do usuário. **Não depende da Clear**: roda na cópia isolada `C:\IC_QFX_Tester`.

**Problema:** lucro baixo para o risco. O preset `ic_servidor` (meta 15, 3 posições) e as variações de meta e posições somaram, no máximo, **+US$ 263 em 4 meses** (01/08 a 27/11, lote 0,01; cerca de US$ 65 por mês). De vez em quando uma posição fica presa sem stop e devolve meses de lucro: −US$ 760 no fim de 17/10, em todas as variações.

**O que buscar:** atacar a posição presa, não só meta e posições.

- Entrar menos em situação de ficar preso: spread máximo de 10 a 15, contra-tendência (`InpCTImpulseMult`, `InpTrendMinER`), empilhamento (`InpStackGateMoney`, `InpStackMinGapMs`), teto de impulso.
- Saídas que o EA já tem e estão desligadas no preset: escape (`InpEscapeSec`, `InpCTEscapeSec`), tempo máximo (`InpMaxHoldSec`).
- Retestar na cópia corrigida as 10 finalistas da busca antiga. Elas perderam todas em agosto, mas rodaram com o relógio errado.

**Antes de rodar:** seguir `tools/gopt/CHECKLIST_PRE_TESTE.md`.

- Usar `MicroMomentum_v260_GOPT.mq5`, com o relógio do tick (`GX_Ms`). Recompilar pelo `gopt.py` apaga essa correção.
- Confirmar que o preset rodado 2 vezes dá resultado idêntico.
- Conferir nas 5 janelas: 16–27/11, 02–13/11, 19–31/10, 01/09–17/10 e agosto. Só aprovar o que não perder em agosto.

**Já existe:** script `tools/gopt/mm260_search.py`, resultados em `tools/gopt/mm260/` e 5 presets de teste para a demo de segunda (`MicroMomentum_v260_IC_teste_1..5`, magic 1061 a 1065).

## Contexto

Os resultados da noite e os artefatos dos ticks estão na memória `project-busca-4eas-2711`.
