//+------------------------------------------------------------------+
//|                                             FibonacciContext.mqh |
//|  Fibonacci auxiliar e opcional (04 §9). Nunca abre operacao      |
//|  sozinho. Desligado por padrao.                                  |
//+------------------------------------------------------------------+
#ifndef FXATM_FIBONACCICONTEXT_MQH
#define FXATM_FIBONACCICONTEXT_MQH

#include "Config.mqh"

struct SFXFibSwing
  {
   bool   frozen;
   bool   is_up;
   double start_price;
   double end_price;
   long   start_msc;
   long   end_msc;
  };

class CFXFibonacciContext
  {
private:
   SFXFibSwing m_swing;
   bool        m_have_swing;
   double      m_pip_size;

public:
   void Init(const double pip_size)
     {
      m_pip_size = pip_size;
      m_have_swing = false;
      ZeroMemory(m_swing);
     }

   void Update(const long time_msc, const double price, const double return_pips_window,
               const double directional_efficiency, const double min_swing_pips, const double min_efficiency)
     {
      bool strong_impulse = MathAbs(return_pips_window) >= min_swing_pips && directional_efficiency >= min_efficiency;

      if(!m_have_swing)
        {
         if(strong_impulse)
           {
            m_swing.frozen = true;
            m_swing.is_up = (return_pips_window>0);
            m_swing.start_price = price - return_pips_window*m_pip_size;
            m_swing.end_price = price;
            m_swing.start_msc = time_msc;
            m_swing.end_msc = time_msc;
            m_have_swing = true;
           }
         return;
        }

      bool invalidated = (m_swing.is_up && price < m_swing.start_price) ||
                          (!m_swing.is_up && price > m_swing.start_price);
      if(invalidated)
        {
         m_have_swing = false;
         return;
        }

      bool extension = strong_impulse && ((m_swing.is_up && return_pips_window>0) ||
                                            (!m_swing.is_up && return_pips_window<0));
      if(extension)
        {
         m_swing.end_price = price;
         m_swing.end_msc = time_msc;
        }
     }

   bool HasSwing() const { return m_have_swing; }
   SFXFibSwing GetSwing() const { return m_swing; }

   double RetracementLevel(const double pct) const
     {
      if(!m_have_swing) return 0.0;
      double range = m_swing.end_price - m_swing.start_price;
      return m_swing.end_price - range*pct;
     }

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
      return max_bonus*(1.0-best_dist/zone);
     }
  };

#endif // FXATM_FIBONACCICONTEXT_MQH
