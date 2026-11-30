//+------------------------------------------------------------------+
//| IRC_Config.mqh - inputs do IRC HFT                                |
//| Os valores padrao de cada perfil (WIN / WDO) vem das macros       |
//| IRC_D_* definidas no .mq5 de cada EA antes deste include.         |
//| Menus numerados (docs/INPUTS.md): Profit separado de Risco;       |
//| Stop Loss com menu proprio e DESLIGADO por padrao.                |
//+------------------------------------------------------------------+
#ifndef IRC_CONFIG_MQH
#define IRC_CONFIG_MQH

#include "IRC_Types.mqh"

input group "══════ 01 | IDENTIFICACAO E MODO DE OPERACAO ══════"
input bool   InpEnableTrading      = false;              // Enviar ordens (false = so detecta e registra sinais)
input bool   InpAllowLiveAccount   = false;              // Permitir conta REAL (false = bloqueia entradas em conta real)
input ulong  InpMagic              = IRC_D_MAGIC;        // Magic exclusivo desta instancia
input double InpLots               = 1.0;                // Contratos por entrada (fixo, sem progressao)
input int    InpDeviationTicks     = IRC_D_DEVIATION;    // Desvio maximo na execucao (ticks do ativo)
input bool   InpEnableFade         = true;               // Perna A: entrada contra o impulso (Fade)
input bool   InpEnableContinuation = true;               // Perna B: entrada a favor do impulso original
input IRC_PRICE_MODE InpSignalPriceMode = IRC_PRICE_AUTO; // Serie de preco do sinal

input group "══════ 02 | FEED DE TICKS ══════"
input int    InpWarmupMs           = 10000;  // Validacao do feed antes de escolher a serie (ms)
input int    InpWarmupMinTicks     = 500;    // Ticks validos (bid<ask) minimos antes de escolher a serie
input int    InpTickBatchSize      = 1000;   // Lote do CopyTicks
input int    InpMaxCatchupBatches  = 10;     // Lotes por ciclo; excedido = FEED_BACKLOG
input int    InpMaxSignalBacklogMs = 150;    // Sinal mais velho que isto (vs. ultimo tick conhecido) e descartado
input int    InpFeedStaleMs        = 5000;   // Sem tick por este tempo no pregao = FEED_STALE (so ao vivo)
input double InpAutoLastMinShare   = 0.30;   // AUTO: fracao minima de ticks com LAST valido para usar LAST
input int    InpTimerMs            = 100;    // Timer auxiliar em ms (no Strategy Tester vira 1 s)
input bool   InpAuditTickCursor    = true;   // Auditoria diaria do cursor (CopyTicksRange x ticks processados)
input bool   InpTesterUseEventTick = true;   // Strategy Tester: usar o tick de cada OnTick (CopyTicks por tick e muito lento)

input group "══════ 03 | SINAL: DETECTOR DE IMPULSO ══════"
input int    InpImpulseWindowMs                  = IRC_D_IMP_WINDOW_MS;  // Janela curta do impulso (ms)
input int    InpImpulseBaselineWindowMs          = IRC_D_BASE_WINDOW_MS; // Janela do baseline de velocidade (ms)
input double InpMinImpulseDisplacementTicks      = IRC_D_MIN_DISP;       // Deslocamento minimo (ticks)
input double InpMinImpulsePathTicks              = IRC_D_MIN_PATH;       // Caminho minimo (ticks)
input double InpMinImpulseVelocityTicksPerSecond = IRC_D_MIN_VEL;        // Velocidade minima (ticks/s)
input bool   InpUseRelativeVelocity              = true;                 // Exigir velocidade relativa ao baseline
input double InpMinRelativeVelocity              = IRC_D_MIN_REL_VEL;    // Velocidade / baseline minima
input double InpMinBaselineVelocity              = IRC_D_MIN_BASE_VEL;   // Piso do baseline (ticks/s): evita baseline ~0
input double InpMinDirectionalEfficiency         = IRC_D_MIN_EFF;        // Eficiencia direcional minima (0..1)
input int    InpMinImpulseTickCount              = IRC_D_MIN_TICKS;      // Alteracoes de preco minimas na janela
input double InpMaxImpulseTicks                  = IRC_D_MAX_IMPULSE;    // Teto (noticia): impulso maior nao recebe Fade. 0=sem teto
input int    InpImpulseMaxLifeMs                 = 8000;                 // Duracao maxima do episodio sem entrada (ms)
input bool   InpOppositeImpulseExpires           = true;                 // Impulso oposto valido expira o episodio

input group "══════ 04 | SINAL: EXAUSTAO E ENTRADA FADE ══════"
input int    InpPauseMinMs                       = IRC_D_PAUSE_MIN;      // Tempo minimo sem novo extremo (ms)
input int    InpPauseMaxMs                       = IRC_D_PAUSE_MAX;      // Tempo maximo para confirmar a exaustao (ms)
input double InpMinRetracementTicks              = IRC_D_MIN_RETR;       // Retracao minima desde o extremo (ticks)
input double InpMinCounterRatio                  = IRC_D_MIN_CRATIO;     // Fracao minima de alteracoes contrarias desde o extremo
input int    InpMinCounterEvents                 = IRC_D_MIN_CEVENTS;    // Alteracoes contrarias minimas desde o extremo
input double InpMinCounterVelocityTicksPerSecond = IRC_D_MIN_CVEL;       // Velocidade contraria minima (ticks/s)
input int    InpCounterWindowMs                  = 300;                  // Janela da velocidade/pressao contraria (ms)
input double InpMaxImpulseExtensionTicks         = IRC_D_MAX_EXT;        // Nova extensao alem do extremo que cancela o setup (ticks)

input group "══════ 05 | SINAL: CONTINUACAO (A FAVOR DO IMPULSO) ══════"
input bool   InpRequireProfitableFadeForContinuation      = true;        // So procura continuacao apos Fade com lucro bruto
input bool   InpRequirePositiveEstimatedNetForContinuation = true;       // Exigir Fade com lucro liquido estimado > 0
input int    InpContinuationWindowMs             = IRC_D_CONT_WINDOW;    // Janela para a retomada apos o Fade (ms)
input double InpPivotConfirmationTicks           = IRC_D_PIVOT_CONF;     // Reacao minima que confirma o fundo/topo da correcao
input double InpContinuationMicroRetracementTicks= IRC_D_MICRO_RETR;     // Recuo que congela a referencia de rompimento
input double InpContinuationBreakoutTicks        = IRC_D_BREAKOUT;       // Rompimento da referencia (ticks)
input double InpContinuationMinVelocityTicksPerSecond = IRC_D_CONT_VEL;  // Velocidade minima na retomada (ticks/s)
input double InpContinuationMinPressure          = 0.55;                 // Fracao minima de alteracoes a favor na janela
input double InpContinuationMaxChaseTicks        = 3.0;                  // Alem do rompimento sem confirmar: refaz a referencia
input double InpContinuationInvalidRetraceFrac   = 1.0;                  // Correcao >= esta fracao do impulso invalida a retomada

input group "══════ 06 | FILTROS ══════"
input double InpMaxSpreadTicks       = IRC_D_MAX_SPREAD;  // Spread maximo para entrar (ticks)
input int    InpCooldownMs           = IRC_D_COOLDOWN;    // Pausa breve apos o fim de um episodio (ms)
input bool   InpUseOrderBook         = false;             // Assinar o livro de ofertas (opcional)
input int    InpBookLevels           = 5;                 // Niveis por lado no desequilibrio do livro
input bool   InpUseBookFilter        = false;             // Exigir desequilibrio do livro a favor do Fade
input double InpBookMinImbalance     = 0.20;              // Desequilibrio minimo (0..1)

input group "══════ 07 | HORARIOS (HORA DO SERVIDOR) ══════"
input bool   InpUseSession           = true;   // Filtrar novas entradas por horario
input int    InpStartHour            = 9;      // Inicio: hora
input int    InpStartMinute          = 15;     // Inicio: minuto (evita o leilao de abertura)
input int    InpEndHour              = 17;     // Fim (exclusivo): hora
input int    InpEndMinute            = 20;     // Fim (exclusivo): minuto

input group "══════ 08 | PROFIT: LUCRO DINAMICO (SEM TP FIXO) ══════"
input double InpTrailActivationTicks     = IRC_D_TRAIL_ACT;   // Lucro (MFE) que arma o rastreamento (ticks)
input bool   InpUseGivebackExit          = true;              // Gatilho A: devolucao a partir do MFE
input double InpGivebackTicks            = IRC_D_GIVEBACK;    // Devolucao do MFE que fecha (ticks)
input int    InpGivebackConfirmTicks     = 2;                 // Atualizacoes seguidas com a devolucao (histerese)
input bool   InpUseStallExit             = true;              // Gatilho B: estagnacao do lucro
input int    InpProfitStallMs            = IRC_D_STALL_MS;    // Sem novo MFE por este tempo = fecha (ms)
input double InpMinProfitToCloseTicks    = IRC_D_MIN_PROFIT;  // Lucro atual minimo para fechar por estagnacao (ticks)
input bool   InpStallRequireNetPositive  = false;             // Estagnacao so fecha com liquido estimado > 0
input bool   InpUseCounterPressureExit   = true;              // Gatilho C: pressao contraria forte
input double InpStrongCounterPressureRatio = IRC_D_STRONG_CRATIO; // Fracao de alteracoes contrarias na janela
input int    InpStrongCounterMinEvents   = 3;                 // Alteracoes contrarias minimas na janela

input group "══════ 09 | CUSTOS (ESTIMATIVA PARA ANALISE) ══════"
input double InpCommissionPerContractPerSide   = IRC_D_COMMISSION; // Comissao por contrato por lado (R$), se a corretora nao registrar
input double InpOtherRoundTripCostsPerContract = IRC_D_OTHER_RT;   // Emolumentos/taxas de ida e volta por contrato (R$)
input double InpEstimatedSlippageTicksPerSide  = IRC_D_SLIP_SIDE;  // Slippage estimado por lado (ticks)

input group "══════ 10 | GESTAO DE RISCO ══════"
input bool   InpUseDailyLossLimit      = true;              // Limite de perda diaria (R$)
input double InpDailyLossMoney         = IRC_D_DAILY_LOSS;  // Perda do dia (realizado + aberto) que aciona o limite
input bool   InpDailyLossClosePosition = true;              // Ao atingir: fecha tambem a posicao aberta (false = so bloqueia)
input bool   InpIncludeFloating        = true;              // Somar o P/L aberto no limite
input int    InpMaxEpisodesPerDay      = 0;                 // Episodios por dia. 0 = sem limite

input group "══════ 11 | STOP LOSS (DESLIGADO POR PADRAO) ══════"
input bool   InpUseStopLoss          = false;  // Usar Stop Loss na corretora (OFF por padrao: perda adversa SEM limite automatico)
input int    InpStopLossTicks        = 0;      // Distancia do SL em ticks (so com SL ligado; deve ser > 0)
input bool   InpUseVirtualStop       = false;  // Corte de cauda VIRTUAL: fecha a mercado ao perder N ticks (nao protege se o terminal cair)
input int    InpVirtualStopTicks     = 60;     // Perda em ticks (preco executavel) que aciona o corte virtual
input bool   InpUseMaxHoldExit       = false;  // Saida por tempo: fecha a mercado apos manter a perna por X ms
input int    InpMaxHoldMs            = 60000;  // Tempo maximo de uma perna (ms)

input group "══════ 12 | SEGURANCA E RECUPERACAO ══════"
input bool   InpAllowRecoveredPositionManagement = false; // Gerir posicao propria sem contexto apos reinicio (MFE incompleto)
input bool   InpValidateContractSpecs = true;   // Conferir tick size/valor com a referencia B3 (diverge = bloqueia)
input int    InpOrderTimeoutMs        = 3000;   // Tempo maximo para confirmar uma entrada (ms)
input int    InpCloseRetryMs          = 500;    // Intervalo entre tentativas de fechamento (ms)
input int    InpMaxCloseRetries       = 10;     // Tentativas rapidas; depois segue a cada 5 s com alerta
input bool   InpUseInstanceLock       = true;   // Impedir duas instancias com mesmo simbolo + magic
input bool   InpBlockOnForeign        = false;  // Bloquear entradas se OUTRO EA (outro magic) tiver posicao/ordem no simbolo. false = convive (so em conta HEDGING; em netting sempre bloqueia)

input group "══════ 13 | PAINEL E TELEMETRIA ══════"
input bool   InpPanelEnabled          = true;   // Painel compacto no grafico
input bool   InpCSVEnabled            = true;   // CSV de eventos, operacoes e feed (MQL5/Files/IRC_HFT/<ATIVO>)
input bool   InpLogRejections         = true;   // Registrar impulsos rejeitados e bloqueios (limitado a 1/s por motivo)
input bool   InpDebugRawTickLog       = false;  // Gravar a serie de ticks ao redor de impulsos e entradas
input int    InpRawTickWindow         = 200;    // Pontos gravados por evento no log bruto
input int    InpFeedReportSec         = 60;     // Periodo do CSV de qualidade do feed (s)

#ifdef IRC_ALAV
enum IRC_LEV_MODE
  {
   IRC_LEV_FIXO    = 0,   // Fixo (InpLots em toda entrada)
   IRC_LEV_GANHO   = 1,   // Escada apos ganho (+passo a cada saida com lucro, volta a base na perda)
   IRC_LEV_ENTRADA = 2,   // Escada por entrada (+passo a cada entrada, volta a base ao passar do teto)
   IRC_LEV_SALDO   = 3    // Pelo saldo (1 contrato a cada R$ X de saldo)
  };

input group "══════ 14 | ALAVANCAGEM (ESCADA DE CONTRATOS) ══════"
input IRC_LEV_MODE InpLevMode          = IRC_LEV_ENTRADA; // Tipo de alavancagem (a base e InpLots)
input double InpLevMaxContracts        = 10;     // Teto de contratos por entrada
input double InpLevStep                = 1;      // Passo da escada (contratos)
input bool   InpLevResetOnDay          = true;   // Escada volta a base no inicio de cada dia
input double InpLevBalancePerCtr       = 5000;   // Pelo saldo: R$ de saldo por contrato
input bool   InpLevCheckMargin         = true;   // Conferir margem antes de cada entrada (nao cabe: volta a base)
input double InpLevMarginUsePct        = 90;     // Usar no maximo X% da margem livre
#endif

input group "══════ 15 | GRAVACAO DE TICKS (CSV) ══════"
input bool   InpTickRecord          = true;   // Gravar TODOS os ticks lidos ao vivo (MQL5/Files/IRC_HFT/<chave>/ticks). ~100-130 MB por dia
input int    InpTickRecordFlushMs   = 1000;   // Descarregar o lote no arquivo a cada X ms (minimo 200)

#endif
