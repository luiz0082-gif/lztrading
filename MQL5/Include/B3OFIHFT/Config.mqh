//+------------------------------------------------------------------+
//|                                                      Config.mqh   |
//|  B3_OFI_HFT - tipos, enums e estrutura de parametros efetivos.   |
//|  Nenhuma decisao de estrategia aqui: apenas vocabulario comum.   |
//+------------------------------------------------------------------+
#ifndef B3OFIHFT_CONFIG_MQH
#define B3OFIHFT_CONFIG_MQH

#define B3OFIHFT_VERSION   "1.00"
#define B3OFIHFT_CSV_SCHEMA 100

//--- modos de capacidade de dados (01_B3_ORDER_FLOW_INTELLIGENCE.md §2) ---
enum ENUM_B3_CAPABILITY
  {
   B3_DATA_FULL,       // DOM + LAST/VOLUME + agressor + timestamps adequados
   B3_DATA_DOM_ONLY,   // DOM utilizavel, sem lado agressor confiavel
   B3_DATA_TICK_ONLY,  // sem DOM confiavel, apenas ticks (modo degradado)
   B3_DATA_INVALID     // dados inconsistentes - bloquear entradas
  };

//--- maquina de estados (02_B3_EXECUTION_ENGINE_E_STATE_MACHINE.md §3) ---
enum ENUM_B3_STATE
  {
   B3_ST_BOOT,
   B3_ST_CAPABILITY_CHECK,
   B3_ST_WARMUP,
   B3_ST_READY,
   B3_ST_SIGNAL_CANDIDATE,
   B3_ST_ENTRY_REQUESTED,
   B3_ST_ENTRY_PENDING,
   B3_ST_POSITION_OPEN,
   B3_ST_EXIT_REQUESTED,
   B3_ST_EXIT_PENDING,
   B3_ST_COOLDOWN,
   B3_ST_HALTED,
   B3_ST_DEGRADED,
   B3_ST_SHUTDOWN
  };

//--- regimes de mercado (01 §6) --------------------------------------
enum ENUM_B3_REGIME
  {
   B3_RG_BALANCED,
   B3_RG_BUY_PRESSURE,
   B3_RG_SELL_PRESSURE,
   B3_RG_MOMENTUM_UP,
   B3_RG_MOMENTUM_DOWN,
   B3_RG_ABSORPTION_CANDIDATE,
   B3_RG_LIQUIDITY_VACUUM,
   B3_RG_HIGH_SPREAD,
   B3_RG_STALE_OR_GAP,
   B3_RG_SHOCK,
   B3_RG_ROLL_OR_SESSION_TRANSITION
  };

enum ENUM_B3_SIDE { B3_SIDE_NONE, B3_SIDE_BUY, B3_SIDE_SELL };

enum ENUM_B3_AGGR_SOURCE { B3_AGGR_EXPLICIT, B3_AGGR_QUOTE_RULE, B3_AGGR_TICK_RULE, B3_AGGR_UNKNOWN };

enum ENUM_B3_ABSORPTION { B3_ABS_NONE, B3_ABS_POSSIBLE, B3_ABS_CONFIRMED, B3_ABS_UNAVAILABLE };

enum ENUM_B3_EXIT_MODE { B3_EXIT_FIXED_NET_TARGET, B3_EXIT_ORDER_FLOW_REVERSAL, B3_EXIT_MOMENTUM_FADE, B3_EXIT_HYBRID };

enum ENUM_B3_ENTRY_STRATEGY { B3_ENTRY_CONTINUATION, B3_ENTRY_BREAKOUT, B3_ENTRY_REVERSAL, B3_ENTRY_NONE };

enum ENUM_B3_BLOCK_REASON
  {
   B3_BLOCK_NONE,
   B3_BLOCK_DATA_INVALID,
   B3_BLOCK_SPREAD,
   B3_BLOCK_STALE,
   B3_BLOCK_WARMUP,
   B3_BLOCK_SESSION,
   B3_BLOCK_MANUAL_WINDOW,
   B3_BLOCK_DAILY_LOSS,
   B3_BLOCK_MAX_POSITIONS,
   B3_BLOCK_MAX_PENDING,
   B3_BLOCK_SCORE_LOW,
   B3_BLOCK_EDGE_LOW,
   B3_BLOCK_COOLDOWN,
   B3_BLOCK_COVERAGE_LOW,
   B3_BLOCK_VOLATILITY,
   B3_BLOCK_REGIME,
   B3_BLOCK_EXECUTION_ERRORS,
   B3_BLOCK_EXTERNAL_POSITION,
   B3_BLOCK_SYMBOL_CHANGE,
   B3_BLOCK_HALTED
  };

//--- snapshot de livro (01 §4.1) --------------------------------------
struct SB3BookSnapshot
  {
   long     time_msc;
   long     sequence;
   bool     valid;
   int      levels_valid;
   double   bid_price[10];
   double   bid_qty[10];
   double   ask_price[10];
   double   ask_qty[10];
   int      bid_count;
   int      ask_count;
   double   spread_ticks;
   double   mid_price;
   double   microprice;
   int      quality_flags;   // bitmask: 1=MICROPRICE_UNDEFINED, 2=BOOK_ONE_SIDE_MISSING
  };

#define B3_BOOKQ_MICROPRICE_UNDEFINED   1
#define B3_BOOKQ_ONE_SIDE_MISSING       2

//--- tick/negocio normalizado (01 §4.2) --------------------------------
struct SB3Tick
  {
   long     time_msc;
   double   bid;
   double   ask;
   double   last;
   double   volume;
   double   volume_real;
   int      flags;
   bool     is_quote_update;
   bool     is_last_update;
   ENUM_B3_SIDE aggressor_side;
   ENUM_B3_AGGR_SOURCE aggressor_source;
   double   aggressor_confidence;
  };

//--- parametros efetivos (preenchidos a partir dos inputs do .mq5) -----
struct SB3Params
  {
   //-- capacidade / dados
   bool     RequireDOM;
   bool     AllowDegradedTickMode;
   int      DepthLevels;
   int      OfiWindowMs;
   int      MaxTickAgeMs;
   int      MaxBookAgeMs;
   int      WarmupSnapshots;
   int      WarmupTicks;

   //-- score / sinal
   double   WeightOFI;
   double   WeightDepthImbalance;
   double   WeightMicroprice;
   double   WeightAggressorDelta;
   double   WeightTickMomentum;
   double   LongScoreThreshold;
   double   ShortScoreThreshold;
   double   MinDirectionalEdge;
   double   MinFeatureCoverage;
   int      SignalCooldownMs;
   int      MaxReentries;

   //-- filtros
   double   MaxSpreadTicks;
   double   MinVolatilityTicks;
   double   MaxVolatilityTicks;
   int      MinEventsInWindow;

   //-- fibonacci auxiliar
   bool     EnableFibonacciContext;
   double   FibMinSwingTicks;

   //-- saida
   ENUM_B3_EXIT_MODE ExitMode;
   double   NetTargetTicks;
   int      TimeStopSeconds;
   double   MomentumFadeThreshold;

   //-- risco
   bool     AllowLiveTrading;
   int      MaxOpenPositions;
   int      MaxPendingEntryOrders;
   double   MaxContracts;
   bool     EnableStopLoss;
   double   StopLossTicks;
   bool     EnableDailyLossGuard;
   double   MaxDailyLossPct;
   double   MaxDailyLossMoney;
   int      MaxConsecutiveExecutionErrors;
   double   MaxSlippageTicks;
   int      MaxPositionAgeMs;
   bool     EnableForceFlat;
   string   ForceFlatTimeServer;

   //-- sessao
   string   SessionManualStart;
   string   SessionManualEnd;

   //-- execucao
   bool     UseAsyncOrders;
   ulong    MagicNumber;
  };

//--- conjunto de features calculadas em um instante, consumido por    --
//--- RegimeClassifier, SignalEngine, EntryEngine, ExitEngine e        --
//--- Telemetry. Agregador mecanico, sem decisao embutida.             --
struct SB3FeatureSet
  {
   long     time_msc;
   ENUM_B3_CAPABILITY capability;

   bool     book_valid;
   double   spread_ticks;
   double   mid_price;
   double   microprice;

   double   depth_imbalance_l1;
   double   depth_imbalance_l3;
   double   depth_imbalance_l5;
   bool     depth_imbalance_ok;

   double   microprice_disp_ticks;
   bool     microprice_ok;

   double   ofi_raw;
   double   ofi_z;
   bool     ofi_ok;

   double   aggressor_delta;
   double   aggressor_delta_z;
   double   aggressor_coverage;
   bool     aggressor_explicit;
   bool     aggressor_ok;

   double   return_ticks;
   double   velocity_ticks_sec;
   double   acceleration;
   double   directional_efficiency;
   bool     price_response_ok;

   ENUM_B3_ABSORPTION absorption_state;
   bool     liquidity_vacuum;

   double   feature_coverage;   // fracao de features validas usadas no score
   bool     data_stale;
   bool     data_shock;
  };

#endif // B3OFIHFT_CONFIG_MQH
