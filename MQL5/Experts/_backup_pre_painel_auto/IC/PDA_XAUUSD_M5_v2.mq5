//+------------------------------------------------------------------+
//| PDA_XAUUSD_M5_v2.mq5                                           |
//| PDA XAUUSD M5 - Official v2                                    |
//| v2: painel no padrao Price Action V2 (cores PDA), auditoria de  |
//|     MAE/MFE e qualidade estatistica, saidas por invalidacao /   |
//|     catastrofica / temporal (todas OFF por padrao) e janela de  |
//|     cruzamento do Pulso (OFF por padrao) e trailing inteligente |
//|     em dinheiro que anula o take (OFF por padrao).              |
//| Strategy baseline preserved; operational architecture validated |
//| Operational evolution: user-owned SL, money TP, organized inputs, MAE/MFE      |
//| Official identity: © 2026 Luiz Zanon                            |
//+------------------------------------------------------------------+
#property strict
#property version   "2.000"
#property copyright "© 2026 Luiz Zanon"
#property description "PDA XAUUSD M5 - Official v1. Rebased from PDA FX EURUSD M5 v1.028 with XAUUSD instrument adaptation and preserved PDA core/UI/manager."

#include <Canvas\Canvas.mqh>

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
   PDA_STOP_STRUCTURAL_ATR_FLOOR = 4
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

//--------------------------- Organized inputs ----------------------
input group "01 | SOMENTE TESTE / TEST ONLY"
input bool DebugMode = false;

input group "02 | EXECUÇÃO / EXECUTION"
input PDA_EXECUTION_MODE ExecutionMode = EXECUTION_DISABLED;
input string RealExecutionConfirmation = "";
input PDA_ACCOUNT_POLICY AccountPolicy = PDA_ACCOUNT_DEMO_OR_REAL;

input group "03 | SEGURANÇA E LIMITES / SAFETY & LIMITS"
input double MinPostTradeMarginLevelPercent = 500.0;
input int    MaxTradesPerDay = 6;
input bool   EnableDailyProfitTarget = false;
input double DailyProfitTargetMoney  = 25.00;

input group "04 | FILTROS DE MERCADO / MARKET FILTERS"
input bool                 EnableSpreadGate = true;
input PDA_SPREAD_GATE_MODE SpreadGateMode = PDA_SPREAD_ATR_PERCENT;
input int                  SpreadATRPeriod = 14;
input double               MaxSpreadATRPercent = 8.0;
input double               MaxSpreadPrice = 1.00;
input PDA_NEWS_MODE        NewsMode = NEWS_REQUIRED;
input int                  NewsPreMinutes = 30;
input int                  NewsPostMinutes = 30;

input group "05 | VOLUME E RISCO / VOLUME & RISK"
input PDA_VOLUME_MODE VolumeMode = PDA_VOLUME_FIXED_LOT;
input double          RiskPercentEquity = 0.25;
input double          FixedLot = 0.01;
const double          PDA_HARD_MAX_RISK_PERCENT = 0.50;

input group "06 | STOP LOSS / STOP LOSS"
input PDA_STOP_MODE StopLossMode = PDA_STOP_NONE;
input double        FixedStopDistance = 8.0; // XAUUSD price units; e.g. 8.00 means $8.00 in price
input int           StopATRPeriod = 14;
input double        StopATRMultiplier = 1.50;
input bool          AllowUserSLOverride = true;
const double        PDA_STOP_BUFFER_POINTS = 0.0;

input group "07 | TAKE PROFIT / TAKE PROFIT"
input PDA_TAKE_PROFIT_MODE TakeProfitMode = PDA_TP_NET_MONEY;
input double ServerTakeProfitR = 1.00;
input double FixedTakeProfitDistance = 8.0; // XAUUSD price units
input double NetTargetR = 1.00;
input double TakeProfitMoney = 5.00; // account currency, frozen per new position
input bool   AllowTakeProfitDisabledInReal = false;

input group "08 | CUSTOS DA SAÍDA / EXIT COSTS"
input PDA_EXIT_COST_MODE ExitCostMode = EXIT_COST_AUTO_MIRROR_ENTRY;
input double ManualExitCostPerLotAccountCurrency = 0.0;
input double NetTargetSafetyBufferMoney = 0.0;

input group "09 | VISUAL / VISUAL"
input bool   VisualShowArrows          = true;
input bool   VisualShowSignalText      = false;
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

enum PDA_TIME_STOP_ACTION
{
   PDA_TIMESTOP_CLOSE_ALWAYS   = 0,  // fecha no vencimento, com lucro ou perda
   PDA_TIMESTOP_CLOSE_IF_LOSS  = 1   // fecha so se estiver perdendo
};

input group "10 | SAIDAS V2 / EXIT V2"
input bool                  EnableInvalidationExit   = false;
input PDA_INVALIDATION_MODE InvalidationMode         = PDA_INVALID_BOTH;
input int                   InvalidationConfirmBars  = 2;
input bool                  EnableCatastrophicStop   = false;
input double                CatastrophicStopMultiple = 7.0;  // x alvo liquido
input bool                  EnableTimeStop           = false;
input double                TimeStopHours            = 8.0;
input PDA_TIME_STOP_ACTION  TimeStopAction           = PDA_TIMESTOP_CLOSE_IF_LOSS;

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
input double TrailingStartMoney         = 6.00;   // lucro liquido que arma o trailing
input double TrailingDistanceMoney      = 3.00;   // distancia mantida do preco atual
input double TrailingStepMoney          = 1.00;   // ganho minimo para mover o stop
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

const string PDA_UI_PREFIX = "PDA_XAU_V1_";
const int    PDA_PANEL_W      = 440;   // mais largo: cabe mais valor por linha
const int    PDA_PANEL_H_FULL = 604;   // e mais baixo: nao invade a barra inferior
const int    PDA_PANEL_H_MIN  = 96;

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
const long   PDA_UI_Z_CANVAS            = 0;
const long   PDA_UI_Z_LABEL             = 20;
const long   PDA_UI_Z_BUTTON            = 100;
const int    PDA_UI_PULSO_HEIGHT_MIN    = 88;
const int    PDA_UI_PULSO_HEIGHT_MAX    = 140;
const string PDA_UI_PULSO_INDICATOR     = "PDA_Internal\\PDA_Internal_Pulso_XAU";
const string PDA_UI_PULSO_SHORTNAME     = "PDA Pulso XAU | Official v1";

//--------------------------- Identity / execution -------------------
const ulong  PDA_MAGIC_NUMBER = 26082505;
const string PDA_ORDER_COMMENT = "PDA_XAUUSD_M5";
const ulong  PDA_PREVIEW_DEVIATION_POINTS = 0;
const string PDA_REAL_EXECUTION_TOKEN = "PDA_XAU_REAL_26082505";
const int    PDA_EMERGENCY_RETRY_SECONDS = 1;

//--------------------------- Instance guard -------------------------
const int PDA_INSTANCE_HEARTBEAT_SECONDS = 5;
const int PDA_INSTANCE_LEASE_SECONDS = 30;

//--------------------------- State / manager ------------------------
const string PDA_STATE_FILE = "PDA_XAUUSD_M5_V1_STATE.dat";
const string PDA_STATE_TMP_FILE = "PDA_XAUUSD_M5_V1_STATE.tmp";
const string PDA_STATE_PROBE_FILE = "PDA_XAUUSD_M5_V1_STATE.probe";
const string PDA_STATE_HEADER = "PDA_XAU_V1_STATE";
const string PDA_STATE_END_MARKER = "PDA_XAU_V1_END";
const int    PDA_STATE_SCHEMA_VERSION = 5;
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
ulong g_catastrophicExits   = 0;
ulong g_timeStopExits       = 0;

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
bool IsXAUUSDSymbol()
{
   ResetLastError();
   const string base_currency   = SymbolInfoString(_Symbol, SYMBOL_CURRENCY_BASE);
   const string profit_currency = SymbolInfoString(_Symbol, SYMBOL_CURRENCY_PROFIT);

   const bool name_match = (StringFind(_Symbol, "XAUUSD") >= 0 || StringFind(_Symbol, "xauusd") >= 0);
   const bool metadata_match = (base_currency == "XAU" && profit_currency == "USD");

   if(name_match || metadata_match)
      return true;

   PrintFormat("PDA_RUNTIME_SYMBOL_INVALID Symbol=%s Base=%s Profit=%s Error=%d Required=XAUUSD_OR_SUFFIX",
               _Symbol, base_currency, profit_currency, GetLastError());
   return false;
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
                            event_in.direction == PDA_DIR_BUY ? "PDA BUY" : "PDA SELL");
            ObjectSetInteger(0, text_name, OBJPROP_COLOR, clr);
            ObjectSetInteger(0, text_name, OBJPROP_FONTSIZE, VisualTextSize);
            ObjectSetInteger(0, text_name, OBJPROP_SELECTABLE, false);
            ObjectSetInteger(0, text_name, OBJPROP_HIDDEN, true);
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
   PDA_GATE_RESULT_BLOCK_NEWS_DATA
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

ulong g_gateEvaluations           = 0;
ulong g_gatePassed                = 0;
ulong g_blockedEnvironment        = 0;
ulong g_blockedMarket             = 0;
ulong g_blockedPosition           = 0;
ulong g_blockedSpread             = 0;
ulong g_blockedNews               = 0;
ulong g_blockedNewsUnavailable    = 0;

string GateResultToString(const PDA_GATE_RESULT result)
{
   switch(result)
   {
      case PDA_GATE_RESULT_PASS:              return "PASS";
      case PDA_GATE_RESULT_BLOCK_ENVIRONMENT: return "BLOCK_ENVIRONMENT";
      case PDA_GATE_RESULT_BLOCK_MARKET:      return "BLOCK_MARKET";
      case PDA_GATE_RESULT_BLOCK_POSITION:    return "BLOCK_POSITION";
      case PDA_GATE_RESULT_BLOCK_SPREAD:      return "BLOCK_SPREAD";
      case PDA_GATE_RESULT_BLOCK_NEWS:        return "BLOCK_NEWS";
      case PDA_GATE_RESULT_BLOCK_NEWS_DATA:   return "BLOCK_NEWS_DATA_UNAVAILABLE";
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
      case PDA_STOP_NONE:   return "NONE";
      case PDA_STOP_STRUCTURAL_ATR_FLOOR: return "STRUCTURAL_ATR_FLOOR";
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
   return StringFormat("PDA_XAU_L_%u", PDAHash32(InstanceIdentitySeed()));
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
   return StringFormat("PDA_XAU_P_%u", PDAHash32(InstanceIdentitySeed()));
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
   return StringFormat("PDA_XAU_DD_%u", PDAHash32(InstanceIdentitySeed()));
}

string DailyTargetLatchGlobalName()
{
   return StringFormat("PDA_XAU_DL_%u", PDAHash32(InstanceIdentitySeed()));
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

   gate.operationalEligible = env_ok && market_ok && position_ok && spread_ok && news_ok;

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
   net.grossFloatingProfit = PositionGetDouble(POSITION_PROFIT);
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

   gate.operationalEligible = env_ok && market_ok && position_ok && spread_ok && news_ok;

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

   if(TakeProfitUsesPhysical(TakeProfitMode) &&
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
                         int &matches)
{
   position_ticket = 0;
   position_identifier = 0;
   position_type = POSITION_TYPE_BUY;
   volume = 0.0;
   open_price = 0.0;
   server_sl = 0.0;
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
      }
   }

   return (matches == 1 && position_ticket > 0 && position_identifier > 0);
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
   if(TakeProfitUsesPhysical(g_exec.takeProfitMode))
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
                                "PDA_XAU_SLTP_REPAIR",
                                "M10_EXECUTION",
                                repair_retcode))
      return true;

   g_exec.emergencyPending = true;
   g_exec.state = EXEC_EMERGENCY;
   return false;
}

bool EnsureExecutionTPProtection()
{
   if(!g_exec.active || !TakeProfitUsesPhysical(g_exec.takeProfitMode))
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
                                                      "PDA_XAU_TP_REPAIR",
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
   request.comment = "PDA_XAU_EMERGENCY";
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
   int matches = 0;

   const bool position_found = FindPDAOpenPosition(position_ticket,
                                                   position_identifier,
                                                   position_type,
                                                   volume,
                                                   open_price,
                                                   server_sl,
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
   g_exec.actualTP = 0.0;
   if(PositionSelectByTicket(position_ticket))
      g_exec.actualTP = PositionGetDouble(POSITION_TP);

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

   if(TakeProfitUsesPhysical(g_exec.takeProfitMode))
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
   MGR_PERSISTENCE_ERROR
};

enum PDA_MANAGER_CLOSE_PURPOSE
{
   MGR_CLOSE_NONE = 0,
   MGR_CLOSE_NET_TARGET,
   MGR_CLOSE_SAFETY,
   MGR_CLOSE_USER_PANEL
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
   }
   return "MGR_UNKNOWN";
}

string CloseClassificationToString(const PDA_CLOSE_CLASSIFICATION c)
{
   switch(c)
   {
      case PDA_CLOSE_NET_TARGET:     return "NET_TARGET";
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
      case MGR_CLOSE_USER_PANEL:  return "USER_PANEL";
      default:                    return "NONE";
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
      }
   }

   const ulong checksum_stored = (ok ? (ulong)FileReadLong(h) : 0);
   ok = ok && ReadStateString(h, end_marker);
   FileClose(h);

   const bool supported_schema = (schema == 2 || schema == 3 || schema == 4 || schema == PDA_STATE_SCHEMA_VERSION);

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
         PrintFormat("PDA_STATE_SCHEMA_MISMATCH Found=%d Expected=%d LegacyAccepted=2,3,4 Action=DO_NOT_INTERPRET_UNSUPPORTED_PAYLOAD",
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
      ((int)m.closePurpose >= 0 && (int)m.closePurpose <= 3) &&
      ((int)m.slSource >= 0 && (int)m.slSource <= 2);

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

   if(schema == 2 || schema == 3 || schema == 4)
      PrintFormat("PDA_STATE_SCHEMA_MIGRATION Result=PASS From=%d To=%d PositionID=%I64u Action=WRITE_SCHEMA5_ON_NEXT_PERSIST CooldownTimestampSource=HISTORY_REBUILD",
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

void ResetV2ExitState();
void LogPDAHeartbeat(const PDACoreSnapshot &core);
void RecordClosedTrade(const double realized_net, const string close_reason);
bool ExportClosedTradesCSV();
void ClearPanelCache();
void ProcessSmartTrailing(const PDANetProfitSnapshot &net);
bool EvaluateV2Exits(const PDANetProfitSnapshot &net);
bool V2InvalidationTriggered(string &detail);

bool BuildManagedNetProfitSnapshot(PDANetProfitSnapshot &net)
{
   ZeroMemory(net);
   if(!g_mgr.active || g_mgr.positionIdentifier == 0 ||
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
   net.grossFloatingProfit = PositionGetDouble(POSITION_PROFIT);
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
   net.distanceToNetTarget = trigger_threshold - net.projectedNetProfit;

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
   net.netTargetReached = (net.netTargetTriggerReady &&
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
                      ? "PDA_XAU_NET_TARGET"
                      : (g_mgr.closePurpose == MGR_CLOSE_USER_PANEL
                         ? "PDA_XAU_USER_CLOSE"
                         : "PDA_XAU_SAFETY_EXIT"));
   return true;
}

void ReconcileManagerClosure();

bool AttemptManagerControlledClose(const string reason)
{
   if(!g_mgr.active ||
      (g_mgr.closePurpose != MGR_CLOSE_NET_TARGET &&
       g_mgr.closePurpose != MGR_CLOSE_SAFETY &&
       g_mgr.closePurpose != MGR_CLOSE_USER_PANEL))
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

   if(last_reason == DEAL_REASON_SL)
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
           g_mgr.targetCloseLatched &&
           g_mgr.closePurpose == MGR_CLOSE_NET_TARGET)
      classification = PDA_CLOSE_NET_TARGET;
   else
      classification = PDA_CLOSE_OTHER;

   return true;
}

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

   PrintFormat("PDA_EXCURSION_AUDIT PositionID=%I64u MAEPips=%.3f MFEPips=%.3f MAEMoney=%.2f MFEMoney=%.2f Currency=%s SLSource=%s ManagedSL=%.8f",
               g_mgr.positionIdentifier,
               g_mgr.maxAdversePips,
               g_mgr.maxFavorablePips,
               g_mgr.maxAdverseMoney,
               g_mgr.maxFavorableMoney,
               AccountCurrencyCode(),
               SLSourceToString(g_mgr.slSource),
               g_mgr.managedSL);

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
   const bool target_needed = (TakeProfitUsesNet(g_exec.takeProfitMode) || g_exec.tpDegraded);
   const bool target_ok = (!target_needed || g_exec.frozenNetTargetMoney > 0.0);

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
   g_mgr.frozenServerTP = g_exec.expectedServerTP;
   g_mgr.initialFillPrice = g_exec.actualFillPrice;
   g_mgr.initialVolume = g_exec.actualVolume;
   g_mgr.expectedCurrentVolume = g_exec.actualVolume;
   g_mgr.fixedLotUsed = (g_exec.volumeMode == PDA_VOLUME_FIXED_LOT ? g_exec.actualVolume : 0.0);
   g_mgr.actualInitialRiskMoney = g_exec.actualRiskMoney;
   g_mgr.frozenNetTargetMoney = g_exec.frozenNetTargetMoney;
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

   const bool persisted = PersistManagerState();
   if(!persisted)
      PrintFormat("PDA_PERSISTENCE_DEGRADED PositionID=%I64u Reason=ADOPTION_WRITE_FAILED Management=CONTINUE NewEntries=BLOCKED",
                  g_mgr.positionIdentifier);

   g_mgr.state = (g_mgr.tpDegraded ? MGR_TP_DEGRADED : MGR_ACTIVE);
   if(g_managerPersistenceHealthy)
      PersistManagerState();

   g_managerAdoptions++;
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
   if(TakeProfitUsesPhysical(g_mgr.frozenTakeProfitMode) &&
      g_mgr.frozenServerTP > 0.0 &&
      !g_mgr.tpDegraded)
      tp_to_keep = g_mgr.frozenServerTP;
   else if(PositionSelectByTicket(ticket))
      tp_to_keep = PositionGetDouble(POSITION_TP);

   const bool repaired = SendProtectionSLTPRequest(ticket,
                                                   g_mgr.structuralSL,
                                                   tp_to_keep,
                                                   "PDA_XAU_SL_REPAIR",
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

   if(TakeProfitUsesPhysical(g_mgr.frozenTakeProfitMode))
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
   const string file_name = StringFormat("PDA_XAU_TRADES_%04d%02d%02d_%02d%02d%02d.csv",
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

// "Limpar cache": forca ressincronizacao do que o painel exibe em cache
// (P&L do dia, contagem de trades, geometria) e redesenha do zero. Nao
// toca em posicao, ordem ou estado do manager.
void ClearPanelCache()
{
   RefreshDailyPnL(true);
   RefreshTradesToday(true);

   g_uiLastRefreshMs = 0;
   g_uiLayoutSnapshotValid = false;
   g_uiNarrowWarningLogged = false;
   g_lastDataState = "";

   ObjectsDeleteAll(0, PDA_UI_PREFIX + "P_");
   ObjectsDeleteAll(0, PDA_UI_PREFIX + "BTN_");
   g_uiPanelCreated = false;

   CreateOfficialPanel();
   UpdateOfficialPanel(true);
   ChartRedraw(0);

   PrintFormat("PDA_UI_ACTION Action=CLEAR_CACHE DailyNet=%.2f TradesToday=%d Result=PASS",
               g_dailyRealizedNet, g_cachedTradesToday);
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
   if(!EnableSmartTrailing || !g_mgr.active || g_mgr.targetCloseLatched)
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
      TakeProfitUsesPhysical(g_mgr.frozenTakeProfitMode) &&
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
                                 "PDA_XAU_TRAILING", "M12_TRAILING", retcode))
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
//| SAIDAS v2                                                         |
//|                                                                   |
//| Tres mecanismos independentes, todos desligados por padrao:       |
//|                                                                   |
//| 1. INVALIDACAO - fecha quando a TESE morre (Abismo vira contra    |
//|    e/ou preco fecha do outro lado por N barras), nao quando o     |
//|    preco anda X pontos. E' stop de tese, nao de distancia.        |
//| 2. CATASTROFICO - para-raios em multiplo do alvo liquido. Nao     |
//|    deve ser tocado em operacao normal; existe para limitar a      |
//|    cauda de gap e noticia.                                        |
//| 3. TEMPORAL - libera o slot ocupado por posicao zumbi. Sem ele,   |
//|    uma posicao presa bloqueia todos os sinais seguintes           |
//|    (BLOCK_POSITION).                                              |
//|                                                                   |
//| Todos encerram via MGR_CLOSE_SAFETY, que ja tem toda a maquina    |
//| de retry, reconciliacao e auditoria testada. O motivo especifico  |
//| vai para o log e para o painel.                                   |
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
      g_mgr.state == MGR_SAFETY_EXIT)
      return false;

   string reason = "";
   string detail = "";

   // 1) catastrofico - checado primeiro: e' o unico limite duro.
   if(reason == "" && EnableCatastrophicStop &&
      CatastrophicStopMultiple > 0.0 && g_mgr.frozenNetTargetMoney > 0.0)
   {
      const double limit = g_mgr.frozenNetTargetMoney * CatastrophicStopMultiple;
      if(net.projectedNetProfit <= -limit)
      {
         reason = "CATASTROPHIC_STOP";
         detail = StringFormat("ProjectedNet=%.2f Limit=-%.2f Multiple=%.2f",
                               net.projectedNetProfit, limit, CatastrophicStopMultiple);
         g_catastrophicExits++;
      }
   }

   // 2) invalidacao da tese
   if(reason == "")
   {
      string inv_detail = "";
      if(V2InvalidationTriggered(inv_detail))
      {
         reason = "THESIS_INVALIDATION";
         detail = inv_detail;
         g_invalidationExits++;
      }
   }

   // 3) temporal
   if(reason == "" && EnableTimeStop && TimeStopHours > 0.0 &&
      net.positionAgeHours >= TimeStopHours)
   {
      const bool losing = (net.projectedNetProfit < 0.0);
      if(TimeStopAction == PDA_TIMESTOP_CLOSE_ALWAYS || losing)
      {
         reason = "TIME_STOP";
         detail = StringFormat("AgeHours=%.2f Limit=%.2f ProjectedNet=%.2f Action=%s",
                               net.positionAgeHours, TimeStopHours, net.projectedNetProfit,
                               EnumToString(TimeStopAction));
         g_timeStopExits++;
      }
   }

   if(reason == "")
      return false;

   g_v2ExitReason = reason;
   g_mgr.closePurpose = MGR_CLOSE_SAFETY;
   g_mgr.state = MGR_SAFETY_EXIT;
   PersistManagerState();

   PrintFormat("PDA_V2_EXIT_TRIGGER PositionID=%I64u Reason=%s %s MAE=%.2f MFE=%.2f Currency=%s Action=SAFETY_CLOSE",
               g_mgr.positionIdentifier, reason, detail,
               g_mgr.maxAdverseMoney, g_mgr.maxFavorableMoney, AccountCurrencyCode());

   AttemptManagerControlledClose(reason);
   return true;
}

void MonitorManagedNetTarget()
{
   if(!g_mgr.active ||
      (g_mgr.state != MGR_ACTIVE && g_mgr.state != MGR_TP_DEGRADED))
      return;

   const bool net_management_required =
      TakeProfitUsesNet(g_mgr.frozenTakeProfitMode) || g_mgr.tpDegraded;

   if(!net_management_required)
      return;

   if(g_mgr.frozenNetTargetMoney <= 0.0)
   {
      g_managerWarnings++;
      if(g_mgr.tpDegraded)
         PrintFormat("PDA_NET_TARGET_NOT_ARMED PositionID=%I64u Reason=TP_DEGRADED_WITHOUT_VALID_VIRTUAL_TARGET",
                     g_mgr.positionIdentifier);
      return;
   }

   PDANetProfitSnapshot net;
   g_netMonitorEvaluationsM11++;
   g_netOpenMonitors++;
   if(!BuildManagedNetProfitSnapshot(net))
   {
      g_managerWarnings++;
      g_netWarnings++;
      return;
   }

   const datetime now = TimeCurrent();
   const bool hourly_log = (g_managerLastDiagnosticTime == 0 || now <= 0 ||
                            (now - g_managerLastDiagnosticTime) >= PDA_MANAGER_DIAGNOSTIC_SECONDS);
   const bool swap_changed = (MathAbs(net.accumulatedSwap - g_managerLastLoggedSwap) > 1e-8);

   if(net.netTargetTriggerReady)
      g_netMonitorReadyM11++;
   else
   {
      g_netMonitorCostNotReadyM11++;
      if(!g_managerCostNotReadyLogged || hourly_log)
      {
         PrintFormat("PDA_NET_TARGET_NOT_ARMED PositionID=%I64u Reason=EXIT_COST_ESTIMATE_NOT_READY ExitCostMode=%s ProjectedNet=%.2f FrozenNetTarget=%.2f SafetyBuffer=%.2f",
                     g_mgr.positionIdentifier,
                     EnumToString(g_mgr.frozenExitCostMode),
                     net.projectedNetProfit,
                     g_mgr.frozenNetTargetMoney,
                     g_mgr.frozenSafetyBufferMoney);
         g_managerCostNotReadyLogged = true;
      }
   }

   if(hourly_log || swap_changed || net.netTargetReached)
   {
      LogOpenPositionNetSnapshot(net);
      PrintFormat("PDA_CARRY_DIAGNOSTIC PositionID=%I64u AgeSeconds=%I64d AgeHours=%.2f AgeDays=%.3f Swap=%.2f SwapPctTarget=%.3f ProjectedNet=%.2f DistanceToTrigger=%.2f TPMode=%s TPDegraded=%s",
                  g_mgr.positionIdentifier,
                  net.positionAgeSeconds,
                  net.positionAgeHours,
                  net.positionAgeDays,
                  net.accumulatedSwap,
                  net.swapPctOfTarget,
                  net.projectedNetProfit,
                  net.distanceToNetTarget,
                  TakeProfitModeToString(g_mgr.frozenTakeProfitMode),
                  g_mgr.tpDegraded ? "true" : "false");
      g_managerLastDiagnosticTime = now;
      g_managerLastLoggedSwap = net.accumulatedSwap;
   }

   // ---------------- TRAILING INTELIGENTE (M12) -------------------
   // Roda antes das saidas v2 e antes do alvo: e' ele que decide se
   // ainda existe teto nesta posicao.
   ProcessSmartTrailing(net);

   // ---------------- SAIDAS v2 -----------------------------------
   // Avaliadas ANTES do alvo: se o alvo foi atingido, o alvo manda.
   if(!net.netTargetReached && EvaluateV2Exits(net))
      return;

   if(!net.netTargetReached)
      return;

   // Trailing assumiu e o take foi anulado: o alvo liquido do manager
   // tambem fica suspenso, senao o EA fecharia no valor que o trailing
   // acabou de remover. A partir daqui so o stop movel encerra por lucro.
   if(g_trailTPRemoved)
   {
      PrintFormat("PDA_TRAILING_TARGET_SUPPRESSED PositionID=%I64u ProjectedNet=%.2f FrozenNetTarget=%.2f ManagedSL=%.8f",
                  g_mgr.positionIdentifier, net.projectedNetProfit,
                  g_mgr.frozenNetTargetMoney, g_mgr.managedSL);
      return;
   }

   g_mgr.targetCloseLatched = true;
   g_mgr.closePurpose = MGR_CLOSE_NET_TARGET;
   g_mgr.state = MGR_TARGET_LATCHED;
   g_netTargetReachedM11++;
   g_netTargetReachedCount++;
   PersistManagerState();

   PrintFormat("PDA_NET_TARGET_REACHED PositionID=%I64u ProjectedNet=%.2f FrozenNetTarget=%.2f SafetyBuffer=%.2f TriggerThreshold=%.2f TPMode=%s TPDegraded=%s Action=LATCH_AND_CLOSE",
               g_mgr.positionIdentifier,
               net.projectedNetProfit,
               g_mgr.frozenNetTargetMoney,
               g_mgr.frozenSafetyBufferMoney,
               g_mgr.frozenNetTargetMoney + g_mgr.frozenSafetyBufferMoney,
               TakeProfitModeToString(g_mgr.frozenTakeProfitMode),
               g_mgr.tpDegraded ? "true" : "false");

   if(g_mgr.frozenTakeProfitMode == PDA_TP_NET_MONEY)
      PrintFormat("PDA_NET_MONEY_REACHED PositionID=%I64u ProjectedNet=%.2f TargetMoney=%.2f SafetyBuffer=%.2f Currency=%s Action=LATCH_AND_CLOSE",
                  g_mgr.positionIdentifier,
                  net.projectedNetProfit,
                  g_mgr.frozenNetTargetMoney,
                  g_mgr.frozenSafetyBufferMoney,
                  AccountCurrencyCode());

   AttemptManagerControlledClose("NET_TARGET_REACHED");
}

bool ManagerBlocksNewEntry()
{
   if(g_mgr.active || g_mgr.state != MGR_IDLE)
      return true;
   if(!g_managerPersistenceHealthy)
      return true;

   ulong pt = 0, pid = 0;
   ENUM_POSITION_TYPE ptype = POSITION_TYPE_BUY;
   double vol = 0.0, op = 0.0, sl = 0.0;
   int matches = 0;
   if(FindPDAOpenPosition(pt, pid, ptype, vol, op, sl, matches) || matches > 0)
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

void BuildDegradedRecoveryFromServer(const ulong ticket,
                                     const ulong identifier,
                                     const ENUM_POSITION_TYPE position_type,
                                     const double volume,
                                     const double open_price,
                                     const double server_sl)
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
   g_mgr.allowUserSLOverride = AllowUserSLOverride;
   g_mgr.closePurpose = MGR_CLOSE_SAFETY;
   g_mgr.recoveredFromHistory = false;
   g_mgr.persistenceHealthy = g_managerPersistenceHealthy;
   g_managerLastObservedManualSL = 0.0;
   g_managerLastObservedManualTP = 0.0;
   g_managerSLRepairPending = false;
   g_managerSLRepairTicket = 0;
   g_recoveryDegraded++;
   PrintFormat("PDA_RECOVERY_DEGRADED PositionID=%I64u PositionTicket=%I64u Volume=%.4f ServerSL=%.8f Reason=STATE_UNAVAILABLE_OR_UNPROVABLE Action=CONTROLLED_SAFETY_CLOSE_NO_TARGET_ASSUMPTION",
               identifier, ticket, volume, server_sl);
}

bool InitializePositionManager()
{
   ResetManagerState(g_mgr);
   g_managerPersistenceHealthy = ProbeManagerStateStorage();

   ulong server_ticket = 0, server_id = 0;
   ENUM_POSITION_TYPE server_type = POSITION_TYPE_BUY;
   double server_volume = 0.0, server_open = 0.0, server_sl = 0.0;
   int server_matches = 0;
   const bool server_live = FindPDAOpenPosition(server_ticket, server_id, server_type,
                                                server_volume, server_open, server_sl,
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
   ulong saved_generation = 0;
   bool state_valid = false;
   if(state_exists)
   {
      state_valid = ReadManagerStatePayload(PDA_STATE_FILE, saved, saved_generation, true);
      PrintFormat("PDA_STATE_READ Result=%s File=%s Generation=%I64u Schema=%d",
                  state_valid ? "PASS" : "FAIL",
                  PDA_STATE_FILE,
                  state_valid ? saved_generation : 0,
                  PDA_STATE_SCHEMA_VERSION);
   }

   if(!server_live && server_matches == 0 && !state_exists)
   {
      g_mgr.state = MGR_IDLE;
      return true;
   }

   g_recoveryAttempts++;
   PrintFormat("PDA_RECOVERY_STARTED ServerPosition=%s ServerMatches=%d StateExists=%s StateValid=%s",
               server_live ? "true" : "false",
               server_matches,
               state_exists ? "true" : "false",
               state_valid ? "true" : "false");

   bool server_history_valid = false;
   if(server_live && server_matches == 1)
      server_history_valid = HistorySelectByPosition(server_id) && HistoryDealsTotal() > 0;

   const bool saved_stop_valid =
      (state_valid && (!StopProtectionRequired(saved.frozenStopMode) || saved.structuralSL > 0.0));
   const bool saved_risk_valid =
      (state_valid && (!StopProtectionRequired(saved.frozenStopMode) || saved.actualInitialRiskMoney > 0.0));
   const bool saved_target_needed =
      (state_valid && (TakeProfitUsesNet(saved.frozenTakeProfitMode) || saved.tpDegraded));
   const bool saved_target_valid =
      (state_valid && (!saved_target_needed || saved.frozenNetTargetMoney > 0.0));

   if(server_live && server_matches == 1 && state_valid && server_history_valid &&
      saved.positionIdentifier == server_id &&
      saved.direction == (server_type == POSITION_TYPE_BUY ? PDA_DIR_BUY : PDA_DIR_SELL) &&
      saved_stop_valid && saved_risk_valid && saved_target_valid)
   {
      g_mgr = saved;
      g_mgr.active = true;
      g_mgr.recoveredFromFile = true;
      g_mgr.lastKnownPositionTicket = server_ticket;
      g_mgr.persistenceHealthy = g_managerPersistenceHealthy;
      g_stateGeneration = saved_generation;

      const double recovery_sl_tol = MathMax(1e-10, SymbolInfoDouble(_Symbol, SYMBOL_POINT) * 0.5 + 1e-12);
      if((!StopProtectionRequired(g_mgr.frozenStopMode) || g_mgr.allowUserSLOverride) &&
         MathAbs(server_sl - g_mgr.managedSL) > recovery_sl_tol)
      {
         const double old_sl = g_mgr.managedSL;
         g_mgr.managedSL = (server_sl > 0.0 ? server_sl : 0.0);
         g_mgr.slSource = (server_sl > 0.0 ? PDA_SL_SOURCE_USER_OR_EXTERNAL : PDA_SL_SOURCE_NONE);
         PrintFormat("PDA_USER_SL_CHANGE PositionID=%I64u PositionTicket=%I64u Action=RECOVERY_SYNC OldSL=%.8f NewSL=%.8f StopMode=%s SLSource=%s Result=ACCEPTED Origin=SERVER_STATE_DURING_OFFLINE",
                     g_mgr.positionIdentifier, server_ticket, old_sl, g_mgr.managedSL,
                     StopModeToString(g_mgr.frozenStopMode), SLSourceToString(g_mgr.slSource));
      }
      g_managerLastObservedManualSL = g_mgr.managedSL;
      g_managerLastObservedManualTP = 0.0;
      g_managerSLRepairPending = false;
      g_managerSLRepairTicket = 0;

      if(g_mgr.closePurpose == MGR_CLOSE_SAFETY)
         g_mgr.state = MGR_SAFETY_EXIT;
      else if(g_mgr.closePurpose == MGR_CLOSE_USER_PANEL)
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

      g_mgr.recoveredFromHistory = true;
      g_recoverySuccess++;
      PrintFormat("PDA_RECOVERY_SUCCESS Source=SERVER+STATE+HISTORY PositionID=%I64u PositionTicket=%I64u StopMode=%s StopPrice=%.8f ManagedSL=%.8f SLSource=%s TPMode=%s ServerTP=%.8f TPDegraded=%s FrozenNetTarget=%.2f State=%s",
                  g_mgr.positionIdentifier,
                  g_mgr.lastKnownPositionTicket,
                  StopModeToString(g_mgr.frozenStopMode),
                  g_mgr.structuralSL,
                  g_mgr.managedSL,
                  SLSourceToString(g_mgr.slSource),
                  TakeProfitModeToString(g_mgr.frozenTakeProfitMode),
                  g_mgr.frozenServerTP,
                  g_mgr.tpDegraded ? "true" : "false",
                  g_mgr.frozenNetTargetMoney,
                  ManagerStateToString(g_mgr.state));
      if(g_managerPersistenceHealthy)
         PersistManagerState();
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

   if(server_live && server_matches == 1)
   {
      BuildDegradedRecoveryFromServer(server_ticket, server_id, server_type,
                                      server_volume, server_open, server_sl);
      g_mgr.recoveredFromHistory = HistorySelectByPosition(server_id);
      return true;
   }

   g_recoveryFailures++;
   g_managerPersistenceHealthy = false;
   g_mgr.state = MGR_PERSISTENCE_ERROR;
   PrintFormat("PDA_RECOVERY_FAILED ServerMatches=%d StateExists=%s StateValid=%s Action=BLOCK_NEW_ENTRIES",
               server_matches,
               state_exists ? "true" : "false",
               state_valid ? "true" : "false");
   return true;
}

bool UpdateManagerExcursions(const ulong ticket)
{
   if(!g_mgr.active || ticket == 0 || g_mgr.initialFillPrice <= 0.0)
      return false;

   if(!PositionSelectByTicket(ticket))
      return false;

   const double current_price = PositionGetDouble(POSITION_PRICE_CURRENT);
   const double floating_profit = PositionGetDouble(POSITION_PROFIT);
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
      if(AdoptExecutionIntoManager())
         return;

      // Unexpected PDA position appearing outside the normal handoff is a
      // recovery condition, not a new strategy signal.
      if(g_mgr.state == MGR_IDLE)
      {
         ulong pt = 0, pid = 0;
         ENUM_POSITION_TYPE ptype = POSITION_TYPE_BUY;
         double vol = 0.0, op = 0.0, sl = 0.0;
         int matches = 0;
         if(FindPDAOpenPosition(pt, pid, ptype, vol, op, sl, matches) && matches == 1)
         {
            g_recoveryAttempts++;
            BuildDegradedRecoveryFromServer(pt, pid, ptype, vol, op, sl);
         }
      }
      return;
   }

   g_managerActiveTicks++;

   if(g_mgr.state == MGR_CLOSED_AUDIT_PENDING)
   {
      AuditManagedClosure();
      return;
   }

   if(g_mgr.state == MGR_RECOVERY_DEGRADED || g_mgr.state == MGR_SAFETY_EXIT)
   {
      g_mgr.closePurpose = MGR_CLOSE_SAFETY;
      ReconcileManagerClosure();
      if(g_mgr.active && (g_mgr.state == MGR_RECOVERY_DEGRADED || g_mgr.state == MGR_SAFETY_EXIT))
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
      g_mgr.closePurpose = MGR_CLOSE_SAFETY;
      PersistManagerState();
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

bool ExecutePreflightIntent(PDATradeIntent &intent)
{
   if(!intent.preflightPass || !intent.intentValid)
      return false;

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
      return false;
   }

   if(ExecutionCycleBlocksNewIntent())
   {
      PrintFormat("PDA_INTENT_BLOCKED_ACTIVE_EXECUTION SignalBar=%s ActiveIntentID=%s State=%s",
                  TimeToString(event_in.signalBarTime, TIME_DATE|TIME_MINUTES),
                  g_exec.intentID,
                  ExecutionStateToString(g_exec.state));
      return false;
   }

   PDATradeIntent intent;
   if(!BuildTradeIntent(event_in, gate, exit_geometry, risk, net_candidate, intent))
      return false;

   if(!RunIntentPreflight(core, event_in, intent))
      return false;

   // ExecutionMode=DISABLED intentionally stops here while preserving the
   // complete M1-M9 regression path and OrdersSent=0.
   return ExecutePreflightIntent(intent);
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
   PDAText(id, txt, x, y, 7, PDA_CLR_ACCENT, PDA_FONT_UI_B, ANCHOR_LEFT_UPPER);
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
   if(g_exec.emergencyPending)                           { level = 2; return "PROTECAO DE EMERGENCIA ATIVA"; }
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
   if(EnableCatastrophicStop) parts += (parts == "" ? "" : " + ") + "CATASTROFICO";
   if(EnableTimeStop)         parts += (parts == "" ? "" : " + ") + "TEMPORAL";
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
   if(!VisualShowPanel || !VisualChartAvailable())
      return true;
   if(!CalculateOfficialPanelGeometry())
      return false;

   g_uiPanelCreated = true;
   UpdateOfficialPanel(true);
   LogOfficialPanelLayoutIfChanged("CREATE_OR_GEOMETRY_CHANGE");
   Print("PDA_VISUAL_PANEL_READY Result=PASS Mode=OBJECT_LAYOUT_V2");
   return true;
}

// Os dois layouts usam conjuntos diferentes de objetos. Apagar tudo
// antes de redesenhar evita sobra do layout expandido por baixo do
// recolhido.
void SetPanelMinimized(const bool minimized)
{
   if(g_uiPanelMinimized == minimized && g_uiPanelCreated)
      return;
   g_uiPanelMinimized = minimized;
   ObjectsDeleteAll(0, PDA_UI_PREFIX + "P_");
   g_uiPanelCreated = true;
   UpdateOfficialPanel(true);
   LogOfficialPanelLayoutIfChanged(minimized ? "MINIMIZE" : "EXPAND");
   ChartRedraw(0);
}

// Mantida para compatibilidade com o fluxo antigo de minimizar.
void ApplyOfficialPanelMinimizedLayout()
{
   ObjectsDeleteAll(0, PDA_UI_PREFIX + "P_");
}

void PDAUIApplyInteractionLayers()
{
   // No layout v2 os unicos objetos clicaveis sao os OBJ_BUTTON, que ja
   // nascem com o ZORDER correto. Mantida por compatibilidade de chamada.
}

//+------------------------------------------------------------------+
//| UpdateOfficialPanel - desenha o painel inteiro                    |
//+------------------------------------------------------------------+
void UpdateOfficialPanel(const bool force)
{
   if(!VisualShowPanel || !VisualChartAvailable())
      return;

   if(!g_uiPanelCreated)
   {
      g_uiPanelCreated = true;
      CalculateOfficialPanelGeometry();
   }

   // XAUUSD gera muitos ticks; redesenhar a cada um e' desperdicio.
   const ulong now_ms = GetTickCount64();
   if(!force && g_uiLastRefreshMs > 0 && (now_ms - g_uiLastRefreshMs) < (ulong)MathMax(200.0, (double)PanelRefreshMs))
      return;
   g_uiLastRefreshMs = now_ms;

   CalculateOfficialPanelGeometry();

   const int X = g_uiPanelLeft;
   const int Y = g_uiPanelTop;
   const int W = PDA_PANEL_W;
   const int L = X + 16;
   const int R = X + W - 16;
   const int wDir = W - 32;

   int level = 1;
   const string status_text = UIMainStatus(level);
   const color  accent = PDALevelColor(level);
   const string ccy = AccountCurrencyCode();

   //================= RECOLHIDO =====================================
   if(g_uiPanelMinimized)
   {
      PDARect("P_BG", X, Y, W, PDA_PANEL_H_MIN, PDA_CLR_BG, PDA_CLR_LINE);
      PDARect("P_HD", X, Y, W, 34, PDA_CLR_CARD_ALT, PDA_CLR_CARD_ALT);
      PDARect("P_HD_AC", X, Y, 3, 34, PDA_CLR_ACCENT, PDA_CLR_ACCENT);
      PDAText("P_T1", "PDA XAU", L, Y + 10, 10, PDA_CLR_TXT, PDA_FONT_UI_B, ANCHOR_LEFT_UPPER);
      PDAText("P_T2", _Symbol + "  M5", R - 30, Y + 12, 8, PDA_CLR_ACCENT, PDA_FONT_MONO, ANCHOR_RIGHT_UPPER);
      PDAButton("BTN_MIN", "+", X + W - 40, Y + 7, 26, 22, 11, PDA_CLR_TXT, PDA_CLR_ACCENT, PDA_CLR_CARD);

      PDARect("P_ST", X + 8, Y + 40, W - 16, 24, PDA_CLR_CARD, PDA_CLR_LINE);
      PDARect("P_ST_AC", X + 8, Y + 40, 3, 24, accent, accent);
      PDAText("P_STV", status_text, L, Y + 47, 8, accent, PDA_FONT_UI_B, ANCHOR_LEFT_UPPER);

      RefreshDailyPnL(false);
      PDARow("P_R_DIA", "LIQUIDO DO DIA", PDAMoney(g_dailyRealizedNet), L, Y + 72, wDir, PDAColorPL(g_dailyRealizedNet));
      ChartRedraw(0);
      return;
   }

   //================= EXPANDIDO =====================================
   // Ritmo vertical: passo de linha 16, cartoes com 7px de folga no topo
   // e 5 embaixo. A soma dos blocos abaixo tem que bater com
   // PDA_PANEL_H_FULL - alterar um card sem ajustar a constante deixa
   // fundo sobrando ou faltando.
   PDARect("P_BG", X, Y, W, PDA_PANEL_H_FULL, PDA_CLR_BG, PDA_CLR_LINE);

   //--- cabecalho (36)
   PDARect("P_HD", X, Y, W, 36, PDA_CLR_CARD_ALT, PDA_CLR_CARD_ALT);
   PDARect("P_HD_AC", X, Y, 3, 36, PDA_CLR_ACCENT, PDA_CLR_ACCENT);
   PDAText("P_T1", "PDA XAU", L, Y + 6, 11, PDA_CLR_TXT, PDA_FONT_UI_B, ANCHOR_LEFT_UPPER);
   PDAText("P_T2", _Symbol + "  M5  |  v2.000  |  MAGIC " + IntegerToString((int)PDA_MAGIC_NUMBER) +
                   "  |  © 2026 Luiz Zanon",
           L, Y + 22, 7, PDA_CLR_MUTED, PDA_FONT_MONO, ANCHOR_LEFT_UPPER);
   PDAButton("BTN_MIN", "-", X + W - 40, Y + 7, 26, 22, 11, PDA_CLR_TXT, PDA_CLR_ACCENT, PDA_CLR_CARD);

   int y = Y + 42;

   //--- ESTADO DO MOTOR (38)
   PDARect("P_ST", X + 8, y, W - 16, 38, PDA_CLR_CARD, PDA_CLR_LINE);
   PDARect("P_ST_AC", X + 8, y, 3, 38, accent, accent);
   PDAText("P_ST_L", "ESTADO DO MOTOR", L, y + 5, 7, PDA_CLR_MUTED, PDA_FONT_UI, ANCHOR_LEFT_UPPER);
   PDAText("P_ST_V", status_text, L, y + 17, 9, accent, PDA_FONT_UI_B, ANCHOR_LEFT_UPPER);
   y += 46;

   //--- LEITURA DE MERCADO (12 + 92)
   PDASection("P_H_MK", "LEITURA DE MERCADO", L, y);
   y += 12;
   PDARect("P_MK", X + 8, y, W - 16, 92, PDA_CLR_CARD, PDA_CLR_LINE);
   y += 7;

   const int score_buy  = (g_lastCoreValid ? g_lastCore.scoreBuy  : 0);
   const int score_sell = (g_lastCoreValid ? g_lastCore.scoreSell : 0);
   const int score_best = (int)MathMax(score_buy, score_sell);
   const bool buy_side  = (score_buy >= score_sell);
   color score_clr = PDA_CLR_MUTED;
   if(score_best >= PDA_MIN_SCORE) score_clr = (buy_side ? PDA_CLR_UP : PDA_CLR_DOWN);
   else if(score_best >= PDA_MIN_SCORE - 1) score_clr = PDA_CLR_WARN;

   PDARow("P_MK1", "SCORE  C / V",
          StringFormat("%d  /  %d      min %d", score_buy, score_sell, PDA_MIN_SCORE),
          L, y, wDir, score_clr);
   y += 14;
   PDABar("P_MK1B", L, y, wDir, 4, (double)score_best / (double)PDA_MIN_SCORE * 100.0, score_clr);
   y += 10;

   // Criterio 5 (cruzamento do Pulso) e' evento de UMA barra: e' ele
   // que domina a baixa frequencia. Exibir separado deixa isso visivel.
   string cross_txt = "SEM CRUZAMENTO";
   color  cross_clr = PDA_CLR_MUTED;
   if(g_lastCoreValid && g_lastCore.pulsoCrossUp)   { cross_txt = "CRUZOU PARA CIMA";  cross_clr = PDA_CLR_UP;   }
   if(g_lastCoreValid && g_lastCore.pulsoCrossDown) { cross_txt = "CRUZOU PARA BAIXO"; cross_clr = PDA_CLR_DOWN; }
   if(EnableCrossWindow && g_lastCoreValid && g_lastCore.crossWindowHit && cross_clr == PDA_CLR_MUTED)
   {
      cross_txt = StringFormat("JANELA %d BARRAS", CrossWindowBars);
      cross_clr = PDA_CLR_WARN;
   }
   PDARow("P_MK2", "PULSO (criterio 5)", cross_txt, L, y, wDir, cross_clr);
   y += 16;

   const double avg_rng = (g_lastCoreValid ? g_lastCore.avgRange1 : 0.0);
   const double rng     = (g_lastCoreValid ? g_lastCore.range1 : 0.0);
   const double rng_ratio = (avg_rng > 0.0 ? rng / avg_rng : 0.0);
   PDARow("P_MK3", "VOLATILIDADE (range)",
          StringFormat("%.2fx media   |   %.2f", rng_ratio, rng),
          L, y, wDir, ((g_lastCoreValid && g_lastCore.volOK) ? PDA_CLR_UP : PDA_CLR_WARN));
   y += 16;

   MqlTick tick;
   double spread_price = 0.0, spread_atr = 0.0, spread_atr_pct = 0.0;
   bool spread_ok = true;
   if(SymbolInfoTick(_Symbol, tick))
   {
      spread_price = MathMax(0.0, tick.ask - tick.bid);
      if(ReadLatestSpreadATR(spread_atr) && spread_atr > 0.0)
         spread_atr_pct = (spread_price / spread_atr) * 100.0;
   }
   if(EnableSpreadGate)
   {
      if(SpreadGateMode == PDA_SPREAD_ATR_PERCENT)
         spread_ok = (spread_atr > 0.0 && spread_atr_pct <= MaxSpreadATRPercent + 1e-10);
      else
         spread_ok = (spread_price <= MaxSpreadPrice + 1e-10);
   }
   PDARow("P_MK4", "SPREAD / ATR",
          (SpreadGateMode == PDA_SPREAD_ATR_PERCENT
           ? StringFormat("%.2f   |   %.1f%%  / max %.0f%%", spread_price, spread_atr_pct, MaxSpreadATRPercent)
           : StringFormat("%.2f   / max %.2f", spread_price, MaxSpreadPrice)),
          L, y, wDir, (spread_ok ? PDA_CLR_UP : PDA_CLR_DOWN));
   y += 16;

   const int cooldown_left = PDACooldownBarsRemaining();
   PDARow("P_MK5", "NOTICIAS  |  COOLDOWN",
          StringFormat("%s   |   %s",
                       (NewsMode == NEWS_REQUIRED ? "PROTEGIDO" : "PESQUISA"),
                       (cooldown_left > 0 ? IntegerToString(cooldown_left) + " barras" : "LIVRE")),
          L, y, wDir, (cooldown_left > 0 ? PDA_CLR_WARN : PDA_CLR_MUTED));
   y += 21;

   //--- POSICAO (12 + 104)
   PDASection("P_H_PO", "POSICAO", L, y);
   y += 12;
   PDARect("P_PO", X + 8, y, W - 16, 104, PDA_CLR_CARD, PDA_CLR_LINE);
   y += 7;

   const bool has_pos = (g_mgr.active && g_mgr.lastKnownPositionTicket > 0 &&
                         PositionSelectByTicket(g_mgr.lastKnownPositionTicket));

   if(has_pos)
   {
      const double p_vol = PositionGetDouble(POSITION_VOLUME);
      const double p_ent = PositionGetDouble(POSITION_PRICE_OPEN);
      const double p_sl  = PositionGetDouble(POSITION_SL);
      const double p_tp  = PositionGetDouble(POSITION_TP);
      const double p_pl  = PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP);
      const bool   is_buy = (g_mgr.direction == PDA_DIR_BUY);

      PDARow("P_PO1", "DIRECAO / VOLUME",
             StringFormat("%s   %.2f", (is_buy ? "COMPRA" : "VENDA"), p_vol),
             L, y, wDir, (is_buy ? PDA_CLR_UP : PDA_CLR_DOWN));
      y += 16;

      PDARow("P_PO2", "ENTRADA / SL / ALVO",
             StringFormat("%s | %s | %s",
                          DoubleToString(p_ent, _Digits),
                          (p_sl > 0.0 ? DoubleToString(p_sl, _Digits) : "SEM SL"),
                          (p_tp > 0.0 ? DoubleToString(p_tp, _Digits)
                                      : (g_trailTPRemoved ? "SEM TETO"
                                         : StringFormat("%.2f %s", g_mgr.frozenNetTargetMoney, ccy)))),
             L, y, wDir, (p_sl > 0.0 ? PDA_CLR_TXT : PDA_CLR_WARN));
      y += 16;

      PDARow("P_PO3", "RESULTADO ABERTO", PDAMoney(p_pl), L, y, wDir, PDAColorPL(p_pl));
      y += 16;

      // MAE/MFE da posicao viva: o numero que a taxa de acerto esconde.
      PDARow("P_PO4", "MAE / MFE DA POSICAO",
             StringFormat("-%.2f   /   +%.2f", g_mgr.maxAdverseMoney, g_mgr.maxFavorableMoney),
             L, y, wDir, (g_mgr.maxAdverseMoney > g_mgr.frozenNetTargetMoney ? PDA_CLR_DOWN : PDA_CLR_MUTED));
      y += 16;

      double age_h = 0.0;
      const datetime p_time = (datetime)PositionGetInteger(POSITION_TIME);
      datetime srv_now = TimeTradeServer();
      if(srv_now <= 0) srv_now = TimeCurrent();
      if(p_time > 0 && srv_now >= p_time)
         age_h = (double)(srv_now - p_time) / 3600.0;

      PDARow("P_PO5", "SAIDA ATIVA / IDADE",
             StringFormat("%s   |   %.1fh", PDAExitModeShortText(), age_h),
             L, y, wDir,
             (g_trailTPRemoved ? PDA_CLR_UP
              : ((EnableTimeStop && TimeStopHours > 0.0 && age_h >= TimeStopHours * 0.75)
                 ? PDA_CLR_WARN : PDA_CLR_ACCENT)));
      y += 14;

      const double pct_alvo = (g_mgr.frozenNetTargetMoney > 0.0
                               ? p_pl / g_mgr.frozenNetTargetMoney * 100.0 : 0.0);
      PDABar("P_PO6", L, y, wDir, 4, pct_alvo, (p_pl >= 0.0 ? PDA_CLR_UP : PDA_CLR_DOWN));
      y += 9;
   }
   else
   {
      PDARow("P_PO1", "MODO DE VOLUME",
             (VolumeMode == PDA_VOLUME_FIXED_LOT
              ? StringFormat("LOTE FIXO  %.2f", FixedLot)
              : StringFormat("RISCO  %.2f%% DO CAPITAL", RiskPercentEquity)),
             L, y, wDir, PDA_CLR_ACCENT);
      y += 16;

      const bool no_protection = (StopLossMode == PDA_STOP_NONE && !EnableCatastrophicStop &&
                                  !EnableInvalidationExit && !EnableTimeStop && !EnableSmartTrailing);
      PDARow("P_PO2", "PROTECAO DE PERDA",
             (no_protection ? "NENHUMA - PERDA ILIMITADA" : PDAExitModeShortText()),
             L, y, wDir, (no_protection ? PDA_CLR_DOWN : PDA_CLR_TXT));
      y += 16;

      PDARow("P_PO3", "ALVO CONFIGURADO",
             (TakeProfitMode == PDA_TP_NET_MONEY
              ? StringFormat("%.2f %s liquido", TakeProfitMoney, ccy)
              : TakeProfitModeToString(TakeProfitMode)),
             L, y, wDir, PDA_CLR_TXT);
      y += 16;

      PDARow("P_PO4", "PIOR MAE DO DIA",
             (g_dayWorstMAE > 0.0 ? StringFormat("-%.2f %s", g_dayWorstMAE, ccy) : "--"),
             L, y, wDir, (g_dayWorstMAE > 0.0 ? PDA_CLR_WARN : PDA_CLR_MUTED));
      y += 16;

      PDARow("P_PO5", "TRADES NO REGISTRO",
             StringFormat("%d  (para exportar CSV)", g_closedLogCount),
             L, y, wDir, (g_closedLogCount > 0 ? PDA_CLR_MUTED : PDA_CLR_MUTED));
      y += 14;
      PDABar("P_PO6", L, y, wDir, 4, 0.0, PDA_CLR_MUTED);
      y += 9;
   }
   y += 10;

   //--- RESULTADO DO DIA (12 + 88)
   RefreshDailyPnL(false);
   const int trades_today = RefreshTradesToday(false);

   PDASection("P_H_DI", "RESULTADO DO DIA   [LIQUIDO]", L, y);
   y += 12;
   PDARect("P_DI", X + 8, y, W - 16, 88, PDA_CLR_CARD, PDA_CLR_LINE);
   y += 7;

   PDARow("P_DI1", "LIQUIDO (c/ custos)", PDAMoney(g_dailyRealizedNet), L, y, wDir, PDAColorPL(g_dailyRealizedNet));
   y += 16;
   PDARow("P_DI2", "BRUTO  +/-  |  CUSTOS",
          StringFormat("%s / %s   |   %s",
                       PDAMoney(g_dayGrossWin), PDAMoney(g_dayGrossLoss), PDAMoney(g_dayCosts)),
          L, y, wDir, PDA_CLR_MUTED);
   y += 16;

   if(EnableDailyProfitTarget && DailyProfitTargetMoney > 0.0)
   {
      const double pct = g_dailyRealizedNet / DailyProfitTargetMoney * 100.0;
      PDARow("P_DI3", "META DE GANHO",
             StringFormat("%.0f%%  de %.2f", pct, DailyProfitTargetMoney), L, y, wDir, PDA_CLR_UP);
      y += 14;
      PDABar("P_DI3B", L, y, wDir, 4, pct, PDA_CLR_UP);
   }
   else
   {
      PDARow("P_DI3", "META DIARIA", "DESATIVADA", L, y, wDir, PDA_CLR_MUTED);
      y += 14;
      PDABar("P_DI3B", L, y, wDir, 4, 0.0, PDA_CLR_MUTED);
   }
   y += 10;

   PDARow("P_DI4", "ENTRADAS DO DIA",
          StringFormat("%d de %d", (trades_today >= 0 ? trades_today : 0), MaxTradesPerDay),
          L, y, wDir,
          ((MaxTradesPerDay > 0 && trades_today >= MaxTradesPerDay) ? PDA_CLR_WARN : PDA_CLR_TXT));
   y += 25;

   //--- QUALIDADE ESTATISTICA (12 + 90)
   //  Assertividade sozinha nao diz nada quando o payoff e' menor que o
   //  minimo exigido. Este bloco existe para tornar esse par visivel.
   PDASection("P_H_QA", "QUALIDADE ESTATISTICA   [DIA]", L, y);
   y += 12;
   PDARect("P_QA", X + 8, y, W - 16, 90, PDA_CLR_CARD, PDA_CLR_LINE);
   y += 7;

   const int    tot_trades = g_dayWins + g_dayLosses;
   const double winrate    = (tot_trades > 0 ? (double)g_dayWins / (double)tot_trades * 100.0 : 0.0);
   const double avg_win    = (g_dayWins   > 0 ? g_dayGrossWin / (double)g_dayWins : 0.0);
   const double avg_loss   = (g_dayLosses > 0 ? MathAbs(g_dayGrossLoss) / (double)g_dayLosses : 0.0);
   const double payoff     = (avg_loss > 1e-8 ? avg_win / avg_loss : 0.0);
   const double payoff_min = (winrate > 1e-8 ? (100.0 - winrate) / winrate : 0.0);
   const double expectancy = (tot_trades > 0
                              ? (winrate / 100.0) * avg_win - (1.0 - winrate / 100.0) * avg_loss
                              : 0.0);

   PDARow("P_QA1", "ASSERTIVIDADE",
          StringFormat("%.1f%%   (%dV / %dP)", winrate, g_dayWins, g_dayLosses),
          L, y, wDir, (winrate >= 50.0 ? PDA_CLR_UP : PDA_CLR_WARN));
   y += 16;

   PDARow("P_QA2", "GANHO / PERDA MEDIA",
          StringFormat("%.2f  /  %.2f", avg_win, avg_loss),
          L, y, wDir, PDA_CLR_TXT);
   y += 16;

   PDARow("P_QA3", "PAYOFF / MINIMO EXIG.",
          StringFormat("%.2f  /  %.2f", payoff, payoff_min),
          L, y, wDir,
          ((payoff_min > 1e-8 && payoff >= payoff_min) ? PDA_CLR_UP :
           (tot_trades > 0 ? PDA_CLR_DOWN : PDA_CLR_MUTED)));
   y += 16;

   PDARow("P_QA4", "EXPECTANCIA / PIOR MAE",
          StringFormat("%s  /  -%.2f", PDAMoney(expectancy), g_dayWorstMAE),
          L, y, wDir, PDAColorPL(expectancy));
   y += 17;

   string diag = "SEM OPERACOES FECHADAS HOJE";
   color  diag_clr = PDA_CLR_MUTED;
   if(g_dayLosses == 0 && g_dayWins > 0 && g_dayWorstMAE > 1e-8)
   {
      // 100% de acerto com MAE alto = perda adiada, nao vantagem.
      diag = StringFormat("100%% DE ACERTO COM MAE DE %.2f - RISCO NAO REALIZADO", g_dayWorstMAE);
      diag_clr = PDA_CLR_WARN;
   }
   else if(tot_trades > 0 && expectancy > 1e-8)
   {
      diag = "EXPECTANCIA POSITIVA NO DIA";
      diag_clr = PDA_CLR_UP;
   }
   else if(tot_trades > 0)
   {
      diag = "EXPECTANCIA NEGATIVA - PAYOFF ABAIXO DO MINIMO";
      diag_clr = PDA_CLR_DOWN;
   }
   PDAText("P_QA5", diag, L, y, 7, diag_clr, PDA_FONT_UI_B, ANCHOR_LEFT_UPPER);
   y += 22;

   //--- RELOGIOS (20)
   datetime srv = TimeTradeServer();
   if(srv <= 0) srv = TimeCurrent();
   const datetime loc = TimeLocal();
   PDAText("P_CLK_S", "CORRETORA", L, y + 1, 7, PDA_CLR_MUTED, PDA_FONT_UI, ANCHOR_LEFT_UPPER);
   PDAText("P_CLK_SV", (srv > 0 ? TimeToString(srv, TIME_MINUTES | TIME_SECONDS) : "--:--:--"),
           L + 72, y, 8, PDA_CLR_TXT, PDA_FONT_MONO, ANCHOR_LEFT_UPPER);
   PDAText("P_CLK_L", "LOCAL", L + 156, y + 1, 7, PDA_CLR_MUTED, PDA_FONT_UI, ANCHOR_LEFT_UPPER);
   PDAText("P_CLK_LV", (loc > 0 ? TimeToString(loc, TIME_MINUTES | TIME_SECONDS) : "--:--:--"),
           L + 196, y, 8, PDA_CLR_ACCENT, PDA_FONT_MONO, ANCHOR_LEFT_UPPER);
   PDAText("P_CLK_EQ", StringFormat("EQ %.2f", AccountInfoDouble(ACCOUNT_EQUITY)),
           R, y + 1, 7, PDA_CLR_MUTED, PDA_FONT_MONO, ANCHOR_RIGHT_UPPER);
   y += 20;

   //--- BOTOES (nomes preservados: OnChartEvent depende deles)
   //  Linha 1: acoes que MEXEM na operacao.
   //  Linha 2: acoes que so mexem na tela / exportam dados.
   const int bw2 = (W - 16 - 8) / 2;
   PDAButton("BTN_PAUSE", (g_userEntryPause ? "RETOMAR ENTRADAS" : "PAUSAR ENTRADAS"),
             X + 8, y, bw2, 26, 8, PDA_CLR_TXT, PDA_CLR_ACCENT, PDA_CLR_ACCENT_DK);

   const bool close_enabled = has_pos;
   PDAButton("BTN_CLOSE", (g_userCloseConfirmArmed ? "CONFIRMAR FECHAMENTO" : "FECHAR POSICAO"),
             X + 8 + bw2 + 8, y, bw2, 26, 8,
             (close_enabled ? PDA_CLR_TXT : PDA_CLR_MUTED),
             (g_userCloseConfirmArmed ? PDA_CLR_DOWN : PDA_CLR_LINE),
             PDA_CLR_CARD_ALT);
   ObjectSetInteger(0, PDAUIName("BTN_CLOSE"), OBJPROP_SELECTABLE, close_enabled);
   y += 30;

   const int bw3 = (W - 16 - 16) / 3;
   PDAButton("BTN_LINE", (g_uiRuntimeShowAbismo ? "OCULTAR PDA" : "MOSTRAR PDA"),
             X + 8, y, bw3, 24, 7, PDA_CLR_TXT, PDA_CLR_LINE, PDA_CLR_CARD_ALT);
   PDAButton("BTN_CSV", "EXPORTAR CSV",
             X + 8 + bw3 + 8, y, bw3, 24, 7,
             (g_closedLogCount > 0 ? PDA_CLR_TXT : PDA_CLR_MUTED),
             (g_closedLogCount > 0 ? PDA_CLR_ACCENT : PDA_CLR_LINE), PDA_CLR_CARD_ALT);
   PDAButton("BTN_CACHE", "LIMPAR CACHE",
             X + 8 + 2 * (bw3 + 8), y, bw3, 24, 7, PDA_CLR_TXT, PDA_CLR_LINE, PDA_CLR_CARD_ALT);

   // Expira a confirmacao de fechamento sem depender de clique.
   if(g_userCloseConfirmArmed && TimeCurrent() > g_userCloseConfirmUntil)
      g_userCloseConfirmArmed = false;

   ChartRedraw(0);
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
   return StringFormat("PDA_XAU_V1_LINE_ABISMO_%I64d", (long)t2);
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
      if(StringFind(name, "PDA_XAU_V1_LINE_ABISMO_") == 0)
         ObjectSetInteger(0, name, OBJPROP_COLOR, visible ? VisualAbismoColor : clrNONE);
   }
   if(visible)
      DrawAbismoHistory();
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

void DetachPulsoVisual(const string context)
{
   if(g_uiPulsoAttached && g_uiPulsoSubwindow >= 0)
   {
      ResetLastError();
      if(!ChartIndicatorDelete(0, g_uiPulsoSubwindow, PDA_UI_PULSO_SHORTNAME))
      {
         PrintFormat("PDA_VISUAL_WARNING Component=PULSO Reason=INDICATOR_DELETE_FAILED Context=%s LastError=%d",
                     context, GetLastError());
      }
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

   if(g_uiPulsoAttached && g_uiPulsoHandle != INVALID_HANDLE)
      return true;

   long main_height = 0;
   ChartGetInteger(0, CHART_HEIGHT_IN_PIXELS, 0, main_height);

   // Remove an orphaned PDA Pulso subwindow left by an abnormal prior shutdown.
   const int stale_subwindow = ChartWindowFind(0, PDA_UI_PULSO_SHORTNAME);
   if(stale_subwindow >= 0)
   {
      ResetLastError();
      if(ChartIndicatorDelete(0, stale_subwindow, PDA_UI_PULSO_SHORTNAME))
         PrintFormat("PDA_VISUAL_CLEANUP Context=PULSO_STALE Subwindow=%d Result=PASS", stale_subwindow);
      else
         PrintFormat("PDA_VISUAL_WARNING Component=PULSO Reason=STALE_DELETE_FAILED Subwindow=%d LastError=%d",
                     stale_subwindow, GetLastError());
   }

   ResetLastError();
   g_uiPulsoHandle = iCustom(_Symbol,
                             PDA_TIMEFRAME,
                             "PDA_Internal\\PDA_Internal_Pulso");
   if(g_uiPulsoHandle == INVALID_HANDLE)
   {
      g_visualWarnings++;
      PrintFormat("PDA_VISUAL_WARNING Component=PULSO Reason=INDICATOR_CREATE_FAILED Path=%s LastError=%d Action=TRADING_CONTINUES",
                  PDA_UI_PULSO_INDICATOR,
                  GetLastError());
      return false;
   }

   const int target_subwindow = (int)ChartGetInteger(0, CHART_WINDOWS_TOTAL);
   ResetLastError();
   if(!ChartIndicatorAdd(0, target_subwindow, g_uiPulsoHandle))
   {
      const int err = GetLastError();
      IndicatorRelease(g_uiPulsoHandle);
      g_uiPulsoHandle = INVALID_HANDLE;
      g_visualWarnings++;
      PrintFormat("PDA_VISUAL_WARNING Component=PULSO Reason=INDICATOR_ATTACH_FAILED Subwindow=%d LastError=%d Action=TRADING_CONTINUES",
                  target_subwindow,
                  err);
      return false;
   }

   g_uiPulsoSubwindow = target_subwindow;
   g_uiPulsoAttached = true;
   g_uiPulsoEverAttached = true;
   g_uiPulsoEquivalenceDone = false;
   g_uiPulsoEquivalencePassed = false;
   g_uiPulsoEquivalenceAttempts = 0;

   int target_height = PDA_UI_PULSO_HEIGHT_MIN;
   if(main_height > 0)
   {
      target_height = (int)MathRound((double)main_height * 0.18);
      if(target_height < PDA_UI_PULSO_HEIGHT_MIN)
         target_height = PDA_UI_PULSO_HEIGHT_MIN;
      if(target_height > PDA_UI_PULSO_HEIGHT_MAX)
         target_height = PDA_UI_PULSO_HEIGHT_MAX;
   }
   ChartSetInteger(0, CHART_HEIGHT_IN_PIXELS, g_uiPulsoSubwindow, target_height);
   ChartRedraw(0);

   PrintFormat("PDA_VISUAL_PULSO_READY Result=PASS Subwindow=%d Height=%d Path=%s",
               g_uiPulsoSubwindow,
               target_height,
               PDA_UI_PULSO_INDICATOR);
   return true;
}

void TryValidatePulsoEquivalence()
{
   if(!VisualShowPulso || !g_runtimeReady || g_uiPulsoEquivalenceDone || g_uiPulsoHandle == INVALID_HANDLE)
      return;

   g_uiPulsoEquivalenceAttempts++;
   const int calculated = BarsCalculated(g_uiPulsoHandle);
   if(calculated < 110)
   {
      if(g_uiPulsoEquivalenceAttempts >= 30)
      {
         g_uiPulsoEquivalenceDone = true;
         g_uiPulsoEquivalencePassed = false;
         g_visualWarnings++;
         PrintFormat("PDA_PULSO_EQUIVALENCE BarsChecked=0 Matches=0 Mismatches=0 Result=FAIL Reason=INDICATOR_NOT_READY BarsCalculated=%d",
                     calculated);
         DetachPulsoVisual("EQUIVALENCE_NOT_READY");
      }
      return;
   }

   double mirror[];
   int copied = 0;
   if(!BuildVisualPulsoMirror(mirror, copied) || copied < 120)
   {
      if(g_uiPulsoEquivalenceAttempts >= 30)
      {
         g_uiPulsoEquivalenceDone = true;
         g_uiPulsoEquivalencePassed = false;
         g_visualWarnings++;
         Print("PDA_PULSO_EQUIVALENCE BarsChecked=0 Matches=0 Mismatches=0 Result=FAIL Reason=MIRROR_NOT_READY");
         DetachPulsoVisual("EQUIVALENCE_MIRROR_NOT_READY");
      }
      return;
   }

   const int checks = 100;
   int matches = 0;
   int mismatches = 0;
   double max_diff = 0.0;
   const double tolerance = MathMax(1e-12, _Point * 0.000001);
   double remote[];
   ArrayResize(remote, 1);

   for(int shift = 1; shift <= checks; ++shift)
   {
      ResetLastError();
      if(CopyBuffer(g_uiPulsoHandle, 0, shift, 1, remote) != 1)
         return;

      const double local_value = mirror[shift];
      const double remote_value = remote[0];
      if(local_value == EMPTY_VALUE || remote_value == EMPTY_VALUE ||
         !MathIsValidNumber(local_value) || !MathIsValidNumber(remote_value))
         return;

      const double diff = MathAbs(local_value - remote_value);
      if(diff > max_diff)
         max_diff = diff;
      if(diff <= tolerance)
         matches++;
      else
         mismatches++;
   }

   g_uiPulsoEquivalenceDone = true;
   g_uiPulsoEquivalencePassed = (mismatches == 0);
   PrintFormat("PDA_PULSO_EQUIVALENCE BarsChecked=%d Matches=%d Mismatches=%d MaxDiff=%.12g Tolerance=%.12g Result=%s",
               checks,
               matches,
               mismatches,
               max_diff,
               tolerance,
               g_uiPulsoEquivalencePassed ? "PASS" : "FAIL");

   if(!g_uiPulsoEquivalencePassed)
   {
      g_visualWarnings++;
      DetachPulsoVisual("EQUIVALENCE_FAIL");
   }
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

   if(deleted_current < 0 || deleted_legacy < 0)
   {
      g_visualWarnings++;
      PrintFormat("PDA_VISUAL_CLEANUP Context=%s Prefixes=PDA_V1_,PDA_M4_ Result=WARNING DeletedCurrent=%d DeletedLegacy=%d CurrentError=%d LegacyError=%d",
                  context,
                  deleted_current,
                  deleted_legacy,
                  current_error,
                  legacy_error);
   }
   else
   {
      PrintFormat("PDA_VISUAL_CLEANUP Context=%s Prefixes=PDA_V1_,PDA_M4_ DeletedCurrent=%d DeletedLegacy=%d Result=PASS",
                  context,
                  deleted_current,
                  deleted_legacy);
   }

   g_uiPanelCreated = false;
   g_uiAbismoSegments = 0;
   g_uiLayoutSnapshotValid = false;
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
      const bool exported = ExportClosedTradesCSV();
      ObjectSetString(0, sparam, OBJPROP_TEXT, exported ? "CSV EXPORTADO" : "SEM TRADES");
      ChartRedraw(0);
      return;
   }

   if(sparam == PDAUIName("BTN_CACHE"))
   {
      ObjectSetInteger(0, sparam, OBJPROP_STATE, false);
      ObjectSetInteger(0, sparam, OBJPROP_SELECTED, false);
      ClearPanelCache();
      return;
   }

   if(sparam == PDAUIName("BTN_LINE"))
   {
      SetAbismoVisibility(!g_uiRuntimeShowAbismo);
      ObjectSetInteger(0, sparam, OBJPROP_STATE, false);
      ObjectSetString(0, sparam, OBJPROP_TEXT, g_uiRuntimeShowAbismo ? "OCULTAR PDA" : "MOSTRAR PDA");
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
      g_userEntryPause = !g_userEntryPause;
      PersistUserPauseState();
      ObjectSetInteger(0, sparam, OBJPROP_STATE, false);
      ObjectSetString(0, sparam, OBJPROP_TEXT, g_userEntryPause ? "RETOMAR" : "PAUSAR ENTRADAS");
      PrintFormat("PDA_UI_ACTION Action=%s NewEntriesAllowed=%s",
                  g_userEntryPause ? "USER_PAUSE" : "USER_RESUME",
                  g_userEntryPause ? "false" : "true");
      UpdateOfficialPanel(true);
      return;
   }

   if(sparam == PDAUIName("BTN_CLOSE"))
   {
      ObjectSetInteger(0, sparam, OBJPROP_STATE, false);

      if(!g_mgr.active)
      {
         Print("PDA_UI_ACTION Action=USER_CLOSE Result=IGNORED Reason=NO_MANAGED_POSITION");
         return;
      }

      const datetime now = TimeCurrent();
      if(!g_userCloseConfirmArmed || now <= 0 || now > g_userCloseConfirmUntil)
      {
         g_userCloseConfirmArmed = true;
         g_userCloseConfirmUntil = now + 5;
         ObjectSetString(0, sparam, OBJPROP_TEXT, "CONFIRMAR FECHAMENTO");
         PrintFormat("PDA_UI_ACTION Action=USER_CLOSE_CONFIRM_ARMED PositionID=%I64u WindowSeconds=5",
                     g_mgr.positionIdentifier);
         return;
      }

      g_userCloseConfirmArmed = false;
      ObjectSetString(0, sparam, OBJPROP_TEXT, "FECHAR POSICAO");
      g_mgr.closePurpose = MGR_CLOSE_USER_PANEL;
      g_mgr.state = MGR_CLOSE_PENDING;
      PersistManagerState();
      PrintFormat("PDA_UI_ACTION Action=USER_CLOSE_CONFIRMED PositionID=%I64u",
                  g_mgr.positionIdentifier);
      AttemptManagerControlledClose("USER_PANEL_CLOSE");
      UpdateOfficialPanel(true);
      return;
   }
}


//+------------------------------------------------------------------+
//| Expert initialization                                           |
//+------------------------------------------------------------------+
int OnInit()
{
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

   if((TakeProfitMode == PDA_TP_SERVER_R || TakeProfitMode == PDA_TP_HYBRID) &&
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

   if(TakeProfitMode == PDA_TP_FIXED_PIPS &&
      (FixedTakeProfitDistance <= 0.0 || !MathIsValidNumber(FixedTakeProfitDistance)))
   {
      PrintFormat("PDA_TP_INIT_FAILED TPMode=FIXED_DISTANCE FixedTakeProfitDistance=%.4f",
                  FixedTakeProfitDistance);
      if(g_stopATRHandle != INVALID_HANDLE) IndicatorRelease(g_stopATRHandle);
      g_stopATRHandle = INVALID_HANDLE;
      return INIT_FAILED;
   }

   if(TakeProfitMode == PDA_TP_NET_TARGET)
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

   if(TakeProfitMode == PDA_TP_NET_MONEY)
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

   if(TakeProfitMode == PDA_TP_HYBRID)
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

   if(TakeProfitMode == PDA_TP_DISABLED &&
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

   Print("PDA_PRODUCT Name=PDA_XAUUSD_M5_v2 Edition=OFFICIAL_V2 Version=2.000 Owner=Luiz_Zanon Baseline=PDA_XAUUSD_M5_v1_1.201 CooldownSemantics=CONFIRMED_ENTRY");

   // Sem este bloco nao da para saber, lendo o log, se um mecanismo v2
   // estava ligado durante a sessao.
   PrintFormat("PDA_V2_CONFIG Invalidation=%s Mode=%s ConfirmBars=%d Catastrophic=%s Multiple=%.2f TimeStop=%s Hours=%.2f Action=%s",
               EnableInvalidationExit ? "ON" : "OFF",
               EnumToString(InvalidationMode),
               InvalidationConfirmBars,
               EnableCatastrophicStop ? "ON" : "OFF",
               CatastrophicStopMultiple,
               EnableTimeStop ? "ON" : "OFF",
               TimeStopHours,
               EnumToString(TimeStopAction));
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
   PrintFormat("PDA_STOP_MODEL Mode=%s FixedStopDistance=%.3f ATRPeriod=%d ATRMultiplier=%.3f AllowUserSLOverride=%s",
               StopModeToString(StopLossMode),
               FixedStopDistance,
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
   PrintFormat("PDA_PREFLIGHT_CONFIG Magic=%I64u Comment=%s IntentLifetime=PROCESSING_BAR Filling=AUTO_BY_SYMBOL PreviewDeviationPoints=%I64u Execution=%s Instrument=XAUUSD",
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

   if(accepted)
   {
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
         if(utc_hour < 7) session_tag = "ASIA";
         else if(utc_hour < 13) session_tag = "LONDON";
         else if(utc_hour < 16) session_tag = "OVERLAP";
         else if(utc_hour < 21) session_tag = "NEW_YORK";
         else session_tag = "ROLLOVER";
      }
      PrintFormat("PDA_SESSION_CONTEXT SignalBar=%s BrokerHour=%d UTCHour=%d SessionTag=%s",
                  TimeToString(signal_event.signalBarTime, TIME_DATE|TIME_MINUTES),
                  broker_hour, utc_hour, session_tag);
      DrawAcceptedSignal(core, signal_event);
      UpdateOfficialPanel(true);
      PDAGateSnapshot gate;
      if(EvaluateOperationalGates(core, signal_event, gate))
      {
         PDAExitGeometrySnapshot exit_geometry;
         PDARiskSnapshot risk;
         if(ProcessExitGeometryAndRisk(core, signal_event, gate, exit_geometry, risk))
         {
            PDANetTargetCandidate net_candidate;
            if(ProcessCandidateNetTarget(signal_event, risk, net_candidate))
            {
               if(!ProcessIntentPreflightAndExecution(core, signal_event, gate, exit_geometry, risk, net_candidate))
                  PrintFormat("PDA_COOLDOWN_NO_COMMIT SignalBar=%s Stage=PREFLIGHT_OR_EXECUTION CooldownCommitted=false LastExecutedEntryBar=%s",
                              TimeToString(signal_event.signalBarTime, TIME_DATE|TIME_MINUTES),
                              g_lastExecutedEntryBarTime > 0 ? TimeToString(g_lastExecutedEntryBarTime, TIME_DATE|TIME_MINUTES) : "NONE");
            }
            else
               PrintFormat("PDA_COOLDOWN_NO_COMMIT SignalBar=%s Stage=NET_TARGET_CANDIDATE CooldownCommitted=false LastExecutedEntryBar=%s",
                           TimeToString(signal_event.signalBarTime, TIME_DATE|TIME_MINUTES),
                           g_lastExecutedEntryBarTime > 0 ? TimeToString(g_lastExecutedEntryBarTime, TIME_DATE|TIME_MINUTES) : "NONE");
         }
         else
            PrintFormat("PDA_COOLDOWN_NO_COMMIT SignalBar=%s Stage=EXIT_GEOMETRY_OR_RISK CooldownCommitted=false LastExecutedEntryBar=%s",
                        TimeToString(signal_event.signalBarTime, TIME_DATE|TIME_MINUTES),
                        g_lastExecutedEntryBarTime > 0 ? TimeToString(g_lastExecutedEntryBarTime, TIME_DATE|TIME_MINUTES) : "NONE");
      }
      else
         PrintFormat("PDA_COOLDOWN_NO_COMMIT SignalBar=%s Stage=OPERATIONAL_GATE Reason=%s CooldownCommitted=false LastExecutedEntryBar=%s",
                     TimeToString(signal_event.signalBarTime, TIME_DATE|TIME_MINUTES),
                     GateResultToString(gate.primaryBlockReason),
                     g_lastExecutedEntryBarTime > 0 ? TimeToString(g_lastExecutedEntryBarTime, TIME_DATE|TIME_MINUTES) : "NONE");
   }
}

//+------------------------------------------------------------------+
//| Timer: heartbeat/UI housekeeping                                |
//+------------------------------------------------------------------+
void OnTimer()
{
   ServiceInstanceGuard();
   RefreshDailyPnL(false);
   UpdateOfficialPanel(false);
   TryValidatePulsoEquivalence();

   if(g_userCloseConfirmArmed)
   {
      const datetime now = TimeCurrent();
      if(now > g_userCloseConfirmUntil)
      {
         g_userCloseConfirmArmed = false;
         const string close_btn = PDAUIName("BTN_CLOSE");
         if(ObjectFind(0, close_btn) >= 0)
            ObjectSetString(0, close_btn, OBJPROP_TEXT, "FECHAR POSICAO");
      }
   }
}


//+------------------------------------------------------------------+
//| Expert deinitialization                                         |
//+------------------------------------------------------------------+
void OnDeinit(const int reason)
{
   if(g_mgr.active)
      PersistManagerState();

   PersistUserPauseState();
   PersistDailyTargetState();

   if(!MQLInfoInteger(MQL_TESTER))
      EventKillTimer();

   RestoreNativeTradeLevelsPreference();
   DetachPulsoVisual("DEINIT");
   CleanupOfficialVisuals("DEINIT");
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

   PrintFormat("PDA_CRITERIA_SUMMARY Heartbeats=%I64u FailTrend=%I64u FailSlope=%I64u FailVol=%I64u FailCandle=%I64u FailCrossSombra=%I64u Note=MAIOR_VALOR_E_O_GARGALO",
               g_heartbeats,
               g_critFailTrend, g_critFailSlope, g_critFailVol,
               g_critFailCandle, g_critFailCross);
   PrintFormat("PDA_V2_ACTION_SUMMARY TrailingArmed=%I64u TrailingMoves=%I64u TPCancels=%I64u InvalidationExits=%I64u CatastrophicExits=%I64u TimeStopExits=%I64u CSVExports=%I64u ClosedLogged=%d",
               g_trailingArmedCount, g_trailingMoves, g_trailingTPCancels,
               g_invalidationExits, g_catastrophicExits, g_timeStopExits,
               g_csvExports, g_closedLogCount);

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

   PrintFormat("PDA_VISUAL_SUMMARY BuyDrawn=%I64u SellDrawn=%I64u Warnings=%I64u AbismoSegments=%I64u AbismoWarnings=%I64u",
               g_visualBuyDrawn,
               g_visualSellDrawn,
               g_visualWarnings,
               g_uiAbismoSegments,
               g_uiAbismoWarnings);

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