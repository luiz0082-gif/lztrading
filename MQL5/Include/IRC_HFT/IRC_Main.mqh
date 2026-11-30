//+------------------------------------------------------------------+
//| IRC_Main.mqh - ciclo de vida do EA (init, tick, timer,            |
//| transacoes, livro). Os .mq5 so repassam os eventos para ca.       |
//| Requer <LZ/LZB3Eod.mqh> incluido antes (fechamento 17:30 B3).     |
//+------------------------------------------------------------------+
#ifndef IRC_MAIN_MQH
#define IRC_MAIN_MQH

#include "IRC_Panel.mqh"

ulong g_lastFlushMs = 0;

string IRC_CheckInputs()
  {
   if(InpLots <= 0.0) return "InpLots deve ser > 0";
   if(InpImpulseWindowMs <= 0 || InpImpulseBaselineWindowMs < InpImpulseWindowMs) return "janelas do impulso invalidas";
   if(InpPauseMinMs < 0 || InpPauseMaxMs <= InpPauseMinMs) return "InpPauseMaxMs deve ser > InpPauseMinMs";
   if(InpTickBatchSize < 10 || InpMaxCatchupBatches < 1) return "lote de ticks invalido";
   if(InpTrailActivationTicks <= 0.0 || InpGivebackTicks <= 0.0) return "ativacao/devolucao devem ser > 0";
   if(InpGivebackConfirmTicks < 1) return "InpGivebackConfirmTicks deve ser >= 1";
   if(InpUseStopLoss && InpStopLossTicks <= 0) return "SL ligado exige InpStopLossTicks > 0";
   if(LV_Validate() != "") return LV_Validate();
   if(InpUseVirtualStop && InpVirtualStopTicks <= 0) return "corte virtual ligado exige InpVirtualStopTicks > 0";
   if(InpUseMaxHoldExit && InpMaxHoldMs <= 0) return "saida por tempo ligada exige InpMaxHoldMs > 0";
   if(InpUseDailyLossLimit && InpDailyLossMoney <= 0.0) return "InpDailyLossMoney deve ser > 0";
   if(InpCounterWindowMs <= 0 || InpContinuationWindowMs <= 0) return "janelas de pressao/continuacao invalidas";
   return "";
  }

void IRC_LogParams()
  {
   PrintFormat("IRC | INIT %s v%s | %s", IRC_ASSET, IRC_VERSION, SP_Describe());
   PrintFormat("IRC | [01] trading=%s live=%s magic=%I64u lotes=%.2f desvio=%d ticks (%I64u pts) fade=%s cont=%s serie=%s",
               InpEnableTrading ? "ON" : "OFF", InpAllowLiveAccount ? "ON" : "OFF", InpMagic, InpLots, InpDeviationTicks, SP_DeviationPoints(),
               InpEnableFade ? "ON" : "OFF", InpEnableContinuation ? "ON" : "OFF", EnumToString(InpSignalPriceMode));
   PrintFormat("IRC | [02] warmup=%d lote=%d lotes_max=%d backlog_max=%d ms stale=%d ms auto_last=%.2f timer=%d auditoria=%s",
               InpWarmupMs, InpTickBatchSize, InpMaxCatchupBatches, InpMaxSignalBacklogMs, InpFeedStaleMs, InpAutoLastMinShare, InpTimerMs, InpAuditTickCursor ? "ON" : "OFF");
   PrintFormat("IRC | [03] janela=%d base=%d desloc>=%.1f caminho>=%.1f vel>=%.1f rel=%s>=%.2f piso_base=%.2f eff>=%.2f alteracoes>=%d teto=%.1f vida=%d oposto=%s",
               InpImpulseWindowMs, InpImpulseBaselineWindowMs, InpMinImpulseDisplacementTicks, InpMinImpulsePathTicks, InpMinImpulseVelocityTicksPerSecond,
               InpUseRelativeVelocity ? "ON" : "OFF", InpMinRelativeVelocity, InpMinBaselineVelocity, InpMinDirectionalEfficiency, InpMinImpulseTickCount,
               InpMaxImpulseTicks, InpImpulseMaxLifeMs, InpOppositeImpulseExpires ? "ON" : "OFF");
   PrintFormat("IRC | [04] pausa=%d..%d ms retracao>=%.1f contra>=%.2f eventos>=%d vel_contra>=%.1f janela=%d extensao<=%.1f",
               InpPauseMinMs, InpPauseMaxMs, InpMinRetracementTicks, InpMinCounterRatio, InpMinCounterEvents, InpMinCounterVelocityTicksPerSecond,
               InpCounterWindowMs, InpMaxImpulseExtensionTicks);
   PrintFormat("IRC | [05] fade_lucro=%s liquido>0=%s janela=%d pivo=%.1f micro=%.1f rompe=%.1f vel>=%.1f pressao>=%.2f persegue<=%.1f invalida=%.2f",
               InpRequireProfitableFadeForContinuation ? "S" : "N", InpRequirePositiveEstimatedNetForContinuation ? "S" : "N", InpContinuationWindowMs,
               InpPivotConfirmationTicks, InpContinuationMicroRetracementTicks, InpContinuationBreakoutTicks, InpContinuationMinVelocityTicksPerSecond,
               InpContinuationMinPressure, InpContinuationMaxChaseTicks, InpContinuationInvalidRetraceFrac);
   PrintFormat("IRC | [06] spread<=%.1f cooldown=%d livro=%s filtro_livro=%s(%.2f, %d niveis) [07] sessao=%s %02d:%02d-%02d:%02d",
               InpMaxSpreadTicks, InpCooldownMs, InpUseOrderBook ? "ON" : "OFF", InpUseBookFilter ? "ON" : "OFF", InpBookMinImbalance, InpBookLevels,
               InpUseSession ? "ON" : "OFF", InpStartHour, InpStartMinute, InpEndHour, InpEndMinute);
   PrintFormat("IRC | [08] arma=%.1f devolucao=%s %.1f x%d estagnacao=%s %d ms lucro>=%.1f liq>0=%s pressao=%s %.2f/%d",
               InpTrailActivationTicks, InpUseGivebackExit ? "ON" : "OFF", InpGivebackTicks, InpGivebackConfirmTicks, InpUseStallExit ? "ON" : "OFF",
               InpProfitStallMs, InpMinProfitToCloseTicks, InpStallRequireNetPositive ? "S" : "N", InpUseCounterPressureExit ? "ON" : "OFF",
               InpStrongCounterPressureRatio, InpStrongCounterMinEvents);
   PrintFormat("IRC | [09] comissao/lado=%.2f outros_ida_volta=%.2f slippage/lado=%.2f ticks [10] limite_dia=%s R$%.2f fecha=%s flutuante=%s episodios/dia=%d",
               InpCommissionPerContractPerSide, InpOtherRoundTripCostsPerContract, InpEstimatedSlippageTicksPerSide,
               InpUseDailyLossLimit ? "ON" : "OFF", InpDailyLossMoney, InpDailyLossClosePosition ? "S" : "N", InpIncludeFloating ? "S" : "N", InpMaxEpisodesPerDay);
   PrintFormat("IRC | [12] convive com outros EAs no simbolo=%s (conta %s; em netting sempre bloqueia)",
               InpBlockOnForeign ? "NAO (bloqueia se houver posicao/ordem de outro magic)" : "SIM (ignora posicao/ordem de outro magic)",
               RC_IsHedging() ? "HEDGING" : "NETTING/EXCHANGE");
   PrintFormat("IRC | [11] SL=%s %d ticks [12] recuperada=%s spec=%s timeout=%d retry=%d x%d trava=%s [13] painel=%s csv=%s rejeicoes=%s raw=%s feed=%ds | EOD %02d:%02d %s",
               InpUseStopLoss ? "ON" : "OFF", InpStopLossTicks, InpAllowRecoveredPositionManagement ? "S" : "N", InpValidateContractSpecs ? "S" : "N",
               InpOrderTimeoutMs, InpCloseRetryMs, InpMaxCloseRetries, InpUseInstanceLock ? "S" : "N", InpPanelEnabled ? "S" : "N", InpCSVEnabled ? "S" : "N",
               InpLogRejections ? "S" : "N", InpDebugRawTickLog ? "S" : "N", InpFeedReportSec, InpEodHora, InpEodMinuto, InpEodAtivo ? "ON" : "OFF");
   PrintFormat("IRC | [11] corte_virtual=%s %d ticks saida_tempo=%s %d ms",
               InpUseVirtualStop ? "ON" : "OFF", InpVirtualStopTicks, InpUseMaxHoldExit ? "ON" : "OFF", InpMaxHoldMs);
   PrintFormat("IRC | [15] gravacao de ticks=%s lote=%d ms (so ao vivo; arquivo por dia em IRC_HFT\\%s\\ticks)",
               InpTickRecord ? "ON" : "OFF", InpTickRecordFlushMs, IRC_FILEKEY);
#ifdef IRC_ALAV
   PrintFormat("IRC | [14] ALAVANCAGEM modo=%s base=%.0f teto=%.0f passo=%.0f reset_dia=%s saldo/ctr=%.0f margem=%s %.0f%% | proxima entrada=%.0f ctr",
               EnumToString(InpLevMode), InpLots, InpLevMaxContracts, InpLevStep, InpLevResetOnDay ? "S" : "N", InpLevBalancePerCtr,
               InpLevCheckMargin ? "S" : "N", InpLevMarginUsePct, LV_Level());
   PrintFormat("IRC | RISCO ALAV: no teto, um corte virtual de %d ticks custa ate R$ %.0f por operacao (limite diario R$ %.0f).",
               InpVirtualStopTicks, InpVirtualStopTicks * g_tvTick * InpLevMaxContracts, InpDailyLossMoney);
#endif
   if(!InpUseStopLoss && !InpUseVirtualStop)
      Print("IRC | AVISO DE RISCO: Stop Loss DESLIGADO. Uma entrada contra uma explosao que nao devolve fica exposta sem limite automatico ",
            "(gap, margem, desconexao). Protecoes ativas: limite diario (menu 10) e fechamento do dia (17:30). Use Strategy Tester e conta demo primeiro.");
  }

int IRC_Init()
  {
   g_isTester  = (MQLInfoInteger(MQL_TESTER) != 0);
   g_isHedging = (AccountInfoInteger(ACCOUNT_MARGIN_MODE) == ACCOUNT_MARGIN_MODE_RETAIL_HEDGING);
   string bad = IRC_CheckInputs();
   if(bad != "")
     {
      PrintFormat("IRC | PARAMETRO INVALIDO: %s", bad);
      return INIT_PARAMETERS_INCORRECT;
     }
   IRC_LegReset();
   IRC_EpReset();
   IRC_SnapReset();
   SP_Load();
   g_symErr = SP_Validate();
   g_trade.SetExpertMagicNumber(InpMagic);
   g_trade.SetDeviationInPoints(SP_DeviationPoints());
   g_trade.SetTypeFilling(g_filling);
   g_trade.SetMarginMode();
   g_trade.SetAsyncMode(true);
   g_trade.LogLevel(LOG_LEVEL_ERRORS);
   TL_Init();
   PS_Init();
   LV_Init();
   IRC_LogParams();
   g_state = ST_BOOT;
   TL_Event("INIT", "BOOT", ST_BOOT, ST_BOOT, false,
            StringFormat("v%s %s tester=%s %s", IRC_VERSION, SP_Describe(), g_isTester ? "S" : "N", EX_TradeModeLabel()));
   TC_Init();
   BK_Init();
   g_tickMsc = g_curMsc;
   g_tickLocalMs = GetTickCount64();
   g_lastTickLocal = g_tickLocalMs;
   DL_DayRoll();

   if(g_symErr != "")
     {
      SM_Set(ST_DISABLED, g_symErr);
      PrintFormat("IRC | NEGOCIACAO BLOQUEADA: %s", g_symErr);
      Alert("IRC ", IRC_ASSET, ": ", g_symErr, ". EA bloqueado.");
     }
   else if(!PS_Lock())
     {
      g_instanceDup = true;
      SM_Set(ST_OWNERSHIP_CONFLICT, "DUPLICATE_INSTANCE");
      Alert("IRC ", IRC_ASSET, ": outra instancia com o mesmo simbolo e magic ja esta ativa. Entradas bloqueadas.");
     }
   else
     {
      string fw;
      g_conflict = RC_Foreign(fw);
      g_conflictWhy = fw;
      ulong tk, id; double pr, vol; int dr; long tms; int n;
      bool has = RC_FindOwn(tk, id, pr, vol, dr, tms, n);
      if(g_conflict)
        {
         SM_Set(ST_OWNERSHIP_CONFLICT, "POSITION_CONFLICT");
         PrintFormat("IRC | CONFLITO no inicio: %s. Entradas bloqueadas.", fw);
        }
      else if(has)
         SM_Recover(tk, id, pr, vol, dr, true);
      else
        {
         if(!g_isTester && PS_Get("lg", 0.0) > 0.0)
           {
            TL_Ev("RECOVERY", "POSITION_CLOSED_OFFLINE", false, "estado salvo tinha posicao; nao existe mais");
            PS_ClearLeg();
           }
         SM_Set(ST_WARMUP, "BOOT_OK");
        }
     }
   if(g_isTester) EventSetTimer(1);
   else           EventSetMillisecondTimer(MathMax(20, InpTimerMs));
   PN_Update(true);
   return INIT_SUCCEEDED;
  }

void IRC_Deinit(const int reason)
  {
   EventKillTimer();
   TC_Audit("deinit");
   if(g_isTester) TC_DiagReport("final");
   TF_FeedReport(IRC_NowMsc(), true);
   TL_Event("DEINIT", IntegerToString(reason), g_state, g_state, false,
            StringFormat("ticks=%I64d impulsos=%I64d fade=%I64d cont=%I64d ganhos=%I64d perdas=%I64d liq_est=%.2f",
                         g_totalProcessed, g_stImpulses, g_stFade, g_stCont, g_stWin, g_stLoss, g_stNetEst));
   PrintFormat("IRC | DEINIT motivo=%d ticks=%I64d impulsos=%I64d sinais_fade=%I64d fade=%I64d cont=%I64d ganhos=%I64d perdas=%I64d liquido_est=%.2f",
               reason, g_totalProcessed, g_stImpulses, g_stFadeSignals, g_stFade, g_stCont, g_stWin, g_stLoss, g_stNetEst);
   if(SM_InPosition()) PS_Save();
   BK_Deinit();
   PS_Unlock();
   TR_Close();
   TL_Close();
   PN_Destroy();
  }

void IRC_Tick()
  {
   g_procStartUs = GetMicrosecondCount();
   TR_Timer();
   { static ulong lastBeat = 0; ulong nb = GetTickCount64(); if(nb - lastBeat >= 5000) { lastBeat = nb; PS_LockBeat(); } }
   LZEod_Tick((long)InpMagic, (long)InpMagic, (int)SP_DeviationPoints());   // fecha 17:30; o fluxo segue para manter o cursor
   SM_Reconcile();
   if(g_state != ST_DISABLED) TC_Collect();
   SM_Reconcile();
   PN_Update(false);
   g_procStartUs = 0;
  }

void IRC_Timer()
  {
   g_procStartUs = GetMicrosecondCount();
   LZEod_Tick((long)InpMagic, (long)InpMagic, (int)SP_DeviationPoints());
   if(g_state != ST_DISABLED && !(g_isTester && InpTesterUseEventTick)) TC_Collect();     // ticks coalescidos pelo terminal
   SM_Reconcile();
   long now = IRC_NowMsc();
   // feed parado durante o pregao (so ao vivo)
   if(!g_isTester && g_feed == FEED_OK && EX_SessionOk() && GetTickCount64() - g_lastTickLocal > (ulong)InpFeedStaleMs)
     {
      g_feed = FEED_STALE;
      TL_Ev("FEED", "FEED_STALE", false, StringFormat("sem ticks ha %I64u ms", GetTickCount64() - g_lastTickLocal));
      if(g_state == ST_IMPULSE_TRACKING || g_state == ST_EXHAUSTION_WAIT || g_state == ST_CONTINUATION_SCAN) SM_EndEpisode("FEED_STALE");
     }
   // estagnacao/limite sem ticks novos (posicao nao depende de sinal novo)
   if(g_state == ST_FADE_MANAGEMENT || g_state == ST_CONTINUATION_MANAGEMENT)
     {
      string r = PM_Update(g_feed == FEED_OK && !g_backlog);
      if(r != "") EX_RequestClose(r);
     }
   if(g_state == ST_COOLDOWN && now >= g_cooldownUntil) SM_Set(g_feed == FEED_OK ? ST_IDLE : ST_WARMUP, "COOLDOWN_DONE");
   if(g_state == ST_CONTINUATION_SCAN && now > g_ep.contDeadline) SM_EndEpisode("CONTINUATION_WINDOW_EXPIRED");
   DL_Check();
   if(g_psDirty && SM_InPosition() && GetTickCount64() - g_psLastSaveMs > 500) PS_Save();
   if(GetTickCount64() - g_lastFlushMs > 2000) { TL_Flush(); g_lastFlushMs = GetTickCount64(); }
   PN_Update(true);
   g_procStartUs = 0;
  }

void IRC_Trans(const MqlTradeTransaction &trans, const MqlTradeRequest &request, const MqlTradeResult &result)
  {
   if(trans.type == TRADE_TRANSACTION_REQUEST)
     {
      if(g_leg.reqId != 0 && result.request_id == g_leg.reqId &&
         (g_state == ST_FADE_ENTRY_PENDING || g_state == ST_CONTINUATION_ENTRY_PENDING))
        {
         g_leg.entryRetcode = result.retcode;
         if(!EX_RetcodeOk(result.retcode))
           {
            g_leg.rejected = true;
            TL_Ev("ORDER_REJECTED", "EXECUTION_REJECTED", false, StringFormat("retcode=%u %s", result.retcode, result.comment));
           }
        }
      if(g_leg.exitReqId != 0 && result.request_id == g_leg.exitReqId &&
         (g_state == ST_FADE_EXIT_PENDING || g_state == ST_CONTINUATION_EXIT_PENDING))
        {
         g_leg.exitRetcode = result.retcode;
         if(!EX_RetcodeOk(result.retcode))
           {
            g_leg.exitRejected = true;
            TL_Ev("EXIT_REJECTED", "EXECUTION_REJECTED", false, StringFormat("retcode=%u %s", result.retcode, result.comment));
           }
        }
     }
   if(trans.symbol == _Symbol || trans.type == TRADE_TRANSACTION_REQUEST) SM_Reconcile();
  }

//--- criterio do otimizador (OptimizationCriterion=Custom): liquido estimado - 0,5 x rebaixamento
//    menos de 30 operacoes = descartado (amostra pequena)
double IRC_OnTester()
  {
   double net = TesterStatistics(STAT_PROFIT);
   double tr  = TesterStatistics(STAT_TRADES);
   double dd  = TesterStatistics(STAT_EQUITY_DD);
   if(tr < 30) return -100000.0 + tr;
#ifdef IRC_ALAV
   double est = net - (InpOtherRoundTripCostsPerContract + 2.0 * InpCommissionPerContractPerSide) * g_lvSumLots;
#else
   double est = net - (InpOtherRoundTripCostsPerContract + 2.0 * InpCommissionPerContractPerSide) * InpLots * tr;
#endif
   return est - 0.5 * dd;
  }

void IRC_Book(const string &symbol)
  {
   BK_OnEvent(symbol);
  }

#endif
