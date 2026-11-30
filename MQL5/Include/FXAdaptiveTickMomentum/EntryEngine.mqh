//+------------------------------------------------------------------+
//|                                                   EntryEngine.mqh |
//|  Breakout / Pullback / Reversao curta + filtros obrigatorios.    |
//|  04 §8, §11.                                                      |
//+------------------------------------------------------------------+
#ifndef FXATM_ENTRYENGINE_MQH
#define FXATM_ENTRYENGINE_MQH

#include "Config.mqh"
#include "SignalEngine.mqh"
#include "QuoteFeatures.mqh"

struct SFXGateInputs
  {
   bool quote_valid;
   long tick_age_ms;
   int  max_tick_age_ms;
   int  ticks_in_window;
   int  min_ticks_in_window;
   double spread_vol_ratio;
   double max_spread_vol_ratio;
   bool session_open;
   bool manual_news_blocked;
   bool weekend_blocked;
   bool can_open_new_position;
   bool risk_halted;
   bool warmup_done;
   int  reentries_done;
   int  max_reentries;
   bool closed_since_last_signal;
  };

struct SFXEntryDecision
  {
   bool   should_enter;
   ENUM_FX_SIDE side;
   ENUM_FX_ENTRY_STRATEGY strategy;
   ENUM_FX_BLOCK_REASON block_reason;
   string signal_id;
   double score_used;
  };

class CFXEntryEngine
  {
private:
   long m_signal_counter;

   ENUM_FX_BLOCK_REASON CheckMandatoryFilters(const SFXGateInputs &g) const
     {
      if(!g.warmup_done)          return FX_BLOCK_WARMUP;
      if(g.risk_halted)           return FX_BLOCK_HALTED;
      if(!g.quote_valid)          return FX_BLOCK_DATA_INVALID;
      if(g.tick_age_ms > g.max_tick_age_ms) return FX_BLOCK_STALE;
      if(g.ticks_in_window < g.min_ticks_in_window) return FX_BLOCK_DATA_INVALID;
      if(g.spread_vol_ratio > g.max_spread_vol_ratio) return FX_BLOCK_SPREAD;
      if(!g.session_open)         return FX_BLOCK_SESSION;
      if(g.manual_news_blocked)   return FX_BLOCK_MANUAL_NEWS;
      if(g.weekend_blocked)       return FX_BLOCK_WEEKEND;
      if(!g.can_open_new_position)return FX_BLOCK_MAX_POSITIONS;
      return FX_BLOCK_NONE;
     }

public:
   void Init() { m_signal_counter=0; }

   string NewSignalId(const string prefix, const long now_msc)
     {
      m_signal_counter++;
      return StringFormat("%s-%I64d-%I64d", prefix, now_msc, m_signal_counter);
     }

   SFXEntryDecision Evaluate(const SFXFeatureSet &f, const ENUM_FX_REGIME regime, const SFXScoreResult &score,
                              const SFXParams &p, const SFXGateInputs &g, const CFXMidRing &ring,
                              const double pip_size, const long now_msc)
     {
      SFXEntryDecision d;
      d.should_enter=false; d.side=FX_SIDE_NONE; d.strategy=FX_ENTRY_NONE;
      d.block_reason=FX_BLOCK_NONE; d.signal_id=""; d.score_used=0;

      if(f.spread_pips > p.MaxSpreadPips)
        { d.block_reason=FX_BLOCK_SPREAD; return d; }

      ENUM_FX_BLOCK_REASON mandatory = CheckMandatoryFilters(g);
      if(mandatory != FX_BLOCK_NONE)
        { d.block_reason=mandatory; return d; }

      if(regime==FX_RG_SPREAD_UNACCEPTABLE || regime==FX_RG_STALE_FEED || regime==FX_RG_SHOCK_NEWS_LIKE ||
         regime==FX_RG_SESSION_TRANSITION)
        { d.block_reason=FX_BLOCK_REGIME; return d; }

      if(!score.coverage_ok)
        { d.block_reason=FX_BLOCK_COVERAGE_LOW; return d; }
      if(!score.edge_ok || score.candidate_side==FX_SIDE_NONE)
        { d.block_reason=FX_BLOCK_SCORE_LOW; return d; }

      if(g.reentries_done>0 && !g.closed_since_last_signal)
        { d.block_reason=FX_BLOCK_COOLDOWN; return d; }
      if(g.reentries_done >= g.max_reentries)
        { d.block_reason=FX_BLOCK_COOLDOWN; return d; }

      ENUM_FX_SIDE side = score.candidate_side;
      ENUM_FX_ENTRY_STRATEGY strategy = FX_ENTRY_NONE;

      //--- 8.1 Momentum breakout: rompimento de faixa local + confirmacao --
      double hi, lo;
      if(ring.GetRangeOverWindow(5000, hi, lo))
        {
         bool broke_up   = side==FX_SIDE_BUY  && f.mid > hi;
         bool broke_down = side==FX_SIDE_SELL && f.mid < lo;
         bool confirms = (regime==FX_RG_MOMENTUM_EXPANSION_UP && side==FX_SIDE_BUY) ||
                         (regime==FX_RG_MOMENTUM_EXPANSION_DOWN && side==FX_SIDE_SELL);
         if((broke_up||broke_down) && confirms)
            strategy = FX_ENTRY_BREAKOUT;
        }

      //--- 8.2 Momentum pullback: tendencia estabelecida + retomada --------
      if(strategy==FX_ENTRY_NONE)
        {
         bool trend_up_side   = side==FX_SIDE_BUY  && (regime==FX_RG_TREND_UP || regime==FX_RG_MOMENTUM_EXPANSION_UP);
         bool trend_down_side = side==FX_SIDE_SELL && (regime==FX_RG_TREND_DOWN || regime==FX_RG_MOMENTUM_EXPANSION_DOWN);
         bool resumed = (side==FX_SIDE_BUY && f.acceleration>0) || (side==FX_SIDE_SELL && f.acceleration<0);
         if((trend_up_side||trend_down_side) && resumed && f.momentum_ok)
            strategy = FX_ENTRY_PULLBACK;
        }

      //--- 8.3 Falha de rompimento / reversao curta (opcional, mesma avaliacao) --
      if(strategy==FX_ENTRY_NONE)
        {
         bool reversal_long  = side==FX_SIDE_BUY  && regime==FX_RG_MOMENTUM_EXPANSION_DOWN && f.acceleration>0 && f.directional_efficiency>0.5;
         bool reversal_short = side==FX_SIDE_SELL && regime==FX_RG_MOMENTUM_EXPANSION_UP   && f.acceleration<0 && f.directional_efficiency>0.5;
         if(reversal_long||reversal_short)
            strategy = FX_ENTRY_REVERSAL;
        }

      if(strategy==FX_ENTRY_NONE)
        { d.block_reason=FX_BLOCK_SCORE_LOW; return d; }

      d.should_enter = true;
      d.side = side;
      d.strategy = strategy;
      d.score_used = (side==FX_SIDE_BUY)?score.long_score:score.short_score;
      d.signal_id = NewSignalId("FXSIG", now_msc);
      return d;
     }
  };

#endif // FXATM_ENTRYENGINE_MQH
