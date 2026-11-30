//+------------------------------------------------------------------+
//|                                      MicroTrend_WIN_v2_00.mq5    |
//| WIN M1 - rompimento de volatilidade + momentum + trailing        |
//| v2.00: entradas por tick, reentradas em retestes e gestão robusta  |
//+------------------------------------------------------------------+
#property copyright "MicroTrend WIN"
#property version   "2.00"
#property strict

#include <Trade/Trade.mqh>

//--- Sinal e volatilidade
input ENUM_TIMEFRAMES InpSignalTF          = PERIOD_M1;
input int      InpATRPeriod                = 14;
input int      InpATRReferencePeriod       = 50;
input int      InpFastEMAPeriod             = 9;
input int      InpSlowEMAPeriod             = 21;
input double   InpMinATRPoints              = 25.0;
input double   InpATRExpansionFactor       = 0.90; // ATR(14) >= ATR(50) * fator
input double   InpBreakoutBufferPoints     = 0.0;  // 0 = rompeu a máxima/mínima, já pode entrar

//--- Execução: agressiva, sem limitar a uma entrada por candle
input double   InpLotSize                  = 1.0;
input int      InpMaxEntriesPerBar         = 3;    // 0 = sem limite por candle
input int      InpMaxSpreadTicks           = 3;    // 0 = filtro desativado
input int      InpSlippageTicks             = 3;

//--- Saídas. O parcial foi removido porque não funciona com 1 contrato.
input bool     InpUseStopLoss              = true;
input int      InpStopLossPoints           = 40;
input int      InpTakeProfitPoints         = 120;  // 0 = sem TP fixo
input bool     InpUseBreakEven             = true;
input int      InpBreakEvenTriggerPoints   = 40;
input int      InpBreakEvenOffsetPoints    = 5;
input bool     InpTrailAfterBreakEven      = true;
input int      InpTrailStartPoints         = 60;
input double   InpTrailATRFactor           = 0.80;
input int      InpMinTrailPoints           = 20;

//--- Horário B3
input bool     InpUseTradingHours          = true;
input bool     InpCloseAtSessionEnd        = true;
input int      InpServerOffsetHours        = 3;    // hora B3 = hora servidor - offset
input int      InpB3StartHour              = 9;
input int      InpB3EndHour                = 17;

//--- Geral
input ulong    InpMagicNumber              = 20241105;
input bool     InpDiagnosticMode           = true;
input bool     InpShowDashboard            = true;

//--- Painel
input int      InpPanelX                   = 10;
input int      InpPanelY                   = 20;
input color    InpPanelBg                  = C'30,30,40';
input color    InpPanelFg                  = clrWhite;
input color    InpPanelBorder              = C'90,90,110';
input color    InpPanelLabelColor          = clrLightGray;
input color    InpPanelPositive            = clrLime;
input color    InpPanelNegative            = clrTomato;

#define OBJ_BG      "MTWIN2_BG"
#define OBJ_TITLE   "MTWIN2_TITLE"
#define OBJ_L_PROF  "MTWIN2_L_PROF"
#define OBJ_V_PROF  "MTWIN2_V_PROF"
#define OBJ_L_WL    "MTWIN2_L_WL"
#define OBJ_V_WL    "MTWIN2_V_WL"
#define OBJ_L_WR    "MTWIN2_L_WR"
#define OBJ_V_WR    "MTWIN2_V_WR"
#define OBJ_L_TRD   "MTWIN2_L_TRD"
#define OBJ_V_TRD   "MTWIN2_V_TRD"
#define OBJ_L_NOTE  "MTWIN2_L_NOTE"

#define PANEL_W 300
#define PANEL_H 178

struct DailyStats
  {
   double profit;
   int    wins;
   int    losses;
   int    total;
  };

CTrade   trade;
int      atrHandle       = INVALID_HANDLE;
int      atrRefHandle    = INVALID_HANDLE;
int      fastEmaHandle   = INVALID_HANDLE;
int      slowEmaHandle   = INVALID_HANDLE;
double   pointSize       = 0.0;
double   tickSize        = 0.0;
datetime lastBarTime     = 0;
datetime lastDashUpdate  = 0;
int      entriesThisBar  = 0;
bool     buyBreakArmed   = true;
bool     sellBreakArmed  = true;
datetime lastCloseLog   = 0;

//+------------------------------------------------------------------+
int OnInit()
  {
   if(StringFind(_Symbol,"WIN") < 0)
     {
      Print("[FATAL] Este EA foi feito para símbolos WIN. Símbolo atual: ",_Symbol);
      return(INIT_FAILED);
     }
   if(InpATRPeriod < 2 || InpATRReferencePeriod < 2 ||
      InpFastEMAPeriod < 2 || InpSlowEMAPeriod < 2 ||
      InpMinATRPoints < 0.0 || InpATRExpansionFactor < 0.0 ||
      InpBreakoutBufferPoints < 0.0 || InpLotSize <= 0.0 ||
      InpMaxEntriesPerBar < 0 || InpMaxSpreadTicks < 0)
     {
      Print("[FATAL] Há parâmetros de entrada inválidos. Revise períodos, ATR, volume e limites.");
      return(INIT_FAILED);
     }

   pointSize = SymbolInfoDouble(_Symbol,SYMBOL_POINT);
   tickSize  = SymbolInfoDouble(_Symbol,SYMBOL_TRADE_TICK_SIZE);
   if(pointSize <= 0.0 || tickSize <= 0.0)
     {
      Print("[FATAL] POINT ou TICK_SIZE inválido.");
      return(INIT_FAILED);
     }

   atrHandle     = iATR(_Symbol,InpSignalTF,InpATRPeriod);
   atrRefHandle  = iATR(_Symbol,InpSignalTF,InpATRReferencePeriod);
   fastEmaHandle = iMA(_Symbol,InpSignalTF,InpFastEMAPeriod,0,MODE_EMA,PRICE_CLOSE);
   slowEmaHandle = iMA(_Symbol,InpSignalTF,InpSlowEMAPeriod,0,MODE_EMA,PRICE_CLOSE);

   if(atrHandle == INVALID_HANDLE || atrRefHandle == INVALID_HANDLE ||
      fastEmaHandle == INVALID_HANDLE || slowEmaHandle == INVALID_HANDLE)
     {
      Print("[FATAL] Falha ao criar um ou mais indicadores.");
      return(INIT_FAILED);
     }

   if(!IsVolumeValid(InpLotSize))
     {
      PrintFormat("[FATAL] Volume %.2f incompatível com mínimo/passos do ativo. Min=%.2f Step=%.2f Max=%.2f",
                  InpLotSize,
                  SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_MIN),
                  SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_STEP),
                  SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_MAX));
      return(INIT_FAILED);
     }

   trade.SetExpertMagicNumber(InpMagicNumber);
   trade.SetDeviationInPoints((int)MathMax(1,InpSlippageTicks * tickSize / pointSize));
   trade.SetTypeFillingBySymbol(_Symbol);
   trade.SetAsyncMode(false);

   if(InpShowDashboard)
     {
      CreateDashboard();
      UpdateDashboard();
     }

   MqlDateTime srv, b3;
   TimeToStruct(TimeCurrent(),srv);
   TimeToStruct(GetB3Now(),b3);

   Print("========================================================");
   Print("MicroTrend WIN v2.00 iniciado");
   Print("Símbolo=",_Symbol," | TF sinal=",EnumToString(InpSignalTF),
         " | Point=",DoubleToString(pointSize,_Digits),
         " | TickSize=",DoubleToString(tickSize,_Digits));
   PrintFormat("Servidor=%02d:%02d | B3 calculado=%02d:%02d | Offset=%d h",
               srv.hour,srv.min,b3.hour,b3.min,InpServerOffsetHours);
   PrintFormat("Entrada: rompimento da máxima/mínima anterior | EMA %d/%d | ATR %d/%d | ATR mínimo %.1f pts",
               InpFastEMAPeriod,InpSlowEMAPeriod,InpATRPeriod,InpATRReferencePeriod,InpMinATRPoints);
   PrintFormat("Execução: lote %.2f | máximo entradas/candle=%d (0=ilimitado) | spread máximo=%d ticks (0=off)",
               InpLotSize,InpMaxEntriesPerBar,InpMaxSpreadTicks);
   PrintFormat("Saída: SL %s (%d) | TP %d | BE %d/+%d | trailing %s a partir de %d / %.2f ATR",
               (InpUseStopLoss?"ON":"OFF"),InpStopLossPoints,InpTakeProfitPoints,
               InpBreakEvenTriggerPoints,InpBreakEvenOffsetPoints,
               (InpTrailAfterBreakEven?"ON":"OFF"),InpTrailStartPoints,InpTrailATRFactor);
   Print("ATENÇÃO: confirme o offset do servidor antes de usar a trava de horário em conta real.");
   Print("========================================================");

   return(INIT_SUCCEEDED);
  }

//+------------------------------------------------------------------+
void OnDeinit(const int reason)
  {
   if(atrHandle    != INVALID_HANDLE) IndicatorRelease(atrHandle);
   if(atrRefHandle != INVALID_HANDLE) IndicatorRelease(atrRefHandle);
   if(fastEmaHandle!= INVALID_HANDLE) IndicatorRelease(fastEmaHandle);
   if(slowEmaHandle!= INVALID_HANDLE) IndicatorRelease(slowEmaHandle);
   DestroyDashboard();
  }

//+------------------------------------------------------------------+
void OnTick()
  {
   MqlTick tick;
   if(!SymbolInfoTick(_Symbol,tick) || tick.bid <= 0.0 || tick.ask <= 0.0)
      return;

   if(InpShowDashboard && TimeCurrent()-lastDashUpdate >= 2)
     {
      UpdateDashboard();
      lastDashUpdate = TimeCurrent();
     }

   // Gestão vem antes dos filtros de entrada. Spread alto não pode congelar o trailing.
   double atrClosed = ReadOneBuffer(atrHandle,1);
   ManageOurPositions(tick.bid,tick.ask,atrClosed);

   if(InpUseTradingHours && !IsTradingHour())
     {
      if(InpCloseAtSessionEnd)
         CloseOurPositions();
      return;
     }

   int neededBars = MathMax(InpATRReferencePeriod,InpSlowEMAPeriod) + 5;
   if(Bars(_Symbol,InpSignalTF) < neededBars)
      return;

   MqlRates rates[];
   ArraySetAsSeries(rates,true);
   if(CopyRates(_Symbol,InpSignalTF,0,3,rates) < 3)
      return;

   // CopyBuffer(start=1,count=2): índice 0 = candle shift 2; índice 1 = candle fechado shift 1.
   double fastEma[2], slowEma[2];
   if(CopyBuffer(fastEmaHandle,0,1,2,fastEma) != 2)
      return;
   if(CopyBuffer(slowEmaHandle,0,1,2,slowEma) != 2)
      return;

   double atrRef = ReadOneBuffer(atrRefHandle,1);
   if(atrClosed <= 0.0 || atrRef <= 0.0)
      return;

   bool isNewBar = (rates[0].time != lastBarTime);
   if(isNewBar)
     {
      lastBarTime    = rates[0].time;
      entriesThisBar = 0;
      buyBreakArmed  = true;
      sellBreakArmed = true;
     }

   double spreadTicks = (tick.ask-tick.bid)/tickSize;
   bool spreadOK = (InpMaxSpreadTicks <= 0 || spreadTicks <= InpMaxSpreadTicks);

   double atrPoints = atrClosed/pointSize;
   bool volatilityOK = (atrPoints >= InpMinATRPoints &&
                        atrClosed >= atrRef*InpATRExpansionFactor);

   double previousClose = rates[1].close;
   double emaFastClosed = fastEma[1];
   double emaSlowClosed = slowEma[1];

   // Direção exige alinhamento das médias e preço do candle fechado do lado correto.
   bool buyTrend  = (emaFastClosed > emaSlowClosed && previousClose > emaFastClosed);
   bool sellTrend = (emaFastClosed < emaSlowClosed && previousClose < emaFastClosed);

   double buyLevel  = rates[1].high + InpBreakoutBufferPoints*pointSize;
   double sellLevel = rates[1].low  - InpBreakoutBufferPoints*pointSize;

   // O rompimento fica armado até ser executado ou o preço voltar para dentro da faixa.
   // Isso permite reteste e novo rompimento no mesmo candle, sem disparar ordens em todo tick.
   if(tick.bid <= buyLevel)  buyBreakArmed  = true;
   if(tick.bid >= sellLevel) sellBreakArmed = true;

   bool buyBreak  = (buyBreakArmed  && tick.bid > buyLevel);
   bool sellBreak = (sellBreakArmed && tick.bid < sellLevel);

   if(InpDiagnosticMode && isNewBar)
     {
      MqlDateTime b3;
      TimeToStruct(rates[0].time-InpServerOffsetHours*3600,b3);
      PrintFormat("[BAR] %s B3=%02d:%02d C1=%.2f EMA%d=%.2f EMA%d=%.2f ATR=%.1f ATRref=%.1f spread=%.2f ticks | vol=%s | trend B/S=%s/%s",
                  TimeToString(rates[0].time,TIME_DATE|TIME_MINUTES),b3.hour,b3.min,
                  previousClose,InpFastEMAPeriod,emaFastClosed,InpSlowEMAPeriod,emaSlowClosed,
                  atrPoints,atrRef/pointSize,spreadTicks,
                  (volatilityOK?"OK":"BAIXA"),
                  (buyTrend?"SIM":"nao"),(sellTrend?"SIM":"nao"));
     }

   if(!volatilityOK || !spreadOK)
      return;

   // Uma posição por vez. Não há bloqueio artificial de uma entrada por candle.
   if(HasOurPosition())
     {
      if(buyBreak)  buyBreakArmed  = false;
      if(sellBreak) sellBreakArmed = false;
      return;
     }

   // Em conta netting, uma posição manual/de outro EA no mesmo símbolo seria misturada.
   if(HasForeignNettingPosition())
      return;

   if(InpMaxEntriesPerBar > 0 && entriesThisBar >= InpMaxEntriesPerBar)
      return;

   if(buyBreak && buyTrend)
     {
      if(OpenBuy(atrPoints,spreadTicks))
        {
         entriesThisBar++;
         buyBreakArmed  = false;
         sellBreakArmed = false;
        }
     }
   else if(sellBreak && sellTrend)
     {
      if(OpenSell(atrPoints,spreadTicks))
        {
         entriesThisBar++;
         sellBreakArmed = false;
         buyBreakArmed  = false;
        }
     }
  }

//+------------------------------------------------------------------+
void OnTradeTransaction(const MqlTradeTransaction &trans,
                        const MqlTradeRequest &request,
                        const MqlTradeResult &result)
  {
   if(InpShowDashboard && trans.type == TRADE_TRANSACTION_DEAL_ADD)
      UpdateDashboard();
  }

//+------------------------------------------------------------------+
double ReadOneBuffer(const int handle,const int shift)
  {
   if(handle == INVALID_HANDLE)
      return 0.0;
   double value[1];
   if(CopyBuffer(handle,0,shift,1,value) != 1)
      return 0.0;
   return value[0];
  }

//+------------------------------------------------------------------+
datetime GetB3Now()
  {
   return (TimeCurrent()-(InpServerOffsetHours*3600));
  }

//+------------------------------------------------------------------+
bool IsTradingHour()
  {
   MqlDateTime dt;
   TimeToStruct(GetB3Now(),dt);
   if(InpB3StartHour == InpB3EndHour)
      return true;
   if(InpB3StartHour < InpB3EndHour)
      return (dt.hour >= InpB3StartHour && dt.hour < InpB3EndHour);
   return (dt.hour >= InpB3StartHour || dt.hour < InpB3EndHour);
  }

//+------------------------------------------------------------------+
double RoundToTick(const double price)
  {
   if(tickSize <= 0.0)
      return NormalizeDouble(price,_Digits);
   return NormalizeDouble(MathRound(price/tickSize)*tickSize,_Digits);
  }

//+------------------------------------------------------------------+
bool IsVolumeValid(const double volume)
  {
   double minVol = SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_MIN);
   double maxVol = SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_MAX);
   double step   = SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_STEP);
   if(step <= 0.0 || volume < minVol-1e-8 || volume > maxVol+1e-8)
      return false;
   double steps = (volume-minVol)/step;
   return (MathAbs(steps-MathRound(steps)) < 1e-7);
  }

//+------------------------------------------------------------------+
bool TradeRequestAccepted()
  {
   uint rc = trade.ResultRetcode();
   return (rc == TRADE_RETCODE_DONE || rc == TRADE_RETCODE_DONE_PARTIAL ||
           rc == TRADE_RETCODE_PLACED);
  }

//+------------------------------------------------------------------+
bool InitialStopsAreValid(const bool isBuy,const double bid,const double ask,
                           const double sl,const double tp)
  {
   long stopsLevel = SymbolInfoInteger(_Symbol,SYMBOL_TRADE_STOPS_LEVEL);
   double minDist = stopsLevel*pointSize;
   // As posições compradas são encerradas pelo Bid; vendidas, pelo Ask.
   if(isBuy)
     {
      if(sl > 0.0 && bid-sl < minDist-1e-8)
         return false;
      if(tp > 0.0 && tp-bid < minDist-1e-8)
         return false;
     }
   else
     {
      if(sl > 0.0 && sl-ask < minDist-1e-8)
         return false;
      if(tp > 0.0 && ask-tp < minDist-1e-8)
         return false;
     }
   return true;
  }

//+------------------------------------------------------------------+
bool OpenBuy(const double atrPoints,const double spreadTicks)
  {
   double ask = SymbolInfoDouble(_Symbol,SYMBOL_ASK);
   double bid = SymbolInfoDouble(_Symbol,SYMBOL_BID);
   if(ask <= 0.0 || bid <= 0.0)
      return false;

   double sl = 0.0, tp = 0.0;
   if(InpUseStopLoss && InpStopLossPoints > 0)
      sl = RoundToTick(ask-InpStopLossPoints*pointSize);
   if(InpTakeProfitPoints > 0)
      tp = RoundToTick(ask+InpTakeProfitPoints*pointSize);

   if(!InitialStopsAreValid(true,bid,ask,sl,tp))
     {
      PrintFormat("[BUY BLOQUEADO] SL/TP menor que a distância mínima do ativo. StopsLevel=%d pontos.",
                  (int)SymbolInfoInteger(_Symbol,SYMBOL_TRADE_STOPS_LEVEL));
      return false;
     }

   bool sent = trade.Buy(InpLotSize,_Symbol,0.0,sl,tp,"MicroTrend v2 BUY");
   if(!sent || !TradeRequestAccepted())
     {
      PrintFormat("[ERRO BUY] ret=%u (%s) ask=%.2f SL=%.2f TP=%.2f",
                  trade.ResultRetcode(),trade.ResultRetcodeDescription(),ask,sl,tp);
      return false;
     }

   PrintFormat("[BUY EXECUTADO] preço=%.2f lote=%.2f ATR=%.1f pts spread=%.2f ticks SL=%.2f TP=%.2f",
               trade.ResultPrice(),InpLotSize,atrPoints,spreadTicks,sl,tp);
   return true;
  }

//+------------------------------------------------------------------+
bool OpenSell(const double atrPoints,const double spreadTicks)
  {
   double bid = SymbolInfoDouble(_Symbol,SYMBOL_BID);
   double ask = SymbolInfoDouble(_Symbol,SYMBOL_ASK);
   if(bid <= 0.0 || ask <= 0.0)
      return false;

   double sl = 0.0, tp = 0.0;
   if(InpUseStopLoss && InpStopLossPoints > 0)
      sl = RoundToTick(bid+InpStopLossPoints*pointSize);
   if(InpTakeProfitPoints > 0)
      tp = RoundToTick(bid-InpTakeProfitPoints*pointSize);

   if(!InitialStopsAreValid(false,bid,ask,sl,tp))
     {
      PrintFormat("[SELL BLOQUEADO] SL/TP menor que a distância mínima do ativo. StopsLevel=%d pontos.",
                  (int)SymbolInfoInteger(_Symbol,SYMBOL_TRADE_STOPS_LEVEL));
      return false;
     }

   bool sent = trade.Sell(InpLotSize,_Symbol,0.0,sl,tp,"MicroTrend v2 SELL");
   if(!sent || !TradeRequestAccepted())
     {
      PrintFormat("[ERRO SELL] ret=%u (%s) bid=%.2f SL=%.2f TP=%.2f",
                  trade.ResultRetcode(),trade.ResultRetcodeDescription(),bid,sl,tp);
      return false;
     }

   PrintFormat("[SELL EXECUTADO] preço=%.2f lote=%.2f ATR=%.1f pts spread=%.2f ticks SL=%.2f TP=%.2f",
               trade.ResultPrice(),InpLotSize,atrPoints,spreadTicks,sl,tp);
   return true;
  }

//+------------------------------------------------------------------+
bool HasOurPosition()
  {
   for(int i=PositionsTotal()-1;i>=0;i--)
     {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0 || !PositionSelectByTicket(ticket))
         continue;
      if(PositionGetString(POSITION_SYMBOL) == _Symbol &&
         (ulong)PositionGetInteger(POSITION_MAGIC) == InpMagicNumber)
         return true;
     }
   return false;
  }

//+------------------------------------------------------------------+
bool HasForeignNettingPosition()
  {
   long marginMode = AccountInfoInteger(ACCOUNT_MARGIN_MODE);
   if(marginMode == ACCOUNT_MARGIN_MODE_RETAIL_HEDGING)
      return false;

   if(!PositionSelect(_Symbol))
      return false;
   return ((ulong)PositionGetInteger(POSITION_MAGIC) != InpMagicNumber);
  }

//+------------------------------------------------------------------+
void ManageOurPositions(const double bid,const double ask,const double atrValue)
  {
   for(int i=PositionsTotal()-1;i>=0;i--)
     {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0 || !PositionSelectByTicket(ticket))
         continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol ||
         (ulong)PositionGetInteger(POSITION_MAGIC) != InpMagicNumber)
         continue;
      ManagePosition(ticket,bid,ask,atrValue);
     }
  }

//+------------------------------------------------------------------+
void ManagePosition(const ulong ticket,const double bid,const double ask,
                    const double atrValue)
  {
   if(!PositionSelectByTicket(ticket))
      return;

   double openPrice = PositionGetDouble(POSITION_PRICE_OPEN);
   double currentSL = PositionGetDouble(POSITION_SL);
   double currentTP = PositionGetDouble(POSITION_TP);
   long type        = PositionGetInteger(POSITION_TYPE);

   double profitPoints = 0.0;
   if(type == POSITION_TYPE_BUY)
      profitPoints = (bid-openPrice)/pointSize;
   else if(type == POSITION_TYPE_SELL)
      profitPoints = (openPrice-ask)/pointSize;
   else
      return;

   double desiredSL = currentSL;
   bool hasDesiredSL = false;

   // Break-even integral: funciona também com 1 contrato, sem parcial de 0,5.
   if(InpUseBreakEven && profitPoints >= InpBreakEvenTriggerPoints)
     {
      if(type == POSITION_TYPE_BUY)
        {
         desiredSL = RoundToTick(openPrice+InpBreakEvenOffsetPoints*pointSize);
         hasDesiredSL = true;
        }
      else
        {
         desiredSL = RoundToTick(openPrice-InpBreakEvenOffsetPoints*pointSize);
         hasDesiredSL = true;
        }
     }

   // Trailing ATR acompanha expansão e só aperta o stop; nunca o afrouxa.
   if(InpTrailAfterBreakEven && profitPoints >= InpTrailStartPoints && atrValue > 0.0)
     {
      double trailDistance = MathMax(atrValue*InpTrailATRFactor,
                                     InpMinTrailPoints*pointSize);
      if(type == POSITION_TYPE_BUY)
        {
         double trailSL = RoundToTick(bid-trailDistance);
         if(trailSL > openPrice && (!hasDesiredSL || trailSL > desiredSL))
           {
            desiredSL = trailSL;
            hasDesiredSL = true;
           }
        }
      else
        {
         double trailSL = RoundToTick(ask+trailDistance);
         if(trailSL < openPrice && (!hasDesiredSL || trailSL < desiredSL))
           {
            desiredSL = trailSL;
            hasDesiredSL = true;
           }
        }
     }

   if(!hasDesiredSL || desiredSL <= 0.0)
      return;

   bool improves = false;
   if(type == POSITION_TYPE_BUY)
      improves = (currentSL == 0.0 || desiredSL > currentSL+tickSize*0.5);
   else
      improves = (currentSL == 0.0 || desiredSL < currentSL-tickSize*0.5);

   if(!improves)
      return;

   long stopsLevel  = SymbolInfoInteger(_Symbol,SYMBOL_TRADE_STOPS_LEVEL);
   long freezeLevel = SymbolInfoInteger(_Symbol,SYMBOL_TRADE_FREEZE_LEVEL);
   double minDist = MathMax(stopsLevel,freezeLevel)*pointSize;

   // Evita pedidos de modificação que o servidor recusaria por distância/freeze.
   if(type == POSITION_TYPE_BUY && bid-desiredSL < minDist-1e-8)
      return;
   if(type == POSITION_TYPE_SELL && desiredSL-ask < minDist-1e-8)
      return;

   if(!trade.PositionModify(ticket,desiredSL,currentTP) || !TradeRequestAccepted())
     {
      PrintFormat("[ERRO MODIFY] ticket=%I64u ret=%u (%s) novoSL=%.2f",
                  ticket,trade.ResultRetcode(),trade.ResultRetcodeDescription(),desiredSL);
      return;
     }

   PrintFormat("[STOP AJUSTADO] ticket=%I64u lucro=%.1f pts SL=%.2f",
               ticket,profitPoints,desiredSL);
  }

//+------------------------------------------------------------------+
void CloseOurPositions()
  {
   for(int i=PositionsTotal()-1;i>=0;i--)
     {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0 || !PositionSelectByTicket(ticket))
         continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol ||
         (ulong)PositionGetInteger(POSITION_MAGIC) != InpMagicNumber)
         continue;

      if(!trade.PositionClose(ticket) || !TradeRequestAccepted())
        {
         if(TimeCurrent()-lastCloseLog >= 5)
           {
            PrintFormat("[ERRO FECHAMENTO SESSÃO] ticket=%I64u ret=%u (%s)",
                        ticket,trade.ResultRetcode(),trade.ResultRetcodeDescription());
            lastCloseLog = TimeCurrent();
           }
        }
      else
         PrintFormat("[FECHAMENTO SESSÃO] ticket=%I64u",ticket);
     }
  }

//+------------------------------------------------------------------+
datetime GetB3DayStartServer()
  {
   datetime b3Now = GetB3Now();
   MqlDateTime dt;
   TimeToStruct(b3Now,dt);
   dt.hour = 0;
   dt.min  = 0;
   dt.sec  = 0;
   datetime b3Midnight = StructToTime(dt);
   return (b3Midnight+InpServerOffsetHours*3600);
  }

//+------------------------------------------------------------------+
DailyStats GetDailyStats()
  {
   DailyStats s;
   s.profit = 0.0;
   s.wins   = 0;
   s.losses = 0;
   s.total  = 0;

   datetime dayStart = GetB3DayStartServer();
   if(dayStart <= 0 || !HistorySelect(dayStart,TimeCurrent()+60))
      return s;

   int deals = HistoryDealsTotal();
   for(int i=0;i<deals;i++)
     {
      ulong ticket = HistoryDealGetTicket(i);
      if(ticket == 0)
         continue;
      if(HistoryDealGetString(ticket,DEAL_SYMBOL) != _Symbol)
         continue;
      if((ulong)HistoryDealGetInteger(ticket,DEAL_MAGIC) != InpMagicNumber)
         continue;

      // Soma custos de entrada e resultado de saída ocorridos hoje.
      double net = HistoryDealGetDouble(ticket,DEAL_PROFIT)
                 + HistoryDealGetDouble(ticket,DEAL_SWAP)
                 + HistoryDealGetDouble(ticket,DEAL_COMMISSION)
                 + HistoryDealGetDouble(ticket,DEAL_FEE);
      s.profit += net;

      long entry = HistoryDealGetInteger(ticket,DEAL_ENTRY);
      if(entry != DEAL_ENTRY_OUT && entry != DEAL_ENTRY_INOUT && entry != DEAL_ENTRY_OUT_BY)
         continue;

      // Sem parcial nesta versão: cada saída corresponde a uma operação encerrada.
      if(net > 0.0001)
         s.wins++;
      else if(net < -0.0001)
         s.losses++;
      s.total++;
     }
   return s;
  }

//+------------------------------------------------------------------+
void CreateDashboard()
  {
   ObjectCreate(0,OBJ_BG,OBJ_RECTANGLE_LABEL,0,0,0);
   ObjectSetInteger(0,OBJ_BG,OBJPROP_CORNER,CORNER_LEFT_UPPER);
   ObjectSetInteger(0,OBJ_BG,OBJPROP_XDISTANCE,InpPanelX);
   ObjectSetInteger(0,OBJ_BG,OBJPROP_YDISTANCE,InpPanelY);
   ObjectSetInteger(0,OBJ_BG,OBJPROP_XSIZE,PANEL_W);
   ObjectSetInteger(0,OBJ_BG,OBJPROP_YSIZE,PANEL_H);
   ObjectSetInteger(0,OBJ_BG,OBJPROP_BGCOLOR,InpPanelBg);
   ObjectSetInteger(0,OBJ_BG,OBJPROP_BORDER_TYPE,BORDER_FLAT);
   ObjectSetInteger(0,OBJ_BG,OBJPROP_COLOR,InpPanelBorder);
   ObjectSetInteger(0,OBJ_BG,OBJPROP_WIDTH,1);
   ObjectSetInteger(0,OBJ_BG,OBJPROP_BACK,false);
   ObjectSetInteger(0,OBJ_BG,OBJPROP_SELECTABLE,false);
   ObjectSetInteger(0,OBJ_BG,OBJPROP_HIDDEN,true);
   ObjectSetInteger(0,OBJ_BG,OBJPROP_ZORDER,0);

   MakeLabel(OBJ_TITLE,"MicroTrend WIN - v2.00",InpPanelX+14,InpPanelY+8,InpPanelFg,10,false);
   MakeLabel(OBJ_L_PROF,"Lucro líquido do dia:",InpPanelX+14,InpPanelY+38,InpPanelLabelColor,9,false);
   MakeLabel(OBJ_V_PROF,"R$ 0,00",InpPanelX+PANEL_W-14,InpPanelY+38,InpPanelFg,9,true);
   MakeLabel(OBJ_L_WL,"Wins / Losses:",InpPanelX+14,InpPanelY+62,InpPanelLabelColor,9,false);
   MakeLabel(OBJ_V_WL,"0 / 0",InpPanelX+PANEL_W-14,InpPanelY+62,InpPanelFg,9,true);
   MakeLabel(OBJ_L_WR,"Assertividade:",InpPanelX+14,InpPanelY+86,InpPanelLabelColor,9,false);
   MakeLabel(OBJ_V_WR,"0,0%",InpPanelX+PANEL_W-14,InpPanelY+86,InpPanelFg,9,true);
   MakeLabel(OBJ_L_TRD,"Saídas hoje:",InpPanelX+14,InpPanelY+110,InpPanelLabelColor,9,false);
   MakeLabel(OBJ_V_TRD,"0",InpPanelX+PANEL_W-14,InpPanelY+110,InpPanelFg,9,true);
   MakeLabel(OBJ_L_NOTE,"Rompimento + momentum | gestão por tick",InpPanelX+14,InpPanelY+146,C'130,130,150',7,false);
   ChartRedraw();
  }

//+------------------------------------------------------------------+
void MakeLabel(const string name,const string text,const int x,const int y,
               const color clr,const int size,const bool rightAnchor)
  {
   if(ObjectFind(0,name) < 0)
      ObjectCreate(0,name,OBJ_LABEL,0,0,0);
   ObjectSetInteger(0,name,OBJPROP_CORNER,CORNER_LEFT_UPPER);
   ObjectSetInteger(0,name,OBJPROP_XDISTANCE,x);
   ObjectSetInteger(0,name,OBJPROP_YDISTANCE,y);
   ObjectSetInteger(0,name,OBJPROP_ANCHOR,rightAnchor?ANCHOR_RIGHT_UPPER:ANCHOR_LEFT_UPPER);
   ObjectSetString(0,name,OBJPROP_TEXT,text);
   ObjectSetInteger(0,name,OBJPROP_COLOR,clr);
   ObjectSetInteger(0,name,OBJPROP_FONTSIZE,size);
   ObjectSetString(0,name,OBJPROP_FONT,"Consolas");
   ObjectSetInteger(0,name,OBJPROP_SELECTABLE,false);
   ObjectSetInteger(0,name,OBJPROP_HIDDEN,true);
   ObjectSetInteger(0,name,OBJPROP_BACK,false);
   ObjectSetInteger(0,name,OBJPROP_ZORDER,10);
  }

//+------------------------------------------------------------------+
void DestroyDashboard()
  {
   string names[] = {OBJ_BG,OBJ_TITLE,OBJ_L_PROF,OBJ_V_PROF,OBJ_L_WL,OBJ_V_WL,
                     OBJ_L_WR,OBJ_V_WR,OBJ_L_TRD,OBJ_V_TRD,OBJ_L_NOTE};
   for(int i=0;i<ArraySize(names);i++)
      if(ObjectFind(0,names[i]) >= 0)
         ObjectDelete(0,names[i]);
   ChartRedraw();
  }

//+------------------------------------------------------------------+
void UpdateDashboard()
  {
   if(ObjectFind(0,OBJ_BG) < 0)
      return;

   DailyStats s = GetDailyStats();
   string profitStr = StringFormat("%.2f",s.profit);
   StringReplace(profitStr,".",",");
   profitStr = "R$ "+profitStr;

   string wlStr = StringFormat("%d / %d",s.wins,s.losses);
   int decided = s.wins+s.losses;
   double wr = (decided>0 ? s.wins*100.0/decided : 0.0);
   string wrStr = StringFormat("%.1f%%",wr);
   StringReplace(wrStr,".",",");

   ObjectSetString(0,OBJ_V_PROF,OBJPROP_TEXT,profitStr);
   ObjectSetInteger(0,OBJ_V_PROF,OBJPROP_COLOR,s.profit>=0?InpPanelPositive:InpPanelNegative);
   ObjectSetString(0,OBJ_V_WL,OBJPROP_TEXT,wlStr);
   ObjectSetInteger(0,OBJ_V_WL,OBJPROP_COLOR,InpPanelFg);
   ObjectSetString(0,OBJ_V_WR,OBJPROP_TEXT,wrStr);
   ObjectSetInteger(0,OBJ_V_WR,OBJPROP_COLOR,wr>=50.0?InpPanelPositive:InpPanelNegative);
   ObjectSetString(0,OBJ_V_TRD,OBJPROP_TEXT,IntegerToString(s.total));
   ObjectSetInteger(0,OBJ_V_TRD,OBJPROP_COLOR,InpPanelFg);
   ChartRedraw();
  }
//+------------------------------------------------------------------+
