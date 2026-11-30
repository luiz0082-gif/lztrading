//+------------------------------------------------------------------+
//|                                               PositionManager.mqh |
//|  Reconciliacao real de posicao por simbolo/magic. 05 §5.         |
//+------------------------------------------------------------------+
#ifndef FXATM_POSITIONMANAGER_MQH
#define FXATM_POSITIONMANAGER_MQH

#include "Config.mqh"

struct SFXPositionState
  {
   bool     has_position;
   ulong    ticket;
   ENUM_FX_SIDE side;
   double   volume;
   double   avg_price;
   long     open_time_msc;
   double   floating_pnl;
  };

class CFXPositionManager
  {
private:
   string m_symbol;
   ulong  m_magic;
   bool   m_is_netting;
   bool   m_external_conflict;

public:
   void Init(const string symbol, const ulong magic)
     {
      m_symbol = symbol;
      m_magic = magic;
      int mode = (int)AccountInfoInteger(ACCOUNT_MARGIN_MODE);
      m_is_netting = (mode == ACCOUNT_MARGIN_MODE_RETAIL_NETTING);
      m_external_conflict = false;
     }

   bool IsNetting() const { return m_is_netting; }
   bool HasExternalConflict() const { return m_external_conflict; }

   SFXPositionState Reconcile()
     {
      SFXPositionState s;
      s.has_position=false; s.ticket=0; s.side=FX_SIDE_NONE; s.volume=0; s.avg_price=0;
      s.open_time_msc=0; s.floating_pnl=0;
      m_external_conflict = false;

      if(!PositionSelect(m_symbol))
         return s;

      long pos_magic = (long)PositionGetInteger(POSITION_MAGIC);
      if(pos_magic != (long)m_magic)
        {
         m_external_conflict = true;
         return s;
        }

      s.has_position = true;
      s.ticket = (ulong)PositionGetInteger(POSITION_IDENTIFIER);
      long type = PositionGetInteger(POSITION_TYPE);
      s.side = (type==POSITION_TYPE_BUY) ? FX_SIDE_BUY : FX_SIDE_SELL;
      s.volume = PositionGetDouble(POSITION_VOLUME);
      s.avg_price = PositionGetDouble(POSITION_PRICE_OPEN);
      s.floating_pnl = PositionGetDouble(POSITION_PROFIT);
      s.open_time_msc = (long)PositionGetInteger(POSITION_TIME_MSC);
      return s;
     }

   bool SumDealsSince(const datetime from_time, double &net_profit, double &commission, double &swap,
                       int &deal_count) const
     {
      net_profit=0; commission=0; swap=0; deal_count=0;
      if(!HistorySelect(from_time, TimeCurrent()))
         return false;
      int total = HistoryDealsTotal();
      for(int i=0;i<total;i++)
        {
         ulong ticket = HistoryDealGetTicket(i);
         if(ticket==0) continue;
         if(HistoryDealGetString(ticket, DEAL_SYMBOL)!=m_symbol) continue;
         if((ulong)HistoryDealGetInteger(ticket, DEAL_MAGIC)!=m_magic) continue;
         net_profit += HistoryDealGetDouble(ticket, DEAL_PROFIT);
         commission += HistoryDealGetDouble(ticket, DEAL_COMMISSION);
         swap       += HistoryDealGetDouble(ticket, DEAL_SWAP);
         deal_count++;
        }
      return true;
     }
  };

#endif // FXATM_POSITIONMANAGER_MQH
