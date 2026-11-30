//+------------------------------------------------------------------+
//| LZ_BuildRealSymbol.mq5 - monta/atualiza um simbolo customizado    |
//| com os ticks REAIS (bid, ask, last, volume, flags) guardados no   |
//| proprio terminal, dia a dia, de uma data inicial ate hoje.        |
//|                                                                  |
//| Serve para o Strategy Tester usar 100% dos ticks reais: o tester  |
//| da corretora descarta os ticks do dia quando faltam barras de 1   |
//| minuto fora do pregao e gera ticks sinteticos sem LAST. No simbolo|
//| customizado as barras sao formadas a partir dos mesmos ticks.     |
//|                                                                  |
//| - Cria o simbolo se nao existir (copia as propriedades da origem).|
//| - Pode ser rodado de novo para ATUALIZAR: dias ja iguais sao      |
//|   pulados (InpSkipDone), os demais sao regravados.                |
//| - Pode ser interrompido (remover o script) e continuado depois.   |
//| - NAO envia ordens, NAO mexe em EA, NAO apaga o simbolo original. |
//| Resultado por dia: MQL5\\Files\\LZ_BuildRealSymbol_<destino>.csv    |
//| LZ Trading                                                        |
//+------------------------------------------------------------------+
#property copyright   "LZ Trading"
#property version     "1.00"
#property script_show_inputs
#property description "Monta/atualiza um simbolo customizado com os ticks reais do terminal, de uma data ate hoje. Nao envia ordens."

input group "══════ 01 | SIMBOLOS ══════"
input string   InpSource = "WINZ26";      // Simbolo de origem (ticks do terminal)
input string   InpTarget = "WINZ26_R";    // Simbolo customizado de destino
input string   InpGroup  = "Custom\\LZ";  // Grupo do simbolo customizado

input group "══════ 02 | PERIODO ══════"
input string   InpFrom    = "2026.04.08"; // Data inicial (aaaa.mm.dd)
input string   InpTo      = "";           // Data final, inclusive (vazio = hoje)
input int      InpStartMin = 8 * 60 + 30; // Inicio do dia gravado, minutos (08:30 = 510), horario do servidor
input int      InpEndMin   = 18 * 60 + 30;// Fim do dia gravado, minutos (18:30 = 1110)

input group "══════ 03 | EXECUCAO ══════"
input bool     InpSkipDone = true;        // Pular o dia se o destino ja tem a mesma quantidade de ticks
input int      InpRetries  = 5;           // Tentativas ao ler um dia (1 s cada) enquanto o terminal carrega os ticks

datetime TD_DayFloor(const datetime t)
  {
   MqlDateTime d;
   TimeToStruct(t, d);
   d.hour = 0; d.min = 0; d.sec = 0;
   return StructToTime(d);
  }

string TD_Date(const datetime t)
  {
   MqlDateTime d;
   TimeToStruct(t, d);
   return StringFormat("%04d.%02d.%02d", d.year, d.mon, d.day);
  }

int TD_Read(const string sym, MqlTick &arr[], const ulong a, const ulong b, int &err)
  {
   for(int k = 0; k <= InpRetries; k++)
     {
      ResetLastError();
      int n = CopyTicksRange(sym, arr, COPY_TICKS_ALL, a, b);
      err = GetLastError();
      if(n > 0) return n;
      if(n == 0 && err == 0) return 0;
      if(IsStopped()) return -1;
      Sleep(1000);
     }
   return -1;
  }

void OnStart()
  {
   if(InpSource == InpTarget) { Print("LZ_BuildRealSymbol | ERRO: origem e destino sao o mesmo simbolo"); return; }
   if(InpStartMin < 0 || InpEndMin > 1440 || InpStartMin >= InpEndMin) { Print("LZ_BuildRealSymbol | ERRO: janela do dia invalida"); return; }
   if(!SymbolSelect(InpSource, true)) { PrintFormat("LZ_BuildRealSymbol | ERRO: origem %s nao encontrada", InpSource); return; }

   datetime d0 = TD_DayFloor(StringToTime(InpFrom));
   datetime d1 = TD_DayFloor(InpTo == "" ? TimeCurrent() : StringToTime(InpTo));
   if(d0 <= 0 || d1 < d0) { Print("LZ_BuildRealSymbol | ERRO: datas invalidas (use aaaa.mm.dd)"); return; }

   bool exists = SymbolSelect(InpTarget, true);
   if(!exists)
     {
      ResetLastError();
      if(!CustomSymbolCreate(InpTarget, InpGroup, InpSource))
        {
         PrintFormat("LZ_BuildRealSymbol | ERRO ao criar %s (erro %d). Nome com caractere nao aceito? Troque InpTarget.", InpTarget, GetLastError());
         return;
        }
      SymbolSelect(InpTarget, true);
      PrintFormat("LZ_BuildRealSymbol | simbolo %s criado a partir de %s", InpTarget, InpSource);
     }
   else
      PrintFormat("LZ_BuildRealSymbol | simbolo %s ja existe: atualizando", InpTarget);

   string csv = "LZ_BuildRealSymbol_" + InpTarget + ".csv";
   int h = FileOpen(csv, FILE_WRITE | FILE_TXT | FILE_ANSI);
   if(h == INVALID_HANDLE) { PrintFormat("LZ_BuildRealSymbol | ERRO ao criar %s (erro %d)", csv, GetLastError()); return; }
   FileWriteString(h, "data;ticks_origem;ticks_destino_antes;ticks_gravados;status;erro\r\n");

   PrintFormat("LZ_BuildRealSymbol | INICIO %s -> %s de %s a %s, %02d:%02d-%02d:%02d (servidor), pular_iguais=%s",
               InpSource, InpTarget, TD_Date(d0), TD_Date(d1), InpStartMin / 60, InpStartMin % 60, InpEndMin / 60, InpEndMin % 60,
               InpSkipDone ? "S" : "N");

   long totSrc = 0, totNew = 0;
   int  days = 0, built = 0, skipped = 0, empty = 0, failed = 0;
   bool stopped = false;
   for(datetime d = d0; d <= d1; d += 86400)
     {
      if(IsStopped()) { stopped = true; break; }
      MqlDateTime dt;
      TimeToStruct(d, dt);
      if(dt.day_of_week == 0 || dt.day_of_week == 6) continue;
      days++;
      ulong a = (ulong)(d + InpStartMin * 60) * 1000;
      ulong b = (ulong)(d + InpEndMin * 60) * 1000 - 1;
      MqlTick src[];
      int err = 0;
      int n = TD_Read(InpSource, src, a, b, err);
      if(n < 0) { failed++; FileWriteString(h, TD_Date(d) + ";0;0;0;ERRO_LEITURA;" + IntegerToString(err) + "\r\n"); continue; }
      if(n == 0) { empty++; FileWriteString(h, TD_Date(d) + ";0;0;0;SEM_TICKS;0\r\n"); continue; }
      totSrc += n;

      int before = 0;
      if(InpSkipDone)
        {
         MqlTick dst[];
         int e2 = 0;
         before = TD_Read(InpTarget, dst, a, b, e2);
         if(before < 0) before = 0;
         ArrayFree(dst);
         if(before == n)
           {
            skipped++;
            FileWriteString(h, TD_Date(d) + ";" + IntegerToString(n) + ";" + IntegerToString(before) + ";0;JA_IGUAL;0\r\n");
            PrintFormat("LZ_BuildRealSymbol | %s ja igual (%d ticks), pulado", TD_Date(d), n);
            ArrayFree(src);
            continue;
           }
        }

      ResetLastError();
      int added = CustomTicksReplace(InpTarget, (long)a, (long)b, src);
      int e3 = (added < 0 ? GetLastError() : 0);
      if(added < 0) failed++; else { built++; totNew += added; }
      FileWriteString(h, TD_Date(d) + ";" + IntegerToString(n) + ";" + IntegerToString(before) + ";" + IntegerToString(added) + ";" +
                      (added < 0 ? "ERRO_GRAVACAO" : "GRAVADO") + ";" + IntegerToString(e3) + "\r\n");
      FileFlush(h);
      PrintFormat("LZ_BuildRealSymbol | %s origem=%d gravados=%d%s", TD_Date(d), n, added, added < 0 ? StringFormat(" ERRO %d", e3) : "");
      ArrayFree(src);
     }
   FileClose(h);
   SymbolSelect(InpTarget, true);
   PrintFormat("LZ_BuildRealSymbol | FIM %s: %d dias uteis: %d gravados, %d pulados (ja iguais), %d sem ticks, %d com erro. Ticks origem=%I64d gravados=%I64d%s",
               InpTarget, days, built, skipped, empty, failed, totSrc, totNew, stopped ? " - INTERROMPIDO (rode de novo para continuar)" : "");
   PrintFormat("LZ_BuildRealSymbol | Detalhe por dia: MQL5\\Files\\%s", csv);
  }
//+------------------------------------------------------------------+
