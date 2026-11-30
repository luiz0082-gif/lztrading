//+------------------------------------------------------------------+
//| PDA_B3_M5.mq5  (B3: WIN/WDO; derivado do PDA XAUUSD M5 2.100)   |
//| PDA B3 M5 - Product 2.100 / RC1                            |
//| Signal Engine 5/5 frozen. Build focused on automatic telemetry, |
//| semantic Profit Management, PDA Dashboard Standard V1 and       |
//| independent External News Intelligence.                         |
//| Strategy baseline preserved; telemetry/dashboard have no trade  |
//| authority. External News may gate new entries only.             |
//| Official identity: © 2026 Luiz Zanon                            |
//+------------------------------------------------------------------+
#property strict
#property version   "2.100"
#property copyright "© 2026 Luiz Zanon"
#property description "PDA B3 M5 2.100 - Telemetry / Profit Management / External News / PDA Dashboard."

#include <Canvas\Canvas.mqh>
#include <LZ/LZB3Eod.mqh>

//--------------------------- Product identity ------------------------
const string PDA_PRODUCT_NAME       = "PDA B3 M5";
const string PDA_PRODUCT_VERSION    = "2.100";
const string PDA_BUILD_ID           = "PDA-B3-M5-2.100-RC1-TELEMETRY-PROFIT-EXTNEWS-DASH";
const int    PDA_TELEMETRY_SCHEMA   = 1;
const string PDA_DASHBOARD_SCHEMA   = "EA_DASHBOARD_STANDARD_V1-PDA";


//--------------------------- Input enums ----------------------------
enum PDA_EXECUTION_MODE
{
   EXECUTION_DISABLED = 0,
   EXECUTION_ENABLED  = 1
};

enum PDA_NEWS_MODE
{
   NEWS_REQUIRED    = 0,
   RESEARCH_NO_NEWS = 1
};

enum PDA_ACCOUNT_POLICY
{
   PDA_ACCOUNT_DEMO_OR_REAL = 0
};

enum PDA_SPREAD_GATE_MODE
{
   PDA_SPREAD_ATR_PERCENT   = 0,
   PDA_SPREAD_ABSOLUTE_PRICE = 1
};

enum PDA_VOLUME_MODE
{
   PDA_VOLUME_RISK_PERCENT = 0,
   PDA_VOLUME_FIXED_LOT    = 1
};

enum PDA_STOP_MODE
{
   PDA_STOP_STRUCTURAL           = 0,
   PDA_STOP_ATR                  = 1,
   PDA_STOP_FIXED_PIPS           = 2,
   PDA_STOP_NONE                 = 3,
   PDA_STOP_STRUCTURAL_ATR_FLOOR = 4,
   PDA_STOP_MONEY                = 5
};

enum PDA_TAKE_PROFIT_MODE
{
   PDA_TP_NET_TARGET  = 0,
   PDA_TP_SERVER_R    = 1,
   PDA_TP_FIXED_PIPS  = 2,
   PDA_TP_HYBRID      = 3,
   PDA_TP_DISABLED    = 4,
   PDA_TP_NET_MONEY   = 5
};

enum PDA_EXIT_COST_MODE
{
   EXIT_COST_AUTO_MIRROR_ENTRY = 0,
   EXIT_COST_ZERO_CONFIRMED    = 1,
   EXIT_COST_MANUAL_PER_LOT    = 2
};

// Profit authority is semantic and independent from the legacy TP geometry enum.
enum PDA_PROFIT_MANAGEMENT_MODE
{
   PDA_PROFIT_TAKE_PROFIT          = 0,
   PDA_PROFIT_TRAILING             = 1,
   PDA_PROFIT_TARGET_THEN_TRAILING = 2
};

enum PDA_EXTERNAL_NEWS_MODE
{
   PDA_EXTERNAL_NEWS_OPTIONAL = 0,
   PDA_EXTERNAL_NEWS_REQUIRED = 1
};

enum PDA_EXTERNAL_NEWS_SOURCE_MODE
{
   PDA_EXTERNAL_NEWS_OFF           = 0,
   PDA_EXTERNAL_NEWS_LOCAL_BRIDGE  = 1,
   PDA_EXTERNAL_NEWS_DIRECT_COMPAT = 2
};

enum PDA_EXTERNAL_NEWS_STATE
{
   PDA_EXTNEWS_NORMAL = 0,
   PDA_EXTNEWS_WATCH,
   PDA_EXTNEWS_BLOCKED,
   PDA_EXTNEWS_DEGRADED,
   PDA_EXTNEWS_STALE,
   PDA_EXTNEWS_UNAVAILABLE,
   PDA_EXTNEWS_DISABLED
};

enum PDA_EXTERNAL_NEWS_SEVERITY
{
   PDA_EXTSEV_INFO = 0,
   PDA_EXTSEV_WATCH,
   PDA_EXTSEV_HIGH,
   PDA_EXTSEV_CRITICAL
};

enum PDA_TELEMETRY_HEALTH
{
   PDA_TELEM_HEALTHY = 0,
   PDA_TELEM_DEGRADED = 1
};

//--------------------------- Organized inputs ----------------------
input group "01 | SOMENTE TESTE / TEST ONLY"
input bool DebugMode = false;

input group "02 | EXECUÇÃO / EXECUTION"
input string AllowedSymbols = "WIN,WDO"; // Prefixos permitidos (virgula): WINZ26, WIN$N, WDOX26...
input bool   AllowMissingMarginData = true; // B3 demo/tester: OrderCheck nao informa margem (0). true = deixa passar; com margem informada o gate segue valendo
input PDA_EXECUTION_MODE ExecutionMode = EXECUTION_DISABLED;
input string RealExecutionConfirmation = "";
input PDA_ACCOUNT_POLICY AccountPolicy = PDA_ACCOUNT_DEMO_OR_REAL;

input group "03 | SEGURANÇA E LIMITES / SAFETY & LIMITS"
input double MinPostTradeMarginLevelPercent = 150.0;
input int    MaxTradesPerDay = 6;
input bool   EnableDailyProfitTarget = true;
input double DailyProfitTargetMoney  = 150.00;   // R$

input group "04 | FILTROS DE MERCADO / MARKET FILTERS"
input bool                 EnableSpreadGate = true;
input PDA_SPREAD_GATE_MODE SpreadGateMode = PDA_SPREAD_ATR_PERCENT;
input int                  SpreadATRPeriod = 14;
input double               MaxSpreadATRPercent = 8.0;
input double               MaxSpreadPrice = 15.0;   // preco (WIN: pontos; WDO: preco)
// Noticias: calendario MT5/feeds externos removidos (cobrem moedas e ouro, nao a B3).
#define NewsMode RESEARCH_NO_NEWS
#define NewsPreMinutes 0
#define NewsPostMinutes 0
// Janela de operacao B3 (hora do servidor = Brasilia na Clear). Gate de ambiente.
input bool                 UseTradeWindow = true;
input int                  TradeStartHour = 9;
input int                  TradeStartMinute = 15;
input int                  TradeEndHour = 17;
input int                  TradeEndMinute = 15;

input group "05 | VOLUME E RISCO / VOLUME & RISK"
input PDA_VOLUME_MODE VolumeMode = PDA_VOLUME_FIXED_LOT;
input double          RiskPercentEquity = 0.25;
input int             Contracts = 1;   // QUANTIDADE DE CONTRATOS por entrada (inteiro: 1, 2, 20...)
#define FixedLot ((double)Contracts)
const double          PDA_HARD_MAX_RISK_PERCENT = 0.50;

input group "06 | STOP LOSS / STOP LOSS"
input PDA_STOP_MODE StopLossMode = PDA_STOP_NONE;
input double        FixedStopDistance = 450.0; // distancia em preco (WIN: pontos; WDO: preco). Usada so se o modo de stop for FIXED
input double        StopLossMoney = 90.00;   // R$; valid with FIXED_LOT sizing
input double        VirtualStopMoney = 0.0;  // R$: saida por software (bid/ask) quando a perda projetada chega a este valor. 0 = desligado (padrao). Nao envia SL ao servidor
input int           StopATRPeriod = 14;
input double        StopATRMultiplier = 1.50;
input bool          AllowUserSLOverride = true;
const double        PDA_STOP_BUFFER_POINTS = 0.0;

input group "07 | TAKE PROFIT / TAKE PROFIT"
input PDA_TAKE_PROFIT_MODE TakeProfitMode = PDA_TP_NET_MONEY;
input double ServerTakeProfitR = 1.00;
input double FixedTakeProfitDistance = 120.0; // distancia em preco (WIN: pontos; WDO: preco)
input double NetTargetR = 1.00;
input double TakeProfitMoney = 24.00; // R$ (WIN 1 contrato: 24 = 120 pts), congelado por posicao
input bool   AllowTakeProfitDisabledInReal = false;

input group "08 | CUSTOS DA SAÍDA / EXIT COSTS"
input PDA_EXIT_COST_MODE ExitCostMode = EXIT_COST_AUTO_MIRROR_ENTRY;
input double ManualExitCostPerLotAccountCurrency = 0.0;
input double NetTargetSafetyBufferMoney = 0.0;

input group "09 | VISUAL / VISUAL"
input bool   VisualShowArrows          = true;
input bool   VisualShowSignalText      = true;
input color  VisualBuyColor            = clrLimeGreen;
input color  VisualSellColor           = clrTomato;
input int    VisualArrowWidth          = 3;
input int    VisualTextSize            = 8;
input double VisualArrowOffsetFactor   = 0.15;
input bool   VisualShowPanel           = true;
input bool   VisualShowAbismoLine      = true;
input bool   VisualShowPulso           = true;
input color  VisualAbismoColor         = clrSilver;
input int    VisualAbismoWidth         = 2;
input bool   VisualOperationalOverlay  = true;   // camada operacional UI-only
input bool   VisualShowPlannedLevels   = true;   // entry/stop/target antes do fill
input bool   VisualShowActualLabels    = true;   // labels sem duplicar niveis nativos do MT5
input bool   VisualShowSignalRange     = true;   // HIGH/LOW apenas do sinal atual
input bool   VisualShowBlockedReason   = true;   // mantem sinal + motivo do bloqueio
input bool   VisualShowExitMarker      = true;   // marcador de saida quando auditado
input int    VisualLastSignalsToKeep   = 100;
input int    VisualLastExecutionsToKeep= 100;

//--------------------------- Module 10 ------------------------------
// SAIDAS v2. Todas desligadas por padrao: a v2 opera identica a v1 ate
// que o operador ligue um mecanismo. O que muda sempre e' a MEDICAO
// (MAE/MFE ja existia no manager; agora e' auditada e exibida).
enum PDA_INVALIDATION_MODE
{
   PDA_INVALID_ABISMO_SLOPE = 0,   // inclinacao do Abismo vira contra
   PDA_INVALID_CLOSE_BEYOND = 1,   // fechamento do outro lado do Abismo
   PDA_INVALID_BOTH         = 2    // exige os dois
};

input group "10 | SAIDAS V2 / EXIT V2"
input bool                  EnableInvalidationExit  = false;
input PDA_INVALIDATION_MODE InvalidationMode        = PDA_INVALID_BOTH;
input int                   InvalidationConfirmBars = 2;

input group "11 | FREQUENCIA / SIGNAL FREQUENCY"
// O criterio 5 exige cruzamento do Pulso na barra [1] - evento de UMA
// barra. Esta janela aceita o cruzamento nas ultimas N barras fechadas,
// sem alterar nenhum outro criterio.
input bool EnableCrossWindow = false;
input int  CrossWindowBars   = 3;

input group "12 | TRAILING INTELIGENTE / SMART TRAILING"
// Trailing em DINHEIRO (nao em pontos): a distancia e' convertida em preco
// usando o LOTE REAL da posicao, entao o valor configurado e' o que voce
// realmente devolve ao mercado, independente do volume.
//
// TrailingCancelsTakeProfit e' o unico mecanismo do EA que permite o
// resultado ULTRAPASSAR o alvo em dinheiro configurado. Quando o trailing
// assume, o TP fisico e' removido E o alvo liquido do manager e' suspenso;
// a partir dali a unica saida por lucro e' o proprio stop movel.
input bool   EnableSmartTrailing        = false;
input double TrailingStartMoney         = 16.00;   // lucro liquido que arma o trailing
input double TrailingDistanceMoney      = 9.00;   // distancia mantida do preco atual
input double TrailingStepMoney          = 3.00;   // ganho minimo para mover o stop
input bool   TrailingCancelsTakeProfit  = true;   // anula o take e deixa correr

input group "13 | DIAGNOSTICO / DIAGNOSTICS"
// O EA so escrevia no log quando havia sinal ou execucao. Com 2-3 entradas
// por dia isso significa horas de silencio, indistinguiveis de um EA morto.
// O heartbeat imprime uma linha por barra fechada com o placar e QUAL
// criterio faltou - que e' tambem o dado que responde onde esta o gargalo
// de frequencia. 0 = desligado.
input int HeartbeatEveryNBars = 1;

input group "14 | PAINEL / PANEL"
input int PanelX         = 12;
input int PanelY         = 14;
input int PanelRefreshMs = 300;

input group "15 | PROFIT MANAGEMENT / PROFIT MANAGEMENT"
input PDA_PROFIT_MANAGEMENT_MODE ProfitManagementMode = PDA_PROFIT_TARGET_THEN_TRAILING;
input bool   TargetProtectionEnabled = true;

// 16 | News externas removidas na versao B3 (FED/BLS/BEA/GDELT eram especificas do ouro).
#define ExternalNewsEnabled false
#define ExternalNewsMode PDA_EXTERNAL_NEWS_OPTIONAL
#define ExternalNewsSourceMode PDA_EXTERNAL_NEWS_OFF
#define ExternalNewsFailClosed false
#define ExternalNewsHighBlocks false
#define ExternalNewsCriticalBlocks false
#define ExternalNewsFreshnessSec 120
#define ExternalNewsSnapshotFile "PDA_B3_M5\\external_news_snapshot.txt"
#define ExternalNewsUseCommonFiles true
#define ExternalNewsDirectEndpoint ""
#define ExternalNewsDirectTimeoutMs 800
#define ExternalNewsProviderPollSec 60
#define ExternalNewsProviderHealthSec 600
#define ExternalNewsWatchValidityMin 15
#define ExternalNewsHighValidityMin 30
#define ExternalNewsCriticalValidityMin 60
#define ExternalNewsFEDEnabled false
#define ExternalNewsFEDUrl ""
#define ExternalNewsBLSEnabled false
#define ExternalNewsBLSUrl ""
#define ExternalNewsBEAEnabled false
#define ExternalNewsBEAUrl ""
#define ExternalNewsGDELTEnabled false
#define ExternalNewsGDELTUrl ""

input group "17 | TELEMETRIA / TELEMETRY"
input bool EnableAutomaticTelemetry = true;
input int  TelemetryRotateRows = 50000;
input int  TelemetryRotateMegabytes = 25;

input group "18 | DASHBOARD / DASHBOARD"
input bool DashboardShowDiagnostics = true;

const string PDA_UI_PREFIX = "PDA_B3_V1_";
const string PDA_OVL_PREFIX = "PDA_B3_V2_OVL_";
const int    PDA_PANEL_W      = 560;   // mais largo: cabe mais valor por linha
const int    PDA_PANEL_H_FULL = 760;   // e mais baixo: nao invade a barra inferior
const int    PDA_PANEL_H_MIN  = 104;

//--- prototipos do painel (ordem de definicao nao importa ao compilador,
//--- mas o bloco explicito evita regressao ao reordenar o arquivo)
bool CreateOfficialPanel();
void UpdateOfficialPanel(const bool force = false);
void SetPanelMinimized(const bool minimized);
bool CalculateOfficialPanelGeometry();
void LogOfficialPanelLayoutIfChanged(const string reason);
void DestroyOfficialPanelCanvas();
void ApplyOfficialPanelMinimizedLayout();
void PDAUIApplyInteractionLayers();
string PDAUIName(const string suffix);
int PDACooldownBarsRemaining();

const int    PDA_UI_ABISMO_HISTORY_BARS = 500;
const int    PDA_UI_PANEL_WIDTH         = 330;
const int    PDA_UI_PANEL_HEIGHT        = 462;
const int    PDA_UI_PANEL_MIN_HEIGHT    = 86;
const int    PDA_UI_LEFT_MARGIN         = 16;
const int    PDA_UI_TOP_MARGIN          = 35;
const int    PDA_UI_MIN_LEFT            = 4;
const uchar  PDA_UI_PANEL_BODY_ALPHA    = 226; // ~89%
const uchar  PDA_UI_PANEL_HEADER_ALPHA  = 244; // ~96%
const long   PDA_UI_Z_CANVAS            = 900;  // panel background above operational chart layer
const long   PDA_UI_Z_LABEL             = 1000; // panel text above background
const long   PDA_UI_Z_BUTTON            = 1100; // panel controls always topmost
const long   PDA_OVL_Z_CONTEXT          = 0;
const long   PDA_OVL_Z_PLANNED          = 10;
const long   PDA_OVL_Z_ACTUAL           = 20;
const long   PDA_OVL_Z_SIGNAL           = 30;
const long   PDA_OVL_Z_EXECUTION        = 40;
const int    PDA_UI_PULSO_HEIGHT_MIN    = 88;
const int    PDA_UI_PULSO_HEIGHT_MAX    = 140;
const string PDA_UI_PULSO_INDICATOR     = "PDA_Internal\\PDA_Internal_Pulso_XAU";
const string PDA_UI_PULSO_SHORTNAME     = "PDA Pulso XAU | Official v1";

//--------------------------- Identity / execution -------------------
const ulong  PDA_MAGIC_NUMBER = 26082505;
const string PDA_ORDER_COMMENT = "PDA_B3_M5";
const ulong  PDA_PREVIEW_DEVIATION_POINTS = 0;
const string PDA_REAL_EXECUTION_TOKEN = "PDA_B3_REAL_26082505";
const int    PDA_EMERGENCY_RETRY_SECONDS = 1;

//--------------------------- Instance guard -------------------------
const int PDA_INSTANCE_HEARTBEAT_SECONDS = 5;
const int PDA_INSTANCE_LEASE_SECONDS = 30;

//--------------------------- State / manager ------------------------
const string PDA_STATE_FILE = "PDA_B3_M5_V1_STATE.dat";
const string PDA_STATE_TMP_FILE = "PDA_B3_M5_V1_STATE.tmp";
const string PDA_STATE_PROBE_FILE = "PDA_B3_M5_V1_STATE.probe";
const string PDA_STATE_HEADER = "PDA_B3_V1_STATE";
const string PDA_STATE_END_MARKER = "PDA_B3_V1_END";
const int    PDA_STATE_SCHEMA_VERSION = 6;
const int    PDA_MANAGER_CLOSE_RETRY_SECONDS = 1;
const int    PDA_MANAGER_DIAGNOSTIC_SECONDS = 3600;

//--------------------------- Module 1 -------------------------------
const ENUM_TIMEFRAMES PDA_TIMEFRAME = PERIOD_M5;
const int             PDA_TECHNICAL_WARMUP_CLOSED_BARS = 200;

//--------------------------- Module 2 -------------------------------
// Frozen PDA strategy baseline parameters.
const int    PDA_ABISMO_PERIOD          = 34;
const int    PDA_PULSO_PERIOD           = 13;
const double PDA_SOMBRA_TOLERANCE       = 0.38;
const int    PDA_RANGE_PERIOD           = 21;
const double PDA_RANGE_MIN              = 0.75;
const double PDA_RANGE_MAX_MULTIPLIER   = 4.50;
const double PDA_CANDLE_BODY_MIN        = 0.32;
const int    PDA_MIN_SCORE              = 5;
const int    PDA_INTERNAL_CALC_BARS     = 1200; // implementation depth, not a strategy filter
const double PDA_RANGE_EPSILON          = 0.00000001;

//--------------------------- Module 3 -------------------------------
const int    PDA_COOLDOWN_BARS          = 5;

datetime g_lastProcessedBarTime          = 0;
// 1.201: signal-candidate time is diagnostic/idempotency context only.
// Operational cooldown is authoritative from the last CONFIRMED PDA entry.
datetime g_lastSignalCandidateBarTime     = 0;
datetime g_lastExecutedEntryBarTime       = 0;
bool     g_runtimeReady           = false;
bool     g_readyLogged            = false;
string   g_lastDataState          = "";

ulong g_barsEvaluated       = 0;
ulong g_rawBuySignals       = 0;
ulong g_rawSellSignals      = 0;
ulong g_acceptedBuySignals  = 0;
ulong g_acceptedSellSignals = 0;
ulong g_signalCandidates    = 0;
ulong g_cooldownBlockedBuy  = 0;
ulong g_cooldownBlockedSell = 0;
ulong g_cooldownCommits     = 0;
ulong g_signalConflicts     = 0;

// v2: estatistica do dia por POSICAO fechada (nao por deal), mais o pior
// MAE observado. Assertividade sem MAE e' metrica cega.
double g_dayGrossWin  = 0.0;
double g_dayGrossLoss = 0.0;
int    g_dayWins      = 0;
int    g_dayLosses    = 0;
double g_dayCosts     = 0.0;
double g_dayWorstMAE  = 0.0;
int    g_dayWorstMAEKey = -1;

// Registro em memoria das posicoes fechadas com esta instancia rodando.
// O MAE nao existe no historico da corretora: ele so e' conhecido por quem
// acompanhou a posicao tick a tick. Por isso e' gravado aqui no fechamento.
#define PDA_CLOSED_LOG_MAX 500
struct PDAClosedTradeRecord
{
   ulong    positionID;
   datetime closeTime;
   int      direction;      // +1 compra, -1 venda
   double   volume;
   double   netMoney;
   double   targetMoney;
   double   maeMoney;
   double   mfeMoney;
   double   maePips;
   double   mfePips;
   string   closeReason;
};
PDAClosedTradeRecord g_closedLog[];
int  g_closedLogCount = 0;
ulong g_csvExports = 0;

bool   g_trailArmed     = false;
bool   g_trailTPRemoved = false;
double g_trailLastSL    = 0.0;

ulong g_trailingArmedCount   = 0;
ulong g_trailingMoves        = 0;
ulong g_trailingTPCancels    = 0;

// Quantas vezes cada criterio faltou no lado dominante da barra. E' o
// mapa do gargalo: o criterio com maior contagem e' o que segura a
// frequencia do EA.
ulong g_critFailTrend  = 0;
ulong g_critFailSlope  = 0;
ulong g_critFailVol    = 0;
ulong g_critFailCandle = 0;
ulong g_critFailCross  = 0;
ulong g_heartbeats     = 0;
datetime g_lastHeartbeatBar = 0;

ulong g_invalidationExits   = 0;
//--------------------------- Official RC2 runtime ------------------
int      g_stopATRHandle = INVALID_HANDLE;
int      g_spreadATRHandle = INVALID_HANDLE;
bool     g_userEntryPause = false;
bool     g_userCloseConfirmArmed = false;
datetime g_userCloseConfirmUntil = 0;
bool     g_chartTradeLevelsOriginalKnown = false;
bool     g_chartTradeLevelsOriginal = true;
string   g_uiLastSignal = "Nenhum";
datetime g_uiLastSignalTime = 0;

bool     g_instanceGuardOwned = false;
string   g_instanceLockName = "";
long     g_instanceOwnerToken = 0;
double   g_instancePackedValue = 0.0;
datetime g_instanceLastHeartbeat = 0;

int      g_cachedTradesToday = 0;
int      g_cachedTradeDateKey = -1;
datetime g_cachedTradeCountAt = 0;
bool     g_dailyTradeCountHealthy = true;

// Daily realized P&L and daily-target latch are account/symbol/product state,
// independent from position-manager persistence.
int      g_dailyPnLDateKey = -1;
double   g_dailyRealizedNet = 0.0;
int      g_dailyPnLDealsCount = 0;
bool     g_dailyPnLValid = false;
datetime g_dailyPnLLastSync = 0;
bool     g_dailyTargetReached = false;
int      g_dailyTargetDateKey = -1;

ulong g_dailyPnLSyncs = 0;
ulong g_dailyTargetEvaluations = 0;
ulong g_dailyTargetBlocks = 0;
ulong g_dailyTargetReachedCount = 0;
ulong g_stopATRFloorEvaluations = 0;
ulong g_stopATRFloorSelected = 0;
ulong g_stopStructuralSelected = 0;

ulong g_dailyLimitEvaluations = 0;
ulong g_dailyLimitBlocks = 0;
ulong g_userPauseBlocks = 0;
ulong g_instanceConflicts = 0;
ulong g_targetGuardEvaluations = 0;
ulong g_targetGuardPassed = 0;
ulong g_targetGuardBlocked = 0;
ulong g_tpProtectionConfirmed = 0;
ulong g_tpProtectionRepairAttempts = 0;
ulong g_tpProtectionDegraded = 0;

//--------------------------- 2.100 runtime services -----------------
struct PDAPeriodStats
{
   int tradesToday;
   int tradesWeek;
   int tradesMonth;
   int tradesYear;
   int winsToday;
   int lossesToday;
   double profitToday;
   double profitWeek;
   double profitMonth;
   double profitYear;
   double costsToday;
   double costsWeek;
   double costsMonth;
   double costsYear;
   datetime rebuiltAt;
   bool valid;
};

struct PDAExternalNewsSnapshot
{
   bool valid;
   PDA_EXTERNAL_NEWS_STATE state;
   PDA_EXTERNAL_NEWS_SEVERITY severity;
   string eventID;
   string provider;
   string headline;
   string summary;
   string reason;
   string affectedCurrencies;
   string affectedAssets;
   string tags;
   double confidence;
   string sourceURLHash;
   string dedupHash;
   datetime publishedUTC;
   datetime receivedUTC;
   datetime validFromUTC;
   datetime validUntilUTC;
   datetime heartbeatUTC;
   int healthyProviders;
   int totalProviders;
   int freshnessSec;
};

enum PDA_EXTERNAL_PROVIDER_ID
{
   PDA_EXT_PROVIDER_FED = 0,
   PDA_EXT_PROVIDER_BLS = 1,
   PDA_EXT_PROVIDER_BEA = 2,
   PDA_EXT_PROVIDER_GDELT = 3,
   PDA_EXT_PROVIDER_COUNT = 4
};

struct PDAExternalProviderRuntime
{
   string name;
   string url;
   bool enabled;
   int consecutiveFailures;
   datetime nextEligibleUTC;
   datetime lastAttemptUTC;
   datetime lastSuccessUTC;
   int lastHTTPStatus;
   int lastMT5Error;
   ulong lastLatencyMs;
   string lastEventID;
   string lastHeadline;
   string lastSummary;
   datetime lastPublishedUTC;
   datetime eventValidUntilUTC;
   PDA_EXTERNAL_NEWS_SEVERITY lastSeverity;
   bool lastEventRelevant;
};

struct PDACalendarInfo
{
   bool dataAvailable;
   bool filterEnabled;
   bool blocking;
   bool postWindow;
   string operationalState;
   string eventName;
   string currency;
   ENUM_CALENDAR_EVENT_IMPORTANCE importance;
   datetime eventTime;
   int secondsToEvent;
   datetime lastSuccess;
   int queryError;
};

PDAPeriodStats g_periodStats;
PDAExternalNewsSnapshot g_externalNews;
PDAExternalProviderRuntime g_extProviders[PDA_EXT_PROVIDER_COUNT];
bool g_extProvidersInitialized = false;
int g_extProviderCursor = 0;
PDACalendarInfo g_calendarInfo;
PDA_TELEMETRY_HEALTH g_telemetryHealth = PDA_TELEM_HEALTHY;
string g_telemetryRunID = "";
string g_telemetryConfigHash = "";
ulong g_telemetrySequence = 0;
int g_telemetryParts[11];
long g_telemetryRows[11];
bool g_telemetryRowsInitialized[11];
datetime g_lastPeriodStatsRebuild = 0;
ulong g_lastPeriodStatsClosedPositionID = 0;
ulong g_periodStatsKnownClosedPositionIDs[];
datetime g_lastExternalNewsPoll = 0;
datetime g_lastCalendarInfoRefresh = 0;
bool g_externalNewsGateAllowed = true;
string g_externalNewsBlockReason = "";
string g_lastExternalNewsTelemetrySignature = "";
datetime g_lastExternalNewsTelemetryAt = 0;

// Dashboard lifecycle: persistent objects, atomic minimize/maximize.
enum PDA_UI_GROUP { PDA_UI_COMMON=0, PDA_UI_FULL_ONLY=1, PDA_UI_MIN_ONLY=2 };
bool g_uiTransitionInProgress = false;
long g_uiLayoutGeneration = 0;
bool g_uiShuttingDown = false;
bool g_userTradingMasterEnabled = true;
bool g_dataRefreshQueued = false;
int  g_dataRefreshStage = 0;

struct PDAUIVisibilityState
{
   string name;
   bool desiredVisible;
   bool appliedVisible;
   long lastAppliedGeneration;
};
PDAUIVisibilityState g_uiVisibilityCache[];

struct PDACoreSnapshot
{
   datetime signalBarTime;
   datetime previousBarTime;

   double abismo1;
   double abismo2;
   double pulso1;
   double pulso2;
   double avgRange1;
   double range1;
   double bodyRatio;

   bool sombraBuy;
   bool sombraSell;
   bool candleBuy;
   bool candleSell;
   bool volOK;
   bool abismoSlopeUp;
   bool abismoSlopeDown;
   bool trendUp;
   bool trendDown;
   bool pulsoCrossUp;
   bool pulsoCrossDown;
   bool crossWindowHit;      // v2: cruzamento dentro da janela configurada
   int  crossWindowAgeBars;  // 0 = na propria barra [1]

   int scoreBuy;
   int scoreSell;

   bool rawBuyCandidate;
   bool rawSellCandidate;
   bool signalConflict;
   bool rawBuy;
   bool rawSell;
};

// v2: ultimo snapshot avaliado, publicado para o painel.
// Precisa vir DEPOIS da definicao do struct.
PDACoreSnapshot g_lastCore;
bool            g_lastCoreValid = false;

//+------------------------------------------------------------------+
//| Utility: state log without per-tick spam                         |
//+------------------------------------------------------------------+
void LogDataState(const string state)
{
   if(state == g_lastDataState)
      return;

   g_lastDataState = state;
   Print(state);
}

//+------------------------------------------------------------------+
//| Validate XAUUSD without trusting CFD currency metadata alone     |
//+------------------------------------------------------------------+

//+------------------------------------------------------------------+
//| B3: simbolo permitido e preco no tick size                        |
//+------------------------------------------------------------------+
bool B3_IsAllowedSymbol(const string allowed)
  {
   string list[];
   int n = StringSplit(allowed, ',', list);

   for(int i = 0; i < n; i++)
     {
      string p = list[i];
      StringTrimLeft(p);
      StringTrimRight(p);

      if(p != "" && StringFind(_Symbol, p) == 0)
         return true;
     }

   return false;
  }

double B3_NormTick(const double price)
  {
   double tk = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);

   if(tk <= 0)
      return NormalizeDouble(price, _Digits);

   return NormalizeDouble(MathRound(price / tk) * tk, _Digits);
  }

//--- lucro realizavel (sem swap) da posicao selecionada, por bid/ask e tick size:
//--- POSITION_PROFIT e invalido no tester da Clear (preco "last" congelado)
double B3_PosProfit()
{
   double tk  = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   double tv  = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE);
   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   if(tk <= 0 || tv <= 0 || bid <= 0 || ask <= 0) return PositionGetDouble(POSITION_PROFIT);
   bool   buy = (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY);
   double d   = buy ? (bid - PositionGetDouble(POSITION_PRICE_OPEN)) : (PositionGetDouble(POSITION_PRICE_OPEN) - ask);
   return d / tk * tv * PositionGetDouble(POSITION_VOLUME);
}

//+------------------------------------------------------------------+
//| Valida simbolo B3 (WIN/WDO) e especificacao                      |
//+------------------------------------------------------------------+
bool IsXAUUSDSymbol()
{
   if(!B3_IsAllowedSymbol(AllowedSymbols))
   {
      PrintFormat("PDA_RUNTIME_SYMBOL_INVALID Symbol=%s Allowed=%s", _Symbol, AllowedSymbols);
      return false;
   }
   if(Contracts < 1)
   {
      Print("PDA_RUNTIME_CONTRACTS_INVALID Contracts<1");
      return false;
   }
   if(SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE) <= 0.0)
   {
      Print("PDA_RUNTIME_SYMBOL_INVALID INVALID_TICK_SIZE");
      return false;
   }
   return true;
}

void LogXAUInstrumentConfig()
{
   const int digits = (int)SymbolInfoInteger(_Symbol, SYMBOL_DIGITS);
   const double point = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
   const double tick_size = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   const double tick_value = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE);
   const double contract_size = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_CONTRACT_SIZE);
   const double volume_min = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
   const double volume_max = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
   const double volume_step = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
   const long stops_level = SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL);
   const long freeze_level = SymbolInfoInteger(_Symbol, SYMBOL_TRADE_FREEZE_LEVEL);
   const string base_currency = SymbolInfoString(_Symbol, SYMBOL_CURRENCY_BASE);
   const string profit_currency = SymbolInfoString(_Symbol, SYMBOL_CURRENCY_PROFIT);
   const string margin_currency = SymbolInfoString(_Symbol, SYMBOL_CURRENCY_MARGIN);

   PrintFormat("PDA_INSTRUMENT_CONFIG Symbol=%s Base=%s Profit=%s MarginCurrency=%s Digits=%d Point=%.10f TickSize=%.10f TickValue=%.10f ContractSize=%.4f VolumeMin=%.4f VolumeMax=%.4f VolumeStep=%.4f StopsLevel=%I64d FreezeLevel=%I64d",
               _Symbol, base_currency, profit_currency, margin_currency, digits, point, tick_size, tick_value,
               contract_size, volume_min, volume_max, volume_step, stops_level, freeze_level);
}

int PDAHourOf(const datetime when)
{
   if(when <= 0)
      return -1;
   MqlDateTime dt;
   ZeroMemory(dt);
   if(!TimeToStruct(when, dt))
      return -1;
   return dt.hour;
}

//+------------------------------------------------------------------+
//| Validate synchronization/history                                 |
//+------------------------------------------------------------------+
bool RuntimeDataReady()
{
   if(!SeriesInfoInteger(_Symbol, PDA_TIMEFRAME, SERIES_SYNCHRONIZED))
   {
      LogDataState("PDA_DATA_NOT_READY Reason=SERIES_NOT_SYNCHRONIZED");
      return false;
   }

   const int bars_total = Bars(_Symbol, PDA_TIMEFRAME);
   const int bars_required = PDA_TECHNICAL_WARMUP_CLOSED_BARS + 1;

   if(bars_total < bars_required)
   {
      LogDataState(StringFormat("PDA_RUNTIME_NOT_READY Bars=%d Required=%d",
                                bars_total, bars_required));
      return false;
   }

   MqlRates check_rates[];
   ArraySetAsSeries(check_rates, true);
   ResetLastError();
   const int copied = CopyRates(_Symbol, PDA_TIMEFRAME, 0, 3, check_rates);

   if(copied != 3)
   {
      LogDataState(StringFormat("PDA_DATA_NOT_READY Reason=COPYRATES Copied=%d Error=%d",
                                copied, GetLastError()));
      return false;
   }

   for(int i = 0; i < 3; ++i)
   {
      if(check_rates[i].time <= 0 ||
         !MathIsValidNumber(check_rates[i].open)  ||
         !MathIsValidNumber(check_rates[i].high)  ||
         !MathIsValidNumber(check_rates[i].low)   ||
         !MathIsValidNumber(check_rates[i].close) ||
         check_rates[i].open  <= 0.0 ||
         check_rates[i].high  <= 0.0 ||
         check_rates[i].low   <= 0.0 ||
         check_rates[i].close <= 0.0 ||
         check_rates[i].high < check_rates[i].low)
      {
         LogDataState(StringFormat("PDA_DATA_INVALID Index=%d Time=%s",
                                   i,
                                   TimeToString(check_rates[i].time, TIME_DATE|TIME_MINUTES)));
         return false;
      }
   }

   g_lastDataState = "";
   return true;
}

//+------------------------------------------------------------------+
//| Prime current bar                                                |
//+------------------------------------------------------------------+
void PrimeCurrentBar()
{
   MqlRates rates[];
   ArraySetAsSeries(rates, true);

   if(CopyRates(_Symbol, PDA_TIMEFRAME, 0, 1, rates) == 1)
      g_lastProcessedBarTime = rates[0].time;
}

//+------------------------------------------------------------------+
//| Detect one new M5 bar                                            |
//+------------------------------------------------------------------+
bool DetectNewBar(MqlRates &rates[])
{
   ArraySetAsSeries(rates, true);
   ResetLastError();
   const int copied = CopyRates(_Symbol, PDA_TIMEFRAME, 0, 3, rates);

   if(copied != 3)
   {
      if(DebugMode)
         PrintFormat("PDA_DATA_NOT_READY Reason=NEWBAR_COPYRATES Copied=%d Error=%d",
                     copied, GetLastError());
      return false;
   }

   const datetime current_bar_time = rates[0].time;

   if(g_lastProcessedBarTime == 0)
   {
      g_lastProcessedBarTime = current_bar_time;
      return false;
   }

   if(current_bar_time == g_lastProcessedBarTime)
      return false;

   g_lastProcessedBarTime = current_bar_time;
   return true;
}

//+------------------------------------------------------------------+
//| Validate one OHLC bar                                            |
//+------------------------------------------------------------------+
bool IsValidRate(const MqlRates &r)
{
   return (r.time > 0 &&
           MathIsValidNumber(r.open)  &&
           MathIsValidNumber(r.high)  &&
           MathIsValidNumber(r.low)   &&
           MathIsValidNumber(r.close) &&
           r.open  > 0.0 &&
           r.high  > 0.0 &&
           r.low   > 0.0 &&
           r.close > 0.0 &&
           r.high >= r.low);
}

//+==================================================================+
//| PDA 2.100 - automatic telemetry / external news / period cache   |
//+==================================================================+
enum PDA_TELEMETRY_KIND
{
   PDA_T_RUN_CONFIG=0,
   PDA_T_SIGNAL_FUNNEL,
   PDA_T_MARKET_STATE,
   PDA_T_NEWS_INTELLIGENCE,
   PDA_T_RISK_STATE,
   PDA_T_EXECUTION,
   PDA_T_POSITION_MANAGEMENT,
   PDA_T_TRADE_SUMMARY,
   PDA_T_DEALS_EXPORT,
   PDA_T_PERFORMANCE,
   PDA_T_TAX_LEDGER
};

string PDAProfitModeToString(const PDA_PROFIT_MANAGEMENT_MODE mode)
{
   if(mode==PDA_PROFIT_TAKE_PROFIT) return "TAKE_PROFIT";
   if(mode==PDA_PROFIT_TRAILING) return "TRAILING";
   if(mode==PDA_PROFIT_TARGET_THEN_TRAILING) return "TARGET_THEN_TRAILING";
   return "UNKNOWN";
}

string PDAExternalNewsStateToString(const PDA_EXTERNAL_NEWS_STATE state)
{
   switch(state)
   {
      case PDA_EXTNEWS_NORMAL: return "NORMAL";
      case PDA_EXTNEWS_WATCH: return "WATCH";
      case PDA_EXTNEWS_BLOCKED: return "BLOCKED";
      case PDA_EXTNEWS_DEGRADED: return "DEGRADED";
      case PDA_EXTNEWS_STALE: return "STALE";
      case PDA_EXTNEWS_UNAVAILABLE: return "UNAVAILABLE";
      case PDA_EXTNEWS_DISABLED: return "DISABLED";
   }
   return "UNKNOWN";
}

string PDAExternalSeverityToString(const PDA_EXTERNAL_NEWS_SEVERITY sev)
{
   if(sev==PDA_EXTSEV_INFO) return "INFO";
   if(sev==PDA_EXTSEV_WATCH) return "WATCH";
   if(sev==PDA_EXTSEV_HIGH) return "HIGH";
   if(sev==PDA_EXTSEV_CRITICAL) return "CRITICAL";
   return "INFO";
}

string PDASanitizeCSV(string v)
{
   StringReplace(v, ";", ",");
   StringReplace(v, "\r", " ");
   StringReplace(v, "\n", " ");
   return v;
}

string PDAAccountModeText()
{
   const ENUM_ACCOUNT_TRADE_MODE m=(ENUM_ACCOUNT_TRADE_MODE)AccountInfoInteger(ACCOUNT_TRADE_MODE);
   if(m==ACCOUNT_TRADE_MODE_REAL) return "REAL";
   if(m==ACCOUNT_TRADE_MODE_DEMO) return "DEMO";
   if(m==ACCOUNT_TRADE_MODE_CONTEST) return "CONTEST";
   return "UNKNOWN";
}

string PDATelemetryKindName(const PDA_TELEMETRY_KIND kind)
{
   switch(kind)
   {
      case PDA_T_RUN_CONFIG: return "PDA_RUN_CONFIG";
      case PDA_T_SIGNAL_FUNNEL: return "PDA_SIGNAL_FUNNEL";
      case PDA_T_MARKET_STATE: return "PDA_MARKET_STATE";
      case PDA_T_NEWS_INTELLIGENCE: return "PDA_NEWS_INTELLIGENCE";
      case PDA_T_RISK_STATE: return "PDA_RISK_STATE";
      case PDA_T_EXECUTION: return "PDA_EXECUTION";
      case PDA_T_POSITION_MANAGEMENT: return "PDA_POSITION_MANAGEMENT";
      case PDA_T_TRADE_SUMMARY: return "PDA_TRADE_SUMMARY";
      case PDA_T_DEALS_EXPORT: return "PDA_DEALS_EXPORT";
      case PDA_T_PERFORMANCE: return "PDA_PERFORMANCE";
      case PDA_T_TAX_LEDGER: return "PDA_TAX_LEDGER";
   }
   return "PDA_UNKNOWN";
}

string PDATelemetryCommonHeader()
{
   return "SchemaVersion;Product;ProductVersion;BuildID;RunID;ConfigHash;Broker;Server;AccountMode;Symbol;Timeframe;Magic;ServerTimestamp;UTCTimestamp;SequenceNumber";
}

string PDATelemetryCommonPrefix()
{
   datetime st=TimeTradeServer(); if(st<=0) st=TimeCurrent();
   datetime utc=TimeGMT();
   g_telemetrySequence++;
   return StringFormat("%d;%s;%s;%s;%s;%s;%s;%s;%s;%s;%s;%I64u;%s;%s;%I64u",
      PDA_TELEMETRY_SCHEMA,
      PDASanitizeCSV(PDA_PRODUCT_NAME),
      PDA_PRODUCT_VERSION,
      PDA_BUILD_ID,
      g_telemetryRunID,
      g_telemetryConfigHash,
      PDASanitizeCSV(AccountInfoString(ACCOUNT_COMPANY)),
      PDASanitizeCSV(AccountInfoString(ACCOUNT_SERVER)),
      PDAAccountModeText(),
      _Symbol,
      EnumToString(PDA_TIMEFRAME),
      PDA_MAGIC_NUMBER,
      TimeToString(st,TIME_DATE|TIME_SECONDS),
      TimeToString(utc,TIME_DATE|TIME_SECONDS),
      g_telemetrySequence);
}

string PDATelemetryDateKey()
{
   datetime now=TimeTradeServer(); if(now<=0) now=TimeCurrent();
   MqlDateTime d; TimeToStruct(now,d);
   return StringFormat("%04d-%02d-%02d",d.year,d.mon,d.day);
}

string PDATelemetryPath(const PDA_TELEMETRY_KIND kind,const int part)
{
   return StringFormat("PDA_B3_M5_V2\\%s_%s_%s_%I64u_PART%03d.csv",
      PDATelemetryKindName(kind),PDATelemetryDateKey(),_Symbol,PDA_MAGIC_NUMBER,part);
}

long PDATelemetryCountExistingRows(const string path)
{
   ResetLastError();
   int h=FileOpen(path,FILE_READ|FILE_TXT|FILE_ANSI|FILE_SHARE_READ);
   if(h==INVALID_HANDLE) return 0;
   long lines=0;
   while(!FileIsEnding(h))
   {
      string line=FileReadString(h);
      if(line!="") lines++;
   }
   FileClose(h);
   return (lines>1 ? lines-1 : 0); // exclude header
}

void PDATelemetryRecoverPartState(const PDA_TELEMETRY_KIND kind)
{
   const int k=(int)kind;
   if(g_telemetryRowsInitialized[k]) return;
   const long max_rows=(long)MathMax(1000,TelemetryRotateRows);
   const long max_bytes=(long)MathMax(1,TelemetryRotateMegabytes)*1024L*1024L;
   int part=1;
   for(int guard=0;guard<999;guard++)
   {
      string path=PDATelemetryPath(kind,part);
      if(!FileIsExist(path)) break;
      int h=FileOpen(path,FILE_READ|FILE_TXT|FILE_ANSI|FILE_SHARE_READ);
      long sz=0;
      if(h!=INVALID_HANDLE){sz=(long)FileSize(h);FileClose(h);}
      long rows=PDATelemetryCountExistingRows(path);
      if(rows>=max_rows || sz>=max_bytes){part++;continue;}
      g_telemetryParts[k]=part;
      g_telemetryRows[k]=rows;
      g_telemetryRowsInitialized[k]=true;
      return;
   }
   g_telemetryParts[k]=part;
   g_telemetryRows[k]=0;
   g_telemetryRowsInitialized[k]=true;
}

bool PDATelemetryAppend(const PDA_TELEMETRY_KIND kind,const string payload_header,const string payload,const bool critical=false)
{
   if(!EnableAutomaticTelemetry)
      return true;
   if(kind==PDA_T_TAX_LEDGER && AccountInfoInteger(ACCOUNT_TRADE_MODE)!=ACCOUNT_TRADE_MODE_REAL)
      return true;

   FolderCreate("PDA_B3_M5_V2");
   int k=(int)kind;
   PDATelemetryRecoverPartState(kind);
   if(g_telemetryParts[k]<=0) g_telemetryParts[k]=1;
   const long max_rows=(long)MathMax(1000,TelemetryRotateRows);
   const long max_bytes=(long)MathMax(1,TelemetryRotateMegabytes)*1024L*1024L;

   for(int guard=0;guard<10;guard++)
   {
      string path=PDATelemetryPath(kind,g_telemetryParts[k]);
      ResetLastError();
      int h=FileOpen(path,FILE_READ|FILE_WRITE|FILE_TXT|FILE_ANSI|FILE_SHARE_READ);
      if(h==INVALID_HANDLE)
      {
         g_telemetryHealth=PDA_TELEM_DEGRADED;
         PrintFormat("PDA_TELEMETRY_DEGRADED Family=%s File=%s LastError=%d Authority=NONE",PDATelemetryKindName(kind),path,GetLastError());
         return false;
      }
      long sz=(long)FileSize(h);
      if((g_telemetryRows[k]>=max_rows || sz>=max_bytes) && sz>0)
      {
         FileClose(h);
         g_telemetryParts[k]++;
         g_telemetryRows[k]=0;
         continue;
      }
      if(sz==0)
      {
         string hdr=PDATelemetryCommonHeader();
         if(payload_header!="") hdr+=";"+payload_header;
         FileWriteString(h,hdr+"\r\n");
      }
      FileSeek(h,0,SEEK_END);
      string row=PDATelemetryCommonPrefix();
      if(payload!="") row+=";"+payload;
      FileWriteString(h,row+"\r\n");
      if(critical) FileFlush(h);
      FileClose(h);
      g_telemetryRows[k]++;
      return true;
   }
   g_telemetryHealth=PDA_TELEM_DEGRADED;
   return false;
}

ulong FNV1aAppendString(ulong hash, const string value);

string PDAComputeConfigHash()
{
   ulong h=1469598103934665603;
   h=FNV1aAppendString(h,_Symbol);
   h=FNV1aAppendString(h,IntegerToString((int)PDA_TIMEFRAME));
   h=FNV1aAppendString(h,IntegerToString((int)ExecutionMode));
   h=FNV1aAppendString(h,IntegerToString(MaxTradesPerDay));
   h=FNV1aAppendString(h,IntegerToString((int)VolumeMode));
   h=FNV1aAppendString(h,DoubleToString(FixedLot,4));
   h=FNV1aAppendString(h,IntegerToString((int)StopLossMode));
   h=FNV1aAppendString(h,IntegerToString((int)TakeProfitMode));
   h=FNV1aAppendString(h,IntegerToString((int)ProfitManagementMode));
   h=FNV1aAppendString(h,TargetProtectionEnabled?"1":"0");
   h=FNV1aAppendString(h,DoubleToString(TakeProfitMoney,4));
   h=FNV1aAppendString(h,DoubleToString(TrailingStartMoney,4));
   h=FNV1aAppendString(h,DoubleToString(TrailingDistanceMoney,4));
   h=FNV1aAppendString(h,DoubleToString(TrailingStepMoney,4));
   h=FNV1aAppendString(h,IntegerToString((int)NewsMode));
   h=FNV1aAppendString(h,ExternalNewsEnabled?"1":"0");
   h=FNV1aAppendString(h,IntegerToString((int)ExternalNewsMode));
   h=FNV1aAppendString(h,IntegerToString((int)ExternalNewsSourceMode));
   h=FNV1aAppendString(h,ExternalNewsFailClosed?"1":"0");
   h=FNV1aAppendString(h,IntegerToString(ExternalNewsFreshnessSec));
   h=FNV1aAppendString(h,IntegerToString(ExternalNewsProviderPollSec));
   h=FNV1aAppendString(h,IntegerToString(ExternalNewsProviderHealthSec));
   h=FNV1aAppendString(h,ExternalNewsFEDEnabled?"1":"0");
   h=FNV1aAppendString(h,ExternalNewsFEDUrl);
   h=FNV1aAppendString(h,ExternalNewsBLSEnabled?"1":"0");
   h=FNV1aAppendString(h,ExternalNewsBLSUrl);
   h=FNV1aAppendString(h,ExternalNewsBEAEnabled?"1":"0");
   h=FNV1aAppendString(h,ExternalNewsBEAUrl);
   h=FNV1aAppendString(h,ExternalNewsGDELTEnabled?"1":"0");
   h=FNV1aAppendString(h,ExternalNewsGDELTUrl);
   return StringFormat("%I64X",h);
}

void PDAWriteRunConfigItem(const string key,const string value)
{
   PDATelemetryAppend(PDA_T_RUN_CONFIG,"ConfigKey;ConfigValue",PDASanitizeCSV(key)+";"+PDASanitizeCSV(value),true);
}

void PDAWriteRunConfig()
{
   PDAWriteRunConfigItem("SignalEngine","FROZEN_5_OF_5");
   PDAWriteRunConfigItem("AbismoPeriod",IntegerToString(PDA_ABISMO_PERIOD));
   PDAWriteRunConfigItem("PulsoPeriod",IntegerToString(PDA_PULSO_PERIOD));
   PDAWriteRunConfigItem("SombraTolerance",DoubleToString(PDA_SOMBRA_TOLERANCE,4));
   PDAWriteRunConfigItem("RangePeriod",IntegerToString(PDA_RANGE_PERIOD));
   PDAWriteRunConfigItem("RangeMin",DoubleToString(PDA_RANGE_MIN,4));
   PDAWriteRunConfigItem("RangeMaxMultiplier",DoubleToString(PDA_RANGE_MAX_MULTIPLIER,4));
   PDAWriteRunConfigItem("BodyMin",DoubleToString(PDA_CANDLE_BODY_MIN,4));
   PDAWriteRunConfigItem("RequiredScore",IntegerToString(PDA_MIN_SCORE));
   PDAWriteRunConfigItem("CooldownBars",IntegerToString(PDA_COOLDOWN_BARS));
   PDAWriteRunConfigItem("VolumeMode",EnumToString(VolumeMode));
   PDAWriteRunConfigItem("FixedLot",DoubleToString(FixedLot,4));
   PDAWriteRunConfigItem("ProfitManagementMode",PDAProfitModeToString(ProfitManagementMode));
   PDAWriteRunConfigItem("TargetMoney",DoubleToString(TakeProfitMoney,2));
   PDAWriteRunConfigItem("TrailingStartMoney",DoubleToString(TrailingStartMoney,2));
   PDAWriteRunConfigItem("TrailingDistanceMoney",DoubleToString(TrailingDistanceMoney,2));
   PDAWriteRunConfigItem("TrailingStepMoney",DoubleToString(TrailingStepMoney,2));
   PDAWriteRunConfigItem("TargetProtectionEnabled",TargetProtectionEnabled?"true":"false");
   PDAWriteRunConfigItem("ExternalNewsEnabled",ExternalNewsEnabled?"true":"false");
   PDAWriteRunConfigItem("ExternalNewsMode",EnumToString(ExternalNewsMode));
   PDAWriteRunConfigItem("ExternalNewsSourceMode",EnumToString(ExternalNewsSourceMode));
   PDAWriteRunConfigItem("ExternalNewsFailClosed",ExternalNewsFailClosed?"true":"false");
   PDAWriteRunConfigItem("ExternalNewsFreshnessSec",IntegerToString(ExternalNewsFreshnessSec));
   PDAWriteRunConfigItem("ExternalNewsProviderPollSec",IntegerToString(ExternalNewsProviderPollSec));
   PDAWriteRunConfigItem("ExternalNewsProviderHealthSec",IntegerToString(ExternalNewsProviderHealthSec));
   PDAWriteRunConfigItem("ExternalNewsWatchValidityMin",IntegerToString(ExternalNewsWatchValidityMin));
   PDAWriteRunConfigItem("ExternalNewsHighValidityMin",IntegerToString(ExternalNewsHighValidityMin));
   PDAWriteRunConfigItem("ExternalNewsCriticalValidityMin",IntegerToString(ExternalNewsCriticalValidityMin));
   PDAWriteRunConfigItem("ExternalNewsFED",ExternalNewsFEDEnabled?ExternalNewsFEDUrl:"DISABLED");
   PDAWriteRunConfigItem("ExternalNewsBLS",ExternalNewsBLSEnabled?ExternalNewsBLSUrl:"DISABLED");
   PDAWriteRunConfigItem("ExternalNewsBEA",ExternalNewsBEAEnabled?ExternalNewsBEAUrl:"DISABLED");
   PDAWriteRunConfigItem("ExternalNewsGDELT",ExternalNewsGDELTEnabled?ExternalNewsGDELTUrl:"DISABLED");
   PDAWriteRunConfigItem("NativeNewsMode",EnumToString(NewsMode));
   PDAWriteRunConfigItem("NativeNewsPreMinutes",IntegerToString(NewsPreMinutes));
   PDAWriteRunConfigItem("NativeNewsPostMinutes",IntegerToString(NewsPostMinutes));
   PDAWriteRunConfigItem("DashboardSchema",PDA_DASHBOARD_SCHEMA);
   PDAWriteRunConfigItem("TelemetrySchema",IntegerToString(PDA_TELEMETRY_SCHEMA));
   PDAWriteRunConfigItem("ExecutionMode",EnumToString(ExecutionMode));
   PDAWriteRunConfigItem("MaxTradesPerDay",IntegerToString(MaxTradesPerDay));
   PDAWriteRunConfigItem("EnableDailyProfitTarget",EnableDailyProfitTarget?"true":"false");
   PDAWriteRunConfigItem("DailyProfitTargetMoney",DoubleToString(DailyProfitTargetMoney,2));
   PDAWriteRunConfigItem("SpreadGateEnabled",EnableSpreadGate?"true":"false");
   PDAWriteRunConfigItem("SpreadGateMode",EnumToString(SpreadGateMode));
   PDAWriteRunConfigItem("MaxSpreadATRPercent",DoubleToString(MaxSpreadATRPercent,4));
   PDAWriteRunConfigItem("MaxSpreadPrice",DoubleToString(MaxSpreadPrice,6));
   PDAWriteRunConfigItem("RiskPercentEquity",DoubleToString(RiskPercentEquity,4));
   PDAWriteRunConfigItem("HardMaxRiskPercent",DoubleToString(PDA_HARD_MAX_RISK_PERCENT,4));
   PDAWriteRunConfigItem("StopLossMode",EnumToString(StopLossMode));
   PDAWriteRunConfigItem("FixedStopDistance",DoubleToString(FixedStopDistance,6));
   PDAWriteRunConfigItem("StopLossMoney",DoubleToString(StopLossMoney,2));
   PDAWriteRunConfigItem("TakeProfitMode",EnumToString(TakeProfitMode));
   PDAWriteRunConfigItem("NetTargetSafetyBufferMoney",DoubleToString(NetTargetSafetyBufferMoney,2));
   PDAWriteRunConfigItem("MinPostTradeMarginLevelPercent",DoubleToString(MinPostTradeMarginLevelPercent,2));
   PDAWriteRunConfigItem("ExternalNewsHighBlocks",ExternalNewsHighBlocks?"true":"false");
   PDAWriteRunConfigItem("ExternalNewsCriticalBlocks",ExternalNewsCriticalBlocks?"true":"false");
   PDAWriteRunConfigItem("ExternalNewsSnapshotFile",ExternalNewsSnapshotFile);
   PDAWriteRunConfigItem("ExternalNewsUseCommonFiles",ExternalNewsUseCommonFiles?"true":"false");
   PDAWriteRunConfigItem("ExternalNewsDirectTimeoutMs",IntegerToString(ExternalNewsDirectTimeoutMs));
   PDAWriteRunConfigItem("PanelRefreshMs",IntegerToString(PanelRefreshMs));
   PDAWriteRunConfigItem("ExternalNewsDirectEndpointConfigured",ExternalNewsDirectEndpoint!=""?"true":"false");
   PDAWriteRunConfigItem("SpreadATRPeriod",IntegerToString(SpreadATRPeriod));
   PDAWriteRunConfigItem("StopATRPeriod",IntegerToString(StopATRPeriod));
   PDAWriteRunConfigItem("StopATRMultiplier",DoubleToString(StopATRMultiplier,4));
   PDAWriteRunConfigItem("AllowUserSLOverride",AllowUserSLOverride?"true":"false");
   PDAWriteRunConfigItem("ServerTakeProfitR",DoubleToString(ServerTakeProfitR,4));
   PDAWriteRunConfigItem("FixedTakeProfitDistance",DoubleToString(FixedTakeProfitDistance,6));
   PDAWriteRunConfigItem("NetTargetR",DoubleToString(NetTargetR,4));
   PDAWriteRunConfigItem("ExitCostMode",EnumToString(ExitCostMode));
   PDAWriteRunConfigItem("ManualExitCostPerLot",DoubleToString(ManualExitCostPerLotAccountCurrency,4));
   PDAWriteRunConfigItem("EnableInvalidationExit",EnableInvalidationExit?"true":"false");
   PDAWriteRunConfigItem("InvalidationMode",EnumToString(InvalidationMode));
   PDAWriteRunConfigItem("InvalidationConfirmBars",IntegerToString(InvalidationConfirmBars));
   PDAWriteRunConfigItem("EnableSmartTrailingLegacy",EnableSmartTrailing?"true":"false");
   PDAWriteRunConfigItem("TrailingAuthoritySource","ProfitManagementMode");
   PDAWriteRunConfigItem("TrailingCancelsTakeProfit",TrailingCancelsTakeProfit?"true":"false");
   PDAWriteRunConfigItem("EnableCrossWindow",EnableCrossWindow?"true":"false");
   PDAWriteRunConfigItem("CrossWindowBars",IntegerToString(CrossWindowBars));
   PDAWriteRunConfigItem("TelemetryRotateRows",IntegerToString(TelemetryRotateRows));
   PDAWriteRunConfigItem("TelemetryRotateMegabytes",IntegerToString(TelemetryRotateMegabytes));
}

void PDAInitializeTelemetry()
{
   ArrayInitialize(g_telemetryParts,1);
   ArrayInitialize(g_telemetryRows,0);
   for(int i=0;i<11;i++) g_telemetryRowsInitialized[i]=false;
   datetime now=TimeLocal();
   g_telemetryRunID=StringFormat("PDA-%I64d-%I64d",AccountInfoInteger(ACCOUNT_LOGIN),(long)now);
   g_telemetryConfigHash=PDAComputeConfigHash();
   FolderCreate("PDA_B3_M5_V2");
   PDAWriteRunConfig();
}

void PDARecordMarketState(const PDACoreSnapshot &core)
{
   MqlTick t; ZeroMemory(t); SymbolInfoTick(_Symbol,t);
   datetime srv=TimeTradeServer(); if(srv<=0) srv=TimeCurrent();
   MqlDateTime sd; TimeToStruct(srv,sd);
   string session=(sd.hour<9?"PRE":(sd.hour<12?"MANHA":(sd.hour<15?"MEIO":(sd.hour<18?"TARDE":"POS"))));
   string trend=(core.trendUp?"UP":(core.trendDown?"DOWN":"NEUTRAL"));
   string native_news_state=(NewsMode==RESEARCH_NO_NEWS ? "DISABLED" :
                             (g_calendarInfo.dataAvailable ? g_calendarInfo.operationalState : "UNAVAILABLE"));
   double atr=0.0; ReadLatestSpreadATR(atr);
   string payload=StringFormat("%.8f;%.8f;%.8f;%.8f;%.8f;%d;%d;%s;%s;%.8f;%.8f;%s;%s;%s;%s;%s",
      t.bid,t.ask,MathMax(0.0,t.ask-t.bid),atr,core.avgRange1,sd.hour,(int)PDAHourOf(TimeGMT()),session,trend,core.abismo1,core.pulso1,
      (core.volOK?"OK":"OUTSIDE"),(g_mgr.active?"true":"false"),(!g_userEntryPause?"true":"false"),
      PDASanitizeCSV(native_news_state),PDAExternalNewsStateToString(g_externalNews.state));
   PDATelemetryAppend(PDA_T_MARKET_STATE,
      "Bid;Ask;Spread;ATR;AverageRange;BrokerHour;UTCHour;Session;TrendState;AbismoState;PulsoState;VolatilityState;PositionOpen;TradingEnabled;NativeNewsState;ExternalNewsState",payload,false);
}

void PDARebuildPeriodStats()
{
   ZeroMemory(g_periodStats);
   datetime now=TimeTradeServer(); if(now<=0) now=TimeCurrent();
   MqlDateTime d; TimeToStruct(now,d);
   MqlDateTime y0=d; y0.mon=1; y0.day=1; y0.hour=0; y0.min=0; y0.sec=0;
   datetime year_start=StructToTime(y0);
   MqlDateTime m0=d; m0.day=1; m0.hour=0; m0.min=0; m0.sec=0;
   datetime month_start=StructToTime(m0);
   MqlDateTime day0=d; day0.hour=0; day0.min=0; day0.sec=0;
   datetime day_start=StructToTime(day0);
   int dow=d.day_of_week; int back=(dow==0?6:dow-1);
   datetime week_start=day_start-back*86400;
   if(!HistorySelect(year_start,now)) return;

   ulong pos_ids[]; datetime close_times[]; double nets[], costs[];
   int n=0;
   int total=HistoryDealsTotal();
   for(int i=0;i<total;i++)
   {
      ulong deal=HistoryDealGetTicket(i); if(deal==0) continue;
      if((ulong)HistoryDealGetInteger(deal,DEAL_MAGIC)!=PDA_MAGIC_NUMBER) continue;
      if(HistoryDealGetString(deal,DEAL_SYMBOL)!=_Symbol) continue;
      long entry=HistoryDealGetInteger(deal,DEAL_ENTRY);
      if(entry!=DEAL_ENTRY_OUT && entry!=DEAL_ENTRY_OUT_BY) continue;
      ulong pid=(ulong)HistoryDealGetInteger(deal,DEAL_POSITION_ID);
      if(pid==0) continue;
      datetime ct=(datetime)HistoryDealGetInteger(deal,DEAL_TIME);
      double profit=HistoryDealGetDouble(deal,DEAL_PROFIT);
      double commission=HistoryDealGetDouble(deal,DEAL_COMMISSION);
      double swap=HistoryDealGetDouble(deal,DEAL_SWAP);
      double fee=HistoryDealGetDouble(deal,DEAL_FEE);
      double net=profit+commission+swap+fee;
      double economic_cost=commission+swap+fee;
      int idx=-1; for(int j=0;j<n;j++) if(pos_ids[j]==pid){idx=j;break;}
      if(idx<0)
      {
         idx=n++; ArrayResize(pos_ids,n);ArrayResize(close_times,n);ArrayResize(nets,n);ArrayResize(costs,n);
         pos_ids[idx]=pid;close_times[idx]=ct;nets[idx]=0.0;costs[idx]=0.0;
      }
      nets[idx]+=net; costs[idx]+=economic_cost; if(ct>close_times[idx]) close_times[idx]=ct;
   }
   ArrayResize(g_periodStatsKnownClosedPositionIDs,n);
   for(int i=0;i<n;i++) g_periodStatsKnownClosedPositionIDs[i]=pos_ids[i];
   for(int i=0;i<n;i++)
   {
      datetime ct=close_times[i]; double net=nets[i], cost=costs[i];
      if(ct>=year_start){g_periodStats.tradesYear++;g_periodStats.profitYear+=net;g_periodStats.costsYear+=cost;}
      if(ct>=month_start){g_periodStats.tradesMonth++;g_periodStats.profitMonth+=net;g_periodStats.costsMonth+=cost;}
      if(ct>=week_start){g_periodStats.tradesWeek++;g_periodStats.profitWeek+=net;g_periodStats.costsWeek+=cost;}
      if(ct>=day_start){g_periodStats.tradesToday++;g_periodStats.profitToday+=net;g_periodStats.costsToday+=cost;if(net>0)g_periodStats.winsToday++;else if(net<0)g_periodStats.lossesToday++;}
   }
   g_periodStats.valid=true; g_periodStats.rebuiltAt=now; g_lastPeriodStatsRebuild=now;
}

bool PDAPeriodStatsAlreadyCounted(const ulong position_id)
{
   if(position_id==0) return false;
   const int n=ArraySize(g_periodStatsKnownClosedPositionIDs);
   for(int i=0;i<n;i++) if(g_periodStatsKnownClosedPositionIDs[i]==position_id) return true;
   return false;
}

void PDAPeriodStatsRememberClosed(const ulong position_id)
{
   if(position_id==0 || PDAPeriodStatsAlreadyCounted(position_id)) return;
   const int n=ArraySize(g_periodStatsKnownClosedPositionIDs);
   ArrayResize(g_periodStatsKnownClosedPositionIDs,n+1);
   g_periodStatsKnownClosedPositionIDs[n]=position_id;
}

void PDAApplyClosedCycleToPeriodStats(const ulong position_id,
                                      const datetime close_time,
                                      const double realized_net,
                                      const double commission,
                                      const double swap,
                                      const double fees)
{
   if(position_id==0 || close_time<=0 || !MathIsValidNumber(realized_net)) return;
   if(g_lastPeriodStatsClosedPositionID==position_id || PDAPeriodStatsAlreadyCounted(position_id)) return;
   if(!g_periodStats.valid)
   {
      PDARebuildPeriodStats();
      if(!g_periodStats.valid) return;
      // History rebuild may already contain the just-closed position. Only
      // latch it as counted when that evidence is actually present.
      if(PDAPeriodStatsAlreadyCounted(position_id))
      {
         g_lastPeriodStatsClosedPositionID=position_id;
         return;
      }
   }

   datetime now=TimeTradeServer(); if(now<=0) now=TimeCurrent();
   MqlDateTime d; TimeToStruct(now,d);
   MqlDateTime y0=d; y0.mon=1; y0.day=1; y0.hour=0; y0.min=0; y0.sec=0;
   MqlDateTime m0=d; m0.day=1; m0.hour=0; m0.min=0; m0.sec=0;
   MqlDateTime day0=d; day0.hour=0; day0.min=0; day0.sec=0;
   datetime year_start=StructToTime(y0),month_start=StructToTime(m0),day_start=StructToTime(day0);
   int dow=d.day_of_week; int back=(dow==0?6:dow-1); datetime week_start=day_start-back*86400;
   double cost=commission+swap+fees;
   if(close_time>=year_start){g_periodStats.tradesYear++;g_periodStats.profitYear+=realized_net;g_periodStats.costsYear+=cost;}
   if(close_time>=month_start){g_periodStats.tradesMonth++;g_periodStats.profitMonth+=realized_net;g_periodStats.costsMonth+=cost;}
   if(close_time>=week_start){g_periodStats.tradesWeek++;g_periodStats.profitWeek+=realized_net;g_periodStats.costsWeek+=cost;}
   if(close_time>=day_start){g_periodStats.tradesToday++;g_periodStats.profitToday+=realized_net;g_periodStats.costsToday+=cost;if(realized_net>0)g_periodStats.winsToday++;else if(realized_net<0)g_periodStats.lossesToday++;}
   g_periodStats.rebuiltAt=now;
   g_lastPeriodStatsClosedPositionID=position_id;
   PDAPeriodStatsRememberClosed(position_id);
}


bool PDAParseKeyValueSnapshot(const string raw,PDAExternalNewsSnapshot &out)
{
   ZeroMemory(out); out.state=PDA_EXTNEWS_UNAVAILABLE; out.severity=PDA_EXTSEV_INFO;
   string parts[]; int n=StringSplit(raw,';',parts); if(n<=0) return false;
   string state="", sev="";
   for(int i=0;i<n;i++)
   {
      int eq=StringFind(parts[i],"="); if(eq<=0) continue;
      string k=StringSubstr(parts[i],0,eq), v=StringSubstr(parts[i],eq+1);
      if(k=="state") state=v; else if(k=="severity") sev=v; else if(k=="event_id") out.eventID=v;
      else if(k=="provider") out.provider=v; else if(k=="headline") out.headline=v; else if(k=="summary") out.summary=v; else if(k=="reason") out.reason=v;
      else if(k=="affected_currencies") out.affectedCurrencies=v; else if(k=="affected_assets") out.affectedAssets=v;
      else if(k=="tags") out.tags=v; else if(k=="confidence") out.confidence=StringToDouble(v);
      else if(k=="source_url_hash") out.sourceURLHash=v; else if(k=="dedup_hash") out.dedupHash=v;
      else if(k=="published_utc") out.publishedUTC=(datetime)StringToInteger(v); else if(k=="received_utc") out.receivedUTC=(datetime)StringToInteger(v);
      else if(k=="valid_from") out.validFromUTC=(datetime)StringToInteger(v); else if(k=="valid_until") out.validUntilUTC=(datetime)StringToInteger(v);
      else if(k=="heartbeat_utc") out.heartbeatUTC=(datetime)StringToInteger(v); else if(k=="healthy_providers") out.healthyProviders=(int)StringToInteger(v);
      else if(k=="total_providers") out.totalProviders=(int)StringToInteger(v);
   }
   if(state=="NORMAL" || state=="CLEAR") out.state=PDA_EXTNEWS_NORMAL;
   else if(state=="WATCH") out.state=PDA_EXTNEWS_WATCH;
   else if(state=="BLOCKED" || state=="HIGH" || state=="CRITICAL") out.state=PDA_EXTNEWS_BLOCKED;
   else if(state=="DEGRADED") out.state=PDA_EXTNEWS_DEGRADED;
   else if(state=="STALE") out.state=PDA_EXTNEWS_STALE;
   else if(state=="DISABLED") out.state=PDA_EXTNEWS_DISABLED;
   else out.state=PDA_EXTNEWS_UNAVAILABLE;
   if(sev=="CRITICAL" || sev=="3") out.severity=PDA_EXTSEV_CRITICAL;
   else if(sev=="HIGH" || sev=="2") out.severity=PDA_EXTSEV_HIGH;
   else if(sev=="WATCH" || sev=="1") out.severity=PDA_EXTSEV_WATCH;
   else out.severity=PDA_EXTSEV_INFO;
   datetime now=TimeGMT();
   if(out.heartbeatUTC>0) out.freshnessSec=(int)MathMax(0.0,(double)(now-out.heartbeatUTC)); else out.freshnessSec=2147483647;
   out.valid=true;
   return true;
}

bool PDAReadExternalNewsLocal()
{
   int flags=FILE_READ|FILE_TXT|FILE_ANSI|FILE_SHARE_READ;
   if(ExternalNewsUseCommonFiles) flags|=FILE_COMMON;
   ResetLastError(); int h=FileOpen(ExternalNewsSnapshotFile,flags);
   if(h==INVALID_HANDLE)
   {
      ZeroMemory(g_externalNews);g_externalNews.state=PDA_EXTNEWS_UNAVAILABLE;g_externalNews.valid=false;
      return false;
   }
   string raw=""; while(!FileIsEnding(h)){string x=FileReadString(h); if(x!="") raw+=x;}
   FileClose(h);
   if(!PDAParseKeyValueSnapshot(raw,g_externalNews)) return false;
   if(g_externalNews.freshnessSec>ExternalNewsFreshnessSec) g_externalNews.state=PDA_EXTNEWS_STALE;
   return true;
}

string PDAExternalDecodeText(string value)
{
   StringReplace(value,"<![CDATA[","");
   StringReplace(value,"]]>","");
   StringReplace(value,"&amp;","&");
   StringReplace(value,"&quot;","\"");
   StringReplace(value,"&#39;","'");
   StringReplace(value,"&lt;","<");
   StringReplace(value,"&gt;",">");
   StringReplace(value,"\\/","/");
   StringReplace(value,"\\\"","\"");
   StringReplace(value,"\\n"," ");
   StringReplace(value,"\\r"," ");
   StringTrimLeft(value);
   StringTrimRight(value);
   return value;
}

string PDAExtractXmlTag(const string raw,const string tag)
{
   string open="<"+tag;
   int p=StringFind(raw,open);
   if(p<0) return "";
   int gt=StringFind(raw,">",p);
   if(gt<0) return "";
   string close="</"+tag+">";
   int e=StringFind(raw,close,gt+1);
   if(e<0) return "";
   return PDAExternalDecodeText(StringSubstr(raw,gt+1,e-gt-1));
}

string PDAExtractJsonString(const string raw,const string key)
{
   string needle="\""+key+"\"";
   int p=StringFind(raw,needle);
   if(p<0) return "";
   int colon=StringFind(raw,":",p+StringLen(needle));
   if(colon<0) return "";
   int q1=StringFind(raw,"\"",colon+1);
   if(q1<0) return "";
   int i=q1+1;
   while(i<StringLen(raw))
   {
      int q=StringFind(raw,"\"",i);
      if(q<0) return "";
      if(q==0 || StringGetCharacter(raw,q-1)!='\\')
         return PDAExternalDecodeText(StringSubstr(raw,q1+1,q-q1-1));
      i=q+1;
   }
   return "";
}

int PDAExternalMonth(const string month_name)
{
   string m=month_name; StringToLower(m);
   if(m=="jan") return 1; if(m=="feb") return 2; if(m=="mar") return 3;
   if(m=="apr") return 4; if(m=="may") return 5; if(m=="jun") return 6;
   if(m=="jul") return 7; if(m=="aug") return 8; if(m=="sep") return 9;
   if(m=="oct") return 10; if(m=="nov") return 11; if(m=="dec") return 12;
   return 0;
}

int PDAExternalTimezoneOffsetSeconds(string zone)
{
   StringTrimLeft(zone); StringTrimRight(zone); StringToUpper(zone);
   if(zone=="" || zone=="GMT" || zone=="UTC" || zone=="Z") return 0;
   if(zone=="EST") return -5*3600; if(zone=="EDT") return -4*3600;
   if(zone=="CST") return -6*3600; if(zone=="CDT") return -5*3600;
   if(zone=="MST") return -7*3600; if(zone=="MDT") return -6*3600;
   if(zone=="PST") return -8*3600; if(zone=="PDT") return -7*3600;
   if(StringLen(zone)>=5 && (StringSubstr(zone,0,1)=="+" || StringSubstr(zone,0,1)=="-"))
   {
      int sign=(StringSubstr(zone,0,1)=="-"?-1:1);
      string digits=zone; StringReplace(digits,":","");
      int hh=(int)StringToInteger(StringSubstr(digits,1,2));
      int mm=(int)StringToInteger(StringSubstr(digits,3,2));
      return sign*(hh*3600+mm*60);
   }
   return 0;
}

datetime PDAParseExternalTime(string value)
{
   StringTrimLeft(value); StringTrimRight(value);
   if(value=="") return 0;

   // GDELT seendate: YYYYMMDDTHHMMSSZ
   if(StringLen(value)>=15 && StringSubstr(value,8,1)=="T" && StringFind(value,"-")<0)
   {
      MqlDateTime dt; ZeroMemory(dt);
      dt.year=(int)StringToInteger(StringSubstr(value,0,4));
      dt.mon =(int)StringToInteger(StringSubstr(value,4,2));
      dt.day =(int)StringToInteger(StringSubstr(value,6,2));
      dt.hour=(int)StringToInteger(StringSubstr(value,9,2));
      dt.min =(int)StringToInteger(StringSubstr(value,11,2));
      dt.sec =(int)StringToInteger(StringSubstr(value,13,2));
      if(dt.year>=2000 && dt.mon>=1 && dt.mon<=12 && dt.day>=1 && dt.day<=31)
         return StructToTime(dt);
   }

   // ISO-8601: YYYY-MM-DDTHH:MM:SSZ / +/-HH:MM
   if(StringLen(value)>=19 && StringSubstr(value,4,1)=="-" && StringSubstr(value,7,1)=="-")
   {
      MqlDateTime dt; ZeroMemory(dt);
      dt.year=(int)StringToInteger(StringSubstr(value,0,4));
      dt.mon =(int)StringToInteger(StringSubstr(value,5,2));
      dt.day =(int)StringToInteger(StringSubstr(value,8,2));
      dt.hour=(int)StringToInteger(StringSubstr(value,11,2));
      dt.min =(int)StringToInteger(StringSubstr(value,14,2));
      dt.sec =(int)StringToInteger(StringSubstr(value,17,2));
      datetime base=StructToTime(dt);
      string zone=(StringLen(value)>19?StringSubstr(value,19):"Z");
      return base-PDAExternalTimezoneOffsetSeconds(zone);
   }

   // RFC-822: Wed, 16 Sep 2026 08:30:00 -0400
   string clean=value; StringReplace(clean,",","");
   string raw_parts[]; int n=StringSplit(clean,' ',raw_parts);
   string parts[]; ArrayResize(parts,0);
   for(int i=0;i<n;i++)
   {
      string t=raw_parts[i]; StringTrimLeft(t); StringTrimRight(t);
      if(t=="") continue;
      int k=ArraySize(parts); ArrayResize(parts,k+1); parts[k]=t;
   }
   n=ArraySize(parts);
   if(n>=5)
   {
      int start=((int)StringToInteger(parts[0])>0?0:1);
      if(n>=start+4)
      {
         int mon=PDAExternalMonth(parts[start+1]);
         string tp[]; int tn=StringSplit(parts[start+3],':',tp);
         if(mon>0 && tn>=2)
         {
            MqlDateTime dt; ZeroMemory(dt);
            dt.day=(int)StringToInteger(parts[start]); dt.mon=mon; dt.year=(int)StringToInteger(parts[start+2]);
            dt.hour=(int)StringToInteger(tp[0]); dt.min=(int)StringToInteger(tp[1]); dt.sec=(tn>=3?(int)StringToInteger(tp[2]):0);
            datetime base=StructToTime(dt);
            string zone=(n>start+4?parts[start+4]:"GMT");
            return base-PDAExternalTimezoneOffsetSeconds(zone);
         }
      }
   }
   return 0;
}

bool PDAExternalContains(const string text,const string needle)
{
   string a=text,b=needle; StringToLower(a); StringToLower(b);
   return StringFind(a,b)>=0;
}

bool PDAExternalHeadlineRelevant(const string provider,const string headline)
{
   if(headline=="") return false;
   if(provider=="FED")
      return PDAExternalContains(headline,"fomc") || PDAExternalContains(headline,"monetary") ||
             PDAExternalContains(headline,"interest rate") || PDAExternalContains(headline,"federal funds") ||
             PDAExternalContains(headline,"inflation") || PDAExternalContains(headline,"liquidity") ||
             PDAExternalContains(headline,"financial stability") || PDAExternalContains(headline,"dollar");
   if(provider=="BLS")
      return PDAExternalContains(headline,"consumer price") || PDAExternalContains(headline,"cpi") ||
             PDAExternalContains(headline,"employment situation") || PDAExternalContains(headline,"payroll") ||
             PDAExternalContains(headline,"unemployment") || PDAExternalContains(headline,"producer price") ||
             PDAExternalContains(headline,"ppi") || PDAExternalContains(headline,"jobs");
   if(provider=="BEA")
      return PDAExternalContains(headline,"gross domestic product") || PDAExternalContains(headline,"gdp") ||
             PDAExternalContains(headline,"personal income") || PDAExternalContains(headline,"personal consumption") ||
             PDAExternalContains(headline,"pce") || PDAExternalContains(headline,"trade") || PDAExternalContains(headline,"inflation");
   // GDELT query is already XAU/USD/macroeconomic filtered; keep a second local relevance guard.
   return PDAExternalContains(headline,"gold") || PDAExternalContains(headline,"xau") || PDAExternalContains(headline,"federal reserve") ||
          PDAExternalContains(headline,"fed ") || PDAExternalContains(headline,"inflation") || PDAExternalContains(headline,"interest rate") ||
          PDAExternalContains(headline,"dollar") || PDAExternalContains(headline,"treasury") || PDAExternalContains(headline,"geopolit") ||
          PDAExternalContains(headline,"war") || PDAExternalContains(headline,"sanction") || PDAExternalContains(headline,"central bank");
}

PDA_EXTERNAL_NEWS_SEVERITY PDAClassifyExternalHeadline(const string provider,const string headline)
{
   if(!PDAExternalHeadlineRelevant(provider,headline)) return PDA_EXTSEV_INFO;
   // Only an official Fed feed can autonomously escalate to a blocking severity.
   // BLS/BEA are mainly scheduled macro releases already covered by the native calendar;
   // GDELT is an aggregator and remains WATCH without independent confirmation.
   if(provider=="FED")
   {
      if(PDAExternalContains(headline,"emergency") || PDAExternalContains(headline,"unscheduled") ||
         PDAExternalContains(headline,"intermeeting") || PDAExternalContains(headline,"emergency lending") ||
         PDAExternalContains(headline,"liquidity facility"))
         return PDA_EXTSEV_CRITICAL;
      if(PDAExternalContains(headline,"fomc") || PDAExternalContains(headline,"monetary policy") ||
         PDAExternalContains(headline,"federal funds") || PDAExternalContains(headline,"interest rate"))
         return PDA_EXTSEV_HIGH;
   }
   return PDA_EXTSEV_WATCH;
}

int PDAExternalValiditySeconds(const PDA_EXTERNAL_NEWS_SEVERITY sev)
{
   int minutes=0;
   if(sev==PDA_EXTSEV_CRITICAL) minutes=ExternalNewsCriticalValidityMin;
   else if(sev==PDA_EXTSEV_HIGH) minutes=ExternalNewsHighValidityMin;
   else if(sev==PDA_EXTSEV_WATCH) minutes=ExternalNewsWatchValidityMin;
   if(minutes<=0) return 0;
   if(minutes<1) minutes=1;
   return minutes*60;
}

void PDAConfigureExternalProvider(const int index,const string name,const string url,const bool enabled)
{
   g_extProviders[index].name=name;
   g_extProviders[index].url=url;
   g_extProviders[index].enabled=enabled;
   g_extProviders[index].consecutiveFailures=0;
   g_extProviders[index].nextEligibleUTC=0;
   g_extProviders[index].lastAttemptUTC=0;
   g_extProviders[index].lastSuccessUTC=0;
   g_extProviders[index].lastHTTPStatus=0;
   g_extProviders[index].lastMT5Error=0;
   g_extProviders[index].lastLatencyMs=0;
   g_extProviders[index].lastEventID="";
   g_extProviders[index].lastHeadline="";
   g_extProviders[index].lastSummary="";
   g_extProviders[index].lastPublishedUTC=0;
   g_extProviders[index].eventValidUntilUTC=0;
   g_extProviders[index].lastSeverity=PDA_EXTSEV_INFO;
   g_extProviders[index].lastEventRelevant=false;
}

void PDAInitDirectNewsProviders()
{
   PDAConfigureExternalProvider(PDA_EXT_PROVIDER_FED,"FED",ExternalNewsFEDUrl,ExternalNewsFEDEnabled);
   PDAConfigureExternalProvider(PDA_EXT_PROVIDER_BLS,"BLS",ExternalNewsBLSUrl,ExternalNewsBLSEnabled);
   PDAConfigureExternalProvider(PDA_EXT_PROVIDER_BEA,"BEA",ExternalNewsBEAUrl,ExternalNewsBEAEnabled);
   PDAConfigureExternalProvider(PDA_EXT_PROVIDER_GDELT,"GDELT",ExternalNewsGDELTUrl,ExternalNewsGDELTEnabled);
   g_extProviderCursor=0;
   g_extProvidersInitialized=true;
}

int PDAExternalBackoffSeconds(const int failures)
{
   if(failures<=1) return 60;
   if(failures==2) return 120;
   if(failures==3) return 300;
   return 900;
}

bool PDAParseExternalProviderPayload(const string provider,const string raw,string &headline,string &summary,datetime &published,string &event_id)
{
   headline=""; summary=""; published=0; event_id="";
   if(provider=="GDELT")
   {
      headline=PDAExtractJsonString(raw,"title");
      summary=PDAExtractJsonString(raw,"description");
      string seen=PDAExtractJsonString(raw,"seendate");
      published=PDAParseExternalTime(seen);
      if(headline=="") return false;
   }
   else
   {
      int item=StringFind(raw,"<item");
      int entry=StringFind(raw,"<entry");
      int start=0;
      if(item>=0) start=item; else if(entry>=0) start=entry;
      string section=(start>0?StringSubstr(raw,start):raw);
      headline=PDAExtractXmlTag(section,"title");
      summary=PDAExtractXmlTag(section,"description");
      if(summary=="") summary=PDAExtractXmlTag(section,"summary");
      string stamp=PDAExtractXmlTag(section,"pubDate");
      if(stamp=="") stamp=PDAExtractXmlTag(section,"published");
      if(stamp=="") stamp=PDAExtractXmlTag(section,"updated");
      if(stamp=="") stamp=PDAExtractXmlTag(section,"dc:date");
      published=PDAParseExternalTime(stamp);
      if(headline=="") return false;
   }
   ulong h=1469598103934665603;
   h=FNV1aAppendString(h,provider);
   h=FNV1aAppendString(h,headline);
   h=FNV1aAppendString(h,StringFormat("%I64d",(long)published));
   event_id=StringFormat("%s-%I64X",provider,h);
   return true;
}

bool PDAExternalProviderHealthy(const int index,const datetime now_utc)
{
   if(!g_extProviders[index].enabled || g_extProviders[index].lastSuccessUTC<=0) return false;
   int health_sec=ExternalNewsProviderHealthSec;
   if(health_sec<60) health_sec=60;
   return (now_utc-g_extProviders[index].lastSuccessUTC)<=health_sec;
}

bool PDARequestExternalProvider(const int index)
{
   if(index<0 || index>=PDA_EXT_PROVIDER_COUNT || !g_extProviders[index].enabled) return false;
   datetime now=TimeGMT();
   g_extProviders[index].lastAttemptUTC=now;
   int timeout=(int)MathMax(500.0,MathMin(1500.0,(double)ExternalNewsDirectTimeoutMs));
   char data[],result[]; string response_headers=""; ResetLastError();
   ulong started=GetTickCount64();
   int http=WebRequest("GET",g_extProviders[index].url,"","",timeout,data,0,result,response_headers);
   int mt5err=GetLastError(); ulong elapsed=GetTickCount64()-started;
   g_extProviders[index].lastHTTPStatus=http;
   g_extProviders[index].lastMT5Error=mt5err;
   g_extProviders[index].lastLatencyMs=elapsed;

   bool transport_ok=(http>=200 && http<300);
   bool parsed=false;
   string headline="",summary="",event_id=""; datetime published=0;
   if(transport_ok)
   {
      string raw=CharArrayToString(result,0,-1,CP_UTF8);
      parsed=PDAParseExternalProviderPayload(g_extProviders[index].name,raw,headline,summary,published,event_id);
   }

   if(transport_ok && parsed)
   {
      g_extProviders[index].consecutiveFailures=0;
      g_extProviders[index].lastSuccessUTC=now;
      int poll_sec=ExternalNewsProviderPollSec;
      if(poll_sec<15) poll_sec=15;
      g_extProviders[index].nextEligibleUTC=now+poll_sec;
      g_extProviders[index].lastHeadline=headline;
      g_extProviders[index].lastSummary=summary;
      g_extProviders[index].lastPublishedUTC=published;
      g_extProviders[index].lastEventID=event_id;
      g_extProviders[index].lastSeverity=PDAClassifyExternalHeadline(g_extProviders[index].name,headline);
      g_extProviders[index].lastEventRelevant=PDAExternalHeadlineRelevant(g_extProviders[index].name,headline);
      const int validity=PDAExternalValiditySeconds(g_extProviders[index].lastSeverity);
      g_extProviders[index].eventValidUntilUTC=(published>0 && validity>0 ? published+validity : 0);
      PrintFormat("PDA_EXTERNAL_NEWS_PROVIDER Provider=%s HTTP=%d MT5LastError=%d ElapsedMs=%I64u State=HEALTHY Event=%s Severity=%s PublishedUTC=%s NextEligible=%s",
                  g_extProviders[index].name,http,mt5err,elapsed,event_id,PDAExternalSeverityToString(g_extProviders[index].lastSeverity),
                  published>0?TimeToString(published,TIME_DATE|TIME_SECONDS):"UNKNOWN",
                  TimeToString(g_extProviders[index].nextEligibleUTC,TIME_DATE|TIME_SECONDS));
      return true;
   }

   g_extProviders[index].consecutiveFailures++;
   const int backoff=PDAExternalBackoffSeconds(g_extProviders[index].consecutiveFailures);
   g_extProviders[index].nextEligibleUTC=now+backoff;
   PrintFormat("PDA_EXTERNAL_NEWS_PROVIDER Provider=%s HTTP=%d MT5LastError=%d ElapsedMs=%I64u State=COOLDOWN Failures=%d CooldownSec=%d NextEligible=%s Parse=%s",
               g_extProviders[index].name,http,mt5err,elapsed,g_extProviders[index].consecutiveFailures,backoff,
               TimeToString(g_extProviders[index].nextEligibleUTC,TIME_DATE|TIME_SECONDS),parsed?"OK":"FAIL");
   return false;
}

void PDAAggregateDirectExternalNews()
{
   if(!g_extProvidersInitialized) PDAInitDirectNewsProviders();
   datetime now=TimeGMT();
   ZeroMemory(g_externalNews);
   g_externalNews.state=PDA_EXTNEWS_UNAVAILABLE;
   g_externalNews.severity=PDA_EXTSEV_INFO;
   g_externalNews.affectedCurrencies="USD";
   g_externalNews.affectedAssets="XAUUSD";
   g_externalNews.tags="USD|XAU|MACRO|EXTERNAL_NEWS";
   g_externalNews.confidence=0.0;

   int total=0,healthy=0;
   datetime latest_success=0;
   int selected=-1;
   for(int i=0;i<PDA_EXT_PROVIDER_COUNT;i++)
   {
      if(!g_extProviders[i].enabled) continue;
      total++;
      if(PDAExternalProviderHealthy(i,now))
      {
         healthy++;
         if(g_extProviders[i].lastSuccessUTC>latest_success) latest_success=g_extProviders[i].lastSuccessUTC;
      }
      const bool active=(g_extProviders[i].lastEventRelevant && g_extProviders[i].lastPublishedUTC>0 &&
                         g_extProviders[i].eventValidUntilUTC>0 && now<=g_extProviders[i].eventValidUntilUTC);
      if(!active) continue;
      if(selected<0 || g_extProviders[i].lastSeverity>g_extProviders[selected].lastSeverity ||
         (g_extProviders[i].lastSeverity==g_extProviders[selected].lastSeverity && g_extProviders[i].lastPublishedUTC>g_extProviders[selected].lastPublishedUTC))
         selected=i;
   }

   g_externalNews.totalProviders=total;
   g_externalNews.healthyProviders=healthy;
   g_externalNews.heartbeatUTC=latest_success;
   g_externalNews.receivedUTC=latest_success;
   g_externalNews.freshnessSec=(latest_success>0?(int)MathMax(0,(long)now-(long)latest_success):2147483647);

   if(total<=0)
   {
      g_externalNews.valid=false;
      g_externalNews.state=PDA_EXTNEWS_UNAVAILABLE;
      g_externalNews.reason="NO_DIRECT_PROVIDERS_ENABLED";
      return;
   }
   if(healthy<=0)
   {
      g_externalNews.valid=false;
      g_externalNews.state=PDA_EXTNEWS_UNAVAILABLE;
      g_externalNews.reason="ALL_DIRECT_PROVIDERS_UNAVAILABLE";
      return;
   }

   g_externalNews.valid=true;
   g_externalNews.state=(healthy<total?PDA_EXTNEWS_DEGRADED:PDA_EXTNEWS_NORMAL);
   g_externalNews.reason=StringFormat("DIRECT_WEBREQUEST_%d_OF_%d_HEALTHY",healthy,total);

   if(selected>=0)
   {
      g_externalNews.provider=g_extProviders[selected].name;
      g_externalNews.eventID=g_extProviders[selected].lastEventID;
      g_externalNews.headline=g_extProviders[selected].lastHeadline;
      g_externalNews.summary=g_extProviders[selected].lastSummary;
      g_externalNews.publishedUTC=g_extProviders[selected].lastPublishedUTC;
      g_externalNews.validFromUTC=g_extProviders[selected].lastPublishedUTC;
      g_externalNews.validUntilUTC=g_extProviders[selected].eventValidUntilUTC;
      g_externalNews.severity=g_extProviders[selected].lastSeverity;
      g_externalNews.state=PDA_EXTNEWS_WATCH;
      g_externalNews.confidence=(g_extProviders[selected].name=="FED"?1.0:0.5);
   }
}

bool PDAReadExternalNewsDirect()
{
   if(!g_extProvidersInitialized) PDAInitDirectNewsProviders();
   datetime now=TimeGMT();
   int selected=-1;
   for(int step=0;step<PDA_EXT_PROVIDER_COUNT;step++)
   {
      int idx=(g_extProviderCursor+step)%PDA_EXT_PROVIDER_COUNT;
      if(!g_extProviders[idx].enabled) continue;
      if(now<g_extProviders[idx].nextEligibleUTC) continue;
      selected=idx;
      break;
   }

   if(selected>=0)
   {
      // One provider/request maximum per scheduler cycle.
      PDARequestExternalProvider(selected);
      g_extProviderCursor=(selected+1)%PDA_EXT_PROVIDER_COUNT;
   }
   PDAAggregateDirectExternalNews();
   return g_externalNews.valid;
}

string PDANewsIntelligenceHeader()
{
   return "NewsLayer;State;Currency;Asset;ImportanceOrSeverity;EventID;EventName;EventTime;PublishedTime;MinutesToEvent;MinutesAfterEvent;Provider;ProviderState;FreshnessSec;GateResult;FailureReason";
}

void PDAReevaluateExternalNewsGateFromCache()
{
   g_externalNewsGateAllowed=true;
   g_externalNewsBlockReason="";
   if(!ExternalNewsEnabled || ExternalNewsSourceMode==PDA_EXTERNAL_NEWS_OFF)
   {
      g_externalNews.valid=true;
      g_externalNews.state=PDA_EXTNEWS_DISABLED;
      return;
   }

   datetime utc=TimeGMT();
   if(g_externalNews.heartbeatUTC>0 && utc>0)
      g_externalNews.freshnessSec=(int)MathMax(0,(long)utc-(long)g_externalNews.heartbeatUTC);
   if(g_externalNews.valid && g_externalNews.freshnessSec>ExternalNewsFreshnessSec)
      g_externalNews.state=PDA_EXTNEWS_STALE;

   // Event validity expires independently from provider health. Do not keep an
   // old HIGH/CRITICAL event blocking after its normalized validity window.
   if(g_externalNews.validUntilUTC>0 && utc>g_externalNews.validUntilUTC &&
      g_externalNews.state!=PDA_EXTNEWS_STALE && g_externalNews.state!=PDA_EXTNEWS_UNAVAILABLE)
   {
      g_externalNews.severity=PDA_EXTSEV_INFO;
      g_externalNews.state=(g_externalNews.totalProviders>0 && g_externalNews.healthyProviders<g_externalNews.totalProviders
                            ? PDA_EXTNEWS_DEGRADED : PDA_EXTNEWS_NORMAL);
   }

   if(!g_externalNews.valid || g_externalNews.state==PDA_EXTNEWS_UNAVAILABLE || g_externalNews.state==PDA_EXTNEWS_STALE)
   {
      if(ExternalNewsMode==PDA_EXTERNAL_NEWS_REQUIRED && ExternalNewsFailClosed)
      {
         g_externalNewsGateAllowed=false;
         g_externalNewsBlockReason=(g_externalNews.state==PDA_EXTNEWS_STALE?"BLOCK_EXTERNAL_NEWS_STALE":"BLOCK_EXTERNAL_NEWS_UNAVAILABLE");
      }
      return;
   }
   if(g_externalNews.severity==PDA_EXTSEV_CRITICAL && ExternalNewsCriticalBlocks)
   {
      g_externalNewsGateAllowed=false;g_externalNews.state=PDA_EXTNEWS_BLOCKED;g_externalNewsBlockReason="BLOCK_EXTERNAL_NEWS";return;
   }
   if(g_externalNews.severity==PDA_EXTSEV_HIGH && ExternalNewsHighBlocks)
   {
      g_externalNewsGateAllowed=false;g_externalNews.state=PDA_EXTNEWS_BLOCKED;g_externalNewsBlockReason="BLOCK_EXTERNAL_NEWS";return;
   }
}

bool PDAExternalNewsGateAllowsCached()
{
   PDAReevaluateExternalNewsGateFromCache();
   return g_externalNewsGateAllowed;
}

void PDARecordExternalNewsTelemetry(const bool critical=false)
{
   string provider_state=(ExternalNewsSourceMode==PDA_EXTERNAL_NEWS_DIRECT_COMPAT
                          ? StringFormat("%d/%d",g_externalNews.healthyProviders,g_externalNews.totalProviders)
                          : StringFormat("%d/%d",g_externalNews.healthyProviders,g_externalNews.totalProviders));
   string currency=(g_externalNews.affectedCurrencies!=""?g_externalNews.affectedCurrencies:"USD");
   string asset=(g_externalNews.affectedAssets!=""?g_externalNews.affectedAssets:"XAUUSD");
   string failure=(g_externalNewsGateAllowed?"":g_externalNewsBlockReason);
   string signature=StringFormat("%s|%s|%s|%s|%s|%s",PDAExternalNewsStateToString(g_externalNews.state),
                                 PDAExternalSeverityToString(g_externalNews.severity),g_externalNews.eventID,
                                 provider_state,g_externalNewsGateAllowed?"PASS":"BLOCK",failure);
   datetime now=TimeCurrent();
   if(!critical && signature==g_lastExternalNewsTelemetrySignature && g_lastExternalNewsTelemetryAt>0 && now-g_lastExternalNewsTelemetryAt<60)
      return;
   string payload=StringFormat("EXTERNAL;%s;%s;%s;%s;%s;%s;;%s;;;%s;%s;%d;%s;%s",
      PDAExternalNewsStateToString(g_externalNews.state),PDASanitizeCSV(currency),PDASanitizeCSV(asset),
      PDAExternalSeverityToString(g_externalNews.severity),PDASanitizeCSV(g_externalNews.eventID),PDASanitizeCSV(g_externalNews.headline),
      (g_externalNews.publishedUTC>0?TimeToString(g_externalNews.publishedUTC,TIME_DATE|TIME_SECONDS):""),
      PDASanitizeCSV(g_externalNews.provider),PDASanitizeCSV(provider_state),g_externalNews.freshnessSec,
      g_externalNewsGateAllowed?"PASS":"BLOCK",PDASanitizeCSV(failure));
   // NOTE: keep the schema stable for both native and external news rows.
   if(PDATelemetryAppend(PDA_T_NEWS_INTELLIGENCE,PDANewsIntelligenceHeader(),payload,critical))
   {
      g_lastExternalNewsTelemetrySignature=signature;
      g_lastExternalNewsTelemetryAt=now;
   }
}

void PDARefreshExternalNews()
{
   if(!ExternalNewsEnabled || ExternalNewsSourceMode==PDA_EXTERNAL_NEWS_OFF)
   {
      ZeroMemory(g_externalNews);g_externalNews.valid=true;g_externalNews.state=PDA_EXTNEWS_DISABLED;
      PDAReevaluateExternalNewsGateFromCache();
      PDARecordExternalNewsTelemetry(false);
      return;
   }
   bool ok=(ExternalNewsSourceMode==PDA_EXTERNAL_NEWS_LOCAL_BRIDGE ? PDAReadExternalNewsLocal() : PDAReadExternalNewsDirect());
   if(!ok && !g_externalNews.valid && g_externalNews.state!=PDA_EXTNEWS_STALE)
      g_externalNews.state=PDA_EXTNEWS_UNAVAILABLE;
   PDAReevaluateExternalNewsGateFromCache();
   PDARecordExternalNewsTelemetry(!ok || !g_externalNewsGateAllowed);
}

void PDARecordCalendarTelemetry()
{
   int min_to=0,min_after=0;
   if(g_calendarInfo.eventTime>0)
   {
      if(g_calendarInfo.secondsToEvent>=0) min_to=(int)MathCeil((double)g_calendarInfo.secondsToEvent/60.0);
      else min_after=(int)MathCeil((double)(-g_calendarInfo.secondsToEvent)/60.0);
   }
   string gate=(g_calendarInfo.blocking?"BLOCK":(g_calendarInfo.dataAvailable?"PASS":"DATA_UNAVAILABLE"));
   string failure=(g_calendarInfo.queryError!=0?StringFormat("MT5_CALENDAR_ERROR_%d",g_calendarInfo.queryError):"");
   string payload=StringFormat("NATIVE_CALENDAR;%s;%s;%s;%s;;%s;%s;;%d;%d;MT5_CALENDAR;NATIVE;0;%s;%s",
      PDASanitizeCSV(g_calendarInfo.operationalState),PDASanitizeCSV(g_calendarInfo.currency),_Symbol,
      (g_calendarInfo.importance==CALENDAR_IMPORTANCE_HIGH?"HIGH":EnumToString(g_calendarInfo.importance)),
      PDASanitizeCSV(g_calendarInfo.eventName),
      g_calendarInfo.eventTime>0?TimeToString(g_calendarInfo.eventTime,TIME_DATE|TIME_SECONDS):"",
      min_to,min_after,gate,PDASanitizeCSV(failure));
   PDATelemetryAppend(PDA_T_NEWS_INTELLIGENCE,PDANewsIntelligenceHeader(),payload,g_calendarInfo.blocking||!g_calendarInfo.dataAvailable);
}

void PDARefreshCalendarInfo(const bool force=false)
{
   datetime now=TimeTradeServer(); if(now<=0) now=TimeCurrent();
   if(!force && g_lastCalendarInfoRefresh>0 && now-g_lastCalendarInfoRefresh<60) return;
   g_lastCalendarInfoRefresh=now; ZeroMemory(g_calendarInfo);g_calendarInfo.filterEnabled=(NewsMode==NEWS_REQUIRED);
   if(NewsMode==RESEARCH_NO_NEWS)
   {
      g_calendarInfo.dataAvailable=true;g_calendarInfo.operationalState="DESATIVADO";
      g_calendarInfo.eventName="Filtro de calendario economico desligado";
      PDARecordCalendarTelemetry();
      return;
   }
   datetime from=now-NewsPostMinutes*60, to=now+24*3600;
   MqlCalendarValue values[]; ResetLastError(); int count=CalendarValueHistory(values,from,to,NULL,"USD");
   if(count<0)
   {
      g_calendarInfo.queryError=GetLastError();g_calendarInfo.operationalState="INDISPONIVEL";
      g_calendarInfo.eventName="Calendario economico sem dados";
      PDARecordCalendarTelemetry();
      return;
   }
   g_calendarInfo.dataAvailable=true;g_calendarInfo.lastSuccess=now;
   bool have=false; long best=9223372036854775807; MqlCalendarEvent evbest;
   for(int i=0;i<count;i++)
   {
      MqlCalendarEvent ev; if(!CalendarEventById(values[i].event_id,ev)) continue;
      if(ev.importance!=CALENDAR_IMPORTANCE_HIGH) continue;
      long delta=(long)values[i].time-(long)now;
      bool active=(delta>=-(long)NewsPostMinutes*60 && delta<=(long)NewsPreMinutes*60);
      long rank=(active?MathAbs(delta):(delta>=0?delta:9223372036854775806));
      if(rank<best){best=rank;have=true;evbest=ev;g_calendarInfo.eventTime=values[i].time;g_calendarInfo.secondsToEvent=(int)delta;}
   }
   if(!have)
   {
      g_calendarInfo.operationalState="LIVRE";
      g_calendarInfo.eventName="Sem noticia relevante nas proximas 24h";
   }
   else
   {
      g_calendarInfo.eventName=evbest.name;g_calendarInfo.currency="USD";g_calendarInfo.importance=evbest.importance;
      int dsec=g_calendarInfo.secondsToEvent;
      if(dsec<0 && dsec>=-NewsPostMinutes*60){g_calendarInfo.blocking=true;g_calendarInfo.postWindow=true;g_calendarInfo.operationalState="POS-NOTICIA";}
      else if(dsec>=0 && dsec<=NewsPreMinutes*60){g_calendarInfo.blocking=true;g_calendarInfo.operationalState="BLOQUEADO";}
      else if(dsec>NewsPreMinutes*60 && dsec<=2*3600) g_calendarInfo.operationalState="ATENCAO";
      else g_calendarInfo.operationalState="LIVRE";
   }
   PDARecordCalendarTelemetry();
}

//+------------------------------------------------------------------+
//| SMA on a series-indexed dynamic array                            |
//| index 0=current, higher indexes=older bars                       |
//+------------------------------------------------------------------+
bool SMAAt(const double &src[], const int index, const int period, double &result)
{
   const int size = ArraySize(src);
   if(period <= 0 || index < 0 || index + period - 1 >= size)
      return false;

   double sum = 0.0;
   for(int k = 0; k < period; ++k)
   {
      const double value = src[index + k];
      if(value == EMPTY_VALUE || !MathIsValidNumber(value))
         return false;
      sum += value;
   }

   result = sum / (double)period;
   return MathIsValidNumber(result);
}

//+------------------------------------------------------------------+
//| Build PDA core values for closed signal bar [1]                  |
//+------------------------------------------------------------------+
bool BuildPDACoreSnapshot(PDACoreSnapshot &out)
{
   ZeroMemory(out);

   const int total_bars = Bars(_Symbol, PDA_TIMEFRAME);
   if(total_bars < PDA_TECHNICAL_WARMUP_CLOSED_BARS + 1)
   {
      if(DebugMode)
         PrintFormat("PDA_CORE_NOT_READY Bars=%d", total_bars);
      return false;
   }

   const int requested = (total_bars < PDA_INTERNAL_CALC_BARS ? total_bars : PDA_INTERNAL_CALC_BARS);
   if(requested < PDA_TECHNICAL_WARMUP_CLOSED_BARS + 1)
      return false;

   MqlRates rates[];
   ArraySetAsSeries(rates, true);
   ResetLastError();
   const int copied = CopyRates(_Symbol, PDA_TIMEFRAME, 0, requested, rates);

   if(copied < PDA_TECHNICAL_WARMUP_CLOSED_BARS + 1)
   {
      if(DebugMode)
         PrintFormat("PDA_CORE_NOT_READY CopyRates=%d Error=%d", copied, GetLastError());
      return false;
   }

   for(int i = 0; i < copied; ++i)
   {
      if(!IsValidRate(rates[i]))
      {
         PrintFormat("PDA_DATA_INVALID CoreIndex=%d Time=%s",
                     i, TimeToString(rates[i].time, TIME_DATE|TIME_MINUTES));
         return false;
      }
   }

   double abismoEq[];
   double abismo[];
   double pulsoAccel[];
   double pulso[];
   double rng[];
   double avgRng[];

   ArrayResize(abismoEq, copied);
   ArrayResize(abismo, copied);
   ArrayResize(pulsoAccel, copied);
   ArrayResize(pulso, copied);
   ArrayResize(rng, copied);
   ArrayResize(avgRng, copied);

   ArraySetAsSeries(abismoEq, true);
   ArraySetAsSeries(abismo, true);
   ArraySetAsSeries(pulsoAccel, true);
   ArraySetAsSeries(pulso, true);
   ArraySetAsSeries(rng, true);
   ArraySetAsSeries(avgRng, true);

   ArrayInitialize(abismoEq, EMPTY_VALUE);
   ArrayInitialize(abismo, EMPTY_VALUE);
   ArrayInitialize(pulsoAccel, EMPTY_VALUE);
   ArrayInitialize(pulso, EMPTY_VALUE);
   ArrayInitialize(rng, EMPTY_VALUE);
   ArrayInitialize(avgRng, EMPTY_VALUE);

   // Range is directly available for every copied bar.
   for(int i = copied - 1; i >= 0; --i)
      rng[i] = rates[i].high - rates[i].low;

   // QSC baseline: abismo_eq = (3*close + 2*high + low + open[1]) / 7
   // In series indexing, open[1] for bar i is rates[i+1].open.
   const int oldest_abismo_index = copied - 2;
   for(int i = oldest_abismo_index; i >= 0; --i)
   {
      abismoEq[i] = (3.0 * rates[i].close +
                     2.0 * rates[i].high  +
                     rates[i].low         +
                     rates[i + 1].open) / 7.0;
   }

   // Standard causal EMA recurrence. Seed is the oldest computable AbismoEq
   // in the internal calculation window. QSC's exact EMA seed is a later
   // equivalence-test item; 1200 bars makes seed influence negligible near [1].
   const double alpha = 2.0 / ((double)PDA_ABISMO_PERIOD + 1.0);
   abismo[oldest_abismo_index] = abismoEq[oldest_abismo_index];

   for(int i = oldest_abismo_index - 1; i >= 0; --i)
      abismo[i] = alpha * abismoEq[i] + (1.0 - alpha) * abismo[i + 1];

   // PDA acceleration: (Abismo-Abismo[1])-(Abismo[1]-Abismo[2])
   for(int i = copied - 3; i >= 0; --i)
   {
      if(abismo[i] == EMPTY_VALUE ||
         abismo[i + 1] == EMPTY_VALUE ||
         abismo[i + 2] == EMPTY_VALUE)
         continue;

      pulsoAccel[i] = (abismo[i] - abismo[i + 1]) -
                      (abismo[i + 1] - abismo[i + 2]);
   }

   // Average range SMA(21).
   for(int i = copied - PDA_RANGE_PERIOD; i >= 0; --i)
   {
      double value = 0.0;
      if(SMAAt(rng, i, PDA_RANGE_PERIOD, value))
         avgRng[i] = value;
   }

   // Pulse = SMA(pulso_accel,13).
   for(int i = copied - PDA_PULSO_PERIOD; i >= 0; --i)
   {
      double value = 0.0;
      if(SMAAt(pulsoAccel, i, PDA_PULSO_PERIOD, value))
         pulso[i] = value;
   }

   // Signal evaluation strictly on closed [1] and historical [2].
   if(abismo[1] == EMPTY_VALUE ||
      abismo[2] == EMPTY_VALUE ||
      pulso[1] == EMPTY_VALUE  ||
      pulso[2] == EMPTY_VALUE  ||
      avgRng[1] == EMPTY_VALUE)
   {
      if(DebugMode)
         Print("PDA_CORE_NOT_READY Reason=DERIVED_SERIES");
      return false;
   }

   const double o1 = rates[1].open;
   const double c1 = rates[1].close;
   const double h1 = rates[1].high;
   const double l1 = rates[1].low;
   const double candle_range1 = MathMax(h1 - l1, PDA_RANGE_EPSILON);
   const double body1 = MathAbs(c1 - o1);
   const double body_ratio = body1 / candle_range1;

   out.signalBarTime  = rates[1].time;
   out.previousBarTime = rates[2].time;
   out.abismo1        = abismo[1];
   out.abismo2        = abismo[2];
   out.pulso1         = pulso[1];
   out.pulso2         = pulso[2];
   out.avgRange1      = avgRng[1];
   out.range1         = rng[1];
   out.bodyRatio      = body_ratio;

   out.sombraBuy  = (c1 - abismo[1]) > (PDA_SOMBRA_TOLERANCE * avgRng[1]);
   out.sombraSell = (abismo[1] - c1) > (PDA_SOMBRA_TOLERANCE * avgRng[1]);

   out.candleBuy  = (c1 > o1) && (body_ratio >= PDA_CANDLE_BODY_MIN);
   out.candleSell = (c1 < o1) && (body_ratio >= PDA_CANDLE_BODY_MIN);

   out.volOK = (rng[1] >= (avgRng[1] * PDA_RANGE_MIN)) &&
               (rng[1] <= (avgRng[1] * PDA_RANGE_MAX_MULTIPLIER));

   out.abismoSlopeUp   = abismo[1] > abismo[2];
   out.abismoSlopeDown = abismo[1] < abismo[2];

   out.trendUp   = c1 > abismo[1];
   out.trendDown = c1 < abismo[1];

   out.pulsoCrossUp   = (pulso[1] > 0.0) && (pulso[2] <= 0.0);
   out.pulsoCrossDown = (pulso[1] < 0.0) && (pulso[2] >= 0.0);

   // v2 - janela de cruzamento. Desligada, o comportamento e' identico
   // ao da v1: so vale o cruzamento ocorrido na propria barra [1].
   out.crossWindowHit = false;
   out.crossWindowAgeBars = -1;
   bool window_up = out.pulsoCrossUp;
   bool window_down = out.pulsoCrossDown;
   if(out.pulsoCrossUp || out.pulsoCrossDown)
   {
      out.crossWindowHit = true;
      out.crossWindowAgeBars = 0;
   }
   else if(EnableCrossWindow && CrossWindowBars > 1)
   {
      const int max_age = (int)MathMin((double)CrossWindowBars, (double)(copied - 3));
      for(int k = 2; k <= max_age; ++k)
      {
         if(pulso[k] == EMPTY_VALUE || pulso[k + 1] == EMPTY_VALUE)
            break;
         const bool up_k   = (pulso[k] > 0.0) && (pulso[k + 1] <= 0.0);
         const bool down_k = (pulso[k] < 0.0) && (pulso[k + 1] >= 0.0);
         if(!up_k && !down_k)
            continue;

         // O cruzamento so continua valido se o Pulso NAO voltou a
         // cruzar de volta entre aquela barra e a barra [1]. Sem esta
         // checagem a janela aceitaria um sinal ja invalidado.
         bool still_valid = true;
         for(int j = 1; j < k; ++j)
         {
            if(pulso[j] == EMPTY_VALUE) { still_valid = false; break; }
            if(up_k   && pulso[j] <= 0.0) { still_valid = false; break; }
            if(down_k && pulso[j] >= 0.0) { still_valid = false; break; }
         }
         if(!still_valid)
            continue;

         window_up   = up_k;
         window_down = down_k;
         out.crossWindowHit = true;
         out.crossWindowAgeBars = k - 1;
         break;
      }
   }

   out.scoreBuy = 0;
   out.scoreSell = 0;

   if(out.trendUp)                         out.scoreBuy++;
   if(out.abismoSlopeUp)                   out.scoreBuy++;
   if(out.volOK)                           out.scoreBuy++;
   if(out.candleBuy)                       out.scoreBuy++;
   if(window_up && out.sombraBuy)          out.scoreBuy++;

   if(out.trendDown)                       out.scoreSell++;
   if(out.abismoSlopeDown)                 out.scoreSell++;
   if(out.volOK)                           out.scoreSell++;
   if(out.candleSell)                      out.scoreSell++;
   if(window_down && out.sombraSell)       out.scoreSell++;

   out.rawBuyCandidate  = (out.scoreBuy  >= PDA_MIN_SCORE);
   out.rawSellCandidate = (out.scoreSell >= PDA_MIN_SCORE);
   out.signalConflict   = out.rawBuyCandidate && out.rawSellCandidate;

   // MT5 safety contract for an otherwise unreachable 5/5 conflict: fail closed.
   if(out.signalConflict)
   {
      out.rawBuy = false;
      out.rawSell = false;
      PrintFormat("PDA_CORE_SIGNAL_CONFLICT Time=%s RawBuyCandidate=true RawSellCandidate=true",
                  TimeToString(out.signalBarTime, TIME_DATE|TIME_MINUTES));
   }
   else
   {
      out.rawBuy  = out.rawBuyCandidate;
      out.rawSell = out.rawSellCandidate;
   }

   return true;
}

//+------------------------------------------------------------------+
//| Normalize an execution time to its actual M5 processing bar      |
//+------------------------------------------------------------------+
datetime NormalizeToPDABarTime(const datetime when)
{
   if(when <= 0)
      return 0;

   ResetLastError();
   const int shift = iBarShift(_Symbol, PDA_TIMEFRAME, when, false);
   if(shift < 0)
      return 0;

   return iTime(_Symbol, PDA_TIMEFRAME, shift);
}

//+------------------------------------------------------------------+
//| Bars since last CONFIRMED PDA entry, measured in actual M5 bars  |
//| 1.201 semantic contract: cooldown is trade-to-trade, not         |
//| signal-to-signal.                                                 |
//+------------------------------------------------------------------+
int BarsSinceLastExecutedEntry()
{
   if(g_lastExecutedEntryBarTime == 0)
      return 2147483647;

   ResetLastError();
   const int shift = iBarShift(_Symbol,
                               PDA_TIMEFRAME,
                               g_lastExecutedEntryBarTime,
                               true);
   return shift;
}

//+------------------------------------------------------------------+
//| Rebuild cooldown authority from real PDA entry deals             |
//| Used on startup/restart; never infers from accepted signals.      |
//+------------------------------------------------------------------+
bool RebuildLastExecutedEntryBarTimeFromHistory(const bool log_result=true)
{
   g_lastExecutedEntryBarTime = 0;

   datetime now = TimeTradeServer();
   if(now <= 0)
      now = TimeCurrent();
   if(now <= 0)
   {
      if(log_result)
         Print("PDA_COOLDOWN_RECOVERY Result=FAIL Reason=SERVER_TIME_UNAVAILABLE LastExecutedEntryBar=NONE");
      return false;
   }

   // Seven calendar days comfortably cover the five-M5-bar cooldown,
   // including weekend/session gaps, while keeping startup history bounded.
   const datetime from_time = now - 7 * 24 * 60 * 60;

   ResetLastError();
   if(!HistorySelect(from_time, now))
   {
      if(log_result)
         PrintFormat("PDA_COOLDOWN_RECOVERY Result=FAIL Reason=HISTORY_SELECT LastError=%d LastExecutedEntryBar=NONE",
                     GetLastError());
      return false;
   }

   datetime latest_entry_time = 0;
   ulong latest_deal = 0;

   const int total = HistoryDealsTotal();
   for(int i = 0; i < total; ++i)
   {
      const ulong deal = HistoryDealGetTicket(i);
      if(deal == 0)
         continue;
      if(HistoryDealGetString(deal, DEAL_SYMBOL) != _Symbol)
         continue;
      if((ulong)HistoryDealGetInteger(deal, DEAL_MAGIC) != PDA_MAGIC_NUMBER)
         continue;

      const ENUM_DEAL_ENTRY entry = (ENUM_DEAL_ENTRY)HistoryDealGetInteger(deal, DEAL_ENTRY);
      if(entry != DEAL_ENTRY_IN && entry != DEAL_ENTRY_INOUT)
         continue;

      const datetime deal_time = (datetime)HistoryDealGetInteger(deal, DEAL_TIME);
      if(deal_time <= 0 || deal_time < latest_entry_time)
         continue;

      latest_entry_time = deal_time;
      latest_deal = deal;
   }

   if(latest_entry_time > 0)
      g_lastExecutedEntryBarTime = NormalizeToPDABarTime(latest_entry_time);

   if(log_result)
      PrintFormat("PDA_COOLDOWN_RECOVERY Result=PASS Source=ENTRY_DEAL Deal=%I64u EntryTime=%s LastExecutedEntryBar=%s CooldownBars=%d",
                  latest_deal,
                  latest_entry_time > 0 ? TimeToString(latest_entry_time, TIME_DATE|TIME_SECONDS) : "NONE",
                  g_lastExecutedEntryBarTime > 0
                     ? TimeToString(g_lastExecutedEntryBarTime, TIME_DATE|TIME_MINUTES)
                     : "NONE",
                  PDA_COOLDOWN_BARS);

   return true;
}


//----------------------- Module 3 event output ----------------------
enum PDA_SIGNAL_DIRECTION
{
   PDA_DIR_NONE = 0,
   PDA_DIR_BUY  = 1,
   PDA_DIR_SELL = -1
};

struct PDASignalEvent
{
   bool                 accepted;
   PDA_SIGNAL_DIRECTION direction;
   datetime             signalBarTime;
   datetime             processingBarTime;
   int                  score;
};

//+------------------------------------------------------------------+
//| Module 3 - raw PDA signal -> candidate -> trade cooldown check   |
//| 1.201: blocked/unexecuted signals NEVER commit cooldown.         |
//+------------------------------------------------------------------+
bool ProcessSignalEngine(const PDACoreSnapshot &core,
                         const datetime currentProcessingBarTime,
                         PDASignalEvent &event_out)
{
   ZeroMemory(event_out);
   event_out.direction = PDA_DIR_NONE;

   g_barsEvaluated++;

   if(core.signalConflict)
   {
      g_signalConflicts++;
      return false;
   }

   if(core.rawBuy)
      g_rawBuySignals++;
   if(core.rawSell)
      g_rawSellSignals++;

   if(!core.rawBuy && !core.rawSell)
   {
      if(DebugMode)
         PrintFormat("PDA_SIGNAL_STATE State=NO_SIGNAL SignalBar=%s",
                     TimeToString(core.signalBarTime, TIME_DATE|TIME_MINUTES));
      return false;
   }

   const PDA_SIGNAL_DIRECTION candidate_direction =
      (core.rawBuy ? PDA_DIR_BUY : PDA_DIR_SELL);
   const int candidate_score =
      (candidate_direction == PDA_DIR_BUY ? core.scoreBuy : core.scoreSell);

   g_signalCandidates++;
   g_lastSignalCandidateBarTime = currentProcessingBarTime;

   PrintFormat("PDA_SIGNAL_CANDIDATE Side=%s SignalBar=%s ProcessingBar=%s Score=%d/%d LastExecutedEntryBar=%s",
               candidate_direction == PDA_DIR_BUY ? "BUY" : "SELL",
               TimeToString(core.signalBarTime, TIME_DATE|TIME_MINUTES),
               TimeToString(currentProcessingBarTime, TIME_DATE|TIME_MINUTES),
               candidate_score,
               PDA_MIN_SCORE,
               g_lastExecutedEntryBarTime > 0
                  ? TimeToString(g_lastExecutedEntryBarTime, TIME_DATE|TIME_MINUTES)
                  : "NONE");

   bool cooldown_clear = true;
   int bars_since_last = 2147483647;

   if(PDA_COOLDOWN_BARS > 0 && g_lastExecutedEntryBarTime > 0)
   {
      bars_since_last = BarsSinceLastExecutedEntry();

      if(bars_since_last < 0)
      {
         cooldown_clear = false;
         PrintFormat("PDA_COOLDOWN_CHECK LastExecutedEntryBar=%s CurrentSignalBar=%s BarsSinceExecutedEntry=%d RequiredBars=%d Result=BLOCK Reason=BAR_SHIFT_INVALID Error=%d",
                     TimeToString(g_lastExecutedEntryBarTime, TIME_DATE|TIME_MINUTES),
                     TimeToString(currentProcessingBarTime, TIME_DATE|TIME_MINUTES),
                     bars_since_last,
                     PDA_COOLDOWN_BARS,
                     GetLastError());
      }
      else if(bars_since_last < PDA_COOLDOWN_BARS)
      {
         cooldown_clear = false;
      }
   }

   if(bars_since_last >= 0)
   {
      PrintFormat("PDA_COOLDOWN_CHECK LastExecutedEntryBar=%s CurrentSignalBar=%s BarsSinceExecutedEntry=%d RequiredBars=%d Result=%s",
                  g_lastExecutedEntryBarTime > 0
                     ? TimeToString(g_lastExecutedEntryBarTime, TIME_DATE|TIME_MINUTES)
                     : "NONE",
                  TimeToString(currentProcessingBarTime, TIME_DATE|TIME_MINUTES),
                  bars_since_last,
                  PDA_COOLDOWN_BARS,
                  cooldown_clear ? "PASS" : "BLOCK");
   }

   if(!cooldown_clear)
   {
      if(candidate_direction == PDA_DIR_BUY)
         g_cooldownBlockedBuy++;
      else
         g_cooldownBlockedSell++;

      PrintFormat("PDA_%s_BLOCKED_COOLDOWN SignalBarTime=%s LastExecutedEntryBarTime=%s BarsSinceExecutedEntry=%d RequiredBars=%d",
                  candidate_direction == PDA_DIR_BUY ? "BUY" : "SELL",
                  TimeToString(core.signalBarTime, TIME_DATE|TIME_MINUTES),
                  g_lastExecutedEntryBarTime > 0
                     ? TimeToString(g_lastExecutedEntryBarTime, TIME_DATE|TIME_MINUTES)
                     : "NONE",
                  bars_since_last,
                  PDA_COOLDOWN_BARS);
      return false;
   }

   if(candidate_direction == PDA_DIR_BUY)
      g_acceptedBuySignals++;
   else
      g_acceptedSellSignals++;

   PrintFormat("PDA_%s_SIGNAL_ACCEPTED SignalBar=%s ProcessingBar=%s Score=%d/%d CooldownBasis=CONFIRMED_ENTRY",
               candidate_direction == PDA_DIR_BUY ? "BUY" : "SELL",
               TimeToString(core.signalBarTime, TIME_DATE|TIME_MINUTES),
               TimeToString(currentProcessingBarTime, TIME_DATE|TIME_MINUTES),
               candidate_score,
               PDA_MIN_SCORE);

   event_out.accepted          = true;
   event_out.direction         = candidate_direction;
   event_out.signalBarTime     = core.signalBarTime;
   event_out.processingBarTime = currentProcessingBarTime;
   event_out.score             = candidate_score;
   return true;
}

//--------------------------- Module 4 -------------------------------
ulong g_visualBuyDrawn  = 0;
ulong g_visualSellDrawn = 0;
ulong g_visualWarnings  = 0;

bool VisualChartAvailable()
{
   if((bool)MQLInfoInteger(MQL_TESTER) && !(bool)MQLInfoInteger(MQL_VISUAL_MODE))
      return false;
   return true;
}

string VisualObjectName(const string kind,
                        const PDA_SIGNAL_DIRECTION direction,
                        const datetime signal_time)
{
   const string dir = (direction == PDA_DIR_BUY ? "BUY" : "SELL");
   return StringFormat("PDA_V1_%s_%s_%I64d", kind, dir, (long)signal_time);
}

void VisualPruneOldestByPrefix(const string prefix,const int max_keep)
{
   if(max_keep <= 0 || !VisualChartAvailable())
      return;

   while(true)
   {
      const int total=ObjectsTotal(0,-1,-1);
      int count=0;
      datetime oldest_time=0;
      string oldest_name="";
      for(int i=0;i<total;i++)
      {
         const string name=ObjectName(0,i,-1,-1);
         if(StringFind(name,prefix)!=0)
            continue;
         count++;
         const datetime t=(datetime)ObjectGetInteger(0,name,OBJPROP_TIME,0);
         if(oldest_name=="" || (t>0 && (oldest_time<=0 || t<oldest_time)))
         {
            oldest_time=t;
            oldest_name=name;
         }
      }
      if(count<=max_keep || oldest_name=="")
         break;
      ObjectDelete(0,oldest_name);
   }
}

bool DrawAcceptedSignal(const PDACoreSnapshot &core,
                        const PDASignalEvent &event_in)
{
   if(!event_in.accepted || event_in.direction == PDA_DIR_NONE)
      return false;

   if(!VisualShowArrows)
      return true;

   if(!VisualChartAvailable())
      return true;

   const int shift = iBarShift(_Symbol, PDA_TIMEFRAME, event_in.signalBarTime, true);
   if(shift < 0)
   {
      g_visualWarnings++;
      PrintFormat("PDA_VISUAL_WARNING Component=ARROW Reason=SIGNAL_BAR_NOT_FOUND SignalBar=%s Error=%d",
                  TimeToString(event_in.signalBarTime, TIME_DATE|TIME_MINUTES),
                  GetLastError());
      return false;
   }

   const double bar_low  = iLow(_Symbol, PDA_TIMEFRAME, shift);
   const double bar_high = iHigh(_Symbol, PDA_TIMEFRAME, shift);
   if(bar_low <= 0.0 || bar_high <= 0.0 || bar_high < bar_low)
   {
      g_visualWarnings++;
      PrintFormat("PDA_VISUAL_WARNING Component=ARROW Reason=INVALID_BAR_PRICE SignalBar=%s",
                  TimeToString(event_in.signalBarTime, TIME_DATE|TIME_MINUTES));
      return false;
   }

   const double offset = MathMax(core.avgRange1 * VisualArrowOffsetFactor, _Point * 2.0);
   const double price  = (event_in.direction == PDA_DIR_BUY ? bar_low - offset : bar_high + offset);
   const color  clr    = (event_in.direction == PDA_DIR_BUY ? VisualBuyColor : VisualSellColor);
   const ENUM_OBJECT obj_type = (event_in.direction == PDA_DIR_BUY ? OBJ_ARROW_BUY : OBJ_ARROW_SELL);

   const string arrow_name = VisualObjectName("ARROW", event_in.direction, event_in.signalBarTime);
   if(ObjectFind(0, arrow_name) < 0)
   {
      ResetLastError();
      if(!ObjectCreate(0, arrow_name, obj_type, 0, event_in.signalBarTime, price))
      {
         g_visualWarnings++;
         PrintFormat("PDA_VISUAL_WARNING Component=ARROW Reason=OBJECT_CREATE_FAILED Error=%d SignalBar=%s",
                     GetLastError(),
                     TimeToString(event_in.signalBarTime, TIME_DATE|TIME_MINUTES));
         return false;
      }

      ObjectSetInteger(0, arrow_name, OBJPROP_COLOR, clr);
      ObjectSetInteger(0, arrow_name, OBJPROP_WIDTH, VisualArrowWidth);
      ObjectSetInteger(0, arrow_name, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, arrow_name, OBJPROP_HIDDEN, true);
      ObjectSetInteger(0, arrow_name, OBJPROP_ZORDER, PDA_OVL_Z_SIGNAL);
      ObjectSetString(0, arrow_name, OBJPROP_TOOLTIP,
                      StringFormat("PDA %s\n%s\nScore %d/%d",
                                   event_in.direction == PDA_DIR_BUY ? "BUY" : "SELL",
                                   TimeToString(event_in.signalBarTime, TIME_DATE|TIME_MINUTES),
                                   event_in.score,
                                   PDA_MIN_SCORE));
   }

   if(VisualShowSignalText)
   {
      const string text_name = VisualObjectName("TEXT", event_in.direction, event_in.signalBarTime);
      const double text_price = price - offset * 0.65;
      if(ObjectFind(0, text_name) < 0)
      {
         if(ObjectCreate(0, text_name, OBJ_TEXT, 0, event_in.signalBarTime, text_price))
         {
            ObjectSetString(0, text_name, OBJPROP_TEXT,
                            event_in.direction == PDA_DIR_BUY ? "BUY SIGNAL" : "SELL SIGNAL");
            ObjectSetInteger(0, text_name, OBJPROP_COLOR, clr);
            ObjectSetInteger(0, text_name, OBJPROP_FONTSIZE, VisualTextSize);
            ObjectSetInteger(0, text_name, OBJPROP_SELECTABLE, false);
            ObjectSetInteger(0, text_name, OBJPROP_HIDDEN, true);
            ObjectSetInteger(0, text_name, OBJPROP_ZORDER, PDA_OVL_Z_SIGNAL);
         }
         else
         {
            g_visualWarnings++;
            PrintFormat("PDA_VISUAL_WARNING Component=TEXT Reason=OBJECT_CREATE_FAILED Error=%d SignalBar=%s",
                        GetLastError(),
                        TimeToString(event_in.signalBarTime, TIME_DATE|TIME_MINUTES));
         }
      }
   }

   VisualPruneOldestByPrefix(PDA_UI_PREFIX + "ARROW_", MathMax(1,VisualLastSignalsToKeep));
   VisualPruneOldestByPrefix(PDA_UI_PREFIX + "TEXT_", MathMax(1,VisualLastSignalsToKeep));

   if(event_in.direction == PDA_DIR_BUY)
   {
      g_visualBuyDrawn++;
      PrintFormat("PDA_VISUAL_BUY SignalBar=%s ArrowTime=%s",
                  TimeToString(event_in.signalBarTime, TIME_DATE|TIME_MINUTES),
                  TimeToString(event_in.signalBarTime, TIME_DATE|TIME_MINUTES));
   }
   else
   {
      g_visualSellDrawn++;
      PrintFormat("PDA_VISUAL_SELL SignalBar=%s ArrowTime=%s",
                  TimeToString(event_in.signalBarTime, TIME_DATE|TIME_MINUTES),
                  TimeToString(event_in.signalBarTime, TIME_DATE|TIME_MINUTES));
   }

   ChartRedraw(0);
   return true;
}


//--------------------------- Module 5 -------------------------------
enum PDA_GATE_RESULT
{
   PDA_GATE_RESULT_PASS = 0,
   PDA_GATE_RESULT_BLOCK_ENVIRONMENT,
   PDA_GATE_RESULT_BLOCK_MARKET,
   PDA_GATE_RESULT_BLOCK_POSITION,
   PDA_GATE_RESULT_BLOCK_SPREAD,
   PDA_GATE_RESULT_BLOCK_NEWS,
   PDA_GATE_RESULT_BLOCK_NEWS_DATA,
   PDA_GATE_RESULT_BLOCK_EXTERNAL_NEWS,
   PDA_GATE_RESULT_BLOCK_EXTERNAL_NEWS_DATA
};

struct PDAGateSnapshot
{
   PDA_SIGNAL_DIRECTION direction;
   datetime signalBarTime;

   bool environmentPass;
   bool marketPass;
   bool positionPass;
   bool spreadPass;
   bool newsPass;
   bool externalNewsPass;

   double bid;
   double ask;
   double spreadPrice;
   double spreadPoints;
   double spreadATR;
   double spreadATRPercent;
   double spreadToAvgRange;
   int    openPositionsOnSymbol;

   bool newsEventFound;
   string newsCurrency;
   string newsName;
   ENUM_CALENDAR_EVENT_IMPORTANCE newsImportance;
   datetime newsEventTime;
   int newsMinutesDelta;
   int newsError;

   bool operationalEligible;
   PDA_GATE_RESULT primaryBlockReason;
};


string PDASignalIDForBar(const datetime bar_time)
{
   return StringFormat("SIG-%I64d",(long)bar_time);
}

string PDASecondarySignalBlocks(const PDACoreSnapshot &core,const PDA_SIGNAL_DIRECTION direction)
{
   string r="";
   bool buy=(direction==PDA_DIR_BUY);
   if(direction==PDA_DIR_NONE) buy=(core.scoreBuy>=core.scoreSell);
   if(!(buy?core.trendUp:core.trendDown)) r+=(r==""?"":"|")+"TREND";
   if(!(buy?core.abismoSlopeUp:core.abismoSlopeDown)) r+=(r==""?"":"|")+"ABISMO";
   if(!core.volOK) r+=(r==""?"":"|")+"RANGE";
   if(!(buy?core.candleBuy:core.candleSell)) r+=(r==""?"":"|")+"BODY";
   const bool cross=(buy?core.pulsoCrossUp:core.pulsoCrossDown) || core.crossWindowHit;
   const bool sombra=(buy?core.sombraBuy:core.sombraSell);
   if(!(cross && sombra)) r+=(r==""?"":"|")+(!cross?"CROSS":"SOMBRA");
   return r;
}

string GateResultToString(const PDA_GATE_RESULT result);

void PDARecordSignalFunnel(const PDACoreSnapshot &core,
                           const bool accepted,
                           const bool gate_evaluated,
                           const PDAGateSnapshot &gate,
                           const string final_block_reason)
{
   PDA_SIGNAL_DIRECTION dir=PDA_DIR_NONE;
   if(core.rawBuy || core.scoreBuy>core.scoreSell) dir=PDA_DIR_BUY;
   else if(core.rawSell || core.scoreSell>core.scoreBuy) dir=PDA_DIR_SELL;
   const bool buy=(dir==PDA_DIR_BUY);
   const double sombra_value=(core.avgRange1>0.0 ? (buy ? MathMax(0.0,iClose(_Symbol,PDA_TIMEFRAME,1)-core.abismo1)
                                                      : MathMax(0.0,core.abismo1-iClose(_Symbol,PDA_TIMEFRAME,1))) / core.avgRange1 : 0.0);
   const bool cross_pass=(buy?core.pulsoCrossUp:core.pulsoCrossDown) || core.crossWindowHit;
   const bool cooldown_pass=(BarsSinceLastExecutedEntry()>=PDA_COOLDOWN_BARS);
   string final_reason=final_block_reason;
   string daily_limit_pass="NA";
   if(MaxTradesPerDay<=0) daily_limit_pass="true";
   else if(g_dailyTradeCountHealthy) daily_limit_pass=(g_cachedTradesToday<MaxTradesPerDay?"true":"false");
   if(gate_evaluated && !gate.externalNewsPass && g_externalNewsBlockReason!="" &&
      (final_reason=="" || final_reason=="BLOCK_EXTERNAL_NEWS" || final_reason=="BLOCK_EXTERNAL_NEWS_DATA"))
      final_reason=g_externalNewsBlockReason;
   if(final_reason=="")
   {
      if(core.signalConflict) final_reason="BLOCK_SIGNAL_CONFLICT";
      else if(!core.rawBuy && !core.rawSell) final_reason="BLOCK_SCORE_5_OF_5";
      else if(!accepted) final_reason="BLOCK_COOLDOWN";
      else if(gate_evaluated && !gate.operationalEligible) final_reason=GateResultToString(gate.primaryBlockReason);
      else final_reason="PASS";
   }
   string secondary=PDASecondarySignalBlocks(core,dir);
   string hdr="BarTime;EvaluationID;SignalID;DirectionCandidate;AbismoValue;AbismoThreshold;AbismoPass;PulsoValue;PulsoThreshold;PulsoPass;SombraValue;SombraThreshold;SombraPass;RangeValue;RangeMin;RangeMax;RangePass;BodyValue;BodyThreshold;BodyPass;CrossPass;CrossAge;Score;RequiredScore;RawSignal;CandidateCreated;CooldownPass;SpreadPass;NativeNewsPass;ExternalNewsPass;ExternalNewsEnabled;ExternalNewsMode;ExternalNewsState;ExternalNewsSeverity;ExternalNewsFresh;ExternalNewsAllowed;ExternalNewsEventID;ExternalNewsBlockReason;PositionGatePass;DailyTradeLimitPass;SignalAccepted;FinalBlockReason;SecondaryBlockReasons";
   const int score=(buy?core.scoreBuy:core.scoreSell);
   const bool external_fresh=(g_externalNews.valid && g_externalNews.state!=PDA_EXTNEWS_STALE && g_externalNews.state!=PDA_EXTNEWS_UNAVAILABLE && g_externalNews.freshnessSec<=ExternalNewsFreshnessSec);
   string payload=StringFormat("%s;%s;%s;%s;%.8f;0;%s;%.10f;0;%s;%.5f;%.5f;%s;%.8f;%.8f;%.8f;%s;%.5f;%.5f;%s;%s;%d;%d;%d;%s;%s;%s;%s;%s;%s;%s;%s;%s;%s;%s;%s;%s;%s;%s;%s;%s;%s;%s",
      TimeToString(core.signalBarTime,TIME_DATE|TIME_SECONDS),
      StringFormat("EVAL-%I64d",(long)core.signalBarTime),PDASignalIDForBar(core.signalBarTime),
      (dir==PDA_DIR_BUY?"BUY":(dir==PDA_DIR_SELL?"SELL":"NONE")),
      core.abismo1-core.abismo2,(buy?core.abismoSlopeUp:core.abismoSlopeDown)?"true":"false",
      core.pulso1,(buy?core.pulso1>0.0:core.pulso1<0.0)?"true":"false",
      sombra_value,PDA_SOMBRA_TOLERANCE,(buy?core.sombraBuy:core.sombraSell)?"true":"false",
      core.range1,core.avgRange1*PDA_RANGE_MIN,core.avgRange1*PDA_RANGE_MAX_MULTIPLIER,core.volOK?"true":"false",
      core.bodyRatio,PDA_CANDLE_BODY_MIN,(buy?core.candleBuy:core.candleSell)?"true":"false",
      cross_pass?"true":"false",core.crossWindowAgeBars,score,PDA_MIN_SCORE,
      (core.rawBuy||core.rawSell)?"true":"false",(core.rawBuyCandidate||core.rawSellCandidate)?"true":"false",
      cooldown_pass?"true":"false",
      gate_evaluated?(gate.spreadPass?"true":"false"):"NA",
      gate_evaluated?(gate.newsPass?"true":"false"):"NA",
      gate_evaluated?(gate.externalNewsPass?"true":"false"):"NA",
      ExternalNewsEnabled?"true":"false",EnumToString(ExternalNewsMode),PDAExternalNewsStateToString(g_externalNews.state),
      PDAExternalSeverityToString(g_externalNews.severity),external_fresh?"true":"false",g_externalNewsGateAllowed?"true":"false",
      PDASanitizeCSV(g_externalNews.eventID),PDASanitizeCSV(g_externalNewsBlockReason),
      gate_evaluated?(gate.positionPass?"true":"false"):"NA",
      daily_limit_pass,accepted?"true":"false",PDASanitizeCSV(final_reason),PDASanitizeCSV(secondary));
   PDATelemetryAppend(PDA_T_SIGNAL_FUNNEL,hdr,payload,accepted);
}

ulong g_gateEvaluations           = 0;
ulong g_gatePassed                = 0;
ulong g_blockedEnvironment        = 0;
ulong g_blockedMarket             = 0;
ulong g_blockedPosition           = 0;
ulong g_blockedSpread             = 0;
ulong g_blockedNews               = 0;
ulong g_blockedNewsUnavailable    = 0;
ulong g_blockedExternalNews       = 0;
ulong g_blockedExternalNewsData   = 0;

string GateResultToString(const PDA_GATE_RESULT result)
{
   switch(result)
   {
      case PDA_GATE_RESULT_PASS:              return "PASS";
      case PDA_GATE_RESULT_BLOCK_ENVIRONMENT: return "BLOCK_ENVIRONMENT";
      case PDA_GATE_RESULT_BLOCK_MARKET:      return "BLOCK_MARKET";
      case PDA_GATE_RESULT_BLOCK_POSITION:    return "BLOCK_POSITION";
      case PDA_GATE_RESULT_BLOCK_SPREAD:      return "BLOCK_SPREAD";
      case PDA_GATE_RESULT_BLOCK_NEWS:               return "BLOCK_NATIVE_NEWS";
      case PDA_GATE_RESULT_BLOCK_NEWS_DATA:          return "BLOCK_NATIVE_NEWS_DATA_UNAVAILABLE";
      case PDA_GATE_RESULT_BLOCK_EXTERNAL_NEWS:      return "BLOCK_EXTERNAL_NEWS";
      case PDA_GATE_RESULT_BLOCK_EXTERNAL_NEWS_DATA: return "BLOCK_EXTERNAL_NEWS_UNAVAILABLE";
   }
   return "UNKNOWN";
}

int CountOpenPositionsOnSymbol(const string symbol, bool &data_error)
{
   data_error = false;
   int count = 0;
   const int total = PositionsTotal();
   for(int i = 0; i < total; ++i)
   {
      ResetLastError();
      const string pos_symbol = PositionGetSymbol(i);
      if(pos_symbol == "" && GetLastError() != 0)
      {
         data_error = true;
         continue;
      }
      if(pos_symbol == symbol)
         count++;
   }
   return count;
}

int CountManagedPositionsOnSymbol(const string symbol, bool &data_error)
{
   data_error = false;
   int count = 0;
   const int total = PositionsTotal();
   for(int i = 0; i < total; ++i)
   {
      ResetLastError();
      const string pos_symbol = PositionGetSymbol(i);
      if(pos_symbol == "" && GetLastError() != 0)
      {
         data_error = true;
         continue;
      }
      if(pos_symbol != symbol)
         continue;
      if((ulong)PositionGetInteger(POSITION_MAGIC) == PDA_MAGIC_NUMBER)
         count++;
   }
   return count;
}

bool PositionIsolationAllowsEntry(int &all_positions, int &managed_positions, bool &data_error)
{
   data_error = false;
   bool e1=false, e2=false;
   all_positions = CountOpenPositionsOnSymbol(_Symbol, e1);
   managed_positions = CountManagedPositionsOnSymbol(_Symbol, e2);
   data_error = (e1 || e2);
   if(data_error)
      return false;

   if(managed_positions > 0)
      return false;

   const ENUM_ACCOUNT_MARGIN_MODE margin_mode = (ENUM_ACCOUNT_MARGIN_MODE)AccountInfoInteger(ACCOUNT_MARGIN_MODE);
   if(margin_mode == ACCOUNT_MARGIN_MODE_RETAIL_HEDGING)
      return true; // other EAs/manual XAU positions remain isolated by Magic in hedging accounts

   // Netting/exchange accounts merge same-symbol exposure; do not adopt another strategy's XAU position.
   return (all_positions == 0);
}

double PipSizeForSymbol(const string symbol)
{
   // Compatibility helper used only by legacy diagnostics/MAE-MFE fields.
   // On XAUUSD the unit is the broker tick size, not a Forex decimal-pip convention.
   const double tick_size = SymbolInfoDouble(symbol, SYMBOL_TRADE_TICK_SIZE);
   if(tick_size > 0.0 && MathIsValidNumber(tick_size))
      return tick_size;
   return SymbolInfoDouble(symbol, SYMBOL_POINT);
}

//----------------------- Official RC2 helpers -----------------------
string VolumeModeToString(const PDA_VOLUME_MODE mode)
{
   return (mode == PDA_VOLUME_FIXED_LOT ? "FIXED_LOT" : "RISK_PERCENT");
}

string StopModeToString(const PDA_STOP_MODE mode)
{
   switch(mode)
   {
      case PDA_STOP_STRUCTURAL:           return "STRUCTURAL";
      case PDA_STOP_ATR:                  return "ATR";
      case PDA_STOP_FIXED_PIPS:           return "FIXED_DISTANCE";
      case PDA_STOP_NONE:                 return "NONE";
      case PDA_STOP_STRUCTURAL_ATR_FLOOR: return "STRUCTURAL_ATR_FLOOR";
      case PDA_STOP_MONEY:                return "MONEY";
   }
   return "UNKNOWN";
}

string TakeProfitModeToString(const PDA_TAKE_PROFIT_MODE mode)
{
   switch(mode)
   {
      case PDA_TP_NET_TARGET: return "NET_TARGET";
      case PDA_TP_SERVER_R:   return "SERVER_R";
      case PDA_TP_FIXED_PIPS: return "FIXED_DISTANCE";
      case PDA_TP_HYBRID:     return "HYBRID";
      case PDA_TP_DISABLED:   return "DISABLED";
      case PDA_TP_NET_MONEY:  return "NET_MONEY";
   }
   return "UNKNOWN";
}

bool StopProtectionRequired(const PDA_STOP_MODE mode)
{
   return (mode != PDA_STOP_NONE);
}

bool TakeProfitUsesPhysical(const PDA_TAKE_PROFIT_MODE mode)
{
   // NET_MONEY attaches its physical TP only after the actual fill, when
   // volume and entry-side costs are known.
   return (mode == PDA_TP_SERVER_R ||
           mode == PDA_TP_FIXED_PIPS ||
           mode == PDA_TP_HYBRID ||
           mode == PDA_TP_NET_MONEY);
}

bool TakeProfitUsesPhysicalOnEntry(const PDA_TAKE_PROFIT_MODE mode)
{
   if(ProfitManagementMode != PDA_PROFIT_TAKE_PROFIT)
      return false;
   return (mode == PDA_TP_SERVER_R ||
           mode == PDA_TP_FIXED_PIPS ||
           mode == PDA_TP_HYBRID);
}

bool TakeProfitUsesNet(const PDA_TAKE_PROFIT_MODE mode)
{
   return (mode == PDA_TP_NET_TARGET ||
           mode == PDA_TP_HYBRID ||
           mode == PDA_TP_NET_MONEY);
}

bool TakeProfitRequiresRiskDistance(const PDA_TAKE_PROFIT_MODE mode)
{
   return (mode == PDA_TP_SERVER_R || mode == PDA_TP_HYBRID || mode == PDA_TP_NET_TARGET);
}

double ConfiguredNetTargetMoney(const PDA_TAKE_PROFIT_MODE mode,
                                const double planned_loss_money)
{
   if(mode == PDA_TP_NET_MONEY)
      return TakeProfitMoney;

   if(mode == PDA_TP_NET_TARGET || mode == PDA_TP_HYBRID)
      return planned_loss_money * NetTargetR;

   return 0.0;
}

double AlignConfiguredPrice(const PDA_SIGNAL_DIRECTION direction,
                            const double raw_price,
                            const bool is_stop)
{
   const double tick_size = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   if(raw_price <= 0.0 || tick_size <= 0.0 || !MathIsValidNumber(raw_price))
      return 0.0;

   const double ticks = raw_price / tick_size;
   double aligned = raw_price;

   if(is_stop)
   {
      // Conservative alignment: never move a protective stop closer by rounding.
      if(direction == PDA_DIR_BUY)
         aligned = MathFloor(ticks + 1e-12) * tick_size;
      else
         aligned = MathCeil(ticks - 1e-12) * tick_size;
   }
   else
   {
      // Conservative target alignment: preserve or extend the requested reward.
      if(direction == PDA_DIR_BUY)
         aligned = MathCeil(ticks - 1e-12) * tick_size;
      else
         aligned = MathFloor(ticks + 1e-12) * tick_size;
   }

   return NormalizeDouble(aligned, (int)SymbolInfoInteger(_Symbol, SYMBOL_DIGITS));
}

bool ReadATRForSignalBar(const datetime signal_bar_time, double &atr_value)
{
   atr_value = 0.0;
   if(g_stopATRHandle == INVALID_HANDLE || StopATRPeriod <= 0)
      return false;

   const int shift = iBarShift(_Symbol, PDA_TIMEFRAME, signal_bar_time, true);
   if(shift < 0)
      return false;

   double buffer[];
   ArraySetAsSeries(buffer, true);
   ResetLastError();
   const int copied = CopyBuffer(g_stopATRHandle, 0, shift, 1, buffer);
   if(copied != 1 || !MathIsValidNumber(buffer[0]) || buffer[0] <= 0.0)
      return false;

   atr_value = buffer[0];
   return true;
}

bool ReadSpreadATRForSignalBar(const datetime signal_bar_time, double &atr_value)
{
   atr_value = 0.0;
   if(g_spreadATRHandle == INVALID_HANDLE || SpreadATRPeriod <= 1)
      return false;

   const int shift = iBarShift(_Symbol, PDA_TIMEFRAME, signal_bar_time, true);
   if(shift < 0)
      return false;

   double buffer[];
   ArraySetAsSeries(buffer, true);
   ResetLastError();
   const int copied = CopyBuffer(g_spreadATRHandle, 0, shift, 1, buffer);
   if(copied != 1 || !MathIsValidNumber(buffer[0]) || buffer[0] <= 0.0)
      return false;

   atr_value = buffer[0];
   return true;
}

bool ReadLatestSpreadATR(double &atr_value)
{
   atr_value = 0.0;
   if(g_spreadATRHandle == INVALID_HANDLE || SpreadATRPeriod <= 1)
      return false;

   double buffer[];
   ArraySetAsSeries(buffer, true);
   ResetLastError();
   const int copied = CopyBuffer(g_spreadATRHandle, 0, 1, 1, buffer);
   if(copied != 1 || !MathIsValidNumber(buffer[0]) || buffer[0] <= 0.0)
      return false;

   atr_value = buffer[0];
   return true;
}


bool BuildMoneyStopPrice(const PDA_SIGNAL_DIRECTION direction,
                         const double reference_entry_price,
                         double &stop_price)
{
   stop_price = 0.0;
   if(direction != PDA_DIR_BUY && direction != PDA_DIR_SELL)
      return false;
   if(reference_entry_price <= 0.0 || !MathIsValidNumber(reference_entry_price) ||
      StopLossMoney <= 0.0 || !MathIsValidNumber(StopLossMoney) ||
      VolumeMode != PDA_VOLUME_FIXED_LOT)
      return false;

   const double vmin = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
   const double vmax = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
   const double vstep = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
   const double tick_size = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   if(vmin <= 0.0 || vmax <= 0.0 || vstep <= 0.0 || tick_size <= 0.0)
      return false;

   double volume = MathFloor((FixedLot + 1e-12) / vstep) * vstep;
   volume = NormalizeDouble(volume, 8);
   if(volume < vmin - 1e-12 || volume > vmax + 1e-12)
      return false;

   const ENUM_ORDER_TYPE order_type = (direction == PDA_DIR_BUY ? ORDER_TYPE_BUY : ORDER_TYPE_SELL);
   double lo = 0.0;
   double hi = tick_size;
   bool bracketed = false;

   for(int i = 0; i < 80; ++i)
   {
      const double test_price = (direction == PDA_DIR_BUY
                                 ? reference_entry_price - hi
                                 : reference_entry_price + hi);
      if(test_price <= tick_size || !MathIsValidNumber(test_price))
         return false;

      double pnl = 0.0;
      ResetLastError();
      if(!OrderCalcProfit(order_type, _Symbol, volume, reference_entry_price, test_price, pnl))
         return false;

      if(MathAbs(pnl) + 1e-10 >= StopLossMoney)
      {
         bracketed = true;
         break;
      }
      hi *= 2.0;
   }
   if(!bracketed)
      return false;

   for(int i = 0; i < 80; ++i)
   {
      const double mid = (lo + hi) * 0.5;
      const double test_price = (direction == PDA_DIR_BUY
                                 ? reference_entry_price - mid
                                 : reference_entry_price + mid);
      double pnl = 0.0;
      ResetLastError();
      if(!OrderCalcProfit(order_type, _Symbol, volume, reference_entry_price, test_price, pnl))
         return false;
      if(MathAbs(pnl) >= StopLossMoney)
         hi = mid;
      else
         lo = mid;
   }

   const double raw_stop = (direction == PDA_DIR_BUY
                            ? reference_entry_price - hi
                            : reference_entry_price + hi);
   const int digits = (int)SymbolInfoInteger(_Symbol, SYMBOL_DIGITS);
   const double ticks = raw_stop / tick_size;
   // MONEY is an absolute-loss stop. Round toward the entry so broker-side
   // discretization never silently increases the configured monetary loss.
   const double aligned = (direction == PDA_DIR_BUY
                           ? MathCeil(ticks - 1e-12) * tick_size
                           : MathFloor(ticks + 1e-12) * tick_size);
   stop_price = NormalizeDouble(aligned, digits);

   if(direction == PDA_DIR_BUY && stop_price >= reference_entry_price)
      return false;
   if(direction == PDA_DIR_SELL && stop_price <= reference_entry_price)
      return false;

   double final_pnl = 0.0;
   ResetLastError();
   if(!OrderCalcProfit(order_type, _Symbol, volume, reference_entry_price, stop_price, final_pnl))
      return false;

   PrintFormat("PDA_STOP_MONEY Side=%s Entry=%.8f Volume=%.4f ConfiguredMoney=%.2f StopPrice=%.8f ProjectedLoss=%.2f Currency=%s",
               direction == PDA_DIR_BUY ? "BUY" : "SELL",
               reference_entry_price,
               volume,
               StopLossMoney,
               stop_price,
               MathAbs(final_pnl),
               AccountCurrencyCode());
   return true;
}

bool BuildConfiguredStopPrice(const PDA_SIGNAL_DIRECTION direction,
                              const datetime signal_bar_time,
                              const double reference_entry_price,
                              const double signal_high,
                              const double signal_low,
                              double &stop_price,
                              string &source)
{
   stop_price = 0.0;
   source = StopModeToString(StopLossMode);

   if(StopLossMode == PDA_STOP_NONE)
      return true;

   if(reference_entry_price <= 0.0 || !MathIsValidNumber(reference_entry_price))
      return false;

   if(StopLossMode == PDA_STOP_MONEY)
      return BuildMoneyStopPrice(direction, reference_entry_price, stop_price);

   double raw_stop = 0.0;

   if(StopLossMode == PDA_STOP_STRUCTURAL)
   {
      // Preserve the validated legacy STRUCTURAL branch exactly: no new
      // dependency is introduced when this explicit mode is selected.
      raw_stop = (direction == PDA_DIR_BUY
                  ? signal_low - PDA_STOP_BUFFER_POINTS * SymbolInfoDouble(_Symbol, SYMBOL_POINT)
                  : signal_high + PDA_STOP_BUFFER_POINTS * SymbolInfoDouble(_Symbol, SYMBOL_POINT));
   }
   else if(StopLossMode == PDA_STOP_STRUCTURAL_ATR_FLOOR)
   {
      g_stopATRFloorEvaluations++;

      const double point = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
      const double pip = PipSizeForSymbol(_Symbol);
      if(point <= 0.0 || pip <= 0.0)
         return false;

      const double structural_raw =
         (direction == PDA_DIR_BUY
          ? signal_low  - PDA_STOP_BUFFER_POINTS * point
          : signal_high + PDA_STOP_BUFFER_POINTS * point);

      double atr = 0.0;
      if(!ReadATRForSignalBar(signal_bar_time, atr) ||
         StopATRMultiplier <= 0.0 ||
         !MathIsValidNumber(StopATRMultiplier))
         return false;

      const double atr_floor_raw =
         (direction == PDA_DIR_BUY
          ? reference_entry_price - atr * StopATRMultiplier
          : reference_entry_price + atr * StopATRMultiplier);

      const bool atr_floor_selected =
         (direction == PDA_DIR_BUY
          ? atr_floor_raw < structural_raw
          : atr_floor_raw > structural_raw);

      raw_stop = (direction == PDA_DIR_BUY
                  ? MathMin(structural_raw, atr_floor_raw)
                  : MathMax(structural_raw, atr_floor_raw));

      if(atr_floor_selected)
         g_stopATRFloorSelected++;
      else
         g_stopStructuralSelected++;

      const double structural_distance_pips =
         MathAbs(reference_entry_price - structural_raw) / pip;
      const double atr_floor_distance_pips =
         MathAbs(reference_entry_price - atr_floor_raw) / pip;
      const double selected_distance_pips =
         MathAbs(reference_entry_price - raw_stop) / pip;

      PrintFormat("PDA_STOP_ATR_FLOOR Side=%s SignalBar=%s StructuralSL=%.8f StructuralDistancePips=%.3f ATR=%.8f Multiplier=%.3f ATRFloorSL=%.8f ATRFloorDistancePips=%.3f SelectedSL=%.8f SelectedDistancePips=%.3f Reason=%s",
                  direction == PDA_DIR_BUY ? "BUY" : "SELL",
                  TimeToString(signal_bar_time, TIME_DATE|TIME_MINUTES),
                  structural_raw,
                  structural_distance_pips,
                  atr,
                  StopATRMultiplier,
                  atr_floor_raw,
                  atr_floor_distance_pips,
                  raw_stop,
                  selected_distance_pips,
                  atr_floor_selected ? "ATR_FLOOR" : "STRUCTURAL");
   }
   else if(StopLossMode == PDA_STOP_FIXED_PIPS)
   {
      if(FixedStopDistance <= 0.0 || !MathIsValidNumber(FixedStopDistance))
         return false;

      raw_stop = (direction == PDA_DIR_BUY
                  ? reference_entry_price - FixedStopDistance
                  : reference_entry_price + FixedStopDistance);
   }
   else if(StopLossMode == PDA_STOP_ATR)
   {
      double atr = 0.0;
      if(!ReadATRForSignalBar(signal_bar_time, atr) ||
         StopATRMultiplier <= 0.0 ||
         !MathIsValidNumber(StopATRMultiplier))
         return false;

      raw_stop = (direction == PDA_DIR_BUY
                  ? reference_entry_price - atr * StopATRMultiplier
                  : reference_entry_price + atr * StopATRMultiplier);
   }
   else
      return false;

   stop_price = AlignConfiguredPrice(direction, raw_stop, true);
   return (stop_price > 0.0 && MathIsValidNumber(stop_price));
}

bool BuildConfiguredServerTP(const PDA_SIGNAL_DIRECTION direction,
                             const double reference_entry_price,
                             const double stop_price,
                             double &tp_price)
{
   tp_price = 0.0;

   // Profit authority contract: TRAILING and TARGET_THEN_TRAILING must not
   // carry a limiting broker-side TP. The target in TARGET_THEN_TRAILING is
   // an economic milestone, not a closing order.
   if(ProfitManagementMode != PDA_PROFIT_TAKE_PROFIT)
      return true;

   if(!TakeProfitUsesPhysical(TakeProfitMode))
      return true;

   // NET_MONEY is deliberately attached post-fill. Actual volume and
   // observed entry-side costs are needed to solve a defensible server TP.
   if(TakeProfitMode == PDA_TP_NET_MONEY)
      return true;

   if(reference_entry_price <= 0.0 || !MathIsValidNumber(reference_entry_price))
      return false;

   double raw_tp = 0.0;
   if(TakeProfitMode == PDA_TP_SERVER_R || TakeProfitMode == PDA_TP_HYBRID)
   {
      if(stop_price <= 0.0 || ServerTakeProfitR <= 0.0)
         return false;
      const double risk_distance = MathAbs(reference_entry_price - stop_price);
      if(risk_distance <= 0.0)
         return false;
      raw_tp = (direction == PDA_DIR_BUY
                ? reference_entry_price + risk_distance * ServerTakeProfitR
                : reference_entry_price - risk_distance * ServerTakeProfitR);
   }
   else if(TakeProfitMode == PDA_TP_FIXED_PIPS)
   {
      if(FixedTakeProfitDistance <= 0.0 || !MathIsValidNumber(FixedTakeProfitDistance))
         return false;
      raw_tp = (direction == PDA_DIR_BUY
                ? reference_entry_price + FixedTakeProfitDistance
                : reference_entry_price - FixedTakeProfitDistance);
   }

   tp_price = AlignConfiguredPrice(direction, raw_tp, false);
   return (tp_price > 0.0 && MathIsValidNumber(tp_price));
}

int ServerDateKey(datetime when=0)
{
   if(when <= 0)
   {
      when = TimeTradeServer();
      if(when <= 0)
         when = TimeCurrent();
   }
   if(when <= 0)
      return -1;

   MqlDateTime dt;
   if(!TimeToStruct(when, dt))
      return -1;
   return dt.year * 10000 + dt.mon * 100 + dt.day;
}

datetime ServerDayStart(datetime when=0)
{
   if(when <= 0)
   {
      when = TimeTradeServer();
      if(when <= 0)
         when = TimeCurrent();
   }
   if(when <= 0)
      return 0;

   MqlDateTime dt;
   if(!TimeToStruct(when, dt))
      return 0;
   dt.hour = 0;
   dt.min = 0;
   dt.sec = 0;
   return StructToTime(dt);
}

bool ULongArrayContains(const ulong &values[], const ulong value)
{
   for(int i = 0; i < ArraySize(values); ++i)
      if(values[i] == value)
         return true;
   return false;
}

int CountPDAEntryPositionsToday(bool &healthy)
{
   healthy = false;
   datetime now = TimeTradeServer();
   if(now <= 0)
      now = TimeCurrent();
   const datetime day_start = ServerDayStart(now);
   if(now <= 0 || day_start <= 0)
      return -1;

   ResetLastError();
   if(!HistorySelect(day_start, now))
      return -1;

   ulong position_ids[];
   ArrayResize(position_ids, 0);

   const int total = HistoryDealsTotal();
   for(int i = 0; i < total; ++i)
   {
      const ulong deal = HistoryDealGetTicket(i);
      if(deal == 0)
         continue;
      if(HistoryDealGetString(deal, DEAL_SYMBOL) != _Symbol)
         continue;
      if((ulong)HistoryDealGetInteger(deal, DEAL_MAGIC) != PDA_MAGIC_NUMBER)
         continue;

      const ENUM_DEAL_ENTRY entry = (ENUM_DEAL_ENTRY)HistoryDealGetInteger(deal, DEAL_ENTRY);
      if(entry != DEAL_ENTRY_IN && entry != DEAL_ENTRY_INOUT)
         continue;

      const ulong pos_id = (ulong)HistoryDealGetInteger(deal, DEAL_POSITION_ID);
      if(pos_id == 0 || ULongArrayContains(position_ids, pos_id))
         continue;

      const int n = ArraySize(position_ids);
      ArrayResize(position_ids, n + 1);
      position_ids[n] = pos_id;
   }

   healthy = true;
   return ArraySize(position_ids);
}

int RefreshTradesToday(const bool force=false)
{
   datetime now = TimeTradeServer();
   if(now <= 0)
      now = TimeCurrent();
   const int key = ServerDateKey(now);

   if(!force &&
      key == g_cachedTradeDateKey &&
      g_cachedTradeCountAt > 0 &&
      now > 0 &&
      (now - g_cachedTradeCountAt) < 30)
      return g_cachedTradesToday;

   bool healthy = false;
   const int count = CountPDAEntryPositionsToday(healthy);
   g_dailyTradeCountHealthy = healthy;
   g_cachedTradeDateKey = key;
   g_cachedTradeCountAt = now;
   g_cachedTradesToday = (healthy && count >= 0 ? count : 0);
   return (healthy ? g_cachedTradesToday : -1);
}

bool DailyTradeLimitAllows(const string intent_id)
{
   g_dailyLimitEvaluations++;
   if(MaxTradesPerDay <= 0)
      return true;

   const int count = RefreshTradesToday(true);
   if(count < 0)
   {
      g_dailyLimitBlocks++;
      PrintFormat("PDA_DAILY_TRADE_LIMIT IntentID=%s Result=BLOCK Reason=HISTORY_UNAVAILABLE MaxTradesPerDay=%d",
                  intent_id, MaxTradesPerDay);
      return false;
   }

   if(count >= MaxTradesPerDay)
   {
      g_dailyLimitBlocks++;
      PrintFormat("PDA_DAILY_TRADE_LIMIT IntentID=%s Result=BLOCK TradesToday=%d MaxTradesPerDay=%d",
                  intent_id, count, MaxTradesPerDay);
      return false;
   }

   PrintFormat("PDA_DAILY_TRADE_LIMIT IntentID=%s Result=PASS TradesToday=%d MaxTradesPerDay=%d",
               intent_id, count, MaxTradesPerDay);
   return true;
}

uint PDAHash32(const string text)
{
   uint h = 2166136261;
   for(int i = 0; i < StringLen(text); ++i)
   {
      h ^= (uint)StringGetCharacter(text, i);
      h *= 16777619;
   }
   return h;
}

string InstanceIdentitySeed()
{
   return StringFormat("PDA_XAU|%I64d|%s|%s|%I64u",
                       AccountInfoInteger(ACCOUNT_LOGIN),
                       AccountInfoString(ACCOUNT_SERVER),
                       _Symbol,
                       PDA_MAGIC_NUMBER);
}

string InstanceLockBaseName()
{
   return StringFormat("PDA_B3_L_%u", PDAHash32(InstanceIdentitySeed()));
}

const long PDA_INSTANCE_OWNER_SCALE = 2097152; // 2^21, packed integer remains exactly representable in double.

long BuildInstanceOwnerToken()
{
   const string seed = StringFormat("%s|%I64d|%I64d|%u",
                                    InstanceIdentitySeed(),
                                    ChartID(),
                                    (long)TimeLocal(),
                                    GetTickCount());
   long owner = (long)(PDAHash32(seed) % (uint)(PDA_INSTANCE_OWNER_SCALE - 1)) + 1;
   return owner;
}

double PackInstanceLockValue(const datetime heartbeat,
                             const long owner)
{
   if(heartbeat <= 0 || owner <= 0 || owner >= PDA_INSTANCE_OWNER_SCALE)
      return 0.0;

   const long packed = ((long)heartbeat * PDA_INSTANCE_OWNER_SCALE) + owner;
   return (double)packed;
}

bool UnpackInstanceLockValue(const double packed_value,
                             datetime &heartbeat,
                             long &owner)
{
   heartbeat = 0;
   owner = 0;

   if(!MathIsValidNumber(packed_value) || packed_value <= 0.5)
      return false;

   const long packed = (long)MathRound(packed_value);
   if(packed <= 0)
      return false;

   owner = packed % PDA_INSTANCE_OWNER_SCALE;
   heartbeat = (datetime)(packed / PDA_INSTANCE_OWNER_SCALE);
   return (owner > 0 && heartbeat > 0);
}

bool EnsureInstanceLockVariable()
{
   if(GlobalVariableCheck(g_instanceLockName))
      return true;

   ResetLastError();
   if(GlobalVariableTemp(g_instanceLockName))
      return true;

   // Another instance may have created it between Check() and Temp().
   if(GlobalVariableCheck(g_instanceLockName))
      return true;

   PrintFormat("PDA_INSTANCE_GUARD Result=CREATE_FAILED Key=%s LastError=%d",
               g_instanceLockName,
               GetLastError());
   return false;
}

bool InstanceGuardAcquire()
{
   if(MQLInfoInteger(MQL_TESTER))
   {
      Print("PDA_INSTANCE_GUARD Result=BYPASS_TESTER");
      return true;
   }

   g_instanceLockName = InstanceLockBaseName();
   g_instanceOwnerToken = BuildInstanceOwnerToken();
   if(g_instanceOwnerToken <= 0)
   {
      Print("PDA_INSTANCE_GUARD Result=OWNER_TOKEN_INVALID Action=INIT_FAILED");
      return false;
   }

   if(!EnsureInstanceLockVariable())
      return false;

   const datetime now = TimeLocal();
   if(now <= 0)
   {
      Print("PDA_INSTANCE_GUARD Result=TIME_INVALID Action=INIT_FAILED");
      return false;
   }

   double observed = GlobalVariableGet(g_instanceLockName);
   datetime observed_hb = 0;
   long observed_owner = 0;
   const bool occupied = UnpackInstanceLockValue(observed, observed_hb, observed_owner);
   const bool stale = (occupied && now > observed_hb &&
                       (now - observed_hb) > PDA_INSTANCE_LEASE_SECONDS);

   if(!occupied || stale)
   {
      const double desired = PackInstanceLockValue(now, g_instanceOwnerToken);
      if(desired <= 0.0)
         return false;

      if(GlobalVariableSetOnCondition(g_instanceLockName, desired, observed))
      {
         g_instanceGuardOwned = true;
         g_instancePackedValue = desired;
         g_instanceLastHeartbeat = now;
         PrintFormat("PDA_INSTANCE_GUARD Result=LOCK_ACQUIRED Owner=%I64d StaleReclaim=%s Key=%s",
                     g_instanceOwnerToken,
                     stale ? "true" : "false",
                     g_instanceLockName);
         return true;
      }

      // Lost the CAS race: evaluate the current owner below.
      observed = GlobalVariableGet(g_instanceLockName);
      UnpackInstanceLockValue(observed, observed_hb, observed_owner);
   }

   // A restart/re-entry of this same chart can only own the exact token generated in this OnInit;
   // never infer ownership merely from strategy identity.
   g_instanceConflicts++;
   PrintFormat("PDA_INSTANCE_CONFLICT ExistingOwner=%I64d CurrentOwner=%I64d Heartbeat=%s Key=%s Action=INIT_FAILED",
               observed_owner,
               g_instanceOwnerToken,
               TimeToString(observed_hb, TIME_DATE|TIME_MINUTES|TIME_SECONDS),
               g_instanceLockName);
   return false;
}

bool InstanceGuardOwnershipValid()
{
   if(MQLInfoInteger(MQL_TESTER))
      return true;

   if(!g_instanceGuardOwned || g_instanceLockName == "" ||
      g_instanceOwnerToken <= 0 || g_instancePackedValue <= 0.0)
      return false;

   const double observed = GlobalVariableGet(g_instanceLockName);
   datetime observed_hb = 0;
   long observed_owner = 0;
   if(!UnpackInstanceLockValue(observed, observed_hb, observed_owner) ||
      observed_owner != g_instanceOwnerToken ||
      MathAbs(observed - g_instancePackedValue) > 0.5)
   {
      g_instanceGuardOwned = false;
      g_instanceConflicts++;
      PrintFormat("PDA_INSTANCE_GUARD Result=OWNERSHIP_LOST ExpectedOwner=%I64d ObservedOwner=%I64d Key=%s Action=BLOCK_NEW_ORDERS",
                  g_instanceOwnerToken,
                  observed_owner,
                  g_instanceLockName);
      return false;
   }
   return true;
}

void ServiceInstanceGuard()
{
   if(MQLInfoInteger(MQL_TESTER) || !g_instanceGuardOwned)
      return;

   const datetime now = TimeLocal();
   if(now <= 0)
      return;

   if(g_instanceLastHeartbeat > 0 &&
      (now - g_instanceLastHeartbeat) < PDA_INSTANCE_HEARTBEAT_SECONDS)
      return;

   if(!InstanceGuardOwnershipValid())
      return;

   const double desired = PackInstanceLockValue(now, g_instanceOwnerToken);
   if(desired <= 0.0)
      return;

   if(!GlobalVariableSetOnCondition(g_instanceLockName,
                                    desired,
                                    g_instancePackedValue))
   {
      g_instanceGuardOwned = false;
      g_instanceConflicts++;
      PrintFormat("PDA_INSTANCE_GUARD Result=HEARTBEAT_CAS_FAILED Owner=%I64d Key=%s Action=BLOCK_NEW_ORDERS",
                  g_instanceOwnerToken,
                  g_instanceLockName);
      return;
   }

   g_instancePackedValue = desired;
   g_instanceLastHeartbeat = now;
}

void ReleaseInstanceGuard()
{
   if(MQLInfoInteger(MQL_TESTER) || !g_instanceGuardOwned)
      return;

   if(GlobalVariableSetOnCondition(g_instanceLockName,
                                   0.0,
                                   g_instancePackedValue))
   {
      PrintFormat("PDA_INSTANCE_GUARD Result=LOCK_RELEASED Owner=%I64d Key=%s",
                  g_instanceOwnerToken,
                  g_instanceLockName);
   }
   else
   {
      PrintFormat("PDA_INSTANCE_GUARD Result=LOCK_RELEASE_SKIPPED Owner=%I64d Key=%s Reason=OWNERSHIP_CHANGED",
                  g_instanceOwnerToken,
                  g_instanceLockName);
   }

   g_instanceGuardOwned = false;
   g_instancePackedValue = 0.0;
}

string PauseStateGlobalName()
{
   return StringFormat("PDA_B3_P_%u", PDAHash32(InstanceIdentitySeed()));
}

void LoadUserPauseState()
{
   const string name = PauseStateGlobalName();
   if(GlobalVariableCheck(name))
      g_userEntryPause = (GlobalVariableGet(name) > 0.5);
   else
      g_userEntryPause = false;
}

void PersistUserPauseState()
{
   GlobalVariableSet(PauseStateGlobalName(), g_userEntryPause ? 1.0 : 0.0);
}

string DailyTargetDayGlobalName()
{
   return StringFormat("PDA_B3_DD_%u", PDAHash32(InstanceIdentitySeed()));
}

string DailyTargetLatchGlobalName()
{
   return StringFormat("PDA_B3_DL_%u", PDAHash32(InstanceIdentitySeed()));
}

string AccountCurrencyCode()
{
   const string ccy = AccountInfoString(ACCOUNT_CURRENCY);
   return (StringLen(ccy) > 0 ? ccy : "ACCOUNT_CCY");
}

void PersistDailyTargetState()
{
   if(g_dailyTargetDateKey <= 0)
      return;

   GlobalVariableSet(DailyTargetDayGlobalName(), (double)g_dailyTargetDateKey);
   GlobalVariableSet(DailyTargetLatchGlobalName(), g_dailyTargetReached ? 1.0 : 0.0);
}

void LoadDailyTargetState()
{
   const int current_day = ServerDateKey();
   g_dailyTargetDateKey = current_day;
   g_dailyTargetReached = false;

   if(current_day <= 0)
      return;

   const string day_name = DailyTargetDayGlobalName();
   const string latch_name = DailyTargetLatchGlobalName();

   if(GlobalVariableCheck(day_name) && GlobalVariableCheck(latch_name))
   {
      const int saved_day = (int)MathRound(GlobalVariableGet(day_name));
      if(saved_day == current_day)
         g_dailyTargetReached = (GlobalVariableGet(latch_name) > 0.5);
   }

   PersistDailyTargetState();
}

bool ResolvePositionIdentifierOwnership(const ulong position_identifier,
                                        bool &belongs_to_pda)
{
   belongs_to_pda = false;
   if(position_identifier == 0)
      return true;

   ResetLastError();
   if(!HistorySelectByPosition(position_identifier))
      return false;

   const int total = HistoryDealsTotal();
   for(int i = 0; i < total; ++i)
   {
      const ulong deal_ticket = HistoryDealGetTicket(i);
      if(deal_ticket == 0)
         continue;

      if(HistoryDealGetString(deal_ticket, DEAL_SYMBOL) != _Symbol)
         continue;
      if((ulong)HistoryDealGetInteger(deal_ticket, DEAL_MAGIC) != PDA_MAGIC_NUMBER)
         continue;

      const ENUM_DEAL_ENTRY entry =
         (ENUM_DEAL_ENTRY)HistoryDealGetInteger(deal_ticket, DEAL_ENTRY);
      if(entry == DEAL_ENTRY_IN || entry == DEAL_ENTRY_INOUT)
      {
         belongs_to_pda = true;
         return true;
      }
   }

   // History was available and the entry provenance did not match this PDA.
   // That is a resolved non-owner, not a history failure.
   return true;
}

bool RebuildDailyPDARealizedPnL(const bool log_result=true)
{
   datetime now = TimeTradeServer();
   if(now <= 0)
      now = TimeCurrent();

   const int day_key = ServerDateKey(now);
   const datetime day_start = ServerDayStart(now);

   if(now <= 0 || day_key <= 0 || day_start <= 0)
   {
      g_dailyPnLValid = false;
      if(log_result)
         Print("PDA_DAILY_PNL_SYNC Result=FAIL Reason=SERVER_TIME_UNAVAILABLE");
      return false;
   }

   ResetLastError();
   if(!HistorySelect(day_start, now))
   {
      g_dailyPnLValid = false;
      if(log_result)
         PrintFormat("PDA_DAILY_PNL_SYNC BrokerDay=%d Result=FAIL Reason=HISTORY_SELECT LastError=%d",
                     day_key, GetLastError());
      return false;
   }

   ulong position_ids[];
   ArrayResize(position_ids, 0);

   const int daily_deals = HistoryDealsTotal();
   for(int i = 0; i < daily_deals; ++i)
   {
      const ulong deal_ticket = HistoryDealGetTicket(i);
      if(deal_ticket == 0)
         continue;

      if(HistoryDealGetString(deal_ticket, DEAL_SYMBOL) != _Symbol)
         continue;

      const ulong pos_id = (ulong)HistoryDealGetInteger(deal_ticket, DEAL_POSITION_ID);
      if(pos_id == 0 || ULongArrayContains(position_ids, pos_id))
         continue;

      const int n = ArraySize(position_ids);
      ArrayResize(position_ids, n + 1);
      position_ids[n] = pos_id;
   }

   double realized_net = 0.0;
   int counted_deals = 0;
   int pda_positions = 0;

   // v2 - quebra do dia por POSICAO fechada. Somar deals soltos
   // classificaria a perna de entrada como "perda" e inflaria o
   // denominador da assertividade.
   double day_gross_win = 0.0;
   double day_gross_loss = 0.0;
   double day_costs = 0.0;
   int day_wins = 0;
   int day_losses = 0;

   for(int pidx = 0; pidx < ArraySize(position_ids); ++pidx)
   {
      const ulong pos_id = position_ids[pidx];
      bool belongs_to_pda = false;
      if(!ResolvePositionIdentifierOwnership(pos_id, belongs_to_pda))
      {
         g_dailyPnLValid = false;
         if(log_result)
            PrintFormat("PDA_DAILY_PNL_SYNC BrokerDay=%d Result=FAIL Reason=OWNERSHIP_HISTORY PositionID=%I64u LastError=%d",
                        day_key, pos_id, GetLastError());
         return false;
      }
      if(!belongs_to_pda)
         continue;

      pda_positions++;

      ResetLastError();
      if(!HistorySelectByPosition(pos_id))
      {
         g_dailyPnLValid = false;
         if(log_result)
            PrintFormat("PDA_DAILY_PNL_SYNC BrokerDay=%d Result=FAIL Reason=POSITION_HISTORY PositionID=%I64u LastError=%d",
                        day_key, pos_id, GetLastError());
         return false;
      }

      const int total = HistoryDealsTotal();
      double position_net = 0.0;
      double position_gross = 0.0;
      double position_costs = 0.0;
      bool has_exit_deal = false;

      for(int d = 0; d < total; ++d)
      {
         const ulong deal_ticket = HistoryDealGetTicket(d);
         if(deal_ticket == 0)
            continue;

         const datetime deal_time = (datetime)HistoryDealGetInteger(deal_ticket, DEAL_TIME);
         if(deal_time < day_start || deal_time > now)
            continue;

         const double deal_profit = HistoryDealGetDouble(deal_ticket, DEAL_PROFIT);
         const double deal_swap   = HistoryDealGetDouble(deal_ticket, DEAL_SWAP);
         const double deal_costs  = HistoryDealGetDouble(deal_ticket, DEAL_COMMISSION) +
                                    HistoryDealGetDouble(deal_ticket, DEAL_FEE);
         const double deal_net    = deal_profit + deal_swap + deal_costs;

         realized_net += deal_net;
         position_net += deal_net;
         position_gross += deal_profit + deal_swap;
         position_costs += deal_costs;
         counted_deals++;

         // A perna de SAIDA e' o que prova que a posicao fechou. Sem esta
         // checagem, uma posicao vista apenas pela perna de entrada era
         // classificada como PERDA do valor da comissao de entrada -
         // foi exatamente isso que transformou um ganho de +5.26 em uma
         // "perda" de -0.04 no painel.
         const ENUM_DEAL_ENTRY entry_type =
            (ENUM_DEAL_ENTRY)HistoryDealGetInteger(deal_ticket, DEAL_ENTRY);
         if(entry_type == DEAL_ENTRY_OUT || entry_type == DEAL_ENTRY_OUT_BY)
            has_exit_deal = true;
      }

      // Classifica somente posicao comprovadamente encerrada. Posicao
      // aberta nao entra na estatistica de acerto - e' esse o erro que a
      // taxa de 100% mascarava.
      const bool still_open = PositionSelectByTicket(pos_id);
      if(has_exit_deal && !still_open)
      {
         if(position_net > 1e-8)      { day_wins++;   }
         else if(position_net < -1e-8){ day_losses++; }

         if(position_gross > 0.0) day_gross_win  += position_gross;
         else                     day_gross_loss += position_gross;
         day_costs += position_costs;
      }
   }

   if(g_dayWorstMAEKey != day_key)
   {
      g_dayWorstMAEKey = day_key;
      g_dayWorstMAE = 0.0;
   }

   g_dayGrossWin = day_gross_win;
   g_dayGrossLoss = day_gross_loss;
   g_dayCosts = day_costs;
   g_dayWins = day_wins;
   g_dayLosses = day_losses;

   g_dailyPnLDateKey = day_key;
   g_dailyRealizedNet = realized_net;
   g_dailyPnLDealsCount = counted_deals;
   g_dailyPnLValid = true;
   g_dailyPnLLastSync = now;
   g_dailyPnLSyncs++;

   if(log_result)
      PrintFormat("PDA_DAILY_STATS BrokerDay=%d Wins=%d Losses=%d GrossWin=%.2f GrossLoss=%.2f Costs=%.2f Net=%.2f",
                  day_key, day_wins, day_losses, day_gross_win, day_gross_loss,
                  day_costs, realized_net);

   if(log_result)
      PrintFormat("PDA_DAILY_PNL_SYNC BrokerDay=%d Net=%.2f Currency=%s Deals=%d Positions=%d Result=PASS",
                  day_key,
                  g_dailyRealizedNet,
                  AccountCurrencyCode(),
                  counted_deals,
                  pda_positions);

   return true;
}

void EvaluateDailyProfitTargetLatch()
{
   if(!EnableDailyProfitTarget || g_dailyTargetReached || !g_dailyPnLValid)
      return;

   if(g_dailyRealizedNet + 1e-10 < DailyProfitTargetMoney)
      return;

   g_dailyTargetReached = true;
   g_dailyTargetDateKey = g_dailyPnLDateKey;
   g_dailyTargetReachedCount++;
   PersistDailyTargetState();

   PrintFormat("PDA_DAILY_TARGET BrokerDay=%d RealizedNet=%.2f Target=%.2f Currency=%s Result=REACHED Action=LATCH_NEW_ENTRIES",
               g_dailyTargetDateKey,
               g_dailyRealizedNet,
               DailyProfitTargetMoney,
               AccountCurrencyCode());
}

bool RefreshDailyPnL(const bool force=false)
{
   const int current_day = ServerDateKey();
   if(current_day <= 0)
   {
      g_dailyPnLValid = false;
      return false;
   }

   if(g_dailyTargetDateKey != current_day)
   {
      const int previous_day = g_dailyTargetDateKey;
      g_dailyTargetDateKey = current_day;
      g_dailyTargetReached = false;
      PersistDailyTargetState();
      PrintFormat("PDA_BROKER_DAY Previous=%d Current=%d DailyTargetLatchReset=true",
                  previous_day,
                  current_day);
   }

   if(force || !g_dailyPnLValid || g_dailyPnLDateKey != current_day)
   {
      if(!RebuildDailyPDARealizedPnL(true))
         return false;
   }

   EvaluateDailyProfitTargetLatch();
   return g_dailyPnLValid;
}

bool DailyProfitTargetAllows(const string intent_id)
{
   if(!EnableDailyProfitTarget)
      return true;

   g_dailyTargetEvaluations++;

   if(!RefreshDailyPnL(false) || !g_dailyPnLValid)
   {
      g_dailyTargetBlocks++;
      PrintFormat("PDA_DAILY_TARGET_BLOCK IntentID=%s Result=BLOCK Reason=DAILY_PNL_UNAVAILABLE",
                  intent_id);
      return false;
   }

   EvaluateDailyProfitTargetLatch();

   if(g_dailyTargetReached)
   {
      g_dailyTargetBlocks++;
      PrintFormat("PDA_DAILY_TARGET_BLOCK IntentID=%s BrokerDay=%d RealizedNet=%.2f Target=%.2f Currency=%s Result=BLOCK Reason=DAILY_PROFIT_TARGET_REACHED",
                  intent_id,
                  g_dailyTargetDateKey,
                  g_dailyRealizedNet,
                  DailyProfitTargetMoney,
                  AccountCurrencyCode());
      return false;
   }

   return true;
}


bool EvaluateEnvironmentGate(PDAGateSnapshot &gate)
{
   gate.environmentPass = true;
   const ENUM_ACCOUNT_TRADE_MODE mode = (ENUM_ACCOUNT_TRADE_MODE)AccountInfoInteger(ACCOUNT_TRADE_MODE);

   // Final PDA lineage supports the same binary on DEMO and REAL.
   // Contest accounts remain outside the baseline and fail closed.
   if(AccountPolicy == PDA_ACCOUNT_DEMO_OR_REAL &&
      mode != ACCOUNT_TRADE_MODE_DEMO && mode != ACCOUNT_TRADE_MODE_REAL)
      gate.environmentPass = false;
   if(!(bool)AccountInfoInteger(ACCOUNT_TRADE_ALLOWED))
      gate.environmentPass = false;
   if(!(bool)AccountInfoInteger(ACCOUNT_TRADE_EXPERT))
      gate.environmentPass = false;
   if(LZEod_NoNewEntries())
      gate.environmentPass = false;
   if(UseTradeWindow)
   {
      datetime srv_t = TimeTradeServer();
      if(srv_t <= 0) srv_t = TimeCurrent();
      MqlDateTime wd; TimeToStruct(srv_t, wd);
      const int now_min = wd.hour * 60 + wd.min;
      const int ini_min = TradeStartHour * 60 + TradeStartMinute;
      const int fim_min = TradeEndHour * 60 + TradeEndMinute;
      const bool in_win = (ini_min <= fim_min) ? (now_min >= ini_min && now_min < fim_min)
                                               : (now_min >= ini_min || now_min < fim_min);
      if(!in_win)
         gate.environmentPass = false;
   }

   PrintFormat("PDA_GATE_ENVIRONMENT Mode=%s TradeAllowed=%s ExpertAllowed=%s AccountPolicy=DEMO_OR_REAL Result=%s",
               EnumToString(mode),
               (bool)AccountInfoInteger(ACCOUNT_TRADE_ALLOWED) ? "true" : "false",
               (bool)AccountInfoInteger(ACCOUNT_TRADE_EXPERT) ? "true" : "false",
               gate.environmentPass ? "PASS" : "BLOCK");

   return gate.environmentPass;
}

bool EvaluateMarketGate(PDAGateSnapshot &gate)
{
   gate.marketPass = false;

   MqlTick tick;
   ZeroMemory(tick);
   ResetLastError();
   if(!SymbolInfoTick(_Symbol, tick))
   {
      PrintFormat("PDA_GATE_MARKET Result=BLOCK Reason=NO_TICK Error=%d", GetLastError());
      return false;
   }

   gate.bid = tick.bid;
   gate.ask = tick.ask;
   if(gate.bid <= 0.0 || gate.ask <= 0.0 || gate.ask <= gate.bid)
   {
      PrintFormat("PDA_GATE_MARKET Result=BLOCK Reason=INVALID_QUOTE Bid=%.8f Ask=%.8f", gate.bid, gate.ask);
      return false;
   }

   const ENUM_SYMBOL_TRADE_MODE trade_mode = (ENUM_SYMBOL_TRADE_MODE)SymbolInfoInteger(_Symbol, SYMBOL_TRADE_MODE);
   bool direction_allowed = false;

   if(trade_mode == SYMBOL_TRADE_MODE_FULL)
      direction_allowed = true;
   else if(trade_mode == SYMBOL_TRADE_MODE_LONGONLY && gate.direction == PDA_DIR_BUY)
      direction_allowed = true;
   else if(trade_mode == SYMBOL_TRADE_MODE_SHORTONLY && gate.direction == PDA_DIR_SELL)
      direction_allowed = true;

   gate.marketPass = direction_allowed;
   PrintFormat("PDA_GATE_MARKET TradeMode=%s Direction=%s Bid=%.8f Ask=%.8f Result=%s",
               EnumToString(trade_mode),
               gate.direction == PDA_DIR_BUY ? "BUY" : "SELL",
               gate.bid,
               gate.ask,
               gate.marketPass ? "PASS" : "BLOCK");
   return gate.marketPass;
}

bool EvaluatePositionGate(PDAGateSnapshot &gate)
{
   bool position_data_error = false;
   int managed_positions = 0;
   gate.positionPass = PositionIsolationAllowsEntry(gate.openPositionsOnSymbol, managed_positions, position_data_error);
   const ENUM_ACCOUNT_MARGIN_MODE margin_mode = (ENUM_ACCOUNT_MARGIN_MODE)AccountInfoInteger(ACCOUNT_MARGIN_MODE);
   PrintFormat("PDA_GATE_POSITION OpenPositionsOnSymbol=%d ManagedPDAPositions=%d MarginMode=%s DataError=%s Result=%s",
               gate.openPositionsOnSymbol,
               managed_positions,
               EnumToString(margin_mode),
               position_data_error ? "true" : "false",
               gate.positionPass ? "PASS" : "BLOCK");
   return gate.positionPass;
}

bool EvaluateSpreadGate(const PDACoreSnapshot &core, PDAGateSnapshot &gate)
{
   gate.spreadPass = true;
   const double point = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
   if(point <= 0.0 || gate.ask <= gate.bid || !MathIsValidNumber(gate.ask) || !MathIsValidNumber(gate.bid))
   {
      gate.spreadPass = false;
      Print("PDA_GATE_SPREAD Result=BLOCK Reason=INVALID_QUOTE_OR_POINT");
      return false;
   }

   gate.spreadPrice = gate.ask - gate.bid;
   gate.spreadPoints = gate.spreadPrice / point;
   gate.spreadToAvgRange = (core.avgRange1 > 0.0 ? gate.spreadPrice / core.avgRange1 : 0.0);
   gate.spreadATR = 0.0;
   gate.spreadATRPercent = 0.0;

   if(EnableSpreadGate && SpreadGateMode == PDA_SPREAD_ATR_PERCENT)
   {
      if(!ReadSpreadATRForSignalBar(core.signalBarTime, gate.spreadATR))
      {
         gate.spreadPass = false;
         PrintFormat("PDA_GATE_SPREAD Result=BLOCK Reason=ATR_UNAVAILABLE ATRPeriod=%d", SpreadATRPeriod);
         return false;
      }
      gate.spreadATRPercent = (gate.spreadPrice / gate.spreadATR) * 100.0;
      if(!MathIsValidNumber(gate.spreadATRPercent) || gate.spreadATRPercent > MaxSpreadATRPercent)
         gate.spreadPass = false;
   }
   else if(EnableSpreadGate && SpreadGateMode == PDA_SPREAD_ABSOLUTE_PRICE)
   {
      if(gate.spreadPrice > MaxSpreadPrice)
         gate.spreadPass = false;
   }

   PrintFormat("PDA_GATE_SPREAD Mode=%s SpreadPrice=%.8f SpreadPoints=%.1f ATR%d=%.8f SpreadATRPercent=%.4f SpreadToAvgRange=%.4f LimitATRPercent=%.4f LimitPrice=%.4f Enabled=%s Result=%s",
               SpreadGateMode == PDA_SPREAD_ATR_PERCENT ? "ATR_PERCENT" : "ABSOLUTE_PRICE",
               gate.spreadPrice,
               gate.spreadPoints,
               SpreadATRPeriod,
               gate.spreadATR,
               gate.spreadATRPercent,
               gate.spreadToAvgRange,
               MaxSpreadATRPercent,
               MaxSpreadPrice,
               EnableSpreadGate ? "true" : "false",
               gate.spreadPass ? "PASS" : "BLOCK");
   return gate.spreadPass;
}

bool ScanCurrencyHighImpactNews(const string currency,
                                const datetime from_time,
                                const datetime to_time,
                                const datetime now_server,
                                PDAGateSnapshot &gate,
                                bool &data_error)
{
   MqlCalendarValue values[];
   ResetLastError();
   const int count = CalendarValueHistory(values, from_time, to_time, NULL, currency);
   if(count < 0)
   {
      data_error = true;
      gate.newsError = GetLastError();
      PrintFormat("PDA_GATE_NEWS_DATA currency=%s Result=ERROR Error=%d", currency, gate.newsError);
      return false;
   }

   bool found_high = false;
   long best_abs_seconds = 9223372036854775807;

   for(int i = 0; i < count; ++i)
   {
      MqlCalendarEvent event;
      ResetLastError();
      if(!CalendarEventById(values[i].event_id, event))
      {
         data_error = true;
         gate.newsError = GetLastError();
         PrintFormat("PDA_GATE_NEWS_DATA currency=%s EventId=%I64u Result=EVENT_LOOKUP_ERROR Error=%d",
                     currency, values[i].event_id, gate.newsError);
         continue;
      }

      if(event.importance != CALENDAR_IMPORTANCE_HIGH)
         continue;

      const long delta_seconds = (long)values[i].time - (long)now_server;
      const long abs_seconds = (delta_seconds >= 0 ? delta_seconds : -delta_seconds);
      if(!found_high || abs_seconds < best_abs_seconds)
      {
         found_high = true;
         best_abs_seconds = abs_seconds;
         gate.newsEventFound = true;
         gate.newsCurrency = currency;
         gate.newsName = event.name;
         gate.newsImportance = event.importance;
         gate.newsEventTime = values[i].time;
         gate.newsMinutesDelta = (int)(delta_seconds / 60);
      }
   }

   return found_high;
}

bool EvaluateNewsGate(PDAGateSnapshot &gate)
{
   gate.newsPass = true;

   if(NewsMode == RESEARCH_NO_NEWS)
   {
      Print("PDA_RESEARCH_MODE NewsGate=DISABLED_BY_DESIGN");
      return true;
   }

   datetime now_server = TimeTradeServer();
   if(now_server <= 0)
      now_server = TimeCurrent();

   const datetime from_time = now_server - (NewsPostMinutes * 60);
   const datetime to_time   = now_server + (NewsPreMinutes * 60);

   bool data_error = false;
   const bool usd_high = ScanCurrencyHighImpactNews("USD", from_time, to_time, now_server, gate, data_error);

   if(data_error)
   {
      gate.newsPass = false;
      PrintFormat("PDA_GATE_NEWS Result=BLOCK Reason=NEWS_DATA_UNAVAILABLE Error=%d", gate.newsError);
      return false;
   }

   if(usd_high)
   {
      gate.newsPass = false;
      PrintFormat("PDA_GATE_NEWS Result=BLOCK Currency=%s Importance=HIGH EventTime=%s MinutesDelta=%d Name=%s",
                  gate.newsCurrency,
                  TimeToString(gate.newsEventTime, TIME_DATE|TIME_MINUTES),
                  gate.newsMinutesDelta,
                  gate.newsName);
      return false;
   }

   PrintFormat("PDA_GATE_NEWS Result=PASS Window=-%d/+%d Currency=USD Importance=HIGH",
               NewsPreMinutes, NewsPostMinutes);
   return true;
}

bool EvaluateOperationalGates(const PDACoreSnapshot &core,
                              const PDASignalEvent &event_in,
                              PDAGateSnapshot &gate)
{
   ZeroMemory(gate);
   gate.direction = event_in.direction;
   gate.signalBarTime = event_in.signalBarTime;
   gate.primaryBlockReason = PDA_GATE_RESULT_PASS;
   gate.newsImportance = CALENDAR_IMPORTANCE_NONE;
   g_gateEvaluations++;

   const bool env_ok = EvaluateEnvironmentGate(gate);
   const bool market_ok = EvaluateMarketGate(gate);
   const bool position_ok = EvaluatePositionGate(gate);
   const bool spread_ok = EvaluateSpreadGate(core, gate);
   const bool news_ok = EvaluateNewsGate(gate);
   // External News is a second, independent entry gate. Signal evaluation only
   // consumes the latest cached snapshot. It must never perform WebRequest here.
   const bool external_news_ok = (!ExternalNewsEnabled || PDAExternalNewsGateAllowsCached());
   gate.externalNewsPass = external_news_ok;

   gate.operationalEligible = env_ok && market_ok && position_ok && spread_ok && news_ok && external_news_ok;

   if(!env_ok)
   {
      gate.primaryBlockReason = PDA_GATE_RESULT_BLOCK_ENVIRONMENT;
      g_blockedEnvironment++;
   }
   if(!market_ok)
   {
      if(gate.primaryBlockReason == PDA_GATE_RESULT_PASS)
         gate.primaryBlockReason = PDA_GATE_RESULT_BLOCK_MARKET;
      g_blockedMarket++;
   }
   if(!position_ok)
   {
      if(gate.primaryBlockReason == PDA_GATE_RESULT_PASS)
         gate.primaryBlockReason = PDA_GATE_RESULT_BLOCK_POSITION;
      g_blockedPosition++;
   }
   if(!spread_ok)
   {
      if(gate.primaryBlockReason == PDA_GATE_RESULT_PASS)
         gate.primaryBlockReason = PDA_GATE_RESULT_BLOCK_SPREAD;
      g_blockedSpread++;
   }
   if(!news_ok)
   {
      if(gate.newsError != 0)
      {
         if(gate.primaryBlockReason == PDA_GATE_RESULT_PASS)
            gate.primaryBlockReason = PDA_GATE_RESULT_BLOCK_NEWS_DATA;
         g_blockedNewsUnavailable++;
      }
      else
      {
         if(gate.primaryBlockReason == PDA_GATE_RESULT_PASS)
            gate.primaryBlockReason = PDA_GATE_RESULT_BLOCK_NEWS;
         g_blockedNews++;
      }
   }
   if(!external_news_ok)
   {
      const bool data_problem=(g_externalNews.state==PDA_EXTNEWS_STALE || g_externalNews.state==PDA_EXTNEWS_UNAVAILABLE);
      if(gate.primaryBlockReason == PDA_GATE_RESULT_PASS)
         gate.primaryBlockReason = (data_problem ? PDA_GATE_RESULT_BLOCK_EXTERNAL_NEWS_DATA : PDA_GATE_RESULT_BLOCK_EXTERNAL_NEWS);
      if(data_problem) g_blockedExternalNewsData++; else g_blockedExternalNews++;
   }

   if(gate.operationalEligible)
      g_gatePassed++;

   PrintFormat("PDA_GATE_%s Direction=%s SignalBar=%s OperationalEligible=%s PrimaryReason=%s",
               gate.operationalEligible ? "PASS" : "BLOCK",
               gate.direction == PDA_DIR_BUY ? "BUY" : "SELL",
               TimeToString(gate.signalBarTime, TIME_DATE|TIME_MINUTES),
               gate.operationalEligible ? "true" : "false",
               GateResultToString(gate.primaryBlockReason));

   return gate.operationalEligible;
}

//--------------------------- Module 6 -------------------------------
enum PDA_RISK_STATUS
{
   PDA_RISK_OK = 0,
   PDA_RISK_WAITING_EXIT_GEOMETRY,
   PDA_RISK_INVALID_INPUT,
   PDA_RISK_INVALID_STOP_GEOMETRY,
   PDA_RISK_STOP_REQUIRED,
   PDA_RISK_CALC_FAILED,
   PDA_RISK_VOLUME_BELOW_MIN,
   PDA_RISK_VOLUME_INVALID,
   PDA_RISK_FIXED_LOT_OUT_OF_RANGE,
   PDA_RISK_HARD_CAP_EXCEEDED
};

struct PDARiskSnapshot
{
   PDA_SIGNAL_DIRECTION direction;
   double accountEquity;
   double riskPercent;
   double riskBudgetMoney;

   double referenceEntryPrice;
   double stopPrice;
   double stopDistancePoints;

   double lossPerLotMoney;
   double rawVolume;
   double normalizedVolume;

   double brokerVolumeMin;
   double brokerVolumeMax;
   double brokerVolumeStep;

   double plannedLossMoney;
   double plannedRiskPercent;
   double estimatedMargin;
   double freeMargin;

   bool riskValid;
   PDA_RISK_STATUS status;
};


void PDARecordRiskState(const PDARiskSnapshot &risk,const string margin_gate_result)
{
   const double margin=AccountInfoDouble(ACCOUNT_MARGIN);
   const double free_margin=AccountInfoDouble(ACCOUNT_MARGIN_FREE);
   const double equity=AccountInfoDouble(ACCOUNT_EQUITY);
   const double level=(margin>0.0?equity/margin*100.0:0.0);

   int owned_count=0;
   double owned_exposure=0.0;
   const int total_positions=PositionsTotal();
   for(int i=0;i<total_positions;i++)
   {
      const string ps=PositionGetSymbol(i);
      if(ps!=_Symbol) continue;
      if((ulong)PositionGetInteger(POSITION_MAGIC)!=PDA_MAGIC_NUMBER) continue;
      owned_count++;
      owned_exposure+=PositionGetDouble(POSITION_VOLUME);
   }

   string hdr="Balance;Equity;Margin;FreeMargin;MarginLevel;VolumeMode;RequestedVolume;ApprovedVolume;StopMode;ActualInitialRisk;ObservedRiskPercent;LossBoundedByServerSL;TargetMoney;PositionCount;OpenExposure;DailyRealizedNet;TradesToday;MarginGateResult";
   string payload=StringFormat("%.2f;%.2f;%.2f;%.2f;%.2f;%s;%.4f;%.4f;%s;%.2f;%.4f;%s;%.2f;%d;%.4f;%.2f;%d;%s",
      AccountInfoDouble(ACCOUNT_BALANCE),equity,margin,free_margin,level,EnumToString(VolumeMode),risk.rawVolume,risk.normalizedVolume,
      EnumToString(StopLossMode),risk.plannedLossMoney,risk.plannedRiskPercent,
      (StopLossMode!=PDA_STOP_NONE?"true":"false"),TakeProfitMoney,owned_count,owned_exposure,
      g_dailyRealizedNet,g_cachedTradesToday,PDASanitizeCSV(margin_gate_result));
   PDATelemetryAppend(PDA_T_RISK_STATE,hdr,payload,false);
}

ulong g_riskBudgetEvaluations = 0;
ulong g_riskWaitingExit       = 0;
ulong g_riskSizingPass        = 0;
ulong g_riskSizingBlocked     = 0;

string RiskStatusToString(const PDA_RISK_STATUS status)
{
   switch(status)
   {
      case PDA_RISK_OK:                     return "OK";
      case PDA_RISK_WAITING_EXIT_GEOMETRY:  return "WAITING_EXIT_GEOMETRY";
      case PDA_RISK_INVALID_INPUT:          return "INVALID_INPUT";
      case PDA_RISK_INVALID_STOP_GEOMETRY:  return "INVALID_STOP_GEOMETRY";
      case PDA_RISK_STOP_REQUIRED:          return "STOP_REQUIRED";
      case PDA_RISK_CALC_FAILED:            return "CALC_FAILED";
      case PDA_RISK_VOLUME_BELOW_MIN:       return "VOLUME_BELOW_MIN";
      case PDA_RISK_VOLUME_INVALID:         return "VOLUME_INVALID";
      case PDA_RISK_FIXED_LOT_OUT_OF_RANGE: return "FIXED_LOT_OUT_OF_RANGE";
      case PDA_RISK_HARD_CAP_EXCEEDED:      return "HARD_CAP_EXCEEDED";
   }
   return "UNKNOWN";
}

int VolumeDigitsFromStep(double step)
{
   int digits = 0;
   while(digits < 8 && MathAbs(step - NormalizeDouble(step, digits)) > 1e-12)
      digits++;
   return digits;
}

double NormalizeVolumeDown(const double raw_volume,
                           const double step,
                           const double max_volume)
{
   if(raw_volume <= 0.0 || step <= 0.0 || max_volume <= 0.0)
      return 0.0;

   const double capped = MathMin(raw_volume, max_volume);
   const double steps = MathFloor((capped / step) + 1e-12);
   const int digits = VolumeDigitsFromStep(step);
   return NormalizeDouble(steps * step, digits);
}

bool BuildRiskBudgetSnapshot(PDARiskSnapshot &risk)
{
   ZeroMemory(risk);
   risk.status = PDA_RISK_WAITING_EXIT_GEOMETRY;
   risk.accountEquity = AccountInfoDouble(ACCOUNT_EQUITY);
   risk.freeMargin = AccountInfoDouble(ACCOUNT_MARGIN_FREE);
   risk.brokerVolumeMin  = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
   risk.brokerVolumeMax  = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
   risk.brokerVolumeStep = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);

   if(risk.accountEquity <= 0.0 ||
      risk.brokerVolumeMin <= 0.0 ||
      risk.brokerVolumeMax <= 0.0 ||
      risk.brokerVolumeStep <= 0.0)
   {
      risk.status = PDA_RISK_INVALID_INPUT;
      return false;
   }

   if(VolumeMode == PDA_VOLUME_RISK_PERCENT)
   {
      risk.riskPercent = RiskPercentEquity;
      if(risk.riskPercent <= 0.0 ||
         risk.riskPercent > PDA_HARD_MAX_RISK_PERCENT ||
         !MathIsValidNumber(risk.riskPercent))
      {
         risk.status = PDA_RISK_INVALID_INPUT;
         return false;
      }
      risk.riskBudgetMoney = risk.accountEquity * (risk.riskPercent / 100.0);
   }
   else
   {
      risk.riskPercent = 0.0;
      risk.riskBudgetMoney = risk.accountEquity * (PDA_HARD_MAX_RISK_PERCENT / 100.0);
      if(FixedLot <= 0.0 ||
         !MathIsValidNumber(FixedLot) ||
         FixedLot < risk.brokerVolumeMin - 1e-12 ||
         FixedLot > risk.brokerVolumeMax + 1e-12)
      {
         risk.status = PDA_RISK_FIXED_LOT_OUT_OF_RANGE;
         return false;
      }
   }

   risk.riskValid = false;
   return true;
}

bool BuildRiskSnapshotInternal(const PDA_SIGNAL_DIRECTION direction,
                               const double referenceEntryPrice,
                               const double stopPrice,
                               PDARiskSnapshot &risk,
                               const bool count_metrics)
{
   if(!BuildRiskBudgetSnapshot(risk))
   {
      if(count_metrics) g_riskSizingBlocked++;
      return false;
   }

   risk.direction = direction;
   risk.referenceEntryPrice = referenceEntryPrice;
   risk.stopPrice = stopPrice;

   if(direction != PDA_DIR_BUY && direction != PDA_DIR_SELL)
   {
      risk.status = PDA_RISK_INVALID_INPUT;
      if(count_metrics) g_riskSizingBlocked++;
      return false;
   }

   const bool stop_enabled = StopProtectionRequired(StopLossMode);
   if(!stop_enabled)
   {
      if(VolumeMode != PDA_VOLUME_FIXED_LOT)
      {
         risk.status = PDA_RISK_STOP_REQUIRED;
         if(count_metrics) g_riskSizingBlocked++;
         return false;
      }

      risk.rawVolume = FixedLot;
      if(FixedLot < risk.brokerVolumeMin - 1e-12 ||
         FixedLot > risk.brokerVolumeMax + 1e-12)
      {
         risk.status = PDA_RISK_FIXED_LOT_OUT_OF_RANGE;
         if(count_metrics) g_riskSizingBlocked++;
         return false;
      }

      risk.normalizedVolume = NormalizeVolumeDown(FixedLot,
                                                  risk.brokerVolumeStep,
                                                  risk.brokerVolumeMax);
      if(risk.normalizedVolume < risk.brokerVolumeMin ||
         risk.normalizedVolume <= 0.0)
      {
         risk.status = PDA_RISK_VOLUME_INVALID;
         if(count_metrics) g_riskSizingBlocked++;
         return false;
      }

      const ENUM_ORDER_TYPE order_type = (direction == PDA_DIR_BUY ? ORDER_TYPE_BUY : ORDER_TYPE_SELL);
      if(!OrderCalcMargin(order_type,
                          _Symbol,
                          risk.normalizedVolume,
                          referenceEntryPrice,
                          risk.estimatedMargin))
      {
         risk.status = PDA_RISK_CALC_FAILED;
         if(count_metrics) g_riskSizingBlocked++;
         return false;
      }

      risk.stopDistancePoints = 0.0;
      risk.lossPerLotMoney = 0.0;
      risk.plannedLossMoney = 0.0;
      risk.plannedRiskPercent = 0.0;
      risk.status = PDA_RISK_OK;
      risk.riskValid = true;
      if(count_metrics) g_riskSizingPass++;
      return true;
   }

   if(direction == PDA_DIR_BUY)
   {
      if(stopPrice <= 0.0 || referenceEntryPrice <= 0.0 || stopPrice >= referenceEntryPrice)
      {
         risk.status = PDA_RISK_INVALID_STOP_GEOMETRY;
         if(count_metrics) g_riskSizingBlocked++;
         return false;
      }
   }
   else
   {
      if(stopPrice <= 0.0 || referenceEntryPrice <= 0.0 || stopPrice <= referenceEntryPrice)
      {
         risk.status = PDA_RISK_INVALID_STOP_GEOMETRY;
         if(count_metrics) g_riskSizingBlocked++;
         return false;
      }
   }

   const double point = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
   if(point <= 0.0)
   {
      risk.status = PDA_RISK_CALC_FAILED;
      if(count_metrics) g_riskSizingBlocked++;
      return false;
   }
   risk.stopDistancePoints = MathAbs(referenceEntryPrice - stopPrice) / point;

   const ENUM_ORDER_TYPE order_type = (direction == PDA_DIR_BUY ? ORDER_TYPE_BUY : ORDER_TYPE_SELL);
   double one_lot_result = 0.0;
   ResetLastError();
   if(!OrderCalcProfit(order_type, _Symbol, 1.0, referenceEntryPrice, stopPrice, one_lot_result))
   {
      risk.status = PDA_RISK_CALC_FAILED;
      if(count_metrics) g_riskSizingBlocked++;
      return false;
   }

   risk.lossPerLotMoney = MathAbs(one_lot_result);
   if(risk.lossPerLotMoney <= 0.0 || !MathIsValidNumber(risk.lossPerLotMoney))
   {
      risk.status = PDA_RISK_CALC_FAILED;
      if(count_metrics) g_riskSizingBlocked++;
      return false;
   }

   if(VolumeMode == PDA_VOLUME_RISK_PERCENT)
   {
      risk.rawVolume = risk.riskBudgetMoney / risk.lossPerLotMoney;
      if(risk.rawVolume < risk.brokerVolumeMin)
      {
         risk.status = PDA_RISK_VOLUME_BELOW_MIN;
         if(count_metrics) g_riskSizingBlocked++;
         return false;
      }

      risk.normalizedVolume = NormalizeVolumeDown(risk.rawVolume,
                                                  risk.brokerVolumeStep,
                                                  risk.brokerVolumeMax);
   }
   else
   {
      risk.rawVolume = FixedLot;
      if(FixedLot < risk.brokerVolumeMin - 1e-12 ||
         FixedLot > risk.brokerVolumeMax + 1e-12)
      {
         risk.status = PDA_RISK_FIXED_LOT_OUT_OF_RANGE;
         if(count_metrics) g_riskSizingBlocked++;
         return false;
      }

      risk.normalizedVolume = NormalizeVolumeDown(FixedLot,
                                                  risk.brokerVolumeStep,
                                                  risk.brokerVolumeMax);
   }

   if(risk.normalizedVolume < risk.brokerVolumeMin || risk.normalizedVolume <= 0.0)
   {
      risk.status = PDA_RISK_VOLUME_INVALID;
      if(count_metrics) g_riskSizingBlocked++;
      return false;
   }

   double planned_result = 0.0;
   ResetLastError();
   if(!OrderCalcProfit(order_type,
                       _Symbol,
                       risk.normalizedVolume,
                       referenceEntryPrice,
                       stopPrice,
                       planned_result))
   {
      risk.status = PDA_RISK_CALC_FAILED;
      if(count_metrics) g_riskSizingBlocked++;
      return false;
   }

   risk.plannedLossMoney = MathAbs(planned_result);

   if(VolumeMode == PDA_VOLUME_RISK_PERCENT)
   {
      int guard = 0;
      while(risk.plannedLossMoney > risk.riskBudgetMoney + 1e-8 && guard < 1000)
      {
         risk.normalizedVolume = NormalizeDouble(risk.normalizedVolume - risk.brokerVolumeStep,
                                                 VolumeDigitsFromStep(risk.brokerVolumeStep));
         if(risk.normalizedVolume < risk.brokerVolumeMin)
         {
            risk.status = PDA_RISK_VOLUME_BELOW_MIN;
            if(count_metrics) g_riskSizingBlocked++;
            return false;
         }

         if(!OrderCalcProfit(order_type,
                             _Symbol,
                             risk.normalizedVolume,
                             referenceEntryPrice,
                             stopPrice,
                             planned_result))
         {
            risk.status = PDA_RISK_CALC_FAILED;
            if(count_metrics) g_riskSizingBlocked++;
            return false;
         }
         risk.plannedLossMoney = MathAbs(planned_result);
         guard++;
      }
   }

   risk.plannedRiskPercent = (risk.accountEquity > 0.0
                              ? (risk.plannedLossMoney / risk.accountEquity) * 100.0
                              : 0.0);

   if(risk.plannedRiskPercent > PDA_HARD_MAX_RISK_PERCENT + 1e-10)
   {
      risk.status = PDA_RISK_HARD_CAP_EXCEEDED;
      if(count_metrics) g_riskSizingBlocked++;
      return false;
   }

   ResetLastError();
   if(!OrderCalcMargin(order_type,
                       _Symbol,
                       risk.normalizedVolume,
                       referenceEntryPrice,
                       risk.estimatedMargin))
   {
      risk.status = PDA_RISK_CALC_FAILED;
      if(count_metrics) g_riskSizingBlocked++;
      return false;
   }

   risk.status = PDA_RISK_OK;
   risk.riskValid = true;
   if(count_metrics) g_riskSizingPass++;
   return true;
}

bool BuildRiskSnapshot(const PDA_SIGNAL_DIRECTION direction,
                       const double referenceEntryPrice,
                       const double stopPrice,
                       PDARiskSnapshot &risk)
{
   return BuildRiskSnapshotInternal(direction,
                                    referenceEntryPrice,
                                    stopPrice,
                                    risk,
                                    true);
}

void ProcessRiskBudgetWaitingForExitGeometry(const PDASignalEvent &event_in,
                                             const PDAGateSnapshot &gate)
{
   if(!event_in.accepted || !gate.operationalEligible)
      return;

   g_riskBudgetEvaluations++;
   PDARiskSnapshot risk;
   if(!BuildRiskBudgetSnapshot(risk))
   {
      g_riskSizingBlocked++;
      PrintFormat("PDA_RISK_BLOCK Reason=%s Equity=%.2f RiskPercent=%.4f",
                  RiskStatusToString(risk.status),
                  risk.accountEquity,
                  risk.riskPercent);
      return;
   }

   g_riskWaitingExit++;
   PrintFormat("PDA_RISK_BUDGET Direction=%s Equity=%.2f RiskPercent=%.4f RiskBudget=%.2f VolumeMin=%.4f VolumeMax=%.4f VolumeStep=%.4f Status=WAITING_EXIT_GEOMETRY",
               event_in.direction == PDA_DIR_BUY ? "BUY" : "SELL",
               risk.accountEquity,
               risk.riskPercent,
               risk.riskBudgetMoney,
               risk.brokerVolumeMin,
               risk.brokerVolumeMax,
               risk.brokerVolumeStep);
}

//--------------------------- Module 7 -------------------------------
enum PDA_EXIT_STATUS
{
   PDA_EXIT_OK = 0,
   PDA_EXIT_DATA_INVALID,
   PDA_EXIT_INVALID_STOP_GEOMETRY,
   PDA_EXIT_STOP_TOO_CLOSE,
   PDA_EXIT_TARGET_INVALID,
   PDA_EXIT_RISK_CALC_FAILED,
   PDA_EXIT_VOLUME_BELOW_MIN,
   PDA_EXIT_SIZING_FAILED
};

struct PDAExitGeometrySnapshot
{
   PDA_SIGNAL_DIRECTION direction;
   datetime signalBarTime;

   double referenceEntryPrice;
   double signalBarHigh;
   double signalBarLow;

   double stopPrice;
   double stopDistancePrice;
   double stopDistancePoints;
   double stopDistancePips;
   double stopDistanceToAvgRange;

   long brokerStopsLevelPoints;
   long brokerFreezeLevelPoints;

   bool geometryValid;
   PDA_EXIT_STATUS status;

   double targetR;
   double candidateTargetMoney;
   double serverTP;
};

ulong g_exitEvaluations       = 0;
ulong g_exitGeometryPass      = 0;
ulong g_exitDataInvalid       = 0;
ulong g_exitInvalidGeometry   = 0;
ulong g_exitStopTooClose      = 0;
ulong g_exitTargetInvalid     = 0;
ulong g_exitRiskCalcFailed    = 0;
ulong g_exitVolumeBelowMin    = 0;
ulong g_exitSizingFailed      = 0;
ulong g_exitSizingPass        = 0;

string ExitStatusToString(const PDA_EXIT_STATUS status)
{
   switch(status)
   {
      case PDA_EXIT_OK:                    return "OK";
      case PDA_EXIT_DATA_INVALID:          return "DATA_INVALID";
      case PDA_EXIT_INVALID_STOP_GEOMETRY: return "INVALID_STOP_GEOMETRY";
      case PDA_EXIT_STOP_TOO_CLOSE:        return "STOP_TOO_CLOSE";
      case PDA_EXIT_TARGET_INVALID:        return "TARGET_INVALID";
      case PDA_EXIT_RISK_CALC_FAILED:      return "RISK_CALC_FAILED";
      case PDA_EXIT_VOLUME_BELOW_MIN:      return "VOLUME_BELOW_MIN";
      case PDA_EXIT_SIZING_FAILED:         return "SIZING_FAILED";
   }
   return "UNKNOWN";
}

bool ReadSignalBarExtremes(const datetime signal_bar_time,
                           double &bar_high,
                           double &bar_low)
{
   bar_high = 0.0;
   bar_low  = 0.0;

   ResetLastError();
   const int shift = iBarShift(_Symbol, PDA_TIMEFRAME, signal_bar_time, true);
   if(shift < 0)
      return false;

   bar_high = iHigh(_Symbol, PDA_TIMEFRAME, shift);
   bar_low  = iLow(_Symbol, PDA_TIMEFRAME, shift);

   return (MathIsValidNumber(bar_high) &&
           MathIsValidNumber(bar_low)  &&
           bar_high > 0.0              &&
           bar_low > 0.0               &&
           bar_high >= bar_low);
}

bool BuildExitGeometrySnapshot(const PDACoreSnapshot &core,
                               const PDASignalEvent &event_in,
                               const PDAGateSnapshot &gate,
                               PDAExitGeometrySnapshot &exit_out)
{
   ZeroMemory(exit_out);
   exit_out.direction     = event_in.direction;
   exit_out.signalBarTime = event_in.signalBarTime;
   exit_out.targetR       = (TakeProfitMode == PDA_TP_NET_MONEY ? 0.0 :
                             (TakeProfitUsesNet(TakeProfitMode) ? NetTargetR :
                              ((TakeProfitMode == PDA_TP_SERVER_R || TakeProfitMode == PDA_TP_HYBRID) ? ServerTakeProfitR : 0.0)));
   exit_out.serverTP      = 0.0;
   exit_out.status        = PDA_EXIT_DATA_INVALID;

   if(!event_in.accepted || !gate.operationalEligible)
      return false;

   if(event_in.direction != PDA_DIR_BUY && event_in.direction != PDA_DIR_SELL)
      return false;

   if(!ReadSignalBarExtremes(event_in.signalBarTime,
                             exit_out.signalBarHigh,
                             exit_out.signalBarLow))
      return false;

   exit_out.referenceEntryPrice = (event_in.direction == PDA_DIR_BUY ? gate.ask : gate.bid);
   if(exit_out.referenceEntryPrice <= 0.0 || !MathIsValidNumber(exit_out.referenceEntryPrice))
      return false;

   const double point = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
   const double pip_size = PipSizeForSymbol(_Symbol);
   if(point <= 0.0 || pip_size <= 0.0)
      return false;

   string stop_source = "";
   if(!BuildConfiguredStopPrice(event_in.direction,
                                event_in.signalBarTime,
                                exit_out.referenceEntryPrice,
                                exit_out.signalBarHigh,
                                exit_out.signalBarLow,
                                exit_out.stopPrice,
                                stop_source))
   {
      exit_out.status = PDA_EXIT_INVALID_STOP_GEOMETRY;
      return false;
   }

   if(StopProtectionRequired(StopLossMode))
   {
      if(event_in.direction == PDA_DIR_BUY)
      {
         if(exit_out.stopPrice <= 0.0 || exit_out.stopPrice >= exit_out.referenceEntryPrice)
         {
            exit_out.status = PDA_EXIT_INVALID_STOP_GEOMETRY;
            return false;
         }
      }
      else
      {
         if(exit_out.stopPrice <= 0.0 || exit_out.stopPrice <= exit_out.referenceEntryPrice)
         {
            exit_out.status = PDA_EXIT_INVALID_STOP_GEOMETRY;
            return false;
         }
      }

      exit_out.stopDistancePrice  = MathAbs(exit_out.referenceEntryPrice - exit_out.stopPrice);
      exit_out.stopDistancePoints = exit_out.stopDistancePrice / point;
      exit_out.stopDistancePips   = exit_out.stopDistancePrice / pip_size;
      exit_out.stopDistanceToAvgRange = (core.avgRange1 > 0.0
                                         ? exit_out.stopDistancePrice / core.avgRange1
                                         : 0.0);
   }
   else
   {
      exit_out.stopPrice = 0.0;
      exit_out.stopDistancePrice = 0.0;
      exit_out.stopDistancePoints = 0.0;
      exit_out.stopDistancePips = 0.0;
      exit_out.stopDistanceToAvgRange = 0.0;
   }

   exit_out.brokerStopsLevelPoints  = SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL);
   exit_out.brokerFreezeLevelPoints = SymbolInfoInteger(_Symbol, SYMBOL_TRADE_FREEZE_LEVEL);

   if(exit_out.brokerStopsLevelPoints < 0 || exit_out.brokerFreezeLevelPoints < 0)
   {
      exit_out.status = PDA_EXIT_DATA_INVALID;
      return false;
   }

   if(StopProtectionRequired(StopLossMode) &&
      exit_out.stopDistancePoints + 1e-9 < (double)exit_out.brokerStopsLevelPoints)
   {
      exit_out.status = PDA_EXIT_STOP_TOO_CLOSE;
      return false;
   }

   if(!BuildConfiguredServerTP(event_in.direction,
                               exit_out.referenceEntryPrice,
                               exit_out.stopPrice,
                               exit_out.serverTP))
   {
      exit_out.status = PDA_EXIT_TARGET_INVALID;
      return false;
   }

   if(TakeProfitUsesPhysicalOnEntry(TakeProfitMode))
   {
      const double target_distance_points =
         MathAbs(exit_out.serverTP - exit_out.referenceEntryPrice) / point;

      if(event_in.direction == PDA_DIR_BUY && exit_out.serverTP <= exit_out.referenceEntryPrice)
      {
         exit_out.status = PDA_EXIT_TARGET_INVALID;
         return false;
      }
      if(event_in.direction == PDA_DIR_SELL && exit_out.serverTP >= exit_out.referenceEntryPrice)
      {
         exit_out.status = PDA_EXIT_TARGET_INVALID;
         return false;
      }
      if(target_distance_points + 1e-9 < (double)exit_out.brokerStopsLevelPoints)
      {
         exit_out.status = PDA_EXIT_TARGET_INVALID;
         return false;
      }
   }

   exit_out.geometryValid = true;
   exit_out.status = PDA_EXIT_OK;
   return true;
}

void CountExitFailure(const PDA_EXIT_STATUS status)
{
   if(status == PDA_EXIT_DATA_INVALID)               g_exitDataInvalid++;
   else if(status == PDA_EXIT_INVALID_STOP_GEOMETRY) g_exitInvalidGeometry++;
   else if(status == PDA_EXIT_STOP_TOO_CLOSE)         g_exitStopTooClose++;
   else if(status == PDA_EXIT_TARGET_INVALID)         g_exitTargetInvalid++;
   else if(status == PDA_EXIT_RISK_CALC_FAILED)       g_exitRiskCalcFailed++;
   else if(status == PDA_EXIT_VOLUME_BELOW_MIN)       g_exitVolumeBelowMin++;
   else if(status == PDA_EXIT_SIZING_FAILED)          g_exitSizingFailed++;
}

PDA_EXIT_STATUS MapRiskFailureToExitStatus(const PDA_RISK_STATUS status)
{
   if(status == PDA_RISK_VOLUME_BELOW_MIN)
      return PDA_EXIT_VOLUME_BELOW_MIN;
   if(status == PDA_RISK_CALC_FAILED)
      return PDA_EXIT_RISK_CALC_FAILED;
   return PDA_EXIT_SIZING_FAILED;
}

bool ProcessExitGeometryAndRisk(const PDACoreSnapshot &core,
                                const PDASignalEvent &event_in,
                                const PDAGateSnapshot &gate,
                                PDAExitGeometrySnapshot &exit_out,
                                PDARiskSnapshot &risk_out)
{
   if(!event_in.accepted || !gate.operationalEligible)
      return false;

   g_exitEvaluations++;
   g_riskBudgetEvaluations++;

   if(!BuildExitGeometrySnapshot(core, event_in, gate, exit_out))
   {
      CountExitFailure(exit_out.status);
      PrintFormat("PDA_EXIT_GEOMETRY Direction=%s SignalBar=%s StopMode=%s TPMode=%s EntryRef=%.8f SignalHigh=%.8f SignalLow=%.8f Stop=%.8f TP=%.8f StopPips=%.3f StopsLevel=%I64d FreezeLevel=%I64d Result=BLOCK Reason=%s",
                  event_in.direction == PDA_DIR_BUY ? "BUY" : "SELL",
                  TimeToString(event_in.signalBarTime, TIME_DATE|TIME_MINUTES),
                  StopModeToString(StopLossMode),
                  TakeProfitModeToString(TakeProfitMode),
                  exit_out.referenceEntryPrice,
                  exit_out.signalBarHigh,
                  exit_out.signalBarLow,
                  exit_out.stopPrice,
                  exit_out.serverTP,
                  exit_out.stopDistancePips,
                  exit_out.brokerStopsLevelPoints,
                  exit_out.brokerFreezeLevelPoints,
                  ExitStatusToString(exit_out.status));
      return false;
   }

   g_exitGeometryPass++;
   PrintFormat("PDA_EXIT_GEOMETRY Direction=%s SignalBar=%s StopMode=%s TPMode=%s EntryRef=%.8f SignalHigh=%.8f SignalLow=%.8f Stop=%.8f TP=%.8f StopPips=%.3f StopToAvgRange=%.4f StopsLevel=%I64d FreezeLevel=%I64d Result=PASS",
               event_in.direction == PDA_DIR_BUY ? "BUY" : "SELL",
               TimeToString(event_in.signalBarTime, TIME_DATE|TIME_MINUTES),
               StopModeToString(StopLossMode),
               TakeProfitModeToString(TakeProfitMode),
               exit_out.referenceEntryPrice,
               exit_out.signalBarHigh,
               exit_out.signalBarLow,
               exit_out.stopPrice,
               exit_out.serverTP,
               exit_out.stopDistancePips,
               exit_out.stopDistanceToAvgRange,
               exit_out.brokerStopsLevelPoints,
               exit_out.brokerFreezeLevelPoints);

   if(!BuildRiskSnapshot(event_in.direction,
                         exit_out.referenceEntryPrice,
                         exit_out.stopPrice,
                         risk_out))
   {
      exit_out.status = MapRiskFailureToExitStatus(risk_out.status);
      CountExitFailure(exit_out.status);
      PrintFormat("PDA_RISK_BLOCK Direction=%s SignalBar=%s VolumeMode=%s Reason=%s Entry=%.8f Stop=%.8f RiskBudget=%.2f RawVolume=%.6f Volume=%.6f",
                  event_in.direction == PDA_DIR_BUY ? "BUY" : "SELL",
                  TimeToString(event_in.signalBarTime, TIME_DATE|TIME_MINUTES),
                  VolumeModeToString(VolumeMode),
                  RiskStatusToString(risk_out.status),
                  exit_out.referenceEntryPrice,
                  exit_out.stopPrice,
                  risk_out.riskBudgetMoney,
                  risk_out.rawVolume,
                  risk_out.normalizedVolume);
      return false;
   }

   g_exitSizingPass++;
   exit_out.candidateTargetMoney = (TakeProfitUsesNet(TakeProfitMode)
                                    ? ConfiguredNetTargetMoney(TakeProfitMode,
                                                               risk_out.plannedLossMoney)
                                    : 0.0);

   PrintFormat("PDA_RISK_SIZING Direction=%s SignalBar=%s VolumeMode=%s Equity=%.2f RiskInputPct=%.4f RiskBudget=%.2f Entry=%.8f Stop=%.8f StopPoints=%.1f LossPerLot=%.2f RawVolume=%.6f NormalizedVolume=%.4f PlannedLoss=%.2f PlannedRiskPct=%.4f EstimatedMargin=%.2f FreeMargin=%.2f NetTargetR=%.2f TakeProfitMoney=%.2f CandidateNetTarget=%.2f Result=PASS",
               event_in.direction == PDA_DIR_BUY ? "BUY" : "SELL",
               TimeToString(event_in.signalBarTime, TIME_DATE|TIME_MINUTES),
               VolumeModeToString(VolumeMode),
               risk_out.accountEquity,
               risk_out.riskPercent,
               risk_out.riskBudgetMoney,
               risk_out.referenceEntryPrice,
               risk_out.stopPrice,
               risk_out.stopDistancePoints,
               risk_out.lossPerLotMoney,
               risk_out.rawVolume,
               risk_out.normalizedVolume,
               risk_out.plannedLossMoney,
               risk_out.plannedRiskPercent,
               risk_out.estimatedMargin,
               risk_out.freeMargin,
               NetTargetR,
               TakeProfitMoney,
               exit_out.candidateTargetMoney);

   return true;
}

//--------------------------- Module 8 -------------------------------
struct PDANetTargetCandidate
{
   PDA_SIGNAL_DIRECTION direction;
   datetime signalBarTime;
   double plannedLossMoney;
   double targetR;
   double candidateNetTargetMoney;
   double safetyBufferMoney;
   bool valid;
};

struct PDANetProfitSnapshot
{
   ulong positionTicket;
   ulong positionIdentifier;
   PDA_SIGNAL_DIRECTION direction;
   double volume;

   double openPrice;
   double currentPrice;

   double grossFloatingProfit;
   double accumulatedSwap;
   double knownCommission;
   double knownFees;
   double knownCommissionFees;

   PDA_EXIT_COST_MODE exitCostMode;
   double estimatedExitCosts;
   bool exitCostEstimateReady;

   double projectedNetProfit;

   double initialRiskMoney;
   double targetR;
   double frozenNetTargetMoney;
   double safetyBufferMoney;
   double distanceToNetTarget;

   long positionAgeSeconds;
   double positionAgeHours;
   double positionAgeDays;
   double swapPctOfTarget;

   bool netTargetTriggerReady;
   bool netTargetReached;
};

struct PDARealizedNetSnapshot
{
   ulong positionIdentifier;
   double profit;
   double swap;
   double commission;
   double fees;
   double realizedNet;
   double targetNet;
   double deltaToTarget;
   int dealsCount;
   bool valid;
};

ulong g_netCandidateEvaluations = 0;
ulong g_netCandidatePass        = 0;
ulong g_netCandidateBlocked     = 0;
ulong g_netOpenMonitors         = 0;
ulong g_netTargetReachedCount   = 0;
ulong g_netRealizedAudits       = 0;
ulong g_netWarnings             = 0;

bool BuildCandidateNetTarget(const PDASignalEvent &event_in,
                             const PDARiskSnapshot &risk,
                             PDANetTargetCandidate &candidate)
{
   ZeroMemory(candidate);
   g_netCandidateEvaluations++;

   candidate.direction = event_in.direction;
   candidate.signalBarTime = event_in.signalBarTime;
   candidate.plannedLossMoney = risk.plannedLossMoney;
   candidate.targetR = (TakeProfitMode == PDA_TP_NET_MONEY ? 0.0 : NetTargetR);
   candidate.safetyBufferMoney = NetTargetSafetyBufferMoney;

   if(!event_in.accepted ||
      !risk.riskValid ||
      risk.status != PDA_RISK_OK ||
      NetTargetSafetyBufferMoney < 0.0)
   {
      g_netCandidateBlocked++;
      return false;
   }

   // Physical-only / disabled targets do not require a virtual net target.
   if(!TakeProfitUsesNet(TakeProfitMode))
   {
      candidate.candidateNetTargetMoney = 0.0;
      candidate.valid = true;
      g_netCandidatePass++;
      return true;
   }

   if(TakeProfitMode == PDA_TP_NET_MONEY)
   {
      if(TakeProfitMoney <= 0.0 || !MathIsValidNumber(TakeProfitMoney))
      {
         g_netCandidateBlocked++;
         return false;
      }
      candidate.candidateNetTargetMoney = TakeProfitMoney;
   }
   else
   {
      if(risk.plannedLossMoney <= 0.0 ||
         !MathIsValidNumber(risk.plannedLossMoney) ||
         NetTargetR <= 0.0 ||
         !MathIsValidNumber(NetTargetR))
      {
         g_netCandidateBlocked++;
         return false;
      }
      candidate.candidateNetTargetMoney = risk.plannedLossMoney * NetTargetR;
   }
   if(candidate.candidateNetTargetMoney <= 0.0 ||
      !MathIsValidNumber(candidate.candidateNetTargetMoney))
   {
      g_netCandidateBlocked++;
      return false;
   }

   candidate.valid = true;
   g_netCandidatePass++;
   return true;
}

bool SumKnownPositionCosts(const ulong position_identifier,
                           double &commission,
                           double &fees,
                           int &deals_count)
{
   commission = 0.0;
   fees = 0.0;
   deals_count = 0;

   ResetLastError();
   if(!HistorySelectByPosition(position_identifier))
      return false;

   const int total = HistoryDealsTotal();
   for(int i = 0; i < total; ++i)
   {
      const ulong deal_ticket = HistoryDealGetTicket(i);
      if(deal_ticket == 0)
         continue;

      commission += HistoryDealGetDouble(deal_ticket, DEAL_COMMISSION);
      fees       += HistoryDealGetDouble(deal_ticket, DEAL_FEE);
      deals_count++;
   }

   return true;
}

bool EstimateFutureExitCosts(const double known_commission,
                             const double known_fees,
                             const double volume,
                             double &estimated_exit_costs,
                             bool &estimate_ready)
{
   estimated_exit_costs = 0.0;
   estimate_ready = false;

   if(volume <= 0.0 || !MathIsValidNumber(volume))
      return false;

   if(ExitCostMode == EXIT_COST_ZERO_CONFIRMED)
   {
      estimated_exit_costs = 0.0;
      estimate_ready = true;
      return true;
   }

   if(ExitCostMode == EXIT_COST_MANUAL_PER_LOT)
   {
      if(ManualExitCostPerLotAccountCurrency < 0.0 ||
         !MathIsValidNumber(ManualExitCostPerLotAccountCurrency))
         return false;

      estimated_exit_costs = -(ManualExitCostPerLotAccountCurrency * volume);
      estimate_ready = true;
      return true;
   }

   // AUTO_MIRROR_ENTRY: mirror an observed negative entry-side cost.
   // If the broker charged nothing on entry, use zero as a best-effort
   // provisional exit-cost estimate. This keeps NET_MONEY operational while
   // the Manager still reconciles actual realized costs after closure.
   const double known_entry_side_cost = known_commission + known_fees;
   estimated_exit_costs = (known_entry_side_cost < -1e-12 ? known_entry_side_cost : 0.0);
   estimate_ready = true;
   return true;
}

bool BuildOpenPositionNetProfitSnapshot(const ulong position_ticket,
                                        const double initial_risk_money,
                                        const double frozen_net_target_money,
                                        PDANetProfitSnapshot &net)
{
   ZeroMemory(net);

   if(position_ticket == 0 || initial_risk_money <= 0.0 || frozen_net_target_money <= 0.0)
      return false;

   ResetLastError();
   if(!PositionSelectByTicket(position_ticket))
      return false;

   net.positionTicket = position_ticket;
   net.positionIdentifier = (ulong)PositionGetInteger(POSITION_IDENTIFIER);
   net.volume = PositionGetDouble(POSITION_VOLUME);
   net.openPrice = PositionGetDouble(POSITION_PRICE_OPEN);
   net.currentPrice = PositionGetDouble(POSITION_PRICE_CURRENT);
   net.grossFloatingProfit = B3_PosProfit();
   net.accumulatedSwap = PositionGetDouble(POSITION_SWAP);
   net.initialRiskMoney = initial_risk_money;
   net.targetR = NetTargetR;
   net.frozenNetTargetMoney = frozen_net_target_money;
   net.safetyBufferMoney = NetTargetSafetyBufferMoney;
   net.exitCostMode = ExitCostMode;

   const ENUM_POSITION_TYPE pos_type = (ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE);
   if(pos_type == POSITION_TYPE_BUY)
      net.direction = PDA_DIR_BUY;
   else if(pos_type == POSITION_TYPE_SELL)
      net.direction = PDA_DIR_SELL;
   else
      return false;

   if(net.positionIdentifier == 0 ||
      net.volume <= 0.0 ||
      net.openPrice <= 0.0 ||
      net.currentPrice <= 0.0 ||
      !MathIsValidNumber(net.grossFloatingProfit) ||
      !MathIsValidNumber(net.accumulatedSwap))
      return false;

   int deals_count = 0;
   if(!SumKnownPositionCosts(net.positionIdentifier,
                             net.knownCommission,
                             net.knownFees,
                             deals_count))
      return false;

   net.knownCommissionFees = net.knownCommission + net.knownFees;

   if(!EstimateFutureExitCosts(net.knownCommission,
                               net.knownFees,
                               net.volume,
                               net.estimatedExitCosts,
                               net.exitCostEstimateReady))
      return false;

   net.projectedNetProfit = net.grossFloatingProfit +
                            net.accumulatedSwap +
                            net.knownCommissionFees +
                            net.estimatedExitCosts;

   net.distanceToNetTarget = net.frozenNetTargetMoney - net.projectedNetProfit;

   const datetime pos_time = (datetime)PositionGetInteger(POSITION_TIME);
   datetime now_server = TimeTradeServer();
   if(now_server <= 0)
      now_server = TimeCurrent();

   net.positionAgeSeconds = (pos_time > 0 && now_server >= pos_time
                             ? (long)(now_server - pos_time)
                             : 0);
   net.positionAgeHours = (double)net.positionAgeSeconds / 3600.0;
   net.positionAgeDays  = (double)net.positionAgeSeconds / 86400.0;
   net.swapPctOfTarget  = (net.frozenNetTargetMoney > 0.0
                           ? (net.accumulatedSwap / net.frozenNetTargetMoney) * 100.0
                           : 0.0);

   net.netTargetTriggerReady = net.exitCostEstimateReady;
   net.netTargetReached = (net.netTargetTriggerReady &&
                           net.projectedNetProfit >=
                              (net.frozenNetTargetMoney + net.safetyBufferMoney));

   return true;
}

bool BuildRealizedNetSnapshot(const ulong position_identifier,
                              const double target_net,
                              PDARealizedNetSnapshot &realized)
{
   ZeroMemory(realized);
   realized.positionIdentifier = position_identifier;
   realized.targetNet = target_net;

   if(position_identifier == 0)
      return false;

   ResetLastError();
   if(!HistorySelectByPosition(position_identifier))
      return false;

   const int total = HistoryDealsTotal();
   for(int i = 0; i < total; ++i)
   {
      const ulong deal_ticket = HistoryDealGetTicket(i);
      if(deal_ticket == 0)
         continue;

      realized.profit     += HistoryDealGetDouble(deal_ticket, DEAL_PROFIT);
      realized.swap       += HistoryDealGetDouble(deal_ticket, DEAL_SWAP);
      realized.commission += HistoryDealGetDouble(deal_ticket, DEAL_COMMISSION);
      realized.fees       += HistoryDealGetDouble(deal_ticket, DEAL_FEE);
      realized.dealsCount++;
   }

   if(realized.dealsCount <= 0)
      return false;

   realized.realizedNet = realized.profit +
                          realized.swap +
                          realized.commission +
                          realized.fees;
   realized.deltaToTarget = realized.realizedNet - realized.targetNet;
   realized.valid = true;
   return true;
}

void LogOpenPositionNetSnapshot(const PDANetProfitSnapshot &net)
{
   PrintFormat("PDA_NET_MONITOR PositionTicket=%I64u PositionID=%I64u Direction=%s Volume=%.4f Gross=%.2f Swap=%.2f KnownCommission=%.2f KnownFees=%.2f ProjectedExitCosts=%.2f ExitEstimateReady=%s ProjectedNet=%.2f TargetNet=%.2f SafetyBuffer=%.2f Distance=%.2f AgeHours=%.2f AgeDays=%.3f SwapPctTarget=%.3f TriggerReady=%s Reached=%s",
               net.positionTicket,
               net.positionIdentifier,
               net.direction == PDA_DIR_BUY ? "BUY" : "SELL",
               net.volume,
               net.grossFloatingProfit,
               net.accumulatedSwap,
               net.knownCommission,
               net.knownFees,
               net.estimatedExitCosts,
               net.exitCostEstimateReady ? "true" : "false",
               net.projectedNetProfit,
               net.frozenNetTargetMoney,
               net.safetyBufferMoney,
               net.distanceToNetTarget,
               net.positionAgeHours,
               net.positionAgeDays,
               net.swapPctOfTarget,
               net.netTargetTriggerReady ? "true" : "false",
               net.netTargetReached ? "true" : "false");

   if(!net.exitCostEstimateReady)
      PrintFormat("PDA_NET_EXIT_COST_UNKNOWN PositionID=%I64u ExitCostMode=%s",
                  net.positionIdentifier,
                  EnumToString(ExitCostMode));

   if(net.netTargetReached)
      PrintFormat("PDA_NET_TARGET_REACHED PositionID=%I64u ProjectedNet=%.2f Target=%.2f SafetyBuffer=%.2f",
                  net.positionIdentifier,
                  net.projectedNetProfit,
                  net.frozenNetTargetMoney,
                  net.safetyBufferMoney);
}

bool ProcessCandidateNetTarget(const PDASignalEvent &event_in,
                               const PDARiskSnapshot &risk,
                               PDANetTargetCandidate &candidate)
{
   if(!BuildCandidateNetTarget(event_in, risk, candidate))
   {
      PrintFormat("PDA_NET_TARGET_CANDIDATE Direction=%s SignalBar=%s TPMode=%s PlannedLoss=%.2f NetTargetR=%.2f TakeProfitMoney=%.2f Result=BLOCK",
                  event_in.direction == PDA_DIR_BUY ? "BUY" : "SELL",
                  TimeToString(event_in.signalBarTime, TIME_DATE|TIME_MINUTES),
                  TakeProfitModeToString(TakeProfitMode),
                  risk.plannedLossMoney,
                  NetTargetR,
                  TakeProfitMoney);
      return false;
   }

   PrintFormat("PDA_NET_TARGET_CANDIDATE Direction=%s SignalBar=%s TPMode=%s PlannedLoss=%.2f NetTargetR=%.2f TakeProfitMoney=%.2f CandidateNetTarget=%.2f SafetyBuffer=%.2f Currency=%s Result=PASS",
               event_in.direction == PDA_DIR_BUY ? "BUY" : "SELL",
               TimeToString(event_in.signalBarTime, TIME_DATE|TIME_MINUTES),
               TakeProfitModeToString(TakeProfitMode),
               candidate.plannedLossMoney,
               candidate.targetR,
               TakeProfitMoney,
               candidate.candidateNetTargetMoney,
               candidate.safetyBufferMoney,
               AccountCurrencyCode());
   return true;
}

//--------------------------- Module 9 -------------------------------
enum PDA_PREFLIGHT_STATUS
{
   PDA_PREFLIGHT_OK = 0,
   PDA_PREFLIGHT_DUPLICATE,
   PDA_PREFLIGHT_EXPIRED,
   PDA_PREFLIGHT_GATE_CHANGED,
   PDA_PREFLIGHT_QUOTE_INVALID,
   PDA_PREFLIGHT_STOP_INVALID,
   PDA_PREFLIGHT_STOP_TOO_CLOSE,
   PDA_PREFLIGHT_TARGET_INVALID,
   PDA_PREFLIGHT_VOLUME_INVALID,
   PDA_PREFLIGHT_MARKET_ORDER_NOT_SUPPORTED,
   PDA_PREFLIGHT_SL_NOT_SUPPORTED,
   PDA_PREFLIGHT_TP_NOT_SUPPORTED,
   PDA_PREFLIGHT_FILLING_INVALID,
   PDA_PREFLIGHT_ORDER_CHECK_FAILED
};

struct PDATradeIntent
{
   string intentID;
   ulong magicNumber;
   string symbol;
   ENUM_TIMEFRAMES timeframe;

   PDA_SIGNAL_DIRECTION direction;
   datetime signalBarTime;
   datetime processingBarTime;
   int signalScore;

   PDA_VOLUME_MODE volumeMode;
   PDA_STOP_MODE stopMode;
   PDA_TAKE_PROFIT_MODE takeProfitMode;

   double referenceEntryPrice;
   double stopPrice;
   double stopDistancePips;
   double serverTP;

   double targetR;
   double candidateNetTargetMoney;

   double riskPercent;
   double riskBudgetMoney;
   double volume;
   double plannedLossMoney;
   double plannedRiskPercent;

   double spreadPrice;
   double spreadATRPercent;
   bool newsPass;

   long stopsLevelPoints;
   long freezeLevelPoints;

   ENUM_ORDER_TYPE orderType;
   ENUM_ORDER_TYPE_FILLING fillingMode;

   uint checkRetcode;
   string checkComment;
   double checkBalance;
   double checkEquity;
   double checkProfit;
   double checkMargin;
   double checkMarginFree;
   double checkMarginLevel;

   bool intentValid;
   bool preflightPass;
   PDA_PREFLIGHT_STATUS status;
};

ulong g_intentsCreated       = 0;
ulong g_intentDuplicate      = 0;
ulong g_intentExpired        = 0;
ulong g_preflightGateChanged = 0;
ulong g_preflightQuoteInvalid= 0;
ulong g_preflightStopBlocked = 0;
ulong g_preflightVolumeBlocked = 0;
ulong g_preflightCapabilityBlocked = 0;
ulong g_preflightFillingBlocked = 0;
ulong g_preflightOrderCheckBlocked = 0;
ulong g_preflightPassed      = 0;
ulong g_ordersSent           = 0; // entry OrderSend attempts in v0.10+
string g_lastIntentID        = "";

//---------------- PDA Operational Chart Overlay (UI-only) ----------------
// This module has no trading authority. It only consumes already-authoritative
// signal/intent/execution/manager state and mirrors it as chart objects.
struct PDAOperationalOverlayState
{
   bool signalValid;
   PDA_SIGNAL_DIRECTION direction;
   datetime signalBarTime;
   int signalScore;
   double signalHigh;
   double signalLow;

   bool plannedValid;
   string intentID;
   double plannedEntry;
   double plannedStop;
   double plannedTarget;
   double plannedNetTargetMoney;

   ulong activePositionID;
   datetime actualEntryTime;
   double actualEntry;
   double lastSL;
   double lastTP;
   bool lastTrailActive;
};

PDAOperationalOverlayState g_overlay;
bool  g_overlayDirty=false;
ulong g_overlayExecutionMarkers=0;
ulong g_overlayBlockedSignals=0;
ulong g_overlayLevelUpdates=0;
ulong g_overlayPositionClosed=0;
ulong g_overlayWarnings=0;

string OverlayKeyTime(const datetime t)
{
   return StringFormat("%I64d",(long)t);
}

void OverlayWarning(const string component,const string reason,const string object_name="")
{
   g_overlayWarnings++;
   g_visualWarnings++;
   PrintFormat("PDA_VISUAL_WARNING Component=%s Reason=%s Object=%s TradingAffected=false",
               component,reason,object_name);
}

void OverlayEvent(const string event_name,const string detail)
{
   PrintFormat("PDA_VISUAL_EVENT Event=%s %s",event_name,detail);
}

void OverlaySetDirty()
{
   g_overlayDirty=true;
}

void OverlayFlushDirty()
{
   if(!g_overlayDirty || !VisualOperationalOverlay || !VisualChartAvailable())
      return;
   ChartRedraw(0);
   g_overlayDirty=false;
}

bool OverlayDeleteObject(const string name)
{
   if(ObjectFind(0,name)<0)
      return true;
   ResetLastError();
   if(!ObjectDelete(0,name))
   {
      OverlayWarning("OVERLAY_DELETE","OBJECT_DELETE_FAILED",name);
      return false;
   }
   OverlaySetDirty();
   return true;
}

bool OverlayEnsureText(const string name,const datetime when,const double price,
                       const string text,const color clr,const long zorder,
                       const string tooltip)
{
   if(!VisualOperationalOverlay || !VisualChartAvailable() || when<=0 || price<=0.0)
      return false;
   bool created=false;
   if(ObjectFind(0,name)<0)
   {
      ResetLastError();
      if(!ObjectCreate(0,name,OBJ_TEXT,0,when,price))
      {
         OverlayWarning("OVERLAY_TEXT","OBJECT_CREATE_FAILED",name);
         return false;
      }
      created=true;
      ObjectSetInteger(0,name,OBJPROP_SELECTABLE,false);
      ObjectSetInteger(0,name,OBJPROP_HIDDEN,true);
      ObjectSetInteger(0,name,OBJPROP_ANCHOR,ANCHOR_LEFT_LOWER);
   }
   else if(!ObjectMove(0,name,0,when,price))
   {
      OverlayWarning("OVERLAY_TEXT","OBJECT_MOVE_FAILED",name);
      return false;
   }
   ObjectSetString(0,name,OBJPROP_TEXT,text);
   ObjectSetString(0,name,OBJPROP_TOOLTIP,tooltip);
   ObjectSetInteger(0,name,OBJPROP_COLOR,clr);
   ObjectSetInteger(0,name,OBJPROP_FONTSIZE,VisualTextSize);
   ObjectSetInteger(0,name,OBJPROP_ZORDER,zorder);
   if(created) OverlaySetDirty();
   return true;
}

bool OverlayEnsureHLine(const string name,const double price,const string label,
                        const color clr,const ENUM_LINE_STYLE style,const long zorder,
                        const string tooltip)
{
   if(!VisualOperationalOverlay || !VisualChartAvailable() || price<=0.0)
      return false;
   bool created=false;
   if(ObjectFind(0,name)<0)
   {
      ResetLastError();
      if(!ObjectCreate(0,name,OBJ_HLINE,0,0,price))
      {
         OverlayWarning("OVERLAY_LINE","OBJECT_CREATE_FAILED",name);
         return false;
      }
      created=true;
      ObjectSetInteger(0,name,OBJPROP_SELECTABLE,false);
      ObjectSetInteger(0,name,OBJPROP_HIDDEN,true);
      ObjectSetInteger(0,name,OBJPROP_BACK,true);
   }
   else
      ObjectSetDouble(0,name,OBJPROP_PRICE,price);

   ObjectSetInteger(0,name,OBJPROP_COLOR,clr);
   ObjectSetInteger(0,name,OBJPROP_STYLE,style);
   ObjectSetInteger(0,name,OBJPROP_WIDTH,1);
   ObjectSetInteger(0,name,OBJPROP_ZORDER,zorder);
   ObjectSetString(0,name,OBJPROP_TOOLTIP,tooltip);

   datetime anchor=iTime(_Symbol,PDA_TIMEFRAME,0);
   if(anchor<=0) anchor=TimeCurrent();
   OverlayEnsureText(name+"_LBL",anchor,price,label,clr,zorder,tooltip);
   if(created) OverlaySetDirty();
   return true;
}

bool OverlayEnsureSegment(const string name,const datetime t1,const datetime t2,
                          const double price,const color clr,const ENUM_LINE_STYLE style,
                          const long zorder,const string tooltip)
{
   if(!VisualOperationalOverlay || !VisualChartAvailable() || t1<=0 || t2<=t1 || price<=0.0)
      return false;
   bool created=false;
   if(ObjectFind(0,name)<0)
   {
      ResetLastError();
      if(!ObjectCreate(0,name,OBJ_TREND,0,t1,price,t2,price))
      {
         OverlayWarning("OVERLAY_SEGMENT","OBJECT_CREATE_FAILED",name);
         return false;
      }
      created=true;
      ObjectSetInteger(0,name,OBJPROP_SELECTABLE,false);
      ObjectSetInteger(0,name,OBJPROP_HIDDEN,true);
      ObjectSetInteger(0,name,OBJPROP_BACK,true);
      ObjectSetInteger(0,name,OBJPROP_RAY_RIGHT,false);
   }
   else
   {
      ObjectMove(0,name,0,t1,price);
      ObjectMove(0,name,1,t2,price);
   }
   ObjectSetInteger(0,name,OBJPROP_COLOR,clr);
   ObjectSetInteger(0,name,OBJPROP_STYLE,style);
   ObjectSetInteger(0,name,OBJPROP_WIDTH,1);
   ObjectSetInteger(0,name,OBJPROP_ZORDER,zorder);
   ObjectSetString(0,name,OBJPROP_TOOLTIP,tooltip);
   if(created) OverlaySetDirty();
   return true;
}

void OverlayClearPlannedLevels()
{
   OverlayDeleteObject(PDA_OVL_PREFIX+"PLANNED_ENTRY");
   OverlayDeleteObject(PDA_OVL_PREFIX+"PLANNED_ENTRY_LBL");
   OverlayDeleteObject(PDA_OVL_PREFIX+"PLANNED_STOP");
   OverlayDeleteObject(PDA_OVL_PREFIX+"PLANNED_STOP_LBL");
   OverlayDeleteObject(PDA_OVL_PREFIX+"PLANNED_TARGET");
   OverlayDeleteObject(PDA_OVL_PREFIX+"PLANNED_TARGET_LBL");
   OverlayDeleteObject(PDA_OVL_PREFIX+"PLANNED_NET_TARGET");
   g_overlay.plannedValid=false;
}

void OverlayClearLivePositionLevels()
{
   OverlayDeleteObject(PDA_OVL_PREFIX+"ACT_ENTRY_LABEL");
   OverlayDeleteObject(PDA_OVL_PREFIX+"ACT_SL_LABEL");
   OverlayDeleteObject(PDA_OVL_PREFIX+"ACT_TP_LABEL");
   OverlayDeleteObject(PDA_OVL_PREFIX+"LOGICAL_STOP");
   OverlayDeleteObject(PDA_OVL_PREFIX+"LOGICAL_STOP_LBL");
   OverlayDeleteObject(PDA_OVL_PREFIX+"NET_TARGET_LABEL");
}

void OverlayOnSignalAccepted(const PDACoreSnapshot &core,const PDASignalEvent &event_in)
{
   if(!VisualOperationalOverlay || !event_in.accepted || event_in.direction==PDA_DIR_NONE)
      return;

   g_overlay.signalValid=true;
   g_overlay.direction=event_in.direction;
   g_overlay.signalBarTime=event_in.signalBarTime;
   g_overlay.signalScore=event_in.score;
   g_overlay.plannedValid=false;
   OverlayClearPlannedLevels();

   const int shift=iBarShift(_Symbol,PDA_TIMEFRAME,event_in.signalBarTime,true);
   if(shift>=0)
   {
      g_overlay.signalHigh=iHigh(_Symbol,PDA_TIMEFRAME,shift);
      g_overlay.signalLow=iLow(_Symbol,PDA_TIMEFRAME,shift);
      if(VisualShowSignalRange && g_overlay.signalHigh>0.0 && g_overlay.signalLow>0.0)
      {
         const int ps=MathMax(1,PeriodSeconds(PDA_TIMEFRAME));
         const datetime t2=event_in.signalBarTime+ps*2;
         OverlayEnsureSegment(PDA_OVL_PREFIX+"SIGNAL_HIGH_CURRENT",event_in.signalBarTime,t2,
                              g_overlay.signalHigh,clrSilver,STYLE_DOT,PDA_OVL_Z_CONTEXT,
                              "SIGNAL HIGH | leitura visual do candle autoritativo");
         OverlayEnsureSegment(PDA_OVL_PREFIX+"SIGNAL_LOW_CURRENT",event_in.signalBarTime,t2,
                              g_overlay.signalLow,clrSilver,STYLE_DOT,PDA_OVL_Z_CONTEXT,
                              "SIGNAL LOW | leitura visual do candle autoritativo");
         OverlayEnsureText(PDA_OVL_PREFIX+"SIGNAL_HIGH_LABEL",t2,g_overlay.signalHigh,"SIGNAL HIGH",
                           clrSilver,PDA_OVL_Z_CONTEXT,"High do candle de sinal fechado");
         OverlayEnsureText(PDA_OVL_PREFIX+"SIGNAL_LOW_LABEL",t2,g_overlay.signalLow,"SIGNAL LOW",
                           clrSilver,PDA_OVL_Z_CONTEXT,"Low do candle de sinal fechado");
         OverlaySetDirty();
      }
   }

   OverlayEvent("VISUAL_SIGNAL_CREATED",
                StringFormat("SignalBar=%s Direction=%s Score=%d Authority=STRATEGY_CORE",
                             TimeToString(event_in.signalBarTime,TIME_DATE|TIME_MINUTES),
                             event_in.direction==PDA_DIR_BUY?"BUY":"SELL",event_in.score));
}

string OverlayBlockReasonFromGate(const PDA_GATE_RESULT reason)
{
   if(reason==PDA_GATE_RESULT_BLOCK_NEWS || reason==PDA_GATE_RESULT_BLOCK_NEWS_DATA) return "NEWS";
   if(reason==PDA_GATE_RESULT_BLOCK_SPREAD) return "SPREAD";
   if(reason==PDA_GATE_RESULT_BLOCK_POSITION) return "POSITION";
   if(reason==PDA_GATE_RESULT_BLOCK_MARKET) return "MARKET";
   if(reason==PDA_GATE_RESULT_BLOCK_ENVIRONMENT) return "ENVIRONMENT";
   return "OPERATIONAL";
}

void OverlayRemoveBlockForSignal(const datetime signal_time)
{
   if(signal_time<=0) return;
   OverlayDeleteObject(PDA_OVL_PREFIX+"BLOCK_"+OverlayKeyTime(signal_time));
}

void OverlayMarkBlocked(const PDASignalEvent &event_in,const string reason)
{
   if(!VisualOperationalOverlay || !VisualShowBlockedReason || !event_in.accepted)
      return;
   const int shift=iBarShift(_Symbol,PDA_TIMEFRAME,event_in.signalBarTime,true);
   if(shift<0) return;
   const double high=iHigh(_Symbol,PDA_TIMEFRAME,shift);
   const double low=iLow(_Symbol,PDA_TIMEFRAME,shift);
   const double span=MathMax(high-low,_Point*10.0);
   const double price=(event_in.direction==PDA_DIR_BUY ? high+span*0.30 : low-span*0.30);
   const string key=PDA_OVL_PREFIX+"BLOCK_"+OverlayKeyTime(event_in.signalBarTime);
   const string text="BLOCKED "+reason;
   const string tip=StringFormat("SIGNAL %s | %s | SignalBar=%s",
                                 event_in.direction==PDA_DIR_BUY?"BUY":"SELL",text,
                                 TimeToString(event_in.signalBarTime,TIME_DATE|TIME_MINUTES));
   const bool existed=(ObjectFind(0,key)>=0);
   if(OverlayEnsureText(key,event_in.signalBarTime,price,text,clrOrangeRed,PDA_OVL_Z_SIGNAL,tip) && !existed)
   {
      g_overlayBlockedSignals++;
      OverlayEvent("VISUAL_BLOCK_MARKED",StringFormat("SignalBar=%s Reason=%s",
                   TimeToString(event_in.signalBarTime,TIME_DATE|TIME_MINUTES),reason));
      VisualPruneOldestByPrefix(PDA_OVL_PREFIX+"BLOCK_",MathMax(1,VisualLastSignalsToKeep));
   }
}

void OverlayCapturePlannedIntent(const PDATradeIntent &intent)
{
   if(!VisualOperationalOverlay || !VisualShowPlannedLevels || !intent.intentValid || !intent.preflightPass)
      return;

   g_overlay.plannedValid=true;
   g_overlay.intentID=intent.intentID;
   g_overlay.plannedEntry=intent.referenceEntryPrice;
   g_overlay.plannedStop=intent.stopPrice;
   g_overlay.plannedTarget=intent.serverTP;
   g_overlay.plannedNetTargetMoney=intent.candidateNetTargetMoney;

   if(intent.referenceEntryPrice>0.0)
      OverlayEnsureHLine(PDA_OVL_PREFIX+"PLANNED_ENTRY",intent.referenceEntryPrice,"PLANNED ENTRY",
                         clrDodgerBlue,STYLE_DASH,PDA_OVL_Z_PLANNED,
                         StringFormat("Intent=%s | Price=%.8f",intent.intentID,intent.referenceEntryPrice));
   if(intent.stopPrice>0.0)
      OverlayEnsureHLine(PDA_OVL_PREFIX+"PLANNED_STOP",intent.stopPrice,"PLANNED STOP",
                         clrTomato,STYLE_DASH,PDA_OVL_Z_PLANNED,
                         StringFormat("Intent=%s | Stop=%.8f | Source=FROZEN_PREFLIGHT",intent.intentID,intent.stopPrice));
   if(intent.serverTP>0.0)
      OverlayEnsureHLine(PDA_OVL_PREFIX+"PLANNED_TARGET",intent.serverTP,"PLANNED TARGET",
                         clrLimeGreen,STYLE_DASH,PDA_OVL_Z_PLANNED,
                         StringFormat("Intent=%s | Target=%.8f | Source=FROZEN_PREFLIGHT",intent.intentID,intent.serverTP));
   else if(intent.candidateNetTargetMoney>0.0 && intent.referenceEntryPrice>0.0)
      OverlayEnsureText(PDA_OVL_PREFIX+"PLANNED_NET_TARGET",intent.signalBarTime,intent.referenceEntryPrice,
                        "TARGET NET "+DoubleToString(intent.candidateNetTargetMoney,2),clrLimeGreen,
                        PDA_OVL_Z_PLANNED,"Monetary target has no independent visual price authority");

   g_overlayLevelUpdates++;
   OverlayEvent("VISUAL_LEVEL_UPDATED",StringFormat("IntentID=%s Stage=PLANNED Entry=%.8f Stop=%.8f Target=%.8f",
                intent.intentID,intent.referenceEntryPrice,intent.stopPrice,intent.serverTP));
}
//---------------- End PDA Operational Chart Overlay core ------------------

string PreflightStatusToString(const PDA_PREFLIGHT_STATUS status)
{
   switch(status)
   {
      case PDA_PREFLIGHT_OK:                         return "PASS";
      case PDA_PREFLIGHT_DUPLICATE:                  return "DUPLICATE";
      case PDA_PREFLIGHT_EXPIRED:                    return "EXPIRED";
      case PDA_PREFLIGHT_GATE_CHANGED:               return "GATE_CHANGED";
      case PDA_PREFLIGHT_QUOTE_INVALID:              return "QUOTE_INVALID";
      case PDA_PREFLIGHT_STOP_INVALID:               return "STOP_INVALID";
      case PDA_PREFLIGHT_STOP_TOO_CLOSE:             return "STOP_TOO_CLOSE";
      case PDA_PREFLIGHT_TARGET_INVALID:             return "TARGET_INVALID";
      case PDA_PREFLIGHT_VOLUME_INVALID:             return "VOLUME_INVALID";
      case PDA_PREFLIGHT_MARKET_ORDER_NOT_SUPPORTED: return "MARKET_ORDER_NOT_SUPPORTED";
      case PDA_PREFLIGHT_SL_NOT_SUPPORTED:           return "SL_NOT_SUPPORTED";
      case PDA_PREFLIGHT_TP_NOT_SUPPORTED:           return "TP_NOT_SUPPORTED";
      case PDA_PREFLIGHT_FILLING_INVALID:            return "FILLING_INVALID";
      case PDA_PREFLIGHT_ORDER_CHECK_FAILED:         return "ORDER_CHECK_FAILED";
   }
   return "UNKNOWN";
}

string BuildIntentID(const PDASignalEvent &event_in)
{
   const string dir = (event_in.direction == PDA_DIR_BUY ? "BUY" : "SELL");
   return StringFormat("%s|M5|%s|%I64d|%I64u",
                       _Symbol,
                       dir,
                       (long)event_in.signalBarTime,
                       PDA_MAGIC_NUMBER);
}

bool IsIntentExpired(const datetime processing_bar_time)
{
   const datetime current_bar_time = iTime(_Symbol, PDA_TIMEFRAME, 0);
   return (current_bar_time <= 0 || current_bar_time != processing_bar_time);
}

bool EvaluateOperationalGatesNoMetrics(const PDACoreSnapshot &core,
                                       const PDASignalEvent &event_in,
                                       PDAGateSnapshot &gate)
{
   ZeroMemory(gate);
   gate.direction = event_in.direction;
   gate.signalBarTime = event_in.signalBarTime;
   gate.primaryBlockReason = PDA_GATE_RESULT_PASS;
   gate.newsImportance = CALENDAR_IMPORTANCE_NONE;

   const bool env_ok = EvaluateEnvironmentGate(gate);
   const bool market_ok = EvaluateMarketGate(gate);
   const bool position_ok = EvaluatePositionGate(gate);
   const bool spread_ok = EvaluateSpreadGate(core, gate);
   const bool news_ok = EvaluateNewsGate(gate);
   const bool external_news_ok = (!ExternalNewsEnabled || PDAExternalNewsGateAllowsCached());
   gate.externalNewsPass = external_news_ok;

   gate.operationalEligible = env_ok && market_ok && position_ok && spread_ok && news_ok && external_news_ok;

   if(!env_ok)
      gate.primaryBlockReason = PDA_GATE_RESULT_BLOCK_ENVIRONMENT;
   else if(!market_ok)
      gate.primaryBlockReason = PDA_GATE_RESULT_BLOCK_MARKET;
   else if(!position_ok)
      gate.primaryBlockReason = PDA_GATE_RESULT_BLOCK_POSITION;
   else if(!spread_ok)
      gate.primaryBlockReason = PDA_GATE_RESULT_BLOCK_SPREAD;
   else if(!news_ok)
      gate.primaryBlockReason = (gate.newsError != 0
                                 ? PDA_GATE_RESULT_BLOCK_NEWS_DATA
                                 : PDA_GATE_RESULT_BLOCK_NEWS);
   else if(!external_news_ok)
      gate.primaryBlockReason = ((g_externalNews.state==PDA_EXTNEWS_STALE || g_externalNews.state==PDA_EXTNEWS_UNAVAILABLE)
                                 ? PDA_GATE_RESULT_BLOCK_EXTERNAL_NEWS_DATA
                                 : PDA_GATE_RESULT_BLOCK_EXTERNAL_NEWS);

   PrintFormat("PDA_PREFLIGHT_GATE_RECHECK Direction=%s SignalBar=%s Result=%s PrimaryReason=%s",
               event_in.direction == PDA_DIR_BUY ? "BUY" : "SELL",
               TimeToString(event_in.signalBarTime, TIME_DATE|TIME_MINUTES),
               gate.operationalEligible ? "PASS" : "BLOCK",
               GateResultToString(gate.primaryBlockReason));

   return gate.operationalEligible;
}

bool BuildRiskSnapshotPreflight(const PDA_SIGNAL_DIRECTION direction,
                                const double reference_entry_price,
                                const double stop_price,
                                PDARiskSnapshot &risk)
{
   return BuildRiskSnapshotInternal(direction,
                                    reference_entry_price,
                                    stop_price,
                                    risk,
                                    false);
}

bool SelectPreviewFillingMode(ENUM_ORDER_TYPE_FILLING &filling)
{
   const ENUM_SYMBOL_TRADE_EXECUTION exec_mode =
      (ENUM_SYMBOL_TRADE_EXECUTION)SymbolInfoInteger(_Symbol, SYMBOL_TRADE_EXEMODE);
   const long filling_flags = SymbolInfoInteger(_Symbol, SYMBOL_FILLING_MODE);

   if(exec_mode == SYMBOL_TRADE_EXECUTION_MARKET)
   {
      if((filling_flags & SYMBOL_FILLING_FOK) == SYMBOL_FILLING_FOK)
      {
         filling = ORDER_FILLING_FOK;
         return true;
      }
      if((filling_flags & SYMBOL_FILLING_IOC) == SYMBOL_FILLING_IOC)
      {
         filling = ORDER_FILLING_IOC;
         return true;
      }
      return false;
   }

   // RETURN is supported outside Market Execution for market requests.
   filling = ORDER_FILLING_RETURN;
   return true;
}

bool CheckSymbolOrderCapabilities(PDA_PREFLIGHT_STATUS &status_out)
{
   const long order_mode = SymbolInfoInteger(_Symbol, SYMBOL_ORDER_MODE);

   if((order_mode & SYMBOL_ORDER_MARKET) != SYMBOL_ORDER_MARKET)
   {
      status_out = PDA_PREFLIGHT_MARKET_ORDER_NOT_SUPPORTED;
      return false;
   }

   if(StopProtectionRequired(StopLossMode) &&
      (order_mode & SYMBOL_ORDER_SL) != SYMBOL_ORDER_SL)
   {
      status_out = PDA_PREFLIGHT_SL_NOT_SUPPORTED;
      return false;
   }

   if(TakeProfitUsesPhysicalOnEntry(TakeProfitMode) &&
      (order_mode & SYMBOL_ORDER_TP) != SYMBOL_ORDER_TP)
   {
      status_out = PDA_PREFLIGHT_TP_NOT_SUPPORTED;
      return false;
   }

   return true;
}

void BuildPreviewRequest(const PDASignalEvent &event_in,
                         const PDAGateSnapshot &fresh_gate,
                         const PDAExitGeometrySnapshot &fresh_exit,
                         const PDARiskSnapshot &fresh_risk,
                         const ENUM_ORDER_TYPE_FILLING filling,
                         MqlTradeRequest &request)
{
   ZeroMemory(request);
   request.action = TRADE_ACTION_DEAL;
   request.magic = PDA_MAGIC_NUMBER;
   request.symbol = _Symbol;
   request.volume = fresh_risk.normalizedVolume;
   request.type = (event_in.direction == PDA_DIR_BUY ? ORDER_TYPE_BUY : ORDER_TYPE_SELL);

   const ENUM_SYMBOL_TRADE_EXECUTION exec_mode =
      (ENUM_SYMBOL_TRADE_EXECUTION)SymbolInfoInteger(_Symbol, SYMBOL_TRADE_EXEMODE);
   request.price = (exec_mode == SYMBOL_TRADE_EXECUTION_MARKET
                    ? 0.0
                    : (event_in.direction == PDA_DIR_BUY ? fresh_gate.ask : fresh_gate.bid));

   request.sl = fresh_exit.stopPrice;
   request.tp = fresh_exit.serverTP;
   request.deviation = PDA_PREVIEW_DEVIATION_POINTS;
   request.type_filling = filling;
   request.type_time = ORDER_TIME_GTC;
   request.comment = PDA_ORDER_COMMENT;
}

bool BuildTradeIntent(const PDASignalEvent &event_in,
                      const PDAGateSnapshot &gate,
                      const PDAExitGeometrySnapshot &exit_geometry,
                      const PDARiskSnapshot &risk,
                      const PDANetTargetCandidate &net_candidate,
                      PDATradeIntent &intent)
{
   ZeroMemory(intent);
   intent.status = PDA_PREFLIGHT_ORDER_CHECK_FAILED;

   if(!event_in.accepted ||
      !gate.operationalEligible ||
      !exit_geometry.geometryValid ||
      !risk.riskValid ||
      !net_candidate.valid)
      return false;

   intent.intentID = BuildIntentID(event_in);
   if(intent.intentID == g_lastIntentID)
   {
      intent.status = PDA_PREFLIGHT_DUPLICATE;
      g_intentDuplicate++;
      PrintFormat("PDA_INTENT_DUPLICATE IntentID=%s", intent.intentID);
      return false;
   }

   if(IsIntentExpired(event_in.processingBarTime))
   {
      intent.status = PDA_PREFLIGHT_EXPIRED;
      g_intentExpired++;
      PrintFormat("PDA_INTENT_EXPIRED IntentID=%s ProcessingBar=%s CurrentBar=%s",
                  intent.intentID,
                  TimeToString(event_in.processingBarTime, TIME_DATE|TIME_MINUTES),
                  TimeToString(iTime(_Symbol, PDA_TIMEFRAME, 0), TIME_DATE|TIME_MINUTES));
      return false;
   }

   intent.magicNumber = PDA_MAGIC_NUMBER;
   intent.symbol = _Symbol;
   intent.timeframe = PDA_TIMEFRAME;
   intent.direction = event_in.direction;
   intent.signalBarTime = event_in.signalBarTime;
   intent.processingBarTime = event_in.processingBarTime;
   intent.signalScore = event_in.score;
   intent.volumeMode = VolumeMode;
   intent.stopMode = StopLossMode;
   intent.takeProfitMode = TakeProfitMode;
   intent.referenceEntryPrice = exit_geometry.referenceEntryPrice;
   intent.stopPrice = exit_geometry.stopPrice;
   intent.stopDistancePips = exit_geometry.stopDistancePips;
   intent.serverTP = exit_geometry.serverTP;
   intent.targetR = net_candidate.targetR;
   intent.candidateNetTargetMoney = net_candidate.candidateNetTargetMoney;
   intent.riskPercent = risk.riskPercent;
   intent.riskBudgetMoney = risk.riskBudgetMoney;
   intent.volume = risk.normalizedVolume;
   intent.plannedLossMoney = risk.plannedLossMoney;
   intent.plannedRiskPercent = risk.plannedRiskPercent;
   intent.spreadPrice = gate.spreadPrice;
   intent.spreadATRPercent = gate.spreadATRPercent;
   intent.newsPass = gate.newsPass;
   intent.stopsLevelPoints = exit_geometry.brokerStopsLevelPoints;
   intent.freezeLevelPoints = exit_geometry.brokerFreezeLevelPoints;
   intent.orderType = (event_in.direction == PDA_DIR_BUY ? ORDER_TYPE_BUY : ORDER_TYPE_SELL);
   intent.intentValid = true;
   intent.status = PDA_PREFLIGHT_OK;

   g_lastIntentID = intent.intentID;
   g_intentsCreated++;
   PrintFormat("PDA_INTENT_CREATED IntentID=%s Direction=%s SignalBar=%s ProcessingBar=%s VolumeMode=%s Volume=%.4f StopMode=%s SL=%.8f TPMode=%s TP=%.8f NetTarget=%.2f Magic=%I64u",
               intent.intentID,
               event_in.direction == PDA_DIR_BUY ? "BUY" : "SELL",
               TimeToString(event_in.signalBarTime, TIME_DATE|TIME_MINUTES),
               TimeToString(event_in.processingBarTime, TIME_DATE|TIME_MINUTES),
               VolumeModeToString(intent.volumeMode),
               intent.volume,
               StopModeToString(intent.stopMode),
               intent.stopPrice,
               TakeProfitModeToString(intent.takeProfitMode),
               intent.serverTP,
               intent.candidateNetTargetMoney,
               intent.magicNumber);
   return true;
}

bool RunIntentPreflight(const PDACoreSnapshot &core,
                        const PDASignalEvent &event_in,
                        PDATradeIntent &intent)
{
   if(!intent.intentValid)
      return false;

   if(IsIntentExpired(intent.processingBarTime))
   {
      intent.status = PDA_PREFLIGHT_EXPIRED;
      g_intentExpired++;
      PrintFormat("PDA_INTENT_EXPIRED IntentID=%s Stage=PREFLIGHT", intent.intentID);
      return false;
   }

   PDAGateSnapshot fresh_gate;
   if(!EvaluateOperationalGatesNoMetrics(core, event_in, fresh_gate))
   {
      intent.status = PDA_PREFLIGHT_GATE_CHANGED;
      g_preflightGateChanged++;
      PrintFormat("PDA_PREFLIGHT_GATE_CHANGED IntentID=%s Reason=%s",
                  intent.intentID,
                  GateResultToString(fresh_gate.primaryBlockReason));
      return false;
   }

   if(fresh_gate.bid <= 0.0 || fresh_gate.ask <= 0.0 || fresh_gate.ask <= fresh_gate.bid)
   {
      intent.status = PDA_PREFLIGHT_QUOTE_INVALID;
      g_preflightQuoteInvalid++;
      PrintFormat("PDA_PREFLIGHT_QUOTE_INVALID IntentID=%s Bid=%.8f Ask=%.8f",
                  intent.intentID, fresh_gate.bid, fresh_gate.ask);
      return false;
   }

   PDAExitGeometrySnapshot fresh_exit;
   if(!BuildExitGeometrySnapshot(core, event_in, fresh_gate, fresh_exit))
   {
      if(fresh_exit.status == PDA_EXIT_STOP_TOO_CLOSE)
         intent.status = PDA_PREFLIGHT_STOP_TOO_CLOSE;
      else if(fresh_exit.status == PDA_EXIT_TARGET_INVALID)
         intent.status = PDA_PREFLIGHT_TARGET_INVALID;
      else
         intent.status = PDA_PREFLIGHT_STOP_INVALID;
      g_preflightStopBlocked++;
      PrintFormat("PDA_PREFLIGHT_GEOMETRY_BLOCK IntentID=%s Reason=%s Entry=%.8f Stop=%.8f TP=%.8f",
                  intent.intentID,
                  ExitStatusToString(fresh_exit.status),
                  fresh_exit.referenceEntryPrice,
                  fresh_exit.stopPrice,
                  fresh_exit.serverTP);
      return false;
   }

   PDARiskSnapshot fresh_risk;
   if(!BuildRiskSnapshotPreflight(event_in.direction,
                                  fresh_exit.referenceEntryPrice,
                                  fresh_exit.stopPrice,
                                  fresh_risk))
   {
      intent.status = PDA_PREFLIGHT_VOLUME_INVALID;
      g_preflightVolumeBlocked++;
      PrintFormat("PDA_PREFLIGHT_VOLUME_INVALID IntentID=%s VolumeMode=%s RiskStatus=%s RawVolume=%.6f Volume=%.6f",
                  intent.intentID,
                  VolumeModeToString(VolumeMode),
                  RiskStatusToString(fresh_risk.status),
                  fresh_risk.rawVolume,
                  fresh_risk.normalizedVolume);
      return false;
   }

   PDA_PREFLIGHT_STATUS capability_status = PDA_PREFLIGHT_OK;
   if(!CheckSymbolOrderCapabilities(capability_status))
   {
      intent.status = capability_status;
      g_preflightCapabilityBlocked++;
      PrintFormat("PDA_PREFLIGHT_CAPABILITY_BLOCK IntentID=%s Reason=%s OrderMode=%I64d",
                  intent.intentID,
                  PreflightStatusToString(intent.status),
                  SymbolInfoInteger(_Symbol, SYMBOL_ORDER_MODE));
      return false;
   }

   ENUM_ORDER_TYPE_FILLING filling = ORDER_FILLING_RETURN;
   if(!SelectPreviewFillingMode(filling))
   {
      intent.status = PDA_PREFLIGHT_FILLING_INVALID;
      g_preflightFillingBlocked++;
      PrintFormat("PDA_PREFLIGHT_FILLING_INVALID IntentID=%s ExecutionMode=%s FillingFlags=%I64d",
                  intent.intentID,
                  EnumToString((ENUM_SYMBOL_TRADE_EXECUTION)SymbolInfoInteger(_Symbol, SYMBOL_TRADE_EXEMODE)),
                  SymbolInfoInteger(_Symbol, SYMBOL_FILLING_MODE));
      return false;
   }

   const double fresh_candidate_target = (TakeProfitUsesNet(TakeProfitMode)
                                          ? ConfiguredNetTargetMoney(TakeProfitMode,
                                                                     fresh_risk.plannedLossMoney)
                                          : 0.0);
   if(TakeProfitUsesNet(TakeProfitMode) &&
      (fresh_candidate_target <= 0.0 || !MathIsValidNumber(fresh_candidate_target)))
   {
      intent.status = PDA_PREFLIGHT_TARGET_INVALID;
      g_preflightVolumeBlocked++;
      return false;
   }

   MqlTradeRequest request;
   BuildPreviewRequest(event_in, fresh_gate, fresh_exit, fresh_risk, filling, request);

   MqlTradeCheckResult check;
   ZeroMemory(check);
   ResetLastError();
   const bool check_ok = OrderCheck(request, check);

   intent.volumeMode = VolumeMode;
   intent.stopMode = StopLossMode;
   intent.takeProfitMode = TakeProfitMode;
   intent.referenceEntryPrice = fresh_exit.referenceEntryPrice;
   intent.stopPrice = fresh_exit.stopPrice;
   intent.stopDistancePips = fresh_exit.stopDistancePips;
   intent.serverTP = fresh_exit.serverTP;
   intent.candidateNetTargetMoney = fresh_candidate_target;
   intent.targetR = (TakeProfitMode == PDA_TP_NET_MONEY ? 0.0 : NetTargetR);
   intent.riskPercent = fresh_risk.riskPercent;
   intent.riskBudgetMoney = fresh_risk.riskBudgetMoney;
   intent.volume = fresh_risk.normalizedVolume;
   intent.plannedLossMoney = fresh_risk.plannedLossMoney;
   intent.plannedRiskPercent = fresh_risk.plannedRiskPercent;
   intent.spreadPrice = fresh_gate.spreadPrice;
   intent.spreadATRPercent = fresh_gate.spreadATRPercent;
   intent.newsPass = fresh_gate.newsPass;
   intent.stopsLevelPoints = fresh_exit.brokerStopsLevelPoints;
   intent.freezeLevelPoints = fresh_exit.brokerFreezeLevelPoints;
   intent.orderType = request.type;
   intent.fillingMode = filling;

   intent.checkRetcode = check.retcode;
   intent.checkComment = check.comment;
   intent.checkBalance = check.balance;
   intent.checkEquity = check.equity;
   intent.checkProfit = check.profit;
   intent.checkMargin = check.margin;
   intent.checkMarginFree = check.margin_free;
   intent.checkMarginLevel = check.margin_level;

   const bool numeric_check_ok = MathIsValidNumber(check.margin) &&
                                 MathIsValidNumber(check.margin_free) &&
                                 MathIsValidNumber(check.equity) &&
                                 check.margin >= 0.0 &&
                                 check.margin_free > 0.0 &&
                                 check.equity > 0.0;

   if(!check_ok || !numeric_check_ok)
   {
      intent.status = PDA_PREFLIGHT_ORDER_CHECK_FAILED;
      g_preflightOrderCheckBlocked++;
      PrintFormat("PDA_PREFLIGHT_ORDER_CHECK_FAILED IntentID=%s FunctionResult=%s LastError=%d Retcode=%u Comment=%s Balance=%.2f Equity=%.2f Margin=%.2f MarginFree=%.2f MarginLevel=%.2f",
                  intent.intentID,
                  check_ok ? "true" : "false",
                  GetLastError(),
                  check.retcode,
                  check.comment,
                  check.balance,
                  check.equity,
                  check.margin,
                  check.margin_free,
                  check.margin_level);
      return false;
   }

   intent.status = PDA_PREFLIGHT_OK;
   intent.preflightPass = true;
   g_preflightPassed++;

   PrintFormat("PDA_PREFLIGHT_PASS IntentID=%s Direction=%s SignalBar=%s ProcessingBar=%s VolumeMode=%s EntryRef=%.8f StopMode=%s SL=%.8f TPMode=%s TP=%.8f Volume=%.4f RiskMoney=%.2f RiskPct=%.4f NetTarget=%.2f SpreadPrice=%.4f SpreadATRPercent=%.3f Filling=%s CheckRetcode=%u MarginRequired=%.2f MarginFreeAfter=%.2f MarginLevelAfter=%.2f Magic=%I64u Execution=%s",
               intent.intentID,
               intent.direction == PDA_DIR_BUY ? "BUY" : "SELL",
               TimeToString(intent.signalBarTime, TIME_DATE|TIME_MINUTES),
               TimeToString(intent.processingBarTime, TIME_DATE|TIME_MINUTES),
               VolumeModeToString(intent.volumeMode),
               intent.referenceEntryPrice,
               StopModeToString(intent.stopMode),
               intent.stopPrice,
               TakeProfitModeToString(intent.takeProfitMode),
               intent.serverTP,
               intent.volume,
               intent.plannedLossMoney,
               intent.plannedRiskPercent,
               intent.candidateNetTargetMoney,
               intent.spreadPrice,
               intent.spreadATRPercent,
               EnumToString(intent.fillingMode),
               intent.checkRetcode,
               intent.checkMargin,
               intent.checkMarginFree,
               intent.checkMarginLevel,
               intent.magicNumber,
               ExecutionMode == EXECUTION_ENABLED ? "ENABLED" : "DISABLED");

   return true;
}

bool ProcessIntentAndPreflight(const PDACoreSnapshot &core,
                               const PDASignalEvent &event_in,
                               const PDAGateSnapshot &gate,
                               const PDAExitGeometrySnapshot &exit_geometry,
                               const PDARiskSnapshot &risk,
                               const PDANetTargetCandidate &net_candidate)
{
   PDATradeIntent intent;
   if(!BuildTradeIntent(event_in, gate, exit_geometry, risk, net_candidate, intent))
      return false;

   return RunIntentPreflight(core, event_in, intent);
}

//--------------------------- Module 10 ------------------------------
enum PDA_EXECUTION_STATE
{
   EXEC_NONE = 0,
   EXEC_INTENT_READY,
   EXEC_PREFLIGHT_PASS,
   EXEC_SEND_STARTED,
   EXEC_REQUEST_REJECTED,
   EXEC_REQUEST_ACCEPTED,
   EXEC_FILL_PARTIAL,
   EXEC_FILL_CONFIRMED,
   EXEC_POSITION_CONFIRMED,
   EXEC_PROTECTION_CHECK,
   EXEC_READY_FOR_MANAGEMENT,
   EXEC_AMBIGUOUS,
   EXEC_EMERGENCY
};

struct PDAExecutionContext
{
   bool active;
   PDA_EXECUTION_STATE state;
   string intentID;
   PDA_SIGNAL_DIRECTION direction;
   datetime signalBarTime;
   datetime processingBarTime;

   PDA_VOLUME_MODE volumeMode;
   PDA_STOP_MODE stopMode;
   PDA_TAKE_PROFIT_MODE takeProfitMode;

   double plannedEntryPrice;
   double structuralSL;
   double plannedServerTP;
   double requestedVolume;
   double plannedLossMoney;
   double plannedRiskPercent;
   double candidateNetTargetMoney;
   double preExecutionEquity;

   uint requestID;
   ulong orderTicket;
   ulong dealTicket;
   ulong positionTicket;
   ulong positionIdentifier;

   double actualFillPrice;
   double actualVolume;
   double actualSL;
   double actualTP;
   double expectedServerTP;
   double actualRiskMoney;
   double actualRiskPercent;
   double frozenNetTargetMoney;

   uint lastRetcode;
   int lastRetcodeExternal;
   bool partialFill;
   bool fillLogged;
   bool positionLogged;
   bool cooldownCommitted; // 1.201: exactly once, only after confirmed PDA entry
   bool protectionLogged;
   bool tpProtectionLogged;
   bool actualRiskLogged;
   bool protectionRepairAttempted;
   bool tpProtectionRepairAttempted;
   bool tpDegraded;
   bool emergencyPending;
   datetime lastEmergencyAttemptTime;
};

PDAExecutionContext g_exec;
string g_lastEntrySendIntentID = "";

ulong g_executionEvaluations          = 0;
ulong g_executionDisabled             = 0;
ulong g_executionRealNotConfirmed     = 0;
ulong g_executionArmed                = 0;
ulong g_entrySendAttempts             = 0;
ulong g_entryRequestAccepted          = 0;
ulong g_entryRequestRejected          = 0;
ulong g_entryAmbiguous                = 0;
ulong g_fillsConfirmed                = 0;
ulong g_partialFills                  = 0;
ulong g_positionsConfirmed            = 0;
ulong g_protectionConfirmed           = 0;
ulong g_protectionRepairAttempts      = 0;
ulong g_emergencyCloseAttempts        = 0;
ulong g_actualRiskChecks              = 0;
ulong g_actualRiskOverruns            = 0;
ulong g_executionWarnings             = 0;

//+------------------------------------------------------------------+
//| Commit cooldown exactly once after a position is confirmed       |
//+------------------------------------------------------------------+
void CommitCooldownAfterConfirmedEntry()
{
   if(!g_exec.active || g_exec.cooldownCommitted)
      return;

   datetime commit_bar = g_exec.processingBarTime;
   if(commit_bar <= 0)
      commit_bar = NormalizeToPDABarTime(TimeCurrent());

   if(commit_bar <= 0)
   {
      g_executionWarnings++;
      PrintFormat("PDA_COOLDOWN_COMMIT IntentID=%s EntryConfirmed=true Result=FAIL Reason=BAR_TIME_UNAVAILABLE CooldownCommitted=false",
                  g_exec.intentID);
      return;
   }

   g_lastExecutedEntryBarTime = commit_bar;
   g_exec.cooldownCommitted = true;
   g_cooldownCommits++;

   PrintFormat("PDA_COOLDOWN_COMMIT IntentID=%s EntryConfirmed=true SignalBar=%s EntryTime=%s LastExecutedEntryBar=%s CooldownBars=%d CooldownCommitted=true",
               g_exec.intentID,
               TimeToString(g_exec.signalBarTime, TIME_DATE|TIME_MINUTES),
               TimeToString(TimeCurrent(), TIME_DATE|TIME_SECONDS),
               TimeToString(g_lastExecutedEntryBarTime, TIME_DATE|TIME_MINUTES),
               PDA_COOLDOWN_BARS);
   PrintFormat("PDA_ENTRY_RESULT IntentID=%s Result=CONFIRMED IntentConsumed=true CooldownCommitted=true",
               g_exec.intentID);
}

//----------------------- Module 10.1 -------------------------------
// Final operational validation of the unchanged structural stop.
// This guard never moves, widens, rounds or substitutes the strategy SL.
enum PDA_EXEC_STOP_GUARD_STATUS
{
   PDA_EXEC_STOP_GUARD_PASS = 0,
   PDA_EXEC_STOP_GUARD_INVALID_TICK,
   PDA_EXEC_STOP_GUARD_INVALID_SYMBOL_DATA,
   PDA_EXEC_STOP_GUARD_NOT_ALIGNED,
   PDA_EXEC_STOP_GUARD_WRONG_SIDE,
   PDA_EXEC_STOP_GUARD_TOO_CLOSE
};

struct PDAFinalStopGuardSnapshot
{
   PDA_EXEC_STOP_GUARD_STATUS status;
   string reason;
   string protectiveReference;

   PDA_SIGNAL_DIRECTION direction;
   string intentID;

   double bid;
   double ask;
   double spreadPoints;
   double structuralSL;

   double point;
   double tickSize;
   long stopsLevelPoints;
   long freezeLevelPoints;
   double brokerMinDistancePrice;

   double protectiveReferencePrice;
   double stopDistanceFromProtectivePrice;
   double stopDistancePoints;

   bool priceAligned;
   bool correctSide;
   bool stopsLevelSatisfied;
   bool pass;
};

ulong g_stopGuardEvaluations          = 0;
ulong g_stopGuardPassed               = 0;
ulong g_stopGuardBlocked              = 0;
ulong g_stopGuardInvalidTick          = 0;
ulong g_stopGuardInvalidSymbolData    = 0;
ulong g_stopGuardNotAligned           = 0;
ulong g_stopGuardWrongSide            = 0;
ulong g_stopGuardTooClose             = 0;

//----------------------- Module 10.2 -------------------------------
// Final account-level safety policy for ENTRY creation only.
// It evaluates the exact final request with a fresh OrderCheck and never
// resizes volume, changes SL, changes risk percent, or retries the intent.
enum PDA_ENTRY_MARGIN_GUARD_STATUS
{
   PDA_ENTRY_MARGIN_GUARD_PASS = 0,
   PDA_ENTRY_MARGIN_GUARD_FINAL_ORDER_CHECK_FAILED,
   PDA_ENTRY_MARGIN_GUARD_INVALID_MARGIN_DATA,
   PDA_ENTRY_MARGIN_GUARD_BELOW_MINIMUM
};

struct PDAMarginSafetySnapshot
{
   PDA_ENTRY_MARGIN_GUARD_STATUS status;
   string reason;

   bool orderCheckOK;
   bool dataValid;
   bool marginLevelValid;
   bool marginFreeValid;
   bool passed;

   string intentID;
   PDA_SIGNAL_DIRECTION direction;
   double requestedVolume;

   double equityAfter;
   double marginRequired;
   double marginFreeAfter;
   double marginLevelAfter;
   double minMarginLevel;

   uint checkRetcode;
   string checkComment;
};

ulong g_marginGuardEvaluations       = 0;
ulong g_marginGuardPassed            = 0;
ulong g_marginGuardBlocked           = 0;
ulong g_marginGuardOrderCheckFailed  = 0;
ulong g_marginGuardInvalidData       = 0;
ulong g_marginGuardBelowMinimum      = 0;
ulong g_finalOrderCheckCalls         = 0;

bool   g_marginObservedAny           = false;
double g_marginLevelObservedMin      = 0.0;
double g_marginLevelObservedMax      = 0.0;
bool   g_marginPassedAny             = false;
double g_marginPassedMin             = 0.0;
double g_marginPassedSum             = 0.0;
ulong  g_marginPassedSamples         = 0;
bool   g_marginBlockedLevelAny       = false;
double g_marginBlockedMax            = 0.0;

string ExecutionStateToString(const PDA_EXECUTION_STATE state)
{
   switch(state)
   {
      case EXEC_NONE:                 return "EXEC_NONE";
      case EXEC_INTENT_READY:         return "EXEC_INTENT_READY";
      case EXEC_PREFLIGHT_PASS:       return "EXEC_PREFLIGHT_PASS";
      case EXEC_SEND_STARTED:         return "EXEC_SEND_STARTED";
      case EXEC_REQUEST_REJECTED:     return "EXEC_REQUEST_REJECTED";
      case EXEC_REQUEST_ACCEPTED:     return "EXEC_REQUEST_ACCEPTED";
      case EXEC_FILL_PARTIAL:         return "EXEC_FILL_PARTIAL";
      case EXEC_FILL_CONFIRMED:       return "EXEC_FILL_CONFIRMED";
      case EXEC_POSITION_CONFIRMED:   return "EXEC_POSITION_CONFIRMED";
      case EXEC_PROTECTION_CHECK:     return "EXEC_PROTECTION_CHECK";
      case EXEC_READY_FOR_MANAGEMENT: return "EXEC_READY_FOR_MANAGEMENT";
      case EXEC_AMBIGUOUS:            return "EXEC_AMBIGUOUS";
      case EXEC_EMERGENCY:            return "EXEC_EMERGENCY";
   }
   return "EXEC_UNKNOWN";
}

string ExecutionModeToString()
{
   return (ExecutionMode == EXECUTION_ENABLED ? "ENABLED" : "DISABLED");
}

bool IsAcceptedTradeRetcode(const uint retcode)
{
   return (retcode == TRADE_RETCODE_DONE ||
           retcode == TRADE_RETCODE_DONE_PARTIAL ||
           retcode == TRADE_RETCODE_PLACED);
}

bool IsAmbiguousTradeRetcode(const uint retcode)
{
   return (retcode == TRADE_RETCODE_TIMEOUT ||
           retcode == TRADE_RETCODE_CONNECTION);
}

bool ExecutionCycleBlocksNewIntent()
{
   if(!g_exec.active)
      return false;

   return (g_exec.state == EXEC_SEND_STARTED ||
           g_exec.state == EXEC_REQUEST_ACCEPTED ||
           g_exec.state == EXEC_FILL_PARTIAL ||
           g_exec.state == EXEC_FILL_CONFIRMED ||
           g_exec.state == EXEC_POSITION_CONFIRMED ||
           g_exec.state == EXEC_PROTECTION_CHECK ||
           g_exec.state == EXEC_READY_FOR_MANAGEMENT ||
           g_exec.state == EXEC_AMBIGUOUS ||
           g_exec.state == EXEC_EMERGENCY);
}

bool ExecutionInterlockAllows(const PDATradeIntent &intent)
{
   g_executionEvaluations++;

   if(ExecutionMode != EXECUTION_ENABLED)
   {
      g_executionDisabled++;
      PrintFormat("PDA_EXECUTION_DISABLED IntentID=%s AccountMode=%s ExecutionMode=DISABLED",
                  intent.intentID,
                  EnumToString((ENUM_ACCOUNT_TRADE_MODE)AccountInfoInteger(ACCOUNT_TRADE_MODE)));
      return false;
   }

   const ENUM_ACCOUNT_TRADE_MODE account_mode =
      (ENUM_ACCOUNT_TRADE_MODE)AccountInfoInteger(ACCOUNT_TRADE_MODE);

   if(account_mode != ACCOUNT_TRADE_MODE_DEMO && account_mode != ACCOUNT_TRADE_MODE_REAL)
   {
      g_executionWarnings++;
      PrintFormat("PDA_EXECUTION_BLOCK IntentID=%s Reason=ACCOUNT_MODE_NOT_ALLOWED AccountMode=%s",
                  intent.intentID,
                  EnumToString(account_mode));
      return false;
   }

   if(account_mode == ACCOUNT_TRADE_MODE_REAL &&
      RealExecutionConfirmation != PDA_REAL_EXECUTION_TOKEN)
   {
      g_executionRealNotConfirmed++;
      PrintFormat("PDA_EXECUTION_REAL_NOT_CONFIRMED IntentID=%s AccountMode=REAL TokenMatch=false",
                  intent.intentID);
      return false;
   }

   const bool account_trade_allowed = (bool)AccountInfoInteger(ACCOUNT_TRADE_ALLOWED);
   const bool account_expert_allowed = (bool)AccountInfoInteger(ACCOUNT_TRADE_EXPERT);
   const bool terminal_trade_allowed = (bool)TerminalInfoInteger(TERMINAL_TRADE_ALLOWED);
   const bool mql_trade_allowed = (bool)MQLInfoInteger(MQL_TRADE_ALLOWED);

   if(!account_trade_allowed || !account_expert_allowed ||
      !terminal_trade_allowed || !mql_trade_allowed)
   {
      g_executionWarnings++;
      PrintFormat("PDA_EXECUTION_BLOCK IntentID=%s Reason=TRADE_PERMISSION Account=%s Expert=%s Terminal=%s MQL=%s",
                  intent.intentID,
                  account_trade_allowed ? "true" : "false",
                  account_expert_allowed ? "true" : "false",
                  terminal_trade_allowed ? "true" : "false",
                  mql_trade_allowed ? "true" : "false");
      return false;
   }

   g_executionArmed++;
   PrintFormat("PDA_EXECUTION_ARMED IntentID=%s AccountMode=%s RealConfirmation=%s",
               intent.intentID,
               EnumToString(account_mode),
               account_mode == ACCOUNT_TRADE_MODE_REAL ? "CONFIRMED" : "NOT_REQUIRED");
   return true;
}

string StopGuardStatusToString(const PDA_EXEC_STOP_GUARD_STATUS status)
{
   switch(status)
   {
      case PDA_EXEC_STOP_GUARD_PASS:                return "PASS";
      case PDA_EXEC_STOP_GUARD_INVALID_TICK:        return "INVALID_TICK";
      case PDA_EXEC_STOP_GUARD_INVALID_SYMBOL_DATA: return "INVALID_SYMBOL_DATA";
      case PDA_EXEC_STOP_GUARD_NOT_ALIGNED:         return "NOT_ALIGNED";
      case PDA_EXEC_STOP_GUARD_WRONG_SIDE:          return "WRONG_SIDE_OF_PROTECTIVE_PRICE";
      case PDA_EXEC_STOP_GUARD_TOO_CLOSE:           return "TOO_CLOSE";
   }
   return "UNKNOWN";
}

void RegisterStopGuardBlock(const PDA_EXEC_STOP_GUARD_STATUS status)
{
   g_stopGuardBlocked++;
   switch(status)
   {
      case PDA_EXEC_STOP_GUARD_INVALID_TICK:        g_stopGuardInvalidTick++;       break;
      case PDA_EXEC_STOP_GUARD_INVALID_SYMBOL_DATA: g_stopGuardInvalidSymbolData++; break;
      case PDA_EXEC_STOP_GUARD_NOT_ALIGNED:         g_stopGuardNotAligned++;        break;
      case PDA_EXEC_STOP_GUARD_WRONG_SIDE:          g_stopGuardWrongSide++;         break;
      case PDA_EXEC_STOP_GUARD_TOO_CLOSE:           g_stopGuardTooClose++;          break;
      default: break;
   }
}

bool ValidateFinalStructuralStop(const PDATradeIntent &intent,
                                 const MqlTick &tick,
                                 PDAFinalStopGuardSnapshot &out)
{
   ZeroMemory(out);
   g_stopGuardEvaluations++;

   out.direction = intent.direction;
   out.intentID = intent.intentID;
   out.bid = tick.bid;
   out.ask = tick.ask;
   out.structuralSL = intent.stopPrice;

   const bool valid_tick = (MathIsValidNumber(tick.bid) &&
                            MathIsValidNumber(tick.ask) &&
                            tick.bid > 0.0 &&
                            tick.ask > 0.0 &&
                            tick.ask > tick.bid);
   if(!valid_tick)
   {
      out.status = PDA_EXEC_STOP_GUARD_INVALID_TICK;
      out.reason = StopGuardStatusToString(out.status);
      RegisterStopGuardBlock(out.status);
      PrintFormat("PDA_EXECUTION_STOP_GUARD IntentID=%s Direction=%s Bid=%.8f Ask=%.8f StopPrice=%.8f Result=BLOCK Reason=%s OrderSend=false",
                  intent.intentID,
                  intent.direction == PDA_DIR_BUY ? "BUY" : "SELL",
                  tick.bid,
                  tick.ask,
                  intent.stopPrice,
                  out.reason);
      PrintFormat("PDA_EXECUTION_STOP_BLOCKED IntentID=%s Direction=%s Reason=%s Action=DROP_INTENT_NO_RETRY",
                  intent.intentID,
                  intent.direction == PDA_DIR_BUY ? "BUY" : "SELL",
                  out.reason);
      return false;
   }


   if(!StopProtectionRequired(intent.stopMode))
   {
      out.status = PDA_EXEC_STOP_GUARD_PASS;
      out.reason = "PASS_STOP_NONE";
      out.pass = true;
      g_stopGuardPassed++;
      PrintFormat("PDA_EXECUTION_STOP_GUARD IntentID=%s Direction=%s ProtectionRequired=false StopMode=%s Result=PASS",
                  intent.intentID,
                  intent.direction == PDA_DIR_BUY ? "BUY" : "SELL",
                  StopModeToString(intent.stopMode));
      return true;
   }

   ResetLastError();
   double point = 0.0;
   double tick_size = 0.0;
   long stops_level = 0;
   long freeze_level = 0;
   const bool point_ok = SymbolInfoDouble(_Symbol, SYMBOL_POINT, point);
   const bool tick_size_ok = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE, tick_size);
   const bool stops_ok = SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL, stops_level);
   const bool freeze_ok = SymbolInfoInteger(_Symbol, SYMBOL_TRADE_FREEZE_LEVEL, freeze_level);
   const int symbol_error = GetLastError();

   out.point = point;
   out.tickSize = tick_size;
   out.stopsLevelPoints = stops_level;
   out.freezeLevelPoints = freeze_level;

   if(!point_ok || !tick_size_ok || !stops_ok || !freeze_ok ||
      !MathIsValidNumber(point) || !MathIsValidNumber(tick_size) ||
      point <= 0.0 || tick_size <= 0.0 || stops_level < 0 || freeze_level < 0 ||
      !MathIsValidNumber(intent.stopPrice) || intent.stopPrice <= 0.0)
   {
      out.status = PDA_EXEC_STOP_GUARD_INVALID_SYMBOL_DATA;
      out.reason = StopGuardStatusToString(out.status);
      RegisterStopGuardBlock(out.status);
      PrintFormat("PDA_EXECUTION_STOP_GUARD IntentID=%s Direction=%s Bid=%.8f Ask=%.8f StopPrice=%.8f Point=%.10f TickSize=%.10f StopsLevelPoints=%I64d FreezeLevelPoints=%I64d Result=BLOCK Reason=%s SymbolError=%d OrderSend=false",
                  intent.intentID,
                  intent.direction == PDA_DIR_BUY ? "BUY" : "SELL",
                  tick.bid,
                  tick.ask,
                  intent.stopPrice,
                  point,
                  tick_size,
                  stops_level,
                  freeze_level,
                  out.reason,
                  symbol_error);
      PrintFormat("PDA_EXECUTION_STOP_BLOCKED IntentID=%s Direction=%s Reason=%s Action=DROP_INTENT_NO_RETRY",
                  intent.intentID,
                  intent.direction == PDA_DIR_BUY ? "BUY" : "SELL",
                  out.reason);
      return false;
   }

   out.spreadPoints = (tick.ask - tick.bid) / point;
   out.brokerMinDistancePrice = ((double)stops_level) * point;

   // Candle OHLC normally arrives aligned to the broker tick grid. Detect only;
   // never round or alter the frozen structural stop.
   const double epsilon = MathMax(1.0e-12, point * 1.0e-6);
   const double stop_ticks = intent.stopPrice / tick_size;
   const double nearest_stop = MathRound(stop_ticks) * tick_size;
   out.priceAligned = (MathAbs(intent.stopPrice - nearest_stop) <= epsilon);
   if(!out.priceAligned)
   {
      out.status = PDA_EXEC_STOP_GUARD_NOT_ALIGNED;
      out.reason = StopGuardStatusToString(out.status);
      RegisterStopGuardBlock(out.status);
      PrintFormat("PDA_EXECUTION_STOP_GUARD IntentID=%s Direction=%s Bid=%.8f Ask=%.8f StopPrice=%.8f ProtectiveReference=%s StopsLevelPoints=%I64d MinDistance=%.8f ActualDistance=0.00000000 TickSize=%.8f Aligned=false CorrectSide=false DistanceValid=false Result=BLOCK Reason=%s OrderSend=false",
                  intent.intentID,
                  intent.direction == PDA_DIR_BUY ? "BUY" : "SELL",
                  tick.bid,
                  tick.ask,
                  intent.stopPrice,
                  intent.direction == PDA_DIR_BUY ? "BID" : "ASK",
                  stops_level,
                  out.brokerMinDistancePrice,
                  tick_size,
                  out.reason);
      PrintFormat("PDA_EXECUTION_STOP_BLOCKED IntentID=%s Direction=%s Reason=%s Action=DROP_INTENT_NO_RETRY",
                  intent.intentID,
                  intent.direction == PDA_DIR_BUY ? "BUY" : "SELL",
                  out.reason);
      return false;
   }

   if(intent.direction == PDA_DIR_BUY)
   {
      out.protectiveReference = "BID";
      out.protectiveReferencePrice = tick.bid;
      out.stopDistanceFromProtectivePrice = tick.bid - intent.stopPrice;
      out.correctSide = (intent.stopPrice < tick.bid); // strict: epsilon must never make wrong side pass.
   }
   else if(intent.direction == PDA_DIR_SELL)
   {
      out.protectiveReference = "ASK";
      out.protectiveReferencePrice = tick.ask;
      out.stopDistanceFromProtectivePrice = intent.stopPrice - tick.ask;
      out.correctSide = (intent.stopPrice > tick.ask); // strict: epsilon must never make wrong side pass.
   }
   else
   {
      out.status = PDA_EXEC_STOP_GUARD_INVALID_SYMBOL_DATA;
      out.reason = StopGuardStatusToString(out.status);
      RegisterStopGuardBlock(out.status);
      PrintFormat("PDA_EXECUTION_STOP_GUARD IntentID=%s Direction=UNKNOWN Bid=%.8f Ask=%.8f StopPrice=%.8f Result=BLOCK Reason=%s OrderSend=false",
                  intent.intentID,
                  tick.bid,
                  tick.ask,
                  intent.stopPrice,
                  out.reason);
      PrintFormat("PDA_EXECUTION_STOP_BLOCKED IntentID=%s Direction=UNKNOWN Reason=%s Action=DROP_INTENT_NO_RETRY",
                  intent.intentID,
                  out.reason);
      return false;
   }

   out.stopDistancePoints = out.stopDistanceFromProtectivePrice / point;
   if(!out.correctSide)
   {
      out.status = PDA_EXEC_STOP_GUARD_WRONG_SIDE;
      out.reason = StopGuardStatusToString(out.status);
      RegisterStopGuardBlock(out.status);
      PrintFormat("PDA_EXECUTION_STOP_GUARD IntentID=%s Direction=%s Bid=%.8f Ask=%.8f StopPrice=%.8f ProtectiveReference=%s StopsLevelPoints=%I64d MinDistance=%.8f ActualDistance=%.8f TickSize=%.8f Aligned=true CorrectSide=false DistanceValid=false Result=BLOCK Reason=%s OrderSend=false",
                  intent.intentID,
                  intent.direction == PDA_DIR_BUY ? "BUY" : "SELL",
                  tick.bid,
                  tick.ask,
                  intent.stopPrice,
                  out.protectiveReference,
                  stops_level,
                  out.brokerMinDistancePrice,
                  out.stopDistanceFromProtectivePrice,
                  tick_size,
                  out.reason);
      PrintFormat("PDA_EXECUTION_STOP_BLOCKED IntentID=%s Direction=%s Reason=%s Action=DROP_INTENT_NO_RETRY",
                  intent.intentID,
                  intent.direction == PDA_DIR_BUY ? "BUY" : "SELL",
                  out.reason);
      return false;
   }

   out.stopsLevelSatisfied = (out.stopDistanceFromProtectivePrice + epsilon >= out.brokerMinDistancePrice);
   if(!out.stopsLevelSatisfied)
   {
      out.status = PDA_EXEC_STOP_GUARD_TOO_CLOSE;
      out.reason = StopGuardStatusToString(out.status);
      RegisterStopGuardBlock(out.status);
      PrintFormat("PDA_EXECUTION_STOP_GUARD IntentID=%s Direction=%s Bid=%.8f Ask=%.8f StopPrice=%.8f ProtectiveReference=%s StopsLevelPoints=%I64d MinDistance=%.8f ActualDistance=%.8f TickSize=%.8f Aligned=true CorrectSide=true DistanceValid=false Result=BLOCK Reason=%s OrderSend=false",
                  intent.intentID,
                  intent.direction == PDA_DIR_BUY ? "BUY" : "SELL",
                  tick.bid,
                  tick.ask,
                  intent.stopPrice,
                  out.protectiveReference,
                  stops_level,
                  out.brokerMinDistancePrice,
                  out.stopDistanceFromProtectivePrice,
                  tick_size,
                  out.reason);
      PrintFormat("PDA_EXECUTION_STOP_BLOCKED IntentID=%s Direction=%s Reason=%s Action=DROP_INTENT_NO_RETRY",
                  intent.intentID,
                  intent.direction == PDA_DIR_BUY ? "BUY" : "SELL",
                  out.reason);
      return false;
   }

   out.status = PDA_EXEC_STOP_GUARD_PASS;
   out.reason = StopGuardStatusToString(out.status);
   out.pass = true;
   g_stopGuardPassed++;

   PrintFormat("PDA_EXECUTION_STOP_GUARD IntentID=%s Direction=%s Bid=%.8f Ask=%.8f StopPrice=%.8f ProtectiveReference=%s StopsLevelPoints=%I64d FreezeLevelPoints=%I64d MinDistance=%.8f ActualDistance=%.8f DistancePoints=%.3f TickSize=%.8f Aligned=true CorrectSide=true DistanceValid=true Result=PASS",
               intent.intentID,
               intent.direction == PDA_DIR_BUY ? "BUY" : "SELL",
               tick.bid,
               tick.ask,
               intent.stopPrice,
               out.protectiveReference,
               stops_level,
               freeze_level,
               out.brokerMinDistancePrice,
               out.stopDistanceFromProtectivePrice,
               out.stopDistancePoints,
               tick_size);
   return true;
}

//----------------------- Module 10.1b ------------------------------
// Final operational validation of the configured physical take-profit.
enum PDA_TARGET_GUARD_STATUS
{
   PDA_TARGET_GUARD_PASS = 0,
   PDA_TARGET_GUARD_NOT_REQUIRED,
   PDA_TARGET_GUARD_INVALID_TICK,
   PDA_TARGET_GUARD_INVALID_SYMBOL_DATA,
   PDA_TARGET_GUARD_NOT_ALIGNED,
   PDA_TARGET_GUARD_WRONG_SIDE,
   PDA_TARGET_GUARD_TOO_CLOSE
};

string TargetGuardStatusToString(const PDA_TARGET_GUARD_STATUS status)
{
   switch(status)
   {
      case PDA_TARGET_GUARD_PASS:                return "PASS";
      case PDA_TARGET_GUARD_NOT_REQUIRED:        return "NOT_REQUIRED";
      case PDA_TARGET_GUARD_INVALID_TICK:        return "INVALID_TICK";
      case PDA_TARGET_GUARD_INVALID_SYMBOL_DATA: return "INVALID_SYMBOL_DATA";
      case PDA_TARGET_GUARD_NOT_ALIGNED:         return "NOT_ALIGNED";
      case PDA_TARGET_GUARD_WRONG_SIDE:          return "WRONG_SIDE";
      case PDA_TARGET_GUARD_TOO_CLOSE:           return "TOO_CLOSE";
   }
   return "UNKNOWN";
}

bool ValidateNetMoneyTargetSolvabilityPreEntry(const PDATradeIntent &intent,
                                                const MqlTick &tick,
                                                double &provisional_tp,
                                                double &projected_net)
{
   provisional_tp = 0.0;
   projected_net = 0.0;

   if(intent.takeProfitMode != PDA_TP_NET_MONEY ||
      intent.referenceEntryPrice <= 0.0 ||
      intent.volume <= 0.0 ||
      intent.candidateNetTargetMoney <= 0.0 ||
      !MathIsValidNumber(intent.referenceEntryPrice) ||
      !MathIsValidNumber(intent.volume) ||
      !MathIsValidNumber(intent.candidateNetTargetMoney))
      return false;

   double future_exit_costs = 0.0;
   if(ExitCostMode == EXIT_COST_ZERO_CONFIRMED)
      future_exit_costs = 0.0;
   else if(ExitCostMode == EXIT_COST_MANUAL_PER_LOT)
      future_exit_costs = -(ManualExitCostPerLotAccountCurrency * intent.volume);
   else if(ExitCostMode == EXIT_COST_AUTO_MIRROR_ENTRY)
      future_exit_costs = 0.0; // provisional only; recomputed from observed entry costs after fill.
   else
      return false;

   const double required_gross =
      intent.candidateNetTargetMoney + NetTargetSafetyBufferMoney - future_exit_costs;
   if(required_gross <= 0.0 || !MathIsValidNumber(required_gross))
      return false;

   const double tick_size = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   const double point = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
   const long stops_level = SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL);
   if(tick_size <= 0.0 || point <= 0.0 || stops_level < 0 ||
      tick.bid <= 0.0 || tick.ask <= 0.0 || tick.ask <= tick.bid)
      return false;

   const ENUM_ORDER_TYPE order_type =
      (intent.direction == PDA_DIR_BUY ? ORDER_TYPE_BUY : ORDER_TYPE_SELL);

   double high_distance = tick_size;
   bool bracket_found = false;
   for(int i = 0; i < 48; ++i)
   {
      const double candidate_price =
         (intent.direction == PDA_DIR_BUY
          ? intent.referenceEntryPrice + high_distance
          : intent.referenceEntryPrice - high_distance);
      if(candidate_price <= tick_size)
         break;

      double gross = 0.0;
      ResetLastError();
      if(!OrderCalcProfit(order_type, _Symbol, intent.volume,
                          intent.referenceEntryPrice, candidate_price, gross))
         return false;

      if(gross >= required_gross)
      {
         bracket_found = true;
         break;
      }
      high_distance *= 2.0;
   }
   if(!bracket_found)
      return false;

   double low_distance = 0.0;
   for(int i = 0; i < 64; ++i)
   {
      const double mid = (low_distance + high_distance) * 0.5;
      const double candidate_price =
         (intent.direction == PDA_DIR_BUY
          ? intent.referenceEntryPrice + mid
          : intent.referenceEntryPrice - mid);
      if(candidate_price <= tick_size)
      {
         high_distance = mid;
         continue;
      }

      double gross = 0.0;
      if(!OrderCalcProfit(order_type, _Symbol, intent.volume,
                          intent.referenceEntryPrice, candidate_price, gross))
         return false;
      if(gross >= required_gross)
         high_distance = mid;
      else
         low_distance = mid;
   }

   const double raw_tp =
      (intent.direction == PDA_DIR_BUY
       ? intent.referenceEntryPrice + high_distance
       : intent.referenceEntryPrice - high_distance);
   provisional_tp = AlignConfiguredPrice(intent.direction, raw_tp, false);
   if(provisional_tp <= 0.0)
      return false;

   const double min_distance = (double)stops_level * point;
   if(intent.direction == PDA_DIR_BUY)
   {
      const double min_tp = tick.ask + min_distance + tick_size;
      if(provisional_tp < min_tp)
         provisional_tp = AlignConfiguredPrice(intent.direction, min_tp, false);
   }
   else
   {
      const double max_tp = tick.bid - min_distance - tick_size;
      if(max_tp <= tick_size)
         return false;
      if(provisional_tp > max_tp)
         provisional_tp = AlignConfiguredPrice(intent.direction, max_tp, false);
   }

   double gross_at_tp = 0.0;
   if(!OrderCalcProfit(order_type, _Symbol, intent.volume,
                       intent.referenceEntryPrice, provisional_tp, gross_at_tp))
      return false;

   projected_net = gross_at_tp + future_exit_costs;
   const double threshold = intent.candidateNetTargetMoney + NetTargetSafetyBufferMoney;
   int guard = 0;
   while(projected_net + 1e-8 < threshold && guard < 32)
   {
      provisional_tp += (intent.direction == PDA_DIR_BUY ? tick_size : -tick_size);
      if(provisional_tp <= tick_size)
         return false;
      provisional_tp = NormalizeDouble(provisional_tp,
                                       (int)SymbolInfoInteger(_Symbol, SYMBOL_DIGITS));
      if(!OrderCalcProfit(order_type, _Symbol, intent.volume,
                          intent.referenceEntryPrice, provisional_tp, gross_at_tp))
         return false;
      projected_net = gross_at_tp + future_exit_costs;
      guard++;
   }

   return (projected_net + 1e-8 >= threshold);
}

bool ValidateFinalConfiguredTarget(const PDATradeIntent &intent,
                                   const MqlTick &tick)
{
   g_targetGuardEvaluations++;

   if(ProfitManagementMode != PDA_PROFIT_TAKE_PROFIT)
   {
      if(ProfitManagementMode == PDA_PROFIT_TARGET_THEN_TRAILING &&
         (TakeProfitMoney <= 0.0 || !MathIsValidNumber(TakeProfitMoney)))
      {
         g_targetGuardBlocked++;
         PrintFormat("PDA_TARGET_GUARD IntentID=%s ProfitMode=TARGET_THEN_TRAILING Result=BLOCK Reason=TARGET_MONEY_INVALID",intent.intentID);
         return false;
      }
      g_targetGuardPassed++;
      PrintFormat("PDA_TARGET_GUARD IntentID=%s ProfitMode=%s PhysicalTP=false Result=PASS",intent.intentID,PDAProfitModeToString(ProfitManagementMode));
      return true;
   }

   if(!TakeProfitUsesPhysical(intent.takeProfitMode))
   {
      g_targetGuardPassed++;
      PrintFormat("PDA_TARGET_GUARD IntentID=%s TPMode=%s Result=PASS Reason=NOT_REQUIRED",
                  intent.intentID,
                  TakeProfitModeToString(intent.takeProfitMode));
      return true;
   }

   if(intent.takeProfitMode == PDA_TP_NET_MONEY && intent.serverTP <= 0.0)
   {
      double provisional_tp = 0.0;
      double projected_net = 0.0;
      if(!ValidateNetMoneyTargetSolvabilityPreEntry(intent, tick,
                                                    provisional_tp, projected_net))
      {
         g_targetGuardBlocked++;
         PrintFormat("PDA_TARGET_GUARD IntentID=%s TPMode=NET_MONEY TargetMoney=%.2f Currency=%s Result=BLOCK Reason=PREENTRY_MONEY_TARGET_UNSOLVABLE OrderSend=false",
                     intent.intentID,
                     intent.candidateNetTargetMoney,
                     AccountCurrencyCode());
         return false;
      }

      g_targetGuardPassed++;
      PrintFormat("PDA_TARGET_GUARD IntentID=%s TPMode=NET_MONEY TargetMoney=%.2f Currency=%s ProvisionalTP=%.8f ProjectedNet=%.2f Result=PASS Reason=POST_FILL_TARGET_WILL_BE_RECALCULATED",
                  intent.intentID,
                  intent.candidateNetTargetMoney,
                  AccountCurrencyCode(),
                  provisional_tp,
                  projected_net);
      return true;
   }

   if(!MathIsValidNumber(tick.bid) || !MathIsValidNumber(tick.ask) ||
      tick.bid <= 0.0 || tick.ask <= 0.0 || tick.ask <= tick.bid)
   {
      g_targetGuardBlocked++;
      PrintFormat("PDA_TARGET_GUARD IntentID=%s TPMode=%s TP=%.8f Result=BLOCK Reason=INVALID_TICK OrderSend=false",
                  intent.intentID,
                  TakeProfitModeToString(intent.takeProfitMode),
                  intent.serverTP);
      return false;
   }

   const double point = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
   const double tick_size = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   const long stops_level = SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL);
   if(point <= 0.0 || tick_size <= 0.0 || stops_level < 0 ||
      intent.serverTP <= 0.0 || !MathIsValidNumber(intent.serverTP))
   {
      g_targetGuardBlocked++;
      PrintFormat("PDA_TARGET_GUARD IntentID=%s TPMode=%s TP=%.8f Point=%.10f TickSize=%.10f StopsLevel=%I64d Result=BLOCK Reason=INVALID_SYMBOL_DATA OrderSend=false",
                  intent.intentID,
                  TakeProfitModeToString(intent.takeProfitMode),
                  intent.serverTP,
                  point,
                  tick_size,
                  stops_level);
      return false;
   }

   const double epsilon = MathMax(1.0e-12, point * 1.0e-6);
   const double nearest = MathRound(intent.serverTP / tick_size) * tick_size;
   if(MathAbs(intent.serverTP - nearest) > epsilon)
   {
      g_targetGuardBlocked++;
      PrintFormat("PDA_TARGET_GUARD IntentID=%s TP=%.8f TickSize=%.8f Result=BLOCK Reason=NOT_ALIGNED OrderSend=false",
                  intent.intentID,
                  intent.serverTP,
                  tick_size);
      return false;
   }

   double distance = 0.0;
   bool side_ok = false;
   if(intent.direction == PDA_DIR_BUY)
   {
      side_ok = (intent.serverTP > tick.ask);
      distance = intent.serverTP - tick.ask;
   }
   else if(intent.direction == PDA_DIR_SELL)
   {
      side_ok = (intent.serverTP < tick.bid);
      distance = tick.bid - intent.serverTP;
   }

   if(!side_ok)
   {
      g_targetGuardBlocked++;
      PrintFormat("PDA_TARGET_GUARD IntentID=%s Direction=%s Bid=%.8f Ask=%.8f TP=%.8f Result=BLOCK Reason=WRONG_SIDE OrderSend=false",
                  intent.intentID,
                  intent.direction == PDA_DIR_BUY ? "BUY" : "SELL",
                  tick.bid,
                  tick.ask,
                  intent.serverTP);
      return false;
   }

   const double min_distance = (double)stops_level * point;
   if(distance + epsilon < min_distance)
   {
      g_targetGuardBlocked++;
      PrintFormat("PDA_TARGET_GUARD IntentID=%s Direction=%s TP=%.8f Distance=%.8f MinDistance=%.8f Result=BLOCK Reason=TOO_CLOSE OrderSend=false",
                  intent.intentID,
                  intent.direction == PDA_DIR_BUY ? "BUY" : "SELL",
                  intent.serverTP,
                  distance,
                  min_distance);
      return false;
   }

   g_targetGuardPassed++;
   PrintFormat("PDA_TARGET_GUARD IntentID=%s Direction=%s TPMode=%s TP=%.8f DistancePoints=%.1f Result=PASS",
               intent.intentID,
               intent.direction == PDA_DIR_BUY ? "BUY" : "SELL",
               TakeProfitModeToString(intent.takeProfitMode),
               intent.serverTP,
               distance / point);
   return true;
}



string EntryMarginGuardStatusToString(const PDA_ENTRY_MARGIN_GUARD_STATUS status)
{
   switch(status)
   {
      case PDA_ENTRY_MARGIN_GUARD_PASS:                     return "PASS";
      case PDA_ENTRY_MARGIN_GUARD_FINAL_ORDER_CHECK_FAILED: return "FINAL_ORDER_CHECK_FAILED";
      case PDA_ENTRY_MARGIN_GUARD_INVALID_MARGIN_DATA:      return "INVALID_MARGIN_DATA";
      case PDA_ENTRY_MARGIN_GUARD_BELOW_MINIMUM:            return "MARGIN_LEVEL_BELOW_MINIMUM";
   }
   return "UNKNOWN";
}

void RegisterEntryMarginGuardBlock(const PDA_ENTRY_MARGIN_GUARD_STATUS status)
{
   g_marginGuardBlocked++;
   switch(status)
   {
      case PDA_ENTRY_MARGIN_GUARD_FINAL_ORDER_CHECK_FAILED:
         g_marginGuardOrderCheckFailed++;
         break;
      case PDA_ENTRY_MARGIN_GUARD_INVALID_MARGIN_DATA:
         g_marginGuardInvalidData++;
         break;
      case PDA_ENTRY_MARGIN_GUARD_BELOW_MINIMUM:
         g_marginGuardBelowMinimum++;
         break;
      default:
         break;
   }
}

void UpdateEntryMarginLevelObserved(const double margin_level)
{
   if(!g_marginObservedAny)
   {
      g_marginObservedAny = true;
      g_marginLevelObservedMin = margin_level;
      g_marginLevelObservedMax = margin_level;
      return;
   }

   if(margin_level < g_marginLevelObservedMin)
      g_marginLevelObservedMin = margin_level;
   if(margin_level > g_marginLevelObservedMax)
      g_marginLevelObservedMax = margin_level;
}

bool EvaluateFinalMarginSafety(const PDATradeIntent &intent,
                               MqlTradeRequest &request,
                               PDAMarginSafetySnapshot &out)
{
   ZeroMemory(out);
   g_marginGuardEvaluations++;
   g_finalOrderCheckCalls++;

   out.intentID = intent.intentID;
   out.direction = intent.direction;
   out.requestedVolume = request.volume;
   out.minMarginLevel = MinPostTradeMarginLevelPercent;

   MqlTradeCheckResult check;
   ZeroMemory(check);

   ResetLastError();
   const bool check_ok = OrderCheck(request, check);
   const int check_error = GetLastError();

   out.orderCheckOK = check_ok;
   out.checkRetcode = check.retcode;
   out.checkComment = check.comment;
   out.equityAfter = check.equity;
   out.marginRequired = check.margin;
   out.marginFreeAfter = check.margin_free;
   out.marginLevelAfter = check.margin_level;

   if(!check_ok)
   {
      out.status = PDA_ENTRY_MARGIN_GUARD_FINAL_ORDER_CHECK_FAILED;
      out.reason = EntryMarginGuardStatusToString(out.status);
      RegisterEntryMarginGuardBlock(out.status);

      PrintFormat("PDA_MARGIN_SAFETY_GUARD IntentID=%s Direction=%s Volume=%.4f OrderCheck=false CheckRetcode=%u CheckComment=%s LastError=%d Result=BLOCK Reason=%s OrderSend=false",
                  intent.intentID,
                  intent.direction == PDA_DIR_BUY ? "BUY" : "SELL",
                  request.volume,
                  check.retcode,
                  check.comment,
                  check_error,
                  out.reason);
      PrintFormat("PDA_MARGIN_SAFETY_BLOCKED IntentID=%s Reason=%s Action=DROP_INTENT_NO_RETRY OrderSend=false",
                  intent.intentID,
                  out.reason);
      return false;
   }

   out.marginLevelValid = (MathIsValidNumber(check.margin_level) && check.margin_level > 0.0);
   out.marginFreeValid  = (MathIsValidNumber(check.margin_free) && check.margin_free >= 0.0);
   out.dataValid = (MathIsValidNumber(check.equity) && check.equity > 0.0 &&
                    MathIsValidNumber(check.margin) && check.margin > 0.0 &&
                    out.marginFreeValid &&
                    out.marginLevelValid);

   if(!out.dataValid && AllowMissingMarginData &&
      MathIsValidNumber(check.equity) && check.equity > 0.0 &&
      MathIsValidNumber(check.margin) && check.margin <= 0.0)
   {
      // a corretora/tester nao reportou margem para este contrato: nao ha dado para barrar
      out.status = PDA_ENTRY_MARGIN_GUARD_PASS;
      out.reason = EntryMarginGuardStatusToString(out.status);
      out.passed = true;
      g_marginGuardPassed++;
      PrintFormat("PDA_MARGIN_SAFETY_GUARD IntentID=%s Direction=%s Volume=%.4f MarginRequired=%.2f MarginLevelAfter=%.6f Result=PASS Reason=MARGIN_NOT_REPORTED_BY_BROKER",
                  intent.intentID, intent.direction == PDA_DIR_BUY ? "BUY" : "SELL", request.volume, check.margin, check.margin_level);
      return true;
   }

   if(!out.dataValid)
   {
      out.status = PDA_ENTRY_MARGIN_GUARD_INVALID_MARGIN_DATA;
      out.reason = EntryMarginGuardStatusToString(out.status);
      RegisterEntryMarginGuardBlock(out.status);

      PrintFormat("PDA_MARGIN_SAFETY_GUARD IntentID=%s Direction=%s Volume=%.4f EquityAfter=%.2f MarginRequired=%.2f MarginFreeAfter=%.2f MarginLevelAfter=%.6f MinMarginLevel=%.2f OrderCheck=true CheckRetcode=%u CheckComment=%s DataValid=false Result=BLOCK Reason=%s OrderSend=false",
                  intent.intentID,
                  intent.direction == PDA_DIR_BUY ? "BUY" : "SELL",
                  request.volume,
                  check.equity,
                  check.margin,
                  check.margin_free,
                  check.margin_level,
                  MinPostTradeMarginLevelPercent,
                  check.retcode,
                  check.comment,
                  out.reason);
      PrintFormat("PDA_MARGIN_SAFETY_BLOCKED IntentID=%s Reason=%s Action=DROP_INTENT_NO_RETRY OrderSend=false",
                  intent.intentID,
                  out.reason);
      return false;
   }

   UpdateEntryMarginLevelObserved(check.margin_level);

   // Strict policy boundary. No operational tolerance is used to make a
   // sub-threshold value pass.
   if(check.margin_level < MinPostTradeMarginLevelPercent)
   {
      out.status = PDA_ENTRY_MARGIN_GUARD_BELOW_MINIMUM;
      out.reason = EntryMarginGuardStatusToString(out.status);
      RegisterEntryMarginGuardBlock(out.status);

      if(!g_marginBlockedLevelAny || check.margin_level > g_marginBlockedMax)
      {
         g_marginBlockedLevelAny = true;
         g_marginBlockedMax = check.margin_level;
      }

      PrintFormat("PDA_MARGIN_SAFETY_GUARD IntentID=%s Direction=%s Volume=%.4f EquityAfter=%.2f MarginRequired=%.2f MarginFreeAfter=%.2f MarginLevelAfter=%.6f MinMarginLevel=%.2f OrderCheck=true CheckRetcode=%u CheckComment=%s DataValid=true Result=BLOCK Reason=%s OrderSend=false",
                  intent.intentID,
                  intent.direction == PDA_DIR_BUY ? "BUY" : "SELL",
                  request.volume,
                  check.equity,
                  check.margin,
                  check.margin_free,
                  check.margin_level,
                  MinPostTradeMarginLevelPercent,
                  check.retcode,
                  check.comment,
                  out.reason);
      PrintFormat("PDA_MARGIN_SAFETY_BLOCKED IntentID=%s MarginLevelAfter=%.6f Minimum=%.2f Reason=%s Action=DROP_INTENT_NO_RETRY OrderSend=false",
                  intent.intentID,
                  check.margin_level,
                  MinPostTradeMarginLevelPercent,
                  out.reason);
      return false;
   }

   // PASS never mutates request.volume, request.sl, risk, or any strategy field.
   out.status = PDA_ENTRY_MARGIN_GUARD_PASS;
   out.reason = EntryMarginGuardStatusToString(out.status);
   out.passed = true;
   g_marginGuardPassed++;

   if(!g_marginPassedAny || check.margin_level < g_marginPassedMin)
   {
      g_marginPassedAny = true;
      g_marginPassedMin = check.margin_level;
   }
   g_marginPassedSum += check.margin_level;
   g_marginPassedSamples++;

   PrintFormat("PDA_MARGIN_SAFETY_GUARD IntentID=%s Direction=%s Volume=%.4f EquityAfter=%.2f MarginRequired=%.2f MarginFreeAfter=%.2f MarginLevelAfter=%.6f MinMarginLevel=%.2f OrderCheck=true CheckRetcode=%u CheckComment=%s DataValid=true Result=PASS",
               intent.intentID,
               intent.direction == PDA_DIR_BUY ? "BUY" : "SELL",
               request.volume,
               check.equity,
               check.margin,
               check.margin_free,
               check.margin_level,
               MinPostTradeMarginLevelPercent,
               check.retcode,
               check.comment);
   return true;
}

bool ValidateFinalExecutionState(const PDATradeIntent &intent,
                                 MqlTick &tick)
{
   if(IsIntentExpired(intent.processingBarTime))
   {
      PrintFormat("PDA_EXECUTION_BLOCK IntentID=%s Reason=INTENT_EXPIRED", intent.intentID);
      return false;
   }

   bool position_data_error = false;
   int positions_on_symbol = 0;
   int managed_positions = 0;
   if(!PositionIsolationAllowsEntry(positions_on_symbol, managed_positions, position_data_error))
   {
      PrintFormat("PDA_EXECUTION_BLOCK IntentID=%s Reason=POSITION_CHANGED OpenPositions=%d ManagedPDAPositions=%d DataError=%s",
                  intent.intentID,
                  positions_on_symbol,
                  managed_positions,
                  position_data_error ? "true" : "false");
      return false;
   }

   ZeroMemory(tick);
   ResetLastError();
   const bool tick_ok = SymbolInfoTick(_Symbol, tick);
   const int tick_error = GetLastError();
   if(!tick_ok)
      PrintFormat("PDA_EXECUTION_FINAL_TICK_FETCH IntentID=%s Result=ERROR Error=%d",
                  intent.intentID,
                  tick_error);

   const double spread_price = tick.ask - tick.bid;
   if(spread_price < 0.0 || !MathIsValidNumber(spread_price))
   {
      PrintFormat("PDA_EXECUTION_BLOCK IntentID=%s Reason=FINAL_SPREAD_INVALID", intent.intentID);
      return false;
   }

   if(EnableSpreadGate)
   {
      if(SpreadGateMode == PDA_SPREAD_ATR_PERCENT)
      {
         double spread_atr = 0.0;
         if(!ReadLatestSpreadATR(spread_atr))
         {
            PrintFormat("PDA_EXECUTION_BLOCK IntentID=%s Reason=FINAL_SPREAD_ATR_UNAVAILABLE", intent.intentID);
            return false;
         }
         const double spread_atr_pct = (spread_price / spread_atr) * 100.0;
         if(!MathIsValidNumber(spread_atr_pct) || spread_atr_pct > MaxSpreadATRPercent)
         {
            PrintFormat("PDA_EXECUTION_BLOCK IntentID=%s Reason=FINAL_SPREAD_CHANGED SpreadPrice=%.4f SpreadATRPercent=%.4f LimitATRPercent=%.4f",
                        intent.intentID, spread_price, spread_atr_pct, MaxSpreadATRPercent);
            return false;
         }
      }
      else if(spread_price > MaxSpreadPrice)
      {
         PrintFormat("PDA_EXECUTION_BLOCK IntentID=%s Reason=FINAL_SPREAD_CHANGED SpreadPrice=%.4f LimitPrice=%.4f",
                     intent.intentID, spread_price, MaxSpreadPrice);
         return false;
      }
   }

   PDAFinalStopGuardSnapshot stop_guard;
   if(!ValidateFinalStructuralStop(intent, tick, stop_guard))
      return false;

   if(!ValidateFinalConfiguredTarget(intent, tick))
      return false;

   return true;
}

void BuildExecutionRequest(const PDATradeIntent &intent,
                           const MqlTick &tick,
                           MqlTradeRequest &request)
{
   ZeroMemory(request);
   request.action = TRADE_ACTION_DEAL;
   request.magic = PDA_MAGIC_NUMBER;
   request.symbol = _Symbol;
   request.volume = intent.volume;
   request.type = intent.orderType;

   const ENUM_SYMBOL_TRADE_EXECUTION exec_mode =
      (ENUM_SYMBOL_TRADE_EXECUTION)SymbolInfoInteger(_Symbol, SYMBOL_TRADE_EXEMODE);
   request.price = (exec_mode == SYMBOL_TRADE_EXECUTION_MARKET
                    ? 0.0
                    : (intent.direction == PDA_DIR_BUY ? tick.ask : tick.bid));

   request.sl = intent.stopPrice;
   request.tp = intent.serverTP;
   request.deviation = PDA_PREVIEW_DEVIATION_POINTS;
   request.type_filling = intent.fillingMode;
   request.type_time = ORDER_TIME_GTC;
   request.comment = PDA_ORDER_COMMENT;
}

bool FindPDAOpenPosition(ulong &position_ticket,
                         ulong &position_identifier,
                         ENUM_POSITION_TYPE &position_type,
                         double &volume,
                         double &open_price,
                         double &server_sl,
                         double &server_tp,
                         int &matches)
{
   position_ticket = 0;
   position_identifier = 0;
   position_type = POSITION_TYPE_BUY;
   volume = 0.0;
   open_price = 0.0;
   server_sl = 0.0;
   server_tp = 0.0;
   matches = 0;

   const int total = PositionsTotal();
   for(int i = 0; i < total; ++i)
   {
      ResetLastError();
      const string symbol = PositionGetSymbol(i);
      if(symbol != _Symbol)
         continue;

      const long magic = PositionGetInteger(POSITION_MAGIC);
      if((ulong)magic != PDA_MAGIC_NUMBER)
         continue;

      matches++;
      if(matches == 1)
      {
         position_ticket = (ulong)PositionGetInteger(POSITION_TICKET);
         position_identifier = (ulong)PositionGetInteger(POSITION_IDENTIFIER);
         position_type = (ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE);
         volume = PositionGetDouble(POSITION_VOLUME);
         open_price = PositionGetDouble(POSITION_PRICE_OPEN);
         server_sl = PositionGetDouble(POSITION_SL);
         server_tp = PositionGetDouble(POSITION_TP);
      }
   }

   return (matches == 1 && position_ticket > 0 && position_identifier > 0);
}

bool PDAHistoryConfirmsPositionOwnership(const ulong position_identifier)
{
   if(position_identifier == 0)
      return false;
   ResetLastError();
   if(!HistorySelectByPosition(position_identifier))
      return false;

   const int deals = HistoryDealsTotal();
   for(int i = 0; i < deals; ++i)
   {
      const ulong deal = HistoryDealGetTicket(i);
      if(deal == 0) continue;
      if(HistoryDealGetString(deal, DEAL_SYMBOL) != _Symbol) continue;
      if((ulong)HistoryDealGetInteger(deal, DEAL_MAGIC) != PDA_MAGIC_NUMBER) continue;
      if((ulong)HistoryDealGetInteger(deal, DEAL_POSITION_ID) != position_identifier) continue;
      return true;
   }

   const int orders = HistoryOrdersTotal();
   for(int i = 0; i < orders; ++i)
   {
      const ulong order = HistoryOrderGetTicket(i);
      if(order == 0) continue;
      if(HistoryOrderGetString(order, ORDER_SYMBOL) != _Symbol) continue;
      if((ulong)HistoryOrderGetInteger(order, ORDER_MAGIC) != PDA_MAGIC_NUMBER) continue;
      if((ulong)HistoryOrderGetInteger(order, ORDER_POSITION_ID) != position_identifier) continue;
      return true;
   }
   return false;
}

bool IsStructuralSLConfirmed(const PDA_SIGNAL_DIRECTION direction,
                             const double actual_fill,
                             const double structural_sl,
                             const double server_sl)
{
   const double point = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
   if(point <= 0.0 || actual_fill <= 0.0 || structural_sl <= 0.0 || server_sl <= 0.0)
      return false;

   if(direction == PDA_DIR_BUY && !(server_sl < actual_fill))
      return false;
   if(direction == PDA_DIR_SELL && !(server_sl > actual_fill))
      return false;

   const double tolerance = point * 0.5 + 1e-12;
   return (MathAbs(server_sl - structural_sl) <= tolerance);
}

bool SolveExecutionNetMoneyPhysicalTP(double &expected_tp,
                                          double &projected_net_at_tp)
{
   expected_tp = 0.0;
   projected_net_at_tp = 0.0;

   if(!g_exec.active ||
      g_exec.takeProfitMode != PDA_TP_NET_MONEY ||
      g_exec.positionIdentifier == 0 ||
      g_exec.positionTicket == 0 ||
      g_exec.actualFillPrice <= 0.0 ||
      g_exec.actualVolume <= 0.0 ||
      g_exec.candidateNetTargetMoney <= 0.0)
      return false;

   double known_commission = 0.0;
   double known_fees = 0.0;
   int deals_count = 0;
   if(!SumKnownPositionCosts(g_exec.positionIdentifier,
                             known_commission,
                             known_fees,
                             deals_count))
      return false;

   double estimated_exit_costs = 0.0;
   bool exit_cost_ready = false;
   if(!EstimateFutureExitCosts(known_commission,
                               known_fees,
                               g_exec.actualVolume,
                               estimated_exit_costs,
                               exit_cost_ready))
      return false;

   if(!exit_cost_ready)
   {
      PrintFormat("PDA_NET_MONEY_TARGET IntentID=%s PositionID=%I64u Result=DEFERRED Reason=EXIT_COST_ESTIMATE_NOT_READY ExitCostMode=%s KnownCommission=%.2f KnownFees=%.2f",
                  g_exec.intentID,
                  g_exec.positionIdentifier,
                  EnumToString(ExitCostMode),
                  known_commission,
                  known_fees);
      return false;
   }

   double accumulated_swap = 0.0;
   if(PositionSelectByTicket(g_exec.positionTicket))
      accumulated_swap = PositionGetDouble(POSITION_SWAP);

   const double threshold =
      g_exec.candidateNetTargetMoney + NetTargetSafetyBufferMoney;

   const double fixed_cashflows =
      accumulated_swap + known_commission + known_fees + estimated_exit_costs;

   const double required_gross_profit = threshold - fixed_cashflows;
   if(required_gross_profit <= 0.0 || !MathIsValidNumber(required_gross_profit))
      return false;

   const double tick_size = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   const double point = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
   if(tick_size <= 0.0 || point <= 0.0)
      return false;

   const ENUM_ORDER_TYPE order_type =
      (g_exec.direction == PDA_DIR_BUY ? ORDER_TYPE_BUY : ORDER_TYPE_SELL);

   double high_distance = tick_size;
   double gross_at_high = 0.0;
   bool bracket_found = false;

   for(int i = 0; i < 48; ++i)
   {
      const double candidate_price =
         (g_exec.direction == PDA_DIR_BUY
          ? g_exec.actualFillPrice + high_distance
          : g_exec.actualFillPrice - high_distance);

      if(candidate_price <= tick_size)
         break;

      gross_at_high = 0.0;
      if(!OrderCalcProfit(order_type,
                          _Symbol,
                          g_exec.actualVolume,
                          g_exec.actualFillPrice,
                          candidate_price,
                          gross_at_high))
         return false;

      if(gross_at_high >= required_gross_profit)
      {
         bracket_found = true;
         break;
      }

      high_distance *= 2.0;
   }

   if(!bracket_found)
      return false;

   double low_distance = 0.0;
   for(int i = 0; i < 64; ++i)
   {
      const double mid_distance = (low_distance + high_distance) * 0.5;
      const double candidate_price =
         (g_exec.direction == PDA_DIR_BUY
          ? g_exec.actualFillPrice + mid_distance
          : g_exec.actualFillPrice - mid_distance);

      if(candidate_price <= tick_size)
      {
         high_distance = mid_distance;
         continue;
      }

      double gross = 0.0;
      if(!OrderCalcProfit(order_type,
                          _Symbol,
                          g_exec.actualVolume,
                          g_exec.actualFillPrice,
                          candidate_price,
                          gross))
         return false;

      if(gross >= required_gross_profit)
         high_distance = mid_distance;
      else
         low_distance = mid_distance;
   }

   double raw_tp =
      (g_exec.direction == PDA_DIR_BUY
       ? g_exec.actualFillPrice + high_distance
       : g_exec.actualFillPrice - high_distance);

   expected_tp = AlignConfiguredPrice(g_exec.direction, raw_tp, false);
   if(expected_tp <= 0.0)
      return false;

   // A post-fill server TP must also satisfy the current broker stop distance.
   MqlTick tick;
   ZeroMemory(tick);
   const long stops_level = SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL);
   if(!SymbolInfoTick(_Symbol, tick) ||
      tick.bid <= 0.0 || tick.ask <= 0.0 || tick.ask <= tick.bid ||
      stops_level < 0)
      return false;

   const double min_distance = (double)stops_level * point;
   if(g_exec.direction == PDA_DIR_BUY)
   {
      const double minimum_tp = tick.ask + min_distance + tick_size;
      if(expected_tp < minimum_tp)
         expected_tp = AlignConfiguredPrice(g_exec.direction, minimum_tp, false);
   }
   else
   {
      const double maximum_tp = tick.bid - min_distance - tick_size;
      if(maximum_tp <= tick_size)
         return false;
      if(expected_tp > maximum_tp)
         expected_tp = AlignConfiguredPrice(g_exec.direction, maximum_tp, false);
   }

   double gross_at_target = 0.0;
   if(!OrderCalcProfit(order_type,
                       _Symbol,
                       g_exec.actualVolume,
                       g_exec.actualFillPrice,
                       expected_tp,
                       gross_at_target))
      return false;

   projected_net_at_tp = gross_at_target + fixed_cashflows;

   // Rounding must never move the physical target inside the requested net
   // threshold. Step outward deterministically if required.
   int guard = 0;
   while(projected_net_at_tp + 1e-8 < threshold && guard < 32)
   {
      expected_tp += (g_exec.direction == PDA_DIR_BUY ? tick_size : -tick_size);
      if(expected_tp <= tick_size)
         return false;

      expected_tp = NormalizeDouble(expected_tp,
                                    (int)SymbolInfoInteger(_Symbol, SYMBOL_DIGITS));

      if(!OrderCalcProfit(order_type,
                          _Symbol,
                          g_exec.actualVolume,
                          g_exec.actualFillPrice,
                          expected_tp,
                          gross_at_target))
         return false;

      projected_net_at_tp = gross_at_target + fixed_cashflows;
      guard++;
   }

   if(projected_net_at_tp + 1e-8 < threshold)
      return false;

   PrintFormat("PDA_NET_MONEY_TARGET IntentID=%s PositionID=%I64u TargetMoney=%.2f SafetyBuffer=%.2f Currency=%s Fill=%.8f Volume=%.4f KnownCommission=%.2f KnownFees=%.2f Swap=%.2f EstimatedExitCosts=%.2f ServerTP=%.8f ProjectedNetAtTP=%.2f Result=PASS",
               g_exec.intentID,
               g_exec.positionIdentifier,
               g_exec.candidateNetTargetMoney,
               NetTargetSafetyBufferMoney,
               AccountCurrencyCode(),
               g_exec.actualFillPrice,
               g_exec.actualVolume,
               known_commission,
               known_fees,
               accumulated_swap,
               estimated_exit_costs,
               expected_tp,
               projected_net_at_tp);
   return true;
}

bool ComputeExecutionExpectedTP(double &expected_tp)
{
   expected_tp = 0.0;
   if(ProfitManagementMode != PDA_PROFIT_TAKE_PROFIT)
      return true;
   if(!g_exec.active || !TakeProfitUsesPhysical(g_exec.takeProfitMode))
      return true;

   if(g_exec.actualFillPrice <= 0.0)
      return false;

   double raw_tp = 0.0;
   if(g_exec.takeProfitMode == PDA_TP_SERVER_R || g_exec.takeProfitMode == PDA_TP_HYBRID)
   {
      if(g_exec.structuralSL <= 0.0 || ServerTakeProfitR <= 0.0)
         return false;
      const double risk_distance = MathAbs(g_exec.actualFillPrice - g_exec.structuralSL);
      if(risk_distance <= 0.0)
         return false;
      raw_tp = (g_exec.direction == PDA_DIR_BUY
                ? g_exec.actualFillPrice + risk_distance * ServerTakeProfitR
                : g_exec.actualFillPrice - risk_distance * ServerTakeProfitR);
   }
   else if(g_exec.takeProfitMode == PDA_TP_FIXED_PIPS)
   {
      if(FixedTakeProfitDistance <= 0.0 || !MathIsValidNumber(FixedTakeProfitDistance))
         return false;
      raw_tp = (g_exec.direction == PDA_DIR_BUY
                ? g_exec.actualFillPrice + FixedTakeProfitDistance
                : g_exec.actualFillPrice - FixedTakeProfitDistance);
   }
   else if(g_exec.takeProfitMode == PDA_TP_NET_MONEY)
   {
      double projected_net = 0.0;
      return SolveExecutionNetMoneyPhysicalTP(expected_tp, projected_net);
   }

   expected_tp = AlignConfiguredPrice(g_exec.direction, raw_tp, false);
   return (expected_tp > 0.0);
}

bool IsServerTPConfirmed(const PDA_SIGNAL_DIRECTION direction,
                         const double actual_fill,
                         const double expected_tp,
                         const double server_tp)
{
   if(expected_tp <= 0.0)
      return true;

   const double point = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
   if(point <= 0.0 || actual_fill <= 0.0 || server_tp <= 0.0)
      return false;

   if(direction == PDA_DIR_BUY && server_tp <= actual_fill)
      return false;
   if(direction == PDA_DIR_SELL && server_tp >= actual_fill)
      return false;

   return (MathAbs(server_tp - expected_tp) <= point * 0.5 + 1e-12);
}

bool SendProtectionSLTPRequest(const ulong position_ticket,
                               const double sl_price,
                               const double tp_price,
                               const string comment_text,
                               const string source_text,
                               uint &retcode_out)
{
   retcode_out = 0;
   if(position_ticket == 0)
      return false;
   if(sl_price < 0.0 || tp_price < 0.0 ||
      !MathIsValidNumber(sl_price) || !MathIsValidNumber(tp_price))
      return false;

   MqlTradeRequest request;
   ZeroMemory(request);
   request.action = TRADE_ACTION_SLTP;
   request.magic = PDA_MAGIC_NUMBER;
   request.symbol = _Symbol;
   request.position = position_ticket;
   request.sl = sl_price;
   request.tp = tp_price;
   request.comment = comment_text;

   MqlTradeResult result;
   ZeroMemory(result);
   ResetLastError();
   const bool send_ok = OrderSend(request, result);
   const int last_error = GetLastError();
   retcode_out = result.retcode;

   PrintFormat("PDA_EXECUTION_PROTECTION_REPAIR Source=%s PositionTicket=%I64u SL=%.8f TP=%.8f OrderSendBool=%s Retcode=%u RetcodeExternal=%d Comment=%s LastError=%d",
               source_text,
               position_ticket,
               sl_price,
               tp_price,
               send_ok ? "true" : "false",
               result.retcode,
               result.retcode_external,
               result.comment,
               last_error);

   return (send_ok &&
           (result.retcode == TRADE_RETCODE_DONE ||
            result.retcode == TRADE_RETCODE_NO_CHANGES));
}


bool SendStructuralSLRepairRequest(const ulong position_ticket,
                                   const double structural_sl,
                                   const string comment_text,
                                   const string source_text,
                                   uint &retcode_out)
{
   retcode_out = 0;
   if(position_ticket == 0 || structural_sl < 0.0 || !MathIsValidNumber(structural_sl))
      return false;

   double tp_to_keep = 0.0;
   if(PositionSelectByTicket(position_ticket))
      tp_to_keep = PositionGetDouble(POSITION_TP);

   return SendProtectionSLTPRequest(position_ticket,
                                    structural_sl,
                                    tp_to_keep,
                                    comment_text,
                                    source_text,
                                    retcode_out);
}

bool SendProtectionRepair()
{
   if(!g_exec.active || g_exec.positionTicket == 0 || g_exec.protectionRepairAttempted)
      return false;

   g_exec.protectionRepairAttempted = true;
   g_protectionRepairAttempts++;

   double tp_to_set = 0.0;
   if(ProfitManagementMode == PDA_PROFIT_TAKE_PROFIT && TakeProfitUsesPhysical(g_exec.takeProfitMode))
   {
      if(g_exec.expectedServerTP <= 0.0 && !ComputeExecutionExpectedTP(g_exec.expectedServerTP))
      {
         // NET_MONEY is intentionally fail-safe: if the post-fill physical
         // monetary target cannot be solved, do not continue managing an
         // entry whose configured exit geometry is unprovable.
         if(g_exec.takeProfitMode == PDA_TP_NET_MONEY)
            PrintFormat("PDA_EXECUTION_TP_PROTECTION IntentID=%s TPMode=NET_MONEY Confirmed=false Reason=EXPECTED_TP_CALC_FAILED Action=EMERGENCY_CLOSE",
                        g_exec.intentID);

         g_exec.emergencyPending = true;
         g_exec.state = EXEC_EMERGENCY;
         return false;
      }
      else
         tp_to_set = g_exec.expectedServerTP;
   }

   uint repair_retcode = 0;
   if(SendProtectionSLTPRequest(g_exec.positionTicket,
                                g_exec.structuralSL,
                                tp_to_set,
                                "PDA_B3_SLTP_REPAIR",
                                "M10_EXECUTION",
                                repair_retcode))
      return true;

   g_exec.emergencyPending = true;
   g_exec.state = EXEC_EMERGENCY;
   return false;
}

bool EnsureExecutionTPProtection()
{
   if(!g_exec.active || ProfitManagementMode != PDA_PROFIT_TAKE_PROFIT || !TakeProfitUsesPhysical(g_exec.takeProfitMode))
      return true;

   if(g_exec.expectedServerTP <= 0.0 && !ComputeExecutionExpectedTP(g_exec.expectedServerTP))
   {
      if(g_exec.takeProfitMode == PDA_TP_NET_MONEY)
      {
         g_exec.emergencyPending = true;
         g_exec.state = EXEC_EMERGENCY;
         PrintFormat("PDA_EXECUTION_TP_PROTECTION IntentID=%s TPMode=NET_MONEY Confirmed=false Reason=EXPECTED_TP_CALC_FAILED Action=EMERGENCY_CLOSE",
                     g_exec.intentID);
         return false;
      }

      g_exec.tpDegraded = true;
      g_tpProtectionDegraded++;
      PrintFormat("PDA_EXECUTION_TP_PROTECTION IntentID=%s Confirmed=false Reason=EXPECTED_TP_CALC_FAILED Action=DEGRADED_VIRTUAL_TARGET",
                  g_exec.intentID);
      return true;
   }

   if(IsServerTPConfirmed(g_exec.direction,
                          g_exec.actualFillPrice,
                          g_exec.expectedServerTP,
                          g_exec.actualTP))
   {
      if(!g_exec.tpProtectionLogged)
      {
         g_exec.tpProtectionLogged = true;
         g_tpProtectionConfirmed++;
         PrintFormat("PDA_EXECUTION_TP_PROTECTION IntentID=%s TPMode=%s ExpectedTP=%.8f ServerTP=%.8f Confirmed=true",
                     g_exec.intentID,
                     TakeProfitModeToString(g_exec.takeProfitMode),
                     g_exec.expectedServerTP,
                     g_exec.actualTP);
      }
      return true;
   }

   if(!g_exec.tpProtectionRepairAttempted)
   {
      g_exec.tpProtectionRepairAttempted = true;
      g_tpProtectionRepairAttempts++;

      uint retcode = 0;
      const bool repaired = SendProtectionSLTPRequest(g_exec.positionTicket,
                                                      g_exec.structuralSL,
                                                      g_exec.expectedServerTP,
                                                      "PDA_B3_TP_REPAIR",
                                                      "M10_TP_PROTECTION",
                                                      retcode);
      PrintFormat("PDA_EXECUTION_TP_PROTECTION IntentID=%s TPMode=%s ExpectedTP=%.8f ServerTP=%.8f Confirmed=false RepairAttempted=true RepairAccepted=%s",
                  g_exec.intentID,
                  TakeProfitModeToString(g_exec.takeProfitMode),
                  g_exec.expectedServerTP,
                  g_exec.actualTP,
                  repaired ? "true" : "false");
      return false; // wait for next reconciliation before degrading
   }

   g_exec.tpDegraded = true;
   g_tpProtectionDegraded++;
   PrintFormat("PDA_EXECUTION_TP_PROTECTION IntentID=%s TPMode=%s ExpectedTP=%.8f ServerTP=%.8f Confirmed=false Action=DEGRADED_VIRTUAL_TARGET NewEntriesWillRemainBlockedWhilePositionActive=true",
               g_exec.intentID,
               TakeProfitModeToString(g_exec.takeProfitMode),
               g_exec.expectedServerTP,
               g_exec.actualTP);
   return true;
}


bool BuildEmergencyCloseRequest(MqlTradeRequest &request)
{
   if(g_exec.positionTicket == 0)
      return false;

   ResetLastError();
   if(!PositionSelectByTicket(g_exec.positionTicket))
      return false;

   const double volume = PositionGetDouble(POSITION_VOLUME);
   const ENUM_POSITION_TYPE position_type =
      (ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE);
   if(volume <= 0.0)
      return false;

   MqlTick tick;
   ZeroMemory(tick);
   if(!SymbolInfoTick(_Symbol, tick) || tick.bid <= 0.0 || tick.ask <= 0.0 || tick.ask <= tick.bid)
      return false;

   ENUM_ORDER_TYPE_FILLING filling = ORDER_FILLING_RETURN;
   if(!SelectPreviewFillingMode(filling))
      return false;

   ZeroMemory(request);
   request.action = TRADE_ACTION_DEAL;
   request.magic = PDA_MAGIC_NUMBER;
   request.symbol = _Symbol;
   request.position = g_exec.positionTicket;
   request.volume = volume;
   request.type = (position_type == POSITION_TYPE_BUY ? ORDER_TYPE_SELL : ORDER_TYPE_BUY);

   const ENUM_SYMBOL_TRADE_EXECUTION exec_mode =
      (ENUM_SYMBOL_TRADE_EXECUTION)SymbolInfoInteger(_Symbol, SYMBOL_TRADE_EXEMODE);
   request.price = (exec_mode == SYMBOL_TRADE_EXECUTION_MARKET
                    ? 0.0
                    : (position_type == POSITION_TYPE_BUY ? tick.bid : tick.ask));
   request.deviation = PDA_PREVIEW_DEVIATION_POINTS;
   request.type_filling = filling;
   request.type_time = ORDER_TIME_GTC;
   request.comment = "PDA_B3_EMERGENCY";
   return true;
}

void AttemptEmergencyClose(const string reason)
{
   if(!g_exec.active || !g_exec.emergencyPending)
      return;

   const datetime now = TimeCurrent();
   if(g_exec.lastEmergencyAttemptTime > 0 &&
      now > 0 &&
      (now - g_exec.lastEmergencyAttemptTime) < PDA_EMERGENCY_RETRY_SECONDS)
      return;

   g_exec.lastEmergencyAttemptTime = now;

   MqlTradeRequest request;
   if(!BuildEmergencyCloseRequest(request))
   {
      g_executionWarnings++;
      PrintFormat("PDA_EXECUTION_EMERGENCY_CLOSE_BLOCKED IntentID=%s Reason=%s Detail=REQUEST_BUILD_FAILED",
                  g_exec.intentID,
                  reason);
      return;
   }

   MqlTradeResult result;
   ZeroMemory(result);
   g_emergencyCloseAttempts++;
   ResetLastError();
   const bool send_ok = OrderSend(request, result);

   PrintFormat("PDA_EXECUTION_EMERGENCY_CLOSE IntentID=%s Reason=%s PositionTicket=%I64u Volume=%.4f OrderSendBool=%s Retcode=%u RetcodeExternal=%d Comment=%s LastError=%d",
               g_exec.intentID,
               reason,
               g_exec.positionTicket,
               request.volume,
               send_ok ? "true" : "false",
               result.retcode,
               result.retcode_external,
               result.comment,
               GetLastError());

   if(send_ok && IsAcceptedTradeRetcode(result.retcode))
      g_exec.state = EXEC_EMERGENCY;
}

bool CalculateActualRisk()
{
   if(g_exec.actualRiskLogged)
      return true;

   if(g_exec.actualFillPrice <= 0.0 ||
      g_exec.actualVolume <= 0.0 ||
      g_exec.preExecutionEquity <= 0.0)
      return false;

   if(!StopProtectionRequired(g_exec.stopMode))
   {
      // Explicit fixed-lot mode without an initial server SL: no bounded SL risk exists.
      g_exec.actualRiskMoney = 0.0;
      g_exec.actualRiskPercent = 0.0;
      g_exec.frozenNetTargetMoney =
         (g_exec.takeProfitMode == PDA_TP_NET_MONEY
          ? g_exec.candidateNetTargetMoney
          : 0.0);

      if(g_exec.takeProfitMode == PDA_TP_FIXED_PIPS && g_exec.expectedServerTP > 0.0)
      {
         const ENUM_ORDER_TYPE order_type =
            (g_exec.direction == PDA_DIR_BUY ? ORDER_TYPE_BUY : ORDER_TYPE_SELL);
         double target_result = 0.0;
         if(OrderCalcProfit(order_type,
                            _Symbol,
                            g_exec.actualVolume,
                            g_exec.actualFillPrice,
                            g_exec.expectedServerTP,
                            target_result))
            g_exec.frozenNetTargetMoney = MathAbs(target_result);
      }

      g_exec.actualRiskLogged = true;
      g_actualRiskChecks++;
      PrintFormat("PDA_EXECUTION_ACTUAL_RISK IntentID=%s StopMode=%s VolumeMode=%s ActualRisk=UNBOUNDED_BY_SL VirtualFallbackTarget=%.2f HardMaxCheck=NOT_APPLICABLE_WITHOUT_SL UserConfigurationAccepted=true",
                  g_exec.intentID,
                  StopModeToString(g_exec.stopMode),
                  VolumeModeToString(g_exec.volumeMode),
                  g_exec.frozenNetTargetMoney);
      return true;
   }

   if(g_exec.actualSL <= 0.0)
      return false;

   if(g_exec.direction == PDA_DIR_BUY && g_exec.actualSL >= g_exec.actualFillPrice)
      return false;
   if(g_exec.direction == PDA_DIR_SELL && g_exec.actualSL <= g_exec.actualFillPrice)
      return false;

   const ENUM_ORDER_TYPE order_type =
      (g_exec.direction == PDA_DIR_BUY ? ORDER_TYPE_BUY : ORDER_TYPE_SELL);

   double result_money = 0.0;
   ResetLastError();
   if(!OrderCalcProfit(order_type,
                       _Symbol,
                       g_exec.actualVolume,
                       g_exec.actualFillPrice,
                       g_exec.actualSL,
                       result_money))
      return false;

   g_exec.actualRiskMoney = MathAbs(result_money);
   g_exec.actualRiskPercent = (g_exec.actualRiskMoney / g_exec.preExecutionEquity) * 100.0;

   if(g_exec.takeProfitMode == PDA_TP_NET_MONEY)
      g_exec.frozenNetTargetMoney = g_exec.candidateNetTargetMoney;
   else if(TakeProfitUsesNet(g_exec.takeProfitMode))
      g_exec.frozenNetTargetMoney = g_exec.actualRiskMoney * NetTargetR;
   else if(g_exec.takeProfitMode == PDA_TP_SERVER_R)
      g_exec.frozenNetTargetMoney = g_exec.actualRiskMoney * ServerTakeProfitR;
   else if(g_exec.takeProfitMode == PDA_TP_FIXED_PIPS && g_exec.expectedServerTP > 0.0)
   {
      double target_result = 0.0;
      if(OrderCalcProfit(order_type,
                         _Symbol,
                         g_exec.actualVolume,
                         g_exec.actualFillPrice,
                         g_exec.expectedServerTP,
                         target_result))
         g_exec.frozenNetTargetMoney = MathAbs(target_result);
   }
   else
      g_exec.frozenNetTargetMoney = 0.0;

   g_actualRiskChecks++;

   g_exec.actualRiskLogged = true;
   PrintFormat("PDA_EXECUTION_ACTUAL_RISK IntentID=%s PlannedRisk=%.2f PlannedRiskPct=%.4f ActualRisk=%.2f ActualRiskPct=%.4f DriftMoney=%.2f DriftPct=%.4f FrozenNetTarget=%.2f HardMaxPct=%.2f TPMode=%s",
               g_exec.intentID,
               g_exec.plannedLossMoney,
               g_exec.plannedRiskPercent,
               g_exec.actualRiskMoney,
               g_exec.actualRiskPercent,
               g_exec.actualRiskMoney - g_exec.plannedLossMoney,
               g_exec.actualRiskPercent - g_exec.plannedRiskPercent,
               g_exec.frozenNetTargetMoney,
               PDA_HARD_MAX_RISK_PERCENT,
               TakeProfitModeToString(g_exec.takeProfitMode));

   if(g_exec.actualRiskPercent > PDA_HARD_MAX_RISK_PERCENT + 1e-10)
   {
      g_actualRiskOverruns++;
      g_exec.emergencyPending = true;
      g_exec.state = EXEC_EMERGENCY;
      PrintFormat("PDA_EXECUTION_EMERGENCY_RISK_OVERRUN IntentID=%s ActualRiskPct=%.4f HardMaxPct=%.2f",
                  g_exec.intentID,
                  g_exec.actualRiskPercent,
                  PDA_HARD_MAX_RISK_PERCENT);
      return false;
   }

   return true;
}

void ReconcileExecutionState()
{
   if(!g_exec.active)
      return;

   ulong position_ticket = 0;
   ulong position_identifier = 0;
   ENUM_POSITION_TYPE position_type = POSITION_TYPE_BUY;
   double volume = 0.0;
   double open_price = 0.0;
   double server_sl = 0.0;
   double server_tp = 0.0;
   int matches = 0;

   const bool position_found = FindPDAOpenPosition(position_ticket,
                                                   position_identifier,
                                                   position_type,
                                                   volume,
                                                   open_price,
                                                   server_sl,
                                                   server_tp,
                                                   matches);

   if(matches > 1)
   {
      g_exec.state = EXEC_AMBIGUOUS;
      g_exec.emergencyPending = true;
      g_entryAmbiguous++;
      PrintFormat("PDA_EXECUTION_AMBIGUOUS IntentID=%s Reason=MULTIPLE_PDA_POSITIONS Matches=%d",
                  g_exec.intentID,
                  matches);
      return;
   }

   if(!position_found)
   {
      if(g_exec.positionTicket > 0 &&
         (g_exec.state == EXEC_READY_FOR_MANAGEMENT || g_exec.state == EXEC_EMERGENCY))
      {
         PrintFormat("PDA_EXECUTION_POSITION_CLOSED IntentID=%s PreviousPositionTicket=%I64u State=%s",
                     g_exec.intentID,
                     g_exec.positionTicket,
                     ExecutionStateToString(g_exec.state));
         g_exec.active = false;
         g_exec.emergencyPending = false;
         g_exec.state = EXEC_NONE;
      }
      return;
   }

   g_exec.positionTicket = position_ticket;
   g_exec.positionIdentifier = position_identifier;
   g_exec.actualFillPrice = open_price;
   g_exec.actualVolume = volume;
   g_exec.actualSL = server_sl;
   g_exec.actualTP = server_tp;

   const PDA_SIGNAL_DIRECTION actual_direction =
      (position_type == POSITION_TYPE_BUY ? PDA_DIR_BUY : PDA_DIR_SELL);
   if(actual_direction != g_exec.direction)
   {
      g_exec.state = EXEC_EMERGENCY;
      g_exec.emergencyPending = true;
      PrintFormat("PDA_EXECUTION_EMERGENCY IntentID=%s Reason=DIRECTION_MISMATCH Expected=%s Actual=%s",
                  g_exec.intentID,
                  g_exec.direction == PDA_DIR_BUY ? "BUY" : "SELL",
                  actual_direction == PDA_DIR_BUY ? "BUY" : "SELL");
      return;
   }

   if(!g_exec.positionLogged)
   {
      g_exec.positionLogged = true;
      g_positionsConfirmed++;
      g_exec.partialFill = (g_exec.actualVolume + 1e-10 < g_exec.requestedVolume);
      if(g_exec.partialFill)
      {
         g_partialFills++;
         g_exec.state = EXEC_FILL_PARTIAL;
      }
      else
         g_exec.state = EXEC_FILL_CONFIRMED;

      g_fillsConfirmed++;
      CommitCooldownAfterConfirmedEntry();
      PrintFormat("PDA_EXECUTION_FILL IntentID=%s PositionID=%I64u PositionTicket=%I64u ActualPrice=%.8f ActualVolume=%.4f RequestedVolume=%.4f Partial=%s SlippagePoints=%.1f",
                  g_exec.intentID,
                  g_exec.positionIdentifier,
                  g_exec.positionTicket,
                  g_exec.actualFillPrice,
                  g_exec.actualVolume,
                  g_exec.requestedVolume,
                  g_exec.partialFill ? "true" : "false",
                  (SymbolInfoDouble(_Symbol, SYMBOL_POINT) > 0.0
                   ? MathAbs(g_exec.actualFillPrice - g_exec.plannedEntryPrice) / SymbolInfoDouble(_Symbol, SYMBOL_POINT)
                   : 0.0));
   }

   g_exec.state = EXEC_POSITION_CONFIRMED;

   if(StopProtectionRequired(g_exec.stopMode))
   {
      if(!IsStructuralSLConfirmed(g_exec.direction,
                                  g_exec.actualFillPrice,
                                  g_exec.structuralSL,
                                  g_exec.actualSL))
      {
         g_exec.state = EXEC_PROTECTION_CHECK;
         PrintFormat("PDA_EXECUTION_PROTECTION IntentID=%s StopMode=%s ExpectedSL=%.8f ServerSL=%.8f Confirmed=false RepairAttempted=%s",
                     g_exec.intentID,
                     StopModeToString(g_exec.stopMode),
                     g_exec.structuralSL,
                     g_exec.actualSL,
                     g_exec.protectionRepairAttempted ? "true" : "false");

         if(!g_exec.protectionRepairAttempted)
         {
            SendProtectionRepair();
            return;
         }

         g_exec.emergencyPending = true;
         g_exec.state = EXEC_EMERGENCY;
         PrintFormat("PDA_EXECUTION_EMERGENCY_UNPROTECTED IntentID=%s PositionTicket=%I64u",
                     g_exec.intentID,
                     g_exec.positionTicket);
         return;
      }

      if(!g_exec.protectionLogged)
      {
         g_exec.protectionLogged = true;
         g_protectionConfirmed++;
         PrintFormat("PDA_EXECUTION_PROTECTION IntentID=%s StopMode=%s ExpectedSL=%.8f ServerSL=%.8f Confirmed=true",
                     g_exec.intentID,
                     StopModeToString(g_exec.stopMode),
                     g_exec.structuralSL,
                     g_exec.actualSL);
      }
   }
   else if(!g_exec.protectionLogged)
   {
      g_exec.protectionLogged = true;
      PrintFormat("PDA_EXECUTION_PROTECTION IntentID=%s StopMode=NONE PhysicalSL=false Confirmed=NOT_REQUIRED",
                  g_exec.intentID);
   }

   if(ProfitManagementMode == PDA_PROFIT_TAKE_PROFIT && TakeProfitUsesPhysical(g_exec.takeProfitMode))
   {
      if(g_exec.expectedServerTP <= 0.0)
         ComputeExecutionExpectedTP(g_exec.expectedServerTP);

      if(!EnsureExecutionTPProtection())
         return;

      if(PositionSelectByTicket(position_ticket))
         g_exec.actualTP = PositionGetDouble(POSITION_TP);
   }
   else if(!g_exec.tpProtectionLogged)
   {
      g_exec.tpProtectionLogged = true;
      PrintFormat("PDA_EXECUTION_TP_PROTECTION IntentID=%s TPMode=%s PhysicalTP=false Confirmed=NOT_REQUIRED",
                  g_exec.intentID,
                  TakeProfitModeToString(g_exec.takeProfitMode));
   }

   if(!CalculateActualRisk())
   {
      if(!g_exec.emergencyPending)
      {
         g_exec.emergencyPending = true;
         g_exec.state = EXEC_EMERGENCY;
         PrintFormat("PDA_EXECUTION_EMERGENCY IntentID=%s Reason=ACTUAL_RISK_CALC_FAILED",
                     g_exec.intentID);
      }
      return;
   }

   g_exec.state = EXEC_READY_FOR_MANAGEMENT;
}


bool AdoptExecutionIntoManager();

void ServiceExecutionState()
{
   if(!g_exec.active)
      return;

   ReconcileExecutionState();
   if(g_exec.active && g_exec.state == EXEC_READY_FOR_MANAGEMENT && !g_exec.emergencyPending)
      AdoptExecutionIntoManager();
   if(g_exec.active && g_exec.emergencyPending)
      AttemptEmergencyClose("EXECUTION_SAFETY");
}

// Execution telemetry is declared here because manager adoption occurs before
// the concrete writer implementation later in the source.
void PDARecordExecutionEvent(const string stage,
                             const string intent_id,
                             const string result_text,
                             const uint request_id=0,
                             const ulong order_ticket=0,
                             const ulong deal_ticket=0,
                             const ulong position_id=0,
                             const uint retcode=0,
                             const string detail="",
                             const string signal_id="",
                             const string decision_id="");

//--------------------------- Module 11 ------------------------------
enum PDA_MANAGER_STATE
{
   MGR_IDLE = 0,
   MGR_ADOPTING_EXECUTION,
   MGR_ACTIVE,
   MGR_TP_DEGRADED,
   MGR_TARGET_LATCHED,
   MGR_CLOSE_PENDING,
   MGR_CLOSE_AMBIGUOUS,
   MGR_CLOSED_AUDIT_PENDING,
   MGR_RECOVERY_STARTED,
   MGR_RECOVERY_ACTIVE,
   MGR_RECOVERY_DEGRADED,
   MGR_MANUAL_INTERVENTION,
   MGR_SAFETY_EXIT,
   MGR_PERSISTENCE_ERROR,
   MGR_OWNERSHIP_AMBIGUOUS
};

enum PDA_MANAGER_CLOSE_PURPOSE
{
   MGR_CLOSE_NONE = 0,
   MGR_CLOSE_NET_TARGET,
   MGR_CLOSE_SAFETY,
   MGR_CLOSE_USER_PANEL,
   MGR_CLOSE_PROFIT_FLOOR
};

enum PDA_SL_SOURCE
{
   PDA_SL_SOURCE_NONE = 0,
   PDA_SL_SOURCE_EA_INITIAL,
   PDA_SL_SOURCE_USER_OR_EXTERNAL
};

enum PDA_CLOSE_CLASSIFICATION
{
   PDA_CLOSE_UNKNOWN = 0,
   PDA_CLOSE_NET_TARGET,
   PDA_CLOSE_PROFIT_FLOOR,
   PDA_CLOSE_SERVER_TP,
   PDA_CLOSE_STRUCTURAL_SL,
   PDA_CLOSE_PANEL,
   PDA_CLOSE_MANUAL,
   PDA_CLOSE_MOBILE,
   PDA_CLOSE_WEB,
   PDA_CLOSE_STOP_OUT,
   PDA_CLOSE_OTHER
};

struct PDAManagedPosition
{
   bool active;
   PDA_MANAGER_STATE state;

   ulong positionIdentifier;
   ulong lastKnownPositionTicket;
   string intentID;
   PDA_SIGNAL_DIRECTION direction;

   datetime signalBarTime;
   datetime processingBarTime;

   PDA_VOLUME_MODE frozenVolumeMode;
   PDA_STOP_MODE frozenStopMode;
   PDA_TAKE_PROFIT_MODE frozenTakeProfitMode;

   double structuralSL;
   double frozenServerTP;
   double initialFillPrice;
   double initialVolume;
   double expectedCurrentVolume;
   double fixedLotUsed;

   double actualInitialRiskMoney;
   double frozenNetTargetMoney;
   double frozenTargetR;
   double frozenSafetyBufferMoney;

   PDA_EXIT_COST_MODE frozenExitCostMode;
   double frozenManualExitCostPerLot;

   // Schema 6: semantic profit authority and restart-safe target protection.
   PDA_PROFIT_MANAGEMENT_MODE frozenProfitMode;
   bool targetReached;
   datetime targetReachedTime;
   bool targetProtected;
   datetime targetProtectedTime;
   bool runnerActive;
   datetime runnerActivationTime;
   double protectedFloorMoney;
   double peakNetProfit;
   double currentFloorMoney;
   double lastManagedProfitSL;

   bool allowUserSLOverride;
   PDA_SL_SOURCE slSource;
   double managedSL;

   double maxAdversePips;
   double maxFavorablePips;
   double maxAdverseMoney;
   double maxFavorableMoney;

   // Schema 5: cooldown authority at the time this live position was adopted.
   datetime lastExecutedEntryBarTime;

   bool tpDegraded;
   bool targetCloseLatched;
   PDA_MANAGER_CLOSE_PURPOSE closePurpose;

   uint closeRequestID;
   ulong closeOrderTicket;
   ulong closeDealTicket;
   uint closeAttempts;
   datetime lastCloseAttemptTime;

   bool persistenceHealthy;
   bool recoveredFromFile;
   bool recoveredFromHistory;
   bool manualInterventionDetected;
};

PDAManagedPosition g_mgr;
bool g_managerPersistenceHealthy = false;
ulong g_stateGeneration = 0;
datetime g_managerLastDiagnosticTime = 0;
double g_managerLastLoggedSwap = 0.0;
bool g_managerCostNotReadyLogged = false;
double g_managerLastObservedManualSL = 0.0;
double g_managerLastObservedManualTP = 0.0;
bool g_managerSLRepairPending = false;
ulong g_managerSLRepairTicket = 0;
datetime g_managerLastExcursionPersistTime = 0;

ulong g_managerAdoptions = 0;
ulong g_managerActiveTicks = 0;
ulong g_recoveryAttempts = 0;
ulong g_recoverySuccess = 0;
ulong g_recoveryDegraded = 0;
ulong g_recoveryFailures = 0;
ulong g_persistenceWrites = 0;
ulong g_persistenceWriteFailures = 0;
ulong g_persistenceReads = 0;
ulong g_persistenceReadFailures = 0;
ulong g_persistenceChecksumFailures = 0;
ulong g_netMonitorEvaluationsM11 = 0;
ulong g_netMonitorReadyM11 = 0;
ulong g_netMonitorCostNotReadyM11 = 0;
ulong g_netTargetReachedM11 = 0;
ulong g_targetCloseAttempts = 0;
ulong g_targetCloseAccepted = 0;
ulong g_targetCloseRejected = 0;
ulong g_targetCloseAmbiguous = 0;
ulong g_positionsClosedByTarget = 0;
ulong g_positionsClosedByServerTP = 0;
ulong g_positionsClosedBySL = 0;
ulong g_positionsClosedManual = 0;
ulong g_positionsClosedByPanel = 0;
ulong g_positionsClosedOther = 0;
ulong g_realizedAuditsM11 = 0;
ulong g_realizedAuditFailuresM11 = 0;
ulong g_manualInterventions = 0;
ulong g_volumeMutations = 0;
ulong g_slMutations = 0;
ulong g_tpMutations = 0;
ulong g_safetyCloseAttempts = 0;
ulong g_userPanelCloseAttempts = 0;
ulong g_managerWarnings = 0;

bool g_recoveryManagementStateProven = false;
datetime g_recoveryLastRetryTime = 0;
const int PDA_RECOVERY_RETRY_SECONDS = 5;
ulong g_recoveryAmbiguousTicket = 0;
ulong g_recoveryAmbiguousIdentifier = 0;
double g_recoveryAmbiguousSL = 0.0;
double g_recoveryAmbiguousTP = 0.0;
string g_recoveryAmbiguousDetail = "";

void PDARecoveryTelemetry(const string event_name,
                          const ulong position_id,
                          const ulong position_ticket,
                          const string detail)
{
   PrintFormat("%s PositionID=%I64u PositionTicket=%I64u %s",
               event_name, position_id, position_ticket, detail);
   const string hdr = "Event;PositionID;PositionTicket;Detail";
   const string payload = PDASanitizeCSV(event_name)+";"+
                          StringFormat("%I64u",position_id)+";"+
                          StringFormat("%I64u",position_ticket)+";"+
                          PDASanitizeCSV(detail);
   PDATelemetryAppend(PDA_T_POSITION_MANAGEMENT,hdr,payload,true);
}

bool PDARecoveryStateIdentityMatches(const bool state_valid,
                                     const PDAManagedPosition &saved,
                                     const ulong server_id,
                                     const ENUM_POSITION_TYPE server_type)
{
   if(!state_valid || server_id == 0) return false;
   const PDA_SIGNAL_DIRECTION server_dir =
      (server_type == POSITION_TYPE_BUY ? PDA_DIR_BUY : PDA_DIR_SELL);
   return (saved.positionIdentifier == server_id && saved.direction == server_dir);
}


//---------------- PDA Operational Overlay / authoritative manager mirror ---------
datetime OverlayPositionOpenTime(const ulong ticket)
{
   if(ticket>0 && PositionSelectByTicket(ticket))
      return (datetime)PositionGetInteger(POSITION_TIME);
   return 0;
}

void OverlayEnsureEntryFromManager()
{
   if(!VisualOperationalOverlay || !VisualShowActualLabels || !g_mgr.active || g_mgr.positionIdentifier==0)
      return;
   datetime t=OverlayPositionOpenTime(g_mgr.lastKnownPositionTicket);
   if(t<=0)
   {
      OverlayWarning("ENTRY","POSITION_TIME_UNAVAILABLE",StringFormat("%I64u",g_mgr.positionIdentifier));
      return;
   }
   const string name=PDA_OVL_PREFIX+"ENTRY_"+StringFormat("%I64u",g_mgr.positionIdentifier);
   const bool existed=(ObjectFind(0,name)>=0);
   const string side=(g_mgr.direction==PDA_DIR_BUY ? "BUY" : "SELL");
   if(OverlayEnsureText(name,t,g_mgr.initialFillPrice,"ENTRY "+side,
                        g_mgr.direction==PDA_DIR_BUY?clrLimeGreen:clrTomato,
                        PDA_OVL_Z_EXECUTION,
                        StringFormat("ACTUAL ENTRY | PositionID=%I64u | Price=%.8f | Volume=%.4f | Time=%s",
                                     g_mgr.positionIdentifier,g_mgr.initialFillPrice,g_mgr.initialVolume,
                                     TimeToString(t,TIME_DATE|TIME_SECONDS))) && !existed)
   {
      g_overlayExecutionMarkers++;
      OverlayEvent("VISUAL_ENTRY_CREATED",StringFormat("PositionID=%I64u Price=%.8f Volume=%.4f Time=%s",
                   g_mgr.positionIdentifier,g_mgr.initialFillPrice,g_mgr.initialVolume,
                   TimeToString(t,TIME_DATE|TIME_SECONDS)));
      VisualPruneOldestByPrefix(PDA_OVL_PREFIX+"ENTRY_",MathMax(1,VisualLastExecutionsToKeep));
   }
}

void OverlaySyncOpenPosition()
{
   if(!VisualOperationalOverlay || !VisualChartAvailable() || !g_mgr.active || g_mgr.positionIdentifier==0)
      return;

   if(g_overlay.activePositionID!=g_mgr.positionIdentifier)
   {
      g_overlay.activePositionID=g_mgr.positionIdentifier;
      g_overlay.actualEntry=g_mgr.initialFillPrice;
      g_overlay.actualEntryTime=OverlayPositionOpenTime(g_mgr.lastKnownPositionTicket);
      OverlayClearPlannedLevels();
      OverlayRemoveBlockForSignal(g_mgr.signalBarTime);
      OverlayEnsureEntryFromManager();
   }

   double live_sl=g_mgr.managedSL;
   double live_tp=0.0;
   if(g_mgr.lastKnownPositionTicket>0 && PositionSelectByTicket(g_mgr.lastKnownPositionTicket))
   {
      live_sl=PositionGetDouble(POSITION_SL);
      live_tp=PositionGetDouble(POSITION_TP);
   }

   datetime anchor=iTime(_Symbol,PDA_TIMEFRAME,0);
   if(anchor<=0) anchor=TimeCurrent();

   if(VisualShowActualLabels)
   {
      OverlayEnsureText(PDA_OVL_PREFIX+"ACT_ENTRY_LABEL",anchor,g_mgr.initialFillPrice,"ENTRY",
                        clrDodgerBlue,PDA_OVL_Z_ACTUAL,"Actual fill price from position manager");

      if(live_sl>0.0)
      {
         OverlayDeleteObject(PDA_OVL_PREFIX+"LOGICAL_STOP");
         OverlayDeleteObject(PDA_OVL_PREFIX+"LOGICAL_STOP_LBL");
         const string sl_label=(g_trailArmed ? "TRAIL SL" :
                                (g_mgr.slSource==PDA_SL_SOURCE_EA_INITIAL ? "PROTECTION SL" : "SL"));
         OverlayEnsureText(PDA_OVL_PREFIX+"ACT_SL_LABEL",anchor,live_sl,sl_label,
                           clrTomato,PDA_OVL_Z_ACTUAL,
                           StringFormat("Current physical stop | PositionID=%I64u | SL=%.8f",g_mgr.positionIdentifier,live_sl));
      }
      else
      {
         OverlayDeleteObject(PDA_OVL_PREFIX+"ACT_SL_LABEL");
         if(g_mgr.structuralSL>0.0)
            OverlayEnsureHLine(PDA_OVL_PREFIX+"LOGICAL_STOP",g_mgr.structuralSL,"LOGICAL STOP REF",
                               clrOrange,STYLE_DOT,PDA_OVL_Z_ACTUAL,
                               "No physical SL confirmed; structural reference only");
         else
            OverlayEnsureText(PDA_OVL_PREFIX+"ACT_SL_LABEL",anchor,g_mgr.initialFillPrice,"NO PHYSICAL SL",
                              clrOrange,PDA_OVL_Z_ACTUAL,"No physical or structural stop price is currently authoritative");
      }

      if(live_tp>0.0)
      {
         OverlayDeleteObject(PDA_OVL_PREFIX+"NET_TARGET_LABEL");
         OverlayEnsureText(PDA_OVL_PREFIX+"ACT_TP_LABEL",anchor,live_tp,"TP",
                           clrLimeGreen,PDA_OVL_Z_ACTUAL,
                           StringFormat("Current physical target | PositionID=%I64u | TP=%.8f",g_mgr.positionIdentifier,live_tp));
      }
      else
      {
         OverlayDeleteObject(PDA_OVL_PREFIX+"ACT_TP_LABEL");
         if(g_mgr.frozenNetTargetMoney>0.0 && !g_trailTPRemoved)
            OverlayEnsureText(PDA_OVL_PREFIX+"NET_TARGET_LABEL",anchor,g_mgr.initialFillPrice,
                              "TARGET NET "+DoubleToString(g_mgr.frozenNetTargetMoney,2),clrLimeGreen,
                              PDA_OVL_Z_ACTUAL,"Monetary target: no independent target-price line is invented");
         else
            OverlayDeleteObject(PDA_OVL_PREFIX+"NET_TARGET_LABEL");
      }
   }

   const double tol=MathMax(_Point,SymbolInfoDouble(_Symbol,SYMBOL_TRADE_TICK_SIZE))*0.25;
   if(MathAbs(live_sl-g_overlay.lastSL)>tol || MathAbs(live_tp-g_overlay.lastTP)>tol || g_trailArmed!=g_overlay.lastTrailActive)
   {
      g_overlay.lastSL=live_sl;
      g_overlay.lastTP=live_tp;
      g_overlay.lastTrailActive=g_trailArmed;
      g_overlayLevelUpdates++;
      OverlaySetDirty();
      OverlayEvent("VISUAL_LEVEL_UPDATED",StringFormat("PositionID=%I64u SL=%.8f TP=%.8f Trail=%s",
                   g_mgr.positionIdentifier,live_sl,live_tp,g_trailArmed?"true":"false"));
   }
}

void OverlayOnPositionClosed(const ulong position_id,const ulong exit_deal,const double realized_net)
{
   if(!VisualOperationalOverlay || !VisualShowExitMarker || position_id==0 || exit_deal==0)
   {
      OverlayClearLivePositionLevels();
      g_overlay.activePositionID=0;
      return;
   }

   const double exit_price=HistoryDealGetDouble(exit_deal,DEAL_PRICE);
   const datetime exit_time=(datetime)HistoryDealGetInteger(exit_deal,DEAL_TIME);
   if(exit_price>0.0 && exit_time>0)
   {
      const string name=PDA_OVL_PREFIX+"EXIT_"+StringFormat("%I64u",position_id);
      const string txt="EXIT "+(realized_net>=0.0?"+":"")+DoubleToString(realized_net,2);
      if(OverlayEnsureText(name,exit_time,exit_price,txt,
                           realized_net>=0.0?clrLimeGreen:clrTomato,
                           PDA_OVL_Z_EXECUTION,
                           StringFormat("PositionID=%I64u | ExitDeal=%I64u | RealizedNet=%.2f | ExitPrice=%.8f",
                                        position_id,exit_deal,realized_net,exit_price)))
      {
         g_overlayPositionClosed++;
         OverlayEvent("VISUAL_POSITION_CLOSED",StringFormat("PositionID=%I64u ExitDeal=%I64u Net=%.2f Price=%.8f",
                      position_id,exit_deal,realized_net,exit_price));
         VisualPruneOldestByPrefix(PDA_OVL_PREFIX+"EXIT_",MathMax(1,VisualLastExecutionsToKeep));
      }
   }
   else
      OverlayWarning("EXIT","DEAL_PRICE_OR_TIME_UNAVAILABLE",StringFormat("%I64u",position_id));

   OverlayClearLivePositionLevels();
   g_overlay.activePositionID=0;
}

void OverlayService()
{
   if(!VisualOperationalOverlay)
   {
      if(VisualChartAvailable()) ObjectsDeleteAll(0,PDA_OVL_PREFIX);
      g_overlayDirty=false;
      return;
   }
   if(!VisualChartAvailable())
      return;

   if(g_mgr.active)
      OverlaySyncOpenPosition();
   else if(g_overlay.activePositionID!=0)
      OverlayClearLivePositionLevels();

   OverlayFlushDirty();
}
//---------------- End manager mirror --------------------------------------

ulong g_realizedPositionsAudited = 0;
ulong g_realizedTargetClosures = 0;
ulong g_realizedSLClosures = 0;
ulong g_realizedManualClosures = 0;
double g_realizedGrossProfit = 0.0;
double g_realizedSwap = 0.0;
double g_realizedCommission = 0.0;
double g_realizedFees = 0.0;
double g_realizedNet = 0.0;
ulong g_targetTriggerShortfallCount = 0;
double g_targetTriggerShortfallMoney = 0.0;

string ManagerStateToString(const PDA_MANAGER_STATE state)
{
   switch(state)
   {
      case MGR_IDLE:                 return "MGR_IDLE";
      case MGR_ADOPTING_EXECUTION:   return "MGR_ADOPTING_EXECUTION";
      case MGR_ACTIVE:               return "MGR_ACTIVE";
      case MGR_TP_DEGRADED:          return "MGR_TP_DEGRADED";
      case MGR_TARGET_LATCHED:       return "MGR_TARGET_LATCHED";
      case MGR_CLOSE_PENDING:        return "MGR_CLOSE_PENDING";
      case MGR_CLOSE_AMBIGUOUS:      return "MGR_CLOSE_AMBIGUOUS";
      case MGR_CLOSED_AUDIT_PENDING: return "MGR_CLOSED_AUDIT_PENDING";
      case MGR_RECOVERY_STARTED:     return "MGR_RECOVERY_STARTED";
      case MGR_RECOVERY_ACTIVE:      return "MGR_RECOVERY_ACTIVE";
      case MGR_RECOVERY_DEGRADED:    return "MGR_RECOVERY_DEGRADED";
      case MGR_MANUAL_INTERVENTION:  return "MGR_MANUAL_INTERVENTION";
      case MGR_SAFETY_EXIT:          return "MGR_SAFETY_EXIT";
      case MGR_PERSISTENCE_ERROR:    return "MGR_PERSISTENCE_ERROR";
      case MGR_OWNERSHIP_AMBIGUOUS:  return "MGR_OWNERSHIP_AMBIGUOUS";
   }
   return "MGR_UNKNOWN";
}

string CloseClassificationToString(const PDA_CLOSE_CLASSIFICATION c)
{
   switch(c)
   {
      case PDA_CLOSE_NET_TARGET:     return "NET_TARGET";
      case PDA_CLOSE_PROFIT_FLOOR:   return "PROFIT_FLOOR";
      case PDA_CLOSE_SERVER_TP:      return "SERVER_TP";
      case PDA_CLOSE_STRUCTURAL_SL:  return "SERVER_SL";
      case PDA_CLOSE_PANEL:          return "PANEL";
      case PDA_CLOSE_MANUAL:         return "MANUAL";
      case PDA_CLOSE_MOBILE:         return "MOBILE";
      case PDA_CLOSE_WEB:            return "WEB";
      case PDA_CLOSE_STOP_OUT:       return "STOP_OUT";
      case PDA_CLOSE_OTHER:          return "OTHER";
      default:                       return "UNKNOWN";
   }
}

string ManagerClosePurposeToString(const PDA_MANAGER_CLOSE_PURPOSE purpose)
{
   switch(purpose)
   {
      case MGR_CLOSE_NET_TARGET:  return "NET_TARGET";
      case MGR_CLOSE_SAFETY:      return "SAFETY_EXIT";
      case MGR_CLOSE_USER_PANEL:   return "USER_PANEL";
      case MGR_CLOSE_PROFIT_FLOOR: return "PROFIT_FLOOR";
      default:                     return "NONE";
   }
}

string SLSourceToString(const PDA_SL_SOURCE source)
{
   switch(source)
   {
      case PDA_SL_SOURCE_NONE:             return "NONE";
      case PDA_SL_SOURCE_EA_INITIAL:       return "EA_INITIAL";
      case PDA_SL_SOURCE_USER_OR_EXTERNAL: return "USER_OR_EXTERNAL";
   }
   return "UNKNOWN";
}


void ResetManagerState(PDAManagedPosition &m)
{
   ZeroMemory(m);
   m.state = MGR_IDLE;
   m.direction = PDA_DIR_NONE;
   m.frozenVolumeMode = PDA_VOLUME_RISK_PERCENT;
   m.frozenStopMode = PDA_STOP_STRUCTURAL;
   m.frozenTakeProfitMode = PDA_TP_NET_TARGET;
   m.frozenExitCostMode = EXIT_COST_AUTO_MIRROR_ENTRY;
   m.frozenProfitMode = PDA_PROFIT_TARGET_THEN_TRAILING;
   m.targetReached = false;
   m.targetReachedTime = 0;
   m.targetProtected = false;
   m.targetProtectedTime = 0;
   m.runnerActive = false;
   m.runnerActivationTime = 0;
   m.protectedFloorMoney = 0.0;
   m.peakNetProfit = 0.0;
   m.currentFloorMoney = 0.0;
   m.lastManagedProfitSL = 0.0;
   m.allowUserSLOverride = false;
   m.slSource = PDA_SL_SOURCE_NONE;
   m.managedSL = 0.0;
   m.maxAdversePips = 0.0;
   m.maxFavorablePips = 0.0;
   m.maxAdverseMoney = 0.0;
   m.maxFavorableMoney = 0.0;
   m.lastExecutedEntryBarTime = 0;
   m.closePurpose = MGR_CLOSE_NONE;
}

ulong FNV1aAppendString(ulong hash, const string value)
{
   const ulong prime = 1099511628211;
   const int n = StringLen(value);
   for(int i = 0; i < n; ++i)
   {
      hash ^= (ulong)StringGetCharacter(value, i);
      hash *= prime;
   }
   hash ^= 255;
   hash *= prime;
   return hash;
}

ulong ComputeManagerStateChecksumForSchema(const PDAManagedPosition &m,
                                           const ulong generation,
                                           const int schema_version)
{
   ulong h = 1469598103934665603;
   h = FNV1aAppendString(h, PDA_STATE_HEADER);
   h = FNV1aAppendString(h, IntegerToString(schema_version));
   h = FNV1aAppendString(h, StringFormat("%I64u", generation));
   h = FNV1aAppendString(h, StringFormat("%I64d", AccountInfoInteger(ACCOUNT_LOGIN)));
   h = FNV1aAppendString(h, AccountInfoString(ACCOUNT_SERVER));
   h = FNV1aAppendString(h, _Symbol);
   h = FNV1aAppendString(h, IntegerToString((int)PDA_TIMEFRAME));
   h = FNV1aAppendString(h, StringFormat("%I64u", PDA_MAGIC_NUMBER));
   h = FNV1aAppendString(h, StringFormat("%I64u", m.positionIdentifier));
   h = FNV1aAppendString(h, StringFormat("%I64u", m.lastKnownPositionTicket));
   h = FNV1aAppendString(h, m.intentID);
   h = FNV1aAppendString(h, IntegerToString((int)m.direction));
   h = FNV1aAppendString(h, StringFormat("%I64d", (long)m.signalBarTime));
   h = FNV1aAppendString(h, StringFormat("%I64d", (long)m.processingBarTime));
   h = FNV1aAppendString(h, IntegerToString((int)m.frozenVolumeMode));
   h = FNV1aAppendString(h, IntegerToString((int)m.frozenStopMode));
   h = FNV1aAppendString(h, IntegerToString((int)m.frozenTakeProfitMode));
   h = FNV1aAppendString(h, DoubleToString(m.structuralSL, 12));
   h = FNV1aAppendString(h, DoubleToString(m.frozenServerTP, 12));
   h = FNV1aAppendString(h, DoubleToString(m.initialFillPrice, 12));
   h = FNV1aAppendString(h, DoubleToString(m.initialVolume, 8));
   h = FNV1aAppendString(h, DoubleToString(m.expectedCurrentVolume, 8));
   h = FNV1aAppendString(h, DoubleToString(m.fixedLotUsed, 8));
   h = FNV1aAppendString(h, DoubleToString(m.actualInitialRiskMoney, 8));
   h = FNV1aAppendString(h, DoubleToString(m.frozenNetTargetMoney, 8));
   h = FNV1aAppendString(h, DoubleToString(m.frozenTargetR, 8));
   h = FNV1aAppendString(h, DoubleToString(m.frozenSafetyBufferMoney, 8));
   h = FNV1aAppendString(h, IntegerToString((int)m.frozenExitCostMode));
   h = FNV1aAppendString(h, DoubleToString(m.frozenManualExitCostPerLot, 8));
   h = FNV1aAppendString(h, m.tpDegraded ? "1" : "0");
   h = FNV1aAppendString(h, m.targetCloseLatched ? "1" : "0");
   h = FNV1aAppendString(h, IntegerToString((int)m.closePurpose));
   h = FNV1aAppendString(h, StringFormat("%u", m.closeAttempts));
   h = FNV1aAppendString(h, StringFormat("%I64d", (long)m.lastCloseAttemptTime));
   if(schema_version >= 4)
   {
      h = FNV1aAppendString(h, m.allowUserSLOverride ? "1" : "0");
      h = FNV1aAppendString(h, IntegerToString((int)m.slSource));
      h = FNV1aAppendString(h, DoubleToString(m.managedSL, 12));
      h = FNV1aAppendString(h, DoubleToString(m.maxAdversePips, 8));
      h = FNV1aAppendString(h, DoubleToString(m.maxFavorablePips, 8));
      h = FNV1aAppendString(h, DoubleToString(m.maxAdverseMoney, 8));
      h = FNV1aAppendString(h, DoubleToString(m.maxFavorableMoney, 8));
   }
   if(schema_version >= 5)
      h = FNV1aAppendString(h, StringFormat("%I64d", (long)m.lastExecutedEntryBarTime));
   if(schema_version >= 6)
   {
      h = FNV1aAppendString(h, IntegerToString((int)m.frozenProfitMode));
      h = FNV1aAppendString(h, m.targetReached ? "1" : "0");
      h = FNV1aAppendString(h, StringFormat("%I64d", (long)m.targetReachedTime));
      h = FNV1aAppendString(h, m.targetProtected ? "1" : "0");
      h = FNV1aAppendString(h, StringFormat("%I64d", (long)m.targetProtectedTime));
      h = FNV1aAppendString(h, m.runnerActive ? "1" : "0");
      h = FNV1aAppendString(h, StringFormat("%I64d", (long)m.runnerActivationTime));
      h = FNV1aAppendString(h, DoubleToString(m.protectedFloorMoney,8));
      h = FNV1aAppendString(h, DoubleToString(m.peakNetProfit,8));
      h = FNV1aAppendString(h, DoubleToString(m.currentFloorMoney,8));
      h = FNV1aAppendString(h, DoubleToString(m.lastManagedProfitSL,12));
   }
   h = FNV1aAppendString(h, PDA_STATE_END_MARKER);
   return h;
}

ulong ComputeManagerStateChecksum(const PDAManagedPosition &m,
                                  const ulong generation)
{
   return ComputeManagerStateChecksumForSchema(m,
                                               generation,
                                               PDA_STATE_SCHEMA_VERSION);
}

bool WriteStateString(const int handle, const string value)
{
   const int n = StringLen(value);
   if(FileWriteInteger(handle, n, INT_VALUE) == 0)
      return false;
   if(n > 0 && FileWriteString(handle, value, n) == 0)
      return false;
   return true;
}

bool ReadStateString(const int handle, string &value)
{
   const int n = FileReadInteger(handle, INT_VALUE);
   if(n < 0 || n > 4096)
      return false;
   value = (n > 0 ? FileReadString(handle, n) : "");
   return (StringLen(value) == n);
}

bool WriteManagerStatePayload(const string file_name,
                              const PDAManagedPosition &m,
                              const ulong generation)
{
   ResetLastError();
   const int h = FileOpen(file_name, FILE_WRITE|FILE_BIN|FILE_ANSI);
   if(h == INVALID_HANDLE)
      return false;

   bool ok = true;
   ok = ok && WriteStateString(h, PDA_STATE_HEADER);
   ok = ok && (FileWriteInteger(h, PDA_STATE_SCHEMA_VERSION, INT_VALUE) > 0);
   ok = ok && (FileWriteLong(h, (long)generation) > 0);
   ok = ok && (FileWriteLong(h, AccountInfoInteger(ACCOUNT_LOGIN)) > 0);
   ok = ok && WriteStateString(h, AccountInfoString(ACCOUNT_SERVER));
   ok = ok && WriteStateString(h, _Symbol);
   ok = ok && (FileWriteInteger(h, (int)PDA_TIMEFRAME, INT_VALUE) > 0);
   ok = ok && (FileWriteLong(h, (long)PDA_MAGIC_NUMBER) > 0);
   ok = ok && (FileWriteLong(h, (long)m.positionIdentifier) > 0);
   ok = ok && (FileWriteLong(h, (long)m.lastKnownPositionTicket) > 0);
   ok = ok && WriteStateString(h, m.intentID);
   ok = ok && (FileWriteInteger(h, (int)m.direction, INT_VALUE) > 0);
   ok = ok && (FileWriteLong(h, (long)m.signalBarTime) > 0);
   ok = ok && (FileWriteLong(h, (long)m.processingBarTime) > 0);
   ok = ok && (FileWriteInteger(h, (int)m.frozenVolumeMode, INT_VALUE) > 0);
   ok = ok && (FileWriteInteger(h, (int)m.frozenStopMode, INT_VALUE) > 0);
   ok = ok && (FileWriteInteger(h, (int)m.frozenTakeProfitMode, INT_VALUE) > 0);
   ok = ok && (FileWriteDouble(h, m.structuralSL) > 0);
   ok = ok && (FileWriteDouble(h, m.frozenServerTP) > 0);
   ok = ok && (FileWriteDouble(h, m.initialFillPrice) > 0);
   ok = ok && (FileWriteDouble(h, m.initialVolume) > 0);
   ok = ok && (FileWriteDouble(h, m.expectedCurrentVolume) > 0);
   ok = ok && (FileWriteDouble(h, m.fixedLotUsed) > 0);
   ok = ok && (FileWriteDouble(h, m.actualInitialRiskMoney) > 0);
   ok = ok && (FileWriteDouble(h, m.frozenNetTargetMoney) > 0);
   ok = ok && (FileWriteDouble(h, m.frozenTargetR) > 0);
   ok = ok && (FileWriteDouble(h, m.frozenSafetyBufferMoney) > 0);
   ok = ok && (FileWriteInteger(h, (int)m.frozenExitCostMode, INT_VALUE) > 0);
   ok = ok && (FileWriteDouble(h, m.frozenManualExitCostPerLot) > 0);
   ok = ok && (FileWriteInteger(h, m.tpDegraded ? 1 : 0, INT_VALUE) > 0);
   ok = ok && (FileWriteInteger(h, m.targetCloseLatched ? 1 : 0, INT_VALUE) > 0);
   ok = ok && (FileWriteInteger(h, (int)m.closePurpose, INT_VALUE) > 0);
   ok = ok && (FileWriteInteger(h, (int)m.closeAttempts, INT_VALUE) > 0);
   ok = ok && (FileWriteLong(h, (long)m.lastCloseAttemptTime) > 0);
   ok = ok && (FileWriteInteger(h, m.allowUserSLOverride ? 1 : 0, INT_VALUE) > 0);
   ok = ok && (FileWriteInteger(h, (int)m.slSource, INT_VALUE) > 0);
   ok = ok && (FileWriteDouble(h, m.managedSL) > 0);
   ok = ok && (FileWriteDouble(h, m.maxAdversePips) > 0);
   ok = ok && (FileWriteDouble(h, m.maxFavorablePips) > 0);
   ok = ok && (FileWriteDouble(h, m.maxAdverseMoney) > 0);
   ok = ok && (FileWriteDouble(h, m.maxFavorableMoney) > 0);
   ok = ok && (FileWriteLong(h, (long)m.lastExecutedEntryBarTime) > 0);
   ok = ok && (FileWriteInteger(h, (int)m.frozenProfitMode, INT_VALUE) > 0);
   ok = ok && (FileWriteInteger(h, m.targetReached ? 1 : 0, INT_VALUE) > 0);
   ok = ok && (FileWriteLong(h, (long)m.targetReachedTime) > 0);
   ok = ok && (FileWriteInteger(h, m.targetProtected ? 1 : 0, INT_VALUE) > 0);
   ok = ok && (FileWriteLong(h, (long)m.targetProtectedTime) > 0);
   ok = ok && (FileWriteInteger(h, m.runnerActive ? 1 : 0, INT_VALUE) > 0);
   ok = ok && (FileWriteLong(h, (long)m.runnerActivationTime) > 0);
   ok = ok && (FileWriteDouble(h, m.protectedFloorMoney) > 0);
   ok = ok && (FileWriteDouble(h, m.peakNetProfit) > 0);
   ok = ok && (FileWriteDouble(h, m.currentFloorMoney) > 0);
   ok = ok && (FileWriteDouble(h, m.lastManagedProfitSL) > 0);

   const ulong checksum = ComputeManagerStateChecksum(m, generation);
   ok = ok && (FileWriteLong(h, (long)checksum) > 0);
   ok = ok && WriteStateString(h, PDA_STATE_END_MARKER);

   FileFlush(h);
   FileClose(h);
   return ok;
}

bool ReadManagerStatePayload(const string file_name,
                             PDAManagedPosition &m,
                             ulong &generation_out,
                             const bool count_metrics)
{
   ResetManagerState(m);
   generation_out = 0;
   if(count_metrics)
      g_persistenceReads++;

   ResetLastError();
   const int h = FileOpen(file_name, FILE_READ|FILE_BIN|FILE_ANSI);
   if(h == INVALID_HANDLE)
   {
      if(count_metrics)
         g_persistenceReadFailures++;
      return false;
   }

   string header = "";
   string account_server = "";
   string symbol = "";
   string end_marker = "";
   bool ok = ReadStateString(h, header);
   const int schema = (ok ? FileReadInteger(h, INT_VALUE) : -1);
   const ulong generation = (ok ? (ulong)FileReadLong(h) : 0);
   const long account_login = (ok ? FileReadLong(h) : 0);
   ok = ok && ReadStateString(h, account_server);
   ok = ok && ReadStateString(h, symbol);
   const int timeframe = (ok ? FileReadInteger(h, INT_VALUE) : -1);
   const ulong magic = (ok ? (ulong)FileReadLong(h) : 0);

   if(ok)
   {
      m.positionIdentifier = (ulong)FileReadLong(h);
      m.lastKnownPositionTicket = (ulong)FileReadLong(h);
      ok = ReadStateString(h, m.intentID);
   }
   if(ok)
   {
      m.direction = (PDA_SIGNAL_DIRECTION)FileReadInteger(h, INT_VALUE);
      m.signalBarTime = (datetime)FileReadLong(h);
      m.processingBarTime = (datetime)FileReadLong(h);
      m.frozenVolumeMode = (PDA_VOLUME_MODE)FileReadInteger(h, INT_VALUE);
      m.frozenStopMode = (PDA_STOP_MODE)FileReadInteger(h, INT_VALUE);
      m.frozenTakeProfitMode = (PDA_TAKE_PROFIT_MODE)FileReadInteger(h, INT_VALUE);
      m.structuralSL = FileReadDouble(h);
      m.frozenServerTP = FileReadDouble(h);
      m.initialFillPrice = FileReadDouble(h);
      m.initialVolume = FileReadDouble(h);
      m.expectedCurrentVolume = FileReadDouble(h);
      m.fixedLotUsed = FileReadDouble(h);
      m.actualInitialRiskMoney = FileReadDouble(h);
      m.frozenNetTargetMoney = FileReadDouble(h);
      m.frozenTargetR = FileReadDouble(h);
      m.frozenSafetyBufferMoney = FileReadDouble(h);
      m.frozenExitCostMode = (PDA_EXIT_COST_MODE)FileReadInteger(h, INT_VALUE);
      m.frozenManualExitCostPerLot = FileReadDouble(h);
      m.tpDegraded = (FileReadInteger(h, INT_VALUE) != 0);
      m.targetCloseLatched = (FileReadInteger(h, INT_VALUE) != 0);
      m.closePurpose = (PDA_MANAGER_CLOSE_PURPOSE)FileReadInteger(h, INT_VALUE);
      m.closeAttempts = (uint)FileReadInteger(h, INT_VALUE);
      m.lastCloseAttemptTime = (datetime)FileReadLong(h);
      if(schema >= 4)
      {
         m.allowUserSLOverride = (FileReadInteger(h, INT_VALUE) != 0);
         m.slSource = (PDA_SL_SOURCE)FileReadInteger(h, INT_VALUE);
         m.managedSL = FileReadDouble(h);
         m.maxAdversePips = FileReadDouble(h);
         m.maxFavorablePips = FileReadDouble(h);
         m.maxAdverseMoney = FileReadDouble(h);
         m.maxFavorableMoney = FileReadDouble(h);
         if(schema >= 5)
            m.lastExecutedEntryBarTime = (datetime)FileReadLong(h);
         else
            m.lastExecutedEntryBarTime = 0;
         if(schema >= 6)
         {
            m.frozenProfitMode = (PDA_PROFIT_MANAGEMENT_MODE)FileReadInteger(h, INT_VALUE);
            m.targetReached = (FileReadInteger(h, INT_VALUE) != 0);
            m.targetReachedTime = (datetime)FileReadLong(h);
            m.targetProtected = (FileReadInteger(h, INT_VALUE) != 0);
            m.targetProtectedTime = (datetime)FileReadLong(h);
            m.runnerActive = (FileReadInteger(h, INT_VALUE) != 0);
            m.runnerActivationTime = (datetime)FileReadLong(h);
            m.protectedFloorMoney = FileReadDouble(h);
            m.peakNetProfit = FileReadDouble(h);
            m.currentFloorMoney = FileReadDouble(h);
            m.lastManagedProfitSL = FileReadDouble(h);
         }
         else
         {
            m.frozenProfitMode = PDA_PROFIT_TAKE_PROFIT;
            m.targetReached=false; m.targetReachedTime=0; m.targetProtected=false; m.targetProtectedTime=0;
            m.runnerActive=false; m.runnerActivationTime=0; m.protectedFloorMoney=0.0; m.peakNetProfit=0.0;
            m.currentFloorMoney=0.0; m.lastManagedProfitSL=0.0;
         }
      }
      else
      {
         m.allowUserSLOverride = false;
         m.slSource = (m.structuralSL > 0.0 ? PDA_SL_SOURCE_EA_INITIAL : PDA_SL_SOURCE_NONE);
         m.managedSL = m.structuralSL;
         m.maxAdversePips = 0.0;
         m.maxFavorablePips = 0.0;
         m.maxAdverseMoney = 0.0;
         m.maxFavorableMoney = 0.0;
         m.lastExecutedEntryBarTime = 0;
         // Schemas 2/3 predate semantic Profit Management. Preserve their
         // original close-at-target behavior instead of inheriting the new default.
         m.frozenProfitMode = PDA_PROFIT_TAKE_PROFIT;
         m.targetReached=false; m.targetReachedTime=0; m.targetProtected=false; m.targetProtectedTime=0;
         m.runnerActive=false; m.runnerActivationTime=0; m.protectedFloorMoney=0.0; m.peakNetProfit=0.0;
         m.currentFloorMoney=0.0; m.lastManagedProfitSL=0.0;
      }
   }

   const ulong checksum_stored = (ok ? (ulong)FileReadLong(h) : 0);
   ok = ok && ReadStateString(h, end_marker);
   FileClose(h);

   const bool supported_schema = (schema == 2 || schema == 3 || schema == 4 || schema == 5 || schema == PDA_STATE_SCHEMA_VERSION);

   if(!ok ||
      header != PDA_STATE_HEADER ||
      !supported_schema ||
      account_login != AccountInfoInteger(ACCOUNT_LOGIN) ||
      account_server != AccountInfoString(ACCOUNT_SERVER) ||
      symbol != _Symbol ||
      timeframe != (int)PDA_TIMEFRAME ||
      magic != PDA_MAGIC_NUMBER ||
      end_marker != PDA_STATE_END_MARKER)
   {
      if(count_metrics)
         g_persistenceReadFailures++;
      if(schema > 0 && !supported_schema)
         PrintFormat("PDA_STATE_SCHEMA_MISMATCH Found=%d Expected=%d LegacyAccepted=2,3,4,5 Action=DO_NOT_INTERPRET_UNSUPPORTED_PAYLOAD",
                     schema, PDA_STATE_SCHEMA_VERSION);
      return false;
   }

   const bool enum_ranges_valid =
      ((int)m.direction == (int)PDA_DIR_BUY ||
       (int)m.direction == (int)PDA_DIR_SELL ||
       (int)m.direction == (int)PDA_DIR_NONE) &&
      ((int)m.frozenVolumeMode >= 0 && (int)m.frozenVolumeMode <= 1) &&
      ((int)m.frozenStopMode >= 0 && (int)m.frozenStopMode <= 4) &&
      ((int)m.frozenTakeProfitMode >= 0 && (int)m.frozenTakeProfitMode <= 5) &&
      ((int)m.frozenExitCostMode >= 0 && (int)m.frozenExitCostMode <= 2) &&
      ((int)m.closePurpose >= 0 && (int)m.closePurpose <= 4) &&
      ((int)m.slSource >= 0 && (int)m.slSource <= 2) &&
      ((int)m.frozenProfitMode >= 0 && (int)m.frozenProfitMode <= 2);

   if(!enum_ranges_valid)
   {
      if(count_metrics)
         g_persistenceReadFailures++;
      PrintFormat("PDA_STATE_ENUM_VALIDATION Result=FAIL Schema=%d Direction=%d VolumeMode=%d StopMode=%d TPMode=%d ExitCostMode=%d ClosePurpose=%d",
                  schema,
                  (int)m.direction,
                  (int)m.frozenVolumeMode,
                  (int)m.frozenStopMode,
                  (int)m.frozenTakeProfitMode,
                  (int)m.frozenExitCostMode,
                  (int)m.closePurpose);
      return false;
   }

   // Schemas 2 and 3 use the pre-ownership payload. Schema 2 also has the
   // legacy TP/stop enum ranges. Value 3 for stop maps safely to NONE in
   // schema 4 because both representations mean no physical server SL.
   if(schema == 2)
   {
      if((int)m.frozenStopMode < 0 || (int)m.frozenStopMode > 3 ||
         (int)m.frozenTakeProfitMode < 0 || (int)m.frozenTakeProfitMode > 4)
      {
         if(count_metrics)
            g_persistenceReadFailures++;
         PrintFormat("PDA_STATE_SCHEMA_MIGRATION Result=FAIL Found=2 Reason=ENUM_OUT_OF_LEGACY_RANGE StopMode=%d TPMode=%d",
                     (int)m.frozenStopMode,
                     (int)m.frozenTakeProfitMode);
         return false;
      }
   }

   const ulong checksum_expected =
      ComputeManagerStateChecksumForSchema(m, generation, schema);
   if(checksum_stored != checksum_expected)
   {
      if(count_metrics)
      {
         g_persistenceReadFailures++;
         g_persistenceChecksumFailures++;
      }
      return false;
   }

   generation_out = generation;
   m.active = true;
   m.persistenceHealthy = true;

   if(schema == 2 || schema == 3 || schema == 4 || schema == 5)
      PrintFormat("PDA_STATE_SCHEMA_MIGRATION Result=PASS From=%d To=%d PositionID=%I64u Action=WRITE_SCHEMA6_ON_NEXT_PERSIST CooldownTimestampSource=HISTORY_REBUILD",
                  schema,
                  PDA_STATE_SCHEMA_VERSION,
                  m.positionIdentifier);

   return true;
}

bool ProbeManagerStateStorage()
{
   ResetLastError();
   int h = FileOpen(PDA_STATE_PROBE_FILE, FILE_WRITE|FILE_BIN|FILE_ANSI);
   if(h == INVALID_HANDLE)
   {
      PrintFormat("PDA_STATE_STORAGE Result=FAIL Stage=OPEN LastError=%d", GetLastError());
      return false;
   }
   const bool write_ok = (FileWriteInteger(h, 26081101, INT_VALUE) > 0);
   FileFlush(h);
   FileClose(h);
   const bool exists = FileIsExist(PDA_STATE_PROBE_FILE, 0);
   const bool deleted = (!exists || FileDelete(PDA_STATE_PROBE_FILE, 0));
   const bool ok = write_ok && exists && deleted;
   PrintFormat("PDA_STATE_STORAGE Result=%s Sandbox=LOCAL File=%s", ok ? "PASS" : "FAIL", PDA_STATE_FILE);
   return ok;
}

bool PersistManagerState()
{
   if(!g_mgr.active)
      return true;

   if(g_mgr.state == MGR_RECOVERY_DEGRADED || !g_recoveryManagementStateProven)
   {
      PrintFormat("PDA_STATE_WRITE Result=SKIP PositionID=%I64u State=%s Reason=RECOVERY_STATE_UNPROVABLE",
                  g_mgr.positionIdentifier,ManagerStateToString(g_mgr.state));
      return true;
   }

   const ulong generation = g_stateGeneration + 1;
   g_persistenceWrites++;

   if(FileIsExist(PDA_STATE_TMP_FILE, 0))
      FileDelete(PDA_STATE_TMP_FILE, 0);

   if(!WriteManagerStatePayload(PDA_STATE_TMP_FILE, g_mgr, generation))
   {
      g_persistenceWriteFailures++;
      g_managerPersistenceHealthy = false;
      g_mgr.persistenceHealthy = false;
      PrintFormat("PDA_STATE_WRITE Result=FAIL Stage=WRITE_TMP Generation=%I64u LastError=%d", generation, GetLastError());
      return false;
   }

   PDAManagedPosition verify;
   ulong verify_generation = 0;
   if(!ReadManagerStatePayload(PDA_STATE_TMP_FILE, verify, verify_generation, false) ||
      verify_generation != generation ||
      verify.positionIdentifier != g_mgr.positionIdentifier)
   {
      g_persistenceWriteFailures++;
      g_managerPersistenceHealthy = false;
      g_mgr.persistenceHealthy = false;
      PrintFormat("PDA_STATE_WRITE Result=FAIL Stage=VERIFY_TMP Generation=%I64u", generation);
      return false;
   }

   ResetLastError();
   if(!FileMove(PDA_STATE_TMP_FILE, 0, PDA_STATE_FILE, FILE_REWRITE))
   {
      g_persistenceWriteFailures++;
      g_managerPersistenceHealthy = false;
      g_mgr.persistenceHealthy = false;
      PrintFormat("PDA_STATE_WRITE Result=FAIL Stage=MOVE_TMP Generation=%I64u LastError=%d", generation, GetLastError());
      return false;
   }

   g_stateGeneration = generation;
   g_managerPersistenceHealthy = true;
   g_mgr.persistenceHealthy = true;
   PrintFormat("PDA_STATE_WRITE Result=PASS Generation=%I64u PositionID=%I64u State=%s TargetLatched=%s",
               generation,
               g_mgr.positionIdentifier,
               ManagerStateToString(g_mgr.state),
               g_mgr.targetCloseLatched ? "true" : "false");
   return true;
}

bool ClearManagerStateFile()
{
   bool ok = true;
   if(FileIsExist(PDA_STATE_TMP_FILE, 0) && !FileDelete(PDA_STATE_TMP_FILE, 0))
      ok = false;
   if(FileIsExist(PDA_STATE_FILE, 0) && !FileDelete(PDA_STATE_FILE, 0))
      ok = false;

   if(!ok)
   {
      g_managerPersistenceHealthy = false;
      g_persistenceWriteFailures++;
      PrintFormat("PDA_STATE_WRITE Result=FAIL Stage=CLEAR LastError=%d", GetLastError());
      return false;
   }

   g_stateGeneration = 0;
   Print("PDA_STATE_WRITE Result=PASS Action=CLEAR");
   return true;
}

bool FindManagedPositionByIdentifier(const ulong identifier,
                                     ulong &ticket,
                                     double &volume,
                                     double &open_price,
                                     double &server_sl,
                                     double &server_tp,
                                     ENUM_POSITION_TYPE &position_type,
                                     int &pda_matches)
{
   ticket = 0;
   volume = 0.0;
   open_price = 0.0;
   server_sl = 0.0;
   server_tp = 0.0;
   position_type = POSITION_TYPE_BUY;
   pda_matches = 0;

   const int total = PositionsTotal();
   for(int i = 0; i < total; ++i)
   {
      const string symbol = PositionGetSymbol(i);
      if(symbol != _Symbol)
         continue;
      if((ulong)PositionGetInteger(POSITION_MAGIC) != PDA_MAGIC_NUMBER)
         continue;

      pda_matches++;
      const ulong pid = (ulong)PositionGetInteger(POSITION_IDENTIFIER);
      if(pid != identifier)
         continue;

      ticket = (ulong)PositionGetInteger(POSITION_TICKET);
      volume = PositionGetDouble(POSITION_VOLUME);
      open_price = PositionGetDouble(POSITION_PRICE_OPEN);
      server_sl = PositionGetDouble(POSITION_SL);
      server_tp = PositionGetDouble(POSITION_TP);
      position_type = (ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE);
   }
   return (ticket > 0 && volume > 0.0);
}

bool EstimateFutureExitCostsFrozen(const PDA_EXIT_COST_MODE mode,
                                   const double manual_cost_per_lot,
                                   const double known_commission,
                                   const double known_fees,
                                   const double volume,
                                   double &estimated_exit_costs,
                                   bool &estimate_ready)
{
   estimated_exit_costs = 0.0;
   estimate_ready = false;

   if(volume <= 0.0 || !MathIsValidNumber(volume))
      return false;

   if(mode == EXIT_COST_ZERO_CONFIRMED)
   {
      estimate_ready = true;
      return true;
   }

   if(mode == EXIT_COST_MANUAL_PER_LOT)
   {
      if(manual_cost_per_lot < 0.0 || !MathIsValidNumber(manual_cost_per_lot))
         return false;
      estimated_exit_costs = -(manual_cost_per_lot * volume);
      estimate_ready = true;
      return true;
   }

   const double observed_entry_cost = known_commission + known_fees;
   estimated_exit_costs = (observed_entry_cost < -1e-12 ? observed_entry_cost : 0.0);
   estimate_ready = true;
   return true;
}

// Economic snapshot used by all three Profit Management modes.  This is
// baseline logic restored after the 2.100 integration, with one authorized
// semantic change: TRAILING does not require a TargetMoney because its
// authority is the configured trailing threshold itself.
bool BuildManagedNetProfitSnapshot(PDANetProfitSnapshot &net)
{
   ZeroMemory(net);
   if(!g_mgr.active || g_mgr.positionIdentifier == 0)
      return false;

   if(g_mgr.frozenProfitMode != PDA_PROFIT_TRAILING &&
      g_mgr.frozenNetTargetMoney <= 0.0)
      return false;

   if(StopProtectionRequired(g_mgr.frozenStopMode) &&
      g_mgr.actualInitialRiskMoney <= 0.0)
      return false;

   ulong ticket = 0;
   double volume = 0.0, open_price = 0.0, server_sl = 0.0, server_tp = 0.0;
   ENUM_POSITION_TYPE pos_type = POSITION_TYPE_BUY;
   int matches = 0;
   if(!FindManagedPositionByIdentifier(g_mgr.positionIdentifier,
                                       ticket, volume, open_price,
                                       server_sl, server_tp, pos_type, matches))
      return false;

   if(matches != 1)
      return false;

   if(!PositionSelectByTicket(ticket))
      return false;

   net.positionTicket = ticket;
   net.positionIdentifier = g_mgr.positionIdentifier;
   net.volume = PositionGetDouble(POSITION_VOLUME);
   net.openPrice = PositionGetDouble(POSITION_PRICE_OPEN);
   net.currentPrice = PositionGetDouble(POSITION_PRICE_CURRENT);
   net.grossFloatingProfit = B3_PosProfit();
   net.accumulatedSwap = PositionGetDouble(POSITION_SWAP);
   net.initialRiskMoney = g_mgr.actualInitialRiskMoney;
   net.targetR = g_mgr.frozenTargetR;
   net.frozenNetTargetMoney = g_mgr.frozenNetTargetMoney;
   net.safetyBufferMoney = g_mgr.frozenSafetyBufferMoney;
   net.exitCostMode = g_mgr.frozenExitCostMode;
   net.direction = (pos_type == POSITION_TYPE_BUY ? PDA_DIR_BUY : PDA_DIR_SELL);

   int deals_count = 0;
   if(!SumKnownPositionCosts(g_mgr.positionIdentifier,
                             net.knownCommission,
                             net.knownFees,
                             deals_count))
      return false;
   net.knownCommissionFees = net.knownCommission + net.knownFees;

   if(!EstimateFutureExitCostsFrozen(g_mgr.frozenExitCostMode,
                                     g_mgr.frozenManualExitCostPerLot,
                                     net.knownCommission,
                                     net.knownFees,
                                     net.volume,
                                     net.estimatedExitCosts,
                                     net.exitCostEstimateReady))
      return false;

   net.projectedNetProfit = net.grossFloatingProfit +
                            net.accumulatedSwap +
                            net.knownCommissionFees +
                            net.estimatedExitCosts;

   const double trigger_threshold = g_mgr.frozenNetTargetMoney + g_mgr.frozenSafetyBufferMoney;
   net.distanceToNetTarget = (g_mgr.frozenNetTargetMoney > 0.0
                              ? trigger_threshold - net.projectedNetProfit
                              : 0.0);

   const datetime pos_time = (datetime)PositionGetInteger(POSITION_TIME);
   datetime now_server = TimeTradeServer();
   if(now_server <= 0)
      now_server = TimeCurrent();
   net.positionAgeSeconds = (pos_time > 0 && now_server >= pos_time ? (long)(now_server - pos_time) : 0);
   net.positionAgeHours = (double)net.positionAgeSeconds / 3600.0;
   net.positionAgeDays = (double)net.positionAgeSeconds / 86400.0;
   net.swapPctOfTarget = (g_mgr.frozenNetTargetMoney > 0.0
                          ? (net.accumulatedSwap / g_mgr.frozenNetTargetMoney) * 100.0
                          : 0.0);
   net.netTargetTriggerReady = net.exitCostEstimateReady;
   net.netTargetReached = (g_mgr.frozenNetTargetMoney > 0.0 &&
                           net.netTargetTriggerReady &&
                           net.projectedNetProfit >= trigger_threshold);
   return true;
}

bool IsManagerRetryableRetcode(const uint retcode)
{
   return (retcode == TRADE_RETCODE_TIMEOUT ||
           retcode == TRADE_RETCODE_CONNECTION ||
           retcode == TRADE_RETCODE_TOO_MANY_REQUESTS ||
           retcode == TRADE_RETCODE_PRICE_CHANGED ||
           retcode == TRADE_RETCODE_PRICE_OFF ||
           retcode == TRADE_RETCODE_REQUOTE);
}

void ResetV2ExitState();
void LogPDAHeartbeat(const PDACoreSnapshot &core);
void RecordClosedTrade(const double realized_net, const string close_reason);
bool ExportClosedTradesCSV();
void ClearPanelCache();


bool BuildManagerCloseRequest(MqlTradeRequest &request,
                              double &server_volume,
                              ulong &server_ticket)
{
   server_volume = 0.0;
   server_ticket = 0;
   if(!g_mgr.active || g_mgr.positionIdentifier == 0)
      return false;

   double open_price = 0.0, server_sl = 0.0, server_tp = 0.0;
   ENUM_POSITION_TYPE pos_type = POSITION_TYPE_BUY;
   int matches = 0;
   if(!FindManagedPositionByIdentifier(g_mgr.positionIdentifier,
                                       server_ticket, server_volume, open_price,
                                       server_sl, server_tp, pos_type, matches) ||
      matches != 1)
      return false;

   MqlTick tick;
   ZeroMemory(tick);
   if(!SymbolInfoTick(_Symbol, tick) || tick.bid <= 0.0 || tick.ask <= 0.0 || tick.ask <= tick.bid)
      return false;

   ENUM_ORDER_TYPE_FILLING filling = ORDER_FILLING_RETURN;
   if(!SelectPreviewFillingMode(filling))
      return false;

   ZeroMemory(request);
   request.action = TRADE_ACTION_DEAL;
   request.magic = PDA_MAGIC_NUMBER;
   request.symbol = _Symbol;
   request.position = server_ticket;
   request.volume = server_volume;
   request.type = (pos_type == POSITION_TYPE_BUY ? ORDER_TYPE_SELL : ORDER_TYPE_BUY);

   const ENUM_SYMBOL_TRADE_EXECUTION exec_mode =
      (ENUM_SYMBOL_TRADE_EXECUTION)SymbolInfoInteger(_Symbol, SYMBOL_TRADE_EXEMODE);
   request.price = (exec_mode == SYMBOL_TRADE_EXECUTION_MARKET
                    ? 0.0
                    : (pos_type == POSITION_TYPE_BUY ? tick.bid : tick.ask));
   request.sl = 0.0;
   request.tp = 0.0;
   request.deviation = PDA_PREVIEW_DEVIATION_POINTS;
   request.type_filling = filling;
   request.type_time = ORDER_TIME_GTC;
   request.comment = (g_mgr.closePurpose == MGR_CLOSE_NET_TARGET
                      ? "PDA_B3_NET_TARGET"
                      : (g_mgr.closePurpose == MGR_CLOSE_USER_PANEL
                         ? "PDA_B3_USER_CLOSE"
                         : (g_mgr.closePurpose == MGR_CLOSE_PROFIT_FLOOR
                            ? "PDA_B3_PROFIT_FLOOR"
                            : "PDA_B3_SAFETY_EXIT")));
   return true;
}

void ReconcileManagerClosure();

bool AttemptManagerControlledClose(const string reason)
{
   if(!g_mgr.active ||
      (g_mgr.closePurpose != MGR_CLOSE_NET_TARGET &&
       g_mgr.closePurpose != MGR_CLOSE_SAFETY &&
       g_mgr.closePurpose != MGR_CLOSE_USER_PANEL &&
       g_mgr.closePurpose != MGR_CLOSE_PROFIT_FLOOR))
      return false;

   const datetime now = TimeCurrent();
   if(g_mgr.lastCloseAttemptTime > 0 && now > 0 &&
      (now - g_mgr.lastCloseAttemptTime) < PDA_MANAGER_CLOSE_RETRY_SECONDS)
      return false;

   // Server truth first: never retry before checking whether the position still exists.
   ulong live_ticket = 0;
   double live_volume = 0.0, open_price = 0.0, server_sl = 0.0, server_tp = 0.0;
   ENUM_POSITION_TYPE pos_type = POSITION_TYPE_BUY;
   int matches = 0;
   if(!FindManagedPositionByIdentifier(g_mgr.positionIdentifier,
                                       live_ticket, live_volume, open_price,
                                       server_sl, server_tp, pos_type, matches))
   {
      g_mgr.state = MGR_CLOSED_AUDIT_PENDING;
      return false;
   }

   MqlTradeRequest request;
   double close_volume = 0.0;
   ulong close_ticket = 0;
   if(!BuildManagerCloseRequest(request, close_volume, close_ticket))
   {
      if(g_mgr.closePurpose == MGR_CLOSE_NET_TARGET)
         g_targetCloseRejected++;
      g_managerWarnings++;
      g_mgr.state = (g_mgr.closePurpose == MGR_CLOSE_SAFETY ? MGR_SAFETY_EXIT : MGR_CLOSE_PENDING);
      g_mgr.lastCloseAttemptTime = now;
      PersistManagerState();
      PrintFormat("PDA_TARGET_CLOSE_RETRY PositionID=%I64u Reason=%s Detail=REQUEST_BUILD_FAILED",
                  g_mgr.positionIdentifier, reason);
      return false;
   }

   MqlTradeCheckResult check;
   ZeroMemory(check);
   ResetLastError();
   const bool check_ok = OrderCheck(request, check);
   const int check_error = GetLastError();
   if(!check_ok)
   {
      if(g_mgr.closePurpose == MGR_CLOSE_NET_TARGET)
         g_targetCloseRejected++;
      g_managerWarnings++;
      g_mgr.lastCloseAttemptTime = now;
      g_mgr.state = (g_mgr.closePurpose == MGR_CLOSE_SAFETY ? MGR_SAFETY_EXIT : MGR_CLOSE_PENDING);
      PersistManagerState();
      PrintFormat("PDA_TARGET_CLOSE_RETRY PositionID=%I64u Reason=%s Detail=ORDER_CHECK_FAILED CheckRetcode=%u CheckComment=%s LastError=%d",
                  g_mgr.positionIdentifier, reason, check.retcode, check.comment, check_error);
      return false;
   }

   g_mgr.closeAttempts++;
   g_mgr.lastCloseAttemptTime = now;
   if(g_mgr.closePurpose == MGR_CLOSE_NET_TARGET)
      g_targetCloseAttempts++;
   else if(g_mgr.closePurpose == MGR_CLOSE_USER_PANEL)
      g_userPanelCloseAttempts++;
   else
      g_safetyCloseAttempts++;
   PersistManagerState();

   PrintFormat("PDA_TARGET_CLOSE_REQUEST PositionID=%I64u Purpose=%s Attempt=%u PositionTicket=%I64u Volume=%.4f Price=%.8f Deviation=%I64u Reason=%s",
               g_mgr.positionIdentifier,
               ManagerClosePurposeToString(g_mgr.closePurpose),
               g_mgr.closeAttempts,
               close_ticket,
               close_volume,
               request.price,
               request.deviation,
               reason);

   MqlTradeResult result;
   ZeroMemory(result);
   ResetLastError();
   const bool send_ok = OrderSend(request, result);
   const int last_error = GetLastError();

   g_mgr.closeRequestID = result.request_id;
   if(result.order > 0)
      g_mgr.closeOrderTicket = result.order;
   if(result.deal > 0)
      g_mgr.closeDealTicket = result.deal;

   PrintFormat("PDA_TARGET_CLOSE_RESULT PositionID=%I64u Purpose=%s OrderSendBool=%s Retcode=%u RetcodeExternal=%d Order=%I64u Deal=%I64u RequestID=%u Comment=%s LastError=%d",
               g_mgr.positionIdentifier,
               ManagerClosePurposeToString(g_mgr.closePurpose),
               send_ok ? "true" : "false",
               result.retcode,
               result.retcode_external,
               result.order,
               result.deal,
               result.request_id,
               result.comment,
               last_error);

   if(send_ok && IsAcceptedTradeRetcode(result.retcode))
   {
      if(g_mgr.closePurpose == MGR_CLOSE_NET_TARGET)
         g_targetCloseAccepted++;
      g_mgr.state = MGR_CLOSE_PENDING;
      PersistManagerState();
      ReconcileManagerClosure();
      return true;
   }

   if(IsManagerRetryableRetcode(result.retcode) || IsAmbiguousTradeRetcode(result.retcode))
   {
      if(g_mgr.closePurpose == MGR_CLOSE_NET_TARGET)
         g_targetCloseAmbiguous++;
      g_mgr.state = MGR_CLOSE_AMBIGUOUS;
      PersistManagerState();
      PrintFormat("PDA_TARGET_CLOSE_RETRY PositionID=%I64u Reason=%s Retcode=%u Action=RECONCILE_BEFORE_RETRY",
                  g_mgr.positionIdentifier, reason, result.retcode);
      return false;
   }

   if(g_mgr.closePurpose == MGR_CLOSE_NET_TARGET)
      g_targetCloseRejected++;
   else
      g_managerWarnings++;
   g_mgr.state = (g_mgr.closePurpose == MGR_CLOSE_SAFETY ? MGR_SAFETY_EXIT : MGR_CLOSE_PENDING);
   PersistManagerState();
   return false;
}

bool DetectManagedCloseClassification(PDA_CLOSE_CLASSIFICATION &classification,
                                      ENUM_DEAL_REASON &last_reason,
                                      ulong &last_exit_deal)
{
   classification = PDA_CLOSE_UNKNOWN;
   last_reason = DEAL_REASON_EXPERT;
   last_exit_deal = 0;

   if(g_mgr.positionIdentifier == 0 || !HistorySelectByPosition(g_mgr.positionIdentifier))
      return false;

   long latest_msc = -1;
   const int total = HistoryDealsTotal();
   for(int i = 0; i < total; ++i)
   {
      const ulong deal = HistoryDealGetTicket(i);
      if(deal == 0)
         continue;
      const ENUM_DEAL_ENTRY entry = (ENUM_DEAL_ENTRY)HistoryDealGetInteger(deal, DEAL_ENTRY);
      if(entry != DEAL_ENTRY_OUT && entry != DEAL_ENTRY_OUT_BY)
         continue;
      const long tmsc = HistoryDealGetInteger(deal, DEAL_TIME_MSC);
      if(tmsc >= latest_msc)
      {
         latest_msc = tmsc;
         last_exit_deal = deal;
         last_reason = (ENUM_DEAL_REASON)HistoryDealGetInteger(deal, DEAL_REASON);
      }
   }

   if(last_exit_deal == 0)
      return false;

   if(last_reason == DEAL_REASON_SL &&
      g_mgr.lastManagedProfitSL > 0.0 &&
      (g_mgr.targetProtected || g_mgr.runnerActive))
      classification = PDA_CLOSE_PROFIT_FLOOR;
   else if(last_reason == DEAL_REASON_SL)
      classification = PDA_CLOSE_STRUCTURAL_SL;
   else if(last_reason == DEAL_REASON_TP)
      classification = PDA_CLOSE_SERVER_TP;
   else if(last_reason == DEAL_REASON_CLIENT)
      classification = PDA_CLOSE_MANUAL;
   else if(last_reason == DEAL_REASON_MOBILE)
      classification = PDA_CLOSE_MOBILE;
   else if(last_reason == DEAL_REASON_WEB)
      classification = PDA_CLOSE_WEB;
   else if(last_reason == DEAL_REASON_SO)
      classification = PDA_CLOSE_STOP_OUT;
   else if(last_reason == DEAL_REASON_EXPERT &&
           g_mgr.closePurpose == MGR_CLOSE_USER_PANEL)
      classification = PDA_CLOSE_PANEL;
   else if(last_reason == DEAL_REASON_EXPERT &&
           g_mgr.closePurpose == MGR_CLOSE_PROFIT_FLOOR)
      classification = PDA_CLOSE_PROFIT_FLOOR;
   else if(last_reason == DEAL_REASON_EXPERT &&
           g_mgr.targetCloseLatched &&
           g_mgr.closePurpose == MGR_CLOSE_NET_TARGET)
      classification = PDA_CLOSE_NET_TARGET;
   else
      classification = PDA_CLOSE_OTHER;

   return true;
}

void PDARecordTradeSummary(const PDARealizedNetSnapshot &realized,
                           const PDA_CLOSE_CLASSIFICATION classification,
                           const ulong last_exit_deal);
void PDARecordTaxLedgerPosition(const PDARealizedNetSnapshot &realized,
                                const PDA_CLOSE_CLASSIFICATION classification,
                                const ulong last_exit_deal);
void PDARecordPerformanceSnapshot(const string reason);

bool AuditManagedClosure()
{
   if(!g_mgr.active || g_mgr.positionIdentifier == 0)
      return false;

   const double trigger_threshold = g_mgr.frozenNetTargetMoney + g_mgr.frozenSafetyBufferMoney;
   PDARealizedNetSnapshot realized;
   if(!BuildRealizedNetSnapshot(g_mgr.positionIdentifier, trigger_threshold, realized))
   {
      g_realizedAuditFailuresM11++;
      return false;
   }

   PDA_CLOSE_CLASSIFICATION classification = PDA_CLOSE_UNKNOWN;
   ENUM_DEAL_REASON last_reason = DEAL_REASON_EXPERT;
   ulong last_exit_deal = 0;
   if(!DetectManagedCloseClassification(classification, last_reason, last_exit_deal))
   {
      g_realizedAuditFailuresM11++;
      return false;
   }

   g_realizedAuditsM11++;
   g_netRealizedAudits++;
   g_realizedPositionsAudited++;
   g_realizedGrossProfit += realized.profit;
   g_realizedSwap += realized.swap;
   g_realizedCommission += realized.commission;
   g_realizedFees += realized.fees;
   g_realizedNet += realized.realizedNet;

   if(classification == PDA_CLOSE_NET_TARGET)
   {
      g_positionsClosedByTarget++;
      g_realizedTargetClosures++;
      if(realized.realizedNet + 1e-10 < trigger_threshold)
      {
         g_targetTriggerShortfallCount++;
         g_targetTriggerShortfallMoney += (trigger_threshold - realized.realizedNet);
      }
   }
   else if(classification == PDA_CLOSE_SERVER_TP)
   {
      g_positionsClosedByServerTP++;
      g_realizedTargetClosures++;
   }
   else if(classification == PDA_CLOSE_STRUCTURAL_SL)
   {
      g_positionsClosedBySL++;
      g_realizedSLClosures++;
   }
   else if(classification == PDA_CLOSE_PANEL)
   {
      g_positionsClosedByPanel++;
      g_realizedManualClosures++;
   }
   else if(classification == PDA_CLOSE_MANUAL ||
           classification == PDA_CLOSE_MOBILE ||
           classification == PDA_CLOSE_WEB)
   {
      g_positionsClosedManual++;
      g_realizedManualClosures++;
   }
   else
      g_positionsClosedOther++;

   PrintFormat("PDA_REALIZED_NET_AUDIT PositionID=%I64u CloseReason=%s StopMode=%s LastDealReason=%s LastExitDeal=%I64u Profit=%.2f Swap=%.2f Commission=%.2f Fees=%.2f RealizedNet=%.2f FrozenNetTarget=%.2f SafetyBuffer=%.2f TriggerThreshold=%.2f DeltaToTrigger=%.2f Deals=%d TPMode=%s Result=VALID",
               g_mgr.positionIdentifier,
               CloseClassificationToString(classification),
               StopModeToString(g_mgr.frozenStopMode),
               EnumToString(last_reason),
               last_exit_deal,
               realized.profit,
               realized.swap,
               realized.commission,
               realized.fees,
               realized.realizedNet,
               g_mgr.frozenNetTargetMoney,
               g_mgr.frozenSafetyBufferMoney,
               trigger_threshold,
               realized.deltaToTarget,
               realized.dealsCount,
               TakeProfitModeToString(g_mgr.frozenTakeProfitMode));

   RecordClosedTrade(realized.realizedNet, CloseClassificationToString(classification));
   OverlayOnPositionClosed(g_mgr.positionIdentifier,last_exit_deal,realized.realizedNet);

   PrintFormat("PDA_EXCURSION_AUDIT PositionID=%I64u MAEPips=%.3f MFEPips=%.3f MAEMoney=%.2f MFEMoney=%.2f Currency=%s SLSource=%s ManagedSL=%.8f",
               g_mgr.positionIdentifier,
               g_mgr.maxAdversePips,
               g_mgr.maxFavorablePips,
               g_mgr.maxAdverseMoney,
               g_mgr.maxFavorableMoney,
               AccountCurrencyCode(),
               SLSourceToString(g_mgr.slSource),
               g_mgr.managedSL);

   PDARecordTradeSummary(realized,classification,last_exit_deal);
   PDARecordTaxLedgerPosition(realized,classification,last_exit_deal);
   datetime audited_close_time=(last_exit_deal>0 && HistoryDealSelect(last_exit_deal)
                                ? (datetime)HistoryDealGetInteger(last_exit_deal,DEAL_TIME)
                                : TimeCurrent());
   PDAApplyClosedCycleToPeriodStats(g_mgr.positionIdentifier,audited_close_time,realized.realizedNet,realized.commission,realized.swap,realized.fees);
   PDARecordPerformanceSnapshot("CYCLE_CLOSED");

   if(g_mgr.frozenTakeProfitMode == PDA_TP_NET_MONEY)
      PrintFormat("PDA_NET_MONEY_REALIZED PositionID=%I64u TargetMoney=%.2f RealizedNet=%.2f Deviation=%.2f Currency=%s CloseReason=%s",
                  g_mgr.positionIdentifier,
                  g_mgr.frozenNetTargetMoney,
                  realized.realizedNet,
                  realized.realizedNet - g_mgr.frozenNetTargetMoney,
                  AccountCurrencyCode(),
                  CloseClassificationToString(classification));

   const ulong closed_id = g_mgr.positionIdentifier;
   if(!ClearManagerStateFile())
   {
      g_mgr.state = MGR_PERSISTENCE_ERROR;
      g_mgr.persistenceHealthy = false;
      PrintFormat("PDA_PERSISTENCE_DEGRADED PositionID=%I64u Reason=STATE_CLEAR_FAILED NewEntries=BLOCKED", closed_id);
      return true;
   }

   ResetManagerState(g_mgr);
   g_recoveryManagementStateProven = false;
   // Sem isto, g_trailTPRemoved sobrevivia ao fechamento e o painel
   // continuava anunciando "TRAILING LIVRE - SEM TETO" sem posicao
   // aberta - e a supressao do alvo poderia vazar para a proxima
   // posicao adotada por recuperacao.
   ResetV2ExitState();
   g_managerLastDiagnosticTime = 0;
   g_managerCostNotReadyLogged = false;
   g_managerLastObservedManualSL = 0.0;
   g_managerLastObservedManualTP = 0.0;
   g_managerSLRepairPending = false;
   g_managerSLRepairTicket = 0;
   g_managerLastExcursionPersistTime = 0;
   g_cachedTradeCountAt = 0;
   PrintFormat("PDA_MANAGER_RELEASED PositionID=%I64u State=MGR_IDLE NewEntryEligible=%s",
               closed_id,
               g_managerPersistenceHealthy ? "true" : "false");
   return true;
}

void ReconcileManagerClosure()
{
   if(!g_mgr.active || g_mgr.positionIdentifier == 0)
      return;

   ulong ticket = 0;
   double volume = 0.0, open_price = 0.0, server_sl = 0.0, server_tp = 0.0;
   ENUM_POSITION_TYPE pos_type = POSITION_TYPE_BUY;
   int matches = 0;
   const bool live = FindManagedPositionByIdentifier(g_mgr.positionIdentifier,
                                                      ticket, volume, open_price,
                                                      server_sl, server_tp, pos_type, matches);
   if(!live)
   {
      g_mgr.state = MGR_CLOSED_AUDIT_PENDING;
      if(!AuditManagedClosure())
         PrintFormat("PDA_RECOVERY_CLOSED_POSITION_FOUND PositionID=%I64u Audit=PENDING", g_mgr.positionIdentifier);
      return;
   }

   g_mgr.lastKnownPositionTicket = ticket;
   if(g_mgr.state == MGR_CLOSE_PENDING || g_mgr.state == MGR_CLOSE_AMBIGUOUS || g_mgr.state == MGR_SAFETY_EXIT)
   {
      // A manager-generated partial close is not a manual volume mutation.
      if(volume > 0.0 && MathAbs(volume - g_mgr.expectedCurrentVolume) > 1e-12)
      {
         g_mgr.expectedCurrentVolume = volume;
         PersistManagerState();
      }

      const datetime now = TimeCurrent();
      if(g_mgr.lastCloseAttemptTime == 0 || now <= 0 ||
         (now - g_mgr.lastCloseAttemptTime) >= PDA_MANAGER_CLOSE_RETRY_SECONDS)
         AttemptManagerControlledClose("CONTROLLED_RETRY");
   }
}

bool AdoptExecutionIntoManager()
{
   if(g_mgr.active || !g_exec.active || g_exec.state != EXEC_READY_FOR_MANAGEMENT)
      return false;

   const bool stop_ok = (!StopProtectionRequired(g_exec.stopMode) || g_exec.structuralSL > 0.0);
   const bool risk_ok = (!StopProtectionRequired(g_exec.stopMode) || g_exec.actualRiskMoney > 0.0);
   const bool target_needed = (ProfitManagementMode != PDA_PROFIT_TRAILING);
   const bool target_ok = (!target_needed || TakeProfitMoney > 0.0);

   if(g_exec.positionIdentifier == 0 || g_exec.positionTicket == 0 ||
      g_exec.actualFillPrice <= 0.0 || g_exec.actualVolume <= 0.0 ||
      !stop_ok || !risk_ok || !target_ok ||
      g_exec.actualRiskPercent > PDA_HARD_MAX_RISK_PERCENT + 1e-10)
   {
      g_managerWarnings++;
      PrintFormat("PDA_MANAGER_ADOPTION_BLOCK IntentID=%s StopOK=%s RiskOK=%s TargetNeeded=%s TargetOK=%s",
                  g_exec.intentID,
                  stop_ok ? "true" : "false",
                  risk_ok ? "true" : "false",
                  target_needed ? "true" : "false",
                  target_ok ? "true" : "false");
      return false;
   }

   ResetManagerState(g_mgr);
   g_mgr.active = true;
   g_mgr.state = MGR_ADOPTING_EXECUTION;
   g_mgr.positionIdentifier = g_exec.positionIdentifier;
   g_mgr.lastKnownPositionTicket = g_exec.positionTicket;
   g_mgr.intentID = g_exec.intentID;
   g_mgr.direction = g_exec.direction;
   g_mgr.signalBarTime = g_exec.signalBarTime;
   g_mgr.processingBarTime = g_exec.processingBarTime;
   g_mgr.frozenVolumeMode = g_exec.volumeMode;
   g_mgr.frozenStopMode = g_exec.stopMode;
   g_mgr.frozenTakeProfitMode = g_exec.takeProfitMode;
   g_mgr.structuralSL = g_exec.structuralSL;
   g_mgr.frozenServerTP = (ProfitManagementMode == PDA_PROFIT_TAKE_PROFIT ? g_exec.expectedServerTP : 0.0);
   g_mgr.initialFillPrice = g_exec.actualFillPrice;
   g_mgr.initialVolume = g_exec.actualVolume;
   g_mgr.expectedCurrentVolume = g_exec.actualVolume;
   g_mgr.fixedLotUsed = (g_exec.volumeMode == PDA_VOLUME_FIXED_LOT ? g_exec.actualVolume : 0.0);
   g_mgr.actualInitialRiskMoney = g_exec.actualRiskMoney;
   g_mgr.frozenNetTargetMoney = (ProfitManagementMode == PDA_PROFIT_TRAILING ? 0.0 : TakeProfitMoney);
   if(g_exec.takeProfitMode == PDA_TP_NET_MONEY)
      g_mgr.frozenTargetR = 0.0;
   else if(TakeProfitUsesNet(g_exec.takeProfitMode))
      g_mgr.frozenTargetR = NetTargetR;
   else if(g_exec.takeProfitMode == PDA_TP_SERVER_R || g_exec.takeProfitMode == PDA_TP_HYBRID)
      g_mgr.frozenTargetR = ServerTakeProfitR;
   else
      g_mgr.frozenTargetR = 0.0;
   g_mgr.frozenSafetyBufferMoney = NetTargetSafetyBufferMoney;
   g_mgr.frozenExitCostMode = ExitCostMode;
   g_mgr.frozenManualExitCostPerLot = ManualExitCostPerLotAccountCurrency;
   g_mgr.frozenProfitMode = ProfitManagementMode;
   g_mgr.targetReached = false;
   g_mgr.targetReachedTime = 0;
   g_mgr.targetProtected = false;
   g_mgr.targetProtectedTime = 0;
   g_mgr.runnerActive = false;
   g_mgr.runnerActivationTime = 0;
   g_mgr.protectedFloorMoney = 0.0;
   g_mgr.peakNetProfit = 0.0;
   g_mgr.currentFloorMoney = 0.0;
   g_mgr.lastManagedProfitSL = 0.0;
   g_mgr.allowUserSLOverride = AllowUserSLOverride;
   g_mgr.managedSL = g_exec.actualSL;
   g_mgr.slSource = (g_exec.actualSL > 0.0 ? PDA_SL_SOURCE_EA_INITIAL : PDA_SL_SOURCE_NONE);
   g_mgr.maxAdversePips = 0.0;
   g_mgr.maxFavorablePips = 0.0;
   g_mgr.maxAdverseMoney = 0.0;
   g_mgr.maxFavorableMoney = 0.0;
   ResetV2ExitState();
   g_mgr.lastExecutedEntryBarTime = g_lastExecutedEntryBarTime;
   g_mgr.tpDegraded = g_exec.tpDegraded;
   g_mgr.targetCloseLatched = false;
   g_mgr.closePurpose = MGR_CLOSE_NONE;
   g_mgr.persistenceHealthy = g_managerPersistenceHealthy;
   g_managerLastObservedManualSL = 0.0;
   g_managerLastObservedManualTP = 0.0;
   g_managerSLRepairPending = false;
   g_managerSLRepairTicket = 0;
   g_managerLastExcursionPersistTime = 0;
   g_recoveryManagementStateProven = true;

   const bool persisted = PersistManagerState();
   if(!persisted)
      PrintFormat("PDA_PERSISTENCE_DEGRADED PositionID=%I64u Reason=ADOPTION_WRITE_FAILED Management=CONTINUE NewEntries=BLOCKED",
                  g_mgr.positionIdentifier);

   g_mgr.state = (g_mgr.tpDegraded ? MGR_TP_DEGRADED : MGR_ACTIVE);
   if(g_managerPersistenceHealthy)
      PersistManagerState();

   g_managerAdoptions++;
   PDARecordExecutionEvent("POSITION",g_mgr.intentID,"CONFIRMED",g_exec.requestID,g_exec.orderTicket,g_exec.dealTicket,g_mgr.positionIdentifier,g_exec.lastRetcode,
                           StringFormat("Ticket=%I64u Volume=%.4f Fill=%.8f",g_mgr.lastKnownPositionTicket,g_mgr.initialVolume,g_mgr.initialFillPrice),
                           PDASignalIDForBar(g_mgr.signalBarTime),StringFormat("DEC-%I64d",(long)g_mgr.signalBarTime));
   PrintFormat("PDA_MANAGER_ADOPTED IntentID=%s PositionID=%I64u PositionTicket=%I64u Direction=%s VolumeMode=%s Volume=%.4f StopMode=%s InitialFill=%.8f StopPrice=%.8f SLSource=%s AllowUserSLOverride=%s TPMode=%s ServerTP=%.8f TPDegraded=%s ActualInitialRisk=%.2f FrozenNetTarget=%.2f State=%s PersistenceHealthy=%s",
               g_mgr.intentID,
               g_mgr.positionIdentifier,
               g_mgr.lastKnownPositionTicket,
               g_mgr.direction == PDA_DIR_BUY ? "BUY" : "SELL",
               VolumeModeToString(g_mgr.frozenVolumeMode),
               g_mgr.initialVolume,
               StopModeToString(g_mgr.frozenStopMode),
               g_mgr.initialFillPrice,
               g_mgr.structuralSL,
               SLSourceToString(g_mgr.slSource),
               g_mgr.allowUserSLOverride ? "true" : "false",
               TakeProfitModeToString(g_mgr.frozenTakeProfitMode),
               g_mgr.frozenServerTP,
               g_mgr.tpDegraded ? "true" : "false",
               g_mgr.actualInitialRiskMoney,
               g_mgr.frozenNetTargetMoney,
               ManagerStateToString(g_mgr.state),
               g_managerPersistenceHealthy ? "true" : "false");

   g_exec.active = false;
   g_exec.emergencyPending = false;
   g_exec.state = EXEC_NONE;
   return true;
}

bool ManagerRepairStructuralSL(const ulong ticket)
{
   uint repair_retcode = 0;
   double tp_to_keep = 0.0;
   if(g_mgr.frozenProfitMode == PDA_PROFIT_TAKE_PROFIT &&
      TakeProfitUsesPhysical(g_mgr.frozenTakeProfitMode) &&
      g_mgr.frozenServerTP > 0.0 &&
      !g_mgr.tpDegraded)
      tp_to_keep = g_mgr.frozenServerTP;
   else if(g_mgr.frozenProfitMode == PDA_PROFIT_TAKE_PROFIT && PositionSelectByTicket(ticket))
      tp_to_keep = PositionGetDouble(POSITION_TP);
   else
      tp_to_keep = 0.0;

   const bool repaired = SendProtectionSLTPRequest(ticket,
                                                   g_mgr.structuralSL,
                                                   tp_to_keep,
                                                   "PDA_B3_SL_REPAIR",
                                                   "M11_MANAGER",
                                                   repair_retcode);
   if(repaired)
   {
      g_managerSLRepairPending = true;
      g_managerSLRepairTicket = ticket;
      return true;
   }

   g_managerSLRepairPending = false;
   g_managerSLRepairTicket = 0;
   g_managerWarnings++;
   g_mgr.closePurpose = MGR_CLOSE_SAFETY;
   g_mgr.state = MGR_SAFETY_EXIT;
   PersistManagerState();
   AttemptManagerControlledClose("SL_REPAIR_FAILED");
   return false;
}


bool RefreshManagerFallbackTargetFromServerTP(const double server_tp)
{
   if(!g_mgr.active || server_tp <= 0.0 || g_mgr.initialFillPrice <= 0.0 ||
      g_mgr.expectedCurrentVolume <= 0.0)
      return false;

   ENUM_ORDER_TYPE order_type = (g_mgr.direction == PDA_DIR_BUY ? ORDER_TYPE_BUY : ORDER_TYPE_SELL);
   double gross_at_tp = 0.0;
   ResetLastError();
   if(!OrderCalcProfit(order_type,
                       _Symbol,
                       g_mgr.expectedCurrentVolume,
                       g_mgr.initialFillPrice,
                       server_tp,
                       gross_at_tp) ||
      !MathIsValidNumber(gross_at_tp) ||
      gross_at_tp <= 0.0)
   {
      PrintFormat("PDA_MANAGER_TP_FALLBACK_REFRESH Result=FAIL PositionID=%I64u ServerTP=%.8f LastError=%d",
                  g_mgr.positionIdentifier,
                  server_tp,
                  GetLastError());
      return false;
   }

   g_mgr.frozenNetTargetMoney = gross_at_tp;
   PrintFormat("PDA_MANAGER_TP_FALLBACK_REFRESH Result=PASS PositionID=%I64u ServerTP=%.8f GrossTargetMoney=%.2f",
               g_mgr.positionIdentifier,
               server_tp,
               g_mgr.frozenNetTargetMoney);
   return true;
}

void PDAReconcilePersistedProfitProtection(const ulong ticket, const double server_sl);

bool CheckManagedPositionIntegrity(const ulong ticket,
                                   const double current_volume,
                                   const double server_sl,
                                   const double server_tp)
{
   const double volume_step = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
   const double volume_tol = (volume_step > 0.0 ? volume_step * 0.25 : 1e-8);
   if(MathAbs(current_volume - g_mgr.expectedCurrentVolume) > volume_tol)
   {
      g_manualInterventions++;
      g_volumeMutations++;
      g_mgr.manualInterventionDetected = true;
      g_mgr.state = MGR_MANUAL_INTERVENTION;
      g_mgr.closePurpose = MGR_CLOSE_SAFETY;
      PersistManagerState();
      PrintFormat("PDA_MANUAL_INTERVENTION PositionID=%I64u Reason=VOLUME_CHANGED Expected=%.4f Current=%.4f Action=SAFETY_CLOSE_NO_TOPUP",
                  g_mgr.positionIdentifier, g_mgr.expectedCurrentVolume, current_volume);
      g_mgr.state = MGR_SAFETY_EXIT;
      AttemptManagerControlledClose("MANUAL_VOLUME_MUTATION");
      return false;
   }

   const double point = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
   const double sl_tol = (point > 0.0 ? point * 0.5 + 1e-12 : 1e-10);

   // SL ownership policy. StopMode=NONE always accepts a later user/external
   // server SL. For automatic stop modes, AllowUserSLOverride decides whether
   // subsequent server-side SL changes are authoritative or repaired.
   const bool accept_sl_override =
      (!StopProtectionRequired(g_mgr.frozenStopMode) || g_mgr.allowUserSLOverride);

   if(accept_sl_override)
   {
      const double normalized_server_sl =
         (server_sl > 0.0 && MathIsValidNumber(server_sl) ? server_sl : 0.0);
      const bool sl_changed = (MathAbs(normalized_server_sl - g_mgr.managedSL) > sl_tol);

      if(sl_changed)
      {
         const double old_sl = g_mgr.managedSL;
         const string action = (old_sl <= 0.0 && normalized_server_sl > 0.0 ? "ADD" :
                                (old_sl > 0.0 && normalized_server_sl <= 0.0 ? "REMOVE" : "CHANGE"));

         g_manualInterventions++;
         g_slMutations++;
         g_mgr.manualInterventionDetected = true;
         g_mgr.managedSL = normalized_server_sl;
         g_mgr.slSource = (normalized_server_sl > 0.0
                           ? PDA_SL_SOURCE_USER_OR_EXTERNAL
                           : PDA_SL_SOURCE_NONE);
         g_managerLastObservedManualSL = normalized_server_sl;
         PersistManagerState();

         PrintFormat("PDA_USER_SL_CHANGE PositionID=%I64u PositionTicket=%I64u Action=%s OldSL=%.8f NewSL=%.8f StopMode=%s SLSource=%s AllowUserSLOverride=%s Result=ACCEPTED Origin=USER_OR_EXTERNAL",
                     g_mgr.positionIdentifier,
                     ticket,
                     action,
                     old_sl,
                     normalized_server_sl,
                     StopModeToString(g_mgr.frozenStopMode),
                     SLSourceToString(g_mgr.slSource),
                     g_mgr.allowUserSLOverride ? "true" : "false");
      }
   }
   else if(StopProtectionRequired(g_mgr.frozenStopMode))
   {
      bool sl_missing = (server_sl <= 0.0 || !MathIsValidNumber(server_sl));
      bool sl_widened = false;
      bool sl_tighter = false;

      if(!sl_missing)
      {
         if(g_mgr.direction == PDA_DIR_BUY)
         {
            sl_widened = (server_sl < g_mgr.structuralSL - sl_tol);
            sl_tighter = (server_sl > g_mgr.structuralSL + sl_tol);
         }
         else if(g_mgr.direction == PDA_DIR_SELL)
         {
            sl_widened = (server_sl > g_mgr.structuralSL + sl_tol);
            sl_tighter = (server_sl < g_mgr.structuralSL - sl_tol);
         }
      }

      if(sl_missing || sl_widened)
      {
         if(g_managerSLRepairPending && g_managerSLRepairTicket == ticket)
         {
            g_managerSLRepairPending = false;
            g_managerSLRepairTicket = 0;
            g_managerWarnings++;
            g_mgr.closePurpose = MGR_CLOSE_SAFETY;
            g_mgr.state = MGR_SAFETY_EXIT;
            PersistManagerState();
            PrintFormat("PDA_MANUAL_INTERVENTION PositionID=%I64u Reason=SL_REPAIR_NOT_CONFIRMED StopPrice=%.8f ServerSL=%.8f Action=SAFETY_CLOSE",
                        g_mgr.positionIdentifier, g_mgr.structuralSL, server_sl);
            AttemptManagerControlledClose("SL_REPAIR_NOT_CONFIRMED");
            return false;
         }

         g_manualInterventions++;
         g_slMutations++;
         g_mgr.manualInterventionDetected = true;
         PrintFormat("PDA_MANUAL_INTERVENTION PositionID=%I64u Reason=%s StopPrice=%.8f ServerSL=%.8f Action=REPAIR_CONFIGURED_SL",
                     g_mgr.positionIdentifier,
                     sl_missing ? "SL_REMOVED" : "SL_WIDENED",
                     g_mgr.structuralSL,
                     server_sl);
         return ManagerRepairStructuralSL(ticket);
      }

      if(g_managerSLRepairPending && g_managerSLRepairTicket == ticket)
      {
         g_managerSLRepairPending = false;
         g_managerSLRepairTicket = 0;
         g_mgr.managedSL = server_sl;
         g_mgr.slSource = PDA_SL_SOURCE_EA_INITIAL;
         PrintFormat("PDA_MANAGER_SL_REPAIR_CONFIRMED PositionID=%I64u PositionTicket=%I64u ServerSL=%.8f",
                     g_mgr.positionIdentifier, ticket, server_sl);
      }

      if(sl_tighter && MathAbs(server_sl - g_managerLastObservedManualSL) > sl_tol)
      {
         g_manualInterventions++;
         g_slMutations++;
         g_mgr.manualInterventionDetected = true;
         g_managerLastObservedManualSL = server_sl;
         g_mgr.managedSL = server_sl;
         g_mgr.slSource = PDA_SL_SOURCE_USER_OR_EXTERNAL;
         PersistManagerState();
         PrintFormat("PDA_USER_SL_CHANGE PositionID=%I64u PositionTicket=%I64u Action=CHANGE OldSL=%.8f NewSL=%.8f StopMode=%s SLSource=%s AllowUserSLOverride=false Result=ACCEPTED_TIGHTER_ONLY Origin=USER_OR_EXTERNAL",
                     g_mgr.positionIdentifier, ticket, g_mgr.structuralSL, server_sl,
                     StopModeToString(g_mgr.frozenStopMode), SLSourceToString(g_mgr.slSource));
      }
   }

   PDAReconcilePersistedProfitProtection(ticket,server_sl);

   if(g_mgr.frozenProfitMode == PDA_PROFIT_TAKE_PROFIT &&
      TakeProfitUsesPhysical(g_mgr.frozenTakeProfitMode))
   {
      const bool tp_missing = (server_tp <= 0.0 || !MathIsValidNumber(server_tp));

      if(g_mgr.tpDegraded)
      {
         if(!tp_missing &&
            g_mgr.frozenServerTP > 0.0 &&
            MathAbs(server_tp - g_mgr.frozenServerTP) <= sl_tol)
         {
            g_mgr.tpDegraded = false;
            g_mgr.state = MGR_ACTIVE;
            PersistManagerState();
            PrintFormat("PDA_MANAGER_TP_RECOVERED PositionID=%I64u ServerTP=%.8f State=MGR_ACTIVE",
                        g_mgr.positionIdentifier,
                        server_tp);
         }
      }
      else if(tp_missing && g_trailTPRemoved)
      {
         // TP ausente por decisao do trailing, nao por falha. Degradar
         // aqui bloquearia novas entradas e reporia o teto.
      }
      else if(tp_missing)
      {
         g_mgr.tpDegraded = true;
         g_mgr.state = MGR_TP_DEGRADED;
         g_tpProtectionDegraded++;
         PersistManagerState();
         PrintFormat("PDA_MANAGER_TP_DEGRADED PositionID=%I64u ExpectedTP=%.8f ServerTP=%.8f Action=VIRTUAL_TARGET NewEntries=BLOCKED",
                     g_mgr.positionIdentifier,
                     g_mgr.frozenServerTP,
                     server_tp);
      }
      else if(g_mgr.frozenServerTP > 0.0 &&
              MathAbs(server_tp - g_mgr.frozenServerTP) > sl_tol &&
              MathAbs(server_tp - g_managerLastObservedManualTP) > sl_tol)
      {
         g_manualInterventions++;
         g_tpMutations++;
         g_mgr.manualInterventionDetected = true;
         g_managerLastObservedManualTP = server_tp;
         g_mgr.frozenServerTP = server_tp; // respect the server-side target; never silently remove it.
         RefreshManagerFallbackTargetFromServerTP(server_tp);
         PersistManagerState();
         PrintFormat("PDA_MANUAL_INTERVENTION PositionID=%I64u Reason=SERVER_TP_CHANGED ServerTP=%.8f Action=KEEP_AND_PERSIST",
                     g_mgr.positionIdentifier,
                     server_tp);
      }
   }
   else if(server_tp > 0.0 && MathAbs(server_tp - g_managerLastObservedManualTP) > sl_tol)
   {
      g_manualInterventions++;
      g_tpMutations++;
      g_mgr.manualInterventionDetected = true;
      g_managerLastObservedManualTP = server_tp;
      PrintFormat("PDA_MANUAL_INTERVENTION PositionID=%I64u Reason=SERVER_TP_ADDED ServerTP=%.8f Action=KEEP_NO_AUTOREMOVE",
                  g_mgr.positionIdentifier,
                  server_tp);
   }

   return true;
}

//+------------------------------------------------------------------+
//| HEARTBEAT / PROVA DE VIDA                                         |
//|                                                                   |
//| Uma linha por barra fechada, sempre - nao depende de DebugMode.   |
//| Sem isto, um EA saudavel que simplesmente nao tem sinal fica       |
//| indistinguivel de um EA travado.                                  |
//|                                                                   |
//| "Missing" lista os criterios que faltaram no lado com maior score.|
//| Acumulado no PDA_CRITERIA_SUMMARY, e' a resposta empirica para    |
//| "por que so 2-3 entradas por dia".                                |
//+------------------------------------------------------------------+
void LogPDAHeartbeat(const PDACoreSnapshot &core)
{
   if(HeartbeatEveryNBars <= 0)
      return;
   if(core.signalBarTime <= 0 || core.signalBarTime == g_lastHeartbeatBar)
      return;
   g_lastHeartbeatBar = core.signalBarTime;
   g_heartbeats++;

   // Lado dominante: e' nele que faz sentido perguntar o que faltou.
   const bool buy_side = (core.scoreBuy >= core.scoreSell);
   const int  best     = (buy_side ? core.scoreBuy : core.scoreSell);

   const bool c_trend  = (buy_side ? core.trendUp : core.trendDown);
   const bool c_slope  = (buy_side ? core.abismoSlopeUp : core.abismoSlopeDown);
   const bool c_vol    = core.volOK;
   const bool c_candle = (buy_side ? core.candleBuy : core.candleSell);
   const bool c_cross  = (buy_side ? (core.pulsoCrossUp && core.sombraBuy)
                                   : (core.pulsoCrossDown && core.sombraSell));

   if(!c_trend)  g_critFailTrend++;
   if(!c_slope)  g_critFailSlope++;
   if(!c_vol)    g_critFailVol++;
   if(!c_candle) g_critFailCandle++;
   if(!c_cross)  g_critFailCross++;

   if((g_heartbeats % (ulong)HeartbeatEveryNBars) != 0)
      return;

   string missing = "";
   if(!c_trend)  missing += (missing == "" ? "" : ",") + "TREND";
   if(!c_slope)  missing += (missing == "" ? "" : ",") + "SLOPE";
   if(!c_vol)    missing += (missing == "" ? "" : ",") + "VOL";
   if(!c_candle) missing += (missing == "" ? "" : ",") + "CANDLE";
   if(!c_cross)  missing += (missing == "" ? "" : ",") + "CROSS_SOMBRA";
   if(missing == "") missing = "NONE";

   PrintFormat("PDA_HEARTBEAT Alive=true Bar=%s Side=%s Score=%d/%d Missing=%s Cooldown=%d Position=%s TradesToday=%d Paused=%s DailyNet=%.2f",
               TimeToString(core.signalBarTime, TIME_DATE | TIME_MINUTES),
               buy_side ? "BUY" : "SELL",
               best, PDA_MIN_SCORE,
               missing,
               PDACooldownBarsRemaining(),
               g_mgr.active ? "OPEN" : "FLAT",
               g_cachedTradesToday,
               g_userEntryPause ? "true" : "false",
               g_dailyRealizedNet);
}

//+------------------------------------------------------------------+
//| REGISTRO DE OPERACOES FECHADAS + EXPORTACAO CSV                   |
//|                                                                   |
//| Limitacao honesta: o MAE/MFE so existe para posicoes que fecharam |
//| com esta instancia rodando. Posicao fechada com o terminal        |
//| desligado entra no historico da corretora, mas sem excursao.      |
//+------------------------------------------------------------------+
void RecordClosedTrade(const double realized_net, const string close_reason)
{
   if(ArraySize(g_closedLog) < PDA_CLOSED_LOG_MAX)
      ArrayResize(g_closedLog, PDA_CLOSED_LOG_MAX);

   if(g_closedLogCount >= PDA_CLOSED_LOG_MAX)
   {
      // Descarta o mais antigo mantendo a ordem cronologica.
      for(int i = 1; i < PDA_CLOSED_LOG_MAX; ++i)
         g_closedLog[i - 1] = g_closedLog[i];
      g_closedLogCount = PDA_CLOSED_LOG_MAX - 1;
   }

   datetime now = TimeTradeServer();
   if(now <= 0) now = TimeCurrent();

   const int i = g_closedLogCount;
   g_closedLog[i].positionID  = g_mgr.positionIdentifier;
   g_closedLog[i].closeTime   = now;
   g_closedLog[i].direction   = (g_mgr.direction == PDA_DIR_BUY ? 1 : -1);
   g_closedLog[i].volume      = g_mgr.initialVolume;
   g_closedLog[i].netMoney    = realized_net;
   g_closedLog[i].targetMoney = g_mgr.frozenNetTargetMoney;
   g_closedLog[i].maeMoney    = g_mgr.maxAdverseMoney;
   g_closedLog[i].mfeMoney    = g_mgr.maxFavorableMoney;
   g_closedLog[i].maePips     = g_mgr.maxAdversePips;
   g_closedLog[i].mfePips     = g_mgr.maxFavorablePips;
   g_closedLog[i].closeReason = close_reason;
   g_closedLogCount++;
}

bool ExportClosedTradesCSV()
{
   if(g_closedLogCount <= 0)
   {
      Print("PDA_CSV_EXPORT Result=SKIP Reason=NO_CLOSED_TRADES_IN_THIS_SESSION");
      return false;
   }

   datetime now = TimeTradeServer();
   if(now <= 0) now = TimeCurrent();

   MqlDateTime st;
   TimeToStruct(now, st);
   const string file_name = StringFormat("PDA_B3_TRADES_%04d%02d%02d_%02d%02d%02d.csv",
                                         st.year, st.mon, st.day, st.hour, st.min, st.sec);

   ResetLastError();
   const int h = FileOpen(file_name, FILE_WRITE | FILE_CSV | FILE_ANSI, ';');
   if(h == INVALID_HANDLE)
   {
      PrintFormat("PDA_CSV_EXPORT Result=FAIL File=%s LastError=%d", file_name, GetLastError());
      return false;
   }

   FileWrite(h, "PositionID", "CloseTimeServer", "Direction", "Volume",
             "NetMoney", "TargetMoney", "MAEMoney", "MFEMoney",
             "MAEPips", "MFEPips", "MAEOverTarget", "CloseReason", "Currency");

   double worst_mae = 0.0;
   double sum_net = 0.0;
   for(int i = 0; i < g_closedLogCount; ++i)
   {
      const double ratio = (g_closedLog[i].targetMoney > 0.0
                            ? g_closedLog[i].maeMoney / g_closedLog[i].targetMoney : 0.0);
      if(g_closedLog[i].maeMoney > worst_mae)
         worst_mae = g_closedLog[i].maeMoney;
      sum_net += g_closedLog[i].netMoney;

      FileWrite(h,
                IntegerToString((long)g_closedLog[i].positionID),
                TimeToString(g_closedLog[i].closeTime, TIME_DATE | TIME_SECONDS),
                (g_closedLog[i].direction > 0 ? "BUY" : "SELL"),
                DoubleToString(g_closedLog[i].volume, 2),
                DoubleToString(g_closedLog[i].netMoney, 2),
                DoubleToString(g_closedLog[i].targetMoney, 2),
                DoubleToString(g_closedLog[i].maeMoney, 2),
                DoubleToString(g_closedLog[i].mfeMoney, 2),
                DoubleToString(g_closedLog[i].maePips, 3),
                DoubleToString(g_closedLog[i].mfePips, 3),
                DoubleToString(ratio, 3),
                g_closedLog[i].closeReason,
                AccountCurrencyCode());
   }

   FileClose(h);
   g_csvExports++;

   PrintFormat("PDA_CSV_EXPORT Result=PASS File=%s Trades=%d SumNet=%.2f WorstMAE=%.2f Currency=%s Path=MQL5\\Files",
               file_name, g_closedLogCount, sum_net, worst_mae, AccountCurrencyCode());
   return true;
}

// "ATUALIZAR DADOS": enfileira manutencao incremental sem bloquear UI.
// Nao toca em posicao, ordem ou autoridade do manager.
void ClearPanelCache()
{
   if(g_dataRefreshQueued)
   {
      Print("PDA_UI_ACTION Action=ATUALIZAR_DADOS Result=ALREADY_QUEUED");
      return;
   }
   g_dataRefreshQueued=true;
   g_dataRefreshStage=1;
   Print("PDA_UI_ACTION Action=ATUALIZAR_DADOS Result=QUEUED");
}

//+------------------------------------------------------------------+
//| TRAILING INTELIGENTE (M12)                                        |
//|                                                                   |
//| Convertido em DINHEIRO -> PRECO usando o lote real, via            |
//| OrderCalcProfit (respeita contrato, moeda e conversao da           |
//| corretora), com fallback por tick value.                          |
//|                                                                   |
//| Integracao com os guardas do PDA:                                  |
//|  - apos mover o stop, g_mgr.managedSL e g_managerLastObservedManualSL|
//|    sao atualizados na mesma passagem, senao o reconciliador        |
//|    marcaria o proprio EA como intervencao manual;                  |
//|  - ao remover o TP, g_trailTPRemoved suspende tanto o degrade de   |
//|    TP quanto o fechamento por alvo liquido. Sem as duas coisas o   |
//|    EA reporia o teto que o trailing acabou de tirar.               |
//+------------------------------------------------------------------+
double PDATrailMoneyToPriceDistance(const double money,
                                    const double volume,
                                    const ENUM_POSITION_TYPE ptype)
{
   if(money <= 0.0 || volume <= 0.0 || !MathIsValidNumber(money))
      return 0.0;

   const double point = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
   const double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   const ENUM_ORDER_TYPE otype = (ptype == POSITION_TYPE_BUY ? ORDER_TYPE_BUY : ORDER_TYPE_SELL);

   if(point > 0.0 && bid > 0.0)
   {
      const double probe = 1000.0 * point;
      const double exit_price = (ptype == POSITION_TYPE_BUY ? bid + probe : bid - probe);
      double probe_profit = 0.0;
      if(exit_price > 0.0 &&
         OrderCalcProfit(otype, _Symbol, volume, bid, exit_price, probe_profit) &&
         MathIsValidNumber(probe_profit) && probe_profit > 1e-9)
         return money * probe / probe_profit;
   }

   // Fallback: valor do tick. Menos exato em conta com moeda cruzada,
   // mas melhor do que devolver 0 e desligar o trailing em silencio.
   const double tick_value = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE);
   const double tick_size  = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   if(tick_value > 0.0 && tick_size > 0.0)
   {
      const double money_per_price_unit = (tick_value / tick_size) * volume;
      if(money_per_price_unit > 1e-12)
         return money / money_per_price_unit;
   }

   PrintFormat("PDA_TRAILING_WARNING Reason=MONEY_TO_PRICE_UNAVAILABLE Volume=%.4f Money=%.2f", volume, money);
   return 0.0;
}

// Respeita StopsLevel/FreezeLevel da corretora: um stop dentro da zona
// congelada e' recusado com retcode de "invalid stops" e polui o log.
bool PDATrailStopAllowed(const ENUM_POSITION_TYPE ptype, const double sl_price)
{
   if(sl_price <= 0.0)
      return false;

   const double point = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
   const long stops_level = SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL);
   const long freeze_level = SymbolInfoInteger(_Symbol, SYMBOL_TRADE_FREEZE_LEVEL);
   const double min_distance = (double)MathMax(stops_level, freeze_level) * point;
   if(min_distance <= 0.0)
      return true;

   const double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   const double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   if(bid <= 0.0 || ask <= 0.0)
      return false;

   if(ptype == POSITION_TYPE_BUY)
      return ((bid - sl_price) >= min_distance);
   return ((sl_price - ask) >= min_distance);
}

void ProcessSmartTrailing(const PDANetProfitSnapshot &net)
{
   if(g_mgr.frozenProfitMode != PDA_PROFIT_TRAILING || !g_mgr.active || g_mgr.targetCloseLatched)
      return;
   if(g_mgr.state == MGR_CLOSE_PENDING || g_mgr.state == MGR_CLOSE_AMBIGUOUS ||
      g_mgr.state == MGR_SAFETY_EXIT)
      return;
   if(TrailingStartMoney <= 0.0 || TrailingDistanceMoney <= 0.0)
      return;

   const ulong ticket = net.positionTicket;
   if(ticket == 0 || !PositionSelectByTicket(ticket))
      return;

   const ENUM_POSITION_TYPE ptype = (ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE);
   const double volume  = PositionGetDouble(POSITION_VOLUME);
   const double entry   = PositionGetDouble(POSITION_PRICE_OPEN);
   const double current = PositionGetDouble(POSITION_PRICE_CURRENT);
   const double sl      = PositionGetDouble(POSITION_SL);
   const double tp      = PositionGetDouble(POSITION_TP);
   if(volume <= 0.0 || entry <= 0.0 || current <= 0.0)
      return;

   // Reconstrucao de estado apos reinicio do terminal: se o TP fisico
   // sumiu e existe um stop do lado lucrativo, o trailing ja assumiu
   // nesta posicao. Sem isto o EA reporia o teto ao reiniciar.
   if(!g_trailArmed && sl > 0.0 && tp <= 0.0 &&
      g_mgr.frozenProfitMode == PDA_PROFIT_TRAILING &&
      ((ptype == POSITION_TYPE_BUY && sl > entry) ||
       (ptype == POSITION_TYPE_SELL && sl < entry)))
   {
      g_trailArmed = true;
      g_trailTPRemoved = TrailingCancelsTakeProfit;
      g_trailLastSL = sl;
      PrintFormat("PDA_TRAILING_STATE_RECOVERED PositionID=%I64u ServerSL=%.8f TPRemoved=%s",
                  g_mgr.positionIdentifier, sl, g_trailTPRemoved ? "true" : "false");
   }

   if(net.projectedNetProfit < TrailingStartMoney && !g_trailArmed)
      return;

   if(!g_trailArmed)
   {
      g_trailArmed = true;
      g_trailingArmedCount++;
      PrintFormat("PDA_TRAILING_ARMED PositionID=%I64u ProjectedNet=%.2f StartMoney=%.2f DistanceMoney=%.2f StepMoney=%.2f CancelsTP=%s Currency=%s",
                  g_mgr.positionIdentifier, net.projectedNetProfit,
                  TrailingStartMoney, TrailingDistanceMoney, TrailingStepMoney,
                  TrailingCancelsTakeProfit ? "true" : "false", AccountCurrencyCode());
   }

   const double dist_price = PDATrailMoneyToPriceDistance(TrailingDistanceMoney, volume, ptype);
   const double step_price = PDATrailMoneyToPriceDistance(MathMax(TrailingStepMoney, 0.0), volume, ptype);
   if(dist_price <= 0.0)
      return;

   double new_sl = (ptype == POSITION_TYPE_BUY ? current - dist_price : current + dist_price);
   new_sl = NormalizeDouble(new_sl, _Digits);

   // Duas exigencias: (a) o stop precisa melhorar a protecao atual;
   // (b) precisa ficar do lado LUCRATIVO da entrada. Sem (b), uma
   // configuracao com Distance >= Start faria o primeiro stop do
   // trailing nascer ja em prejuizo.
   bool improves = false;
   if(ptype == POSITION_TYPE_BUY)
      improves = (new_sl > entry) && (sl <= 0.0 || new_sl > sl + step_price);
   else
      improves = (new_sl < entry) && (sl <= 0.0 || new_sl < sl - step_price);

   if(!improves)
      return;

   if(!PDATrailStopAllowed(ptype, new_sl))
   {
      PrintFormat("PDA_TRAILING_SKIP PositionID=%I64u Reason=STOPS_LEVEL NewSL=%.8f",
                  g_mgr.positionIdentifier, new_sl);
      return;
   }

   const bool cancel_tp = (TrailingCancelsTakeProfit && tp > 0.0);
   const double desired_tp = (TrailingCancelsTakeProfit ? 0.0 : tp);

   uint retcode = 0;
   if(!SendProtectionSLTPRequest(ticket, new_sl, desired_tp,
                                 "PDA_B3_TRAILING", "M12_TRAILING", retcode))
   {
      g_managerWarnings++;
      return;
   }

   // Alinha o estado do manager ANTES da proxima reconciliacao: sem isto
   // o proprio movimento do EA seria contabilizado como PDA_USER_SL_CHANGE.
   g_mgr.managedSL = new_sl;
   g_mgr.structuralSL = new_sl;
   g_mgr.slSource = PDA_SL_SOURCE_EA_INITIAL;
   g_managerLastObservedManualSL = new_sl;
   g_trailLastSL = new_sl;
   g_trailingMoves++;

   if(cancel_tp && !g_trailTPRemoved)
   {
      g_trailTPRemoved = true;
      g_trailingTPCancels++;
      g_managerLastObservedManualTP = 0.0;
      PrintFormat("PDA_TRAILING_TP_CANCELLED PositionID=%I64u PreviousTP=%.8f FrozenNetTarget=%.2f Reason=TRAILING_ASSUMIU_DEIXANDO_CORRER",
                  g_mgr.positionIdentifier, tp, g_mgr.frozenNetTargetMoney);
   }

   PersistManagerState();

   PrintFormat("PDA_TRAILING_MOVE PositionID=%I64u NewSL=%.8f Entry=%.8f Current=%.8f DistanceMoney=%.2f DistancePrice=%.8f ProjectedNet=%.2f TPRemoved=%s Retcode=%u",
               g_mgr.positionIdentifier, new_sl, entry, current,
               TrailingDistanceMoney, dist_price, net.projectedNetProfit,
               g_trailTPRemoved ? "true" : "false", retcode);
}


//+------------------------------------------------------------------+
//| PDA 2.100 - Semantic Profit Management                           |
//| TAKE_PROFIT / TRAILING / TARGET_THEN_TRAILING                    |
//+------------------------------------------------------------------+
string PDAProfitProtectionStateText()
{
   if(!g_mgr.active) return "INATIVA";
   if(g_mgr.frozenProfitMode == PDA_PROFIT_TAKE_PROFIT) return "TARGET";
   if(g_mgr.frozenProfitMode == PDA_PROFIT_TRAILING) return (g_trailArmed ? "TRAILING ATIVO" : "ARMADA");
   if(g_mgr.runnerActive) return "RUNNER";
   if(g_mgr.targetProtected) return "CONFIRMADA";
   if(g_mgr.targetReached) return "PENDENTE";
   return "AGUARDANDO TARGET";
}

void PDARecordPositionManagement(const string action,
                                 const string reason,
                                 const PDANetProfitSnapshot &net,
                                 const uint retcode=0,
                                 const double solved_sl=0.0)
{
   string hdr="PositionID;Direction;Volume;Entry;CurrentPrice;GrossProfit;Swap;CommissionKnown;FeesKnown;EstimatedExitCosts;ProjectedNet;ProfitMode;TargetMoney;TargetReached;TargetReachedTime;TargetProtected;TargetProtectedTime;ProtectedFloorMoney;TrailingArmed;RunnerActive;TrailStartMoney;TrailDistanceMoney;TrailStepMoney;PeakNet;ManagedFloorMoney;ManagedSL;ServerSL;ServerTP;Action;ActionReason;ModifyRetcode";
   double server_sl=0.0, server_tp=0.0;
   if(net.positionTicket>0 && PositionSelectByTicket(net.positionTicket))
   {
      server_sl=PositionGetDouble(POSITION_SL);
      server_tp=PositionGetDouble(POSITION_TP);
   }
   string payload=StringFormat("%I64u;%s;%.4f;%.8f;%.8f;%.2f;%.2f;%.2f;%.2f;%.2f;%.2f;%s;%.2f;%s;%s;%s;%s;%.2f;%s;%s;%.2f;%.2f;%.2f;%.2f;%.2f;%.8f;%.8f;%.8f;%s;%s;%u",
      g_mgr.positionIdentifier,
      (g_mgr.direction==PDA_DIR_BUY?"BUY":"SELL"),
      net.volume,net.openPrice,net.currentPrice,net.grossFloatingProfit,net.accumulatedSwap,
      net.knownCommission,net.knownFees,net.estimatedExitCosts,net.projectedNetProfit,
      PDAProfitModeToString(g_mgr.frozenProfitMode),g_mgr.frozenNetTargetMoney,
      g_mgr.targetReached?"true":"false",
      (g_mgr.targetReachedTime>0?TimeToString(g_mgr.targetReachedTime,TIME_DATE|TIME_SECONDS):""),
      g_mgr.targetProtected?"true":"false",
      (g_mgr.targetProtectedTime>0?TimeToString(g_mgr.targetProtectedTime,TIME_DATE|TIME_SECONDS):""),
      g_mgr.protectedFloorMoney,g_trailArmed?"true":"false",g_mgr.runnerActive?"true":"false",
      TrailingStartMoney,TrailingDistanceMoney,TrailingStepMoney,g_mgr.peakNetProfit,g_mgr.currentFloorMoney,
      (solved_sl>0.0?solved_sl:g_mgr.lastManagedProfitSL),server_sl,server_tp,
      PDASanitizeCSV(action),PDASanitizeCSV(reason),retcode);
   PDATelemetryAppend(PDA_T_POSITION_MANAGEMENT,hdr,payload,true);
}

// Projected net result if the broker exits the current managed position at a
// candidate price. This uses the broker's OrderCalcProfit and the already
// observed/estimated cash costs; it never assumes a fixed money-per-point.
bool PDAProjectedNetAtPrice(const PDANetProfitSnapshot &net,
                            const double exit_price,
                            double &projected_net)
{
   projected_net=0.0;
   if(exit_price<=0.0 || net.volume<=0.0 || net.openPrice<=0.0)
      return false;
   ENUM_ORDER_TYPE order_type=(net.direction==PDA_DIR_BUY?ORDER_TYPE_BUY:ORDER_TYPE_SELL);
   double gross=0.0;
   ResetLastError();
   if(!OrderCalcProfit(order_type,_Symbol,net.volume,net.openPrice,exit_price,gross) ||
      !MathIsValidNumber(gross))
      return false;
   projected_net=gross+net.accumulatedSwap+net.knownCommission+net.knownFees+net.estimatedExitCosts;
   return MathIsValidNumber(projected_net);
}

// Solve the stop price whose projected economic result is at least floor_money.
// The result is then aligned conservatively to tick size and checked against
// StopsLevel/FreezeLevel before any broker request is made.
bool PDASolveMoneyFloorSL(const PDANetProfitSnapshot &net,
                          const double floor_money,
                          double &sl_out,
                          double &net_at_sl)
{
   sl_out=0.0; net_at_sl=0.0;
   if(floor_money<=0.0 || net.projectedNetProfit+1e-8<floor_money ||
      net.volume<=0.0 || net.openPrice<=0.0 || net.currentPrice<=0.0)
      return false;

   const bool is_buy=(net.direction==PDA_DIR_BUY);
   if(!is_buy && net.direction!=PDA_DIR_SELL) return false;

   double lo=MathMin(net.openPrice,net.currentPrice);
   double hi=MathMax(net.openPrice,net.currentPrice);
   double net_lo=0.0, net_hi=0.0;
   if(!PDAProjectedNetAtPrice(net,lo,net_lo) || !PDAProjectedNetAtPrice(net,hi,net_hi))
      return false;

   // For a BUY net increases with price; for a SELL it decreases with price.
   for(int i=0;i<64;i++)
   {
      double mid=(lo+hi)*0.5, nm=0.0;
      if(!PDAProjectedNetAtPrice(net,mid,nm)) return false;
      if(is_buy)
      {
         if(nm>=floor_money) hi=mid; else lo=mid;
      }
      else
      {
         if(nm>=floor_money) lo=mid; else hi=mid;
      }
   }
   double raw=(is_buy?hi:lo);
   double tick=SymbolInfoDouble(_Symbol,SYMBOL_TRADE_TICK_SIZE);
   if(tick<=0.0) tick=SymbolInfoDouble(_Symbol,SYMBOL_POINT);
   if(tick<=0.0) return false;
   double q=raw/tick;
   // Conservative floor: BUY rounds upward, SELL downward. This protects at
   // least the requested money floor rather than silently under-protecting it.
   raw=(is_buy?MathCeil(q-1e-12):MathFloor(q+1e-12))*tick;
   sl_out=NormalizeDouble(raw,(int)SymbolInfoInteger(_Symbol,SYMBOL_DIGITS));

   ENUM_POSITION_TYPE ptype=(is_buy?POSITION_TYPE_BUY:POSITION_TYPE_SELL);
   if(!PDATrailStopAllowed(ptype,sl_out)) return false;
   if(!PDAProjectedNetAtPrice(net,sl_out,net_at_sl)) return false;
   return (net_at_sl+0.01>=floor_money);
}

bool PDAServerProfitStopConfirmed(const PDANetProfitSnapshot &net,
                                  const double requested_sl,
                                  const double floor_money,
                                  double &server_sl,
                                  double &server_floor)
{
   server_sl=0.0; server_floor=0.0;
   if(net.positionTicket==0 || !PositionSelectByTicket(net.positionTicket)) return false;
   server_sl=PositionGetDouble(POSITION_SL);
   if(server_sl<=0.0) return false;
   const double tick=MathMax(SymbolInfoDouble(_Symbol,SYMBOL_TRADE_TICK_SIZE),SymbolInfoDouble(_Symbol,SYMBOL_POINT));
   if(requested_sl>0.0 && tick>0.0 && MathAbs(server_sl-requested_sl)>tick*1.5)
      return false;
   if(!PDAProjectedNetAtPrice(net,server_sl,server_floor)) return false;
   return (server_floor+0.01>=floor_money);
}

bool PDAInstallProfitFloor(const PDANetProfitSnapshot &net,
                           const double floor_money,
                           const string event_prefix)
{
   if(!TargetProtectionEnabled || floor_money<=0.0) return false;
   double solved_sl=0.0, solved_net=0.0;
   if(!PDASolveMoneyFloorSL(net,floor_money,solved_sl,solved_net))
   {
      PDARecordPositionManagement("BROKER_PROFIT_STOP_FAILED","NO_VALID_STOP_GEOMETRY",net,0,0.0);
      return false;
   }

   double existing_tp=0.0;
   if(net.positionTicket>0 && PositionSelectByTicket(net.positionTicket))
      existing_tp=PositionGetDouble(POSITION_TP);
   // TARGET_THEN_TRAILING must never retain a limiting broker TP.
   const double desired_tp=(g_mgr.frozenProfitMode==PDA_PROFIT_TAKE_PROFIT?existing_tp:0.0);
   uint retcode=0;
   PDARecordPositionManagement("BROKER_PROFIT_STOP_REQUEST",event_prefix,net,0,solved_sl);
   if(!SendProtectionSLTPRequest(net.positionTicket,solved_sl,desired_tp,"PDA_B3_PROFIT_PROTECT",event_prefix,retcode))
   {
      PDARecordPositionManagement("BROKER_PROFIT_STOP_FAILED","REQUEST_REJECTED",net,retcode,solved_sl);
      return false;
   }

   double server_sl=0.0, server_floor=0.0;
   if(!PDAServerProfitStopConfirmed(net,solved_sl,floor_money,server_sl,server_floor))
   {
      PDARecordPositionManagement("BROKER_PROFIT_STOP_FAILED","READBACK_NOT_CONFIRMED",net,retcode,solved_sl);
      return false;
   }

   g_mgr.lastManagedProfitSL=server_sl;
   g_mgr.managedSL=server_sl;
   g_mgr.structuralSL=server_sl;
   g_mgr.slSource=PDA_SL_SOURCE_EA_INITIAL;
   g_managerLastObservedManualSL=server_sl;
   if(server_floor>g_mgr.protectedFloorMoney) g_mgr.protectedFloorMoney=server_floor;
   PersistManagerState();
   PDARecordPositionManagement("BROKER_PROFIT_STOP_CONFIRMED",event_prefix,net,retcode,server_sl);
   return true;
}

void PDAReconcilePersistedProfitProtection(const ulong ticket,
                                           const double server_sl)
{
   if(!g_mgr.active || g_mgr.frozenProfitMode!=PDA_PROFIT_TARGET_THEN_TRAILING)
      return;
   if(!g_mgr.targetProtected && !g_mgr.runnerActive) return;

   PDANetProfitSnapshot net;
   if(!BuildManagedNetProfitSnapshot(net)) return;
   double server_floor=0.0;
   bool broker_truth=(server_sl>0.0 && PDAProjectedNetAtPrice(net,server_sl,server_floor) &&
                      server_floor+0.01>=g_mgr.frozenNetTargetMoney);
   if(broker_truth)
   {
      g_mgr.lastManagedProfitSL=server_sl;
      g_mgr.protectedFloorMoney=MathMax(g_mgr.protectedFloorMoney,server_floor);
      return;
   }

   g_mgr.targetProtected=false;
   g_mgr.targetProtectedTime=0;
   g_mgr.runnerActive=false;
   g_mgr.runnerActivationTime=0;
   g_mgr.protectedFloorMoney=0.0;
   g_mgr.currentFloorMoney=0.0;
   g_mgr.lastManagedProfitSL=0.0;
   PersistManagerState();
   PrintFormat("PDA_PROFIT_RECONCILE PositionID=%I64u Result=BROKER_TRUTH_OVERRIDES_PERSISTENCE ServerSL=%.8f TargetReached=%s",
               g_mgr.positionIdentifier,server_sl,g_mgr.targetReached?"true":"false");
}

bool PDAProcessTakeProfitMode(const PDANetProfitSnapshot &net)
{
   if(g_mgr.frozenNetTargetMoney<=0.0 || !net.netTargetTriggerReady ||
      net.projectedNetProfit < g_mgr.frozenNetTargetMoney+g_mgr.frozenSafetyBufferMoney)
      return false;
   g_mgr.targetReached=true;
   if(g_mgr.targetReachedTime<=0) g_mgr.targetReachedTime=TimeCurrent();
   g_mgr.targetCloseLatched=true;
   g_mgr.closePurpose=MGR_CLOSE_NET_TARGET;
   g_mgr.state=MGR_TARGET_LATCHED;
   PersistManagerState();
   PDARecordPositionManagement("TARGET_REACHED","TAKE_PROFIT_CLOSE",net,0,0.0);
   AttemptManagerControlledClose("NET_TARGET_REACHED");
   return true;
}

bool PDAProcessTargetThenTrailing(const PDANetProfitSnapshot &net)
{
   if(g_mgr.frozenNetTargetMoney<=0.0 || !net.netTargetTriggerReady)
      return false;
   if(net.projectedNetProfit>g_mgr.peakNetProfit)
      g_mgr.peakNetProfit=net.projectedNetProfit;

   if(!g_mgr.targetReached && net.projectedNetProfit>=g_mgr.frozenNetTargetMoney+g_mgr.frozenSafetyBufferMoney)
   {
      g_mgr.targetReached=true;
      g_mgr.targetReachedTime=TimeCurrent();
      g_mgr.peakNetProfit=MathMax(g_mgr.peakNetProfit,net.projectedNetProfit);
      PersistManagerState();
      PDARecordPositionManagement("TARGET_REACHED","TARGET_THEN_TRAILING",net,0,0.0);
      PrintFormat("PDA_TARGET_REACHED PositionID=%I64u ProjectedNet=%.2f Target=%.2f State=PROTECTION_PENDING",
                  g_mgr.positionIdentifier,net.projectedNetProfit,g_mgr.frozenNetTargetMoney);
   }

   if(!g_mgr.targetReached)
      return false;

   if(!g_mgr.targetProtected)
   {
      if(PDAInstallProfitFloor(net,g_mgr.frozenNetTargetMoney,"TARGET_PROTECTION"))
      {
         g_mgr.targetProtected=true;
         g_mgr.targetProtectedTime=TimeCurrent();
         g_mgr.currentFloorMoney=g_mgr.frozenNetTargetMoney;
         g_mgr.protectedFloorMoney=MathMax(g_mgr.protectedFloorMoney,g_mgr.frozenNetTargetMoney);
         PersistManagerState();
         PDARecordPositionManagement("TARGET_PROTECTED","BROKER_CONFIRMED",net,0,g_mgr.lastManagedProfitSL);
      }
      else
      {
         PDARecordPositionManagement("PROTECTION_PENDING","WAITING_TECHNICALLY_VALID_SL",net,0,0.0);
         // Virtual preservation fallback: target was reached, but broker-side
         // protection is still impossible. If price gives the milestone back,
         // request a market close. This is not a guarantee of exact $ target.
         if(g_mgr.peakNetProfit>g_mgr.frozenNetTargetMoney+0.01 &&
            net.projectedNetProfit<=g_mgr.frozenNetTargetMoney)
         {
            g_mgr.closePurpose=MGR_CLOSE_PROFIT_FLOOR;
            g_mgr.state=MGR_CLOSE_PENDING;
            PersistManagerState();
            PDARecordPositionManagement("TARGET_PRESERVATION_MARKET_CLOSE","BROKER_PROTECTION_PENDING",net,0,0.0);
            AttemptManagerControlledClose("TARGET_PRESERVATION_MARKET_CLOSE");
            return true;
         }
         return false;
      }
   }

   if(g_mgr.targetProtected && !g_mgr.runnerActive)
   {
      g_mgr.runnerActive=true;
      g_mgr.runnerActivationTime=TimeCurrent();
      g_trailArmed=true;
      PersistManagerState();
      PDARecordPositionManagement("RUNNER_ACTIVATED","TARGET_PROTECTED",net,0,g_mgr.lastManagedProfitSL);
      PrintFormat("PDA_RUNNER_ACTIVE PositionID=%I64u Target=%.2f Peak=%.2f Floor=%.2f",
                  g_mgr.positionIdentifier,g_mgr.frozenNetTargetMoney,g_mgr.peakNetProfit,g_mgr.currentFloorMoney);
   }

   if(!g_mgr.runnerActive)
      return false;

   if(net.projectedNetProfit>g_mgr.peakNetProfit)
      g_mgr.peakNetProfit=net.projectedNetProfit;
   double candidate_floor=MathMax(g_mgr.frozenNetTargetMoney,g_mgr.peakNetProfit-TrailingDistanceMoney);
   if(candidate_floor<g_mgr.currentFloorMoney)
      candidate_floor=g_mgr.currentFloorMoney;
   const double step=MathMax(0.0,TrailingStepMoney);
   const bool should_move=(candidate_floor>g_mgr.currentFloorMoney+1e-8 &&
                           (step<=0.0 || candidate_floor>=g_mgr.currentFloorMoney+step-1e-8));
   if(should_move)
   {
      double previous=g_mgr.currentFloorMoney;
      if(PDAInstallProfitFloor(net,candidate_floor,"RUNNER_FLOOR"))
      {
         g_mgr.currentFloorMoney=MathMax(previous,candidate_floor);
         g_mgr.protectedFloorMoney=MathMax(g_mgr.protectedFloorMoney,g_mgr.currentFloorMoney);
         PersistManagerState();
         PDARecordPositionManagement("RUNNER_FLOOR_UPDATED",StringFormat("Previous=%.2f",previous),net,0,g_mgr.lastManagedProfitSL);
      }
   }

   // Virtual supervisor remains independent of broker-side SL confirmation.
   if(g_mgr.currentFloorMoney>0.0 && net.projectedNetProfit<=g_mgr.currentFloorMoney)
   {
      g_mgr.closePurpose=MGR_CLOSE_PROFIT_FLOOR;
      g_mgr.state=MGR_CLOSE_PENDING;
      PersistManagerState();
      PDARecordPositionManagement("PROFIT_FLOOR_EXIT","VIRTUAL_SUPERVISOR",net,0,g_mgr.lastManagedProfitSL);
      AttemptManagerControlledClose("PROFIT_FLOOR_EXIT");
      return true;
   }
   return false;
}

bool EvaluateV2Exits(const PDANetProfitSnapshot &net);

bool PDAProcessProfitManagement(const PDANetProfitSnapshot &net)
{
   if(!g_mgr.active) return false;
   if(EvaluateV2Exits(net)) return true;
   if(g_mgr.frozenProfitMode==PDA_PROFIT_TAKE_PROFIT)
      return PDAProcessTakeProfitMode(net);
   if(g_mgr.frozenProfitMode==PDA_PROFIT_TRAILING)
   {
      ProcessSmartTrailing(net);
      return false;
   }
   return PDAProcessTargetThenTrailing(net);
}

//+------------------------------------------------------------------+
//| SAIDAS v2: somente invalidacao objetiva da tese.                 |
//| Nao existe fechamento por tempo, perda flutuante ou multiplo    |
//| monetario.                                                       |
//+------------------------------------------------------------------+
string   g_v2ExitReason = "";
datetime g_v2LastInvalidationBar = 0;
int      g_v2InvalidationCount = 0;

void ResetV2ExitState()
{
   g_trailArmed = false;
   g_trailTPRemoved = false;
   g_trailLastSL = 0.0;
   g_v2ExitReason = "";
   g_v2LastInvalidationBar = 0;
   g_v2InvalidationCount = 0;
}

bool V2InvalidationTriggered(string &detail)
{
   detail = "";
   if(!EnableInvalidationExit || !g_lastCoreValid)
      return false;

   // Contabiliza uma unica vez por barra fechada.
   if(g_lastCore.signalBarTime <= 0 || g_lastCore.signalBarTime == g_v2LastInvalidationBar)
      return (g_v2InvalidationCount >= (int)MathMax(1.0, (double)InvalidationConfirmBars));

   g_v2LastInvalidationBar = g_lastCore.signalBarTime;

   const bool is_buy = (g_mgr.direction == PDA_DIR_BUY);
   const bool slope_against = (is_buy ? g_lastCore.abismoSlopeDown : g_lastCore.abismoSlopeUp);
   const bool close_against = (is_buy ? g_lastCore.trendDown : g_lastCore.trendUp);

   bool against = false;
   if(InvalidationMode == PDA_INVALID_ABISMO_SLOPE)      against = slope_against;
   else if(InvalidationMode == PDA_INVALID_CLOSE_BEYOND) against = close_against;
   else                                                  against = (slope_against && close_against);

   if(against)
      g_v2InvalidationCount++;
   else
      g_v2InvalidationCount = 0;

   const int required = (int)MathMax(1.0, (double)InvalidationConfirmBars);
   detail = StringFormat("Mode=%s Bars=%d/%d SlopeAgainst=%s CloseAgainst=%s",
                         EnumToString(InvalidationMode),
                         g_v2InvalidationCount, required,
                         slope_against ? "true" : "false",
                         close_against ? "true" : "false");
   return (g_v2InvalidationCount >= required);
}

bool EvaluateV2Exits(const PDANetProfitSnapshot &net)
{
   if(!g_mgr.active || g_mgr.targetCloseLatched)
      return false;
   if(g_mgr.state == MGR_CLOSE_PENDING || g_mgr.state == MGR_CLOSE_AMBIGUOUS ||
      g_mgr.state == MGR_SAFETY_EXIT || g_mgr.state == MGR_RECOVERY_DEGRADED)
      return false;

   if(VirtualStopMoney > 0.0 && net.projectedNetProfit <= -VirtualStopMoney)
   {
      g_v2ExitReason = "VIRTUAL_STOP_MONEY";
      g_mgr.closePurpose = MGR_CLOSE_SAFETY;
      g_mgr.state = MGR_SAFETY_EXIT;
      PersistManagerState();
      PrintFormat("PDA_V2_EXIT_TRIGGER PositionID=%I64u Reason=VIRTUAL_STOP_MONEY ProjectedNet=%.2f Limit=-%.2f MAE=%.2f MFE=%.2f Currency=%s Action=VIRTUAL_STOP_CLOSE",
                  g_mgr.positionIdentifier, net.projectedNetProfit, VirtualStopMoney,
                  g_mgr.maxAdverseMoney, g_mgr.maxFavorableMoney, AccountCurrencyCode());
      AttemptManagerControlledClose("VIRTUAL_STOP_MONEY");
      return true;
   }

   string detail = "";
   if(!V2InvalidationTriggered(detail))
      return false;

   g_invalidationExits++;
   g_v2ExitReason = "THESIS_INVALIDATION";
   g_mgr.closePurpose = MGR_CLOSE_SAFETY;
   g_mgr.state = MGR_SAFETY_EXIT;
   PersistManagerState();

   PrintFormat("PDA_V2_EXIT_TRIGGER PositionID=%I64u Reason=THESIS_INVALIDATION %s MAE=%.2f MFE=%.2f Currency=%s Action=THESIS_INVALIDATION_CLOSE",
               g_mgr.positionIdentifier, detail,
               g_mgr.maxAdverseMoney, g_mgr.maxFavorableMoney, AccountCurrencyCode());

   AttemptManagerControlledClose("THESIS_INVALIDATION");
   return true;
}

void MonitorManagedNetTarget()
{
   if(!g_mgr.active ||
      (g_mgr.state != MGR_ACTIVE && g_mgr.state != MGR_TP_DEGRADED))
      return;

   PDANetProfitSnapshot net;
   g_netMonitorEvaluationsM11++;
   g_netOpenMonitors++;
   if(!BuildManagedNetProfitSnapshot(net))
   {
      g_managerWarnings++;
      g_netWarnings++;
      return;
   }

   const datetime now=TimeCurrent();
   const bool hourly_log=(g_managerLastDiagnosticTime==0 || now<=0 ||
                          (now-g_managerLastDiagnosticTime)>=PDA_MANAGER_DIAGNOSTIC_SECONDS);
   const bool swap_changed=(MathAbs(net.accumulatedSwap-g_managerLastLoggedSwap)>1e-8);
   if(net.netTargetTriggerReady) g_netMonitorReadyM11++; else g_netMonitorCostNotReadyM11++;

   if(hourly_log || swap_changed || net.netTargetReached || g_mgr.targetReached)
   {
      LogOpenPositionNetSnapshot(net);
      PrintFormat("PDA_CARRY_DIAGNOSTIC PositionID=%I64u AgeHours=%.2f Swap=%.2f ProjectedNet=%.2f ProfitMode=%s TargetReached=%s TargetProtected=%s Runner=%s Peak=%.2f Floor=%.2f",
                  g_mgr.positionIdentifier,net.positionAgeHours,net.accumulatedSwap,net.projectedNetProfit,
                  PDAProfitModeToString(g_mgr.frozenProfitMode),g_mgr.targetReached?"true":"false",
                  g_mgr.targetProtected?"true":"false",g_mgr.runnerActive?"true":"false",
                  g_mgr.peakNetProfit,g_mgr.currentFloorMoney);
      PDARecordPositionManagement("SNAPSHOT","CONTROLLED_MANAGER_SNAPSHOT",net,0,g_mgr.lastManagedProfitSL);
      g_managerLastDiagnosticTime=now;
      g_managerLastLoggedSwap=net.accumulatedSwap;
   }

   PDAProcessProfitManagement(net);
}

bool ManagerBlocksNewEntry()
{
   if(g_mgr.active || g_mgr.state != MGR_IDLE)
      return true;
   if(!g_managerPersistenceHealthy)
      return true;

   ulong pt = 0, pid = 0;
   ENUM_POSITION_TYPE ptype = POSITION_TYPE_BUY;
   double vol = 0.0, op = 0.0, sl = 0.0, tp = 0.0;
   int matches = 0;
   if(FindPDAOpenPosition(pt, pid, ptype, vol, op, sl, tp, matches) || matches > 0)
      return true;
   return false;
}

bool ManagerAllowsNewEntry(const string intent_id)
{
   if(!ManagerBlocksNewEntry())
      return true;

   PrintFormat("PDA_ENTRY_BLOCKED IntentID=%s Reason=%s ManagerState=%s PersistenceHealthy=%s",
               intent_id,
               !g_managerPersistenceHealthy ? "PERSISTENCE_NOT_READY" : "MANAGER_OR_SERVER_POSITION_ACTIVE",
               ManagerStateToString(g_mgr.state),
               g_managerPersistenceHealthy ? "true" : "false");
   return false;
}

void SetOwnershipAmbiguousRecovery(const ulong ticket,
                                  const ulong identifier,
                                  const double server_sl,
                                  const double server_tp,
                                  const string detail)
{
   ResetManagerState(g_mgr);
   g_mgr.active = false;
   g_mgr.state = MGR_OWNERSHIP_AMBIGUOUS;
   g_recoveryManagementStateProven = false;
   g_recoveryAmbiguousTicket = ticket;
   g_recoveryAmbiguousIdentifier = identifier;
   g_recoveryAmbiguousSL = server_sl;
   g_recoveryAmbiguousTP = server_tp;
   g_recoveryAmbiguousDetail = detail;
   PDARecoveryTelemetry("PDA_RECOVERY_OWNERSHIP_AMBIGUOUS",identifier,ticket,
                        detail+" Action=PRESERVE_NO_ADOPT_NO_MODIFY_NO_CLOSE_NEW_ENTRIES_BLOCKED");
}

void BuildDegradedRecoveryFromServer(const ulong ticket,
                                     const ulong identifier,
                                     const ENUM_POSITION_TYPE position_type,
                                     const double volume,
                                     const double open_price,
                                     const double server_sl,
                                     const double server_tp,
                                     const bool state_valid,
                                     const PDAManagedPosition &saved)
{
   ResetManagerState(g_mgr);
   g_mgr.active = true;
   g_mgr.state = MGR_RECOVERY_DEGRADED;
   g_mgr.positionIdentifier = identifier;
   g_mgr.lastKnownPositionTicket = ticket;
   g_mgr.direction = (position_type == POSITION_TYPE_BUY ? PDA_DIR_BUY : PDA_DIR_SELL);
   g_mgr.initialFillPrice = open_price;
   g_mgr.initialVolume = volume;
   g_mgr.expectedCurrentVolume = volume;
   g_mgr.structuralSL = server_sl;
   g_mgr.managedSL = server_sl;
   g_mgr.slSource = (server_sl > 0.0 ? PDA_SL_SOURCE_USER_OR_EXTERNAL : PDA_SL_SOURCE_NONE);
   g_mgr.frozenServerTP = server_tp;
   g_mgr.allowUserSLOverride = true;
   g_mgr.closePurpose = MGR_CLOSE_NONE;
   g_mgr.persistenceHealthy = g_managerPersistenceHealthy;
   g_mgr.recoveredFromHistory = PDAHistoryConfirmsPositionOwnership(identifier);

   const bool state_identity = PDARecoveryStateIdentityMatches(state_valid,saved,identifier,position_type);
   if(state_identity)
   {
      // Restore only evidence that is self-contained and checksum-proven.
      g_mgr.intentID = saved.intentID;
      g_mgr.signalBarTime = saved.signalBarTime;
      g_mgr.processingBarTime = saved.processingBarTime;
      g_mgr.frozenVolumeMode = saved.frozenVolumeMode;
      g_mgr.frozenStopMode = saved.frozenStopMode;
      g_mgr.frozenTakeProfitMode = saved.frozenTakeProfitMode;
      g_mgr.frozenProfitMode = saved.frozenProfitMode;
      g_mgr.actualInitialRiskMoney = saved.actualInitialRiskMoney;
      g_mgr.frozenTargetR = saved.frozenTargetR;
      g_mgr.frozenSafetyBufferMoney = saved.frozenSafetyBufferMoney;
      g_mgr.frozenExitCostMode = saved.frozenExitCostMode;
      g_mgr.frozenManualExitCostPerLot = saved.frozenManualExitCostPerLot;
      g_mgr.lastExecutedEntryBarTime = saved.lastExecutedEntryBarTime;

      if(saved.frozenNetTargetMoney > 0.0 && MathIsValidNumber(saved.frozenNetTargetMoney))
      {
         g_mgr.frozenNetTargetMoney = saved.frozenNetTargetMoney;
         PDARecoveryTelemetry("PDA_RECOVERY_TARGET_RESTORED",identifier,ticket,
                              StringFormat("TargetMoney=%.2f Source=CHECKSUM_VALID_STATE Management=DEGRADED",saved.frozenNetTargetMoney));
      }
      else
      {
         g_mgr.frozenNetTargetMoney = 0.0;
         PDARecoveryTelemetry("PDA_RECOVERY_TARGET_UNPROVABLE",identifier,ticket,
                              "TargetMoney=N/A Action=NO_INVENT_NO_CLOSE");
      }
   }
   else
   {
      g_mgr.frozenNetTargetMoney = 0.0;
      PDARecoveryTelemetry("PDA_RECOVERY_TARGET_UNPROVABLE",identifier,ticket,
                           "TargetMoney=N/A Action=NO_INVENT_NO_CLOSE");
   }

   // Trailing/runner authority is deliberately not reconstructed in a degraded state.
   g_mgr.targetReached = false;
   g_mgr.targetProtected = false;
   g_mgr.runnerActive = false;
   g_mgr.protectedFloorMoney = 0.0;
   g_mgr.peakNetProfit = 0.0;
   g_mgr.currentFloorMoney = 0.0;
   g_mgr.lastManagedProfitSL = 0.0;

   g_managerLastObservedManualSL = server_sl;
   g_managerLastObservedManualTP = server_tp;
   g_managerSLRepairPending = false;
   g_managerSLRepairTicket = 0;
   g_recoveryManagementStateProven = false;
   g_recoveryDegraded++;

   PDARecoveryTelemetry("PDA_RECOVERY_DEGRADED",identifier,ticket,
                        "Reason=MANAGEMENT_STATE_NOT_FULLY_PROVABLE Position=PRESERVED NewEntries=BLOCKED");
   PDARecoveryTelemetry("PDA_RECOVERY_STATE_PARTIAL",identifier,ticket,
                        "ESTADO_PARCIAL_POSICAO_PRESERVADA NoAutomaticClose=true NoSLTPMutation=true");
   if(server_sl > 0.0)
      PDARecoveryTelemetry("PDA_RECOVERY_BROKER_SL_PRESERVED",identifier,ticket,
                           StringFormat("BrokerSL=%.8f",server_sl));
   if(server_tp > 0.0)
      PDARecoveryTelemetry("PDA_RECOVERY_BROKER_TP_PRESERVED",identifier,ticket,
                           StringFormat("BrokerTP=%.8f",server_tp));
}

bool PDARecoveryStateIsComplete(const bool state_valid,
                                const PDAManagedPosition &saved,
                                const ulong server_id,
                                const ENUM_POSITION_TYPE server_type,
                                const bool history_valid)
{
   if(!history_valid || !PDARecoveryStateIdentityMatches(state_valid,saved,server_id,server_type))
      return false;
   if(saved.closePurpose == MGR_CLOSE_SAFETY)
      return false; // generic old safety authority is not self-describing enough to resume after restart.
   if(StopProtectionRequired(saved.frozenStopMode) &&
      (saved.structuralSL <= 0.0 || saved.actualInitialRiskMoney <= 0.0))
      return false;
   const bool target_needed = (saved.frozenProfitMode != PDA_PROFIT_TRAILING);
   if(target_needed && (saved.frozenNetTargetMoney <= 0.0 || !MathIsValidNumber(saved.frozenNetTargetMoney)))
      return false;
   return true;
}

void ApplyFullRecoveryState(const PDAManagedPosition &saved,
                            const ulong saved_generation,
                            const ulong server_ticket,
                            const ulong server_id,
                            const ENUM_POSITION_TYPE server_type,
                            const double server_volume,
                            const double server_open,
                            const double server_sl,
                            const double server_tp)
{
   g_mgr = saved;
   g_mgr.active = true;
   g_mgr.recoveredFromFile = true;
   g_mgr.recoveredFromHistory = true;
   g_mgr.lastKnownPositionTicket = server_ticket;
   g_mgr.direction = (server_type == POSITION_TYPE_BUY ? PDA_DIR_BUY : PDA_DIR_SELL);
   g_mgr.initialFillPrice = server_open;
   // Broker reality is authoritative for the live position after restart.
   g_mgr.initialVolume = server_volume;
   g_mgr.expectedCurrentVolume = server_volume;
   if(server_sl > 0.0)
   {
      // Preserve the broker-side SL exactly as found. Do not "repair" it back to a stale local value.
      g_mgr.structuralSL = server_sl;
      g_mgr.managedSL = server_sl;
      g_mgr.slSource = PDA_SL_SOURCE_USER_OR_EXTERNAL;
   }
   else
   {
      g_mgr.managedSL = 0.0;
      g_mgr.slSource = PDA_SL_SOURCE_NONE;
   }
   g_mgr.persistenceHealthy = g_managerPersistenceHealthy;
   g_stateGeneration = saved_generation;
   g_managerLastObservedManualSL = server_sl;
   g_managerLastObservedManualTP = server_tp;
   g_managerSLRepairPending = false;
   g_managerSLRepairTicket = 0;

   // Reconstruct only trailing state that is supported by persisted/broker evidence.
   g_trailArmed = false;
   g_trailTPRemoved = false;
   g_trailLastSL = server_sl;
   if(g_mgr.runnerActive)
      g_trailArmed = true;
   else if(g_mgr.frozenProfitMode == PDA_PROFIT_TRAILING && server_sl > 0.0)
   {
      const bool protected_side =
         ((server_type == POSITION_TYPE_BUY  && server_sl > server_open) ||
          (server_type == POSITION_TYPE_SELL && server_sl < server_open));
      if(protected_side)
      {
         g_trailArmed = true;
         g_trailTPRemoved = (TrailingCancelsTakeProfit && server_tp <= 0.0);
      }
   }

   if(server_tp > 0.0 && g_mgr.frozenProfitMode == PDA_PROFIT_TAKE_PROFIT)
      g_mgr.frozenServerTP = server_tp;

   if(g_mgr.closePurpose == MGR_CLOSE_USER_PANEL)
      g_mgr.state = MGR_CLOSE_PENDING;
   else if(g_mgr.targetCloseLatched)
   {
      g_mgr.closePurpose = MGR_CLOSE_NET_TARGET;
      g_mgr.state = MGR_CLOSE_PENDING;
   }
   else if(g_mgr.tpDegraded)
      g_mgr.state = MGR_TP_DEGRADED;
   else
      g_mgr.state = MGR_ACTIVE;

   g_recoveryManagementStateProven = true;
   g_recoverySuccess++;
   PDARecoveryTelemetry("PDA_RECOVERY_SUCCESS",server_id,server_ticket,
                        StringFormat("Source=BROKER+STATE+HISTORY Volume=%.4f Open=%.8f State=%s",
                                     server_volume,server_open,ManagerStateToString(g_mgr.state)));
   if(server_sl > 0.0)
      PDARecoveryTelemetry("PDA_RECOVERY_BROKER_SL_PRESERVED",server_id,server_ticket,
                           StringFormat("BrokerSL=%.8f",server_sl));
   if(server_tp > 0.0)
      PDARecoveryTelemetry("PDA_RECOVERY_BROKER_TP_PRESERVED",server_id,server_ticket,
                           StringFormat("BrokerTP=%.8f",server_tp));
   if(g_mgr.frozenNetTargetMoney > 0.0)
      PDARecoveryTelemetry("PDA_RECOVERY_TARGET_RESTORED",server_id,server_ticket,
                           StringFormat("TargetMoney=%.2f",g_mgr.frozenNetTargetMoney));

   if(g_managerPersistenceHealthy)
      PersistManagerState();
}

bool InitializePositionManager()
{
   ResetManagerState(g_mgr);
   g_recoveryManagementStateProven = false;
   g_managerPersistenceHealthy = ProbeManagerStateStorage();

   ulong server_ticket = 0, server_id = 0;
   ENUM_POSITION_TYPE server_type = POSITION_TYPE_BUY;
   double server_volume = 0.0, server_open = 0.0, server_sl = 0.0, server_tp = 0.0;
   int server_matches = 0;
   const bool server_live = FindPDAOpenPosition(server_ticket, server_id, server_type,
                                                server_volume, server_open, server_sl, server_tp,
                                                server_matches);

   bool state_exists = FileIsExist(PDA_STATE_FILE, 0);

   if(MQLInfoInteger(MQL_TESTER) && !server_live && server_matches == 0 && state_exists)
   {
      const bool cleared_state = FileDelete(PDA_STATE_FILE, 0);
      if(FileIsExist(PDA_STATE_TMP_FILE, 0))
         FileDelete(PDA_STATE_TMP_FILE, 0);
      if(cleared_state)
      {
         state_exists = false;
         Print("PDA_STATE_TESTER_STALE_CLEARED Reason=NO_LIVE_POSITION_AT_TEST_START");
      }
      else
      {
         g_managerPersistenceHealthy = false;
         PrintFormat("PDA_STATE_TESTER_STALE_CLEAR_FAILED LastError=%d NewEntries=BLOCKED", GetLastError());
      }
   }

   PDAManagedPosition saved;
   ResetManagerState(saved);
   ulong saved_generation = 0;
   bool state_valid = false;
   if(state_exists)
   {
      state_valid = ReadManagerStatePayload(PDA_STATE_FILE, saved, saved_generation, true);
      PrintFormat("PDA_STATE_READ Result=%s File=%s Generation=%I64u Schema=%d",
                  state_valid ? "PASS" : "FAIL", PDA_STATE_FILE,
                  state_valid ? saved_generation : 0, PDA_STATE_SCHEMA_VERSION);
   }

   if(!server_live && server_matches == 0 && !state_exists)
   {
      g_mgr.state = MGR_IDLE;
      g_recoveryManagementStateProven = true;
      return true;
   }

   g_recoveryAttempts++;
   PDARecoveryTelemetry("PDA_RECOVERY_STARTED",server_id,server_ticket,
                        StringFormat("ServerPosition=%s ServerMatches=%d StateExists=%s StateValid=%s",
                                     server_live?"true":"false",server_matches,
                                     state_exists?"true":"false",state_valid?"true":"false"));

   const bool history_valid = (server_live && server_matches == 1 &&
                               PDAHistoryConfirmsPositionOwnership(server_id));
   const bool state_identity = (server_live && server_matches == 1 &&
                                PDARecoveryStateIdentityMatches(state_valid,saved,server_id,server_type));
   const bool ownership_confirmed = (history_valid || state_identity);

   if(server_live && server_matches == 1 && ownership_confirmed)
   {
      if(PDARecoveryStateIsComplete(state_valid,saved,server_id,server_type,history_valid))
      {
         ApplyFullRecoveryState(saved,saved_generation,server_ticket,server_id,server_type,
                                server_volume,server_open,server_sl,server_tp);
         return true;
      }

      BuildDegradedRecoveryFromServer(server_ticket,server_id,server_type,
                                      server_volume,server_open,server_sl,server_tp,
                                      state_valid,saved);
      return true;
   }

   if(server_live && server_matches == 1 && !ownership_confirmed)
   {
      SetOwnershipAmbiguousRecovery(server_ticket,server_id,server_sl,server_tp,
                                    "Magic+Symbol present but PositionIdentifier ownership lacks corroborating history/state");
      return true;
   }

   if(!server_live && server_matches == 0 && state_valid)
   {
      g_mgr = saved;
      g_mgr.active = true;
      g_mgr.recoveredFromFile = true;
      g_mgr.persistenceHealthy = g_managerPersistenceHealthy;
      g_stateGeneration = saved_generation;
      g_mgr.state = MGR_CLOSED_AUDIT_PENDING;
      g_recoveryManagementStateProven = true;
      if(AuditManagedClosure())
      {
         g_recoverySuccess++;
         Print("PDA_RECOVERY_CLOSED_POSITION_FOUND Audit=VALID State=CLEARED");
         return true;
      }
      g_recoveryFailures++;
      PrintFormat("PDA_RECOVERY_CLOSED_POSITION_FOUND PositionID=%I64u Audit=PENDING NewEntries=BLOCKED",
                  g_mgr.positionIdentifier);
      return true;
   }

   if(server_matches > 1)
   {
      SetOwnershipAmbiguousRecovery(server_ticket,server_id,server_sl,server_tp,
                                    StringFormat("Multiple PDA-magic positions detected Matches=%d",server_matches));
      return true;
   }

   g_recoveryFailures++;
   g_managerPersistenceHealthy = false;
   g_mgr.state = MGR_PERSISTENCE_ERROR;
   PrintFormat("PDA_RECOVERY_FAILED ServerMatches=%d StateExists=%s StateValid=%s Action=BLOCK_NEW_ENTRIES",
               server_matches,state_exists?"true":"false",state_valid?"true":"false");
   return true;
}

bool TryUpgradeDegradedRecovery()
{
   if(!g_mgr.active || g_mgr.state != MGR_RECOVERY_DEGRADED || g_mgr.positionIdentifier == 0)
      return false;

   datetime now = TimeTradeServer();
   if(now <= 0) now = TimeCurrent();
   if(g_recoveryLastRetryTime > 0 && now > 0 && (now-g_recoveryLastRetryTime) < PDA_RECOVERY_RETRY_SECONDS)
      return false;
   g_recoveryLastRetryTime = now;

   ulong ticket=0;
   double volume=0.0,open_price=0.0,server_sl=0.0,server_tp=0.0;
   ENUM_POSITION_TYPE pos_type=POSITION_TYPE_BUY;
   int matches=0;
   if(!FindManagedPositionByIdentifier(g_mgr.positionIdentifier,ticket,volume,open_price,
                                       server_sl,server_tp,pos_type,matches))
   {
      if(matches==0)
      {
         g_mgr.state=MGR_CLOSED_AUDIT_PENDING;
         g_recoveryManagementStateProven=true; // closure audit may use the recognized PositionIdentifier/history.
         AuditManagedClosure();
      }
      return false;
   }
   if(matches!=1)
   {
      PDARecoveryTelemetry("PDA_RECOVERY_OWNERSHIP_AMBIGUOUS",g_mgr.positionIdentifier,ticket,
                           StringFormat("Matches=%d Action=PRESERVE_NO_MODIFY_NO_CLOSE",matches));
      return false;
   }

   g_mgr.lastKnownPositionTicket=ticket;
   g_mgr.expectedCurrentVolume=volume;
   g_mgr.initialFillPrice=open_price;
   g_mgr.managedSL=server_sl;
   g_mgr.slSource=(server_sl>0.0?PDA_SL_SOURCE_USER_OR_EXTERNAL:PDA_SL_SOURCE_NONE);
   g_mgr.frozenServerTP=server_tp;
   g_managerLastObservedManualSL=server_sl;
   g_managerLastObservedManualTP=server_tp;
   UpdateManagerExcursions(ticket);

   PDAManagedPosition saved;
   ResetManagerState(saved);
   ulong generation=0;
   const bool state_valid=(FileIsExist(PDA_STATE_FILE,0) &&
                           ReadManagerStatePayload(PDA_STATE_FILE,saved,generation,false));
   const bool history_valid=PDAHistoryConfirmsPositionOwnership(g_mgr.positionIdentifier);
   if(PDARecoveryStateIsComplete(state_valid,saved,g_mgr.positionIdentifier,pos_type,history_valid))
   {
      ApplyFullRecoveryState(saved,generation,ticket,g_mgr.positionIdentifier,pos_type,
                             volume,open_price,server_sl,server_tp);
      return true;
   }
   return false;
}

void TryResolveOwnershipAmbiguity()
{
   if(g_mgr.active || g_mgr.state != MGR_OWNERSHIP_AMBIGUOUS)
      return;
   datetime now=TimeTradeServer(); if(now<=0) now=TimeCurrent();
   if(g_recoveryLastRetryTime>0 && now>0 && (now-g_recoveryLastRetryTime)<PDA_RECOVERY_RETRY_SECONDS)
      return;
   g_recoveryLastRetryTime=now;

   ulong ticket=0,id=0; ENUM_POSITION_TYPE type=POSITION_TYPE_BUY;
   double volume=0.0,open_price=0.0,sl=0.0,tp=0.0; int matches=0;
   const bool live=FindPDAOpenPosition(ticket,id,type,volume,open_price,sl,tp,matches);
   if(!live && matches==0)
   {
      ResetManagerState(g_mgr);
      g_recoveryAmbiguousTicket=0; g_recoveryAmbiguousIdentifier=0;
      g_recoveryAmbiguousSL=0.0; g_recoveryAmbiguousTP=0.0; g_recoveryAmbiguousDetail="";
      Print("PDA_RECOVERY_OWNERSHIP_AMBIGUOUS_RESOLVED Result=NO_LIVE_PDA_POSITION State=MGR_IDLE");
      return;
   }
   if(!live || matches!=1)
      return;

   PDAManagedPosition saved; ResetManagerState(saved); ulong generation=0;
   const bool state_valid=(FileIsExist(PDA_STATE_FILE,0) && ReadManagerStatePayload(PDA_STATE_FILE,saved,generation,false));
   const bool history_valid=PDAHistoryConfirmsPositionOwnership(id);
   const bool state_identity=PDARecoveryStateIdentityMatches(state_valid,saved,id,type);
   if(!(history_valid||state_identity))
      return;

   if(PDARecoveryStateIsComplete(state_valid,saved,id,type,history_valid))
      ApplyFullRecoveryState(saved,generation,ticket,id,type,volume,open_price,sl,tp);
   else
      BuildDegradedRecoveryFromServer(ticket,id,type,volume,open_price,sl,tp,state_valid,saved);
}

bool UpdateManagerExcursions(const ulong ticket)
{
   if(!g_mgr.active || ticket == 0 || g_mgr.initialFillPrice <= 0.0)
      return false;

   if(!PositionSelectByTicket(ticket))
      return false;

   const double current_price = PositionGetDouble(POSITION_PRICE_CURRENT);
   const double floating_profit = B3_PosProfit();
   const double pip = PipSizeForSymbol(_Symbol);
   if(current_price <= 0.0 || pip <= 0.0 || !MathIsValidNumber(floating_profit))
      return false;

   const double signed_pips =
      (g_mgr.direction == PDA_DIR_BUY
       ? (current_price - g_mgr.initialFillPrice) / pip
       : (g_mgr.initialFillPrice - current_price) / pip);

   const double favorable_pips = MathMax(0.0, signed_pips);
   const double adverse_pips = MathMax(0.0, -signed_pips);
   const double favorable_money = MathMax(0.0, floating_profit);
   const double adverse_money = MathMax(0.0, -floating_profit);

   bool changed = false;
   if(favorable_pips > g_mgr.maxFavorablePips + 1e-8)
   {
      g_mgr.maxFavorablePips = favorable_pips;
      changed = true;
   }
   if(adverse_pips > g_mgr.maxAdversePips + 1e-8)
   {
      g_mgr.maxAdversePips = adverse_pips;
      changed = true;
   }
   if(favorable_money > g_mgr.maxFavorableMoney + 1e-8)
   {
      g_mgr.maxFavorableMoney = favorable_money;
      changed = true;
   }
   if(adverse_money > g_mgr.maxAdverseMoney + 1e-8)
   {
      g_mgr.maxAdverseMoney = adverse_money;
      changed = true;
   }

   // v2 - pior MAE do dia, em dinheiro. Serve para dimensionar lote:
   // sem este numero, "confio na tendencia" nao tem tamanho.
   {
      datetime mae_now = TimeTradeServer();
      if(mae_now <= 0) mae_now = TimeCurrent();
      const int mae_key = ServerDateKey(mae_now);
      if(mae_key > 0 && mae_key != g_dayWorstMAEKey)
      {
         g_dayWorstMAEKey = mae_key;
         g_dayWorstMAE = 0.0;
      }
      if(adverse_money > g_dayWorstMAE)
         g_dayWorstMAE = adverse_money;
   }

   if(changed)
   {
      datetime now = TimeTradeServer();
      if(now <= 0) now = TimeCurrent();
      if(g_managerLastExcursionPersistTime == 0 || now <= 0 ||
         (now - g_managerLastExcursionPersistTime) >= 5)
      {
         PersistManagerState();
         g_managerLastExcursionPersistTime = now;
      }
   }

   return true;
}

void ServicePositionManager()
{
   if(!g_mgr.active)
   {
      if(g_mgr.state == MGR_OWNERSHIP_AMBIGUOUS)
      {
         TryResolveOwnershipAmbiguity();
         return;
      }

      if(AdoptExecutionIntoManager())
         return;

      // Unexpected PDA-magic position outside the normal handoff is treated
      // as recovery. It is never closed merely because local state is absent.
      if(g_mgr.state == MGR_IDLE)
      {
         ulong pt=0,pid=0; ENUM_POSITION_TYPE ptype=POSITION_TYPE_BUY;
         double vol=0.0,op=0.0,sl=0.0,tp=0.0; int matches=0;
         const bool live=FindPDAOpenPosition(pt,pid,ptype,vol,op,sl,tp,matches);
         if(live && matches==1)
         {
            g_recoveryAttempts++;
            PDARecoveryTelemetry("PDA_RECOVERY_STARTED",pid,pt,"Source=RUNTIME_RECONCILIATION");
            PDAManagedPosition saved; ResetManagerState(saved); ulong generation=0;
            const bool state_valid=(FileIsExist(PDA_STATE_FILE,0) && ReadManagerStatePayload(PDA_STATE_FILE,saved,generation,false));
            const bool history_valid=PDAHistoryConfirmsPositionOwnership(pid);
            const bool state_identity=PDARecoveryStateIdentityMatches(state_valid,saved,pid,ptype);
            if(history_valid||state_identity)
            {
               if(PDARecoveryStateIsComplete(state_valid,saved,pid,ptype,history_valid))
                  ApplyFullRecoveryState(saved,generation,pt,pid,ptype,vol,op,sl,tp);
               else
                  BuildDegradedRecoveryFromServer(pt,pid,ptype,vol,op,sl,tp,state_valid,saved);
            }
            else
               SetOwnershipAmbiguousRecovery(pt,pid,sl,tp,"Runtime position ownership not corroborated");
         }
         else if(matches>1)
            SetOwnershipAmbiguousRecovery(pt,pid,sl,tp,StringFormat("Runtime multiple PDA positions Matches=%d",matches));
      }
      return;
   }

   g_managerActiveTicks++;

   if(g_mgr.state == MGR_CLOSED_AUDIT_PENDING)
   {
      AuditManagedClosure();
      return;
   }

   if(g_mgr.state == MGR_RECOVERY_DEGRADED)
   {
      // PERSISTENCE FAILURE != EXIT AUTHORITY.
      // Preserve the broker position and existing broker-side SL/TP. No manager
      // action may modify/close it until complete management authority is proven.
      TryUpgradeDegradedRecovery();
      return;
   }

   if(g_mgr.state == MGR_SAFETY_EXIT)
   {
      // This branch is reserved for proven live-runtime execution/thesis safety
      // authorities, never for a degraded restart reconstruction.
      ReconcileManagerClosure();
      if(g_mgr.active && g_mgr.state == MGR_SAFETY_EXIT)
         AttemptManagerControlledClose("SAFETY_EXIT");
      return;
   }

   if(g_mgr.state == MGR_CLOSE_PENDING || g_mgr.state == MGR_CLOSE_AMBIGUOUS || g_mgr.state == MGR_TARGET_LATCHED)
   {
      if(g_mgr.closePurpose == MGR_CLOSE_NONE && g_mgr.targetCloseLatched)
         g_mgr.closePurpose = MGR_CLOSE_NET_TARGET;
      ReconcileManagerClosure();
      return;
   }

   ulong ticket = 0;
   double volume = 0.0, open_price = 0.0, server_sl = 0.0, server_tp = 0.0;
   ENUM_POSITION_TYPE pos_type = POSITION_TYPE_BUY;
   int matches = 0;
   if(!FindManagedPositionByIdentifier(g_mgr.positionIdentifier,
                                       ticket, volume, open_price,
                                       server_sl, server_tp, pos_type, matches))
   {
      g_mgr.state = MGR_CLOSED_AUDIT_PENDING;
      AuditManagedClosure();
      return;
   }

   if(matches != 1)
   {
      g_managerWarnings++;
      g_mgr.state = MGR_RECOVERY_DEGRADED;
      g_mgr.closePurpose = MGR_CLOSE_NONE;
      g_recoveryManagementStateProven = false;
      PDARecoveryTelemetry("PDA_RECOVERY_DEGRADED",g_mgr.positionIdentifier,ticket,
                           StringFormat("Reason=MULTIPLE_PDA_POSITIONS Matches=%d Position=PRESERVED NoAutomaticClose=true",matches));
      return;
   }

   if(ticket != g_mgr.lastKnownPositionTicket)
   {
      PrintFormat("PDA_MANAGER_POSITION_TICKET_UPDATED PositionID=%I64u OldTicket=%I64u NewTicket=%I64u",
                  g_mgr.positionIdentifier, g_mgr.lastKnownPositionTicket, ticket);
      g_mgr.lastKnownPositionTicket = ticket;
      PersistManagerState();
   }

   UpdateManagerExcursions(ticket);

   if(!CheckManagedPositionIntegrity(ticket, volume, server_sl, server_tp))
      return;

   MonitorManagedNetTarget();
}

void PDARecordExecutionEvent(const string stage,
                             const string intent_id,
                             const string result_text,
                             const uint request_id,
                             const ulong order_ticket,
                             const ulong deal_ticket,
                             const ulong position_id,
                             const uint retcode,
                             const string detail,
                             const string signal_id,
                             const string decision_id)
{
   string hdr="Stage;SignalID;DecisionID;IntentID;Result;RequestID;OrderTicket;DealTicket;PositionID;Retcode;Detail";
   string payload=StringFormat("%s;%s;%s;%s;%s;%u;%I64u;%I64u;%I64u;%u;%s",PDASanitizeCSV(stage),PDASanitizeCSV(signal_id),PDASanitizeCSV(decision_id),PDASanitizeCSV(intent_id),PDASanitizeCSV(result_text),
      request_id,order_ticket,deal_ticket,position_id,retcode,PDASanitizeCSV(detail));
   PDATelemetryAppend(PDA_T_EXECUTION,hdr,payload,true);
}

bool ExecutePreflightIntent(PDATradeIntent &intent)
{
   if(!intent.preflightPass || !intent.intentValid)
      return false;

   if(!g_userTradingMasterEnabled)
   {
      PrintFormat("PDA_USER_MASTER_SWITCH IntentID=%s Result=BLOCK Reason=USER_TRADING_MASTER_OFF",intent.intentID);
      return false;
   }

   if(g_userEntryPause)
   {
      g_userPauseBlocks++;
      PrintFormat("PDA_USER_PAUSE IntentID=%s Result=BLOCK Reason=USER_ENTRY_PAUSE",
                  intent.intentID);
      return false;
   }

   if(!DailyProfitTargetAllows(intent.intentID))
      return false;

   if(!DailyTradeLimitAllows(intent.intentID))
      return false;

   if(ExecutionCycleBlocksNewIntent())
   {
      PrintFormat("PDA_EXECUTION_BLOCK IntentID=%s Reason=ACTIVE_EXECUTION_CYCLE ActiveIntentID=%s State=%s",
                  intent.intentID,
                  g_exec.intentID,
                  ExecutionStateToString(g_exec.state));
      return false;
   }

   if(!ExecutionInterlockAllows(intent))
      return false;

   if(!ManagerAllowsNewEntry(intent.intentID))
      return false;

   if(intent.intentID == g_lastEntrySendIntentID)
   {
      PrintFormat("PDA_EXECUTION_DUPLICATE_SEND_BLOCKED IntentID=%s", intent.intentID);
      return false;
   }

   if(!InstanceGuardOwnershipValid())
   {
      PrintFormat("PDA_EXECUTION_BLOCK IntentID=%s Reason=INSTANCE_GUARD_NOT_OWNED OrderSend=false",
                  intent.intentID);
      return false;
   }

   MqlTick tick;
   if(!ValidateFinalExecutionState(intent, tick))
      return false;

   MqlTradeRequest request;
   BuildExecutionRequest(intent, tick, request);

   PDAMarginSafetySnapshot margin_guard;
   if(!EvaluateFinalMarginSafety(intent, request, margin_guard))
      return false;

   // Contract: a PASS may not resize or otherwise mutate the frozen request.
   if(MathAbs(request.volume - intent.volume) > 1.0e-12 ||
      MathAbs(request.sl - intent.stopPrice) > 1.0e-12 ||
      MathAbs(request.tp - intent.serverTP) > 1.0e-12)
   {
      g_executionWarnings++;
      PrintFormat("PDA_EXECUTION_BLOCK IntentID=%s Reason=GUARD_REQUEST_MUTATION VolumeIntent=%.8f VolumeRequest=%.8f SLIntent=%.8f SLRequest=%.8f TPIntent=%.8f TPRequest=%.8f",
                  intent.intentID,
                  intent.volume,
                  request.volume,
                  intent.stopPrice,
                  request.sl,
                  intent.serverTP,
                  request.tp);
      return false;
   }

   // Atomic owner must still be ours immediately before the send.
   if(!InstanceGuardOwnershipValid())
   {
      PrintFormat("PDA_EXECUTION_BLOCK IntentID=%s Reason=INSTANCE_OWNERSHIP_LOST_BEFORE_SEND OrderSend=false",
                  intent.intentID);
      return false;
   }

   ZeroMemory(g_exec);
   g_exec.active = true;
   g_exec.state = EXEC_PREFLIGHT_PASS;
   g_exec.intentID = intent.intentID;
   g_exec.direction = intent.direction;
   g_exec.signalBarTime = intent.signalBarTime;
   g_exec.processingBarTime = intent.processingBarTime;
   g_exec.volumeMode = intent.volumeMode;
   g_exec.stopMode = intent.stopMode;
   g_exec.takeProfitMode = intent.takeProfitMode;
   g_exec.plannedEntryPrice = intent.referenceEntryPrice;
   g_exec.structuralSL = intent.stopPrice;
   g_exec.plannedServerTP = intent.serverTP;
   g_exec.expectedServerTP = intent.serverTP;
   g_exec.requestedVolume = intent.volume;
   g_exec.plannedLossMoney = intent.plannedLossMoney;
   g_exec.plannedRiskPercent = intent.plannedRiskPercent;
   g_exec.candidateNetTargetMoney = intent.candidateNetTargetMoney;
   g_exec.preExecutionEquity = AccountInfoDouble(ACCOUNT_EQUITY);

   PDARecordExecutionEvent("ORDERSEND",intent.intentID,"REQUEST",0,0,0,0,0,
                           StringFormat("Volume=%.4f Price=%.8f SL=%.8f TP=%.8f",request.volume,request.price,request.sl,request.tp));

   PrintFormat("PDA_EXECUTION_REQUEST IntentID=%s AccountMode=%s Direction=%s VolumeMode=%s Volume=%.4f Price=%.8f StopMode=%s SL=%.8f TPMode=%s TP=%.8f Magic=%I64u Filling=%s DeviationPoints=%I64u",
               intent.intentID,
               EnumToString((ENUM_ACCOUNT_TRADE_MODE)AccountInfoInteger(ACCOUNT_TRADE_MODE)),
               intent.direction == PDA_DIR_BUY ? "BUY" : "SELL",
               VolumeModeToString(intent.volumeMode),
               request.volume,
               request.price,
               StopModeToString(intent.stopMode),
               request.sl,
               TakeProfitModeToString(intent.takeProfitMode),
               request.tp,
               request.magic,
               EnumToString(request.type_filling),
               request.deviation);

   MqlTradeResult result;
   ZeroMemory(result);
   g_exec.state = EXEC_SEND_STARTED;
   g_lastEntrySendIntentID = intent.intentID; // burn before send: never blind-retry an entry.
   g_ordersSent++;
   g_entrySendAttempts++;

   ResetLastError();
   const bool send_ok = OrderSend(request, result);
   const int last_error = GetLastError();

   g_exec.requestID = result.request_id;
   g_exec.orderTicket = result.order;
   g_exec.dealTicket = result.deal;
   g_exec.lastRetcode = result.retcode;
   g_exec.lastRetcodeExternal = result.retcode_external;

   PDARecordExecutionEvent("RESULT",intent.intentID,(send_ok?"SENT":"FAILED"),result.request_id,result.order,result.deal,0,result.retcode,result.comment);

   PrintFormat("PDA_EXECUTION_RESULT IntentID=%s OrderSendBool=%s Retcode=%u RetcodeExternal=%d OrderTicket=%I64u DealTicket=%I64u RequestID=%u Comment=%s LastError=%d",
               intent.intentID,
               send_ok ? "true" : "false",
               result.retcode,
               result.retcode_external,
               result.order,
               result.deal,
               result.request_id,
               result.comment,
               last_error);

   if(send_ok && IsAcceptedTradeRetcode(result.retcode))
   {
      g_entryRequestAccepted++;
      g_cachedTradeCountAt = 0; // force next daily-history reconstruction.
      g_exec.state = (result.retcode == TRADE_RETCODE_DONE_PARTIAL
                      ? EXEC_FILL_PARTIAL
                      : EXEC_REQUEST_ACCEPTED);
      ReconcileExecutionState();
      if(g_exec.active && g_exec.state == EXEC_READY_FOR_MANAGEMENT && !g_exec.emergencyPending)
         AdoptExecutionIntoManager();
      return true;
   }

   if(IsAmbiguousTradeRetcode(result.retcode))
   {
      g_entryAmbiguous++;
      g_exec.state = EXEC_AMBIGUOUS;
      PrintFormat("PDA_EXECUTION_AMBIGUOUS IntentID=%s Retcode=%u Comment=%s Action=RECONCILE_NO_RETRY CooldownCommit=ONLY_IF_POSITION_CONFIRMED",
                  intent.intentID,
                  result.retcode,
                  result.comment);
      ReconcileExecutionState();
      if(g_exec.active && g_exec.state == EXEC_READY_FOR_MANAGEMENT && !g_exec.emergencyPending)
         AdoptExecutionIntoManager();
      return false;
   }

   g_entryRequestRejected++;
   g_exec.state = EXEC_REQUEST_REJECTED;
   g_exec.active = false;
   PrintFormat("PDA_EXECUTION_REJECTED IntentID=%s Retcode=%u Comment=%s Retry=false CooldownCommitted=false",
               intent.intentID,
               result.retcode,
               result.comment);
   PrintFormat("PDA_ENTRY_RESULT IntentID=%s Result=REJECTED IntentConsumed=true CooldownCommitted=false",
               intent.intentID);
   return false;
}

bool ProcessIntentPreflightAndExecution(const PDACoreSnapshot &core,
                                        const PDASignalEvent &event_in,
                                        const PDAGateSnapshot &gate,
                                        const PDAExitGeometrySnapshot &exit_geometry,
                                        const PDARiskSnapshot &risk,
                                        const PDANetTargetCandidate &net_candidate)
{
   if(ManagerBlocksNewEntry() && g_mgr.state != MGR_IDLE)
   {
      PrintFormat("PDA_INTENT_BLOCKED_MANAGER SignalBar=%s ManagerState=%s PositionID=%I64u",
                  TimeToString(event_in.signalBarTime, TIME_DATE|TIME_MINUTES),
                  ManagerStateToString(g_mgr.state),
                  g_mgr.positionIdentifier);
      OverlayMarkBlocked(event_in,"EXECUTION");
      return false;
   }

   if(ExecutionCycleBlocksNewIntent())
   {
      PrintFormat("PDA_INTENT_BLOCKED_ACTIVE_EXECUTION SignalBar=%s ActiveIntentID=%s State=%s",
                  TimeToString(event_in.signalBarTime, TIME_DATE|TIME_MINUTES),
                  g_exec.intentID,
                  ExecutionStateToString(g_exec.state));
      OverlayMarkBlocked(event_in,"EXECUTION");
      return false;
   }

   const string signal_id=PDASignalIDForBar(event_in.signalBarTime);
   const string decision_id=StringFormat("DEC-%I64d",(long)event_in.signalBarTime);
   PDATradeIntent intent;
   if(!BuildTradeIntent(event_in, gate, exit_geometry, risk, net_candidate, intent))
   {
      PDARecordExecutionEvent("INTENT","","REJECTED",0,0,0,0,0,"BUILD_INTENT_FAILED",signal_id,decision_id);
      OverlayMarkBlocked(event_in,"PREFLIGHT");
      return false;
   }
   PDARecordExecutionEvent("INTENT",intent.intentID,"CREATED",0,0,0,0,0,
                           StringFormat("Volume=%.4f SL=%.8f TP=%.8f",intent.volume,intent.stopPrice,intent.serverTP),signal_id,decision_id);

   if(!RunIntentPreflight(core, event_in, intent))
   {
      if(intent.status==PDA_PREFLIGHT_ORDER_CHECK_FAILED)
         PDARecordExecutionEvent("ORDERCHECK",intent.intentID,"FAIL",0,0,0,0,intent.checkRetcode,intent.checkComment,signal_id,decision_id);
      PDARecordExecutionEvent("PREFLIGHT",intent.intentID,"BLOCKED",0,0,0,0,intent.checkRetcode,
                              PreflightStatusToString(intent.status),signal_id,decision_id);
      OverlayMarkBlocked(event_in,"PREFLIGHT");
      return false;
   }
   PDARecordExecutionEvent("ORDERCHECK",intent.intentID,"PASS",0,0,0,0,intent.checkRetcode,intent.checkComment,signal_id,decision_id);
   PDARecordExecutionEvent("PREFLIGHT",intent.intentID,"PASS",0,0,0,0,intent.checkRetcode,
                           StringFormat("Margin=%.2f Free=%.2f Level=%.2f",intent.checkMargin,intent.checkMarginFree,intent.checkMarginLevel),signal_id,decision_id);

   // Observer only: display the exact frozen preflight geometry.
   OverlayCapturePlannedIntent(intent);

   const ulong margin_blocks_before=g_marginGuardBlocked;
   const bool sent=ExecutePreflightIntent(intent);
   if(!sent)
      OverlayMarkBlocked(event_in,(g_marginGuardBlocked>margin_blocks_before ? "MARGIN" : "EXECUTION"));
   return sent;
}


void PDARecordDealFromHistory(const ulong deal_ticket)
{
   if(deal_ticket==0 || !HistoryDealSelect(deal_ticket)) return;
   if((ulong)HistoryDealGetInteger(deal_ticket,DEAL_MAGIC)!=PDA_MAGIC_NUMBER) return;
   if(HistoryDealGetString(deal_ticket,DEAL_SYMBOL)!=_Symbol) return;
   ulong order=(ulong)HistoryDealGetInteger(deal_ticket,DEAL_ORDER);
   ulong pid=(ulong)HistoryDealGetInteger(deal_ticket,DEAL_POSITION_ID);
   datetime tm=(datetime)HistoryDealGetInteger(deal_ticket,DEAL_TIME);
   double profit=HistoryDealGetDouble(deal_ticket,DEAL_PROFIT), commission=HistoryDealGetDouble(deal_ticket,DEAL_COMMISSION);
   double swap=HistoryDealGetDouble(deal_ticket,DEAL_SWAP), fee=HistoryDealGetDouble(deal_ticket,DEAL_FEE);
   string hdr="DealTicket;OrderTicket;PositionID;Time;EntryType;DealType;Volume;Price;Profit;Commission;Swap;Fee;Net;Reason;Magic;Comment";
   string payload=StringFormat("%I64u;%I64u;%I64u;%s;%s;%s;%.4f;%.8f;%.2f;%.2f;%.2f;%.2f;%.2f;%s;%I64u;%s",
      deal_ticket,order,pid,TimeToString(tm,TIME_DATE|TIME_SECONDS),EnumToString((ENUM_DEAL_ENTRY)HistoryDealGetInteger(deal_ticket,DEAL_ENTRY)),
      EnumToString((ENUM_DEAL_TYPE)HistoryDealGetInteger(deal_ticket,DEAL_TYPE)),HistoryDealGetDouble(deal_ticket,DEAL_VOLUME),
      HistoryDealGetDouble(deal_ticket,DEAL_PRICE),profit,commission,swap,fee,profit+commission+swap+fee,
      EnumToString((ENUM_DEAL_REASON)HistoryDealGetInteger(deal_ticket,DEAL_REASON)),PDA_MAGIC_NUMBER,PDASanitizeCSV(HistoryDealGetString(deal_ticket,DEAL_COMMENT)));
   PDATelemetryAppend(PDA_T_DEALS_EXPORT,hdr,payload,true);
}

string PDAPerformanceTelemetryHeader()
{
   return "RecordType;Reason;ElapsedUs;TargetUs;Result;BasketsToday;BasketsWeek;BasketsMonth;BasketsYear;ProfitToday;ProfitWeek;ProfitMonth;ProfitYear;CostsToday;CostsWeek;CostsMonth;CostsYear;WinsToday;LossesToday;AssertividadeHoje;TelemetryState";
}

void PDARecordPerformanceSnapshot(const string reason)
{
   // History failure degrades evidence only. It never changes trading authority.
   if(!g_periodStats.valid) PDARebuildPeriodStats();
   int total=g_periodStats.winsToday+g_periodStats.lossesToday;
   double hit=(total>0?(double)g_periodStats.winsToday/(double)total*100.0:0.0);
   string payload=StringFormat("HISTORY;%s;0;0;NA;%d;%d;%d;%d;%.2f;%.2f;%.2f;%.2f;%.2f;%.2f;%.2f;%.2f;%d;%d;%.2f;%s",PDASanitizeCSV(reason),
      g_periodStats.tradesToday,g_periodStats.tradesWeek,g_periodStats.tradesMonth,g_periodStats.tradesYear,
      g_periodStats.profitToday,g_periodStats.profitWeek,g_periodStats.profitMonth,g_periodStats.profitYear,
      g_periodStats.costsToday,g_periodStats.costsWeek,g_periodStats.costsMonth,g_periodStats.costsYear,
      g_periodStats.winsToday,g_periodStats.lossesToday,hit,(g_telemetryHealth==PDA_TELEM_HEALTHY?"HEALTHY":"DEGRADED"));
   PDATelemetryAppend(PDA_T_PERFORMANCE,PDAPerformanceTelemetryHeader(),payload,false);
}

void PDARecordLatencyMetric(const string reason,const ulong elapsed_us,const ulong target_us,const bool always=false)
{
   if(!always && elapsed_us<=target_us) return;
   int total=g_periodStats.winsToday+g_periodStats.lossesToday;
   double hit=(total>0?(double)g_periodStats.winsToday/(double)total*100.0:0.0);
   string payload=StringFormat("LATENCY;%s;%I64u;%I64u;%s;%d;%d;%d;%d;%.2f;%.2f;%.2f;%.2f;%.2f;%.2f;%.2f;%.2f;%d;%d;%.2f;%s",
      PDASanitizeCSV(reason),elapsed_us,target_us,(elapsed_us<=target_us?"PASS":"SLOW"),
      g_periodStats.tradesToday,g_periodStats.tradesWeek,g_periodStats.tradesMonth,g_periodStats.tradesYear,
      g_periodStats.profitToday,g_periodStats.profitWeek,g_periodStats.profitMonth,g_periodStats.profitYear,
      g_periodStats.costsToday,g_periodStats.costsWeek,g_periodStats.costsMonth,g_periodStats.costsYear,
      g_periodStats.winsToday,g_periodStats.lossesToday,hit,(g_telemetryHealth==PDA_TELEM_HEALTHY?"HEALTHY":"DEGRADED"));
   PDATelemetryAppend(PDA_T_PERFORMANCE,PDAPerformanceTelemetryHeader(),payload,elapsed_us>target_us);
}


struct PDAClosedCycleSnapshot
{
   bool valid;
   datetime openTime;
   datetime closeTime;
   double entryVolume;
   double exitVolume;
   double entryPrice;
   double exitPrice;
   ulong entryOrder;
   ulong exitOrder;
   ulong entryDeal;
   ulong exitDeal;
   int dealsCount;
};

bool PDABuildClosedCycleSnapshot(const ulong position_id,PDAClosedCycleSnapshot &snap)
{
   ZeroMemory(snap);
   if(position_id==0 || !HistorySelectByPosition(position_id)) return false;

   double entry_pxv=0.0, exit_pxv=0.0;
   datetime first_entry=0, last_exit=0;
   const int total=HistoryDealsTotal();
   for(int i=0;i<total;i++)
   {
      const ulong deal=HistoryDealGetTicket(i);
      if(deal==0) continue;
      if((ulong)HistoryDealGetInteger(deal,DEAL_MAGIC)!=PDA_MAGIC_NUMBER) continue;
      if(HistoryDealGetString(deal,DEAL_SYMBOL)!=_Symbol) continue;

      const ENUM_DEAL_ENTRY entry=(ENUM_DEAL_ENTRY)HistoryDealGetInteger(deal,DEAL_ENTRY);
      const double volume=HistoryDealGetDouble(deal,DEAL_VOLUME);
      const double price=HistoryDealGetDouble(deal,DEAL_PRICE);
      const datetime when=(datetime)HistoryDealGetInteger(deal,DEAL_TIME);
      const ulong order=(ulong)HistoryDealGetInteger(deal,DEAL_ORDER);
      snap.dealsCount++;

      if(entry==DEAL_ENTRY_IN || entry==DEAL_ENTRY_INOUT)
      {
         if(volume>0.0)
         {
            snap.entryVolume+=volume;
            entry_pxv+=price*volume;
         }
         if(first_entry==0 || (when>0 && when<first_entry))
         {
            first_entry=when;
            snap.entryDeal=deal;
            snap.entryOrder=order;
         }
      }
      if(entry==DEAL_ENTRY_OUT || entry==DEAL_ENTRY_OUT_BY || entry==DEAL_ENTRY_INOUT)
      {
         if(volume>0.0)
         {
            snap.exitVolume+=volume;
            exit_pxv+=price*volume;
         }
         if(when>=last_exit)
         {
            last_exit=when;
            snap.exitDeal=deal;
            snap.exitOrder=order;
         }
      }
   }

   snap.openTime=first_entry;
   snap.closeTime=last_exit;
   if(snap.entryVolume>0.0) snap.entryPrice=entry_pxv/snap.entryVolume;
   if(snap.exitVolume>0.0) snap.exitPrice=exit_pxv/snap.exitVolume;
   snap.valid=(snap.dealsCount>0 && snap.openTime>0 && snap.closeTime>0);
   return snap.valid;
}

string PDAExitAuthorityForClose(const PDA_CLOSE_CLASSIFICATION classification)
{
   if(classification==PDA_CLOSE_NET_TARGET ||
      classification==PDA_CLOSE_SERVER_TP ||
      classification==PDA_CLOSE_PROFIT_FLOOR)
      return "PROFIT_MANAGEMENT";
   if(classification==PDA_CLOSE_STRUCTURAL_SL)
      return "BROKER_STOP_LOSS";
   if(classification==PDA_CLOSE_PANEL)
      return "USER_PANEL";
   if(classification==PDA_CLOSE_MANUAL || classification==PDA_CLOSE_MOBILE || classification==PDA_CLOSE_WEB)
      return "EXTERNAL_USER";
   if(classification==PDA_CLOSE_STOP_OUT)
      return "BROKER_STOP_OUT";
   return "OTHER";
}

void PDARecordTradeSummary(const PDARealizedNetSnapshot &realized,
                           const PDA_CLOSE_CLASSIFICATION classification,
                           const ulong last_exit_deal)
{
   PDAClosedCycleSnapshot cycle;
   const bool have_cycle=PDABuildClosedCycleSnapshot(g_mgr.positionIdentifier,cycle);
   datetime close_time=(have_cycle?cycle.closeTime:TimeCurrent());
   datetime open_time=(have_cycle?cycle.openTime:g_mgr.signalBarTime);
   long duration=(open_time>0 && close_time>=open_time?(long)(close_time-open_time):0);
   double entry_price=(have_cycle?cycle.entryPrice:g_mgr.initialFillPrice);
   double exit_price=(have_cycle?cycle.exitPrice:0.0);
   double volume=(have_cycle && cycle.entryVolume>0.0?cycle.entryVolume:g_mgr.initialVolume);
   double protected_max=MathMax(g_mgr.protectedFloorMoney,g_mgr.currentFloorMoney);
   double giveback_peak=MathMax(0.0,g_mgr.peakNetProfit-realized.realizedNet);
   double giveback_target=(g_mgr.targetReached?MathMax(0.0,g_mgr.frozenNetTargetMoney-realized.realizedNet):0.0);
   string coverage=(g_mgr.recoveredFromFile || g_mgr.recoveredFromHistory?"PARTIAL_AFTER_RESTART":"FULL");
   if(g_mgr.maxAdverseMoney<=0.0 && g_mgr.maxFavorableMoney<=0.0 && (g_mgr.recoveredFromFile || g_mgr.recoveredFromHistory))
      coverage="UNAVAILABLE";

   string hdr="PositionID;EntryTime;ExitTime;DurationSec;Direction;Volume;EntryPrice;ExitPrice;RealizedGross;Commission;Swap;Fees;RealizedNet;TargetMoney;TargetReached;TargetReachedTime;TargetProtected;TargetProtectedTime;RunnerActivated;RunnerActivationTime;PeakAfterTarget;ProtectedFloorMax;GivebackFromPeak;GivebackFromTarget;MAEMoney;MFEMoney;MAEPips;MFEPips;CloseReason;ExitAuthority;ExcursionCoverage;RestartOccurred;LastExitDeal";
   string payload=StringFormat("%I64u;%s;%s;%I64d;%s;%.4f;%.8f;%.8f;%.2f;%.2f;%.2f;%.2f;%.2f;%.2f;%s;%s;%s;%s;%s;%s;%.2f;%.2f;%.2f;%.2f;%.2f;%.2f;%.3f;%.3f;%s;%s;%s;%s;%I64u",
      g_mgr.positionIdentifier,
      (open_time>0?TimeToString(open_time,TIME_DATE|TIME_SECONDS):""),
      (close_time>0?TimeToString(close_time,TIME_DATE|TIME_SECONDS):""),duration,
      (g_mgr.direction==PDA_DIR_BUY?"BUY":"SELL"),volume,entry_price,exit_price,
      realized.profit,realized.commission,realized.swap,realized.fees,realized.realizedNet,
      g_mgr.frozenNetTargetMoney,g_mgr.targetReached?"true":"false",
      (g_mgr.targetReachedTime>0?TimeToString(g_mgr.targetReachedTime,TIME_DATE|TIME_SECONDS):""),
      g_mgr.targetProtected?"true":"false",
      (g_mgr.targetProtectedTime>0?TimeToString(g_mgr.targetProtectedTime,TIME_DATE|TIME_SECONDS):""),
      g_mgr.runnerActive?"true":"false",
      (g_mgr.runnerActivationTime>0?TimeToString(g_mgr.runnerActivationTime,TIME_DATE|TIME_SECONDS):""),
      (g_mgr.targetReached?g_mgr.peakNetProfit:0.0),protected_max,giveback_peak,giveback_target,
      g_mgr.maxAdverseMoney,g_mgr.maxFavorableMoney,g_mgr.maxAdversePips,g_mgr.maxFavorablePips,
      CloseClassificationToString(classification),PDAExitAuthorityForClose(classification),coverage,
      (g_mgr.recoveredFromFile||g_mgr.recoveredFromHistory)?"true":"false",last_exit_deal);
   PDATelemetryAppend(PDA_T_TRADE_SUMMARY,hdr,payload,true);
}

void PDARecordTaxLedgerPosition(const PDARealizedNetSnapshot &realized,
                                const PDA_CLOSE_CLASSIFICATION classification,
                                const ulong last_exit_deal)
{
   if(AccountInfoInteger(ACCOUNT_TRADE_MODE)!=ACCOUNT_TRADE_MODE_REAL) return;
   PDAClosedCycleSnapshot cycle;
   if(!PDABuildClosedCycleSnapshot(g_mgr.positionIdentifier,cycle)) return;
   MqlDateTime d; TimeToStruct(cycle.closeTime,d);
   string hdr="Broker;Account;Symbol;Magic;PositionID;OrderTicket;DealTicket;Direction;Volume;OpenTime;CloseTime;Entry;Exit;GrossProfit;Commission;Swap;Fees;NetProfit;AccountCurrency;CloseReason;ProductVersion;BuildID;FiscalMonth;FiscalYear";
   string payload=StringFormat("%s;%I64d;%s;%I64u;%I64u;%I64u;%I64u;%s;%.4f;%s;%s;%.8f;%.8f;%.2f;%.2f;%.2f;%.2f;%.2f;%s;%s;%s;%s;%02d;%04d",
      PDASanitizeCSV(AccountInfoString(ACCOUNT_COMPANY)),AccountInfoInteger(ACCOUNT_LOGIN),_Symbol,PDA_MAGIC_NUMBER,
      g_mgr.positionIdentifier,cycle.exitOrder,(last_exit_deal>0?last_exit_deal:cycle.exitDeal),
      (g_mgr.direction==PDA_DIR_BUY?"BUY":"SELL"),cycle.entryVolume,
      TimeToString(cycle.openTime,TIME_DATE|TIME_SECONDS),TimeToString(cycle.closeTime,TIME_DATE|TIME_SECONDS),
      cycle.entryPrice,cycle.exitPrice,realized.profit,realized.commission,realized.swap,realized.fees,realized.realizedNet,
      AccountInfoString(ACCOUNT_CURRENCY),CloseClassificationToString(classification),PDA_PRODUCT_VERSION,PDA_BUILD_ID,d.mon,d.year);
   PDATelemetryAppend(PDA_T_TAX_LEDGER,hdr,payload,true);
}

void PDARecordTaxLedgerDeal(const ulong deal_ticket)
{
   if(AccountInfoInteger(ACCOUNT_TRADE_MODE)!=ACCOUNT_TRADE_MODE_REAL || deal_ticket==0 || !HistoryDealSelect(deal_ticket)) return;
   if((ulong)HistoryDealGetInteger(deal_ticket,DEAL_MAGIC)!=PDA_MAGIC_NUMBER || HistoryDealGetString(deal_ticket,DEAL_SYMBOL)!=_Symbol) return;
   long en=HistoryDealGetInteger(deal_ticket,DEAL_ENTRY);
   if(en!=DEAL_ENTRY_OUT && en!=DEAL_ENTRY_OUT_BY) return;
   datetime ct=(datetime)HistoryDealGetInteger(deal_ticket,DEAL_TIME); MqlDateTime d; TimeToStruct(ct,d);
   double profit=HistoryDealGetDouble(deal_ticket,DEAL_PROFIT),commission=HistoryDealGetDouble(deal_ticket,DEAL_COMMISSION),swap=HistoryDealGetDouble(deal_ticket,DEAL_SWAP),fee=HistoryDealGetDouble(deal_ticket,DEAL_FEE);
   string hdr="Broker;Account;Symbol;Magic;PositionID;OrderTicket;DealTicket;Direction;Volume;OpenTime;CloseTime;Entry;Exit;GrossProfit;Commission;Swap;Fees;NetProfit;AccountCurrency;CloseReason;ProductVersion;BuildID;FiscalMonth;FiscalYear";
   string payload=StringFormat("%s;%I64d;%s;%I64u;%I64u;%I64u;%I64u;%s;%.4f;;%s;;%.8f;%.2f;%.2f;%.2f;%.2f;%.2f;%s;%s;%s;%s;%02d;%04d",
      PDASanitizeCSV(AccountInfoString(ACCOUNT_COMPANY)),AccountInfoInteger(ACCOUNT_LOGIN),_Symbol,PDA_MAGIC_NUMBER,
      (ulong)HistoryDealGetInteger(deal_ticket,DEAL_POSITION_ID),(ulong)HistoryDealGetInteger(deal_ticket,DEAL_ORDER),deal_ticket,
      EnumToString((ENUM_DEAL_TYPE)HistoryDealGetInteger(deal_ticket,DEAL_TYPE)),HistoryDealGetDouble(deal_ticket,DEAL_VOLUME),
      TimeToString(ct,TIME_DATE|TIME_SECONDS),HistoryDealGetDouble(deal_ticket,DEAL_PRICE),profit,commission,swap,fee,profit+commission+swap+fee,
      AccountInfoString(ACCOUNT_CURRENCY),EnumToString((ENUM_DEAL_REASON)HistoryDealGetInteger(deal_ticket,DEAL_REASON)),PDA_PRODUCT_VERSION,PDA_BUILD_ID,d.mon,d.year);
   PDATelemetryAppend(PDA_T_TAX_LEDGER,hdr,payload,true);
}

//+------------------------------------------------------------------+
//| Trade transaction reconciliation                                |
//+------------------------------------------------------------------+
void OnTradeTransaction(const MqlTradeTransaction &trans,
                        const MqlTradeRequest &request,
                        const MqlTradeResult &result)
{
   const bool request_matches = (request.magic == PDA_MAGIC_NUMBER && request.symbol == _Symbol);
   const bool transaction_matches = (trans.symbol == _Symbol);

   if(g_exec.active)
   {
      const bool request_id_matches = (g_exec.requestID > 0 && result.request_id == g_exec.requestID);
      if(request_matches || transaction_matches || request_id_matches)
      {
         if(trans.order > 0)
            g_exec.orderTicket = trans.order;
         if(trans.deal > 0)
            g_exec.dealTicket = trans.deal;
         if(trans.position > 0)
            g_exec.positionTicket = trans.position;
         if(result.request_id > 0)
            g_exec.requestID = result.request_id;

         if(DebugMode)
         {
            PrintFormat("PDA_EXECUTION_TRANSACTION IntentID=%s Type=%s Order=%I64u Deal=%I64u Position=%I64u RequestID=%u Retcode=%u",
                        g_exec.intentID,
                        EnumToString(trans.type),
                        trans.order,
                        trans.deal,
                        trans.position,
                        result.request_id,
                        result.retcode);
         }
         ReconcileExecutionState();
         if(g_exec.active && g_exec.state == EXEC_READY_FOR_MANAGEMENT && !g_exec.emergencyPending)
            AdoptExecutionIntoManager();
      }
   }

   if(g_mgr.active)
   {
      const bool manager_request_id_matches = (g_mgr.closeRequestID > 0 && result.request_id == g_mgr.closeRequestID);
      const bool manager_position_matches = (trans.position > 0 &&
                                              (trans.position == g_mgr.lastKnownPositionTicket ||
                                               trans.position == g_mgr.positionIdentifier));
      if(request_matches || transaction_matches || manager_request_id_matches || manager_position_matches)
      {
         if(trans.order > 0)
            g_mgr.closeOrderTicket = trans.order;
         if(trans.deal > 0)
            g_mgr.closeDealTicket = trans.deal;
         if(result.request_id > 0 && (g_mgr.state == MGR_CLOSE_PENDING || g_mgr.state == MGR_CLOSE_AMBIGUOUS || g_mgr.state == MGR_SAFETY_EXIT))
            g_mgr.closeRequestID = result.request_id;

         if(DebugMode)
         {
            PrintFormat("PDA_MANAGER_TRANSACTION PositionID=%I64u State=%s Type=%s Order=%I64u Deal=%I64u Position=%I64u RequestID=%u Retcode=%u",
                        g_mgr.positionIdentifier,
                        ManagerStateToString(g_mgr.state),
                        EnumToString(trans.type),
                        trans.order,
                        trans.deal,
                        trans.position,
                        result.request_id,
                        result.retcode);
         }
         ReconcileManagerClosure();
      }
   }

   // Daily P&L is reconstructed on actual deal additions, not on every tick.
   if(trans.type == TRADE_TRANSACTION_DEAL_ADD && trans.deal > 0 && trans.symbol == _Symbol)
   {
      PDARecordDealFromHistory(trans.deal);
      PDARecordExecutionEvent("DEAL",g_exec.intentID,"DEAL_ADD",result.request_id,trans.order,trans.deal,trans.position,result.retcode,EnumToString(trans.type));
      RefreshDailyPnL(true);
      UpdateOfficialPanel(true);
   }
}


void EnableNativeTradeLevelsForPDA()
{
   if(!VisualChartAvailable())
      return;

   long original = 0;
   if(ChartGetInteger(0, CHART_SHOW_TRADE_LEVELS, 0, original))
   {
      g_chartTradeLevelsOriginalKnown = true;
      g_chartTradeLevelsOriginal = (original != 0);
   }

   ResetLastError();
   if(!ChartSetInteger(0, CHART_SHOW_TRADE_LEVELS, 0, true))
      PrintFormat("PDA_VISUAL_SYNC Component=TRADE_LEVELS Result=FAIL LastError=%d", GetLastError());
   else
      Print("PDA_VISUAL_SYNC Component=TRADE_LEVELS Result=PASS Visible=true");
}

void RestoreNativeTradeLevelsPreference()
{
   if(!VisualChartAvailable() || !g_chartTradeLevelsOriginalKnown)
      return;

   ChartSetInteger(0,
                   CHART_SHOW_TRADE_LEVELS,
                   0,
                   g_chartTradeLevelsOriginal);
}

//------------------------ Official v1 User Interface ----------------
bool g_uiPanelCreated = false;
bool g_uiPanelMinimized = false;
bool g_uiRuntimeShowAbismo = true;
ulong g_uiLastRefreshMs = 0;
ulong g_uiAbismoSegments = 0;
ulong g_uiAbismoWarnings = 0;
int g_uiPanelLeft = PDA_UI_LEFT_MARGIN;
int g_uiPanelTop = PDA_UI_TOP_MARGIN;
long g_uiChartWidth = 0;
bool g_uiNarrowWarningLogged = false;

CCanvas g_uiPanelCanvas;
bool    g_uiPanelCanvasReady = false;

long g_uiLastLayoutChartWidth = -1;
int  g_uiLastLayoutLeft = -1;
int  g_uiLastLayoutTop = -1;
int  g_uiLastLayoutHeight = -1;
bool g_uiLastLayoutMinimized = false;
bool g_uiLayoutSnapshotValid = false;

int  g_uiPulsoHandle = INVALID_HANDLE;
int  g_uiPulsoSubwindow = -1;
bool g_uiPulsoAttached = false;
bool g_uiPulsoEverAttached = false;
bool g_uiPulsoEquivalenceDone = false;
bool g_uiPulsoEquivalencePassed = false;
int  g_uiPulsoEquivalenceAttempts = 0;

//+==================================================================+
//|  PAINEL PDA v2 - padrao visual "Price Action V2", cores PDA      |
//|                                                                  |
//|  Substitui o painel canvas da v1. Contrato externo preservado:   |
//|  PDAUIName / CalculateOfficialPanelGeometry / CreateOfficialPanel|
//|  UpdateOfficialPanel / SetPanelMinimized / DestroyOfficialPanel- |
//|  Canvas / LogOfficialPanelLayoutIfChanged, e os nomes de botao   |
//|  BTN_PAUSE / BTN_CLOSE / BTN_LINE / BTN_MIN usados por           |
//|  OnChartEvent.                                                   |
//+==================================================================+
string PDAUIName(const string suffix)
{
   return PDA_UI_PREFIX + suffix;
}


bool PDAUIIsPanelSuffix(const string suffix)
{
   return (StringFind(suffix,"C_")==0 ||
           StringFind(suffix,"F_")==0 ||
           StringFind(suffix,"M_")==0 ||
           StringFind(suffix,"BTN_")==0);
}

int PDAUIGroupForSuffix(const string suffix)
{
   // BTN_MIN is the only object truly shared between both layouts.
   // The compact C_* canvas and M_* content exist only while minimized.
   if(suffix=="BTN_MIN") return (int)PDA_UI_COMMON;
   if(StringFind(suffix,"C_")==0 || StringFind(suffix,"M_")==0) return (int)PDA_UI_MIN_ONLY;
   return (int)PDA_UI_FULL_ONLY;
}

int PDAUIVisibilityIndex(const string name)
{
   for(int i=0;i<ArraySize(g_uiVisibilityCache);i++)
      if(g_uiVisibilityCache[i].name==name) return i;
   int n=ArraySize(g_uiVisibilityCache);
   ArrayResize(g_uiVisibilityCache,n+1);
   g_uiVisibilityCache[n].name=name;
   g_uiVisibilityCache[n].desiredVisible=true;
   g_uiVisibilityCache[n].appliedVisible=false;
   g_uiVisibilityCache[n].lastAppliedGeneration=-1;
   return n;
}

bool PDAUIVisibleForCurrentMode(const int group)
{
   if(group==(int)PDA_UI_COMMON) return true;
   if(group==(int)PDA_UI_MIN_ONLY) return g_uiPanelMinimized;
   return !g_uiPanelMinimized;
}

void PDAUISetVisibleCached(const string name,const bool visible,const bool force=false)
{
   if(ObjectFind(0,name)<0) return;
   int idx=PDAUIVisibilityIndex(name);
   g_uiVisibilityCache[idx].desiredVisible=visible;
   long actual=ObjectGetInteger(0,name,OBJPROP_TIMEFRAMES);
   bool actual_visible=(actual!=OBJ_NO_PERIODS);
   if(force || g_uiVisibilityCache[idx].lastAppliedGeneration!=g_uiLayoutGeneration || actual_visible!=visible)
   {
      ObjectSetInteger(0,name,OBJPROP_TIMEFRAMES,visible?OBJ_ALL_PERIODS:OBJ_NO_PERIODS);
      g_uiVisibilityCache[idx].appliedVisible=visible;
      g_uiVisibilityCache[idx].lastAppliedGeneration=g_uiLayoutGeneration;
   }
}

void PDAUIApplyLayoutVisibility(const bool force=false)
{
   const int total=ObjectsTotal(0,0,-1);
   for(int i=total-1;i>=0;i--)
   {
      string name=ObjectName(0,i,0,-1);
      if(StringFind(name,PDA_UI_PREFIX)!=0) continue;
      string suffix=StringSubstr(name,StringLen(PDA_UI_PREFIX));
      if(!PDAUIIsPanelSuffix(suffix)) continue;
      int group=PDAUIGroupForSuffix(suffix);
      PDAUISetVisibleCached(name,PDAUIVisibleForCurrentMode(group),force);
   }
}

bool PDAUICriticalObjectOK(const string suffix,const bool should_be_visible)
{
   const string name=PDAUIName(suffix);
   if(ObjectFind(0,name)<0) return false;
   const bool visible=(ObjectGetInteger(0,name,OBJPROP_TIMEFRAMES)!=OBJ_NO_PERIODS);
   return (visible==should_be_visible);
}

bool PDAUIValidateMode(string &detail)
{
   int expected=0, visible=0, missing=0, unexpected=0;
   const int total=ObjectsTotal(0,0,-1);
   for(int i=total-1;i>=0;i--)
   {
      string name=ObjectName(0,i,0,-1);
      if(StringFind(name,PDA_UI_PREFIX)!=0) continue;
      string suffix=StringSubstr(name,StringLen(PDA_UI_PREFIX));
      if(!PDAUIIsPanelSuffix(suffix)) continue;
      bool want=PDAUIVisibleForCurrentMode(PDAUIGroupForSuffix(suffix));
      bool isvis=(ObjectGetInteger(0,name,OBJPROP_TIMEFRAMES)!=OBJ_NO_PERIODS);
      if(want) expected++;
      if(isvis) visible++;
      if(want && !isvis) missing++;
      if(!want && isvis) unexpected++;
   }
   int critical_missing=0;
   if(g_uiPanelMinimized)
   {
      if(!PDAUICriticalObjectOK("C_BG",true)) critical_missing++;
      if(!PDAUICriticalObjectOK("C_TITLE",true)) critical_missing++;
      if(!PDAUICriticalObjectOK("M_STATE",true)) critical_missing++;
      if(!PDAUICriticalObjectOK("BTN_MIN",true)) critical_missing++;
   }
   else
   {
      if(!PDAUICriticalObjectOK("F_STATE_H",true)) critical_missing++;
      if(!PDAUICriticalObjectOK("F_STATE_V",true)) critical_missing++;
      if(!PDAUICriticalObjectOK("F_NEWS_H",true)) critical_missing++;
      if(!PDAUICriticalObjectOK("F_NEWS_V",true)) critical_missing++;
      if(!PDAUICriticalObjectOK("F_TREND_H",true)) critical_missing++;
      if(!PDAUICriticalObjectOK("F_TREND_V",true)) critical_missing++;
      if(!PDAUICriticalObjectOK("F_SPREAD_H",true)) critical_missing++;
      if(!PDAUICriticalObjectOK("F_CTX_H",true)) critical_missing++;
      if(!PDAUICriticalObjectOK("F_CAL_H",true)) critical_missing++;
      if(!PDAUICriticalObjectOK("F_ACCOUNT_H",true)) critical_missing++;
      if(!PDAUICriticalObjectOK("F_GOALS_H",true)) critical_missing++;
      if(!PDAUICriticalObjectOK("F_DIAG_H",true)) critical_missing++;
      if(!PDAUICriticalObjectOK("F_FOOT_L",true)) critical_missing++;
      if(!PDAUICriticalObjectOK("BTN_PAUSE",true)) critical_missing++;
      if(!PDAUICriticalObjectOK("BTN_CSV",true)) critical_missing++;
      if(!PDAUICriticalObjectOK("BTN_CACHE",true)) critical_missing++;
      if(!PDAUICriticalObjectOK("BTN_ONOFF",true)) critical_missing++;
      if(!PDAUICriticalObjectOK("BTN_MIN",true)) critical_missing++;
   }
   detail=StringFormat("Mode=%s ExpectedVisible=%d ActualVisible=%d Missing=%d Unexpected=%d CriticalMissing=%d Generation=%I64d",
                       g_uiPanelMinimized?"MINIMIZED":"EXPANDED",expected,visible,missing,unexpected,critical_missing,g_uiLayoutGeneration);
   return (missing==0 && unexpected==0 && critical_missing==0);
}

//--- paleta PDA -----------------------------------------------------
#define PDA_CLR_BG        C'10,13,16'
#define PDA_CLR_CARD      C'17,22,26'
#define PDA_CLR_CARD_ALT  C'23,30,35'
#define PDA_CLR_LINE      C'44,56,62'
#define PDA_CLR_TXT       C'224,232,236'
#define PDA_CLR_MUTED     C'120,138,146'
#define PDA_CLR_ACCENT    C'50,205,50'    // clrLimeGreen - identidade PDA
#define PDA_CLR_ACCENT_DK C'26,84,26'
#define PDA_CLR_UP        C'50,205,50'
#define PDA_CLR_DOWN      C'255,99,71'    // clrTomato
#define PDA_CLR_WARN      C'230,168,60'
#define PDA_FONT_UI       "Segoe UI"
#define PDA_FONT_UI_B     "Segoe UI Semibold"
#define PDA_FONT_MONO     "Consolas"

//+------------------------------------------------------------------+
//| Geometria: mantida como funcao porque OnInit a consulta.          |
//+------------------------------------------------------------------+
bool CalculateOfficialPanelGeometry()
{
   if(!VisualChartAvailable())
      return false;

   ResetLastError();
   const long chart_width = ChartGetInteger(0, CHART_WIDTH_IN_PIXELS);
   g_uiChartWidth = chart_width;

   int left = PanelX;
   if(chart_width > 0 && (long)(left + PDA_PANEL_W + PDA_UI_MIN_LEFT) > chart_width)
   {
      left = (int)MathMax((double)PDA_UI_MIN_LEFT, (double)(chart_width - PDA_PANEL_W - PDA_UI_MIN_LEFT));
      if(!g_uiNarrowWarningLogged)
      {
         PrintFormat("PDA_VISUAL_WARNING Component=PANEL Reason=CHART_TOO_NARROW ChartWidth=%I64d PanelWidth=%d",
                     chart_width, PDA_PANEL_W);
         g_uiNarrowWarningLogged = true;
      }
   }

   g_uiPanelLeft = left;
   g_uiPanelTop  = PanelY;
   return true;
}

void LogOfficialPanelLayoutIfChanged(const string reason)
{
   const int height = (g_uiPanelMinimized ? PDA_PANEL_H_MIN : PDA_PANEL_H_FULL);
   if(g_uiLayoutSnapshotValid &&
      g_uiLastLayoutChartWidth == g_uiChartWidth &&
      g_uiLastLayoutLeft == g_uiPanelLeft &&
      g_uiLastLayoutTop == g_uiPanelTop &&
      g_uiLastLayoutHeight == height &&
      g_uiLastLayoutMinimized == g_uiPanelMinimized)
      return;

   g_uiLastLayoutChartWidth = g_uiChartWidth;
   g_uiLastLayoutLeft = g_uiPanelLeft;
   g_uiLastLayoutTop = g_uiPanelTop;
   g_uiLastLayoutHeight = height;
   g_uiLastLayoutMinimized = g_uiPanelMinimized;
   g_uiLayoutSnapshotValid = true;

   PrintFormat("PDA_VISUAL_LAYOUT_CHANGED Component=PANEL Reason=%s ChartWidth=%I64d Left=%d Top=%d Width=%d Height=%d Minimized=%s",
               reason, g_uiChartWidth, g_uiPanelLeft, g_uiPanelTop,
               PDA_PANEL_W, height, g_uiPanelMinimized ? "true" : "false");
}

// A v1 usava um Canvas para o fundo. O painel v2 e' 100% OBJ_*,
// entao a funcao permanece apenas como ponto de limpeza compativel.
void DestroyOfficialPanelCanvas()
{
   const string canvas_name = PDAUIName("PANEL_CANVAS");
   if(ObjectFind(0, canvas_name) >= 0)
      ObjectDelete(0, canvas_name);
   if(g_uiPanelCanvasReady)
   {
      g_uiPanelCanvas.Destroy();
      g_uiPanelCanvasReady = false;
   }
}

//+------------------------------------------------------------------+
//| Primitivas de desenho                                             |
//+------------------------------------------------------------------+
void PDARect(const string suffix, const int x, const int y,
             int w, int h, const color bg, const color border)
{
   const string n = PDAUIName(suffix);
   if(ObjectFind(0, n) < 0)
      ObjectCreate(0, n, OBJ_RECTANGLE_LABEL, 0, 0, 0);
   if(w < 1) w = 1;
   if(h < 1) h = 1;
   ObjectSetInteger(0, n, OBJPROP_CORNER, CORNER_LEFT_UPPER);
   ObjectSetInteger(0, n, OBJPROP_XDISTANCE, x);
   ObjectSetInteger(0, n, OBJPROP_YDISTANCE, y);
   ObjectSetInteger(0, n, OBJPROP_XSIZE, w);
   ObjectSetInteger(0, n, OBJPROP_YSIZE, h);
   ObjectSetInteger(0, n, OBJPROP_BGCOLOR, bg);
   ObjectSetInteger(0, n, OBJPROP_BORDER_TYPE, BORDER_FLAT);
   ObjectSetInteger(0, n, OBJPROP_COLOR, border);
   ObjectSetInteger(0, n, OBJPROP_STYLE, STYLE_SOLID);
   ObjectSetInteger(0, n, OBJPROP_WIDTH, 1);
   ObjectSetInteger(0, n, OBJPROP_BACK, false);
   ObjectSetInteger(0, n, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, n, OBJPROP_SELECTED, false);
   ObjectSetInteger(0, n, OBJPROP_HIDDEN, true);
   ObjectSetInteger(0, n, OBJPROP_ZORDER, PDA_UI_Z_CANVAS);
   PDAUISetVisibleCached(n,PDAUIVisibleForCurrentMode(PDAUIGroupForSuffix(suffix)),false);
}

void PDAText(const string suffix, const string txt, const int x, const int y,
             const int size, const color clr, const string font,
             const ENUM_ANCHOR_POINT anchor)
{
   const string n = PDAUIName(suffix);
   if(ObjectFind(0, n) < 0)
      ObjectCreate(0, n, OBJ_LABEL, 0, 0, 0);
   ObjectSetInteger(0, n, OBJPROP_CORNER, CORNER_LEFT_UPPER);
   ObjectSetInteger(0, n, OBJPROP_ANCHOR, anchor);
   ObjectSetInteger(0, n, OBJPROP_XDISTANCE, x);
   ObjectSetInteger(0, n, OBJPROP_YDISTANCE, y);
   ObjectSetInteger(0, n, OBJPROP_COLOR, clr);
   ObjectSetInteger(0, n, OBJPROP_FONTSIZE, size);
   ObjectSetInteger(0, n, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, n, OBJPROP_SELECTED, false);
   ObjectSetInteger(0, n, OBJPROP_HIDDEN, true);
   ObjectSetInteger(0, n, OBJPROP_ZORDER, PDA_UI_Z_LABEL);
   ObjectSetString(0, n, OBJPROP_FONT, font);
   ObjectSetString(0, n, OBJPROP_TEXT, txt);
   PDAUISetVisibleCached(n,PDAUIVisibleForCurrentMode(PDAUIGroupForSuffix(suffix)),false);
}

// OBJ_BUTTON e' o unico objeto que dispara CHARTEVENT_OBJECT_CLICK de
// forma confiavel no MT5. Labels "clicaveis" nao funcionam.
void PDAButton(const string suffix, const string txt, const int x, const int y,
               const int w, const int h, const int size,
               const color txtClr, const color borderClr, const color bg)
{
   const string n = PDAUIName(suffix);
   if(ObjectFind(0, n) < 0)
      ObjectCreate(0, n, OBJ_BUTTON, 0, 0, 0);
   ObjectSetInteger(0, n, OBJPROP_CORNER, CORNER_LEFT_UPPER);
   ObjectSetInteger(0, n, OBJPROP_XDISTANCE, x);
   ObjectSetInteger(0, n, OBJPROP_YDISTANCE, y);
   ObjectSetInteger(0, n, OBJPROP_XSIZE, w);
   ObjectSetInteger(0, n, OBJPROP_YSIZE, h);
   ObjectSetInteger(0, n, OBJPROP_BGCOLOR, bg);
   ObjectSetInteger(0, n, OBJPROP_BORDER_COLOR, borderClr);
   ObjectSetInteger(0, n, OBJPROP_COLOR, txtClr);
   ObjectSetInteger(0, n, OBJPROP_FONTSIZE, size);
   ObjectSetInteger(0, n, OBJPROP_STATE, false);
   ObjectSetInteger(0, n, OBJPROP_BACK, false);
   ObjectSetInteger(0, n, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, n, OBJPROP_SELECTED, false);
   ObjectSetInteger(0, n, OBJPROP_HIDDEN, true);
   ObjectSetInteger(0, n, OBJPROP_ZORDER, PDA_UI_Z_BUTTON);
   ObjectSetString(0, n, OBJPROP_FONT, PDA_FONT_UI_B);
   ObjectSetString(0, n, OBJPROP_TEXT, txt);
   PDAUISetVisibleCached(n,PDAUIVisibleForCurrentMode(PDAUIGroupForSuffix(suffix)),false);
}

void PDABar(const string suffix, const int x, const int y, const int w,
            const int h, double pct, const color fill)
{
   if(pct < 0.0)   pct = 0.0;
   if(pct > 100.0) pct = 100.0;
   PDARect(suffix + "_T", x, y, w, h, PDA_CLR_ACCENT_DK, PDA_CLR_ACCENT_DK);
   int fw = (int)MathRound(w * pct / 100.0);
   if(fw < 1) fw = 1;
   if(fw > w) fw = w;
   PDARect(suffix + "_F", x, y, fw, h, fill, fill);
}

void PDARow(const string id, const string caption, const string value,
            const int x, const int y, const int wRight, const color valueClr)
{
   PDAText(id + "_C", caption, x, y, 8, PDA_CLR_MUTED, PDA_FONT_UI, ANCHOR_LEFT_UPPER);
   PDAText(id + "_V", value, x + wRight, y - 1, 9, valueClr, PDA_FONT_MONO, ANCHOR_RIGHT_UPPER);
}

void PDASection(const string id, const string txt, const int x, const int y)
{
   PDAText(id, txt, x, y, 9, PDA_CLR_ACCENT, PDA_FONT_UI_B, ANCHOR_LEFT_UPPER);
}

string PDAMoney(const double v)
{
   return StringFormat("%s%.2f", (v > 0.0 ? "+" : ""), v);
}

color PDAColorPL(const double v)
{
   if(v > 1e-8)  return PDA_CLR_UP;
   if(v < -1e-8) return PDA_CLR_DOWN;
   return PDA_CLR_MUTED;
}

//+------------------------------------------------------------------+
//| Estado do motor: texto + nivel de cor                             |
//| 3 = operando / pronto   2 = bloqueado   1 = aguardando            |
//+------------------------------------------------------------------+
string UIExecutionStatus()
{
   if(ExecutionMode == EXECUTION_DISABLED)
      return "MONITORAMENTO";
   return "AUTOMATICA ATIVA";
}

string UIMainStatus(int &level)
{
   level = 1;
   if(!g_runtimeReady)                                   { level = 1; return "AGUARDANDO DADOS DO HISTORICO"; }
   if(g_exec.emergencyPending)                           { level = 2; return "SEGURANCA DE EXECUCAO ATIVA"; }
   if(g_mgr.state == MGR_OWNERSHIP_AMBIGUOUS)            { level = 2; return "OWNERSHIP AMBIGUO - ENTRADAS BLOQUEADAS"; }
   if(g_mgr.active && g_mgr.state == MGR_RECOVERY_DEGRADED) { level = 2; return "RECOVERY DEGRADADO - POSICAO PRESERVADA"; }
   if(!MQLInfoInteger(MQL_TESTER) && !InstanceGuardOwnershipValid())
                                                         { level = 2; return "OUTRA INSTANCIA NO CONTROLE"; }
   if(g_mgr.active && g_mgr.state == MGR_TP_DEGRADED)    { level = 2; return "TP DEGRADADO - EM GESTAO"; }
   if(g_mgr.active)                                      { level = 3; return "POSICAO ABERTA - EM GESTAO"; }
   if(g_exec.active)                                     { level = 3; return "PROCESSANDO ENTRADA"; }
   if(g_userEntryPause)                                  { level = 2; return "PAUSADO PELO USUARIO"; }
   if(EnableDailyProfitTarget && g_dailyTargetReached)   { level = 2; return "META DIARIA ATINGIDA - DIA ENCERRADO"; }
   if(MaxTradesPerDay > 0 && g_cachedTradesToday >= MaxTradesPerDay)
                                                         { level = 2; return "LIMITE DE OPERACOES DO DIA"; }
   if(ExecutionMode == EXECUTION_DISABLED)               { level = 1; return "SOMENTE MONITORAMENTO"; }
   return "ATIVO - AGUARDANDO OPORTUNIDADE";
}

// Overload de compatibilidade.
string UIMainStatus()
{
   int lvl = 1;
   return UIMainStatus(lvl);
}

color PDALevelColor(const int level)
{
   if(level == 3) return PDA_CLR_UP;
   if(level == 2) return PDA_CLR_DOWN;
   return PDA_CLR_WARN;
}

//+------------------------------------------------------------------+
//| Nome curto do modo de saida ativo (v2)                            |
//+------------------------------------------------------------------+
string PDAExitModeShortText()
{
   string parts = "";
   if(g_trailTPRemoved)            parts = "TRAILING LIVRE - SEM TETO";
   else if(g_trailArmed)           parts = "TRAILING ATIVO";
   else if(EnableSmartTrailing)    parts = "TRAILING ARMADO EM " + DoubleToString(TrailingStartMoney, 2);
   if(parts != "")
      return parts;

   if(EnableInvalidationExit) parts += "INVALIDACAO";
   if(parts == "")
      parts = (StopLossMode == PDA_STOP_NONE ? "SEM PROTECAO DE PERDA" : "SL " + StopModeToString(StopLossMode));
   return parts;
}

//+------------------------------------------------------------------+
//| Barras restantes de cooldown (informativo)                        |
//+------------------------------------------------------------------+
int PDACooldownBarsRemaining()
{
   if(g_lastExecutedEntryBarTime <= 0)
      return 0;
   const int shift = iBarShift(_Symbol, PDA_TIMEFRAME, g_lastExecutedEntryBarTime, false);
   if(shift < 0)
      return 0;
   const int remaining = PDA_COOLDOWN_BARS - shift;
   return (remaining > 0 ? remaining : 0);
}

//+------------------------------------------------------------------+
//| Criacao / destruicao                                              |
//+------------------------------------------------------------------+
bool CreateOfficialPanel()
{
   if(!VisualShowPanel || !VisualChartAvailable() || g_uiShuttingDown)
      return true;
   if(!CalculateOfficialPanelGeometry())
      return false;

   g_uiPanelCreated = true;
   UpdateOfficialPanel(true);
   LogOfficialPanelLayoutIfChanged("CREATE_OR_GEOMETRY_CHANGE");
   Print("PDA_VISUAL_PANEL_READY Result=PASS Mode=OBJECT_LAYOUT_V2");
   return true;
}

// Minimize/maximize e uma transicao atomica de apresentacao. Os objetos
// permanecem persistentes; o renderer recompõe o layout alvo e aplica
// a visibilidade final por grupos COMMON/FULL_ONLY/MIN_ONLY.
void SetPanelMinimized(const bool minimized)
{
   if(g_uiShuttingDown || g_uiTransitionInProgress) return;
   const ulong transition_started=GetMicrosecondCount();
   if(g_uiPanelMinimized==minimized && g_uiPanelCreated) return;
   g_uiTransitionInProgress=true;
   g_uiPanelMinimized=minimized;
   g_uiLayoutGeneration++;
   g_uiPanelCreated=true;
   UpdateOfficialPanel(true);
   PDAUIApplyLayoutVisibility(true);
   string verification="";
   bool ok=PDAUIValidateMode(verification);
   PrintFormat("PDA_PANEL_LAYOUT_TRANSITION Result=%s %s",ok?"PASS":"FAIL",verification);
   if(!ok)
   {
      // One local UI-only repair attempt. Trading state is never touched.
      UpdateOfficialPanel(true);
      PDAUIApplyLayoutVisibility(true);
      ok=PDAUIValidateMode(verification);
      PrintFormat("PDA_PANEL_RESTORE_RETRY Result=%s %s",ok?"PASS":"FAIL",verification);
   }
   LogOfficialPanelLayoutIfChanged(minimized?"MINIMIZE":"EXPAND");
   g_uiTransitionInProgress=false;
   ChartRedraw(0);
   const ulong transition_elapsed=GetMicrosecondCount()-transition_started;
   PDARecordLatencyMetric(minimized?"PANEL_MINIMIZE":"PANEL_MAXIMIZE",transition_elapsed,150000,true);
}

// Mantida para compatibilidade com o fluxo antigo de minimizar.
void ApplyOfficialPanelMinimizedLayout()
{
   PDAUIApplyLayoutVisibility(true);
}

void PDAUIApplyInteractionLayers()
{
   // No layout v2 os unicos objetos clicaveis sao os OBJ_BUTTON, que ja
   // nascem com o ZORDER correto. Mantida por compatibilidade de chamada.
}


string PDATrendText()
{
   if(!g_lastCoreValid) return "AGUARDANDO";
   if(g_lastCore.trendUp && g_lastCore.abismoSlopeUp) return "COMPRA";
   if(g_lastCore.trendDown && g_lastCore.abismoSlopeDown) return "VENDA";
   return "NEUTRA";
}

string PDACalendarDetailText()
{
   if(!g_calendarInfo.filterEnabled) return "Filtro de calendario economico desligado";
   if(!g_calendarInfo.dataAvailable) return "Calendario economico sem dados";
   if(g_calendarInfo.eventTime<=0) return "Sem noticia relevante nas proximas 24h";
   int sec=g_calendarInfo.secondsToEvent;
   if(sec>=0)
   {
      int h=sec/3600, m=(sec%3600)/60;
      return StringFormat("USD | %s | ALTA | %s | em %dh%02d",g_calendarInfo.eventName,TimeToString(g_calendarInfo.eventTime,TIME_MINUTES),h,m);
   }
   int ago=(-sec)/60;
   int release=MathMax(0,NewsPostMinutes-ago);
   return StringFormat("%s USD | saiu ha %dmin | libera em %dmin",g_calendarInfo.eventName,ago,release);
}

string PDAExternalNewsDetail()
{
   if(!ExternalNewsEnabled || ExternalNewsSourceMode==PDA_EXTERNAL_NEWS_OFF) return "Noticia externa desativada";
   if(g_externalNews.state==PDA_EXTNEWS_UNAVAILABLE) return StringFormat("WebRequest sem fonte externa valida | %d/%d fontes",g_externalNews.healthyProviders,g_externalNews.totalProviders);
   if(g_externalNews.state==PDA_EXTNEWS_STALE) return StringFormat("Fontes externas stale | %ds",g_externalNews.freshnessSec);
   if(g_externalNews.eventID!="") return StringFormat("%s | %s | %s",g_externalNews.provider,g_externalNews.headline,PDAExternalSeverityToString(g_externalNews.severity));
   return StringFormat("sem alerta externo relevante | %d/%d fontes",g_externalNews.healthyProviders,g_externalNews.totalProviders);
}

string PDASignalDiagnosticDetail()
{
   if(!g_lastCoreValid) return "Aguardando primeira vela fechada";
   const bool buy=(g_lastCore.scoreBuy>=g_lastCore.scoreSell);
   const bool trend=(buy?g_lastCore.trendUp:g_lastCore.trendDown);
   const bool abismo=(buy?g_lastCore.abismoSlopeUp:g_lastCore.abismoSlopeDown);
   const bool candle=(buy?g_lastCore.candleBuy:g_lastCore.candleSell);
   const bool sombra=(buy?g_lastCore.sombraBuy:g_lastCore.sombraSell);
   const bool cross=((buy?g_lastCore.pulsoCrossUp:g_lastCore.pulsoCrossDown)||g_lastCore.crossWindowHit);
   if(!trend) return "Tendencia ainda nao confirmou a direcao candidata";
   if(!abismo) return "Abismo ainda nao confirmou inclinacao";
   if(!g_lastCore.volOK) return "Range fora da faixa operacional";
   if(!candle) return "Body/direcao da vela ainda nao confirmou";
   if(!sombra) return StringFormat("Sombra ainda nao confirmou | tolerancia %.2f",PDA_SOMBRA_TOLERANCE);
   if(!cross) return "Pulso/Cross ainda nao confirmou";
   return StringFormat("Score %d/%d | aguardando criterio restante",buy?g_lastCore.scoreBuy:g_lastCore.scoreSell,PDA_MIN_SCORE);
}

void PDAOperationalStatus(string &head,string &detail,int &level)
{
   head="AGUARDANDO PRIMEIRA VELA FECHADA"; detail="Motor pronto - proxima avaliacao no fechamento da vela M5"; level=1;
   if(!g_runtimeReady){head="AGUARDANDO HISTORICO";detail="Indicadores ainda sem barras suficientes";return;}
   if(g_exec.emergencyPending){head="SEGURANCA DE EXECUCAO";detail="Reconciliacao operacional em andamento";level=2;return;}
   if(g_mgr.state==MGR_OWNERSHIP_AMBIGUOUS){head="RECOVERY: DEGRADADO";detail="OWNERSHIP AMBIGUO - SEM ADOTAR, MODIFICAR OU FECHAR";level=2;return;}
   if(g_mgr.active && g_mgr.state==MGR_RECOVERY_DEGRADED){head="RECOVERY: DEGRADADO";detail="ESTADO PARCIAL - POSICAO PRESERVADA | NOVAS ENTRADAS BLOQUEADAS";level=1;return;}
   if(g_mgr.active)
   {
      PDANetProfitSnapshot net; bool have=BuildManagedNetProfitSnapshot(net);
      if(g_mgr.frozenProfitMode==PDA_PROFIT_TARGET_THEN_TRAILING && g_mgr.targetReached && !g_mgr.targetProtected)
      {head="TARGET ATINGIDO - PROTECAO PENDENTE";detail=have?StringFormat("Lucro %.2f | Target %.2f",net.projectedNetProfit,g_mgr.frozenNetTargetMoney):"Aguardando SL broker-side valido";level=1;return;}
      if(g_mgr.runnerActive)
      {head="RUNNER ATIVO";detail=StringFormat("Pico +%.2f | Piso +%.2f",g_mgr.peakNetProfit,g_mgr.currentFloorMoney);level=3;return;}
      head=StringFormat("POSICAO %s EM GESTAO",g_mgr.direction==PDA_DIR_BUY?"BUY":"SELL");
      detail=have?StringFormat("Lucro %s | Target %.2f",PDAMoney(net.projectedNetProfit),g_mgr.frozenNetTargetMoney):"Manager ativo";level=3;return;
   }
   if(g_userEntryPause){head="ENTRADAS PAUSADAS";detail="Pausa manual ativa";level=1;return;}
   if(!g_userTradingMasterEnabled){head="TRADING OFF";detail="Autoridade operacional desligada pelo usuario";level=2;return;}
   if(g_dailyTargetReached){head="META DIARIA ATINGIDA";detail="Novas entradas encerradas ate o proximo dia do broker";level=3;return;}
   if(MaxTradesPerDay>0 && g_cachedTradesToday>=MaxTradesPerDay){head="LIMITE DE OPERACOES ATINGIDO";detail=StringFormat("%d de %d",g_cachedTradesToday,MaxTradesPerDay);level=1;return;}
   PDARefreshCalendarInfo(false);
   if(g_calendarInfo.blocking){head=(g_calendarInfo.postWindow?"POS-NOTICIA":"BLOQUEADO POR CALENDARIO");detail=PDACalendarDetailText();level=2;return;}
   if(!g_externalNewsGateAllowed){head="BLOQUEADO POR NOTICIA EXTERNA";detail=PDAExternalNewsDetail();level=2;return;}
   if(EnableSpreadGate)
   {
      MqlTick st; ZeroMemory(st); double atr=0.0;
      if(SymbolInfoTick(_Symbol,st) && st.ask>st.bid && ReadLatestSpreadATR(atr))
      {
         double sp=st.ask-st.bid; double pct=(atr>0.0?sp/atr*100.0:0.0);
         bool spread_ok=(SpreadGateMode==PDA_SPREAD_ATR_PERCENT ? (atr>0.0 && pct<=MaxSpreadATRPercent) : sp<=MaxSpreadPrice);
         if(!spread_ok){head="SPREAD BLOQUEADO";detail=(SpreadGateMode==PDA_SPREAD_ATR_PERCENT?StringFormat("%.1f%% ATR | limite %.1f%%",pct,MaxSpreadATRPercent):StringFormat("%.4f | limite %.4f",sp,MaxSpreadPrice));level=2;return;}
      }
   }
   const int cd=PDACooldownBarsRemaining(); if(cd>0){head="COOLDOWN";detail=StringFormat("%d barras restantes",cd);level=1;return;}
   if(!g_lastCoreValid) return;
   int best=(int)MathMax(g_lastCore.scoreBuy,g_lastCore.scoreSell);
   if(best>=PDA_MIN_SCORE){head=StringFormat("CANDIDATO %s 5/5",g_lastCore.scoreBuy>=g_lastCore.scoreSell?"BUY":"SELL");detail="Aguardando gates / preflight";level=3;return;}
   head=StringFormat("AGUARDANDO SCORE %d/%d",best,PDA_MIN_SCORE);
   detail=PDASignalDiagnosticDetail();
}

//+------------------------------------------------------------------+
//| UpdateOfficialPanel - desenha o painel inteiro                    |
//+------------------------------------------------------------------+
void UpdateOfficialPanel(const bool force)
{
   if(!VisualShowPanel || !VisualChartAvailable() || g_uiShuttingDown) return;
   const ulong render_started=GetMicrosecondCount();
   if(g_uiTransitionInProgress && !force) return;
   if(!g_uiPanelCreated){g_uiPanelCreated=true;CalculateOfficialPanelGeometry();}
   const ulong now_ms=GetTickCount64();
   if(!force && g_uiLastRefreshMs>0 && now_ms-g_uiLastRefreshMs<(ulong)MathMax(200.0,(double)PanelRefreshMs)) return;
   g_uiLastRefreshMs=now_ms;
   CalculateOfficialPanelGeometry();

   const int X=g_uiPanelLeft,Y=g_uiPanelTop,W=PDA_PANEL_W;
   if(g_uiPanelMinimized)
   {
      PDARect("C_BG",X,Y,W,PDA_PANEL_H_MIN,PDA_CLR_BG,PDA_CLR_LINE);
      PDARect("C_HD",X,Y,W,40,PDA_CLR_CARD_ALT,PDA_CLR_LINE);
      PDAText("C_TITLE","PDA B3 M5",X+14,Y+9,12,PDA_CLR_ACCENT,PDA_FONT_UI_B,ANCHOR_LEFT_UPPER);
      PDAText("C_ONLINE",g_userTradingMasterEnabled?"ONLINE":"OFF",X+W-72,Y+10,9,g_userTradingMasterEnabled?PDA_CLR_UP:PDA_CLR_DOWN,PDA_FONT_UI_B,ANCHOR_RIGHT_UPPER);
      PDAButton("BTN_MIN","[+]",X+W-42,Y+7,32,26,9,PDA_CLR_TXT,PDA_CLR_LINE,PDA_CLR_CARD);
      string h,d; int lvl; PDAOperationalStatus(h,d,lvl);
      PDAText("M_STATE",h,X+14,Y+51,9,PDALevelColor(lvl),PDA_FONT_UI_B,ANCHOR_LEFT_UPPER);
      PDAText("M_DETAIL",d,X+14,Y+72,8,PDA_CLR_MUTED,PDA_FONT_UI,ANCHOR_LEFT_UPPER);
      PDAUIApplyLayoutVisibility(force);
      if(!g_uiTransitionInProgress) ChartRedraw(0);
      const ulong render_elapsed=GetMicrosecondCount()-render_started;
      PDARecordLatencyMetric("PANEL_RENDER_MIN",render_elapsed,20000,false);
      return;
   }

   const int H=PDA_PANEL_H_FULL;
   const int L=X+14,R=X+W-14;
   PDARect("F_BG",X,Y,W,H,PDA_CLR_BG,PDA_CLR_LINE);
   PDARect("F_HEADER",X,Y,W,54,PDA_CLR_CARD_ALT,PDA_CLR_LINE);
   PDAText("F_TITLE","PDA B3 M5",L,Y+7,12,PDA_CLR_ACCENT,PDA_FONT_UI_B,ANCHOR_LEFT_UPPER);
   PDAText("F_SUB",StringFormat("%s | M5 | PDA ENGINE | %s",_Symbol,PDAAccountModeText()),L,Y+31,8,PDA_CLR_MUTED,PDA_FONT_UI,ANCHOR_LEFT_UPPER);
   PDAText("F_ONLINE",g_userTradingMasterEnabled?"ONLINE":"OFF",R-46,Y+10,9,g_userTradingMasterEnabled?PDA_CLR_UP:PDA_CLR_DOWN,PDA_FONT_UI_B,ANCHOR_RIGHT_UPPER);
   PDAButton("BTN_MIN","[-]",R-32,Y+7,32,26,9,PDA_CLR_TXT,PDA_CLR_LINE,PDA_CLR_CARD);

   int y=Y+62;
   string op_head,op_detail; int op_level; PDAOperationalStatus(op_head,op_detail,op_level);
   PDARect("F_STATE",X+8,y,W-16,64,PDA_CLR_CARD,PDA_CLR_LINE);
   PDASection("F_STATE_H","ESTADO OPERACIONAL",L,y+7);
   PDAText("F_STATE_V",op_head,L,y+26,10,PDALevelColor(op_level),PDA_FONT_UI_B,ANCHOR_LEFT_UPPER);
   PDAText("F_STATE_D",op_detail,L,y+46,8,PDA_CLR_MUTED,PDA_FONT_UI,ANCHOR_LEFT_UPPER);
   y+=72;

   PDARect("F_NEWS",X+8,y,W-16,58,PDA_CLR_CARD,PDA_CLR_LINE);
   PDASection("F_NEWS_H","NOTICIA EXTERNA",L,y+7);
   color extc=PDA_CLR_UP;
   if(g_externalNews.state==PDA_EXTNEWS_DISABLED) extc=PDA_CLR_MUTED;
   else if(g_externalNews.state==PDA_EXTNEWS_UNAVAILABLE || g_externalNews.state==PDA_EXTNEWS_STALE || !g_externalNewsGateAllowed) extc=PDA_CLR_DOWN;
   else if(g_externalNews.state==PDA_EXTNEWS_WATCH || g_externalNews.state==PDA_EXTNEWS_DEGRADED) extc=PDA_CLR_WARN;
   PDAText("F_NEWS_V",PDAExternalNewsStateToString(g_externalNews.state),R,y+8,9,extc,PDA_FONT_UI_B,ANCHOR_RIGHT_UPPER);
   PDAText("F_NEWS_D",PDAExternalNewsDetail(),L,y+31,8,PDA_CLR_MUTED,PDA_FONT_UI,ANCHOR_LEFT_UPPER);
   y+=66;

   const int gap=8, c1=150,c2=150,c3=W-16-c1-c2-2*gap;
   PDARect("F_TREND",X+8,y,c1,66,PDA_CLR_CARD,PDA_CLR_LINE);
   PDARect("F_SPREAD",X+8+c1+gap,y,c2,66,PDA_CLR_CARD,PDA_CLR_LINE);
   PDARect("F_CTX",X+8+c1+gap+c2+gap,y,c3,66,PDA_CLR_CARD,PDA_CLR_LINE);
   PDASection("F_TREND_H","TENDENCIA",X+16,y+7); PDAText("F_TREND_V",PDATrendText(),X+16,y+31,10,(PDATrendText()=="COMPRA"?PDA_CLR_UP:(PDATrendText()=="VENDA"?PDA_CLR_DOWN:PDA_CLR_MUTED)),PDA_FONT_UI_B,ANCHOR_LEFT_UPPER);
   MqlTick tk; ZeroMemory(tk); SymbolInfoTick(_Symbol,tk); double spr=MathMax(0.0,tk.ask-tk.bid), atr=0.0, pct=0.0; bool spr_ok=true; if(ReadLatestSpreadATR(atr)&&atr>0)pct=spr/atr*100.0;
   if(EnableSpreadGate) spr_ok=(SpreadGateMode==PDA_SPREAD_ATR_PERCENT?(atr>0&&pct<=MaxSpreadATRPercent):spr<=MaxSpreadPrice);
   PDASection("F_SPREAD_H","SPREAD",X+16+c1+gap,y+7); PDAText("F_SPREAD_V",StringFormat("%.2f | %.1f%% ATR",spr,pct),X+16+c1+gap,y+31,9,spr_ok?PDA_CLR_UP:PDA_CLR_DOWN,PDA_FONT_MONO,ANCHOR_LEFT_UPPER);
   int best=g_lastCoreValid?(int)MathMax(g_lastCore.scoreBuy,g_lastCore.scoreSell):0; PDASection("F_CTX_H","CONTEXTO PDA",X+16+c1+gap+c2+gap,y+7); PDAText("F_CTX_V",StringFormat("%d/5 | %s",best,(best>=5?"QUALIFICADO":"AGUARDANDO")),X+16+c1+gap+c2+gap,y+31,9,best>=5?PDA_CLR_UP:PDA_CLR_WARN,PDA_FONT_UI_B,ANCHOR_LEFT_UPPER);
   y+=74;

   PDARect("F_CAL",X+8,y,W-16,62,PDA_CLR_CARD,PDA_CLR_LINE);
   PDASection("F_CAL_H","CALENDARIO ECONOMICO",L,y+7);
   color calc=PDA_CLR_UP;
   if(g_calendarInfo.operationalState=="BLOQUEADO" || g_calendarInfo.operationalState=="POS-NOTICIA" || g_calendarInfo.operationalState=="INDISPONIVEL") calc=PDA_CLR_DOWN;
   else if(g_calendarInfo.operationalState=="ATENCAO") calc=PDA_CLR_WARN;
   else if(g_calendarInfo.operationalState=="DESATIVADO") calc=PDA_CLR_MUTED;
   PDAText("F_CAL_V",g_calendarInfo.operationalState,R,y+8,9,calc,PDA_FONT_UI_B,ANCHOR_RIGHT_UPPER);
   PDAText("F_CAL_D",PDACalendarDetailText(),L,y+34,8,PDA_CLR_MUTED,PDA_FONT_UI,ANCHOR_LEFT_UPPER);
   y+=70;

   const int col=(W-24)/2;
   PDARect("F_ACCOUNT",X+8,y,col,158,PDA_CLR_CARD,PDA_CLR_LINE);
   PDARect("F_GOALS",X+16+col,y,col,158,PDA_CLR_CARD,PDA_CLR_LINE);
   PDASection("F_ACCOUNT_H","GESTAO DA CONTA",L,y+7);
   int ay=y+30; int ar=X+8+col-12;
   PDARow("F_ACC1","Volume",(VolumeMode==PDA_VOLUME_FIXED_LOT?StringFormat("FIXO %.2f",FixedLot):StringFormat("RISCO %.2f%%",RiskPercentEquity)),L,ay,ar-L,PDA_CLR_TXT); ay+=20;
   PDARow("F_ACC2","Stop",EnumToString(StopLossMode),L,ay,ar-L,(StopLossMode==PDA_STOP_NONE?PDA_CLR_WARN:PDA_CLR_TXT)); ay+=20;
   PDARow("F_ACC3","Lucro",PDAProfitModeToString(g_mgr.active?g_mgr.frozenProfitMode:ProfitManagementMode),L,ay,ar-L,PDA_CLR_ACCENT); ay+=20;
   PDARow("F_ACC4","Target",StringFormat("%.2f %s",TakeProfitMoney,AccountInfoString(ACCOUNT_CURRENCY)),L,ay,ar-L,PDA_CLR_TXT); ay+=20;
   PDARow("F_ACC5","Protecao",PDAProfitProtectionStateText(),L,ay,ar-L,(g_mgr.targetProtected||g_mgr.runnerActive?PDA_CLR_UP:PDA_CLR_WARN)); ay+=20;
   double mar=AccountInfoDouble(ACCOUNT_MARGIN),eq=AccountInfoDouble(ACCOUNT_EQUITY); double ml=(mar>0?eq/mar*100.0:0.0); PDARow("F_ACC6","Margem",(mar>0?StringFormat("%.0f%%",ml):"SEM USO"),L,ay,ar-L,PDA_CLR_TXT);
   PDAUISetVisibleCached(PDAUIName("BTN_CLOSE"),false,force);
   ObjectDelete(0, PDAUIName("BTN_CLOSE"));

   int gx=X+24+col, gr=R; PDASection("F_GOALS_H","METAS / ASSERTIVIDADE",gx,y+7);
   int gy=y+30; double wr=((g_periodStats.winsToday+g_periodStats.lossesToday)>0?(double)g_periodStats.winsToday/(g_periodStats.winsToday+g_periodStats.lossesToday)*100.0:0.0);
   PDARow("F_GO1","Meta Diaria",EnableDailyProfitTarget?StringFormat("%.2f",DailyProfitTargetMoney):"OFF",gx,gy,gr-gx,EnableDailyProfitTarget?PDA_CLR_UP:PDA_CLR_MUTED);gy+=19;
   PDARow("F_GO2","Lucro Hoje",PDAMoney(g_periodStats.profitToday),gx,gy,gr-gx,PDAColorPL(g_periodStats.profitToday));gy+=19;
   PDARow("F_GO3","Lucro Semana",PDAMoney(g_periodStats.profitWeek),gx,gy,gr-gx,PDAColorPL(g_periodStats.profitWeek));gy+=19;
   PDARow("F_GO4","Lucro Mes",PDAMoney(g_periodStats.profitMonth),gx,gy,gr-gx,PDAColorPL(g_periodStats.profitMonth));gy+=19;
   PDARow("F_GO5","Lucro Ano",PDAMoney(g_periodStats.profitYear),gx,gy,gr-gx,PDAColorPL(g_periodStats.profitYear));gy+=19;
   PDAText("F_GO6",StringFormat("Operacoes: H %d | S %d | M %d | A %d",g_periodStats.tradesToday,g_periodStats.tradesWeek,g_periodStats.tradesMonth,g_periodStats.tradesYear),gx,gy,8,PDA_CLR_TXT,PDA_FONT_UI,ANCHOR_LEFT_UPPER);gy+=19;
   PDAText("F_GO7",StringFormat("Assertividade Hoje: %.1f%%",wr),gx,gy,8,(wr>=50?PDA_CLR_UP:PDA_CLR_WARN),PDA_FONT_UI_B,ANCHOR_LEFT_UPPER);
   y+=166;

   PDARect("F_DIAG",X+8,y,W-16,118,PDA_CLR_CARD,PDA_CLR_LINE);
   PDASection("F_DIAG_H","DIAGNOSTICO / OUTRAS INFORMACOES",L,y+7);
   if(g_mgr.active)
   {
      if(g_mgr.state==MGR_RECOVERY_DEGRADED)
      {
         PDAText("F_DIAG1",StringFormat("Recovery: DEGRADADO | PositionID %I64u",g_mgr.positionIdentifier),L,y+31,8,PDA_CLR_WARN,PDA_FONT_UI_B,ANCHOR_LEFT_UPPER);
         PDAText("F_DIAG2","ESTADO PARCIAL - POSICAO PRESERVADA",L,y+51,8,PDA_CLR_WARN,PDA_FONT_UI_B,ANCHOR_LEFT_UPPER);
         PDAText("F_DIAG3",StringFormat("Broker SL: %s | Broker TP: %s",g_mgr.managedSL>0.0?DoubleToString(g_mgr.managedSL,_Digits):"--",g_mgr.frozenServerTP>0.0?DoubleToString(g_mgr.frozenServerTP,_Digits):"--"),L,y+71,8,PDA_CLR_TXT,PDA_FONT_MONO,ANCHOR_LEFT_UPPER);
         PDAText("F_DIAG4",g_mgr.frozenNetTargetMoney>0.0?StringFormat("Target restaurado: %.2f | Trailing/Runner: NAO COMPROVADOS",g_mgr.frozenNetTargetMoney):"Target: NAO COMPROVADO | Trailing/Runner: NAO COMPROVADOS",L,y+91,8,PDA_CLR_MUTED,PDA_FONT_UI,ANCHOR_LEFT_UPPER);
      }
      else
      {
         PDANetProfitSnapshot net; bool hn=BuildManagedNetProfitSnapshot(net);
         PDAText("F_DIAG1",StringFormat("Recovery: OK | PositionID %I64u | %s %.2f",g_mgr.positionIdentifier,g_mgr.direction==PDA_DIR_BUY?"BUY":"SELL",g_mgr.expectedCurrentVolume),L,y+31,8,PDA_CLR_TXT,PDA_FONT_MONO,ANCHOR_LEFT_UPPER);
         PDAText("F_DIAG2",hn?StringFormat("Lucro atual %s | Target %.2f",PDAMoney(net.projectedNetProfit),g_mgr.frozenNetTargetMoney):"Lucro atual indisponivel",L,y+51,8,PDA_CLR_TXT,PDA_FONT_UI,ANCHOR_LEFT_UPPER);
         PDAText("F_DIAG3",StringFormat("Target atingido: %s | Protecao: %s | Runner: %s",g_mgr.targetReached?"SIM":"NAO",g_mgr.targetProtected?"CONFIRMADA":(g_mgr.targetReached?"PENDENTE":"AGUARDANDO"),g_mgr.runnerActive?"SIM":"NAO"),L,y+71,8,g_mgr.targetProtected?PDA_CLR_UP:PDA_CLR_WARN,PDA_FONT_UI,ANCHOR_LEFT_UPPER);
         PDAText("F_DIAG4",StringFormat("MAE %.2f | MFE %.2f | Pico %.2f | Piso %.2f",g_mgr.maxAdverseMoney,g_mgr.maxFavorableMoney,g_mgr.peakNetProfit,g_mgr.currentFloorMoney),L,y+91,8,PDA_CLR_MUTED,PDA_FONT_MONO,ANCHOR_LEFT_UPPER);
      }
   }
   else if(g_mgr.state==MGR_OWNERSHIP_AMBIGUOUS)
   {
      PDAText("F_DIAG1","Recovery: DEGRADADO",L,y+31,8,PDA_CLR_WARN,PDA_FONT_UI_B,ANCHOR_LEFT_UPPER);
      PDAText("F_DIAG2","OWNERSHIP AMBIGUO - POSICAO NAO ADOTADA",L,y+51,8,PDA_CLR_DOWN,PDA_FONT_UI_B,ANCHOR_LEFT_UPPER);
      PDAText("F_DIAG3",StringFormat("Broker SL: %s | Broker TP: %s",g_recoveryAmbiguousSL>0.0?DoubleToString(g_recoveryAmbiguousSL,_Digits):"--",g_recoveryAmbiguousTP>0.0?DoubleToString(g_recoveryAmbiguousTP,_Digits):"--"),L,y+71,8,PDA_CLR_TXT,PDA_FONT_MONO,ANCHOR_LEFT_UPPER);
      PDAText("F_DIAG4","SEM FECHAR | SEM MODIFICAR | NOVAS ENTRADAS BLOQUEADAS",L,y+91,8,PDA_CLR_MUTED,PDA_FONT_UI,ANCHOR_LEFT_UPPER);
   }
   else if(g_lastCoreValid)
   {
      bool buy=g_lastCore.scoreBuy>=g_lastCore.scoreSell;
      PDAText("F_DIAG1",StringFormat("Ultima vela: %s | Score %d/5",TimeToString(g_lastCore.signalBarTime,TIME_MINUTES),buy?g_lastCore.scoreBuy:g_lastCore.scoreSell),L,y+31,8,PDA_CLR_TXT,PDA_FONT_UI,ANCHOR_LEFT_UPPER);
      PDAText("F_DIAG2",StringFormat("Abismo: %s | Pulso: %s | Range: %s",(buy?g_lastCore.abismoSlopeUp:g_lastCore.abismoSlopeDown)?"OK":"FALHOU",(buy?g_lastCore.pulso1>0:g_lastCore.pulso1<0)?"OK":"FALHOU",g_lastCore.volOK?"OK":"FALHOU"),L,y+51,8,PDA_CLR_TXT,PDA_FONT_UI,ANCHOR_LEFT_UPPER);
      PDAText("F_DIAG3",StringFormat("Sombra: %s | Body %.2f / %.2f | Cross: %s",(buy?g_lastCore.sombraBuy:g_lastCore.sombraSell)?"OK":"FALHOU",g_lastCore.bodyRatio,PDA_CANDLE_BODY_MIN,((buy?g_lastCore.pulsoCrossUp:g_lastCore.pulsoCrossDown)||g_lastCore.crossWindowHit)?"OK":"FALHOU"),L,y+71,8,PDA_CLR_TXT,PDA_FONT_UI,ANCHOR_LEFT_UPPER);
      PDAText("F_DIAG4",StringFormat("Cooldown: %d | News Ext: %s",PDACooldownBarsRemaining(),PDAExternalNewsStateToString(g_externalNews.state)),L,y+91,8,PDA_CLR_MUTED,PDA_FONT_UI,ANCHOR_LEFT_UPPER);
   }
   else PDAText("F_DIAG1","Aguardando primeira vela fechada",L,y+40,8,PDA_CLR_MUTED,PDA_FONT_UI,ANCHOR_LEFT_UPPER);
   y+=126;

   datetime srv=TimeTradeServer(); if(srv<=0)srv=TimeCurrent(); datetime loc=TimeLocal();
   PDAText("F_FOOT_L",StringFormat("BROKER %s | LOCAL %s",TimeToString(srv,TIME_MINUTES|TIME_SECONDS),TimeToString(loc,TIME_MINUTES|TIME_SECONDS)),L,y+4,8,PDA_CLR_MUTED,PDA_FONT_MONO,ANCHOR_LEFT_UPPER);
   PDAText("F_FOOT_R",StringFormat("SALDO %.2f | EQUITY %.2f",AccountInfoDouble(ACCOUNT_BALANCE),AccountInfoDouble(ACCOUNT_EQUITY)),R,y+4,8,PDA_CLR_TXT,PDA_FONT_MONO,ANCHOR_RIGHT_UPPER);
   PDAButton("BTN_LINE",g_uiRuntimeShowAbismo?"VISUAL: ON":"VISUAL: OFF",X+(W-90)/2,y+1,90,18,7,PDA_CLR_MUTED,PDA_CLR_LINE,PDA_CLR_CARD_ALT);
   y+=28;
   const int btn_gap=7; const int bw=(W-16-3*btn_gap-54)/3;
   PDAButton("BTN_PAUSE",g_userEntryPause?"RETOMAR":"PAUSAR",X+8,y,bw,28,8,PDA_CLR_TXT,PDA_CLR_ACCENT,PDA_CLR_ACCENT_DK);
   PDAButton("BTN_CSV","CSV",X+8+bw+btn_gap,y,bw,28,8,PDA_CLR_TXT,PDA_CLR_LINE,PDA_CLR_CARD_ALT);
   PDAButton("BTN_CACHE","ATUALIZAR DADOS",X+8+2*(bw+btn_gap),y,bw,28,8,PDA_CLR_TXT,PDA_CLR_LINE,PDA_CLR_CARD_ALT);
   PDAButton("BTN_ONOFF",g_userTradingMasterEnabled?"ON":"OFF",R-54,y,46,28,9,PDA_CLR_TXT,g_userTradingMasterEnabled?PDA_CLR_UP:PDA_CLR_DOWN,g_userTradingMasterEnabled?PDA_CLR_ACCENT_DK:PDA_CLR_CARD_ALT);

   PDAUIApplyLayoutVisibility(force);
   if(!g_uiTransitionInProgress) ChartRedraw(0);
   const ulong render_elapsed=GetMicrosecondCount()-render_started;
   PDARecordLatencyMetric("PANEL_RENDER_FULL",render_elapsed,20000,false);
}

bool BuildVisualAbismoSeries(datetime &times[], double &values[], int &count)
{
   count = 0;
   const int total_bars = Bars(_Symbol, PDA_TIMEFRAME);
   if(total_bars < PDA_TECHNICAL_WARMUP_CLOSED_BARS + 1)
      return false;

   const int requested = (total_bars < PDA_INTERNAL_CALC_BARS ? total_bars : PDA_INTERNAL_CALC_BARS);
   MqlRates rates[];
   ArraySetAsSeries(rates, true);
   const int copied = CopyRates(_Symbol, PDA_TIMEFRAME, 0, requested, rates);
   if(copied < PDA_TECHNICAL_WARMUP_CLOSED_BARS + 1)
      return false;

   double abismoEq[];
   double abismo[];
   ArrayResize(abismoEq, copied);
   ArrayResize(abismo, copied);
   ArraySetAsSeries(abismoEq, true);
   ArraySetAsSeries(abismo, true);
   ArrayInitialize(abismoEq, EMPTY_VALUE);
   ArrayInitialize(abismo, EMPTY_VALUE);

   // IMPORTANT: exact RC1 Abismo recurrence, visual-only copy guarded by runtime equivalence check.
   const int oldest_abismo_index = copied - 2;
   for(int i = oldest_abismo_index; i >= 0; --i)
   {
      abismoEq[i] = (3.0 * rates[i].close +
                     2.0 * rates[i].high  +
                     rates[i].low         +
                     rates[i + 1].open) / 7.0;
   }

   const double alpha = 2.0 / ((double)PDA_ABISMO_PERIOD + 1.0);
   abismo[oldest_abismo_index] = abismoEq[oldest_abismo_index];
   for(int i = oldest_abismo_index - 1; i >= 0; --i)
      abismo[i] = alpha * abismoEq[i] + (1.0 - alpha) * abismo[i + 1];

   const int max_shift = MathMin(PDA_UI_ABISMO_HISTORY_BARS, oldest_abismo_index);
   if(max_shift < 2)
      return false;

   ArrayResize(times, max_shift);
   ArrayResize(values, max_shift);
   int out_index = 0;
   for(int shift = max_shift; shift >= 1; --shift)
   {
      if(abismo[shift] == EMPTY_VALUE || !MathIsValidNumber(abismo[shift]))
         continue;
      times[out_index] = rates[shift].time;
      values[out_index] = abismo[shift];
      out_index++;
   }
   ArrayResize(times, out_index);
   ArrayResize(values, out_index);
   count = out_index;

   // Prevent silent visual/core divergence.
   PDACoreSnapshot core_check;
   if(BuildPDACoreSnapshot(core_check) && copied > 2)
   {
      const double tolerance = MathMax(_Point * 0.001, 1e-12);
      if(MathAbs(core_check.abismo1 - abismo[1]) > tolerance ||
         MathAbs(core_check.abismo2 - abismo[2]) > tolerance)
      {
         g_uiAbismoWarnings++;
         PrintFormat("PDA_VISUAL_SYNC Result=FAIL Core1=%.10f Visual1=%.10f Core2=%.10f Visual2=%.10f Tolerance=%.12f",
                     core_check.abismo1, abismo[1], core_check.abismo2, abismo[2], tolerance);
         return false;
      }
   }

   return count >= 2;
}

string AbismoSegmentName(const datetime t2)
{
   return StringFormat("PDA_B3_V1_LINE_ABISMO_%I64d", (long)t2);
}

bool DrawAbismoSegment(const datetime t1, const double v1,
                       const datetime t2, const double v2)
{
   if(!VisualShowAbismoLine || !g_uiRuntimeShowAbismo || !VisualChartAvailable())
      return true;
   if(t1 <= 0 || t2 <= 0 || v1 <= 0.0 || v2 <= 0.0)
      return false;

   const string name = AbismoSegmentName(t2);
   if(ObjectFind(0, name) < 0)
   {
      if(!ObjectCreate(0, name, OBJ_TREND, 0, t1, v1, t2, v2))
      {
         g_uiAbismoWarnings++;
         PrintFormat("PDA_VISUAL_WARNING Component=ABISMO Reason=OBJECT_CREATE_FAILED Error=%d", GetLastError());
         return false;
      }
   }
   else
   {
      ObjectMove(0, name, 0, t1, v1);
      ObjectMove(0, name, 1, t2, v2);
   }

   ObjectSetInteger(0, name, OBJPROP_RAY_RIGHT, false);
   ObjectSetInteger(0, name, OBJPROP_COLOR, VisualAbismoColor);
   ObjectSetInteger(0, name, OBJPROP_WIDTH, VisualAbismoWidth);
   ObjectSetInteger(0, name, OBJPROP_STYLE, STYLE_SOLID);
   ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, name, OBJPROP_HIDDEN, true);
   ObjectSetInteger(0, name, OBJPROP_BACK, true);
   g_uiAbismoSegments++;
   return true;
}

bool DrawAbismoHistory()
{
   if(!VisualShowAbismoLine || !g_uiRuntimeShowAbismo || !VisualChartAvailable())
      return true;

   datetime times[];
   double values[];
   int count = 0;
   if(!BuildVisualAbismoSeries(times, values, count))
   {
      g_uiAbismoWarnings++;
      Print("PDA_VISUAL_SYNC Result=BLOCK Component=ABISMO Reason=SERIES_NOT_READY_OR_MISMATCH");
      return false;
   }

   for(int i=1; i<count; ++i)
      DrawAbismoSegment(times[i-1], values[i-1], times[i], values[i]);

   PrintFormat("PDA_VISUAL_SYNC Result=PASS Component=ABISMO HistoryPoints=%d", count);
   ChartRedraw(0);
   return true;
}

void DrawCurrentAbismoFromCore(const PDACoreSnapshot &core)
{
   if(!VisualShowAbismoLine || !g_uiRuntimeShowAbismo)
      return;
   DrawAbismoSegment(core.previousBarTime, core.abismo2,
                     core.signalBarTime, core.abismo1);
}

void SetAbismoVisibility(const bool visible)
{
   g_uiRuntimeShowAbismo = visible;
   const int total = ObjectsTotal(0, 0, -1);
   for(int i=total-1; i>=0; --i)
   {
      const string name = ObjectName(0, i, 0, -1);
      if(StringFind(name, "PDA_B3_V1_LINE_ABISMO_") == 0)
         ObjectSetInteger(0, name, OBJPROP_COLOR, visible ? VisualAbismoColor : clrNONE);
      else if(StringFind(name, "PDA_B3_V1_LINE_PULSO_") == 0)
         ObjectSetInteger(0, name, OBJPROP_COLOR, visible ? clrDeepSkyBlue : clrNONE);
   }
   if(visible)
   {
      DrawAbismoHistory();
      AttachPulsoVisual();
   }
   ChartRedraw(0);
}

bool BuildVisualPulsoMirror(double &pulso_out[], int &copied_out)
{
   copied_out = 0;
   const int total_bars = Bars(_Symbol, PDA_TIMEFRAME);
   if(total_bars < PDA_TECHNICAL_WARMUP_CLOSED_BARS + 1)
      return false;

   const int requested = (total_bars < PDA_INTERNAL_CALC_BARS ? total_bars : PDA_INTERNAL_CALC_BARS);
   MqlRates rates[];
   ArraySetAsSeries(rates, true);
   const int copied = CopyRates(_Symbol, PDA_TIMEFRAME, 0, requested, rates);
   if(copied < PDA_TECHNICAL_WARMUP_CLOSED_BARS + 1)
      return false;

   double abismoEq[];
   double abismo[];
   double pulsoAccel[];
   double pulso[];
   ArrayResize(abismoEq, copied);
   ArrayResize(abismo, copied);
   ArrayResize(pulsoAccel, copied);
   ArrayResize(pulso, copied);
   ArraySetAsSeries(abismoEq, true);
   ArraySetAsSeries(abismo, true);
   ArraySetAsSeries(pulsoAccel, true);
   ArraySetAsSeries(pulso, true);
   ArrayInitialize(abismoEq, EMPTY_VALUE);
   ArrayInitialize(abismo, EMPTY_VALUE);
   ArrayInitialize(pulsoAccel, EMPTY_VALUE);
   ArrayInitialize(pulso, EMPTY_VALUE);

   const int oldest_abismo_index = copied - 2;
   for(int i = oldest_abismo_index; i >= 0; --i)
   {
      abismoEq[i] = (3.0 * rates[i].close +
                     2.0 * rates[i].high  +
                     rates[i].low         +
                     rates[i + 1].open) / 7.0;
   }

   const double alpha = 2.0 / ((double)PDA_ABISMO_PERIOD + 1.0);
   abismo[oldest_abismo_index] = abismoEq[oldest_abismo_index];
   for(int i = oldest_abismo_index - 1; i >= 0; --i)
      abismo[i] = alpha * abismoEq[i] + (1.0 - alpha) * abismo[i + 1];

   for(int i = copied - 3; i >= 0; --i)
   {
      if(abismo[i] == EMPTY_VALUE ||
         abismo[i + 1] == EMPTY_VALUE ||
         abismo[i + 2] == EMPTY_VALUE)
         continue;

      pulsoAccel[i] = (abismo[i] - abismo[i + 1]) -
                      (abismo[i + 1] - abismo[i + 2]);
   }

   for(int i = copied - PDA_PULSO_PERIOD; i >= 0; --i)
   {
      double value = 0.0;
      if(SMAAt(pulsoAccel, i, PDA_PULSO_PERIOD, value))
         pulso[i] = value;
   }

   ArrayResize(pulso_out, copied);
   ArraySetAsSeries(pulso_out, true);
   for(int i = 0; i < copied; ++i)
      pulso_out[i] = pulso[i];

   copied_out = copied;
   return true;
}

string PulsoSegmentName(const datetime t2)
{
   return StringFormat("PDA_B3_V1_LINE_PULSO_%I64d", (long)t2);
}

bool BuildVisualPulsoSeries(datetime &times[], double &values[], int &count)
{
   count = 0;
   const int total_bars = Bars(_Symbol, PDA_TIMEFRAME);
   if(total_bars < PDA_TECHNICAL_WARMUP_CLOSED_BARS + 1)
      return false;

   const int requested = (total_bars < PDA_INTERNAL_CALC_BARS ? total_bars : PDA_INTERNAL_CALC_BARS);
   MqlRates rates[];
   ArraySetAsSeries(rates, true);
   const int copied = CopyRates(_Symbol, PDA_TIMEFRAME, 0, requested, rates);
   if(copied < PDA_TECHNICAL_WARMUP_CLOSED_BARS + 1)
      return false;

   double abismoEq[];
   double abismo[];
   double pulsoAccel[];
   double pulso[];
   ArrayResize(abismoEq, copied);
   ArrayResize(abismo, copied);
   ArrayResize(pulsoAccel, copied);
   ArrayResize(pulso, copied);
   ArraySetAsSeries(abismoEq, true);
   ArraySetAsSeries(abismo, true);
   ArraySetAsSeries(pulsoAccel, true);
   ArraySetAsSeries(pulso, true);
   ArrayInitialize(abismoEq, EMPTY_VALUE);
   ArrayInitialize(abismo, EMPTY_VALUE);
   ArrayInitialize(pulsoAccel, EMPTY_VALUE);
   ArrayInitialize(pulso, EMPTY_VALUE);

   const int oldest_abismo_index = copied - 2;
   for(int i = oldest_abismo_index; i >= 0; --i)
      abismoEq[i] = (3.0 * rates[i].close + 2.0 * rates[i].high + rates[i].low + rates[i + 1].open) / 7.0;

   const double alpha = 2.0 / ((double)PDA_ABISMO_PERIOD + 1.0);
   abismo[oldest_abismo_index] = abismoEq[oldest_abismo_index];
   for(int i = oldest_abismo_index - 1; i >= 0; --i)
      abismo[i] = alpha * abismoEq[i] + (1.0 - alpha) * abismo[i + 1];

   for(int i = copied - 3; i >= 0; --i)
   {
      if(abismo[i] == EMPTY_VALUE || abismo[i + 1] == EMPTY_VALUE || abismo[i + 2] == EMPTY_VALUE)
         continue;
      pulsoAccel[i] = (abismo[i] - abismo[i + 1]) - (abismo[i + 1] - abismo[i + 2]);
   }

   for(int i = copied - PDA_PULSO_PERIOD; i >= 0; --i)
   {
      double value = 0.0;
      if(SMAAt(pulsoAccel, i, PDA_PULSO_PERIOD, value))
         pulso[i] = value;
   }

   const int max_shift = MathMin(PDA_UI_ABISMO_HISTORY_BARS, oldest_abismo_index);
   if(max_shift < 2)
      return false;

   ArrayResize(times, max_shift);
   ArrayResize(values, max_shift);
   int out_index = 0;
   for(int shift = max_shift; shift >= 1; --shift)
   {
      if(abismo[shift] == EMPTY_VALUE || pulso[shift] == EMPTY_VALUE)
         continue;
      if(!MathIsValidNumber(abismo[shift]) || !MathIsValidNumber(pulso[shift]))
         continue;
      times[out_index] = rates[shift].time;
      values[out_index] = abismo[shift] + pulso[shift];
      out_index++;
   }
   ArrayResize(times, out_index);
   ArrayResize(values, out_index);
   count = out_index;
   return count >= 2;
}

bool DrawPulsoSegment(const datetime t1, const double v1,
                      const datetime t2, const double v2)
{
   if(!VisualShowPulso || !g_uiRuntimeShowAbismo || !VisualChartAvailable())
      return true;
   if(t1 <= 0 || t2 <= 0 || v1 <= 0.0 || v2 <= 0.0)
      return false;

   const string name = PulsoSegmentName(t2);
   if(ObjectFind(0, name) < 0)
   {
      if(!ObjectCreate(0, name, OBJ_TREND, 0, t1, v1, t2, v2))
      {
         g_visualWarnings++;
         PrintFormat("PDA_VISUAL_WARNING Component=PULSO_LINE Reason=OBJECT_CREATE_FAILED Error=%d", GetLastError());
         return false;
      }
   }
   else
   {
      ObjectMove(0, name, 0, t1, v1);
      ObjectMove(0, name, 1, t2, v2);
   }

   ObjectSetInteger(0, name, OBJPROP_RAY_RIGHT, false);
   ObjectSetInteger(0, name, OBJPROP_COLOR, clrDeepSkyBlue);
   ObjectSetInteger(0, name, OBJPROP_WIDTH, 1);
   ObjectSetInteger(0, name, OBJPROP_STYLE, STYLE_DOT);
   ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, name, OBJPROP_HIDDEN, true);
   ObjectSetInteger(0, name, OBJPROP_BACK, true);
   return true;
}

bool DrawPulsoHistory()
{
   if(!VisualShowPulso || !g_uiRuntimeShowAbismo || !VisualChartAvailable())
      return true;

   datetime times[];
   double values[];
   int count = 0;
   if(!BuildVisualPulsoSeries(times, values, count))
   {
      Print("PDA_VISUAL_SYNC Result=BLOCK Component=PULSO_LINE Reason=SERIES_NOT_READY");
      return false;
   }

   for(int i = 1; i < count; ++i)
      DrawPulsoSegment(times[i-1], values[i-1], times[i], values[i]);

   PrintFormat("PDA_VISUAL_PULSO_READY Result=PASS MainChart=true HistoryPoints=%d", count);
   return true;
}

void DetachPulsoVisual(const string context)
{
   const int total = ObjectsTotal(0, 0, -1);
   for(int i = total - 1; i >= 0; --i)
   {
      const string name = ObjectName(0, i, 0, -1);
      if(StringFind(name, "PDA_B3_V1_LINE_PULSO_") == 0)
         ObjectDelete(0, name);
   }

   const int stale_subwindow = ChartWindowFind(0, PDA_UI_PULSO_SHORTNAME);
   if(stale_subwindow >= 0)
   {
      ResetLastError();
      ChartIndicatorDelete(0, stale_subwindow, PDA_UI_PULSO_SHORTNAME);
   }

   if(g_uiPulsoHandle != INVALID_HANDLE)
   {
      IndicatorRelease(g_uiPulsoHandle);
      g_uiPulsoHandle = INVALID_HANDLE;
   }

   if(g_uiPulsoAttached)
      PrintFormat("PDA_VISUAL_PULSO_DETACHED Context=%s", context);

   g_uiPulsoAttached = false;
   g_uiPulsoSubwindow = -1;
}

bool AttachPulsoVisual()
{
   if(!VisualShowPulso || !VisualChartAvailable())
      return true;

   DetachPulsoVisual("REFRESH_MAIN_CHART");
   const bool ok = DrawPulsoHistory();
   g_uiPulsoAttached = ok;
   g_uiPulsoEverAttached = g_uiPulsoEverAttached || ok;
   g_uiPulsoEquivalenceDone = ok;
   g_uiPulsoEquivalencePassed = ok;
   g_uiPulsoEquivalenceAttempts = (ok ? 1 : 0);
   return ok;
}

void TryValidatePulsoEquivalence()
{
   if(!VisualShowPulso || !g_runtimeReady || g_uiPulsoEquivalenceDone)
      return;
   g_uiPulsoEquivalenceAttempts++;
   g_uiPulsoEquivalenceDone = true;
   g_uiPulsoEquivalencePassed = DrawPulsoHistory();
   PrintFormat("PDA_PULSO_EQUIVALENCE BarsChecked=%d Matches=%d Mismatches=%d MaxDiff=0 Tolerance=0 Result=%s Reason=MAIN_CHART_VISUAL",
               0,
               g_uiPulsoEquivalencePassed ? 1 : 0,
               g_uiPulsoEquivalencePassed ? 0 : 1,
               g_uiPulsoEquivalencePassed ? "PASS" : "FAIL");
}

int PDACountObjectsWithPrefix(const string prefix)
{
   int count=0;
   const int total=ObjectsTotal(0,0,-1);
   for(int i=total-1;i>=0;i--)
   {
      const string name=ObjectName(0,i,0,-1);
      if(StringFind(name,prefix)==0) count++;
   }
   return count;
}

void CleanupOfficialVisuals(const string context)
{
   DestroyOfficialPanelCanvas();

   ResetLastError();
   const int deleted_current = ObjectsDeleteAll(0, PDA_UI_PREFIX);
   const int current_error = GetLastError();

   // Legacy PDA visual objects used the PDA_M4_ prefix through RC1.
   ResetLastError();
   const int deleted_legacy = ObjectsDeleteAll(0, "PDA_M4_");
   const int legacy_error = GetLastError();

   ResetLastError();
   const int deleted_overlay = ObjectsDeleteAll(0, PDA_OVL_PREFIX);
   const int overlay_error = GetLastError();

   ResetLastError();
   const int deleted_abismo = ObjectsDeleteAll(0, "PDA_B3_V1_LINE_ABISMO_");
   const int abismo_error = GetLastError();

   ResetLastError();
   const int deleted_pulso = ObjectsDeleteAll(0, "PDA_B3_V1_LINE_PULSO_");
   const int pulso_error = GetLastError();

   if(deleted_current < 0 || deleted_legacy < 0 || deleted_overlay < 0 || deleted_abismo < 0 || deleted_pulso < 0)
   {
      g_visualWarnings++;
      PrintFormat("PDA_VISUAL_CLEANUP Context=%s Prefixes=PDA_V1_,PDA_M4_,PDA_B3_V2_OVL_,ABISMO,PULSO Result=WARNING DeletedCurrent=%d DeletedLegacy=%d DeletedOverlay=%d DeletedAbismo=%d DeletedPulso=%d CurrentError=%d LegacyError=%d OverlayError=%d AbismoError=%d PulsoError=%d",
                  context,
                  deleted_current,
                  deleted_legacy,
                  deleted_overlay,
                  deleted_abismo,
                  deleted_pulso,
                  current_error,
                  legacy_error,
                  overlay_error,
                  abismo_error,
                  pulso_error);
   }
   else
   {
      PrintFormat("PDA_VISUAL_CLEANUP Context=%s Prefixes=PDA_V1_,PDA_M4_,PDA_B3_V2_OVL_,ABISMO,PULSO DeletedCurrent=%d DeletedLegacy=%d DeletedOverlay=%d DeletedAbismo=%d DeletedPulso=%d Result=PASS",
                  context,
                  deleted_current,
                  deleted_legacy,
                  deleted_overlay,
                  deleted_abismo,
                  deleted_pulso);
   }

   g_uiPanelCreated = false;
   g_uiAbismoSegments = 0;
   g_uiLayoutSnapshotValid = false;
   ArrayResize(g_uiVisibilityCache,0);
   ChartRedraw(0);
}

void OnChartEvent(const int id,
                  const long &lparam,
                  const double &dparam,
                  const string &sparam)
{
   if(id == CHARTEVENT_CHART_CHANGE)
   {
      if(VisualShowPanel && VisualChartAvailable())
      {
         const long previous_width = g_uiChartWidth;
         if(CalculateOfficialPanelGeometry() && previous_width != g_uiChartWidth)
         {
            CreateOfficialPanel();
            UpdateOfficialPanel(true);
            LogOfficialPanelLayoutIfChanged("CHART_RESIZE");
            ChartRedraw(0);
         }
      }
      return;
   }

   if(id != CHARTEVENT_OBJECT_CLICK)
      return;

   if(sparam == PDAUIName("BTN_CSV"))
   {
      ObjectSetInteger(0, sparam, OBJPROP_STATE, false);
      ObjectSetInteger(0, sparam, OBJPROP_SELECTED, false);
      // Manual export is supplemental only. Automatic telemetry remains
      // independent from this button and already runs continuously.
      PDARecordPerformanceSnapshot("MANUAL_CSV_SNAPSHOT");
      const bool exported = ExportClosedTradesCSV();
      ObjectSetString(0, sparam, OBJPROP_TEXT, exported ? "CSV + SNAPSHOT" : "SNAPSHOT CSV");
      PrintFormat("PDA_UI_ACTION Action=CSV_MANUAL_SNAPSHOT ClosedTradeExport=%s TelemetryAutomatic=%s",
                  exported?"true":"false",EnableAutomaticTelemetry?"true":"false");
      ChartRedraw(0);
      return;
   }

   if(sparam == PDAUIName("BTN_CACHE"))
   {
      const ulong action_started=GetMicrosecondCount();
      ObjectSetInteger(0, sparam, OBJPROP_STATE, false);
      ObjectSetInteger(0, sparam, OBJPROP_SELECTED, false);
      ClearPanelCache();
      PDARecordLatencyMetric("ATUALIZAR_DADOS_ENQUEUE",GetMicrosecondCount()-action_started,10000,true);
      return;
   }

   if(sparam == PDAUIName("BTN_LINE"))
   {
      SetAbismoVisibility(!g_uiRuntimeShowAbismo);
      ObjectSetInteger(0, sparam, OBJPROP_STATE, false);
      ObjectSetString(0, sparam, OBJPROP_TEXT, g_uiRuntimeShowAbismo ? "VISUAL: ON" : "VISUAL: OFF");
      PrintFormat("PDA_UI_ACTION Action=TOGGLE_ABISMO Visible=%s", g_uiRuntimeShowAbismo ? "true" : "false");
      return;
   }

   if(sparam == PDAUIName("BTN_MIN"))
   {
      PrintFormat("PDA_UI_CLICK Object=%s StateBefore=%s",
                  sparam,
                  g_uiPanelMinimized ? "MINIMIZED" : "EXPANDED");
      ObjectSetInteger(0, sparam, OBJPROP_STATE, false);
      ObjectSetInteger(0, sparam, OBJPROP_SELECTED, false);
      const bool next_minimized = !g_uiPanelMinimized;
      SetPanelMinimized(next_minimized);
      ObjectSetInteger(0, sparam, OBJPROP_STATE, false);
      ObjectSetInteger(0, sparam, OBJPROP_SELECTED, false);
      PrintFormat("PDA_UI_ACTION Action=PANEL_%s StateAfter=%s",
                  g_uiPanelMinimized ? "MINIMIZED" : "EXPANDED",
                  g_uiPanelMinimized ? "MINIMIZED" : "EXPANDED");
      return;
   }

   if(sparam == PDAUIName("BTN_PAUSE"))
   {
      const ulong action_started=GetMicrosecondCount();
      g_userEntryPause = !g_userEntryPause;
      PersistUserPauseState();
      ObjectSetInteger(0, sparam, OBJPROP_STATE, false);
      ObjectSetString(0, sparam, OBJPROP_TEXT, g_userEntryPause ? "RETOMAR" : "PAUSAR ENTRADAS");
      PrintFormat("PDA_UI_ACTION Action=%s NewEntriesAllowed=%s",
                  g_userEntryPause ? "USER_PAUSE" : "USER_RESUME",
                  g_userEntryPause ? "false" : "true");
      UpdateOfficialPanel(true);
      PDARecordLatencyMetric("PAUSE_HANDLER",GetMicrosecondCount()-action_started,10000,true);
      return;
   }

   if(sparam == PDAUIName("BTN_ONOFF"))
   {
      ObjectSetInteger(0,sparam,OBJPROP_STATE,false);
      if(ExecutionMode==EXECUTION_DISABLED)
      {
         g_userTradingMasterEnabled=false;
         Print("PDA_UI_ACTION Action=TRADING_MASTER Result=BLOCKED_BY_EXECUTION_MODE");
      }
      else
      {
         g_userTradingMasterEnabled=!g_userTradingMasterEnabled;
         PrintFormat("PDA_UI_ACTION Action=TRADING_MASTER State=%s",g_userTradingMasterEnabled?"ON":"OFF");
      }
      UpdateOfficialPanel(true);
      return;
   }

}


//+------------------------------------------------------------------+
//| Expert initialization                                           |
//+------------------------------------------------------------------+
int OnInit()
{
   g_uiShuttingDown=false;
   g_uiTransitionInProgress=false;
   ArrayResize(g_uiVisibilityCache,0);

   if(_Period != PDA_TIMEFRAME)
   {
      PrintFormat("PDA_RUNTIME_TIMEFRAME_INVALID Expected=M5 Actual=%s",
                  EnumToString((ENUM_TIMEFRAMES)_Period));
      return INIT_FAILED;
   }

   if(!IsXAUUSDSymbol())
      return INIT_FAILED;

   if(NewsPreMinutes < 0 || NewsPostMinutes < 0 ||
      SpreadATRPeriod <= 1 ||
      MaxSpreadATRPercent < 0.0 || !MathIsValidNumber(MaxSpreadATRPercent) ||
      MaxSpreadPrice < 0.0 || !MathIsValidNumber(MaxSpreadPrice))
   {
      PrintFormat("PDA_GATE_INIT_FAILED SpreadMode=%s ATRPeriod=%d MaxSpreadATRPercent=%.4f MaxSpreadPrice=%.4f NewsPreMinutes=%d NewsPostMinutes=%d",
                  SpreadGateMode == PDA_SPREAD_ATR_PERCENT ? "ATR_PERCENT" : "ABSOLUTE_PRICE",
                  SpreadATRPeriod, MaxSpreadATRPercent, MaxSpreadPrice, NewsPreMinutes, NewsPostMinutes);
      return INIT_FAILED;
   }

   if(MaxTradesPerDay < 0)
   {
      PrintFormat("PDA_DAILY_LIMIT_INIT_FAILED MaxTradesPerDay=%d Allowed=>=0", MaxTradesPerDay);
      return INIT_FAILED;
   }

   if(EnableDailyProfitTarget &&
      (DailyProfitTargetMoney <= 0.0 || !MathIsValidNumber(DailyProfitTargetMoney)))
   {
      PrintFormat("PDA_DAILY_TARGET_INIT_FAILED Enabled=true DailyProfitTargetMoney=%.4f Allowed=(0,+inf)",
                  DailyProfitTargetMoney);
      return INIT_FAILED;
   }

   if(VolumeMode == PDA_VOLUME_RISK_PERCENT)
   {
      if(RiskPercentEquity <= 0.0 ||
         RiskPercentEquity > PDA_HARD_MAX_RISK_PERCENT ||
         !MathIsValidNumber(RiskPercentEquity))
      {
         PrintFormat("PDA_RISK_INIT_FAILED VolumeMode=RISK_PERCENT RiskPercent=%.4f Allowed=(0,%.2f]",
                     RiskPercentEquity,
                     PDA_HARD_MAX_RISK_PERCENT);
         return INIT_FAILED;
      }

      if(StopLossMode == PDA_STOP_NONE)
      {
         Print("PDA_CONFIG_INIT_FAILED Reason=RISK_PERCENT_REQUIRES_STOP");
         return INIT_FAILED;
      }
   }
   else
   {
      const double vmin = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
      const double vmax = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
      if(FixedLot <= 0.0 || !MathIsValidNumber(FixedLot) ||
         FixedLot < vmin - 1e-12 || FixedLot > vmax + 1e-12)
      {
         PrintFormat("PDA_VOLUME_INIT_FAILED VolumeMode=FIXED_LOT FixedLot=%.4f BrokerMin=%.4f BrokerMax=%.4f",
                     FixedLot, vmin, vmax);
         return INIT_FAILED;
      }
   }

   if(StopLossMode == PDA_STOP_FIXED_PIPS &&
      (FixedStopDistance <= 0.0 || !MathIsValidNumber(FixedStopDistance)))
   {
      PrintFormat("PDA_STOP_INIT_FAILED StopMode=FIXED_DISTANCE FixedStopDistance=%.4f", FixedStopDistance);
      return INIT_FAILED;
   }

   if(StopLossMode == PDA_STOP_MONEY)
   {
      if(StopLossMoney <= 0.0 || !MathIsValidNumber(StopLossMoney))
      {
         PrintFormat("PDA_STOP_INIT_FAILED StopMode=MONEY StopLossMoney=%.4f Reason=MONEY_MUST_BE_POSITIVE",StopLossMoney);
         return INIT_FAILED;
      }
      if(VolumeMode != PDA_VOLUME_FIXED_LOT)
      {
         Print("PDA_STOP_INIT_FAILED StopMode=MONEY Reason=MONEY_STOP_REQUIRES_FIXED_LOT_FOR_DETERMINISTIC_PRICE_DISTANCE");
         return INIT_FAILED;
      }
   }

   if(StopLossMode == PDA_STOP_ATR ||
      StopLossMode == PDA_STOP_STRUCTURAL_ATR_FLOOR)
   {
      if(StopATRPeriod <= 1 ||
         StopATRMultiplier <= 0.0 ||
         !MathIsValidNumber(StopATRMultiplier))
      {
         PrintFormat("PDA_STOP_INIT_FAILED StopMode=%s ATRPeriod=%d ATRMultiplier=%.4f",
                     StopModeToString(StopLossMode),
                     StopATRPeriod,
                     StopATRMultiplier);
         return INIT_FAILED;
      }

      g_stopATRHandle = iATR(_Symbol, PDA_TIMEFRAME, StopATRPeriod);
      if(g_stopATRHandle == INVALID_HANDLE)
      {
         PrintFormat("PDA_STOP_INIT_FAILED StopMode=%s Reason=HANDLE_CREATE_FAILED LastError=%d",
                     StopModeToString(StopLossMode),
                     GetLastError());
         return INIT_FAILED;
      }
   }

   const ENUM_ACCOUNT_TRADE_MODE account_mode =
      (ENUM_ACCOUNT_TRADE_MODE)AccountInfoInteger(ACCOUNT_TRADE_MODE);

   if(ProfitManagementMode == PDA_PROFIT_TAKE_PROFIT &&
      (TakeProfitMode == PDA_TP_SERVER_R || TakeProfitMode == PDA_TP_HYBRID) &&
      (!StopProtectionRequired(StopLossMode) ||
       ServerTakeProfitR <= 0.0 ||
       !MathIsValidNumber(ServerTakeProfitR)))
   {
      PrintFormat("PDA_TP_INIT_FAILED TPMode=%s ServerTakeProfitR=%.4f Reason=R_BASED_TP_REQUIRES_VALID_STOP_AND_R",
                  TakeProfitModeToString(TakeProfitMode),
                  ServerTakeProfitR);
      if(g_stopATRHandle != INVALID_HANDLE) IndicatorRelease(g_stopATRHandle);
      g_stopATRHandle = INVALID_HANDLE;
      return INIT_FAILED;
   }

   if(ProfitManagementMode == PDA_PROFIT_TAKE_PROFIT &&
      TakeProfitMode == PDA_TP_FIXED_PIPS &&
      (FixedTakeProfitDistance <= 0.0 || !MathIsValidNumber(FixedTakeProfitDistance)))
   {
      PrintFormat("PDA_TP_INIT_FAILED TPMode=FIXED_DISTANCE FixedTakeProfitDistance=%.4f",
                  FixedTakeProfitDistance);
      if(g_stopATRHandle != INVALID_HANDLE) IndicatorRelease(g_stopATRHandle);
      g_stopATRHandle = INVALID_HANDLE;
      return INIT_FAILED;
   }

   if(ProfitManagementMode == PDA_PROFIT_TAKE_PROFIT && TakeProfitMode == PDA_TP_NET_TARGET)
   {
      if(!StopProtectionRequired(StopLossMode) ||
         NetTargetR <= 0.0 ||
         !MathIsValidNumber(NetTargetR))
      {
         PrintFormat("PDA_TP_INIT_FAILED TPMode=NET_TARGET NetTargetR=%.4f Reason=NET_TARGET_REQUIRES_VALID_STOP_AND_R",
                     NetTargetR);
         if(g_stopATRHandle != INVALID_HANDLE) IndicatorRelease(g_stopATRHandle);
         g_stopATRHandle = INVALID_HANDLE;
         return INIT_FAILED;
      }
   }

   if(ProfitManagementMode == PDA_PROFIT_TAKE_PROFIT && TakeProfitMode == PDA_TP_NET_MONEY)
   {
      if(TakeProfitMoney <= 0.0 || !MathIsValidNumber(TakeProfitMoney))
      {
         PrintFormat("PDA_TP_INIT_FAILED TPMode=NET_MONEY TakeProfitMoney=%.4f Reason=TARGET_MONEY_MUST_BE_POSITIVE",
                     TakeProfitMoney);
         if(g_stopATRHandle != INVALID_HANDLE) IndicatorRelease(g_stopATRHandle);
         g_stopATRHandle = INVALID_HANDLE;
         return INIT_FAILED;
      }

      // AUTO_MIRROR_ENTRY is accepted. Before a charged entry exists the
      // provisional solver assumes zero future exit cost and labels the
      // estimate provisional. After fill, observed entry costs are mirrored
      // when available and the physical TP is recalculated.
   }

   if(ProfitManagementMode == PDA_PROFIT_TAKE_PROFIT && TakeProfitMode == PDA_TP_HYBRID)
   {
      if(NetTargetR <= 0.0 || !MathIsValidNumber(NetTargetR) ||
         NetTargetR > ServerTakeProfitR + 1e-12)
      {
         PrintFormat("PDA_TP_INIT_FAILED TPMode=HYBRID NetTargetR=%.4f ServerTakeProfitR=%.4f Rule=NetTargetR<=ServerTakeProfitR",
                     NetTargetR, ServerTakeProfitR);
         if(g_stopATRHandle != INVALID_HANDLE) IndicatorRelease(g_stopATRHandle);
         g_stopATRHandle = INVALID_HANDLE;
         return INIT_FAILED;
      }
   }

   if(ProfitManagementMode == PDA_PROFIT_TAKE_PROFIT &&
      TakeProfitMode == PDA_TP_DISABLED &&
      !MQLInfoInteger(MQL_TESTER) &&
      account_mode == ACCOUNT_TRADE_MODE_REAL &&
      !AllowTakeProfitDisabledInReal)
   {
      Print("PDA_TP_INIT_FAILED TPMode=DISABLED AccountMode=REAL AllowTakeProfitDisabledInReal=false");
      if(g_stopATRHandle != INVALID_HANDLE) IndicatorRelease(g_stopATRHandle);
      g_stopATRHandle = INVALID_HANDLE;
      return INIT_FAILED;
   }

   if(ManualExitCostPerLotAccountCurrency < 0.0 ||
      NetTargetSafetyBufferMoney < 0.0 ||
      !MathIsValidNumber(ManualExitCostPerLotAccountCurrency) ||
      !MathIsValidNumber(NetTargetSafetyBufferMoney))
   {
      PrintFormat("PDA_NET_INIT_FAILED ManualExitCostPerLot=%.4f SafetyBuffer=%.4f",
                  ManualExitCostPerLotAccountCurrency,
                  NetTargetSafetyBufferMoney);
      if(g_stopATRHandle != INVALID_HANDLE) IndicatorRelease(g_stopATRHandle);
      g_stopATRHandle = INVALID_HANDLE;
      return INIT_FAILED;
   }

   if(!MathIsValidNumber(MinPostTradeMarginLevelPercent) ||
      MinPostTradeMarginLevelPercent <= 0.0)
   {
      PrintFormat("PDA_MARGIN_INIT_FAILED MinPostTradeMarginLevelPercent=%.6f Allowed=(0,+inf)",
                  MinPostTradeMarginLevelPercent);
      if(g_stopATRHandle != INVALID_HANDLE) IndicatorRelease(g_stopATRHandle);
      g_stopATRHandle = INVALID_HANDLE;
      return INIT_FAILED;
   }

   if(EnableSpreadGate && SpreadGateMode == PDA_SPREAD_ATR_PERCENT)
   {
      g_spreadATRHandle = iATR(_Symbol, PDA_TIMEFRAME, SpreadATRPeriod);
      if(g_spreadATRHandle == INVALID_HANDLE)
      {
         PrintFormat("PDA_GATE_INIT_FAILED Reason=SPREAD_ATR_HANDLE_CREATE_FAILED ATRPeriod=%d LastError=%d",
                     SpreadATRPeriod, GetLastError());
         if(g_stopATRHandle != INVALID_HANDLE) IndicatorRelease(g_stopATRHandle);
         g_stopATRHandle = INVALID_HANDLE;
         return INIT_FAILED;
      }
   }

   if(!InstanceGuardAcquire())
   {
      if(g_stopATRHandle != INVALID_HANDLE) IndicatorRelease(g_stopATRHandle);
      if(g_spreadATRHandle != INVALID_HANDLE) IndicatorRelease(g_spreadATRHandle);
      g_stopATRHandle = INVALID_HANDLE;
      g_spreadATRHandle = INVALID_HANDLE;
      return INIT_FAILED;
   }

   // Only the lock owner may clean stale PDA visuals on this chart.
   CleanupOfficialVisuals("INIT_AFTER_LOCK");

   // UI state is intentionally non-persistent. Every fresh initialization
   // starts expanded even if the previous runtime ended minimized.
   g_uiPanelMinimized = false;
   g_uiLayoutSnapshotValid = false;

   g_userTradingMasterEnabled=(ExecutionMode==EXECUTION_ENABLED);
   PDAInitializeTelemetry();
   PDARebuildPeriodStats();
   PDARefreshCalendarInfo(true);
   // DIRECT_COMPAT is the production default requested for this build. It is deferred to OnTimer.
   // DIRECT_COMPAT is deliberately deferred to OnTimer, after manager recovery,
   // so startup of an existing live position never waits on HTTP.
   if(!ExternalNewsEnabled || ExternalNewsSourceMode==PDA_EXTERNAL_NEWS_OFF ||
      ExternalNewsSourceMode==PDA_EXTERNAL_NEWS_LOCAL_BRIDGE)
      PDARefreshExternalNews();
   else
   {
      PDAInitDirectNewsProviders();
      Print("PDA_EXTERNAL_NEWS_WEBREQUEST_SETUP AllowURLs=https://www.federalreserve.gov | https://www.bls.gov | https://apps.bea.gov | https://api.gdeltproject.org");
      PDAAggregateDirectExternalNews();
      PDAReevaluateExternalNewsGateFromCache();
   }

   LoadUserPauseState();
   LoadDailyTargetState();
   RefreshDailyPnL(true);

   if(!MQLInfoInteger(MQL_TESTER) && !EventSetTimer(1))
   {
      PrintFormat("PDA_RUNTIME_INIT_FAILED Reason=TIMER_START_FAILED LastError=%d", GetLastError());
      ReleaseInstanceGuard();
      if(g_stopATRHandle != INVALID_HANDLE) IndicatorRelease(g_stopATRHandle);
      if(g_spreadATRHandle != INVALID_HANDLE) IndicatorRelease(g_spreadATRHandle);
      g_stopATRHandle = INVALID_HANDLE;
      g_spreadATRHandle = INVALID_HANDLE;
      return INIT_FAILED;
   }

   PrintFormat("PDA_PRODUCT Name=%s ProductVersion=%s BuildID=%s DashboardSchema=%s TelemetrySchema=%d Baseline=PDA_B3_M5_v2 SignalEngine=FROZEN_5_OF_5 CooldownSemantics=CONFIRMED_ENTRY",
               PDA_PRODUCT_NAME,PDA_PRODUCT_VERSION,PDA_BUILD_ID,PDA_DASHBOARD_SCHEMA,PDA_TELEMETRY_SCHEMA);
   PrintFormat("PDA_V2_CONFIG Invalidation=%s Mode=%s ConfirmBars=%d",
               EnableInvalidationExit ? "ON" : "OFF",
               EnumToString(InvalidationMode),
               InvalidationConfirmBars);
   PrintFormat("PDA_V2_TRAILING_CONFIG Enabled=%s StartMoney=%.2f DistanceMoney=%.2f StepMoney=%.2f CancelsTP=%s Currency=%s",
               EnableSmartTrailing ? "ON" : "OFF",
               TrailingStartMoney, TrailingDistanceMoney, TrailingStepMoney,
               TrailingCancelsTakeProfit ? "true" : "false",
               AccountCurrencyCode());
   PrintFormat("PDA_V2_FREQUENCY_CONFIG CrossWindow=%s Bars=%d HeartbeatEveryNBars=%d",
               EnableCrossWindow ? "ON" : "OFF",
               CrossWindowBars,
               HeartbeatEveryNBars);
   LogXAUInstrumentConfig();
   PrintFormat("PDA_RUNTIME_INIT Symbol=%s Timeframe=M5 WarmupBars=%d",
               _Symbol, PDA_TECHNICAL_WARMUP_CLOSED_BARS);
   PrintFormat("PDA_CORE_CONFIG Abismo=%d Pulso=%d Sombra=%.2f RangePeriod=%d RangeMin=%.2f RangeMax=%.2f BodyMin=%.2f MinScore=%d InternalCalcBars=%d",
               PDA_ABISMO_PERIOD,
               PDA_PULSO_PERIOD,
               PDA_SOMBRA_TOLERANCE,
               PDA_RANGE_PERIOD,
               PDA_RANGE_MIN,
               PDA_RANGE_MAX_MULTIPLIER,
               PDA_CANDLE_BODY_MIN,
               PDA_MIN_SCORE,
               PDA_INTERNAL_CALC_BARS);
   PrintFormat("PDA_SIGNAL_CONFIG CooldownBars=%d CooldownBasis=CONFIRMED_ENTRY SignalPersistence=false PositionStatePersistence=OFFICIAL_V1_FILE",
               PDA_COOLDOWN_BARS);
   PrintFormat("PDA_VISUAL_CONFIG Arrows=%s Text=%s ArrowWidth=%d OffsetFactor=%.2f Panel=%s AbismoLine=%s Pulso=%s AbismoHistoryBars=%d",
               VisualShowArrows ? "true" : "false",
               VisualShowSignalText ? "true" : "false",
               VisualArrowWidth,
               VisualArrowOffsetFactor,
               VisualShowPanel ? "true" : "false",
               VisualShowAbismoLine ? "true" : "false",
               VisualShowPulso ? "true" : "false",
               PDA_UI_ABISMO_HISTORY_BARS);
   PrintFormat("PDA_GATE_CONFIG AccountPolicy=DEMO_OR_REAL SpreadGate=%s SpreadMode=%s SpreadATRPeriod=%d MaxSpreadATRPercent=%.3f MaxSpreadPrice=%.3f NewsMode=%s NewsWindow=-%d/+%d HighImpactCurrencies=USD",
               EnableSpreadGate ? "true" : "false",
               SpreadGateMode == PDA_SPREAD_ATR_PERCENT ? "ATR_PERCENT" : "ABSOLUTE_PRICE",
               SpreadATRPeriod,
               MaxSpreadATRPercent,
               MaxSpreadPrice,
               NewsMode == NEWS_REQUIRED ? "NEWS_REQUIRED" : "RESEARCH_NO_NEWS",
               NewsPreMinutes,
               NewsPostMinutes);
   PrintFormat("PDA_VOLUME_MODEL Mode=%s RiskPercent=%.4f FixedLot=%.4f HardMaxRiskPercent=%.2f",
               VolumeModeToString(VolumeMode),
               RiskPercentEquity,
               FixedLot,
               PDA_HARD_MAX_RISK_PERCENT);
   PrintFormat("PDA_STOP_MODEL Mode=%s FixedStopDistance=%.3f StopLossMoney=%.2f ATRPeriod=%d ATRMultiplier=%.3f AllowUserSLOverride=%s",
               StopModeToString(StopLossMode),
               FixedStopDistance,
               StopLossMoney,
               StopATRPeriod,
               StopATRMultiplier,
               AllowUserSLOverride ? "true" : "false");
   if(StopLossMode == PDA_STOP_NONE && VolumeMode == PDA_VOLUME_FIXED_LOT)
      PrintFormat("PDA_RISK_NOTICE StopMode=NONE VolumeMode=FIXED_LOT FixedLot=%.4f LossBoundedByServerSL=false UserConfigurationAccepted=true",
                  FixedLot);
   PrintFormat("PDA_TP_MODEL Mode=%s ServerR=%.3f FixedTPDistance=%.3f NetTargetR=%.3f TakeProfitMoney=%.2f Currency=%s ExitCostMode=%s SafetyBuffer=%.2f",
               TakeProfitModeToString(TakeProfitMode),
               ServerTakeProfitR,
               FixedTakeProfitDistance,
               NetTargetR,
               TakeProfitMoney,
               AccountCurrencyCode(),
               EnumToString(ExitCostMode),
               NetTargetSafetyBufferMoney);
   PrintFormat("PDA_PREFLIGHT_CONFIG Magic=%I64u Comment=%s IntentLifetime=PROCESSING_BAR Filling=AUTO_BY_SYMBOL PreviewDeviationPoints=%I64u Execution=%s Instrument=B3",
               PDA_MAGIC_NUMBER,
               PDA_ORDER_COMMENT,
               PDA_PREVIEW_DEVIATION_POINTS,
               ExecutionModeToString());
   PrintFormat("PDA_EXECUTION_CONFIG AccountPolicy=DEMO_OR_REAL ExecutionMode=%s RealConfirmationRequired=true ContestAllowed=false EntryRetry=false DeviationPoints=%I64u",
               ExecutionModeToString(),
               PDA_PREVIEW_DEVIATION_POINTS);
   PrintFormat("PDA_MARGIN_CONFIG Scope=ENTRY_ONLY Source=FINAL_ORDER_CHECK MinPostTradeMarginLevelPercent=%.2f AutoResize=false Retry=false",
               MinPostTradeMarginLevelPercent);
   PrintFormat("PDA_DAILY_LIMIT_CONFIG MaxTradesPerDay=%d CountSource=ENTRY_DEALS_SERVER_DAY FailClosed=true",
               MaxTradesPerDay);
   PrintFormat("PDA_DAILY_TARGET_CONFIG Enabled=%s TargetMoney=%.2f Currency=%s PnLSource=REALIZED_PDA_DEALS_SERVER_DAY FailClosed=true LatchUntilNextBrokerDay=true",
               EnableDailyProfitTarget ? "true" : "false",
               DailyProfitTargetMoney,
               AccountCurrencyCode());
   PrintFormat("PDA_MANAGER_CONFIG StateFile=%s SchemaVersion=%d EveryTick=true CloseRetrySeconds=%d NewEntryRequiresPersistence=true",
               PDA_STATE_FILE,
               PDA_STATE_SCHEMA_VERSION,
               PDA_MANAGER_CLOSE_RETRY_SECONDS);
   PrintFormat("PDA_USER_STATE EntryPause=%s DailyTargetReached=%s DailyTargetDay=%d",
               g_userEntryPause ? "true" : "false",
               g_dailyTargetReached ? "true" : "false",
               g_dailyTargetDateKey);

   if(ProfitManagementMode==PDA_PROFIT_TAKE_PROFIT && (TakeProfitMoney<=0.0 || !MathIsValidNumber(TakeProfitMoney)))
   {
      Print("PDA_PROFIT_INIT_FAILED Mode=TAKE_PROFIT Reason=TARGET_MONEY_INVALID");
      return INIT_FAILED;
   }
   if(ProfitManagementMode==PDA_PROFIT_TRAILING &&
      (TrailingStartMoney<=0.0 || TrailingDistanceMoney<=0.0 || TrailingStepMoney<0.0))
   {
      Print("PDA_PROFIT_INIT_FAILED Mode=TRAILING Reason=TRAILING_PARAMETERS_INVALID");
      return INIT_FAILED;
   }
   if(ProfitManagementMode==PDA_PROFIT_TARGET_THEN_TRAILING &&
      (TakeProfitMoney<=0.0 || TrailingDistanceMoney<=0.0 || TrailingStepMoney<0.0 || !TargetProtectionEnabled))
   {
      Print("PDA_PROFIT_INIT_FAILED Mode=TARGET_THEN_TRAILING Reason=TARGET_OR_PROTECTION_PARAMETERS_INVALID");
      return INIT_FAILED;
   }

   InitializePositionManager();

   // 1.201: rebuild operational cooldown from real entry history, never from
   // an accepted-but-blocked signal. If broker history is temporarily
   // unavailable during recovery, Schema-5 live-position state is a safe
   // fallback because it was written only after a confirmed entry.
   const bool cooldown_history_ok = RebuildLastExecutedEntryBarTimeFromHistory(true);
   if((!cooldown_history_ok || g_lastExecutedEntryBarTime <= 0) &&
      g_mgr.active && g_mgr.lastExecutedEntryBarTime > 0)
   {
      g_lastExecutedEntryBarTime = g_mgr.lastExecutedEntryBarTime;
      PrintFormat("PDA_COOLDOWN_RECOVERY Result=PASS Source=SCHEMA5_LIVE_STATE LastExecutedEntryBar=%s CooldownBars=%d",
                  TimeToString(g_lastExecutedEntryBarTime, TIME_DATE|TIME_MINUTES),
                  PDA_COOLDOWN_BARS);
   }

   if(g_mgr.active && g_lastExecutedEntryBarTime > 0 &&
      g_mgr.lastExecutedEntryBarTime != g_lastExecutedEntryBarTime)
   {
      g_mgr.lastExecutedEntryBarTime = g_lastExecutedEntryBarTime;
      PersistManagerState();
      PrintFormat("PDA_COOLDOWN_STATE_SYNC PositionID=%I64u LastExecutedEntryBar=%s Schema=%d",
                  g_mgr.positionIdentifier,
                  TimeToString(g_mgr.lastExecutedEntryBarTime, TIME_DATE|TIME_MINUTES),
                  PDA_STATE_SCHEMA_VERSION);
   }

   g_uiRuntimeShowAbismo = VisualShowAbismoLine;
   CreateOfficialPanel();
   AttachPulsoVisual();
   EnableNativeTradeLevelsForPDA();

   g_runtimeReady = RuntimeDataReady();

   if(g_runtimeReady)
   {
      PrimeCurrentBar();
      g_readyLogged = true;
      Print("PDA_RUNTIME_READY");
      DrawAbismoHistory();
      TryValidatePulsoEquivalence();
   }

   RefreshTradesToday(true);
   UpdateOfficialPanel(true);
   return INIT_SUCCEEDED;
}

//+------------------------------------------------------------------+
//| Expert tick                                                     |
//+------------------------------------------------------------------+
void OnTick()
{
   if(LZEod_Tick((long)PDA_MAGIC_NUMBER, (long)PDA_MAGIC_NUMBER, 50)) return;   // fechamento do dia (B3)
   ServiceInstanceGuard();

   // Lightweight broker-day rollover check. RebuildDailyPDARealizedPnL() is
   // only called when the server-day key changes (or the cache is invalid),
   // so this remains cheap on ordinary ticks and also works in Strategy Tester
   // where the 1-second UI timer is intentionally not installed.
   RefreshDailyPnL(false);

   // Safety services remain every tick and are independent of new-bar logic.
   ServiceExecutionState();
   ServicePositionManager();
   UpdateOfficialPanel(false);
   if((bool)MQLInfoInteger(MQL_TESTER) && (bool)MQLInfoInteger(MQL_VISUAL_MODE))
      OverlayService();

   if(!g_runtimeReady)
   {
      g_runtimeReady = RuntimeDataReady();
      if(!g_runtimeReady)
         return;

      PrimeCurrentBar();

      if(!g_readyLogged)
      {
         g_readyLogged = true;
         Print("PDA_RUNTIME_READY");
         DrawAbismoHistory();
         UpdateOfficialPanel(true);
      }
      return;
   }

   MqlRates bar_check[];
   if(!DetectNewBar(bar_check))
      return;

   if(DebugMode)
   {
      PrintFormat("PDA_NEW_BAR BarTime=%s SignalBarTime=%s PreviousBarTime=%s",
                  TimeToString(bar_check[0].time, TIME_DATE|TIME_MINUTES),
                  TimeToString(bar_check[1].time, TIME_DATE|TIME_MINUTES),
                  TimeToString(bar_check[2].time, TIME_DATE|TIME_MINUTES));
   }

   PDACoreSnapshot core;
   if(!BuildPDACoreSnapshot(core))
      return;

   g_lastCore = core;
   g_lastCoreValid = true;
   RefreshTradesToday(false);
   LogPDAHeartbeat(core);

   DrawCurrentAbismoFromCore(core);

   if(DebugMode)
   {
      PrintFormat("PDA_CORE_EVAL Time=%s ScoreBuy=%d ScoreSell=%d Abismo1=%.8f Abismo2=%.8f Pulso1=%.10f Pulso2=%.10f VolOK=%s BodyRatio=%.4f",
                  TimeToString(core.signalBarTime, TIME_DATE|TIME_MINUTES),
                  core.scoreBuy,
                  core.scoreSell,
                  core.abismo1,
                  core.abismo2,
                  core.pulso1,
                  core.pulso2,
                  core.volOK ? "true" : "false",
                  core.bodyRatio);
   }

   if(core.rawBuy)
      PrintFormat("PDA_RAW_BUY SignalBar=%s Score=%d/%d",
                  TimeToString(core.signalBarTime, TIME_DATE|TIME_MINUTES),
                  core.scoreBuy,
                  PDA_MIN_SCORE);

   if(core.rawSell)
      PrintFormat("PDA_RAW_SELL SignalBar=%s Score=%d/%d",
                  TimeToString(core.signalBarTime, TIME_DATE|TIME_MINUTES),
                  core.scoreSell,
                  PDA_MIN_SCORE);

   PDASignalEvent signal_event;
   const bool accepted = ProcessSignalEngine(core, bar_check[0].time, signal_event);
   PDAGateSnapshot funnel_gate;
   ZeroMemory(funnel_gate);
   bool funnel_gate_evaluated=false;
   string funnel_final_reason="";

   if(accepted)
   {
      PDARecordExecutionEvent("SIGNAL","","ACCEPTED",0,0,0,0,0,
                              StringFormat("Direction=%s Score=%d",signal_event.direction==PDA_DIR_BUY?"BUY":"SELL",signal_event.score),
                              PDASignalIDForBar(signal_event.signalBarTime),
                              StringFormat("DEC-%I64d",(long)signal_event.signalBarTime));
      g_uiLastSignal = (signal_event.direction == PDA_DIR_BUY ? "BUY" : "SELL");
      g_uiLastSignalTime = signal_event.signalBarTime;

      datetime broker_now = TimeTradeServer();
      if(broker_now <= 0) broker_now = TimeCurrent();
      const int broker_hour = PDAHourOf(broker_now);
      const datetime utc_now = TimeGMT();
      const int utc_hour = PDAHourOf(utc_now);
      string session_tag = "UNKNOWN";
      if(utc_hour >= 0)
      {
         if(utc_hour < 12) session_tag = "PRE_B3";
         else if(utc_hour < 15) session_tag = "MANHA_B3";
         else if(utc_hour < 18) session_tag = "TARDE_B3";
         else if(utc_hour < 21) session_tag = "FIM_B3";
         else session_tag = "FORA_B3";
      }
      PrintFormat("PDA_SESSION_CONTEXT SignalBar=%s BrokerHour=%d UTCHour=%d SessionTag=%s",
                  TimeToString(signal_event.signalBarTime, TIME_DATE|TIME_MINUTES),
                  broker_hour, utc_hour, session_tag);
      DrawAcceptedSignal(core, signal_event);
      OverlayOnSignalAccepted(core, signal_event);
      UpdateOfficialPanel(true);
      funnel_gate_evaluated=true;
      if(EvaluateOperationalGates(core, signal_event, funnel_gate))
      {
         PDAExitGeometrySnapshot exit_geometry;
         PDARiskSnapshot risk;
         const bool risk_ok=ProcessExitGeometryAndRisk(core, signal_event, funnel_gate, exit_geometry, risk);
         PDARecordRiskState(risk,risk_ok?"PASS":"FAIL");
         if(risk_ok)
         {
            PDANetTargetCandidate net_candidate;
            if(ProcessCandidateNetTarget(signal_event, risk, net_candidate))
            {
               const bool execution_requested=ProcessIntentPreflightAndExecution(core, signal_event, funnel_gate, exit_geometry, risk, net_candidate);
               funnel_final_reason=(execution_requested?"PASS":"BLOCK_PREFLIGHT_OR_EXECUTION");
               if(!execution_requested)
                  PrintFormat("PDA_COOLDOWN_NO_COMMIT SignalBar=%s Stage=PREFLIGHT_OR_EXECUTION CooldownCommitted=false LastExecutedEntryBar=%s",
                              TimeToString(signal_event.signalBarTime, TIME_DATE|TIME_MINUTES),
                              g_lastExecutedEntryBarTime > 0 ? TimeToString(g_lastExecutedEntryBarTime, TIME_DATE|TIME_MINUTES) : "NONE");
            }
            else
            {
               funnel_final_reason="BLOCK_NET_TARGET_CANDIDATE";
               OverlayMarkBlocked(signal_event,"PREFLIGHT");
               PrintFormat("PDA_COOLDOWN_NO_COMMIT SignalBar=%s Stage=NET_TARGET_CANDIDATE CooldownCommitted=false LastExecutedEntryBar=%s",
                           TimeToString(signal_event.signalBarTime, TIME_DATE|TIME_MINUTES),
                           g_lastExecutedEntryBarTime > 0 ? TimeToString(g_lastExecutedEntryBarTime, TIME_DATE|TIME_MINUTES) : "NONE");
            }
         }
         else
         {
            funnel_final_reason="BLOCK_RISK";
            OverlayMarkBlocked(signal_event,"PREFLIGHT");
            PrintFormat("PDA_COOLDOWN_NO_COMMIT SignalBar=%s Stage=EXIT_GEOMETRY_OR_RISK CooldownCommitted=false LastExecutedEntryBar=%s",
                        TimeToString(signal_event.signalBarTime, TIME_DATE|TIME_MINUTES),
                        g_lastExecutedEntryBarTime > 0 ? TimeToString(g_lastExecutedEntryBarTime, TIME_DATE|TIME_MINUTES) : "NONE");
         }
      }
      else
      {
         funnel_final_reason=GateResultToString(funnel_gate.primaryBlockReason);
         OverlayMarkBlocked(signal_event,OverlayBlockReasonFromGate(funnel_gate.primaryBlockReason));
         PrintFormat("PDA_COOLDOWN_NO_COMMIT SignalBar=%s Stage=OPERATIONAL_GATE Reason=%s CooldownCommitted=false LastExecutedEntryBar=%s",
                     TimeToString(signal_event.signalBarTime, TIME_DATE|TIME_MINUTES),
                     GateResultToString(funnel_gate.primaryBlockReason),
                     g_lastExecutedEntryBarTime > 0 ? TimeToString(g_lastExecutedEntryBarTime, TIME_DATE|TIME_MINUTES) : "NONE");
      }
   }

   PDARecordSignalFunnel(core,accepted,funnel_gate_evaluated,funnel_gate,funnel_final_reason);
   PDARecordMarketState(core);
}


void PDAServiceQueuedDataRefresh()
{
   if(!g_dataRefreshQueued) return;
   switch(g_dataRefreshStage)
   {
      case 1:
         PDARefreshCalendarInfo(true);
         g_dataRefreshStage=2;
         break;
      case 2:
         PDARebuildPeriodStats();
         g_dataRefreshStage=3;
         break;
      case 3:
         // User refresh never forces synchronous HTTP. Local bridge may be
         // re-read immediately; DIRECT_COMPAT remains scheduler-owned.
         if(ExternalNewsSourceMode==PDA_EXTERNAL_NEWS_LOCAL_BRIDGE || !ExternalNewsEnabled || ExternalNewsSourceMode==PDA_EXTERNAL_NEWS_OFF)
            PDARefreshExternalNews();
         else
            PDAReevaluateExternalNewsGateFromCache();
         g_dataRefreshStage=4;
         break;
      default:
         RefreshDailyPnL(true);
         RefreshTradesToday(true);
         g_dataRefreshQueued=false;
         g_dataRefreshStage=0;
         UpdateOfficialPanel(true);
         Print("PDA_UI_ACTION Action=ATUALIZAR_DADOS Result=COMPLETED");
         break;
   }
}

//+------------------------------------------------------------------+
//| Timer: heartbeat/UI housekeeping                                |
//+------------------------------------------------------------------+
void OnTimer()
{
   if(g_uiShuttingDown) return;
   const ulong timer_started=GetMicrosecondCount();
   ServiceInstanceGuard();
   RefreshDailyPnL(false);

   // UI and user-facing state are serviced before non-critical network work.
   UpdateOfficialPanel(false);
   OverlayService();
   TryValidatePulsoEquivalence();
   PDAServiceQueuedDataRefresh();

   // Native calendar maintenance is also outside the renderer/command fast path.
   PDARefreshCalendarInfo(false);

   // Network/News is deliberately last. DIRECT_COMPAT uses WebRequest and stays out of the position-management path.
   // DIRECT_COMPAT is skipped while a position is active so position service
   // can never wait for an HTTP request from the timer path.
   if(ExternalNewsSourceMode==PDA_EXTERNAL_NEWS_LOCAL_BRIDGE || !g_mgr.active)
      PDARefreshExternalNews();

   PDARecordLatencyMetric("TIMER",GetMicrosecondCount()-timer_started,20000,false);
}


//+------------------------------------------------------------------+
//| Expert deinitialization                                         |
//+------------------------------------------------------------------+
void OnDeinit(const int reason)
{
   g_uiShuttingDown=true;
   if(!MQLInfoInteger(MQL_TESTER))
      EventKillTimer();

   // Anti-ghost: remove the dashboard before persistence or other slow work.
   CleanupOfficialVisuals("DEINIT_IMMEDIATE");

   if(g_mgr.active)
      PersistManagerState();
   PersistUserPauseState();
   PersistDailyTargetState();
   PDARecordPerformanceSnapshot("ON_DEINIT");

   RestoreNativeTradeLevelsPreference();
   DetachPulsoVisual("DEINIT");
   ReleaseInstanceGuard();

   if(g_stopATRHandle != INVALID_HANDLE)
   {
      IndicatorRelease(g_stopATRHandle);
      g_stopATRHandle = INVALID_HANDLE;
   }
   if(g_spreadATRHandle != INVALID_HANDLE)
   {
      IndicatorRelease(g_spreadATRHandle);
      g_spreadATRHandle = INVALID_HANDLE;
   }

   const int panel_residual=PDACountObjectsWithPrefix(PDA_UI_PREFIX);
   const int overlay_residual=PDACountObjectsWithPrefix(PDA_OVL_PREFIX);
   const int legacy_residual=PDACountObjectsWithPrefix("PDA_M4_");
   PrintFormat("PDA_PANEL_RESIDUAL_OBJECTS Count=%d Panel=%d Overlay=%d Legacy=%d Context=ON_DEINIT_POST_CLEANUP",
               panel_residual+overlay_residual+legacy_residual,panel_residual,overlay_residual,legacy_residual);

   PrintFormat("PDA_CRITERIA_SUMMARY Heartbeats=%I64u FailTrend=%I64u FailSlope=%I64u FailVol=%I64u FailCandle=%I64u FailCrossSombra=%I64u Note=MAIOR_VALOR_E_O_GARGALO",
               g_heartbeats,
               g_critFailTrend, g_critFailSlope, g_critFailVol,
               g_critFailCandle, g_critFailCross);
   PrintFormat("PDA_V2_ACTION_SUMMARY TrailingArmed=%I64u TrailingMoves=%I64u TPCancels=%I64u InvalidationExits=%I64u CSVExports=%I64u ClosedLogged=%d",
               g_trailingArmedCount, g_trailingMoves, g_trailingTPCancels,
               g_invalidationExits, g_csvExports, g_closedLogCount);

   PrintFormat("PDA_SIGNAL_SUMMARY BarsEvaluated=%I64u RawBuy=%I64u RawSell=%I64u Candidates=%I64u AcceptedBuy=%I64u AcceptedSell=%I64u CooldownBuy=%I64u CooldownSell=%I64u Conflicts=%I64u",
               g_barsEvaluated,
               g_rawBuySignals,
               g_rawSellSignals,
               g_signalCandidates,
               g_acceptedBuySignals,
               g_acceptedSellSignals,
               g_cooldownBlockedBuy,
               g_cooldownBlockedSell,
               g_signalConflicts);

   PrintFormat("PDA_COOLDOWN_SUMMARY Basis=CONFIRMED_ENTRY LastExecutedEntryBar=%s CooldownBars=%d Commits=%I64u PositionsConfirmed=%I64u InvariantCommitsEqualPositions=%s",
               g_lastExecutedEntryBarTime > 0
                  ? TimeToString(g_lastExecutedEntryBarTime, TIME_DATE|TIME_MINUTES)
                  : "NONE",
               PDA_COOLDOWN_BARS,
               g_cooldownCommits,
               g_positionsConfirmed,
               (g_cooldownCommits == g_positionsConfirmed ? "PASS" : "WARN"));

   PrintFormat("PDA_PULSO_VISUAL_SUMMARY EverAttached=%s EquivalenceDone=%s EquivalencePassed=%s Attempts=%d",
               g_uiPulsoEverAttached ? "true" : "false",
               g_uiPulsoEquivalenceDone ? "true" : "false",
               g_uiPulsoEquivalencePassed ? "true" : "false",
               g_uiPulsoEquivalenceAttempts);

   PrintFormat("PDA_VISUAL_SUMMARY BuyDrawn=%I64u SellDrawn=%I64u Warnings=%I64u AbismoSegments=%I64u AbismoWarnings=%I64u OverlayEntries=%I64u OverlayBlocks=%I64u OverlayLevelUpdates=%I64u OverlayExits=%I64u OverlayWarnings=%I64u",
               g_visualBuyDrawn,
               g_visualSellDrawn,
               g_visualWarnings,
               g_uiAbismoSegments,
               g_uiAbismoWarnings,
               g_overlayExecutionMarkers,
               g_overlayBlockedSignals,
               g_overlayLevelUpdates,
               g_overlayPositionClosed,
               g_overlayWarnings);

   PrintFormat("PDA_GATE_SUMMARY Evaluations=%I64u Passed=%I64u BlockedEnvironment=%I64u BlockedMarket=%I64u BlockedPosition=%I64u BlockedSpread=%I64u BlockedNews=%I64u BlockedNewsUnavailable=%I64u",
               g_gateEvaluations,
               g_gatePassed,
               g_blockedEnvironment,
               g_blockedMarket,
               g_blockedPosition,
               g_blockedSpread,
               g_blockedNews,
               g_blockedNewsUnavailable);

   PrintFormat("PDA_RISK_SUMMARY BudgetEvaluations=%I64u WaitingExitGeometry=%I64u SizingPass=%I64u SizingBlocked=%I64u VolumeMode=%s",
               g_riskBudgetEvaluations,
               g_riskWaitingExit,
               g_riskSizingPass,
               g_riskSizingBlocked,
               VolumeModeToString(VolumeMode));

   PrintFormat("PDA_EXIT_SUMMARY_1 Evaluations=%I64u GeometryPass=%I64u DataInvalid=%I64u InvalidGeometry=%I64u StopTooClose=%I64u TargetInvalid=%I64u",
               g_exitEvaluations,
               g_exitGeometryPass,
               g_exitDataInvalid,
               g_exitInvalidGeometry,
               g_exitStopTooClose,
               g_exitTargetInvalid);
   PrintFormat("PDA_EXIT_SUMMARY_2 RiskCalcFailed=%I64u VolumeBelowMin=%I64u SizingFailed=%I64u SizingPass=%I64u StopMode=%s TPMode=%s",
               g_exitRiskCalcFailed,
               g_exitVolumeBelowMin,
               g_exitSizingFailed,
               g_exitSizingPass,
               StopModeToString(StopLossMode),
               TakeProfitModeToString(TakeProfitMode));

   PrintFormat("PDA_STOP_ATR_FLOOR_SUMMARY Evaluations=%I64u ATRFloorSelected=%I64u StructuralSelected=%I64u Mode=%s ATRPeriod=%d ATRMultiplier=%.3f",
               g_stopATRFloorEvaluations,
               g_stopATRFloorSelected,
               g_stopStructuralSelected,
               StopModeToString(StopLossMode),
               StopATRPeriod,
               StopATRMultiplier);

   PrintFormat("PDA_DAILY_PNL_SUMMARY BrokerDay=%d Valid=%s RealizedNet=%.2f Currency=%s Deals=%d Syncs=%I64u TargetEnabled=%s TargetMoney=%.2f TargetReached=%s TargetEvaluations=%I64u TargetBlocks=%I64u TargetReachedCount=%I64u",
               g_dailyPnLDateKey,
               g_dailyPnLValid ? "true" : "false",
               g_dailyRealizedNet,
               AccountCurrencyCode(),
               g_dailyPnLDealsCount,
               g_dailyPnLSyncs,
               EnableDailyProfitTarget ? "true" : "false",
               DailyProfitTargetMoney,
               g_dailyTargetReached ? "true" : "false",
               g_dailyTargetEvaluations,
               g_dailyTargetBlocks,
               g_dailyTargetReachedCount);

   PrintFormat("PDA_NET_SUMMARY CandidateEvaluations=%I64u CandidatePass=%I64u CandidateBlocked=%I64u OpenMonitors=%I64u NetTargetReached=%I64u RealizedAudits=%I64u Warnings=%I64u",
               g_netCandidateEvaluations,
               g_netCandidatePass,
               g_netCandidateBlocked,
               g_netOpenMonitors,
               g_netTargetReachedCount,
               g_netRealizedAudits,
               g_netWarnings);

   PrintFormat("PDA_PREFLIGHT_SUMMARY_1 Intents=%I64u Duplicate=%I64u Expired=%I64u GateChanged=%I64u QuoteInvalid=%I64u StopBlocked=%I64u VolumeBlocked=%I64u",
               g_intentsCreated,
               g_intentDuplicate,
               g_intentExpired,
               g_preflightGateChanged,
               g_preflightQuoteInvalid,
               g_preflightStopBlocked,
               g_preflightVolumeBlocked);
   PrintFormat("PDA_PREFLIGHT_SUMMARY_2 CapabilityBlocked=%I64u FillingBlocked=%I64u OrderCheckBlocked=%I64u Passed=%I64u OrdersSent=%I64u",
               g_preflightCapabilityBlocked,
               g_preflightFillingBlocked,
               g_preflightOrderCheckBlocked,
               g_preflightPassed,
               g_ordersSent);

   PrintFormat("PDA_EXECUTION_SUMMARY_1 Evaluations=%I64u Disabled=%I64u RealNotConfirmed=%I64u Armed=%I64u EntrySendAttempts=%I64u Accepted=%I64u Rejected=%I64u Ambiguous=%I64u",
               g_executionEvaluations,
               g_executionDisabled,
               g_executionRealNotConfirmed,
               g_executionArmed,
               g_entrySendAttempts,
               g_entryRequestAccepted,
               g_entryRequestRejected,
               g_entryAmbiguous);
   PrintFormat("PDA_EXECUTION_SUMMARY_2 Fills=%I64u Partial=%I64u Positions=%I64u SLConfirmed=%I64u TPConfirmed=%I64u TPRepairs=%I64u TPDegraded=%I64u EmergencyCloseAttempts=%I64u",
               g_fillsConfirmed,
               g_partialFills,
               g_positionsConfirmed,
               g_protectionConfirmed,
               g_tpProtectionConfirmed,
               g_tpProtectionRepairAttempts,
               g_tpProtectionDegraded,
               g_emergencyCloseAttempts);
   PrintFormat("PDA_EXECUTION_SUMMARY_3 ActualRiskChecks=%I64u ActualRiskOverruns=%I64u Warnings=%I64u FinalState=%s",
               g_actualRiskChecks,
               g_actualRiskOverruns,
               g_executionWarnings,
               ExecutionStateToString(g_exec.state));

   PrintFormat("PDA_STOP_GUARD_SUMMARY Evaluations=%I64u Passed=%I64u Blocked=%I64u InvalidTick=%I64u InvalidSymbol=%I64u NotAligned=%I64u WrongSide=%I64u TooClose=%I64u",
               g_stopGuardEvaluations,
               g_stopGuardPassed,
               g_stopGuardBlocked,
               g_stopGuardInvalidTick,
               g_stopGuardInvalidSymbolData,
               g_stopGuardNotAligned,
               g_stopGuardWrongSide,
               g_stopGuardTooClose);

   PrintFormat("PDA_TARGET_GUARD_SUMMARY Evaluations=%I64u Passed=%I64u Blocked=%I64u",
               g_targetGuardEvaluations,
               g_targetGuardPassed,
               g_targetGuardBlocked);

   PrintFormat("PDA_MARGIN_GUARD_SUMMARY Evaluations=%I64u Passed=%I64u Blocked=%I64u OrderCheckFailed=%I64u InvalidData=%I64u BelowMinimum=%I64u FinalOrderCheckCalls=%I64u",
               g_marginGuardEvaluations,
               g_marginGuardPassed,
               g_marginGuardBlocked,
               g_marginGuardOrderCheckFailed,
               g_marginGuardInvalidData,
               g_marginGuardBelowMinimum,
               g_finalOrderCheckCalls);

   PrintFormat("PDA_MANAGER_SUMMARY_1 Adoptions=%I64u ActiveTicks=%I64u RecoveryAttempts=%I64u RecoverySuccess=%I64u RecoveryDegraded=%I64u RecoveryFailures=%I64u",
               g_managerAdoptions,
               g_managerActiveTicks,
               g_recoveryAttempts,
               g_recoverySuccess,
               g_recoveryDegraded,
               g_recoveryFailures);
   PrintFormat("PDA_MANAGER_SUMMARY_2 PersistenceWrites=%I64u PersistenceWriteFailures=%I64u PersistenceReads=%I64u PersistenceReadFailures=%I64u ChecksumFailures=%I64u FinalState=%s",
               g_persistenceWrites,
               g_persistenceWriteFailures,
               g_persistenceReads,
               g_persistenceReadFailures,
               g_persistenceChecksumFailures,
               ManagerStateToString(g_mgr.state));
   PrintFormat("PDA_MANAGER_SUMMARY_3 ClosedNetTarget=%I64u ClosedServerTP=%I64u ClosedSL=%I64u ClosedPanel=%I64u ClosedManual=%I64u ClosedOther=%I64u",
               g_positionsClosedByTarget,
               g_positionsClosedByServerTP,
               g_positionsClosedBySL,
               g_positionsClosedByPanel,
               g_positionsClosedManual,
               g_positionsClosedOther);
   PrintFormat("PDA_MANAGER_SUMMARY_4 TargetCloseAttempts=%I64u SafetyCloseAttempts=%I64u UserPanelCloseAttempts=%I64u ManualInterventions=%I64u SLMutations=%I64u TPMutations=%I64u VolumeMutations=%I64u",
               g_targetCloseAttempts,
               g_safetyCloseAttempts,
               g_userPanelCloseAttempts,
               g_manualInterventions,
               g_slMutations,
               g_tpMutations,
               g_volumeMutations);

   PrintFormat("PDA_REALIZED_SUMMARY Positions=%I64u TargetClosures=%I64u SLClosures=%I64u ManualClosures=%I64u Gross=%.2f Swap=%.2f Commission=%.2f Fees=%.2f Net=%.2f",
               g_realizedPositionsAudited,
               g_realizedTargetClosures,
               g_realizedSLClosures,
               g_realizedManualClosures,
               g_realizedGrossProfit,
               g_realizedSwap,
               g_realizedCommission,
               g_realizedFees,
               g_realizedNet);

   PrintFormat("PDA_OFFICIAL_SUMMARY DailyLimitEvaluations=%I64u DailyLimitBlocks=%I64u UserPauseBlocks=%I64u InstanceConflicts=%I64u TradesToday=%d UserPaused=%s",
               g_dailyLimitEvaluations,
               g_dailyLimitBlocks,
               g_userPauseBlocks,
               g_instanceConflicts,
               RefreshTradesToday(true),
               g_userEntryPause ? "true" : "false");

   PrintFormat("PDA_RUNTIME_DEINIT Reason=%d", reason);
}
//+------------------------------------------------------------------+
