//+------------------------------------------------------------------+
//|                                                    ExitEngine.mqh |
//|  Modos de saida (01 §11). Alvo sempre em ticks e dinheiro via    |
//|  SYMBOL_TRADE_TICK_SIZE/TICK_VALUE. SL de preco fica em          |
//|  RiskManager (desabilitado por padrao).                          |
//+------------------------------------------------------------------+
#ifndef B3OFIHFT_EXITENGINE_MQH
#define B3OFIHFT_EXITENGINE_MQH

#include "Config.mqh"

struct SB3ExitDecision
  {
   bool   should_exit;
   string reason;
  };

class CB3ExitEngine
  {
public:
   SB3ExitDecision Evaluate(const ENUM_B3_SIDE position_side, const double entry_price,
                             const SB3FeatureSet &f, const SB3Params &p,
                             const long position_open_msc, const long now_msc,
                             const double tick_size, const double tick_value,
                             const double estimated_cost_money, const double volume) const
     {
      SB3ExitDecision d; d.should_exit=false; d.reason="";
      if(position_side==B3_SIDE_NONE)
         return d;

      long age_ms = now_msc - position_open_msc;

      //--- time-stop sempre ativo, independente do modo escolhido -------
      if(p.TimeStopSeconds>0 && age_ms >= (long)p.TimeStopSeconds*1000)
        { d.should_exit=true; d.reason="TIME_STOP"; return d; }

      double move_ticks = (position_side==B3_SIDE_BUY) ?
                           (f.mid_price-entry_price)/tick_size : (entry_price-f.mid_price)/tick_size;
      double gross_money = move_ticks*tick_value*volume;
      double net_money = gross_money - estimated_cost_money;

      bool target_hit = false;
      if(p.ExitMode==B3_EXIT_FIXED_NET_TARGET || p.ExitMode==B3_EXIT_HYBRID)
        {
         if(move_ticks >= p.NetTargetTicks && net_money>0)
            target_hit = true;
        }
      if(target_hit)
        { d.should_exit=true; d.reason="FIXED_NET_TARGET"; return d; }

      bool flow_reversed = false;
      if(p.ExitMode==B3_EXIT_ORDER_FLOW_REVERSAL || p.ExitMode==B3_EXIT_HYBRID)
        {
         bool opposite_pressure = (position_side==B3_SIDE_BUY && f.ofi_ok && f.ofi_z < -1.0 && f.aggressor_ok && f.aggressor_delta_z<0) ||
                                   (position_side==B3_SIDE_SELL && f.ofi_ok && f.ofi_z > 1.0 && f.aggressor_ok && f.aggressor_delta_z>0);
         bool price_confirms_reversal = (position_side==B3_SIDE_BUY && f.return_ticks<0) ||
                                         (position_side==B3_SIDE_SELL && f.return_ticks>0);
         if(opposite_pressure && price_confirms_reversal && f.price_response_ok)
            flow_reversed = true;
        }
      if(flow_reversed)
        { d.should_exit=true; d.reason="ORDER_FLOW_REVERSAL"; return d; }

      bool momentum_faded = false;
      if(p.ExitMode==B3_EXIT_MOMENTUM_FADE || p.ExitMode==B3_EXIT_HYBRID)
        {
         if(f.price_response_ok && f.directional_efficiency < p.MomentumFadeThreshold)
            momentum_faded = true;
        }
      if(momentum_faded)
        { d.should_exit=true; d.reason="MOMENTUM_FADE"; return d; }

      return d;
     }
  };

#endif // B3OFIHFT_EXITENGINE_MQH
