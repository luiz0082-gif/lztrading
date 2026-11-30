//+------------------------------------------------------------------+
//| IRC_ExecutionManager.mqh - portao de entrada, envio assincrono,   |
//| fechamento com reenvio controlado, SL opcional e limite diario.   |
//| Envio aceito NAO e execucao: a confirmacao vem da posicao/deal    |
//| observados (IRC_StateMachine/RC) e do OnTradeTransaction.         |
//+------------------------------------------------------------------+
#ifndef IRC_EXECUTIONMANAGER_MQH
#define IRC_EXECUTIONMANAGER_MQH

#include "IRC_PositionReconciler.mqh"

double LV_Lots(const int dir);   // alavancagem (IRC_Leverage.mqh); sem ALAV devolve InpLots

int    g_dayKey = 0;
double g_dayRealized = 0.0;
bool   g_dayLimitHit = false;
int    g_dayEpisodes = 0;

bool EX_RetcodeOk(const uint rc)
  {
   return (rc == TRADE_RETCODE_DONE || rc == TRADE_RETCODE_DONE_PARTIAL || rc == TRADE_RETCODE_PLACED);
  }

bool EX_SessionOk()
  {
   if(!InpUseSession) return true;
   long now = IRC_NowMsc();
   MqlDateTime d;
   TimeToStruct((datetime)(now / 1000), d);
   int m = d.hour * 60 + d.min;
   int a = InpStartHour * 60 + InpStartMinute;
   int b = InpEndHour * 60 + InpEndMinute;
   return (m >= a && m < b);
  }

string EX_TradeModeLabel()
  {
   if(!InpEnableTrading) return "DISABLED (observacao)";
   if(g_isTester) return "TESTER";
   if(AccountInfoInteger(ACCOUNT_TRADE_MODE) == ACCOUNT_TRADE_MODE_REAL)
      return (InpAllowLiveAccount ? "LIVE ENABLED" : "LIVE BLOQUEADA");
   return "DEMO";
  }

//--- resultado do dia (realizado) pelas execucoes do magic/simbolo
double DL_RealizedToday()
  {
   long now = IRC_NowMsc();
   MqlDateTime d;
   TimeToStruct((datetime)(now / 1000), d);
   d.hour = 0; d.min = 0; d.sec = 0;
   datetime ds = StructToTime(d);
   if(!HistorySelect(ds, ds + 86400)) return g_dayRealized;
   double s = 0.0;
   int n = HistoryDealsTotal();
   for(int i = 0; i < n; i++)
     {
      ulong t = HistoryDealGetTicket(i);
      if(t == 0) continue;
      if(HistoryDealGetString(t, DEAL_SYMBOL) != _Symbol) continue;
      if((ulong)HistoryDealGetInteger(t, DEAL_MAGIC) != InpMagic) continue;
      s += HistoryDealGetDouble(t, DEAL_PROFIT) + HistoryDealGetDouble(t, DEAL_COMMISSION)
           + HistoryDealGetDouble(t, DEAL_FEE) + HistoryDealGetDouble(t, DEAL_SWAP);
     }
   return s;
  }

//--- portao de entrada: "" = liberado; senao, codigo do bloqueio
string EX_Gate(const int dir)
  {
   if(g_symErr != "")    return "SYMBOL_INVALID";
   if(g_uiPaused)        return "UI_PAUSED";
   if(!InpEnableTrading) return "TRADING_DISABLED";
   if(!g_isTester && AccountInfoInteger(ACCOUNT_TRADE_MODE) == ACCOUNT_TRADE_MODE_REAL && !InpAllowLiveAccount)
      return "LIVE_ACCOUNT_BLOCKED";
   if(!g_isTester && (!TerminalInfoInteger(TERMINAL_TRADE_ALLOWED) || !MQLInfoInteger(MQL_TRADE_ALLOWED)))
      return "TRADE_DISABLED";
   if(!AccountInfoInteger(ACCOUNT_TRADE_EXPERT)) return "TRADE_DISABLED";
   long tm = SymbolInfoInteger(_Symbol, SYMBOL_TRADE_MODE);
   if(!(tm == SYMBOL_TRADE_MODE_FULL || (tm == SYMBOL_TRADE_MODE_LONGONLY && dir > 0) || (tm == SYMBOL_TRADE_MODE_SHORTONLY && dir < 0)))
      return "TRADE_DISABLED";
   if(g_conflict || g_instanceDup) return "POSITION_CONFLICT";
   if(g_backlog)                   return "FEED_BACKLOG";
   if(g_feed != FEED_OK)           return (g_feed == FEED_STALE ? "FEED_STALE" : (g_feed == FEED_BACKLOG ? "FEED_BACKLOG" : "FEED_WARMUP"));
   long now = IRC_NowMsc();
   if(TF_LastStale(now))           return "FEED_STALE";
   if(g_bid <= 0.0 || g_ask <= 0.0 || g_ask < g_bid) return "SPREAD_TOO_WIDE";
   if(IRC_SpreadTicks() > InpMaxSpreadTicks + IRC_EPS) return "SPREAD_TOO_WIDE";
   if(!EX_SessionOk())             return "OUT_OF_SESSION";
   if(LZEod_NoNewEntries())        return "EOD_NO_ENTRIES";
   if(g_dayLimitHit)               return "DAILY_LOSS_LIMIT";
   double vol = LV_Lots(dir);
   if(vol <= 0.0 || vol > g_vMax + 1e-9) return "VOLUME_INVALID";
   // reconciliacao antes de cada ordem: nada proprio aberto ou pendente
   ulong tk, id; double pr, v; int dr; long tms; int n;
   if(RC_FindOwn(tk, id, pr, v, dr, tms, n)) return "ORDER_PENDING";
   if(RC_OwnOrders() > 0)                    return "ORDER_PENDING";
   string fw;
   if(RC_Foreign(fw))                        return "POSITION_CONFLICT";
   double margin = 0.0;
   double price = (dir > 0 ? g_ask : g_bid);
   if(OrderCalcMargin(dir > 0 ? ORDER_TYPE_BUY : ORDER_TYPE_SELL, _Symbol, vol, price, margin))
     {
      if(margin > AccountInfoDouble(ACCOUNT_MARGIN_FREE)) return "MARGIN_CHECK_FAILED";
     }
   else if(!g_isTester) return "MARGIN_CHECK_FAILED";
   return "";
  }

//--- envio assincrono da entrada a mercado (TP=0, SL=0; SL opcional aplicado apos a execucao)
bool EX_SendEntry(const int dir, const int leg)
  {
   long   now = IRC_NowMsc();
   double vol = LV_Lots(dir);
   double price = (dir > 0 ? g_ask : g_bid);
   IRC_LegReset();
   g_tradeCounter++;
   g_leg.leg = leg;
   g_leg.dir = dir;
   g_leg.tradeId = g_tradeCounter;
   g_leg.volReq = vol;
   g_leg.decisionPrice = RB_Px(0);
   g_leg.decisionMsc = RB_Msc(0);
   g_leg.reqPrice = price;
   g_leg.reqMsc = now;
   g_leg.spreadEntry = IRC_SpreadTicks();
   string cm = StringFormat("IRC %s %s", leg == LEG_FADE ? "F" : "C", g_ep.id);
   bool ok = (dir > 0 ? g_trade.Buy(vol, _Symbol, price, 0.0, 0.0, cm) : g_trade.Sell(vol, _Symbol, price, 0.0, 0.0, cm));
   MqlTradeResult r;
   g_trade.Result(r);
   g_leg.reqId = r.request_id;
   g_leg.order = r.order;
   g_leg.entryRetcode = r.retcode;
   string det = StringFormat("%s %s vol=%.2f preco=%s decisao=%s bid=%s ask=%s ok=%s retcode=%u %s req=%u",
                             IRC_LegName(leg), dir > 0 ? "BUY" : "SELL", vol, DoubleToString(price, g_digits),
                             DoubleToString(g_leg.decisionPrice, g_digits + 1), DoubleToString(g_bid, g_digits), DoubleToString(g_ask, g_digits),
                             ok ? "S" : "N", r.retcode, r.comment, r.request_id);
   PrintFormat("IRC | ORDEM ep=%s %s", g_ep.id, det);
   if(!ok || !EX_RetcodeOk(r.retcode))
     {
      TL_Ev("ORDER_REJECTED", "EXECUTION_REJECTED", false, det);
      if(r.retcode == TRADE_RETCODE_NO_MONEY) LV_OnNoMoney();
      IRC_LegReset();
      return false;
     }
   TL_Ev("ORDER_SENT", IRC_LegName(leg), true, det);
   g_ep.trades++;
   if(leg == LEG_FADE) g_ep.fadeUsed = true; else g_ep.contUsed = true;
   return true;
  }

//--- envia (ou reenvia) o fechamento da posicao confirmada
void EX_SendClose()
  {
   long now = IRC_NowMsc();
   g_leg.lastCloseTry = now;
   g_leg.closeTries++;
   g_leg.exitRejected = false;
   bool ok = g_trade.PositionClose(g_leg.ticket, SP_DeviationPoints());
   MqlTradeResult r;
   g_trade.Result(r);
   g_leg.exitReqId = r.request_id;
   g_leg.exitRetcode = r.retcode;
   string det = StringFormat("ticket=%I64u tentativa=%d ok=%s retcode=%u %s motivo=%s", g_leg.ticket, g_leg.closeTries,
                             ok ? "S" : "N", r.retcode, r.comment, g_leg.exitReason);
   if(!ok || !EX_RetcodeOk(r.retcode))
     {
      g_leg.exitRejected = true;
      TL_Ev("EXIT_REJECTED", "EXECUTION_REJECTED", false, det);
      PrintFormat("IRC | FECHAMENTO RECUSADO %s", det);
      if(g_leg.closeTries == InpMaxCloseRetries)
         Alert("IRC ", IRC_ASSET, ": fechamento recusado ", IntegerToString(g_leg.closeTries), " vezes; tentativas seguem a cada 5 s. Verifique a posicao.");
     }
   else
      TL_Ev("EXIT_SENT", g_leg.exitReason, false, det);
  }

//--- pedido de fechamento pela logica (nao repete se ja pendente)
void EX_RequestClose(const string reason)
  {
   if(g_leg.ticket == 0 || g_leg.exitReq) return;
   g_leg.exitReq = true;
   g_leg.exitReason = reason;
   g_leg.exitReqMsc = IRC_NowMsc();
   g_leg.exitReqPrice = (g_leg.dir > 0 ? g_bid : g_ask);
   g_leg.exitSpread = IRC_SpreadTicks();
   int to = (g_leg.leg == LEG_FADE ? ST_FADE_EXIT_PENDING : ST_CONTINUATION_EXIT_PENDING);
   SM_Set(to, reason);
   EX_SendClose();
  }

//--- SL opcional na corretora apos a execucao (nunca implicito)
void EX_ApplyStopLoss()
  {
   if(!InpUseStopLoss || InpStopLossTicks <= 0 || g_leg.ticket == 0) return;
   double sl = SP_NormPrice(g_leg.fillPrice - g_leg.dir * InpStopLossTicks * g_ts);
   double ref = (g_leg.dir > 0 ? g_bid : g_ask);
   double minDist = (double)MathMax(g_stopsLvl, g_freezeLvl) * g_point;
   if((g_leg.dir > 0 && ref - sl < minDist) || (g_leg.dir < 0 && sl - ref < minDist))
     {
      TL_Ev("SL_FAILED", "SL_TOO_CLOSE", false, StringFormat("sl=%s ref=%s minimo=%s", DoubleToString(sl, g_digits), DoubleToString(ref, g_digits), DoubleToString(minDist, g_digits)));
      Alert("IRC ", IRC_ASSET, ": SL nao aplicado (distancia minima). Posicao SEM stop.");
      return;
     }
   bool ok = g_trade.PositionModify(g_leg.ticket, sl, 0.0);
   uint rc = g_trade.ResultRetcode();
   TL_Ev(ok && EX_RetcodeOk(rc) ? "SL_SENT" : "SL_FAILED", "OPTIONAL_STOP_LOSS", false,
         StringFormat("sl=%s retcode=%u %s", DoubleToString(sl, g_digits), rc, g_trade.ResultRetcodeDescription()));
   if(!ok || !EX_RetcodeOk(rc)) Alert("IRC ", IRC_ASSET, ": falha ao aplicar SL. Posicao SEM stop.");
  }

#endif
