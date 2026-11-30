//+------------------------------------------------------------------+
//|                                                   RiskManager.mqh |
//|  Guarda de perda diaria, kill switches, limites. 05 §6, §8.      |
//+------------------------------------------------------------------+
#ifndef FXATM_RISKMANAGER_MQH
#define FXATM_RISKMANAGER_MQH

#include "Config.mqh"

class CFXRiskManager
  {
private:
   double   m_day_start_equity;
   datetime m_day_tag;
   bool     m_daily_loss_hit;
   bool     m_halted;
   string   m_halt_reason;
   int      m_consecutive_errors;
   int      m_open_positions;
   int      m_pending_orders;

public:
   void Init()
     {
      m_day_start_equity=0.0; m_day_tag=0; m_daily_loss_hit=false; m_halted=false; m_halt_reason="";
      m_consecutive_errors=0; m_open_positions=0; m_pending_orders=0;
     }

   void RollDayIfNeeded(const datetime server_now)
     {
      MqlDateTime d; TimeToStruct(server_now, d);
      datetime tag = StringToTime(StringFormat("%04d.%02d.%02d", d.year, d.mon, d.day));
      if(tag != m_day_tag)
        {
         m_day_tag = tag;
         m_day_start_equity = AccountInfoDouble(ACCOUNT_EQUITY);
         m_daily_loss_hit = false;
         if(m_halt_reason=="DAILY_LOSS")
           { m_halted=false; m_halt_reason=""; }
        }
     }

   bool CheckDailyLossGuard(const SFXParams &p)
     {
      if(!p.EnableDailyLossGuard)
         return false;
      if(m_day_start_equity<=0)
         m_day_start_equity = AccountInfoDouble(ACCOUNT_EQUITY);

      double equity = AccountInfoDouble(ACCOUNT_EQUITY);
      double day_pnl = equity - m_day_start_equity;
      double limit_pct_money = (p.MaxDailyLossPct>0) ? m_day_start_equity*p.MaxDailyLossPct/100.0 : DBL_MAX;
      double limit_money = (p.MaxDailyLossMoney>0) ? p.MaxDailyLossMoney : DBL_MAX;
      double effective_limit = MathMin(limit_pct_money, limit_money);

      if(day_pnl <= -effective_limit)
        {
         if(!m_daily_loss_hit) { m_daily_loss_hit=true; Halt("DAILY_LOSS"); }
         return true;
        }
      return false;
     }

   void Halt(const string reason) { m_halted=true; m_halt_reason=reason; }

   bool IsHalted() const { return m_halted; }
   string HaltReason() const { return m_halt_reason; }

   void RegisterExecutionError(const SFXParams &p)
     {
      m_consecutive_errors++;
      if(m_consecutive_errors >= p.MaxConsecutiveErrors)
         Halt("EXECUTION_ERRORS");
     }

   void RegisterExecutionSuccess() { m_consecutive_errors=0; }
   int  ConsecutiveErrors() const { return m_consecutive_errors; }

   void SetOpenPositions(const int n) { m_open_positions=n; }
   void SetPendingOrders(const int n) { m_pending_orders=n; }

   bool CanOpenNewPosition(const SFXParams &p) const
     {
      if(m_halted) return false;
      if(m_open_positions >= p.MaxOpenPositions) return false;
      if(m_pending_orders >= p.MaxPendingOrders) return false;
      return true;
     }

   bool AllowedToArmLiveTrading(const SFXParams &p, string &reason) const
     {
      if(!p.EnableDailyLossGuard) { reason="EnableDailyLossGuard=false"; return false; }
      bool has_limit = (p.MaxDailyLossPct>0) || (p.MaxDailyLossMoney>0);
      if(!has_limit) { reason="MaxDailyLossPct e MaxDailyLossMoney ambos <= 0"; return false; }
      return true;
     }
  };

#endif // FXATM_RISKMANAGER_MQH
