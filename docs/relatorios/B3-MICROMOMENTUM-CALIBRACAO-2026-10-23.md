# MicroMomentum B3 v1.10 — diagnóstico da demo e calibração do ataque (2026-10-23)

Dados: CSVs e log da demo ao vivo (WINZ26 21–23/10; WDOX26 só pelo log do Experts) e replay em ticks reais gravados pelo MBA (14–23/10/2026, 8 pregões, 09:05–17:50, ticks cruzados removidos, latência 50 ms, taxas do usuário: WIN 2,5 pts, WDO 0,135 pt). Motor: `tools/mba/mba_b3_calib.py` (+ `mba_b3_calib_report.py`, `mba_b3_signal_fwd.py`). Tabelas em `docs/relatorios/mba/b3/calib/`.

## 1. O que o CSV e o log da demo mostram (fatos)
- **O WDO não gravou CSV**: `InpTelemetryRoot` ficou com espaço no fim, o caminho vira `MicroMomentum_B3 \WDOX26_3002\...` e o `FileOpen` falha (err 5022). A análise do WDO veio das linhas `POSITION_CLOSED` do log. Corrigido na v1.10 (a pasta é aparada).
- **O recuo (recoil) nunca disparou**: no WIN ao vivo (TP R$ 15 = 75 pts, recoil de 50 pts com lucro mínimo R$ 8 = 40 pts) houve 0 saídas RECOIL em 55 trades. A regra pedia lucro atual > 40 pts e recuo ≥ 50 pts do pico; como o TP fecha em 75, isso exige estar em +25 pts e +40 pts ao mesmo tempo. O lucro de pico (MFE de +20 a +65 pts) era devolvido até o ESCAPE (≈ R$ 0 a 2), com MAE médio de −83 pts.
- **TP_SERVIDOR em milissegundos é artefato do servidor demo**: 14 trades do WIN e 8 do WDO fecharam o TP em 2–250 ms com MFE visto pelo EA ≤ 0 (ex.: +75 pts em 11 ms; WDO +1,5 pt em 2 ms). Cotações cruzadas (ask < bid) disparam o TP. A demo inflou o resultado (cerca de R$ 190 no WIN e R$ 130 no WDO). A v1.10 marca esses fechamentos como `TP_SERVIDOR_SUSPEITO`.
- **Velocidade do EA**: `ontick_medio_us` de 5–15 µs parado e `decide_us` de 26–110 µs; os picos de 54–117 ms em `ontick_max_us` são a ordem síncrona. A ordem leva 12–330 ms (mediana ~35–50 ms; ping 15,7 ms). O EA não é o gargalo; a viagem até a corretora é.
- O WDO ao vivo usou impulso de 1 pt (4 ticks de 0,5 em 1 s) e bateu a meta diária de R$ 100 em 3–10 minutos.

## 2. O sinal de impulso não tem direção própria (fato, replay)
Seguindo o sinal e descontando o custo, o retorno médio é negativo em todos os horizontes (WIN impulso 50/1000 ms: −7 a −13 pts de 0,25 s a 30 s; WDO: −0,5 a −1,7 pts). MAE e MFE crescem juntos (em 30 s, 63% dos sinais passam 50 pts contra e 70% passam 25 pts a favor). O resultado positivo do EA vem do **formato do pagamento** (alvo pequeno, sem stop, ganhos frequentes e cauda de perda rara e pesada), não de previsão de direção. Calibrar melhora o formato; não cria vantagem direcional.

## 3. Calibração (replay, 8 pregões, 1 contrato)
| | n | total | médio | pior trade | pior dia | dias + |
|---|---|---|---|---|---|---|
| WIN atual (impulso 50/1000, TP 75, recoil 50/40) | 499 | +R$ 1.252 | +2,51 | −432 | −148 | 7/8 |
| **WIN v1.10 (TP 80, recoil arma +20, recua 15 do pico)** | 623 | **+R$ 1.582** | +2,54 | **−208** | **+24** | **8/8** |
| WIN sem recoil | 483 | +R$ 1.126 | +2,33 | −432 | −148 | 7/8 |
| WDO atual (impulso 1/1000, TP 1,5) | 123 | −R$ 326 | −2,65 | −366 | −342 | 3/8 |
| **WDO v1.10 (impulso 2/500, TP 1,5, recoil arma +0,5 recua 0,5)** | 50 | **+R$ 282** | +5,65 | **−26** | +20 | **8/8** |
| WDO impulso 1,5/500 (mesmo recoil) | 117 | −R$ 68 | −0,58 | −311 | −246 | 4/8 |

Leitura: a diferença média por dia contra o "atual" é +R$ 41 (WIN) e +R$ 76 (WDO), com IC95 por dia que **inclui zero** ([−67; +168] e [−45; +201]). O que muda de forma consistente é a **cauda**: pior trade de −R$ 432 para −R$ 208 (WIN) e de −R$ 366 para −R$ 26 (WDO), e 8/8 dias positivos. O recoil rearmado pelo pico corta os trades que viravam presos.
- **WIN**: a região impulso 40–70 / janela 500–1000 ms é uma planície ruidosa (totais de +380 a +990 sem relação limpa com o parâmetro); mantive 50/1000. TP maior (80–105) rendeu mais que 40–50. O recoil rearmado ajudou na entrada 50/1000 e piorou em 40/500 e 70/1000: **sensível**, não generalizar.
- **WDO**: o sinal só aparece com impulso ≥ 2 pts; em 1 e 1,5 pt é ruído. São ~6 operações por dia, daí a sensação de lentidão: encurtar a janela de 1000 para 250–500 ms manteve o resultado (+R$ 231 a +287) e não aumentou a frequência. Latência de 50 vs 150 ms não mudou o WDO.
- **Cooldown** (250/500/1000/2000 ms): totais não monotônicos no WIN (+1.654, +686, +1.582, +517); mantive 1000 ms.

## 4. O que mudou na v1.10 (código)
`MicroMomentum_B3_v110.mq5` (base v1.00, que foi preservada): recoil só arma com lucro de pico ≥ `InpRecoilArmPts` e recua `InpRecoilPoints` do pico (opcional `InpRecoilPctPeak`); pontos fracionários (`InpTPPoints`, `InpRecoilPoints`, `InpMinPointsDisplacement`, `InpSLPoints` em double, necessário para WDO 0,5 e 1,5 pt); pasta de telemetria aparada; `TP_SERVIDOR_SUSPEITO`. Defesa (escape, metas, EOD, janela) intocada. Presets `MicroMomentum_B3_v110_WIN.set` e `_WDO.set`. Compilado: 0 erros, 0 avisos. **Não rodado em terminal nem no Strategy Tester** (terminal Clear em uso na demo).

## 5. Limites
8 pregões, um regime (volatilidade crescente do WIN); parâmetros ajustados sobre os mesmos dias que vi (sem fora da amostra independente); WDO com 50 operações. Replay sem fila nem rejeição de ordem, com TP do servidor assumido como ordem limite exata. Sem stop, a cauda real (trade preso de −R$ 349 e −R$ 68 manual na demo; MAE de até R$ 586 no tester) continua o risco dominante. A calibração não é prova de edge.

## 6. Trailing e recuo próximo; lucro mínimo; entrada por recuo (replay 14–23/10, WIN, sem escape, latência 50 ms)
Pedido: o recuo precisa fechar com lucro mínimo, trailing, e evitar entrada no topo. Motor `mba_b3_calib.py` (parâmetros `arm`, `recoil_pts`, `pct`, `lock_arm`/`lock_floor`, `pb_pct`/`pb_wait`); tabelas `docs/relatorios/mba/b3/calib/lock_lk*_resumo.csv`.
| WIN (400–657 trades) | total | médio | pior dia | dias + | dif. por dia vs v1.10 (IC95) |
|---|---|---|---|---|---|
| v1.10: arma +20 / recua 15 | +R$ 591 | +1,5 | −126 | 5/8 | — |
| recuo próximo: arma +12–15 / recua 6–8 | +R$ 1.303 | +2,2 | −161 | 5/8 | +89 [−43; +237] |
| **trailing: arma +15, recua max(6 pts, 40% do pico)** | **+R$ 1.552** | +2,4 | **−64** | 6/8 | **+120 [−7; +276]** |
| trailing 50% do pico | +R$ 1.609 | +2,4 | −93 | 6/8 | +127 [−19; +298] |
| piso de lucro mínimo (trava arm 20/piso 10 etc.) | +R$ 372 a +1.036 | 0,7 a 1,9 | até −172 | 3–5/8 | −27 a +56 (piora no piso mais baixo) |
| entrada por recuo do impulso (25–60%, espera 1,5–3 s) | −R$ 655 a +R$ 697 | −2,4 a +2,0 | até −327 | 1–5/8 | −156 a +13 (piora) |
WDO impulso 1: recuo 0,5/0,5 já é o mais próximo possível (1 tick); trailing por % do pico, piso de lucro e entrada por recuo não ajudam (entrada por recuo: −R$ 90 a −R$ 423).
Leitura: o recuo mais próximo e o trailing por fração do pico elevam o total (efeito dentro do ruído, IC inclui zero); 98–99% dos trades fecham no positivo com ganho médio de ~R$ 4,4, mas **a cauda não muda** (pior trade −R$ 333): um trade que entra no topo e nunca dá lucro não arma recuo nem trailing. Piso de lucro "fecha no mínimo" corta ganhos e não se sustenta. Esperar recuo para entrar piora o resultado no replay. Presets: `MicroMomentum_B3_v110_WIN_TRAILING.set` e `_TRAILING_SEMTRAVA.set` (só mudam `InpRecoilArmPts=15`, `InpRecoilPoints=6`, `InpRecoilPctPeak=40`; o código v1.10 já tem esses inputs).

## 7. Ordem pendente LIMIT (posicionamento) em vez de ordem a mercado (replay, 8 pregões)
Modelo do `PendPlace` do EA: LIMIT a `max(recuo mínimo, X% do impulso)` do preço atual (arredondado ao tick), expira em TTL, cancela se o preço fugir, TP anexado ao preço da ordem; fill assumido quando o preço toca o limite (otimista: sem fila). Base: mercado com trailing (WIN arma +15/recua 6/40% do pico; WDO 0,5/0,5), sem escape.
- **WIN**: mercado +R$ 1.552 (642 trades). Melhor LIMIT (20% do impulso, recuo mínimo 20 pts, TTL 1,5 s): +R$ 1.060 (408 fills), −R$ 62/dia (IC95 [−220; +90]); TTL 3 s e limites mais fundos: de −R$ 407 a +R$ 135. Pior trade continua −R$ 290 a −R$ 460 (a cauda não melhora).
- **WDO impulso 1**: mercado +R$ 451; todas as 12 variantes de LIMIT dão negativo (−R$ 89 a −R$ 547; 31 a 123 fills de 170 sinais).
Leitura: o limite melhora o preço de quem enche, mas perde os trades que continuam sem recuar (que são os que pagam) e enche justamente nos que seguem contra; o saldo é pior que mercado. Não ativei o posicionamento nos presets. A v1.10 mantém `InpPendEnable=false`.

## 8. Fechar com lucro mínimo depois de N segundos, nunca por tempo no negativo (replay 14–23/10)
`InpMaxHoldSec` + `InpEscapeMinMoney` (já existiam: `TEMPO_MAX` fecha quando o tempo passou e o líquido ≥ mínimo). Motor: `hold_s`, `hold_min_pts` (pts líquidos de custos).
- **WIN** (trailing; base +R$ 1.552): prazo 10–30 s piora ou empata (+R$ 1.058 a +1.588); **60 s com mínimo 5 pts líquidos: +R$ 1.773**, pior dia −60, 6/8 dias; 120 s: +R$ 1.783 a +1.858. 11–39% das saídas passam a ser por tempo.
- **WDO** (impulso 1; base +R$ 451): mínimo 0 pt piora muito (−R$ 710 a −R$ 2 por perder o recuo/TP que pagavam mais); mínimo 0,5 pt: 10–60 s +R$ 292 a +347; **120 s: +R$ 528**.
- **Não resolve a cauda:** os 8 trades negativos e o trade mais longo (310 min no WIN, 519 min no WDO) são os que nunca voltam ao lucro; o fechamento por tempo exige lucro e não age neles. "Não negativo" também não é garantido ao milissegundo: a ordem a mercado sai com latência e spread.
Presets: `MicroMomentum_B3_v110_WIN_TRAILING_TEMPO_SEMTRAVA.set` (60 s, líquido ≥ R$ 1,00) e `MicroMomentum_B3_v110_WDO_TRAILING_TEMPO_SEMTRAVA.set` (120 s, líquido ≥ R$ 5,00).

## 9. v1.11: TRAILING de lucro de verdade (2026-10-23, 16:50)
Reclamação: "perdeu o movimento" e "o trailing não existe no EA". Verificado nos CSVs/ticks:
- **16:21:22 o EA entrou comprado em 209.195 no começo do impulso (candle M1 de 215 pts) e saiu no TP de 80 pts às 16:21:57 (+R$ 16)**; o preço ainda andou mais. Não houve bloqueio (meta e stop estavam OFF): a entrada foi no primeiro tick elegível; o que cortou o ganho foi o **TP fixo de 80 pts**.
- **O "trailing" que eu dizia ter era só `InpRecoilPctPeak` dentro do recuo**, invisível no painel (mostrava `RECOIL 6.0`) e limitado pelo TP de 80: nunca podia carregar um movimento além de 80. Não era um trailing de verdade.
- v1.11: grupo de inputs próprio (`InpTrailEnable`, `InpTrailArmPts`, `InpTrailDistPts`, `InpTrailPctPeak`); quando ligado **substitui** o recuo fixo; motivo de saída `TRAILING` no CSV; o painel mostra `TRAIL 15.0/6.0/40%`; `params.csv` registra os 4 inputs. Compilado 0/0.
Replay (WIN, 14–23/10, 8 pregões, tempo 60 s/R$ 1 ligado, sem escape): TP 80 + trailing 40% = +R$ 1.772; **TP 160 + trailing 40% = +R$ 1.968** (30%: 1.747; 50%: 2.062; 60%: 1.313, penhasco); TP 120: 1.892; TP 250: 1.804; sem TP: 688 trades +R$ 2.107 (30%: 1.312, 50%: 1.683). Maior ganho por trade: R$ 15 (TP 80) → R$ 31 (TP 160) → R$ 160 (sem TP). Diferenças dentro do ruído; pior trade (−R$ 333) e pior dia (−R$ 60 a −R$ 71) iguais. Escolhi TP 160 + trailing 40% (longe do penhasco de 60%). WDO: TP maior não ajuda (TP 1,5 +R$ 528; TP 3 a 5 com trailing +R$ 265 a +R$ 575, TP 5 com 30% −R$ 31): mantido TP 1,5 e trailing 0,5/0,5.
Presets nativos: `MicroMomentum_B3_v111_WIN_SEMTRAVA/_DEFESA.set` e `_WDO_SEMTRAVA/_DEFESA.set` (em `presets_nativo/`).

## 10. Conciliação demo ao vivo × replay (23/10/2026, WIN) — "o replay não bate com R$ 300 num pregão"
**Demo de hoje (trades.csv, 25 trades): líquido R$ 231**, não os R$ 325 do painel: (a) o painel e o P/L diário não contavam as saídas manuais/painel (deal com magic 0): o fechamento manual de −R$ 101 (−505 pts) e o `FECHAR TUDO` ficavam fora, por isso "23 trades, 100% de acerto"; corrigido na v1.12 (agora a saída conta se a entrada foi do EA); (b) **6 trades fecharam em < 300 ms (R$ 101)**: TP do servidor demo por cotação cruzada, não é mercado; sem eles R$ 130 em 19 trades; (c) a demo não cobra taxas.
**Replay do mesmo dia 23/10, por configuração** (taxas R$ 0,50): manhã (TP 75 + escape 8 s): **+R$ 436**; v1.10 (TP 80, recuo 20/15, escape): −R$ 88; v1.11 sem trava (TP 160, trailing 40%, tempo 60 s): **−R$ 50**; v1.11 + escape: −R$ 122. Soma de 8 pregões: manhã +R$ 1.340; v1.10 +R$ 1.282; v1.11 sem trava +R$ 1.946; v1.11 + escape +R$ 1.322. Por dia a variação é grande (−R$ 148 a +R$ 662); R$ 300 em um pregão é normal dentro dessa faixa (média ~R$ 165–243 por dia).
Conclusão: **a v1.11 sem trava ganha mais na soma de 8 dias mas perdeu no dia de hoje**, o dia com a posição presa (compra no topo 209.340, −505 pts, 31 min). Nos 8 dias a diferença entre configurações é dominada por 2–3 dias e pelo trade preso; não dá para afirmar qual configuração é melhor com esta amostra. O escape (manhã/D) resolve trades presos em dias como hoje e custa ganho em dias de tendência.

## 11. Fidelidade do replay contra a demo (23/10, `tools/mba/mba_b3_fidelity.py`)
Para cada trade real, o replay simula a saída a partir da **mesma entrada** (hora e preço reais) com os parâmetros da sessão (`params.csv`) e compara (log `logs/fidelidade_replay_20261023.txt`). Dos 21 trades comparáveis, 15 batem em ±15 pts. Os TP_POINTS reais batem em duração com o simulado (5,2 s/5,2 s; 125,3/125,3; 34,1/34,0; 13,7/13,5) e o saldo real foi maior que o simulado onde a ordem a mercado pegou preço melhor (+145 e +90 pts contra TP 80). Os que divergem são os TP do servidor em milissegundos (artefato da demo), 09:00 com config antiga e saídas manuais (não simuláveis).
**Trade preso das 15:29 (compra em 209.340, TP 80):** nos ticks, o pico foi **+50 pts às 15:30:36** (nunca +80), o pior −600 às 16:00:14, e às 16:32 estava −165. **O TP de 80 não foi atingido em 63 minutos**. Naquela sessão o recuo estava desligado (`InpRecoilEnable=false`, problema dos presets simples); com o trailing da v1.11 (arma +15, recua 6 pts ou 40% do pico) a posição teria fechado com lucro por volta de 15:31.

## 12. Fechamento por tempo: depois de 120 s, fecha com R$ 5 líquidos ou mais (v1.12)
Novo input próprio `InpMaxHoldMinMoney` (R$ 5,00): `TEMPO_MAX` fecha quando o tempo passou e o líquido ≥ esse valor, **sem teto** (sai no primeiro tick com R$ 5 ou mais). Antes dividia o `InpEscapeMinMoney` com o escape; agora o escape não muda. Presets v1.12: `InpMaxHoldSec=120`, `InpMaxHoldMinMoney=5.0`.
Replay (14–23/10, TP 160 + trailing 40%, sem escape): WIN sem tempo +R$ 2.086; 120 s com R$ 5 (25 pts líquidos) **+R$ 2.090** (6% das saídas); com R$ 1: +R$ 1.972; com R$ 3: +R$ 1.822; 180 s/R$ 5: +R$ 2.065; 60 s/R$ 5: +R$ 2.165. WDO (impulso 1): sem tempo +R$ 451; 120 s com R$ 5 (0,5 pt) **+R$ 528**; com R$ 2 ou R$ 3: −R$ 2 (perde o recuo/TP que pagavam mais); 180 s/R$ 5: +R$ 493. R$ 5 é neutro no WIN e melhor no WDO; valores menores pioram. O trade preso (nunca volta ao lucro) continua fora do alcance dessa regra.

## 13. "Velas fortes sem operação", WDO preso e entrada no topo do M1 (replay 14–23/10, v1.12)
**Por que não operou nas velas fortes (WIN, range M1 ≥ 150 pts: 1.479 velas):** 73% (1.080) já tinham uma posição aberta (um único slot ocupado por trades presos, até 310 min), 22% (332) tiveram entrada, 4% (61) não tiveram impulso de 50 pts em 1 s (movimento contínuo de ~40 pts/s) e 0,4% (6) foram barradas por spread > 10. `docs/relatorios/mba/b3/calib/velas_fortes_WIN.csv`.
**Empilhar posições (explícito, `InpMaxOpenPositions`):** WIN com 1 posição +R$ 2.100 (pior dia −75); 2 posições +R$ 3.280 (pior dia −37); 3 posições +R$ 6.367 (8/8 dias, pior dia +221). Com porteira (só empilha se nenhuma está pior que X): 2 posições, −400 pts: +R$ 2.738 (pior dia −126); 3 posições, −400 pts: +R$ 4.785 (pior dia −109). Custo: exposição de 2–3 contratos sem stop (MAE por posição até R$ 678), e em conta netting (B3 real) as posições se fundem e o trailing por posição deixa de existir. **WDO piora com mais posições** (2 posições −R$ 643; 3 posições +R$ 53; pior dia até −R$ 1.090): o slot ocupado ali é o sintoma, não o problema.
**WDO preso:** 22% dos trades duram mais de 10 min e 13% mais de 30 min (p90 51 min). Segundo estágio de tempo (após 5/10/15 min sair com R$ 1,5 a R$ 5) não ajuda (+R$ 235 a +R$ 403 contra +R$ 403).
**Entrada no topo do M1 / tempo certo:** entrar 200 ms depois ≈ igual; 500 ms a 3 s depois piora (WDO +R$ 83 a +R$ 111 contra +R$ 403; WIN +R$ 285 a +R$ 1.823 contra +R$ 2.100); entrar CONTRA o impulso (fade) piora no WDO (−R$ 309) e no WIN (+R$ 1.414 contra +R$ 2.100, 448 trades). Todo sinal de impulso é um topo/fundo local de M1 por construção; os vetos por extensão, zona e TF maior (seções anteriores) também não melhoraram o resultado. **Nenhuma regra de entrada testada supera a atual no replay.**
Preset novo opcional: `MicroMomentum_B3_v112_WIN_2POS.set` (até 2 posições, porteira R$ 80). O padrão continua 1 posição.

## 14. Compra em sequência de velas vermelhas no WDO (23/10, 16:54) — vetos de tendência no replay
No gráfico do WDO o EA comprou várias vezes em queda contínua (5.051 → 4.997). O painel mostrava `TR 0,22`: o filtro de tendência M1 (ER ≥ 0,35 em 10 barras) não via tendência, então não havia restrição à compra. Replay (14–23/10): vetar entrada contra N velas M1 seguidas: WDO +R$ 180 (2), +R$ 348 (3), +R$ 364 (4), +R$ 403 (5) contra +R$ 403 sem veto; WIN +R$ 1.640 a +R$ 1.977 contra +R$ 2.100: não ajuda. Filtro de tendência por ER: WDO com 20 barras (ER ≥ 0,35) e contra-tendência exigindo impulso 3x: **+R$ 541, pior trade −R$ 386 (antes −R$ 546), pior dia −R$ 195 (antes −R$ 466), 5/8 dias (antes 6/8)**; o mesmo ajuste no WIN piora (+R$ 325). ER ≥ 0,2 piora nos dois (WDO +R$ 109/+298; WIN +R$ 888/+1.646). Das 12 variantes testadas só uma melhora o WDO; está dentro do ruído, mas segue a lógica pedida e reduz o pior dia. Aplicado **somente nos presets do WDO** (`InpTrendBars=20`, `InpCTImpulseMult=3`). O WIN fica como está.

## 15. Quantas barras M1 para a tendência? (23/10) — 10–20 é longo para HFT
Replay 14–23/10, filtro de tendência M1 (ER) com contra-tendência exigindo impulso 3x. **WDO** (sem filtro +R$ 572): 3 barras ER 0,35 −R$ 213 (ruído); **5 barras ER 0,35 +R$ 805, pior trade −R$ 386, pior dia −R$ 179, 6/8 dias** (melhor da grade); 7 barras +R$ 374; 10 barras +R$ 406 (pior dia −R$ 466); 20 barras +R$ 541; 30 barras +R$ 339. ER 0,5 e 0,7 ficam entre +R$ 158 e +R$ 788. **WIN** (sem filtro +R$ 1.248): 10 barras ER 0,35 +R$ 1.940 (pior dia −R$ 75); 5 barras +R$ 1.235 a +R$ 1.623; 20 barras ER 0,35 +R$ 324; 3 barras ≈ sem filtro. Conclusão: no WDO a janela curta (5 min) é melhor que 10–20; no WIN a janela de 10 barras segue a melhor. Presets: WDO `InpTrendBars=5`, `InpTrendMinER=0,35`, `InpCTImpulseMult=3`; WIN inalterado (10 barras). Mesma ressalva: 8 pregões, uma escolha entre 18 variantes por ativo.
