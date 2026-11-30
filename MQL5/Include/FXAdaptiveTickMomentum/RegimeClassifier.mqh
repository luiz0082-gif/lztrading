//+------------------------------------------------------------------+
//|                                             RegimeClassifier.mqh |
//|  Classificacao continua de regime Forex. 04 §6.                  |
//+------------------------------------------------------------------+
#ifndef FXATM_REGIMECLASSIFIER_MQH
#define FXATM_REGIMECLASSIFIER_MQH

#include "Config.mqh"
#include "VolatilityEngine.mqh"

class CFXRegimeClassifier
  {
public:
   ENUM_FX_REGIME Classify(const SFXFeatureSet &f, const ENUM_FX_VOL_CLASS vol_class, const bool jump_detected,
                            const double max_spread_pips, const double min_ticks_rate_ok,
                            const int ticks_in_window, const bool session_transition) const
     {
      if(session_transition)
         return FX_RG_SESSION_TRANSITION;
      if(f.data_stale || ticks_in_window < min_ticks_rate_ok)
         return FX_RG_STALE_FEED;
      if(f.spread_pips > max_spread_pips)
         return FX_RG_SPREAD_UNACCEPTABLE;
      if(jump_detected || vol_class==FX_VOL_SHOCK)
         return FX_RG_SHOCK_NEWS_LIKE;
      if(vol_class==FX_VOL_HIGH)
         return FX_RG_HIGH_VOLATILITY;
      if(vol_class==FX_VOL_LOW)
         return FX_RG_LOW_ACTIVITY;

      if(!f.momentum_ok)
         return FX_RG_RANGE_CHOP;

      bool expansion_up   = f.velocity_short>0 && f.acceleration>0 && f.directional_efficiency>0.55;
      bool expansion_down = f.velocity_short<0 && f.acceleration<0 && f.directional_efficiency>0.55;
      if(expansion_up)   return FX_RG_MOMENTUM_EXPANSION_UP;
      if(expansion_down) return FX_RG_MOMENTUM_EXPANSION_DOWN;

      if(f.velocity_short>0 && f.persistence_ratio>0.6) return FX_RG_TREND_UP;
      if(f.velocity_short<0 && f.persistence_ratio>0.6) return FX_RG_TREND_DOWN;

      return FX_RG_RANGE_CHOP;
     }
  };

#endif // FXATM_REGIMECLASSIFIER_MQH
