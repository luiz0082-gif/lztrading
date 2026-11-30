//+------------------------------------------------------------------+
//|                                           EA_EMA_Martingale.mq5  |
//|                                      Desenvolvido por Gemini AI  |
//+------------------------------------------------------------------+
#property copyright "Gemini"
#property link      ""
#property version   "1.12" // TAKEPROFIT - Martingale fecha +200 pontos do preco medio

#include <Trade\Trade.mqh>
CTrade trade;

//--- v1.12 (painel): painel LZ Modelo 2 + telemetria CSV. A logica de
//    entrada, martingale, TP/trailing e gestao NAO foi alterada.
#define LZ_UI_DEFAULT_CURRENCY "$ "   // conta IC em USD (o include usa "R$ " por padrao)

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

input group "=== Telemetria CSV ==="
input bool     InpCsvEnabled        = true;   // grava events/trades/baskets em MQL5/Files/LZTrading/EMA_Martingale_<simbolo>/
input int      InpCsvHeartbeatSec   = 60;     // batimento com cesto aberto (s); sem posicao grava a cada 10 min

#include <LZ/LZPanelM2Host.mqh>   // adiciona o menu "PAINEL LZ (MODELO 2)"
CLZM2Host gUi;

//--- Variáveis Globais
int handleFast, handleSlow, handleTrend;
double emaFast[], emaSlow[], emaTrend[];

//--- Estado da telemetria CSV (somente observacao; nao influencia as decisoes)
#define CSV_SCHEMA   "1.0"
#define CSV_EA_NAME  "EMA_Martingale"
#define CSV_EA_VER   "1.12"

string   gInstanceId     = "";
ulong    gEventSeq       = 0;
ulong    gTradeSeq       = 0;
datetime gInitTime       = 0;
datetime gLastHeartbeat  = 0;
string   gLastState      = "";
int      gCsvErrors      = 0;
bool     gNewsBlocked    = false;
int      gLastLegs       = 0;        // ultimo numero de pernas visto em OnTick
uint     gOrderT0        = 0;        // GetTickCount antes de enviar ordem (latencia)

bool     gBasketOpen     = false;
long     gBasketId       = 0;        // hora (servidor, epoch) da primeira perna do cesto
datetime gBasketOpenTime = 0;
string   gBasketDir      = "";
double   gBasketMinFloat = 0.0;      // pior flutuante (liquido + swap) observado no cesto
int      gBasketMaxLegs  = 0;
bool     gBasketPartial  = false;    // true se o EA foi recarregado com o cesto aberto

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

   //--- remove objetos do painel antigo (TAKEPROFIT_*), se sobraram no grafico
   ObjectsDeleteAll(0,"TAKEPROFIT_");

   gInitTime  = TimeTradeServer();
   gInstanceId = StringFormat("%I64d_%s_%I64u_%I64d",
                              AccountInfoInteger(ACCOUNT_LOGIN),
                              _Symbol,
                              InpMagicNumber,
                              (long)gInitTime);

   gUi.Init("EMA MARTINGALE", "v" + CSV_EA_VER, (long)InpMagicNumber, (long)InpMagicNumber);
   EventSetTimer(1);

   Csv_RecoverBasket();

   Csv_LogInit();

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

   Csv_Event("DEINIT","INFO",gLastState,"","","DEINIT",
             "reason=" + IntegerToString(reason));

   EventKillTimer();
   gUi.Destroy();
  }

//+------------------------------------------------------------------+
//| Timer: atualiza o painel e grava batimento                       |
//+------------------------------------------------------------------+
void OnTimer()
  {
   gUi.Refresh();
   Csv_Heartbeat();
  }

//+------------------------------------------------------------------+
//| Eventos do grafico: botoes do painel                             |
//+------------------------------------------------------------------+
void OnChartEvent(const int id,
                  const long &lparam,
                  const double &dparam,
                  const string &sparam)
  {
   gUi.OnChartEvent(id,sparam);
  }

//+------------------------------------------------------------------+
//| Transacoes: telemetria de entradas e saidas (somente leitura)    |
//+------------------------------------------------------------------+
void OnTradeTransaction(const MqlTradeTransaction &trans,
                        const MqlTradeRequest &request,
                        const MqlTradeResult &result)
  {
   Csv_OnTransaction(trans);
  }

//+------------------------------------------------------------------+
//| Tick Principal                                                   |
//+------------------------------------------------------------------+
void OnTick()
  {
   if(MQLInfoInteger(MQL_VISUAL_MODE))   // botoes do painel no tester visual
   {
      string lzc = gUi.TesterClick();
      long lzl = 0; double lzd = 0.0;
      if(lzc != "") OnChartEvent(CHARTEVENT_OBJECT_CLICK, lzl, lzd, lzc);
   }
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

   Csv_BasketTrack(total_pos);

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

   gNewsBlocked = news_blocked;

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

      //=====================================================
      // PAUSA DO PAINEL (bloqueia so a 1a ordem; cesto aberto
      // continua sendo gerenciado normalmente)
      //=====================================================
      if(gUi.Paused())
        {
         UpdateTakeProfitPanel(
            "PAUSADO",
            clrOrange,
            lucro_hoje,
            total_pos,
            false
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
         // TELEMETRIA: cruzamento detectado (PASS ou BLOCK)
         //==================================================
         if(crossUp || crossDn)
           {
            bool filterOk = (crossUp ? isUptrend : isDowntrend);

            Csv_Event(
               "SIGNAL",
               "INFO",
               "AGUARDANDO SINAL",
               (crossUp ? "BUY" : "SELL"),
               (filterOk ? "PASS" : "BLOCK"),
               (filterOk ? "CROSS_CONFIRMED" : "NO_TREND"),
               (filterOk ?
                "cruzamento EMA rapida/lenta com filtro EMA200 ok" :
                "cruzamento sem " + IntegerToString(minBarsAway) +
                " barras afastadas da EMA200")
            );
           }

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

            gOrderT0 = GetTickCount();
            bool sentOk = trade.Buy(
               NormalizeLot(InpInitialLot),
               _Symbol,
               ask,
               0,
               tp,
               "Buy Inicial"
            );
            Csv_OrderResult("BUY",ask,NormalizeLot(InpInitialLot),"Buy Inicial",sentOk);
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

            gOrderT0 = GetTickCount();
            bool sentOk = trade.Sell(
               NormalizeLot(InpInitialLot),
               _Symbol,
               bid,
               0,
               tp,
               "Sell Inicial"
            );
            Csv_OrderResult("SELL",bid,NormalizeLot(InpInitialLot),"Sell Inicial",sentOk);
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

            gOrderT0 = GetTickCount();
            bool sentOk = trade.Buy(
               newLot,
               _Symbol,
               ask,
               0,
               0,
               "Martingale Buy"
            );
            Csv_OrderResult("BUY",ask,newLot,"Martingale Buy",sentOk);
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

            gOrderT0 = GetTickCount();
            bool sentOk = trade.Sell(
               newLot,
               _Symbol,
               bid,
               0,
               0,
               "Martingale Sell"
            );
            Csv_OrderResult("SELL",bid,newLot,"Martingale Sell",sentOk);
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
//| PAINEL LZ MODELO 2 (a logica do EA nao depende dele)             |
//+------------------------------------------------------------------+
string PanelStatePt(const string s)
  {
   if(s == "META DIARIA ATINGIDA")  return "META BATIDA";
   if(s == "PAUSADO POR NOTICIA")   return "NOTICIA";
   if(s == "GERENCIANDO / NOTICIA") return "CESTO+NOTICIA";
   if(s == "AGUARDANDO SINAL")      return "AGUARDANDO";
   if(s == "COMPRA ABERTA")         return "COMPRADO";
   if(s == "VENDA ABERTA")          return "VENDIDO";
   if(s == "INICIALIZANDO")         return "INICIANDO";
   return s;
  }

string PanelReasonPt(const string s,const int legs)
  {
   if(s == "META DIARIA ATINGIDA")  return "Meta do dia batida | sem novas entradas";
   if(s == "PAUSADO POR NOTICIA")   return "Noticia de alto impacto | entradas travadas";
   if(s == "GERENCIANDO / NOTICIA") return "Cesto aberto | martingale travado por noticia";
   if(s == "AGUARDANDO SINAL")      return "Esperando cruzamento das EMAs com filtro EMA200";
   if(s == "COMPRA ABERTA" || s == "VENDA ABERTA")
      return IntegerToString(legs) + " perna(s) | alvo no preco medio do cesto";
   if(s == "PAUSADO")               return "Pausa do usuario | cesto aberto segue gerenciado";
   if(s == "INICIALIZANDO")         return "Carregando indicadores";
   return s;
  }

color PanelColor(const color c)
  {
   if(c == clrLime) return LZM1_PROFIT;
   if(c == clrGold) return LZM1_GOLD;
   if(c == clrRed)  return LZM1_LOSS;
   if(c == clrAqua) return LZM1_MUTED;
   return LZM1_WARN;
  }

string StateReasonCode(const string s)
  {
   if(s == "META DIARIA ATINGIDA")  return "DAILY_TARGET_REACHED";
   if(s == "PAUSADO POR NOTICIA")   return "NEWS_BLOCK";
   if(s == "GERENCIANDO / NOTICIA") return "NEWS_BLOCK_MARTINGALE";
   if(s == "PAUSADO")               return "USER_PAUSED";
   if(s == "AGUARDANDO SINAL")      return "WAIT_SIGNAL";
   if(s == "COMPRA ABERTA")         return "BASKET_BUY";
   if(s == "VENDA ABERTA")          return "BASKET_SELL";
   if(s == "INICIALIZANDO")         return "INIT";
   return "STATE";
  }

//+------------------------------------------------------------------+
//| Mantem o nome historico da funcao: agora alimenta o painel M2    |
//+------------------------------------------------------------------+
void UpdateTakeProfitPanel(
   string status_text,
   color status_color,
   double daily_profit,
   int total_positions,
   bool news_blocked
)
  {
   int    ptype = -1;
   double avg_price = 0, total_vol = 0, worst_price = 0, last_lot = 0;

   int legs =
      GetPositionsInfo(
         ptype,
         avg_price,
         total_vol,
         worst_price,
         last_lot
      );

   //--- transicao de estado -> CSV (um evento por mudanca)
   if(status_text != gLastState)
     {
      gLastState = status_text;

      Csv_Event(
         "STATE_CHANGE",
         "INFO",
         status_text,
         "",
         "",
         StateReasonCode(status_text),
         PanelReasonPt(status_text,legs)
      );
     }

   gUi.SetState(
      PanelStatePt(status_text),
      PanelColor(status_color),
      PanelReasonPt(status_text,legs)
   );

   gUi.BeginModule("EMA MARTINGALE");

   gUi.Row("Ativo",_Symbol);

   gUi.Row(
      "Pernas do cesto",
      IntegerToString(legs) + " / " + IntegerToString(InpMaxMartingale + 1),
      (legs > 1 ? LZM1_WARN : LZM1_TEXT)
   );

   gUi.Row(
      "Volume aberto",
      (legs > 0 ? DoubleToString(total_vol,2) + " lotes" : "-")
   );

   gUi.Row(
      "Preco medio",
      (legs > 0 ? DoubleToString(avg_price,_Digits) : "-")
   );

   gUi.Row(
      "Alvo do cesto",
      IntegerToString(legs <= 1 ? InpTakeProfit : InpBasketTP) + " pts"
   );

   gUi.Row(
      "Meta diaria",
      (InpDailyProfitTarget > 0 ?
       LZM1_Money(InpDailyProfitTarget,InpUiMoeda,false) :
       "DESATIVADA")
   );

   gUi.Row(
      "Stop loss",
      (InpStopMaxMartingale > 0 ?
       "so apos a " + IntegerToString(InpMaxMartingale + 1) + "a perna" :
       "SEM SL"),
      (InpStopMaxMartingale > 0 ? LZM1_TEXT : LZM1_WARN)
   );

   gUi.Row(
      "Noticias",
      (!InpUseNewsFilter ? "DESATIVADO" :
       (news_blocked ? "BLOQUEADO" : "LIBERADO")),
      (!InpUseNewsFilter ? LZM1_MUTED :
       (news_blocked ? LZM1_WARN : LZM1_PROFIT))
   );

   gUi.Refresh();
  }

//+------------------------------------------------------------------+
//| TELEMETRIA CSV  (schema 1.0)                                     |
//| Apenas observa: nunca altera ordens, lotes, alvos ou decisoes.   |
//| Arquivos (MQL5/Files/LZTrading/EMA_Martingale_<simbolo>/):       |
//|   events/  uma linha por evento (INIT, SIGNAL, ORDER_*, ...)     |
//|   trades/  uma linha por perna fechada                           |
//|   baskets/ uma linha por cesto concluido                         |
//+------------------------------------------------------------------+
#define CSV_EVENTS_HEADER "schema_version;timestamp_utc;server_time;local_time;ea_name;ea_version;symbol;timeframe;magic;instance_id;event_id;event_type;severity;state;signal;decision;reason_code;reason_detail;bid;ask;spread_points;balance;equity;free_margin;margin_level;daily_pnl;daily_target;position_count;position_direction;position_volume;position_price;position_sl;position_tp;position_profit;request_price;execution_price;requested_volume;executed_volume;slippage_points;retcode;retcode_description;order_id;deal_id;position_id;latency_ms;comment;ema_fast;ema_slow;ema_trend;basket_id;worst_price;next_grid_price;news_blocked;paused"

#define CSV_TRADES_HEADER "schema_version;trade_id;ea_name;ea_version;symbol;timeframe;magic;instance_id;basket_id;direction;entry_time;exit_time;duration_sec;volume;entry_price;exit_price;initial_sl;initial_tp;final_sl;final_tp;gross_profit;commission;swap;net_profit;risk_money;planned_rr;realized_r;mfe_price;mae_price;mfe_money;mae_money;exit_reason;setup;signal;regime;session;day_of_week;position_id;entry_deal_id;exit_deal_id;entry_comment;exit_comment;leg_type"

#define CSV_BASKETS_HEADER "schema_version;basket_id;ea_name;ea_version;symbol;timeframe;magic;instance_id;direction;open_time;close_time;duration_sec;legs;max_volume;gross_profit;commission;swap;net_profit;worst_floating_money;daily_pnl_after;result;stats_complete"

string Csv_Clean(string s)
  {
   StringReplace(s,";",",");
   StringReplace(s,"\r"," ");
   StringReplace(s,"\n"," ");
   StringReplace(s,"\""," ");
   return s;
  }

string Csv_Time(const datetime t)
  {
   if(t <= 0)
      return "";

   string s = TimeToString(t,TIME_DATE|TIME_SECONDS);
   StringReplace(s,".","-");
   return s;
  }

// preco: vazio quando 0 (ausente)
string Csv_Px(const double v)
  {
   return (v == 0.0 ? "" : DoubleToString(v,_Digits));
  }

string Csv_Tf()
  {
   string s = EnumToString((ENUM_TIMEFRAMES)Period());
   StringReplace(s,"PERIOD_","");
   return s;
  }

string Csv_Magic()
  {
   return StringFormat("%I64u",InpMagicNumber);
  }

void Csv_Put(string &c[],const string v)
  {
   int n = ArraySize(c);
   ArrayResize(c,n + 1);
   c[n] = Csv_Clean(v);
  }

string Csv_Join(const string &c[])
  {
   string r = "";

   for(int i = 0; i < ArraySize(c); i++)
     {
      if(i > 0)
         r += ";";

      r += c[i];
     }

   return r;
  }

string Csv_Path(const string kind)
  {
   MqlDateTime t;
   TimeToStruct(TimeTradeServer(),t);

   string base = "LZTrading\\" + CSV_EA_NAME + "_" + _Symbol;

   FolderCreate("LZTrading");
   FolderCreate(base);
   FolderCreate(base + "\\" + kind);

   return StringFormat(
             "%s\\%s\\%s_%s_%s_%04d-%02d.csv",
             base,
             kind,
             CSV_EA_NAME,
             _Symbol,
             kind,
             t.year,
             t.mon
          );
  }

bool Csv_Append(const string kind,const string header,const string &c[])
  {
   if(!InpCsvEnabled)
      return false;

   string cols[];

   int expected = StringSplit(header,(ushort)';',cols);

   if(expected != ArraySize(c))
     {
      gCsvErrors++;

      if(gCsvErrors <= 5)
         PrintFormat(
            "%s | CSV_SCHEMA_MISMATCH | kind=%s | cabecalho=%d | linha=%d",
            CSV_EA_NAME,
            kind,
            expected,
            ArraySize(c)
         );

      return false;
     }

   string fn = Csv_Path(kind);

   ResetLastError();

   int h = FileOpen(
              fn,
              FILE_READ | FILE_WRITE | FILE_TXT | FILE_ANSI |
              FILE_SHARE_READ | FILE_SHARE_WRITE
           );

   if(h == INVALID_HANDLE)
     {
      gCsvErrors++;

      if(gCsvErrors <= 5)
         PrintFormat(
            "%s | CSV_OPEN_FAIL | file=%s | err=%d",
            CSV_EA_NAME,
            fn,
            GetLastError()
         );

      return false;
     }

   if(FileSize(h) == 0)
      FileWriteString(h,header + "\r\n");
   else
      FileSeek(h,0,SEEK_END);

   FileWriteString(h,Csv_Join(c) + "\r\n");
   FileClose(h);

   return true;
  }

double Csv_DailyPnl()
  {
   static datetime t0 = 0;
   static double   v  = 0.0;

   datetime now = TimeCurrent();

   if(t0 == 0 || now - t0 >= 5)
     {
      v  = GetTodayProfit();
      t0 = now;
     }

   return v;
  }

double Csv_Floating()
  {
   double f = 0.0;

   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      if(PositionGetSymbol(i) != _Symbol)
         continue;

      if((ulong)PositionGetInteger(POSITION_MAGIC) != InpMagicNumber)
         continue;

      f += PositionGetDouble(POSITION_PROFIT) +
           PositionGetDouble(POSITION_SWAP);
     }

   return f;
  }

// agregado das posicoes do EA (todas as pernas dividem o mesmo TP)
void Csv_PosAgg(
   int &legs,
   string &dir,
   double &vol,
   double &avg,
   double &sl,
   double &tp,
   double &profit,
   double &worst
)
  {
   int    type = -1;
   double v = 0, w = 0, ll = 0, a = 0;

   legs = GetPositionsInfo(type,a,v,w,ll);

   vol   = v;
   avg   = a;
   worst = w;
   dir   = (legs == 0 ? "" : (type == POSITION_TYPE_BUY ? "BUY" : "SELL"));
   sl    = 0;
   tp    = 0;
   profit = 0;

   if(legs == 0)
      return;

   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      if(PositionGetSymbol(i) != _Symbol)
         continue;

      if((ulong)PositionGetInteger(POSITION_MAGIC) != InpMagicNumber)
         continue;

      profit += PositionGetDouble(POSITION_PROFIT) +
                PositionGetDouble(POSITION_SWAP);

      if(tp == 0)
         tp = PositionGetDouble(POSITION_TP);

      if(sl == 0)
         sl = PositionGetDouble(POSITION_SL);
     }
  }

//+------------------------------------------------------------------+
//| Evento completo                                                  |
//+------------------------------------------------------------------+
void Csv_EventFull(
   const string type,
   const string severity,
   const string state,
   const string signal,
   const string decision,
   const string code,
   const string detail,
   const uint   retcode,
   const string retdesc,
   const ulong  order,
   const ulong  deal,
   const ulong  posid,
   const double reqPrice,
   const double exePrice,
   const double reqVol,
   const double exeVol,
   const double slipPts,
   const long   latencyMs,
   const string comment
)
  {
   if(!InpCsvEnabled)
      return;

   gEventSeq++;

   double bid   = SymbolInfoDouble(_Symbol,SYMBOL_BID);
   double ask   = SymbolInfoDouble(_Symbol,SYMBOL_ASK);
   double point = SymbolInfoDouble(_Symbol,SYMBOL_POINT);

   int    legs = 0;
   string dir  = "";
   double vol = 0, avg = 0, sl = 0, tp = 0, flt = 0, worst = 0;

   Csv_PosAgg(legs,dir,vol,avg,sl,tp,flt,worst);

   double marginLevel = AccountInfoDouble(ACCOUNT_MARGIN_LEVEL);

   double nextGrid = 0;

   if(legs > 0 && dir == "BUY")
      nextGrid = worst - (InpGridDistance * point);

   if(legs > 0 && dir == "SELL")
      nextGrid = worst + (InpGridDistance * point);

   string c[];

   Csv_Put(c,CSV_SCHEMA);
   Csv_Put(c,Csv_Time(TimeGMT()));
   Csv_Put(c,Csv_Time(TimeTradeServer()));
   Csv_Put(c,Csv_Time(TimeLocal()));
   Csv_Put(c,CSV_EA_NAME);
   Csv_Put(c,CSV_EA_VER);
   Csv_Put(c,_Symbol);
   Csv_Put(c,Csv_Tf());
   Csv_Put(c,Csv_Magic());
   Csv_Put(c,gInstanceId);
   Csv_Put(c,StringFormat("%I64u",gEventSeq));
   Csv_Put(c,type);
   Csv_Put(c,severity);
   Csv_Put(c,state);
   Csv_Put(c,signal);
   Csv_Put(c,decision);
   Csv_Put(c,code);
   Csv_Put(c,detail);
   Csv_Put(c,DoubleToString(bid,_Digits));
   Csv_Put(c,DoubleToString(ask,_Digits));
   Csv_Put(c,(point > 0 ? DoubleToString((ask - bid) / point,0) : ""));
   Csv_Put(c,DoubleToString(AccountInfoDouble(ACCOUNT_BALANCE),2));
   Csv_Put(c,DoubleToString(AccountInfoDouble(ACCOUNT_EQUITY),2));
   Csv_Put(c,DoubleToString(AccountInfoDouble(ACCOUNT_MARGIN_FREE),2));
   Csv_Put(c,(legs > 0 && marginLevel > 0 ? DoubleToString(marginLevel,2) : ""));
   Csv_Put(c,DoubleToString(Csv_DailyPnl(),2));
   Csv_Put(c,(InpDailyProfitTarget > 0 ? DoubleToString(InpDailyProfitTarget,2) : ""));
   Csv_Put(c,IntegerToString(legs));
   Csv_Put(c,dir);
   Csv_Put(c,(vol > 0 ? DoubleToString(vol,2) : ""));
   Csv_Put(c,Csv_Px(avg));
   Csv_Put(c,Csv_Px(sl));
   Csv_Put(c,Csv_Px(tp));
   Csv_Put(c,(legs > 0 ? DoubleToString(flt,2) : ""));
   Csv_Put(c,Csv_Px(reqPrice));
   Csv_Put(c,Csv_Px(exePrice));
   Csv_Put(c,(reqVol > 0 ? DoubleToString(reqVol,2) : ""));
   Csv_Put(c,(exeVol > 0 ? DoubleToString(exeVol,2) : ""));
   Csv_Put(c,(slipPts != EMPTY_VALUE ? DoubleToString(slipPts,1) : ""));
   Csv_Put(c,(retcode > 0 ? IntegerToString((int)retcode) : ""));
   Csv_Put(c,retdesc);
   Csv_Put(c,(order > 0 ? StringFormat("%I64u",order) : ""));
   Csv_Put(c,(deal > 0 ? StringFormat("%I64u",deal) : ""));
   Csv_Put(c,(posid > 0 ? StringFormat("%I64u",posid) : ""));
   Csv_Put(c,(latencyMs >= 0 ? IntegerToString((int)latencyMs) : ""));
   Csv_Put(c,comment);
   Csv_Put(c,(ArraySize(emaFast)  > 1 ? DoubleToString(emaFast[1],_Digits)  : ""));
   Csv_Put(c,(ArraySize(emaSlow)  > 1 ? DoubleToString(emaSlow[1],_Digits)  : ""));
   Csv_Put(c,(ArraySize(emaTrend) > 1 ? DoubleToString(emaTrend[1],_Digits) : ""));
   Csv_Put(c,(gBasketOpen ? StringFormat("%I64d",gBasketId) : ""));
   Csv_Put(c,Csv_Px(worst));
   Csv_Put(c,Csv_Px(nextGrid));
   Csv_Put(c,(gNewsBlocked ? "true" : "false"));
   Csv_Put(c,(gUi.Paused() ? "true" : "false"));

   Csv_Append("events",CSV_EVENTS_HEADER,c);
  }

// atalho para eventos simples
void Csv_Event(
   const string type,
   const string severity,
   const string state,
   const string signal,
   const string decision,
   const string code,
   const string detail,
   const string comment = ""
)
  {
   Csv_EventFull(
      type,severity,state,signal,decision,code,detail,
      0,"",0,0,0,0.0,0.0,0.0,0.0,EMPTY_VALUE,-1,comment
   );
  }

//+------------------------------------------------------------------+
//| INIT com parametros efetivos e especificacao do simbolo          |
//+------------------------------------------------------------------+
void Csv_LogInit()
  {
   if(!InpCsvEnabled)
      return;

   string p = StringFormat(
      "lot=%.2f|mult=%.2f|grid_pts=%d|max_martingale=%d|ema=%d/%d/%d|min_bars_ema200=%d|tp_pts=%d|trail_pts=%d|basket_tp_pts=%d|stop_max_pts=%d|daily_target=%.2f|news=%s|news_min=%d/%d|news_imp=%d|magic=%I64u",
      InpInitialLot,
      InpMultiplier,
      InpGridDistance,
      InpMaxMartingale,
      InpFastEMA,
      InpSlowEMA,
      InpTrendEMA,
      InpMinBarsAwayEMA200,
      InpTakeProfit,
      InpTrailingStop,
      InpBasketTP,
      InpStopMaxMartingale,
      InpDailyProfitTarget,
      (InpUseNewsFilter ? "on" : "off"),
      InpMinutesBeforeNews,
      InpMinutesAfterNews,
      (int)InpMinNewsImportance,
      InpMagicNumber
   );

   string s = StringFormat(
      "digits=%d|point=%.10g|tick_size=%.10g|tick_value=%.5f|contract_size=%.2f|stops_level=%d|freeze_level=%d|vol_min=%.2f|vol_step=%.2f|vol_max=%.2f|margin_mode=%d|currency=%s|server=%s",
      (int)SymbolInfoInteger(_Symbol,SYMBOL_DIGITS),
      SymbolInfoDouble(_Symbol,SYMBOL_POINT),
      SymbolInfoDouble(_Symbol,SYMBOL_TRADE_TICK_SIZE),
      SymbolInfoDouble(_Symbol,SYMBOL_TRADE_TICK_VALUE),
      SymbolInfoDouble(_Symbol,SYMBOL_TRADE_CONTRACT_SIZE),
      (int)SymbolInfoInteger(_Symbol,SYMBOL_TRADE_STOPS_LEVEL),
      (int)SymbolInfoInteger(_Symbol,SYMBOL_TRADE_FREEZE_LEVEL),
      SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_MIN),
      SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_STEP),
      SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_MAX),
      (int)AccountInfoInteger(ACCOUNT_MARGIN_MODE),
      AccountInfoString(ACCOUNT_CURRENCY),
      AccountInfoString(ACCOUNT_SERVER)
   );

   Csv_Event(
      "INIT","INFO","INICIALIZANDO","","","INIT",
      p,
      s
   );
  }

//+------------------------------------------------------------------+
//| Batimento: so grava com cesto aberto (a cada N s) ou a cada 10   |
//| min sem posicao                                                  |
//+------------------------------------------------------------------+
void Csv_Heartbeat()
  {
   if(!InpCsvEnabled)
      return;

   int    type = -1;
   double a = 0, v = 0, w = 0, l = 0;

   int legs = GetPositionsInfo(type,a,v,w,l);

   int every = (legs > 0 ? MathMax(10,InpCsvHeartbeatSec) : 600);

   datetime now = TimeLocal();

   if(gLastHeartbeat != 0 && now - gLastHeartbeat < every)
      return;

   gLastHeartbeat = now;

   string sys = StringFormat(
      "connected=%s|algo_terminal=%s|algo_ea=%s|account_trade=%s|symbol_trade_mode=%d|uptime_sec=%d",
      ((bool)TerminalInfoInteger(TERMINAL_CONNECTED) ? "true" : "false"),
      ((bool)TerminalInfoInteger(TERMINAL_TRADE_ALLOWED) ? "true" : "false"),
      ((bool)MQLInfoInteger(MQL_TRADE_ALLOWED) ? "true" : "false"),
      ((bool)AccountInfoInteger(ACCOUNT_TRADE_ALLOWED) ? "true" : "false"),
      (int)SymbolInfoInteger(_Symbol,SYMBOL_TRADE_MODE),
      (int)(TimeTradeServer() - gInitTime)
   );

   Csv_Event(
      "HEARTBEAT","INFO",gLastState,"","","HEARTBEAT",
      "estado do cesto",
      sys
   );
  }

//+------------------------------------------------------------------+
//| Resultado do envio de ordem (apos trade.Buy/Sell)                |
//+------------------------------------------------------------------+
void Csv_OrderResult(
   const string dir,
   const double reqPrice,
   const double reqVol,
   const string cmt,
   const bool sentOk
)
  {
   if(!InpCsvEnabled)
      return;

   uint rc = trade.ResultRetcode();

   bool placed =
      (rc == TRADE_RETCODE_DONE ||
       rc == TRADE_RETCODE_PLACED ||
       rc == TRADE_RETCODE_DONE_PARTIAL);

   double exeP  = trade.ResultPrice();
   double exeV  = trade.ResultVolume();
   double point = SymbolInfoDouble(_Symbol,SYMBOL_POINT);

   double slip = EMPTY_VALUE;

   // positivo = pior para o EA (compra executou acima / venda abaixo do pedido)
   if(placed && exeP > 0 && point > 0)
      slip = (dir == "BUY" ? exeP - reqPrice : reqPrice - exeP) / point;

   long lat = (long)(GetTickCount() - gOrderT0);

   Csv_EventFull(
      (placed ? "ORDER_PLACED" : "ORDER_REJECTED"),
      (placed ? "INFO" : "ERROR"),
      gLastState,
      dir,
      (placed ? "PASS" : "FAIL"),
      (placed ? "ORDER_OK" : "BROKER_REJECT"),
      cmt,
      rc,
      trade.ResultRetcodeDescription(),
      trade.ResultOrder(),
      trade.ResultDeal(),
      0,
      reqPrice,
      (placed ? exeP : 0.0),
      reqVol,
      (placed ? exeV : 0.0),
      slip,
      lat,
      (sentOk ? "" : "sent=false")
   );
  }

//+------------------------------------------------------------------+
//| Limita repeticoes (trailing a cada tick e erros repetidos)       |
//+------------------------------------------------------------------+
bool Csv_Throttle(const ulong key,const int seconds,int &suppressed)
  {
   static ulong    keys[32];
   static datetime times[32];
   static int      sup[32];
   static int      rr = 0;

   datetime now = TimeLocal();

   for(int i = 0; i < 32; i++)
     {
      if(keys[i] != key)
         continue;

      if(now - times[i] < seconds)
        {
         sup[i]++;
         return false;
        }

      suppressed = sup[i];
      sup[i]     = 0;
      times[i]   = now;
      return true;
     }

   keys[rr]  = key;
   times[rr] = now;
   sup[rr]   = 0;
   rr = (rr + 1) % 32;

   suppressed = 0;
   return true;
  }

//+------------------------------------------------------------------+
//| Resultado de PositionModify                                      |
//+------------------------------------------------------------------+
void Csv_ModifyResult(
   const ulong  ticket,
   const double oldSl,
   const double newSl,
   const double oldTp,
   const double newTp,
   const bool   ok,
   const string why
)
  {
   if(!InpCsvEnabled)
      return;

   uint rc = trade.ResultRetcode();

   int suppressed = 0;

   // trailing mexe quase a cada tick: 1 linha / 15 s por posicao;
   // falhas repetidas: 1 linha / 60 s por posicao e codigo
   if(!ok)
     {
      if(!Csv_Throttle(ticket * 100000 + rc % 100000,60,suppressed))
         return;
     }
   else if(why == "TRAIL")
     {
      if(!Csv_Throttle(ticket,15,suppressed))
         return;
     }

   string detail = StringFormat(
      "mode=%s|old_sl=%s|new_sl=%s|old_tp=%s|new_tp=%s|trail_pts=%d",
      why,
      (oldSl == 0 ? "" : DoubleToString(oldSl,_Digits)),
      (newSl == 0 ? "" : DoubleToString(newSl,_Digits)),
      (oldTp == 0 ? "" : DoubleToString(oldTp,_Digits)),
      (newTp == 0 ? "" : DoubleToString(newTp,_Digits)),
      InpTrailingStop
   );

   Csv_EventFull(
      "POSITION_MODIFY",
      (ok ? "INFO" : "WARNING"),
      gLastState,
      "",
      "",
      (ok ? why : "MODIFY_FAILED"),
      detail,
      rc,
      trade.ResultRetcodeDescription(),
      0,
      0,
      ticket,
      0.0,
      0.0,
      0.0,
      0.0,
      EMPTY_VALUE,
      -1,
      (suppressed > 0 ? "suppressed=" + IntegerToString(suppressed) : "")
   );
  }

//+------------------------------------------------------------------+
//| Cesto: reconstroi apos recarga e acompanha pior flutuante        |
//+------------------------------------------------------------------+
void Csv_RecoverBasket(const bool partial = true)
  {
   int    type = -1;
   double a = 0, v = 0, w = 0, l = 0;

   int n = GetPositionsInfo(type,a,v,w,l);

   gBasketOpen = false;

   if(n <= 0)
      return;

   datetime first = 0;

   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      if(PositionGetSymbol(i) != _Symbol)
         continue;

      if((ulong)PositionGetInteger(POSITION_MAGIC) != InpMagicNumber)
         continue;

      datetime t = (datetime)PositionGetInteger(POSITION_TIME);

      if(first == 0 || t < first)
         first = t;
     }

   gBasketOpen     = true;
   gBasketId       = (long)first;
   gBasketOpenTime = first;
   gBasketDir      = (type == POSITION_TYPE_BUY ? "BUY" : "SELL");
   gBasketMinFloat = Csv_Floating();
   gBasketMaxLegs  = n;
   gBasketPartial  = partial;
  }

void Csv_BasketTrack(const int legs)
  {
   gLastLegs = legs;

   if(!InpCsvEnabled)
      return;

   if(legs > 0)
     {
      if(!gBasketOpen)
        {
         Csv_RecoverBasket(false);

         // cesto ja antigo (>10 s) sem evento de entrada = veio de antes
         if(gBasketOpen && TimeTradeServer() - gBasketOpenTime > 10)
            gBasketPartial = true;
        }

      if(legs > gBasketMaxLegs)
         gBasketMaxLegs = legs;

      double f = Csv_Floating();

      if(f < gBasketMinFloat)
         gBasketMinFloat = f;

      return;
     }

   if(gBasketOpen)
      Csv_FlushBasket();
  }

void Csv_FlushBasket()
  {
   static datetime lastTry = 0;
   static int      tries   = 0;

   datetime nowL = TimeLocal();

   if(nowL == lastTry)
      return;

   lastTry = nowL;

   if(!HistorySelect(gBasketOpenTime - 5,TimeCurrent() + 60))
      return;

   int      total  = HistoryDealsTotal();
   double   gross  = 0, com = 0, swp = 0, vol = 0;
   int      legs   = 0, outs = 0;
   datetime lastOut = 0;

   for(int i = 0; i < total; i++)
     {
      ulong tk = HistoryDealGetTicket(i);

      if(tk == 0)
         continue;

      if(HistoryDealGetString(tk,DEAL_SYMBOL) != _Symbol)
         continue;

      if((ulong)HistoryDealGetInteger(tk,DEAL_MAGIC) != InpMagicNumber)
         continue;

      ENUM_DEAL_TYPE dt = (ENUM_DEAL_TYPE)HistoryDealGetInteger(tk,DEAL_TYPE);

      if(dt != DEAL_TYPE_BUY && dt != DEAL_TYPE_SELL)
         continue;

      datetime tm = (datetime)HistoryDealGetInteger(tk,DEAL_TIME);

      if(tm < gBasketOpenTime)
         continue;

      ENUM_DEAL_ENTRY en = (ENUM_DEAL_ENTRY)HistoryDealGetInteger(tk,DEAL_ENTRY);

      com += HistoryDealGetDouble(tk,DEAL_COMMISSION) +
             HistoryDealGetDouble(tk,DEAL_FEE);

      if(en == DEAL_ENTRY_IN)
        {
         legs++;
         vol += HistoryDealGetDouble(tk,DEAL_VOLUME);
        }
      else
        {
         outs++;
         gross += HistoryDealGetDouble(tk,DEAL_PROFIT);
         swp   += HistoryDealGetDouble(tk,DEAL_SWAP);

         if(tm > lastOut)
            lastOut = tm;
        }
     }

   if(outs == 0)
     {
      tries++;

      // historico nunca trouxe a saida: aborta para nao repetir para sempre
      if(tries >= 30)
        {
         tries = 0;
         gBasketOpen = false;

         Csv_Event(
            "WARNING","WARNING",gLastState,"","","BASKET_NO_EXIT_DEAL",
            "cesto zerou mas o historico nao trouxe deals de saida"
         );
        }

      return;
     }

   tries = 0;

   double net = gross + com + swp;

   string c[];

   Csv_Put(c,CSV_SCHEMA);
   Csv_Put(c,StringFormat("%I64d",gBasketId));
   Csv_Put(c,CSV_EA_NAME);
   Csv_Put(c,CSV_EA_VER);
   Csv_Put(c,_Symbol);
   Csv_Put(c,Csv_Tf());
   Csv_Put(c,Csv_Magic());
   Csv_Put(c,gInstanceId);
   Csv_Put(c,gBasketDir);
   Csv_Put(c,Csv_Time(gBasketOpenTime));
   Csv_Put(c,Csv_Time(lastOut));
   Csv_Put(c,IntegerToString((int)(lastOut - gBasketOpenTime)));
   Csv_Put(c,IntegerToString(legs));
   Csv_Put(c,DoubleToString(vol,2));
   Csv_Put(c,DoubleToString(gross,2));
   Csv_Put(c,DoubleToString(com,2));
   Csv_Put(c,DoubleToString(swp,2));
   Csv_Put(c,DoubleToString(net,2));
   Csv_Put(c,DoubleToString(gBasketMinFloat,2));
   Csv_Put(c,DoubleToString(GetTodayProfit(),2));
   Csv_Put(c,(net > 0 ? "WIN" : (net < 0 ? "LOSS" : "FLAT")));
   Csv_Put(c,(gBasketPartial ? "false" : "true"));

   Csv_Append("baskets",CSV_BASKETS_HEADER,c);

   Csv_Event(
      "BASKET_CLOSE",
      "INFO",
      gLastState,
      gBasketDir,
      "",
      (net >= 0 ? "BASKET_WIN" : "BASKET_LOSS"),
      StringFormat(
         "legs=%d|volume=%.2f|net=%.2f|worst_floating=%.2f|duration_sec=%d",
         legs,
         vol,
         net,
         gBasketMinFloat,
         (int)(lastOut - gBasketOpenTime)
      )
   );

   gBasketOpen     = false;
   gBasketMinFloat = 0.0;
   gBasketMaxLegs  = 0;
   gBasketPartial  = false;
  }

//+------------------------------------------------------------------+
//| Transacoes: entrada e saida de cada perna                        |
//+------------------------------------------------------------------+
void Csv_OnTransaction(const MqlTradeTransaction &trans)
  {
   if(!InpCsvEnabled)
      return;

   if(trans.type != TRADE_TRANSACTION_DEAL_ADD)
      return;

   ulong deal = trans.deal;

   if(deal == 0)
      return;

   if(!HistoryDealSelect(deal))
     {
      HistorySelect(TimeCurrent() - 3 * 86400,TimeCurrent() + 60);

      if(!HistoryDealSelect(deal))
         return;
     }

   if(HistoryDealGetString(deal,DEAL_SYMBOL) != _Symbol)
      return;

   if((ulong)HistoryDealGetInteger(deal,DEAL_MAGIC) != InpMagicNumber)
      return;

   ENUM_DEAL_TYPE dt = (ENUM_DEAL_TYPE)HistoryDealGetInteger(deal,DEAL_TYPE);

   if(dt != DEAL_TYPE_BUY && dt != DEAL_TYPE_SELL)
      return;

   ENUM_DEAL_ENTRY en = (ENUM_DEAL_ENTRY)HistoryDealGetInteger(deal,DEAL_ENTRY);

   if(en == DEAL_ENTRY_IN)
      Csv_OnEntryDeal(deal);
   else
      Csv_OnExitDeal(deal);
  }

void Csv_OnEntryDeal(const ulong deal)
  {
   ulong    posid = (ulong)HistoryDealGetInteger(deal,DEAL_POSITION_ID);
   ulong    ord   = (ulong)HistoryDealGetInteger(deal,DEAL_ORDER);
   double   price = HistoryDealGetDouble(deal,DEAL_PRICE);
   double   vol   = HistoryDealGetDouble(deal,DEAL_VOLUME);
   datetime tm    = (datetime)HistoryDealGetInteger(deal,DEAL_TIME);
   string   cmt   = HistoryDealGetString(deal,DEAL_COMMENT);

   ENUM_DEAL_TYPE dt = (ENUM_DEAL_TYPE)HistoryDealGetInteger(deal,DEAL_TYPE);

   string dir = (dt == DEAL_TYPE_BUY ? "BUY" : "SELL");

   if(!gBasketOpen)
     {
      gBasketOpen     = true;
      gBasketId       = (long)tm;
      gBasketOpenTime = tm;
      gBasketDir      = dir;
      gBasketMinFloat = 0.0;
      gBasketMaxLegs  = 0;
      gBasketPartial  = false;
     }

   bool mart = (StringFind(cmt,"Martingale") >= 0);

   Csv_EventFull(
      "POSITION_OPEN",
      "INFO",
      gLastState,
      dir,
      "",
      (mart ? "LEG_MARTINGALE" : "LEG_INITIAL"),
      (mart ? "perna martingale" : "entrada inicial"),
      0,
      "",
      ord,
      deal,
      posid,
      0.0,
      price,
      0.0,
      vol,
      EMPTY_VALUE,
      -1,
      cmt
   );
  }

string Csv_ExitReason(const ENUM_DEAL_REASON r)
  {
   switch(r)
     {
      case DEAL_REASON_TP:
         return "TP";

      case DEAL_REASON_SL:
         // o EA so usa SL como trailing da 1a perna ou como stop final do cesto
         return (gLastLegs <= 1 ? "TRAIL" : "SL");

      case DEAL_REASON_SO:
         return "EMERGENCY";

      case DEAL_REASON_CLIENT:
      case DEAL_REASON_MOBILE:
      case DEAL_REASON_WEB:
      case DEAL_REASON_EXPERT:
         return "MANUAL";
     }

   return "UNKNOWN";
  }

void Csv_OnExitDeal(const ulong deal)
  {
   // --- le tudo da saida ANTES de trocar a selecao do historico
   ulong    posid   = (ulong)HistoryDealGetInteger(deal,DEAL_POSITION_ID);
   double   outPx   = HistoryDealGetDouble(deal,DEAL_PRICE);
   double   outVol  = HistoryDealGetDouble(deal,DEAL_VOLUME);
   double   gross   = HistoryDealGetDouble(deal,DEAL_PROFIT);
   double   comOut  = HistoryDealGetDouble(deal,DEAL_COMMISSION) +
                      HistoryDealGetDouble(deal,DEAL_FEE);
   double   swp     = HistoryDealGetDouble(deal,DEAL_SWAP);
   double   finSl   = HistoryDealGetDouble(deal,DEAL_SL);
   double   finTp   = HistoryDealGetDouble(deal,DEAL_TP);
   datetime outTime = (datetime)HistoryDealGetInteger(deal,DEAL_TIME);
   string   outCmt  = HistoryDealGetString(deal,DEAL_COMMENT);

   ENUM_DEAL_TYPE   dt  = (ENUM_DEAL_TYPE)HistoryDealGetInteger(deal,DEAL_TYPE);
   ENUM_DEAL_REASON rsn = (ENUM_DEAL_REASON)HistoryDealGetInteger(deal,DEAL_REASON);

   // deal de venda fecha posicao de compra e vice-versa
   string dir = (dt == DEAL_TYPE_SELL ? "BUY" : "SELL");

   // --- entradas da posicao
   double   inPxW = 0, inVol = 0, inCom = 0, inSl = 0, inTp = 0;
   datetime inTime = 0;
   ulong    inDeal = 0;
   string   inCmt  = "";

   if(HistorySelectByPosition(posid))
     {
      int n = HistoryDealsTotal();

      for(int i = 0; i < n; i++)
        {
         ulong tk = HistoryDealGetTicket(i);

         if(tk == 0)
            continue;

         if((ENUM_DEAL_ENTRY)HistoryDealGetInteger(tk,DEAL_ENTRY) != DEAL_ENTRY_IN)
            continue;

         double v = HistoryDealGetDouble(tk,DEAL_VOLUME);

         inVol  += v;
         inPxW  += HistoryDealGetDouble(tk,DEAL_PRICE) * v;
         inCom  += HistoryDealGetDouble(tk,DEAL_COMMISSION) +
                   HistoryDealGetDouble(tk,DEAL_FEE);

         if(inDeal == 0)
           {
            inDeal = tk;
            inTime = (datetime)HistoryDealGetInteger(tk,DEAL_TIME);
            inCmt  = HistoryDealGetString(tk,DEAL_COMMENT);
            inSl   = HistoryDealGetDouble(tk,DEAL_SL);
            inTp   = HistoryDealGetDouble(tk,DEAL_TP);
           }
        }
     }

   double inPx = (inVol > 0 ? inPxW / inVol : 0.0);

   // comissao de entrada rateada pelo volume que saiu agora
   double comIn = (inVol > 0 ? inCom * MathMin(1.0,outVol / inVol) : 0.0);

   double commission = comOut + comIn;
   double net        = gross + swp + commission;

   string reason = Csv_ExitReason(rsn);
   string leg    = (StringFind(inCmt,"Martingale") >= 0 ? "MARTINGALE" : "INITIAL");

   MqlDateTime dts;
   TimeToStruct(outTime,dts);

   string c[];

   Csv_Put(c,CSV_SCHEMA);
   Csv_Put(c,StringFormat("P%I64u_D%I64u",posid,deal));
   Csv_Put(c,CSV_EA_NAME);
   Csv_Put(c,CSV_EA_VER);
   Csv_Put(c,_Symbol);
   Csv_Put(c,Csv_Tf());
   Csv_Put(c,Csv_Magic());
   Csv_Put(c,gInstanceId);
   Csv_Put(c,(gBasketId != 0 ? StringFormat("%I64d",gBasketId) : ""));
   Csv_Put(c,dir);
   Csv_Put(c,Csv_Time(inTime));
   Csv_Put(c,Csv_Time(outTime));
   Csv_Put(c,(inTime > 0 ? IntegerToString((int)(outTime - inTime)) : ""));
   Csv_Put(c,DoubleToString(outVol,2));
   Csv_Put(c,Csv_Px(inPx));
   Csv_Put(c,Csv_Px(outPx));
   Csv_Put(c,Csv_Px(inSl));
   Csv_Put(c,Csv_Px(inTp));
   Csv_Put(c,Csv_Px(finSl));
   Csv_Put(c,Csv_Px(finTp));
   Csv_Put(c,DoubleToString(gross,2));
   Csv_Put(c,DoubleToString(commission,2));
   Csv_Put(c,DoubleToString(swp,2));
   Csv_Put(c,DoubleToString(net,2));
   Csv_Put(c,"");   // risk_money: EA sem stop inicial
   Csv_Put(c,"");   // planned_rr
   Csv_Put(c,"");   // realized_r
   Csv_Put(c,"");   // mfe_price
   Csv_Put(c,"");   // mae_price
   Csv_Put(c,"");   // mfe_money
   Csv_Put(c,"");   // mae_money
   Csv_Put(c,reason);
   Csv_Put(c,"EMA_CROSS_MARTINGALE");
   Csv_Put(c,dir);
   Csv_Put(c,"");   // regime
   Csv_Put(c,"");   // session
   Csv_Put(c,IntegerToString(dts.day_of_week));
   Csv_Put(c,StringFormat("%I64u",posid));
   Csv_Put(c,(inDeal > 0 ? StringFormat("%I64u",inDeal) : ""));
   Csv_Put(c,StringFormat("%I64u",deal));
   Csv_Put(c,inCmt);
   Csv_Put(c,outCmt);
   Csv_Put(c,leg);

   Csv_Append("trades",CSV_TRADES_HEADER,c);

   Csv_EventFull(
      "POSITION_CLOSE",
      "INFO",
      gLastState,
      dir,
      "",
      reason,
      StringFormat("net=%.2f|gross=%.2f|commission=%.2f|swap=%.2f|leg=%s",
                   net,gross,commission,swp,leg),
      0,
      "",
      0,
      deal,
      posid,
      0.0,
      outPx,
      0.0,
      outVol,
      EMPTY_VALUE,
      -1,
      outCmt
   );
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
            bool modOk = trade.PositionModify(
               ticket,
               new_sl,
               target_tp
            );

            Csv_ModifyResult(
               ticket,
               current_sl,
               new_sl,
               current_tp,
               target_tp,
               modOk,
               "BASKET_TP"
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
                  double tpNow =
                     PositionGetDouble(
                        POSITION_TP
                     );

                  bool modOk = trade.PositionModify(
                     ticket,
                     new_sl,
                     tpNow
                  );

                  Csv_ModifyResult(
                     ticket,
                     current_sl,
                     new_sl,
                     tpNow,
                     tpNow,
                     modOk,
                     "TRAIL"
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
                  double tpNow =
                     PositionGetDouble(
                        POSITION_TP
                     );

                  bool modOk = trade.PositionModify(
                     ticket,
                     new_sl,
                     tpNow
                  );

                  Csv_ModifyResult(
                     ticket,
                     current_sl,
                     new_sl,
                     tpNow,
                     tpNow,
                     modOk,
                     "TRAIL"
                  );
                 }
              }
           }
        }
     }
  }

//+------------------------------------------------------------------+