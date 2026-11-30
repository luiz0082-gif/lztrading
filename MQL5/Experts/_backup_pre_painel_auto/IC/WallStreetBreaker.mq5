//+------------------------------------------------------------------+
//|                                       WallStreetBreaker_USD.mq5  |
//|   v3.0: Dash futurista otimizado, Real-time breakout, ADX opcional|
//|         Separação Trail/TP, Metas financeiras opcionais completas|
//+------------------------------------------------------------------+
#property copyright "WSB v3.0"
#property version   "3.00"

#include <Trade\Trade.mqh>
#include <Trade\PositionInfo.mqh>

CTrade        trade;
CPositionInfo posInfo;

//==================== INPUTS ====================
input group "=== METAS DIÁRIAS (0 = Desativado) ==="
input double InpDailyTargetUsd    = 0.0;    // Meta de Lucro Diário ($)
input double InpDailyLossUsd      = 0.0;    // Limite de Perda Diária ($)
input int    InpMaxTradesPerDay   = 10;     // Máximo de Trades por Dia

input group "=== ALVOS POR OPERAÇÃO (0 = Desativado) ==="
input double InpFixedLot          = 0.01;   // Lote Fixo
input double InpTakeProfitUsd     = 5.0;    // Take Profit ($)
input double InpStopLossUsd       = 0.0;    // Stop Loss ($) - Opcional

input group "=== TRAILING STOP ($) ==="
input bool   InpUseTrailing       = false;  // Usar Trailing Stop?
input double InpTrailActivateUsd  = 5.0;    // Ativar Trailing no Lucro ($)
input double InpTrailDistanceUsd  = 3.0;    // Distância do Trailing ($)

input group "=== ENTRADA (Real-Time Breakout) ==="
input int    InpAtrPeriod         = 14;     // Período ATR
input double InpBreakoutMult      = 1.15;   // Multiplicador Volatilidade
input int    InpRangeBars         = 12;     // Barras para Canal Lateral
input bool   InpUseAdx            = false;  // Usar Filtro ADX?
input int    InpMinAdx            = 18;     // Nível Mínimo ADX

input group "=== PIRAMIDAÇÃO ==="
input bool   InpUsePyramiding     = true;   // Usar Piramidação?
input int    InpMaxPyramidAdds    = 3;      // Adições Máximas
input double InpPyramidStepAtr    = 1.5;    // Distância ATR
input double InpPyramidLotFactor  = 0.6;    // Fator Multiplicador do Lote

input group "=== PAINEL E EXTRAS ==="
input bool   InpShowPanel         = true;   // Mostrar Painel Futurista
input int    InpMagicNumber       = 20250101;
input string InpComment           = "WSB3";

//==================== GLOBAIS ====================
int      hAtr, hAdx;
double   gAtrBuffer[], gAdxBuffer[];
datetime gLastBarTime = 0;
double   gDayStartEquity = 0;
int      gDayTrades = 0;
int      gCurrentDay = -1;

// --- Stats de Painel ---
double   gNetDay=0, gNetMonth=0, gNetYear=0;
int      gWins=0, gLosses=0;
int      gTotalHistoryDeals = -1;
string   gBotStatus = "INICIALIZANDO";
string   gTrendStatus = "NEUTRA";

//+------------------------------------------------------------------+
int OnInit()
{
   trade.SetExpertMagicNumber(InpMagicNumber);
   trade.SetDeviationInPoints(30);
   trade.SetTypeFillingBySymbol(_Symbol);

   hAtr = iATR(_Symbol, PERIOD_M15, InpAtrPeriod);
   hAdx = iADX(_Symbol, PERIOD_M15, 14);
   if(hAtr == INVALID_HANDLE || hAdx == INVALID_HANDLE) return INIT_FAILED;

   ArraySetAsSeries(gAtrBuffer, true);
   ArraySetAsSeries(gAdxBuffer, true);

   ResetDailyStats();
   
   if(InpShowPanel)
   {
      EventSetTimer(1); // Timer de 1 segundo para atualizar o painel (não pesa no OnTick)
      CreatePanel();
   }
   
   return INIT_SUCCEEDED;
}

void OnDeinit(const int reason)
{
   IndicatorRelease(hAtr);
   IndicatorRelease(hAdx);
   EventKillTimer();
   ObjectsDeleteAll(0, "WSB_HUD_");
}

void OnTimer()
{
   if(InpShowPanel) UpdatePanel();
}

//+------------------------------------------------------------------+
//| LÓGICA DE NEGOCIAÇÃO                                             |
//+------------------------------------------------------------------+
void ResetDailyStats()
{
   gDayStartEquity = AccountInfoDouble(ACCOUNT_EQUITY);
   gDayTrades = 0;
   gCurrentDay = (int)(TimeCurrent() / 86400);
}

bool CircuitBreakerOK()
{
   int today = (int)(TimeCurrent() / 86400);
   if(today != gCurrentDay) ResetDailyStats();
   
   double pnl = AccountInfoDouble(ACCOUNT_EQUITY) - gDayStartEquity;
   
   if(InpDailyLossUsd > 0 && pnl <= -InpDailyLossUsd) { gBotStatus = "CIRCUIT BREAKER: LOSS"; return false; }
   if(InpDailyTargetUsd > 0 && pnl >= InpDailyTargetUsd) { gBotStatus = "META BÁSICA DIÁRIA ATINGIDA"; return false; }
   if(gDayTrades >= InpMaxTradesPerDay) { gBotStatus = "LIMITE TRADES ATINGIDO"; return false; }
   
   return true;
}

int CountMyPositions(int &dirOut)
{
   int count = 0; dirOut = 0;
   for(int i = PositionsTotal()-1; i>=0; i--)
   {
      if(!posInfo.SelectByIndex(i)) continue;
      if(posInfo.Symbol() != _Symbol || posInfo.Magic() != InpMagicNumber) continue;
      count++;
      dirOut = (posInfo.PositionType()==POSITION_TYPE_BUY) ? 1 : -1;
   }
   return count;
}

void TryPyramid(double atr)
{
   if(!InpUsePyramiding) return;
   if(!CircuitBreakerOK()) return;

   int dir = 0;
   int n = CountMyPositions(dir);
   if(n == 0 || n > InpMaxPyramidAdds) return;

   ulong lastTicket = 0;
   datetime newest = 0;
   double lastPrice = 0, firstVol = 0;

   // Encontra a última ordem aberta para base de distância
   for(int i = PositionsTotal()-1; i>=0; i--)
   {
      if(!posInfo.SelectByIndex(i)) continue;
      if(posInfo.Symbol() != _Symbol || posInfo.Magic() != InpMagicNumber) continue;
      
      if(firstVol == 0) firstVol = posInfo.Volume(); // Referência para lote
      
      if(posInfo.Time() > newest)
      {
         newest = posInfo.Time();
         lastTicket = posInfo.Ticket();
         lastPrice = posInfo.PriceOpen();
      }
   }
   if(lastTicket == 0) return;

   double currentPrice = (dir==1) ? SymbolInfoDouble(_Symbol, SYMBOL_ASK) : SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double move = (dir==1) ? (currentPrice - lastPrice) : (lastPrice - currentPrice);
   
   double nextStep = atr * InpPyramidStepAtr; // Baseado na ÚLTIMA ordem

   if(move >= nextStep)
   {
      double newLot = firstVol * MathPow(InpPyramidLotFactor, n); // n já representa as adições
      if(newLot < SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN)) newLot = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
      
      if(dir==1) trade.Buy(newLot, _Symbol, 0, 0, 0, InpComment+"_pyr");
      else       trade.Sell(newLot, _Symbol, 0, 0, 0, InpComment+"_pyr");
      gBotStatus = "PIRAMIDANDO...";
   }
}

void ManagePositions()
{
   int dir=0;
   if(CountMyPositions(dir) == 0) return;

   for(int i = PositionsTotal()-1; i>=0; i--)
   {
      if(!posInfo.SelectByIndex(i)) continue;
      if(posInfo.Symbol() != _Symbol || posInfo.Magic() != InpMagicNumber) continue;

      ulong ticket = posInfo.Ticket();
      double profit = posInfo.Profit();

      // Take Profit Global
      if(InpTakeProfitUsd > 0 && profit >= InpTakeProfitUsd)
      {
         trade.PositionClose(ticket);
         continue;
      }
      
      // Stop Loss Opcional ($)
      if(InpStopLossUsd > 0 && profit <= -InpStopLossUsd)
      {
         trade.PositionClose(ticket);
         continue;
      }

      // Lógica de Trailing Stop Opcional
      if(InpUseTrailing)
      {
         string gvMax = "WSB3_MAX_" + IntegerToString((long)ticket);
         double maxPnl = profit;
         
         if(GlobalVariableCheck(gvMax)) 
         {
            maxPnl = GlobalVariableGet(gvMax);
            if(profit > maxPnl) { maxPnl = profit; GlobalVariableSet(gvMax, maxPnl); }
         } 
         else if (profit >= InpTrailActivateUsd) 
         {
            GlobalVariableSet(gvMax, profit);
         }

         if(GlobalVariableCheck(gvMax))
         {
            double trailTarget = maxPnl - InpTrailDistanceUsd;
            double floorTarget = InpTrailActivateUsd - InpTrailDistanceUsd;
            if(floorTarget < 0) floorTarget = 0;
            if(trailTarget < floorTarget) trailTarget = floorTarget;

            if(profit <= trailTarget)
            {
               trade.PositionClose(ticket);
               GlobalVariableDel(gvMax);
            }
         }
      }
   }
}

int GetSignal(double atr, double atrPrev, double adx)
{
   double hi = -DBL_MAX, lo = DBL_MAX;
   for(int i = 1; i <= InpRangeBars; i++)
   {
      double h = iHigh(_Symbol, PERIOD_M15, i);
      double l = iLow (_Symbol, PERIOD_M15, i);
      if(h > hi) hi = h;
      if(l < lo) lo = l;
   }

   // Tendência de Painel baseada em canais recentes
   double cp = iClose(_Symbol, PERIOD_M15, 0);
   if(cp > hi) gTrendStatus = "ALTA FORTE";
   else if(cp < lo) gTrendStatus = "BAIXA FORTE";
   else gTrendStatus = "LATERALIZADO";

   if(InpUseAdx && adx < InpMinAdx) return 0;
   if(atr < atrPrev * InpBreakoutMult) return 0;

   // Avaliação Real-Time Breakout
   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);

   if(ask > hi) return 1;
   if(bid < lo) return -1;

   return 0;
}

void OnTick()
{
   if(CopyBuffer(hAtr, 0, 0, 3, gAtrBuffer) < 3) return;
   if(InpUseAdx && CopyBuffer(hAdx, 0, 0, 3, gAdxBuffer) < 3) return;

   double atr = gAtrBuffer[0];     // Pega tempo real
   double atrPrev = gAtrBuffer[1]; // Anterior
   double adx = InpUseAdx ? gAdxBuffer[0] : 100;

   ManagePositions();
   TryPyramid(atr);

   int dir = 0;
   int nPos = CountMyPositions(dir);

   if(nPos > 0)
   {
      gBotStatus = (dir==1) ? "COMPRADO - GERENCIANDO" : "VENDIDO - GERENCIANDO";
      return; // Se posicionado, EA não procura novos sinais raiz, apenas piramida
   }

   if(!CircuitBreakerOK()) return;

   gBotStatus = "AGUARDANDO ROMPIMENTO";

   int sig = GetSignal(atr, atrPrev, adx);
   if(sig != 0)
   {
      double lot = InpFixedLot;
      if(lot < SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN)) lot = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
      
      if(sig == 1) trade.Buy(lot, _Symbol, 0, 0, 0, InpComment);
      else         trade.Sell(lot, _Symbol, 0, 0, 0, InpComment);
      
      if(trade.ResultRetcode() == TRADE_RETCODE_DONE) gDayTrades++;
   }
}

//+------------------------------------------------------------------+
//| SISTEMA DE PAINEL FUTURISTA (HUD)                                |
//+------------------------------------------------------------------+
void CalculateHistoryStats()
{
   HistorySelect(0, TimeCurrent());
   int total = HistoryDealsTotal();
   if(total == gTotalHistoryDeals) return; // Evita recalcular atoa se não houver novos deals
   
   gTotalHistoryDeals = total;
   gNetDay = 0; gNetMonth = 0; gNetYear = 0;
   gWins = 0; gLosses = 0;

   MqlDateTime dtCurrent, dtDeal;
   TimeToStruct(TimeCurrent(), dtCurrent);

   for(int i=0; i<total; i++)
   {
      ulong ticket = HistoryDealGetTicket(i);
      if(HistoryDealGetInteger(ticket, DEAL_MAGIC) != InpMagicNumber) continue;
      if(HistoryDealGetString(ticket, DEAL_SYMBOL) != _Symbol) continue;
      if(HistoryDealGetInteger(ticket, DEAL_ENTRY) != DEAL_ENTRY_OUT) continue;

      double pnl = HistoryDealGetDouble(ticket, DEAL_PROFIT);
      if(pnl > 0) gWins++; else if(pnl < 0) gLosses++;

      datetime time = (datetime)HistoryDealGetInteger(ticket, DEAL_TIME);
      TimeToStruct(time, dtDeal);

      if(dtDeal.year == dtCurrent.year)
      {
         gNetYear += pnl;
         if(dtDeal.mon == dtCurrent.mon) gNetMonth += pnl;
         if(dtDeal.day == dtCurrent.day && dtDeal.mon == dtCurrent.mon) gNetDay += pnl;
      }
   }
}

void DrawLabel(string name, string text, int x, int y, int size, color col, string font="Trebuchet MS")
{
   ObjectCreate(0, name, OBJ_LABEL, 0, 0, 0);
   ObjectSetInteger(0, name, OBJPROP_XDISTANCE, x);
   ObjectSetInteger(0, name, OBJPROP_YDISTANCE, y);
   ObjectSetInteger(0, name, OBJPROP_CORNER, CORNER_LEFT_UPPER);
   ObjectSetString(0, name, OBJPROP_TEXT, text);
   ObjectSetString(0, name, OBJPROP_FONT, font);
   ObjectSetInteger(0, name, OBJPROP_FONTSIZE, size);
   ObjectSetInteger(0, name, OBJPROP_COLOR, col);
   ObjectSetInteger(0, name, OBJPROP_BACK, false);
}

void CreatePanel()
{
   string prefix = "WSB_HUD_";
   
   // Fundo Principal - Estilo High-Tech Dark
   ObjectCreate(0, prefix+"BG", OBJ_RECTANGLE_LABEL, 0, 0, 0);
   ObjectSetInteger(0, prefix+"BG", OBJPROP_XDISTANCE, 20);
   ObjectSetInteger(0, prefix+"BG", OBJPROP_YDISTANCE, 20);
   ObjectSetInteger(0, prefix+"BG", OBJPROP_XSIZE, 300);
   ObjectSetInteger(0, prefix+"BG", OBJPROP_YSIZE, 240);
   ObjectSetInteger(0, prefix+"BG", OBJPROP_BGCOLOR, clrBlack);
   ObjectSetInteger(0, prefix+"BG", OBJPROP_COLOR, clrAqua); // Borda Neon
   ObjectSetInteger(0, prefix+"BG", OBJPROP_BORDER_TYPE, BORDER_FLAT);
   ObjectSetInteger(0, prefix+"BG", OBJPROP_CORNER, CORNER_LEFT_UPPER);
   
   // Headers
   DrawLabel(prefix+"TITLE", "WALL STREET BREAKER V3", 30, 30, 11, clrAqua, "Arial Black");
   DrawLabel(prefix+"L_STAT", "STATUS:", 30, 60, 9, clrGray);
   DrawLabel(prefix+"L_TRND", "TENDÊNCIA:", 30, 80, 9, clrGray);
   DrawLabel(prefix+"L_DAY",  "LUCRO DIÁRIO:", 30, 110, 9, clrGray);
   DrawLabel(prefix+"L_MON",  "LUCRO MENSAL:", 30, 130, 9, clrGray);
   DrawLabel(prefix+"L_YEA",  "LUCRO ANUAL:", 30, 150, 9, clrGray);
   DrawLabel(prefix+"L_WR",   "ASSERTIVIDADE:", 30, 180, 9, clrGray);
   DrawLabel(prefix+"L_TAR",  "META DIA:", 30, 210, 9, clrGray);

   // Valores Dinâmicos (Criados Vazios, atualizados no Timer)
   DrawLabel(prefix+"V_STAT", "", 130, 60, 9, clrWhite);
   DrawLabel(prefix+"V_TRND", "", 130, 80, 9, clrWhite);
   DrawLabel(prefix+"V_DAY",  "", 130, 110, 9, clrWhite);
   DrawLabel(prefix+"V_MON",  "", 130, 130, 9, clrWhite);
   DrawLabel(prefix+"V_YEA",  "", 130, 150, 9, clrWhite);
   DrawLabel(prefix+"V_WR",   "", 130, 180, 9, clrWhite);
   DrawLabel(prefix+"V_TAR",  "", 130, 210, 9, clrYellow);
}

void UpdatePanel()
{
   CalculateHistoryStats();
   string prefix = "WSB_HUD_";

   // Status e Tendência
   ObjectSetString(0, prefix+"V_STAT", OBJPROP_TEXT, gBotStatus);
   ObjectSetInteger(0, prefix+"V_STAT", OBJPROP_COLOR, (StringFind(gBotStatus, "GERENCIANDO") >= 0 || StringFind(gBotStatus, "PIRAMIDANDO") >= 0) ? clrLimeGreen : clrWhite);
   
   ObjectSetString(0, prefix+"V_TRND", OBJPROP_TEXT, gTrendStatus);
   color trColor = clrWhite;
   if(gTrendStatus == "ALTA FORTE") trColor = clrLime;
   if(gTrendStatus == "BAIXA FORTE") trColor = clrRed;
   ObjectSetInteger(0, prefix+"V_TRND", OBJPROP_COLOR, trColor);

   // Financeiro
   ObjectSetString(0, prefix+"V_DAY", OBJPROP_TEXT, "$ " + DoubleToString(gNetDay, 2));
   ObjectSetInteger(0, prefix+"V_DAY", OBJPROP_COLOR, (gNetDay >= 0) ? clrLime : clrTomato);

   ObjectSetString(0, prefix+"V_MON", OBJPROP_TEXT, "$ " + DoubleToString(gNetMonth, 2));
   ObjectSetInteger(0, prefix+"V_MON", OBJPROP_COLOR, (gNetMonth >= 0) ? clrLime : clrTomato);

   ObjectSetString(0, prefix+"V_YEA", OBJPROP_TEXT, "$ " + DoubleToString(gNetYear, 2));
   ObjectSetInteger(0, prefix+"V_YEA", OBJPROP_COLOR, (gNetYear >= 0) ? clrLime : clrTomato);

   // Winrate
   double wr = 0;
   if((gWins + gLosses) > 0) wr = ((double)gWins / (gWins + gLosses)) * 100.0;
   ObjectSetString(0, prefix+"V_WR", OBJPROP_TEXT, DoubleToString(wr, 1) + "% ("+IntegerToString(gWins)+"W / "+IntegerToString(gLosses)+"L)");

   // Meta
   string targetStr = (InpDailyTargetUsd > 0) ? "$ " + DoubleToString(InpDailyTargetUsd, 2) : "LIVRE";
   ObjectSetString(0, prefix+"V_TAR", OBJPROP_TEXT, targetStr);
   
   ChartRedraw();
}
//+------------------------------------------------------------------+