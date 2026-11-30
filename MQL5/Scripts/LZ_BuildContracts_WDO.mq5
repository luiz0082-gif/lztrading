//+------------------------------------------------------------------+
//| LZ_BuildContracts_WDO.mq5 - monta, a partir de uma data, um simbolo   |
//| customizado COM TICKS REAIS (bid, ask, last, volume, flags) para  |
//| CADA contrato de futuro (ex.: WING26, WINJ26, ...) e um simbolo   |
//| CONTINUO (rolagem pelo contrato mais negociado de cada dia).      |
//|                                                                  |
//| Por que: o WIN$N do terminal so tem negocios (bid=ask=0) e o      |
//| tester da corretora descarta os ticks reais; so contrato com      |
//| bid/ask reais serve para testar EA de tick.                       |
//|                                                                  |
//| - Tenta cada contrato da lista. Se o servidor nao fornece o       |
//|   contrato (vencido/removido) ou nao tem ticks, so registra.      |
//| - Rolagem automatica: em cada dia usa o contrato com mais ticks   |
//|   validos de bid/ask (>= 50% do dia). Nao depende de data de      |
//|   vencimento.                                                     |
//| - Pode ser rodado de novo: dias ja iguais sao pulados.            |
//| - NAO envia ordens, NAO mexe em EA, NAO apaga simbolos existentes.|
//| Resultados em MQL5\Files: LZ_BuildContracts_WDO_resumo.csv (por       |
//| contrato) e LZ_BuildContracts_WDO_dias.csv (por dia e contrato).      |
//| LZ Trading                                                        |
//+------------------------------------------------------------------+
#property copyright   "LZ Trading"
#property version     "1.00"
#property script_show_inputs
#property description "Monta simbolos customizados com ticks reais (bid/ask/last) de cada contrato de futuro e um continuo com rolagem pelo contrato mais negociado. Nao envia ordens."

input group "══════ 01 | CONTRATOS ══════"
input string   InpPrefix  = "WDO";                      // Prefixo do ativo (WIN, WDO...)
input string   InpCodes   = "X26,Z26"; // Codigos dos contratos separados por virgula
input string   InpSuffix  = "_R";                       // Sufixo do simbolo customizado de cada contrato
input string   InpGroup   = "Custom\\LZ";               // Grupo dos simbolos customizados

input group "══════ 02 | CONTINUO ══════"
input bool     InpBuildPerContract = true;              // Gravar um simbolo para cada contrato
input bool     InpBuildComposite   = true;              // Gravar o continuo com rolagem pelo contrato mais negociado
input string   InpComposite        = "WDO_ROLL_R";      // Nome do simbolo continuo
input double   InpMinBidAskPct     = 50.0;              // % minima de ticks com bid/ask validos para o contrato ser candidato no dia

input group "══════ 03 | PERIODO ══════"
input string   InpFrom     = "2026.07.01";              // Data inicial por contrato (aaaa.mm.dd)
input string   InpCompFrom = "2026.10.01";              // Data inicial do continuo (vazio = igual a anterior)
input string   InpTo       = "";                        // Data final, inclusive (vazio = hoje)
input int      InpStartMin = 8 * 60 + 30;               // Inicio do dia gravado, minutos (08:30 = 510), horario do servidor
input int      InpEndMin   = 18 * 60 + 30;              // Fim do dia gravado, minutos (18:30 = 1110)

input group "══════ 04 | EXECUCAO ══════"
input bool     InpSkipDone = true;                      // Pular o dia se o destino ja tem a mesma quantidade de ticks
input int      InpRetries  = 4;                         // Tentativas ao ler um dia (1 s cada) enquanto o terminal carrega os ticks

string g_code[];
string g_src[];
string g_dst[];
bool   g_ok[];          // simbolo de origem existe/selecionado
bool   g_made[];        // simbolo customizado do contrato ja criado
int    g_nc = 0;
bool   g_compMade = false;

// acumuladores por contrato
int    g_cDays[], g_cBuilt[], g_cSkipped[];
long   g_cTicks[], g_cBA[];
string g_cFirst[], g_cLast[];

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

int TD_ValidBidAsk(const MqlTick &arr[], const int n)
  {
   int c = 0;
   for(int i = 0; i < n; i++)
      if(arr[i].bid > 0.0 && arr[i].ask > arr[i].bid) c++;
   return c;
  }

//--- grava o dia no simbolo customizado (cria se preciso); devolve status
string TD_Write(const string target, const string originForProps, bool &made, MqlTick &arr[], const int n, const ulong a, const ulong b, int &added)
  {
   added = 0;
   if(!made)
     {
      if(!SymbolSelect(target, true))
        {
         ResetLastError();
         if(!CustomSymbolCreate(target, InpGroup, originForProps))
           { PrintFormat("LZ_BuildContracts_WDO | ERRO ao criar %s (erro %d)", target, GetLastError()); return "ERRO_CRIAR"; }
         SymbolSelect(target, true);
         PrintFormat("LZ_BuildContracts_WDO | simbolo %s criado a partir de %s", target, originForProps);
        }
      made = true;
     }
   if(InpSkipDone)
     {
      MqlTick dst[];
      int e = 0;
      int before = TD_Read(target, dst, a, b, e);
      ArrayFree(dst);
      if(before == n) return "JA_IGUAL";
     }
   ResetLastError();
   added = CustomTicksReplace(target, (long)a, (long)b, arr);
   if(added < 0) { PrintFormat("LZ_BuildContracts_WDO | ERRO ao gravar %s (erro %d)", target, GetLastError()); return "ERRO_GRAVACAO"; }
   return "GRAVADO";
  }

void OnStart()
  {
   if(InpStartMin < 0 || InpEndMin > 1440 || InpStartMin >= InpEndMin) { Print("LZ_BuildContracts_WDO | ERRO: janela do dia invalida"); return; }
   string parts[];
   g_nc = StringSplit(InpCodes, ',', parts);
   if(g_nc <= 0) { Print("LZ_BuildContracts_WDO | ERRO: lista de contratos vazia"); return; }
   ArrayResize(g_code, g_nc); ArrayResize(g_src, g_nc); ArrayResize(g_dst, g_nc); ArrayResize(g_ok, g_nc); ArrayResize(g_made, g_nc);
   ArrayResize(g_cDays, g_nc); ArrayResize(g_cBuilt, g_nc); ArrayResize(g_cSkipped, g_nc);
   ArrayResize(g_cTicks, g_nc); ArrayResize(g_cBA, g_nc); ArrayResize(g_cFirst, g_nc); ArrayResize(g_cLast, g_nc);
   string absent = "";
   for(int c = 0; c < g_nc; c++)
     {
      StringTrimLeft(parts[c]); StringTrimRight(parts[c]);
      g_code[c] = parts[c];
      g_src[c]  = InpPrefix + g_code[c];
      g_dst[c]  = g_src[c] + InpSuffix;
      g_ok[c]   = SymbolSelect(g_src[c], true);
      g_made[c] = false;
      g_cDays[c] = 0; g_cBuilt[c] = 0; g_cSkipped[c] = 0; g_cTicks[c] = 0; g_cBA[c] = 0; g_cFirst[c] = ""; g_cLast[c] = "";
      if(!g_ok[c]) absent += " " + g_src[c];
     }
   if(absent != "") PrintFormat("LZ_BuildContracts_WDO | contratos que o servidor/terminal NAO conhece (seguem no resumo como SIMBOLO_NAO_EXISTE):%s", absent);

   datetime d0 = TD_DayFloor(StringToTime(InpFrom));
   datetime d1 = TD_DayFloor(InpTo == "" ? TimeCurrent() : StringToTime(InpTo));
   datetime dc = (InpCompFrom == "" ? d0 : TD_DayFloor(StringToTime(InpCompFrom)));
   if(d0 <= 0 || d1 < d0 || dc <= 0) { Print("LZ_BuildContracts_WDO | ERRO: datas invalidas (use aaaa.mm.dd)"); return; }

   int hD = FileOpen("LZ_BuildContracts_WDO_dias.csv", FILE_WRITE | FILE_TXT | FILE_ANSI);
   if(hD == INVALID_HANDLE) { PrintFormat("LZ_BuildContracts_WDO | ERRO ao criar CSV por dia (erro %d)", GetLastError()); return; }
   FileWriteString(hD, "data;contrato;ticks;ticks_bid_ask_validos;pct_bid_ask;status_contrato;escolhido_no_continuo;status_continuo\r\n");

   PrintFormat("LZ_BuildContracts_WDO | INICIO %s%s de %s a %s, contratos=%s, por_contrato=%s, continuo=%s (%s)",
               InpPrefix, "*", TD_Date(d0), TD_Date(d1), InpCodes, InpBuildPerContract ? "S" : "N", InpBuildComposite ? "S" : "N", InpComposite);

   int  days = 0, compBuilt = 0, compSkipped = 0, compNone = 0;
   long compTicks = 0;
   bool stopped = false;
   string compCount = "";
   // continuo herda as propriedades do ultimo contrato existente da lista (o mais novo)
   int  propSrc = 0;
   for(int c = 0; c < g_nc; c++)
      if(g_ok[c]) propSrc = c;
   int  compPick[];
   ArrayResize(compPick, g_nc);
   ArrayInitialize(compPick, 0);

   for(datetime d = d0; d <= d1; d += 86400)
     {
      if(IsStopped()) { stopped = true; break; }
      MqlDateTime dt;
      TimeToStruct(d, dt);
      if(dt.day_of_week == 0 || dt.day_of_week == 6) continue;
      days++;
      ulong a = (ulong)(d + InpStartMin * 60) * 1000;
      ulong b = (ulong)(d + InpEndMin * 60) * 1000 - 1;

      int    dn[], dba[];
      string dst[];
      ArrayResize(dn, g_nc); ArrayResize(dba, g_nc); ArrayResize(dst, g_nc);
      ArrayInitialize(dn, 0); ArrayInitialize(dba, 0);
      int best = -1;
      double bestScore = 0.0;

      // passo 1: cada contrato no dia
      for(int c = 0; c < g_nc; c++)
        {
         dst[c] = "";
         if(!g_ok[c]) continue;
         MqlTick arr[];
         int err = 0;
         int n = TD_Read(g_src[c], arr, a, b, err);
         if(n < 0) { dst[c] = "ERRO_LEITURA"; continue; }
         if(n == 0) continue;
         int ba = TD_ValidBidAsk(arr, n);
         dn[c] = n; dba[c] = ba;
         g_cDays[c]++; g_cTicks[c] += n; g_cBA[c] += ba;
         if(g_cFirst[c] == "") g_cFirst[c] = TD_Date(d);
         g_cLast[c] = TD_Date(d);
         double pct = 100.0 * ba / n;
         // so contrato com bid/ask real grava (nao grava contrato so de negocios)
         if(InpBuildPerContract && ba > 0)
           {
            int added = 0;
            dst[c] = TD_Write(g_dst[c], g_src[c], g_made[c], arr, n, a, b, added);
            if(dst[c] == "GRAVADO") g_cBuilt[c]++;
            if(dst[c] == "JA_IGUAL") g_cSkipped[c]++;
           }
         else if(ba == 0) dst[c] = "SEM_BID_ASK";
         if(pct >= InpMinBidAskPct && (double)ba > bestScore) { bestScore = (double)ba; best = c; }
         ArrayFree(arr);
        }

      // passo 2: continuo com o contrato mais negociado do dia
      string compStatus = "";
      bool compDay = (InpBuildComposite && d >= dc);
      if(!compDay) best = -1;
      if(compDay)
        {
         if(best < 0) { compNone++; compStatus = "SEM_CONTRATO_VALIDO"; }
         else
           {
            MqlTick arr2[];
            int err2 = 0;
            int n2 = TD_Read(g_src[best], arr2, a, b, err2);
            if(n2 <= 0) { compStatus = "ERRO_LEITURA"; }
            else
              {
               int added2 = 0;
               compStatus = TD_Write(InpComposite, g_src[propSrc], g_compMade, arr2, n2, a, b, added2);
               if(compStatus == "GRAVADO") { compBuilt++; compTicks += added2; }
               else if(compStatus == "JA_IGUAL") compSkipped++;
               compPick[best]++;
              }
            ArrayFree(arr2);
           }
        }

      string line = "";
      for(int c = 0; c < g_nc; c++)
        {
         if(!g_ok[c] || dn[c] == 0) continue;
         FileWriteString(hD, TD_Date(d) + ";" + g_src[c] + ";" + IntegerToString(dn[c]) + ";" + IntegerToString(dba[c]) + ";" +
                         DoubleToString(100.0 * dba[c] / dn[c], 1) + ";" + dst[c] + ";" + (c == best ? "S" : "N") + ";" + (c == best ? compStatus : "") + "\r\n");
         line += StringFormat(" %s=%d(%.0f%%)", g_code[c], dn[c], 100.0 * dba[c] / dn[c]);
        }
      if(compDay && best < 0) FileWriteString(hD, TD_Date(d) + ";-;0;0;0;-;-;" + compStatus + "\r\n");
      FileFlush(hD);
      PrintFormat("LZ_BuildContracts_WDO | %s%s -> continuo: %s %s", TD_Date(d), line == "" ? " (nenhum contrato com ticks)" : line,
                  best >= 0 ? g_src[best] : "nenhum", compStatus);
     }
   FileClose(hD);

   // continuo nao vence: sem inicio/vencimento herdados do contrato
   if(InpBuildComposite && g_compMade)
     {
      ResetLastError();
      bool okS = CustomSymbolSetInteger(InpComposite, SYMBOL_START_TIME, 0);
      bool okE = CustomSymbolSetInteger(InpComposite, SYMBOL_EXPIRATION_TIME, 0);
      if(!okS || !okE)
         PrintFormat("LZ_BuildContracts_WDO | ERRO ao limpar inicio/vencimento de %s (erro %d)", InpComposite, GetLastError());
     }

   // resumo por contrato
   int hS = FileOpen("LZ_BuildContracts_WDO_resumo.csv", FILE_WRITE | FILE_TXT | FILE_ANSI);
   if(hS != INVALID_HANDLE)
     {
      FileWriteString(hS, "contrato;simbolo_destino;existe_no_terminal;dias_com_ticks;ticks;ticks_bid_ask_validos;pct_bid_ask;primeiro_dia;ultimo_dia;dias_gravados;dias_ja_iguais;dias_usados_no_continuo\r\n");
      for(int c = 0; c < g_nc; c++)
         FileWriteString(hS, g_src[c] + ";" + g_dst[c] + ";" + (g_ok[c] ? "S" : "SIMBOLO_NAO_EXISTE") + ";" + IntegerToString(g_cDays[c]) + ";" +
                         IntegerToString(g_cTicks[c]) + ";" + IntegerToString(g_cBA[c]) + ";" +
                         (g_cTicks[c] > 0 ? DoubleToString(100.0 * g_cBA[c] / g_cTicks[c], 1) : "0.0") + ";" + g_cFirst[c] + ";" + g_cLast[c] + ";" +
                         IntegerToString(g_cBuilt[c]) + ";" + IntegerToString(g_cSkipped[c]) + ";" + IntegerToString(compPick[c]) + "\r\n");
      FileClose(hS);
     }

   PrintFormat("LZ_BuildContracts_WDO | FIM: %d dias uteis%s", days, stopped ? " - INTERROMPIDO (rode de novo para continuar)" : "");
   for(int c = 0; c < g_nc; c++)
      PrintFormat("LZ_BuildContracts_WDO | %s: %s | dias com ticks=%d, ticks=%I64d, bid/ask validos=%s%%, de %s a %s, gravados=%d, ja iguais=%d, usado no continuo=%d dias",
                  g_src[c], g_ok[c] ? "existe" : "NAO EXISTE no servidor/terminal", g_cDays[c], g_cTicks[c],
                  g_cTicks[c] > 0 ? DoubleToString(100.0 * g_cBA[c] / g_cTicks[c], 1) : "0", g_cFirst[c], g_cLast[c], g_cBuilt[c], g_cSkipped[c], compPick[c]);
   if(InpBuildComposite)
      PrintFormat("LZ_BuildContracts_WDO | continuo %s: %d dias gravados (%I64d ticks), %d ja iguais, %d sem contrato valido", InpComposite, compBuilt, compTicks, compSkipped, compNone);
   Print("LZ_BuildContracts_WDO | Detalhes: MQL5\\Files\\LZ_BuildContracts_WDO_resumo.csv e LZ_BuildContracts_WDO_dias.csv");
  }
//+------------------------------------------------------------------+
