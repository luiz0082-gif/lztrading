//+------------------------------------------------------------------+
//|                                             EA_TrendFriend.mq5   |
//|                    Trend-Following · Price Action · MT5 Hedging  |
//+------------------------------------------------------------------+
#property copyright   "TrendFriend EA"
#property version     "2.10"
#property description "EA trend-following puro em price action + Adaptive Money Trail + Filtro HTF"
#property strict

#include <Trade\Trade.mqh>
#include <Trade\PositionInfo.mqh>
#include <Trade\SymbolInfo.mqh>
#include <Canvas\Canvas.mqh>

//==================================================================
// IDENTIFICAÇÃO / MAGIC
//==================================================================
input group "═══════ Identificação ═══════"
input string InpEAComment          = "TrendFriend";
input string InpMagicSeed          = "TF_v2";
input bool   InpUseManualMagic     = false;
input long   InpManualMagic        = 0;

//==================================================================
// TIMEFRAME / PERFIL
//==================================================================
input group "═══════ Timeframe / Perfil ═══════"
input bool   InpAutoAdaptTF        = true;
input int    InpSwingLeft          = 5;
input int    InpSwingRight         = 5;
input bool   InpVerboseLog         = false;

//==================================================================
// CONTEXTO
//==================================================================
input group "═══════ Contexto ═══════"
input int    InpMinTrendScore      = 70;     // Score mínimo (era 60 → agora 70)
input bool   InpRequireBOS         = true;   // BOS obrigatório alinhado com a direção
input bool   InpTradeRange         = false;
input bool   InpFreezeOnCHoCH      = true;

//==================================================================
// SETUPS
//==================================================================
input group "═══════ Setups ═══════"
input bool   InpUsePullback        = true;
input bool   InpUseBOSRetest       = true;
input bool   InpUseSweepReversal   = true;

//==================================================================
// RISCO ($)
//==================================================================
input group "═══════ Risco ($) ═══════"
input double InpLotSize            = 0.01;
input double InpRiskPerTradeUSD    = 5.0;
input bool   InpUseStopLoss        = true;
input double InpStopLossUSD        = 0.0;
input int    InpStopLossPoints     = 0;
input int    InpSlippage           = 15;
input double InpMaxDailyLossUSD    = 20.0;
input int    InpMaxTradesPerDay    = 4;
input int    InpMaxSimulPositions  = 1;
input int    InpCooldownBars       = 3;

//==================================================================
// PROFIT ($) — inclui Adaptive Trail
//==================================================================
input group "═══════ Profit ($) ═══════"
input bool   InpUseTakeProfit      = true;
input double InpTakeProfitUSD      = 10.0;
input int    InpTakeProfitPoints   = 0;
input double InpDailyProfitTarget  = 50.0;
input bool   InpUseTrail           = true;
input double InpTrailActivateUSD   = 5.0;
input bool   InpRemoveTPOnActivation = true;
input bool   InpStructuralTrailEnable = true;

//==================================================================
// FILTROS
//==================================================================
input group "═══════ Filtros ═══════"
input double InpMinRR             = 1.5;
input int    InpMaxSpreadPoints   = 0;
input int    InpMinStopPoints     = 0;
input int    InpMaxStopPoints     = 0;
input bool   InpUseSession        = false;
input string InpSessionStart      = "04:00";
input string InpSessionEnd        = "17:00";

//==================================================================
// FILTRO HTF (NOVO)
//==================================================================
input group "═══════ Filtro HTF ═══════"
input bool             InpUseHTFFilter    = true;         // Veta sinais contra HTF
input ENUM_TIMEFRAMES  InpHTF             = PERIOD_H1;    // Timeframe superior
input int              InpHTFLookback     = 100;          // Barras do HTF a analisar
input int              InpHTFSwingRadius  = 3;            // Raio dos swings do HTF

//==================================================================
// VISUAL
//==================================================================
input group "═══════ Visual ═══════"
input bool   InpShowCanvas        = true;
input bool   InpShowSwings        = true;
input bool   InpShowLiquidity     = true;
input bool   InpShowTrendLine     = true;
input bool   InpShowProjection    = true;
input int    InpCanvasX           = 20;
input int    InpCanvasY           = 30;
input int    InpCanvasW           = 340;
input int    InpCanvasH           = 300;
input int    InpFontSize          = 9;

input color  ClrBg                = C'10,14,26';
input color  ClrPrimary           = C'0,229,255';
input color  ClrBull              = C'0,255,136';
input color  ClrBear              = C'255,59,92';
input color  ClrNeutral           = C'138,147,166';
input color  ClrAccent            = C'177,78,255';

//==================================================================
// CONSTANTES INTERNAS DO TRAIL
//==================================================================
#define PT_TRAIL_INITIAL_RATIO       0.60
#define PT_TRAIL_EXPONENT            0.82
#define PT_STRUCTURAL_BUFFER_FACTOR  0.10
#define PT_MIN_STOP_MOVE_TICKS       1

//==================================================================
// ENUMS / STRUCTS
//==================================================================
struct TFProfile
{
   int swingLeft;
   int swingRight;
   int minStopPoints;
   int maxStopPoints;
};

enum ENUM_REGIME { REG_RANGE = 0, REG_BULL = 1, REG_BEAR = 2 };

enum ENUM_SETUP
{
   SETUP_NONE = 0,
   SETUP_PULLBACK,
   SETUP_BOS_RETEST,
   SETUP_SWEEP_REV
};

struct SSwing
{
   datetime time;
   double   price;
   int      bar;
   bool     isHigh;
   int      label;
};

struct SContext
{
   ENUM_REGIME regime;
   int         trendScore;
   int         dir;
   double      lastSwingHigh;
   double      lastSwingLow;
   datetime    lastBOS_Time;
   int         lastBOS_Dir;
   datetime    lastCHoCH_Time;
   bool        frozen;
   int         hh, hl, lh, ll;
   double      avgRange;
};

struct SSignal
{
   bool        valid;
   ENUM_SETUP  type;
   int         dir;
   double      entry;
   double      sl;
   double      tp;
   double      rr;
   int         slPoints;
   string      reason;
   datetime    time;
};

CTrade         Trade;
CPositionInfo  PosInfo;
CSymbolInfo    SymInfo;

long    g_magic        = 0;
int     g_swingLeft    = 5;
int     g_swingRight   = 5;
int     g_minStopPts   = 0;
int     g_maxStopPts   = 0;

//==================================================================
// MAGIC
//==================================================================
long ComputeMagic(const string seed, const string symbol, const ENUM_TIMEFRAMES tf)
{
   string s = seed + "|" + symbol + "|" + EnumToString(tf);
   uchar bytes[];
   int len = StringToCharArray(s, bytes, 0, StringLen(s), CP_UTF8);

   ulong h = 1469598103934665603;
   for(int i = 0; i < len - 1; i++)
   {
      h ^= (ulong)bytes[i];
      h *= 1099511628211;
   }
   return (long)((h % 900000) + 100000);
}

//==================================================================
// PERFIL POR TIMEFRAME
//==================================================================
TFProfile GetProfile(const ENUM_TIMEFRAMES tf)
{
   TFProfile p;
   if(tf == PERIOD_M1)      { p.swingLeft=3; p.swingRight=3; p.minStopPoints=80;  p.maxStopPoints=500;  }
   else if(tf == PERIOD_M5) { p.swingLeft=5; p.swingRight=5; p.minStopPoints=150; p.maxStopPoints=1000; }
   else if(tf == PERIOD_M15){ p.swingLeft=8; p.swingRight=8; p.minStopPoints=300; p.maxStopPoints=2000; }
   else                     { p.swingLeft=5; p.swingRight=5; p.minStopPoints=150; p.maxStopPoints=1000; }
   return p;
}

//==================================================================
// HELPERS DE STRING
//==================================================================
string RegimeStr(const ENUM_REGIME r)
{
   switch(r)
   {
      case REG_BULL: return "BULL";
      case REG_BEAR: return "BEAR";
      default:       return "RANGE";
   }
}

string TFToStr(const ENUM_TIMEFRAMES tf)
{
   switch(tf)
   {
      case PERIOD_M1:  return "M1";
      case PERIOD_M5:  return "M5";
      case PERIOD_M15: return "M15";
      case PERIOD_M30: return "M30";
      case PERIOD_H1:  return "H1";
      case PERIOD_H4:  return "H4";
      case PERIOD_D1:  return "D1";
      default:         return "??";
   }
}

color ChooseTrendColor(const int trendScore, const int regime)
{
   if(trendScore >= 85)                     return ClrPrimary;
   if(trendScore >= 70 && regime == 1)      return ClrBull;
   if(trendScore >= 70 && regime == 2)      return ClrBear;
   return ClrNeutral;
}

//==================================================================
// FILTRO HTF — determina bias do timeframe superior
// Retorna: +1 BULL | -1 BEAR | 0 neutro
//==================================================================
int GetHTFBias(const ENUM_TIMEFRAMES tf, const int lookback, const int radius)
{
   int lb = MathMax(lookback, radius * 2 + 5);
   double h[], l[];
   if(CopyHigh(_Symbol, tf, 1, lb, h) <= 0) return 0;
   if(CopyLow (_Symbol, tf, 1, lb, l) <= 0) return 0;
   ArraySetAsSeries(h, true);
   ArraySetAsSeries(l, true);

   double lastHigh = 0, prevHigh = 0;
   double lastLow  = 0, prevLow  = 0;

   // Itera do mais antigo para o mais recente
   for(int i = lb - radius - 1; i >= radius; i--)
   {
      bool isH = true, isL = true;
      for(int k = 1; k <= radius; k++)
      {
         if(h[i] <= h[i-k] || h[i] <= h[i+k]) isH = false;
         if(l[i] >= l[i-k] || l[i] >= l[i+k]) isL = false;
      }
      if(isH)
      {
         prevHigh = lastHigh;
         lastHigh = h[i];
      }
      if(isL)
      {
         prevLow = lastLow;
         lastLow = l[i];
      }
   }

   if(lastHigh <= 0 || prevHigh <= 0 || lastLow <= 0 || prevLow <= 0)
      return 0;

   bool bull = (lastHigh > prevHigh) && (lastLow > prevLow);
   bool bear = (lastHigh < prevHigh) && (lastLow < prevLow);

   if(bull) return +1;
   if(bear) return -1;
   return 0;
}

//==================================================================
// BLOCK 2 — CONTEXTO
//==================================================================
#define CTX_MAX_BARS 400

class CEngineContext
{
private:
   int      m_left, m_right;
   SSwing   m_swings[];
   SContext m_ctx;
   datetime m_lastBarTime;
   double   m_point;

   datetime LastBarTime()
   {
      datetime t[]; if(CopyTime(_Symbol, Period(), 0, 1, t) <= 0) return 0;
      return t[0];
   }

   bool IsSwingHigh(const double &h[], const int i)
   {
      double v = h[i];
      for(int k=1; k<=m_left;  k++) if(h[i-k] >= v) return false;
      for(int k=1; k<=m_right; k++) if(h[i+k] >= v) return false;
      return true;
   }
   bool IsSwingLow(const double &l[], const int i)
   {
      double v = l[i];
      for(int k=1; k<=m_left;  k++) if(l[i-k] <= v) return false;
      for(int k=1; k<=m_right; k++) if(l[i+k] <= v) return false;
      return true;
   }

   void BuildSwings()
   {
      ArrayResize(m_swings, 0);
      const int N = CTX_MAX_BARS;
      double h[], l[]; datetime t[];
      if(CopyHigh(_Symbol, Period(), 0, N, h) <= 0) return;
      if(CopyLow (_Symbol, Period(), 0, N, l) <= 0) return;
      if(CopyTime(_Symbol, Period(), 0, N, t) <= 0) return;
      ArraySetAsSeries(h,true); ArraySetAsSeries(l,true); ArraySetAsSeries(t,true);

      for(int i = N-1-m_right; i >= m_left; i--)
      {
         if(IsSwingHigh(h,i))
         {
            SSwing s; s.time=t[i]; s.price=h[i]; s.bar=i; s.isHigh=true; s.label=0;
            int n=ArraySize(m_swings); ArrayResize(m_swings,n+1); m_swings[n]=s;
         }
         if(IsSwingLow(l,i))
         {
            SSwing s; s.time=t[i]; s.price=l[i]; s.bar=i; s.isHigh=false; s.label=0;
            int n=ArraySize(m_swings); ArrayResize(m_swings,n+1); m_swings[n]=s;
         }
      }
      ClassifySwings();
   }

   void ClassifySwings()
   {
      double lastHigh=0, lastLow=0;
      for(int i=0; i<ArraySize(m_swings); i++)
      {
         if(m_swings[i].isHigh)
         {
            if(lastHigh > 0)
               m_swings[i].label = (m_swings[i].price > lastHigh) ? 1 : -1;
            lastHigh = m_swings[i].price;
         }
         else
         {
            if(lastLow > 0)
               m_swings[i].label = (m_swings[i].price > lastLow) ? 2 : -2;
            lastLow = m_swings[i].price;
         }
      }
   }

   void UpdateCounters()
   {
      m_ctx.hh=0; m_ctx.hl=0; m_ctx.lh=0; m_ctx.ll=0;
      int hc=0, lc=0;
      for(int i=ArraySize(m_swings)-1; i>=0; i--)
      {
         if(m_swings[i].isHigh && hc<4)
         {
            if(m_swings[i].label ==  1) m_ctx.hh++;
            if(m_swings[i].label == -1) m_ctx.lh++;
            hc++;
         }
         else if(!m_swings[i].isHigh && lc<4)
         {
            if(m_swings[i].label ==  2) m_ctx.hl++;
            if(m_swings[i].label == -2) m_ctx.ll++;
            lc++;
         }
         if(hc>=4 && lc>=4) break;
      }
   }

   void DetectRegime()
   {
      if(m_ctx.hh >= 2 && m_ctx.hl >= 2)      m_ctx.regime = REG_BULL;
      else if(m_ctx.lh >= 2 && m_ctx.ll >= 2) m_ctx.regime = REG_BEAR;
      else                                     m_ctx.regime = REG_RANGE;
   }

   void ComputeAvgRange()
   {
      double h[], l[];
      if(CopyHigh(_Symbol, Period(), 1, 14, h) <= 0) return;
      if(CopyLow (_Symbol, Period(), 1, 14, l) <= 0) return;
      double sum = 0;
      for(int i=0; i<14; i++) sum += (h[i]-l[i]);
      m_ctx.avgRange = sum / 14.0;
   }

   void DetectBOS_CHoCH()
   {
      double lh = 0, ll = 0;
      for(int i=ArraySize(m_swings)-1; i>=0; i--)
      {
         if(m_swings[i].isHigh  && lh == 0) lh = m_swings[i].price;
         if(!m_swings[i].isHigh && ll == 0) ll = m_swings[i].price;
         if(lh != 0 && ll != 0) break;
      }
      m_ctx.lastSwingHigh = lh;
      m_ctx.lastSwingLow  = ll;

      double close1 = iClose(_Symbol, Period(), 1);
      if(close1 <= 0) return;

      if(lh > 0 && close1 > lh && m_ctx.lastBOS_Dir != +1)
      {
         m_ctx.lastBOS_Time = iTime(_Symbol, Period(), 1);
         m_ctx.lastBOS_Dir  = +1;
         m_ctx.frozen       = false;
      }
      if(ll > 0 && close1 < ll && m_ctx.lastBOS_Dir != -1)
      {
         m_ctx.lastBOS_Time = iTime(_Symbol, Period(), 1);
         m_ctx.lastBOS_Dir  = -1;
         m_ctx.frozen       = false;
      }

      if(m_ctx.regime == REG_BULL && ll > 0 && close1 < ll)
      {
         m_ctx.lastCHoCH_Time = iTime(_Symbol, Period(), 1);
         m_ctx.frozen = true;
      }
      if(m_ctx.regime == REG_BEAR && lh > 0 && close1 > lh)
      {
         m_ctx.lastCHoCH_Time = iTime(_Symbol, Period(), 1);
         m_ctx.frozen = true;
      }
   }

   int ComputeTrendScore()
   {
      if(m_ctx.regime == REG_RANGE) return 0;
      int dir = (m_ctx.regime == REG_BULL) ? +1 : -1;
      int score = 0;

      int structCnt = (dir == +1) ? (m_ctx.hh + m_ctx.hl) : (m_ctx.lh + m_ctx.ll);
      score += MathMin(40, structCnt * 10);

      if(m_ctx.lastBOS_Dir == dir && m_ctx.lastBOS_Time > 0)
      {
         int barsSinceBOS = iBarShift(_Symbol, Period(), m_ctx.lastBOS_Time, false);
         if(barsSinceBOS <= 5)       score += 20;
         else if(barsSinceBOS <= 15) score += 12;
         else if(barsSinceBOS <= 30) score += 6;
      }

      double o[], c[];
      if(CopyOpen (_Symbol, Period(), 1, 10, o) > 0 &&
         CopyClose(_Symbol, Period(), 1, 10, c) > 0)
      {
         double body=0; int aligned=0;
         for(int i=0; i<10; i++)
         {
            double b = c[i]-o[i];
            body += MathAbs(b);
            if((dir==+1 && b>0) || (dir==-1 && b<0)) aligned++;
         }
         body /= 10.0;
         double ratio = (m_ctx.avgRange > 0) ? body / m_ctx.avgRange : 0;
         int bodyPts  = (int)MathMin(20, ratio * 40);
         int alignPts = aligned * 2;
         score += MathMin(20, (bodyPts + alignPts)/2);
      }

      bool hasOpposing = false;
      double lastPrice = iClose(_Symbol, Period(), 1);
      for(int i=0; i<ArraySize(m_swings); i++)
      {
         if(dir == +1 &&  m_swings[i].isHigh &&
            MathAbs(m_swings[i].price - lastPrice) < m_ctx.avgRange * 2.0) hasOpposing = true;
         if(dir == -1 && !m_swings[i].isHigh &&
            MathAbs(m_swings[i].price - lastPrice) < m_ctx.avgRange * 2.0) hasOpposing = true;
      }
      score += hasOpposing ? 10 : 20;

      return (int)MathMax(0, MathMin(100, score));
   }

public:
   bool Init(const int sLeft, const int sRight)
   {
      m_left  = sLeft;
      m_right = sRight;
      m_point = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
      ZeroMemory(m_ctx);
      m_ctx.regime = REG_RANGE;
      return true;
   }

   bool Refresh(const bool force=false)
   {
      datetime bt = LastBarTime();
      if(!force && bt == m_lastBarTime) return false;
      m_lastBarTime = bt;

      BuildSwings();
      UpdateCounters();
      DetectRegime();
      ComputeAvgRange();
      DetectBOS_CHoCH();
      m_ctx.dir        = (m_ctx.regime == REG_BULL) ? +1
                       : (m_ctx.regime == REG_BEAR) ? -1 : 0;
      m_ctx.trendScore = ComputeTrendScore();
      return true;
   }

   SContext Get() const           { return m_ctx; }
   int      SwingsTotal() const   { return ArraySize(m_swings); }
   SSwing   SwingAt(const int i) const { return m_swings[i]; }

   double LastHLPrice() const
   {
      for(int i=ArraySize(m_swings)-1; i>=0; i--)
      {
         if(!m_swings[i].isHigh && m_swings[i].label == 2)
            return m_swings[i].price;
      }
      return 0;
   }
   double LastLHPrice() const
   {
      for(int i=ArraySize(m_swings)-1; i>=0; i--)
      {
         if(m_swings[i].isHigh && m_swings[i].label == -1)
            return m_swings[i].price;
      }
      return 0;
   }
};

CEngineContext g_ctx;

//==================================================================
// BLOCK 4 — SETUPS
//==================================================================
class CEngineSetup
{
private:
   double m_point;

   double RecentSwingLowNear(double refPrice, double maxDist, int &outBar)
   {
      outBar = -1;
      for(int i = g_ctx.SwingsTotal()-1; i >= 0; i--)
      {
         SSwing s = g_ctx.SwingAt(i);
         if(s.isHigh) continue;
         if(s.price > refPrice + m_point) continue;
         if(refPrice - s.price > maxDist) continue;
         outBar = s.bar; return s.price;
      }
      return 0;
   }

   double RecentSwingHighNear(double refPrice, double maxDist, int &outBar)
   {
      outBar = -1;
      for(int i = g_ctx.SwingsTotal()-1; i >= 0; i--)
      {
         SSwing s = g_ctx.SwingAt(i);
         if(!s.isHigh) continue;
         if(s.price < refPrice - m_point) continue;
         if(s.price - refPrice > maxDist) continue;
         outBar = s.bar; return s.price;
      }
      return 0;
   }

   double NextSwingHighAbove(double refPrice)
   {
      for(int i = g_ctx.SwingsTotal()-1; i >= 0; i--)
      {
         SSwing s = g_ctx.SwingAt(i);
         if(!s.isHigh) continue;
         if(s.price > refPrice + 5*m_point) return s.price;
      }
      return 0;
   }

   double NextSwingLowBelow(double refPrice)
   {
      for(int i = g_ctx.SwingsTotal()-1; i >= 0; i--)
      {
         SSwing s = g_ctx.SwingAt(i);
         if(s.isHigh) continue;
         if(s.price < refPrice - 5*m_point) return s.price;
      }
      return 0;
   }

   double LastBOSBrokenHigh()
   {
      datetime bt = g_ctx.Get().lastBOS_Time;
      if(bt == 0) return 0;
      for(int i = g_ctx.SwingsTotal()-1; i >= 0; i--)
      {
         SSwing s = g_ctx.SwingAt(i);
         if(!s.isHigh) continue;
         if(s.time < bt) return s.price;
      }
      return 0;
   }

   double LastBOSBrokenLow()
   {
      datetime bt = g_ctx.Get().lastBOS_Time;
      if(bt == 0) return 0;
      for(int i = g_ctx.SwingsTotal()-1; i >= 0; i--)
      {
         SSwing s = g_ctx.SwingAt(i);
         if(s.isHigh) continue;
         if(s.time < bt) return s.price;
      }
      return 0;
   }

   bool IsBullRejection(const int shift)
   {
      double o = iOpen (_Symbol, Period(), shift);
      double c = iClose(_Symbol, Period(), shift);
      double h = iHigh (_Symbol, Period(), shift);
      double l = iLow  (_Symbol, Period(), shift);
      double range = h - l;
      if(range <= 0) return false;
      double lowerWick = MathMin(o, c) - l;
      double closePos  = (c - l) / range;
      return (lowerWick >= range * 0.35) && (closePos >= 0.55);
   }

   bool IsBearRejection(const int shift)
   {
      double o = iOpen (_Symbol, Period(), shift);
      double c = iClose(_Symbol, Period(), shift);
      double h = iHigh (_Symbol, Period(), shift);
      double l = iLow  (_Symbol, Period(), shift);
      double range = h - l;
      if(range <= 0) return false;
      double upperWick = h - MathMax(o, c);
      double closePos  = (c - l) / range;
      return (upperWick >= range * 0.35) && (closePos <= 0.45);
   }

   void Finalize(SSignal &sig)
   {
      if(sig.dir == 0) { sig.valid = false; return; }

      double distPts = MathAbs(sig.entry - sig.sl) / m_point;
      sig.slPoints = (int)distPts;

      if(distPts < g_minStopPts)
      {
         sig.valid = false;
         sig.reason = "stop_curto(" + IntegerToString((int)distPts) + ")";
         return;
      }
      if(distPts > g_maxStopPts)
      {
         sig.valid = false;
         sig.reason = "stop_longo_aguarda_sweep(" + IntegerToString((int)distPts) + ")";
         return;
      }

      double tpPts = MathAbs(sig.tp - sig.entry) / m_point;
      sig.rr = (distPts > 0) ? (tpPts / distPts) : 0;

      if(sig.rr < InpMinRR)
      {
         sig.valid = false;
         sig.reason = "rr_baixo(" + DoubleToString(sig.rr, 2) + ")";
         return;
      }

      sig.valid = true;
      sig.reason = "ok";
   }

   SSignal TryPullback(const SContext &c)
   {
      SSignal sig; ZeroMemory(sig);
      sig.type = SETUP_PULLBACK;
      sig.time = TimeCurrent();
      sig.dir  = c.dir;

      double close1 = iClose(_Symbol, Period(), 1);
      int    bRef   = -1;

      if(c.dir == +1)
      {
         if(!IsBullRejection(1)) { sig.reason = "sem_rejeicao"; return sig; }
         double sl = RecentSwingLowNear(close1, c.avgRange * 2.0, bRef);
         if(sl <= 0) { sig.reason = "sem_hl_proximo"; return sig; }
         sig.entry = close1;
         sig.sl    = sl - 5 * m_point;
         double tpEstrut = NextSwingHighAbove(sig.entry);
         sig.tp = (tpEstrut > sig.entry) ? tpEstrut
                                         : sig.entry + (sig.entry - sig.sl) * InpMinRR;
      }
      else if(c.dir == -1)
      {
         if(!IsBearRejection(1)) { sig.reason = "sem_rejeicao"; return sig; }
         double sl = RecentSwingHighNear(close1, c.avgRange * 2.0, bRef);
         if(sl <= 0) { sig.reason = "sem_lh_proximo"; return sig; }
         sig.entry = close1;
         sig.sl    = sl + 5 * m_point;
         double tpEstrut = NextSwingLowBelow(sig.entry);
         sig.tp = (tpEstrut > 0 && tpEstrut < sig.entry)
                  ? tpEstrut
                  : sig.entry - (sig.sl - sig.entry) * InpMinRR;
      }
      else { sig.reason = "sem_dir"; return sig; }

      Finalize(sig);
      return sig;
   }

   SSignal TryBOSRetest(const SContext &c)
   {
      SSignal sig; ZeroMemory(sig);
      sig.type = SETUP_BOS_RETEST;
      sig.time = TimeCurrent();
      sig.dir  = c.dir;

      if(c.lastBOS_Dir != c.dir) { sig.reason = "bos_ausente"; return sig; }

      double close1 = iClose(_Symbol, Period(), 1);

      if(c.dir == +1)
      {
         double broken = LastBOSBrokenHigh();
         if(broken <= 0) { sig.reason = "sem_sh_quebrado"; return sig; }
         if(MathAbs(close1 - broken) > c.avgRange * 1.2)
         { sig.reason = "longe_do_retest"; return sig; }
         if(!IsBullRejection(1)) { sig.reason = "sem_rejeicao"; return sig; }
         sig.entry = close1;
         sig.sl    = broken - MathMax(5*m_point, c.avgRange * 0.3);
         double tpEstrut = NextSwingHighAbove(sig.entry);
         sig.tp = (tpEstrut > sig.entry)
                  ? tpEstrut
                  : sig.entry + (sig.entry - sig.sl) * InpMinRR;
      }
      else if(c.dir == -1)
      {
         double broken = LastBOSBrokenLow();
         if(broken <= 0) { sig.reason = "sem_sl_quebrado"; return sig; }
         if(MathAbs(close1 - broken) > c.avgRange * 1.2)
         { sig.reason = "longe_do_retest"; return sig; }
         if(!IsBearRejection(1)) { sig.reason = "sem_rejeicao"; return sig; }
         sig.entry = close1;
         sig.sl    = broken + MathMax(5*m_point, c.avgRange * 0.3);
         double tpEstrut = NextSwingLowBelow(sig.entry);
         sig.tp = (tpEstrut > 0 && tpEstrut < sig.entry)
                  ? tpEstrut
                  : sig.entry - (sig.sl - sig.entry) * InpMinRR;
      }
      else { sig.reason = "sem_dir"; return sig; }

      Finalize(sig);
      return sig;
   }

   SSignal TrySweep(const SContext &c)
   {
      SSignal sig; ZeroMemory(sig);
      sig.type = SETUP_SWEEP_REV;
      sig.time = TimeCurrent();
      sig.dir  = c.dir;

      double h1 = iHigh (_Symbol, Period(), 1);
      double l1 = iLow  (_Symbol, Period(), 1);
      double c1 = iClose(_Symbol, Period(), 1);
      int    bRef = -1;

      if(c.dir == +1)
      {
         double swLow = RecentSwingLowNear(c1 + c.avgRange, c.avgRange * 1.5, bRef);
         if(swLow <= 0) { sig.reason = "sem_swing_low"; return sig; }
         if(l1 >= swLow) { sig.reason = "sem_varredura"; return sig; }
         if(c1 <= swLow) { sig.reason = "fechou_abaixo"; return sig; }
         if(!IsBullRejection(1)) { sig.reason = "sem_rejeicao"; return sig; }
         sig.entry = c1;
         sig.sl    = l1 - 5*m_point;
         double tpEstrut = NextSwingHighAbove(sig.entry);
         sig.tp = (tpEstrut > sig.entry)
                  ? tpEstrut
                  : sig.entry + (sig.entry - sig.sl) * InpMinRR;
      }
      else if(c.dir == -1)
      {
         double swHigh = RecentSwingHighNear(c1 - c.avgRange, c.avgRange * 1.5, bRef);
         if(swHigh <= 0) { sig.reason = "sem_swing_high"; return sig; }
         if(h1 <= swHigh) { sig.reason = "sem_varredura"; return sig; }
         if(c1 >= swHigh) { sig.reason = "fechou_acima"; return sig; }
         if(!IsBearRejection(1)) { sig.reason = "sem_rejeicao"; return sig; }
         sig.entry = c1;
         sig.sl    = h1 + 5*m_point;
         double tpEstrut = NextSwingLowBelow(sig.entry);
         sig.tp = (tpEstrut > 0 && tpEstrut < sig.entry)
                  ? tpEstrut
                  : sig.entry - (sig.sl - sig.entry) * InpMinRR;
      }
      else { sig.reason = "sem_dir"; return sig; }

      Finalize(sig);
      return sig;
   }

public:
   bool Init()
   {
      m_point = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
      return true;
   }

   SSignal Detect()
   {
      SSignal none; ZeroMemory(none); none.valid = false;

      SContext c = g_ctx.Get();
      if(c.regime == REG_RANGE)           { none.reason = "range"; return none; }
      if(c.frozen)                        { none.reason = "congelado"; return none; }
      if(c.trendScore < InpMinTrendScore) { none.reason = "score_baixo"; return none; }
      if(c.dir == 0)                      { none.reason = "sem_dir"; return none; }

      // === CORREÇÃO B: BOS obrigatório alinhado ===
      if(InpRequireBOS && c.lastBOS_Dir != c.dir)
      {
         none.reason = "bos_desalinhado";
         return none;
      }

      // === CORREÇÃO A: Filtro HTF ===
      if(InpUseHTFFilter)
      {
         int htfBias = GetHTFBias(InpHTF, InpHTFLookback, InpHTFSwingRadius);
         if(htfBias != 0 && htfBias != c.dir)
         {
            none.reason = "htf_conflito(" + TFToStr(InpHTF) + "=" +
                          (htfBias == +1 ? "BULL" : "BEAR") + ")";
            return none;
         }
      }

      if(InpUsePullback)
      {
         SSignal s = TryPullback(c);
         if(s.valid) return s;
      }
      if(InpUseBOSRetest)
      {
         SSignal s = TryBOSRetest(c);
         if(s.valid) return s;
      }
      if(InpUseSweepReversal)
      {
         SSignal s = TrySweep(c);
         if(s.valid) return s;
      }

      none.reason = "nenhum_setup";
      return none;
   }
};

CEngineSetup g_setup;

//==================================================================
// RISK
//==================================================================
double PriceToUSD(const double priceDist, const double volume)
{
   double tv = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE);
   double ts = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   if(ts <= 0 || volume <= 0) return 0;
   return (priceDist / ts) * tv * volume;
}

double USDToPrice(const double usd, const double volume)
{
   double tv = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE);
   double ts = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   if(tv <= 0 || volume <= 0) return 0;
   return (usd * ts) / (tv * volume);
}

class CEngineRisk
{
private:
   datetime m_today;
   int      m_tradesToday;
   double   m_pnlRealized;
   datetime m_lastTradeTime;

   bool IsNewDay()
   {
      MqlDateTime a, b;
      TimeToStruct(TimeCurrent(), a);
      TimeToStruct(m_today, b);
      return (a.day != b.day || a.mon != b.mon || a.year != b.year);
   }

   void Rollover()
   {
      m_today       = TimeCurrent();
      m_tradesToday = 0;
      m_pnlRealized = 0;
   }

   double ComputeRealizedToday()
   {
      MqlDateTime dt;
      TimeToStruct(TimeCurrent(), dt);
      dt.hour = 0; dt.min = 0; dt.sec = 0;
      datetime start = StructToTime(dt);

      if(!HistorySelect(start, TimeCurrent() + 60)) return 0;

      double sum = 0;
      int total = HistoryDealsTotal();
      for(int i=0; i<total; i++)
      {
         ulong t = HistoryDealGetTicket(i);
         if(t == 0) continue;
         if(HistoryDealGetInteger(t, DEAL_MAGIC) != g_magic) continue;
         if(HistoryDealGetString(t, DEAL_SYMBOL) != _Symbol) continue;

         long entry = HistoryDealGetInteger(t, DEAL_ENTRY);
         if(entry != DEAL_ENTRY_OUT && entry != DEAL_ENTRY_INOUT) continue;

         sum += HistoryDealGetDouble(t, DEAL_PROFIT)
              + HistoryDealGetDouble(t, DEAL_SWAP)
              + HistoryDealGetDouble(t, DEAL_COMMISSION);
      }
      return sum;
   }

   double ComputeFloatingPnL()
   {
      double sum = 0;
      int total = PositionsTotal();
      for(int i=0; i<total; i++)
      {
         ulong t = PositionGetTicket(i);
         if(t == 0) continue;
         if(PositionGetInteger(POSITION_MAGIC) != g_magic) continue;
         if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
         sum += PositionGetDouble(POSITION_PROFIT)
              + PositionGetDouble(POSITION_SWAP);
      }
      return sum;
   }

public:
   bool Init()
   {
      m_today = 0;
      m_tradesToday = 0;
      m_pnlRealized = 0;
      m_lastTradeTime = 0;
      Rollover();
      return true;
   }

   void Update()
   {
      if(IsNewDay()) Rollover();
      m_pnlRealized = ComputeRealizedToday();
   }

   double DailyPnL()          { return m_pnlRealized + ComputeFloatingPnL(); }
   double DailyRealizedPnL() const { return m_pnlRealized; }
   int    TradesToday()      const { return m_tradesToday; }

   bool TargetHit()
   {
      if(InpDailyProfitTarget <= 0) return false;
      return (DailyPnL() >= InpDailyProfitTarget);
   }

   bool MaxLossHit()
   {
      if(InpMaxDailyLossUSD <= 0) return false;
      return (DailyPnL() <= -InpMaxDailyLossUSD);
   }

   bool CooldownOk()
   {
      if(InpCooldownBars <= 0) return true;
      if(m_lastTradeTime == 0) return true;
      int bars = iBarShift(_Symbol, Period(), m_lastTradeTime, false);
      return (bars >= InpCooldownBars);
   }

   int OpenPositionsCount()
   {
      int cnt = 0, total = PositionsTotal();
      for(int i=0; i<total; i++)
      {
         ulong t = PositionGetTicket(i);
         if(t == 0) continue;
         if(PositionGetInteger(POSITION_MAGIC) != g_magic) continue;
         if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
         cnt++;
      }
      return cnt;
   }

   bool CanOpen()
   {
      if(MaxLossHit())     return false;
      if(TargetHit())      return false;
      if(TradesToday() >= InpMaxTradesPerDay) return false;
      if(OpenPositionsCount() >= InpMaxSimulPositions) return false;
      if(!CooldownOk())    return false;
      return true;
   }

   string BlockReason()
   {
      if(MaxLossHit())     return "perda_maxima_dia";
      if(TargetHit())      return "meta_dia";
      if(TradesToday() >= InpMaxTradesPerDay) return "max_trades_dia";
      if(OpenPositionsCount() >= InpMaxSimulPositions) return "max_posicoes";
      if(!CooldownOk())    return "cooldown";
      return "ok";
   }

   void NotifyTradeOpened()
   {
      m_tradesToday++;
      m_lastTradeTime = TimeCurrent();
   }
};

CEngineRisk g_risk;

//==================================================================
// BLOCK 5 — ADAPTIVE MONEY TRAIL
//==================================================================
struct STrailState
{
   ulong    ticket;
   bool     active;
   int      direction;
   double   entry_price;
   double   volume;
   double   max_profit;
   double   hwm_price;
   double   distance_money;
   double   distance_price;
   double   locked_profit;
   double   monetary_stop;
   double   structural_stop;
   double   final_stop;
   double   last_sent_sl;
   bool     tp_removed;
   datetime activation_time;
   int      move_count;
};

class CEngineTrail
{
private:
   STrailState m_states[];

   double Point()  const { return SymbolInfoDouble(_Symbol, SYMBOL_POINT); }
   int    Digits() const { return (int)SymbolInfoInteger(_Symbol, SYMBOL_DIGITS); }
   double TickSize() const
   {
      double ts = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
      return (ts > 0) ? ts : Point();
   }
   int    StopsLevelPoints() const
   {
      return (int)SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL);
   }

   int FindState(const ulong ticket)
   {
      for(int i=0; i<ArraySize(m_states); i++)
         if(m_states[i].ticket == ticket) return i;
      return -1;
   }

   int EnsureState(const ulong ticket)
   {
      int idx = FindState(ticket);
      if(idx >= 0) return idx;
      int n = ArraySize(m_states);
      ArrayResize(m_states, n+1);
      ZeroMemory(m_states[n]);
      m_states[n].ticket = ticket;
      return n;
   }

   void PruneStates()
   {
      for(int i=ArraySize(m_states)-1; i>=0; i--)
      {
         if(!PositionSelectByTicket(m_states[i].ticket))
         {
            for(int j=i; j<ArraySize(m_states)-1; j++)
               m_states[j] = m_states[j+1];
            ArrayResize(m_states, ArraySize(m_states)-1);
         }
      }
   }

   double ProfitForPrice(const int dir, const double volume,
                         const double entry, const double price)
   {
      ENUM_ORDER_TYPE type = (dir == +1) ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
      double p = 0;
      ResetLastError();
      if(!OrderCalcProfit(type, _Symbol, volume, entry, price, p)) return 0;
      return p;
   }

   double FindPriceForTargetProfit(const int dir, const double volume,
                                   const double entry, const double targetProfit)
   {
      double ts = TickSize();
      double tv = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE);
      double pt = Point();

      double priceDiff = 0;
      if(tv > 0 && volume > 0 && ts > 0)
         priceDiff = targetProfit * ts / (tv * volume);

      double approx = (dir == +1) ? (entry + priceDiff) : (entry - priceDiff);

      double span = MathMax(MathAbs(priceDiff) * 2.0, 500 * pt);
      double lo = approx - span;
      double hi = approx + span;

      double pLo = ProfitForPrice(dir, volume, entry, lo);
      double pHi = ProfitForPrice(dir, volume, entry, hi);

      if(dir == +1)
      {
         if(pLo > targetProfit) { lo = entry - 5000*pt; }
         if(pHi < targetProfit) { hi = entry + 5000*pt; }
      }
      else
      {
         if(pLo < targetProfit) { lo = entry - 5000*pt; }
         if(pHi > targetProfit) { hi = entry + 5000*pt; }
      }

      for(int i=0; i<60; i++)
      {
         double mid = (lo + hi) * 0.5;
         double p   = ProfitForPrice(dir, volume, entry, mid);
         if(dir == +1)
         {
            if(p < targetProfit) lo = mid; else hi = mid;
         }
         else
         {
            if(p > targetProfit) lo = mid; else hi = mid;
         }
      }
      return NormalizeDouble((lo + hi) * 0.5, Digits());
   }

   double ComputeDistanceMoney(const double maxProfit)
   {
      double A = InpTrailActivateUSD;
      if(A <= 0 || maxProfit < A) return 0;
      double ratio = maxProfit / A;
      return PT_TRAIL_INITIAL_RATIO * A * MathPow(ratio, PT_TRAIL_EXPONENT);
   }

   double ComputeStructuralStop(const int dir, const SContext &ctx)
   {
      if(!InpStructuralTrailEnable) return 0;

      double buffer = MathMax(2.0 * TickSize(),
                              PT_STRUCTURAL_BUFFER_FACTOR * ctx.avgRange);

      if(dir == +1)
      {
         double hl = g_ctx.LastHLPrice();
         if(hl <= 0) return 0;
         return NormalizeDouble(hl - buffer, Digits());
      }
      else
      {
         double lh = g_ctx.LastLHPrice();
         if(lh <= 0) return 0;
         return NormalizeDouble(lh + buffer, Digits());
      }
   }

   bool BrokerConstraintsOk(const int dir, const double sl)
   {
      if(sl <= 0) return false;

      double pt        = Point();
      int    stopsPts  = StopsLevelPoints();
      double minDist   = stopsPts * pt;

      double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
      double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);

      if(dir == +1)
      {
         if(sl > bid - minDist) return false;
      }
      else
      {
         if(sl < ask + minDist) return false;
      }
      return true;
   }

   bool RemoveTakeProfit(const ulong ticket)
   {
      if(!PositionSelectByTicket(ticket)) return false;
      double sl = PositionGetDouble(POSITION_SL);
      double tp = PositionGetDouble(POSITION_TP);
      if(tp <= 0) return true;
      return Trade.PositionModify(ticket, sl, 0.0);
   }

public:
   bool Init()
   {
      ArrayResize(m_states, 0);
      return true;
   }

   bool Activated(const ulong ticket)
   {
      int i = FindState(ticket);
      return (i >= 0) ? m_states[i].active : false;
   }
   double PeakUSD(const ulong ticket)
   {
      int i = FindState(ticket);
      return (i >= 0) ? m_states[i].max_profit : 0;
   }
   double LockedUSD(const ulong ticket)
   {
      int i = FindState(ticket);
      return (i >= 0) ? m_states[i].locked_profit : 0;
   }
   double DistanceMoney(const ulong ticket)
   {
      int i = FindState(ticket);
      return (i >= 0) ? m_states[i].distance_money : 0;
   }
   double HWMPrice(const ulong ticket)
   {
      int i = FindState(ticket);
      return (i >= 0) ? m_states[i].hwm_price : 0;
   }
   double TrailStop(const ulong ticket)
   {
      int i = FindState(ticket);
      return (i >= 0) ? m_states[i].final_stop : 0;
   }

   void Manage()
   {
      PruneStates();

      int total = PositionsTotal();
      for(int i=0; i<total; i++)
      {
         ulong t = PositionGetTicket(i);
         if(t == 0) continue;
         if(PositionGetInteger(POSITION_MAGIC) != g_magic) continue;
         if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;

         int idx = EnsureState(t);

         long   ptype  = PositionGetInteger(POSITION_TYPE);
         int    dir    = (ptype == POSITION_TYPE_BUY) ? +1 : -1;
         double entry  = PositionGetDouble(POSITION_PRICE_OPEN);
         double vol    = PositionGetDouble(POSITION_VOLUME);
         double profit = PositionGetDouble(POSITION_PROFIT)
                       + PositionGetDouble(POSITION_SWAP);
         double curSL  = PositionGetDouble(POSITION_SL);

         if(m_states[idx].direction == 0)
         {
            m_states[idx].direction = dir;
            m_states[idx].entry_price = entry;
            m_states[idx].volume = vol;
         }

         if(!m_states[idx].active)
         {
            if(InpUseTrail && profit >= InpTrailActivateUSD && InpTrailActivateUSD > 0)
            {
               m_states[idx].active = true;
               m_states[idx].activation_time = TimeCurrent();
               m_states[idx].max_profit = profit;
               double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
               double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
               m_states[idx].hwm_price = (dir == +1) ? bid : ask;

               if(InpRemoveTPOnActivation && !m_states[idx].tp_removed)
               {
                  if(RemoveTakeProfit(t))
                  {
                     m_states[idx].tp_removed = true;
                     PrintFormat("[Trail] Ticket=%I64u TP_REMOVED | profit=$%.2f",
                                 t, profit);
                  }
               }
               PrintFormat("[Trail] Ticket=%I64u ATIVADO | dir=%s | pico=$%.2f | hwm_price=%.5f",
                           t, (dir == +1 ? "BUY" : "SELL"),
                           profit, m_states[idx].hwm_price);
            }
            continue;
         }

         if(profit > m_states[idx].max_profit)
         {
            m_states[idx].max_profit = profit;
            double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
            double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
            m_states[idx].hwm_price = (dir == +1) ? bid : ask;
         }

         double P = m_states[idx].max_profit;

         double distMoney = ComputeDistanceMoney(P);
         m_states[idx].distance_money = distMoney;

         double protectedProfit = P - distMoney;
         m_states[idx].locked_profit = protectedProfit;

         double monetaryStop = FindPriceForTargetProfit(dir, vol, entry, protectedProfit);
         m_states[idx].monetary_stop = monetaryStop;
         m_states[idx].distance_price = (monetaryStop > 0 && m_states[idx].hwm_price > 0)
                                       ? MathAbs(m_states[idx].hwm_price - monetaryStop)
                                       : 0;

         SContext ctx = g_ctx.Get();
         double structuralStop = ComputeStructuralStop(dir, ctx);
         m_states[idx].structural_stop = structuralStop;

         double candidate = monetaryStop;
         if(structuralStop > 0)
         {
            if(dir == +1) candidate = MathMax(candidate, structuralStop);
            else          candidate = MathMin(candidate, structuralStop);
         }
         if(dir == +1) candidate = MathMax(candidate, curSL);
         else          candidate = MathMin(candidate, curSL);

         candidate = NormalizeDouble(candidate, Digits());
         m_states[idx].final_stop = candidate;

         double minStep = PT_MIN_STOP_MOVE_TICKS * TickSize();
         bool shouldMove = false;
         if(dir == +1)
            shouldMove = (curSL <= 0) || (candidate > curSL + minStep);
         else
            shouldMove = (curSL <= 0) || (candidate < curSL - minStep);

         if(!shouldMove) continue;

         if(!BrokerConstraintsOk(dir, candidate))
         {
            PrintFormat("[Trail] Ticket=%I64u BROKER_REJECT | cand=%.5f stopsLevel=%d",
                        t, candidate, StopsLevelPoints());
            continue;
         }

         double curTP = PositionGetDouble(POSITION_TP);
         bool ok = Trade.PositionModify(t, candidate, curTP);
         if(!ok)
         {
            PrintFormat("[Trail] Ticket=%I64u ERRO modify sl=%.5f | retcode=%d (%s)",
                        t, candidate, Trade.ResultRetcode(),
                        Trade.ResultRetcodeDescription());
            continue;
         }

         m_states[idx].last_sent_sl = candidate;
         m_states[idx].move_count++;

         PrintFormat("[Trail] Ticket=%I64u STOP_MOVED | P=$%.2f D=$%.2f LOCK=$%.2f "
                     "| SL=%.5f (mon=%.5f str=%.5f) | move#%d",
                     t, P, distMoney, protectedProfit,
                     candidate, monetaryStop, structuralStop,
                     m_states[idx].move_count);
      }
   }
};

CEngineTrail g_trail;

//==================================================================
// BLOCK 6 — EXECUÇÃO
//==================================================================
class CEngineTrade
{
private:
   double m_point;
   int    m_digits;
   int    m_stopsLevel;

   void RefreshSymbol()
   {
      m_point      = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
      m_digits     = (int)SymbolInfoInteger(_Symbol, SYMBOL_DIGITS);
      m_stopsLevel = (int)SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL);
   }

   double NormPrice(const double p) { return NormalizeDouble(p, m_digits); }

   bool StopsLevelOk(const double entry, const double sl, const double tp)
   {
      double minDist = m_stopsLevel * m_point;
      if(sl > 0 && MathAbs(entry - sl) < minDist) return false;
      if(tp > 0 && MathAbs(tp - entry) < minDist) return false;
      return true;
   }

   double ResolveSL(const SSignal &sig, const double entry, const double volume)
   {
      if(!InpUseStopLoss) return 0.0;
      double dist = 0;

      if(InpStopLossPoints > 0)      dist = InpStopLossPoints * m_point;
      else if(InpStopLossUSD > 0)    dist = USDToPrice(InpStopLossUSD, volume);
      else                            return NormPrice(sig.sl);

      if(dist <= 0) return 0.0;
      double sl = (sig.dir == +1) ? (entry - dist) : (entry + dist);
      return NormPrice(sl);
   }

   double ResolveTP(const SSignal &sig, const double entry, const double volume)
   {
      if(!InpUseTakeProfit) return 0.0;

      double dist = 0;
      if(InpTakeProfitPoints > 0)    dist = InpTakeProfitPoints * m_point;
      else if(InpTakeProfitUSD > 0)  dist = USDToPrice(InpTakeProfitUSD, volume);
      else                            return NormPrice(sig.tp);

      if(dist <= 0) return 0.0;
      double tp = (sig.dir == +1) ? (entry + dist) : (entry - dist);
      return NormPrice(tp);
   }

public:
   bool Init()
   {
      RefreshSymbol();
      return (m_point > 0);
   }

   bool Open(const SSignal &sig, const string reason)
   {
      if(!sig.valid || sig.dir == 0) return false;
      RefreshSymbol();

      double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
      double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
      double entry = (sig.dir == +1) ? ask : bid;

      double sl = ResolveSL(sig, entry, InpLotSize);
      double tp = ResolveTP(sig, entry, InpLotSize);

      double minDist = m_stopsLevel * m_point;
      if(sl > 0)
      {
         if(sig.dir == +1 && (entry - sl) < minDist) sl = entry - minDist;
         if(sig.dir == -1 && (sl - entry) < minDist) sl = entry + minDist;
         sl = NormPrice(sl);
      }
      if(tp > 0)
      {
         if(sig.dir == +1 && (tp - entry) < minDist) tp = entry + minDist;
         if(sig.dir == -1 && (entry - tp) < minDist) tp = entry - minDist;
         tp = NormPrice(tp);
      }

      if(!StopsLevelOk(entry, sl, tp))
      {
         PrintFormat("[Trade] Recusado: stops_level. entry=%.5f sl=%.5f tp=%.5f",
                     entry, sl, tp);
         return false;
      }

      ENUM_ORDER_TYPE type = (sig.dir == +1) ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;

      string comment = "TF:" + reason;
      if(StringLen(comment) > 31) comment = StringSubstr(comment, 0, 31);

      bool ok = Trade.PositionOpen(_Symbol, type, InpLotSize, entry, sl, tp, comment);
      if(!ok)
      {
         PrintFormat("[Trade] ERRO | type=%s vol=%.2f entry=%.5f sl=%.5f tp=%.5f | retcode=%d (%s)",
                     (type==ORDER_TYPE_BUY ? "BUY" : "SELL"),
                     InpLotSize, entry, sl, tp,
                     Trade.ResultRetcode(), Trade.ResultRetcodeDescription());
         return false;
      }

      g_risk.NotifyTradeOpened();
      PrintFormat("[Trade] ABERTO | %s | vol=%.2f | entry=%.5f sl=%.5f tp=%.5f | ticket=%I64u | %s",
                  (type==ORDER_TYPE_BUY ? "BUY" : "SELL"),
                  InpLotSize, entry, sl, tp, Trade.ResultOrder(), reason);
      return true;
   }
};

CEngineTrade g_trade;

//==================================================================
// BLOCK 3 — VISUAL (Canvas HUD)
//==================================================================
class CEngineVisual
{
private:
   CCanvas  m_canvas;
   string   m_name;
   bool     m_ok;
   int      m_w, m_h, m_fs;
   color    c_bg, c_pri, c_bull, c_bear, c_neut, c_accent;
   SContext m_last;
   SSignal  m_sig;

   void Put(const int x, const int y, const string t, const color c,
            const int fs, const string font, const uint align)
   {
      m_canvas.FontSet(font, fs);
      m_canvas.TextOut(x, y, t, c, align);
   }

   void Sep(const int y) { m_canvas.FillRectangle(10, y, m_w-10, y, C'30,36,52'); }
   void Label(const int x, const int y, const string t, const color c)
   { Put(x, y, t, c, m_fs-1, "Segoe UI", TA_LEFT|TA_TOP); }

   void KV(const int x, const int y, const string k, const string v, const color cv)
   {
      Put(x,      y, k, c_neut, m_fs, "Consolas", TA_LEFT|TA_TOP);
      Put(x + 60, y, v, cv,     m_fs, "Consolas", TA_LEFT|TA_TOP);
   }

   string SetupName(const ENUM_SETUP t)
   {
      switch(t)
      {
         case SETUP_PULLBACK:   return "PULLBACK";
         case SETUP_BOS_RETEST: return "BOS+RETEST";
         case SETUP_SWEEP_REV:  return "SWEEP+REV";
         default:               return "—";
      }
   }

public:
   bool Init(const int x, const int y, const int w, const int h,
             const int fs, const string suffix)
   {
      m_w=w; m_h=h; m_fs=fs;
      m_ok = false;
      m_name = "TF_HUD_" + suffix;

      if(!m_canvas.CreateBitmapLabel(0, 0, m_name, x, y, w, h,
                                     COLOR_FORMAT_ARGB_NORMALIZE))
      {
         Print("[TrendFriend] ERRO: Canvas ", m_name);
         return false;
      }
      ObjectSetInteger(0, m_name, OBJPROP_CORNER,     CORNER_LEFT_UPPER);
      ObjectSetInteger(0, m_name, OBJPROP_BACK,       false);
      ObjectSetInteger(0, m_name, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, m_name, OBJPROP_HIDDEN,     true);
      ObjectSetInteger(0, m_name, OBJPROP_ZORDER,     1000);
      m_ok = true;
      return true;
   }

   void Destroy()
   {
      if(m_ok) m_canvas.Destroy();
      ObjectDelete(0, m_name);
      m_ok = false;
   }

   bool   IsOk() const { return m_ok; }

   void SetColors(color bg, color pri, color bull, color bear, color neut, color accent)
   { c_bg=bg; c_pri=pri; c_bull=bull; c_bear=bear; c_neut=neut; c_accent=accent; }

   void Render(const SContext &ctx, const SSignal &sig,
               const string symbol, const string tfStr)
   {
      if(!m_ok) return;
      m_last = ctx; m_sig = sig;

      m_canvas.Erase(c_bg);
      m_canvas.Rectangle(0, 0, m_w-1, m_h-1, c_pri);

      const int pad = 10;
      int y = 6;

      Put(pad, y, "TRENDFRIEND", c_pri, m_fs+1, "Segoe UI", TA_LEFT|TA_TOP);
      Put(m_w-pad, y, tfStr + " · " + symbol, c_neut, m_fs, "Consolas", TA_RIGHT|TA_TOP);
      y += 18; Sep(y); y += 6;

      Label(pad, y, "REGIME", c_neut); y += 14;

      color  regCol = c_neut;
      string regTxt = "RANGE";
      if(ctx.regime == REG_BULL) { regCol=c_bull; regTxt="BULLISH"; }
      if(ctx.regime == REG_BEAR) { regCol=c_bear; regTxt="BEARISH"; }
      m_canvas.FillRectangle(pad, y, pad+90, y+18, regCol);
      Put(pad+45, y+9, regTxt, clrBlack, m_fs, "Segoe UI", TA_CENTER|TA_VCENTER);
      Put(m_w-pad, y, IntegerToString(ctx.trendScore)+" / 100",
          c_pri, m_fs+1, "Consolas", TA_RIGHT|TA_TOP);
      y += 22;

      int barX=pad, barY=y, barW=m_w-pad*2, barH=6;
      m_canvas.FillRectangle(barX, barY, barX+barW, barY+barH, C'30,36,52');
      int fill = (int)((barW * ctx.trendScore) / 100);
      color barCol = (ctx.trendScore >= 70) ? c_pri : c_neut;
      if(fill > 0) m_canvas.FillRectangle(barX, barY, barX+fill, barY+barH, barCol);
      y += 12; Sep(y); y += 6;

      Label(pad, y, "ESTRUTURA", c_neut); y += 14;

      int col2 = pad + 120;
      KV(pad,  y, "HH/HL", IntegerToString(ctx.hh)+"/"+IntegerToString(ctx.hl), c_bull);
      KV(col2, y, "LH/LL", IntegerToString(ctx.lh)+"/"+IntegerToString(ctx.ll), c_bear);
      y += 14;

      string bosTxt = (ctx.lastBOS_Dir ==  1) ? "BULL"
                    : (ctx.lastBOS_Dir == -1) ? "BEAR" : "—";
      color  bosCol = (ctx.lastBOS_Dir ==  1) ? c_bull
                    : (ctx.lastBOS_Dir == -1) ? c_bear : c_neut;
      KV(pad,  y, "BOS",   bosTxt, bosCol);
      KV(col2, y, "CHoCH", (ctx.lastCHoCH_Time > 0) ? "SIM" : "—",
                   (ctx.lastCHoCH_Time > 0) ? c_accent : c_neut);
      y += 14;

      KV(pad, y, "STATUS", ctx.frozen ? "CONGELADO" : "ATIVO",
                 ctx.frozen ? c_bear : c_bull);
      y += 14;

      // HTF bias
      int htfBias = 0;
      if(InpUseHTFFilter)
         htfBias = GetHTFBias(InpHTF, InpHTFLookback, InpHTFSwingRadius);
      string htfTxt = (htfBias == +1) ? "BULL"
                    : (htfBias == -1) ? "BEAR" : "NEUTRO";
      color  htfCol = (htfBias == +1) ? c_bull
                    : (htfBias == -1) ? c_bear : c_neut;
      KV(pad, y, TFToStr(InpHTF), htfTxt, htfCol);
      y += 16; Sep(y); y += 6;

      Label(pad, y, "SINAL", c_neut); y += 14;

      if(sig.valid)
      {
         color sCol = (sig.dir == +1) ? c_bull : c_bear;
         string dirTxt = (sig.dir == +1) ? "BUY" : "SELL";
         Put(pad, y, SetupName(sig.type) + "  [" + dirTxt + "]", sCol,
             m_fs, "Consolas", TA_LEFT|TA_TOP);
         y += 14;
         Put(pad, y, "SL " + DoubleToString(sig.sl, _Digits) +
                    "  TP " + DoubleToString(sig.tp, _Digits),
             c_neut, m_fs-1, "Consolas", TA_LEFT|TA_TOP);
         y += 12;
         Put(pad, y, "R:R " + DoubleToString(sig.rr, 2) +
                    "  Stop " + IntegerToString(sig.slPoints) + "pts",
             c_pri, m_fs-1, "Consolas", TA_LEFT|TA_TOP);
         y += 16;
      }
      else
      {
         string st = (sig.reason == "") ? "aguardando..." : ("sem sinal: " + sig.reason);
         Put(pad, y, st, c_neut, m_fs-1, "Consolas", TA_LEFT|TA_TOP);
         y += 16;
      }

      ulong ticket = 0;
      for(int i=PositionsTotal()-1; i>=0; i--)
      {
         ulong t = PositionGetTicket(i);
         if(t == 0) continue;
         if(PositionGetInteger(POSITION_MAGIC) != g_magic) continue;
         if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
         ticket = t;
         break;
      }

      if(ticket > 0)
      {
         Sep(y); y += 6;
         Label(pad, y, "TRAIL", c_neut); y += 14;

         double peak = g_trail.PeakUSD(ticket);
         double dist = g_trail.DistanceMoney(ticket);
         double lock = g_trail.LockedUSD(ticket);
         bool   act  = g_trail.Activated(ticket);

         if(act)
         {
            KV(pad,  y, "MAX PROFIT", "$" + DoubleToString(peak, 2), c_pri);
            y += 14;
            KV(pad,  y, "TRAIL DIST", "$" + DoubleToString(dist, 2), c_neut);
            y += 14;
            KV(pad,  y, "LOCKED",     "$" + DoubleToString(lock, 2), c_bull);
         }
         else
         {
            Put(pad, y, "aguardando ativação ($" +
                        DoubleToString(InpTrailActivateUSD, 2) + ")",
                c_neut, m_fs-1, "Consolas", TA_LEFT|TA_TOP);
         }
      }

      m_canvas.Update(true);
   }

   void Repaint(const string symbol, const string tfStr)
   { if(m_ok) Render(m_last, m_sig, symbol, tfStr); }
};

CEngineVisual g_visual;

//==================================================================
// BLOCK 7 — OBJETOS NO GRÁFICO
//==================================================================
class CEngineChart
{
private:
   string m_prefix;
   bool   m_ok;

   string N(const string s) { return m_prefix + s; }

   void DeleteAll()
   {
      int total = ObjectsTotal(0, -1, -1);
      for(int i = total-1; i >= 0; i--)
      {
         string name = ObjectName(0, i, -1, -1);
         if(StringFind(name, m_prefix) == 0)
            ObjectDelete(0, name);
      }
   }

   void SetCommon(const string nm)
   {
      ObjectSetInteger(0, nm, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, nm, OBJPROP_HIDDEN,     true);
      ObjectSetInteger(0, nm, OBJPROP_BACK,       true);
   }

   void DrawTrendLine(const SContext &ctx)
   {
      if(ctx.regime == REG_RANGE) return;

      datetime t[2]; double p[2];
      int found = 0;
      for(int i = g_ctx.SwingsTotal()-1; i >= 0 && found < 2; i--)
      {
         SSwing s = g_ctx.SwingAt(i);
         bool match = false;
         if(ctx.regime == REG_BULL && !s.isHigh && s.label ==  2) match = true;
         if(ctx.regime == REG_BEAR &&  s.isHigh && s.label == -1) match = true;
         if(!match) continue;
         t[found] = s.time;
         p[found] = s.price;
         found++;
      }
      if(found < 2) return;

      color clr = ChooseTrendColor(ctx.trendScore, (int)ctx.regime);

      string nm = N("TREND");
      if(ObjectFind(0, nm) < 0)
         ObjectCreate(0, nm, OBJ_TREND, 0, t[1], p[1], t[0], p[0]);
      else
      {
         ObjectMove(0, nm, 0, t[1], p[1]);
         ObjectMove(0, nm, 1, t[0], p[0]);
      }
      ObjectSetInteger(0, nm, OBJPROP_COLOR, clr);
      ObjectSetInteger(0, nm, OBJPROP_WIDTH, 2);
      ObjectSetInteger(0, nm, OBJPROP_RAY_RIGHT, true);
      SetCommon(nm);
   }

   void DrawSwingLabels()
   {
      int total = g_ctx.SwingsTotal();
      for(int i = 0; i < total; i++)
      {
         SSwing s = g_ctx.SwingAt(i);
         if(s.label == 0) continue;

         string tag = ""; color clr = ClrNeutral;
         switch(s.label)
         {
            case  1: tag = "HH"; clr = ClrBull;  break;
            case  2: tag = "HL"; clr = ClrBull;  break;
            case -1: tag = "LH"; clr = ClrBear;  break;
            case -2: tag = "LL"; clr = ClrBear;  break;
            default: continue;
         }

         string nm = N("SW_" + IntegerToString(s.bar) +
                       (s.isHigh ? "H" : "L"));
         if(ObjectFind(0, nm) < 0)
            ObjectCreate(0, nm, OBJ_TEXT, 0, s.time, s.price);
         ObjectSetString(0, nm, OBJPROP_TEXT, tag);
         ObjectSetInteger(0, nm, OBJPROP_COLOR, clr);
         ObjectSetInteger(0, nm, OBJPROP_FONTSIZE, 9);
         ObjectSetString(0, nm, OBJPROP_FONT, "Consolas");
         ObjectSetInteger(0, nm, OBJPROP_ANCHOR,
                          s.isHigh ? ANCHOR_LEFT_LOWER : ANCHOR_LEFT_UPPER);
         SetCommon(nm);
      }
   }

   void DrawLiquidity(const SContext &ctx)
   {
      double curPrice = iClose(_Symbol, Period(), 0);
      double maxDist  = ctx.avgRange * 6.0;
      double tolDist  = ctx.avgRange * 0.30;

      int drawnH = 0, drawnL = 0;
      int total = g_ctx.SwingsTotal();

      for(int i = total-1; i >= 1 && drawnH < 3; i--)
      {
         SSwing a = g_ctx.SwingAt(i);
         if(!a.isHigh) continue;
         if(a.price <= curPrice) continue;
         if(a.price - curPrice > maxDist) continue;

         for(int j = i-1; j >= 0; j--)
         {
            SSwing b = g_ctx.SwingAt(j);
            if(!b.isHigh) continue;
            if(MathAbs(a.price - b.price) > tolDist) continue;

            double top = MathMax(a.price, b.price) + tolDist*0.5;
            double bot = MathMin(a.price, b.price) - tolDist*0.5;
            datetime t1 = b.time;
            datetime t2 = TimeCurrent();

            string nm = N("LIQ_H_" + IntegerToString(a.bar));
            if(ObjectFind(0, nm) < 0)
               ObjectCreate(0, nm, OBJ_RECTANGLE, 0, t1, top, t2, bot);
            else
            {
               ObjectMove(0, nm, 0, t1, top);
               ObjectMove(0, nm, 1, t2, bot);
            }
            ObjectSetInteger(0, nm, OBJPROP_COLOR, ClrAccent);
            ObjectSetInteger(0, nm, OBJPROP_STYLE, STYLE_DOT);
            ObjectSetInteger(0, nm, OBJPROP_FILL, false);
            SetCommon(nm);
            drawnH++;
            break;
         }
      }

      for(int i = total-1; i >= 1 && drawnL < 3; i--)
      {
         SSwing a = g_ctx.SwingAt(i);
         if(a.isHigh) continue;
         if(a.price >= curPrice) continue;
         if(curPrice - a.price > maxDist) continue;

         for(int j = i-1; j >= 0; j--)
         {
            SSwing b = g_ctx.SwingAt(j);
            if(b.isHigh) continue;
            if(MathAbs(a.price - b.price) > tolDist) continue;

            double top = MathMax(a.price, b.price) + tolDist*0.5;
            double bot = MathMin(a.price, b.price) - tolDist*0.5;
            datetime t1 = b.time;
            datetime t2 = TimeCurrent();

            string nm = N("LIQ_L_" + IntegerToString(a.bar));
            if(ObjectFind(0, nm) < 0)
               ObjectCreate(0, nm, OBJ_RECTANGLE, 0, t1, top, t2, bot);
            else
            {
               ObjectMove(0, nm, 0, t1, top);
               ObjectMove(0, nm, 1, t2, bot);
            }
            ObjectSetInteger(0, nm, OBJPROP_COLOR, ClrAccent);
            ObjectSetInteger(0, nm, OBJPROP_STYLE, STYLE_DOT);
            ObjectSetInteger(0, nm, OBJPROP_FILL, false);
            SetCommon(nm);
            drawnL++;
            break;
         }
      }
   }

   void DrawProjection(const SSignal &sig)
   {
      if(!sig.valid) return;

      datetime t1 = TimeCurrent() - PeriodSeconds(Period())*5;
      datetime t2 = TimeCurrent() + PeriodSeconds(Period())*12;

      string nm = N("PROJ_E");
      if(ObjectFind(0, nm) < 0)
         ObjectCreate(0, nm, OBJ_TREND, 0, t1, sig.entry, t2, sig.entry);
      else
      {
         ObjectMove(0, nm, 0, t1, sig.entry);
         ObjectMove(0, nm, 1, t2, sig.entry);
      }
      ObjectSetInteger(0, nm, OBJPROP_COLOR, ClrPrimary);
      ObjectSetInteger(0, nm, OBJPROP_STYLE, STYLE_SOLID);
      ObjectSetInteger(0, nm, OBJPROP_WIDTH, 1);
      SetCommon(nm);

      if(sig.sl > 0)
      {
         nm = N("PROJ_SL");
         if(ObjectFind(0, nm) < 0)
            ObjectCreate(0, nm, OBJ_TREND, 0, t1, sig.sl, t2, sig.sl);
         else
         {
            ObjectMove(0, nm, 0, t1, sig.sl);
            ObjectMove(0, nm, 1, t2, sig.sl);
         }
         ObjectSetInteger(0, nm, OBJPROP_COLOR, ClrBear);
         ObjectSetInteger(0, nm, OBJPROP_STYLE, STYLE_DASH);
         ObjectSetInteger(0, nm, OBJPROP_WIDTH, 1);
         SetCommon(nm);
      }

      if(sig.tp > 0)
      {
         nm = N("PROJ_TP");
         if(ObjectFind(0, nm) < 0)
            ObjectCreate(0, nm, OBJ_TREND, 0, t1, sig.tp, t2, sig.tp);
         else
         {
            ObjectMove(0, nm, 0, t1, sig.tp);
            ObjectMove(0, nm, 1, t2, sig.tp);
         }
         ObjectSetInteger(0, nm, OBJPROP_COLOR, ClrBull);
         ObjectSetInteger(0, nm, OBJPROP_STYLE, STYLE_DASH);
         ObjectSetInteger(0, nm, OBJPROP_WIDTH, 1);
         SetCommon(nm);
      }

      nm = N("PROJ_RR");
      string rrTxt = StringFormat("R:R %.2f | %s | %s",
                                  sig.rr,
                                  sig.dir == +1 ? "BUY" : "SELL",
                                  (sig.type == SETUP_PULLBACK   ? "PULLBACK"
                                 : sig.type == SETUP_BOS_RETEST ? "BOS+RETEST"
                                 : sig.type == SETUP_SWEEP_REV  ? "SWEEP+REV"
                                                                : "SETUP"));
      if(ObjectFind(0, nm) < 0)
         ObjectCreate(0, nm, OBJ_TEXT, 0, t1, sig.entry);
      ObjectSetString(0, nm, OBJPROP_TEXT, rrTxt);
      ObjectSetInteger(0, nm, OBJPROP_COLOR, sig.dir == +1 ? ClrBull : ClrBear);
      ObjectSetInteger(0, nm, OBJPROP_FONTSIZE, 8);
      ObjectSetString(0, nm, OBJPROP_FONT, "Consolas");
      ObjectSetInteger(0, nm, OBJPROP_ANCHOR, ANCHOR_RIGHT_LOWER);
      SetCommon(nm);
   }

   void DrawTrailVisuals()
   {
      int total = PositionsTotal();
      for(int i=0; i<total; i++)
      {
         ulong ticket = PositionGetTicket(i);
         if(ticket == 0) continue;
         if(PositionGetInteger(POSITION_MAGIC) != g_magic) continue;
         if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
         if(!g_trail.Activated(ticket)) continue;

         double hwmPx   = g_trail.HWMPrice(ticket);
         double trailPx = g_trail.TrailStop(ticket);
         if(hwmPx <= 0 && trailPx <= 0) continue;

         datetime t1 = TimeCurrent() - PeriodSeconds(Period())*3;
         datetime t2 = TimeCurrent() + PeriodSeconds(Period())*12;

         if(hwmPx > 0)
         {
            string nm = N("TRAIL_HWM_" + IntegerToString((int)ticket));
            if(ObjectFind(0, nm) < 0)
               ObjectCreate(0, nm, OBJ_TREND, 0, t1, hwmPx, t2, hwmPx);
            else
            {
               ObjectMove(0, nm, 0, t1, hwmPx);
               ObjectMove(0, nm, 1, t2, hwmPx);
            }
            ObjectSetInteger(0, nm, OBJPROP_COLOR, ClrPrimary);
            ObjectSetInteger(0, nm, OBJPROP_STYLE, STYLE_DOT);
            ObjectSetInteger(0, nm, OBJPROP_WIDTH, 1);
            SetCommon(nm);
         }

         if(trailPx > 0)
         {
            string nm = N("TRAIL_STOP_" + IntegerToString((int)ticket));
            if(ObjectFind(0, nm) < 0)
               ObjectCreate(0, nm, OBJ_TREND, 0, t1, trailPx, t2, trailPx);
            else
            {
               ObjectMove(0, nm, 0, t1, trailPx);
               ObjectMove(0, nm, 1, t2, trailPx);
            }
            ObjectSetInteger(0, nm, OBJPROP_COLOR, ClrAccent);
            ObjectSetInteger(0, nm, OBJPROP_STYLE, STYLE_DASH);
            ObjectSetInteger(0, nm, OBJPROP_WIDTH, 1);
            SetCommon(nm);

            string nmTxt = N("TRAIL_TXT_" + IntegerToString((int)ticket));
            string txt = StringFormat("PEAK $%.2f | DIST $%.2f | LOCK $%.2f",
                                       g_trail.PeakUSD(ticket),
                                       g_trail.DistanceMoney(ticket),
                                       g_trail.LockedUSD(ticket));
            if(ObjectFind(0, nmTxt) < 0)
               ObjectCreate(0, nmTxt, OBJ_TEXT, 0, t2, hwmPx);
            ObjectSetString(0, nmTxt, OBJPROP_TEXT, txt);
            ObjectSetInteger(0, nmTxt, OBJPROP_COLOR, ClrPrimary);
            ObjectSetInteger(0, nmTxt, OBJPROP_FONTSIZE, 8);
            ObjectSetString(0, nmTxt, OBJPROP_FONT, "Consolas");
            ObjectSetInteger(0, nmTxt, OBJPROP_ANCHOR, ANCHOR_RIGHT_LOWER);
            SetCommon(nmTxt);
         }
      }
   }

public:
   bool Init(const string suffix)
   {
      m_prefix = "TF_CHART_" + suffix + "_";
      m_ok = true;
      return true;
   }

   bool IsOk() const { return m_ok; }

   void Destroy() { DeleteAll(); }

   void Render(const SContext &ctx, const SSignal &sig)
   {
      if(!m_ok) return;
      DeleteAll();

      if(InpShowSwings)     DrawSwingLabels();
      if(InpShowTrendLine)  DrawTrendLine(ctx);
      if(InpShowLiquidity)  DrawLiquidity(ctx);
      if(InpShowProjection) DrawProjection(sig);
      DrawTrailVisuals();
   }
};

CEngineChart g_chart;

//==================================================================
// INIT
//==================================================================
int OnInit()
{
   ENUM_TIMEFRAMES tf = (ENUM_TIMEFRAMES)Period();
   if(tf != PERIOD_M1 && tf != PERIOD_M5 && tf != PERIOD_M15)
   {
      Print("[TrendFriend] ERRO: TF deve ser M1, M5 ou M15. Atual: ", EnumToString(tf));
      return INIT_FAILED;
   }

   if(InpAutoAdaptTF)
   {
      TFProfile p = GetProfile(tf);
      g_swingLeft   = p.swingLeft;
      g_swingRight  = p.swingRight;
      g_minStopPts  = (InpMinStopPoints > 0) ? InpMinStopPoints : p.minStopPoints;
      g_maxStopPts  = (InpMaxStopPoints > 0) ? InpMaxStopPoints : p.maxStopPoints;
   }
   else
   {
      g_swingLeft   = InpSwingLeft;
      g_swingRight  = InpSwingRight;
      g_minStopPts  = InpMinStopPoints;
      g_maxStopPts  = InpMaxStopPoints;
   }

   g_magic = InpUseManualMagic ? InpManualMagic
                               : ComputeMagic(InpMagicSeed, _Symbol, tf);

   if(!SymInfo.Name(_Symbol))
   {
      Print("[TrendFriend] ERRO: SymbolInfo.");
      return INIT_FAILED;
   }
   SymInfo.RefreshRates();

   Trade.SetExpertMagicNumber(g_magic);
   Trade.SetTypeFillingBySymbol(_Symbol);
   Trade.SetDeviationInPoints(InpSlippage);
   Trade.SetAsyncMode(false);

   g_ctx.Init(g_swingLeft, g_swingRight);
   g_ctx.Refresh(true);
   g_setup.Init();
   g_risk.Init();
   g_trail.Init();
   g_trade.Init();

   string suffix = _Symbol + "_" + TFToStr(tf) + "_" + IntegerToString(g_magic);

   if(InpShowCanvas)
   {
      g_visual.SetColors(ClrBg, ClrPrimary, ClrBull, ClrBear, ClrNeutral, ClrAccent);
      if(!g_visual.Init(InpCanvasX, InpCanvasY, InpCanvasW, InpCanvasH,
                        InpFontSize, suffix))
         Print("[TrendFriend] Aviso: Canvas não criado. EA segue sem HUD.");
   }

   g_chart.Init(suffix);

   int htfBiasInit = 0;
   if(InpUseHTFFilter)
      htfBiasInit = GetHTFBias(InpHTF, InpHTFLookback, InpHTFSwingRadius);

   PrintFormat("[TrendFriend] Init OK | Sym=%s | TF=%s | Magic=%I64d | "
               "Swings=%d/%d | StopPts=[%d..%d] | Lote=%.2f | "
               "Trail=%.2f$ (ratio=%.2f pow=%.2f) | MinScore=%d | "
               "HTF=%s bias=%d | RequireBOS=%s",
               _Symbol, EnumToString(tf), g_magic,
               g_swingLeft, g_swingRight, g_minStopPts, g_maxStopPts, InpLotSize,
               InpTrailActivateUSD, PT_TRAIL_INITIAL_RATIO, PT_TRAIL_EXPONENT,
               InpMinTrendScore,
               (InpUseHTFFilter ? TFToStr(InpHTF) : "OFF"), htfBiasInit,
               (InpRequireBOS ? "ON" : "OFF"));

   SContext c0 = g_ctx.Get();
   SSignal  s0 = g_setup.Detect();
   if(g_visual.IsOk()) g_visual.Render(c0, s0, _Symbol, TFToStr(tf));
   g_chart.Render(c0, s0);
   ChartRedraw();

   return INIT_SUCCEEDED;
}

//==================================================================
// DEINIT
//==================================================================
void OnDeinit(const int reason)
{
   g_visual.Destroy();
   g_chart.Destroy();
   ChartRedraw();
   PrintFormat("[TrendFriend] Deinit | reason=%d", reason);
}

//==================================================================
// TICK
//==================================================================
void OnTick()
{
   g_risk.Update();

   if(InpUseTrail)
      g_trail.Manage();

   if(g_ctx.Refresh(false))
   {
      SContext c   = g_ctx.Get();
      SSignal  sig = g_setup.Detect();

      if(sig.valid)
      {
         if(g_risk.CanOpen())
         {
            string tag =
               (sig.type == SETUP_PULLBACK)   ? "PULLBACK"   :
               (sig.type == SETUP_BOS_RETEST) ? "BOS-RETEST" :
               (sig.type == SETUP_SWEEP_REV)  ? "SWEEP-REV"  : "SETUP";
            g_trade.Open(sig, tag);
         }
         else
         {
            PrintFormat("[SINAL] %s dir=%+d | BLOQUEADO: %s",
                        (sig.type == SETUP_PULLBACK   ? "PULLBACK"
                       : sig.type == SETUP_BOS_RETEST ? "BOS+RETEST"
                       : sig.type == SETUP_SWEEP_REV  ? "SWEEP+REV" : "?"),
                        sig.dir, g_risk.BlockReason());
         }
      }
      else if(InpVerboseLog)
      {
         int htfBias = 0;
         if(InpUseHTFFilter)
            htfBias = GetHTFBias(InpHTF, InpHTFLookback, InpHTFSwingRadius);
         PrintFormat("[TrendFriend] Regime=%s Score=%d HTF=%s(%d) | Sem sinal: %s | "
                     "P&L=$%.2f Trades=%d/%d",
                     RegimeStr(c.regime), c.trendScore,
                     TFToStr(InpHTF), htfBias, sig.reason,
                     g_risk.DailyPnL(), g_risk.TradesToday(), InpMaxTradesPerDay);
      }

      if(g_visual.IsOk())
         g_visual.Render(c, sig, _Symbol, TFToStr((ENUM_TIMEFRAMES)Period()));
      g_chart.Render(c, sig);
      ChartRedraw();
   }
}

//==================================================================
// CHART EVENT
//==================================================================
void OnChartEvent(const int id, const long &lparam,
                  const double &dparam, const string &sparam)
{
   if(id == CHARTEVENT_CHART_CHANGE)
   {
      if(g_visual.IsOk())
         g_visual.Repaint(_Symbol, TFToStr((ENUM_TIMEFRAMES)Period()));
      ChartRedraw();
   }
}
//+------------------------------------------------------------------+