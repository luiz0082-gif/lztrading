//+------------------------------------------------------------------+
//|                                                 SessionManager.mqh |
//|  Sessao do simbolo, bloqueio manual, deteccao de troca de        |
//|  contrato e ForceFlat. 02 §7.                                     |
//+------------------------------------------------------------------+
#ifndef B3OFIHFT_SESSIONMANAGER_MQH
#define B3OFIHFT_SESSIONMANAGER_MQH

#include "Config.mqh"

class CB3SessionManager
  {
private:
   string m_symbol;
   long   m_contract_size_at_init;
   double m_tick_size_at_init;
   int    m_digits_at_init;

public:
   void Init(const string symbol)
     {
      m_symbol = symbol;
      m_contract_size_at_init = (long)SymbolInfoDouble(symbol, SYMBOL_TRADE_CONTRACT_SIZE);
      m_tick_size_at_init = SymbolInfoDouble(symbol, SYMBOL_TRADE_TICK_SIZE);
      m_digits_at_init = (int)SymbolInfoInteger(symbol, SYMBOL_DIGITS);
     }

   // Usa a sessao real do simbolo via API MQL5 quando disponivel.
   bool IsSessionOpen(const datetime server_now) const
     {
      MqlDateTime d; TimeToStruct(server_now, d);
      datetime day_start = server_now - (d.hour*3600 + d.min*60 + d.sec);
      datetime from, to;
      int idx = 0;
      while(SymbolInfoSessionTrade(m_symbol, (ENUM_DAY_OF_WEEK)d.day_of_week, idx, from, to))
        {
         datetime seg_from = day_start + from;
         datetime seg_to   = day_start + to;
         if(server_now >= seg_from && server_now <= seg_to)
            return true;
         idx++;
        }
      return (idx==0) ? true : false; // sem sessao cadastrada: nao bloquear artificialmente, mas registrar
     }

   bool IsManualWindowBlocked(const datetime server_now, const string start_hhmm, const string end_hhmm) const
     {
      if(start_hhmm=="" || end_hhmm=="")
         return false;
      MqlDateTime d; TimeToStruct(server_now, d);
      int now_min = d.hour*60+d.min;
      int s_h=0,s_m=0,e_h=0,e_m=0;
      if(StringLen(start_hhmm)>=4)
        { s_h=(int)StringToInteger(StringSubstr(start_hhmm,0,2)); s_m=(int)StringToInteger(StringSubstr(start_hhmm,3,2)); }
      if(StringLen(end_hhmm)>=4)
        { e_h=(int)StringToInteger(StringSubstr(end_hhmm,0,2)); e_m=(int)StringToInteger(StringSubstr(end_hhmm,3,2)); }
      int start_min = s_h*60+s_m, end_min = e_h*60+e_m;
      if(start_min<=end_min)
         return now_min>=start_min && now_min<=end_min;
      return now_min>=start_min || now_min<=end_min; // janela cruzando a meia-noite
     }

   // Troca de contrato/simbolo: compara propriedades capturadas no init com as
   // atuais. Qualquer mudanca bloqueia novas entradas ate reconfirmacao manual.
   bool DetectContractChange() const
     {
      long cs = (long)SymbolInfoDouble(m_symbol, SYMBOL_TRADE_CONTRACT_SIZE);
      double ts = SymbolInfoDouble(m_symbol, SYMBOL_TRADE_TICK_SIZE);
      int dg = (int)SymbolInfoInteger(m_symbol, SYMBOL_DIGITS);
      return (cs != m_contract_size_at_init) || (MathAbs(ts-m_tick_size_at_init)>1e-12) || (dg != m_digits_at_init);
     }

   bool IsForceFlatTime(const datetime server_now, const bool enable, const string hhmm) const
     {
      if(!enable || hhmm=="")
         return false;
      MqlDateTime d; TimeToStruct(server_now, d);
      int now_min = d.hour*60+d.min;
      int h=0,m=0;
      if(StringLen(hhmm)>=4)
        { h=(int)StringToInteger(StringSubstr(hhmm,0,2)); m=(int)StringToInteger(StringSubstr(hhmm,3,2)); }
      return now_min >= (h*60+m);
     }
  };

#endif // B3OFIHFT_SESSIONMANAGER_MQH
