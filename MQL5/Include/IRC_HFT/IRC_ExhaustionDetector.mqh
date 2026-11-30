//+------------------------------------------------------------------+
//| IRC_ExhaustionDetector.mqh - pausa + retracao + pressao contraria |
//| Nunca entra no primeiro tick contrario: exige pausa minima,       |
//| retracao, proporcao e quantidade de alteracoes contrarias e       |
//| velocidade contraria (ou sequencia equivalente de eventos).       |
//+------------------------------------------------------------------+
#ifndef IRC_EXHAUSTIONDETECTOR_MQH
#define IRC_EXHAUSTIONDETECTOR_MQH

#include "IRC_ImpulseDetector.mqh"

// 1 = sinal Fade; 0 = aguardando; -1 = cancelar (why)
int ED_Evaluate(string &why)
  {
   why = "";
   long   now = RB_Msc(0);
   double px  = RB_Px(0);
   int    d   = g_ep.dir;
   long   since = now - g_ep.extremeMsc;
   double retr  = (g_ep.extreme - px) * d / g_ts;
   if(retr < 0.0) retr = 0.0;
   int withN = 0, cnt = 0;
   MM_SinceMsc(g_ep.extremeMsc, d, withN, cnt);
   double ratio = (withN + cnt > 0 ? (double)cnt / (double)(withN + cnt) : 0.0);
   SIrcWin w;
   double cvel = 0.0;
   if(MM_Window(InpCounterWindowMs, w)) cvel = -d * w.svel;
   g_snap.pauseMs = since; g_snap.retr = retr; g_snap.cratio = ratio; g_snap.cvel = cvel;

   if(since > InpPauseMaxMs)
     {
      why = (retr < InpMinRetracementTicks ? "PAUSE_TIMEOUT" : "NO_EXHAUSTION_CONFIRMATION");
      return -1;
     }
   if(since < InpPauseMinMs)                 return 0;
   if(retr < InpMinRetracementTicks)         return 0;
   if(ratio < InpMinCounterRatio)            return 0;
   if(cnt < InpMinCounterEvents)             return 0;
   bool velOk = (cvel >= InpMinCounterVelocityTicksPerSecond) || (cnt >= 2 * InpMinCounterEvents);
   if(!velOk)                                return 0;
   if(InpUseBookFilter)
     {
      if(!BK_Fresh()) return 0;
      int fadeDir = -d;
      if(fadeDir > 0 && g_bookImb < InpBookMinImbalance)  return 0;
      if(fadeDir < 0 && g_bookImb > -InpBookMinImbalance) return 0;
     }
   return 1;
  }

#endif
