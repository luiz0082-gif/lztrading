//+------------------------------------------------------------------+
//|                                       WallStreetBreaker_USD.mq5  |
//|   v2.34: Adaptive Money Trail (HWM + dist. sublinear + estrutural);|
//|          TP $ removido quando o trail ativa                      |
//|   v2.33: retry de entrada na mesma barra, filtros menos restritivos
//|   v2.32: lote normalizado, SL emergencia no servidor, checagens  |
//|   v2.31: Sem SL, TP em $, trailing em $ — telemetria CSV         |
//|          + GetSignal com range sempre calculado                  |
//|          + Fixes: TP com prioridade, slPrice>0, overnight,       |
//|            volume step na piramidacao, IsTradeAllowed            |
//+------------------------------------------------------------------+
#property copyright "WSB v2.3"
#property version   "2.34"

#include <Trade\Trade.mqh>
#include <Trade\PositionInfo.mqh>

CTrade        trade;
CPositionInfo posInfo;

//==================== INPUTS ====================
input group "=== MONEY (SEM SL -> lote fixo) ==="
input double InpFixedLot          = 0.01;
input double InpTakeProfitUsd     = 10.0;   // TP em $ - so vale ate o trail ativar (0 = sem TP)
input bool   InpUseEmergencyStop  = true;
input double InpEmergencyStopUsd  = 100.0;

input group "=== ADAPTIVE MONEY TRAIL ==="
input bool   InpTrailEnable               = true;
input double InpTrailActivationMoney      = 5.00;   // $ de lucro flutuante que ativa o trail
input bool   InpTrailRemoveTPOnActivation = true;   // trail ativo => TP removido (runner)
input bool   InpStructuralTrailEnable     = true;   // 2a fonte: stop sob HL / sobre LH

input group "=== CIRCUIT BREAKER DIARIO ==="
input double InpMaxDailyLossPct   = 5.0;
input double InpMaxDailyGainPct   = 10.0;
input int    InpMaxTradesPerDay   = 8;

input group "=== ENTRADA (breakout + volatilidade) ==="
input int    InpAtrPeriod         = 14;
input double InpBreakoutMult      = 0.95;   // ATR atual >= fator * ATR prev (0.95 = tolera leve queda)
input int    InpRangeBars         = 12;
input int    InpMinAdx            = 15;

input group "=== PIRAMIDACAO ==="
input bool   InpUsePyramiding     = true;
input int    InpMaxPyramidAdds    = 3;
input double InpPyramidStepAtr    = 1.5;
input double InpPyramidLotFactor  = 0.6;

input group "=== SESSAO ==="
input bool   InpUseSessionFilter  = true;
input int    InpStartHour         = 8;
input int    InpEndHour           = 20;

input group "=== TELEMETRIA CSV ==="
input bool   InpUseTelemetry      = true;
input int    InpHeartbeatSec      = 60;

input group "=== EXTRAS ==="
input int    InpMagicNumber       = 20250101;
input int    InpMaxHoldMinutes    = 0;      // 0 = desligado. Fecha posicao presa (sem SL) apos N min
input int    InpDeviation         = 30;     // desvio maximo em pontos
input int    InpEntryRetries      = 3;      // tentativas de entrada na mesma barra (falha transitoria)
input string InpComment           = "WSB2";

//==================== GLOBAIS ====================
int      hAtr, hAdx;
double   gAtrBuffer[], gAdxBuffer[];
datetime gLastBarTime = 0;
double   gDayStartEquity = 0;
int      gDayTrades = 0;
int      gCurrentDay = -1;

//--- entrada pendente (retry na mesma barra)
int      gPendSig = 0, gPendTries = 0;
datetime gPendBar = 0, gPendLast = 0;
double   gPAtr=0, gPAtrP=0, gPAdx=0, gPHi=0, gPLo=0, gPCp=0;
string   gPReason = "";
datetime gEmergFailLast = 0;

//--- telemetria
ulong    gSeq = 0;
datetime gLastHeartbeat = 0;

//+------------------------------------------------------------------+
//| TELEMETRIA CSV                                                   |
//+------------------------------------------------------------------+
string TN(double v, int d=5)
{
   if(v == EMPTY_VALUE || v != v) return "";
   return DoubleToString(v, d);
}

string TS()
{
   return TimeToString(TimeCurrent(), TIME_DATE|TIME_SECONDS);
}

// Abre, escreve, fecha. Nunca deixa lock no arquivo.
void TLog(string event,
          int    dir, int n_pos,
          int    newbar, int circuit, int session,
          double atr, double atr_prev, double adx,
          double range_hi, double range_lo, double close_prev,
          int    signal,
          string decision, string reason,
          ulong  ticket, double price, double volume, double profit,
          string note)
{
   if(!InpUseTelemetry) return;

   MqlDateTime t; TimeToStruct(TimeCurrent(), t);
   string fname = StringFormat("WSB2_%04d%02d%02d.csv", t.year, t.mon, t.day);

   int h = FileOpen(fname, FILE_READ|FILE_WRITE|FILE_CSV|FILE_ANSI, ';');
   if(h == INVALID_HANDLE)
   {
      PrintFormat("WSB2: FileOpen falhou %s err=%d", fname, GetLastError());
      return;
   }
   FileSeek(h, 0, SEEK_END);
   bool novo = (FileTell(h) == 0);

   double eq     = AccountInfoDouble(ACCOUNT_EQUITY);
   double spread = SymbolInfoDouble(_Symbol, SYMBOL_ASK) - SymbolInfoDouble(_Symbol, SYMBOL_BID);
   gSeq++;

   if(novo)
   {
      FileWrite(h,
         "timestamp","seq","event","magic","symbol","dir","n_pos",
         "newbar","circuit","session","atr","atr_prev","adx",
         "range_hi","range_lo","close_prev","signal",
         "decision","reason","ticket","price","volume","profit",
         "spread","equity","day_start_equity","day_trades","note");
   }

   FileWrite(h,
      TS(), IntegerToString((long)gSeq), event,
      IntegerToString(InpMagicNumber), _Symbol,
      IntegerToString(dir), IntegerToString(n_pos),
      IntegerToString(newbar), IntegerToString(circuit), IntegerToString(session),
      TN(atr), TN(atr_prev), TN(adx,2),
      TN(range_hi), TN(range_lo), TN(close_prev),
      IntegerToString(signal),
      decision, reason,
      IntegerToString((long)ticket),
      TN(price), TN(volume,2), TN(profit,2),
      TN(spread), TN(eq,2), TN(gDayStartEquity,2), IntegerToString(gDayTrades),
      note);

   FileFlush(h);
   FileClose(h);
}

void TEvent(string event, string decision, string reason,
            ulong ticket=0, double price=0, double volume=0, double profit=0,
            string note="")
{
   TLog(event, 0, 0, 0, 0, 0,
        0, 0, 0, 0, 0, 0, 0,
        decision, reason, ticket, price, volume, profit, note);
}

//+------------------------------------------------------------------+
int OnInit()
{
   trade.SetExpertMagicNumber(InpMagicNumber);
   trade.SetDeviationInPoints(InpDeviation);
   trade.SetTypeFillingBySymbol(_Symbol);
   trade.SetMarginMode();

   hAtr = iATR(_Symbol, PERIOD_M15, InpAtrPeriod);
   hAdx = iADX(_Symbol, PERIOD_M15, 14);
   if(hAtr == INVALID_HANDLE || hAdx == INVALID_HANDLE)
   {
      if(hAtr != INVALID_HANDLE) IndicatorRelease(hAtr);
      if(hAdx != INVALID_HANDLE) IndicatorRelease(hAdx);
      PrintFormat("WSB2: falha ao criar indicadores (ATR=%d ADX=%d)", hAtr, hAdx);
      return INIT_FAILED;
   }

   ArraySetAsSeries(gAtrBuffer, true);
   ArraySetAsSeries(gAdxBuffer, true);

   if(InpTrailEnable && InpTrailActivationMoney <= 0)
   {
      Print("WSB2: InpTrailActivationMoney deve ser > 0");
      IndicatorRelease(hAtr);
      IndicatorRelease(hAdx);
      return INIT_PARAMETERS_INCORRECT;
   }
   if(InpTrailEnable && !TrailEngine_Init())
      Print("WSB2: Trail Engine sem ATR -> buffer estrutural = 2 ticks");
   if(InpTrailEnable && InpTakeProfitUsd > 0 && InpTakeProfitUsd <= InpTrailActivationMoney)
      PrintFormat("WSB2: AVISO TP $%.2f <= ativacao $%.2f -> o TP fecha antes do trail ativar",
                  InpTakeProfitUsd, InpTrailActivationMoney);

   ResetDailyStats();

   PrintFormat("WSB2: %s | lot_in=%.2f vol_min=%.2f vol_step=%.2f vol_max=%.2f stops_lvl=%d | lot_efetivo=%.2f",
               _Symbol, InpFixedLot,
               SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN), SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP),
               SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX),
               (int)SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL), NormalizeLot(InpFixedLot));

   TEvent("INIT", "OK", "EA inicializada",
          0, 0, 0, 0,
          StringFormat("lot=%.2f tp=%.2f trail=%d act=%.2f rmTP=%d struct=%d mult=%.2f adx=%d bars=%d sess=%d-%d",
                       InpFixedLot, InpTakeProfitUsd, InpTrailEnable, InpTrailActivationMoney,
                       InpTrailRemoveTPOnActivation, InpStructuralTrailEnable,
                       InpBreakoutMult, InpMinAdx, InpRangeBars, InpStartHour, InpEndHour));
   return INIT_SUCCEEDED;
}

void OnDeinit(const int reason)
{
   IndicatorRelease(hAtr);
   IndicatorRelease(hAdx);
   TrailEngine_Deinit();
   TEvent("DEINIT", "OK", StringFormat("reason=%d", reason));
}

void ResetDailyStats()
{
   gDayStartEquity = AccountInfoDouble(ACCOUNT_EQUITY);
   gDayTrades = 0;
   gCurrentDay = (int)(TimeCurrent() / 86400);
   TEvent("DAILY_RESET", "OK", "", 0, 0, 0, 0,
          StringFormat("equity=%.2f", gDayStartEquity));
}

bool CircuitBreakerOK(string &reason)
{
   int today = (int)(TimeCurrent() / 86400);
   if(today != gCurrentDay) ResetDailyStats();
   double eq = AccountInfoDouble(ACCOUNT_EQUITY);
   double pnlPct = (eq - gDayStartEquity) / gDayStartEquity * 100.0;
   if(pnlPct <= -InpMaxDailyLossPct) { reason = StringFormat("perda_diaria %.2f%%", pnlPct); return false; }
   if(pnlPct >=  InpMaxDailyGainPct) { reason = StringFormat("meta_diaria %.2f%%", pnlPct); return false; }
   if(gDayTrades >= InpMaxTradesPerDay) { reason = StringFormat("max_trades %d", gDayTrades); return false; }
   reason = StringFormat("pnl=%.2f%% trades=%d", pnlPct, gDayTrades);
   return true;
}

bool SessionOK(string &reason)
{
   MqlDateTime t; TimeToStruct(TimeCurrent(), t);
   if(!InpUseSessionFilter) { reason = "sem_filtro"; return true; }
   bool ok;
   if(InpStartHour <= InpEndHour)
      ok = (t.hour >= InpStartHour && t.hour < InpEndHour);
   else
      ok = (t.hour >= InpStartHour || t.hour < InpEndHour); // janela cruza a meia-noite
   reason = StringFormat("hora_servidor=%02d janela=%d-%d", t.hour, InpStartHour, InpEndHour);
   return ok;
}

bool NewBar()
{
   datetime t = (datetime)iTime(_Symbol, PERIOD_M15, 0);
   if(t == 0) return false;
   if(t == gLastBarTime) return false;
   gLastBarTime = t;
   return true;
}

int CountMyPositions(int &dirOut)
{
   int count = 0; dirOut = 0;
   for(int i = PositionsTotal()-1; i>=0; i--)
   {
      if(!posInfo.SelectByIndex(i)) continue;
      if(posInfo.Symbol() != _Symbol) continue;
      if(posInfo.Magic()  != InpMagicNumber) continue;
      count++;
      dirOut = (posInfo.PositionType()==POSITION_TYPE_BUY) ? 1 : -1;
   }
   return count;
}

double MoneyPerPointPerLot()
{
   double tickVal  = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE);
   double tickSize = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   double point    = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
   if(tickSize <= 0 || point <= 0) return 0;
   return tickVal * point / tickSize;
}

double PriceForProfit(ulong ticket, double targetUsd)
{
   if(!posInfo.SelectByTicket(ticket)) return 0;
   double open  = posInfo.PriceOpen();
   double vol   = posInfo.Volume();
   double mpp   = MoneyPerPointPerLot();
   double point = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
   if(mpp <= 0 || vol <= 0) return 0;
   double points = targetUsd / (mpp * vol);
   double dist   = points * point;
   if(posInfo.PositionType() == POSITION_TYPE_BUY) return open + dist;
   return open - dist;
}

string GVName(ulong ticket, string suffix)
{ return "WSB2_"+suffix+"_"+IntegerToString((long)ticket); }

//+------------------------------------------------------------------+
//| Normaliza lote (min/max/step).                                   |
//| Causa comum de "nao abre ordens": 0.01 abaixo do volume minimo   |
//| do simbolo (indices/cripto costumam exigir 0.1 ou 1.0).          |
//+------------------------------------------------------------------+
double NormalizeLot(double lot)
{
   double vMin  = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
   double vMax  = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
   double vStep = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
   if(vStep <= 0 || vMin <= 0) return 0;
   lot = MathFloor(lot / vStep + 1e-9) * vStep;
   if(lot < vMin) lot = vMin;
   if(lot > vMax) lot = vMax;
   int dig = 0;
   for(double s = vStep; s < 1.0 - 1e-12 && dig < 8; s *= 10.0) dig++;
   return NormalizeDouble(lot, dig);
}

bool HasMargin(ENUM_ORDER_TYPE type, double lot)
{
   double price = (type == ORDER_TYPE_BUY) ? SymbolInfoDouble(_Symbol, SYMBOL_ASK)
                                           : SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double margin = 0;
   if(!OrderCalcMargin(type, _Symbol, lot, price, margin)) return true;
   return margin <= AccountInfoDouble(ACCOUNT_MARGIN_FREE);
}

double MinStopDistance()
{
   double point = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
   long sl = SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL);
   long fz = SymbolInfoInteger(_Symbol, SYMBOL_TRADE_FREEZE_LEVEL);
   return MathMax((double)MathMax(sl, fz), 5.0) * point;
}

// Remove GlobalVariables de posicoes que ja fecharam (ex.: fechadas pelo SL no servidor)
void PurgeStaleGV()
{
   for(int i = GlobalVariablesTotal()-1; i >= 0; i--)
   {
      string n = GlobalVariableName(i);
      if(StringFind(n, "WSB2_TRAIL_") != 0 && StringFind(n, "WSB2_MAX_") != 0 && StringFind(n, "WSB2_HWMP_") != 0) continue;
      int p = StringFind(n, "_", 5);
      if(p < 0) continue;
      ulong tk = (ulong)StringToInteger(StringSubstr(n, p+1));
      if(tk > 0 && !PositionSelectByTicket(tk)) GlobalVariableDel(n);
   }
}

//+------------------------------------------------------------------+
//| ADAPTIVE MONEY TRAIL ENGINE  (modulo isolado: EXIT / PROTECTION) |
//|                                                                  |
//|  Money activation + High-Water Mark + distancia sublinear        |
//|     D(P) = 0.60 * A * (P/A)^0.82                                 |
//|  + conversao $ -> preco via OrderCalcProfit (busca binaria)      |
//|  + trail estrutural (HL / LH, so em nova barra)                  |
//|  + regra "nunca afrouxa".                                        |
//|                                                                  |
//|  Estado POR POSICAO (a piramidacao mantem varias abertas).       |
//|  Dependencias do host: trade, posInfo, TEvent(), GVName(),       |
//|  MinStopDistance(), InpTrail*.                                   |
//|  O host chama apenas:                                            |
//|     TrailEngine_Init / _Deinit                                   |
//|     TrailEngine_Update(ticket)   (por tick, por posicao)         |
//|     TrailEngine_Forget(ticket)   (posicao fechada pelo host)     |
//|     TrailEngine_Prune()          (limpa estados de fechadas)     |
//+------------------------------------------------------------------+
#define PT_TRAIL_INITIAL_RATIO 0.60
#define PT_TRAIL_EXPONENT      0.82
#define PT_TRAIL_TF            PERIOD_M15   // TF da estrutura (new bar)
#define PT_TRAIL_SWING_N       2            // barras de cada lado do pivo
#define PT_TRAIL_LOOKBACK      300          // barras lidas p/ achar pivos
#define PT_TRAIL_ATR_PERIOD    14           // escala do buffer estrutural
#define PT_TRAIL_VERBOSE       0            // 1 = loga HWM / stop calculado a cada mudanca

enum ENUM_TRAIL_RESULT
{
   TRAIL_OFF    = 0,   // trail ainda nao ativo (TP $ segue valendo)
   TRAIL_ACTIVE = 1,   // trail ativo (TP $ removido se InpTrailRemoveTPOnActivation)
   TRAIL_CLOSED = 2    // o engine fechou a posicao (stop cruzado)
};

struct AdaptiveTrailState
{
   bool     active;
   ulong    position_ticket;
   int      direction;              // +1 BUY, -1 SELL
   double   entry_price;
   double   volume;
   double   max_profit;             // High-Water Mark ($)
   double   hwm_price;              // preco que gerou o HWM
   double   trail_distance_money;
   double   trail_distance_price;
   double   locked_profit;          // max_profit - distancia
   double   monetary_stop;
   double   structural_stop;
   double   trail_stop_price;       // stop final (mais protetivo)
   double   last_sent_stop;
   datetime activation_time;
   datetime last_bar;               // ultima barra estrutural processada
   datetime last_tp_try;
   datetime last_close_try;
   datetime last_mod_fail;
   bool     tp_removed;
   int      move_count;
};

AdaptiveTrailState gAT[];
int                gATAtr = INVALID_HANDLE;

//--- ciclo de vida -------------------------------------------------
bool TrailEngine_Init()
{
   ArrayResize(gAT, 0);
   gATAtr = iATR(_Symbol, PT_TRAIL_TF, PT_TRAIL_ATR_PERIOD);
   return (gATAtr != INVALID_HANDLE);
}

void TrailEngine_Deinit()
{
   if(gATAtr != INVALID_HANDLE) IndicatorRelease(gATAtr);
   gATAtr = INVALID_HANDLE;
}

int TE_Find(ulong ticket)
{
   for(int i = 0; i < ArraySize(gAT); i++)
      if(gAT[i].position_ticket == ticket) return i;
   return -1;
}

void TE_Remove(int idx)
{
   int n = ArraySize(gAT);
   for(int i = idx; i < n - 1; i++) gAT[i] = gAT[i+1];
   ArrayResize(gAT, n - 1);
}

// Cria (ou restaura apos restart do EA) o estado de um ticket.
// Nunca reutiliza HWM de outra posicao: o estado e chaveado pelo ticket.
int TE_Bind(ulong ticket)
{
   int i = TE_Find(ticket);
   if(i >= 0) return i;

   i = ArraySize(gAT);
   ArrayResize(gAT, i + 1);
   ZeroMemory(gAT[i]);
   gAT[i].position_ticket = ticket;

   string gT = GVName(ticket, "TRAIL");
   string gM = GVName(ticket, "MAX");
   string gH = GVName(ticket, "HWMP");
   if(GlobalVariableCheck(gT) && GlobalVariableGet(gT) > 0 && GlobalVariableCheck(gM))
   {
      gAT[i].active     = true;                       // trail ja estava ativo
      gAT[i].max_profit = GlobalVariableGet(gM);      // HWM preservado
      gAT[i].hwm_price  = GlobalVariableCheck(gH) ? GlobalVariableGet(gH) : 0;
   }
   return i;
}

void TrailEngine_Forget(ulong ticket)
{
   GlobalVariableDel(GVName(ticket, "TRAIL"));
   GlobalVariableDel(GVName(ticket, "MAX"));
   GlobalVariableDel(GVName(ticket, "HWMP"));
   int i = TE_Find(ticket);
   if(i >= 0) TE_Remove(i);
}

void TrailEngine_Prune()
{
   for(int i = ArraySize(gAT) - 1; i >= 0; i--)
      if(!PositionSelectByTicket(gAT[i].position_ticket)) TE_Remove(i);
}

void TE_Persist(const AdaptiveTrailState &st)
{
   GlobalVariableSet(GVName(st.position_ticket, "TRAIL"), 1);
   GlobalVariableSet(GVName(st.position_ticket, "MAX"),   st.max_profit);
   GlobalVariableSet(GVName(st.position_ticket, "HWMP"),  st.hwm_price);
}

string TE_Note(const AdaptiveTrailState &st)
{
   return StringFormat("max=%.2f dist=%.2f dist_px=%.5f locked=%.2f hwm_px=%.5f mon=%.5f str=%.5f fin=%.5f moves=%d tp_off=%d",
                       st.max_profit, st.trail_distance_money, st.trail_distance_price,
                       st.locked_profit, st.hwm_price, st.monetary_stop, st.structural_stop,
                       st.trail_stop_price, st.move_count, st.tp_removed ? 1 : 0);
}

//--- matematica ----------------------------------------------------
// D(P) = 0.60 * A * (P/A)^0.82   (P = HWM; sempre >= A)
double TE_DistanceMoney(double maxProfit)
{
   double A = InpTrailActivationMoney;
   if(A <= 0) return 0;
   double P = MathMax(maxProfit, A);
   return PT_TRAIL_INITIAL_RATIO * A * MathPow(P / A, PT_TRAIL_EXPONENT);
}

// Arredonda ao tick. up=true -> para cima (BUY: stop mais perto do preco = mais protetivo)
double TE_ToTick(double price, bool up)
{
   double ts = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   int    dg = (int)SymbolInfoInteger(_Symbol, SYMBOL_DIGITS);
   if(ts <= 0) return NormalizeDouble(price, dg);
   double n = price / ts;
   n = up ? MathCeil(n - 1e-9) : MathFloor(n + 1e-9);
   return NormalizeDouble(n * ts, dg);
}

// Quanto $ vale um deslocamento 'd' A FAVOR partindo de 'ref'
bool TE_MoveMoney(bool isBuy, double vol, double ref, double d, double &money)
{
   double p = 0;
   bool ok = isBuy ? OrderCalcProfit(ORDER_TYPE_BUY,  _Symbol, vol, ref, ref + d, p)
                   : OrderCalcProfit(ORDER_TYPE_SELL, _Symbol, vol, ref, ref - d, p);
   money = p;
   return ok;
}

// Plano B se OrderCalcProfit falhar: tick value
double TE_FallbackDelta(double vol, double money)
{
   double tv = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE);
   double ts = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   if(tv <= 0 || ts <= 0 || vol <= 0) return -1;
   return money * ts / (tv * vol);
}

// Acha dP (em preco) tal que Profit(dP) = money. Busca binaria sobre OrderCalcProfit.
double TE_PriceDeltaForMoney(bool isBuy, double vol, double ref, double money)
{
   double tick = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   if(money <= 0 || vol <= 0 || ref <= 0 || tick <= 0) return -1;

   double cap = isBuy ? ref * 10.0 : ref * 0.999;   // SELL: preco nao pode ir a <= 0
   double hi = tick, m = 0;
   if(!TE_MoveMoney(isBuy, vol, ref, hi, m)) return TE_FallbackDelta(vol, money);

   for(int it = 0; it < 60 && m < money && hi < cap; it++)   // bracket
   {
      hi = MathMin(hi * 2.0, cap);
      if(!TE_MoveMoney(isBuy, vol, ref, hi, m)) return TE_FallbackDelta(vol, money);
   }
   if(m < money) return -1;

   double lo = 0;
   for(int k = 0; k < 50; k++)                               // bisseccao
   {
      double mid = 0.5 * (lo + hi);
      if(!TE_MoveMoney(isBuy, vol, ref, mid, m)) return TE_FallbackDelta(vol, money);
      if(m < money) lo = mid; else hi = mid;
   }
   return hi;
}

// Recalcula distancia, locked e stop monetario a partir do HWM. Nunca afrouxa.
void TE_RecalcMoney(AdaptiveTrailState &st)
{
   const bool isBuy = (st.direction > 0);
   st.trail_distance_money = TE_DistanceMoney(st.max_profit);
   st.locked_profit        = st.max_profit - st.trail_distance_money;

   double dp = TE_PriceDeltaForMoney(isBuy, st.volume, st.hwm_price, st.trail_distance_money);
   if(dp <= 0)
   {
      if(st.monetary_stop == 0)
         TEvent("TRAIL_ERROR", "FAIL", "conversao_money_price", st.position_ticket,
                st.hwm_price, st.volume, st.max_profit, TE_Note(st));
      return;
   }
   st.trail_distance_price = dp;

   double stop = isBuy ? TE_ToTick(st.hwm_price - dp, true)
                       : TE_ToTick(st.hwm_price + dp, false);
   if(st.monetary_stop == 0 || (isBuy ? stop > st.monetary_stop : stop < st.monetary_stop))
      st.monetary_stop = stop;
}

// Restart do EA com GV antiga sem preco do HWM: reconstroi a partir da entrada
void TE_RestoreHwmPrice(AdaptiveTrailState &st, double px, double profit)
{
   const bool isBuy = (st.direction > 0);
   int    dg = (int)SymbolInfoInteger(_Symbol, SYMBOL_DIGITS);
   double dp = TE_PriceDeltaForMoney(isBuy, st.volume, st.entry_price, st.max_profit);
   if(dp > 0)
      st.hwm_price = NormalizeDouble(isBuy ? st.entry_price + dp : st.entry_price - dp, dg);
   else
   {
      st.hwm_price  = px;
      st.max_profit = MathMax(st.max_profit, profit);
   }
   GlobalVariableSet(GVName(st.position_ticket, "HWMP"), st.hwm_price);
}

//--- trail estrutural (so em NOVA BARRA) --------------------------
// BUY: maior pivo de fundo (HL) confirmado apos a abertura - buffer
// SELL: menor pivo de topo (LH) confirmado apos a abertura + buffer
void TE_UpdateStructural(AdaptiveTrailState &st)
{
   const bool     isBuy    = (st.direction > 0);
   const int      N        = PT_TRAIL_SWING_N;
   const datetime openTime = posInfo.Time();

   double   hi[], lo[];
   datetime tm[];
   ArraySetAsSeries(hi, true);
   ArraySetAsSeries(lo, true);
   ArraySetAsSeries(tm, true);
   int n = MathMin(CopyHigh(_Symbol, PT_TRAIL_TF, 0, PT_TRAIL_LOOKBACK, hi),
           MathMin(CopyLow (_Symbol, PT_TRAIL_TF, 0, PT_TRAIL_LOOKBACK, lo),
                   CopyTime(_Symbol, PT_TRAIL_TF, 0, PT_TRAIL_LOOKBACK, tm)));
   if(n <= 2 * N + 1) return;

   double best = 0;
   for(int s = N + 1; s < n - N; s++)       // s>=N+1: pivo ja confirmado por N barras fechadas
   {
      if(tm[s] <= openTime) break;          // so estrutura formada depois da entrada
      bool piv = true;
      for(int k = 1; k <= N && piv; k++)
      {
         if(isBuy) { if(!(lo[s] < lo[s-k] && lo[s] < lo[s+k])) piv = false; }
         else      { if(!(hi[s] > hi[s-k] && hi[s] > hi[s+k])) piv = false; }
      }
      if(!piv) continue;
      double lvl = isBuy ? lo[s] : hi[s];
      if(best == 0 || (isBuy ? lvl > best : lvl < best)) best = lvl;
   }
   if(best == 0) return;

   double tick = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   double atr  = 0, ab[1];
   if(gATAtr != INVALID_HANDLE && CopyBuffer(gATAtr, 0, 1, 1, ab) == 1) atr = ab[0];
   double buf  = MathMax(2.0 * tick, 0.10 * atr);   // escala estrutural = ATR(M15)

   double cand = isBuy ? TE_ToTick(best - buf, true) : TE_ToTick(best + buf, false);
   if(st.structural_stop == 0 || (isBuy ? cand > st.structural_stop : cand < st.structural_stop))
   {
      st.structural_stop = cand;               // estrutural tambem nunca afrouxa
      TEvent("TRAIL_STRUCTURAL_UPDATED", "OK",
             StringFormat("%s pivot=%.5f buf=%.5f stop=%.5f", isBuy ? "HL" : "LH", best, buf, cand),
             st.position_ticket, 0, st.volume, 0, "");
   }
}

//--- nucleo por posicao -------------------------------------------
ENUM_TRAIL_RESULT TE_Process(AdaptiveTrailState &st)
{
   const ulong  ticket = st.position_ticket;
   const bool   isBuy  = (posInfo.PositionType() == POSITION_TYPE_BUY);
   const double bid    = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   const double ask    = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   const double px     = isBuy ? bid : ask;          // BUY mede em Bid, SELL em Ask
   const double profit = posInfo.Profit();
   if(bid <= 0 || ask <= 0) return st.active ? TRAIL_ACTIVE : TRAIL_OFF;

   st.direction   = isBuy ? 1 : -1;
   st.entry_price = posInfo.PriceOpen();
   st.volume      = posInfo.Volume();

   //--- 1) ativacao: so uma vez por posicao, nunca reativa
   if(!st.active)
   {
      if(profit < InpTrailActivationMoney) return TRAIL_OFF;
      st.active          = true;
      st.max_profit      = profit;
      st.hwm_price       = px;
      st.activation_time = TimeCurrent();
      TE_Persist(st);
      TE_RecalcMoney(st);
      TEvent("TRAIL_ACTIVATED", "OK", "profit>=activation", ticket, px, st.volume, profit,
             StringFormat("act=%.2f ratio=%.2f exp=%.2f %s", InpTrailActivationMoney,
                          PT_TRAIL_INITIAL_RATIO, PT_TRAIL_EXPONENT, TE_Note(st)));
   }
   else if(st.hwm_price <= 0)
      TE_RestoreHwmPrice(st, px, profit);

   //--- 2) High-Water Mark: so sobe, nunca recebe o lucro atual direto
   if(profit > st.max_profit)
   {
      st.max_profit = profit;
      st.hwm_price  = px;
      TE_Persist(st);
      TE_RecalcMoney(st);
      if(PT_TRAIL_VERBOSE)
         TEvent("TRAIL_HWM_UPDATED", "OK", "", ticket, px, st.volume, profit, TE_Note(st));
   }
   else if(st.monetary_stop == 0)
      TE_RecalcMoney(st);                         // restart / falha anterior de conversao

   //--- 3) TP removido assim que o trail esta ativo
   if(InpTrailRemoveTPOnActivation && !st.tp_removed)
   {
      if(posInfo.TakeProfit() == 0)
      {
         st.tp_removed = true;                    // TP $ do EA e por software: o host para de checar
         TEvent("TRAIL_TP_REMOVED", "OK", "tp_usd_desligado", ticket, px, st.volume, profit, TE_Note(st));
      }
      else if(TimeCurrent() - st.last_tp_try >= 5)
      {
         st.last_tp_try = TimeCurrent();
         bool okTp = trade.PositionModify(ticket, posInfo.StopLoss(), 0);
         if(okTp) st.tp_removed = true;
         TEvent(okTp ? "TRAIL_TP_REMOVED" : "TRAIL_BROKER_REJECT", okTp ? "OK" : "FAIL", "tp_servidor",
                ticket, px, st.volume, profit, StringFormat("retcode=%d", trade.ResultRetcode()));
         posInfo.SelectByTicket(ticket);
      }
   }

   //--- 4) trail estrutural: apenas em NOVA BARRA
   if(InpStructuralTrailEnable)
   {
      datetime bt = iTime(_Symbol, PT_TRAIL_TF, 0);
      if(bt != 0 && bt != st.last_bar)
      {
         st.last_bar = bt;
         TE_UpdateStructural(st);
      }
   }

   //--- 5) stop final = mais protetivo entre monetario e estrutural
   double cand = st.monetary_stop;
   if(st.structural_stop > 0)
      cand = (cand <= 0) ? st.structural_stop
                         : (isBuy ? MathMax(cand, st.structural_stop)
                                  : MathMin(cand, st.structural_stop));
   if(PT_TRAIL_VERBOSE && cand > 0 && cand != st.trail_stop_price)
      TEvent("TRAIL_STOP_CALCULATED", "OK", StringFormat("cand=%.5f", cand), ticket, px, st.volume, profit, TE_Note(st));
   st.trail_stop_price = cand;
   if(cand <= 0) return TRAIL_ACTIVE;

   //--- 6) preco ja cruzou o stop (nao da pra colocar SL no servidor): fecha a mercado
   if(isBuy ? (bid <= cand) : (ask >= cand))
   {
      if(TimeCurrent() - st.last_close_try < 2) return TRAIL_ACTIVE;
      st.last_close_try = TimeCurrent();
      bool okC = trade.PositionClose(ticket);
      TEvent("EXIT_TRAIL", okC ? "OK" : "FAIL", StringFormat("px=%.5f cruzou stop=%.5f", px, cand),
             ticket, px, st.volume, profit,
             StringFormat("retcode=%d %s", trade.ResultRetcode(), TE_Note(st)));
      return okC ? TRAIL_CLOSED : TRAIL_ACTIVE;
   }

   //--- 7) nunca afrouxa + movimento minimo + limites do broker
   const double slCur = posInfo.StopLoss();
   double newSl = (slCur > 0) ? (isBuy ? MathMax(slCur, cand) : MathMin(slCur, cand)) : cand;

   const double tick    = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   const double point   = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
   const double minMove = (tick > 0) ? tick : point;
   if(slCur > 0)
   {
      double gain = isBuy ? (newSl - slCur) : (slCur - newSl);
      if(gain < minMove * 0.999) return TRAIL_ACTIVE;                 // nada a melhorar
      double fz = (double)SymbolInfoInteger(_Symbol, SYMBOL_TRADE_FREEZE_LEVEL) * point;
      if(fz > 0 && (isBuy ? (bid - slCur) <= fz : (slCur - ask) <= fz))
         return TRAIL_ACTIVE;                                          // SL atual dentro do freeze level
   }
   const double md = MinStopDistance();
   if(isBuy ? (newSl > bid - md) : (newSl < ask + md)) return TRAIL_ACTIVE;   // viola stops level
   if(TimeCurrent() - st.last_mod_fail < 2) return TRAIL_ACTIVE;

   //--- 8) envia (slPrice > 0 garantido: cand > 0)
   const double tpKeep = InpTrailRemoveTPOnActivation ? 0.0 : posInfo.TakeProfit();
   bool okM = trade.PositionModify(ticket, newSl, tpKeep);
   if(okM)
   {
      st.last_sent_stop = newSl;
      st.move_count++;
      TEvent("TRAIL_STOP_MOVED", "OK", StringFormat("sl=%.5f old=%.5f", newSl, slCur),
             ticket, px, st.volume, profit,
             StringFormat("retcode=%d %s", trade.ResultRetcode(), TE_Note(st)));
   }
   else
   {
      st.last_mod_fail = TimeCurrent();
      TEvent("TRAIL_BROKER_REJECT", "FAIL", StringFormat("sl=%.5f old=%.5f", newSl, slCur),
             ticket, px, st.volume, profit, StringFormat("retcode=%d", trade.ResultRetcode()));
   }
   posInfo.SelectByTicket(ticket);
   return TRAIL_ACTIVE;
}

// Chamado pelo host, 1x por tick por posicao. NAO decide entrada.
ENUM_TRAIL_RESULT TrailEngine_Update(ulong ticket)
{
   if(!InpTrailEnable) return TRAIL_OFF;
   if(!posInfo.SelectByTicket(ticket)) return TRAIL_OFF;
   int idx = TE_Bind(ticket);
   ENUM_TRAIL_RESULT r = TE_Process(gAT[idx]);
   if(r == TRAIL_CLOSED) TrailEngine_Forget(ticket);
   return r;
}

//--- consultas (por ticket) ----------------------------------------
bool   TrailEngine_IsActive(ulong ticket)      { int i = TE_Find(ticket); return (i >= 0 && gAT[i].active); }
double TrailEngine_MaxProfit(ulong ticket)     { int i = TE_Find(ticket); return (i >= 0) ? gAT[i].max_profit : 0; }
double TrailEngine_DistanceMoney(ulong ticket) { int i = TE_Find(ticket); return (i >= 0) ? gAT[i].trail_distance_money : 0; }
double TrailEngine_LockedProfit(ulong ticket)  { int i = TE_Find(ticket); return (i >= 0) ? gAT[i].locked_profit : 0; }
double TrailEngine_StopPrice(ulong ticket)     { int i = TE_Find(ticket); return (i >= 0) ? gAT[i].trail_stop_price : 0; }

// Resumo para o heartbeat (sem ';' para nao quebrar o CSV)
string TrailEngine_Summary()
{
   string s = "";
   for(int i = 0; i < ArraySize(gAT); i++)
      if(gAT[i].active)
         s += StringFormat(" | T%I64u %s", gAT[i].position_ticket, TE_Note(gAT[i]));
   return s;
}

//+------------------------------------------------------------------+
//| Gestao por posicao: TP $, trailing $                             |
//+------------------------------------------------------------------+
void ManagePositions()
{
   double point  = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
   double digits = (double)SymbolInfoInteger(_Symbol, SYMBOL_DIGITS);

   TrailEngine_Prune();
   for(int i = PositionsTotal()-1; i>=0; i--)
   {
      if(!posInfo.SelectByIndex(i)) continue;
      if(posInfo.Symbol() != _Symbol) continue;
      if(posInfo.Magic()  != InpMagicNumber) continue;

      ulong  ticket = posInfo.Ticket();
      double profit = posInfo.Profit();

      // SL de emergencia no SERVIDOR: protege se o EA/terminal cair.
      if(InpUseEmergencyStop && posInfo.StopLoss() == 0)
      {
         double eSl = NormalizeDouble(PriceForProfit(ticket, -InpEmergencyStopUsd), (int)digits);
         double px  = posInfo.PriceCurrent();
         bool   isBuy = (posInfo.PositionType() == POSITION_TYPE_BUY);
         bool   valid = (eSl > 0) && (isBuy ? (px - eSl >= MinStopDistance()) : (eSl - px >= MinStopDistance()));
         if(valid && TimeCurrent() - gEmergFailLast >= 30 && !trade.PositionModify(ticket, eSl, 0))
         {
            gEmergFailLast = TimeCurrent();   // evita spam de tentativas a cada tick
            PrintFormat("WSB2: SL emergencia falhou ticket=%I64u retcode=%d", ticket, trade.ResultRetcode());
         }
         if(!posInfo.SelectByTicket(ticket)) continue;
      }

      // Posicao presa (sem SL de estrategia): saida por tempo, opcional
      if(InpMaxHoldMinutes > 0 && (TimeCurrent() - posInfo.Time()) / 60 >= InpMaxHoldMinutes)
      {
         bool ok = trade.PositionClose(ticket);
         TEvent("EXIT_TIME", ok?"OK":"FAIL", "max_hold", ticket, posInfo.PriceCurrent(),
                posInfo.Volume(), profit, StringFormat("retcode=%d", trade.ResultRetcode()));
         TrailEngine_Forget(ticket);
         continue;
      }

      if(InpUseEmergencyStop && profit <= -InpEmergencyStopUsd)
      {
         bool ok = trade.PositionClose(ticket);
         TEvent("EXIT_EMERGENCY", ok?"OK":"FAIL", "profit<=-limit",
                ticket, posInfo.PriceCurrent(), posInfo.Volume(), profit,
                StringFormat("retcode=%d", trade.ResultRetcode()));
         TrailEngine_Forget(ticket);
         continue;
      }

      // Trail adaptativo: ativacao -> HWM -> stop (money + estrutural).
      // Roda ANTES do TP: ao ativar, o TP $ deixa de valer
      // (InpTrailRemoveTPOnActivation) e a posicao vira runner.
      ENUM_TRAIL_RESULT tr = TrailEngine_Update(ticket);
      if(tr == TRAIL_CLOSED) continue;

      bool tpOff = (tr == TRAIL_ACTIVE && InpTrailRemoveTPOnActivation);
      if(!tpOff && InpTakeProfitUsd > 0 && profit >= InpTakeProfitUsd)
      {
         bool ok = trade.PositionClose(ticket);
         TEvent("EXIT_TP", ok?"OK":"FAIL", "profit>=tp",
                ticket, posInfo.PriceCurrent(), posInfo.Volume(), profit,
                StringFormat("retcode=%d", trade.ResultRetcode()));
         TrailEngine_Forget(ticket);
         continue;
      }
   }
}

//+------------------------------------------------------------------+
//| Piramidacao (sem SL novo)                                        |
//+------------------------------------------------------------------+
void TryPyramid(double atr)
{
   if(!InpUsePyramiding) return;

   string cbr = "";
   if(!CircuitBreakerOK(cbr)) return;   // nao piramida com limite diario atingido

   int dir = 0;
   int n = CountMyPositions(dir);
   if(n == 0 || n > InpMaxPyramidAdds) return;

   ulong firstTicket = 0;
   datetime oldest = 0;
   double basePrice = 0, baseVol = 0;

   for(int i = PositionsTotal()-1; i>=0; i--)
   {
      if(!posInfo.SelectByIndex(i)) continue;
      if(posInfo.Symbol() != _Symbol || posInfo.Magic() != InpMagicNumber) continue;
      if(oldest == 0 || posInfo.Time() < oldest)
      {
         oldest = posInfo.Time();
         firstTicket = posInfo.Ticket();
         basePrice = posInfo.PriceOpen();
         baseVol   = posInfo.Volume();
      }
   }
   if(firstTicket == 0) return;

   double price = (dir==1) ?
                  SymbolInfoDouble(_Symbol, SYMBOL_ASK) :
                  SymbolInfoDouble(_Symbol, SYMBOL_BID);

   double move = (dir==1) ? (price - basePrice) : (basePrice - price);
   int addsSoFar = n - 1;
   double nextStep = atr * InpPyramidStepAtr * (addsSoFar + 1);

   if(move >= nextStep)
   {
      double newLot = NormalizeLot(baseVol * MathPow(InpPyramidLotFactor, addsSoFar+1));
      ENUM_ORDER_TYPE ot = (dir==1) ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
      if(newLot <= 0 || !HasMargin(ot, newLot)) return;

      bool ok;
      if(dir==1) ok = trade.Buy (newLot, _Symbol, 0, 0, 0, InpComment+"_pyr");
      else       ok = trade.Sell(newLot, _Symbol, 0, 0, 0, InpComment+"_pyr");

      TEvent("PYRAMID", ok?"OK":"FAIL",
             StringFormat("dir=%d adds=%d move=%.5f step=%.5f", dir, addsSoFar, move, nextStep),
             trade.ResultOrder(), price, newLot, 0,
             StringFormat("retcode=%d", trade.ResultRetcode()));
   }
}

//+------------------------------------------------------------------+
//| Sinal: breakout com expansao de ATR                              |
//|                                                                  |
//| Ordem:                                                           |
//|   1) le ATR/ADX                                                  |
//|   2) calcula range (hi/lo) e closePrev SEMPRE                    |
//|   3) aplica filtros (ADX, ATR)                                   |
//|   4) decide rompimento                                           |
//|                                                                  |
//| Assim, a telemetria sempre registra range e closePrev,           |
//| mesmo quando o filtro de ATR/ADX bloqueia.                       |
//+------------------------------------------------------------------+
int GetSignal(double &atrOut, double &atrPrev, double &adxOut,
              double &rangeHigh, double &rangeLow, double &closePrev,
              string &reason)
{
   if(CopyBuffer(hAtr, 0, 0, 3, gAtrBuffer) < 3) { reason = "copy_atr"; return 0; }
   if(CopyBuffer(hAdx, 0, 0, 3, gAdxBuffer) < 3) { reason = "copy_adx"; return 0; }

   double atr  = gAtrBuffer[1];
   double atrP = gAtrBuffer[2];
   double adx  = gAdxBuffer[1];
   atrOut = atr; atrPrev = atrP; adxOut = adx;

   // --- 1) Range SEMPRE calculado antes de qualquer filtro ---
   double hi = -DBL_MAX, lo = DBL_MAX;
   for(int i = 2; i <= InpRangeBars+1; i++)
   {
      double h = iHigh(_Symbol, PERIOD_M15, i);
      double l = iLow (_Symbol, PERIOD_M15, i);
      if(h > hi) hi = h;
      if(l < lo) lo = l;
   }
   rangeHigh = hi; rangeLow = lo;

   double cp = iClose(_Symbol, PERIOD_M15, 1);
   closePrev = cp;

   // Helper inline: estado do rompimento (para enriquecer a reason)
   bool   rompUp = (cp > hi);
   bool   rompDn = (cp < lo);
   double ratio  = (atrP > 0) ? atr / atrP : 0;
   double distHi = hi - cp;   // >0 se ainda esta abaixo
   double distLo = cp - lo;   // >0 se ainda esta acima

   string ctx = StringFormat("ratio=%.3f cp=%.5f hi=%.5f lo=%.5f dHi=%.5f dLo=%.5f rompUp=%d rompDn=%d",
                             ratio, cp, hi, lo, distHi, distLo, rompUp?1:0, rompDn?1:0);

   // --- 2) Filtro de ADX ---
   if(adx < InpMinAdx)
   {
      reason = StringFormat("adx=%.2f < %d | %s", adx, InpMinAdx, ctx);
      return 0;
   }

   // --- 3) Filtro de expansao de ATR ---
   if(atr < atrP * InpBreakoutMult)
   {
      reason = StringFormat("atr=%.5f atrP=%.5f ratio=%.3f < %.2f | %s",
                            atr, atrP, ratio, InpBreakoutMult, ctx);
      return 0;
   }

   // --- 4) Rompimento ---
   if(rompUp) { reason = StringFormat("breakout_up | %s", ctx); return  1; }
   if(rompDn) { reason = StringFormat("breakout_dn | %s", ctx); return -1; }
   reason = StringFormat("sem_rompimento | %s", ctx);
   return 0;
}

//+------------------------------------------------------------------+
//| Envia a entrada pendente. Retorna true se enviada ou definitiva  |
//| (sem necessidade de nova tentativa).                             |
//+------------------------------------------------------------------+
bool SendEntry(int nPos)
{
   int    sig = gPendSig;
   double atr = gPAtr, atrPrev = gPAtrP, adx = gPAdx, rHi = gPHi, rLo = gPLo, cPrev = gPCp;
   string sigReason = gPReason;
   gPendTries++;
   gPendLast = TimeCurrent();

   if(!MQLInfoInteger(MQL_TRADE_ALLOWED) || !TerminalInfoInteger(TERMINAL_TRADE_ALLOWED))
   {
      if(gPendTries == 1)
         TLog("ORDER_BLOCK", sig, nPos, 1, 1, 1, atr, atrPrev, adx, rHi, rLo, cPrev,
              sig, "BLOCK", "AlgoTrading desligado", 0, 0, 0, 0, "");
      if(gPendTries >= InpEntryRetries) gPendSig = 0;
      return false;
   }

   double lot = NormalizeLot(InpFixedLot);
   ENUM_ORDER_TYPE otype = (sig==1) ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
   if(lot <= 0 || !HasMargin(otype, lot))
   {
      string why = (lot <= 0) ? "lote_invalido" : "margem_insuficiente";
      PrintFormat("WSB2: ordem bloqueada (%s) lot_in=%.2f min=%.2f step=%.2f", why, InpFixedLot,
                  SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN), SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP));
      TLog("ORDER_BLOCK", sig, nPos, 1, 1, 1, atr, atrPrev, adx, rHi, rLo, cPrev,
           sig, "BLOCK", why, 0, 0, InpFixedLot, 0, "");
      gPendSig = 0;
      return true;
   }

   bool ok = false;
   if(sig==1)       ok = trade.Buy (lot, _Symbol, 0, 0, 0, InpComment);
   else if(sig==-1) ok = trade.Sell(lot, _Symbol, 0, 0, 0, InpComment);
   if(ok && trade.ResultRetcode() != TRADE_RETCODE_DONE && trade.ResultRetcode() != TRADE_RETCODE_PLACED)
      ok = false;

   if(ok)
   {
      gDayTrades++;
      gPendSig = 0;
      TLog("ORDER_SENT", sig, nPos, 1, 1, 1, atr, atrPrev, adx, rHi, rLo, cPrev,
           sig, "EXEC", sigReason,
           trade.ResultOrder(), trade.ResultPrice(), trade.ResultVolume(), 0,
           StringFormat("retcode=%d comment=%s trades=%d try=%d",
                        trade.ResultRetcode(), trade.ResultComment(), gDayTrades, gPendTries));
      return true;
   }

   PrintFormat("WSB2: ORDER_FAIL sig=%d lot=%.2f try=%d/%d retcode=%d (%s)", sig, lot, gPendTries,
               InpEntryRetries, trade.ResultRetcode(), trade.ResultRetcodeDescription());
   TLog("ORDER_FAIL", sig, nPos, 1, 1, 1, atr, atrPrev, adx, rHi, rLo, cPrev,
        sig, "FAIL", sigReason, 0, 0, lot, 0,
        StringFormat("retcode=%d comment=%s try=%d", trade.ResultRetcode(), trade.ResultComment(), gPendTries));
   if(gPendTries >= InpEntryRetries) gPendSig = 0;
   return false;
}

//+------------------------------------------------------------------+
void OnTick()
{
   if(CopyBuffer(hAtr, 0, 0, 3, gAtrBuffer) < 3) return;
   double atr = gAtrBuffer[1];
   if(atr <= 0) return;

   ManagePositions();
   TryPyramid(atr);

   // Heartbeat
   if(InpUseTelemetry && TimeCurrent() - gLastHeartbeat >= InpHeartbeatSec)
   {
      gLastHeartbeat = TimeCurrent();
      double eq = AccountInfoDouble(ACCOUNT_EQUITY);
      TEvent("HEARTBEAT", "OK", "", 0, 0, 0, 0,
             StringFormat("atr=%.5f equity=%.2f%s", atr, eq, TrailEngine_Summary()));
   }

   // Retry da entrada pendente na MESMA barra (falha transitoria: requote, off quotes...)
   if(gPendSig != 0 && gPendBar == gLastBarTime && TimeCurrent() - gPendLast >= 2)
   {
      int d = 0;
      string r1 = "", r2 = "";
      if(CountMyPositions(d) == 0 && CircuitBreakerOK(r1) && SessionOK(r2))
         SendEntry(0);
      else if(CountMyPositions(d) > 0)
         gPendSig = 0;
   }

   if(!NewBar()) return;

   gPendSig = 0;   // nova barra invalida sinal antigo
   PurgeStaleGV();

   int    dir = 0;
   int    nPos = CountMyPositions(dir);
   string cbReason = "", sessReason = "";
   bool   cbOk  = CircuitBreakerOK(cbReason);
   bool   sesOk = SessionOK(sessReason);

   // Avalia sinal mesmo se bloqueado — gravamos os valores
   double atrPrev=0, adx=0, rHi=0, rLo=0, cPrev=0;
   string sigReason = "";
   int    sig = GetSignal(atr, atrPrev, adx, rHi, rLo, cPrev, sigReason);

   string decision = "PASS";
   string reason   = sigReason;

   if(!cbOk)         { decision = "BLOCK"; reason = "circuit: " + cbReason + " | " + sigReason; }
   else if(!sesOk)   { decision = "BLOCK"; reason = "session: " + sessReason + " | " + sigReason; }
   else if(nPos > 0) { decision = "BLOCK"; reason = StringFormat("ja_tem_posicao dir=%d | %s", dir, sigReason); }
   else if(sig == 0) { decision = "BLOCK"; reason = "sinal: " + sigReason; }

   TLog("BAR_EVAL", dir, nPos,
        1, cbOk?1:0, sesOk?1:0,
        atr, atrPrev, adx, rHi, rLo, cPrev,
        sig, decision, reason,
        0, 0, 0, 0,
        StringFormat("cb=%s sess=%s", cbReason, sessReason));

   if(decision != "PASS") return;

   gPendSig = sig; gPendTries = 0; gPendBar = gLastBarTime; gPendLast = 0;
   gPAtr = atr; gPAtrP = atrPrev; gPAdx = adx; gPHi = rHi; gPLo = rLo; gPCp = cPrev; gPReason = sigReason;
   SendEntry(nPos);
}
//+------------------------------------------------------------------+