//+------------------------------------------------------------------+
//| IRC_ContinuationDetector.mqh - microestrutura causal da correcao  |
//| Impulso de alta (inverter para baixa):                            |
//|  1. pullback = menor preco da correcao                            |
//|  2. reacao >= PivotConfirmation confirma o fundo                  |
//|  3. reaction = maxima da reacao; recuo >= MicroRetracement        |
//|     congela trigger = reaction                                    |
//|  4. rompimento >= Breakout acima do trigger + velocidade e        |
//|     pressao a favor = retomada confirmada                         |
//| Novo fundo abaixo do pullback reinicia a estrutura. Nada usa      |
//| informacao futura: cada fase so muda com ticks ja ocorridos.      |
//+------------------------------------------------------------------+
#ifndef IRC_CONTINUATIONDETECTOR_MQH
#define IRC_CONTINUATIONDETECTOR_MQH

#include "IRC_ExhaustionDetector.mqh"

void CD_Init()
  {
   g_ep.cphase = CP_PULLBACK;
   g_ep.pullback = RB_Px(0);
   g_ep.reaction = 0.0;
   g_ep.trigger = 0.0;
   g_ep.contInvalid = false;
  }

void CD_Update()
  {
   if(g_ep.cphase == CP_OFF || g_ep.contInvalid) return;
   double px = RB_Px(0);
   int    d  = g_ep.dir;
   // correcao grande demais invalida a retomada do impulso
   double imp = (g_ep.extreme - g_ep.startPrice) * d;
   if(imp > 0.0)
     {
      double corr = (g_ep.extreme - px) * d;
      if(corr >= InpContinuationInvalidRetraceFrac * imp)
        {
         g_ep.contInvalid = true;
         g_ep.cphase = CP_OFF;
         TL_Ev("CONT_STRUCTURE", "CONT_STRUCTURE_INVALID", false, StringFormat("correcao=%.1f impulso=%.1f ticks", corr / g_ts, imp / g_ts));
         return;
        }
     }
   // correcao se estende: novo fundo/topo reinicia a estrutura
   if((d > 0 && px < g_ep.pullback - IRC_EPS) || (d < 0 && px > g_ep.pullback + IRC_EPS))
     {
      g_ep.pullback = px;
      if(g_ep.cphase != CP_PULLBACK) TL_Ev("CONT_STRUCTURE", "STRUCTURE_RESET", false, "");
      g_ep.cphase = CP_PULLBACK;
      g_ep.reaction = 0.0;
      g_ep.trigger = 0.0;
      return;
     }
   switch(g_ep.cphase)
     {
      case CP_PULLBACK:
         if((px - g_ep.pullback) * d / g_ts >= InpPivotConfirmationTicks - IRC_EPS)
           {
            g_ep.cphase = CP_REACTION;
            g_ep.reaction = px;
            TL_Ev("CONT_STRUCTURE", "PIVOT_CONFIRMED", false, StringFormat("pullback=%s", DoubleToString(g_ep.pullback, g_digits + 1)));
           }
         break;
      case CP_REACTION:
         if((px - g_ep.reaction) * d > IRC_EPS) g_ep.reaction = px;
         else if((g_ep.reaction - px) * d / g_ts >= InpContinuationMicroRetracementTicks - IRC_EPS)
           {
            g_ep.trigger = g_ep.reaction;
            g_ep.cphase = CP_ARMED;
            TL_Ev("CONT_STRUCTURE", "TRIGGER_FROZEN", false, StringFormat("trigger=%s", DoubleToString(g_ep.trigger, g_digits + 1)));
           }
         break;
      case CP_ARMED:
        {
         double beyond = (px - g_ep.trigger) * d / g_ts;
         if(beyond > InpContinuationBreakoutTicks + InpContinuationMaxChaseTicks)
           {
            // rompeu sem confirmar e ja esta longe: nao persegue, refaz a referencia
            g_ep.cphase = CP_REACTION;
            g_ep.reaction = px;
            g_ep.trigger = 0.0;
            TL_Ev("CONT_STRUCTURE", "NO_CHASE_REFERENCE_RESET", false, "");
           }
        }
        break;
     }
  }

bool CD_Confirmed(string &why)
  {
   why = "CONTINUATION_NOT_CONFIRMED";
   if(g_ep.cphase != CP_ARMED || g_ep.contInvalid) return false;
   int d = g_ep.dir;
   double px = RB_Px(0);
   if((px - g_ep.trigger) * d / g_ts < InpContinuationBreakoutTicks - IRC_EPS) return false;
   SIrcWin w;
   if(!MM_Window(InpCounterWindowMs, w)) return false;
   double sv = w.svel * d;
   g_snap.vel = w.vel; g_snap.disp = w.disp;
   if(sv < InpContinuationMinVelocityTicksPerSecond) { why = "CONT_LOW_VELOCITY"; return false; }
   int tot = w.up + w.down;
   double pr = (tot > 0 ? (double)(d > 0 ? w.up : w.down) / (double)tot : 0.0);
   g_snap.cratio = pr;
   if(pr < InpContinuationMinPressure) { why = "CONT_LOW_PRESSURE"; return false; }
   why = "";
   return true;
  }

#endif
