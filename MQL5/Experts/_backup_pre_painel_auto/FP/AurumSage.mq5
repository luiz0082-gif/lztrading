//+------------------------------------------------------------------+
//|                                                  AurumSage.mq5   |
//|       AurumSage PRO — Adaptive M1/M5 Volume Profile Trader       |
//|    v1.80 — Continuação de tendência | Níveis HVN | Dominância    |
//+------------------------------------------------------------------+
#property copyright "AurumSage PRO"
#property version   "1.80"
#property strict

#include <Trade\Trade.mqh>
CTrade trade;

enum ENUM_PANEL_POS { PANEL_TOP_LEFT, PANEL_TOP_RIGHT, PANEL_BOTTOM_LEFT, PANEL_BOTTOM_RIGHT };

enum ENUM_DIST_MODE
{
   DIST_OFF    = 0, // Desligado
   DIST_MONEY  = 1, // Em dinheiro ($)
   DIST_POINTS = 2, // Em pontos
   DIST_ATR    = 3  // Múltiplo do ATR
};

// Índices dos contadores de diagnóstico
#define CNT_POSITION   0
#define CNT_PERMISSION 1
#define CNT_NOTREADY   2
#define CNT_SPREAD     3
#define CNT_SESSION    4
#define CNT_COOLDOWN   5
#define CNT_BACKOFF    6
#define CNT_FAR        7
#define CNT_DOM        8
#define CNT_CANDLE     9
#define CNT_OPENED     10
#define CNT_FAIL       11
#define CNT_CONT       12   // entradas de continuação abertas
#define CNT_NOTREND    13   // continuação: sem tendência/ADX
#define CNT_NOPULL     14   // continuação: tendência ok, sem pullback
#define CNT_SIZE       15

#define EA_NAME       "AurumSage"
#define EA_VERSION    "1.90"
#define TELE_BASE     "AurumSage"
#define CSV_TRADES    "trades.csv"
#define CSV_DECISIONS "decisions.csv"
#define CSV_MARKET    "market_state.csv"
#define CSV_ERRORS    "errors.csv"
#define CSV_DAILY     "daily_summary.csv"

#define FONT_UI    "Segoe UI"
#define FONT_UI_B  "Segoe UI Semibold"
#define FONT_MONO  "Consolas"

//==================================================================//
//                               INPUTS                              //
//==================================================================//
input group "═════════ GERAL ═════════"
input long     InpMagic         = 20260101;
input string   InpComment       = "AurumSage";
input int      InpDeviationPts  = 30;      // Slippage máximo (pontos)
input bool     InpDebugLog      = true;    // Diagnóstico periódico na aba Experts
input int      InpDebugLogSec   = 60;      // Intervalo do diagnóstico (s)

input group "═════════ FILTRO DE SESSÃO (hora do servidor) ═════════"
input bool     InpUseSession    = true;
input int      InpSessionStart  = 8;
input int      InpSessionEnd    = 22;

//------------------------------------------------------------------//
//  LUCRO                                                            //
//------------------------------------------------------------------//
input group "═════════ LUCRO ▸ TAKE PROFIT ═════════"
input ENUM_DIST_MODE InpTPMode          = DIST_MONEY; // Modo do Take Profit
input double   InpTakeProfitMoney       = 20.0;       // TP em $ (modo dinheiro)
input double   InpTakeProfitPoints      = 300;        // TP em pontos (modo pontos)
input double   InpTakeProfitATR         = 2.0;        // TP em múltiplos do ATR (modo ATR)

input group "═════════ LUCRO ▸ METAS ═════════"
input double   InpTargetPerTrade = 15.0;   // Fecha a posição ao atingir +$ (0 = desliga)
input double   InpDailyTarget    = 100.0;  // Meta diária em $ (0 = desliga)

input group "═════════ LUCRO ▸ TRAILING (protege ganho) ═════════"
input bool     InpUseTrailing    = true;
input double   InpTrailStart     = 10.0;   // Começa a acompanhar com +$
input double   InpTrailDistance  = 5.0;    // Distância do preço em $
input double   InpTrailStep      = 2.0;    // Passo mínimo de ajuste em $

//------------------------------------------------------------------//
//  RISCO                                                            //
//------------------------------------------------------------------//
input group "═════════ RISCO ▸ STOP LOSS ═════════"
input ENUM_DIST_MODE InpSLMode          = DIST_MONEY; // Modo do Stop Loss
input double   InpStopLossMoney         = 20.0;       // SL em $ (modo dinheiro)
input double   InpStopLossPoints        = 300;        // SL em pontos (modo pontos)
input double   InpStopLossATR           = 1.5;        // SL em múltiplos do ATR (modo ATR)

input group "═════════ RISCO ▸ POSIÇÃO E LIMITES ═════════"
input double   InpLots           = 0.01;   // Lote fixo
input double   InpDailyMaxLoss   = 50.0;   // Perda máx. no dia em $ (0 = desliga). Fecha tudo e para
input int      InpMaxSpreadPts   = 35;     // Spread máximo (pontos)
input bool     InpUseAdaptiveSpread = true;// Aceita spread maior se ATR/divisor comportar
input int      InpSpreadATRDivisor  = 6;

input group "═════════ ESTRATÉGIA M1 ═════════"
input int      InpM1Lookback     = 240;
input double   InpM1BinAtrMult   = 0.5;
input int      InpM1TolerancePts = 15;     // Tolerância mínima em pontos
input double   InpM1TolATRMult   = 0.45;   // Tolerância = max(pontos, ATR x isto) (v1.90: era 0.30)
input double   InpM1MinDominance = 0.10;   // Fluxo mínimo p/ gatilho (v1.90: era 0.15)
input int      InpM1CooldownSec  = 60;
input int      InpM1AtrPeriod    = 14;

input group "═════════ ESTRATÉGIA M5 ═════════"
input int      InpM5Lookback     = 288;
input double   InpM5BinAtrMult   = 0.7;
input int      InpM5TolerancePts = 30;     // Tolerância mínima em pontos
input double   InpM5TolATRMult   = 0.45;   // Tolerância = max(pontos, ATR x isto) (v1.90: era 0.30)
input double   InpM5MinDominance = 0.12;   // Fluxo mínimo p/ gatilho (v1.90: era 0.20)
input int      InpM5CooldownSec  = 180;
input int      InpM5AtrPeriod    = 14;

input group "═════════ ESTRATÉGIA ▸ CONTINUAÇÃO DE TENDÊNCIA (v1.80) ═════════"
input bool     InpUseContinuation  = true;    // Entra a favor da tendência quando o preço está fora dos níveis
input double   InpContMinADX       = 18.0;    // ADX mínimo (0 = usa o limite de tendência abaixo)
input double   InpContPullbackATR  = 1.0;     // Distância máx. do preço à EMA rápida (x ATR) — evita comprar esticado
input double   InpContMinDom       = 0.05;    // Dominância recente mínima a favor
input int      InpDomRecentBars    = 12;      // Barras para medir a dominância recente
input double   InpContSLATR        = 1.2;     // Stop da continuação (x ATR)
input double   InpContTPATR        = 2.0;     // Alvo da continuação (x ATR)

input group "═════════ GATILHO ▸ FLUXO RECENTE (v1.90) ═════════"
input bool     InpUseRecentFlow    = true;    // Gatilho valida pelo fluxo das últimas barras OU pela dominância do perfil (o que for mais forte)
input int      InpMaxTradesPerDay  = 40;      // Máx. operações por dia (0 = desliga)

input group "═════════ ESTRATÉGIA ▸ NÍVEIS EXTRAS (v1.80) ═════════"
input bool     InpUseHVNLevels     = true;    // Também reage nos nós de alto volume (HVN) próximos do preço
input int      InpHVNLevelsMax     = 6;       // Quantos HVNs considerar

input group "═════════ ANÁLISE DE MERCADO (v1.73) ═════════"
input int      InpEMAFast           = 20;
input int      InpEMASlow           = 50;
input int      InpADXPeriod         = 14;
input double   InpADXTrendThreshold = 25.0;
input int      InpSwingLookback     = 5;
input int      InpStructureLookback = 100;

input group "═════════ MARCAÇÕES ═════════"
input bool     InpShowVP         = true;
input bool     InpShowHVN        = true;
input double   InpHVNThreshold   = 1.5;
input int      InpMaxHVN         = 5;
input int      InpLabelBarOffset = 30;
input bool     InpShowDomTag     = true;
input int      InpDomTagBar      = 3;
input bool     InpShowTrappedTag = true;

input group "═════════ PAINEL ═════════"
input bool           InpShowPanel = true;
input ENUM_PANEL_POS InpPanelPos  = PANEL_TOP_LEFT;
input int            InpPanelX    = 16;
input int            InpPanelY    = 24;

input group "═════════ TELEMETRIA ═════════"
input bool     InpTelemetry           = true;
input bool     InpTelemetryMarket     = true;
input int      InpMarketSnapSec       = 60;
input bool     InpTelemetryVerbose    = false;
input int      InpBlockLogThrottleSec = 30;
input bool     InpRotateCSVDaily      = true;
input int      InpMaxCSVSizeMB        = 100;

input group "═════════ DESIGN SYSTEM ═════════"
input color  CLR_BG       = C'13,17,23';
input color  CLR_CARD_ALT = C'8,10,14';
input color  CLR_CARD     = C'24,28,36';
input color  CLR_LINE     = C'45,50,60';
input color  CLR_TXT      = C'230,235,245';
input color  CLR_MUTED    = C'120,130,145';
input color  CLR_UP       = C'80,220,120';
input color  CLR_DOWN     = C'255,80,80';
input color  CLR_WARN     = C'255,200,60';
input color  InpPanelAccent = C'80,200,255';

//==================================================================//
//                            ESTRUTURAS                             //
//==================================================================//
struct VPBin { double priceLow, priceHigh, volume, buyVolume, sellVolume, buyPL, sellPL; };

struct SignalContext
{
   double bid, ask, spread_points, spread_price, atr, atr_points;
   long   volume;
   double candle_open, candle_high, candle_low, candle_close;
   double candle_body, candle_range, upper_wick, lower_wick;
   string trend_state, market_state, volatility_state;
   double liquidity_high, liquidity_low, liquidity_distance, zone_high, zone_low;
   string zone_type;
   double channel_high, channel_low, channel_slope;
   string structure_state, bos_state, choch_state, sweep_state, rejection_state, price_action_signal;
   string signal;
   int    signal_strength;
   string entry_reason, filter_trend, filter_spread, filter_session, filter_news;
   string filter_volatility, filter_risk, filter_daily_goal, filter_trading_time;
   string decision, block_reason;
   double poc, vah, val, dominance;
};

struct PositionTracker
{
   ulong    ticket;
   datetime openTime;
   double   entry_price, lots;
   bool     isBuy;
   double   sl_at_open, tp_at_open, mae, mfe;
   SignalContext ctx_entry;
};

//==================================================================//
//                              GLOBAIS                              //
//==================================================================//
string   PFX = "AS_";

// --- Handles Assíncronos de Indicadores ---
int h_ema_fast = INVALID_HANDLE;
int h_ema_slow = INVALID_HANDLE;
int h_adx      = INVALID_HANDLE;
int h_atr_m1   = INVALID_HANDLE;
int h_atr_m5   = INVALID_HANDLE;

// --- Variáveis de Performance Globais (Sem HistorySelect bloqueante) ---
double   g_dayStartBalance = 0.0;
double   g_dayStartEquity  = 0.0;
double   g_dayPeakEquity   = 0.0;
datetime g_lastDay = 0;
bool     g_dailyHit = false;

double   g_dailyAccumulatedProfit = 0.0;
double   g_dailyGrossProfit       = 0.0;
double   g_dailyGrossLoss         = 0.0;
int      g_dailyTrades = 0, g_dailyWins = 0, g_dailyLosses = 0;

datetime g_lastTradeM1 = 0, g_lastTradeM5 = 0;
datetime g_nextTryTime = 0;          // backoff após falha de envio
bool     g_dailyLossHit = false;     // limite de perda diária atingido

// Diagnóstico de entradas
long     g_cnt[CNT_SIZE];
datetime g_lastDiag = 0;
double   g_distLevelPts = 0.0, g_tolPts = 0.0;
string   g_lastBlock = "";

// Contexto de mercado em cache (1x por segundo)
SignalContext g_ctxBase;
datetime      g_ctxBaseTime = 0;

VPBin    g_bins[];
double   g_poc = 0.0, g_vah = 0.0, g_val = 0.0, g_dom = 0.0;
double   g_trappedSellPL = 0.0, g_trappedSellPrice = 0.0;
double   g_trappedBuyPL  = 0.0, g_trappedBuyPrice  = 0.0;
double   g_atr = 0.0;
double   g_hvn[];                      // HVNs (preço médio do bin)
double   g_domRecent = 0.0;            // dominância das últimas N barras
double   g_domTrig   = 0.0;            // dominância usada no GATILHO (v1.90)
string   g_contWhy   = "";             // por que a continuação não entrou (diagnóstico)
double   g_emaF = 0.0, g_emaS = 0.0, g_adx = 0.0;
datetime g_cacheTime = 0;

int      hTrades       = INVALID_HANDLE;
int      hDecisions    = INVALID_HANDLE;
int      hMarket       = INVALID_HANDLE;
int      hErrors       = INVALID_HANDLE;
int      hDaily        = INVALID_HANDLE;
datetime g_lastSnap    = 0;
datetime g_lastDecisionLogTime = 0;

PositionTracker g_trackers[];

bool gUIEnabled = true;
bool gPanelMinimized = false;
bool gPanelForceRedraw = false;

string   g_lastDecisionState   = "";
string   g_lastRotatedDay = "";
string   g_lastMarkSig = "";

const string HDR_TRADES = "timestamp,timestamp_ms,symbol,timeframe,magic_number,ea_name,ea_version,event_type,ticket,position_id,order_ticket,bid,ask,spread_points,spread_price,atr,atr_points,volume,candle_open,candle_high,candle_low,candle_close,candle_body,candle_range,upper_wick,lower_wick,trend_state,market_state,volatility_state,liquidity_high,liquidity_low,liquidity_distance,zone_high,zone_low,zone_type,channel_high,channel_low,channel_slope,structure_state,bos_state,choch_state,sweep_state,rejection_state,price_action_signal,signal,signal_strength,entry_reason,filter_trend,filter_spread,filter_session,filter_news,filter_volatility,filter_risk,filter_daily_goal,filter_trading_time,decision,block_reason,direction,entry_price,lot_size,sl_price,tp_price,sl_points,tp_points,risk_money,risk_percent,rr_ratio,trailing_enabled,trailing_distance,break_even_enabled,break_even_price,current_sl,current_tp,exit_price,exit_reason,profit_money,profit_points,profit_percent,commission,swap,spread_cost,net_profit,duration_seconds,mae,mfe,balance,equity,free_margin,margin_level,daily_start_balance,daily_profit,daily_profit_percent,daily_drawdown,daily_trades,winning_trades,losing_trades,current_drawdown";
const string HDR_DECISIONS = "timestamp,timestamp_ms,symbol,timeframe,magic_number,ea_name,ea_version,event_type,ticket,signal,signal_strength,entry_reason,filter_trend,filter_spread,filter_session,filter_news,filter_volatility,filter_risk,filter_daily_goal,filter_trading_time,decision,block_reason,bid,ask,spread_points,atr,atr_points,volume,trend_state,market_state,volatility_state,structure_state,zone_type,liquidity_high,liquidity_low,liquidity_distance,poc,vah,val,dominance";
const string HDR_MARKET = "timestamp,symbol,timeframe,bid,ask,spread_points,spread_price,atr,atr_points,volume,trend,volatility,liquidity_high,liquidity_low,structure,zone_high,zone_low,zone_type,channel_high,channel_low,channel_slope";
const string HDR_ERRORS = "timestamp,symbol,error_code,error_description,function,severity,context";
const string HDR_DAILY = "date,starting_balance,ending_balance,gross_profit,gross_loss,net_profit,trades,wins,losses,win_rate,profit_factor,max_drawdown";

const int PW = 380;

//==================================================================//
//                              INIT                                 //
//==================================================================//
int OnInit()
{
   trade.SetExpertMagicNumber(InpMagic);
   trade.SetTypeFillingBySymbol(_Symbol);
   trade.SetDeviationInPoints(InpDeviationPts);
   trade.SetAsyncMode(false);
   trade.SetMarginMode();

   // Carregamento Seguro e Único de Indicadores
   h_ema_fast = iMA(_Symbol, PERIOD_CURRENT, InpEMAFast, 0, MODE_EMA, PRICE_CLOSE);
   h_ema_slow = iMA(_Symbol, PERIOD_CURRENT, InpEMASlow, 0, MODE_EMA, PRICE_CLOSE);
   h_adx      = iADX(_Symbol, PERIOD_CURRENT, InpADXPeriod);
   h_atr_m1   = iATR(_Symbol, PERIOD_M1, InpM1AtrPeriod);
   h_atr_m5   = iATR(_Symbol, PERIOD_M5, InpM5AtrPeriod);

   if(h_ema_fast == INVALID_HANDLE || h_ema_slow == INVALID_HANDLE || h_adx == INVALID_HANDLE || h_atr_m1 == INVALID_HANDLE || h_atr_m5 == INVALID_HANDLE)
   {
      PrintFormat("Erro: Falha ao carregar indicadores (Fast:%d Slow:%d ADX:%d ATR1:%d ATR5:%d)", h_ema_fast, h_ema_slow, h_adx, h_atr_m1, h_atr_m5);
      return(INIT_FAILED);
   }

   g_dayStartBalance = AccountInfoDouble(ACCOUNT_BALANCE);
   g_dayStartEquity  = AccountInfoDouble(ACCOUNT_EQUITY);
   g_dayPeakEquity   = g_dayStartEquity;
   g_lastDay         = DayStart();
   ArrayInitialize(g_cnt, 0);

   ENUM_TIMEFRAMES ptf = (ENUM_TIMEFRAMES)Period();
   if(ptf != PERIOD_M1 && ptf != PERIOD_M5)
      PrintFormat("AVISO AurumSage: o EA só opera em gráficos M1 ou M5 (atual: %s). Nenhuma ordem será aberta.", EnumToString(ptf));
   if(!TerminalInfoInteger(TERMINAL_TRADE_ALLOWED))
      Print("AVISO AurumSage: AutoTrading está DESLIGADO no terminal (botão Algo Trading).");
   if(!MQLInfoInteger(MQL_TRADE_ALLOWED))
      Print("AVISO AurumSage: negociação algorítmica não permitida para este EA (aba Comum > Permitir Algo Trading).");

   {
      string br = TradeBlockReason();
      if(br != "") PrintFormat("AVISO AurumSage: NEGOCIAÇÃO BLOQUEADA - %s", br);
   }

   SyncDailyPerformance(); // Sincroniza PnL do dia apenas na inicialização

   if(InpTelemetry) TelemetryInit();
   if(InpShowPanel) { gPanelForceRedraw = true; UpdatePanel(); }

   EventSetTimer(1);

   PrintFormat("AurumSage PRO v%s | TF=%s | Telemetria=%s | Spread máx=%dpt%s",
               EA_VERSION, EnumToString((ENUM_TIMEFRAMES)Period()),
               InpTelemetry ? "ON" : "OFF", InpMaxSpreadPts,
               InpUseAdaptiveSpread ? " (adaptativo ON)" : "");
   return(INIT_SUCCEEDED);
}

void OnDeinit(const int reason)
{
   EventKillTimer();
   
   // Libertação estrita de memória (Evita Memory Leaks e Handles mortos no terminal)
   if(h_ema_fast != INVALID_HANDLE) IndicatorRelease(h_ema_fast);
   if(h_ema_slow != INVALID_HANDLE) IndicatorRelease(h_ema_slow);
   if(h_adx != INVALID_HANDLE)      IndicatorRelease(h_adx);
   if(h_atr_m1 != INVALID_HANDLE)   IndicatorRelease(h_atr_m1);
   if(h_atr_m5 != INVALID_HANDLE)   IndicatorRelease(h_atr_m5);

   if(InpTelemetry)
   {
      WriteDailySummary(reason);
      TelemetryClose();
   }
   ObjectsDeleteAll(0, PFX);
}

//==================================================================//
//                             TICK & TIMER                          //
//==================================================================//
void OnTick()
{
   ResetDayIfNeeded();
   double eq = AccountInfoDouble(ACCOUNT_EQUITY);
   if(eq > g_dayPeakEquity) g_dayPeakEquity = eq;

   // Cache do perfil ANTES das estratégias (antes rodava depois -> 1º tick sem dados)
   bool newSec = (TimeCurrent() != g_cacheTime);
   if(newSec)
   {
      RefreshProfileCache();
      g_cacheTime = TimeCurrent();
   }

   if(!g_dailyHit && !g_dailyLossHit)
   {
      CheckPerTradeTarget();
      if(InpUseTrailing) ManageTrailing();
      CheckDailyTarget();
      CheckDailyLoss();

      if(!g_dailyHit && !g_dailyLossHit)
      {
         ENUM_TIMEFRAMES tf = (ENUM_TIMEFRAMES)Period();
         if(tf == PERIOD_M1)      StrategyM1();
         else if(tf == PERIOD_M5) StrategyM5();
      }
   }

   if(InpTelemetry) UpdateTrackers();

   // Desenho limitado a 1x por segundo (antes recriava objetos a cada tick)
   if(newSec)
   {
      if(InpShowVP) DrawVolumeProfileMarkings();
      if(InpShowDomTag) DrawDominanceTag();
      if(InpShowTrappedTag) DrawTrappedTag();
      PrintDiagnostics();
   }
   DrawPositionMarkings();
}

void OnTimer()
{
   if(InpShowPanel) UpdatePanel();
   if(!InpTelemetry || !InpTelemetryMarket) return;
   if(TimeCurrent() - g_lastSnap < InpMarketSnapSec) return;
   g_lastSnap = TimeCurrent();
   LogMarketSnapshot();
}

//==================================================================//
//                        ASSÍNCRONO: TRANSAÇÕES                     //
//==================================================================//
void OnTradeTransaction(const MqlTradeTransaction &trans, const MqlTradeRequest &request, const MqlTradeResult &result)
{
   // Captura os deals em tempo real para não iterar histórico no UI
   if(trans.type != TRADE_TRANSACTION_DEAL_ADD) return;

   ulong ticket = trans.deal;
   if(!HistoryDealSelect(ticket)) return;
   if(HistoryDealGetInteger(ticket, DEAL_MAGIC) != InpMagic) return;
   if(HistoryDealGetString(ticket, DEAL_SYMBOL) != _Symbol) return;

   long entry = HistoryDealGetInteger(ticket, DEAL_ENTRY);

   // Comissão cobrada na ENTRADA também conta no resultado do dia
   if(entry == DEAL_ENTRY_IN)
   {
      double c = HistoryDealGetDouble(ticket, DEAL_COMMISSION);
      if(c < 0.0)
      {
         g_dailyAccumulatedProfit += c;
         g_dailyGrossLoss         += MathAbs(c);
      }
      return;
   }

   if(entry == DEAL_ENTRY_OUT)
   {
      double profit = HistoryDealGetDouble(ticket, DEAL_PROFIT)
                    + HistoryDealGetDouble(ticket, DEAL_SWAP)
                    + HistoryDealGetDouble(ticket, DEAL_COMMISSION);

      g_dailyAccumulatedProfit += profit;
      g_dailyTrades++;
      if(profit >= 0) { g_dailyWins++;   g_dailyGrossProfit += profit; }
      else            { g_dailyLosses++; g_dailyGrossLoss   += MathAbs(profit); }

      CheckDailyTarget();
      CheckDailyLoss();
      if(InpTelemetry) LogExitFromDeal(ticket);
   }
}

void OnChartEvent(const int id, const long &lparam, const double &dparam, const string &sparam)
{
   if(id == CHARTEVENT_OBJECT_CLICK && sparam == PFX + "BTN_TOGGLE")
   {
      gPanelMinimized = !gPanelMinimized;
      ObjectsDeleteAll(0, PFX);
      gPanelForceRedraw = true;
      UpdatePanel();
      ChartRedraw(0);
   }
}

datetime DayStart()
{
   MqlDateTime d; TimeToStruct(TimeCurrent(), d);
   d.hour = 0; d.min = 0; d.sec = 0;
   return StructToTime(d);
}

//==================================================================//
//               SINC. ESTADO DO DIA (Apenas na Inicialização)       //
//==================================================================//
void SyncDailyPerformance()
{
   g_dailyAccumulatedProfit = 0.0;
   g_dailyGrossProfit = 0.0;
   g_dailyGrossLoss = 0.0;
   g_dailyTrades = 0; g_dailyWins = 0; g_dailyLosses = 0;
   
   datetime todayStart = DayStart();   // iTime(D1) pode vir 0 no OnInit e somaria o histórico inteiro
   if(HistorySelect(todayStart, TimeCurrent()))
   {
      int deals = HistoryDealsTotal();
      for(int i = 0; i < deals; i++)
      {
         ulong dt = HistoryDealGetTicket(i); if(dt == 0) continue;
         if(HistoryDealGetInteger(dt, DEAL_MAGIC) != InpMagic) continue;
         if(HistoryDealGetString(dt, DEAL_SYMBOL) != _Symbol) continue;
         long en = HistoryDealGetInteger(dt, DEAL_ENTRY);
         if(en == DEAL_ENTRY_IN)
         {
            double ec = HistoryDealGetDouble(dt, DEAL_COMMISSION);
            if(ec < 0.0) { g_dailyAccumulatedProfit += ec; g_dailyGrossLoss += MathAbs(ec); }
            continue;
         }
         if(en != DEAL_ENTRY_OUT) continue;
         
         double p = HistoryDealGetDouble(dt, DEAL_PROFIT)
                  + HistoryDealGetDouble(dt, DEAL_SWAP)
                  + HistoryDealGetDouble(dt, DEAL_COMMISSION);
         g_dailyAccumulatedProfit += p;
         g_dailyTrades++;
         if(p >= 0) { g_dailyWins++; g_dailyGrossProfit += p; } 
         else { g_dailyLosses++; g_dailyGrossLoss += MathAbs(p); }
      }
   }
}

//==================================================================//
//                     TELEMETRIA — HELPERS                          //
//==================================================================//
string TelePath(string file) { return TELE_BASE + "\\" + file; }

string San(string s)
{
   StringReplace(s, ",", ";"); StringReplace(s, "\"", "'");
   StringReplace(s, "\n", " "); StringReplace(s, "\r", " ");
   return s;
}

bool OpenCSV(int &h, string file, string header)
{
   string path = TelePath(file);
   if(FileIsExist(path))
   {
      h = FileOpen(path, FILE_READ|FILE_WRITE|FILE_TXT|FILE_ANSI|FILE_SHARE_READ);
      if(h != INVALID_HANDLE) FileSeek(h, 0, SEEK_END);
   }
   else
   {
      h = FileOpen(path, FILE_WRITE|FILE_TXT|FILE_ANSI|FILE_SHARE_READ);
      if(h != INVALID_HANDLE) { FileWriteString(h, header + "\r\n"); FileFlush(h); }
   }
   return h != INVALID_HANDLE;
}

void RotateCSVsIfNewDay()
{
   if(!InpRotateCSVDaily || !InpTelemetry) return;
   MqlDateTime dt; TimeToStruct(TimeCurrent(), dt);
   string today = StringFormat("%04d%02d%02d", dt.year, dt.mon, dt.day);
   if(today == g_lastRotatedDay) return;
   if(g_lastRotatedDay == "") { g_lastRotatedDay = today; return; }

   string files[] = { CSV_TRADES, CSV_DECISIONS, CSV_MARKET, CSV_ERRORS, CSV_DAILY };

   // Limpeza Explícita para evitar Dangling Pointers
   if(hTrades != INVALID_HANDLE)    { FileClose(hTrades); hTrades = INVALID_HANDLE; }
   if(hDecisions != INVALID_HANDLE) { FileClose(hDecisions); hDecisions = INVALID_HANDLE; }
   if(hMarket != INVALID_HANDLE)    { FileClose(hMarket); hMarket = INVALID_HANDLE; }
   if(hErrors != INVALID_HANDLE)    { FileClose(hErrors); hErrors = INVALID_HANDLE; }
   if(hDaily != INVALID_HANDLE)     { FileClose(hDaily); hDaily = INVALID_HANDLE; }

   for(int k = 0; k < 5; k++)
   {
      string path = TelePath(files[k]);
      if(!FileIsExist(path)) continue;
      long sz = FileGetInteger(path, FILE_SIZE);
      if(sz < (long)InpMaxCSVSizeMB * 1024 * 1024) continue;
      string rotated = files[k] + "." + g_lastRotatedDay + ".bak";
      FileMove(path, 0, TelePath(rotated), FILE_REWRITE);
   }

   TelemetryInit();
   g_lastRotatedDay = today;
}

void TelemetryInit()
{
   ResetLastError();
   FolderCreate(TELE_BASE, 0);
   OpenCSV(hTrades,    CSV_TRADES,    HDR_TRADES);
   OpenCSV(hDecisions, CSV_DECISIONS, HDR_DECISIONS);
   OpenCSV(hMarket,    CSV_MARKET,    HDR_MARKET);
   OpenCSV(hErrors,    CSV_ERRORS,    HDR_ERRORS);
   OpenCSV(hDaily,     CSV_DAILY,     HDR_DAILY);
}

void TelemetryClose()
{
   if(hTrades    != INVALID_HANDLE) FileClose(hTrades);
   if(hDecisions != INVALID_HANDLE) FileClose(hDecisions);
   if(hMarket    != INVALID_HANDLE) FileClose(hMarket);
   if(hErrors    != INVALID_HANDLE) FileClose(hErrors);
   if(hDaily     != INVALID_HANDLE) FileClose(hDaily);
   hTrades = hDecisions = hMarket = hErrors = hDaily = INVALID_HANDLE;
}

void CSVLine(int h, string line, bool flush = false)
{
   if(h == INVALID_HANDLE) return;
   FileWriteString(h, line + "\r\n");
   if(flush) FileFlush(h);
}

string TS() { return TimeToString(TimeCurrent(), TIME_DATE|TIME_SECONDS); }
string TSms()
{
   MqlDateTime dt; TimeToStruct(TimeCurrent(), dt);
   return StringFormat("%04d-%02d-%02d %02d:%02d:%02d.000", dt.year, dt.mon, dt.day, dt.hour, dt.min, dt.sec);
}

//==================================================================//
//                       ANÁLISE DE MERCADO                          //
//==================================================================//
double GetEMA(int handle)
{
   if(handle == INVALID_HANDLE) return 0.0;
   double buf[]; ArraySetAsSeries(buf, true);
   if(CopyBuffer(handle, 0, 0, 1, buf) < 1) return 0.0;
   return buf[0];
}

double GetADX()
{
   if(h_adx == INVALID_HANDLE) return 0.0;
   double buf[]; ArraySetAsSeries(buf, true);
   if(CopyBuffer(h_adx, 0, 0, 1, buf) < 1) return 0.0;
   return buf[0];
}

double GetATR(ENUM_TIMEFRAMES tf)
{
   int handle = (tf == PERIOD_M1) ? h_atr_m1 : h_atr_m5;
   if(handle == INVALID_HANDLE) return 0.0;
   double buf[]; ArraySetAsSeries(buf, true);
   if(CopyBuffer(handle, 0, 0, 1, buf) < 1) return 0.0;
   return buf[0];
}

string ComputeTrendState()
{
   double emaF = GetEMA(h_ema_fast);
   double emaS = GetEMA(h_ema_slow);
   if(emaF <= 0 || emaS <= 0) return "NA";
   double price = (SymbolInfoDouble(_Symbol,SYMBOL_BID)+SymbolInfoDouble(_Symbol,SYMBOL_ASK))/2.0;
   if(emaF > emaS && price > emaF) return "UPTREND";
   if(emaF < emaS && price < emaF) return "DOWNTREND";
   return "RANGE";
}

string ComputeMarketState()
{
   double adx = GetADX();
   if(adx <= 0) return "NA";
   if(adx >= InpADXTrendThreshold) return "TRENDING";
   if(adx < 20.0) return "RANGING";
   return "TRANSITION";
}

string ComputeVolatilityState(ENUM_TIMEFRAMES tf)
{
   int handle = (tf == PERIOD_M1) ? h_atr_m1 : h_atr_m5;
   if(handle == INVALID_HANDLE) return "NA";
   double buf[]; ArraySetAsSeries(buf, true);
   int copied = CopyBuffer(handle, 0, 0, 50, buf);
   if(copied < 20) return "NA";
   double avg = 0; for(int i = 0; i < copied; i++) avg += buf[i]; avg /= copied;
   double atr = buf[0];
   if(avg <= 0) return "NA";
   double ratio = atr / avg;
   if(ratio > 1.5) return "HIGH";
   if(ratio < 0.7) return "LOW";
   return "NORMAL";
}

bool IsSwingHigh(int i, ENUM_TIMEFRAMES tf, int lookback)
{
   double h = iHigh(_Symbol, tf, i);
   if(h <= 0) return false;
   for(int k = 1; k <= lookback; k++)
   {
      if(iHigh(_Symbol, tf, i-k) >= h) return false;
      if(iHigh(_Symbol, tf, i+k) >= h) return false;
   }
   return true;
}

bool IsSwingLow(int i, ENUM_TIMEFRAMES tf, int lookback)
{
   double l = iLow(_Symbol, tf, i);
   if(l <= 0) return false;
   for(int k = 1; k <= lookback; k++)
   {
      if(iLow(_Symbol, tf, i-k) <= l) return false;
      if(iLow(_Symbol, tf, i+k) <= l) return false;
   }
   return true;
}

string ComputeStructureState(ENUM_TIMEFRAMES tf)
{
   int lookback = InpStructureLookback;
   if(Bars(_Symbol, tf) < lookback + 10) return "NA";
   double lastHH = 0, prevHH = 0, lastLL = 0, prevLL = 0;
   int hhCount = 0, llCount = 0;
   for(int i = InpSwingLookback + 1; i < lookback && (hhCount < 2 || llCount < 2); i++)
   {
      if(hhCount < 2 && IsSwingHigh(i, tf, InpSwingLookback))
      {
         if(hhCount == 0) lastHH = iHigh(_Symbol, tf, i); else prevHH = iHigh(_Symbol, tf, i);
         hhCount++;
      }
      if(llCount < 2 && IsSwingLow(i, tf, InpSwingLookback))
      {
         if(llCount == 0) lastLL = iLow(_Symbol, tf, i); else prevLL = iLow(_Symbol, tf, i);
         llCount++;
      }
   }
   if(hhCount < 2 || llCount < 2) return "NA";
   bool hh = lastHH > prevHH; bool hl = lastLL > prevLL;
   bool lh = lastHH < prevHH; bool ll = lastLL < prevLL;
   if(hh && hl) return "BULLISH_STRUCTURE";
   if(lh && ll) return "BEARISH_STRUCTURE";
   return "RANGING_STRUCTURE";
}

string ComputeBOSState(ENUM_TIMEFRAMES tf) { return "NONE"; }
string ComputeCHOCHState(ENUM_TIMEFRAMES tf) { return "NONE"; }
string ComputeSweepState(ENUM_TIMEFRAMES tf) { return "NONE"; }
string ComputeRejectionState(ENUM_TIMEFRAMES tf) { return "NONE"; }
string ComputePriceAction(ENUM_TIMEFRAMES tf) { return "NONE"; }

//==================================================================//
//                     TELEMETRIA — CONTEXTO                         //
//==================================================================//
void FillMarketContext(SignalContext &c, ENUM_TIMEFRAMES tf, double atrVal)
{
   c.bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   c.ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   c.spread_price  = c.ask - c.bid;
   c.spread_points = (c.spread_price) / _Point;
   c.atr           = atrVal;
   c.atr_points    = (atrVal > 0) ? atrVal / _Point : 0.0;

   MqlRates r[];
   if(CopyRates(_Symbol, tf, 1, 1, r) == 1)
   {
      c.candle_open  = r[0].open; c.candle_high  = r[0].high;
      c.candle_low   = r[0].low;  c.candle_close = r[0].close;
      c.candle_body  = MathAbs(r[0].close - r[0].open);
      c.candle_range = r[0].high - r[0].low;
      c.upper_wick   = r[0].high - MathMax(r[0].open, r[0].close);
      c.lower_wick   = MathMin(r[0].open, r[0].close) - r[0].low;
      c.volume       = r[0].tick_volume;
   }

   c.trend_state       = ComputeTrendState();
   c.market_state      = ComputeMarketState();
   c.volatility_state  = ComputeVolatilityState(tf);
   c.structure_state   = ComputeStructureState(tf);
   c.bos_state         = ComputeBOSState(tf);
   c.choch_state       = ComputeCHOCHState(tf);
   c.sweep_state       = ComputeSweepState(tf);
   c.rejection_state   = ComputeRejectionState(tf);
   c.price_action_signal = ComputePriceAction(tf);

   c.liquidity_high = g_vah;
   c.liquidity_low  = g_val;
   double price = (c.bid + c.ask) / 2.0;
   c.liquidity_distance = MathMin(MathAbs(price - g_vah), MathAbs(price - g_val)) / _Point;
   c.zone_high = g_vah; c.zone_low = g_val;
   c.zone_type = (price > g_vah) ? "ABOVE_VALUE" : (price < g_val) ? "BELOW_VALUE" : "IN_VALUE";

   c.channel_high  = 0; c.channel_low   = 0; c.channel_slope = 0;
   c.poc = g_poc; c.vah = g_vah; c.val = g_val; c.dominance = g_dom;

   c.filter_trend = (c.trend_state == "NA") ? "NA" : ((c.trend_state == "RANGE") ? "NEUTRAL" : "PASS");
   c.filter_spread = SpreadOK() ? "PASS" : "BLOCK";
   c.filter_session = SessionOK() ? "PASS" : "BLOCK";
   c.filter_news = "NA";
   c.filter_volatility = (c.volatility_state == "HIGH") ? "CAUTION" : "PASS";
   c.filter_risk = (g_dailyLossHit) ? "BLOCK" : "PASS";
   c.filter_daily_goal = (g_dailyHit) ? "BLOCK" : "PASS";
   c.filter_trading_time = c.filter_session;

   c.signal = "NONE"; c.signal_strength = 0; c.entry_reason = "";
   c.decision = "HOLD"; c.block_reason = "";
}

// Contexto pesado (estrutura, ADX, EMAs...) recalculado no máx. 1x/s; bid/ask sempre atuais
void GetContext(SignalContext &c, ENUM_TIMEFRAMES tf)
{
   datetime now = TimeCurrent();
   if(g_ctxBaseTime == 0 || now != g_ctxBaseTime)
   {
      FillMarketContext(g_ctxBase, tf, g_atr);
      g_ctxBaseTime = now;
   }
   c = g_ctxBase;
   c.bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   c.ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   c.spread_price  = c.ask - c.bid;
   c.spread_points = c.spread_price / _Point;
   c.signal = "NONE"; c.signal_strength = 0; c.entry_reason = "";
   c.decision = "HOLD"; c.block_reason = "";
}

bool ShouldLogDecision(SignalContext &c, string evtType)
{
   if(!InpTelemetry) return false;
   if(evtType == "TRADE" || evtType == "EXIT" || evtType == "ERROR") return true;

   datetime now = TimeCurrent();
   string sig = c.decision + "|" + c.block_reason + "|" + c.signal;
   if(sig != g_lastDecisionState)
   {
      g_lastDecisionState = sig;
      g_lastDecisionLogTime = now;
      return true;
   }
   if(now - g_lastDecisionLogTime < InpBlockLogThrottleSec) return false;

   g_lastDecisionLogTime = now;
   return true;
}

void LogDecision(SignalContext &c, string evtType, string ticket = "")
{
   if(!InpTelemetry || hDecisions == INVALID_HANDLE) return;
   if(!ShouldLogDecision(c, evtType)) return;

   ENUM_TIMEFRAMES tf = (ENUM_TIMEFRAMES)Period();
   string line = StringFormat(
      "%s,%s,%s,%s,%I64d,%s,%s,%s,%s,"
      "%s,%d,%s,"
      "%s,%s,%s,%s,%s,%s,%s,%s,"
      "%s,%s,"
      "%.5f,%.5f,%.1f,%.5f,%.1f,%I64d,"
      "%s,%s,%s,%s,%s,"
      "%.5f,%.5f,%.1f,"
      "%.5f,%.5f,%.5f,%.3f",
      TS(), TSms(), _Symbol, EnumToString(tf), InpMagic, EA_NAME, EA_VERSION, evtType, ticket,
      San(c.signal), c.signal_strength, San(c.entry_reason),
      San(c.filter_trend), San(c.filter_spread), San(c.filter_session), San(c.filter_news),
      San(c.filter_volatility), San(c.filter_risk), San(c.filter_daily_goal), San(c.filter_trading_time),
      San(c.decision), San(c.block_reason),
      c.bid, c.ask, c.spread_points, c.atr, c.atr_points, c.volume,
      San(c.trend_state), San(c.market_state), San(c.volatility_state),
      San(c.structure_state), San(c.zone_type),
      c.liquidity_high, c.liquidity_low, c.liquidity_distance,
      c.poc, c.vah, c.val, c.dominance);
   CSVLine(hDecisions, line, (evtType == "TRADE" || evtType == "EXIT"));
}

void LogError(string fn, int code, string desc, string ctx = "", string sev = "ERROR")
{
   if(!InpTelemetry || hErrors == INVALID_HANDLE) return;
   string line = StringFormat("%s,%s,%d,%s,%s,%s,%s",
                              TS(), _Symbol, code, San(desc), San(fn), sev, San(ctx));
   CSVLine(hErrors, line, true);
}

void LogMarketSnapshot()
{
   if(!InpTelemetry || hMarket == INVALID_HANDLE) return;
   ENUM_TIMEFRAMES tf = (ENUM_TIMEFRAMES)Period();
   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   long spr = SymbolInfoInteger(_Symbol, SYMBOL_SPREAD);
   long vol = (long)iVolume(_Symbol, tf, 1);

   string line = StringFormat(
      "%s,%s,%s,%.5f,%.5f,%I64d,%.5f,%.5f,%.1f,%I64d,"
      "%s,%s,%.5f,%.5f,%s,%.5f,%.5f,%s,%.5f,%.5f,%.5f",
      TS(), _Symbol, EnumToString(tf), bid, ask, spr, ask-bid, g_atr, g_atr/_Point, vol,
      ComputeTrendState(), ComputeVolatilityState(tf), g_vah, g_val, ComputeStructureState(tf),
      g_vah, g_val, "VALUE_AREA", 0.0, 0.0, 0.0);
   CSVLine(hMarket, line);
}

string BuildTradeLine(string evtType, string ticket, SignalContext &c,
                      string direction, double entryPrice, double lots,
                      double slPrice, double tpPrice, double slPoints, double tpPoints,
                      double riskMoney, double riskPct, double rr,
                      double currentSL, double currentTP,
                      double exitPrice, string exitReason,
                      double profitMoney, double profitPoints, double profitPct,
                      double commission, double swap, double spreadCost, double netProfit,
                      long durationSec, double mae, double mfe)
{
   double bal = AccountInfoDouble(ACCOUNT_BALANCE);
   double eq  = AccountInfoDouble(ACCOUNT_EQUITY);
   double fm  = AccountInfoDouble(ACCOUNT_MARGIN_FREE);
   double ml  = AccountInfoDouble(ACCOUNT_MARGIN_LEVEL);
   double dp  = eq - g_dayStartEquity;
   double dpp = (g_dayStartEquity > 0) ? (dp / g_dayStartEquity) * 100.0 : 0.0;
   double dd  = (g_dayPeakEquity > 0) ? ((g_dayPeakEquity - eq) / g_dayPeakEquity) * 100.0 : 0.0;
   double cdd = (bal > 0) ? ((bal - eq) / bal) * 100.0 : 0.0;

   return StringFormat(
      "%s,%s,%s,%s,%I64d,%s,%s,%s,%s,,,"
      "%.5f,%.5f,%.1f,%.5f,%.5f,%.1f,%I64d,"
      "%.5f,%.5f,%.5f,%.5f,%.5f,%.5f,%.5f,%.5f,"
      "%s,%s,%s,"
      "%.5f,%.5f,%.1f,"
      "%.5f,%.5f,%s,%.5f,%.5f,%.5f,"
      "%s,%s,%s,%s,%s,%s,"
      "%s,%d,%s,"
      "%s,%s,%s,%s,%s,%s,%s,%s,"
      "%s,%s,"
      "%s,%.5f,%.2f,%.5f,%.5f,%.1f,%.1f,"
      "%.2f,%.2f,%.2f,%s,%.2f,%s,%.5f,"
      "%.5f,%.5f,"
      "%.5f,%s,%.2f,%.1f,%.2f,%.2f,%.2f,%.5f,"
      "%.2f,%I64d,%.5f,%.5f,"
      "%.2f,%.2f,%.2f,%.2f,%.2f,%.2f,%.2f,"
      "%.2f,%d,%d,%d,%.2f",
      TS(), TSms(), _Symbol, EnumToString((ENUM_TIMEFRAMES)Period()),
      InpMagic, EA_NAME, EA_VERSION, evtType, ticket,
      c.bid, c.ask, c.spread_points, c.spread_price, c.atr, c.atr_points, c.volume,
      c.candle_open, c.candle_high, c.candle_low, c.candle_close,
      c.candle_body, c.candle_range, c.upper_wick, c.lower_wick,
      San(c.trend_state), San(c.market_state), San(c.volatility_state),
      c.liquidity_high, c.liquidity_low, c.liquidity_distance,
      c.zone_high, c.zone_low, San(c.zone_type),
      c.channel_high, c.channel_low, c.channel_slope,
      San(c.structure_state), San(c.bos_state), San(c.choch_state),
      San(c.sweep_state), San(c.rejection_state), San(c.price_action_signal),
      San(c.signal), c.signal_strength, San(c.entry_reason),
      San(c.filter_trend), San(c.filter_spread), San(c.filter_session), San(c.filter_news),
      San(c.filter_volatility), San(c.filter_risk), San(c.filter_daily_goal), San(c.filter_trading_time),
      San(c.decision), San(c.block_reason),
      San(direction), entryPrice, lots, slPrice, tpPrice, slPoints, tpPoints,
      riskMoney, riskPct, rr,
      InpUseTrailing ? "true" : "false", InpTrailDistance, "false", 0.0,
      currentSL, currentTP,
      exitPrice, San(exitReason), profitMoney, profitPoints, profitPct,
      commission, swap, spreadCost,
      netProfit, durationSec, mae, mfe,
      bal, eq, fm, ml, g_dayStartBalance, dp, dpp,
      dd, g_dailyTrades, g_dailyWins, g_dailyLosses, cdd);
}

//==================================================================//
//                   TELEMETRIA — TRACKERS                           //
//==================================================================//
int FindTracker(ulong tk)
{
   for(int i = 0; i < ArraySize(g_trackers); i++)
      if(g_trackers[i].ticket == tk) return i;
   return -1;
}

void AddTracker(ulong tk, SignalContext &c, double entryPrice, double lots, bool isBuy, double sl, double tp)
{
   int n = ArraySize(g_trackers);
   ArrayResize(g_trackers, n + 1);
   g_trackers[n].ticket = tk; g_trackers[n].openTime = TimeCurrent();
   g_trackers[n].entry_price = entryPrice; g_trackers[n].lots = lots;
   g_trackers[n].isBuy = isBuy; g_trackers[n].sl_at_open = sl; g_trackers[n].tp_at_open = tp;
   g_trackers[n].mae = 0; g_trackers[n].mfe = 0; g_trackers[n].ctx_entry = c;
}

void RemoveTracker(ulong tk)
{
   int idx = FindTracker(tk);
   if(idx < 0) return;
   int n = ArraySize(g_trackers);
   for(int i = idx; i < n - 1; i++) g_trackers[i] = g_trackers[i + 1];
   ArrayResize(g_trackers, n - 1);
}

void UpdateTrackers()
{
   for(int i = 0; i < ArraySize(g_trackers); i++)
   {
      ulong tk = g_trackers[i].ticket;
      if(!PositionSelectByTicket(tk)) continue;
      double entry = g_trackers[i].entry_price;
      bool isBuy = g_trackers[i].isBuy;
      double cur = isBuy ? SymbolInfoDouble(_Symbol, SYMBOL_BID) : SymbolInfoDouble(_Symbol, SYMBOL_ASK);
      double exc = isBuy ? (cur - entry) : (entry - cur);
      if(exc < g_trackers[i].mae) g_trackers[i].mae = exc;
      if(exc > g_trackers[i].mfe) g_trackers[i].mfe = exc;
   }
}

void LogExitFromDeal(ulong dealTicket)
{
   if(!InpTelemetry || hTrades == INVALID_HANDLE) return;
   ulong posId = (ulong)HistoryDealGetInteger(dealTicket, DEAL_POSITION_ID);
   double exitPrice = HistoryDealGetDouble(dealTicket, DEAL_PRICE);
   double profit    = HistoryDealGetDouble(dealTicket, DEAL_PROFIT);
   double swap      = HistoryDealGetDouble(dealTicket, DEAL_SWAP);
   double comm      = HistoryDealGetDouble(dealTicket, DEAL_COMMISSION);
   double netProfit = profit + swap + comm;
   int    reason    = (int)HistoryDealGetInteger(dealTicket, DEAL_REASON);

   string exitReason = "MANUAL";
   switch(reason)
   {
      case DEAL_REASON_TP:     exitReason = "TP"; break;
      case DEAL_REASON_SL:     exitReason = "SL"; break;
      case DEAL_REASON_SO:     exitReason = "STOP_OUT"; break;
      case DEAL_REASON_EXPERT: exitReason = "EA"; break;
      case DEAL_REASON_CLIENT: exitReason = "MANUAL"; break;
      case DEAL_REASON_MOBILE: exitReason = "MOBILE"; break;
      case DEAL_REASON_WEB:    exitReason = "WEB"; break;
   }

   int idx = FindTracker(posId);
   SignalContext c;
   double entryPrice = exitPrice, lots = 0;
   bool isBuy = true;
   double slAtOpen = 0, tpAtOpen = 0, mae = 0, mfe = 0;
   datetime openTime = TimeCurrent();
   long durationSec = 0;

   if(idx >= 0)
   {
      c = g_trackers[idx].ctx_entry;
      entryPrice = g_trackers[idx].entry_price; lots = g_trackers[idx].lots;
      isBuy = g_trackers[idx].isBuy;
      slAtOpen = g_trackers[idx].sl_at_open; tpAtOpen = g_trackers[idx].tp_at_open;
      mae = g_trackers[idx].mae; mfe = g_trackers[idx].mfe;
      openTime = g_trackers[idx].openTime;
      durationSec = (long)(TimeCurrent() - openTime);
   }
   else
   {
      FillMarketContext(c, (ENUM_TIMEFRAMES)Period(), g_atr);
      c.signal = "UNKNOWN"; c.entry_reason = "NO_TRACKER";
   }

   double pm   = 1.0 / _Point;
   double pp   = isBuy ? (exitPrice - entryPrice) * pm : (entryPrice - exitPrice) * pm;
   double ppct = (entryPrice > 0) ? (pp * _Point / entryPrice) * 100.0 : 0.0;

   string dir = isBuy ? "BUY" : "SELL";
   string line = BuildTradeLine("EXIT", StringFormat("%I64u", posId), c,
                                dir, entryPrice, lots, slAtOpen, tpAtOpen,
                                0, 0, 0, 0, 0, 0, 0,
                                exitPrice, exitReason,
                                profit, pp, ppct,
                                comm, swap, 0.0, netProfit,
                                durationSec, mae, mfe);
   CSVLine(hTrades, line, true);
   if(idx >= 0) RemoveTracker(posId);
}

void WriteDailySummary(int reason)
{
   if(!InpTelemetry || hDaily == INVALID_HANDLE) return;
   double bal = AccountInfoDouble(ACCOUNT_BALANCE);
   double wr  = (g_dailyTrades > 0) ? (double)g_dailyWins / g_dailyTrades * 100.0 : 0.0;
   double pf  = (g_dailyGrossLoss > 0) ? g_dailyGrossProfit / g_dailyGrossLoss : (g_dailyGrossProfit > 0 ? 999.0 : 0.0);
   double dd  = (g_dayPeakEquity > 0)
              ? ((g_dayPeakEquity - AccountInfoDouble(ACCOUNT_EQUITY)) / g_dayPeakEquity) * 100.0
              : 0.0;
   string line = StringFormat("%s,%.2f,%.2f,%.2f,%.2f,%.2f,%d,%d,%d,%.2f,%.2f,%.2f",
                              TimeToString(TimeCurrent(), TIME_DATE),
                              g_dayStartBalance, bal, g_dailyGrossProfit, g_dailyGrossLoss, g_dailyAccumulatedProfit,
                              g_dailyTrades, g_dailyWins, g_dailyLosses, wr, pf, dd);
   CSVLine(hDaily, line, true);
}

//==================================================================//
//                     HELPERS DE ESTRATÉGIA                         //
//==================================================================//
void RefreshProfileCache()
{
   ENUM_TIMEFRAMES tf = (ENUM_TIMEFRAMES)Period();
   if(tf != PERIOD_M1 && tf != PERIOD_M5) return;

   int lookback   = (tf == PERIOD_M1) ? InpM1Lookback   : InpM5Lookback;
   double binMult = (tf == PERIOD_M1) ? InpM1BinAtrMult : InpM5BinAtrMult;

   g_atr = GetATR(tf);
   if(g_atr <= 0) return;

   if(!BuildVolumeProfile(tf, lookback, g_atr * binMult, g_bins)) return;
   if(!GetProfileLevels(g_bins, g_poc, g_vah, g_val)) return;

   double price = (SymbolInfoDouble(_Symbol, SYMBOL_BID) + SymbolInfoDouble(_Symbol, SYMBOL_ASK)) / 2.0;
   double share = 0.0;
   double domNear = DominanceNear(g_bins, price, g_atr * 2.0, share);
   g_domRecent = RecentDominance(tf, InpDomRecentBars);
   // Preço fora do perfil = pouca amostra nos bins (dava -100%/+100% falsos): usa o fluxo recente
   g_dom = (share >= 0.03) ? domNear : g_domRecent;
   // v1.90: o gatilho aceita o que for mais forte entre o perfil (4h) e o fluxo recente
   g_domTrig = (InpUseRecentFlow && MathAbs(g_domRecent) > MathAbs(g_dom)) ? g_domRecent : g_dom;

   g_emaF = GetEMA(h_ema_fast);
   g_emaS = GetEMA(h_ema_slow);
   g_adx  = GetADX();
   BuildHVNLevels();

   g_trappedSellPL = 0; g_trappedSellPrice = 0;
   g_trappedBuyPL  = 0; g_trappedBuyPrice  = 0;
   for(int i = 0; i < ArraySize(g_bins); i++)
   {
      double mid = (g_bins[i].priceLow + g_bins[i].priceHigh) / 2.0;
      if(g_bins[i].buyPL  > g_trappedSellPL) { g_trappedSellPL = g_bins[i].buyPL;  g_trappedSellPrice = mid; }
      if(g_bins[i].sellPL > g_trappedBuyPL)  { g_trappedBuyPL  = g_bins[i].sellPL; g_trappedBuyPrice  = mid; }
   }
}

double MoneyToPrice(double money, double lots)
{
   double tv = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE);
   double ts = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   double pt = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
   if(ts <= 0 || lots <= 0 || pt <= 0 || tv <= 0) return 0.0;
   double vpp = tv * (pt / ts) * lots;
   if(vpp <= 0) return 0.0;
   return (money / vpp) * pt;
}

double PriceToMoney(double dist, double lots)
{
   double tv = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE);
   double ts = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   double pt = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
   if(ts <= 0 || pt <= 0 || tv <= 0) return 0.0;
   return (dist / pt) * tv * (pt / ts) * lots;
}

// Distância de preço (TP ou SL) conforme o modo escolhido
double CalcDistance(ENUM_DIST_MODE mode, double money, double points, double atrMult, double lots)
{
   switch(mode)
   {
      case DIST_MONEY:  return (money  > 0) ? MoneyToPrice(money, lots) : 0.0;
      case DIST_POINTS: return (points > 0) ? points * _Point : 0.0;
      case DIST_ATR:    return (atrMult > 0 && g_atr > 0) ? g_atr * atrMult : 0.0;
   }
   return 0.0;
}

double NormalizeLots(double lots)
{
   double vmin  = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
   double vmax  = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
   double vstep = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
   if(vstep <= 0) vstep = 0.01;
   lots = MathFloor(lots / vstep + 1e-9) * vstep;
   if(lots < vmin) lots = vmin;
   if(lots > vmax) lots = vmax;
   return NormalizeDouble(lots, 2);
}

bool TradingAllowed()
{
   if(!TerminalInfoInteger(TERMINAL_TRADE_ALLOWED)) return false;
   if(!MQLInfoInteger(MQL_TRADE_ALLOWED))           return false;
   if(!AccountInfoInteger(ACCOUNT_TRADE_ALLOWED))   return false;
   if(!AccountInfoInteger(ACCOUNT_TRADE_EXPERT))    return false;
   if(SymbolInfoInteger(_Symbol, SYMBOL_TRADE_MODE) != (long)SYMBOL_TRADE_MODE_FULL) return false;
   return true;
}

// Diz EXATAMENTE por que a negociação está bloqueada (antes o painel mostrava "AGUARDA")
string TradeBlockReason()
{
   if(!TerminalInfoInteger(TERMINAL_TRADE_ALLOWED)) return "botão Algo Trading do terminal está DESLIGADO";
   if(!MQLInfoInteger(MQL_TRADE_ALLOWED))           return "EA sem permissão (Propriedades > Comum > Permitir Algo Trading)";
   if(!AccountInfoInteger(ACCOUNT_TRADE_ALLOWED))   return "conta não permite operar (modo investidor?)";
   if(!AccountInfoInteger(ACCOUNT_TRADE_EXPERT))    return "corretora bloqueia EAs nesta conta";
   if(SymbolInfoInteger(_Symbol, SYMBOL_TRADE_MODE) != (long)SYMBOL_TRADE_MODE_FULL) return "ativo não está em modo de negociação completo";
   return "";
}

bool SpreadOK()
{
   long spr = SymbolInfoInteger(_Symbol, SYMBOL_SPREAD);
   if(spr <= InpMaxSpreadPts) return true;
   if(InpUseAdaptiveSpread && g_atr > 0)
   {
      double atrPts   = g_atr / _Point;
      double adaptive = atrPts / InpSpreadATRDivisor;
      if((double)spr <= adaptive) return true;
   }
   return false;
}

bool SessionOK()
{
   if(!InpUseSession) return true;
   MqlDateTime dt; TimeToStruct(TimeCurrent(), dt);
   if(InpSessionStart <= InpSessionEnd)
      return (dt.hour >= InpSessionStart && dt.hour < InpSessionEnd);
   return (dt.hour >= InpSessionStart || dt.hour < InpSessionEnd);
}

bool HasOpenPosition()
{
   for(int i = 0; i < PositionsTotal(); i++)
   {
      ulong tk = PositionGetTicket(i); if(tk == 0) continue;
      if(PositionGetInteger(POSITION_MAGIC) != InpMagic) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      return true;
   }
   return false;
}

string FormatBig(double v)
{
   if(v >= 1e9) return StringFormat("%.2fG", v / 1e9);
   if(v >= 1e6) return StringFormat("%.2fM", v / 1e6);
   if(v >= 1e3) return StringFormat("%.2fK", v / 1e3);
   return StringFormat("%.0f", v);
}

//==================================================================//
//                     VOLUME PROFILE / CÁLCULOS                     //
//==================================================================//
bool BuildVolumeProfile(ENUM_TIMEFRAMES tf, int bars, double binSize, VPBin &bins[])
{
   MqlRates rates[]; ArraySetAsSeries(rates, true);
   int copied = CopyRates(_Symbol, tf, 1, bars, rates);   // só barras fechadas (perfil não repinta)
   if(copied < 30) return false;

   double highest = rates[0].high, lowest = rates[0].low;
   for(int i = 1; i < copied; i++)
   {
      if(rates[i].high > highest) highest = rates[i].high;
      if(rates[i].low  < lowest)  lowest  = rates[i].low;
   }
   if(binSize <= 0) binSize = (highest - lowest) / 50.0;
   int numBins = (int)MathCeil((highest - lowest) / binSize);
   if(numBins < 20)  numBins = 20;
   if(numBins > 300)
   {
      // Em dia de tendência o range é grande: aumenta o bin em vez de empilhar tudo no último
      numBins = 300;
      binSize = (highest - lowest) / 300.0 + _Point;
   }

   ArrayResize(bins, numBins);
   for(int i = 0; i < numBins; i++)
   {
      bins[i].priceLow  = lowest + i * binSize;
      bins[i].priceHigh = bins[i].priceLow + binSize;
      bins[i].volume = bins[i].buyVolume = bins[i].sellVolume = 0.0;
      bins[i].buyPL  = bins[i].sellPL  = 0.0;
   }
   for(int i = 0; i < copied; i++)
   {
      double typical = (rates[i].high + rates[i].low + rates[i].close) / 3.0;
      int idx = (int)((typical - lowest) / binSize);
      if(idx < 0) idx = 0;
      if(idx >= numBins) idx = numBins - 1;
      double vol = (double)rates[i].tick_volume;
      bins[idx].volume += vol;
      if(rates[i].close > rates[i].open)      bins[idx].buyVolume  += vol;
      else if(rates[i].close < rates[i].open) bins[idx].sellVolume += vol;
      else { bins[idx].buyVolume += vol*0.5; bins[idx].sellVolume += vol*0.5; }
   }
   double cur = (SymbolInfoDouble(_Symbol, SYMBOL_BID) + SymbolInfoDouble(_Symbol, SYMBOL_ASK)) / 2.0;
   for(int i = 0; i < numBins; i++)
   {
      double mid = (bins[i].priceLow + bins[i].priceHigh) / 2.0;
      bins[i].buyPL  = (cur - mid) * bins[i].buyVolume;
      bins[i].sellPL = (mid - cur) * bins[i].sellVolume;
   }
   return true;
}

bool GetProfileLevels(const VPBin &bins[], double &poc, double &vah, double &val)
{
   int n = ArraySize(bins); if(n == 0) return false;
   double total = 0; int pIdx = 0;
   for(int i = 0; i < n; i++) { total += bins[i].volume; if(bins[i].volume > bins[pIdx].volume) pIdx = i; }
   poc = (bins[pIdx].priceLow + bins[pIdx].priceHigh) / 2.0;
   double target = total * 0.70, acc = bins[pIdx].volume;
   int up = pIdx, down = pIdx;
   while(acc < target && (up < n-1 || down > 0))
   {
      double vU = (up   < n-1) ? bins[up+1].volume   : -1;
      double vD = (down > 0)   ? bins[down-1].volume : -1;
      if(vU >= vD && vU >= 0) { up++;   acc += bins[up].volume; }
      else if(vD >= 0)        { down--; acc += bins[down].volume; }
      else break;
   }
   val = bins[down].priceLow;
   vah = bins[up].priceHigh;
   return true;
}

// Dominância compradora/vendedora nos bins próximos do preço.
// sampleShare = fração do volume total que caiu na janela (amostra pequena = dado pouco confiável)
double DominanceNear(const VPBin &bins[], double price, double range, double &sampleShare)
{
   double b = 0, s = 0, tot = 0;
   sampleShare = 0.0;
   for(int i = 0; i < ArraySize(bins); i++)
   {
      tot += bins[i].volume;
      double mid = (bins[i].priceLow + bins[i].priceHigh) / 2.0;
      if(MathAbs(mid - price) <= range) { b += bins[i].buyVolume; s += bins[i].sellVolume; }
   }
   double t = b + s;
   if(tot > 0) sampleShare = t / tot;
   if(t <= 0) return 0.0;
   return (b - s) / t;
}

// Fluxo das últimas N barras fechadas (volume ponderado pela direção do candle)
double RecentDominance(ENUM_TIMEFRAMES tf, int bars)
{
   if(bars < 3) bars = 3;
   MqlRates r[]; ArraySetAsSeries(r, true);
   int n = CopyRates(_Symbol, tf, 1, bars, r);
   if(n < 3) return 0.0;
   double up = 0, dn = 0;
   for(int i = 0; i < n; i++)
   {
      double v = (double)r[i].tick_volume;
      if(r[i].close > r[i].open)      up += v;
      else if(r[i].close < r[i].open) dn += v;
      else { up += v * 0.5; dn += v * 0.5; }
   }
   double t = up + dn;
   return (t > 0) ? (up - dn) / t : 0.0;
}

// Nós de alto volume: máximos locais acima de avg*threshold, os mais fortes primeiro
void BuildHVNLevels()
{
   ArrayResize(g_hvn, 0);
   if(!InpUseHVNLevels) return;
   int n = ArraySize(g_bins);
   if(n < 5) return;

   double avg = 0.0;
   for(int i = 0; i < n; i++) avg += g_bins[i].volume;
   avg /= (double)n;
   double cutoff = avg * InpHVNThreshold;

   int    idxs[]; double vols[];
   ArrayResize(idxs, 0); ArrayResize(vols, 0);
   for(int i = 0; i < n; i++)
   {
      if(g_bins[i].volume < cutoff) continue;
      double prev = (i > 0)     ? g_bins[i-1].volume : 0.0;
      double next = (i < n - 1) ? g_bins[i+1].volume : 0.0;
      if(g_bins[i].volume < prev || g_bins[i].volume < next) continue;   // só picos locais
      int sz = ArraySize(idxs);
      ArrayResize(idxs, sz + 1); ArrayResize(vols, sz + 1);
      idxs[sz] = i; vols[sz] = g_bins[i].volume;
   }
   int m = ArraySize(idxs);
   for(int i = 0; i < m - 1; i++)
      for(int j = 0; j < m - 1 - i; j++)
         if(vols[j] < vols[j+1])
         {
            double tv = vols[j]; vols[j] = vols[j+1]; vols[j+1] = tv;
            int    ti = idxs[j]; idxs[j] = idxs[j+1]; idxs[j+1] = ti;
         }
   int lim = MathMin(m, MathMax(1, InpHVNLevelsMax));
   ArrayResize(g_hvn, lim);
   for(int k = 0; k < lim; k++)
      g_hvn[k] = (g_bins[idxs[k]].priceLow + g_bins[idxs[k]].priceHigh) / 2.0;
}

double NearestHVNDistance(double price)
{
   double best = DBL_MAX;
   for(int i = 0; i < ArraySize(g_hvn); i++)
      best = MathMin(best, MathAbs(price - g_hvn[i]));
   return best;
}

bool LastBarBullish(ENUM_TIMEFRAMES tf) { return iClose(_Symbol, tf, 1) > iOpen(_Symbol, tf, 1); }
bool LastBarBearish(ENUM_TIMEFRAMES tf) { return iClose(_Symbol, tf, 1) < iOpen(_Symbol, tf, 1); }

//==================================================================//
//                        ABERTURA DE ORDEM                          //
//==================================================================//
bool OpenTrade(ENUM_ORDER_TYPE type, double lots, string comment, SignalContext &ctx,
               double slDistOvr = 0.0, double tpDistOvr = 0.0)
{
   lots = NormalizeLots(lots);
   if(lots <= 0) { Print("AurumSage: lote inválido."); return false; }

   bool isBuy = (type == ORDER_TYPE_BUY);

   // Distância mínima aceita pelo servidor (stops level + spread) — evita "Invalid stops"
   double stopLvl = (double)SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL) * _Point;
   double spread  = SymbolInfoDouble(_Symbol, SYMBOL_ASK) - SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double minDist = stopLvl + spread + 2 * _Point;

   double tpD = CalcDistance(InpTPMode, InpTakeProfitMoney, InpTakeProfitPoints, InpTakeProfitATR, lots);
   double slD = CalcDistance(InpSLMode, InpStopLossMoney,   InpStopLossPoints,   InpStopLossATR,   lots);
   if(tpDistOvr > 0) tpD = tpDistOvr;     // continuação usa SL/TP em ATR
   if(slDistOvr > 0) slD = slDistOvr;
   if(tpD > 0 && tpD < minDist) tpD = minDist;
   if(slD > 0 && slD < minDist) slD = minDist;

   double price = isBuy ? SymbolInfoDouble(_Symbol, SYMBOL_ASK) : SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double sl = 0.0, tp = 0.0;

   // Margem livre suficiente?
   double need = 0.0;
   if(OrderCalcMargin(type, _Symbol, lots, price, need) && need > AccountInfoDouble(ACCOUNT_MARGIN_FREE))
   {
      PrintFormat("AurumSage: margem insuficiente (precisa %.2f, livre %.2f)", need, AccountInfoDouble(ACCOUNT_MARGIN_FREE));
      LogError("OpenTrade", 10019, "NOT_ENOUGH_MONEY", StringFormat("need=%.2f", need), "ERROR");
      return false;
   }

   // Até 3 tentativas em erros transitórios de preço (requote / price changed / off quotes)
   bool ok = false;
   for(int attempt = 0; attempt < 3 && !ok; attempt++)
   {
      price = isBuy ? SymbolInfoDouble(_Symbol, SYMBOL_ASK) : SymbolInfoDouble(_Symbol, SYMBOL_BID);
      sl = (slD > 0) ? (isBuy ? price - slD : price + slD) : 0.0;
      tp = (tpD > 0) ? (isBuy ? price + tpD : price - tpD) : 0.0;
      price = NormalizeDouble(price, _Digits);
      sl    = NormalizeDouble(sl, _Digits);
      tp    = NormalizeDouble(tp, _Digits);

      ok = trade.PositionOpen(_Symbol, type, lots, price, sl, tp, comment);
      if(ok) break;

      uint rc = trade.ResultRetcode();
      PrintFormat("AurumSage: falha ao abrir %s (tentativa %d) retcode=%u %s",
                  EnumToString(type), attempt + 1, rc, trade.ResultRetcodeDescription());
      if(rc != TRADE_RETCODE_REQUOTE && rc != TRADE_RETCODE_PRICE_CHANGED &&
         rc != TRADE_RETCODE_PRICE_OFF && rc != TRADE_RETCODE_TIMEOUT)
         break;
      Sleep(150);
   }

   if(ok)
   {
      // ID da POSIÇÃO (o ResultDeal é o ticket do deal e não casava com DEAL_POSITION_ID na saída)
      ulong dealTk = trade.ResultDeal();
      ulong posId  = 0;
      if(dealTk > 0 && HistoryDealSelect(dealTk))
         posId = (ulong)HistoryDealGetInteger(dealTk, DEAL_POSITION_ID);
      if(posId == 0) posId = trade.ResultOrder();

      datetime t = TimeCurrent();
      string nm = PFX + "arr_" + IntegerToString((long)t) + "_" + IntegerToString((long)GetTickCount());
      if(ObjectCreate(0, nm, OBJ_ARROW, 0, t, price))
      {
         ObjectSetInteger(0, nm, OBJPROP_ARROWCODE, isBuy ? 233 : 234);
         ObjectSetInteger(0, nm, OBJPROP_COLOR, isBuy ? CLR_UP : CLR_DOWN);
         ObjectSetInteger(0, nm, OBJPROP_WIDTH, 2);
         ObjectSetInteger(0, nm, OBJPROP_ANCHOR, isBuy ? ANCHOR_TOP : ANCHOR_BOTTOM);
      }
      if(InpTelemetry && hTrades != INVALID_HANDLE)
      {
         double slP = (sl > 0) ? MathAbs(price - sl) / _Point : 0;
         double tpP = (tp > 0) ? MathAbs(tp - price) / _Point : 0;
         double rm  = (sl > 0) ? PriceToMoney(MathAbs(price - sl), lots) : 0;
         double tm  = (tp > 0) ? PriceToMoney(MathAbs(tp - price), lots) : 0;
         double rp  = (g_dayStartBalance > 0) ? (rm / g_dayStartBalance) * 100.0 : 0;
         double rr  = (rm > 0) ? tm / rm : 0;
         string line = BuildTradeLine("ENTRY", StringFormat("%I64u", posId), ctx,
                                      isBuy ? "BUY" : "SELL", price, lots, sl, tp,
                                      slP, tpP, rm, rp, rr, sl, tp, 0, "",
                                      0, 0, 0, 0, 0, 0, 0, 0, 0, 0);
         CSVLine(hTrades, line, true);
         AddTracker(posId, ctx, price, lots, isBuy, sl, tp);
      }
   }
   else
   {
      LogError("OpenTrade", (int)trade.ResultRetcode(), trade.ResultRetcodeDescription(),
               StringFormat("type=%s lot=%.2f", EnumToString(type), lots), "ERROR");
   }
   return ok;
}

//==================================================================//
//                        ESTRATÉGIAS                                //
//==================================================================//
void BlockSignal(SignalContext &ctx, string decision, string reason, int cnt)
{
   ctx.decision     = decision;
   ctx.block_reason = reason;
   g_lastBlock      = reason;
   if(cnt >= 0 && cnt < CNT_SIZE) g_cnt[cnt]++;
   LogDecision(ctx, (decision == "BLOCK") ? "BLOCK" : "SIGNAL");
}

// Continuação: tendência (EMAs + ADX) + pullback até a EMA rápida + fluxo recente a favor + candle a favor.
// Retorna true se tentou abrir ordem (com sucesso ou não); false se não havia setup.
bool TryContinuation(ENUM_TIMEFRAMES tf, SignalContext &ctx, double price, datetime &lastTrade, string tag)
{
   double minAdx = (InpContMinADX > 0) ? InpContMinADX : InpADXTrendThreshold;
   if(g_emaF <= 0 || g_emaS <= 0 || g_adx < minAdx)
   { g_cnt[CNT_NOTREND]++; g_contWhy = StringFormat("sem tendência ADX %.0f<%.0f", g_adx, minAdx); return false; }

   bool up   = (g_emaF > g_emaS);
   bool down = (g_emaF < g_emaS);
   if(!up && !down) { g_cnt[CNT_NOTREND]++; g_contWhy = "EMAs coladas"; return false; }

   double pull  = InpContPullbackATR * g_atr;      // máx. esticado em relação à EMA rápida
   double under = 0.3 * g_atr;                     // tolerância de perfurar a EMA
   double slD   = InpContSLATR * g_atr;
   double tpD   = InpContTPATR * g_atr;

   if(up)
   {
      bool onPull = (price >= g_emaF - under) && (price - g_emaF <= pull) && (price > g_poc);
      if(!onPull) { g_cnt[CNT_NOPULL]++; g_contWhy = "sem pullback"; return false; }
      if(g_domRecent < InpContMinDom || !LastBarBullish(tf))
      { g_cnt[CNT_NOPULL]++; g_contWhy = StringFormat("fluxo %+.0f%% / candle", g_domRecent*100); return false; }

      ctx.signal = "BUY"; ctx.entry_reason = "CONT_UP_PULLBACK_EMA"; ctx.decision = "TRADE";
      ctx.signal_strength = (int)(MathAbs(g_domRecent) * 100);
      LogDecision(ctx, "TRADE");
      if(OpenTrade(ORDER_TYPE_BUY, InpLots, InpComment + tag + "-C", ctx, slD, tpD))
      { lastTrade = TimeCurrent(); g_cnt[CNT_OPENED]++; g_cnt[CNT_CONT]++; }
      else { g_nextTryTime = TimeCurrent() + 5; g_cnt[CNT_FAIL]++; }
      return true;
   }

   bool onPull = (price <= g_emaF + under) && (g_emaF - price <= pull) && (price < g_poc);
   if(!onPull) { g_cnt[CNT_NOPULL]++; g_contWhy = "sem pullback"; return false; }
   if(g_domRecent > -InpContMinDom || !LastBarBearish(tf))
   { g_cnt[CNT_NOPULL]++; g_contWhy = StringFormat("fluxo %+.0f%% / candle", g_domRecent*100); return false; }

   ctx.signal = "SELL"; ctx.entry_reason = "CONT_DOWN_PULLBACK_EMA"; ctx.decision = "TRADE";
   ctx.signal_strength = (int)(MathAbs(g_domRecent) * 100);
   LogDecision(ctx, "TRADE");
   if(OpenTrade(ORDER_TYPE_SELL, InpLots, InpComment + tag + "-C", ctx, slD, tpD))
   { lastTrade = TimeCurrent(); g_cnt[CNT_OPENED]++; g_cnt[CNT_CONT]++; }
   else { g_nextTryTime = TimeCurrent() + 5; g_cnt[CNT_FAIL]++; }
   return true;
}

// Lógica única para M1 e M5 (antes duplicada)
void RunStrategy(ENUM_TIMEFRAMES tf, int tolPts, double tolATR, double minDom,
                 int cooldownSec, datetime &lastTrade, string tag)
{
   SignalContext ctx;
   GetContext(ctx, tf);

   if(HasOpenPosition())    { BlockSignal(ctx, "HOLD",  "POSITION_OPEN",     CNT_POSITION);   return; }
   if(!TradingAllowed())    { BlockSignal(ctx, "BLOCK", "TRADE_NOT_ALLOWED", CNT_PERMISSION); return; }
   if(InpMaxTradesPerDay > 0 && g_dailyTrades >= InpMaxTradesPerDay)
                            { BlockSignal(ctx, "BLOCK", "DAILY_TRADE_CAP",    -1);             return; }
   if(g_atr <= 0 || g_poc <= 0 || ArraySize(g_bins) == 0)
                            { BlockSignal(ctx, "BLOCK", "DATA_NOT_READY",    CNT_NOTREADY);   return; }
   if(!SpreadOK())          { BlockSignal(ctx, "BLOCK", "SPREAD_HIGH",       CNT_SPREAD);     return; }
   if(!SessionOK())         { BlockSignal(ctx, "BLOCK", "OUT_OF_SESSION",    CNT_SESSION);    return; }
   if(lastTrade > 0 && TimeCurrent() - lastTrade < cooldownSec)
                            { BlockSignal(ctx, "BLOCK", "COOLDOWN",          CNT_COOLDOWN);   return; }
   if(TimeCurrent() < g_nextTryTime)
                            { BlockSignal(ctx, "BLOCK", "RETRY_BACKOFF",     CNT_BACKOFF);    return; }

   double price = (SymbolInfoDouble(_Symbol, SYMBOL_BID) + SymbolInfoDouble(_Symbol, SYMBOL_ASK)) / 2.0;

   // Tolerância: o maior entre pontos fixos e fração do ATR (15 pts em ouro = $0.15 era apertado demais)
   double tol  = MathMax(tolPts * _Point, g_atr * tolATR);
   double dSup = MathMin(MathAbs(price - g_val), MathAbs(price - g_poc));
   double dRes = MathMin(MathAbs(price - g_vah), MathAbs(price - g_poc));
   if(InpUseHVNLevels)
   {
      double dH = NearestHVNDistance(price);
      dSup = MathMin(dSup, dH);
      dRes = MathMin(dRes, dH);
   }
   bool   nS   = (dSup <= tol);
   bool   nR   = (dRes <= tol);
   g_tolPts       = tol / _Point;
   g_distLevelPts = MathMin(dSup, dRes) / _Point;

   ctx.signal_strength = (int)(MathAbs(g_domTrig) * 100);

   if(!nS && !nR)
   {
      // Preço longe de qualquer nível (dia de tendência): tenta continuação a favor da tendência
      if(InpUseContinuation && TryContinuation(tf, ctx, price, lastTrade, tag)) return;
      BlockSignal(ctx, "HOLD", "NOT_NEAR_LEVEL", CNT_FAR);
      return;
   }

   bool domBuy  = (g_domTrig >=  minDom);
   bool domSell = (g_domTrig <= -minDom);

   if(nS && domBuy && LastBarBullish(tf))
   {
      ctx.signal = "BUY"; ctx.entry_reason = "VAL_OR_POC_DOM_BULL"; ctx.decision = "TRADE";
      LogDecision(ctx, "TRADE");
      if(OpenTrade(ORDER_TYPE_BUY, InpLots, InpComment + tag, ctx)) { lastTrade = TimeCurrent(); g_cnt[CNT_OPENED]++; }
      else { g_nextTryTime = TimeCurrent() + 5; g_cnt[CNT_FAIL]++; }
      return;
   }
   if(nR && domSell && LastBarBearish(tf))
   {
      ctx.signal = "SELL"; ctx.entry_reason = "VAH_OR_POC_DOM_BEAR"; ctx.decision = "TRADE";
      LogDecision(ctx, "TRADE");
      if(OpenTrade(ORDER_TYPE_SELL, InpLots, InpComment + tag, ctx)) { lastTrade = TimeCurrent(); g_cnt[CNT_OPENED]++; }
      else { g_nextTryTime = TimeCurrent() + 5; g_cnt[CNT_FAIL]++; }
      return;
   }

   if((nS && domBuy) || (nR && domSell)) BlockSignal(ctx, "HOLD", "CANDLE_MISMATCH", CNT_CANDLE);
   else                                  BlockSignal(ctx, "HOLD", "DOMINANCE_LOW",  CNT_DOM);
}

void StrategyM1() { RunStrategy(PERIOD_M1, InpM1TolerancePts, InpM1TolATRMult, InpM1MinDominance, InpM1CooldownSec, g_lastTradeM1, "-M1"); }
void StrategyM5() { RunStrategy(PERIOD_M5, InpM5TolerancePts, InpM5TolATRMult, InpM5MinDominance, InpM5CooldownSec, g_lastTradeM5, "-M5"); }

// Resumo periódico do porquê de não estar entrando (aba Experts)
void PrintDiagnostics()
{
   if(!InpDebugLog || InpDebugLogSec <= 0) return;
   datetime now = TimeCurrent();
   if(now - g_lastDiag < InpDebugLogSec) return;
   g_lastDiag = now;
   PrintFormat("[AurumSage DIAG] abertas=%I64d falhas=%I64d | bloqueios: posição=%I64d permissão=%I64d dados=%I64d spread=%I64d sessão=%I64d cooldown=%I64d backoff=%I64d | longe_do_nível=%I64d dominância_baixa=%I64d candle=%I64d | continuação: abertas=%I64d sem_tendência=%I64d sem_pullback=%I64d | dist_nível=%.0fp tol=%.0fp dom=%+.0f%% domRec=%+.0f%% ADX=%.0f spr=%d ATR=%.0fp",
               g_cnt[CNT_OPENED], g_cnt[CNT_FAIL], g_cnt[CNT_POSITION], g_cnt[CNT_PERMISSION], g_cnt[CNT_NOTREADY],
               g_cnt[CNT_SPREAD], g_cnt[CNT_SESSION], g_cnt[CNT_COOLDOWN], g_cnt[CNT_BACKOFF],
               g_cnt[CNT_FAR], g_cnt[CNT_DOM], g_cnt[CNT_CANDLE],
               g_cnt[CNT_CONT], g_cnt[CNT_NOTREND], g_cnt[CNT_NOPULL],
               g_distLevelPts, g_tolPts, g_dom * 100.0, g_domRecent * 100.0, g_adx,
               (int)SymbolInfoInteger(_Symbol, SYMBOL_SPREAD), g_atr / _Point);
   PrintFormat("[AurumSage DIAG2] gatilho: fluxo=%+.0f%% (perfil %+.0f%% | recente %+.0f%%) mín=%.0f%% | permissão=%s | sessão=%s | spread=%s | último bloqueio=%s | continuação=%s",
               g_domTrig * 100.0, g_dom * 100.0, g_domRecent * 100.0,
               (((ENUM_TIMEFRAMES)Period() == PERIOD_M1) ? InpM1MinDominance : InpM5MinDominance) * 100.0,
               TradingAllowed() ? "OK" : TradeBlockReason(), SessionOK() ? "OK" : "FORA", SpreadOK() ? "OK" : "ALTO",
               g_lastBlock, g_contWhy);
   ArrayInitialize(g_cnt, 0);
}

//==================================================================//
//                        GESTÃO                                     //
//==================================================================//
void ResetDayIfNeeded()
{
   datetime today = DayStart();
   if(today != g_lastDay)
   {
      if(InpTelemetry) WriteDailySummary(0);
      g_lastDay = today;
      g_dayStartBalance = AccountInfoDouble(ACCOUNT_BALANCE);
      g_dayStartEquity  = AccountInfoDouble(ACCOUNT_EQUITY);
      g_dayPeakEquity   = g_dayStartEquity;
      g_dailyHit = false;
      g_dailyLossHit = false;
      
      // Reseta acumuladores assíncronos
      g_dailyAccumulatedProfit = 0.0;
      g_dailyGrossProfit       = 0.0;
      g_dailyGrossLoss         = 0.0;
      g_dailyTrades = 0; g_dailyWins = 0; g_dailyLosses = 0;

      RotateCSVsIfNewDay();
   }
}

void CheckPerTradeTarget()
{
   if(InpTargetPerTrade <= 0) return;
   for(int i = PositionsTotal()-1; i >= 0; i--)
   {
      ulong tk = PositionGetTicket(i); if(tk == 0) continue;
      if(PositionGetInteger(POSITION_MAGIC) != InpMagic) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      double p = PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP);
      if(p >= InpTargetPerTrade)
      {
         if(trade.PositionClose(tk))
         {
            SignalContext ctx; FillMarketContext(ctx, (ENUM_TIMEFRAMES)Period(), g_atr);
            ctx.decision="EXIT"; ctx.entry_reason="TARGET_PER_TRADE";
            LogDecision(ctx,"EXIT", StringFormat("%I64u", tk));
         }
      }
   }
}

void CheckDailyTarget()
{
   if(InpDailyTarget <= 0) return;
   if(g_dailyAccumulatedProfit >= InpDailyTarget && !g_dailyHit)
   {
      g_dailyHit = true;
      SignalContext ctx; FillMarketContext(ctx, (ENUM_TIMEFRAMES)Period(), g_atr);
      ctx.decision="EXIT"; ctx.entry_reason="DAILY_GOAL_HIT";
      LogDecision(ctx,"EXIT");
      CloseAllPositions("meta diária");
   }
}

// Limite de perda diária (fechado + flutuante). Fecha tudo e bloqueia novas entradas até o dia seguinte.
void CheckDailyLoss()
{
   if(InpDailyMaxLoss <= 0 || g_dailyLossHit) return;

   double floating = 0.0;
   for(int i = 0; i < PositionsTotal(); i++)
   {
      ulong tk = PositionGetTicket(i); if(tk == 0) continue;
      if(PositionGetInteger(POSITION_MAGIC) != InpMagic) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      floating += PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP);
   }

   double dayNet = g_dailyAccumulatedProfit + floating;
   if(dayNet > -InpDailyMaxLoss) return;

   g_dailyLossHit = true;
   PrintFormat("AurumSage: LIMITE DE PERDA DIÁRIA atingido (%.2f). Posições fechadas; sem novas entradas até amanhã.", dayNet);
   SignalContext ctx; GetContext(ctx, (ENUM_TIMEFRAMES)Period());
   ctx.decision = "EXIT"; ctx.entry_reason = "DAILY_LOSS_LIMIT"; ctx.block_reason = "DAILY_LOSS_LIMIT";
   LogDecision(ctx, "EXIT");
   CloseAllPositions("limite de perda diária");
}

void CloseAllPositions(string reason)
{
   for(int i = PositionsTotal()-1; i >= 0; i--)
   {
      ulong tk = PositionGetTicket(i); if(tk == 0) continue;
      if(PositionGetInteger(POSITION_MAGIC) != InpMagic) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if(!trade.PositionClose(tk))
         PrintFormat("AurumSage: falha ao fechar #%I64u (%s) retcode=%u %s", tk, reason,
                     trade.ResultRetcode(), trade.ResultRetcodeDescription());
   }
}

// Trailing: preserva o TP (antes PositionModify(...,0) APAGAVA o take profit) e respeita o stops level
void ManageTrailing()
{
   double stopLevel = (double)SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL) * _Point;

   for(int i = PositionsTotal()-1; i >= 0; i--)
   {
      ulong tk = PositionGetTicket(i); if(tk == 0) continue;
      if(PositionGetInteger(POSITION_MAGIC) != InpMagic) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;

      long   type = PositionGetInteger(POSITION_TYPE);
      double open = PositionGetDouble(POSITION_PRICE_OPEN);
      double sl   = PositionGetDouble(POSITION_SL);
      double tp   = PositionGetDouble(POSITION_TP);
      double vol  = PositionGetDouble(POSITION_VOLUME);
      double prof = PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP);
      if(prof < InpTrailStart) continue;

      double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
      double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);

      double dP = MoneyToPrice(InpTrailDistance, vol);
      if(dP <= 0) continue;
      dP = MathMax(dP, stopLevel + (ask - bid) + 2 * _Point);   // nunca mais perto que o servidor aceita

      double minStep = MathMax(MoneyToPrice(InpTrailStep, vol), _Point);

      if(type == POSITION_TYPE_BUY)
      {
         double nSL = NormalizeDouble(bid - dP, _Digits);
         if(nSL > open && (sl == 0.0 || NormalizeDouble(nSL - sl, _Digits) >= minStep))
            if(!trade.PositionModify(tk, nSL, tp))
               PrintFormat("AurumSage: trailing falhou #%I64u retcode=%u %s", tk, trade.ResultRetcode(), trade.ResultRetcodeDescription());
      }
      else
      {
         double nSL = NormalizeDouble(ask + dP, _Digits);
         if(nSL < open && (sl == 0.0 || NormalizeDouble(sl - nSL, _Digits) >= minStep))
            if(!trade.PositionModify(tk, nSL, tp))
               PrintFormat("AurumSage: trailing falhou #%I64u retcode=%u %s", tk, trade.ResultRetcode(), trade.ResultRetcodeDescription());
      }
   }
}

//==================================================================//
//                       MARCAÇÕES NO GRÁFICO                        //
//==================================================================//
void DeleteByPrefix(string p)
{
   for(int i = ObjectsTotal(0)-1; i >= 0; i--)
   {
      string nm = ObjectName(0, i);
      if(StringFind(nm, p) == 0) ObjectDelete(0, nm);
   }
}

void DrawHLine(string nm, double price, color c, int style, int w, string tip)
{
   if(ObjectFind(0, nm) < 0) ObjectCreate(0, nm, OBJ_HLINE, 0, 0, price);
   ObjectSetDouble (0, nm, OBJPROP_PRICE, price);
   ObjectSetInteger(0, nm, OBJPROP_COLOR, c);
   ObjectSetInteger(0, nm, OBJPROP_STYLE, style);
   ObjectSetInteger(0, nm, OBJPROP_WIDTH, w);
   ObjectSetInteger(0, nm, OBJPROP_BACK, true);
   ObjectSetInteger(0, nm, OBJPROP_SELECTABLE, false);
   ObjectSetString (0, nm, OBJPROP_TOOLTIP, tip);
}

void DrawTextInside(string nm, ENUM_TIMEFRAMES tf, double price, string text, color c, int size, int anchor)
{
   int bars = Bars(_Symbol, tf);
   int off = InpLabelBarOffset; if(off >= bars) off = bars - 1; if(off < 1) off = 1;
   datetime t = iTime(_Symbol, tf, off);
   if(ObjectFind(0, nm) < 0) ObjectCreate(0, nm, OBJ_TEXT, 0, t, price);
   ObjectSetInteger(0, nm, OBJPROP_TIME, t);
   ObjectSetDouble (0, nm, OBJPROP_PRICE, price);
   ObjectSetString (0, nm, OBJPROP_TEXT, text);
   ObjectSetInteger(0, nm, OBJPROP_COLOR, c);
   ObjectSetInteger(0, nm, OBJPROP_FONTSIZE, size);
   ObjectSetString (0, nm, OBJPROP_FONT, FONT_MONO);
   ObjectSetInteger(0, nm, OBJPROP_ANCHOR, anchor);
   ObjectSetInteger(0, nm, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, nm, OBJPROP_BACK, false);
}

void DrawTextAtBar(string nm, ENUM_TIMEFRAMES tf, int barOffset, double price,
                   string text, color c, int size, int anchor)
{
   int bars = Bars(_Symbol, tf);
   if(barOffset >= bars) barOffset = bars - 1;
   if(barOffset < 0) barOffset = 0;
   datetime t = iTime(_Symbol, tf, barOffset);
   if(ObjectFind(0, nm) < 0) ObjectCreate(0, nm, OBJ_TEXT, 0, t, price);
   ObjectSetInteger(0, nm, OBJPROP_TIME, t);
   ObjectSetDouble (0, nm, OBJPROP_PRICE, price);
   ObjectSetString (0, nm, OBJPROP_TEXT, text);
   ObjectSetInteger(0, nm, OBJPROP_COLOR, c);
   ObjectSetInteger(0, nm, OBJPROP_FONTSIZE, size);
   ObjectSetString (0, nm, OBJPROP_FONT, FONT_MONO);
   ObjectSetInteger(0, nm, OBJPROP_ANCHOR, anchor);
   ObjectSetInteger(0, nm, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, nm, OBJPROP_BACK, false);
}

void DrawVolumeProfileMarkings()
{
   ENUM_TIMEFRAMES tf = (ENUM_TIMEFRAMES)Period();
   if(tf != PERIOD_M1 && tf != PERIOD_M5) return;
   if(ArraySize(g_bins) == 0) return;

   string sig = StringFormat("vp_%.5f_%.5f_%.5f_%.3f", g_poc, g_vah, g_val, g_dom);
   if(sig == g_lastMarkSig && ObjectsTotal(0, 0, -1) > 0) return;
   g_lastMarkSig = sig;

   DeleteByPrefix(PFX + "vp_");

   DrawHLine(PFX + "vp_poc", g_poc, CLR_WARN, STYLE_SOLID, 2, "POC");
   DrawTextInside(PFX + "vp_t_poc", tf, g_poc, "◆ POC  " + DoubleToString(g_poc, _Digits), CLR_WARN, 8, ANCHOR_LEFT);
   DrawHLine(PFX + "vp_vah", g_vah, InpPanelAccent, STYLE_DASH, 1, "VAH");
   DrawTextInside(PFX + "vp_t_vah", tf, g_vah, "▲ VAH  " + DoubleToString(g_vah, _Digits), InpPanelAccent, 8, ANCHOR_LEFT);
   DrawHLine(PFX + "vp_val", g_val, CLR_DOWN, STYLE_DASH, 1, "VAL");
   DrawTextInside(PFX + "vp_t_val", tf, g_val, "▼ VAL  " + DoubleToString(g_val, _Digits), CLR_DOWN, 8, ANCHOR_LEFT);

   if(InpShowHVN)
   {
      int n = ArraySize(g_bins);
      double avg = 0.0;
      for(int i = 0; i < n; i++) avg += g_bins[i].volume;
      avg /= (double)n;
      double cutoff = avg * InpHVNThreshold;

      int idxs[]; double vols[];
      ArrayResize(idxs, 0); ArrayResize(vols, 0);
      for(int i = 0; i < n; i++)
         if(g_bins[i].volume >= cutoff)
         {
            int sz = ArraySize(idxs);
            ArrayResize(idxs, sz+1); ArrayResize(vols, sz+1);
            idxs[sz] = i; vols[sz] = g_bins[i].volume;
         }
      int m = ArraySize(idxs);
      for(int i = 0; i < m-1; i++)
         for(int j = 0; j < m-1-i; j++)
            if(vols[j] < vols[j+1])
            {
               double tv = vols[j]; vols[j]=vols[j+1]; vols[j+1]=tv;
               int ti = idxs[j]; idxs[j]=idxs[j+1]; idxs[j+1]=ti;
            }

      int lim = MathMin(m, InpMaxHVN);
      for(int k = 0; k < lim; k++)
      {
         int i = idxs[k];
         double mid = (g_bins[i].priceLow + g_bins[i].priceHigh) / 2.0;
         double tt = g_bins[i].buyVolume + g_bins[i].sellVolume;
         double d = (tt > 0) ? (g_bins[i].buyVolume - g_bins[i].sellVolume) / tt : 0.0;
         color c = (d >= 0.15) ? CLR_UP : (d <= -0.15 ? CLR_DOWN : CLR_MUTED);
         int w = (g_bins[i].volume > avg*2.5) ? 3 : (g_bins[i].volume > avg*2.0 ? 2 : 1);
         DrawHLine(PFX + "vp_hvn_" + IntegerToString(k), mid, c, STYLE_SOLID, w, "HVN");
      }
   }
}

void DrawDominanceTag()
{
   ENUM_TIMEFRAMES tf = (ENUM_TIMEFRAMES)Period();
   if(tf != PERIOD_M1 && tf != PERIOD_M5) return;
   double price = (SymbolInfoDouble(_Symbol,SYMBOL_BID)+SymbolInfoDouble(_Symbol,SYMBOL_ASK))/2.0;
   color c; string t;
   if(g_dom > 0.10)       { c = CLR_UP;    t = "COMPRADORES"; }
   else if(g_dom < -0.10) { c = CLR_DOWN;  t = "VENDEDORES"; }
   else                   { c = CLR_MUTED; t = "EQUILÍBRIO"; }
   string text = StringFormat("◉ Dominância %+.0f%% — %s", g_dom*100, t);
   DrawTextAtBar(PFX + "domtag_txt", tf, InpDomTagBar, price, text, c, 8, ANCHOR_LEFT);
}

void DrawTrappedTag()
{
   ENUM_TIMEFRAMES tf = (ENUM_TIMEFRAMES)Period();
   if(tf != PERIOD_M1 && tf != PERIOD_M5) return;
   if(g_trappedSellPL <= 0) ObjectDelete(0, PFX + "trap_sell");
   if(g_trappedBuyPL  <= 0) ObjectDelete(0, PFX + "trap_buy");
   if(g_trappedSellPL > 0)
   {
      string s = StringFormat("Vendedores presos (P&L %s)", FormatBig(g_trappedSellPL));
      DrawTextAtBar(PFX + "trap_sell", tf, InpDomTagBar, g_trappedSellPrice, s, CLR_UP, 7, ANCHOR_LEFT);
   }
   if(g_trappedBuyPL > 0)
   {
      string s = StringFormat("Compradores presos (P&L %s)", FormatBig(g_trappedBuyPL));
      DrawTextAtBar(PFX + "trap_buy", tf, InpDomTagBar, g_trappedBuyPrice, s, CLR_DOWN, 7, ANCHOR_LEFT);
   }
}

void DrawPositionMarkings()
{
   static ulong lastTicket = 0;
   static double lastEntry = 0, lastSL = 0, lastTP = 0;
   ulong curTicket = 0; double curEntry = 0, curSL = 0, curTP = 0;
   for(int i = 0; i < PositionsTotal(); i++)
   {
      ulong tk = PositionGetTicket(i); if(tk == 0) continue;
      if(PositionGetInteger(POSITION_MAGIC) != InpMagic) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      curTicket = tk;
      curEntry = PositionGetDouble(POSITION_PRICE_OPEN);
      curSL    = PositionGetDouble(POSITION_SL);
      curTP    = PositionGetDouble(POSITION_TP);
      break;
   }

   if(curTicket == lastTicket && curEntry == lastEntry &&
      curSL == lastSL && curTP == lastTP) return;
   lastTicket = curTicket; lastEntry = curEntry; lastSL = curSL; lastTP = curTP;

   DeleteByPrefix(PFX + "mk_");
   if(curTicket == 0) return;

   ENUM_TIMEFRAMES tf = (ENUM_TIMEFRAMES)Period();
   long   type = PositionGetInteger(POSITION_TYPE);
   string base = PFX + "mk_" + IntegerToString((long)curTicket) + "_";
   color  ec   = (type == POSITION_TYPE_BUY) ? CLR_UP : CLR_DOWN;
   string lbl  = (type == POSITION_TYPE_BUY) ? "▲ BUY" : "▼ SELL";
   DrawHLine(base+"e", curEntry, ec, STYLE_SOLID, 2, "Entry");
   DrawTextInside(base+"te", tf, curEntry, lbl + "  " + DoubleToString(curEntry, _Digits), ec, 8, ANCHOR_LEFT);
   if(curSL > 0)
   {
      DrawHLine(base+"s", curSL, CLR_DOWN, STYLE_DOT, 1, "SL");
      DrawTextInside(base+"ts", tf, curSL, "✕ SL  " + DoubleToString(curSL, _Digits), CLR_DOWN, 7, ANCHOR_LEFT);
   }
   if(curTP > 0)
   {
      DrawHLine(base+"t", curTP, CLR_UP, STYLE_DASH, 1, "TP");
      DrawTextInside(base+"tt", tf, curTP, "◎ TP  " + DoubleToString(curTP, _Digits), CLR_UP, 7, ANCHOR_LEFT);
   }
}

//==================================================================//
//                    PANEL — PRIMITIVAS STARC                       //
//==================================================================//
color PanelLevelColor(int level)
{
   switch(level)
   {
      case 3: return CLR_UP;
      case 2: return CLR_DOWN;
      case 1: return CLR_WARN;
   }
   return InpPanelAccent;
}

void PanelRect(string name, int x, int y, int w, int h, color bg, color border)
{
   string n = PFX + name;
   if(ObjectFind(0, n) < 0) ObjectCreate(0, n, OBJ_RECTANGLE_LABEL, 0, 0, 0);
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
   ObjectSetInteger(0, n, OBJPROP_WIDTH, 1);
   ObjectSetInteger(0, n, OBJPROP_BACK, false);
   ObjectSetInteger(0, n, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, n, OBJPROP_HIDDEN, true);
}

void PanelText(string name, string text, int x, int y, int size, color clr, string font, ENUM_ANCHOR_POINT anchor)
{
   string n = PFX + name;
   if(ObjectFind(0, n) < 0) ObjectCreate(0, n, OBJ_LABEL, 0, 0, 0);
   ObjectSetInteger(0, n, OBJPROP_CORNER, CORNER_LEFT_UPPER);
   ObjectSetInteger(0, n, OBJPROP_ANCHOR, anchor);
   ObjectSetInteger(0, n, OBJPROP_XDISTANCE, x);
   ObjectSetInteger(0, n, OBJPROP_YDISTANCE, y);
   ObjectSetInteger(0, n, OBJPROP_COLOR, clr);
   ObjectSetInteger(0, n, OBJPROP_FONTSIZE, size);
   ObjectSetInteger(0, n, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, n, OBJPROP_HIDDEN, true);
   ObjectSetString(0, n, OBJPROP_FONT, font);
   ObjectSetString(0, n, OBJPROP_TEXT, text);
}

void PanelButton(string name, string text, int x, int y, int w, int h, int size, color txtClr, color bdClr)
{
   string n = PFX + name;
   if(ObjectFind(0, n) < 0) ObjectCreate(0, n, OBJ_BUTTON, 0, 0, 0);
   ObjectSetInteger(0, n, OBJPROP_CORNER, CORNER_LEFT_UPPER);
   ObjectSetInteger(0, n, OBJPROP_XDISTANCE, x);
   ObjectSetInteger(0, n, OBJPROP_YDISTANCE, y);
   ObjectSetInteger(0, n, OBJPROP_XSIZE, w);
   ObjectSetInteger(0, n, OBJPROP_YSIZE, h);
   ObjectSetInteger(0, n, OBJPROP_BGCOLOR, CLR_CARD);
   ObjectSetInteger(0, n, OBJPROP_BORDER_COLOR, bdClr);
   ObjectSetInteger(0, n, OBJPROP_COLOR, txtClr);
   ObjectSetInteger(0, n, OBJPROP_FONTSIZE, size);
   ObjectSetInteger(0, n, OBJPROP_STATE, false);
   ObjectSetInteger(0, n, OBJPROP_BACK, false);
   ObjectSetInteger(0, n, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, n, OBJPROP_HIDDEN, true);
   ObjectSetString(0, n, OBJPROP_FONT, FONT_UI_B);
   ObjectSetString(0, n, OBJPROP_TEXT, text);
}

void PanelBar(string name, int x, int y, int w, int h, double pct, color fill, color track)
{
   if(pct < 0.0) pct = 0.0;
   if(pct > 100.0) pct = 100.0;
   PanelRect(name+"_T", x, y, w, h, track, track);
   int fw = (int)MathRound(w * pct / 100.0);
   if(fw < 1) { PanelRect(name+"_F", x, y, 1, h, track, track); return; }
   if(fw > w) fw = w;
   PanelRect(name+"_F", x, y, fw, h, fill, fill);
}

void PanelRow(string id, string caption, string value, int x, int y, int wRight, color valueClr)
{
   PanelText(id+"_C", caption, x, y, 8, CLR_MUTED, FONT_UI, ANCHOR_LEFT_UPPER);
   PanelText(id+"_V", value, x+wRight, y-1, 9, valueClr, FONT_MONO, ANCHOR_RIGHT_UPPER);
}

//==================================================================//
//                   HELPERS DE APRESENTAÇÃO                         //
//==================================================================//
string PtsText(double pts) { return StringFormat("%.0fp", pts); }

string MoneyText(double v)
{
   if(v >= 0) return StringFormat("+$%.2f", v);
   return StringFormat("-$%.2f", MathAbs(v));
}

string ModeText()
{
   ENUM_TIMEFRAMES tf = (ENUM_TIMEFRAMES)Period();
   if(tf == PERIOD_M1) return "M1 SCALP";
   if(tf == PERIOD_M5) return "M5 SWING";
   return "UNKNOWN";
}

string StateToString()
{
   if(g_dailyLossHit)            return "LIMITE PERDA";
   if(g_dailyHit)                return "META DIA";
   if(HasOpenPosition())         return "EM TRADE";
   if(!SessionOK())              return "FORA";
   if(!SpreadOK())               return "SPREAD";
   if(!TradingAllowed())         return "BLOQUEADO";
   if(MathAbs(g_domTrig) >= 0.25) return "PRONTO";
   return "AGUARDA";
}

int ServerLocalDeltaMinutes()
{
   datetime srv = TimeTradeServer(); if(srv <= 0) srv = TimeCurrent();
   datetime loc = TimeLocal();
   if(srv <= 0 || loc <= 0) return 0;
   return (int)MathRound((double)((long)srv - (long)loc) / 60.0);
}

string DeltaHoursText(int deltaMin)
{
   string sign = (deltaMin < 0 ? "-" : "+");
   int a = (int)MathAbs((double)deltaMin);
   int h = a/60, m = a%60;
   if(m == 0) return sign + IntegerToString(h) + "h";
   return sign + IntegerToString(h) + "h" + StringFormat("%02d", m);
}

void UpdateClock(int X, int Y, int W, int cy)
{
   int rightX = X + W - 16;
   datetime srv = TimeTradeServer(); if(srv <= 0) srv = TimeCurrent();
   datetime loc = TimeLocal();
   int delta = ServerLocalDeltaMinutes();
   string srvTxt = (srv > 0) ? TimeToString(srv, TIME_MINUTES|TIME_SECONDS) : "--:--:--";
   string locTxt = (loc > 0) ? TimeToString(loc, TIME_MINUTES|TIME_SECONDS) : "--:--:--";

   PanelText("CLK_SC", "CORRETORA", X+16,  cy+1, 7, CLR_MUTED, FONT_UI, ANCHOR_LEFT_UPPER);
   PanelText("CLK_SV", srvTxt,      X+80,  cy,   8, CLR_TXT,   FONT_MONO, ANCHOR_LEFT_UPPER);
   PanelText("CLK_LC", "LOCAL",     X+160, cy+1, 7, CLR_MUTED, FONT_UI, ANCHOR_LEFT_UPPER);
   PanelText("CLK_LV", locTxt,      X+198, cy,   8, InpPanelAccent, FONT_MONO, ANCHOR_LEFT_UPPER);
   PanelText("CLK_INFO", DeltaHoursText(delta), rightX, cy+1, 7, CLR_MUTED, FONT_UI, ANCHOR_RIGHT_UPPER);
}

//==================================================================//
//                     DIAGNÓSTICO DE ESTADO                         //
//==================================================================//
void GetActivityStatus(string &head, string &det, int &level)
{
   if(g_dailyLossHit)
   {
      head = "LIMITE DE PERDA DIÁRIA";
      det  = "Sem novas entradas até a virada do dia";
      level = 1;
      return;
   }

   if(g_dailyHit)
   {
      head = "META DIÁRIA ATINGIDA";
      det  = "Sem novas entradas até a virada do dia";
      level = 3;
      return;
   }

   if(HasOpenPosition())
   {
      for(int i = 0; i < PositionsTotal(); i++)
      {
         ulong tk = PositionGetTicket(i); if(tk == 0) continue;
         if(PositionGetInteger(POSITION_MAGIC) != InpMagic) continue;
         if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
         long type = PositionGetInteger(POSITION_TYPE);
         double prof = PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP);
         string dir = (type == POSITION_TYPE_BUY) ? "COMPRA" : "VENDA";
         head = "POSIÇÃO ABERTA - " + dir;
         det  = StringFormat("Resultado %s   Lote %.2f",
                             MoneyText(prof), PositionGetDouble(POSITION_VOLUME));
         level = (prof >= 0) ? 3 : 1;
         return;
      }
   }

   if(!TradingAllowed())
   {
      head = "NEGOCIAÇÃO BLOQUEADA";
      det  = TradeBlockReason();
      level = 2;
      return;
   }

   if(InpMaxTradesPerDay > 0 && g_dailyTrades >= InpMaxTradesPerDay)
   {
      head = "LIMITE DE OPERAÇÕES DO DIA";
      det  = StringFormat("%d de %d operações", g_dailyTrades, InpMaxTradesPerDay);
      level = 1;
      return;
   }

   if(!SessionOK())
   {
      head = "FORA DA JANELA DE HORÁRIO";
      det  = StringFormat("Permitido %02d:00 - %02d:00 (servidor)", InpSessionStart, InpSessionEnd);
      level = 2;
      return;
   }

   if(!SpreadOK())
   {
      long spr = SymbolInfoInteger(_Symbol, SYMBOL_SPREAD);
      string adaptive = "";
      if(InpUseAdaptiveSpread && g_atr > 0)
         adaptive = StringFormat("  adapt %.0fp", g_atr/_Point/InpSpreadATRDivisor);
      head = "SPREAD ACIMA DO LIMITE";
      det  = StringFormat("Atual %dpt  limite %dpt%s", (int)spr, InpMaxSpreadPts, adaptive);
      level = 2;
      return;
   }

   if(g_atr <= 0 || ArraySize(g_bins) == 0)
   {
      head = "AGUARDANDO DADOS DE MERCADO";
      det  = "Histórico insuficiente para calcular o perfil";
      level = 1;
      return;
   }

   datetime lastTrade = ((ENUM_TIMEFRAMES)Period() == PERIOD_M1) ? g_lastTradeM1 : g_lastTradeM5;
   int cdSec = ((ENUM_TIMEFRAMES)Period() == PERIOD_M1) ? InpM1CooldownSec : InpM5CooldownSec;
   if(lastTrade > 0 && (TimeCurrent() - lastTrade) < cdSec)
   {
      head = "COOLDOWN ENTRE OPERAÇÕES";
      det  = StringFormat("Libera em %ds", cdSec - (int)(TimeCurrent() - lastTrade));
      level = 1;
      return;
   }

   // Mesma ordem de decisão do robô: 1) perto de um nível? 2) fluxo suficiente?
   double minDomP = (((ENUM_TIMEFRAMES)Period() == PERIOD_M1) ? InpM1MinDominance : InpM5MinDominance);
   bool   nearLvl = (g_tolPts > 0 && g_distLevelPts <= g_tolPts);

   if(!nearLvl)
   {
      head = "AGUARDANDO PREÇO NO NÍVEL";
      det  = StringFormat("Dist %.0fp  tol %.0fp", g_distLevelPts, g_tolPts);
      if(InpUseContinuation) det += "  |  Cont: " + ((g_contWhy != "") ? g_contWhy : "avaliando");
      level = 1;
      return;
   }

   if(MathAbs(g_domTrig) < minDomP)
   {
      head = "NO NÍVEL - FLUXO FRACO";
      det  = StringFormat("Fluxo %+.0f%%  (mín %.0f%%)", g_domTrig * 100, minDomP * 100);
      level = 1;
      return;
   }

   string dir = (g_domTrig > 0) ? "COMPRA" : "VENDA";
   head = "SETUP QUALIFICADO - " + dir;
   det  = StringFormat("Fluxo %+.0f%%  aguarda candle a favor  ATR %.0fp", g_domTrig * 100, g_atr/_Point);
   level = 3;
}

//==================================================================//
//                       UPDATE PANEL                                //
//==================================================================//
void UpdatePanel()
{
   if(!gUIEnabled || !InpShowPanel) return;

   static ulong lastDraw = 0;
   ulong nowMs = GetTickCount64();
   if(!gPanelForceRedraw && lastDraw > 0 && (nowMs - lastDraw) < 200) return;
   gPanelForceRedraw = false;
   lastDraw = nowMs;

   long spr = SymbolInfoInteger(_Symbol, SYMBOL_SPREAD);
   double atrPts = (g_atr > 0) ? g_atr / _Point : 0.0;
   bool spreadOk = SpreadOK();

   bool hasPos = false;
   double posLot = 0, posEntry = 0, posSL = 0, posTP = 0, posProfit = 0;
   long posType = 0;
   for(int i = 0; i < PositionsTotal(); i++)
   {
      ulong tk = PositionGetTicket(i); if(tk == 0) continue;
      if(PositionGetInteger(POSITION_MAGIC) != InpMagic) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      posLot = PositionGetDouble(POSITION_VOLUME);
      posEntry = PositionGetDouble(POSITION_PRICE_OPEN);
      posSL = PositionGetDouble(POSITION_SL);
      posTP = PositionGetDouble(POSITION_TP);
      posProfit = PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP);
      posType = PositionGetInteger(POSITION_TYPE);
      hasPos = true;
      break;
   }

   string head = "", det = ""; int level = 0;
   GetActivityStatus(head, det, level);
   color accent = PanelLevelColor(level);

   int X = InpPanelX, Y = InpPanelY, W = PW;
   int bodyH = (gPanelMinimized ? 108 : 570);

   PanelRect("BG",     X, Y, W, bodyH, CLR_BG, CLR_LINE);
   PanelRect("TOPACC", X, Y, W, 3, InpPanelAccent, InpPanelAccent);
   PanelRect("HEADER", X+1, Y+3, W-2, 52, CLR_CARD_ALT, CLR_CARD_ALT);
   PanelRect("BOTACC", X+1, Y+bodyH-3, W-2, 2, CLR_LINE, CLR_LINE);

   PanelText("TITLE", "◆ " + EA_NAME + " PRO", X+14, Y+16, 10, CLR_TXT, FONT_UI_B, ANCHOR_LEFT_UPPER);

   string pillTxt = StateToString();
   PanelRect("PILL", X+W-152, Y+17, 104, 24, CLR_BG, accent);
   PanelText("PILLTXT", pillTxt, X+W-100, Y+29, 8, accent, FONT_UI_B, ANCHOR_CENTER);

   PanelButton("BTN_TOGGLE", (gPanelMinimized ? "+" : "-"), X+W-40, Y+17, 26, 24, 11, InpPanelAccent, InpPanelAccent);

   if(gPanelMinimized)
   {
      color dClr = (g_dailyAccumulatedProfit > 0) ? CLR_UP : (g_dailyAccumulatedProfit < 0 ? CLR_DOWN : CLR_MUTED);
      color fClr = (posProfit > 0) ? CLR_UP : (posProfit < 0 ? CLR_DOWN : CLR_MUTED);

      PanelText("MDAYC", "DIA", X+14, Y+35, 7, CLR_MUTED, FONT_UI, ANCHOR_LEFT_UPPER);
      PanelText("MDAYV", MoneyText(g_dailyAccumulatedProfit), X+44, Y+34, 8, dClr, FONT_MONO, ANCHOR_LEFT_UPPER);

      PanelText("MFLTC", "FLOAT", X+116, Y+35, 7, CLR_MUTED, FONT_UI, ANCHOR_LEFT_UPPER);
      PanelText("MFLTV", (hasPos ? MoneyText(posProfit) : "--"), X+160, Y+34, 8, fClr, FONT_MONO, ANCHOR_LEFT_UPPER);

      string mHead = head;
      if(StringLen(mHead) > 38) mHead = StringSubstr(mHead, 0, 38);

      PanelRect("MSTCARD", X+1, Y+57, W-2, 26, CLR_CARD, CLR_LINE);
            PanelRect("MSTACC",  X+1, Y+57, 3, 26, accent, accent);
      PanelText("MSTHEAD", mHead, X+16, Y+64, 8, accent, FONT_UI_B, ANCHOR_LEFT_UPPER);
      PanelText("MSTSPR", "SPR " + PtsText((double)spr), X+W-16, Y+64, 7,
                (spreadOk ? CLR_MUTED : CLR_DOWN), FONT_UI, ANCHOR_RIGHT_UPPER);

      PanelRect("MCLKCARD", X+1, Y+85, W-2, 20, CLR_CARD_ALT, CLR_CARD_ALT);
      UpdateClock(X, Y, W, Y+87);

      ChartRedraw(0);
      return;
   }

   // ──────────── PAINEL EXPANDIDO ────────────
   PanelText("SUB", _Symbol + "  |  " + ModeText() + "  |  v" + EA_VERSION +
             "  |  MAGIC " + IntegerToString((int)InpMagic),
             X+14, Y+34, 7, CLR_MUTED, FONT_UI, ANCHOR_LEFT_UPPER);

   PanelRect("STCARD", X+1, Y+61, W-2, 56, CLR_CARD, CLR_LINE);
   PanelRect("STACC",  X+1, Y+61, 3, 56, accent, accent);
   PanelText("STHEAD", head, X+16, Y+70, 10, accent, FONT_UI_B, ANCHOR_LEFT_UPPER);
   PanelText("STDET",  det,  X+16, Y+92, 8, CLR_MUTED, FONT_UI, ANCHOR_LEFT_UPPER);

   int tw = (W-8)/3;
   string domTxt; color domClr;
   double minDomT = (((ENUM_TIMEFRAMES)Period() == PERIOD_M1) ? InpM1MinDominance : InpM5MinDominance);
   if(g_domTrig >= minDomT)       { domTxt = "COMPRA"; domClr = CLR_UP; }
   else if(g_domTrig <= -minDomT) { domTxt = "VENDA";  domClr = CLR_DOWN; }
   else                   { domTxt = "NEUTRO"; domClr = CLR_MUTED; }

   color spreadClr = spreadOk ? CLR_UP : CLR_DOWN;

   PanelRect("T1", X+1, Y+123, tw, 36, CLR_CARD, CLR_LINE);
   PanelText("T1C", "MODO", X+11, Y+129, 7, CLR_MUTED, FONT_UI, ANCHOR_LEFT_UPPER);
   PanelText("T1V", ModeText(), X+11, Y+142, 9, InpPanelAccent, FONT_UI_B, ANCHOR_LEFT_UPPER);

   PanelRect("T2", X+5+tw, Y+123, tw, 36, CLR_CARD, CLR_LINE);
   PanelText("T2C", "VIÉS", X+15+tw, Y+129, 7, CLR_MUTED, FONT_UI, ANCHOR_LEFT_UPPER);
   PanelText("T2V", StringFormat("%s %.0f%%", domTxt, g_domTrig*100),
             X+15+tw, Y+142, 9, domClr, FONT_UI_B, ANCHOR_LEFT_UPPER);

   PanelRect("T3", X+9+2*tw, Y+123, tw, 36, CLR_CARD, CLR_LINE);
   PanelText("T3C", "SPREAD / ATR", X+19+2*tw, Y+129, 7, CLR_MUTED, FONT_UI, ANCHOR_LEFT_UPPER);
   PanelText("T3V", StringFormat("%dp | %.0fp", (int)spr, atrPts),
             X+19+2*tw, Y+142, 9, spreadClr, FONT_UI_B, ANCHOR_LEFT_UPPER);

   PanelText("SEC1", "S E T U P   D E   E N T R A D A", X+6, Y+167, 7, CLR_MUTED, FONT_UI, ANCHOR_LEFT_UPPER);
   PanelRect("SCARD", X+1, Y+180, W-2, 86, CLR_CARD, CLR_LINE);

   int bx = X+16, bw = W-32, rightX = X+W-16;

   PanelText("L1C", "NÍVEIS", X+16, Y+190, 8, CLR_MUTED, FONT_UI, ANCHOR_LEFT_UPPER);
   PanelText("L1A", "POC " + DoubleToString(g_poc, _Digits), X+76, Y+190, 8, CLR_WARN, FONT_MONO, ANCHOR_LEFT_UPPER);
   PanelText("L1B", "VAH " + DoubleToString(g_vah, _Digits), X+178, Y+190, 8, InpPanelAccent, FONT_MONO, ANCHOR_LEFT_UPPER);
   PanelText("L1C2", "VAL " + DoubleToString(g_val, _Digits), X+280, Y+190, 8, CLR_DOWN, FONT_MONO, ANCHOR_LEFT_UPPER);
   PanelText("L1V", PtsText((g_vah - g_val)/_Point), rightX, Y+189, 8, CLR_MUTED, FONT_MONO, ANCHOR_RIGHT_UPPER);

   double binSize = (g_atr > 0)
                    ? g_atr * (((ENUM_TIMEFRAMES)Period() == PERIOD_M1) ? InpM1BinAtrMult : InpM5BinAtrMult) / _Point
                    : 0;
   PanelText("L2C", "ATR / BIN", X+16, Y+216, 8, CLR_MUTED, FONT_UI, ANCHOR_LEFT_UPPER);
   PanelText("L2T", StringFormat("%.0fp / %.0fp", atrPts, binSize),
             X+92, Y+216, 8, CLR_TXT, FONT_MONO, ANCHOR_LEFT_UPPER);
   PanelText("L2V", IntegerToString(ArraySize(g_bins)) + " bins",
             rightX, Y+215, 8, CLR_UP, FONT_MONO, ANCHOR_RIGHT_UPPER);
   double barPct = MathMin(100.0, (double)ArraySize(g_bins) / 200.0 * 100.0);
   PanelBar("L2B", bx, Y+231, bw, 3, barPct, CLR_UP, CLR_LINE);

   string gatTxt; color gatClr;
   if(HasOpenPosition())           { gatTxt = "EM POSIÇÃO";  gatClr = InpPanelAccent; }
   else if(!spreadOk)              { gatTxt = "SPREAD ALTO"; gatClr = CLR_DOWN; }
   else if(!SessionOK())           { gatTxt = "FORA SESSÃO"; gatClr = CLR_WARN; }
   else if(g_dailyLossHit)         { gatTxt = "LIMITE PERDA"; gatClr = CLR_DOWN; }
   else if(g_dailyHit)             { gatTxt = "META DIA";    gatClr = CLR_UP; }
   else if(!TradingAllowed())      { gatTxt = "SEM PERMISSÃO"; gatClr = CLR_DOWN; }
   else if(MathAbs(g_domTrig) >= minDomT) { gatTxt = (g_domTrig > 0) ? "DOM. COMPRA" : "DOM. VENDA"; gatClr = CLR_UP; }
   else                            { gatTxt = "AGUARDANDO";  gatClr = CLR_MUTED; }

   PanelText("L3C", "GATILHO", X+16, Y+242, 8, CLR_MUTED, FONT_UI, ANCHOR_LEFT_UPPER);
   PanelText("L3T", ModeText() + "  str " + DoubleToString(MathAbs(g_domTrig)*100, 0) + "%",
             X+92, Y+242, 8, CLR_TXT, FONT_UI, ANCHOR_LEFT_UPPER);
   PanelText("L3V", gatTxt, rightX, Y+241, 8, gatClr, FONT_MONO, ANCHOR_RIGHT_UPPER);
   PanelBar("L3B", bx, Y+257, bw, 3, MathAbs(g_domTrig)*100, gatClr, CLR_LINE);

   PanelText("SEC2", "P O S I Ç Ã O", X+6, Y+274, 7, CLR_MUTED, FONT_UI, ANCHOR_LEFT_UPPER);
   PanelText("SEC3", "R E S U L T A D O   D O   D I A", X+200, Y+274, 7, CLR_MUTED, FONT_UI, ANCHOR_LEFT_UPPER);

   PanelRect("PCARD", X+1, Y+287, 186, 106, CLR_CARD, CLR_LINE);
   PanelRect("DCARD", X+193, Y+287, 186, 106, CLR_CARD, CLR_LINE);

   int lx = X+14, lw = 158;
   int rx = X+206, rw = 158;
   int r1 = Y+297, r2 = Y+316, r3 = Y+335, r4 = Y+354, r5 = Y+373;

   string sLot   = hasPos ? DoubleToString(posLot, 2) : "--";
   string sEntry = hasPos ? DoubleToString(posEntry, _Digits) : "--";
   string sSL    = (hasPos && posSL > 0) ? DoubleToString(posSL, _Digits) : "--";
   string sTP    = (hasPos && posTP > 0) ? DoubleToString(posTP, _Digits) : "--";

   color floatClr = (posProfit > 0) ? CLR_UP : (posProfit < 0 ? CLR_DOWN : CLR_MUTED);

   PanelRow("PR1", "LOTES",     sLot,   lx, r1, lw, hasPos ? CLR_TXT : CLR_MUTED);
   PanelRow("PR2", "ENTRADA",   sEntry, lx, r2, lw, hasPos ? CLR_TXT : CLR_MUTED);
   PanelRow("PR3", "STOP",      sSL,    lx, r3, lw, hasPos ? CLR_DOWN : CLR_MUTED);
   PanelRow("PR4", "ALVO",      sTP,    lx, r4, lw, hasPos ? InpPanelAccent : CLR_MUTED);
   PanelRow("PR5", "RESULTADO", hasPos ? MoneyText(posProfit) : "--", lx, r5, lw,
            hasPos ? floatClr : CLR_MUTED);

   color netClr = (g_dailyAccumulatedProfit > 0) ? CLR_UP : (g_dailyAccumulatedProfit < 0 ? CLR_DOWN : CLR_MUTED);
   PanelRow("DR1", "GANHO",  MoneyText(g_dailyGrossProfit), rx, r1, rw, CLR_UP);
   PanelRow("DR2", "PERDA",  MoneyText(-g_dailyGrossLoss), rx, r2, rw, CLR_DOWN);
   PanelRect("DDIV", rx, Y+341, rw, 1, CLR_LINE, CLR_LINE);
   PanelRow("DR4", "LÍQUIDO", MoneyText(g_dailyAccumulatedProfit), rx, r4, rw, netClr);

   int total = g_dailyWins + g_dailyLosses;
   string wrTxt = (total > 0) ? StringFormat("  %.0f%%", (double)g_dailyWins/total*100.0) : "";
   PanelRow("DR5", "TRADES", IntegerToString(g_dailyWins) + "V " + IntegerToString(g_dailyLosses) + "P" + wrTxt,
            rx, r5, rw, CLR_MUTED);

   PanelText("SEC4", "R I S C O", X+6, Y+400, 7, CLR_MUTED, FONT_UI, ANCHOR_LEFT_UPPER);
   PanelRect("RCARD", X+1, Y+413, W-2, 76, CLR_CARD, CLR_LINE);

   double dayPct = (InpDailyTarget > 0) ? (g_dailyAccumulatedProfit / InpDailyTarget) * 100.0 : 0.0;
   if(dayPct < 0) dayPct = 0;
   if(dayPct > 100) dayPct = 100;
   color dayClr = (g_dailyAccumulatedProfit >= 0) ? CLR_UP : CLR_DOWN;

   PanelText("RK1C", "META DIÁRIA", X+16, Y+421, 8, CLR_MUTED, FONT_UI, ANCHOR_LEFT_UPPER);
   PanelText("RK1T", MoneyText(g_dailyAccumulatedProfit) + " / $" + DoubleToString(InpDailyTarget, 2),
             X+W-72, Y+420, 8, CLR_TXT, FONT_MONO, ANCHOR_RIGHT_UPPER);
   PanelText("RK1V", StringFormat("%.0f%%", dayPct), X+W-16, Y+420, 8, dayClr, FONT_MONO, ANCHOR_RIGHT_UPPER);
   PanelBar("RK1B", bx, Y+435, bw, 3, dayPct, dayClr, CLR_LINE);

   PanelText("RK2C", "META / OPERAÇÃO", X+16, Y+445, 8, CLR_MUTED, FONT_UI, ANCHOR_LEFT_UPPER);
   PanelText("RK2T", "$" + DoubleToString(InpTargetPerTrade, 2),
             X+W-72, Y+444, 8, CLR_TXT, FONT_MONO, ANCHOR_RIGHT_UPPER);
   string slTxt = "SL OFF";
   color slClr  = CLR_MUTED;
   if(InpSLMode == DIST_MONEY)       { slTxt = "SL $" + DoubleToString(InpStopLossMoney, 2);          slClr = CLR_UP; }
   else if(InpSLMode == DIST_POINTS) { slTxt = "SL " + DoubleToString(InpStopLossPoints, 0) + "p";    slClr = CLR_UP; }
   else if(InpSLMode == DIST_ATR)    { slTxt = "SL " + DoubleToString(InpStopLossATR, 1) + "xATR";    slClr = CLR_UP; }
   PanelText("RK2V", slTxt, X+W-16, Y+444, 8, slClr, FONT_MONO, ANCHOR_RIGHT_UPPER);
   double tpPct = (InpTargetPerTrade > 0) ? MathMin(100.0, MathAbs(posProfit) / InpTargetPerTrade * 100.0) : 0;
   color tpClr = (posProfit >= 0) ? CLR_UP : CLR_DOWN;
   PanelBar("RK2B", bx, Y+459, bw, 3, tpPct, tpClr, CLR_LINE);

   double marginLevel = AccountInfoDouble(ACCOUNT_MARGIN_LEVEL);
   string mTxt = (marginLevel > 0) ? StringFormat("%.0f%%", marginLevel) : "--";
   PanelText("RK3A", "MARGEM  " + mTxt, X+16, Y+471, 7, CLR_MUTED, FONT_UI, ANCHOR_LEFT_UPPER);
   PanelText("RK3B", "VEND. " + ((g_trappedSellPL > 0) ? FormatBig(g_trappedSellPL) : "--"),
             X+120, Y+471, 7, CLR_UP, FONT_UI, ANCHOR_LEFT_UPPER);
   PanelText("RK3C", "COMP. " + ((g_trappedBuyPL > 0) ? FormatBig(g_trappedBuyPL) : "--"),
             rightX, Y+471, 7, CLR_DOWN, FONT_UI, ANCHOR_RIGHT_UPPER);

   double monthPL = g_dailyAccumulatedProfit;
   color monthClr = (monthPL > 0) ? CLR_UP : (monthPL < 0 ? CLR_DOWN : CLR_MUTED);
   string protTxt = InpUseTrailing ? "TRAILING PRONTO" : "SOMENTE STOP";

   PanelText("FT1", "DIA  " + MoneyText(monthPL), X+16, Y+495, 7, monthClr, FONT_UI, ANCHOR_LEFT_UPPER);
   PanelText("FT2", protTxt, rightX, Y+495, 7,
             InpUseTrailing ? CLR_UP : CLR_MUTED, FONT_UI, ANCHOR_RIGHT_UPPER);

   PanelRect("CLKCARD", X+1, Y+509, W-2, 22, CLR_CARD_ALT, CLR_CARD_ALT);
   UpdateClock(X, Y, W, Y+511);

   ChartRedraw(0);
}
//+------------------------------------------------------------------+