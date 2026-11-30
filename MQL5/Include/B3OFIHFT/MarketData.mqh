//+------------------------------------------------------------------+
//|                                                  MarketData.mqh   |
//|  Captura de book (MarketBookGet) e drenagem de ticks (CopyTicks) |
//|  para o B3_OFI_HFT. Mecanico, sem decisao de estrategia.         |
//+------------------------------------------------------------------+
#ifndef B3OFIHFT_MARKETDATA_MQH
#define B3OFIHFT_MARKETDATA_MQH

#include "Config.mqh"

#define B3_TICK_RING_SIZE 512

class CB3MarketData
  {
private:
   string            m_symbol;
   double            m_tick_size;
   bool              m_dom_subscribed;

   SB3BookSnapshot   m_prev_snap;
   SB3BookSnapshot   m_cur_snap;
   bool              m_have_prev;
   long              m_sequence;

   SB3Tick           m_tick_ring[B3_TICK_RING_SIZE];
   int               m_tick_ring_count;
   int               m_tick_ring_head;    // proxima posicao de escrita
   MqlTick           m_last_raw_tick;
   bool              m_have_last_raw_tick;

   long              m_last_tick_time_msc;
   long              m_last_book_time_msc;

   int               m_snapshots_seen;
   int               m_ticks_seen;
   bool              m_book_has_both_sides_ever;
   bool              m_tick_flag_seen;
   int               m_backlog_last_copy;

public:
   void Init(const string symbol)
     {
      m_symbol = symbol;
      m_tick_size = SymbolInfoDouble(symbol, SYMBOL_TRADE_TICK_SIZE);
      if(m_tick_size <= 0)
         m_tick_size = SymbolInfoDouble(symbol, SYMBOL_POINT);
      m_dom_subscribed = MarketBookAdd(symbol);
      m_have_prev = false;
      m_sequence = 0;
      m_tick_ring_count = 0;
      m_tick_ring_head = 0;
      m_have_last_raw_tick = false;
      m_last_tick_time_msc = 0;
      m_last_book_time_msc = 0;
      m_snapshots_seen = 0;
      m_ticks_seen = 0;
      m_book_has_both_sides_ever = false;
      m_tick_flag_seen = false;
      m_backlog_last_copy = 0;
      ZeroMemory(m_cur_snap);
      ZeroMemory(m_prev_snap);

      MqlTick t;
      if(SymbolInfoTick(symbol, t))
        {
         m_last_raw_tick = t;
         m_have_last_raw_tick = true;
         m_last_tick_time_msc = (long)t.time_msc;
        }

      MqlBookInfo book[];
      if(m_dom_subscribed && MarketBookGet(symbol, book))
         OnBookEvent(book);
     }

   void Deinit()
     {
      MarketBookRelease(m_symbol);
     }

   bool IsDomSubscribed() const { return m_dom_subscribed; }
   int  SnapshotsSeen() const { return m_snapshots_seen; }
   int  TicksSeen() const { return m_ticks_seen; }
   bool TickFlagSeen() const { return m_tick_flag_seen; }
   int  LastCopyBacklog() const { return m_backlog_last_copy; }

   long MsNow() const { return (long)TimeTradeServer()*1000 + (long)(GetTickCount()%1000); }

   long BookAgeMs() const { return (m_last_book_time_msc==0) ? -1 : (MsNow() - m_last_book_time_msc); }
   long TickAgeMs() const { return (m_last_tick_time_msc==0) ? -1 : (MsNow() - m_last_tick_time_msc); }

   SB3BookSnapshot Current() const { return m_cur_snap; }
   SB3BookSnapshot Previous() const { return m_prev_snap; }
   bool HasPrevious() const { return m_have_prev; }

   //--- chamado pelo EA dentro de OnBookEvent, apos filtrar pelo simbolo ---
   void OnBookEvent(MqlBookInfo &book[])
     {
      int n = ArraySize(book);
      double bid_p[10], bid_q[10], ask_p[10], ask_q[10];
      int bc=0, ac=0;
      for(int i=0; i<n && (bc<10 || ac<10); i++)
        {
         if(book[i].type==BOOK_TYPE_BUY || book[i].type==BOOK_TYPE_BUY_MARKET)
           {
            if(bc<10) { bid_p[bc]=book[i].price; bid_q[bc]=book[i].volume + book[i].volume_real*0.0; bc++; }
           }
         else if(book[i].type==BOOK_TYPE_SELL || book[i].type==BOOK_TYPE_SELL_MARKET)
           {
            if(ac<10) { ask_p[ac]=book[i].price; ask_q[ac]=book[i].volume + book[i].volume_real*0.0; ac++; }
           }
        }
      // ordenacao simples (arrays pequenos): bids desc, asks asc
      for(int a=0;a<bc;a++) for(int b=a+1;b<bc;b++) if(bid_p[b]>bid_p[a])
        { double tp=bid_p[a]; bid_p[a]=bid_p[b]; bid_p[b]=tp; double tq=bid_q[a]; bid_q[a]=bid_q[b]; bid_q[b]=tq; }
      for(int a=0;a<ac;a++) for(int b=a+1;b<ac;b++) if(ask_p[b]<ask_p[a])
        { double tp=ask_p[a]; ask_p[a]=ask_p[b]; ask_p[b]=tp; double tq=ask_q[a]; ask_q[a]=ask_q[b]; ask_q[b]=tq; }

      if(bc>0 && ac>0)
         m_book_has_both_sides_ever = true;

      m_prev_snap = m_cur_snap;
      m_have_prev = (m_cur_snap.valid);

      ZeroMemory(m_cur_snap);
      m_cur_snap.time_msc = MsNow();
      m_sequence++;
      m_cur_snap.sequence = m_sequence;
      m_cur_snap.bid_count = bc;
      m_cur_snap.ask_count = ac;
      for(int i=0;i<bc;i++) { m_cur_snap.bid_price[i]=bid_p[i]; m_cur_snap.bid_qty[i]=bid_q[i]; }
      for(int i=0;i<ac;i++) { m_cur_snap.ask_price[i]=ask_p[i]; m_cur_snap.ask_qty[i]=ask_q[i]; }
      m_cur_snap.levels_valid = MathMin(bc, ac);
      m_cur_snap.valid = (bc>0 && ac>0 && m_tick_size>0);

      if(m_cur_snap.valid)
        {
         double best_bid = bid_p[0], best_ask = ask_p[0];
         m_cur_snap.mid_price = (best_bid+best_ask)/2.0;
         m_cur_snap.spread_ticks = (best_ask-best_bid)/m_tick_size;
         double qb = bid_q[0], qa = ask_q[0];
         if(qb+qa > 0)
            m_cur_snap.microprice = (best_ask*qb + best_bid*qa)/(qb+qa);
         else
           {
            m_cur_snap.microprice = m_cur_snap.mid_price;
            m_cur_snap.quality_flags |= B3_BOOKQ_MICROPRICE_UNDEFINED;
           }
        }
      else
         m_cur_snap.quality_flags |= B3_BOOKQ_ONE_SIDE_MISSING;

      m_last_book_time_msc = m_cur_snap.time_msc;
      m_snapshots_seen++;
     }

   //--- drena ticks desde o ultimo cursor; retorna quantos novos foram processados ---
   int DrainTicks()
     {
      long from_msc = m_have_last_raw_tick ? (long)m_last_raw_tick.time_msc : 0;
      MqlTick ticks[];
      int copied = CopyTicks(m_symbol, ticks, COPY_TICKS_ALL, (ulong)from_msc, 2000);
      m_backlog_last_copy = copied;
      if(copied <= 0)
         return 0;

      int added = 0;
      for(int i=0;i<copied;i++)
        {
         MqlTick t = ticks[i];
         if(m_have_last_raw_tick)
           {
            bool same = (t.time_msc==m_last_raw_tick.time_msc && t.bid==m_last_raw_tick.bid &&
                         t.ask==m_last_raw_tick.ask && t.last==m_last_raw_tick.last &&
                         t.volume==m_last_raw_tick.volume && t.flags==m_last_raw_tick.flags);
            if(same)
               continue;
           }

         SB3Tick row;
         row.time_msc = (long)t.time_msc;
         row.bid = t.bid; row.ask = t.ask; row.last = t.last;
         row.volume = (double)t.volume; row.volume_real = t.volume_real;
         row.flags = (int)t.flags;
         row.is_quote_update = ((t.flags & (TICK_FLAG_BID|TICK_FLAG_ASK))!=0);
         row.is_last_update  = ((t.flags & TICK_FLAG_LAST)!=0);

         if((t.flags & TICK_FLAG_BUY)!=0)
           {
            row.aggressor_side = B3_SIDE_BUY; row.aggressor_source = B3_AGGR_EXPLICIT; row.aggressor_confidence = 1.0;
            m_tick_flag_seen = true;
           }
         else if((t.flags & TICK_FLAG_SELL)!=0)
           {
            row.aggressor_side = B3_SIDE_SELL; row.aggressor_source = B3_AGGR_EXPLICIT; row.aggressor_confidence = 1.0;
            m_tick_flag_seen = true;
           }
         else if(row.is_last_update && t.bid>0 && t.ask>0)
           {
            // quote rule: classifica pela proximidade do LAST ao bid/ask do
            // proprio tick. Nao depende do snapshot de book (disponivel
            // mesmo em modo degradado/TICK_ONLY, sem DOM).
            double mid = (t.bid+t.ask)/2.0;
            if(t.last > mid)      { row.aggressor_side = B3_SIDE_BUY;  row.aggressor_source = B3_AGGR_QUOTE_RULE; row.aggressor_confidence = 0.5; }
            else if(t.last < mid) { row.aggressor_side = B3_SIDE_SELL; row.aggressor_source = B3_AGGR_QUOTE_RULE; row.aggressor_confidence = 0.5; }
            else                  { row.aggressor_side = B3_SIDE_NONE; row.aggressor_source = B3_AGGR_UNKNOWN;   row.aggressor_confidence = 0.0; }
           }
         else
           {
            row.aggressor_side = B3_SIDE_NONE;
            row.aggressor_source = B3_AGGR_UNKNOWN;
            row.aggressor_confidence = 0.0;
           }

         m_tick_ring[m_tick_ring_head] = row;
         m_tick_ring_head = (m_tick_ring_head+1) % B3_TICK_RING_SIZE;
         if(m_tick_ring_count < B3_TICK_RING_SIZE)
            m_tick_ring_count++;

         m_last_raw_tick = t;
         m_have_last_raw_tick = true;
         m_last_tick_time_msc = (long)t.time_msc;
         m_ticks_seen++;
         added++;
        }
      return added;
     }

   int TickRingCount() const { return m_tick_ring_count; }

   //--- acessa ticks do mais recente (idx=0) ao mais antigo disponivel ---
   bool GetTickByAge(const int idx_from_newest, SB3Tick &out) const
     {
      if(idx_from_newest<0 || idx_from_newest>=m_tick_ring_count)
         return false;
      int pos = m_tick_ring_head - 1 - idx_from_newest;
      while(pos<0) pos += B3_TICK_RING_SIZE;
      out = m_tick_ring[pos];
      return true;
     }
  };

#endif // B3OFIHFT_MARKETDATA_MQH
