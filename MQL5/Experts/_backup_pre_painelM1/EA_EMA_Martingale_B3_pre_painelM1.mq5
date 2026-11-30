//+------------------------------------------------------------------+
//|                                           EA_EMA_Martingale.mq5  |
//|                         Base: Gemini AI | Adaptado para B3 (WIN/WDO) |
//+------------------------------------------------------------------+
#property copyright "Gemini"
#property link      ""
#property version   "2.00" // B3: contratos inteiros, netting/hedging, SL desativado, tick size, janela de entrada

#include <Trade\Trade.mqh>
#include <LZ/LZB3Eod.mqh>
#include <LZ/LZB3Virtual.mqh>
CTrade trade;

//--- Inputs do Usuario
input group "=== 01 CONTRATOS ==="
input int      InpInitialLot        = 1;      // QUANTIDADE DE CONTRATOS da 1a ordem (inteiro: 1, 2, 20...)

input group "=== 02 B3 / IDENTIDADE E JANELA ==="
input string   InpAllowedSymbols    = "WIN,WDO"; // Prefixos permitidos (virgula): WINZ26, WIN$N, WDOX26...
input ulong    InpMagicNumber       = 26110201;
input int      InpDeviationPoints   = 30;     // Desvio maximo (pontos da corretora)
input int      InpEntryFromMinute   = 555;    // Entradas novas a partir de (min do dia, hora do servidor; 555 = 09:15)
input int      InpEntryToMinute     = 1020;   // Entradas novas ate (min do dia; 1020 = 17:00)

input group "=== 03 ESTRATEGIA (EMA) ==="
input int      InpFastEMA           = 6;
input int      InpSlowEMA           = 21;
input int      InpTrendEMA          = 200;
input int      InpMinBarsAwayEMA200 = 5;

input group "=== 04 RECUPERACAO (MARTINGALE, EXPLICITO) ==="
input double   InpMultiplier        = 2.0;    // Contratos da proxima perna = piso(ultima x mult); com 1 contrato use >= 2
input int      InpGridDistance      = 200;    // Distancia da proxima perna (pontos; WIN 1 ponto = R$ 0,20/contrato)
input int      InpMaxMartingale     = 3;      // Pernas de recuperacao extra (3 => 1+2+4+8 = 15 contratos no pior caso)
input int      InpMaxBasketContracts = 15;    // Teto de CONTRATOS no cesto (0 = sem teto)

input group "=== 05 PROFIT / ALVOS ==="
input int      InpTakeProfit        = 200;    // TP 1a ordem (pontos)
input int      InpBasketTP          = 150;    // TP do cesto sobre o preco medio (pontos)

input group "=== 06 TRAILING (trava de lucro da 1a ordem) ==="
input bool     InpUseTrailing       = true;
input int      InpTrailingStop      = 100;    // Distancia do trailing (pontos)

input group "=== 07 STOP LOSS (DESATIVADO POR PADRAO) ==="
input bool     InpUseStopMaxMartingale = false; // Stop final apos a ultima perna. DESLIGADO: sem SL
input int      InpStopMaxMartingale = 200;    // Pontos alem da pior entrada (so com o stop ligado)

input group "=== 08 META DIARIA (R$) ==="
input double   InpDailyProfitTarget = 150.00; // R$ (0 = sem meta)

input group "=== 09 NOTICIAS (calendario MT5 nao cobre B3; desligado) ==="
input bool     InpUseNewsFilter     = false;
input int      InpMinutesBeforeNews = 30;
input int      InpMinutesAfterNews  = 30;
input ENUM_CALENDAR_EVENT_IMPORTANCE InpMinNewsImportance =
   CALENDAR_IMPORTANCE_HIGH;

//--- Variaveis Globais
bool   gNetting   = false;   // conta netting/exchange: uma posicao por simbolo, pernas rastreadas aqui
int    gLegs      = 0;       // pernas do cesto (so netting)
double gLastEntry = 0.0;     // preco da ultima perna (so netting)
double gLastLot   = 0.0;     // contratos da ultima perna (so netting)
string gStateKey  = "";
int handleFast, handleSlow, handleTrend;
double emaFast[], emaSlow[], emaTrend[];

//--- Objetos painel
string PNL_BG       = "TAKEPROFIT_BG";
string PNL_HEADER   = "TAKEPROFIT_HEADER";
string PNL_TITLE    = "TAKEPROFIT_TITLE";
string PNL_SYMBOL   = "TAKEPROFIT_SYMBOL";
string PNL_STATUS   = "TAKEPROFIT_STATUS";
string PNL_PROFIT   = "TAKEPROFIT_PROFIT";
string PNL_WEEK     = "TAKEPROFIT_WEEK";
string PNL_MONTH    = "TAKEPROFIT_MONTH";
string PNL_TARGET   = "TAKEPROFIT_TARGET";
string PNL_POS      = "TAKEPROFIT_POS";
string PNL_NEWS     = "TAKEPROFIT_NEWS";

//+------------------------------------------------------------------+
//| Inicialização                                                    |
//+------------------------------------------------------------------+
int OnInit()
  {
   if(!IsAllowedSymbol())
     {
      Print("EMA_MARTINGALE_B3 | EVENT=INIT_FAILED | Reason=SYMBOL_NOT_ALLOWED | Symbol=",_Symbol," | Allowed=",InpAllowedSymbols);
      return(INIT_FAILED);
     }

   if(InpInitialLot < 1 || InpMultiplier < 1.0 || InpMaxMartingale < 0)
     {
      Print("EMA_MARTINGALE_B3 | EVENT=INIT_FAILED | Reason=INVALID_RECOVERY_INPUTS");
      return(INIT_PARAMETERS_INCORRECT);
     }

   if(SymbolInfoDouble(_Symbol,SYMBOL_TRADE_TICK_SIZE) <= 0.0)
     {
      Print("EMA_MARTINGALE_B3 | EVENT=INIT_FAILED | Reason=INVALID_TICK_SIZE");
      return(INIT_FAILED);
     }

   ENUM_ACCOUNT_MARGIN_MODE mm =
      (ENUM_ACCOUNT_MARGIN_MODE)AccountInfoInteger(ACCOUNT_MARGIN_MODE);

   gNetting = (mm != ACCOUNT_MARGIN_MODE_RETAIL_HEDGING);

   gStateKey = "EMAB3_" + _Symbol + "_" + IntegerToString((long)InpMagicNumber);

   LoadLegState();

   trade.SetExpertMagicNumber(InpMagicNumber);
   trade.SetDeviationInPoints(InpDeviationPoints);
   trade.SetTypeFilling(GetFilling());

   Print("EMA_MARTINGALE_B3 | EVENT=INIT | Symbol=",_Symbol,
         " | MarginMode=",EnumToString(mm),
         " | Netting=",(string)gNetting,
         " | Point=",DoubleToString(SymbolInfoDouble(_Symbol,SYMBOL_POINT),8),
         " | Tick=",DoubleToString(SymbolInfoDouble(_Symbol,SYMBOL_TRADE_TICK_SIZE),8),
         " | VolMin=",DoubleToString(SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_MIN),2),
         " | VolStep=",DoubleToString(SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_STEP),2),
         " | Lot=",InpInitialLot,
         " | Mult=",DoubleToString(InpMultiplier,2),
         " | MaxLegs=",InpMaxMartingale+1,
         " | BasketCap=",InpMaxBasketContracts,
         " | TP=",InpTakeProfit,"/",InpBasketTP,
         " | Trailing=",(string)InpUseTrailing,
         " | StopFinal=",(string)InpUseStopMaxMartingale,
         " | NEWS=",(string)InpUseNewsFilter);

   if(!InpUseStopMaxMartingale)
      Print("EMA_MARTINGALE_B3 | AVISO | Sem stop loss: o risco do cesto e aberto (exposicao, gap, margem). Teto de contratos=",InpMaxBasketContracts);

   handleFast =
      iMA(_Symbol, PERIOD_CURRENT, InpFastEMA, 0, MODE_EMA, PRICE_CLOSE);

   handleSlow =
      iMA(_Symbol, PERIOD_CURRENT, InpSlowEMA, 0, MODE_EMA, PRICE_CLOSE);

   handleTrend =
      iMA(_Symbol, PERIOD_CURRENT, InpTrendEMA, 0, MODE_EMA, PRICE_CLOSE);

   if(handleFast == INVALID_HANDLE ||
      handleSlow == INVALID_HANDLE ||
      handleTrend == INVALID_HANDLE)
     {
      Print("Erro ao carregar os indicadores!");
      return(INIT_FAILED);
     }

   ArraySetAsSeries(emaFast,true);
   ArraySetAsSeries(emaSlow,true);
   ArraySetAsSeries(emaTrend,true);

   CreateTakeProfitPanel();

   UpdateTakeProfitPanel(
      "INICIALIZANDO",
      clrAqua,
      0.0,
      0,
      false
   );

   return(INIT_SUCCEEDED);
  }

//+------------------------------------------------------------------+
void OnDeinit(const int reason)
  {
   IndicatorRelease(handleFast);
   IndicatorRelease(handleSlow);
   IndicatorRelease(handleTrend);

   DeleteTakeProfitPanel();

   Comment("");
  }

//+------------------------------------------------------------------+
//| Tick Principal                                                   |
//+------------------------------------------------------------------+
void OnTick()
  {
   if(LZEod_Tick((long)InpMagicNumber, (long)InpMagicNumber, InpDeviationPoints)) return;   // fechamento do dia (B3)
   LZV_Manage((long)InpMagicNumber, InpDeviationPoints);   // TP/SL virtuais (bid/ask)
   int minBarsAway =
      InpMinBarsAwayEMA200;

   if(minBarsAway < 1)
      minBarsAway = 1;

   int trendBufferCount =
      minBarsAway + 2;

   if(CopyBuffer(handleFast,0,0,3,emaFast) < 3 ||
      CopyBuffer(handleSlow,0,0,3,emaSlow) < 3 ||
      CopyBuffer(handleTrend,0,0,trendBufferCount,emaTrend)
      < trendBufferCount)
      return;

   int type = -1;

   double avg_price   = 0;
   double total_vol   = 0;
   double worst_price = 0;
   double last_lot    = 0;

   int total_pos =
      GetPositionsInfo(
         type,
         avg_price,
         total_vol,
         worst_price,
         last_lot
      );

   double ask =
      SymbolInfoDouble(_Symbol,SYMBOL_ASK);

   double bid =
      SymbolInfoDouble(_Symbol,SYMBOL_BID);

   double point =
      SymbolInfoDouble(_Symbol,SYMBOL_POINT);

   //========================================================
   // FILTRO DE NOTÍCIAS
   //========================================================
   string active_news_name = "";
   string active_news_currency = "";
   datetime active_news_time = 0;

   bool news_blocked = false;

   if(InpUseNewsFilter)
     {
      news_blocked =
         IsNewsBlocked(
            active_news_name,
            active_news_currency,
            active_news_time
         );
     }

   //========================================================
   // SEM POSIÇÕES
   //========================================================
   if(total_pos == 0)
     {
      double lucro_hoje =
         GetTodayProfit();

      //=====================================================
      // META DIÁRIA
      //=====================================================
      if(InpDailyProfitTarget > 0 &&
         lucro_hoje >= InpDailyProfitTarget)
        {
         UpdateTakeProfitPanel(
            "META DIARIA ATINGIDA",
            clrGold,
            lucro_hoje,
            total_pos,
            news_blocked
         );

         return;
        }

      //=====================================================
      // NOTÍCIAS
      //=====================================================
      if(news_blocked)
        {
         UpdateTakeProfitPanel(
            "PAUSADO POR NOTICIA",
            clrOrange,
            lucro_hoje,
            total_pos,
            true
         );

         return;
        }

      UpdateTakeProfitPanel(
         "AGUARDANDO SINAL",
         clrLime,
         lucro_hoje,
         total_pos,
         false
      );

      //=====================================================
      // NOVA VELA
      //=====================================================
      if(IsNewBar() && InEntryWindow())
        {
         bool crossUp =
            (
               emaFast[2] <= emaSlow[2]
               &&
               emaFast[1] > emaSlow[1]
            );

         bool crossDn =
            (
               emaFast[2] >= emaSlow[2]
               &&
               emaFast[1] < emaSlow[1]
            );

         //==================================================
         // FILTRO EMA 200
         //==================================================
         bool isUptrend =
            IsFarEnoughFromEMA200(
               true,
               minBarsAway
            );

         bool isDowntrend =
            IsFarEnoughFromEMA200(
               false,
               minBarsAway
            );

         //==================================================
         // COMPRA
         //==================================================
         if(crossUp && isUptrend)
           {
            double tp =
               NormalizeDouble(
                  ask +
                  (
                     InpTakeProfit *
                     point
                  ),
                  _Digits
               );

            SendOrder(ORDER_TYPE_BUY, NormalizeLot((double)InpInitialLot), tp, "Buy Inicial", true);
           }

         //==================================================
         // VENDA
         //==================================================
         else if(crossDn && isDowntrend)
           {
            double tp =
               NormalizeDouble(
                  bid -
                  (
                     InpTakeProfit *
                     point
                  ),
                  _Digits
               );

            SendOrder(ORDER_TYPE_SELL, NormalizeLot((double)InpInitialLot), tp, "Sell Inicial", true);
           }
        }
     }

   //========================================================
   // COM POSIÇÕES
   //========================================================
   else if(total_pos > 0)
     {
      //=====================================================
      // MARTINGALE
      //=====================================================
      if(!news_blocked &&
         total_pos <= InpMaxMartingale)
        {
         // BUY
         if(type == POSITION_TYPE_BUY &&
            ask <=
            worst_price -
            (
               InpGridDistance *
               point
            ))
           {
            SendMartingale(ORDER_TYPE_BUY, last_lot, total_vol, "Martingale Buy");
           }

         // SELL
         else if(type == POSITION_TYPE_SELL &&
                 bid >=
                 worst_price +
                 (
                    InpGridDistance *
                    point
                 ))
           {
            SendMartingale(ORDER_TYPE_SELL, last_lot, total_vol, "Martingale Sell");
           }
        }

      //=====================================================
      // TP DO PREÇO MÉDIO
      //
      // 1 posição  = InpTakeProfit
      // 2+ posições = InpBasketTP = 150 pontos
      //=====================================================
      UpdateBasketTP(
         type,
         avg_price,
         total_pos,
         worst_price,
         point
      );

      //=====================================================
      // TRAILING SÓ NA PRIMEIRA
      //=====================================================
      if(total_pos == 1)
        {
         DoTrailingStop(
            type,
            avg_price,
            bid,
            ask,
            point
         );
        }

      double lucro_hoje =
         GetTodayProfit();

      if(news_blocked)
        {
         UpdateTakeProfitPanel(
            "GERENCIANDO / NOTICIA",
            clrOrange,
            lucro_hoje,
            total_pos,
            true
         );
        }
      else if(type == POSITION_TYPE_BUY)
        {
         UpdateTakeProfitPanel(
            "COMPRA ABERTA",
            clrLime,
            lucro_hoje,
            total_pos,
            false
         );
        }
      else if(type == POSITION_TYPE_SELL)
        {
         UpdateTakeProfitPanel(
            "VENDA ABERTA",
            clrRed,
            lucro_hoje,
            total_pos,
            false
         );
        }
     }
  }

//+------------------------------------------------------------------+
//| PAINEL TAKEPROFIT                                                |
//+------------------------------------------------------------------+
void CreateTakeProfitPanel()
  {
   CreatePanelBox(
      PNL_BG,
      10,
      15,
      255,
      188,
      clrBlack,
      clrGray
   );

   CreatePanelBox(
      PNL_HEADER,
      10,
      15,
      255,
      30,
      clrBlack,
      clrGold
   );

   SetPanelText(
      PNL_TITLE,
      "TAKEPROFIT",
      22,
      21,
      14,
      clrGold
   );

   SetPanelText(
      PNL_SYMBOL,
      "",
      22,
      50,
      9,
      clrSilver
   );

   SetPanelText(
      PNL_STATUS,
      "",
      22,
      70,
      9,
      clrWhite
   );

   SetPanelText(
      PNL_PROFIT,
      "",
      22,
      92,
      9,
      clrWhite
   );

   SetPanelText(
      PNL_WEEK,
      "",
      22,
      110,
      9,
      clrWhite
   );

   SetPanelText(
      PNL_MONTH,
      "",
      22,
      128,
      9,
      clrWhite
   );

   SetPanelText(
      PNL_TARGET,
      "",
      22,
      146,
      9,
      clrWhite
   );

   SetPanelText(
      PNL_POS,
      "",
      22,
      164,
      9,
      clrWhite
   );

   SetPanelText(
      PNL_NEWS,
      "",
      22,
      182,
      9,
      clrWhite
   );

   ChartRedraw(0);
  }

//+------------------------------------------------------------------+
void CreatePanelBox(
   string name,
   int x,
   int y,
   int width,
   int height,
   color background,
   color border
)
  {
   if(ObjectFind(0,name) < 0)
     {
      if(!ObjectCreate(
         0,
         name,
         OBJ_RECTANGLE_LABEL,
         0,
         0,
         0
      ))
        {
         Print(
            "Erro painel: ",
            name,
            " erro=",
            GetLastError()
         );

         return;
        }
     }

   ObjectSetInteger(0,name,OBJPROP_CORNER,CORNER_LEFT_UPPER);
   ObjectSetInteger(0,name,OBJPROP_XDISTANCE,x);
   ObjectSetInteger(0,name,OBJPROP_YDISTANCE,y);
   ObjectSetInteger(0,name,OBJPROP_XSIZE,width);
   ObjectSetInteger(0,name,OBJPROP_YSIZE,height);
   ObjectSetInteger(0,name,OBJPROP_BGCOLOR,background);
   ObjectSetInteger(0,name,OBJPROP_COLOR,border);
   ObjectSetInteger(0,name,OBJPROP_BACK,false);
   ObjectSetInteger(0,name,OBJPROP_SELECTABLE,false);
   ObjectSetInteger(0,name,OBJPROP_SELECTED,false);
   ObjectSetInteger(0,name,OBJPROP_HIDDEN,true);
  }

//+------------------------------------------------------------------+
void SetPanelText(
   string name,
   string text,
   int x,
   int y,
   int font_size,
   color text_color
)
  {
   if(ObjectFind(0,name) < 0)
     {
      if(!ObjectCreate(
         0,
         name,
         OBJ_LABEL,
         0,
         0,
         0
      ))
         return;
     }

   ObjectSetInteger(0,name,OBJPROP_CORNER,CORNER_LEFT_UPPER);
   ObjectSetInteger(0,name,OBJPROP_XDISTANCE,x);
   ObjectSetInteger(0,name,OBJPROP_YDISTANCE,y);
   ObjectSetInteger(0,name,OBJPROP_COLOR,text_color);
   ObjectSetInteger(0,name,OBJPROP_FONTSIZE,font_size);
   ObjectSetInteger(0,name,OBJPROP_SELECTABLE,false);
   ObjectSetInteger(0,name,OBJPROP_SELECTED,false);
   ObjectSetInteger(0,name,OBJPROP_HIDDEN,true);

   ObjectSetString(
      0,
      name,
      OBJPROP_FONT,
      "Arial"
   );

   ObjectSetString(
      0,
      name,
      OBJPROP_TEXT,
      text
   );
  }

//+------------------------------------------------------------------+
void UpdateTakeProfitPanel(
   string status_text,
   color status_color,
   double daily_profit,
   int total_positions,
   bool news_blocked
)
  {
   string target_text =
      "DESATIVADA";

   if(InpDailyProfitTarget > 0)
      target_text =
         DoubleToString(
            InpDailyProfitTarget,
            2
         );

   string news_text =
      "DESATIVADO";

   color news_color =
      clrSilver;

   if(InpUseNewsFilter)
     {
      if(news_blocked)
        {
         news_text =
            "BLOQUEADO";

         news_color =
            clrOrange;
        }
      else
        {
         news_text =
            "LIBERADO";

         news_color =
            clrLime;
        }
     }

   double weekly_profit =
      GetWeekProfit();

   double monthly_profit =
      GetMonthProfit();

   SetPanelText(
      PNL_TITLE,
      "TAKEPROFIT",
      22,
      21,
      14,
      clrGold
   );

   SetPanelText(
      PNL_SYMBOL,
      "ATIVO: " + _Symbol,
      22,
      50,
      9,
      clrSilver
   );

   SetPanelText(
      PNL_STATUS,
      "STATUS: " + status_text,
      22,
      70,
      9,
      status_color
   );

   SetPanelText(
      PNL_PROFIT,
      "HOJE: " +
      DoubleToString(
         daily_profit,
         2
      ),
      22,
      92,
      9,
      ProfitColor(daily_profit)
   );

   SetPanelText(
      PNL_WEEK,
      "SEMANA: " +
      DoubleToString(
         weekly_profit,
         2
      ),
      22,
      110,
      9,
      ProfitColor(weekly_profit)
   );

   SetPanelText(
      PNL_MONTH,
      "MES: " +
      DoubleToString(
         monthly_profit,
         2
      ),
      22,
      128,
      9,
      ProfitColor(monthly_profit)
   );

   SetPanelText(
      PNL_TARGET,
      "META: " +
      target_text,
      22,
      146,
      9,
      clrWhite
   );

   SetPanelText(
      PNL_POS,
      "POSICOES: " +
      IntegerToString(
         total_positions
      ),
      22,
      164,
      9,
      clrWhite
   );

   SetPanelText(
      PNL_NEWS,
      "NOTICIAS: " +
      news_text,
      22,
      182,
      9,
      news_color
   );

   ChartRedraw(0);
  }

//+------------------------------------------------------------------+
void DeleteTakeProfitPanel()
  {
   ObjectDelete(0,PNL_BG);
   ObjectDelete(0,PNL_HEADER);
   ObjectDelete(0,PNL_TITLE);
   ObjectDelete(0,PNL_SYMBOL);
   ObjectDelete(0,PNL_STATUS);
   ObjectDelete(0,PNL_PROFIT);
   ObjectDelete(0,PNL_WEEK);
   ObjectDelete(0,PNL_MONTH);
   ObjectDelete(0,PNL_TARGET);
   ObjectDelete(0,PNL_POS);
   ObjectDelete(0,PNL_NEWS);

   ChartRedraw(0);
  }

//+------------------------------------------------------------------+
//| NOVA VELA                                                        |
//+------------------------------------------------------------------+
bool IsNewBar()
  {
   static datetime last_time = 0;

   datetime current_time =
      iTime(
         _Symbol,
         PERIOD_CURRENT,
         0
      );

   if(current_time != last_time)
     {
      last_time = current_time;
      return true;
     }

   return false;
  }

//+------------------------------------------------------------------+
//| FILTRO EMA 200                                                   |
//+------------------------------------------------------------------+
bool IsFarEnoughFromEMA200(
   bool buy,
   int barsAway
)
  {
   if(barsAway < 1)
      barsAway = 1;

   if(ArraySize(emaTrend) <= barsAway)
      return false;

   for(int i = 1; i <= barsAway; i++)
     {
      double candleLow =
         iLow(
            _Symbol,
            PERIOD_CURRENT,
            i
         );

      double candleHigh =
         iHigh(
            _Symbol,
            PERIOD_CURRENT,
            i
         );

      double trendValue =
         emaTrend[i];

      if(candleLow <= 0 ||
         candleHigh <= 0 ||
         trendValue <= 0)
         return false;

      if(buy)
        {
         if(candleLow <= trendValue)
            return false;
        }
      else
        {
         if(candleHigh >= trendValue)
            return false;
        }
     }

   return true;
  }

//+------------------------------------------------------------------+
//| FILTRO DE NOTÍCIAS                                               |
//+------------------------------------------------------------------+
bool IsNewsBlocked(
   string &news_name,
   string &news_currency,
   datetime &news_time
)
  {
   news_name = "";
   news_currency = "";
   news_time = 0;

   if(!InpUseNewsFilter)
      return false;

   if(InpMinutesBeforeNews < 0 ||
      InpMinutesAfterNews < 0)
      return false;

   if((bool)MQLInfoInteger(MQL_TESTER))
      return false;

   datetime now =
      TimeTradeServer();

   if(now <= 0)
      now = TimeCurrent();

   static datetime last_check = 0;
   static bool cached_blocked = false;
   static string cached_name = "";
   static string cached_currency = "";
   static datetime cached_time = 0;

   if(last_check > 0 &&
      (now - last_check) < 15)
     {
      news_name = cached_name;
      news_currency = cached_currency;
      news_time = cached_time;

      return cached_blocked;
     }

   last_check = now;
   cached_blocked = false;
   cached_name = "";
   cached_currency = "";
   cached_time = 0;

   string currencies[3];

   currencies[0] =
      SymbolInfoString(
         _Symbol,
         SYMBOL_CURRENCY_BASE
      );

   currencies[1] =
      SymbolInfoString(
         _Symbol,
         SYMBOL_CURRENCY_PROFIT
      );

   currencies[2] =
      SymbolInfoString(
         _Symbol,
         SYMBOL_CURRENCY_MARGIN
      );

   for(int c = 0; c < 3; c++)
     {
      string currency =
         currencies[c];

      if(currency == "")
         continue;

      bool duplicated = false;

      for(int j = 0; j < c; j++)
        {
         if(currencies[j] == currency)
           {
            duplicated = true;
            break;
           }
        }

      if(duplicated)
         continue;

      string event_name = "";
      datetime event_time = 0;

      if(
         CheckCurrencyNews(
            currency,
            now,
            event_name,
            event_time
         )
      )
        {
         if(
            !cached_blocked
            ||
            MathAbs(
               (double)
               (
                  event_time -
                  now
               )
            )
            <
            MathAbs(
               (double)
               (
                  cached_time -
                  now
               )
            )
         )
           {
            cached_blocked = true;
            cached_name = event_name;
            cached_currency = currency;
            cached_time = event_time;
           }
        }
     }

   news_name = cached_name;
   news_currency = cached_currency;
   news_time = cached_time;

   return cached_blocked;
  }

//+------------------------------------------------------------------+
bool CheckCurrencyNews(
   const string currency,
   const datetime now,
   string &event_name,
   datetime &event_time
)
  {
   event_name = "";
   event_time = 0;

   int before_seconds =
      InpMinutesBeforeNews *
      60;

   int after_seconds =
      InpMinutesAfterNews *
      60;

   datetime range_from =
      now -
      after_seconds;

   datetime range_to =
      now +
      before_seconds;

   MqlCalendarValue values[];

   ResetLastError();

   int total =
      CalendarValueHistory(
         values,
         range_from,
         range_to,
         "",
         currency
      );

   if(total < 0)
      return false;

   bool found = false;
   double best_distance = 1.0e100;

   for(int i = 0; i < total; i++)
     {
      MqlCalendarEvent event;

      if(
         !CalendarEventById(
            values[i].event_id,
            event
         )
      )
         continue;

      if(
         event.time_mode !=
         CALENDAR_TIMEMODE_DATETIME
      )
         continue;

      if(
         event.importance <
         InpMinNewsImportance
      )
         continue;

      datetime t =
         values[i].time;

      if(now < (t - before_seconds))
         continue;

      if(now > (t + after_seconds))
         continue;

      double distance =
         MathAbs(
            (double)
            (
               t -
               now
            )
         );

      if(!found ||
         distance < best_distance)
        {
         found = true;
         best_distance = distance;
         event_name = event.name;
         event_time = t;
        }
     }

   return found;
  }

//+------------------------------------------------------------------+
//| COR DO PAINEL                                                    |
//+------------------------------------------------------------------+
color ProfitColor(
   double value
)
  {
   if(value > 0)
      return clrLime;

   if(value < 0)
      return clrRed;

   return clrWhite;
  }

//+------------------------------------------------------------------+
//| LUCRO ENTRE DATAS                                                |
//+------------------------------------------------------------------+
double GetProfitFrom(
   datetime start_time,
   datetime end_time
)
  {
   if(!HistorySelect(
      start_time,
      end_time
   ))
      return 0.0;

   double result = 0.0;

   int total_deals =
      HistoryDealsTotal();

   for(int i = 0; i < total_deals; i++)
     {
      ulong ticket =
         HistoryDealGetTicket(i);

      if(ticket == 0)
         continue;

      if(
         HistoryDealGetString(
            ticket,
            DEAL_SYMBOL
         )
         !=
         _Symbol
      )
         continue;

      if(
         (ulong)
         HistoryDealGetInteger(
            ticket,
            DEAL_MAGIC
         )
         !=
         InpMagicNumber
      )
         continue;

      ENUM_DEAL_TYPE deal_type =
         (ENUM_DEAL_TYPE)
         HistoryDealGetInteger(
            ticket,
            DEAL_TYPE
         );

      if(
         deal_type != DEAL_TYPE_BUY
         &&
         deal_type != DEAL_TYPE_SELL
      )
         continue;

      result +=
         HistoryDealGetDouble(
            ticket,
            DEAL_PROFIT
         );

      result +=
         HistoryDealGetDouble(
            ticket,
            DEAL_SWAP
         );

      result +=
         HistoryDealGetDouble(
            ticket,
            DEAL_COMMISSION
         );
     }

   return result;
  }

//+------------------------------------------------------------------+
//| LUCRO SEMANA                                                     |
//+------------------------------------------------------------------+
double GetWeekProfit()
  {
   datetime now =
      TimeCurrent();

   MqlDateTime dt;

   TimeToStruct(
      now,
      dt
   );

   dt.hour = 0;
   dt.min = 0;
   dt.sec = 0;

   datetime today_start =
      StructToTime(dt);

   int days_since_monday =
      (
         dt.day_of_week == 0
         ?
         6
         :
         dt.day_of_week - 1
      );

   datetime week_start =
      today_start -
      (
         days_since_monday *
         86400
      );

   return GetProfitFrom(
      week_start,
      now
   );
  }

//+------------------------------------------------------------------+
//| LUCRO MÊS                                                        |
//+------------------------------------------------------------------+
double GetMonthProfit()
  {
   datetime now =
      TimeCurrent();

   MqlDateTime dt;

   TimeToStruct(
      now,
      dt
   );

   dt.day = 1;
   dt.hour = 0;
   dt.min = 0;
   dt.sec = 0;

   datetime month_start =
      StructToTime(dt);

   return GetProfitFrom(
      month_start,
      now
   );
  }

//+------------------------------------------------------------------+
//| LUCRO HOJE                                                       |
//+------------------------------------------------------------------+
double GetTodayProfit()
  {
   datetime now =
      TimeCurrent();

   MqlDateTime dt;

   TimeToStruct(
      now,
      dt
   );

   dt.hour = 0;
   dt.min = 0;
   dt.sec = 0;

   datetime day_start =
      StructToTime(dt);

   return GetProfitFrom(
      day_start,
      now
   );
  }

//+------------------------------------------------------------------+
//| NORMALIZA CONTRATOS (inteiros, respeita min/max/step do simbolo)  |
//+------------------------------------------------------------------+
double NormalizeLot(
   double lot
)
  {
   double min_lot = SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_MIN);
   double max_lot = SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_MAX);
   double step    = SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_STEP);

   if(step <= 0)
      step = 1.0;

   lot = MathFloor(lot / step + 1e-9) * step;

   if(lot < min_lot)
      lot = min_lot;

   if(max_lot > 0 && lot > max_lot)
      lot = max_lot;

   return lot;
  }

//+------------------------------------------------------------------+
//| POSICOES (hedging: soma as posicoes; netting: pernas rastreadas)  |
//+------------------------------------------------------------------+
int GetPositionsInfo(
   int &type,
   double &avg_price,
   double &total_vol,
   double &worst_price,
   double &last_lot
)
  {
   int count = 0;

   double weighted_price = 0;

   type = -1;
   avg_price = 0;
   total_vol = 0;
   worst_price = 0;
   last_lot = 0;

   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      if(PositionGetSymbol(i) != _Symbol ||
         PositionGetInteger(POSITION_MAGIC) != (long)InpMagicNumber)
         continue;

      count++;

      if(type == -1)
         type = (int)PositionGetInteger(POSITION_TYPE);

      double vol   = PositionGetDouble(POSITION_VOLUME);
      double price = PositionGetDouble(POSITION_PRICE_OPEN);

      total_vol += vol;
      weighted_price += price * vol;

      if(count == 1)
        {
         worst_price = price;
         last_lot = vol;
        }
      else
        {
         if(type == POSITION_TYPE_BUY && price < worst_price)
           {
            worst_price = price;
            last_lot = vol;
           }

         if(type == POSITION_TYPE_SELL && price > worst_price)
           {
            worst_price = price;
            last_lot = vol;
           }
        }
     }

   if(total_vol > 0)
      avg_price = weighted_price / total_vol;

   if(gNetting)
     {
      // uma unica posicao: preco medio e volume ja vem consolidados
      if(count == 0)
        {
         if(gLegs != 0)
           {
            gLegs = 0; gLastEntry = 0; gLastLot = 0;
            SaveLegState();
           }
         return 0;
        }

      if(gLegs < 1)
         gLegs = 1;

      worst_price = (gLastEntry > 0 ? gLastEntry : avg_price);
      last_lot    = (gLastLot  > 0 ? gLastLot  : total_vol);
      return gLegs;
     }

   return count;
  }

//+------------------------------------------------------------------+
//| ESTADO DAS PERNAS (netting) - sobrevive a recarga do EA           |
//+------------------------------------------------------------------+
void SaveLegState()
  {
   if(!gNetting || (bool)MQLInfoInteger(MQL_TESTER))
      return;

   GlobalVariableSet(gStateKey + "_legs", (double)gLegs);
   GlobalVariableSet(gStateKey + "_px",   gLastEntry);
   GlobalVariableSet(gStateKey + "_lot",  gLastLot);
  }

void LoadLegState()
  {
   gLegs = 0; gLastEntry = 0; gLastLot = 0;

   if(!gNetting || (bool)MQLInfoInteger(MQL_TESTER))
      return;

   if(GlobalVariableCheck(gStateKey + "_legs"))
     {
      gLegs      = (int)GlobalVariableGet(gStateKey + "_legs");
      gLastEntry = GlobalVariableGet(gStateKey + "_px");
      gLastLot   = GlobalVariableGet(gStateKey + "_lot");
     }
  }

//+------------------------------------------------------------------+
//| SIMBOLO PERMITIDO / JANELA / TICK / PREENCHIMENTO                 |
//+------------------------------------------------------------------+
bool IsAllowedSymbol()
  {
   string list[];
   int n = StringSplit(InpAllowedSymbols, ',', list);

   for(int i = 0; i < n; i++)
     {
      string p = list[i];
      StringTrimLeft(p);
      StringTrimRight(p);

      if(p == "")
         continue;

      if(StringFind(_Symbol, p) == 0)
         return true;
     }

   return false;
  }

bool InEntryWindow()
  {
   if(LZEod_NoNewEntries()) return false;   // sem novas entradas perto do fechamento
   MqlDateTime dt;
   TimeToStruct(TimeCurrent(), dt);

   int m = dt.hour * 60 + dt.min;

   return (m >= InpEntryFromMinute && m <= InpEntryToMinute);
  }

double NormTick(double price)
  {
   double tk = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);

   if(tk <= 0)
      return NormalizeDouble(price, _Digits);

   return NormalizeDouble(MathRound(price / tk) * tk, _Digits);
  }

ENUM_ORDER_TYPE_FILLING GetFilling()
  {
   long fm = SymbolInfoInteger(_Symbol, SYMBOL_FILLING_MODE);

   if((fm & SYMBOL_FILLING_IOC) != 0)
      return ORDER_FILLING_IOC;

   if((fm & SYMBOL_FILLING_FOK) != 0)
      return ORDER_FILLING_FOK;

   return ORDER_FILLING_RETURN;
  }

//+------------------------------------------------------------------+
//| ENVIO DE ORDENS (loga retcode, atualiza pernas no netting)        |
//+------------------------------------------------------------------+
bool SendOrder(
   ENUM_ORDER_TYPE type,
   double lot,
   double tp,
   string comment,
   bool initial
)
  {
   double px = SymbolInfoDouble(_Symbol, (type == ORDER_TYPE_BUY ? SYMBOL_ASK : SYMBOL_BID));

   if(tp > 0)
      tp = NormTick(tp);

   trade.SetTypeFilling(GetFilling());

   double tp_send = (InpStopsServidor ? tp : 0.0);   // TP virtual: nao vai ao servidor

   bool ok = (type == ORDER_TYPE_BUY
              ? trade.Buy(lot, _Symbol, px, 0, tp_send, comment)
              : trade.Sell(lot, _Symbol, px, 0, tp_send, comment));

   uint rc = trade.ResultRetcode();

   if(!ok || (rc != TRADE_RETCODE_DONE && rc != TRADE_RETCODE_PLACED && rc != TRADE_RETCODE_DONE_PARTIAL))
     {
      Print("EMA_MARTINGALE_B3 | EVENT=ORDER_FAILED | ",comment,
            " | Lot=",DoubleToString(lot,2),
            " | Retcode=",rc," | ",trade.ResultRetcodeDescription());
      return false;
     }

   double fill = trade.ResultPrice();

   if(fill <= 0)
      fill = px;

   Print("EMA_MARTINGALE_B3 | EVENT=ORDER_SENT | ",comment,
         " | Lot=",DoubleToString(lot,2),
         " | Price=",DoubleToString(fill,_Digits),
         " | TP=",DoubleToString(tp,_Digits),
         " | Retcode=",rc);

   if(!InpStopsServidor)
      LZV_Register((long)InpMagicNumber, tp, 0.0);

   if(gNetting)
     {
      gLegs = (initial ? 1 : gLegs + 1);
      gLastEntry = fill;
      gLastLot = lot;
      SaveLegState();
     }

   return true;
  }

void SendMartingale(
   ENUM_ORDER_TYPE type,
   double last_lot,
   double total_vol,
   string comment
)
  {
   double next = MathFloor(last_lot * InpMultiplier + 1e-9);

   if(next < 1.0)
      next = 1.0;

   next = NormalizeLot(next);

   if(InpMaxBasketContracts > 0 && total_vol + next > InpMaxBasketContracts + 1e-9)
     {
      static datetime last_warn = 0;

      if(TimeCurrent() - last_warn > 60)
        {
         last_warn = TimeCurrent();
         Print("EMA_MARTINGALE_B3 | EVENT=ENTRY_BLOCKED | Reason=MAX_BASKET_CONTRACTS | Total=",
               DoubleToString(total_vol,0)," | Next=",DoubleToString(next,0)," | Cap=",InpMaxBasketContracts);
        }

      return;
     }

   SendOrder(type, next, 0, comment, false);
  }

bool ModifyPos(
   ulong ticket,
   double sl,
   double tp
)
  {
   if(trade.PositionModify(ticket, (sl > 0 ? NormTick(sl) : 0.0), (tp > 0 ? NormTick(tp) : 0.0)))
      return true;

   static datetime last_warn = 0;

   if(TimeCurrent() - last_warn > 30)
     {
      last_warn = TimeCurrent();
      Print("EMA_MARTINGALE_B3 | EVENT=MODIFY_FAILED | Ticket=",ticket,
            " | Retcode=",trade.ResultRetcode()," | ",trade.ResultRetcodeDescription());
     }

   return false;
  }

//+------------------------------------------------------------------+
//| TP DO CESTO / MARTINGALE                                         |
//+------------------------------------------------------------------+
void UpdateBasketTP(
   int type,
   double avg_price,
   int total_pos,
   double worst_price,
   double point
)
  {
   double target_tp = 0;
   double target_sl = 0;

   //========================================================
   // IMPORTANTE:
   //
   // 1 posição:
   // usa InpTakeProfit = 200
   //
   // 2 ou mais posições:
   // usa InpBasketTP = 150
   //
   // O alvo é calculado pelo PREÇO MÉDIO DO CESTO.
   //========================================================

   int active_tp_points =
      (
         total_pos == 1
         ?
         InpTakeProfit
         :
         InpBasketTP
      );

   //========================================================
   // BUY
   // PREÇO MÉDIO + InpBasketTP pontos
   //========================================================
   if(type == POSITION_TYPE_BUY)
     {
      target_tp =
         NormalizeDouble(
            avg_price +
            (
               active_tp_points *
               point
            ),
            _Digits
         );
     }

   //========================================================
   // SELL
   // PREÇO MÉDIO - InpBasketTP pontos
   //========================================================
   if(type == POSITION_TYPE_SELL)
     {
      target_tp =
         NormalizeDouble(
            avg_price -
            (
               active_tp_points *
               point
            ),
            _Digits
         );
     }

   target_tp = NormTick(target_tp);

   //========================================================
   // STOP FINAL DO MARTINGALE (so se InpUseStopMaxMartingale)
   //========================================================
   bool apply_max_sl =
      (
         InpUseStopMaxMartingale
         &&
         total_pos >
         InpMaxMartingale
         &&
         InpStopMaxMartingale >
         0
      );

   if(apply_max_sl)
     {
      if(type == POSITION_TYPE_BUY)
        {
         target_sl =
            NormalizeDouble(
               worst_price -
               (
                  InpStopMaxMartingale *
                  point
               ),
               _Digits
            );
        }

      if(type == POSITION_TYPE_SELL)
        {
         target_sl =
            NormalizeDouble(
               worst_price +
               (
                  InpStopMaxMartingale *
                  point
               ),
               _Digits
            );
        }
     }

   //========================================================
   // TP/SL VIRTUAIS: guarda o alvo do cesto por posicao (sem ordem no servidor)
   //========================================================
   if(!InpStopsServidor)
     {
      for(int v = PositionsTotal() - 1; v >= 0; v--)
        {
         if(PositionGetSymbol(v) != _Symbol || PositionGetInteger(POSITION_MAGIC) != (long)InpMagicNumber)
            continue;
         ulong vt = (ulong)PositionGetInteger(POSITION_TICKET);
         double otp = 0.0, osl = 0.0;
         LZV_Get(vt, otp, osl);
         double nsl = osl;
         if(total_pos > 1)
            nsl = (apply_max_sl ? target_sl : 0.0);   // trailing so vale na 1a ordem
         LZV_Set(vt, target_tp, nsl);
        }
      return;
     }

   //========================================================
   // COLOCA O MESMO TP EM TODO O CESTO
   //========================================================
   for(
      int i =
      PositionsTotal() - 1;
      i >= 0;
      i--
   )
     {
      if(
         PositionGetSymbol(i) ==
         _Symbol
         &&
         PositionGetInteger(
            POSITION_MAGIC
         )
         ==
         InpMagicNumber
      )
        {
         ulong ticket =
            PositionGetInteger(
               POSITION_TICKET
            );

         double current_tp =
            PositionGetDouble(
               POSITION_TP
            );

         double current_sl =
            PositionGetDouble(
               POSITION_SL
            );

         bool needs_modify =
            false;

         double new_sl =
            current_sl;

         //==================================================
         // ATUALIZA TP
         //==================================================
         if(
            MathAbs(
               current_tp -
               target_tp
            )
            >
            point
         )
           {
            needs_modify = true;
           }

         //==================================================
         // SE ENTROU NO MARTINGALE
         // REMOVE TRAILING ANTIGO
         //==================================================
         if(
            total_pos > 1
            &&
            total_pos <=
            InpMaxMartingale
         )
           {
            if(current_sl != 0)
              {
               new_sl = 0;
               needs_modify = true;
              }
           }

         //==================================================
         // STOP FINAL
         //==================================================
         else if(
            total_pos >
            InpMaxMartingale
         )
           {
            if(
               apply_max_sl
               &&
               MathAbs(
                  current_sl -
                  target_sl
               )
               >
               point
            )
              {
               new_sl =
                  target_sl;

               needs_modify =
                  true;
              }
           }

         if(needs_modify)
           {
            ModifyPos(ticket, new_sl, target_tp);
           }
        }
     }
  }

//+------------------------------------------------------------------+
//| SL atual / aplicar trailing (virtual ou servidor)                 |
//+------------------------------------------------------------------+
double CurrentSL(const ulong ticket)
  {
   if(InpStopsServidor) return PositionGetDouble(POSITION_SL);
   double tp = 0.0, sl = 0.0;
   LZV_Get(ticket, tp, sl);
   return sl;
  }

void ApplyTrail(const ulong ticket, const double new_sl)
  {
   if(InpStopsServidor)
     { ModifyPos(ticket, new_sl, PositionGetDouble(POSITION_TP)); return; }
   double tp = 0.0, sl = 0.0;
   LZV_Get(ticket, tp, sl);
   LZV_Set(ticket, tp, NormTick(new_sl));
  }

//+------------------------------------------------------------------+
//| TRAILING                                                         |
//+------------------------------------------------------------------+
void DoTrailingStop(
   int type,
   double avg_price,
   double bid,
   double ask,
   double point
)
  {
   if(!InpUseTrailing || InpTrailingStop <= 0)
      return;

   double ts =
      InpTrailingStop *
      point;

   for(
      int i =
      PositionsTotal() - 1;
      i >= 0;
      i--
   )
     {
      if(
         PositionGetSymbol(i) ==
         _Symbol
         &&
         PositionGetInteger(
            POSITION_MAGIC
         )
         ==
         InpMagicNumber
      )
        {
         ulong ticket =
            PositionGetInteger(
               POSITION_TICKET
            );

         double current_sl = CurrentSL(ticket);

         if(type == POSITION_TYPE_BUY)
           {
            if(
               bid -
               avg_price
               >
               ts
            )
              {
               double new_sl =
                  NormTick(bid - ts);

               if(
                  current_sl <
                  new_sl
                  ||
                  current_sl ==
                  0
               )
                 {
                  ApplyTrail(ticket, new_sl);
                 }
              }
           }

         else if(type == POSITION_TYPE_SELL)
           {
            if(
               avg_price -
               ask
               >
               ts
            )
              {
               double new_sl =
                  NormTick(ask + ts);

               if(
                  current_sl >
                  new_sl
                  ||
                  current_sl ==
                  0
               )
                 {
                  ApplyTrail(ticket, new_sl);
                 }
              }
           }
        }
     }
  }

//+------------------------------------------------------------------+