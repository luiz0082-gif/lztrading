//+------------------------------------------------------------------+
//| IRC_ImpulseDetector.mqh - deslocamento anormal em janela curta    |
//| Criterios (todos): deslocamento, velocidade, caminho, eficiencia, |
//| alteracoes validas e (opcional) velocidade relativa ao baseline.  |
//| Spread, feed e teto de noticia sao checados pela maquina.         |
//+------------------------------------------------------------------+
#ifndef IRC_IMPULSEDETECTOR_MQH
#define IRC_IMPULSEDETECTOR_MQH

#include "IRC_MarketMetrics.mqh"

// true = impulso qualificado. why != "" = candidato rejeitado (deslocamento atingido, outro criterio falhou)
bool ID_Detect(int &dir, SIrcWin &w, string &why)
  {
   why = "";
   dir = 0;
   if(!MM_Window(InpImpulseWindowMs, w)) return false;
   double ad = MathAbs(w.disp);
   if(ad < InpMinImpulseDisplacementTicks) return false;      // nada de especial: nao registra
   dir = (w.disp > 0 ? 1 : -1);
   w.relVel = MM_RelVel(w.vel);
   if(w.path < InpMinImpulsePathTicks)                          why = "INSUFFICIENT_PATH";
   else if(w.vel < InpMinImpulseVelocityTicksPerSecond)         why = "INSUFFICIENT_VELOCITY";
   else if(w.eff < InpMinDirectionalEfficiency)                 why = "LOW_DIRECTIONAL_EFFICIENCY";
   else if(w.changes < InpMinImpulseTickCount)                  why = "INSUFFICIENT_TICKS";
   else if(InpUseRelativeVelocity && w.relVel < InpMinRelativeVelocity) why = "INSUFFICIENT_RELATIVE_VELOCITY";
   return (why == "");
  }

void ID_Snap(const SIrcWin &w)
  {
   g_snap.disp = w.disp; g_snap.path = w.path; g_snap.vel = w.vel; g_snap.relVel = w.relVel; g_snap.eff = w.eff;
  }

#endif
