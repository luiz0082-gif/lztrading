//+------------------------------------------------------------------+
//|                                                 StateMachine.mqh  |
//|  Transicoes explicitas e validadas. Mesma familia de estados do  |
//|  B3_OFI_HFT, implementada de forma independente.                 |
//+------------------------------------------------------------------+
#ifndef FXATM_STATEMACHINE_MQH
#define FXATM_STATEMACHINE_MQH

#include "Config.mqh"

class CFXStateMachine
  {
private:
   ENUM_FX_STATE m_state;
   ENUM_FX_STATE m_prev_state;
   long          m_state_since_msc;
   string        m_last_reason;

   bool IsAllowed(const ENUM_FX_STATE from, const ENUM_FX_STATE to) const
     {
      if(from==to) return true;
      switch(from)
        {
         case FX_ST_BOOT:             return to==FX_ST_CAPABILITY_CHECK || to==FX_ST_HALTED || to==FX_ST_SHUTDOWN;
         case FX_ST_CAPABILITY_CHECK: return to==FX_ST_WARMUP || to==FX_ST_DEGRADED || to==FX_ST_HALTED || to==FX_ST_SHUTDOWN;
         case FX_ST_WARMUP:           return to==FX_ST_READY || to==FX_ST_HALTED || to==FX_ST_DEGRADED || to==FX_ST_SHUTDOWN;
         case FX_ST_READY:            return to==FX_ST_SIGNAL_CANDIDATE || to==FX_ST_HALTED || to==FX_ST_DEGRADED ||
                                              to==FX_ST_WARMUP || to==FX_ST_SHUTDOWN || to==FX_ST_POSITION_OPEN;
         case FX_ST_SIGNAL_CANDIDATE: return to==FX_ST_ENTRY_REQUESTED || to==FX_ST_READY || to==FX_ST_HALTED || to==FX_ST_SHUTDOWN;
         case FX_ST_ENTRY_REQUESTED:  return to==FX_ST_ENTRY_PENDING || to==FX_ST_READY || to==FX_ST_HALTED || to==FX_ST_SHUTDOWN;
         case FX_ST_ENTRY_PENDING:    return to==FX_ST_POSITION_OPEN || to==FX_ST_READY || to==FX_ST_COOLDOWN || to==FX_ST_HALTED || to==FX_ST_SHUTDOWN;
         // FX_ST_COOLDOWN tambem e permitido diretamente: a reconciliacao de
         // posicao (rede de seguranca) pode detectar um fechamento real antes
         // de qualquer OnTradeTransaction/EXIT_REQUESTED ter sido processado.
         case FX_ST_POSITION_OPEN:    return to==FX_ST_EXIT_REQUESTED || to==FX_ST_COOLDOWN || to==FX_ST_HALTED || to==FX_ST_SHUTDOWN;
         case FX_ST_EXIT_REQUESTED:   return to==FX_ST_EXIT_PENDING || to==FX_ST_POSITION_OPEN || to==FX_ST_HALTED || to==FX_ST_SHUTDOWN;
         case FX_ST_EXIT_PENDING:     return to==FX_ST_COOLDOWN || to==FX_ST_POSITION_OPEN || to==FX_ST_HALTED || to==FX_ST_SHUTDOWN;
         case FX_ST_COOLDOWN:         return to==FX_ST_READY || to==FX_ST_HALTED || to==FX_ST_SHUTDOWN;
         case FX_ST_HALTED:           return to==FX_ST_WARMUP || to==FX_ST_READY || to==FX_ST_SHUTDOWN;
         case FX_ST_DEGRADED:         return to==FX_ST_WARMUP || to==FX_ST_READY || to==FX_ST_HALTED || to==FX_ST_SHUTDOWN;
         case FX_ST_SHUTDOWN:         return false;
        }
      return false;
     }

public:
   void Init() { m_state=FX_ST_BOOT; m_prev_state=FX_ST_BOOT; m_state_since_msc=0; m_last_reason="init"; }

   ENUM_FX_STATE State() const { return m_state; }
   ENUM_FX_STATE PreviousState() const { return m_prev_state; }

   bool TrySetState(const ENUM_FX_STATE to, const string reason, const long now_msc)
     {
      if(!IsAllowed(m_state, to))
         return false;
      if(to != m_state) { m_prev_state=m_state; m_state=to; m_state_since_msc=now_msc; }
      m_last_reason = reason;
      return true;
     }

   bool CanTrade() const { return m_state==FX_ST_READY || m_state==FX_ST_SIGNAL_CANDIDATE; }
  };

#endif // FXATM_STATEMACHINE_MQH
