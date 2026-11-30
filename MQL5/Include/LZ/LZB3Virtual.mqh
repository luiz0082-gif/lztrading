//+------------------------------------------------------------------+
//| LZB3Virtual.mqh - TP/SL virtuais (por software) para a B3         |
//| No tester da Clear o preco "last" do WIN$N/WDO$N nao acompanha o   |
//| bid/ask: TP/SL/pendentes de SERVIDOR disparam falso (ou nao       |
//| disparam). Com InpStopsServidor=false o EA envia a ordem sem TP/SL|
//| e guarda os niveis aqui; a saida e por bid/ask (mercado).         |
//| Uso:                                                              |
//|   enviar ordem sem TP/SL; depois LZV_Register(magic, tp, sl)      |
//|   a cada tick:  LZV_Manage(magic, deviation)  (fecha ao cruzar)   |
//|   mover SL/TP: LZV_Set(ticket, tp, sl);  ler: LZV_Get(...)        |
//+------------------------------------------------------------------+
#ifndef LZ_B3_VIRTUAL_MQH
#define LZ_B3_VIRTUAL_MQH

#define LZV_MAX 32

input group "TP/SL VIRTUAIS (B3)"
input bool InpStopsServidor = false;   // false = TP/SL/trailing virtuais (por bid/ask, recomendado na B3 e no tester da Clear); true = ordens de TP/SL no servidor

ulong  g_lzvTicket[LZV_MAX];
double g_lzvTP[LZV_MAX];
double g_lzvSL[LZV_MAX];
int    g_lzvN = 0;

int LZV_Find(const ulong ticket)
  {
   for(int i = 0; i < g_lzvN; i++)
      if(g_lzvTicket[i] == ticket) return i;
   return -1;
  }

void LZV_Set(const ulong ticket, const double tp, const double sl)
  {
   int i = LZV_Find(ticket);
   if(i < 0)
     {
      if(g_lzvN >= LZV_MAX) return;
      i = g_lzvN++;
      g_lzvTicket[i] = ticket;
     }
   g_lzvTP[i] = tp;
   g_lzvSL[i] = sl;
  }

bool LZV_Get(const ulong ticket, double &tp, double &sl)
  {
   int i = LZV_Find(ticket);
   if(i < 0) { tp = 0.0; sl = 0.0; return false; }
   tp = g_lzvTP[i]; sl = g_lzvSL[i];
   return true;
  }

void LZV_Prune()
  {
   for(int i = g_lzvN - 1; i >= 0; i--)
     {
      if(PositionSelectByTicket(g_lzvTicket[i])) continue;
      g_lzvN--;
      g_lzvTicket[i] = g_lzvTicket[g_lzvN];
      g_lzvTP[i]     = g_lzvTP[g_lzvN];
      g_lzvSL[i]     = g_lzvSL[g_lzvN];
     }
  }

// atribui os niveis as posicoes do EA (simbolo + magic) ainda sem registro
void LZV_Register(const long magic, const double tp, const double sl)
  {
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong tk = PositionGetTicket(i);
      if(tk == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if(PositionGetInteger(POSITION_MAGIC) != magic) continue;
      if(LZV_Find(tk) >= 0) continue;
      LZV_Set(tk, tp, sl);
     }
  }

// fecha a mercado a posicao (ticket) por bid/ask; true se o pedido foi aceito
bool LZV_Close(const ulong ticket, const int deviation, const string why)
  {
   if(!PositionSelectByTicket(ticket)) return false;
   bool buy = (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY);
   MqlTradeRequest rq; MqlTradeResult rs; ZeroMemory(rq); ZeroMemory(rs);
   rq.action       = TRADE_ACTION_DEAL;
   rq.position     = ticket;
   rq.symbol       = _Symbol;
   rq.volume       = PositionGetDouble(POSITION_VOLUME);
   rq.type         = buy ? ORDER_TYPE_SELL : ORDER_TYPE_BUY;
   rq.price        = SymbolInfoDouble(_Symbol, buy ? SYMBOL_BID : SYMBOL_ASK);
   rq.deviation    = (ulong)MathMax(deviation, 10);
   rq.magic        = (ulong)PositionGetInteger(POSITION_MAGIC);
   long fm = SymbolInfoInteger(_Symbol, SYMBOL_FILLING_MODE);
   rq.type_filling = ((fm & SYMBOL_FILLING_IOC) != 0) ? ORDER_FILLING_IOC : (((fm & SYMBOL_FILLING_FOK) != 0) ? ORDER_FILLING_FOK : ORDER_FILLING_RETURN);
   rq.comment      = why;
   bool ok = OrderSend(rq, rs);
   PrintFormat("LZ_VIRTUAL | %s | ticket=%I64u ok=%s retcode=%u", why, ticket, ok ? "S" : "N", rs.retcode);
   return ok && (rs.retcode == TRADE_RETCODE_DONE || rs.retcode == TRADE_RETCODE_PLACED || rs.retcode == TRADE_RETCODE_DONE_PARTIAL);
  }

// confere TP/SL virtuais de todas as posicoes do EA; fecha as que cruzaram. Devolve quantas fechou.
int LZV_Manage(const long magic, const int deviation)
  {
   if(InpStopsServidor) return 0;
   LZV_Prune();
   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID), ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   if(bid <= 0 || ask <= 0) return 0;
   int n = 0;
   for(int i = g_lzvN - 1; i >= 0; i--)
     {
      ulong tk = g_lzvTicket[i];
      if(!PositionSelectByTicket(tk)) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol || PositionGetInteger(POSITION_MAGIC) != magic) continue;
      bool buy = (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY);
      double tp = g_lzvTP[i], sl = g_lzvSL[i];
      if(tp > 0 && (buy ? bid >= tp : ask <= tp))      { if(LZV_Close(tk, deviation, "TP_SW")) n++; }
      else if(sl > 0 && (buy ? bid <= sl : ask >= sl)) { if(LZV_Close(tk, deviation, "SL_SW")) n++; }
     }
   return n;
  }

#endif
