//+------------------------------------------------------------------+
//| IRC_TickRecorder.mqh - grava TODOS os ticks que o EA le (ao vivo) |
//| em CSV, um arquivo por dia, para reproduzir o dia depois.         |
//| Arquivo: MQL5\Files\IRC_HFT\<CHAVE>\ticks\IRC_<CHAVE>_ticks_<dia>.|
//| Mesmo formato do script LZ_TickDump (schema TDK1):                |
//|  schema;time_msc;hora;bid;ask;last;volume;volume_real;flags       |
//| Escrita em lote (nao atrasa o EA). Falha de arquivo NUNCA bloqueia|
//| o EA: so registra no log e tenta de novo em 30 s. Desligado no    |
//| Strategy Tester (la os ticks sao os do proprio tester).           |
//| Atencao: ~100 a 130 MB por dia de pregao com todos os ticks.      |
//+------------------------------------------------------------------+
#ifndef IRC_TICKRECORDER_MQH
#define IRC_TICKRECORDER_MQH

#define IRC_SCHEMA_TICK "TDK1"

int    g_trHandle = INVALID_HANDLE;
int    g_trDay = 0;
string g_trBuf = "";
int    g_trBufN = 0;
ulong  g_trLastFlushMs = 0;
ulong  g_trOpenTryMs = 0;
ulong  g_trLastInfoMs = 0;
long   g_trToday = 0, g_trTotal = 0;
string g_trPath = "";

string TR_Hms(const long msc)
  {
   MqlDateTime d;
   TimeToStruct((datetime)(msc / 1000), d);
   return StringFormat("%02d:%02d:%02d.%03d", d.hour, d.min, d.sec, (int)(msc % 1000));
  }

string TR_FileName(const int day)
  {
   return "IRC_HFT\\" + IRC_FILEKEY + "\\ticks\\IRC_" + IRC_FILEKEY + "_ticks_" + IntegerToString(day) + ".csv";
  }

void TR_Flush()
  {
   if(g_trHandle == INVALID_HANDLE || g_trBufN <= 0) { g_trLastFlushMs = GetTickCount64(); return; }
   if(FileWriteString(g_trHandle, g_trBuf) <= 0)
      PrintFormat("IRC | TICKS CSV: falha ao gravar %d ticks em %s (erro %d); lote descartado", g_trBufN, g_trPath, GetLastError());
   FileFlush(g_trHandle);
   g_trBuf = "";
   g_trBufN = 0;
   g_trLastFlushMs = GetTickCount64();
  }

void TR_Close()
  {
   TR_Flush();
   if(g_trHandle != INVALID_HANDLE) { FileClose(g_trHandle); g_trHandle = INVALID_HANDLE; }
  }

bool TR_Open(const int day)
  {
   g_trPath = TR_FileName(day);
   g_trHandle = FileOpen(g_trPath, FILE_READ | FILE_WRITE | FILE_TXT | FILE_ANSI | FILE_SHARE_READ);
   if(g_trHandle == INVALID_HANDLE)
     {
      PrintFormat("IRC | TICKS CSV: ERRO ao abrir %s (erro %d); o EA segue sem gravar e tenta de novo em 30 s", g_trPath, GetLastError());
      return false;
     }
   FileSeek(g_trHandle, 0, SEEK_END);
   if(FileTell(g_trHandle) == 0)
      FileWriteString(g_trHandle, "schema;time_msc;hora;bid;ask;last;volume;volume_real;flags\r\n");
   PrintFormat("IRC | TICKS CSV: gravando todos os ticks em MQL5\\Files\\%s", g_trPath);
   return true;
  }

//--- um tick bruto, na ordem cronologica (chamado por IRC_ProcessTick)
void TR_Record(const MqlTick &t)
  {
   if(!InpTickRecord || g_isTester || t.time_msc <= 0) return;
   int day = TC_DayKey(t.time_msc);
   if(day != g_trDay || g_trHandle == INVALID_HANDLE)
     {
      ulong now = GetTickCount64();
      if(day == g_trDay && now - g_trOpenTryMs < 30000) return;   // falha recente: espera
      g_trOpenTryMs = now;
      if(g_trHandle != INVALID_HANDLE) TR_Close();
      if(day != g_trDay) g_trToday = 0;
      g_trDay = day;
      if(!TR_Open(day)) return;
     }
   g_trBuf += StringFormat("%s;%I64d;%s;%s;%s;%s;%I64u;%s;%u\r\n", IRC_SCHEMA_TICK, t.time_msc, TR_Hms(t.time_msc),
                           DoubleToString(t.bid, g_digits), DoubleToString(t.ask, g_digits), DoubleToString(t.last, g_digits),
                           t.volume, DoubleToString(t.volume_real, 2), t.flags);
   g_trBufN++;
   g_trToday++;
   g_trTotal++;
   if(g_trBufN >= 2000) TR_Flush();
  }

//--- chamado pelo timer (100 ms): descarrega lote parado e informa o andamento
void TR_Timer()
  {
   if(!InpTickRecord || g_isTester) return;
   ulong now = GetTickCount64();
   if(g_trBufN > 0 && now - g_trLastFlushMs >= (ulong)MathMax(200, InpTickRecordFlushMs)) TR_Flush();
   if(g_trHandle != INVALID_HANDLE && now - g_trLastInfoMs >= 600000)
     {
      g_trLastInfoMs = now;
      PrintFormat("IRC | TICKS CSV: %I64d ticks gravados hoje (%d), %I64d desde que o EA iniciou", g_trToday, g_trDay, g_trTotal);
     }
  }

#endif
