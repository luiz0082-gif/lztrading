# Relatório da rodada 3: varredura sistemática (27/11 23h a 28/11 21h10)

## Como foi testado

- **Ambiente:** cópias isoladas.
  - B3 em `C:\Clear_GOPT`.
  - Ouro em `C:\IC_QFX_Tester`.
  - A Clear e a IC do usuário não foram tocadas.
- **Ticks:** WINZ26_R, ticks reais.
  - Antes de 14/10 o contrato Z26 era fino; essas datas foram excluídas.
  - O dia 27/11 não estava na cópia, então os testes vão até 26/11.
- **Condições do tester:**
  - atraso de 100 ms;
  - custo de R$ 0,50 por contrato no ranking;
  - stop desligado (perfil do operador);
  - TP/SL virtuais no tester.
- **Método (pedido do usuário: sem sorteio):**
  1. ponto de partida = padrão do EA + presets do usuário;
  2. passada um por um: cada valor de cada configuração;
  3. combinação das melhorias, repetida até não melhorar;
  4. grade completa das configurações mais sensíveis;
  5. sorteio dirigido: todos os valores, com peso maior para os melhores;
  6. finalistas em 30 dias e fora da amostra, com relatório HTML.
- **Janelas da busca:**
  - 16–26/11;
  - 03–14/11;
  - 20–31/10;
  - 30 dias = 27/10–26/11;
  - fora da amostra = 14–24/10.
- **Checklist antes de cada EA** (`CHECKLIST_PRE_TESTE.md`):
  - auditoria de relógio do PC;
  - sanidade com a mesma configuração 2x, resultado idêntico.
  - Corrigido só nas cópias de teste: QuantumVortex (regime por GetTickCount64), MM v2.60 ouro e MM B3 v1.30 (GetTickCount64 → relógio do tick).
- **Valores:** S30/SOUT são brutos do relatório do tester; as 3 janelas são líquidas de R$ 0,50/contrato.

## Resultados (finalistas)

| EA | Melhor finalista | 30 dias | Fora da amostra | Pior dia (30d) | Observação |
|---|---|---|---|---|---|
| QuantumVortex | F2 | +R$ 1.553 | +R$ 661 | −R$ 82 | 12/21 dias negativos pequenos; padrão −R$ 2.022 |
| VectraB3 | F2 | +R$ 16.314 | +R$ 7.131 | −R$ 1.231 | escada até 10 ctr; F1 mais seguro +8.400/+4.058, pior dia −586 |
| PriceAction M1 (scalper ≥20/dia) | — | +R$ 270 a +756 | −R$ 279 a +31 | — | **reprovado**: mais operações = perda; manter os presets atuais (2/dia) |
| PriceAction M5 (alvo maior) | F8 / F4 | +R$ 616 / +737 | +R$ 241 / +118 | −R$ 220 | ~4 ops/dia, PF 2,3–3,9; pouco volume |
| PH BOT M5 (stop > 0) | F2 | +R$ 2.190 | +R$ 1.209 | −R$ 253 | padrão −R$ 1.657; ~8/21 dias negativos pequenos |
| MM B3 v1.30 normal (1 ctr) | F1 | +R$ 5.737 | +R$ 2.350 | −R$ 903 | pior operação −R$ 1.106 (presa até o fim do dia) |
| MM B3 v1.30 alavancagem (escada 1→10) | F2 | +R$ 14.476 | +R$ 6.809 | 0 dias negativos | F4/F6 também 0/29 dias negativos |
| MM B3 v1.30 REC (escada + recuperação) | F2 | **+R$ 44.065** | **+R$ 14.026** | 0 dias negativos | stop do cesto desligado; risco = dia com as 5 pernas contra |

O MM B3 v1.30 usa sempre o contrato inicial 1. Com contrato inicial maior, lucro e risco multiplicam.

### REC do v1.30 (código)

- A 1ª perna não aplica o multiplicador: a sequência fica 1→1→2→4, e não 1→2→4.
- Multiplicador fracionário é truncado (1 × 1,5 = 1).
- A perna herda o lote da escada no momento da entrada.
- O que funcionou no teste:
  - distância abrindo ×1,45 por perna;
  - até 5 pernas;
  - multiplicador de 1,25;
  - teto de 30 contratos;
  - alvo do cesto de 150 pontos;
  - stop diário de R$ 225.

## MicroMomentum v2.60 ouro (IC), por 0,01

- **Janelas:** 16–27/11, 02–13/11, 19–31/10, 01/09–17/10 e agosto.
- **Cobertura:** 778 configurações com as 5 janelas.
- **Situação:** busca interrompida às 21:10, a pedido do usuário.

| Lista | Total 5 janelas | Pior em aberto | Janelas negativas | Por janela |
|---|---|---|---|---|
| Sem travar (melhor) | +US$ 585 | −US$ 160 | 0 | +84 / +43 / +33 / +219 / +206 |
| Mais lucrativa | +US$ 1.679 | −US$ 1.268 | 1 (agosto) | +785 / +212 / +480 / +807 / −606 |
| Preset atual do usuário (meta 15, 3 posições) | −US$ 138 | −US$ 1.092 | 1 | +106 / +85 / +158 / −690 / +202 |

- As configurações mais lucrativas usam meta de 100 e 6 posições.
- Todas ficam presas em algum período.

## Presets

- **Entregues** (valores testados, magic novo, painel e CSV ligados):
  - QuantumVortex: `QV_WIN_M1_R3_GOPT1..3`;
  - VectraB3: `VB3_WIN_M1_R3_GOPT1..3`.
- **Gerados em 28/11 às 21h20** (valores testados; painel e CSV religados; TP/SL virtual e fechamento às 17:30 nos MM B3):
  - PH BOT M5: `PHBOT_WIN_M5_R3_GOPT1..3`, magic 28112821–23;
  - PriceAction M5: `PA_WIN_M5_R3_GOPT1..3`, magic 28112831–33;
  - MM B3 v1.30 normal: `MM130_WIN_NORMAL_R3_GOPT1..3`, magic 28112841–43;
  - MM B3 v1.30 escada: `MM130_WIN_ESCADA_R3_GOPT1..3`, magic 28112851–53;
  - MM B3 v1.30 REC: `MM130_WIN_REC_R3_GOPT1..3`, magic 28112861–63.
  - Arquivos da B3 na Clear (`Presets` e `Profiles\Tester`) e no projeto.
- **Ouro (só IC e projeto):**
  - `MicroMomentum_v260_IC_R3_1_sem_travar.set`, magic 28112871;
  - `MicroMomentum_v260_IC_R3_2_mais_lucrativa.set`, magic 28112872.
- Nenhum arquivo foi rodado no testador; a conferência foi feita relendo cada arquivo contra o caso testado.

## Arquivos

- `r3.log`: log de toda a fila.
- `<tag>/sweep/`: casos e notas de cada EA.
- `<tag>/single/`: relatórios HTML das finalistas e `*_resumo.txt`.
- `mm260b/`: varredura do ouro.
- Ferramentas: `sweep.py`, `run_sweep.py`, `mm260_sweep.py`, `sanity.py`.

## Continuação (28/11 21h50 → 29/11 09h25)

### QuatroVelas_FX no ouro (IC, M15, por 0,01, sem stop)

- **Configuração da busca:**
  - varredura nas janelas 16–26/11 e 02–13/11;
  - finalistas em 27/10–27/11 (30 dias) e em 01/09–17/10.
- **O que achou:** a melhor configuração **opera só venda**, ativa o trailing num take maior e não usa o filtro de topo/fundo raso.

| | 30 dias | 01/09–17/10 | Dias negativos | Pior em aberto |
|---|---|---|---|---|
| F1 | +US$ 3.357 | +US$ 1.391 | 0 / 4 de 20 | −US$ 1.700 |
| F2 | +US$ 2.419 | +US$ 1.372 | 0 / 5 de 24 | −US$ 1.700 |
| F5 | +US$ 1.195 | +US$ 731 | 0 / 2 de 25 | −US$ 604 |
| Padrão | −US$ 1.153 | −US$ 1.077 | — | −US$ 2.136 |

### WDO (WDO$N_Q, ticks reais 14/09–23/11; janelas 10–23/11, 27/10–07/11, 13–24/10; 30 dias = 23/10–24/11; fora = 14/09–10/10)

- **Escala do WDO:** ponto = 0,001; tick = 0,5 (R$ 5); R$ 10 por ponto do índice.
- **Faixas e pontos de partida:**
  - presets do WIN convertidos: QuantumFlux ×40 em pontos do símbolo; MicroMomentum ÷25 em pontos do índice;
  - o QuatroVelas HFT já tem entradas próprias para o WDO.

| EA | 30 dias | Fora da amostra | Leitura |
|---|---|---|---|
| QuantumFlux | −R$ 1.275 (melhor finalista) | +R$ 900 | não serve no WDO |
| MM v1.30 normal (1 contrato) | +R$ 2.215 a +R$ 11.000 | +R$ 205 a +R$ 980 | dia 26/10 com −R$ 4.095 (venda presa até 17:30) |
| MM v1.30 escada | +R$ 24.700 | −R$ 4.275 | uma operação de 35 contratos deu −R$ 7.875 |
| **MM v1.30 REC** | **+R$ 95.215** (0/20 dias negativos) | **+R$ 29.400** (2/18 dias negativos) | até 50 contratos; o tester não modela fila nem derrapagem em lote grande |
| QuatroVelas HFT | +R$ 17.215 | −R$ 8.170 | só venda; perde em setembro: é ajuste ao período |

### IRC_HFT (cópia "achatada": IRC_Config dentro do .mq5, OnTester do EA removido; envio de ordens ligado no teste)

| | 30 dias | Fora da amostra | Leitura |
|---|---|---|---|
| WIN (WINZ26_R) F1 | +R$ 2.124 (PF 3,5) | +R$ 994 | 24 ops/dia, 98% de acerto, pior dia −R$ 269 |
| WDO (WDO$N_Q) F4 | +R$ 1.245 (PF 14,8) | +R$ 520 (0/15 dias negativos) | ~3 ops/dia, 97–100% de acerto; pouco volume |
| WDO F3 | +R$ 1.995 | +R$ 50 | — |

- A sanidade com os valores padrão do IRC dá 0 operações, porque `InpEnableTrading=false`.
- A repetição foi conferida com as ordens ligadas, nos dois casos iguais da varredura: idêntica no WIN e no WDO.

### Presets desta continuação

Gerados em 29/11. Os valores são os testados; só painel, CSV, log e magic foram religados. Nenhum foi rodado no testador como arquivo.

- MM B3 v1.30 REC no WDO: `MM130_WDO_REC_R3_GOPT1_F1`, `GOPT2_F2`, `GOPT3_F6`, magic 29112901–03 (Clear e projeto).
- IRC_HFT_WIN: `IRC_WIN_M1_R3_GOPT1_F1`, `GOPT2_F2`, `GOPT3_F7`, magic 29112911–13 (Clear e projeto).
- IRC_HFT_WDO: `IRC_WDO_M1_R3_GOPT1_F4`, `GOPT2_F3`, `GOPT3_F2`, magic 29112921–23 (Clear e projeto).
- QuatroVelas_FX (ouro, M15): `QV4_XAUUSD_M15_R3_GOPT1_F1`, `GOPT2_F2`, `GOPT3_F5`, magic 29112931–33 (só IC e projeto).
  - **Atenção:** F1 e F2 foram testadas com spread máximo de 60 (o valor padrão sobreviveu na busca); só a F5 usa 10.
