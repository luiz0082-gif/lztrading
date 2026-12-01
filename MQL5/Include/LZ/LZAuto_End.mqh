//+------------------------------------------------------------------+
//|                                                 LZAuto_End.mqh   |
//|  Segunda metade do LZAuto (ver LZAuto_Begin.mqh). Incluir na     |
//|  ULTIMA linha do EA.                                             |
//|                                                                  |
//|  Define os handlers reais (OnInit/OnDeinit/OnTick/OnTimer/       |
//|  OnChartEvent): chama primeiro o handler original do EA e depois |
//|  atualiza painel e CSV. Nada aqui decide entrada ou saida.       |
//|                                                                  |
//|  CSVs (pasta MQL5/Files/LZTrading/<EA>/, separador ';'):         |
//|   events/<EA>_events_YYYY-MM.csv   INIT, DEINIT, ORDER_SEND,     |
//|        ORDER_REJECTED, POSITION_MODIFY, BLOCK, POSITION_CLOSE,   |
//|        PAUSE, RESUME, KILL_SWITCH (fechar tudo), DAY_RESET,      |
//|        HEARTBEAT (15 min), WARNING                               |
//|   trades/<EA>_trades_YYYY-MM.csv   1 linha por posicao fechada   |
//|        (entrada, saida, custos, MFE/MAE em pontos)               |
//|   ticks/<EA>_<SIMB>_ticks_YYYY-MM-DD.csv  ticks reais (CopyTicks |
//|        COPY_TICKS_ALL, sem perder ticks entre chamadas). So com  |
//|        InpLzaTicks=true (desligado por padrao: arquivo grande).  |
//|  Somente ASCII.                                                  |
//+------------------------------------------------------------------+
#ifndef LZ_AUTO_END_MQH
#define LZ_AUTO_END_MQH

#ifndef LZ_AUTO_BEGIN_MQH
#error "LZAuto_End.mqh exige LZAuto_Begin.mqh na primeira linha do EA"
#endif

#ifdef LZA_MODEL2
#include <LZ/LZPanelM2Host.mqh>
#define LZA_HOST CLZM2Host
#define LZA_MODEL_TXT "M2"
#else
#include <LZ/LZPanelM1Host.mqh>
#define LZA_HOST CLZM1Host
#define LZA_MODEL_TXT "M1"
#endif

input group "=== CSV LZ (PADRAO) ==="
input bool InpLzaCsv   = true;    // CSV: gravar events e trades (MQL5/Files/LZTrading)
input bool InpLzaTicks = false;   // CSV: gravar TICKS REAIS (1 arquivo/dia, grande)

#ifndef LZA_EA_VER
#define LZA_EA_VER ""
#endif

//==================================================================
// Estado do End
//==================================================================
LZA_HOST g_lza_ui;
CTrade   g_lza_trade;
bool     g_lza_uiOn       = false;
string   g_lza_gvPause    = "";
string   g_lza_gvScan     = "";
string   g_lza_gvMagic    = "";
ulong    g_lza_lastPostMs = 0;
ulong    g_lza_lastScanMs = 0;
datetime g_lza_lastHb     = 0;
int      g_lza_dayKey     = 0;
datetime g_lza_scanFrom   = 0;
ulong    g_lza_done[256];
int      g_lza_doneN      = 0;
int      g_lza_doneIx     = 0;
int      g_lza_hTrd       = INVALID_HANDLE;
string   g_lza_trdFile    = "";
//--- MFE/MAE por posicao (preco)
ulong    g_lza_tPos[64];
double   g_lza_tBest[64], g_lza_tWorst[64];
int      g_lza_tN         = 0;
//--- ticks
int      g_lza_hTk        = INVALID_HANDLE;
string   g_lza_tkFile     = "";
long     g_lza_tkLastMsc  = 0;
int      g_lza_tkSkip     = 0;

//==================================================================
// Utilitarios
//==================================================================
bool LZA_IsTesterFast()
{
   return (MQLInfoInteger(MQL_TESTER) || MQLInfoInteger(MQL_OPTIMIZATION)) && !MQLInfoInteger(MQL_VISUAL_MODE);
}

int LZA_DayKey(const datetime t)
{
   MqlDateTime m; TimeToStruct(t, m);
   return m.year * 10000 + m.mon * 100 + m.day;
}

string LZA_Key()
{
   string k = g_lza_name + "_" + _Symbol;
   StringReplace(k, " ", "_");
   return k;
}

//==================================================================
// Rastreio de MFE/MAE (so posicoes do EA; custo: 1 laco por tick)
//==================================================================
void LZA_TrackPositions()
{
   int total = PositionsTotal();
   if(total == 0) return;
   for(int i = total - 1; i >= 0; i--)
   {
      ulong tk = PositionGetTicket(i);
      if(tk == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if(!LZA_MagicOk(PositionGetInteger(POSITION_MAGIC))) continue;
      ulong pid = (ulong)PositionGetInteger(POSITION_IDENTIFIER);
      bool buy  = PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY;
      double px = PositionGetDouble(POSITION_PRICE_CURRENT);
      int ix = -1;
      for(int j = 0; j < g_lza_tN; j++) if(g_lza_tPos[j] == pid) { ix = j; break; }
      if(ix < 0)
      {
         if(g_lza_tN >= 64) continue;
         ix = g_lza_tN++;
         g_lza_tPos[ix] = pid;
         double op = PositionGetDouble(POSITION_PRICE_OPEN);
         g_lza_tBest[ix] = op; g_lza_tWorst[ix] = op;
      }
      if(buy)  { if(px > g_lza_tBest[ix]) g_lza_tBest[ix] = px; if(px < g_lza_tWorst[ix]) g_lza_tWorst[ix] = px; }
      else     { if(px < g_lza_tBest[ix]) g_lza_tBest[ix] = px; if(px > g_lza_tWorst[ix]) g_lza_tWorst[ix] = px; }
   }
}

bool LZA_TrackTake(const ulong pid, double &best, double &worst)
{
   for(int j = 0; j < g_lza_tN; j++)
   {
      if(g_lza_tPos[j] != pid) continue;
      best = g_lza_tBest[j]; worst = g_lza_tWorst[j];
      g_lza_tN--;
      g_lza_tPos[j] = g_lza_tPos[g_lza_tN]; g_lza_tBest[j] = g_lza_tBest[g_lza_tN]; g_lza_tWorst[j] = g_lza_tWorst[g_lza_tN];
      return true;
   }
   return false;
}

//==================================================================
// CSV de TRADES (1 linha por posicao fechada)
//==================================================================
bool LZA_TrdOpen()
{
   MqlDateTime t; TimeToStruct(TimeTradeServer(), t);
   string f = StringFormat("%s\\trades\\%s_trades_%04d-%02d.csv", g_lza_dir, g_lza_name, t.year, t.mon);
   if(f == g_lza_trdFile && g_lza_hTrd != INVALID_HANDLE) return true;
   if(g_lza_hTrd != INVALID_HANDLE) { FileClose(g_lza_hTrd); g_lza_hTrd = INVALID_HANDLE; }
   int h = FileOpen(f, FILE_READ | FILE_WRITE | FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_TXT | FILE_ANSI);
   if(h == INVALID_HANDLE) return false;
   FileSeek(h, 0, SEEK_END);
   if(FileTell(h) == 0)
      FileWriteString(h, "schema_version;trade_id;ea_name;ea_version;symbol;timeframe;magic;direction;entry_time;exit_time;"
                         "duration_sec;volume;entry_price;exit_price;initial_sl;initial_tp;final_sl;final_tp;gross_profit;"
                         "commission;swap;fee;net_profit;mfe_points;mae_points;mfe_price;mae_price;exit_reason;deal_reason;"
                         "exit_deals;session;day_of_week;account_currency;comment\r\n");
   g_lza_hTrd = h; g_lza_trdFile = f;
   return true;
}

bool LZA_IsDone(const ulong pid)
{
   for(int i = 0; i < g_lza_doneN; i++) if(g_lza_done[i] == pid) return true;
   return false;
}

void LZA_MarkDone(const ulong pid)
{
   g_lza_done[g_lza_doneIx] = pid;
   g_lza_doneIx = (g_lza_doneIx + 1) % 256;
   if(g_lza_doneN < 256) g_lza_doneN++;
}

string LZA_ExitReason(const long r)
{
   switch((int)r)
   {
      case DEAL_REASON_TP:     return "TP";
      case DEAL_REASON_SL:     return "SL";
      case DEAL_REASON_SO:     return "EMERGENCY";
      case DEAL_REASON_CLIENT: return "MANUAL";
      case DEAL_REASON_MOBILE: return "MANUAL";
      case DEAL_REASON_WEB:    return "MANUAL";
   }
   return "UNKNOWN";   // fechamento pelo EA: o motivo fica no log/CSV proprio do EA
}

string LZA_DealReasonStr(const long r)
{
   string s = EnumToString((ENUM_DEAL_REASON)r);
   StringReplace(s, "DEAL_REASON_", "");
   return s;
}

//--- grava a posicao 'pid' se ela ja estiver fechada. Devolve o horario de saida (0 = nao gravou)
datetime LZA_WriteTrade(const ulong pid)
{
   if(!HistorySelectByPosition(pid)) return 0;
   int n = HistoryDealsTotal();
   if(n <= 0) return 0;
   datetime tin = 0, tout = 0; double vin = 0, pin = 0, vout = 0, pout = 0;
   double gross = 0, comm = 0, swp = 0, fee = 0, fsl = 0, ftp = 0;
   long dir = -1, reason = -1, mg = -1; int outs = 0; ulong inOrder = 0; string cmt = "";
   for(int i = 0; i < n; i++)
   {
      ulong d = HistoryDealGetTicket(i);
      if(d == 0) continue;
      long entry = HistoryDealGetInteger(d, DEAL_ENTRY);
      long dt    = HistoryDealGetInteger(d, DEAL_TYPE);
      if(dt != DEAL_TYPE_BUY && dt != DEAL_TYPE_SELL) continue;
      double v = HistoryDealGetDouble(d, DEAL_VOLUME), p = HistoryDealGetDouble(d, DEAL_PRICE);
      datetime t = (datetime)HistoryDealGetInteger(d, DEAL_TIME);
      comm += HistoryDealGetDouble(d, DEAL_COMMISSION);
      swp  += HistoryDealGetDouble(d, DEAL_SWAP);
      fee  += HistoryDealGetDouble(d, DEAL_FEE);
      gross += HistoryDealGetDouble(d, DEAL_PROFIT);
      if(entry == DEAL_ENTRY_IN)
      {
         if(tin == 0) { tin = t; dir = dt; inOrder = (ulong)HistoryDealGetInteger(d, DEAL_ORDER); cmt = HistoryDealGetString(d, DEAL_COMMENT); mg = HistoryDealGetInteger(d, DEAL_MAGIC); }
         vin += v; pin += v * p;
      }
      else
      {
         tout = t; vout += v; pout += v * p; outs++;
         reason = HistoryDealGetInteger(d, DEAL_REASON);
         fsl = HistoryDealGetDouble(d, DEAL_SL); ftp = HistoryDealGetDouble(d, DEAL_TP);
         if(tin == 0) { dir = (dt == DEAL_TYPE_BUY ? DEAL_TYPE_SELL : DEAL_TYPE_BUY); }
         if(mg < 0) mg = HistoryDealGetInteger(d, DEAL_MAGIC);
      }
   }
   if(outs == 0 || tout == 0) return 0;
   double isl = 0, itp = 0;
   if(inOrder > 0 && HistoryOrderSelect(inOrder))
   {
      isl = HistoryOrderGetDouble(inOrder, ORDER_SL);
      itp = HistoryOrderGetDouble(inOrder, ORDER_TP);
   }
   double ein = vin > 0 ? pin / vin : 0, eout = vout > 0 ? pout / vout : 0;
   bool buy = (dir == DEAL_TYPE_BUY);
   double pt = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
   double best = 0, worst = 0; string mfeP = "", maeP = "", mfeX = "", maeX = "";
   if(LZA_TrackTake(pid, best, worst) && pt > 0 && ein > 0)
   {
      double mfe = buy ? best - ein : ein - best;
      double mae = buy ? ein - worst : worst - ein;
      if(mfe < 0) mfe = 0; if(mae < 0) mae = 0;
      mfeP = LZA_Num(mfe / pt, 1); maeP = LZA_Num(mae / pt, 1);
      mfeX = LZA_Px(best); maeX = LZA_Px(worst);
   }
   MqlDateTime m; TimeToStruct(tin > 0 ? tin : tout, m);
   string dows[7] = {"SUN", "MON", "TUE", "WED", "THU", "FRI", "SAT"};
   double net = gross + comm + swp + fee;
   if(g_lza_csvOn && LZA_TrdOpen())
   {
      string row = LZA_SCHEMA + ";" + IntegerToString((long)pid) + ";" + LZA_Esc(g_lza_name) + ";" + LZA_Esc(g_lza_ver) + ";" + _Symbol + ";" +
                   StringSubstr(EnumToString((ENUM_TIMEFRAMES)_Period), 7) + ";" + IntegerToString(mg) + ";" + (buy ? "BUY" : "SELL") + ";" +
                   LZA_Ts(tin) + ";" + LZA_Ts(tout) + ";" + (tin > 0 ? IntegerToString((long)(tout - tin)) : "") + ";" +
                   LZA_Num(vout > 0 ? vout : vin, 2) + ";" + LZA_Px(ein) + ";" + LZA_Px(eout) + ";" +
                   LZA_Px(isl) + ";" + LZA_Px(itp) + ";" + LZA_Px(fsl) + ";" + LZA_Px(ftp) + ";" +
                   LZA_Num(gross, 2) + ";" + LZA_Num(comm, 2) + ";" + LZA_Num(swp, 2) + ";" + LZA_Num(fee, 2) + ";" + LZA_Num(net, 2) + ";" +
                   mfeP + ";" + maeP + ";" + mfeX + ";" + maeX + ";" + LZA_ExitReason(reason) + ";" + LZA_DealReasonStr(reason) + ";" +
                   IntegerToString(outs) + ";" + StringFormat("H%02d", m.hour) + ";" + dows[m.day_of_week] + ";" +
                   AccountInfoString(ACCOUNT_CURRENCY) + ";" + LZA_Esc(cmt);
      FileWriteString(g_lza_hTrd, row + "\r\n");
      FileFlush(g_lza_hTrd);
   }
   LZA_Evt("POSITION_CLOSE", "INFO", g_lza_paused ? "PAUSED" : "ACTIVE", LZA_ExitReason(reason),
           StringFormat("position=%I64u | %s | vol=%.2f | net=%.2f | deal_reason=%s", pid, buy ? "BUY" : "SELL",
                        vout, net, LZA_DealReasonStr(reason)));
   return tout;
}

//--- procura posicoes do EA que fecharam desde a ultima varredura
void LZA_ScanTrades()
{
   if(g_lza_magic < 0) return;                       // sem magic conhecido nao mistura com outros EAs
   datetime now = TimeTradeServer();
   if(!HistorySelect(g_lza_scanFrom, now + 86400)) return;
   int n = HistoryDealsTotal();
   ulong cand[]; int cn = 0;
   for(int i = 0; i < n; i++)
   {
      ulong d = HistoryDealGetTicket(i);
      if(d == 0) continue;
      long entry = HistoryDealGetInteger(d, DEAL_ENTRY);
      if(entry != DEAL_ENTRY_OUT && entry != DEAL_ENTRY_INOUT && entry != DEAL_ENTRY_OUT_BY) continue;
      if(HistoryDealGetString(d, DEAL_SYMBOL) != _Symbol) continue;
      if(HistoryDealGetInteger(d, DEAL_MAGIC) != g_lza_magic) continue;
      ulong pid = (ulong)HistoryDealGetInteger(d, DEAL_POSITION_ID);
      if(pid == 0 || LZA_IsDone(pid)) continue;
      bool dup = false;
      for(int k = 0; k < cn; k++) if(cand[k] == pid) { dup = true; break; }
      if(dup) continue;
      ArrayResize(cand, cn + 1, 16); cand[cn++] = pid;
   }
   datetime maxOut = 0;
   for(int k = 0; k < cn; k++)
   {
      if(PositionSelectByTicket(cand[k])) continue;    // ainda aberta (saida parcial)
      datetime t = LZA_WriteTrade(cand[k]);
      if(t > 0) { LZA_MarkDone(cand[k]); if(t > maxOut) maxOut = t; }
   }
   if(maxOut > g_lza_scanFrom)
   {
      g_lza_scanFrom = maxOut;
      GlobalVariableSet(g_lza_gvScan, (double)maxOut);
   }
}

//==================================================================
// CSV de TICKS REAIS (opcional)
//==================================================================
void LZA_TickWrite(const MqlTick &t)
{
   double pt = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
   string row = IntegerToString(t.time_msc) + ";" + LZA_Ts(t.time) + ";" + LZA_Px(t.bid) + ";" + LZA_Px(t.ask) + ";" +
                LZA_Px(t.last) + ";" + IntegerToString((long)t.volume) + ";" + LZA_Num(t.volume_real, 2) + ";" +
                IntegerToString((long)t.flags) + ";" +
                (pt > 0 && t.ask > 0 && t.bid > 0 ? IntegerToString((long)MathRound((t.ask - t.bid) / pt)) : "");
   FileWriteString(g_lza_hTk, row + "\r\n");
}

bool LZA_TickOpen(const datetime day)
{
   MqlDateTime m; TimeToStruct(day, m);
   string f = StringFormat("%s\\ticks\\%s_%s_ticks_%04d-%02d-%02d.csv", g_lza_dir, g_lza_name, _Symbol, m.year, m.mon, m.day);
   if(f == g_lza_tkFile && g_lza_hTk != INVALID_HANDLE) return true;
   if(g_lza_hTk != INVALID_HANDLE) { FileClose(g_lza_hTk); g_lza_hTk = INVALID_HANDLE; }
   int h = FileOpen(f, FILE_READ | FILE_WRITE | FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_TXT | FILE_ANSI);
   if(h == INVALID_HANDLE) return false;
   FileSeek(h, 0, SEEK_END);
   if(FileTell(h) == 0)
      FileWriteString(h, "time_msc;server_time;bid;ask;last;volume;volume_real;flags;spread_points\r\n");
   g_lza_hTk = h; g_lza_tkFile = f;
   return true;
}

void LZA_TickLog()
{
   if(!InpLzaTicks || !g_lza_csvOn) return;
   if(g_lza_tkLastMsc == 0)
   {
      MqlTick c;
      if(!SymbolInfoTick(_Symbol, c) || c.time_msc == 0) return;
      if(!LZA_TickOpen(c.time)) return;
      LZA_TickWrite(c);
      g_lza_tkLastMsc = c.time_msc; g_lza_tkSkip = 1;
      return;
   }
   MqlTick t[];
   int got = CopyTicks(_Symbol, t, COPY_TICKS_ALL, (ulong)g_lza_tkLastMsc, 5000);
   if(got <= 0) return;
   int skip = g_lza_tkSkip;
   for(int i = 0; i < got; i++)
   {
      if(t[i].time_msc == g_lza_tkLastMsc && skip > 0) { skip--; continue; }
      if(!LZA_TickOpen(t[i].time)) return;
      LZA_TickWrite(t[i]);
      if(t[i].time_msc == g_lza_tkLastMsc) g_lza_tkSkip++;
      else { g_lza_tkLastMsc = t[i].time_msc; g_lza_tkSkip = 1; }
   }
}

//==================================================================
// "O EA DIZ": linhas uteis do texto que o proprio EA escreve
// (Comment e rotulos do painel antigo, reconstruidos por linha)
//==================================================================
string LZA_CleanLine(string t)
{
   StringReplace(t, "\t", " ");
   while(StringFind(t, "   ") >= 0) StringReplace(t, "   ", "  ");
   StringTrimLeft(t); StringTrimRight(t);
   int n = StringLen(t), al = 0;
   for(int i = 0; i < n; i++)
   {
      ushort ch = StringGetCharacter(t, i);
      if((ch >= '0' && ch <= '9') || (ch >= 'A' && ch <= 'Z') || (ch >= 'a' && ch <= 'z') || ch > 127) al++;
   }
   return al >= 2 ? t : "";
}

bool LZA_UsefulLine(const string t)
{
   string l = t; StringToLower(l);
   string kw[] = {"aguard", "wait", "sinal", "signal", "motivo", "reason", "bloq", "block", "status", "estado", "state",
                  "filtro", "filter", "gate", "veto", "condic", "setup", "entrada", "entry", "horario", "session", "sessao",
                  "janela", "window", "tendenc", "trend", "cooldown", "pausa", "news", "noticia", "spread", "trava", "lock",
                  "proxim", "next", "falta", "need", "esperando", "armado", "armed", "gatilho", "trigger"};
   for(int i = 0; i < ArraySize(kw); i++) if(StringFind(l, kw[i]) >= 0) return true;
   return false;
}

int LZA_EaMessages(string &out[], const int maxN)
{
   string all[]; int na = 0;
   // 1) Comment()
   if(g_lza_cmt != "")
   {
      string parts[];
      int k = StringSplit(g_lza_cmt, '\n', parts);
      for(int i = 0; i < k; i++)
      {
         string t = LZA_CleanLine(parts[i]);
         if(t == "") continue;
         ArrayResize(all, na + 1); all[na++] = t;
      }
   }
   // 2) rotulos do painel antigo atualizados nos ultimos 2 min, agrupados por linha (Y)
   datetime now = TimeLocal();
   int idx[]; int ni = 0;
   for(int i = 0; i < g_lza_lblCnt; i++)
   {
      if(g_lza_lblT[i] == "" || now - g_lza_lblAt[i] > 120) continue;
      ArrayResize(idx, ni + 1); idx[ni++] = i;
   }
   for(int a = 1; a < ni; a++)          // ordena por Y e depois X
   {
      int v = idx[a], b = a - 1;
      while(b >= 0 && (g_lza_lblY[idx[b]] > g_lza_lblY[v] ||
                       (g_lza_lblY[idx[b]] == g_lza_lblY[v] && g_lza_lblX[idx[b]] > g_lza_lblX[v])))
      { idx[b + 1] = idx[b]; b--; }
      idx[b + 1] = v;
   }
   string row = ""; int rowY = -100000;
   for(int a = 0; a <= ni; a++)
   {
      bool flush = (a == ni) || (MathAbs(g_lza_lblY[idx[a]] - rowY) > 4);
      if(flush && row != "")
      {
         string t = LZA_CleanLine(row);
         if(t != "") { ArrayResize(all, na + 1); all[na++] = t; }
         row = "";
      }
      if(a == ni) break;
      if(flush) rowY = g_lza_lblY[idx[a]];
      row += (row == "" ? "" : "  ") + g_lza_lblT[idx[a]];
   }
   // 3) prioriza linhas que falam de estado, sinal ou bloqueio
   ArrayResize(out, 0);
   int n = 0;
   for(int i = 0; i < na && n < maxN; i++)
   {
      if(!LZA_UsefulLine(all[i])) continue;
      bool dup = false;
      for(int j = 0; j < n; j++) if(out[j] == all[i]) { dup = true; break; }
      if(dup) continue;
      ArrayResize(out, n + 1); out[n++] = all[i];
   }
   if(n == 0)
      for(int i = 0; i < na && n < MathMin(4, maxN); i++) { ArrayResize(out, n + 1); out[n++] = all[i]; }
   return n;
}

//--- bloco "o que estou esperando" do LZAuto
void LZA_FillWait(const int nPos)
{
   g_lza_wN = 0; g_lza_wFN = 0; g_lza_wSide = ""; g_lza_wSideTone = 0;
#ifdef LZA_HAS_WAIT
   LZA_EA_Wait();
#endif
   if(g_lza_wN > 0)
   {
      color sc = g_lza_wSideTone > 0 ? LZM1_PROFIT : (g_lza_wSideTone < 0 ? LZM1_LOSS : LZM1_TEXT);
      if(nPos > 0 && g_lza_wSide == "") { g_lza_wSide = "POSICIONADO"; sc = LZM1_WARN; }
      g_lza_ui.BeginWait("O QUE ESTOU ESPERANDO", g_lza_wSide, sc);
      if(g_lza_paused) g_lza_ui.WaitRow(LZM1_W_BLOCK, "Pausa do painel", "PAUSADO");
      for(int i = 0; i < g_lza_wN; i++) g_lza_ui.WaitRow(g_lza_wS[i], g_lza_wK[i], g_lza_wV[i]);
      g_lza_ui.WaitFootLife();
   }
   else
   {
      g_lza_ui.AutoWait();
      if(g_lza_fail > 0 || g_lza_lastRet != 0)
      {
         bool ok = (g_lza_lastRet == 10008 || g_lza_lastRet == 10009 || g_lza_lastRet == 0);
         g_lza_ui.WaitRow(ok ? LZM1_W_OK : LZM1_W_BLOCK, "Ultima ordem",
                          (ok ? "aceita " : StringFormat("recusada %u ", g_lza_lastRet)) + TimeToString(g_lza_lastRetT, TIME_MINUTES));
      }
   }
   string msg[];
   int nm = g_lza_wN > 0 ? 0 : LZA_EaMessages(msg, 5);   // com condicoes proprias, o texto antigo e redundante
   for(int i = 0; i < nm; i++) g_lza_ui.WaitMsg(msg[i]);
   for(int i = 0; i < g_lza_wFN; i++) g_lza_ui.WaitFoot(g_lza_wF[i]);
   g_lza_ui.WaitFootLastEntry();
}

//==================================================================
// Painel: estado, motivo e modulo (tudo em portugues)
//==================================================================
void LZA_FillPanel()
{
   double vol = 0, flt = 0;
   int n = 0, nSL = 0, pend = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong tk = PositionGetTicket(i);
      if(tk == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if(!LZA_MagicOk(PositionGetInteger(POSITION_MAGIC))) continue;
      n++; vol += PositionGetDouble(POSITION_VOLUME);
      flt += PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP);
      if(PositionGetDouble(POSITION_SL) > 0) nSL++;
   }
   for(int i = OrdersTotal() - 1; i >= 0; i--)
   {
      ulong tk = OrderGetTicket(i);
      if(tk == 0) continue;
      if(OrderGetString(ORDER_SYMBOL) != _Symbol) continue;
      if(!LZA_MagicOk(OrderGetInteger(ORDER_MAGIC))) continue;
      pend++;
   }
   MqlTick qt; ZeroMemory(qt); SymbolInfoTick(_Symbol, qt);
   datetime now = TimeTradeServer();
   long age = (qt.time > 0) ? (long)(now - qt.time) : 999999;

   string lab, why; color c;
   if(g_lza_paused)
   { lab = "PAUSADO"; c = LZM1_WARN; why = ""; }
   else if(!TerminalInfoInteger(TERMINAL_CONNECTED))
   { lab = "SEM CONEXAO"; c = LZM1_LOSS; why = "Terminal desconectado do servidor da corretora"; }
   else if(!TerminalInfoInteger(TERMINAL_TRADE_ALLOWED))
   { lab = "ALGO DESLIG."; c = LZM1_WARN; why = "Botao Algo Trading desligado no terminal"; }
   else if(!MQLInfoInteger(MQL_TRADE_ALLOWED))
   { lab = "ALGO DESLIG."; c = LZM1_WARN; why = "Negociacao automatica nao permitida para este EA"; }
   else if(SymbolInfoInteger(_Symbol, SYMBOL_TRADE_MODE) == SYMBOL_TRADE_MODE_DISABLED)
   { lab = "BLOQUEADO"; c = LZM1_LOSS; why = "Simbolo sem negociacao nesta conta"; }
   else if(age > 180)
   { lab = "SEM TICKS"; c = LZM1_MUTED; why = "Mercado parado ou fechado | ultimo tick " + (qt.time > 0 ? TimeToString(qt.time, TIME_MINUTES) : "-"); }
#ifdef LZA_BLOCK_EXPR
   // bloqueio interno do EA (stop/meta diaria, horario, spread...): o EA devolve "ROTULO|motivo" ou "" quando livre
   else if(StringLen((string)(LZA_BLOCK_EXPR)) > 0)
   {
      string bk = (string)(LZA_BLOCK_EXPR);
      int p = StringFind(bk, "|");
      lab = (p > 0) ? StringSubstr(bk, 0, p) : "BLOQUEADO";
      why = (p > 0) ? StringSubstr(bk, p + 1) : bk;
      c = LZM1_WARN;
      if(n > 0) why = why + StringFormat(" | %d posicao(oes) seguem com o EA", n);
   }
#endif
   else if(n > 0)
   { lab = "POSICIONADO"; c = LZM1_PROFIT; why = StringFormat("%d posicao(oes) | %.2f lote | gerenciada pelo EA", n, vol); }
   else if(pend > 0)
   { lab = "ORDEM PEND."; c = LZM1_PROFIT; why = StringFormat("%d ordem(ns) pendente(s) aguardando execucao", pend); }
   else
   { lab = "ATIVO"; c = LZM1_PROFIT; why = "Aguardando sinal do EA"; }
   if(!g_lza_paused && g_lza_magic < 0) why = why + " | magic ainda nao identificado";
   g_lza_ui.SetState(lab, c, why);

#ifdef LZA_GOAL_EXPR
   g_lza_ui.SetGoal((double)(LZA_GOAL_EXPR));
#endif
   LZA_FillWait(n);

   g_lza_ui.BeginModule("EXECUCAO");
   g_lza_ui.Row("Posicoes", StringFormat("%d | %.2f lote", n, vol), n > 0 ? LZM1_STRONG : LZM1_MUTED);
   g_lza_ui.Row("Pendentes", IntegerToString(pend), pend > 0 ? LZM1_STRONG : LZM1_MUTED);
   g_lza_ui.Row("Ordens hoje", StringFormat("%d ok | %d falha", g_lza_sent, g_lza_fail), g_lza_fail > 0 ? LZM1_WARN : LZM1_TEXT);
   if(g_lza_blocked > 0)
      g_lza_ui.Row("Bloq. pausa", IntegerToString(g_lza_blocked), LZM1_WARN);
   else
      g_lza_ui.Row("Ultimo retcode", g_lza_lastRet == 0 ? "-" :
                   StringFormat("%u %s", g_lza_lastRet, TimeToString(g_lza_lastRetT, TIME_SECONDS)),
                   (g_lza_lastRet == 0 || g_lza_lastRet == 10008 || g_lza_lastRet == 10009) ? LZM1_TEXT : LZM1_WARN);
   double pt = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
   g_lza_ui.Row("Spread", (pt > 0 && qt.ask > 0 && qt.bid > 0) ? StringFormat("%.0f pts", (qt.ask - qt.bid) / pt) : "-");
#ifdef LZA_SL_EXPR
   bool slOn = (bool)(LZA_SL_EXPR);
   g_lza_ui.Row("Stop loss", slOn ? "LIGADO" : "SEM SL", slOn ? LZM1_TEXT : LZM1_WARN);
#else
   if(n == 0)          g_lza_ui.Row("Stop loss", "sem posicao", LZM1_MUTED);
   else if(nSL == 0)   g_lza_ui.Row("Stop loss", "SEM SL", LZM1_WARN);
   else if(nSL < n)    g_lza_ui.Row("Stop loss", StringFormat("SL em %d de %d", nSL, n), LZM1_WARN);
   else                g_lza_ui.Row("Stop loss", "SL na posicao", LZM1_TEXT);
#endif
#ifdef LZA_DAILY_EXPR
   g_lza_ui.Row("Limite diario", (double)(LZA_DAILY_EXPR) > 0 ? DoubleToString((double)(LZA_DAILY_EXPR), 2) : "desligado",
                (double)(LZA_DAILY_EXPR) > 0 ? LZM1_TEXT : LZM1_WARN);
#else
   g_lza_ui.Row("Limite diario", "ver inputs do EA", LZM1_MUTED);
#endif
   g_lza_ui.Row("CSV", (g_lza_csvOn ? "ON" : "OFF") + string(" | ticks ") + (InpLzaTicks && g_lza_csvOn ? "ON" : "OFF"),
                g_lza_csvOn ? LZM1_TEXT : LZM1_MUTED);
}

//==================================================================
// Ciclo do LZAuto
//==================================================================
void LZA_UiInit()
{
   if(!g_lza_uiOn) return;
   g_lza_ui.SetExternalControl(true);
   g_lza_ui.SetPaused(g_lza_paused);
   g_lza_ui.Init(g_lza_name, g_lza_ver == "" ? "LZ" : "v" + g_lza_ver, g_lza_magic, g_lza_magic);
   g_lza_ui.SetPaused(g_lza_paused);
}

void LZA_Start()
{
   g_lza_name = MQLInfoString(MQL_PROGRAM_NAME);
   StringReplace(g_lza_name, " ", "_");
   g_lza_ver  = LZA_EA_VER;
   g_lza_dir  = "LZTrading\\" + g_lza_name;
   g_lza_csvOn = InpLzaCsv;
   g_lza_gvMagic = "LZA_" + LZA_Key() + "_magic";
#ifdef LZA_MAGIC_EXPR
   g_lza_magic = (long)(LZA_MAGIC_EXPR);
#else
   if(GlobalVariableCheck(g_lza_gvMagic)) g_lza_magic = (long)GlobalVariableGet(g_lza_gvMagic);
#endif
   string mk = LZA_Key() + "_" + IntegerToString(g_lza_magic);
   g_lza_gvPause = "LZA_" + mk + "_paused";
   g_lza_gvScan  = "LZA_" + mk + "_scan";
   g_lza_paused  = !LZA_IsTesterFast() && GlobalVariableCheck(g_lza_gvPause) && GlobalVariableGet(g_lza_gvPause) > 0.5;
   datetime now = TimeTradeServer();
   g_lza_scanFrom = now;
   if(GlobalVariableCheck(g_lza_gvScan) && !LZA_IsTesterFast())
   {
      datetime s = (datetime)GlobalVariableGet(g_lza_gvScan) + 1;
      if(s > now - 7 * 86400 && s < now) g_lza_scanFrom = s;
   }
   g_lza_dayKey = LZA_DayKey(now);
   g_lza_lastHb = now;
   g_lza_uiOn = !LZA_IsTesterFast();
#ifndef LZA_KEEP_OLD_PANEL
   if(g_lza_uiOn) LZA_RealCommentClear();
#endif
   LZA_UiInit();
#ifndef LZA_HAS_ONTIMER
   EventSetTimer(1);
#endif
   g_lza_started = true;
   LZA_Evt("INIT", "INFO", g_lza_paused ? "PAUSED" : "ACTIVE", "OK",
           StringFormat("painel=%s | magic=%s | csv=%s | ticks=%s | margem=%s | build=%d",
                        g_lza_uiOn ? LZA_MODEL_TXT : "off(tester)", g_lza_magic < 0 ? "a identificar" : IntegerToString(g_lza_magic),
                        g_lza_csvOn ? "on" : "off", InpLzaTicks ? "on" : "off",
                        (ENUM_ACCOUNT_MARGIN_MODE)AccountInfoInteger(ACCOUNT_MARGIN_MODE) == ACCOUNT_MARGIN_MODE_RETAIL_HEDGING ? "hedging" : "netting",
                        (int)TerminalInfoInteger(TERMINAL_BUILD)));
   PrintFormat("%s | EVENT=LZA_INIT | Panel=%s | Magic=%I64d | CSV=%s | Ticks=%s | Dir=MQL5/Files/%s",
               g_lza_name, g_lza_uiOn ? LZA_MODEL_TXT : "off", g_lza_magic, g_lza_csvOn ? "on" : "off",
               InpLzaTicks ? "on" : "off", g_lza_dir);
}

void LZA_Stop(const int reason)
{
   if(!g_lza_started) return;
   LZA_ScanTrades();
   LZA_Evt("DEINIT", "INFO", g_lza_paused ? "PAUSED" : "ACTIVE", IntegerToString(reason), "OnDeinit reason=" + IntegerToString(reason));
   if(g_lza_uiOn) g_lza_ui.Destroy();
#ifndef LZA_HAS_ONTIMER
   EventKillTimer();
#endif
   if(g_lza_hTk != INVALID_HANDLE)  { FileClose(g_lza_hTk);  g_lza_hTk = INVALID_HANDLE; }
   if(g_lza_hTrd != INVALID_HANDLE) { FileClose(g_lza_hTrd); g_lza_hTrd = INVALID_HANDLE; }
   LZA_EvtClose();
   g_lza_started = false;
}

//--- chamado no maximo 1x por segundo (timer e/ou tick)
void LZA_Post(const bool force = false)
{
   if(!g_lza_started) return;
   ulong ms = GetTickCount64();
   if(!force && ms - g_lza_lastPostMs < 1000) return;
   g_lza_lastPostMs = ms;

   //--- magic aprendido na 1a ordem (EA sem input de magic detectavel)
   if(g_lza_magic < 0 && g_lza_learned >= 0)
   {
      g_lza_magic = g_lza_learned;
      GlobalVariableSet(g_lza_gvMagic, (double)g_lza_magic);
      string mk = LZA_Key() + "_" + IntegerToString(g_lza_magic);
      g_lza_gvPause = "LZA_" + mk + "_paused";
      g_lza_gvScan  = "LZA_" + mk + "_scan";
      if(g_lza_paused) GlobalVariableSet(g_lza_gvPause, 1.0);
      if(g_lza_uiOn) { g_lza_ui.Destroy(); LZA_UiInit(); }
      LZA_Evt("WARNING", "INFO", g_lza_paused ? "PAUSED" : "ACTIVE", "MAGIC_LEARNED", "magic identificado pela 1a ordem: " + IntegerToString(g_lza_magic));
   }

   datetime now = TimeTradeServer();
   int dk = LZA_DayKey(now);
   if(dk != g_lza_dayKey)
   {
      LZA_Evt("DAY_RESET", "INFO", g_lza_paused ? "PAUSED" : "ACTIVE", "NEW_DAY",
              StringFormat("dia anterior: %d ok | %d falha | %d bloqueadas", g_lza_sent, g_lza_fail, g_lza_blocked));
      g_lza_dayKey = dk; g_lza_sent = 0; g_lza_fail = 0; g_lza_blocked = 0;
   }

   if(ms - g_lza_lastScanMs >= 2000) { g_lza_lastScanMs = ms; LZA_ScanTrades(); }

   if(now - g_lza_lastHb >= 900)
   {
      g_lza_lastHb = now;
      LZA_Evt("HEARTBEAT", "INFO", g_lza_paused ? "PAUSED" : "ACTIVE", "HB",
              StringFormat("conectado=%s | algo=%s", TerminalInfoInteger(TERMINAL_CONNECTED) ? "true" : "false",
                           TerminalInfoInteger(TERMINAL_TRADE_ALLOWED) ? "true" : "false"));
   }

   if(g_lza_hTk != INVALID_HANDLE) FileFlush(g_lza_hTk);

   if(g_lza_uiOn)
   {
      LZA_FillPanel();
      g_lza_ui.SetPaused(g_lza_paused);
      g_lza_ui.Refresh(force);
      g_lza_dayNet = g_lza_ui.DayNet();
   }
}

bool LZA_ChartEvent(const int id, const string &sparam);

void LZA_TickPost()
{
   if(!g_lza_started) return;
   string lzc = g_lza_uiOn ? g_lza_ui.TesterClick() : "";
   if(lzc != "") LZA_ChartEvent(CHARTEVENT_OBJECT_CLICK, lzc);
   LZA_TrackPositions();
   LZA_TickLog();
   LZA_Post(false);
}

//--- fechar tudo do EA (posicoes + pendentes, so deste simbolo e magic). Depois pausa.
void LZA_CloseAll()
{
   if(g_lza_magic < 0)
   {
      LZA_Evt("WARNING", "WARN", g_lza_paused ? "PAUSED" : "ACTIVE", "CLOSE_ALL_NO_MAGIC",
              "Fechar tudo recusado: magic do EA ainda nao identificado (nao fecho posicoes de outros EAs)");
      Print(g_lza_name, " | EVENT=UI_CLOSE_ALL_REFUSED | Reason=MAGIC_UNKNOWN");
      return;
   }
   int ok = 0, fail = 0, canc = 0;
   g_lza_trade.SetExpertMagicNumber((ulong)g_lza_magic);
   g_lza_trade.SetDeviationInPoints(30);
   g_lza_trade.SetTypeFillingBySymbol(_Symbol);
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong tk = PositionGetTicket(i);
      if(tk == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if(PositionGetInteger(POSITION_MAGIC) != g_lza_magic) continue;
      if(g_lza_trade.PositionClose(tk)) ok++;
      else
      {
         fail++;
         PrintFormat("%s | EVENT=UI_CLOSE_ALL_FAIL | Ticket=%I64u | Retcode=%u | %s", g_lza_name, tk,
                     g_lza_trade.ResultRetcode(), g_lza_trade.ResultRetcodeDescription());
      }
   }
   for(int i = OrdersTotal() - 1; i >= 0; i--)
   {
      ulong tk = OrderGetTicket(i);
      if(tk == 0) continue;
      if(OrderGetString(ORDER_SYMBOL) != _Symbol) continue;
      if(OrderGetInteger(ORDER_MAGIC) != g_lza_magic) continue;
      if(g_lza_trade.OrderDelete(tk)) canc++;
   }
   g_lza_paused = true;
   GlobalVariableSet(g_lza_gvPause, 1.0);
   LZA_Evt("KILL_SWITCH", fail > 0 ? "ERROR" : "WARN", "PAUSED", "UI_CLOSE_ALL",
           StringFormat("fechar tudo pelo painel: %d fechadas | %d falha | %d pendentes canceladas | EA pausado", ok, fail, canc));
   PrintFormat("%s | EVENT=UI_CLOSE_ALL | Closed=%d | Failed=%d | PendingCanceled=%d | Paused=true", g_lza_name, ok, fail, canc);
}

bool LZA_ChartEvent(const int id, const string &sparam)
{
   if(!g_lza_uiOn || !g_lza_started) return false;
   ENUM_LZM1_ACTION a = g_lza_ui.Handle(id, sparam);
   if(a == LZM1_ACT_NONE) return false;
   if(a == LZM1_ACT_PAUSE_TOGGLE)
   {
      g_lza_paused = !g_lza_paused;
      GlobalVariableSet(g_lza_gvPause, g_lza_paused ? 1.0 : 0.0);
      LZA_Evt(g_lza_paused ? "PAUSE" : "RESUME", "INFO", g_lza_paused ? "PAUSED" : "ACTIVE", "UI_BUTTON",
              g_lza_paused ? "Pausa pelo painel: so novas entradas bloqueadas" : "Retomado pelo painel");
      PrintFormat("%s | EVENT=UI_PAUSE | Paused=%s", g_lza_name, g_lza_paused ? "true" : "false");
   }
   else if(a == LZM1_ACT_CLOSE_ALL)
      LZA_CloseAll();
   LZA_Post(true);
   return true;
}

//==================================================================
// Handlers reais
//==================================================================
#ifdef LZA_HAS_ONINIT
#undef OnInit
#endif
#ifdef LZA_HAS_ONDEINIT
#undef OnDeinit
#endif
#ifdef LZA_HAS_ONTICK
#undef OnTick
#endif
#ifdef LZA_HAS_ONTIMER
#undef OnTimer
#endif
#ifdef LZA_HAS_ONCHARTEVENT
#undef OnChartEvent
#endif

int OnInit()
{
   int r = INIT_SUCCEEDED;
#ifdef LZA_HAS_ONINIT
#ifdef LZA_ONINIT_VOID
   LZA_EA_OnInit();
#else
   r = LZA_EA_OnInit();
#endif
#endif
   if(r == INIT_SUCCEEDED) LZA_Start();
   return r;
}

void OnDeinit(const int reason)
{
#ifdef LZA_HAS_ONDEINIT
#ifdef LZA_ONDEINIT_NOARG
   LZA_EA_OnDeinit();
#else
   LZA_EA_OnDeinit(reason);
#endif
#endif
   LZA_Stop(reason);
}

void OnTick()
{
#ifdef LZA_HAS_ONTICK
   LZA_EA_OnTick();
#endif
   LZA_TickPost();
}

void OnTimer()
{
#ifdef LZA_HAS_ONTIMER
   LZA_EA_OnTimer();
#endif
   LZA_Post(false);
}

void OnChartEvent(const int id, const long &lparam, const double &dparam, const string &sparam)
{
   if(LZA_ChartEvent(id, sparam)) return;
#ifdef LZA_HAS_ONCHARTEVENT
   LZA_EA_OnChartEvent(id, lparam, dparam, sparam);
#endif
}

#endif // LZ_AUTO_END_MQH
