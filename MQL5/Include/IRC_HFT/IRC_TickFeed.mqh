//+------------------------------------------------------------------+
//| IRC_TickFeed.mqh - serie de sinal, validacao do feed, qualidade,  |
//| livro de ofertas (opcional) e log bruto de ticks                  |
//+------------------------------------------------------------------+
#ifndef IRC_TICKFEED_MQH
#define IRC_TICKFEED_MQH

#include "IRC_Telemetry.mqh"

//--- anel da serie de sinal (indice 0 = mais novo)
long   g_rMsc[IRC_RING];
double g_rPx[IRC_RING];
int    g_rSide[IRC_RING];
double g_rVol[IRC_RING];
int    g_rHead = -1, g_rCnt = 0;

//--- validacao do feed
long   g_warmStartMsc = 0, g_warmTicks = 0, g_warmLast = 0, g_seriesSelMsc = 0;
long   g_lastLastMsc  = 0;      // ultimo LAST valido (para LAST_ONLY)
double g_prevBid = 0.0, g_prevAsk = 0.0;
long   g_prevProcMsc = 0;
ulong  g_lastTickLocal = 0;     // GetTickCount64 do ultimo tick novo (stale ao vivo)

//--- qualidade do feed (periodo do feed.csv)
long   g_fStart = 0, g_fTicks = 0, g_fSeries = 0, g_fLast = 0, g_fBidAsk = 0, g_fSameMs = 0, g_fMaxGap = 0;
double g_fSpreadSum = 0.0, g_fSpreadMax = 0.0;
long   g_fSpreadN = 0, g_fBatches = 0, g_fMaxBatch = 0, g_fBacklogEv = 0, g_fMaxBacklog = 0, g_fFetchErr = 0;
long   g_fBuy = 0, g_fSell = 0, g_fBookEv = 0;

//--- livro
bool   g_bookOn = false;
long   g_bookMsc = 0, g_bookEvents = 0;

int RB_Idx(const int i)
  {
   int k = g_rHead - i;
   if(k < 0) k += IRC_RING;
   return k;
  }
long   RB_Msc(const int i)  { return g_rMsc[RB_Idx(i)]; }
double RB_Px(const int i)   { return g_rPx[RB_Idx(i)]; }
int    RB_Side(const int i) { return g_rSide[RB_Idx(i)]; }
double RB_Vol(const int i)  { return g_rVol[RB_Idx(i)]; }

void RB_Add(const long msc, const double px, const int side, const double vol)
  {
   g_rHead = (g_rHead + 1) % IRC_RING;
   g_rMsc[g_rHead] = msc; g_rPx[g_rHead] = px; g_rSide[g_rHead] = side; g_rVol[g_rHead] = vol;
   if(g_rCnt < IRC_RING) g_rCnt++;
  }

//--- extrai o ponto da serie de sinal; false = tick nao altera a serie
bool TF_SeriesPoint(const MqlTick &t, double &px, int &side, double &vol)
  {
   side = 0; vol = 0.0;
   if(g_series == IRC_SER_LAST)
     {
      bool isLast = ((t.flags & TICK_FLAG_LAST) != 0) || (t.flags == 0 && t.volume > 0);
      if(!isLast || t.last <= 0.0) return false;
      px = t.last;
      if((t.flags & TICK_FLAG_BUY) != 0)       side = 1;    // agressao reportada pelo feed
      else if((t.flags & TICK_FLAG_SELL) != 0) side = -1;
      vol = (t.volume_real > 0.0 ? t.volume_real : (double)t.volume);
      return true;
     }
   if(g_series == IRC_SER_MID)
     {
      if(t.bid <= 0.0 || t.ask <= 0.0 || t.ask < t.bid) return false;
      bool chg = ((t.flags & (TICK_FLAG_BID | TICK_FLAG_ASK)) != 0) || t.bid != g_prevBid || t.ask != g_prevAsk;
      if(!chg) return false;
      px = 0.5 * (t.bid + t.ask);
      return true;
     }
   return false;
  }

//--- estatistica do tick (qualidade do feed)
void TF_Stats(const MqlTick &t)
  {
   if(g_fStart == 0) g_fStart = t.time_msc;
   g_fTicks++;
   if(g_prevProcMsc > 0)
     {
      long gap = t.time_msc - g_prevProcMsc;
      if(gap == 0) g_fSameMs++;
      if(gap > g_fMaxGap) g_fMaxGap = gap;
     }
   g_prevProcMsc = t.time_msc;
   bool isLast = ((t.flags & TICK_FLAG_LAST) != 0) && t.last > 0.0;
   if(isLast)
     {
      g_fLast++;
      g_lastLastMsc = t.time_msc;
      if((t.flags & TICK_FLAG_BUY) != 0)  g_fBuy++;
      if((t.flags & TICK_FLAG_SELL) != 0) g_fSell++;
     }
   if((t.flags & (TICK_FLAG_BID | TICK_FLAG_ASK)) != 0) g_fBidAsk++;
   if(t.bid > 0.0 && t.ask > 0.0 && g_ts > 0.0)
     {
      double sp = (t.ask - t.bid) / g_ts;
      g_fSpreadSum += sp; g_fSpreadN++;
      if(sp > g_fSpreadMax) g_fSpreadMax = sp;
     }
   if(g_backlogMs > g_fMaxBacklog) g_fMaxBacklog = g_backlogMs;
   // validacao inicial (AUTO)
   // so conta ticks com livro valido (leilao de abertura tem bid/ask cruzados)
   if(g_series == IRC_SER_NONE && t.bid > 0.0 && t.ask > t.bid)
     {
      if(g_warmStartMsc == 0) g_warmStartMsc = t.time_msc;
      g_warmTicks++;
      if(isLast) g_warmLast++;
     }
  }

//--- escolha da serie ao fim da validacao; false = ainda sem serie
bool TF_TrySelectSeries(const long now)
  {
   if(g_series != IRC_SER_NONE) return true;
   if(g_warmStartMsc == 0 || now - g_warmStartMsc < InpWarmupMs || g_warmTicks < InpWarmupMinTicks) return false;
   double share = (g_warmTicks > 0 ? (double)g_warmLast / (double)g_warmTicks : 0.0);
   int sel = IRC_SER_NONE;
   if(InpSignalPriceMode == IRC_PRICE_MID_ONLY)       sel = IRC_SER_MID;
   else if(InpSignalPriceMode == IRC_PRICE_LAST_ONLY) sel = (g_warmLast > 0 ? IRC_SER_LAST : IRC_SER_NONE);
   else                                               sel = (share >= InpAutoLastMinShare ? IRC_SER_LAST : IRC_SER_MID);
   string det = StringFormat("ticks=%I64d last=%I64d share=%.3f modo=%s", g_warmTicks, g_warmLast, share, EnumToString(InpSignalPriceMode));
   if(sel == IRC_SER_NONE)
     {
      TL_Ev("FEED_VALIDATION", "LAST_UNAVAILABLE", false, det);
      PrintFormat("IRC | FEED sem LAST valido (%s): sinais suspensos, nova validacao", det);
      g_warmStartMsc = now; g_warmTicks = 0; g_warmLast = 0;
      return false;
     }
   g_series = sel;
   g_seriesSelMsc = now;
   TL_Ev("FEED_VALIDATION", (sel == IRC_SER_LAST ? "SERIES_LAST" : "SERIES_MID"), false, det);
   PrintFormat("IRC | FEED validado: serie de sinal = %s (%s)", TL_SerName(), det);
   return true;
  }

// LAST_ONLY/LAST escolhido: feed deixou de fornecer LAST?
bool TF_LastStale(const long now)
  {
   if(g_series != IRC_SER_LAST) return false;
   return (g_lastLastMsc <= 0 || now - g_lastLastMsc > InpFeedStaleMs);
  }

void TF_FeedReport(const long now, const bool force)
  {
   if(g_fStart == 0) return;
   if(!force && now - g_fStart < (long)InpFeedReportSec * 1000) return;
   string row = IRC_SCHEMA_FEED;
   row += ";" + TL_TimeMs(g_fStart) + ";" + TL_TimeMs(now) + ";" + IRC_ASSET + ";" + _Symbol + ";" + TL_FeedName() + ";" + TL_SerName();
   row += ";" + IRC_L(g_fTicks) + ";" + IRC_L(g_fSeries) + ";" + IRC_L(g_fLast) + ";" + IRC_L(g_fBidAsk);
   row += ";" + IRC_L(g_fSameMs) + ";" + IRC_L(g_fMaxGap);
   row += ";" + IRC_D(g_fSpreadN > 0 ? g_fSpreadSum / g_fSpreadN : 0.0, 3) + ";" + IRC_D(g_fSpreadMax, 2);
   row += ";" + IRC_L(g_fBatches) + ";" + IRC_L(g_fMaxBatch) + ";" + IRC_L(g_fBacklogEv) + ";" + IRC_L(g_fMaxBacklog);
   row += ";" + IRC_L(g_fFetchErr) + ";" + IRC_L(g_fBuy) + ";" + IRC_L(g_fSell) + ";" + IRC_L(g_fBookEv) + ";" + IRC_StName(g_state);
   TL_FeedRow(row);
   g_fStart = now; g_fTicks = 0; g_fSeries = 0; g_fLast = 0; g_fBidAsk = 0; g_fSameMs = 0; g_fMaxGap = 0;
   g_fSpreadSum = 0.0; g_fSpreadMax = 0.0; g_fSpreadN = 0; g_fBatches = 0; g_fMaxBatch = 0; g_fBacklogEv = 0;
   g_fMaxBacklog = 0; g_fFetchErr = 0; g_fBuy = 0; g_fSell = 0; g_fBookEv = 0;
  }

//--- log bruto: ultimos N pontos da serie ao redor de um evento
void TF_RawDump(const string tag)
  {
   if(g_hRaw == INVALID_HANDLE) return;
   int n = MathMin(InpRawTickWindow, g_rCnt);
   for(int i = n - 1; i >= 0; i--)
     {
      string row = IRC_SCHEMA_RAW;
      row += ";" + tag + ";" + g_ep.id + ";" + IntegerToString(i) + ";" + IRC_L(RB_Msc(i)) + ";" + TL_TimeMs(RB_Msc(i));
      row += ";" + DoubleToString(RB_Px(i), g_digits + 1) + ";" + IntegerToString(RB_Side(i)) + ";" + IRC_D(RB_Vol(i), 2);
      FileWriteString(g_hRaw, row + "\r\n");
     }
  }

//--- livro de ofertas (opcional; nunca obrigatorio)
void BK_Init()
  {
   if(!InpUseOrderBook) return;
   g_bookOn = MarketBookAdd(_Symbol);
   TL_Ev("BOOK", g_bookOn ? "BOOK_SUBSCRIBED" : "BOOK_UNAVAILABLE");
   PrintFormat("IRC | livro de ofertas: %s", g_bookOn ? "assinado" : "INDISPONIVEL");
  }

void BK_Deinit()
  {
   if(g_bookOn) MarketBookRelease(_Symbol);
   g_bookOn = false;
  }

void BK_OnEvent(const string &symbol)
  {
   if(!g_bookOn || symbol != _Symbol) return;
   MqlBookInfo b[];
   if(!MarketBookGet(_Symbol, b)) return;
   int n = ArraySize(b);
   double bestBids[], bestAsks[], volB[], volA[];
   double bv = 0.0, av = 0.0;
   // venda: os N precos mais baixos; compra: os N precos mais altos
   int ns = 0, nb = 0;
   for(int i = 0; i < n; i++)
     {
      if(b[i].type == BOOK_TYPE_SELL || b[i].type == BOOK_TYPE_SELL_MARKET) ns++;
      else if(b[i].type == BOOK_TYPE_BUY || b[i].type == BOOK_TYPE_BUY_MARKET) nb++;
     }
   ArrayResize(bestAsks, ns); ArrayResize(volA, ns); ArrayResize(bestBids, nb); ArrayResize(volB, nb);
   int ia = 0, ib = 0;
   for(int i = 0; i < n; i++)
     {
      double v = (b[i].volume_real > 0.0 ? b[i].volume_real : (double)b[i].volume);
      if(b[i].type == BOOK_TYPE_SELL || b[i].type == BOOK_TYPE_SELL_MARKET) { bestAsks[ia] = b[i].price; volA[ia] = v; ia++; }
      else if(b[i].type == BOOK_TYPE_BUY || b[i].type == BOOK_TYPE_BUY_MARKET) { bestBids[ib] = b[i].price; volB[ib] = v; ib++; }
     }
   // selecao simples dos N niveis mais proximos do spread
   for(int k = 0; k < InpBookLevels && k < ns; k++)
     {
      int best = -1;
      for(int i = 0; i < ns; i++) if(volA[i] >= 0.0 && (best < 0 || bestAsks[i] < bestAsks[best])) best = i;
      if(best < 0) break;
      av += volA[best]; volA[best] = -1.0; bestAsks[best] = DBL_MAX;
     }
   for(int k = 0; k < InpBookLevels && k < nb; k++)
     {
      int best = -1;
      for(int i = 0; i < nb; i++) if(volB[i] >= 0.0 && (best < 0 || bestBids[i] > bestBids[best])) best = i;
      if(best < 0) break;
      bv += volB[best]; volB[best] = -1.0; bestBids[best] = -DBL_MAX;
     }
   g_bookImb = (bv - av) / MathMax(bv + av, IRC_EPS);
   g_bookMsc = IRC_NowMsc();
   g_bookEvents++;
   g_fBookEv++;
  }

bool BK_Fresh()
  {
   return (g_bookOn && g_bookEvents > 0 && IRC_NowMsc() - g_bookMsc < 10000);
  }

#endif
