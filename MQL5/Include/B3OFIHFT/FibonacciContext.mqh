//+------------------------------------------------------------------+
//|                                             FibonacciContext.mqh |
//|  Fibonacci auxiliar e opcional (01 §10). Nunca abre operacao      |
//|  sozinho; apenas contexto de score/alvo. Desligado por padrao.   |
//+------------------------------------------------------------------+
#ifndef B3OFIHFT_FIBONACCICONTEXT_MQH
#define B3OFIHFT_FIBONACCICONTEXT_MQH

#include "Config.mqh"

struct SB3FibSwing
  {
   bool   frozen;
   bool   is_up;
   double start_price;
   double end_price;
   long   start_msc;
   long   end_msc;
  };

class CB3FibonacciContext
  {
private:
   SB3FibSwing m_swing;
   bool        m_have_swing;
   double      m_tick_size;

public:
   void Init(const double tick_size)
     {
      m_tick_size = tick_size;
      m_have_swing = false;
      ZeroMemory(m_swing);
     }

   // Chamado a cada atualizacao de preco. Detecta impulso por deslocamento
   // minimo em ticks + eficiencia direcional; congela o swing ate invalidacao
   // explicita (preco rompe o inicio do swing na direcao contraria) ou novo
   // impulso maior.
   void Update(const long time_msc, const double price, const double return_ticks_window,
               const double directional_efficiency, const double min_swing_ticks,
               const double min_efficiency)
     {
      bool strong_impulse = MathAbs(return_ticks_window) >= min_swing_ticks &&
                             directional_efficiency >= min_efficiency;

      if(!m_have_swing)
        {
         if(strong_impulse)
           {
            m_swing.frozen = true;
            m_swing.is_up = (return_ticks_window>0);
            m_swing.start_price = price - return_ticks_window*m_tick_size;
            m_swing.end_price = price;
            m_swing.start_msc = time_msc;
            m_swing.end_msc = time_msc;
            m_have_swing = true;
           }
         return;
        }

      // Invalidacao: preco ultrapassa o inicio do swing contra a direcao.
      bool invalidated = (m_swing.is_up && price < m_swing.start_price) ||
                          (!m_swing.is_up && price > m_swing.start_price);
      // Novo impulso maior na mesma direcao estende o swing; na direcao
      // oposta com forca suficiente substitui o swing (novo swing).
      if(invalidated)
        {
         m_have_swing = false;
         return;
        }

      bool same_dir_extension = strong_impulse && ((m_swing.is_up && return_ticks_window>0) ||
                                                     (!m_swing.is_up && return_ticks_window<0));
      if(same_dir_extension && MathAbs(price-m_swing.end_price) > 0)
        {
         m_swing.end_price = price;
         m_swing.end_msc = time_msc;
        }
     }

   bool HasSwing() const { return m_have_swing; }
   SB3FibSwing GetSwing() const { return m_swing; }

   // Niveis classicos de retracao/extensao sobre o swing congelado.
   double RetracementLevel(const double pct) const
     {
      if(!m_have_swing) return 0.0;
      double range = m_swing.end_price - m_swing.start_price;
      return m_swing.end_price - range*pct;
     }

   double ExtensionLevel(const double pct) const
     {
      if(!m_have_swing) return 0.0;
      double range = m_swing.end_price - m_swing.start_price;
      return m_swing.end_price + range*(pct-1.0);
     }

   // Retorna um ajuste limitado de score (nunca decide a entrada sozinho) se
   // o preco atual estiver dentro de uma zona de pullback classica.
   double PullbackScoreBonus(const double current_price, const double max_bonus) const
     {
      if(!m_have_swing) return 0.0;
      double levels[5] = {0.236, 0.382, 0.5, 0.618, 0.786};
      double best_dist = DBL_MAX;
      for(int i=0;i<5;i++)
        {
         double lvl = RetracementLevel(levels[i]);
         double d = MathAbs(current_price-lvl);
         if(d<best_dist) best_dist=d;
        }
      double zone = MathAbs(m_swing.end_price-m_swing.start_price)*0.05;
      if(zone<=0) return 0.0;
      if(best_dist>zone) return 0.0;
      return max_bonus * (1.0 - best_dist/zone);
     }
  };

#endif // B3OFIHFT_FIBONACCICONTEXT_MQH
