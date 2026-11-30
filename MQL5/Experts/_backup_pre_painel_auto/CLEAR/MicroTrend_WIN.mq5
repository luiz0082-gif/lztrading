//+------------------------------------------------------------------+
//|                                       MicroTrend_WIN_v1_2.mq5    |
//|      EA WIN M1 - HFT de Velas Puro + Controle de Perda           |
//|      v1.29: Sem filtros de bloqueio, disparo em toda vela         |
//+------------------------------------------------------------------+
#property copyright "Estratégia para WIN"
#property version   "1.29"
#property strict

#include <Trade\Trade.mqh>
#include <Trade\SymbolInfo.mqh>

//--- Parâmetros da Estratégia
input double   InpLotSize            = 1.0;
input int      InpStopLossPoints     = 40;     // Stop curto (8 ticks)
input int      InpTakeProfitPoints   = 40;     // Alvo curto (8 ticks)
input int      InpBreakEvenPoints    = 20;     // Protege a entrada após +20 pts
input int      InpTimeStopMinutes    = 5;      // Se não andar em 5 min, fecha a mercado
input int      InpMaxSpreadTicks     = 3;      // Não opera se spread > 3 ticks
input int      InpMaxTradesPerBar    = 2;      // Permite reentrada na mesma vela
input int      InpSlippageTicks      = 1;
input ulong    InpMagicNumber        = 20241105;

//--- Horário
input int      InpServerOffsetHours  = 3;
input int      InpB3StartHour        = 9;
input int      InpB3EndHour          = 17;

//--- Painel
input bool     InpShowDashboard      = true;
input bool     InpDiagnosticMode     = true;

CTrade         trade;
CSymbolInfo    symbolInfo;
double         point, tickSize, tickValue;
datetime       lastBarTime     = 0;
datetime       entryTime       = 0;
int            tradesThisBar   = 0;

//+------------------------------------------------------------------+
int OnInit()
  {
   if(StringFind(_Symbol, "WIN") < 0) return(INIT_FAILED);

   symbolInfo.Name(_Symbol); symbolInfo.Refresh();
   point = symbolInfo.Point(); tickSize = symbolInfo.TickSize(); tickValue = symbolInfo.TickValue();
   if(point <= 0 || tickSize <= 0) return(INIT_FAILED);

   trade.SetExpertMagicNumber(InpMagicNumber);
   trade.SetDeviationInPoints((int)MathMax(1, InpSlippageTicks * (tickSize / point)));
   trade.SetTypeFillingBySymbol(_Symbol);

   Print("=== EA v1.29 OK (HFT de Velas Puro) ===");
   Print("Símbolo=", _Symbol, " | point=", point, " | tickSize=", tickSize);
   Print("Aviso: O Strategy Tester precisa estar em 'Cada tick baseado em ticks reais'.");
   return(INIT_SUCCEEDED);
  }

//+------------------------------------------------------------------+
void OnDeinit(const int reason) {}

//+------------------------------------------------------------------+
void OnTick()
  {
   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   if(bid <= 0.0 || ask <= 0.0) return;

   //--- Time Stop: Se o trade não foi para lugar nenhum, fecha.
   if(PositionSelect(_Symbol) && entryTime > 0)
     {
      if((TimeCurrent() - entryTime) >= InpTimeStopMinutes * 60)
        {
         ClosePosition();
         Print("[TIMESTOP] Trade fechado por tempo.");
         return;
        }
     }

   if(!IsTradingHour())
     {
      if(PositionSelect(_Symbol)) ClosePosition();
      return;
     }

   //--- Spread
   long spreadPts = SymbolInfoInteger(_Symbol, SYMBOL_SPREAD);
   if(spreadPts <= 0) spreadPts = (long)MathRound((ask - bid) / point);
   double spreadTicks = (double)spreadPts / (tickSize / point);
   if(spreadTicks > InpMaxSpreadTicks) return;

   //--- Velas
   MqlRates rates[];
   if(CopyRates(_Symbol, PERIOD_CURRENT, 0, 3, rates) < 3) return;
   ArraySetAsSeries(rates, true);

   bool isNewBar = (rates[1].time != lastBarTime);
   if(isNewBar) { lastBarTime = rates[1].time; tradesThisBar = 0; }

   double close = rates[1].close;
   double open  = rates[1].open;

   //--- Sinal Puro (Direção da Vela)
   bool buySignal  = (close > open);
   bool sellSignal = (close < open);

   //--- Se já tem posição, gerencia (Break-even)
   if(PositionSelect(_Symbol))
     {
      ManagePosition(bid, ask);
      return;
     }

   //--- Controle de Frequência
   if(tradesThisBar >= InpMaxTradesPerBar) return;
   if(!isNewBar) return; // Só dispara na virada da vela

   if(InpDiagnosticMode && isNewBar)
      PrintFormat("[DIAG] Nova Vela: C=%.2f O=%.2f | Sinal: %s", close, open, (buySignal?"BUY":(sellSignal?"SELL":"NEUTRO")));

   if(buySignal)
     {
      if(OpenBuy()) { tradesThisBar++; entryTime = TimeCurrent(); }
     }
   else if(sellSignal)
     {
      if(OpenSell()) { tradesThisBar++; entryTime = TimeCurrent(); }
     }
  }

//+------------------------------------------------------------------+
bool IsTradingHour()
  {
   MqlDateTime dt; TimeCurrent(dt);
   int hB3 = dt.hour - InpServerOffsetHours;
   if(hB3 < 0) hB3 += 24;
   if(hB3 > 23) hB3 -= 24;
   return (hB3 >= InpB3StartHour && hB3 < InpB3EndHour);
  }

//+------------------------------------------------------------------+
double RoundToTick(double price) { return MathRound(price / tickSize) * tickSize; }

//+------------------------------------------------------------------+
bool OpenBuy()
  {
   double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   double sl = RoundToTick(ask - InpStopLossPoints * point);
   double tp = RoundToTick(ask + InpTakeProfitPoints * point);
   if(!trade.Buy(InpLotSize, _Symbol, ask, sl, tp, "MT v1.29 Buy")) return false;
   PrintFormat("[OK BUY] %.2f SL=%.2f TP=%.2f", trade.ResultPrice(), sl, tp);
   return true;
  }

//+------------------------------------------------------------------+
bool OpenSell()
  {
   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double sl = RoundToTick(bid + InpStopLossPoints * point);
   double tp = RoundToTick(bid - InpTakeProfitPoints * point);
   if(!trade.Sell(InpLotSize, _Symbol, bid, sl, tp, "MT v1.29 Sell")) return false;
   PrintFormat("[OK SELL] %.2f SL=%.2f TP=%.2f", trade.ResultPrice(), sl, tp);
   return true;
  }

//+------------------------------------------------------------------+
void ManagePosition(double bid, double ask)
  {
   double openPrice = PositionGetDouble(POSITION_PRICE_OPEN);
   double currentSL = PositionGetDouble(POSITION_SL);
   double currentTP = PositionGetDouble(POSITION_TP);
   long   type      = PositionGetInteger(POSITION_TYPE);

   if(type == POSITION_TYPE_BUY)
     {
      double profitPts = (bid - openPrice) / point;
      if(profitPts >= InpBreakEvenPoints && currentSL < openPrice)
         trade.PositionModify(_Symbol, RoundToTick(openPrice), currentTP);
     }
   else if(type == POSITION_TYPE_SELL)
     {
      double profitPts = (openPrice - ask) / point;
      if(profitPts >= InpBreakEvenPoints && (currentSL > openPrice || currentSL == 0))
         trade.PositionModify(_Symbol, RoundToTick(openPrice), currentTP);
     }
  }

//+------------------------------------------------------------------+
void ClosePosition()
  {
   if(PositionSelect(_Symbol)) trade.PositionClose(_Symbol);
   entryTime = 0;
  }
//+------------------------------------------------------------------+