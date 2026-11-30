//+------------------------------------------------------------------+
//|                                                   TickDrain.mqh   |
//|  Drenagem incremental via CopyTicks + ring buffer de ticks.      |
//|  04 §4. Mecanico, sem decisao de estrategia.                      |
//+------------------------------------------------------------------+
#ifndef FXATM_TICKDRAIN_MQH
#define FXATM_TICKDRAIN_MQH

#include "Config.mqh"

#define FXATM_TICK_RING_SIZE 1024

class CFXTickDrain
  {
private:
   string   m_symbol;
   SFXTick  m_ring[FXATM_TICK_RING_SIZE];
   int      m_count;
   int      m_head;
   MqlTick  m_last_raw;
   bool     m_have_last_raw;
   long     m_last_tick_time_msc;
   int      m_backlog_last_copy;
   long     m_ticks_seen;

public:
   void Init(const string symbol)
     {
      m_symbol = symbol;
      m_count = 0; m_head = 0;
      m_have_last_raw = false;
      m_last_tick_time_msc = 0;
      m_backlog_last_copy = 0;
      m_ticks_seen = 0;

      MqlTick t;
      if(SymbolInfoTick(symbol, t))
        {
         m_last_raw = t;
         m_have_last_raw = true;
         m_last_tick_time_msc = (long)t.time_msc;
        }
     }

   long MsNow() const { return (long)TimeTradeServer()*1000 + (long)(GetTickCount()%1000); }
   long TickAgeMs() const { return (m_last_tick_time_msc==0) ? -1 : (MsNow()-m_last_tick_time_msc); }
   int  Count() const { return m_count; }
   long TicksSeen() const { return m_ticks_seen; }
   int  LastCopyBacklog() const { return m_backlog_last_copy; }

   int DrainTicks()
     {
      long from_msc = m_have_last_raw ? (long)m_last_raw.time_msc : 0;
      MqlTick ticks[];
      int copied = CopyTicks(m_symbol, ticks, COPY_TICKS_ALL, (ulong)from_msc, 2000);
      m_backlog_last_copy = copied;
      if(copied<=0)
         return 0;

      int added=0;
      for(int i=0;i<copied;i++)
        {
         MqlTick t = ticks[i];
         if(m_have_last_raw)
           {
            bool same = (t.time_msc==m_last_raw.time_msc && t.bid==m_last_raw.bid && t.ask==m_last_raw.ask &&
                         t.last==m_last_raw.last && t.volume==m_last_raw.volume && t.flags==m_last_raw.flags);
            if(same) continue;
           }

         SFXTick row;
         row.time_msc=(long)t.time_msc; row.bid=t.bid; row.ask=t.ask; row.last=t.last;
         row.volume=(double)t.volume; row.volume_real=t.volume_real; row.flags=(int)t.flags;
         if((t.flags & TICK_FLAG_BUY)!=0)       row.tick_side = FX_SIDE_BUY;
         else if((t.flags & TICK_FLAG_SELL)!=0) row.tick_side = FX_SIDE_SELL;
         else                                    row.tick_side = FX_SIDE_NONE;

         m_ring[m_head] = row;
         m_head = (m_head+1) % FXATM_TICK_RING_SIZE;
         if(m_count<FXATM_TICK_RING_SIZE) m_count++;

         m_last_raw = t;
         m_have_last_raw = true;
         m_last_tick_time_msc = (long)t.time_msc;
         m_ticks_seen++;
         added++;
        }
      return added;
     }

   bool GetByAge(const int idx_from_newest, SFXTick &out) const
     {
      if(idx_from_newest<0 || idx_from_newest>=m_count)
         return false;
      int pos = m_head-1-idx_from_newest;
      while(pos<0) pos+=FXATM_TICK_RING_SIZE;
      out = m_ring[pos];
      return true;
     }

   bool LatestQuote(double &bid, double &ask) const
     {
      if(!m_have_last_raw) return false;
      bid = m_last_raw.bid; ask = m_last_raw.ask;
      return true;
     }

   // Taxa de atualizacao: ticks com idade <= window_ms.
   int TicksInWindow(const int window_ms) const
     {
      if(m_count==0) return 0;
      SFXTick newest;
      if(!GetByAge(0,newest)) return 0;
      int n=0;
      for(int i=0;i<m_count;i++)
        {
         SFXTick s;
         if(!GetByAge(i,s)) break;
         if(newest.time_msc-s.time_msc>window_ms) break;
         n++;
        }
      return n;
     }
  };

#endif // FXATM_TICKDRAIN_MQH
