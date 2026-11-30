//+------------------------------------------------------------------+
//| IRC_MarketMetrics.mqh - deslocamento, caminho, eficiencia,        |
//| velocidade, pressao direcional e baseline robusto (mediana).      |
//| Tudo em ticks negociaveis do simbolo.                             |
//+------------------------------------------------------------------+
#ifndef IRC_MARKETMETRICS_MQH
#define IRC_MARKETMETRICS_MQH

#include "IRC_TickCursor.mqh"

double g_base[IRC_BASE_MAX];
int    g_baseN = 0, g_baseHead = -1;
long   g_baseEnd = 0;

void MM_WinReset(SIrcWin &w)
  {
   w.disp = 0; w.path = 0; w.eff = 0; w.vel = 0; w.svel = 0; w.relVel = 0;
   w.changes = 0; w.up = 0; w.down = 0; w.elapsed = 0; w.pStart = 0;
  }

//--- metricas da janela de D ms terminando no ponto mais novo
bool MM_Window(const long D, SIrcWin &w)
  {
   MM_WinReset(w);
   if(g_rCnt < 2 || g_ts <= 0.0) return false;
   long   now  = RB_Msc(0);
   double pNow = RB_Px(0);
   int k = 0;                                   // ponto mais antigo dentro da janela
   while(k + 1 < g_rCnt && now - RB_Msc(k + 1) <= D) k++;
   int ref = (k + 1 < g_rCnt ? k + 1 : k);      // preco vigente no inicio da janela
   if(ref == 0) return false;
   double path = 0.0;
   for(int i = 0; i < ref; i++)
     {
      double d = RB_Px(i) - RB_Px(i + 1);
      if(MathAbs(d) > IRC_EPS)
        {
         path += MathAbs(d);
         w.changes++;
         if(d > 0) w.up++; else w.down++;
        }
     }
   long el = now - RB_Msc(ref);
   if(el > D)  el = D;
   if(el < 50) el = 50;
   w.pStart  = RB_Px(ref);
   w.disp    = (pNow - w.pStart) / g_ts;
   w.path    = path / g_ts;
   w.eff     = (w.path > IRC_EPS ? MathAbs(w.disp) / w.path : 0.0);
   w.elapsed = el;
   w.svel    = w.disp / (el / 1000.0);
   w.vel     = MathAbs(w.svel);
   return true;
  }

//--- alteracoes desde fromMsc: a favor de d e contra d
void MM_SinceMsc(const long fromMsc, const int d, int &withN, int &counterN)
  {
   withN = 0; counterN = 0;
   for(int i = 0; i + 1 < g_rCnt; i++)
     {
      if(RB_Msc(i + 1) < fromMsc) break;
      double dd = (RB_Px(i) - RB_Px(i + 1)) * d;
      if(dd > IRC_EPS) withN++;
      else if(dd < -IRC_EPS) counterN++;
     }
  }

//--- extremo da janela no sentido d (preco e horario)
void MM_ExtremeInWindow(const long D, const int d, double &px, long &msc)
  {
   long now = RB_Msc(0);
   px = RB_Px(0); msc = now;
   for(int i = 0; i < g_rCnt; i++)
     {
      if(now - RB_Msc(i) > D) break;
      double p = RB_Px(i);
      if((d > 0 && p > px + IRC_EPS) || (d < 0 && p < px - IRC_EPS)) { px = p; msc = RB_Msc(i); }
     }
  }

//--- inicio do impulso: extremo oposto dentro da janela
double MM_StartInWindow(const long D, const int d)
  {
   long now = RB_Msc(0);
   double px = RB_Px(0);
   for(int i = 0; i < g_rCnt; i++)
     {
      if(now - RB_Msc(i) > D) { px = (d > 0 ? MathMin(px, RB_Px(i)) : MathMax(px, RB_Px(i))); break; }
      double p = RB_Px(i);
      if((d > 0 && p < px) || (d < 0 && p > px)) px = p;
     }
   return px;
  }

//--- baseline robusto: mediana de amostras por bloco de ImpulseWindowMs
int MM_BaseK()
  {
   int k = InpImpulseBaselineWindowMs / MathMax(1, InpImpulseWindowMs);
   if(k < 3) k = 3;
   if(k > IRC_BASE_MAX) k = IRC_BASE_MAX;
   return k;
  }

void MM_BasePush(const double v)
  {
   g_baseHead = (g_baseHead + 1) % IRC_BASE_MAX;
   g_base[g_baseHead] = v;
   if(g_baseN < IRC_BASE_MAX) g_baseN++;
  }

double MM_Baseline()
  {
   int k = MathMin(MM_BaseK(), g_baseN);
   if(k <= 0) return 0.0;
   double a[];
   ArrayResize(a, k);
   for(int i = 0; i < k; i++)
     {
      int idx = g_baseHead - i;
      if(idx < 0) idx += IRC_BASE_MAX;
      a[i] = g_base[idx];
     }
   ArraySort(a);
   if(k % 2 == 1) return a[k / 2];
   return 0.5 * (a[k / 2 - 1] + a[k / 2]);
  }

bool MM_BaselineReady() { return g_baseN >= MM_BaseK(); }

double MM_RelVel(const double vel)
  {
   return vel / MathMax(MM_Baseline(), MathMax(InpMinBaselineVelocity, IRC_EPS));
  }

// chamado a cada ponto novo da serie
void MM_OnPoint()
  {
   long now = RB_Msc(0);
   long D = InpImpulseWindowMs;
   if(D <= 0) return;
   if(g_baseEnd == 0) { g_baseEnd = now + D; return; }
   if(now < g_baseEnd) return;
   long skipped = (now - g_baseEnd) / D;      // blocos sem ticks = velocidade zero
   int  k = MM_BaseK();
   for(long j = 0; j < skipped && j < k; j++) MM_BasePush(0.0);
   SIrcWin w;
   double s = 0.0;
   if(MM_Window(D, w)) s = MathAbs(w.disp) / (D / 1000.0);
   double med = MM_Baseline();
   if(med > 0.0 && s > 3.0 * med) s = 3.0 * med;   // um pico nao contamina a referencia
   MM_BasePush(s);
   g_baseEnd = now + D;
  }

#endif
