//+------------------------------------------------------------------+
//|                                               Normalization.mqh   |
//|  Normalizador movel (media/desvio winsorizado) para features de  |
//|  fluxo (OFI_Z, AggressorDelta_Z, etc). Puramente mecanico.       |
//+------------------------------------------------------------------+
#ifndef B3OFIHFT_NORMALIZATION_MQH
#define B3OFIHFT_NORMALIZATION_MQH

#define B3_NORM_RING_SIZE 256

class CB3RollingZScore
  {
private:
   double m_ring[B3_NORM_RING_SIZE];
   int    m_count;
   int    m_head;
   double m_winsor_k;

public:
   void Init(const double winsor_k=3.0)
     {
      m_count = 0; m_head = 0; m_winsor_k = winsor_k;
      ArrayInitialize(m_ring, 0.0);
     }

   void Push(const double value)
     {
      m_ring[m_head] = value;
      m_head = (m_head+1) % B3_NORM_RING_SIZE;
      if(m_count < B3_NORM_RING_SIZE) m_count++;
     }

   int Count() const { return m_count; }

   // Z-score robusto: media e desvio padrao da janela, com winsorizacao
   // simples do valor atual antes de normalizar (reduz efeito de outlier isolado).
   double ZScore(const double value, bool &ok) const
     {
      ok = false;
      if(m_count < 8)
         return 0.0;
      double mean = 0.0;
      for(int i=0;i<m_count;i++) mean += m_ring[i];
      mean /= m_count;
      double var = 0.0;
      for(int i=0;i<m_count;i++) { double d=m_ring[i]-mean; var += d*d; }
      var /= MathMax(1, m_count-1);
      double sd = MathSqrt(var);
      if(sd < 1e-9)
        {
         ok = true;
         return 0.0;
        }
      double capped = value;
      double hi = mean + m_winsor_k*sd, lo = mean - m_winsor_k*sd;
      if(capped>hi) capped=hi;
      if(capped<lo) capped=lo;
      ok = true;
      return (capped-mean)/sd;
     }
  };

#endif // B3OFIHFT_NORMALIZATION_MQH
