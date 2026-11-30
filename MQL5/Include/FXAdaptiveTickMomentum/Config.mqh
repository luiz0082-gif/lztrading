//+------------------------------------------------------------------+
//|                                                      Config.mqh   |
//|  FX_AdaptiveTickMomentum_HFT - tipos, enums e parametros.        |
//|  Independente do produto B3. Nenhuma classe compartilhada.       |
//+------------------------------------------------------------------+
#ifndef FXATM_CONFIG_MQH
#define FXATM_CONFIG_MQH

#define FXATM_VERSION    "1.00"
#define FXATM_CSV_SCHEMA 100

enum ENUM_FX_STATE
  {
   FX_ST_BOOT,
   FX_ST_CAPABILITY_CHECK,
   FX_ST_WARMUP,
   FX_ST_READY,
   FX_ST_SIGNAL_CANDIDATE,
   FX_ST_ENTRY_REQUESTED,
   FX_ST_ENTRY_PENDING,
   FX_ST_POSITION_OPEN,
   FX_ST_EXIT_REQUESTED,
   FX_ST_EXIT_PENDING,
   FX_ST_COOLDOWN,
   FX_ST_HALTED,
   FX_ST_DEGRADED,
   FX_ST_SHUTDOWN
  };

enum ENUM_FX_REGIME
  {
   FX_RG_TREND_UP,
   FX_RG_TREND_DOWN,
   FX_RG_MOMENTUM_EXPANSION_UP,
   FX_RG_MOMENTUM_EXPANSION_DOWN,
   FX_RG_RANGE_CHOP,
   FX_RG_LOW_ACTIVITY,
   FX_RG_HIGH_VOLATILITY,
   FX_RG_SHOCK_NEWS_LIKE,
   FX_RG_SPREAD_UNACCEPTABLE,
   FX_RG_STALE_FEED,
   FX_RG_SESSION_TRANSITION
  };

enum ENUM_FX_SIDE { FX_SIDE_NONE, FX_SIDE_BUY, FX_SIDE_SELL };

enum ENUM_FX_EXIT_MODE { FX_EXIT_FIXED, FX_EXIT_ADAPTIVE_VOL, FX_EXIT_MOMENTUM_LOSS,
                          FX_EXIT_ACCEL_REVERSAL, FX_EXIT_TIME_STOP, FX_EXIT_HYBRID };

enum ENUM_FX_ENTRY_STRATEGY { FX_ENTRY_BREAKOUT, FX_ENTRY_PULLBACK, FX_ENTRY_REVERSAL, FX_ENTRY_NONE };

enum ENUM_FX_BLOCK_REASON
  {
   FX_BLOCK_NONE,
   FX_BLOCK_DATA_INVALID,
   FX_BLOCK_SPREAD,
   FX_BLOCK_STALE,
   FX_BLOCK_WARMUP,
   FX_BLOCK_SESSION,
   FX_BLOCK_MANUAL_NEWS,
   FX_BLOCK_DAILY_LOSS,
   FX_BLOCK_MAX_POSITIONS,
   FX_BLOCK_MAX_PENDING,
   FX_BLOCK_SCORE_LOW,
   FX_BLOCK_EDGE_LOW,
   FX_BLOCK_COOLDOWN,
   FX_BLOCK_COVERAGE_LOW,
   FX_BLOCK_VOLATILITY,
   FX_BLOCK_REGIME,
   FX_BLOCK_EXECUTION_ERRORS,
   FX_BLOCK_WEEKEND,
   FX_BLOCK_HALTED
  };

//--- tick normalizado --------------------------------------------------
struct SFXTick
  {
   long     time_msc;
   double   bid;
   double   ask;
   double   last;
   double   volume;
   double   volume_real;
   int      flags;
   ENUM_FX_SIDE tick_side;        // auxiliar: so quando flags BUY/SELL existirem
  };

//--- parametros efetivos ------------------------------------------------
struct SFXParams
  {
   int      WarmupTicks;
   int      MinTicksPerSecond;
   int      MaxTickAgeMs;

   double   WeightMomentumShort;
   double   WeightMomentumMedium;
   double   WeightAcceleration;
   double   WeightEfficiency;
   double   WeightPersistence;
   double   WeightRegimeVol;
   double   LongScoreThreshold;
   double   ShortScoreThreshold;
   double   MinDirectionalEdge;
   double   MinFeatureCoverage;
   int      SignalCooldownMs;
   int      MaxReentries;

   double   MaxSpreadPips;
   double   MaxSpreadVsVolRatio;
   double   MinVolatilityPips;
   double   MaxVolatilityPips;
   int      MinTicksInWindow;
   double   ShockReturnPips;

   bool     EnableFibonacciContext;
   double   FibMinSwingPips;

   ENUM_FX_EXIT_MODE ExitMode;
   double   TargetPipsFixed;
   double   TargetAtrMultiple;
   double   TargetCeilingPips;
   double   TargetFloorPips;
   int      MaxHoldingSeconds;
   double   MomentumFadeThreshold;

   bool     AllowLiveTrading;
   int      MaxOpenPositions;
   int      MaxPendingOrders;
   double   LotSize;
   bool     EnableStopLoss;
   double   StopLossPips;
   bool     EnableDailyLossGuard;
   double   MaxDailyLossPct;
   double   MaxDailyLossMoney;
   int      MaxConsecutiveErrors;
   double   MaxSlippagePips;
   bool     ForceCloseBeforeWeekend;
   string   WeekendCloseTimeServer;

   bool     UseAsyncOrders;
   ulong    MagicNumber;
  };

//--- conjunto de features por instante ----------------------------------
struct SFXFeatureSet
  {
   long     time_msc;
   bool     quote_valid;
   double   bid, ask, mid, spread_pips;

   double   return_ticks_short;
   double   velocity_short;
   double   velocity_medium;
   double   acceleration;
   double   directional_efficiency;
   double   persistence_ratio;
   bool     momentum_ok;

   double   volatility_pips;
   bool     volatility_ok;

   bool     data_stale;
   bool     data_shock;
   double   feature_coverage;
  };

#endif // FXATM_CONFIG_MQH
