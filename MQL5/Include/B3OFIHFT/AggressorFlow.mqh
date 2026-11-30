//+------------------------------------------------------------------+
//|                                                AggressorFlow.mqh |
//|  Fluxo de agressao a partir de ticks (01 §5.4).                  |
//+------------------------------------------------------------------+
#ifndef B3OFIHFT_AGGRESSORFLOW_MQH
#define B3OFIHFT_AGGRESSORFLOW_MQH

#include "Config.mqh"
#include "MarketData.mqh"
#include "Normalization.mqh"

struct SB3AggressorResult
  {
   double buy_volume;
   double sell_volume;
   double delta;
   int    trade_count;
   bool   explicit_source;      // true se pelo menos a maioria da janela veio de flag explicita
   double coverage;             // fracao de ticks classificados com fonte != UNKNOWN
  };

class CB3AggressorFlow
  {
private:
   CB3RollingZScore m_norm;

public:
   void Init() { m_norm.Init(3.0); }

   SB3AggressorResult ComputeWindow(const CB3MarketData &md, const int window_ms)
     {
      SB3AggressorResult r;
      r.buy_volume=0; r.sell_volume=0; r.delta=0; r.trade_count=0; r.explicit_source=false; r.coverage=0;

      int n = md.TickRingCount();
      if(n<=0)
         return r;

      long now = md.MsNow();
      int classified = 0, explicit_cnt = 0;
      for(int i=0;i<n;i++)
        {
         SB3Tick t;
         if(!md.GetTickByAge(i, t))
            break;
         if(now - t.time_msc > window_ms)
            break;
         if(!t.is_last_update)
            continue;
         r.trade_count++;
         if(t.aggressor_side==B3_SIDE_BUY)
           {
            r.buy_volume += t.volume;
            classified++;
            if(t.aggressor_source==B3_AGGR_EXPLICIT) explicit_cnt++;
           }
         else if(t.aggressor_side==B3_SIDE_SELL)
           {
            r.sell_volume += t.volume;
            classified++;
            if(t.aggressor_source==B3_AGGR_EXPLICIT) explicit_cnt++;
           }
        }
      r.delta = r.buy_volume - r.sell_volume;
      r.coverage = (r.trade_count>0) ? (double)classified/(double)r.trade_count : 0.0;
      r.explicit_source = (classified>0) && ((double)explicit_cnt/(double)classified >= 0.5);
      return r;
     }

   double ZScore(const double delta, bool &ok)
     {
      m_norm.Push(delta);
      return m_norm.ZScore(delta, ok);
     }
  };

#endif // B3OFIHFT_AGGRESSORFLOW_MQH
