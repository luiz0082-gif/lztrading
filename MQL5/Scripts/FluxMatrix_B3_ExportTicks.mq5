//+------------------------------------------------------------------+
//| FluxMatrix_B3_ExportTicks.mq5                                    |
//| Exporta ticks (bid/ask) de futuros B3 para simulacao tick a tick.|
//| Somente leitura: nao envia ordens, nao altera nada no terminal.  |
//|                                                                  |
//| Saida: Common\Files\FluxMatrix_B3_ticks\<SIMBOLO>_<AAAAMMDD>.bin |
//| Registro (12 bytes, little endian):                              |
//|   int32 ms desde 00:00 do dia (hora do servidor)                 |
//|   int32 bid*10   int32 ask*10                                    |
//| So grava ticks em que bid ou ask mudou, entre HoraIni e HoraFim. |
//+------------------------------------------------------------------+
#property copyright "ZanonTrader Quant Engineering"
#property version   "1.00"
#property script_show_inputs

input string   InpSymbols   = "WINZ26,WDOX26";   // Simbolos (virgula)
input datetime InpFrom      = D'2026.06.01';     // Data inicial
input datetime InpTo        = D'2026.10.30';     // Data final (inclusive)
input int      InpStartMin  = 540;               // Minuto inicial do dia (540 = 09:00)
input int      InpEndMin    = 1110;              // Minuto final do dia (1110 = 18:30)
input bool     InpOverwrite = false;             // Regravar dias ja exportados

#define FOLDER "FluxMatrix_B3_ticks"

void OnStart()
  {
   FolderCreate(FOLDER,FILE_COMMON);
   string syms[];
   int ns=StringSplit(InpSymbols,',',syms);
   long totalTicks=0; int filesOk=0, daysEmpty=0;
   for(int s=0;s<ns;s++)
     {
      string sym=syms[s]; StringTrimLeft(sym); StringTrimRight(sym);
      if(sym=="") continue;
      if(!SymbolSelect(sym,true))
        { Print("EXPORT | simbolo indisponivel: ",sym); continue; }
      datetime day=InpFrom-(InpFrom%86400);
      datetime last=InpTo-(InpTo%86400);
      for(;day<=last;day+=86400)
        {
         MqlDateTime dt; TimeToStruct(day,dt);
         if(dt.day_of_week==0 || dt.day_of_week==6) continue;
         string fn=StringFormat("%s\\%s_%04d%02d%02d.bin",FOLDER,sym,dt.year,dt.mon,dt.day);
         if(!InpOverwrite && FileIsExist(fn,FILE_COMMON)) continue;
         ulong from=(ulong)(day+InpStartMin*60)*1000;
         ulong to  =(ulong)(day+InpEndMin*60)*1000;
         MqlTick ticks[];
         int n=0;
         for(int attempt=0;attempt<4;attempt++)
           {
            ResetLastError();
            n=CopyTicksRange(sym,ticks,COPY_TICKS_INFO,from,to);
            if(n>0) break;
            Sleep(500);
           }
         if(n<=0) { daysEmpty++; continue; }
         int h=FileOpen(fn,FILE_WRITE|FILE_BIN|FILE_COMMON);
         if(h==INVALID_HANDLE) { Print("EXPORT | erro ao abrir ",fn," err=",GetLastError()); continue; }
         double pb=0,pa=0; int w=0;
         ulong dayStartMsc=(ulong)day*1000;
         for(int i=0;i<n;i++)
           {
            if(ticks[i].bid<=0 || ticks[i].ask<=0) continue;
            if(ticks[i].bid==pb && ticks[i].ask==pa) continue;
            pb=ticks[i].bid; pa=ticks[i].ask;
            FileWriteInteger(h,(int)(ticks[i].time_msc-dayStartMsc),INT_VALUE);
            FileWriteInteger(h,(int)MathRound(pb*10.0),INT_VALUE);
            FileWriteInteger(h,(int)MathRound(pa*10.0),INT_VALUE);
            w++;
           }
         FileClose(h);
         totalTicks+=w; filesOk++;
         if(filesOk%10==0) PrintFormat("EXPORT | %s %04d.%02d.%02d  arquivos=%d ticks=%I64d",sym,dt.year,dt.mon,dt.day,filesOk,totalTicks);
         if(IsStopped()) { Print("EXPORT | interrompido"); return; }
        }
     }
   PrintFormat("EXPORT | FIM | arquivos=%d | dias_sem_tick=%d | ticks=%I64d | pasta=Common\\Files\\%s",filesOk,daysEmpty,totalTicks,FOLDER);
   Alert("FluxMatrix B3 ExportTicks: terminou. Arquivos=",filesOk," ticks=",totalTicks);
  }
