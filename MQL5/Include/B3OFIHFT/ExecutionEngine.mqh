//+------------------------------------------------------------------+
//|                                               ExecutionEngine.mqh |
//|  Envio de ordens com MqlTradeRequest nativo, normalizacao real   |
//|  do simbolo e tratamento de retcodes. 02 §4, 07 §3.               |
//+------------------------------------------------------------------+
#ifndef B3OFIHFT_EXECUTIONENGINE_MQH
#define B3OFIHFT_EXECUTIONENGINE_MQH

#include "Config.mqh"

struct SB3ExecResult
  {
   bool     sent_ok;          // a requisicao foi aceita pelo terminal/servidor (nao e fill)
   bool     async;
   uint     retcode;
   ulong    order_ticket;
   ulong    deal_ticket;
   double   price_requested;
   long     request_time_msc;
   string   comment;
  };

class CB3ExecutionEngine
  {
private:
   string m_symbol;
   ulong  m_magic;
   double m_tick_size;
   double m_volume_min, m_volume_max, m_volume_step;
   long   m_last_request_signal_hash;
   long   m_last_request_msc;

   ENUM_ORDER_TYPE_FILLING ResolveFilling() const
     {
      int mode = (int)SymbolInfoInteger(m_symbol, SYMBOL_FILLING_MODE);
      if((mode & SYMBOL_FILLING_FOK) != 0)  return ORDER_FILLING_FOK;
      if((mode & SYMBOL_FILLING_IOC) != 0)  return ORDER_FILLING_IOC;
      return ORDER_FILLING_RETURN;
     }

   double NormalizeVolume(double vol) const
     {
      if(m_volume_step<=0) return vol;
      double steps = MathRound(vol/m_volume_step);
      double v = steps*m_volume_step;
      v = MathMax(m_volume_min, MathMin(m_volume_max, v));
      return v;
     }

   double NormalizePrice(double price) const
     {
      if(m_tick_size<=0) return price;
      return MathRound(price/m_tick_size)*m_tick_size;
     }

public:
   void Init(const string symbol, const ulong magic)
     {
      m_symbol = symbol;
      m_magic = magic;
      m_tick_size = SymbolInfoDouble(symbol, SYMBOL_TRADE_TICK_SIZE);
      m_volume_min = SymbolInfoDouble(symbol, SYMBOL_VOLUME_MIN);
      m_volume_max = SymbolInfoDouble(symbol, SYMBOL_VOLUME_MAX);
      m_volume_step = SymbolInfoDouble(symbol, SYMBOL_VOLUME_STEP);
      m_last_request_signal_hash = 0;
      m_last_request_msc = 0;
     }

   // Deduplicacao: mesma assinatura de sinal dentro de uma janela curta nao
   // gera segunda requisicao (eventos concorrentes de tick).
   bool IsDuplicateRequest(const string signal_id, const long now_msc, const int dedup_window_ms)
     {
      long h = 0;
      int n = StringLen(signal_id);
      for(int i=0;i<n;i++) h = h*131 + StringGetCharacter(signal_id,i);
      if(h==m_last_request_signal_hash && (now_msc-m_last_request_msc) < dedup_window_ms)
         return true;
      m_last_request_signal_hash = h;
      m_last_request_msc = now_msc;
      return false;
     }

   bool PreCheck(const MqlTradeRequest &req, string &reason) const
     {
      MqlTradeCheckResult check;
      MqlTradeRequest copy = req;
      if(!OrderCheck(copy, check))
        {
         reason = StringFormat("OrderCheck falhou retcode=%d comentario=%s", check.retcode, check.comment);
         return false;
        }
      if(check.retcode!=0 && check.retcode!=TRADE_RETCODE_DONE && check.retcode!=TRADE_RETCODE_PLACED)
        {
         reason = StringFormat("OrderCheck retcode=%d comentario=%s", check.retcode, check.comment);
         return false;
        }
      return true;
     }

   SB3ExecResult SendMarketOrder(const ENUM_B3_SIDE side, const double volume, const double max_slippage_ticks,
                                  const string comment, const bool use_async, const ulong position_ticket=0)
     {
      SB3ExecResult r;
      r.sent_ok=false; r.async=use_async; r.retcode=0; r.order_ticket=0; r.deal_ticket=0;
      r.price_requested=0; r.request_time_msc=0; r.comment=comment;

      MqlTick tick;
      if(!SymbolInfoTick(m_symbol, tick))
        {
         r.retcode = TRADE_RETCODE_NO_CHANGES;
         return r;
        }

      MqlTradeRequest req; ZeroMemory(req);
      MqlTradeResult  res; ZeroMemory(res);

      req.action   = TRADE_ACTION_DEAL;
      req.symbol   = m_symbol;
      req.volume   = NormalizeVolume(volume);
      req.magic    = m_magic;
      req.comment  = comment;
      req.type_filling = ResolveFilling();
      req.deviation = (ulong)MathMax(0.0, max_slippage_ticks);
      // Fechamento por ticket: necessario para funcionar em conta hedging
      // (sem isso, "enviar o lado oposto" abre posicao nova em vez de fechar).
      if(position_ticket != 0)
         req.position = position_ticket;

      if(side==B3_SIDE_BUY)
        {
         req.type = ORDER_TYPE_BUY;
         req.price = NormalizePrice(tick.ask);
        }
      else if(side==B3_SIDE_SELL)
        {
         req.type = ORDER_TYPE_SELL;
         req.price = NormalizePrice(tick.bid);
        }
      else
        {
         r.retcode = TRADE_RETCODE_INVALID;
         return r;
        }

      r.price_requested = req.price;
      r.request_time_msc = (long)TimeTradeServer()*1000 + (long)(GetTickCount()%1000);

      string chk_reason;
      if(!PreCheck(req, chk_reason))
        {
         r.retcode = TRADE_RETCODE_INVALID;
         r.comment = chk_reason;
         return r;
        }

      bool ok;
      if(use_async)
         ok = OrderSendAsync(req, res);
      else
         ok = OrderSend(req, res);

      r.sent_ok = ok;
      r.retcode = res.retcode;
      r.order_ticket = res.order;
      r.deal_ticket = res.deal;
      if(!ok)
         r.comment = StringFormat("OrderSend%s retornou false. GetLastError=%d", use_async?"Async":"", GetLastError());

      // Retorno verdadeiro apenas significa que a solicitacao foi enviada /
      // aceita pelo sistema; a confirmacao real vem de OnTradeTransaction +
      // reconciliacao de posicao (feita pelo PositionManager).
      return r;
     }

   SB3ExecResult CloseByVolume(const ENUM_B3_SIDE position_side, const double volume,
                                const double max_slippage_ticks, const string comment, const bool use_async,
                                const ulong position_ticket=0)
     {
      // Fechar e o lado oposto da posicao aberta, pelo ticket (netting ou hedging).
      ENUM_B3_SIDE close_side = (position_side==B3_SIDE_BUY) ? B3_SIDE_SELL : B3_SIDE_BUY;
      return SendMarketOrder(close_side, volume, max_slippage_ticks, comment, use_async, position_ticket);
     }

   bool CancelPendingByTicket(const ulong ticket) const
     {
      MqlTradeRequest req; ZeroMemory(req);
      MqlTradeResult  res;  ZeroMemory(res);
      req.action = TRADE_ACTION_REMOVE;
      req.order = ticket;
      return OrderSend(req, res) && (res.retcode==TRADE_RETCODE_DONE);
     }
  };

#endif // B3OFIHFT_EXECUTIONENGINE_MQH
