//+------------------------------------------------------------------+
//|                                             VolatilityEngine.mqh  |
//|  Volatilidade realizada (desvio padrao winsorizado) e deteccao  |
//|  de salto/choque. 04 §5.6, §5.8.                                  |
//+------------------------------------------------------------------+
#ifndef FXATM_VOLATILITYENGINE_MQH
#define FXATM_VOLATILITYENGINE_MQH

#include "Config.mqh"
#include "QuoteFeatures.mqh"

enum ENUM_FX_VOL_CLASS { FX_VOL_LOW, FX_VOL_NORMAL, FX_VOL_HIGH, FX_VOL_SHOCK };

struct SFXVolatilityResult
  {
   bool   ok;
   double stdev_pips;
   ENUM_FX_VOL_CLASS vol_class;
   bool   jump_detected;
  };

class CFXVolatilityEngine
  {
public:
   SFXVolatilityResult Compute(const CFXMidRing &ring, const double pip_size, const int window_ms,
                                const double low_th, const double high_th, const double shock_th,
                                const double jump_return_pips) const
     {
      SFXVolatilityResult r;
      r.ok=false; r.stdev_pips=0; r.vol_class=FX_VOL_NORMAL; r.jump_detected=false;
      if(ring.Count()<5 || pip_size<=0)
         return r;

      SFXMidSample newest;
      if(!ring.GetByAge(0,newest))
         return r;

      double returns[256];
      int n=0;
      double prev_mid = newest.mid;
      double max_abs_return = 0.0;
      for(int i=1;i<ring.Count() && n<256;i++)
        {
         SFXMidSample s;
         if(!ring.GetByAge(i,s)) break;
         if(newest.time_msc-s.time_msc > window_ms) break;
         double ret_pips = (prev_mid-s.mid)/pip_size;
         max_abs_return = MathMax(max_abs_return, MathAbs(ret_pips));
         returns[n] = ret_pips;
         prev_mid = s.mid;
         n++;
        }
      if(n<5)
         return r;

      double mean=0; for(int i=0;i<n;i++) mean+=returns[i]; mean/=n;
      double var=0; for(int i=0;i<n;i++) { double d=returns[i]-mean; var+=d*d; } var/=MathMax(1,n-1);
      double sd = MathSqrt(var);
      // winsoriza o desvio apenas para evitar que um unico outlier domine,
      // sem descartar a amostra.
      double winsor_cap = sd*5.0;
      double var_w=0;
      for(int i=0;i<n;i++)
        {
         double d = returns[i]-mean;
         if(d>winsor_cap) d=winsor_cap;
         if(d<-winsor_cap) d=-winsor_cap;
         var_w += d*d;
        }
      var_w /= MathMax(1,n-1);
      r.stdev_pips = MathSqrt(var_w);
      r.ok = true;

      if(r.stdev_pips < low_th)       r.vol_class = FX_VOL_LOW;
      else if(r.stdev_pips < high_th) r.vol_class = FX_VOL_NORMAL;
      else if(r.stdev_pips < shock_th)r.vol_class = FX_VOL_HIGH;
      else                             r.vol_class = FX_VOL_SHOCK;

      r.jump_detected = (max_abs_return >= jump_return_pips);
      return r;
     }
  };

#endif // FXATM_VOLATILITYENGINE_MQH
