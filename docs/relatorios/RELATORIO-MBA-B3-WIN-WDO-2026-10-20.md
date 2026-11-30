# Relatório MBA_B3 — WIN e WDO: padrões por horário, por pontos e intraday (24/01/2024 a 19/10/2026)

Autoria: análise automatizada (scripts `tools/mba/mba_b3_*.py`, todos reproduzíveis). Dados: coletor MBA_B3 B3-1.00 na Clear (XP Investimentos). Gerado em 20/10/2026.

> **Leia isto primeiro.** Nenhum padrão resistiu ao conjunto de controles (descoberta × validação cronológicas, FDR, placebo). Os achados confiáveis são de **atividade e volatilidade**, não de direção. O texto separa **fatos** (números auditáveis), **inferências** (procedimentos estatísticos declarados) e **hipóteses** (explicações ainda sem teste).

## 1. Resumo executivo

**Fatos**

1. **Cobertura:** WIN$N e WDO$N em M1, 24/01/2024 → 19/10/2026; 673 e 676 dias utilizáveis (11 e 8 dias excluídos por abertura tardia ou buraco de dados). Sessão regular real: **09:00 até 18:24 (WIN) e 18:29 (WDO)**, e não 18:00. Preços reais da série contínua “por liquidez, sem ajuste”.
2. **Varredura exaustiva sem padrão confirmado:** cerca de **78 mil** hipóteses testadas (horário exato, janelas de 15 e 30 min no relógio de Brasília e no de Nova York, alvos, horizontes, famílias estruturais, calendário, notícias, sequências, lead-lag, fluxo). **Faixa A (confirmada, FDR + validação): 0.** Faixa B (exploratória): 0. O placebo (embaralhar horários dentro do dia ou datas) produz em média 0,0–0,1 aprovados, ou seja, o procedimento não está inventando padrões.
3. **Poder do teste (controle positivo):** injetando um efeito artificial, a Faixa A só confirma efeitos de ≥0,3 desvio-padrão por operação (≈35–55 pts no WIN e ≈1,3–2,0 pts no WDO, por operação de 15 min) e a Faixa B ≥0,15–0,2 dp (≈23–36 pts no WIN, ≈0,6–1,3 pt no WDO). **Efeitos líquidos menores que isso podem existir e não seriam detectados com 2,7 anos de dados.**
4. **O que é estável e útil (não direcional):** o perfil intradia de atividade é praticamente idêntico entre descoberta e validação (correlação 0,99); 10:00–11:00 é a janela mais ativa e 13:00–17:00 a mais parada; a volatilidade agrupa (correlação de postos 0,5 com a média dos 5 pregões anteriores); FOMC move 2,7–3,6× o normal em 15 min, Payroll e CPI 1,9–2,9×; WIN e WDO têm correlação contemporânea de −0,44 a −0,48.
5. **“Pegar pontos” sem stop não é lucrativo:** a taxa de alcance é alta (ex.: COMPRA de 200 pts em 60 min a partir das 09:30: 72%), mas os dias sem alvo perdem muito mais do que o alvo ganha. Contra um placebo de mercado sem estrutura, o resultado do WIN é só ligeiramente melhor para COMPRA (deriva de alta de ~60% no período) e igual para VENDA; no WDO é igual ao placebo. Nas janelas de espera sem stop analisadas (alvos 200 e 500 pts, 1 e 5 pregões) o pior resultado foi de **−R$ 4.720 por contrato de WIN** e a pior excursão contra a posição chegou a 28.345 pontos (R$ 5.669).
**Candidatos fracos (hipóteses, não regras)**

- **WIN — a direção dos primeiros 5–15 min tende a se manter até 17:55:** +176 pts líquidos/dia (≈ R$ 35/contrato/dia), t=3,3 no período todo, IC95% bootstrap por semana [68; 287] pts, mas só 53–55% de acerto, desvio diário de 1.342 pts e **não confirmado** (q=0,31 após FDR sobre 476 hipóteses; 2024 ≈ 0; WDO sem efeito; N=30 sem efeito). Mais forte nos meses sem horário de verão dos EUA.
- **WDO — COMPRA no fim da tarde (entrada 14:15–15:59, alvo 1–2 pts, saída 17:55):** efeito bruto de +0,35 a +0,65 pt por operação, consistente nos dois períodos (t validação 2,6–4,5), **porém ≈ o custo de 1 tick (0,5 pt)**; some após custos.

**Armadilhas encontradas e corrigidas durante a análise (relevantes para quem usar os scripts)**

- Um “padrão” de reversão após 6 barras M5 do WIN passou na Faixa A com a média das médias por dia; era artefato de pesar igual dias com 1 evento e dias de tendência com dezenas. **Por evento ou só o 1º sinal do dia, é negativo.** Descartado (seção 9).
- Um defeito no acumulado do estudo de espera (minutos sem dado em dias que abriram tarde) fazia COMPRA e VENDA parecerem positivas ao mesmo tempo. Corrigido; o placebo agora comporta-se como esperado (seção 7).
- A função de FDR (Benjamini–Hochberg) propagava valores vazios e zerava a Faixa A em famílias com horizontes que não cabem na janela. Corrigida e testada.

## 2. Escopo, dados e auditoria

| item | WIN$N | WDO$N |
|---|---|---|
| símbolo / série | IBOVESPA MINI, “Por Liquidez”, **sem ajuste** | DÓLAR MINI, “Por Liquidez”, **sem ajuste** |
| período | 24/01/2024 10:33 → 19/10/2026 (cutoff: último pregão completo) | idem |
| candles M1 | 384.855 (dias ≤ 19/10) | 388.702 |
| dias utilizáveis | 673 (descoberta 403 até 12/09/2025; validação 270 desde 15/09/2025) | 676 (405 até 10/09/2025; 271 desde 11/09/2025) |
| excluídos | 8 abrem após 09:05 (quarta de cinzas, 31/07/2026 etc.), 3 com lacuna ≥5 min (03/06/2025, 21/08/2025, 29/09/2025) | 8 abrem tarde (inclui 05 e 06/10/2026) |
| unidade de preço | ponto de índice (1,0); R$ 0,20 por ponto; tick 5 pts | ponto de dólar (1,0 = R$ 10 por contrato); tick 0,5 |
| spread medido (contrato líquido) | mínimo 5 pts (1 tick); mediana da média dos ticks ~21 pts | 0,5 pt (1 tick) em 100% das barras |
| custo base usado (ida e volta) | **10 pts** (2 ticks); cenários 5 / 10 / 20 | **1,0 pt**; cenários 0,5 / 1,0 / 1,5 |
| corretagem/emolumentos | **desconhecidos, não incluídos** | idem |

**Rolagem da série contínua (verificada nos dados).** WIN: nas 17 quartas-feiras de vencimento (quarta mais próxima do dia 15 dos meses pares) o gap overnight tem mediana **+1,98%** (de +1,43% a +2,48%), contra mediana absoluta de 0,21% nos demais dias. WDO: último pregão de cada mês, gap mediano +0,58% (−0,59% a +0,85%) contra 0,16%. Essas aberturas são artefato (carry) e foram excluídas de qualquer estudo que atravesse a rolagem; estudos que entram e saem no mesmo dia não são afetados.
**Auditoria dos arquivos:** `mba_audit.py --schema B3-1` nos 4 símbolos (`docs/relatorios/mba/b3/auditoria/`): 0 duplicatas de event_key, 0 candles com OHLC incoerente, 0 barras puladas, 0 falhas de escrita. As lacunas dos candles são os intervalos entre pregões e feriados; dentro do pregão há lacunas ≥5 min só em 3 dias do WIN. O candle da corretora diverge dos ticks (>1 ponto) em 2,3% das barras M1 com ticks do WIN$N (mediana 5 pts = 1 tick; o minuto 18:24 é o mais frequente, 79 casos) e em 0% do WDO$N.
**Relógio:** servidor da Clear = BRT (UTC−3, sem horário de verão); todos os horários deste relatório são BRT. Verificação: o Payroll (8:30 em Nova York) aparece às 09:30 BRT com horário de verão nos EUA e 10:30 sem ele (22/22 e 12/13 casos). **O horário de Nova York desloca 1 hora o que acontece no pregão brasileiro ao longo do ano.**

## 3. Definições (como cada número foi calculado)

- **Entrada:** abertura do minuto M1 do horário (primeiro negócio do minuto); somente informação de barras já fechadas antes da entrada. **Estimativa de trajetória, não execução comprovada.**
- **Alcance (“tocou o alvo”):** a máxima (compra) ou a mínima (venda) de algum minuto da janela cruzou a distância; o horizonte tem que caber antes de 17:55, senão a observação é descartada (não conta como fracasso).
- **Alvo ou saída (sem stop):** sai com +k pontos a favor ou a mercado no fechamento da barra 17:54 (preço de 17:55). **MAE** = pior excursão contra a posição até o alvo (inclui a barra do toque: conservador, a ordem intrabarra é desconhecida).
- **Resultado líquido** = (+k se alvo, senão resultado a mercado) − custo. **Excesso** = resultado do horário menos a média dos demais horários do mesmo dia/lado/alvo (retira a deriva de alta do período).
- **Divisão:** descoberta = primeiros 60% dos dias utilizáveis; validação = 40% finais, nunca usada para escolher. **Faixa A:** FDR (Benjamini–Hochberg) q ≤ 0,05 sobre todas as hipóteses da família na descoberta + excesso t ≥ 2 + validação com líquido > 0, t ≥ 1,65 e excesso > 0. **Faixa B:** descoberta com t do excesso ≥ 3 + a mesma validação (sem FDR; o placebo mede o acaso).
- **Placebo:** embaralhar os horários dentro de cada dia (mantém tendência e volatilidade do dia, destrói o horário), ou trocar as datas dos sinais, ou embaralhar a ordem dos dias, ou inverter aleatoriamente o sinal de cada retorno de 1 minuto. **Controle positivo:** efeito artificial injetado em um horário (mede o poder).
- **Escala:** o preço do WIN subiu ~60% no período (128 mil → ~210 mil). Alvos em pontos ficam mais fáceis ao longo do tempo (ex.: COMPRA de 200 pts: 63% na descoberta, 74% na validação); é por isso que a comparação correta é o excesso e o placebo, não o nível bruto.

## 4. Perfil intradia (atividade, volume, spread) e alcance por pontos

A tabela mostra o que o preço **faz** (amplitude, volume), sem custos e sem direção. A amplitude por janela é praticamente a mesma na descoberta e na validação (correlação **0,991 no WIN e 0,992 no WDO**), portanto é um fato estável do mercado.

| janela (BRT) | WIN amplitude M1 (pts) | WIN % do volume do dia | WDO amplitude M1 (pts) | WDO % do volume do dia |
|---|---|---|---|---|
| 09:00-09:29 | 142,6 | 8,7 | 3,98 | 10,8 |
| 09:30-09:59 | 99,5 | 7,1 | 3,40 | 9,7 |
| 10:00-10:29 | 134,0 | 10,8 | 3,13 | 9,7 |
| 10:30-10:59 | 137,6 | 10,7 | 3,14 | 9,1 |
| 11:00-11:29 | 113,6 | 8,4 | 2,92 | 8,4 |
| 11:30-11:59 | 106,2 | 7,6 | 2,76 | 7,4 |
| 12:00-12:29 | 90,9 | 5,9 | 2,55 | 6,7 |
| 12:30-12:59 | 76,2 | 4,6 | 2,24 | 4,8 |
| 13:00-13:29 | 68,7 | 4,1 | 2,08 | 4,6 |
| 13:30-13:59 | 66,6 | 4,1 | 1,94 | 3,7 |
| 14:00-14:29 | 68,3 | 4,2 | 1,99 | 3,9 |
| 14:30-14:59 | 66,8 | 4,2 | 1,96 | 3,8 |
| 15:00-15:29 | 66,7 | 4,2 | 1,98 | 3,9 |
| 15:30-15:59 | 63,0 | 3,9 | 1,88 | 3,9 |
| 16:00-16:29 | 60,3 | 3,6 | 1,62 | 3,0 |
| 16:30-16:59 | 60,2 | 3,6 | 1,54 | 2,8 |
| 17:00-17:29 | 55,0 | 2,7 | 1,52 | 2,4 |
| 17:30-17:59 | 49,4 | 1,8 | 1,47 | 1,8 |

- **Fato:** 10:00–11:00 concentra ~21,5% do volume do WIN (amplitude de ~134–138 pts por minuto); 13:00–17:00 tem cerca de metade da amplitude e ~1/3 do volume; 17:30–17:59 só 1,9% do volume. O spread médio dos ticks do WIN é de ~19–33 pts por janela (maior na abertura); o do WDO é 0,5 pt o dia todo.
- **Fato:** minutos sem negócio: 2,0% na janela 09:00–09:29 do WIN e ~0% depois; 16,7% depois de 18:00.

### 4.1 Alcance por janela de entrada (todos os dias; direção não importa para a atividade)

Cada linha: % de dias em que o preço **tocou** +k (COMPRA), −k (VENDA) ou qualquer um dos dois, dentro de h minutos a partir de qualquer minuto da janela (média dos minutos; n = dias). O alcance de COMPRA e VENDA é praticamente igual em toda janela, ou seja, **não há assimetria direcional por horário**; o que muda é a atividade.

**WIN — alvo 200 pts em 30 min**

| entrada em qualquer minuto da janela | dias | COMPRA toca +k (%) | VENDA toca -k (%) | qualquer lado (%) |
|---|---|---|---|---|
| 09:00-09:29 | 673 | 54,5 | 53,1 | 86,2 |
| 09:30-09:59 | 673 | 56,6 | 57,5 | 91,4 |
| 10:00-10:29 | 673 | 63,8 | 65,1 | 97,7 |
| 10:30-10:59 | 673 | 59,4 | 58,6 | 94,0 |
| 11:00-11:29 | 673 | 55,1 | 55,5 | 91,3 |
| 11:30-11:59 | 673 | 49,9 | 49,6 | 84,2 |
| 12:00-12:29 | 673 | 42,3 | 41,4 | 74,4 |
| 12:30-12:59 | 673 | 34,7 | 35,6 | 64,1 |
| 13:00-13:29 | 673 | 32,7 | 32,1 | 59,4 |
| 13:30-13:59 | 673 | 33,9 | 34,2 | 63,2 |
| 14:00-14:29 | 673 | 32,7 | 34,2 | 61,7 |
| 14:30-14:59 | 673 | 33,9 | 33,8 | 61,5 |
| 15:00-15:29 | 673 | 30,8 | 29,6 | 55,5 |
| 15:30-15:59 | 673 | 26,9 | 28,9 | 51,7 |
| 16:00-16:29 | 673 | 25,8 | 27,2 | 49,1 |
| 16:30-16:59 | 673 | 27,2 | 29,8 | 52,9 |
| 17:00-17:25 | 673 | 22,0 | 21,1 | 40,3 |

**WIN — alvo 200 pts em 60 min**

| entrada em qualquer minuto da janela | dias | COMPRA toca +k (%) | VENDA toca -k (%) | qualquer lado (%) |
|---|---|---|---|---|
| 09:00-09:29 | 673 | 67,4 | 65,9 | 96,1 |
| 09:30-09:59 | 673 | 72,1 | 73,7 | 99,4 |
| 10:00-10:29 | 673 | 72,1 | 73,5 | 99,8 |
| 10:30-10:59 | 673 | 69,8 | 68,7 | 99,3 |
| 11:00-11:29 | 673 | 65,0 | 64,6 | 97,4 |
| 11:30-11:59 | 673 | 60,6 | 59,9 | 94,4 |
| 12:00-12:29 | 673 | 53,4 | 53,0 | 89,1 |
| 12:30-12:59 | 673 | 48,3 | 49,3 | 84,0 |
| 13:00-13:29 | 673 | 49,1 | 49,0 | 84,4 |
| 13:30-13:59 | 673 | 47,5 | 49,4 | 84,7 |
| 14:00-14:29 | 673 | 47,7 | 49,2 | 83,8 |
| 14:30-14:59 | 673 | 47,2 | 46,1 | 80,6 |
| 15:00-15:29 | 673 | 43,8 | 43,2 | 75,2 |
| 15:30-15:59 | 673 | 39,5 | 41,6 | 71,8 |
| 16:00-16:29 | 673 | 40,1 | 42,9 | 73,6 |
| 16:30-16:55 | 673 | 37,9 | 39,4 | 69,0 |

**WDO — alvo 4 pts em 30 min**

| entrada em qualquer minuto da janela | dias | COMPRA toca +k (%) | VENDA toca -k (%) | qualquer lado (%) |
|---|---|---|---|---|
| 09:00-09:29 | 676 | 74,3 | 71,6 | 99,0 |
| 09:30-09:59 | 676 | 70,2 | 72,5 | 99,1 |
| 10:00-10:29 | 676 | 70,6 | 67,6 | 98,7 |
| 10:30-10:59 | 676 | 67,5 | 69,7 | 98,6 |
| 11:00-11:29 | 676 | 65,6 | 65,8 | 98,1 |
| 11:30-11:59 | 676 | 63,0 | 64,7 | 96,7 |
| 12:00-12:29 | 676 | 59,0 | 57,4 | 93,7 |
| 12:30-12:59 | 676 | 53,9 | 55,8 | 89,9 |
| 13:00-13:29 | 676 | 51,6 | 50,4 | 86,1 |
| 13:30-13:59 | 676 | 51,6 | 50,7 | 86,1 |
| 14:00-14:29 | 676 | 51,6 | 50,1 | 86,0 |
| 14:30-14:59 | 676 | 50,7 | 49,4 | 84,4 |
| 15:00-15:29 | 676 | 48,2 | 46,4 | 81,0 |
| 15:30-15:59 | 676 | 45,3 | 42,1 | 76,1 |
| 16:00-16:29 | 676 | 38,8 | 34,8 | 65,9 |
| 16:30-16:59 | 676 | 36,4 | 39,5 | 68,4 |
| 17:00-17:25 | 676 | 34,0 | 36,3 | 63,8 |

**WDO — alvo 4 pts em 60 min**

| entrada em qualquer minuto da janela | dias | COMPRA toca +k (%) | VENDA toca -k (%) | qualquer lado (%) |
|---|---|---|---|---|
| 09:00-09:29 | 676 | 81,4 | 79,8 | 99,6 |
| 09:30-09:59 | 676 | 77,8 | 79,2 | 99,9 |
| 10:00-10:29 | 676 | 77,9 | 76,7 | 99,9 |
| 10:30-10:59 | 676 | 75,9 | 77,9 | 99,9 |
| 11:00-11:29 | 676 | 74,3 | 74,4 | 99,7 |
| 11:30-11:59 | 676 | 71,1 | 72,8 | 99,4 |
| 12:00-12:29 | 676 | 68,1 | 67,3 | 98,4 |
| 12:30-12:59 | 676 | 64,9 | 65,9 | 97,3 |
| 13:00-13:29 | 676 | 64,9 | 63,1 | 96,5 |
| 13:30-13:59 | 676 | 65,0 | 62,7 | 96,1 |
| 14:00-14:29 | 676 | 64,3 | 62,5 | 95,8 |
| 14:30-14:59 | 676 | 62,2 | 60,6 | 94,2 |
| 15:00-15:29 | 676 | 60,4 | 57,7 | 92,9 |
| 15:30-15:59 | 676 | 57,1 | 52,5 | 88,8 |
| 16:00-16:29 | 676 | 53,6 | 50,8 | 86,8 |
| 16:30-16:55 | 676 | 48,8 | 53,0 | 85,3 |

Tabelas completas (todas as distâncias 50–1000 pts no WIN e 1–15 pts no WDO, horizontes 5/15/30/60/120 min, períodos descoberta/validação, IC de Wilson): `docs/relatorios/mba/b3/profile/*_alcance_janelas.csv`.

### 4.2 O alcance depende do regime de volatilidade esperada

Regime = tercil da amplitude média dos 5 pregões anteriores (informação conhecida antes do pregão). **WIN — % de dias que o preço tocou ±200 pts em 60 min (qualquer lado):**

| janela de entrada | vol BAIXA | vol MEDIA | vol ALTA |
|---|---|---|---|
| 09:00-09:29 | 92,9 | 97,5 | 96,7 |
| 09:30-09:59 | 98,1 | 99,7 | 99,8 |
| 10:00-10:29 | 99,4 | 99,7 | 100,0 |
| 10:30-10:59 | 98,6 | 98,9 | 99,7 |
| 11:00-11:29 | 93,5 | 96,3 | 99,4 |
| 11:30-11:59 | 87,2 | 92,0 | 98,5 |
| 12:00-12:29 | 78,2 | 84,3 | 95,6 |
| 12:30-12:59 | 71,9 | 77,8 | 91,5 |
| 13:00-13:29 | 71,8 | 79,3 | 91,7 |
| 13:30-13:59 | 70,6 | 81,2 | 92,0 |
| 14:00-14:29 | 72,1 | 79,0 | 90,9 |
| 14:30-14:59 | 68,0 | 73,3 | 89,1 |
| 15:00-15:29 | 60,2 | 65,8 | 85,7 |
| 15:30-15:59 | 53,9 | 60,4 | 84,4 |
| 16:00-16:29 | 54,3 | 64,9 | 85,3 |
| 16:30-16:55 | 46,9 | 57,8 | 82,7 |

- **Fato:** à tarde (15:30–16:55) a chance de tocar ±200 pts em 1 h vai de ~47–54% (volatilidade baixa) a ~83–85% (alta). **Inferência:** a volatilidade esperada é a única variável conhecida que muda de forma material a probabilidade de alcance; ela ajuda a escolher alvo e horário, não a direção. Arquivo: `regime/*_alcance_por_regime.csv`.

## 5. Varredura por horário exato (HH:MM) e por janelas

**Experimento:** entrada em cada um dos 511 minutos de 09:00 a 17:30, COMPRA e VENDA; (A) alvo ou saída às 17:55 sem stop; (B) retorno em horizonte fixo (1, 3, 5, 10, 15, 30, 60, 120, 240 min). Famílias: WIN 9.198 hipóteses de alvo por cenário de custo e 9.198 de horizonte; WDO 8.176 e 9.198. Tabelas completas por minuto: `slots/*_slots_alvo_completo.csv` e `slots/*_horizonte_completo.csv`.

| família | ativo | custo (pts) | hipóteses | Faixa A real | só descoberta (sem validação) real | placebo Faixa A (média/máx) | placebo só descoberta (média/máx) |
|---|---|---|---|---|---|---|---|
| alvo, minuto exato | WIN$N | 5 | 9.198 | 0 | 0 | 0,1 / 1 | 1,1 / 6 |
| alvo, minuto exato | WIN$N | 10 (base) | 9.198 | 0 | 0 | 0,0 / 0 | 0,1 / 1 |
| alvo, minuto exato | WIN$N | 20 | 9.198 | 0 | 0 | 0,0 / 0 | 0,0 / 0 |
| alvo, minuto exato | WDO$N | 0,5 | 8.176 | 0 | 1 | 0,1 / 1 | 1,9 / 6 |
| alvo, minuto exato | WDO$N | 1,0 (base) | 8.176 | 0 | 0 | 0,0 / 0 | 0,1 / 1 |
| alvo, minuto exato | WDO$N | 1,5 | 8.176 | 0 | 0 | 0,0 / 0 | 0,0 / 0 |

| família | ativo | hipóteses | Faixa A real | Faixa B real | placebo A (média/máx) | placebo B (média/máx) |
|---|---|---|---|---|---|---|
| horizonte fixo, minuto exato | WIN$N | 9.198 | 0 | 0 | 0,00 / 0 | 0,07 / 1 |
| horizonte fixo, minuto exato | WDO$N | 9.198 | 0 | 0 | 0,00 / 0 | 0,00 / 0 |
| janelas 15 min (alvo + horizonte) | WIN / WDO | 630+578 / 560+578 | 0 / 0 | 0 / 0 | 0,00 / 0 | 0,00 / 0 |
| janelas 30 min (alvo + horizonte) | WIN / WDO | 324+294 / 288+294 | 0 / 0 | 0 / 0 | 0,00 / 0 | 0,00 / 0 |

- **Fato:** nenhuma hipótese passou nas Faixas A ou B, em nenhum cenário de custo, nem como minuto exato nem como janela.
- **Poder (controle positivo, janelas de 30 min):** Faixa A detecta ≥0,30 dp (WIN 34,5 pts; WDO 1,3 pt); Faixa B detecta ≥0,20 dp no WIN (23 pts) e ≥0,15 dp no WDO (0,6 pt). Minuto exato: A ≥0,30 dp (WIN) e ≥0,40 dp (WDO); B ≥0,20 dp nos dois.
- **Replicação:** a correlação entre o excesso na descoberta e na validação, entre janelas, é 0,00–0,11 no alvo e −0,12–+0,03 no horizonte: **o ranking dos melhores horários na descoberta não se mantém na validação**.
- **Custo zero (limite superior):** com custo zero o WIN continua com 0 aprovados; o WDO passa a ter 3 janelas na Faixa A, todas **COMPRA no fim da tarde** (14:15–15:59 e VENDA às 17:30), com ganho bruto de +0,35 a +0,65 pt por operação (≈ 1 tick) e **negativo com custo de 0,5 pt**.


**Alinhamento pelo relógio de Nova York (`nyclock/`).** O horário de Brasília não muda, mas Nova York muda: a abertura de NY (09:30 ET) cai às 10:30 BRT com horário de verão nos EUA (482 dias) e às 11:30 BRT sem ele (191 dias). Uma varredura no relógio de Brasília mistura os dois regimes. Refeita a varredura com x = minutos desde a abertura de NY (entradas de x = −60 a +300; saída em x = +330), janelas de 15 e 30 min, famílias alvo e horizonte:

| ativo | janela | família | hipóteses | Faixa A | Faixa B | placebo A / B (média/máx) |
|---|---|---|---|---|---|---|
| WIN$N | 15 min | alvo | 450 | 0 | 0 | 0,00 / 0 ; 0,03 / 1 |
| WIN$N | 15 min | horizonte | 406 | 0 | 0 | 0,00 / 0 ; 0,00 / 0 |
| WIN$N | 30 min | alvo | 234 | 0 | 0 | 0,00 / 0 ; 0,05 / 2 |
| WIN$N | 30 min | horizonte | 212 | 0 | 0 | 0,00 / 0 ; 0,00 / 0 |
| WDO$N | 15 / 30 min | alvo | 400 / 208 | 0 / 0 | 0 / 0 | 0,00 / 0 ; 0,00 / 0 |
| WDO$N | 15 / 30 min | horizonte | 406 / 212 | 0 / 0 | 0 / 0 | 0,00 / 0 ; 0,00 / 0 |

- **Fato:** nenhuma hipótese passou também no relógio de NY; a correlação descoberta × validação do excesso é +0,06 a +0,21 no WIN e −0,40 a +0,16 no WDO. A amplitude média por minuto tem picos nos 30 min de x = −90 a −61 (divulgações das 08:30 ET) e de x = 0 a +29 (abertura de NY) em ambos os regimes dos EUA (WIN: 147,8 e 147,6 pts com horário de verão; 120,0 e 116,9 sem), além do pico da abertura de Brasília, mas essa regularidade da atividade **não produz padrão direcional**.

**Alvo sem stop por janela de entrada (WIN, COMPRA e VENDA, alvo 500 pts; média dos minutos da janela):** o alcance é alto e o resultado líquido não acompanha.

*COMPRA, alvo 500 pts*

| janela de entrada | alcance desc. (%) | alcance val. (%) | liquido desc. (pts) | liquido val. (pts) | perda media sem alvo (pts) | pior dia (pts) |
|---|---|---|---|---|---|---|
| 09:00 | 57,3 | 77,2 | -32,2 | 58,2 | -1.061,5 | -7.260,0 |
| 09:30 | 57,2 | 73,4 | -32,8 | 22,8 | -989,0 | -4.505,0 |
| 10:00 | 55,3 | 71,5 | -30,8 | 9,8 | -926,9 | -7.370,0 |
| 10:30 | 50,9 | 68,4 | -13,2 | 1,5 | -786,9 | -4.045,0 |
| 11:00 | 46,9 | 64,5 | 5,1 | 16,1 | -625,3 | -3.435,0 |
| 11:30 | 41,4 | 60,4 | 2,1 | 10,1 | -523,9 | -7.475,0 |
| 12:00 | 36,8 | 56,3 | 4,5 | -4,2 | -450,1 | -7.595,0 |
| 12:30 | 34,1 | 53,8 | 0,8 | 6,1 | -394,9 | -7.725,0 |
| 13:00 | 31,6 | 51,6 | 1,2 | 20,9 | -341,4 | -6.135,0 |
| 13:30 | 28,9 | 47,0 | 6,3 | 19,6 | -284,7 | -4.585,0 |
| 14:00 | 24,5 | 41,9 | 3,3 | 6,5 | -239,0 | -4.730,0 |
| 14:30 | 20,7 | 37,2 | 0,8 | -5,9 | -203,3 | -4.705,0 |
| 15:00 | 15,5 | 33,1 | -9,9 | -15,6 | -174,0 | -3.450,0 |
| 15:30 | 10,0 | 29,9 | -19,2 | -13,4 | -141,9 | -2.520,0 |
| 16:00 | 7,2 | 24,9 | -9,8 | -1,4 | -96,6 | -2.490,0 |
| 16:30 | 4,4 | 17,5 | -18,2 | 22,3 | -49,6 | -1.625,0 |
| 17:00 | 2,0 | 7,6 | -2,6 | 8,6 | -12,0 | -1.345,0 |
| 17:30 | 1,7 | 3,0 | -0,2 | 0,4 | -1,7 | -1.245,0 |

*VENDA, alvo 500 pts*

| janela de entrada | alcance desc. (%) | alcance val. (%) | liquido desc. (pts) | liquido val. (pts) | perda media sem alvo (pts) | pior dia (pts) |
|---|---|---|---|---|---|---|
| 09:00 | 60,8 | 70,8 | -22,4 | -69,4 | -1.112,0 | -6.225,0 |
| 09:30 | 58,2 | 72,3 | -29,7 | -31,3 | -1.063,7 | -5.125,0 |
| 10:00 | 52,0 | 70,2 | -77,8 | -45,9 | -992,7 | -5.205,0 |
| 10:30 | 48,1 | 64,5 | -40,3 | -71,8 | -805,1 | -4.400,0 |
| 11:00 | 45,4 | 61,4 | -17,8 | -36,3 | -646,6 | -3.915,0 |
| 11:30 | 41,5 | 58,3 | -24,4 | -27,8 | -560,9 | -3.790,0 |
| 12:00 | 38,5 | 53,8 | -14,7 | -46,3 | -492,2 | -6.670,0 |
| 12:30 | 34,7 | 50,4 | -5,8 | -47,3 | -421,3 | -6.330,0 |
| 13:00 | 31,2 | 46,0 | -19,1 | -53,2 | -373,0 | -5.575,0 |
| 13:30 | 28,6 | 45,0 | -14,1 | -11,8 | -309,9 | -5.090,0 |
| 14:00 | 24,8 | 41,7 | -8,4 | -28,3 | -275,9 | -4.495,0 |
| 14:30 | 20,9 | 39,6 | -9,3 | -9,6 | -229,2 | -3.445,0 |
| 15:00 | 16,2 | 34,7 | -11,9 | -27,3 | -195,9 | -2.880,0 |
| 15:30 | 12,1 | 28,2 | -10,2 | -37,2 | -152,0 | -2.375,0 |
| 16:00 | 8,5 | 21,3 | -14,1 | -41,0 | -113,2 | -2.290,0 |
| 16:30 | 5,5 | 12,9 | -4,1 | -44,3 | -68,7 | -2.165,0 |
| 17:00 | 2,4 | 6,1 | -17,0 | -24,0 | -33,6 | -1.835,0 |
| 17:30 | 1,2 | 4,1 | -16,0 | -14,0 | -18,9 | -695,0 |

- **Fato:** a “perda média nos dias sem alvo” vai de -2 a -1.061 pts (COMPRA; mais pesada de manhã) contra um ganho de +500 nos dias com alvo; o pior dia de uma única entrada chega a -7.725 pts (COMPRA) e -6.670 pts (VENDA). Na validação, a média do líquido entre as janelas é +9,0 pts na COMPRA e -37,0 pts na VENDA: **a diferença entre os lados é a deriva de alta do WIN, não vantagem de horário.**
- **Alertas para quem opera sem stop:** o resultado positivo de uma regra “pega pontos e segura a perda” é o formato típico de um processo sem vantagem (veja o placebo na seção 7) e esconde a cauda: o pior dia de uma única entrada foi −R$ 1.545 por contrato de WIN.

## 6. Padrões estruturais intradia

Famílias: **GAP** (abertura vs fechamento anterior, rolagem excluída), **OR** (retorno dos primeiros N min), **PREV** (retorno do dia anterior e posição do fechamento), **MOM** (retorno desde a abertura), **VWAP** (desvio do preço vs VWAP da sessão em ATRs diários), **ORB** (rompimento da faixa de abertura), **LATE** (tarde na direção da manhã), **VOL** (volume real anômalo). Cada uma testada em SEGUIR e REVERTER, vários horários e horizontes: **476 hipóteses por ativo**. Placebo: sinais permutados entre dias (60×).

**Resultado:** WIN Faixa A 0, Faixa B 0 (placebo B média 0,02); WDO Faixa A 0, Faixa B 0 (placebo 0,00). Correlação entre o excesso da descoberta e da validação nas 476 hipóteses: +0,14 (WIN) e +0,12 (WDO): há um sinal fraco comum, mas nenhuma hipótese individual o confirma.

**WIN — as 8 hipóteses com maior t de excesso na descoberta e o que aconteceu na validação**

| familia | regra | direcao | entrada | horizonte | n desc. | liq. desc. | t excesso desc. | n val. | liq. val. | t val. | q (FDR) |
|---|---|---|---|---|---|---|---|---|---|---|---|
| GAP | gap medio | REVERTER | 09:00 | 15min | 126 | 94,7 | 3,46 | 24 | -123,3 | -0,75 | 0,305 |
| MOM | retorno desde a abertura | SEGUIR | 11:00 | 17:55 | 403 | 107,5 | 3,09 | 270 | 85,6 | 1,01 | 0,305 |
| GAP | gap todos | REVERTER | 09:00 | 15min | 377 | 41,0 | 2,91 | 126 | -87,5 | -1,41 | 0,458 |
| OR | retorno 5min grande | SEGUIR | 09:05 | 17:55 | 206 | 225,6 | 2,91 | 180 | 292,4 | 2,06 | 0,305 |
| OR | retorno 15min todos | SEGUIR | 09:15 | 17:55 | 401 | 143,3 | 2,89 | 269 | 224,7 | 2,20 | 0,305 |
| GAP | gap medio | REVERTER | 09:00 | 30min | 126 | 92,2 | 2,85 | 24 | -143,8 | -0,84 | 0,352 |
| OR | retorno 60min todos | SEGUIR | 10:00 | 17:55 | 402 | 131,9 | 2,84 | 269 | -9,4 | -0,09 | 0,305 |
| MOM | retorno desde a abertura | SEGUIR | 10:00 | 17:55 | 402 | 131,9 | 2,84 | 269 | -9,4 | -0,09 | 0,305 |

**WDO — idem**

| familia | regra | direcao | entrada | horizonte | n desc. | liq. desc. | t excesso desc. | n val. | liq. val. | t val. | q (FDR) |
|---|---|---|---|---|---|---|---|---|---|---|---|
| VWAP | \|desvio\|>=0.4 ATR | SEGUIR | 15:00 | 30min | 60 | 2,74 | 4,50 | 39 | 0,24 | 0,15 | 0,270 |
| VWAP | \|desvio\|>=0.4 ATR | SEGUIR | 15:00 | 15min | 60 | 1,82 | 4,24 | 39 | -0,24 | -0,23 | 0,777 |
| VWAP | \|desvio\|>=0.4 ATR | SEGUIR | 10:00 | 30min | 11 | 12,05 | 2,82 | 4 | -1,50 | -0,19 |  |
| VWAP | \|desvio\|>=0.4 ATR | SEGUIR | 10:00 | 15min | 11 | 10,18 | 2,77 | 4 | 1,12 | 0,22 |  |
| VWAP | \|desvio\|>=0.15 ATR | REVERTER | 11:00 | 15min | 186 | 0,63 | 2,61 | 124 | -0,33 | -0,55 | 1,000 |
| VWAP | \|desvio\|>=0.4 ATR | SEGUIR | 10:00 | 60min | 11 | 12,27 | 2,58 | 4 | 1,62 | 0,18 |  |
| LATE | direcao 12:00-15:00 | SEGUIR | 15:00 | 60min | 398 | 0,26 | 2,49 | 264 | -0,37 | -0,68 | 1,000 |
| VOL | volume>=3.0x mediana | REVERTER | 10:00 | 5min | 11 | 5,59 | 2,42 | 7 | -1,57 | -1,16 |  |

### 6.1 O candidato “a direção dos primeiros minutos segue até 17:55” (WIN)

Regra: sinal = direção do retorno de 09:00 a 09:N; entra na abertura do minuto N; sai às 17:55; custo 10 pts; sem stop. Todos os dias, WIN$N (`logs/opening_check.txt`):

| N (min) | n | líquido médio (pts) | t | % favorável | 2024 | 2025 | 2026 |
|---|---|---|---|---|---|---|---|
| 5 | 667 | +176,7 | 3,29 | 52,9 | +17,7 (t 0,3) | +198,3 (t 2,5) | +334,1 (t 2,5) |
| 15 | 670 | +176,0 | 3,39 | 55,5 | +60,2 (t 0,9) | +283,9 (t 3,7) | +179,0 (t 1,4) |
| 30 | 673 | +23,6 | 0,45 | 48,9 | −35,6 | +137,2 | −47,5 |
| 60 | 671 | +75,2 | 1,49 | 54,5 | +112,2 | +132,5 | −39,4 |

- **Fato:** com N = 15 e custo 20 pts a média é +166 pts/dia; IC95% (bootstrap por semana) [68; 287] pts; desvio diário 1.342 pts (razão média/desvio 0,13); pior dia −5.285 pts (R$ −1.057/contrato), MAE máximo 5.655 pts. Em regime de horário de verão dos EUA: +97 pts (t 1,6, n=481); sem horário de verão: +378 pts (t 3,6, n=189, três invernos).
- **Inferência:** ao considerar que foram testadas 476 hipóteses, o candidato não passa no FDR (q=0,31). A inconsistência por N (5 e 15 positivos, 30 nulo, 60 fraco), a ausência no WDO (+1,2 pts, t 0,8) e a fraqueza em 2024 sugerem que parte do efeito pode ser acaso.
- **Hipótese (não testada):** com os EUA fora do horário de verão, o pregão brasileiro tem 2,5 h sem Nova York, e o impulso doméstico da abertura persiste mais. Teste futuro: acompanhar de agora em diante (ver seção 13).

## 7. “Esperar o alvo sem stop” por vários pregões

Estilo de operação do projeto: entra no horário, espera o alvo +k por até D pregões seguintes, sem stop; se não sair, fecha no último preço da janela. Janelas que contêm rolagem são descartadas. Grade de entradas a cada 30 min (09:00–17:30). Tabela por (espera, alvo, lado), média sobre as entradas, todos os dias (`wait/*_espera_alvo.csv`; MAE em R$/contrato: WIN 0,2 por ponto, WDO 10 por ponto).

**WIN$N**

| espera (pregoes) | alvo (pts) | lado | n medio | alvo atingido (%) | liquido medio (pts) | MAE p90 (pts) | MAE maxima (pts) | MAE maxima (R$/contrato) | pior resultado (R$/contrato) |
|---|---|---|---|---|---|---|---|---|---|
| 1 | 200 | COMPRA | 644 | 89,3 | 1,1 | 1471 | 9925 | 1985 | -1622 |
| 1 | 200 | VENDA | 644 | 88,2 | -54,1 | 1641 | 24040 | 4808 | -4124 |
| 1 | 500 | COMPRA | 644 | 73,6 | 13,0 | 2187 | 9925 | 1985 | -1622 |
| 1 | 500 | VENDA | 644 | 72,1 | -69,8 | 2408 | 24040 | 4808 | -4124 |
| 5 | 200 | COMPRA | 562 | 94,8 | 11,1 | 1742 | 13615 | 2723 | -2662 |
| 5 | 200 | VENDA | 562 | 94,0 | -88,4 | 2012 | 27935 | 5587 | -4638 |
| 5 | 500 | COMPRA | 562 | 88,2 | 51,8 | 3374 | 13615 | 2723 | -2662 |
| 5 | 500 | VENDA | 562 | 86,1 | -110,1 | 3679 | 28345 | 5669 | -4720 |

**WDO$N**

| espera (pregoes) | alvo (pts) | lado | n medio | alvo atingido (%) | liquido medio (pts) | MAE p90 (pts) | MAE maxima (pts) | MAE maxima (R$/contrato) | pior resultado (R$/contrato) |
|---|---|---|---|---|---|---|---|---|---|
| 1 | 3 | COMPRA | 641 | 94,0 | -0,81 | 25,4 | 283 | 2830 | -2365 |
| 1 | 3 | VENDA | 641 | 94,7 | -0,88 | 24,1 | 262 | 2620 | -2615 |
| 1 | 10 | COMPRA | 641 | 78,6 | -1,52 | 55,2 | 283 | 2830 | -2365 |
| 1 | 10 | VENDA | 641 | 81,1 | -1,05 | 56,0 | 262 | 2620 | -2615 |
| 5 | 3 | COMPRA | 506 | 97,1 | -1,09 | 26,5 | 324 | 3235 | -3020 |
| 5 | 3 | VENDA | 506 | 97,6 | -0,29 | 24,3 | 495 | 4950 | -2770 |
| 5 | 10 | COMPRA | 506 | 89,5 | -2,22 | 82,5 | 348 | 3475 | -3260 |
| 5 | 10 | VENDA | 506 | 91,9 | 1,14 | 76,5 | 495 | 4950 | -2825 |

**Placebo (`logs/wait_signflip.txt` e `logs/wait_placebo_*.txt`).** Mesmo estudo em um mercado sem estrutura (sinal de cada retorno de 1 minuto invertido ao acaso, ou ordem dos dias embaralhada):

| WIN, alvo 500 | real | placebo (sinal embaralhado) | placebo (ordem dos dias) |
|---|---|---|---|
| 1 pregão, COMPRA | +13,7 | −23,6 | −22,0 ± 16,8 |
| 1 pregão, VENDA | −65,5 | −53,5 | −94,1 ± 17,1 |
| 5 pregões, COMPRA | +49,6 | −35,1 | −17,2 ± 42,4 |
| 5 pregões, VENDA | −105,8 | −100,3 | −131,0 ± 34,6 |

- **Fato:** nos dois lados do WIN o resultado real fica dentro de ~1,7 desvio do placebo da ordem dos dias (e igual ao placebo de sinal embaralhado na VENDA); a COMPRA fica acima por causa da deriva de alta do período. No WDO o resultado real é ≈ −1 pt/operação em todas as combinações, igual ao placebo (exceção isolada: VENDA 5 pregões alvo 10, +1,0 contra −1,1 ± 0,6).
- **Inferência:** esperar o alvo sem stop **não adiciona vantagem estatística**; a taxa de alvo de 67–96% (WIN) e 75–98% (WDO) é consequência de a volatilidade ser grande frente ao alvo e de não haver stop. O risco real está na cauda: MAE p90 de 1.368–3.894 pts (R$ 274–779 por contrato) no WIN e MAE máxima de 28.345 pts (R$ 5.669) nas janelas de 1 a 5 pregões.

## 8. Calendário, notícias e relação WIN × WDO

### 8.1 Calendário (dia da semana, viradas de mês, vencimentos, feriados)

52 hipóteses (WIN e WDO, COMPRA e VENDA): **Faixa A 0, Faixa B 0.** Maiores t de excesso na descoberta (nenhum replica): WDO últimos 3 pregões do mês COMPRA (t 2,4; validação −1,9), WIN terça-feira COMPRA (t 2,2; validação t 1,6 com excesso positivo, q=0,89). Amplitude média do dia no WIN: segunda 1.953, terça 2.061, quarta 2.381, quinta 2.304, sexta 2.240 pts (WDO: 53,9; 53,5; 58,9; 58,5; 61,0). `calendar/calendario_completo.csv`.

### 8.2 Notícias (calendário econômico, BRT)

Eventos com importância ≥2 (USD e BRL) dentro do pregão. A **reação de volatilidade** é a razão entre |retorno| após a divulgação e a mediana do mesmo minuto em dias sem evento importante. Lista só os grupos com t ≥ 2 (teste t sobre o log da razão, sem correção para múltiplos testes; os de t menor foram omitidos). **Fato:**

| grupo | ativo | 5 min (x) | 15 min (x) | 30 min (x) | eventos | t (15 min, log) |
|---|---|---|---|---|---|---|
| FOMC COLETIVA | WDO$N | 2,15 | 3,63 | 3,69 | 21 | 5,7 |
| FOMC JUROS | WDO$N | 4,06 | 3,49 | 2,58 | 21 | 5,0 |
| FOMC COLETIVA | WIN$N | 2,02 | 3,19 | 3,37 | 21 | 6,7 |
| NFP | WDO$N | 5,02 | 2,85 | 1,91 | 30 | 6,4 |
| FOMC JUROS | WIN$N | 3,37 | 2,66 | 2,02 | 21 | 5,2 |
| CPI | WDO$N | 4,07 | 2,50 | 1,54 | 30 | 6,5 |
| CPI | WIN$N | 2,38 | 2,33 | 1,12 | 31 | 5,3 |
| NFP | WIN$N | 2,76 | 1,86 | 1,40 | 29 | 2,6 |
| VAREJO EUA | WDO$N | 1,34 | 1,55 | 0,80 | 23 | 2,4 |
| POWELL | WDO$N | 1,64 | 1,50 | 1,29 | 30 | 2,4 |
| ISM | WDO$N | 1,48 | 1,37 | 1,35 | 56 | 2,9 |

- **Direcional:** 340 hipóteses (grupo × ativo × horizonte × segue/contra a surpresa): **Faixa A 0, Faixa B 0**; correlação descoberta × validação −0,17. Os maiores t na descoberta (ex.: JOLTS contra a surpresa, t 4,1) **invertem na validação** (t −4,1). Eventos por grupo são poucos (21–35 divulgações em 2,7 anos); `news/*.csv`.

### 8.3 Relação WIN × WDO

- **Fato:** correlação contemporânea dos retornos: −0,435 (1 min), −0,468 (5 min), −0,483 (15 min).
- **Lead-lag (WDO antes do WIN e WIN antes do WDO; blocos de 1, 3, 5, 15 e 30 min):** correlações de −0,035 a +0,012, betas com t agrupado por dia entre −2,8 e +3,2, sem repetir sinal entre descoberta e validação (o único t alto, 3,15 para WIN→WDO em 1 min, tem correlação 0,012: R² ≈ 0,0001). **Não há antecipação explorável.** `calendar/leadlag_wdo_win.csv`.

## 9. Sequências, gap e volatilidade

- **Sequências de n barras M5 da mesma cor (n = 3…6; seguir/reverter; 5/15/30 min; todos os sinais e só o 1º do dia): 96 hipóteses, Faixa A 0, Faixa B 0.** Descartado o falso positivo: com n=6 REVERTER no WIN a média por dia dava +27 pts (t 3,8), mas por evento é −12 pts (bruto −1,8) e, só no primeiro sinal do dia, entre −23 e +4 pts (`logs/streak_first.txt`; dose-resposta e placebo no `extra/`). No WDO todas as variantes são negativas (t de −0,8 a −13,9).

**Gap de abertura (rolagem excluída): probabilidade de o preço voltar ao fechamento anterior**, comparada com um passeio aleatório de mesma volatilidade (200 simulações por dia):

| ativo | gap | direcao | n | fecha no dia (%) | passeio aleatório, dia (%) | fecha na 1ª hora (%) | passeio aleatório, 1ª hora (%) |
|---|---|---|---|---|---|---|---|
| WIN$N | pequeno | gap de ALTA | 90 | 94,4 | 91,4 | 86,7 | 75,8 |
| WIN$N | pequeno | gap de BAIXA | 97 | 93,8 | 91,5 | 88,7 | 75,6 |
| WIN$N | medio | gap de ALTA | 86 | 88,4 | 79,8 | 75,6 | 45,0 |
| WIN$N | medio | gap de BAIXA | 88 | 80,7 | 80,6 | 67,0 | 47,0 |
| WIN$N | grande | gap de ALTA | 162 | 61,1 | 58,2 | 32,1 | 17,7 |
| WIN$N | grande | gap de BAIXA | 134 | 67,2 | 58,2 | 32,1 | 16,5 |
| WDO$N | pequeno | gap de ALTA | 99 | 97,0 | 91,8 | 90,9 | 76,7 |
| WDO$N | pequeno | gap de BAIXA | 98 | 90,8 | 91,5 | 84,7 | 75,9 |
| WDO$N | medio | gap de ALTA | 94 | 83,0 | 78,3 | 63,8 | 42,2 |
| WDO$N | medio | gap de BAIXA | 135 | 76,3 | 77,3 | 54,8 | 40,6 |
| WDO$N | grande | gap de ALTA | 101 | 59,4 | 54,0 | 26,7 | 12,6 |
| WDO$N | grande | gap de BAIXA | 107 | 57,0 | 53,5 | 27,1 | 11,7 |

- **Fato:** o gap fecha na primeira hora **bem mais** do que um passeio aleatório prevê (ex.: gap médio de alta no WIN: 76% contra 45%). **Inferência:** há reversão parcial na abertura. **Mas** a regra “reverter o gap” na abertura (família GAP, seção 6) não dá resultado líquido positivo na validação (WIN gap médio REVERTER 15 min: +94,7 na descoberta, −123 na validação, n=24); fechar o gap não equivale a lucro depois do custo e do caminho até lá.
- **Volatilidade (fato):** correlação de postos entre a amplitude do dia e a média dos 5 pregões anteriores = 0,56 (WIN) e 0,51 (WDO); amplitude média do dia por tercil da volatilidade dos 5 pregões anteriores: WIN 1.611 / 1.881 / 3.081 pts; WDO 43,9 / 55,8 / 72,1 pts.
- **Fechamento (17:55 → último negócio):** retorno médio −8,4 pts no WIN (t −0,9) e +0,15 pt no WDO (t +0,55); seguir ou reverter a direção do dia é negativo líquido nos dois (`logs/regime.txt`).

## 10. Fluxo de ordens e book (contratos específicos)

Somente WINZ26 (47 dias, contrato líquido desde 12/08/2026) e WDOX26 (13 dias, desde 30/09/2026). **Estudo exploratório por amostra curta.**

| contrato | variavel | h (barras M1) | n | dias | beta | t (agrupado por dia) | beta 1ª metade | beta 2ª metade | correlação |
|---|---|---|---|---|---|---|---|---|---|
| WINZ26 | delta 1 barra | 1 | 21.263 | 47 | -8,935 | -8,74 | -9,407 | -8,284 | -0,0537 |
| WINZ26 | delta 1 barra | 5 | 21.087 | 47 | -7,482 | -2,82 | -10,700 | -3,071 | -0,0213 |
| WINZ26 | delta 1 barra | 15 | 20.626 | 47 | -9,175 | -1,95 | -10,958 | -6,506 | -0,0155 |
| WINZ26 | delta 5 barras | 1 | 18.609 | 47 | -2,830 | -1,56 | -5,649 | 1,026 | -0,0105 |
| WINZ26 | delta 5 barras | 5 | 18.452 | 47 | 3,953 | 0,54 | -2,492 | 12,911 | 0,0068 |
| WINZ26 | delta 5 barras | 15 | 18.044 | 47 | -2,160 | -0,11 | -3,946 | 1,755 | -0,0021 |
| WDOX26 | delta 1 barra | 1 | 6.920 | 13 | 0,006 | 0,14 | 0,018 | -0,003 | 0,0016 |
| WDOX26 | delta 1 barra | 5 | 6.868 | 13 | -0,077 | -1,39 | -0,110 | -0,054 | -0,0104 |
| WDOX26 | delta 1 barra | 15 | 6.738 | 13 | -0,350 | -2,53 | -0,589 | -0,186 | -0,0288 |
| WDOX26 | delta 5 barras | 1 | 6.868 | 13 | -0,092 | -2,47 | -0,129 | -0,064 | -0,0158 |
| WDOX26 | delta 5 barras | 5 | 6.816 | 13 | -0,366 | -1,56 | -0,456 | -0,302 | -0,0302 |
| WDOX26 | delta 5 barras | 15 | 6.686 | 13 | -0,811 | -1,95 | -1,070 | -0,635 | -0,0407 |

- **Validação do dado (fato):** correlação entre o delta (compra − venda agressora) da barra e o retorno da própria barra: **+0,30 (WINZ26) e +0,55 (WDOX26)**; o agressor é real nos contratos específicos (nos candles das séries `$N` ele vem marcado sempre como compra e é descartado: `aggressor_status`). No período de contrato líquido, 96,8% (WIN) e 100% (WDO) das barras M1 com ticks têm `aggressor_status` = OK.
- **WIN, delta de 1 barra → retorno do minuto seguinte:** beta −8,9 pts por unidade de delta (t −8,7), nas duas metades dos dias (−9,4 e −8,3); quintil superior de delta: −8,9 pts no minuto seguinte, quintil inferior: +9,6. **Inferência:** reversão de 1 minuto típica de quique entre compra e venda agressoras; mede-se sobre preços dos negócios e **não é capturável** com custo de 10 pts. Em horizontes de 5 e 15 min o efeito some na 2ª metade.
- **WDO:** sem efeito de 1 barra (t 0,14); delta de 5 barras tem beta negativo pequeno (t entre −2,5 e −1,4) em só 13 dias.
- **Book (DOM):** só a sessão de 20/10/2026 (≈11,8 mil snapshots em ~3,5 h): correlação do desequilíbrio dos 5 melhores níveis com a variação do ponto médio em 10/30/60 s: WDO +0,09/+0,09/+0,07, WIN −0,004/+0,03/+0,03. **Inconclusivo** (1 dia, autocorrelação). O book das séries `$N` vem vazio.

## 11. Verificações independentes

- **Recálculo independente (laços simples, direto dos CSV brutos):** 400 entradas aleatórias por ativo, 10.516 (WIN) e 9.699 (WDO) comparações (alvo atingido, minutos até o alvo, MAE, resultado, retorno por horizonte): **0 divergências**. Estudo de espera: 150 janelas aleatórias por ativo, 0 divergências. Regra OR 15 min: 60 dias aleatórios por ativo, 0 divergências. (`tools/mba/mba_b3_verify.py`.)
- **Controle positivo:** o pipeline detecta efeitos injetados a partir de 0,2–0,3 dp (seção 5); **placebo:** 0,0–0,1 aprovados em média.
- **Placebos de mercado sem estrutura** (sinal embaralhado e ordem dos dias embaralhada) para o estudo de espera, que mostraram que o resultado positivo inicial era defeito de código e depois que a regra não tem vantagem.
- **Erros do próprio trabalho encontrados pela conferência:** (a) média das médias por dia nas sequências M5, (b) NaN no acumulado do estudo de espera, (c) NaN no FDR. Todos corrigidos, com reexecução completa dos números aqui citados.

## 12. Fatos, inferências e hipóteses

| tipo | enunciado |
|---|---|
| fato | A atividade intradia tem perfil estável (corr. 0,99) com pico 10:00–11:00 e calmaria 13:00–17:00. |
| fato | FOMC move 2,7–3,6×, Payroll 1,9–2,9×, CPI 2,3–2,5× o normal em 15 min. |
| fato | Nenhuma de ~78 mil hipóteses direcionais passou em FDR + validação; placebo ≈ 0. |
| fato | Esperar o alvo sem stop teve, no pior caso observado, −R$ 4.720 por contrato de WIN. |
| inferência | Não há efeito direcional por horário, abertura, gap, VWAP, sequências, calendário ou notícias maior que ~0,2–0,3 dp por operação em 2,7 anos. |
| inferência | O fluxo (delta) do WIN reverte no minuto seguinte, não explorável após custo. |
| hipótese | O momentum da abertura do WIN é maior sem horário de verão nos EUA (3 invernos, n=189). |
| hipótese | O efeito de ~1 tick de COMPRA no fim da tarde do WDO reflete deriva intradia do dólar; exigiria spread < 0,5 pt. |
| hipótese | Gaps mais longos fecham mais rápido que o passeio aleatório por reversão de excesso de abertura. |

## 13. Limitações, análises inconclusivas e próximos passos

- **Amostra:** 2,7 anos (673–676 pregões), 3 invernos dos EUA, um ciclo eleitoral (05/10/2026: gap +9,2% no WIN e −4,9% no WDO, os dois dias seguintes abriram tarde no WDO).
- **Série contínua sem ajuste:** distâncias em pontos incluem o efeito de nível de preço (WIN +60%). Rolagem excluída apenas nas janelas que a atravessam.
- **Custos reais não conhecidos:** corretagem e emolumentos não incluídos; spread medido apenas nos últimos meses (a média de ticks do WIN, ~21 pts, é bem maior que o mínimo de 5 pts).
- **Entrada na abertura do minuto** é estimativa de trajetória; execução real depende de latência e fila.
- **Fluxo e book:** WIN 47 dias, WDO 13 dias, book 1 sessão → insuficiente. O coletor continua gravando (contratos específicos); reanalisar com ≥ 60 dias de WDO e ≥ 10 sessões de book.
- **Não analisado por falta de dados:** efeito dos leilões (abertura e fechamento), pregão estendido após 18:00, ações (PETR4, VALE3 etc.: não coletadas), opções, dividendos/proventos.
- **Coletor:** a abertura/fechamento (09:00–18:00) que aparece nas colunas `session`, `min_to_close` do CSV vem do valor padrão porque o terminal não informa as sessões; o fechamento real é 18:25 (WIN) / 18:30 (WDO). Corrigir `InpFallbackCloseBRTMin` exige reiniciar o EA (os dados gravados não são afetados por este relatório, que recalculou horários a partir de `server_time`).
- **Próximos passos recomendados (critérios de falsificação):** (1) registrar daqui em diante, como previsão pré-declarada, a regra OR 15 min SEGUIR no WIN com custo 10 pts; reavaliar com ≥ 250 dias novos (hoje o efeito de ~0,13 desvio exigiria ~230–400 dias para t ≥ 2). Falsifica se o resultado médio for ≤ 0 ou se t < 1 após 250 dias. (2) Reanalisar o WDO no fim da tarde com custo real de execução. (3) Reavaliar fluxo e book quando houver ≥ 60 dias de contrato líquido.

## 14. Reanálise no formato das tabelas do ouro (critério estável, grades M1 a H1, espera sem temporizador, condições)

Pedido do usuário: análise completa como a do XAUUSD, sem restringir a M1 nem a um temporizador, com lucros mínimo, médio e alto adequados à B3. Documentos gerados: `docs/relatorios/WIN-TABELA-COMPLETA-2026-10-20.docx` e `docs/relatorios/WDO-TABELA-COMPLETA-2026-10-20.docx` (regra e como ler, resumo por grade com placebo, candidatos mais próximos, espera do alvo, condições intraday e tabelas completas das grades de 15, 30 e 60 min). CSV completos das grades de 1 e 5 min em `mba/b3/tabela/`.

**Critério estável do ouro:** média líquida > 0 na descoberta e na validação, t ≥ 2,5 e ≥ 1,65, e média > 0 em todos os anos. O alvo é tocado pela máxima/mínima da barra (o take bate mesmo que a vela recue e feche abaixo do alvo, como no seu exemplo).

**Horário puro (entrada por horário, qualquer grade) e espera do alvo:**

| ativo | grade | testes (horário × lado × alvo) | passam no critério estável | placebo (média) |
|---|---|---|---|---|
| WIN$N | 1 min | 12.264 | 0 | 0,5 |
| WIN$N | 5 min | 2.472 | 0 | 0,1 |
| WIN$N | 15 min | 840 | 0 | 0,0 |
| WIN$N | 30 min | 432 | 0 | 0,0 |
| WIN$N | 60 min | 216 | 0 | 0,0 |
| WIN$N | espera 1 pregão (grade 15) | 840 | 0 | 0,0 |
| WDO$N | 1 min | 11.242 | 0 | 0,0 |
| WDO$N | 5 min | 2.266 | 0 | 0,0 |
| WDO$N | 15 min | 770 | 0 | 0,0 |
| WDO$N | 30 min | 396 | 0 | 0,0 |
| WDO$N | 60 min | 198 | 0 | 0,0 |
| WDO$N | espera 1 pregão (grade 15) | 770 | 0 | 0,0 |

- **Fato:** nenhuma combinação de horário × lado × alvo (lucro mínimo, médio ou alto) passa no critério estável em nenhuma grade (M1, M5, M15, M30, H1), nem saindo por temporizador (17:55), nem esperando o alvo sem temporizador por até 10 pregões. O horário sozinho, sem condição, não tem padrão estável na B3 nos 2,7 anos analisados. É coerente com a sua observação de que o temporizador/horário sozinho é fraco.


**Condições intraday (vela fechada de M1, M5, M15, M30 ou H1 + 135–150 condições sozinhas e em pares: padrão da vela, estrutura, volatilidade, multi-timeframe, níveis do dia, volume, notícias, hora, dia da semana; saídas por alvo mínimo/médio/alto: com temporizador 17:55, esperando 1 pregão e esperando 3 pregões):**

| ativo | timeframe | eventos | hipóteses | estáveis (real) | placebo (média) | placebo (máx.) | rodadas do placebo |
|---|---|---|---|---|---|---|---|
| WDO$N | M1 | 344.691 | 305.860 | 799 | 710 | 1.192 | 6 |
| WDO$N | M5 | 35.882 | 227.970 | 780 | 730 | 1.274 | 30 |
| WDO$N | M15 | 22.984 | 258.523 | 509 | 349 | 625 | 30 |
| WDO$N | M30 | 11.486 | 215.337 | 347 | 235 | 372 | 30 |
| WDO$N | H1 | 5.408 | 158.077 | 243 | 182 | 306 | 30 |
| WIN$N | M1 | 342.799 | 306.130 | 589 | 544 | 789 | 6 |
| WIN$N | M5 | 35.779 | 232.350 | 1.329 | 1.334 | 2.766 | 30 |
| WIN$N | M15 | 22.882 | 258.170 | 470 | 558 | 888 | 30 |
| WIN$N | M30 | 11.435 | 219.880 | 406 | 500 | 813 | 30 |
| WIN$N | H1 | 5.384 | 158.780 | 302 | 352 | 591 | 30 |

O placebo troca os dias (as condições de um dia recebem os resultados de outro dia no mesmo horário) e roda o mesmo critério: é o que o acaso entrega. Um primeiro placebo (embaralhar dentro do dia) foi descartado porque preserva a relação “vela de alta → dia de alta” e supera o real; o de troca de dias é calibrado.

- **WIN:** o número de combinações “estáveis” reais é igual ou MENOR que o do placebo em todos os timeframes (M1 589 vs 544; M5 1.329 vs 1.334; M15 470 vs 558; M30 406 vs 500; H1 302 vs 352): as condições combinadas não carregam informação além do acaso.
- **WDO:** o real fica acima da média do placebo em M1 (799 vs 710), M15 (509 vs 349), M30 (347 vs 235) e H1 (243 vs 182), mas dentro do máximo do placebo em quase todos (M15 máx. 625; M30 máx. 372; H1 máx. 306; M1 máx. 1.192 com 6 rodadas). O excesso vem de **VENDA esperando o alvo (1 a 3 pregões) em regime de estrutura multi-timeframe de alta que reverte** (mtf_H1=BULLISH, mtf_H4=BREAK_UP, mtf_D1=BREAK_DOWN, sexta/quinta), com alvos pequenos (2–10 pts), 95–99% de acerto e média líquida de +1 a +4 pts por operação (R$ 10 a R$ 40 por contrato). **Hipótese:** reversão do dólar dentro de uma faixa (R$ 5,0–6,2) ao longo do período, ou simples regime/deriva (o dólar caiu em 2025–2026); sem teste adiante não dá para separar.
- **Risco do que o WDO mostra:** com acerto de 95–99% e sem stop, a média positiva vem de muitos ganhos pequenos contra poucas perdas grandes; o pior resultado de uma entrada no estudo de espera chegou a −R$ 3,3 mil por contrato e a pior excursão contra a posição a R$ 5,0 mil (seção 7).

**Teste adiante (o único realmente fora da amostra):** a lista de candidatos foi congelada em 20/10/2026 (`docs/relatorios/mba/b3/forward/candidatos_congelados_2026-10-20.csv`) e `tools/mba/mba_b3_forward.py` avalia cada regra apenas com pregões posteriores a 19/10/2026, conforme o coletor continua gravando. Se as regras continuarem positivas no futuro, deixam de ser suspeitas; se voltarem ao placebo, eram regime/acaso.

### 14.1 Seus custos e alvos em R$ (escada de lucro líquido de R$ 20 / 50 / 100 / 200)

Modelo informado pelo usuário: WIN R$ 0,20 por ponto, tick 5 pts, taxas ~R$ 0,50 (2,5 pts), alvo de R$ 20 líquidos = 105 pts; WDO R$ 10 por ponto cheio, tick 0,5, taxas R$ 1,20–1,50 (0,135 pt), alvo de R$ 20 líquidos = 2,5 pts. Escada de alvos líquidos de R$ 20 / 50 / 100 / 200: WIN 105 / 255 / 505 / 1.005 pts; WDO 2,5 / 5,5 / 10,5 / 20,5 pts, somada à grade anterior. Refiz tabela por horário (grades de 1 a 60 min), espera do alvo e condições (M5 a H1) em dois cenários: **A = só as taxas** (WIN 2,5 pts; WDO 0,135 pt) e **B = taxas + 1 tick de entrada a mercado** (WIN 7,5 pts; WDO 0,635 pt). O custo anterior (10 pts / 1,0 pt) era mais pesado do que o seu modelo; os resultados abaixo usam o seu.

| cenário | ativo | família | testes | estáveis (real) | placebo (média) |
|---|---|---|---|---|---|
| A | WIN$N | horario 1min | 10.220 | 2 | 2,6 |
| A | WIN$N | horario 5min | 2.060 | 0 | 0,7 |
| A | WIN$N | horario 15min | 700 | 0 | 0,2 |
| A | WIN$N | horario 30min | 360 | 0 | 0,1 |
| A | WIN$N | horario 60min | 180 | 0 | 0,0 |
| A | WIN$N | espera 1 pregao (15min) | 700 | 0 | 0,1 |
| A | WIN$N | condicoes M5 | 464.700 | 3.205 | 3.293,0 |
| A | WIN$N | condicoes M15 | 516.340 | 1.168 | 1.432,0 |
| A | WIN$N | condicoes M30 | 439.760 | 979 | 1.291,0 |
| A | WIN$N | condicoes H1 | 317.560 | 785 | 912,0 |
| A | WDO$N | horario 1min | 10.220 | 33 | 38,2 |
| A | WDO$N | horario 5min | 2.060 | 6 | 8,2 |
| A | WDO$N | horario 15min | 700 | 1 | 2,2 |
| A | WDO$N | horario 30min | 360 | 0 | 0,5 |
| A | WDO$N | horario 60min | 180 | 0 | 0,3 |
| A | WDO$N | espera 1 pregao (15min) | 700 | 1 | 0,4 |
| A | WDO$N | condicoes M5 | 455.940 | 6.154 | 6.042,0 |
| A | WDO$N | condicoes M15 | 517.045 | 4.013 | 3.201,0 |
| A | WDO$N | condicoes M30 | 430.666 | 3.049 | 2.398,0 |
| A | WDO$N | condicoes H1 | 316.147 | 1.764 | 1.587,0 |
| B | WIN$N | horario 1min | 10.220 | 1 | 0,5 |
| B | WIN$N | horario 5min | 2.060 | 0 | 0,2 |
| B | WIN$N | horario 15min | 700 | 0 | 0,0 |
| B | WIN$N | horario 30min | 360 | 0 | 0,0 |
| B | WIN$N | horario 60min | 180 | 0 | 0,0 |
| B | WIN$N | espera 1 pregao (15min) | 700 | 0 | 0,0 |
| B | WIN$N | condicoes M5 | 464.700 | 2.500 | 2.619,0 |
| B | WIN$N | condicoes M15 | 516.340 | 863 | 1.099,0 |
| B | WIN$N | condicoes M30 | 439.760 | 701 | 981,0 |
| B | WIN$N | condicoes H1 | 317.560 | 566 | 671,0 |
| B | WDO$N | horario 1min | 10.220 | 0 | 0,1 |
| B | WDO$N | horario 5min | 2.060 | 0 | 0,0 |
| B | WDO$N | horario 15min | 700 | 0 | 0,0 |
| B | WDO$N | horario 30min | 360 | 0 | 0,0 |
| B | WDO$N | horario 60min | 180 | 0 | 0,0 |
| B | WDO$N | espera 1 pregao (15min) | 700 | 0 | 0,0 |
| B | WDO$N | condicoes M5 | 455.940 | 2.202 | 1.876,0 |
| B | WDO$N | condicoes M15 | 517.045 | 1.480 | 942,0 |
| B | WDO$N | condicoes M30 | 430.666 | 1.125 | 718,0 |
| B | WDO$N | condicoes H1 | 316.147 | 699 | 500,0 |

**Condições: real contra o máximo do placebo (20 rodadas por célula):**

| cenário | ativo | timeframe | estáveis (real) | placebo (média) | placebo (máx.) | real / placebo |
|---|---|---|---|---|---|---|
| A | WDO$N | M5 | 6.154 | 6.042 | 8.121 | 1,02 |
| A | WDO$N | M15 | 4.013 | 3.201 | 4.076 | 1,25 |
| A | WDO$N | M30 | 3.049 | 2.398 | 2.995 | 1,27 |
| A | WDO$N | H1 | 1.764 | 1.587 | 1.961 | 1,11 |
| A | WIN$N | M5 | 3.205 | 3.293 | 6.679 | 0,97 |
| A | WIN$N | M15 | 1.168 | 1.432 | 2.291 | 0,82 |
| A | WIN$N | M30 | 979 | 1.291 | 2.142 | 0,76 |
| A | WIN$N | H1 | 785 | 912 | 1.502 | 0,86 |
| B | WDO$N | M5 | 2.202 | 1.876 | 3.263 | 1,17 |
| B | WDO$N | M15 | 1.480 | 942 | 1.658 | 1,57 |
| B | WDO$N | M30 | 1.125 | 718 | 1.099 | 1,57 |
| B | WDO$N | H1 | 699 | 500 | 724 | 1,40 |
| B | WIN$N | M5 | 2.500 | 2.619 | 5.502 | 0,95 |
| B | WIN$N | M15 | 863 | 1.099 | 1.837 | 0,79 |
| B | WIN$N | M30 | 701 | 981 | 1.714 | 0,71 |
| B | WIN$N | H1 | 566 | 671 | 1.179 | 0,84 |

- **Fato:** com os seus custos o horário puro continua sem padrão: WIN 0 a 2 horários passam (placebo 0 a 2,6) e WDO 0 a 33 (placebo 0 a 38), quase todos de alvo mínimo (WIN: COMPRA 12:29 e 12:41 de 50 pts, 96% de acerto, +24 pts = R$ 4,9; WDO: 1 pt, 93–99% de acerto, +0,3 a +0,65 pt = R$ 3 a R$ 6,5 por contrato; dois de 2,5 pts) e no nível do placebo. A espera do alvo também fica no placebo.
- **WIN:** o real é igual ou menor que o placebo em todos os timeframes e nos dois cenários (real/placebo de 0,71 a 0,97).
- **WDO:** o real é maior que a média do placebo e a vantagem cresce com o custo: cenário B, M15 1,57×, M30 1,57× (real 1.125 contra máximo do placebo 1.099: acima de todas as 20 rodadas), H1 1,40× (699 contra máx. 724), M5 1,17×. **Inferência:** há algum conteúdo informativo nas condições do WDO em M15–H1, que continua com custo maior, mas só M30 excede todos os placebos; é um sinal fraco. Vem de venda esperando o alvo em regime multi-timeframe (seção 14).
- **Alvos que você descreveu:** WIN 105 pts em grade de 15 min (cenário A): 16 de 70 combinações têm média positiva na descoberta e na validação; a melhor é VENDA às 14:45 (84,4% de alvo, +16,9 pts = R$ 3,4 por operação, positiva em 2024, 2025 e 2026, mas com t baixo e % p/ empatar de 81,3%). WDO 2,5 pts: 24 de 70 positivas nos dois trechos (ex.: COMPRA 09:30, 94,4%, +0,58 pt = R$ 5,8). O ganho médio por operação é pequeno frente à perda dos dias sem alvo (ex.: WIN COMPRA 12:29 de 50 pts: perda média de −595 pts nos dias sem alvo e pior dia de −1.467 pts = R$ 293).

## 15. Arquivos e reprodução

Scripts (`tools/mba/`): `mba_b3_load.py` (consolida candles) → `mba_b3_prep.py` (matrizes dia×minuto, exclusões, rolagem, spread) → `mba_b3_slots.py`, `mba_b3_horizon.py`, `mba_b3_windows.py` (varreduras) → `mba_b3_profile.py`, `mba_b3_regime.py`, `mba_b3_nyclock.py` (perfil/alcance, relógio de NY) → `mba_b3_struct.py`, `mba_b3_extra.py`, `mba_b3_streak_deepdive.py`, `mba_b3_streak_first.py`, `mba_b3_opening_check.py` (estruturais) → `mba_b3_wait.py`, `mba_b3_wait_signflip.py` (espera sem stop) → `mba_b3_calendar.py`, `mba_b3_news.py`, `mba_b3_flow.py` → `mba_b3_tabela.py`, `mba_b3_espera.py`, `mba_b3_cond.py`, `mba_b3_docx.py` (formato do ouro) → `mba_b3_forward.py` (teste adiante), `mba_b3_run_custos.sh` (cenários de custo do usuário) → `mba_b3_verify.py` (verificação independente) → `mba_b3_report.py` (este relatório).
Saídas: `docs/relatorios/mba/b3/{auditoria,slots,windows,nyclock,profile,regime,struct,extra,wait,calendar,news,flow,tabela,espera,cond,cond_m1,custos,forward,logs}/`. Dados de origem: `Common\Files\MarketBehaviorAnalyzer_B3\Clear__XP_Investimentos_CCTV\{WIN$N,WDO$N,WINZ26,WDOX26}\LIVE\` (schema B3-1; não alterados). Cutoff de análise: 19/10/2026 (último pregão completo; a coleta segue ao vivo).
