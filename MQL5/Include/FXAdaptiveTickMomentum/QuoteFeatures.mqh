//+------------------------------------------------------------------+
//|                                                QuoteFeatures.mqh  |
//|  Mid/spread basicos, tamanho de pip e historico de mid para os   |
//|  demais motores. 04 §3, §5.1. Mecanico.                          |
//+------------------------------------------------------------------+
#ifndef FXATM_QUOTEFEATURES_MQH
#define FXATM_QUOTEFEATURES_MQH

#include "Config.mqh"

#define FXATM_MID_RING_SIZE 2048

struct SFXMidSample { long time_msc; double mid; double bid; double ask; };

double FX_PipSize(const string symbol)
  {
   double point = SymbolInfoDouble(symbol, SYMBOL_POINT);
   int digits = (int)SymbolInfoInteger(symbol, SYMBOL_DIGITS);
   if(digits==3 || digits==5)
      return point*10.0;
   return point;
  }

class CFXMidRing
  {
private:
   SFXMidSample m_ring[FXATM_MID_RING_SIZE];
   int          m_count;
   int          m_head;

public:
   void Init() { m_count=0; m_head=0; }

   void Push(const long time_msc, const double bid, const double ask)
     {
      SFXMidSample s; s.time_msc=time_msc; s.bid=bid; s.ask=ask; s.mid=(bid+ask)/2.0;
      m_ring[m_head]=s;
      m_head=(m_head+1)%FXATM_MID_RING_SIZE;
      if(m_count<FXATM_MID_RING_SIZE) m_count++;
     }

   int Count() const { return m_count; }

   bool GetByAge(const int idx_from_newest, SFXMidSample &out) const
     {
      if(idx_from_newest<0 || idx_from_newest>=m_count)
         return false;
      int pos = m_head-1-idx_from_newest;
      while(pos<0) pos+=FXATM_MID_RING_SIZE;
      out = m_ring[pos];
      return true;
     }

   bool GetRangeOverWindow(const int window_ms, double &hi, double &lo) const
     {
      if(m_count<2) return false;
      SFXMidSample newest;
      if(!GetByAge(0,newest)) return false;
      hi=newest.mid; lo=newest.mid;
      for(int i=1;i<m_count;i++)
        {
         SFXMidSample s;
         if(!GetByAge(i,s)) break;
         if(newest.time_msc-s.time_msc>window_ms) break;
         if(s.mid>hi) hi=s.mid;
         if(s.mid<lo) lo=s.mid;
        }
      return true;
     }
  };

class CFXQuoteFeatures
  {
private:
   double m_pip_size;

public:
   void Init(const string symbol) { m_pip_size = FX_PipSize(symbol); }
   double PipSize() const { return m_pip_size; }

   double SpreadPips(const double bid, const double ask) const
     {
      if(m_pip_size<=0) return DBL_MAX;
      return (ask-bid)/m_pip_size;
     }
  };

#endif // FXATM_QUOTEFEATURES_MQH
