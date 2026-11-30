//+------------------------------------------------------------------+
//| LZ_BuildQuotedSymbol_WDO.mq5 - simbolo customizado com BID/ASK        |
//| ESTIMADOS a partir de uma serie so de negocios (ex.: WIN$N, que   |
//| no terminal tem bid=ask=0).                                       |
//|                                                                  |
//| O PRECO DE NEGOCIO (last), o volume e o horario sao os REAIS.     |
//| So a cotacao e estimada pela regra do tick:                       |
//|   negocio acima do anterior  -> comprou no ask: ask=last,         |
//|                                  bid=last-spread                  |
//|   negocio abaixo do anterior -> vendeu no bid:  bid=last,         |
//|                                  ask=last+spread                  |
//|   negocio igual              -> mantem a cotacao anterior         |
//| O spread e fixo (padrao 1 tick). Os flags de compra/venda tambem  |
//| sao inferidos pela mesma regra.                                   |
//|                                                                  |
//| LIMITES (leia): o spread real abre nos movimentos rapidos e a     |
//| profundidade do livro nao existe. Um teste neste simbolo e uma    |
//| APROXIMACAO OTIMISTA da execucao real, nao a execucao real.       |
//| O script mede essa diferenca num simbolo que tem cotacao real     |
//| (InpValidateSymbol, ex.: WINZ26): acerto do lado do negocio,      |
//| distribuicao do spread real e % de bid/ask estimados exatos.      |
//|                                                                  |
//| - Cada tick de origem vira UM tick no destino (mesma contagem).   |
//| - Pode ser rodado de novo: dias ja iguais sao pulados.            |
//| - NAO envia ordens, NAO mexe em EA, NAO altera a origem nem       |
//|   simbolos ja existentes (cria o destino se nao existir).         |
//| Saidas em MQL5\Files: LZ_BuildQuotedSymbol_<destino>.csv (por dia)|
//| e LZ_BuildQuotedSymbol_<destino>_validacao.csv                    |
//| LZ Trading                                                        |
//+------------------------------------------------------------------+
#property copyright   "LZ Trading"
#property version     "1.00"
#property script_show_inputs
#property description "Cria simbolo customizado com bid/ask ESTIMADOS pela regra do tick a partir de ticks so de negocios, e mede o erro contra um simbolo com cotacao real. Nao envia ordens."

input group "══════ 01 | SIMBOLOS ══════"
input string   InpSource  = "WDO$N";       // Origem: serie so de negocios
input string   InpTarget  = "WDO$N_Q";     // Destino: simbolo customizado com bid/ask estimados
input string   InpGroup   = "Custom\\LZ";  // Grupo do simbolo customizado

input group "══════ 02 | ESTIMATIVA DA COTACAO ══════"
input int      InpSpreadTicks = 1;         // Spread assumido, em ticks do ativo (1 tick = 0,5 ponto no WDO)

input group "══════ 03 | PERIODO ══════"
input string   InpFrom     = "2026.01.01"; // Data inicial (aaaa.mm.dd)
input string   InpTo       = "";           // Data final, inclusive (vazio = hoje)
input int      InpStartMin = 8 * 60 + 30;  // Inicio do dia gravado, minutos (08:30 = 510), horario do servidor
input int      InpEndMin   = 18 * 60 + 30; // Fim do dia gravado, minutos (18:30 = 1110)

input group "══════ 04 | VALIDACAO CONTRA COTACAO REAL ══════"
input string   InpValidateSymbol = "WDOZ26"; // Simbolo com bid/ask reais para medir o erro (vazio = nao validar)

input group "══════ 05 | EXECUCAO ══════"
input bool     InpSkipDone = true;         // Pular o dia se o destino ja tem a mesma quantidade de ticks
input int      InpRetries  = 4;            // Tentativas ao ler um dia (1 s cada)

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

//--- aplica a regra do tick; devolve contagens de alta/baixa/igual
void TD_Quote(const MqlTick &src[], const int n, MqlTick &out[], const double tickSize, long &up, long &down, long &eq)
  {
   ArrayResize(out, n);
   double prevLast = 0.0, bid = 0.0, ask = 0.0, prevBid = 0.0, prevAsk = 0.0;
   int side = 0;
   double sp = InpSpreadTicks * tickSize;
   up = 0; down = 0; eq = 0;
   for(int i = 0; i < n; i++)
     {
      out[i] = src[i];
      double last = src[i].last;
      if(last > 0.0)
        {
         if(prevLast <= 0.0)       { bid = last; ask = last + sp; side = 0; eq++; }
         else if(last > prevLast)  { ask = last; bid = last - sp; side = 1; up++; }
         else if(last < prevLast)  { bid = last; ask = last + sp; side = -1; down++; }
         else                      { eq++; }
         prevLast = last;
        }
      if(bid <= 0.0) { bid = (last > 0.0 ? last : 0.0); ask = bid + sp; }
      out[i].bid = bid;
      out[i].ask = ask;
      uint fl = src[i].flags & ~(TICK_FLAG_BUY | TICK_FLAG_SELL);
      if(side > 0) fl |= TICK_FLAG_BUY; else if(side < 0) fl |= TICK_FLAG_SELL;
      if(bid != prevBid || ask != prevAsk) fl |= (TICK_FLAG_BID | TICK_FLAG_ASK);
      out[i].flags = fl;
      prevBid = bid; prevAsk = ask;
     }
  }

//--- mede, num simbolo com cotacao real, quanto a estimativa erra (so ticks de negocio)
struct VStat
  {
   long trades, sp1, sp2, sp3p, sideN, sideOk, bidOk, askOk, withQuote;
   double spSum;
  };

void TD_Validate(const MqlTick &arr[], const int n, const double tickSize, VStat &s)
  {
   double prevLast = 0.0, eBid = 0.0, eAsk = 0.0;
   double sp = InpSpreadTicks * tickSize;
   int eSide = 0;
   for(int i = 0; i < n; i++)
     {
      if((arr[i].flags & TICK_FLAG_LAST) == 0 || arr[i].last <= 0.0) continue;
      double last = arr[i].last;
      if(prevLast <= 0.0)      { eBid = last; eAsk = last + sp; eSide = 0; }
      else if(last > prevLast) { eAsk = last; eBid = last - sp; eSide = 1; }
      else if(last < prevLast) { eBid = last; eAsk = last + sp; eSide = -1; }
      prevLast = last;
      s.trades++;
      int realSide = ((arr[i].flags & TICK_FLAG_BUY) != 0 ? 1 : ((arr[i].flags & TICK_FLAG_SELL) != 0 ? -1 : 0));
      if(realSide != 0 && eSide != 0) { s.sideN++; if(realSide == eSide) s.sideOk++; }
      if(arr[i].bid > 0.0 && arr[i].ask > arr[i].bid)
        {
         s.withQuote++;
         double spt = (arr[i].ask - arr[i].bid) / tickSize;
         s.spSum += spt;
         if(spt < 1.5) s.sp1++; else if(spt < 2.5) s.sp2++; else s.sp3p++;
         if(MathAbs(arr[i].bid - eBid) < tickSize * 0.5) s.bidOk++;
         if(MathAbs(arr[i].ask - eAsk) < tickSize * 0.5) s.askOk++;
        }
     }
  }

void OnStart()
  {
   if(InpSource == InpTarget) { Print("LZ_BuildQuotedSymbol | ERRO: origem e destino sao o mesmo simbolo"); return; }
   if(InpSpreadTicks < 1) { Print("LZ_BuildQuotedSymbol | ERRO: spread deve ser >= 1 tick"); return; }
   if(InpStartMin < 0 || InpEndMin > 1440 || InpStartMin >= InpEndMin) { Print("LZ_BuildQuotedSymbol | ERRO: janela do dia invalida"); return; }
   if(!SymbolSelect(InpSource, true)) { PrintFormat("LZ_BuildQuotedSymbol | ERRO: origem %s nao encontrada", InpSource); return; }
   double tickSize = SymbolInfoDouble(InpSource, SYMBOL_TRADE_TICK_SIZE);
   if(tickSize <= 0.0) { PrintFormat("LZ_BuildQuotedSymbol | ERRO: tick size de %s invalido", InpSource); return; }
   bool doVal = (InpValidateSymbol != "" && SymbolSelect(InpValidateSymbol, true));
   if(InpValidateSymbol != "" && !doVal) PrintFormat("LZ_BuildQuotedSymbol | aviso: %s nao encontrado, sem validacao", InpValidateSymbol);

   datetime d0 = TD_DayFloor(StringToTime(InpFrom));
   datetime d1 = TD_DayFloor(InpTo == "" ? TimeCurrent() : StringToTime(InpTo));
   if(d0 <= 0 || d1 < d0) { Print("LZ_BuildQuotedSymbol | ERRO: datas invalidas (use aaaa.mm.dd)"); return; }

   bool exists = SymbolSelect(InpTarget, true);
   if(!exists)
     {
      ResetLastError();
      if(!CustomSymbolCreate(InpTarget, InpGroup, InpSource))
        { PrintFormat("LZ_BuildQuotedSymbol | ERRO ao criar %s (erro %d)", InpTarget, GetLastError()); return; }
      SymbolSelect(InpTarget, true);
      PrintFormat("LZ_BuildQuotedSymbol | simbolo %s criado a partir de %s", InpTarget, InpSource);
     }
   else PrintFormat("LZ_BuildQuotedSymbol | simbolo %s ja existe: atualizando", InpTarget);

   int h = FileOpen("LZ_BuildQuotedSymbol_" + InpTarget + ".csv", FILE_WRITE | FILE_TXT | FILE_ANSI);
   if(h == INVALID_HANDLE) { PrintFormat("LZ_BuildQuotedSymbol | ERRO ao criar CSV (erro %d)", GetLastError()); return; }
   FileWriteString(h, "data;ticks_origem;ticks_destino_antes;ticks_gravados;negocios_acima;negocios_abaixo;negocios_iguais;status;erro\r\n");
   int hv = INVALID_HANDLE;
   if(doVal)
     {
      hv = FileOpen("LZ_BuildQuotedSymbol_" + InpTarget + "_validacao.csv", FILE_WRITE | FILE_TXT | FILE_ANSI);
      if(hv != INVALID_HANDLE)
         FileWriteString(hv, "data;negocios;com_cotacao_real;pct_spread_1tick;pct_spread_2ticks;pct_spread_3mais;spread_medio_ticks;"
                             "lado_comparavel;pct_lado_certo;pct_bid_exato;pct_ask_exato\r\n");
     }

   PrintFormat("LZ_BuildQuotedSymbol | INICIO %s -> %s (spread %d tick(s) de %s), de %s a %s, validacao=%s",
               InpSource, InpTarget, InpSpreadTicks, DoubleToString(tickSize, 1), TD_Date(d0), TD_Date(d1), doVal ? InpValidateSymbol : "nao");

   int days = 0, built = 0, skipped = 0, empty = 0, failed = 0;
   long totSrc = 0, totNew = 0;
   VStat tot;
   ZeroMemory(tot);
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
      MqlTick src[], out[];
      int err = 0;
      int n = TD_Read(InpSource, src, a, b, err);
      if(n < 0) { failed++; FileWriteString(h, TD_Date(d) + ";0;0;0;0;0;0;ERRO_LEITURA;" + IntegerToString(err) + "\r\n"); continue; }
      if(n == 0) { empty++; FileWriteString(h, TD_Date(d) + ";0;0;0;0;0;0;SEM_TICKS;0\r\n"); continue; }
      totSrc += n;

      int before = 0;
      if(InpSkipDone)
        {
         MqlTick dst[];
         int e2 = 0;
         before = TD_Read(InpTarget, dst, a, b, e2);
         if(before < 0) before = 0;
         ArrayFree(dst);
        }
      long up = 0, down = 0, eq = 0;
      string status;
      int added = 0, e3 = 0;
      if(InpSkipDone && before == n) { status = "JA_IGUAL"; skipped++; }
      else
        {
         TD_Quote(src, n, out, tickSize, up, down, eq);
         ResetLastError();
         added = CustomTicksReplace(InpTarget, (long)a, (long)b, out);
         if(added < 0) { e3 = GetLastError(); status = "ERRO_GRAVACAO"; failed++; }
         else { status = "GRAVADO"; built++; totNew += added; }
        }
      FileWriteString(h, TD_Date(d) + ";" + IntegerToString(n) + ";" + IntegerToString(before) + ";" + IntegerToString(added) + ";" +
                      IntegerToString(up) + ";" + IntegerToString(down) + ";" + IntegerToString(eq) + ";" + status + ";" + IntegerToString(e3) + "\r\n");
      FileFlush(h);
      PrintFormat("LZ_BuildQuotedSymbol | %s origem=%d %s%s", TD_Date(d), n, status, status == "GRAVADO" ? StringFormat(" gravados=%d", added) : "");

      // validacao do dia contra cotacao real
      if(doVal && hv != INVALID_HANDLE)
        {
         MqlTick vt[];
         int e4 = 0;
         int nv = TD_Read(InpValidateSymbol, vt, a, b, e4);
         if(nv > 0)
           {
            VStat s;
            ZeroMemory(s);
            TD_Validate(vt, nv, tickSize, s);
            if(s.withQuote > 0)
              {
               FileWriteString(hv, TD_Date(d) + ";" + IntegerToString(s.trades) + ";" + IntegerToString(s.withQuote) + ";" +
                               DoubleToString(100.0 * s.sp1 / s.withQuote, 1) + ";" + DoubleToString(100.0 * s.sp2 / s.withQuote, 1) + ";" +
                               DoubleToString(100.0 * s.sp3p / s.withQuote, 1) + ";" + DoubleToString(s.spSum / s.withQuote, 2) + ";" +
                               IntegerToString(s.sideN) + ";" + (s.sideN > 0 ? DoubleToString(100.0 * s.sideOk / s.sideN, 1) : "") + ";" +
                               DoubleToString(100.0 * s.bidOk / s.withQuote, 1) + ";" + DoubleToString(100.0 * s.askOk / s.withQuote, 1) + "\r\n");
               FileFlush(hv);
               tot.trades += s.trades; tot.withQuote += s.withQuote; tot.sp1 += s.sp1; tot.sp2 += s.sp2; tot.sp3p += s.sp3p;
               tot.sideN += s.sideN; tot.sideOk += s.sideOk; tot.bidOk += s.bidOk; tot.askOk += s.askOk; tot.spSum += s.spSum;
              }
           }
         ArrayFree(vt);
        }
      ArrayFree(src);
      ArrayFree(out);
     }
   FileClose(h);
   if(hv != INVALID_HANDLE) FileClose(hv);
   SymbolSelect(InpTarget, true);
   ResetLastError();
   bool okS = CustomSymbolSetInteger(InpTarget, SYMBOL_START_TIME, 0);
   bool okE = CustomSymbolSetInteger(InpTarget, SYMBOL_EXPIRATION_TIME, 0);
   if(!okS || !okE) PrintFormat("LZ_BuildQuotedSymbol | ERRO ao limpar inicio/vencimento de %s (erro %d)", InpTarget, GetLastError());

   PrintFormat("LZ_BuildQuotedSymbol | FIM %s: %d dias uteis: %d gravados, %d ja iguais, %d sem ticks, %d com erro. Ticks origem=%I64d gravados=%I64d%s",
               InpTarget, days, built, skipped, empty, failed, totSrc, totNew, stopped ? " - INTERROMPIDO (rode de novo para continuar)" : "");
   if(tot.withQuote > 0)
     {
      PrintFormat("LZ_BuildQuotedSymbol | VALIDACAO contra %s (%I64d negocios com cotacao real):", InpValidateSymbol, tot.withQuote);
      PrintFormat("LZ_BuildQuotedSymbol |   spread real no momento do negocio: 1 tick=%s%%, 2 ticks=%s%%, 3+ ticks=%s%%, medio=%s ticks (estimativa usa %d)",
                  DoubleToString(100.0 * tot.sp1 / tot.withQuote, 1), DoubleToString(100.0 * tot.sp2 / tot.withQuote, 1),
                  DoubleToString(100.0 * tot.sp3p / tot.withQuote, 1), DoubleToString(tot.spSum / tot.withQuote, 2), InpSpreadTicks);
      PrintFormat("LZ_BuildQuotedSymbol |   lado do negocio pela regra do tick: acerto %s%% em %I64d negocios com lado real",
                  tot.sideN > 0 ? DoubleToString(100.0 * tot.sideOk / tot.sideN, 1) : "-", tot.sideN);
      PrintFormat("LZ_BuildQuotedSymbol |   bid estimado igual ao real: %s%%, ask estimado igual ao real: %s%%",
                  DoubleToString(100.0 * tot.bidOk / tot.withQuote, 1), DoubleToString(100.0 * tot.askOk / tot.withQuote, 1));
     }
   Print("LZ_BuildQuotedSymbol | Detalhes: MQL5\\Files\\LZ_BuildQuotedSymbol_", InpTarget, ".csv e _validacao.csv");
  }
//+------------------------------------------------------------------+
