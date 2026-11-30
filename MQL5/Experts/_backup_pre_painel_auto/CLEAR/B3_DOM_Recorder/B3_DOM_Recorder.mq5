//+------------------------------------------------------------------+
//|                                            B3_DOM_Recorder.mq5    |
//|  Utilitario de captura online de DOM (MarketBook) e ticks para   |
//|  pesquisa e replay no Strategy Tester do produto B3_OFI_HFT.     |
//|  NAO envia ordens. Especificacao: 03_B3_DOM_CAPTURE_REPLAY.md    |
//+------------------------------------------------------------------+
#property copyright "LZ Trading"
#property version   "1.00"
#property strict
#property description "Coletor de DOM/ticks B3 para replay deterministico. Nao opera."

#define B3DOM_SCHEMA_VERSION 100  // v1.00 - mudanca incompativel exige novo valor

//=== 01 | IDENTIFICACAO ===============================================
input group "====== 01 | IDENTIFICACAO ======"
input string InpCaptureId      = "";     // Id da captura (vazio = gerado automaticamente)
input string InpOutputSubfolder= "B3_DOM_Recorder"; // Subpasta em MQL5\Files

//=== 02 | CAPTURA ======================================================
input group "====== 02 | CAPTURA ======"
input int    InpDomLevelsWanted  = 5;     // Niveis de DOM desejados por lado (informativo)
input int    InpTickBufferSize   = 8000;  // Capacidade do buffer circular de ticks
input int    InpBookBufferSize   = 8000;  // Capacidade do buffer circular de eventos de book
input int    InpTimerPeriodMs    = 200;   // Periodo do OnTimer (flush), em ms
input bool   InpRotateDaily      = true;  // Fechar e abrir novo arquivo a cada dia de servidor

//=== 13 | TELEMETRIA / DIAGNOSTICO ====================================
input group "====== 13 | TELEMETRIA / DIAGNOSTICO ======"
input bool   InpVerboseInit      = true;  // Log detalhado no INIT
input bool   InpPrintPeriodicStatus = true; // Imprime status no log a cada flush com overflow/gap

//--- tipos de evento de controle ---------------------------------------
enum ENUM_CTRL_EVENT
  {
   CTRL_START,
   CTRL_STOP,
   CTRL_FLUSH,
   CTRL_GAP,
   CTRL_SESSION_CHANGE,
   CTRL_SYMBOL_CHANGE,
   CTRL_BUFFER_OVERFLOW
  };

//--- linha bufferizada de tick ------------------------------------------
struct STickRow
  {
   ulong  sequence_id;
   long   time_msc;
   double bid;
   double ask;
   double last;
   long   volume;
   double volume_real;
   int    flags;
   string tick_source;    // EXPLICIT_FLAG / QUOTE_RULE / UNKNOWN
  };

//--- linha bufferizada de nivel de book ---------------------------------
struct SBookRow
  {
   ulong  sequence_id;
   long   receive_time_msc;
   int    level;
   string side;           // BID / ASK
   double price;
   double volume;
   double volume_real;
   long   book_hash;
   string quality_flags;
  };

//--- estado global -------------------------------------------------------
string   g_symbol;
string   g_capture_id;
ulong    g_sequence        = 0;
long     g_last_tick_msc   = 0;
bool     g_have_last_tick  = false;
MqlTick  g_last_tick;

STickRow g_tick_buf[];
int      g_tick_head = 0;         // proxima posicao livre
SBookRow g_book_buf[];
int      g_book_head = 0;

ulong    g_dropped_ticks   = 0;
ulong    g_dropped_book    = 0;
ulong    g_total_ticks     = 0;
ulong    g_total_book      = 0;
ulong    g_duplicate_book  = 0;
int      g_dom_levels_observed_max = 0;
bool     g_dom_subscription_ok = false;
bool     g_tick_flag_buy_sell_seen = false;
long     g_last_book_hash  = 0;

int      g_file_ticks   = INVALID_HANDLE;
int      g_file_book    = INVALID_HANDLE;
int      g_file_control = INVALID_HANDLE;
int      g_file_meta    = INVALID_HANDLE;

datetime g_current_server_day = 0;
string   g_base_path = "";

//+------------------------------------------------------------------+
//| Utilitarios                                                      |
//+------------------------------------------------------------------+
string MakeCaptureId()
  {
   if(InpCaptureId != "")
      return InpCaptureId;
   return StringFormat("%s_%s_%I64d", g_symbol, (string)AccountInfoInteger(ACCOUNT_LOGIN), (long)TimeTradeServer());
  }

string DayTag(datetime t)
  {
   MqlDateTime dt;
   TimeToStruct(t, dt);
   return StringFormat("%04d%02d%02d", dt.year, dt.mon, dt.day);
  }

long ApproxTimeMsc()
  {
   // Limitacao documentada: o terminal nao expoe epoch em ms diretamente para
   // o instante de leitura do book. Combina o segundo do servidor (TimeTradeServer)
   // com o contador local de ms (GetTickCount) apenas para granularidade sub-segundo,
   // sem pretender ser um timestamp de rede preciso.
   return (long)TimeTradeServer() * 1000 + (long)(GetTickCount() % 1000);
  }

//+------------------------------------------------------------------+
//| Abertura/rotacao de arquivos                                     |
//+------------------------------------------------------------------+
bool OpenFiles()
  {
   string day = DayTag(TimeTradeServer());
   g_base_path = StringFormat("%s\\%s_%s_%s", InpOutputSubfolder, g_capture_id, g_symbol, day);

   g_file_ticks = FileOpen(g_base_path + "_ticks.csv", FILE_WRITE|FILE_CSV|FILE_ANSI|FILE_COMMON, ',');
   g_file_book  = FileOpen(g_base_path + "_book.csv",  FILE_WRITE|FILE_CSV|FILE_ANSI|FILE_COMMON, ',');
   g_file_control = FileOpen(g_base_path + "_control.csv", FILE_WRITE|FILE_CSV|FILE_ANSI|FILE_COMMON, ',');
   g_file_meta  = FileOpen(g_base_path + "_meta.csv",  FILE_WRITE|FILE_CSV|FILE_ANSI|FILE_COMMON, ',');

   if(g_file_ticks==INVALID_HANDLE || g_file_book==INVALID_HANDLE ||
      g_file_control==INVALID_HANDLE || g_file_meta==INVALID_HANDLE)
     {
      Print("B3_DOM_Recorder: falha ao abrir arquivos de captura em ", g_base_path, " erro=", GetLastError());
      return false;
     }

   FileWrite(g_file_ticks, "capture_id","sequence_id","event_type","time_msc","bid","ask","last",
             "volume","volume_real","flags","tick_source","quality_flags");
   FileWrite(g_file_book, "capture_id","sequence_id","event_type","receive_time_msc","level","side",
             "price","volume","volume_real","book_hash","quality_flags");
   FileWrite(g_file_control, "capture_id","sequence_id","event_type","time_msc","counter_a","counter_b","detail");
   FileWrite(g_file_meta, "field","value");

   FileFlush(g_file_ticks);
   FileFlush(g_file_book);
   FileFlush(g_file_control);

   g_current_server_day = TimeTradeServer();
   return true;
  }

void CloseFiles()
  {
   if(g_file_ticks!=INVALID_HANDLE)   { FileFlush(g_file_ticks);   FileClose(g_file_ticks);   g_file_ticks=INVALID_HANDLE; }
   if(g_file_book!=INVALID_HANDLE)    { FileFlush(g_file_book);    FileClose(g_file_book);    g_file_book=INVALID_HANDLE; }
   if(g_file_control!=INVALID_HANDLE) { FileFlush(g_file_control); FileClose(g_file_control); g_file_control=INVALID_HANDLE; }
   if(g_file_meta!=INVALID_HANDLE)    { FileFlush(g_file_meta);    FileClose(g_file_meta);    g_file_meta=INVALID_HANDLE; }
  }

void WriteMetaRow(const string field, const string value)
  {
   if(g_file_meta!=INVALID_HANDLE)
      FileWrite(g_file_meta, field, value);
  }

void WriteInitialMeta()
  {
   WriteMetaRow("schema_version", (string)B3DOM_SCHEMA_VERSION);
   WriteMetaRow("capture_id", g_capture_id);
   WriteMetaRow("broker_server", AccountInfoString(ACCOUNT_SERVER));
   WriteMetaRow("symbol", g_symbol);
   WriteMetaRow("date_server", TimeToString(TimeTradeServer(), TIME_DATE));
   WriteMetaRow("timezone_server", "servidor (nao convertido)");
   WriteMetaRow("tick_size", DoubleToString(SymbolInfoDouble(g_symbol, SYMBOL_TRADE_TICK_SIZE), 8));
   WriteMetaRow("digits", (string)(int)SymbolInfoInteger(g_symbol, SYMBOL_DIGITS));
   WriteMetaRow("volume_min", DoubleToString(SymbolInfoDouble(g_symbol, SYMBOL_VOLUME_MIN), 4));
   WriteMetaRow("volume_step", DoubleToString(SymbolInfoDouble(g_symbol, SYMBOL_VOLUME_STEP), 4));
   WriteMetaRow("dom_levels_wanted", (string)InpDomLevelsWanted);
   WriteMetaRow("terminal_build", (string)(int)TerminalInfoInteger(TERMINAL_BUILD));
   WriteMetaRow("ea_version", "1.00");
   FileFlush(g_file_meta);
  }

void WriteFinalQualityReport()
  {
   WriteMetaRow("total_ticks", (string)g_total_ticks);
   WriteMetaRow("total_book_events", (string)g_total_book);
   WriteMetaRow("dropped_ticks", (string)g_dropped_ticks);
   WriteMetaRow("dropped_book_events", (string)g_dropped_book);
   WriteMetaRow("duplicate_book_snapshots", (string)g_duplicate_book);
   WriteMetaRow("dom_subscription_ok", g_dom_subscription_ok ? "true" : "false");
   WriteMetaRow("dom_levels_observed_max", (string)g_dom_levels_observed_max);
   WriteMetaRow("tick_flag_buy_sell_seen", g_tick_flag_buy_sell_seen ? "true" : "false");
   //--- classificacao de qualidade (03_B3_DOM_CAPTURE_REPLAY.md §7) ---
   string grade = "A";
   if(g_dropped_ticks>0 || g_dropped_book>0)
      grade = (g_dropped_book > g_total_book/20 || g_dropped_ticks > g_total_ticks/20) ? "INVALID" : "B";
   if(!g_dom_subscription_ok)
      grade = "C";
   WriteMetaRow("session_quality_grade", grade);
   FileFlush(g_file_meta);
  }

//+------------------------------------------------------------------+
//| Buffers circulares                                                |
//+------------------------------------------------------------------+
void PushTickRow(const STickRow &row)
  {
   int cap = ArraySize(g_tick_buf);
   if(g_tick_head >= cap)
     {
      g_dropped_ticks++;
      LogGap("TICK_BUFFER_OVERFLOW", (long)g_dropped_ticks, 0, "buffer de ticks saturado, evento descartado");
      return;
     }
   g_tick_buf[g_tick_head] = row;
   g_tick_head++;
   g_total_ticks++;
  }

void PushBookRow(const SBookRow &row)
  {
   int cap = ArraySize(g_book_buf);
   if(g_book_head >= cap)
     {
      g_dropped_book++;
      LogGap("BOOK_BUFFER_OVERFLOW", (long)g_dropped_book, 0, "buffer de book saturado, evento descartado");
      return;
     }
   g_book_buf[g_book_head] = row;
   g_book_head++;
   g_total_book++;
  }

void LogGap(const string detail, const long a, const long b, const string msg)
  {
   g_sequence++;
   if(g_file_control!=INVALID_HANDLE)
      FileWrite(g_file_control, g_capture_id, g_sequence, detail, ApproxTimeMsc(), a, b, msg);
   if(InpPrintPeriodicStatus)
      Print("B3_DOM_Recorder GAP: ", detail, " ", msg);
  }

//+------------------------------------------------------------------+
//| Flush em lote (fora do caminho critico de OnTick/OnBookEvent)    |
//+------------------------------------------------------------------+
void FlushBuffers()
  {
   if(InpRotateDaily && TimeTradeServer() - g_current_server_day > 0)
     {
      MqlDateTime d1, d2;
      TimeToStruct(g_current_server_day, d1);
      TimeToStruct(TimeTradeServer(), d2);
      if(d1.day!=d2.day || d1.mon!=d2.mon || d1.year!=d2.year)
        {
         g_sequence++;
         FileWrite(g_file_control, g_capture_id, g_sequence, "SESSION_CHANGE", ApproxTimeMsc(), 0, 0, "rotacao diaria");
         WriteFinalQualityReport();
         CloseFiles();
         if(!OpenFiles())
            return;
         WriteInitialMeta();
        }
     }

   for(int i=0; i<g_tick_head; i++)
     {
      STickRow r = g_tick_buf[i];
      FileWrite(g_file_ticks, g_capture_id, r.sequence_id, "TICK", r.time_msc, r.bid, r.ask, r.last,
                r.volume, r.volume_real, r.flags, r.tick_source, "");
     }
   g_tick_head = 0;

   for(int i=0; i<g_book_head; i++)
     {
      SBookRow r = g_book_buf[i];
      FileWrite(g_file_book, g_capture_id, r.sequence_id, "BOOK", r.receive_time_msc, r.level, r.side,
                r.price, r.volume, r.volume_real, r.book_hash, r.quality_flags);
     }
   g_book_head = 0;

   FileFlush(g_file_ticks);
   FileFlush(g_file_book);
   FileFlush(g_file_control);

   g_sequence++;
   FileWrite(g_file_control, g_capture_id, g_sequence, "FLUSH", ApproxTimeMsc(),
             (long)g_dropped_ticks, (long)g_dropped_book, "flush periodico");
  }

//+------------------------------------------------------------------+
//| OnInit                                                            |
//+------------------------------------------------------------------+
int OnInit()
  {
   g_symbol = _Symbol;
   g_capture_id = MakeCaptureId();

   ArrayResize(g_tick_buf, MathMax(100, InpTickBufferSize));
   ArrayResize(g_book_buf, MathMax(100, InpBookBufferSize));

   if(!OpenFiles())
      return INIT_FAILED;

   WriteInitialMeta();

   g_dom_subscription_ok = MarketBookAdd(g_symbol);
   if(!g_dom_subscription_ok)
      Print("B3_DOM_Recorder: MarketBookAdd falhou para ", g_symbol,
            " - captura seguira apenas com ticks. erro=", GetLastError());

   // Snapshot inicial de book, se disponivel.
   MqlBookInfo book[];
   if(g_dom_subscription_ok && MarketBookGet(g_symbol, book))
      CaptureBookSnapshot(book);

   // Cursor inicial de ticks: nao reprocessar historico antigo ao iniciar.
   MqlTick last_tick;
   if(SymbolInfoTick(g_symbol, last_tick))
     {
      g_last_tick = last_tick;
      g_last_tick_msc = last_tick.time_msc;
      g_have_last_tick = true;
     }

   if(!EventSetMillisecondTimer(MathMax(50, InpTimerPeriodMs)))
     {
      Print("B3_DOM_Recorder: falha ao criar timer. erro=", GetLastError());
      return INIT_FAILED;
     }

   g_sequence++;
   FileWrite(g_file_control, g_capture_id, g_sequence, "START", ApproxTimeMsc(), 0, 0,
             StringFormat("dom_ok=%s", g_dom_subscription_ok ? "true" : "false"));
   FileFlush(g_file_control);

   if(InpVerboseInit)
      PrintFormat("B3_DOM_Recorder INIT: symbol=%s capture_id=%s dom_ok=%s path=%s",
                  g_symbol, g_capture_id, g_dom_subscription_ok ? "true" : "false", g_base_path);

   return INIT_SUCCEEDED;
  }

//+------------------------------------------------------------------+
//| OnDeinit                                                          |
//+------------------------------------------------------------------+
void OnDeinit(const int reason)
  {
   EventKillTimer();
   FlushBuffers();
   g_sequence++;
   if(g_file_control!=INVALID_HANDLE)
      FileWrite(g_file_control, g_capture_id, g_sequence, "STOP", ApproxTimeMsc(), reason, 0, "OnDeinit");
   WriteFinalQualityReport();
   CloseFiles();
   MarketBookRelease(g_symbol);
  }

//+------------------------------------------------------------------+
//| OnTimer: flush em lote, fora do caminho critico                  |
//+------------------------------------------------------------------+
void OnTimer()
  {
   FlushBuffers();
  }

//+------------------------------------------------------------------+
//| Hash simples de snapshot para deteccao de repeticao               |
//+------------------------------------------------------------------+
long HashBook(const MqlBookInfo &book[])
  {
   long h = 17;
   int n = ArraySize(book);
   for(int i=0; i<n; i++)
     {
      long p = (long)MathRound(book[i].price * 100000.0);
      long v = (long)MathRound(book[i].volume_real * 1000.0 + book[i].volume);
      h = h * 31 + p;
      h = h * 31 + v;
      h = h * 31 + (long)book[i].type;
     }
   return h;
  }

void CaptureBookSnapshot(const MqlBookInfo &book[])
  {
   long now_msc = ApproxTimeMsc();
   long hash = HashBook(book);
   string quality = "";
   bool duplicate = (hash == g_last_book_hash && g_last_book_hash != 0);
   if(duplicate)
     {
      g_duplicate_book++;
      quality = "DUPLICATE";
     }
   g_last_book_hash = hash;

   int n = ArraySize(book);
   int bid_level = 0, ask_level = 0;

   // Ordena por preco para numerar niveis de forma estavel (bids desc, asks asc).
   double bid_prices[]; double bid_vols[]; double bid_volr[];
   double ask_prices[]; double ask_vols[]; double ask_volr[];
   ArrayResize(bid_prices,0); ArrayResize(bid_vols,0); ArrayResize(bid_volr,0);
   ArrayResize(ask_prices,0); ArrayResize(ask_vols,0); ArrayResize(ask_volr,0);

   for(int i=0; i<n; i++)
     {
      if(book[i].type==BOOK_TYPE_BUY || book[i].type==BOOK_TYPE_BUY_MARKET)
        {
         int sz = ArraySize(bid_prices);
         ArrayResize(bid_prices, sz+1); ArrayResize(bid_vols, sz+1); ArrayResize(bid_volr, sz+1);
         bid_prices[sz]=book[i].price; bid_vols[sz]=(double)book[i].volume; bid_volr[sz]=book[i].volume_real;
        }
      else if(book[i].type==BOOK_TYPE_SELL || book[i].type==BOOK_TYPE_SELL_MARKET)
        {
         int sz = ArraySize(ask_prices);
         ArrayResize(ask_prices, sz+1); ArrayResize(ask_vols, sz+1); ArrayResize(ask_volr, sz+1);
         ask_prices[sz]=book[i].price; ask_vols[sz]=(double)book[i].volume; ask_volr[sz]=book[i].volume_real;
        }
     }
   // bubble sort simples: bids desc, asks asc (listas pequenas, custo irrelevante)
   for(int a=0; a<ArraySize(bid_prices); a++)
      for(int b=a+1; b<ArraySize(bid_prices); b++)
         if(bid_prices[b] > bid_prices[a])
           {
            double tp=bid_prices[a]; bid_prices[a]=bid_prices[b]; bid_prices[b]=tp;
            double tv=bid_vols[a]; bid_vols[a]=bid_vols[b]; bid_vols[b]=tv;
            double tr=bid_volr[a]; bid_volr[a]=bid_volr[b]; bid_volr[b]=tr;
           }
   for(int a=0; a<ArraySize(ask_prices); a++)
      for(int b=a+1; b<ArraySize(ask_prices); b++)
         if(ask_prices[b] < ask_prices[a])
           {
            double tp=ask_prices[a]; ask_prices[a]=ask_prices[b]; ask_prices[b]=tp;
            double tv=ask_vols[a]; ask_vols[a]=ask_vols[b]; ask_vols[b]=tv;
            double tr=ask_volr[a]; ask_volr[a]=ask_volr[b]; ask_volr[b]=tr;
           }

   g_dom_levels_observed_max = MathMax(g_dom_levels_observed_max, MathMax(ArraySize(bid_prices), ArraySize(ask_prices)));

   for(int i=0; i<ArraySize(bid_prices); i++)
     {
      g_sequence++;
      SBookRow row;
      row.sequence_id=g_sequence; row.receive_time_msc=now_msc; row.level=i+1; row.side="BID";
      row.price=bid_prices[i]; row.volume=bid_vols[i]; row.volume_real=bid_volr[i];
      row.book_hash=hash; row.quality_flags=quality;
      PushBookRow(row);
     }
   for(int i=0; i<ArraySize(ask_prices); i++)
     {
      g_sequence++;
      SBookRow row;
      row.sequence_id=g_sequence; row.receive_time_msc=now_msc; row.level=i+1; row.side="ASK";
      row.price=ask_prices[i]; row.volume=ask_vols[i]; row.volume_real=ask_volr[i];
      row.book_hash=hash; row.quality_flags=quality;
      PushBookRow(row);
     }
  }

//+------------------------------------------------------------------+
//| OnBookEvent                                                       |
//+------------------------------------------------------------------+
void OnBookEvent(const string &symbol)
  {
   if(symbol != g_symbol)
      return;

   MqlBookInfo book[];
   if(!MarketBookGet(g_symbol, book))
     {
      LogGap("BOOK_READ_FAIL", (long)GetLastError(), 0, "MarketBookGet falhou apos OnBookEvent");
      return;
     }
   // Nota de limitacao (03 §6): este snapshot pode ja ser posterior ao evento
   // que o provocou; estados intermediarios podem nao ser observados.
   CaptureBookSnapshot(book);
  }

//+------------------------------------------------------------------+
//| OnTick: drena ticks acumulados via CopyTicks                     |
//+------------------------------------------------------------------+
void OnTick()
  {
   MqlTick ticks[];
   long from_msc = g_have_last_tick ? g_last_tick_msc : 0;
   int copied = CopyTicks(g_symbol, ticks, COPY_TICKS_ALL, (ulong)from_msc, 2000);
   if(copied <= 0)
      return;

   for(int i=0; i<copied; i++)
     {
      MqlTick t = ticks[i];
      if(g_have_last_tick)
        {
         bool same = (t.time_msc==g_last_tick.time_msc && t.bid==g_last_tick.bid &&
                      t.ask==g_last_tick.ask && t.last==g_last_tick.last &&
                      t.volume==g_last_tick.volume && t.flags==g_last_tick.flags);
         if(same)
            continue; // duplicata do cursor (CopyTicks e inclusivo em from_msc)
        }

      string source = "UNKNOWN";
      if((t.flags & TICK_FLAG_BUY)!=0 || (t.flags & TICK_FLAG_SELL)!=0)
        {
         source = "EXPLICIT_FLAG";
         g_tick_flag_buy_sell_seen = true;
        }
      else if((t.flags & TICK_FLAG_LAST)!=0)
         source = "QUOTE_RULE";

      g_sequence++;
      STickRow row;
      row.sequence_id=g_sequence; row.time_msc=(long)t.time_msc; row.bid=t.bid; row.ask=t.ask; row.last=t.last;
      row.volume=(long)t.volume; row.volume_real=t.volume_real; row.flags=(int)t.flags; row.tick_source=source;
      PushTickRow(row);

      g_last_tick = t;
      g_last_tick_msc = (long)t.time_msc;
      g_have_last_tick = true;
     }

   if(copied >= 2000)
      LogGap("TICK_BACKLOG_POSSIBLE", copied, 0, "CopyTicks retornou no limite da chamada, pode haver backlog");
  }
//+------------------------------------------------------------------+
