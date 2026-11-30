//+------------------------------------------------------------------+
//|                                                 SessionManager.mqh |
//|  Sessao real do broker por simbolo, fechamento pre-fim de       |
//|  semana e deteccao de simbolo alterado. 05 §7.                   |
//+------------------------------------------------------------------+
#ifndef FXATM_SESSIONMANAGER_MQH
#define FXATM_SESSIONMANAGER_MQH

#include "Config.mqh"

class CFXSessionManager
  {
private:
   string m_symbol;
   int    m_digits_at_init;
   double m_point_at_init;

public:
   void Init(const string symbol)
     {
      m_symbol = symbol;
      m_digits_at_init = (int)SymbolInfoInteger(symbol, SYMBOL_DIGITS);
      m_point_at_init = SymbolInfoDouble(symbol, SYMBOL_POINT);
     }

   bool IsSessionOpen(const datetime server_now) const
     {
      MqlDateTime d; TimeToStruct(server_now, d);
      datetime day_start = server_now - (d.hour*3600 + d.min*60 + d.sec);
      datetime from, to;
      int idx = 0;
      while(SymbolInfoSessionTrade(m_symbol, (ENUM_DAY_OF_WEEK)d.day_of_week, idx, from, to))
        {
         datetime seg_from = day_start+from, seg_to = day_start+to;
         if(server_now>=seg_from && server_now<=seg_to)
            return true;
         idx++;
        }
      return (idx==0) ? true : false;
     }

   // Fechamento antes do fim de semana: baseado na sessao real do simbolo.
   // Bloqueia novas entradas e sinaliza fechamento a partir do horario dado,
   // sempre no horario do servidor (sem assumir fuso fixo / DST).
   bool IsWeekendCloseTime(const datetime server_now, const bool enable, const string hhmm_friday) const
     {
      if(!enable) return false;
      MqlDateTime d; TimeToStruct(server_now, d);
      if(d.day_of_week != FRIDAY)
         return false;
      int now_min = d.hour*60+d.min;
      int h=0,m=0;
      if(StringLen(hhmm_friday)>=4)
        { h=(int)StringToInteger(StringSubstr(hhmm_friday,0,2)); m=(int)StringToInteger(StringSubstr(hhmm_friday,3,2)); }
      return now_min >= (h*60+m);
     }

   bool IsWeekendClosed(const datetime server_now) const
     {
      MqlDateTime d; TimeToStruct(server_now, d);
      return (d.day_of_week==SATURDAY || d.day_of_week==SUNDAY);
     }

   bool DetectSymbolChange() const
     {
      int dg = (int)SymbolInfoInteger(m_symbol, SYMBOL_DIGITS);
      double pt = SymbolInfoDouble(m_symbol, SYMBOL_POINT);
      return (dg != m_digits_at_init) || (MathAbs(pt-m_point_at_init) > 1e-12);
     }
  };

#endif // FXATM_SESSIONMANAGER_MQH
