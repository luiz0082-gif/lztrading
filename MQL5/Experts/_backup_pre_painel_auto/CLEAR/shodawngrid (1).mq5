//+------------------------------------------------------------------+
//|                                          ShadowGridForward_WIN.mq5 |
//|                  Adaptado para Mini Índice Bovespa (WINZ26 etc.)   |
//|                  Buy/Sell Stop + Trailing + Fecha a outra          |
//|                  + Stop Loss em R$ + Meta Diária em R$             |
//+------------------------------------------------------------------+
#property copyright "Custom EA - versão Mini Índice (B3)"
#property version   "2.00"
#property strict
#include <Trade\Trade.mqh>
#include <Trade\PositionInfo.mqh>
#include <Trade\OrderInfo.mqh>

CTrade         trade;
CPositionInfo  pos;
COrderInfo     ord;

//==================== PARÂMETROS ====================
// WIN: 1 ponto = R$ 0,20 por contrato | tick mínimo = 5 pontos
input group "=== Configuração Principal ==="
input double   InpLot              = 1;           // Lote inicial (contratos)
input int      InpDistancePoints   = 100;         // Distância inicial Buy/Sell Stop (pontos, múltiplo de 5)
input int      InpInitialSLPoints  = 150;         // Stop Loss inicial (pontos, múltiplo de 5)
input int      InpTrailingStep     = 30;          // Passo do trailing (pontos, múltiplo de 5)
input double   InpMaxLossBRL       = 40.0;        // Stop Loss máximo em R$ (perda da cesta)
input double   InpDailyTargetBRL   = 100.0;       // Meta diária em R$
input int      InpMagic            = 20250928;    // Magic Number
input string   InpComment          = "ShadowGridWIN"; // Comentário das ordens

input group "=== Filtros ==="
input bool     InpOnlyBuy          = false;       // Operar somente compras
input bool     InpOnlySell         = false;       // Operar somente vendas
input bool     InpUseTimeFilter    = true;        // Usar filtro de horário (novas entradas)
input int      InpStartHour        = 9;           // Hora início
input int      InpStartMin         = 5;           // Minuto início
input int      InpEndHour          = 17;          // Hora fim (novas entradas)
input int      InpEndMin           = 0;           // Minuto fim (novas entradas)
input bool     InpUseForceClose    = true;        // Zerar tudo no fim do dia (day trade)
input int      InpCloseHour        = 17;          // Hora para zerar
input int      InpCloseMin         = 40;          // Minuto para zerar

//==================== VARIÁVEIS GLOBAIS ====================
double point;
double tickSize;
double minVolume;
double stepVolume;
int    digits;
ulong  buyStopTicket  = 0;
ulong  sellStopTicket = 0;
int    currentDirection = 0; // 1 = buy basket, -1 = sell basket, 0 = flat
bool   tradingAllowed = true;
datetime lastDayChecked = 0;

//+------------------------------------------------------------------+
int OnInit()
{
   point      = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
   tickSize   = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   minVolume  = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
   stepVolume = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
   digits     = (int)SymbolInfoInteger(_Symbol, SYMBOL_DIGITS);

   if(tickSize <= 0) tickSize = point;

   trade.SetExpertMagicNumber(InpMagic);
   trade.SetDeviationInPoints(50);
   trade.SetTypeFillingBySymbol(_Symbol);

   lastDayChecked = 0;
   tradingAllowed = true;

   Print("EA Shadow WIN iniciado | ", _Symbol,
         " | MaxLoss=R$", InpMaxLossBRL,
         " | Meta Diária=R$", InpDailyTargetBRL,
         " | Dist=", InpDistancePoints, " pts | SL Inicial=", InpInitialSLPoints,
         " pts | Trailing=", InpTrailingStep, " pts | Tick=", tickSize);
   return(INIT_SUCCEEDED);
}
//+------------------------------------------------------------------+
void OnDeinit(const int reason)
{
}
//+------------------------------------------------------------------+
void OnTick()
{
   CheckNewDay();

   // Fechamento forçado de fim de dia (sempre ativo, mesmo após meta)
   if(InpUseForceClose && IsPastCloseTime())
   {
      if(CountPositions() > 0 || CountPending() > 0)
      {
         Print(">>> Fim do pregão: zerando posições e cancelando pendentes.");
         CloseAllPositions();
         CancelAllPending();
         currentDirection = 0;
         buyStopTicket = 0;
         sellStopTicket = 0;
      }
      return;
   }

   if(!tradingAllowed) return;   // meta diária batida

   int totalPos = CountPositions();

   if(totalPos == 0)
   {
      currentDirection = 0;

      // Filtro de horário só bloqueia NOVAS entradas
      if(InpUseTimeFilter && !IsTradingTime())
      {
         if(CountPending() > 0) CancelAllPending();
         buyStopTicket = 0;
         sellStopTicket = 0;
         return;
      }
      ManageFlatState();
   }
   else
   {
      ManageInPosition();
   }
}
//+------------------------------------------------------------------+
// Detecta novo dia e libera o trading novamente
//+------------------------------------------------------------------+
void CheckNewDay()
{
   MqlDateTime dt;
   TimeCurrent(dt);
   datetime today = StringToTime(IntegerToString(dt.year) + "." +
                                 IntegerToString(dt.mon) + "." +
                                 IntegerToString(dt.day));

   if(today != lastDayChecked)
   {
      lastDayChecked = today;
      tradingAllowed = true;
      Print(">>> Novo dia detectado. Trading liberado novamente.");
   }
}
//+------------------------------------------------------------------+
// Utilitários de normalização para B3
//+------------------------------------------------------------------+
double NormTick(double price)
{
   return NormalizeDouble(MathRound(price / tickSize) * tickSize, digits);
}

double NormLot(double lot)
{
   double l = MathFloor(lot / stepVolume) * stepVolume;
   if(l < minVolume) l = minVolume;
   return NormalizeDouble(l, 0);
}

double MinStopDistance()
{
   long stopsLevel  = SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL);
   long freezeLevel = SymbolInfoInteger(_Symbol, SYMBOL_TRADE_FREEZE_LEVEL);
   return MathMax((double)stopsLevel, (double)freezeLevel) * point;
}
//+------------------------------------------------------------------+
// Estado FLAT - Buy Stop / Sell Stop com SL inicial
//+------------------------------------------------------------------+
void ManageFlatState()
{
   double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   if(ask <= 0 || bid <= 0) return;

   double minDist = MinStopDistance();
   double dist    = MathMax(InpDistancePoints * point, minDist + tickSize);
   double slDist  = MathMax(InpInitialSLPoints * point, minDist + tickSize);
   double lot     = NormLot(InpLot);

   double buyPrice  = NormTick(ask + dist);
   double sellPrice = NormTick(bid - dist);

   double buySL  = NormTick(buyPrice  - slDist);
   double sellSL = NormTick(sellPrice + slDist);

   // --- BUY STOP ---
   if(!InpOnlySell)
   {
      if(buyStopTicket == 0 || !OrderExists(buyStopTicket))
      {
         // ORDER_TIME_DAY: a B3 normalmente não aceita GTC em ordens stop
         if(trade.BuyStop(lot, buyPrice, _Symbol, buySL, 0, ORDER_TIME_DAY, 0, InpComment))
            buyStopTicket = trade.ResultOrder();
         else
            Print("Falha BuyStop: ", trade.ResultRetcode(), " - ", trade.ResultRetcodeDescription());
      }
   }

   // --- SELL STOP ---
   if(!InpOnlyBuy)
   {
      if(sellStopTicket == 0 || !OrderExists(sellStopTicket))
      {
         if(trade.SellStop(lot, sellPrice, _Symbol, sellSL, 0, ORDER_TIME_DAY, 0, InpComment))
            sellStopTicket = trade.ResultOrder();
         else
            Print("Falha SellStop: ", trade.ResultRetcode(), " - ", trade.ResultRetcodeDescription());
      }
   }
}
//+------------------------------------------------------------------+
// Estado COM POSIÇÃO
//+------------------------------------------------------------------+
void ManageInPosition()
{
   if(currentDirection == 0)
   {
      if(HasBuyPositions()) currentDirection = 1;
      else if(HasSellPositions()) currentDirection = -1;
   }

   // 0. Checa Meta Diária e Max Loss
   if(CheckDailyTarget() || CheckMaxLoss())
      return;

   // 1. Cancela a ordem pendente do lado contrário
   if(currentDirection == 1)
   {
      if(sellStopTicket > 0) { trade.OrderDelete(sellStopTicket); sellStopTicket = 0; }
      DeletePendingByType(ORDER_TYPE_SELL_STOP);
   }
   else if(currentDirection == -1)
   {
      if(buyStopTicket > 0) { trade.OrderDelete(buyStopTicket); buyStopTicket = 0; }
      DeletePendingByType(ORDER_TYPE_BUY_STOP);
   }

   // 2. Trailing
   ApplyTrailingStop();
}
//+------------------------------------------------------------------+
// Verifica Meta Diária (R$)
//+------------------------------------------------------------------+
bool CheckDailyTarget()
{
   if(InpDailyTargetBRL <= 0) return false;

   double dailyProfit = GetDailyProfit();

   if(dailyProfit >= InpDailyTargetBRL)
   {
      Print(">>> META DIÁRIA ATINGIDA: R$", DoubleToString(dailyProfit, 2),
            " | Fechando tudo e parando de operar até amanhã...");

      CloseAllPositions();
      CancelAllPending();

      currentDirection = 0;
      buyStopTicket = 0;
      sellStopTicket = 0;
      tradingAllowed = false;

      return true;
   }

   return false;
}
//+------------------------------------------------------------------+
// Lucro do dia (fechadas + flutuante)
//+------------------------------------------------------------------+
double GetDailyProfit()
{
   double profit = 0.0;

   // 1. Flutuante
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      if(!pos.SelectByIndex(i)) continue;
      if(pos.Symbol() != _Symbol || pos.Magic() != InpMagic) continue;

      profit += pos.Profit() + pos.Swap();
   }

   // 2. Fechadas hoje
   datetime dayStart = StringToTime(TimeToString(TimeCurrent(), TIME_DATE));

   if(HistorySelect(dayStart, TimeCurrent()))
   {
      int total = HistoryDealsTotal();
      for(int i = 0; i < total; i++)
      {
         ulong ticket = HistoryDealGetTicket(i);
         if(ticket == 0) continue;

         if(HistoryDealGetString(ticket, DEAL_SYMBOL) != _Symbol) continue;
         if(HistoryDealGetInteger(ticket, DEAL_MAGIC) != InpMagic) continue;

         ENUM_DEAL_ENTRY entry = (ENUM_DEAL_ENTRY)HistoryDealGetInteger(ticket, DEAL_ENTRY);
         if(entry != DEAL_ENTRY_OUT && entry != DEAL_ENTRY_OUT_BY) continue;

         // Na B3 a corretagem/emolumentos podem vir no deal de entrada e saída
         profit += HistoryDealGetDouble(ticket, DEAL_PROFIT) +
                   HistoryDealGetDouble(ticket, DEAL_SWAP) +
                   HistoryDealGetDouble(ticket, DEAL_COMMISSION);
      }
   }

   return profit;
}
//+------------------------------------------------------------------+
// Max Loss da cesta (R$)
//+------------------------------------------------------------------+
bool CheckMaxLoss()
{
   if(InpMaxLossBRL <= 0) return false;

   double totalProfit = 0.0;

   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      if(!pos.SelectByIndex(i)) continue;
      if(pos.Symbol() != _Symbol || pos.Magic() != InpMagic) continue;

      totalProfit += pos.Profit() + pos.Swap();
   }

   if(totalProfit <= -InpMaxLossBRL)
   {
      Print(">>> MAX LOSS atingido: R$", DoubleToString(totalProfit, 2),
            " | Fechando todas as posições e pendentes...");

      CloseAllPositions();
      CancelAllPending();

      currentDirection = 0;
      buyStopTicket = 0;
      sellStopTicket = 0;

      return true;
   }

   return false;
}
//+------------------------------------------------------------------+
void CloseAllPositions()
{
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      if(!pos.SelectByIndex(i)) continue;
      if(pos.Symbol() != _Symbol || pos.Magic() != InpMagic) continue;

      trade.PositionClose(pos.Ticket());
   }
}
//+------------------------------------------------------------------+
void CancelAllPending()
{
   for(int i = OrdersTotal() - 1; i >= 0; i--)
   {
      if(!ord.SelectByIndex(i)) continue;
      if(ord.Symbol() != _Symbol || ord.Magic() != InpMagic) continue;

      trade.OrderDelete(ord.Ticket());
   }
}
//+------------------------------------------------------------------+
// Trailing Stop - respeita tick de 5 pts e distância mínima da B3
//+------------------------------------------------------------------+
void ApplyTrailingStop()
{
   double trailDist = MathMax(InpTrailingStep * point, MinStopDistance() + tickSize);

   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      if(!pos.SelectByIndex(i)) continue;
      if(pos.Symbol() != _Symbol || pos.Magic() != InpMagic) continue;

      double currentSL = pos.StopLoss();

      if(pos.PositionType() == POSITION_TYPE_BUY)
      {
         double bid   = SymbolInfoDouble(_Symbol, SYMBOL_BID);
         double newSL = NormTick(bid - trailDist);

         // Só sobe, e só se avançar pelo menos 1 tick (evita spam de modificações)
         if(currentSL == 0 || newSL >= currentSL + tickSize)
            trade.PositionModify(pos.Ticket(), newSL, pos.TakeProfit());
      }
      else if(pos.PositionType() == POSITION_TYPE_SELL)
      {
         double ask   = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
         double newSL = NormTick(ask + trailDist);

         // Só desce
         if(currentSL == 0 || newSL <= currentSL - tickSize)
            trade.PositionModify(pos.Ticket(), newSL, pos.TakeProfit());
      }
   }
}
//+------------------------------------------------------------------+
// Funções auxiliares
//+------------------------------------------------------------------+
int CountPositions()
{
   int count = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      if(pos.SelectByIndex(i) && pos.Symbol() == _Symbol && pos.Magic() == InpMagic)
         count++;
   }
   return count;
}

int CountPending()
{
   int count = 0;
   for(int i = OrdersTotal() - 1; i >= 0; i--)
   {
      if(ord.SelectByIndex(i) && ord.Symbol() == _Symbol && ord.Magic() == InpMagic)
         count++;
   }
   return count;
}

bool HasBuyPositions()
{
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      if(pos.SelectByIndex(i) && pos.Symbol() == _Symbol && pos.Magic() == InpMagic)
         if(pos.PositionType() == POSITION_TYPE_BUY) return true;
   }
   return false;
}

bool HasSellPositions()
{
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      if(pos.SelectByIndex(i) && pos.Symbol() == _Symbol && pos.Magic() == InpMagic)
         if(pos.PositionType() == POSITION_TYPE_SELL) return true;
   }
   return false;
}

bool OrderExists(ulong ticket)
{
   return ord.Select(ticket);
}

void DeletePendingByType(ENUM_ORDER_TYPE type)
{
   for(int i = OrdersTotal() - 1; i >= 0; i--)
   {
      if(ord.SelectByIndex(i) && ord.Symbol() == _Symbol && ord.Magic() == InpMagic)
      {
         if(ord.OrderType() == type)
            trade.OrderDelete(ord.Ticket());
      }
   }
}

bool IsTradingTime()
{
   MqlDateTime dt;
   TimeCurrent(dt);
   int now   = dt.hour * 60 + dt.min;
   int start = InpStartHour * 60 + InpStartMin;
   int end   = InpEndHour * 60 + InpEndMin;
   return (now >= start && now < end);
}

bool IsPastCloseTime()
{
   MqlDateTime dt;
   TimeCurrent(dt);
   int now = dt.hour * 60 + dt.min;
   return (now >= InpCloseHour * 60 + InpCloseMin);
}
//+------------------------------------------------------------------+