//+------------------------------------------------------------------+
//|                                                 StateMachine.mqh  |
//|  Transicoes explicitas e testaveis. 02 §3.                       |
//+------------------------------------------------------------------+
#ifndef B3OFIHFT_STATEMACHINE_MQH
#define B3OFIHFT_STATEMACHINE_MQH

#include "Config.mqh"

class CB3StateMachine
  {
private:
   ENUM_B3_STATE m_state;
   ENUM_B3_STATE m_prev_state;
   long          m_state_since_msc;
   string        m_last_reason;

   bool IsAllowed(const ENUM_B3_STATE from, const ENUM_B3_STATE to) const
     {
      if(from==to) return true;
      switch(from)
        {
         case B3_ST_BOOT:              return to==B3_ST_CAPABILITY_CHECK || to==B3_ST_HALTED || to==B3_ST_SHUTDOWN;
         case B3_ST_CAPABILITY_CHECK:  return to==B3_ST_WARMUP || to==B3_ST_DEGRADED || to==B3_ST_HALTED || to==B3_ST_SHUTDOWN;
         case B3_ST_WARMUP:            return to==B3_ST_READY || to==B3_ST_HALTED || to==B3_ST_DEGRADED || to==B3_ST_SHUTDOWN;
         case B3_ST_READY:             return to==B3_ST_SIGNAL_CANDIDATE || to==B3_ST_HALTED || to==B3_ST_DEGRADED ||
                                               to==B3_ST_WARMUP || to==B3_ST_SHUTDOWN || to==B3_ST_POSITION_OPEN;
         case B3_ST_SIGNAL_CANDIDATE:  return to==B3_ST_ENTRY_REQUESTED || to==B3_ST_READY || to==B3_ST_HALTED || to==B3_ST_SHUTDOWN;
         case B3_ST_ENTRY_REQUESTED:   return to==B3_ST_ENTRY_PENDING || to==B3_ST_READY || to==B3_ST_HALTED || to==B3_ST_SHUTDOWN;
         case B3_ST_ENTRY_PENDING:     return to==B3_ST_POSITION_OPEN || to==B3_ST_READY || to==B3_ST_COOLDOWN || to==B3_ST_HALTED || to==B3_ST_SHUTDOWN;
         // B3_ST_COOLDOWN tambem e permitido diretamente: a reconciliacao de
         // posicao (rede de seguranca) pode detectar um fechamento real antes
         // de qualquer OnTradeTransaction/EXIT_REQUESTED ter sido processado.
         case B3_ST_POSITION_OPEN:     return to==B3_ST_EXIT_REQUESTED || to==B3_ST_COOLDOWN || to==B3_ST_HALTED || to==B3_ST_SHUTDOWN;
         case B3_ST_EXIT_REQUESTED:    return to==B3_ST_EXIT_PENDING || to==B3_ST_POSITION_OPEN || to==B3_ST_HALTED || to==B3_ST_SHUTDOWN;
         case B3_ST_EXIT_PENDING:      return to==B3_ST_COOLDOWN || to==B3_ST_POSITION_OPEN || to==B3_ST_HALTED || to==B3_ST_SHUTDOWN;
         case B3_ST_COOLDOWN:          return to==B3_ST_READY || to==B3_ST_HALTED || to==B3_ST_SHUTDOWN;
         case B3_ST_HALTED:            return to==B3_ST_WARMUP || to==B3_ST_READY || to==B3_ST_SHUTDOWN;
         case B3_ST_DEGRADED:          return to==B3_ST_WARMUP || to==B3_ST_READY || to==B3_ST_HALTED || to==B3_ST_SHUTDOWN;
         case B3_ST_SHUTDOWN:          return false;
        }
      return false;
     }

public:
   void Init()
     {
      m_state = B3_ST_BOOT;
      m_prev_state = B3_ST_BOOT;
      m_state_since_msc = 0;
      m_last_reason = "init";
     }

   ENUM_B3_STATE State() const { return m_state; }
   ENUM_B3_STATE PreviousState() const { return m_prev_state; }
   long StateSinceMs() const { return m_state_since_msc; }
   string LastReason() const { return m_last_reason; }

   bool TrySetState(const ENUM_B3_STATE to, const string reason, const long now_msc)
     {
      if(!IsAllowed(m_state, to))
         return false;
      if(to != m_state)
        {
         m_prev_state = m_state;
         m_state = to;
         m_state_since_msc = now_msc;
        }
      m_last_reason = reason;
      return true;
     }

   bool CanTrade() const { return m_state==B3_ST_READY || m_state==B3_ST_SIGNAL_CANDIDATE; }
   bool HasOpenExposure() const
     {
      return m_state==B3_ST_POSITION_OPEN || m_state==B3_ST_EXIT_REQUESTED || m_state==B3_ST_EXIT_PENDING;
     }
  };

#endif // B3OFIHFT_STATEMACHINE_MQH
