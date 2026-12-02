# VantagePulse B3, VP109 (implementação da VP-B3-SPEC-109)

Versão-alvo 1.09 da especificação de 01/12/2026. Arquivo: `VantagePulse_B3_VP109.mq5`.

## Situação real (sem contradição)

| Item | Situação |
|---|---|
| Compilação | **0 erros, 0 avisos** no MetaEditor da Clear (`auditoria/vp109/compile_VP109_Clear.log`). |
| Teste do cursor de ticks | **Passou** nas 13 verificações de `tools/vp109/test_cursor.py`, mas isso testa o **algoritmo em Python**, não o EX5 compilado. |
| Strategy Tester, replay e demo | **Nada foi rodado.** Fases 3 a 7 da especificação não foram feitas. |
| Vantagem estatística | **Não existe nenhuma comprovação.** Famílias B e C e as saídas novas são hipóteses. |
| Custos | `InpCostPerContractRT = 0` e `InpFeePerContractRT = 0` significam `COST_UNKNOWN`. Sem o custo da nota de corretagem nenhum relatório pode declarar lucro líquido. |

## Desempenho (correção de 01/12/2026, depois de um backtest de 2 dias levar 1h20)

Eu nunca tinha rodado o EA no tester, então o custo por tick não apareceu. Causas achadas no código e corrigidas **sem tirar nenhum tick do buffer**:

| Causa | Correção |
|---|---|
| Um `CopyTicks` a cada tick no tester. No tester cada `OnTick` já é um único tick, sem coalescência. | No tester a ingestão usa o snapshot do tick (um por evento). Ao vivo continua `CopyTicks` em lotes. O modo fica no manifesto (`tick_ingestion_mode`). |
| Janelas e famílias recalculadas a cada tick | Nova entrada `InpSignalEvalMinMs` (padrão 20 ms de mercado). Todo tick entra no buffer; só a avaliação é espaçada. Com 0 volta a avaliar a cada tick. |
| `StringFormat` dos componentes do score a cada tick, duas vezes | Só é montado quando um sinal é registrado. |
| Varredura dos 256 slots do contrafactual a cada tick | Contador de slots ativos; sem sinal ativo não varre. |
| Reconciliação (posições e ordens) a cada tick | Só com posição aberta, evento, timer ou a cada 200 ms. |
| Painel LZ e consultas ao histórico dentro do tester sem visual | Painel desligado no tester sem visual; PnL diário a cada 5 s sem posição. |

**Nada disso foi medido por mim**: não rodei o tester depois da correção. O tempo de 2 dias precisa ser conferido no seu tester.
Efeito colateral: com `InpSignalEvalMinMs` > 0 o sinal de entrada pode atrasar até esse intervalo (20 ms), bem abaixo de `InpMaxSignalAgeMs` (250 ms). Para reproduzir a v1.08 a cada tick, use 0.

## Por que o arquivo não se chama `VantagePulse_B3_v1.09.mq5`

Já existia um `VantagePulse_B3_v1.09.mq5` (linha anterior: painel LZ, escada opcional, otimização VPO1). Pela regra de que versão nova é arquivo separado, ele **não foi tocado**. Conferido pelos hashes do git:

| Arquivo | Hash | Mudou? |
|---|---|---|
| `VantagePulse_B3_v1.08.mq5` (projeto e Clear) | 6ba9f9fd… | não |
| `VantagePulse_B3_v1.09.mq5` (Clear) | c8aa5fee… | não |

A implementação desta especificação ganhou o nome `VantagePulse_B3_VP109` (mesmo prefixo dos CSV `VP109_*`).

## Arquivos

| Item | Onde |
|---|---|
| Fonte e EX5 | `MQL5/Experts/VantagePulse_B3/VantagePulse_B3_VP109.mq5/.ex5` e `MQL5\experts\` da Clear (compilado lá) |
| Presets (122 inputs cada) | `presets/VP109_01…08_*.set` no projeto, em `MQL5\Presets` e em `Profiles\Tester` da Clear |
| Log de compilação, hashes, fixtures | `auditoria/vp109/` |
| Ferramentas | `tools/vp109/`: `gen_manifest.py` (manifesto de inputs dentro do .mq5), `gen_presets.py`, `make_manifest.py` (hash, commit e ambiente do teste), `test_cursor.py` |

## O que a especificação pedia e o que foi feito

| Seção | Pedido | Feito |
|---|---|---|
| 4.1 | v1.08 intacta; manifesto por teste | v1.08 não tocada. O EA grava `VP109_manifest_*` com **todos** os inputs (122, gerados do próprio código). `make_manifest.py` acrescenta SHA-256 do MQ5/EX5/preset, branch, commit e a modelagem do tester. |
| 4.2 | Modos | `DIAGNOSTIC_ONLY` (padrão), `SHADOW_SIGNALS`, `TRADE_ONE_EXPERIMENT`. Só a família selecionada pode enviar ordens. |
| 5.2 | `CopyTicks` em lotes, backlog, retornos de erro | Leitura em lotes (`InpTickBatchSize`, `InpMaxCatchupBatchesPerEvent`); sobra de lote = backlog = entrada bloqueada. Retorno -1 e erro de histórico registram o código e bloqueiam entradas. Aquecimento no init sem negociar ticks históricos. O OnTimer só continua drenando ticks reais e **não** cria ticks. |
| 5.3 | Cursor composto | Cursor = último `time_msc` + registros já consumidos naquele ms. Só a sequência de fronteira já processada é descartada. Registros idênticos mantêm a multiplicidade. Divergência na fronteira é contada (`BOUNDARY_MISMATCH`). |
| 5.4 | Sinais vencidos | Entrada só com lote sem backlog e idade do sinal ≤ `InpMaxSignalAgeMs`; senão `STALE_SIGNAL`, sem ordem. |
| 5.5 | Canais separados | Atualização de cotação, atualização de negócio, lado **reportado** (flags BUY/SELL) e lado **inferido** (Last x Bid/Ask) em contadores e colunas separados. `InpAllowInferredTradeSide=true` reproduz a v1.08. |
| 5.6 | Buffer por atividade | Capacidade ≥ ticks/s (maior entre o prior e o medido) × janela lenta × fator, com teto de memória. Cresce quando o tráfego pede. Cobertura medida a cada atualização; `BUFFER_INCOMPLETE` invalida o sinal e bloqueia a entrada. |
| 6 | Motor e famílias | **A** = lógica da v1.08 reproduzida. **B** = exaustão/fade, **C** = pullback/continuação, cada uma com máquina de estados por episódio. Sinal só nasce no estado de sinal válido. |
| 6.4 | Novo episódio | Exige novo impulso, novo extremo (se a direção se repete) e instante posterior ao encerramento anterior. |
| 7 | Gestão do lucro | MFE/MAE por posição, saída por retenção do MFE líquido, estagnação com perda de força (só no lucro líquido), sinal oposto com piso líquido, tempo só no lucro. Todas desligadas por padrão, exceto o que já existia na v1.08. |
| 7.3 | Custos | Corretagem, taxas e slippage. Com custo 0, `COST_UNKNOWN` aparece no painel, no log e em toda linha de CSV. |
| 8 | Execução | Estados FLAT → ENTRY_SENT/PLACED/PARTIAL → OPEN → EXIT_SENT/PARTIAL → FLAT. Posição só vira OPEN depois que a conta confirma. Fill parcial cancela o saldo. Fechamento parcial nunca autoriza entrada. Retry com backoff; após N falhas, aviso no painel e entradas bloqueadas. |
| 8.4 | Retry e timeout | Backoff dobra até 8× `InpCloseRetryMs`; sem pop-up, o alerta fica no painel e no log. |
| 9 | Telemetria | `VP109_manifest`, `VP109_events`, `VP109_signals` (com contrafactual), `VP109_trades` e `VP109_data_integrity`. Nada grava linha por tick; o buffer é gravado a cada `InpFlushIntervalMs`. Perda de telemetria é contada e registrada. |
| 10 | Inputs | Seguem os menus numerados; Profit e Risco separados; Stop com seletor próprio. |

## Relatório comparativo v1.08 x VP109

**Correções técnicas** (não mudam a decisão de estratégia):
- ingestão por lotes com cursor composto, em vez de um `SymbolInfoTick` por evento;
- buffer dimensionado por atividade, com cobertura medida (a v1.08 só registrava `BUFFER_SATURATION`);
- canais de quote, negócio, reportado e inferido separados, com contadores;
- sinal vencido e backlog bloqueiam a entrada;
- execução com estados e conferência na conta antes de OPEN e de FLAT;
- telemetria, manifesto e integridade novos.

**Mudanças de estratégia** (todas desligadas ou só em sombra por padrão):
- famílias B e C;
- saída por retenção do MFE, estagnação com perda de força e sinal oposto com piso líquido;
- tempo de saída com piso líquido estimado.

**Diferenças que afetam a comparação com a v1.08 mesmo no modo baseline:**
- cada tick chega ao buffer (a v1.08 via um por evento), então janelas e contagens de ticks mudam;
- o sinal da família A é avaliado no fim de cada leitura de lote, e não a cada evento isolado;
- no modo baseline o resultado só é comparável com a v1.08 numa **mesma fonte de ticks reais**.

## Como usar

1. Anexar ao gráfico do WIN **exato** da corretora. O padrão só diagnostica: `VP109_01_DIAGNOSTIC_BASELINE`.
2. Antes de qualquer teste, preencher `InpCostPerContractRT` e `InpFeePerContractRT` com os valores da nota de corretagem.
3. Fase B da especificação: usar `VP109_02_SHADOW_ALL_FAMILIES` e analisar `VP109_signals_*.csv` (retorno executável em 100 ms a 10 s, líquido estimado, MFE/MAE).
4. Só depois testar `VP109_03` a `08`. Os presets de saída (04 a 06) e de família (07 e 08) devem rodar um por vez.
5. Em cada rodada gerar o manifesto externo:

```powershell
python tools/vp109/make_manifest.py --tag T1 --symbol WINZ26 --from 2026-10-14 --to 2026-11-11 --model "Every tick based on real ticks" --ticks-origin "descrever e dar o hash" --latency-ms 100 --deposit 700 --currency BRL --leverage 1:1 --costs "RT=... fees=..." --preset VP109_03_TRADE_BASELINE_V108
```

## Limitações e o que ficou sem teste

- **Sem backtest, replay ou demo.** Nenhum comportamento do EX5 foi observado em execução, só compilado.
- **Tester da Clear:** o `CopyTicks` no testador pode devolver os ticks reais do banco, mesmo quando o testador gera ticks sintéticos a partir de barras. O EA não consegue distinguir isso sozinho; quando o feed do testador e o `CopyTicks` divergem, aparece como atraso do feed (`lag_ms`) e a entrada fica bloqueada. A modelagem do tester precisa ser registrada à mão no manifesto externo.
- Fases 2 (parcial: só o algoritmo em Python) e 3 a 7 pendentes; walk-forward, 60 pregões fora da amostra e demo forward não foram feitos.
- Fill parcial, fechamento parcial, timeout e reconexão estão implementados, mas **não foram exercitados**.
- Parâmetros das famílias B e C e das saídas novas são pontos de partida meus, não calibrados.
- Hash do EX5 depende do compilador; o SHA-256 registrado vale para o EX5 gerado na Clear em 01/12/2026.
- O CSV de integridade registra os percentis de spread sobre uma amostra de 2.048 ticks, não sobre o dia inteiro.
