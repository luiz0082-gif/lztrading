//+------------------------------------------------------------------+
//| LZB3Eod.mqh - fechamento obrigatorio do dia (B3)                  |
//| Fecha posicoes e cancela pendentes do EA ate o horario definido   |
//| (padrao 17:30, hora do servidor = Brasilia na Clear), antes da    |
//| corretora encerrar o dia. Bloqueia novas entradas nos minutos     |
//| anteriores. Uso:                                                  |
//|   OnTick/OnTimer: if(LZEod_Tick(magicLo, magicHi, deviation)) return;|
//|   porta de entrada: if(LZEod_NoNewEntries()) return/false;        |
//+------------------------------------------------------------------+
#ifndef LZ_B3_EOD_MQH
#define LZ_B3_EOD_MQH

input group "FECHAMENTO DO DIA (B3)"
input bool InpEodAtivo           = true;   // Fechar todas as posicoes e cancelar pendentes no horario abaixo
input int  InpEodHora            = 17;     // Hora do fechamento (servidor)
input int  InpEodMinuto          = 30;     // Minuto do fechamento (servidor)
input int  InpEodSemEntradasMin  = 5;      // Minutos antes do fechamento sem novas entradas
input bool InpEodFechaPosicoes   = true;   // No horario: true = fecha tambem as posicoes abertas; false = so cancela pendentes e nao abre mais (posicoes seguem ate o alvo)

datetime g_lzEodLastSec = 0;   // ultima tentativa (segundo do servidor: funciona no tester e ao vivo)
bool  g_lzEodLogged  = false;

int LZEod_MinutoDoDia()
  {
   datetime t = TimeTradeServer();
   if(t <= 0) t = TimeCurrent();
   MqlDateTime d; TimeToStruct(t, d);
   return d.hour * 60 + d.min;
  }

// true a partir de (fechamento - minutos de folga): nao abrir nada novo
bool LZEod_NoNewEntries()
  {
   if(!InpEodAtivo) return false;
   return LZEod_MinutoDoDia() >= InpEodHora * 60 + InpEodMinuto - MathMax(0, InpEodSemEntradasMin);
  }

bool LZEod_Fechamento()
  {
   if(!InpEodAtivo) return false;
   return LZEod_MinutoDoDia() >= InpEodHora * 60 + InpEodMinuto;
  }

ENUM_ORDER_TYPE_FILLING LZEod_Filling()
  {
   long fm = SymbolInfoInteger(_Symbol, SYMBOL_FILLING_MODE);
   if((fm & SYMBOL_FILLING_IOC) != 0) return ORDER_FILLING_IOC;
   if((fm & SYMBOL_FILLING_FOK) != 0) return ORDER_FILLING_FOK;
   return ORDER_FILLING_RETURN;
  }

bool LZEod_MagicOk(const long mg, const long lo, const long hi)
  {
   if(hi < lo) return true;          // faixa invertida = qualquer magic (use com cuidado)
   return (mg >= lo && mg <= hi);
  }

// Fecha tudo do EA (simbolo + faixa de magic) e cancela as pendentes. Devolve true quando
// o horario de fechamento ja passou (o EA deve encerrar o tick); false antes disso.
bool LZEod_Tick(const long magicLo, const long magicHi, const int deviation)
  {
   if(!LZEod_Fechamento()) { g_lzEodLogged = false; return false; }

   // uma rodada completa por segundo do servidor; cada rodada fecha TODAS as posicoes do EA
   datetime agora = TimeCurrent();
   if(agora == g_lzEodLastSec) return true;
   g_lzEodLastSec = agora;

   bool restou = false;
   for(int i = OrdersTotal() - 1; i >= 0; i--)
     {
      ulong tk = OrderGetTicket(i);
      if(tk == 0) continue;
      if(OrderGetString(ORDER_SYMBOL) != _Symbol) continue;
      if(!LZEod_MagicOk(OrderGetInteger(ORDER_MAGIC), magicLo, magicHi)) continue;
      MqlTradeRequest rq; MqlTradeResult rs; ZeroMemory(rq); ZeroMemory(rs);
      rq.action = TRADE_ACTION_REMOVE; rq.order = tk;
      if(!OrderSend(rq, rs)) restou = true;
     }

   if(!InpEodFechaPosicoes)
     {
      // so cancela pendentes e bloqueia entradas; o EA continua gerenciando as posicoes abertas
      if(!g_lzEodLogged)
        {
         g_lzEodLogged = true;
         PrintFormat("LZ_EOD | %02d:%02d atingido: pendentes canceladas, sem novas entradas; posicoes abertas seguem ate o alvo", InpEodHora, InpEodMinuto);
        }
      return false;
     }

   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong tk = PositionGetTicket(i);
      if(tk == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if(!LZEod_MagicOk(PositionGetInteger(POSITION_MAGIC), magicLo, magicHi)) continue;
      bool   buy = (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY);
      MqlTradeRequest rq; MqlTradeResult rs; ZeroMemory(rq); ZeroMemory(rs);
      rq.action       = TRADE_ACTION_DEAL;
      rq.position     = tk;
      rq.symbol       = _Symbol;
      rq.volume       = PositionGetDouble(POSITION_VOLUME);
      rq.type         = buy ? ORDER_TYPE_SELL : ORDER_TYPE_BUY;
      rq.price        = SymbolInfoDouble(_Symbol, buy ? SYMBOL_BID : SYMBOL_ASK);
      rq.deviation    = (ulong)MathMax(deviation, 10);
      rq.magic        = (ulong)PositionGetInteger(POSITION_MAGIC);
      rq.type_filling = LZEod_Filling();
      rq.comment      = "EOD_B3";
      bool ok = OrderSend(rq, rs);
      PrintFormat("LZ_EOD | fechamento %02d:%02d | ticket=%I64u vol=%.0f ok=%s retcode=%u %s",
                  InpEodHora, InpEodMinuto, tk, rq.volume, ok ? "S" : "N", rs.retcode, rs.comment);
      if(!ok || (rs.retcode != TRADE_RETCODE_DONE && rs.retcode != TRADE_RETCODE_PLACED && rs.retcode != TRADE_RETCODE_DONE_PARTIAL))
         restou = true;
     }

   if(!g_lzEodLogged && !restou)
     {
      g_lzEodLogged = true;
      PrintFormat("LZ_EOD | horario de fechamento %02d:%02d atingido; EA encerra operacao do dia", InpEodHora, InpEodMinuto);
     }
   return true;
  }

#endif
