//+------------------------------------------------------------------+
//|                                                   RiskManager.mqh |
//|  Guarda de perda diaria, kill switches e limites operacionais.   |
//|  02_B3_EXECUTION_ENGINE_E_STATE_MACHINE.md §6, §8                 |
//+------------------------------------------------------------------+
#ifndef B3OFIHFT_RISKMANAGER_MQH
#define B3OFIHFT_RISKMANAGER_MQH

#include "Config.mqh"

class CB3RiskManager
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
      m_day_start_equity = 0.0;
      m_day_tag = 0;
      m_daily_loss_hit = false;
      m_halted = false;
      m_halt_reason = "";
      m_consecutive_errors = 0;
      m_open_positions = 0;
      m_pending_orders = 0;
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
           {
            m_halted = false;
            m_halt_reason = "";
           }
        }
     }

   // Guarda diaria: considera resultado fechado + flutuante (via equity da conta).
   // Observacao: equity da conta pode incluir outras posicoes externas; o uso
   // recomendado e uma conta/sub-conta dedicada a este EA, ou MaxDailyLossMoney
   // calibrado para a fracao de capital realmente alocada a ele.
   bool CheckDailyLossGuard(const SB3Params &p)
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
         if(!m_daily_loss_hit)
           {
            m_daily_loss_hit = true;
            Halt("DAILY_LOSS");
           }
         return true;
        }
      return false;
     }

   void Halt(const string reason)
     {
      m_halted = true;
      m_halt_reason = reason;
     }

   void ResetManualHalt()
     {
      // Reset manual explicito (nao reseta perda diaria sem virar o dia).
      if(m_halt_reason != "DAILY_LOSS")
        {
         m_halted = false;
         m_halt_reason = "";
         m_consecutive_errors = 0;
        }
     }

   bool IsHalted() const { return m_halted; }
   string HaltReason() const { return m_halt_reason; }

   void RegisterExecutionError(const SB3Params &p)
     {
      m_consecutive_errors++;
      if(m_consecutive_errors >= p.MaxConsecutiveExecutionErrors)
         Halt("EXECUTION_ERRORS");
     }

   void RegisterExecutionSuccess() { m_consecutive_errors = 0; }
   int  ConsecutiveErrors() const { return m_consecutive_errors; }

   void SetOpenPositions(const int n) { m_open_positions = n; }
   void SetPendingOrders(const int n) { m_pending_orders = n; }

   bool CanOpenNewPosition(const SB3Params &p) const
     {
      if(m_halted) return false;
      if(m_open_positions >= p.MaxOpenPositions) return false;
      if(m_pending_orders >= p.MaxPendingEntryOrders) return false;
      return true;
     }

   // Exige guarda ativa e limite > 0 antes de liberar conta real
   // (07_CONTRATO_ENGENHARIA_MQL5.md §4 + CLAUDE.md "perfil do operador").
   bool AllowedToArmLiveTrading(const SB3Params &p, string &reason) const
     {
      if(!p.EnableDailyLossGuard)
        { reason="EnableDailyLossGuard=false"; return false; }
      bool has_limit = (p.MaxDailyLossPct>0) || (p.MaxDailyLossMoney>0);
      if(!has_limit)
        { reason="MaxDailyLossPct e MaxDailyLossMoney ambos <= 0"; return false; }
      return true;
     }
  };

#endif // B3OFIHFT_RISKMANAGER_MQH
