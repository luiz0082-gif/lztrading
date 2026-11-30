//+------------------------------------------------------------------+
//|                                                   EntryEngine.mqh |
//|  Logicas de entrada independentes (01 §8) + filtros obrigatorios  |
//|  (01 §9). Decide SE e COMO abrir, nunca executa diretamente.     |
//+------------------------------------------------------------------+
#ifndef B3OFIHFT_ENTRYENGINE_MQH
#define B3OFIHFT_ENTRYENGINE_MQH

#include "Config.mqh"
#include "SignalEngine.mqh"
#include "PriceResponse.mqh"

//--- insumos externos ja resolvidos por outros modulos (gates binarios) --
struct SB3GateInputs
  {
   ENUM_B3_CAPABILITY capability;
   bool book_sides_valid;
   bool data_quality_ok;        // nao INVALID
   long tick_age_ms;
   long book_age_ms;
   int  max_tick_age_ms;
   int  max_book_age_ms;
   int  events_in_window;
   int  min_events_in_window;
   double volatility_ticks;     // medida corrente (ex.: desvio padrao de retorno curto)
   double min_volatility_ticks;
   double max_volatility_ticks;
   bool  session_open;
   bool  manual_window_blocked;
   bool  contract_rollover_blocked;
   bool  can_open_new_position;     // RiskManager/PositionManager: limites de posicao/pendentes
   bool  risk_halted;                // RiskManager: perda diaria/kill switch/execucao
   bool  warmup_done;
   int   reentries_done;
   int   max_reentries;
   bool  closed_since_last_signal;   // exige encerramento confirmado antes de reentrada
  };

struct SB3EntryDecision
  {
   bool   should_enter;
   ENUM_B3_SIDE side;
   ENUM_B3_ENTRY_STRATEGY strategy;
   ENUM_B3_BLOCK_REASON block_reason;
   string signal_id;
   double score_used;
  };

class CB3EntryEngine
  {
private:
   long   m_signal_counter;
   long   m_last_entry_signal_time;

   ENUM_B3_BLOCK_REASON CheckMandatoryFilters(const SB3GateInputs &g) const
     {
      if(!g.warmup_done)             return B3_BLOCK_WARMUP;
      if(g.risk_halted)              return B3_BLOCK_HALTED;
      if(!g.data_quality_ok)         return B3_BLOCK_DATA_INVALID;
      // Em modo TICK_ONLY (degradado) nao ha book por definicao - exigir
      // book_sides_valid/idade do book aqui travaria o EA para sempre, mesmo
      // com AllowDegradedTickMode=true explicitamente habilitado pelo usuario.
      bool require_book = (g.capability != B3_DATA_TICK_ONLY);
      if(require_book && !g.book_sides_valid) return B3_BLOCK_DATA_INVALID;
      if(g.tick_age_ms > g.max_tick_age_ms)   return B3_BLOCK_STALE;
      if(require_book && g.book_age_ms > g.max_book_age_ms) return B3_BLOCK_STALE;
      if(g.events_in_window < g.min_events_in_window) return B3_BLOCK_DATA_INVALID;
      if(g.volatility_ticks < g.min_volatility_ticks || g.volatility_ticks > g.max_volatility_ticks)
         return B3_BLOCK_VOLATILITY;
      if(!g.session_open)            return B3_BLOCK_SESSION;
      if(g.manual_window_blocked)    return B3_BLOCK_MANUAL_WINDOW;
      if(g.contract_rollover_blocked)return B3_BLOCK_SYMBOL_CHANGE;
      if(!g.can_open_new_position)   return B3_BLOCK_MAX_POSITIONS;
      return B3_BLOCK_NONE;
     }

public:
   void Init() { m_signal_counter=0; m_last_entry_signal_time=0; }

   string NewSignalId(const string prefix, const long now_msc)
     {
      m_signal_counter++;
      return StringFormat("%s-%I64d-%I64d", prefix, now_msc, m_signal_counter);
     }

   SB3EntryDecision Evaluate(const SB3FeatureSet &f, const ENUM_B3_REGIME regime,
                              const SB3ScoreResult &score, const SB3Params &p,
                              const SB3GateInputs &g, const CB3PriceResponse &pr,
                              const long now_msc)
     {
      SB3EntryDecision d;
      d.should_enter=false; d.side=B3_SIDE_NONE; d.strategy=B3_ENTRY_NONE;
      d.block_reason=B3_BLOCK_NONE; d.signal_id=""; d.score_used=0;

      if(f.spread_ticks > p.MaxSpreadTicks)
        { d.block_reason=B3_BLOCK_SPREAD; return d; }

      ENUM_B3_BLOCK_REASON mandatory = CheckMandatoryFilters(g);
      if(mandatory != B3_BLOCK_NONE)
        { d.block_reason=mandatory; return d; }

      if(regime==B3_RG_HIGH_SPREAD || regime==B3_RG_STALE_OR_GAP || regime==B3_RG_SHOCK ||
         regime==B3_RG_ROLL_OR_SESSION_TRANSITION)
        { d.block_reason=B3_BLOCK_REGIME; return d; }

      if(!score.coverage_ok)
        { d.block_reason=B3_BLOCK_COVERAGE_LOW; return d; }
      if(!score.edge_ok || score.candidate_side==B3_SIDE_NONE)
        { d.block_reason=B3_BLOCK_SCORE_LOW; return d; }

      // Reentrada: so apos encerramento confirmado e dentro do limite configurado.
      if(g.reentries_done>0 && !g.closed_since_last_signal)
        { d.block_reason=B3_BLOCK_COOLDOWN; return d; }
      if(g.reentries_done >= g.max_reentries)
        { d.block_reason=B3_BLOCK_COOLDOWN; return d; }

      ENUM_B3_ENTRY_STRATEGY strategy = B3_ENTRY_NONE;
      ENUM_B3_SIDE side = score.candidate_side;

      //--- 8.1 Continuacao por pressao: regime de pressao + score + resposta --
      bool pressure_regime = (side==B3_SIDE_BUY && (regime==B3_RG_BUY_PRESSURE || regime==B3_RG_MOMENTUM_UP)) ||
                              (side==B3_SIDE_SELL && (regime==B3_RG_SELL_PRESSURE || regime==B3_RG_MOMENTUM_DOWN));
      bool price_confirms = (side==B3_SIDE_BUY && f.return_ticks>0) || (side==B3_SIDE_SELL && f.return_ticks<0);
      if(pressure_regime && price_confirms && f.price_response_ok)
         strategy = B3_ENTRY_CONTINUATION;

      //--- 8.2 Rompimento com confirmacao -------------------------------
      if(strategy==B3_ENTRY_NONE)
        {
         double hi, lo;
         if(pr.GetRangeOverWindow(5000, hi, lo))
           {
            bool broke_up   = side==B3_SIDE_BUY  && f.mid_price > hi && f.ofi_ok && f.ofi_z>0;
            bool broke_down = side==B3_SIDE_SELL && f.mid_price < lo && f.ofi_ok && f.ofi_z<0;
            if((broke_up || broke_down) && price_confirms && f.spread_ticks <= p.MaxSpreadTicks*0.8)
               strategy = B3_ENTRY_BREAKOUT;
           }
        }

      //--- 8.3 Reversao apos falha de avanco (usa absorcao confirmada) --
      if(strategy==B3_ENTRY_NONE)
        {
         bool reversal_long  = side==B3_SIDE_BUY  && f.absorption_state==B3_ABS_CONFIRMED;
         bool reversal_short = side==B3_SIDE_SELL && f.absorption_state==B3_ABS_CONFIRMED;
         if(reversal_long || reversal_short)
            strategy = B3_ENTRY_REVERSAL;
        }

      if(strategy==B3_ENTRY_NONE)
        { d.block_reason=B3_BLOCK_SCORE_LOW; return d; }

      d.should_enter = true;
      d.side = side;
      d.strategy = strategy;
      d.score_used = (side==B3_SIDE_BUY) ? score.long_score : score.short_score;
      d.signal_id = NewSignalId("B3SIG", now_msc);
      m_last_entry_signal_time = now_msc;
      return d;
     }
  };

#endif // B3OFIHFT_ENTRYENGINE_MQH
