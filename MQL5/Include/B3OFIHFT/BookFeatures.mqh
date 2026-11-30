//+------------------------------------------------------------------+
//|                                                 BookFeatures.mqh  |
//|  Depth Imbalance (L1/L3/L5) e deslocamento do microprice.        |
//|  01_B3_ORDER_FLOW_INTELLIGENCE.md §5.1 e §5.3                    |
//+------------------------------------------------------------------+
#ifndef B3OFIHFT_BOOKFEATURES_MQH
#define B3OFIHFT_BOOKFEATURES_MQH

#include "Config.mqh"

class CB3BookFeatures
  {
private:
   double DecayWeight(const int level, const double decay) const
     {
      // peso decrescente com a distancia do melhor preco; decay=1 => peso uniforme
      return MathPow(MathMax(0.0001, decay), (double)level);
     }

public:
   // retorna DepthImbalance em [-1,+1] usando os N primeiros niveis validos de ambos os lados.
   double DepthImbalance(const SB3BookSnapshot &snap, const int n_levels, const double level_decay, bool &ok) const
     {
      ok = false;
      if(!snap.valid)
         return 0.0;
      int n = MathMin(n_levels, MathMin(snap.bid_count, snap.ask_count));
      if(n <= 0)
         return 0.0;

      double bid_depth = 0.0, ask_depth = 0.0;
      for(int i=0;i<n;i++)
        {
         double w = DecayWeight(i, level_decay);
         bid_depth += snap.bid_qty[i]*w;
         ask_depth += snap.ask_qty[i]*w;
        }
      double denom = MathMax(bid_depth+ask_depth, 1e-9);
      ok = true;
      return (bid_depth-ask_depth)/denom;
     }

   double MicropriceDisplacementTicks(const SB3BookSnapshot &snap, const double tick_size, bool &ok) const
     {
      ok = false;
      if(!snap.valid || tick_size<=0)
         return 0.0;
      ok = true;
      return (snap.microprice - snap.mid_price)/tick_size;
     }
  };

#endif // B3OFIHFT_BOOKFEATURES_MQH
