//+------------------------------------------------------------------+
//| IRC_ProfitManager.mqh - lucro dinamico sem TP fixo                |
//| Marcacao pelo preco executavel: compra pelo Bid, venda pelo Ask.  |
//| Gatilhos (configuraveis, so com o rastreamento armado):           |
//|  A MFE_GIVEBACK    devolucao >= GivebackTicks por N atualizacoes  |
//|  B PROFIT_STALL    sem novo MFE por ProfitStallMs, lucro >= minimo|
//|  C COUNTER_PRESSURE pressao contraria forte com lucro > 0         |
//| Posicao negativa: nenhum gatilho de lucro se aplica e nao ha      |
//| limite de perda escondido (SL opcional, limite diario no menu 10).|
//+------------------------------------------------------------------+
#ifndef IRC_PROFITMANAGER_MQH
#define IRC_PROFITMANAGER_MQH

#include "IRC_ContinuationDetector.mqh"

double CO_EstCommission(const double vol) { return InpCommissionPerContractPerSide * 2.0 * vol; }
double CO_Other(const double vol)         { return InpOtherRoundTripCostsPerContract * vol; }
double CO_Slip(const double vol)          { return InpEstimatedSlippageTicksPerSide * 2.0 * g_tvTick * vol; }

// liquido estimado (R$) de um resultado em ticks
double PM_NetEstimate(const double favTicks, const double vol)
  {
   return favTicks * g_tvTick * vol - CO_EstCommission(vol) - CO_Other(vol) - CO_Slip(vol);
  }

// lucro favoravel atual em ticks (preco executavel)
double PM_FavTicks()
  {
   if(g_leg.fillPrice <= 0.0 || g_ts <= 0.0) return 0.0;
   double exitP = (g_leg.dir > 0 ? g_bid : g_ask);
   if(exitP <= 0.0) return 0.0;
   return (g_leg.dir > 0 ? exitP - g_leg.fillPrice : g_leg.fillPrice - exitP) / g_ts;
  }

double PM_FloatingMoney()
  {
   if(g_leg.ticket == 0 || g_leg.fillPrice <= 0.0) return 0.0;
   return PM_FavTicks() * g_tvTick * g_leg.volFilled;
  }

// atualiza MFE/MAE; devolve o motivo de saida ou ""
string PM_Update(const bool fresh)
  {
   if(g_leg.leg == LEG_NONE || g_leg.ticket == 0 || g_leg.fillPrice <= 0.0) return "";
   double exitP = (g_leg.dir > 0 ? g_bid : g_ask);
   if(exitP <= 0.0) return "";
   long now = IRC_NowMsc();
   double fav = PM_FavTicks();
   if(fav > g_leg.mfe + IRC_EPS) { g_leg.mfe = fav; g_leg.mfeMsc = now; g_leg.gbCount = 0; g_psDirty = true; }
   if(-fav > g_leg.mae) g_leg.mae = -fav;
   if(!g_leg.armed && g_leg.mfe >= InpTrailActivationTicks - IRC_EPS)
     {
      g_leg.armed = true;
      g_psDirty = true;
      TL_Ev("TRAIL_ARMED", IRC_LegName(g_leg.leg), false, StringFormat("mfe=%.1f atual=%.1f ticks", g_leg.mfe, fav));
     }
   // corte de cauda (menu 11, OFF por padrao): vale com ou sem rastreamento armado
   if(fresh && !g_leg.exitReq)
     {
      if(InpUseVirtualStop && InpVirtualStopTicks > 0 && -fav >= InpVirtualStopTicks - IRC_EPS) return "VIRTUAL_STOP";
      if(InpUseMaxHoldExit && InpMaxHoldMs > 0 && g_leg.fillMsc > 0 && now - g_leg.fillMsc >= InpMaxHoldMs) return "MAX_HOLD";
     }
   if(!fresh || g_leg.exitReq || !g_leg.armed) return "";

   if(InpUseGivebackExit)
     {
      if(g_leg.mfe - fav >= InpGivebackTicks - IRC_EPS)
        {
         g_leg.gbCount++;
         if(g_leg.gbCount >= InpGivebackConfirmTicks) return "MFE_GIVEBACK";
        }
      else g_leg.gbCount = 0;
     }
   if(InpUseStallExit && now - g_leg.mfeMsc >= InpProfitStallMs && fav >= InpMinProfitToCloseTicks - IRC_EPS)
     {
      if(!InpStallRequireNetPositive || PM_NetEstimate(fav, g_leg.volFilled) > 0.0) return "PROFIT_STALL";
     }
   if(InpUseCounterPressureExit && fav > IRC_EPS)
     {
      SIrcWin w;
      if(MM_Window(InpCounterWindowMs, w))
        {
         int ce  = (g_leg.dir > 0 ? w.down : w.up);
         int tot = w.up + w.down;
         if(ce >= InpStrongCounterMinEvents && tot > 0 && (double)ce / (double)tot >= InpStrongCounterPressureRatio)
            return "COUNTER_PRESSURE";
        }
     }
   return "";
  }

#endif
