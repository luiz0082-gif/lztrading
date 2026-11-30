//+------------------------------------------------------------------+
//| LZ_TickDump.mq5 - leitura do banco de ticks do TERMINAL           |
//| Nao depende de EA: le os ticks que o proprio terminal guardou     |
//| (bases\<servidor>\ticks\<simbolo>) para qualquer simbolo.         |
//|                                                                  |
//| Grava em MQL5\Files\<pasta>:                                      |
//|  1) <SIMB>_resumo_<de>_<ate>.csv - uma linha por dia:            |
//|     ticks, ticks com LAST, negocios (flag LAST), compra/venda,    |
//|     so bid/ask, volume, maior intervalo, ticks e negocios por hora|
//|  2) opcional <SIMB>\<SIMB>_<aaaammdd>.csv - os ticks do dia       |
//|     (todos, ou so os negocios), com bid, ask, last, volume, flags |
//|                                                                  |
//| SO LEITURA: nao envia ordem, nao mexe em EA, nao fecha nada.     |
//| Pode ser interrompido a qualquer momento (botao remover script).  |
//| LZ Trading                                                        |
//+------------------------------------------------------------------+
#property copyright   "LZ Trading"
#property version     "1.00"
#property script_show_inputs
#property description "Le os ticks guardados no terminal (qualquer simbolo) e grava resumo por dia/hora e, opcionalmente, os ticks em CSV. So leitura."

enum TD_EXPORT
  {
   TD_RESUMO   = 0,  // So o resumo por dia (rapido)
   TD_NEGOCIOS = 1,  // Resumo + ticks de negocio (flag LAST)
   TD_TODOS    = 2   // Resumo + todos os ticks
  };

input group "══════ 01 | SIMBOLO E PERIODO ══════"
input string    InpSymbol      = "";             // Simbolo (vazio = simbolo do grafico)
input bool      InpUseDates    = false;          // Usar datas fixas (false = ultimos N dias)
input int       InpDaysBack    = 30;             // Ultimos N dias corridos, incluindo hoje
input datetime  InpDateFrom    = D'2026.10.14';  // Data inicial (so com datas fixas)
input datetime  InpDateTo      = D'2026.11.17';  // Data final, inclusive (so com datas fixas)
input int       InpStartHour   = 9;              // Hora inicial do dia (horario do servidor)
input int       InpStartMinute = 0;              // Minuto inicial
input int       InpEndHour     = 18;             // Hora final do dia (horario do servidor)
input int       InpEndMinute   = 30;             // Minuto final

input group "══════ 02 | GRAVACAO ══════"
input TD_EXPORT InpExport       = TD_RESUMO;     // O que gravar
input string    InpFolder       = "TickDump";    // Pasta dentro de MQL5\Files
input bool      InpCommonFolder = false;         // Gravar na pasta comum (Terminal\Common\Files)

input group "══════ 03 | LEITURA ══════"
input int       InpChunkMinutes = 10;            // Tamanho do bloco de leitura (minutos)
input int       InpRetries      = 10;            // Tentativas por bloco enquanto o terminal carrega os ticks (1 s cada)

#define TD_SCHEMA_SUM  "TDS1"
#define TD_SCHEMA_TICK "TDK1"

string g_sym    = "";
int    g_digits = 0;
int    g_fflags = 0;

//--- totais do periodo
int    g_days = 0, g_daysWithTicks = 0, g_daysWithLast = 0, g_daysWithTrades = 0;
long   g_totTicks = 0, g_totTrades = 0;

datetime TD_DayFloor(const datetime t)
  {
   MqlDateTime d;
   TimeToStruct(t, d);
   d.hour = 0; d.min = 0; d.sec = 0;
   return StructToTime(d);
  }

string TD_Ymd(const datetime t)
  {
   MqlDateTime d;
   TimeToStruct(t, d);
   return StringFormat("%04d%02d%02d", d.year, d.mon, d.day);
  }

string TD_Date(const datetime t)
  {
   MqlDateTime d;
   TimeToStruct(t, d);
   return StringFormat("%04d.%02d.%02d", d.year, d.mon, d.day);
  }

string TD_Hms(const long msc)
  {
   if(msc <= 0) return "";
   MqlDateTime d;
   TimeToStruct((datetime)(msc / 1000), d);
   return StringFormat("%02d:%02d:%02d.%03d", d.hour, d.min, d.sec, (int)(msc % 1000));
  }

string TD_Weekday(const datetime t)
  {
   MqlDateTime d;
   TimeToStruct(t, d);
   string w[] = {"dom", "seg", "ter", "qua", "qui", "sex", "sab"};
   return w[d.day_of_week];
  }

string TD_Pct(const long a, const long b)
  {
   return (b > 0 ? DoubleToString(100.0 * (double)a / (double)b, 1) : "0.0");
  }

//--- le um bloco; espera o terminal carregar (erro/0 com erro) ate InpRetries vezes
int TD_Copy(MqlTick &arr[], const long fromMsc, const long toMsc, int &err)
  {
   for(int k = 0; k <= InpRetries; k++)
     {
      ResetLastError();
      int n = CopyTicksRange(g_sym, arr, COPY_TICKS_ALL, (ulong)fromMsc, (ulong)toMsc);
      err = GetLastError();
      if(n > 0) return n;
      if(n == 0 && err == 0) return 0;          // bloco sem ticks (fora de pregao, feriado)
      if(IsStopped()) return -1;
      Sleep(1000);
     }
   return -1;
  }

//--- processa um dia; devolve false se o usuario parou o script
bool TD_Day(const datetime day, const int hSum, const int h0, const int h1)
  {
   long fromMsc = ((long)day + InpStartHour * 3600 + InpStartMinute * 60) * 1000;
   long toMsc   = ((long)day + InpEndHour * 3600 + InpEndMinute * 60) * 1000;
   long chunk   = (long)InpChunkMinutes * 60 * 1000;

   long nT = 0, nLastVal = 0, nTrade = 0, nBuy = 0, nSell = 0, nBidAsk = 0;
   double vol = 0.0;
   long first = 0, last = 0, prev = 0, maxGap = 0;
   int  errBlocks = 0, lastErr = 0;
   long hT[24], hN[24];
   ArrayInitialize(hT, 0);
   ArrayInitialize(hN, 0);

   int    hTick = INVALID_HANDLE;
   string tickName = "";
   if(InpExport != TD_RESUMO)
     {
      tickName = InpFolder + "\\" + g_sym + "\\" + g_sym + "_" + TD_Ymd(day) + ".csv";
      hTick = FileOpen(tickName, FILE_WRITE | FILE_TXT | FILE_ANSI | g_fflags);
      if(hTick == INVALID_HANDLE)
         PrintFormat("TickDump | ERRO ao criar %s (erro %d): o dia segue so no resumo", tickName, GetLastError());
      else
         FileWriteString(hTick, "schema;time_msc;hora;bid;ask;last;volume;volume_real;flags\r\n");
     }

   string buf = "";
   int    bufN = 0;
   bool   stopped = false;

   for(long a = fromMsc; a < toMsc; a += chunk)
     {
      if(IsStopped()) { stopped = true; break; }
      long b = MathMin(a + chunk, toMsc) - 1;
      MqlTick arr[];
      int err = 0;
      int n = TD_Copy(arr, a, b, err);
      if(n < 0) { errBlocks++; lastErr = err; continue; }
      for(int i = 0; i < n; i++)
        {
         long tm = arr[i].time_msc;
         uint fl = arr[i].flags;
         nT++;
         if(arr[i].last > 0.0) nLastVal++;
         bool trade = ((fl & TICK_FLAG_LAST) != 0);
         if(trade) nTrade++;
         if((fl & TICK_FLAG_BUY) != 0)  nBuy++;
         if((fl & TICK_FLAG_SELL) != 0) nSell++;
         if(!trade && (fl & (TICK_FLAG_BUY | TICK_FLAG_SELL)) == 0 && (fl & (TICK_FLAG_BID | TICK_FLAG_ASK)) != 0) nBidAsk++;
         if(trade) vol += (arr[i].volume_real > 0.0 ? arr[i].volume_real : (double)arr[i].volume);
         if(first == 0) first = tm;
         if(prev > 0 && tm - prev > maxGap) maxGap = tm - prev;
         prev = tm;
         last = tm;
         int hr = (int)((tm / 1000 - (long)day) / 3600);
         if(hr >= 0 && hr < 24) { hT[hr]++; if(trade) hN[hr]++; }

         if(hTick != INVALID_HANDLE && (InpExport == TD_TODOS || trade))
           {
            buf += StringFormat("%s;%I64d;%s;%s;%s;%s;%I64u;%s;%u\r\n", TD_SCHEMA_TICK, tm, TD_Hms(tm),
                                DoubleToString(arr[i].bid, g_digits), DoubleToString(arr[i].ask, g_digits),
                                DoubleToString(arr[i].last, g_digits), arr[i].volume, DoubleToString(arr[i].volume_real, 2), fl);
            if(++bufN >= 2000) { FileWriteString(hTick, buf); buf = ""; bufN = 0; }
           }
        }
     }
   if(hTick != INVALID_HANDLE)
     {
      if(bufN > 0) FileWriteString(hTick, buf);
      FileClose(hTick);
      if(nT == 0) FileDelete(tickName, g_fflags);      // dia sem ticks: nao deixa arquivo vazio
     }

   // linha do resumo
   string row = TD_SCHEMA_SUM + ";" + g_sym + ";" + TD_Date(day) + ";" + TD_Weekday(day) + ";" +
                IntegerToString(nT) + ";" + IntegerToString(nLastVal) + ";" + TD_Pct(nLastVal, nT) + ";" +
                IntegerToString(nTrade) + ";" + TD_Pct(nTrade, nT) + ";" + IntegerToString(nBuy) + ";" + IntegerToString(nSell) + ";" +
                IntegerToString(nBidAsk) + ";" + DoubleToString(vol, 0) + ";" + TD_Hms(first) + ";" + TD_Hms(last) + ";" +
                IntegerToString(maxGap) + ";" + IntegerToString(errBlocks) + ";" + IntegerToString(lastErr) + ";" +
                (stopped ? "INTERROMPIDO" : "OK");
   for(int h = h0; h <= h1; h++) row += ";" + IntegerToString(hT[h]);
   for(int h = h0; h <= h1; h++) row += ";" + IntegerToString(hN[h]);
   FileWriteString(hSum, row + "\r\n");
   FileFlush(hSum);

   g_days++;
   if(nT > 0)       g_daysWithTicks++;
   if(nLastVal > 0) g_daysWithLast++;
   if(nTrade > 0)   g_daysWithTrades++;
   g_totTicks  += nT;
   g_totTrades += nTrade;

   string manha = "";
   for(int h = h0; h <= MathMin(h1, 12); h++) manha += StringFormat(" %02dh=%I64d", h, hN[h]);
   PrintFormat("TickDump | %s %s ticks=%I64d com_last=%s%% negocios=%I64d (%s%%) so_bid_ask=%I64d maior_gap=%I64d ms erros=%d | negocios/hora:%s",
               TD_Date(day), TD_Weekday(day), nT, TD_Pct(nLastVal, nT), nTrade, TD_Pct(nTrade, nT), nBidAsk, maxGap, errBlocks, manha);
   return !stopped;
  }

void OnStart()
  {
   g_sym = (InpSymbol == "" ? _Symbol : InpSymbol);
   if(!SymbolSelect(g_sym, true))            { PrintFormat("TickDump | ERRO: simbolo %s nao encontrado", g_sym); return; }
   int sMin = InpStartHour * 60 + InpStartMinute, eMin = InpEndHour * 60 + InpEndMinute;
   if(InpStartHour < 0 || InpEndHour > 23 || sMin >= eMin) { Print("TickDump | ERRO: horario inicial deve ser menor que o final (0 a 23 h)"); return; }
   if(InpChunkMinutes < 1 || InpRetries < 0) { Print("TickDump | ERRO: bloco deve ser >= 1 min e tentativas >= 0"); return; }
   if(!InpUseDates && InpDaysBack < 1)       { Print("TickDump | ERRO: InpDaysBack deve ser >= 1"); return; }

   g_digits = (int)SymbolInfoInteger(g_sym, SYMBOL_DIGITS);
   g_fflags = (InpCommonFolder ? FILE_COMMON : 0);

   datetime d0, d1;
   if(InpUseDates) { d0 = TD_DayFloor(InpDateFrom); d1 = TD_DayFloor(InpDateTo); }
   else            { d1 = TD_DayFloor(TimeCurrent()); d0 = d1 - (datetime)((InpDaysBack - 1) * 86400); }
   if(d1 < d0) { Print("TickDump | ERRO: data final antes da inicial"); return; }

   int h0 = InpStartHour, h1 = MathMin(23, (InpEndMinute > 0 ? InpEndHour : InpEndHour - 1));
   if(h1 < h0) h1 = h0;

   string sumName = InpFolder + "\\" + g_sym + "_resumo_" + TD_Ymd(d0) + "_" + TD_Ymd(d1) + ".csv";
   int hSum = FileOpen(sumName, FILE_WRITE | FILE_TXT | FILE_ANSI | g_fflags);
   if(hSum == INVALID_HANDLE) { PrintFormat("TickDump | ERRO ao criar %s (erro %d)", sumName, GetLastError()); return; }
   string hdr = "schema;simbolo;data;dia;ticks;ticks_com_last;pct_com_last;negocios_flag_last;pct_negocios;flag_compra;flag_venda;"
                "so_bid_ask;volume_negociado;primeiro_tick;ultimo_tick;maior_intervalo_ms;blocos_com_erro;ultimo_erro;status";
   for(int h = h0; h <= h1; h++) hdr += StringFormat(";ticks_%02dh", h);
   for(int h = h0; h <= h1; h++) hdr += StringFormat(";negocios_%02dh", h);
   FileWriteString(hSum, hdr + "\r\n");

   string modo = (InpExport == TD_RESUMO ? "so resumo" : (InpExport == TD_NEGOCIOS ? "resumo + negocios" : "resumo + todos os ticks"));
   PrintFormat("TickDump | INICIO %s de %s a %s, %02d:%02d-%02d:%02d (servidor), %s, pasta %s%s",
               g_sym, TD_Date(d0), TD_Date(d1), InpStartHour, InpStartMinute, InpEndHour, InpEndMinute, modo,
               InpFolder, InpCommonFolder ? " (comum)" : "");

   bool ok = true;
   for(datetime d = d0; d <= d1 && ok; d += 86400)
     {
      MqlDateTime t;
      TimeToStruct(d, t);
      if(t.day_of_week == 0 || t.day_of_week == 6) continue;   // fim de semana
      ok = TD_Day(d, hSum, h0, h1);
     }
   FileClose(hSum);

   PrintFormat("TickDump | FIM %s: %d dias uteis lidos, %d com ticks, %d com LAST, %d com negocios (flag LAST). Ticks=%I64d negocios=%I64d (%s%%)%s",
               g_sym, g_days, g_daysWithTicks, g_daysWithLast, g_daysWithTrades, g_totTicks, g_totTrades, TD_Pct(g_totTrades, g_totTicks),
               ok ? "" : " - INTERROMPIDO pelo usuario");
   PrintFormat("TickDump | Resumo: MQL5\\Files\\%s", sumName);
   if(g_daysWithTicks > 0 && g_daysWithTrades == 0)
      Print("TickDump | CONCLUSAO: o banco de ticks do terminal NAO tem negocios (LAST) neste periodo; so bid/ask.");
   else if(g_daysWithTrades > 0)
      PrintFormat("TickDump | CONCLUSAO: o banco de ticks do terminal TEM negocios (LAST) em %d de %d dias com ticks.", g_daysWithTrades, g_daysWithTicks);
  }
//+------------------------------------------------------------------+
