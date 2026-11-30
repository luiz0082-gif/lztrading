# MicroMomentum

Scalper de micro-momentum em ticks para XAUUSD (M1). Entra quando o preço faz um impulso rápido, sai por TP em dinheiro, recoil ou anti-preso (ESCAPE). **Stop loss opcional e desligado por padrão** (estilo do projeto: sem stop, agressivo).

| Arquivo | O que é |
|---|---|
| `MicroMomentum_v210.mq5` | Cópia de referência da v2.10 em uso (não alterada) |
| `MicroMomentum_v220.mq5` | v2.20: v2.10 + filtros de entrada, pullback virtual, escape anti-slippage e telemetria nova |
| `presets/MicroMomentum_v210_recomendado.set` | Preset recomendado para a v2.10 |
| `presets/MicroMomentum_v220_recomendado.set` | Preset recomendado para a v2.20 |
| `presets/MicroMomentum_v220_pullback_AB.set` | v2.20 com pullback ligado, magic 1002, para teste A/B |

A v2.20 é gerada a partir da v2.10 por `python tools/micromomentum/make_v220.py` (cada patch exige o trecho exato; se a v2.10 mudar, o script falha). Compilada no MetaEditor build 6230: **0 erros, 0 avisos**.

Os `.set` estão em UTF-16 (formato nativo do MT5). Para usar: copie para `MQL5\Profiles\Tester` ou carregue com *Carregar* na janela de inputs do EA.

## Origem das mudanças

Vêm de `docs/relatorios/RELATORIO-MICROMOMENTUM-2026-10-05.md` (310 trades, 6 dias). Medido nos dados: 26,5 % das entradas andam 40 pts ou mais contra em até 5 s. Entre os trades analisados:

| Padrão | Efeito observado |
|---|---|
| Impulso maior | 22 % de "contra rápido" (≤ 30 pts) → 41–43 % (> 60 pts) |
| Slippage de entrada > 20 pts | 56 % de "contra rápido", net +0,46 contra +0,80 |
| Spread > 10 pts | 37 % de "contra rápido", net +0,51 |
| Entrada ≤ 10 s após a anterior | 36 % de "contra rápido", 41 % com MAE ≤ −200 pts |

São indícios de uma amostra pequena e com configurações misturadas. Cada filtro novo deve ser testado isoladamente.

## Novidades da v2.20

Todos os inputs novos nascem **desligados** (0, vazio ou `false`). Com os padrões do código, a v2.20 opera como a v2.10.

| Input | Efeito | Motivo no `signals.csv` |
|---|---|---|
| `InpMaxImpulsePts` | Não entra se o impulso passar de N pts (anti-pico). Deve ser ≥ `InpMinPointsDisplacement`. | `impulso_excessivo` |
| `InpBlockWindows` | Janelas sem entrada na hora do servidor, `"HH:MM-HH:MM;..."`. Fim exclusivo; aceita virada de dia. Posições abertas continuam sendo gerenciadas. | `janela_bloqueada` |
| `InpStackGateMoney` | Não abre nova posição se alguma aberta estiver pior que −US$ N (líquido). Não é stop: não fecha nada. | `pilha_posicao_negativa` |
| `InpStackMinGapMs` | Intervalo mínimo entre entradas quando já há posição aberta. | `pilha_intervalo` |
| `InpPullbackEntry` + `Pct` / `InvalidPct` / `WaitMs` | Em vez de entrar no fim do impulso, arma uma ordem **virtual** e entra quando o preço recuar `Pct` % do impulso desde o extremo. Cancela se recuar mais que `InvalidPct` % ou passar de `WaitMs`. Usa ordem a mercado no disparo, não pendente. | `WAIT aguarda_pullback`; cancelamentos `pullback_invalidado`, `pullback_expirou`, `pullback_sinal_oposto`, `pullback_cancelado_estado` |
| `InpSlipHighPts` + `InpSlipEscapeSec` | Posição com slippage de entrada ≥ N pts usa um ESCAPE mais cedo. Só sai no zero a zero ou lucro, nunca no negativo. Exige `InpEscapeSec > 0`. | saída `ESCAPE_SLIP` |

### Telemetria nova (`trades.csv`, colunas ao final; schema aditivo)

| Coluna | Significado |
|---|---|
| `mae_ms` | ms entre a abertura e o pior ponto em pontos |
| `pts_1s`, `pts_3s`, `pts_5s` | pontos da posição por volta de 1 s, 3 s e 5 s após a abertura (vazio se não houve tick na janela) |
| `entry_impulse_pts` | impulso (pts) na direção da entrada |
| `pb_wait_ms`, `pb_retrace_pct` | espera e recuo quando entrou por pullback (vazio nas demais) |
| `slip_high` | 1 se o slippage de entrada ≥ `InpSlipHighPts` |

Vazio significa ausente. Com isso dá para medir quanto tempo as entradas "vão contra rápido" e testar cada filtro com dados.

## Presets

| | v2.10 recomendado | v2.20 recomendado |
|---|---|---|
| Base | sessão A/S004259: 24 trades, win 95,8 %, +US$ 28,78 | igual |
| Lote / TP | 0,02 / US$ 1,20 líquido (~60 pts) | igual |
| Impulso / janela / ticks | 60 pts / 1500 ms / 6 | igual |
| Pullback interno / disp ÷ spread | 25 % / 3,0 | igual |
| Spread máximo | 12 | 12 |
| Posições abertas | 2 | **3** (a porteira limita a cauda) |
| SL | desligado | desligado |
| Anti-preso (ESCAPE) | 8 s, CT 4 s, arma em −US$ 0,30 | igual |
| Recoil | 100 pts, lucro mín. US$ 0,30 | igual |
| Contra-tendência: impulso × | 2,0 | 2,0 |
| Meta diária | US$ 30, sem stop diário | igual |
| Pausa por perdas | 3 seguidas → 30 min | igual |
| `InpDeviationPoints` / retries | 15 / 2 | 15 / 2 |
| `InpLogEveryTick` | `false` | `false` |
| Teto de impulso | n/a | 100 pts |
| Janela sem entrada | n/a | 15:25–15:40 |
| Porteira de empilhamento | n/a | −US$ 5; intervalo 10 s |
| Anti-slippage | n/a | ≥ 20 pts → escape em 3 s |

Observações:

- **O ESCAPE da sessão-base estava desligado.** Nos dados a sessão S004259 usou `InpEscapeSec = 0` e `InpMaxOpenPositions = 1`. Os presets ligam o ESCAPE (8 s) para liberar o slot quando a posição fica presa, mas essa combinação específica não foi medida.
- **`InpDeviationPoints` provavelmente não reduz slippage na conta A.** O slippage chegou a 133 pts com desvio de 15–20, o que sugere execução a mercado em que o desvio é ignorado. Por isso a reação à slippage é pós-fill (`ESCAPE_SLIP`).
- **A janela 15:25–15:40** é hora do servidor. Os dados mostram servidor ≈ UTC+3 (**suposição**, não declarada nos arquivos); ajuste se o seu servidor for outro.
- `InpLogEveryTick = false` reduz volume (em 6 dias `ticks.csv` ocupou 573 MB). Ligue só se for analisar tick a tick.
- Lote e posições mudam o risco em proporção: dobrar o lote ou as posições dobra a cauda.

## Teste A/B sugerido

1. Terminal A: `v220_recomendado` (magic 1001).
2. Terminal B: `v220_pullback_AB` (magic 1002).
3. Não mudar parâmetros durante a coleta. Registrar o nome do preset junto com a data.
4. Comparar por `signals.csv` (motivos de skip) e `trades.csv` (`mae_ms`, `pts_1s/3s/5s`, net, MAE).

Limitação: as contas A (IC Markets) e B (FP Markets) têm execução diferente (na B o slippage foi 0). Para comparar o pullback de forma justa, o ideal é rodar os dois presets na mesma corretora, em magics diferentes.

## Limites conhecidos

- A v2.20 foi compilada, **não foi testada em execução nem no testador**. O pullback virtual e os filtros precisam de um teste antes de uso com capital.
- Sem stop: o risco continua sendo a cauda de MAE (até −US$ 42 em 0,01 lote nos dados). A porteira de empilhamento e o teto de impulso reduzem a exposição, mas não eliminam esse risco.
- Entrada em duas etapas (metade do lote, completa com confirmação) **não** foi implementada.
- Há posições na conta A que não são do EA (ver relatório). Use um magic exclusivo por EA e por conta de teste.

---

# v2.30 e v2.40 (2026-10-06)

Geradas a partir da v2.20 por `tools/micromomentum/make_v230.py` e `make_v240.py`. Compiladas no MetaEditor build 6230: **0 erros, 0 avisos**. **Não foram testadas em execução nem no testador.** Cada versão tem só o recurso novo; os recursos da v2.20 continuam disponíveis.

| Arquivo | O que é |
|---|---|
| `MicroMomentum_v230.mq5` | v2.20 + **reação precoce ao caminho** (teste na IC) |
| `MicroMomentum_v240.mq5` | v2.20 + **ordem pendente real** (teste na FP) |
| `presets/MicroMomentum_v230_IC.set`, `_v230_FP.set` | Presets da v2.30 por corretora (magic 1030) |
| `presets/MicroMomentum_v240_IC.set`, `_v240_FP.set` | Presets da v2.40 por corretora (magic 1040) |

Diagnóstico de origem: `docs/relatorios/DIAGNOSTICO-MICROMOMENTUM-2026-10-06.md`.

## Presets por corretora

| | IC Markets | FP Markets |
|---|---|---|
| `InpMinTicksInWindow` | 6 | **3** |
| `InpMaxSpreadPoints` | 12 | **14** |
| Motivo | a janela tem 26 ticks (mediana) | a janela tem no máximo 4 ticks; 6 nunca ocorre. Spread normal 9–14 pts |

Os demais valores são iguais: lote 0,02, impulso 60 pts, janela 1500 ms, TP US$ 1,20 líquido, sem stop, ESCAPE 8 s, meta diária US$ 30, `InpMaxOpenPositions = 2`, teto de impulso 100 pts, janela sem entrada 15:25–15:40 (servidor), `InpLogEveryTick = false`. A porteira de empilhamento da v2.20 fica **desligada**: nos 467 trades a taxa de cauda não aumentou com empilhamento. O pullback virtual também fica desligado.

Para trocar de corretora sem trocar de versão, use o `_IC` ou o `_FP` da mesma versão.

## v2.30: reação precoce ao caminho

Aos `InpEarlyCheckMs` (5 s) a posição é avaliada uma vez. Se estiver pior que `-InpEarlyWeakPts` (60 pts) ela é marcada **fraca** (evento `EARLY_WEAK`). Reações, todas configuráveis:

| Input | Efeito |
|---|---|
| `InpEarlyExitEnable` + `InpEarlyExitMoney` | A posição fraca sai (`ESCAPE_EARLY`) assim que o líquido chegar a `InpEarlyExitMoney` (0 = zero a zero). Nunca no negativo se o limiar for ≥ 0. |
| `InpEarlyBlockEntries` | Sem novas entradas enquanto houver posição fraca aberta (`reacao_precoce_bloqueio`). |

Telemetria nova em `trades.csv` (final): `early_pts`, `early_weak`.

**O histórico não sustenta ganho de lucro.** Em 467 trades, sair no zero a zero das posições fracas reduziu o resultado estimado em quase todos os limiares (de −7 a −65 USD). A faixa 5 s / 60 pts, usada no preset, ficou perto de neutra (+4,55 em 26 trades, dentro do ruído). O teste na IC serve para medir o efeito real; compare com a v2.20 sem a reação (`InpEarlyEnable = false`). O bloqueio de entradas fica desligado nos presets porque, pelos dados, custaria cerca de US$ 94 sem reduzir a cauda.

## v2.40: ordem pendente real

No lugar da entrada a mercado o EA envia uma **ordem pendente de verdade** ao servidor e a cancela em milissegundos se o movimento mudar. Uma pendente por vez.

| Modo (`InpPendMode`) | Preço da ordem | Preenche quando | Cancela se |
|---|---|---|---|
| `PEND_LIMIT` (padrão do preset) | preço atual menos o recuo (`InpPendLimitPct` % do impulso, mínimo `InpPendMinOffsetPts`) | o preço recua até ela | passar `InpPendTtlMs`; o preço fugir `InpPendCancelPts` além do extremo; sinal oposto |
| `PEND_STOP` | preço atual mais `InpPendStopPts` | o movimento continua | passar `InpPendTtlMs`; o preço recuar `InpPendCancelPts` do extremo; sinal oposto |

Em ambos também cancela por limite de posições ou bloqueio duro (pausa, meta, trading desligado, sessão, perdas). **Não cancela por `BLOCK_SPREAD`**, que foi a causa dos 113 cancelamentos do pullback virtual na FP.

Detalhes:
- TP/SL do servidor ancorados no preço da ordem; expiração no servidor como rede de segurança, quando o símbolo permite (`SYMBOL_EXPIRATION_MODE`).
- Preenchimento: tenta `RETURN`, depois `IOC`, depois `FOK`, só se o erro for de filling.
- `InpPendRearmMs` evita colocar e cancelar a cada tick.
- Eventos: `PEND_PLACED`, `PEND_FILLED`, `PEND_GONE`, `PEND_REJECTED`; em `orders.csv`: `PEND_OPEN`, `PEND_CANCEL`; em `signals.csv`: `WAIT pendente_limit|pendente_stop` e `SKIP pend_*`.
- Em `trades.csv`, `pb_wait_ms` passa a ser a espera até o preenchimento e `entry_slip_pts` é medido contra o preço da ordem (negativo = melhor que a ordem).
- `InpPendEnable` e `InpPullbackEntry` não podem estar ligados juntos.

**Riscos e hipóteses:**
- Nos dados, esperar o recuo seleciona as entradas em que o impulso falha (diagnóstico, seção 5): com 20 pts e 3 s, 52 % preencheriam, e os preenchidos não têm menos cauda. O ganho esperado é preço de entrada e latência, não menos cauda.
- O cancelamento leva uma ida e volta (~190 ms na FP, ~380 ms na IC) e pode perder a corrida contra um preenchimento.
- Cada corretora aceita certos tipos de preenchimento e expiração para ordens pendentes; isso só se confirma rodando. Verifique `PEND_REJECTED` e `PEND_OPEN` com `retcode` em `orders.csv` nos primeiros minutos.

## v2.50 e v2.60 — horários permitidos (2026-10-19)
`InpAllowWindows` (base UTC, `InpAllowTimeBase = TB_UTC`) nos presets `*_janelas_permitidas.set` das duas versões: **07:00-09:00; 14:00-16:00; 17:00-18:00 UTC** (hora local UTC-3: 04–06, 11–13 e 14–15; servidor hoje, UTC+3: 10–12, 17–19 e 20–21). A janela **19:00-21:00 UTC foi removida**: nos logs da IC (magics 1050 e 1060, 113 trades em 5 dias), 6 das 8 posições abertas ali ficaram presas de 5,5 a 7,4 h, com contra-movimento de 1.600 a 2.185 pt, e a faixa inclui a virada do dia no servidor (spread 20–40 pt). A janela 13:00-14:00 UTC foi considerada e **não** foi incluída por enquanto. Fora das janelas só as entradas são bloqueadas: posições abertas seguem até o TP. Para valer em um gráfico já aberto é preciso recarregar o preset (ou editar `InpAllowWindows` nos inputs).

## MicroMomentum B3 v1.00 (WIN / WDO) — 2026-10-21

Arquivo: `MicroMomentum_B3_v100.mq5` (+ `.ex5`). Base: v2.60, lógica de entrada/saída preservada. Compilado no MetaEditor (IC Markets): **0 erros, 0 avisos** (`compile_B3_v100.log`). **Não foi executado em nenhum terminal nem no Strategy Tester.**

Mudanças em relação à v2.60:
- **Pontos = pontos de índice** (`InpPointSize`; 0 = auto: símbolos `WIN*`/`WDO*` usam 1,0, o resto usa `SYMBOL_POINT`). WIN: 1 pt = R$ 0,20; WDO: 1 pt = R$ 10. Impulso, TP, recoil e spread máximo ficam em pontos de índice. `STOPS_LEVEL`/`FREEZE_LEVEL` continuam em `SYMBOL_POINT`.
- Janela permitida 09:05–17:50 (hora do servidor) ligada por padrão; **`FIM_DIA`** fecha a posição aberta às 17:50 (`InpEodCloseEnable`, hora/minuto configuráveis), como no replay. Desligar deixa a posição para a liquidação da corretora.
- Valores em R$ (meta/stop diário, arma do escape), telemetria em `MicroMomentum_B3`, magic 3001 (WIN) / 3002 (WDO), `InpLogEveryTick=false` (WIN gera ~65 ticks/s).
- **Stop Loss implementado e desligado** (`InpSLMode=0`). Meta e stop diário em R$ (stop diário fecha posições, comportamento original da v2.60).

Presets: `presets/MicroMomentum_B3_WIN_demo.set` (impulso 50, TP 50, recoil 20, spread ≤ 10) e `MicroMomentum_B3_WDO_demo.set` (impulso 2, TP 1, recoil 1, spread ≤ 1). Parâmetros de recoil/escape/spread foram convertidos por escala, não otimizados.

**Evidência (replay em Python da lógica v2.60, ticks 14–20/10/2026, 5 pregões; `docs/relatorios/B3-HFT-VIABILIDADE-2026-10-21.md`, seção 7):** WIN impulso 50/TP 50: +R$ 2,4/trade (v2.60 completa) e +R$ 8,5 (só TP); com 250 ms de latência cai para +R$ 1,1 e 3/5 dias positivos. WDO impulso 2/TP 1: +R$ 6,2/trade. **Sem fora da amostra e sem Strategy Tester.**

**Riscos sem stop:** trades presos pesam; no replay o pior trade foi −R$ 301 (WIN) e −R$ 531 (WDO) por contrato, MAE até R$ 624 (WIN). O stop diário de R$ 150 não impede uma perda maior que isso num único trade. Rodar só em demo, 1 contrato, e comparar `trades.csv` com o replay.

**Atualização 21/10/2026 (após Strategy Tester):** o EA ignora ticks cruzados (ask < bid) e passou a calcular o P/L flutuante por pontos (`InpNetFromPoints=true`), porque `POSITION_PROFIT` vem errado no tester da B3 e anulava recoil/escape. Resultado do tester no WINZ26 14–20/10 (ticks reais, líquido de R$ 0,50/trade): 203 trades, +R$ 990, 4/5 dias positivos, pior trade −R$ 357. Detalhes em `docs/relatorios/B3-HFT-VIABILIDADE-2026-10-21.md`, seção 8. Recompilado: 0 erros, 0 avisos.

**Atualização 21/10/2026 (demo ao vivo):** as 8 derrotas seguidas vinham de entradas depois das 17:50: sem a janela permitida ligada, o EA abria e o `FIM_DIA` fechava em 45–120 ms (−5 pts = −R$ 1 cada). Agora `ComputeState` bloqueia entradas a partir de `InpEodHour:InpEodMinute` (estado `BLOCK_SESSION`). Velocidade: `OnTick` só faz o essencial (DailyRefresh e Housekeeping saíram do tick e rodam no timer de 100 ms; `TradingAllowed` e `OrderCalcMargin` em cache); medição nova no `events.csv`: `PERF` a cada 10 s (`ontick_medio_us`, `ontick_max_us`, `decide_max_us`, ping) e `decide_us` em cada `ENTRY_FILLED` (tick recebido → ordem enviada). Latência de ordem medida ao vivo: 17–118 ms (`entry_latency_us`), que é a viagem até a corretora, não o EA. Recompilado: 0 erros, 0 avisos; não validado no tester (terminal Clear estava em uso na demo).

## MicroMomentum B3 v1.10 (2026-10-23)
Arquivo `MicroMomentum_B3_v110.mq5` (+ `.ex5`; v1.00 mantida). Recoil rearmado pelo pico (`InpRecoilArmPts`, `InpRecoilPoints`, `InpRecoilPctPeak`), pontos fracionarios para WDO, pasta de telemetria aparada, `TP_SERVIDOR_SUSPEITO`. Presets `presets/MicroMomentum_B3_v110_WIN.set` e `_WDO.set`. Relatorio: `docs/relatorios/B3-MICROMOMENTUM-CALIBRACAO-2026-10-23.md`. Compilado 0/0, nao executado em terminal.

## Presets no formato nativo do MT5 (2026-10-23)
Os presets simples (`chave=valor`) em `presets/` NAO aplicavam os booleanos no MT5 da Clear (recoil, TP no servidor, etc. ficavam com o valor antigo da janela). Versao correta: `presets_nativo/` (valor||padrao||passo||max||N, lista completa de inputs), gerada por `tools/mba/make_native_set.py`. Copiar sempre os de `presets_nativo/` para `MQL5\Presets`.

## MicroMomentum B3 v1.11 (2026-10-23)
`MicroMomentum_B3_v111.mq5`: trailing de lucro de verdade (`InpTrail*`, motivo `TRAILING`, painel `TRAIL arma/dist/%`), TP padrão 160 pts no WIN. Presets: `presets_nativo/MicroMomentum_B3_v111_{WIN,WDO}_{SEMTRAVA,DEFESA}.set`. Conferir sempre com `python tools/mba/check_params.py <preset> [WIN|WDO]` depois de carregar.

## MicroMomentum B3 v1.12 (2026-10-23)
`MicroMomentum_B3_v112.mq5`: 14 inputs saíram da configuração (entrada por ordem pendente: 9; entrada por pullback: 4; filtro de vela esticada: 1). Viraram constantes desligadas no código (testados no replay, pioravam o resultado). Presets nativos: `presets_nativo/MicroMomentum_B3_v112_{WIN,WDO}_{SEMTRAVA,DEFESA}.set` (74 inputs).
