//+------------------------------------------------------------------+
//|                                             RegimeClassifier.mqh |
//|  Classificacao continua de regime. 01_B3_ORDER_FLOW_INTELLIGENCE |
//|  .md §6. Nao depende apenas de candle M1.                        |
//+------------------------------------------------------------------+
#ifndef B3OFIHFT_REGIMECLASSIFIER_MQH
#define B3OFIHFT_REGIMECLASSIFIER_MQH

#include "Config.mqh"

class CB3RegimeClassifier
  {
public:
   ENUM_B3_REGIME Classify(const SB3FeatureSet &f, const double max_spread_ticks,
                            const double shock_velocity_ticks_sec, const double vacuum_depth_drop_pct,
                            const bool symbol_or_session_transition, const bool require_book=true) const
     {
      if(symbol_or_session_transition)
         return B3_RG_ROLL_OR_SESSION_TRANSITION;
      if(f.data_stale)
         return B3_RG_STALE_OR_GAP;
      // Em modo TICK_ONLY (degradado), book ausente e normal, nao e um sinal
      // de feed parado/falho - so tratamos como STALE_OR_GAP quando o book
      // realmente deveria estar disponivel (FULL/DOM_ONLY).
      if(require_book && !f.book_valid)
         return B3_RG_STALE_OR_GAP;
      if(f.spread_ticks > max_spread_ticks)
         return B3_RG_HIGH_SPREAD;
      if(f.data_shock || MathAbs(f.velocity_ticks_sec) > shock_velocity_ticks_sec)
         return B3_RG_SHOCK;
      if(f.liquidity_vacuum)
         return B3_RG_LIQUIDITY_VACUUM;
      if(f.absorption_state==B3_ABS_POSSIBLE || f.absorption_state==B3_ABS_CONFIRMED)
         return B3_RG_ABSORPTION_CANDIDATE;

      bool momentum_up   = f.velocity_ticks_sec>0 && f.acceleration>0 && f.directional_efficiency>0.5;
      bool momentum_down = f.velocity_ticks_sec<0 && f.acceleration<0 && f.directional_efficiency>0.5;
      if(momentum_up)   return B3_RG_MOMENTUM_UP;
      if(momentum_down) return B3_RG_MOMENTUM_DOWN;

      double pressure = 0.0;
      int n = 0;
      if(f.ofi_ok)             { pressure += f.ofi_z;              n++; }
      if(f.depth_imbalance_ok) { pressure += f.depth_imbalance_l3; n++; }
      if(f.aggressor_ok)       { pressure += f.aggressor_delta_z;  n++; }
      if(n>0) pressure /= n;

      if(pressure > 0.5)  return B3_RG_BUY_PRESSURE;
      if(pressure < -0.5) return B3_RG_SELL_PRESSURE;
      return B3_RG_BALANCED;
     }

   // Liquidity vacuum: retirada/consumo rapido de niveis proximos + spread
   // alargando, exigindo book previamente valido para comparacao.
   bool DetectVacuum(const SB3BookSnapshot &prev, const SB3BookSnapshot &cur, const double drop_pct) const
     {
      if(!prev.valid || !cur.valid)
         return false;
      double prev_depth = prev.bid_qty[0] + prev.ask_qty[0];
      double cur_depth   = cur.bid_qty[0] + cur.ask_qty[0];
      if(prev_depth <= 0)
         return false;
      double drop = (prev_depth - cur_depth)/prev_depth;
      bool spread_widened = cur.spread_ticks > prev.spread_ticks*1.3;
      return (drop >= drop_pct) && spread_widened;
     }
  };

#endif // B3OFIHFT_REGIMECLASSIFIER_MQH
