//+------------------------------------------------------------------+
//|                                           EA_EMA_Martingale.mq5  |
//|                                      Desenvolvido por Gemini AI  |
//+------------------------------------------------------------------+
#property copyright "Gemini"
#property link      ""
#property version   "1.12" // TAKEPROFIT - Martingale fecha +200 pontos do preco medio

#include <Trade\Trade.mqh>
CTrade trade;

//--- Inputs do Usuário
input group "=== Configurações de Lote e Martingale ==="
input double   InpInitialLot        = 0.01;
input double   InpMultiplier        = 2.0;
input int      InpGridDistance      = 200;
input int      InpMaxMartingale     = 10;

input group "=== Configurações de Estratégia ==="
input int      InpFastEMA           = 6;
input int      InpSlowEMA           = 21;
input int      InpTrendEMA          = 200;
input int      InpMinBarsAwayEMA200 = 5;

input group "=== Configurações de Alvos (Take/Stop) ==="
input int      InpTakeProfit        = 200;   // TP primeira operação
input int      InpTrailingStop      = 100;   // Trailing primeira operação
input int      InpBasketTP          = 150;   // Gain Martingale pelo PREÇO MÉDIO
input int      InpStopMaxMartingale = 200;

input group "=== Gestão Diária ==="
input double   InpDailyProfitTarget = 150.00;

input group "=== Filtro de Notícias ==="
input bool     InpUseNewsFilter     = true;
input int      InpMinutesBeforeNews = 30;
input int      InpMinutesAfterNews  = 30;
input ENUM_CALENDAR_EVENT_IMPORTANCE InpMinNewsImportance =
   CALENDAR_IMPORTANCE_HIGH;

input group "=== Outros ==="
input ulong    InpMagicNumber       = 112233;

//--- Variáveis Globais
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
   trade.SetExpertMagicNumber(InpMagicNumber);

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
      if(IsNewBar())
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

            trade.Buy(
               NormalizeLot(InpInitialLot),
               _Symbol,
               ask,
               0,
               tp,
               "Buy Inicial"
            );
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

            trade.Sell(
               NormalizeLot(InpInitialLot),
               _Symbol,
               bid,
               0,
               tp,
               "Sell Inicial"
            );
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
            double newLot =
               NormalizeLot(
                  last_lot *
                  InpMultiplier
               );

            trade.Buy(
               newLot,
               _Symbol,
               ask,
               0,
               0,
               "Martingale Buy"
            );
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
            double newLot =
               NormalizeLot(
                  last_lot *
                  InpMultiplier
               );

            trade.Sell(
               newLot,
               _Symbol,
               bid,
               0,
               0,
               "Martingale Sell"
            );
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
//| NORMALIZA LOTE                                                   |
//+------------------------------------------------------------------+
double NormalizeLot(
   double lot
)
  {
   double min_lot =
      SymbolInfoDouble(
         _Symbol,
         SYMBOL_VOLUME_MIN
      );

   double max_lot =
      SymbolInfoDouble(
         _Symbol,
         SYMBOL_VOLUME_MAX
      );

   double step =
      SymbolInfoDouble(
         _Symbol,
         SYMBOL_VOLUME_STEP
      );

   if(step <= 0)
      return lot;

   lot =
      MathRound(
         lot /
         step
      )
      *
      step;

   if(lot < min_lot)
      lot = min_lot;

   if(lot > max_lot)
      lot = max_lot;

   return lot;
  }

//+------------------------------------------------------------------+
//| POSIÇÕES                                                         |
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
         count++;

         if(type == -1)
           {
            type =
               (int)
               PositionGetInteger(
                  POSITION_TYPE
               );
           }

         double vol =
            PositionGetDouble(
               POSITION_VOLUME
            );

         double price =
            PositionGetDouble(
               POSITION_PRICE_OPEN
            );

         total_vol += vol;

         weighted_price +=
            (
               price *
               vol
            );

         if(count == 1)
           {
            worst_price = price;
            last_lot = vol;
           }
         else
           {
            if(
               type ==
               POSITION_TYPE_BUY
               &&
               price <
               worst_price
            )
              {
               worst_price = price;
               last_lot = vol;
              }

            if(
               type ==
               POSITION_TYPE_SELL
               &&
               price >
               worst_price
            )
              {
               worst_price = price;
               last_lot = vol;
              }
           }
        }
     }

   if(total_vol > 0)
     {
      avg_price =
         weighted_price /
         total_vol;
     }

   return count;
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

   //========================================================
   // STOP FINAL DO MARTINGALE
   //========================================================
   bool apply_max_sl =
      (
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
            trade.PositionModify(
               ticket,
               new_sl,
               target_tp
            );
           }
        }
     }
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
   if(InpTrailingStop <= 0)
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

         double current_sl =
            PositionGetDouble(
               POSITION_SL
            );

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
                  NormalizeDouble(
                     bid -
                     ts,
                     _Digits
                  );

               if(
                  current_sl <
                  new_sl
                  ||
                  current_sl ==
                  0
               )
                 {
                  trade.PositionModify(
                     ticket,
                     new_sl,
                     PositionGetDouble(
                        POSITION_TP
                     )
                  );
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
                  NormalizeDouble(
                     ask +
                     ts,
                     _Digits
                  );

               if(
                  current_sl >
                  new_sl
                  ||
                  current_sl ==
                  0
               )
                 {
                  trade.PositionModify(
                     ticket,
                     new_sl,
                     PositionGetDouble(
                        POSITION_TP
                     )
                  );
                 }
              }
           }
        }
     }
  }

//+------------------------------------------------------------------+