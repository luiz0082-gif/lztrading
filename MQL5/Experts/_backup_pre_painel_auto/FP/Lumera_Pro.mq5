//+------------------------------------------------------------------+
//|                         Lumera_Pro.mq5                            |
//| LUMERA PRO - Intelligent Trading & Risk Protection               |
//| ProductVersion 1.18.2 | Build RC11-S2 | Schema 7                  |
//|                                                                  |
//| RC11-S2: Grid TOCTOU, reconciliacao scan-safe e UI fast-path.   |
//| RC11-S1 P0: migration 1160->1161 e stale-flat reconciliation.    |
//| RC11: ledger economico por basket, target latch monotonic,       |
//| autoridades explicitas, news fora do caminho critico e UI.       |
//| RC9: autoridade separada para Strategy, Recovery/Exposure,       |
//| Loss Management, Emergency, Profit Management e Execution Safety.|
//| Profit: TAKE_PROFIT / TRAILING / TARGET+TRAILING.                |
//| TARGET+TRAILING usa Target como transferencia de autoridade,     |
//| nunca como TP broker-side concorrente. Elastic TP removido.      |
//| UI: EA_DASHBOARD_STANDARD_V1, renderer diferencial, lifecycle    |
//| anti-ghost, stale sweep e teardown verificavel.                   |
//| Motor estrategico de entrada preservado.                         |
//|                                                                  |
//| ATENCAO: requer compilacao no MetaEditor e teste runtime MT5.     |
//+------------------------------------------------------------------+
#property copyright "ZanonTrader Quant Engineering"
#property version   "1.182"
#property description "LUMERA PRO - Intelligent Trading & Risk Protection"

#include <Trade/Trade.mqh>

CTrade trade;

#define DAY_PNL_MAX_POSITIONS 512

enum ENUM_TREND_FILTER_MODE
  {
   TREND_EMA200_HARD = 0,
   TREND_EMA200_SOFT = 1,
   TREND_FILTER_OFF  = 2
  };

enum ENUM_RECOVERY_GRID_MODE
  {
   RECOVERY_GRID_FIXED = 0,
   RECOVERY_GRID_ATR   = 1
  };

enum ENUM_BASKET_STOP_MODE
  {
   BASKET_STOP_EQUITY_PERCENT   = 0,
   BASKET_STOP_MONEY            = 1,
   BASKET_STOP_POINTS_FROM_WORST= 2,
   BASKET_STOP_DISABLED         = 3
  };

enum ENUM_EA_STATE
  {
   STATE_INIT = 0,
   STATE_FLAT,
   STATE_NEWS_LOCK,
   STATE_DAILY_TARGET_LOCK,
   STATE_DAILY_RISK_LOCK,
   STATE_SINGLE_BUY,
   STATE_SINGLE_SELL,
   STATE_BASKET_BUY,
   STATE_BASKET_SELL,
   STATE_RECOVERY_ARMED_BUY,
   STATE_RECOVERY_ARMED_SELL,
   STATE_RECOVERY_BLOCKED,
   STATE_EMERGENCY_EXIT,
   STATE_EMERGENCY_COOLDOWN,
   STATE_EMERGENCY_EXIT_PENDING,
   STATE_BASKET_INCONSISTENT,
   STATE_PERSISTENCE_MISMATCH,
   STATE_CATASTROPHIC_PROTECTION_FAILED,
   STATE_SESSION_LOCK
  };


// LUMERA PRO - estados de engenharia fail-safe.
enum ENUM_PERSISTENCE_STATE
  {
   PERSIST_NONE = 0,
   PERSIST_OK,
   PERSIST_STALE_FLAT,
   PERSIST_SCHEMA_OLD,
   PERSIST_SCHEMA_UNSUPPORTED,
   PERSIST_CHECKSUM_INVALID,
   PERSIST_IDENTITY_MISMATCH,
   PERSIST_POSITION_MISMATCH,
   PERSIST_EXECUTION_AMBIGUOUS,
   PERSIST_MISMATCH
  };

// P0 RC7 - estado de confirmacao da execucao separado da persistencia.
// Timeout nunca significa falha por si so: primeiro entra em reconciliacao.
enum ENUM_EXECUTION_CONFIRM_STATE
  {
   EXEC_NONE = 0,
   EXEC_SERVER_ACCEPTED,
   EXEC_AWAITING_EVIDENCE,
   EXEC_PARTIALLY_FILLED,
   EXEC_CONFIRMED,
   EXEC_RECONCILIATION_REQUIRED,
   EXEC_RECOVERED_CONFIRMED,
   EXEC_AMBIGUOUS,
   EXEC_UNRESOLVED,
   EXEC_FAILED
  };

enum ENUM_RECOVERY_THESIS_STATE
  {
   RECOVERY_THESIS_VALID = 0,
   RECOVERY_THESIS_WARNING,
   RECOVERY_THESIS_INVALIDATED
  };

// RC11-S1 - estado real do Recovery. Grid atingido nao equivale a ordem enviada.
enum ENUM_RECOVERY_RUNTIME_STATE
  {
   RECOVERY_WAITING_GRID = 0,
   RECOVERY_GRID_REACHED,
   RECOVERY_CHECKING_GATES,
   RECOVERY_BLOCKED_SESSION,
   RECOVERY_BLOCKED_MARKET_WINDOW,
   RECOVERY_BLOCKED_NEWS,
   RECOVERY_BLOCKED_EXTERNAL_NEWS,
   RECOVERY_BLOCKED_SPREAD,
   RECOVERY_BLOCKED_SHOCK,
   RECOVERY_BLOCKED_THESIS,
   RECOVERY_BLOCKED_MARGIN,
   RECOVERY_BLOCKED_EXPOSURE,
   RECOVERY_BLOCKED_ORDER_COOLDOWN,
   RECOVERY_BLOCKED_EXECUTION_PENDING,
   RECOVERY_BLOCKED_OTHER,
   RECOVERY_APPROVED_FOR_PREFLIGHT,
   RECOVERY_PREFLIGHT_APPROVED,
   RECOVERY_ORDER_REQUESTED,
   RECOVERY_AWAITING_CONFIRMATION,
   RECOVERY_CONFIRMED,
   RECOVERY_ORDER_REJECTED
  };


enum ENUM_NEWS_STATE
  {
   NEWS_CLEAR = 0,
   NEWS_BLOCKED,
   NEWS_UNAVAILABLE
  };

//+------------------------------------------------------------------+
//| LUMERA PRO - External News Intelligence                           |
//| News externa e' informacao/protecao. Nunca possui autoridade      |
//| isolada para criar uma ordem ou elevar o score estrategico.       |
//+------------------------------------------------------------------+
enum ENUM_EXTERNAL_NEWS_MODE
  {
   EXTERNAL_NEWS_OFF      = 0,
   EXTERNAL_NEWS_OPTIONAL = 1,
   EXTERNAL_NEWS_REQUIRED = 2
  };

enum ENUM_EXTERNAL_NEWS_STATE
  {
   EXT_NEWS_CLEAR = 0,
   EXT_NEWS_WATCH,
   EXT_NEWS_CAUTION,
   EXT_NEWS_DIRECTIONAL_WATCH,
   EXT_NEWS_BLOCK_LONG,
   EXT_NEWS_BLOCK_SHORT,
   EXT_NEWS_FULL_BLOCK,
   EXT_NEWS_SHOCK,
   EXT_NEWS_UNAVAILABLE,
   EXT_NEWS_STALE
  };

enum ENUM_EXTERNAL_NEWS_SOURCE_MODE
  {
   EXTERNAL_NEWS_SOURCE_NORMALIZED_ENDPOINT = 0,
   EXTERNAL_NEWS_SOURCE_DIRECT_PROVIDERS     = 1,  // compatibilidade: WebRequest sincrono dentro do EA
   EXTERNAL_NEWS_SOURCE_LOCAL_BRIDGE         = 2   // producao: snapshot local, sem rede no event loop
  };

enum ENUM_NEWS_PROVIDER_KIND
  {
   NEWS_PROVIDER_NONE = 0,
   NEWS_PROVIDER_EXTERNAL_HTTP,
   NEWS_PROVIDER_DIRECT_MULTI,
   NEWS_PROVIDER_HISTORICAL_REPLAY,
   NEWS_PROVIDER_LOCAL_BRIDGE
  };

enum ENUM_PERFORMANCE_MODE
  {
   PERF_OFF        = 0,
   PERF_ALERTS     = 1,
   PERF_DIAGNOSTIC = 2
  };

enum ENUM_DIRECT_NEWS_PROVIDER_ID
  {
   DIRECT_NEWS_FED = 0,
   DIRECT_NEWS_BLS,
   DIRECT_NEWS_BEA,
   DIRECT_NEWS_GDELT,
   DIRECT_NEWS_BENZINGA,
   DIRECT_NEWS_TRADING_ECONOMICS,
   DIRECT_NEWS_FXSTREET,
   DIRECT_NEWS_KITCO,
   DIRECT_NEWS_PROVIDER_COUNT
  };

// Contrato tecnico INewsProvider.
// Live/Demo pode usar endpoint normalizado unico OU provedores diretos.
// Tester continua separado e somente e' validado por replay historico.
struct INewsProvider
  {
   ENUM_NEWS_PROVIDER_KIND kind;
   string                  name;
   bool                    available;
   datetime                lastHeartbeatUTC;
   datetime                lastSuccessfulUpdateUTC;
  };

struct DirectNewsProviderStatus
  {
   string   name;
   bool     enabled;
   bool     configured;
   bool     available;
   int      lastHttpStatus;
   datetime lastPollUTC;
   datetime lastAttemptUTC;
   datetime lastSuccessfulUpdateUTC;
   datetime lastFailureUTC;
   datetime lastPublishedUTC;
   datetime nextEligibleRequestUTC;
   string   lastEventId;
   string   lastTitle;
   string   lastError;
   string   lastRequestId;
   string   lastParseResult;
   int      lastLatencyMs;
   int      lastPayloadBytes;
   int      consecutiveFailures;
   int      backoffLevel;
   datetime circuitUntilUTC;
   string   circuitState; // HEALTHY/DEGRADED/COOLDOWN/CIRCUIT_OPEN/DISABLED
   int      suppressedFailures;
  };

struct ExternalNewsSnapshot
  {
   bool                     valid;
   ENUM_EXTERNAL_NEWS_STATE state;
   datetime                 firstSeenUTC;
   datetime                 publishedUTC;
   datetime                 receivedUTC;
   datetime                 lastUpdateUTC;
   datetime                 lastHeartbeatUTC;
   datetime                 lastSuccessfulUpdateUTC;
   int                      dataAgeSeconds;
   string                   providerState;
   string                   eventId;
   string                   eventClusterId;
   string                   sourceClass;
   int                      sourcesCount;
   string                   affectedCurrencies;
   string                   affectedAssets;
   string                   category;
   int                      severity;
   double                   confidence;
   string                   directionalHypothesis;
   string                   potentialDirection;
   int                      impactTTL;
   bool                     nativeCalendarMatch;
   bool                     marketConfirmation;
   bool                     strategyConfirmation;
   string                   reason;
  };


enum ENUM_RECOVERY_RISK_CAP_MODE
  {
   RECOVERY_RISK_CAP_MONEY = 0,
   RECOVERY_RISK_CAP_EQUITY_PERCENT = 1
  };

// LUMERA PRO - unidade do trailing.
// PONTOS trata 100 pontos como a mesma coisa com 0.01 ou com 0.31 lote.
// DINHEIRO normaliza pelo volume aberto: e' o que voce realmente arrisca.
enum ENUM_TRAIL_UNIT
  {
   TRAIL_UNIT_POINTS = 0,   // pontos (v1.08)
   TRAIL_UNIT_MONEY  = 1    // moeda da conta
  };

// RC9 - autoridades independentes.
enum ENUM_PROFIT_MANAGEMENT_MODE
  {
   PROFIT_TAKE_PROFIT      = 0,
   PROFIT_TRAILING         = 1,
   PROFIT_TARGET_TRAILING  = 2
  };

enum ENUM_DAILY_LOSS_POLICY
  {
   DAILY_LOSS_BLOCK_NEW_BASKETS = 0,
   DAILY_LOSS_FLATTEN_ACTIVE_BASKET = 1
  };

enum ENUM_EMERGENCY_MODE
  {
   EMERGENCY_ACCOUNT_EQUITY = 0,
   EMERGENCY_MARGIN_LEVEL   = 1,
   EMERGENCY_EQUITY_OR_MARGIN = 2
  };

enum ENUM_UI_LIFECYCLE_STATE
  {
   UI_UNINITIALIZED=0, UI_BUILDING, UI_ACTIVE, UI_MINIMIZED, UI_SHUTTING_DOWN, UI_DESTROYED
  };

// RC10 UI P0 - cada objeto pertence explicitamente a um modo visual.
enum ENUM_PANEL_OBJECT_GROUP
  {
   UI_COMMON=0,
   UI_FULL_ONLY,
   UI_MIN_ONLY
  };

enum ENUM_BROKER_PROFIT_PROTECTION_STATE
  {
   BROKER_PROFIT_NONE=0,
   BROKER_PROFIT_ARMED,
   BROKER_PROFIT_PENDING,
   BROKER_PROFIT_CONFIRMED,
   BROKER_PROFIT_FAILED
  };

// RC11 - lifecycle semantico do Profit Manager. A autoridade pertence ao basket.
enum ENUM_PROFIT_LIFECYCLE_STATE
  {
   PROFIT_TARGET_PENDING=0,
   PROFIT_TARGET_REACHED,
   RUNNER_ACTIVE,
   PROFIT_FLOOR_ACTIVE,
   PROFIT_EXIT_PENDING,
   PROFIT_EXIT_CONFIRMED
  };

enum ENUM_FINAL_NET_STATUS
  {
   FINAL_NET_NOT_APPLICABLE=0,
   FINAL_NET_PENDING_RECONCILIATION,
   FINAL_NET_CONFIRMED
  };

// RC11-S2 - estado runtime do reconciliador final. Nao altera schema persistido.
enum ENUM_FINAL_RECON_RUNTIME_STATE
  {
   FINAL_RECON_IDLE=0,
   FINAL_RECON_WAIT_HISTORY,
   FINAL_RECON_SCANNING,
   FINAL_RECON_CONFIRMED
  };

enum ENUM_PANEL_THEME
  {
   PANEL_THEME_PDA      = 0,   // padrao oficial (PDA XAU) - verde lima
   PANEL_THEME_GRAPHITE = 1,   // cinza / preto
   PANEL_THEME_PRICE    = 2,   // laranja / vermelho
   PANEL_THEME_CYAN     = 3,   // ciano
   PANEL_THEME_CUSTOM   = 4    // usa InpCustomAccent
  };

input group "=== Identidade / Execucao ==="

input string   InpAllowedSymbol                  = "XAUUSD";       // Simbolo permitido
input bool     InpAllowBrokerSuffix              = true;           // Aceitar sufixo da corretora (XAUUSDm, .raw)
input ulong    InpMagicNumber                    = 25082601;       // Magic number (identifica as ordens deste EA)
input bool     InpAllowBuy                       = true;           // Permitir COMPRA
input bool     InpAllowSell                      = true;           // Permitir VENDA
input int      InpDeviationPoints                = 30;             // Desvio maximo aceito na execucao (pontos)
input int      InpOrderFailureCooldownSeconds    = 60;             // Pausa apos ordem rejeitada (segundos)

input group "=== Lote / Recovery ==="
input double   InpInitialLot                     = 0.01;           // Lote da PRIMEIRA entrada
input double   InpMultiplier                     = 2.0;            // Multiplicador do lote a cada recovery
input int      InpMaxRecoveryLevels              = 6;             // Maximo de recoveries (0 = martingale desligado)
input ENUM_RECOVERY_GRID_MODE InpRecoveryGridMode= RECOVERY_GRID_ATR; // Distancia do grid: fixa ou por ATR
input int      InpGridDistancePoints             = 200;            // Grid FIXO: distancia entre pernas (pontos)
input double   InpGridATRMultiplier              = 2.00;           // Grid ATR: multiplo do ATR
// LUMERA PRO - piso e teto do grid. Sem piso, o ATR baixo da madrugada faz o
// grid encolher justamente na faixa de liquidez fina; sem teto, um pico
// de ATR abre um grid que nunca e' alcancado.
input int      InpGridMinPoints                  = 300;            // Grid: minimo em pontos
input int      InpGridMaxPoints                  = 800;            // Grid: maximo em pontos
// GLOSSARIO (vale para os dois blocos de trailing abaixo)
//
//   POSICAO UNICA = so existe 1 operacao aberta (ainda sem recovery).
//   CESTO         = 2 ou mais operacoes abertas (ja entrou no grid).
//                   O volume e' maior, entao os valores tambem sao.
//
//   ATIVA   = lucro necessario para o trailing comecar a agir.
//   RECUO   = quanto o preco pode voltar do pico antes de fechar.
//   PASSO   = movimento minimo para reposicionar o SL (evita spam).
//====================================================================
input group "=== Gestao de Lucro ==="
input ENUM_PROFIT_MANAGEMENT_MODE InpProfitManagementMode = PROFIT_TARGET_TRAILING; // TP / TRAILING / TARGET+TRAILING
input ENUM_TRAIL_UNIT InpTrailUnit               = TRAIL_UNIT_MONEY; // Unidade: pontos ou moeda da conta
input double   InpSingleProfitTargetMoney        = 3.00;  // Target posicao unica em dinheiro
input double   InpBasketProfitTargetMoney        = 10.00; // Target basket em dinheiro
input bool     InpPreTargetProtectionEnabled     = false; // RC11 reservado; TARGET+TRAILING nao concede autoridade pre-target
input double   InpPreTargetActivationSingleMoney = 1.00;  // Single: ativa protecao pre-meta ($)
input double   InpPreTargetActivationBasketMoney = 2.00;  // Basket: ativa protecao pre-meta ($)
input double   InpPreTargetDistanceSingleMoney   = 0.75;  // Single: recuo pre-meta ($)
input double   InpPreTargetDistanceBasketMoney   = 1.50;  // Basket: recuo pre-meta ($)
input int      InpInitialTPPoints                = 150;   // Target posicao unica em pontos
input int      InpBasketTPPoints                 = 150;   // Target basket em pontos
input int      InpTrailingActivationPoints       = 100;   // TRAILING puro: ativacao single em pontos
input int      InpTrailingPoints                 = 80;    // Distancia single em pontos
input int      InpTrailingStepPoints             = 20;    // Passo single em pontos
input int      InpBasketTrailActivationPoints    = 100;   // TRAILING puro: ativacao basket em pontos
input int      InpBasketTrailingPoints           = 70;    // Distancia basket em pontos
input int      InpBasketTrailingStepPoints       = 20;    // Passo basket em pontos
input int      InpMinLockPoints                  = 30;    // Piso minimo protegido em pontos
input double   InpTrailActivationMoney           = 3.00;  // TRAILING puro: ativacao single em dinheiro
input double   InpTrailDistanceMoney             = 1.50;  // Distancia single em dinheiro
input double   InpTrailStepMoney                 = 0.30;  // Passo single em dinheiro
input double   InpBasketTrailActivationMoney     = 10.00; // TRAILING puro: ativacao basket em dinheiro
input double   InpBasketTrailDistanceMoney       = 5.00;  // Distancia basket em dinheiro
input double   InpBasketTrailStepMoney           = 0.50;  // Passo basket em dinheiro
input double   InpMinLockMoney                   = 0.50;  // Piso minimo protegido em dinheiro
input int      InpTrailMinDistancePoints         = 25;    // Piso tecnico do SL
input double   InpEstimatedExitCostPerLotFallback = 0.00; // Fallback de custo de saida

input group "=== Tendencia / ATR ==="
input ENUM_TREND_FILTER_MODE InpTrendFilterMode  = TREND_EMA200_HARD; // Filtro de tendencia EMA200
input int      InpTrendEMAPeriod                 = 200;            // Periodo da EMA de tendencia
input int      InpTrendConfirmBars               = 5;              // Velas de confirmacao (modo HARD)
input int      InpATRPeriod                      = 14;             // Periodo do ATR

input group "=== Liquidez ==="
input int      InpSwingDepth                     = 2;              // Profundidade do pivo (velas de cada lado)
input int      InpLiquidityLookback              = 180;            // Velas analisadas para achar liquidez
input int      InpExtremeLookbackFast            = 60;             // Extremo rapido (velas)
input int      InpExtremeLookbackSlow            = 120;            // Extremo lento (velas)
input double   InpEqualLiquidityATR              = 0.08;           // Tolerancia de topos/fundos iguais (x ATR)
input int      InpEqualLiquidityMinPoints        = 30;             // Tolerancia minima de topos/fundos iguais (pontos)
input double   InpSweepMinATR                    = 0.03;           // Penetracao MINIMA para valer sweep (x ATR)
input double   InpSweepMaxATR                    = 0.80;           // Penetracao MAXIMA para valer sweep (x ATR)
input double   InpLiquidityNearATR               = 0.10;           // Distancia p/ considerar proximo do nivel (x ATR)
input double   InpMinEntryLiquidityScore         = 40.0;           // Score MINIMO de liquidez para entrar (0-100)

input group "=== Candle Flow ==="
input int      InpFlowLookback                   = 3;              // Velas usadas no fluxo
input bool     InpUseTickVolume                  = true;           // Usar volume de ticks no score
input int      InpVolumeLookback                 = 20;             // Velas para a media de volume
input double   InpVolumeFullScoreRatio           = 1.20;           // Razao de volume para pontuar cheio
input double   InpMinFlowScore                   = 60.0;           // Score MINIMO de fluxo para entrar (0-100)
input double   InpFlowDominance                  = 10.0;           // Vantagem minima de um lado sobre o outro
input double   InpMinCombinedScore               = 65.0;           // Score COMBINADO minimo para entrar (0-100)

input group "=== Gestao de Perda ==="
input bool     InpLossManagementEnabled          = false;          // Autoridade de saida ordinaria por perda
input ENUM_BASKET_STOP_MODE InpBasketStopMode    = BASKET_STOP_DISABLED;
input double   InpBasketStopPercent              = 7.50;
input double   InpBasketStopMoney                = 150.00;
input int      InpBasketStopPoints               = 300;
input bool     InpDailyLossEnabled               = true;
input ENUM_DAILY_LOSS_POLICY InpDailyLossPolicy  = DAILY_LOSS_BLOCK_NEW_BASKETS;
input double   InpDailyLossLimitPct              = 5.0;

input group "=== Seguranca de Execucao ==="
input double   InpMinMarginLevelPct              = 500.0;
input double   InpMaxBasketVolume                = 0.65;
input double   InpMaxSpreadATRPercent            = 25.0;
input double   InpMinStopRoomGrids               = 1.0;

input group "=== Protecao Emergencial ==="
input bool     InpEmergencyProtectionEnabled     = true;
input ENUM_EMERGENCY_MODE InpEmergencyMode       = EMERGENCY_ACCOUNT_EQUITY;
input double   InpEmergencyAccountLossPct        = 12.0;
input double   InpEmergencyMarginLevelPct        = 0.0;
input int      InpPostEmergencyCooldownSeconds   = 300;

input group "=== Recovery / Exposure Admission ==="
input bool     InpRecoveryExposureCapEnabled = true;            // false = sem cap local de risco de Recovery
input ENUM_RECOVERY_RISK_CAP_MODE InpRecoveryExposureCapMode = RECOVERY_RISK_CAP_MONEY;
input double   InpRecoveryExposureCapMoney       = 150.00;
input double   InpRecoveryExposureCapPercent     = 7.50;
input bool     InpRequireCatastrophicBrokerStop  = true;


// RC9 - aliases internos de compatibilidade; nao aparecem como inputs.
#define InpUseDynamicTrailing true
#define InpUseBasketDynamicTrailing true
#define InpUseElasticTP false
#define InpMaxAccountFloatingLossPct InpEmergencyAccountLossPct
#define InpRecoveryRiskCapMode InpRecoveryExposureCapMode
#define InpRecoveryRiskCapMoney InpRecoveryExposureCapMoney
#define InpRecoveryRiskCapPercent InpRecoveryExposureCapPercent

input group "=== Sessao do Simbolo (v1.09) ==="
// Le as sessoes reais do simbolo na corretora via SymbolInfoSessionTrade.
// Nada de horario fixo no codigo: funciona em qualquer broker/fuso.
input bool     InpUseSessionFilter               = true;           // Ligar filtro de sessao da corretora
input int      InpBlockMinutesAfterOpen          = 15;             // Nao operar nos primeiros X min da sessao
input int      InpBlockMinutesBeforeClose        = 30;             // Nao operar nos ultimos X min da sessao
input bool     InpForceCloseBeforeSessionEnd     = false;          // Fechar o cesto antes do fim da sessao
input int      InpForceCloseMinutesBefore        = 5;              // Fechar o cesto X min antes do fim

input group "=== Janelas de mercado (GMT) - v1.10 ==="
// GMT e' o unico referencial estavel: o horario do servidor muda com o
// DST da corretora e o seu horario local muda com o seu fuso. O offset
// do servidor e' medido em tempo real por TimeTradeServer()-TimeGMT().
// Formato: "HH:MM-HH:MM,HH:MM-HH:MM"  (aceita janela cruzando meia-noite)
input bool     InpUseMarketWindowFilter          = false;          // Bloquear janelas de mercado (GMT)
input string   InpBlackoutWindowsGMT             = "06:00-09:00";  // Janelas GMT bloqueadas

input group "=== Meta Diaria ==="
input double   InpDailyProfitTarget              = 150.00;         // Meta de lucro do dia - para de operar ($)

input group "=== Noticias ==="
input bool     InpUseNewsFilter                  = true;           // Ligar filtro de noticias
input bool     InpNewsBlocksNewBasket            = true;           // Calendario/News bloqueia novo L0
input bool     InpNewsBlocksRecovery             = true;           // Calendario/News bloqueia Recovery de basket existente
input int      InpMinutesBeforeNews              = 30;             // Bloquear X min ANTES da noticia
input int      InpMinutesAfterNews               = 30;             // Bloquear X min DEPOIS da noticia
input int      InpCalendarLookaheadHours          = 24;             // Horizonte informativo do proximo evento relevante
input ENUM_CALENDAR_EVENT_IMPORTANCE InpMinNewsImportance = CALENDAR_IMPORTANCE_HIGH; // Importancia minima da noticia
input bool     InpTesterAllowNewsBypass           = false;          // Tester: bypass EXPLICITO; false = fail-closed
input double   InpRecoveryShockATRMultiplier      = 2.50;           // Choque: range M1 atual / ATR14


input group "=== External News Intelligence ==="
// Arquitetura de producao:
// 1) LOCAL_BRIDGE: EA le snapshot local pronto; nenhuma rede entra no event loop.
// Compatibilidade:
// 2) DIRECT_PROVIDERS / NORMALIZED_ENDPOINT usam WebRequest sincrono e ficam
//    limitados por timeout rigido. DIRECT_PROVIDERS nunca ganha autoridade
//    direcional sem classificacao validada.
input ENUM_EXTERNAL_NEWS_MODE InpExternalNewsMode  = EXTERNAL_NEWS_OPTIONAL; // REQUIRED = fail-closed se a camada externa ficar indisponivel
input ENUM_EXTERNAL_NEWS_SOURCE_MODE InpExternalNewsSourceMode = EXTERNAL_NEWS_SOURCE_LOCAL_BRIDGE;
input string   InpNewsBridgeSnapshotFile           = "LUMERA_PRO\\news_snapshot.txt"; // snapshot normalizado do News Bridge
input bool     InpNewsBridgeUseCommonFiles         = true;           // true = Terminal Common\Files
input int      InpNewsBridgePollSeconds            = 1;              // leitura local; sem HTTP
input string   InpExternalNewsEndpoint             = "";             // Somente modo NORMALIZED_ENDPOINT
input string   InpExternalNewsHeaders              = "";             // Somente modo NORMALIZED_ENDPOINT; nao entra em log/CSV/hash
input int      InpExternalNewsPollSeconds          = 15;             // Cadencia do endpoint normalizado
input int      InpExternalNewsStaleSeconds         = 120;            // Heartbeat agregado mais antigo => STALE
input int      InpExternalNewsTimeoutMs            = 800;            // Compatibilidade HTTP: efetivo sempre 500..1500 ms
input string   InpHistoricalNewsReplayFile         = "";             // Tester: CSV de replay; vazio => NOT_VALIDATED

input group "=== News Providers Diretos ==="
// Credenciais abaixo NUNCA sao gravadas em log/CSV/ConfigHash.
// O scheduler executa no maximo UM WebRequest por ciclo do Timer.
input bool     InpNewsUseFedMonetary               = true;           // FED oficial: press_monetary.xml
input bool     InpNewsUseBlsLatest                 = true;           // BLS oficial: bls_latest.rss
input bool     InpNewsUseBeaReleases               = true;           // BEA oficial: rss.xml
input bool     InpNewsUseGdelt                     = true;           // GDELT DOC API - sem chave
input bool     InpNewsUseKitco                     = true;           // Kitco: endpoint legado pode nao fornecer RSS estruturado
input bool     InpNewsUseBenzinga                  = false;          // Requer API key
input string   InpBenzingaApiKey                   = "";             // Segredo: nao compartilhar/logar
input bool     InpNewsUseTradingEconomics          = false;          // Requer API key
input string   InpTradingEconomicsApiKey           = "";             // Segredo: enviado em Authorization header
input bool     InpNewsUseFxStreet                  = false;          // Feed especifico para MetaTrader
input string   InpFxStreetClientKey                = "";             // Client Key FXStreet - segredo
input string   InpFxStreetItem                     = "englishnewscharts";
input int      InpDirectBreakingPollSeconds        = 15;             // GDELT/Benzinga/FXStreet/Kitco
input int      InpDirectOfficialPollSeconds        = 60;             // FED/BLS/BEA/TradingEconomics
input int      InpDirectWatchTTLSeconds            = 300;            // WATCH informacional; baseline de engenharia
input int      InpDirectMinHealthyProviders        = 2;              // REQUIRED: minimo de providers saudaveis
input int      InpNewsCircuitFailureThreshold      = 3;              // Falhas consecutivas antes de OPEN
input int      InpNewsBackoffBaseSeconds           = 60;             // 1m,2m,5m,10m,15m baseline
input int      InpNewsBackoffMaxSeconds            = 900;            // 15 minutos

input group "=== Diagnostico / Painel ==="
input bool     InpVerboseLogs                    = true;           // Log detalhado
input bool     InpShowPanel                      = true;           // Mostrar painel
input int      InpPanelX                         = 12;             // Painel: posicao X
input int      InpPanelY                         = 14;             // Painel: posicao Y
input ENUM_PANEL_THEME InpPanelTheme             = PANEL_THEME_CYAN; // Painel: tema de cores
input color    InpCustomAccent                   = C'0,214,255';   // Painel: cor de destaque (so no tema CUSTOM)
input bool     InpPanelStartMinimized            = false;          // Painel: iniciar recolhido
input int      InpExportDays                     = 7;              // CSV: quantos dias exportar

input group "=== Telemetria LUMERA PRO ==="
// Familias append-only: RUN_CONFIG, MARKET_STATE, SIGNAL_FUNNEL, BASKET_STATE,
// RECOVERY_DECISIONS, NEWS_INTELLIGENCE, RISK_STATE, EXECUTION,
// POSITION_MANAGEMENT e BASKET_SUMMARY.
input bool     InpEnableCsvTelemetry             = true;           // Ligar telemetria CSV
input bool     InpCsvBarsEveryBar                = true;           // MARKET_STATE por vela fechada
input string   InpCsvFolder                      = "LUMERA_PRO";   // Subpasta em MQL5\\Files
input int      InpCsvLiveIntervalSec             = 10;             // Snapshot extra com basket aberto (0=off)
input bool     InpTelemetryRequiredForTrading    = false;          // Falha persistente bloqueia apenas NOVA exposicao
input int      InpTelemetryMaxFileMB             = 25;             // Rotacao PARTxxx; nunca sobrescreve parte antiga
input int      InpTelemetryFailureThreshold      = 3;              // Falhas consecutivas para estado ERROR
input ENUM_PERFORMANCE_MODE InpPerformanceMode   = PERF_ALERTS;    // Producao: alertas + resumo agregado
input int      InpPerformanceSummarySeconds      = 60;             // Resumo agregado de performance


#define LUMPRO_MAX_LEGS 16
#define LUMPRO_MAX_OWNED_POSITION_IDS 32
#define LUMPRO_MAX_PENDING_DEALS 16
#define LUMPRO_EXEC_CONFIRM_WINDOW_SEC 10
#define LUMPRO_EXEC_RECONCILE_WINDOW_SEC 60
#define LUMPRO_EXEC_RETRY_SEC 2
#define LUMPRO_EXEC_HISTORY_SAFETY_SEC 5
#define LUMPRO_STATE_SCHEMA 1161
#define LUMPRO_EA_VERSION "1.182"
#define LUMPRO_PRODUCT_NAME "LUMERA PRO"
#define LUMPRO_PRODUCT_TAGLINE "Intelligent Trading & Risk Protection"
#define LUMPRO_PRODUCT_VERSION "1.18.2"
#define LUMPRO_BUILD_ID "LUMPRO-1.18.2-RC11-S2-RECOVERY-RECON-UI-PERF-STABILIZATION"
#define LUMPRO_RELEASE_STATE "RC11-S2"
#define LUMPRO_SCHEMA_VERSION "7"

struct BasketLegRecord
  {
   int                level;
   ulong              ticket;
   long               positionId;
   ulong              dealTicket;
   ENUM_POSITION_TYPE direction;
   double             volume;
   double             fillPrice;
   datetime           fillTime;
  };

struct BasketContractSnapshot
  {
   bool               active;
   ulong              basketId;
   long               accountLogin;
   string             server;
   string             symbol;
   ulong              magic;
   string             eaVersion;
   string             configHash;
   ENUM_POSITION_TYPE initialDirection;
   double             initialFillPrice;
   datetime           initialFillTime;

   ENUM_RECOVERY_GRID_MODE gridMode;
   int                gridDistancePoints;
   double             gridATRMultiplier;
   int                gridMinPoints;
   int                gridMaxPoints;
   double             multiplier;
   int                maxRecoveryLevels;

   ENUM_BASKET_STOP_MODE basketStopMode;
   double             basketStopConfiguredValue;
   double             basketRiskBudgetMoney;
   ENUM_RECOVERY_RISK_CAP_MODE recoveryRiskCapMode;
   double             recoveryRiskCapMoney;
   double             recoveryRiskCapPercent;
   double             maxBasketVolume;
   double             minStopRoomGrids;
   double             minMarginLevelPct;
   double             maxSpreadATRPercent;
   bool               catastrophicRequired;
   bool               lossManagementEnabled;
   bool               dailyLossEnabled;
   ENUM_DAILY_LOSS_POLICY dailyLossPolicy;
   bool               emergencyProtectionEnabled;
   ENUM_EMERGENCY_MODE emergencyMode;
   double             emergencyAccountLossPct;
   double             emergencyMarginLevelPct;
   ENUM_PROFIT_MANAGEMENT_MODE profitManagementMode;
   double             singleProfitTargetMoney;
   double             basketProfitTargetMoney;
   bool               preTargetProtectionEnabled;
   double             preTargetActivationSingleMoney;
   double             preTargetActivationBasketMoney;
   double             preTargetDistanceSingleMoney;
   double             preTargetDistanceBasketMoney;

   int                initialTPPoints;
   int                basketTPPoints;
   bool               useElasticTP;
   ENUM_TRAIL_UNIT    trailUnit;
   bool               useDynamicTrailing;
   int                trailActivationPoints;
   int                trailingPoints;
   int                trailingStepPoints;
   bool               useBasketDynamicTrailing;
   int                basketTrailActivationPoints;
   int                basketTrailingPoints;
   int                basketTrailingStepPoints;
   int                minLockPoints;
   double             trailActivationMoney;
   double             trailDistanceMoney;
   double             trailStepMoney;
   double             basketTrailActivationMoney;
   double             basketTrailDistanceMoney;
   double             basketTrailStepMoney;
   double             minLockMoney;
   int                trailMinDistancePoints;

   int                deviationPoints;
   ENUM_ORDER_TYPE_FILLING fillingMode;
   bool               useNewsFilter;
   int                minutesBeforeNews;
   int                minutesAfterNews;
   ENUM_CALENDAR_EVENT_IMPORTANCE minNewsImportance;
   bool               useSessionFilter;
   int                blockMinutesAfterOpen;
   int                blockMinutesBeforeClose;
   bool               forceCloseBeforeSessionEnd;
   int                forceCloseMinutesBefore;
   bool               useMarketWindowFilter;
   string             blackoutWindowsGMT;
   bool               testerAllowNewsBypass;
   double             recoveryShockATRMultiplier;
   double             estimatedExitCostPerLotFallback;

   int                recoveryLevel;
   datetime           basketStart;
   datetime           lastRecovery;
   double             peakProfit;
   bool               singleTrailActive;
   bool               basketTrailActive;
   ENUM_RECOVERY_THESIS_STATE thesisState;
   int                thesisConfirmCount;
   double             catastrophicStopPrice;
   bool               catastrophicConfirmed;
   double             peakNetMoney;
   double             moneyFloor;
   double             lastCommittedMoneyPeak;
   bool               moneyTrailActive;
   bool               profitTargetReached;
   datetime           targetReachedTime;
   double             targetReachedNet;
   double             realizedBasketPnL;
   double             maxTrailFloor;
   double             totalExecutedVolume;
   double             l0ExecutedVolume;
   double             recoveryExecutedVolume;
   int                maxRecoveryReached;
  };

struct BasketState
  {
   bool               active;
   ENUM_POSITION_TYPE direction;
   int                positions;
   int                recoveryLevel;
   double             totalVolume;
   double             averagePrice;
   double             worstEntry;
   double             lastExecutedLot;
   double             basketProfit;
   double             basketFloatingLoss;
   double             maxAdverseExcursion;
   double             maxFavorableExcursion;
   datetime           basketStart;
   datetime           lastRecovery;
   ulong              basketId;
  };

// RC11 - accounting economico do ciclo completo. Realizado e aberto coexistem
// ate o ultimo PositionID owned encerrar; partial close nunca zera contribuicao.
struct BasketEconomicLedger
  {
   bool     active;
   ulong    basketId;
   double   realizedProfit;
   double   realizedCommission;
   double   realizedFees;
   double   realizedSwap;
   double   openProjectedProfit;
   double   openProjectedSwap;
   double   openProjectedCosts;
   double   economicNet;
   double   economicPeakNet;
   double   targetMoney;
   bool     targetReached;
   datetime targetReachedTime;
   double   targetReachedNet;
   double   profitFloor;
   double   maxTrailFloor;
   int      openLegCount;
   int      closedLegCount;
   ENUM_FINAL_NET_STATUS finalNetStatus;
   double   finalEconomicNet;
   datetime lastUpdate;
  };

struct SignalContext
  {
   datetime signalBar;
   datetime activationBar;
   int      direction;
   double   liquidityLevel;
   double   liquidityScore;
   double   buyFlowScore;
   double   sellFlowScore;
   double   combinedScore;
   double   atr;
   double   spread;
   string   liquidityType;
  };

// LUMERA PRO - fotografia do mercado na vela fechada. Fonte unica para o
// painel e para a telemetria: sem isto os dois recalculavam separado e
// podiam divergir.
struct MarketSnapshot
  {
   bool     valid;
   datetime bar;
   double   atr,bid,ask,spreadPts,spreadAtrPct;
   double   ema,close1,distEmaPts;
   bool     trendBuy,trendSell;
   double   liqBuyScore,liqSellScore,liqBuyLevel,liqSellLevel;
   string   liqBuyType,liqSellType;
   double   flowBuy,flowSell;
   double   combBuy,combSell,combBest;
   double   volRatio;
   string   flowSide,trendLabel;
  };

struct LiquidityContext
  {
   bool   valid;
   double level;
   double score;
   string type;
  };

int       gHandleEMA = INVALID_HANDLE;
int       gHandleATR = INVALID_HANDLE;
double    gEMA[];
double    gATR[];
BasketState   gBasket;
SignalContext gLastSignal;
MarketSnapshot gSnap;
ENUM_EA_STATE gState = STATE_INIT;

datetime  gLastBarTime = 0;
datetime  gLastOrderFailureTime = 0;
string    gLastOrderFailurePrimaryReason = "";
datetime  gLastRecoveryBlockLogTime = 0;
datetime  gLastInconsistentLogTime = 0;
datetime  gLastTPFailLogTime = 0;
datetime  gLastNewsCheck = 0;
bool      gCachedNewsBlocked = false;
string    gCachedNewsName = "";
string    gCachedNewsCurrency = "";
datetime  gCachedNewsTime = 0;
ENUM_CALENDAR_EVENT_IMPORTANCE gCachedNewsImportance=CALENDAR_IMPORTANCE_NONE;
bool      gCalendarNextValid=false;
bool      gCalendarQueryAvailable=false;
string    gCalendarNextName="";
string    gCalendarNextCurrency="";
datetime  gCalendarNextTime=0;
ENUM_CALENDAR_EVENT_IMPORTANCE gCalendarNextImportance=CALENDAR_IMPORTANCE_NONE;
datetime  gCalendarLastSuccess=0;
datetime  gCalendarLastQuery=0;
string    gCalendarQueryResult="NOT_QUERIED";

bool      gRecoveryArmed = false; // compatibilidade: significa grid elegivel, NAO ordem enviada
datetime  gRecoveryArmedTime = 0;
double    gRecoveryArmedPrice = 0.0;
ENUM_RECOVERY_RUNTIME_STATE gRecoveryRuntimeState = RECOVERY_WAITING_GRID;
string    gRecoveryRuntimeReason = "";
int       gRecoveryRuntimeLevel = 0;
double    gRecoveryRuntimeVolume = 0.0;
datetime  gRecoveryRuntimeChangedAt = 0;
datetime  gRecoveryRuntimeLastTelemetry = 0;
bool      gRecoveryOrderSendCalled = false;
uint      gRecoveryTradeRetcode = 0;
// RC11-S2 P0: snapshot imutavel por DecisionID para eliminar TOCTOU do Grid.
double    gRecoveryDecisionReferenceWorstEntry = 0.0;
double    gRecoveryDecisionGridDistancePrice = 0.0;
double    gRecoveryDecisionGridDistancePoints = 0.0;
double    gRecoveryDecisionGridThresholdPrice = 0.0;
double    gRecoveryDecisionGridTriggerPrice = 0.0;
datetime  gRecoveryDecisionGridTriggerTime = 0;
int       gRecoveryDecisionDirection = 0;
double    gRecoveryDecisionNextVolume = 0.0;
double    gRecoveryDecisionPreflightPrice = 0.0;
double    gRecoveryDecisionFinalRevalidationPrice = 0.0;
double    gRecoveryDecisionRequestedPrice = 0.0;
double    gRecoveryDecisionFillPrice = 0.0;
double    gRecoveryDecisionSlippagePoints = 0.0;
double    gRecoveryDecisionSlippageMoney = 0.0;

bool      gDailyTargetLock = false;
bool      gDailyRiskLock = false;
datetime  gCurrentDayStart = 0;
double    gDayStartBalance = 0.0;
string    gExitReasonHint = "";
datetime  gLastEmergencyExitTime = 0;

bool      gPrevBasketActive = false;
int       gPrevBasketPositions = 0;
double    gLastKnownBasketTP = 0.0;

bool      gSingleDynamicTrailActive = false;
bool      gBasketDynamicTrailActive = false;

// LUMERA PRO (B6) - guarda anti-duplicacao de ordem.
// O terminal pode nao ter registrado a posicao recem aberta quando
// RefreshBasketState() roda logo apos o envio. Sem esta guarda, worstEntry
// e recoveryLevel ficam defasados e o mesmo nivel de grid pode ser enviado
// duas vezes no tick seguinte.
int       gExpectedPositions = 0;
datetime  gOrderSentTime     = 0;

// LUMERA PRO - cache do resultado do dia (bruto ganho / bruto perdido / liquido)
double    gDayGrossWin   = 0.0;
double    gDayGrossLoss  = 0.0;
double    gDayNet        = 0.0;
int       gDayWins       = 0;
int       gDayLosses     = 0;
datetime  gDayStatsRefresh = 0;
double    gWeekProfit  = 0.0;
double    gMonthProfit = 0.0;
double    gYearProfit  = 0.0;
int       gBasketsToday=0;
int       gBasketsWeek=0;
int       gBasketsMonth=0;
int       gBasketsYear=0;
int       gBasketWinsToday=0;
int       gBasketLossesToday=0;
double    gPerfProfitToday=0.0;
double    gPerfProfitWeek=0.0;
double    gPerfProfitMonth=0.0;
double    gPerfProfitYear=0.0;
double    gPerfActiveVolume=0.0;
double    gPerfCurrentBasketNet=0.0;
datetime  gPerfCurrentBasketStart=0;
datetime  gPerfCacheDayStart=0;
datetime  gPerfCacheWeekStart=0;
datetime  gPerfCacheMonthStart=0;
datetime  gPerfCacheYearStart=0;
double    gBestBasketToday=0.0;
double    gWorstBasketToday=0.0;
datetime  gPeriodRefresh = 0;

// LUMERA PRO - diagnostico da telemetria (aparece no painel)
long      gCsvRows        = 0;
int       gCsvErrors      = 0;
int       gCsvLastError   = 0;
datetime  gCsvLastErrLog  = 0;
datetime  gCsvLastLive    = 0;
string    gCsvBtnFeedback = "";
datetime  gCsvBtnUntil    = 0;
double    gDayWorstMAE     = 0.0;   // pior excursao adversa fechada no dia

// LUMERA PRO - controles manuais do painel (padrao PDA)
bool      gUserEntryPause        = false;
bool      gUserCloseConfirmArmed = false;
datetime  gUserCloseConfirmUntil = 0;

ENUM_ORDER_TYPE_FILLING gFillingMode = ORDER_FILLING_IOC;

// LUMERA PRO - autoridade congelada do basket e estado persistente.
BasketContractSnapshot gContract;
BasketLegRecord        gLegs[LUMPRO_MAX_LEGS];
int                    gLegCount=0;
ENUM_PERSISTENCE_STATE gPersistenceState=PERSIST_NONE;
int                    gPersistedSchemaDetected=0;
int                    gPersistenceMigrationFromSchema=0;
bool                   gPersistenceMigrationPending=false;
bool                   gPersistenceAutoReconciledFlat=false;
string                 gPersistenceDiagnostic="";
bool                   gBasketMixedDirection=false;
bool                   gCatastrophicProtectionFailed=false;
bool                   gEmergencyExitPending=false;
string                 gCurrentConfigHash="";
double                 gDailyEffectivePnL=0.0;
double                 gProjectedMarginLevel=0.0;
double                 gProjectedExposure=0.0;
double                 gPeakNetMoney=0.0;
double                 gMoneyFloor=0.0;
double                 gLastCommittedMoneyPeak=0.0;
bool                   gMoneyTrailActive=false;
bool                   gProfitTargetReached=false;
datetime               gProfitTargetReachedTime=0;
double                 gProfitTargetReachedNet=0.0;
ENUM_PROFIT_LIFECYCLE_STATE gProfitLifecycleState=PROFIT_TARGET_PENDING;
bool                   gProfitPendingLogged=false;
double                 gProfitDecisionCandidateFloor=0.0;
double                 gProfitDecisionPreviousFloor=0.0;
bool                   gPreTargetProtectionActive=false; // RC11: estrutura legada sem autoridade em TARGET+TRAILING
double                 gMaxTrailFloor=0.0;
BasketEconomicLedger   gEconomicLedger;
long                   gEconomicOwnedPositionIds[LUMPRO_MAX_OWNED_POSITION_IDS];
int                    gEconomicOwnedPositionCount=0;
bool                   gBasketReconciliationPending=false;
ENUM_FINAL_RECON_RUNTIME_STATE gFinalReconState=FINAL_RECON_IDLE;
datetime               gFinalReconStartedAt=0;
datetime               gFinalReconLastTelemetry=0;
int                    gFinalReconAttempts=0;
bool                   gFinalReconStartLogged=false;
string                 gBasketExitAuthority="NONE";
string                 gBasketExitReason="";
bool                   gExitPending=false;
string                 gExitPendingReason="";
string                 gExitPendingAuthority="";
double                 gLastNetMoneyPnL=0.0;
ENUM_BROKER_PROFIT_PROTECTION_STATE gBrokerProfitProtectionState=BROKER_PROFIT_NONE;
double                 gBrokerProfitProtectionPrice=0.0;
double                 gLastBrokerProtectedFloor=0.0;
datetime               gLastBrokerProtectionAttempt=0;
string                 gBrokerProfitProtectionReason="";
double                 gProjectedFreeMargin=0.0;
double                 gIncrementalMargin=0.0;
ENUM_UI_LIFECYCLE_STATE gUIState=UI_UNINITIALIZED;
bool                   gShuttingDown=false;
bool                   gPanelTransitionInProgress=false;
ulong                  gUILayoutGeneration=1;
string                 gPanelObjectRegistry[];
int                    gPanelResidualObjects=0;
double                 gLastEstimatedExitCost=0.0;
string                 gLastExitCostSource="NONE";

string                 gLastPrimaryBlockReason="";
ENUM_NEWS_STATE        gNewsState=NEWS_CLEAR;
datetime               gLastThesisEvalBar=0;

// LUMERA PRO - identidade de runtime / telemetria causal
string                 gRunID="";
string                 gAccountHash="";
ulong                  gTelemetrySequence=0;
ulong                  gSignalCounter=0;
ulong                  gDecisionCounter=0;
ulong                  gIntentCounter=0;
ulong                  gEventCounter=0;
string                 gCurrentSignalID="";
string                 gCurrentDecisionID="";
string                 gCurrentIntentID="";
string                 gCurrentEventID="";
bool                   gTelemetryHealthy=true;
int                    gTelemetryConsecutiveErrors=0;
string                 gTelemetryLastError="";
string                 gCurrentCsvPart="PART001";
datetime               gLastTelemetryHealthProbe=0;

// LUMERA PRO - External News Intelligence
INewsProvider          gExternalProvider;
ExternalNewsSnapshot   gExternalNews;
datetime               gLastExternalNewsPollUTC=0;
string                 gExternalNewsParity="NOT_VALIDATED";
string                 gExternalNewsProtection="NOT_REPLAYED";
ENUM_EXTERNAL_NEWS_STATE gLastExternalNewsStateLogged=EXT_NEWS_UNAVAILABLE;
string                 gLastExternalEventLogged="";
string                 gRecoveryDecisionID="";

// Provedores diretos: estado isolado por fonte. O agregado gExternalNews
// nunca usa uma falha individual como se fosse uma noticia.
DirectNewsProviderStatus gDirectNews[DIRECT_NEWS_PROVIDER_COUNT];
int                    gDirectRoundRobin=0;
// Evento ativo: somente manchete com PublishedUTC valido e dentro do TTL.
datetime               gDirectLastEventUTC=0;
string                 gDirectLastEventProvider="";
string                 gDirectLastEventTitle="";
// Ultima manchete recebida: apenas observabilidade do painel, pode ser antiga.
datetime               gDirectLastHeadlinePublishedUTC=0;
datetime               gDirectLastHeadlineReceivedUTC=0;
string                 gDirectLastHeadlineProvider="";
string                 gDirectLastHeadlineTitle="";

// Diagnostico da ultima chamada de rede (somente modos de compatibilidade).
ulong                  gNewsRequestCounter=0;
string                 gLastNewsRequestID="";
bool                   gLastNewsTransportCall=false;
int                    gLastNewsTransportError=0;
long                   gLastNewsRequestElapsedMs=0;
int                    gLastNewsPayloadBytes=0;

// Performance agregada: evita uma linha por segundo em producao.
struct PerfAggregate
  {
   ulong count;
   ulong totalUs;
   ulong maxUs;
  };
PerfAggregate          gPerfPanel;
PerfAggregate          gPerfTimer;
PerfAggregate          gPerfNewsScheduler;
PerfAggregate          gPerfNewsRequest;
datetime               gLastPerfSummaryUTC=0;

// Pesquisa causal por basket / telemetria agregada
int                    gBasketNewsEvents=0;
int                    gBasketNewsBlocks=0;
int                    gBasketThesisBlocks=0;
int                    gBasketRiskBlocks=0;
double                 gStageMAE[LUMPRO_MAX_LEGS];
double                 gStageMFE[LUMPRO_MAX_LEGS];
bool                   gResearchRestored=false;
ENUM_NEWS_STATE        gLastNativeNewsStateLogged=NEWS_UNAVAILABLE;
datetime               gLastNativeNewsEventLogged=0;


// Execucao aceita pelo servidor, mas ainda sem pos-condicao comprovada.
// P0 RC7: estado separado, parcial, reconciliacao e anti-duplicacao.
bool          gExecutionPending=false;
ENUM_EXECUTION_CONFIRM_STATE gExecutionState=EXEC_NONE;
bool          gPendingInitial=false;
int           gPendingDirection=0;
int           gPendingPositionsBefore=0;
int           gPendingExpectedRecoveryLevel=0;
double        gPendingRequestedVolume=0.0;
datetime      gPendingSentTime=0;
ulong         gPendingDealTicket=0;          // ImmediateDealID, pode ser zero.
ulong         gPendingOrderTicket=0;         // ResultOrder(), quando disponivel.
double        gPendingImmediatePrice=0.0;
double        gPendingImmediateVolume=0.0;
long          gPendingImmediatePositionId=0;
SignalContext gPendingSignal;
string        gPendingIntentID="";
string        gPendingRequestID="";
double        gPendingRequestedPrice=0.0;
double        gPendingRequestedSL=0.0;
double        gPendingRequestedTP=0.0;
uint          gPendingTradeRetcode=0;
bool          gPendingOrderCheckBool=false;
uint          gPendingOrderCheckRetcode=0;
string        gPendingOrderCheckComment="";

double        gPendingAccumulatedFillVolume=0.0;
double        gPendingWeightedFillValue=0.0;
long          gPendingMatchedPositionId=0;
ulong         gPendingMatchedPositionTicket=0;
ulong         gPendingLastMatchedDeal=0;
ulong         gPendingAsyncDealId=0;
long          gPendingAsyncPositionId=0;
ulong         gPendingReconciledDealId=0;
long          gPendingReconciledPositionId=0;
ulong         gPendingProcessedDeals[LUMPRO_MAX_PENDING_DEALS];
int           gPendingProcessedDealCount=0;
int           gPendingEvidenceCount=0;
datetime      gPendingReconciliationStarted=0;
datetime      gPendingLastReconcileAttempt=0;
string        gPendingReconciliationID="";
string        gPendingReconciliationMethod="";
string        gPendingPrimaryFailureReason="";

// Ultimo OrderCheck, usado para telemetria EXECUTION sem alterar a autoridade do preflight.
bool          gLastOrderCheckBool=false;
uint          gLastOrderCheckRetcode=0;
string        gLastOrderCheckComment="";
int           gLastOrderCheckClientError=0;
double        gLastLocalProjectedMargin=0.0;
double        gLastLocalProjectedMarginLevel=0.0;
double        gLastEffectiveMinMarginLevelPct=0.0;
string        gLastMarginThresholdSource="CFG_MIN_MARGIN_LEVEL";
double        gLastBrokerCheckBalance=0.0;
double        gLastBrokerCheckEquity=0.0;
double        gLastBrokerCheckProfit=0.0;
double        gLastBrokerCheckMargin=0.0;
double        gLastBrokerCheckFreeMargin=0.0;
double        gLastBrokerCheckMarginLevel=0.0;
string        gLastOrderCheckInternalReason="";

#define UI_DIRTY_LAYOUT   1
#define UI_DIRTY_STATUS   2
#define UI_DIRTY_MARKET   4
#define UI_DIRTY_POSITION 8
#define UI_DIRTY_RISK     16
#define UI_DIRTY_NEWS     32
#define UI_DIRTY_STATS    64
#define UI_DIRTY_CLOCK    128
#define UI_DIRTY_BUTTONS  256
#define UI_DIRTY_ALL      511
uint          gUIDirty=UI_DIRTY_ALL;
int           gCacheMaintenanceStage=0;
bool          gCacheMaintenanceRequested=false;

// RC11-S2 - jobs UI/CSV staged; nenhum trabalho pesado no click handler.
bool          gPanelPostToggleValidationPending=false;
bool          gPanelPostToggleTargetMinimized=false;
string        gPanelPostToggleTrigger="";
bool          gPanelLayoutsPrebuilt=false;

bool          gCsvExportJobPending=false;
bool          gCsvExportJobActive=false;
int           gCsvExportHandle=INVALID_HANDLE;
string        gCsvExportPath="";
datetime      gCsvExportFrom=0;
datetime      gCsvExportTo=0;
int           gCsvExportIndex=0;
int           gCsvExportTotal=0;
int           gCsvExportRows=0;
ulong         gCsvExportStartUs=0;
ulong         gLastPanelRenderUs=0;
string        gLastNewsResponseContentType="";

string    PFX = "LUMPRO_PANEL_";

// LUMERA PRO - estado do painel (recolhido / expandido)
bool      gPanelMinimized   = false;
bool      gPanelForceRedraw = false;
bool      gPanelToggleDisabled = false;

// LUMERA PRO - motor de diagnostico do painel (o que esta acontecendo / aguardando)
string    gSetupHead   = "AGUARDANDO PRIMEIRA VELA FECHADA";
string    gSetupDetail = "Motor pronto - proxima avaliacao no fechamento da vela M1";
int       gSetupLevel  = 1;   // 0=neutro  1=aguardando  2=bloqueado  3=pronto/ativo
bool      gSetupDiagnosisValid=false;
datetime  gSetupDiagnosisBar=0;
datetime  gSetupDiagnosisUpdatedAt=0;
string    gSetupDiagnosisCode="SETUP_WAIT_FIRST_BAR";

//--- geometria do painel (design fixo; geometria interna adaptada ao conteudo)
#define PANEL_W       520
#define PANEL_H_FULL  761
#define PANEL_H_MIN   92
#define PANEL_BUTTON_Y_FULL (PANEL_H_FULL - 67) // Rodape expandido: Y relativo dos botoes
#define CLOCK_Y_FULL  665
#define CLOCK_Y_MIN   66

//--- paleta do painel (preenchida por ApplyPanelTheme no OnInit)
color gcBg, gcCard, gcCardAlt, gcLine, gcTxt, gcMuted, gcUp, gcDown, gcWarn, gcAccent, gcAccentDk;
#define FONT_UI       "Segoe UI"
#define FONT_UI_B     "Segoe UI Semibold"
#define FONT_MONO     "Consolas"

//+------------------------------------------------------------------+
//| PROTOTIPOS - bloco unico, antes de qualquer definicao.            |
//| CORRECAO A1: na v1.07 LogEvent() era chamado antes de existir.    |
//+------------------------------------------------------------------+
bool     IsAllowedSymbol();
bool     IsNewBar();
bool     RefreshIndicators(int needBars=220);
void     ResetSignal(SignalContext &s);
void     ResetBasketStruct(BasketState &b);
void     RefreshBasketState();
void     HandleBasketTransition();
void     UpdateDailyState();
datetime DayStart(datetime t);
double   GetProfitFrom(datetime from,datetime to);
void     GetDayPnLBreakdown(datetime from,datetime to,double &grossWin,double &grossLoss,double &net,int &wins,int &losses);
void     RefreshDayStats(bool force=false);
void     RefreshPeriodStats(bool force=false);
double   GetTodayProfit();
double   GetMonthProfit();
double   GetDailyLossLimitMoney();
bool     DailyLossAuthorityActive();
string   GetLatestOwnExitReason();
bool     IsNewsBlocked(string &name,string &currency,datetime &when);
bool     CheckCurrencyNews(const string currency,const datetime now,string &event_name,datetime &event_time);
bool     IsSpreadAllowed(double atr,double &spreadPoints,double &spreadAtrPct);
bool     IsTrendAllowed(int direction);
void     EvaluateLiquidity(int direction,double atr,LiquidityContext &out);
bool     IsConfirmedSwingLow(int shift,int depth);
bool     IsConfirmedSwingHigh(int shift,int depth);
void     ConsiderLiquidityCandidate(int direction,double level,double baseScore,string type,double atr,LiquidityContext &best);
double   FindEqualLiquidityLevel(int direction,double atr);
double   FindExtremeLevel(int direction,int lookback);void     CalculateFlowScores(double &buyScore,double &sellScore,bool logResult=true);
double   BodyScore(int direction,int shift);
double   CloseLocationScore(int direction,int shift);
double   WickScore(int direction,int shift);
double   PersistenceScore(int direction,int lookback);
double   MicrostructureScore(int direction);
double   VolumeScore();
bool     BuildInitialSignal(SignalContext &sig);
bool     CanOpenNewBasket(const SignalContext &sig,string &reason);
bool     CanAttemptRecovery(int direction,double atr,string &reason);
ENUM_RECOVERY_RUNTIME_STATE LUMPRO_RecoveryStateForReason(string reason);
string   LUMPRO_RecoveryRuntimeStateText(ENUM_RECOVERY_RUNTIME_STATE state);
void     LUMPRO_SetRecoveryRuntimeState(ENUM_RECOVERY_RUNTIME_STATE state,string reason="",bool writeTelemetry=false,string telemetryEvent="");
void     LUMPRO_ResetRecoveryRuntimeState(string reason="");
bool     CfgRecoveryExposureCapEnabled();
bool     CfgNewsBlocksNewBasket();
bool     CfgNewsBlocksRecovery();
bool     LUMPRO_ValidateCriticalPanelObject(const string id,string &detail);
bool     SendInitialOrder(const SignalContext &sig);
bool     SendRecoveryOrder(int direction,double atr);
bool     PreflightOrder(ENUM_ORDER_TYPE type,double volume,double price,string &reason,double &projectedMarginLevel);
bool     TradeRetcodeSuccess(uint retcode);
ENUM_ORDER_TYPE_FILLING GetFillingMode();
double   NormalizeVolume(double lot);
double   ProjectedWorstCaseVolume();
void     ManageOpenBasketTick();
void     ArmRecoveryIfDistanceReached(double atr);
double   GetRecoveryDistancePrice(double atr);
void     UpdateBasketTP();
void     UpdateStaticBasketTP();
void     DoSinglePositionTrailing();
void     DoLegacySinglePositionTrailing();
void     DoBasketPositionTrailing();
bool     AdjustProtectionPrices(int direction,double &sl,double &tp);
double   ApplyMinLock(int direction,double desiredSL,double reference,double point,int lockPoints);
bool     SafePositionModify(ulong ticket,double sl,double tp,string scope);
string   ProfitRunnerPanelText();
void     EmergencyRiskCheck();
string   BasketStopModeToString();
string   BasketStopPanelText();
double   BasketStopMoneyValue();
void     CloseAllBasketPositions(string reason);
void     LogEvent(string event,string extra="");
string   StateToString(ENUM_EA_STATE state);
void     UpdateState();
void     CreatePanel();
void     DeletePanel();
void     UpdatePanel();
void     PanelRect(string name,int x,int y,int w,int h,color bg,color border);
void     PanelText(string name,string text,int x,int y,int size,color clr,string font,ENUM_ANCHOR_POINT anchor);
void     PanelBar(string name,int x,int y,int w,int h,double pct,color fill,color track);
void     PanelButton(string name,string text,int x,int y,int w,int h,int size,color txtClr,color bdClr,color bgClr);
void     TogglePanelMinimized();
void     ApplyPanelTheme();
void     UpdateClock();
int      ServerLocalDeltaMinutes();
string   DeltaHoursText(int deltaMin);
string   DayRolloverLocalText(int deltaMin);
void     PanelRow(string id,string caption,string value,int x,int y,int wRight,color valueClr);
void     PanelSection(string id,string txt,int x,int y);
string   PanelExternalNewsPt();
string   PanelExternalNewsDisplayStatePt();
string   PanelExternalNewsSummaryPt();
string   PanelExternalNewsHealthPt();
color    PanelExternalNewsColor();
void     LUMPRO_UITrendDisplay(string &directionText,string &confirmText,color &directionColor,color &confirmColor);
string   PanelNativeNewsPt();
string   PanelRecoveryThesisPt();
string   PanelPersistencePt();
string   PanelCatastrophicPt();
string   PanelRecoveryPermissionPt();
color    PanelPLColor(double v);
color    PanelLevelColor(int level);
void     BuildSetupDiagnosis(double bf,double sf,LiquidityContext &bl,LiquidityContext &sl);
void     LUMPRO_CommitSetupDiagnosis(datetime bar,double bf,double sf,const LiquidityContext &bl,const LiquidityContext &sl);
string   LUMPRO_SetupDiagnosisCodeFromHead(string head);
void     GetActivityStatus(string &head,string &det,int &level);
string   PtsText(double pts);
string   MoneyText(double v);
bool     IsEmergencyCooldownActive();
bool     IsAwaitingOrderConfirmation(string &reason);
bool     GetSessionBounds(bool &inSession,int &minsFromOpen,int &minsToClose);
bool     IsSessionWindowAllowed(string &reason);
bool     HasStopRoomForNextLeg(double atr,double newVolume,double &pointsToStop,double &gridPoints);
bool     IsMarketWindowAllowed(string &reason);
int      ServerGmtOffsetMinutes();
void     ClearCaches();
void     LUMPRO_MarkUIDirty(const uint flags);

ENUM_PANEL_OBJECT_GROUP LUMPRO_PanelObjectGroup(const string id);
bool     LUMPRO_PanelObjectShouldBeVisible(const ENUM_PANEL_OBJECT_GROUP group);
void     LUMPRO_ApplyPanelModeVisibility();
bool     LUMPRO_ValidatePanelMode(const bool minimized,string &detail);
void     LUMPRO_RestorePanelModeAtomic(const bool minimized,const string trigger);
void     LUMPRO_ServicePostToggleValidation();
void     LUMPRO_RenderPauseFastPath();
void     LUMPRO_ServiceCacheMaintenance();
void     LUMPRO_QueueCsvExport();
void     LUMPRO_ServiceCsvExport();
void     LUMPRO_RenderDirtyUI(const bool force);
void     LUMPRO_RegisterPanelObject(const string fullName);
void     LUMPRO_StalePanelSweep();
int      LUMPRO_PurgePanelObjects();
string   LUMPRO_ProfitModeText();
double   LUMPRO_ProfitTargetMoney(bool basketMode);
int      LUMPRO_ProfitTargetPoints(bool basketMode);
double   LUMPRO_PreTargetActivationMoney(bool basketMode);
double   LUMPRO_PreTargetDistanceMoney(bool basketMode);
string   LUMPRO_ProfitProtectionStateText();
string   LUMPRO_BrokerProfitProtectionStateText();
double   LUMPRO_BasketNetAtPrice(double closePrice,bool &ok);
bool     LUMPRO_SolveBrokerProfitStop(double floorMoney,double &solvedPrice,string &reason);
bool     LUMPRO_ApplyBrokerProfitProtection(double floorMoney,string phase);
void     LUMPRO_WriteProfitProtectionTelemetry(string eventName,string scope,double target,double solvedSL,uint retcode,string detail);
void     LUMPRO_ResetProfitProtectionForBasketTransition();
void     LUMPRO_WritePerformanceSnapshot(string trigger);
void     LUMPRO_RebuildPerformanceCache();
void     LUMPRO_UpdatePerformanceCacheFromDeal(ulong dealTicket);
void     LUMPRO_PerformanceCostBreakdown(datetime from,datetime to,double &commission,double &swap,double &fees);
void     LUMPRO_WriteTaxLedgerDeal(ulong dealTicket);
void     LUMPRO_WritePerformanceMetric(const string event_name,const ulong elapsed_us,const string detail);
void     LUMPRO_FlushPerformanceSummary(datetime nowUtc,bool force=false);
bool     ExportDealsCsv(string &outPath,int &rows);
datetime WeekStart(datetime t);
double   GetWeekProfit();
void     CaptureMarketSnapshot();
string   CsvFile(string kind);
bool     CsvWrite(string kind,string header,string line);
void     CsvBarRow(string decisao,string motivo);
void     CsvEventRow(string evento,string detalhe,double preco,double volume,string extra);
bool     CsvEventRow2(string evento,string detalhe);
void     CsvBasketRow(string reason,double realized,long durationSec,int prevPositions);
string   CsvNum(double v,int dig);
string   CsvSanitize(string t);
string   CsvErrText(int code);
double   MoneyToPoints(double money);
double   MoneyPerPoint();

// LUMERA PRO - contrato/persistencia/reconciliacao/confirmacao.
void     ResetContract(BasketContractSnapshot &c);
string   BuildCurrentConfigHash();
uint     Fnv1a32(const string s);
string   StateFileName();
bool     PersistBasketState(string reason);
bool     LoadPersistedBasketState();
bool     LoadPersistedBasketStateSchema(int acceptedSchema);
bool     MigrateState1160To1161();
bool     LUMPRO_ReconcilePersistenceAtStartup();
bool     LUMPRO_FinalizePendingStateMigration();
bool     LUMPRO_PersistenceBlocksTrading();
string   LUMPRO_PersistenceStateText();
int      LUMPRO_CurrentOwnedPositionsCount();
int      LUMPRO_CurrentOwnedOrdersCount();
bool     LUMPRO_ExecutionEvidenceAmbiguousAtStartup();
bool     LUMPRO_ArchiveOrDeletePersistedState(string tag,string &action);
bool     LUMPRO_InspectPersistedState(int &schema,bool &checksumOk,bool &identityOk,string &reason);
void     LUMPRO_ResetPersistenceRuntimeFlat(string reason);
void     ClearPersistedBasketState(string reason);
bool     ReconcileBasketStateAfterRestart();
void     CaptureOpenLegs();
bool     FreezeBasketContractFromConfirmedL0(ulong dealTicket,ulong positionTicket,double fillPrice,double fillVolume);
bool     ConfirmKnownDeal(ulong dealTicket,int direction,ulong &positionTicket,double &fillPrice,double &fillVolume,long &positionId,ulong &orderTicket);
bool     ConfirmTradeFill(ulong dealTicket,int direction,double requestedVolume,ulong &positionTicket,double &fillPrice,double &fillVolume,long &positionId);
string   ExecutionStateText(ENUM_EXECUTION_CONFIRM_STATE s);
string   PendingExecutionFileName();
void     ResetPendingExecutionState();
bool     PersistPendingExecutionState(string reason);
bool     LoadPendingExecutionState();
void     ClearPendingExecutionState(string reason);
bool     PendingDealAlreadyProcessed(ulong dealTicket);
bool     FindOwnedPositionByIdentifier(long positionId,int direction,ulong &positionTicket,double &positionVolume);
bool     ProcessPendingDealEvidence(ulong dealTicket,string method,bool asyncEvent);
bool     ReconcilePendingExecution(string trigger);
bool     FinalizePendingExecution(string method,bool recovered);
void     MarkExecutionPending(bool initial,int direction,int positionsBefore,double requestedVolume,ulong dealTicket,ulong orderTicket,double immediatePrice,double immediateVolume,const SignalContext &sig);
void     ResolvePendingExecution();
void     RecoverPendingExecutionAfterRestart();
bool     SafePositionClose(ulong ticket,string reason);
double   GetOwnFloatingPnL();
double   EffectiveBasketRiskBudgetMoney();
bool     ProjectedRiskHardGate(int direction,double newVolume,double price,double atr,string &reason,double &projectedLoss,double &projectedMargin,double &projectedMarginLevel);
bool     ApplyCatastrophicBrokerProtection(string cause);
double   ComputeCatastrophicStopPrice();
int      CfgMaxRecoveryLevels();
double   CfgMultiplier();
double   CfgMaxBasketVolume();
double   CfgMinStopRoomGrids();
ENUM_RECOVERY_GRID_MODE CfgGridMode();
int      CfgGridDistancePoints();
double   CfgGridATRMultiplier();
int      CfgGridMinPoints();
int      CfgGridMaxPoints();
ENUM_BASKET_STOP_MODE CfgBasketStopMode();
int      CfgInitialTPPoints();
int      CfgBasketTPPoints();
bool     CfgUseElasticTP();
ENUM_TRAIL_UNIT CfgTrailUnit();
ENUM_NEWS_STATE GetNewsState(string &name,string &currency,datetime &when);
void     LUMPRO_RefreshNextRelevantCalendar(datetime now,bool force=false);
string   LUMPRO_CalendarOperationalState();
string   LUMPRO_CalendarDetailText();
string   LUMPRO_CalendarImportanceText(ENUM_CALENDAR_EVENT_IMPORTANCE importance);
void     LUMPRO_WriteCalendarTelemetry(string trigger);
bool     IsRecoveryShockBlocked(double atr,string &reason);
void     EvaluateRecoveryThesisOnClosedBar();
string   RecoveryThesisToString(ENUM_RECOVERY_THESIS_STATE s);
double   BasketEntryCostsRealized();
double   EstimateExitCost(string &source);
double   NetMoneyPnL();
void     DoTrueMoneyTrailing(bool basketMode);
bool     LUMPRO_IsBasketLifecycle();
void     LUMPRO_ResetEconomicLedger();
bool     LUMPRO_AddEconomicOwnedPositionId(long positionId);
bool     LUMPRO_IsEconomicOwnedPositionId(long positionId);
void     LUMPRO_RegisterCurrentEconomicOwnership();
void     LUMPRO_RegisterDealEconomicOwnership(ulong dealTicket);
bool     LUMPRO_DealBelongsToEconomicBasket(ulong dealTicket);
bool     LUMPRO_DealBelongsToEconomicBasketScanSafe(ulong dealTicket);
bool     LUMPRO_UpdateBasketEconomicLedger(bool writeSnapshot=false,string trigger="TICK");
double   LUMPRO_EconomicBasketNet();
void     LUMPRO_WriteBasketEconomicSnapshot(string trigger);
void     LUMPRO_WriteProfitDecisionTelemetry(string eventName,string detail="");
bool     LUMPRO_ReconcileFinalEconomicNet(string trigger);
string   LUMPRO_FinalNetStatusText();
string   LUMPRO_ProfitLifecycleText();
string   LUMPRO_ExitAuthorityForReason(string reason);
void     LUMPRO_ResetProfitLifecycleForNewBasket();
void     LUMPRO_SanitizeLegacyPreTargetAuthority();

// LUMERA PRO - identidade, News Intelligence e telemetria
datetime LUMPRO_NowUTC();
string   LUMPRO_AccountHash();
string   LUMPRO_NewId(string prefix,ulong &counter);
void     LUMPRO_InitializeRuntimeIdentity();
bool     LUMPRO_HasOwnedExposure();
void     LUMPRO_CleanupLegacyGlobalsIfSafe();

void     LUMPRO_ResetExternalNews();
string   LUMPRO_ExternalNewsStateText(ENUM_EXTERNAL_NEWS_STATE s);
ENUM_EXTERNAL_NEWS_STATE LUMPRO_ParseExternalNewsState(string s);
string   LUMPRO_PayloadValue(string payload,string key);
bool     LUMPRO_UpdateExternalNewsFromPayload(string payload,string providerName,datetime nowUtc);
bool     LUMPRO_UpdateLiveExternalNews(datetime nowUtc);
void     LUMPRO_InitDirectNewsProviders();
bool     LUMPRO_UpdateDirectExternalNews(datetime nowUtc);
bool     LUMPRO_PollOneDirectProvider(datetime nowUtc);
bool     LUMPRO_PollDirectProvider(int providerId,datetime nowUtc);
int      LUMPRO_EffectiveNewsTimeoutMs();
bool     LUMPRO_HttpGet(string url,string headers,int timeoutMs,string &body,int &httpStatus,string &errorText);
bool     LUMPRO_UpdateLocalNewsBridge(datetime nowUtc);
void     LUMPRO_WriteNewsRequestTelemetry(const string provider,const string requestId,const datetime attemptUtc,const string endpointLogical,const bool transportCall,const int httpStatus,const int mt5Error,const long elapsedMs,const int consecutiveFailures,const string stateBefore,const string stateAfter,const datetime cooldownUntil,const datetime nextEligible,const int payloadBytes,const string parseResult,const int freshnessAfter);
bool     LUMPRO_ExtractLatestRssTitle(string xml,string &title,string &eventId,datetime &publishedUTC);
bool     LUMPRO_ParsePublishedUtc(string raw,datetime &publishedUTC);
bool     LUMPRO_ExtractXmlTagValue(string xml,int startPos,string openTag,string closeTag,string &value);
bool     LUMPRO_JsonStringValue(string json,string key,string &value,int startPos=0);
bool     LUMPRO_JsonNumberValue(string json,string key,string &value,int startPos=0);
string   LUMPRO_JsonUnescape(string s);
string   LUMPRO_XmlUnescape(string s);
string   LUMPRO_DirectProviderName(int providerId);
bool     LUMPRO_DirectProviderEnabled(int providerId);
bool     LUMPRO_DirectProviderConfigured(int providerId);
int      LUMPRO_DirectProviderInterval(int providerId);
void     LUMPRO_RecomputeDirectNewsAggregate(datetime nowUtc);
void     LUMPRO_RecordDirectHeadline(int providerId,string eventId,string title,string sourceClass,datetime publishedUTC,datetime nowUtc);
bool     LUMPRO_DirectProviderIsHealthy(int providerId,datetime nowUtc);
string   LUMPRO_DirectProviderStatusShort(int providerId,datetime nowUtc);
string   LUMPRO_DirectProvidersPanelLine();
void     LUMPRO_WriteDirectProviderDiagnostic(int providerId,string trigger,string detail,datetime nowUtc);
int      LUMPRO_DirectHealthyCount(datetime nowUtc,int &configuredCount,int &enabledCount);
string   LUMPRO_DirectProviderHealthText();
bool     LUMPRO_UpdateHistoricalNewsReplay(datetime nowUtc);
void     LUMPRO_RefreshExternalNewsStaleness(datetime nowUtc);
void     LUMPRO_UpdateExternalNewsScheduler();
bool     LUMPRO_ExternalNewsAllowsDirection(int direction,string &reason);
void     LUMPRO_UpdateNewsMarketConfirmation();
string   LUMPRO_L0PermissionText();
string   LUMPRO_RecoveryPermissionNewsText();

string   LUMPRO_CommonTelemetryHeader();
string   LUMPRO_CommonTelemetryPrefix(string signalId="",string decisionId="",string intentId="",string eventId="");
string   LUMPRO_CsvEscape(string s);
string   LUMPRO_TelemetryFamilyForLegacyKind(string kind);
string   LUMPRO_TelemetryFilePath(string family,int part);
bool     LUMPRO_TelemetryWriteRaw(string family,string payloadHeader,string payload,bool critical=false);
bool     LUMPRO_TelemetryTradeAllowed(string &reason);
void     LUMPRO_WriteRunConfig();
void     LUMPRO_WriteSignalFunnel(const SignalContext &sig,bool hasSignal,string finalDecision,string primaryReason);
void     LUMPRO_WriteBasketState(string trigger);
void     LUMPRO_WriteRecoveryDecision(string decision,string primaryReason,string secondaryFlags,int requestedLevel,double requestedLot,double requiredDistance);
void     LUMPRO_WriteNewsIntelligence(string trigger);
void     LUMPRO_WriteRiskState(string trigger);
void     LUMPRO_WriteExecutionEx(string requestId,string intentId,string action,double requestedVolume,double requestedPrice,double requestedSL,double requestedTP,bool orderCheckBool,uint orderCheckRetcode,string orderCheckComment,bool orderSendBool,uint tradeRetcode,string tradeComment,double executedPrice,double executedVolume,ulong dealId,long positionId,double slippagePoints,double slippageMoney,string finalState,string executionStateBefore,string executionStateAfter,ulong serverOrderId,ulong immediateDealId,double immediatePrice,double immediateVolume,long immediatePositionId,ulong asyncDealId,long asyncPositionId,ulong reconciledDealId,long reconciledPositionId,double accumulatedFillVolume,string reconciliationMethod,string reconciliationResult,long reconciliationLatencyMs,int evidenceCount,string primaryFailureReason);
void     LUMPRO_WriteExecution(string requestId,string intentId,string action,double requestedVolume,double requestedPrice,double requestedSL,double requestedTP,bool orderCheckBool,uint orderCheckRetcode,string orderCheckComment,bool orderSendBool,uint tradeRetcode,string tradeComment,double executedPrice,double executedVolume,ulong dealId,long positionId,double slippagePoints,double slippageMoney,string finalState);
void     LUMPRO_WritePositionManagement(string action,string scope,ulong ticket,double requestedSL,double requestedTP,uint retcode,string finalState,string detail);
void     LUMPRO_WriteBasketSummary(string reason,double realized,long durationSec,int prevPositions);
string   LUMPRO_EffectiveInputsSnapshot();
string   LUMPRO_NativeNewsStateText();





void LUMPRO_WritePerformanceSnapshot(string trigger)
  {
   // Uma operacao estatistica do LUMERA = um ciclo/basket encerrado.
   // Recovery legs e deals nao sao contabilizados como trades independentes.
   double wr=(gBasketsToday>0 ? (double)gBasketWinsToday/(double)gBasketsToday*100.0 : 0.0);
   double commission=0.0,swap=0.0,fees=0.0;
   datetime now=TimeCurrent();
   LUMPRO_PerformanceCostBreakdown(DayStart(now),now,commission,swap,fees);

   string header=
      "Trigger;BasketsDay;BasketsWeek;BasketsMonth;BasketsYear;"
      "WinsDay;LossesDay;NetDay;NetWeek;NetMonth;NetYear;"
      "GrossProfitDay;GrossLossDay;WinRateDay;CommissionDay;SwapDay;FeesDay;BestBasketDay;WorstBasketDay";
   string line=
      LUMPRO_CsvEscape(trigger)+";"+
      IntegerToString(gBasketsToday)+";"+IntegerToString(gBasketsWeek)+";"+
      IntegerToString(gBasketsMonth)+";"+IntegerToString(gBasketsYear)+";"+
      IntegerToString(gBasketWinsToday)+";"+IntegerToString(gBasketLossesToday)+";"+
      CsvNum(gPerfProfitToday,2)+";"+CsvNum(gPerfProfitWeek,2)+";"+
      CsvNum(gPerfProfitMonth,2)+";"+CsvNum(gPerfProfitYear,2)+";"+
      CsvNum(gDayGrossWin,2)+";"+CsvNum(gDayGrossLoss,2)+";"+CsvNum(wr,2)+";"+
      CsvNum(commission,2)+";"+CsvNum(swap,2)+";"+CsvNum(fees,2)+";"+
      CsvNum(gBestBasketToday,2)+";"+CsvNum(gWorstBasketToday,2);
   LUMPRO_TelemetryWriteRaw("PERFORMANCE",header,line,false);
  }

void LUMPRO_WriteTaxLedgerDeal(ulong dealTicket)
  {
   if((ENUM_ACCOUNT_TRADE_MODE)AccountInfoInteger(ACCOUNT_TRADE_MODE)!=ACCOUNT_TRADE_MODE_REAL) return;
   if(dealTicket==0 || !HistoryDealSelect(dealTicket)) return;
   if(HistoryDealGetString(dealTicket,DEAL_SYMBOL)!=_Symbol) return;
   if((ulong)HistoryDealGetInteger(dealTicket,DEAL_MAGIC)!=InpMagicNumber) return;
   ENUM_DEAL_ENTRY en=(ENUM_DEAL_ENTRY)HistoryDealGetInteger(dealTicket,DEAL_ENTRY);
   if(en!=DEAL_ENTRY_OUT && en!=DEAL_ENTRY_OUT_BY && en!=DEAL_ENTRY_INOUT) return;
   string header="AccountHash;Broker;Server;Symbol;Magic;BasketID;PositionID;OrderID;DealID;Direction;Volume;CloseServer;CloseUTC;ExitPrice;GrossProfit;Commission;Fee;Swap;NetResult;AccountCurrency;ExitReason;BuildID";
   double p=HistoryDealGetDouble(dealTicket,DEAL_PROFIT),c=HistoryDealGetDouble(dealTicket,DEAL_COMMISSION),f=HistoryDealGetDouble(dealTicket,DEAL_FEE),s=HistoryDealGetDouble(dealTicket,DEAL_SWAP);
   datetime ts=(datetime)HistoryDealGetInteger(dealTicket,DEAL_TIME);
   string line=gAccountHash+";"+LUMPRO_CsvEscape(AccountInfoString(ACCOUNT_COMPANY))+";"+LUMPRO_CsvEscape(AccountInfoString(ACCOUNT_SERVER))+";"+_Symbol+";"+StringFormat("%I64u",InpMagicNumber)+";"+StringFormat("%I64u",gBasket.basketId)+";"+StringFormat("%I64d",HistoryDealGetInteger(dealTicket,DEAL_POSITION_ID))+";"+StringFormat("%I64d",HistoryDealGetInteger(dealTicket,DEAL_ORDER))+";"+StringFormat("%I64u",dealTicket)+";"+EnumToString((ENUM_DEAL_TYPE)HistoryDealGetInteger(dealTicket,DEAL_TYPE))+";"+CsvNum(HistoryDealGetDouble(dealTicket,DEAL_VOLUME),4)+";"+TimeToString(ts,TIME_DATE|TIME_SECONDS)+";"+TimeToString(LUMPRO_NowUTC(),TIME_DATE|TIME_SECONDS)+";"+CsvNum(HistoryDealGetDouble(dealTicket,DEAL_PRICE),_Digits)+";"+CsvNum(p,2)+";"+CsvNum(c,2)+";"+CsvNum(f,2)+";"+CsvNum(s,2)+";"+CsvNum(p+c+f+s,2)+";"+AccountInfoString(ACCOUNT_CURRENCY)+";"+LUMPRO_CsvEscape(gExitReasonHint)+";"+LUMPRO_BUILD_ID;
   LUMPRO_TelemetryWriteRaw("TAX_LEDGER",header,line,true);
  }

//+------------------------------------------------------------------+
//| LUMERA PRO - Runtime identity                                     |
//+------------------------------------------------------------------+
datetime LUMPRO_NowUTC()
  {
   datetime srv=TimeTradeServer();
   if(srv<=0) srv=TimeCurrent();
   if(srv<=0) return TimeGMT();
   int off=ServerGmtOffsetMinutes();
   return srv-off*60;
  }

string LUMPRO_AccountHash()
  {
   string raw=StringFormat("%I64d|%s",
                           AccountInfoInteger(ACCOUNT_LOGIN),
                           AccountInfoString(ACCOUNT_SERVER));
   return StringFormat("%08X",Fnv1a32(raw));
  }

string LUMPRO_NewId(string prefix,ulong &counter)
  {
   counter++;
   return prefix+"_"+gRunID+"_"+StringFormat("%I64u",counter);
  }

bool LUMPRO_HasOwnedExposure()
  {
   for(int i=0;i<PositionsTotal();i++)
     {
      string sym=PositionGetSymbol(i);
      if(sym=="") continue;
      if((ulong)PositionGetInteger(POSITION_MAGIC)==InpMagicNumber)
         return true;
     }
   return false;
  }

void LUMPRO_CleanupLegacyGlobalsIfSafe()
  {
   if(LUMPRO_HasOwnedExposure())
     {
      Print(LUMPRO_PRODUCT_NAME,
            " | EVENT=LEGACY_NAMESPACE_CLEANUP_SKIPPED | Reason=OWNED_EXPOSURE_PRESENT");
      return;
     }

   // Prefixo antigo e' construido por codigo ASCII para que a identidade
   // anterior nao continue existindo como namespace/string ativa no fonte.
   string legacyPrefix=StringFormat("%c%c%c_",76,70,82);
   int removed=0;
   for(int i=GlobalVariablesTotal()-1;i>=0;i--)
     {
      string n=GlobalVariableName(i);
      if(StringFind(n,legacyPrefix)==0)
        {
         if(GlobalVariableDel(n)) removed++;
        }
     }

   Print(LUMPRO_PRODUCT_NAME,
         " | EVENT=LEGACY_NAMESPACE_CLEANUP | RemovedGlobalVariables=",
         removed,
         " | HistoricalCsvPreserved=true");
  }

void LUMPRO_InitializeRuntimeIdentity()
  {
   gAccountHash=LUMPRO_AccountHash();
   datetime nowUtc=LUMPRO_NowUTC();
   string seed=StringFormat("%I64d|%I64u|%s|%s|%I64u",
                            (long)nowUtc,
                            GetTickCount64(),
                            gAccountHash,
                            _Symbol,
                            InpMagicNumber);
   gRunID=StringFormat("RUN_%I64d_%08X",(long)nowUtc,Fnv1a32(seed));
   gTelemetrySequence=0;
   gSignalCounter=0;
   gDecisionCounter=0;
   gIntentCounter=0;
   gEventCounter=0;
   gCurrentSignalID="";
   gCurrentDecisionID="";
   gCurrentIntentID="";
   gCurrentEventID="";
   gRecoveryDecisionID="";
   gTelemetryHealthy=true;
   gTelemetryConsecutiveErrors=0;
   gTelemetryLastError="";
   gCurrentCsvPart="PART001";
   gResearchRestored=false;
   LUMPRO_ResetExternalNews();
   gExternalProvider.kind=NEWS_PROVIDER_NONE;
   gExternalProvider.name="NONE";
   gExternalProvider.available=false;
   gExternalProvider.lastHeartbeatUTC=0;
   gExternalProvider.lastSuccessfulUpdateUTC=0;
  }

//+------------------------------------------------------------------+
//| LUMERA PRO - External News Intelligence                           |
//+------------------------------------------------------------------+
void LUMPRO_ResetExternalNews()
  {
   ZeroMemory(gExternalNews);
   gExternalNews.valid=false;
   gExternalNews.state=(InpExternalNewsMode==EXTERNAL_NEWS_OFF ? EXT_NEWS_CLEAR : EXT_NEWS_UNAVAILABLE);
   gExternalNews.providerState=(InpExternalNewsMode==EXTERNAL_NEWS_OFF ? "DISABLED" : "UNAVAILABLE");
   gExternalNews.sourceClass="UNCONFIRMED";
   gExternalNews.directionalHypothesis="NONE";
   gExternalNews.potentialDirection="NONE";
   gExternalNews.reason=(InpExternalNewsMode==EXTERNAL_NEWS_OFF ? "MODE_OFF" : "NOT_UPDATED");
   gExternalNewsParity="NOT_VALIDATED";
   gExternalNewsProtection="NOT_REPLAYED";
   gDirectLastEventUTC=0;
   gDirectLastEventProvider="";
   gDirectLastEventTitle="";
   gDirectLastHeadlinePublishedUTC=0;
   gDirectLastHeadlineReceivedUTC=0;
   gDirectLastHeadlineProvider="";
   gDirectLastHeadlineTitle="";
   gDirectRoundRobin=0;
   LUMPRO_InitDirectNewsProviders();
  }

string LUMPRO_DirectProviderName(int providerId)
  {
   switch(providerId)
     {
      case DIRECT_NEWS_FED:               return "FED";
      case DIRECT_NEWS_BLS:               return "BLS";
      case DIRECT_NEWS_BEA:               return "BEA";
      case DIRECT_NEWS_GDELT:             return "GDELT";
      case DIRECT_NEWS_BENZINGA:          return "BENZINGA";
      case DIRECT_NEWS_TRADING_ECONOMICS: return "TRADING_ECONOMICS";
      case DIRECT_NEWS_FXSTREET:          return "FXSTREET";
      case DIRECT_NEWS_KITCO:             return "KITCO";
     }
   return "UNKNOWN";
  }

bool LUMPRO_DirectProviderEnabled(int providerId)
  {
   switch(providerId)
     {
      case DIRECT_NEWS_FED:               return InpNewsUseFedMonetary;
      case DIRECT_NEWS_BLS:               return InpNewsUseBlsLatest;
      case DIRECT_NEWS_BEA:               return InpNewsUseBeaReleases;
      case DIRECT_NEWS_GDELT:             return InpNewsUseGdelt;
      case DIRECT_NEWS_BENZINGA:          return InpNewsUseBenzinga;
      case DIRECT_NEWS_TRADING_ECONOMICS: return InpNewsUseTradingEconomics;
      case DIRECT_NEWS_FXSTREET:          return InpNewsUseFxStreet;
      case DIRECT_NEWS_KITCO:             return InpNewsUseKitco;
     }
   return false;
  }

bool LUMPRO_DirectProviderConfigured(int providerId)
  {
   if(!LUMPRO_DirectProviderEnabled(providerId)) return false;
   if(providerId==DIRECT_NEWS_BENZINGA)
      return (StringLen(InpBenzingaApiKey)>0);
   if(providerId==DIRECT_NEWS_TRADING_ECONOMICS)
      return (StringLen(InpTradingEconomicsApiKey)>0);
   if(providerId==DIRECT_NEWS_FXSTREET)
      return (StringLen(InpFxStreetClientKey)>0 && StringLen(InpFxStreetItem)>0);
   return true;
  }

int LUMPRO_DirectProviderInterval(int providerId)
  {
   int fast=(InpDirectBreakingPollSeconds<5 ? 5 : InpDirectBreakingPollSeconds);
   int slow=(InpDirectOfficialPollSeconds<15 ? 15 : InpDirectOfficialPollSeconds);
   if(providerId==DIRECT_NEWS_GDELT ||
      providerId==DIRECT_NEWS_BENZINGA ||
      providerId==DIRECT_NEWS_FXSTREET ||
      providerId==DIRECT_NEWS_KITCO)
      return fast;
   return slow;
  }

void LUMPRO_InitDirectNewsProviders()
  {
   for(int i=0;i<DIRECT_NEWS_PROVIDER_COUNT;i++)
     {
      ZeroMemory(gDirectNews[i]);
      gDirectNews[i].name=LUMPRO_DirectProviderName(i);
      gDirectNews[i].enabled=LUMPRO_DirectProviderEnabled(i);
      gDirectNews[i].configured=LUMPRO_DirectProviderConfigured(i);
      gDirectNews[i].available=false;
      gDirectNews[i].lastHttpStatus=0;
      gDirectNews[i].lastPollUTC=0;
      gDirectNews[i].lastAttemptUTC=0;
      gDirectNews[i].lastSuccessfulUpdateUTC=0;
      gDirectNews[i].lastFailureUTC=0;
      gDirectNews[i].lastPublishedUTC=0;
      gDirectNews[i].nextEligibleRequestUTC=0;
      gDirectNews[i].lastEventId="";
      gDirectNews[i].lastTitle="";
      gDirectNews[i].lastError=(gDirectNews[i].enabled && !gDirectNews[i].configured ? "CREDENTIAL_NOT_CONFIGURED" : "");
      gDirectNews[i].lastRequestId="";
      gDirectNews[i].lastParseResult="NOT_RUN";
      gDirectNews[i].lastLatencyMs=0;
      gDirectNews[i].lastPayloadBytes=0;
      gDirectNews[i].consecutiveFailures=0;
      gDirectNews[i].backoffLevel=0;
      gDirectNews[i].circuitUntilUTC=0;
      gDirectNews[i].circuitState=(!gDirectNews[i].enabled ? "DISABLED" : "DEGRADED");
      gDirectNews[i].suppressedFailures=0;
     }
  }

string LUMPRO_JsonUnescape(string s)
  {
   StringReplace(s,"\\n"," ");
   StringReplace(s,"\\r"," ");
   StringReplace(s,"\\t"," ");
   StringReplace(s,"\\\"","\"");
   StringReplace(s,"\\/","/");
   StringReplace(s,"\\\\","\\");
   return s;
  }

string LUMPRO_XmlUnescape(string s)
  {
   StringReplace(s,"<![CDATA[","");
   StringReplace(s,"]]>", "");
   StringReplace(s,"&quot;","\"");
   StringReplace(s,"&#39;","'");
   StringReplace(s,"&apos;","'");
   StringReplace(s,"&lt;","<");
   StringReplace(s,"&gt;",">");
   StringReplace(s,"&amp;","&");
   StringTrimLeft(s);
   StringTrimRight(s);
   return s;
  }

bool LUMPRO_JsonStringValue(string json,string key,string &value,int startPos)
  {
   value="";
   string needle="\""+key+"\"";
   int p=StringFind(json,needle,startPos);
   if(p<0) return false;
   p=StringFind(json,":",p+StringLen(needle));
   if(p<0) return false;
   p++;
   int n=StringLen(json);
   while(p<n)
     {
      ushort c=StringGetCharacter(json,p);
      if(c!=' ' && c!='\t' && c!='\r' && c!='\n') break;
      p++;
     }
   if(p>=n) return false;
   if(StringGetCharacter(json,p)!='\"') return false;
   p++;
   string out="";
   bool esc=false;
   for(int i=p;i<n;i++)
     {
      ushort c=StringGetCharacter(json,i);
      if(esc)
        {
         if(c=='n' || c=='r' || c=='t') out+=" ";
         else out+=StringSubstr(json,i,1);
         esc=false;
         continue;
        }
      if(c=='\\')
        {
         esc=true;
         continue;
        }
      if(c=='\"')
        {
         value=LUMPRO_JsonUnescape(out);
         return true;
        }
      out+=StringSubstr(json,i,1);
     }
   return false;
  }

bool LUMPRO_JsonNumberValue(string json,string key,string &value,int startPos)
  {
   value="";
   string needle="\""+key+"\"";
   int p=StringFind(json,needle,startPos);
   if(p<0) return false;
   p=StringFind(json,":",p+StringLen(needle));
   if(p<0) return false;
   p++;
   int n=StringLen(json);
   while(p<n)
     {
      ushort c=StringGetCharacter(json,p);
      if(c!=' ' && c!='\t' && c!='\r' && c!='\n') break;
      p++;
     }
   int b=p;
   while(p<n)
     {
      ushort c=StringGetCharacter(json,p);
      if(c==',' || c=='}' || c==']' || c=='\r' || c=='\n') break;
      p++;
     }
   if(p<=b) return false;
   value=StringSubstr(json,b,p-b);
   StringTrimLeft(value);
   StringTrimRight(value);
   if(StringLen(value)>=2 && StringGetCharacter(value,0)=='\"' && StringGetCharacter(value,StringLen(value)-1)=='\"')
      value=StringSubstr(value,1,StringLen(value)-2);
   return (value!="");
  }

int LUMPRO_MonthNumber(string s)
  {
   StringToUpper(s);
   if(s=="JAN") return 1;
   if(s=="FEB") return 2;
   if(s=="MAR") return 3;
   if(s=="APR") return 4;
   if(s=="MAY") return 5;
   if(s=="JUN") return 6;
   if(s=="JUL") return 7;
   if(s=="AUG") return 8;
   if(s=="SEP") return 9;
   if(s=="OCT") return 10;
   if(s=="NOV") return 11;
   if(s=="DEC") return 12;
   return 0;
  }

bool LUMPRO_ParseClock(string s,int &hh,int &mm,int &ss)
  {
   hh=0; mm=0; ss=0;
   string p[];
   int n=StringSplit(s,':',p);
   if(n<2) return false;
   hh=(int)StringToInteger(p[0]);
   mm=(int)StringToInteger(p[1]);
   if(n>=3)
     {
      string sec=p[2];
      int dot=StringFind(sec,".");
      if(dot>=0) sec=StringSubstr(sec,0,dot);
      ss=(int)StringToInteger(sec);
     }
   return (hh>=0 && hh<=23 && mm>=0 && mm<=59 && ss>=0 && ss<=60);
  }

bool LUMPRO_ParseZoneOffsetSeconds(string z,int &offsetSeconds)
  {
   offsetSeconds=0;
   StringTrimLeft(z); StringTrimRight(z); StringToUpper(z);
   if(z=="" || z=="Z" || z=="UTC" || z=="GMT") return true;
   if(z=="EST") { offsetSeconds=-5*3600; return true; }
   if(z=="EDT") { offsetSeconds=-4*3600; return true; }
   if(z=="CST") { offsetSeconds=-6*3600; return true; }
   if(z=="CDT") { offsetSeconds=-5*3600; return true; }
   if(z=="MST") { offsetSeconds=-7*3600; return true; }
   if(z=="MDT") { offsetSeconds=-6*3600; return true; }
   if(z=="PST") { offsetSeconds=-8*3600; return true; }
   if(z=="PDT") { offsetSeconds=-7*3600; return true; }

   if(StringLen(z)>=5 && (StringGetCharacter(z,0)=='+' || StringGetCharacter(z,0)=='-'))
     {
      int sign=(StringGetCharacter(z,0)=='-' ? -1 : 1);
      string t=StringSubstr(z,1);
      StringReplace(t,":","");
      if(StringLen(t)<4) return false;
      int zh=(int)StringToInteger(StringSubstr(t,0,2));
      int zm=(int)StringToInteger(StringSubstr(t,2,2));
      if(zh>23 || zm>59) return false;
      offsetSeconds=sign*(zh*3600+zm*60);
      return true;
     }
   return false;
  }

bool LUMPRO_ParsePublishedUtc(string raw,datetime &publishedUTC)
  {
   publishedUTC=0;
   string s=LUMPRO_XmlUnescape(raw);
   StringTrimLeft(s); StringTrimRight(s);
   if(s=="") return false;

   if(StringLen(s)>=19 &&
      StringGetCharacter(s,4)=='-' &&
      StringGetCharacter(s,7)=='-')
     {
      int year=(int)StringToInteger(StringSubstr(s,0,4));
      int mon =(int)StringToInteger(StringSubstr(s,5,2));
      int day =(int)StringToInteger(StringSubstr(s,8,2));
      int hh=0,mm=0,ss=0;
      if(!LUMPRO_ParseClock(StringSubstr(s,11,8),hh,mm,ss)) return false;

      int zoneOffset=0;
      bool zoneKnown=false;
      int zp=StringFind(s,"Z",19);
      if(zp>=0) { zoneOffset=0; zoneKnown=true; }
      int plus=StringFind(s,"+",19);
      int minus=StringFind(s,"-",19);
      int op=(plus>=0 ? plus : minus);
      if(op>=0)
        {
         string zone=StringSubstr(s,op);
         zoneKnown=LUMPRO_ParseZoneOffsetSeconds(zone,zoneOffset);
        }
      if(!zoneKnown) return false;

      MqlDateTime dt; ZeroMemory(dt);
      dt.year=year; dt.mon=mon; dt.day=day; dt.hour=hh; dt.min=mm; dt.sec=ss;
      datetime localStamp=StructToTime(dt);
      if(localStamp<=0) return false;
      publishedUTC=localStamp-zoneOffset;
      return (publishedUTC>0);
     }

   if(StringLen(s)>=16 && StringGetCharacter(s,8)=='T')
     {
      string d=StringSubstr(s,0,8);
      string tm=StringSubstr(s,9,6);
      if((int)StringToInteger(d)>0)
        {
         MqlDateTime dt; ZeroMemory(dt);
         dt.year=(int)StringToInteger(StringSubstr(d,0,4));
         dt.mon =(int)StringToInteger(StringSubstr(d,4,2));
         dt.day =(int)StringToInteger(StringSubstr(d,6,2));
         dt.hour=(int)StringToInteger(StringSubstr(tm,0,2));
         dt.min =(int)StringToInteger(StringSubstr(tm,2,2));
         dt.sec =(int)StringToInteger(StringSubstr(tm,4,2));
         datetime t=StructToTime(dt);
         if(t>0) { publishedUTC=t; return true; }
        }
     }

   string r=s;
   StringReplace(r,","," ");
   while(StringFind(r,"  ")>=0) StringReplace(r,"  "," ");
   string a[];
   int n=StringSplit(r,' ',a);
   int mi=-1,mon=0;
   for(int i=0;i<n;i++)
     {
      int mn=LUMPRO_MonthNumber(a[i]);
      if(mn>0) { mi=i; mon=mn; break; }
     }
   if(mi>=1 && mi+2<n)
     {
      int day=(int)StringToInteger(a[mi-1]);
      int year=(int)StringToInteger(a[mi+1]);
      int hh=0,mm=0,ss=0;
      if(!LUMPRO_ParseClock(a[mi+2],hh,mm,ss)) return false;
      int zoneOffset=0;
      if(mi+3>=n || !LUMPRO_ParseZoneOffsetSeconds(a[mi+3],zoneOffset))
         return false;

      MqlDateTime dt; ZeroMemory(dt);
      dt.year=year; dt.mon=mon; dt.day=day; dt.hour=hh; dt.min=mm; dt.sec=ss;
      datetime localStamp=StructToTime(dt);
      if(localStamp<=0) return false;
      publishedUTC=localStamp-zoneOffset;
      return (publishedUTC>0);
     }

   return false;
  }

bool LUMPRO_ExtractXmlTagValue(string xml,int startPos,string openTag,string closeTag,string &value)
  {
   value="";
   int p=StringFind(xml,openTag,startPos);
   if(p<0) return false;
   p=StringFind(xml,">",p);
   if(p<0) return false;
   p++;
   int e=StringFind(xml,closeTag,p);
   if(e<=p) return false;
   value=LUMPRO_XmlUnescape(StringSubstr(xml,p,e-p));
   return (value!="");
  }

bool LUMPRO_ExtractLatestRssTitle(string xml,string &title,string &eventId,datetime &publishedUTC)
  {
   title="";
   eventId="";
   publishedUTC=0;
   int container=StringFind(xml,"<item");
   if(container<0) container=StringFind(xml,"<entry");
   if(container<0) return false;

   int tp=StringFind(xml,"<title",container);
   if(tp<0) return false;
   tp=StringFind(xml,">",tp);
   if(tp<0) return false;
   tp++;
   int te=StringFind(xml,"</title>",tp);
   if(te<0) return false;
   title=LUMPRO_XmlUnescape(StringSubstr(xml,tp,te-tp));
   if(title=="") return false;

   int gp=StringFind(xml,"<guid",container);
   string gclose="</guid>";
   if(gp<0) { gp=StringFind(xml,"<id",container); gclose="</id>"; }
   if(gp>=0)
     {
      gp=StringFind(xml,">",gp);
      if(gp>=0)
        {
         gp++;
         int ge=StringFind(xml,gclose,gp);
         if(ge>gp) eventId=LUMPRO_XmlUnescape(StringSubstr(xml,gp,ge-gp));
        }
     }

   string rawDate="";
   if(!LUMPRO_ExtractXmlTagValue(xml,container,"<pubDate","</pubDate>",rawDate))
      if(!LUMPRO_ExtractXmlTagValue(xml,container,"<published","</published>",rawDate))
         if(!LUMPRO_ExtractXmlTagValue(xml,container,"<updated","</updated>",rawDate))
            LUMPRO_ExtractXmlTagValue(xml,container,"<dc:date","</dc:date>",rawDate);
   if(rawDate!="") LUMPRO_ParsePublishedUtc(rawDate,publishedUTC);

   if(eventId=="") eventId=StringFormat("RSS_%08X",Fnv1a32(title));
   return true;
  }

string LUMPRO_HeaderValue(const string headers,const string key)
  {
   string h=headers; string k=key; StringToLower(h); StringToLower(k);
   int p=StringFind(h,k+":"); if(p<0) return "";
   int valueStart=p+StringLen(k)+1; int e=StringFind(headers,"\r\n",valueStart);
   if(e<0) e=StringLen(headers);
   string v=StringSubstr(headers,valueStart,e-valueStart); StringTrimLeft(v); StringTrimRight(v); return v;
  }

int LUMPRO_EffectiveNewsTimeoutMs()
  {
   int timeout=InpExternalNewsTimeoutMs;
   if(timeout<500) timeout=500;
   if(timeout>1500) timeout=1500;
   return timeout;
  }

bool LUMPRO_HttpGet(string url,string headers,int timeoutMs,string &body,int &httpStatus,string &errorText)
  {
   body="";
   errorText="";
   httpStatus=0;
   gLastNewsRequestID="NREQ_"+gRunID+"_"+StringFormat("%I64u",++gNewsRequestCounter);
   gLastNewsTransportCall=false;
   gLastNewsTransportError=0;
   gLastNewsRequestElapsedMs=0;
   gLastNewsPayloadBytes=0;

   char data[];
   char result[];
   string responseHeaders="";
   string h=headers;
   if(StringFind(h,"Accept:")<0) h+="Accept: application/json, application/rss+xml, application/xml, text/xml, text/html\r\n";
   if(StringFind(h,"User-Agent:")<0) h+="User-Agent: LUMERA-PRO-MT5/1.18\r\n";

   int timeout=timeoutMs;
   if(timeout<500) timeout=500;
   if(timeout>1500) timeout=1500;

   ResetLastError();
   ulong requestStart=GetMicrosecondCount();
   int http=WebRequest("GET",url,h,timeout,data,result,responseHeaders);
   ulong elapsedUs=GetMicrosecondCount()-requestStart;
   int mt5err=GetLastError();

   gLastNewsTransportCall=(http>=0);
   gLastNewsTransportError=(http<0 ? mt5err : 0);
   gLastNewsRequestElapsedMs=(long)(elapsedUs/1000);
   gLastNewsPayloadBytes=ArraySize(result);
   httpStatus=(http>=0 ? http : 0);
   gLastNewsResponseContentType=LUMPRO_HeaderValue(responseHeaders,"Content-Type");

   string perfDetail="TransportCall="+(gLastNewsTransportCall?"true":"false")+
                     "|HTTP="+IntegerToString(httpStatus)+
                     "|MT5LastError="+IntegerToString(gLastNewsTransportError)+
                     "|ElapsedMs="+StringFormat("%I64d",gLastNewsRequestElapsedMs);
   LUMPRO_WritePerformanceMetric("NEWS_REQUEST",elapsedUs,perfDetail);

   if(http<0)
     {
      errorText="TRANSPORT_ERR_"+IntegerToString(mt5err);
      return false;
     }
   if(http<200 || http>=300)
     {
      errorText="HTTP_"+IntegerToString(http);
      return false;
     }

   body=CharArrayToString(result,0,-1,CP_UTF8);
   if(StringLen(body)<=0)
     {
      errorText="EMPTY_RESPONSE";
      return false;
     }
   return true;
  }

void LUMPRO_RecordDirectHeadline(int providerId,string eventId,string title,string sourceClass,datetime publishedUTC,datetime nowUtc)
  {
   if(providerId<0 || providerId>=DIRECT_NEWS_PROVIDER_COUNT) return;
   if(title=="") return;

   string provider=LUMPRO_DirectProviderName(providerId);
   if(eventId=="") eventId=provider+"_"+StringFormat("%08X",Fnv1a32(title));
   else eventId=provider+"_"+eventId;

   if(gDirectNews[providerId].lastEventId==eventId) return;

   gDirectNews[providerId].lastEventId=eventId;
   gDirectNews[providerId].lastTitle=title;
   gDirectNews[providerId].lastPublishedUTC=publishedUTC;

   gDirectLastHeadlinePublishedUTC=publishedUTC;
   gDirectLastHeadlineReceivedUTC=nowUtc;
   gDirectLastHeadlineProvider=provider;
   gDirectLastHeadlineTitle=title;

   int watchTtl=(InpDirectWatchTTLSeconds<30 ? 30 : InpDirectWatchTTLSeconds);
   bool timestampKnown=(publishedUTC>0);
   int publishedAge=(timestampKnown ? (int)(nowUtc-publishedUTC) : 2147483647);
   bool notFromFuture=(timestampKnown && publishedUTC<=nowUtc+300);
   bool fresh=(timestampKnown && notFromFuture && publishedAge>=0 && publishedAge<=watchTtl);

   if(fresh && (gDirectLastEventUTC<=0 || publishedUTC>=gDirectLastEventUTC))
     {
      gDirectLastEventUTC=publishedUTC;
      gDirectLastEventProvider=provider;
      gDirectLastEventTitle=title;
     }

   ExternalNewsSnapshot prev=gExternalNews;
   gExternalNews.valid=true;
   gExternalNews.state=(fresh ? EXT_NEWS_WATCH : EXT_NEWS_CLEAR);
   gExternalNews.firstSeenUTC=nowUtc;
   gExternalNews.publishedUTC=publishedUTC;
   gExternalNews.receivedUTC=nowUtc;
   gExternalNews.lastUpdateUTC=nowUtc;
   gExternalNews.lastHeartbeatUTC=nowUtc;
   gExternalNews.lastSuccessfulUpdateUTC=nowUtc;
   gExternalNews.dataAgeSeconds=0;
   gExternalNews.providerState="DIRECT_ACTIVE";
   gExternalNews.eventId=eventId;
   gExternalNews.eventClusterId=eventId;
   gExternalNews.sourceClass=sourceClass;
   gExternalNews.sourcesCount=1;
   gExternalNews.affectedCurrencies="USD";
   gExternalNews.affectedAssets=_Symbol;
   gExternalNews.category="DIRECT_HEADLINE";
   gExternalNews.severity=0;
   gExternalNews.confidence=0.0;
   gExternalNews.directionalHypothesis="NONE";
   gExternalNews.potentialDirection="NONE";
   gExternalNews.impactTTL=watchTtl;
   gExternalNews.nativeCalendarMatch=false;

   if(fresh)
      gExternalNews.reason="DIRECT_FEED_WATCH_ONLY_CLASSIFIER_NOT_VALIDATED | Provider="+provider+
                           " | PublishedUTC="+TimeToString(publishedUTC,TIME_DATE|TIME_SECONDS)+
                           " | Title="+title;
   else if(!timestampKnown)
      gExternalNews.reason="DIRECT_HEADLINE_TIMESTAMP_UNKNOWN_NO_WATCH | Provider="+provider+" | Title="+title;
   else
      gExternalNews.reason="DIRECT_HEADLINE_OLD_NO_WATCH | Provider="+provider+
                           " | AgeSec="+IntegerToString(publishedAge<0?0:publishedAge)+
                           " | Title="+title;

   LUMPRO_UpdateNewsMarketConfirmation();
   if(prev.eventId!=gExternalNews.eventId || prev.state!=gExternalNews.state)
      LUMPRO_WriteNewsIntelligence(fresh ? "DIRECT_HEADLINE_FRESH" : "DIRECT_HEADLINE_INFORMATIONAL");
  }

bool LUMPRO_DirectProviderIsHealthy(int providerId,datetime nowUtc)
  {
   if(providerId<0 || providerId>=DIRECT_NEWS_PROVIDER_COUNT) return false;
   if(!LUMPRO_DirectProviderEnabled(providerId)) return false;
   if(!LUMPRO_DirectProviderConfigured(providerId)) return false;
   int ttl=InpExternalNewsStaleSeconds;
   int providerTtl=LUMPRO_DirectProviderInterval(providerId)*3;
   if(ttl<providerTtl) ttl=providerTtl;
   return (gDirectNews[providerId].available &&
           gDirectNews[providerId].lastSuccessfulUpdateUTC>0 &&
           (nowUtc-gDirectNews[providerId].lastSuccessfulUpdateUTC)<=ttl);
  }

string LUMPRO_DirectProviderStatusShort(int providerId,datetime nowUtc)
  {
   if(providerId<0 || providerId>=DIRECT_NEWS_PROVIDER_COUNT) return "ERR";
   if(!LUMPRO_DirectProviderEnabled(providerId)) return "OFF";
   if(!LUMPRO_DirectProviderConfigured(providerId)) return "N/C";
   if(gDirectNews[providerId].circuitState=="COOLDOWN") return "CD";
   if(gDirectNews[providerId].circuitState=="CIRCUIT_OPEN") return "OPEN";
   if(LUMPRO_DirectProviderIsHealthy(providerId,nowUtc)) return "OK";
   string u=gDirectNews[providerId].lastError; StringToUpper(u);
   if(StringFind(u,"PARSE")>=0 || StringFind(u,"STRUCTURED")>=0) return "PARSE";
   if(StringFind(u,"TIMEOUT")>=0) return "T/O";
   if(StringFind(u,"HTTP_403")>=0) return "H403";
   if(StringFind(u,"HTTP_429")>=0) return "H429";
   if(StringFind(u,"HTTP_")>=0) return "HTTP";
   if(gDirectNews[providerId].lastSuccessfulUpdateUTC>0) return "STALE";
   if(gDirectNews[providerId].lastPollUTC<=0) return "AGD";
   return "ERRO";
  }

string LUMPRO_DirectProvidersPanelLine()
  {
   datetime nowUtc=LUMPRO_NowUTC();
   return "FED "+LUMPRO_DirectProviderStatusShort(DIRECT_NEWS_FED,nowUtc)+
          " | BLS "+LUMPRO_DirectProviderStatusShort(DIRECT_NEWS_BLS,nowUtc)+
          " | BEA "+LUMPRO_DirectProviderStatusShort(DIRECT_NEWS_BEA,nowUtc)+
          " | GDL "+LUMPRO_DirectProviderStatusShort(DIRECT_NEWS_GDELT,nowUtc)+
          " | KIT "+LUMPRO_DirectProviderStatusShort(DIRECT_NEWS_KITCO,nowUtc);
  }

int LUMPRO_DirectHealthyCount(datetime nowUtc,int &configuredCount,int &enabledCount)
  {
   configuredCount=0;
   enabledCount=0;
   int healthy=0;
   for(int i=0;i<DIRECT_NEWS_PROVIDER_COUNT;i++)
     {
      gDirectNews[i].enabled=LUMPRO_DirectProviderEnabled(i);
      gDirectNews[i].configured=LUMPRO_DirectProviderConfigured(i);
      if(!gDirectNews[i].enabled) continue;
      enabledCount++;
      if(!gDirectNews[i].configured) continue;
      configuredCount++;

      if(LUMPRO_DirectProviderIsHealthy(i,nowUtc))
         healthy++;
     }
   return healthy;
  }

string LUMPRO_DirectProviderHealthText()
  {
   int cfg=0,en=0;
   int healthy=LUMPRO_DirectHealthyCount(LUMPRO_NowUTC(),cfg,en);
   if(en<=0) return "0/0";
   return IntegerToString(healthy)+"/"+IntegerToString(cfg);
  }

void LUMPRO_RecomputeDirectNewsAggregate(datetime nowUtc)
  {
   int cfg=0,en=0;
   int healthy=LUMPRO_DirectHealthyCount(nowUtc,cfg,en);
   datetime maxSuccess=0;
   for(int i=0;i<DIRECT_NEWS_PROVIDER_COUNT;i++)
     {
      if(gDirectNews[i].lastSuccessfulUpdateUTC>maxSuccess)
         maxSuccess=gDirectNews[i].lastSuccessfulUpdateUTC;
     }

   gExternalProvider.kind=NEWS_PROVIDER_DIRECT_MULTI;
   gExternalProvider.name="DIRECT_MULTI";
   gExternalProvider.available=(healthy>0);
   gExternalProvider.lastSuccessfulUpdateUTC=maxSuccess;
   gExternalProvider.lastHeartbeatUTC=maxSuccess;

   gExternalNews.lastSuccessfulUpdateUTC=maxSuccess;
   gExternalNews.lastHeartbeatUTC=maxSuccess;
   gExternalNews.dataAgeSeconds=(maxSuccess>0 ? (int)MathMax(0.0,(double)(nowUtc-maxSuccess)) : 0);

   if(cfg<=0)
     {
      gExternalNews.valid=false;
      gExternalNews.state=EXT_NEWS_UNAVAILABLE;
      gExternalNews.providerState="DIRECT_NOT_CONFIGURED";
      gExternalNews.reason="NO_DIRECT_PROVIDER_CONFIGURED";
      return;
     }

   int required=(InpDirectMinHealthyProviders<1 ? 1 : InpDirectMinHealthyProviders);
   if(required>cfg) required=cfg;

   if(healthy<=0)
     {
      bool hadSuccess=(maxSuccess>0);
      gExternalNews.valid=false;
      gExternalNews.state=(hadSuccess ? EXT_NEWS_STALE : EXT_NEWS_UNAVAILABLE);
      gExternalNews.providerState=(hadSuccess ? "DIRECT_STALE" : "DIRECT_UNAVAILABLE");
      gExternalNews.reason=(hadSuccess ? "ALL_DIRECT_PROVIDERS_STALE" : "NO_DIRECT_PROVIDER_HEALTHY");
      return;
     }

   if(InpExternalNewsMode==EXTERNAL_NEWS_REQUIRED && healthy<required)
     {
      gExternalNews.valid=false;
      gExternalNews.state=EXT_NEWS_UNAVAILABLE;
      gExternalNews.providerState="DIRECT_DEGRADED_"+IntegerToString(healthy)+"_OF_"+IntegerToString(cfg);
      gExternalNews.reason="DIRECT_PROVIDER_QUORUM_NOT_MET";
      return;
     }

   int watchTtl=(InpDirectWatchTTLSeconds<30 ? 30 : InpDirectWatchTTLSeconds);
   bool activeWatch=(gDirectLastEventUTC>0 &&
                     gDirectLastEventUTC<=nowUtc+300 &&
                     (nowUtc-gDirectLastEventUTC)>=0 &&
                     (nowUtc-gDirectLastEventUTC)<=watchTtl);
   if(!activeWatch && gDirectLastEventUTC>0 && (nowUtc-gDirectLastEventUTC)>watchTtl)
     {
      gDirectLastEventUTC=0;
      gDirectLastEventProvider="";
      gDirectLastEventTitle="";
     }

   gExternalNews.valid=true;
   gExternalNews.providerState=(healthy==cfg ?
                                "DIRECT_ACTIVE_"+IntegerToString(healthy)+"_OF_"+IntegerToString(cfg) :
                                "DIRECT_DEGRADED_"+IntegerToString(healthy)+"_OF_"+IntegerToString(cfg));

   if(activeWatch)
     {gExternalNews.state=EXT_NEWS_WATCH;
      gExternalNews.reason="DIRECT_FEED_WATCH_ONLY_CLASSIFIER_NOT_VALIDATED | Provider="+gDirectLastEventProvider+
                           " | Title="+gDirectLastEventTitle;
      gExternalNews.impactTTL=watchTtl;
      return;
     }

   gExternalNews.state=EXT_NEWS_CLEAR;
   gExternalNews.severity=0;
   gExternalNews.confidence=0.0;
   gExternalNews.directionalHypothesis="NONE";
   gExternalNews.potentialDirection="NONE";
   gExternalNews.marketConfirmation=false;
   gExternalNews.strategyConfirmation=false;
   gExternalNews.reason=(healthy==cfg ? "DIRECT_FEEDS_HEALTHY_NO_ACTIVE_EVENT" : "DIRECT_FEEDS_DEGRADED_NO_ACTIVE_EVENT");
  }

int LUMPRO_NewsBackoffSeconds(const int level)
  {
   int base=(InpNewsBackoffBaseSeconds<5 ? 5 : InpNewsBackoffBaseSeconds);
   int seconds=base;
   if(level==1) seconds=base*2;
   else if(level==2) seconds=base*5;
   else if(level>=3) seconds=base*15;
   int cap=(InpNewsBackoffMaxSeconds<base ? base : InpNewsBackoffMaxSeconds);
   return (seconds>cap ? cap : seconds);
  }

void LUMPRO_ProviderFailureTransition(const int providerId,const int http,const string err,const datetime nowUtc,
                                      const string contentType="",const int payloadLength=0,const string payloadHash="")
  {
   DirectNewsProviderStatus st=gDirectNews[providerId];
   string before=st.circuitState;
   string previousError=st.lastError;
   int previousHttp=st.lastHttpStatus;

   st.available=false;
   st.lastHttpStatus=http;
   st.lastError=err;
   st.lastFailureUTC=nowUtc;
   st.lastLatencyMs=(int)gLastNewsRequestElapsedMs;
   st.lastPayloadBytes=payloadLength;
   st.lastRequestId=gLastNewsRequestID;
   st.consecutiveFailures++;

   string errUp=err; StringToUpper(errUp);
   bool rateLimit=(http==429 || StringFind(errUp,"HTTP_429")>=0);
   bool transportFailure=(StringFind(errUp,"TRANSPORT_ERR")>=0 || StringFind(errUp,"TIMEOUT")>=0);
   bool immediateCooldown=(rateLimit || transportFailure);

   if(immediateCooldown)
     {
      st.circuitState="COOLDOWN";
      st.backoffLevel=st.consecutiveFailures-1; if(st.backoffLevel<0) st.backoffLevel=0; if(st.backoffLevel>3) st.backoffLevel=3;
      st.circuitUntilUTC=nowUtc+LUMPRO_NewsBackoffSeconds(st.backoffLevel);
      st.nextEligibleRequestUTC=st.circuitUntilUTC;
     }
   else if(st.consecutiveFailures>=(InpNewsCircuitFailureThreshold<1 ? 1 : InpNewsCircuitFailureThreshold))
     {
      st.circuitState="CIRCUIT_OPEN";
      st.backoffLevel=st.consecutiveFailures-(InpNewsCircuitFailureThreshold<1 ? 1 : InpNewsCircuitFailureThreshold); if(st.backoffLevel<0) st.backoffLevel=0; if(st.backoffLevel>3) st.backoffLevel=3;
      st.circuitUntilUTC=nowUtc+LUMPRO_NewsBackoffSeconds(st.backoffLevel);
      st.nextEligibleRequestUTC=st.circuitUntilUTC;
     }
   else
     {
      st.circuitState="DEGRADED";
      st.circuitUntilUTC=0;
      st.nextEligibleRequestUTC=nowUtc+(LUMPRO_DirectProviderInterval(providerId)<1 ? 1 : LUMPRO_DirectProviderInterval(providerId));
     }

   bool transition=(before!=st.circuitState);
   bool changed=(previousError!=err || previousHttp!=http);
   if(!transition && !changed) st.suppressedFailures++;
   gDirectNews[providerId]=st;

   if(transition || changed)
     {
      string baseDetail="Provider="+st.name+
                        " | HTTP="+IntegerToString(http)+
                        " | MT5LastError="+IntegerToString(gLastNewsTransportError)+
                        " | Error="+err+
                        " | Failures="+IntegerToString(st.consecutiveFailures)+
                        " | StateBefore="+before+
                        " | StateAfter="+st.circuitState+
                        " | CooldownUntil="+TimeToString(st.circuitUntilUTC,TIME_DATE|TIME_SECONDS)+
                        " | NextEligible="+TimeToString(st.nextEligibleRequestUTC,TIME_DATE|TIME_SECONDS)+
                        " | LatencyMs="+IntegerToString(st.lastLatencyMs)+
                        " | ContentType="+contentType+
                        " | PayloadLength="+IntegerToString(payloadLength)+
                        " | PayloadHash="+payloadHash+
                        " | ParserVersion=LUMPRO_DIRECT_V4";
      LogEvent("NEWS_PROVIDER_STATE",baseDetail);
      if(st.circuitState=="COOLDOWN") LogEvent("NEWS_COOLDOWN",baseDetail);
      if(st.circuitState=="CIRCUIT_OPEN") LogEvent("NEWS_CIRCUIT_OPEN",baseDetail);
      LUMPRO_WriteDirectProviderDiagnostic(providerId,"NEWS_PROVIDER_STATE",err,nowUtc);
     }
  }

void LUMPRO_ProviderSuccessTransition(const int providerId,const int http,const datetime nowUtc)
  {
   DirectNewsProviderStatus st=gDirectNews[providerId];
   string before=st.circuitState;
   bool recovered=(st.consecutiveFailures>0 || before!="HEALTHY" || !st.available);
   int suppressed=st.suppressedFailures;

   st.available=true;
   st.lastHttpStatus=http;
   st.lastError="";
   st.lastSuccessfulUpdateUTC=nowUtc;
   st.lastLatencyMs=(int)gLastNewsRequestElapsedMs;
   st.lastPayloadBytes=gLastNewsPayloadBytes;
   st.lastRequestId=gLastNewsRequestID;
   st.lastParseResult="OK";
   st.consecutiveFailures=0;
   st.backoffLevel=0;
   st.circuitUntilUTC=0;
   st.circuitState="HEALTHY";
   st.nextEligibleRequestUTC=nowUtc+(LUMPRO_DirectProviderInterval(providerId)<1 ? 1 : LUMPRO_DirectProviderInterval(providerId));
   st.suppressedFailures=0;
   gDirectNews[providerId]=st;

   if(recovered)
     {
      string detail="Provider="+st.name+
                    " | HTTP="+IntegerToString(http)+
                    " | StateBefore="+before+
                    " | StateAfter=HEALTHY"+
                    " | LatencyMs="+IntegerToString(st.lastLatencyMs)+
                    " | Suppressed="+IntegerToString(suppressed);
      LogEvent("NEWS_RECOVERED",detail);
      LogEvent("NEWS_PROVIDER_STATE",detail);
      LUMPRO_WriteDirectProviderDiagnostic(providerId,"NEWS_RECOVERED","HTTP_"+IntegerToString(http),nowUtc);
     }
  }

bool LUMPRO_PollDirectProvider(int providerId,datetime nowUtc)
  {
   if(providerId<0 || providerId>=DIRECT_NEWS_PROVIDER_COUNT) return false;
   DirectNewsProviderStatus st=gDirectNews[providerId];
   string stateBefore=st.circuitState;
   st.enabled=LUMPRO_DirectProviderEnabled(providerId);
   st.configured=LUMPRO_DirectProviderConfigured(providerId);
   st.lastPollUTC=nowUtc;
   st.lastAttemptUTC=nowUtc;
   st.lastError="";

   if(!st.enabled)
     {
      st.circuitState="DISABLED";
      st.nextEligibleRequestUTC=0;
      gDirectNews[providerId]=st;
      return false;
     }

   if(!st.configured)
     {
      st.available=false;
      st.circuitState="DEGRADED";
      st.lastError="CREDENTIAL_NOT_CONFIGURED";
      st.nextEligibleRequestUTC=nowUtc+(LUMPRO_DirectProviderInterval(providerId)<60 ? 60 : LUMPRO_DirectProviderInterval(providerId));
      gDirectNews[providerId]=st;
      return false;
     }

   string url="";
   string headers="";
   string endpointLogical="";
   string sourceClass="TRUSTED_SECONDARY";

   switch(providerId)
     {
      case DIRECT_NEWS_FED:
         endpointLogical="FED_RSS";
         url="https://www.federalreserve.gov/feeds/press_monetary.xml";
         sourceClass="OFFICIAL";
         headers="Accept: application/rss+xml, application/xml, text/xml\r\n";
         break;
      case DIRECT_NEWS_BLS:
         endpointLogical="BLS_RSS";
         url="https://www.bls.gov/feed/bls_latest.rss";
         sourceClass="OFFICIAL";
         headers="Accept: application/rss+xml, application/xml, text/xml\r\n";
         break;
      case DIRECT_NEWS_BEA:
         endpointLogical="BEA_RSS";
         url="https://apps.bea.gov/rss/rss.xml";
         sourceClass="OFFICIAL";
         headers="Accept: application/rss+xml, application/xml, text/xml\r\n";
         break;
      case DIRECT_NEWS_GDELT:
         endpointLogical="GDELT_DOC";
         url="https://api.gdeltproject.org/api/v2/doc/doc?query=(gold%20OR%20XAUUSD%20OR%20%22Federal%20Reserve%22%20OR%20inflation%20OR%20%22interest%20rates%22%20OR%20war%20OR%20sanctions%20OR%20oil)&mode=artlist&maxrecords=10&format=jsonfeed&timespan=15min&sort=datedesc";
         sourceClass="TRUSTED_SECONDARY";
         headers="Accept: application/json\r\n";
         break;
      case DIRECT_NEWS_BENZINGA:
         endpointLogical="BENZINGA_NEWS";
         url="https://api.benzinga.com/api/v2/news?pageSize=10&displayOutput=headline&importance=high&publishedSince="+
             StringFormat("%I64d",(long)nowUtc-300)+
             "&topics=gold,Federal%20Reserve,interest%20rates,inflation,war,sanctions,oil&sort=created:desc";
         sourceClass="PRIMARY_TRUSTED";
         headers="Authorization: token "+InpBenzingaApiKey+"\r\nAccept: application/json\r\n";
         break;
      case DIRECT_NEWS_TRADING_ECONOMICS:
         endpointLogical="TRADING_ECONOMICS_NEWS";
         url="https://api.tradingeconomics.com/news/country/united%20states?f=json";
         sourceClass="PRIMARY_TRUSTED";
         headers="Authorization: "+InpTradingEconomicsApiKey+"\r\nAccept: application/json\r\n";
         break;
      case DIRECT_NEWS_FXSTREET:
         endpointLogical="FXSTREET_NEWS";
         url="https://subscriptions.fxstreet.com/json/news.aspx?c="+InpFxStreetClientKey+"&i="+InpFxStreetItem;
         sourceClass="PRIMARY_TRUSTED";
         headers="Accept: application/json\r\n";
         break;
      case DIRECT_NEWS_KITCO:
         endpointLogical="KITCO_RSS";
         url="https://www.kitco.com/news/category/news/rss";
         sourceClass="TRUSTED_SECONDARY";
         headers="Accept: application/rss+xml, application/xml, text/xml, text/html\r\n";
         break;
      default:
         st.available=false;
         st.lastError="UNSUPPORTED_PROVIDER";
         gDirectNews[providerId]=st;
         return false;
     }

   string body="",err="";
   int http=0;
   bool ok=LUMPRO_HttpGet(url,headers,LUMPRO_EffectiveNewsTimeoutMs(),body,http,err);
   st.lastHttpStatus=http;
   st.lastRequestId=gLastNewsRequestID;
   st.lastLatencyMs=(int)gLastNewsRequestElapsedMs;
   st.lastPayloadBytes=gLastNewsPayloadBytes;
   gDirectNews[providerId]=st;
   if(!ok)
     {
      LUMPRO_ProviderFailureTransition(providerId,http,err,nowUtc,gLastNewsResponseContentType,gLastNewsPayloadBytes,"");
      LUMPRO_WriteNewsRequestTelemetry(st.name,gLastNewsRequestID,nowUtc,endpointLogical,gLastNewsTransportCall,http,gLastNewsTransportError,gLastNewsRequestElapsedMs,gDirectNews[providerId].consecutiveFailures,stateBefore,gDirectNews[providerId].circuitState,gDirectNews[providerId].circuitUntilUTC,gDirectNews[providerId].nextEligibleRequestUTC,gLastNewsPayloadBytes,"NOT_RUN",0);
      return false;
     }

   string title="",eventId="";
   datetime publishedUTC=0;
   bool parsed=false;
   if(providerId==DIRECT_NEWS_FED ||
      providerId==DIRECT_NEWS_BLS ||
      providerId==DIRECT_NEWS_BEA ||
      providerId==DIRECT_NEWS_KITCO)
     {
      parsed=LUMPRO_ExtractLatestRssTitle(body,title,eventId,publishedUTC);
     }
   else if(providerId==DIRECT_NEWS_FXSTREET)
     {
      parsed=LUMPRO_JsonStringValue(body,"Title",title,0);
      if(!parsed) parsed=LUMPRO_JsonStringValue(body,"title",title,0);
      if(!parsed) parsed=LUMPRO_JsonStringValue(body,"Headline",title,0);
      if(!parsed) parsed=LUMPRO_JsonStringValue(body,"headline",title,0);

      if(!LUMPRO_JsonStringValue(body,"Id",eventId,0) &&
         !LUMPRO_JsonStringValue(body,"id",eventId,0) &&
         !LUMPRO_JsonStringValue(body,"NewsId",eventId,0) &&
         !LUMPRO_JsonStringValue(body,"newsId",eventId,0))
        {
         string n="";
         if(LUMPRO_JsonNumberValue(body,"Id",n,0) ||
            LUMPRO_JsonNumberValue(body,"id",n,0) ||
            LUMPRO_JsonNumberValue(body,"NewsId",n,0) ||
            LUMPRO_JsonNumberValue(body,"newsId",n,0)) eventId=n;
        }
     }
   else
     {
      int jsonStart=0;
      if(providerId==DIRECT_NEWS_GDELT)
        {
         int itemsPos=StringFind(body,"\"items\"");
         if(itemsPos>=0) jsonStart=itemsPos;
        }

      parsed=LUMPRO_JsonStringValue(body,"title",title,jsonStart);
      if(!parsed) parsed=LUMPRO_JsonStringValue(body,"Title",title,jsonStart);
      if(!parsed) parsed=LUMPRO_JsonStringValue(body,"headline",title,jsonStart);
      if(!parsed) parsed=LUMPRO_JsonStringValue(body,"Headline",title,jsonStart);

      if(!LUMPRO_JsonStringValue(body,"id",eventId,jsonStart) &&
         !LUMPRO_JsonStringValue(body,"Id",eventId,jsonStart) &&
         !LUMPRO_JsonStringValue(body,"ID",eventId,jsonStart))
        {
         string n="";
         if(LUMPRO_JsonNumberValue(body,"id",n,jsonStart) ||
            LUMPRO_JsonNumberValue(body,"Id",n,jsonStart) ||
            LUMPRO_JsonNumberValue(body,"ID",n,jsonStart)) eventId=n;
        }

      if(eventId=="" && providerId==DIRECT_NEWS_GDELT)
         LUMPRO_JsonStringValue(body,"url",eventId,jsonStart);

      string rawPublished="";
      if(!LUMPRO_JsonStringValue(body,"date_published",rawPublished,jsonStart))
         if(!LUMPRO_JsonStringValue(body,"published",rawPublished,jsonStart))
            if(!LUMPRO_JsonStringValue(body,"published_at",rawPublished,jsonStart))
               if(!LUMPRO_JsonStringValue(body,"created_at",rawPublished,jsonStart))
                  if(!LUMPRO_JsonStringValue(body,"PublicationDate",rawPublished,jsonStart))
                     LUMPRO_JsonStringValue(body,"date",rawPublished,jsonStart);
      if(rawPublished!="") LUMPRO_ParsePublishedUtc(rawPublished,publishedUTC);

      if(publishedUTC<=0)
        {
         string epoch="";
         if(LUMPRO_JsonNumberValue(body,"created",epoch,jsonStart) ||
            LUMPRO_JsonNumberValue(body,"published",epoch,jsonStart) ||
            LUMPRO_JsonNumberValue(body,"timestamp",epoch,jsonStart))
           {
            long ep=(long)StringToInteger(epoch);
            if(ep>1000000000) publishedUTC=(datetime)ep;
           }
        }
     }

   if(providerId==DIRECT_NEWS_KITCO && parsed==false &&
      (StringFind(body,"<html")>=0 || StringFind(body,"<!DOCTYPE html")>=0))
     {
      gDirectNews[providerId]=st;
      LUMPRO_ProviderFailureTransition(providerId,http,"KITCO_STRUCTURED_FEED_UNAVAILABLE",nowUtc,"text/html",StringLen(body),StringFormat("%08X",Fnv1a32(body)));
      LUMPRO_WriteNewsRequestTelemetry(st.name,gLastNewsRequestID,nowUtc,endpointLogical,gLastNewsTransportCall,http,gLastNewsTransportError,gLastNewsRequestElapsedMs,gDirectNews[providerId].consecutiveFailures,stateBefore,gDirectNews[providerId].circuitState,gDirectNews[providerId].circuitUntilUTC,gDirectNews[providerId].nextEligibleRequestUTC,StringLen(body),"FAILED",0);
      return false;
     }

   if(!parsed || title=="")
     {
      gDirectNews[providerId]=st;
      LUMPRO_ProviderFailureTransition(providerId,http,"PAYLOAD_PARSE_FAILED",nowUtc,gLastNewsResponseContentType,StringLen(body),StringFormat("%08X",Fnv1a32(body)));
      LUMPRO_WriteNewsRequestTelemetry(st.name,gLastNewsRequestID,nowUtc,endpointLogical,gLastNewsTransportCall,http,gLastNewsTransportError,gLastNewsRequestElapsedMs,gDirectNews[providerId].consecutiveFailures,stateBefore,gDirectNews[providerId].circuitState,gDirectNews[providerId].circuitUntilUTC,gDirectNews[providerId].nextEligibleRequestUTC,StringLen(body),"FAILED",0);
      return false;
     }

   if(eventId=="") eventId=StringFormat("%08X",Fnv1a32(title));
   gDirectNews[providerId]=st;
   LUMPRO_ProviderSuccessTransition(providerId,http,nowUtc);
   // RecordDirectHeadline owns deduplication and updates last-event metadata.
   LUMPRO_RecordDirectHeadline(providerId,eventId,title,sourceClass,publishedUTC,nowUtc);
   int freshness=(publishedUTC>0 ? (int)MathMax(0.0,(double)(nowUtc-publishedUTC)) : 0);
   LUMPRO_WriteNewsRequestTelemetry(gDirectNews[providerId].name,gLastNewsRequestID,nowUtc,endpointLogical,gLastNewsTransportCall,http,gLastNewsTransportError,gLastNewsRequestElapsedMs,gDirectNews[providerId].consecutiveFailures,stateBefore,gDirectNews[providerId].circuitState,gDirectNews[providerId].circuitUntilUTC,gDirectNews[providerId].nextEligibleRequestUTC,StringLen(body),"OK",freshness);
   return true;
  }

bool LUMPRO_PollOneDirectProvider(datetime nowUtc)
  {
   for(int k=0;k<DIRECT_NEWS_PROVIDER_COUNT;k++)
     {
      int idx=(gDirectRoundRobin+k)%DIRECT_NEWS_PROVIDER_COUNT;
      bool enabled=LUMPRO_DirectProviderEnabled(idx);
      gDirectNews[idx].enabled=enabled;
      if(!enabled)
        {
         gDirectNews[idx].circuitState="DISABLED";
         continue;
        }

      bool configured=LUMPRO_DirectProviderConfigured(idx);
      gDirectNews[idx].configured=configured;
      if(!configured)
        {
         gDirectNews[idx].available=false;
         gDirectNews[idx].circuitState="DEGRADED";
         gDirectNews[idx].lastError="CREDENTIAL_NOT_CONFIGURED";
         continue;
        }

      if((gDirectNews[idx].circuitState=="COOLDOWN" ||
          gDirectNews[idx].circuitState=="CIRCUIT_OPEN") &&
         nowUtc<gDirectNews[idx].nextEligibleRequestUTC)
         continue;

      if(gDirectNews[idx].nextEligibleRequestUTC>0 &&
         nowUtc<gDirectNews[idx].nextEligibleRequestUTC)
         continue;

      if(gDirectNews[idx].circuitState=="COOLDOWN" ||
         gDirectNews[idx].circuitState=="CIRCUIT_OPEN")
        {
         string before=gDirectNews[idx].circuitState;
         gDirectNews[idx].circuitState="DEGRADED";
         LogEvent("NEWS_PROVIDER_STATE",
                  "Provider="+gDirectNews[idx].name+
                  " | StateBefore="+before+
                  " | StateAfter=DEGRADED | ProbeEligible=true");
        }

      gDirectRoundRobin=(idx+1)%DIRECT_NEWS_PROVIDER_COUNT;
      return LUMPRO_PollDirectProvider(idx,nowUtc); // exatamente uma tentativa elegivel
     }
   return false;
  }

bool LUMPRO_UpdateDirectExternalNews(datetime nowUtc)
  {
   ENUM_EXTERNAL_NEWS_STATE previousState=gExternalNews.state;
   string previousProviderState=gExternalNews.providerState;
   string previousEventId=gExternalNews.eventId;

   gExternalProvider.kind=NEWS_PROVIDER_DIRECT_MULTI;
   gExternalProvider.name="DIRECT_MULTI";

   // No maximo uma chamada HTTP por invocacao. Os providers possuem sua
   // propria cadencia; isso evita encadear varios timeouts no mesmo Timer.
   LUMPRO_PollOneDirectProvider(nowUtc);
   LUMPRO_RecomputeDirectNewsAggregate(nowUtc);

   if((previousState!=gExternalNews.state || previousProviderState!=gExternalNews.providerState) &&
      previousEventId==gExternalNews.eventId)
      LUMPRO_WriteNewsIntelligence("DIRECT_AGGREGATE_STATE_CHANGE");

   int cfg=0,en=0;
   int healthy=LUMPRO_DirectHealthyCount(nowUtc,cfg,en);
   return (cfg>0 && healthy>0);
  }

string LUMPRO_ExternalNewsStateText(ENUM_EXTERNAL_NEWS_STATE s)
  {
   switch(s)
     {
      case EXT_NEWS_CLEAR:             return "CLEAR";
      case EXT_NEWS_WATCH:             return "WATCH";
      case EXT_NEWS_CAUTION:           return "CAUTION";
      case EXT_NEWS_DIRECTIONAL_WATCH: return "DIRECTIONAL_WATCH";
      case EXT_NEWS_BLOCK_LONG:        return "BLOCK_LONG";
      case EXT_NEWS_BLOCK_SHORT:       return "BLOCK_SHORT";
      case EXT_NEWS_FULL_BLOCK:        return "FULL_BLOCK";
      case EXT_NEWS_SHOCK:             return "SHOCK";
      case EXT_NEWS_UNAVAILABLE:       return "UNAVAILABLE";
      case EXT_NEWS_STALE:             return "STALE";
     }
   return "UNAVAILABLE";
  }

ENUM_EXTERNAL_NEWS_STATE LUMPRO_ParseExternalNewsState(string s)
  {
   StringTrimLeft(s); StringTrimRight(s); StringToUpper(s);
   if(s=="CLEAR")             return EXT_NEWS_CLEAR;
   if(s=="WATCH")             return EXT_NEWS_WATCH;
   if(s=="CAUTION")           return EXT_NEWS_CAUTION;
   if(s=="DIRECTIONAL_WATCH") return EXT_NEWS_DIRECTIONAL_WATCH;
   if(s=="BLOCK_LONG")        return EXT_NEWS_BLOCK_LONG;
   if(s=="BLOCK_SHORT")       return EXT_NEWS_BLOCK_SHORT;
   if(s=="FULL_BLOCK")        return EXT_NEWS_FULL_BLOCK;
   if(s=="SHOCK")             return EXT_NEWS_SHOCK;
   if(s=="STALE")             return EXT_NEWS_STALE;
   return EXT_NEWS_UNAVAILABLE;
  }

string LUMPRO_PayloadValue(string payload,string key)
  {
   string parts[];
   int n=StringSplit(payload,';',parts);
   string wanted=key;
   StringToUpper(wanted);
   for(int i=0;i<n;i++)
     {
      string p=parts[i];
      int eq=StringFind(p,"=");
      if(eq<=0) continue;
      string k=StringSubstr(p,0,eq);
      string v=StringSubstr(p,eq+1);
      StringTrimLeft(k); StringTrimRight(k); StringToUpper(k);
      StringTrimLeft(v); StringTrimRight(v);
      if(k==wanted) return v;
     }
   return "";
  }

bool LUMPRO_UpdateExternalNewsFromPayload(string payload,string providerName,datetime nowUtc)
  {
   string stateText=LUMPRO_PayloadValue(payload,"state");
   if(stateText=="") return false;

   ExternalNewsSnapshot prev=gExternalNews;
   ENUM_EXTERNAL_NEWS_STATE st=LUMPRO_ParseExternalNewsState(stateText);
   if(st==EXT_NEWS_UNAVAILABLE && stateText!="UNAVAILABLE")
     {
      string tmp=stateText; StringToUpper(tmp);
      if(tmp!="UNAVAILABLE") return false;
     }

   gExternalNews.valid=true;
   gExternalNews.state=st;
   gExternalNews.providerState="ACTIVE";
   gExternalNews.lastSuccessfulUpdateUTC=nowUtc;
   gExternalNews.receivedUTC=nowUtc;

   string v="";
   v=LUMPRO_PayloadValue(payload,"severity");             if(v!="") gExternalNews.severity=(int)StringToInteger(v);
   v=LUMPRO_PayloadValue(payload,"confidence");           if(v!="") gExternalNews.confidence=StringToDouble(v);
   v=LUMPRO_PayloadValue(payload,"bias");                 if(v!="") gExternalNews.directionalHypothesis=v;
   v=LUMPRO_PayloadValue(payload,"potential_direction");  if(v!="") gExternalNews.potentialDirection=v;
   if(gExternalNews.potentialDirection=="" || gExternalNews.potentialDirection=="NONE")
      gExternalNews.potentialDirection=gExternalNews.directionalHypothesis;
   v=LUMPRO_PayloadValue(payload,"event_id");             if(v!="") gExternalNews.eventId=v;
   v=LUMPRO_PayloadValue(payload,"cluster_id");           if(v!="") gExternalNews.eventClusterId=v;
   v=LUMPRO_PayloadValue(payload,"source_class");         if(v!="") gExternalNews.sourceClass=v;
   v=LUMPRO_PayloadValue(payload,"sources_count");        if(v!="") gExternalNews.sourcesCount=(int)StringToInteger(v);
   v=LUMPRO_PayloadValue(payload,"affected_currencies");  if(v!="") gExternalNews.affectedCurrencies=v;
   v=LUMPRO_PayloadValue(payload,"affected_assets");      if(v!="") gExternalNews.affectedAssets=v;
   v=LUMPRO_PayloadValue(payload,"category");             if(v!="") gExternalNews.category=v;
   v=LUMPRO_PayloadValue(payload,"ttl");                  if(v!="") gExternalNews.impactTTL=(int)StringToInteger(v);
   v=LUMPRO_PayloadValue(payload,"native_match");         if(v!="") gExternalNews.nativeCalendarMatch=(StringToInteger(v)!=0 || v=="true" || v=="TRUE");
   v=LUMPRO_PayloadValue(payload,"reason");               if(v!="") gExternalNews.reason=v;

   v=LUMPRO_PayloadValue(payload,"first_seen_utc");
   if(v!="") gExternalNews.firstSeenUTC=(datetime)StringToInteger(v);
   v=LUMPRO_PayloadValue(payload,"published_utc");
   if(v!="") gExternalNews.publishedUTC=(datetime)StringToInteger(v);
   v=LUMPRO_PayloadValue(payload,"last_update_utc");
   gExternalNews.lastUpdateUTC=(v!="" ? (datetime)StringToInteger(v) : nowUtc);
   v=LUMPRO_PayloadValue(payload,"heartbeat_utc");
   gExternalNews.lastHeartbeatUTC=(v!="" ? (datetime)StringToInteger(v) : nowUtc);

   // Classificacao informacional defensiva. O EA nao inventa severidade:
   // apenas impede que uma fonte UNCONFIRMED, isolada e sem confirmacao
   // adicional ganhe autoridade de BLOCK/SHOCK.
   string srcClass=gExternalNews.sourceClass;
   StringToUpper(srcClass);
   if(srcClass=="") srcClass="UNCONFIRMED";
   if(srcClass!="OFFICIAL" && srcClass!="PRIMARY_TRUSTED" &&
      srcClass!="TRUSTED_SECONDARY" && srcClass!="UNCONFIRMED")
      return false;
   gExternalNews.sourceClass=srcClass;
   if(gExternalNews.sourcesCount<1) gExternalNews.sourcesCount=1;
   if(gExternalNews.eventClusterId=="") gExternalNews.eventClusterId=gExternalNews.eventId;

   LUMPRO_UpdateNewsMarketConfirmation();
   bool aggressive=(gExternalNews.state==EXT_NEWS_BLOCK_LONG ||
                    gExternalNews.state==EXT_NEWS_BLOCK_SHORT ||
                    gExternalNews.state==EXT_NEWS_FULL_BLOCK ||
                    gExternalNews.state==EXT_NEWS_SHOCK);
   bool additionalConfirmation=(gExternalNews.sourcesCount>=2 ||
                                gExternalNews.nativeCalendarMatch ||
                                gExternalNews.marketConfirmation);
   if(srcClass=="UNCONFIRMED" && aggressive && !additionalConfirmation)
     {
      gExternalNews.state=EXT_NEWS_CAUTION;
      gExternalNews.reason=(gExternalNews.reason!=""?gExternalNews.reason+" | ":"")+
                           "UNCONFIRMED_NOT_CORROBORATED";
     }

   gExternalNews.dataAgeSeconds=(int)MathMax(0.0,(double)(nowUtc-gExternalNews.lastUpdateUTC));
   if(InpExternalNewsStaleSeconds>0 &&
      gExternalNews.dataAgeSeconds>InpExternalNewsStaleSeconds)
     {
      gExternalNews.state=EXT_NEWS_STALE;
      gExternalNews.providerState="STALE";
     }

   gExternalProvider.name=providerName;
   gExternalProvider.available=true;
   gExternalProvider.lastHeartbeatUTC=gExternalNews.lastHeartbeatUTC;
   gExternalProvider.lastSuccessfulUpdateUTC=nowUtc;

   LUMPRO_UpdateNewsMarketConfirmation();

   bool changed=(prev.state!=gExternalNews.state ||
                 prev.eventId!=gExternalNews.eventId ||
                 prev.eventClusterId!=gExternalNews.eventClusterId ||
                 prev.severity!=gExternalNews.severity ||
                 MathAbs(prev.confidence-gExternalNews.confidence)>0.000001);
   if(changed)
      LUMPRO_WriteNewsIntelligence("EXTERNAL_UPDATE");

   return true;
  }

bool LUMPRO_UpdateLocalNewsBridge(datetime nowUtc)
  {
   gExternalProvider.kind=NEWS_PROVIDER_LOCAL_BRIDGE;
   gExternalProvider.name="LOCAL_NEWS_BRIDGE";

   int poll=(InpNewsBridgePollSeconds<1 ? 1 : InpNewsBridgePollSeconds);
   if(gLastExternalNewsPollUTC>0 && (nowUtc-gLastExternalNewsPollUTC)<poll)
     {
      LUMPRO_RefreshExternalNewsStaleness(nowUtc);
      return gExternalProvider.available;
     }
   gLastExternalNewsPollUTC=nowUtc;

   int flags=FILE_READ|FILE_TXT|FILE_ANSI|FILE_SHARE_READ;
   if(InpNewsBridgeUseCommonFiles) flags|=FILE_COMMON;

   ResetLastError();
   int h=FileOpen(InpNewsBridgeSnapshotFile,flags,0,CP_UTF8);
   if(h==INVALID_HANDLE)
     {
      int err=GetLastError();
      gExternalProvider.available=false;
      gExternalNews.valid=false;
      gExternalNews.state=EXT_NEWS_UNAVAILABLE;
      gExternalNews.providerState="BRIDGE_UNAVAILABLE";
      gExternalNews.reason="BRIDGE_SNAPSHOT_OPEN_FAILED_"+IntegerToString(err);
      LUMPRO_RefreshExternalNewsStaleness(nowUtc);
      return false;
     }

   string payload="";
   while(!FileIsEnding(h))
     {
      string ln=FileReadString(h);
      StringTrimRight(ln);
      if(ln=="") continue;
      if(payload!="") payload+=";";
      payload+=ln;
     }
   FileClose(h);

   if(payload=="")
     {
      gExternalProvider.available=false;
      gExternalNews.valid=false;
      gExternalNews.state=EXT_NEWS_UNAVAILABLE;
      gExternalNews.providerState="BRIDGE_EMPTY";
      gExternalNews.reason="BRIDGE_EMPTY_SNAPSHOT";
      return false;
     }

   bool ok=LUMPRO_UpdateExternalNewsFromPayload(payload,"LOCAL_NEWS_BRIDGE",nowUtc);
   if(!ok)
     {
      gExternalProvider.available=false;
      gExternalNews.valid=false;
      gExternalNews.state=EXT_NEWS_UNAVAILABLE;
      gExternalNews.providerState="BRIDGE_INVALID";
      gExternalNews.reason="BRIDGE_INVALID_SNAPSHOT";
      return false;
     }

   string bridgeState=LUMPRO_PayloadValue(payload,"provider_state");
   if(bridgeState!="") gExternalNews.providerState=bridgeState;

   // A leitura local bem-sucedida nao renova artificialmente a saude da News.
   // A autoridade de freshness e' o heartbeat produzido pelo Bridge.
   datetime bridgeHeartbeat=gExternalNews.lastHeartbeatUTC;
   if(bridgeHeartbeat<=0) bridgeHeartbeat=gExternalNews.lastUpdateUTC;
   if(bridgeHeartbeat>0)
     {
      gExternalNews.lastSuccessfulUpdateUTC=bridgeHeartbeat;
      gExternalProvider.lastSuccessfulUpdateUTC=bridgeHeartbeat;
      gExternalProvider.lastHeartbeatUTC=bridgeHeartbeat;
      gExternalNews.dataAgeSeconds=(int)MathMax(0.0,(double)(nowUtc-bridgeHeartbeat));
     }

   gExternalProvider.kind=NEWS_PROVIDER_LOCAL_BRIDGE;
   gExternalProvider.name="LOCAL_NEWS_BRIDGE";
   gExternalProvider.available=true;
   LUMPRO_RefreshExternalNewsStaleness(nowUtc);
   return (gExternalNews.state!=EXT_NEWS_UNAVAILABLE && gExternalNews.state!=EXT_NEWS_STALE);
  }

bool LUMPRO_UpdateLiveExternalNews(datetime nowUtc)
  {
   if(InpExternalNewsSourceMode==EXTERNAL_NEWS_SOURCE_LOCAL_BRIDGE)
      return LUMPRO_UpdateLocalNewsBridge(nowUtc);
   if(InpExternalNewsSourceMode==EXTERNAL_NEWS_SOURCE_DIRECT_PROVIDERS)
      return LUMPRO_UpdateDirectExternalNews(nowUtc);

   gExternalProvider.kind=NEWS_PROVIDER_EXTERNAL_HTTP;
   gExternalProvider.name="EXTERNAL_HTTP";

   if(InpExternalNewsEndpoint=="")
     {
      gExternalProvider.available=false;
      gExternalNews.valid=false;
      gExternalNews.state=EXT_NEWS_UNAVAILABLE;
      gExternalNews.providerState="UNAVAILABLE";
      gExternalNews.reason="ENDPOINT_NOT_CONFIGURED";
      return false;
     }

   string payload="",httpErr="";
   int http=0;
   datetime attemptUtc=nowUtc;
   bool httpOk=LUMPRO_HttpGet(InpExternalNewsEndpoint,InpExternalNewsHeaders,LUMPRO_EffectiveNewsTimeoutMs(),payload,http,httpErr);
   if(!httpOk)
     {
      gExternalProvider.available=false;
      gExternalNews.valid=false;
      gExternalNews.state=EXT_NEWS_UNAVAILABLE;
      gExternalNews.providerState="UNAVAILABLE";
      gExternalNews.reason=httpErr;
      LUMPRO_WriteNewsRequestTelemetry("NORMALIZED_ENDPOINT",gLastNewsRequestID,attemptUtc,"NORMALIZED_ENDPOINT",gLastNewsTransportCall,http,gLastNewsTransportError,gLastNewsRequestElapsedMs,0,"N/A","UNAVAILABLE",0,nowUtc+(InpExternalNewsPollSeconds<1 ? 1 : InpExternalNewsPollSeconds),gLastNewsPayloadBytes,"NOT_RUN",0);
      return false;
     }
   if(StringLen(payload)<=0)
     {
      gExternalProvider.available=false;
      gExternalNews.valid=false;
      gExternalNews.state=EXT_NEWS_UNAVAILABLE;
      gExternalNews.providerState="UNAVAILABLE";
      gExternalNews.reason="EMPTY_PAYLOAD";
      return false;
     }

   bool ok=LUMPRO_UpdateExternalNewsFromPayload(payload,"EXTERNAL_HTTP",nowUtc);
   if(!ok)
     {
      gExternalProvider.available=false;
      gExternalNews.valid=false;
      gExternalNews.state=EXT_NEWS_UNAVAILABLE;
      gExternalNews.providerState="UNAVAILABLE";
      gExternalNews.reason="INVALID_PAYLOAD";
     }
   int freshness=(gExternalNews.lastUpdateUTC>0 ? (int)MathMax(0.0,(double)(nowUtc-gExternalNews.lastUpdateUTC)) : 0);
   LUMPRO_WriteNewsRequestTelemetry("NORMALIZED_ENDPOINT",gLastNewsRequestID,attemptUtc,"NORMALIZED_ENDPOINT",gLastNewsTransportCall,http,gLastNewsTransportError,gLastNewsRequestElapsedMs,0,"N/A",(ok?"HEALTHY":"DEGRADED"),0,nowUtc+(InpExternalNewsPollSeconds<1 ? 1 : InpExternalNewsPollSeconds),StringLen(payload),(ok?"OK":"FAILED"),freshness);
   return ok;
  }

bool LUMPRO_UpdateHistoricalNewsReplay(datetime nowUtc)
  {
   gExternalProvider.kind=NEWS_PROVIDER_HISTORICAL_REPLAY;
   gExternalProvider.name="HISTORICAL_REPLAY";

   if(InpHistoricalNewsReplayFile=="")
     {
      gExternalProvider.available=false;
      gExternalNews.valid=false;
      gExternalNews.state=EXT_NEWS_UNAVAILABLE;
      gExternalNews.providerState="REPLAY_UNAVAILABLE";
      gExternalNews.reason="REPLAY_FILE_NOT_CONFIGURED";
      gExternalNewsParity="NOT_VALIDATED";
      gExternalNewsProtection="NOT_REPLAYED";
      return false;
     }

   if(!FileIsExist(InpHistoricalNewsReplayFile))
     {
      gExternalProvider.available=false;
      gExternalNews.valid=false;
      gExternalNews.state=EXT_NEWS_UNAVAILABLE;
      gExternalNews.providerState="REPLAY_UNAVAILABLE";
      gExternalNews.reason="REPLAY_FILE_NOT_FOUND";
      gExternalNewsParity="NOT_VALIDATED";
      gExternalNewsProtection="NOT_REPLAYED";
      return false;
     }

   ResetLastError();
   int h=FileOpen(InpHistoricalNewsReplayFile,FILE_READ|FILE_TXT|FILE_ANSI|FILE_SHARE_READ);
   if(h==INVALID_HANDLE)
     {
      gExternalProvider.available=false;
      gExternalNews.valid=false;
      gExternalNews.state=EXT_NEWS_UNAVAILABLE;
      gExternalNews.providerState="REPLAY_UNAVAILABLE";
      gExternalNews.reason="REPLAY_OPEN_FAILED_"+IntegerToString(GetLastError());
      gExternalNewsParity="NOT_VALIDATED";
      gExternalNewsProtection="NOT_REPLAYED";
      return false;
     }

   string expected=
      "effective_from_utc;effective_to_utc;state;severity;confidence;bias;event_id;cluster_id;"
      "source_class;sources_count;category;affected_currencies;affected_assets;reason";
   string header="";
   if(!FileIsEnding(h)) header=FileReadString(h);
   StringTrimRight(header);
   if(header!=expected)
     {
      FileClose(h);
      gExternalProvider.available=false;
      gExternalNews.valid=false;
      gExternalNews.state=EXT_NEWS_UNAVAILABLE;
      gExternalNews.providerState="REPLAY_UNAVAILABLE";
      gExternalNews.reason="REPLAY_SCHEMA_MISMATCH";
      gExternalNewsParity="NOT_VALIDATED";
      gExternalNewsProtection="NOT_REPLAYED";
      return false;
     }

   bool found=false;
   string payload="";
   while(!FileIsEnding(h))
     {
      string ln=FileReadString(h);
      StringTrimRight(ln);
      if(ln=="") continue;
      string f[];
      int n=StringSplit(ln,';',f);
      if(n<14) continue;
      datetime a=(datetime)StringToInteger(f[0]);
      datetime b=(datetime)StringToInteger(f[1]);
      if(nowUtc<a || nowUtc>b) continue;

      payload="state="+f[2]+
              ";severity="+f[3]+
              ";confidence="+f[4]+
              ";bias="+f[5]+
              ";potential_direction="+f[5]+
              ";event_id="+f[6]+
              ";cluster_id="+f[7]+
              ";source_class="+f[8]+
              ";sources_count="+f[9]+
              ";category="+f[10]+
              ";affected_currencies="+f[11]+
              ";affected_assets="+f[12]+
              ";reason="+f[13]+
              ";last_update_utc="+StringFormat("%I64d",(long)nowUtc)+
              ";heartbeat_utc="+StringFormat("%I64d",(long)nowUtc);
      found=true;
      break;
     }
   FileClose(h);

   if(!found)
     {
      gExternalProvider.available=false;
      gExternalNews.valid=false;
      gExternalNews.state=EXT_NEWS_UNAVAILABLE;
      gExternalNews.providerState="REPLAY_GAP";
      gExternalNews.reason="REPLAY_NO_COVERAGE_FOR_TIMESTAMP";
      gExternalNewsParity="NOT_VALIDATED";
      gExternalNewsProtection="NOT_REPLAYED";
      return false;
     }

   bool ok=LUMPRO_UpdateExternalNewsFromPayload(payload,"HISTORICAL_REPLAY",nowUtc);
   gExternalNewsParity=(ok ? "VALIDATED_BY_REPLAY_FILE" : "NOT_VALIDATED");
   gExternalNewsProtection=(ok ? "REPLAYED" : "NOT_REPLAYED");
   return ok;
  }

void LUMPRO_RefreshExternalNewsStaleness(datetime nowUtc)
  {
   // Em DIRECT_PROVIDERS a unica autoridade de health/stale e o agregador
   // dos providers. A rotina generica nao pode sobrescrever DIRECT_*.
   if(!(bool)MQLInfoInteger(MQL_TESTER) &&
      InpExternalNewsSourceMode==EXTERNAL_NEWS_SOURCE_DIRECT_PROVIDERS)
     {
      LUMPRO_RecomputeDirectNewsAggregate(nowUtc);
      return;
     }

   if(InpExternalNewsMode==EXTERNAL_NEWS_OFF)
     {
      gExternalNews.state=EXT_NEWS_CLEAR;
      gExternalNews.providerState="DISABLED";
      return;
     }

   if(gExternalNews.lastSuccessfulUpdateUTC<=0)
     {
      gExternalNews.state=EXT_NEWS_UNAVAILABLE;
      gExternalNews.providerState="UNAVAILABLE";
      return;
     }

   int age=(int)MathMax(0.0,(double)(nowUtc-gExternalNews.lastSuccessfulUpdateUTC));
   gExternalNews.dataAgeSeconds=age;
   if(InpExternalNewsStaleSeconds>0 && age>InpExternalNewsStaleSeconds)
     {
      if(gExternalNews.state!=EXT_NEWS_STALE)
        {
         gExternalNews.state=EXT_NEWS_STALE;
         gExternalNews.providerState="STALE";
         gExternalNews.reason="HEARTBEAT_EXPIRED";
         LUMPRO_WriteNewsIntelligence("STALE_TRANSITION");
        }
     }
  }

void LUMPRO_UpdateExternalNewsScheduler()
  {
   if(InpExternalNewsMode==EXTERNAL_NEWS_OFF)
     {
      gExternalNews.state=EXT_NEWS_CLEAR;
      gExternalNews.providerState="DISABLED";
      return;
     }

   datetime nowUtc=LUMPRO_NowUTC();
   bool tester=(bool)MQLInfoInteger(MQL_TESTER);

   if(tester)
     {
      // Tester nunca consulta a web. Replay historico e' a unica autoridade.
      int poll=(InpExternalNewsPollSeconds<1 ? 1 : InpExternalNewsPollSeconds);
      if(gLastExternalNewsPollUTC>0 && (nowUtc-gLastExternalNewsPollUTC)<poll)
         return;
      gLastExternalNewsPollUTC=nowUtc;

      bool okReplay=LUMPRO_UpdateHistoricalNewsReplay(nowUtc);
      if(!okReplay)
        {
         LUMPRO_RefreshExternalNewsStaleness(nowUtc);
         if(gExternalNews.lastSuccessfulUpdateUTC<=0)
           {
            gExternalNews.state=EXT_NEWS_UNAVAILABLE;
            gExternalNews.providerState="REPLAY_UNAVAILABLE";
           }
         LUMPRO_WriteNewsIntelligence("REPLAY_UPDATE_FAILED");
        }
      return;
     }

   if(InpExternalNewsSourceMode==EXTERNAL_NEWS_SOURCE_LOCAL_BRIDGE)
     {
      // Producao: leitura local. Nenhuma chamada HTTP ocorre no event loop.
      LUMPRO_UpdateLocalNewsBridge(nowUtc);
      return;
     }

   if(InpExternalNewsSourceMode==EXTERNAL_NEWS_SOURCE_DIRECT_PROVIDERS)
     {
      // Compatibilidade/degradado: no maximo UM WebRequest elegivel por ciclo,
      // com timeout efetivo rigidamente limitado a 500..1500 ms.
      LUMPRO_UpdateDirectExternalNews(nowUtc);
      return;
     }

   // Endpoint normalizado legado: uma chamada por cadencia global.
   LUMPRO_RefreshExternalNewsStaleness(nowUtc);
   int poll=(InpExternalNewsPollSeconds<1 ? 1 : InpExternalNewsPollSeconds);
   if(gLastExternalNewsPollUTC>0 && (nowUtc-gLastExternalNewsPollUTC)<poll)
      return;
   gLastExternalNewsPollUTC=nowUtc;

   bool ok=LUMPRO_UpdateLiveExternalNews(nowUtc);
   if(!ok)
     {
      LUMPRO_RefreshExternalNewsStaleness(nowUtc);
      if(gExternalNews.lastSuccessfulUpdateUTC<=0)
        {
         gExternalNews.state=EXT_NEWS_UNAVAILABLE;
         gExternalNews.providerState="UNAVAILABLE";
        }
      LUMPRO_WriteNewsIntelligence("LIVE_UPDATE_FAILED");
     }
  }

bool LUMPRO_ExternalNewsAllowsDirection(int direction,string &reason)
  {
   reason="";
   if(InpExternalNewsMode==EXTERNAL_NEWS_OFF) return true;

   LUMPRO_RefreshExternalNewsStaleness(LUMPRO_NowUTC());
   ENUM_EXTERNAL_NEWS_STATE st=gExternalNews.state;

   if(st==EXT_NEWS_FULL_BLOCK)
     { reason="EXTERNAL_NEWS_FULL_BLOCK"; return false; }
   if(st==EXT_NEWS_SHOCK)
     { reason="EXTERNAL_NEWS_SHOCK"; return false; }
   if(st==EXT_NEWS_BLOCK_LONG && direction>0)
     { reason="EXTERNAL_NEWS_BLOCK_LONG"; return false; }
   if(st==EXT_NEWS_BLOCK_SHORT && direction<0)
     { reason="EXTERNAL_NEWS_BLOCK_SHORT"; return false; }

   if((st==EXT_NEWS_UNAVAILABLE || st==EXT_NEWS_STALE) &&
      InpExternalNewsMode==EXTERNAL_NEWS_REQUIRED)
     {
      reason=(st==EXT_NEWS_STALE ? "EXTERNAL_NEWS_STALE" : "EXTERNAL_NEWS_UNAVAILABLE");
      return false;
     }

   // WATCH/CAUTION/DIRECTIONAL_WATCH nunca criam entrada nem alteram score.
   return true;
  }

void LUMPRO_UpdateNewsMarketConfirmation()
  {
   gExternalNews.marketConfirmation=false;
   gExternalNews.strategyConfirmation=false;

   string d=gExternalNews.potentialDirection;
   StringToUpper(d);

   if(d=="BUY" || d=="XAU_BULLISH" || d=="USD_BEARISH")
     {
      gExternalNews.marketConfirmation=
         (gSnap.trendBuy &&
          gSnap.flowBuy>=InpMinFlowScore &&
          gSnap.flowBuy>=gSnap.flowSell+InpFlowDominance);
      gExternalNews.strategyConfirmation=
         (gExternalNews.marketConfirmation &&
          gSnap.combBuy>=InpMinCombinedScore);
     }
   else if(d=="SELL" || d=="XAU_BEARISH" || d=="USD_BULLISH")
     {
      gExternalNews.marketConfirmation=
         (gSnap.trendSell &&
          gSnap.flowSell>=InpMinFlowScore &&
          gSnap.flowSell>=gSnap.flowBuy+InpFlowDominance);
      gExternalNews.strategyConfirmation=
         (gExternalNews.marketConfirmation &&
          gSnap.combSell>=InpMinCombinedScore);
     }
  }

string LUMPRO_NativeNewsStateText()
  {
   return NewsStateText();
  }

string LUMPRO_L0PermissionText()
  {
   if(!CfgNewsBlocksNewBasket()) return "NEWS_NOT_AUTHORIZED_TO_BLOCK_L0";
   string r="";
   if(!LUMPRO_ExternalNewsAllowsDirection(1,r) &&
      !LUMPRO_ExternalNewsAllowsDirection(-1,r))
      return "BLOCKED";
   if(InpExternalNewsMode==EXTERNAL_NEWS_REQUIRED &&
      (gExternalNews.state==EXT_NEWS_UNAVAILABLE || gExternalNews.state==EXT_NEWS_STALE))
      return "BLOCKED";
   return "BY_DIRECTION";
  }

string LUMPRO_RecoveryPermissionNewsText()
  {
   if(!gBasket.active) return "N/A";
   if(!CfgNewsBlocksRecovery()) return "NEWS_NOT_AUTHORIZED_TO_BLOCK_RECOVERY";
   int dir=(gBasket.direction==POSITION_TYPE_BUY?1:-1);
   string r="";
   return (LUMPRO_ExternalNewsAllowsDirection(dir,r) ? "ALLOWED_BY_NEWS" : "BLOCKED_"+r);
  }

//+------------------------------------------------------------------+
//| LUMERA PRO - Telemetry append-only                                |
//+------------------------------------------------------------------+
string LUMPRO_CsvEscape(string s)
  {
   StringReplace(s,"\r"," ");
   StringReplace(s,"\n"," ");
   StringReplace(s,";"," , ");
   return s;
  }

string LUMPRO_CommonTelemetryHeader()
  {
   return
      "SchemaVersion;ProductName;ProductVersion;BuildID;ReleaseState;RunID;ConfigHash;"
      "AccountHash;Broker;Server;Symbol;Magic;BasketID;SignalID;DecisionID;IntentID;EventID;"
      "TimestampServer;TimestampUTC;SequenceNumber";
  }

string LUMPRO_CommonTelemetryPrefix(string signalId="",string decisionId="",string intentId="",string eventId="")
  {
   gTelemetrySequence++;
   datetime srv=TimeTradeServer(); if(srv<=0) srv=TimeCurrent();
   datetime utc=LUMPRO_NowUTC();
   string basketId=(gBasket.basketId>0 ? StringFormat("%I64u",gBasket.basketId) :
                    (gContract.active ? StringFormat("%I64u",gContract.basketId) : ""));
   return
      LUMPRO_SCHEMA_VERSION+";"+
      LUMPRO_PRODUCT_NAME+";"+
      LUMPRO_PRODUCT_VERSION+";"+
      LUMPRO_BUILD_ID+";"+
      LUMPRO_RELEASE_STATE+";"+
      gRunID+";"+
      gCurrentConfigHash+";"+
      gAccountHash+";"+
      LUMPRO_CsvEscape(AccountInfoString(ACCOUNT_COMPANY))+";"+
      LUMPRO_CsvEscape(AccountInfoString(ACCOUNT_SERVER))+";"+
      LUMPRO_CsvEscape(_Symbol)+";"+
      StringFormat("%I64u",InpMagicNumber)+";"+
      basketId+";"+
      LUMPRO_CsvEscape(signalId)+";"+
      LUMPRO_CsvEscape(decisionId)+";"+
      LUMPRO_CsvEscape(intentId)+";"+
      LUMPRO_CsvEscape(eventId)+";"+
      TimeToString(srv,TIME_DATE|TIME_SECONDS)+";"+
      TimeToString(utc,TIME_DATE|TIME_SECONDS)+";"+
      StringFormat("%I64u",gTelemetrySequence);
  }

string LUMPRO_TelemetryFamilyForLegacyKind(string kind)
  {
   string k=kind; StringToUpper(k);
   if(k=="BARS")    return "MARKET_STATE";
   if(k=="EVENTS")  return "EXECUTION";
   if(k=="BASKETS") return "BASKET_SUMMARY";
   return k;
  }

string LUMPRO_TelemetryFilePath(string family,int part)
  {
   string fld=CsvSanitize(InpCsvFolder);
   if(fld=="") fld="LUMERA_PRO";
   string fam=family; StringToUpper(fam);
   string d=TimeToString(LUMPRO_NowUTC(),TIME_DATE);
   StringReplace(d,".","-");
   string p=StringFormat("PART%03d",part);
   return StringFormat("%s\\LUMERA_PRO_%s_%s_%s_%I64u_%s.csv",
                       fld,fam,d,CsvSanitize(_Symbol),InpMagicNumber,p);
  }

bool LUMPRO_TelemetryWriteRaw(string family,string payloadHeader,string payload,bool critical=false)
  {
   if(!InpEnableCsvTelemetry) return false;

   string fld=CsvSanitize(InpCsvFolder);
   if(fld=="") fld="LUMERA_PRO";
   FolderCreate(fld);

   string fullHeader=LUMPRO_CommonTelemetryHeader();
   if(payloadHeader!="") fullHeader+=";"+payloadHeader;

   string fullLine=LUMPRO_CommonTelemetryPrefix(gCurrentSignalID,
                                                 gCurrentDecisionID,
                                                 gCurrentIntentID,
                                                 gCurrentEventID);
   if(payload!="") fullLine+=";"+payload;

   ulong maxBytes=(ulong)MathMax(1,InpTelemetryMaxFileMB)*1024*1024;
   int lastErr=0;

   for(int part=1;part<=999;part++)
     {
      string fn=LUMPRO_TelemetryFilePath(family,part);
      bool exists=FileIsExist(fn);

      if(exists)
        {
         ResetLastError();
         int rh=FileOpen(fn,FILE_READ|FILE_TXT|FILE_ANSI|FILE_SHARE_READ);
         if(rh==INVALID_HANDLE)
           {
            lastErr=GetLastError();
            continue; // conflito persistente -> nova PART
           }

         string existingHeader="";
         string firstRecord="";
         if(!FileIsEnding(rh)) existingHeader=FileReadString(rh);
         if(!FileIsEnding(rh)) firstRecord=FileReadString(rh);
         StringTrimRight(existingHeader);
         StringTrimRight(firstRecord);
         ulong sz=FileSize(rh);
         FileClose(rh);

         bool schemaCompatible=true;
         if(firstRecord!="")
           {
            string expectedSchemaPrefix=LUMPRO_SCHEMA_VERSION+";";
            schemaCompatible=(StringFind(firstRecord,expectedSchemaPrefix)==0);
           }

         // Mudanca de SchemaVersion nunca reutiliza arquivo antigo.
         // Como os CSVs sao append-only, a proxima PART e criada.
         if(existingHeader!=fullHeader || !schemaCompatible || sz>=maxBytes)
            continue;
        }

      ResetLastError();
      int h;
      if(!exists)
         h=FileOpen(fn,FILE_WRITE|FILE_TXT|FILE_ANSI);
      else
         h=FileOpen(fn,FILE_READ|FILE_WRITE|FILE_TXT|FILE_ANSI);

      if(h==INVALID_HANDLE)
        {
         lastErr=GetLastError();
         continue;
        }

      if(exists) FileSeek(h,0,SEEK_END);
      else FileWriteString(h,fullHeader+"\r\n");

      FileWriteString(h,fullLine+"\r\n");
      if(critical) FileFlush(h);
      FileClose(h);

      gCurrentCsvPart=StringFormat("PART%03d",part);
      gCsvRows++;
      gCsvLastError=0;
      gTelemetryConsecutiveErrors=0;
      gTelemetryHealthy=true;
      gTelemetryLastError="";
      return true;
     }

   if(lastErr==0) lastErr=GetLastError();
   gCsvErrors++;gCsvLastError=lastErr;
   gTelemetryConsecutiveErrors++;
   gTelemetryLastError="TELEMETRY_IO_ERROR_"+IntegerToString(lastErr);
   if(InpTelemetryFailureThreshold<1 ||
      gTelemetryConsecutiveErrors>=InpTelemetryFailureThreshold)
      gTelemetryHealthy=false;

   Print(LUMPRO_PRODUCT_NAME,
         " | EVENT=TELEMETRY_IO_ERROR | Family=",family,
         " | Error=",lastErr,
         " | Consecutive=",gTelemetryConsecutiveErrors,
         " | ExistingFilesPreserved=true");
   return false;
  }

bool LUMPRO_TelemetryTradeAllowed(string &reason)
  {
   reason="";
   if(!InpTelemetryRequiredForTrading) return true;
   if(gTelemetryHealthy) return true;
   reason="TELEMETRY_REQUIRED_IO_ERROR";
   return false;
  }

string LUMPRO_EffectiveInputsSnapshot()
  {
   // Snapshot efetivo para auditoria. Header de autenticacao externa e' secreto:
   // nunca entra em CSV/hash/log.
   return
      "AllowedSymbol="+InpAllowedSymbol+
      "|AllowBrokerSuffix="+IntegerToString((int)InpAllowBrokerSuffix)+
      "|Magic="+StringFormat("%I64u",InpMagicNumber)+
      "|AllowBuy="+IntegerToString((int)InpAllowBuy)+
      "|AllowSell="+IntegerToString((int)InpAllowSell)+
      "|InitialLot="+CsvNum(InpInitialLot,8)+
      "|Multiplier="+CsvNum(InpMultiplier,8)+
      "|MaxRecoveryLevels="+IntegerToString(InpMaxRecoveryLevels)+
      "|GridMode="+IntegerToString((int)InpRecoveryGridMode)+
      "|GridFixed="+IntegerToString(InpGridDistancePoints)+
      "|GridATR="+CsvNum(InpGridATRMultiplier,8)+
      "|GridMin="+IntegerToString(InpGridMinPoints)+
      "|GridMax="+IntegerToString(InpGridMaxPoints)+
      "|ProfitManagementMode="+IntegerToString((int)InpProfitManagementMode)+
      "|ProfitUnit="+IntegerToString((int)InpTrailUnit)+
      "|SingleProfitTargetMoney="+CsvNum(InpSingleProfitTargetMoney,2)+
      "|BasketProfitTargetMoney="+CsvNum(InpBasketProfitTargetMoney,2)+
      "|PreTargetProtectionEnabled="+IntegerToString((int)InpPreTargetProtectionEnabled)+
      "|PreTargetActivationSingle="+CsvNum(InpPreTargetActivationSingleMoney,2)+
      "|PreTargetActivationBasket="+CsvNum(InpPreTargetActivationBasketMoney,2)+
      "|PreTargetDistanceSingle="+CsvNum(InpPreTargetDistanceSingleMoney,2)+
      "|PreTargetDistanceBasket="+CsvNum(InpPreTargetDistanceBasketMoney,2)+
      "|LossManagementEnabled="+IntegerToString((int)InpLossManagementEnabled)+
      "|DailyLossEnabled="+IntegerToString((int)InpDailyLossEnabled)+
      "|DailyLossAuthorityActive="+IntegerToString((int)DailyLossAuthorityActive())+
      "|DailyLossPolicy="+IntegerToString((int)InpDailyLossPolicy)+
      "|EmergencyProtectionEnabled="+IntegerToString((int)InpEmergencyProtectionEnabled)+
      "|EmergencyMode="+IntegerToString((int)InpEmergencyMode)+
      "|EmergencyAccountLossPct="+CsvNum(InpEmergencyAccountLossPct,2)+
      "|EmergencyMarginLevelPct="+CsvNum(InpEmergencyMarginLevelPct,2)+
      "|RecoveryExposureCapEnabled="+IntegerToString((int)InpRecoveryExposureCapEnabled)+
      "|RecoveryExposureCapMode="+IntegerToString((int)InpRecoveryExposureCapMode)+
      "|RecoveryExposureCapMoney="+CsvNum(InpRecoveryExposureCapMoney,2)+
      "|RecoveryExposureCapPercent="+CsvNum(InpRecoveryExposureCapPercent,2)+
      "|DashboardSchema=EA_DASHBOARD_STANDARD_V1"+
      "|TrendMode="+IntegerToString((int)InpTrendFilterMode)+
      "|EMA="+IntegerToString(InpTrendEMAPeriod)+
      "|ATR="+IntegerToString(InpATRPeriod)+
      "|MinFlow="+CsvNum(InpMinFlowScore,2)+
      "|Dominance="+CsvNum(InpFlowDominance,2)+
      "|MinCombined="+CsvNum(InpMinCombinedScore,2)+
      "|MinLiquidity="+CsvNum(InpMinEntryLiquidityScore,2)+
      "|BasketStopMode="+IntegerToString((int)InpBasketStopMode)+
      "|DailyLossPct="+CsvNum(InpDailyLossLimitPct,4)+
      "|MinMarginPct="+CsvNum(InpMinMarginLevelPct,2)+
      "|MaxBasketVolume="+CsvNum(InpMaxBasketVolume,4)+
      "|DailyProfitTarget="+CsvNum(InpDailyProfitTarget,2)+
      "|ExternalNewsMode="+IntegerToString((int)InpExternalNewsMode)+
      "|ExternalSourceMode="+IntegerToString((int)InpExternalNewsSourceMode)+
      "|CalendarFilter="+IntegerToString((int)InpUseNewsFilter)+
      "|NewsBlocksNewBasket="+IntegerToString((int)InpNewsBlocksNewBasket)+
      "|NewsBlocksRecovery="+IntegerToString((int)InpNewsBlocksRecovery)+
      "|CalendarBefore="+IntegerToString(InpMinutesBeforeNews)+
      "|CalendarAfter="+IntegerToString(InpMinutesAfterNews)+
      "|CalendarLookahead="+IntegerToString(InpCalendarLookaheadHours)+
      "|NewsBridgeFile="+LUMPRO_CsvEscape(InpNewsBridgeSnapshotFile)+
      "|NewsBridgeCommon="+IntegerToString((int)InpNewsBridgeUseCommonFiles)+
      "|NewsBridgePollSec="+IntegerToString(InpNewsBridgePollSeconds)+
      "|ExternalEndpoint="+LUMPRO_CsvEscape(InpExternalNewsEndpoint)+
      "|ExternalPollSec="+IntegerToString(InpExternalNewsPollSeconds)+
      "|ExternalStaleSec="+IntegerToString(InpExternalNewsStaleSeconds)+
      "|ExternalTimeoutMsConfigured="+IntegerToString(InpExternalNewsTimeoutMs)+
      "|ExternalTimeoutMsEffective="+IntegerToString(LUMPRO_EffectiveNewsTimeoutMs())+
      "|DirectFastPollSec="+IntegerToString(InpDirectBreakingPollSeconds)+
      "|DirectOfficialPollSec="+IntegerToString(InpDirectOfficialPollSeconds)+
      "|DirectWatchTTL="+IntegerToString(InpDirectWatchTTLSeconds)+
      "|DirectMinHealthy="+IntegerToString(InpDirectMinHealthyProviders)+
      "|NewsCircuitFailThreshold="+IntegerToString(InpNewsCircuitFailureThreshold)+
      "|NewsBackoffBaseSec="+IntegerToString(InpNewsBackoffBaseSeconds)+
      "|NewsBackoffMaxSec="+IntegerToString(InpNewsBackoffMaxSeconds)+
      "|UseFED="+IntegerToString((int)InpNewsUseFedMonetary)+
      "|UseBLS="+IntegerToString((int)InpNewsUseBlsLatest)+
      "|UseBEA="+IntegerToString((int)InpNewsUseBeaReleases)+
      "|UseGDELT="+IntegerToString((int)InpNewsUseGdelt)+
      "|UseKitco="+IntegerToString((int)InpNewsUseKitco)+
      "|UseBenzinga="+IntegerToString((int)InpNewsUseBenzinga)+
      "|BenzingaConfigured="+IntegerToString((int)(StringLen(InpBenzingaApiKey)>0))+
      "|UseTradingEconomics="+IntegerToString((int)InpNewsUseTradingEconomics)+
      "|TradingEconomicsConfigured="+IntegerToString((int)(StringLen(InpTradingEconomicsApiKey)>0))+
      "|UseFXStreet="+IntegerToString((int)InpNewsUseFxStreet)+
      "|FXStreetConfigured="+IntegerToString((int)(StringLen(InpFxStreetClientKey)>0))+
      "|FXStreetItem="+LUMPRO_CsvEscape(InpFxStreetItem)+
      "|ReplayFile="+LUMPRO_CsvEscape(InpHistoricalNewsReplayFile)+
      "|TelemetryRequired="+IntegerToString((int)InpTelemetryRequiredForTrading)+
      "|TelemetryMaxMB="+IntegerToString(InpTelemetryMaxFileMB)+
      "|PerformanceMode="+IntegerToString((int)InpPerformanceMode)+
      "|PerformanceSummarySec="+IntegerToString(InpPerformanceSummarySeconds);
  }

void LUMPRO_WriteRunConfig()
  {
   string riskProfile="STANDARD";
   if(!InpLossManagementEnabled && !InpEmergencyProtectionEnabled &&
      !InpRecoveryExposureCapEnabled && InpMaxBasketVolume<=0.0 && InpMinMarginLevelPct<=0.0)
      riskProfile="USER_HIGH_RISK_NO_INTERNAL_LOSS_EXIT";

   string header="EffectiveInputs;StrategyMode;RiskProfile;RecoveryEnabled;RecoveryExposureCapEnabled;RecoveryExposureCapMode;RecoveryExposureCapMoney;RecoveryExposureCapPercent;MaxRecoveryLevels;MaxBasketVolume;LossManagementEnabled;LossMode;DailyLossEnabled;DailyLossAuthorityActive;DailyLossPolicy;EmergencyProtectionEnabled;EmergencyMode;EmergencyThreshold;EmergencyMarginThreshold;ProfitManagementMode;ProfitUnit;PreTargetProtectionEnabled;PreTargetActivationSingle;PreTargetActivationBasket;PreTargetDistanceSingle;PreTargetDistanceBasket;TargetSingleMoney;TargetBasketMoney;RunnerDistanceSingle;RunnerDistanceBasket;TrailStepSingle;TrailStepBasket;MinLock;MarginSafetyMode;NewsMode;NewsSourceMode;CalendarFilter;NewsBlocksNewBasket;NewsBlocksRecovery;CalendarBefore;CalendarAfter;CalendarLookahead;DailyProfitTarget;SessionMode;DashboardSchema;AccountMode;Leverage;TelemetrySchema";
   string line=LUMPRO_CsvEscape(LUMPRO_EffectiveInputsSnapshot())+";EMA200_LIQUIDITY_FLOW_SCORE;"+riskProfile+";"+
               IntegerToString((int)(InpMaxRecoveryLevels>0))+";"+IntegerToString((int)InpRecoveryExposureCapEnabled)+";"+
               IntegerToString((int)InpRecoveryExposureCapMode)+";"+CsvNum(InpRecoveryExposureCapMoney,2)+";"+CsvNum(InpRecoveryExposureCapPercent,2)+";"+
               IntegerToString(InpMaxRecoveryLevels)+";"+CsvNum(InpMaxBasketVolume,4)+";"+
               IntegerToString((int)InpLossManagementEnabled)+";"+IntegerToString((int)InpBasketStopMode)+";"+
               IntegerToString((int)InpDailyLossEnabled)+";"+IntegerToString((int)DailyLossAuthorityActive())+";"+IntegerToString((int)InpDailyLossPolicy)+";"+
               IntegerToString((int)InpEmergencyProtectionEnabled)+";"+IntegerToString((int)InpEmergencyMode)+";"+
               CsvNum(InpEmergencyAccountLossPct,2)+";"+CsvNum(InpEmergencyMarginLevelPct,2)+";"+
               LUMPRO_ProfitModeText()+";"+(InpTrailUnit==TRAIL_UNIT_MONEY?"MONEY":"POINTS")+";"+
               IntegerToString((int)InpPreTargetProtectionEnabled)+";"+CsvNum(InpPreTargetActivationSingleMoney,2)+";"+
               CsvNum(InpPreTargetActivationBasketMoney,2)+";"+CsvNum(InpPreTargetDistanceSingleMoney,2)+";"+CsvNum(InpPreTargetDistanceBasketMoney,2)+";"+
               CsvNum(InpSingleProfitTargetMoney,2)+";"+CsvNum(InpBasketProfitTargetMoney,2)+";"+
               CsvNum(InpTrailDistanceMoney,2)+";"+CsvNum(InpBasketTrailDistanceMoney,2)+";"+
               CsvNum(InpTrailStepMoney,2)+";"+CsvNum(InpBasketTrailStepMoney,2)+";"+CsvNum(InpMinLockMoney,2)+";"+
               (InpMinMarginLevelPct>0.0?"PROJECTED_FREE_MARGIN+MARGIN_LEVEL+ORDERCHECK":"AUTO_BROKER:PROJECTED_FREE_MARGIN+ORDERCHECK")+";"+
               IntegerToString((int)InpExternalNewsMode)+";"+IntegerToString((int)InpExternalNewsSourceMode)+";"+
               IntegerToString((int)InpUseNewsFilter)+";"+IntegerToString((int)InpNewsBlocksNewBasket)+";"+IntegerToString((int)InpNewsBlocksRecovery)+";"+
               IntegerToString(InpMinutesBeforeNews)+";"+IntegerToString(InpMinutesAfterNews)+";"+IntegerToString(InpCalendarLookaheadHours)+";"+
               CsvNum(InpDailyProfitTarget,2)+";"+IntegerToString((int)InpUseSessionFilter)+";EA_DASHBOARD_STANDARD_V1;"+
               LUMPRO_CsvEscape(EnumToString((ENUM_ACCOUNT_MARGIN_MODE)AccountInfoInteger(ACCOUNT_MARGIN_MODE)))+";"+
               StringFormat("%I64d",AccountInfoInteger(ACCOUNT_LEVERAGE))+";"+LUMPRO_SCHEMA_VERSION;
   LUMPRO_TelemetryWriteRaw("RUN_CONFIG",header,line,true);
  }

void LUMPRO_WriteSignalFunnel(const SignalContext &sig,bool hasSignal,string finalDecision,string primaryReason)
  {
   bool liqValid=false,flowValid=false,trendValid=false,domValid=false;
   if(sig.direction>0)
     {
      liqValid=(sig.liquidityScore>=InpMinEntryLiquidityScore);
      flowValid=(sig.buyFlowScore>=InpMinFlowScore);
      trendValid=IsTrendAllowed(1);
      domValid=(sig.buyFlowScore>=sig.sellFlowScore+InpFlowDominance);
     }
   else if(sig.direction<0)
     {
      liqValid=(sig.liquidityScore>=InpMinEntryLiquidityScore);
      flowValid=(sig.sellFlowScore>=InpMinFlowScore);
      trendValid=IsTrendAllowed(-1);
      domValid=(sig.sellFlowScore>=sig.buyFlowScore+InpFlowDominance);
     }

   string extReason="";
   bool extAllowed=(!CfgNewsBlocksNewBasket() || sig.direction==0 ? true : LUMPRO_ExternalNewsAllowsDirection(sig.direction,extReason));
   string nn="",nc=""; datetime nt=0;
   ENUM_NEWS_STATE ns=GetNewsState(nn,nc,nt);
   bool nativeAllowed=(!CfgNewsBlocksNewBasket() || ns==NEWS_CLEAR);

   string sessionReason="";
   bool sessionAllowed=(IsSessionWindowAllowed(sessionReason) && IsMarketWindowAllowed(sessionReason));

   double sp=0.0,spPct=0.0;
   bool spreadAllowed=(sig.atr>0.0 ? IsSpreadAllowed(sig.atr,sp,spPct) : false);

   string telemReason="";
   bool riskAllowed=(!(DailyLossAuthorityActive() && gDailyRiskLock) && LUMPRO_TelemetryTradeAllowed(telemReason));

   string header=
      "CandidateDirection;HasStrategySignal;LiquidityValid;FlowValid;TrendValid;DominanceValid;CombinedScore;"
      "NativeNewsAllowed;ExternalNewsState;ExternalNewsAllowed;SpreadAllowed;SessionAllowed;RiskAllowed;"
      "FinalDecision;PrimaryBlockReason;SecondaryBlockFlags";
   string secondary="";
   if(!nativeAllowed) secondary+="NATIVE_NEWS|";
   if(!extAllowed) secondary+="EXTERNAL_NEWS|";
   if(!spreadAllowed) secondary+="SPREAD|";
   if(!sessionAllowed) secondary+="SESSION|";
   if(!riskAllowed) secondary+="RISK|";

   string line=
      (sig.direction>0?"BUY":(sig.direction<0?"SELL":"NONE"))+";"+
      IntegerToString((int)hasSignal)+";"+
      IntegerToString((int)liqValid)+";"+
      IntegerToString((int)flowValid)+";"+
      IntegerToString((int)trendValid)+";"+
      IntegerToString((int)domValid)+";"+
      CsvNum(sig.combinedScore,2)+";"+
      IntegerToString((int)nativeAllowed)+";"+
      LUMPRO_ExternalNewsStateText(gExternalNews.state)+";"+
      IntegerToString((int)extAllowed)+";"+
      IntegerToString((int)spreadAllowed)+";"+
      IntegerToString((int)sessionAllowed)+";"+
      IntegerToString((int)riskAllowed)+";"+
      LUMPRO_CsvEscape(finalDecision)+";"+
      LUMPRO_CsvEscape(primaryReason)+";"+
      LUMPRO_CsvEscape(secondary);

   LUMPRO_TelemetryWriteRaw("SIGNAL_FUNNEL",header,line,false);
  }

void LUMPRO_WriteSignalFunnelSnapshot(int direction,string finalDecision,string primaryReason)
  {
   SignalContext s;
   ResetSignal(s);
   s.direction=direction;
   s.signalBar=gSnap.bar;
   s.activationBar=iTime(_Symbol,PERIOD_M1,0);
   s.atr=gSnap.atr;
   s.spread=gSnap.spreadPts;
   s.buyFlowScore=gSnap.flowBuy;
   s.sellFlowScore=gSnap.flowSell;
   if(direction>0)
     {
      s.liquidityType=gSnap.liqBuyType;
      s.liquidityScore=gSnap.liqBuyScore;
      s.liquidityLevel=gSnap.liqBuyLevel;
      s.combinedScore=gSnap.combBuy;
     }
   else
     {
      s.liquidityType=gSnap.liqSellType;
      s.liquidityScore=gSnap.liqSellScore;
      s.liquidityLevel=gSnap.liqSellLevel;
      s.combinedScore=gSnap.combSell;
     }
   LUMPRO_WriteSignalFunnel(s,false,finalDecision,primaryReason);
  }


void LUMPRO_WriteBasketState(string trigger)
  {
   if(!gBasket.active && !gContract.active) return;
   string header=
      "Trigger;Direction;Level;TotalVolume;WeightedAverage;WorstEntry;CurrentPnL;MAE;MFE;PeakProfit;"
      "ThesisState;RecoveryState;NativeNewsState;ExternalNewsState;StopState;TrailingState;AgeSec";
   datetime start=(gContract.active?gContract.basketStart:gBasket.basketStart);
   string line=
      LUMPRO_CsvEscape(trigger)+";"+
      (gBasket.direction==POSITION_TYPE_BUY?"BUY":"SELL")+";"+
      IntegerToString(gBasket.recoveryLevel)+";"+
      CsvNum(gBasket.totalVolume,4)+";"+
      CsvNum(gBasket.averagePrice,_Digits)+";"+
      CsvNum(gBasket.worstEntry,_Digits)+";"+
      CsvNum(gBasket.basketProfit,2)+";"+
      CsvNum(gBasket.maxAdverseExcursion,2)+";"+
      CsvNum(gBasket.maxFavorableExcursion,2)+";"+
      CsvNum(gContract.active?gContract.peakProfit:0.0,2)+";"+
      (gContract.active?RecoveryThesisToString(gContract.thesisState):"N/A")+";"+
      RecoveryPermissionText()+";"+
      NewsStateText()+";"+
      LUMPRO_ExternalNewsStateText(gExternalNews.state)+";"+
      BasketStopPanelText()+";"+
      ProfitRunnerPanelText()+";"+
      IntegerToString(start>0?(int)(TimeCurrent()-start):0);
   LUMPRO_TelemetryWriteRaw("BASKET_STATE",header,line,false);
  }

void LUMPRO_WriteRecoveryDecision(string decision,string primaryReason,string secondaryFlags,int requestedLevel,double requestedLot,double requiredDistance)
  {
   if(!gBasket.active) return;

   double ask=SymbolInfoDouble(_Symbol,SYMBOL_ASK);
   double bid=SymbolInfoDouble(_Symbol,SYMBOL_BID);
   double px=(gBasket.direction==POSITION_TYPE_BUY?ask:bid);
   double point=SymbolInfoDouble(_Symbol,SYMBOL_POINT);
   double adverse=0.0;
   if(point>0.0 && gBasket.worstEntry>0.0)
      adverse=(gBasket.direction==POSITION_TYPE_BUY ?
               (gBasket.worstEntry-px)/point :
               (px-gBasket.worstEntry)/point);

   double nextLot=requestedLot;
   if(nextLot<=0.0)
     {
      double base=(gBasket.lastExecutedLot>0.0?gBasket.lastExecutedLot:InpInitialLot);
      nextLot=NormalizeVolume(base*CfgMultiplier());
     }

   string shockReason="";
   bool shock=IsRecoveryShockBlocked(gSnap.atr,shockReason);
   double currentMargin=AccountInfoDouble(ACCOUNT_MARGIN);
   double currentFree=AccountInfoDouble(ACCOUNT_MARGIN_FREE);
   double currentML=AccountInfoDouble(ACCOUNT_MARGIN_LEVEL);
   double spreadPts=gSnap.spreadPts;
   if(spreadPts<=0.0 && point>0.0 && ask>0.0 && bid>0.0) spreadPts=(ask-bid)/point;

   double effectiveGridPts=(point>0.0?requiredDistance/point:0.0);
   double configuredGridPts=(double)CfgGridDistancePoints();
   bool gridClampApplied=false;
   if(CfgGridMode()==RECOVERY_GRID_ATR && point>0.0 && gSnap.atr>0.0)
     {
      double rawAtrPts=(gSnap.atr/point)*CfgGridATRMultiplier();
      gridClampApplied=(MathAbs(rawAtrPts-effectiveGridPts)>0.01);
     }

   string header=
      "RecoveryLevelRequested;CurrentLevel;RecoveryRuntimeState;CurrentPrice;WorstEntry;GridMode;ConfiguredGrid;EffectiveGrid;GridClampApplied;DistanceReachedPoints;"
      "NextVolume;SpreadPoints;SpreadLimitATRPercent;NativeNewsState;ExternalNewsState;ThesisState;ShockState;"
      "CurrentMargin;CurrentFreeMargin;IncrementalMargin;ProjectedFreeMargin;CurrentMarginLevel;ProjectedMarginLevel;ConfiguredMinMarginLevel;"
      "ExposureCapEnabled;MaxBasketVolume;OrderCheckBool;OrderCheckRetcode;OrderCheckComment;OrderSendCalled;TradeRetcode;"
      "GridReferencePrice;GridThresholdPrice;GridTriggerPrice;GridTriggerDistancePoints;GridTriggerTime;PreflightPrice;FinalRevalidationPrice;GridDistanceAtRequestPoints;RequestedPrice;FillPrice;SlippagePoints;SlippageMoney;"
      "Decision;FinalRecoveryDecision;PrimaryBlockReason;SecondaryBlockFlags";

   string line=
      IntegerToString(requestedLevel)+";"+
      IntegerToString(gBasket.recoveryLevel)+";"+
      LUMPRO_RecoveryRuntimeStateText(gRecoveryRuntimeState)+";"+
      CsvNum(px,_Digits)+";"+
      CsvNum(gBasket.worstEntry,_Digits)+";"+
      (CfgGridMode()==RECOVERY_GRID_FIXED?"FIXED":"ATR")+";"+
      CsvNum(configuredGridPts,1)+";"+
      CsvNum(effectiveGridPts,1)+";"+
      IntegerToString((int)gridClampApplied)+";"+
      CsvNum(adverse,1)+";"+
      CsvNum(nextLot,4)+";"+
      CsvNum(spreadPts,1)+";"+
      CsvNum(InpMaxSpreadATRPercent,2)+";"+
      NewsStateText()+";"+
      LUMPRO_ExternalNewsStateText(gExternalNews.state)+";"+
      (gContract.active?RecoveryThesisToString(gContract.thesisState):"N/A")+";"+
      (shock?"SHOCK":"CLEAR")+";"+
      CsvNum(currentMargin,2)+";"+
      CsvNum(currentFree,2)+";"+
      CsvNum(gIncrementalMargin,2)+";"+
      CsvNum(gProjectedFreeMargin,2)+";"+
      CsvNum(currentML,2)+";"+
      CsvNum(gProjectedMarginLevel,2)+";"+
      CsvNum(CfgMinMarginLevelPct(),2)+";"+
      IntegerToString((int)CfgRecoveryExposureCapEnabled())+";"+
      CsvNum(CfgMaxBasketVolume(),4)+";"+
      IntegerToString((int)gLastOrderCheckBool)+";"+
      IntegerToString((int)gLastOrderCheckRetcode)+";"+
      LUMPRO_CsvEscape(gLastOrderCheckComment)+";"+
      IntegerToString((int)gRecoveryOrderSendCalled)+";"+
      IntegerToString((int)gRecoveryTradeRetcode)+";"+
      CsvNum(gRecoveryDecisionReferenceWorstEntry,_Digits)+";"+
      CsvNum(gRecoveryDecisionGridThresholdPrice,_Digits)+";"+
      CsvNum(gRecoveryDecisionGridTriggerPrice,_Digits)+";"+
      CsvNum((point>0.0 && gRecoveryDecisionReferenceWorstEntry>0.0 && gRecoveryDecisionGridTriggerPrice>0.0 ?
              (gRecoveryDecisionDirection>0 ? (gRecoveryDecisionReferenceWorstEntry-gRecoveryDecisionGridTriggerPrice) :
                                              (gRecoveryDecisionGridTriggerPrice-gRecoveryDecisionReferenceWorstEntry))/point : 0.0),1)+";"+
      (gRecoveryDecisionGridTriggerTime>0?TimeToString(gRecoveryDecisionGridTriggerTime,TIME_DATE|TIME_SECONDS):"")+";"+
      CsvNum(gRecoveryDecisionPreflightPrice,_Digits)+";"+
      CsvNum(gRecoveryDecisionFinalRevalidationPrice,_Digits)+";"+
      CsvNum((point>0.0 && gRecoveryDecisionReferenceWorstEntry>0.0 && gRecoveryDecisionFinalRevalidationPrice>0.0 ?
              (gRecoveryDecisionDirection>0 ? (gRecoveryDecisionReferenceWorstEntry-gRecoveryDecisionFinalRevalidationPrice) :
                                              (gRecoveryDecisionFinalRevalidationPrice-gRecoveryDecisionReferenceWorstEntry))/point : 0.0),1)+";"+
      CsvNum(gRecoveryDecisionRequestedPrice,_Digits)+";"+
      CsvNum(gRecoveryDecisionFillPrice,_Digits)+";"+
      CsvNum(gRecoveryDecisionSlippagePoints,1)+";"+
      CsvNum(gRecoveryDecisionSlippageMoney,2)+";"+
      LUMPRO_CsvEscape(decision)+";"+
      LUMPRO_CsvEscape(LUMPRO_RecoveryRuntimeStateText(gRecoveryRuntimeState))+";"+
      LUMPRO_CsvEscape(primaryReason)+";"+
      LUMPRO_CsvEscape(secondaryFlags);

   LUMPRO_TelemetryWriteRaw("RECOVERY_DECISIONS",header,line,true);
  }

void LUMPRO_WriteDirectProviderDiagnostic(int providerId,string trigger,string detail,datetime nowUtc)
  {
   if(providerId<0 || providerId>=DIRECT_NEWS_PROVIDER_COUNT) return;

   string header=
      "Trigger;EventClusterID;FirstSeenUTC;PublishedUTC;ReceivedUTC;LastUpdateUTC;SourceClass;SourcesCount;"
      "AffectedCurrencies;AffectedAssets;Category;Severity;Confidence;DirectionalHypothesis;ImpactTTL;"
      "NativeCalendarMatch;ExternalEvent;NewsStateBefore;NewsStateAfter;PotentialDirection;MarketConfirmation;"
      "StrategyConfirmation;BlockL0;BlockRecovery;Reason;ProviderState;HeartbeatUTC;DataAgeSeconds;NewsParity;"
      "ExternalNewsProtection";

   string oldEventID=gCurrentEventID;
   string provider=LUMPRO_DirectProviderName(providerId);
   gCurrentEventID="PROVIDER_"+provider+"_"+StringFormat("%I64d",(long)nowUtc);

   int age=0;
   if(gDirectNews[providerId].lastSuccessfulUpdateUTC>0)
      age=(int)MathMax(0.0,(double)(nowUtc-gDirectNews[providerId].lastSuccessfulUpdateUTC));

   string stateText=LUMPRO_ExternalNewsStateText(gExternalNews.state);
   string providerState=provider+"|"+LUMPRO_DirectProviderStatusShort(providerId,nowUtc)+
                        "|HTTP="+IntegerToString(gDirectNews[providerId].lastHttpStatus);

   string line=
      LUMPRO_CsvEscape(trigger)+";;"+
      StringFormat("%I64d",(long)nowUtc)+";"+
      StringFormat("%I64d",(long)gDirectNews[providerId].lastPublishedUTC)+";"+
      StringFormat("%I64d",(long)nowUtc)+";"+
      StringFormat("%I64d",(long)nowUtc)+";"+
      "PROVIDER_DIAGNOSTIC;1;;;DIRECT_PROVIDER_HEALTH;0;0.0000;NONE;0;0;1;"+
      stateText+";"+stateText+";NONE;0;0;0;0;"+
      LUMPRO_CsvEscape(detail)+";"+
      LUMPRO_CsvEscape(providerState)+";"+
      StringFormat("%I64d",(long)gDirectNews[providerId].lastSuccessfulUpdateUTC)+";"+
      IntegerToString(age)+";"+
      gExternalNewsParity+";"+
      gExternalNewsProtection;

   LUMPRO_TelemetryWriteRaw("NEWS_INTELLIGENCE",header,line,true);
   gCurrentEventID=oldEventID;
  }

void LUMPRO_WriteNewsRequestTelemetry(const string provider,const string requestId,const datetime attemptUtc,const string endpointLogical,const bool transportCall,const int httpStatus,const int mt5Error,const long elapsedMs,const int consecutiveFailures,const string stateBefore,const string stateAfter,const datetime cooldownUntil,const datetime nextEligible,const int payloadBytes,const string parseResult,const int freshnessAfter)
  {
   string header="Provider;RequestID;AttemptTimestamp;EndpointLogical;TransportCall;HTTPStatus;MT5LastError;ElapsedMs;ConsecutiveFailures;ProviderStateBefore;ProviderStateAfter;CooldownUntil;NextEligibleRequest;PayloadBytes;ParseResult;FreshnessAfterRequest";
   string line=LUMPRO_CsvEscape(provider)+";"+
               LUMPRO_CsvEscape(requestId)+";"+
               TimeToString(attemptUtc,TIME_DATE|TIME_SECONDS)+";"+
               LUMPRO_CsvEscape(endpointLogical)+";"+
               (transportCall?"1":"0")+";"+
               IntegerToString(httpStatus)+";"+
               IntegerToString(mt5Error)+";"+
               StringFormat("%I64d",elapsedMs)+";"+
               IntegerToString(consecutiveFailures)+";"+
               LUMPRO_CsvEscape(stateBefore)+";"+
               LUMPRO_CsvEscape(stateAfter)+";"+
               (cooldownUntil>0?TimeToString(cooldownUntil,TIME_DATE|TIME_SECONDS):"")+";"+
               (nextEligible>0?TimeToString(nextEligible,TIME_DATE|TIME_SECONDS):"")+";"+
               IntegerToString(payloadBytes)+";"+
               LUMPRO_CsvEscape(parseResult)+";"+
               IntegerToString(freshnessAfter);
   LUMPRO_TelemetryWriteRaw("NEWS_REQUEST",header,line,false);
  }

void LUMPRO_WriteNewsIntelligence(string trigger)
  {
   gCurrentEventID=(gExternalNews.eventId!="" ? gExternalNews.eventId : LUMPRO_NewId("EVT",gEventCounter));

   string header=
      "Trigger;EventClusterID;FirstSeenUTC;PublishedUTC;ReceivedUTC;LastUpdateUTC;SourceClass;SourcesCount;"
      "AffectedCurrencies;AffectedAssets;Category;Severity;Confidence;DirectionalHypothesis;ImpactTTL;"
      "NativeCalendarMatch;ExternalEvent;NewsStateBefore;NewsStateAfter;PotentialDirection;MarketConfirmation;"
      "StrategyConfirmation;BlockL0;BlockRecovery;Reason;ProviderState;HeartbeatUTC;DataAgeSeconds;NewsParity;"
      "ExternalNewsProtection";

   string dirReason="";
   bool allowBuy=LUMPRO_ExternalNewsAllowsDirection(1,dirReason);
   string r2="";
   bool allowSell=LUMPRO_ExternalNewsAllowsDirection(-1,r2);
   bool blockL0=false;
   if(CfgNewsBlocksNewBasket())
      blockL0=(!allowBuy && !allowSell) ||
              (InpExternalNewsMode==EXTERNAL_NEWS_REQUIRED &&
               (gExternalNews.state==EXT_NEWS_UNAVAILABLE || gExternalNews.state==EXT_NEWS_STALE));

   bool blockRecovery=false;
   if(gBasket.active && CfgNewsBlocksRecovery())
     {
      int dir=(gBasket.direction==POSITION_TYPE_BUY?1:-1);
      string rr="";
      blockRecovery=!LUMPRO_ExternalNewsAllowsDirection(dir,rr);
     }

   string line=
      LUMPRO_CsvEscape(trigger)+";"+
      LUMPRO_CsvEscape(gExternalNews.eventClusterId)+";"+
      StringFormat("%I64d",(long)gExternalNews.firstSeenUTC)+";"+
      StringFormat("%I64d",(long)gExternalNews.publishedUTC)+";"+
      StringFormat("%I64d",(long)gExternalNews.receivedUTC)+";"+
      StringFormat("%I64d",(long)gExternalNews.lastUpdateUTC)+";"+
      LUMPRO_CsvEscape(gExternalNews.sourceClass)+";"+
      IntegerToString(gExternalNews.sourcesCount)+";"+
      LUMPRO_CsvEscape(gExternalNews.affectedCurrencies)+";"+
      LUMPRO_CsvEscape(gExternalNews.affectedAssets)+";"+
      LUMPRO_CsvEscape(gExternalNews.category)+";"+
      IntegerToString(gExternalNews.severity)+";"+
      CsvNum(gExternalNews.confidence,4)+";"+
      LUMPRO_CsvEscape(gExternalNews.directionalHypothesis)+";"+
      IntegerToString(gExternalNews.impactTTL)+";"+
      IntegerToString((int)gExternalNews.nativeCalendarMatch)+";1;"+
      LUMPRO_ExternalNewsStateText(gLastExternalNewsStateLogged)+";"+
      LUMPRO_ExternalNewsStateText(gExternalNews.state)+";"+
      LUMPRO_CsvEscape(gExternalNews.potentialDirection)+";"+
      IntegerToString((int)gExternalNews.marketConfirmation)+";"+
      IntegerToString((int)gExternalNews.strategyConfirmation)+";"+
      IntegerToString((int)blockL0)+";"+
      IntegerToString((int)blockRecovery)+";"+
      LUMPRO_CsvEscape(gExternalNews.reason)+";"+
      LUMPRO_CsvEscape(gExternalNews.providerState)+";"+
      StringFormat("%I64d",(long)gExternalNews.lastHeartbeatUTC)+";"+
      IntegerToString(gExternalNews.dataAgeSeconds)+";"+
      gExternalNewsParity+";"+
      gExternalNewsProtection;

   LUMPRO_TelemetryWriteRaw("NEWS_INTELLIGENCE",header,line,true);
   if(gBasket.active && gExternalNews.eventId!="" && gExternalNews.eventId!=gLastExternalEventLogged)
      gBasketNewsEvents++;
   gLastExternalNewsStateLogged=gExternalNews.state;
   gLastExternalEventLogged=gExternalNews.eventId;
  }

string LUMPRO_NativeNewsStateText(ENUM_NEWS_STATE state)
  {
   if(state==NEWS_BLOCKED) return "BLOCKED";
   if(state==NEWS_UNAVAILABLE) return "UNAVAILABLE";
   return "CLEAR";
  }

void LUMPRO_RecordNativeNewsIfChanged(string eventName,string currency,datetime eventTime,ENUM_NEWS_STATE state)
  {
   if(state==gLastNativeNewsStateLogged && eventTime==gLastNativeNewsEventLogged) return;

   string eventId=(eventTime>0 ? "NATIVE_"+currency+"_"+StringFormat("%I64d",(long)eventTime) : "NATIVE_STATE");
   gCurrentEventID=eventId;
   string header=
      "Trigger;EventClusterID;FirstSeenUTC;PublishedUTC;ReceivedUTC;LastUpdateUTC;SourceClass;SourcesCount;"
      "AffectedCurrencies;AffectedAssets;Category;Severity;Confidence;DirectionalHypothesis;ImpactTTL;"
      "NativeCalendarMatch;ExternalEvent;NewsStateBefore;NewsStateAfter;PotentialDirection;MarketConfirmation;"
      "StrategyConfirmation;BlockL0;BlockRecovery;Reason;ProviderState;HeartbeatUTC;DataAgeSeconds;NewsParity;"
      "ExternalNewsProtection";

   datetime utc=LUMPRO_NowUTC();
   bool block=(state==NEWS_BLOCKED || state==NEWS_UNAVAILABLE);
   string line=
      "NATIVE_CALENDAR;"+
      LUMPRO_CsvEscape(eventId)+";"+
      StringFormat("%I64d",(long)utc)+";"+
      StringFormat("%I64d",(long)eventTime)+";"+
      StringFormat("%I64d",(long)utc)+";"+
      StringFormat("%I64d",(long)utc)+";"+
      "OFFICIAL_NATIVE_CALENDAR;1;"+
      LUMPRO_CsvEscape(currency)+";"+LUMPRO_CsvEscape(_Symbol)+";ECONOMIC_CALENDAR;"+
      (state==NEWS_BLOCKED?"3":"0")+";1.0000;;0;1;0;"+
      LUMPRO_NativeNewsStateText(gLastNativeNewsStateLogged)+";"+
      LUMPRO_NativeNewsStateText(state)+";;0;0;"+
      IntegerToString((int)block)+";"+
      IntegerToString((int)(block && gBasket.active))+";"+
      LUMPRO_CsvEscape(eventName)+";NATIVE_CALENDAR;"+
      StringFormat("%I64d",(long)utc)+";0;NATIVE_CALENDAR;NATIVE_CALENDAR";

   LUMPRO_TelemetryWriteRaw("NEWS_INTELLIGENCE",header,line,true);
   if(gBasket.active && eventTime>0 && eventTime!=gLastNativeNewsEventLogged)
      gBasketNewsEvents++;
   gLastNativeNewsStateLogged=state;
   gLastNativeNewsEventLogged=eventTime;
  }


void LUMPRO_WriteRiskState(string trigger)
  {
   double budget=EffectiveBasketRiskBudgetMoney();
   double used=gBasket.basketFloatingLoss;
   double remaining=(budget>0.0 ? MathMax(0.0,budget-used) : 0.0);
   double stopRoom=0.0,grid=0.0;
   if(gBasket.active)
     {
      double nextLot=NormalizeVolume((gBasket.lastExecutedLot>0.0?gBasket.lastExecutedLot:InpInitialLot)*CfgMultiplier());
      HasStopRoomForNextLeg(gSnap.atr,nextLot,stopRoom,grid);
     }

   string header=
      "Trigger;Balance;Equity;OwnFloatingPnL;BasketPnL;TotalLot;ProjectedTotalLot;Margin;FreeMargin;"
      "MarginLevel;ProjectedMarginLevel;StopRoomPoints;BasketRiskUsed;RecoveryRiskRemaining;DailyRealized;"
      "DailyEffective;AccountSafetyState";
   string safety=((DailyLossAuthorityActive() && gDailyRiskLock)?"DAILY_RISK_LOCK":
                  (LUMPRO_PersistenceBlocksTrading()?"PERSISTENCE_MISMATCH":
                   (gCatastrophicProtectionFailed?"CATASTROPHIC_FAILED":"NORMAL")));
   string line=
      LUMPRO_CsvEscape(trigger)+";"+
      CsvNum(AccountInfoDouble(ACCOUNT_BALANCE),2)+";"+
      CsvNum(AccountInfoDouble(ACCOUNT_EQUITY),2)+";"+
      CsvNum(GetOwnFloatingPnL(),2)+";"+
      CsvNum(gBasket.basketProfit,2)+";"+
      CsvNum(gBasket.totalVolume,4)+";"+
      CsvNum(gProjectedExposure,4)+";"+
      CsvNum(AccountInfoDouble(ACCOUNT_MARGIN),2)+";"+
      CsvNum(AccountInfoDouble(ACCOUNT_MARGIN_FREE),2)+";"+
      CsvNum(AccountInfoDouble(ACCOUNT_MARGIN_LEVEL),2)+";"+
      CsvNum(gProjectedMarginLevel,2)+";"+
      CsvNum(stopRoom,1)+";"+
      CsvNum(used,2)+";"+
      CsvNum(remaining,2)+";"+
      CsvNum(gDayNet,2)+";"+
      CsvNum(gDailyEffectivePnL,2)+";"+
      safety;
   LUMPRO_TelemetryWriteRaw("RISK_STATE",header,line,false);
  }

void LUMPRO_WriteExecutionEx(string requestId,string intentId,string action,double requestedVolume,double requestedPrice,double requestedSL,double requestedTP,bool orderCheckBool,uint orderCheckRetcode,string orderCheckComment,bool orderSendBool,uint tradeRetcode,string tradeComment,double executedPrice,double executedVolume,ulong dealId,long positionId,double slippagePoints,double slippageMoney,string finalState,string executionStateBefore,string executionStateAfter,ulong serverOrderId,ulong immediateDealId,double immediatePrice,double immediateVolume,long immediatePositionId,ulong asyncDealId,long asyncPositionId,ulong reconciledDealId,long reconciledPositionId,double accumulatedFillVolume,string reconciliationMethod,string reconciliationResult,long reconciliationLatencyMs,int evidenceCount,string primaryFailureReason)
  {
   string header=
      "RequestID;IntentIDPayload;Action;RequestedVolume;RequestedPrice;RequestedSL;RequestedTP;OrderCheckBool;"
      "OrderCheckRetcode;OrderCheckComment;OrderSendBool;TradeRetcode;TradeComment;ExecutedPrice;ExecutedVolume;"
      "DealID;PositionID;SlippagePoints;SlippageMoney;FinalState;"
      "ExecutionStateBefore;ExecutionStateAfter;ServerOrderID;ImmediateDealID;ImmediatePrice;ImmediateVolume;ImmediatePositionID;"
      "AsyncDealID;AsyncPositionID;ReconciledDealID;ReconciledPositionID;AccumulatedFillVolume;"
      "ReconciliationMethod;ReconciliationResult;ReconciliationLatencyMs;EvidenceCount;PrimaryFailureReason;"
      "LocalProjectedMargin;LocalProjectedMarginLevel;EffectiveMinMarginLevelPct;MarginThresholdSource;"
      "BrokerCheckBalance;BrokerCheckEquity;BrokerCheckProfit;BrokerCheckMargin;BrokerCheckFreeMargin;BrokerCheckMarginLevel;ClientLastError;InternalReason";
   string line=
      LUMPRO_CsvEscape(requestId)+";"+
      LUMPRO_CsvEscape(intentId)+";"+
      LUMPRO_CsvEscape(action)+";"+
      CsvNum(requestedVolume,4)+";"+
      CsvNum(requestedPrice,_Digits)+";"+
      CsvNum(requestedSL,_Digits)+";"+
      CsvNum(requestedTP,_Digits)+";"+
      IntegerToString((int)orderCheckBool)+";"+
      IntegerToString((int)orderCheckRetcode)+";"+
      LUMPRO_CsvEscape(orderCheckComment)+";"+
      IntegerToString((int)orderSendBool)+";"+
      IntegerToString((int)tradeRetcode)+";"+
      LUMPRO_CsvEscape(tradeComment)+";"+
      CsvNum(executedPrice,_Digits)+";"+
      CsvNum(executedVolume,4)+";"+
      StringFormat("%I64u",dealId)+";"+
      StringFormat("%I64d",positionId)+";"+
      CsvNum(slippagePoints,2)+";"+
      CsvNum(slippageMoney,2)+";"+
      LUMPRO_CsvEscape(finalState)+";"+
      LUMPRO_CsvEscape(executionStateBefore)+";"+
      LUMPRO_CsvEscape(executionStateAfter)+";"+
      StringFormat("%I64u",serverOrderId)+";"+
      StringFormat("%I64u",immediateDealId)+";"+
      CsvNum(immediatePrice,_Digits)+";"+
      CsvNum(immediateVolume,4)+";"+
      StringFormat("%I64d",immediatePositionId)+";"+
      StringFormat("%I64u",asyncDealId)+";"+
      StringFormat("%I64d",asyncPositionId)+";"+
      StringFormat("%I64u",reconciledDealId)+";"+
      StringFormat("%I64d",reconciledPositionId)+";"+
      CsvNum(accumulatedFillVolume,4)+";"+
      LUMPRO_CsvEscape(reconciliationMethod)+";"+
      LUMPRO_CsvEscape(reconciliationResult)+";"+
      StringFormat("%I64d",reconciliationLatencyMs)+";"+
      IntegerToString(evidenceCount)+";"+
      LUMPRO_CsvEscape(primaryFailureReason)+";"+
      CsvNum(gLastLocalProjectedMargin,2)+";"+CsvNum(gLastLocalProjectedMarginLevel,2)+";"+CsvNum(gLastEffectiveMinMarginLevelPct,2)+";"+LUMPRO_CsvEscape(gLastMarginThresholdSource)+";"+
      CsvNum(gLastBrokerCheckBalance,2)+";"+CsvNum(gLastBrokerCheckEquity,2)+";"+CsvNum(gLastBrokerCheckProfit,2)+";"+CsvNum(gLastBrokerCheckMargin,2)+";"+
      CsvNum(gLastBrokerCheckFreeMargin,2)+";"+CsvNum(gLastBrokerCheckMarginLevel,2)+";"+IntegerToString(gLastOrderCheckClientError)+";"+LUMPRO_CsvEscape(gLastOrderCheckInternalReason);
   LUMPRO_TelemetryWriteRaw("EXECUTION",header,line,true);
  }

void LUMPRO_WriteExecution(string requestId,string intentId,string action,double requestedVolume,double requestedPrice,double requestedSL,double requestedTP,bool orderCheckBool,uint orderCheckRetcode,string orderCheckComment,bool orderSendBool,uint tradeRetcode,string tradeComment,double executedPrice,double executedVolume,ulong dealId,long positionId,double slippagePoints,double slippageMoney,string finalState)
  {
   LUMPRO_WriteExecutionEx(requestId,intentId,action,requestedVolume,requestedPrice,requestedSL,requestedTP,
                           orderCheckBool,orderCheckRetcode,orderCheckComment,orderSendBool,tradeRetcode,tradeComment,
                           executedPrice,executedVolume,dealId,positionId,slippagePoints,slippageMoney,finalState,
                           "","",0,0,0.0,0.0,0,0,0,0,0,0.0,"","",0,0,"");
  }

void LUMPRO_WritePositionManagement(string action,string scope,ulong ticket,double requestedSL,double requestedTP,uint retcode,string finalState,string detail)
  {
   string header=
      "Action;Scope;PositionTicket;RequestedSL;RequestedTP;ResultRetcode;PeakNetPnL;ProtectedPnL;"
      "EmergencyState;FinalState;Detail";
   string line=
      LUMPRO_CsvEscape(action)+";"+
      LUMPRO_CsvEscape(scope)+";"+
      StringFormat("%I64u",ticket)+";"+
      CsvNum(requestedSL,_Digits)+";"+
      CsvNum(requestedTP,_Digits)+";"+
      IntegerToString((int)retcode)+";"+
      CsvNum(gPeakNetMoney,2)+";"+
      CsvNum(gMoneyFloor,2)+";"+
      (gEmergencyExitPending?"PENDING":"NORMAL")+";"+
      LUMPRO_CsvEscape(finalState)+";"+
      LUMPRO_CsvEscape(detail);
   LUMPRO_TelemetryWriteRaw("POSITION_MANAGEMENT",header,line,true);
  }

bool LUMPRO_IsBasketPositionId(long positionId)
  {
   if(positionId==0) return false;
   for(int i=0;i<gLegCount;i++)
      if(gLegs[i].positionId==positionId) return true;
   return false;
  }

void LUMPRO_BasketCosts(double &commission,double &swap)
  {
   commission=0.0;
   swap=0.0;
   datetime from=(gContract.active?gContract.basketStart:gBasket.basketStart);
   if(from<=0) return;
   datetime to=TimeCurrent();
   if(!HistorySelect(from,to)) return;
   int total=HistoryDealsTotal();
   for(int i=0;i<total;i++)
     {
      ulong deal=HistoryDealGetTicket(i);
      if(deal==0) continue;
      if(HistoryDealGetString(deal,DEAL_SYMBOL)!=_Symbol) continue;
      if((ulong)HistoryDealGetInteger(deal,DEAL_MAGIC)!=InpMagicNumber) continue;
      long pid=(long)HistoryDealGetInteger(deal,DEAL_POSITION_ID);
      if(gLegCount>0 && !LUMPRO_IsBasketPositionId(pid)) continue;
      ENUM_DEAL_TYPE dt=(ENUM_DEAL_TYPE)HistoryDealGetInteger(deal,DEAL_TYPE);
      if(dt!=DEAL_TYPE_BUY && dt!=DEAL_TYPE_SELL) continue;
      commission+=HistoryDealGetDouble(deal,DEAL_COMMISSION);
      swap+=HistoryDealGetDouble(deal,DEAL_SWAP);
     }
  }

void LUMPRO_ResetBasketResearchMetrics()
  {
   gBasketNewsEvents=0;
   gBasketNewsBlocks=0;
   gBasketThesisBlocks=0;
   gBasketRiskBlocks=0;
   for(int i=0;i<LUMPRO_MAX_LEGS;i++)
     {
      gStageMAE[i]=0.0;
      gStageMFE[i]=0.0;
     }
  }

void LUMPRO_UpdateStageExcursions()
  {
   if(!gBasket.active) return;
   int stage=gBasket.recoveryLevel;
   if(stage<0) stage=0;
   if(stage>=LUMPRO_MAX_LEGS) stage=LUMPRO_MAX_LEGS-1;
   if(gBasket.basketProfit<0.0)
     {
      double adverse=-gBasket.basketProfit;
      if(adverse>gStageMAE[stage]) gStageMAE[stage]=adverse;
     }
   else if(gBasket.basketProfit>0.0)
     {
      if(gBasket.basketProfit>gStageMFE[stage]) gStageMFE[stage]=gBasket.basketProfit;
     }
  }

void LUMPRO_WriteBasketSummary(string reason,double realized,long durationSec,int prevPositions)
  {
   // RC11: summary economico por ciclo. Zero nunca representa reconciliacao pendente.
   double totalExecuted=RecordedLegTotalVolume();
   int legs=MathMax(gLegCount,prevPositions);
   double l0Volume=0.0,recoveryVolume=0.0; int maxLevel=0;
   for(int i=0;i<gLegCount;i++)
     {
      if(gLegs[i].level<=0) l0Volume+=gLegs[i].volume; else recoveryVolume+=gLegs[i].volume;
      maxLevel=MathMax(maxLevel,gLegs[i].level);
     }
   if(gContract.active)
     {
      totalExecuted=MathMax(totalExecuted,gContract.totalExecutedVolume);
      l0Volume=MathMax(l0Volume,gContract.l0ExecutedVolume);
      recoveryVolume=MathMax(recoveryVolume,gContract.recoveryExecutedVolume);
      maxLevel=MathMax(maxLevel,gContract.maxRecoveryReached);
      legs=MathMax(legs,(int)(l0Volume>0.0?1:0)+maxLevel);
     }

   double economicRealized=gEconomicLedger.realizedProfit+gEconomicLedger.realizedCommission+
                           gEconomicLedger.realizedFees+gEconomicLedger.realizedSwap;
   double economicOpen=gEconomicLedger.openProjectedProfit+gEconomicLedger.openProjectedSwap;
   double economicCosts=gEconomicLedger.openProjectedCosts;
   double peak=MathMax(gEconomicLedger.economicPeakNet,MathMax(gPeakNetMoney,gContract.peakNetMoney));
   double target=(gEconomicLedger.targetMoney>0.0?gEconomicLedger.targetMoney:LUMPRO_ProfitTargetMoney(LUMPRO_IsBasketLifecycle()));
   double maxFloor=MathMax(gMaxTrailFloor,gContract.maxTrailFloor);
   double summaryMAE=gBasket.maxAdverseExcursion;
   double summaryMFE=gBasket.maxFavorableExcursion;
   for(int sm=0;sm<LUMPRO_MAX_LEGS;sm++)
     {
      summaryMAE=MathMax(summaryMAE,gStageMAE[sm]);
      summaryMFE=MathMax(summaryMFE,gStageMFE[sm]);
     }
   bool runner=(gProfitTargetReached && (gMoneyTrailActive || gContract.moneyTrailActive));
   string finalNet=(gEconomicLedger.finalNetStatus==FINAL_NET_CONFIRMED?CsvNum(gEconomicLedger.finalEconomicNet,2):"");
   string direction=(gContract.active?(gContract.initialDirection==POSITION_TYPE_BUY?"BUY":"SELL"):(gBasket.direction==POSITION_TYPE_BUY?"BUY":"SELL"));
   string exitAuthority=(gBasketExitAuthority!=""?gBasketExitAuthority:LUMPRO_ExitAuthorityForReason(reason));
   string exitReason=(gBasketExitReason!=""?gBasketExitReason:reason);

   string header="BasketID;OpenTime;CloseTime;Direction;LegCount;L0Volume;RecoveryVolume;TotalVolume;EconomicRealized;EconomicOpenProjected;EconomicCosts;EconomicPeakNet;TargetMoney;TargetReached;TargetReachedTime;MaxProfitFloor;RunnerActivated;MAE;MFE;FinalNetStatus;FinalEconomicNet;ExitAuthority;ExitReason;MaxRecoveryLevel;NewsEventsEncountered;RecoveriesBlockedByNews;RecoveriesBlockedByThesis;RecoveriesBlockedByRisk;BasketConfigHash;BasketRunID;MAE_L0;MFE_L0;MAE_AFTER_L1;MFE_AFTER_L1;MAE_AFTER_L2;MFE_AFTER_L2;MAE_AFTER_L3;MFE_AFTER_L3;MAE_AFTER_L4;MFE_AFTER_L4;MAE_AFTER_L5;MFE_AFTER_L5;MAE_AFTER_L6;MFE_AFTER_L6";
   string line=StringFormat("%I64u",gContract.active?gContract.basketId:gBasket.basketId)+";"+
               TimeToString(gContract.active?gContract.basketStart:gBasket.basketStart,TIME_DATE|TIME_SECONDS)+";"+
               TimeToString(TimeCurrent(),TIME_DATE|TIME_SECONDS)+";"+direction+";"+
               IntegerToString(legs)+";"+CsvNum(l0Volume,4)+";"+CsvNum(recoveryVolume,4)+";"+CsvNum(totalExecuted,4)+";"+
               CsvNum(economicRealized,2)+";"+CsvNum(economicOpen,2)+";"+CsvNum(economicCosts,2)+";"+CsvNum(peak,2)+";"+
               CsvNum(target,2)+";"+(gProfitTargetReached?"1":"0")+";"+
               (gProfitTargetReachedTime>0?TimeToString(gProfitTargetReachedTime,TIME_DATE|TIME_SECONDS):"")+";"+
               CsvNum(maxFloor,2)+";"+IntegerToString((int)runner)+";"+
               CsvNum(summaryMAE,2)+";"+CsvNum(summaryMFE,2)+";"+
               LUMPRO_FinalNetStatusText()+";"+finalNet+";"+LUMPRO_CsvEscape(exitAuthority)+";"+LUMPRO_CsvEscape(exitReason)+";"+
               IntegerToString(maxLevel)+";"+IntegerToString(gBasketNewsEvents)+";"+IntegerToString(gBasketNewsBlocks)+";"+
               IntegerToString(gBasketThesisBlocks)+";"+IntegerToString(gBasketRiskBlocks)+";"+
               (gContract.active?gContract.configHash:gCurrentConfigHash)+";"+gRunID+";"+
               CsvNum(gStageMAE[0],2)+";"+CsvNum(gStageMFE[0],2)+";"+CsvNum(gStageMAE[1],2)+";"+CsvNum(gStageMFE[1],2)+";"+
               CsvNum(gStageMAE[2],2)+";"+CsvNum(gStageMFE[2],2)+";"+CsvNum(gStageMAE[3],2)+";"+CsvNum(gStageMFE[3],2)+";"+
               CsvNum(gStageMAE[4],2)+";"+CsvNum(gStageMFE[4],2)+";"+CsvNum(gStageMAE[5],2)+";"+CsvNum(gStageMFE[5],2)+";"+
               CsvNum(gStageMAE[6],2)+";"+CsvNum(gStageMFE[6],2);
   LUMPRO_TelemetryWriteRaw("BASKET_SUMMARY",header,line,true);
  }


//+------------------------------------------------------------------+
//| LUMERA PRO - Contrato congelado / persistencia / pos-condicoes    |
//+------------------------------------------------------------------+
void ResetContract(BasketContractSnapshot &c)
  {
   ZeroMemory(c);
   c.active=false;
   c.initialDirection=POSITION_TYPE_BUY;
   c.gridMode=RECOVERY_GRID_ATR;
   c.basketStopMode=BASKET_STOP_DISABLED;
   c.recoveryRiskCapMode=RECOVERY_RISK_CAP_MONEY;
   c.lossManagementEnabled=false;
   c.dailyLossEnabled=true;
   c.dailyLossPolicy=DAILY_LOSS_BLOCK_NEW_BASKETS;
   c.emergencyProtectionEnabled=true;
   c.emergencyMode=EMERGENCY_ACCOUNT_EQUITY;
   c.profitManagementMode=PROFIT_TARGET_TRAILING;
   c.preTargetProtectionEnabled=false;
   c.preTargetActivationSingleMoney=1.00;
   c.preTargetActivationBasketMoney=2.00;
   c.preTargetDistanceSingleMoney=0.75;
   c.preTargetDistanceBasketMoney=1.50;
   c.trailUnit=TRAIL_UNIT_MONEY;
   c.fillingMode=ORDER_FILLING_IOC;
   c.thesisState=RECOVERY_THESIS_VALID;
  }

uint Fnv1a32(const string s)
  {
   uint h=2166136261;
   int n=StringLen(s);
   for(int i=0;i<n;i++)
     {
      h^=(uint)StringGetCharacter(s,i);
      h*=16777619;
     }
   return h;
  }

string BuildCurrentConfigHash()
  {
   string s=LUMPRO_EffectiveInputsSnapshot();
   s+="|Deviation="+IntegerToString(InpDeviationPoints);
   s+="|BasketStopPercent="+CsvNum(InpBasketStopPercent,4);
   s+="|BasketStopMoney="+CsvNum(InpBasketStopMoney,4);
   s+="|BasketStopPoints="+IntegerToString(InpBasketStopPoints);
   s+="|MaxBasketVolume="+CsvNum(InpMaxBasketVolume,4);
   s+="|MaxSpreadATRPercent="+CsvNum(InpMaxSpreadATRPercent,4);
   s+="|MinStopRoomGrids="+CsvNum(InpMinStopRoomGrids,4);
   s+="|SessionFilter="+IntegerToString((int)InpUseSessionFilter);
   s+="|ForceClose="+IntegerToString((int)InpForceCloseBeforeSessionEnd);
   s+="|Schema="+LUMPRO_SCHEMA_VERSION;
   return StringFormat("%08X",Fnv1a32(s));
  }

string StateFileName()
  {
   string srv=AccountInfoString(ACCOUNT_SERVER);
   StringReplace(srv,"\\","_"); StringReplace(srv,"/","_"); StringReplace(srv,":","_"); StringReplace(srv," ","_");
   string sym=_Symbol; StringReplace(sym,"/","_"); StringReplace(sym,"\\","_");
   string ah=(gAccountHash!=""?gAccountHash:LUMPRO_AccountHash());
   return StringFormat("LUMPRO_STATE_%s_%s_%s_%I64u.dat",ah,srv,sym,InpMagicNumber);
  }

string SafeField(string s)
  { StringReplace(s,"|","_"); StringReplace(s,"\r","_"); StringReplace(s,"\n","_"); return s; }

void CaptureOpenLegs()
  {
   gLegCount=0;
   for(int i=0;i<LUMPRO_MAX_LEGS;i++) ZeroMemory(gLegs[i]);
   for(int i=0;i<PositionsTotal() && gLegCount<LUMPRO_MAX_LEGS;i++)
     {
      string sym=PositionGetSymbol(i);
      if(sym!=_Symbol) continue;
      if((ulong)PositionGetInteger(POSITION_MAGIC)!=InpMagicNumber) continue;
      BasketLegRecord r;
      ZeroMemory(r);
      r.ticket=(ulong)PositionGetInteger(POSITION_TICKET);
      r.positionId=(long)PositionGetInteger(POSITION_IDENTIFIER);
      r.dealTicket=0;
      r.direction=(ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE);
      r.volume=PositionGetDouble(POSITION_VOLUME);
      r.fillPrice=PositionGetDouble(POSITION_PRICE_OPEN);
      r.fillTime=(datetime)PositionGetInteger(POSITION_TIME);
      if(HistorySelect(r.fillTime-60,TimeCurrent()+60))
        {
         for(int d=HistoryDealsTotal()-1;d>=0;d--)
           {
            ulong dt=HistoryDealGetTicket(d); if(dt==0) continue;
            if((long)HistoryDealGetInteger(dt,DEAL_POSITION_ID)!=r.positionId) continue;
            if((ulong)HistoryDealGetInteger(dt,DEAL_MAGIC)!=InpMagicNumber) continue;
            ENUM_DEAL_ENTRY en=(ENUM_DEAL_ENTRY)HistoryDealGetInteger(dt,DEAL_ENTRY);
            if(en==DEAL_ENTRY_IN || en==DEAL_ENTRY_INOUT) { r.dealTicket=dt; break; }
           }
        }
      gLegs[gLegCount++]=r;
     }
   // Sequencia L0/L1/... e autoridade cronologica reconstruivel.
   for(int a=0;a<gLegCount-1;a++)
      for(int b=a+1;b<gLegCount;b++)
         if(gLegs[b].fillTime<gLegs[a].fillTime || (gLegs[b].fillTime==gLegs[a].fillTime && gLegs[b].positionId<gLegs[a].positionId))
           { BasketLegRecord tmp=gLegs[a]; gLegs[a]=gLegs[b]; gLegs[b]=tmp; }
   for(int i=0;i<gLegCount;i++) gLegs[i].level=i;
  }

bool PersistBasketState(string reason)
  {
   if(gContract.active) { gContract.profitTargetReached=gProfitTargetReached; gContract.targetReachedTime=gProfitTargetReachedTime; gContract.targetReachedNet=gProfitTargetReachedNet; gContract.realizedBasketPnL=gEconomicLedger.realizedProfit+gEconomicLedger.realizedCommission+gEconomicLedger.realizedFees+gEconomicLedger.realizedSwap; gContract.maxTrailFloor=gMaxTrailFloor; gContract.totalExecutedVolume=MathMax(gContract.totalExecutedVolume,RecordedLegTotalVolume()); gContract.maxRecoveryReached=MathMax(gContract.maxRecoveryReached,gBasket.recoveryLevel); if(gLegCount>0) { double l0=0.0,rv=0.0; for(int z=0;z<gLegCount;z++) { if(gLegs[z].level<=0)l0+=gLegs[z].volume; else rv+=gLegs[z].volume; } gContract.l0ExecutedVolume=MathMax(gContract.l0ExecutedVolume,l0); gContract.recoveryExecutedVolume=MathMax(gContract.recoveryExecutedVolume,rv); } }
   if(!gContract.active) return true;
   CaptureOpenLegs();
   gContract.recoveryLevel=gBasket.recoveryLevel;
   gContract.basketStart=gBasket.basketStart;
   gContract.lastRecovery=gBasket.lastRecovery;
   gContract.peakProfit=MathMax(gContract.peakProfit,gBasket.maxFavorableExcursion);
   gContract.singleTrailActive=gSingleDynamicTrailActive;
   gContract.basketTrailActive=gBasketDynamicTrailActive;
   gContract.peakNetMoney=gPeakNetMoney; gContract.moneyFloor=gMoneyFloor; gContract.lastCommittedMoneyPeak=gLastCommittedMoneyPeak; gContract.moneyTrailActive=gMoneyTrailActive;

   string payload="";
   payload+="CONTRACT|"+(gContract.active?"1":"0")+"|"+StringFormat("%I64u",gContract.basketId)+"|"+StringFormat("%I64d",gContract.accountLogin)+"|"+
            SafeField(gContract.server)+"|"+SafeField(gContract.symbol)+"|"+StringFormat("%I64u",gContract.magic)+"|"+SafeField(gContract.eaVersion)+"|"+gContract.configHash+"|"+
            IntegerToString((int)gContract.initialDirection)+"|"+DoubleToString(gContract.initialFillPrice,10)+"|"+StringFormat("%I64d",(long)gContract.initialFillTime)+"|"+
            IntegerToString((int)gContract.gridMode)+"|"+IntegerToString(gContract.gridDistancePoints)+"|"+DoubleToString(gContract.gridATRMultiplier,10)+"|"+
            IntegerToString(gContract.gridMinPoints)+"|"+IntegerToString(gContract.gridMaxPoints)+"|"+DoubleToString(gContract.multiplier,10)+"|"+IntegerToString(gContract.maxRecoveryLevels)+"|"+
            IntegerToString((int)gContract.basketStopMode)+"|"+DoubleToString(gContract.basketStopConfiguredValue,10)+"|"+DoubleToString(gContract.basketRiskBudgetMoney,10)+"|"+
            IntegerToString((int)gContract.recoveryRiskCapMode)+"|"+DoubleToString(gContract.recoveryRiskCapMoney,10)+"|"+DoubleToString(gContract.recoveryRiskCapPercent,10)+"|"+
            DoubleToString(gContract.maxBasketVolume,10)+"|"+DoubleToString(gContract.minStopRoomGrids,10)+"|"+DoubleToString(gContract.minMarginLevelPct,10)+"|"+DoubleToString(gContract.maxSpreadATRPercent,10)+"|"+(gContract.catastrophicRequired?"1":"0")+"|"+IntegerToString(gContract.initialTPPoints)+"|"+IntegerToString(gContract.basketTPPoints)+"|"+
            (gContract.useElasticTP?"1":"0")+"|"+IntegerToString((int)gContract.trailUnit)+"|"+(gContract.useDynamicTrailing?"1":"0")+"|"+IntegerToString(gContract.trailActivationPoints)+"|"+
            IntegerToString(gContract.trailingPoints)+"|"+IntegerToString(gContract.trailingStepPoints)+"|"+(gContract.useBasketDynamicTrailing?"1":"0")+"|"+IntegerToString(gContract.basketTrailActivationPoints)+"|"+
            IntegerToString(gContract.basketTrailingPoints)+"|"+IntegerToString(gContract.basketTrailingStepPoints)+"|"+IntegerToString(gContract.minLockPoints)+"|"+
            DoubleToString(gContract.trailActivationMoney,10)+"|"+DoubleToString(gContract.trailDistanceMoney,10)+"|"+DoubleToString(gContract.trailStepMoney,10)+"|"+
            DoubleToString(gContract.basketTrailActivationMoney,10)+"|"+DoubleToString(gContract.basketTrailDistanceMoney,10)+"|"+DoubleToString(gContract.basketTrailStepMoney,10)+"|"+
            DoubleToString(gContract.minLockMoney,10)+"|"+IntegerToString(gContract.trailMinDistancePoints)+"|"+IntegerToString(gContract.deviationPoints)+"|"+IntegerToString((int)gContract.fillingMode)+"|"+
            (gContract.useNewsFilter?"1":"0")+"|"+IntegerToString(gContract.minutesBeforeNews)+"|"+IntegerToString(gContract.minutesAfterNews)+"|"+IntegerToString((int)gContract.minNewsImportance)+"|"+
            (gContract.useSessionFilter?"1":"0")+"|"+IntegerToString(gContract.blockMinutesAfterOpen)+"|"+IntegerToString(gContract.blockMinutesBeforeClose)+"|"+(gContract.forceCloseBeforeSessionEnd?"1":"0")+"|"+
            IntegerToString(gContract.forceCloseMinutesBefore)+"|"+(gContract.useMarketWindowFilter?"1":"0")+"|"+SafeField(gContract.blackoutWindowsGMT)+"|"+(gContract.testerAllowNewsBypass?"1":"0")+"|"+DoubleToString(gContract.recoveryShockATRMultiplier,10)+"|"+DoubleToString(gContract.estimatedExitCostPerLotFallback,10)+"|"+
            (gContract.lossManagementEnabled?"1":"0")+"|"+(gContract.dailyLossEnabled?"1":"0")+"|"+IntegerToString((int)gContract.dailyLossPolicy)+"|"+
            (gContract.emergencyProtectionEnabled?"1":"0")+"|"+IntegerToString((int)gContract.emergencyMode)+"|"+DoubleToString(gContract.emergencyAccountLossPct,10)+"|"+DoubleToString(gContract.emergencyMarginLevelPct,10)+"|"+
            IntegerToString((int)gContract.profitManagementMode)+"|"+DoubleToString(gContract.singleProfitTargetMoney,10)+"|"+DoubleToString(gContract.basketProfitTargetMoney,10)+"|"+
            (gContract.preTargetProtectionEnabled?"1":"0")+"|"+DoubleToString(gContract.preTargetActivationSingleMoney,10)+"|"+DoubleToString(gContract.preTargetActivationBasketMoney,10)+"|"+
            DoubleToString(gContract.preTargetDistanceSingleMoney,10)+"|"+DoubleToString(gContract.preTargetDistanceBasketMoney,10)+"\n";
   payload+="RUNTIME|"+IntegerToString(gContract.recoveryLevel)+"|"+StringFormat("%I64d",(long)gContract.basketStart)+"|"+StringFormat("%I64d",(long)gContract.lastRecovery)+"|"+
            DoubleToString(gContract.peakProfit,10)+"|"+(gContract.singleTrailActive?"1":"0")+"|"+(gContract.basketTrailActive?"1":"0")+"|"+
            IntegerToString((int)gContract.thesisState)+"|"+IntegerToString(gContract.thesisConfirmCount)+"|"+DoubleToString(gContract.catastrophicStopPrice,10)+"|"+(gContract.catastrophicConfirmed?"1":"0")+"|"+
            DoubleToString(gContract.peakNetMoney,10)+"|"+DoubleToString(gContract.moneyFloor,10)+"|"+DoubleToString(gContract.lastCommittedMoneyPeak,10)+"|"+(gContract.moneyTrailActive?"1":"0")+"|"+
            DoubleToString(gBasket.maxAdverseExcursion,10)+"|"+DoubleToString(gBasket.maxFavorableExcursion,10)+"|"+
            (gContract.profitTargetReached?"1":"0")+"|"+DoubleToString(gContract.maxTrailFloor,10)+"|"+DoubleToString(gContract.totalExecutedVolume,10)+"|"+DoubleToString(gContract.l0ExecutedVolume,10)+"|"+DoubleToString(gContract.recoveryExecutedVolume,10)+"|"+IntegerToString(gContract.maxRecoveryReached)+"|"+
            StringFormat("%I64d",(long)gContract.targetReachedTime)+"|"+DoubleToString(gContract.targetReachedNet,10)+"|"+DoubleToString(gContract.realizedBasketPnL,10)+"|"+IntegerToString((int)gProfitLifecycleState)+"\n";
   payload+="SIGNAL|"+StringFormat("%I64d",(long)gLastSignal.signalBar)+"|"+StringFormat("%I64d",(long)gLastSignal.activationBar)+"|"+IntegerToString(gLastSignal.direction)+"|"+
            DoubleToString(gLastSignal.liquidityLevel,10)+"|"+DoubleToString(gLastSignal.liquidityScore,10)+"|"+DoubleToString(gLastSignal.buyFlowScore,10)+"|"+
            DoubleToString(gLastSignal.sellFlowScore,10)+"|"+DoubleToString(gLastSignal.combinedScore,10)+"|"+DoubleToString(gLastSignal.atr,10)+"|"+DoubleToString(gLastSignal.spread,10)+"|"+SafeField(gLastSignal.liquidityType)+"\n";
   payload+="RESEARCH|"+IntegerToString(gBasketNewsEvents)+"|"+IntegerToString(gBasketNewsBlocks)+"|"+IntegerToString(gBasketThesisBlocks)+"|"+IntegerToString(gBasketRiskBlocks);
   for(int rs=0;rs<7;rs++)
      payload+="|"+DoubleToString(gStageMAE[rs],10)+"|"+DoubleToString(gStageMFE[rs],10);
   payload+="\n";
   payload+="LEGS|"+IntegerToString(gLegCount)+"\n";
   for(int i=0;i<gLegCount;i++)
      payload+="LEG|"+IntegerToString(gLegs[i].level)+"|"+StringFormat("%I64u",gLegs[i].ticket)+"|"+StringFormat("%I64d",gLegs[i].positionId)+"|"+StringFormat("%I64u",gLegs[i].dealTicket)+"|"+
               IntegerToString((int)gLegs[i].direction)+"|"+DoubleToString(gLegs[i].volume,10)+"|"+DoubleToString(gLegs[i].fillPrice,10)+"|"+StringFormat("%I64d",(long)gLegs[i].fillTime)+"\n";

   // RC11 tail extensivel: ledger economico e identidade owned persistem por basket.
   LUMPRO_UpdateBasketEconomicLedger(false,"STATE_PERSIST");
   payload+="ECON|"+(gEconomicLedger.active?"1":"0")+"|"+StringFormat("%I64u",gEconomicLedger.basketId)+"|"+
            DoubleToString(gEconomicLedger.realizedProfit,10)+"|"+DoubleToString(gEconomicLedger.realizedCommission,10)+"|"+DoubleToString(gEconomicLedger.realizedFees,10)+"|"+DoubleToString(gEconomicLedger.realizedSwap,10)+"|"+
            DoubleToString(gEconomicLedger.openProjectedProfit,10)+"|"+DoubleToString(gEconomicLedger.openProjectedSwap,10)+"|"+DoubleToString(gEconomicLedger.openProjectedCosts,10)+"|"+
            DoubleToString(gEconomicLedger.economicNet,10)+"|"+DoubleToString(gEconomicLedger.economicPeakNet,10)+"|"+DoubleToString(gEconomicLedger.targetMoney,10)+"|"+
            (gProfitTargetReached?"1":"0")+"|"+StringFormat("%I64d",(long)gProfitTargetReachedTime)+"|"+DoubleToString(gProfitTargetReachedNet,10)+"|"+
            DoubleToString(gMoneyFloor,10)+"|"+DoubleToString(gMaxTrailFloor,10)+"|"+IntegerToString(gEconomicLedger.openLegCount)+"|"+IntegerToString(gEconomicLedger.closedLegCount)+"|"+
            IntegerToString((int)gEconomicLedger.finalNetStatus)+"|"+DoubleToString(gEconomicLedger.finalEconomicNet,10)+"|"+IntegerToString((int)gProfitLifecycleState)+"\n";
   payload+="OWNED|"+IntegerToString(gEconomicOwnedPositionCount);
   for(int oi=0;oi<gEconomicOwnedPositionCount;oi++) payload+="|"+StringFormat("%I64d",gEconomicOwnedPositionIds[oi]);
   payload+="\n";

   uint sum=Fnv1a32(payload);
   string content="LUMPRO_STATE|"+IntegerToString(LUMPRO_STATE_SCHEMA)+"|"+StringFormat("%08X",sum)+"\n"+payload;
   string fn=StateFileName(),tmp=fn+".tmp";
   ResetLastError();
   int h=FileOpen(tmp,FILE_WRITE|FILE_TXT|FILE_ANSI|FILE_COMMON);
   if(h==INVALID_HANDLE)
     { LogEvent("STATE_PERSIST_FAILED","Reason=OPEN_TMP | Error="+IntegerToString(GetLastError())); return false; }
   FileWriteString(h,content); FileFlush(h); FileClose(h);
   // Commit atomico best-effort: o arquivo valido anterior permanece se o move falhar.
   ResetLastError();
   if(!FileMove(tmp,FILE_COMMON,fn,FILE_COMMON|FILE_REWRITE))
     { LogEvent("STATE_PERSIST_FAILED","Reason=MOVE | Error="+IntegerToString(GetLastError())); return false; }
   gPersistenceState=PERSIST_OK;
   if(InpVerboseLogs) LogEvent("STATE_PERSISTED","Reason="+reason+" | ConfigHash="+gContract.configHash+" | Legs="+IntegerToString(gLegCount));
   return true;
  }

bool ParseBool(string s) { return (s=="1" || s=="true" || s=="TRUE"); }

bool LoadPersistedBasketStateSchema(int acceptedSchema)
  {
   ResetContract(gContract); gLegCount=0; gPersistenceState=PERSIST_NONE;
   string fn=StateFileName();
   if(!FileIsExist(fn,FILE_COMMON)) return false;
   int h=FileOpen(fn,FILE_READ|FILE_TXT|FILE_ANSI|FILE_COMMON);
   if(h==INVALID_HANDLE) { gPersistenceState=PERSIST_MISMATCH; return false; }
   string lines[]; int n=0;
   while(!FileIsEnding(h)) { string l=FileReadString(h); ArrayResize(lines,n+1); lines[n++]=l; }
   FileClose(h);
   while(n>0 && lines[n-1]=="") n--;
   if(n<6) { gPersistenceState=PERSIST_MISMATCH; return false; }
   string hdr[]; int hn=StringSplit(lines[0],'|',hdr);
   int persistedSchema=(hn>=2 ? (int)StringToInteger(hdr[1]) : 0);
   gPersistedSchemaDetected=persistedSchema;
   if(hn<3 || hdr[0]!="LUMPRO_STATE" || persistedSchema!=acceptedSchema) { gPersistenceState=(persistedSchema>0?PERSIST_SCHEMA_UNSUPPORTED:PERSIST_MISMATCH); return false; }
   string payload=""; for(int i=1;i<n;i++) payload+=lines[i]+"\n";
   if(StringFormat("%08X",Fnv1a32(payload))!=hdr[2]) { gPersistenceState=PERSIST_MISMATCH; LogEvent("STATE_MISMATCH","Reason=CHECKSUM"); return false; }

   string a[]; int c=StringSplit(lines[1],'|',a); if(c<67 || a[0]!="CONTRACT") { gPersistenceState=PERSIST_MISMATCH; return false; }
   int k=1;
   gContract.active=ParseBool(a[k++]); gContract.basketId=(ulong)StringToInteger(a[k++]); gContract.accountLogin=(long)StringToInteger(a[k++]);
   gContract.server=a[k++]; gContract.symbol=a[k++]; gContract.magic=(ulong)StringToInteger(a[k++]); gContract.eaVersion=a[k++]; gContract.configHash=a[k++];
   gContract.initialDirection=(ENUM_POSITION_TYPE)StringToInteger(a[k++]); gContract.initialFillPrice=StringToDouble(a[k++]); gContract.initialFillTime=(datetime)StringToInteger(a[k++]);
   gContract.gridMode=(ENUM_RECOVERY_GRID_MODE)StringToInteger(a[k++]); gContract.gridDistancePoints=(int)StringToInteger(a[k++]); gContract.gridATRMultiplier=StringToDouble(a[k++]);
   gContract.gridMinPoints=(int)StringToInteger(a[k++]); gContract.gridMaxPoints=(int)StringToInteger(a[k++]); gContract.multiplier=StringToDouble(a[k++]); gContract.maxRecoveryLevels=(int)StringToInteger(a[k++]);
   gContract.basketStopMode=(ENUM_BASKET_STOP_MODE)StringToInteger(a[k++]); gContract.basketStopConfiguredValue=StringToDouble(a[k++]); gContract.basketRiskBudgetMoney=StringToDouble(a[k++]);
   gContract.recoveryRiskCapMode=(ENUM_RECOVERY_RISK_CAP_MODE)StringToInteger(a[k++]); gContract.recoveryRiskCapMoney=StringToDouble(a[k++]); gContract.recoveryRiskCapPercent=StringToDouble(a[k++]);
   gContract.maxBasketVolume=StringToDouble(a[k++]); gContract.minStopRoomGrids=StringToDouble(a[k++]); gContract.minMarginLevelPct=StringToDouble(a[k++]); gContract.maxSpreadATRPercent=StringToDouble(a[k++]); gContract.catastrophicRequired=ParseBool(a[k++]); gContract.initialTPPoints=(int)StringToInteger(a[k++]); gContract.basketTPPoints=(int)StringToInteger(a[k++]);
   gContract.useElasticTP=ParseBool(a[k++]); gContract.trailUnit=(ENUM_TRAIL_UNIT)StringToInteger(a[k++]); gContract.useDynamicTrailing=ParseBool(a[k++]);
   gContract.trailActivationPoints=(int)StringToInteger(a[k++]); gContract.trailingPoints=(int)StringToInteger(a[k++]); gContract.trailingStepPoints=(int)StringToInteger(a[k++]);
   gContract.useBasketDynamicTrailing=ParseBool(a[k++]); gContract.basketTrailActivationPoints=(int)StringToInteger(a[k++]); gContract.basketTrailingPoints=(int)StringToInteger(a[k++]);
   gContract.basketTrailingStepPoints=(int)StringToInteger(a[k++]); gContract.minLockPoints=(int)StringToInteger(a[k++]); gContract.trailActivationMoney=StringToDouble(a[k++]);
   gContract.trailDistanceMoney=StringToDouble(a[k++]); gContract.trailStepMoney=StringToDouble(a[k++]); gContract.basketTrailActivationMoney=StringToDouble(a[k++]);
   gContract.basketTrailDistanceMoney=StringToDouble(a[k++]); gContract.basketTrailStepMoney=StringToDouble(a[k++]); gContract.minLockMoney=StringToDouble(a[k++]);
   gContract.trailMinDistancePoints=(int)StringToInteger(a[k++]); gContract.deviationPoints=(int)StringToInteger(a[k++]); gContract.fillingMode=(ENUM_ORDER_TYPE_FILLING)StringToInteger(a[k++]);
   gContract.useNewsFilter=ParseBool(a[k++]); gContract.minutesBeforeNews=(int)StringToInteger(a[k++]); gContract.minutesAfterNews=(int)StringToInteger(a[k++]);
   gContract.minNewsImportance=(ENUM_CALENDAR_EVENT_IMPORTANCE)StringToInteger(a[k++]); gContract.useSessionFilter=ParseBool(a[k++]); gContract.blockMinutesAfterOpen=(int)StringToInteger(a[k++]);
   gContract.blockMinutesBeforeClose=(int)StringToInteger(a[k++]); gContract.forceCloseBeforeSessionEnd=ParseBool(a[k++]); gContract.forceCloseMinutesBefore=(int)StringToInteger(a[k++]);
   gContract.useMarketWindowFilter=ParseBool(a[k++]); gContract.blackoutWindowsGMT=a[k++]; gContract.testerAllowNewsBypass=ParseBool(a[k++]); gContract.recoveryShockATRMultiplier=StringToDouble(a[k++]); gContract.estimatedExitCostPerLotFallback=StringToDouble(a[k++]);
   if(k+9<c)
     {
      gContract.lossManagementEnabled=ParseBool(a[k++]); gContract.dailyLossEnabled=ParseBool(a[k++]); gContract.dailyLossPolicy=(ENUM_DAILY_LOSS_POLICY)StringToInteger(a[k++]);
      gContract.emergencyProtectionEnabled=ParseBool(a[k++]); gContract.emergencyMode=(ENUM_EMERGENCY_MODE)StringToInteger(a[k++]); gContract.emergencyAccountLossPct=StringToDouble(a[k++]); gContract.emergencyMarginLevelPct=StringToDouble(a[k++]);
      gContract.profitManagementMode=(ENUM_PROFIT_MANAGEMENT_MODE)StringToInteger(a[k++]); gContract.singleProfitTargetMoney=StringToDouble(a[k++]); gContract.basketProfitTargetMoney=StringToDouble(a[k++]);
      if(k+4<c)
        {
         gContract.preTargetProtectionEnabled=ParseBool(a[k++]);
         gContract.preTargetActivationSingleMoney=StringToDouble(a[k++]);
         gContract.preTargetActivationBasketMoney=StringToDouble(a[k++]);
         gContract.preTargetDistanceSingleMoney=StringToDouble(a[k++]);
         gContract.preTargetDistanceBasketMoney=StringToDouble(a[k++]);
        }
      else
        {
         gContract.preTargetProtectionEnabled=false;
         gContract.preTargetActivationSingleMoney=InpPreTargetActivationSingleMoney;
         gContract.preTargetActivationBasketMoney=InpPreTargetActivationBasketMoney;
         gContract.preTargetDistanceSingleMoney=InpPreTargetDistanceSingleMoney;
         gContract.preTargetDistanceBasketMoney=InpPreTargetDistanceBasketMoney;
        }
     }
   else { gPersistenceState=PERSIST_MISMATCH; return false; }

   string r[]; int rn=StringSplit(lines[2],'|',r); if(rn<23 || r[0]!="RUNTIME") { gPersistenceState=PERSIST_MISMATCH; return false; }
   k=1; gContract.recoveryLevel=(int)StringToInteger(r[k++]); gContract.basketStart=(datetime)StringToInteger(r[k++]); gContract.lastRecovery=(datetime)StringToInteger(r[k++]);
   gContract.peakProfit=StringToDouble(r[k++]); gContract.singleTrailActive=ParseBool(r[k++]); gContract.basketTrailActive=ParseBool(r[k++]);
   gContract.thesisState=(ENUM_RECOVERY_THESIS_STATE)StringToInteger(r[k++]); gContract.thesisConfirmCount=(int)StringToInteger(r[k++]);
   gContract.catastrophicStopPrice=StringToDouble(r[k++]); gContract.catastrophicConfirmed=ParseBool(r[k++]);
   gContract.peakNetMoney=StringToDouble(r[k++]); gContract.moneyFloor=StringToDouble(r[k++]); gContract.lastCommittedMoneyPeak=StringToDouble(r[k++]); gContract.moneyTrailActive=ParseBool(r[k++]);
   double savedMAE=StringToDouble(r[k++]),savedMFE=StringToDouble(r[k++]);
   gContract.profitTargetReached=ParseBool(r[k++]); gContract.maxTrailFloor=StringToDouble(r[k++]); gContract.totalExecutedVolume=StringToDouble(r[k++]); gContract.l0ExecutedVolume=StringToDouble(r[k++]); gContract.recoveryExecutedVolume=StringToDouble(r[k++]); gContract.maxRecoveryReached=(int)StringToInteger(r[k++]);
   if(k<rn) gContract.targetReachedTime=(datetime)StringToInteger(r[k++]);
   if(k<rn) gContract.targetReachedNet=StringToDouble(r[k++]);
   if(k<rn) gContract.realizedBasketPnL=StringToDouble(r[k++]);
   if(k<rn) gProfitLifecycleState=(ENUM_PROFIT_LIFECYCLE_STATE)StringToInteger(r[k++]);
   gProfitTargetReached=gContract.profitTargetReached;
   gProfitTargetReachedTime=gContract.targetReachedTime;
   gProfitTargetReachedNet=gContract.targetReachedNet;
   gMaxTrailFloor=gContract.maxTrailFloor;
   gPreTargetProtectionActive=false;
   if(gContract.profitManagementMode==PROFIT_TARGET_TRAILING) gContract.preTargetProtectionEnabled=false;
   bool savedProfitFloorAuthority=(gContract.moneyTrailActive && gContract.moneyFloor>0.0 &&
                                   (gContract.profitManagementMode!=PROFIT_TARGET_TRAILING || gContract.profitTargetReached));
   gBrokerProfitProtectionState=(savedProfitFloorAuthority ? BROKER_PROFIT_PENDING : BROKER_PROFIT_NONE);
   gBrokerProfitProtectionPrice=0.0;
   gLastBrokerProtectedFloor=0.0;
   gBrokerProfitProtectionReason=(savedProfitFloorAuthority ? "RESTART_RECONFIRM_REQUIRED" : "");

   string s[]; int sn=StringSplit(lines[3],'|',s); if(sn>=12 && s[0]=="SIGNAL")
     { k=1; gLastSignal.signalBar=(datetime)StringToInteger(s[k++]); gLastSignal.activationBar=(datetime)StringToInteger(s[k++]); gLastSignal.direction=(int)StringToInteger(s[k++]);
       gLastSignal.liquidityLevel=StringToDouble(s[k++]); gLastSignal.liquidityScore=StringToDouble(s[k++]); gLastSignal.buyFlowScore=StringToDouble(s[k++]);
       gLastSignal.sellFlowScore=StringToDouble(s[k++]); gLastSignal.combinedScore=StringToDouble(s[k++]); gLastSignal.atr=StringToDouble(s[k++]); gLastSignal.spread=StringToDouble(s[k++]); gLastSignal.liquidityType=s[k++]; }

   LUMPRO_ResetBasketResearchMetrics();
   string rs[]; int rsn=StringSplit(lines[4],'|',rs);
   if(rsn>=19 && rs[0]=="RESEARCH")
     {
      int z=1;
      gBasketNewsEvents=(int)StringToInteger(rs[z++]);
      gBasketNewsBlocks=(int)StringToInteger(rs[z++]);
      gBasketThesisBlocks=(int)StringToInteger(rs[z++]);
      gBasketRiskBlocks=(int)StringToInteger(rs[z++]);
      for(int stage=0;stage<7;stage++)
        {
         gStageMAE[stage]=StringToDouble(rs[z++]);
         gStageMFE[stage]=StringToDouble(rs[z++]);
        }
      gResearchRestored=true;
     }
   else { gPersistenceState=PERSIST_MISMATCH; return false; }

   int li=5; string lh[]; int lhn=StringSplit(lines[li],'|',lh); int expected=(lhn>=2 && lh[0]=="LEGS" ? (int)StringToInteger(lh[1]) : 0); li++;
   for(int i=0;i<expected && li<n && i<LUMPRO_MAX_LEGS;i++,li++)
     { string q[]; int qn=StringSplit(lines[li],'|',q); if(qn<9 || q[0]!="LEG") break; int z=1; BasketLegRecord br; ZeroMemory(br);
       br.level=(int)StringToInteger(q[z++]); br.ticket=(ulong)StringToInteger(q[z++]); br.positionId=(long)StringToInteger(q[z++]); br.dealTicket=(ulong)StringToInteger(q[z++]); br.direction=(ENUM_POSITION_TYPE)StringToInteger(q[z++]);
       br.volume=StringToDouble(q[z++]); br.fillPrice=StringToDouble(q[z++]); br.fillTime=(datetime)StringToInteger(q[z++]); gLegs[gLegCount++]=br; }

   // RC11 tail opcional. RC10 continua carregavel sem ECON/OWNED.
   LUMPRO_ResetEconomicLedger();
   bool econLoaded=false,ownedLoaded=false;
   for(;li<n;li++)
     {
      string tail[]; int tn=StringSplit(lines[li],'|',tail); if(tn<1) continue;
      if(tail[0]=="ECON" && tn>=23)
        {
         int z=1;
         gEconomicLedger.active=ParseBool(tail[z++]); gEconomicLedger.basketId=(ulong)StringToInteger(tail[z++]);
         gEconomicLedger.realizedProfit=StringToDouble(tail[z++]); gEconomicLedger.realizedCommission=StringToDouble(tail[z++]); gEconomicLedger.realizedFees=StringToDouble(tail[z++]); gEconomicLedger.realizedSwap=StringToDouble(tail[z++]);
         gEconomicLedger.openProjectedProfit=StringToDouble(tail[z++]); gEconomicLedger.openProjectedSwap=StringToDouble(tail[z++]); gEconomicLedger.openProjectedCosts=StringToDouble(tail[z++]);
         gEconomicLedger.economicNet=StringToDouble(tail[z++]); gEconomicLedger.economicPeakNet=StringToDouble(tail[z++]); gEconomicLedger.targetMoney=StringToDouble(tail[z++]);
         gEconomicLedger.targetReached=ParseBool(tail[z++]); gEconomicLedger.targetReachedTime=(datetime)StringToInteger(tail[z++]); gEconomicLedger.targetReachedNet=StringToDouble(tail[z++]);
         gEconomicLedger.profitFloor=StringToDouble(tail[z++]); gEconomicLedger.maxTrailFloor=StringToDouble(tail[z++]); gEconomicLedger.openLegCount=(int)StringToInteger(tail[z++]); gEconomicLedger.closedLegCount=(int)StringToInteger(tail[z++]);
         gEconomicLedger.finalNetStatus=(ENUM_FINAL_NET_STATUS)StringToInteger(tail[z++]); gEconomicLedger.finalEconomicNet=StringToDouble(tail[z++]); gProfitLifecycleState=(ENUM_PROFIT_LIFECYCLE_STATE)StringToInteger(tail[z++]);
         econLoaded=true;
        }
      else if(tail[0]=="OWNED" && tn>=2)
        {
         int count=(int)StringToInteger(tail[1]);
         for(int z=0;z<count && z+2<tn;z++) LUMPRO_AddEconomicOwnedPositionId((long)StringToInteger(tail[z+2]));
         ownedLoaded=(gEconomicOwnedPositionCount>0);
        }
     }
   if(!ownedLoaded)
     {
      if(gContract.basketId>0) LUMPRO_AddEconomicOwnedPositionId((long)gContract.basketId);
      for(int i=0;i<gLegCount;i++) if(gLegs[i].positionId>0) LUMPRO_AddEconomicOwnedPositionId(gLegs[i].positionId);
     }
   if(econLoaded)
     {
      gProfitTargetReached=(gProfitTargetReached || gEconomicLedger.targetReached);
      if(gProfitTargetReachedTime<=0) gProfitTargetReachedTime=gEconomicLedger.targetReachedTime;
      if(gProfitTargetReachedNet==0.0) gProfitTargetReachedNet=gEconomicLedger.targetReachedNet;
      gPeakNetMoney=MathMax(gContract.peakNetMoney,gEconomicLedger.economicPeakNet);
      gMoneyFloor=MathMax(gContract.moneyFloor,gEconomicLedger.profitFloor);
      gMaxTrailFloor=MathMax(gContract.maxTrailFloor,gEconomicLedger.maxTrailFloor);
      gBasketReconciliationPending=(gEconomicLedger.finalNetStatus==FINAL_NET_PENDING_RECONCILIATION);
     }
   gContract.profitTargetReached=gProfitTargetReached;
   gContract.targetReachedTime=gProfitTargetReachedTime;
   gContract.targetReachedNet=gProfitTargetReachedNet;
   gContract.peakNetMoney=MathMax(gContract.peakNetMoney,gPeakNetMoney);
   gContract.moneyFloor=gMoneyFloor;
   gContract.maxTrailFloor=gMaxTrailFloor;
   gBasket.maxAdverseExcursion=savedMAE; gBasket.maxFavorableExcursion=savedMFE;
   gPersistenceState=PERSIST_OK;
   return true;
  }



bool LoadPersistedBasketState()
  {
   return LoadPersistedBasketStateSchema(LUMPRO_STATE_SCHEMA);
  }

bool LUMPRO_PersistenceBlocksTrading()
  {
   return (gPersistenceState!=PERSIST_NONE &&
           gPersistenceState!=PERSIST_OK &&
           gPersistenceState!=PERSIST_STALE_FLAT);
  }

string LUMPRO_PersistenceStateText()
  {
   switch(gPersistenceState)
     {
      case PERSIST_NONE:                return "PERSIST_NONE";
      case PERSIST_OK:                  return "PERSIST_OK";
      case PERSIST_STALE_FLAT:          return "PERSIST_STALE_FLAT";
      case PERSIST_SCHEMA_OLD:          return "PERSIST_SCHEMA_OLD";
      case PERSIST_SCHEMA_UNSUPPORTED:  return "PERSIST_SCHEMA_UNSUPPORTED";
      case PERSIST_CHECKSUM_INVALID:    return "PERSIST_CHECKSUM_INVALID";
      case PERSIST_IDENTITY_MISMATCH:   return "PERSIST_IDENTITY_MISMATCH";
      case PERSIST_POSITION_MISMATCH:   return "PERSIST_POSITION_MISMATCH";
      case PERSIST_EXECUTION_AMBIGUOUS: return "PERSIST_EXECUTION_AMBIGUOUS";
      case PERSIST_MISMATCH:            return "PERSIST_MISMATCH";
     }
   return "PERSIST_UNKNOWN";
  }

int LUMPRO_CurrentOwnedPositionsCount()
  {
   int count=0;
   for(int i=0;i<PositionsTotal();i++)
     {
      string sym=PositionGetSymbol(i);
      if(sym!=_Symbol) continue;
      if((ulong)PositionGetInteger(POSITION_MAGIC)!=InpMagicNumber) continue;
      count++;
     }
   return count;
  }

int LUMPRO_CurrentOwnedOrdersCount()
  {
   int count=0;
   for(int i=0;i<OrdersTotal();i++)
     {
      ulong ticket=OrderGetTicket(i);
      if(ticket==0) continue;
      if(OrderGetString(ORDER_SYMBOL)!=_Symbol) continue;
      if((ulong)OrderGetInteger(ORDER_MAGIC)!=InpMagicNumber) continue;
      count++;
     }
   return count;
  }

bool LUMPRO_ExecutionEvidenceAmbiguousAtStartup()
  {
   if(gExecutionPending) return true;
   return (gExecutionState==EXEC_AMBIGUOUS ||
           gExecutionState==EXEC_UNRESOLVED ||
           gExecutionState==EXEC_RECONCILIATION_REQUIRED ||
           gExecutionState==EXEC_PARTIALLY_FILLED ||
           gExecutionState==EXEC_AWAITING_EVIDENCE ||
           gExecutionState==EXEC_SERVER_ACCEPTED);
  }

void LUMPRO_ResetPersistenceRuntimeFlat(string reason)
  {
   ResetContract(gContract);
   gLegCount=0;
   for(int i=0;i<LUMPRO_MAX_LEGS;i++) ZeroMemory(gLegs[i]);
   ResetBasketStruct(gBasket);
   LUMPRO_ResetProfitLifecycleForNewBasket();
   LUMPRO_ResetRecoveryRuntimeState(reason);
   gBasketMixedDirection=false;
   gCatastrophicProtectionFailed=false;
   gEmergencyExitPending=false;
   gBasketReconciliationPending=false;
   gPersistenceMigrationPending=false;
   gPersistenceMigrationFromSchema=0;
   gPersistenceState=PERSIST_NONE;
  }

bool LUMPRO_ArchiveOrDeletePersistedState(string tag,string &action)
  {
   string fn=StateFileName();
   action="NONE";
   if(!FileIsExist(fn,FILE_COMMON)) return true;
   string stamp=TimeToString(TimeCurrent(),TIME_DATE|TIME_SECONDS);
   StringReplace(stamp,".",""); StringReplace(stamp,":",""); StringReplace(stamp," ","_");
   string archive=fn+"."+tag+"."+stamp+".bak";
   ResetLastError();
   if(FileMove(fn,FILE_COMMON,archive,FILE_COMMON|FILE_REWRITE))
     {
      action="ARCHIVE";
      FileDelete(fn+".tmp",FILE_COMMON);
      return true;
     }
   int moveErr=GetLastError();
   ResetLastError();
   if(FileDelete(fn,FILE_COMMON))
     {
      action="DELETE_AFTER_ARCHIVE_FAILURE";
      FileDelete(fn+".tmp",FILE_COMMON);
      LogEvent("PERSISTENCE_ARCHIVE_FAILED_FLAT_CLEAR","Tag="+tag+" | MoveError="+IntegerToString(moveErr)+" | Action=DELETE_STALE_STATE");
      return true;
     }
   LogEvent("PERSISTENCE_STALE_CLEAR_FAILED","Tag="+tag+" | MoveError="+IntegerToString(moveErr)+" | DeleteError="+IntegerToString(GetLastError()));
   return false;
  }

bool LUMPRO_InspectPersistedState(int &schema,bool &checksumOk,bool &identityOk,string &reason)
  {
   schema=0; checksumOk=false; identityOk=false; reason="NONE";
   string fn=StateFileName();
   if(!FileIsExist(fn,FILE_COMMON)) return false;
   int h=FileOpen(fn,FILE_READ|FILE_TXT|FILE_ANSI|FILE_COMMON);
   if(h==INVALID_HANDLE) { reason="OPEN_FAILED"; return true; }
   string lines[]; int n=0;
   while(!FileIsEnding(h)) { string l=FileReadString(h); ArrayResize(lines,n+1); lines[n++]=l; }
   FileClose(h);
   while(n>0 && lines[n-1]=="") n--;
   if(n<2) { reason="MALFORMED"; return true; }

   string hdr[]; int hn=StringSplit(lines[0],'|',hdr);
   if(hn<3 || hdr[0]!="LUMPRO_STATE") { reason="MALFORMED_HEADER"; return true; }
   schema=(int)StringToInteger(hdr[1]);
   string payload=""; for(int i=1;i<n;i++) payload+=lines[i]+"\n";
   checksumOk=(StringFormat("%08X",Fnv1a32(payload))==hdr[2]);
   if(!checksumOk) { reason="CHECKSUM_INVALID"; return true; }

   string a[]; int c=StringSplit(lines[1],'|',a);
   if(c<7 || a[0]!="CONTRACT") { reason="CONTRACT_MALFORMED"; return true; }
   long account=(long)StringToInteger(a[3]);
   string server=a[4];
   string symbol=a[5];
   ulong magic=(ulong)StringToInteger(a[6]);
   identityOk=(account==(long)AccountInfoInteger(ACCOUNT_LOGIN) &&
               server==AccountInfoString(ACCOUNT_SERVER) &&
               symbol==_Symbol && magic==InpMagicNumber);
   reason=(identityOk?"OK":"IDENTITY_MISMATCH");
   return true;
  }

bool MigrateState1160To1161()
  {
   if(!LoadPersistedBasketStateSchema(1160))
     {
      if(LUMPRO_PersistenceBlocksTrading()) gPersistenceState=PERSIST_SCHEMA_OLD;
      gLastPrimaryBlockReason="STATE_SCHEMA_MIGRATION_REQUIRED";
      LogEvent("STATE_SCHEMA_MIGRATION_REQUIRED","From=1160 | To=1161 | Reason=LOAD_1160_FAILED");
      return false;
     }
   if(gContract.accountLogin!=(long)AccountInfoInteger(ACCOUNT_LOGIN) ||
      gContract.server!=AccountInfoString(ACCOUNT_SERVER) ||
      gContract.symbol!=_Symbol || gContract.magic!=InpMagicNumber)
     {
      gPersistenceState=PERSIST_IDENTITY_MISMATCH;
      gLastPrimaryBlockReason="IDENTITY_MISMATCH";
      LogEvent("STATE_SCHEMA_MIGRATION_REQUIRED","From=1160 | To=1161 | Reason=IDENTITY_MISMATCH");
      return false;
     }
   // O schema 1160 (RC11) possui os mesmos campos persistidos do contrato RC11-S1.
   // Campos runtime novos de RC11-S1 nao sao inferidos: usam defaults seguros e sao
   // reconstruidos apenas pela realidade atual e pelos reconciliadores existentes.
   gPersistenceMigrationPending=true;
   gPersistenceMigrationFromSchema=1160;
   gPersistenceState=PERSIST_OK; // permite somente a reconciliacao controlada abaixo no startup.
   gPersistenceDiagnostic="MIGRACAO 1160 -> 1161 EM RECONCILIACAO";
   return true;
  }

bool LUMPRO_FinalizePendingStateMigration()
  {
   if(!gPersistenceMigrationPending) return true;
   if(gExecutionPending || LUMPRO_ExecutionEvidenceAmbiguousAtStartup())
     {
      gPersistenceState=PERSIST_EXECUTION_AMBIGUOUS;
      gLastPrimaryBlockReason="STATE_SCHEMA_MIGRATION_REQUIRED";
      LogEvent("STATE_SCHEMA_MIGRATION_REQUIRED","From="+IntegerToString(gPersistenceMigrationFromSchema)+" | To="+IntegerToString(LUMPRO_STATE_SCHEMA)+" | Reason=EXECUTION_AMBIGUOUS");
      return false;
     }
   if(!gContract.active || !gBasket.active)
     {
      gPersistenceState=PERSIST_POSITION_MISMATCH;
      gLastPrimaryBlockReason="STATE_SCHEMA_MIGRATION_REQUIRED";
      LogEvent("STATE_SCHEMA_MIGRATION_REQUIRED","From="+IntegerToString(gPersistenceMigrationFromSchema)+" | To="+IntegerToString(LUMPRO_STATE_SCHEMA)+" | Reason=ACTIVE_STATE_NOT_RECONCILED");
      return false;
     }
   if(!PersistBasketState("STATE_SCHEMA_MIGRATED_1160_1161"))
     {
      gPersistenceState=PERSIST_SCHEMA_OLD;
      gLastPrimaryBlockReason="STATE_SCHEMA_MIGRATION_REQUIRED";
      return false;
     }
   LogEvent("STATE_SCHEMA_MIGRATED","From="+IntegerToString(gPersistenceMigrationFromSchema)+" | To="+IntegerToString(LUMPRO_STATE_SCHEMA)+" | BasketID="+StringFormat("%I64u",gContract.basketId));
   gPersistenceMigrationPending=false;
   gPersistenceMigrationFromSchema=0;
   gPersistenceState=PERSIST_OK;
   gPersistenceDiagnostic="SCHEMA 1160 -> 1161 MIGRADO";
   return true;
  }

bool LUMPRO_ReconcilePersistenceAtStartup()
  {
   int ownedPositions=LUMPRO_CurrentOwnedPositionsCount();
   int ownedOrders=LUMPRO_CurrentOwnedOrdersCount();
   bool pending=LUMPRO_ExecutionEvidenceAmbiguousAtStartup();
   int schema=0; bool checksumOk=false,identityOk=false; string inspectReason="";
   bool stateExists=LUMPRO_InspectPersistedState(schema,checksumOk,identityOk,inspectReason);
   gPersistedSchemaDetected=schema;

   LogEvent("PERSISTENCE_STARTUP_REALITY",
            "PersistedStateExists="+IntegerToString((int)stateExists)+
            " | PersistedSchema="+IntegerToString(schema)+
            " | CurrentSchema="+IntegerToString(LUMPRO_STATE_SCHEMA)+
            " | OwnedPositions="+IntegerToString(ownedPositions)+
            " | OwnedOrders="+IntegerToString(ownedOrders)+
            " | PendingExecution="+IntegerToString((int)pending)+
            " | Inspect="+inspectReason);

   if(!stateExists)
     {
      gPersistenceState=PERSIST_NONE;
      return true;
     }

   bool unequivocallyFlat=(ownedPositions==0 && ownedOrders==0 && !pending);

   if(!checksumOk)
     {
      gPersistenceState=PERSIST_CHECKSUM_INVALID;
      if(unequivocallyFlat)
        {
         string action="";
         if(!LUMPRO_ArchiveOrDeletePersistedState("CORRUPT_STALE_STATE",action)) return false;
         LUMPRO_ResetPersistenceRuntimeFlat("CORRUPT_STALE_STATE_CLEARED_FLAT");
         gPersistenceAutoReconciledFlat=true;
         gPersistenceDiagnostic="ESTADO CORROMPIDO RECONCILIADO";
         LogEvent("PERSISTENCE_CORRUPT_CLEARED_FLAT",
                  "PersistedSchema="+IntegerToString(schema)+" | CurrentSchema="+IntegerToString(LUMPRO_STATE_SCHEMA)+
                  " | Account="+StringFormat("%I64d",(long)AccountInfoInteger(ACCOUNT_LOGIN))+" | Symbol="+_Symbol+
                  " | Magic="+StringFormat("%I64u",InpMagicNumber)+" | OwnedPositions=0 | OwnedOrders=0 | PendingExecution=false | Action="+action);
         return true;
        }
      gLastPrimaryBlockReason="PERSISTENCE_CORRUPT_WITH_LIVE_EXPOSURE";
      LogEvent("PERSISTENCE_CORRUPT_WITH_LIVE_EXPOSURE",
               "PersistedSchema="+IntegerToString(schema)+" | OwnedPositions="+IntegerToString(ownedPositions)+" | OwnedOrders="+IntegerToString(ownedOrders)+" | PendingExecution="+IntegerToString((int)pending));
      return false;
     }

   if(!identityOk)
     {
      gPersistenceState=PERSIST_IDENTITY_MISMATCH;
      if(unequivocallyFlat)
        {
         string action="";
         if(!LUMPRO_ArchiveOrDeletePersistedState("FOREIGN_STALE_STATE",action)) return false;
         LUMPRO_ResetPersistenceRuntimeFlat("IDENTITY_MISMATCH_CLEARED_FLAT");
         gPersistenceAutoReconciledFlat=true;
         gPersistenceDiagnostic="ESTADO ESTRANGEIRO IGNORADO / FLAT";
         LogEvent("STALE_PERSISTENCE_CLEARED_FLAT",
                  "PersistedSchema="+IntegerToString(schema)+" | CurrentSchema="+IntegerToString(LUMPRO_STATE_SCHEMA)+
                  " | Account="+StringFormat("%I64d",(long)AccountInfoInteger(ACCOUNT_LOGIN))+" | Symbol="+_Symbol+
                  " | Magic="+StringFormat("%I64u",InpMagicNumber)+" | OwnedPositions=0 | OwnedOrders=0 | PendingExecution=false | Action=CLEAR_FOREIGN_STATE | FileAction="+action);
         return true;
        }
      gLastPrimaryBlockReason="PERSIST_IDENTITY_MISMATCH";
      return false;
     }

   if(schema==LUMPRO_STATE_SCHEMA)
     {
      bool ok=LoadPersistedBasketStateSchema(LUMPRO_STATE_SCHEMA);
      if(!ok && LUMPRO_PersistenceBlocksTrading()) gLastPrimaryBlockReason="PERSIST_LOAD_FAILED";
      return ok;
     }

   if(schema==1160 && LUMPRO_STATE_SCHEMA==1161)
     {
      gPersistenceState=PERSIST_SCHEMA_OLD;
      if(unequivocallyFlat)
        {
         gPersistenceState=PERSIST_STALE_FLAT;
         string action="";
         if(!LUMPRO_ArchiveOrDeletePersistedState("STALE_SCHEMA_1160",action)) return false;
         LUMPRO_ResetPersistenceRuntimeFlat("STALE_SCHEMA_1160_CLEARED_FLAT");
         gPersistenceAutoReconciledFlat=true;
         gPersistenceDiagnostic="ESTADO ANTIGO RECONCILIADO";
         LogEvent("STALE_PERSISTENCE_CLEARED_FLAT",
                  "PersistedSchema=1160 | CurrentSchema=1161 | Account="+StringFormat("%I64d",(long)AccountInfoInteger(ACCOUNT_LOGIN))+
                  " | Symbol="+_Symbol+" | Magic="+StringFormat("%I64u",InpMagicNumber)+
                  " | OwnedPositions=0 | OwnedOrders=0 | PendingExecution=false | Action=CLEAR_STALE_STATE | FileAction="+action);
         return true;
        }
      if(!MigrateState1160To1161())
        {
         gPersistenceState=PERSIST_SCHEMA_OLD;
         gLastPrimaryBlockReason="STATE_SCHEMA_MIGRATION_REQUIRED";
         return false;
        }
      return true;
     }

   gPersistenceState=PERSIST_SCHEMA_UNSUPPORTED;
   if(unequivocallyFlat)
     {
      gPersistenceState=PERSIST_STALE_FLAT;
      string action="";
      if(!LUMPRO_ArchiveOrDeletePersistedState("UNSUPPORTED_STALE_SCHEMA",action)) return false;
      LUMPRO_ResetPersistenceRuntimeFlat("UNSUPPORTED_STALE_SCHEMA_CLEARED_FLAT");
      gPersistenceAutoReconciledFlat=true;
      gPersistenceDiagnostic="ESTADO ANTIGO INCOMPATIVEL RECONCILIADO";
      LogEvent("STALE_PERSISTENCE_CLEARED_FLAT",
               "PersistedSchema="+IntegerToString(schema)+" | CurrentSchema="+IntegerToString(LUMPRO_STATE_SCHEMA)+
               " | Account="+StringFormat("%I64d",(long)AccountInfoInteger(ACCOUNT_LOGIN))+" | Symbol="+_Symbol+
               " | Magic="+StringFormat("%I64u",InpMagicNumber)+" | OwnedPositions=0 | OwnedOrders=0 | PendingExecution=false | Action=CLEAR_STALE_STATE | FileAction="+action);
      return true;
     }
   gLastPrimaryBlockReason="STATE_SCHEMA_MIGRATION_REQUIRED";
   LogEvent("STATE_SCHEMA_MIGRATION_REQUIRED","From="+IntegerToString(schema)+" | To="+IntegerToString(LUMPRO_STATE_SCHEMA)+" | Reason=UNSUPPORTED_SCHEMA_WITH_EXPOSURE");
   return false;
  }

void ClearPersistedBasketState(string reason)
  {
   string fn=StateFileName(); FileDelete(fn,FILE_COMMON); FileDelete(fn+".tmp",FILE_COMMON);
   ResetContract(gContract); gLegCount=0; gPersistenceState=PERSIST_NONE; gCatastrophicProtectionFailed=false;
   LogEvent("STATE_CLEARED","Reason="+reason);
  }


string ExecutionStateText(ENUM_EXECUTION_CONFIRM_STATE s)
  {
   if(s==EXEC_NONE) return "NONE";
   if(s==EXEC_SERVER_ACCEPTED) return "SERVER_ACCEPTED";
   if(s==EXEC_AWAITING_EVIDENCE) return "AWAITING_EXECUTION_EVIDENCE";
   if(s==EXEC_PARTIALLY_FILLED) return "PARTIALLY_FILLED";
   if(s==EXEC_CONFIRMED) return "EXECUTION_CONFIRMED";
   if(s==EXEC_RECONCILIATION_REQUIRED) return "RECONCILIATION_REQUIRED";
   if(s==EXEC_RECOVERED_CONFIRMED) return "RECOVERED_CONFIRMED";
   if(s==EXEC_AMBIGUOUS) return "AMBIGUOUS_EXECUTION";
   if(s==EXEC_UNRESOLVED) return "UNRESOLVED";
   if(s==EXEC_FAILED) return "FAILED";
   return "UNKNOWN";
  }

string PendingExecutionFileName()
  {
   string srv=AccountInfoString(ACCOUNT_SERVER);
   StringReplace(srv,"\\","_"); StringReplace(srv,"/","_"); StringReplace(srv,":","_"); StringReplace(srv," ","_");
   string sym=_Symbol; StringReplace(sym,"/","_"); StringReplace(sym,"\\","_");
   string ah=(gAccountHash!=""?gAccountHash:LUMPRO_AccountHash());
   return StringFormat("LUMPRO_PENDING_EXEC_%s_%s_%s_%I64u.dat",ah,srv,sym,InpMagicNumber);
  }

void ResetPendingExecutionState()
  {
   gExecutionPending=false;
   gExecutionState=EXEC_NONE;
   gPendingInitial=false;
   gPendingDirection=0;
   gPendingPositionsBefore=0;
   gPendingExpectedRecoveryLevel=0;
   gPendingRequestedVolume=0.0;
   gPendingSentTime=0;
   gPendingDealTicket=0;
   gPendingOrderTicket=0;
   gPendingImmediatePrice=0.0;
   gPendingImmediateVolume=0.0;
   gPendingImmediatePositionId=0;
   ResetSignal(gPendingSignal);
   gPendingIntentID="";
   gPendingRequestID="";
   gPendingRequestedPrice=0.0;
   gPendingRequestedSL=0.0;
   gPendingRequestedTP=0.0;
   gPendingTradeRetcode=0;
   gPendingOrderCheckBool=false;
   gPendingOrderCheckRetcode=0;
   gPendingOrderCheckComment="";
   gPendingAccumulatedFillVolume=0.0;
   gPendingWeightedFillValue=0.0;
   gPendingMatchedPositionId=0;gPendingMatchedPositionTicket=0;
   gPendingLastMatchedDeal=0;
   gPendingAsyncDealId=0;
   gPendingAsyncPositionId=0;
   gPendingReconciledDealId=0;
   gPendingReconciledPositionId=0;
   for(int i=0;i<LUMPRO_MAX_PENDING_DEALS;i++) gPendingProcessedDeals[i]=0;
   gPendingProcessedDealCount=0;
   gPendingEvidenceCount=0;
   gPendingReconciliationStarted=0;
   gPendingLastReconcileAttempt=0;
   gPendingReconciliationID="";
   gPendingReconciliationMethod="";
   gPendingPrimaryFailureReason="";
  }

bool PersistPendingExecutionState(string reason)
  {
   if(!gExecutionPending) return true;

   string payload="";
   payload+="PENDING|"+IntegerToString((int)gExecutionState)+"|"+(gPendingInitial?"1":"0")+"|"+
            IntegerToString(gPendingDirection)+"|"+IntegerToString(gPendingPositionsBefore)+"|"+
            IntegerToString(gPendingExpectedRecoveryLevel)+"|"+DoubleToString(gPendingRequestedVolume,10)+"|"+
            StringFormat("%I64d",(long)gPendingSentTime)+"|"+StringFormat("%I64u",gPendingDealTicket)+"|"+
            StringFormat("%I64u",gPendingOrderTicket)+"|"+DoubleToString(gPendingImmediatePrice,10)+"|"+
            DoubleToString(gPendingImmediateVolume,10)+"|"+StringFormat("%I64d",gPendingImmediatePositionId)+"|"+
            SafeField(gPendingIntentID)+"|"+SafeField(gPendingRequestID)+"|"+DoubleToString(gPendingRequestedPrice,10)+"|"+
            DoubleToString(gPendingRequestedSL,10)+"|"+DoubleToString(gPendingRequestedTP,10)+"|"+
            IntegerToString((int)gPendingTradeRetcode)+"|"+(gPendingOrderCheckBool?"1":"0")+"|"+
            IntegerToString((int)gPendingOrderCheckRetcode)+"|"+SafeField(gPendingOrderCheckComment)+"|"+
            DoubleToString(gPendingAccumulatedFillVolume,10)+"|"+DoubleToString(gPendingWeightedFillValue,10)+"|"+
            StringFormat("%I64d",gPendingMatchedPositionId)+"|"+StringFormat("%I64u",gPendingMatchedPositionTicket)+"|"+
            StringFormat("%I64u",gPendingLastMatchedDeal)+"|"+StringFormat("%I64u",gPendingAsyncDealId)+"|"+
            StringFormat("%I64d",gPendingAsyncPositionId)+"|"+StringFormat("%I64u",gPendingReconciledDealId)+"|"+
            StringFormat("%I64d",gPendingReconciledPositionId)+"|"+IntegerToString(gPendingEvidenceCount)+"|"+
            StringFormat("%I64d",(long)gPendingReconciliationStarted)+"|"+StringFormat("%I64d",(long)gPendingLastReconcileAttempt)+"|"+
            SafeField(gPendingReconciliationID)+"|"+SafeField(gPendingReconciliationMethod)+"|"+
            SafeField(gPendingPrimaryFailureReason)+"|"+IntegerToString(gPendingProcessedDealCount);
   for(int i=0;i<gPendingProcessedDealCount && i<LUMPRO_MAX_PENDING_DEALS;i++)
      payload+="|"+StringFormat("%I64u",gPendingProcessedDeals[i]);
   payload+="\n";
   payload+="SIGNAL|"+StringFormat("%I64d",(long)gPendingSignal.signalBar)+"|"+
            StringFormat("%I64d",(long)gPendingSignal.activationBar)+"|"+IntegerToString(gPendingSignal.direction)+"|"+
            DoubleToString(gPendingSignal.liquidityLevel,10)+"|"+DoubleToString(gPendingSignal.liquidityScore,10)+"|"+
            DoubleToString(gPendingSignal.buyFlowScore,10)+"|"+DoubleToString(gPendingSignal.sellFlowScore,10)+"|"+
            DoubleToString(gPendingSignal.combinedScore,10)+"|"+DoubleToString(gPendingSignal.atr,10)+"|"+
            DoubleToString(gPendingSignal.spread,10)+"|"+SafeField(gPendingSignal.liquidityType)+"\n";

   uint sum=Fnv1a32(payload);
   string content="LUMPRO_PENDING_EXEC|1|"+StringFormat("%08X",sum)+"\n"+payload;
   string fn=PendingExecutionFileName(),tmp=fn+".tmp";
   ResetLastError();
   int h=FileOpen(tmp,FILE_WRITE|FILE_TXT|FILE_ANSI|FILE_COMMON);
   if(h==INVALID_HANDLE)
     {
      LogEvent("PENDING_EXEC_PERSIST_FAILED","Reason=OPEN_TMP | Error="+IntegerToString(GetLastError()));
      return false;
     }
   FileWriteString(h,content); FileFlush(h); FileClose(h);
   ResetLastError();
   if(!FileMove(tmp,FILE_COMMON,fn,FILE_COMMON|FILE_REWRITE))
     {
      LogEvent("PENDING_EXEC_PERSIST_FAILED","Reason=MOVE | Error="+IntegerToString(GetLastError()));
      return false;
     }
   if(InpVerboseLogs && reason!="RECONCILIATION_WAITING" && reason!="RECONCILIATION_PARTIAL_WAIT")
      LogEvent("PENDING_EXEC_PERSISTED","Reason="+reason+" | State="+ExecutionStateText(gExecutionState)+" | IntentID="+gPendingIntentID);
   return true;
  }

bool LoadPendingExecutionState()
  {
   ResetPendingExecutionState();
   string fn=PendingExecutionFileName();
   if(!FileIsExist(fn,FILE_COMMON)) return false;

   int h=FileOpen(fn,FILE_READ|FILE_TXT|FILE_ANSI|FILE_COMMON);
   if(h==INVALID_HANDLE) return false;
   string lines[]; int n=0;
   while(!FileIsEnding(h))
     {
      string l=FileReadString(h);
      ArrayResize(lines,n+1); lines[n++]=l;
     }
   FileClose(h);
   while(n>0 && lines[n-1]=="") n--;
   if(n<3) return false;

   string hdr[]; int hn=StringSplit(lines[0],'|',hdr);
   if(hn<3 || hdr[0]!="LUMPRO_PENDING_EXEC" || (int)StringToInteger(hdr[1])!=1) return false;
   string payload=""; for(int i=1;i<n;i++) payload+=lines[i]+"\n";
   if(StringFormat("%08X",Fnv1a32(payload))!=hdr[2])
     {
      LogEvent("PENDING_EXEC_LOAD_FAILED","Reason=CHECKSUM");
      return false;
     }

   string a[]; int c=StringSplit(lines[1],'|',a);
   if(c<38 || a[0]!="PENDING") return false;
   int k=1;
   gExecutionState=(ENUM_EXECUTION_CONFIRM_STATE)StringToInteger(a[k++]);
   gPendingInitial=ParseBool(a[k++]);
   gPendingDirection=(int)StringToInteger(a[k++]);
   gPendingPositionsBefore=(int)StringToInteger(a[k++]);
   gPendingExpectedRecoveryLevel=(int)StringToInteger(a[k++]);
   gPendingRequestedVolume=StringToDouble(a[k++]);
   gPendingSentTime=(datetime)StringToInteger(a[k++]);
   gPendingDealTicket=(ulong)StringToInteger(a[k++]);
   gPendingOrderTicket=(ulong)StringToInteger(a[k++]);
   gPendingImmediatePrice=StringToDouble(a[k++]);
   gPendingImmediateVolume=StringToDouble(a[k++]);
   gPendingImmediatePositionId=(long)StringToInteger(a[k++]);
   gPendingIntentID=a[k++];
   gPendingRequestID=a[k++];
   gPendingRequestedPrice=StringToDouble(a[k++]);
   gPendingRequestedSL=StringToDouble(a[k++]);
   gPendingRequestedTP=StringToDouble(a[k++]);
   gPendingTradeRetcode=(uint)StringToInteger(a[k++]);
   gPendingOrderCheckBool=ParseBool(a[k++]);
   gPendingOrderCheckRetcode=(uint)StringToInteger(a[k++]);
   gPendingOrderCheckComment=a[k++];
   gPendingAccumulatedFillVolume=StringToDouble(a[k++]);
   gPendingWeightedFillValue=StringToDouble(a[k++]);
   gPendingMatchedPositionId=(long)StringToInteger(a[k++]);
   gPendingMatchedPositionTicket=(ulong)StringToInteger(a[k++]);
   gPendingLastMatchedDeal=(ulong)StringToInteger(a[k++]);
   gPendingAsyncDealId=(ulong)StringToInteger(a[k++]);
   gPendingAsyncPositionId=(long)StringToInteger(a[k++]);
   gPendingReconciledDealId=(ulong)StringToInteger(a[k++]);
   gPendingReconciledPositionId=(long)StringToInteger(a[k++]);
   gPendingEvidenceCount=(int)StringToInteger(a[k++]);
   gPendingReconciliationStarted=(datetime)StringToInteger(a[k++]);
   gPendingLastReconcileAttempt=(datetime)StringToInteger(a[k++]);
   gPendingReconciliationID=a[k++];
   gPendingReconciliationMethod=a[k++];
   gPendingPrimaryFailureReason=a[k++];
   int savedDeals=(int)StringToInteger(a[k++]);
   gPendingProcessedDealCount=0;
   for(int i=0;i<savedDeals && i<LUMPRO_MAX_PENDING_DEALS && k<c;i++)
     gPendingProcessedDeals[gPendingProcessedDealCount++]=(ulong)StringToInteger(a[k++]);

   ResetSignal(gPendingSignal);
   string s[]; int sn=StringSplit(lines[2],'|',s);
   if(sn>=12 && s[0]=="SIGNAL")
     {
      k=1;
      gPendingSignal.signalBar=(datetime)StringToInteger(s[k++]);
      gPendingSignal.activationBar=(datetime)StringToInteger(s[k++]);
      gPendingSignal.direction=(int)StringToInteger(s[k++]);
      gPendingSignal.liquidityLevel=StringToDouble(s[k++]);
      gPendingSignal.liquidityScore=StringToDouble(s[k++]);
      gPendingSignal.buyFlowScore=StringToDouble(s[k++]);
      gPendingSignal.sellFlowScore=StringToDouble(s[k++]);
      gPendingSignal.combinedScore=StringToDouble(s[k++]);
      gPendingSignal.atr=StringToDouble(s[k++]);
      gPendingSignal.spread=StringToDouble(s[k++]);
      gPendingSignal.liquidityType=s[k++];
     }

   gExecutionPending=true;
   gExpectedPositions=gPendingPositionsBefore+1; // Evidencia auxiliar somente.
   gOrderSentTime=gPendingSentTime;
   LogEvent("PENDING_EXEC_RESTORED","IntentID="+gPendingIntentID+" | State="+ExecutionStateText(gExecutionState)+" | Sent="+TimeToString(gPendingSentTime,TIME_DATE|TIME_SECONDS));
   return true;
  }

void ClearPendingExecutionState(string reason)
  {
   string fn=PendingExecutionFileName();
   FileDelete(fn,FILE_COMMON); FileDelete(fn+".tmp",FILE_COMMON);
   ENUM_EXECUTION_CONFIRM_STATE keep=gExecutionState;
   ResetPendingExecutionState();
   gExecutionState=keep;
   if(InpVerboseLogs) LogEvent("PENDING_EXEC_CLEARED","Reason="+reason+" | FinalState="+ExecutionStateText(keep));
  }

bool PendingDealAlreadyProcessed(ulong dealTicket)
  {
   if(dealTicket==0) return true;
   for(int i=0;i<gPendingProcessedDealCount;i++)
      if(gPendingProcessedDeals[i]==dealTicket) return true;
   return false;
  }

bool FindOwnedPositionByIdentifier(long positionId,int direction,ulong &positionTicket,double &positionVolume)
  {
   positionTicket=0; positionVolume=0.0;
   if(positionId<=0) return false;
   for(int i=0;i<PositionsTotal();i++)
     {
      string sym=PositionGetSymbol(i);
      if(sym!=_Symbol) continue;
      if((ulong)PositionGetInteger(POSITION_MAGIC)!=InpMagicNumber) continue;
      if((long)PositionGetInteger(POSITION_IDENTIFIER)!=positionId) continue;
      ENUM_POSITION_TYPE pt=(ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE);
      if(direction>0 && pt!=POSITION_TYPE_BUY) continue;
      if(direction<0 && pt!=POSITION_TYPE_SELL) continue;
      positionTicket=(ulong)PositionGetInteger(POSITION_TICKET);
      positionVolume=PositionGetDouble(POSITION_VOLUME);
      return true;
     }
   return false;
  }

bool ConfirmKnownDeal(ulong dealTicket,int direction,ulong &positionTicket,double &fillPrice,double &fillVolume,long &positionId,ulong &orderTicket)
  {
   positionTicket=0; fillPrice=0.0; fillVolume=0.0; positionId=0; orderTicket=0;
   if(dealTicket==0 || !HistoryDealSelect(dealTicket)) return false;
   if(HistoryDealGetString(dealTicket,DEAL_SYMBOL)!=_Symbol) return false;
   if((ulong)HistoryDealGetInteger(dealTicket,DEAL_MAGIC)!=InpMagicNumber) return false;
   ENUM_DEAL_TYPE dt=(ENUM_DEAL_TYPE)HistoryDealGetInteger(dealTicket,DEAL_TYPE);
   if(direction>0 && dt!=DEAL_TYPE_BUY) return false;
   if(direction<0 && dt!=DEAL_TYPE_SELL) return false;
   ENUM_DEAL_ENTRY en=(ENUM_DEAL_ENTRY)HistoryDealGetInteger(dealTicket,DEAL_ENTRY);
   if(en!=DEAL_ENTRY_IN && en!=DEAL_ENTRY_INOUT) return false;

   fillPrice=HistoryDealGetDouble(dealTicket,DEAL_PRICE);
   fillVolume=HistoryDealGetDouble(dealTicket,DEAL_VOLUME);
   positionId=(long)HistoryDealGetInteger(dealTicket,DEAL_POSITION_ID);
   orderTicket=(ulong)HistoryDealGetInteger(dealTicket,DEAL_ORDER);
   if(fillPrice<=0.0 || fillVolume<=0.0 || positionId<=0) return false;

   double pv=0.0;
   FindOwnedPositionByIdentifier(positionId,direction,positionTicket,pv);
   return true;
  }

bool ConfirmTradeFill(ulong dealTicket,int direction,double requestedVolume,ulong &positionTicket,double &fillPrice,double &fillVolume,long &positionId)
  {
   ulong orderTicket=0;
   if(!ConfirmKnownDeal(dealTicket,direction,positionTicket,fillPrice,fillVolume,positionId,orderTicket)) return false;
   double step=SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_STEP); if(step<=0.0) step=0.0000001;
   if(fillVolume+step*0.5<requestedVolume && trade.ResultRetcode()!=TRADE_RETCODE_DONE_PARTIAL) return false;
   double pv=0.0;
   return FindOwnedPositionByIdentifier(positionId,direction,positionTicket,pv);
  }

bool ProcessPendingDealEvidence(ulong dealTicket,string method,bool asyncEvent)
  {
   if(!gExecutionPending || dealTicket==0 || PendingDealAlreadyProcessed(dealTicket)) return false;

   ulong positionTicket=0,dealOrder=0;
   double fillPrice=0.0,fillVolume=0.0;
   long positionId=0;
   if(!ConfirmKnownDeal(dealTicket,gPendingDirection,positionTicket,fillPrice,fillVolume,positionId,dealOrder))
     {
      if(asyncEvent)
         LogEvent("DEAL_EVENT_IGNORED","Deal="+StringFormat("%I64u",dealTicket)+" | IntentID="+gPendingIntentID+" | Reason=OWNERSHIP_OR_DIRECTION_MISMATCH");
      return false;
     }

   datetime dealTime=(datetime)HistoryDealGetInteger(dealTicket,DEAL_TIME);
   if(dealTime<gPendingSentTime-LUMPRO_EXEC_HISTORY_SAFETY_SEC)
     {
      if(asyncEvent)
         LogEvent("DEAL_EVENT_IGNORED","Deal="+StringFormat("%I64u",dealTicket)+" | IntentID="+gPendingIntentID+" | Reason=BEFORE_INTENT_WINDOW");
      return false;
     }

   if(gPendingOrderTicket>0 && dealOrder!=gPendingOrderTicket)
     {
      if(asyncEvent)
         LogEvent("DEAL_EVENT_IGNORED","Deal="+StringFormat("%I64u",dealTicket)+" | IntentID="+gPendingIntentID+" | Reason=ORDER_MISMATCH");
      return false;
     }

   if(gPendingMatchedPositionId>0 && positionId!=gPendingMatchedPositionId)
     {
      gExecutionState=EXEC_AMBIGUOUS;
      gPendingPrimaryFailureReason="MULTIPLE_POSITION_IDENTIFIERS";
      gLastPrimaryBlockReason="EXECUTION_RECONCILIATION_REQUIRED";
      PersistPendingExecutionState("AMBIGUOUS_POSITION_IDENTIFIER");
      LogEvent("RECONCILIATION_AMBIGUOUS","IntentID="+gPendingIntentID+" | ExistingPositionID="+StringFormat("%I64d",gPendingMatchedPositionId)+" | NewPositionID="+StringFormat("%I64d",positionId));
      return false;
     }

   double step=SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_STEP); if(step<=0.0) step=0.0000001;
   if(fillVolume>gPendingRequestedVolume+step*0.5 ||
      gPendingAccumulatedFillVolume+fillVolume>gPendingRequestedVolume+step*0.5)
     {
      if(asyncEvent)
         LogEvent("DEAL_EVENT_IGNORED","Deal="+StringFormat("%I64u",dealTicket)+" | IntentID="+gPendingIntentID+" | Reason=FILL_VOLUME_EXCEEDS_INTENT");
      return false;
     }

   if(gPendingProcessedDealCount<LUMPRO_MAX_PENDING_DEALS)
      gPendingProcessedDeals[gPendingProcessedDealCount++]=dealTicket;
   else
     {
      gExecutionState=EXEC_AMBIGUOUS;
      gPendingPrimaryFailureReason="PENDING_DEAL_SET_OVERFLOW";
      gLastPrimaryBlockReason="EXECUTION_RECONCILIATION_REQUIRED";
      PersistPendingExecutionState("DEAL_SET_OVERFLOW");
      LogEvent("RECONCILIATION_AMBIGUOUS","IntentID="+gPendingIntentID+" | Reason=PENDING_DEAL_SET_OVERFLOW");
      return false;
     }

   gPendingAccumulatedFillVolume+=fillVolume;
   gPendingWeightedFillValue+=fillPrice*fillVolume;
   gPendingMatchedPositionId=positionId;
   if(positionTicket>0) gPendingMatchedPositionTicket=positionTicket;
   gPendingLastMatchedDeal=dealTicket;
   gPendingEvidenceCount++;

   if(method=="DEAL_ADD")
     {
      gPendingAsyncDealId=dealTicket;
      gPendingAsyncPositionId=positionId;
     }
   if(StringFind(method,"RECONCILIATION")>=0 || StringFind(method,"HISTORY")>=0)
     {
      gPendingReconciledDealId=dealTicket;
      gPendingReconciledPositionId=positionId;
     }

   bool full=(gPendingAccumulatedFillVolume+step*0.5>=gPendingRequestedVolume);
   gExecutionState=(full?EXEC_AWAITING_EVIDENCE:EXEC_PARTIALLY_FILLED);
   PersistPendingExecutionState("DEAL_EVIDENCE_"+method);

   LogEvent(full?"DEAL_EVENT_MATCHED":"PARTIAL_FILL_CONFIRMED",
            "IntentID="+gPendingIntentID+
            " | Deal="+StringFormat("%I64u",dealTicket)+
            " | Order="+StringFormat("%I64u",dealOrder)+
            " | PositionID="+StringFormat("%I64d",positionId)+
            " | FillVolume="+DoubleToString(fillVolume,4)+
            " | Accumulated="+DoubleToString(gPendingAccumulatedFillVolume,4)+
            " | Requested="+DoubleToString(gPendingRequestedVolume,4)+
            " | Method="+method);
   return true;
  }

bool FinalizePendingExecution(string method,bool recovered)
  {
   if(!gExecutionPending || gPendingAccumulatedFillVolume<=0.0) return false;

   double fillVolume=gPendingAccumulatedFillVolume;
   double fillPrice=(fillVolume>0.0 ? gPendingWeightedFillValue/fillVolume : 0.0);
   if(fillPrice<=0.0) return false;

   ulong positionTicket=0;
   double positionVolume=0.0;
   bool positionFound=FindOwnedPositionByIdentifier(gPendingMatchedPositionId,gPendingDirection,positionTicket,positionVolume);
   if(positionFound) gPendingMatchedPositionTicket=positionTicket;

   ENUM_EXECUTION_CONFIRM_STATE before=gExecutionState;
   gExecutionState=(recovered?EXEC_RECOVERED_CONFIRMED:EXEC_CONFIRMED);
   gPendingReconciliationMethod=method;
   gPendingPrimaryFailureReason="";

   double point=SymbolInfoDouble(_Symbol,SYMBOL_POINT);
   double slippagePts=(point>0.0 && gPendingRequestedPrice>0.0 ? MathAbs(fillPrice-gPendingRequestedPrice)/point : 0.0);
   double tickValue=SymbolInfoDouble(_Symbol,SYMBOL_TRADE_TICK_VALUE);
   double tickSize=SymbolInfoDouble(_Symbol,SYMBOL_TRADE_TICK_SIZE);
   double slippageMoney=(tickValue>0.0 && tickSize>0.0 && gPendingRequestedPrice>0.0 ?
                         MathAbs(fillPrice-gPendingRequestedPrice)/tickSize*tickValue*fillVolume : 0.0);
   string action=(gPendingInitial?"INITIAL_ENTRY":"RECOVERY");
   string confirmEvent=(recovered?"RECONCILIATION_CONFIRMED":(method=="IMMEDIATE_RESULT"?"EXECUTION_IMMEDIATE_CONFIRMED":"EXECUTION_ASYNC_CONFIRMED"));
   long latencyMs=(long)MathMax(0.0,(double)(TimeCurrent()-gPendingSentTime)*1000.0);

   LUMPRO_WriteExecutionEx(gPendingRequestID,gPendingIntentID,action,
                           gPendingRequestedVolume,gPendingRequestedPrice,
                           gPendingRequestedSL,gPendingRequestedTP,
                           gPendingOrderCheckBool,gPendingOrderCheckRetcode,gPendingOrderCheckComment,
                           true,gPendingTradeRetcode,"EXECUTION_EVIDENCE_CONFIRMED",
                           fillPrice,fillVolume,gPendingLastMatchedDeal,gPendingMatchedPositionId,
                           slippagePts,slippageMoney,recovered?"RECOVERED_CONFIRMED":"EXECUTION_CONFIRMED",
                           ExecutionStateText(before),ExecutionStateText(gExecutionState),
                           gPendingOrderTicket,gPendingDealTicket,gPendingImmediatePrice,gPendingImmediateVolume,gPendingImmediatePositionId,
                           gPendingAsyncDealId,gPendingAsyncPositionId,
                           gPendingReconciledDealId,gPendingReconciledPositionId,
                           gPendingAccumulatedFillVolume,method,
                           positionFound?"DEAL_AND_POSITION_CONFIRMED":"DEAL_CONFIRMED_POSITION_NOT_OPEN",
                           latencyMs,gPendingEvidenceCount,"");

   gLastOrderFailureTime=0;
   gLastOrderFailurePrimaryReason="";
   if(gLastPrimaryBlockReason=="EXECUTION_RECONCILIATION_REQUIRED" ||
      gLastPrimaryBlockReason=="EXECUTION_POSTCONDITION_UNRESOLVED")
      gLastPrimaryBlockReason="";

   if(!positionFound)
     {
      // A execucao ocorreu, mas a posicao ja pode ter sido encerrada antes da reconciliacao.
      // Confirmamos a execucao sem fabricar um basket inexistente.
      LogEvent(confirmEvent,
               "IntentID="+gPendingIntentID+
               " | Deal="+StringFormat("%I64u",gPendingLastMatchedDeal)+
               " | PositionID="+StringFormat("%I64d",gPendingMatchedPositionId)+
               " | Result=DEAL_CONFIRMED_POSITION_ALREADY_CLOSED");
      gExpectedPositions=0; gOrderSentTime=0;
      RefreshBasketState();
      if(!gBasket.active)
        {
         if(gContract.active) ClearPersistedBasketState("CONFIRMED_EXECUTION_ALREADY_CLOSED");
         else gPersistenceState=PERSIST_NONE;
        }
      else
        {
         // Ha exposicao owned remanescente, mas a posicao correlacionada ja fechou:
         // nao promovemos persistencia sem reconciliar o basket remanescente.
         gPersistenceState=PERSIST_MISMATCH;
         gLastPrimaryBlockReason="EXECUTION_CONFIRMED_BASKET_RECONCILIATION_REQUIRED";
        }
      ClearPendingExecutionState("CONFIRMED_POSITION_ALREADY_CLOSED");
      return true;
     }

   if(gPendingInitial)
     {
      if(!FreezeBasketContractFromConfirmedL0(gPendingLastMatchedDeal,positionTicket,fillPrice,fillVolume))
        {
         gExecutionState=EXEC_UNRESOLVED;
         gPendingPrimaryFailureReason="L0_CONTRACT_FREEZE_FAILED";
         gPersistenceState=PERSIST_MISMATCH;
         gLastPrimaryBlockReason="L0_CONTRACT_FREEZE_FAILED";
         PersistPendingExecutionState("L0_CONTRACT_FREEZE_FAILED");
         return false;
        }
      LogEvent(confirmEvent,
               "RequestID="+gPendingRequestID+
               " | IntentID="+gPendingIntentID+
               " | Deal="+StringFormat("%I64u",gPendingLastMatchedDeal)+
               " | Position="+StringFormat("%I64u",positionTicket)+
               " | PositionID="+StringFormat("%I64d",gPendingMatchedPositionId)+
               " | Fill="+DoubleToString(fillPrice,_Digits)+
               " | Volume="+DoubleToString(fillVolume,4)+
               " | Method="+method);
     }
   else
     {
      if(!gContract.active)
        {
         gExecutionState=EXEC_UNRESOLVED;
         gPendingPrimaryFailureReason="RECOVERY_WITHOUT_CONTRACT";
         gPersistenceState=PERSIST_MISMATCH;
         gLastPrimaryBlockReason="RECOVERY_WITHOUT_CONTRACT";
         PersistPendingExecutionState("RECOVERY_WITHOUT_CONTRACT");
         return false;
        }

      // O RecoveryLevel somente avanca depois de evidencia real de fill.
      gContract.recoveryLevel++;
      gContract.lastRecovery=TimeCurrent();
      gBasket.recoveryLevel=gContract.recoveryLevel;
      gBasket.lastRecovery=gContract.lastRecovery;

      if(gPendingMatchedPositionId>0) LUMPRO_AddEconomicOwnedPositionId(gPendingMatchedPositionId);
      if(gPendingLastMatchedDeal>0) LUMPRO_RegisterDealEconomicOwnership(gPendingLastMatchedDeal);
      LUMPRO_UpdateBasketEconomicLedger(true,recovered?"RECOVERY_RECONCILED":"RECOVERY_CONFIRMED");
      LUMPRO_SetRecoveryRuntimeState(RECOVERY_CONFIRMED,"DEAL_CONFIRMED",false,"");
      LUMPRO_WriteRecoveryDecision("RECOVERY_DEAL_CONFIRMED","",(recovered?"RECONCILED":""),
                                   gContract.recoveryLevel,fillVolume,GetRecoveryDistancePrice(gSnap.atr));
      LogEvent(recovered?"RECONCILIATION_CONFIRMED":"RECOVERY_DEAL_CONFIRMED",
               "DecisionID="+gRecoveryDecisionID+
               " | RequestID="+gPendingRequestID+
               " | IntentID="+gPendingIntentID+
               " | Deal="+StringFormat("%I64u",gPendingLastMatchedDeal)+
               " | Position="+StringFormat("%I64u",positionTicket)+
               " | PositionID="+StringFormat("%I64d",gPendingMatchedPositionId)+
               " | Fill="+DoubleToString(fillPrice,_Digits)+
               " | Volume="+DoubleToString(fillVolume,4)+
               " | Level="+IntegerToString(gContract.recoveryLevel)+
               " | Method="+method);
      PersistBasketState(recovered?"RECOVERY_RECONCILED":"RECOVERY_CONFIRMED");
     }

   gExpectedPositions=0;
   gOrderSentTime=0;
   RefreshBasketState();
   LUMPRO_WriteBasketState(gPendingInitial?(recovered?"L0_RECONCILED":"L0_CONFIRMED"):(recovered?"RECOVERY_RECONCILED":"RECOVERY_CONFIRMED"));
   LUMPRO_WriteRiskState(gPendingInitial?(recovered?"L0_RECONCILED":"L0_CONFIRMED"):(recovered?"RECOVERY_RECONCILED":"RECOVERY_CONFIRMED"));

   bool wasInitial=gPendingInitial;
   ClearPendingExecutionState(recovered?"RECONCILIATION_CONFIRMED":"EXECUTION_CONFIRMED");

   if(gBasket.active && !ApplyCatastrophicBrokerProtection(wasInitial?"L0_FILL":"RECOVERY_FILL"))
     {
      gCatastrophicProtectionFailed=true;
      gContract.catastrophicConfirmed=false;
      PersistBasketState("CATASTROPHIC_FAILED");
      if(CfgCatastrophicRequired())
        {
         gLastPrimaryBlockReason="CATASTROPHIC_PROTECTION_FAILED";
         LogEvent("CATASTROPHIC_PROTECTION_FAILED","Action=DEFENSIVE_EXIT");
         CloseAllBasketPositions("CATASTROPHIC_PROTECTION_FAILED");
        }
     }
   return true;
  }

bool ReconcilePendingExecution(string trigger)
  {
   if(!gExecutionPending) return false;
   datetime now=TimeCurrent();
   bool wasFinalUnresolved=(gExecutionState==EXEC_UNRESOLVED);
   bool firstReconcile=(gPendingReconciliationStarted==0);
   if(gPendingReconciliationID=="")
      gPendingReconciliationID="RECON_"+gPendingIntentID+"_"+IntegerToString((int)now);
   if(firstReconcile) gPendingReconciliationStarted=now;
   gPendingLastReconcileAttempt=now;
   gPendingReconciliationMethod="HISTORY_POSITIONS";
   if(gExecutionState!=EXEC_AMBIGUOUS) gExecutionState=EXEC_RECONCILIATION_REQUIRED;
   gLastPrimaryBlockReason="EXECUTION_RECONCILIATION_REQUIRED";

   if(firstReconcile && trigger!="RESOLVE_PENDING")
      LogEvent("RECONCILIATION_STARTED",
               "ReconciliationID="+gPendingReconciliationID+
               " | IntentID="+gPendingIntentID+
               " | Trigger="+trigger+
               " | Sent="+TimeToString(gPendingSentTime,TIME_DATE|TIME_SECONDS));

   datetime from=gPendingSentTime-LUMPRO_EXEC_HISTORY_SAFETY_SEC;
   if(from<0) from=0;
   datetime to=gPendingSentTime+LUMPRO_EXEC_RECONCILE_WINDOW_SEC;
   if(to>now) to=now;
   if(!HistorySelect(from,to))
     {
      gPendingPrimaryFailureReason="HISTORY_SELECT_FAILED";
      if((now-gPendingSentTime)>=LUMPRO_EXEC_RECONCILE_WINDOW_SEC)
        {
         ENUM_EXECUTION_CONFIRM_STATE before=gExecutionState;
         gExecutionState=EXEC_UNRESOLVED;
         gPersistenceState=PERSIST_MISMATCH;
         gLastPrimaryBlockReason="EXECUTION_FINAL_UNRESOLVED";
         long latencyMs=(long)MathMax(0.0,(double)(now-gPendingSentTime)*1000.0);
         string action=(gPendingInitial?"INITIAL_ENTRY":"RECOVERY");
         LUMPRO_WriteExecutionEx(gPendingRequestID,gPendingIntentID,action,
                                 gPendingRequestedVolume,gPendingRequestedPrice,
                                 gPendingRequestedSL,gPendingRequestedTP,
                                 gPendingOrderCheckBool,gPendingOrderCheckRetcode,gPendingOrderCheckComment,
                                 true,gPendingTradeRetcode,"HISTORY_SELECT_FAILED",
                                 0.0,0.0,0,0,0.0,0.0,"EXECUTION_FINAL_UNRESOLVED",
                                 ExecutionStateText(before),ExecutionStateText(gExecutionState),
                                 gPendingOrderTicket,gPendingDealTicket,gPendingImmediatePrice,gPendingImmediateVolume,gPendingImmediatePositionId,
                                 gPendingAsyncDealId,gPendingAsyncPositionId,
                                 gPendingReconciledDealId,gPendingReconciledPositionId,
                                 gPendingAccumulatedFillVolume,"HISTORY_POSITIONS","HISTORY_SELECT_FAILED",
                                 latencyMs,gPendingEvidenceCount,gPendingPrimaryFailureReason);
         LogEvent("RECONCILIATION_FAILED",
                  "IntentID="+gPendingIntentID+" | Reason=HISTORY_SELECT_FAILED | Result=PERSIST_MISMATCH");
        }
      PersistPendingExecutionState("RECONCILIATION_HISTORY_SELECT_FAILED");
      return false;
     }

   ulong candidates[LUMPRO_MAX_PENDING_DEALS];
   int candidateCount=0;
   long uniquePositionId=0;
   ulong uniqueOrder=0;
   bool ambiguous=false;
   int total=HistoryDealsTotal();
   for(int i=0;i<total;i++)
     {
      ulong d=HistoryDealGetTicket(i);
      if(d==0 || PendingDealAlreadyProcessed(d)) continue;
      if(HistoryDealGetString(d,DEAL_SYMBOL)!=_Symbol) continue;
      if((ulong)HistoryDealGetInteger(d,DEAL_MAGIC)!=InpMagicNumber) continue;
      ENUM_DEAL_TYPE dt=(ENUM_DEAL_TYPE)HistoryDealGetInteger(d,DEAL_TYPE);
      if(gPendingDirection>0 && dt!=DEAL_TYPE_BUY) continue;
      if(gPendingDirection<0 && dt!=DEAL_TYPE_SELL) continue;
      ENUM_DEAL_ENTRY en=(ENUM_DEAL_ENTRY)HistoryDealGetInteger(d,DEAL_ENTRY);
      if(en!=DEAL_ENTRY_IN && en!=DEAL_ENTRY_INOUT) continue;
      datetime t=(datetime)HistoryDealGetInteger(d,DEAL_TIME);
      if(t<from || t>to) continue;

      ulong ord=(ulong)HistoryDealGetInteger(d,DEAL_ORDER);
      long pid=(long)HistoryDealGetInteger(d,DEAL_POSITION_ID);
      if(gPendingOrderTicket>0 && ord!=gPendingOrderTicket) continue;
      if(gPendingMatchedPositionId>0 && pid!=gPendingMatchedPositionId) continue;

      if(gPendingOrderTicket==0 && gPendingMatchedPositionId==0)
        {
         if(uniquePositionId==0) uniquePositionId=pid;
         else if(pid>0 && uniquePositionId!=pid) ambiguous=true;
         if(uniqueOrder==0) uniqueOrder=ord;
         else if(ord>0 && uniqueOrder!=ord) ambiguous=true;
        }

      if(candidateCount<LUMPRO_MAX_PENDING_DEALS) candidates[candidateCount++]=d;
      else ambiguous=true;
     }

   if(ambiguous)
     {
      gExecutionState=EXEC_AMBIGUOUS;
      gPendingPrimaryFailureReason="MULTIPLE_CORRELATION_CANDIDATES";
      gLastPrimaryBlockReason="EXECUTION_RECONCILIATION_REQUIRED";
      PersistPendingExecutionState("RECONCILIATION_AMBIGUOUS");
      LogEvent("RECONCILIATION_AMBIGUOUS",
               "ReconciliationID="+gPendingReconciliationID+
               " | IntentID="+gPendingIntentID+
               " | EvidenceCount="+IntegerToString(candidateCount));
      return false;
     }

   for(int i=0;i<candidateCount;i++)
     {
      ulong d=candidates[i];
      if(ProcessPendingDealEvidence(d,"RECONCILIATION_HISTORY",false))
        LogEvent("RECONCILIATION_DEAL_FOUND",
                 "ReconciliationID="+gPendingReconciliationID+
                 " | IntentID="+gPendingIntentID+
                 " | Deal="+StringFormat("%I64u",d));
     }

   double step=SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_STEP); if(step<=0.0) step=0.0000001;
   bool full=(gPendingAccumulatedFillVolume+step*0.5>=gPendingRequestedVolume);
   bool deadline=(now-gPendingSentTime>=LUMPRO_EXEC_RECONCILE_WINDOW_SEC);

   if(gPendingAccumulatedFillVolume>0.0)
     {
      ulong pt=0; double pv=0.0;
      bool pos=FindOwnedPositionByIdentifier(gPendingMatchedPositionId,gPendingDirection,pt,pv);
      if(pos)
         {
          gPendingMatchedPositionTicket=pt;
          LogEvent("RECONCILIATION_POSITION_FOUND",
                   "ReconciliationID="+gPendingReconciliationID+
                   " | Position="+StringFormat("%I64u",pt)+
                   " | PositionID="+StringFormat("%I64d",gPendingMatchedPositionId)+
                   " | Volume="+DoubleToString(pv,4));
         }

      if(full) return FinalizePendingExecution("HISTORY_POSITIONS",true);
      if(deadline)
        {
         // Partial fill real: confirma apenas o volume efetivamente executado.
         gExecutionState=EXEC_PARTIALLY_FILLED;
         LogEvent("PARTIAL_FILL_CONFIRMED",
                  "IntentID="+gPendingIntentID+
                  " | Requested="+DoubleToString(gPendingRequestedVolume,4)+
                  " | Executed="+DoubleToString(gPendingAccumulatedFillVolume,4)+
                  " | FinalPartial=true");
         return FinalizePendingExecution("HISTORY_POSITIONS_PARTIAL_FINAL",true);
        }

      PersistPendingExecutionState("RECONCILIATION_PARTIAL_WAIT");
      return false;
     }

   if(deadline)
     {
      ENUM_EXECUTION_CONFIRM_STATE before=(wasFinalUnresolved?EXEC_UNRESOLVED:gExecutionState);
      gExecutionState=EXEC_UNRESOLVED;
      gPendingPrimaryFailureReason="NO_UNEQUIVOCAL_EXECUTION_EVIDENCE";
      gLastPrimaryBlockReason="EXECUTION_FINAL_UNRESOLVED";
      gPersistenceState=PERSIST_MISMATCH;

      if(!wasFinalUnresolved)
        {
         long latencyMs=(long)MathMax(0.0,(double)(now-gPendingSentTime)*1000.0);
         string action=(gPendingInitial?"INITIAL_ENTRY":"RECOVERY");
         LUMPRO_WriteExecutionEx(gPendingRequestID,gPendingIntentID,action,
                                 gPendingRequestedVolume,gPendingRequestedPrice,
                                 gPendingRequestedSL,gPendingRequestedTP,
                                 gPendingOrderCheckBool,gPendingOrderCheckRetcode,gPendingOrderCheckComment,
                                 true,gPendingTradeRetcode,"RECONCILIATION_EXHAUSTED",
                                 0.0,0.0,0,0,0.0,0.0,"EXECUTION_FINAL_UNRESOLVED",
                                 ExecutionStateText(before),ExecutionStateText(gExecutionState),
                                 gPendingOrderTicket,gPendingDealTicket,gPendingImmediatePrice,gPendingImmediateVolume,gPendingImmediatePositionId,
                                 gPendingAsyncDealId,gPendingAsyncPositionId,
                                 gPendingReconciledDealId,gPendingReconciledPositionId,
                                 gPendingAccumulatedFillVolume,"HISTORY_POSITIONS","NO_EVIDENCE",
                                 latencyMs,gPendingEvidenceCount,gPendingPrimaryFailureReason);
         PersistPendingExecutionState("EXECUTION_FINAL_UNRESOLVED");
         LogEvent("EXECUTION_FINAL_UNRESOLVED",
                  "ReconciliationID="+gPendingReconciliationID+
                  " | IntentID="+gPendingIntentID+
                  " | EvidenceCount="+IntegerToString(gPendingEvidenceCount)+
                  " | Result=PERSIST_MISMATCH");
        }
      // Mantem pending vivo para autorrecuperacao tardia, sem spam.
      return false;
     }

   PersistPendingExecutionState("RECONCILIATION_WAITING");
   return false;
  }

void MarkExecutionPending(bool initial,int direction,int positionsBefore,double requestedVolume,ulong dealTicket,ulong orderTicket,double immediatePrice,double immediateVolume,const SignalContext &sig)
  {
   // O caller preenche identidade/preflight antes de entrar aqui.
   string keepIntent=gPendingIntentID;
   string keepRequest=gPendingRequestID;
   double keepReqPrice=gPendingRequestedPrice;
   double keepReqSL=gPendingRequestedSL;
   double keepReqTP=gPendingRequestedTP;
   uint keepTradeRetcode=gPendingTradeRetcode;
   bool keepCheckBool=gPendingOrderCheckBool;
   uint keepCheckRetcode=gPendingOrderCheckRetcode;
   string keepCheckComment=gPendingOrderCheckComment;

   ResetPendingExecutionState();
   gPendingIntentID=keepIntent;
   gPendingRequestID=keepRequest;
   gPendingRequestedPrice=keepReqPrice;
   gPendingRequestedSL=keepReqSL;
   gPendingRequestedTP=keepReqTP;
   gPendingTradeRetcode=keepTradeRetcode;
   gPendingOrderCheckBool=keepCheckBool;
   gPendingOrderCheckRetcode=keepCheckRetcode;
   gPendingOrderCheckComment=keepCheckComment;
   gExecutionPending=true;
   gExecutionState=EXEC_SERVER_ACCEPTED;
   gPendingInitial=initial;
   gPendingDirection=direction;
   gPendingPositionsBefore=positionsBefore;
   gPendingExpectedRecoveryLevel=(initial?0:gBasket.recoveryLevel+1);
   gPendingRequestedVolume=requestedVolume;
   gPendingSentTime=TimeCurrent();
   gPendingDealTicket=dealTicket;
   gPendingOrderTicket=orderTicket;
   gPendingImmediatePrice=immediatePrice;
   gPendingImmediateVolume=immediateVolume;
   gPendingSignal=sig;
   gExpectedPositions=positionsBefore+1; // somente evidencia auxiliar em hedging.
   gOrderSentTime=gPendingSentTime;

   if(dealTicket>0 && HistoryDealSelect(dealTicket))
      gPendingImmediatePositionId=(long)HistoryDealGetInteger(dealTicket,DEAL_POSITION_ID);

   LogEvent("EXECUTION_SERVER_ACCEPTED",
            "RequestID="+gPendingRequestID+
            " | IntentID="+gPendingIntentID+
            " | Deal="+StringFormat("%I64u",dealTicket)+
            " | Order="+StringFormat("%I64u",orderTicket)+
            " | ImmediatePrice="+DoubleToString(immediatePrice,_Digits)+
            " | ImmediateVolume="+DoubleToString(immediateVolume,4));

   gExecutionState=EXEC_AWAITING_EVIDENCE;
   PersistPendingExecutionState("SERVER_ACCEPTED");
   LogEvent("EXECUTION_PENDING",
            "RequestID="+gPendingRequestID+
            " | IntentID="+gPendingIntentID+
            " | State="+ExecutionStateText(gExecutionState));
  }

bool FreezeBasketContractFromConfirmedL0(ulong dealTicket,ulong positionTicket,double fillPrice,double fillVolume)
  {
   if(gContract.active) return true;
   ResetContract(gContract);
   gContract.active=true;
   long pid=0; if(PositionSelectByTicket(positionTicket)) pid=(long)PositionGetInteger(POSITION_IDENTIFIER);
   gContract.basketId=(pid>0 ? (ulong)pid : (ulong)TimeCurrent());
   gContract.accountLogin=(long)AccountInfoInteger(ACCOUNT_LOGIN); gContract.server=AccountInfoString(ACCOUNT_SERVER); gContract.symbol=_Symbol; gContract.magic=InpMagicNumber;
   gContract.eaVersion=LUMPRO_EA_VERSION; gContract.configHash=gCurrentConfigHash;
   gContract.initialDirection=(gPendingDirection>0?POSITION_TYPE_BUY:POSITION_TYPE_SELL); gContract.initialFillPrice=fillPrice; gContract.initialFillTime=TimeCurrent();
   if(dealTicket>0 && HistoryDealSelect(dealTicket)) gContract.initialFillTime=(datetime)HistoryDealGetInteger(dealTicket,DEAL_TIME);
   gContract.gridMode=InpRecoveryGridMode; gContract.gridDistancePoints=InpGridDistancePoints; gContract.gridATRMultiplier=InpGridATRMultiplier; gContract.gridMinPoints=InpGridMinPoints; gContract.gridMaxPoints=InpGridMaxPoints;
   gContract.multiplier=InpMultiplier; gContract.maxRecoveryLevels=InpMaxRecoveryLevels; gContract.basketStopMode=InpBasketStopMode;
   if(InpBasketStopMode==BASKET_STOP_EQUITY_PERCENT) { gContract.basketStopConfiguredValue=InpBasketStopPercent; gContract.basketRiskBudgetMoney=AccountInfoDouble(ACCOUNT_EQUITY)*InpBasketStopPercent/100.0; }
   else if(InpBasketStopMode==BASKET_STOP_MONEY) { gContract.basketStopConfiguredValue=InpBasketStopMoney; gContract.basketRiskBudgetMoney=InpBasketStopMoney; }
   else if(InpBasketStopMode==BASKET_STOP_POINTS_FROM_WORST) { gContract.basketStopConfiguredValue=InpBasketStopPoints; gContract.basketRiskBudgetMoney=0.0; }
   else { gContract.basketStopConfiguredValue=0.0; gContract.basketRiskBudgetMoney=0.0; }
   gContract.recoveryRiskCapMode=InpRecoveryRiskCapMode; gContract.recoveryRiskCapPercent=InpRecoveryRiskCapPercent;
   gContract.recoveryRiskCapMoney=(InpRecoveryRiskCapMode==RECOVERY_RISK_CAP_EQUITY_PERCENT ? AccountInfoDouble(ACCOUNT_EQUITY)*InpRecoveryRiskCapPercent/100.0 : InpRecoveryRiskCapMoney);
   gContract.maxBasketVolume=InpMaxBasketVolume; gContract.minStopRoomGrids=InpMinStopRoomGrids; gContract.minMarginLevelPct=InpMinMarginLevelPct; gContract.maxSpreadATRPercent=InpMaxSpreadATRPercent;
   bool emergencyBrokerScope=(InpEmergencyProtectionEnabled &&
                              (InpEmergencyMode==EMERGENCY_ACCOUNT_EQUITY || InpEmergencyMode==EMERGENCY_EQUITY_OR_MARGIN));
   gContract.catastrophicRequired=(emergencyBrokerScope && InpRequireCatastrophicBrokerStop);
   gContract.profitManagementMode=InpProfitManagementMode; gContract.singleProfitTargetMoney=InpSingleProfitTargetMoney; gContract.basketProfitTargetMoney=InpBasketProfitTargetMoney;
   gContract.preTargetProtectionEnabled=(InpProfitManagementMode==PROFIT_TARGET_TRAILING ? false : InpPreTargetProtectionEnabled);
   gContract.preTargetActivationSingleMoney=InpPreTargetActivationSingleMoney;
   gContract.preTargetActivationBasketMoney=InpPreTargetActivationBasketMoney;
   gContract.preTargetDistanceSingleMoney=InpPreTargetDistanceSingleMoney;
   gContract.preTargetDistanceBasketMoney=InpPreTargetDistanceBasketMoney;
   gContract.initialTPPoints=InpInitialTPPoints; gContract.basketTPPoints=InpBasketTPPoints; gContract.useElasticTP=false; gContract.trailUnit=InpTrailUnit;
   gContract.useDynamicTrailing=(InpProfitManagementMode!=PROFIT_TAKE_PROFIT); gContract.trailActivationPoints=InpTrailingActivationPoints; gContract.trailingPoints=InpTrailingPoints; gContract.trailingStepPoints=InpTrailingStepPoints;
   gContract.useBasketDynamicTrailing=(InpProfitManagementMode!=PROFIT_TAKE_PROFIT); gContract.basketTrailActivationPoints=InpBasketTrailActivationPoints; gContract.basketTrailingPoints=InpBasketTrailingPoints; gContract.basketTrailingStepPoints=InpBasketTrailingStepPoints;
   gContract.minLockPoints=InpMinLockPoints; gContract.trailActivationMoney=InpTrailActivationMoney; gContract.trailDistanceMoney=InpTrailDistanceMoney; gContract.trailStepMoney=InpTrailStepMoney;
   gContract.basketTrailActivationMoney=InpBasketTrailActivationMoney; gContract.basketTrailDistanceMoney=InpBasketTrailDistanceMoney; gContract.basketTrailStepMoney=InpBasketTrailStepMoney; gContract.minLockMoney=InpMinLockMoney;
   gContract.trailMinDistancePoints=InpTrailMinDistancePoints; gContract.deviationPoints=InpDeviationPoints; gContract.fillingMode=gFillingMode;
   gContract.useNewsFilter=InpUseNewsFilter; gContract.minutesBeforeNews=InpMinutesBeforeNews; gContract.minutesAfterNews=InpMinutesAfterNews; gContract.minNewsImportance=InpMinNewsImportance;
   gContract.useSessionFilter=InpUseSessionFilter; gContract.blockMinutesAfterOpen=InpBlockMinutesAfterOpen; gContract.blockMinutesBeforeClose=InpBlockMinutesBeforeClose;
   gContract.forceCloseBeforeSessionEnd=InpForceCloseBeforeSessionEnd; gContract.forceCloseMinutesBefore=InpForceCloseMinutesBefore; gContract.useMarketWindowFilter=InpUseMarketWindowFilter; gContract.blackoutWindowsGMT=InpBlackoutWindowsGMT; gContract.testerAllowNewsBypass=InpTesterAllowNewsBypass; gContract.recoveryShockATRMultiplier=InpRecoveryShockATRMultiplier; gContract.estimatedExitCostPerLotFallback=InpEstimatedExitCostPerLotFallback;
   gContract.recoveryLevel=0; gContract.basketStart=gContract.initialFillTime; gContract.lastRecovery=0; gContract.peakProfit=0.0; gContract.thesisState=RECOVERY_THESIS_VALID; gContract.thesisConfirmCount=0; gContract.peakNetMoney=0.0; gContract.moneyFloor=0.0; gContract.lastCommittedMoneyPeak=0.0; gContract.moneyTrailActive=false;
   gBasket.basketId=gContract.basketId; gBasket.recoveryLevel=0; gBasket.basketStart=gContract.basketStart;
   LUMPRO_ResetProfitLifecycleForNewBasket();
   if(pid>0) LUMPRO_AddEconomicOwnedPositionId(pid);
   if(dealTicket>0) LUMPRO_RegisterDealEconomicOwnership(dealTicket);
   LUMPRO_UpdateBasketEconomicLedger(true,"BASKET_CREATED");
   gLastSignal=gPendingSignal;
   LogEvent("BASKET_CREATED","BasketId="+StringFormat("%I64u",gContract.basketId)+" | Direction="+(gContract.initialDirection==POSITION_TYPE_BUY?"BUY":"SELL")+" | Fill="+DoubleToString(fillPrice,_Digits)+" | Volume="+DoubleToString(fillVolume,2)+" | ConfigHash="+gContract.configHash);
   LogEvent("BASKET_CONTRACT_FROZEN","ConfigHash="+gContract.configHash+" | Fill="+DoubleToString(fillPrice,_Digits)+" | Volume="+DoubleToString(fillVolume,2)+" | Deal="+StringFormat("%I64u",dealTicket));
   if(!PersistBasketState("L0_CONFIRMED")) { gPersistenceState=PERSIST_MISMATCH; return false; }
   return true;
  }

void ResolvePendingExecution()
  {
   if(!gExecutionPending) return;

   // Fast path: deal conhecido no retorno imediato.
   if(gPendingDealTicket>0 && !PendingDealAlreadyProcessed(gPendingDealTicket))
     {
      if(ProcessPendingDealEvidence(gPendingDealTicket,"IMMEDIATE_RESULT",false))
        {
         double step=SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_STEP); if(step<=0.0) step=0.0000001;
         if(gPendingAccumulatedFillVolume+step*0.5>=gPendingRequestedVolume)
           {
            FinalizePendingExecution("IMMEDIATE_RESULT",false);
            return;
           }
        }
     }

   datetime now=TimeCurrent();
   long elapsed=(long)(now-gPendingSentTime);
   if(elapsed<=LUMPRO_EXEC_CONFIRM_WINDOW_SEC)
      return;

   if(gExecutionState==EXEC_UNRESOLVED)
     {
      if(gPendingLastReconcileAttempt==0 ||
         (now-gPendingLastReconcileAttempt)>=LUMPRO_EXEC_RETRY_SEC)
         ReconcilePendingExecution("LATE_EVIDENCE_RETRY");
      return;
     }

   // Regra P0: timeout inicia reconciliacao; nao cria mismatch automaticamente.
   if(gExecutionState!=EXEC_RECONCILIATION_REQUIRED &&
      gExecutionState!=EXEC_AMBIGUOUS &&
      gExecutionState!=EXEC_PARTIALLY_FILLED)
     {
      ENUM_EXECUTION_CONFIRM_STATE before=gExecutionState;
      gExecutionState=EXEC_RECONCILIATION_REQUIRED;
      gPendingReconciliationStarted=now;
      if(gPendingReconciliationID=="")
         gPendingReconciliationID="RECON_"+gPendingIntentID+"_"+IntegerToString((int)now);
      gLastPrimaryBlockReason="EXECUTION_RECONCILIATION_REQUIRED";
      PersistPendingExecutionState("CONFIRMATION_WINDOW_EXPIRED");

      string action=(gPendingInitial?"INITIAL_ENTRY":"RECOVERY");
      LUMPRO_WriteExecutionEx(gPendingRequestID,gPendingIntentID,action,
                              gPendingRequestedVolume,gPendingRequestedPrice,
                              gPendingRequestedSL,gPendingRequestedTP,
                              gPendingOrderCheckBool,gPendingOrderCheckRetcode,gPendingOrderCheckComment,
                              true,gPendingTradeRetcode,"CONFIRMATION_WINDOW_EXPIRED",
                              0.0,gPendingAccumulatedFillVolume,gPendingLastMatchedDeal,gPendingMatchedPositionId,
                              0.0,0.0,"RECONCILIATION_REQUIRED",
                              ExecutionStateText(before),ExecutionStateText(gExecutionState),
                              gPendingOrderTicket,gPendingDealTicket,gPendingImmediatePrice,gPendingImmediateVolume,gPendingImmediatePositionId,
                              gPendingAsyncDealId,gPendingAsyncPositionId,
                              gPendingReconciledDealId,gPendingReconciledPositionId,
                              gPendingAccumulatedFillVolume,"PENDING","STARTED",
                              elapsed*1000,gPendingEvidenceCount,"");
      LogEvent("RECONCILIATION_STARTED",
               "ReconciliationID="+gPendingReconciliationID+
               " | RequestID="+gPendingRequestID+
               " | IntentID="+gPendingIntentID+
               " | Reason=CONFIRMATION_WINDOW_EXPIRED");
     }

   if(gExecutionState==EXEC_AMBIGUOUS)
      {
       // Mantem fail-safe. Tenta novamente apenas ate a janela final para permitir
       // que ordem/position identifiers posteriores desambiguem o caso.
       if(elapsed>=LUMPRO_EXEC_RECONCILE_WINDOW_SEC)
         {
          ENUM_EXECUTION_CONFIRM_STATE before=EXEC_AMBIGUOUS;
          gExecutionState=EXEC_UNRESOLVED;
          gPendingPrimaryFailureReason="AMBIGUOUS_EXECUTION";
          gLastPrimaryBlockReason="EXECUTION_FINAL_UNRESOLVED";
          gPersistenceState=PERSIST_MISMATCH;
          string action=(gPendingInitial?"INITIAL_ENTRY":"RECOVERY");
          LUMPRO_WriteExecutionEx(gPendingRequestID,gPendingIntentID,action,
                                  gPendingRequestedVolume,gPendingRequestedPrice,
                                  gPendingRequestedSL,gPendingRequestedTP,
                                  gPendingOrderCheckBool,gPendingOrderCheckRetcode,gPendingOrderCheckComment,
                                  true,gPendingTradeRetcode,"AMBIGUOUS_EXECUTION",
                                  0.0,gPendingAccumulatedFillVolume,gPendingLastMatchedDeal,gPendingMatchedPositionId,
                                  0.0,0.0,"EXECUTION_FINAL_UNRESOLVED",
                                  ExecutionStateText(before),ExecutionStateText(gExecutionState),
                                  gPendingOrderTicket,gPendingDealTicket,gPendingImmediatePrice,gPendingImmediateVolume,gPendingImmediatePositionId,
                                  gPendingAsyncDealId,gPendingAsyncPositionId,
                                  gPendingReconciledDealId,gPendingReconciledPositionId,
                                  gPendingAccumulatedFillVolume,"HISTORY_POSITIONS","AMBIGUOUS",
                                  elapsed*1000,gPendingEvidenceCount,gPendingPrimaryFailureReason);
          PersistPendingExecutionState("AMBIGUOUS_FINAL");
          LogEvent("EXECUTION_FINAL_UNRESOLVED",
                   "IntentID="+gPendingIntentID+" | Reason=AMBIGUOUS_EXECUTION");
          // Mantem pending para nova tentativa de reconciliacao; fail-safe bloqueia exposicao.
          return;
         }
      }

   if(gPendingLastReconcileAttempt==0 ||
      (now-gPendingLastReconcileAttempt)>=LUMPRO_EXEC_RETRY_SEC)
      ReconcilePendingExecution("RESOLVE_PENDING");
  }


void RecoverPendingExecutionAfterRestart()
  {
   if(!gExecutionPending) return;

   ENUM_EXECUTION_CONFIRM_STATE previous=gExecutionState;
   if(gExecutionState!=EXEC_AMBIGUOUS && gExecutionState!=EXEC_PARTIALLY_FILLED)
      gExecutionState=EXEC_RECONCILIATION_REQUIRED;
   if(gPendingReconciliationID=="")
      gPendingReconciliationID="RECON_RESTART_"+gPendingIntentID+"_"+IntegerToString((int)TimeCurrent());
   if(gPendingReconciliationStarted==0) gPendingReconciliationStarted=TimeCurrent();
   gLastPrimaryBlockReason="EXECUTION_RECONCILIATION_REQUIRED";

   LogEvent("RECONCILIATION_ATTEMPT",
            "Trigger=RESTART | IntentID="+gPendingIntentID+
            " | PreviousState="+ExecutionStateText(previous)+
            " | CurrentState="+ExecutionStateText(gExecutionState)+
            " | ReconciliationID="+gPendingReconciliationID+
            " | Action=DO_NOT_RESEND_ORDER");
   PersistPendingExecutionState("RESTART_RECONCILIATION");
   ReconcilePendingExecution("RESTART");
  }

bool ReconcileBasketStateAfterRestart()
  {
   RefreshBasketState();
   // Pending execution possui reconciliador proprio. Nao promover ownership por inferencia.
   if(gExecutionPending)
     {
      gLastPrimaryBlockReason="EXECUTION_RECONCILIATION_REQUIRED";
      LogEvent("STATE_RECONCILIATION_DEFERRED",
               "Reason=EXECUTION_PENDING | State="+ExecutionStateText(gExecutionState)+
               " | IntentID="+gPendingIntentID);
      return false;
     }
   if(LUMPRO_PersistenceBlocksTrading()) return false;
   int startupOwnedOrders=LUMPRO_CurrentOwnedOrdersCount();
   if(startupOwnedOrders>0)
     {
      gPersistenceState=PERSIST_EXECUTION_AMBIGUOUS;
      gLastPrimaryBlockReason="OWNED_ORDER_RECONCILIATION_REQUIRED";
      LogEvent("STATE_RECONCILIATION_DEFERRED",
               "Reason=OWNED_ORDERS_PRESENT | OwnedOrders="+IntegerToString(startupOwnedOrders)+" | Action=DO_NOT_CLEAR_PERSISTENCE");
      return false;
     }
   if(!gContract.active)
     {
      if(gBasket.active)
        {
         gPersistenceState=PERSIST_POSITION_MISMATCH;
         gLastPrimaryBlockReason="OPEN_POSITIONS_WITHOUT_CONTRACT";
         LogEvent("STATE_MISMATCH","Reason=OPEN_POSITIONS_WITHOUT_CONTRACT");
         return false;
        }
      return true;
     }
   if(gContract.accountLogin!=(long)AccountInfoInteger(ACCOUNT_LOGIN) ||
      gContract.server!=AccountInfoString(ACCOUNT_SERVER) ||
      gContract.symbol!=_Symbol || gContract.magic!=InpMagicNumber)
     {
      gPersistenceState=PERSIST_IDENTITY_MISMATCH;
      gLastPrimaryBlockReason="IDENTITY_MISMATCH";
      LogEvent("STATE_MISMATCH","Reason=IDENTITY_MISMATCH");
      return false;
     }

   // Broker/current reality vence persistencia. Se o basket fechou offline,
   // reconciliar deals antes de limpar o arquivo; nunca usar FinalNet=0 placeholder.
   if(!gBasket.active)
     {
      if(gEconomicOwnedPositionCount<=0)
        {
         if(gContract.basketId>0) LUMPRO_AddEconomicOwnedPositionId((long)gContract.basketId);
         for(int i=0;i<gLegCount;i++) if(gLegs[i].positionId>0) LUMPRO_AddEconomicOwnedPositionId(gLegs[i].positionId);
        }
      gBasketExitReason=(gBasketExitReason!=""?gBasketExitReason:"BROKER_CLOSE_WHILE_OFFLINE");
      gBasketExitAuthority=LUMPRO_ExitAuthorityForReason(GetLatestOwnExitReason());
      if(gBasketExitAuthority=="BROKER_OR_EXTERNAL" && gProfitTargetReached) gBasketExitAuthority="PROFIT_MANAGEMENT";
      if(!LUMPRO_ReconcileFinalEconomicNet("RESTART_NO_OPEN_POSITIONS"))
        {
         gBasketReconciliationPending=true;
         gLastPrimaryBlockReason="BASKET_RECONCILIATION_PENDING";
         LogEvent("BASKET_RECONCILIATION_PENDING","Trigger=RESTART | Action=KEEP_PERSISTENCE_AND_BLOCK_NEW_BASKET");
         return false;
        }
      long duration=(gContract.basketStart>0?(long)(TimeCurrent()-gContract.basketStart):0);
      CsvBasketRow(gBasketExitReason,gEconomicLedger.finalEconomicNet,duration,MathMax(1,gContract.maxRecoveryReached+1));
      LogEvent("BASKET_RECONCILIATION_CONFIRMED","Trigger=RESTART | FinalEconomicNet="+DoubleToString(gEconomicLedger.finalEconomicNet,2));
      ClearPersistedBasketState("RESTART_CLOSED_BASKET_RECONCILED");
      LUMPRO_ResetProfitLifecycleForNewBasket();
      return true;
     }

   if(gBasketMixedDirection)
     {
      gLastPrimaryBlockReason="BASKET_INCONSISTENT_MIXED_DIRECTION";
      LogEvent("BASKET_INCONSISTENT_MIXED_DIRECTION","Phase=RESTART_RECONCILE | Action=BLOCK_NEW_EXPOSURE");
      return false;
     }
   if(gBasket.direction!=gContract.initialDirection || gBasket.positions!=(gContract.recoveryLevel+1))
     {
      gPersistenceState=PERSIST_POSITION_MISMATCH;
      gLastPrimaryBlockReason="POSITION_COUNT_OR_DIRECTION_MISMATCH";
      LogEvent("STATE_MISMATCH","Reason=POSITION_COUNT_OR_DIRECTION_MISMATCH | PersistedLevel="+IntegerToString(gContract.recoveryLevel)+" | ObservedPositions="+IntegerToString(gBasket.positions));
      return false;
     }
   if(gLegCount!=gBasket.positions)
     {
      gPersistenceState=PERSIST_POSITION_MISMATCH;
      gLastPrimaryBlockReason="LEG_COUNT_MISMATCH";
      LogEvent("STATE_MISMATCH","Reason=LEG_COUNT_MISMATCH | PersistedLegs="+IntegerToString(gLegCount)+" | ObservedPositions="+IntegerToString(gBasket.positions));
      return false;
     }
   for(int i=0;i<gLegCount;i++)
     {
      if(gLegs[i].level!=i || gLegs[i].direction!=gContract.initialDirection)
        {
         gPersistenceState=PERSIST_POSITION_MISMATCH; gLastPrimaryBlockReason="LEG_SEQUENCE_MISMATCH";
         LogEvent("STATE_MISMATCH","Reason=LEG_SEQUENCE_MISMATCH | Index="+IntegerToString(i)+" | Level="+IntegerToString(gLegs[i].level));
         return false;
        }
      if(gLegs[i].ticket>0 && !PositionSelectByTicket(gLegs[i].ticket))
        {
         gPersistenceState=PERSIST_POSITION_MISMATCH; gLastPrimaryBlockReason="LEG_TICKET_MISSING";
         LogEvent("STATE_MISMATCH","Reason=LEG_TICKET_MISSING | Ticket="+StringFormat("%I64u",gLegs[i].ticket));
         return false;
        }
     }

   gBasket.basketId=gContract.basketId;
   gBasket.recoveryLevel=gContract.recoveryLevel;
   gBasket.basketStart=gContract.basketStart;
   gBasket.lastRecovery=gContract.lastRecovery;
   gSingleDynamicTrailActive=gContract.singleTrailActive;
   gBasketDynamicTrailActive=gContract.basketTrailActive;
   gProfitTargetReached=(gProfitTargetReached || gContract.profitTargetReached || gEconomicLedger.targetReached);
   if(gProfitTargetReachedTime<=0) gProfitTargetReachedTime=(gContract.targetReachedTime>0?gContract.targetReachedTime:gEconomicLedger.targetReachedTime);
   if(gProfitTargetReachedNet==0.0) gProfitTargetReachedNet=(gContract.targetReachedNet!=0.0?gContract.targetReachedNet:gEconomicLedger.targetReachedNet);
   gPeakNetMoney=MathMax(gContract.peakNetMoney,gEconomicLedger.economicPeakNet);
   gMoneyFloor=MathMax(gContract.moneyFloor,gEconomicLedger.profitFloor);
   gMaxTrailFloor=MathMax(gContract.maxTrailFloor,gEconomicLedger.maxTrailFloor);
   gLastCommittedMoneyPeak=MathMax(gContract.lastCommittedMoneyPeak,gLastCommittedMoneyPeak);
   gMoneyTrailActive=gContract.moneyTrailActive;
   gPreTargetProtectionActive=false;
   gContract.preTargetProtectionEnabled=false;

   LUMPRO_RegisterCurrentEconomicOwnership();
   if(!LUMPRO_UpdateBasketEconomicLedger(true,"RESTART_RECONCILE"))
     {
      gLastPrimaryBlockReason="BASKET_ECONOMIC_HISTORY_UNAVAILABLE";
      return false;
     }
   if(gProfitTargetReached)
     {
      double latchedTarget=(gEconomicLedger.targetMoney>0.0?gEconomicLedger.targetMoney:LUMPRO_ProfitTargetMoney(LUMPRO_IsBasketLifecycle()));
      gMoneyFloor=MathMax(gMoneyFloor,latchedTarget);
      gMaxTrailFloor=MathMax(gMaxTrailFloor,gMoneyFloor);
      gMoneyTrailActive=true;
      gProfitLifecycleState=RUNNER_ACTIVE;
      gContract.profitTargetReached=true;
      gContract.targetReachedTime=gProfitTargetReachedTime;
      gContract.targetReachedNet=gProfitTargetReachedNet;
      gContract.moneyFloor=gMoneyFloor;
      gContract.maxTrailFloor=gMaxTrailFloor;
      gContract.moneyTrailActive=true;
      gBrokerProfitProtectionState=BROKER_PROFIT_PENDING;
      gBrokerProfitProtectionReason="RESTART_RECONFIRM_REQUIRED";
      // Broker reality e revalidada. Falha nao apaga fallback de software.
      if(!LUMPRO_ApplyBrokerProfitProtection(gMoneyFloor,"RESTART_RECONCILE"))
         LUMPRO_WriteProfitDecisionTelemetry("RUNNER_FLOOR_SOFTWARE_FALLBACK","Restart broker protection unavailable");
     }
   else
     {
      LUMPRO_SanitizeLegacyPreTargetAuthority();
      gProfitLifecycleState=PROFIT_TARGET_PENDING;
     }

   // RC11: se Emergency nao tem autoridade, remover somente SL identificado
   // como catastrophic legado; nao tocar em protecao de lucro valida.
   if(!CfgCatastrophicRequired() && gContract.catastrophicStopPrice>0.0 && !gProfitTargetReached)
     {
      double point=SymbolInfoDouble(_Symbol,SYMBOL_POINT); if(point<=0.0) point=0.00000001;
      for(int i=PositionsTotal()-1;i>=0;i--)
        {
         string sym=PositionGetSymbol(i); if(sym!=_Symbol) continue;
         if((ulong)PositionGetInteger(POSITION_MAGIC)!=InpMagicNumber) continue;
         long pid=(long)PositionGetInteger(POSITION_IDENTIFIER);
         if(!LUMPRO_IsEconomicOwnedPositionId(pid)) continue;
         ulong ticket=(ulong)PositionGetInteger(POSITION_TICKET);
         double sl=PositionGetDouble(POSITION_SL),tp=PositionGetDouble(POSITION_TP);
         if(sl>0.0 && MathAbs(sl-gContract.catastrophicStopPrice)<=point*2.0)
            SafePositionModify(ticket,0.0,tp,"REMOVE_DISABLED_CATASTROPHIC");
        }
      gContract.catastrophicConfirmed=false;
      gContract.catastrophicStopPrice=0.0;
      LogEvent("CATASTROPHIC_PROTECTION_REMOVED","Authority=EMERGENCY_PROTECTION | Reason=EMERGENCY_DISABLED");
     }

   gPersistenceState=PERSIST_OK;
   LogEvent("STATE_RESTORED","BasketId="+StringFormat("%I64u",gContract.basketId)+" | Level="+IntegerToString(gContract.recoveryLevel)+" | TargetReached="+(gProfitTargetReached?"1":"0")+" | Floor="+DoubleToString(gMoneyFloor,2)+" | FrozenConfigHash="+gContract.configHash+" | CurrentConfigHash="+gCurrentConfigHash);
   if(!ApplyCatastrophicBrokerProtection("RESTART_RECONCILE"))
     {
      gCatastrophicProtectionFailed=true;
      if(CfgCatastrophicRequired()) { gLastPrimaryBlockReason="CATASTROPHIC_PROTECTION_FAILED"; return false; }
     }
   PersistBasketState("RESTART_RECONCILED");
   return true;
  }



//+------------------------------------------------------------------+
//| RC11 - Basket Economic Ledger                                     |
//+------------------------------------------------------------------+
bool LUMPRO_IsBasketLifecycle()
  {
   if(!gContract.active) return (gBasket.positions>1);
   return (gContract.recoveryLevel>0 ||
           gContract.maxRecoveryReached>0 ||
           gContract.recoveryExecutedVolume>0.0 ||
           gBasket.positions>1);
  }

void LUMPRO_ResetEconomicLedger()
  {
   ZeroMemory(gEconomicLedger);
   gEconomicLedger.finalNetStatus=FINAL_NET_NOT_APPLICABLE;
   gEconomicOwnedPositionCount=0;
   for(int i=0;i<LUMPRO_MAX_OWNED_POSITION_IDS;i++) gEconomicOwnedPositionIds[i]=0;
   gBasketReconciliationPending=false;
  }

bool LUMPRO_AddEconomicOwnedPositionId(long positionId)
  {
   if(positionId<=0) return false;
   for(int i=0;i<gEconomicOwnedPositionCount;i++)
      if(gEconomicOwnedPositionIds[i]==positionId) return true;
   if(gEconomicOwnedPositionCount>=LUMPRO_MAX_OWNED_POSITION_IDS)
     {
      LogEvent("BASKET_ECONOMIC_OWNERSHIP_OVERFLOW","PositionID="+StringFormat("%I64d",positionId));
      return false;
     }
   gEconomicOwnedPositionIds[gEconomicOwnedPositionCount++]=positionId;
   return true;
  }

bool LUMPRO_IsEconomicOwnedPositionId(long positionId)
  {
   if(positionId<=0) return false;
   for(int i=0;i<gEconomicOwnedPositionCount;i++)
      if(gEconomicOwnedPositionIds[i]==positionId) return true;
   return false;
  }

void LUMPRO_RegisterCurrentEconomicOwnership()
  {
   if(!gContract.active) return;

   // RC11: ownership economico exige identidade explicita. Nao absorver
   // qualquer posicao apenas por compartilhar Symbol/Magic/direcao.
   if(gContract.basketId>0) LUMPRO_AddEconomicOwnedPositionId((long)gContract.basketId);
   for(int i=0;i<gLegCount;i++)
      if(gLegs[i].positionId>0) LUMPRO_AddEconomicOwnedPositionId(gLegs[i].positionId);

   if(gPendingMatchedPositionId>0)
      LUMPRO_AddEconomicOwnedPositionId(gPendingMatchedPositionId);
  }

void LUMPRO_RegisterDealEconomicOwnership(ulong dealTicket)
  {
   if(!gContract.active || dealTicket==0 || !HistoryDealSelect(dealTicket)) return;
   if(HistoryDealGetString(dealTicket,DEAL_SYMBOL)!=gContract.symbol) return;
   if((ulong)HistoryDealGetInteger(dealTicket,DEAL_MAGIC)!=gContract.magic) return;

   long pid=(long)HistoryDealGetInteger(dealTicket,DEAL_POSITION_ID);
   if(pid<=0) return;
   if(LUMPRO_IsEconomicOwnedPositionId(pid)) return;

   ulong order=(ulong)HistoryDealGetInteger(dealTicket,DEAL_ORDER);
   bool legOwned=false;
   for(int i=0;i<gLegCount;i++)
      if(gLegs[i].positionId==pid) { legOwned=true; break; }

   bool explicitOwned=((ulong)pid==gContract.basketId ||
                       legOwned ||
                       (gPendingMatchedPositionId>0 && pid==gPendingMatchedPositionId) ||
                       (gPendingOrderTicket>0 && order==gPendingOrderTicket));
   if(explicitOwned) LUMPRO_AddEconomicOwnedPositionId(pid);
  }

bool LUMPRO_DealBelongsToEconomicBasket(ulong dealTicket)
  {
   if(!gContract.active || dealTicket==0) return false;
   if(!HistoryDealSelect(dealTicket)) return false;
   if(HistoryDealGetString(dealTicket,DEAL_SYMBOL)!=gContract.symbol) return false;
   if((ulong)HistoryDealGetInteger(dealTicket,DEAL_MAGIC)!=gContract.magic) return false;
   long pid=(long)HistoryDealGetInteger(dealTicket,DEAL_POSITION_ID);
   if(pid<=0) return false;
   if((ulong)pid==gContract.basketId) return true;
   return LUMPRO_IsEconomicOwnedPositionId(pid);
  }

// RC11-S2: helper para loops HistoryDealsTotal/HistoryDealGetTicket.
// NAO chama HistoryDealSelect(), portanto nao invalida a colecao selecionada.
bool LUMPRO_DealBelongsToEconomicBasketScanSafe(ulong dealTicket)
  {
   if(!gContract.active || dealTicket==0) return false;
   if(HistoryDealGetString(dealTicket,DEAL_SYMBOL)!=gContract.symbol) return false;
   if((ulong)HistoryDealGetInteger(dealTicket,DEAL_MAGIC)!=gContract.magic) return false;
   long pid=(long)HistoryDealGetInteger(dealTicket,DEAL_POSITION_ID);
   if(pid<=0) return false;
   if((ulong)pid==gContract.basketId) return true;
   return LUMPRO_IsEconomicOwnedPositionId(pid);
  }

string LUMPRO_FinalNetStatusText()
  {
   if(gEconomicLedger.finalNetStatus==FINAL_NET_CONFIRMED) return "CONFIRMED";
   if(gEconomicLedger.finalNetStatus==FINAL_NET_PENDING_RECONCILIATION) return "PENDING_RECONCILIATION";
   return "NOT_APPLICABLE";
  }

string LUMPRO_ProfitLifecycleText()
  {
   switch(gProfitLifecycleState)
     {
      case PROFIT_TARGET_PENDING:  return "PROFIT_TARGET_PENDING";
      case PROFIT_TARGET_REACHED:  return "PROFIT_TARGET_REACHED";
      case RUNNER_ACTIVE:          return "RUNNER_ACTIVE";
      case PROFIT_FLOOR_ACTIVE:    return "PROFIT_FLOOR_ACTIVE";
      case PROFIT_EXIT_PENDING:    return "PROFIT_EXIT_PENDING";
      case PROFIT_EXIT_CONFIRMED:  return "PROFIT_EXIT_CONFIRMED";
     }
   return "PROFIT_TARGET_PENDING";
  }

string LUMPRO_ExitAuthorityForReason(string reason)
  {
   string r=reason; StringToUpper(r);
   if(StringFind(r,"PROFIT_")>=0 || StringFind(r,"RUNNER")>=0 || r=="TP") return "PROFIT_MANAGEMENT";
   if(StringFind(r,"EMERGENCY")>=0 || StringFind(r,"CATASTROPHIC")>=0) return "EMERGENCY_PROTECTION";
   if(StringFind(r,"LOSS_MANAGEMENT")>=0 || StringFind(r,"DAILY_LOSS")>=0 || StringFind(r,"BASKET_STOP")>=0) return "LOSS_MANAGEMENT";
   if(StringFind(r,"USER_")>=0) return "USER_COMMAND";
   if(StringFind(r,"SESSION")>=0) return "SESSION_PROTECTION";
   if(r=="SL")
     {
      if(gProfitTargetReached && gMoneyFloor>0.0) return "PROFIT_MANAGEMENT";
      if(CfgCatastrophicRequired()) return "EMERGENCY_PROTECTION";
     }
   return "BROKER_OR_EXTERNAL";
  }

void LUMPRO_WriteBasketEconomicSnapshot(string trigger)
  {
   if(!gContract.active) return;
   string header="Trigger;BasketID;RealizedProfit;RealizedCommission;RealizedFees;RealizedSwap;OpenProjectedProfit;OpenProjectedSwap;OpenProjectedCosts;EconomicNet;EconomicPeakNet;TargetMoney;TargetReached;TargetReachedTime;TargetReachedNet;ProfitFloor;MaxTrailFloor;OpenLegCount;ClosedLegCount;FinalNetStatus;FinalEconomicNet";
   string finalValue=(gEconomicLedger.finalNetStatus==FINAL_NET_CONFIRMED?CsvNum(gEconomicLedger.finalEconomicNet,2):"");
   string line=LUMPRO_CsvEscape(trigger)+";"+StringFormat("%I64u",gContract.basketId)+";"+
               CsvNum(gEconomicLedger.realizedProfit,2)+";"+CsvNum(gEconomicLedger.realizedCommission,2)+";"+
               CsvNum(gEconomicLedger.realizedFees,2)+";"+CsvNum(gEconomicLedger.realizedSwap,2)+";"+
               CsvNum(gEconomicLedger.openProjectedProfit,2)+";"+CsvNum(gEconomicLedger.openProjectedSwap,2)+";"+
               CsvNum(gEconomicLedger.openProjectedCosts,2)+";"+CsvNum(gEconomicLedger.economicNet,2)+";"+
               CsvNum(gEconomicLedger.economicPeakNet,2)+";"+CsvNum(gEconomicLedger.targetMoney,2)+";"+
               (gEconomicLedger.targetReached?"1":"0")+";"+
               (gEconomicLedger.targetReachedTime>0?TimeToString(gEconomicLedger.targetReachedTime,TIME_DATE|TIME_SECONDS):"")+";"+
               CsvNum(gEconomicLedger.targetReachedNet,2)+";"+CsvNum(gEconomicLedger.profitFloor,2)+";"+
               CsvNum(gEconomicLedger.maxTrailFloor,2)+";"+IntegerToString(gEconomicLedger.openLegCount)+";"+
               IntegerToString(gEconomicLedger.closedLegCount)+";"+LUMPRO_FinalNetStatusText()+";"+finalValue;
   LUMPRO_TelemetryWriteRaw("BASKET_ECONOMIC_LEDGER",header,line,true);
  }

void LUMPRO_WriteProfitDecisionTelemetry(string eventName,string detail)
  {
   if(!gContract.active) return;
   bool basketMode=LUMPRO_IsBasketLifecycle();
   double runnerDistance=(basketMode?gContract.basketTrailDistanceMoney:gContract.trailDistanceMoney);
   double candidate=gProfitDecisionCandidateFloor;
   if(candidate==0.0 && gPeakNetMoney>0.0) candidate=gPeakNetMoney-runnerDistance;
   string header="Event;BasketID;EconomicRealized;EconomicOpenProjected;EconomicCosts;EconomicNet;TargetMoney;TargetReached;TargetReachedTime;PeakEconomicNet;RunnerDistance;CandidateFloor;PreviousFloor;EffectiveFloor;BrokerProtectionState;SoftwareFallbackState;ExitAuthority;ExitReason;Lifecycle;Detail";
   double realized=gEconomicLedger.realizedProfit+gEconomicLedger.realizedCommission+gEconomicLedger.realizedFees+gEconomicLedger.realizedSwap;
   double openProjected=gEconomicLedger.openProjectedProfit+gEconomicLedger.openProjectedSwap;
   string fallback=(gMoneyTrailActive && gMoneyFloor>0.0?"ARMED":"INACTIVE");
   string line=LUMPRO_CsvEscape(eventName)+";"+StringFormat("%I64u",gContract.basketId)+";"+
               CsvNum(realized,2)+";"+CsvNum(openProjected,2)+";"+CsvNum(gEconomicLedger.openProjectedCosts,2)+";"+
               CsvNum(gEconomicLedger.economicNet,2)+";"+CsvNum(gEconomicLedger.targetMoney,2)+";"+
               (gProfitTargetReached?"1":"0")+";"+(gProfitTargetReachedTime>0?TimeToString(gProfitTargetReachedTime,TIME_DATE|TIME_SECONDS):"")+";"+
               CsvNum(gPeakNetMoney,2)+";"+CsvNum(runnerDistance,2)+";"+CsvNum(candidate,2)+";"+
               CsvNum(gProfitDecisionPreviousFloor,2)+";"+CsvNum(gMoneyFloor,2)+";"+
               LUMPRO_CsvEscape(LUMPRO_BrokerProfitProtectionStateText())+";"+fallback+";"+
               LUMPRO_CsvEscape(gBasketExitAuthority)+";"+LUMPRO_CsvEscape(gBasketExitReason)+";"+
               LUMPRO_ProfitLifecycleText()+";"+LUMPRO_CsvEscape(detail);
   LUMPRO_TelemetryWriteRaw("PROFIT_MANAGER_DECISIONS",header,line,true);
  }

bool LUMPRO_UpdateBasketEconomicLedger(bool writeSnapshot,string trigger)
  {
   if(!gContract.active) return false;
   LUMPRO_RegisterCurrentEconomicOwnership();
   datetime from=gContract.basketStart-60;
   datetime to=TimeCurrent();
   if(from<0) from=0;
   if(!HistorySelect(from,to))
     {
      gLastPrimaryBlockReason="BASKET_ECONOMIC_HISTORY_UNAVAILABLE";
      return false;
     }

   double rp=0.0,rc=0.0,rf=0.0,rs=0.0;
   int hd=HistoryDealsTotal();
   for(int i=0;i<hd;i++)
     {
      ulong deal=HistoryDealGetTicket(i);
      if(deal==0 || !LUMPRO_DealBelongsToEconomicBasketScanSafe(deal)) continue;
      ENUM_DEAL_TYPE dt=(ENUM_DEAL_TYPE)HistoryDealGetInteger(deal,DEAL_TYPE);
      if(dt!=DEAL_TYPE_BUY && dt!=DEAL_TYPE_SELL) continue;
      rp+=HistoryDealGetDouble(deal,DEAL_PROFIT);
      rc+=HistoryDealGetDouble(deal,DEAL_COMMISSION);
      rf+=HistoryDealGetDouble(deal,DEAL_FEE);
      rs+=HistoryDealGetDouble(deal,DEAL_SWAP);
     }

   double op=0.0,os=0.0;
   int openCount=0;
   for(int i=0;i<PositionsTotal();i++)
     {
      string sym=PositionGetSymbol(i);
      if(sym!=_Symbol) continue;
      if((ulong)PositionGetInteger(POSITION_MAGIC)!=gContract.magic) continue;
      long pid=(long)PositionGetInteger(POSITION_IDENTIFIER);
      if(!LUMPRO_IsEconomicOwnedPositionId(pid)) continue;
      op+=PositionGetDouble(POSITION_PROFIT);
      os+=PositionGetDouble(POSITION_SWAP);
      openCount++;
     }

   string costSource="";
   double exitCosts=EstimateExitCost(costSource);
   double realizedNet=rp+rc+rf+rs;
   double economic=realizedNet+op+os-exitCosts;

   gEconomicLedger.active=true;
   gEconomicLedger.basketId=gContract.basketId;
   gEconomicLedger.realizedProfit=rp;
   gEconomicLedger.realizedCommission=rc;
   gEconomicLedger.realizedFees=rf;
   gEconomicLedger.realizedSwap=rs;
   gEconomicLedger.openProjectedProfit=op;
   gEconomicLedger.openProjectedSwap=os;
   gEconomicLedger.openProjectedCosts=exitCosts;
   gEconomicLedger.economicNet=economic;
   gEconomicLedger.economicPeakNet=MathMax(gEconomicLedger.economicPeakNet,economic);
   gEconomicLedger.targetMoney=LUMPRO_ProfitTargetMoney(LUMPRO_IsBasketLifecycle());
   gEconomicLedger.targetReached=gProfitTargetReached;
   gEconomicLedger.targetReachedTime=gProfitTargetReachedTime;
   gEconomicLedger.targetReachedNet=gProfitTargetReachedNet;
   gEconomicLedger.profitFloor=gMoneyFloor;
   gEconomicLedger.maxTrailFloor=gMaxTrailFloor;
   gEconomicLedger.openLegCount=openCount;
   int closed=0;
   for(int j=0;j<gEconomicOwnedPositionCount;j++)
     {
      bool isOpen=false;
      for(int k=0;k<PositionsTotal();k++)
        {
         string osym=PositionGetSymbol(k);
         if(osym!=_Symbol) continue;
         if((long)PositionGetInteger(POSITION_IDENTIFIER)==gEconomicOwnedPositionIds[j]) { isOpen=true; break; }
        }
      if(!isOpen) closed++;
     }
   gEconomicLedger.closedLegCount=closed;
   gEconomicLedger.lastUpdate=TimeCurrent();
   gContract.realizedBasketPnL=realizedNet;
   gLastEstimatedExitCost=exitCosts;
   gLastExitCostSource=costSource;
   gLastNetMoneyPnL=economic;
   if(economic>gPeakNetMoney) gPeakNetMoney=economic;
   if(gPeakNetMoney>gEconomicLedger.economicPeakNet) gEconomicLedger.economicPeakNet=gPeakNetMoney;
   if(writeSnapshot) LUMPRO_WriteBasketEconomicSnapshot(trigger);
   return true;
  }

double LUMPRO_EconomicBasketNet()
  {
   if(!LUMPRO_UpdateBasketEconomicLedger(false,"ECONOMIC_NET")) return gLastNetMoneyPnL;
   return gEconomicLedger.economicNet;
  }

bool LUMPRO_ReconcileFinalEconomicNet(string trigger)
  {
   if(!gContract.active) return false;
   LUMPRO_RegisterCurrentEconomicOwnership();
   if(gFinalReconStartedAt<=0) gFinalReconStartedAt=TimeCurrent();
   gFinalReconAttempts++;

   int openOwned=0;
   for(int p=0;p<PositionsTotal();p++)
     {
      string sym=PositionGetSymbol(p);
      if(sym!=_Symbol) continue;
      if((ulong)PositionGetInteger(POSITION_MAGIC)!=gContract.magic) continue;
      long pid=(long)PositionGetInteger(POSITION_IDENTIFIER);
      if(LUMPRO_IsEconomicOwnedPositionId(pid)) openOwned++;
     }
   if(openOwned>0)
     {
      gEconomicLedger.finalNetStatus=FINAL_NET_PENDING_RECONCILIATION;
      gBasketReconciliationPending=true;
      gFinalReconState=FINAL_RECON_WAIT_HISTORY;
      return false;
     }

   datetime from=gContract.basketStart-60; if(from<0) from=0;
   if(!HistorySelect(from,TimeCurrent()))
     {
      gEconomicLedger.finalNetStatus=FINAL_NET_PENDING_RECONCILIATION;
      gBasketReconciliationPending=true;
      gFinalReconState=FINAL_RECON_WAIT_HISTORY;
      bool logNow=(gFinalReconLastTelemetry==0 || TimeCurrent()-gFinalReconLastTelemetry>=10);
      if(logNow)
        {
         gFinalReconLastTelemetry=TimeCurrent();
         LogEvent("BASKET_RECONCILIATION_PENDING","Trigger="+trigger+" | Reason=HISTORY_SELECT_FAILED | State=FINAL_RECON_WAIT_HISTORY");
         LUMPRO_WriteBasketEconomicSnapshot("BASKET_RECONCILIATION_PENDING");
        }
      return false;
     }

   int hd=HistoryDealsTotal();
   gFinalReconState=FINAL_RECON_SCANNING;
   if(!gFinalReconStartLogged)
     {
      string expectedIds="";
      for(int ei=0;ei<gEconomicOwnedPositionCount;ei++)
        {
         if(expectedIds!="") expectedIds+=",";
         expectedIds+=StringFormat("%I64d",gEconomicOwnedPositionIds[ei]);
        }
      gFinalReconStartLogged=true;
      LogEvent("BASKET_RECONCILIATION_START",
               "Trigger="+trigger+
               " | BasketID="+StringFormat("%I64u",gContract.basketId)+
               " | ExpectedOwnedPositionIDs="+expectedIds+
               " | HistoryDealsTotalBeforeScan="+IntegerToString(hd));
     }

   bool seen[LUMPRO_MAX_OWNED_POSITION_IDS];
   bool entrySeen[LUMPRO_MAX_OWNED_POSITION_IDS];
   bool exitSeen[LUMPRO_MAX_OWNED_POSITION_IDS];
   for(int z=0;z<LUMPRO_MAX_OWNED_POSITION_IDS;z++){seen[z]=false;entrySeen[z]=false;exitSeen[z]=false;}
   double total=0.0;
   int ownedDeals=0,entryDeals=0,exitDeals=0;

   for(int i=0;i<hd;i++)
     {
      ulong deal=HistoryDealGetTicket(i);
      if(deal==0 || !LUMPRO_DealBelongsToEconomicBasketScanSafe(deal)) continue;
      ENUM_DEAL_TYPE dt=(ENUM_DEAL_TYPE)HistoryDealGetInteger(deal,DEAL_TYPE);
      if(dt!=DEAL_TYPE_BUY && dt!=DEAL_TYPE_SELL) continue;
      long pid=(long)HistoryDealGetInteger(deal,DEAL_POSITION_ID);
      int idx=-1;
      for(int q=0;q<gEconomicOwnedPositionCount;q++) if(gEconomicOwnedPositionIds[q]==pid){idx=q;break;}
      if(idx<0) continue;
      ownedDeals++; seen[idx]=true;
      ENUM_DEAL_ENTRY en=(ENUM_DEAL_ENTRY)HistoryDealGetInteger(deal,DEAL_ENTRY);
      if(en==DEAL_ENTRY_IN || en==DEAL_ENTRY_INOUT) { entrySeen[idx]=true; entryDeals++; }
      if(en==DEAL_ENTRY_OUT || en==DEAL_ENTRY_OUT_BY || en==DEAL_ENTRY_INOUT) { exitSeen[idx]=true; exitDeals++; }
      total+=HistoryDealGetDouble(deal,DEAL_PROFIT)+HistoryDealGetDouble(deal,DEAL_SWAP)+
             HistoryDealGetDouble(deal,DEAL_COMMISSION)+HistoryDealGetDouble(deal,DEAL_FEE);
     }

   bool complete=(gEconomicOwnedPositionCount>0);
   for(int q=0;q<gEconomicOwnedPositionCount;q++)
      if(!seen[q] || !entrySeen[q] || !exitSeen[q]) { complete=false; break; }

   if(!complete)
     {
      gEconomicLedger.finalNetStatus=FINAL_NET_PENDING_RECONCILIATION;
      gBasketReconciliationPending=true;
      gFinalReconState=FINAL_RECON_WAIT_HISTORY;
      bool logNow=(gFinalReconLastTelemetry==0 || TimeCurrent()-gFinalReconLastTelemetry>=10);
      if(logNow)
        {
         gFinalReconLastTelemetry=TimeCurrent();
         LogEvent("BASKET_RECONCILIATION_PENDING",
                  "Trigger="+trigger+" | Reason=DEAL_EVIDENCE_INCOMPLETE"+
                  " | OwnedIDs="+IntegerToString(gEconomicOwnedPositionCount)+
                  " | OwnedDeals="+IntegerToString(ownedDeals)+
                  " | EntryDeals="+IntegerToString(entryDeals)+
                  " | ExitDeals="+IntegerToString(exitDeals)+
                  " | State=FINAL_RECON_WAIT_HISTORY");
         LUMPRO_WriteBasketEconomicSnapshot("BASKET_RECONCILIATION_PENDING");
        }
      return false;
     }

   gEconomicLedger.finalEconomicNet=total;
   gEconomicLedger.finalNetStatus=FINAL_NET_CONFIRMED;
   gBasketReconciliationPending=false;
   gEconomicLedger.economicNet=total;
   gLastNetMoneyPnL=total;
   gFinalReconState=FINAL_RECON_CONFIRMED;
   long durationMs=(gFinalReconStartedAt>0?(long)(TimeCurrent()-gFinalReconStartedAt)*1000:0);
   LogEvent("BASKET_RECONCILIATION_CONFIRMED",
            "Trigger="+trigger+" | BasketID="+StringFormat("%I64u",gContract.basketId)+
            " | OwnedPositions=0 | OwnedDeals="+IntegerToString(ownedDeals)+
            " | EntryDeals="+IntegerToString(entryDeals)+
            " | ExitDeals="+IntegerToString(exitDeals)+
            " | FinalEconomicNet="+DoubleToString(total,2)+
            " | ReconciliationDurationMs="+IntegerToString((int)durationMs));
   LUMPRO_WriteBasketEconomicSnapshot("BASKET_RECONCILIATION_CONFIRMED");
   return true;
  }

void LUMPRO_ResetProfitLifecycleForNewBasket()
  {
   gProfitTargetReached=false;
   gProfitTargetReachedTime=0;
   gProfitTargetReachedNet=0.0;
   gProfitLifecycleState=PROFIT_TARGET_PENDING;
   gProfitPendingLogged=false;
   gProfitDecisionCandidateFloor=0.0;
   gProfitDecisionPreviousFloor=0.0;
   gMoneyTrailActive=false;
   gPreTargetProtectionActive=false;
   gPeakNetMoney=0.0;
   gMoneyFloor=0.0;
   gLastCommittedMoneyPeak=0.0;
   gMaxTrailFloor=0.0;
   gBrokerProfitProtectionState=BROKER_PROFIT_NONE;
   gBrokerProfitProtectionPrice=0.0;
   gLastBrokerProtectedFloor=0.0;
   gBrokerProfitProtectionReason="";
   gBasketExitAuthority="NONE";
   gBasketExitReason="";
   gExitPending=false;
   gExitPendingReason="";
   gExitPendingAuthority="";
   LUMPRO_ResetEconomicLedger();
   gFinalReconState=FINAL_RECON_IDLE;
   gFinalReconStartedAt=0;
   gFinalReconLastTelemetry=0;
   gFinalReconAttempts=0;
   gFinalReconStartLogged=false;
   if(gContract.active)
     {
      gContract.profitTargetReached=false;
      gContract.targetReachedTime=0;
      gContract.targetReachedNet=0.0;
      gContract.realizedBasketPnL=0.0;
      gContract.peakNetMoney=0.0;
      gContract.moneyFloor=0.0;
      gContract.maxTrailFloor=0.0;
      gContract.moneyTrailActive=false;
     }
  }

void LUMPRO_SanitizeLegacyPreTargetAuthority()
  {
   if(!gContract.active || gContract.profitManagementMode!=PROFIT_TARGET_TRAILING || gProfitTargetReached) return;
   bool hadLegacy=(gMoneyTrailActive || gMoneyFloor>0.0 || gPreTargetProtectionActive);
   gMoneyTrailActive=false;
   gPreTargetProtectionActive=false;
   gMoneyFloor=0.0;
   gMaxTrailFloor=0.0;
   gLastCommittedMoneyPeak=gPeakNetMoney;
   gContract.moneyTrailActive=false;
   gContract.moneyFloor=0.0;
   gContract.maxTrailFloor=0.0;
   gContract.preTargetProtectionEnabled=false;
   gBrokerProfitProtectionState=BROKER_PROFIT_NONE;
   gBrokerProfitProtectionPrice=0.0;
   gLastBrokerProtectedFloor=0.0;
   gBrokerProfitProtectionReason="";
   if(hadLegacy)
      LogEvent("PRETARGET_AUTHORITY_DISABLED","RC11=true | Action=REMOVE_LEGACY_PROFIT_FLOOR");
  }


double BasketEntryCostsRealized()
  {
   if(!gContract.active || gContract.basketStart<=0) return 0.0;
   LUMPRO_RegisterCurrentEconomicOwnership();
   if(!HistorySelect(gContract.basketStart-60,TimeCurrent())) return 0.0;
   double cost=0.0;
   for(int i=0;i<HistoryDealsTotal();i++)
     {
      ulong t=HistoryDealGetTicket(i);
      if(t==0 || !LUMPRO_DealBelongsToEconomicBasketScanSafe(t)) continue;
      ENUM_DEAL_ENTRY en=(ENUM_DEAL_ENTRY)HistoryDealGetInteger(t,DEAL_ENTRY);
      if(en!=DEAL_ENTRY_IN && en!=DEAL_ENTRY_INOUT) continue;
      cost+=HistoryDealGetDouble(t,DEAL_COMMISSION)+HistoryDealGetDouble(t,DEAL_FEE);
     }
   return cost;
  }

double EstimateExitCost(string &source)
  {
   source="NONE_ZERO";
   if(!gContract.active || gBasket.totalVolume<=0.0) return 0.0;
   LUMPRO_RegisterCurrentEconomicOwnership();
   double entryAbs=0.0,entryVol=0.0;
   if(HistorySelect(gContract.basketStart-60,TimeCurrent()))
     {
      for(int i=0;i<HistoryDealsTotal();i++)
        {
         ulong t=HistoryDealGetTicket(i);
         if(t==0 || !LUMPRO_DealBelongsToEconomicBasketScanSafe(t)) continue;
         ENUM_DEAL_ENTRY en=(ENUM_DEAL_ENTRY)HistoryDealGetInteger(t,DEAL_ENTRY);
         if(en!=DEAL_ENTRY_IN && en!=DEAL_ENTRY_INOUT) continue;
         double c=HistoryDealGetDouble(t,DEAL_COMMISSION)+HistoryDealGetDouble(t,DEAL_FEE);
         entryAbs+=MathAbs(c);
         entryVol+=HistoryDealGetDouble(t,DEAL_VOLUME);
        }
     }
   if(entryVol>0.0 && entryAbs>0.0)
     {
      source="ENTRY_COMMISSION_PER_LOT_PROXY";
      return (entryAbs/entryVol)*gBasket.totalVolume;
     }
   double fb=(gContract.active?gContract.estimatedExitCostPerLotFallback:InpEstimatedExitCostPerLotFallback);
   if(fb>0.0)
     {
      source="CONFIG_FALLBACK_PER_LOT";
      return fb*gBasket.totalVolume;
     }
   return 0.0;
  }

double NetMoneyPnL()
  {
   if(!gContract.active) return 0.0;
   if(!LUMPRO_UpdateBasketEconomicLedger(false,"NET_MONEY_PNL")) return gLastNetMoneyPnL;
   return gEconomicLedger.economicNet;
  }

string LUMPRO_ProfitModeText()
  {
   ENUM_PROFIT_MANAGEMENT_MODE m=(gContract.active?gContract.profitManagementMode:InpProfitManagementMode);
   if(m==PROFIT_TAKE_PROFIT) return "TAKE_PROFIT";
   if(m==PROFIT_TRAILING) return "TRAILING";
   return "TARGET+TRAILING";
  }

double LUMPRO_ProfitTargetMoney(bool basketMode)
  {
   if(gContract.active)
     {
      bool lifecycleBasket=LUMPRO_IsBasketLifecycle();
      return (lifecycleBasket?gContract.basketProfitTargetMoney:gContract.singleProfitTargetMoney);
     }
   return basketMode?InpBasketProfitTargetMoney:InpSingleProfitTargetMoney;
  }

int LUMPRO_ProfitTargetPoints(bool basketMode)
  { return basketMode?CfgBasketTPPoints():CfgInitialTPPoints(); }

double LUMPRO_PreTargetActivationMoney(bool basketMode)
  {
   if(gContract.active)
      return basketMode?gContract.preTargetActivationBasketMoney:gContract.preTargetActivationSingleMoney;
   return basketMode?InpPreTargetActivationBasketMoney:InpPreTargetActivationSingleMoney;
  }

double LUMPRO_PreTargetDistanceMoney(bool basketMode)
  {
   if(gContract.active)
      return basketMode?gContract.preTargetDistanceBasketMoney:gContract.preTargetDistanceSingleMoney;
   return basketMode?InpPreTargetDistanceBasketMoney:InpPreTargetDistanceSingleMoney;
  }

string LUMPRO_BrokerProfitProtectionStateText()
  {
   if(gBrokerProfitProtectionState==BROKER_PROFIT_CONFIRMED) return "CONFIRMADA";
   if(gBrokerProfitProtectionState==BROKER_PROFIT_PENDING) return "PENDENTE";
   if(gBrokerProfitProtectionState==BROKER_PROFIT_FAILED) return "FALHOU";
   if(gBrokerProfitProtectionState==BROKER_PROFIT_ARMED) return "ARMADA";
   return "N/A";
  }

string LUMPRO_ProfitProtectionStateText()
  {
   ENUM_PROFIT_MANAGEMENT_MODE pm=(gContract.active?gContract.profitManagementMode:InpProfitManagementMode);
   if(pm==PROFIT_TAKE_PROFIT) return "TAKE PROFIT";
   if(pm==PROFIT_TRAILING) return gMoneyTrailActive?"ATIVA":"ARMADA";
   if(!gProfitTargetReached) return "BUSCANDO META";
   if(gProfitLifecycleState==PROFIT_EXIT_PENDING) return "SAIDA PENDENTE";
   if(gProfitLifecycleState==PROFIT_EXIT_CONFIRMED) return "SAIDA CONFIRMADA";
   if(gMoneyFloor>0.0) return "RUNNER / PISO ATIVO";
   return "TARGET ATINGIDO";
  }

void LUMPRO_WriteProfitProtectionTelemetry(string eventName,string scope,double target,double solvedSL,uint retcode,string detail)
  {
   LUMPRO_UpdateBasketEconomicLedger(false,eventName);
   string exitCostSource=gLastExitCostSource;
   double realized=gEconomicLedger.realizedProfit+gEconomicLedger.realizedCommission+gEconomicLedger.realizedFees+gEconomicLedger.realizedSwap;
   string header="Event;Scope;EconomicNet;EconomicRealized;OpenProjectedProfit;OpenProjectedSwap;EstimatedExitCosts;Peak;Floor;Target;TargetReached;TargetReachedTime;SolvedSL;TotalVolume;Legs;BrokerRetcode;ExitCostSource;BrokerState;Lifecycle;Detail";
   string line=LUMPRO_CsvEscape(eventName)+";"+LUMPRO_CsvEscape(scope)+";"+
               CsvNum(gEconomicLedger.economicNet,2)+";"+CsvNum(realized,2)+";"+
               CsvNum(gEconomicLedger.openProjectedProfit,2)+";"+CsvNum(gEconomicLedger.openProjectedSwap,2)+";"+
               CsvNum(gEconomicLedger.openProjectedCosts,2)+";"+CsvNum(gPeakNetMoney,2)+";"+CsvNum(gMoneyFloor,2)+";"+
               CsvNum(target,2)+";"+(gProfitTargetReached?"1":"0")+";"+
               (gProfitTargetReachedTime>0?TimeToString(gProfitTargetReachedTime,TIME_DATE|TIME_SECONDS):"")+";"+
               CsvNum(solvedSL,_Digits)+";"+CsvNum(gBasket.totalVolume,4)+";"+IntegerToString(gBasket.positions)+";"+
               IntegerToString((int)retcode)+";"+LUMPRO_CsvEscape(exitCostSource)+";"+
               LUMPRO_CsvEscape(LUMPRO_BrokerProfitProtectionStateText())+";"+LUMPRO_ProfitLifecycleText()+";"+LUMPRO_CsvEscape(detail);
   LUMPRO_TelemetryWriteRaw("PROFIT_PROTECTION",header,line,false);
  }

double LUMPRO_BasketNetAtPrice(double closePrice,bool &ok)
  {
   ok=false;
   if(closePrice<=0.0 || !gBasket.active || !gContract.active) return 0.0;
   if(!LUMPRO_UpdateBasketEconomicLedger(false,"BROKER_FLOOR_SOLVE")) return 0.0;
   double gross=0.0,swap=0.0;
   int count=0;
   for(int i=0;i<PositionsTotal();i++)
     {
      string sym=PositionGetSymbol(i);
      if(sym!=_Symbol) continue;
      if((ulong)PositionGetInteger(POSITION_MAGIC)!=gContract.magic) continue;
      long pid=(long)PositionGetInteger(POSITION_IDENTIFIER);
      if(!LUMPRO_IsEconomicOwnedPositionId(pid)) continue;
      ENUM_POSITION_TYPE pt=(ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE);
      double vol=PositionGetDouble(POSITION_VOLUME);
      double open=PositionGetDouble(POSITION_PRICE_OPEN);
      double pr=0.0;
      ENUM_ORDER_TYPE action=(pt==POSITION_TYPE_BUY?ORDER_TYPE_BUY:ORDER_TYPE_SELL);
      if(!OrderCalcProfit(action,_Symbol,vol,open,closePrice,pr)) return 0.0;
      gross+=pr;
      swap+=PositionGetDouble(POSITION_SWAP);
      count++;
     }
   if(count<=0) return 0.0;
   string src="";
   double exitCost=EstimateExitCost(src);
   double realized=gEconomicLedger.realizedProfit+gEconomicLedger.realizedCommission+gEconomicLedger.realizedFees+gEconomicLedger.realizedSwap;
   ok=true;
   return realized+gross+swap-exitCost;
  }

bool LUMPRO_SolveBrokerProfitStop(double floorMoney,double &solvedPrice,string &reason)
  {
   solvedPrice=0.0; reason="";
   if(!gBasket.active || gBasketMixedDirection || floorMoney<=0.0)
     { reason="INVALID_STATE_OR_FLOOR"; return false; }

   double point=SymbolInfoDouble(_Symbol,SYMBOL_POINT);
   double tick=SymbolInfoDouble(_Symbol,SYMBOL_TRADE_TICK_SIZE);
   if(point<=0.0) point=0.00000001;
   if(tick<=0.0) tick=point;
   int dir=(gBasket.direction==POSITION_TYPE_BUY?1:-1);
   double market=(dir>0?SymbolInfoDouble(_Symbol,SYMBOL_BID):SymbolInfoDouble(_Symbol,SYMBOL_ASK));
   if(market<=0.0) { reason="NO_MARKET_PRICE"; return false; }

   bool ok=false;
   double currentNet=LUMPRO_BasketNetAtPrice(market,ok);
   if(!ok) { reason="ORDERCALCPROFIT_CURRENT_FAILED"; return false; }
   if(currentNet<floorMoney) { reason="CURRENT_BELOW_FLOOR"; return false; }

   double a=market,b=market;
   double span=MathMax(tick*100.0,point*100.0);
   bool bracket=false;
   for(int k=0;k<24;k++)
     {
      double probe=(dir>0?market-span:market+span);
      if(probe<=tick) probe=tick;
      double n=LUMPRO_BasketNetAtPrice(probe,ok);
      if(!ok) { reason="ORDERCALCPROFIT_BRACKET_FAILED"; return false; }
      if(n<=floorMoney)
        {
         if(dir>0) { a=probe; b=market; }
         else { a=market; b=probe; }
         bracket=true;
         break;
        }
      span*=2.0;
     }
   if(!bracket) { reason="NO_MONETARY_BRACKET"; return false; }

   for(int i=0;i<64;i++)
     {
      double mid=(a+b)*0.5;
      double n=LUMPRO_BasketNetAtPrice(mid,ok);
      if(!ok) { reason="ORDERCALCPROFIT_SOLVE_FAILED"; return false; }
      if(dir>0)
        {
         if(n<floorMoney) a=mid; else b=mid;
        }
      else
        {
         if(n>floorMoney) a=mid; else b=mid;
        }
     }
   double raw=(dir>0?b:a);
   solvedPrice=MathRound(raw/tick)*tick;
   solvedPrice=NormalizeDouble(solvedPrice,_Digits);

   long stops=(long)SymbolInfoInteger(_Symbol,SYMBOL_TRADE_STOPS_LEVEL);
   long freeze=(long)SymbolInfoInteger(_Symbol,SYMBOL_TRADE_FREEZE_LEVEL);
   double guard=(MathMax((double)stops,(double)freeze)+2.0)*point;
   double bid=SymbolInfoDouble(_Symbol,SYMBOL_BID),ask=SymbolInfoDouble(_Symbol,SYMBOL_ASK);
   if(dir>0 && solvedPrice>bid-guard) { reason="STOP_FREEZE_BLOCK"; return false; }
   if(dir<0 && solvedPrice<ask+guard) { reason="STOP_FREEZE_BLOCK"; return false; }
   return true;
  }

bool LUMPRO_ApplyBrokerProfitProtection(double floorMoney,string phase)
  {
   if(floorMoney<=0.0 || !gBasket.active) return false;
   datetime now=TimeCurrent();
   if(gLastBrokerProtectionAttempt>0 && (now-gLastBrokerProtectionAttempt)<2 &&
      (gBrokerProfitProtectionState==BROKER_PROFIT_PENDING || gBrokerProfitProtectionState==BROKER_PROFIT_FAILED))
      return false;
   if(gBrokerProfitProtectionState==BROKER_PROFIT_CONFIRMED &&
      floorMoney<=gLastBrokerProtectedFloor+0.01)
      return true;
   gLastBrokerProtectionAttempt=now;
   gBrokerProfitProtectionState=BROKER_PROFIT_ARMED;

   double solved=0.0; string reason="";
   if(!LUMPRO_SolveBrokerProfitStop(floorMoney,solved,reason))
     {
      gBrokerProfitProtectionReason=reason;
      gBrokerProfitProtectionState=(reason=="STOP_FREEZE_BLOCK"?BROKER_PROFIT_PENDING:BROKER_PROFIT_FAILED);
      string ev=(reason=="STOP_FREEZE_BLOCK"?"BROKER_PROFIT_STOP_PENDING":"BROKER_PROFIT_STOP_FAILED");
      LogEvent(ev,"Phase="+phase+" | Floor="+DoubleToString(floorMoney,2)+" | Reason="+reason);
      LUMPRO_WriteProfitProtectionTelemetry(ev,phase,LUMPRO_ProfitTargetMoney(gBasket.positions>1),0.0,0,reason);
      return false;
     }

   LogEvent("BROKER_PROFIT_STOP_REQUEST",
            "Phase="+phase+" | Floor="+DoubleToString(floorMoney,2)+" | SolvedSL="+DoubleToString(solved,_Digits)+
            " | Volume="+DoubleToString(gBasket.totalVolume,4)+" | Legs="+IntegerToString(gBasket.positions)+
            " | Costs="+DoubleToString(gLastEstimatedExitCost,2));
   LUMPRO_WriteProfitProtectionTelemetry("BROKER_PROFIT_STOP_REQUEST",phase,
                                         LUMPRO_ProfitTargetMoney(gBasket.positions>1),solved,0,"");
   bool allOk=true;
   int dir=(gBasket.direction==POSITION_TYPE_BUY?1:-1);
   for(int i=PositionsTotal()-1;i>=0;i--)
     {
      string sym=PositionGetSymbol(i);
      if(sym!=_Symbol) continue;
      if((ulong)PositionGetInteger(POSITION_MAGIC)!=InpMagicNumber) continue;
      long pid=(long)PositionGetInteger(POSITION_IDENTIFIER);
      if(gContract.active && !LUMPRO_IsEconomicOwnedPositionId(pid)) continue;
      ulong ticket=(ulong)PositionGetInteger(POSITION_TICKET);
      double currentSL=PositionGetDouble(POSITION_SL);
      double currentTP=PositionGetDouble(POSITION_TP);
      bool already=(dir>0?(currentSL>0.0 && currentSL>=solved-SymbolInfoDouble(_Symbol,SYMBOL_POINT)):
                         (currentSL>0.0 && currentSL<=solved+SymbolInfoDouble(_Symbol,SYMBOL_POINT)));
      if(already) continue;
      if(!SafePositionModify(ticket,solved,currentTP,"PROFIT_FLOOR_"+phase)) allOk=false;
     }

   if(allOk)
     {
      gBrokerProfitProtectionState=BROKER_PROFIT_CONFIRMED;
      gBrokerProfitProtectionPrice=solved;
      gLastBrokerProtectedFloor=MathMax(gLastBrokerProtectedFloor,floorMoney);
      gBrokerProfitProtectionReason="";
      uint rc=(uint)trade.ResultRetcode();
      LogEvent("BROKER_PROFIT_STOP_CONFIRMED",
               "Phase="+phase+" | Floor="+DoubleToString(floorMoney,2)+" | SL="+DoubleToString(solved,_Digits)+
               " | Retcode="+IntegerToString((int)rc));
      LUMPRO_WriteProfitProtectionTelemetry("BROKER_PROFIT_STOP_CONFIRMED",phase,
                                            LUMPRO_ProfitTargetMoney(gBasket.positions>1),solved,rc,"");
      return true;
     }

   gBrokerProfitProtectionState=BROKER_PROFIT_FAILED;
   gBrokerProfitProtectionReason="POSITION_MODIFY_FAILED";
   uint rc=(uint)trade.ResultRetcode();
   LogEvent("BROKER_PROFIT_STOP_FAILED",
            "Phase="+phase+" | Floor="+DoubleToString(floorMoney,2)+" | SL="+DoubleToString(solved,_Digits)+
            " | Reason=POSITION_MODIFY_FAILED | Retcode="+IntegerToString((int)rc));
   LUMPRO_WriteProfitProtectionTelemetry("BROKER_PROFIT_STOP_FAILED",phase,
                                         LUMPRO_ProfitTargetMoney(gBasket.positions>1),solved,rc,"POSITION_MODIFY_FAILED");
   return false;
  }

void LUMPRO_ResetProfitProtectionForBasketTransition()
  {
   // RC11: a transicao L0 -> basket nao pode apagar o latch nem reduzir floor.
   // Apenas estados legados pre-target sao neutralizados. O ledger permanece cumulativo.
   LUMPRO_RegisterCurrentEconomicOwnership();
   LUMPRO_UpdateBasketEconomicLedger(false,"SINGLE_TO_BASKET");

   ENUM_PROFIT_MANAGEMENT_MODE pm=(gContract.active?gContract.profitManagementMode:InpProfitManagementMode);
   if(pm==PROFIT_TARGET_TRAILING)
     {
      gPreTargetProtectionActive=false;
      if(!gProfitTargetReached)
        {
         gMoneyTrailActive=false;
         gMoneyFloor=0.0;
         gMaxTrailFloor=0.0;
         gLastCommittedMoneyPeak=gPeakNetMoney;
         gBrokerProfitProtectionState=BROKER_PROFIT_NONE;
         gBrokerProfitProtectionPrice=0.0;
         gLastBrokerProtectedFloor=0.0;
         gBrokerProfitProtectionReason="";
         if(gContract.active)
           {
            gContract.moneyTrailActive=false;
            gContract.moneyFloor=0.0;
            gContract.maxTrailFloor=0.0;
            gContract.preTargetProtectionEnabled=false;
           }
        }
      else
        {
         // TargetReached e um latch de ciclo. Nunca volta a false por Recovery.
         gMoneyTrailActive=true;
         gMoneyFloor=MathMax(gMoneyFloor,gMaxTrailFloor);
         gMaxTrailFloor=MathMax(gMaxTrailFloor,gMoneyFloor);
         if(gContract.active)
           {
            gContract.profitTargetReached=true;
            gContract.targetReachedTime=gProfitTargetReachedTime;
            gContract.targetReachedNet=gProfitTargetReachedNet;
            gContract.moneyTrailActive=true;
            gContract.moneyFloor=gMoneyFloor;
            gContract.maxTrailFloor=gMaxTrailFloor;
           }
        }
      LogEvent("PROFIT_STATE_PRESERVED_SINGLE_TO_BASKET",
               "TargetReached="+(gProfitTargetReached?"1":"0")+
               " | EconomicNet="+DoubleToString(gLastNetMoneyPnL,2)+
               " | Floor="+DoubleToString(gMoneyFloor,2)+
               " | Peak="+DoubleToString(gPeakNetMoney,2));
      return;
     }

   // Modo TRAILING puro: preserva o comportamento anterior de rebase economico,
   // sem conceder qualquer autoridade TARGET+TRAILING pre-target.
   gMoneyTrailActive=false;
   gPreTargetProtectionActive=false;
   gMoneyFloor=0.0;
   gPeakNetMoney=MathMax(0.0,gLastNetMoneyPnL);
   gLastCommittedMoneyPeak=gPeakNetMoney;
   gBrokerProfitProtectionState=BROKER_PROFIT_NONE;
   gBrokerProfitProtectionPrice=0.0;
   gLastBrokerProtectedFloor=0.0;
   gBrokerProfitProtectionReason="";
   LogEvent("PROFIT_PROTECTION_REBASED",
            "Reason=SINGLE_TO_BASKET | Mode=TRAILING | NetMoney="+DoubleToString(gPeakNetMoney,2)+
            " | Positions="+IntegerToString(gBasket.positions));
  }

void DoTrueMoneyTrailing(bool basketMode)
  {
   if(!gBasket.active || !gContract.active || gBasketMixedDirection || gExitPending) return;
   ENUM_PROFIT_MANAGEMENT_MODE pm=gContract.profitManagementMode;
   if(pm==PROFIT_TAKE_PROFIT) return;

   if(pm==PROFIT_TARGET_TRAILING) basketMode=LUMPRO_IsBasketLifecycle();
   double target=LUMPRO_ProfitTargetMoney(basketMode);
   double runnerDistance=(basketMode?gContract.basketTrailDistanceMoney:gContract.trailDistanceMoney);
   double step=(basketMode?gContract.basketTrailStepMoney:gContract.trailStepMoney);
   double minLock=gContract.minLockMoney;
   double activation=(basketMode?gContract.basketTrailActivationMoney:gContract.trailActivationMoney);
   double distance=runnerDistance;
   if(step<=0.0) step=0.01;

   if(!LUMPRO_UpdateBasketEconomicLedger(false,"PROFIT_MANAGER"))
     {
      // Accounting incompleto => fail-safe: nenhuma saida de lucro baseada em valor incerto.
      LUMPRO_WriteProfitDecisionTelemetry("PROFIT_MANAGER_ACCOUNTING_BLOCKED","History/economic ledger unavailable");
      return;
     }
   double current=gEconomicLedger.economicNet;
   double previousPeak=gPeakNetMoney;
   if(current>gPeakNetMoney) gPeakNetMoney=current;
   gEconomicLedger.economicPeakNet=MathMax(gEconomicLedger.economicPeakNet,gPeakNetMoney);
   gProfitDecisionPreviousFloor=gMoneyFloor;
   gProfitDecisionCandidateFloor=(gPeakNetMoney>0.0?gPeakNetMoney-runnerDistance:0.0);

   // RC11 - TARGET+TRAILING nao possui qualquer autoridade pre-target.
   if(pm==PROFIT_TARGET_TRAILING)
     {
      gPreTargetProtectionActive=false;
      gContract.preTargetProtectionEnabled=false;

      if(!gProfitTargetReached)
        {
         gProfitLifecycleState=PROFIT_TARGET_PENDING;
         gMoneyTrailActive=false;
         gMoneyFloor=0.0;
         gContract.moneyTrailActive=false;
         gContract.moneyFloor=0.0;
         if(!gProfitPendingLogged)
           {
            gProfitPendingLogged=true;
            LogEvent("PROFIT_TARGET_PENDING",
                     "Scope="+(basketMode?"BASKET":"SINGLE")+
                     " | Target="+DoubleToString(target,2)+
                     " | EconomicNet="+DoubleToString(current,2));
            LUMPRO_WriteProfitDecisionTelemetry("PROFIT_TARGET_PENDING","PreTargetProtectionAuthority=DISABLED");
           }
         if(target<=0.0 || current<target)
           {
            if(previousPeak!=gPeakNetMoney)
               LUMPRO_WriteBasketEconomicSnapshot("BASKET_ECONOMIC_SNAPSHOT");
            return;
           }

         // Latch irreversivel durante o ciclo.
         gProfitTargetReached=true;
         gProfitTargetReachedTime=TimeCurrent();
         gProfitTargetReachedNet=current;
         gProfitLifecycleState=PROFIT_TARGET_REACHED;
         gMoneyTrailActive=true;
         gSingleDynamicTrailActive=!basketMode;
         gBasketDynamicTrailActive=basketMode;
         gLastCommittedMoneyPeak=gPeakNetMoney;
         gProfitDecisionPreviousFloor=0.0;
         gMoneyFloor=target;                  // piso inicial normativo
         gProfitDecisionCandidateFloor=gPeakNetMoney-runnerDistance;
         gMaxTrailFloor=MathMax(gMaxTrailFloor,target);
         gEconomicLedger.targetReached=true;
         gEconomicLedger.targetReachedTime=gProfitTargetReachedTime;
         gEconomicLedger.targetReachedNet=current;
         gEconomicLedger.targetMoney=target;
         gEconomicLedger.profitFloor=gMoneyFloor;
         gEconomicLedger.maxTrailFloor=gMaxTrailFloor;
         gContract.profitTargetReached=true;
         gContract.targetReachedTime=gProfitTargetReachedTime;
         gContract.targetReachedNet=current;
         gContract.moneyTrailActive=true;
         gContract.moneyFloor=gMoneyFloor;
         gContract.maxTrailFloor=gMaxTrailFloor;
         gContract.peakNetMoney=gPeakNetMoney;

         string scope=(basketMode?"BASKET":"SINGLE");
         LogEvent("PROFIT_TARGET_REACHED",
                  "Scope="+scope+" | Target="+DoubleToString(target,2)+
                  " | EconomicNet="+DoubleToString(current,2)+
                  " | InitialFloor="+DoubleToString(gMoneyFloor,2));
         LUMPRO_WriteProfitProtectionTelemetry("PROFIT_TARGET_REACHED",scope,target,gBrokerProfitProtectionPrice,0,"");
         LUMPRO_WriteProfitDecisionTelemetry("PROFIT_TARGET_REACHED","Target latch set");

         bool persisted=PersistBasketState("PROFIT_TARGET_LATCH");
         LogEvent("PROFIT_TARGET_LATCH_PERSISTED",
                  "Result="+(persisted?"OK":"FAILED")+
                  " | TargetReachedTime="+TimeToString(gProfitTargetReachedTime,TIME_DATE|TIME_SECONDS)+
                  " | TargetReachedNet="+DoubleToString(gProfitTargetReachedNet,2));
         LUMPRO_WriteProfitDecisionTelemetry("PROFIT_TARGET_LATCH_PERSISTED",persisted?"OK":"FAILED");

         gProfitLifecycleState=RUNNER_ACTIVE;
         LogEvent("RUNNER_ACTIVATED",
                  "Scope="+scope+" | Peak="+DoubleToString(gPeakNetMoney,2)+
                  " | Floor="+DoubleToString(gMoneyFloor,2)+
                  " | RunnerDistance="+DoubleToString(runnerDistance,2));
         LUMPRO_WriteProfitProtectionTelemetry("RUNNER_ACTIVATED",scope,target,gBrokerProfitProtectionPrice,0,
                                               "RunnerDistance="+DoubleToString(runnerDistance,2));
         LUMPRO_WriteProfitDecisionTelemetry("RUNNER_ACTIVATED","");

         bool brokerOk=LUMPRO_ApplyBrokerProfitProtection(gMoneyFloor,"RUNNER");
         if(brokerOk)
           {
            LogEvent("RUNNER_FLOOR_BROKER_PROTECTED","Floor="+DoubleToString(gMoneyFloor,2));
            LUMPRO_WriteProfitDecisionTelemetry("RUNNER_FLOOR_BROKER_PROTECTED","");
           }
         else
           {
            LogEvent("RUNNER_FLOOR_SOFTWARE_FALLBACK","Floor="+DoubleToString(gMoneyFloor,2)+" | BrokerState="+LUMPRO_BrokerProfitProtectionStateText());
            LUMPRO_WriteProfitDecisionTelemetry("RUNNER_FLOOR_SOFTWARE_FALLBACK","Tick monitoring active");
           }
         PersistBasketState("RUNNER_ACTIVATED");
        }

      // Uma vez latched, TargetReached nunca volta a false neste basket.
      gProfitTargetReached=true;
      gContract.profitTargetReached=true;
      gMoneyTrailActive=true;
      gContract.moneyTrailActive=true;
      if(gProfitTargetReachedTime==0) gProfitTargetReachedTime=gContract.targetReachedTime;
      if(gProfitTargetReachedNet==0.0) gProfitTargetReachedNet=gContract.targetReachedNet;
      if(gMoneyFloor<target) gMoneyFloor=target;
      if(gMaxTrailFloor<target) gMaxTrailFloor=target;

      if(current>previousPeak)
        {
         LogEvent("RUNNER_PEAK_UPDATED","Peak="+DoubleToString(gPeakNetMoney,2)+" | EconomicNet="+DoubleToString(current,2));
         LUMPRO_WriteProfitDecisionTelemetry("RUNNER_PEAK_UPDATED","");
        }

      double previousFloor=gMoneyFloor;
      double candidate=gPeakNetMoney-runnerDistance;
      double effective=MathMax(target,MathMax(candidate,previousFloor));
      bool stepReady=(gPeakNetMoney>=gLastCommittedMoneyPeak+step);
      if(effective>previousFloor+0.0000001 && stepReady)
        {
         gProfitDecisionPreviousFloor=previousFloor;
         gProfitDecisionCandidateFloor=candidate;
         gLastCommittedMoneyPeak=gPeakNetMoney;
         gMoneyFloor=effective;
         gMaxTrailFloor=MathMax(gMaxTrailFloor,gMoneyFloor);
         gContract.moneyFloor=gMoneyFloor;
         gContract.maxTrailFloor=gMaxTrailFloor;
         gContract.lastCommittedMoneyPeak=gLastCommittedMoneyPeak;
         gContract.peakNetMoney=gPeakNetMoney;
         gProfitLifecycleState=PROFIT_FLOOR_ACTIVE;
         LogEvent("RUNNER_FLOOR_UPDATED",
                  "Peak="+DoubleToString(gPeakNetMoney,2)+
                  " | Candidate="+DoubleToString(candidate,2)+
                  " | PreviousFloor="+DoubleToString(previousFloor,2)+
                  " | EffectiveFloor="+DoubleToString(gMoneyFloor,2));
         LUMPRO_WriteProfitProtectionTelemetry("RUNNER_FLOOR_UPDATED",basketMode?"BASKET":"SINGLE",target,gBrokerProfitProtectionPrice,0,
                                               "Candidate="+DoubleToString(candidate,2)+" | PreviousFloor="+DoubleToString(previousFloor,2));
         LUMPRO_WriteProfitDecisionTelemetry("RUNNER_FLOOR_UPDATED","");
         bool brokerOk=LUMPRO_ApplyBrokerProfitProtection(gMoneyFloor,"RUNNER");
         if(brokerOk)
           {
            LogEvent("RUNNER_FLOOR_BROKER_PROTECTED","Floor="+DoubleToString(gMoneyFloor,2));
            LUMPRO_WriteProfitDecisionTelemetry("RUNNER_FLOOR_BROKER_PROTECTED","");
           }
         else
           {
            LogEvent("RUNNER_FLOOR_SOFTWARE_FALLBACK","Floor="+DoubleToString(gMoneyFloor,2)+" | BrokerState="+LUMPRO_BrokerProfitProtectionStateText());
            LUMPRO_WriteProfitDecisionTelemetry("RUNNER_FLOOR_SOFTWARE_FALLBACK","Tick monitoring active");
           }
         PersistBasketState("RUNNER_FLOOR_UPDATED");
        }
      else if(gMoneyFloor>0.0 &&
              (gBrokerProfitProtectionState==BROKER_PROFIT_PENDING || gBrokerProfitProtectionState==BROKER_PROFIT_FAILED))
        {
         bool brokerOk=LUMPRO_ApplyBrokerProfitProtection(gMoneyFloor,"RUNNER");
         if(!brokerOk) LUMPRO_WriteProfitDecisionTelemetry("RUNNER_FLOOR_SOFTWARE_FALLBACK","Retry broker protection pending");
        }

      // Atualiza espelho do ledger depois das mutacoes do floor.
      gEconomicLedger.targetReached=true;
      gEconomicLedger.targetReachedTime=gProfitTargetReachedTime;
      gEconomicLedger.targetReachedNet=gProfitTargetReachedNet;
      gEconomicLedger.profitFloor=gMoneyFloor;
      gEconomicLedger.maxTrailFloor=gMaxTrailFloor;
      gEconomicLedger.economicPeakNet=MathMax(gEconomicLedger.economicPeakNet,gPeakNetMoney);

      if(gMoneyFloor>0.0 && current<=gMoneyFloor)
        {
         gProfitLifecycleState=PROFIT_EXIT_PENDING;
         gBasketExitAuthority="PROFIT_MANAGEMENT";
         gBasketExitReason="PROFIT_FLOOR_EXIT";
         LogEvent("PROFIT_EXIT_REQUESTED",
                  "CurrentNet="+DoubleToString(current,2)+
                  " | Floor="+DoubleToString(gMoneyFloor,2)+
                  " | Peak="+DoubleToString(gPeakNetMoney,2)+
                  " | BrokerProtection="+LUMPRO_BrokerProfitProtectionStateText());
         LUMPRO_WriteProfitProtectionTelemetry("PROFIT_EXIT_REQUESTED",basketMode?"BASKET":"SINGLE",target,gBrokerProfitProtectionPrice,0,
                                               "CurrentNet="+DoubleToString(current,2));
         LUMPRO_WriteProfitDecisionTelemetry("PROFIT_EXIT_REQUESTED","");
         CloseAllBasketPositions("PROFIT_FLOOR_EXIT");
        }
      return;
     }

   // TRAILING puro preservado: sem target latch, mas agora alimentado pelo ledger economico.
   if(activation<=0.0 || distance<=0.0) return;
   if(!gMoneyTrailActive)
     {
      if(gPeakNetMoney<activation) return;
      gMoneyTrailActive=true;
      gLastCommittedMoneyPeak=gPeakNetMoney;
      gMoneyFloor=MathMax(minLock,gPeakNetMoney-distance);
      gMaxTrailFloor=MathMax(gMaxTrailFloor,gMoneyFloor);
      gSingleDynamicTrailActive=!basketMode;
      gBasketDynamicTrailActive=basketMode;
      LogEvent("PROFIT_TRAIL_ACTIVATED",
               "Scope="+(basketMode?"BASKET":"SINGLE")+
               " | EconomicNet="+DoubleToString(current,2)+
               " | Peak="+DoubleToString(gPeakNetMoney,2)+
               " | Floor="+DoubleToString(gMoneyFloor,2)+
               " | Distance="+DoubleToString(distance,2));
      LUMPRO_ApplyBrokerProfitProtection(gMoneyFloor,"TRAILING");
      PersistBasketState("PROFIT_TRAIL_ACTIVATED");
     }

   if(gPeakNetMoney>=gLastCommittedMoneyPeak+step)
     {
      gLastCommittedMoneyPeak=gPeakNetMoney;
      double nf=MathMax(minLock,gPeakNetMoney-distance);
      if(nf>gMoneyFloor)
        {
         gMoneyFloor=nf;
         gMaxTrailFloor=MathMax(gMaxTrailFloor,gMoneyFloor);
         LogEvent("MONEY_TRAIL_FLOOR_UPDATED",
                  "Peak="+DoubleToString(gPeakNetMoney,2)+" | Floor="+DoubleToString(gMoneyFloor,2));
         LUMPRO_ApplyBrokerProfitProtection(gMoneyFloor,"TRAILING");
         PersistBasketState("MONEY_TRAIL_FLOOR_UPDATED");
        }
     }
   else if(gMoneyFloor>0.0 &&
           (gBrokerProfitProtectionState==BROKER_PROFIT_PENDING || gBrokerProfitProtectionState==BROKER_PROFIT_FAILED))
      LUMPRO_ApplyBrokerProfitProtection(gMoneyFloor,"TRAILING");

   if(gMoneyTrailActive && gMoneyFloor>0.0 && current<=gMoneyFloor)
     {
      gBasketExitAuthority="PROFIT_MANAGEMENT";
      gBasketExitReason="PROFIT_FLOOR_EXIT";
      CloseAllBasketPositions("PROFIT_FLOOR_EXIT");
     }
  }

string RecoveryThesisToString(ENUM_RECOVERY_THESIS_STATE s)
  { if(s==RECOVERY_THESIS_INVALIDATED)return "INVALIDATED"; if(s==RECOVERY_THESIS_WARNING)return "WARNING"; return "VALID"; }

ENUM_NEWS_STATE GetNewsState(string &name,string &currency,datetime &when)
  {
   name=""; currency=""; when=0;
   bool enabled=(gContract.active?gContract.useNewsFilter:InpUseNewsFilter);
   if(!enabled)
     {
      gNewsState=NEWS_CLEAR;
      LUMPRO_RecordNativeNewsIfChanged("FILTER_DISABLED","",0,gNewsState);
      return gNewsState;
     }

   bool tester=(bool)MQLInfoInteger(MQL_TESTER);
   bool bypass=(gContract.active?gContract.testerAllowNewsBypass:InpTesterAllowNewsBypass);
   if(tester)
     {
      if(bypass)
        {
         gNewsState=NEWS_CLEAR;
         LUMPRO_RecordNativeNewsIfChanged("TESTER_EXPLICIT_BYPASS","",0,gNewsState);
         return gNewsState;
        }
      gNewsState=NEWS_UNAVAILABLE;
      LUMPRO_RecordNativeNewsIfChanged("TESTER_NEWS_FILTER_UNAVAILABLE","",0,gNewsState);
      return gNewsState;
     }

   datetime now=TimeTradeServer(); if(now<=0) now=TimeCurrent();
   LUMPRO_RefreshNextRelevantCalendar(now,false);
   if(gLastNewsCheck>0 && (now-gLastNewsCheck)<15)
     {
      name=gCachedNewsName; currency=gCachedNewsCurrency; when=gCachedNewsTime;
      LUMPRO_RecordNativeNewsIfChanged(name,currency,when,gNewsState);
      return gNewsState;
     }

   gLastNewsCheck=now;
   gCachedNewsBlocked=false;
   gCachedNewsName="";
   gCachedNewsCurrency="";
   gCachedNewsTime=0;
   gCachedNewsImportance=CALENDAR_IMPORTANCE_NONE;
   gNewsState=NEWS_CLEAR;

   string currencies[3];
   currencies[0]=SymbolInfoString(_Symbol,SYMBOL_CURRENCY_BASE);
   currencies[1]=SymbolInfoString(_Symbol,SYMBOL_CURRENCY_PROFIT);
   currencies[2]=SymbolInfoString(_Symbol,SYMBOL_CURRENCY_MARGIN);

   bool anyQuery=false;
   int beforeMin=(gContract.active?gContract.minutesBeforeNews:InpMinutesBeforeNews);
   int afterMin=(gContract.active?gContract.minutesAfterNews:InpMinutesAfterNews);
   ENUM_CALENDAR_EVENT_IMPORTANCE imp=(gContract.active?gContract.minNewsImportance:InpMinNewsImportance);

   for(int c=0;c<3;c++)
     {
      string cur=currencies[c];
      if(cur=="") continue;
      bool dup=false;
      for(int j=0;j<c;j++) if(currencies[j]==cur) { dup=true; break; }
      if(dup) continue;

      MqlCalendarValue values[];
      ResetLastError();
      int total=CalendarValueHistory(values,now-afterMin*60,now+beforeMin*60,"",cur);
      if(total<0)
        {
         gNewsState=NEWS_UNAVAILABLE;
         continue;
        }

      anyQuery=true;
      for(int i=0;i<total;i++)
        {
         MqlCalendarEvent ev;
         if(!CalendarEventById(values[i].event_id,ev)) continue;
         if(ev.time_mode!=CALENDAR_TIMEMODE_DATETIME || ev.importance<imp) continue;
         datetime t=values[i].time;
         if(now<t-beforeMin*60 || now>t+afterMin*60) continue;
         if(!gCachedNewsBlocked ||
            MathAbs((double)(t-now))<MathAbs((double)(gCachedNewsTime-now)))
           {
            gCachedNewsBlocked=true;
            gCachedNewsName=ev.name;
            gCachedNewsCurrency=cur;
            gCachedNewsTime=t;
            gCachedNewsImportance=ev.importance;
           }
        }
     }

   if(!anyQuery && gNewsState==NEWS_UNAVAILABLE)
     {
      name="CALENDAR_UNAVAILABLE";
      LUMPRO_RecordNativeNewsIfChanged(name,"",0,gNewsState);
      return gNewsState;
     }

   if(gCachedNewsBlocked) gNewsState=NEWS_BLOCKED;
   else if(gNewsState!=NEWS_UNAVAILABLE) gNewsState=NEWS_CLEAR;

   name=gCachedNewsName;
   currency=gCachedNewsCurrency;
   when=gCachedNewsTime;
   LUMPRO_RecordNativeNewsIfChanged(name,currency,when,gNewsState);
   return gNewsState;
  }

string LUMPRO_CalendarImportanceText(ENUM_CALENDAR_EVENT_IMPORTANCE importance)
  {
   if(importance>=CALENDAR_IMPORTANCE_HIGH) return "ALTA";
   if(importance>=CALENDAR_IMPORTANCE_MODERATE) return "MEDIA";
   if(importance>=CALENDAR_IMPORTANCE_LOW) return "BAIXA";
   return "N/A";
  }

void LUMPRO_RefreshNextRelevantCalendar(datetime now,bool force)
  {
   bool calendarEnabled=(gContract.active?gContract.useNewsFilter:InpUseNewsFilter);
   if(!calendarEnabled)
     {
      gCalendarNextValid=false;
      gCalendarQueryAvailable=true;
      gCalendarQueryResult="FILTER_DISABLED";
      return;
     }
   if((bool)MQLInfoInteger(MQL_TESTER))
     {
      gCalendarNextValid=false;
      gCalendarQueryAvailable=false;
      gCalendarQueryResult="TESTER_CALENDAR_UNAVAILABLE";
      return;
     }
   if(!force && gCalendarLastQuery>0 && (now-gCalendarLastQuery)<60) return;
   gCalendarLastQuery=now;
   gCalendarNextValid=false;
   gCalendarQueryAvailable=false;
   gCalendarNextName="";
   gCalendarNextCurrency="";
   gCalendarNextTime=0;
   gCalendarNextImportance=CALENDAR_IMPORTANCE_NONE;
   gCalendarQueryResult="NO_DATA";

   int hours=InpCalendarLookaheadHours;
   if(hours<1) hours=1;
   if(hours>168) hours=168;
   datetime to=now+hours*3600;
   string currencies[3];
   currencies[0]=SymbolInfoString(_Symbol,SYMBOL_CURRENCY_BASE);
   currencies[1]=SymbolInfoString(_Symbol,SYMBOL_CURRENCY_PROFIT);
   currencies[2]=SymbolInfoString(_Symbol,SYMBOL_CURRENCY_MARGIN);
   ENUM_CALENDAR_EVENT_IMPORTANCE imp=(gContract.active?gContract.minNewsImportance:InpMinNewsImportance);

   bool anyQuery=false;
   for(int c=0;c<3;c++)
     {
      string cur=currencies[c];
      if(cur=="") continue;
      bool dup=false;
      for(int j=0;j<c;j++) if(currencies[j]==cur) { dup=true; break; }
      if(dup) continue;

      MqlCalendarValue values[];
      ResetLastError();
      int total=CalendarValueHistory(values,now,to,"",cur);
      if(total<0) continue;
      anyQuery=true;
      for(int i=0;i<total;i++)
        {
         MqlCalendarEvent ev;
         if(!CalendarEventById(values[i].event_id,ev)) continue;
         if(ev.time_mode!=CALENDAR_TIMEMODE_DATETIME || ev.importance<imp) continue;
         datetime t=values[i].time;
         if(t<now || t>to) continue;
         if(!gCalendarNextValid || t<gCalendarNextTime)
           {
            gCalendarNextValid=true;
            gCalendarNextName=ev.name;
            gCalendarNextCurrency=cur;
            gCalendarNextTime=t;
            gCalendarNextImportance=ev.importance;
           }
        }
     }

   gCalendarQueryAvailable=anyQuery;
   if(anyQuery)
     {
      gCalendarLastSuccess=now;
      gCalendarQueryResult=(gCalendarNextValid?"NEXT_EVENT_FOUND":"NO_RELEVANT_EVENT");
     }
   else
      gCalendarQueryResult="CALENDAR_QUERY_FAILED";
   LUMPRO_WriteCalendarTelemetry("REFRESH");
  }

string LUMPRO_CalendarOperationalState()
  {
   bool calendarEnabled=(gContract.active?gContract.useNewsFilter:InpUseNewsFilter);
   if(!calendarEnabled) return "DESATIVADO";
   if(gNewsState==NEWS_UNAVAILABLE || !gCalendarQueryAvailable) return "INDISPONÍVEL";
   datetime now=TimeTradeServer(); if(now<=0) now=TimeCurrent();
   if(gNewsState==NEWS_BLOCKED && gCachedNewsTime>0)
     return (gCachedNewsTime>=now ? "BLOQUEADO" : "PÓS-NOTÍCIA");
   if(gCalendarNextValid)
     {
      long sec=(long)(gCalendarNextTime-now);
      if(sec>InpMinutesBeforeNews*60 && sec<=2*3600) return "ATENÇÃO";
     }
   return "LIVRE";
  }

string LUMPRO_CalendarDetailText()
  {
   bool calendarEnabled=(gContract.active?gContract.useNewsFilter:InpUseNewsFilter);
   if(!calendarEnabled) return "Filtro de calendário econômico desligado";
   if(gNewsState==NEWS_UNAVAILABLE || !gCalendarQueryAvailable) return "Calendário econômico sem dados";
   datetime now=TimeTradeServer(); if(now<=0) now=TimeCurrent();

   if(gNewsState==NEWS_BLOCKED && gCachedNewsTime>0)
     {
      long delta=(long)(gCachedNewsTime-now);
      if(delta>=0)
        return gCachedNewsCurrency+" | "+gCachedNewsName+" | em "+IntegerToString((int)MathMax(0,delta/60))+"min";
      int ago=(int)(-delta/60);
      int left=MathMax(0,InpMinutesAfterNews-ago);
      return gCachedNewsCurrency+" | "+gCachedNewsName+" | saiu há "+IntegerToString(ago)+"min | libera em "+IntegerToString(left)+"min";
     }

   if(!gCalendarNextValid) return "Sem notícia relevante nas próximas "+IntegerToString(InpCalendarLookaheadHours)+"h";

   long sec=(long)(gCalendarNextTime-now);
   if(sec<0) sec=0;
   string eta;
   if(sec>=3600) eta=IntegerToString((int)(sec/3600))+"h"+StringFormat("%02d",(int)((sec%3600)/60));
   else eta=IntegerToString((int)(sec/60))+"min";
   return gCalendarNextCurrency+" | "+gCalendarNextName+" | "+LUMPRO_CalendarImportanceText(gCalendarNextImportance)+" | "+
          TimeToString(gCalendarNextTime,TIME_MINUTES)+" | em "+eta;
  }

void LUMPRO_WriteCalendarTelemetry(string trigger)
  {
   string header="Trigger;CalendarOperationalState;BlockingEvent;BlockingCurrency;BlockingImportance;BlockingEventTime;NextRelevantEvent;NextRelevantCurrency;NextRelevantImportance;NextRelevantTime;SecondsToNextEvent;LookaheadHours;BeforeBlockMinutes;AfterBlockMinutes;LastCalendarSuccess;CalendarQueryResult";
   datetime now=TimeTradeServer(); if(now<=0) now=TimeCurrent();
   long sec=(gCalendarNextValid?(long)(gCalendarNextTime-now):-1);
   string line=LUMPRO_CsvEscape(trigger)+";"+LUMPRO_CsvEscape(LUMPRO_CalendarOperationalState())+";"+
               LUMPRO_CsvEscape(gCachedNewsName)+";"+LUMPRO_CsvEscape(gCachedNewsCurrency)+";"+
               (gCachedNewsBlocked?LUMPRO_CalendarImportanceText(gCachedNewsImportance):"")+";"+
               (gCachedNewsTime>0?TimeToString(gCachedNewsTime,TIME_DATE|TIME_SECONDS):"")+";"+
               LUMPRO_CsvEscape(gCalendarNextName)+";"+LUMPRO_CsvEscape(gCalendarNextCurrency)+";"+
               (gCalendarNextValid?LUMPRO_CalendarImportanceText(gCalendarNextImportance):"")+";"+
               (gCalendarNextTime>0?TimeToString(gCalendarNextTime,TIME_DATE|TIME_SECONDS):"")+";"+
               IntegerToString((int)sec)+";"+IntegerToString(InpCalendarLookaheadHours)+";"+
               IntegerToString(InpMinutesBeforeNews)+";"+IntegerToString(InpMinutesAfterNews)+";"+
               (gCalendarLastSuccess>0?TimeToString(gCalendarLastSuccess,TIME_DATE|TIME_SECONDS):"")+";"+
               LUMPRO_CsvEscape(gCalendarQueryResult);
   LUMPRO_TelemetryWriteRaw("CALENDAR_STATE",header,line,false);
  }

bool IsRecoveryShockBlocked(double atr,string &reason)
  {
   reason=""; double mult=(gContract.active?gContract.recoveryShockATRMultiplier:InpRecoveryShockATRMultiplier); if(mult<=0.0 || atr<=0.0)return false;
   double hi=iHigh(_Symbol,PERIOD_M1,0),lo=iLow(_Symbol,PERIOD_M1,0); if(hi<=0.0 || lo<=0.0)return false;
   double range=hi-lo; if(range>=mult*atr) { reason="RECOVERY_BLOCKED_SHOCK"; return true; }
   return false;
  }

void EvaluateRecoveryThesisOnClosedBar()
  {
   if(!gContract.active || !gBasket.active || gBasketMixedDirection || gContract.thesisState==RECOVERY_THESIS_INVALIDATED) return;
   datetime bar=iTime(_Symbol,PERIOD_M1,1); if(bar<=0 || bar==gLastThesisEvalBar)return; gLastThesisEvalBar=bar;
   if(!RefreshIndicators())return; double bf=0.0,sf=0.0; CalculateFlowScores(bf,sf,false);
   bool trendOpp=false,flowOpp=false;
   if(gBasket.direction==POSITION_TYPE_BUY) { trendOpp=IsTrendAllowed(-1); flowOpp=(sf>=InpMinFlowScore && sf>=bf+InpFlowDominance); }
   else { trendOpp=IsTrendAllowed(1); flowOpp=(bf>=InpMinFlowScore && bf>=sf+InpFlowDominance); }
   if(trendOpp && flowOpp)
     {
      gContract.thesisConfirmCount++;
      if(gContract.thesisConfirmCount>=2) { gContract.thesisState=RECOVERY_THESIS_INVALIDATED; gLastPrimaryBlockReason="RECOVERY_CHAIN_FROZEN_THESIS_INVALIDATED"; LogEvent("RECOVERY_THESIS_INVALIDATED","Bar="+TimeToString(bar,TIME_DATE|TIME_MINUTES)+" | BuyFlow="+DoubleToString(bf,1)+" | SellFlow="+DoubleToString(sf,1)+" | ConfirmBars="+IntegerToString(gContract.thesisConfirmCount)); }
      else { gContract.thesisState=RECOVERY_THESIS_WARNING; LogEvent("RECOVERY_THESIS_WARNING","Reason=OPPOSITION_1_OF_2 | BuyFlow="+DoubleToString(bf,1)+" | SellFlow="+DoubleToString(sf,1)); }
     }
   else
     {
      gContract.thesisConfirmCount=0;
      if(trendOpp || flowOpp) { gContract.thesisState=RECOVERY_THESIS_WARNING; LogEvent("RECOVERY_THESIS_WARNING","Reason="+(trendOpp?"TREND_OPPOSITE":"FLOW_OPPOSITE")+" | BuyFlow="+DoubleToString(bf,1)+" | SellFlow="+DoubleToString(sf,1)); }
      else gContract.thesisState=RECOVERY_THESIS_VALID;
     }
   PersistBasketState("THESIS_EVAL");
  }

double GetOwnFloatingPnL()
  {
   double v=0.0;
   for(int i=0;i<PositionsTotal();i++)
     { string sym=PositionGetSymbol(i); if(sym!=_Symbol) continue; if((ulong)PositionGetInteger(POSITION_MAGIC)!=InpMagicNumber) continue; v+=PositionGetDouble(POSITION_PROFIT)+PositionGetDouble(POSITION_SWAP); }
   return v;
  }

int CfgMaxRecoveryLevels() { return (gContract.active ? gContract.maxRecoveryLevels : InpMaxRecoveryLevels); }
double CfgMultiplier() { return (gContract.active ? gContract.multiplier : InpMultiplier); }
double CfgMaxBasketVolume() { return (gContract.active ? gContract.maxBasketVolume : InpMaxBasketVolume); }
double CfgMinStopRoomGrids() { return (gContract.active ? gContract.minStopRoomGrids : InpMinStopRoomGrids); }
double CfgMinMarginLevelPct() { return (gContract.active ? gContract.minMarginLevelPct : InpMinMarginLevelPct); }
double CfgMaxSpreadATRPercent() { return (gContract.active ? gContract.maxSpreadATRPercent : InpMaxSpreadATRPercent); }
bool CfgCatastrophicRequired()
  {
   bool emergencyEnabled=(gContract.active?gContract.emergencyProtectionEnabled:InpEmergencyProtectionEnabled);
   ENUM_EMERGENCY_MODE mode=(gContract.active?gContract.emergencyMode:InpEmergencyMode);
   bool brokerMappable=(mode==EMERGENCY_ACCOUNT_EQUITY || mode==EMERGENCY_EQUITY_OR_MARGIN);
   bool configured=(gContract.active?gContract.catastrophicRequired:InpRequireCatastrophicBrokerStop);
   return (emergencyEnabled && brokerMappable && configured);
  }
bool CfgRecoveryExposureCapEnabled() { return InpRecoveryExposureCapEnabled; }
bool CfgNewsBlocksNewBasket() { return InpNewsBlocksNewBasket; }
bool CfgNewsBlocksRecovery() { return InpNewsBlocksRecovery; }
ENUM_RECOVERY_GRID_MODE CfgGridMode() { return (gContract.active ? gContract.gridMode : InpRecoveryGridMode); }
int CfgGridDistancePoints() { return (gContract.active ? gContract.gridDistancePoints : InpGridDistancePoints); }
double CfgGridATRMultiplier() { return (gContract.active ? gContract.gridATRMultiplier : InpGridATRMultiplier); }
int CfgGridMinPoints() { return (gContract.active ? gContract.gridMinPoints : InpGridMinPoints); }
int CfgGridMaxPoints() { return (gContract.active ? gContract.gridMaxPoints : InpGridMaxPoints); }
ENUM_BASKET_STOP_MODE CfgBasketStopMode() { return (gContract.active ? gContract.basketStopMode : InpBasketStopMode); }
int CfgInitialTPPoints() { return (gContract.active ? gContract.initialTPPoints : InpInitialTPPoints); }
int CfgBasketTPPoints() { return (gContract.active ? gContract.basketTPPoints : InpBasketTPPoints); }
bool CfgUseElasticTP() { return false; }
ENUM_TRAIL_UNIT CfgTrailUnit() { return (gContract.active ? gContract.trailUnit : InpTrailUnit); }

double EffectiveBasketRiskBudgetMoney()
  {
   // Loss Management e Recovery Exposure Cap sao autoridades independentes.
   ENUM_BASKET_STOP_MODE sm=CfgBasketStopMode();
   bool lossEnabled=(gContract.active?gContract.lossManagementEnabled:InpLossManagementEnabled);
   if(lossEnabled && sm!=BASKET_STOP_DISABLED)
     {
      if(sm==BASKET_STOP_MONEY) return (gContract.active?gContract.basketRiskBudgetMoney:InpBasketStopMoney);
      if(sm==BASKET_STOP_EQUITY_PERCENT)
        {
         double eq=(gContract.active?gContract.basketRiskBudgetMoney:AccountInfoDouble(ACCOUNT_EQUITY)*InpBasketStopPercent/100.0);
         return MathMax(0.0,eq);
        }
     }

   // RC11-S1: OFF precisa ser OFF de verdade; nao usar valor sentinela gigantesco.
   if(!CfgRecoveryExposureCapEnabled()) return 0.0;

   ENUM_RECOVERY_RISK_CAP_MODE mode=(gContract.active?gContract.recoveryRiskCapMode:InpRecoveryExposureCapMode);
   if(mode==RECOVERY_RISK_CAP_MONEY) return (gContract.active?gContract.recoveryRiskCapMoney:InpRecoveryExposureCapMoney);
   double pct=(gContract.active?gContract.recoveryRiskCapPercent:InpRecoveryExposureCapPercent);
   double base=AccountInfoDouble(ACCOUNT_EQUITY);
   return MathMax(0.0,base*pct/100.0);
  }

double ComputeCatastrophicStopPrice()
  {
   // RC11: Catastrophic Broker Protection pertence exclusivamente a Emergency.
   // Recovery exposure cap e ordinary Loss Management nao fornecem exit authority aqui.
   if(!gBasket.active || gBasketMixedDirection || !CfgCatastrophicRequired()) return 0.0;
   bool emergencyEnabled=(gContract.active?gContract.emergencyProtectionEnabled:InpEmergencyProtectionEnabled);
   ENUM_EMERGENCY_MODE mode=(gContract.active?gContract.emergencyMode:InpEmergencyMode);
   double emergencyLossPct=(gContract.active?gContract.emergencyAccountLossPct:InpEmergencyAccountLossPct);
   if(!emergencyEnabled || emergencyLossPct<=0.0 ||
      (mode!=EMERGENCY_ACCOUNT_EQUITY && mode!=EMERGENCY_EQUITY_OR_MARGIN)) return 0.0;

   double point=SymbolInfoDouble(_Symbol,SYMBOL_POINT);
   double bid=SymbolInfoDouble(_Symbol,SYMBOL_BID),ask=SymbolInfoDouble(_Symbol,SYMBOL_ASK);
   if(point<=0.0 || bid<=0.0 || ask<=0.0 || gBasket.totalVolume<=0.0) return 0.0;

   double balance=AccountInfoDouble(ACCOUNT_BALANCE);
   double budget=MathMax(0.0,balance*emergencyLossPct/100.0);
   if(budget<=0.0) return 0.0;
   double current=GetOwnFloatingPnL();
   double remaining=budget+current; // current negativo reduz o espaco ate o limite de emergencia.
   if(remaining<=0.0) return 0.0;

   double tickValue=SymbolInfoDouble(_Symbol,SYMBOL_TRADE_TICK_VALUE);
   double tickSize=SymbolInfoDouble(_Symbol,SYMBOL_TRADE_TICK_SIZE);
   if(tickValue<=0.0 || tickSize<=0.0) return 0.0;
   double moneyPerPrice=gBasket.totalVolume*tickValue/tickSize;
   if(moneyPerPrice<=0.0) return 0.0;
   double dist=remaining/moneyPerPrice;
   int dir=(gBasket.direction==POSITION_TYPE_BUY?1:-1);
   return NormalizeDouble((dir>0?bid-dist:ask+dist),_Digits);
  }

bool ApplyCatastrophicBrokerProtection(string cause)
  {
   if(!gBasket.active || !CfgCatastrophicRequired()) return true;
   if(gBasketMixedDirection) return false;
   double stop=ComputeCatastrophicStopPrice(); if(stop<=0.0) return false;
   int dir=(gBasket.direction==POSITION_TYPE_BUY?1:-1); bool ok=true; int modified=0; double confirmedStop=0.0;
   for(int i=PositionsTotal()-1;i>=0;i--)
     { string sym=PositionGetSymbol(i); if(sym!=_Symbol) continue; if((ulong)PositionGetInteger(POSITION_MAGIC)!=InpMagicNumber) continue;
       long pid=(long)PositionGetInteger(POSITION_IDENTIFIER); if(gContract.active && !LUMPRO_IsEconomicOwnedPositionId(pid)) continue;
       ulong ticket=(ulong)PositionGetInteger(POSITION_TICKET); double tp=PositionGetDouble(POSITION_TP); double currentSL=PositionGetDouble(POSITION_SL); double sl=stop;
       // Nunca afrouxar uma protecao mais apertada ja confirmada (trailing/stop anterior).
       if(currentSL>0.0) sl=(dir>0?MathMax(sl,currentSL):MathMin(sl,currentSL));
       if(!AdjustProtectionPrices(dir,sl,tp)) { ok=false; continue; }
       if(!SafePositionModify(ticket,sl,tp,"CATASTROPHIC")) ok=false; else { modified++; if(confirmedStop==0.0 || (dir>0?sl>confirmedStop:sl<confirmedStop)) confirmedStop=sl; } }
   if(ok && confirmedStop>0.0) gContract.catastrophicStopPrice=confirmedStop; else gContract.catastrophicStopPrice=stop;
   gContract.catastrophicConfirmed=ok; gCatastrophicProtectionFailed=!ok;
   LogEvent(ok?"CATASTROPHIC_PROTECTION_CONFIRMED":"CATASTROPHIC_PROTECTION_FAILED","Authority=EMERGENCY_PROTECTION | Scope=CATASTROPHIC | Cause="+cause+" | Stop="+DoubleToString(stop,_Digits)+" | PositionsConfirmed="+IntegerToString(modified));
   return ok;
  }

bool ProjectedRiskHardGate(int direction,double newVolume,double price,double atr,string &reason,double &projectedLoss,double &projectedMargin,double &projectedMarginLevel)
  {
   reason=""; projectedLoss=0.0; projectedMargin=0.0; projectedMarginLevel=0.0;
   if(LUMPRO_PersistenceBlocksTrading()) { reason="BASKET_STATE_MISMATCH"; return false; }
   if(gBasketMixedDirection) { reason="BASKET_INCONSISTENT_MIXED_DIRECTION"; return false; }
   if(gCatastrophicProtectionFailed && CfgCatastrophicRequired()) { reason="CATASTROPHIC_PROTECTION_FAILED"; return false; }

   // 0 = sem cap local. Broker/simbolo/preflight continuam obrigatorios.
   double cap=CfgMaxBasketVolume();
   if(cap>0.0 && gBasket.totalVolume+newVolume>cap+1e-10) { reason="EXPOSURE_CAP"; return false; }

   bool lossEnabled=(gContract.active?gContract.lossManagementEnabled:InpLossManagementEnabled);
   if(lossEnabled)
     {
      double pts=0.0,gr=0.0;
      if(!HasStopRoomForNextLeg(atr,newVolume,pts,gr)) { reason="STOP_ROOM_INSUFFICIENT"; return false; }
     }

   double marginNew=0.0;
   ENUM_ORDER_TYPE ot=(direction>0?ORDER_TYPE_BUY:ORDER_TYPE_SELL);
   if(!OrderCalcMargin(ot,_Symbol,newVolume,price,marginNew)) { reason="PROJECTED_MARGIN_CALC_FAILED"; return false; }
   double currentMargin=AccountInfoDouble(ACCOUNT_MARGIN);
   double freeMargin=AccountInfoDouble(ACCOUNT_MARGIN_FREE);
   projectedMargin=currentMargin+marginNew;
   double eq=AccountInfoDouble(ACCOUNT_EQUITY);
   gIncrementalMargin=marginNew;
   gProjectedFreeMargin=freeMargin-marginNew;
   if(gProjectedFreeMargin<0.0) { reason="PROJECTED_FREE_MARGIN_NEGATIVE"; return false; }
   projectedMarginLevel=(projectedMargin>0.0?eq/projectedMargin*100.0:DBL_MAX);

   // 0 = AUTO/BROKER: nao existe piso percentual local, mas free margin e OrderCheck continuam.
   if(CfgMinMarginLevelPct()>0.0 && projectedMarginLevel<CfgMinMarginLevelPct())
     { reason="PROJECTED_MARGIN_LEVEL_LOW"; return false; }

   ENUM_BASKET_STOP_MODE sm=CfgBasketStopMode();
   double budget=EffectiveBasketRiskBudgetMoney();
   if(sm==BASKET_STOP_DISABLED && CfgRecoveryExposureCapEnabled() && budget<=0.0)
     { reason="RECOVERY_RISK_CAP_MISSING"; return false; }

   if(sm==BASKET_STOP_POINTS_FROM_WORST)
     {
      double point=SymbolInfoDouble(_Symbol,SYMBOL_POINT);
      double stopPts=(gContract.active?gContract.basketStopConfiguredValue:InpBasketStopPoints);
      if(point<=0.0 || stopPts<=0.0 || gBasket.worstEntry<=0.0) { reason="PROJECTED_LOSS_CALC_FAILED"; return false; }
      double stopPrice=(gBasket.direction==POSITION_TYPE_BUY?gBasket.worstEntry-stopPts*point:gBasket.worstEntry+stopPts*point);
      double sum=0.0;
      for(int i=0;i<PositionsTotal();i++)
        {
         string sym=PositionGetSymbol(i); if(sym!=_Symbol) continue;
         if((ulong)PositionGetInteger(POSITION_MAGIC)!=InpMagicNumber) continue;
         long pid=(long)PositionGetInteger(POSITION_IDENTIFIER);
         if(gContract.active && !LUMPRO_IsEconomicOwnedPositionId(pid)) continue;
         ENUM_POSITION_TYPE pt=(ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE);
         ENUM_ORDER_TYPE typ=(pt==POSITION_TYPE_BUY?ORDER_TYPE_BUY:ORDER_TYPE_SELL);
         double pr=0.0;
         if(!OrderCalcProfit(typ,_Symbol,PositionGetDouble(POSITION_VOLUME),PositionGetDouble(POSITION_PRICE_OPEN),stopPrice,pr))
           { reason="PROJECTED_LOSS_CALC_FAILED"; return false; }
         sum+=pr+PositionGetDouble(POSITION_SWAP);
        }
      double newPr=0.0;
      if(!OrderCalcProfit(ot,_Symbol,newVolume,price,stopPrice,newPr)) { reason="PROJECTED_LOSS_CALC_FAILED"; return false; }
      sum+=newPr;
      projectedLoss=MathMax(0.0,-sum);
     }
   else if(CfgRecoveryExposureCapEnabled()) projectedLoss=budget;
   else projectedLoss=0.0;

   gProjectedMarginLevel=projectedMarginLevel;
   gProjectedExposure=gBasket.totalVolume+newVolume;
   return true;
  }

bool SafePositionClose(ulong ticket,string reason)
  {
   gCurrentIntentID=LUMPRO_NewId("INT",gIntentCounter);
   string requestId=LUMPRO_NewId("REQ",gIntentCounter);

   if(!PositionSelectByTicket(ticket))
     {
      LUMPRO_WritePositionManagement("CLOSE_POSTCONDITION",reason,ticket,0.0,0.0,0,"CONFIRMED","POSITION_ALREADY_ABSENT");
      return true;
     }

   double before=PositionGetDouble(POSITION_VOLUME);
   long positionId=(long)PositionGetInteger(POSITION_IDENTIFIER);
   if(before<=0.0)
     {
      LUMPRO_WritePositionManagement("CLOSE_POSTCONDITION",reason,ticket,0.0,0.0,0,"CONFIRMED","ZERO_VOLUME");
      return true;
     }

   LogEvent("POSITION_CLOSE_REQUEST","Ticket="+StringFormat("%I64u",ticket)+" | Reason="+reason+" | VolumeBefore="+DoubleToString(before,2));
   LUMPRO_WritePositionManagement("CLOSE_REQUEST",reason,ticket,0.0,0.0,0,"REQUESTED","VolumeBefore="+DoubleToString(before,4));

   ResetLastError();
   bool local=trade.PositionClose(ticket,(gContract.active?gContract.deviationPoints:InpDeviationPoints));
   uint rc=trade.ResultRetcode();
   double execPrice=trade.ResultPrice();
   double execVolume=trade.ResultVolume();
   ulong deal=trade.ResultDeal();

   if(!local || !TradeRetcodeSuccess(rc))
     {
      LUMPRO_WritePositionManagement("CLOSE_RESULT",reason,ticket,0.0,0.0,rc,"FAILED",trade.ResultRetcodeDescription());
      LUMPRO_WriteExecution(requestId,gCurrentIntentID,"POSITION_CLOSE",before,0.0,0.0,0.0,false,0,"",local,rc,trade.ResultRetcodeDescription(),execPrice,execVolume,deal,positionId,0.0,0.0,"FAILED");
      LogEvent("POSITION_CLOSE_FAILED","Ticket="+StringFormat("%I64u",ticket)+" | Reason="+reason+" | Retcode="+IntegerToString((int)rc)+" | Comment="+trade.ResultRetcodeDescription());
      return false;
     }

   bool exists=PositionSelectByTicket(ticket);
   if(!exists)
     {
      LUMPRO_WritePositionManagement("CLOSE_CONFIRMED",reason,ticket,0.0,0.0,rc,"CONFIRMED","Remaining=0");
      LUMPRO_WriteExecution(requestId,gCurrentIntentID,"POSITION_CLOSE",before,0.0,0.0,0.0,false,0,"",local,rc,trade.ResultRetcodeDescription(),execPrice,execVolume,deal,positionId,0.0,0.0,"CONFIRMED");
      LogEvent("POSITION_CLOSE_CONFIRMED","Ticket="+StringFormat("%I64u",ticket)+" | Reason="+reason+" | Remaining=0");
      return true;
     }

   double after=PositionGetDouble(POSITION_VOLUME);
   if(after<before-1e-10)
     {
      string detail="VolumeBefore="+DoubleToString(before,4)+" | Remaining="+DoubleToString(after,4);
      LUMPRO_WritePositionManagement("CLOSE_PARTIAL",reason,ticket,0.0,0.0,rc,"PARTIAL_NOT_FINAL",detail);
      LUMPRO_WriteExecution(requestId,gCurrentIntentID,"POSITION_CLOSE",before,0.0,0.0,0.0,false,0,"",local,rc,trade.ResultRetcodeDescription(),execPrice,execVolume,deal,positionId,0.0,0.0,"PARTIAL_NOT_FINAL");
      LogEvent("POSITION_CLOSE_PARTIAL_CONFIRMED","Ticket="+StringFormat("%I64u",ticket)+" | Reason="+reason+" | Remaining="+DoubleToString(after,2));
      return false;
     }

   LUMPRO_WritePositionManagement("CLOSE_POSTCONDITION",reason,ticket,0.0,0.0,rc,"FAILED","Remaining="+DoubleToString(after,4));
   LUMPRO_WriteExecution(requestId,gCurrentIntentID,"POSITION_CLOSE",before,0.0,0.0,0.0,false,0,"",local,rc,trade.ResultRetcodeDescription(),execPrice,execVolume,deal,positionId,0.0,0.0,"POSTCONDITION_FAILED");
   LogEvent("POSITION_CLOSE_POSTCONDITION_FAILED","Ticket="+StringFormat("%I64u",ticket)+" | Reason="+reason+" | Remaining="+DoubleToString(after,2));
   return false;
  }

//+------------------------------------------------------------------+
//| OnInit                                                           |
//+------------------------------------------------------------------+
int OnInit()
  {
   gShuttingDown=false; gUIState=UI_BUILDING;
   LUMPRO_StalePanelSweep();
   // Paleta antes de qualquer desenho.
   ApplyPanelTheme();

   if(!IsAllowedSymbol())
     {
      Print("LUMERA PRO | EVENT=INIT_FAILED | Reason=SYMBOL_NOT_ALLOWED | Symbol=",_Symbol," | Allowed=",InpAllowedSymbol);
      return INIT_FAILED;
     }

   if(_Period != PERIOD_M1)
     {
      Print("LUMERA PRO | EVENT=INIT_FAILED | Reason=TIMEFRAME_NOT_M1 | Period=",EnumToString((ENUM_TIMEFRAMES)_Period));
      return INIT_FAILED;
     }

   ENUM_ACCOUNT_MARGIN_MODE marginMode=(ENUM_ACCOUNT_MARGIN_MODE)AccountInfoInteger(ACCOUNT_MARGIN_MODE);
   if(marginMode != ACCOUNT_MARGIN_MODE_RETAIL_HEDGING)
     {
      Print("LUMERA PRO | EVENT=INIT_FAILED | Reason=HEDGING_ACCOUNT_REQUIRED | MarginMode=",EnumToString(marginMode));
      return INIT_FAILED;
     }

   if(InpInitialLot<=0.0 || InpMultiplier<1.0 || InpMaxRecoveryLevels<0)
     {
      Print("LUMERA PRO | EVENT=INIT_FAILED | Reason=INVALID_INPUTS");
      return INIT_PARAMETERS_INCORRECT;
     }

   if(InpBasketStopMode==BASKET_STOP_EQUITY_PERCENT && InpBasketStopPercent<=0.0)
     {
      Print("LUMERA PRO | EVENT=INIT_FAILED | Reason=INVALID_BASKET_STOP_PERCENT");
      return INIT_PARAMETERS_INCORRECT;
     }
   if(InpBasketStopMode==BASKET_STOP_MONEY && InpBasketStopMoney<=0.0)
     {
      Print("LUMERA PRO | EVENT=INIT_FAILED | Reason=INVALID_BASKET_STOP_MONEY");
      return INIT_PARAMETERS_INCORRECT;
     }
   if(InpBasketStopMode==BASKET_STOP_POINTS_FROM_WORST && InpBasketStopPoints<=0)
     {
      Print("LUMERA PRO | EVENT=INIT_FAILED | Reason=INVALID_BASKET_STOP_POINTS");
      return INIT_PARAMETERS_INCORRECT;
     }

   if(InpInitialTPPoints<=0 || InpBasketTPPoints<=0)
     {
      Print("LUMERA PRO | EVENT=INIT_FAILED | Reason=INVALID_TAKE_PROFIT");
      return INIT_PARAMETERS_INCORRECT;
     }
   if(InpUseDynamicTrailing &&
      (InpTrailingActivationPoints<=0 || InpTrailingPoints<=0 || InpTrailingStepPoints<=0))
     {
      Print("LUMERA PRO | EVENT=INIT_FAILED | Reason=INVALID_SINGLE_DYNAMIC_TRAILING");
      return INIT_PARAMETERS_INCORRECT;
     }
   if(InpUseBasketDynamicTrailing &&
      (InpBasketTrailActivationPoints<=0 || InpBasketTrailingPoints<=0 || InpBasketTrailingStepPoints<=0))
     {
      Print("LUMERA PRO | EVENT=INIT_FAILED | Reason=INVALID_BASKET_DYNAMIC_TRAILING");
      return INIT_PARAMETERS_INCORRECT;
     }
   if(InpMinLockPoints<0)
     {
      Print("LUMERA PRO | EVENT=INIT_FAILED | Reason=INVALID_MIN_LOCK_POINTS");
      return INIT_PARAMETERS_INCORRECT;
     }

   if(InpExternalNewsSourceMode==EXTERNAL_NEWS_SOURCE_LOCAL_BRIDGE &&
      StringLen(InpNewsBridgeSnapshotFile)<=0)
     {
      Print("LUMERA PRO | EVENT=INIT_FAILED | Reason=NEWS_BRIDGE_FILE_EMPTY");
      return INIT_PARAMETERS_INCORRECT;
     }

   if(InpExternalNewsTimeoutMs<500 || InpExternalNewsTimeoutMs>1500)
      Print("LUMERA PRO | EVENT=CONFIG_WARNING | Reason=NEWS_HTTP_TIMEOUT_CLAMPED | ConfiguredMs=",
            InpExternalNewsTimeoutMs," | EffectiveMs=",LUMPRO_EffectiveNewsTimeoutMs());

   // CORRECAO B1: um unico filling mode para OrderCheck e para o envio real.
   gFillingMode=GetFillingMode();
   gCurrentConfigHash=BuildCurrentConfigHash();
   LUMPRO_InitializeRuntimeIdentity();
   LUMPRO_CleanupLegacyGlobalsIfSafe();
   ResetContract(gContract);
   ResetBasketStruct(gBasket);
   LoadPendingExecutionState();
   // P0 Persistence Migration: broker/current reality e pending execution sao
   // classificados ANTES de promover schema antigo a bloqueio permanente.
   RefreshBasketState();
   LUMPRO_ReconcilePersistenceAtStartup();
   // P0: Daily Loss sem autoridade nao pode restaurar/manter lock operacional antigo.
   if(!DailyLossAuthorityActive()) gDailyRiskLock=false;
   trade.SetExpertMagicNumber(InpMagicNumber);
   trade.SetDeviationInPoints(InpDeviationPoints);
   trade.SetTypeFilling(gFillingMode);
   trade.SetAsyncMode(false);

   gHandleEMA=iMA(_Symbol,PERIOD_M1,InpTrendEMAPeriod,0,MODE_EMA,PRICE_CLOSE);
   gHandleATR=iATR(_Symbol,PERIOD_M1,InpATRPeriod);

   if(gHandleEMA==INVALID_HANDLE || gHandleATR==INVALID_HANDLE)
     {
      Print("LUMERA PRO | EVENT=INIT_FAILED | Reason=INDICATOR_HANDLE_FAILED | Error=",GetLastError());
      return INIT_FAILED;
     }

   ArraySetAsSeries(gEMA,true);
   ArraySetAsSeries(gATR,true);
   ResetBasketStruct(gBasket);
   ResetSignal(gLastSignal);

   gCurrentDayStart=DayStart(TimeCurrent());
   RefreshDayStats(true);
   RefreshPeriodStats(true);
   double today=gDayNet;
   gDayStartBalance=AccountInfoDouble(ACCOUNT_BALANCE)-today;
   if(gDayStartBalance<=0.0) gDayStartBalance=AccountInfoDouble(ACCOUNT_BALANCE);

   RefreshIndicators();
   RefreshBasketState();
   if(gExecutionPending)
      {
       RecoverPendingExecutionAfterRestart();
       RefreshBasketState();
      }
   bool restartReconciled=ReconcileBasketStateAfterRestart();
   if(gPersistenceMigrationPending && restartReconciled && !gExecutionPending)
      LUMPRO_FinalizePendingStateMigration();
   else if(gPersistenceMigrationPending && (!restartReconciled || gExecutionPending))
      {
       if(gExecutionPending) gPersistenceState=PERSIST_EXECUTION_AMBIGUOUS;
       else if(gPersistenceState==PERSIST_OK) gPersistenceState=PERSIST_SCHEMA_OLD;
       gLastPrimaryBlockReason="STATE_SCHEMA_MIGRATION_REQUIRED";
       LogEvent("STATE_SCHEMA_MIGRATION_REQUIRED","From=1160 | To=1161 | Reason="+(gExecutionPending?"EXECUTION_PENDING":"BROKER_RECONCILIATION_FAILED")+" | Persistence="+LUMPRO_PersistenceStateText());
      }
   RefreshBasketState();
   gPrevBasketActive=gBasket.active;
   gPrevBasketPositions=gBasket.positions;

   gPanelMinimized=InpPanelStartMinimized;
   if(InpShowPanel) CreatePanel();
   gUIState=(gPanelMinimized?UI_MINIMIZED:UI_ACTIVE);

   // Timer coordena trabalho incremental. Em producao LOCAL_BRIDGE evita
   // rede no event loop; modos HTTP de compatibilidade rodam por ultimo.
   EventSetTimer(1);
   if(InpUseNewsFilter && (bool)MQLInfoInteger(MQL_TESTER))
      LogEvent(InpTesterAllowNewsBypass?"TESTER_NEWS_BYPASS_EXPLICIT":"TESTER_NEWS_FILTER_UNAVAILABLE",
               InpTesterAllowNewsBypass?"NEWS_PARITY_NOT_VALIDATED":"FailClosed=true");

   gState=STATE_INIT;
   gSetupDiagnosisValid=false;
   gSetupDiagnosisBar=0;
   gSetupDiagnosisUpdatedAt=TimeCurrent();
   gSetupDiagnosisCode="SETUP_WAIT_FIRST_BAR";
   gSetupHead="AGUARDANDO PRIMEIRA VELA FECHADA";
   gSetupDetail="Motor pronto - proxima avaliacao no fechamento da vela M1";
   gSetupLevel=1;
   UpdateState();

   LogEvent("CONFIG",
            "Product="+LUMPRO_PRODUCT_NAME+" | ProductVersion="+LUMPRO_PRODUCT_VERSION+" | BuildID="+LUMPRO_BUILD_ID+" | ReleaseState="+LUMPRO_RELEASE_STATE+" | Schema="+LUMPRO_SCHEMA_VERSION+" | ConfigHash="+gCurrentConfigHash+" | TrendMode="+EnumToString(InpTrendFilterMode)+
            " | BasketStopMode="+BasketStopModeToString()+
            " | BasketStopPercent="+DoubleToString(InpBasketStopPercent,2)+
            " | BasketStopMoney="+DoubleToString(InpBasketStopMoney,2)+
            " | BasketStopPoints="+IntegerToString(InpBasketStopPoints)+
            " | InitialTP="+IntegerToString(InpInitialTPPoints)+
            " | BasketTP="+IntegerToString(InpBasketTPPoints)+
            " | ElasticTP="+(CfgUseElasticTP()?"true":"false")+
            " | MinLockPoints="+IntegerToString(InpMinLockPoints)+
            " | DynamicTrailing="+(InpUseDynamicTrailing?"true":"false")+
            " | BasketDynamicTrailing="+(InpUseBasketDynamicTrailing?"true":"false")+
            " | RecoveryMode=GRID_ELIGIBLE_WITH_THESIS_GUARD | ContractRisk=FROZEN_ON_L0_FILL"+
            " | FillingMode="+EnumToString(gFillingMode)+
            " | MaxSpreadATRPercent="+DoubleToString(InpMaxSpreadATRPercent,1)+
            " | TrailUnit="+(CfgTrailUnit()==TRAIL_UNIT_MONEY?"MONEY":"POINTS")+
            " | SessionFilter="+(InpUseSessionFilter?"true":"false")+
            " | BlockAfterOpen="+IntegerToString(InpBlockMinutesAfterOpen)+
            " | BlockBeforeClose="+IntegerToString(InpBlockMinutesBeforeClose)+
            " | ForceCloseBeforeEnd="+(InpForceCloseBeforeSessionEnd?"true":"false")+
            " | MinStopRoomGrids="+DoubleToString(InpMinStopRoomGrids,2)+
            " | MarketWindowFilter="+(InpUseMarketWindowFilter?"true":"false")+
            " | BlackoutGMT="+InpBlackoutWindowsGMT+
            " | ServerGmtOffsetMin="+IntegerToString(ServerGmtOffsetMinutes())+
            " | ExternalNewsSourceMode="+IntegerToString((int)InpExternalNewsSourceMode)+
            " | NewsHttpTimeoutEffectiveMs="+IntegerToString(LUMPRO_EffectiveNewsTimeoutMs())+
            " | PerformanceMode="+IntegerToString((int)InpPerformanceMode));

   //--- CORRECAO D5: validacao de coerencia de risco, explicita no log.
   if(InpBasketStopMode==BASKET_STOP_EQUITY_PERCENT &&
      InpDailyLossLimitPct>0.0 && InpBasketStopPercent>InpDailyLossLimitPct)
      LogEvent("CONFIG_WARNING",
               "Reason=BASKET_STOP_ABOVE_DAILY_LIMIT"+
               " | BasketStopPercent="+DoubleToString(InpBasketStopPercent,2)+
               " | DailyLossLimitPct="+DoubleToString(InpDailyLossLimitPct,2)+
               " | Effect=UM_UNICO_CESTO_PODE_ULTRAPASSAR_O_LIMITE_DIARIO_DE_UMA_VEZ");

   if(InpTrailUnit==TRAIL_UNIT_POINTS && InpUseDynamicTrailing &&
      (InpTrailingActivationPoints-InpTrailingPoints)<InpMinLockPoints)
      LogEvent("CONFIG_WARNING",
               "Reason=SINGLE_TRAIL_GIVEBACK"+
               " | Activation="+IntegerToString(InpTrailingActivationPoints)+
               " | Trailing="+IntegerToString(InpTrailingPoints)+
               " | LockedAtActivation="+IntegerToString(InpTrailingActivationPoints-InpTrailingPoints)+
               " | MinLockPoints="+IntegerToString(InpMinLockPoints));

   if(InpTrailUnit==TRAIL_UNIT_POINTS && InpUseBasketDynamicTrailing &&
      (InpBasketTrailActivationPoints-InpBasketTrailingPoints)<InpMinLockPoints)
      LogEvent("CONFIG_WARNING",
               "Reason=BASKET_TRAIL_GIVEBACK"+
               " | Activation="+IntegerToString(InpBasketTrailActivationPoints)+
               " | Trailing="+IntegerToString(InpBasketTrailingPoints)+
               " | LockedAtActivation="+IntegerToString(InpBasketTrailActivationPoints-InpBasketTrailingPoints)+
               " | MinLockPoints="+IntegerToString(InpMinLockPoints));

   if(CfgTrailUnit()==TRAIL_UNIT_MONEY)
     {
      if(InpTrailActivationMoney<=InpTrailDistanceMoney)
         LogEvent("CONFIG_WARNING",
                  "Reason=MONEY_TRAIL_GIVEBACK_SINGLE"+
                  " | Activation="+DoubleToString(InpTrailActivationMoney,2)+
                  " | Distance="+DoubleToString(gContract.active?gContract.trailDistanceMoney:InpTrailDistanceMoney,2)+
                  " | Effect=PODE_DEVOLVER_TODO_O_GANHO");
      if(InpBasketTrailActivationMoney<=InpBasketTrailDistanceMoney)
         LogEvent("CONFIG_WARNING",
                  "Reason=MONEY_TRAIL_GIVEBACK_BASKET"+
                  " | Activation="+DoubleToString(InpBasketTrailActivationMoney,2)+
                  " | Distance="+DoubleToString(gContract.active?gContract.basketTrailDistanceMoney:InpBasketTrailDistanceMoney,2)+
                  " | Effect=PODE_DEVOLVER_TODO_O_GANHO");
     }

   if(CfgUseElasticTP())
      LogEvent("CONFIG_WARNING",
               "Reason=ELASTIC_TP_ACTIVE"+
               " | Effect=TP_NUNCA_E_ATINGIDO_APOS_ATIVAR_O_TRAILING"+
               " | Exit=SEMPRE_PELO_TRAILING_STOP");

   if(InpMaxBasketVolume<=0.0)
      LogEvent("CONFIG_WARNING","Reason=MAX_BASKET_VOLUME_DISABLED | InpMaxBasketVolume=0");

   //--- CORRECAO D5: projecao de pior caso.
   double worstVol=ProjectedWorstCaseVolume();
   double marginWorst=0.0;
   double refPrice=SymbolInfoDouble(_Symbol,SYMBOL_ASK);
   if(refPrice<=0.0) refPrice=SymbolInfoDouble(_Symbol,SYMBOL_BID);
   if(!OrderCalcMargin(ORDER_TYPE_BUY,_Symbol,NormalizeVolume(worstVol),refPrice,marginWorst))
      marginWorst=0.0;

   LogEvent("RISK_PROJECTION",
            "MaxRecoveryLevels="+IntegerToString(CfgMaxRecoveryLevels())+
            " | LastLevelLot="+DoubleToString(InpInitialLot*MathPow(InpMultiplier,(double)InpMaxRecoveryLevels),2)+
            " | WorstCaseTotalVolume="+DoubleToString(worstVol,2)+
            " | EstimatedMarginAtWorstCase="+DoubleToString(marginWorst,2)+
            " | Equity="+DoubleToString(AccountInfoDouble(ACCOUNT_EQUITY),2)+
            " | GridMode="+(InpRecoveryGridMode==RECOVERY_GRID_ATR?"ATR":"FIXO")+
            " | GridDistancePoints="+IntegerToString(InpGridDistancePoints)+
            " | GridATRMult="+DoubleToString(InpGridATRMultiplier,2)+
            " | GridMin="+IntegerToString(InpGridMinPoints)+
            " | GridMax="+IntegerToString(InpGridMaxPoints)+
            " | MaxAdverseRangeCoveredPoints="+IntegerToString(InpGridDistancePoints*InpMaxRecoveryLevels));

   //--- v1.09: registra as sessoes lidas da corretora, para conferencia.
   if(InpUseSessionFilter)
     {
      MqlDateTime dnow; TimeToStruct(TimeTradeServer(),dnow);
      ENUM_DAY_OF_WEEK dw=(ENUM_DAY_OF_WEEK)dnow.day_of_week;
      string sess="";
      datetime sf=0,st=0;
      for(int i=0;i<8;i++)
        {
         if(!SymbolInfoSessionTrade(_Symbol,dw,i,sf,st)) break;
         if(sess!="") sess+=" , ";
         sess+=TimeToString(sf,TIME_MINUTES)+"-"+TimeToString(st,TIME_MINUTES);
        }
      if(sess=="") sess="NENHUMA_DECLARADA";
      bool inS=false; int fo=0,tc=0;
      GetSessionBounds(inS,fo,tc);
      LogEvent("SESSION_INFO",
               "DayOfWeek="+EnumToString(dw)+
               " | Sessions="+sess+
               " | InSession="+(inS?"true":"false")+
               " | MinutesFromOpen="+IntegerToString(fo)+
               " | MinutesToClose="+IntegerToString(tc));
     }

   //--- LUMERA PRO: inicializa telemetria causal. No Tester, a camada
   // externa somente e' declarada validada se houver replay historico cobrindo o timestamp.
   if((bool)MQLInfoInteger(MQL_TESTER) && InpExternalNewsMode!=EXTERNAL_NEWS_OFF)
      LUMPRO_UpdateExternalNewsScheduler();

   if(InpEnableCsvTelemetry)
     {
      CaptureMarketSnapshot();
      LUMPRO_WriteRunConfig();
      bool okCsv=CsvEventRow2("EA_INICIADO","telemetria append-only inicializada");
      LUMPRO_WriteNewsIntelligence("INITIAL_STATE");
      LogEvent(okCsv?"CSV_TELEMETRIA_OK":"CSV_TELEMETRIA_FALHOU",
               "Pasta="+TerminalInfoString(TERMINAL_DATA_PATH)+"\\MQL5\\Files\\"+InpCsvFolder+
               " | CurrentPart="+gCurrentCsvPart+
               " | Erro="+IntegerToString(gCsvLastError));
     }

   LogEvent("EA_INITIALIZED",
            "Product="+LUMPRO_PRODUCT_NAME+
            " | ProductVersion="+LUMPRO_PRODUCT_VERSION+
            " | BuildID="+LUMPRO_BUILD_ID+
            " | ReleaseState="+LUMPRO_RELEASE_STATE+
            " | Schema="+LUMPRO_SCHEMA_VERSION+
            " | RunID="+gRunID+
            " | CurrentOpenBarUsed=false | FutureDataUsed=false");
   UpdatePanel();
   return INIT_SUCCEEDED;
  }

void OnDeinit(const int reason)
  {
   ulong t0=GetMicrosecondCount();
   gShuttingDown=true; gUIState=UI_SHUTTING_DOWN;
   EventKillTimer();
   if(gCsvExportHandle!=INVALID_HANDLE) { FileFlush(gCsvExportHandle); FileClose(gCsvExportHandle); gCsvExportHandle=INVALID_HANDLE; }
   int removed=LUMPRO_PurgePanelObjects(); ChartRedraw(0);
   LUMPRO_FlushPerformanceSummary(LUMPRO_NowUTC(),true);
   if(gExecutionPending) PersistPendingExecutionState("DEINIT_"+IntegerToString(reason));
   if(gContract.active) PersistBasketState("DEINIT_"+IntegerToString(reason));
   if(gHandleEMA!=INVALID_HANDLE) IndicatorRelease(gHandleEMA);
   if(gHandleATR!=INVALID_HANDLE) IndicatorRelease(gHandleATR);
   LUMPRO_PurgePanelObjects(); gUIState=UI_DESTROYED;
   Print(LUMPRO_PRODUCT_NAME," | EVENT=PANEL_TEARDOWN | Removed=",removed," | PanelResidualObjects=",gPanelResidualObjects," | PanelTeardownUs=",GetMicrosecondCount()-t0);
   Comment("");
  }

//+------------------------------------------------------------------+
//| OnTimer - v1.08                                                   |
//| Redesenha SO os relogios. Nao chama UpdatePanel inteiro de        |
//| proposito: o painel le estado de posicoes, e disparar essa        |
//| leitura fora do fluxo de tick abriria espaco para efeito          |
//| colateral (ex.: timeout de confirmacao de ordem contado sem que   |
//| a lista de posicoes tenha sido atualizada por um tick).           |
//+------------------------------------------------------------------+
void OnTradeTransaction(const MqlTradeTransaction &trans,
                        const MqlTradeRequest &request,
                        const MqlTradeResult &result)
  {
   if(trans.type!=TRADE_TRANSACTION_DEAL_ADD || trans.deal==0) return;
   LUMPRO_WriteTaxLedgerDeal(trans.deal);
   RefreshDayStats(true);
   LUMPRO_UpdatePerformanceCacheFromDeal(trans.deal);
   LUMPRO_WritePerformanceSnapshot("DEAL_ADD");
   if(gContract.active)
     {
      LUMPRO_RegisterDealEconomicOwnership(trans.deal);
      LUMPRO_UpdateBasketEconomicLedger(true,"DEAL_ADD");
     }
   if(!gExecutionPending) return;

   if(!ProcessPendingDealEvidence(trans.deal,"DEAL_ADD",true)) return;

   double step=SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_STEP); if(step<=0.0) step=0.0000001;
   if(gPendingAccumulatedFillVolume+step*0.5>=gPendingRequestedVolume)
      FinalizePendingExecution("DEAL_ADD",false);
   else
     {
      gExecutionState=EXEC_PARTIALLY_FILLED;
      PersistPendingExecutionState("DEAL_ADD_PARTIAL");
     }
  }

void OnTimer()
  {
   if(gShuttingDown) return;
   ulong timerStart=GetMicrosecondCount();
   datetime now=TimeCurrent();

   // Precedencia local: a UI essencial e' atendida antes de manutencao e rede.
   // Com basket ativo, manutencao custosa permanece adiada; a gestao da cesta
   // ocorre no fluxo operacional e nao depende deste scheduler externo.
   if(InpShowPanel)
     {
      LUMPRO_MarkUIDirty(UI_DIRTY_CLOCK|UI_DIRTY_NEWS|UI_DIRTY_STATUS);
      LUMPRO_RenderDirtyUI(false);
     }

   LUMPRO_ServicePostToggleValidation();
   if(!gBasket.active) LUMPRO_ServiceCacheMaintenance();
   LUMPRO_ServiceCsvExport();

   // Telemetria nao critica vem depois da UI/manutencao/exportacao staged.
   if(InpEnableCsvTelemetry && !gTelemetryHealthy &&
      (gLastTelemetryHealthProbe==0 || now-gLastTelemetryHealthProbe>=30))
     {
      gLastTelemetryHealthProbe=now;
      LUMPRO_WriteRiskState("TELEMETRY_HEALTH_PROBE");
     }
   LUMPRO_FlushPerformanceSummary(LUMPRO_NowUTC(),false);

   // Rede e' SEMPRE a ultima atividade. RC11 nao permite WebRequest sincrono
   // enquanto Position/Profit/Emergency/Recovery/Execution estiverem ativos.
   // LOCAL_BRIDGE e replay do Tester nao executam rede e continuam permitidos.
   ulong newsStart=GetMicrosecondCount();
   bool networkCriticalBusy=(gBasket.active || gExecutionPending || gExitPending);
   bool directNetworkCapable=(!(bool)MQLInfoInteger(MQL_TESTER) &&
                              InpExternalNewsSourceMode!=EXTERNAL_NEWS_SOURCE_LOCAL_BRIDGE);
   if(networkCriticalBusy && directNetworkCapable)
     {
      LUMPRO_RefreshExternalNewsStaleness(LUMPRO_NowUTC());
      LUMPRO_WritePerformanceMetric("NEWS_NETWORK_DEFERRED",GetMicrosecondCount()-newsStart,
                                    "critical_path_busy=true|basket="+IntegerToString((int)gBasket.active)+
                                    "|execution="+IntegerToString((int)gExecutionPending)+
                                    "|exit="+IntegerToString((int)gExitPending));
     }
   else
     {
      LUMPRO_UpdateExternalNewsScheduler();
      LUMPRO_WritePerformanceMetric("NEWS_SCHEDULER",GetMicrosecondCount()-newsStart,PanelExternalNewsPt());
     }

   LUMPRO_WritePerformanceMetric("TIMER",GetMicrosecondCount()-timerStart,"network_last=true|single_render=true|critical_path_nonblocking=true");
  }

//+------------------------------------------------------------------+
//| OnChartEvent - v1.08                                              |
//| Unico ponto de interacao do painel: o botao recolher/expandir.    |
//+------------------------------------------------------------------+
void OnChartEvent(const int id,const long &lparam,const double &dparam,const string &sparam)
  {
   if(gShuttingDown) return;
   if(id!=CHARTEVENT_OBJECT_CLICK) return;
   if(!InpShowPanel) return;

   // O botao volta ao estado solto imediatamente; sem isto ele fica
   // visualmente "afundado" apos o clique.
   ObjectSetInteger(0,sparam,OBJPROP_STATE,false);

   if(sparam==PFX+"FULL_TOGGLE" || sparam==PFX+"MIN_TOGGLE")
     {
      ulong t0=GetMicrosecondCount();
      TogglePanelMinimized();
      LUMPRO_WritePerformanceMetric("UI_CLICK_ACK_US",GetMicrosecondCount()-t0,"Button=TOGGLE");
      return;
     }

   if(sparam==PFX+"BTN_PAUSE" || sparam==PFX+"BTN_ONOFF")
     {
      gUserEntryPause=!gUserEntryPause;
      LogEvent("USER_ENTRY_PAUSE","Paused="+(gUserEntryPause?"true":"false"));
      LUMPRO_MarkUIDirty(UI_DIRTY_STATUS|UI_DIRTY_BUTTONS); LUMPRO_RenderPauseFastPath();
      return;
     }

   if(sparam==PFX+"BTN_CLOSE")
     {
      if(!gBasket.active) return;

      // Duplo clique com janela de 6s: fechar um cesto martingale por
      // engano custa caro demais para depender de um clique so.
      if(!gUserCloseConfirmArmed)
        {
         gUserCloseConfirmArmed=true;
         gUserCloseConfirmUntil=TimeCurrent()+6;
         LogEvent("USER_CLOSE_ARMED","Aguardando confirmacao por 6s");
        }
      else
        {
         gUserCloseConfirmArmed=false;
         LogEvent("USER_CLOSE_CONFIRMED",
                  "Positions="+IntegerToString(gBasket.positions)+
                  " | Volume="+DoubleToString(gBasket.totalVolume,2)+
                  " | Floating="+DoubleToString(gBasket.basketProfit,2));
         CloseAllBasketPositions("USER_MANUAL_CLOSE");
         RefreshBasketState();
        }
      LUMPRO_MarkUIDirty(UI_DIRTY_ALL); LUMPRO_RenderDirtyUI(true);
      return;
     }

   if(sparam==PFX+"BTN_CACHE")
     {
      ulong t0=GetMicrosecondCount();
      ClearCaches(); // apenas enfileira; nenhuma manutencao pesada neste handler
      if(!gPanelMinimized)
         PanelButton("BTN_CACHE",(gBasket.active?"AGUARDANDO...":"ATUALIZANDO..."),InpPanelX+244,InpPanelY+PANEL_BUTTON_Y_FULL,132,27,8,
                     gcTxt,gcWarn,gcCardAlt);
      ChartRedraw(0);
      LUMPRO_WritePerformanceMetric("UI_CLICK_ACK_US",GetMicrosecondCount()-t0,"Button=CACHE|Queued=true|BasketActive="+IntegerToString((int)gBasket.active));
      return;
     }

   if(sparam==PFX+"BTN_CSV")
     {
      ulong t0=GetMicrosecondCount();
      LUMPRO_QueueCsvExport();
      if(!gPanelMinimized)
         PanelButton("BTN_CSV",(gBasket.active?"CSV AGUARDANDO...":"EXPORTANDO..."),InpPanelX+126,InpPanelY+PANEL_BUTTON_Y_FULL,112,27,8,gcTxt,gcWarn,gcCardAlt);
      ChartRedraw(0);
      LUMPRO_WritePerformanceMetric("UI_CLICK_ACK_US",GetMicrosecondCount()-t0,"Button=CSV|Queued=true");
      return;
     }

  }

//+------------------------------------------------------------------+
//| OnTick                                                           |
//+------------------------------------------------------------------+
void OnTick()
  {
   if(gShuttingDown) return;
   ResolvePendingExecution();
   UpdateDailyState();
   RefreshBasketState();
   HandleBasketTransition();
   UpdateState();

   if(gExitPending)
     {
      string retryReason=(gExitPendingReason!=""?gExitPendingReason:"EXIT_RETRY");
      CloseAllBasketPositions(retryReason);
      RefreshBasketState();
      if(gExitPending) return;
     }

   if(gBasket.active) ManageOpenBasketTick();

   if(InpEnableCsvTelemetry && InpCsvLiveIntervalSec>0 && gBasket.active)
     {
      datetime nowT=TimeCurrent();
      if(gCsvLastLive==0 || (nowT-gCsvLastLive)>=InpCsvLiveIntervalSec)
        {
         gCsvLastLive=nowT;
         CsvBarRow("LIVE",StateToString(gState));
         LUMPRO_WriteBasketState("LIVE");
         LUMPRO_WriteRiskState("LIVE");
        }
     }

   bool newBar=IsNewBar();
   if(newBar)
     {
      if(!RefreshIndicators())
        {
         gSetupDiagnosisValid=false;
         gSetupDiagnosisCode="SETUP_WAIT_HISTORY";
         gSetupHead="AGUARDANDO HISTÓRICO";
         gSetupDetail="Indicadores ainda sem barras suficientes";
         gSetupLevel=1;
         LUMPRO_MarkUIDirty(UI_DIRTY_STATUS|UI_DIRTY_MARKET);
         return;
        }
      if(InpVerboseLogs) LogEvent("NEW_BAR","Bar="+TimeToString(iTime(_Symbol,PERIOD_M1,1),TIME_DATE|TIME_MINUTES)+" | CurrentOpenBarUsed=false | FutureDataUsed=false");
      CaptureMarketSnapshot(); RefreshPeriodStats();
      datetime calNow=TimeTradeServer(); if(calNow<=0) calNow=TimeCurrent();
      LUMPRO_RefreshNextRelevantCalendar(calNow,false);

      // No Tester, replay externo e' atualizado apenas em nova barra. Em Live/Demo,
      // WebRequest continua restrito ao OnTimer.
      if((bool)MQLInfoInteger(MQL_TESTER) && InpExternalNewsMode!=EXTERNAL_NEWS_OFF)
         LUMPRO_UpdateExternalNewsScheduler();
      LUMPRO_UpdateNewsMarketConfirmation();

      if(gBasket.active) EvaluateRecoveryThesisOnClosedBar();

      string csvDecisao="AGUARDA",csvMotivo="";
      double atr=(ArraySize(gATR)>1 ? gATR[1] : 0.0);
      gCurrentSignalID=LUMPRO_NewId("SIG",gSignalCounter);
      gCurrentDecisionID="";
      gCurrentIntentID="";

      if(atr>0.0 && !gBasket.active && !LUMPRO_PersistenceBlocksTrading())
        {
         SignalContext sig; ResetSignal(sig);
         bool hasSignal=BuildInitialSignal(sig);
         if(hasSignal)
           {
            gCurrentDecisionID=LUMPRO_NewId("DEC",gDecisionCounter);
            string blockReason="";
            if(CanOpenNewBasket(sig,blockReason))
              {
               csvDecisao="ENTRADA"; csvMotivo=(sig.direction>0?"BUY":"SELL");
               LUMPRO_WriteSignalFunnel(sig,true,"APPROVED_FOR_EXECUTION","");
               LogEvent("SIGNAL_APPROVED","SignalID="+gCurrentSignalID+" | DecisionID="+gCurrentDecisionID+" | Direction="+(sig.direction>0?"BUY":"SELL")+" | Liquidity="+sig.liquidityType+" | Level="+DoubleToString(sig.liquidityLevel,_Digits)+" | LiquidityScore="+DoubleToString(sig.liquidityScore,1)+" | BuyFlow="+DoubleToString(sig.buyFlowScore,1)+" | SellFlow="+DoubleToString(sig.sellFlowScore,1)+" | Combined="+DoubleToString(sig.combinedScore,1)+" | CurrentOpenBarUsed=false | FutureDataUsed=false");
               SendInitialOrder(sig);
              }
            else
              {
               csvDecisao="BLOQUEADO"; csvMotivo=blockReason;
               LUMPRO_WriteSignalFunnel(sig,true,"BLOCKED",blockReason);
               LogEvent("SIGNAL_REJECTED","SignalID="+gCurrentSignalID+" | DecisionID="+gCurrentDecisionID+" | Reason="+blockReason+" | Direction="+(sig.direction>0?"BUY":"SELL")+" | Combined="+DoubleToString(sig.combinedScore,1));
              }
           }
         else
           {
            csvDecisao="SEM_SETUP"; csvMotivo=gSetupHead;
            gCurrentDecisionID=LUMPRO_NewId("DEC",gDecisionCounter);
            LUMPRO_WriteSignalFunnelSnapshot(1,"NO_STRATEGY_SIGNAL",gSetupHead);
            gCurrentDecisionID=LUMPRO_NewId("DEC",gDecisionCounter);
            LUMPRO_WriteSignalFunnelSnapshot(-1,"NO_STRATEGY_SIGNAL",gSetupHead);
           }
        }
      else if(!gBasket.active && atr<=0.0)
        {
         gSetupDiagnosisValid=false;
         gSetupDiagnosisCode="SETUP_WAIT_HISTORY";
         gSetupHead="AGUARDANDO HISTÓRICO";
         gSetupDetail="Indicadores ainda sem barras suficientes";
         gSetupLevel=1;
         csvDecisao="AGUARDA";
         csvMotivo=gSetupHead;
        }
      else if(gBasket.active)
        {
         csvDecisao="EM_GESTAO"; csvMotivo=StateToString(gState);
         LUMPRO_WriteBasketState("CLOSED_BAR");
        }
      else if(LUMPRO_PersistenceBlocksTrading())
        {
         csvDecisao="BLOQUEADO"; csvMotivo="BASKET_STATE_MISMATCH";
        }

      CsvBarRow(csvDecisao,csvMotivo);
      LUMPRO_WriteRiskState("CLOSED_BAR");
      LUMPRO_MarkUIDirty(UI_DIRTY_MARKET|UI_DIRTY_STATS|UI_DIRTY_RISK|UI_DIRTY_STATUS);
     }
   UpdateState();
   LUMPRO_MarkUIDirty(UI_DIRTY_STATUS|(gBasket.active?UI_DIRTY_POSITION:0));
  }



//+------------------------------------------------------------------+
//| Identidade / barra                                                |
//+------------------------------------------------------------------+
bool IsAllowedSymbol()
  {
   if(_Symbol==InpAllowedSymbol) return true;
   if(InpAllowBrokerSuffix && StringFind(_Symbol,InpAllowedSymbol)==0) return true;
   return false;
  }

bool IsNewBar()
  {
   datetime t=iTime(_Symbol,PERIOD_M1,0);
   if(t<=0) return false;
   if(t!=gLastBarTime)
     {
      gLastBarTime=t;
      return true;
     }
   return false;
  }

bool RefreshIndicators(int needBars=220)
  {
   int barsNeeded=needBars;
   int trendNeeded=InpTrendConfirmBars+5;
   if(trendNeeded>barsNeeded) barsNeeded=trendNeeded;
   if(InpLiquidityLookback+10>barsNeeded) barsNeeded=InpLiquidityLookback+10;
   if(CopyBuffer(gHandleEMA,0,0,barsNeeded,gEMA)<trendNeeded) return false;
   if(CopyBuffer(gHandleATR,0,0,10,gATR)<3) return false;
   return (gATR[1]>0.0);
  }

void ResetSignal(SignalContext &s)
  {
   s.signalBar=0; s.activationBar=0; s.direction=0;
   s.liquidityLevel=0.0; s.liquidityScore=0.0;
   s.buyFlowScore=0.0; s.sellFlowScore=0.0; s.combinedScore=0.0;
   s.atr=0.0; s.spread=0.0; s.liquidityType="NONE";
  }

void ResetBasketStruct(BasketState &b)
  {
   b.active=false; b.direction=POSITION_TYPE_BUY; b.positions=0; b.recoveryLevel=0;
   b.totalVolume=0.0; b.averagePrice=0.0; b.worstEntry=0.0; b.lastExecutedLot=0.0;
   b.basketProfit=0.0; b.basketFloatingLoss=0.0; b.maxAdverseExcursion=0.0;
   b.maxFavorableExcursion=0.0; b.basketStart=0; b.lastRecovery=0; b.basketId=0;
  }

//+------------------------------------------------------------------+
//| RefreshBasketState                                                |
//| CORRECAO C1: lastExecutedLot = volume da posicao MAIS RECENTE.    |
//| CORRECAO C2: floating inclui SWAP.                                |
//| CORRECAO C3: log de direcao mista limitado por tempo.             |
//+------------------------------------------------------------------+
void RefreshBasketState()
  {
   int count=0,sameCount=0;
   double totalVol=0.0,weighted=0.0,worst=0.0,lastLot=0.0,profit=0.0;
   ENUM_POSITION_TYPE dir=(gContract.active?gContract.initialDirection:POSITION_TYPE_BUY);
   datetime firstTime=0; long newestMsc=-1; bool dirSet=gContract.active; bool mixed=false;

   for(int i=PositionsTotal()-1;i>=0;i--)
     {
      string sym=PositionGetSymbol(i); if(sym!=_Symbol) continue;
      if((ulong)PositionGetInteger(POSITION_MAGIC)!=InpMagicNumber) continue;
      ENUM_POSITION_TYPE pt=(ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE);
      if(!dirSet) { dir=pt; dirSet=true; }
      if(pt!=dir) mixed=true;
      double vol=PositionGetDouble(POSITION_VOLUME); double price=PositionGetDouble(POSITION_PRICE_OPEN);
      double p=PositionGetDouble(POSITION_PROFIT)+PositionGetDouble(POSITION_SWAP); datetime opent=(datetime)PositionGetInteger(POSITION_TIME); long openMsc=(long)PositionGetInteger(POSITION_TIME_MSC);
      count++; totalVol+=vol; profit+=p; if(firstTime==0 || opent<firstTime) firstTime=opent;
      if(pt==dir)
        {
         sameCount++; weighted+=price*vol;
         if(sameCount==1) worst=price; else { if(dir==POSITION_TYPE_BUY && price<worst) worst=price; if(dir==POSITION_TYPE_SELL && price>worst) worst=price; }
         if(openMsc>newestMsc) { newestMsc=openMsc; lastLot=vol; }
        }
     }
   gBasketMixedDirection=mixed;
   if(mixed && (gLastInconsistentLogTime==0 || (TimeCurrent()-gLastInconsistentLogTime)>=30))
     { gLastInconsistentLogTime=TimeCurrent(); gLastPrimaryBlockReason="BASKET_INCONSISTENT_MIXED_DIRECTION"; LogEvent("BASKET_INCONSISTENT_MIXED_DIRECTION","Action=BLOCK_NEW_EXPOSURE | OwnedPositions="+IntegerToString(count)+" | AggregateVolume="+DoubleToString(totalVol,2)); }
   if(count<=0)
     {
      if(!gPrevBasketActive) ResetBasketStruct(gBasket); else { gBasket.active=false; gBasket.positions=0; gBasket.totalVolume=0.0; gBasket.basketProfit=0.0; gBasket.basketFloatingLoss=0.0; }
      return;
     }
   bool wasActive=gBasket.active; ulong oldId=gBasket.basketId; double oldMAE=gBasket.maxAdverseExcursion,oldMFE=gBasket.maxFavorableExcursion; datetime oldStart=gBasket.basketStart;
   gBasket.active=true; gBasket.direction=dir; gBasket.positions=count;
   gBasket.recoveryLevel=(gContract.active?gContract.recoveryLevel:(int)MathMax(0.0,(double)(sameCount-1)));
   gBasket.totalVolume=totalVol; gBasket.averagePrice=(totalVol>0.0 && !mixed ? weighted/totalVol : (sameCount>0?weighted/MathMax(0.00000001,totalVol):0.0));
   gBasket.worstEntry=worst; gBasket.lastExecutedLot=lastLot; gBasket.basketProfit=profit; gBasket.basketFloatingLoss=(profit<0.0?-profit:0.0);
   gBasket.basketStart=(gContract.active?gContract.basketStart:(oldStart>0?oldStart:firstTime)); gBasket.basketId=(gContract.active?gContract.basketId:(oldId>0?oldId:(ulong)TimeCurrent()));
   gBasket.lastRecovery=(gContract.active?gContract.lastRecovery:gBasket.lastRecovery);
   if(!wasActive)
     {
      gBasket.maxAdverseExcursion=0.0;
      gBasket.maxFavorableExcursion=0.0;
      if(!gResearchRestored) LUMPRO_ResetBasketResearchMetrics();
      gResearchRestored=false;
      if(!gContract.active) { gBasket.basketStart=firstTime; gBasket.basketId=(ulong)TimeCurrent(); }
     }
   else { gBasket.maxAdverseExcursion=oldMAE; gBasket.maxFavorableExcursion=oldMFE; }
   if(gBasket.basketProfit<0.0 && -gBasket.basketProfit>gBasket.maxAdverseExcursion) gBasket.maxAdverseExcursion=-gBasket.basketProfit;
   if(gBasket.basketProfit>0.0 && gBasket.basketProfit>gBasket.maxFavorableExcursion) gBasket.maxFavorableExcursion=gBasket.basketProfit;
   LUMPRO_UpdateStageExcursions();
   if(gContract.active) gContract.peakProfit=MathMax(gContract.peakProfit,gBasket.maxFavorableExcursion);
  }



void HandleBasketTransition()
  {
   if(!gPrevBasketActive && gBasket.active)
     {
      gSingleDynamicTrailActive=(gContract.active?gContract.singleTrailActive:false);
      gBasketDynamicTrailActive=(gContract.active?gContract.basketTrailActive:false);
      LogEvent("BASKET_STARTED","BasketId="+StringFormat("%I64u",gBasket.basketId)+" | Direction="+(gBasket.direction==POSITION_TYPE_BUY?"BUY":"SELL")+" | Positions="+IntegerToString(gBasket.positions)+" | Contract="+(gContract.active?"FROZEN":"PENDING"));
     }

   if(gPrevBasketActive && gBasket.active && gPrevBasketPositions==1 && gBasket.positions>1)
     {
      LUMPRO_ResetProfitProtectionForBasketTransition();
      if(gContract.active) PersistBasketState("SINGLE_TO_BASKET_PROFIT_REBASE");
     }

   if(gPrevBasketActive && !gBasket.active)
     {
      string brokerReason=GetLatestOwnExitReason();
      string reason=(gExitReasonHint!=""?gExitReasonHint:brokerReason);
      if(reason=="") reason=(gPrevBasketPositions>1?"TARGET_OR_BROKER_CLOSE":"TARGET_OR_TRAILING");
      gBasketExitReason=reason;
      if(gBasketExitAuthority=="" || gBasketExitAuthority=="NONE")
         gBasketExitAuthority=LUMPRO_ExitAuthorityForReason(brokerReason!=""?brokerReason:reason);

      datetime start=(gContract.active?gContract.basketStart:gBasket.basketStart);
      long duration=(start>0?(long)(TimeCurrent()-start):0);
      LUMPRO_UpdateBasketEconomicLedger(false,"BASKET_CLOSE_DETECTED");
      bool finalConfirmed=LUMPRO_ReconcileFinalEconomicNet("BASKET_CLOSE");
      double economicForLog=(finalConfirmed?gEconomicLedger.finalEconomicNet:gEconomicLedger.economicNet);
      string closeEvent=(brokerReason=="TP"?"BASKET_CLOSED_TARGET":"BASKET_CLOSED");
      CsvBasketRow(reason,economicForLog,duration,gPrevBasketPositions);
      LogEvent(closeEvent,
               "Reason="+reason+" | ExitAuthority="+gBasketExitAuthority+
               " | PreviousPositions="+IntegerToString(gPrevBasketPositions)+
               " | FinalNetStatus="+LUMPRO_FinalNetStatusText()+
               " | EconomicNet="+DoubleToString(economicForLog,2)+
               " | MAE="+DoubleToString(gBasket.maxAdverseExcursion,2)+
               " | MFE="+DoubleToString(gBasket.maxFavorableExcursion,2)+
               " | DurationSec="+IntegerToString((int)duration));

      LUMPRO_ResetRecoveryRuntimeState("BASKET_CLOSED");
      gExitReasonHint=""; gSingleDynamicTrailActive=false; gBasketDynamicTrailActive=false; gLastKnownBasketTP=0.0;
      if(gBasket.maxAdverseExcursion>gDayWorstMAE) gDayWorstMAE=gBasket.maxAdverseExcursion;
      if(!gExecutionPending) { gExpectedPositions=0; gOrderSentTime=0; }
      gEmergencyExitPending=false; gExitPending=false; gExitPendingReason=""; gExitPendingAuthority="";

      if(finalConfirmed)
        {
         ClearPersistedBasketState("BASKET_CLOSED_RECONCILED");
         LUMPRO_ResetProfitLifecycleForNewBasket();
         ResetBasketStruct(gBasket);
         RefreshDayStats(true);
        }
      else
        {
         // Nao inventar FinalNet=0. Manter contrato + ownership ate o historico reconciliar.
         gBasketReconciliationPending=true;
         gLastPrimaryBlockReason="BASKET_RECONCILIATION_PENDING";
         PersistBasketState("BASKET_RECONCILIATION_PENDING");
        }
     }

   // Retry controlado de reconciliacao sem reabrir basket entre estados.
   if(!gBasket.active && gContract.active && gBasketReconciliationPending)
     {
      static datetime lastReconAttempt=0;
      if(lastReconAttempt==0 || TimeCurrent()-lastReconAttempt>=1)
        {
         lastReconAttempt=TimeCurrent();
         if(LUMPRO_ReconcileFinalEconomicNet("BASKET_CLOSE_RETRY"))
           {
            long duration=(gContract.basketStart>0?(long)(TimeCurrent()-gContract.basketStart):0);
            string reason=(gBasketExitReason!=""?gBasketExitReason:"BROKER_OR_EXTERNAL_CLOSE");
            CsvBasketRow(reason,gEconomicLedger.finalEconomicNet,duration,MathMax(1,gContract.maxRecoveryReached+1));
            LogEvent("BASKET_RECONCILIATION_CONFIRMED","Trigger=CLOSE_RETRY | FinalEconomicNet="+DoubleToString(gEconomicLedger.finalEconomicNet,2));
            ClearPersistedBasketState("BASKET_RECONCILIATION_CONFIRMED");
            LUMPRO_ResetProfitLifecycleForNewBasket();
            ResetBasketStruct(gBasket);
            RefreshDayStats(true);
           }
        }
     }

   gPrevBasketActive=gBasket.active;
   gPrevBasketPositions=gBasket.positions;
  }



//+------------------------------------------------------------------+
//| Estado diario / resultado do dia                                  |
//+------------------------------------------------------------------+
datetime DayStart(datetime t)
  {
   MqlDateTime dt; TimeToStruct(t,dt); dt.hour=0; dt.min=0; dt.sec=0; return StructToTime(dt);
  }

double GetProfitFrom(datetime from,datetime to)
  {
   if(!HistorySelect(from,to)) return 0.0;
   double result=0.0;
   int total=HistoryDealsTotal();
   for(int i=0;i<total;i++)
     {
      ulong ticket=HistoryDealGetTicket(i);
      if(ticket==0) continue;
      if(HistoryDealGetString(ticket,DEAL_SYMBOL)!=_Symbol) continue;
      if((ulong)HistoryDealGetInteger(ticket,DEAL_MAGIC)!=InpMagicNumber) continue;
      ENUM_DEAL_TYPE dt=(ENUM_DEAL_TYPE)HistoryDealGetInteger(ticket,DEAL_TYPE);
      if(dt!=DEAL_TYPE_BUY && dt!=DEAL_TYPE_SELL) continue;
      result+=HistoryDealGetDouble(ticket,DEAL_PROFIT);
      result+=HistoryDealGetDouble(ticket,DEAL_SWAP);
      result+=HistoryDealGetDouble(ticket,DEAL_COMMISSION);
     }
   return result;
  }

//+------------------------------------------------------------------+
//| LUMERA PRO - GetDayPnLBreakdown                                        |
//| Agrupa os deals por POSITION_ID e classifica cada posicao         |
//| fechada como ganho ou perda. grossWin+grossLoss == net.           |
//| Observacao honesta: uma posicao aberta ontem e fechada hoje tem   |
//| a comissao de entrada fora da janela (mesma convencao ja usada    |
//| pelo calculo de lucro diario da v1.07).                           |
//+------------------------------------------------------------------+
void GetDayPnLBreakdown(datetime from,datetime to,double &grossWin,double &grossLoss,double &net,int &wins,int &losses)
  {
   grossWin=0.0; grossLoss=0.0; net=0.0; wins=0; losses=0;
   if(!HistorySelect(from,to)) return;

   long   posIds[];
   double posNet[];
   int    n=0;

   int total=HistoryDealsTotal();
   for(int i=0;i<total;i++)
     {
      ulong ticket=HistoryDealGetTicket(i);
      if(ticket==0) continue;
      if(HistoryDealGetString(ticket,DEAL_SYMBOL)!=_Symbol) continue;
      if((ulong)HistoryDealGetInteger(ticket,DEAL_MAGIC)!=InpMagicNumber) continue;
      ENUM_DEAL_TYPE dt=(ENUM_DEAL_TYPE)HistoryDealGetInteger(ticket,DEAL_TYPE);
      if(dt!=DEAL_TYPE_BUY && dt!=DEAL_TYPE_SELL) continue;

      double v=HistoryDealGetDouble(ticket,DEAL_PROFIT)
              +HistoryDealGetDouble(ticket,DEAL_SWAP)
              +HistoryDealGetDouble(ticket,DEAL_COMMISSION);
      net+=v;

      long pid=(long)HistoryDealGetInteger(ticket,DEAL_POSITION_ID);
      int idx=-1;
      for(int k=0;k<n;k++)
         if(posIds[k]==pid) { idx=k; break; }

      if(idx<0)
        {
         if(n>=DAY_PNL_MAX_POSITIONS) continue;   // net continua correto
         ArrayResize(posIds,n+1);
         ArrayResize(posNet,n+1);
         posIds[n]=pid; posNet[n]=0.0; idx=n; n++;
        }
      posNet[idx]+=v;
     }

   for(int k=0;k<n;k++)
     {
      if(posNet[k]>0.0)      { grossWin+=posNet[k];  wins++;   }
      else if(posNet[k]<0.0) { grossLoss+=posNet[k]; losses++; }
     }
  }

void RefreshDayStats(bool force=false)
  {
   datetime now=TimeCurrent();
   if(!force && gDayStatsRefresh>0 && (now-gDayStatsRefresh)<5) return;
   gDayStatsRefresh=now;
   GetDayPnLBreakdown(DayStart(now),now,gDayGrossWin,gDayGrossLoss,gDayNet,gDayWins,gDayLosses);
  }

double GetTodayProfit()
  {
   RefreshDayStats();
   return gDayNet;
  }

double GetMonthProfit()
  {
   MqlDateTime dt; TimeToStruct(TimeCurrent(),dt); dt.day=1; dt.hour=0; dt.min=0; dt.sec=0;
   return GetProfitFrom(StructToTime(dt),TimeCurrent());
  }

double GetDailyLossLimitMoney()
  {
   if(InpDailyLossLimitPct<=0.0) return 0.0;
   double base=(gDayStartBalance>0.0 ? gDayStartBalance : AccountInfoDouble(ACCOUNT_BALANCE));
   return base*InpDailyLossLimitPct/100.0;
  }

bool DailyLossAuthorityActive()
  {
   // Daily Loss e subordinado a Loss Management e ao contrato congelado do basket.
   bool lossEnabled=(gContract.active?gContract.lossManagementEnabled:InpLossManagementEnabled);
   bool dailyEnabled=(gContract.active?gContract.dailyLossEnabled:InpDailyLossEnabled);
   return (lossEnabled && dailyEnabled);
  }

void UpdateDailyState()
  {
   static datetime lastCheck=0; datetime now=TimeCurrent(); datetime ds=DayStart(now);
   if(ds==gCurrentDayStart && lastCheck>0 && (now-lastCheck)<5) return; lastCheck=now;
   if(ds!=gCurrentDayStart)
     {
      gCurrentDayStart=ds;
      gDailyTargetLock=false;
      gDailyRiskLock=false;
      gDayWorstMAE=0.0;
      gDayStartBalance=AccountInfoDouble(ACCOUNT_BALANCE);
      RefreshDayStats(true);
      LUMPRO_RebuildPerformanceCache();
      LogEvent("NEW_TRADING_DAY","DayStartBalance="+DoubleToString(gDayStartBalance,2));
     }
   RefreshDayStats(true);
   double realized=gDayNet;
   if(gDayStartBalance<=0.0) gDayStartBalance=AccountInfoDouble(ACCOUNT_BALANCE)-realized;
   if(InpDailyProfitTarget>0.0 && realized>=InpDailyProfitTarget && !gDailyTargetLock) { gDailyTargetLock=true; LogEvent("DAILY_TARGET_REACHED","Today="+DoubleToString(realized,2)); }
   double ownFloating=GetOwnFloatingPnL(); gDailyEffectivePnL=realized+ownFloating;
   double dailyLossLimit=GetDailyLossLimitMoney();

   // P0: autoridade OFF limpa lock antigo/stale imediatamente. Estatisticas continuam calculadas.
   if(!DailyLossAuthorityActive())
     {
      gDailyRiskLock=false;
      return;
     }

   if(dailyLossLimit>0.0 && gDailyEffectivePnL<=-dailyLossLimit && !gDailyRiskLock)
     { gDailyRiskLock=true; LogEvent("DAILY_LOSS_LOCK","RealizedDailyPnL="+DoubleToString(realized,2)+" | OwnFloatingPnL="+DoubleToString(ownFloating,2)+" | EffectiveDailyPnL="+DoubleToString(gDailyEffectivePnL,2)+" | Limit="+DoubleToString(dailyLossLimit,2)); }
  }



string GetLatestOwnExitReason()
  {
   datetime now=TimeCurrent();
   if(!HistorySelect(now-600,now)) return "";
   for(int i=HistoryDealsTotal()-1;i>=0;i--)
     {
      ulong ticket=HistoryDealGetTicket(i);
      if(ticket==0) continue;
      if(HistoryDealGetString(ticket,DEAL_SYMBOL)!=_Symbol) continue;
      if((ulong)HistoryDealGetInteger(ticket,DEAL_MAGIC)!=InpMagicNumber) continue;
      ENUM_DEAL_ENTRY entry=(ENUM_DEAL_ENTRY)HistoryDealGetInteger(ticket,DEAL_ENTRY);
      if(entry!=DEAL_ENTRY_OUT && entry!=DEAL_ENTRY_OUT_BY) continue;
      ENUM_DEAL_REASON r=(ENUM_DEAL_REASON)HistoryDealGetInteger(ticket,DEAL_REASON);
      if(r==DEAL_REASON_TP) return "TP";
      if(r==DEAL_REASON_SL) return "SL_OR_TRAILING";
      if(r==DEAL_REASON_EXPERT) return "EXPERT_CLOSE";
      if(r==DEAL_REASON_CLIENT) return "CLIENT_CLOSE";
      if(r==DEAL_REASON_MOBILE) return "MOBILE_CLOSE";
      if(r==DEAL_REASON_WEB) return "WEB_CLOSE";
      return EnumToString(r);
     }
   return "";
  }

//+------------------------------------------------------------------+
//| Noticias                                                          |
//+------------------------------------------------------------------+
bool IsNewsBlocked(string &name,string &currency,datetime &when)
  {
   ENUM_NEWS_STATE st=GetNewsState(name,currency,when);
   return (st==NEWS_BLOCKED || st==NEWS_UNAVAILABLE);
  }



bool CheckCurrencyNews(const string currency,const datetime now,string &event_name,datetime &event_time)
  {
   event_name=""; event_time=0;
   if(InpMinutesBeforeNews<0 || InpMinutesAfterNews<0) return false;
   int before=InpMinutesBeforeNews*60,after=InpMinutesAfterNews*60;
   MqlCalendarValue values[];
   ResetLastError();
   int total=CalendarValueHistory(values,now-after,now+before,"",currency);
   if(total<=0) return false;
   bool found=false; double best=DBL_MAX;
   for(int i=0;i<total;i++)
     {
      MqlCalendarEvent ev; if(!CalendarEventById(values[i].event_id,ev)) continue;
      if(ev.time_mode!=CALENDAR_TIMEMODE_DATETIME) continue;
      if(ev.importance<InpMinNewsImportance) continue;
      datetime t=values[i].time;
      if(now<t-before || now>t+after) continue;
      double d=MathAbs((double)(t-now));
      if(!found || d<best) { found=true; best=d; event_name=ev.name; event_time=t; }
     }
   return found;
  }

//+------------------------------------------------------------------+
//| Spread / tendencia                                                |
//+------------------------------------------------------------------+
bool IsSpreadAllowed(double atr,double &spreadPoints,double &spreadAtrPct)
  {
   double ask=SymbolInfoDouble(_Symbol,SYMBOL_ASK),bid=SymbolInfoDouble(_Symbol,SYMBOL_BID);
   double point=SymbolInfoDouble(_Symbol,SYMBOL_POINT);
   if(point<=0.0 || atr<=0.0 || ask<=0.0 || bid<=0.0) return false;
   double spread=ask-bid; spreadPoints=spread/point; spreadAtrPct=(spread/atr)*100.0;
   double cap=CfgMaxSpreadATRPercent();
   if(cap<=0.0) return true;
   return (spreadAtrPct<=cap);
  }

bool IsTrendAllowed(int direction)
  {
   if(InpTrendFilterMode==TREND_FILTER_OFF) return true;
   if(ArraySize(gEMA)<=InpTrendConfirmBars+1) return false;
   if(InpTrendFilterMode==TREND_EMA200_SOFT)
     { double c=iClose(_Symbol,PERIOD_M1,1); return (direction>0 ? c>gEMA[1] : c<gEMA[1]); }

   int n=InpTrendConfirmBars; if(n<1) n=1;
   for(int i=1;i<=n;i++)
     {
      double lo=iLow(_Symbol,PERIOD_M1,i),hi=iHigh(_Symbol,PERIOD_M1,i);
      if(lo<=0.0 || hi<=0.0 || gEMA[i]<=0.0) return false;
      if(direction>0 && lo<=gEMA[i]) return false;
      if(direction<0 && hi>=gEMA[i]) return false;
     }
   return true;
  }

//+------------------------------------------------------------------+
//| Motor de liquidez (inalterado na logica)                          |
//+------------------------------------------------------------------+
bool IsConfirmedSwingLow(int shift,int depth)
  {
   if(shift<=depth || depth<1) return false;
   double v=iLow(_Symbol,PERIOD_M1,shift); if(v<=0.0) return false;
   for(int d=1;d<=depth;d++)
     { if(v>=iLow(_Symbol,PERIOD_M1,shift-d)) return false; if(v>=iLow(_Symbol,PERIOD_M1,shift+d)) return false; }
   return true;
  }

bool IsConfirmedSwingHigh(int shift,int depth)
  {
   if(shift<=depth || depth<1) return false;
   double v=iHigh(_Symbol,PERIOD_M1,shift); if(v<=0.0) return false;
   for(int d=1;d<=depth;d++)
     { if(v<=iHigh(_Symbol,PERIOD_M1,shift-d)) return false; if(v<=iHigh(_Symbol,PERIOD_M1,shift+d)) return false; }
   return true;
  }

void ConsiderLiquidityCandidate(int direction,double level,double baseScore,string type,double atr,LiquidityContext &best)
  {
   if(level<=0.0 || atr<=0.0) return;
   double point=SymbolInfoDouble(_Symbol,SYMBOL_POINT); if(point<=0.0) return;
   double lo=iLow(_Symbol,PERIOD_M1,1),hi=iHigh(_Symbol,PERIOD_M1,1),cl=iClose(_Symbol,PERIOD_M1,1);
   double minSweep=atr*InpSweepMinATR,maxSweep=atr*InpSweepMaxATR;
   double nearDist=MathMax(atr*InpLiquidityNearATR,InpEqualLiquidityMinPoints*point);
   double score=0.0; string evType="";

   if(direction>0)
     {
      double penetration=level-lo;
      if(lo<level && cl>level && penetration>=minSweep && penetration<=maxSweep) { score=baseScore; evType="SWEEP_"+type; }
      else if(MathAbs(lo-level)<=nearDist && cl>level) { score=MathMin(baseScore,50.0); evType="RETEST_"+type; }
      else if(MathAbs(cl-level)<=nearDist) { score=MathMin(baseScore,30.0); evType="NEAR_"+type; }
     }
   else
     {
      double penetration=hi-level;
      if(hi>level && cl<level && penetration>=minSweep && penetration<=maxSweep) { score=baseScore; evType="SWEEP_"+type; }
      else if(MathAbs(hi-level)<=nearDist && cl<level) { score=MathMin(baseScore,50.0); evType="RETEST_"+type; }
      else if(MathAbs(cl-level)<=nearDist) { score=MathMin(baseScore,30.0); evType="NEAR_"+type; }
     }

   if(score>best.score) { best.valid=(score>0.0); best.level=level; best.score=score; best.type=evType; }
  }

double FindEqualLiquidityLevel(int direction,double atr)
  {
   double point=SymbolInfoDouble(_Symbol,SYMBOL_POINT); if(point<=0.0 || atr<=0.0) return 0.0;
   double tol=MathMax(InpEqualLiquidityMinPoints*point,atr*InpEqualLiquidityATR);
   double swings[]; int count=0;
   int depth=InpSwingDepth; if(depth<1) depth=1;
   int maxShift=InpLiquidityLookback; if(maxShift<depth+5) maxShift=depth+5;

   for(int i=depth+1;i<=maxShift;i++)
     {
      bool ok=(direction>0 ? IsConfirmedSwingLow(i,depth) : IsConfirmedSwingHigh(i,depth));
      if(!ok) continue;
      double v=(direction>0 ? iLow(_Symbol,PERIOD_M1,i) : iHigh(_Symbol,PERIOD_M1,i));
      ArrayResize(swings,count+1); swings[count]=v; count++; if(count>=40) break;
     }
   if(count<2) return 0.0;

   double signalPrice=(direction>0 ? iLow(_Symbol,PERIOD_M1,1) : iHigh(_Symbol,PERIOD_M1,1));
   double bestLevel=0.0,bestDist=DBL_MAX;
   for(int a=0;a<count-1;a++)
      for(int b=a+1;b<count;b++)
         if(MathAbs(swings[a]-swings[b])<=tol)
           {
            double level=(swings[a]+swings[b])*0.5;
            double d=MathAbs(signalPrice-level);
            if(d<bestDist) { bestDist=d; bestLevel=level; }
           }
   return bestLevel;
  }

double FindExtremeLevel(int direction,int lookback)
  {
   if(lookback<5) lookback=5;
   double level=0.0;
   for(int i=2;i<2+lookback;i++)
     {
      double v=(direction>0 ? iLow(_Symbol,PERIOD_M1,i) : iHigh(_Symbol,PERIOD_M1,i));
      if(v<=0.0) continue;
      if(level==0.0) level=v;
      else { if(direction>0 && v<level) level=v; if(direction<0 && v>level) level=v; }
     }
   return level;
  }

void EvaluateLiquidity(int direction,double atr,LiquidityContext &out)
  {
   out.valid=false; out.level=0.0; out.score=0.0; out.type="NONE";
   double pd=(direction>0 ? iLow(_Symbol,PERIOD_D1,1) : iHigh(_Symbol,PERIOD_D1,1));
   ConsiderLiquidityCandidate(direction,pd,90.0,(direction>0?"PDL":"PDH"),atr,out);
   double equalLevel=FindEqualLiquidityLevel(direction,atr);
   if(equalLevel>0.0) ConsiderLiquidityCandidate(direction,equalLevel,100.0,(direction>0?"EQUAL_LOW":"EQUAL_HIGH"),atr,out);

   int depth=InpSwingDepth; if(depth<1) depth=1;
   int maxShift=InpLiquidityLookback; if(maxShift<depth+5) maxShift=depth+5;
   for(int i=depth+1;i<=maxShift;i++)
     {
      bool ok=(direction>0 ? IsConfirmedSwingLow(i,depth) : IsConfirmedSwingHigh(i,depth));
      if(!ok) continue;
      double level=(direction>0 ? iLow(_Symbol,PERIOD_M1,i) : iHigh(_Symbol,PERIOD_M1,i));
      ConsiderLiquidityCandidate(direction,level,80.0,(direction>0?"SWING_LOW":"SWING_HIGH"),atr,out);
     }

   ConsiderLiquidityCandidate(direction,FindExtremeLevel(direction,InpExtremeLookbackFast),70.0,(direction>0?"EXTREME_LOW_60":"EXTREME_HIGH_60"),atr,out);
   ConsiderLiquidityCandidate(direction,FindExtremeLevel(direction,InpExtremeLookbackSlow),70.0,(direction>0?"EXTREME_LOW_120":"EXTREME_HIGH_120"),atr,out);
  }

//+------------------------------------------------------------------+
//| Candle Flow (inalterado; removido o parametro atr nao utilizado)  |
//+------------------------------------------------------------------+
double BodyScore(int direction,int shift)
  {
   double o=iOpen(_Symbol,PERIOD_M1,shift),c=iClose(_Symbol,PERIOD_M1,shift),h=iHigh(_Symbol,PERIOD_M1,shift),l=iLow(_Symbol,PERIOD_M1,shift);
   double range=h-l; if(range<=0.0) return 0.0;
   bool dirOk=(direction>0 ? c>o : c<o); if(!dirOk) return 0.0;
   double ratio=MathAbs(c-o)/range;
   if(ratio>=0.70) return 30.0;
   if(ratio>=0.55) return 25.0;
   if(ratio>=0.40) return 18.0;
   if(ratio>=0.25) return 10.0;
   return 0.0;
  }

double CloseLocationScore(int direction,int shift)
  {
   double c=iClose(_Symbol,PERIOD_M1,shift),h=iHigh(_Symbol,PERIOD_M1,shift),l=iLow(_Symbol,PERIOD_M1,shift);
   double range=h-l; if(range<=0.0) return 0.0;
   double loc=(direction>0 ? (c-l)/range : (h-c)/range);
   if(loc>=0.85) return 20.0;
   if(loc>=0.70) return 15.0;
   if(loc>=0.60) return 10.0;
   if(loc>=0.50) return 5.0;
   return 0.0;
  }

double WickScore(int direction,int shift)
  {
   double o=iOpen(_Symbol,PERIOD_M1,shift),c=iClose(_Symbol,PERIOD_M1,shift),h=iHigh(_Symbol,PERIOD_M1,shift),l=iLow(_Symbol,PERIOD_M1,shift);
   double range=h-l; if(range<=0.0) return 0.0;
   double upper=h-MathMax(o,c),lower=MathMin(o,c)-l;
   double wick=(direction>0 ? lower : upper),opposite=(direction>0 ? upper : lower),ratio=wick/range;
   if(ratio>=0.45 && wick>opposite*1.25) return 15.0;
   if(ratio>=0.30 && wick>opposite) return 12.0;
   if(ratio>=0.20) return 8.0;
   if(ratio>=0.12) return 4.0;
   return 0.0;
  }

double PersistenceScore(int direction,int lookback)
  {
   if(lookback<2) lookback=2;
   double bull=0.0,bear=0.0;
   for(int i=1;i<=lookback;i++)
     {
      double o=iOpen(_Symbol,PERIOD_M1,i),c=iClose(_Symbol,PERIOD_M1,i);
      if(c>o) bull+=(c-o); else if(c<o) bear+=(o-c);
     }
   double total=bull+bear; if(total<=0.0) return 0.0;
   double ratio=(direction>0 ? bull : bear)/total;
   if(ratio>=0.80) return 15.0;
   if(ratio>=0.68) return 12.0;
   if(ratio>=0.58) return 8.0;
   if(ratio>=0.52) return 4.0;
   return 0.0;
  }

double MicrostructureScore(int direction)
  {
   double c1=iClose(_Symbol,PERIOD_M1,1),h1=iHigh(_Symbol,PERIOD_M1,1),l1=iLow(_Symbol,PERIOD_M1,1);
   double c2=iClose(_Symbol,PERIOD_M1,2),h2=iHigh(_Symbol,PERIOD_M1,2),l2=iLow(_Symbol,PERIOD_M1,2);
   double h3=iHigh(_Symbol,PERIOD_M1,3),l3=iLow(_Symbol,PERIOD_M1,3);
   if(direction>0)
     { if(c1>h2) return 10.0; if(l1>l2 && c1>c2) return 8.0; if(l2>l3 && c1>c2) return 5.0; }
   else
     { if(c1<l2) return 10.0; if(h1<h2 && c1<c2) return 8.0; if(h2<h3 && c1<c2) return 5.0; }
   return 0.0;
  }

double VolumeScore()
  {
   if(!InpUseTickVolume) return 0.0;
   int n=InpVolumeLookback; if(n<5) n=5;
   long v1=iVolume(_Symbol,PERIOD_M1,1); if(v1<=0) return 0.0;
   double avg=0.0; int cnt=0;
   for(int i=2;i<2+n;i++) { long v=iVolume(_Symbol,PERIOD_M1,i); if(v<=0) continue; avg+=(double)v; cnt++; }
   if(cnt<=0) return 0.0;
   avg/=cnt; if(avg<=0.0) return 0.0;
   double ratio=(double)v1/avg,full=InpVolumeFullScoreRatio; if(full<=1.0) full=1.20;
   if(ratio>=full) return 10.0;
   if(ratio>=1.10) return 7.0;
   if(ratio>=1.00) return 4.0;
   return 0.0;
  }

void CalculateFlowScores(double &buyScore,double &sellScore,bool logResult=true)
  {
   int lb=InpFlowLookback; if(lb<2) lb=2;
   double vScore=VolumeScore();
   buyScore =BodyScore(1,1)+CloseLocationScore(1,1)+WickScore(1,1)+PersistenceScore(1,lb)+MicrostructureScore(1)+vScore;
   sellScore=BodyScore(-1,1)+CloseLocationScore(-1,1)+WickScore(-1,1)+PersistenceScore(-1,lb)+MicrostructureScore(-1)+vScore;
   if(buyScore>100.0)  buyScore=100.0;
   if(sellScore>100.0) sellScore=100.0;
   if(logResult && InpVerboseLogs)
     {
      string ev="FLOW_NEUTRAL";
      if(buyScore>=InpMinFlowScore && buyScore>=sellScore+InpFlowDominance) ev="FLOW_BUY";
      else if(sellScore>=InpMinFlowScore && sellScore>=buyScore+InpFlowDominance) ev="FLOW_SELL";
      LogEvent(ev,"BuyFlow="+DoubleToString(buyScore,1)+" | SellFlow="+DoubleToString(sellScore,1));
     }
  }

bool BuildInitialSignal(SignalContext &sig)
  {
   ResetSignal(sig);
   double atr=(ArraySize(gATR)>1 ? gATR[1] : 0.0);
   if(atr<=0.0)
     {
      gSetupDiagnosisValid=false;
      gSetupDiagnosisCode="SETUP_WAIT_HISTORY";
      gSetupHead="AGUARDANDO HISTÓRICO";
      gSetupDetail="Indicadores ainda sem barras suficientes";
      gSetupLevel=1;
      return false;
     }
   double buyFlow=0.0,sellFlow=0.0; CalculateFlowScores(buyFlow,sellFlow,true);
   LiquidityContext buyLiq,sellLiq; EvaluateLiquidity(1,atr,buyLiq); EvaluateLiquidity(-1,atr,sellLiq);

   // RC10: diagnostico usa EXATAMENTE os mesmos Flow/Liquidity desta avaliacao.
   BuildSetupDiagnosis(buyFlow,sellFlow,buyLiq,sellLiq);
   LUMPRO_CommitSetupDiagnosis(iTime(_Symbol,PERIOD_M1,1),buyFlow,sellFlow,buyLiq,sellLiq);

   if(InpVerboseLogs && buyLiq.valid)
     {
      string ev=(StringFind(buyLiq.type,"SWEEP_")==0 ? "LIQUIDITY_SWEEP" : (StringFind(buyLiq.type,"RETEST_")==0 ? "LIQUIDITY_RETEST" : "LIQUIDITY_DETECTED"));
      LogEvent(ev,"Direction=BUY | Type="+buyLiq.type+" | Level="+DoubleToString(buyLiq.level,_Digits)+" | Score="+DoubleToString(buyLiq.score,1));
     }
   if(InpVerboseLogs && sellLiq.valid)
     {
      string ev=(StringFind(sellLiq.type,"SWEEP_")==0 ? "LIQUIDITY_SWEEP" : (StringFind(sellLiq.type,"RETEST_")==0 ? "LIQUIDITY_RETEST" : "LIQUIDITY_DETECTED"));
      LogEvent(ev,"Direction=SELL | Type="+sellLiq.type+" | Level="+DoubleToString(sellLiq.level,_Digits)+" | Score="+DoubleToString(sellLiq.score,1));
     }

   bool buyOk=InpAllowBuy && IsTrendAllowed(1) && buyLiq.valid && buyLiq.score>=InpMinEntryLiquidityScore && buyFlow>=InpMinFlowScore && buyFlow>=sellFlow+InpFlowDominance;
   bool sellOk=InpAllowSell && IsTrendAllowed(-1) && sellLiq.valid && sellLiq.score>=InpMinEntryLiquidityScore && sellFlow>=InpMinFlowScore && sellFlow>=buyFlow+InpFlowDominance;
   double buyCombined=(buyLiq.valid ? 0.40*buyLiq.score+0.60*buyFlow : 0.0);
   double sellCombined=(sellLiq.valid ? 0.40*sellLiq.score+0.60*sellFlow : 0.0);

   if(buyOk && buyCombined>=InpMinCombinedScore && (!sellOk || buyCombined>=sellCombined))
     { sig.direction=1; sig.liquidityLevel=buyLiq.level; sig.liquidityScore=buyLiq.score; sig.liquidityType=buyLiq.type; sig.combinedScore=buyCombined; }
   else if(sellOk && sellCombined>=InpMinCombinedScore)
     { sig.direction=-1; sig.liquidityLevel=sellLiq.level; sig.liquidityScore=sellLiq.score; sig.liquidityType=sellLiq.type; sig.combinedScore=sellCombined; }
   else
     {
      if(InpVerboseLogs)
         LogEvent("SIGNAL_REJECTED",
                  "Reason=SETUP_SCORE_NOT_MET | BuyLiq="+DoubleToString(buyLiq.score,1)+
                  " | SellLiq="+DoubleToString(sellLiq.score,1)+
                  " | BuyFlow="+DoubleToString(buyFlow,1)+
                  " | SellFlow="+DoubleToString(sellFlow,1)+
                  " | BuyCombined="+DoubleToString(buyCombined,1)+
                  " | SellCombined="+DoubleToString(sellCombined,1));
      return false;
     }

   sig.signalBar=iTime(_Symbol,PERIOD_M1,1); sig.activationBar=iTime(_Symbol,PERIOD_M1,0);
   sig.buyFlowScore=buyFlow; sig.sellFlowScore=sellFlow; sig.atr=atr;
   double sp=0.0,spPct=0.0; IsSpreadAllowed(atr,sp,spPct); sig.spread=sp; gLastSignal=sig;
   return true;
  }

//+------------------------------------------------------------------+
//| Autorizacao                                                       |
//+------------------------------------------------------------------+
bool IsEmergencyCooldownActive()
  {
   if(InpPostEmergencyCooldownSeconds<=0) return false;
   if(gLastEmergencyExitTime<=0) return false;
   return ((TimeCurrent()-gLastEmergencyExitTime)<InpPostEmergencyCooldownSeconds);
  }

//+------------------------------------------------------------------+
//| LUMERA PRO (B6) - guarda anti-duplicacao.                              |
//| Bloqueia um novo envio enquanto a posicao anterior ainda nao       |
//| apareceu na lista do terminal. Sem isto, um grid pode ser          |
//| executado duas vezes com o mesmo lote.                             |
//+------------------------------------------------------------------+
bool IsAwaitingOrderConfirmation(string &reason)
  {
   reason="";
   if(gExecutionPending)
     {
      ResolvePendingExecution();
      if(gExecutionPending)
        {
         if(gExecutionState==EXEC_RECONCILIATION_REQUIRED ||
            gExecutionState==EXEC_AMBIGUOUS ||
            gExecutionState==EXEC_UNRESOLVED ||
            gExecutionState==EXEC_PARTIALLY_FILLED)
            reason="EXECUTION_RECONCILIATION_REQUIRED";
         else
            reason="AWAITING_EXECUTION_EVIDENCE";
         return true;
        }
     }

   // gExpectedPositions permanece apenas como evidencia auxiliar de hedging.
   // Sem pending ativo, contagem de posicoes nao possui autoridade para criar mismatch.
   if(gExpectedPositions>0)
     {
      LogEvent("POSITION_COUNT_AUXILIARY_RELEASED",
               "Expected="+IntegerToString(gExpectedPositions)+
               " | Observed="+IntegerToString(gBasket.positions)+
               " | Reason=NO_ACTIVE_EXECUTION_PENDING");
      gExpectedPositions=0;
      gOrderSentTime=0;
     }
   return false;
  }



//+------------------------------------------------------------------+
//| LUMERA PRO - SESSAO DO SIMBOLO                                         |
//|                                                                   |
//| Le as sessoes declaradas pela corretora. Nao ha horario fixo no   |
//| codigo: muda de broker ou de fuso e continua correto.             |
//|                                                                   |
//| O MT5 nunca devolve uma sessao cruzando a meia-noite: ela vem     |
//| partida em "termina 24:00" + "comeca 00:00" no dia seguinte.      |
//| Por isso a continuidade e' verificada nos dois sentidos, senao o  |
//| EA bloquearia um "fechamento" que nao existe.                     |
//+------------------------------------------------------------------+
bool GetSessionBounds(bool &inSession,int &minsFromOpen,int &minsToClose)
  {
   inSession=false; minsFromOpen=99999; minsToClose=99999;

   datetime now=TimeTradeServer();
   if(now<=0) now=TimeCurrent();
   if(now<=0) return false;

   MqlDateTime dt;
   TimeToStruct(now,dt);
   ENUM_DAY_OF_WEEK dow=(ENUM_DAY_OF_WEEK)dt.day_of_week;
   int sec=dt.hour*3600+dt.min*60+dt.sec;

   const int DAYSEC=86400;
   datetime f=0,t=0;

   for(int i=0;i<8;i++)
     {
      if(!SymbolInfoSessionTrade(_Symbol,dow,i,f,t)) break;
      int a=(int)f, b=(int)t;
      if(b<=a) b=DAYSEC;                 // sessao ate o fim do dia
      if(sec<a || sec>b) continue;       // nao e' esta sessao

      inSession=true;

      // Abertura: se a sessao comeca em 00:00 e o dia anterior termina
      // em 24:00, o mercado nunca fechou - nao existe "abertura" aqui.
      bool realOpen=true;
      if(a==0)
        {
         ENUM_DAY_OF_WEEK pv=(ENUM_DAY_OF_WEEK)((dow+6)%7);
         datetime pf=0,pt=0;
         for(int k=0;k<8;k++)
           {
            if(!SymbolInfoSessionTrade(_Symbol,pv,k,pf,pt)) break;
            if((int)pt>=DAYSEC) { realOpen=false; break; }
           }
        }

      // Fechamento: mesma logica no sentido oposto.
      bool realClose=true;
      if(b>=DAYSEC)
        {
         ENUM_DAY_OF_WEEK nx=(ENUM_DAY_OF_WEEK)((dow+1)%7);
         datetime nf=0,nt=0;
         if(SymbolInfoSessionTrade(_Symbol,nx,0,nf,nt) && (int)nf==0)
            realClose=false;
        }

      minsFromOpen=(realOpen  ? (sec-a)/60 : 99999);
      minsToClose =(realClose ? (b-sec)/60 : 99999);
      return true;
     }

   return true;   // consultou com sucesso, mas esta fora de sessao
  }

bool IsSessionWindowAllowed(string &reason)
  {
   reason="";
   bool useFilter=(gContract.active?gContract.useSessionFilter:InpUseSessionFilter);
   int blockAfter=(gContract.active?gContract.blockMinutesAfterOpen:InpBlockMinutesAfterOpen);
   int blockBefore=(gContract.active?gContract.blockMinutesBeforeClose:InpBlockMinutesBeforeClose);
   if(!useFilter) return true;

   bool inSession=false;
   int fromOpen=0,toClose=0;
   // Falha de leitura de sessao durante basket e' fail-closed para NOVA exposicao.
   if(!GetSessionBounds(inSession,fromOpen,toClose))
     { reason="SESSION_DATA_UNAVAILABLE"; return false; }

   if(!inSession)
     {
      reason="MARKET_CLOSED";
      return false;
     }

   if(blockAfter>0 && fromOpen<blockAfter)
     {
      reason="SESSION_OPEN_"+IntegerToString(blockAfter-fromOpen)+"MIN_LEFT";
      return false;
     }

   if(blockBefore>0 && toClose<=blockBefore)
     {
      reason="SESSION_CLOSE_IN_"+IntegerToString(toClose)+"MIN";
      return false;
     }

   return true;
  }


//+------------------------------------------------------------------+
//| LUMERA PRO - LUCRO DA SEMANA E DO MES                                  |
//| Semana comeca na SEGUNDA 00:00 do servidor (mesma base do dia).   |
//+------------------------------------------------------------------+
datetime WeekStart(datetime t)
  {
   MqlDateTime d; TimeToStruct(t,d);
   int dow=d.day_of_week;            // 0 = domingo
   int back=(dow==0 ? 6 : dow-1);
   return DayStart(t)-back*86400;
  }

double GetWeekProfit()
  {
   datetime now=TimeCurrent();
   return GetProfitFrom(WeekStart(now),now);
  }

void LUMPRO_PerformanceCostBreakdown(datetime from,datetime to,double &commission,double &swap,double &fees)
  {
   commission=0.0; swap=0.0; fees=0.0;
   if(!HistorySelect(from,to)) return;
   int total=HistoryDealsTotal();
   for(int i=0;i<total;i++)
     {
      ulong t=HistoryDealGetTicket(i);
      if(t==0) continue;
      if(HistoryDealGetString(t,DEAL_SYMBOL)!=_Symbol) continue;
      if((ulong)HistoryDealGetInteger(t,DEAL_MAGIC)!=InpMagicNumber) continue;
      ENUM_DEAL_TYPE dt=(ENUM_DEAL_TYPE)HistoryDealGetInteger(t,DEAL_TYPE);
      if(dt!=DEAL_TYPE_BUY && dt!=DEAL_TYPE_SELL) continue;
      commission+=HistoryDealGetDouble(t,DEAL_COMMISSION);
      swap+=HistoryDealGetDouble(t,DEAL_SWAP);
      fees+=HistoryDealGetDouble(t,DEAL_FEE);
     }
  }

void LUMPRO_RebuildPerformanceCache()
  {
   datetime now=TimeCurrent();
   MqlDateTime yd; TimeToStruct(now,yd); yd.mon=1; yd.day=1; yd.hour=0; yd.min=0; yd.sec=0;
   datetime yearStart=StructToTime(yd);
   datetime dayStart=DayStart(now);
   datetime weekStart=WeekStart(now);
   MqlDateTime md; TimeToStruct(now,md); md.day=1; md.hour=0; md.min=0; md.sec=0;
   datetime monthStart=StructToTime(md);

   gPerfCacheDayStart=dayStart;
   gPerfCacheWeekStart=weekStart;
   gPerfCacheMonthStart=monthStart;
   gPerfCacheYearStart=yearStart;

   gBasketsToday=0; gBasketsWeek=0; gBasketsMonth=0; gBasketsYear=0;
   gBasketWinsToday=0; gBasketLossesToday=0;
   gPerfProfitToday=0.0; gPerfProfitWeek=0.0; gPerfProfitMonth=0.0; gPerfProfitYear=0.0;
   gBestBasketToday=0.0; gWorstBasketToday=0.0;
   gPerfActiveVolume=0.0; gPerfCurrentBasketNet=0.0; gPerfCurrentBasketStart=0;

   if(!HistorySelect(yearStart,now)) return;
   double activeVol=0.0;
   double basketNet=0.0;
   datetime basketStart=0;
   double volStep=SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_STEP); if(volStep<=0.0) volStep=0.0000001;

   int total=HistoryDealsTotal();
   for(int i=0;i<total;i++)
     {
      ulong t=HistoryDealGetTicket(i);
      if(t==0) continue;
      if(HistoryDealGetString(t,DEAL_SYMBOL)!=_Symbol) continue;
      if((ulong)HistoryDealGetInteger(t,DEAL_MAGIC)!=InpMagicNumber) continue;
      ENUM_DEAL_TYPE dt=(ENUM_DEAL_TYPE)HistoryDealGetInteger(t,DEAL_TYPE);
      if(dt!=DEAL_TYPE_BUY && dt!=DEAL_TYPE_SELL) continue;
      ENUM_DEAL_ENTRY en=(ENUM_DEAL_ENTRY)HistoryDealGetInteger(t,DEAL_ENTRY);
      datetime ts=(datetime)HistoryDealGetInteger(t,DEAL_TIME);
      double vol=HistoryDealGetDouble(t,DEAL_VOLUME);
      double net=HistoryDealGetDouble(t,DEAL_PROFIT)+HistoryDealGetDouble(t,DEAL_SWAP)+
                 HistoryDealGetDouble(t,DEAL_COMMISSION)+HistoryDealGetDouble(t,DEAL_FEE);

      // Lucro dos periodos = resultado realizado no proprio periodo.
      // Contagem de operacoes continua sendo basket/ciclo encerrado.
      gPerfProfitYear+=net;
      if(ts>=monthStart) gPerfProfitMonth+=net;
      if(ts>=weekStart)  gPerfProfitWeek +=net;
      if(ts>=dayStart)   gPerfProfitToday+=net;

      if(activeVol<=volStep*0.5 && (en==DEAL_ENTRY_IN || en==DEAL_ENTRY_INOUT))
        { basketStart=ts; basketNet=0.0; }
      basketNet+=net;

      if(en==DEAL_ENTRY_IN) activeVol+=vol;
      else if(en==DEAL_ENTRY_OUT || en==DEAL_ENTRY_OUT_BY) activeVol=MathMax(0.0,activeVol-vol);
      else if(en==DEAL_ENTRY_INOUT)
        {
         // O LUMERA opera em hedging. INOUT e tratado de forma conservadora:
         // o ciclo anterior fecha e o novo ciclo fica para a proxima reconstrucao.
         activeVol=vol;
        }

      if(activeVol<=volStep*0.5 && basketStart>0)
        {
         gBasketsYear++;
         if(ts>=monthStart) gBasketsMonth++;
         if(ts>=weekStart)  gBasketsWeek++;
         if(ts>=dayStart)
           {
            gBasketsToday++;
            if(basketNet>0.0) gBasketWinsToday++;
            else if(basketNet<0.0) gBasketLossesToday++;
            if(gBasketsToday==1 || basketNet>gBestBasketToday) gBestBasketToday=basketNet;
            if(gBasketsToday==1 || basketNet<gWorstBasketToday) gWorstBasketToday=basketNet;
           }
         basketStart=0; basketNet=0.0;
        }
     }

   gPerfActiveVolume=activeVol;
   gPerfCurrentBasketNet=basketNet;
   gPerfCurrentBasketStart=basketStart;
   gWeekProfit=gPerfProfitWeek;
   gMonthProfit=gPerfProfitMonth;
   gYearProfit=gPerfProfitYear;
   gPeriodRefresh=now;
  }

void LUMPRO_UpdatePerformanceCacheFromDeal(ulong dealTicket)
  {
   if(dealTicket==0 || !HistoryDealSelect(dealTicket)) return;
   if(HistoryDealGetString(dealTicket,DEAL_SYMBOL)!=_Symbol) return;
   if((ulong)HistoryDealGetInteger(dealTicket,DEAL_MAGIC)!=InpMagicNumber) return;
   ENUM_DEAL_TYPE dt=(ENUM_DEAL_TYPE)HistoryDealGetInteger(dealTicket,DEAL_TYPE);
   if(dt!=DEAL_TYPE_BUY && dt!=DEAL_TYPE_SELL) return;

   datetime ts=(datetime)HistoryDealGetInteger(dealTicket,DEAL_TIME);
   datetime d0=DayStart(ts),w0=WeekStart(ts);
   MqlDateTime md; TimeToStruct(ts,md); md.day=1; md.hour=0; md.min=0; md.sec=0;
   datetime m0=StructToTime(md);
   MqlDateTime yd; TimeToStruct(ts,yd); yd.mon=1; yd.day=1; yd.hour=0; yd.min=0; yd.sec=0;
   datetime y0=StructToTime(yd);

   // Virada de periodo: uma unica reconstrucao garante fronteiras corretas.
   if(gPerfCacheDayStart!=d0 || gPerfCacheWeekStart!=w0 ||
      gPerfCacheMonthStart!=m0 || gPerfCacheYearStart!=y0)
     {
      LUMPRO_RebuildPerformanceCache();
      return;
     }

   ENUM_DEAL_ENTRY en=(ENUM_DEAL_ENTRY)HistoryDealGetInteger(dealTicket,DEAL_ENTRY);
   if(en==DEAL_ENTRY_INOUT)
     {
      // Caso anomalo para o modo hedging suportado: reconstruir sem inferir ciclo.
      LUMPRO_RebuildPerformanceCache();
      return;
     }

   double vol=HistoryDealGetDouble(dealTicket,DEAL_VOLUME);
   double net=HistoryDealGetDouble(dealTicket,DEAL_PROFIT)+HistoryDealGetDouble(dealTicket,DEAL_SWAP)+
              HistoryDealGetDouble(dealTicket,DEAL_COMMISSION)+HistoryDealGetDouble(dealTicket,DEAL_FEE);
   double step=SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_STEP); if(step<=0.0) step=0.0000001;

   gPerfProfitToday+=net;
   gPerfProfitWeek+=net;
   gPerfProfitMonth+=net;
   gPerfProfitYear+=net;

   if(gPerfActiveVolume<=step*0.5 && en==DEAL_ENTRY_IN)
     {
      gPerfCurrentBasketStart=ts;
      gPerfCurrentBasketNet=0.0;
     }

   gPerfCurrentBasketNet+=net;
   if(en==DEAL_ENTRY_IN) gPerfActiveVolume+=vol;
   else if(en==DEAL_ENTRY_OUT || en==DEAL_ENTRY_OUT_BY)
      gPerfActiveVolume=MathMax(0.0,gPerfActiveVolume-vol);

   if(gPerfActiveVolume<=step*0.5 && gPerfCurrentBasketStart>0 &&
      (en==DEAL_ENTRY_OUT || en==DEAL_ENTRY_OUT_BY))
     {
      double basketNet=gPerfCurrentBasketNet;
      gBasketsYear++;
      gBasketsMonth++;
      gBasketsWeek++;
      gBasketsToday++;
      if(basketNet>0.0) gBasketWinsToday++;
      else if(basketNet<0.0) gBasketLossesToday++;
      if(gBasketsToday==1 || basketNet>gBestBasketToday) gBestBasketToday=basketNet;
      if(gBasketsToday==1 || basketNet<gWorstBasketToday) gWorstBasketToday=basketNet;
      gWeekProfit=gPerfProfitWeek;
      gMonthProfit=gPerfProfitMonth;
      gYearProfit=gPerfProfitYear;
      gPerfCurrentBasketStart=0;
      gPerfCurrentBasketNet=0.0;
      gPeriodRefresh=ts;
     }
  }

void RefreshPeriodStats(bool force=false)
  {
   datetime now=TimeCurrent();
   datetime d0=DayStart(now),w0=WeekStart(now);
   MqlDateTime md; TimeToStruct(now,md); md.day=1; md.hour=0; md.min=0; md.sec=0;
   datetime m0=StructToTime(md);
   MqlDateTime yd; TimeToStruct(now,yd); yd.mon=1; yd.day=1; yd.hour=0; yd.min=0; yd.sec=0;
   datetime y0=StructToTime(yd);

   // Depois do startup, o cache e' atualizado por OnTradeTransaction.
   // Aqui so reconstruimos por solicitacao explicita ou virada de periodo.
   if(force || gPerfCacheYearStart==0 ||
      gPerfCacheDayStart!=d0 || gPerfCacheWeekStart!=w0 ||
      gPerfCacheMonthStart!=m0 || gPerfCacheYearStart!=y0)
      LUMPRO_RebuildPerformanceCache();
  }


//+------------------------------------------------------------------+
//| LUMERA PRO - TELEMETRIA CSV                                            |
//|                                                                   |
//| Tres arquivos por dia, em MQL5\Files\<InpCsvFolder>\:             |
//|   AAAA.MM.DD_SIMBOLO_MAGIC_bars.csv                               |
//|   AAAA.MM.DD_SIMBOLO_MAGIC_events.csv                             |
//|   AAAA.MM.DD_SIMBOLO_MAGIC_baskets.csv                            |
//|                                                                   |
//| Separados de proposito: misturar granularidades num arquivo so    |
//| inviabiliza tabela dinamica. bars = contexto continuo (o que o    |
//| log do MT5 nao tem), events = decisoes, baskets = resultado.      |
//|                                                                   |
//| Escrita abre/fecha a cada linha. E' mais lento que manter o       |
//| handle aberto, mas se o terminal cair nada se perde - e a         |
//| frequencia (1 linha/minuto) torna o custo irrelevante.            |
//+------------------------------------------------------------------+

// Ponto decimal fixo: com locale pt-BR o MT5 escreveria virgula e
// quebraria o separador do CSV.
string CsvNum(double v,int dig)
  {
   string t=DoubleToString(v,dig);
   StringReplace(t,",",".");
   return t;
  }

string CsvSanitize(string t)
  {
   // ':' e '.' no meio do nome sao aceitos, mas caracteres de caminho nao.
   StringReplace(t,":","");
   StringReplace(t,"/","-");
   StringReplace(t,"\\","-");
   StringReplace(t," ","_");
   return t;
  }

string CsvFile(string kind)
  {
   // Compatibilidade interna: somente MARKET_STATE ainda usa o helper legado.
   // O nome efetivo e a rotação são governados por LUMPRO_TelemetryFilePath().
   return LUMPRO_TelemetryFilePath(LUMPRO_TelemetryFamilyForLegacyKind(kind),1);
  }

string CsvErrText(int code)
  {
   switch(code)
     {
      case 5002: return "NOME_DE_ARQUIVO_INVALIDO";
      case 5004: return "NAO_CONSEGUIU_ABRIR";
      case 5018: return "CAMINHO_E_UMA_PASTA";
      case 5019: return "ARQUIVO_NAO_EXISTE";
      case 5020: return "NAO_CONSEGUIU_REESCREVER";
      case 5024: return "PASTA_INEXISTENTE";
     }
   return "ERRO_"+IntegerToString(code);
  }

//+------------------------------------------------------------------+
//| Escrita append.                                                   |
//|                                                                   |
//| CORRECAO LUMERA PRO: a versao anterior abria com FILE_READ|FILE_WRITE. |
//| No MT5 essa combinacao NAO cria arquivo novo - ela falha com      |
//| 5019 quando o arquivo ainda nao existe, e como a primeira         |
//| gravacao do dia e' sempre num arquivo novo, NADA era gravado.     |
//| Agora: arquivo novo -> FILE_WRITE (cria); existente -> READ|WRITE |
//| com seek no fim.                                                  |
//+------------------------------------------------------------------+
bool CsvWrite(string kind,string header,string line)
  {
   if(!InpEnableCsvTelemetry) return false;
   string family=LUMPRO_TelemetryFamilyForLegacyKind(kind);
   return LUMPRO_TelemetryWriteRaw(family,header,line,false);
  }

//+------------------------------------------------------------------+
//| Fotografia do mercado na vela fechada                             |
//+------------------------------------------------------------------+
void CaptureMarketSnapshot()
  {
   gSnap.valid=false;
   gSnap.bar=iTime(_Symbol,PERIOD_M1,1);

   double atr=(ArraySize(gATR)>1 ? gATR[1] : 0.0);
   gSnap.atr=atr;
   gSnap.bid=SymbolInfoDouble(_Symbol,SYMBOL_BID);
   gSnap.ask=SymbolInfoDouble(_Symbol,SYMBOL_ASK);

   double sp=0.0,spPct=0.0;
   IsSpreadAllowed(atr,sp,spPct);
   gSnap.spreadPts=sp; gSnap.spreadAtrPct=spPct;

   double point=SymbolInfoDouble(_Symbol,SYMBOL_POINT);
   gSnap.ema   =(ArraySize(gEMA)>1 ? gEMA[1] : 0.0);
   gSnap.close1=iClose(_Symbol,PERIOD_M1,1);
   gSnap.distEmaPts=(point>0.0 && gSnap.ema>0.0 ? (gSnap.close1-gSnap.ema)/point : 0.0);

   gSnap.trendBuy =IsTrendAllowed(1);
   gSnap.trendSell=IsTrendAllowed(-1);
   gSnap.trendLabel="NEUTRO";
   if(InpTrendFilterMode==TREND_FILTER_OFF)            gSnap.trendLabel="OFF";
   else if(gSnap.trendBuy && !gSnap.trendSell)         gSnap.trendLabel="COMPRA";
   else if(gSnap.trendSell && !gSnap.trendBuy)         gSnap.trendLabel="VENDA";

   gSnap.flowBuy=0.0; gSnap.flowSell=0.0;
   gSnap.liqBuyScore=0.0; gSnap.liqSellScore=0.0;
   gSnap.liqBuyLevel=0.0; gSnap.liqSellLevel=0.0;
   gSnap.liqBuyType="NONE"; gSnap.liqSellType="NONE";
   gSnap.combBuy=0.0; gSnap.combSell=0.0; gSnap.combBest=0.0;

   if(atr>0.0)
     {
      CalculateFlowScores(gSnap.flowBuy,gSnap.flowSell,false);

      LiquidityContext bl,sl;
      EvaluateLiquidity(1,atr,bl);
      EvaluateLiquidity(-1,atr,sl);
      gSnap.liqBuyScore=bl.score;  gSnap.liqBuyLevel=bl.level;  if(bl.type!="") gSnap.liqBuyType=bl.type;
      gSnap.liqSellScore=sl.score; gSnap.liqSellLevel=sl.level; if(sl.type!="") gSnap.liqSellType=sl.type;

      // Mesmas condicoes de BuildInitialSignal: o painel e o CSV nao
      // podem mostrar score que a logica de entrada nao reconheceria.
      bool buyOk =InpAllowBuy  && gSnap.trendBuy  && bl.valid &&
                  bl.score>=InpMinEntryLiquidityScore &&
                  gSnap.flowBuy>=InpMinFlowScore &&
                  gSnap.flowBuy>=gSnap.flowSell+InpFlowDominance;
      bool sellOk=InpAllowSell && gSnap.trendSell && sl.valid &&
                  sl.score>=InpMinEntryLiquidityScore &&
                  gSnap.flowSell>=InpMinFlowScore &&
                  gSnap.flowSell>=gSnap.flowBuy+InpFlowDominance;

      gSnap.combBuy =(buyOk  ? 0.40*bl.score+0.60*gSnap.flowBuy  : 0.0);
      gSnap.combSell=(sellOk ? 0.40*sl.score+0.60*gSnap.flowSell : 0.0);
      gSnap.combBest=MathMax(gSnap.combBuy,gSnap.combSell);
      gSnap.valid=true;
     }

   gSnap.flowSide="NEUTRO";
   if(gSnap.flowBuy>=InpMinFlowScore && gSnap.flowBuy>=gSnap.flowSell+InpFlowDominance)       gSnap.flowSide="COMPRA";
   else if(gSnap.flowSell>=InpMinFlowScore && gSnap.flowSell>=gSnap.flowBuy+InpFlowDominance) gSnap.flowSide="VENDA";

   // volume da vela contra a media das 20 anteriores
   gSnap.volRatio=0.0;
   long v1=iVolume(_Symbol,PERIOD_M1,1);
   if(v1>0)
     {
      double soma=0.0; int c=0;
      for(int i=2;i<22;i++) { long v=iVolume(_Symbol,PERIOD_M1,i); if(v>0){ soma+=(double)v; c++; } }
      if(c>0 && soma>0.0) gSnap.volRatio=(double)v1/(soma/c);
     }
  }

string PersistenceStateText()
  { if(gPersistenceState==PERSIST_OK)return "OK"; if(LUMPRO_PersistenceBlocksTrading())return "MISMATCH"; return "NONE"; }

string NewsStateText()
  { if(gNewsState==NEWS_BLOCKED)return "BLOCKED"; if(gNewsState==NEWS_UNAVAILABLE)return "UNAVAILABLE"; return "CLEAR"; }

string CatastrophicStateText()
  { if(!gContract.active)return "N/A"; if(!gContract.catastrophicRequired)return "NOT_REQUIRED"; if(gCatastrophicProtectionFailed || !gContract.catastrophicConfirmed)return "FAILED"; return "CONFIRMED"; }

string RecoveryPermissionText()
  {
   if(!gBasket.active)return "N/A";
   if(gPersistenceState!=PERSIST_OK || gBasketMixedDirection || gEmergencyExitPending)return "BLOCKED";
   if(gContract.thesisState==RECOVERY_THESIS_INVALIDATED)return "BLOCKED";
   if(CfgCatastrophicRequired() && (gCatastrophicProtectionFailed || !gContract.catastrophicConfirmed))return "BLOCKED";
   if(DailyLossAuthorityActive() && gDailyRiskLock)return "BLOCKED";
   if(gBasket.recoveryLevel>=CfgMaxRecoveryLevels())return "MAX_LEVEL";
   return "ELIGIBLE_BY_DISTANCE_PENDING_GATES";
  }

double RecordedLegTotalVolume()
  { double v=0.0; for(int i=0;i<gLegCount;i++)v+=gLegs[i].volume; return v; }

double RecordedInitialLot()
  { if(gLegCount>0 && gLegs[0].volume>0.0)return gLegs[0].volume; return InpInitialLot; }

//+------------------------------------------------------------------+
//| bars.csv - contexto completo, 1 linha por vela                    |
//+------------------------------------------------------------------+
void CsvBarRow(string decisao,string motivo)
  {
   if(!InpEnableCsvTelemetry || !InpCsvBarsEveryBar) return;

   string header=
     "hora_servidor;hora_gmt;hora_local;vela;bid;ask;spread_pts;spread_atr_pct;atr;"
     "ema200;close1;dist_ema_pts;trend;trend_buy;trend_sell;"
     "liq_buy_tipo;liq_buy_score;liq_buy_nivel;liq_sell_tipo;liq_sell_score;liq_sell_nivel;"
     "flow_buy;flow_sell;flow_lado;vol_ratio;"
     "score_buy;score_sell;score_best;score_min;"
     "estado;decisao;motivo;"
     "cesto_ativo;cesto_dir;pernas;volume;preco_medio;pior_preco;alvo;flutuante;mae;mfe;recovery_nivel;"
     "grid_pts;dist_prox_grid_pts;espaco_ate_stop_pts;stop_consumido_pct;"
     "equity;balance;margem_livre;margin_level;"
     "dia_liquido;dia_ganho;dia_perda;dia_v;dia_p;semana_liquido;mes_liquido;"
     "news_bloqueio;news_evento;sessao_ok;min_ate_fechar;pausa_manual;"
     "build;config_hash_atual;config_hash_basket;contrato;persistencia;thesis;recovery_permission;block_reason;"
     "exposure_atual;exposure_projetada;margin_level_atual;margin_level_projetada;basket_net_pnl;money_peak;money_floor;catastrophic;daily_realized;daily_effective;news_state;"
     "external_news_state;external_severity;external_confidence;potential_bias;market_confirm;strategy_confirm;l0_permission;recovery_permission_news;telemetry_state;csv_part";

   datetime srv=TimeTradeServer(); if(srv<=0) srv=TimeCurrent();
   int delta=ServerGmtOffsetMinutes();
   double point=SymbolInfoDouble(_Symbol,SYMBOL_POINT);

   string nn="",nc=""; datetime nt=0;
   bool news=IsNewsBlocked(nn,nc,nt);
   string sessReason="";
   bool sessOk=IsSessionWindowAllowed(sessReason);
   bool inSess=false; int fOpen=0,tClose=0;
   GetSessionBounds(inSess,fOpen,tClose);

   double gridPts=0.0,distProx=0.0,espaco=0.0,stopPct=0.0;
   if(point>0.0)
     {
      gridPts=GetRecoveryDistancePrice(gSnap.atr)/point;
      if(gBasket.active && gBasket.worstEntry>0.0)
        {
         int dir=(gBasket.direction==POSITION_TYPE_BUY?1:-1);
         double px=(dir>0?gSnap.bid:gSnap.ask);
         double trig=(dir>0?gBasket.worstEntry-gridPts*point:gBasket.worstEntry+gridPts*point);
         distProx=(dir>0?px-trig:trig-px)/point;
        }
     }
   double stopMoney=BasketStopMoneyValue();
   if(stopMoney>0.0)
     {
      stopPct=gBasket.basketFloatingLoss/stopMoney*100.0;
      double mpp=MoneyPerPoint();
      if(mpp>0.0) espaco=(stopMoney-gBasket.basketFloatingLoss)/mpp;
     }

   string line=
     TimeToString(srv,TIME_DATE|TIME_MINUTES|TIME_SECONDS)+";"+
     TimeToString(srv-delta*60,TIME_DATE|TIME_MINUTES|TIME_SECONDS)+";"+
     TimeToString(TimeLocal(),TIME_DATE|TIME_MINUTES|TIME_SECONDS)+";"+
     TimeToString(gSnap.bar,TIME_DATE|TIME_MINUTES)+";"+
     CsvNum(gSnap.bid,_Digits)+";"+CsvNum(gSnap.ask,_Digits)+";"+
     CsvNum(gSnap.spreadPts,1)+";"+CsvNum(gSnap.spreadAtrPct,2)+";"+CsvNum(gSnap.atr,_Digits)+";"+
     CsvNum(gSnap.ema,_Digits)+";"+CsvNum(gSnap.close1,_Digits)+";"+CsvNum(gSnap.distEmaPts,0)+";"+
     gSnap.trendLabel+";"+(gSnap.trendBuy?"1":"0")+";"+(gSnap.trendSell?"1":"0")+";"+
     gSnap.liqBuyType+";"+CsvNum(gSnap.liqBuyScore,1)+";"+CsvNum(gSnap.liqBuyLevel,_Digits)+";"+
     gSnap.liqSellType+";"+CsvNum(gSnap.liqSellScore,1)+";"+CsvNum(gSnap.liqSellLevel,_Digits)+";"+
     CsvNum(gSnap.flowBuy,1)+";"+CsvNum(gSnap.flowSell,1)+";"+gSnap.flowSide+";"+CsvNum(gSnap.volRatio,2)+";"+
     CsvNum(gSnap.combBuy,1)+";"+CsvNum(gSnap.combSell,1)+";"+CsvNum(gSnap.combBest,1)+";"+
     CsvNum(InpMinCombinedScore,1)+";"+
     StateToString(gState)+";"+decisao+";"+motivo+";"+
     (gBasket.active?"1":"0")+";"+
     (gBasket.active?(gBasket.direction==POSITION_TYPE_BUY?"BUY":"SELL"):"")+";"+
     IntegerToString(gBasket.positions)+";"+CsvNum(gBasket.totalVolume,2)+";"+
     CsvNum(gBasket.averagePrice,_Digits)+";"+CsvNum(gBasket.worstEntry,_Digits)+";"+
     CsvNum(gLastKnownBasketTP,_Digits)+";"+CsvNum(gBasket.basketProfit,2)+";"+
     CsvNum(gBasket.maxAdverseExcursion,2)+";"+CsvNum(gBasket.maxFavorableExcursion,2)+";"+
     IntegerToString(gBasket.recoveryLevel)+";"+
     CsvNum(gridPts,0)+";"+CsvNum(distProx,0)+";"+CsvNum(espaco,0)+";"+CsvNum(stopPct,1)+";"+
     CsvNum(AccountInfoDouble(ACCOUNT_EQUITY),2)+";"+
     CsvNum(AccountInfoDouble(ACCOUNT_BALANCE),2)+";"+
     CsvNum(AccountInfoDouble(ACCOUNT_MARGIN_FREE),2)+";"+
     CsvNum(AccountInfoDouble(ACCOUNT_MARGIN_LEVEL),0)+";"+
     CsvNum(gDayNet,2)+";"+CsvNum(gDayGrossWin,2)+";"+CsvNum(gDayGrossLoss,2)+";"+
     IntegerToString(gDayWins)+";"+IntegerToString(gDayLosses)+";"+
     CsvNum(gWeekProfit,2)+";"+CsvNum(gMonthProfit,2)+";"+
     (news?"1":"0")+";"+nn+";"+(sessOk?"1":"0")+";"+IntegerToString(tClose)+";"+
     (gUserEntryPause?"1":"0")+";"+
     LUMPRO_EA_VERSION+";"+gCurrentConfigHash+";"+(gContract.active?gContract.configHash:"")+";"+(gContract.active?"FROZEN":"NONE")+";"+
     PersistenceStateText()+";"+(gContract.active?RecoveryThesisToString(gContract.thesisState):"N/A")+";"+RecoveryPermissionText()+";"+gLastPrimaryBlockReason+";"+
     CsvNum(gBasket.totalVolume,2)+";"+CsvNum(gProjectedExposure,2)+";"+CsvNum(AccountInfoDouble(ACCOUNT_MARGIN_LEVEL),1)+";"+CsvNum(gProjectedMarginLevel,1)+";"+
     CsvNum(gBasket.active?NetMoneyPnL():0.0,2)+";"+CsvNum(gPeakNetMoney,2)+";"+CsvNum(gMoneyFloor,2)+";"+CatastrophicStateText()+";"+
     CsvNum(gDayNet,2)+";"+CsvNum(gDailyEffectivePnL,2)+";"+NewsStateText()+";"+
     LUMPRO_ExternalNewsStateText(gExternalNews.state)+";"+IntegerToString(gExternalNews.severity)+";"+CsvNum(gExternalNews.confidence,4)+";"+
     LUMPRO_CsvEscape(gExternalNews.potentialDirection)+";"+IntegerToString((int)gExternalNews.marketConfirmation)+";"+IntegerToString((int)gExternalNews.strategyConfirmation)+";"+
     ((LUMPRO_ExternalNewsAllowsDirection(1,sessReason)||LUMPRO_ExternalNewsAllowsDirection(-1,sessReason))?"ALLOWED":"BLOCKED")+";"+
     (gBasket.active?(LUMPRO_ExternalNewsAllowsDirection(gBasket.direction==POSITION_TYPE_BUY?1:-1,sessReason)?"ALLOWED":"BLOCKED"):"N/A")+";"+
     (gTelemetryHealthy?"OK":"ERROR")+";"+gCurrentCsvPart;

   CsvWrite("bars",header,line);
  }

//+------------------------------------------------------------------+
//| events.csv - 1 linha por decisao, com o contexto do momento       |
//+------------------------------------------------------------------+
void CsvEventRow(string evento,string detalhe,double preco,double volume,string extra)
  {
   if(!InpEnableCsvTelemetry) return;
   string d=detalhe;
   if(extra!="") d+=(d!=""?" | ":"")+extra;
   if(preco!=0.0) d+=(d!=""?" | ":"")+"Price="+DoubleToString(preco,_Digits);
   if(volume!=0.0) d+=(d!=""?" | ":"")+"Volume="+DoubleToString(volume,4);
   // Eventos genéricos ficam no stream de gestão/diagnóstico; ações de ordem
   // possuem writer EXECUTION dedicado e não dependem deste registro.
   LUMPRO_WritePositionManagement("EVENT",evento,0,0.0,0.0,0,"OBSERVED",d);
  }

// Versao que devolve o resultado da escrita, usada no teste de arranque.
bool CsvEventRow2(string evento,string detalhe)
  {
   long antes=gCsvRows;
   CsvEventRow(evento,detalhe,0.0,0.0,"");
   return (gCsvRows>antes);
  }

//+------------------------------------------------------------------+
//| baskets.csv - 1 linha por cesto fechado                           |
//| Guarda o CONTEXTO DA ENTRADA junto do resultado: e' o arquivo     |
//| que permite responder "que tipo de setup vira perda grande".      |
//+------------------------------------------------------------------+
void CsvBasketRow(string reason,double realized,long durationSec,int prevPositions)
  {
   if(!InpEnableCsvTelemetry) return;
   LUMPRO_WriteBasketSummary(reason,realized,durationSec,prevPositions);
  }

//+------------------------------------------------------------------+
//| LUMERA PRO - JANELAS DE MERCADO EM GMT                                 |
//|                                                                   |
//| O horario do servidor nao serve de referencia: muda com o DST da  |
//| corretora. GMT e' fixo. O offset e' medido a cada chamada, entao  |
//| a virada de horario de verao nao quebra o filtro.                 |
//+------------------------------------------------------------------+
int ServerGmtOffsetMinutes()
  {
   datetime srv=TimeTradeServer();datetime gmt=TimeGMT();
   if(srv<=0 || gmt<=0) return 0;
   return (int)MathRound((double)((long)srv-(long)gmt)/60.0);
  }

bool IsMarketWindowAllowed(string &reason)
  {
   reason="";
   bool useFilter=(gContract.active?gContract.useMarketWindowFilter:InpUseMarketWindowFilter);
   string windows=(gContract.active?gContract.blackoutWindowsGMT:InpBlackoutWindowsGMT);
   if(!useFilter) return true;
   if(StringLen(windows)<=0) return true;

   datetime srv=TimeTradeServer();
   if(srv<=0) srv=TimeCurrent();
   if(srv<=0) return true;

   // minuto do dia em GMT
   int gmtMin=0;
     {
      MqlDateTime d;
      TimeToStruct(srv,d);
      gmtMin=d.hour*60+d.min-ServerGmtOffsetMinutes();
      gmtMin=((gmtMin%1440)+1440)%1440;
     }

   string parts[];
   int n=StringSplit(windows,',',parts);
   for(int i=0;i<n;i++)
     {
      string w=parts[i];
      StringTrimLeft(w); StringTrimRight(w);
      if(StringLen(w)<11) continue;               // "HH:MM-HH:MM"

      int a=(int)StringToInteger(StringSubstr(w,0,2))*60+(int)StringToInteger(StringSubstr(w,3,2));
      int b=(int)StringToInteger(StringSubstr(w,6,2))*60+(int)StringToInteger(StringSubstr(w,9,2));

      bool inside=(a<=b ? (gmtMin>=a && gmtMin<b)      // janela normal
                        : (gmtMin>=a || gmtMin<b));    // cruza a meia-noite
      if(inside)
        {
         reason="JANELA_GMT_"+StringSubstr(w,0,5)+"_"+StringSubstr(w,6,5);
         return false;
        }
     }
   return true;
  }

//+------------------------------------------------------------------+
//| LUMERA PRO - LIMPAR CACHE (botao do painel)                            |
//|                                                                   |
//| Zera tudo que o EA guarda para nao recalcular a cada tick:        |
//| calendario de noticias, resultado do dia, buffers de indicador,   |
//| estado do cesto e os objetos do painel. Nao mexe em posicao       |
//| aberta nem em trava de risco.                                     |
//+------------------------------------------------------------------+
void ClearCaches()
  {
   if(gCacheMaintenanceRequested) return;
   gCacheMaintenanceRequested=true; gCacheMaintenanceStage=1;
   LUMPRO_MarkUIDirty(UI_DIRTY_STATUS|UI_DIRTY_BUTTONS);
  }

//+------------------------------------------------------------------+
//| LUMERA PRO - EXPORTAR CSV                                              |
//|                                                                   |
//| Destino: <pasta de dados do terminal>\MQL5\Files\LUMPRO\         |
//| No MetaTrader: Arquivo > Abrir Pasta de Dados > MQL5 > Files >LUMPRO |
//| Exporta os DEALS reais do historico - nada reconstruido de        |
//| memoria, para o arquivo bater com o extrato da corretora.         |
//+------------------------------------------------------------------+
bool ExportDealsCsv(string &outPath,int &rows)
  {
   outPath=""; rows=0;

   int days=InpExportDays; if(days<1) days=1;
   datetime to=TimeCurrent();
   datetime from=DayStart(to)-(days-1)*86400;

   if(!HistorySelect(from,to))
     {
      LogEvent("CSV_EXPORT_FAILED","Motivo=HISTORY_SELECT_FALHOU | De="+
               TimeToString(from,TIME_DATE)+" Ate="+TimeToString(to,TIME_DATE));
      return false;
     }

   string d=TimeToString(to,TIME_DATE);
   StringReplace(d,".","-");
   string fld=CsvSanitize(InpCsvFolder); if(fld=="") fld="LUMERA_PRO";
   FolderCreate(fld);

   string base=StringFormat("%s\\LUMERA_PRO_DEALS_EXPORT_%s_%s_%I64u",
                            fld,d,CsvSanitize(_Symbol),InpMagicNumber);
   string fname="";
   for(int part=1;part<=999;part++)
     {
      string candidate=base+StringFormat("_PART%03d.csv",part);
      if(!FileIsExist(candidate)) { fname=candidate; break; }
     }
   if(fname=="")
     {
      LogEvent("CSV_EXPORT_FAILED","Motivo=NO_FREE_PART | ExistingFilesPreserved=true");
      return false;
     }

   ResetLastError();
   int h=FileOpen(fname,FILE_WRITE|FILE_CSV|FILE_ANSI,';');
   if(h==INVALID_HANDLE)
     {
      int err=GetLastError();
      LogEvent("CSV_EXPORT_FAILED",
               "Arquivo="+fname+
               " | Erro="+IntegerToString(err)+" ("+CsvErrText(err)+")"+
               " | Pasta="+TerminalInfoString(TERMINAL_DATA_PATH)+"\\MQL5\\Files");
      return false;
     }

   FileWrite(h,"SchemaVersion","ProductName","ProductVersion","BuildID","ReleaseState","RunID","ConfigHash","AccountHash",
               "data_hora_servidor","ticket","position_id","tipo","entrada",
               "volume","preco","comissao","swap","lucro","liquido","motivo","comentario");

   int total=HistoryDealsTotal();
   for(int i=0;i<total;i++)
     {
      ulong t=HistoryDealGetTicket(i);
      if(t==0) continue;
      if(HistoryDealGetString(t,DEAL_SYMBOL)!=_Symbol) continue;
      if((ulong)HistoryDealGetInteger(t,DEAL_MAGIC)!=InpMagicNumber) continue;

      ENUM_DEAL_TYPE dt=(ENUM_DEAL_TYPE)HistoryDealGetInteger(t,DEAL_TYPE);
      if(dt!=DEAL_TYPE_BUY && dt!=DEAL_TYPE_SELL) continue;

      double prof=HistoryDealGetDouble(t,DEAL_PROFIT);
      double swap=HistoryDealGetDouble(t,DEAL_SWAP);
      double comm=HistoryDealGetDouble(t,DEAL_COMMISSION);

      FileWrite(h,
         LUMPRO_SCHEMA_VERSION,LUMPRO_PRODUCT_NAME,LUMPRO_PRODUCT_VERSION,LUMPRO_BUILD_ID,LUMPRO_RELEASE_STATE,
         gRunID,gCurrentConfigHash,gAccountHash,
         TimeToString((datetime)HistoryDealGetInteger(t,DEAL_TIME),TIME_DATE|TIME_MINUTES|TIME_SECONDS),
         StringFormat("%I64u",t),
         StringFormat("%I64d",HistoryDealGetInteger(t,DEAL_POSITION_ID)),
         (dt==DEAL_TYPE_BUY?"BUY":"SELL"),
         EnumToString((ENUM_DEAL_ENTRY)HistoryDealGetInteger(t,DEAL_ENTRY)),
         DoubleToString(HistoryDealGetDouble(t,DEAL_VOLUME),2),
         DoubleToString(HistoryDealGetDouble(t,DEAL_PRICE),_Digits),
         DoubleToString(comm,2),
         DoubleToString(swap,2),
         DoubleToString(prof,2),
         DoubleToString(prof+swap+comm,2),
         EnumToString((ENUM_DEAL_REASON)HistoryDealGetInteger(t,DEAL_REASON)),
         HistoryDealGetString(t,DEAL_COMMENT));
      rows++;
     }

   FileFlush(h);
   FileClose(h);
   outPath=TerminalInfoString(TERMINAL_DATA_PATH)+"\\MQL5\\Files\\"+fname;
   LogEvent("CSV_EXPORTED","Linhas="+IntegerToString(rows)+" | Dias="+IntegerToString(days)+
            " | Arquivo="+outPath+" | AppendOnlyPart=true");
   return true;
  }

void LUMPRO_QueueCsvExport()
  {
   if(gCsvExportJobPending || gCsvExportJobActive) return;
   gCsvExportJobPending=true;
   gCsvBtnFeedback=(gBasket.active?"CSV AGUARDANDO...":"EXPORTANDO...");
   gCsvBtnUntil=0;
   LUMPRO_MarkUIDirty(UI_DIRTY_BUTTONS);
  }

void LUMPRO_ServiceCsvExport()
  {
   if(!gCsvExportJobPending && !gCsvExportJobActive) return;
   if(gBasket.active || gExecutionPending || gExitPending) { gCsvBtnFeedback="CSV AGUARDANDO..."; return; }
   ulong sliceStart=GetMicrosecondCount();
   if(!gCsvExportJobActive)
     {
      LogEvent("CSV_EXPORT_QUEUED","Mode=STAGED | Scheduler=OnTimer");
      CsvBarRow("EXPORT_MANUAL","staged scheduler");
      CsvEventRow("EXPORT_MANUAL","staged scheduler",0.0,0.0,"");
      int days=InpExportDays; if(days<1) days=1;
      gCsvExportTo=TimeCurrent(); gCsvExportFrom=DayStart(gCsvExportTo)-(days-1)*86400;
      if(!HistorySelect(gCsvExportFrom,gCsvExportTo))
        { gCsvLastError=GetLastError(); gCsvBtnFeedback="CSV ERRO"; gCsvBtnUntil=TimeCurrent()+8; gCsvExportJobPending=false; LogEvent("CSV_EXPORT_FAILED","Motivo=HISTORY_SELECT_FALHOU | Staged=true"); return; }
      string d=TimeToString(gCsvExportTo,TIME_DATE); StringReplace(d,".","-");
      string fld=CsvSanitize(InpCsvFolder); if(fld=="") fld="LUMERA_PRO"; FolderCreate(fld);
      string base=StringFormat("%s\\LUMERA_PRO_DEALS_EXPORT_%s_%s_%I64u",fld,d,CsvSanitize(_Symbol),InpMagicNumber);
      string fname="";
      for(int part=1;part<=999;part++) { string candidate=base+StringFormat("_PART%03d.csv",part); if(!FileIsExist(candidate)) { fname=candidate; break; } }
      if(fname=="") { gCsvBtnFeedback="CSV ERRO"; gCsvBtnUntil=TimeCurrent()+8; gCsvExportJobPending=false; LogEvent("CSV_EXPORT_FAILED","Motivo=NO_FREE_PART | Staged=true"); return; }
      ResetLastError(); gCsvExportHandle=FileOpen(fname,FILE_WRITE|FILE_CSV|FILE_ANSI,';');
      if(gCsvExportHandle==INVALID_HANDLE) { gCsvLastError=GetLastError(); gCsvBtnFeedback="CSV ERRO"; gCsvBtnUntil=TimeCurrent()+8; gCsvExportJobPending=false; LogEvent("CSV_EXPORT_FAILED","Arquivo="+fname+" | Erro="+IntegerToString(gCsvLastError)+" | Staged=true"); return; }
      FileWrite(gCsvExportHandle,"SchemaVersion","ProductName","ProductVersion","BuildID","ReleaseState","RunID","ConfigHash","AccountHash",
                "data_hora_servidor","ticket","position_id","tipo","entrada","volume","preco","comissao","swap","lucro","liquido","motivo","comentario");
      gCsvExportPath=fname; gCsvExportTotal=HistoryDealsTotal(); gCsvExportIndex=0; gCsvExportRows=0; gCsvExportStartUs=GetMicrosecondCount();
      gCsvExportJobActive=true; gCsvExportJobPending=false; gCsvBtnFeedback="EXPORTANDO...";
     }
   if(!HistorySelect(gCsvExportFrom,gCsvExportTo))
     { if(gCsvExportHandle!=INVALID_HANDLE){FileClose(gCsvExportHandle);gCsvExportHandle=INVALID_HANDLE;} gCsvLastError=GetLastError(); gCsvBtnFeedback="CSV ERRO"; gCsvBtnUntil=TimeCurrent()+8; gCsvExportJobActive=false; LogEvent("CSV_EXPORT_FAILED","Motivo=HISTORY_RESELECT_FALHOU | Staged=true"); return; }
   int total=HistoryDealsTotal(); if(total<gCsvExportTotal) gCsvExportTotal=total;
   int processed=0;
   while(gCsvExportIndex<gCsvExportTotal && processed<100 && (GetMicrosecondCount()-sliceStart)<5000)
     {
      ulong t=HistoryDealGetTicket(gCsvExportIndex++); processed++; if(t==0) continue;
      if(HistoryDealGetString(t,DEAL_SYMBOL)!=_Symbol) continue; if((ulong)HistoryDealGetInteger(t,DEAL_MAGIC)!=InpMagicNumber) continue;
      ENUM_DEAL_TYPE dt=(ENUM_DEAL_TYPE)HistoryDealGetInteger(t,DEAL_TYPE); if(dt!=DEAL_TYPE_BUY && dt!=DEAL_TYPE_SELL) continue;
      double prof=HistoryDealGetDouble(t,DEAL_PROFIT),swap=HistoryDealGetDouble(t,DEAL_SWAP),comm=HistoryDealGetDouble(t,DEAL_COMMISSION);
      FileWrite(gCsvExportHandle,LUMPRO_SCHEMA_VERSION,LUMPRO_PRODUCT_NAME,LUMPRO_PRODUCT_VERSION,LUMPRO_BUILD_ID,LUMPRO_RELEASE_STATE,gRunID,gCurrentConfigHash,gAccountHash,
         TimeToString((datetime)HistoryDealGetInteger(t,DEAL_TIME),TIME_DATE|TIME_MINUTES|TIME_SECONDS),StringFormat("%I64u",t),StringFormat("%I64d",HistoryDealGetInteger(t,DEAL_POSITION_ID)),
         (dt==DEAL_TYPE_BUY?"BUY":"SELL"),EnumToString((ENUM_DEAL_ENTRY)HistoryDealGetInteger(t,DEAL_ENTRY)),DoubleToString(HistoryDealGetDouble(t,DEAL_VOLUME),2),
         DoubleToString(HistoryDealGetDouble(t,DEAL_PRICE),_Digits),DoubleToString(comm,2),DoubleToString(swap,2),DoubleToString(prof,2),DoubleToString(prof+swap+comm,2),
         EnumToString((ENUM_DEAL_REASON)HistoryDealGetInteger(t,DEAL_REASON)),HistoryDealGetString(t,DEAL_COMMENT)); gCsvExportRows++;
     }
   FileFlush(gCsvExportHandle);
   LUMPRO_WritePerformanceMetric("CSV_JOB_SLICE_US",GetMicrosecondCount()-sliceStart,"Index="+IntegerToString(gCsvExportIndex)+"/"+IntegerToString(gCsvExportTotal));
   if(gCsvExportIndex>=gCsvExportTotal)
     {
      FileClose(gCsvExportHandle); gCsvExportHandle=INVALID_HANDLE; gCsvExportJobActive=false;
      gCsvBtnFeedback="CSV OK "+IntegerToString(gCsvExportRows); gCsvBtnUntil=TimeCurrent()+8;
      Print("LUMERA PRO | CSV EXPORTADO | ",gCsvExportRows," linhas | ",gCsvExportPath);
      Alert("LUMERA PRO: CSV exportado\n",gCsvExportRows," linhas\n",gCsvExportPath);
      LUMPRO_WritePerformanceMetric("CSV_JOB_US",GetMicrosecondCount()-gCsvExportStartUs,"Rows="+IntegerToString(gCsvExportRows));
      LogEvent("CSV_EXPORT_COMPLETE","Rows="+IntegerToString(gCsvExportRows)+" | Path="+gCsvExportPath+" | Staged=true"); LUMPRO_MarkUIDirty(UI_DIRTY_BUTTONS);
     }
  }


//+------------------------------------------------------------------+
//| LUMERA PRO - A PERNA NOVA CABE DENTRO DO STOP?                         |
//|                                                                   |
//| Achado nos logs de 27 e 28/08: as tres perdas do periodo tiveram  |
//| a MESMA assinatura - o EA abriu a ultima perna com 56%, 61% e 88% |
//| do stop ja consumido, e o cesto morreu 160s, 21s e 4s depois.     |
//| Em 28/08 03:23 o volume dobrou (0.31 -> 0.63) faltando $18 para   |
//| o stop de $150: essa perna nunca teve espaco para recuperar nada, |
//| so cortou pela metade a distancia que faltava para morrer.        |
//|                                                                   |
//| A conta: com o volume JA somado a perna nova, quantos pontos o    |
//| preco ainda pode andar contra antes do stop? Se for menos que um  |
//| grid, a perna nao consegue nem chegar ao proximo nivel - ela nao  |
//| e' recuperacao, e' aceleracao de perda.                           |
//+------------------------------------------------------------------+
bool HasStopRoomForNextLeg(double atr,double newVolume,double &pointsToStop,double &gridPoints)
  {
   pointsToStop=0.0; gridPoints=0.0;
   if(!gBasket.active || gBasketMixedDirection || newVolume<=0.0) return false;
   double point=SymbolInfoDouble(_Symbol,SYMBOL_POINT); double tickValue=SymbolInfoDouble(_Symbol,SYMBOL_TRADE_TICK_VALUE); double tickSize=SymbolInfoDouble(_Symbol,SYMBOL_TRADE_TICK_SIZE);
   if(point<=0.0 || tickValue<=0.0 || tickSize<=0.0) return false;
   gridPoints=GetRecoveryDistancePrice(atr)/point; if(gridPoints<=0.0) return false;
   double minGrids=CfgMinStopRoomGrids(); if(minGrids<=0.0) minGrids=1.0;
   ENUM_BASKET_STOP_MODE sm=CfgBasketStopMode();
   if(sm==BASKET_STOP_POINTS_FROM_WORST)
     {
      double stopPts=(gContract.active?gContract.basketStopConfiguredValue:InpBasketStopPoints); if(stopPts<=0.0 || gBasket.worstEntry<=0.0) return false;
      double bid=SymbolInfoDouble(_Symbol,SYMBOL_BID),ask=SymbolInfoDouble(_Symbol,SYMBOL_ASK); if(bid<=0.0 || ask<=0.0) return false;
      double stop=(gBasket.direction==POSITION_TYPE_BUY?gBasket.worstEntry-stopPts*point:gBasket.worstEntry+stopPts*point);
      pointsToStop=(gBasket.direction==POSITION_TYPE_BUY?(bid-stop)/point:(stop-ask)/point);
      return (pointsToStop>=gridPoints*minGrids);
     }
   double stopMoney=EffectiveBasketRiskBudgetMoney(); if(stopMoney<=0.0) return false;
   double room=stopMoney-gBasket.basketFloatingLoss; if(room<=0.0) return false;
   double volAfter=gBasket.totalVolume+newVolume; double mppAfter=volAfter*tickValue*point/tickSize; if(mppAfter<=0.0) return false;
   pointsToStop=room/mppAfter; return (pointsToStop>=gridPoints*minGrids);
  }



//+------------------------------------------------------------------+
//| LUMERA PRO - CONVERSAO DINHEIRO <-> PONTOS                             |
//|                                                                   |
//| Depende do volume ABERTO. 100 pontos com 0.01 lote nao e' o mesmo |
//| risco que 100 pontos com 0.31 lote - e o cesto passa por ambos.   |
//+------------------------------------------------------------------+
double MoneyPerPoint()
  {
   if(gBasket.totalVolume<=0.0) return 0.0;
   double tickValue=SymbolInfoDouble(_Symbol,SYMBOL_TRADE_TICK_VALUE);
   double tickSize =SymbolInfoDouble(_Symbol,SYMBOL_TRADE_TICK_SIZE);
   double point    =SymbolInfoDouble(_Symbol,SYMBOL_POINT);
   if(tickValue<=0.0 || tickSize<=0.0 || point<=0.0) return 0.0;
   return gBasket.totalVolume*tickValue*point/tickSize;
  }

double MoneyToPoints(double money)
  {
   if(money<=0.0) return 0.0;
   double mpp=MoneyPerPoint();
   if(mpp<=0.0) return 0.0;
   return money/mpp;
  }


string LUMPRO_RecoveryRuntimeStateText(ENUM_RECOVERY_RUNTIME_STATE state)
  {
   switch(state)
     {
      case RECOVERY_WAITING_GRID:              return "WAITING_GRID";
      case RECOVERY_GRID_REACHED:              return "GRID_REACHED";
      case RECOVERY_CHECKING_GATES:            return "CHECKING_GATES";
      case RECOVERY_BLOCKED_SESSION:           return "BLOCKED_SESSION";
      case RECOVERY_BLOCKED_MARKET_WINDOW:     return "BLOCKED_MARKET_WINDOW";
      case RECOVERY_BLOCKED_NEWS:              return "BLOCKED_NEWS";
      case RECOVERY_BLOCKED_EXTERNAL_NEWS:     return "BLOCKED_EXTERNAL_NEWS";
      case RECOVERY_BLOCKED_SPREAD:            return "BLOCKED_SPREAD";
      case RECOVERY_BLOCKED_SHOCK:             return "BLOCKED_SHOCK";
      case RECOVERY_BLOCKED_THESIS:            return "BLOCKED_THESIS";
      case RECOVERY_BLOCKED_MARGIN:            return "BLOCKED_MARGIN";
      case RECOVERY_BLOCKED_EXPOSURE:          return "BLOCKED_EXPOSURE";
      case RECOVERY_BLOCKED_ORDER_COOLDOWN:    return "BLOCKED_ORDER_COOLDOWN";
      case RECOVERY_BLOCKED_EXECUTION_PENDING: return "BLOCKED_EXECUTION_PENDING";
      case RECOVERY_BLOCKED_OTHER:             return "BLOCKED_OTHER";
      case RECOVERY_APPROVED_FOR_PREFLIGHT:    return "APPROVED_FOR_PREFLIGHT";
      case RECOVERY_PREFLIGHT_APPROVED:        return "PREFLIGHT_APPROVED";
      case RECOVERY_ORDER_REQUESTED:           return "ORDER_REQUESTED";
      case RECOVERY_AWAITING_CONFIRMATION:     return "AWAITING_CONFIRMATION";
      case RECOVERY_CONFIRMED:                 return "CONFIRMED";
      case RECOVERY_ORDER_REJECTED:            return "ORDER_REJECTED";
     }
   return "UNKNOWN";
  }

ENUM_RECOVERY_RUNTIME_STATE LUMPRO_RecoveryStateForReason(string reason)
  {
   string r=reason; StringToUpper(r);
   if(StringFind(r,"SESSION")>=0) return RECOVERY_BLOCKED_SESSION;
   if(StringFind(r,"MARKET_WINDOW")>=0) return RECOVERY_BLOCKED_MARKET_WINDOW;
   if(StringFind(r,"EXTERNAL")>=0) return RECOVERY_BLOCKED_EXTERNAL_NEWS;
   if(StringFind(r,"NEWS")>=0) return RECOVERY_BLOCKED_NEWS;
   if(StringFind(r,"SPREAD")>=0) return RECOVERY_BLOCKED_SPREAD;
   if(StringFind(r,"SHOCK")>=0) return RECOVERY_BLOCKED_SHOCK;
   if(StringFind(r,"THESIS")>=0) return RECOVERY_BLOCKED_THESIS;
   if(StringFind(r,"MARGIN")>=0 || StringFind(r,"NO_MONEY")>=0) return RECOVERY_BLOCKED_MARGIN;
   if(StringFind(r,"EXPOSURE")>=0 || StringFind(r,"MAX_BASKET_VOLUME")>=0 ||
      StringFind(r,"RISK_CAP")>=0 || StringFind(r,"STOP_ROOM")>=0) return RECOVERY_BLOCKED_EXPOSURE;
   if(StringFind(r,"COOLDOWN")>=0) return RECOVERY_BLOCKED_ORDER_COOLDOWN;
   if(StringFind(r,"EXECUTION")>=0 || StringFind(r,"AWAITING")>=0 || StringFind(r,"POSTCONDITION")>=0)
      return RECOVERY_BLOCKED_EXECUTION_PENDING;
   return RECOVERY_BLOCKED_OTHER;
  }

void LUMPRO_SetRecoveryRuntimeState(ENUM_RECOVERY_RUNTIME_STATE state,string reason,bool writeTelemetry,string telemetryEvent)
  {
   bool changed=(gRecoveryRuntimeState!=state || gRecoveryRuntimeReason!=reason);
   gRecoveryRuntimeState=state;
   gRecoveryRuntimeReason=reason;
   if(gBasket.active)
     {
      gRecoveryRuntimeLevel=gBasket.recoveryLevel+1;
      double base=(gBasket.lastExecutedLot>0.0?gBasket.lastExecutedLot:InpInitialLot);
      gRecoveryRuntimeVolume=NormalizeVolume(base*CfgMultiplier());
     }
   else
     {
      gRecoveryRuntimeLevel=0;
      gRecoveryRuntimeVolume=0.0;
     }
   if(changed) gRecoveryRuntimeChangedAt=TimeCurrent();
   if(writeTelemetry && telemetryEvent!="")
     {
      double atr=(ArraySize(gATR)>1?gATR[1]:gSnap.atr);
      double dist=(atr>0.0?GetRecoveryDistancePrice(atr):0.0);
      LUMPRO_WriteRecoveryDecision(telemetryEvent,reason,"STATE="+LUMPRO_RecoveryRuntimeStateText(state),
                                   gRecoveryRuntimeLevel,gRecoveryRuntimeVolume,dist);
      gRecoveryRuntimeLastTelemetry=TimeCurrent();
     }
  }

void LUMPRO_ResetRecoveryRuntimeState(string reason)
  {
   gRecoveryRuntimeState=RECOVERY_WAITING_GRID;
   gRecoveryRuntimeReason=reason;
   gRecoveryRuntimeLevel=(gBasket.active?gBasket.recoveryLevel+1:0);
   gRecoveryRuntimeVolume=0.0;
   gRecoveryRuntimeChangedAt=TimeCurrent();
   gRecoveryRuntimeLastTelemetry=0;
   gRecoveryOrderSendCalled=false;
   gRecoveryTradeRetcode=0;
   gRecoveryArmed=false;
   gRecoveryArmedTime=0;
   gRecoveryArmedPrice=0.0;
   gRecoveryDecisionReferenceWorstEntry=0.0;
   gRecoveryDecisionGridDistancePrice=0.0;
   gRecoveryDecisionGridDistancePoints=0.0;
   gRecoveryDecisionGridThresholdPrice=0.0;
   gRecoveryDecisionGridTriggerPrice=0.0;
   gRecoveryDecisionGridTriggerTime=0;
   gRecoveryDecisionDirection=0;
   gRecoveryDecisionNextVolume=0.0;
   gRecoveryDecisionPreflightPrice=0.0;
   gRecoveryDecisionFinalRevalidationPrice=0.0;
   gRecoveryDecisionRequestedPrice=0.0;
   gRecoveryDecisionFillPrice=0.0;
   gRecoveryDecisionSlippagePoints=0.0;
   gRecoveryDecisionSlippageMoney=0.0;
   gRecoveryDecisionID="";
  }

bool CanOpenNewBasket(const SignalContext &sig,string &reason)
  {
   reason="";
   if(LUMPRO_PersistenceBlocksTrading()) { reason="BASKET_STATE_MISMATCH"; return false; }
   if(gExecutionPending) { reason="EXECUTION_POSTCONDITION_PENDING"; return false; }
   if(gBasket.active) { reason="BASKET_ALREADY_OPEN"; return false; }
   if(gContract.active || gBasketReconciliationPending) { reason="BASKET_RECONCILIATION_PENDING"; return false; }
   if(gDailyTargetLock) { reason="DAILY_TARGET_LOCK"; return false; }
   if(DailyLossAuthorityActive() && gDailyRiskLock) { reason="DAILY_RISK_LOCK"; return false; }
   if(gUserEntryPause) { reason="PAUSA_MANUAL"; return false; }
   string telemetryReason="";
   if(!LUMPRO_TelemetryTradeAllowed(telemetryReason)) { reason=telemetryReason; return false; }
   if(IsAwaitingOrderConfirmation(reason)) return false;
   if(!IsSessionWindowAllowed(reason)) return false;
   if(!IsMarketWindowAllowed(reason)) return false;
   if(IsEmergencyCooldownActive()) { reason="POST_EMERGENCY_COOLDOWN"; return false; }

   // RC11-S1: autoridade de News para NOVO basket e independente da autoridade de Recovery.
   if(CfgNewsBlocksNewBasket())
     {
      string nn="",nc=""; datetime nt=0;
      ENUM_NEWS_STATE ns=GetNewsState(nn,nc,nt);
      if(ns!=NEWS_CLEAR)
        {
         reason=(ns==NEWS_UNAVAILABLE?"NEWS_UNAVAILABLE":"NEWS_BLOCK");
         LogEvent(ns==NEWS_UNAVAILABLE?"NEWS_UNAVAILABLE":"NEWS_BLOCK",
                  "Scope=NEW_BASKET | Currency="+nc+" | Event="+nn+" | Time="+TimeToString(nt,TIME_DATE|TIME_MINUTES));
         return false;
        }
      string extReason="";
      if(!LUMPRO_ExternalNewsAllowsDirection(sig.direction,extReason))
        {
         reason=extReason;
         LogEvent("EXTERNAL_NEWS_BLOCK","Scope=NEW_BASKET | Direction="+(sig.direction>0?"BUY":"SELL")+
                  " | State="+LUMPRO_ExternalNewsStateText(gExternalNews.state)+" | Reason="+extReason);
         return false;
        }
     }

   double sp=0.0,spPct=0.0;
   if(!IsSpreadAllowed(sig.atr,sp,spPct))
     { reason="SPREAD_BLOCK"; LogEvent("SPREAD_BLOCK","SpreadPoints="+DoubleToString(sp,1)+" | SpreadATRPercent="+DoubleToString(spPct,2)); return false; }
   if(gLastOrderFailureTime>0 && (TimeCurrent()-gLastOrderFailureTime)<InpOrderFailureCooldownSeconds)
     { reason="ORDER_FAILURE_COOLDOWN"; if(gLastOrderFailurePrimaryReason!="") gLastPrimaryBlockReason=gLastOrderFailurePrimaryReason; return false; }
   return true;
  }



//+------------------------------------------------------------------+
//| CanAttemptRecovery                                                |
//| CORRECAO A2: removidos os parametros buyFlow/sellFlow que eram    |
//| auto-atribuidos e nunca usados no modo GRID_IMMEDIATE.            |
//+------------------------------------------------------------------+
bool CanAttemptRecovery(int direction,double atr,string &reason)
  {
   reason="";
   if(!gBasket.active){reason="NO_BASKET";return false;}
   if(!gContract.active || gPersistenceState!=PERSIST_OK){reason="BASKET_STATE_MISMATCH";return false;}
   if(gBasketMixedDirection){reason="BASKET_INCONSISTENT_MIXED_DIRECTION";return false;}
   if(gExecutionPending || IsAwaitingOrderConfirmation(reason))
     { if(reason=="")reason="EXECUTION_POSTCONDITION_PENDING"; return false; }
   if(gBasket.recoveryLevel>=CfgMaxRecoveryLevels()){reason="MAX_RECOVERY_LEVEL";return false;}
   if(DailyLossAuthorityActive() && gDailyRiskLock){reason="DAILY_RISK_LOCK";return false;}
   string telemetryReason="";
   if(!LUMPRO_TelemetryTradeAllowed(telemetryReason)){reason=telemetryReason;return false;}
   if(gContract.thesisState==RECOVERY_THESIS_INVALIDATED){reason="RECOVERY_BLOCKED_THESIS";return false;}
   if(gCatastrophicProtectionFailed && CfgCatastrophicRequired()){reason="CATASTROPHIC_PROTECTION_FAILED";return false;}

   // Distancia cria elegibilidade. Nao implica Order Request.
   double dist=GetRecoveryDistancePrice(atr);
   if(dist<=0.0){reason="INVALID_RECOVERY_DISTANCE";return false;}
   double ask=SymbolInfoDouble(_Symbol,SYMBOL_ASK),bid=SymbolInfoDouble(_Symbol,SYMBOL_BID);
   if(ask<=0.0||bid<=0.0){reason="INVALID_PRICES";return false;}
   bool reached=(direction>0?ask<=gBasket.worstEntry-dist:bid>=gBasket.worstEntry+dist);
   if(!reached){reason="GRID_NOT_REACHED";return false;}

   // Gates de seguranca: admission authority apenas.
   string sr="";
   if(!IsSessionWindowAllowed(sr)){reason="RECOVERY_BLOCKED_SESSION_"+sr;return false;}
   if(!IsMarketWindowAllowed(sr)){reason="RECOVERY_BLOCKED_MARKET_WINDOW_"+sr;return false;}

   // RC11-S1: News pode bloquear L0 sem bloquear Recovery de basket existente.
   if(CfgNewsBlocksRecovery())
     {
      string nn="",nc=""; datetime nt=0;
      ENUM_NEWS_STATE ns=GetNewsState(nn,nc,nt);
      if(ns==NEWS_UNAVAILABLE){reason="RECOVERY_BLOCKED_NEWS_UNAVAILABLE";return false;}
      if(ns==NEWS_BLOCKED){reason="RECOVERY_BLOCKED_NEWS";return false;}
      string extReason="";
      if(!LUMPRO_ExternalNewsAllowsDirection(direction,extReason))
        { reason="RECOVERY_BLOCKED_"+extReason; return false; }
     }

   double sp=0.0,spPct=0.0;
   if(!IsSpreadAllowed(atr,sp,spPct)){reason="RECOVERY_BLOCKED_SPREAD";return false;}
   if(IsRecoveryShockBlocked(atr,reason))return false;
   if(gLastOrderFailureTime>0 && TimeCurrent()-gLastOrderFailureTime<InpOrderFailureCooldownSeconds)
     { reason="ORDER_FAILURE_COOLDOWN"; if(gLastOrderFailurePrimaryReason!="")gLastPrimaryBlockReason=gLastOrderFailurePrimaryReason; return false; }

   double baseLot=(gBasket.lastExecutedLot>0.0?gBasket.lastExecutedLot:InpInitialLot);
   double nextVol=NormalizeVolume(baseLot*CfgMultiplier());
   double pl=0.0,pm=0.0,pml=0.0;
   if(!ProjectedRiskHardGate(direction,nextVol,(direction>0?ask:bid),atr,reason,pl,pm,pml))return false;
   return true;
  }





//+------------------------------------------------------------------+
//| Volume                                                            |
//| CORRECAO B2: trunca para baixo (nunca envia mais do que o         |
//| calculado) e deriva os digitos do step real do simbolo.           |
//+------------------------------------------------------------------+
double NormalizeVolume(double lot)
  {
   double minLot=SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_MIN);
   double maxLot=SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_MAX);
   double step  =SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_STEP);
   if(step<=0.0) step=(minLot>0.0 ? minLot : 0.01);

   // tolerancia de 1e-8 para nao perder um step por erro de ponto flutuante
   lot=MathFloor(lot/step+1e-8)*step;
   if(lot<minLot) lot=minLot;
   if(maxLot>0.0 && lot>maxLot) lot=maxLot;

   int digits=0;
   double s=step;
   while(digits<8 && MathAbs(s-MathRound(s))>1e-9) { s*=10.0; digits++; }
   return NormalizeDouble(lot,digits);
  }

double ProjectedWorstCaseVolume()
  {
   // Soma geometrica: L0 * (m^(n+1) - 1) / (m - 1), n = niveis de recovery.
   int n=InpMaxRecoveryLevels;
   if(InpMultiplier<=1.0) return InpInitialLot*(double)(n+1);
   return InpInitialLot*(MathPow(InpMultiplier,(double)(n+1))-1.0)/(InpMultiplier-1.0);
  }

ENUM_ORDER_TYPE_FILLING GetFillingMode()
  {
   long filling=SymbolInfoInteger(_Symbol,SYMBOL_FILLING_MODE);
   if((filling & SYMBOL_FILLING_FOK)==SYMBOL_FILLING_FOK) return ORDER_FILLING_FOK;
   if((filling & SYMBOL_FILLING_IOC)==SYMBOL_FILLING_IOC) return ORDER_FILLING_IOC;
   return ORDER_FILLING_RETURN;
  }

void LUMPRO_ResetMarginDiagnostics()
  {
   gLastOrderCheckBool=false; gLastOrderCheckRetcode=0; gLastOrderCheckComment=""; gLastOrderCheckClientError=0;
   gLastLocalProjectedMargin=0.0; gLastLocalProjectedMarginLevel=0.0; gLastEffectiveMinMarginLevelPct=CfgMinMarginLevelPct();
   gLastMarginThresholdSource="CFG_MIN_MARGIN_LEVEL";
   gLastBrokerCheckBalance=0.0; gLastBrokerCheckEquity=0.0; gLastBrokerCheckProfit=0.0;
   gLastBrokerCheckMargin=0.0; gLastBrokerCheckFreeMargin=0.0; gLastBrokerCheckMarginLevel=0.0; gLastOrderCheckInternalReason="";
  }

string LUMPRO_OrderCheckReason(const bool call_ok,const MqlTradeCheckResult &chk,const int client_error)
  {
   if(chk.retcode==TRADE_RETCODE_NO_MONEY) return "ORDERCHECK_NO_MONEY";
   if(chk.retcode!=0 && chk.retcode!=TRADE_RETCODE_DONE && chk.retcode!=TRADE_RETCODE_DONE_PARTIAL && chk.retcode!=TRADE_RETCODE_PLACED)
      return "ORDERCHECK_REJECT_"+IntegerToString((int)chk.retcode);
   if(!call_ok) return "ORDERCHECK_CALL_FAILED_"+IntegerToString(client_error);
   return "ORDERCHECK_OK";
  }

void LUMPRO_PerfAccumulate(const string event_name,const ulong elapsed_us)
  {
   PerfAggregate st; ZeroMemory(st);
   bool matched=true;
   if(event_name=="PANEL_RENDER") st=gPerfPanel;
   else if(event_name=="TIMER") st=gPerfTimer;
   else if(event_name=="NEWS_SCHEDULER") st=gPerfNewsScheduler;
   else if(event_name=="NEWS_REQUEST") st=gPerfNewsRequest;
   else matched=false;
   if(!matched) return;

   st.count++;
   st.totalUs+=elapsed_us;
   if(elapsed_us>st.maxUs) st.maxUs=elapsed_us;

   if(event_name=="PANEL_RENDER") gPerfPanel=st;
   else if(event_name=="TIMER") gPerfTimer=st;
   else if(event_name=="NEWS_SCHEDULER") gPerfNewsScheduler=st;
   else if(event_name=="NEWS_REQUEST") gPerfNewsRequest=st;
  }

ulong LUMPRO_PerfThresholdUs(const string event_name)
  {
   if(event_name=="UI_CLICK_ACK_US") return 10000;
   if(event_name=="UI_TOGGLE_FASTPATH_US") return 150000;
   if(event_name=="UI_POST_TOGGLE_VALIDATE_US") return 50000;
   if(event_name=="CSV_JOB_SLICE_US") return 10000;
   if(event_name=="CSV_JOB_US") return 5000000;
   if(event_name=="CACHE_JOB_SLICE_US") return 50000;
   if(event_name=="PAUSE") return 10000;
   if(event_name=="ATUALIZAR_DADOS") return 10000;
   if(event_name=="PANEL_RENDER" || event_name=="PANEL_RENDER_US") return 10000;
   if(event_name=="TIMER") return 20000;
   if(event_name=="NEWS_SCHEDULER") return 20000;
   if(event_name=="NEWS_REQUEST") return 1500000;
   if(event_name=="MAINTENANCE") return 50000;
   if(event_name=="MINIMIZE" || event_name=="MAXIMIZE") return 100000;
   return 50000;
  }

void LUMPRO_WritePerformanceMetric(const string event_name,const ulong elapsed_us,const string detail)
  {
   LUMPRO_PerfAccumulate(event_name,elapsed_us);
   if(InpPerformanceMode==PERF_OFF) return;

   bool userCommand=(event_name=="PAUSE" || event_name=="ATUALIZAR_DADOS" || event_name=="MINIMIZE" || event_name=="MAXIMIZE" ||
                     event_name=="UI_CLICK_ACK_US" || event_name=="UI_TOGGLE_FASTPATH_US" || event_name=="UI_POST_TOGGLE_VALIDATE_US" ||
                     event_name=="CSV_JOB_US" || event_name=="CSV_JOB_SLICE_US" || event_name=="CACHE_JOB_SLICE_US");
   string up=detail; StringToUpper(up);
   bool nonZeroMt5=(StringFind(up,"MT5LASTERROR=")>=0 && StringFind(up,"MT5LASTERROR=0")<0);
   bool errorLike=(StringFind(up,"ERROR")>=0 || StringFind(up,"TIMEOUT")>=0 ||
                   StringFind(up,"HTTP=429")>=0 || nonZeroMt5);
   bool slow=(elapsed_us>LUMPRO_PerfThresholdUs(event_name));

   if(InpPerformanceMode==PERF_ALERTS && !userCommand && !errorLike && !slow)
      return;

   string header="Event;ElapsedUs;Detail";
   string line=LUMPRO_CsvEscape(event_name)+";"+StringFormat("%I64u",elapsed_us)+";"+LUMPRO_CsvEscape(detail);
   LUMPRO_TelemetryWriteRaw("PERFORMANCE",header,line,false);
  }

string LUMPRO_PerfStatText(const PerfAggregate &st)
  {
   if(st.count==0) return "n=0";
   ulong avg=st.totalUs/st.count;
   return "n="+StringFormat("%I64u",st.count)+
          ",avg_us="+StringFormat("%I64u",avg)+
          ",max_us="+StringFormat("%I64u",st.maxUs);
  }

void LUMPRO_FlushPerformanceSummary(datetime nowUtc,bool force)
  {
   if(InpPerformanceMode==PERF_OFF) return;
   int every=(InpPerformanceSummarySeconds<10 ? 10 : InpPerformanceSummarySeconds);
   if(!force && gLastPerfSummaryUTC>0 && (nowUtc-gLastPerfSummaryUTC)<every) return;

   string header="Event;ElapsedUs;Detail";
   string detail="Panel{"+LUMPRO_PerfStatText(gPerfPanel)+"}"+
                 "|Timer{"+LUMPRO_PerfStatText(gPerfTimer)+"}"+
                 "|NewsScheduler{"+LUMPRO_PerfStatText(gPerfNewsScheduler)+"}"+
                 "|NewsRequest{"+LUMPRO_PerfStatText(gPerfNewsRequest)+"}";
   string line="PERF_SUMMARY;0;"+LUMPRO_CsvEscape(detail);
   LUMPRO_TelemetryWriteRaw("PERFORMANCE",header,line,false);

   ZeroMemory(gPerfPanel);
   ZeroMemory(gPerfTimer);
   ZeroMemory(gPerfNewsScheduler);
   ZeroMemory(gPerfNewsRequest);
   gLastPerfSummaryUTC=nowUtc;
  }

bool PreflightOrder(ENUM_ORDER_TYPE type,double volume,double price,string &reason,double &projectedMarginLevel)
  {
   reason=""; projectedMarginLevel=0.0; LUMPRO_ResetMarginDiagnostics();
   if(!TerminalInfoInteger(TERMINAL_TRADE_ALLOWED)) { reason="TERMINAL_TRADE_DISABLED"; return false; }
   if(!MQLInfoInteger(MQL_TRADE_ALLOWED))           { reason="MQL_TRADE_DISABLED";      return false; }

   volume=NormalizeVolume(volume);
   double minLot=SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_MIN),maxLot=SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_MAX);
   if(volume<minLot || (maxLot>0.0 && volume>maxLot)) { reason="INVALID_VOLUME"; return false; }
   double capVol=(gBasket.active?CfgMaxBasketVolume():InpMaxBasketVolume);
   if(capVol>0.0 && gBasket.totalVolume+volume>capVol) { reason="MAX_BASKET_VOLUME"; return false; }

   double marginNew=0.0;
   if(!OrderCalcMargin(type,_Symbol,volume,price,marginNew)) { reason="ORDER_CALC_MARGIN_FAILED"; return false; }
   double equity=AccountInfoDouble(ACCOUNT_EQUITY),margin=AccountInfoDouble(ACCOUNT_MARGIN),freeMargin=AccountInfoDouble(ACCOUNT_MARGIN_FREE),projectedMargin=margin+marginNew;
   gIncrementalMargin=marginNew; gProjectedFreeMargin=freeMargin-marginNew;
   projectedMarginLevel=(projectedMargin>0.0 ? (equity/projectedMargin)*100.0 : DBL_MAX);
   gLastLocalProjectedMargin=projectedMargin;
   gLastLocalProjectedMarginLevel=projectedMarginLevel;
   gLastEffectiveMinMarginLevelPct=CfgMinMarginLevelPct();
   if(gProjectedFreeMargin<0.0)
     { reason="PROJECTED_FREE_MARGIN_NEGATIVE"; gLastOrderCheckInternalReason=reason; LogEvent("MARGIN_GATE_LOCAL_BLOCK",StringFormat("CurrentMargin=%.2f | IncrementalMargin=%.2f | CurrentFreeMargin=%.2f | ProjectedFreeMargin=%.2f | OrderCheck=NOT_RUN | OrderSend=NOT_RUN",margin,marginNew,freeMargin,gProjectedFreeMargin)); return false; }
   if(gLastEffectiveMinMarginLevelPct>0.0 && projectedMarginLevel<gLastEffectiveMinMarginLevelPct)
     {
      reason="PROJECTED_MARGIN_LEVEL_LOW"; gLastOrderCheckInternalReason=reason;
      LogEvent("MARGIN_GATE_LOCAL_BLOCK",StringFormat("LocalProjectedMargin=%.2f | LocalProjectedMarginLevel=%.2f | EffectiveMinMarginLevelPct=%.2f | MarginThresholdSource=%s | OrderCheck=NOT_RUN | OrderSend=NOT_RUN",
               projectedMargin,projectedMarginLevel,gLastEffectiveMinMarginLevelPct,gLastMarginThresholdSource));
      return false;
     }
   if(gLastEffectiveMinMarginLevelPct>0.0 && projectedMarginLevel<gLastEffectiveMinMarginLevelPct)
     { reason="MARGIN_GATE_INVARIANT_VIOLATION"; LogEvent(reason,"Gate=PASS_IMPOSSIBLE"); return false; }

   MqlTradeRequest req; MqlTradeCheckResult chk; ZeroMemory(req); ZeroMemory(chk);
   req.action=TRADE_ACTION_DEAL; req.magic=InpMagicNumber; req.symbol=_Symbol; req.volume=volume; req.type=type;
   req.price=price; req.deviation=(gContract.active?gContract.deviationPoints:InpDeviationPoints);
   req.type_filling=(gContract.active?gContract.fillingMode:gFillingMode);
   req.type_time=ORDER_TIME_GTC;
   ResetLastError();
   bool orderCheckLocal=OrderCheck(req,chk); int clientError=GetLastError();
   gLastOrderCheckBool=orderCheckLocal; gLastOrderCheckRetcode=chk.retcode; gLastOrderCheckComment=chk.comment; gLastOrderCheckClientError=clientError;
   gLastBrokerCheckBalance=chk.balance; gLastBrokerCheckEquity=chk.equity; gLastBrokerCheckProfit=chk.profit;
   gLastBrokerCheckMargin=chk.margin; gLastBrokerCheckFreeMargin=chk.margin_free; gLastBrokerCheckMarginLevel=chk.margin_level;

   string classified=LUMPRO_OrderCheckReason(orderCheckLocal,chk,clientError); gLastOrderCheckInternalReason=classified;
   if(classified!="ORDERCHECK_OK")
     {
      reason=classified;
      LogEvent("ORDER_CHECK_REJECT",StringFormat("PrimaryReason=%s | BrokerRetcode=%u | BrokerCheckComment=%s | ClientLastError=%d | LocalProjectedMargin=%.2f | LocalProjectedMarginLevel=%.2f | EffectiveMinMarginLevelPct=%.2f | BrokerCheckBalance=%.2f | BrokerCheckEquity=%.2f | BrokerCheckProfit=%.2f | BrokerCheckMargin=%.2f | BrokerCheckFreeMargin=%.2f | BrokerCheckMarginLevel=%.2f",
               reason,chk.retcode,chk.comment,clientError,gLastLocalProjectedMargin,gLastLocalProjectedMarginLevel,gLastEffectiveMinMarginLevelPct,
               chk.balance,chk.equity,chk.profit,chk.margin,chk.margin_free,chk.margin_level));
      return false;
     }

   if(InpVerboseLogs)
      LogEvent("ORDER_PREFLIGHT_OK",StringFormat("CheckRetcode=%u | BrokerCheckComment=%s | ClientLastError=%d | Volume=%.2f | LocalProjectedMargin=%.2f | LocalProjectedMarginLevel=%.2f | EffectiveMinMarginLevelPct=%.2f | BrokerCheckMargin=%.2f | BrokerCheckFreeMargin=%.2f | BrokerCheckMarginLevel=%.2f",
               chk.retcode,chk.comment,clientError,volume,gLastLocalProjectedMargin,gLastLocalProjectedMarginLevel,gLastEffectiveMinMarginLevelPct,
               chk.margin,chk.margin_free,chk.margin_level));
   return true;
  }

bool TradeRetcodeSuccess(uint retcode)
  { return (retcode==TRADE_RETCODE_DONE || retcode==TRADE_RETCODE_DONE_PARTIAL || retcode==TRADE_RETCODE_PLACED); }

bool SendInitialOrder(const SignalContext &sig)
  {
   double volume=NormalizeVolume(InpInitialLot);
   double ask=SymbolInfoDouble(_Symbol,SYMBOL_ASK),bid=SymbolInfoDouble(_Symbol,SYMBOL_BID),point=SymbolInfoDouble(_Symbol,SYMBOL_POINT);
   if(point<=0.0 || ask<=0.0 || bid<=0.0) return false;

   gCurrentIntentID=LUMPRO_NewId("INT",gIntentCounter);
   string requestId="REQ_"+gCurrentIntentID;
   ENUM_ORDER_TYPE type=(sig.direction>0?ORDER_TYPE_BUY:ORDER_TYPE_SELL);
   double price=(sig.direction>0?ask:bid),tp=0.0,sl=0.0;
   ENUM_PROFIT_MANAGEMENT_MODE entryProfitMode=InpProfitManagementMode;

   // Apenas TAKE_PROFIT instala TP broker-side na entrada.
   // TRAILING e TARGET+TRAILING precisam manter o upside aberto.
   if(entryProfitMode==PROFIT_TAKE_PROFIT && InpInitialTPPoints>0)
      tp=NormalizeDouble(price+(sig.direction>0?1.0:-1.0)*CfgInitialTPPoints()*point,_Digits);

   if(tp>0.0 && !AdjustProtectionPrices(sig.direction,sl,tp))
     {
      LogEvent("INITIAL_ORDER_FAILED","IntentID="+gCurrentIntentID+" | Reason=INVALID_TP_VS_STOPS_LEVEL");
      LUMPRO_WriteExecution(requestId,gCurrentIntentID,"INITIAL_ENTRY",volume,price,sl,tp,
                            false,0,"NOT_RUN",false,0,"INVALID_TP",
                            0.0,0.0,0,0,0.0,0.0,"PRECHECK_REJECTED");
      return false;
     }

   string reason=""; double pml=0.0;
   if(!PreflightOrder(type,volume,price,reason,pml))
     {
      gLastOrderFailureTime=TimeCurrent();
      gLastOrderFailurePrimaryReason=reason;
      gLastPrimaryBlockReason=reason;
      LogEvent("INITIAL_ORDER_FAILED","IntentID="+gCurrentIntentID+" | Reason="+reason+" | Volume="+DoubleToString(volume,2)+" | ProjectedMarginLevel="+DoubleToString(pml,2));
      LUMPRO_WriteExecution(requestId,gCurrentIntentID,"INITIAL_ENTRY",volume,price,sl,tp,
                            gLastOrderCheckBool,gLastOrderCheckRetcode,gLastOrderCheckComment,
                            false,0,reason,0.0,0.0,0,0,0.0,0.0,"PREFLIGHT_REJECTED");
      return false;
     }

   int before=gBasket.positions;
   bool sent=false;
   ResetLastError();
   if(sig.direction>0)
      sent=trade.Buy(volume,_Symbol,ask,0.0,tp,"LUMERA PRO Initial Buy");
   else
      sent=trade.Sell(volume,_Symbol,bid,0.0,tp,"LUMERA PRO Initial Sell");

   uint rc=trade.ResultRetcode();
   ulong deal=trade.ResultDeal();
   ulong order=trade.ResultOrder();
   double execPrice=trade.ResultPrice();
   double execVolume=trade.ResultVolume();
   double slippagePts=(point>0.0 && execPrice>0.0 ? MathAbs(execPrice-price)/point : 0.0);
   double tickValue=SymbolInfoDouble(_Symbol,SYMBOL_TRADE_TICK_VALUE);
   double tickSize=SymbolInfoDouble(_Symbol,SYMBOL_TRADE_TICK_SIZE);
   double slippageMoney=(tickValue>0.0 && tickSize>0.0 && execPrice>0.0 ?
                         MathAbs(execPrice-price)/tickSize*tickValue*volume : 0.0);

   LogEvent("INITIAL_ORDER_REQUEST",
            "RequestID="+requestId+
            " | IntentID="+gCurrentIntentID+
            " | Direction="+(sig.direction>0?"BUY":"SELL")+
            " | Volume="+DoubleToString(volume,2)+
            " | RequestedPrice="+DoubleToString(price,_Digits)+
            " | Retcode="+IntegerToString((int)rc)+
            " | Deal="+StringFormat("%I64u",deal));

   if(!sent || !TradeRetcodeSuccess(rc))
     {
      gExecutionState=EXEC_FAILED;
      gLastOrderFailureTime=TimeCurrent();
      gLastOrderFailurePrimaryReason="TRADE_RETCODE_"+IntegerToString((int)rc);
      gLastPrimaryBlockReason=gLastOrderFailurePrimaryReason;
      LogEvent("INITIAL_ORDER_FAILED","IntentID="+gCurrentIntentID+" | Retcode="+IntegerToString((int)rc)+" | Comment="+trade.ResultRetcodeDescription());
      LUMPRO_WriteExecution(requestId,gCurrentIntentID,"INITIAL_ENTRY",volume,price,sl,tp,
                            gLastOrderCheckBool,gLastOrderCheckRetcode,gLastOrderCheckComment,
                            sent,rc,trade.ResultRetcodeDescription(),execPrice,0.0,deal,0,
                            slippagePts,slippageMoney,"SERVER_REJECTED");
      return false;
     }

   LUMPRO_WriteExecutionEx(requestId,gCurrentIntentID,"INITIAL_ENTRY",volume,price,sl,tp,
                           gLastOrderCheckBool,gLastOrderCheckRetcode,gLastOrderCheckComment,
                           sent,rc,trade.ResultRetcodeDescription(),execPrice,execVolume,deal,0,
                           slippagePts,slippageMoney,"SERVER_ACCEPTED_AWAITING_EXECUTION_EVIDENCE",
                           "ORDER_SENT","AWAITING_EXECUTION_EVIDENCE",
                           order,deal,execPrice,execVolume,0,0,0,0,0,0.0,
                           "IMMEDIATE_RESULT","PENDING",0,0,"");

   LUMPRO_ResetRecoveryRuntimeState("INITIAL_ENTRY_SENT");
   gExitReasonHint="";
   gLastKnownBasketTP=tp;
   gLastSignal=sig;
   gPendingIntentID=gCurrentIntentID;
   gPendingRequestID=requestId;
   gPendingRequestedPrice=price;
   gPendingRequestedSL=sl;
   gPendingRequestedTP=tp;
   gPendingTradeRetcode=rc;
   gPendingOrderCheckBool=gLastOrderCheckBool;
   gPendingOrderCheckRetcode=gLastOrderCheckRetcode;
   gPendingOrderCheckComment=gLastOrderCheckComment;
   MarkExecutionPending(true,sig.direction,before,volume,deal,order,execPrice,execVolume,sig);
   ResolvePendingExecution();

   CsvEventRow("INITIAL_ORDER_SENT",(sig.direction>0?"BUY":"SELL"),trade.ResultPrice(),volume,
               "intent="+gCurrentIntentID+
               " tp="+CsvNum(tp,_Digits)+
               " score="+CsvNum(sig.combinedScore,1)+
               " liq="+sig.liquidityType+
               " postcondition="+(gExecutionPending?"PENDING":"CONFIRMED"));
   return !gExecutionPending && gContract.active && gPersistenceState==PERSIST_OK;
  }


bool SendRecoveryOrder(int direction,double atr)
  {
   if(!gBasket.active || !gContract.active || gBasket.recoveryLevel>=CfgMaxRecoveryLevels())
      return false;

   double baseLot=(gBasket.lastExecutedLot>0.0?gBasket.lastExecutedLot:InpInitialLot);
   double volume=NormalizeVolume(baseLot*CfgMultiplier());
   double ask=SymbolInfoDouble(_Symbol,SYMBOL_ASK),bid=SymbolInfoDouble(_Symbol,SYMBOL_BID);
   double point=SymbolInfoDouble(_Symbol,SYMBOL_POINT);
   if(ask<=0.0 || bid<=0.0 || point<=0.0) return false;

   int requestedLevel=gBasket.recoveryLevel+1;
   gRecoveryRuntimeLevel=requestedLevel;
   gRecoveryRuntimeVolume=volume;
   gRecoveryOrderSendCalled=false;
   gRecoveryTradeRetcode=0;

   gCurrentIntentID=LUMPRO_NewId("INT",gIntentCounter);
   string requestId="REQ_"+gCurrentIntentID;
   ENUM_ORDER_TYPE type=(direction>0?ORDER_TYPE_BUY:ORDER_TYPE_SELL);
   double price=(direction>0?ask:bid);
   gRecoveryDecisionPreflightPrice=price;
   int before=gBasket.positions;
   double dist=(gRecoveryDecisionGridDistancePrice>0.0?gRecoveryDecisionGridDistancePrice:GetRecoveryDistancePrice(atr));

   LUMPRO_SetRecoveryRuntimeState(RECOVERY_APPROVED_FOR_PREFLIGHT,"PREFLIGHT_START",false,"");
   LUMPRO_WriteRecoveryDecision("RECOVERY_PREFLIGHT_START","","",requestedLevel,volume,dist);

   string reason="";
   double projectedLoss=0.0,projectedMargin=0.0,pml=0.0;
   if(!ProjectedRiskHardGate(direction,volume,price,atr,reason,projectedLoss,projectedMargin,pml))
     {
      gLastPrimaryBlockReason=reason;
      ENUM_RECOVERY_RUNTIME_STATE st=LUMPRO_RecoveryStateForReason(reason);
      LUMPRO_SetRecoveryRuntimeState(st,reason,false,"");
      LUMPRO_WriteRecoveryDecision("RECOVERY_PREFLIGHT_REJECT",reason,"OrderSendCalled=false",requestedLevel,volume,dist);
      LUMPRO_WriteExecution(requestId,gCurrentIntentID,"RECOVERY",volume,price,0.0,0.0,
                            false,0,"NOT_RUN",false,0,reason,
                            0.0,0.0,0,0,0.0,0.0,"RISK_PREFLIGHT_REJECTED");
      LogEvent("RECOVERY_PREFLIGHT_REJECT",
               "DecisionID="+gRecoveryDecisionID+" | IntentID="+gCurrentIntentID+
               " | Reason="+reason+" | Volume="+DoubleToString(volume,2)+
               " | ProjectedMarginLevel="+DoubleToString(pml,2));
      return false;
     }

   if(!PreflightOrder(type,volume,price,reason,pml))
     {
      gLastOrderFailureTime=TimeCurrent();
      gLastOrderFailurePrimaryReason=reason;
      gLastPrimaryBlockReason=reason;
      ENUM_RECOVERY_RUNTIME_STATE st=LUMPRO_RecoveryStateForReason(reason);
      LUMPRO_SetRecoveryRuntimeState(st,reason,false,"");
      LUMPRO_WriteRecoveryDecision("RECOVERY_PREFLIGHT_REJECT",reason,"OrderSendCalled=false",requestedLevel,volume,dist);
      LUMPRO_WriteExecution(requestId,gCurrentIntentID,"RECOVERY",volume,price,0.0,0.0,
                            gLastOrderCheckBool,gLastOrderCheckRetcode,gLastOrderCheckComment,
                            false,0,reason,0.0,0.0,0,0,0.0,0.0,"PREFLIGHT_REJECTED");
      LogEvent((StringFind(reason,"MARGIN")>=0 || StringFind(reason,"NO_MONEY")>=0)?"RECOVERY_BLOCKED_MARGIN":"RECOVERY_ORDER_FAILED",
               "DecisionID="+gRecoveryDecisionID+" | IntentID="+gCurrentIntentID+
               " | Reason="+reason+" | Volume="+DoubleToString(volume,2)+
               " | OrderSendCalled=false | ProjectedMarginLevel="+DoubleToString(pml,2));
      return false;
     }

   LUMPRO_SetRecoveryRuntimeState(RECOVERY_PREFLIGHT_APPROVED,"PREFLIGHT_OK",false,"");
   LUMPRO_WriteRecoveryDecision("RECOVERY_PREFLIGHT_PASS","","",requestedLevel,volume,dist);
   LogEvent("RECOVERY_PREFLIGHT_PASS",
            "DecisionID="+gRecoveryDecisionID+
            " | IntentID="+gCurrentIntentID+
            " | Level="+IntegerToString(requestedLevel)+
            " | Volume="+DoubleToString(volume,2)+
            " | ProjectedExposure="+DoubleToString(gBasket.totalVolume+volume,2)+
            " | ProjectedLoss="+DoubleToString(projectedLoss,2)+
            " | ProjectedMargin="+DoubleToString(projectedMargin,2)+
            " | ProjectedMarginLevel="+DoubleToString(pml,2));

   // RC11-S2 P0: TOCTOU guard. O Grid precisa continuar valido imediatamente
   // antes da chamada real ao wrapper de trade. Snapshot/threshold pertencem ao DecisionID.
   LUMPRO_WriteRecoveryDecision("RECOVERY_GRID_REVALIDATION_START","","OrderSendCalled=false",requestedLevel,volume,dist);
   LogEvent("RECOVERY_GRID_REVALIDATION_START",
            "DecisionID="+gRecoveryDecisionID+
            " | Threshold="+DoubleToString(gRecoveryDecisionGridThresholdPrice,_Digits)+
            " | PreflightPrice="+DoubleToString(gRecoveryDecisionPreflightPrice,_Digits));

   double freshAsk=SymbolInfoDouble(_Symbol,SYMBOL_ASK);
   double freshBid=SymbolInfoDouble(_Symbol,SYMBOL_BID);
   double finalRevalidationPrice=(direction>0?freshAsk:freshBid);
   gRecoveryDecisionFinalRevalidationPrice=finalRevalidationPrice;
   double threshold=gRecoveryDecisionGridThresholdPrice;
   if(threshold<=0.0)
      threshold=(direction>0 ? gBasket.worstEntry-dist : gBasket.worstEntry+dist);
   bool gridStillValid=(freshAsk>0.0 && freshBid>0.0 &&
                        (direction>0 ? freshAsk<=threshold : freshBid>=threshold));

   if(!gridStillValid)
     {
      gRecoveryOrderSendCalled=false;
      string detail="OrderSendCalled=false|Threshold="+DoubleToString(threshold,_Digits)+
                    "|FinalRevalidationPrice="+DoubleToString(finalRevalidationPrice,_Digits);
      LUMPRO_WriteRecoveryDecision("RECOVERY_GRID_LOST_BEFORE_SEND","GRID_NOT_REACHED",detail,requestedLevel,volume,dist);
      LogEvent("RECOVERY_GRID_LOST_BEFORE_SEND",
               "DecisionID="+gRecoveryDecisionID+
               " | Direction="+(direction>0?"BUY":"SELL")+
               " | Threshold="+DoubleToString(threshold,_Digits)+
               " | FinalRevalidationPrice="+DoubleToString(finalRevalidationPrice,_Digits)+
               " | OrderSendCalled=false");
      LUMPRO_WriteExecution(requestId,gCurrentIntentID,"RECOVERY",volume,finalRevalidationPrice,0.0,0.0,
                            gLastOrderCheckBool,gLastOrderCheckRetcode,gLastOrderCheckComment,
                            false,0,"GRID_LOST_BEFORE_SEND",0.0,0.0,0,0,0.0,0.0,"GRID_LOST_BEFORE_SEND");
      LUMPRO_ResetRecoveryRuntimeState("GRID_LOST_BEFORE_SEND");
      return false;
     }

   // A partir daqui nao executar logging/telemetria entre a ultima leitura valida
   // do Grid e a chamada real ao wrapper. Isso fecha a janela TOCTOU dentro do EA.
   ask=freshAsk; bid=freshBid; price=finalRevalidationPrice;
   gRecoveryDecisionRequestedPrice=price;
   bool sent=false;
   ResetLastError();
   if(direction>0)
      sent=trade.Buy(volume,_Symbol,price,0.0,0.0,"LUMERA PRO Recovery Buy");
   else
      sent=trade.Sell(volume,_Symbol,price,0.0,0.0,"LUMERA PRO Recovery Sell");

   gRecoveryOrderSendCalled=true;
   LUMPRO_WriteRecoveryDecision("RECOVERY_GRID_REVALIDATED","",
                                "OrderSendCalled=true|GridValidAtRequest=true",requestedLevel,volume,dist);
   LogEvent("RECOVERY_GRID_REVALIDATED",
            "DecisionID="+gRecoveryDecisionID+
            " | Threshold="+DoubleToString(threshold,_Digits)+
            " | RequestedPrice="+DoubleToString(price,_Digits)+
            " | GridDistanceAtRequestPoints="+DoubleToString((direction>0 ? (gRecoveryDecisionReferenceWorstEntry-price) : (price-gRecoveryDecisionReferenceWorstEntry))/point,1));
   LUMPRO_SetRecoveryRuntimeState(RECOVERY_ORDER_REQUESTED,"ORDER_REQUEST_CALLED",false,"");
   LUMPRO_WriteRecoveryDecision("RECOVERY_ORDER_REQUEST","","OrderSendCalled=true",requestedLevel,volume,dist);

   uint rc=trade.ResultRetcode();
   gRecoveryTradeRetcode=rc;
   ulong deal=trade.ResultDeal();
   ulong order=trade.ResultOrder();
   double execPrice=trade.ResultPrice();
   double execVolume=trade.ResultVolume();
   double slippagePts=(execPrice>0.0 ? MathAbs(execPrice-price)/point : 0.0);
   double tickValue=SymbolInfoDouble(_Symbol,SYMBOL_TRADE_TICK_VALUE);
   double tickSize=SymbolInfoDouble(_Symbol,SYMBOL_TRADE_TICK_SIZE);
   double slippageMoney=(tickValue>0.0 && tickSize>0.0 && execPrice>0.0 ?
                         MathAbs(execPrice-price)/tickSize*tickValue*volume : 0.0);
   gRecoveryDecisionFillPrice=execPrice;
   gRecoveryDecisionSlippagePoints=slippagePts;
   gRecoveryDecisionSlippageMoney=slippageMoney;

   LogEvent("RECOVERY_ORDER_REQUEST",
            "DecisionID="+gRecoveryDecisionID+
            " | RequestID="+requestId+
            " | IntentID="+gCurrentIntentID+
            " | Level="+IntegerToString(requestedLevel)+
            " | RequestedPrice="+DoubleToString(price,_Digits)+
            " | Volume="+DoubleToString(volume,2)+
            " | Retcode="+IntegerToString((int)rc)+
            " | Deal="+StringFormat("%I64u",deal));

   if(!sent || !TradeRetcodeSuccess(rc))
     {
      gExecutionState=EXEC_FAILED;
      gLastOrderFailureTime=TimeCurrent();
      gLastOrderFailurePrimaryReason="TRADE_RETCODE_"+IntegerToString((int)rc);
      gLastPrimaryBlockReason=gLastOrderFailurePrimaryReason;
      LUMPRO_SetRecoveryRuntimeState(RECOVERY_ORDER_REJECTED,gLastOrderFailurePrimaryReason,false,"");
      LUMPRO_WriteExecution(requestId,gCurrentIntentID,"RECOVERY",volume,price,0.0,0.0,
                            gLastOrderCheckBool,gLastOrderCheckRetcode,gLastOrderCheckComment,
                            sent,rc,trade.ResultRetcodeDescription(),execPrice,0.0,deal,0,
                            slippagePts,slippageMoney,"SERVER_REJECTED");
      LUMPRO_WriteRecoveryDecision("RECOVERY_ORDER_RESULT",gLastOrderFailurePrimaryReason,
                                   "SERVER_REJECTED",requestedLevel,volume,dist);
      LogEvent("RECOVERY_ORDER_FAILED","DecisionID="+gRecoveryDecisionID+" | IntentID="+gCurrentIntentID+
               " | Retcode="+IntegerToString((int)rc)+" | Comment="+trade.ResultRetcodeDescription()+
               " | Volume="+DoubleToString(volume,2));
      return false;
     }

   LUMPRO_SetRecoveryRuntimeState(RECOVERY_AWAITING_CONFIRMATION,"SERVER_ACCEPTED",false,"");
   LUMPRO_WriteRecoveryDecision("RECOVERY_ORDER_RESULT","","SERVER_ACCEPTED",requestedLevel,volume,dist);

   LUMPRO_WriteExecutionEx(requestId,gCurrentIntentID,"RECOVERY",volume,price,0.0,0.0,
                           gLastOrderCheckBool,gLastOrderCheckRetcode,gLastOrderCheckComment,
                           sent,rc,trade.ResultRetcodeDescription(),execPrice,execVolume,deal,0,
                           slippagePts,slippageMoney,"SERVER_ACCEPTED_AWAITING_EXECUTION_EVIDENCE",
                           "ORDER_SENT","AWAITING_EXECUTION_EVIDENCE",
                           order,deal,execPrice,execVolume,0,0,0,0,0,0.0,
                           "IMMEDIATE_RESULT","PENDING",0,0,"");

   LogEvent("RECOVERY_ORDER_SENT",
            "DecisionID="+gRecoveryDecisionID+
            " | IntentID="+gCurrentIntentID+
            " | Level="+IntegerToString(requestedLevel)+
            " | Volume="+DoubleToString(volume,2)+
            " | RequestedPrice="+DoubleToString(price,_Digits)+
            " | Retcode="+IntegerToString((int)rc)+
            " | Deal="+StringFormat("%I64u",deal));

   SignalContext dummy;
   ResetSignal(dummy);
   gPendingIntentID=gCurrentIntentID;
   gPendingRequestID=requestId;
   gPendingRequestedPrice=price;
   gPendingRequestedSL=0.0;
   gPendingRequestedTP=0.0;
   gPendingTradeRetcode=rc;
   gPendingOrderCheckBool=gLastOrderCheckBool;
   gPendingOrderCheckRetcode=gLastOrderCheckRetcode;
   gPendingOrderCheckComment=gLastOrderCheckComment;
   MarkExecutionPending(false,direction,before,volume,deal,order,execPrice,execVolume,dummy);
   // Mantem o mesmo episodio/DecisionID enquanto a corretora confirma a perna.
   // A elegibilidade so e resetada quando a perna for confirmada/avancar ou o grid expirar.
   ResolvePendingExecution();

   if(!gExecutionPending && gPersistenceState==PERSIST_OK)
     {
      RefreshBasketState();

      // A entrada de uma recovery muda a economia do ciclo. Qualquer floor/SL
      // calculado para a posicao unica deve ser rederivado para o basket.
      LUMPRO_ResetProfitProtectionForBasketTransition();
      gContract.singleTrailActive=false;
      gContract.basketTrailActive=false;
      gContract.profitTargetReached=gProfitTargetReached;
      gContract.targetReachedTime=gProfitTargetReachedTime;
      gContract.targetReachedNet=gProfitTargetReachedNet;
      gContract.peakNetMoney=gPeakNetMoney;
      gContract.moneyFloor=gMoneyFloor;
      gContract.maxTrailFloor=gMaxTrailFloor;
      gContract.moneyTrailActive=gMoneyTrailActive;
      gContract.lastCommittedMoneyPeak=gLastCommittedMoneyPeak;
      LogEvent("PROFIT_STATE_REBASED_SINGLE_TO_BASKET",
               "Reason=RECOVERY_CONFIRMED | NewVolume="+DoubleToString(gBasket.totalVolume,2)+
               " | AvgPrice="+DoubleToString(gBasket.averagePrice,_Digits));
      UpdateBasketTP();
      PersistBasketState("POST_RECOVERY_PROFIT_REBASE");
     }

   CsvEventRow("RECOVERY_ORDER_SENT",(direction>0?"BUY":"SELL"),trade.ResultPrice(),volume,
               "decision="+gRecoveryDecisionID+
               " intent="+gCurrentIntentID+
               " nivel_intent="+IntegerToString(requestedLevel)+
               " base="+CsvNum(baseLot,2)+
               " postcondition="+(gExecutionPending?"PENDING":"CONFIRMED"));
   return !gExecutionPending && gPersistenceState==PERSIST_OK;
  }


//+------------------------------------------------------------------+
//| LUMERA PRO - DISTANCIA DO GRID, COM PISO E TETO                        |
//|                                                                   |
//| Motivo da mudanca (logs 27-28/08): com grid fixo de 200 pontos e  |
//| ATR M1 de ~175, cada 1,15 vela dispara um nivel. Um movimento de  |
//| US$ 8-10 numa direcao so - que o ouro faz varias vezes ao dia -   |
//| percorria 5-6 niveis e levava a perda de -3 para -141.            |
//|                                                                   |
//| Refazendo os 85 cestos reais do periodo com o deslocamento de     |
//| preco que de fato ocorreu:                                        |
//|   grid 200 -> MAE medio 11.66 | pior 159.14 | 1 estouro de stop   |
//|   grid 400 -> MAE medio  4.19 | pior  35.02 | 0 estouros          |
//| O cesto que perdeu -155.36 teria parado em 3 pernas e MAE 35.     |
//+------------------------------------------------------------------+
double GetRecoveryDistancePrice(double atr)
  {
   double point=SymbolInfoDouble(_Symbol,SYMBOL_POINT);
   if(point<=0.0) return 0.0;

   // RC11-S1: FIXED significa FIXED. GridMin/GridMax nao possuem autoridade aqui.
   if(CfgGridMode()==RECOVERY_GRID_FIXED)
     {
      int configured=CfgGridDistancePoints();
      if(configured<=0) return 0.0;
      return (double)configured*point;
     }

   // Somente ATR pode ser clamped por GridMin/GridMax.
   if(atr<=0.0) return 0.0;
   double pts=(atr/point)*CfgGridATRMultiplier();
   if(CfgGridMinPoints()>0 && pts<CfgGridMinPoints()) pts=CfgGridMinPoints();
   if(CfgGridMaxPoints()>0 && pts>CfgGridMaxPoints()) pts=CfgGridMaxPoints();
   return pts*point;
  }



void ArmRecoveryIfDistanceReached(double atr)
  {
   if(!gBasket.active || gBasketMixedDirection || gPersistenceState!=PERSIST_OK || !gContract.active)
     {
      if(!gBasket.active) LUMPRO_ResetRecoveryRuntimeState("NO_ACTIVE_BASKET");
      return;
     }

   if(gBasket.recoveryLevel>=CfgMaxRecoveryLevels())
     {
      if(gRecoveryRuntimeState!=RECOVERY_WAITING_GRID)
         LUMPRO_ResetRecoveryRuntimeState("MAX_RECOVERY_LEVEL");
      return;
     }

   // Se a perna anterior foi confirmada, a proxima decisao precisa de novo ciclo/DecisionID.
   if(gRecoveryRuntimeState==RECOVERY_CONFIRMED && gRecoveryRuntimeLevel<=gBasket.recoveryLevel)
      LUMPRO_ResetRecoveryRuntimeState("LEVEL_ADVANCED");

   int direction=(gBasket.direction==POSITION_TYPE_BUY?1:-1);
   double dist=GetRecoveryDistancePrice(atr);
   double ask=SymbolInfoDouble(_Symbol,SYMBOL_ASK),bid=SymbolInfoDouble(_Symbol,SYMBOL_BID);
   if(dist<=0.0 || ask<=0.0 || bid<=0.0) return;

   double px=(direction>0?ask:bid);
   bool reached=(direction>0?ask<=gBasket.worstEntry-dist:bid>=gBasket.worstEntry+dist);

   // Depois de um request real, a decisao nao expira por oscilacao de preco enquanto
   // a corretora ainda esta produzindo evidencia de execucao.
   if(gRecoveryRuntimeState==RECOVERY_ORDER_REQUESTED || gRecoveryRuntimeState==RECOVERY_AWAITING_CONFIRMATION)
      return;

   // Grid deixou de estar satisfeito antes da liberacao: decisao expira sem ficar presa.
   if(!reached)
     {
      if(gRecoveryRuntimeState!=RECOVERY_WAITING_GRID || gRecoveryArmed || gRecoveryDecisionID!="")
        {
         if(gRecoveryDecisionID!="")
           {
            gCurrentDecisionID=gRecoveryDecisionID;
            LUMPRO_WriteRecoveryDecision("RECOVERY_GRID_LOST","GRID_NOT_REACHED","DecisionExpired=true",
                                         gBasket.recoveryLevel+1,gRecoveryRuntimeVolume,dist);
           }
         LUMPRO_ResetRecoveryRuntimeState("GRID_NOT_REACHED");
        }
      return;
     }

   int nextLevel=gBasket.recoveryLevel+1;
   double base=(gBasket.lastExecutedLot>0.0?gBasket.lastExecutedLot:InpInitialLot);
   double nextVolume=NormalizeVolume(base*CfgMultiplier());

   // Um DecisionID por episodio de grid atingido. Nao criar um novo a cada tick.
   if(gRecoveryDecisionID=="" || !gRecoveryArmed || gRecoveryRuntimeLevel!=nextLevel)
     {
      gRecoveryArmed=true;
      gRecoveryArmedTime=TimeCurrent();
      gRecoveryArmedPrice=px;
      gRecoveryDecisionID=LUMPRO_NewId("DEC",gDecisionCounter);
      gCurrentDecisionID=gRecoveryDecisionID;
      gRecoveryRuntimeLevel=nextLevel;
      gRecoveryRuntimeVolume=nextVolume;
      gRecoveryOrderSendCalled=false;
      gRecoveryTradeRetcode=0;
      gRecoveryDecisionReferenceWorstEntry=gBasket.worstEntry;
      gRecoveryDecisionGridDistancePrice=dist;
      double rpoint=SymbolInfoDouble(_Symbol,SYMBOL_POINT);
      gRecoveryDecisionGridDistancePoints=(rpoint>0.0?dist/rpoint:0.0);
      gRecoveryDecisionGridThresholdPrice=(direction>0 ? gRecoveryDecisionReferenceWorstEntry-dist : gRecoveryDecisionReferenceWorstEntry+dist);
      gRecoveryDecisionGridTriggerPrice=px;
      gRecoveryDecisionGridTriggerTime=TimeCurrent();
      gRecoveryDecisionDirection=direction;
      gRecoveryDecisionNextVolume=nextVolume;
      gRecoveryDecisionPreflightPrice=0.0;
      gRecoveryDecisionFinalRevalidationPrice=0.0;
      gRecoveryDecisionRequestedPrice=0.0;
      gRecoveryDecisionFillPrice=0.0;
      gRecoveryDecisionSlippagePoints=0.0;
      gRecoveryDecisionSlippageMoney=0.0;
      LUMPRO_ResetMarginDiagnostics();
      LUMPRO_SetRecoveryRuntimeState(RECOVERY_GRID_REACHED,"GRID_REACHED",false,"");
      LUMPRO_WriteRecoveryDecision("RECOVERY_GRID_REACHED","","DecisionStarted=true",nextLevel,nextVolume,dist);
      LogEvent("RECOVERY_GRID_REACHED",
               "DecisionID="+gRecoveryDecisionID+
               " | NextLevel="+IntegerToString(nextLevel)+
               " | ReferenceWorstEntry="+DoubleToString(gRecoveryDecisionReferenceWorstEntry,_Digits)+
               " | GridThresholdPrice="+DoubleToString(gRecoveryDecisionGridThresholdPrice,_Digits)+
               " | TriggerPrice="+DoubleToString(px,_Digits)+
               " | NextVolume="+DoubleToString(nextVolume,2)+
               " | GridPoints="+DoubleToString(gRecoveryDecisionGridDistancePoints,1));
     }

   gCurrentDecisionID=gRecoveryDecisionID;

   if(gRecoveryRuntimeState==RECOVERY_GRID_REACHED)
     {
      LUMPRO_SetRecoveryRuntimeState(RECOVERY_CHECKING_GATES,"CHECKING_GATES",false,"");
      LUMPRO_WriteRecoveryDecision("RECOVERY_GATE_CHECK","","",nextLevel,nextVolume,dist);
     }

   string reason="";
   if(!CanAttemptRecovery(direction,atr,reason))
     {
      if(reason=="GRID_NOT_REACHED")
        {
         LUMPRO_ResetRecoveryRuntimeState("GRID_NOT_REACHED");
         return;
        }

      string primary=(reason=="ORDER_FAILURE_COOLDOWN" && gLastOrderFailurePrimaryReason!=""?gLastOrderFailurePrimaryReason:reason);
      // Durante cooldown, preservar na UI o motivo-raiz da falha anterior (ex.: NO_MONEY).
      ENUM_RECOVERY_RUNTIME_STATE blockedState=LUMPRO_RecoveryStateForReason(primary);
      bool changed=(gRecoveryRuntimeState!=blockedState || gRecoveryRuntimeReason!=primary);
      bool heartbeat=(gRecoveryRuntimeLastTelemetry==0 || TimeCurrent()-gRecoveryRuntimeLastTelemetry>=10);
      string secondary=(changed?"BLOCK_STARTED":"BLOCK_HEARTBEAT");
      if(reason=="ORDER_FAILURE_COOLDOWN") secondary+="|ORDER_FAILURE_COOLDOWN";
      LUMPRO_SetRecoveryRuntimeState(blockedState,primary,false,"");

      if(changed || heartbeat)
        {
         gRecoveryRuntimeLastTelemetry=TimeCurrent();
         gLastRecoveryBlockLogTime=TimeCurrent();
         string pu=primary; StringToUpper(pu);
         static string countedDecision="";
         static bool countedNews=false,countedThesis=false,countedRisk=false;
         if(countedDecision!=gRecoveryDecisionID)
           { countedDecision=gRecoveryDecisionID; countedNews=false; countedThesis=false; countedRisk=false; }
         if(StringFind(pu,"NEWS")>=0)
           { if(!countedNews) { gBasketNewsBlocks++; countedNews=true; } }
         else if(StringFind(pu,"THESIS")>=0)
           { if(!countedThesis) { gBasketThesisBlocks++; countedThesis=true; } }
         else
           { if(!countedRisk) { gBasketRiskBlocks++; countedRisk=true; } }

         gLastPrimaryBlockReason=primary;
         LUMPRO_WriteRecoveryDecision("RECOVERY_GATE_BLOCKED",primary,secondary,nextLevel,nextVolume,dist);
         LogEvent("RECOVERY_GATE_BLOCKED",
                  "DecisionID="+gRecoveryDecisionID+
                  " | State="+LUMPRO_RecoveryRuntimeStateText(blockedState)+
                  " | PrimaryReason="+primary+
                  (secondary!=""?" | SecondaryReason="+secondary:"")+
                  " | NextLevel="+IntegerToString(nextLevel));
        }
      return;
     }

   LUMPRO_SetRecoveryRuntimeState(RECOVERY_APPROVED_FOR_PREFLIGHT,"GATES_APPROVED",false,"");
   LUMPRO_WriteRecoveryDecision("RECOVERY_GATES_APPROVED","","",nextLevel,nextVolume,dist);
   SendRecoveryOrder(direction,atr);
  }





//+------------------------------------------------------------------+
//| Gestao por tick                                                   |
//+------------------------------------------------------------------+
void ManageOpenBasketTick()
  {
   if(!gBasket.active || gExitPending) return;
   if(gContract.active)
     {
      if(gContract.profitTargetReached) gProfitTargetReached=true; // latch: jamais rebaixa no ciclo
      if(gProfitTargetReachedTime<=0) gProfitTargetReachedTime=gContract.targetReachedTime;
      if(gProfitTargetReachedNet==0.0) gProfitTargetReachedNet=gContract.targetReachedNet;
      gMaxTrailFloor=MathMax(gMaxTrailFloor,gContract.maxTrailFloor);
     }

   // 1) Position management / realidade corrente.
   RefreshBasketState(); if(!gBasket.active) return;
   LUMPRO_RegisterCurrentEconomicOwnership();
   LUMPRO_UpdateBasketEconomicLedger(false,"POSITION_MANAGEMENT");

   // Estado inconsistente: nenhuma nova exposicao nem exit ordinario. Emergency broker-side,
   // quando formalmente habilitada, e a unica protecao automatica admitida aqui.
   if(gBasketMixedDirection || LUMPRO_PersistenceBlocksTrading())
     {
      if(CfgCatastrophicRequired() && !gBasketMixedDirection) ApplyCatastrophicBrokerProtection("DEFENSIVE_ONLY");
      return;
     }

   UpdateBasketTP();

   // 2) Profit Protection: TARGET+TRAILING usa sempre o ledger economico,
   // independentemente da unidade antiga de trailing.
   ENUM_PROFIT_MANAGEMENT_MODE pm=(gContract.active?gContract.profitManagementMode:InpProfitManagementMode);
   if(pm!=PROFIT_TAKE_PROFIT)
     {
      if(pm==PROFIT_TARGET_TRAILING) DoTrueMoneyTrailing(LUMPRO_IsBasketLifecycle());
      else if(gBasket.positions==1) DoSinglePositionTrailing();
      else DoBasketPositionTrailing();
      RefreshBasketState(); if(!gBasket.active || gExitPending) return;
     }

   // 3) Emergency tem autoridade separada de ordinary Loss Management.
   EmergencyRiskCheck();
   RefreshBasketState(); if(!gBasket.active || gExitPending) return;

   // Ordinary Loss Management e subordinado ao toggle. DailyLoss sem autoridade
   // pode continuar medido, mas nao fecha posicao.
   ENUM_DAILY_LOSS_POLICY dailyPolicy=(gContract.active?gContract.dailyLossPolicy:InpDailyLossPolicy);
   if(DailyLossAuthorityActive() && gDailyRiskLock && dailyPolicy==DAILY_LOSS_FLATTEN_ACTIVE_BASKET)
     {
      CloseAllBasketPositions("DAILY_LOSS_EXPLICIT_FLATTEN_POLICY");
      RefreshBasketState(); if(!gBasket.active || gExitPending) return;
     }

   // Position/session protection existente, preservada.
   bool forceClose=(gContract.active?gContract.forceCloseBeforeSessionEnd:InpForceCloseBeforeSessionEnd);
   int forceMin=(gContract.active?gContract.forceCloseMinutesBefore:InpForceCloseMinutesBefore);
   if(forceClose && forceMin>0)
     {
      bool inSess=false; int fOpen=0,tClose=0;
      if(GetSessionBounds(inSess,fOpen,tClose) && inSess && tClose<=forceMin)
        {
         LogEvent("BASKET_SESSION_CLOSE","Reason=SESSION_END_IN_"+IntegerToString(tClose)+"MIN | Positions="+IntegerToString(gBasket.positions)+" | Volume="+DoubleToString(gBasket.totalVolume,2)+" | Floating="+DoubleToString(gBasket.basketProfit,2));
         CloseAllBasketPositions("SESSION_END_PROTECTION");
         RefreshBasketState(); if(!gBasket.active || gExitPending) return;
        }
     }

   // 4) Recovery Management. Admission authority apenas: nunca fecha o basket.
   double atr=(ArraySize(gATR)>1?gATR[1]:0.0);
   if(atr>0.0) ArmRecoveryIfDistanceReached(atr);
   RefreshBasketState(); if(!gBasket.active || gExitPending) return;

   if(gContract.active) PersistBasketState("TICK_STATE");
  }



//+------------------------------------------------------------------+
//| Protecoes de preco                                                |
//| CORRECAO B5: agora invalida precos impossiveis em vez de devolver |
//| true cegamente (evitava loop de "invalid stops").                 |
//+------------------------------------------------------------------+
bool AdjustProtectionPrices(int direction,double &sl,double &tp)
  {
   double point=SymbolInfoDouble(_Symbol,SYMBOL_POINT);
   double bid=SymbolInfoDouble(_Symbol,SYMBOL_BID);
   double ask=SymbolInfoDouble(_Symbol,SYMBOL_ASK);
   if(point<=0.0 || bid<=0.0 || ask<=0.0) return false;

   long stopsLevel =(long)SymbolInfoInteger(_Symbol,SYMBOL_TRADE_STOPS_LEVEL);
   long freezeLevel=(long)SymbolInfoInteger(_Symbol,SYMBOL_TRADE_FREEZE_LEVEL);
   long guardPoints=(long)MathMax((double)stopsLevel,(double)freezeLevel)+2;
   double guard=guardPoints*point;

   if(direction>0)
     {
      if(sl>0.0)
        {
         double maxSL=bid-guard;
         if(sl>maxSL) sl=maxSL;
         if(sl<=0.0) return false;
        }
      if(tp>0.0)
        {
         double minTP=ask+guard;
         if(tp<minTP) tp=minTP;
        }
     }
   else
     {
      if(sl>0.0)
        {
         double minSL=ask+guard;
         if(sl<minSL) sl=minSL;
        }
      if(tp>0.0)
        {
         double maxTP=bid-guard;
         if(tp>maxTP) tp=maxTP;
         if(tp<=0.0) return false;
        }
     }

   if(sl>0.0) sl=NormalizeDouble(sl,_Digits);
   if(tp>0.0) tp=NormalizeDouble(tp,_Digits);
   return true;
  }

//+------------------------------------------------------------------+
//| LUMERA PRO (D1) - trava de lucro minimo apos o trailing ativar.        |
//+------------------------------------------------------------------+
double ApplyMinLock(int direction,double desiredSL,double reference,double point,int lockPoints)
  {
   if(lockPoints<=0 || reference<=0.0 || point<=0.0) return desiredSL;
   double lock=(direction>0
                ? reference+lockPoints*point
                : reference-lockPoints*point);
   return (direction>0 ? MathMax(desiredSL,lock) : MathMin(desiredSL,lock));
  }

//+------------------------------------------------------------------+
//| CORRECAO B4 - modificacao com log de falha (antes: silenciosa)    |
//+------------------------------------------------------------------+
bool SafePositionModify(ulong ticket,double sl,double tp,string scope)
  {
   gCurrentIntentID=LUMPRO_NewId("INT",gIntentCounter);
   string requestId=LUMPRO_NewId("REQ",gIntentCounter);
   LogEvent("POSITION_MODIFY_REQUEST","Scope="+scope+" | Ticket="+StringFormat("%I64u",ticket)+" | SL="+DoubleToString(sl,_Digits)+" | TP="+DoubleToString(tp,_Digits));
   LUMPRO_WritePositionManagement("MODIFY_REQUEST",scope,ticket,sl,tp,0,"REQUESTED","");

   ResetLastError();
   bool local=trade.PositionModify(ticket,sl,tp);
   uint rc=trade.ResultRetcode();
   bool noChanges=(rc==10025); // TRADE_RETCODE_NO_CHANGES
   bool normalSuccess=(local && TradeRetcodeSuccess(rc));

   // RC11: NO_CHANGES e sucesso idempotente somente se a pos-condicao real ja estiver satisfeita.
   if(noChanges || normalSuccess)
     {
      if(!PositionSelectByTicket(ticket))
        {
         string detail="RequestedSL="+DoubleToString(sl,_Digits)+" | RequestedTP="+DoubleToString(tp,_Digits)+
                       " | ActualSL=UNAVAILABLE | ActualTP=UNAVAILABLE | Retcode="+IntegerToString((int)rc)+
                       " | RetcodeDescription="+trade.ResultRetcodeDescription()+" | RetryState=NONE | FallbackState=NONE";
         LUMPRO_WritePositionManagement("MODIFY_POSTCONDITION",scope,ticket,sl,tp,rc,"FAILED",detail);
         LUMPRO_WriteExecution(requestId,gCurrentIntentID,"POSITION_MODIFY",0.0,0.0,sl,tp,false,0,"",local,rc,trade.ResultRetcodeDescription(),0.0,0.0,trade.ResultDeal(),0,0.0,0.0,"POSTCONDITION_FAILED");
         LogEvent("POSITION_MODIFY_POSTCONDITION_FAILED","Scope="+scope+" | Ticket="+StringFormat("%I64u",ticket)+" | "+detail);
         return false;
        }

      double actualSL=PositionGetDouble(POSITION_SL),actualTP=PositionGetDouble(POSITION_TP);
      double point=SymbolInfoDouble(_Symbol,SYMBOL_POINT); if(point<=0.0) point=0.00000001;
      bool slOk=(sl<=0.0?actualSL<=point*0.5:MathAbs(actualSL-sl)<=point*1.5);
      bool tpOk=(tp<=0.0?actualTP<=point*0.5:MathAbs(actualTP-tp)<=point*1.5);
      string detail="RequestedSL="+DoubleToString(sl,_Digits)+" | RequestedTP="+DoubleToString(tp,_Digits)+
                    " | ActualSL="+DoubleToString(actualSL,_Digits)+" | ActualTP="+DoubleToString(actualTP,_Digits)+
                    " | Retcode="+IntegerToString((int)rc)+" | RetcodeDescription="+trade.ResultRetcodeDescription()+
                    " | RetryState=NONE | FallbackState=NONE";

      if(!slOk || !tpOk)
        {
         LUMPRO_WritePositionManagement("MODIFY_POSTCONDITION",scope,ticket,sl,tp,rc,"FAILED",detail);
         LUMPRO_WriteExecution(requestId,gCurrentIntentID,"POSITION_MODIFY",0.0,0.0,sl,tp,false,0,"",local,rc,trade.ResultRetcodeDescription(),0.0,0.0,trade.ResultDeal(),(long)PositionGetInteger(POSITION_IDENTIFIER),0.0,0.0,"POSTCONDITION_FAILED");
         LogEvent("POSITION_MODIFY_POSTCONDITION_FAILED","Scope="+scope+" | Ticket="+StringFormat("%I64u",ticket)+" | "+detail);
         return false;
        }

      long positionId=(long)PositionGetInteger(POSITION_IDENTIFIER);
      string status=(noChanges?"SUCCESS_IDEMPOTENT":"CONFIRMED");
      string eventName=(noChanges?"POSTCONDITION_ALREADY_SATISFIED":"MODIFY_CONFIRMED");
      LUMPRO_WritePositionManagement(eventName,scope,ticket,sl,tp,rc,status,detail);
      LUMPRO_WriteExecution(requestId,gCurrentIntentID,"POSITION_MODIFY",0.0,0.0,sl,tp,false,0,"",local,rc,trade.ResultRetcodeDescription(),0.0,0.0,trade.ResultDeal(),positionId,0.0,0.0,status);
      LogEvent(eventName,"Scope="+scope+" | Ticket="+StringFormat("%I64u",ticket)+" | "+detail);
      return true;
     }

   string detail="RequestedSL="+DoubleToString(sl,_Digits)+" | RequestedTP="+DoubleToString(tp,_Digits)+
                 " | ActualSL=UNVERIFIED | ActualTP=UNVERIFIED | Retcode="+IntegerToString((int)rc)+
                 " | RetcodeDescription="+trade.ResultRetcodeDescription()+" | RetryState=NONE | FallbackState=SOFTWARE_IF_APPLICABLE | LastError="+IntegerToString(GetLastError());
   LUMPRO_WritePositionManagement("MODIFY_RESULT",scope,ticket,sl,tp,rc,"FAILED",detail);
   LUMPRO_WriteExecution(requestId,gCurrentIntentID,"POSITION_MODIFY",0.0,0.0,sl,tp,false,0,"",local,rc,trade.ResultRetcodeDescription(),0.0,0.0,trade.ResultDeal(),0,0.0,0.0,"FAILED");
   if(rc!=10036 && (gLastTPFailLogTime==0 || TimeCurrent()-gLastTPFailLogTime>=10))
     {
      gLastTPFailLogTime=TimeCurrent();
      LogEvent("POSITION_MODIFY_FAILED","Scope="+scope+" | Ticket="+StringFormat("%I64u",ticket)+" | "+detail);
     }
   return false;
  }



void UpdateBasketTP()
  {
   if(!gBasket.active) return;
   ENUM_PROFIT_MANAGEMENT_MODE pm=(gContract.active?gContract.profitManagementMode:InpProfitManagementMode);
   if(pm==PROFIT_TAKE_PROFIT)
     { UpdateStaticBasketTP(); return; }
   // TRAILING e TARGET+TRAILING nao podem ter TP broker-side limitando o runner.
   for(int i=PositionsTotal()-1;i>=0;i--)
     {
      string sym=PositionGetSymbol(i); if(sym!=_Symbol) continue;
      if((ulong)PositionGetInteger(POSITION_MAGIC)!=InpMagicNumber) continue;
      long pid=(long)PositionGetInteger(POSITION_IDENTIFIER);
      if(gContract.active && !LUMPRO_IsEconomicOwnedPositionId(pid)) continue;
      ulong ticket=(ulong)PositionGetInteger(POSITION_TICKET);
      double sl=PositionGetDouble(POSITION_SL),tp=PositionGetDouble(POSITION_TP);
      if(tp>0.0) SafePositionModify(ticket,sl,0.0,"PROFIT_AUTHORITY_REMOVE_STATIC_TP");
     }
   gLastKnownBasketTP=0.0;
  }

//+------------------------------------------------------------------+
//| UpdateStaticBasketTP - alvo broker-side exclusivo do modo TAKE_PROFIT |
//+------------------------------------------------------------------+
void UpdateStaticBasketTP()
  {
   if(!gBasket.active || gBasketMixedDirection || gBasket.totalVolume<=0.0 || gBasket.averagePrice<=0.0) return;
   double point=SymbolInfoDouble(_Symbol,SYMBOL_POINT); if(point<=0.0)return; int tpPoints=(gBasket.positions==1?CfgInitialTPPoints():CfgBasketTPPoints()); if(tpPoints<=0)return;
   int direction=(gBasket.direction==POSITION_TYPE_BUY?1:-1); double target=(direction>0?gBasket.averagePrice+tpPoints*point:gBasket.averagePrice-tpPoints*point);
   for(int i=PositionsTotal()-1;i>=0;i--)
     { string sym=PositionGetSymbol(i); if(sym!=_Symbol)continue; if((ulong)PositionGetInteger(POSITION_MAGIC)!=InpMagicNumber)continue;
       long pid=(long)PositionGetInteger(POSITION_IDENTIFIER); if(gContract.active && !LUMPRO_IsEconomicOwnedPositionId(pid)) continue; ulong ticket=(ulong)PositionGetInteger(POSITION_TICKET);
       double currentTP=PositionGetDouble(POSITION_TP),currentSL=PositionGetDouble(POSITION_SL),newSL=currentSL;
       if(gBasket.positions>1 && currentSL!=0.0 && !gBasketDynamicTrailActive && !gContract.catastrophicConfirmed) newSL=0.0;
       // Catastrophic SL nunca pode ser apagado pelo TP estatico.
       if(gContract.active && gContract.catastrophicConfirmed && gContract.catastrophicStopPrice>0.0)
         { if(direction>0) newSL=(currentSL>0.0?MathMax(currentSL,gContract.catastrophicStopPrice):gContract.catastrophicStopPrice); else newSL=(currentSL>0.0?MathMin(currentSL,gContract.catastrophicStopPrice):gContract.catastrophicStopPrice); }
       double newTP=target,slForCheck=newSL; if(!AdjustProtectionPrices(direction,slForCheck,newTP))continue; newSL=slForCheck;
       bool need=(MathAbs(currentTP-newTP)>point || MathAbs(newSL-currentSL)>point*0.5); if(!need)continue;
       if(SafePositionModify(ticket,newSL,newTP,"STATIC_TP")) { gLastKnownBasketTP=newTP; if(InpVerboseLogs) LogEvent("BASKET_TP_UPDATED","Ticket="+StringFormat("%I64u",ticket)+" | TP="+DoubleToString(newTP,_Digits)+" | AvgPrice="+DoubleToString(gBasket.averagePrice,_Digits)); }
     }
  }



//+------------------------------------------------------------------+
//| Trailing da posicao unica                                         |
//+------------------------------------------------------------------+
void DoSinglePositionTrailing()
  {
   if(!gBasket.active || gBasket.positions!=1) return;
   ENUM_PROFIT_MANAGEMENT_MODE pm=(gContract.active?gContract.profitManagementMode:InpProfitManagementMode);
   if(CfgTrailUnit()==TRAIL_UNIT_MONEY || pm==PROFIT_TARGET_TRAILING) { DoTrueMoneyTrailing(false); return; }

   gBasketDynamicTrailActive=false;

   if(!(gContract.active?gContract.useDynamicTrailing:InpUseDynamicTrailing))
     {
      gSingleDynamicTrailActive=false;
      DoLegacySinglePositionTrailing();
      return;
     }

   double point=SymbolInfoDouble(_Symbol,SYMBOL_POINT);
   double bid=SymbolInfoDouble(_Symbol,SYMBOL_BID);
   double ask=SymbolInfoDouble(_Symbol,SYMBOL_ASK);
   if(point<=0.0 || bid<=0.0 || ask<=0.0) return;

   int direction=(gBasket.direction==POSITION_TYPE_BUY ? 1 : -1);
   double favorablePoints=(direction>0 ?
                           (bid-gBasket.averagePrice)/point :
                           (gBasket.averagePrice-ask)/point);

   // Modo POINTS preserva a logica historica. MONEY retornou acima e
   // e' governado exclusivamente por NetMoneyPnL/Peak/Floor.
   if(pm==PROFIT_TAKE_PROFIT) return;
   int targetPts=LUMPRO_ProfitTargetPoints(false);
   int actPts =(gContract.active?gContract.trailActivationPoints:InpTrailingActivationPoints);
   int distPts=(gContract.active?gContract.trailingPoints:InpTrailingPoints);
   if(pm==PROFIT_TARGET_TRAILING && !gProfitTargetReached && targetPts>0 && favorablePoints>=targetPts)
     {
      gProfitTargetReached=true;
      LogEvent("PROFIT_TARGET_REACHED",
               "Scope=SINGLE | Unit=POINTS | Target="+IntegerToString(targetPts)+
               " | FavorablePoints="+DoubleToString(favorablePoints,1));
      LogEvent("RUNNER_ACTIVATED",
               "Scope=SINGLE | Unit=POINTS | FavorablePoints="+DoubleToString(favorablePoints,1));
      if(gContract.active) PersistBasketState("RUNNER_ACTIVATED_POINTS_SINGLE");
     }
   int stepPts=(gContract.active?gContract.trailingStepPoints:InpTrailingStepPoints);
   int lockPts=(gContract.active?gContract.minLockPoints:InpMinLockPoints);

   if(!gSingleDynamicTrailActive)
     {
      if(favorablePoints<actPts) return;gSingleDynamicTrailActive=true;
      LogEvent("PROFIT_TRAIL_ACTIVATED",
               "Scope=SINGLE"+
               " | Unit="+(CfgTrailUnit()==TRAIL_UNIT_MONEY?"MONEY":"POINTS")+
               " | FavorablePoints="+DoubleToString(favorablePoints,1)+
               " | FloatingMoney="+DoubleToString(gBasket.basketProfit,2)+
               " | Activation="+IntegerToString(actPts)+
               " | TrailDistance="+IntegerToString(distPts)+
               " | MinLock="+IntegerToString(lockPts)+
               " | MoneyPerPoint="+DoubleToString(MoneyPerPoint(),4)+
               " | DistanciaEfetivaMoney="+DoubleToString(distPts*MoneyPerPoint(),2)+
               " | PassoEfetivoMoney="+DoubleToString(stepPts*MoneyPerPoint(),2)+
               " | ElasticTP="+(CfgUseElasticTP()?"true":"false"));
     }

   double desiredSL=(direction>0 ?
                     bid-distPts*point :
                     ask+distPts*point);

   // LUMERA PRO (D1): garante um lucro minimo travado apos a ativacao.
   desiredSL=ApplyMinLock(direction,desiredSL,gBasket.averagePrice,point,lockPts);

   for(int i=PositionsTotal()-1;i>=0;i--)
     {
      string sym=PositionGetSymbol(i);
      if(sym!=_Symbol) continue;
      if((ulong)PositionGetInteger(POSITION_MAGIC)!=InpMagicNumber) continue;

      ulong ticket=(ulong)PositionGetInteger(POSITION_TICKET);
      double currentSL=PositionGetDouble(POSITION_SL);
      double currentTP=PositionGetDouble(POSITION_TP);

      double newSL=desiredSL;
      double newTP=currentTP;

      if(CfgUseElasticTP())
         newTP=(direction>0 ?
                bid+CfgInitialTPPoints()*point :
                ask-CfgInitialTPPoints()*point);

      if(direction>0)
        {
         if(currentSL>0.0) newSL=MathMax(newSL,currentSL);
         if(currentTP>0.0 && CfgUseElasticTP()) newTP=MathMax(newTP,currentTP);
        }
      else
        {
         if(currentSL>0.0) newSL=MathMin(newSL,currentSL);
         if(currentTP>0.0 && CfgUseElasticTP()) newTP=MathMin(newTP,currentTP);
        }

      if(!AdjustProtectionPrices(direction,newSL,newTP)) continue;

      double step=stepPts*point;
      bool slStep=(direction>0 ?
                   (currentSL==0.0 || newSL>=currentSL+step) :
                   (currentSL==0.0 || newSL<=currentSL-step));
      bool tpStep=false;
      if(CfgUseElasticTP())
         tpStep=(direction>0 ?
                 (currentTP==0.0 || newTP>=currentTP+step) :
                 (currentTP==0.0 || newTP<=currentTP-step));

      if(!slStep && !tpStep) continue;

      if(SafePositionModify(ticket,newSL,newTP,"SINGLE_TRAIL"))
        {
         gLastKnownBasketTP=newTP;
         LogEvent("DYNAMIC_TRAILING_UPDATED",
                  "Scope=SINGLE"+
                  " | Ticket="+StringFormat("%I64u",ticket)+
                  " | SL="+DoubleToString(newSL,_Digits)+
                  " | TP="+DoubleToString(newTP,_Digits)+
                  " | Elastic="+(CfgUseElasticTP()?"true":"false")+
                  " | FavorablePoints="+DoubleToString(favorablePoints,1));
        }
     }
  }

void DoLegacySinglePositionTrailing()
  {
   if(!gBasket.active || gBasket.positions!=1 || InpTrailingPoints<=0) return;
   double point=SymbolInfoDouble(_Symbol,SYMBOL_POINT); if(point<=0.0) return;
   double dist=InpTrailingPoints*point;
   double bid=SymbolInfoDouble(_Symbol,SYMBOL_BID),ask=SymbolInfoDouble(_Symbol,SYMBOL_ASK);
   if(bid<=0.0 || ask<=0.0) return;

   for(int i=PositionsTotal()-1;i>=0;i--)
     {
      string sym=PositionGetSymbol(i); if(sym!=_Symbol) continue;
      if((ulong)PositionGetInteger(POSITION_MAGIC)!=InpMagicNumber) continue;

      ulong ticket=(ulong)PositionGetInteger(POSITION_TICKET);
      ENUM_POSITION_TYPE pt=(ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE);
      double currentSL=PositionGetDouble(POSITION_SL);
      double currentTP=PositionGetDouble(POSITION_TP);
      double open=PositionGetDouble(POSITION_PRICE_OPEN);

      if(pt==POSITION_TYPE_BUY && bid-open>dist)
        {
         double newSL=bid-dist,tpTmp=currentTP;
         if(!AdjustProtectionPrices(1,newSL,tpTmp)) continue;
         if(currentSL==0.0 || newSL>currentSL)
            if(SafePositionModify(ticket,newSL,tpTmp,"LEGACY_TRAIL"))
               LogEvent("TRAILING_UPDATED","Ticket="+StringFormat("%I64u",ticket)+" | SL="+DoubleToString(newSL,_Digits));
        }
      else if(pt==POSITION_TYPE_SELL && open-ask>dist)
        {
         double newSL=ask+dist,tpTmp=currentTP;
         if(!AdjustProtectionPrices(-1,newSL,tpTmp)) continue;
         if(currentSL==0.0 || newSL<currentSL)
            if(SafePositionModify(ticket,newSL,tpTmp,"LEGACY_TRAIL"))
               LogEvent("TRAILING_UPDATED","Ticket="+StringFormat("%I64u",ticket)+" | SL="+DoubleToString(newSL,_Digits));
        }
     }
  }

//+------------------------------------------------------------------+
//| Trailing do cesto                                                 |
//+------------------------------------------------------------------+
void DoBasketPositionTrailing()
  {
   if(!gBasket.active || gBasket.positions<=1) return;
   ENUM_PROFIT_MANAGEMENT_MODE pm=(gContract.active?gContract.profitManagementMode:InpProfitManagementMode);
   if(CfgTrailUnit()==TRAIL_UNIT_MONEY || pm==PROFIT_TARGET_TRAILING) { DoTrueMoneyTrailing(true); return; }

   gSingleDynamicTrailActive=false;

   if(!(gContract.active?gContract.useBasketDynamicTrailing:InpUseBasketDynamicTrailing) || (gContract.active?gContract.basketTrailingPoints:InpBasketTrailingPoints)<=0)
     {
      gBasketDynamicTrailActive=false;
      return;
     }

   double point=SymbolInfoDouble(_Symbol,SYMBOL_POINT);
   double bid=SymbolInfoDouble(_Symbol,SYMBOL_BID);
   double ask=SymbolInfoDouble(_Symbol,SYMBOL_ASK);
   if(point<=0.0 || bid<=0.0 || ask<=0.0) return;

   int direction=(gBasket.direction==POSITION_TYPE_BUY ? 1 : -1);
   double favorablePoints=(direction>0 ?
                           (bid-gBasket.averagePrice)/point :
                           (gBasket.averagePrice-ask)/point);

   // Modo POINTS preserva a logica historica. MONEY retornou acima e
   // e' governado exclusivamente por NetMoneyPnL/Peak/Floor.
   if(pm==PROFIT_TAKE_PROFIT) return;
   int targetPts=LUMPRO_ProfitTargetPoints(true);
   int actPts =(gContract.active?gContract.basketTrailActivationPoints:InpBasketTrailActivationPoints);
   int distPts=(gContract.active?gContract.basketTrailingPoints:InpBasketTrailingPoints);
   if(pm==PROFIT_TARGET_TRAILING && !gProfitTargetReached && targetPts>0 && favorablePoints>=targetPts)
     {
      gProfitTargetReached=true;
      LogEvent("PROFIT_TARGET_REACHED",
               "Scope=BASKET | Unit=POINTS | Target="+IntegerToString(targetPts)+
               " | FavorablePoints="+DoubleToString(favorablePoints,1));
      LogEvent("RUNNER_ACTIVATED",
               "Scope=BASKET | Unit=POINTS | FavorablePoints="+DoubleToString(favorablePoints,1));
      if(gContract.active) PersistBasketState("RUNNER_ACTIVATED_POINTS_BASKET");
     }
   int stepPts=(gContract.active?gContract.basketTrailingStepPoints:InpBasketTrailingStepPoints);
   int lockPts=(gContract.active?gContract.minLockPoints:InpMinLockPoints);

   if(!gBasketDynamicTrailActive)
     {
      if(favorablePoints<actPts) return;

      gBasketDynamicTrailActive=true;
      LogEvent("BASKET_PROFIT_TRAIL_ACTIVATED",
               "Unit="+(CfgTrailUnit()==TRAIL_UNIT_MONEY?"MONEY":"POINTS")+
               " | FavorablePoints="+DoubleToString(favorablePoints,1)+
               " | FloatingMoney="+DoubleToString(gBasket.basketProfit,2)+
               " | Activation="+IntegerToString(actPts)+
               " | TrailDistance="+IntegerToString(distPts)+
               " | MinLock="+IntegerToString(lockPts)+
               " | MoneyPerPoint="+DoubleToString(MoneyPerPoint(),4)+
               " | DistanciaEfetivaMoney="+DoubleToString(distPts*MoneyPerPoint(),2)+
               " | PassoEfetivoMoney="+DoubleToString(stepPts*MoneyPerPoint(),2)+
               " | ProfitManagement="+LUMPRO_ProfitModeText()+
             " | LossManagement="+(InpLossManagementEnabled?"true":"false")+
             " | Emergency="+(InpEmergencyProtectionEnabled?"true":"false")+
               " | Positions="+IntegerToString(gBasket.positions)+
               " | Volume="+DoubleToString(gBasket.totalVolume,2));
     }

   double desiredSL=(direction>0 ?
                     bid-distPts*point :
                     ask+distPts*point);

   desiredSL=ApplyMinLock(direction,desiredSL,gBasket.averagePrice,point,lockPts);

   bool modified=false;
   double panelTP=gLastKnownBasketTP;
   double loggedSL=desiredSL;

   for(int i=PositionsTotal()-1;i>=0;i--)
     {
      string sym=PositionGetSymbol(i);
      if(sym!=_Symbol) continue;
      if((ulong)PositionGetInteger(POSITION_MAGIC)!=InpMagicNumber) continue;

      ulong ticket=(ulong)PositionGetInteger(POSITION_TICKET);
      double currentSL=PositionGetDouble(POSITION_SL);
      double currentTP=PositionGetDouble(POSITION_TP);

      double newSL=desiredSL;
      double newTP=currentTP;

      if(CfgUseElasticTP())
         newTP=(direction>0 ?
                bid+CfgBasketTPPoints()*point :
                ask-CfgBasketTPPoints()*point);

      if(direction>0)
        {
         if(currentSL>0.0) newSL=MathMax(newSL,currentSL);
         if(currentTP>0.0 && CfgUseElasticTP()) newTP=MathMax(newTP,currentTP);
        }
      else
        {
         if(currentSL>0.0) newSL=MathMin(newSL,currentSL);
         if(currentTP>0.0 && CfgUseElasticTP()) newTP=MathMin(newTP,currentTP);
        }

      if(!AdjustProtectionPrices(direction,newSL,newTP)) continue;

      double step=stepPts*point;
      bool slStep=(direction>0 ?
                   (currentSL==0.0 || newSL>=currentSL+step) :
                   (currentSL==0.0 || newSL<=currentSL-step));
      bool tpStep=false;
      if(CfgUseElasticTP())
         tpStep=(direction>0 ?
                 (currentTP==0.0 || newTP>=currentTP+step) :
                 (currentTP==0.0 || newTP<=currentTP-step));

      if(!slStep && !tpStep) continue;

      if(SafePositionModify(ticket,newSL,newTP,"BASKET_TRAIL"))
        {
         modified=true;
         panelTP=newTP;
         loggedSL=newSL;
        }
     }

   if(modified)
     {
      gLastKnownBasketTP=panelTP;
      LogEvent("DYNAMIC_TRAILING_UPDATED",
               "Scope=BASKET"+
               " | CommonSL="+DoubleToString(loggedSL,_Digits)+
               " | TP="+DoubleToString(panelTP,_Digits)+
               " | Elastic="+(CfgUseElasticTP()?"true":"false")+
               " | FavorablePoints="+DoubleToString(favorablePoints,1)+
               " | Positions="+IntegerToString(gBasket.positions));
     }
  }

//+------------------------------------------------------------------+
//| Stop do cesto / emergencia                                        |
//+------------------------------------------------------------------+
string BasketStopModeToString()
  {
   switch(CfgBasketStopMode())
     { case BASKET_STOP_EQUITY_PERCENT:return "EQUITY_PERCENT"; case BASKET_STOP_MONEY:return "MONEY"; case BASKET_STOP_POINTS_FROM_WORST:return "POINTS_FROM_WORST"; case BASKET_STOP_DISABLED:return "DISABLED"; }
   return "UNKNOWN";
  }



string BasketStopPanelText()
  {
   ENUM_BASKET_STOP_MODE sm=CfgBasketStopMode();
   if(gContract.active)
     { if(sm==BASKET_STOP_EQUITY_PERCENT) return DoubleToString(gContract.basketStopConfiguredValue,2)+"% FROZEN"; if(sm==BASKET_STOP_MONEY) return "$"+DoubleToString(gContract.basketRiskBudgetMoney,2)+" FROZEN"; if(sm==BASKET_STOP_POINTS_FROM_WORST) return DoubleToString(gContract.basketStopConfiguredValue,0)+" pts"; if(sm==BASKET_STOP_DISABLED) return "OFF / CAP $"+DoubleToString(EffectiveBasketRiskBudgetMoney(),2); }
   if(sm==BASKET_STOP_EQUITY_PERCENT) return DoubleToString(InpBasketStopPercent,2)+"% EQ"; if(sm==BASKET_STOP_MONEY) return "$"+DoubleToString(InpBasketStopMoney,2); if(sm==BASKET_STOP_POINTS_FROM_WORST) return IntegerToString(InpBasketStopPoints)+" pts"; return "OFF";
  }



// Valor monetario do stop do cesto (0 quando o modo nao e' monetario).
double BasketStopMoneyValue()
  { return EffectiveBasketRiskBudgetMoney(); }



void EmergencyRiskCheck()
  {
   if(!gBasket.active) return;
   bool emergencyEnabled=(gContract.active?gContract.emergencyProtectionEnabled:InpEmergencyProtectionEnabled);
   ENUM_EMERGENCY_MODE em=(gContract.active?gContract.emergencyMode:InpEmergencyMode);
   double emergencyLoss=(gContract.active?gContract.emergencyAccountLossPct:InpEmergencyAccountLossPct);
   double emergencyMargin=(gContract.active?gContract.emergencyMarginLevelPct:InpEmergencyMarginLevelPct);
   if(emergencyEnabled)
     {
      double equity=AccountInfoDouble(ACCOUNT_EQUITY),balance=AccountInfoDouble(ACCOUNT_BALANCE),ml=AccountInfoDouble(ACCOUNT_MARGIN_LEVEL);
      bool hitEquity=false,hitMargin=false;
      if((em==EMERGENCY_ACCOUNT_EQUITY || em==EMERGENCY_EQUITY_OR_MARGIN) && emergencyLoss>0.0 && balance>0.0)
         hitEquity=((balance-equity)/balance*100.0>=emergencyLoss);
      if((em==EMERGENCY_MARGIN_LEVEL || em==EMERGENCY_EQUITY_OR_MARGIN) && emergencyMargin>0.0 && ml>0.0)
         hitMargin=(ml<=emergencyMargin);
      if(hitEquity || hitMargin)
        { string why=(hitEquity?"EMERGENCY_ACCOUNT_EQUITY_FLOOR":"EMERGENCY_MARGIN_LEVEL"); LogEvent("EMERGENCY_PROTECTION_TRIGGERED","Reason="+why+" | Equity="+DoubleToString(equity,2)+" | Balance="+DoubleToString(balance,2)+" | MarginLevel="+DoubleToString(ml,2)); gState=STATE_EMERGENCY_EXIT; gLastEmergencyExitTime=TimeCurrent(); CloseAllBasketPositions(why); return; }
     }

   bool lossEnabled=(gContract.active?gContract.lossManagementEnabled:InpLossManagementEnabled);
   if(!lossEnabled) return;
   ENUM_BASKET_STOP_MODE sm=CfgBasketStopMode();
   if(sm==BASKET_STOP_DISABLED) return;
   bool trigger=false; string reason="",detail="";
   if(sm==BASKET_STOP_MONEY || sm==BASKET_STOP_EQUITY_PERCENT)
     { double maxLoss=(sm==BASKET_STOP_MONEY?(gContract.active?gContract.basketRiskBudgetMoney:InpBasketStopMoney):(gContract.active?gContract.basketRiskBudgetMoney:AccountInfoDouble(ACCOUNT_EQUITY)*InpBasketStopPercent/100.0)); if(maxLoss<=0.0)return; trigger=(gBasket.basketFloatingLoss>=maxLoss); reason=(sm==BASKET_STOP_MONEY?"LOSS_MANAGEMENT_STOP_MONEY":"LOSS_MANAGEMENT_STOP_EQUITY_PERCENT"); detail="FloatingLoss="+DoubleToString(gBasket.basketFloatingLoss,2)+" | LimitMoney="+DoubleToString(maxLoss,2); }
   else if(sm==BASKET_STOP_POINTS_FROM_WORST)
     { double pts=(gContract.active?gContract.basketStopConfiguredValue:InpBasketStopPoints); if(pts<=0.0||gBasket.worstEntry<=0.0)return; double point=SymbolInfoDouble(_Symbol,SYMBOL_POINT),bid=SymbolInfoDouble(_Symbol,SYMBOL_BID),ask=SymbolInfoDouble(_Symbol,SYMBOL_ASK); if(point<=0.0||bid<=0.0||ask<=0.0)return; double sp=(gBasket.direction==POSITION_TYPE_BUY?gBasket.worstEntry-pts*point:gBasket.worstEntry+pts*point); trigger=(gBasket.direction==POSITION_TYPE_BUY?bid<=sp:ask>=sp); reason="LOSS_MANAGEMENT_STOP_POINTS"; detail="StopPrice="+DoubleToString(sp,_Digits); }
   if(trigger) { LogEvent("LOSS_MANAGEMENT_EXIT",reason+" | "+detail); CloseAllBasketPositions(reason); }
  }



void CloseAllBasketPositions(string reason)
  {
   gExitReasonHint=reason;
   string authority=(gExitPendingAuthority!=""?gExitPendingAuthority:LUMPRO_ExitAuthorityForReason(reason));
   if(authority=="") authority="BROKER_OR_EXTERNAL";
   gBasketExitAuthority=authority;
   gBasketExitReason=reason;
   gExitPendingAuthority=authority;
   gExitPendingReason=reason;

   if(authority=="PROFIT_MANAGEMENT")
     {
      if(gProfitLifecycleState!=PROFIT_EXIT_PENDING)
        {
         gProfitLifecycleState=PROFIT_EXIT_PENDING;
         LUMPRO_WriteProfitDecisionTelemetry("PROFIT_EXIT_REQUESTED",reason);
        }
     }

   ulong tickets[LUMPRO_MAX_LEGS]; int n=0;
   for(int i=0;i<PositionsTotal() && n<LUMPRO_MAX_LEGS;i++)
     {
      string sym=PositionGetSymbol(i); if(sym!=_Symbol) continue;
      if((ulong)PositionGetInteger(POSITION_MAGIC)!=InpMagicNumber) continue;
      long pid=(long)PositionGetInteger(POSITION_IDENTIFIER);
      if(gContract.active && !LUMPRO_IsEconomicOwnedPositionId(pid)) continue;
      tickets[n++]=(ulong)PositionGetInteger(POSITION_TICKET);
     }

   bool all=true;
   for(int i=0;i<n;i++) if(!SafePositionClose(tickets[i],reason)) all=false;
   RefreshBasketState();

   if(gBasket.active || !all)
     {
      gExitPending=true;
      gEmergencyExitPending=(authority=="EMERGENCY_PROTECTION");
      if(gEmergencyExitPending) gState=STATE_EMERGENCY_EXIT_PENDING;
      LogEvent("EXIT_PENDING","Authority="+authority+" | Reason="+reason+" | RemainingPositions="+IntegerToString(gBasket.positions));
      if(gEmergencyExitPending)
         LogEvent("EMERGENCY_EXIT_PENDING","Authority=EMERGENCY_PROTECTION | Reason="+reason+" | RemainingPositions="+IntegerToString(gBasket.positions));
     }
   else
     {
      gExitPending=false;
      gEmergencyExitPending=false;
      LogEvent("EXIT_CONFIRMED","Authority="+authority+" | Reason="+reason+" | RemainingPositions=0");
      if(authority=="EMERGENCY_PROTECTION")
         LogEvent("EMERGENCY_EXIT_CONFIRMED","Authority=EMERGENCY_PROTECTION | Reason="+reason+" | RemainingPositions=0");
      if(authority=="PROFIT_MANAGEMENT")
        {
         gProfitLifecycleState=PROFIT_EXIT_CONFIRMED;
         LUMPRO_WriteProfitDecisionTelemetry("PROFIT_EXIT_CONFIRMED",reason);
        }
     }
  }



//+------------------------------------------------------------------+
//| Estado                                                            |
//+------------------------------------------------------------------+
void UpdateState()
  {
   if(LUMPRO_PersistenceBlocksTrading()) { gState=STATE_PERSISTENCE_MISMATCH; return; }
   if(gBasketMixedDirection) { gState=STATE_BASKET_INCONSISTENT; return; }
   if(gExitPending && gExitPendingAuthority=="EMERGENCY_PROTECTION") { gState=STATE_EMERGENCY_EXIT_PENDING; return; }
   if(gCatastrophicProtectionFailed && gBasket.active && CfgCatastrophicRequired()) { gState=STATE_CATASTROPHIC_PROTECTION_FAILED; return; }
   ENUM_DAILY_LOSS_POLICY effectiveDailyPolicy=(gContract.active?gContract.dailyLossPolicy:InpDailyLossPolicy);
   if(DailyLossAuthorityActive() && gDailyRiskLock && (!gBasket.active || effectiveDailyPolicy==DAILY_LOSS_FLATTEN_ACTIVE_BASKET)) { gState=STATE_DAILY_RISK_LOCK; return; }
   if(!gBasket.active && gDailyTargetLock) { gState=STATE_DAILY_TARGET_LOCK; return; }
   if(!gBasket.active && IsEmergencyCooldownActive()) { gState=STATE_EMERGENCY_COOLDOWN; return; }
   string r=""; if(!gBasket.active && !IsSessionWindowAllowed(r)) { gState=STATE_SESSION_LOCK; return; } if(!gBasket.active && !IsMarketWindowAllowed(r)) { gState=STATE_SESSION_LOCK; return; }
   string nn="",nc=""; datetime nt=0; if(!gBasket.active && IsNewsBlocked(nn,nc,nt)) { gState=STATE_NEWS_LOCK; return; }
   if(!gBasket.active) { gState=STATE_FLAT; return; }
   if(gRecoveryArmed) { gState=(gBasket.direction==POSITION_TYPE_BUY?STATE_RECOVERY_ARMED_BUY:STATE_RECOVERY_ARMED_SELL); return; }
   if(gBasket.positions<=1) gState=(gBasket.direction==POSITION_TYPE_BUY?STATE_SINGLE_BUY:STATE_SINGLE_SELL); else gState=(gBasket.direction==POSITION_TYPE_BUY?STATE_BASKET_BUY:STATE_BASKET_SELL);
  }



string StateToString(ENUM_EA_STATE state)
  {
   switch(state)
     { case STATE_INIT:return "INIT"; case STATE_FLAT:return "FLAT"; case STATE_NEWS_LOCK:return "NEWS_LOCK"; case STATE_DAILY_TARGET_LOCK:return "META_DIA"; case STATE_DAILY_RISK_LOCK:return "RISCO_DIA";
       case STATE_SINGLE_BUY:return "SINGLE_BUY"; case STATE_SINGLE_SELL:return "SINGLE_SELL"; case STATE_BASKET_BUY:return "BASKET_BUY"; case STATE_BASKET_SELL:return "BASKET_SELL";
       case STATE_RECOVERY_ARMED_BUY:return "REC_ARM_BUY"; case STATE_RECOVERY_ARMED_SELL:return "REC_ARM_SELL"; case STATE_RECOVERY_BLOCKED:return "REC_BLOCK";
       case STATE_EMERGENCY_EXIT:return "EMERG_EXIT"; case STATE_EMERGENCY_COOLDOWN:return "EMERG_COOL"; case STATE_EMERGENCY_EXIT_PENDING:return "EMERG_PENDING";
       case STATE_BASKET_INCONSISTENT:return "MIXED_DIRECTION"; case STATE_PERSISTENCE_MISMATCH:return "STATE_MISMATCH"; case STATE_CATASTROPHIC_PROTECTION_FAILED:return "CAT_STOP_FAILED"; case STATE_SESSION_LOCK:return "SESSAO"; }
   return "UNKNOWN";
  }



void LogEvent(string event,string extra="")
  {
   string base=LUMPRO_PRODUCT_NAME+
               " | ProductVersion="+LUMPRO_PRODUCT_VERSION+
               " | BuildID="+LUMPRO_BUILD_ID+
               " | RunID="+gRunID+
               " | ConfigHash="+gCurrentConfigHash+
               " | FrozenHash="+(gContract.active?gContract.configHash:"NONE")+
               " | EVENT="+event+
               " | State="+StateToString(gState)+
               " | BasketId="+StringFormat("%I64u",gBasket.basketId)+
               " | Positions="+IntegerToString(gBasket.positions)+
               " | RecoveryLevel="+IntegerToString(gBasket.recoveryLevel)+
               " | AvgPrice="+DoubleToString(gBasket.averagePrice,_Digits)+
               " | WorstPrice="+DoubleToString(gBasket.worstEntry,_Digits)+
               " | Volume="+DoubleToString(gBasket.totalVolume,2)+
               " | Floating="+DoubleToString(gBasket.basketProfit,2)+
               " | Persistence="+LUMPRO_PersistenceStateText()+
               " | Catastrophic="+(gContract.active?(gContract.catastrophicConfirmed?"CONFIRMED":"FAILED_OR_PENDING"):"NONE")+
               " | NetMoney="+DoubleToString(gLastNetMoneyPnL,2);
   if(extra!="") base+=" | "+extra;
   Print(base);
  }



string ProfitRunnerPanelText()
  {
   if(gBasketDynamicTrailActive) return "BASKET ATIVO";
   if(gSingleDynamicTrailActive) return "SINGLE ATIVO";

   if(gBasket.active)
     {
      if(gBasket.positions>1 && InpUseBasketDynamicTrailing) return "BASKET PRONTO";
      if(gBasket.positions==1 && InpUseDynamicTrailing)      return "SINGLE PRONTO";
     }
   return "OFF";
  }

//+------------------------------------------------------------------+
//|                    PAINEL v1.08                                   |
//|  Primitivas de desenho + motor de diagnostico operacional         |
//+------------------------------------------------------------------+
//+------------------------------------------------------------------+
//| LUMERA PRO - TEMAS DO PAINEL                                           |
//|                                                                   |
//| PRICE: gradiente termico dourado -> laranja -> vermelho.          |
//| A leitura continua univoca porque a TEMPERATURA carrega o         |
//| significado: quanto mais quente, pior. Dourado = a favor,         |
//| laranja = aguardando/atencao, vermelho = contra/bloqueado.        |
//+------------------------------------------------------------------+
void ApplyPanelTheme()
  {
   switch(InpPanelTheme)
     {
      case PANEL_THEME_CYAN:
         gcBg      = C'11,13,17';
         gcCard    = C'19,22,29';
         gcCardAlt = C'24,28,36';
         gcLine    = C'40,46,58';
         gcTxt     = C'226,232,242';
         gcMuted   = C'112,124,145';
         gcUp      = C'0,224,150';
         gcWarn    = C'255,186,64';
         gcDown    = C'255,86,102';
         gcAccent  = C'0,214,255';
         gcAccentDk= C'0,64,80';
         break;

      case PANEL_THEME_CUSTOM:
         gcBg      = C'11,13,17';
         gcCard    = C'19,22,29';
         gcCardAlt = C'24,28,36';
         gcLine    = C'40,46,58';
         gcTxt     = C'226,232,242';
         gcMuted   = C'112,124,145';
         gcUp      = C'0,224,150';
         gcWarn    = C'255,186,64';
         gcDown    = C'255,86,102';
         gcAccent  = InpCustomAccent;
         gcAccentDk= C'40,46,58';
         break;

      case PANEL_THEME_PRICE:
         gcBg      = C'13,9,6';
         gcCard    = C'23,16,10';
         gcCardAlt = C'30,21,13';
         gcLine    = C'58,42,24';
         gcTxt     = C'242,232,220';
         gcMuted   = C'138,122,102';
         gcUp      = C'255,200,69';
         gcWarn    = C'255,138,0';
         gcDown    = C'255,45,63';
         gcAccent  = C'255,107,0';
         gcAccentDk= C'82,38,8';
         break;

      case PANEL_THEME_GRAPHITE:
         gcBg      = C'10,10,11';      // preto
         gcCard    = C'22,22,24';
         gcCardAlt = C'32,32,35';
         gcLine    = C'58,58,62';
         gcTxt     = C'232,232,236';
         gcMuted   = C'128,128,134';
         // Estrutura toda em cinza. O vermelho fica SO no negativo:
         // num painel de risco a perda precisa saltar - se ela ficar
         // cinza como o resto, o painel deixa de avisar.
         gcUp      = C'240,240,244';   // branco  - a favor
         gcWarn    = C'160,160,166';   // cinza   - aguardando
         gcDown    = C'255,77,90';     // vermelho- contra
         gcAccent  = C'186,186,194';   // cinza claro de destaque
         gcAccentDk= C'52,52,56';
         break;

      default:  // PANEL_THEME_PDA - identico ao PDA XAUUSD M5 v2
         gcBg      = C'10,13,16';
         gcCard    = C'17,22,26';
         gcCardAlt = C'23,30,35';
         gcLine    = C'44,56,62';
         gcTxt     = C'224,232,236';
         gcMuted   = C'120,138,146';
         gcUp      = C'50,205,50';     // clrLimeGreen - identidade PDA
         gcWarn    = C'230,168,60';
         gcDown    = C'255,99,71';     // clrTomato
         gcAccent  = C'50,205,50';
         gcAccentDk= C'26,84,26';
         break;
     }
  }

color PanelLevelColor(int level)
  {
   switch(level)
     {
      case 3:  return gcUp;              // pronto / operando bem
      case 2:  return gcDown;            // bloqueado
      case 1:  return gcWarn;            // aguardando condicao
     }
   return gcAccent;
  }

string PtsText(double pts)
  {
   if(pts<0.0) pts=0.0;
   return DoubleToString(pts,0)+"p";
  }

string MoneyText(double v)
  {
   return (v>0.0 ? "+" : "")+DoubleToString(v,2);
  }

struct PanelVisualCache
  {
   string name;
   int kind;
   int x;
   int y;
   int w;
   int h;
   int size;
   long c1;
   long c2;
   long c3;
   int anchor;
   string text;
   string font;
   bool initialized;
   ENUM_PANEL_OBJECT_GROUP group;
   bool desiredVisible;
   bool appliedVisible;
   ulong lastAppliedGeneration;
  };
PanelVisualCache gPanelVisualCache[];

void LUMPRO_RegisterPanelObject(const string fullName)
  {
   for(int i=0;i<ArraySize(gPanelObjectRegistry);i++)
      if(gPanelObjectRegistry[i]==fullName) return;
   int n=ArraySize(gPanelObjectRegistry);
   ArrayResize(gPanelObjectRegistry,n+1);
   gPanelObjectRegistry[n]=fullName;
  }

int LUMPRO_PurgePanelObjects()
  {
   int removed=0;
   for(int i=ArraySize(gPanelObjectRegistry)-1;i>=0;i--)
     {
      string n=gPanelObjectRegistry[i];
      if(ObjectFind(0,n)>=0 && ObjectDelete(0,n)) removed++;
     }
   ArrayResize(gPanelObjectRegistry,0);
   int total=ObjectsTotal(0,0,-1);
   for(int i=total-1;i>=0;i--)
     {
      string n=ObjectName(0,i,0,-1);
      if(StringFind(n,PFX)==0 && ObjectDelete(0,n)) removed++;
     }
   gPanelResidualObjects=0;
   total=ObjectsTotal(0,0,-1);
   for(int i=0;i<total;i++)
      if(StringFind(ObjectName(0,i,0,-1),PFX)==0) gPanelResidualObjects++;
   ArrayResize(gPanelVisualCache,0);
   return removed;
  }

void LUMPRO_StalePanelSweep()
  {
   int removed=LUMPRO_PurgePanelObjects();
   if(removed>0 || gPanelResidualObjects>0)
      LogEvent("PANEL_STALE_SWEEP","Removed="+IntegerToString(removed)+" | Residual="+IntegerToString(gPanelResidualObjects));
  }

ENUM_PANEL_OBJECT_GROUP LUMPRO_PanelObjectGroup(const string id)
  {
   // RC11-S1: objetos visuais com geometrias diferentes nunca sao compartilhados.
   if(StringFind(id,"MIN_")==0)  return UI_MIN_ONLY;
   if(StringFind(id,"FULL_")==0) return UI_FULL_ONLY;

   // Todo o restante pertence exclusivamente ao layout expandido.
   // UI_COMMON permanece no enum por compatibilidade estrutural, mas nao e usado
   // para objetos visuais nesta build de estabilizacao.
   return UI_FULL_ONLY;
  }

bool LUMPRO_PanelObjectShouldBeVisible(const ENUM_PANEL_OBJECT_GROUP group)
  {
   if(group==UI_COMMON) return true;
   if(group==UI_MIN_ONLY) return gPanelMinimized;
   return !gPanelMinimized;
  }

int PanelCacheIndex(const string name,const int kind)
  {
   string full=PFX+name;
   for(int i=0;i<ArraySize(gPanelVisualCache);i++)
      if(gPanelVisualCache[i].name==full && gPanelVisualCache[i].kind==kind) return i;

   int n=ArraySize(gPanelVisualCache);
   ArrayResize(gPanelVisualCache,n+1);
   ZeroMemory(gPanelVisualCache[n]);
   gPanelVisualCache[n].name=full;
   gPanelVisualCache[n].kind=kind;
   gPanelVisualCache[n].group=LUMPRO_PanelObjectGroup(name);
   gPanelVisualCache[n].lastAppliedGeneration=0;
   return n;
  }

bool LUMPRO_ActualPanelObjectVisible(const string fullName)
  {
   if(ObjectFind(0,fullName)<0) return false;
   long tf=ObjectGetInteger(0,fullName,OBJPROP_TIMEFRAMES);
   return (tf!=OBJ_NO_PERIODS);
  }

void LUMPRO_ApplyCachedVisibility(const string id,const int ci,const bool desired)
  {
   if(ci<0 || ci>=ArraySize(gPanelVisualCache)) return;
   string n=PFX+id;
   if(ObjectFind(0,n)<0) return;

   PanelVisualCache c=gPanelVisualCache[ci];
   bool actual=LUMPRO_ActualPanelObjectVisible(n);
   bool force=(gPanelForceRedraw || !c.initialized || c.lastAppliedGeneration!=gUILayoutGeneration);

   if(force || c.appliedVisible!=desired || actual!=desired)
     {
      ObjectSetInteger(0,n,OBJPROP_TIMEFRAMES,desired?OBJ_ALL_PERIODS:OBJ_NO_PERIODS);
      actual=LUMPRO_ActualPanelObjectVisible(n); // readback: nao assumir que ObjectSet funcionou.
     }

   c.desiredVisible=desired;
   c.appliedVisible=actual;
   c.lastAppliedGeneration=gUILayoutGeneration;
   gPanelVisualCache[ci]=c;
  }

void PanelRect(string name,int x,int y,int w,int h,color bg,color border)
  {
   string n=PFX+name;
   bool created=false;
   LUMPRO_RegisterPanelObject(n);
   if(ObjectFind(0,n)<0)
     {
      if(!ObjectCreate(0,n,OBJ_RECTANGLE_LABEL,0,0,0)) return;
      created=true;
     }

   if(w<1) w=1;
   if(h<1) h=1;
   int ci=PanelCacheIndex(name,1);
   PanelVisualCache c=gPanelVisualCache[ci];
   bool force=(gPanelForceRedraw || created || !c.initialized || c.lastAppliedGeneration!=gUILayoutGeneration);

   if(force)
     {
      ObjectSetInteger(0,n,OBJPROP_CORNER,CORNER_LEFT_UPPER);
      ObjectSetInteger(0,n,OBJPROP_BORDER_TYPE,BORDER_FLAT);
      ObjectSetInteger(0,n,OBJPROP_STYLE,STYLE_SOLID);
      ObjectSetInteger(0,n,OBJPROP_WIDTH,1);
      ObjectSetInteger(0,n,OBJPROP_BACK,false);
      ObjectSetInteger(0,n,OBJPROP_SELECTABLE,false);
      ObjectSetInteger(0,n,OBJPROP_SELECTED,false);
      ObjectSetInteger(0,n,OBJPROP_HIDDEN,true);
      ObjectSetInteger(0,n,OBJPROP_ZORDER,900);
     }
   if(force || c.x!=x) ObjectSetInteger(0,n,OBJPROP_XDISTANCE,x);
   if(force || c.y!=y) ObjectSetInteger(0,n,OBJPROP_YDISTANCE,y);
   if(force || c.w!=w) ObjectSetInteger(0,n,OBJPROP_XSIZE,w);
   if(force || c.h!=h) ObjectSetInteger(0,n,OBJPROP_YSIZE,h);
   if(force || c.c1!=(long)bg) ObjectSetInteger(0,n,OBJPROP_BGCOLOR,bg);
   if(force || c.c2!=(long)border) ObjectSetInteger(0,n,OBJPROP_COLOR,border);

   c.x=x; c.y=y; c.w=w; c.h=h; c.c1=(long)bg; c.c2=(long)border;
   c.group=LUMPRO_PanelObjectGroup(name);
   c.initialized=true;
   gPanelVisualCache[ci]=c;
   LUMPRO_ApplyCachedVisibility(name,ci,LUMPRO_PanelObjectShouldBeVisible(c.group));
  }

void PanelText(string name,string text,int x,int y,int size,color clr,string font,ENUM_ANCHOR_POINT anchor)
  {
   string n=PFX+name;
   int ci=PanelCacheIndex(name,2);
   PanelVisualCache c=gPanelVisualCache[ci];
   c.group=LUMPRO_PanelObjectGroup(name);

   // Texto vazio e' uma decisao semantica do layout, nao falha de restore.
   if(text=="")
     {
      c.text="";
      c.desiredVisible=false;
      gPanelVisualCache[ci]=c;
      if(ObjectFind(0,n)>=0) LUMPRO_ApplyCachedVisibility(name,ci,false);
      return;
     }

   bool created=false;
   LUMPRO_RegisterPanelObject(n);
   if(ObjectFind(0,n)<0)
     {
      if(!ObjectCreate(0,n,OBJ_LABEL,0,0,0)) return;
      created=true;
     }

   c=gPanelVisualCache[ci];
   bool force=(gPanelForceRedraw || created || !c.initialized || c.lastAppliedGeneration!=gUILayoutGeneration);
   if(force)
     {
      ObjectSetInteger(0,n,OBJPROP_CORNER,CORNER_LEFT_UPPER);
      ObjectSetInteger(0,n,OBJPROP_SELECTABLE,false);
      ObjectSetInteger(0,n,OBJPROP_SELECTED,false);
      ObjectSetInteger(0,n,OBJPROP_HIDDEN,true);
      ObjectSetInteger(0,n,OBJPROP_ZORDER,1000);
     }
   if(force || c.anchor!=(int)anchor) ObjectSetInteger(0,n,OBJPROP_ANCHOR,anchor);
   if(force || c.x!=x) ObjectSetInteger(0,n,OBJPROP_XDISTANCE,x);
   if(force || c.y!=y) ObjectSetInteger(0,n,OBJPROP_YDISTANCE,y);
   if(force || c.c1!=(long)clr) ObjectSetInteger(0,n,OBJPROP_COLOR,clr);
   if(force || c.size!=size) ObjectSetInteger(0,n,OBJPROP_FONTSIZE,size);
   if(force || c.font!=font) ObjectSetString(0,n,OBJPROP_FONT,font);
   if(force || c.text!=text) ObjectSetString(0,n,OBJPROP_TEXT,text);

   c.x=x; c.y=y; c.size=size; c.c1=(long)clr; c.anchor=(int)anchor;
   c.font=font; c.text=text; c.group=LUMPRO_PanelObjectGroup(name); c.initialized=true;
   gPanelVisualCache[ci]=c;
   LUMPRO_ApplyCachedVisibility(name,ci,LUMPRO_PanelObjectShouldBeVisible(c.group));
  }

//+------------------------------------------------------------------+
//| LUMERA PRO - botao clicavel (unico objeto do painel que recebe clique) |
//| OBJ_BUTTON e' o unico tipo que dispara CHARTEVENT_OBJECT_CLICK    |
//| de forma confiavel no MT5.                                        |
//+------------------------------------------------------------------+
void PanelButton(string name,string text,int x,int y,int w,int h,int size,color txtClr,color bdClr,color bgClr)
  {
   string n=PFX+name;
   bool created=false;
   LUMPRO_RegisterPanelObject(n);
   if(ObjectFind(0,n)<0)
     {
      if(!ObjectCreate(0,n,OBJ_BUTTON,0,0,0)) return;
      created=true;
     }

   int ci=PanelCacheIndex(name,3);
   PanelVisualCache c=gPanelVisualCache[ci];
   bool force=(gPanelForceRedraw || created || !c.initialized || c.lastAppliedGeneration!=gUILayoutGeneration);
   if(force)
     {
      ObjectSetInteger(0,n,OBJPROP_CORNER,CORNER_LEFT_UPPER);
      ObjectSetInteger(0,n,OBJPROP_STATE,false);
      ObjectSetInteger(0,n,OBJPROP_BACK,false);
      ObjectSetInteger(0,n,OBJPROP_SELECTABLE,false);
      ObjectSetInteger(0,n,OBJPROP_SELECTED,false);
      ObjectSetInteger(0,n,OBJPROP_HIDDEN,true);
      ObjectSetInteger(0,n,OBJPROP_ZORDER,1100);
      ObjectSetString(0,n,OBJPROP_FONT,FONT_UI_B);
     }
   if(force || c.x!=x) ObjectSetInteger(0,n,OBJPROP_XDISTANCE,x);
   if(force || c.y!=y) ObjectSetInteger(0,n,OBJPROP_YDISTANCE,y);
   if(force || c.w!=w) ObjectSetInteger(0,n,OBJPROP_XSIZE,w);
   if(force || c.h!=h) ObjectSetInteger(0,n,OBJPROP_YSIZE,h);
   if(force || c.c3!=(long)bgClr) ObjectSetInteger(0,n,OBJPROP_BGCOLOR,bgClr);
   if(force || c.c2!=(long)bdClr) ObjectSetInteger(0,n,OBJPROP_BORDER_COLOR,bdClr);
   if(force || c.c1!=(long)txtClr) ObjectSetInteger(0,n,OBJPROP_COLOR,txtClr);
   if(force || c.size!=size) ObjectSetInteger(0,n,OBJPROP_FONTSIZE,size);
   if(force || c.text!=text) ObjectSetString(0,n,OBJPROP_TEXT,text);

   c.x=x; c.y=y; c.w=w; c.h=h; c.size=size; c.c1=(long)txtClr; c.c2=(long)bdClr;
   c.c3=(long)bgClr; c.text=text; c.group=LUMPRO_PanelObjectGroup(name); c.initialized=true;
   gPanelVisualCache[ci]=c;
   LUMPRO_ApplyCachedVisibility(name,ci,LUMPRO_PanelObjectShouldBeVisible(c.group));
  }

//+------------------------------------------------------------------+
//| LUMERA PRO - RELOGIOS                                                  |
//|                                                                   |
//| TimeTradeServer() = hora do servidor de trade, calculada pelo     |
//|   terminal. Continua correndo com o mercado fechado.              |
//| TimeCurrent()     = hora do ULTIMO TICK. Congela fora do pregao,  |
//|   por isso NAO serve para relogio.                                |
//| TimeLocal()       = hora do PC.                                   |
//|                                                                   |
//| No Strategy Tester TimeLocal() acompanha o tempo simulado, entao  |
//| o delta aparece como 0. Isso e' comportamento do tester, nao erro.|
//+------------------------------------------------------------------+
int ServerLocalDeltaMinutes()
  {
   datetime srv=TimeTradeServer();
   if(srv<=0) srv=TimeCurrent();
   datetime loc=TimeLocal();
   if(srv<=0 || loc<=0) return 0;
   return (int)MathRound((double)((long)srv-(long)loc)/60.0);
  }

string DeltaHoursText(int deltaMin)
  {
   string sign=(deltaMin<0 ? "-" : "+");
   int a=(int)MathAbs((double)deltaMin);
   int h=a/60, m=a%60;
   if(m==0) return sign+IntegerToString(h)+"h";
   return sign+IntegerToString(h)+"h"+StringFormat("%02d",m);
  }

// Hora LOCAL em que a meia-noite do servidor acontece, ou seja, o
// momento em que o contador diario do EA zera.
string DayRolloverLocalText(int deltaMin)
  {
   int day=24*60;
   int v=((day-deltaMin)%day+day)%day;
   return StringFormat("%02d:%02d",v/60,v%60);
  }

//+------------------------------------------------------------------+
//| Redesenha SOMENTE os relogios.                                    |
//| Chamado tambem por OnTimer: sem isto o relogio congelaria quando  |
//| nao chegam ticks (fim de semana, mercado fechado).                |
//+------------------------------------------------------------------+
void LUMPRO_MarkUIDirty(const uint flags) { gUIDirty|=flags; }

void LUMPRO_ApplyPanelModeVisibility()
  {
   for(int i=0;i<ArraySize(gPanelVisualCache);i++)
     {
      PanelVisualCache c=gPanelVisualCache[i];
      if(c.name=="" || ObjectFind(0,c.name)<0) continue;
      string id=StringSubstr(c.name,StringLen(PFX));
      bool desired=LUMPRO_PanelObjectShouldBeVisible(c.group);
      if(c.kind==2 && c.text=="") desired=false;
      LUMPRO_ApplyCachedVisibility(id,i,desired);
     }
  }

bool LUMPRO_ValidateCriticalPanelObject(const string id,string &detail)
  {
   string full=PFX+id;
   if(ObjectFind(0,full)<0) { detail=id+":MISSING"; return false; }
   if(!LUMPRO_ActualPanelObjectVisible(full)) { detail=id+":HIDDEN"; return false; }

   int ci=-1;
   for(int i=0;i<ArraySize(gPanelVisualCache);i++)
      if(gPanelVisualCache[i].name==full) { ci=i; break; }
   if(ci<0) { detail=id+":CACHE_MISSING"; return false; }

   PanelVisualCache c=gPanelVisualCache[ci];
   if(!c.initialized) { detail=id+":CACHE_NOT_INITIALIZED"; return false; }
   if(c.lastAppliedGeneration!=gUILayoutGeneration) { detail=id+":STALE_GENERATION"; return false; }

   int ax=(int)ObjectGetInteger(0,full,OBJPROP_XDISTANCE);
   int ay=(int)ObjectGetInteger(0,full,OBJPROP_YDISTANCE);
   if(ax!=c.x || ay!=c.y) { detail=id+":XY_MISMATCH"; return false; }

   long z=ObjectGetInteger(0,full,OBJPROP_ZORDER);
   long expectedZ=(c.kind==1?900:(c.kind==2?1000:1100));
   if(z!=expectedZ) { detail=id+":ZORDER_MISMATCH"; return false; }

   if(c.kind==1 || c.kind==3)
     {
      int aw=(int)ObjectGetInteger(0,full,OBJPROP_XSIZE);
      int ah=(int)ObjectGetInteger(0,full,OBJPROP_YSIZE);
      if(aw!=c.w || ah!=c.h) { detail=id+":SIZE_MISMATCH"; return false; }
     }

   if(c.kind==2 || c.kind==3)
     {
      string txt=ObjectGetString(0,full,OBJPROP_TEXT);
      string safe=txt; StringTrimLeft(safe); StringTrimRight(safe);
      string up=safe; StringToUpper(up);
      if(safe=="" || up=="LABEL" || up=="NULL" || up=="(NULL)")
        { detail=id+":INVALID_TEXT="+safe; return false; }
      if(txt!=c.text) { detail=id+":TEXT_MISMATCH"; return false; }
      int fs=(int)ObjectGetInteger(0,full,OBJPROP_FONTSIZE);
      if(fs!=c.size) { detail=id+":FONT_SIZE_MISMATCH"; return false; }
      if(c.kind==2)
        {
         int anchor=(int)ObjectGetInteger(0,full,OBJPROP_ANCHOR);
         if(anchor!=c.anchor) { detail=id+":ANCHOR_MISMATCH"; return false; }
         string font=ObjectGetString(0,full,OBJPROP_FONT);
         if(font!=c.font) { detail=id+":FONT_MISMATCH"; return false; }
        }
     }
   detail=id+":OK";
   return true;
  }

bool LUMPRO_ValidatePanelMode(const bool minimized,string &detail)
  {
   int expectedObjects=ArraySize(gPanelVisualCache);
   int existingObjects=0,expectedVisible=0,visibleObjects=0,missingObjects=0,unexpectedVisible=0;
   string firstFailure="";

   // RC11-S2: o cache preconstruido e o manifest completo do layout.
   for(int i=0;i<ArraySize(gPanelVisualCache);i++)
     {
      PanelVisualCache c=gPanelVisualCache[i];
      bool exists=(c.name!="" && ObjectFind(0,c.name)>=0);
      if(exists) existingObjects++;
      bool desired=(c.group==UI_COMMON || (minimized?c.group==UI_MIN_ONLY:c.group==UI_FULL_ONLY));
      if(c.kind==2 && c.text=="") desired=false;
      bool actual=(exists && LUMPRO_ActualPanelObjectVisible(c.name));
      if(desired) expectedVisible++;
      if(actual) visibleObjects++;
      string id=(StringFind(c.name,PFX)==0?StringSubstr(c.name,StringLen(PFX)):c.name);
      if(desired)
        {
         string vd="";
         if(!LUMPRO_ValidateCriticalPanelObject(id,vd))
           { missingObjects++; if(firstFailure=="") firstFailure=vd; }
        }
      else if(actual)
        { unexpectedVisible++; if(firstFailure=="") firstFailure=c.name+":UNEXPECTED_VISIBLE"; }
     }

   detail="Mode="+(minimized?"MINIMIZED":"EXPANDED")+
          " | ManifestObjects="+IntegerToString(expectedObjects)+
          " | ExistingObjects="+IntegerToString(existingObjects)+
          " | ExpectedVisible="+IntegerToString(expectedVisible)+
          " | ActualVisible="+IntegerToString(visibleObjects)+
          " | Missing="+IntegerToString(missingObjects)+
          " | Unexpected="+IntegerToString(unexpectedVisible)+
          " | LayoutGeneration="+StringFormat("%I64u",gUILayoutGeneration)+
          (firstFailure!=""?" | FirstFailure="+firstFailure:"");
   return (missingObjects==0 && unexpectedVisible==0);
  }

void LUMPRO_RestorePanelModeAtomic(const bool minimized,const string trigger)
  {
   if(gShuttingDown || gUIState==UI_SHUTTING_DOWN || gUIState==UI_DESTROYED) return;
   if(gPanelTransitionInProgress) return;
   if(gPanelToggleDisabled && trigger!="CREATE" && minimized!=gPanelMinimized)
     { LogEvent("UI_TOGGLE_IGNORED","Reason=TOGGLE_DISABLED_AFTER_RESTORE_FAILURE"); return; }

   ulong t0=GetMicrosecondCount();
   gPanelTransitionInProgress=true;
   gPanelMinimized=minimized;
   gUIState=(minimized?UI_MINIMIZED:UI_ACTIVE);
   gUILayoutGeneration++;
   gPanelForceRedraw=true;
   UpdatePanel();
   LUMPRO_ApplyPanelModeVisibility();
   ChartRedraw(0);
   gPanelForceRedraw=false;
   gUIDirty=0;
   gPanelTransitionInProgress=false;

   gPanelPostToggleValidationPending=true;
   gPanelPostToggleTargetMinimized=minimized;
   gPanelPostToggleTrigger=trigger;
   LUMPRO_WritePerformanceMetric("UI_TOGGLE_FASTPATH_US",GetMicrosecondCount()-t0,
                                 "Mode="+(minimized?"MIN":"FULL")+"|Generation="+StringFormat("%I64u",gUILayoutGeneration));
  }

void LUMPRO_ServicePostToggleValidation()
  {
   if(!gPanelPostToggleValidationPending || gShuttingDown || gPanelTransitionInProgress) return;
   ulong t0=GetMicrosecondCount();
   bool minimized=gPanelPostToggleTargetMinimized;
   string trigger=gPanelPostToggleTrigger;
   gPanelPostToggleValidationPending=false;

   string detail="";
   bool ok=LUMPRO_ValidatePanelMode(minimized,detail);
   if(!ok)
     {
      LogEvent("UI_RESTORE_FAILED","Trigger="+trigger+" | "+detail+" | Recovery=LOCAL_PANEL_REBUILD");
      gPanelTransitionInProgress=true;
      LUMPRO_PurgePanelObjects();
      gUILayoutGeneration++; gPanelForceRedraw=true;
      bool target=minimized;
      gPanelMinimized=false; UpdatePanel();
      gPanelMinimized=true; UpdatePanel();
      gPanelMinimized=target; gUIState=(target?UI_MINIMIZED:UI_ACTIVE);
      LUMPRO_ApplyPanelModeVisibility(); ChartRedraw(0);
      gPanelForceRedraw=false; gPanelTransitionInProgress=false;
      ok=LUMPRO_ValidatePanelMode(target,detail);
     }

   if(ok)
     { if(trigger=="CREATE") gPanelToggleDisabled=false; LogEvent("PANEL_RESTORE_OK","Trigger="+trigger+" | "+detail); }
   else
     {
      gPanelToggleDisabled=true;
      LogEvent("UI_TOGGLE_DISABLED_AFTER_RESTORE_FAILURE","Trigger="+trigger+" | "+detail);
      gPanelTransitionInProgress=true; gPanelMinimized=false; gUIState=UI_ACTIVE;
      gUILayoutGeneration++; gPanelForceRedraw=true; UpdatePanel(); LUMPRO_ApplyPanelModeVisibility(); ChartRedraw(0);
      gPanelForceRedraw=false; gPanelTransitionInProgress=false;
     }
   LUMPRO_WritePerformanceMetric("UI_POST_TOGGLE_VALIDATE_US",GetMicrosecondCount()-t0,
                                 "Trigger="+trigger+"|Valid="+(ok?"true":"false"));
  }

void LUMPRO_RenderPauseFastPath()
  {
   if(!InpShowPanel || gShuttingDown || gPanelTransitionInProgress) return;
   ulong t0=GetMicrosecondCount();
   int X=InpPanelX,Y=InpPanelY,W=PANEL_W,L=X+12,R=X+W-12;

   if(gPanelMinimized)
      PanelText("MIN_ONLINE",(gUserEntryPause?"OFFLINE/PAUSADO":"ONLINE"),R-38,Y+8,8,
                (gUserEntryPause?gcDown:gcUp),FONT_UI_B,ANCHOR_RIGHT_UPPER);
   else
      PanelText("FULL_STATUS",(gUserEntryPause?"OFFLINE":"ONLINE"),R-44,Y+13,8,
                (gUserEntryPause?gcDown:gcUp),FONT_UI_B,ANCHOR_RIGHT_UPPER);

   string head="",det=""; int level=0;
   GetActivityStatus(head,det,level);
   color status=PanelLevelColor(level);
   if(gPanelMinimized)
     {
      if(StringLen(head)>62) head=StringSubstr(head,0,62);
      PanelText("MIN_STATUS",head,L,Y+50,8,status,FONT_UI_B,ANCHOR_LEFT_UPPER);
     }
   else
     {
      int stateY=Y+58;
      if(StringLen(head)>78) head=StringSubstr(head,0,75)+"...";
      if(StringLen(det)>82) det=StringSubstr(det,0,79)+"...";
      PanelText("P_STATE_H","ESTADO OPERACIONAL  ●",L,stateY+6,9,status,FONT_UI_B,ANCHOR_LEFT_UPPER);
      PanelText("P_STATE_1",head,L,stateY+25,8,status,FONT_UI_B,ANCHOR_LEFT_UPPER);
      PanelText("P_STATE_2",det,L,stateY+43,8,gcTxt,FONT_UI,ANCHOR_LEFT_UPPER);
      PanelButton("BTN_PAUSE",gUserEntryPause?"RETOMAR":"PAUSAR",X+8,Y+PANEL_BUTTON_Y_FULL,112,27,8,
                  gcTxt,gcAccent,gcAccentDk);
      PanelButton("BTN_ONOFF",gUserEntryPause?"OFF":"ON",X+W-58,Y+PANEL_BUTTON_Y_FULL,46,27,8,
                  gcTxt,(gUserEntryPause?gcDown:gcUp),gcCardAlt);
     }

   LUMPRO_MarkUIDirty(UI_DIRTY_STATUS|UI_DIRTY_BUTTONS);
   ChartRedraw(0);
   ulong elapsed=GetMicrosecondCount()-t0;
   LUMPRO_WritePerformanceMetric("PAUSE",elapsed,gUserEntryPause?"PAUSED":"ACTIVE");
   LUMPRO_WritePerformanceMetric("UI_CLICK_ACK_US",elapsed,"Button=PAUSE_ONOFF");
  }

void LUMPRO_ServiceCacheMaintenance()
  {
   if(!gCacheMaintenanceRequested) return;
   if(gBasket.active) return; // gestao de posicao tem precedencia sobre manutencao

   ulong t0=GetMicrosecondCount();
   if(gCacheMaintenanceStage<=0) gCacheMaintenanceStage=1; // QUEUED
   if(gCacheMaintenanceStage==1) // REFRESH_NEWS_CACHE (sem HTTP)
     {
      LogEvent("CACHE_MAINTENANCE_REQUESTED","Mode=STAGED | Scheduler=OnTimer | PanelPreserved=true");
      gLastNewsCheck=0; gCachedNewsBlocked=false; gCachedNewsName=""; gCachedNewsCurrency=""; gCachedNewsTime=0; gCachedNewsImportance=CALENDAR_IMPORTANCE_NONE;
      if(InpExternalNewsSourceMode==EXTERNAL_NEWS_SOURCE_LOCAL_BRIDGE) gLastExternalNewsPollUTC=0;
      gCacheMaintenanceStage=2;
      LUMPRO_WritePerformanceMetric("MAINTENANCE",GetMicrosecondCount()-t0,"Stage=REFRESH_NEWS_CACHE"); LUMPRO_WritePerformanceMetric("CACHE_JOB_SLICE_US",GetMicrosecondCount()-t0,"Stage=REFRESH_NEWS_CACHE");
      return;
     }
   if(gCacheMaintenanceStage==2) // REFRESH_DAY_STATS
     { gDayStatsRefresh=0; RefreshDayStats(true); gCacheMaintenanceStage=3; LUMPRO_WritePerformanceMetric("MAINTENANCE",GetMicrosecondCount()-t0,"Stage=REFRESH_DAY_STATS"); LUMPRO_WritePerformanceMetric("CACHE_JOB_SLICE_US",GetMicrosecondCount()-t0,"Stage=REFRESH_DAY_STATS"); return; }
   if(gCacheMaintenanceStage==3) // REFRESH_PERFORMANCE_CACHE
     { RefreshPeriodStats(true); gCacheMaintenanceStage=4; LUMPRO_WritePerformanceMetric("MAINTENANCE",GetMicrosecondCount()-t0,"Stage=REFRESH_PERFORMANCE_CACHE"); LUMPRO_WritePerformanceMetric("CACHE_JOB_SLICE_US",GetMicrosecondCount()-t0,"Stage=REFRESH_PERFORMANCE_CACHE"); return; }
   if(gCacheMaintenanceStage==4) // REFRESH_INDICATORS
     { RefreshIndicators(); gCacheMaintenanceStage=5; LUMPRO_WritePerformanceMetric("MAINTENANCE",GetMicrosecondCount()-t0,"Stage=REFRESH_INDICATORS"); LUMPRO_WritePerformanceMetric("CACHE_JOB_SLICE_US",GetMicrosecondCount()-t0,"Stage=REFRESH_INDICATORS"); return; }
   if(gCacheMaintenanceStage==5) // REFRESH_BASKET_STATE
     { RefreshBasketState(); gCacheMaintenanceStage=6; LUMPRO_WritePerformanceMetric("MAINTENANCE",GetMicrosecondCount()-t0,"Stage=REFRESH_BASKET_STATE"); LUMPRO_WritePerformanceMetric("CACHE_JOB_SLICE_US",GetMicrosecondCount()-t0,"Stage=REFRESH_BASKET_STATE"); return; }
   if(gCacheMaintenanceStage==6) // INVALIDATE_UI
     { LUMPRO_MarkUIDirty(UI_DIRTY_ALL); gCacheMaintenanceStage=7; LUMPRO_WritePerformanceMetric("MAINTENANCE",GetMicrosecondCount()-t0,"Stage=INVALIDATE_UI"); LUMPRO_WritePerformanceMetric("CACHE_JOB_SLICE_US",GetMicrosecondCount()-t0,"Stage=INVALIDATE_UI"); return; }

   gLastRecoveryBlockLogTime=0; gLastInconsistentLogTime=0; gLastTPFailLogTime=0;
   gCacheMaintenanceRequested=false; gCacheMaintenanceStage=0;
   LUMPRO_WritePerformanceMetric("MAINTENANCE",GetMicrosecondCount()-t0,"Stage=COMPLETED");
   LogEvent("CACHE_MAINTENANCE_COMPLETE","State=COMPLETED | Stats=ok | Indicators=ok | Basket=ok | PanelPreserved=true");
  }

void LUMPRO_RenderDirtyUI(const bool force)
  {
   if(gShuttingDown || gUIState==UI_SHUTTING_DOWN || gUIState==UI_DESTROYED || gPanelTransitionInProgress) return;
   if(!InpShowPanel) return;
   if(force) gUIDirty=UI_DIRTY_ALL;
   if(gUIDirty==0) return;
   ulong t0=GetMicrosecondCount();
   uint dirty=gUIDirty; gUIDirty=0;
   if(dirty==UI_DIRTY_CLOCK) UpdateClock();
   else UpdatePanel();
   ChartRedraw(0);
   gLastPanelRenderUs=GetMicrosecondCount()-t0;
   LUMPRO_WritePerformanceMetric("PANEL_RENDER",gLastPanelRenderUs,"dirty="+IntegerToString((int)dirty));
   LUMPRO_WritePerformanceMetric("PANEL_RENDER_US",gLastPanelRenderUs,"dirty="+IntegerToString((int)dirty));
  }

void UpdateClock()
  {
   if(!InpShowPanel || gPanelMinimized || gShuttingDown || gPanelTransitionInProgress) return;

   int X=InpPanelX,Y=InpPanelY;
   datetime srv=TimeTradeServer();
   if(srv<=0) srv=TimeCurrent();
   datetime loc=TimeLocal();
   string srvTxt=(srv>0 ? TimeToString(srv,TIME_SECONDS) : "--:--:--");
   string locTxt=(loc>0 ? TimeToString(loc,TIME_SECONDS) : "--:--:--");

   // Atualiza o MESMO objeto do rodape; nao cria uma segunda linha de relogio.
   PanelText("P_CLOCK","Broker "+srvTxt+" | Local "+locTxt,
             X+12,Y+CLOCK_Y_FULL,8,gcMuted,FONT_MONO,ANCHOR_LEFT_UPPER);
  }

//+------------------------------------------------------------------+
//| Alterna recolhido / expandido de forma atomica.                   |
//| Objetos sao persistentes; visibility faz parte do cache/render.   |
//| Nenhum ObjectsDeleteAll/rebuild e' usado no toggle.               |
//+------------------------------------------------------------------+
void TogglePanelMinimized()
  {
   ulong t0=GetMicrosecondCount();
   if(gShuttingDown || gPanelTransitionInProgress || gPanelToggleDisabled) return;
   bool targetMinimized=!gPanelMinimized;
   LUMPRO_RestorePanelModeAtomic(targetMinimized,targetMinimized?"MINIMIZE":"MAXIMIZE");
   LUMPRO_WritePerformanceMetric(targetMinimized?"MINIMIZE":"MAXIMIZE",
                                 GetMicrosecondCount()-t0,
                                 "atomic_layout=true|generation="+StringFormat("%I64u",gUILayoutGeneration)+"|single_redraw=true");
  }

// Barra de progresso: trilho + preenchimento proporcional (0..100).
void PanelBar(string name,int x,int y,int w,int h,double pct,color fill,color track)
  {
   if(pct<0.0)   pct=0.0;
   if(pct>100.0) pct=100.0;
   PanelRect(name+"_T",x,y,w,h,track,track);

   int fw=(int)MathRound(w*pct/100.0);
   if(fw<1)
     {
      // sem progresso: preenchimento invisivel (mesma cor do trilho)
      PanelRect(name+"_F",x,y,1,h,track,track);
      return;
     }
   if(fw>w) fw=w;
   PanelRect(name+"_F",x,y,fw,h,fill,fill);
  }

// Linha "rotulo .......... valor" com valor alinhado a direita.
void PanelRow(string id,string caption,string value,int x,int y,int wRight,color valueClr)
  {
   PanelText(id+"_C",caption,x,y,8,gcMuted,FONT_UI,ANCHOR_LEFT_UPPER);
   PanelText(id+"_V",value,x+wRight,y-1,9,valueClr,FONT_MONO,ANCHOR_RIGHT_UPPER);
  }

// Titulo de secao: no padrao PDA ele usa a cor de destaque e peso
// semibold - e' o que separa visualmente os blocos sem precisar de
// mais linhas horizontais.
void PanelSection(string id,string txt,int x,int y)
  {
   PanelText(id,txt,x,y,9,gcAccent,FONT_UI_B,ANCHOR_LEFT_UPPER);
  }

// Traducoes exclusivas da interface. Nao alteram os estados internos,
// logs, CSVs ou qualquer autoridade operacional do EA.
string LUMPRO_UISafeText(string v,string fallback)
  {
   string t=v;
   StringReplace(t,"\r"," "); StringReplace(t,"\n"," "); StringReplace(t,"\t"," ");
   while(StringFind(t,"  ")>=0) StringReplace(t,"  "," ");
   StringTrimLeft(t); StringTrimRight(t);
   string u=t; StringToUpper(u);
   if(t=="" || u=="LABEL" || u=="NULL" || u=="(NULL)" || u=="N/A") return fallback;
   return t;
  }

color PanelExternalNewsColor()
  {
   // UI only: a cor principal representa impacto operacional da noticia,
   // nao a saude tecnica isolada dos providers.
   if(InpExternalNewsMode==EXTERNAL_NEWS_OFF) return gcMuted;

   if((bool)MQLInfoInteger(MQL_TESTER))
     {
      if(InpHistoricalNewsReplayFile=="" || gExternalNews.state==EXT_NEWS_UNAVAILABLE) return gcDown;
     }

   if(InpExternalNewsSourceMode==EXTERNAL_NEWS_SOURCE_NORMALIZED_ENDPOINT && InpExternalNewsEndpoint=="")
      return gcDown;

   if(InpExternalNewsSourceMode==EXTERNAL_NEWS_SOURCE_DIRECT_PROVIDERS)
     {
      int cfg=0,en=0;
      int healthy=LUMPRO_DirectHealthyCount(LUMPRO_NowUTC(),cfg,en);
      if(cfg<=0 || healthy<=0) return gcDown;
     }

   // Critico / indisponivel tem prioridade visual maxima.
   if(gExternalNews.state==EXT_NEWS_BLOCK_LONG ||
      gExternalNews.state==EXT_NEWS_BLOCK_SHORT ||
      gExternalNews.state==EXT_NEWS_FULL_BLOCK ||
      gExternalNews.state==EXT_NEWS_SHOCK ||
      gExternalNews.state==EXT_NEWS_UNAVAILABLE)
      return gcDown;

   // WATCH/CAUTION representam atencao de mercado, independentemente de provider count.
   if(gExternalNews.state==EXT_NEWS_WATCH ||
      gExternalNews.state==EXT_NEWS_CAUTION ||
      gExternalNews.state==EXT_NEWS_DIRECTIONAL_WATCH)
      return gcWarn;

   // STALE/parcial ainda pode ser utilizavel. So fica vermelho quando nao ha
   // snapshot valido; caso contrario a degradacao fica como telemetria secundaria.
   if(gExternalNews.state==EXT_NEWS_STALE && !gExternalNews.valid) return gcDown;

   return gcUp;
  }

void LUMPRO_UITrendDisplay(string &directionText,string &confirmText,color &directionColor,color &confirmColor)
  {
   // Observabilidade pura. Esta funcao nao altera gSnap, IsTrendAllowed(),
   // SignalContext ou qualquer autoridade de trading.
   directionText="—";
   confirmText="--";
   directionColor=gcWarn;
   confirmColor=gcMuted;

   if(InpTrendFilterMode==TREND_FILTER_OFF)
     {
      directionText="OFF";
      directionColor=gcMuted;
      confirmText="--";
      confirmColor=gcMuted;
      return;
     }

   int n=InpTrendConfirmBars;
   if(n<1) n=1;

   if(ArraySize(gEMA)<=1 || gEMA[1]<=0.0)
     {
      confirmText=(InpTrendFilterMode==TREND_EMA200_HARD ? "--/"+IntegerToString(n) : "--");
      return;
     }

   if(InpTrendFilterMode==TREND_EMA200_SOFT)
     {
      double close1=iClose(_Symbol,PERIOD_M1,1);
      if(close1>0.0 && close1>gEMA[1])
        { directionText="↑"; directionColor=gcUp; }
      else if(close1>0.0 && close1<gEMA[1])
        { directionText="↓"; directionColor=gcDown; }
      else
        { directionText="—"; directionColor=gcWarn; }
      confirmText="--";
      confirmColor=gcMuted;
      return;
     }

   // HARD: exige dados suficientes e conta candles FECHADOS consecutivos
   // a partir do shift=1. Tocar/cruzar a EMA encerra a sequencia.
   if(ArraySize(gEMA)<=n+1)
     {
      confirmText="--/"+IntegerToString(n);
      return;
     }

   double lo1=iLow(_Symbol,PERIOD_M1,1);
   double hi1=iHigh(_Symbol,PERIOD_M1,1);
   if(lo1<=0.0 || hi1<=0.0)
     {
      confirmText="--/"+IntegerToString(n);
      return;
     }

   int dir=0;
   if(lo1>gEMA[1]) dir=1;
   else if(hi1<gEMA[1]) dir=-1;
   else
     {
      directionText="—";
      directionColor=gcWarn;
      confirmText="--/"+IntegerToString(n);
      confirmColor=gcMuted;
      return;
     }

   int count=0;
   for(int i=1;i<=n;i++)
     {
      double lo=iLow(_Symbol,PERIOD_M1,i);
      double hi=iHigh(_Symbol,PERIOD_M1,i);
      double ema=gEMA[i];
      if(lo<=0.0 || hi<=0.0 || ema<=0.0) break;
      if(dir>0)
        {
         if(lo>ema) count++;
         else break;
        }
      else
        {
         if(hi<ema) count++;
         else break;
        }
     }

   if(count<=0)
     {
      directionText="—";
      directionColor=gcWarn;
      confirmText="--/"+IntegerToString(n);
      confirmColor=gcMuted;
      return;
     }

   directionText=(dir>0 ? "↑" : "↓");
   directionColor=(dir>0 ? gcUp : gcDown);
   confirmText=IntegerToString(count)+"/"+IntegerToString(n);
   confirmColor=directionColor;
  }

string PanelExternalNewsDisplayStatePt()
  {
   // UI only: provider health continua informativo, mas impacto de mercado
   // tem prioridade no rotulo principal do card.
   if(InpExternalNewsMode==EXTERNAL_NEWS_OFF) return "DESATIVADA";
   if((bool)MQLInfoInteger(MQL_TESTER))
     {
      if(InpHistoricalNewsReplayFile=="" || gExternalNews.state==EXT_NEWS_UNAVAILABLE) return "INDISPONÍVEL";
      return "REPLAY";
     }

   if(InpExternalNewsSourceMode==EXTERNAL_NEWS_SOURCE_NORMALIZED_ENDPOINT && InpExternalNewsEndpoint=="")
      return "INDISPONÍVEL";

   if(InpExternalNewsSourceMode==EXTERNAL_NEWS_SOURCE_DIRECT_PROVIDERS)
     {
      int cfg=0,en=0;
      int healthy=LUMPRO_DirectHealthyCount(LUMPRO_NowUTC(),cfg,en);
      if(cfg<=0 || healthy<=0) return "INDISPONÍVEL";
      string suffix=" "+IntegerToString(healthy)+"/"+IntegerToString(cfg);

      if(gExternalNews.state==EXT_NEWS_FULL_BLOCK) return "BLOQUEIO TOTAL"+suffix;
      if(gExternalNews.state==EXT_NEWS_SHOCK) return "CHOQUE"+suffix;
      if(gExternalNews.state==EXT_NEWS_BLOCK_LONG) return "BLOQUEIA COMPRA"+suffix;
      if(gExternalNews.state==EXT_NEWS_BLOCK_SHORT) return "BLOQUEIA VENDA"+suffix;
      if(gExternalNews.state==EXT_NEWS_WATCH ||
         gExternalNews.state==EXT_NEWS_CAUTION ||
         gExternalNews.state==EXT_NEWS_DIRECTIONAL_WATCH) return "ATENÇÃO"+suffix;
      if(healthy<cfg || gExternalNews.state==EXT_NEWS_STALE) return "DEGRADADA"+suffix;
      return "NORMAL"+suffix;
     }

   if(InpExternalNewsSourceMode==EXTERNAL_NEWS_SOURCE_LOCAL_BRIDGE)
     {
      if(gExternalNews.state==EXT_NEWS_UNAVAILABLE) return "INDISPONÍVEL";
      if(gExternalNews.state==EXT_NEWS_FULL_BLOCK) return "BLOQUEIO TOTAL";
      if(gExternalNews.state==EXT_NEWS_SHOCK) return "CHOQUE";
      if(gExternalNews.state==EXT_NEWS_BLOCK_LONG) return "BLOQUEIA COMPRA";
      if(gExternalNews.state==EXT_NEWS_BLOCK_SHORT) return "BLOQUEIA VENDA";
      if(gExternalNews.state==EXT_NEWS_WATCH ||
         gExternalNews.state==EXT_NEWS_CAUTION ||
         gExternalNews.state==EXT_NEWS_DIRECTIONAL_WATCH) return "ATENÇÃO";
      if(gExternalNews.state==EXT_NEWS_STALE) return "DEGRADADA";
      string ps=gExternalNews.providerState; StringToUpper(ps);
      if(StringFind(ps,"PARTIAL")>=0 || StringFind(ps,"PARCIAL")>=0 || StringFind(ps,"DEGRA")>=0) return "DEGRADADA";
      return "NORMAL";
     }

   switch(gExternalNews.state)
     {
      case EXT_NEWS_CLEAR:             return "NORMAL";
      case EXT_NEWS_WATCH:             return "ATENÇÃO";
      case EXT_NEWS_CAUTION:           return "ATENÇÃO";
      case EXT_NEWS_DIRECTIONAL_WATCH: return "ATENÇÃO";
      case EXT_NEWS_BLOCK_LONG:        return "BLOQUEIA COMPRA";
      case EXT_NEWS_BLOCK_SHORT:       return "BLOQUEIA VENDA";
      case EXT_NEWS_FULL_BLOCK:        return "BLOQUEIO TOTAL";
      case EXT_NEWS_SHOCK:             return "CHOQUE";
      case EXT_NEWS_STALE:             return "DEGRADADA";
      case EXT_NEWS_UNAVAILABLE:       return "INDISPONÍVEL";
     }
   return "INDISPONÍVEL";
  }

string PanelExternalNewsPt()
  {
   if(InpExternalNewsMode==EXTERNAL_NEWS_OFF) return "DESATIVADA";
   if((bool)MQLInfoInteger(MQL_TESTER))
     {
      if(InpHistoricalNewsReplayFile=="" || gExternalNews.state==EXT_NEWS_UNAVAILABLE) return "INDISPONÍVEL";
      return "REPLAY";
     }

   if(InpExternalNewsSourceMode==EXTERNAL_NEWS_SOURCE_NORMALIZED_ENDPOINT && InpExternalNewsEndpoint=="")
      return "INDISPONÍVEL";

   if(InpExternalNewsSourceMode==EXTERNAL_NEWS_SOURCE_DIRECT_PROVIDERS)
     {
      int cfg=0,en=0;
      int healthy=LUMPRO_DirectHealthyCount(LUMPRO_NowUTC(),cfg,en);
      if(cfg<=0 || healthy<=0) return "INDISPONÍVEL";
      string suffix=" "+IntegerToString(healthy)+"/"+IntegerToString(cfg);
      if(healthy<cfg || gExternalNews.state==EXT_NEWS_STALE) return "DEGRADADA"+suffix;
      if(gExternalNews.state==EXT_NEWS_WATCH || gExternalNews.state==EXT_NEWS_CAUTION) return "ATENÇÃO"+suffix;
      return "NORMAL"+suffix;
     }

   if(InpExternalNewsSourceMode==EXTERNAL_NEWS_SOURCE_LOCAL_BRIDGE)
     {
      if(gExternalNews.state==EXT_NEWS_UNAVAILABLE) return "INDISPONÍVEL";
      if(gExternalNews.state==EXT_NEWS_STALE) return "DEGRADADA";
      string ps=gExternalNews.providerState; StringToUpper(ps);
      if(StringFind(ps,"PARTIAL")>=0 || StringFind(ps,"PARCIAL")>=0 || StringFind(ps,"DEGRA")>=0) return "DEGRADADA";
      if(gExternalNews.state==EXT_NEWS_WATCH || gExternalNews.state==EXT_NEWS_CAUTION) return "ATENÇÃO";
      return "NORMAL";
     }

   switch(gExternalNews.state)
     {
      case EXT_NEWS_CLEAR:             return "NORMAL";
      case EXT_NEWS_WATCH:             return "ATENÇÃO";
      case EXT_NEWS_CAUTION:           return "ATENÇÃO";
      case EXT_NEWS_DIRECTIONAL_WATCH: return "ATENÇÃO";
      case EXT_NEWS_BLOCK_LONG:        return "BLOQUEIA COMPRA";
      case EXT_NEWS_BLOCK_SHORT:       return "BLOQUEIA VENDA";
      case EXT_NEWS_FULL_BLOCK:        return "BLOQUEIO TOTAL";
      case EXT_NEWS_SHOCK:             return "CHOQUE";
      case EXT_NEWS_STALE:             return "DEGRADADA";
      case EXT_NEWS_UNAVAILABLE:       return "INDISPONÍVEL";
     }
   return "INDISPONÍVEL";
  }

string PanelExternalNewsSummaryPt()
  {
   if(InpExternalNewsMode==EXTERNAL_NEWS_OFF) return "Nenhum provider em uso";
   datetime nowUtc=LUMPRO_NowUTC();

   if(InpExternalNewsSourceMode==EXTERNAL_NEWS_SOURCE_DIRECT_PROVIDERS)
     {
      int cfg=0,en=0;
      int healthy=LUMPRO_DirectHealthyCount(nowUtc,cfg,en);
      string provider=LUMPRO_UISafeText(gDirectLastHeadlineProvider,"Fonte externa");
      string title=LUMPRO_UISafeText(gDirectLastHeadlineTitle,"");
      if(title!="")
        {
         if(StringLen(title)>52) title=StringSubstr(title,0,49)+"...";
         return provider+" | "+title;
        }
      if(cfg<=0 || healthy<=0) return "Nenhum provider utilizável";
      return "Sem headline disponível";
     }

   if(InpExternalNewsSourceMode==EXTERNAL_NEWS_SOURCE_LOCAL_BRIDGE)
     {
      string category=LUMPRO_UISafeText(gExternalNews.category,"");
      string reason=LUMPRO_UISafeText(gExternalNews.reason,"");
      if(category!="" && category!="DIRECT_HEADLINE") return category;
      if(reason!="")
        {
         if(StringLen(reason)>62) reason=StringSubstr(reason,0,59)+"...";
         return reason;
        }
      return (gExternalNews.state==EXT_NEWS_UNAVAILABLE?"Nenhum provider utilizável":"Evento externo sem detalhes");
     }

   string txt="";
   string category=LUMPRO_UISafeText(gExternalNews.category,"");
   string currencies=LUMPRO_UISafeText(gExternalNews.affectedCurrencies,"");
   string assets=LUMPRO_UISafeText(gExternalNews.affectedAssets,"");
   if(category!="" && category!="DIRECT_HEADLINE") txt=category;
   if(currencies!="") txt+=(txt!=""?" | ":"")+currencies;
   if(assets!="") txt+=(txt!=""?" | ":"")+assets;
   if(txt=="")
     {
      if(gExternalNews.state==EXT_NEWS_UNAVAILABLE) return "Nenhum provider utilizável";
      if(gExternalNews.state==EXT_NEWS_STALE) return "Informação externa desatualizada";
      txt=LUMPRO_UISafeText(gExternalNews.reason,"Evento externo sem detalhes");
     }
   if(StringLen(txt)>68) txt=StringSubstr(txt,0,65)+"...";
   return txt;
  }

string PanelExternalNewsHealthPt()
  {
   if(InpExternalNewsMode==EXTERNAL_NEWS_OFF) return "News externa desativada";
   datetime nowUtc=LUMPRO_NowUTC();

   if(InpExternalNewsSourceMode==EXTERNAL_NEWS_SOURCE_DIRECT_PROVIDERS)
     {
      int cfg=0,en=0;
      int healthy=LUMPRO_DirectHealthyCount(nowUtc,cfg,en);
      if(cfg<=0 || healthy<=0) return "Nenhum provider utilizável";
      string age="";
      if(gExternalNews.lastSuccessfulUpdateUTC>0)
         age=" | atualizada há "+IntegerToString((int)MathMax(0.0,(double)(nowUtc-gExternalNews.lastSuccessfulUpdateUTC)))+"s";
      else
         age=" | atualização indisponível";
      return IntegerToString(healthy)+"/"+IntegerToString(cfg)+" fontes"+age;
     }

   if(gExternalNews.state==EXT_NEWS_UNAVAILABLE) return "Nenhum provider utilizável";
   if(gExternalNews.lastSuccessfulUpdateUTC>0)
      return "Atualizada há "+IntegerToString((int)MathMax(0.0,(double)(nowUtc-gExternalNews.lastSuccessfulUpdateUTC)))+"s";
   return "Atualização indisponível";
  }

string PanelNativeNewsPt()
  {
   return LUMPRO_CalendarOperationalState();
  }

string PanelRecoveryThesisPt()
  {
   if(!gContract.active) return "N/A";
   if(gContract.thesisState==RECOVERY_THESIS_INVALIDATED) return "INVALIDADA";
   if(gContract.thesisState==RECOVERY_THESIS_WARNING) return "ALERTA";
   return "VALIDA";
  }

string PanelPersistencePt()
  {
   if(gPersistenceState==PERSIST_OK) return "OK";
   if(gPersistenceState==PERSIST_NONE && gPersistenceDiagnostic!="") return gPersistenceDiagnostic;
   if(gPersistenceState==PERSIST_SCHEMA_OLD) return "SCHEMA ANTIGO - RECONCILIACAO";
   if(gPersistenceState==PERSIST_SCHEMA_UNSUPPORTED) return "SCHEMA NAO SUPORTADO";
   if(gPersistenceState==PERSIST_CHECKSUM_INVALID) return "CHECKSUM INVALIDO";
   if(gPersistenceState==PERSIST_IDENTITY_MISMATCH) return "IDENTIDADE DIVERGENTE";
   if(gPersistenceState==PERSIST_POSITION_MISMATCH) return "POSICAO DIVERGENTE";
   if(gPersistenceState==PERSIST_EXECUTION_AMBIGUOUS) return "EXECUCAO AMBIGUA";
   if(LUMPRO_PersistenceBlocksTrading()) return "DIVERGENTE";
   return "SEM ESTADO";
  }

string PanelCatastrophicPt()
  {
   if(!gContract.active) return "N/A";
   if(!gContract.catastrophicRequired) return "NAO EXIGIDA";
   if(gCatastrophicProtectionFailed || !gContract.catastrophicConfirmed) return "FALHOU";
   return "CONFIRMADA";
  }

string PanelRecoveryPermissionPt()
  {
   if(!gBasket.active) return "N/A";
   if(gPersistenceState!=PERSIST_OK || gBasketMixedDirection || gEmergencyExitPending) return "BLOQUEADA";
   if(gContract.thesisState==RECOVERY_THESIS_INVALIDATED) return "BLOQUEADA";
   if(CfgCatastrophicRequired() && (gCatastrophicProtectionFailed || !gContract.catastrophicConfirmed)) return "BLOQUEADA";
   if(DailyLossAuthorityActive() && gDailyRiskLock) return "BLOQUEADA";
   if(gBasket.recoveryLevel>=CfgMaxRecoveryLevels()) return "NIVEL MAXIMO";
   return "ELEGIVEL / GATES";
  }

color PanelPLColor(double v)
  {
   if(v> 1e-8) return gcUp;
   if(v<-1e-8) return gcDown;
   return gcMuted;
  }

//+------------------------------------------------------------------+
//| MOTOR DE DIAGNOSTICO - parte de barra fechada (1x por vela)       |
//| Explica exatamente qual condicao de entrada esta faltando.        |
//+------------------------------------------------------------------+
void BuildSetupDiagnosis(double bf,double sf,LiquidityContext &bl,LiquidityContext &sl)
  {
   bool tBuy =IsTrendAllowed(1);
   bool tSell=IsTrendAllowed(-1);

   bool liqBuy =(bl.valid && bl.score>=InpMinEntryLiquidityScore);
   bool liqSell=(sl.valid && sl.score>=InpMinEntryLiquidityScore);

   bool flowBuy =(bf>=InpMinFlowScore && bf>=sf+InpFlowDominance);
   bool flowSell=(sf>=InpMinFlowScore && sf>=bf+InpFlowDominance);

   bool buyOk =(InpAllowBuy  && tBuy  && liqBuy  && flowBuy);
   bool sellOk=(InpAllowSell && tSell && liqSell && flowSell);

   double buyComb =(buyOk  ? 0.40*bl.score+0.60*bf : 0.0);
   double sellComb=(sellOk ? 0.40*sl.score+0.60*sf : 0.0);
   double comb=MathMax(buyComb,sellComb);

   if(buyOk || sellOk)
     {
      string dn=(buyComb>=sellComb ? "COMPRA" : "VENDA");
      if(comb>=InpMinCombinedScore)
        {
         gSetupHead  ="SETUP QUALIFICADO - "+dn;
         gSetupDetail="Score "+DoubleToString(comb,0)+" / "+DoubleToString(InpMinCombinedScore,0)+
                      "   Liquidez + Fluxo + EMA200 alinhados";
         gSetupLevel =3;
        }
      else
        {
         gSetupHead  ="SCORE INSUFICIENTE";
         gSetupDetail="Direcao "+dn+"   Score "+DoubleToString(comb,0)+" / "+DoubleToString(InpMinCombinedScore,0)+
                      "   faltam "+DoubleToString(InpMinCombinedScore-comb,0)+" pontos";
         gSetupLevel =1;
        }
      return;
     }

   gSetupLevel=1;

   if(!flowBuy && !flowSell)
     {
      gSetupHead  ="AGUARDANDO FLUXO DE VELA";
      gSetupDetail="Compra "+DoubleToString(bf,0)+"   Venda "+DoubleToString(sf,0)+
                   "   min "+DoubleToString(InpMinFlowScore,0)+" com dominancia "+DoubleToString(InpFlowDominance,0);
      return;
     }

   bool   isBuy=flowBuy;
   string dn   =(isBuy ? "COMPRA" : "VENDA");
   double fscore=(isBuy ? bf : sf);
   bool   allowOk=(isBuy ? InpAllowBuy : InpAllowSell);
   bool   trendOk=(isBuy ? tBuy : tSell);
   bool   liqOk  =(isBuy ? liqBuy : liqSell);
   double lscore =(isBuy ? bl.score : sl.score);
   string ltype  =(isBuy ? bl.type  : sl.type);
   if(ltype=="") ltype="NENHUMA";

   if(!allowOk)
     {
      gSetupHead  ="DIRECAO DESABILITADA";
      gSetupDetail="Fluxo aponta "+dn+" mas o parametro de "+dn+" esta desligado";
      gSetupLevel =2;
      return;
     }

   if(!trendOk)
     {
      gSetupHead  ="FLUXO CONTRA A TENDENCIA";
      gSetupDetail="Fluxo "+dn+" ("+DoubleToString(fscore,0)+")   EMA"+IntegerToString(InpTrendEMAPeriod)+
                   " nao autoriza "+dn;
      return;
     }

   if(!liqOk)
     {
      gSetupHead  ="AGUARDANDO LIQUIDEZ";
      gSetupDetail="Fluxo "+dn+" ok ("+DoubleToString(fscore,0)+")   Liquidez "+ltype+
                   " "+DoubleToString(lscore,0)+" / min "+DoubleToString(InpMinEntryLiquidityScore,0);
      return;
     }

   gSetupHead  ="AGUARDANDO CONFLUENCIA";
   gSetupDetail="Condicoes parciais em "+dn;
  }

string LUMPRO_SetupDiagnosisCodeFromHead(string head)
  {
   if(StringFind(head,"AGUARDANDO PRIMEIRA VELA")==0) return "SETUP_WAIT_FIRST_BAR";
   if(StringFind(head,"AGUARDANDO HISTÓRICO")==0 || StringFind(head,"AGUARDANDO HISTORICO")==0) return "SETUP_WAIT_HISTORY";
   if(StringFind(head,"AGUARDANDO FLUXO")==0) return "SETUP_WAIT_FLOW";
   if(StringFind(head,"FLUXO CONTRA")==0) return "SETUP_TREND_CONFLICT";
   if(StringFind(head,"AGUARDANDO LIQUIDEZ")==0) return "SETUP_WAIT_LIQUIDITY";
   if(StringFind(head,"SCORE INSUFICIENTE")==0) return "SETUP_SCORE_LOW";
   if(StringFind(head,"SETUP QUALIFICADO")==0) return "SETUP_QUALIFIED";
   if(StringFind(head,"DIRECAO DESABILITADA")==0) return "SETUP_DIRECTION_DISABLED";
   return "SETUP_WAIT_CONFLUENCE";
  }

void LUMPRO_CommitSetupDiagnosis(datetime bar,double bf,double sf,const LiquidityContext &bl,const LiquidityContext &sl)
  {
   gSetupDiagnosisValid=(bar>0);
   gSetupDiagnosisBar=bar;
   gSetupDiagnosisUpdatedAt=TimeCurrent();
   gSetupDiagnosisCode=LUMPRO_SetupDiagnosisCodeFromHead(gSetupHead);

   bool tBuy=IsTrendAllowed(1),tSell=IsTrendAllowed(-1);
   double buyComb=(bl.valid ? 0.40*bl.score+0.60*bf : 0.0);
   double sellComb=(sl.valid ? 0.40*sl.score+0.60*sf : 0.0);
   string header="BarTime;SetupDiagnosisCode;SetupHead;SetupDetail;FlowBuy;FlowSell;LiquidityBuyScore;LiquiditySellScore;TrendBuyAllowed;TrendSellAllowed;CombinedBuy;CombinedSell;UpdatedAt";
   string line=TimeToString(bar,TIME_DATE|TIME_SECONDS)+";"+LUMPRO_CsvEscape(gSetupDiagnosisCode)+";"+LUMPRO_CsvEscape(gSetupHead)+";"+LUMPRO_CsvEscape(gSetupDetail)+";"+
               CsvNum(bf,2)+";"+CsvNum(sf,2)+";"+CsvNum(bl.score,2)+";"+CsvNum(sl.score,2)+";"+
               IntegerToString((int)tBuy)+";"+IntegerToString((int)tSell)+";"+CsvNum(buyComb,2)+";"+CsvNum(sellComb,2)+";"+
               TimeToString(gSetupDiagnosisUpdatedAt,TIME_DATE|TIME_SECONDS);
   LUMPRO_TelemetryWriteRaw("SETUP_DIAGNOSIS",header,line,false);
  }

//+------------------------------------------------------------------+
//| MOTOR DE DIAGNOSTICO - parte de tick                              |
//| Prioridade: bloqueios > cesto aberto > diagnostico de setup.      |
//+------------------------------------------------------------------+
void GetActivityStatus(string &head,string &det,int &level)
  {
   double point=SymbolInfoDouble(_Symbol,SYMBOL_POINT);
   double bid  =SymbolInfoDouble(_Symbol,SYMBOL_BID);
   double ask  =SymbolInfoDouble(_Symbol,SYMBOL_ASK);

   //--- 1. Invariantes de seguranca/estado (precedencia absoluta)
   if(LUMPRO_PersistenceBlocksTrading())
     {
      head="ESTADO DO BASKET INCONSISTENTE";
      if(gPersistenceState==PERSIST_SCHEMA_OLD)
         det="Schema "+IntegerToString(gPersistedSchemaDetected)+" -> "+IntegerToString(LUMPRO_STATE_SCHEMA)+" requer reconciliacao | novas exposicoes bloqueadas";
      else if(gPersistenceState==PERSIST_CHECKSUM_INVALID)
         det="Persistencia corrompida com exposicao/execucao ativa | novas exposicoes bloqueadas";
      else if(gPersistenceState==PERSIST_IDENTITY_MISMATCH)
         det="Identidade da persistencia diverge da conta/simbolo/Magic | novas exposicoes bloqueadas";
      else if(gPersistenceState==PERSIST_EXECUTION_AMBIGUOUS)
         det="Execucao pendente/ambigua exige reconciliacao | novas exposicoes bloqueadas";
      else
         det="Persistencia x conta divergiram - nenhuma nova exposicao";
      level=2; return;
     }
   if(gBasketMixedDirection)
     { head="DIRECOES MISTAS - SAFE MODE"; det="Exposicao owned agregada; novas entradas/recoveries bloqueadas"; level=2; return; }
   if(gExitPending)
     {
      if(gExitPendingAuthority=="EMERGENCY_PROTECTION")
        { head="SAIDA DE EMERGENCIA PENDENTE"; det="Fechamento ainda nao confirmado pelo servidor; tentativa continua"; level=2; return; }
      head="SAIDA PENDENTE";
      det=gExitPendingAuthority+" | "+gExitPendingReason;
      level=1;
      return;
     }
   if(gCatastrophicProtectionFailed && gBasket.active && CfgCatastrophicRequired())
     { head="PROTECAO CATASTROFICA FALHOU"; det="Sem nova recovery; gestao defensiva ativa"; level=2; return; }

   //--- 2. Travas de risco
   if(DailyLossAuthorityActive() && gDailyRiskLock)
     {
      head ="LIMITE DIARIO DE PERDA ATINGIDO";
      det  ="Novas entradas e recovery bloqueados ate a virada do dia";
      level=2;
      return;
     }

   //--- 3. Cesto aberto: mostrar o que falta para o alvo e para o proximo grid
   if(gBasket.active && point>0.0 && bid>0.0 && ask>0.0)
     {
      int    dir =(gBasket.direction==POSITION_TYPE_BUY ? 1 : -1);
      string dirN=(dir>0 ? "COMPRA" : "VENDA");
      double px  =(dir>0 ? bid : ask);

      double favorable=(dir>0 ? bid-gBasket.averagePrice : gBasket.averagePrice-ask)/point;

      string toTarget="--";
      if(gLastKnownBasketTP>0.0)
        {
         double d=(dir>0 ? gLastKnownBasketTP-bid : ask-gLastKnownBasketTP)/point;
         toTarget=PtsText(d);
        }

      string toGrid="--";
      double atrNow=(ArraySize(gATR)>1 ? gATR[1] : 0.0);
      if(atrNow>0.0 && gBasket.recoveryLevel<CfgMaxRecoveryLevels() && gBasket.worstEntry>0.0)
        {
         double gd=GetRecoveryDistancePrice(atrNow);
         double trigger=(dir>0 ? gBasket.worstEntry-gd : gBasket.worstEntry+gd);
         double d=(dir>0 ? px-trigger : trigger-px)/point;
         toGrid=PtsText(d);
        }
      else if(gBasket.recoveryLevel>=CfgMaxRecoveryLevels())
         toGrid="ESGOTADO";

      if(gRecoveryRuntimeState!=RECOVERY_WAITING_GRID)
        {
         int rl=(gRecoveryRuntimeLevel>0?gRecoveryRuntimeLevel:gBasket.recoveryLevel+1);
         double rv=(gRecoveryRuntimeVolume>0.0?gRecoveryRuntimeVolume:NormalizeVolume(gBasket.lastExecutedLot*CfgMultiplier()));
         string lvl="L"+IntegerToString(rl);
         string lot=DoubleToString(rv,2)+" lote";
         switch(gRecoveryRuntimeState)
           {
            case RECOVERY_GRID_REACHED:
            case RECOVERY_CHECKING_GATES:
               head="GRID "+lvl+" ATINGIDO";
               det="Validando "+lot;
               level=1; return;
            case RECOVERY_BLOCKED_SESSION:
               head="RECOVERY BLOQUEADO — SESSÃO"; det=lvl+" "+lot+" | Grid atingido | aguardando sessão"; level=2; return;
            case RECOVERY_BLOCKED_MARKET_WINDOW:
               head="RECOVERY BLOQUEADO — JANELA"; det=lvl+" "+lot+" | Grid atingido | aguardando janela"; level=2; return;
            case RECOVERY_BLOCKED_NEWS:
            case RECOVERY_BLOCKED_EXTERNAL_NEWS:
               head="RECOVERY BLOQUEADO — NOTÍCIA"; det=lvl+" "+lot+" | Grid atingido | aguardando liberação"; level=2; return;
            case RECOVERY_BLOCKED_SPREAD:
               head="RECOVERY BLOQUEADO — SPREAD"; det=lvl+" "+lot+" | Grid permanece elegível"; level=2; return;
            case RECOVERY_BLOCKED_SHOCK:
               head="RECOVERY BLOQUEADO — CHOQUE"; det=lvl+" "+lot+" | Shock Guard ativo"; level=2; return;
            case RECOVERY_BLOCKED_THESIS:
               head="RECOVERY BLOQUEADO — TESE"; det=lvl+" "+lot+" | "+gRecoveryRuntimeReason; level=2; return;
            case RECOVERY_BLOCKED_MARGIN:
               head="RECOVERY BLOQUEADO — MARGEM";
               det=lvl+" "+lot+" | "+(StringFind(gRecoveryRuntimeReason,"NO_MONEY")>=0?"Corretora sem margem":"Margem projetada insuficiente");
               level=2; return;
            case RECOVERY_BLOCKED_EXPOSURE:
               head="RECOVERY BLOQUEADO — EXPOSIÇÃO"; det=lvl+" "+lot+" | "+gRecoveryRuntimeReason; level=2; return;
            case RECOVERY_BLOCKED_ORDER_COOLDOWN:
               head="RECOVERY BLOQUEADO — COOLDOWN"; det=lvl+" "+lot+" | aguardando nova tentativa"; level=2; return;
            case RECOVERY_BLOCKED_EXECUTION_PENDING:
               head="RECOVERY BLOQUEADO — EXECUÇÃO"; det=lvl+" "+lot+" | confirmação anterior pendente"; level=2; return;
            case RECOVERY_BLOCKED_OTHER:
               head="RECOVERY BLOQUEADO"; det=lvl+" "+lot+" | "+gRecoveryRuntimeReason; level=2; return;
            case RECOVERY_APPROVED_FOR_PREFLIGHT:
               head="RECOVERY "+lvl+" — VALIDANDO PREFLIGHT"; det=lot; level=1; return;
            case RECOVERY_PREFLIGHT_APPROVED:
               head="RECOVERY "+lvl+" APROVADO"; det=lot+" | Preflight OK"; level=3; return;
            case RECOVERY_ORDER_REQUESTED:
               head=(gRecoveryOrderSendCalled?"ENVIANDO RECOVERY "+lvl:"RECOVERY "+lvl+" — REQUEST PENDENTE");
               det=lot+" | aguardando corretora"; level=1; return;
            case RECOVERY_AWAITING_CONFIRMATION:
               head="RECOVERY "+lvl+" — AGUARDANDO CONFIRMAÇÃO"; det=lot+" | request enviado à corretora"; level=1; return;
            case RECOVERY_CONFIRMED:
               head="RECOVERY "+lvl+" CONFIRMADO";
               det=lot+(gBasket.worstEntry>0.0?" @ "+DoubleToString(gBasket.worstEntry,_Digits):"");
               level=3; return;
            case RECOVERY_ORDER_REJECTED:
               head="RECOVERY "+lvl+" REJEITADO"; det=lot+" | "+gRecoveryRuntimeReason; level=2; return;
            default: break;
           }
        }

      ENUM_PROFIT_MANAGEMENT_MODE pm=(gContract.active?gContract.profitManagementMode:InpProfitManagementMode);
      bool anyTrail=(gMoneyTrailActive || gBasketDynamicTrailActive || gSingleDynamicTrailActive);

      // Estado observavel pre-grid: deixa claro que nenhuma ordem esta sendo enviada.
      if(!gProfitTargetReached && !anyTrail && gBasket.recoveryLevel<CfgMaxRecoveryLevels())
        {
         int nextLevel=gBasket.recoveryLevel+1;
         double baseNext=(gBasket.lastExecutedLot>0.0?gBasket.lastExecutedLot:InpInitialLot);
         double nextLot=NormalizeVolume(baseNext*CfgMultiplier());
         head="AGUARDANDO RECOVERY L"+IntegerToString(nextLevel);
         det="Faltam "+toGrid+" | Próximo lote "+DoubleToString(nextLot,2);
         level=(gBasket.basketProfit>=0.0?1:2);
         return;
        }
      if(pm==PROFIT_TARGET_TRAILING && gProfitTargetReached && anyTrail)
        {
         head ="RUNNER ATIVO - "+dirN;
         det  ="Lucro "+MoneyText(NetMoneyPnL())+"   Pico "+MoneyText(gPeakNetMoney)+
               "   Piso "+MoneyText(gMoneyFloor)+"   Broker "+LUMPRO_BrokerProfitProtectionStateText();
         level=3;
         return;
        }

      if(anyTrail)
        {
         head ="TRAILING DE LUCRO ATIVO - "+dirN;
         det  ="Lucro "+MoneyText(NetMoneyPnL())+"   Pico "+MoneyText(gPeakNetMoney)+
               "   Piso "+MoneyText(gMoneyFloor)+"   Broker "+LUMPRO_BrokerProfitProtectionStateText();
         level=3;
         return;
        }

      if(gBasket.positions>1)
        {
         head ="CESTO EM RECUPERACAO - "+dirN+"   NIVEL "+IntegerToString(gBasket.recoveryLevel)+
               "/"+IntegerToString(CfgMaxRecoveryLevels());
         det  ="Alvo em "+toTarget+"   Proximo grid em "+toGrid+"   "+
               DoubleToString(gBasket.totalVolume,2)+" lts";
         level=(gBasket.basketProfit>=0.0 ? 1 : 2);
         return;
        }

      head ="POSICAO ABERTA - "+dirN;
      if(CfgTrailUnit()==TRAIL_UNIT_MONEY)
        {
         double act=LUMPRO_PreTargetActivationMoney(false);
         double target=LUMPRO_ProfitTargetMoney(false);
         det="Lucro "+MoneyText(NetMoneyPnL())+"   Proteção ativa em "+MoneyText(act)+
             "   Meta "+MoneyText(target)+"   Grid em "+toGrid;
        }
      else
        {
         int toArm=(int)MathMax(0.0,InpTrailingActivationPoints-favorable);
         det="Alvo em "+toTarget+"   Trailing arma em "+PtsText((double)toArm)+"   Grid em "+toGrid;
        }
      level=(gBasket.basketProfit>=0.0 ? 3 : 1);
      return;
     }

   //--- 4. Flat: motivos de bloqueio, em ordem de precedencia real
   if(!gBasket.active && gUserEntryPause)
     {
      head ="PAUSADO PELO USUARIO";
      det  ="Entradas novas bloqueadas pelo botao do painel";
      level=2;
      return;
     }

   if(gDailyTargetLock)
     {
      head ="META DIARIA ATINGIDA";
      det  ="Liquido "+MoneyText(gDayNet)+" / alvo "+DoubleToString(InpDailyProfitTarget,2)+
            "   Sem novas entradas hoje";
      level=3;
      return;
     }

   if(IsEmergencyCooldownActive())
     {
      int rest=InpPostEmergencyCooldownSeconds-(int)(TimeCurrent()-gLastEmergencyExitTime);
      head ="PAUSA POS-STOP DE EMERGENCIA";
      det  ="Evitando reentrada no mesmo movimento   Libera em "+IntegerToString(rest)+"s";
      level=2;
      return;
     }

   string mktReason="";
   if(!IsMarketWindowAllowed(mktReason))
     {
      head ="JANELA DE MERCADO BLOQUEADA";
      det  ="Horario GMT dentro de "+InpBlackoutWindowsGMT+"   sem novas entradas";
      level=2;
      return;
     }

   string sessReason="";
   if(!IsSessionWindowAllowed(sessReason))
     {
      bool inSess=false; int fOpen=0,tClose=0;
      GetSessionBounds(inSess,fOpen,tClose);
      if(!inSess)
        {
         head ="MERCADO FECHADO";
         det  ="Fora da sessao de negociacao do simbolo";
        }
      else if(fOpen<InpBlockMinutesAfterOpen)
        {
         head ="ABERTURA DE SESSAO";
         det  ="Aguardando "+IntegerToString(InpBlockMinutesAfterOpen-fOpen)+
               " min   spread e gap ainda instaveis";
        }
      else
        {
         head ="FIM DE SESSAO PROXIMO";
         det  ="Fecha em "+IntegerToString(tClose)+" min   sem novas entradas";
        }
      level=2;
      return;
     }

   string nn="",nc=""; datetime nt=0;
   if(CfgNewsBlocksNewBasket() && IsNewsBlocked(nn,nc,nt))
     {
      head ="BLOQUEADO PARA NOVAS ENTRADAS — NOTÍCIA";
      det  =nc+" "+nn+"   "+TimeToString(nt,TIME_MINUTES)+
            "   janela -"+IntegerToString(InpMinutesBeforeNews)+"/+"+IntegerToString(InpMinutesAfterNews)+"min";
      level=2;
      return;
     }

   if(gLastOrderFailureTime>0 && (TimeCurrent()-gLastOrderFailureTime)<InpOrderFailureCooldownSeconds)
     {
      int rest=InpOrderFailureCooldownSeconds-(int)(TimeCurrent()-gLastOrderFailureTime);
      head ="COOLDOWN APOS FALHA DE ORDEM";
      det  ="Nao repetir envio rejeitado   Libera em "+IntegerToString(rest)+"s";
      level=2;
      return;
     }

   double atrNow=(ArraySize(gATR)>1 ? gATR[1] : 0.0);
   double sp=0.0,spPct=0.0;
   if(atrNow>0.0 && !IsSpreadAllowed(atrNow,sp,spPct))
     {
      head ="SPREAD ACIMA DO LIMITE";
      det  =DoubleToString(sp,0)+" pontos = "+DoubleToString(spPct,1)+"% do ATR   max "+
            DoubleToString(InpMaxSpreadATRPercent,1)+"%";
      level=2;
      return;
     }

   string awaitReason="";
   if(IsAwaitingOrderConfirmation(awaitReason))
     {
      head ="CONFIRMANDO ORDEM NO SERVIDOR";
      det  ="Aguardando o terminal registrar a posicao";
      level=1;
      return;
     }

   if(atrNow<=0.0)
     {
      head ="AGUARDANDO HISTÓRICO";
      det  ="Indicadores ainda sem barras suficientes";
      level=0;
      return;
     }

   //--- 4. Sem bloqueio: diagnostico da ultima vela fechada.
   if(!gSetupDiagnosisValid)
     {
      head="AGUARDANDO PRIMEIRA VELA FECHADA";
      det ="Motor pronto - proxima avaliacao no fechamento da vela M1";
      level=1;
      return;
     }
   head =gSetupHead;
   det  =gSetupDetail;
   level=gSetupLevel;
  }

//+------------------------------------------------------------------+
//| Construcao / destruicao                                           |
//+------------------------------------------------------------------+
void CreatePanel()
  {
   if(!InpShowPanel || gShuttingDown) return;
   gUIState=UI_BUILDING;
   bool target=gPanelMinimized;
   gPanelTransitionInProgress=true; gUILayoutGeneration++; gPanelForceRedraw=true;
   gPanelMinimized=false; UpdatePanel();
   gPanelMinimized=true; UpdatePanel();
   gPanelMinimized=target; gUIState=(target?UI_MINIMIZED:UI_ACTIVE);
   LUMPRO_ApplyPanelModeVisibility(); ChartRedraw(0);
   gPanelForceRedraw=false; gPanelTransitionInProgress=false; gPanelLayoutsPrebuilt=true;
   gPanelPostToggleValidationPending=true; gPanelPostToggleTargetMinimized=target; gPanelPostToggleTrigger="CREATE";
  }

void DeletePanel()
  {
   if(gUIState==UI_DESTROYED) return;
   LUMPRO_PurgePanelObjects();
   ChartRedraw(0);
  }

//+------------------------------------------------------------------+
//| UpdatePanel                                                       |
//+------------------------------------------------------------------+
void UpdatePanel()
  {
   if(gShuttingDown || gUIState==UI_SHUTTING_DOWN || gUIState==UI_DESTROYED || !InpShowPanel) return;
   const int X=InpPanelX,Y=InpPanelY,W=PANEL_W,L=X+12,R=X+W-12;

   if(gPanelMinimized)
     {
      PanelRect("MIN_PANEL_BG",X,Y,W,PANEL_H_MIN,gcBg,gcLine);
      PanelRect("MIN_HEADER_BG",X,Y,W,38,gcCardAlt,gcAccent);
      PanelText("MIN_TITLE",LUMPRO_PRODUCT_NAME,L,Y+5,12,gcTxt,FONT_UI_B,ANCHOR_LEFT_UPPER);
      PanelText("MIN_SUBTITLE",_Symbol+" | "+EnumToString((ENUM_TIMEFRAMES)_Period),L,Y+23,8,gcMuted,FONT_MONO,ANCHOR_LEFT_UPPER);
      PanelText("MIN_ONLINE",(gUserEntryPause?"OFFLINE/PAUSADO":"ONLINE"),R-38,Y+8,8,(gUserEntryPause?gcDown:gcUp),FONT_UI_B,ANCHOR_RIGHT_UPPER);
      PanelButton("MIN_TOGGLE","+",X+W-34,Y+7,22,22,10,gcTxt,gcAccent,gcCard);
      string mh="",md=""; int mlv=0; GetActivityStatus(mh,md,mlv);
      if(StringLen(mh)>62) mh=StringSubstr(mh,0,62);
      PanelText("MIN_STATUS",mh,L,Y+50,8,PanelLevelColor(mlv),FONT_UI_B,ANCHOR_LEFT_UPPER);
      return;
     }

   // Toggle de layout e' UI-only: nao executar trabalho pesado durante a transicao.
   if(!gPanelTransitionInProgress)
     {
      // Estatisticas sao caches; as rotinas possuem throttle e nao varrem historico por tick.
      RefreshDayStats();
      RefreshPeriodStats();
      CaptureMarketSnapshot();
     }

   string head="",det=""; int level=0;
   GetActivityStatus(head,det,level);
   color status=PanelLevelColor(level);
   int y=Y;

   // CABECALHO
   PanelRect("FULL_PANEL_BG",X,Y,W,PANEL_H_FULL,gcBg,gcAccent);
   PanelRect("FULL_HEADER_BG",X+5,y+5,W-10,48,gcCardAlt,gcLine);
   PanelText("FULL_TITLE",LUMPRO_PRODUCT_NAME,L,y+10,12,gcTxt,FONT_UI_B,ANCHOR_LEFT_UPPER);
   string mode=(bool)MQLInfoInteger(MQL_TESTER)?"TESTER":
               ((ENUM_ACCOUNT_TRADE_MODE)AccountInfoInteger(ACCOUNT_TRADE_MODE)==ACCOUNT_TRADE_MODE_REAL?"REAL":"DEMO");
   PanelText("FULL_SUBTITLE",_Symbol+" | "+EnumToString((ENUM_TIMEFRAMES)_Period)+" | RECOVERY ENGINE | "+mode,
             L,y+30,8,gcMuted,FONT_MONO,ANCHOR_LEFT_UPPER);
   PanelText("FULL_STATUS",(gUserEntryPause?"OFFLINE":"ONLINE"),R-44,y+13,8,(gUserEntryPause?gcDown:gcUp),FONT_UI_B,ANCHOR_RIGHT_UPPER);
   PanelButton("FULL_TOGGLE","-",X+W-34,y+12,22,22,10,gcTxt,gcAccent,gcCard);
   y+=58;

   // ESTADO OPERACIONAL
   PanelRect("P_STATE",X+5,y,W-10,62,gcCard,gcLine);
   PanelText("P_STATE_H","ESTADO OPERACIONAL  ●",L,y+6,9,status,FONT_UI_B,ANCHOR_LEFT_UPPER);
   if(StringLen(head)>78) head=StringSubstr(head,0,75)+"...";
   if(StringLen(det)>82) det=StringSubstr(det,0,79)+"...";
   PanelText("P_STATE_1",head,L,y+25,8,status,FONT_UI_B,ANCHOR_LEFT_UPPER);
   PanelText("P_STATE_2",det,L,y+43,8,gcTxt,FONT_UI,ANCHOR_LEFT_UPPER);
   y+=67;

   // NOTICIA EXTERNA
   PanelRect("P_NEWS",X+5,y,W-10,66,gcCard,gcLine);
   string newsStateUi=PanelExternalNewsDisplayStatePt();
   color newsColor=PanelExternalNewsColor();
   PanelText("P_NEWS_H","NOTÍCIA EXTERNA  ● "+newsStateUi,L,y+5,9,newsColor,FONT_UI_B,ANCHOR_LEFT_UPPER);
   string news=PanelExternalNewsSummaryPt();
   string newsHealth=PanelExternalNewsHealthPt();
   if(StringLen(news)>82) news=StringSubstr(news,0,79)+"...";
   if(StringLen(newsHealth)>82) newsHealth=StringSubstr(newsHealth,0,79)+"...";
   PanelText("P_NEWS_V",news,L,y+26,8,gcTxt,FONT_UI,ANCHOR_LEFT_UPPER);
   PanelText("P_NEWS_S",newsHealth,L,y+45,8,gcMuted,FONT_UI,ANCHOR_LEFT_UPPER);
   y+=71;

   // TENDENCIA / SPREAD / CONTEXTO
   int gap=5,c1=118,c2=118,c3=W-20-c1-c2-2*gap;
   int x1=X+5,x2=x1+c1+gap,x3=x2+c2+gap;
   PanelRect("P_TREND",x1,y,c1,70,gcCard,gcLine);
   PanelRect("P_SPREAD",x2,y,c2,70,gcCard,gcLine);
   PanelRect("P_CTX",x3,y,c3,70,gcCard,gcLine);
   PanelText("P_TREND_H","TENDÊNCIA",x1+7,y+5,9,gcAccent,FONT_UI_B,ANCHOR_LEFT_UPPER);
   string trendDirUi="—",trendConfirmUi="--";
   color trendDirColor=gcWarn,trendConfirmColor=gcMuted;
   LUMPRO_UITrendDisplay(trendDirUi,trendConfirmUi,trendDirColor,trendConfirmColor);
   PanelText("P_TREND_V","EMA200: "+trendDirUi,x1+7,y+27,8,trendDirColor,FONT_UI_B,ANCHOR_LEFT_UPPER);
   PanelText("P_TREND_C","C: "+trendConfirmUi,x1+7,y+48,8,trendConfirmColor,FONT_MONO,ANCHOR_LEFT_UPPER);
   PanelText("P_SPREAD_H","SPREAD",x2+7,y+5,9,gcAccent,FONT_UI_B,ANCHOR_LEFT_UPPER);
   PanelText("P_SPREAD_V",DoubleToString(gSnap.spreadPts,0)+" pts",x2+7,y+28,9,gcTxt,FONT_MONO,ANCHOR_LEFT_UPPER);
   PanelText("P_SPREAD_L","lim "+DoubleToString(InpMaxSpreadATRPercent,0)+"% ATR",x2+7,y+49,8,gcMuted,FONT_MONO,ANCHOR_LEFT_UPPER);
   PanelText("P_CTX_H","CONTEXTO LUMERA",x3+7,y+5,9,gcAccent,FONT_UI_B,ANCHOR_LEFT_UPPER);
   string ctx1="",ctx2="";
   if(gBasket.active && gProfitTargetReached)
     {
      ctx1="TARGET ATINGIDO";
      ctx2="Floor "+MoneyText(gMoneyFloor)+" | Runner ON";
     }
   else if(gBasket.active)
     {
      ctx1="BASKET "+(gBasket.direction==POSITION_TYPE_BUY?"BUY":"SELL")+" | REC L"+IntegerToString(gBasket.recoveryLevel);
      ctx2="Economic Net "+MoneyText(gLastNetMoneyPnL);
     }
   else
     {
      double bestLiq=MathMax(gSnap.liqBuyScore,gSnap.liqSellScore);
      string candidate=(gSnap.combBuy>gSnap.combSell?"COMPRA":(gSnap.combSell>gSnap.combBuy?"VENDA":"NEUTRA"));
      ctx1="LIQ "+DoubleToString(bestLiq,0)+" | FLOW "+LUMPRO_UISafeText(gSnap.flowSide,"NEUTRO");
      bool conflict=((candidate=="COMPRA" && gSnap.trendLabel=="VENDA") || (candidate=="VENDA" && gSnap.trendLabel=="COMPRA"));
      ctx2=(conflict?"CONFLITO COM TENDÊNCIA":"Score "+DoubleToString(MathMax(gSnap.combBuy,gSnap.combSell),0)+" | Tese "+candidate);
     }
   PanelText("P_CTX1",ctx1,x3+7,y+27,8,gcTxt,FONT_MONO,ANCHOR_LEFT_UPPER);
   PanelText("P_CTX2",ctx2,x3+7,y+48,7,gcMuted,FONT_MONO,ANCHOR_LEFT_UPPER);
   y+=75;

   // CALENDARIO ECONOMICO - autoridade operacional + proximo evento informativo.
   string calState=LUMPRO_CalendarOperationalState();
   string calDetail=LUMPRO_CalendarDetailText();
   color calColor=gcUp;
   if(calState=="BLOQUEADO") calColor=gcDown;
   else if(calState=="PÓS-NOTÍCIA" || calState=="ATENÇÃO") calColor=gcWarn;
   else if(calState=="INDISPONÍVEL") calColor=gcDown;
   else if(calState=="DESATIVADO") calColor=gcMuted;
   PanelRect("P_CAL",X+5,y,W-10,53,gcCard,gcLine);
   PanelText("P_CAL_H","CALENDÁRIO ECONÔMICO  ●",L,y+5,9,calColor,FONT_UI_B,ANCHOR_LEFT_UPPER);
   PanelText("P_CAL_V",calState,R,y+5,8,calColor,FONT_UI_B,ANCHOR_RIGHT_UPPER);
   if(StringLen(calDetail)>78) calDetail=StringSubstr(calDetail,0,75)+"...";
   PanelText("P_CAL_D",calDetail,L,y+29,8,gcTxt,FONT_UI,ANCHOR_LEFT_UPPER);
   y+=58;

   // GESTAO DA CONTA / METAS E ASSERTIVIDADE
   int col=(W-15)/2;
   PanelRect("P_GEST",X+5,y,col,150,gcCard,gcLine);
   PanelRect("P_META",X+10+col,y,col,150,gcCard,gcLine);

   PanelText("P_GEST_H","GESTÃO DA CONTA",L,y+5,9,gcAccent,FONT_UI_B,ANCHOR_LEFT_UPPER);
   bool lossUi=(gContract.active?gContract.lossManagementEnabled:InpLossManagementEnabled);
   bool dailyUi=(gContract.active?gContract.dailyLossEnabled:InpDailyLossEnabled);
   bool emergencyUi=(gContract.active?gContract.emergencyProtectionEnabled:InpEmergencyProtectionEnabled);
   string dailyLossUi=(!dailyUi ? "OFF" : (!lossUi ? "INATIVO" : "ON"));
   PanelText("P_G1","Perda: "+(lossUi?"ON":"OFF"),L,y+26,8,(lossUi?gcWarn:gcMuted),FONT_MONO,ANCHOR_LEFT_UPPER);
   PanelText("P_G2","Limite Diário: "+dailyLossUi,L,y+43,8,(DailyLossAuthorityActive()?gcWarn:gcMuted),FONT_MONO,ANCHOR_LEFT_UPPER);
   PanelText("P_G3","Emergência: "+(emergencyUi?"ON":"OFF"),L,y+60,8,(emergencyUi?gcWarn:gcMuted),FONT_MONO,ANCHOR_LEFT_UPPER);
   PanelText("P_G4","Lucro: "+LUMPRO_ProfitModeText(),L,y+77,8,gcTxt,FONT_MONO,ANCHOR_LEFT_UPPER);

   ENUM_PROFIT_MANAGEMENT_MODE profitUi=(gContract.active?gContract.profitManagementMode:InpProfitManagementMode);
   double targetUi=LUMPRO_ProfitTargetMoney(LUMPRO_IsBasketLifecycle());
   string g5="",g6="",g7="";
   if(profitUi==PROFIT_TARGET_TRAILING)
     {
      if(!gProfitTargetReached)
         g5="Target: "+MoneyText(targetUi)+" | Runner: AGUARDANDO";
      else
        {
         bool brokerValid=(gBrokerProfitProtectionState==BROKER_PROFIT_CONFIRMED && gLastBrokerProtectedFloor+0.01>=gMoneyFloor);
         bool softwareValid=(gMoneyTrailActive && gMoneyFloor>0.0 && gEconomicLedger.active);
         g5="Target: ATINGIDO | Runner: ATIVO";
         if(brokerValid || softwareValid)
            g5+=" | Piso "+MoneyText(gMoneyFloor);
        }
     }
   else
      g5="Estado: "+LUMPRO_ProfitProtectionStateText();

   int nextLevel=(gBasket.active?gBasket.recoveryLevel+1:1);
   double baseNext=(gBasket.active && gBasket.lastExecutedLot>0.0?gBasket.lastExecutedLot:InpInitialLot);
   double nextLot=NormalizeVolume(baseNext*CfgMultiplier());
   g6="Recovery: L"+IntegerToString(gBasket.recoveryLevel)+" / "+IntegerToString(CfgMaxRecoveryLevels());
   if(gBasket.active && gBasket.recoveryLevel<CfgMaxRecoveryLevels())
      g6+=" | Próximo: L"+IntegerToString(nextLevel)+" "+DoubleToString(nextLot,2);

   string gridTxt=(CfgGridMode()==RECOVERY_GRID_FIXED ?
                   "Grid: FIXO "+IntegerToString(CfgGridDistancePoints())+" pts" :
                   "Grid: ATR x"+DoubleToString(CfgGridATRMultiplier(),2));
   string marginPolicy=(CfgMinMarginLevelPct()<=0.0?"AUTO":DoubleToString(CfgMinMarginLevelPct(),0)+"%");
   g7=gridTxt+" | Margem: "+marginPolicy;

   PanelText("P_G5",g5,L,y+94,7,(gProfitTargetReached?gcUp:gcMuted),FONT_MONO,ANCHOR_LEFT_UPPER);
   PanelText("P_G6",g6,L,y+111,7,gcTxt,FONT_MONO,ANCHOR_LEFT_UPPER);
   PanelText("P_G7",g7,L,y+128,7,gcMuted,FONT_MONO,ANCHOR_LEFT_UPPER);

   int mx=X+17+col;
   double winRate=(gBasketsToday>0?(double)gBasketWinsToday/(double)gBasketsToday*100.0:0.0);
   PanelText("P_META_H","METAS / ASSERTIVIDADE",mx,y+5,9,gcAccent,FONT_UI_B,ANCHOR_LEFT_UPPER);
   PanelText("P_M1","Meta Diária: "+MoneyText(InpDailyProfitTarget),mx,y+26,8,gcTxt,FONT_MONO,ANCHOR_LEFT_UPPER);
   PanelText("P_M2","Lucro Hoje: "+MoneyText(gPerfProfitToday),mx,y+43,8,PanelPLColor(gPerfProfitToday),FONT_MONO,ANCHOR_LEFT_UPPER);
   PanelText("P_M3","Lucro Semana: "+MoneyText(gPerfProfitWeek),mx,y+60,8,PanelPLColor(gPerfProfitWeek),FONT_MONO,ANCHOR_LEFT_UPPER);
   PanelText("P_M4","Lucro Mês: "+MoneyText(gPerfProfitMonth),mx,y+77,8,PanelPLColor(gPerfProfitMonth),FONT_MONO,ANCHOR_LEFT_UPPER);
   PanelText("P_M5","Lucro Ano: "+MoneyText(gPerfProfitYear),mx,y+94,8,PanelPLColor(gPerfProfitYear),FONT_MONO,ANCHOR_LEFT_UPPER);
   PanelText("P_M6","Operações: H "+IntegerToString(gBasketsToday)+" | S "+IntegerToString(gBasketsWeek)+" | M "+IntegerToString(gBasketsMonth)+" | A "+IntegerToString(gBasketsYear),
             mx,y+111,7,gcTxt,FONT_MONO,ANCHOR_LEFT_UPPER);
   PanelText("P_M7","Assertividade Hoje: "+DoubleToString(winRate,1)+"%",mx,y+128,8,gcMuted,FONT_MONO,ANCHOR_LEFT_UPPER);
   PanelText("P_M8","",mx,y+143,7,gcMuted,FONT_MONO,ANCHOR_LEFT_UPPER);
   y+=155;

   // DIAGNOSTICO / OUTRAS INFORMACOES
   PanelRect("P_DIAG",X+5,y,W-10,168,gcCard,gcLine);
   PanelText("P_DIAG_H","DIAGNÓSTICO / OUTRAS INFORMAÇÕES",L,y+5,9,gcAccent,FONT_UI_B,ANCHOR_LEFT_UPPER);
   if(gBasket.active)
     {
      double economicRealized=gEconomicLedger.realizedProfit+gEconomicLedger.realizedCommission+gEconomicLedger.realizedFees+gEconomicLedger.realizedSwap;
      double economicOpen=gEconomicLedger.openProjectedProfit+gEconomicLedger.openProjectedSwap;
      double curMargin=AccountInfoDouble(ACCOUNT_MARGIN);
      double curFree=AccountInfoDouble(ACCOUNT_MARGIN_FREE);
      double curML=AccountInfoDouble(ACCOUNT_MARGIN_LEVEL);
      string oc=(gLastOrderCheckBool?"OK":"N/R");
      if(gLastOrderCheckRetcode>0) oc+=" "+IntegerToString((int)gLastOrderCheckRetcode);
      if(gLastOrderCheckComment!="") oc+=" "+LUMPRO_UISafeText(gLastOrderCheckComment,"sem comentário");
      if(StringLen(oc)>48) oc=StringSubstr(oc,0,45)+"...";

      PanelText("P_D1","Cesto #"+StringFormat("%I64u",gBasket.basketId)+" | "+IntegerToString(gBasket.positions)+" pernas | "+DoubleToString(gBasket.totalVolume,2)+" lot",
                L,y+25,8,gcTxt,FONT_MONO,ANCHOR_LEFT_UPPER);
      PanelText("P_D2","Economic Net: "+MoneyText(gEconomicLedger.economicNet)+" | Realizado "+MoneyText(economicRealized)+" | Aberto "+MoneyText(economicOpen),
                L,y+42,8,PanelPLColor(gEconomicLedger.economicNet),FONT_MONO,ANCHOR_LEFT_UPPER);
      PanelText("P_D3","Custos proj: "+MoneyText(gEconomicLedger.openProjectedCosts)+" | Recovery "+LUMPRO_RecoveryRuntimeStateText(gRecoveryRuntimeState),
                L,y+59,7,gcTxt,FONT_MONO,ANCHOR_LEFT_UPPER);
      PanelText("P_D4","Margem atual "+DoubleToString(curMargin,2)+" | Free "+DoubleToString(curFree,2)+" | Incr "+DoubleToString(gIncrementalMargin,2),
                L,y+76,7,gcTxt,FONT_MONO,ANCHOR_LEFT_UPPER);
      PanelText("P_D5","Margem proj "+DoubleToString(gLastLocalProjectedMargin,2)+" | Free proj "+DoubleToString(gProjectedFreeMargin,2)+" | ML "+DoubleToString(curML,0)+"%→"+DoubleToString(gLastLocalProjectedMarginLevel,0)+"%",
                L,y+93,7,gcTxt,FONT_MONO,ANCHOR_LEFT_UPPER);
      PanelText("P_D6","OrderCheck: "+oc+" | MinML "+(CfgMinMarginLevelPct()<=0.0?"AUTO":DoubleToString(CfgMinMarginLevelPct(),0)+"%"),
                L,y+110,7,gcMuted,FONT_MONO,ANCHOR_LEFT_UPPER);
      PanelText("P_D7","LIQ C "+DoubleToString(gSnap.liqBuyScore,0)+" / V "+DoubleToString(gSnap.liqSellScore,0)+" | FLOW C "+DoubleToString(gSnap.flowBuy,0)+" / V "+DoubleToString(gSnap.flowSell,0),
                L,y+127,7,gcTxt,FONT_MONO,ANCHOR_LEFT_UPPER);
      PanelText("P_D8","Combined C "+DoubleToString(gSnap.combBuy,0)+" / V "+DoubleToString(gSnap.combSell,0)+" | bar "+TimeToString(gSnap.bar,TIME_MINUTES)+" | Tese "+PanelRecoveryThesisPt(),
                L,y+144,7,gcMuted,FONT_MONO,ANCHOR_LEFT_UPPER);
      PanelText("P_D9","Config "+gCurrentConfigHash+" | Run "+gRunID,L,y+159,7,gcMuted,FONT_MONO,ANCHOR_LEFT_UPPER);
     }
   else
     {
      string lastEval=(gSetupDiagnosisValid && gSetupDiagnosisBar>0?TimeToString(gSetupDiagnosisBar,TIME_MINUTES):"--:--");
      PanelText("P_D1","Exposição: "+(gLastPrimaryBlockReason==""?"PRONTA":gLastPrimaryBlockReason),
                L,y+25,8,(gLastPrimaryBlockReason==""?gcUp:gcWarn),FONT_MONO,ANCHOR_LEFT_UPPER);
      PanelText("P_D2","Última avaliação: "+lastEval+" | "+gSetupDiagnosisCode,L,y+42,8,gcTxt,FONT_MONO,ANCHOR_LEFT_UPPER);
      PanelText("P_D3","Fluxo: C "+DoubleToString(gSnap.flowBuy,0)+" / V "+DoubleToString(gSnap.flowSell,0)+" | mínimo "+DoubleToString(InpMinFlowScore,0),
                L,y+59,8,gcTxt,FONT_MONO,ANCHOR_LEFT_UPPER);
      PanelText("P_D4","Liquidez: C "+DoubleToString(gSnap.liqBuyScore,0)+" / V "+DoubleToString(gSnap.liqSellScore,0),L,y+76,8,gcTxt,FONT_MONO,ANCHOR_LEFT_UPPER);
      PanelText("P_D5","Combined: C "+DoubleToString(gSnap.combBuy,0)+" / V "+DoubleToString(gSnap.combSell,0)+" | Tendência "+gSnap.trendLabel,
                L,y+93,8,gcTxt,FONT_MONO,ANCHOR_LEFT_UPPER);
      PanelText("P_D6","Margem: "+(InpMinMarginLevelPct<=0.0?"AUTO / BROKER":"Min "+DoubleToString(InpMinMarginLevelPct,0)+"%")+" | Free "+DoubleToString(AccountInfoDouble(ACCOUNT_MARGIN_FREE),2),
                L,y+110,7,gcMuted,FONT_MONO,ANCHOR_LEFT_UPPER);
      PanelText("P_D7","Persistência: "+PanelPersistencePt()+" | Setup "+gSetupDiagnosisCode,L,y+127,7,gcMuted,FONT_MONO,ANCHOR_LEFT_UPPER);
      PanelText("P_D8","",L,y+144,7,gcMuted,FONT_MONO,ANCHOR_LEFT_UPPER);
      PanelText("P_D9","Config "+gCurrentConfigHash+" | Run "+gRunID,L,y+159,7,gcMuted,FONT_MONO,ANCHOR_LEFT_UPPER);
     }
   y+=173;

   // HORARIOS / CONTA
   PanelRect("P_FOOT",X+5,y,W-10,32,gcCard,gcLine);
   datetime srv=TimeTradeServer(); if(srv<=0) srv=TimeCurrent();
   PanelText("P_CLOCK","Broker "+TimeToString(srv,TIME_SECONDS)+" | Local "+TimeToString(TimeLocal(),TIME_SECONDS),
             L,y+8,8,gcMuted,FONT_MONO,ANCHOR_LEFT_UPPER);
   PanelText("P_ACC","Balance "+DoubleToString(AccountInfoDouble(ACCOUNT_BALANCE),2)+
             " | Equity "+DoubleToString(AccountInfoDouble(ACCOUNT_EQUITY),2),
             R,y+8,8,gcTxt,FONT_MONO,ANCHOR_RIGHT_UPPER);
   y+=37;

   // RODAPE - tres botoes + autoridade ON/OFF
   int bw=112,bh=27,bx=X+8;
   PanelButton("BTN_PAUSE",gUserEntryPause?"RETOMAR":"PAUSAR",bx,y,bw,bh,8,gcTxt,gcAccent,gcAccentDk);
   bx+=bw+6;
   string csvLabel="CSV";
   if(gCsvExportJobPending || gCsvExportJobActive) csvLabel=(gBasket.active?"CSV AGUARDANDO...":"EXPORTANDO...");
   else if(gCsvBtnFeedback!="" && gCsvBtnUntil>=TimeCurrent()) csvLabel=gCsvBtnFeedback;
   else if(gCsvBtnUntil>0 && gCsvBtnUntil<TimeCurrent()) { gCsvBtnFeedback=""; gCsvBtnUntil=0; }
   PanelButton("BTN_CSV",csvLabel,bx,y,bw,bh,8,gcTxt,gcWarn,gcCardAlt);
   bx+=bw+6;
   string cacheLabel=(gCacheMaintenanceRequested?(gBasket.active?"AGUARDANDO...":"ATUALIZANDO..."):"ATUALIZAR DADOS");
   PanelButton("BTN_CACHE",cacheLabel,bx,y,bw+20,bh,8,gcTxt,gcAccent,gcCardAlt);
   PanelButton("BTN_ONOFF",gUserEntryPause?"OFF":"ON",X+W-58,y,46,bh,8,gcTxt,(gUserEntryPause?gcDown:gcUp),gcCardAlt);
  }

//+------------------------------------------------------------------+
//| End of file                                                      |
//+------------------------------------------------------------------+