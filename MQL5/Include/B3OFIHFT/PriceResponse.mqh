//+------------------------------------------------------------------+
//|                                                PriceResponse.mqh |
//|  Resposta do preco, absorcao/esgotamento e liquidity vacuum.     |
//|  01_B3_ORDER_FLOW_INTELLIGENCE.md §5.5, §5.6, §5.7                |
//+------------------------------------------------------------------+
#ifndef B3OFIHFT_PRICERESPONSE_MQH
#define B3OFIHFT_PRICERESPONSE_MQH

#include "Config.mqh"

#define B3_PRICE_RING_SIZE 1024

struct SB3PriceSample { long time_msc; double mid; };

struct SB3PriceResponseResult
  {
   bool   ok;
   double return_ticks;
   double velocity_ticks_sec;
   double acceleration;
   double directional_efficiency;
   int    updates_in_window;
  };

class CB3PriceResponse
  {
private:
   SB3PriceSample m_ring[B3_PRICE_RING_SIZE];
   int            m_count;
   int            m_head;
   double         m_tick_size;

   // estado de absorcao: ultimo extremo de preco alcancado durante tentativa de avanco
   double         m_absorption_anchor_price;
   bool           m_absorption_tracking;
   ENUM_B3_SIDE   m_absorption_side;

public:
   void Init(const double tick_size)
     {
      m_count=0; m_head=0; m_tick_size=tick_size;
      m_absorption_tracking=false;
      m_absorption_anchor_price=0.0;
      m_absorption_side=B3_SIDE_NONE;
     }

   void Update(const long time_msc, const double mid)
     {
      SB3PriceSample s; s.time_msc=time_msc; s.mid=mid;
      m_ring[m_head]=s;
      m_head=(m_head+1)%B3_PRICE_RING_SIZE;
      if(m_count<B3_PRICE_RING_SIZE) m_count++;
     }

   bool GetSampleByAge(const int idx_from_newest, SB3PriceSample &out) const
     {
      if(idx_from_newest<0 || idx_from_newest>=m_count)
         return false;
      int pos = m_head-1-idx_from_newest;
      while(pos<0) pos+=B3_PRICE_RING_SIZE;
      out = m_ring[pos];
      return true;
     }

   // Retorno/velocidade/aceleracao usando duas janelas (curta e longa) em ms.
   SB3PriceResponseResult Compute(const int window_short_ms, const int window_long_ms) const
     {
      SB3PriceResponseResult r;
      r.ok=false; r.return_ticks=0; r.velocity_ticks_sec=0; r.acceleration=0;
      r.directional_efficiency=0; r.updates_in_window=0;
      if(m_count<3 || m_tick_size<=0)
         return r;

      SB3PriceSample newest;
      if(!GetSampleByAge(0, newest))
         return r;

      double mid_short_ago=0, mid_long_ago=0;
      bool have_short=false, have_long=false;
      long elapsed_short_ms=0, elapsed_long_ms=0;
      double sum_abs_delta=0.0, sum_delta=0.0;
      double prev_mid = newest.mid;
      int n_in_short=0;

      for(int i=1;i<m_count;i++)
        {
         SB3PriceSample s;
         if(!GetSampleByAge(i, s))
            break;
         long age = newest.time_msc - s.time_msc;
         double delta = prev_mid - s.mid;
         sum_abs_delta += MathAbs(delta);
         sum_delta += delta;
         prev_mid = s.mid;

         if(!have_short && age>=window_short_ms)
           { mid_short_ago=s.mid; elapsed_short_ms=age; have_short=true; }
         if(!have_long && age>=window_long_ms)
           { mid_long_ago=s.mid; elapsed_long_ms=age; have_long=true; break; }
         n_in_short++;
        }

      if(!have_short)
         return r;

      r.updates_in_window = n_in_short;
      r.return_ticks = (newest.mid - mid_short_ago)/m_tick_size;
      double sec_short = MathMax(0.001, elapsed_short_ms/1000.0);
      r.velocity_ticks_sec = r.return_ticks/sec_short;

      if(have_long)
        {
         double ret_long_ticks = (newest.mid - mid_long_ago)/m_tick_size;
         double sec_long = MathMax(0.001, elapsed_long_ms/1000.0);
         double vel_long = ret_long_ticks/sec_long;
         r.acceleration = r.velocity_ticks_sec - vel_long;
        }

      r.directional_efficiency = (sum_abs_delta>1e-9) ? MathAbs(sum_delta)/sum_abs_delta : 0.0;
      r.ok = true;
      return r;
     }

   //--- Absorcao: exige agressao significativa + preco sem avancar alem do
   //    limite + reposicao no lado passivo (quando DOM confiavel). Nunca
   //    classifica como CONFIRMED sem resposta subsequente observada.
   ENUM_B3_ABSORPTION EvaluateAbsorption(const ENUM_B3_SIDE aggression_side, const double aggression_z,
                                          const double price_advance_ticks, const double max_advance_ticks,
                                          const bool depth_reposted, const bool dom_reliable,
                                          const double subsequent_move_ticks, const double aggr_min_z)
     {
      if(!dom_reliable)
         return B3_ABS_UNAVAILABLE;
      if(aggression_side==B3_SIDE_NONE || MathAbs(aggression_z) < aggr_min_z)
         return B3_ABS_NONE;
      bool stalled = MathAbs(price_advance_ticks) <= max_advance_ticks;
      if(!stalled)
         return B3_ABS_NONE;

      if(!m_absorption_tracking)
        {
         m_absorption_tracking = true;
         m_absorption_side = aggression_side;
         return B3_ABS_POSSIBLE;
        }

      // resposta subsequente: preco se move na direcao oposta a agressao, ou
      // agressao cai, com reposicao do lado passivo -> confirma absorcao.
      bool opposite_move = (m_absorption_side==B3_SIDE_BUY && subsequent_move_ticks < -max_advance_ticks) ||
                            (m_absorption_side==B3_SIDE_SELL && subsequent_move_ticks > max_advance_ticks);
      if(opposite_move && depth_reposted)
        {
         m_absorption_tracking = false;
         return B3_ABS_CONFIRMED;
        }
      return B3_ABS_POSSIBLE;
     }

   void ResetAbsorptionTracking() { m_absorption_tracking=false; }

   // Faixa local movel (ticks/tempo) para deteccao de rompimento, nao apenas
   // maxima/minima de candle.
   bool GetRangeOverWindow(const int window_ms, double &hi, double &lo) const
     {
      if(m_count<2)
         return false;
      SB3PriceSample newest;
      if(!GetSampleByAge(0, newest))
         return false;
      hi = newest.mid; lo = newest.mid;
      for(int i=1;i<m_count;i++)
        {
         SB3PriceSample s;
         if(!GetSampleByAge(i, s))
            break;
         if(newest.time_msc - s.time_msc > window_ms)
            break;
         if(s.mid>hi) hi=s.mid;
         if(s.mid<lo) lo=s.mid;
        }
      return true;
     }
  };

#endif // B3OFIHFT_PRICERESPONSE_MQH
