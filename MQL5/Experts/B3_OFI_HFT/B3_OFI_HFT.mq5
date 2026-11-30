//+------------------------------------------------------------------+
//|                                                   B3_OFI_HFT.mq5   |
//|  Motor de microestrutura B3 (WIN/WDO): OFI, book imbalance,      |
//|  microprice, fluxo agressor e resposta de preco.                 |
//|  Independente do produto Forex. Um simbolo por instancia.        |
//+------------------------------------------------------------------+
#property copyright "LZ Trading"
#property version   "1.00"
#property strict
#property description "HFT B3 - Order Flow Intelligence (WIN/WDO). AllowLiveTrading=false por padrao."

#include <B3OFIHFT/Config.mqh>
#include <B3OFIHFT/MarketData.mqh>
#include <B3OFIHFT/BookFeatures.mqh>
#include <B3OFIHFT/OFICalculator.mqh>
#include <B3OFIHFT/AggressorFlow.mqh>
#include <B3OFIHFT/PriceResponse.mqh>
#include <B3OFIHFT/RegimeClassifier.mqh>
#include <B3OFIHFT/FibonacciContext.mqh>
#include <B3OFIHFT/SignalEngine.mqh>
#include <B3OFIHFT/EntryEngine.mqh>
#include <B3OFIHFT/ExitEngine.mqh>
#include <B3OFIHFT/RiskManager.mqh>
#include <B3OFIHFT/SessionManager.mqh>
#include <B3OFIHFT/ExecutionEngine.mqh>
#include <B3OFIHFT/PositionManager.mqh>
#include <B3OFIHFT/StateMachine.mqh>
#include <B3OFIHFT/Telemetry.mqh>
#include <B3OFIHFT/Panel.mqh>

//====================================================================
// 01 | IDENTIFICACAO
//====================================================================
input group "====== 01 | IDENTIFICACAO ======"
input ulong  InpMagicNumber       = 530100;     // Magic number exclusivo desta instancia
input string InpOrderComment      = "B3OFIHFT"; // Comentario das ordens (+ SignalId)

//====================================================================
// 02 | SIMBOLO E DADOS
//====================================================================
input group "====== 02 | SIMBOLO E DADOS ======"
input bool   InpRequireDOM             = true;  // Exigir DOM valido para modo FULL/DOM_ONLY
input bool   InpAllowDegradedTickMode  = false; // Permitir operar so com ticks (modo degradado, identificado)
input int    InpDepthLevels            = 5;     // Niveis de profundidade usados (L1/L3/L5)
input int    InpWarmupSnapshots        = 50;    // Snapshots de book minimos antes de READY
input int    InpWarmupTicks            = 100;   // Ticks minimos antes de READY

//====================================================================
// 03 | ESTRATEGIA / SINAL
//====================================================================
input group "====== 03 | ESTRATEGIA / SINAL ======"
input int    InpOfiWindowMs            = 2000;  // Janela de tempo para fluxo agressor/OFI (ms)
input double InpWeightOFI              = 0.35;  // Peso OFI no score (semente de pesquisa)
input double InpWeightDepthImbalance   = 0.20;  // Peso Depth Imbalance
input double InpWeightMicroprice       = 0.15;  // Peso Microprice Displacement
input double InpWeightAggressorDelta   = 0.20;  // Peso Aggressor Delta
input double InpWeightTickMomentum     = 0.10;  // Peso Tick Momentum / resposta de preco
input double InpLongScoreThreshold     = 0.72;  // Limiar LongScore para candidata de compra
input double InpShortScoreThreshold    = 0.72;  // Limiar ShortScore para candidata de venda
input double InpMinDirectionalEdge     = 0.08;  // Margem minima sobre o score oposto
input double InpMinFeatureCoverage     = 0.60;  // Cobertura minima de features validas no score
input int    InpSignalCooldownMs       = 1500;  // Cooldown entre sinais (histerese), ms
input int    InpMaxReentries           = 2;     // Reentradas maximas por episodio de sinal

//====================================================================
// 04 | FILTROS
//====================================================================
input group "====== 04 | FILTROS ======"
input double InpMaxSpreadTicks         = 3.0;   // Spread maximo em ticks
input double InpMinVolatilityTicks     = 0.2;   // Volatilidade minima (ticks/seg, abs velocidade)
input double InpMaxVolatilityTicks     = 15.0;  // Volatilidade maxima
input int    InpMinEventsInWindow      = 5;     // Minimo de eventos/negocios na janela do OFI
input int    InpMaxTickAgeMs           = 3000;  // Idade maxima do ultimo tick
input int    InpMaxBookAgeMs           = 3000;  // Idade maxima do ultimo snapshot de book
input double InpShockVelocityTicksSec  = 25.0;  // Velocidade que caracteriza choque
input double InpVacuumDepthDropPct     = 0.6;   // Queda de profundidade (fracao) que caracteriza vacuo

//====================================================================
// 05 | HORARIOS E SESSOES
//====================================================================
input group "====== 05 | HORARIOS E SESSOES ======"
input string InpManualWindowStart      = "";    // Bloqueio manual - inicio HH:MM (vazio = nao usar)
input string InpManualWindowEnd        = "";    // Bloqueio manual - fim HH:MM
input bool   InpEnableForceFlat        = false; // Fechar tudo e bloquear a partir do horario abaixo
input string InpForceFlatTimeServer    = "17:30"; // Horario do servidor para ForceFlat

//====================================================================
// 06 | EXECUCAO
//====================================================================
input group "====== 06 | EXECUCAO ======"
input bool   InpUseAsyncOrders         = false; // Usar OrderSendAsync (confirmacao via OnTradeTransaction)
input double InpMaxSlippageTicks       = 3.0;   // Desvio maximo permitido (ticks)
input int    InpOrderDedupWindowMs     = 300;   // Janela de deduplicacao de requisicoes

//====================================================================
// 07 | GESTAO DE RISCO
//====================================================================
input group "====== 07 | GESTAO DE RISCO ======"
input bool   InpAllowLiveTrading             = false; // Habilita envio real de ordens
input int    InpMaxOpenPositions             = 1;      // Posicoes abertas simultaneas (por simbolo/magic)
input int    InpMaxPendingEntryOrders        = 1;      // Requisicoes de entrada pendentes simultaneas
input double InpMaxContracts                 = 1.0;    // Volume maximo por posicao (contratos)
input int    InpMaxConsecutiveExecutionErrors= 3;      // Erros consecutivos antes de HALT

//====================================================================
// 08 | STOP LOSS (desativado)
//====================================================================
input group "====== 08 | STOP LOSS (desativado) ======"
input bool   InpUseStopLoss            = false; // Usar Stop Loss de preco (padrao: desativado)
input double InpStopLossTicks          = 40.0;  // Distancia do SL em ticks (se ativado)

//====================================================================
// 09 | PROFIT / ALVO
//====================================================================
input group "====== 09 | PROFIT / ALVO ======"
input int    InpExitMode               = 3;     // 0=FIXED_NET_TARGET 1=ORDER_FLOW_REVERSAL 2=MOMENTUM_FADE 3=HYBRID
input double InpNetTargetTicks         = 6.0;   // Alvo liquido minimo em ticks
input int    InpTimeStopSeconds        = 120;   // Time-stop maximo (segundos), 0=desliga
input double InpMomentumFadeThreshold  = 0.30;  // Eficiencia direcional minima antes de considerar momentum morto

//====================================================================
// 11 | LIMITES DIARIOS
//====================================================================
input group "====== 11 | LIMITES DIARIOS ======"
input bool   InpEnableDailyLossGuard   = true;  // Guarda de perda diaria (obrigatoria para conta real)
input double InpMaxDailyLossPct        = 2.0;   // Perda diaria maxima (% do equity do dia), referencia inicial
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
input double InpFibMinSwingTicks       = 15.0;  // Deslocamento minimo (ticks) para reconhecer impulso
input bool   InpVerboseInit            = true;  // Log detalhado no INIT
input int    InpTimerPeriodMs          = 100;   // Periodo do OnTimer

//====================================================================
// Estado global
//====================================================================
SB3Params             g_p;
CB3MarketData         g_md;
CB3BookFeatures       g_bookfeat;
CB3OFICalculator      g_ofi;
CB3AggressorFlow      g_aggr;
CB3PriceResponse      g_pr;
CB3RegimeClassifier   g_regime_cls;
CB3FibonacciContext   g_fib;
CB3SignalEngine       g_signal;
CB3EntryEngine        g_entry;
CB3ExitEngine         g_exit;
CB3RiskManager        g_risk;
CB3SessionManager     g_session;
CB3ExecutionEngine    g_exec;
CB3PositionManager    g_posmgr;
CB3StateMachine       g_sm;
CB3Telemetry          g_tel;
CB3Panel              g_panel;

double   g_tick_size;
double   g_tick_value;
ENUM_B3_CAPABILITY g_capability = B3_DATA_INVALID;
ENUM_B3_BLOCK_REASON g_last_block = B3_BLOCK_NONE;

bool     g_entry_pending;
string   g_pending_signal_id;
ENUM_B3_SIDE g_pending_side;
long     g_pending_request_msc;
double   g_pending_volume;

bool     g_exit_pending;

bool     g_have_position;
double   g_pos_entry_price;
ulong    g_pos_ticket = 0;
long     g_pos_entry_msc;
ENUM_B3_SIDE g_pos_side;
double   g_pos_volume;
string   g_pos_signal_id;
ENUM_B3_REGIME g_pos_entry_regime;
double   g_pos_mae_ticks, g_pos_mfe_ticks;
int      g_reentries_done;
bool     g_closed_since_last_signal;

int      g_trades_today;
int      g_wins_today;
datetime g_trades_day_tag = 0;
long     g_last_health_log_msc;
ENUM_B3_REGIME g_last_regime = B3_RG_BALANCED;
double   g_last_long_score = 0.0;
double   g_last_short_score = 0.0;

//+------------------------------------------------------------------+
void FillParamsFromInputs()
  {
   g_p.RequireDOM = InpRequireDOM;
   g_p.AllowDegradedTickMode = InpAllowDegradedTickMode;
   g_p.DepthLevels = InpDepthLevels;
   g_p.OfiWindowMs = InpOfiWindowMs;
   g_p.MaxTickAgeMs = InpMaxTickAgeMs;
   g_p.MaxBookAgeMs = InpMaxBookAgeMs;
   g_p.WarmupSnapshots = InpWarmupSnapshots;
   g_p.WarmupTicks = InpWarmupTicks;

   g_p.WeightOFI = InpWeightOFI;
   g_p.WeightDepthImbalance = InpWeightDepthImbalance;
   g_p.WeightMicroprice = InpWeightMicroprice;
   g_p.WeightAggressorDelta = InpWeightAggressorDelta;
   g_p.WeightTickMomentum = InpWeightTickMomentum;
   g_p.LongScoreThreshold = InpLongScoreThreshold;
   g_p.ShortScoreThreshold = InpShortScoreThreshold;
   g_p.MinDirectionalEdge = InpMinDirectionalEdge;
   g_p.MinFeatureCoverage = InpMinFeatureCoverage;
   g_p.SignalCooldownMs = InpSignalCooldownMs;
   g_p.MaxReentries = InpMaxReentries;

   g_p.MaxSpreadTicks = InpMaxSpreadTicks;
   g_p.MinVolatilityTicks = InpMinVolatilityTicks;
   g_p.MaxVolatilityTicks = InpMaxVolatilityTicks;
   g_p.MinEventsInWindow = InpMinEventsInWindow;

   g_p.EnableFibonacciContext = InpEnableFibonacciContext;
   g_p.FibMinSwingTicks = InpFibMinSwingTicks;

   g_p.ExitMode = (ENUM_B3_EXIT_MODE)InpExitMode;
   g_p.NetTargetTicks = InpNetTargetTicks;
   g_p.TimeStopSeconds = InpTimeStopSeconds;
   g_p.MomentumFadeThreshold = InpMomentumFadeThreshold;

   g_p.AllowLiveTrading = InpAllowLiveTrading;
   g_p.MaxOpenPositions = InpMaxOpenPositions;
   g_p.MaxPendingEntryOrders = InpMaxPendingEntryOrders;
   g_p.MaxContracts = InpMaxContracts;
   g_p.EnableStopLoss = InpUseStopLoss;
   g_p.StopLossTicks = InpStopLossTicks;
   g_p.EnableDailyLossGuard = InpEnableDailyLossGuard;
   g_p.MaxDailyLossPct = InpMaxDailyLossPct;
   g_p.MaxDailyLossMoney = InpMaxDailyLossMoney;
   g_p.MaxConsecutiveExecutionErrors = InpMaxConsecutiveExecutionErrors;
   g_p.MaxSlippageTicks = InpMaxSlippageTicks;
   g_p.EnableForceFlat = InpEnableForceFlat;
   g_p.ForceFlatTimeServer = InpForceFlatTimeServer;

   g_p.SessionManualStart = InpManualWindowStart;
   g_p.SessionManualEnd = InpManualWindowEnd;

   g_p.UseAsyncOrders = InpUseAsyncOrders;
   g_p.MagicNumber = InpMagicNumber;
  }

long MsNow() { return (long)TimeTradeServer()*1000 + (long)(GetTickCount()%1000); }

//+------------------------------------------------------------------+
ENUM_B3_CAPABILITY ComputeCapability()
  {
   if(!g_md.IsDomSubscribed())
      return g_p.AllowDegradedTickMode ? B3_DATA_TICK_ONLY : B3_DATA_INVALID;

   SB3BookSnapshot cur = g_md.Current();
   // O Strategy Tester padrao do MT5 nao gera OnBookEvent para backtest com
   // ticks historicos (limite documentado em 03_B3_DOM_CAPTURE_REPLAY.md).
   // SnapshotsSeen()<=1 significa que so o snapshot inicial do OnInit chegou
   // e o book nunca atualizou de fato - tratar como ausencia de DOM real,
   // nao fingir FULL/DOM_ONLY so porque o MarketBookAdd/snapshot inicial deu certo.
   bool dom_actually_updating = g_md.SnapshotsSeen() > 1;
   if(!cur.valid || !dom_actually_updating)
      return g_p.AllowDegradedTickMode ? B3_DATA_TICK_ONLY : B3_DATA_INVALID;

   if(g_md.TickFlagSeen())
      return B3_DATA_FULL;
   return B3_DATA_DOM_ONLY;
  }

//+------------------------------------------------------------------+
int OnInit()
  {
   FillParamsFromInputs();
   g_tick_size  = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   g_tick_value = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE);
   if(g_tick_size<=0 || g_tick_value<=0)
     {
      Print("B3_OFI_HFT: tick size/value invalidos para ", _Symbol, " - abortando.");
      return INIT_FAILED;
     }

   if(g_p.AllowLiveTrading)
     {
      string reason;
      if(!g_risk.AllowedToArmLiveTrading(g_p, reason))
        {
         PrintFormat("B3_OFI_HFT: AllowLiveTrading=true recusado. Motivo: %s. "
                     "Ative EnableDailyLossGuard e configure MaxDailyLossPct/MaxDailyLossMoney > 0.", reason);
         return INIT_FAILED;
        }
     }

   g_md.Init(_Symbol);
   g_ofi.Init(g_tick_size);
   g_aggr.Init();
   g_pr.Init(g_tick_size);
   g_fib.Init(g_tick_size);
   g_signal.Init();
   g_entry.Init();
   g_risk.Init();
   g_session.Init(_Symbol);
   g_exec.Init(_Symbol, g_p.MagicNumber);
   g_posmgr.Init(_Symbol, g_p.MagicNumber);
   g_sm.Init();
   g_tel.Init(_Symbol, InpWriteTelemetry);
   g_panel.Init(_Symbol, g_p.MagicNumber, InpEnablePanel);

   g_entry_pending=false; g_exit_pending=false; g_have_position=false;
   g_reentries_done=0; g_closed_since_last_signal=true;
   g_trades_today=0; g_wins_today=0; g_last_health_log_msc=0;

   g_sm.TrySetState(B3_ST_CAPABILITY_CHECK, "boot", MsNow());
   g_capability = ComputeCapability();
   if(g_capability==B3_DATA_INVALID)
     {
      g_sm.TrySetState(B3_ST_HALTED, "capability_invalid", MsNow());
      Print("B3_OFI_HFT: capacidade de dados INVALID no boot. EA permanecera HALTED ate reconfirmar DOM/ticks.");
     }
   else
      g_sm.TrySetState(B3_ST_WARMUP, "capability_ok", MsNow());

   if(!EventSetMillisecondTimer(MathMax(50, InpTimerPeriodMs)))
     {
      Print("B3_OFI_HFT: falha ao criar timer. erro=", GetLastError());
      return INIT_FAILED;
     }

   if(InpVerboseInit)
      PrintFormat("B3_OFI_HFT INIT symbol=%s magic=%I64u tick_size=%.8f tick_value=%.4f capability=%d "
                  "AllowLiveTrading=%s EnableDailyLossGuard=%s",
                  _Symbol, g_p.MagicNumber, g_tick_size, g_tick_value, (int)g_capability,
                  g_p.AllowLiveTrading?"true":"false", g_p.EnableDailyLossGuard?"true":"false");

   return INIT_SUCCEEDED;
  }

//+------------------------------------------------------------------+
void OnDeinit(const int reason)
  {
   EventKillTimer();
   g_tel.FlushAll();
   g_tel.Deinit();
   g_panel.Deinit();
   g_md.Deinit();
  }

//+------------------------------------------------------------------+
void OnBookEvent(const string &symbol)
  {
   if(symbol != _Symbol)
      return;
   MqlBookInfo book[];
   if(!MarketBookGet(_Symbol, book))
      return;
   g_md.OnBookEvent(book);
  }

//+------------------------------------------------------------------+
// Monta o conjunto de features a partir do estado atual de MarketData.
//+------------------------------------------------------------------+
SB3FeatureSet BuildFeatureSet()
  {
   SB3FeatureSet f;
   ZeroMemory(f);
   f.time_msc = MsNow();
   f.capability = g_capability;

   SB3BookSnapshot cur = g_md.Current();
   f.book_valid = cur.valid;
   if(cur.valid)
     {
      f.spread_ticks = cur.spread_ticks;
      f.mid_price = cur.mid_price;
      f.microprice = cur.microprice;
     }
   else
     {
      // Sem book (modo degradado), spread e preco-medio ainda podem vir do
      // Bid/Ask do ultimo tick - isso nao depende de DOM. So OFI/Depth
      // Imbalance/Microprice (abaixo) realmente exigem o book.
      SB3Tick lt;
      if(g_md.GetTickByAge(0, lt) && lt.bid>0 && lt.ask>0 && g_tick_size>0)
        {
         f.spread_ticks = (lt.ask-lt.bid)/g_tick_size;
         f.mid_price = (lt.bid+lt.ask)/2.0;
         f.microprice = f.mid_price;
        }
      else
        {
         f.spread_ticks = DBL_MAX;
         f.mid_price = 0.0;
         f.microprice = 0.0;
        }
     }

   bool ok;
   f.depth_imbalance_l1 = g_bookfeat.DepthImbalance(cur, 1, 1.0, ok); f.depth_imbalance_ok = ok;
   f.depth_imbalance_l3 = g_bookfeat.DepthImbalance(cur, MathMin(3, InpDepthLevels), 0.7, ok);
   f.depth_imbalance_l5 = g_bookfeat.DepthImbalance(cur, MathMin(5, InpDepthLevels), 0.5, ok);

   f.microprice_disp_ticks = g_bookfeat.MicropriceDisplacementTicks(cur, g_tick_size, ok);
   f.microprice_ok = ok;

   if(g_md.HasPrevious())
     {
      double raw;
      f.ofi_z = g_ofi.UpdateAndGetOFI_Z(g_md.Previous(), cur, raw, ok);
      f.ofi_raw = raw;
      f.ofi_ok = ok;
     }

   SB3AggressorResult ar = g_aggr.ComputeWindow(g_md, g_p.OfiWindowMs);
   f.aggressor_delta = ar.delta;
   f.aggressor_coverage = ar.coverage;
   f.aggressor_explicit = ar.explicit_source;
   f.aggressor_ok = (ar.trade_count>0 && ar.coverage>0);
   if(f.aggressor_ok)
      f.aggressor_delta_z = g_aggr.ZScore(ar.delta, ok);

   SB3PriceResponseResult pr = g_pr.Compute(300, 2000);
   f.return_ticks = pr.return_ticks;
   f.velocity_ticks_sec = pr.velocity_ticks_sec;
   f.acceleration = pr.acceleration;
   f.directional_efficiency = pr.directional_efficiency;
   f.price_response_ok = pr.ok;

   // Idade do book so conta como "stale" quando o book deveria estar
   // atualizando (FULL/DOM_ONLY); em TICK_ONLY ele nunca atualiza por
   // definicao, e isso nao e uma falha de feed.
   f.data_stale = (g_md.TickAgeMs() > g_p.MaxTickAgeMs) ||
                  (g_capability != B3_DATA_TICK_ONLY && g_md.BookAgeMs() > g_p.MaxBookAgeMs);
   f.data_shock = f.price_response_ok && MathAbs(f.velocity_ticks_sec) > InpShockVelocityTicksSec;

   f.liquidity_vacuum = g_md.HasPrevious() ? g_regime_cls.DetectVacuum(g_md.Previous(), cur, InpVacuumDepthDropPct) : false;

   bool dom_reliable = (g_capability==B3_DATA_FULL || g_capability==B3_DATA_DOM_ONLY);
   double max_advance = InpNetTargetTicks*0.3;
   f.absorption_state = g_pr.EvaluateAbsorption(
      f.aggressor_ok ? (f.aggressor_delta_z>0?B3_SIDE_BUY:(f.aggressor_delta_z<0?B3_SIDE_SELL:B3_SIDE_NONE)) : B3_SIDE_NONE,
      f.aggressor_ok ? f.aggressor_delta_z : 0.0,
      f.return_ticks, max_advance, false, dom_reliable, f.return_ticks, 1.5);

   int n_valid = 0, n_total = 5;
   if(f.ofi_ok) n_valid++;
   if(f.depth_imbalance_ok) n_valid++;
   if(f.microprice_ok) n_valid++;
   if(f.aggressor_ok) n_valid++;
   if(f.price_response_ok) n_valid++;
   f.feature_coverage = (double)n_valid/(double)n_total;

   return f;
  }

//+------------------------------------------------------------------+
double NormalizeEntryVolume(const double requested);

//+------------------------------------------------------------------+
double EstimatedCostMoney(const double volume)
  {
   // Estimativa conservadora via meio spread atual + 1 tick de folga; custo
   // real (comissao/taxas/swap) e reconciliado depois pelo historico de deals.
   SB3BookSnapshot cur = g_md.Current();
   double spread_ticks = cur.valid ? cur.spread_ticks : InpMaxSpreadTicks;
   return (spread_ticks+1.0)*g_tick_value*volume;
  }

//+------------------------------------------------------------------+
void TryEnter(const SB3FeatureSet &f, const ENUM_B3_REGIME regime, const SB3ScoreResult &score)
  {
   if(g_have_position || g_entry_pending)
      return;
   if(!g_sm.CanTrade())
      return;
   if(InpMaxTradesPerDay>0 && g_trades_today>=InpMaxTradesPerDay)
     {
      g_last_block = B3_BLOCK_COOLDOWN;
      return;
     }

   SB3GateInputs g;
   g.capability = g_capability;
   g.book_sides_valid = f.book_valid;
   g.data_quality_ok = (g_capability != B3_DATA_INVALID) &&
                        (g_capability != B3_DATA_TICK_ONLY || g_p.AllowDegradedTickMode) &&
                        (!g_p.RequireDOM || g_capability==B3_DATA_FULL || g_capability==B3_DATA_DOM_ONLY);
   g.tick_age_ms = g_md.TickAgeMs();
   g.book_age_ms = g_md.BookAgeMs();
   g.max_tick_age_ms = g_p.MaxTickAgeMs;
   g.max_book_age_ms = g_p.MaxBookAgeMs;
   g.events_in_window = g_md.TickRingCount();
   g.min_events_in_window = g_p.MinEventsInWindow;
   g.volatility_ticks = MathAbs(f.velocity_ticks_sec);
   g.min_volatility_ticks = g_p.MinVolatilityTicks;
   g.max_volatility_ticks = g_p.MaxVolatilityTicks;
   g.session_open = g_session.IsSessionOpen(TimeTradeServer());
   g.manual_window_blocked = g_session.IsManualWindowBlocked(TimeTradeServer(), g_p.SessionManualStart, g_p.SessionManualEnd);
   g.contract_rollover_blocked = g_session.DetectContractChange();
   g.can_open_new_position = g_risk.CanOpenNewPosition(g_p) && !g_posmgr.HasExternalConflict();
   g.risk_halted = g_risk.IsHalted();
   g.warmup_done = (g_sm.State()!=B3_ST_WARMUP);
   g.reentries_done = g_reentries_done;
   g.max_reentries = g_p.MaxReentries;
   g.closed_since_last_signal = g_closed_since_last_signal;

   SB3EntryDecision d = g_entry.Evaluate(f, regime, score, g_p, g, g_pr, f.time_msc);
   g_last_block = d.block_reason;

   g_tel.WriteDecision(f.time_msc, _Symbol, d.signal_id, regime, score.long_score, score.short_score,
                        score.coverage, f.book_valid?"OK":"DEGRADED", f.spread_ticks, g_p.NetTargetTicks,
                        EstimatedCostMoney(g_p.MaxContracts), d.should_enter?"ENTER":"BLOCK", d.block_reason,
                        d.should_enter ? (string)(int)d.strategy : "", g_p.EnableFibonacciContext && g_fib.HasSwing());

   if(!d.should_enter)
      return;
   if(!g_signal.AllowNewSignal(d.side, f.time_msc, g_p.SignalCooldownMs))
      return;

   double volume = NormalizeEntryVolume(g_p.MaxContracts);
   if(volume<=0)
      return;

   if(!g_p.AllowLiveTrading)
     {
      // Modo analise: registra a decisao como se fosse executar, mas nao envia ordem.
      g_signal.RegisterSignal(d.side, f.time_msc);
      return;
     }

   if(g_exec.IsDuplicateRequest(d.signal_id, f.time_msc, InpOrderDedupWindowMs))
      return;

   SB3ExecResult r = g_exec.SendMarketOrder(d.side, volume, g_p.MaxSlippageTicks, InpOrderComment+":"+d.signal_id, g_p.UseAsyncOrders);

   g_tel.WriteOrder(d.signal_id, d.signal_id, r.request_time_msc, _Symbol, d.side==B3_SIDE_BUY?"BUY":"SELL",
                     volume, r.price_requested, "MARKET", g_p.UseAsyncOrders?"ASYNC":"SYNC", g_p.UseAsyncOrders,
                     r.retcode, 0, r.order_ticket, r.sent_ok?"SENT":"REJECTED");

   bool accepted = r.sent_ok && (r.retcode==TRADE_RETCODE_DONE || r.retcode==TRADE_RETCODE_PLACED ||
                                   r.retcode==TRADE_RETCODE_DONE_PARTIAL || (g_p.UseAsyncOrders && r.retcode==0));
   if(!accepted)
     {
      g_risk.RegisterExecutionError(g_p);
      return;
     }

   g_risk.RegisterExecutionSuccess();
   g_signal.RegisterSignal(d.side, f.time_msc);
   g_entry_pending = true;
   g_pending_signal_id = d.signal_id;
   g_pending_side = d.side;
   g_pending_request_msc = f.time_msc;
   g_pending_volume = volume;
   g_pos_entry_regime = regime;
   g_sm.TrySetState(B3_ST_ENTRY_PENDING, "order_sent:"+d.signal_id, f.time_msc);
  }

//+------------------------------------------------------------------+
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
void TryExit(const SB3FeatureSet &f, const ENUM_B3_REGIME regime)
  {
   if(!g_have_position || g_exit_pending)
      return;

   double move_ticks = (g_pos_side==B3_SIDE_BUY) ? (f.mid_price-g_pos_entry_price)/g_tick_size
                                                   : (g_pos_entry_price-f.mid_price)/g_tick_size;
   g_pos_mfe_ticks = MathMax(g_pos_mfe_ticks, move_ticks);
   g_pos_mae_ticks = MathMin(g_pos_mae_ticks, move_ticks);

   double est_cost = EstimatedCostMoney(g_pos_volume);
   SB3ExitDecision d = g_exit.Evaluate(g_pos_side, g_pos_entry_price, f, g_p, g_pos_entry_msc, f.time_msc,
                                        g_tick_size, g_tick_value, est_cost, g_pos_volume);
   if(!d.should_exit)
      return;

   if(!g_p.AllowLiveTrading)
      return; // modo analise: nao fecha de fato, apenas sinalizaria

   SB3ExecResult r = g_exec.CloseByVolume(g_pos_side, g_pos_volume, g_p.MaxSlippageTicks,
                                           InpOrderComment+":EXIT:"+d.reason, g_p.UseAsyncOrders, g_pos_ticket);
   g_tel.WriteOrder("EXIT-"+g_pos_signal_id, g_pos_signal_id, f.time_msc, _Symbol,
                     g_pos_side==B3_SIDE_BUY?"SELL":"BUY", g_pos_volume, r.price_requested, "MARKET",
                     g_p.UseAsyncOrders?"ASYNC":"SYNC", g_p.UseAsyncOrders, r.retcode, 0, r.order_ticket,
                     r.sent_ok?"SENT":"REJECTED");

   bool accepted = r.sent_ok && (r.retcode==TRADE_RETCODE_DONE || r.retcode==TRADE_RETCODE_PLACED ||
                                   r.retcode==TRADE_RETCODE_DONE_PARTIAL || (g_p.UseAsyncOrders && r.retcode==0));
   if(!accepted)
     {
      g_risk.RegisterExecutionError(g_p);
      return;
     }
   g_risk.RegisterExecutionSuccess();
   g_exit_pending = true;
   g_sm.TrySetState(B3_ST_EXIT_PENDING, d.reason, f.time_msc);
  }

//+------------------------------------------------------------------+
void OnTick()
  {
   g_md.DrainTicks();

   SB3BookSnapshot cur = g_md.Current();
   if(cur.valid)
      g_pr.Update(cur.time_msc, cur.mid_price);
   else
     {
      // Modo degradado: resposta de preco ainda pode ser medida pelo Bid/Ask
      // do tick, que nao depende de DOM.
      SB3Tick lt;
      if(g_md.GetTickByAge(0, lt) && lt.bid>0 && lt.ask>0)
         g_pr.Update(lt.time_msc, (lt.bid+lt.ask)/2.0);
     }

   g_capability = ComputeCapability();

   SB3FeatureSet f = BuildFeatureSet();

   if(g_p.EnableFibonacciContext && f.price_response_ok)
      g_fib.Update(f.time_msc, f.mid_price, f.return_ticks, f.directional_efficiency, g_p.FibMinSwingTicks, 0.6);

   ENUM_B3_REGIME regime = g_regime_cls.Classify(f, g_p.MaxSpreadTicks, InpShockVelocityTicksSec,
                                                  InpVacuumDepthDropPct, g_session.DetectContractChange(),
                                                  g_capability != B3_DATA_TICK_ONLY);
   g_last_regime = regime;

   g_risk.RollDayIfNeeded(TimeTradeServer());
   {
      MqlDateTime dtd; TimeToStruct(TimeTradeServer(), dtd);
      datetime day_tag = StringToTime(StringFormat("%04d.%02d.%02d", dtd.year, dtd.mon, dtd.day));
      if(day_tag != g_trades_day_tag)
        {
         g_trades_day_tag = day_tag;
         g_trades_today = 0;
         g_wins_today = 0;
        }
   }
   bool daily_hit = g_risk.CheckDailyLossGuard(g_p);
   if(daily_hit && g_have_position && g_p.AllowLiveTrading && !g_exit_pending)
     {
      // Politica de fechamento explicita ao atingir perda diaria: fecha a
      // posicao corrente e cancela qualquer intencao de reentrada.
      SB3ExecResult r = g_exec.CloseByVolume(g_pos_side, g_pos_volume, g_p.MaxSlippageTicks,
                                              InpOrderComment+":DAILY_LOSS", g_p.UseAsyncOrders, g_pos_ticket);
      g_tel.WriteOrder("DLOSS-"+g_pos_signal_id, g_pos_signal_id, f.time_msc, _Symbol,
                        g_pos_side==B3_SIDE_BUY?"SELL":"BUY", g_pos_volume, r.price_requested, "MARKET",
                        g_p.UseAsyncOrders?"ASYNC":"SYNC", g_p.UseAsyncOrders, r.retcode, 0, r.order_ticket, "DAILY_LOSS_FLATTEN");
      g_exit_pending = true;
      g_sm.TrySetState(B3_ST_EXIT_PENDING, "DAILY_LOSS", f.time_msc);
     }

   SB3PositionState ps = g_posmgr.Reconcile();
   if(ps.has_position != g_have_position)
     {
      bool was_open = g_have_position;
      g_have_position = ps.has_position;
      if(g_have_position)
        {
         g_pos_side = ps.side; g_pos_volume = ps.volume; g_pos_entry_price = ps.avg_price;
         g_pos_ticket = ps.ticket;
         g_pos_entry_msc = ps.open_time_msc>0 ? ps.open_time_msc : f.time_msc;
         g_pos_mae_ticks = 0; g_pos_mfe_ticks = 0;
         g_entry_pending = false;
         g_sm.TrySetState(B3_ST_POSITION_OPEN, "reconciled_open", f.time_msc);
        }
      else if(was_open)
        {
         // Rede de seguranca: a posicao fechou de fato (reconciliada aqui) mas
         // OnTradeTransaction pode nao ter processado o fechamento ainda.
         // Nunca presumir estado: reconcilia e recupera mesmo sem a transacao.
         double net_profit, commission, swap; int deal_count;
         g_posmgr.SumDealsSince((datetime)(g_pos_entry_msc/1000), net_profit, commission, swap, deal_count);
         if(g_exit_pending || g_sm.State()==B3_ST_POSITION_OPEN || g_sm.State()==B3_ST_EXIT_PENDING)
           {
            long holding_ms = f.time_msc - g_pos_entry_msc;
            g_tel.WriteTrade(g_pos_signal_id, g_pos_signal_id, _Symbol, (datetime)(g_pos_entry_msc/1000), TimeCurrent(),
                              g_pos_side==B3_SIDE_BUY?"BUY":"SELL", g_pos_volume, g_pos_entry_price, f.mid_price,
                              net_profit-commission-swap, commission, 0.0, swap, 0.0, net_profit, holding_ms,
                              g_pos_mae_ticks, g_pos_mfe_ticks, "EXECUTED_RECONCILED", g_pos_entry_regime,
                              regime, 0.0);
            g_trades_today++;
            if(net_profit>0) g_wins_today++;
            // Encerramento confirmado: zera o contador de reentradas. O limite
            // de MaxReentries existe para nao reabrir repetidamente dentro do
            // MESMO episodio de sinal (01 §8.4); sem rastreamento de episodio
            // implementado, incrementar aqui sem nunca resetar travaria o EA
            // para sempre apos N trades totais - bug real ja observado.
            g_reentries_done = 0;
           }
         g_pos_ticket = 0; g_pos_volume = 0; g_pos_side = B3_SIDE_NONE;
         g_entry_pending=false; g_exit_pending=false; g_closed_since_last_signal=true;
         g_sm.TrySetState(B3_ST_COOLDOWN, "reconciled_close", f.time_msc);
         g_sm.TrySetState(B3_ST_READY, "cooldown_done", f.time_msc);
        }
     }
   else if(g_have_position)
     {
      g_pos_volume = ps.volume; // reflete fills parciais
     }

   if(g_sm.State()==B3_ST_WARMUP)
     {
      // Em modo degradado (sem DOM real atualizando) o warmup so pode exigir
      // ticks - exigir snapshots de book que nunca chegam travaria o EA para
      // sempre (exatamente o limite do Strategy Tester documentado no projeto).
      bool warm = (g_capability==B3_DATA_TICK_ONLY)
                  ? (g_md.TicksSeen()>=g_p.WarmupTicks)
                  : (g_md.SnapshotsSeen()>=g_p.WarmupSnapshots && g_md.TicksSeen()>=g_p.WarmupTicks);
      if(warm)
         g_sm.TrySetState(B3_ST_READY, "warmup_done", f.time_msc);
     }
   else if(g_sm.State()==B3_ST_HALTED)
     {
      if(!g_risk.IsHalted() && g_capability!=B3_DATA_INVALID)
         g_sm.TrySetState(B3_ST_WARMUP, "halt_cleared", f.time_msc);
     }
   else if(g_risk.IsHalted() && !g_have_position && !g_entry_pending)
      g_sm.TrySetState(B3_ST_HALTED, g_risk.HaltReason(), f.time_msc);

   bool force_flat = g_session.IsForceFlatTime(TimeTradeServer(), g_p.EnableForceFlat, g_p.ForceFlatTimeServer);
   if(force_flat && g_have_position && g_p.AllowLiveTrading && !g_exit_pending)
     {
      SB3ExecResult r = g_exec.CloseByVolume(g_pos_side, g_pos_volume, g_p.MaxSlippageTicks,
                                              InpOrderComment+":FORCE_FLAT", g_p.UseAsyncOrders, g_pos_ticket);
      g_tel.WriteOrder("FFLAT-"+g_pos_signal_id, g_pos_signal_id, f.time_msc, _Symbol,
                        g_pos_side==B3_SIDE_BUY?"SELL":"BUY", g_pos_volume, r.price_requested, "MARKET",
                        g_p.UseAsyncOrders?"ASYNC":"SYNC", g_p.UseAsyncOrders, r.retcode, 0, r.order_ticket, "FORCE_FLAT");
      g_exit_pending = true;
      g_sm.TrySetState(B3_ST_EXIT_PENDING, "FORCE_FLAT", f.time_msc);
     }

   if(g_have_position)
     {
      if(!force_flat && !daily_hit)
         TryExit(f, regime);
     }
   else if(!force_flat && !daily_hit && (g_sm.State()==B3_ST_READY))
     {
      SB3ScoreResult score = g_signal.Compute(f, g_p, g_fib);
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
      SB3BookSnapshot cur = g_md.Current();
      g_tel.WriteHealth(now, g_sm.State(), g_md.TickAgeMs(), g_md.TicksSeen(), g_md.LastCopyBacklog(), 0, 0,
                         cur.valid, cur.levels_valid, 0, cur.valid?cur.spread_ticks:0.0, 0.0,
                         g_risk.ConsecutiveErrors(), 0.0, g_risk.HaltReason());
      g_last_health_log_msc = now;
     }

   if(InpEnablePanel)
     {
      string cap_name;
      switch(g_capability)
        {
         case B3_DATA_FULL: cap_name="FULL"; break;
         case B3_DATA_DOM_ONLY: cap_name="DOM_ONLY"; break;
         case B3_DATA_TICK_ONLY: cap_name="TICK_ONLY(DEGRADADO)"; break;
         default: cap_name="INVALID"; break;
        }
      SB3BookSnapshot cur = g_md.Current();
      g_panel.Update(EnumToString(g_sm.State()), cap_name, cur.valid?cur.spread_ticks:0.0, g_p.MaxSpreadTicks,
                      g_last_regime, g_last_long_score, g_last_short_score, g_pos_volume,
                      g_have_position?g_pos_side:B3_SIDE_NONE, 0.0, g_trades_today,
                      g_trades_today>0?(double)g_wins_today/g_trades_today:0.0, (string)(int)g_last_block);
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

   SB3PositionState ps = g_posmgr.Reconcile();

   if(entry==DEAL_ENTRY_IN && !g_have_position)
     {
      g_have_position = true;
      g_pos_side = ps.side; g_pos_volume = ps.volume; g_pos_entry_price = ps.avg_price;
      g_pos_ticket = ps.ticket;
      g_pos_entry_msc = now; g_pos_mae_ticks=0; g_pos_mfe_ticks=0;
      g_pos_signal_id = g_pending_signal_id;
      g_entry_pending = false;
      g_closed_since_last_signal = false;
      g_sm.TrySetState(B3_ST_POSITION_OPEN, "deal_in", now);
     }
   else if(entry==DEAL_ENTRY_OUT && ps.has_position==false && g_have_position)
     {
      long holding_ms = now - g_pos_entry_msc;
      g_tel.WriteTrade(g_pos_signal_id, g_pos_signal_id, _Symbol, (datetime)(g_pos_entry_msc/1000), TimeCurrent(),
                        g_pos_side==B3_SIDE_BUY?"BUY":"SELL", g_pos_volume, g_pos_entry_price, price, profit,
                        commission, 0.0, swap, 0.0, profit+commission+swap, holding_ms, g_pos_mae_ticks,
                        g_pos_mfe_ticks, "EXECUTED", g_pos_entry_regime, g_pos_entry_regime, 0.0);

      g_trades_today++;
      if(profit+commission+swap > 0) g_wins_today++;

      g_have_position = false;
      g_exit_pending = false;
      g_closed_since_last_signal = true;
      g_reentries_done = 0; // ver comentario na rede de seguranca de reconciliacao
      g_pos_ticket = 0;
      g_pr.ResetAbsorptionTracking();
      g_sm.TrySetState(B3_ST_COOLDOWN, "deal_out", now);
      g_sm.TrySetState(B3_ST_READY, "cooldown_done", now);
     }
  }
//+------------------------------------------------------------------+
