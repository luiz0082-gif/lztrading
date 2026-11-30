//+------------------------------------------------------------------+
//|                                FX_AdaptiveTickMomentum_HFT.mq5    |
//|  Motor de momentum adaptativo por ticks (XAUUSD/EURUSD/GBPUSD/   |
//|  USDJPY). Independente do produto B3. Um simbolo por instancia.  |
//+------------------------------------------------------------------+
#property copyright "LZ Trading"
#property version   "1.00"
#property strict
#property description "HFT Forex - Adaptive Tick Momentum. AllowLiveTrading=false por padrao."

#include <FXAdaptiveTickMomentum/Config.mqh>
#include <FXAdaptiveTickMomentum/TickDrain.mqh>
#include <FXAdaptiveTickMomentum/QuoteFeatures.mqh>
#include <FXAdaptiveTickMomentum/MomentumEngine.mqh>
#include <FXAdaptiveTickMomentum/VolatilityEngine.mqh>
#include <FXAdaptiveTickMomentum/SpreadEngine.mqh>
#include <FXAdaptiveTickMomentum/RegimeClassifier.mqh>
#include <FXAdaptiveTickMomentum/FibonacciContext.mqh>
#include <FXAdaptiveTickMomentum/SignalEngine.mqh>
#include <FXAdaptiveTickMomentum/EntryEngine.mqh>
#include <FXAdaptiveTickMomentum/ExitEngine.mqh>
#include <FXAdaptiveTickMomentum/RiskManager.mqh>
#include <FXAdaptiveTickMomentum/SessionManager.mqh>
#include <FXAdaptiveTickMomentum/ManualNewsFilter.mqh>
#include <FXAdaptiveTickMomentum/ExecutionEngine.mqh>
#include <FXAdaptiveTickMomentum/PositionManager.mqh>
#include <FXAdaptiveTickMomentum/StateMachine.mqh>
#include <FXAdaptiveTickMomentum/Telemetry.mqh>
#include <FXAdaptiveTickMomentum/Panel.mqh>

//====================================================================
// 01 | IDENTIFICACAO
//====================================================================
input group "====== 01 | IDENTIFICACAO ======"
input ulong  InpMagicNumber       = 540100;       // Magic number exclusivo desta instancia
input string InpOrderComment      = "FXATM";      // Comentario das ordens (+ SignalId)

//====================================================================
// 02 | SIMBOLO E DADOS
//====================================================================
input group "====== 02 | SIMBOLO E DADOS ======"
input int    InpWarmupTicks           = 300;  // Ticks minimos antes de READY
input int    InpMinTicksPerSecond     = 1;    // Taxa minima de atualizacao para considerar o feed ativo
input int    InpMaxTickAgeMs          = 3000; // Idade maxima do ultimo tick

//====================================================================
// 03 | ESTRATEGIA / SINAL
//====================================================================
input group "====== 03 | ESTRATEGIA / SINAL ======"
input int    InpMomentumWindowShortMs  = 300;   // Janela curta de momentum (ms)
input int    InpMomentumWindowMediumMs = 3000;  // Janela media de momentum (ms)
input double InpWeightMomentumShort    = 0.25;  // Peso momentum curto (semente de pesquisa)
input double InpWeightMomentumMedium   = 0.15;  // Peso momentum medio
input double InpWeightAcceleration     = 0.20;  // Peso aceleracao
input double InpWeightEfficiency       = 0.15;  // Peso eficiencia direcional
input double InpWeightPersistence      = 0.15;  // Peso persistencia
input double InpWeightRegimeVol        = 0.10;  // Peso regime/volatilidade
input double InpLongScoreThreshold     = 0.72;  // Limiar LongScore
input double InpShortScoreThreshold    = 0.72;  // Limiar ShortScore
input double InpMinDirectionalEdge     = 0.08;  // Margem minima sobre o score oposto
input double InpMinFeatureCoverage     = 0.60;  // Cobertura minima de features validas
input int    InpSignalCooldownMs       = 1000;  // Cooldown entre sinais (histerese), ms
input int    InpMaxReentries           = 2;     // Reentradas maximas por episodio de momentum

//====================================================================
// 04 | FILTROS
//====================================================================
input group "====== 04 | FILTROS ======"
input double InpMaxSpreadPips          = 2.0;   // Spread maximo absoluto (pips)
input double InpMaxSpreadVolRatio      = 0.6;   // Spread / volatilidade maximo aceitavel
input double InpMinVolatilityPips      = 0.3;   // Volatilidade minima (desvio padrao, pips)
input double InpMaxVolatilityPips      = 8.0;   // Volatilidade maxima (regime HIGH acima disso)
input double InpShockVolatilityPips    = 15.0;  // Volatilidade que caracteriza SHOCK
input double InpShockReturnPips        = 10.0;  // Retorno isolado que caracteriza salto/choque
input int    InpMinTicksInWindow       = 3;     // Minimo de ticks na janela curta

//====================================================================
// 05 | HORARIOS E SESSOES
//====================================================================
input group "====== 05 | HORARIOS E SESSOES ======"
input bool   InpForceCloseBeforeWeekend = true;    // Fechar e bloquear antes do fim de semana
input string InpWeekendCloseTimeServer  = "20:45";  // Horario do servidor (sexta-feira) para fechar
input bool   InpEnableManualNewsFilter  = false;    // Habilitar bloqueio manual via CSV
input string InpManualNewsFile          = "FX_AdaptiveTickMomentum_HFT\\manual_news.csv"; // Caminho em MQL5\Files

//====================================================================
// 06 | EXECUCAO
//====================================================================
input group "====== 06 | EXECUCAO ======"
input bool   InpUseAsyncOrders         = false; // Usar OrderSendAsync
input double InpMaxSlippagePips        = 1.5;   // Desvio maximo permitido (pips)
input int    InpOrderDedupWindowMs     = 300;   // Janela de deduplicacao de requisicoes

//====================================================================
// 07 | GESTAO DE RISCO
//====================================================================
input group "====== 07 | GESTAO DE RISCO ======"
input bool   InpAllowLiveTrading       = false; // Habilita envio real de ordens
input int    InpMaxOpenPositions       = 1;     // Posicoes abertas simultaneas
input int    InpMaxPendingOrders       = 1;     // Requisicoes pendentes simultaneas
input double InpLotSize                = 0.01;  // Lote por posicao (nunca aumenta apos perda)
input int    InpMaxConsecutiveErrors   = 3;     // Erros consecutivos antes de HALT

//====================================================================
// 08 | STOP LOSS (desativado)
//====================================================================
input group "====== 08 | STOP LOSS (desativado) ======"
input bool   InpUseStopLoss            = false; // Usar Stop Loss de preco (padrao: desativado)
input double InpStopLossPips           = 15.0;  // Distancia do SL em pips (se ativado)

//====================================================================
// 09 | PROFIT / ALVO
//====================================================================
input group "====== 09 | PROFIT / ALVO ======"
input int    InpExitMode               = 5;     // 0=FIXED 1=ADAPTIVE_VOL 2=MOMENTUM_LOSS 3=ACCEL_REVERSAL 4=TIME_STOP 5=HYBRID
input double InpTargetPipsFixed        = 3.0;   // Alvo fixo minimo (pips)
input double InpTargetAtrMultiple      = 1.5;   // Multiplicador sobre volatilidade para alvo adaptativo
input double InpTargetCeilingPips      = 12.0;  // Teto do alvo adaptativo (pips)
input double InpTargetFloorPips        = 2.0;   // Piso do alvo adaptativo (pips)
input int    InpMaxHoldingSeconds      = 90;    // Time-stop maximo (segundos), 0=desliga
input double InpMomentumFadeThreshold  = 0.30;  // Eficiencia direcional minima antes de considerar momentum morto

//====================================================================
// 11 | LIMITES DIARIOS
//====================================================================
input group "====== 11 | LIMITES DIARIOS ======"
input bool   InpEnableDailyLossGuard   = true;  // Guarda de perda diaria (obrigatoria para conta real)
input double InpMaxDailyLossPct        = 2.0;   // Perda diaria maxima (% do equity do dia)
input double InpMaxDailyLossMoney      = 0.0;   // Perda diaria maxima em dinheiro (0 = nao usar)
input int    InpMaxTradesPerDay        = 0;     // Maximo de operacoes completas por dia (0 = sem limite artificial)

//====================================================================
// 12 | PAINEL
//====================================================================
input group "====== 12 | PAINEL ======"
input bool   InpEnablePanel            = true;  // Exibir painel no grafico

//====================================================================
// 13 | TELEMETRIA / CSV / LOGS
//====================================================================
input group "====== 13 | TELEMETRIA / CSV / LOGS ======"
input bool   InpWriteTelemetry         = true;  // Gravar CSVs obrigatorios
input int    InpHealthLogPeriodMs      = 1000;  // Periodo do log de saude (ms)

//====================================================================
// 14 | AVANCADO / DIAGNOSTICO
//====================================================================
input group "====== 14 | AVANCADO / DIAGNOSTICO ======"
input bool   InpEnableFibonacciContext = false; // Fibonacci auxiliar (nunca abre operacao sozinho)
input double InpFibMinSwingPips        = 8.0;   // Deslocamento minimo (pips) para reconhecer impulso
input bool   InpVerboseInit            = true;  // Log detalhado no INIT
input int    InpTimerPeriodMs          = 100;   // Periodo do OnTimer

//====================================================================
// Estado global
//====================================================================
SFXParams              g_p;
CFXTickDrain            g_drain;
CFXQuoteFeatures        g_quote;
CFXMidRing              g_midring;
CFXMomentumEngine       g_momentum;
CFXVolatilityEngine     g_vol;
CFXSpreadEngine         g_spread;
CFXRegimeClassifier     g_regime_cls;
CFXFibonacciContext     g_fib;
CFXSignalEngine         g_signal;
CFXEntryEngine          g_entry;
CFXExitEngine           g_exit;
CFXRiskManager          g_risk;
CFXSessionManager       g_session;
CFXManualNewsFilter     g_news;
CFXExecutionEngine      g_exec;
CFXPositionManager      g_posmgr;
CFXStateMachine         g_sm;
CFXTelemetry            g_tel;
CFXPanel                g_panel;

double   g_pip_size;
ENUM_FX_BLOCK_REASON g_last_block = FX_BLOCK_NONE;

bool     g_entry_pending;
string   g_pending_signal_id;
ENUM_FX_SIDE g_pending_side;

bool     g_exit_pending;

bool     g_have_position;
double   g_pos_entry_price;
ulong    g_pos_ticket = 0;
long     g_pos_entry_msc;
ENUM_FX_SIDE g_pos_side;
double   g_pos_volume;
string   g_pos_signal_id;
ENUM_FX_REGIME g_pos_entry_regime;
double   g_pos_mae_pips, g_pos_mfe_pips;
int      g_reentries_done;
bool     g_closed_since_last_signal;

int      g_trades_today;
int      g_wins_today;
datetime g_trades_day_tag = 0;
long     g_last_health_log_msc;
ENUM_FX_REGIME g_last_regime = FX_RG_RANGE_CHOP;
double   g_last_long_score = 0.0;
double   g_last_short_score = 0.0;

double NormalizeEntryVolume(const double requested);

//+------------------------------------------------------------------+
void FillParamsFromInputs()
  {
   g_p.WarmupTicks = InpWarmupTicks;
   g_p.MinTicksPerSecond = InpMinTicksPerSecond;
   g_p.MaxTickAgeMs = InpMaxTickAgeMs;

   g_p.WeightMomentumShort = InpWeightMomentumShort;
   g_p.WeightMomentumMedium = InpWeightMomentumMedium;
   g_p.WeightAcceleration = InpWeightAcceleration;
   g_p.WeightEfficiency = InpWeightEfficiency;
   g_p.WeightPersistence = InpWeightPersistence;
   g_p.WeightRegimeVol = InpWeightRegimeVol;
   g_p.LongScoreThreshold = InpLongScoreThreshold;
   g_p.ShortScoreThreshold = InpShortScoreThreshold;
   g_p.MinDirectionalEdge = InpMinDirectionalEdge;
   g_p.MinFeatureCoverage = InpMinFeatureCoverage;
   g_p.SignalCooldownMs = InpSignalCooldownMs;
   g_p.MaxReentries = InpMaxReentries;

   g_p.MaxSpreadPips = InpMaxSpreadPips;
   g_p.MaxSpreadVsVolRatio = InpMaxSpreadVolRatio;
   g_p.MinVolatilityPips = InpMinVolatilityPips;
   g_p.MaxVolatilityPips = InpMaxVolatilityPips;
   g_p.MinTicksInWindow = InpMinTicksInWindow;
   g_p.ShockReturnPips = InpShockReturnPips;

   g_p.EnableFibonacciContext = InpEnableFibonacciContext;
   g_p.FibMinSwingPips = InpFibMinSwingPips;

   g_p.ExitMode = (ENUM_FX_EXIT_MODE)InpExitMode;
   g_p.TargetPipsFixed = InpTargetPipsFixed;
   g_p.TargetAtrMultiple = InpTargetAtrMultiple;
   g_p.TargetCeilingPips = InpTargetCeilingPips;
   g_p.TargetFloorPips = InpTargetFloorPips;
   g_p.MaxHoldingSeconds = InpMaxHoldingSeconds;
   g_p.MomentumFadeThreshold = InpMomentumFadeThreshold;

   g_p.AllowLiveTrading = InpAllowLiveTrading;
   g_p.MaxOpenPositions = InpMaxOpenPositions;
   g_p.MaxPendingOrders = InpMaxPendingOrders;
   g_p.LotSize = InpLotSize;
   g_p.EnableStopLoss = InpUseStopLoss;
   g_p.StopLossPips = InpStopLossPips;
   g_p.EnableDailyLossGuard = InpEnableDailyLossGuard;
   g_p.MaxDailyLossPct = InpMaxDailyLossPct;
   g_p.MaxDailyLossMoney = InpMaxDailyLossMoney;
   g_p.MaxConsecutiveErrors = InpMaxConsecutiveErrors;
   g_p.MaxSlippagePips = InpMaxSlippagePips;
   g_p.ForceCloseBeforeWeekend = InpForceCloseBeforeWeekend;
   g_p.WeekendCloseTimeServer = InpWeekendCloseTimeServer;

   g_p.UseAsyncOrders = InpUseAsyncOrders;
   g_p.MagicNumber = InpMagicNumber;
  }

long MsNow() { return (long)TimeTradeServer()*1000 + (long)(GetTickCount()%1000); }

//+------------------------------------------------------------------+
int OnInit()
  {
   FillParamsFromInputs();
   g_pip_size = FX_PipSize(_Symbol);
   if(g_pip_size<=0)
     {
      Print("FX_AdaptiveTickMomentum_HFT: pip size invalido para ", _Symbol, " - abortando.");
      return INIT_FAILED;
     }

   if(g_p.AllowLiveTrading)
     {
      string reason;
      if(!g_risk.AllowedToArmLiveTrading(g_p, reason))
        {
         PrintFormat("FX_AdaptiveTickMomentum_HFT: AllowLiveTrading=true recusado. Motivo: %s.", reason);
         return INIT_FAILED;
        }
     }

   g_drain.Init(_Symbol);
   g_quote.Init(_Symbol);
   g_midring.Init();
   g_fib.Init(g_pip_size);
   g_signal.Init();
   g_entry.Init();
   g_risk.Init();
   g_session.Init(_Symbol);
   g_spread.Init();
   g_exec.Init(_Symbol, g_p.MagicNumber);
   g_posmgr.Init(_Symbol, g_p.MagicNumber);
   g_sm.Init();
   g_tel.Init(_Symbol, InpWriteTelemetry);
   g_panel.Init(_Symbol, g_p.MagicNumber, InpEnablePanel);

   g_news.Init();
   if(InpEnableManualNewsFilter)
     {
      if(!g_news.LoadFromFile(InpManualNewsFile))
        {
         PrintFormat("FX_AdaptiveTickMomentum_HFT: filtro manual de noticias malformado (%s). Corrija o CSV antes de operar com o filtro habilitado.",
                     g_news.LastError());
         return INIT_FAILED;
        }
      if(g_news.LastError()!="")
         PrintFormat("FX_AdaptiveTickMomentum_HFT: filtro manual de noticias: %s", g_news.LastError());
     }

   g_entry_pending=false; g_exit_pending=false; g_have_position=false;
   g_reentries_done=0; g_closed_since_last_signal=true;
   g_trades_today=0; g_wins_today=0; g_last_health_log_msc=0;

   g_sm.TrySetState(FX_ST_CAPABILITY_CHECK, "boot", MsNow());
   double bid0, ask0;
   if(!g_drain.LatestQuote(bid0, ask0))
     {
      g_sm.TrySetState(FX_ST_HALTED, "no_quote", MsNow());
      Print("FX_AdaptiveTickMomentum_HFT: sem cotacao disponivel no boot. EA permanecera HALTED.");
     }
   else
      g_sm.TrySetState(FX_ST_WARMUP, "capability_ok", MsNow());

   if(!EventSetMillisecondTimer(MathMax(50, InpTimerPeriodMs)))
     {
      Print("FX_AdaptiveTickMomentum_HFT: falha ao criar timer. erro=", GetLastError());
      return INIT_FAILED;
     }

   if(InpVerboseInit)
      PrintFormat("FX_AdaptiveTickMomentum_HFT INIT symbol=%s magic=%I64u pip_size=%.8f "
                  "AllowLiveTrading=%s EnableDailyLossGuard=%s",
                  _Symbol, g_p.MagicNumber, g_pip_size, g_p.AllowLiveTrading?"true":"false",
                  g_p.EnableDailyLossGuard?"true":"false");

   return INIT_SUCCEEDED;
  }

//+------------------------------------------------------------------+
void OnDeinit(const int reason)
  {
   EventKillTimer();
   g_tel.FlushAll();
   g_tel.Deinit();
   g_panel.Deinit();
  }

//+------------------------------------------------------------------+
SFXFeatureSet BuildFeatureSet()
  {
   SFXFeatureSet f;
   ZeroMemory(f);
   f.time_msc = MsNow();

   double bid, ask;
   f.quote_valid = g_drain.LatestQuote(bid, ask);
   f.bid = bid; f.ask = ask;
   f.mid = f.quote_valid ? (bid+ask)/2.0 : 0.0;
   f.spread_pips = f.quote_valid ? g_quote.SpreadPips(bid, ask) : DBL_MAX;

   SFXMomentumResult mr = g_momentum.Compute(g_midring, g_pip_size, InpMomentumWindowShortMs, InpMomentumWindowMediumMs);
   f.return_ticks_short = mr.return_pips_short;
   f.velocity_short = mr.velocity_short;
   f.velocity_medium = mr.velocity_medium;
   f.acceleration = mr.acceleration;
   f.directional_efficiency = mr.directional_efficiency;
   f.persistence_ratio = mr.persistence_ratio;
   f.momentum_ok = mr.ok;

   SFXVolatilityResult vr = g_vol.Compute(g_midring, g_pip_size, InpMomentumWindowMediumMs,
                                           InpMinVolatilityPips, InpMaxVolatilityPips, InpShockVolatilityPips,
                                           InpShockReturnPips);
   f.volatility_pips = vr.stdev_pips;
   f.volatility_ok = vr.ok;

   f.data_stale = (g_drain.TickAgeMs() > g_p.MaxTickAgeMs);
   f.data_shock = vr.ok && vr.jump_detected;

   int n_valid=0, n_total=2;
   if(f.momentum_ok) n_valid++;
   if(f.volatility_ok) n_valid++;
   f.feature_coverage = (double)n_valid/(double)n_total;

   return f;
  }

//+------------------------------------------------------------------+
double EstimatedCostMoney(const double volume)
  {
   double bid, ask;
   if(!g_drain.LatestQuote(bid, ask))
      return 0.0;
   double spread_pips = g_quote.SpreadPips(bid, ask);
   double tick_value = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE);
   double tick_size = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   if(tick_size<=0) return 0.0;
   double pips_in_ticks = g_pip_size/tick_size;
   return spread_pips*pips_in_ticks*tick_value*volume;
  }

double NormalizeEntryVolume(const double requested)
  {
   double step = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
   double vmin = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
   double vmax = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
   double v = MathMax(vmin, MathMin(vmax, requested));
   if(step>0) v = MathRound(v/step)*step;
   return v;
  }

//+------------------------------------------------------------------+
void TryEnter(const SFXFeatureSet &f, const ENUM_FX_REGIME regime, const SFXScoreResult &score)
  {
   if(g_have_position || g_entry_pending)
      return;
   if(!g_sm.CanTrade())
      return;
   if(InpMaxTradesPerDay>0 && g_trades_today>=InpMaxTradesPerDay)
     { g_last_block = FX_BLOCK_COOLDOWN; return; }

   string news_reason;
   bool news_blocked = InpEnableManualNewsFilter && g_news.IsBlocked(TimeTradeServer(), _Symbol, news_reason);

   SFXGateInputs g;
   g.quote_valid = f.quote_valid;
   g.tick_age_ms = g_drain.TickAgeMs();
   g.max_tick_age_ms = g_p.MaxTickAgeMs;
   g.ticks_in_window = g_drain.TicksInWindow(InpMomentumWindowShortMs);
   g.min_ticks_in_window = g_p.MinTicksInWindow;
   g.spread_vol_ratio = g_spread.SpreadVolRatio(f.spread_pips, f.volatility_pips);
   g.max_spread_vol_ratio = g_p.MaxSpreadVsVolRatio;
   g.session_open = g_session.IsSessionOpen(TimeTradeServer()) && !g_session.IsWeekendClosed(TimeTradeServer());
   g.manual_news_blocked = news_blocked;
   g.weekend_blocked = g_session.IsWeekendCloseTime(TimeTradeServer(), g_p.ForceCloseBeforeWeekend, g_p.WeekendCloseTimeServer);
   g.can_open_new_position = g_risk.CanOpenNewPosition(g_p) && !g_posmgr.HasExternalConflict();
   g.risk_halted = g_risk.IsHalted();
   g.warmup_done = (g_sm.State()!=FX_ST_WARMUP);
   g.reentries_done = g_reentries_done;
   g.max_reentries = g_p.MaxReentries;
   g.closed_since_last_signal = g_closed_since_last_signal;

   SFXEntryDecision d = g_entry.Evaluate(f, regime, score, g_p, g, g_midring, g_pip_size, f.time_msc);
   g_last_block = d.block_reason;

   g_tel.WriteDecision(f.time_msc, _Symbol, d.signal_id, regime, score.long_score, score.short_score,
                        score.coverage, f.quote_valid?"OK":"DEGRADED", f.spread_pips, g_p.TargetPipsFixed,
                        EstimatedCostMoney(g_p.LotSize), d.should_enter?"ENTER":"BLOCK", d.block_reason,
                        d.should_enter?(string)(int)d.strategy:"", g_p.EnableFibonacciContext && g_fib.HasSwing());

   if(!d.should_enter)
      return;
   if(!g_signal.AllowNewSignal(d.side, f.time_msc, g_p.SignalCooldownMs))
      return;

   double volume = NormalizeEntryVolume(g_p.LotSize);
   if(volume<=0)
      return;

   if(!g_p.AllowLiveTrading)
     {
      g_signal.RegisterSignal(d.side, f.time_msc);
      return;
     }

   if(g_exec.IsDuplicateRequest(d.signal_id, f.time_msc, InpOrderDedupWindowMs))
      return;

   SFXExecResult r = g_exec.SendMarketOrder(d.side, volume, g_p.MaxSlippagePips, g_pip_size,
                                             InpOrderComment+":"+d.signal_id, g_p.UseAsyncOrders);

   g_tel.WriteOrder(d.signal_id, d.signal_id, r.request_time_msc, _Symbol, d.side==FX_SIDE_BUY?"BUY":"SELL",
                     volume, r.price_requested, "MARKET", g_p.UseAsyncOrders?"ASYNC":"SYNC", g_p.UseAsyncOrders,
                     r.retcode, 0, r.order_ticket, r.sent_ok?"SENT":"REJECTED");

   bool accepted = r.sent_ok && (r.retcode==TRADE_RETCODE_DONE || r.retcode==TRADE_RETCODE_PLACED ||
                                   r.retcode==TRADE_RETCODE_DONE_PARTIAL || (g_p.UseAsyncOrders && r.retcode==0));
   if(!accepted)
     { g_risk.RegisterExecutionError(g_p); return; }

   g_risk.RegisterExecutionSuccess();
   g_signal.RegisterSignal(d.side, f.time_msc);
   g_entry_pending = true;
   g_pending_signal_id = d.signal_id;
   g_pending_side = d.side;
   g_pos_entry_regime = regime;
   g_sm.TrySetState(FX_ST_ENTRY_PENDING, "order_sent:"+d.signal_id, f.time_msc);
  }

//+------------------------------------------------------------------+
void TryExit(const SFXFeatureSet &f, const ENUM_FX_REGIME regime)
  {
   if(!g_have_position || g_exit_pending)
      return;

   double move_pips = (g_pos_side==FX_SIDE_BUY) ? (f.mid-g_pos_entry_price)/g_pip_size
                                                  : (g_pos_entry_price-f.mid)/g_pip_size;
   g_pos_mfe_pips = MathMax(g_pos_mfe_pips, move_pips);
   g_pos_mae_pips = MathMin(g_pos_mae_pips, move_pips);

   SFXExitDecision d = g_exit.Evaluate(g_pos_side, g_pos_entry_price, f, g_p, g_pos_entry_msc, f.time_msc,
                                        g_pip_size, f.volatility_pips);
   if(!d.should_exit)
      return;
   if(!g_p.AllowLiveTrading)
      return;

   SFXExecResult r = g_exec.CloseByVolume(g_pos_side, g_pos_volume, g_p.MaxSlippagePips, g_pip_size,
                                           InpOrderComment+":EXIT:"+d.reason, g_p.UseAsyncOrders, g_pos_ticket);
   g_tel.WriteOrder("EXIT-"+g_pos_signal_id, g_pos_signal_id, f.time_msc, _Symbol,
                     g_pos_side==FX_SIDE_BUY?"SELL":"BUY", g_pos_volume, r.price_requested, "MARKET",
                     g_p.UseAsyncOrders?"ASYNC":"SYNC", g_p.UseAsyncOrders, r.retcode, 0, r.order_ticket,
                     r.sent_ok?"SENT":"REJECTED");

   bool accepted = r.sent_ok && (r.retcode==TRADE_RETCODE_DONE || r.retcode==TRADE_RETCODE_PLACED ||
                                   r.retcode==TRADE_RETCODE_DONE_PARTIAL || (g_p.UseAsyncOrders && r.retcode==0));
   if(!accepted)
     { g_risk.RegisterExecutionError(g_p); return; }

   g_risk.RegisterExecutionSuccess();
   g_exit_pending = true;
   g_sm.TrySetState(FX_ST_EXIT_PENDING, d.reason, f.time_msc);
  }

//+------------------------------------------------------------------+
void OnTick()
  {
   g_drain.DrainTicks();
   double bid, ask;
   if(g_drain.LatestQuote(bid, ask))
      g_midring.Push(MsNow(), bid, ask);

   SFXFeatureSet f = BuildFeatureSet();

   if(g_p.EnableFibonacciContext && f.momentum_ok)
      g_fib.Update(f.time_msc, f.mid, f.return_ticks_short, f.directional_efficiency, g_p.FibMinSwingPips, 0.6);

   g_spread.Push(f.spread_pips==DBL_MAX ? 0.0 : f.spread_pips);

   SFXVolatilityResult vr_for_class = g_vol.Compute(g_midring, g_pip_size, InpMomentumWindowMediumMs,
                                                     InpMinVolatilityPips, InpMaxVolatilityPips,
                                                     InpShockVolatilityPips, InpShockReturnPips);

   bool symbol_change = g_session.DetectSymbolChange();
   ENUM_FX_REGIME regime = g_regime_cls.Classify(f, vr_for_class.vol_class, vr_for_class.jump_detected,
                                                  g_p.MaxSpreadPips, g_p.MinTicksInWindow,
                                                  g_drain.TicksInWindow(InpMomentumWindowShortMs), symbol_change);
   g_last_regime = regime;

   g_risk.RollDayIfNeeded(TimeTradeServer());
   {
      MqlDateTime dtd; TimeToStruct(TimeTradeServer(), dtd);
      datetime day_tag = StringToTime(StringFormat("%04d.%02d.%02d", dtd.year, dtd.mon, dtd.day));
      if(day_tag != g_trades_day_tag)
        { g_trades_day_tag = day_tag; g_trades_today=0; g_wins_today=0; }
   }
   bool daily_hit = g_risk.CheckDailyLossGuard(g_p);

   bool weekend_block = g_session.IsWeekendCloseTime(TimeTradeServer(), g_p.ForceCloseBeforeWeekend, g_p.WeekendCloseTimeServer) ||
                         g_session.IsWeekendClosed(TimeTradeServer());

   SFXPositionState ps = g_posmgr.Reconcile();
   if(ps.has_position != g_have_position)
     {
      bool was_open = g_have_position;
      g_have_position = ps.has_position;
      if(g_have_position)
        {
         g_pos_side = ps.side; g_pos_volume = ps.volume; g_pos_entry_price = ps.avg_price;
         g_pos_ticket = ps.ticket;
         g_pos_entry_msc = ps.open_time_msc>0?ps.open_time_msc:f.time_msc;
         g_pos_mae_pips=0; g_pos_mfe_pips=0;
         g_entry_pending=false;
         g_sm.TrySetState(FX_ST_POSITION_OPEN, "reconciled_open", f.time_msc);
        }
      else if(was_open)
        {
         // Rede de seguranca: a posicao fechou de fato (reconciliada aqui) mas
         // OnTradeTransaction pode nao ter processado o fechamento (ex.: deal
         // ainda nao disponivel no momento do evento). Nunca presumir estado:
         // reconcilia e recupera mesmo sem a confirmacao via transacao.
         double net_profit, commission, swap; int deal_count;
         g_posmgr.SumDealsSince((datetime)(g_pos_entry_msc/1000), net_profit, commission, swap, deal_count);
         if(g_exit_pending || g_sm.State()==FX_ST_POSITION_OPEN || g_sm.State()==FX_ST_EXIT_PENDING)
           {
            long holding_ms = f.time_msc - g_pos_entry_msc;
            g_tel.WriteTrade(g_pos_signal_id, g_pos_signal_id, _Symbol, (datetime)(g_pos_entry_msc/1000), TimeCurrent(),
                              g_pos_side==FX_SIDE_BUY?"BUY":"SELL", g_pos_volume, g_pos_entry_price, f.mid,
                              net_profit-commission-swap, commission, 0.0, swap, 0.0, net_profit, holding_ms,
                              g_pos_mae_pips, g_pos_mfe_pips, "EXECUTED_RECONCILED", g_pos_entry_regime,
                              g_last_regime, 0.0);
            g_trades_today++;
            if(net_profit>0) g_wins_today++;
            // Encerramento confirmado: zera o contador de reentradas. O limite
            // de MaxReentries existe para nao reabrir repetidamente dentro do
            // MESMO episodio de momentum; sem rastreamento de episodio
            // implementado, incrementar aqui sem nunca resetar travaria o EA
            // para sempre apos N trades totais - bug real ja observado.
            g_reentries_done = 0;
           }
         g_pos_ticket = 0; g_pos_volume = 0; g_pos_side = FX_SIDE_NONE;
         g_entry_pending=false; g_exit_pending=false; g_closed_since_last_signal=true;
         g_sm.TrySetState(FX_ST_COOLDOWN, "reconciled_close", f.time_msc);
         g_sm.TrySetState(FX_ST_READY, "cooldown_done", f.time_msc);
        }
     }
   else if(g_have_position)
      g_pos_volume = ps.volume;

   if(daily_hit && g_have_position && g_p.AllowLiveTrading && !g_exit_pending)
     {
      SFXExecResult r = g_exec.CloseByVolume(g_pos_side, g_pos_volume, g_p.MaxSlippagePips, g_pip_size,
                                              InpOrderComment+":DAILY_LOSS", g_p.UseAsyncOrders, g_pos_ticket);
      g_tel.WriteOrder("DLOSS-"+g_pos_signal_id, g_pos_signal_id, f.time_msc, _Symbol,
                        g_pos_side==FX_SIDE_BUY?"SELL":"BUY", g_pos_volume, r.price_requested, "MARKET",
                        g_p.UseAsyncOrders?"ASYNC":"SYNC", g_p.UseAsyncOrders, r.retcode, 0, r.order_ticket, "DAILY_LOSS_FLATTEN");
      g_exit_pending = true;
      g_sm.TrySetState(FX_ST_EXIT_PENDING, "DAILY_LOSS", f.time_msc);
     }

   if(weekend_block && g_have_position && g_p.AllowLiveTrading && !g_exit_pending)
     {
      SFXExecResult r = g_exec.CloseByVolume(g_pos_side, g_pos_volume, g_p.MaxSlippagePips, g_pip_size,
                                              InpOrderComment+":WEEKEND_CLOSE", g_p.UseAsyncOrders, g_pos_ticket);
      g_tel.WriteOrder("WEND-"+g_pos_signal_id, g_pos_signal_id, f.time_msc, _Symbol,
                        g_pos_side==FX_SIDE_BUY?"SELL":"BUY", g_pos_volume, r.price_requested, "MARKET",
                        g_p.UseAsyncOrders?"ASYNC":"SYNC", g_p.UseAsyncOrders, r.retcode, 0, r.order_ticket, "WEEKEND_CLOSE");
      g_exit_pending = true;
      g_sm.TrySetState(FX_ST_EXIT_PENDING, "WEEKEND_CLOSE", f.time_msc);
     }

   if(g_sm.State()==FX_ST_WARMUP)
     {
      if(g_drain.TicksSeen()>=g_p.WarmupTicks)
         g_sm.TrySetState(FX_ST_READY, "warmup_done", f.time_msc);
     }
   else if(g_sm.State()==FX_ST_HALTED)
     {
      double b,a;
      if(!g_risk.IsHalted() && g_drain.LatestQuote(b,a))
         g_sm.TrySetState(FX_ST_WARMUP, "halt_cleared", f.time_msc);
     }
   else if(g_risk.IsHalted() && !g_have_position && !g_entry_pending)
      g_sm.TrySetState(FX_ST_HALTED, g_risk.HaltReason(), f.time_msc);

   if(g_have_position)
     {
      if(!weekend_block && !daily_hit)
         TryExit(f, regime);
     }
   else if(!weekend_block && !daily_hit && g_sm.State()==FX_ST_READY)
     {
      SFXScoreResult score = g_signal.Compute(f, g_p, vr_for_class.vol_class, g_fib);
      g_last_long_score = score.long_score;
      g_last_short_score = score.short_score;
      TryEnter(f, regime, score);
     }

   g_tel.WriteMarketEvent(f.time_msc, _Symbol, f, regime);
  }

//+------------------------------------------------------------------+
void OnTimer()
  {
   g_tel.FlushAll();

   long now = MsNow();
   if(now - g_last_health_log_msc >= InpHealthLogPeriodMs)
     {
      double b,a; bool qv = g_drain.LatestQuote(b,a);
      g_tel.WriteHealth(now, g_sm.State(), g_drain.TickAgeMs(), g_drain.TicksSeen(), g_drain.LastCopyBacklog(),
                         0, 0, qv, 0, 0, qv?g_quote.SpreadPips(b,a):0.0, 0.0, g_risk.ConsecutiveErrors(), 0.0,
                         g_risk.HaltReason());
      g_last_health_log_msc = now;
     }

   if(InpEnablePanel)
     {
      double b,a; double spread = g_drain.LatestQuote(b,a) ? g_quote.SpreadPips(b,a) : 0.0;
      g_panel.Update(EnumToString(g_sm.State()), spread, g_p.MaxSpreadPips, g_last_regime, g_last_long_score,
                      g_last_short_score, g_pos_volume, g_have_position?g_pos_side:FX_SIDE_NONE, 0.0,
                      g_trades_today, g_trades_today>0?(double)g_wins_today/g_trades_today:0.0,
                      (string)(int)g_last_block);
     }
  }

//+------------------------------------------------------------------+
void OnChartEvent(const int id, const long &lparam, const double &dparam, const string &sparam)
  {
   g_panel.HandleChartEvent(id, sparam);
  }

//+------------------------------------------------------------------+
void OnTradeTransaction(const MqlTradeTransaction &trans, const MqlTradeRequest &request, const MqlTradeResult &result)
  {
   if(trans.symbol != _Symbol)
      return;
   if(trans.type != TRADE_TRANSACTION_DEAL_ADD)
      return;

   ulong deal = trans.deal;
   // Forca sincronizar o cache de historico antes de ler o deal: sem isso,
   // HistoryDealGetInteger pode retornar 0 para um deal recem-adicionado
   // (observado no Strategy Tester), fazendo o filtro de magic falhar sempre
   // e o EA nunca reconciliar via transacao (so pela rede de seguranca).
   HistorySelect(0, TimeCurrent());
   if((long)HistoryDealGetInteger(deal, DEAL_MAGIC) != (long)g_p.MagicNumber)
      return;

   long now = MsNow();
   double price = HistoryDealGetDouble(deal, DEAL_PRICE);
   double volume = HistoryDealGetDouble(deal, DEAL_VOLUME);
   double commission = HistoryDealGetDouble(deal, DEAL_COMMISSION);
   double swap = HistoryDealGetDouble(deal, DEAL_SWAP);
   double profit = HistoryDealGetDouble(deal, DEAL_PROFIT);
   long entry = HistoryDealGetInteger(deal, DEAL_ENTRY);
   ulong order_ticket = (ulong)HistoryDealGetInteger(deal, DEAL_ORDER);
   long position_id = (long)HistoryDealGetInteger(deal, DEAL_POSITION_ID);
   string side = (HistoryDealGetInteger(deal, DEAL_TYPE)==DEAL_TYPE_BUY) ? "BUY" : "SELL";

   g_tel.WriteDeal(deal, order_ticket, position_id, entry==DEAL_ENTRY_IN?"IN":"OUT", TimeCurrent(), _Symbol,
                    side, volume, price, commission, 0.0, swap, profit, profit+commission+swap, 0.0);

   SFXPositionState ps = g_posmgr.Reconcile();

   if(entry==DEAL_ENTRY_IN && !g_have_position)
     {
      g_have_position = true;
      g_pos_side = ps.side; g_pos_volume = ps.volume; g_pos_entry_price = ps.avg_price;
      g_pos_ticket = ps.ticket;
      g_pos_entry_msc = now; g_pos_mae_pips=0; g_pos_mfe_pips=0;
      g_pos_signal_id = g_pending_signal_id;
      g_entry_pending = false;
      g_closed_since_last_signal = false;
      g_sm.TrySetState(FX_ST_POSITION_OPEN, "deal_in", now);
     }
   else if(entry==DEAL_ENTRY_OUT && ps.has_position==false && g_have_position)
     {
      long holding_ms = now - g_pos_entry_msc;
      g_tel.WriteTrade(g_pos_signal_id, g_pos_signal_id, _Symbol, (datetime)(g_pos_entry_msc/1000), TimeCurrent(),
                        g_pos_side==FX_SIDE_BUY?"BUY":"SELL", g_pos_volume, g_pos_entry_price, price, profit,
                        commission, 0.0, swap, 0.0, profit+commission+swap, holding_ms, g_pos_mae_pips,
                        g_pos_mfe_pips, "EXECUTED", g_pos_entry_regime, g_pos_entry_regime, 0.0);

      g_trades_today++;
      if(profit+commission+swap>0) g_wins_today++;

      g_have_position=false; g_exit_pending=false; g_closed_since_last_signal=true;
      g_reentries_done=0; // ver comentario na rede de seguranca de reconciliacao
      g_pos_ticket = 0;
      g_sm.TrySetState(FX_ST_COOLDOWN, "deal_out", now);
      g_sm.TrySetState(FX_ST_READY, "cooldown_done", now);
     }
  }
//+------------------------------------------------------------------+
