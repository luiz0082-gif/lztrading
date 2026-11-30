//+------------------------------------------------------------------+
//|                                                 SpreadEngine.mqh  |
//|  Spread/custo: percentil movel, razao spread/volatilidade e     |
//|  custo total estimado de ida e volta. 04 §5.7.                   |
//+------------------------------------------------------------------+
#ifndef FXATM_SPREADENGINE_MQH
#define FXATM_SPREADENGINE_MQH

#include "Config.mqh"

#define FXATM_SPREAD_RING_SIZE 512

class CFXSpreadEngine
  {
private:
   double m_ring[FXATM_SPREAD_RING_SIZE];
   int    m_count;
   int    m_head;

public:
   void Init() { m_count=0; m_head=0; }

   void Push(const double spread_pips)
     {
      m_ring[m_head]=spread_pips;
      m_head=(m_head+1)%FXATM_SPREAD_RING_SIZE;
      if(m_count<FXATM_SPREAD_RING_SIZE) m_count++;
     }

   // Percentil aproximado (ordenacao simples; janela pequena, custo irrelevante).
   double Percentile(const double pct) const
     {
      if(m_count==0) return 0.0;
      double tmp[FXATM_SPREAD_RING_SIZE];
      for(int i=0;i<m_count;i++) tmp[i]=m_ring[i];
      for(int a=0;a<m_count;a++)
         for(int b=a+1;b<m_count;b++)
            if(tmp[b]<tmp[a]) { double t=tmp[a]; tmp[a]=tmp[b]; tmp[b]=t; }
      int idx = (int)MathRound(pct*(m_count-1));
      idx = MathMax(0, MathMin(m_count-1, idx));
      return tmp[idx];
     }

   double SpreadVolRatio(const double spread_pips, const double volatility_pips) const
     {
      if(volatility_pips<=1e-9) return DBL_MAX;
      return spread_pips/volatility_pips;
     }

   // Custo total estimado de ida e volta: spread + comissao/lado (se houver,
   // em pips equivalentes) + swap informado separadamente pelo chamador.
   double RoundTripCostPips(const double spread_pips, const double commission_pips_per_side) const
     {
      return spread_pips + 2.0*commission_pips_per_side;
     }
  };

#endif // FXATM_SPREADENGINE_MQH
