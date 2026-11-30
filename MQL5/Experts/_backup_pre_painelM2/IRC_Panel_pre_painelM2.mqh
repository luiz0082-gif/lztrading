//+------------------------------------------------------------------+
//| IRC_Panel.mqh - HUD informativo (Comment), sem botoes de ordem    |
//| Atualizado pelo timer e no maximo a cada 250 ms (tempo local).    |
//+------------------------------------------------------------------+
#ifndef IRC_PANEL_MQH
#define IRC_PANEL_MQH

#include "IRC_StateMachine.mqh"

ulong g_pnLastMs = 0;

string PN_Position()
  {
   if(g_leg.leg == LEG_NONE || g_leg.ticket == 0)
     {
      if(g_state == ST_FADE_ENTRY_PENDING || g_state == ST_CONTINUATION_ENTRY_PENDING) return "ENVIANDO";
      return "FLAT";
     }
   return (g_leg.leg == LEG_FADE ? "FADE " : "CONT ") + (g_leg.dir > 0 ? "BUY" : "SELL") + (g_leg.recovered ? " (recuperada)" : "");
  }

void PN_Update(const bool force)
  {
   if(!InpPanelEnabled) return;
   if(g_isTester && !MQLInfoInteger(MQL_VISUAL_MODE)) return;
   ulong ms = GetTickCount64();
   if(!force && ms - g_pnLastMs < 250) return;
   g_pnLastMs = ms;
   string s = "IRC HFT " + IRC_ASSET + " v" + IRC_VERSION + "  |  " + _Symbol + "  |  magic " + IntegerToString((long)InpMagic) + "\n";
   s += "Estado: " + IRC_StName(g_state) + "  |  Negociacao: " + EX_TradeModeLabel() + "\n";
   s += (InpUseStopLoss ? "SL ON (" + IntegerToString(InpStopLossTicks) + " ticks)" : "SL OFF  -  sem stop: perda adversa SEM limite automatico")
        + (InpUseVirtualStop ? "  |  corte virtual " + IntegerToString(InpVirtualStopTicks) + " ticks" : "")
        + (InpUseMaxHoldExit ? "  |  tempo max " + IntegerToString(InpMaxHoldMs / 1000) + " s" : "") + "\n";
   s += "Feed: " + TL_FeedName() + (g_backlog ? " BACKLOG" : "") + "  |  serie " + TL_SerName() + "  |  atraso " + IRC_L(g_backlogMs) + " ms  |  spread " + IRC_D(IRC_SpreadTicks(), 1) + " ticks\n";
   s += "Impulso: " + (g_ep.active ? g_ep.id + (g_ep.dir > 0 ? " ALTA" : " BAIXA") : "-") + "  |  desloc " + IRC_D(g_snap.disp, 1) + "  vel " + IRC_D(g_snap.vel, 1) + " t/s  rel " + IRC_D(g_snap.relVel, 1) + "  base " + IRC_D(MM_Baseline(), 2) + "\n";
   s += "Exaustao: pausa " + IRC_L(g_snap.pauseMs) + " ms  retracao " + IRC_D(g_snap.retr, 1) + "  contra " + IRC_D(g_snap.cratio, 2) + "  vel contra " + IRC_D(g_snap.cvel, 1) + "\n";
   double fav = (g_leg.ticket != 0 ? PM_FavTicks() : 0.0);
   s += "Posicao: " + PN_Position() + "  |  lucro " + IRC_D(fav, 1) + "  MFE " + IRC_D(g_leg.mfe, 1) + "  devolucao " + IRC_D(g_leg.mfe - fav, 1) + " ticks" + (g_leg.armed ? "  [armada]" : "") + "\n";
   s += "Dia: realizado R$ " + IRC_D(g_dayRealized, 2) + "  |  limite " + (InpUseDailyLossLimit ? "R$ " + IRC_D(InpDailyLossMoney, 0) : "OFF") + (g_dayLimitHit ? "  ATINGIDO" : "") + "\n";
   s += "Sessao: impulsos " + IRC_L(g_stImpulses) + "  sinais fade " + IRC_L(g_stFadeSignals) + "  fade " + IRC_L(g_stFade) + "  cont " + IRC_L(g_stCont) + "  ganhos " + IRC_L(g_stWin) + "  perdas " + IRC_L(g_stLoss) + "  liq.est R$ " + IRC_D(g_stNetEst, 2) + "\n";
   s += "Ultimo bloqueio: " + g_lastBlock + "  |  ultima saida: " + g_lastExit + (g_conflict ? "  |  CONFLITO: " + g_conflictWhy : "");
   Comment(s);
  }

#endif
