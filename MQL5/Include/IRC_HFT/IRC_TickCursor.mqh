//+------------------------------------------------------------------+
//| IRC_TickCursor.mqh - captura via CopyTicks sem perda/duplicacao   |
//| Cursor = (ultimo time_msc processado, quantos registros desse     |
//| mesmo milissegundo ja foram processados). OnTick so dispara a     |
//| coleta: eventos NewTick podem ser coalescidos pelo terminal.      |
//| Limite conhecido: registros identicos no mesmo ms so sao          |
//| distinguidos pela posicao/contagem que o CopyTicks devolve.       |
//+------------------------------------------------------------------+
#ifndef IRC_TICKCURSOR_MQH
#define IRC_TICKCURSOR_MQH

#include "IRC_TickFeed.mqh"

MqlTick g_tk[];
long    g_curMsc = 0;          // last_processed_time_msc
int     g_curCnt = 0;          // processed_count_at_last_time_msc
long    g_lastBatchTip = 0;    // last_batch_server_time_msc
bool    g_backlog = false;
long    g_totalProcessed = 0;
long    g_fetchErrLogMsc = 0;
//--- auditoria diaria
int     g_audDay = 0;
long    g_audFirst = 0, g_audLast = 0, g_audCount = 0;

void TC_Init()
  {
   MqlTick t;
   g_curMsc = 0; g_curCnt = 0;
   if(SymbolInfoTick(_Symbol, t) && t.time_msc > 0)
     {
      g_curMsc = t.time_msc;
      int n = CopyTicks(_Symbol, g_tk, COPY_TICKS_ALL, (ulong)g_curMsc, 5000);
      int c = 0;
      for(int i = 0; i < n; i++) if(g_tk[i].time_msc == g_curMsc) c++;
      g_curCnt = c;   // ticks ja existentes no inicio nao viram sinal
     }
   else
     {
      g_curMsc = (long)TimeCurrent() * 1000;
      g_curCnt = 0;
     }
   PrintFormat("IRC | cursor de ticks iniciado em %s (+%d no mesmo ms)", TL_TimeMs(g_curMsc), g_curCnt);
  }

int TC_DayKey(const long msc)
  {
   MqlDateTime d;
   TimeToStruct((datetime)(msc / 1000), d);
   return d.year * 10000 + d.mon * 100 + d.day;
  }

//--- auditoria: ticks do historico no intervalo x ticks processados
void TC_Audit(const string why)
  {
   if(!InpAuditTickCursor || g_audCount <= 0 || g_audLast < g_audFirst) return;
   long total = 0;
   bool ok = true;
   MqlTick a[];
   for(long from = g_audFirst; from <= g_audLast; from += 3600000)
     {
      long to = MathMin(from + 3599999, g_audLast);
      int n = CopyTicksRange(_Symbol, a, COPY_TICKS_ALL, (ulong)from, (ulong)to);
      if(n < 0) { ok = false; break; }
      total += n;
     }
   ArrayFree(a);
   string det = StringFormat("dia=%d de %s a %s historico=%I64d processados=%I64d diferenca=%I64d %s",
                             g_audDay, TL_TimeMs(g_audFirst), TL_TimeMs(g_audLast), total, g_audCount, total - g_audCount,
                             ok ? "" : "ERRO_COPYTICKSRANGE");
   TL_Ev("AUDIT_TICK_CURSOR", (ok && total == g_audCount ? "MATCH" : "MISMATCH"), false, det + " " + why);
   PrintFormat("IRC | AUDITORIA cursor: %s", det);
  }

void TC_AuditTrack(const long msc)
  {
   int k = TC_DayKey(msc);
   if(k != g_audDay)
     {
      if(g_audDay != 0) TC_Audit("virada");
      g_audDay = k; g_audFirst = msc; g_audCount = 0;
     }
   g_audLast = msc;
   g_audCount++;
  }

//--- DIAGNOSTICO (so no Strategy Tester): o que o tester entrega no tick do evento (flags, last, volume)
//    e o que o CopyTicks devolve no mesmo instante. Nao altera sinal, entrada nem saida.
long g_dgN = 0, g_dgLastPos = 0, g_dgFlagLast = 0, g_dgFlagZero = 0, g_dgVolPos = 0, g_dgLastZero = 0;
uint g_dgFlagVal[12];
long g_dgFlagCnt[12];
int  g_dgFlagN = 0;
bool g_dgSampled = false;

void TC_DiagReport(const string when)
  {
   if(g_dgN <= 0) return;
   string fl = "";
   for(int i = 0; i < g_dgFlagN; i++) fl += StringFormat(" flags=%u:%I64d", g_dgFlagVal[i], g_dgFlagCnt[i]);
   PrintFormat("IRC | DIAG_TESTER %s ticks=%I64d last>0=%I64d last==0=%I64d flag_LAST=%I64d flags==0=%I64d volume>0=%I64d |%s | SYMBOL_CHART_MODE=%d SYMBOL_LAST=%s",
               when, g_dgN, g_dgLastPos, g_dgLastZero, g_dgFlagLast, g_dgFlagZero, g_dgVolPos, fl,
               (int)SymbolInfoInteger(_Symbol, SYMBOL_CHART_MODE), DoubleToString(SymbolInfoDouble(_Symbol, SYMBOL_LAST), g_digits));
  }

void TC_Diag(const MqlTick &t)
  {
   g_dgN++;
   if(t.last > 0.0) g_dgLastPos++; else g_dgLastZero++;
   if((t.flags & TICK_FLAG_LAST) != 0) g_dgFlagLast++;
   if(t.flags == 0) g_dgFlagZero++;
   if(t.volume > 0) g_dgVolPos++;
   bool found = false;
   for(int i = 0; i < g_dgFlagN; i++)
      if(g_dgFlagVal[i] == t.flags) { g_dgFlagCnt[i]++; found = true; break; }
   if(!found && g_dgFlagN < 12) { g_dgFlagVal[g_dgFlagN] = t.flags; g_dgFlagCnt[g_dgFlagN] = 1; g_dgFlagN++; }
   if(g_dgN <= 25)
      PrintFormat("IRC | DIAG_TESTER evento #%I64d msc=%I64d bid=%s ask=%s last=%s volume=%I64u volume_real=%.1f flags=%u",
                  g_dgN, t.time_msc, DoubleToString(t.bid, g_digits), DoubleToString(t.ask, g_digits), DoubleToString(t.last, g_digits),
                  t.volume, t.volume_real, t.flags);
   if(g_dgN == 20000 || g_dgN == 200000 || g_dgN % 1000000 == 0) TC_DiagReport("parcial");
   if(!g_dgSampled && g_dgN == 20000)
     {
      g_dgSampled = true;
      MqlTick a[];
      int n = CopyTicks(_Symbol, a, COPY_TICKS_ALL, (ulong)(t.time_msc - 1500), 25);
      PrintFormat("IRC | DIAG_TESTER CopyTicks(msc-1500, 25) no mesmo instante: n=%d erro=%d", n, GetLastError());
      for(int i = 0; i < n && i < 25; i++)
         PrintFormat("IRC | DIAG_TESTER copyticks[%d] msc=%I64d bid=%s ask=%s last=%s volume=%I64u flags=%u",
                     i, a[i].time_msc, DoubleToString(a[i].bid, g_digits), DoubleToString(a[i].ask, g_digits),
                     DoubleToString(a[i].last, g_digits), a[i].volume, a[i].flags);
     }
  }

//--- Strategy Tester: cada tick gera exatamente um OnTick (sem coalescencia);
//    o tick do evento e processado direto. CopyTicks por tick no tester e ~100x
//    mais lento. A auditoria diaria (CopyTicksRange) confere que nada se perdeu.
void TC_CollectTesterEvent()
  {
   MqlTick t;
   if(!SymbolInfoTick(_Symbol, t) || t.time_msc <= 0) return;
   if(t.time_msc < g_curMsc) return;
   if(t.time_msc == g_curMsc) g_curCnt++;
   else { g_curMsc = t.time_msc; g_curCnt = 1; }
   g_lastBatchTip = t.time_msc;
   g_backlogMs = 0;
   g_totalProcessed++;
   TC_AuditTrack(t.time_msc);
   TC_Diag(t);
   IRC_ProcessTick(t, true);
  }

//--- coleta: processa todos os ticks novos em ordem cronologica, em lotes limitados
void TC_Collect()
  {
   if(g_isTester && InpTesterUseEventTick) { TC_CollectTesterEvent(); return; }
   if(g_curMsc <= 0) TC_Init();
   MqlTick tip;
   long tipMsc = 0;
   if(SymbolInfoTick(_Symbol, tip)) tipMsc = tip.time_msc;
   int  batches = 0;
   bool lastFull = false;
   while(true)
     {
      int want = g_curCnt + InpTickBatchSize;
      ResetLastError();
      int n = CopyTicks(_Symbol, g_tk, COPY_TICKS_ALL, (ulong)g_curMsc, (uint)want);
      if(n < 0)
        {
         g_fFetchErr++;
         long now = IRC_NowMsc();
         if(now - g_fetchErrLogMsc > 10000)
           {
            g_fetchErrLogMsc = now;
            int e = GetLastError();
            TL_Ev("FEED_ERROR", "COPYTICKS_FAILED", false, "erro=" + IntegerToString(e));
            PrintFormat("IRC | CopyTicks falhou (erro %d): historico ainda nao sincronizado?", e);
           }
         lastFull = false;
         break;
        }
      if(n == 0) { lastFull = false; break; }
      int i = 0, same = 0;
      while(i < n && g_tk[i].time_msc == g_curMsc && same < g_curCnt) { same++; i++; }
      if(i >= n) { lastFull = false; break; }      // nada novo
      long newest = g_tk[n - 1].time_msc;
      if(newest > tipMsc) tipMsc = newest;
      g_lastBatchTip = tipMsc;
      g_fBatches++;
      if(n - i > g_fMaxBatch) g_fMaxBatch = n - i;
      for(; i < n; i++)
        {
         long tm = g_tk[i].time_msc;
         if(tm == g_curMsc) g_curCnt++;
         else { g_curMsc = tm; g_curCnt = 1; }
         g_backlogMs = tipMsc - tm;
         bool fresh = (g_backlogMs <= InpMaxSignalBacklogMs);
         g_totalProcessed++;
         TC_AuditTrack(tm);
         IRC_ProcessTick(g_tk[i], fresh);
        }
      batches++;
      if(n < want) { lastFull = false; break; }    // alcancou a ponta
      lastFull = true;
      if(batches >= InpMaxCatchupBatches) break;
     }
   if(lastFull && batches >= InpMaxCatchupBatches)
     {
      if(!g_backlog) { g_backlog = true; g_fBacklogEv++; IRC_OnBacklog(true); }
     }
   else if(g_backlog && !lastFull)
     {
      g_backlog = false;
      IRC_OnBacklog(false);
     }
  }

#endif
