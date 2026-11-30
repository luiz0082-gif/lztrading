//+------------------------------------------------------------------+
//|                                               OFICalculator.mqh  |
//|  Order Flow Imbalance canonico (Cont, Kukanov & Stoikov, 2014)   |
//|  01_B3_ORDER_FLOW_INTELLIGENCE.md §5.2                           |
//+------------------------------------------------------------------+
#ifndef B3OFIHFT_OFICALCULATOR_MQH
#define B3OFIHFT_OFICALCULATOR_MQH

#include "Config.mqh"
#include "Normalization.mqh"

class CB3OFICalculator
  {
private:
   CB3RollingZScore m_norm;
   double           m_tick_size;

public:
   void Init(const double tick_size)
     {
      m_tick_size = tick_size;
      m_norm.Init(3.0);
     }

   // Decomposicao por lados da equacao de eventos de melhor bid/ask.
   // Compara snapshots consecutivos (n-1 -> n). Preco comparado com
   // tolerancia de meio tick para evitar igualdade de double sem tolerancia.
   double RawEventOFI(const SB3BookSnapshot &prev, const SB3BookSnapshot &cur, bool &ok) const
     {
      ok = false;
      if(!prev.valid || !cur.valid || prev.bid_count<1 || prev.ask_count<1 || cur.bid_count<1 || cur.ask_count<1)
         return 0.0;

      double tol = m_tick_size*0.5;
      double p_bid_prev = prev.bid_price[0], p_bid_cur = cur.bid_price[0];
      double q_bid_prev = prev.bid_qty[0],   q_bid_cur = cur.bid_qty[0];
      double p_ask_prev = prev.ask_price[0], p_ask_cur = cur.ask_price[0];
      double q_ask_prev = prev.ask_qty[0],   q_ask_cur = cur.ask_qty[0];

      // Se o melhor preco saltou mais de um tick, a janela pode estar incompleta:
      // nao inventamos eventos intermediarios, apenas calculamos com os snapshots
      // disponiveis e deixamos o chamador marcar a janela via quality_flags.
      double e_bid;
      if(p_bid_cur > p_bid_prev + tol)
         e_bid = +q_bid_cur;                       // melhoria do bid
      else if(p_bid_cur < p_bid_prev - tol)
         e_bid = -q_bid_prev;                      // recuo do bid
      else
         e_bid = q_bid_cur - q_bid_prev;           // mesmo preco: adicao/cancelamento

      double e_ask;
      if(p_ask_cur < p_ask_prev - tol)
         e_ask = -q_ask_cur;                       // ask melhora (baixa)
      else if(p_ask_cur > p_ask_prev + tol)
         e_ask = +q_ask_prev;                      // ask recua (sobe)
      else
         e_ask = q_ask_prev - q_ask_cur;           // mesmo preco: adicao/cancelamento

      ok = true;
      return e_bid + e_ask;
     }

   // Calcula o OFI do evento (snapshot a snapshot) e retorna o Z-score sobre
   // uma janela movel de amostras (CB3RollingZScore, ver Normalization.mqh).
   double UpdateAndGetOFI_Z(const SB3BookSnapshot &prev, const SB3BookSnapshot &cur,
                             double &raw_out, bool &ok)
     {
      ok = false;
      raw_out = 0.0;
      bool have;
      double raw = RawEventOFI(prev, cur, have);
      if(!have)
         return 0.0;
      raw_out = raw;
      // Normaliza pela profundidade media do melhor nivel para nao misturar escala.
      double avg_depth = MathMax(1e-9, (prev.bid_qty[0]+prev.ask_qty[0]+cur.bid_qty[0]+cur.ask_qty[0])/4.0);
      double scaled = raw/avg_depth;
      m_norm.Push(scaled);
      double z = m_norm.ZScore(scaled, ok);
      return z;
     }
  };

#endif // B3OFIHFT_OFICALCULATOR_MQH
