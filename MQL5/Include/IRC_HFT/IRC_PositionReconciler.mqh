//+------------------------------------------------------------------+
//| IRC_PositionReconciler.mqh - estado interno x terminal            |
//| Posicao propria = simbolo + magic. Netting/Exchange: uma posicao  |
//| por simbolo (exige exclusividade). Hedging: identifica por ticket.|
//+------------------------------------------------------------------+
#ifndef IRC_POSITIONRECONCILER_MQH
#define IRC_POSITIONRECONCILER_MQH

#include "IRC_ProfitManager.mqh"

// localiza a posicao propria; n = quantas existem
bool RC_FindOwn(ulong &tk, ulong &id, double &price, double &vol, int &dir, long &tmsc, int &n)
  {
   tk = 0; id = 0; price = 0.0; vol = 0.0; dir = 0; tmsc = 0; n = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong t = PositionGetTicket(i);
      if(t == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if((ulong)PositionGetInteger(POSITION_MAGIC) != InpMagic) continue;
      n++;
      if(tk == 0 || (g_leg.ticket != 0 && t == g_leg.ticket))
        {
         tk    = t;
         id    = (ulong)PositionGetInteger(POSITION_IDENTIFIER);
         price = PositionGetDouble(POSITION_PRICE_OPEN);
         vol   = PositionGetDouble(POSITION_VOLUME);
         dir   = (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY ? 1 : -1);
         tmsc  = PositionGetInteger(POSITION_TIME_MSC);
        }
     }
   return (tk != 0);
  }

int RC_OwnOrders()
  {
   int c = 0;
   for(int i = OrdersTotal() - 1; i >= 0; i--)
     {
      ulong t = OrderGetTicket(i);
      if(t == 0) continue;
      if(OrderGetString(ORDER_SYMBOL) != _Symbol) continue;
      if((ulong)OrderGetInteger(ORDER_MAGIC) != InpMagic) continue;
      c++;
     }
   return c;
  }

void RC_CancelOwnOrders(const string why)
  {
   for(int i = OrdersTotal() - 1; i >= 0; i--)
     {
      ulong t = OrderGetTicket(i);
      if(t == 0) continue;
      if(OrderGetString(ORDER_SYMBOL) != _Symbol) continue;
      if((ulong)OrderGetInteger(ORDER_MAGIC) != InpMagic) continue;
      bool ok = g_trade.OrderDelete(t);
      TL_Ev("ORDER_CANCEL", why, false, StringFormat("ordem=%I64u ok=%s retcode=%u", t, ok ? "S" : "N", g_trade.ResultRetcode()));
     }
  }

// conta hedging: cada EA tem as proprias posicoes (por magic); em netting as posicoes se fundem
bool RC_IsHedging()
  {
   return ((ENUM_ACCOUNT_MARGIN_MODE)AccountInfoInteger(ACCOUNT_MARGIN_MODE) == ACCOUNT_MARGIN_MODE_RETAIL_HEDGING);
  }

// posicao/ordem de terceiros no simbolo. Com InpBlockOnForeign=false (padrao) e conta hedging, nao bloqueia:
// o IRC so enxerga e gerencia as proprias posicoes/ordens (magic proprio).
bool RC_Foreign(string &why)
  {
   why = "";
   if(!InpBlockOnForeign && RC_IsHedging()) return false;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong t = PositionGetTicket(i);
      if(t == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if((ulong)PositionGetInteger(POSITION_MAGIC) != InpMagic)
        {
         why = StringFormat("POSITION_CONFLICT posicao=%I64u magic=%I64d", t, PositionGetInteger(POSITION_MAGIC));
         return true;
        }
     }
   for(int i = OrdersTotal() - 1; i >= 0; i--)
     {
      ulong t = OrderGetTicket(i);
      if(t == 0) continue;
      if(OrderGetString(ORDER_SYMBOL) != _Symbol) continue;
      if((ulong)OrderGetInteger(ORDER_MAGIC) != InpMagic)
        {
         why = StringFormat("ORDER_CONFLICT ordem=%I64u magic=%I64d", t, OrderGetInteger(ORDER_MAGIC));
         return true;
        }
     }
   return false;
  }

// dados das execucoes da posicao (entrada, saida, resultado, custos registrados)
bool RC_DealInfo(const ulong ident, double &inPx, double &outPx, long &outMsc, double &profit, double &comm,
                 int &reason, string &comment, double &outVol)
  {
   inPx = 0.0; outPx = 0.0; outMsc = 0; profit = 0.0; comm = 0.0; reason = -1; comment = ""; outVol = 0.0;
   if(ident == 0 || !HistorySelectByPosition((long)ident)) return false;
   double inV = 0.0, inPV = 0.0, oPV = 0.0;
   int nd = HistoryDealsTotal();
   for(int i = 0; i < nd; i++)
     {
      ulong d = HistoryDealGetTicket(i);
      if(d == 0) continue;
      long   entry = HistoryDealGetInteger(d, DEAL_ENTRY);
      double v = HistoryDealGetDouble(d, DEAL_VOLUME);
      double p = HistoryDealGetDouble(d, DEAL_PRICE);
      profit += HistoryDealGetDouble(d, DEAL_PROFIT) + HistoryDealGetDouble(d, DEAL_SWAP);
      comm   += HistoryDealGetDouble(d, DEAL_COMMISSION) + HistoryDealGetDouble(d, DEAL_FEE);
      if(entry == DEAL_ENTRY_IN) { inV += v; inPV += p * v; }
      else if(entry == DEAL_ENTRY_OUT || entry == DEAL_ENTRY_OUT_BY || entry == DEAL_ENTRY_INOUT)
        {
         outVol += v; oPV += p * v;
         outMsc  = HistoryDealGetInteger(d, DEAL_TIME_MSC);
         reason  = (int)HistoryDealGetInteger(d, DEAL_REASON);
         comment = HistoryDealGetString(d, DEAL_COMMENT);
        }
     }
   if(inV > 0.0)    inPx  = inPV / inV;
   if(outVol > 0.0) outPx = oPV / outVol;
   return (outVol > 0.0);
  }

#endif
