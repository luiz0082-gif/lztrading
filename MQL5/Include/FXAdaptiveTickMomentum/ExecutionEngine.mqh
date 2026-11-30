//+------------------------------------------------------------------+
//|                                               ExecutionEngine.mqh |
//|  MqlTradeRequest nativo. Compra no Ask, vende no Bid, sempre.    |
//|  05 §4.                                                           |
//+------------------------------------------------------------------+
#ifndef FXATM_EXECUTIONENGINE_MQH
#define FXATM_EXECUTIONENGINE_MQH

#include "Config.mqh"

struct SFXExecResult
  {
   bool     sent_ok;
   bool     async;
   uint     retcode;
   ulong    order_ticket;
   ulong    deal_ticket;
   double   price_requested;
   long     request_time_msc;
   string   comment;
  };

class CFXExecutionEngine
  {
private:
   string m_symbol;
   ulong  m_magic;
   double m_point;
   double m_volume_min, m_volume_max, m_volume_step;
   long   m_last_request_hash;
   long   m_last_request_msc;

   ENUM_ORDER_TYPE_FILLING ResolveFilling() const
     {
      int mode = (int)SymbolInfoInteger(m_symbol, SYMBOL_FILLING_MODE);
      if((mode & SYMBOL_FILLING_FOK)!=0) return ORDER_FILLING_FOK;
      if((mode & SYMBOL_FILLING_IOC)!=0) return ORDER_FILLING_IOC;
      return ORDER_FILLING_RETURN;
     }

   double NormalizeVolume(double vol) const
     {
      if(m_volume_step<=0) return vol;
      double steps = MathRound(vol/m_volume_step);
      double v = steps*m_volume_step;
      return MathMax(m_volume_min, MathMin(m_volume_max, v));
     }

public:
   void Init(const string symbol, const ulong magic)
     {
      m_symbol = symbol;
      m_magic = magic;
      m_point = SymbolInfoDouble(symbol, SYMBOL_POINT);
      m_volume_min = SymbolInfoDouble(symbol, SYMBOL_VOLUME_MIN);
      m_volume_max = SymbolInfoDouble(symbol, SYMBOL_VOLUME_MAX);
      m_volume_step = SymbolInfoDouble(symbol, SYMBOL_VOLUME_STEP);
      m_last_request_hash=0; m_last_request_msc=0;
     }

   bool IsDuplicateRequest(const string signal_id, const long now_msc, const int dedup_window_ms)
     {
      long h=0; int n=StringLen(signal_id);
      for(int i=0;i<n;i++) h=h*131+StringGetCharacter(signal_id,i);
      if(h==m_last_request_hash && (now_msc-m_last_request_msc)<dedup_window_ms)
         return true;
      m_last_request_hash=h; m_last_request_msc=now_msc;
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

   SFXExecResult SendMarketOrder(const ENUM_FX_SIDE side, const double volume, const double max_slippage_pips,
                                  const double pip_size, const string comment, const bool use_async,
                                  const ulong position_ticket=0)
     {
      SFXExecResult r;
      r.sent_ok=false; r.async=use_async; r.retcode=0; r.order_ticket=0; r.deal_ticket=0;
      r.price_requested=0; r.request_time_msc=0; r.comment=comment;

      MqlTick tick;
      if(!SymbolInfoTick(m_symbol, tick))
        { r.retcode=TRADE_RETCODE_NO_CHANGES; return r; }

      MqlTradeRequest req; ZeroMemory(req);
      MqlTradeResult  res;  ZeroMemory(res);

      req.action = TRADE_ACTION_DEAL;
      req.symbol = m_symbol;
      req.volume = NormalizeVolume(volume);
      req.magic = m_magic;
      req.comment = comment;
      req.type_filling = ResolveFilling();
      double slippage_points = (m_point>0) ? (max_slippage_pips*pip_size/m_point) : 0;
      req.deviation = (ulong)MathMax(0.0, slippage_points);
      // Fechamento por ticket: funciona tanto em conta netting quanto hedging.
      // Sem isso, em conta hedging um "envio do lado oposto" abre posicao nova
      // em vez de fechar a existente, e o EA nunca mais sai de POSITION_OPEN.
      if(position_ticket != 0)
         req.position = position_ticket;

      if(side==FX_SIDE_BUY)      { req.type=ORDER_TYPE_BUY;  req.price=tick.ask; }
      else if(side==FX_SIDE_SELL){ req.type=ORDER_TYPE_SELL; req.price=tick.bid; }
      else { r.retcode=TRADE_RETCODE_INVALID; return r; }

      r.price_requested = req.price;
      r.request_time_msc = (long)TimeTradeServer()*1000 + (long)(GetTickCount()%1000);

      string chk_reason;
      if(!PreCheck(req, chk_reason))
        { r.retcode=TRADE_RETCODE_INVALID; r.comment=chk_reason; return r; }

      bool ok = use_async ? OrderSendAsync(req, res) : OrderSend(req, res);
      r.sent_ok = ok;
      r.retcode = res.retcode;
      r.order_ticket = res.order;
      r.deal_ticket = res.deal;
      if(!ok)
         r.comment = StringFormat("OrderSend%s retornou false. GetLastError=%d", use_async?"Async":"", GetLastError());
      return r;
     }

   // Fechamento sempre no preco executavel real: Bid fecha compra, Ask fecha venda.
   // position_ticket identifica a posicao a fechar (obrigatorio para funcionar
   // corretamente em conta hedging; em netting tambem funciona e e mais preciso).
   SFXExecResult CloseByVolume(const ENUM_FX_SIDE position_side, const double volume, const double max_slippage_pips,
                                const double pip_size, const string comment, const bool use_async,
                                const ulong position_ticket=0)
     {
      ENUM_FX_SIDE close_side = (position_side==FX_SIDE_BUY) ? FX_SIDE_SELL : FX_SIDE_BUY;
      return SendMarketOrder(close_side, volume, max_slippage_pips, pip_size, comment, use_async, position_ticket);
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

#endif // FXATM_EXECUTIONENGINE_MQH
