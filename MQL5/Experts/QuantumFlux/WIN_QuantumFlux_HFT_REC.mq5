//+------------------------------------------------------------------+
//| LZAuto: painel padrao LZ + CSV padrao (nao altera a negociacao)  |
//| Gerado por tools/lzauto/lzauto_apply.py. Remover este bloco e a  |
//| ultima linha (#include <LZ/LZAuto_End.mqh>) desfaz a mudanca.    |
//+------------------------------------------------------------------+
#define LZA_HAS_ONINIT
#define LZA_HAS_ONDEINIT
#define LZA_HAS_ONTICK
#define LZA_MAGIC_EXPR InpMagicNumber
#define LZA_DAILY_EXPR InpDailyLossLimitMoney
#define LZA_EA_VER "REC-1.00"
#define LZA_BLOCK_EXPR QfxRecPanelState()
#define LZ_UI_DEFAULT_CURRENCY "R$ "
#define LZA_MODEL2
#define LZ_UI_DEFAULT_ACCENT C'95,108,250'
#define LZM2_BG C'17,18,28'
#define LZM2_TILE C'26,27,41'
#define LZM2_BTN C'30,32,46'
#define LZM2_EMPTY C'45,46,64'
#include <LZ/LZAuto_Begin.mqh>
//--- fim do bloco LZAuto ------------------------------------------
//+------------------------------------------------------------------+
//|                                      WIN_QuantumFlux_HFT_REC.mq5 |
//|   Base: WIN_QuantumFlux_HFT v3.01 + RECOVERY POR CESTA           |
//+------------------------------------------------------------------+
//| REC 1.00 (30/11/2026): SEM alavancagem (entrada sempre com       |
//| InpContracts). Sinais e saidas da v3.01 iguais para a 1a perna.  |
//| RECOVERY (menu 8): a posicao andou InpRecStepPts contra o preco  |
//| da ULTIMA perna -> nova perna na MESMA direcao com              |
//| InpContracts x multiplicador^nivel (1, 2, 4, 8...), ate          |
//| InpRecMaxLevels niveis e o teto de contratos da cesta.           |
//| Com 2+ pernas a cesta e gerida junta: sai quando o preco medio   |
//| ganha InpRecTargetPts, com recuo colado (InpRecPullbackPts).     |
//| Com recovery ligado, as saidas por PREJUIZO da 1a perna          |
//| (invalidacao de tese, estagnacao, tempo maximo no negativo)      |
//| ficam desligadas: a perda e tratada pela cesta (opcional).       |
//| So em conta HEDGING (em netting o recovery fica desligado).      |
//| RISCO (martingale): a exposicao cresce justamente quando o      |
//| mercado vai contra. Sem stop, uma tendencia forte leva a cesta   |
//| cheia (ex.: 15 contratos) ate o fechamento compulsorio. O stop   |
//| da cesta (menu 9) existe e nasce DESLIGADO.                      |
//+------------------------------------------------------------------+
#property copyright "LZ Trading - WIN_QuantumFlux_HFT v3.01 + recovery"
#property link      "https://www.mql5.com"
#property version   "1.00"
#property description "WIN_QuantumFlux_HFT v3.01 SEM alavancagem e COM RECOVERY por cesta (martingale na mesma direcao)."
#property description "Strict Trade vs Quote Separation, Real VWAP, 5-Factor Absorption, Real DOM,"
#property description "Progressive Net Profit Lock, Multi-Factor Thesis Invalidation & State Recovery."

#include <Trade\Trade.mqh>
#include <Trade\PositionInfo.mqh>
#include <Trade\SymbolInfo.mqh>
#include <Trade\AccountInfo.mqh>

//+------------------------------------------------------------------+
//| ENUMS & STATE DEFINITIONS (DESIGN SYSTEM & ARCHITECTURE)         |
//+------------------------------------------------------------------+
enum ENUM_EA_STATE
  {
   STATE_READY             = 0,
   STATE_WAITING_SIGNAL    = 1,
   STATE_SIGNAL_DETECTED   = 2,
   STATE_ENTRY_PENDING     = 3,
   STATE_IN_POSITION       = 4,
   STATE_MANAGING_POSITION = 5,
   STATE_EXIT_PENDING      = 6,
   STATE_BLOCKED           = 7,
   STATE_ERROR             = 8,
   STATE_DISABLED          = 9
  };

enum ENUM_MARKET_REGIME
  {
   REGIME_RANGING          = 0,
   REGIME_MODERATE_TREND   = 1,
   REGIME_STRONG_TREND     = 2,
   REGIME_ACCELERATION     = 3,
   REGIME_EXHAUSTION       = 4,
   REGIME_HIGH_VOLATILITY  = 5,
   REGIME_LOW_VOLATILITY   = 6,
   REGIME_DISORDERLY       = 7
  };

enum ENUM_HFT_STRATEGY
  {
   STRAT_NONE              = 0,
   STRAT_1_ACCELERATION    = 1, // Scalping por aceleracao de ticks
   STRAT_2_MICROTREND_CONT = 2, // Scalping por continuidade de microtendencia
   STRAT_3_TRUE_BREAKOUT   = 3, // Scalping por rompimento com expansao de fluxo
   STRAT_4_LIQUIDITY_SWEEP = 4, // Scalping por retorno apos varredura de liquidez
   STRAT_5_ABSORPTION_REJ  = 5, // Scalping por absorcao e rejeicao de preco
   STRAT_6_SHORT_REVERSAL  = 6, // Scalping por exaustao e reversao curta
   STRAT_7_FLOW_IMBALANCE  = 7  // Scalping por desequilibrio extremo de fluxo/DOM
  };

enum ENUM_ABSORPTION_STATE
  {
   ABSORPTION_NONE         = 0,
   ABSORPTION_BUY_AT_TOP   = 1, // Esforco comprador absorvido no topo com rejeicao (Bearish)
   ABSORPTION_SELL_AT_BOT  = 2  // Esforco vendedor absorvido no fundo com rejeicao (Bullish)
  };

enum ENUM_LIQUIDITY_EVENT
  {
   LIQ_EVENT_NONE          = 0,
   LIQ_SWEEP_HIGH_REJECT   = 1, // Varreu topo e rejeitou (Venda)
   LIQ_SWEEP_LOW_REJECT    = 2, // Varreu fundo e rejeitou (Compra)
   LIQ_BREAK_HIGH_CONF     = 3, // Rompeu topo com continuidade e volume (Compra)
   LIQ_BREAK_LOW_CONF      = 4  // Rompeu fundo com continuidade e volume (Venda)
  };

enum ENUM_TRADE_AGGRESSION
  {
   AGG_NONE_QUOTE          = 0, // Evento apenas de cotacao (Bid/Ask) - Sem negocio
   AGG_FEED_BUY            = 1, // Negocio com TICK_FLAG_BUY explicita do feed
   AGG_FEED_SELL           = 2, // Negocio com TICK_FLAG_SELL explicita do feed
   AGG_TICKRULE_BUY        = 3, // Negocio confirmado classificado via Lee-Ready / Tick Rule
   AGG_TICKRULE_SELL       = 4, // Negocio confirmado classificado via Lee-Ready / Tick Rule
   AGG_UNKNOWN             = 5  // Negocio confirmado sem direcao determinavel
  };

//+------------------------------------------------------------------+
//| INPUT PARAMETERS                                                 |
//+------------------------------------------------------------------+
input group "=== 1. IDENTIFICACAO E EXECUCAO ==="
input ulong  InpMagicNumber                = 26113002;    // Magic Number do EA
input string InpTradeComment               = "QFluxR";    // Comentario Padrao das Ordens
input double InpContracts                  = 1.0;         // Contratos por Entrada (fixo; base do recovery)
input int    InpMaxPositions               = 1;           // Maximo de Posicoes Simultaneas
input int    InpMaxSpreadPoints            = 15;          // Spread Maximo Permitido (Pontos)
input int    InpMaxSlippagePoints          = 15;          // Slippage Maximo Permitido (Pontos)
input int    InpMinEntryCooldownMs         = 500;         // Cooldown Minimo entre Operacoes (ms)
input bool   InpUseAsyncOrders             = false;       // Usar Envio Assincrono (CTrade AsyncMode)

input group "=== 2. TAKE PROFIT CURTO E PROTECAO PROGRESSIVA DE LUCRO ==="
input bool   InpUseHardBrokerTP            = false;       // Enviar Take Profit Fisico p/ Corretora
input int    InpTakeProfitPoints           = 85;          // Take Profit Curto (Pontos, 0=Desat.)
input double InpTakeProfitMoney            = 0.0;         // Take Profit Financeiro Liquido (R$, 0=Desat.)
input int    InpEarlyLockTriggerPts        = 20;          // Gatilho Estagio 1: Protecao de Custos (Pontos)
input int    InpProfitLockTriggerPts       = 35;          // Gatilho Estagio 2: Trailing Progressivo (Pontos)
input int    InpProfitLockMaxPullbackPts   = 15;          // Recuo Maximo Permitido no Trailing (Pontos)
input int    InpCostBufferPoints           = 10;          // Piso Minimo p/ Cobrir Custos e Spread (Pontos)
input double InpRoundTripCostPerContract   = 0.50;        // Custo Estimado Ida+Volta por Contrato (R$)
input bool   InpExitOnFlowReversal         = true;        // Fechar no Lucro se Agressao Real Inverter
input bool   InpExitOnAccelLoss            = true;        // Fechar no Lucro se Perder Aceleracao
input bool   InpEnablePartialTP            = false;       // Habilitar Realizacao Parcial
input int    InpPartialTriggerPts          = 40;          // Gatilho da Parcial (Pontos)
input double InpPartialClosePercent        = 50.0;        // Percentual de Fechamento na Parcial (%)

input group "=== 3. INVALIDACAO OPERACIONAL E CONTROLE DE PERDA ==="
input bool   InpEnableThesisInvalidation   = true;        // Ativar Invalidacao Rapida de Tese (Fluxo/Estrutura)
input int    InpThesisInvalidGraceMs       = 1500;        // Tempo de Respiro antes de Checar Invalidacao (ms)
input int    InpInvalidationMinAdvPts      = 15;          // Excursao Adversa Minima p/ Invalidar por Fluxo (Pts)
input int    InpStructureBreakBufferPts    = 15;          // Margem Alem da Estrutura p/ Invalidar Tese (Pts)
input int    InpStagnationSeconds          = 45;          // Tempo Maximo Estagnado com Fluxo Contra (s, 0=Desat.)
input bool   InpUseHardBrokerSL            = false;       // Enviar Stop Loss Fisico p/ Corretora
input int    InpMaxLossPoints              = 0;           // Stop Loss Virtual/Fisico (Pontos, 0=Desat.)
input double InpMaxLossMoney               = 0.0;         // Stop Loss Financeiro Liquido (R$, 0=Desat.)
input int    InpMaxHoldTimeSeconds         = 180;         // Tempo Maximo Absoluto da Operacao (s, 0=Desat.)

input group "=== 4. MOTOR DE TICKS (COTACOES vs NEGOCIOS REAIS) ==="
input int    InpFastWindowMs               = 800;         // Janela Ultracurta de Fluxo/Velocidade (ms)
input int    InpSlowWindowMs               = 3000;        // Janela de Contexto de Microestrutura (ms)
input bool   InpAllowTickRuleFallback      = true;        // Permitir Tick Rule em Negocios sem Flag Buy/Sell
input double InpMinVelocityPtsSec          = 25.0;        // Velocidade Minima p/ Impulso (Pts/s)
input double InpMinAccelPtsSec2            = 18.0;        // Aceleracao Minima p/ Impulso (Pts/s^2)
input double InpMinTradeFreqPerSec         = 6.0;         // Frequencia Minima de Negocios Reais (Trades/s)
input double InpMinDeltaImbalance          = 0.38;        // Desequilibrio Minimo de Delta Real (0.10 a 0.90)
input double InpAbsorptionVolMultiplier    = 2.00;        // Multiplicador de Volume Real p/ Absorcao
input double InpMinAbsorptionContracts     = 15.0;        // Volume Minimo Negociado na Janela p/ Absorcao
input int    InpAbsorptionMaxDispPts       = 10;          // Deslocamento Maximo no Esforco de Absorcao (Pts)
input int    InpAbsorptionZonePts          = 20;          // Distancia Maxima do Topo/Fundo p/ Absorcao (Pts)
input int    InpAbsorptionRejectPts        = 10;          // Rejeicao Minima Contra o Esforco Absorvido (Pts)
input int    InpStructureLookbackTicks     = 200;         // Ticks Previos p/ Micro-Topos e Micro-Fundos
input int    InpSweepMaxOvershootPts       = 30;          // Overshoot Maximo em Varredura de Liquidez (Pts)
input int    InpMaxExtensionPoints         = 110;         // Deslocamento Maximo p/ Evitar Entrada Atrasada

input group "=== 5. MOTOR DE DECISAO E 7 MICRO-ESTRATEGIAS ==="
input double InpMinScoreToEnter            = 68.0;        // Pontuacao Minima para Disparo (0 a 100)
input bool   InpEnableS1_Acceleration      = true;        // [S1] Scalping por Aceleracao de Negocios
input bool   InpEnableS2_MicroTrend        = true;        // [S2] Scalping por Continuidade de Microtendencia
input bool   InpEnableS3_Breakout          = true;        // [S3] Scalping por Rompimento com Expansao de Fluxo
input bool   InpEnableS4_LiquiditySweep    = true;        // [S4] Scalping por Retorno de Varredura de Liquidez
input bool   InpEnableS5_Absorption        = true;        // [S5] Scalping por Absorcao Real e Rejeicao
input bool   InpEnableS6_ShortReversal     = true;        // [S6] Scalping por Exaustao e Reversao Curta
input bool   InpEnableS7_FlowImbalance     = true;        // [S7] Scalping por Desequilibrio Extremo Fluxo/DOM
input bool   InpS7RequireRealDOM           = false;       // Exigir DOM Real Ativo para Estrategia S7
input bool   InpEnableAdaptiveWeights      = true;        // Pesos Adaptativos por Expectativa Matematica
input int    InpMinTradesForAdaptation     = 10;          // Amostra Minima de Trades p/ Ajustar Peso

input group "=== 6. GERENCIAMENTO DIARIO E HORARIOS ==="
input double InpDailyLossLimitMoney        = 300.0;       // Limite de Perda Liquida Diaria (R$, 0=Desat.)
input double InpDailyProfitTargetMoney     = 600.0;       // Meta de Lucro Liquido Diario (R$, 0=Desat.)
input int    InpMaxConsecutiveLosses       = 4;           // Maximo de Operacoes Perdedoras Seguidas (0=Desat.)
input int    InpLossStreakPauseMinutes     = 10;          // Pausa Operacional apos Sequencia de Perdas (min)
input string InpStartTime                  = "09:05";     // Horario Inicial para Novas Entradas (HH:MM)
input string InpEndNewEntriesTime          = "17:15";     // Horario Limite para Novas Entradas (HH:MM)
input string InpForceCloseTime             = "17:35";     // Horario de Encerramento Compulsorio (HH:MM)

input group "=== 7. DESIGN SYSTEM UI & TELEMETRIA CSV ==="
input bool   InpPanelEnabled               = true;        // Exibir Painel Operacional no Grafico
input int    InpPanelX                     = 16;          // Posicao X do Painel (px)
input int    InpPanelY                     = 24;          // Posicao Y do Painel (px)
input int    InpPanelRefreshMs             = 250;         // Taxa de Atualizacao Visual (ms)
input bool   InpCsvTelemetryEnabled        = true;        // Gravar Telemetria CSV CORE e EA-SPECIFIC
input string InpCsvPrefix                  = "QFluxWINR"; // Prefixo dos Arquivos em MQL5/Files

input group "=== 8. RECOVERY POR CESTA (MESMA DIRECAO) ==="
input bool   InpRecEnable                  = true;        // Ativar Recovery
input int    InpRecStepPts                 = 150;         // Distancia Contra a Ultima Perna p/ Nova Perna (Pts)
input double InpRecMultiplier              = 2.0;         // Multiplicador do Volume por Nivel (perna = base x mult^nivel)
input int    InpRecMaxLevels               = 3;           // Maximo de Pernas de Recovery (alem da 1a entrada)
input double InpRecMaxBasketContracts      = 15.0;        // Teto de Contratos Somados na Cesta
input int    InpRecTargetPts               = 40;          // Alvo da Cesta sobre o Preco Medio (Pts)
input int    InpRecPullbackPts             = 10;          // Recuo Colado apos o Alvo (Pts, 0=fecha no alvo)
input bool   InpRecDisableLossExits        = true;        // Desligar Saidas por Prejuizo da 1a Perna (cesta trata)
input string InpRecNoNewLegAfter           = "17:00";     // Sem Novas Pernas a partir de (HH:MM, 00:00=sem limite)
input bool   InpRecRequireFlow             = false;       // Exigir Fluxo a Favor p/ Abrir Perna (delta rapido)

input group "=== 9. STOP DA CESTA (DESLIGADO POR PADRAO) ==="
input bool   InpRecUseBasketStopPts        = false;       // Usar Stop da Cesta em Pontos (sobre o preco medio)
input int    InpRecBasketStopPts           = 600;         // Stop da Cesta (Pts contra o preco medio)
input bool   InpRecUseBasketStopMoney      = false;       // Usar Stop da Cesta em Dinheiro
input double InpRecBasketStopMoney         = 500.0;       // Stop da Cesta (R$ de prejuizo flutuante somado)

//+------------------------------------------------------------------+
//| DATA STRUCTURES                                                  |
//+------------------------------------------------------------------+
struct TickRecord
  {
   ulong                 time_msc;
   double                bid;
   double                ask;
   double                mid_price;
   double                last_trade_price;
   double                volume;           // Zero on pure quote updates
   bool                  is_quote_update;
   bool                  is_trade;         // True ONLY on real executed trade events
   ENUM_TRADE_AGGRESSION aggression;
  };

struct StrategyPerformance
  {
   int                   trades;
   int                   wins;
   int                   losses;
   double                gross_profit;
   double                gross_loss;
   double                adaptive_weight;  // Bounded in [0.80, 1.20]
  };

struct PositionRuntimeState
  {
   ulong                 pos_ticket;
   ulong                 pos_id;
   ulong                 trade_id;
   int                   direction;        // +1 Long, -1 Short
   double                volume;
   double                initial_volume;
   double                entry_price;
   double                current_exit_price;
   double                sl;
   double                tp;
   double                gross_pts;
   double                net_pts;
   double                net_money;
   double                peak_profit_pts;
   double                locked_floor_pts;
   bool                  early_lock_active;
   bool                  profit_lock_active;
   bool                  partial_done;
   double                entry_struct_ref; // Structural invalidation level
   ulong                 open_time_msc;
   ulong                 last_close_req_msc;
   ENUM_HFT_STRATEGY     strategy;
   string                entry_reason;
  };

struct MicrostructureSnapshot
  {
   // Quote Microstructure Engine (Bid/Ask updates)
   double                quote_vel_pts_sec;
   double                quote_accel_pts_sec2;
   double                quote_freq_sec;
   double                quote_ofi;        // Order Flow Imbalance from Bid/Ask changes [-1, +1]
   double                disp_fast_pts;
   double                disp_slow_pts;
   double                range_fast_pts;
   double                range_slow_pts;
   int                   directional_run;

   // Executed Trade Engine (Confirmed Last/Volume trades only)
   bool                  has_real_trades;
   double                trade_vel_pts_sec;
   double                trade_accel_pts_sec2;
   double                trade_freq_sec;
   double                feed_buy_vol_fast;
   double                feed_sell_vol_fast;
   double                inferred_buy_vol_fast;
   double                inferred_sell_vol_fast;
   double                unknown_vol_fast;
   double                buy_vol_fast;
   double                sell_vol_fast;
   double                total_vol_fast;
   double                delta_fast;       // Real trade delta [-1.0, +1.0]
   double                delta_slow;       // Real trade slow delta [-1.0, +1.0]
   double                delta_ultra_350ms;
   double                vel_ultra_350ms;
   double                vol_spike_ratio;
   ENUM_ABSORPTION_STATE absorption;

   // Real DOM Engine
   bool                  dom_subscribed;
   bool                  dom_active;
   int                   dom_levels_bid;
   int                   dom_levels_ask;
   double                obi_imbalance;    // Strictly from real DOM book (0.0 if DOM off)
   double                wall_bid_price;
   double                wall_ask_price;
   ulong                 dom_update_msc;

   // Structure, VWAP & Liquidity Engine
   bool                  vwap_available;   // True ONLY when real trade volume > 0
   double                session_vwap;
   int                   micro_trend;      // +1 Bullish, -1 Bearish, 0 Neutral
   int                   m1_secondary_bias;// Secondary context only (+1, -1, 0)
   double                micro_high;
   double                micro_low;
   double                struct_high;
   double                struct_low;
   bool                  is_compressed;
   ENUM_LIQUIDITY_EVENT  liq_event;

   // Regime
   ENUM_MARKET_REGIME    regime;
  };

struct DecisionCandidate
  {
   ENUM_HFT_STRATEGY     strategy;
   int                   direction;        // +1 Buy, -1 Sell, 0 None
   double                score;            // 0 to 100
   string                reason;
  };

struct SystemStateModel
  {
   ENUM_EA_STATE         ea_state;
   string                state_reason;
   bool                  unprotected_risk_warning;

   // Aggregated Position Summary for UI & Telemetry
   bool                  has_position;
   int                   open_positions_count;
   ulong                 primary_ticket;
   ulong                 trade_id;
   int                   pos_direction;
   double                pos_volume;
   double                pos_entry_price;
   double                pos_current_price;
   double                pos_sl;
   double                pos_tp;
   double                pos_float_pts;
   double                pos_net_pts;
   double                pos_float_money;
   double                peak_profit_pts;
   double                locked_floor_pts;
   bool                  profit_lock_active;
   bool                  partial_done;
   ENUM_HFT_STRATEGY     active_pos_strategy;

   // Decision & Execution Tracking
   ENUM_HFT_STRATEGY     last_signal_strategy;
   double                last_signal_score;
   string                last_entry_reason;
   string                last_exit_reason;
   uint                  last_retcode;
   int                   last_error;
   int                   orders_sent;
   int                   orders_rejected;
   double                last_slippage_pts;

   // Reconstructed Daily Performance & Risk
   double                daily_gross_profit;
   double                daily_gross_loss;
   double                daily_net_profit;
   double                daily_commissions;
   double                daily_max_equity;
   double                daily_max_drawdown;
   int                   daily_trades;
   int                   daily_wins;
   int                   consecutive_losses;
   datetime              pause_until_time;

   // Telemetry Tracking
   ulong                 event_counter;
   int                   csv_records_written;
   string                last_event_name;
   string                last_write_time_str;
   bool                  csv_status_ok;
  };

//+------------------------------------------------------------------+
//| GLOBAL OBJECTS & BUFFERS                                         |
//+------------------------------------------------------------------+
CTrade                   g_trade;
CPositionInfo            g_pos_info;
CSymbolInfo              g_symbol;
CAccountInfo             g_account;

MicrostructureSnapshot   g_micro;
SystemStateModel         g_state;
StrategyPerformance      g_strat_perf[8];
PositionRuntimeState     g_pos_track[];

// Circular Tick Buffer (O(1) Ring Buffer)
#define TICK_BUFFER_SIZE 4096
TickRecord               g_tick_buf[TICK_BUFFER_SIZE];
int                      g_tick_head         = 0;
int                      g_tick_count        = 0;
ulong                    g_last_tick_msc     = 0;
int                      g_last_msc_skip     = 0;
double                   g_last_trade_price  = 0.0;

// Real Session VWAP accumulators
double                   g_vwap_pv_sum       = 0.0;
double                   g_vwap_vol_sum      = 0.0;
int                      g_current_day       = -1;

// Liquidity Sweep state memory
double                   g_prev_micro_high   = 0.0;
double                   g_prev_micro_low    = 0.0;
ulong                    g_sweep_high_msc    = 0;
ulong                    g_sweep_low_msc     = 0;
double                   g_sweep_high_ext    = 0.0;
double                   g_sweep_low_ext     = 0.0;

// M1 Secondary Context Cache (Updated only once per minute bar)
datetime                 g_last_m1_bar_time  = 0;

// Timing, Async State & Cooldowns
ulong                    g_last_exit_msc     = 0;
ulong                    g_last_entry_msc    = 0;
ulong                    g_reject_lock_msc   = 0;
ulong                    g_async_pending_msc = 0;
ulong                    g_last_panel_msc    = 0;
datetime                 g_init_time         = 0;

// CSV File Handles
int                      g_csv_core_handle   = INVALID_HANDLE;
int                      g_csv_ext_handle    = INVALID_HANDLE;

#define UI_PREFIX "QFLUXR_UI_"
#define QFX_NAME  "WIN_QuantumFlux_HFT_REC"
#define QFX_VER   "REC-1.00"

// Recovery: estado da cesta (recalculado das posicoes abertas a cada tick; recarga nao perde)
bool                     g_rec_allowed       = false;  // recovery ligado e conta hedging
int                      g_rec_legs          = 0;
int                      g_rec_dir           = 0;
double                   g_rec_volume        = 0.0;
double                   g_rec_avg_price     = 0.0;
double                   g_rec_last_price    = 0.0;
double                   g_rec_gross_pts     = 0.0;
double                   g_rec_float_money   = 0.0;
double                   g_rec_peak_pts      = 0.0;
bool                     g_rec_armed         = false;
ulong                    g_rec_leg_lock_msc  = 0;
bool                     g_rec_closing       = false;  // cesta mandada fechar neste tick

//+------------------------------------------------------------------+
//| HELPER FUNCTIONS                                                 |
//+------------------------------------------------------------------+
ulong GetMarketTimeMsc()
  {
   if(g_last_tick_msc > 0)
      return g_last_tick_msc;
   MqlTick tk;
   if(SymbolInfoTick(_Symbol, tk) && tk.time_msc > 0)
      return (ulong)tk.time_msc;
   return (ulong)TimeCurrent() * 1000ULL;
  }

string StateToString(ENUM_EA_STATE st)
  {
   switch(st)
     {
      case STATE_READY:             return "READY";
      case STATE_WAITING_SIGNAL:    return "WAITING_SIGNAL";
      case STATE_SIGNAL_DETECTED:   return "SIGNAL_DETECTED";
      case STATE_ENTRY_PENDING:     return "ENTRY_PENDING";
      case STATE_IN_POSITION:       return "IN_POSITION";
      case STATE_MANAGING_POSITION: return "MANAGING_POS";
      case STATE_EXIT_PENDING:      return "EXIT_PENDING";
      case STATE_BLOCKED:           return "BLOCKED";
      case STATE_ERROR:             return "ERROR";
      case STATE_DISABLED:          return "DISABLED";
     }
   return "UNKNOWN";
  }

string RegimeToString(ENUM_MARKET_REGIME reg)
  {
   switch(reg)
     {
      case REGIME_RANGING:         return "LATERAL / RANGE";
      case REGIME_MODERATE_TREND:  return "TENDENCIA MOD.";
      case REGIME_STRONG_TREND:    return "TENDENCIA FORTE";
      case REGIME_ACCELERATION:    return "ACELERACAO";
      case REGIME_EXHAUSTION:      return "EXAUSTAO";
      case REGIME_HIGH_VOLATILITY: return "ALTA VOLATIL.";
      case REGIME_LOW_VOLATILITY:  return "BAIXA VOLATIL.";
      case REGIME_DISORDERLY:      return "DESORDENADO [VETO]";
     }
   return "UNKNOWN";
  }

string StrategyToString(ENUM_HFT_STRATEGY st)
  {
   switch(st)
     {
      case STRAT_NONE:              return "NONE";
      case STRAT_1_ACCELERATION:    return "S1_ACCELERATION";
      case STRAT_2_MICROTREND_CONT: return "S2_MICROTREND";
      case STRAT_3_TRUE_BREAKOUT:   return "S3_BREAKOUT";
      case STRAT_4_LIQUIDITY_SWEEP: return "S4_LIQ_SWEEP";
      case STRAT_5_ABSORPTION_REJ:  return "S5_ABSORPTION";
      case STRAT_6_SHORT_REVERSAL:  return "S6_SHORT_REV";
      case STRAT_7_FLOW_IMBALANCE:  return "S7_FLOW_IMB";
     }
   return "NONE";
  }

string AbsorptionToString(ENUM_ABSORPTION_STATE ab)
  {
   switch(ab)
     {
      case ABSORPTION_NONE:        return "NONE";
      case ABSORPTION_BUY_AT_TOP:  return "BUY_ABSORBED_TOP";
      case ABSORPTION_SELL_AT_BOT: return "SELL_ABSORBED_BOT";
     }
   return "NONE";
  }

string LiqEventToString(ENUM_LIQUIDITY_EVENT le)
  {
   switch(le)
     {
      case LIQ_EVENT_NONE:        return "NORMAL";
      case LIQ_SWEEP_HIGH_REJECT: return "SWEEP_HIGH_REJ";
      case LIQ_SWEEP_LOW_REJECT:  return "SWEEP_LOW_REJ";
      case LIQ_BREAK_HIGH_CONF:   return "BREAK_HIGH_OK";
      case LIQ_BREAK_LOW_CONF:    return "BREAK_LOW_OK";
     }
   return "NORMAL";
  }

double NormalizePriceTick(double price)
  {
   double tick_size = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   if(tick_size <= 0.0)
      tick_size = g_symbol.TickSize();
   if(tick_size <= 0.0)
      tick_size = _Point;
   return NormalizeDouble(MathRound(price / tick_size) * tick_size, (int)SymbolInfoInteger(_Symbol, SYMBOL_DIGITS));
  }

double NormalizeVolumeStep(double vol)
  {
   double min_vol  = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
   double max_vol  = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
   double step_vol = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
   if(step_vol <= 0.0)
      step_vol = 1.0;
   double res = MathFloor((vol + 1e-9) / step_vol) * step_vol;
   if(res < min_vol)
      res = min_vol;
   if(res > max_vol)
      res = max_vol;
   return NormalizeDouble(res, 2);
  }

double GetPointMoneyValue()
  {
   double tick_val  = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE);
   double tick_size = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   double pt        = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
   if(pt <= 0.0)
      pt = 1.0;
   if(tick_val > 0.0 && tick_size > 0.0)
      return (tick_val / tick_size) * pt;
   return 0.20; // Fallback B3 WIN (R$ 0.20 per point per contract)
  }

ENUM_ORDER_TYPE_FILLING GetSupportedFillingMode()
  {
   uint filling = (uint)SymbolInfoInteger(_Symbol, SYMBOL_FILLING_MODE);
   if((filling & SYMBOL_FILLING_FOK) != 0)
      return ORDER_FILLING_FOK;
   if((filling & SYMBOL_FILLING_IOC) != 0)
      return ORDER_FILLING_IOC;
   return ORDER_FILLING_RETURN;
  }

int ParseTimeMinutes(string hhmm)
  {
   string parts[];
   int count = StringSplit(hhmm, ':', parts);
   if(count < 2)
      return 0;
   int h = (int)StringToInteger(parts[0]);
   int m = (int)StringToInteger(parts[1]);
   return h * 60 + m;
  }

//+------------------------------------------------------------------+
//| STATE PERSISTENCE ENGINE (RECOVERY AFTER MT5 RESTART)            |
//+------------------------------------------------------------------+
string GetPersistenceFilePath()
  {
   return "Telemetry_HFT\\" + InpCsvPrefix + "_" + _Symbol + "_" + IntegerToString((long)InpMagicNumber) + "_state.csv";
  }

void SaveRuntimeState()
  {
   FolderCreate("Telemetry_HFT", 0);
   int h = FileOpen(GetPersistenceFilePath(), FILE_WRITE | FILE_CSV | FILE_ANSI, ';');
   if(h == INVALID_HANDLE)
      return;

   FileWrite(h, "HEADER", IntegerToString((long)g_state.trade_id), IntegerToString(g_state.consecutive_losses), IntegerToString((long)g_state.pause_until_time));

   for(int s = 1; s <= 7; s++)
     {
      FileWrite(h, "STRAT", IntegerToString(s),
                IntegerToString(g_strat_perf[s].trades),
                IntegerToString(g_strat_perf[s].wins),
                IntegerToString(g_strat_perf[s].losses),
                DoubleToString(g_strat_perf[s].gross_profit, 2),
                DoubleToString(g_strat_perf[s].gross_loss, 2),
                DoubleToString(g_strat_perf[s].adaptive_weight, 4));
     }

   int pos_cnt = ArraySize(g_pos_track);
   for(int i = 0; i < pos_cnt; i++)
     {
      FileWrite(h, "POS",
                IntegerToString((long)g_pos_track[i].pos_ticket),
                IntegerToString((long)g_pos_track[i].pos_id),
                IntegerToString((long)g_pos_track[i].trade_id),
                DoubleToString(g_pos_track[i].initial_volume, 2),
                DoubleToString(g_pos_track[i].peak_profit_pts, 2),
                DoubleToString(g_pos_track[i].locked_floor_pts, 2),
                IntegerToString(g_pos_track[i].early_lock_active ? 1 : 0),
                IntegerToString(g_pos_track[i].profit_lock_active ? 1 : 0),
                IntegerToString(g_pos_track[i].partial_done ? 1 : 0),
                DoubleToString(g_pos_track[i].entry_struct_ref, _Digits),
                IntegerToString((long)g_pos_track[i].open_time_msc),
                IntegerToString((int)g_pos_track[i].strategy),
                g_pos_track[i].entry_reason);
     }

   FileClose(h);
  }

void LoadRuntimeState()
  {
   string path = GetPersistenceFilePath();
   // Testador: cada passagem/backtest comeca limpo. Sem isso, a pausa, a sequencia de perdas, os pesos
   // e as posicoes gravadas pelo teste anterior eram herdados (dias sem operar, resultados contaminados).
   if(MQLInfoInteger(MQL_TESTER))
     {
      FileDelete(path, 0);
      return;
     }
   if(!FileIsExist(path, 0))
      return;

   int h = FileOpen(path, FILE_READ | FILE_CSV | FILE_ANSI, ';');
   if(h == INVALID_HANDLE)
      return;

   while(!FileIsEnding(h))
     {
      string rec_type = FileReadString(h);
      if(rec_type == "HEADER")
        {
         g_state.trade_id           = (ulong)StringToInteger(FileReadString(h));
         g_state.consecutive_losses = (int)StringToInteger(FileReadString(h));
         g_state.pause_until_time   = (datetime)StringToInteger(FileReadString(h));
        }
      else if(rec_type == "STRAT")
        {
         int s = (int)StringToInteger(FileReadString(h));
         if(s >= 1 && s <= 7)
           {
            g_strat_perf[s].trades          = (int)StringToInteger(FileReadString(h));
            g_strat_perf[s].wins            = (int)StringToInteger(FileReadString(h));
            g_strat_perf[s].losses          = (int)StringToInteger(FileReadString(h));
            g_strat_perf[s].gross_profit    = StringToDouble(FileReadString(h));
            g_strat_perf[s].gross_loss      = StringToDouble(FileReadString(h));
            g_strat_perf[s].adaptive_weight = StringToDouble(FileReadString(h));
           }
        }
      else if(rec_type == "POS")
        {
         PositionRuntimeState ps;
         ps.pos_ticket         = (ulong)StringToInteger(FileReadString(h));
         ps.pos_id             = (ulong)StringToInteger(FileReadString(h));
         ps.trade_id           = (ulong)StringToInteger(FileReadString(h));
         ps.initial_volume     = StringToDouble(FileReadString(h));
         ps.peak_profit_pts    = StringToDouble(FileReadString(h));
         ps.locked_floor_pts   = StringToDouble(FileReadString(h));
         ps.early_lock_active  = (StringToInteger(FileReadString(h)) != 0);
         ps.profit_lock_active = (StringToInteger(FileReadString(h)) != 0);
         ps.partial_done       = (StringToInteger(FileReadString(h)) != 0);
         ps.entry_struct_ref   = StringToDouble(FileReadString(h));
         ps.open_time_msc      = (ulong)StringToInteger(FileReadString(h));
         ps.strategy           = (ENUM_HFT_STRATEGY)StringToInteger(FileReadString(h));
         ps.entry_reason       = FileReadString(h);
         ps.last_close_req_msc = 0;

         int n = ArraySize(g_pos_track);
         ArrayResize(g_pos_track, n + 1);
         g_pos_track[n] = ps;
        }
     }

   FileClose(h);
  }

//+------------------------------------------------------------------+
//| TELEMETRY ENGINE (CSV CORE + CSV EA-SPECIFIC)                    |
//+------------------------------------------------------------------+
void InitTelemetryCsv()
  {
   if(!InpCsvTelemetryEnabled)
     {
      g_state.csv_status_ok = false;
      return;
     }

   string folder = "Telemetry_HFT";
   FolderCreate(folder, 0);

   // magic no nome: duas instancias no mesmo simbolo nao disputam o mesmo arquivo
   string base_name = folder + "\\" + InpCsvPrefix + "_" + _Symbol + "_" + IntegerToString((long)InpMagicNumber);
   string core_path = base_name + "_telemetry_core.csv";
   string ext_path  = base_name + "_telemetry_hft_ext.csv";

   bool core_exists = FileIsExist(core_path, 0);
   g_csv_core_handle = FileOpen(core_path, FILE_READ | FILE_WRITE | FILE_CSV | FILE_ANSI | FILE_SHARE_READ, ';');
   if(g_csv_core_handle != INVALID_HANDLE)
     {
      if(!core_exists || FileSize(g_csv_core_handle) == 0)
        {
         FileWrite(g_csv_core_handle,
                   "timestamp","server_time","local_time","date","event","event_id",
                   "ea_name","ea_version","schema_version","symbol","timeframe","magic_number",
                   "account_login","strategy_state","position_state","direction","trade_id",
                   "ticket","position_id","order_id","deal_id","volume","price","bid","ask",
                   "spread_points","spread_price","sl","tp","balance","equity","free_margin",
                   "drawdown","profit","risk_percent","risk_money","bar_time","bar_index",
                   "error_code","retcode","message");
        }
      else
        {
         FileSeek(g_csv_core_handle, 0, SEEK_END);
        }
     }

   bool ext_exists = FileIsExist(ext_path, 0);
   g_csv_ext_handle = FileOpen(ext_path, FILE_READ | FILE_WRITE | FILE_CSV | FILE_ANSI | FILE_SHARE_READ, ';');
   if(g_csv_ext_handle != INVALID_HANDLE)
     {
      if(!ext_exists || FileSize(g_csv_ext_handle) == 0)
        {
         FileWrite(g_csv_ext_handle,
                   "timestamp","event_id","trade_id","event","regime","active_strategy",
                   "score","trade_vel","trade_accel","trade_freq","quote_vel","quote_ofi",
                   "delta_fast","delta_slow","feed_buy_vol","feed_sell_vol","inferred_buy_vol",
                   "inferred_sell_vol","unknown_vol","vol_spike_ratio","absorption_state",
                   "dom_active","obi_imbalance","vwap_real","liquidity_state","micro_trend",
                   "peak_profit_pts","lock_floor_pts","entry_reason","exit_reason");
        }
      else
        {
         FileSeek(g_csv_ext_handle, 0, SEEK_END);
        }
     }

   g_state.csv_status_ok = (g_csv_core_handle != INVALID_HANDLE && g_csv_ext_handle != INVALID_HANDLE);
  }

void CloseTelemetryCsv()
  {
   if(g_csv_core_handle != INVALID_HANDLE)
     {
      FileFlush(g_csv_core_handle);
      FileClose(g_csv_core_handle);
      g_csv_core_handle = INVALID_HANDLE;
     }
   if(g_csv_ext_handle != INVALID_HANDLE)
     {
      FileFlush(g_csv_ext_handle);
      FileClose(g_csv_ext_handle);
      g_csv_ext_handle = INVALID_HANDLE;
     }
  }

void LogTelemetryEvent(string event_name,
                       string message,
                       ulong order_id = 0,
                       ulong deal_id = 0,
                       double exec_price = 0.0)
  {
   g_state.event_counter++;
   g_state.last_event_name = event_name;
   datetime srv_now = TimeCurrent();
   datetime loc_now = TimeLocal();
   g_state.last_write_time_str = TimeToString(srv_now, TIME_SECONDS);

   if(!InpCsvTelemetryEnabled || !g_state.csv_status_ok)
      return;

   ulong ts_msc = GetMarketTimeMsc();
   double bid   = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double ask   = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   double pt    = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
   if(pt <= 0.0)
      pt = 1.0;

   double spread_price = MathMax(0.0, ask - bid);
   int    spread_pts   = (int)MathRound(spread_price / pt);
   double price_used   = (exec_price > 0.0) ? exec_price : ((bid + ask) * 0.5);

   string pos_state_str = g_state.has_position ? "OPEN" : "FLAT";
   string dir_str       = "NONE";
   if(g_state.has_position)
      dir_str = (g_state.pos_direction > 0) ? "BUY" : "SELL";

   double bal = g_account.Balance();
   double eq  = g_account.Equity();
   double fm  = g_account.FreeMargin();

   double risk_money = (InpMaxLossMoney > 0.0) ? InpMaxLossMoney : 0.0;
   double risk_pct   = (bal > 0.0 && risk_money > 0.0) ? (risk_money / bal * 100.0) : 0.0;

   if(g_csv_core_handle != INVALID_HANDLE)
     {
      FileWrite(g_csv_core_handle,
                IntegerToString((long)ts_msc),
                TimeToString(srv_now, TIME_DATE | TIME_SECONDS),
                TimeToString(loc_now, TIME_DATE | TIME_SECONDS),
                TimeToString(srv_now, TIME_DATE),
                event_name,
                IntegerToString((long)g_state.event_counter),
                QFX_NAME,
                QFX_VER,
                "2.0",
                _Symbol,
                EnumToString(_Period),
                IntegerToString((long)InpMagicNumber),
                IntegerToString(AccountInfoInteger(ACCOUNT_LOGIN)),
                StateToString(g_state.ea_state),
                pos_state_str,
                dir_str,
                IntegerToString((long)g_state.trade_id),
                IntegerToString((long)g_state.primary_ticket),
                IntegerToString((long)g_state.primary_ticket),
                IntegerToString((long)order_id),
                IntegerToString((long)deal_id),
                DoubleToString(g_state.has_position ? g_state.pos_volume : InpContracts, 2),
                DoubleToString(price_used, _Digits),
                DoubleToString(bid, _Digits),
                DoubleToString(ask, _Digits),
                IntegerToString(spread_pts),
                DoubleToString(spread_price, _Digits),
                DoubleToString(g_state.pos_sl, _Digits),
                DoubleToString(g_state.pos_tp, _Digits),
                DoubleToString(bal, 2),
                DoubleToString(eq, 2),
                DoubleToString(fm, 2),
                DoubleToString(g_state.daily_max_drawdown, 2),
                DoubleToString(g_state.pos_float_money, 2),
                DoubleToString(risk_pct, 2),
                DoubleToString(risk_money, 2),
                TimeToString(g_last_m1_bar_time, TIME_DATE | TIME_MINUTES),
                "0",
                IntegerToString(g_state.last_error),
                IntegerToString((long)g_state.last_retcode),
                message);
     }

   if(g_csv_ext_handle != INVALID_HANDLE)
     {
      FileWrite(g_csv_ext_handle,
                IntegerToString((long)ts_msc),
                IntegerToString((long)g_state.event_counter),
                IntegerToString((long)g_state.trade_id),
                event_name,
                RegimeToString(g_micro.regime),
                StrategyToString(g_state.last_signal_strategy),
                DoubleToString(g_state.last_signal_score, 1),
                DoubleToString(g_micro.trade_vel_pts_sec, 2),
                DoubleToString(g_micro.trade_accel_pts_sec2, 2),
                DoubleToString(g_micro.trade_freq_sec, 2),
                DoubleToString(g_micro.quote_vel_pts_sec, 2),
                DoubleToString(g_micro.quote_ofi, 3),
                DoubleToString(g_micro.delta_fast, 3),
                DoubleToString(g_micro.delta_slow, 3),
                DoubleToString(g_micro.feed_buy_vol_fast, 1),
                DoubleToString(g_micro.feed_sell_vol_fast, 1),
                DoubleToString(g_micro.inferred_buy_vol_fast, 1),
                DoubleToString(g_micro.inferred_sell_vol_fast, 1),
                DoubleToString(g_micro.unknown_vol_fast, 1),
                DoubleToString(g_micro.vol_spike_ratio, 2),
                AbsorptionToString(g_micro.absorption),
                g_micro.dom_active ? "TRUE" : "FALSE",
                DoubleToString(g_micro.obi_imbalance, 3),
                g_micro.vwap_available ? DoubleToString(g_micro.session_vwap, _Digits) : "not_applicable",
                LiqEventToString(g_micro.liq_event),
                IntegerToString(g_micro.micro_trend),
                DoubleToString(g_state.peak_profit_pts, 1),
                DoubleToString(g_state.locked_floor_pts, 1),
                g_state.last_entry_reason,
                g_state.last_exit_reason);
     }

   g_state.csv_records_written++;
   if(g_state.csv_records_written % 20 == 0)
     {
      if(g_csv_core_handle != INVALID_HANDLE)
         FileFlush(g_csv_core_handle);
      if(g_csv_ext_handle != INVALID_HANDLE)
         FileFlush(g_csv_ext_handle);
     }
  }

//+------------------------------------------------------------------+
//| MODULE 1: STRICT TICK & ORDER FLOW ENGINE (QUOTES vs TRADES)     |
//+------------------------------------------------------------------+
void PushTickToRingBuffer(const MqlTick &tk)
  {
   bool flag_bid  = ((tk.flags & TICK_FLAG_BID) != 0);
   bool flag_ask  = ((tk.flags & TICK_FLAG_ASK) != 0);
   bool flag_last = ((tk.flags & TICK_FLAG_LAST) != 0);
   bool flag_vol  = ((tk.flags & TICK_FLAG_VOLUME) != 0);
   bool flag_buy  = ((tk.flags & TICK_FLAG_BUY) != 0);
   bool flag_sell = ((tk.flags & TICK_FLAG_SELL) != 0);

   double bid = tk.bid;
   double ask = tk.ask;
   if(bid <= 0.0 && g_tick_count > 0)
      bid = g_tick_buf[(g_tick_head - 1 + TICK_BUFFER_SIZE) % TICK_BUFFER_SIZE].bid;
   if(ask <= 0.0 && g_tick_count > 0)
      ask = g_tick_buf[(g_tick_head - 1 + TICK_BUFFER_SIZE) % TICK_BUFFER_SIZE].ask;

   bool has_quote   = (bid > 0.0 && ask > 0.0 && ask >= bid);
   double mid_price = has_quote ? ((bid + ask) * 0.5) : tk.last;
   if(mid_price <= 0.0)
      return;

   double raw_vol = (tk.volume_real > 0.0) ? tk.volume_real : (double)tk.volume;

   // A tick is an executed trade ONLY if trade/volume flags are set AND Last/Volume are positive
   bool is_trade = ((flag_last || flag_vol || flag_buy || flag_sell) && tk.last > 0.0 && raw_vol > 0.0);

   // Guard against historical tester ticks where Last is frozen far outside current Bid/Ask
   if(is_trade && has_quote)
     {
      if(tk.last < (bid - 50.0) || tk.last > (ask + 50.0))
         is_trade = false;
     }

   ENUM_TRADE_AGGRESSION agg = AGG_NONE_QUOTE;
   double trade_vol          = 0.0;
   double trade_price        = g_last_trade_price;

   if(is_trade)
     {
      trade_vol   = raw_vol;
      trade_price = tk.last;

      // 1. Primary Classification: Direct Exchange Feed Flags
      if(flag_buy && !flag_sell)
         agg = AGG_FEED_BUY;
      else if(flag_sell && !flag_buy)
         agg = AGG_FEED_SELL;
      else if(InpAllowTickRuleFallback)
        {
         // 2. Secondary Classification: Lee-Ready & Tick Rule ONLY on confirmed trade ticks
         if(has_quote && tk.last >= ask)
            agg = AGG_TICKRULE_BUY;
         else if(has_quote && tk.last <= bid)
            agg = AGG_TICKRULE_SELL;
         else if(g_last_trade_price > 0.0)
           {
            if(tk.last > g_last_trade_price + 1e-5)
               agg = AGG_TICKRULE_BUY;
            else if(tk.last < g_last_trade_price - 1e-5)
               agg = AGG_TICKRULE_SELL;
            else
               agg = AGG_UNKNOWN; // Never invent aggression if price did not change inside spread
           }
         else
            agg = AGG_UNKNOWN;
        }
      else
        {
         agg = AGG_UNKNOWN;
        }

      g_last_trade_price = tk.last;

      // Update Real Session VWAP strictly from confirmed executed trades
      g_vwap_pv_sum  += tk.last * trade_vol;
      g_vwap_vol_sum += trade_vol;
      if(g_vwap_vol_sum > 0.0)
        {
         g_micro.vwap_available = true;
         g_micro.session_vwap   = g_vwap_pv_sum / g_vwap_vol_sum;
        }
     }

   g_tick_buf[g_tick_head].time_msc         = (ulong)tk.time_msc;
   g_tick_buf[g_tick_head].bid              = bid;
   g_tick_buf[g_tick_head].ask              = ask;
   g_tick_buf[g_tick_head].mid_price        = mid_price;
   g_tick_buf[g_tick_head].last_trade_price = (trade_price > 0.0) ? trade_price : mid_price;
   g_tick_buf[g_tick_head].volume           = trade_vol;
   g_tick_buf[g_tick_head].is_quote_update  = (flag_bid || flag_ask || !is_trade);
   g_tick_buf[g_tick_head].is_trade         = is_trade;
   g_tick_buf[g_tick_head].aggression       = agg;

   g_tick_head = (g_tick_head + 1) % TICK_BUFFER_SIZE;
   if(g_tick_count < TICK_BUFFER_SIZE)
      g_tick_count++;
  }

void ReconstructDailyStatsFromHistory();

void IngestNewTicks()
  {
   MqlTick cur_tick;
   if(!SymbolInfoTick(_Symbol, cur_tick))
      return;

   MqlDateTime dt;
   TimeToStruct(TimeCurrent(), dt);
   if(dt.day_of_year != g_current_day)
     {
      g_current_day          = dt.day_of_year;
      g_vwap_pv_sum          = 0.0;
      g_vwap_vol_sum         = 0.0;
      g_micro.vwap_available = false;
      g_micro.session_vwap   = 0.0;
      g_state.daily_max_equity   = AccountInfoDouble(ACCOUNT_EQUITY);
      g_state.daily_max_drawdown = 0.0;
      ReconstructDailyStatsFromHistory();
     }

   MqlTick batch[];
   if(g_last_tick_msc == 0)
     {
      int copied = CopyTicks(_Symbol, batch, COPY_TICKS_ALL, 0, 512);
      if(copied > 0)
        {
         for(int i = 0; i < copied; i++)
            PushTickToRingBuffer(batch[i]);
         g_last_tick_msc = (ulong)batch[copied - 1].time_msc;
         g_last_msc_skip = 0;
         for(int i = copied - 1; i >= 0; i--)
           {
            if((ulong)batch[i].time_msc == g_last_tick_msc)
               g_last_msc_skip++;
            else
               break;
           }
         return;
        }
      else
        {
         PushTickToRingBuffer(cur_tick);
         g_last_tick_msc = (ulong)cur_tick.time_msc;
         g_last_msc_skip = 1;
         return;
        }
     }

   int copied = CopyTicksRange(_Symbol, batch, COPY_TICKS_ALL, g_last_tick_msc, 0);
   if(copied > 0)
     {
      int skipped_at_start = 0;
      ulong newest_msc     = g_last_tick_msc;
      int newest_msc_count = 0;

      for(int i = 0; i < copied; i++)
        {
         if((ulong)batch[i].time_msc == g_last_tick_msc && skipped_at_start < g_last_msc_skip)
           {
            skipped_at_start++;
            continue;
           }
         PushTickToRingBuffer(batch[i]);
        }

      newest_msc = (ulong)batch[copied - 1].time_msc;
      for(int i = copied - 1; i >= 0; i--)
        {
         if((ulong)batch[i].time_msc == newest_msc)
            newest_msc_count++;
         else
            break;
        }
      g_last_tick_msc = newest_msc;
      g_last_msc_skip = newest_msc_count;
     }
   else
     {
      ulong cur_msc = (ulong)cur_tick.time_msc;
      if(cur_msc > g_last_tick_msc)
        {
         PushTickToRingBuffer(cur_tick);
         g_last_tick_msc = cur_msc;
         g_last_msc_skip = 1;
        }
     }
  }

void ComputeMicrostructureMetrics()
  {
   if(g_tick_count < 15)
      return;

   double pt = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
   if(pt <= 0.0)
      pt = 1.0;

   int newest_idx       = (g_tick_head - 1 + TICK_BUFFER_SIZE) % TICK_BUFFER_SIZE;
   ulong now_msc        = g_tick_buf[newest_idx].time_msc;
   double curr_mid      = g_tick_buf[newest_idx].mid_price;
   double curr_trade_p  = g_tick_buf[newest_idx].last_trade_price;

   ulong fast_win_u     = (ulong)MathMax(100, InpFastWindowMs);
   ulong half_win_u     = (ulong)MathMax(50, InpFastWindowMs / 2);
   ulong ultra_win_u    = 350ULL;
   ulong slow_win_u     = (ulong)MathMax(300, InpSlowWindowMs);

   ulong fast_cut       = (now_msc > fast_win_u)  ? (now_msc - fast_win_u)  : 0;
   ulong half_cut       = (now_msc > half_win_u)  ? (now_msc - half_win_u)  : 0;
   ulong ultra_cut      = (now_msc > ultra_win_u) ? (now_msc - ultra_win_u) : 0;
   ulong slow_cut       = (now_msc > slow_win_u)  ? (now_msc - slow_win_u)  : 0;

   double mid_at_fast   = curr_mid, mid_at_half   = curr_mid, mid_at_slow   = curr_mid;
   double trade_at_fast = curr_trade_p, trade_at_half = curr_trade_p, trade_at_ultra = curr_trade_p;

   double fast_high = curr_mid, fast_low = curr_mid;
   double slow_high = curr_mid, slow_low = curr_mid;

   double feed_buy_fast = 0.0, feed_sell_fast = 0.0;
   double inf_buy_fast  = 0.0, inf_sell_fast  = 0.0;
   double unk_vol_fast  = 0.0;

   double buy_vol_slow  = 0.0, sell_vol_slow  = 0.0, unk_vol_slow = 0.0;
   double buy_vol_ultra = 0.0, sell_vol_ultra = 0.0;

   int    quote_ticks_fast = 0;
   int    trade_ticks_fast = 0;
   int    quote_up_steps   = 0;
   int    quote_dn_steps   = 0;

   int    dir_run          = 0;
   bool   run_active       = true;
   double prev_iter_p      = curr_mid;

   double prior_micro_hi   = 0.0;
   double prior_micro_lo   = 0.0;
   double all_micro_hi     = curr_mid;
   double all_micro_lo     = curr_mid;
   int    lookback_lim     = MathMin(g_tick_count, InpStructureLookbackTicks);

   for(int i = 0; i < g_tick_count; i++)
     {
      int idx = (newest_idx - i + TICK_BUFFER_SIZE) % TICK_BUFFER_SIZE;
      const TickRecord tk = g_tick_buf[idx];

      if(i < lookback_lim)
        {
         if(tk.mid_price > all_micro_hi)
            all_micro_hi = tk.mid_price;
         if(tk.mid_price < all_micro_lo)
            all_micro_lo = tk.mid_price;

         if(tk.time_msc < fast_cut || i >= 12)
           {
            if(prior_micro_hi == 0.0 || tk.mid_price > prior_micro_hi)
               prior_micro_hi = tk.mid_price;
            if(prior_micro_lo == 0.0 || tk.mid_price < prior_micro_lo)
               prior_micro_lo = tk.mid_price;
           }
        }

      if(run_active && i > 0)
        {
         double step_diff = (prev_iter_p - tk.mid_price) / pt;
         if(step_diff > 0.5)
           {
            if(dir_run >= 0)
              {
               dir_run++;
               prev_iter_p = tk.mid_price;
              }
            else
               run_active = false;
           }
         else if(step_diff < -0.5)
           {
            if(dir_run <= 0)
              {
               dir_run--;
               prev_iter_p = tk.mid_price;
              }
            else
               run_active = false;
           }
        }

      if(tk.time_msc >= ultra_cut)
        {
         trade_at_ultra = tk.last_trade_price;
         if(tk.is_trade)
           {
            if(tk.aggression == AGG_FEED_BUY || tk.aggression == AGG_TICKRULE_BUY)
               buy_vol_ultra += tk.volume;
            else if(tk.aggression == AGG_FEED_SELL || tk.aggression == AGG_TICKRULE_SELL)
               sell_vol_ultra += tk.volume;
           }
        }

      if(tk.time_msc >= half_cut)
        {
         mid_at_half   = tk.mid_price;
         trade_at_half = tk.last_trade_price;
        }

      if(tk.time_msc >= fast_cut)
        {
         mid_at_fast   = tk.mid_price;
         trade_at_fast = tk.last_trade_price;

         if(tk.mid_price > fast_high)
            fast_high = tk.mid_price;
         if(tk.mid_price < fast_low)
            fast_low = tk.mid_price;

         if(tk.is_quote_update)
            quote_ticks_fast++;

         if(i > 0)
           {
            int next_idx = (idx + 1) % TICK_BUFFER_SIZE;
            if(g_tick_buf[next_idx].mid_price > tk.mid_price + 1e-5)
               quote_up_steps++;
            else if(g_tick_buf[next_idx].mid_price < tk.mid_price - 1e-5)
               quote_dn_steps++;
           }

         if(tk.is_trade)
           {
            trade_ticks_fast++;
            if(tk.aggression == AGG_FEED_BUY)
               feed_buy_fast += tk.volume;
            else if(tk.aggression == AGG_FEED_SELL)
               feed_sell_fast += tk.volume;
            else if(tk.aggression == AGG_TICKRULE_BUY)
               inf_buy_fast += tk.volume;
            else if(tk.aggression == AGG_TICKRULE_SELL)
               inf_sell_fast += tk.volume;
            else
               unk_vol_fast += tk.volume;
           }
        }

      if(tk.time_msc >= slow_cut)
        {
         mid_at_slow = tk.mid_price;
         if(tk.mid_price > slow_high)
            slow_high = tk.mid_price;
         if(tk.mid_price < slow_low)
            slow_low = tk.mid_price;

         if(tk.is_trade)
           {
            if(tk.aggression == AGG_FEED_BUY || tk.aggression == AGG_TICKRULE_BUY)
               buy_vol_slow += tk.volume;
            else if(tk.aggression == AGG_FEED_SELL || tk.aggression == AGG_TICKRULE_SELL)
               sell_vol_slow += tk.volume;
            else
               unk_vol_slow += tk.volume;
           }
        }
      else if(i >= lookback_lim)
        {
         break;
        }
     }

   if(prior_micro_hi <= 0.0)
      prior_micro_hi = all_micro_hi;
   if(prior_micro_lo <= 0.0)
      prior_micro_lo = all_micro_lo;

   double fast_sec = MathMax(0.20, (double)InpFastWindowMs / 1000.0);
   double half_sec = MathMax(0.10, fast_sec * 0.5);
   double slow_sec = MathMax(0.50, (double)InpSlowWindowMs / 1000.0);

   // 1. Quote Microstructure Metrics
   g_micro.disp_fast_pts        = (curr_mid - mid_at_fast) / pt;
   g_micro.disp_slow_pts        = (curr_mid - mid_at_slow) / pt;
   g_micro.quote_vel_pts_sec    = g_micro.disp_fast_pts / fast_sec;

   double q_vel_recent          = ((curr_mid - mid_at_half) / pt) / half_sec;
   double q_vel_prev            = ((mid_at_half - mid_at_fast) / pt) / half_sec;
   g_micro.quote_accel_pts_sec2 = (q_vel_recent - q_vel_prev) / half_sec;
   g_micro.quote_freq_sec       = (double)quote_ticks_fast / fast_sec;
   g_micro.directional_run      = dir_run;

   int total_q_steps = quote_up_steps + quote_dn_steps;
   g_micro.quote_ofi = (total_q_steps > 0) ? ((double)(quote_up_steps - quote_dn_steps) / (double)total_q_steps) : 0.0;

   // 2. Executed Trade Microstructure Metrics
   g_micro.feed_buy_vol_fast      = feed_buy_fast;
   g_micro.feed_sell_vol_fast     = feed_sell_fast;
   g_micro.inferred_buy_vol_fast  = inf_buy_fast;
   g_micro.inferred_sell_vol_fast = inf_sell_fast;
   g_micro.unknown_vol_fast       = unk_vol_fast;

   double buy_fast  = feed_buy_fast + inf_buy_fast;
   double sell_fast = feed_sell_fast + inf_sell_fast;
   double tot_fast  = buy_fast + sell_fast + unk_vol_fast;
   double tot_slow  = buy_vol_slow + sell_vol_slow + unk_vol_slow;

   g_micro.buy_vol_fast    = buy_fast;
   g_micro.sell_vol_fast   = sell_fast;
   g_micro.total_vol_fast  = tot_fast;
   g_micro.has_real_trades = (tot_slow > 0.0 && trade_ticks_fast > 0);
   g_micro.trade_freq_sec  = (double)trade_ticks_fast / fast_sec;

   if((buy_fast + sell_fast) > 0.0)
      g_micro.delta_fast = (buy_fast - sell_fast) / (buy_fast + sell_fast);
   else
      g_micro.delta_fast = 0.0;

   if((buy_vol_slow + sell_vol_slow) > 0.0)
      g_micro.delta_slow = (buy_vol_slow - sell_vol_slow) / (buy_vol_slow + sell_vol_slow);
   else
      g_micro.delta_slow = 0.0;

   if((buy_vol_ultra + sell_vol_ultra) > 0.0)
      g_micro.delta_ultra_350ms = (buy_vol_ultra - sell_vol_ultra) / (buy_vol_ultra + sell_vol_ultra);
   else
      g_micro.delta_ultra_350ms = 0.0;

   g_micro.vel_ultra_350ms = ((curr_trade_p - trade_at_ultra) / pt) / 0.35;

   double t_disp_fast          = (curr_trade_p - trade_at_fast) / pt;
   g_micro.trade_vel_pts_sec   = t_disp_fast / fast_sec;
   double t_vel_recent         = ((curr_trade_p - trade_at_half) / pt) / half_sec;
   double t_vel_prev           = ((trade_at_half - trade_at_fast) / pt) / half_sec;
   g_micro.trade_accel_pts_sec2= (t_vel_recent - t_vel_prev) / half_sec;

   double vol_fast_rate        = tot_fast / fast_sec;
   double vol_slow_rate        = tot_slow / slow_sec;
   g_micro.vol_spike_ratio     = (vol_slow_rate > 0.01) ? (vol_fast_rate / vol_slow_rate) : 0.0;

   g_micro.range_fast_pts      = (fast_high - fast_low) / pt;
   g_micro.range_slow_pts      = (slow_high - slow_low) / pt;

   g_prev_micro_high           = prior_micro_hi;
   g_prev_micro_low            = prior_micro_lo;
   g_micro.micro_high          = all_micro_hi;
   g_micro.micro_low           = all_micro_lo;

   // 3. 5-Factor Absorption Detection (Effort vs Result + Region + Subsequent Rejection)
   g_micro.absorption = ABSORPTION_NONE;
   bool valid_agg_share = ((buy_fast + sell_fast) > unk_vol_fast);

   if(g_micro.has_real_trades && valid_agg_share &&
      tot_fast >= InpMinAbsorptionContracts &&
      g_micro.vol_spike_ratio >= InpAbsorptionVolMultiplier)
     {
      // Top Buy Absorption: Strong buying effort near structural high/resistance, small upward progress, followed by downward rejection
      bool near_top_zone = (MathAbs(fast_high - prior_micro_hi) / pt <= (double)InpAbsorptionZonePts ||
                            (g_micro.struct_high > 0.0 && MathAbs(fast_high - g_micro.struct_high) / pt <= (double)InpAbsorptionZonePts) ||
                            (g_micro.dom_active && g_micro.wall_ask_price > 0.0 && MathAbs(fast_high - g_micro.wall_ask_price) / pt <= (double)InpAbsorptionZonePts));
      bool top_rejected  = ((fast_high - curr_mid) / pt >= (double)InpAbsorptionRejectPts &&
                            (g_micro.vel_ultra_350ms <= -5.0 || g_micro.delta_ultra_350ms <= 0.0));

      if(g_micro.delta_fast >= InpMinDeltaImbalance &&
         g_micro.disp_fast_pts <= (double)InpAbsorptionMaxDispPts &&
         near_top_zone && top_rejected)
        {
         g_micro.absorption = ABSORPTION_BUY_AT_TOP;
        }

      // Bottom Sell Absorption: Strong selling effort near structural low/support, small downward progress, followed by upward rejection
      bool near_bot_zone = (MathAbs(fast_low - prior_micro_lo) / pt <= (double)InpAbsorptionZonePts ||
                            (g_micro.struct_low > 0.0 && MathAbs(fast_low - g_micro.struct_low) / pt <= (double)InpAbsorptionZonePts) ||
                            (g_micro.dom_active && g_micro.wall_bid_price > 0.0 && MathAbs(fast_low - g_micro.wall_bid_price) / pt <= (double)InpAbsorptionZonePts));
      bool bot_rejected  = ((curr_mid - fast_low) / pt >= (double)InpAbsorptionRejectPts &&
                            (g_micro.vel_ultra_350ms >= 5.0 || g_micro.delta_ultra_350ms >= 0.0));

      if(g_micro.delta_fast <= -InpMinDeltaImbalance &&
         g_micro.disp_fast_pts >= -(double)InpAbsorptionMaxDispPts &&
         near_bot_zone && bot_rejected)
        {
         g_micro.absorption = ABSORPTION_SELL_AT_BOT;
        }
     }
  }

//+------------------------------------------------------------------+
//| MODULE 2: REAL DOM ENGINE & STRUCTURE / LIQUIDITY ENGINE         |
//+------------------------------------------------------------------+
void ProcessDomBookSnapshot()
  {
   if(!g_micro.dom_subscribed)
     {
      g_micro.dom_active     = false;
      g_micro.obi_imbalance  = 0.0;
      g_micro.dom_levels_bid = 0;
      g_micro.dom_levels_ask = 0;
      return;
     }

   MqlBookInfo book[];
   if(!MarketBookGet(_Symbol, book))
     {
      g_micro.dom_active     = false;
      g_micro.obi_imbalance  = 0.0;
      g_micro.dom_levels_bid = 0;
      g_micro.dom_levels_ask = 0;
      return;
     }

   int total = ArraySize(book);
   if(total <= 0)
     {
      g_micro.dom_active     = false;
      g_micro.obi_imbalance  = 0.0;
      g_micro.dom_levels_bid = 0;
      g_micro.dom_levels_ask = 0;
      return;
     }

   // Identify best Bid (highest buy level) and best Ask (lowest sell level)
   double best_bid = 0.0;
   double best_ask = 0.0;
   for(int i = 0; i < total; i++)
     {
      double v = (book[i].volume_real > 0.0) ? book[i].volume_real : (double)book[i].volume;
      if(v <= 0.0)
         continue;
      if(book[i].type == BOOK_TYPE_BUY || book[i].type == BOOK_TYPE_BUY_MARKET)
        {
         if(best_bid == 0.0 || book[i].price > best_bid)
            best_bid = book[i].price;
        }
      else if(book[i].type == BOOK_TYPE_SELL || book[i].type == BOOK_TYPE_SELL_MARKET)
        {
         if(best_ask == 0.0 || book[i].price < best_ask)
            best_ask = book[i].price;
        }
     }

   double pt = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
   if(pt <= 0.0)
      pt = 1.0;
   double max_depth_dist = 50.0 * pt; // Top 10 ticks (50 pts on WIN) around inside market

   double bid_vol_sum = 0.0, ask_vol_sum = 0.0;
   double max_bid_vol = 0.0, max_ask_vol = 0.0;
   double wall_bid    = 0.0, wall_ask    = 0.0;
   int    bid_levels  = 0,   ask_levels  = 0;

   for(int i = 0; i < total; i++)
     {
      double v = (book[i].volume_real > 0.0) ? book[i].volume_real : (double)book[i].volume;
      if(v <= 0.0)
         continue;

      if((book[i].type == BOOK_TYPE_BUY || book[i].type == BOOK_TYPE_BUY_MARKET) && best_bid > 0.0)
        {
         if((best_bid - book[i].price) <= max_depth_dist && bid_levels < 5)
           {
            bid_vol_sum += v;
            bid_levels++;
           }
         if(v > max_bid_vol)
           {
            max_bid_vol = v;
            wall_bid    = book[i].price;
           }
        }
      else if((book[i].type == BOOK_TYPE_SELL || book[i].type == BOOK_TYPE_SELL_MARKET) && best_ask > 0.0)
        {
         if((book[i].price - best_ask) <= max_depth_dist && ask_levels < 5)
           {
            ask_vol_sum += v;
            ask_levels++;
           }
         if(v > max_ask_vol)
           {
            max_ask_vol = v;
            wall_ask    = book[i].price;
           }
        }
     }

   if(bid_levels > 0 && ask_levels > 0 && (bid_vol_sum + ask_vol_sum) > 0.0)
     {
      g_micro.dom_active     = true;
      g_micro.dom_levels_bid = bid_levels;
      g_micro.dom_levels_ask = ask_levels;
      g_micro.obi_imbalance  = (bid_vol_sum - ask_vol_sum) / (bid_vol_sum + ask_vol_sum);
      g_micro.wall_bid_price = wall_bid;
      g_micro.wall_ask_price = wall_ask;
      g_micro.dom_update_msc = GetMarketTimeMsc();
     }
   else
     {
      g_micro.dom_active     = false;
      g_micro.obi_imbalance  = 0.0;
      g_micro.dom_levels_bid = 0;
      g_micro.dom_levels_ask = 0;
     }
  }

void UpdateSecondaryM1ContextIfNeeded()
  {
   datetime cur_bar = iTime(_Symbol, PERIOD_M1, 0);
   if(cur_bar == g_last_m1_bar_time && g_micro.struct_high > 0.0)
      return;

   g_last_m1_bar_time = cur_bar;
   MqlRates rates[];
   ArraySetAsSeries(rates, true);
   int copied = CopyRates(_Symbol, PERIOD_M1, 0, 6, rates);
   if(copied >= 4)
     {
      double hi = rates[1].high;
      double lo = rates[1].low;
      for(int i = 2; i < copied; i++)
        {
         if(rates[i].high > hi)
            hi = rates[i].high;
         if(rates[i].low < lo)
            lo = rates[i].low;
        }
      g_micro.struct_high = hi;
      g_micro.struct_low  = lo;

      if(rates[1].close > rates[2].close)
         g_micro.m1_secondary_bias = 1;
      else if(rates[1].close < rates[2].close)
         g_micro.m1_secondary_bias = -1;
      else
         g_micro.m1_secondary_bias = 0;
     }
   else
     {
      g_micro.struct_high       = g_micro.micro_high;
      g_micro.struct_low        = g_micro.micro_low;
      g_micro.m1_secondary_bias = 0;
     }
  }

void UpdateStructureAndLiquidity()
  {
   UpdateSecondaryM1ContextIfNeeded();

   double pt = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
   if(pt <= 0.0)
      pt = 1.0;

   double bid  = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double ask  = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   double curr = (bid + ask) * 0.5;

   // Micro-Trend based on tick displacement and real trade delta (or quote OFI when feed lacks volume)
   double flow_metric = g_micro.has_real_trades ? g_micro.delta_slow : g_micro.quote_ofi;
   if(g_micro.disp_slow_pts >= 15.0 && flow_metric >= 0.15)
      g_micro.micro_trend = 1;
   else if(g_micro.disp_slow_pts <= -15.0 && flow_metric <= -0.15)
      g_micro.micro_trend = -1;
   else
      g_micro.micro_trend = 0;

   g_micro.is_compressed = (g_micro.range_slow_pts <= 35.0 && g_micro.range_slow_pts > 0.0);

   ulong now_msc     = GetMarketTimeMsc();
   g_micro.liq_event = LIQ_EVENT_NONE;

   double ref_hi     = g_prev_micro_high;
   double ref_lo     = g_prev_micro_low;
   double fast_flow  = g_micro.has_real_trades ? g_micro.delta_fast : g_micro.quote_ofi;
   double fast_vel   = g_micro.has_real_trades ? g_micro.trade_vel_pts_sec : g_micro.quote_vel_pts_sec;

   if(ref_hi > 0.0 && ref_lo > 0.0 && (ref_hi - ref_lo) / pt >= 15.0)
     {
      if(curr > ref_hi)
        {
         double overshoot = (curr - ref_hi) / pt;
         if(overshoot >= 5.0 && overshoot <= (double)InpSweepMaxOvershootPts)
           {
            g_sweep_high_msc = now_msc;
            g_sweep_high_ext = ref_hi;
           }
         if(overshoot >= 5.0 && fast_flow >= InpMinDeltaImbalance && fast_vel >= InpMinVelocityPtsSec)
            g_micro.liq_event = LIQ_BREAK_HIGH_CONF;
        }
      else if(curr < ref_lo)
        {
         double overshoot = (ref_lo - curr) / pt;
         if(overshoot >= 5.0 && overshoot <= (double)InpSweepMaxOvershootPts)
           {
            g_sweep_low_msc = now_msc;
            g_sweep_low_ext = ref_lo;
           }
         if(overshoot >= 5.0 && fast_flow <= -InpMinDeltaImbalance && fast_vel <= -InpMinVelocityPtsSec)
            g_micro.liq_event = LIQ_BREAK_LOW_CONF;
        }

      if(g_micro.liq_event == LIQ_EVENT_NONE)
        {
         if(g_sweep_high_msc > 0 && now_msc >= g_sweep_high_msc && (now_msc - g_sweep_high_msc) <= 3000ULL)
           {
            if(curr <= g_sweep_high_ext - 5.0 * pt && fast_flow < -0.15 && fast_vel < -5.0)
               g_micro.liq_event = LIQ_SWEEP_HIGH_REJECT;
           }
         if(g_sweep_low_msc > 0 && now_msc >= g_sweep_low_msc && (now_msc - g_sweep_low_msc) <= 3000ULL)
           {
            if(curr >= g_sweep_low_ext + 5.0 * pt && fast_flow > 0.15 && fast_vel > 5.0)
               g_micro.liq_event = LIQ_SWEEP_LOW_REJECT;
           }
        }
     }
  }

//+------------------------------------------------------------------+
//| MODULE 3: MARKET REGIME CLASSIFIER                               |
//+------------------------------------------------------------------+
void ClassifyMarketRegime()
  {
   double pt = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
   if(pt <= 0.0)
      pt = 1.0;

   double spread_pts = (SymbolInfoDouble(_Symbol, SYMBOL_ASK) - SymbolInfoDouble(_Symbol, SYMBOL_BID)) / pt;
   double eff_vel    = g_micro.has_real_trades ? g_micro.trade_vel_pts_sec : g_micro.quote_vel_pts_sec;
   double eff_accel  = g_micro.has_real_trades ? g_micro.trade_accel_pts_sec2 : g_micro.quote_accel_pts_sec2;
   double abs_vel    = MathAbs(eff_vel);
   double abs_disp   = MathAbs(g_micro.disp_slow_pts);

   if(spread_pts > (double)(InpMaxSpreadPoints * 2) ||
      (g_micro.range_fast_pts >= 100.0 && MathAbs(g_micro.disp_fast_pts) < 15.0))
     {
      g_micro.regime = REGIME_DISORDERLY;
      return;
     }

   if(g_micro.quote_freq_sec < 2.0 && g_micro.trade_freq_sec < InpMinTradeFreqPerSec * 0.3 && g_micro.range_slow_pts < 15.0)
     {
      g_micro.regime = REGIME_LOW_VOLATILITY;
      return;
     }

   if(abs_disp >= (double)InpMaxExtensionPoints || g_micro.absorption != ABSORPTION_NONE)
     {
      g_micro.regime = REGIME_EXHAUSTION;
      return;
     }

   if(abs_vel >= InpMinVelocityPtsSec * 1.30 && MathAbs(eff_accel) >= InpMinAccelPtsSec2)
     {
      g_micro.regime = REGIME_ACCELERATION;
      return;
     }

   if(g_micro.range_slow_pts >= 85.0 && g_micro.trade_freq_sec >= InpMinTradeFreqPerSec * 1.5)
     {
      g_micro.regime = REGIME_HIGH_VOLATILITY;
      return;
     }

   if(abs_disp >= 40.0 && MathAbs(g_micro.delta_slow) >= 0.28)
     {
      g_micro.regime = REGIME_STRONG_TREND;
      return;
     }

   if(g_micro.micro_trend != 0)
     {
      g_micro.regime = REGIME_MODERATE_TREND;
      return;
     }

   g_micro.regime = REGIME_RANGING;
  }

//+------------------------------------------------------------------+
//| MODULE 4: MULTI-STRATEGY DECISION ENGINE (7 HFT STRATEGIES)      |
//+------------------------------------------------------------------+
double GetAdaptiveWeight(ENUM_HFT_STRATEGY st)
  {
   if(!InpEnableAdaptiveWeights || st <= STRAT_NONE || st > STRAT_7_FLOW_IMBALANCE)
      return 1.0;
   if(g_strat_perf[(int)st].trades < InpMinTradesForAdaptation)
      return 1.0;
   return g_strat_perf[(int)st].adaptive_weight;
  }

void EvaluateCandidate(ENUM_HFT_STRATEGY strat,
                       int dir,
                       double raw_score,
                       string reason,
                       DecisionCandidate &best)
  {
   if(dir == 0 || raw_score <= 0.0)
      return;

   // Secondary M1 context acts ONLY as a small score modifier (+/- 2.5 pts), never as a hard blocker
   double context_adj = 0.0;
   if(dir == g_micro.m1_secondary_bias)
      context_adj += 2.5;
   if(g_micro.vwap_available)
     {
      double mid = (SymbolInfoDouble(_Symbol, SYMBOL_BID) + SymbolInfoDouble(_Symbol, SYMBOL_ASK)) * 0.5;
      if((dir > 0 && mid >= g_micro.session_vwap) || (dir < 0 && mid <= g_micro.session_vwap))
         context_adj += 1.5;
     }

   double weighted = MathMin(100.0, (raw_score + context_adj) * GetAdaptiveWeight(strat));
   if(weighted > best.score)
     {
      best.strategy  = strat;
      best.direction = dir;
      best.score     = weighted;
      best.reason    = reason;
     }
  }

void EvaluateAllStrategies(DecisionCandidate &best)
  {
   best.strategy  = STRAT_NONE;
   best.direction = 0;
   best.score     = 0.0;
   best.reason    = "NONE";

   if(g_micro.regime == REGIME_DISORDERLY || g_micro.regime == REGIME_LOW_VOLATILITY)
      return;

   // Require real trade flow for trade-delta strategies
   if(!g_micro.has_real_trades)
      return;

   bool not_overextended_buy  = (g_micro.disp_slow_pts < (double)InpMaxExtensionPoints);
   bool not_overextended_sell = (g_micro.disp_slow_pts > -(double)InpMaxExtensionPoints);

   double vel   = g_micro.trade_vel_pts_sec;
   double accel = g_micro.trade_accel_pts_sec2;
   double dfast = g_micro.delta_fast;
   double dslow = g_micro.delta_slow;
   double tfreq = g_micro.trade_freq_sec;

   // [S1] Tick Acceleration Scalping
   if(InpEnableS1_Acceleration)
     {
      if(vel >= InpMinVelocityPtsSec && accel >= InpMinAccelPtsSec2 &&
         dfast >= InpMinDeltaImbalance && tfreq >= InpMinTradeFreqPerSec && not_overextended_buy)
        {
         double sc = 70.0 + MathMin(25.0, (vel - InpMinVelocityPtsSec) * 0.45 + dfast * 15.0);
         EvaluateCandidate(STRAT_1_ACCELERATION, 1, sc, "S1_ACCEL_BUY_IMPULSE", best);
        }
      else if(vel <= -InpMinVelocityPtsSec && accel <= -InpMinAccelPtsSec2 &&
              dfast <= -InpMinDeltaImbalance && tfreq >= InpMinTradeFreqPerSec && not_overextended_sell)
        {
         double sc = 70.0 + MathMin(25.0, (MathAbs(vel) - InpMinVelocityPtsSec) * 0.45 + MathAbs(dfast) * 15.0);
         EvaluateCandidate(STRAT_1_ACCELERATION, -1, sc, "S1_ACCEL_SELL_IMPULSE", best);
        }
     }

   // [S2] Micro-Trend Continuation (No M1 candle close waiting!)
   if(InpEnableS2_MicroTrend)
     {
      if(g_micro.micro_trend == 1 && dfast >= 0.28 &&
         vel >= InpMinVelocityPtsSec * 0.65 && g_micro.directional_run >= 2 && not_overextended_buy)
        {
         double sc = 69.0 + MathMin(22.0, dslow * 22.0 + g_micro.directional_run * 2.5);
         EvaluateCandidate(STRAT_2_MICROTREND_CONT, 1, sc, "S2_MICROTREND_CONT_BUY", best);
        }
      else if(g_micro.micro_trend == -1 && dfast <= -0.28 &&
              vel <= -InpMinVelocityPtsSec * 0.65 && g_micro.directional_run <= -2 && not_overextended_sell)
        {
         double sc = 69.0 + MathMin(22.0, MathAbs(dslow) * 22.0 + MathAbs(g_micro.directional_run) * 2.5);
         EvaluateCandidate(STRAT_2_MICROTREND_CONT, -1, sc, "S2_MICROTREND_CONT_SELL", best);
        }
     }

   // [S3] True Breakout with Flow Expansion
   if(InpEnableS3_Breakout)
     {
      if(g_micro.liq_event == LIQ_BREAK_HIGH_CONF && g_micro.vol_spike_ratio >= 1.25 && not_overextended_buy)
        {
         double sc = 73.0 + MathMin(22.0, g_micro.vol_spike_ratio * 5.0 + dfast * 12.0);
         EvaluateCandidate(STRAT_3_TRUE_BREAKOUT, 1, sc, "S3_BREAKOUT_HIGH_FLOW", best);
        }
      else if(g_micro.liq_event == LIQ_BREAK_LOW_CONF && g_micro.vol_spike_ratio >= 1.25 && not_overextended_sell)
        {
         double sc = 73.0 + MathMin(22.0, g_micro.vol_spike_ratio * 5.0 + MathAbs(dfast) * 12.0);
         EvaluateCandidate(STRAT_3_TRUE_BREAKOUT, -1, sc, "S3_BREAKOUT_LOW_FLOW", best);
        }
     }

   // [S4] Liquidity Sweep Rejection
   if(InpEnableS4_LiquiditySweep)
     {
      if(g_micro.liq_event == LIQ_SWEEP_LOW_REJECT)
        {
         double sc = 74.0 + MathMin(20.0, dfast * 25.0);
         EvaluateCandidate(STRAT_4_LIQUIDITY_SWEEP, 1, sc, "S4_SWEEP_LOW_REJECT_BUY", best);
        }
      else if(g_micro.liq_event == LIQ_SWEEP_HIGH_REJECT)
        {
         double sc = 74.0 + MathMin(20.0, MathAbs(dfast) * 25.0);
         EvaluateCandidate(STRAT_4_LIQUIDITY_SWEEP, -1, sc, "S4_SWEEP_HIGH_REJECT_SELL", best);
        }
     }

   // [S5] Verified 5-Factor Absorption & Price Rejection
   if(InpEnableS5_Absorption)
     {
      if(g_micro.absorption == ABSORPTION_SELL_AT_BOT)
        {
         double sc = 75.0 + MathMin(20.0, (g_micro.vol_spike_ratio - InpAbsorptionVolMultiplier) * 8.0);
         EvaluateCandidate(STRAT_5_ABSORPTION_REJ, 1, sc, "S5_SELL_ABSORBED_BOT_BUY", best);
        }
      else if(g_micro.absorption == ABSORPTION_BUY_AT_TOP)
        {
         double sc = 75.0 + MathMin(20.0, (g_micro.vol_spike_ratio - InpAbsorptionVolMultiplier) * 8.0);
         EvaluateCandidate(STRAT_5_ABSORPTION_REJ, -1, sc, "S5_BUY_ABSORBED_TOP_SELL", best);
        }
     }

   // [S6] Exhaustion Short Reversal
   if(InpEnableS6_ShortReversal && g_micro.regime == REGIME_EXHAUSTION)
     {
      if(g_micro.disp_slow_pts <= -(double)InpMaxExtensionPoints * 0.85 &&
         dfast >= InpMinDeltaImbalance && g_micro.vel_ultra_350ms >= 10.0)
        {
         double sc = 71.0 + MathMin(20.0, dfast * 22.0);
         EvaluateCandidate(STRAT_6_SHORT_REVERSAL, 1, sc, "S6_EXHAUSTION_REV_BUY", best);
        }
      else if(g_micro.disp_slow_pts >= (double)InpMaxExtensionPoints * 0.85 &&
              dfast <= -InpMinDeltaImbalance && g_micro.vel_ultra_350ms <= -10.0)
        {
         double sc = 71.0 + MathMin(20.0, MathAbs(dfast) * 22.0);
         EvaluateCandidate(STRAT_6_SHORT_REVERSAL, -1, sc, "S6_EXHAUSTION_REV_SELL", best);
        }
     }

   // [S7] Extreme Order Flow & Real DOM / Quote OFI Imbalance
   if(InpEnableS7_FlowImbalance)
     {
      double extreme_delta = MathMin(0.85, InpMinDeltaImbalance + 0.18);
      if(g_micro.dom_active)
        {
         if(dfast >= extreme_delta && g_micro.obi_imbalance >= 0.28 &&
            tfreq >= InpMinTradeFreqPerSec * 1.15 && not_overextended_buy)
           {
            double sc = 73.0 + MathMin(24.0, (dfast + g_micro.obi_imbalance) * 15.0);
            EvaluateCandidate(STRAT_7_FLOW_IMBALANCE, 1, sc, "S7_FLOW_DOM_OBI_BUY", best);
           }
         else if(dfast <= -extreme_delta && g_micro.obi_imbalance <= -0.28 &&
                 tfreq >= InpMinTradeFreqPerSec * 1.15 && not_overextended_sell)
           {
            double sc = 73.0 + MathMin(24.0, (MathAbs(dfast) + MathAbs(g_micro.obi_imbalance)) * 15.0);
            EvaluateCandidate(STRAT_7_FLOW_IMBALANCE, -1, sc, "S7_FLOW_DOM_OBI_SELL", best);
           }
        }
      else if(!InpS7RequireRealDOM)
        {
         // Clearly identified fallback using Real Trade Delta + Quote OFI when broker DOM is offline
         if(dfast >= extreme_delta && g_micro.quote_ofi >= 0.35 &&
            tfreq >= InpMinTradeFreqPerSec * 1.25 && not_overextended_buy)
           {
            double sc = 71.0 + MathMin(20.0, (dfast + g_micro.quote_ofi) * 14.0);
            EvaluateCandidate(STRAT_7_FLOW_IMBALANCE, 1, sc, "S7_FLOW_QUOTE_OFI_BUY", best);
           }
         else if(dfast <= -extreme_delta && g_micro.quote_ofi <= -0.35 &&
                 tfreq >= InpMinTradeFreqPerSec * 1.25 && not_overextended_sell)
           {
            double sc = 71.0 + MathMin(20.0, (MathAbs(dfast) + MathAbs(g_micro.quote_ofi)) * 14.0);
            EvaluateCandidate(STRAT_7_FLOW_IMBALANCE, -1, sc, "S7_FLOW_QUOTE_OFI_SELL", best);
           }
        }
     }
  }

//+------------------------------------------------------------------+
//| MODULE 5: MULTI-POSITION SYNC, PROGRESSIVE LOCK & INVALIDATION   |
//+------------------------------------------------------------------+
int FindTrackedPositionIndex(ulong ticket, ulong pos_id)
  {
   int n = ArraySize(g_pos_track);
   for(int i = 0; i < n; i++)
     {
      if(g_pos_track[i].pos_ticket == ticket || (pos_id > 0 && g_pos_track[i].pos_id == pos_id))
         return i;
     }
   return -1;
  }

void SyncPositionState()
  {
   double eq = AccountInfoDouble(ACCOUNT_EQUITY);
   if(eq > g_state.daily_max_equity)
      g_state.daily_max_equity = eq;
   double dd = MathMax(0.0, g_state.daily_max_equity - eq);
   if(dd > g_state.daily_max_drawdown)
      g_state.daily_max_drawdown = dd;

   double pt         = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
   if(pt <= 0.0)
      pt = 1.0;
   double pt_money   = GetPointMoneyValue();
   double bid        = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double ask        = SymbolInfoDouble(_Symbol, SYMBOL_ASK);

   bool state_dirty  = false;
   bool active_flags[];
   int  tracked_cnt  = ArraySize(g_pos_track);
   ArrayResize(active_flags, tracked_cnt);
   ArrayInitialize(active_flags, false);

   int open_cnt      = 0;
   int total         = PositionsTotal();

   for(int i = 0; i < total; i++)
     {
      if(!g_pos_info.SelectByIndex(i))
         continue;
      if(g_pos_info.Symbol() != _Symbol)
         continue;
      if((ulong)g_pos_info.Magic() != InpMagicNumber)
         continue;

      open_cnt++;
      ulong ticket     = g_pos_info.Ticket();
      ulong pos_id     = (ulong)g_pos_info.Identifier();
      int   dir        = (g_pos_info.PositionType() == POSITION_TYPE_BUY) ? 1 : -1;
      double vol       = g_pos_info.Volume();
      double open_p    = g_pos_info.PriceOpen();
      double exit_p    = (dir > 0) ? bid : ask; // True executable market exit price
      double gross_pts = (dir > 0) ? ((exit_p - open_p) / pt) : ((open_p - exit_p) / pt);

      double est_cost_money = vol * InpRoundTripCostPerContract;
      double est_cost_pts   = (pt_money > 0.0) ? (InpRoundTripCostPerContract / pt_money) : 2.5;
      double net_pts        = gross_pts - est_cost_pts;
      double net_money      = g_pos_info.Profit() + g_pos_info.Swap() + g_pos_info.Commission() - est_cost_money;

      int idx = FindTrackedPositionIndex(ticket, pos_id);
      if(idx < 0)
        {
         PositionRuntimeState ps;
         ps.pos_ticket         = ticket;
         ps.pos_id             = pos_id;
         ps.trade_id           = g_state.trade_id;
         ps.direction          = dir;
         ps.volume             = vol;
         ps.initial_volume     = vol;
         ps.entry_price        = open_p;
         ps.current_exit_price = exit_p;
         ps.sl                 = g_pos_info.StopLoss();
         ps.tp                 = g_pos_info.TakeProfit();
         ps.gross_pts          = gross_pts;
         ps.net_pts            = net_pts;
         ps.net_money          = net_money;
         ps.peak_profit_pts    = MathMax(0.0, gross_pts);
         ps.locked_floor_pts   = 0.0;
         ps.early_lock_active  = false;
         ps.profit_lock_active = false;
         ps.partial_done       = false;
         ps.open_time_msc      = GetMarketTimeMsc();
         ps.last_close_req_msc = 0;
         ps.strategy           = g_state.last_signal_strategy;
         ps.entry_reason       = g_state.last_entry_reason;

         if(dir > 0)
            ps.entry_struct_ref = (g_prev_micro_low > 0.0 ? g_prev_micro_low : open_p) - (double)InpStructureBreakBufferPts * pt;
         else
            ps.entry_struct_ref = (g_prev_micro_high > 0.0 ? g_prev_micro_high : open_p) + (double)InpStructureBreakBufferPts * pt;

         int new_sz = ArraySize(g_pos_track);
         ArrayResize(g_pos_track, new_sz + 1);
         g_pos_track[new_sz] = ps;
         ArrayResize(active_flags, new_sz + 1);
         active_flags[new_sz] = true;
         idx = new_sz;
         state_dirty = true;
        }
      else
        {
         active_flags[idx]                   = true;
         g_pos_track[idx].pos_ticket         = ticket;
         g_pos_track[idx].pos_id             = pos_id;
         g_pos_track[idx].direction          = dir;
         g_pos_track[idx].volume             = vol;
         g_pos_track[idx].entry_price        = open_p;
         g_pos_track[idx].current_exit_price = exit_p;
         g_pos_track[idx].sl                 = g_pos_info.StopLoss();
         g_pos_track[idx].tp                 = g_pos_info.TakeProfit();
         g_pos_track[idx].gross_pts          = gross_pts;
         g_pos_track[idx].net_pts            = net_pts;
         g_pos_track[idx].net_money          = net_money;

         if(gross_pts > g_pos_track[idx].peak_profit_pts)
           {
            g_pos_track[idx].peak_profit_pts = gross_pts;
            state_dirty = true;
           }
        }

      // Progressive Profit Protection Update (Stage 1 & Stage 2)
      double peak = g_pos_track[idx].peak_profit_pts;

      // Stage 1: Early Cost Lock (Eliminates the 0-to-45 pt unprotected gap)
      if(InpEarlyLockTriggerPts > 0 && peak >= (double)InpEarlyLockTriggerPts)
        {
         g_pos_track[idx].early_lock_active  = true;
         g_pos_track[idx].profit_lock_active = true;
         double min_floor = (double)InpCostBufferPoints;
         if(min_floor > g_pos_track[idx].locked_floor_pts)
           {
            g_pos_track[idx].locked_floor_pts = min_floor;
            state_dirty = true;
           }
        }

      // Stage 2: Progressive & Adaptive Trailing Lock
      if(InpProfitLockTriggerPts > 0 && peak >= (double)InpProfitLockTriggerPts)
        {
         g_pos_track[idx].profit_lock_active = true;

         // Adaptive pullback: tightens when velocity stalls or opposing aggression rises
         double base_pullback = (double)InpProfitLockMaxPullbackPts;
         double fav_vel = (dir > 0) ? g_micro.trade_vel_pts_sec : -g_micro.trade_vel_pts_sec;
         double fav_del = (dir > 0) ? g_micro.delta_fast : -g_micro.delta_fast;

         double adapt_factor = 1.0;
         if(fav_vel < 0.0 || fav_del < 0.0)
            adapt_factor = 0.65; // Tighten pullback allowance when momentum stalls
         else if(g_micro.range_fast_pts > 45.0 && fav_del > 0.35)
            adapt_factor = 1.15; // Give slight breathing room during strong favorable expansion

         double allowed_pb = MathMin(base_pullback * 1.25, MathMax(5.0, base_pullback * adapt_factor));
         double cand_floor = MathMax((double)InpCostBufferPoints, peak - allowed_pb);

         if(cand_floor > g_pos_track[idx].locked_floor_pts)
           {
            g_pos_track[idx].locked_floor_pts = cand_floor;
            state_dirty = true;
           }
        }
     }

   // Compact g_pos_track to remove closed positions
   PositionRuntimeState surviving[];
   int cur_sz = ArraySize(g_pos_track);
   for(int i = 0; i < cur_sz; i++)
     {
      if(active_flags[i])
        {
         int k = ArraySize(surviving);
         ArrayResize(surviving, k + 1);
         surviving[k] = g_pos_track[i];
        }
      else
        {
         state_dirty = true;
        }
     }
   ArrayResize(g_pos_track, ArraySize(surviving));
   for(int i = 0; i < ArraySize(surviving); i++)
      g_pos_track[i] = surviving[i];

   if(state_dirty)
      SaveRuntimeState();

   // Populate primary summary for UI & CSV
   g_state.open_positions_count = ArraySize(g_pos_track);
   if(g_state.open_positions_count > 0)
     {
      g_state.has_position        = true;
      g_state.primary_ticket      = g_pos_track[0].pos_ticket;
      g_state.pos_direction       = g_pos_track[0].direction;
      g_state.pos_volume          = g_pos_track[0].volume;
      g_state.pos_entry_price     = g_pos_track[0].entry_price;
      g_state.pos_current_price   = g_pos_track[0].current_exit_price;
      g_state.pos_sl              = g_pos_track[0].sl;
      g_state.pos_tp              = g_pos_track[0].tp;
      g_state.pos_float_pts       = g_pos_track[0].gross_pts;
      g_state.pos_net_pts         = g_pos_track[0].net_pts;
      g_state.pos_float_money     = g_pos_track[0].net_money;
      g_state.peak_profit_pts     = g_pos_track[0].peak_profit_pts;
      g_state.locked_floor_pts    = g_pos_track[0].locked_floor_pts;
      g_state.profit_lock_active  = g_pos_track[0].profit_lock_active;
      g_state.partial_done        = g_pos_track[0].partial_done;
      g_state.active_pos_strategy = g_pos_track[0].strategy;
     }
   else
     {
      g_state.has_position        = false;
      g_state.primary_ticket      = 0;
      g_state.pos_direction       = 0;
      g_state.pos_volume          = 0.0;
      g_state.pos_entry_price     = 0.0;
      g_state.pos_current_price   = 0.0;
      g_state.pos_sl              = 0.0;
      g_state.pos_tp              = 0.0;
      g_state.pos_float_pts       = 0.0;
      g_state.pos_net_pts         = 0.0;
      g_state.pos_float_money     = 0.0;
      g_state.peak_profit_pts     = 0.0;
      g_state.locked_floor_pts    = 0.0;
      g_state.profit_lock_active  = false;
      g_state.partial_done        = false;
      // v3.01: NAO zerar g_async_pending_msc aqui. Na conta real a ordem e confirmada antes do negocio
      // aparecer; zerar a trava sem posicao fazia o EA reenviar a entrada no tick seguinte (2 a 4 contratos).
      // A trava e liberada em OnTradeTransaction (DEAL_ADD) ou apos 1,5 s em CheckEntryGates.
     }
  }

bool ClosePositionByIndex(int idx, string exit_reason)
  {
   if(idx < 0 || idx >= ArraySize(g_pos_track))
      return false;

   ulong ticket = g_pos_track[idx].pos_ticket;
   if(!PositionSelectByTicket(ticket))
      return false;

   ulong now_msc = GetMarketTimeMsc();
   // Prevent duplicate close requests on the same position within 500ms
   if(g_pos_track[idx].last_close_req_msc > 0 && now_msc >= g_pos_track[idx].last_close_req_msc &&
      (now_msc - g_pos_track[idx].last_close_req_msc) < 500ULL)
      return false;

   g_pos_track[idx].last_close_req_msc = now_msc;
   g_state.ea_state                    = STATE_EXIT_PENDING;
   g_state.last_exit_reason            = exit_reason;

   g_trade.SetAsyncMode(InpUseAsyncOrders);
   g_trade.SetDeviationInPoints((ulong)MathMax(1, InpMaxSlippagePoints));

   LogTelemetryEvent("EXIT_REQUEST", exit_reason, 0, 0, g_pos_track[idx].current_exit_price);

   bool ok = g_trade.PositionClose(ticket, (ulong)MathMax(1, InpMaxSlippagePoints));
   g_state.last_retcode = g_trade.ResultRetcode();
   g_state.last_error   = GetLastError();

   if(ok && (g_state.last_retcode == TRADE_RETCODE_DONE ||
             g_state.last_retcode == TRADE_RETCODE_DONE_PARTIAL ||
             (InpUseAsyncOrders && g_state.last_retcode == TRADE_RETCODE_PLACED)))
     {
      g_last_exit_msc = now_msc;
      if(InpUseAsyncOrders && g_state.last_retcode == TRADE_RETCODE_PLACED)
         g_async_pending_msc = now_msc;
      else
         LogTelemetryEvent("EXIT_FILLED", exit_reason, g_trade.ResultOrder(), g_trade.ResultDeal(), g_trade.ResultPrice());
      return true;
     }

   g_state.orders_rejected++;
   g_reject_lock_msc = now_msc + 1000ULL;
   LogTelemetryEvent("EXIT_REJECTED", exit_reason + " | Ret:" + IntegerToString((long)g_state.last_retcode));
   return false;
  }

bool ExecutePartialCloseByIndex(int idx)
  {
   if(idx < 0 || idx >= ArraySize(g_pos_track))
      return false;

   ulong ticket = g_pos_track[idx].pos_ticket;
   if(!PositionSelectByTicket(ticket))
      return false;

   ulong now_msc = GetMarketTimeMsc();
   if(g_pos_track[idx].last_close_req_msc > 0 && (now_msc - g_pos_track[idx].last_close_req_msc) < 500ULL)
      return false;

   double min_vol = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
   double cur_vol = g_pos_track[idx].volume;
   double part_v  = NormalizeVolumeStep(cur_vol * (InpPartialClosePercent / 100.0));

   // If volume cannot be split (e.g. 1 contract when min_vol is 1), mark partial as not applicable
   if(part_v < min_vol || (cur_vol - part_v) < min_vol)
     {
      g_pos_track[idx].partial_done = true;
      SaveRuntimeState();
      return false;
     }

   g_pos_track[idx].last_close_req_msc = now_msc;
   g_trade.SetAsyncMode(false); // Partial reduction always synchronous to verify exact remaining volume
   g_trade.SetDeviationInPoints((ulong)MathMax(1, InpMaxSlippagePoints));

   ENUM_ACCOUNT_MARGIN_MODE margin_mode = (ENUM_ACCOUNT_MARGIN_MODE)AccountInfoInteger(ACCOUNT_MARGIN_MODE);
   bool sent = false;

   if(margin_mode == ACCOUNT_MARGIN_MODE_RETAIL_HEDGING)
     {
      sent = g_trade.PositionClosePartial(ticket, part_v, (ulong)MathMax(1, InpMaxSlippagePoints));
     }
   else
     {
      // Netting / Exchange account: reduce position by sending opposing market order for part_v
      double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
      double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
      if(g_pos_track[idx].direction > 0)
         sent = g_trade.Sell(part_v, _Symbol, bid, 0.0, 0.0, InpTradeComment + "_PARTIAL");
      else
         sent = g_trade.Buy(part_v, _Symbol, ask, 0.0, 0.0, InpTradeComment + "_PARTIAL");
     }

   g_state.last_retcode = g_trade.ResultRetcode();
   g_state.last_error   = GetLastError();

   if(sent && (g_state.last_retcode == TRADE_RETCODE_DONE || g_state.last_retcode == TRADE_RETCODE_DONE_PARTIAL))
     {
      if(PositionSelectByTicket(ticket))
        {
         double new_vol = PositionGetDouble(POSITION_VOLUME);
         if(new_vol < cur_vol - 1e-5)
           {
            g_pos_track[idx].volume       = new_vol;
            g_pos_track[idx].partial_done = true;
            SaveRuntimeState();
            LogTelemetryEvent("POSITION_MODIFIED", "PARTIAL_TP_CONFIRMED", g_trade.ResultOrder(), g_trade.ResultDeal(), g_trade.ResultPrice());
            return true;
           }
        }
     }

   return false;
  }

void ManageSinglePosition(int idx)
  {
   PositionRuntimeState ps = g_pos_track[idx];

   MqlDateTime dt;
   TimeToStruct(TimeCurrent(), dt);
   int cur_min   = dt.hour * 60 + dt.min;
   int close_min = ParseTimeMinutes(InpForceCloseTime);

   // 1. Compulsory Session End Close
   if(close_min > 0 && cur_min >= close_min)
     {
      ClosePositionByIndex(idx, "FORCE_CLOSE_SESSION_TIME");
      return;
     }

   // 2. Short Take Profit (Gross Points or Net Money after costs)
   if(InpTakeProfitPoints > 0 && ps.gross_pts >= (double)InpTakeProfitPoints)
     {
      ClosePositionByIndex(idx, "SHORT_TP_POINTS_HIT");
      return;
     }
   if(InpTakeProfitMoney > 0.0 && ps.net_money >= InpTakeProfitMoney)
     {
      ClosePositionByIndex(idx, "SHORT_TP_NET_MONEY_HIT");
      return;
     }

   // 3. Partial Realization
   if(InpEnablePartialTP && !ps.partial_done && InpPartialTriggerPts > 0 && ps.gross_pts >= (double)InpPartialTriggerPts)
     {
      if(ExecutePartialCloseByIndex(idx))
         return;
     }

   // 4. Progressive Profit Lock Floor (Stage 1 Early Cost Lock & Stage 2 Adaptive Trailing)
   if(ps.profit_lock_active && ps.gross_pts <= ps.locked_floor_pts)
     {
      ClosePositionByIndex(idx, ps.peak_profit_pts >= (double)InpProfitLockTriggerPts ? "PROFIT_LOCK_TRAILING_FLOOR" : "PROFIT_LOCK_EARLY_COST_GUARD");
      return;
     }

   // 5. Vanishing Operational Advantage Exit while in Net Profit
   if(InpExitOnFlowReversal && ps.net_pts >= (double)InpCostBufferPoints && g_micro.has_real_trades)
     {
      if(ps.direction > 0 &&
         ((g_micro.delta_fast <= -InpMinDeltaImbalance && g_micro.trade_vel_pts_sec <= -10.0) ||
          g_micro.absorption == ABSORPTION_BUY_AT_TOP))
        {
         ClosePositionByIndex(idx, "PROFIT_GUARD_REAL_FLOW_REV_BEAR");
         return;
        }
      if(ps.direction < 0 &&
         ((g_micro.delta_fast >= InpMinDeltaImbalance && g_micro.trade_vel_pts_sec >= 10.0) ||
          g_micro.absorption == ABSORPTION_SELL_AT_BOT))
        {
         ClosePositionByIndex(idx, "PROFIT_GUARD_REAL_FLOW_REV_BULL");
         return;
        }
     }

   // 6. Early Exit on Loss of Tick Acceleration after impulse
   if(InpExitOnAccelLoss && ps.peak_profit_pts >= (double)InpEarlyLockTriggerPts && ps.net_pts >= 5.0)
     {
      if(ps.direction > 0 && g_micro.trade_vel_pts_sec < -12.0 && g_micro.trade_accel_pts_sec2 < -InpMinAccelPtsSec2)
        {
         ClosePositionByIndex(idx, "PROFIT_GUARD_ACCEL_LOSS_LONG");
         return;
        }
      if(ps.direction < 0 && g_micro.trade_vel_pts_sec > 12.0 && g_micro.trade_accel_pts_sec2 > InpMinAccelPtsSec2)
        {
         ClosePositionByIndex(idx, "PROFIT_GUARD_ACCEL_LOSS_SHORT");
         return;
        }
     }

   // 7. Virtual Loss Caps (if configured > 0)
   if(InpMaxLossPoints > 0 && ps.gross_pts <= -(double)InpMaxLossPoints)
     {
      ClosePositionByIndex(idx, "MAX_LOSS_POINTS_GUARD");
      return;
     }
   if(InpMaxLossMoney > 0.0 && ps.net_money <= -InpMaxLossMoney)
     {
      ClosePositionByIndex(idx, "MAX_LOSS_NET_MONEY_GUARD");
      return;
     }

   // 8. Multi-Factor Operational Thesis Invalidation
   ulong now_msc  = GetMarketTimeMsc();
   ulong held_msc = (now_msc > ps.open_time_msc) ? (now_msc - ps.open_time_msc) : 0ULL;

   // REC: com recovery ligado, a 1a perna nao sai por prejuizo; a perda e tratada pela cesta
   bool rec_holds_loss = (g_rec_allowed && InpRecDisableLossExits);

   if(!rec_holds_loss && InpEnableThesisInvalidation && held_msc >= (ulong)MathMax(0, InpThesisInvalidGraceMs))
     {
      double opp_delta = (ps.direction > 0) ? -g_micro.delta_fast : g_micro.delta_fast;
      double opp_vel   = (ps.direction > 0) ? -g_micro.trade_vel_pts_sec : g_micro.trade_vel_pts_sec;
      double opp_accel = (ps.direction > 0) ? -g_micro.trade_accel_pts_sec2 : g_micro.trade_accel_pts_sec2;

      // 8A. Real Aggression Reversal + Contrary Velocity
      if(ps.gross_pts <= -(double)InpInvalidationMinAdvPts &&
         g_micro.has_real_trades && opp_delta >= InpMinDeltaImbalance && opp_vel >= InpMinVelocityPtsSec * 0.8)
        {
         ClosePositionByIndex(idx, "THESIS_INVALID_FLOW_REVERSAL");
         return;
        }

      // 8B. Strong Contrary Acceleration Surge
      if(ps.gross_pts <= -(double)InpInvalidationMinAdvPts &&
         opp_vel >= InpMinVelocityPtsSec * 1.2 && opp_accel >= InpMinAccelPtsSec2 * 1.2)
        {
         ClosePositionByIndex(idx, "THESIS_INVALID_CONTRARY_ACCEL");
         return;
        }

      // 8C. Loss of Micro-Structure Reference that justified entry
      if(ps.entry_struct_ref > 0.0)
        {
         if(ps.direction > 0 && ps.current_exit_price < ps.entry_struct_ref && opp_delta > 0.15)
           {
            ClosePositionByIndex(idx, "THESIS_INVALID_STRUCT_BROKEN_LONG");
            return;
           }
         if(ps.direction < 0 && ps.current_exit_price > ps.entry_struct_ref && opp_delta > 0.15)
           {
            ClosePositionByIndex(idx, "THESIS_INVALID_STRUCT_BROKEN_SHORT");
            return;
           }
        }

      // 8D. Adverse Regime Shift
      if(ps.gross_pts < -15.0 &&
         (g_micro.regime == REGIME_DISORDERLY ||
          (ps.direction > 0 && g_micro.regime == REGIME_STRONG_TREND && g_micro.micro_trend < 0) ||
          (ps.direction < 0 && g_micro.regime == REGIME_STRONG_TREND && g_micro.micro_trend > 0)))
        {
         ClosePositionByIndex(idx, "THESIS_INVALID_REGIME_SHIFT");
         return;
        }

      // 8E. Operational Advantage Disappearance / Stagnation
      if(InpStagnationSeconds > 0 && held_msc >= (ulong)InpStagnationSeconds * 1000ULL)
        {
         if(ps.peak_profit_pts < (double)InpEarlyLockTriggerPts && ps.gross_pts < 0.0 && opp_delta >= 0.20)
           {
            ClosePositionByIndex(idx, "THESIS_INVALID_STAGNATION");
            return;
           }
        }
     }

   // 9. Absolute Max Hold Time
   //    REC: no negativo com recovery ligado, o tempo maximo nao fecha (a cesta trata)
   if(InpMaxHoldTimeSeconds > 0 && held_msc >= (ulong)InpMaxHoldTimeSeconds * 1000ULL &&
      !(rec_holds_loss && ps.gross_pts < 0.0))
     {
      ClosePositionByIndex(idx, "MAX_HOLD_TIME_EXPIRED");
      return;
     }
  }

//+------------------------------------------------------------------+
//| RECOVERY POR CESTA (MESMA DIRECAO, VOLUME x MULTIPLICADOR)       |
//+------------------------------------------------------------------+
// recalcula a cesta a partir das posicoes abertas deste magic/simbolo
void RecScanBasket()
  {
   g_rec_legs        = 0;
   g_rec_dir         = 0;
   g_rec_volume      = 0.0;
   g_rec_avg_price   = 0.0;
   g_rec_last_price  = 0.0;
   g_rec_gross_pts   = 0.0;
   g_rec_float_money = 0.0;

   double pv_sum = 0.0;
   long   last_t = -1;
   bool   mixed  = false;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong tk = PositionGetTicket(i);
      if(tk == 0 || !PositionSelectByTicket(tk))
         continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol)
         continue;
      if((ulong)PositionGetInteger(POSITION_MAGIC) != InpMagicNumber)
         continue;
      int    d  = (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY) ? 1 : -1;
      double v  = PositionGetDouble(POSITION_VOLUME);
      double op = PositionGetDouble(POSITION_PRICE_OPEN);
      long   t  = PositionGetInteger(POSITION_TIME_MSC);
      if(g_rec_dir == 0)
         g_rec_dir = d;
      else if(g_rec_dir != d)
         mixed = true;
      g_rec_legs++;
      g_rec_volume      += v;
      pv_sum            += v * op;
      g_rec_float_money += PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP);
      if(t > last_t)
        {
         last_t = t;
         g_rec_last_price = op;
        }
     }
   if(mixed)
      g_rec_dir = 0; // nao deveria ocorrer (1 cesta, mesma direcao); sem direcao = sem novas pernas
   if(g_rec_volume > 0.0)
     {
      g_rec_avg_price = pv_sum / g_rec_volume;
      double pt  = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
      if(pt <= 0.0)
         pt = 1.0;
      double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
      double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
      if(g_rec_dir > 0)
         g_rec_gross_pts = (bid - g_rec_avg_price) / pt;
      else if(g_rec_dir < 0)
         g_rec_gross_pts = (g_rec_avg_price - ask) / pt;
     }
   if(g_rec_legs < 2)
     {
      g_rec_peak_pts = 0.0;
      g_rec_armed    = false;
     }
  }

// volume da perna de recovery de nivel k (1 = primeira perna extra)
double RecLegVolume(int k)
  {
   return NormalizeVolumeStep(InpContracts * MathPow(InpRecMultiplier, k));
  }

void RecCloseBasket(string reason)
  {
   LogTelemetryEvent("REC_BASKET_CLOSE", StringFormat("%s | pernas %d | %.2f ctr | medio %.0f | %+.0f pts | R$ %.2f",
                     reason, g_rec_legs, g_rec_volume, g_rec_avg_price, g_rec_gross_pts, g_rec_float_money));
   Print(QFX_NAME, StringFormat(" | EVENT=REC_BASKET_CLOSE | %s | pernas %d | %.2f ctr | %+.0f pts | R$ %.2f",
                                reason, g_rec_legs, g_rec_volume, g_rec_gross_pts, g_rec_float_money));
   g_rec_closing = true;
   for(int i = ArraySize(g_pos_track) - 1; i >= 0; i--)
      ClosePositionByIndex(i, reason);
  }

// abre a proxima perna se o preco andou o passo contra a ultima perna
void RecTryAddLeg()
  {
   if(!g_rec_allowed || g_rec_legs < 1 || g_rec_dir == 0)
      return;
   int level = g_rec_legs; // pernas abertas = 1a entrada + niveis ja usados -> proximo nivel = legs
   if(level > InpRecMaxLevels)
      return;

   double pt  = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
   if(pt <= 0.0)
      pt = 1.0;
   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   double adverse = (g_rec_dir > 0) ? (g_rec_last_price - ask) / pt : (bid - g_rec_last_price) / pt;
   if(adverse < (double)InpRecStepPts)
      return;

   // horario limite para novas pernas
   MqlDateTime dt;
   TimeToStruct(TimeCurrent(), dt);
   int cur_min = dt.hour * 60 + dt.min;
   int lim_min = ParseTimeMinutes(InpRecNoNewLegAfter);
   if(lim_min > 0 && cur_min >= lim_min)
      return;

   double leg_vol = RecLegVolume(level);
   if(g_rec_volume + leg_vol > InpRecMaxBasketContracts + 1e-9)
      return;

   if(!TerminalInfoInteger(TERMINAL_TRADE_ALLOWED) || !MQLInfoInteger(MQL_TRADE_ALLOWED))
      return;

   // trava de ordem em andamento (mesma regra da v3.01: nada de pernas duplicadas na conta real)
   ulong now_msc = GetMarketTimeMsc();
   if(g_async_pending_msc > 0 && now_msc >= g_async_pending_msc && (now_msc - g_async_pending_msc) < 1500ULL)
      return;
   if(g_rec_leg_lock_msc > 0 && now_msc < g_rec_leg_lock_msc)
      return;
   if(g_rec_closing)
      return;
   // alguma perna com fechamento pedido ha pouco (stop/saida em andamento): nao abrir perna nova
   for(int pi = 0; pi < ArraySize(g_pos_track); pi++)
     {
      ulong rq = g_pos_track[pi].last_close_req_msc;
      if(rq > 0 && now_msc >= rq && (now_msc - rq) < 3000ULL)
         return;
     }
   for(int oi = OrdersTotal() - 1; oi >= 0; oi--)
     {
      ulong ot = OrderGetTicket(oi);
      if(ot == 0) continue;
      if(OrderGetString(ORDER_SYMBOL) != _Symbol) continue;
      if((ulong)OrderGetInteger(ORDER_MAGIC) != InpMagicNumber) continue;
      return;
     }

   int spread_pts = (int)MathRound((ask - bid) / pt);
   if(spread_pts > InpMaxSpreadPoints)
      return;

   if(InpRecRequireFlow)
     {
      double fav_delta = (g_rec_dir > 0) ? g_micro.delta_fast : -g_micro.delta_fast;
      if(!g_micro.has_real_trades || fav_delta < InpMinDeltaImbalance)
         return;
     }

   g_trade.SetExpertMagicNumber(InpMagicNumber);
   g_trade.SetTypeFilling(GetSupportedFillingMode());
   g_trade.SetDeviationInPoints((ulong)MathMax(1, InpMaxSlippagePoints));
   g_trade.SetAsyncMode(InpUseAsyncOrders);

   string why = StringFormat("REC_NIVEL_%d | %.2f ctr | contra %.0f pts da ultima perna (%.0f) | cesta %.2f ctr medio %.0f",
                             level, leg_vol, adverse, g_rec_last_price, g_rec_volume, g_rec_avg_price);
   LogTelemetryEvent("REC_LEG_REQUEST", why, 0, 0, (g_rec_dir > 0) ? ask : bid);
   g_state.orders_sent++;

   string comment = InpTradeComment + "_REC" + IntegerToString(level);
   bool sent = (g_rec_dir > 0) ? g_trade.Buy(leg_vol, _Symbol, ask, 0.0, 0.0, comment)
                               : g_trade.Sell(leg_vol, _Symbol, bid, 0.0, 0.0, comment);
   g_state.last_retcode = g_trade.ResultRetcode();
   g_state.last_error   = GetLastError();

   if(sent && (g_state.last_retcode == TRADE_RETCODE_DONE ||
               g_state.last_retcode == TRADE_RETCODE_DONE_PARTIAL ||
               (InpUseAsyncOrders && g_state.last_retcode == TRADE_RETCODE_PLACED)))
     {
      g_async_pending_msc = now_msc;
      g_last_entry_msc    = now_msc;
      Print(QFX_NAME, " | EVENT=REC_LEG_SENT | ", why);
      LogTelemetryEvent("REC_LEG_FILLED", why, g_trade.ResultOrder(), g_trade.ResultDeal(), g_trade.ResultPrice());
      return;
     }

   g_state.orders_rejected++;
   g_rec_leg_lock_msc = now_msc + 5000ULL;
   Print(QFX_NAME, " | EVENT=REC_LEG_REJECTED | ", why, " | Ret:", (long)g_state.last_retcode);
   LogTelemetryEvent("REC_LEG_REJECTED", why + " | Ret:" + IntegerToString((long)g_state.last_retcode));
  }

// cesta com 2+ pernas: alvo sobre o preco medio com recuo colado, stops opcionais, fechamento compulsorio
bool RecManageBasket()
  {
   g_rec_closing = false;
   if(g_rec_legs < 2)
      return false;

   g_state.ea_state     = STATE_MANAGING_POSITION;
   g_state.state_reason = StringFormat("REC_CESTA_%d_PERNAS", g_rec_legs);

   MqlDateTime dt;
   TimeToStruct(TimeCurrent(), dt);
   int cur_min   = dt.hour * 60 + dt.min;
   int close_min = ParseTimeMinutes(InpForceCloseTime);
   if(close_min > 0 && cur_min >= close_min)
     {
      RecCloseBasket("REC_FORCE_CLOSE_SESSION_TIME");
      return true;
     }

   if(InpRecUseBasketStopPts && InpRecBasketStopPts > 0 && g_rec_gross_pts <= -(double)InpRecBasketStopPts)
     {
      RecCloseBasket("REC_BASKET_STOP_POINTS");
      return true;
     }
   if(InpRecUseBasketStopMoney && InpRecBasketStopMoney > 0.0 && g_rec_float_money <= -InpRecBasketStopMoney)
     {
      RecCloseBasket("REC_BASKET_STOP_MONEY");
      return true;
     }

   if(g_rec_gross_pts >= (double)InpRecTargetPts)
     {
      if(!g_rec_armed)
        {
         g_rec_armed = true;
         LogTelemetryEvent("REC_TARGET_ARMED", StringFormat("cesta %+.0f pts sobre o medio %.0f", g_rec_gross_pts, g_rec_avg_price));
        }
      if(InpRecPullbackPts <= 0)
        {
         RecCloseBasket("REC_BASKET_TARGET");
         return true;
        }
     }
   if(g_rec_armed)
     {
      if(g_rec_gross_pts > g_rec_peak_pts)
         g_rec_peak_pts = g_rec_gross_pts;
      if(g_rec_gross_pts <= g_rec_peak_pts - (double)InpRecPullbackPts)
        {
         RecCloseBasket("REC_BASKET_TARGET_PULLBACK");
         return true;
        }
     }
   return true;
  }

// estado para o painel LZ (rotulo|detalhe); vazio = painel padrao
string QfxRecPanelState()
  {
   if(!g_rec_allowed)
      return "";
   if(g_rec_legs >= 2)
      return StringFormat("RECOVERY %d/%d|Cesta %.0f ctr | medio %.0f | %+.0f pts (alvo %d) | R$ %.2f%s",
                          g_rec_legs - 1, InpRecMaxLevels, g_rec_volume, g_rec_avg_price, g_rec_gross_pts,
                          InpRecTargetPts, g_rec_float_money, g_rec_armed ? " | alvo armado" : "");
   return "";
  }

void ManageAllOpenPositions()
  {
   int n = ArraySize(g_pos_track);
   if(n <= 0)
      return;

   g_state.ea_state = STATE_MANAGING_POSITION;

   // REC: 2+ pernas = a cesta inteira e gerida junta (saidas individuais nao se aplicam)
   if(g_rec_allowed && RecManageBasket())
     {
      if(!g_rec_closing)
         RecTryAddLeg();
      return;
     }

   for(int i = n - 1; i >= 0; i--)
      ManageSinglePosition(i);

   // 1 perna ainda aberta e no negativo: confere se cabe a 1a perna de recovery
   if(g_rec_allowed && ArraySize(g_pos_track) > 0)
     {
      RecScanBasket();
      RecTryAddLeg();
     }
  }

//+------------------------------------------------------------------+
//| MODULE 6: DAILY HISTORY RECONSTRUCTION (DEAL_POSITION_ID)        |
//+------------------------------------------------------------------+
void ReconstructDailyStatsFromHistory()
  {
   MqlDateTime dt;
   TimeToStruct(TimeCurrent(), dt);
   dt.hour = 0;
   dt.min  = 0;
   dt.sec  = 0;
   datetime day_start = StructToTime(dt);

   if(!HistorySelect(day_start, TimeCurrent() + 60))
      return;

   ulong  pos_ids[];
   double pos_net_pnl[];
   double pos_comm[];
   double pos_vol_in[];
   double pos_vol_out[];
   int    pos_count = 0;

   int total_deals = HistoryDealsTotal();
   for(int i = 0; i < total_deals; i++)
     {
      ulong deal_ticket = HistoryDealGetTicket(i);
      if(deal_ticket == 0)
         continue;
      if(HistoryDealGetString(deal_ticket, DEAL_SYMBOL) != _Symbol)
         continue;

      ulong deal_magic = (ulong)HistoryDealGetInteger(deal_ticket, DEAL_MAGIC);
      ulong pos_id     = (ulong)HistoryDealGetInteger(deal_ticket, DEAL_POSITION_ID);
      if(pos_id == 0)
         continue;

      // Match either direct deal magic or a position already known to belong to our magic
      int idx = -1;
      for(int k = 0; k < pos_count; k++)
        {
         if(pos_ids[k] == pos_id)
           {
            idx = k;
            break;
           }
        }

      if(idx < 0)
        {
         if(deal_magic != InpMagicNumber)
            continue;
         idx = pos_count;
         pos_count++;
         ArrayResize(pos_ids, pos_count);
         ArrayResize(pos_net_pnl, pos_count);
         ArrayResize(pos_comm, pos_count);
         ArrayResize(pos_vol_in, pos_count);
         ArrayResize(pos_vol_out, pos_count);
         pos_ids[idx]     = pos_id;
         pos_net_pnl[idx] = 0.0;
         pos_comm[idx]    = 0.0;
         pos_vol_in[idx]  = 0.0;
         pos_vol_out[idx] = 0.0;
        }

      long   entry_type = HistoryDealGetInteger(deal_ticket, DEAL_ENTRY);
      double vol        = HistoryDealGetDouble(deal_ticket, DEAL_VOLUME);
      double profit     = HistoryDealGetDouble(deal_ticket, DEAL_PROFIT);
      double swap       = HistoryDealGetDouble(deal_ticket, DEAL_SWAP);
      double comm       = HistoryDealGetDouble(deal_ticket, DEAL_COMMISSION);
      double fee        = HistoryDealGetDouble(deal_ticket, DEAL_FEE);

      pos_comm[idx]    += (comm + fee);
      pos_net_pnl[idx] += (profit + swap + comm + fee);

      if(entry_type == DEAL_ENTRY_IN)
         pos_vol_in[idx] += vol;
      else if(entry_type == DEAL_ENTRY_OUT || entry_type == DEAL_ENTRY_INOUT)
         pos_vol_out[idx] += vol;
     }

   double gross_prof = 0.0;
   double gross_loss = 0.0;
   double net_prof   = 0.0;
   double total_comm = 0.0;
   int    trades_cnt = 0;
   int    wins_cnt   = 0;
   int    loss_streak= 0;

   for(int k = 0; k < pos_count; k++)
     {
      if(pos_vol_out[k] <= 0.0)
         continue; // Position still completely open

      total_comm += pos_comm[k];
      net_prof   += pos_net_pnl[k];

      // Count as a completed trade once out-volume has been executed
      trades_cnt++;
      if(pos_net_pnl[k] >= 0.0)
        {
         wins_cnt++;
         gross_prof += pos_net_pnl[k];
         loss_streak = 0;
        }
      else
        {
         gross_loss += MathAbs(pos_net_pnl[k]);
         loss_streak++;
        }
     }

   g_state.daily_gross_profit = gross_prof;
   g_state.daily_gross_loss   = gross_loss;
   g_state.daily_net_profit   = net_prof;
   g_state.daily_commissions  = total_comm;
   g_state.daily_trades       = trades_cnt;
   g_state.daily_wins         = wins_cnt;
   g_state.consecutive_losses = loss_streak;
  }

//+------------------------------------------------------------------+
//| MODULE 7: OPERATIONAL GATES & ORDER EXECUTION                    |
//+------------------------------------------------------------------+
bool CheckEntryGates(string &block_reason)
  {
   if(!TerminalInfoInteger(TERMINAL_TRADE_ALLOWED) || !MQLInfoInteger(MQL_TRADE_ALLOWED))
     {
      block_reason = "ALGO_TRADING_DISABLED";
      return false;
     }

   if(g_state.open_positions_count >= MathMax(1, InpMaxPositions))
     {
      block_reason = "MAX_POSITIONS_REACHED";
      return false;
     }

   // v3.01: ordem deste EA ainda aberta (enviada a bolsa, sem negocio) -> nao enviar outra
   for(int oi = OrdersTotal() - 1; oi >= 0; oi--)
     {
      ulong ot = OrderGetTicket(oi);
      if(ot == 0) continue;
      if(OrderGetString(ORDER_SYMBOL) != _Symbol) continue;
      if((ulong)OrderGetInteger(ORDER_MAGIC) != InpMagicNumber) continue;
      block_reason = "ORDER_IN_FLIGHT";
      return false;
     }

   ulong now_msc = GetMarketTimeMsc();
   if(g_async_pending_msc > 0)
     {
      if(now_msc >= g_async_pending_msc && (now_msc - g_async_pending_msc) < 1500ULL)
        {
         block_reason = "ASYNC_ORDER_IN_FLIGHT";
         return false;
        }
      g_async_pending_msc = 0;
     }

   MqlDateTime dt;
   TimeToStruct(TimeCurrent(), dt);
   int cur_min   = dt.hour * 60 + dt.min;
   int start_min = ParseTimeMinutes(InpStartTime);
   int end_min   = ParseTimeMinutes(InpEndNewEntriesTime);

   if((start_min > 0 && cur_min < start_min) || (end_min > 0 && cur_min >= end_min))
     {
      block_reason = "OUTSIDE_TRADING_HOURS";
      return false;
     }

   if(InpDailyLossLimitMoney > 0.0 && g_state.daily_net_profit <= -InpDailyLossLimitMoney)
     {
      block_reason = "DAILY_LOSS_LIMIT_REACHED";
      return false;
     }

   if(InpDailyProfitTargetMoney > 0.0 && g_state.daily_net_profit >= InpDailyProfitTargetMoney)
     {
      block_reason = "DAILY_PROFIT_TARGET_REACHED";
      return false;
     }

   if(g_state.pause_until_time > TimeCurrent())
     {
      block_reason = "LOSS_STREAK_COOLDOWN";
      return false;
     }

   if(g_reject_lock_msc > 0 && now_msc < g_reject_lock_msc)
     {
      block_reason = "ENTRY_REJECTED_COOLDOWN";
      return false;
     }

   double pt = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
   if(pt <= 0.0)
      pt = 1.0;
   int spread_pts = (int)MathRound((SymbolInfoDouble(_Symbol, SYMBOL_ASK) - SymbolInfoDouble(_Symbol, SYMBOL_BID)) / pt);
   if(spread_pts > InpMaxSpreadPoints)
     {
      block_reason = "SPREAD_LIMIT_EXCEEDED";
      return false;
     }

   if(g_micro.regime == REGIME_DISORDERLY)
     {
      block_reason = "REGIME_DISORDERLY_VETO";
      return false;
     }

   ulong ref_msc = MathMax(g_last_exit_msc, g_last_entry_msc);
   if(ref_msc > 0 && now_msc >= ref_msc && (now_msc - ref_msc) < (ulong)MathMax(0, InpMinEntryCooldownMs))
     {
      block_reason = "ENTRY_COOLDOWN_MS";
      return false;
     }

   block_reason = "READY";
   return true;
  }

bool ExecuteEntry(const DecisionCandidate &cand)
  {
   double vol = NormalizeVolumeStep(InpContracts);
   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   double pt  = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
   if(pt <= 0.0)
      pt = 1.0;

   int stops_level = (int)SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL);
   int freeze_lvl  = (int)SymbolInfoInteger(_Symbol, SYMBOL_TRADE_FREEZE_LEVEL);
   int min_dist_pt = MathMax(20, MathMax(stops_level, freeze_lvl) + 10);

   double req_price = (cand.direction > 0) ? ask : bid;
   double sl_price  = 0.0;
   double tp_price  = 0.0;

   if(InpUseHardBrokerSL && InpMaxLossPoints >= min_dist_pt)
     {
      if(cand.direction > 0)
         sl_price = NormalizePriceTick(bid - (double)InpMaxLossPoints * pt);
      else
         sl_price = NormalizePriceTick(ask + (double)InpMaxLossPoints * pt);
     }

   if(InpUseHardBrokerTP && InpTakeProfitPoints >= min_dist_pt)
     {
      if(cand.direction > 0)
         tp_price = NormalizePriceTick(ask + (double)InpTakeProfitPoints * pt);
      else
         tp_price = NormalizePriceTick(bid - (double)InpTakeProfitPoints * pt);
     }

   g_state.ea_state             = STATE_ENTRY_PENDING;
   g_state.last_signal_strategy = cand.strategy;
   g_state.last_signal_score    = cand.score;
   g_state.last_entry_reason    = cand.reason;
   g_state.orders_sent++;

   g_trade.SetExpertMagicNumber(InpMagicNumber);
   g_trade.SetTypeFilling(GetSupportedFillingMode());
   g_trade.SetDeviationInPoints((ulong)MathMax(1, InpMaxSlippagePoints));
   g_trade.SetAsyncMode(InpUseAsyncOrders);

   string comment = InpTradeComment + "_" + StrategyToString(cand.strategy);
   LogTelemetryEvent("ENTRY_REQUEST", cand.reason, 0, 0, req_price);

   bool sent = false;
   if(cand.direction > 0)
      sent = g_trade.Buy(vol, _Symbol, req_price, sl_price, tp_price, comment);
   else
      sent = g_trade.Sell(vol, _Symbol, req_price, sl_price, tp_price, comment);

   g_state.last_retcode = g_trade.ResultRetcode();
   g_state.last_error   = GetLastError();
   ulong now_msc        = GetMarketTimeMsc();

   if(sent && (g_state.last_retcode == TRADE_RETCODE_DONE ||
               g_state.last_retcode == TRADE_RETCODE_DONE_PARTIAL ||
               (InpUseAsyncOrders && g_state.last_retcode == TRADE_RETCODE_PLACED)))
     {
      double fill_p = (g_trade.ResultPrice() > 0.0) ? g_trade.ResultPrice() : req_price;
      g_state.last_slippage_pts   = (cand.direction > 0) ? ((fill_p - req_price) / pt) : ((req_price - fill_p) / pt);
      g_state.trade_id++;
      g_state.active_pos_strategy = cand.strategy;
      g_last_entry_msc            = now_msc;

      g_async_pending_msc = now_msc;   // v3.01: trava de ordem em andamento tambem no envio sincrono
      if(InpUseAsyncOrders && g_state.last_retcode == TRADE_RETCODE_PLACED)
        {
         // aguarda o negocio (OnTradeTransaction)
        }
      else
        {
         SyncPositionState();
         g_state.ea_state = STATE_IN_POSITION;
         LogTelemetryEvent("ENTRY_FILLED", cand.reason, g_trade.ResultOrder(), g_trade.ResultDeal(), fill_p);
        }
      return true;
     }

   g_state.orders_rejected++;
   g_state.ea_state     = STATE_BLOCKED;
   g_state.state_reason = "ENTRY_REJECTED_COOLDOWN";
   g_reject_lock_msc    = now_msc + 5000ULL;
   LogTelemetryEvent("ENTRY_REJECTED", cand.reason + " | Ret:" + IntegerToString((long)g_state.last_retcode));
   return false;
  }

//+------------------------------------------------------------------+
//| MODULE 8: DESIGN SYSTEM UI PANEL                                 |
//+------------------------------------------------------------------+
void UiRect(string name, int x, int y, int w, int h, color bg, color brd)
  {
   string obj = UI_PREFIX + name;
   if(ObjectFind(0, obj) < 0)
     {
      ObjectCreate(0, obj, OBJ_RECTANGLE_LABEL, 0, 0, 0);
      ObjectSetInteger(0, obj, OBJPROP_CORNER, CORNER_LEFT_UPPER);
      ObjectSetInteger(0, obj, OBJPROP_BORDER_TYPE, BORDER_FLAT);
      ObjectSetInteger(0, obj, OBJPROP_BACK, false);
      ObjectSetInteger(0, obj, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, obj, OBJPROP_HIDDEN, true);
     }
   ObjectSetInteger(0, obj, OBJPROP_XDISTANCE, x);
   ObjectSetInteger(0, obj, OBJPROP_YDISTANCE, y);
   ObjectSetInteger(0, obj, OBJPROP_XSIZE, w);
   ObjectSetInteger(0, obj, OBJPROP_YSIZE, h);
   ObjectSetInteger(0, obj, OBJPROP_BGCOLOR, bg);
   ObjectSetInteger(0, obj, OBJPROP_COLOR, brd);
  }

void UiLabel(string name, int x, int y, string text, color clr, int font_size = 8, string font = "Consolas")
  {
   string obj = UI_PREFIX + name;
   if(ObjectFind(0, obj) < 0)
     {
      ObjectCreate(0, obj, OBJ_LABEL, 0, 0, 0);
      ObjectSetInteger(0, obj, OBJPROP_CORNER, CORNER_LEFT_UPPER);
      ObjectSetInteger(0, obj, OBJPROP_ANCHOR, ANCHOR_LEFT_UPPER);
      ObjectSetInteger(0, obj, OBJPROP_BACK, false);
      ObjectSetInteger(0, obj, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, obj, OBJPROP_HIDDEN, true);
     }
   ObjectSetInteger(0, obj, OBJPROP_XDISTANCE, x);
   ObjectSetInteger(0, obj, OBJPROP_YDISTANCE, y);
   ObjectSetInteger(0, obj, OBJPROP_FONTSIZE, font_size);
   ObjectSetString(0, obj, OBJPROP_FONT, font);
   ObjectSetInteger(0, obj, OBJPROP_COLOR, clr);
   ObjectSetString(0, obj, OBJPROP_TEXT, text);
  }

void DestroyPanel()
  {
   ObjectsDeleteAll(0, UI_PREFIX);
  }

void RenderPanel()
  {
   if(!InpPanelEnabled)
      return;

   ulong now_cpu_msc = (ulong)GetMicrosecondCount() / 1000ULL;
   if(g_last_panel_msc > 0 && now_cpu_msc >= g_last_panel_msc &&
      (now_cpu_msc - g_last_panel_msc) < (ulong)MathMax(100, InpPanelRefreshMs))
      return;
   g_last_panel_msc = now_cpu_msc;

   int x = InpPanelX;
   int y = InpPanelY;
   int w = 450;
   int h = 360;

   color bg_main  = C'15,23,42';
   color bg_card  = C'30,41,59';
   color brd_main = C'51,65,85';
   color txt_pri  = C'248,250,252';
   color txt_sec  = C'148,163,184';
   color clr_ok   = C'16,185,129';
   color clr_warn = C'245,158,11';
   color clr_err  = C'239,68,68';

   UiRect("BG_MAIN", x, y, w, h, bg_main, brd_main);
   UiRect("BG_HDR",  x + 6, y + 6, w - 12, 44, bg_card, brd_main);

   color st_clr = clr_ok;
   if(g_state.ea_state == STATE_BLOCKED)
      st_clr = clr_warn;
   else if(g_state.ea_state == STATE_ERROR || g_state.ea_state == STATE_DISABLED)
      st_clr = clr_err;

   string risk_tag = g_state.unprotected_risk_warning ? " [WARN: NO LOSS EXIT]" : "";
   UiLabel("HDR_TITLE", x + 14, y + 11, QFX_NAME + " " + QFX_VER + " [" + StateToString(g_state.ea_state) + "]" + risk_tag,
           g_state.unprotected_risk_warning ? clr_err : st_clr, 9);
   UiLabel("HDR_SUB",   x + 14, y + 29, _Symbol + " | Magic: " + IntegerToString((long)InpMagicNumber) + " | State: " + g_state.state_reason, txt_sec, 8);

   // Section: Account & Reconstructed Daily Risk
   UiRect("BG_ACC", x + 6, y + 56, w - 12, 62, bg_card, brd_main);
   double win_rate = (g_state.daily_trades > 0) ? ((double)g_state.daily_wins / (double)g_state.daily_trades * 100.0) : 0.0;
   UiLabel("ACC_1", x + 14, y + 62, StringFormat("Balance: R$ %.2f | Equity: R$ %.2f | MaxDD: R$ %.2f",
           g_account.Balance(), g_account.Equity(), g_state.daily_max_drawdown), txt_pri, 8);
   UiLabel("ACC_2", x + 14, y + 80, StringFormat("Daily Net: R$ %.2f | Trades: %d | WinRate: %.1f%% | Streak: %d",
           g_state.daily_net_profit, g_state.daily_trades, win_rate, g_state.consecutive_losses),
           (g_state.daily_net_profit >= 0.0 ? clr_ok : clr_err), 8);
   UiLabel("ACC_3", x + 14, y + 98, StringFormat("Orders Sent: %d | Rej: %d | Slip: %.1f pts | Costs: R$ %.2f",
           g_state.orders_sent, g_state.orders_rejected, g_state.last_slippage_pts, g_state.daily_commissions), txt_sec, 8);

   // Section: Position & Progressive Profit Lock
   UiRect("BG_POS", x + 6, y + 124, w - 12, 64, bg_card, brd_main);
   if(g_state.has_position)
     {
      string d_str = (g_state.pos_direction > 0) ? "LONG" : "SHORT";
      UiLabel("POS_1", x + 14, y + 130, StringFormat("POS (%d/%d): %s %.1f @ %.0f | Gross: %+.0f pts | Net: R$ %.2f",
              g_state.open_positions_count, InpMaxPositions, d_str, g_state.pos_volume,
              g_state.pos_entry_price, g_state.pos_float_pts, g_state.pos_float_money),
              (g_state.pos_float_money >= 0.0 ? clr_ok : clr_err), 8);
      UiLabel("POS_2", x + 14, y + 148, StringFormat("Peak: +%.0f pts | Lock: %s (Floor: +%.0f pts) | Strat: %s",
              g_state.peak_profit_pts, (g_state.profit_lock_active ? "ACTIVE" : "ARMED"),
              g_state.locked_floor_pts, StrategyToString(g_state.active_pos_strategy)), clr_warn, 8);
     }
   else
     {
      UiLabel("POS_1", x + 14, y + 130, "POS: FLAT (Scanning Real Trade Flow & Microstructure)", txt_sec, 8);
      UiLabel("POS_2", x + 14, y + 148, StringFormat("Last Signal: %s (%.1f) | Last Exit: %s",
              StrategyToString(g_state.last_signal_strategy), g_state.last_signal_score, g_state.last_exit_reason), txt_sec, 8);
     }
   UiLabel("POS_3", x + 14, y + 166, StringFormat("EarlyLock: +%d pts | TrailLock: +%d pts | ThesisInv: %s",
           InpEarlyLockTriggerPts, InpProfitLockTriggerPts, (InpEnableThesisInvalidation ? "ON" : "OFF")), txt_sec, 8);

   // Section: Strict Trade vs Quote Microstructure
   UiRect("BG_MIC", x + 6, y + 194, w - 12, 102, bg_card, brd_main);
   UiLabel("MIC_1", x + 14, y + 200, "Regime: " + RegimeToString(g_micro.regime) + " | Liq: " + LiqEventToString(g_micro.liq_event), txt_pri, 8);
   UiLabel("MIC_2", x + 14, y + 218, StringFormat("TradeVel: %+.1f pt/s | Accel: %+.1f | TrdFreq: %.1f/s | QuoteOFI: %+.2f",
           g_micro.trade_vel_pts_sec, g_micro.trade_accel_pts_sec2, g_micro.trade_freq_sec, g_micro.quote_ofi), txt_pri, 8);
   UiLabel("MIC_3", x + 14, y + 236, StringFormat("RealDelta Fast: %+.2f | Slow: %+.2f | Spike: %.2fx | Abs: %s",
           g_micro.delta_fast, g_micro.delta_slow, g_micro.vol_spike_ratio, AbsorptionToString(g_micro.absorption)),
           (g_micro.has_real_trades ? txt_pri : clr_warn), 8);
   UiLabel("MIC_4", x + 14, y + 254, StringFormat("Vol[Fast]: Feed(B:%.0f S:%.0f) Inf(B:%.0f S:%.0f) Unk:%.0f",
           g_micro.feed_buy_vol_fast, g_micro.feed_sell_vol_fast,
           g_micro.inferred_buy_vol_fast, g_micro.inferred_sell_vol_fast, g_micro.unknown_vol_fast), txt_sec, 8);
   string dom_str  = g_micro.dom_active ? StringFormat("ON(%d/%d) OBI:%+.2f", g_micro.dom_levels_bid, g_micro.dom_levels_ask, g_micro.obi_imbalance) : "OFF (No Book)";
   string vwap_str = g_micro.vwap_available ? StringFormat("%.0f", g_micro.session_vwap) : "N/A(NoVol)";
   UiLabel("MIC_5", x + 14, y + 272, StringFormat("DOM: %s | RealVWAP: %s | MicroTrend: %+d",
           dom_str, vwap_str, g_micro.micro_trend), txt_sec, 8);

   // Section: Telemetry & Footer
   UiRect("BG_TEL", x + 6, y + 302, w - 12, 52, bg_card, brd_main);
   UiLabel("TEL_1", x + 14, y + 308, StringFormat("CSV: %s | Recs: %d | Event: %s (%s)",
           (g_state.csv_status_ok ? "OK" : "OFF"), g_state.csv_records_written,
           g_state.last_event_name, g_state.last_write_time_str), txt_sec, 8);
   int up_sec = (int)(TimeCurrent() - g_init_time);
   UiLabel("TEL_2", x + 14, y + 328, StringFormat("Uptime: %02d:%02d:%02d | Retcode: %u | RingBuf: %d/%d",
           up_sec / 3600, (up_sec % 3600) / 60, up_sec % 60, g_state.last_retcode, g_tick_count, TICK_BUFFER_SIZE), txt_sec, 8);

   ChartRedraw(0);
  }

//+------------------------------------------------------------------+
//| MQL5 LIFECYCLE & EVENT HANDLERS                                  |
//+------------------------------------------------------------------+
int OnInit()
  {
   g_symbol.Name(_Symbol);
   g_symbol.RefreshRates();

   g_trade.SetExpertMagicNumber(InpMagicNumber);
   g_trade.SetTypeFilling(GetSupportedFillingMode());
   g_trade.SetDeviationInPoints((ulong)MathMax(1, InpMaxSlippagePoints));
   g_trade.SetAsyncMode(InpUseAsyncOrders);

   ZeroMemory(g_micro);
   ZeroMemory(g_state);
   ArrayResize(g_pos_track, 0);

   for(int i = 0; i < 8; i++)
     {
      g_strat_perf[i].trades          = 0;
      g_strat_perf[i].wins            = 0;
      g_strat_perf[i].losses          = 0;
      g_strat_perf[i].gross_profit    = 0.0;
      g_strat_perf[i].gross_loss      = 0.0;
      g_strat_perf[i].adaptive_weight = 1.0;
     }

   g_init_time               = TimeCurrent();
   g_state.ea_state          = STATE_READY;
   g_state.state_reason      = "INITIALIZED";
   g_state.last_entry_reason = "NONE";
   g_state.last_exit_reason  = "NONE";
   g_state.daily_max_equity  = AccountInfoDouble(ACCOUNT_EQUITY);

   // Explicit Audit Check: Warn if all loss / invalidation exit mechanisms are disabled simultaneously
   if(!InpEnableThesisInvalidation && !InpUseHardBrokerSL &&
      InpMaxLossPoints <= 0 && InpMaxLossMoney <= 0.0 && InpMaxHoldTimeSeconds <= 0)
     {
      g_state.unprotected_risk_warning = true;
      Print("WARNING [WIN_QuantumFlux_HFT_REC]: Todos os mecanismos de saida por prejuizo/invalidacao estao desativados simultaneamente! Risco de sustentacao indefinida de posicao perdedora.");
     }
   else
     {
      g_state.unprotected_risk_warning = false;
     }

   // Subscribe to DOM and verify return
   g_micro.dom_subscribed = MarketBookAdd(_Symbol);
   if(!g_micro.dom_subscribed)
      Print("INFO [WIN_QuantumFlux_HFT_REC]: MarketBookAdd retornou false para ", _Symbol, ". DOM real indisponivel; OBI desativado.");
   else
      ProcessDomBookSnapshot();

   InitTelemetryCsv();
   LoadRuntimeState();
   ReconstructDailyStatsFromHistory();
   SyncPositionState();

   // REC: validacao (so > 0, sem limites fixos) e modo de conta
   string rec_err = "";
   if(InpContracts <= 0.0)                       rec_err = "contratos por entrada (InpContracts) deve ser > 0";
   else if(InpRecEnable && InpRecStepPts <= 0)   rec_err = "passo do recovery (InpRecStepPts) deve ser > 0";
   else if(InpRecEnable && InpRecMultiplier <= 0.0) rec_err = "multiplicador do recovery deve ser > 0";
   else if(InpRecEnable && InpRecMaxLevels <= 0) rec_err = "niveis de recovery (InpRecMaxLevels) deve ser > 0";
   else if(InpRecEnable && InpRecMaxBasketContracts <= 0.0) rec_err = "teto da cesta deve ser > 0";
   else if(InpRecEnable && InpRecTargetPts <= 0) rec_err = "alvo da cesta (InpRecTargetPts) deve ser > 0";
   else if(InpRecEnable && InpMaxPositions != 1) rec_err = "recovery exige InpMaxPositions = 1 (uma cesta por vez)";
   if(rec_err != "")
     {
      Print(QFX_NAME, " | ERRO DE PARAMETRO: ", rec_err);
      return(INIT_PARAMETERS_INCORRECT);
     }
   bool hedging = ((ENUM_ACCOUNT_MARGIN_MODE)AccountInfoInteger(ACCOUNT_MARGIN_MODE) == ACCOUNT_MARGIN_MODE_RETAIL_HEDGING);
   g_rec_allowed = (InpRecEnable && hedging);
   if(InpRecEnable && !hedging)
      Print(QFX_NAME, " | AVISO: conta NETTING -> recovery DESLIGADO (as pernas virariam uma posicao so). EA opera como a v3.01.");
   if(g_rec_allowed)
      RecScanBasket();

   double full_basket = InpContracts;
   for(int k = 1; k <= InpRecMaxLevels; k++)
      full_basket += RecLegVolume(k);
   string rec_info = StringFormat("REC %s | passo %d pts | mult %.2f | niveis %d | teto cesta %.0f (cesta cheia pela formula %.0f) | alvo %d recuo %d | saidas de prejuizo da 1a perna %s | sem pernas apos %s | stop cesta pts %s R$ %s",
                                  g_rec_allowed ? "LIGADO" : "DESLIGADO", InpRecStepPts, InpRecMultiplier, InpRecMaxLevels,
                                  InpRecMaxBasketContracts, full_basket, InpRecTargetPts, InpRecPullbackPts,
                                  InpRecDisableLossExits ? "DESLIGADAS" : "ligadas", InpRecNoNewLegAfter,
                                  InpRecUseBasketStopPts ? IntegerToString(InpRecBasketStopPts) : "off",
                                  InpRecUseBasketStopMoney ? DoubleToString(InpRecBasketStopMoney, 2) : "off");
   Print(QFX_NAME, " | INIT | ", rec_info);
   if(g_rec_allowed && !InpRecUseBasketStopPts && !InpRecUseBasketStopMoney)
      Print(QFX_NAME, " | RISCO: recovery sem stop da cesta. Tendencia contra leva a cesta ao teto e so sai no alvo ou no fechamento compulsorio (", InpForceCloseTime, ").");

   LogTelemetryEvent("INIT", QFX_VER + " Initialized | DOM:" + (g_micro.dom_subscribed ? "ON" : "OFF") + " | " + rec_info);
   RenderPanel();

   return(INIT_SUCCEEDED);
  }

void OnDeinit(const int reason)
  {
   SaveRuntimeState();
   LogTelemetryEvent("DEINIT", "EA Stopped | Reason:" + IntegerToString(reason));
   if(g_micro.dom_subscribed)
      MarketBookRelease(_Symbol);
   CloseTelemetryCsv();
   DestroyPanel();
  }

void OnBookEvent(const string &symbol)
  {
   if(symbol == _Symbol)
      ProcessDomBookSnapshot();
  }

void OnTick()
  {
   IngestNewTicks();
   ComputeMicrostructureMetrics();

   // Check DOM staleness (>15s without book event marks DOM inactive)
   if(g_micro.dom_active && g_micro.dom_update_msc > 0)
     {
      ulong now_msc = GetMarketTimeMsc();
      if(now_msc > g_micro.dom_update_msc && (now_msc - g_micro.dom_update_msc) > 15000ULL)
        {
         g_micro.dom_active    = false;
         g_micro.obi_imbalance = 0.0;
        }
     }

   UpdateStructureAndLiquidity();
   ClassifyMarketRegime();
   SyncPositionState();
   if(g_rec_allowed)
      RecScanBasket();   // REC: estado da cesta a partir das posicoes abertas

   // Always manage all existing open positions first
   if(g_state.open_positions_count > 0)
     {
      g_state.state_reason = "MANAGING_ACTIVE_POS";
      ManageAllOpenPositions();
      if(g_state.open_positions_count >= MathMax(1, InpMaxPositions))
        {
         RenderPanel();
         return;
        }
     }

   string block_reason = "";
   if(!CheckEntryGates(block_reason))
     {
      g_state.ea_state     = STATE_BLOCKED;
      g_state.state_reason = block_reason;
      RenderPanel();
      return;
     }

   g_state.ea_state     = STATE_WAITING_SIGNAL;
   g_state.state_reason = g_micro.has_real_trades ? "SCANNING_REAL_FLOW" : "WAITING_REAL_TRADES";

   DecisionCandidate best;
   EvaluateAllStrategies(best);

   if(best.strategy != STRAT_NONE && best.score >= InpMinScoreToEnter)
     {
      g_state.ea_state             = STATE_SIGNAL_DETECTED;
      g_state.last_signal_strategy = best.strategy;
      g_state.last_signal_score    = best.score;
      LogTelemetryEvent("SIGNAL", best.reason);
      ExecuteEntry(best);
      // Do not compete with order execution on the entry tick; UI updates on next tick
      return;
     }

   RenderPanel();
  }

void OnTradeTransaction(const MqlTradeTransaction &trans,
                        const MqlTradeRequest &request,
                        const MqlTradeResult &result)
  {
   if(trans.type != TRADE_TRANSACTION_DEAL_ADD)
      return;

   ulong deal_ticket = trans.deal;
   if(deal_ticket == 0 || !HistoryDealSelect(deal_ticket))
      return;

   if(HistoryDealGetString(deal_ticket, DEAL_SYMBOL) != _Symbol)
      return;

   ulong deal_magic = (ulong)HistoryDealGetInteger(deal_ticket, DEAL_MAGIC);
   ulong pos_id     = (ulong)HistoryDealGetInteger(deal_ticket, DEAL_POSITION_ID);
   if(deal_magic != InpMagicNumber && FindTrackedPositionIndex(0, pos_id) < 0)
      return;

   g_async_pending_msc = 0;
   long entry_type     = HistoryDealGetInteger(deal_ticket, DEAL_ENTRY);
   double deal_p       = HistoryDealGetDouble(deal_ticket, DEAL_PRICE);

   if(entry_type == DEAL_ENTRY_IN)
     {
      SyncPositionState();
      LogTelemetryEvent("POSITION_OPEN", g_state.last_entry_reason, trans.order, deal_ticket, deal_p);
      return;
     }

   if(entry_type != DEAL_ENTRY_OUT && entry_type != DEAL_ENTRY_INOUT)
      return;

   g_last_exit_msc = GetMarketTimeMsc();
   SyncPositionState();

   // Check if the position associated with pos_id is now completely closed
   bool still_open = false;
   for(int i = 0; i < ArraySize(g_pos_track); i++)
     {
      if(g_pos_track[i].pos_id == pos_id)
        {
         still_open = true;
         break;
        }
     }

   // Only finalize trade count and strategy adaptation when the entire position is closed
   if(!still_open && pos_id > 0)
     {
      int prev_trades = g_state.daily_trades;
      double prev_net = g_state.daily_net_profit;
      ReconstructDailyStatsFromHistory();

      double full_pos_net = g_state.daily_net_profit - prev_net;
      ENUM_HFT_STRATEGY st = g_state.active_pos_strategy;

      if(st > STRAT_NONE && st <= STRAT_7_FLOW_IMBALANCE && g_state.daily_trades > prev_trades)
        {
         g_strat_perf[(int)st].trades++;
         if(full_pos_net >= 0.0)
           {
            g_strat_perf[(int)st].wins++;
            g_strat_perf[(int)st].gross_profit += full_pos_net;
           }
         else
           {
            g_strat_perf[(int)st].losses++;
            g_strat_perf[(int)st].gross_loss += MathAbs(full_pos_net);
           }

         // Update adaptive weight ONLY after reaching statistically relevant sample size
         if(g_strat_perf[(int)st].trades >= InpMinTradesForAdaptation)
           {
            double gp = g_strat_perf[(int)st].gross_profit;
            double gl = g_strat_perf[(int)st].gross_loss;
            double pf = (gl > 0.0) ? (gp / gl) : 1.5;
            double target_w = 1.0 + (pf - 1.0) * 0.15;
            g_strat_perf[(int)st].adaptive_weight = MathMax(0.80, MathMin(1.20, target_w));
           }
        }

      if(full_pos_net < 0.0 && InpMaxConsecutiveLosses > 0 && g_state.consecutive_losses >= InpMaxConsecutiveLosses)
        {
         g_state.pause_until_time = TimeCurrent() + InpLossStreakPauseMinutes * 60;
         LogTelemetryEvent("RISK_BLOCK", "LOSS_STREAK_PAUSE_TRIGGERED", trans.order, deal_ticket, deal_p);
        }

      SaveRuntimeState();
      LogTelemetryEvent("POSITION_CLOSED",
                        StringFormat("Full Pos Net P/L: R$ %.2f | Reason: %s", full_pos_net, g_state.last_exit_reason),
                        trans.order,
                        deal_ticket,
                        deal_p);
     }
  }
//+------------------------------------------------------------------+

//--- LZAuto (fim) ---
//=== LZ ESPERA (inicio) ===
#define LZA_GOAL_EXPR (InpDailyProfitTargetMoney)
#define LZA_HAS_WAIT
//--- painel: o que o QuantumFlux espera para entrar (so leitura, nao decide nada)
string QFW_GatePt(const string r)
  {
   if(r=="ALGO_TRADING_DISABLED")       return "algotrading desligado";
   if(r=="MAX_POSITIONS_REACHED")       return "maximo de posicoes";
   if(r=="ORDER_IN_FLIGHT")             return "ordem em andamento";
   if(r=="ASYNC_ORDER_IN_FLIGHT")       return "confirmando ordem";
   if(r=="OUTSIDE_TRADING_HOURS")       return "fora do horario "+InpStartTime+"-"+InpEndNewEntriesTime;
   if(r=="DAILY_LOSS_LIMIT_REACHED")    return "limite de perda do dia";
   if(r=="DAILY_PROFIT_TARGET_REACHED") return "meta do dia batida";
   if(r=="LOSS_STREAK_COOLDOWN")        return "pausa apos perdas ate "+TimeToString(g_state.pause_until_time,TIME_MINUTES);
   if(r=="ENTRY_REJECTED_COOLDOWN")     return "pausa apos ordem recusada";
   if(r=="SPREAD_LIMIT_EXCEEDED")       return "spread acima de "+IntegerToString(InpMaxSpreadPoints)+" pts";
   if(r=="REGIME_DISORDERLY_VETO")      return "mercado desordenado";
   if(r=="ENTRY_COOLDOWN_MS")           return "intervalo minimo entre entradas";
   return r;
  }

void LZA_EA_Wait()
  {
   double vel=g_micro.trade_vel_pts_sec, dfast=g_micro.delta_fast, tfreq=g_micro.trade_freq_sec;
   DecisionCandidate best;
   EvaluateAllStrategies(best);
   int dir=(best.direction!=0 ? best.direction : (vel>0 ? 1 : (vel<0 ? -1 : 0)));
   LZA_WaitSide(dir>0 ? "PARA COMPRAR" : (dir<0 ? "PARA VENDER" : "SEM DIRECAO"),dir);

   string gate="";
   bool gateOk=CheckEntryGates(gate);
   LZA_WaitRow(gateOk ? LZA_W_OK : LZA_W_BLOCK,"Travas do EA",gateOk ? "nenhuma" : QFW_GatePt(gate));

   bool regOk=(g_micro.regime!=REGIME_DISORDERLY && g_micro.regime!=REGIME_LOW_VOLATILITY);
   LZA_WaitRow(regOk ? LZA_W_OK : (g_micro.regime==REGIME_DISORDERLY ? LZA_W_BLOCK : LZA_W_MISS),"Regime",RegimeToString(g_micro.regime));
   LZA_WaitRow(g_micro.has_real_trades ? LZA_W_OK : LZA_W_MISS,"Negocios reais",g_micro.has_real_trades ? "chegando" : "sem negocios no fluxo");
   LZA_WaitRow(MathAbs(vel)>=InpMinVelocityPtsSec ? LZA_W_OK : LZA_W_MISS,"Velocidade",
               DoubleToString(MathAbs(vel),1)+" / min "+DoubleToString(InpMinVelocityPtsSec,1)+" pts/s");
   LZA_WaitRow(MathAbs(dfast)>=InpMinDeltaImbalance ? LZA_W_OK : LZA_W_MISS,"Saldo de agressao",
               DoubleToString(MathAbs(dfast),2)+" / min "+DoubleToString(InpMinDeltaImbalance,2));
   LZA_WaitRow(tfreq>=InpMinTradeFreqPerSec ? LZA_W_OK : LZA_W_MISS,"Negocios por seg.",
               DoubleToString(tfreq,1)+" / min "+DoubleToString(InpMinTradeFreqPerSec,1));
   if(best.strategy==STRAT_NONE)
      LZA_WaitRow(LZA_W_MISS,"Melhor estrategia","nenhuma armada");
   else
      LZA_WaitRow(best.score>=InpMinScoreToEnter ? LZA_W_OK : LZA_W_MISS,"Melhor estrategia",
                  StrategyToString(best.strategy)+" "+DoubleToString(best.score,0)+"/"+DoubleToString(InpMinScoreToEnter,0));
  }
//=== LZ ESPERA (fim) ===
#include <LZ/LZAuto_End.mqh>
