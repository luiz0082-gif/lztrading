//+------------------------------------------------------------------+
//|                                                  SignalEngine.mqh |
//|  Scores LongScore/ShortScore em [0,1]. 01_B3_ORDER_FLOW_          |
//|  INTELLIGENCE.md §7. Pesos sao sementes de pesquisa, nao          |
//|  parametros comprovados - nunca declarar rentabilidade por eles. |
//+------------------------------------------------------------------+
#ifndef B3OFIHFT_SIGNALENGINE_MQH
#define B3OFIHFT_SIGNALENGINE_MQH

#include "Config.mqh"
#include "FibonacciContext.mqh"

struct SB3ScoreResult
  {
   double long_score;
   double short_score;
   double coverage;
   bool   coverage_ok;
   ENUM_B3_SIDE candidate_side;
   bool   edge_ok;
  };

class CB3SignalEngine
  {
private:
   long   m_last_signal_msc;
   ENUM_B3_SIDE m_last_signal_side;

   // normaliza um z-score (tipicamente em [-3,3]) para [0,1] por lado:
   // valores positivos favorecem compra, negativos favorecem venda.
   void SplitContribution(const double z, const double weight, double &buy_acc, double &sell_acc) const
     {
      double clipped = MathMax(-3.0, MathMin(3.0, z));
      double norm = (clipped+3.0)/6.0; // 0..1
      buy_acc  += weight*norm;
      sell_acc += weight*(1.0-norm);
     }

public:
   void Init() { m_last_signal_msc=0; m_last_signal_side=B3_SIDE_NONE; }

   SB3ScoreResult Compute(const SB3FeatureSet &f, const SB3Params &p, const CB3FibonacciContext &fib) const
     {
      SB3ScoreResult r;
      r.long_score=0; r.short_score=0; r.coverage=0; r.coverage_ok=false;
      r.candidate_side=B3_SIDE_NONE; r.edge_ok=false;

      double buy_acc=0.0, sell_acc=0.0, weight_used=0.0, weight_total=0.0;

      weight_total += p.WeightOFI;
      if(f.ofi_ok) { SplitContribution(f.ofi_z, p.WeightOFI, buy_acc, sell_acc); weight_used += p.WeightOFI; }

      weight_total += p.WeightDepthImbalance;
      if(f.depth_imbalance_ok)
        {
         double z_like = f.depth_imbalance_l3*3.0; // mapeia [-1,1] para escala de z aproximada
         SplitContribution(z_like, p.WeightDepthImbalance, buy_acc, sell_acc);
         weight_used += p.WeightDepthImbalance;
        }

      weight_total += p.WeightMicroprice;
      if(f.microprice_ok)
        {
         double z_like = MathMax(-3.0, MathMin(3.0, f.microprice_disp_ticks));
         SplitContribution(z_like, p.WeightMicroprice, buy_acc, sell_acc);
         weight_used += p.WeightMicroprice;
        }

      weight_total += p.WeightAggressorDelta;
      if(f.aggressor_ok)
        {
         SplitContribution(f.aggressor_delta_z, p.WeightAggressorDelta, buy_acc, sell_acc);
         weight_used += p.WeightAggressorDelta;
        }

      weight_total += p.WeightTickMomentum;
      if(f.price_response_ok)
        {
         double z_like = MathMax(-3.0, MathMin(3.0, f.velocity_ticks_sec));
         SplitContribution(z_like, p.WeightTickMomentum, buy_acc, sell_acc);
         weight_used += p.WeightTickMomentum;
        }

      r.coverage = (weight_total>0) ? weight_used/weight_total : 0.0;
      r.coverage_ok = (r.coverage >= p.MinFeatureCoverage);
      if(!r.coverage_ok || weight_used<=0)
         return r;

      // Recalcula pesos apenas entre features validas.
      r.long_score  = buy_acc/weight_used;
      r.short_score = sell_acc/weight_used;

      // Penalidades: spread, volatilidade fora da faixa e regime contrario
      // sao aplicadas pelo chamador (EntryEngine) via bloqueio de filtro, nao
      // aqui, para manter o score auditavel separadamente da decisao final.

      if(p.EnableFibonacciContext && fib.HasSwing())
        {
         double bonus = fib.PullbackScoreBonus(f.mid_price, 0.05);
         if(bonus>0)
           {
            SB3FibSwing sw = fib.GetSwing();
            if(sw.is_up) r.long_score = MathMin(1.0, r.long_score+bonus);
            else         r.short_score = MathMin(1.0, r.short_score+bonus);
           }
        }

      if(r.long_score >= p.LongScoreThreshold && (r.long_score-r.short_score) >= p.MinDirectionalEdge)
        {
         r.candidate_side = B3_SIDE_BUY;
         r.edge_ok = true;
        }
      else if(r.short_score >= p.ShortScoreThreshold && (r.short_score-r.long_score) >= p.MinDirectionalEdge)
        {
         r.candidate_side = B3_SIDE_SELL;
         r.edge_ok = true;
        }
      return r;
     }

   // Histerese/cooldown: impede alternancia repetida em ruido.
   bool AllowNewSignal(const ENUM_B3_SIDE side, const long now_msc, const int cooldown_ms)
     {
      if(m_last_signal_side==B3_SIDE_NONE)
         return true;
      if(side!=m_last_signal_side)
         return (now_msc - m_last_signal_msc) >= cooldown_ms;
      return (now_msc - m_last_signal_msc) >= cooldown_ms;
     }

   void RegisterSignal(const ENUM_B3_SIDE side, const long now_msc)
     {
      m_last_signal_side = side;
      m_last_signal_msc = now_msc;
     }
  };

#endif // B3OFIHFT_SIGNALENGINE_MQH
