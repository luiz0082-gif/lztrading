//+------------------------------------------------------------------+
//| IRC_Panel.mqh - painel LZ MODELO 2 (quadros) via LZPanelM2Host    |
//| Pausa: so bloqueia NOVAS entradas (g_uiPaused -> EX_Gate).        |
//| Fechar tudo: usa o fechamento da propria maquina de estados       |
//| (EX_RequestClose) e pausa. Sem controle de Stop Loss no painel.   |
//+------------------------------------------------------------------+
#ifndef IRC_PANEL_MQH
#define IRC_PANEL_MQH

#include "IRC_StateMachine.mqh"
#include <LZ/LZPanelM2Host.mqh>

ulong     g_pnLastMs = 0;
CLZM2Host g_ui;
bool      g_uiReady = false;

string PN_GvKey() { return "IRC_UIPAUSE_" + _Symbol + "_" + IntegerToString((long)InpMagic); }

string PN_Position()
  {
   if(g_leg.leg == LEG_NONE || g_leg.ticket == 0)
     {
      if(g_state == ST_FADE_ENTRY_PENDING || g_state == ST_CONTINUATION_ENTRY_PENDING) return "ENVIANDO";
      return "FLAT";
     }
   return (g_leg.leg == LEG_FADE ? "FADE " : "CONT ") + (g_leg.dir > 0 ? "BUY" : "SELL") + (g_leg.recovered ? " (rec.)" : "");
  }

//--- rotulos em portugues para o painel (telemetria/CSV continuam com IRC_StName)
string PN_StatePt(const int st)
  {
   switch(st)
     {
      case ST_BOOT:                       return "INICIANDO";
      case ST_WARMUP:                     return "AQUECENDO";
      case ST_IDLE:                       return "AGUARDANDO";
      case ST_IMPULSE_TRACKING:           return "IMPULSO";
      case ST_EXHAUSTION_WAIT:            return "EXAUSTAO";
      case ST_FADE_ENTRY_PENDING:         return "ENVIANDO FADE";
      case ST_FADE_MANAGEMENT:            return "FADE ABERTO";
      case ST_FADE_EXIT_PENDING:          return "FECHANDO";
      case ST_CONTINUATION_SCAN:          return "BUSCA CONT.";
      case ST_CONTINUATION_ENTRY_PENDING: return "ENVIANDO CONT.";
      case ST_CONTINUATION_MANAGEMENT:    return "CONT. ABERTA";
      case ST_CONTINUATION_EXIT_PENDING:  return "FECHANDO";
      case ST_COOLDOWN:                   return "PAUSA CURTA";
      case ST_FEED_RECOVERY:              return "RECUPERANDO";
      case ST_RECOVERY_REQUIRED:          return "RECUPERAR";
      case ST_OWNERSHIP_CONFLICT:         return "CONFLITO";
      case ST_DISABLED:                   return "DESATIVADO";
     }
   return "?";
  }

string PN_FeedPt()
  {
   string f = TL_FeedName();
   if(f == "OK") return "OK";
   if(f == "WARMUP") return "AQUECENDO";
   if(f == "STALE") return "PARADO";
   if(f == "BACKLOG") return "ATRASADO";
   return f;
  }

bool PN_Active() { return InpPanelEnabled && !(g_isTester && !MQLInfoInteger(MQL_VISUAL_MODE)); }

void PN_Destroy()
  {
   if(g_uiReady) { g_ui.Destroy(); g_uiReady = false; }
  }

void PN_Update(const bool force)
  {
   if(!PN_Active()) return;
   ulong ms = GetTickCount64();
   if(!force && ms - g_pnLastMs < 250) return;
   g_pnLastMs = ms;
   if(!g_uiReady)
     {
      g_uiPaused = GlobalVariableCheck(PN_GvKey()) && GlobalVariableGet(PN_GvKey()) > 0.5;
      g_ui.SetExternalControl(true);
      g_ui.Init("IRC HFT " + IRC_FILEKEY, "v" + IRC_VERSION, (long)InpMagic, (long)InpMagic, (int)SP_DeviationPoints());
      g_uiReady = true;
     }

   //--- estado
   color sc = LZM1_PROFIT;
   string lbl = PN_StatePt(g_state);
   if(g_uiPaused)                     { lbl = "PAUSADO";  sc = LZM1_WARN; }
   else if(g_state == ST_DISABLED || g_state == ST_OWNERSHIP_CONFLICT) sc = LZM1_LOSS;
   else if(SM_InPosition())           sc = C'125,145,255';
   else if(g_state == ST_BOOT || g_state == ST_WARMUP || g_state == ST_COOLDOWN) sc = LZM1_WARN;
   string why = (g_uiPaused ? "Pausa do usuario | novas entradas bloqueadas" : "Bloqueio: " + (g_lastBlock == "" ? "-" : g_lastBlock))
                + (g_conflict ? " | CONFLITO: " + g_conflictWhy : "");
   g_ui.SetPaused(g_uiPaused);
   g_ui.SetState(lbl, sc, why);

   //--- modulo
   double fav = (g_leg.ticket != 0 ? PM_FavTicks() : 0.0);
   g_ui.BeginModule("IMPULSE REVERSAL & CONTINUATION");
   g_ui.Row("Negociacao", EX_TradeModeLabel(), InpEnableTrading ? LZM1_TEXT : LZM1_WARN);
   g_ui.Row("Feed", PN_FeedPt() + (g_backlog ? " (atrasado)" : ""), g_backlog ? LZM1_WARN : LZM1_TEXT);
   g_ui.Row("Spread", IRC_D(IRC_SpreadTicks(), 1) + " ticks");
   g_ui.Row("Impulso", g_ep.active ? (g_ep.dir > 0 ? "ALTA " : "BAIXA ") + IRC_D(g_snap.disp, 1) + " tk" : "-", g_ep.active ? LZM1_TEXT : LZM1_MUTED);
   g_ui.Row("Posicao", PN_Position(), g_leg.ticket != 0 ? LZM1_WARN : LZM1_MUTED);
   g_ui.Row("Lucro | MFE", g_leg.ticket != 0 ? IRC_D(fav, 1) + " | " + IRC_D(g_leg.mfe, 1) + " tk" : "-");
#ifdef IRC_ALAV
   g_ui.Row("Alavancagem", StringSubstr(EnumToString(InpLevMode), 8) + " | prox " + IRC_D(LV_Lots(1), 0) + " ctr (teto " + IRC_D(InpLevMaxContracts, 0) + ")", LZM1_WARN);
#endif
   g_ui.Row("Stop loss", InpUseStopLoss ? "LIGADO" : (InpUseVirtualStop ? "corte virtual" : "SEM SL"), InpUseStopLoss ? LZM1_TEXT : LZM1_WARN);
   g_ui.Row("Limite diario", InpUseDailyLossLimit ? "R$ " + IRC_D(InpDailyLossMoney, 0) + (g_dayLimitHit ? " ATINGIDO" : "") : "OFF", g_dayLimitHit ? LZM1_LOSS : LZM1_TEXT);
   g_ui.Refresh();
  }

//--- OnChartEvent
void PN_Chart(const int id, const string &sparam)
  {
   if(!g_uiReady) return;
   ENUM_LZM1_ACTION a = g_ui.Handle(id, sparam);
   if(a == LZM1_ACT_PAUSE_TOGGLE)
     {
      g_uiPaused = !g_uiPaused;
      GlobalVariableSet(PN_GvKey(), g_uiPaused ? 1.0 : 0.0);
      TL_Ev("UI", g_uiPaused ? "PAUSE" : "RESUME", false, "botao do painel");
      PrintFormat("IRC | UI | %s", g_uiPaused ? "pausado pelo painel" : "retomado pelo painel");
     }
   else if(a == LZM1_ACT_CLOSE_ALL)
     {
      g_uiPaused = true;
      GlobalVariableSet(PN_GvKey(), 1.0);
      TL_Ev("UI", "CLOSE_ALL", false, "confirmado no painel; EA pausado");
      PrintFormat("IRC | UI | FECHAR TUDO confirmado | posicao=%s", g_leg.ticket != 0 ? "sim" : "nao");
      if(g_leg.ticket != 0) EX_RequestClose("PANEL_CLOSE_ALL");
     }
   else if(a == LZM1_ACT_NONE) return;
   PN_Update(true);
  }

#endif
