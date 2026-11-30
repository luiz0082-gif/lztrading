//+------------------------------------------------------------------+
//|                                       WallStreetBreaker_USD.mq5  |
//|   v2.33: retry de entrada na mesma barra, filtros menos restritivos
//|   v2.32: lote normalizado, SL emergencia no servidor, checagens  |
//|   v2.31: Sem SL, TP em $, trailing em $ — telemetria CSV         |
//|          + GetSignal com range sempre calculado                  |
//|          + Fixes: TP com prioridade, slPrice>0, overnight,       |
//|            volume step na piramidacao, IsTradeAllowed            |
//+------------------------------------------------------------------+
#property copyright "WSB v2.3"
#property version   "2.33"

#include <Trade\Trade.mqh>
#include <Trade\PositionInfo.mqh>

CTrade        trade;
CPositionInfo posInfo;

//==================== INPUTS ====================
input group "=== MONEY (SEM SL -> lote fixo) ==="
input double InpFixedLot          = 0.01;
input double InpTakeProfitUsd     = 5.0;
input double InpTrailActivateUsd  = 4.0;
input double InpTrailDistanceUsd  = 1.0;
input bool   InpUseEmergencyStop  = true;
input double InpEmergencyStopUsd  = 100.0;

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

   ResetDailyStats();

   PrintFormat("WSB2: %s | lot_in=%.2f vol_min=%.2f vol_step=%.2f vol_max=%.2f stops_lvl=%d | lot_efetivo=%.2f",
               _Symbol, InpFixedLot,
               SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN), SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP),
               SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX),
               (int)SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL), NormalizeLot(InpFixedLot));

   TEvent("INIT", "OK", "EA inicializada",
          0, 0, 0, 0,
          StringFormat("lot=%.2f tp=%.2f act=%.2f dist=%.2f mult=%.2f adx=%d bars=%d sess=%d-%d",
                       InpFixedLot, InpTakeProfitUsd, InpTrailActivateUsd, InpTrailDistanceUsd,
                       InpBreakoutMult, InpMinAdx, InpRangeBars, InpStartHour, InpEndHour));
   return INIT_SUCCEEDED;
}

void OnDeinit(const int reason)
{
   IndicatorRelease(hAtr);
   IndicatorRelease(hAdx);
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
      if(StringFind(n, "WSB2_TRAIL_") != 0 && StringFind(n, "WSB2_MAX_") != 0) continue;
      int p = StringFind(n, "_", 5);
      if(p < 0) continue;
      ulong tk = (ulong)StringToInteger(StringSubstr(n, p+1));
      if(tk > 0 && !PositionSelectByTicket(tk)) GlobalVariableDel(n);
   }
}

//+------------------------------------------------------------------+
//| Gestao por posicao: TP $, trailing $                             |
//+------------------------------------------------------------------+
void ManagePositions()
{
   double point  = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
   double digits = (double)SymbolInfoInteger(_Symbol, SYMBOL_DIGITS);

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
         GlobalVariableDel(GVName(ticket,"TRAIL"));
         GlobalVariableDel(GVName(ticket,"MAX"));
         continue;
      }

      if(InpUseEmergencyStop && profit <= -InpEmergencyStopUsd)
      {
         bool ok = trade.PositionClose(ticket);
         TEvent("EXIT_EMERGENCY", ok?"OK":"FAIL", "profit<=-limit",
                ticket, posInfo.PriceCurrent(), posInfo.Volume(), profit,
                StringFormat("retcode=%d", trade.ResultRetcode()));
         GlobalVariableDel(GVName(ticket,"TRAIL"));
         GlobalVariableDel(GVName(ticket,"MAX"));
         continue;
      }

      string gvTrail = GVName(ticket, "TRAIL");
      string gvMax   = GVName(ticket, "MAX");
      bool trailingActive = GlobalVariableCheck(gvTrail) && GlobalVariableGet(gvTrail) > 0;

      // TP em $ tem prioridade: fecha assim que atingir a meta, mesmo que o
      // trailing ja esteja ativo. Antes, com InpTrailActivateUsd <
      // InpTakeProfitUsd (4.0 < 5.0), o trailing assumia primeiro e o
      // EXIT_TP nunca disparava.
      if(profit >= InpTakeProfitUsd)
      {
         bool ok = trade.PositionClose(ticket);
         TEvent("EXIT_TP", ok?"OK":"FAIL", "profit>=tp",
                ticket, posInfo.PriceCurrent(), posInfo.Volume(), profit,
                StringFormat("retcode=%d", trade.ResultRetcode()));
         GlobalVariableDel(gvTrail);
         GlobalVariableDel(gvMax);
         continue;
      }

      if(!trailingActive && profit >= InpTrailActivateUsd)
      {
         GlobalVariableSet(gvTrail, 1);
         GlobalVariableSet(gvMax, profit);
         trailingActive = true;
         TEvent("TRAIL_ACTIVATE", "OK", "profit>=activate",
                ticket, posInfo.PriceCurrent(), posInfo.Volume(), profit);
      }

      if(!trailingActive) continue;

      double maxPnl = GlobalVariableGet(gvMax);
      if(profit > maxPnl) { maxPnl = profit; GlobalVariableSet(gvMax, maxPnl); }

      double trailTarget = maxPnl - InpTrailDistanceUsd;
      double floorTarget = InpTrailActivateUsd - InpTrailDistanceUsd;
      if(floorTarget < 0) floorTarget = 0;   // nunca trava prejuizo
      if(trailTarget < floorTarget) trailTarget = floorTarget;

      if(profit <= trailTarget)
      {
         bool ok = trade.PositionClose(ticket);
         TEvent("EXIT_TRAIL", ok?"OK":"FAIL",
                StringFormat("profit=%.2f <= target=%.2f max=%.2f", profit, trailTarget, maxPnl),
                ticket, posInfo.PriceCurrent(), posInfo.Volume(), profit,
                StringFormat("retcode=%d", trade.ResultRetcode()));
         GlobalVariableDel(gvTrail);
         GlobalVariableDel(gvMax);
         continue;
      }

      double slPrice = NormalizeDouble(PriceForProfit(ticket, trailTarget), (int)digits);
      double slCurrent = posInfo.StopLoss();

      // slPrice > 0: se PriceForProfit falhar (tick value indisponivel),
      // nao toca no SL — evita PositionModify(ticket, 0, 0) que remove o SL.
      if(posInfo.PositionType() == POSITION_TYPE_BUY)
      {
         double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
         if(slPrice > 0 && (slCurrent == 0 || slPrice > slCurrent) && slPrice < bid - MinStopDistance())
         {
            bool ok = trade.PositionModify(ticket, slPrice, 0);
            TEvent("TRAIL_SL_MOVE", ok?"OK":"FAIL",
                   StringFormat("sl=%.5f old=%.5f max=%.2f", slPrice, slCurrent, maxPnl),
                   ticket, bid, posInfo.Volume(), profit,
                   StringFormat("retcode=%d", trade.ResultRetcode()));
         }
      }
      else
      {
         double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
         if(slPrice > 0 && (slCurrent == 0 || slPrice < slCurrent) && slPrice > ask + MinStopDistance())
         {
            bool ok = trade.PositionModify(ticket, slPrice, 0);
            TEvent("TRAIL_SL_MOVE", ok?"OK":"FAIL",
                   StringFormat("sl=%.5f old=%.5f max=%.2f", slPrice, slCurrent, maxPnl),
                   ticket, ask, posInfo.Volume(), profit,
                   StringFormat("retcode=%d", trade.ResultRetcode()));
         }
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
             StringFormat("atr=%.5f equity=%.2f", atr, eq));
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