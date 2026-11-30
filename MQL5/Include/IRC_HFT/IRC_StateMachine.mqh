//+------------------------------------------------------------------+
//| IRC_StateMachine.mqh - transicoes do episodio, reconciliacao,     |
//| fechamento de perna, limite diario e recuperacao.                 |
//| Invariantes: 1 posicao por simbolo/instancia; nada novo com       |
//| requisicao pendente; no maximo 1 Fade + 1 Continuation por        |
//| impulso; saida so conclui com a posicao zerada no terminal.       |
//+------------------------------------------------------------------+
#ifndef IRC_STATEMACHINE_MQH
#define IRC_STATEMACHINE_MQH

#include "IRC_Persistence.mqh"
#include "IRC_TickRecorder.mqh"

void SM_Set(const int to, const string reason)
  {
   if(to == g_state) return;
   int from = g_state;
   g_state = to;
   TL_Event("STATE", reason, from, to, false, "");
   g_psDirty = true;
  }

void SM_EndEpisode(const string reason)
  {
   if(g_ep.active) TL_Ev("EPISODE_END", reason, false, StringFormat("trades=%d", g_ep.trades));
   g_ep.active = false;
   g_ep.cphase = CP_OFF;
   g_cooldownUntil = IRC_NowMsc() + InpCooldownMs;
   SM_Set(ST_COOLDOWN, reason);
   PS_ClearLeg();
  }

bool SM_InPosition()
  {
   return (g_state == ST_FADE_ENTRY_PENDING || g_state == ST_FADE_MANAGEMENT || g_state == ST_FADE_EXIT_PENDING ||
           g_state == ST_CONTINUATION_ENTRY_PENDING || g_state == ST_CONTINUATION_MANAGEMENT || g_state == ST_CONTINUATION_EXIT_PENDING);
  }

//--- limite diario (realizado + aberto)
void DL_DayRoll()
  {
   int k = TC_DayKey(g_tickMsc);
   if(k == g_dayKey) return;
   g_dayKey = k;
   g_dayLimitHit = false;
   g_dayEpisodes = 0;
   g_dayRealized = DL_RealizedToday();
   LV_DayRoll(k);
   TL_Ev("NEW_DAY", IntegerToString(k), false, "realizado=" + IRC_D(g_dayRealized, 2));
  }

void DL_Check()
  {
   if(!InpUseDailyLossLimit) return;
   double tot = g_dayRealized + (InpIncludeFloating ? PM_FloatingMoney() : 0.0);
   if(tot > -MathAbs(InpDailyLossMoney)) return;
   if(!g_dayLimitHit)
     {
      g_dayLimitHit = true;
      TL_Ev("RISK", "DAILY_LOSS_LIMIT", false, StringFormat("realizado=%.2f aberto=%.2f limite=%.2f", g_dayRealized, tot - g_dayRealized, InpDailyLossMoney));
      PrintFormat("IRC | LIMITE DIARIO atingido: %.2f (limite %.2f). Novas entradas bloqueadas ate o proximo pregao.", tot, InpDailyLossMoney);
     }
   if(InpDailyLossClosePosition && (g_state == ST_FADE_MANAGEMENT || g_state == ST_CONTINUATION_MANAGEMENT))
      EX_RequestClose("DAILY_LOSS_LIMIT");
  }

//--- adota uma posicao propria encontrada sem perna ativa
void SM_Adopt(const ulong tk, const ulong id, const double pr, const double vol, const int dr, const bool recovered, const string why)
  {
   string cm = "";
   if(PositionSelectByTicket(tk)) cm = PositionGetString(POSITION_COMMENT);
   int leg = (StringFind(cm, "IRC C") == 0 ? LEG_CONT : LEG_FADE);
   IRC_LegReset();
   g_leg.leg = leg; g_leg.dir = dr; g_leg.ticket = tk; g_leg.ident = id;
   g_leg.fillPrice = pr; g_leg.volFilled = vol; g_leg.volReq = vol; g_leg.reqPrice = pr; g_leg.decisionPrice = pr;
   long now = IRC_NowMsc();
   g_leg.fillMsc = now; g_leg.reqMsc = now; g_leg.decisionMsc = now; g_leg.mfeMsc = now;
   g_leg.recovered = recovered;
   g_tradeCounter++;
   g_leg.tradeId = g_tradeCounter;
   double fav = PM_FavTicks();
   g_leg.mfe = MathMax(0.0, fav);
   g_leg.mae = MathMax(0.0, -fav);
   g_leg.armed = (g_leg.mfe >= InpTrailActivationTicks);
   if(!g_ep.active)
     {
      IRC_EpReset();
      g_ep.id = "REC-" + IntegerToString((long)tk);
      g_ep.active = true;
      g_ep.dir = (leg == LEG_FADE ? -dr : dr);
     }
   g_ep.contAllowed = false;   // contexto incompleto: sem continuacao neste episodio
   g_ep.trades = MathMax(g_ep.trades, 1);
   if(leg == LEG_FADE) g_ep.fadeUsed = true; else g_ep.contUsed = true;
   TL_Ev("RECOVERY", why, false, StringFormat("ticket=%I64u %s %s preco=%s vol=%.2f comentario=%s recuperada=%s",
                                              tk, IRC_LegName(leg), dr > 0 ? "BUY" : "SELL", DoubleToString(pr, g_digits), vol, cm, recovered ? "S" : "N"));
   SM_Set(leg == LEG_FADE ? ST_FADE_MANAGEMENT : ST_CONTINUATION_MANAGEMENT, why);
   PS_Save();
   PS_WriteStateFile(why);
  }

//--- recuperacao de posicao propria (inicio ou posicao inesperada)
void SM_Recover(const ulong tk, const ulong id, const double pr, const double vol, const int dr, const bool atInit)
  {
   string cm = "";
   if(PositionSelectByTicket(tk)) cm = PositionGetString(POSITION_COMMENT);
   if(atInit && !g_isTester)
     {
      double ptk = PS_Get("tk", 0.0);
      double plg = PS_Get("lg", 0.0);
      if((ulong)ptk == tk && plg > 0.0)
        {
         IRC_EpReset();
         g_ep.id = "REC-" + IntegerToString((long)tk);
         g_ep.active = true;
         g_ep.dir = (int)PS_Get("ed", 0.0);
         g_ep.extreme = PS_Get("ex", 0.0);
         g_ep.startPrice = PS_Get("sp", 0.0);
         g_ep.trades = (int)PS_Get("tu", 1.0);
         SM_Adopt(tk, id, pr, vol, dr, false, "CONTEXT_RESTORED");
         g_leg.mfe = MathMax(g_leg.mfe, PS_Get("mf", 0.0));
         g_leg.mae = MathMax(g_leg.mae, PS_Get("ma", 0.0));
         g_leg.armed = (PS_Get("ar", 0.0) > 0.5 || g_leg.mfe >= InpTrailActivationTicks);
         return;
        }
     }
   // ordem propria desta sessao executada depois do timeout de confirmacao
   if(!atInit && StringFind(cm, "IRC ") == 0)
     {
      SM_Adopt(tk, id, pr, vol, dr, false, "LATE_FILL_ADOPTED");
      return;
     }
   if(InpAllowRecoveredPositionManagement)
     {
      SM_Adopt(tk, id, pr, vol, dr, true, "RECOVERED_MANAGED");
      return;
     }
   IRC_LegReset();
   SM_Set(ST_RECOVERY_REQUIRED, "CONTEXT_MISSING");
   TL_Ev("RECOVERY", "RECOVERY_REQUIRED", false, StringFormat("ticket=%I64u comentario=%s", tk, cm));
   Alert("IRC ", IRC_ASSET, ": posicao propria sem contexto (ticket ", IntegerToString((long)tk),
         "). Novas entradas bloqueadas; a posicao NAO foi fechada. Habilite InpAllowRecoveredPositionManagement ou feche manualmente.");
  }

//--- posicao encerrada: coleta resultado, grava trades.csv e decide o proximo passo
void SM_LegClosed(const string reasonIn)
  {
   long now = IRC_NowMsc();
   double inPx = 0, outPx = 0, profit = 0, comm = 0, outVol = 0;
   long outMsc = 0; int dreason = -1; string dcm = "";
   bool got = RC_DealInfo(g_leg.ident, inPx, outPx, outMsc, profit, comm, dreason, dcm, outVol);
   if(!got)
     {
      outPx = (g_leg.dir > 0 ? g_bid : g_ask);
      outMsc = now;
      profit = PM_FavTicks() * g_tvTick * g_leg.volFilled;
      comm = 0.0;
      TL_Ev("DEAL_INFO_MISSING", "HISTORY_UNAVAILABLE", false, StringFormat("identifier=%I64u: resultado estimado pelo preco atual", g_leg.ident));
     }
   string reason = reasonIn;
   if(dreason == DEAL_REASON_SL)           reason = "OPTIONAL_STOP_LOSS";
   else if(StringFind(dcm, "EOD") >= 0)    reason = "EOD_CLOSE";
   else if(reason == "")                   reason = "EXTERNAL_CLOSE";
   double fill = (g_leg.fillPrice > 0.0 ? g_leg.fillPrice : inPx);
   double vol  = (g_leg.volFilled > 0.0 ? g_leg.volFilled : outVol);
   double grossT = (g_leg.dir > 0 ? outPx - fill : fill - outPx) / g_ts;
   double commUsed = (comm != 0.0 ? comm : -CO_EstCommission(vol));
   double other = CO_Other(vol), slipC = CO_Slip(vol);
   double net = profit + commUsed - other - slipC;
   LV_OnClose(net, vol);
   double entSlip = (g_leg.reqPrice > 0.0 ? (g_leg.dir > 0 ? fill - g_leg.reqPrice : g_leg.reqPrice - fill) / g_ts : 0.0);
   double exSlip  = (g_leg.exitReqPrice > 0.0 ? (g_leg.dir > 0 ? g_leg.exitReqPrice - outPx : outPx - g_leg.exitReqPrice) / g_ts : 0.0);
   double exitSpread = (g_leg.exitReqPrice > 0.0 ? g_leg.exitSpread : IRC_SpreadTicks());
   long hold = (outMsc > 0 && g_leg.fillMsc > 0 ? outMsc - g_leg.fillMsc : now - g_leg.fillMsc);

   string row = IRC_SCHEMA_TRD;
   row += ";" + IRC_L(g_leg.tradeId) + ";" + g_ep.id + ";" + IRC_LegName(g_leg.leg) + ";" + IRC_ASSET + ";" + _Symbol + ";" + IntegerToString((long)InpMagic);
   row += ";" + (g_leg.dir > 0 ? "BUY" : "SELL") + ";" + IRC_D(g_leg.volReq, 2) + ";" + IRC_D(vol, 2);
   row += ";" + TL_TimeMs(g_leg.reqMsc) + ";" + TL_TimeMs(g_leg.fillMsc);
   row += ";" + DoubleToString(g_leg.reqPrice, g_digits) + ";" + DoubleToString(fill, g_digits);
   row += ";" + TL_TimeMs(g_leg.exitReqMsc) + ";" + TL_TimeMs(outMsc);
   row += ";" + DoubleToString(g_leg.exitReqPrice, g_digits) + ";" + DoubleToString(outPx, g_digits);
   row += ";" + IRC_D(g_leg.spreadEntry, 2) + ";" + IRC_D(exitSpread, 2);
   row += ";" + IRC_D(entSlip, 2) + ";" + IRC_D(exSlip, 2);
   row += ";" + IRC_D(grossT, 2) + ";" + IRC_D(profit, 2) + ";" + IRC_D(comm, 2);
   row += ";" + IRC_D(other, 2) + ";" + IRC_D(slipC, 2) + ";" + IRC_D(net, 2);
   row += ";" + IRC_D(g_leg.mfe, 2) + ";" + IRC_D(g_leg.mae, 2) + ";" + IRC_L(hold) + ";" + reason;
   row += ";" + IntegerToString((long)g_leg.entryRetcode) + ";" + IntegerToString((long)g_leg.exitRetcode);
   row += ";" + (g_leg.recovered ? "1" : "0") + ";" + DoubleToString(g_leg.decisionPrice, g_digits + 1) + ";" + TL_TimeMs(g_leg.decisionMsc) + ";" + TL_SerName();
   TL_Trade(row);

   if(grossT > IRC_EPS) g_stWin++; else g_stLoss++;
   g_stNetEst += net;
   g_lastExit = reason;
   string det = StringFormat("%s %s entrada=%s saida=%s bruto=%.1f ticks R$%.2f liquido_est=R$%.2f mfe=%.1f mae=%.1f hold=%I64d ms",
                             IRC_LegName(g_leg.leg), g_leg.dir > 0 ? "BUY" : "SELL", DoubleToString(fill, g_digits), DoubleToString(outPx, g_digits),
                             grossT, profit, net, g_leg.mfe, g_leg.mae, hold);
   TL_Ev("POSITION_CLOSED", reason, false, det);
   PrintFormat("IRC | FECHADA ep=%s %s motivo=%s", g_ep.id, det, reason);

   int  leg = g_leg.leg;
   bool rec = g_leg.recovered;
   IRC_LegReset();
   g_dayRealized = DL_RealizedToday();
   PS_ClearLeg();
   PS_WriteStateFile("FECHAMENTO " + reason);
   if(InpUseDailyLossLimit && g_dayRealized <= -MathAbs(InpDailyLossMoney) && !g_dayLimitHit)
     {
      g_dayLimitHit = true;
      TL_Ev("RISK", "DAILY_LOSS_LIMIT", false, StringFormat("realizado=%.2f limite=%.2f", g_dayRealized, InpDailyLossMoney));
     }

   if(leg != LEG_FADE)
     {
      SM_EndEpisode(leg == LEG_CONT ? "CONTINUATION_CLOSED" : reason);
      return;
     }
   // Fade encerrado: decide se procura a continuacao
   g_ep.fadeGrossTicks = grossT;
   g_ep.fadeNetEst = net;
   g_ep.fadeCloseMsc = now;
   g_ep.fadeProfitable = (grossT > IRC_EPS);
   string no = "";
   if(!InpEnableContinuation)                                         no = "CONTINUATION_DISABLED";
   else if(!g_ep.active || !g_ep.contAllowed || rec)                  no = "CONTINUATION_NOT_ALLOWED";
   else if(g_ep.contUsed || g_ep.trades >= IRC_MAX_TRADES_PER_IMPULSE) no = "MAX_TRADES_PER_IMPULSE";
   else if(g_ep.contInvalid)                                          no = "CONT_STRUCTURE_INVALID";
   else if(reason != "MFE_GIVEBACK" && reason != "PROFIT_STALL" && reason != "COUNTER_PRESSURE") no = "FADE_EXIT_" + reason;
   else if(InpRequireProfitableFadeForContinuation && grossT <= IRC_EPS)  no = "FADE_NOT_PROFITABLE";
   else if(InpRequirePositiveEstimatedNetForContinuation && net <= 0.0)  no = "FADE_NET_NOT_POSITIVE";
   else if(g_dayLimitHit)                                             no = "DAILY_LOSS_LIMIT";
   if(no != "") { SM_EndEpisode(no); return; }
   g_ep.contDeadline = now + InpContinuationWindowMs;
   SM_Set(ST_CONTINUATION_SCAN, "FADE_CLOSED");
   string cw;
   if(g_backlogMs <= InpMaxSignalBacklogMs && CD_Confirmed(cw)) SM_TryCont();   // retomada ja pronta
  }

//--- entrada pendente: confirma pela posicao observada
void SM_ReconcileEntry(const bool has, const ulong tk, const ulong id, const double pr, const double vol, const int dr, const long tms, const long now)
  {
   if(has)
     {
      int oo = RC_OwnOrders();
      if(oo > 0 && now - g_leg.reqMsc < InpOrderTimeoutMs) return;      // preenchimento parcial em andamento
      if(oo > 0) RC_CancelOwnOrders("PARTIAL_FILL_TIMEOUT");
      if(dr != g_leg.dir)
        {
         g_conflict = true;
         g_conflictWhy = "FILL_DIRECTION_MISMATCH";
         TL_Ev("OWNERSHIP", "POSITION_CONFLICT", false, "posicao em sentido diferente da ordem enviada");
        }
      g_leg.ticket = tk; g_leg.ident = id; g_leg.fillPrice = pr; g_leg.volFilled = vol; g_leg.dir = dr;
      g_leg.fillMsc = (tms > 0 ? tms : now);
      g_leg.mfe = 0.0; g_leg.mae = 0.0; g_leg.mfeMsc = now; g_leg.armed = false; g_leg.gbCount = 0;
      double slip = (g_leg.dir > 0 ? pr - g_leg.reqPrice : g_leg.reqPrice - pr) / g_ts;
      TL_Ev("FILL_CONFIRMED", IRC_LegName(g_leg.leg), true,
            StringFormat("ticket=%I64u preco=%s vol=%.2f/%.2f slippage=%.2f ticks confirmacao=%I64d ms%s", tk, DoubleToString(pr, g_digits),
                         vol, g_leg.volReq, slip, g_leg.fillMsc - g_leg.reqMsc, vol < g_leg.volReq - 1e-9 ? " PARCIAL" : ""));
      if(g_leg.leg == LEG_FADE) { g_stFade++; SM_Set(ST_FADE_MANAGEMENT, "FILL_CONFIRMED"); }
      else                      { g_stCont++; SM_Set(ST_CONTINUATION_MANAGEMENT, "FILL_CONFIRMED"); }
      LV_OnFill();
      EX_ApplyStopLoss();
      PS_Save();
      PS_WriteStateFile("ABERTURA");
      return;
     }
   if(RC_OwnOrders() > 0)
     {
      if(now - g_leg.reqMsc >= InpOrderTimeoutMs) RC_CancelOwnOrders("ENTRY_TIMEOUT");
      return;
     }
   if(g_leg.rejected || now - g_leg.reqMsc >= InpOrderTimeoutMs)
     {
      string why = (g_leg.rejected ? "EXECUTION_REJECTED" : "ENTRY_TIMEOUT");
      TL_Ev("ENTRY_FAILED", why, false, StringFormat("retcode=%u", g_leg.entryRetcode));
      PrintFormat("IRC | ENTRADA NAO CONFIRMADA ep=%s %s retcode=%u", g_ep.id, why, g_leg.entryRetcode);
      int lg = g_leg.leg;
      IRC_LegReset();
      SM_EndEpisode(lg == LEG_FADE ? why : "CONT_" + why);
     }
  }

//--- reconciliacao com o terminal (cada tick, timer e transacao)
void SM_Reconcile()
  {
   if(g_state == ST_BOOT || g_state == ST_DISABLED) return;
   long now = IRC_NowMsc();
   string fw;
   bool foreign = RC_Foreign(fw);
   if(foreign != g_conflict && (foreign || g_conflictWhy == "" || StringFind(g_conflictWhy, "_CONFLICT") >= 0))
     {
      g_conflict = foreign;
      g_conflictWhy = fw;
      TL_Ev("OWNERSHIP", foreign ? "POSITION_CONFLICT" : "CONFLICT_CLEARED", false, fw);
      if(foreign) PrintFormat("IRC | CONFLITO no simbolo: %s. Novas entradas bloqueadas.", fw);
     }
   ulong tk, id; double pr, vol; int dr; long tms; int n;
   bool has = RC_FindOwn(tk, id, pr, vol, dr, tms, n);
   if(n > 1 && !g_conflict)
     {
      g_conflict = true;
      g_conflictWhy = "MULTIPLE_OWN_POSITIONS";
      TL_Ev("OWNERSHIP", "POSITION_CONFLICT", false, "mais de uma posicao com o mesmo magic");
     }
   // conflitos internos (volume/sentido/duplicidade) somem quando nao ha mais posicao
   if(g_conflict && !foreign && !has && StringFind(g_conflictWhy, "_CONFLICT") < 0)
     {
      TL_Ev("OWNERSHIP", "CONFLICT_CLEARED", false, g_conflictWhy);
      g_conflict = false;
      g_conflictWhy = "";
     }
   switch(g_state)
     {
      case ST_FADE_ENTRY_PENDING:
      case ST_CONTINUATION_ENTRY_PENDING:
         SM_ReconcileEntry(has, tk, id, pr, vol, dr, tms, now);
         break;
      case ST_FADE_MANAGEMENT:
      case ST_CONTINUATION_MANAGEMENT:
         if(!has) { SM_LegClosed("EXTERNAL_CLOSE"); break; }
         if(vol > g_leg.volFilled + 1e-9 && !g_conflict)
           {
            g_conflict = true;
            g_conflictWhy = "VOLUME_GREW_EXTERNALLY";
            TL_Ev("OWNERSHIP", "POSITION_CONFLICT", false, StringFormat("volume %.2f > %.2f", vol, g_leg.volFilled));
           }
         g_leg.volFilled = vol;
         break;
      case ST_FADE_EXIT_PENDING:
      case ST_CONTINUATION_EXIT_PENDING:
        {
         if(!has) { SM_LegClosed(g_leg.exitReason); break; }
         if(vol < g_leg.volFilled - 1e-9)
           {
            TL_Ev("EXIT_PARTIAL", g_leg.exitReason, false, StringFormat("restante=%.2f de %.2f", vol, g_leg.volFilled));
            g_leg.volFilled = vol;
           }
         // reenvio: recusa informada pelo servidor ou sem resposta apos o timeout; nunca com ordem propria em voo
         long iv = (g_leg.closeTries < InpMaxCloseRetries ? (long)InpCloseRetryMs : 5000);
         bool due = (g_leg.exitRejected && now - g_leg.lastCloseTry >= iv) || (now - g_leg.lastCloseTry >= MathMax((long)InpOrderTimeoutMs, iv));
         if(due && RC_OwnOrders() == 0) EX_SendClose();
        }
        break;
      case ST_RECOVERY_REQUIRED:
         if(!has)
           {
            TL_Ev("RECOVERY", "RECOVERY_CLEARED", false, "posicao encerrada fora do EA");
            IRC_LegReset();
            PS_ClearLeg();
            SM_Set(g_feed == FEED_OK ? ST_IDLE : ST_WARMUP, "RECOVERY_CLEARED");
           }
         break;
      case ST_OWNERSHIP_CONFLICT:
         if(!g_conflict && !g_instanceDup)
           {
            if(has) SM_Recover(tk, id, pr, vol, dr, false);
            else    SM_Set(g_feed == FEED_OK ? ST_IDLE : ST_WARMUP, "CONFLICT_CLEARED");
           }
         break;
      default:
         if(has && g_leg.leg == LEG_NONE)
           {
            if(g_ep.active) { g_ep.active = false; }
            SM_Recover(tk, id, pr, vol, dr, false);
           }
         else if((g_conflict || g_instanceDup) && (g_state == ST_IDLE || g_state == ST_COOLDOWN || g_state == ST_WARMUP ||
                 g_state == ST_IMPULSE_TRACKING || g_state == ST_EXHAUSTION_WAIT || g_state == ST_CONTINUATION_SCAN))
           {
            g_ep.active = false;
            SM_Set(ST_OWNERSHIP_CONFLICT, g_conflictWhy);
           }
         break;
     }
  }

//--- entradas
void SM_TryFade()
  {
   g_stFadeSignals++;
   string det = StringFormat("extremo=%s pausa=%I64d ms retracao=%.1f contra=%.2f vel_contra=%.1f",
                             DoubleToString(g_ep.extreme, g_digits + 1), g_snap.pauseMs, g_snap.retr, g_snap.cratio, g_snap.cvel);
   if(!InpEnableFade) { TL_Ev("FADE_SIGNAL_OBS", "FADE_DISABLED", false, det); SM_EndEpisode("FADE_DISABLED"); return; }
   int fdir = -g_ep.dir;
   string gate = EX_Gate(fdir);
   if(gate != "")
     {
      g_lastBlock = gate;
      TL_Ev(gate == "TRADING_DISABLED" ? "FADE_SIGNAL_OBS" : "ENTRY_BLOCKED", gate, false, det);
      SM_EndEpisode(gate);
      return;
     }
   CD_Init();
   TF_RawDump("FADE_ENTRY");
   TL_Ev("FADE_SIGNAL", "EXHAUSTION_CONFIRMED", true, det);
   if(EX_SendEntry(fdir, LEG_FADE)) SM_Set(ST_FADE_ENTRY_PENDING, "FADE_SENT");
   else                             SM_EndEpisode("EXECUTION_REJECTED");
  }

void SM_TryCont()
  {
   string det = StringFormat("trigger=%s preco=%s vel=%.1f pressao=%.2f", DoubleToString(g_ep.trigger, g_digits + 1),
                             DoubleToString(RB_Px(0), g_digits + 1), g_snap.vel, g_snap.cratio);
   if(g_ep.contUsed || g_ep.trades >= IRC_MAX_TRADES_PER_IMPULSE) { SM_EndEpisode("MAX_TRADES_PER_IMPULSE"); return; }
   string gate = EX_Gate(g_ep.dir);
   if(gate != "")
     {
      g_lastBlock = gate;
      TL_Ev("ENTRY_BLOCKED", gate, false, det);
      SM_EndEpisode(gate);
      return;
     }
   TF_RawDump("CONT_ENTRY");
   TL_Ev("CONT_SIGNAL", "CONTINUATION_CONFIRMED", true, det);
   if(EX_SendEntry(g_ep.dir, LEG_CONT)) SM_Set(ST_CONTINUATION_ENTRY_PENDING, "CONT_SENT");
   else                                 SM_EndEpisode("EXECUTION_REJECTED");
  }

//--- deteccao em IDLE
void SM_Idle(const bool fresh)
  {
   if(g_feed != FEED_OK || g_backlog) return;
   int dir; SIrcWin w; string why;
   bool ok = ID_Detect(dir, w, why);
   if(!ok)
     {
      if(why != "") { ID_Snap(w); TL_Reject("IMPULSE_REJECTED", why); }
      return;
     }
   ID_Snap(w);
   long now = RB_Msc(0);
   double sp = IRC_SpreadTicks();
   if(sp > InpMaxSpreadTicks + IRC_EPS) { TL_Reject("IMPULSE_REJECTED", "SPREAD_TOO_WIDE"); return; }
   if(!fresh)                           { TL_Reject("IMPULSE_REJECTED", "FEED_BACKLOG"); return; }
   if(InpMaxImpulseTicks > 0.0 && MathAbs(w.disp) > InpMaxImpulseTicks)
     {
      TL_Reject("IMPULSE_REJECTED", "IMPULSE_TOO_LARGE");
      g_cooldownUntil = now + InpCooldownMs;
      SM_Set(ST_COOLDOWN, "IMPULSE_TOO_LARGE");
      return;
     }
   if(InpMaxEpisodesPerDay > 0 && g_dayEpisodes >= InpMaxEpisodesPerDay) { TL_Reject("IMPULSE_REJECTED", "MAX_EPISODES_DAY"); return; }

   IRC_EpReset();
   g_epCounter++;
   g_dayEpisodes++;
   g_stImpulses++;
   MqlDateTime d;
   TimeToStruct((datetime)(now / 1000), d);
   g_ep.id = StringFormat("%04d%02d%02d-%05d", d.year, d.mon, d.day, g_epCounter);
   g_ep.active = true;
   g_ep.dir = dir;
   g_ep.startPrice = w.pStart;
   g_ep.startMsc = now - w.elapsed;
   double ex; long exm;
   MM_ExtremeInWindow(InpImpulseWindowMs, dir, ex, exm);
   g_ep.extreme = ex;
   g_ep.extremeMsc = exm;
   g_ep.waitExtreme = ex;
   g_ep.detectMsc = now;
   g_ep.disp = w.disp; g_ep.path = w.path; g_ep.vel = w.vel; g_ep.relVel = w.relVel; g_ep.eff = w.eff; g_ep.spreadTicks = sp;
   g_snap.pauseMs = 0; g_snap.retr = 0; g_snap.cratio = 0; g_snap.cvel = 0;
   SM_Set(ST_IMPULSE_TRACKING, "IMPULSE_DETECTED");
   TL_Ev("IMPULSE", dir > 0 ? "IMPULSE_UP" : "IMPULSE_DOWN", false,
         StringFormat("inicio=%s extremo=%s baseline=%.2f alteracoes=%d", DoubleToString(g_ep.startPrice, g_digits + 1),
                      DoubleToString(g_ep.extreme, g_digits + 1), MM_Baseline(), w.changes));
   TF_RawDump("IMPULSE");
  }

//--- acompanhamento do impulso e espera de exaustao
void SM_Impulse(const bool fresh)
  {
   long   now = RB_Msc(0);
   double px  = RB_Px(0);
   int    d   = g_ep.dir;
   if(now - g_ep.detectMsc > InpImpulseMaxLifeMs) { SM_EndEpisode("IMPULSE_EXPIRED"); return; }
   bool newExt = (d > 0 ? px > g_ep.extreme + IRC_EPS : px < g_ep.extreme - IRC_EPS);
   if(newExt)
     {
      if(g_state == ST_EXHAUSTION_WAIT)
        {
         double ext = (px - g_ep.waitExtreme) * d / g_ts;
         g_ep.extreme = px; g_ep.extremeMsc = now;
         if(ext > InpMaxImpulseExtensionTicks + IRC_EPS) { SM_EndEpisode("IMPULSE_EXTENDED"); return; }
         SM_Set(ST_IMPULSE_TRACKING, "EXTREME_RENEWED");
        }
      else { g_ep.extreme = px; g_ep.extremeMsc = now; }
      double tot = (g_ep.extreme - g_ep.startPrice) * d / g_ts;
      if(InpMaxImpulseTicks > 0.0 && tot > InpMaxImpulseTicks) { SM_EndEpisode("IMPULSE_TOO_LARGE"); return; }
      return;
     }
   if(g_state == ST_IMPULSE_TRACKING)
     {
      if(InpOppositeImpulseExpires)
        {
         int od; SIrcWin w; string wy;
         if(ID_Detect(od, w, wy) && od == -d) { SM_EndEpisode("NEW_OPPOSITE_IMPULSE"); return; }
        }
      if(now - g_ep.extremeMsc < InpPauseMinMs) return;
      g_ep.waitExtreme = g_ep.extreme;
      SM_Set(ST_EXHAUSTION_WAIT, "PAUSE_STARTED");
     }
   string why;
   int r = ED_Evaluate(why);
   if(r < 0) { SM_EndEpisode(why); return; }
   if(r == 0) return;
   if(!fresh) { SM_EndEpisode("FEED_BACKLOG"); return; }
   SM_TryFade();
  }

//--- procura da retomada apos o Fade
void SM_ContScan(const bool fresh)
  {
   long now = RB_Msc(0);
   if(now > g_ep.contDeadline) { SM_EndEpisode("CONTINUATION_WINDOW_EXPIRED"); return; }
   CD_Update();
   if(g_ep.contInvalid) { SM_EndEpisode("CONT_STRUCTURE_INVALID"); return; }
   int od; SIrcWin w; string wy;
   if(ID_Detect(od, w, wy) && od == -g_ep.dir) { SM_EndEpisode("NEW_OPPOSITE_IMPULSE"); return; }
   string why;
   if(!CD_Confirmed(why)) return;
   if(!fresh) { SM_EndEpisode("FEED_BACKLOG"); return; }
   SM_TryCont();
  }

//--- termino da validacao do feed + baseline
void SM_WarmupCheck()
  {
   if(g_feed != FEED_WARMUP || g_series == IRC_SER_NONE) return;
   long now = RB_Msc(0);
   if(now - g_seriesSelMsc < InpImpulseBaselineWindowMs || !MM_BaselineReady()) return;
   g_feed = FEED_OK;
   TL_Ev("FEED", "WARMUP_DONE", false, StringFormat("serie=%s baseline=%.2f ticks/s", TL_SerName(), MM_Baseline()));
   PrintFormat("IRC | aquecimento concluido: serie %s, baseline %.2f ticks/s", TL_SerName(), MM_Baseline());
   if(g_state == ST_WARMUP) SM_Set(ST_IDLE, "WARMUP_DONE");
  }

void SM_OnSeries(const bool fresh)
  {
   switch(g_state)
     {
      case ST_IDLE:                SM_Idle(fresh); break;
      case ST_IMPULSE_TRACKING:
      case ST_EXHAUSTION_WAIT:     SM_Impulse(fresh); break;
      case ST_FADE_ENTRY_PENDING:
      case ST_FADE_MANAGEMENT:
      case ST_FADE_EXIT_PENDING:   CD_Update(); break;   // leitura paralela da correcao
      case ST_CONTINUATION_SCAN:   SM_ContScan(fresh); break;
      default: break;
     }
  }

void SM_OnRaw(const bool fresh)
  {
   long now = IRC_NowMsc();
   if(g_state == ST_COOLDOWN && now >= g_cooldownUntil)
      SM_Set(g_feed == FEED_OK ? ST_IDLE : ST_WARMUP, "COOLDOWN_DONE");
   if(g_state == ST_FADE_MANAGEMENT || g_state == ST_CONTINUATION_MANAGEMENT)
     {
      string r = PM_Update(fresh);
      if(r != "") EX_RequestClose(r);
     }
   else if(g_state == ST_FADE_EXIT_PENDING || g_state == ST_CONTINUATION_EXIT_PENDING)
      PM_Update(false);
   DL_Check();
  }

//--- um tick bruto do feed, em ordem cronologica
void IRC_ProcessTick(const MqlTick &t, const bool fresh)
  {
   TR_Record(t);
   TF_Stats(t);
   if(t.bid > 0.0) g_bid = t.bid;
   if(t.ask > 0.0) g_ask = t.ask;
   g_tickMsc = t.time_msc;
   g_tickLocalMs = GetTickCount64();
   g_lastTickLocal = g_tickLocalMs;
   if(g_feed == FEED_STALE)
     {
      g_feed = FEED_OK;
      TL_Ev("FEED", "FEED_OK", false, "ticks voltaram");
     }
   DL_DayRoll();
   if(g_series == IRC_SER_NONE) TF_TrySelectSeries(t.time_msc);
   double px; int side; double vol;
   if(g_series != IRC_SER_NONE && TF_SeriesPoint(t, px, side, vol))
     {
      RB_Add(t.time_msc, px, side, vol);
      g_fSeries++;
      MM_OnPoint();
      SM_WarmupCheck();
      SM_OnSeries(fresh);
     }
   g_prevBid = t.bid;
   g_prevAsk = t.ask;
   SM_OnRaw(fresh);
   TF_FeedReport(t.time_msc, false);
  }

//--- backlog: descarta setups e so volta a operar depois de sincronizar
void IRC_OnBacklog(const bool on)
  {
   if(on)
     {
      TL_Ev("FEED", "FEED_BACKLOG", false, StringFormat("atraso=%I64d ms", g_backlogMs));
      PrintFormat("IRC | FEED_BACKLOG: atraso %I64d ms. Sinais atrasados descartados.", g_backlogMs);
      if(g_state == ST_IDLE || g_state == ST_IMPULSE_TRACKING || g_state == ST_EXHAUSTION_WAIT ||
         g_state == ST_CONTINUATION_SCAN || g_state == ST_COOLDOWN)
        {
         if(g_ep.active) { TL_Ev("EPISODE_END", "FEED_BACKLOG", false, ""); g_ep.active = false; }
         SM_Set(ST_FEED_RECOVERY, "FEED_BACKLOG");
        }
     }
   else
     {
      TL_Ev("FEED", "FEED_SYNCED", false, "");
      if(g_state == ST_FEED_RECOVERY)
        {
         g_cooldownUntil = IRC_NowMsc() + InpCooldownMs;
         SM_Set(ST_COOLDOWN, "FEED_SYNCED");
        }
     }
  }

#endif
