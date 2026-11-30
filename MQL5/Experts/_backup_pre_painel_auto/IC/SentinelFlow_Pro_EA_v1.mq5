//+------------------------------------------------------------------+
//|                                     SentinelFlow_Pro_EA_v1.mq5   |
//|                        SENTINELFLOW PRO - Liquidity & Flow Engine|
//|                          Advanced GUI, Targets & 24/7 Edition    |
//+------------------------------------------------------------------+
#property copyright "Senior Quant Architect"
#property link      "Internal Use Only"
#property version   "1.21"
#property description "Liquidity & Candle Flow Trading Engine (24/7)"

#include <Trade\Trade.mqh>
#include <Trade\SymbolInfo.mqh>
#include <Trade\PositionInfo.mqh>
#include <Trade\AccountInfo.mqh>

//--- ENUMS
enum ENUM_SETUP_MODE { REVERSAL_ONLY, CONTINUATION_ONLY, BOTH };
enum ENUM_ENTRY_MODE { CLOSE_CONFIRMATION, STRUCTURE_BREAK, RETEST };
enum ENUM_TARGET_MODE { FIXED_R, TARGET_MONEY };
enum ENUM_STATE { WAITING_LIQUIDITY, WAITING_SWEEP, WAITING_CONFIRMATION, IN_POSITION, BLOCKED };

//--- INPUTS
input group "=== 1. GENERAL & DATA ==="
input ulong    MagicNumber       = 777001;
input string   TradeComment      = "SentinelFlow_Pro";
input ENUM_TIMEFRAMES SignalTimeframe = PERIOD_CURRENT;

input group "=== 2. LIQUIDITY & SWEEP ==="
input int      SwingLookback     = 10;     // Bars to define a Swing High/Low
input double   SweepMinATR       = 0.05;   // Adjusted for M1/M5 noise
input double   SweepMaxATR       = 2.0;    // Max allowed penetration

input group "=== 3. CANDLE FLOW ==="
input double   MinRejectionWickRatio = 0.35; // Lowered for M1/M5 frequency
input double   MaxBodyRatio          = 0.50; // Max body size % for a rejection

input group "=== 4. STRUCTURE ==="
input ENUM_SETUP_MODE SetupMode  = REVERSAL_ONLY;
input ENUM_ENTRY_MODE EntryMode  = CLOSE_CONFIRMATION;
input int      MaxConfirmationBars = 4;      

input group "=== 5. RISK & SIZING ==="
input double   RiskPercent       = 0.25;
input double   HardMaxRiskPercent= 0.50;
input double   StopBufferATR     = 0.2;      

input group "=== 6. TARGETS & DAILY GOALS ==="
input ENUM_TARGET_MODE TargetMode = FIXED_R;
input double   TargetR           = 2.0;      // Used if TargetMode = FIXED_R
input double   TargetMoney       = 50.0;     // Used if TargetMode = TARGET_MONEY
input double   DailyProfitTarget = 100.0;    // Pauses EA if reached
input double   MaxDailyLossMoney = 50.0;     // Pauses EA if reached
input int      MaxTradesPerDay   = 5;
input bool     UseBreakEven      = true;
input double   BreakEvenTriggerR = 1.0;

input group "=== 7. PROTECTIONS & GUI ==="
input double   MaxSpreadPoints   = 35.0;
input double   MinMarginLevelPct = 150.0;
input int      PanelOffsetX      = 20;
input int      PanelOffsetY      = 30;

//--- GLOBAL OBJECTS
CTrade         trade;
CSymbolInfo    sym;
CPositionInfo  pos;
CAccountInfo   acc;

//--- INTERNAL STATE
ENUM_STATE     currentState      = WAITING_LIQUIDITY;
datetime       lastBarTime       = 0;
int            atrHandle         = INVALID_HANDLE;
double         atrBuffer[];

// Performance Metrics
datetime       currentDay        = 0;
int            tradesToday       = 0;
double         dailyPnL          = 0.0;
double         monthlyPnL        = 0.0;
bool           dailyBlocked      = false;
string         blockReason       = "";

// Sweep Memory
datetime       sweepTime         = 0;
double         sweepExtreme      = 0.0;
int            barsSinceSweep    = 0;
int            sweepDirection    = 0; 

// Structs
struct CandleFlow {
   double range;
   double body;
   double bodyRatio;
   double upperWickRatio;
   double lowerWickRatio;
   double clv;
};

//+------------------------------------------------------------------+
//| Initialization                                                   |
//+------------------------------------------------------------------+
int OnInit() {
   if(!sym.Name(_Symbol)) return INIT_FAILED;
   sym.Refresh();
   
   trade.SetExpertMagicNumber(MagicNumber);
   trade.SetMarginMode();
   trade.SetTypeFillingBySymbol(_Symbol);
   trade.SetDeviationInPoints(10);
   
   atrHandle = iATR(_Symbol, SignalTimeframe, 14);
   if(atrHandle == INVALID_HANDLE) return INIT_FAILED;
   ArraySetAsSeries(atrBuffer, true);
   
   DrawPanel();
   CalculateMetrics();
   UpdatePanel(); // Força a atualização do "INITIALIZING..." logo no início
   
   LogEvent("SENTINELFLOW_INIT", "EA Initialized with Success (24/7 Operations)");
   
   return INIT_SUCCEEDED;
}

//+------------------------------------------------------------------+
//| Deinitialization                                                 |
//+------------------------------------------------------------------+
void OnDeinit(const int reason) {
   if(atrHandle != INVALID_HANDLE) IndicatorRelease(atrHandle);
   ObjectsDeleteAll(0, "SFP_");
   ChartRedraw();
   LogEvent("EA_DEINIT", "Reason: " + IntegerToString(reason));
}

//+------------------------------------------------------------------+
//| Main Tick Loop                                                   |
//+------------------------------------------------------------------+
void OnTick() {
   if(!sym.Refresh()) return;
   
   CalculateMetrics();
   UpdatePanel();
   
   if(dailyBlocked || currentState == BLOCKED) return;
   
   ManagePositions();
   
   datetime time[1];
   if(CopyTime(_Symbol, SignalTimeframe, 0, 1, time) <= 0) return;
   
   if(time[0] != lastBarTime) {
      lastBarTime = time[0];
      OnNewBar();
   }
}

//+------------------------------------------------------------------+
//| On New Bar - Core Engine Logic                                   |
//+------------------------------------------------------------------+
void OnNewBar() {
   if(CopyBuffer(atrHandle, 0, 1, 1, atrBuffer) <= 0) return;
   double currentATR = atrBuffer[0];
   
   MqlRates rates[];
   ArraySetAsSeries(rates, true);
   if(CopyRates(_Symbol, SignalTimeframe, 1, SwingLookback + 5, rates) <= 0) return;
   
   CandleFlow flow;
   AnalyzeCandle(rates[0], flow);
   
   if(currentState == WAITING_LIQUIDITY || currentState == WAITING_SWEEP) {
      double swingHigh = 0, swingLow = 0;
      GetLiquidityMap(rates, SwingLookback, swingHigh, swingLow);
      
      // SELL Sweep Check
      if(rates[0].high > swingHigh && rates[0].close < swingHigh) {
         double penetration = (rates[0].high - swingHigh) / currentATR;
         if(penetration >= SweepMinATR && penetration <= SweepMaxATR) {
            if(flow.upperWickRatio >= MinRejectionWickRatio && flow.bodyRatio <= MaxBodyRatio) {
               LogSetupCandidate("SELL_SWEEP", rates[0].time, swingHigh, penetration, flow);
               currentState = WAITING_CONFIRMATION;
               sweepTime = rates[0].time;
               sweepExtreme = rates[0].high;
               sweepDirection = -1;
               barsSinceSweep = 0;
               return;
            }
         }
      }
      
      // BUY Sweep Check
      if(rates[0].low < swingLow && rates[0].close > swingLow) {
         double penetration = (swingLow - rates[0].low) / currentATR;
         if(penetration >= SweepMinATR && penetration <= SweepMaxATR) {
            if(flow.lowerWickRatio >= MinRejectionWickRatio && flow.bodyRatio <= MaxBodyRatio) {
               LogSetupCandidate("BUY_SWEEP", rates[0].time, swingLow, penetration, flow);
               currentState = WAITING_CONFIRMATION;
               sweepTime = rates[0].time;
               sweepExtreme = rates[0].low;
               sweepDirection = 1;
               barsSinceSweep = 0;
               return;
            }
         }
      }
   }
   else if(currentState == WAITING_CONFIRMATION) {
      barsSinceSweep++;
      if(barsSinceSweep > MaxConfirmationBars) {
         currentState = WAITING_LIQUIDITY;
         return;
      }
      
      if(sweepDirection == 1 && rates[0].close > rates[1].high) {
         ExecuteTrade(ORDER_TYPE_BUY, currentATR);
      } 
      else if(sweepDirection == -1 && rates[0].close < rates[1].low) {
         ExecuteTrade(ORDER_TYPE_SELL, currentATR);
      }
   }
}

//+------------------------------------------------------------------+
//| Execution Engine & Preflight                                     |
//+------------------------------------------------------------------+
void ExecuteTrade(ENUM_ORDER_TYPE orderType, double currentATR) {
   if(PositionsTotal() > 0) return; // 1 position at a time
   
   if(sym.Ask() - sym.Bid() > MaxSpreadPoints * _Point) {
      LogEvent("PREFLIGHT_REJECTED", "SPREAD_TOO_HIGH");
      return;
   }
   
   double entryPrice = (orderType == ORDER_TYPE_BUY) ? sym.Ask() : sym.Bid();
   double stopLoss = (orderType == ORDER_TYPE_BUY) ? sweepExtreme - (StopBufferATR * currentATR) : sweepExtreme + (StopBufferATR * currentATR);
   double riskPoints = MathAbs(entryPrice - stopLoss);
   
   if(riskPoints <= sym.StopsLevel() * _Point) return;
   
   // Volume Calculation
   double tickSize = sym.TickSize();
   double tickValue = sym.TickValue();
   if(tickSize == 0 || tickValue == 0) return;
   
   double riskMoney = acc.Equity() * (RiskPercent / 100.0);
   double ticksAtRisk = riskPoints / tickSize;
   double calculatedVolume = riskMoney / (ticksAtRisk * tickValue);
   
   double volStep = sym.LotsStep();
   double finalVolume = MathFloor(calculatedVolume / volStep) * volStep;
   if(finalVolume < sym.LotsMin()) return;
   if(finalVolume > sym.LotsMax()) finalVolume = sym.LotsMax();
   
   // Target Calculation (Fixed R or Target Money)
   double targetPrice = 0;
   if(TargetMode == FIXED_R) {
      targetPrice = (orderType == ORDER_TYPE_BUY) ? entryPrice + (riskPoints * TargetR) : entryPrice - (riskPoints * TargetR);
   } else if (TargetMode == TARGET_MONEY) {
      double targetTicksRequired = TargetMoney / (finalVolume * tickValue);
      double targetPoints = targetTicksRequired * tickSize;
      targetPrice = (orderType == ORDER_TYPE_BUY) ? entryPrice + targetPoints : entryPrice - targetPoints;
   }
   
   // Margin Check
   double marginReq = 0;
   if(!OrderCalcMargin(orderType, _Symbol, finalVolume, entryPrice, marginReq)) return;
   if(acc.FreeMargin() - marginReq < 0) return;
   
   if(orderType == ORDER_TYPE_BUY) {
      if(trade.Buy(finalVolume, _Symbol, entryPrice, stopLoss, targetPrice, TradeComment)) {
         tradesToday++;
         currentState = IN_POSITION;
         LogEvent("ORDER_RESULT", "BUY DEAL_CONFIRMED | Vol: " + DoubleToString(finalVolume, 2));
      }
   } else {
      if(trade.Sell(finalVolume, _Symbol, entryPrice, stopLoss, targetPrice, TradeComment)) {
         tradesToday++;
         currentState = IN_POSITION;
         LogEvent("ORDER_RESULT", "SELL DEAL_CONFIRMED | Vol: " + DoubleToString(finalVolume, 2));
      }
   }
}

//+------------------------------------------------------------------+
//| Management Engine                                                |
//+------------------------------------------------------------------+
void ManagePositions() {
   if(PositionsTotal() == 0) {
      if(currentState == IN_POSITION) currentState = WAITING_LIQUIDITY;
      return;
   }
   
   if(!UseBreakEven) return;
   
   for(int i=0; i<PositionsTotal(); i++) {
      if(pos.SelectByIndex(i)) {
         if(pos.Symbol() == _Symbol && pos.Magic() == MagicNumber) {
            double entry = pos.PriceOpen();
            double sl = pos.StopLoss();
            double current = pos.PriceCurrent();
            double risk = MathAbs(entry - sl);
            
            if(risk == 0) continue;
            
            if(pos.PositionType() == POSITION_TYPE_BUY) {
               if(current >= entry + (risk * BreakEvenTriggerR) && sl < entry) {
                  trade.PositionModify(pos.Ticket(), entry, pos.TakeProfit());
                  LogEvent("POSITION_MODIFY", "Break Even Applied");
               }
            } else if(pos.PositionType() == POSITION_TYPE_SELL) {
               if(current <= entry - (risk * BreakEvenTriggerR) && sl > entry) {
                  trade.PositionModify(pos.Ticket(), entry, pos.TakeProfit());
                  LogEvent("POSITION_MODIFY", "Break Even Applied");
               }
            }
         }
      }
   }
}

//+------------------------------------------------------------------+
//| Metric & Daily Limits Engine (Optimized for performance)         |
//+------------------------------------------------------------------+
void CalculateMetrics() {
   static ulong lastCalcMs = 0;
   ulong currentMs = GetTickCount64();
   
   // THROTTLE: Atualiza a matemática apenas 1 vez por segundo, desobstruindo o OnTick
   if(currentMs - lastCalcMs < 1000) return; 
   lastCalcMs = currentMs;

   datetime now = TimeCurrent();
   MqlDateTime dtNow; TimeToStruct(now, dtNow);
   MqlDateTime dtPrev; TimeToStruct(currentDay, dtPrev);
   
   if(dtNow.day_of_year != dtPrev.day_of_year || dtNow.year != dtPrev.year) {
      currentDay = now;
      tradesToday = 0;
      dailyBlocked = false;
      blockReason = "";
   }
   
   // Reset to start of day for Daily PnL
   MqlDateTime dtDayStart = dtNow;
   dtDayStart.hour = 0; dtDayStart.min = 0; dtDayStart.sec = 0;
   datetime dayStart = StructToTime(dtDayStart);
   
   // Reset to start of month for Monthly PnL
   MqlDateTime dtMonthStart = dtNow;
   dtMonthStart.day = 1; dtMonthStart.hour = 0; dtMonthStart.min = 0; dtMonthStart.sec = 0;
   datetime monthStart = StructToTime(dtMonthStart);
   
   if(HistorySelect(monthStart, now)) {
      dailyPnL = 0;
      monthlyPnL = 0;
      tradesToday = 0;
      for(int i=0; i<HistoryDealsTotal(); i++) {
         ulong deal = HistoryDealGetTicket(i);
         if(HistoryDealGetInteger(deal, DEAL_MAGIC) == MagicNumber && HistoryDealGetString(deal, DEAL_SYMBOL) == _Symbol) {
            double profit = HistoryDealGetDouble(deal, DEAL_PROFIT) + HistoryDealGetDouble(deal, DEAL_SWAP) + HistoryDealGetDouble(deal, DEAL_COMMISSION) + HistoryDealGetDouble(deal, DEAL_FEE);
            datetime dealTime = (datetime)HistoryDealGetInteger(deal, DEAL_TIME);
            
            monthlyPnL += profit;
            if(dealTime >= dayStart) {
               dailyPnL += profit;
               if((ENUM_DEAL_ENTRY)HistoryDealGetInteger(deal, DEAL_ENTRY) == DEAL_ENTRY_OUT) tradesToday++;
            }
         }
      }
   }
   
   // Check Daily Blocks
   if(!dailyBlocked) {
      if(dailyPnL <= -MaxDailyLossMoney) {
         dailyBlocked = true; blockReason = "MAX DAILY LOSS REACHED";
      } else if(dailyPnL >= DailyProfitTarget) {
         dailyBlocked = true; blockReason = "DAILY PROFIT TARGET REACHED";
      } else if(tradesToday >= MaxTradesPerDay) {
         dailyBlocked = true; blockReason = "MAX TRADES REACHED";
      }
   }
}

//+------------------------------------------------------------------+
//| Helpers                                                          |
//+------------------------------------------------------------------+
void AnalyzeCandle(MqlRates &rate, CandleFlow &flow) {
   flow.range = rate.high - rate.low;
   if(flow.range == 0) flow.range = _Point; 
   flow.body = MathAbs(rate.close - rate.open);
   flow.bodyRatio = flow.body / flow.range;
   flow.upperWickRatio = (rate.high - MathMax(rate.open, rate.close)) / flow.range;
   flow.lowerWickRatio = (MathMin(rate.open, rate.close) - rate.low) / flow.range;
   flow.clv = (rate.close - rate.low) / flow.range;
}

void GetLiquidityMap(MqlRates &rates[], int lookback, double &swingHigh, double &swingLow) {
   swingHigh = 0.0;
   swingLow = 999999.0;
   for(int i=2; i<=lookback+1; i++) {
      if(rates[i].high > swingHigh) swingHigh = rates[i].high;
      if(rates[i].low < swingLow) swingLow = rates[i].low;
   }
}

void LogEvent(string eventType, string message) {
   Print("[", eventType, "] ", message);
}

void LogSetupCandidate(string type, datetime time, double level, double pen, CandleFlow &flow) {
   PrintFormat("[SETUP_CANDIDATE] %s | T: %s | Lvl: %.5f | PenATR: %.2f | UpperWick: %.2f | LowerWick: %.2f | CLV: %.2f",
               type, TimeToString(time), level, pen, flow.upperWickRatio, flow.lowerWickRatio, flow.clv);
}

//+------------------------------------------------------------------+
//| Advanced Aesthetic Panel Engine                                  |
//+------------------------------------------------------------------+
void CreateLabel(string name, int x, int y, string text, int size, color clr, string font="Segoe UI", bool background=false, int w=0, int h=0) {
   string objName = "SFP_" + name;
   if(background) {
      ObjectCreate(0, objName, OBJ_RECTANGLE_LABEL, 0, 0, 0);
      ObjectSetInteger(0, objName, OBJPROP_XSIZE, w);
      ObjectSetInteger(0, objName, OBJPROP_YSIZE, h);
      ObjectSetInteger(0, objName, OBJPROP_BGCOLOR, clr);
      ObjectSetInteger(0, objName, OBJPROP_BORDER_TYPE, BORDER_FLAT);
      ObjectSetInteger(0, objName, OBJPROP_COLOR, clrDarkGray);
      ObjectSetInteger(0, objName, OBJPROP_ZORDER, 0); // Fundo fica atrás
   } else {
      ObjectCreate(0, objName, OBJ_LABEL, 0, 0, 0);
      ObjectSetString(0, objName, OBJPROP_TEXT, text);
      ObjectSetInteger(0, objName, OBJPROP_FONTSIZE, size);
      ObjectSetInteger(0, objName, OBJPROP_COLOR, clr);
      ObjectSetString(0, objName, OBJPROP_FONT, font);
      ObjectSetInteger(0, objName, OBJPROP_ZORDER, 1); // Textos ficam na frente
   }
   ObjectSetInteger(0, objName, OBJPROP_XDISTANCE, x);
   ObjectSetInteger(0, objName, OBJPROP_YDISTANCE, y);
   ObjectSetInteger(0, objName, OBJPROP_CORNER, CORNER_LEFT_UPPER);
   ObjectSetInteger(0, objName, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, objName, OBJPROP_HIDDEN, true);
   ObjectSetInteger(0, objName, OBJPROP_BACK, false);
}

void UpdateLabelText(string name, string text, color clr=clrNONE) {
   string objName = "SFP_" + name;
   if(ObjectFind(0, objName) >= 0) {
      ObjectSetString(0, objName, OBJPROP_TEXT, text);
      if(clr != clrNONE) ObjectSetInteger(0, objName, OBJPROP_COLOR, clr);
   }
}

void DrawPanel() {
   int X = PanelOffsetX; int Y = PanelOffsetY;
   
   // Base Shadow & Background
   CreateLabel("BG_SHADOW", X+3, Y+3, "", 0, C'10,10,10', "", true, 280, 245);
   CreateLabel("BG_MAIN", X, Y, "", 0, C'20,22,28', "", true, 280, 245);
   CreateLabel("HEADER_BG", X, Y, "", 0, C'30,35,45', "", true, 280, 45);
   
   // Header
   CreateLabel("TITLE", X+15, Y+8, "SENTINELFLOW PRO", 11, clrDeepSkyBlue, "Segoe UI Bold");
   CreateLabel("SUBTITLE", X+15, Y+26, "Liquidity & Candle Flow Engine v1.21", 8, clrSilver, "Segoe UI");
   
   // Separators & Sections
   CreateLabel("SEC_STATUS", X+15, Y+55, "SYSTEM STATUS", 8, clrGray, "Segoe UI Bold");
   CreateLabel("STATUS_VAL", X+120, Y+55, "INITIALIZING...", 8, clrWhite, "Segoe UI Bold");
   
   CreateLabel("SEC_SPREAD", X+15, Y+75, "Current Spread:", 8, clrSilver);
   CreateLabel("SPREAD_VAL", X+120, Y+75, "-", 8, clrWhite);
   
   CreateLabel("SEC_MODE", X+15, Y+90, "Target Mode:", 8, clrSilver);
   CreateLabel("MODE_VAL", X+120, Y+90, TargetMode == TARGET_MONEY ? "MONEY ($)" : "FIXED R", 8, clrDeepSkyBlue);

   CreateLabel("LINE_1", X+15, Y+110, "------------------------------------------------------", 8, C'40,45,55');

   // Metrics
   CreateLabel("SEC_METRICS", X+15, Y+125, "PERFORMANCE", 8, clrGray, "Segoe UI Bold");
   
   CreateLabel("LBL_D_PNL", X+15, Y+145, "Daily PnL / Goal:", 8, clrSilver);
   CreateLabel("VAL_D_PNL", X+120, Y+145, "$0.00 / $0.00", 8, clrWhite);
   
   CreateLabel("LBL_M_PNL", X+15, Y+160, "Monthly Net:", 8, clrSilver);
   CreateLabel("VAL_M_PNL", X+120, Y+160, "$0.00", 8, clrWhite);
   
   CreateLabel("LBL_TRADES", X+15, Y+175, "Trades Today:", 8, clrSilver);
   CreateLabel("VAL_TRADES", X+120, Y+175, "0 / 0", 8, clrWhite);

   CreateLabel("LINE_2", X+15, Y+195, "------------------------------------------------------", 8, C'40,45,55');

   // Position Status
   CreateLabel("LBL_POS", X+15, Y+210, "Active Position:", 8, clrSilver);
   CreateLabel("VAL_POS", X+120, Y+210, "NONE", 8, clrGray, "Segoe UI Bold");
}

void UpdatePanel() {
   // State
   string stateText = EnumToString(currentState);
   color stateColor = clrLightGray;
   if(dailyBlocked) {
      stateText = blockReason;
      stateColor = clrTomato;
   } else if (currentState == IN_POSITION) {
      stateColor = clrGold;
   } else if (currentState == WAITING_CONFIRMATION) {
      stateColor = clrDeepSkyBlue;
   }
   UpdateLabelText("STATUS_VAL", stateText, stateColor);
   
   // Spread
   double spread = (sym.Ask() - sym.Bid()) / _Point;
   color spColor = spread > MaxSpreadPoints ? clrTomato : clrWhite;
   UpdateLabelText("SPREAD_VAL", StringFormat("%.0f points (Max: %.0f)", spread, MaxSpreadPoints), spColor);
   
   // PnL & Metrics
   color dColor = dailyPnL > 0 ? clrLimeGreen : (dailyPnL < 0 ? clrTomato : clrWhite);
   UpdateLabelText("VAL_D_PNL", StringFormat("$%.2f / $%.2f", dailyPnL, DailyProfitTarget), dColor);
   
   color mColor = monthlyPnL > 0 ? clrLimeGreen : (monthlyPnL < 0 ? clrTomato : clrWhite);
   UpdateLabelText("VAL_M_PNL", StringFormat("$%.2f", monthlyPnL), mColor);
   
   color tColor = tradesToday >= MaxTradesPerDay ? clrOrange : clrWhite;
   UpdateLabelText("VAL_TRADES", StringFormat("%d / %d", tradesToday, MaxTradesPerDay), tColor);
   
   // Position Info
   if(PositionsTotal() > 0) {
      for(int i=0; i<PositionsTotal(); i++) {
         if(pos.SelectByIndex(i) && pos.Symbol() == _Symbol && pos.Magic() == MagicNumber) {
            double profit = pos.Profit() + pos.Swap() + pos.Commission();
            string dir = pos.PositionType() == POSITION_TYPE_BUY ? "BUY" : "SELL";
            color pColor = profit > 0 ? clrLimeGreen : clrTomato;
            UpdateLabelText("VAL_POS", StringFormat("%s %.2f | $%.2f", dir, pos.Volume(), profit), pColor);
            break;
         }
      }
   } else {
      UpdateLabelText("VAL_POS", "NONE", clrGray);
   }
   
   ChartRedraw();
}
//+------------------------------------------------------------------+