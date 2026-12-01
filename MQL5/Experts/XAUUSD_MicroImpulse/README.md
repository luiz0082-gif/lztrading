# XAUUSD_MicroImpulse 1.00

> A versão 1.10 (correção pela Especificação v1.1) é um arquivo separado: `XAUUSD_MicroImpulse_v110.mq5`, documentada em `README_v110.md`. Este arquivo e este README continuam sendo a v1.00.

EA de microimpulsos por ticks para o XAUUSD, construído a partir da **Especificação Técnica XAUUSD Micro Impulse v0.1** (30/11/2026). Versão 1.00, de 01/12/2026: **compilado com 0 erros e 0 avisos na IC e na FP, e nunca testado** (nem no testador, nem em demo).

## Onde está

| Local | Caminho | Versão |
|---|---|---|
| Projeto | `MQL5/Experts/XAUUSD_MicroImpulse/` (.mq5, .ex5, presets) | 1.00 |
| IC Markets | `...\Terminal\010E0471...\MQL5\Experts\XAUUSD_MicroImpulse\` + presets em `MQL5\Presets` e `Profiles\Tester` | 1.00 |
| FP Markets | `...\Terminal\5194A13C...\MQL5\Experts\XAUUSD_MicroImpulse\` + presets | 1.00 |

O EA é um arquivo único. A única dependência é `Include/LZ/LZPanelM2Host.mqh`, o painel Modelo 2, que já existe nos dois terminais.

## Como funciona (seção da especificação → código)

| Especificação | No EA |
|---|---|
| 2.1 Diagnóstico do símbolo | `LoadSymbolSpec`: digits, point, tick size, tick value, contrato, volume, spread, stops/freeze level, execução, filling, sessões e modo da conta. Vai para o log e para o CSV; se faltar uma propriedade crítica, o init falha. |
| 4.2 Buffer e recuperação de ticks | `IngestTicks`: `CopyTicksRange` incremental a partir do último `time_msc`, sem reprocessar os ticks da borda. Buffer circular de 8.192 ticks. Ignora cotação inválida e repetição idêntica. |
| 4.3/4.4 Features | 5 janelas (25/50/100/250/500 ms) com deslocamento e velocidade em cada uma. Também aceleração (janela 3 − janela 5), consistência e eficiência na janela 4, volatilidade micro (raiz da soma dos quadrados dos passos em 2 s) e taxa de ticks (1 s). **Cálculo incremental (O(1))**: cada tick novo soma o seu passo em todas as janelas e tira o tick mais antigo de cada uma. Não percorre o buffer. As somas são em meios pontos inteiros, sem erro acumulado. |
| 5.1 Hard gates | G1 cotação/feed, G2 spread e custo, G3 estado (máquina de estados), G4 risco (limite diário, pausa por perdas, margem, recusa), G5 mercado/sessão/Algo Trading. Mais horário e janelas bloqueadas. |
| 5.2 Score | `DirScore`: compra e venda separadas, 0–100, pesos 30/25/20/15/10 ajustáveis. Sinal quando o score passa do limiar; se o lado oposto estiver perto do limiar dele, é conflito e não entra. |
| 5.3 Custo x movimento | movimento esperado = velocidade da janela 4 × horizonte (500 ms) × multiplicador. Custo = spread + comissão em pontos + slippage conservador. Entra só se o esperado passar o custo mais a margem. |
| 6 Bilateral/OCO | `VIRTUAL_DUAL_TRIGGER` (padrão) ou `SERVER_OCO` (experimental: Buy Stop e Sell Stop no servidor, reposicionadas só quando o preço anda o suficiente, cancela o lado oposto). |
| 6.4 Máquina de estados | DISARMED → ARMED → ENTRY_SENT → POSITION → CLOSE_SENT → RECONCILE → COOLDOWN → ARMED. Qualquer conflito leva a SAFE_LOCK. |
| 7 Execução | `OrderSendAsync` (ou síncrono) com `request_id`. O resultado chega por `OnTradeTransaction`. Timeout de resposta → reconciliação. |
| Execução parcial | Entrada parcial: segue gerenciando o volume executado e cancela a sobra pendente da ordem (evento `PARTIAL_FILL`). Fechamento parcial: reenvia o restante na hora (`PARTIAL_CLOSE`). |
| 12 Desconexão/reconexão | Sem conexão com o servidor: bloqueia entradas (`DISCONNECTED`). Ao reconectar, atualiza o histórico do dia e reconcilia posições e ordens do EA. Só libera novas entradas depois dessa conferência (`RECONNECTED` → `RECONCILED`). |
| 7.1 Handler curto | O `OnTradeTransaction` só atualiza o estado e marca o trabalho pesado (ler o histórico da posição, gravar o ciclo, reconciliar), que roda no tick ou no timer seguinte. Só o envio do restante de um fechamento parcial e o cancelamento do lado oposto do OCO ficam no handler, porque são urgentes. |
| 18 Overtrading | Limite técnico de ciclos por minuto (`InpMaxCyclesPerMinute`, padrão 60; 0 = sem limite). Não é meta de frequência: só impede um laço de ordens. |
| 8.3 Não perseguir | o sinal expira em 300 ms. É cancelado se o preço já andou 60% do movimento esperado. |
| 9 Smart Trailing | o trailing arma com lucro líquido de 20 pts. D = máx(D mínimo, K × vol micro), com K forte ou fraco conforme o impulso. O piso **só sobe**, nunca recua. Opcionalmente copia o piso para o SL do servidor. |
| 9.4 Exaustão | score de exaustão = queda da velocidade (30) + aceleração contrária (25) + ineficiência (20) + passos contrários seguidos (25). Fecha com lucro quando passa de 70. |
| 10 Perda adaptativa | fecha a partir de 15 pts contra se a aceleração contrária for forte ou se o score do lado oposto passar do limiar. Também fecha por estagnação: 8 s sem armar o trailing e com o impulso fraco. |
| 12 Risco | lote fixo, margem conferida, uma posição por vez, limite diário (realizado + flutuante), pausa por perdas seguidas, só mexe no próprio magic e símbolo. |
| 14 Telemetria | CSV em `MQL5/Files/XAUUSD_MicroImpulse/`, que fica num buffer em memória e é gravado no OnTimer, a cada 2 s. **Ciclos** (`<símbolo>_<magic>_cycles_AAAAMM.csv`, uma linha por ciclo): sinal, abertura e fechamento com ms, score, movimento esperado, custo, spread, preço pedido e executado, slippage de entrada e de saída, volume pedido, MFE/MAE, estado e piso do trailing, motivo da saída, bruto/comissão/swap/taxa/líquido, tempo, latências, recusas, request_id, ordem e deal de entrada e de saída. **Eventos** (`..._events_AAAAMMDD.csv`): bid/ask/mid/spread, tick size e point, velocidade das 5 janelas e amostras de cada uma, aceleração, consistência, eficiência, vol micro, taxa e flags do tick, score C/V, esperado C/V, custo, bloqueio, recusas acumuladas, ticks duplicados e detalhe. Registra sinais, não-entradas perto do limiar, envios, recusas, execução parcial, trailing, saídas e SAFE_LOCK. |
| 7.2 Latências | tick→decisão (µs), decisão→envio (µs), envio→transação (ms), latência do fechamento, slippage de entrada e de saída. Os p95 aparecem no painel e os p50/p95/p99 vão para o log ao parar. |
| Painel | Modelo 2 em português, com score C/V, esperado/custo, spread, velocidade/vol micro, ciclos do dia, latência, linha "Stop loss" e limite diário. Botões PAUSAR e FECHAR TUDO. |

Motivos de saída usados: TRAIL_RETRACE, MOMENTUM_EXHAUSTION, ADVERSE_ACCELERATION, ADAPTIVE_LOSS_PRESSURE, ADAPTIVE_MAX_LOSS, EMERGENCY_SL, STAGNATION_TIMEOUT, DAILY_RISK_LOCK, SESSION_END, SPREAD_BLOWOUT, MANUAL_CLOSE, EXTERNAL_CLOSE, STOP_OUT.

## Diferenças em relação ao documento (decisões declaradas)

1. **Stop Loss** (menu 08): stop emergencial, perda máxima por ciclo em pontos e em dinheiro estão implementados e **desligados**, pela regra do operador. O documento pede o stop emergencial ligado. A saída adaptativa de perda e a estagnação estão ligadas.
2. **Janelas com mínimo de amostras:** se a janela em ms tiver menos de `InpMinWindowSamples` mudanças de preço (padrão 3), ela é estendida até esse número de mudanças. No ouro de CFD, as janelas de 25–50 ms ficariam vazias.
3. **Sem simulador nem modo sombra:** por decisão do operador, o EA opera onde estiver ativo. Não há chave real/simulado.
4. **Janela bloqueada padrão** 23:55–01:05 do servidor (rolagem). Spread máximo padrão de 15 pts, com bloqueio também quando o spread passa de 2× a mediana recente.

## Valores padrão

Todos são **pontos de partida, não calibrados**: score 70/70, conflito 10, referências de velocidade 60 pt/s, deslocamento 30 pts e aceleração 150 pt/s², comissão US$ 7/lote (≈7 pts), slippage 5, margem 5, trailing ativa em +20 líquido, D mínimo 10, K 2,5/1,0, exaustão 70, perda adaptativa a partir de 15 pts, estagnação em 8 s, limite diário US$ 30 (0,01 lote), 6 perdas seguidas = pausa de 5 min.

Presets em `presets/` (marcados EXPERIMENTAL, **não testados**):
- `XAUUSD_MI_CONSERVADOR_EXPERIMENTAL.set`: magic 30113101, score 75, margem 8, spread 12, trailing 25, diário 20, 30 ciclos/min.
- `XAUUSD_MI_AGRESSIVO_EXPERIMENTAL.set`: magic 30113102, score 65, margem 3, spread 15, trailing 15, D mínimo 8, diário 40, 120 ciclos/min.

## Riscos e limites conhecidos

- **Sem SL**, toda saída por prejuízo é virtual: com terminal ou VPS desligado ou sem conexão, nada fecha a posição. Gap de segunda-feira e notícias ficam expostos.
- Custo por ciclo no ouro da IC ≈ 16 pts (spread ~9 + comissão 7). Com frequência alta, isso é o adversário principal.
- O `time_msc` tem resolução de ms. Os microssegundos medem só o processamento local.
- No SERVER_OCO, o cancelamento não é atômico. Execução dupla leva a SAFE_LOCK: fecha a posição mais nova, cancela as pendentes e retoma depois de 5 s com a conta limpa.
- O testador da corretora pode descartar ou gerar ticks. Ver a qualidade do histórico no relatório.
- Recarregar o EA adota uma posição aberta do mesmo magic. O piso do trailing recomeça do zero.

## Instalação e VPS

1. Copiar `XAUUSD_MicroImpulse.mq5` para `MQL5/Experts/XAUUSD_MicroImpulse/` do terminal e compilar. Precisa de `Include/LZ/LZPanelM2Host.mqh`, `LZPanelM2.mqh` e `LZPanelM1.mqh`.
2. Anexar ao gráfico do **XAUUSD exato da corretora**, com o sufixo, em qualquer timeframe (o motor é por tick). Se `InpSymbol` for diferente do gráfico, o EA recusa iniciar.
3. Ligar o Algo Trading. Em Ferramentas > Opções > Expert Advisors, permitir negociação automática.
4. Conferir no log a linha `INIT | SIMBOLO ...`: digits, point, tick value, comissão em pontos, modo HEDGING/NETTING e as sessões do dia.
5. **VPS:** usar uma VPS perto do servidor da corretora (a de Londres/LD4 para IC e FP). Ping abaixo de 5 ms é o ideal; conferir a latência p95 no painel e no CSV. Deixar só este gráfico e os indispensáveis, sem indicadores pesados. Desligar notificações sonoras. Manter o terminal sempre conectado: sem stop, a proteção depende dele.
6. Usar um magic diferente por gráfico ou instância. Os CSVs levam o magic no nome.

## Procedimento de emergência

| Situação | O que fazer |
|---|---|
| Posição andando contra e o EA não saiu | Botão **FECHAR TUDO** no painel: fecha posição e pendentes do magic e pausa as entradas. Ou fechar a posição manualmente; o EA registra `MANUAL_CLOSE` e rearma. |
| Painel em **SAFE LOCK** | O EA já parou as entradas. Ver o motivo na linha de estado e no log. Com a conta limpa, ele retoma sozinho depois de 5 s (`InpSafeLockAutoResume`). Para não retomar, deixe PAUSADO. |
| Terminal/VPS caiu com posição aberta | Ao voltar, o EA adota a posição do mesmo magic e volta a gerenciá-la (o piso do trailing recomeça). Enquanto estiver fora, nada protege a posição, a não ser que o stop emergencial (menu 08) esteja ligado. |
| Notícia forte ou spread disparando | PAUSAR no painel (bloqueia novas entradas e, no OCO, retira as pendentes). Opcional: `InpExitOnSpreadBlowout` para sair quando o spread explodir. |
| Limite diário atingido (LIMITE DIA) | Sem novos ciclos até o dia seguinte do servidor. Com `InpDailyLossClosePosition`, a posição também é fechada. |
| Ordens recusadas em sequência | O EA pausa 1 s a cada recusa. Ver o retcode no log e no CSV (`ENTRY_REJECTED`). Conferir margem, lote, filling e se o mercado está aberto. |
| Fim de semana | O EA não fecha na sexta sozinho. Use `InpUseSession` ou feche/pause antes do fechamento do mercado. |

## O que falta

- **Nenhum teste foi rodado** (testador nem demo). Compilar sem erro não prova que a lógica está certa.
- Relatório de backtest (seção 17) depende dos testes.
- DOM não é usado (opcional no documento; o ouro de CFD costuma não ter livro útil).

## Plano de testes (seção 15)

1. **Fase A, técnico:** símbolo, conversão de pontos, buffer, máquina de estados, recusas e timeouts, execução parcial, OCO duplo, hedging e netting.
2. **Fase B, backtest:** ticks reais na IC, XAUUSD M1, comissão de 7, atraso 100–400 ms, 3 janelas de 1 semana + 30 dias + outubro, por hora e por faixa de spread. Sensibilidade a spread, slippage e latência.
3. **Fase C, demo:** com ordens em conta demo, comparando a latência e o slippage medidos com os do backtest.

## Teste de 01/12/2026

Nenhuma configuração com frequência de alta (HFT) deu lucro no tester da IC (ticks reais). Não usar em conta real. Detalhes: `tools/gopt/RELATORIO_MICROIMPULSE_2026-12-01.md`.
