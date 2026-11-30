//+------------------------------------------------------------------+
//|                                                  SignalEngine.mqh |
//|  LongScore/ShortScore em [0,1]. 04 §7. Pesos sao sementes de     |
//|  pesquisa - nunca declarar rentabilidade por causa deles.        |
//+------------------------------------------------------------------+
#ifndef FXATM_SIGNALENGINE_MQH
#define FXATM_SIGNALENGINE_MQH

#include "Config.mqh"
#include "VolatilityEngine.mqh"
#include "FibonacciContext.mqh"

struct SFXScoreResult
  {
   double long_score;
   double short_score;
   double coverage;
   bool   coverage_ok;
   ENUM_FX_SIDE candidate_side;
   bool   edge_ok;
  };

class CFXSignalEngine
  {
private:
   long   m_last_signal_msc;
   ENUM_FX_SIDE m_last_signal_side;

   // converte uma grandeza com sinal (pips/seg, etc) para contribuicao
   // direcional em [0,1] por lado, usando um fator de escala configuravel.
   void SplitContribution(const double value, const double scale, const double weight,
                           double &buy_acc, double &sell_acc) const
     {
      double normed = value/MathMax(1e-9, scale);
      double clipped = MathMax(-1.0, MathMin(1.0, normed));
      double norm01 = (clipped+1.0)/2.0;
      buy_acc  += weight*norm01;
      sell_acc += weight*(1.0-norm01);
     }

public:
   void Init() { m_last_signal_msc=0; m_last_signal_side=FX_SIDE_NONE; }

   SFXScoreResult Compute(const SFXFeatureSet &f, const SFXParams &p, const ENUM_FX_VOL_CLASS vol_class,
                           const CFXFibonacciContext &fib) const
     {
      SFXScoreResult r;
      r.long_score=0; r.short_score=0; r.coverage=0; r.coverage_ok=false;
      r.candidate_side=FX_SIDE_NONE; r.edge_ok=false;

      double buy_acc=0, sell_acc=0, weight_used=0, weight_total=0;

      weight_total += p.WeightMomentumShort;
      if(f.momentum_ok)
        {
         SplitContribution(f.velocity_short, 5.0, p.WeightMomentumShort, buy_acc, sell_acc);
         weight_used += p.WeightMomentumShort;
        }

      weight_total += p.WeightMomentumMedium;
      if(f.momentum_ok)
        {
         SplitContribution(f.velocity_medium, 3.0, p.WeightMomentumMedium, buy_acc, sell_acc);
         weight_used += p.WeightMomentumMedium;
        }

      weight_total += p.WeightAcceleration;
      if(f.momentum_ok)
        {
         SplitContribution(f.acceleration, 3.0, p.WeightAcceleration, buy_acc, sell_acc);
         weight_used += p.WeightAcceleration;
        }

      weight_total += p.WeightEfficiency;
      if(f.momentum_ok)
        {
         double signed_eff = (f.velocity_short>=0 ? 1.0 : -1.0)*f.directional_efficiency;
         SplitContribution(signed_eff, 1.0, p.WeightEfficiency, buy_acc, sell_acc);
         weight_used += p.WeightEfficiency;
        }

      weight_total += p.WeightPersistence;
      if(f.momentum_ok)
        {
         double signed_pers = (f.velocity_short>=0 ? 1.0 : -1.0)*f.persistence_ratio;
         SplitContribution(signed_pers, 1.0, p.WeightPersistence, buy_acc, sell_acc);
         weight_used += p.WeightPersistence;
        }

      weight_total += p.WeightRegimeVol;
      if(f.volatility_ok)
        {
         // contribuicao neutra direcionalmente; atua como penalidade/bonus
         // de confianca aplicado igualmente aos dois lados (regime adequado).
         double factor = (vol_class==FX_VOL_NORMAL) ? 1.0 : ((vol_class==FX_VOL_LOW||vol_class==FX_VOL_HIGH)?0.6:0.0);
         buy_acc  += p.WeightRegimeVol*0.5*factor;
         sell_acc += p.WeightRegimeVol*0.5*factor;
         weight_used += p.WeightRegimeVol;
        }

      r.coverage = (weight_total>0) ? weight_used/weight_total : 0.0;
      r.coverage_ok = (r.coverage >= p.MinFeatureCoverage);
      if(!r.coverage_ok || weight_used<=0)
         return r;

      r.long_score  = buy_acc/weight_used;
      r.short_score = sell_acc/weight_used;

      if(p.EnableFibonacciContext && fib.HasSwing())
        {
         double bonus = fib.PullbackScoreBonus(f.mid, 0.05);
         if(bonus>0)
           {
            SFXFibSwing sw = fib.GetSwing();
            if(sw.is_up) r.long_score = MathMin(1.0, r.long_score+bonus);
            else         r.short_score = MathMin(1.0, r.short_score+bonus);
           }
        }

      if(r.long_score >= p.LongScoreThreshold && (r.long_score-r.short_score) >= p.MinDirectionalEdge)
        { r.candidate_side = FX_SIDE_BUY; r.edge_ok = true; }
      else if(r.short_score >= p.ShortScoreThreshold && (r.short_score-r.long_score) >= p.MinDirectionalEdge)
        { r.candidate_side = FX_SIDE_SELL; r.edge_ok = true; }
      return r;
     }

   bool AllowNewSignal(const ENUM_FX_SIDE side, const long now_msc, const int cooldown_ms)
     {
      if(m_last_signal_side==FX_SIDE_NONE)
         return true;
      return (now_msc - m_last_signal_msc) >= cooldown_ms;
     }

   void RegisterSignal(const ENUM_FX_SIDE side, const long now_msc)
     {
      m_last_signal_side = side;
      m_last_signal_msc = now_msc;
     }
  };

#endif // FXATM_SIGNALENGINE_MQH
