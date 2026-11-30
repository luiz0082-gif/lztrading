//+------------------------------------------------------------------+
//|                                                    ExitEngine.mqh |
//|  Alvo fixo/adaptativo, perda de momentum, aceleracao contraria,  |
//|  time-stop e hibrido. 04 §10. Fechamento pre-fim de semana e     |
//|  SL de preco ficam em RiskManager/SessionManager.                 |
//+------------------------------------------------------------------+
#ifndef FXATM_EXITENGINE_MQH
#define FXATM_EXITENGINE_MQH

#include "Config.mqh"

struct SFXExitDecision
  {
   bool   should_exit;
   string reason;
  };

class CFXExitEngine
  {
public:
   SFXExitDecision Evaluate(const ENUM_FX_SIDE position_side, const double entry_price, const SFXFeatureSet &f,
                             const SFXParams &p, const long position_open_msc, const long now_msc,
                             const double pip_size, const double volatility_pips) const
     {
      SFXExitDecision d; d.should_exit=false; d.reason="";
      if(position_side==FX_SIDE_NONE)
         return d;

      long age_ms = now_msc - position_open_msc;
      if(p.MaxHoldingSeconds>0 && age_ms >= (long)p.MaxHoldingSeconds*1000)
        { d.should_exit=true; d.reason="TIME_STOP"; return d; }

      double move_pips = (position_side==FX_SIDE_BUY) ? (f.mid-entry_price)/pip_size : (entry_price-f.mid)/pip_size;

      double target_pips = p.TargetPipsFixed;
      if(p.ExitMode==FX_EXIT_ADAPTIVE_VOL || p.ExitMode==FX_EXIT_HYBRID)
        {
         double adaptive = volatility_pips*p.TargetAtrMultiple;
         adaptive = MathMax(p.TargetFloorPips, MathMin(p.TargetCeilingPips, adaptive));
         target_pips = MathMax(target_pips, adaptive);
        }

      if((p.ExitMode==FX_EXIT_FIXED || p.ExitMode==FX_EXIT_ADAPTIVE_VOL || p.ExitMode==FX_EXIT_HYBRID) &&
         move_pips >= target_pips)
        { d.should_exit=true; d.reason="TARGET"; return d; }

      if((p.ExitMode==FX_EXIT_MOMENTUM_LOSS || p.ExitMode==FX_EXIT_HYBRID) && f.momentum_ok)
        {
         if(f.directional_efficiency < p.MomentumFadeThreshold)
           { d.should_exit=true; d.reason="MOMENTUM_LOSS"; return d; }
        }

      if((p.ExitMode==FX_EXIT_ACCEL_REVERSAL || p.ExitMode==FX_EXIT_HYBRID) && f.momentum_ok)
        {
         bool accel_against = (position_side==FX_SIDE_BUY && f.acceleration<0 && f.velocity_short<0) ||
                               (position_side==FX_SIDE_SELL && f.acceleration>0 && f.velocity_short>0);
         if(accel_against)
           { d.should_exit=true; d.reason="ACCEL_REVERSAL"; return d; }
        }

      return d;
     }
  };

#endif // FXATM_EXITENGINE_MQH
