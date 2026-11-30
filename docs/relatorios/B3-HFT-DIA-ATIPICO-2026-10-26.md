# MicroMomentum B3 v1.12 — dia atípico de 26/10/2026 (WIN e WDO): desempenho e aprendizados

Fontes: `trades.csv`, `bars.csv`, `params.csv` e `events.csv` das sessões de 26/10 (WINZ26 magic 3001, WDOX26 magic 3002, pasta `MQL5/Files/MicroMomentum_B3`) e ticks gravados pelo MBA (replay com `tools/mba/mba_b3_calib.py`, latência 50 ms, taxas WIN R$ 0,50/WDO R$ 1,35). Nenhuma versão do EA foi alterada. CSVs de trade: `docs/relatorios/mba/b3/calib/LIVE_*_20261026_trades.csv`.

## O dia (fato)
WIN: 177.215 às 09:05 → mínima 166.790 (~09:40, −5,9% em 35 min) → 177.000 às 12:00 → máxima 180.490 (16:30). Range de 30 min máximo 10.425 pts (nos 8 dias anteriores o máximo foi 2.435; mediana 840). WDO: 5.430 às 09:05 → 5.610 (+3,3%) → 5.380 às 18:00; range de 30 min máximo 107 pts (antes: 28; mediana 10,5). Spread do WIN p99 40 pts (antes ≤ 15 em 99% do tempo).

## Desempenho ao vivo (demo, 1 contrato)
| | WIN (2 posições, v1.12) | WDO (1 posição, v1.12) |
|---|---|---|
| trades | 615 (6 perdas) | 179 (1 perda) |
| líquido do dia | **+R$ 3.262** | **+R$ 815** |
| fechamentos manuais | 2 × −R$ 1.813 = −R$ 3.621 | 1 × −R$ 1.580 |
| restante (613 e 178 trades) | +R$ 6.883 | +R$ 2.395 |
| desse restante, TP do servidor em < 300 ms (artefato da demo) | 104 trades, +R$ 2.656 (39%) | 48 trades, +R$ 720 (30%) |
| restante sem os TPs instantâneos | +R$ 4.227 | +R$ 1.675 |
| equity mínimo (realizado + flutuante) | −R$ 3.703 às 12:08 | −R$ 1.120 às 12:09 |
| equity final | +R$ 3.262 | +R$ 815 |
Saídas WIN: trailing 403 trades (+R$ 3,9 em média), TP por pontos 72 (+R$ 27,8), TEMPO_MAX 18 (+R$ 9,9). Duração mediana de segundos; 2 trades acima de 30 min (os manuais).

## O que aconteceu (fato)
1. **Entradas nos extremos de um regime anormal.** WIN: venda às 09:40:43 (166.815) e 09:41:35 (166.855), a mínima do dia; depois o preço subiu +11.000 pts, os dois trades foram a −9.065 pts (−R$ 1.813 cada) e nunca tocaram o TP. WDO: compra às 10:17:52 em 5.609, a máxima do dia (5.610); −158 pts (−R$ 1.580). No instante da entrada, o range de 30 min estava em 10.425 pts (WIN, 12× a mediana) e 60 pts (WDO, 6×); o range do M1 do WIN estava em 635 pts (percentil 100 dos 8 dias).
2. **Os trades presos congelaram o EA.** WIN (2 slots): 2 vendas presas = zero entradas de 09:41 a 12:06 (2 h 25 min). WDO (1 slot): zero entradas de 10:18 a 12:06 (1 h 48 min).
3. **O fechamento manual às 12:06 foi a defesa.** Depois dele o WIN fez +R$ 6.965 em 4,6 h e o WDO +R$ 2.395. No replay do mesmo dia sem intervenção, as posições nunca saem: WIN −R$ 2.061 (1 posição, 12 trades) ou −R$ 4.168 (2 posições, 17 trades) e WDO −R$ 1.976 (1 trade), todos marcados no fim do dia.
4. **Fora desse período o EA se comportou como nos dias normais**, com mais sinais (WIN 88 trades/h, contra ~11/h) porque a volatilidade gera mais impulsos.

## O que dá para aprender / melhorar (hipóteses para teste; nada implementado)
- **Freio de regime por volatilidade (candidato forte).** Não entrar quando o range dos últimos 30 min passa de ~3× o máximo "normal": no replay do WIN, limite 3.000 pts: os 8 dias normais ficam **idênticos** (712 trades, +R$ 2.141) e 26/10 passa de −R$ 2.061 para +R$ 299 (136 trades, pior trade −R$ 624); limite 5.000: −R$ 744; 8.000: −R$ 327; 2.000 já mexe nos dias normais (+R$ 234). WDO: a entrada do trade preso já estava dentro da janela, o freio por range de 30 min (30–55) não mudou o dia (1 trade, −R$ 1.976); 20 pts reduz os dias normais para +R$ 261. **Só um evento extremo na amostra:** serve de hipótese, não de calibração.
- **Cauda real ≫ cauda do replay.** O pior trade do replay (8 dias) era −R$ 344 no WIN; no dia atípico foram −R$ 1.813 por posição e −R$ 3.703 de equity com 2 contratos. O tamanho de lote e a quantidade de posições precisam caber nesse cenário, não no dos 8 dias.
- **Slot ocupado é o ponto fraco do desenho sem stop.** Com 2 posições o WIN ficou 2 h 25 min parado; com 1 posição o WDO ficou 1 h 48 min. Qualquer saída para posição presa (liberar o slot sem fechar, ou hedge) mexe em risco e precisa de decisão explícita.
- **30–39% do ganho bruto vem de TPs instantâneos da demo** (`TP_SERVIDOR_SUSPEITO`). O resultado real esperado é menor que o painel; o marcador da v1.10+ separa isso.
- **Não há evidência nova de que operar a favor/contra TF maior ajude**; o dia atípico não muda isso.

## Correção de leitura e aprendizados de entrada (26/10 como dia fora da amostra)
**Leitura corrigida:** o fechamento manual das 12:06 foi um teste de estresse deliberado do usuário (não uma "defesa" que o EA precisasse). Resultado do teste: sem erros (0 `ERROR`/`WARN` no dia), estado e cooldown corretos depois de `MANUAL_TERMINAL`, nova entrada 2–4 s depois da liberação dos slots, e recuperação de +R$ 6.965 (WIN) e +R$ 2.395 (WDO) nas 4,6 h seguintes. A correção da v1.12 (P/L do dia conta saída manual) bate com o `trades.csv`.
**Entrada, replicação fora da amostra** (sinais 1/s, barreiras TP vs adversa; 8 pregões × 26/10; AUC < 0,5 = "maior valor, menos entrada errada"):
- **Replica nos dois regimes (WDO):** espaço até a zona fresca oposta M5 (AUC 0,416 → 0,405; p < 0,001 em 26/10, n = 581), espaço até a borda do range de abertura (0,474 → 0,463; p < 0,001) e já estar fora do range de abertura na direção (0,511 → 0,522; p = 0,002). No WIN a zona enfraquece (0,426 → 0,486, n = 451, não significativo).
- **Inverte com o regime (WIN):** "já andou na direção" (deriva de 5 e 15 min) era sinal de entrada errada nos 8 dias normais (AUC 0,53) e foi o contrário no dia de tendência/reversão em V (0,476–0,477; p ≤ 0,003). Um veto fixo por extensão erraria em um dos dois regimes.
- **Não sustenta em nenhum:** spread, ticks/s, volume, número redondo (WIN), fluxo agressor isolado.
**Mas entrada "melhor" não vira P&L melhor.** Vetar por zona oposta (slots livres, 8 dias): WIN −R$ 176 a −R$ 4.100 contra a base; WDO −R$ 7.200 a −R$ 13.600. Impulso mínimo maior: WIN 70 pts rende +R$ 524 em 26/10 (1 posição) mas só +R$ 378 nos 8 dias (contra +R$ 2.141 com 50), WDO 2,5–3 pts fica próximo de zero. O resultado de cada dia depende de **qual impulso fica preso** (um único trade decide −R$ 2 mil ou +R$ 1,6 mil no replay), não da qualidade média das entradas.
**O limite de slots é o regulador real de risco.** Replay de 26/10 com slots ilimitados (30): WIN −R$ 19.655 (1.188 trades, 97,7% de acerto) e WDO −R$ 51.143 (139 trades): mercado em tendência acumula posições presas. Com 1 slot, o dano máximo foi um trade (−R$ 1.580 no WDO).
**Volatilidade paga mais por trade:** depois das 12:06 o WIN fez +R$ 11,3 por trade (R$ 8,4 sem TPs instantâneos) contra +R$ 3,0 nos 8 dias; mais impulsos por hora e alvos maiores atingidos.
**Próximo passo sem mexer na lógica:** gravar no `trades.csv`, no instante da entrada, as variáveis testadas (range M1/5/30 min, espaço até zona/range de abertura, deriva 5/15 min), para analisar os próximos dias com os valores exatos que o EA viu. Só telemetria; exige versão nova.
