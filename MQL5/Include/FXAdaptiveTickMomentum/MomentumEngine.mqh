//+------------------------------------------------------------------+
//|                                               MomentumEngine.mqh  |
//|  Mid return, velocidade, aceleracao, eficiencia direcional e    |
//|  persistencia. 04 §5.1-5.5.                                      |
//+------------------------------------------------------------------+
#ifndef FXATM_MOMENTUMENGINE_MQH
#define FXATM_MOMENTUMENGINE_MQH

#include "Config.mqh"
#include "QuoteFeatures.mqh"

struct SFXMomentumResult
  {
   bool   ok;
   double return_pips_short;
   double velocity_short;    // pips/seg
   double velocity_medium;
   double acceleration;
   double directional_efficiency;
   double persistence_ratio; // proporcao de deltas no sentido do retorno liquido
   int    updates_short;
   int    reversal_count;
  };

class CFXMomentumEngine
  {
public:
   SFXMomentumResult Compute(const CFXMidRing &ring, const double pip_size,
                              const int window_short_ms, const int window_medium_ms) const
     {
      SFXMomentumResult r;
      r.ok=false; r.return_pips_short=0; r.velocity_short=0; r.velocity_medium=0; r.acceleration=0;
      r.directional_efficiency=0; r.persistence_ratio=0; r.updates_short=0; r.reversal_count=0;
      if(ring.Count()<3 || pip_size<=0)
         return r;

      SFXMidSample newest;
      if(!ring.GetByAge(0,newest))
         return r;

      double mid_short_ago=0, mid_medium_ago=0;
      bool have_short=false, have_medium=false;
      long elapsed_short=0, elapsed_medium=0;
      double sum_abs=0, sum_delta=0;
      int pos_deltas=0, neg_deltas=0, reversals=0;
      double prev_mid = newest.mid;
      int sign_prev = 0;
      int n_in_short=0;

      for(int i=1;i<ring.Count();i++)
        {
         SFXMidSample s;
         if(!ring.GetByAge(i,s)) break;
         long age = newest.time_msc - s.time_msc;
         double delta = prev_mid - s.mid;
         sum_abs += MathAbs(delta);
         sum_delta += delta;
         if(delta>0) pos_deltas++;
         else if(delta<0) neg_deltas++;
         int sign_now = (delta>0)?1:((delta<0)?-1:0);
         if(sign_prev!=0 && sign_now!=0 && sign_now!=sign_prev) reversals++;
         if(sign_now!=0) sign_prev=sign_now;
         prev_mid = s.mid;

         if(!have_short && age>=window_short_ms)
           { mid_short_ago=s.mid; elapsed_short=age; have_short=true; }
         if(!have_medium && age>=window_medium_ms)
           { mid_medium_ago=s.mid; elapsed_medium=age; have_medium=true; break; }
         n_in_short++;
        }

      if(!have_short)
         return r;

      r.updates_short = n_in_short;
      r.reversal_count = reversals;
      r.return_pips_short = (newest.mid - mid_short_ago)/pip_size;
      double sec_short = MathMax(0.001, elapsed_short/1000.0);
      r.velocity_short = r.return_pips_short/sec_short;

      if(have_medium)
        {
         double ret_medium = (newest.mid-mid_medium_ago)/pip_size;
         double sec_medium = MathMax(0.001, elapsed_medium/1000.0);
         r.velocity_medium = ret_medium/sec_medium;
         r.acceleration = r.velocity_short - r.velocity_medium;
        }

      r.directional_efficiency = (sum_abs>1e-12) ? MathAbs(sum_delta)/sum_abs : 0.0;
      int total_dir = pos_deltas+neg_deltas;
      r.persistence_ratio = (total_dir>0) ? MathMax(pos_deltas,neg_deltas)/(double)total_dir : 0.0;
      r.ok = true;
      return r;
     }
  };

#endif // FXATM_MOMENTUMENGINE_MQH
