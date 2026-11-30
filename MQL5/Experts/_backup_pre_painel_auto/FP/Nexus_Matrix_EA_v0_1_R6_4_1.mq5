//+------------------------------------------------------------------+
//|                           Nexus_Matrix_EA_v0_1_R6_4_1.mq5       |
//| NEXUS MATRIX v0.1 - multi-asset M1/M5/M30 research EA           |
//|                                                                  |
//| Research software. No profitability or robustness claim.        |
//| Signals use closed candles. MARKET BUY=live ASK, SELL=live BID. |
//+------------------------------------------------------------------+
#property copyright "NEXUS MATRIX"
#property version   "1.067"
#property strict
#property description "NEXUS MATRIX multi-asset M1/M5/M30 research EA"
#property description "Automatic timeframe profiles, risk, news, trailing and auditable pipeline"

enum ENUM_NMX_PROFILE_MODE { PROFILE_AUTO=0, // Automatico pelo periodo do grafico
                             PROFILE_MANUAL=1 // Configuracao manual
                           };
enum ENUM_NMX_SETUP_MODE { SETUP_REVERSAL=0, // Reversao depois de varredura
                           SETUP_CONTINUATION=1, // Continuacao depois de rompimento
                           SETUP_ADAPTIVE=2 // Escolha automatica pelo regime
                         };
enum ENUM_NMX_ENTRY_MODE { ENTRY_CONFIRMATION=0, // Entrada na confirmacao
                           ENTRY_RETEST=1 // Aguarda retorno ao nivel
                         };
enum ENUM_NMX_DIRECTION { DIR_NONE=0, DIR_BUY=1, DIR_SELL=-1 };
enum ENUM_NMX_SETUP { NMX_NONE=0, NMX_SWEEP_REVERSAL=1, NMX_BREAKOUT_CONTINUATION=2 };
enum ENUM_NMX_STATE
  {
   ST_INITIALIZING=0, ST_WAIT_CONTEXT=1, ST_WAIT_LEVEL=2, ST_WAIT_EVENT=3,
   ST_WAIT_STRUCTURE=4, ST_WAIT_RETEST=5, ST_SIGNAL_READY=6, ST_PREFLIGHT=7,
   ST_ORDER_PENDING=8, ST_IN_POSITION=9, ST_COOLDOWN=10, ST_BLOCKED=11,
   ST_PAUSED=12
  };
enum ENUM_NMX_REGIME
  {
   REGIME_UNKNOWN=0, REGIME_RANGE=1, REGIME_TREND_UP=2, REGIME_TREND_DOWN=3,
   REGIME_TRANSITION=4, REGIME_EVENT_SHOCK=5, REGIME_INSUFFICIENT_DATA=6
  };
enum ENUM_NMX_LEVEL_TYPE
  {
   LEVEL_NONE=0, LEVEL_PDH=1, LEVEL_PDL=2, LEVEL_PWH=3, LEVEL_PWL=4,
   LEVEL_SESSION_HIGH=5, LEVEL_SESSION_LOW=6, LEVEL_SWING_HIGH=7,
   LEVEL_SWING_LOW=8, LEVEL_EQUAL_HIGHS=9, LEVEL_EQUAL_LOWS=10
  };
enum ENUM_NMX_RISK_MODE { RISK_PERCENT_EQUITY=0, // Lote calculado pelo risco
                          RISK_FIXED_LOT=1 // Lote fixo definido pelo operador
                        };
enum ENUM_NMX_RISK_CAP_MODE
  {
   RISK_CAP_OFF=0, // Limite percentual desativado
   RISK_CAP_PLANNED_STOP=1, // Limita pelo stop planejado
   RISK_CAP_BROKER_STOP_ONLY=2 // Limita somente com stop no broker
  };
enum ENUM_NMX_STOP_MODE
  {
   STOP_STRUCTURE=0, STOP_MONEY=1, STOP_ATR=2, STOP_STRUCTURE_CAPPED_BY_MONEY=3
  };
enum ENUM_NMX_PROTECTION_MODE
  {
   PROTECTION_IMMEDIATE=0,
   PROTECTION_DELAYED=1,
   PROTECTION_NONE=2
  };
enum ENUM_NMX_TARGET_MODE
  {
   TARGET_NONE=0, TARGET_FIXED_R=1, TARGET_MONEY=2, TARGET_OPPOSITE_LEVEL=3,
   TARGET_HYBRID=4, TARGET_TRAILING_ONLY=5, TARGET_MONEY_THEN_TRAILING=6
  };
enum ENUM_NMX_TRAILING_MODE
  {
   TRAIL_MONEY=0, TRAIL_POINTS=1, TRAIL_ATR=2, TRAIL_STRUCTURE=3
  };
enum ENUM_NMX_NEWS_IMPORTANCE
  {
   NEWS_LOW_OR_HIGHER=0, NEWS_MODERATE_OR_HIGHER=1, NEWS_HIGH_ONLY=2
  };
enum ENUM_NMX_NEWS_FAIL_MODE { NEWS_FAIL_CLOSED=0, NEWS_FAIL_OPEN=1 };
enum ENUM_NMX_PANEL_MODE { PANEL_EXPANDED=0, PANEL_MINIMIZED=1 };

input group "NEXUS MATRIX / CONFIGURACAO GERAL"
input bool                    InpTradingEnabled=false;             // Ativar execucao de ordens ao iniciar
input long                    InpMagicNumber=62031061;             // Identificador exclusivo das ordens Nexus
input ENUM_NMX_PROFILE_MODE   InpProfileMode=PROFILE_AUTO;         // Perfil automatico pelo periodo ou manual
input ENUM_TIMEFRAMES         InpManualTimeframe=PERIOD_M5;        // Periodo usado somente no perfil manual
input ENUM_NMX_SETUP_MODE     InpManualSetupMode=SETUP_ADAPTIVE;   // Setup usado somente no perfil manual
input ENUM_NMX_ENTRY_MODE     InpManualEntryMode=ENTRY_RETEST;     // Entrada por confirmacao ou reteste
input int                     InpTimerSeconds=3;                   // Frequencia geral de atualizacao, em segundos

input group "DADOS E REGIME DE MERCADO"
input int                     InpBarsToLoad=900;                   // Velas carregadas para calculos e backfill
input int                     InpMinimumHistoryBars=400;           // Historico minimo para liberar o motor
input int                     InpATRPeriod=14;                     // Periodo do ATR
input int                     InpRegimeLookback=30;                // Velas avaliadas para definir o regime
input double                  InpTrendEfficiencyMin=0.34;          // Eficiencia minima para classificar tendencia
input double                  InpRangeEfficiencyMax=0.22;          // Eficiencia maxima para classificar lateralidade
input double                  InpTrendMoveATRMin=1.80;             // Movimento minimo em ATR para tendencia
input double                  InpEventShockATR=3.20;               // Amplitude em ATR que caracteriza choque

input group "CONTEXTO DE MULTIPLOS PERIODOS"
input bool                    InpRequireFullMTFAlignment=false;    // Exigir alinhamento total M1, M5 e M30
input int                     InpMTFRefreshSeconds=15;             // Intervalo de atualizacao do contexto MTF

input group "MAPA DE NIVEIS"
input int                     InpLevelLookback=300;                // Velas usadas para localizar niveis
input int                     InpSwingStrength=3;                  // Forca minima de topo ou fundo local
input int                     InpMaxLevelsPerSide=12;              // Maximo de niveis acima e abaixo do preco
input double                  InpEqualToleranceATR=0.06;           // Tolerancia para topos ou fundos iguais
input double                  InpMergeToleranceATR=0.04;           // Distancia para unir niveis proximos
input double                  InpMaxLevelDistanceATR=5.0;          // Distancia maxima do nivel em ATR
input double                  InpMinimumLevelQuality=50.0;         // Qualidade minima do nivel, de 0 a 100

input group "EVENTO, ESTRUTURA E FLUXO DE VELA"
input double                  InpSweepMinATR=0.04;                 // Varredura minima do nivel em ATR
input double                  InpSweepMaxATR=1.25;                 // Varredura maxima aceita em ATR
input double                  InpBreakoutBufferATR=0.04;           // Folga exigida no rompimento, em ATR
input double                  InpMinRejectionWick=0.30;            // Proporcao minima do pavio de rejeicao
input double                  InpBuyCLVMin=0.60;                   // Fechamento minimo da vela para compra
input double                  InpSellCLVMax=0.40;                  // Fechamento maximo da vela para venda
input double                  InpMinDisplacementRangeATR=0.85;     // Amplitude minima da vela de impulso
input double                  InpMinDisplacementBody=0.55;         // Corpo minimo da vela de impulso
input double                  InpMaxDisplacementOverlap=0.65;      // Sobreposicao maxima com a vela anterior
input int                     InpMaxStructureBars=4;               // Velas maximas para confirmar mudanca estrutural
input double                  InpStructureBreakBufferATR=0.03;     // Folga do rompimento estrutural
input int                     InpMaxRetestBars=6;                  // Velas maximas para ocorrer o reteste
input double                  InpRetestToleranceATR=0.12;          // Tolerancia de toque no reteste, em ATR
input double                  InpRetestInvalidationATR=0.20;       // Folga antes de invalidar o reteste
input double                  InpMinimumQualityScore=72.0;         // Score minimo para liberar o sinal
input bool                    InpUseRelativeTickVolume=true;       // Considerar volume de ticks relativo
input int                     InpRelativeVolumeLookback=20;        // Velas da media de volume relativo
input bool                    InpUseVWAPContext=true;              // Considerar VWAP diario no score

input group "RISCO E PROTECAO"
input ENUM_NMX_RISK_MODE      InpRiskMode=RISK_PERCENT_EQUITY;     // Calcular lote por risco ou usar lote fixo
input double                  InpRiskPercent=0.25;                 // Percentual de equity arriscado por entrada
input double                  InpFixedLot=0.01;                    // Lote quando o modo for lote fixo
input double                  InpHardMaxRiskPercent=0.50;          // Limite maximo de risco por entrada
input ENUM_NMX_RISK_CAP_MODE  InpRiskCapMode=RISK_CAP_PLANNED_STOP;// Como aplicar o limite maximo de risco
input ENUM_NMX_STOP_MODE      InpStopMode=STOP_STRUCTURE_CAPPED_BY_MONEY;// Metodo de calculo do stop
input double                  InpStopMoney=15.00;                  // Perda monetaria planejada no stop
input double                  InpStopATR=1.20;                     // Distancia do stop no modo ATR
input double                  InpStopBufferATR=0.10;               // Folga estrutural do stop em ATR
input int                     InpStopBufferTicks=2;                // Folga adicional do stop em ticks
input ENUM_NMX_PROTECTION_MODE InpProtectionMode=PROTECTION_IMMEDIATE;// Stop imediato, atrasado ou sem stop inicial
input int                     InpDelayedStopM1Minutes=15;          // Minutos negativos antes do stop no M1
input int                     InpDelayedStopM5Minutes=30;          // Minutos negativos antes do stop no M5
input int                     InpDelayedStopM30Minutes=120;        // Minutos negativos antes do stop no M30
input bool                    InpResetNegativeTimerOnRecovery=true;// Zerar cronometro quando voltar ao positivo
input double                  InpMaxDailyLossPercent=1.50;         // Perda diaria maxima da conta, em percentual
input bool                    InpUseDailyProfitTarget=false;       // Pausar novas entradas ao bater meta diaria
input double                  InpDailyProfitTargetMoney=200.00;    // Meta diaria de lucro em dinheiro
input bool                    InpUseDailyLossMoney=false;          // Pausar por perda diaria em dinheiro
input double                  InpDailyLossMoney=100.00;            // Limite diario de perda em dinheiro
input double                  InpMaxDrawdownPercent=8.00;          // Drawdown maximo desde o pico diario
input int                     InpMaxTradesPerDay=8;                // Numero maximo de operacoes fechadas no dia
input int                     InpMaxConsecutiveLosses=3;           // Perdas consecutivas antes de pausar
input int                     InpMaxOpenPositions=3;               // Posicoes Nexus simultaneas permitidas
input int                     InpMaxCurrencyExposures=2;           // Exposicoes maximas por moeda
input double                  InpMinimumMarginLevel=300.0;         // Nivel minimo de margem em percentual

input group "ALVO E GERENCIAMENTO DA POSICAO"
input ENUM_NMX_TARGET_MODE    InpTargetMode=TARGET_MONEY_THEN_TRAILING;// Metodo de alvo e saida
input double                  InpTargetMoney=25.00;                // Lucro monetario usado como alvo
input double                  InpTargetR=1.80;                     // Multiplo de risco usado no alvo R
input double                  InpMinimumExpectedR=1.00;            // Relacao retorno/risco minima
input bool                    InpUseTrailing=true;                 // Ativar trailing stop
input ENUM_NMX_TRAILING_MODE  InpTrailingMode=TRAIL_MONEY;         // Unidade usada pelo trailing
input double                  InpTrailingActivationMoney=20.00;   // Lucro necessario para ativar trailing monetario
input double                  InpTrailingMinimumLockMoney=5.00;    // Lucro minimo protegido depois da ativacao
input double                  InpTrailingDistanceMoney=10.00;      // Recuo monetario permitido desde o pico
input double                  InpTrailingStepMoney=2.00;           // Passo minimo para atualizar a protecao
input double                  InpTrailingActivationPoints=100.0;   // Ativacao do trailing em pontos
input double                  InpTrailingDistancePoints=60.0;      // Distancia do trailing em pontos
input double                  InpTrailingStepPoints=10.0;          // Passo do trailing em pontos
input double                  InpTrailingActivationATR=1.20;       // Ativacao do trailing em ATR
input double                  InpTrailingDistanceATR=1.00;         // Distancia do trailing em ATR
input double                  InpTrailingStepATR=0.20;             // Passo do trailing em ATR
input bool                    InpUseBreakEven=false;               // Mover protecao para preco de entrada
input double                  InpBreakEvenTriggerR=1.00;           // Lucro em R para ativar break-even
input int                     InpBreakEvenOffsetTicks=1;           // Lucro adicional protegido em ticks
input bool                    InpUseTimeStop=true;                 // Encerrar posicao ao exceder tempo maximo
input int                     InpManualMaxBarsInTrade=36;          // Velas maximas no perfil manual

input group "EXECUCAO E SPREAD ADAPTATIVO"
input bool                    InpUseAdaptiveSpread=true;          // Ajustar spread automaticamente ao simbolo/corretora
input int                     InpSpreadLearningWindow=300;        // Amostras mantidas para aprender o spread normal
input int                     InpSpreadMinimumSamples=40;         // Amostras exigidas antes de confiar no aprendizado
input double                  InpSpreadPercentile=75.0;           // Percentil do spread normal usado como referencia
input double                  InpSpreadSafetyMultiplier=1.35;     // Folga aplicada sobre o spread normal aprendido
input double                  InpSpreadMinimumATRLimit=0.10;      // Menor limite automatico permitido em ATR
input double                  InpSpreadMaximumATRLimit=0.30;      // Teto de emergencia do limite automatico em ATR
input double                  InpSpreadWarmupATRLimit=0.20;       // Limite temporario durante o aprendizado inicial
input int                     InpSpreadSampleSeconds=3;           // Intervalo entre amostras de spread
input double                  InpMaxSpreadPoints=0.0;              // Teto absoluto em pontos; zero desativa
input double                  InpMaxSpreadATRRatio=0.20;           // Limite fixo quando o modo automatico estiver desligado
input int                     InpMaxDeviationPoints=20;            // Desvio maximo aceito pelo broker, em pontos
input double                  InpMaxEntryDriftATRRatio=0.25;       // Distancia maxima entre sinal e preco executavel, em ATR
input int                     InpCooldownBars=5;                   // Velas de espera depois de rejeicao ou operacao

input group "NOTICIAS ECONOMICAS"
input bool                    InpUseNewsFilter=true;                // Pausar entradas perto de noticias
input int                     InpNewsMinutesBefore=30;             // Minutos de bloqueio antes da noticia
input int                     InpNewsMinutesAfter=15;              // Minutos de bloqueio depois da noticia
input int                     InpNewsWarningMinutes=60;            // Antecedencia para avisar no painel
input ENUM_NMX_NEWS_IMPORTANCE InpNewsImportance=NEWS_HIGH_ONLY;   // Importancia minima da noticia
input ENUM_NMX_NEWS_FAIL_MODE InpNewsFailMode=NEWS_FAIL_CLOSED;    // Conduta quando calendario falhar
input bool                    InpXAUUsesUSDNews=true;              // Aplicar noticias USD ao ouro
input bool                    InpTesterAllowWithoutCalendar=true;  // Permitir tester sem calendario historico

input group "REGISTROS E ARQUIVOS CSV"
input bool                    InpVerboseJournal=true;              // Registrar eventos importantes no Diario do MT5
input bool                    InpEnableCSV=true;                   // Ativar arquivos CSV exclusivos do Nexus
input bool                    InpCSVInCommonFolder=false;          // Gravar na pasta comum dos terminais
input string                  InpCSVPrefix="Nexus_Matrix_R6_4_1"; // Nome inicial dos arquivos exclusivos do Nexus
input bool                    InpEnableAuditCSV=true;              // Gravar estado detalhado do motor
input bool                    InpEnableCandleCSV=true;             // Gravar uma vela fechada por linha
input int                     InpAuditSnapshotSeconds=3;           // Intervalo do diagnostico continuo
input int                     InpTesterAuditSnapshotSeconds=60;    // Intervalo do Audit no Strategy Tester
input double                  InpAuditLiveScoreStep=1.00;          // Variacao minima para registrar score live

input group "PAINEL VISUAL"
input bool                    InpShowPanel=true;                   // Exibir painel no grafico
input ENUM_BASE_CORNER        InpPanelCorner=CORNER_LEFT_UPPER;    // Canto de ancoragem do painel
input int                     InpPanelX=2;                         // Distancia horizontal do painel
input int                     InpPanelY=2;                         // Distancia vertical do painel
input bool                    InpAvoidNativeOneClickOverlay=true;  // Evitar sobreposicao ao painel nativo
input int                     InpNativeTopOverlayHeight=78;        // Altura reservada ao painel nativo
input long                    InpPanelZOrder=1000;                 // Prioridade entre objetos do grafico
input int                     InpPanelScalePercent=100;            // Escala visual do painel em percentual
input bool                    InpShowLiveScore=true;               // Mostrar score mudando em tempo real
input int                     InpLiveScoreRefreshMs=250;           // Atualizacao visual do score em milissegundos
input int                     InpLiveProjectionSeconds=3;          // Segundos finais para indicar pre-armado

struct RuntimeProfile
  {
   ENUM_TIMEFRAMES tf;
   ENUM_NMX_SETUP_MODE setup_mode;
   ENUM_NMX_ENTRY_MODE entry_mode;
   string name;
   int max_structure_bars;
   int max_retest_bars;
   int max_bars_trade;
   double minimum_score;
   double risk_percent;
   double max_spread_atr;
  };

struct SymbolModel
  {
   bool valid;
   int digits;
   double point;
   double tick_size;
   double tick_value;
   double tick_value_profit;
   double tick_value_loss;
   double contract_size;
   double volume_min;
   double volume_max;
   double volume_step;
   long stops_level;
   long freeze_level;
   string base_currency;
   string profit_currency;
   string margin_currency;
   string asset_class;
  };

struct MarketLevel
  {
   bool valid;
   ENUM_NMX_LEVEL_TYPE type;
   int side;
   double price;
   double quality;
   int age;
   int tests;
   int confluences;
   datetime source_time;
  };

struct FlowSnapshot
  {
   bool valid;
   double range;
   double body_ratio;
   double upper_wick;
   double lower_wick;
   double clv;
   double range_atr;
   double overlap;
   double relative_volume;
   double efficiency;
   int direction;
  };

struct TimeframeBias
  {
   bool valid;
   bool confirmed;
   ENUM_TIMEFRAMES timeframe;
   ENUM_NMX_DIRECTION direction;
   ENUM_NMX_REGIME regime;
   double efficiency;
   double move_atr;
   double atr;
   datetime closed_bar_time;
   string reason;
  };

struct Candidate
  {
   bool valid;
   ENUM_NMX_SETUP setup;
   ENUM_NMX_DIRECTION direction;
   MarketLevel level;
   datetime event_time;
   datetime state_time;
   double atr;
   double signal_anchor;
   double extreme;
   double micro_break;
   double retest_level;
   double opposite_target;
   double score;
   int bars_waited;
   string reason;
   FlowSnapshot flow;
  };

struct TradeIntent
  {
   bool valid;
   ENUM_NMX_DIRECTION direction;
   ENUM_NMX_SETUP setup;
   double signal_anchor;
   double entry;
   double stop;
   double target;
   double volume;
   double calculated_volume;
   double requested_stop_money;
   double risk_money;
   double hard_max_risk_money;
   double effective_risk_money;
   double effective_risk_percent;
   double expected_profit;
   double expected_r;
   double drift_atr;
   string tag;
  };

struct PositionInfoNMX
  {
   bool valid;
   ulong ticket;
   ulong identifier;
   long magic;
   ENUM_TIMEFRAMES origin_tf;
   string comment;
   ENUM_POSITION_TYPE type;
   double volume;
   double open_price;
   double stop;
   double target;
   double profit;
   double swap;
   datetime open_time;
  };

struct DailyStats
  {
   double net;
   double gross;
   double costs;
   double realized_profit;
   double realized_loss;
   int trades;
   int wins;
   int losses;
   int breakeven;
   int consecutive_losses;
   double start_equity;
   double peak_equity;
   double daily_loss_percent;
   double drawdown_percent;
   bool blocked;
   string reason;
  };

RuntimeProfile g_profile;
SymbolModel g_symbol;
MarketLevel g_levels[];
MqlRates g_rates[];
Candidate g_candidate;
DailyStats g_stats;
ENUM_NMX_STATE g_state=ST_INITIALIZING;
ENUM_NMX_REGIME g_regime=REGIME_UNKNOWN;
ENUM_NMX_PANEL_MODE g_panel_mode=PANEL_EXPANDED;
datetime g_last_bar=0;
datetime g_last_trade_bar=0;
datetime g_last_news_check=0;
datetime g_next_news_time=0;
datetime g_clear_armed_until=0;
datetime g_power_armed_until=0;
int g_atr_handle=INVALID_HANDLE;
double g_atr=0.0;
double g_regime_efficiency=0.0;
double g_regime_move_atr=0.0;
double g_vwap=0.0;
double g_live_score=0.0;
double g_last_spread_atr=0.0;
double g_last_spread_points=0.0;
double g_spread_samples_atr[];
int g_spread_sample_count=0;
int g_spread_sample_cursor=0;
ulong g_last_spread_sample_ms=0;
double g_adaptive_spread_baseline=0.0;
double g_effective_spread_atr_limit=0.0;
string g_reason="INITIALIZING";
string g_blocking_gate="";
string g_last_event="";
string g_last_event_reason="";
string g_last_action="";
string g_last_action_result="";
string g_config_reason="";
string g_config_detail="";
string g_last_gate_reason="";
string g_last_gate_detail="";
datetime g_last_gate_time=0;
string g_news_status="NOT_CHECKED";
string g_next_news_name="";
bool g_entries_paused=false;
bool g_runtime_trading_enabled=false;
bool g_config_blocked=false;
bool g_switch_state_restored=false;
bool g_live_score_valid=false;
bool g_live_structure_ready=false;
bool g_live_prearmed=false;
bool g_prearm_logged=false;
bool g_clear_menu=false;
string g_prefix="";
long g_magic=0;
double g_atr_ratio=0.0;
int g_rendered_panel_mode=-1;
TimeframeBias g_mtf[3];
datetime g_last_mtf_update=0;
ulong g_last_live_render_ms=0;
datetime g_last_audit_snapshot=0;
ulong g_audit_sequence=0;
string g_run_id="";
double g_last_audited_live_score=-DBL_MAX;
double g_pending_reference_stop=0.0;
double g_pending_reference_risk=0.0;
string g_last_export_file="";
const string NMX_EA_NAME="NEXUS MATRIX";
const string NMX_RELEASE="R6.4.1";
const string NMX_VERSION="1.067";
const int NMX_PANEL_WIDTH=468;

color C_BG=C'12,20,32';
color C_BLOCK=C'15,25,40';
color C_BORDER=C'48,75,105';
color C_TEXT=C'151,177,207';
color C_CYAN=C'28,225,209';
color C_BLUE=C'56,156,255';
color C_GREEN=C'41,225,154';
color C_YELLOW=C'255,200,45';
color C_RED=C'255,66,91';
color C_MUTED=C'87,111,137';

double Clamp(const double v,const double lo,const double hi)
  { return MathMax(lo,MathMin(hi,v)); }

bool Positive(const double v)
  { return MathIsValidNumber(v) && v>0.0; }

string BoolText(const bool v)
  { return v ? "true" : "false"; }

string StateKey(const string suffix)
  { return StringFormat("NMX.%I64d.%s.%s.%s",g_magic,_Symbol,EnumToString(g_profile.tf),suffix); }

string FamilyStateKey(const string suffix)
  {
   // Portfolio safeguards are shared by every chart/symbol that belongs to the
   // same account and Nexus Magic family.  Keeping _Symbol in this key made
   // daily equity baselines diverge between charts in a multi-asset deployment.
   return StringFormat("NMX.%I64d.%I64d.FAMILY.%s",AccountInfoInteger(ACCOUNT_LOGIN),InpMagicNumber,suffix);
  }

string PositionStateKey(const PositionInfoNMX &p,const string suffix)
  { return StringFormat("NMX.%I64d.%I64d.%s.POSITION.%I64u.%s",AccountInfoInteger(ACCOUNT_LOGIN),InpMagicNumber,_Symbol,p.ticket,suffix); }

string LegacyPositionStateKey(const PositionInfoNMX &p,const string suffix)
  {
   return StringFormat("NMX.%I64d.%s.%s.P.%I64u.%s",p.magic,_Symbol,
                       EnumToString(p.origin_tf),p.ticket,suffix);
  }

string SwitchStateKey(const string suffix)
  {
   return StringFormat("NMX.%I64d.%I64d.%I64d.%s.TF_SWITCH.%s",AccountInfoInteger(ACCOUNT_LOGIN),
                       InpMagicNumber,ChartID(),_Symbol,suffix);
  }

bool IsNexusMagic(const long magic)
  {
   return magic==InpMagicNumber || magic==InpMagicNumber+1 ||
          magic==InpMagicNumber+5 || magic==InpMagicNumber+30;
  }

string TimeframeShort(const ENUM_TIMEFRAMES tf)
  {
   if(tf==PERIOD_M1) return "M1";
   if(tf==PERIOD_M5) return "M5";
   if(tf==PERIOD_M30) return "M30";
   return EnumToString(tf);
  }

string ProtectionModeText()
  {
   if(InpProtectionMode==PROTECTION_DELAYED) return "STOP ATRASADO";
   if(InpProtectionMode==PROTECTION_NONE) return "SEM STOP INICIAL";
   return "STOP IMEDIATO";
  }

void ObserveAdaptiveSpread(const MqlTick &tick)
  {
   if(!InpUseAdaptiveSpread || !Positive(g_atr) || !Positive(g_symbol.point) ||
      !Positive(tick.bid) || !Positive(tick.ask) || tick.ask<=tick.bid) return;
   ulong now_ms=GetTickCount64();
   if(g_last_spread_sample_ms>0 &&
      now_ms-g_last_spread_sample_ms<(ulong)MathMax(1,InpSpreadSampleSeconds)*1000) return;
   g_last_spread_sample_ms=now_ms;
   int capacity=MathMax(20,InpSpreadLearningWindow);
   if(ArraySize(g_spread_samples_atr)!=capacity)
     {
      ArrayResize(g_spread_samples_atr,capacity);
      ArrayInitialize(g_spread_samples_atr,0.0);
      g_spread_sample_count=0; g_spread_sample_cursor=0;
     }
   double ratio=(tick.ask-tick.bid)/g_atr;
   if(!MathIsValidNumber(ratio) || ratio<=0.0 || ratio>2.0) return;
   g_spread_samples_atr[g_spread_sample_cursor]=ratio;
   g_spread_sample_cursor=(g_spread_sample_cursor+1)%capacity;
   if(g_spread_sample_count<capacity) g_spread_sample_count++;
  }

double SpreadPercentile(const double percentile)
  {
   if(g_spread_sample_count<=0) return 0.0;
   double ordered[]; ArrayResize(ordered,g_spread_sample_count);
   for(int i=0;i<g_spread_sample_count;i++) ordered[i]=g_spread_samples_atr[i];
   ArraySort(ordered);
   double p=Clamp(percentile,1.0,99.0)/100.0;
   int index=(int)MathFloor(p*(g_spread_sample_count-1));
   return ordered[MathMax(0,MathMin(index,g_spread_sample_count-1))];
  }

double EffectiveSpreadATRLimit()
  {
   if(!InpUseAdaptiveSpread)
     {
      g_adaptive_spread_baseline=0.0;
      g_effective_spread_atr_limit=MathMax(0.001,g_profile.max_spread_atr);
      return g_effective_spread_atr_limit;
     }
   int required=MathMax(10,MathMin(InpSpreadMinimumSamples,MathMax(20,InpSpreadLearningWindow)));
   if(g_spread_sample_count<required)
     {
      g_adaptive_spread_baseline=0.0;
      g_effective_spread_atr_limit=Clamp(InpSpreadWarmupATRLimit,
                                         InpSpreadMinimumATRLimit,
                                         InpSpreadMaximumATRLimit);
      return g_effective_spread_atr_limit;
     }
   g_adaptive_spread_baseline=SpreadPercentile(InpSpreadPercentile);
   g_effective_spread_atr_limit=Clamp(g_adaptive_spread_baseline*MathMax(1.0,InpSpreadSafetyMultiplier),
                                      InpSpreadMinimumATRLimit,
                                      InpSpreadMaximumATRLimit);
   return g_effective_spread_atr_limit;
  }

string SpreadLearningText()
  {
   if(!InpUseAdaptiveSpread) return "FIXO";
   int required=MathMax(10,MathMin(InpSpreadMinimumSamples,MathMax(20,InpSpreadLearningWindow)));
   if(g_spread_sample_count<required)
      return StringFormat("APRENDENDO %d/%d",g_spread_sample_count,required);
   return "ADAPTATIVO";
  }

int DelayedStopMinutes(const ENUM_TIMEFRAMES tf)
  {
   if(tf==PERIOD_M1) return MathMax(0,InpDelayedStopM1Minutes);
   if(tf==PERIOD_M5) return MathMax(0,InpDelayedStopM5Minutes);
   if(tf==PERIOD_M30) return MathMax(0,InpDelayedStopM30Minutes);
   return MathMax(0,InpDelayedStopM5Minutes);
  }

bool InitialBrokerStopEnabled()
  { return InpProtectionMode==PROTECTION_IMMEDIATE; }

bool HardRiskEnforcedAtEntry()
  {
   if(InpRiskCapMode==RISK_CAP_PLANNED_STOP) return true;
   if(InpRiskCapMode==RISK_CAP_BROKER_STOP_ONLY)
      return InpProtectionMode==PROTECTION_IMMEDIATE;
   return false;
  }

string RiskCapModeText()
  {
   if(InpRiskCapMode==RISK_CAP_PLANNED_STOP) return "PLANNED_STOP";
   if(InpRiskCapMode==RISK_CAP_BROKER_STOP_ONLY) return "BROKER_STOP_ONLY";
   return "OFF";
  }

ENUM_TIMEFRAMES PositionOriginTimeframe(const long magic,const string comment)
  {
   // R3 compatibility: old positions encoded the timeframe in Magic.
   if(magic==InpMagicNumber+1) return PERIOD_M1;
   if(magic==InpMagicNumber+5) return PERIOD_M5;
   if(magic==InpMagicNumber+30) return PERIOD_M30;
   // R4 uses one stable Magic and records the source profile in the comment.
   if(StringFind(comment,"NMX_M1_")==0) return PERIOD_M1;
   if(StringFind(comment,"NMX_M5_")==0) return PERIOD_M5;
   if(StringFind(comment,"NMX_M30_")==0) return PERIOD_M30;
   return g_profile.tf;
  }

double ReadPositionState(const PositionInfoNMX &p,const string suffix,const double fallback)
  {
   string key=PositionStateKey(p,suffix);
   if(GlobalVariableCheck(key)) return GlobalVariableGet(key);
   string legacy=LegacyPositionStateKey(p,suffix);
   if(GlobalVariableCheck(legacy))
     {
      double value=GlobalVariableGet(legacy);
      GlobalVariableSet(key,value);
      return value;
     }
   return fallback;
  }

bool HasPositionState(const PositionInfoNMX &p,const string suffix)
  {
   return GlobalVariableCheck(PositionStateKey(p,suffix)) ||
          GlobalVariableCheck(LegacyPositionStateKey(p,suffix));
  }

void WritePositionState(const PositionInfoNMX &p,const string suffix,const double value)
  { GlobalVariableSet(PositionStateKey(p,suffix),value); }

void SaveTimeframeSwitchState()
  {
   GlobalVariableSet(SwitchStateKey("TIME"),(double)TimeLocal());
   GlobalVariableSet(SwitchStateKey("RUNTIME"),g_runtime_trading_enabled ? 1.0 : 0.0);
   GlobalVariableSet(SwitchStateKey("PAUSED"),g_entries_paused ? 1.0 : 0.0);
   GlobalVariableSet(SwitchStateKey("FROM_TF"),(double)g_profile.tf);
   GlobalVariablesFlush();
  }

bool RestoreTimeframeSwitchState()
  {
   string time_key=SwitchStateKey("TIME");
   if(!GlobalVariableCheck(time_key)) return false;
   datetime stored=(datetime)(long)GlobalVariableGet(time_key);
   bool fresh=(stored>0 && MathAbs((long)(TimeLocal()-stored))<=30);
   if(fresh)
     {
      string runtime_key=SwitchStateKey("RUNTIME");
      string pause_key=SwitchStateKey("PAUSED");
      g_runtime_trading_enabled=GlobalVariableCheck(runtime_key) && GlobalVariableGet(runtime_key)>0.5;
      g_entries_paused=GlobalVariableCheck(pause_key) && GlobalVariableGet(pause_key)>0.5;
     }
   GlobalVariableDel(time_key);
   GlobalVariableDel(SwitchStateKey("RUNTIME"));
   GlobalVariableDel(SwitchStateKey("PAUSED"));
   GlobalVariableDel(SwitchStateKey("FROM_TF"));
   return fresh;
  }

string AccountModeText()
  {
   ENUM_ACCOUNT_TRADE_MODE m=(ENUM_ACCOUNT_TRADE_MODE)AccountInfoInteger(ACCOUNT_TRADE_MODE);
   if(m==ACCOUNT_TRADE_MODE_DEMO) return "DEMO";
   if(m==ACCOUNT_TRADE_MODE_REAL) return "REAL";
   if(m==ACCOUNT_TRADE_MODE_CONTEST) return "CONTEST";
   return "UNKNOWN";
  }

string SetupText(const ENUM_NMX_SETUP s)
  {
   if(s==NMX_SWEEP_REVERSAL) return "SWEEP REVERSAL";
   if(s==NMX_BREAKOUT_CONTINUATION) return "BREAKOUT CONTINUATION";
   return "NONE";
  }

string DirectionText(const ENUM_NMX_DIRECTION d)
  {
   if(d==DIR_BUY) return "BUY";
   if(d==DIR_SELL) return "SELL";
   return "NONE";
  }

string LevelText(const ENUM_NMX_LEVEL_TYPE t)
  {
   switch(t)
     {
      case LEVEL_PDH: return "PDH"; case LEVEL_PDL: return "PDL";
      case LEVEL_PWH: return "PWH"; case LEVEL_PWL: return "PWL";
      case LEVEL_SESSION_HIGH: return "SESSION HIGH";
      case LEVEL_SESSION_LOW: return "SESSION LOW";
      case LEVEL_SWING_HIGH: return "SWING HIGH";
      case LEVEL_SWING_LOW: return "SWING LOW";
      case LEVEL_EQUAL_HIGHS: return "EQUAL HIGHS";
      case LEVEL_EQUAL_LOWS: return "EQUAL LOWS";
      default: return "NONE";
     }
  }

string RegimeText(const ENUM_NMX_REGIME r)
  {
   switch(r)
     {
      case REGIME_RANGE: return "RANGE"; case REGIME_TREND_UP: return "TREND_UP";
      case REGIME_TREND_DOWN: return "TREND_DOWN"; case REGIME_TRANSITION: return "TRANSITION";
      case REGIME_EVENT_SHOCK: return "EVENT_SHOCK";
      case REGIME_INSUFFICIENT_DATA: return "INSUFFICIENT_DATA";
      default: return "UNKNOWN";
     }
  }

string StateText(const ENUM_NMX_STATE s)
  {
   switch(s)
     {
      case ST_INITIALIZING: return "INICIALIZANDO";
      case ST_WAIT_CONTEXT: return "AGUARDANDO CONTEXTO";
      case ST_WAIT_LEVEL: return "AGUARDANDO NIVEL";
      case ST_WAIT_EVENT: return "AGUARDANDO EVENTO";
      case ST_WAIT_STRUCTURE: return "AGUARDANDO ESTRUTURA";
      case ST_WAIT_RETEST: return "AGUARDANDO RETESTE";
      case ST_SIGNAL_READY: return "SINAL PRONTO";
      case ST_PREFLIGHT: return "PREFLIGHT";
      case ST_ORDER_PENDING: return "ORDEM PENDENTE";
      case ST_IN_POSITION: return "POSICAO ABERTA";
      case ST_COOLDOWN: return "COOLDOWN";
      case ST_BLOCKED: return "BLOQUEADO";
      case ST_PAUSED: return "ENTRADAS PAUSADAS";
     }
   return "DESCONHECIDO";
  }

datetime DayStart(const datetime value)
  {
   MqlDateTime p; if(!TimeToStruct(value,p)) return 0;
   p.hour=0; p.min=0; p.sec=0; return StructToTime(p);
  }

int VolumeDigits(const double step)
  {
   int d=0; double x=step;
   while(d<8 && MathAbs(x-MathRound(x))>1e-8) { x*=10.0; d++; }
   return d;
  }

double NormalizeVolumeDown(const double value)
  {
   if(!g_symbol.valid || !Positive(value)) return 0.0;
   double capped=MathMin(value,g_symbol.volume_max);
   double result=MathFloor((capped+1e-12)/g_symbol.volume_step)*g_symbol.volume_step;
   result=NormalizeDouble(result,VolumeDigits(g_symbol.volume_step));
   if(result<g_symbol.volume_min-1e-12) return 0.0;
   return result;
  }

double NormalizePrice(const double value)
  {
   if(!g_symbol.valid || !Positive(value)) return 0.0;
   return NormalizeDouble(MathRound(value/g_symbol.tick_size)*g_symbol.tick_size,g_symbol.digits);
  }

double NormalizePriceSide(const double value,const bool up)
  {
   if(!g_symbol.valid || !Positive(value)) return 0.0;
   double raw=value/g_symbol.tick_size;
   double ticks=(up ? MathCeil(raw-1e-10) : MathFloor(raw+1e-10));
   return NormalizeDouble(ticks*g_symbol.tick_size,g_symbol.digits);
  }

ENUM_ORDER_TYPE_FILLING FillingMode()
  {
   long flags=SymbolInfoInteger(_Symbol,SYMBOL_FILLING_MODE);
   if((flags&SYMBOL_FILLING_FOK)==SYMBOL_FILLING_FOK) return ORDER_FILLING_FOK;
   if((flags&SYMBOL_FILLING_IOC)==SYMBOL_FILLING_IOC) return ORDER_FILLING_IOC;
   if((ENUM_SYMBOL_TRADE_EXECUTION)SymbolInfoInteger(_Symbol,SYMBOL_TRADE_EXEMODE)!=SYMBOL_TRADE_EXECUTION_MARKET)
      return ORDER_FILLING_RETURN;
   return ORDER_FILLING_FOK;
  }

bool LoadSymbolModel(string &reason)
  {
   ZeroMemory(g_symbol);
   g_symbol.digits=(int)SymbolInfoInteger(_Symbol,SYMBOL_DIGITS);
   g_symbol.point=SymbolInfoDouble(_Symbol,SYMBOL_POINT);
   g_symbol.tick_size=SymbolInfoDouble(_Symbol,SYMBOL_TRADE_TICK_SIZE);
   g_symbol.tick_value=SymbolInfoDouble(_Symbol,SYMBOL_TRADE_TICK_VALUE);
   g_symbol.tick_value_profit=SymbolInfoDouble(_Symbol,SYMBOL_TRADE_TICK_VALUE_PROFIT);
   g_symbol.tick_value_loss=SymbolInfoDouble(_Symbol,SYMBOL_TRADE_TICK_VALUE_LOSS);
   g_symbol.contract_size=SymbolInfoDouble(_Symbol,SYMBOL_TRADE_CONTRACT_SIZE);
   g_symbol.volume_min=SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_MIN);
   g_symbol.volume_max=SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_MAX);
   g_symbol.volume_step=SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_STEP);
   g_symbol.stops_level=SymbolInfoInteger(_Symbol,SYMBOL_TRADE_STOPS_LEVEL);
   g_symbol.freeze_level=SymbolInfoInteger(_Symbol,SYMBOL_TRADE_FREEZE_LEVEL);
   g_symbol.base_currency=SymbolInfoString(_Symbol,SYMBOL_CURRENCY_BASE);
   g_symbol.profit_currency=SymbolInfoString(_Symbol,SYMBOL_CURRENCY_PROFIT);
   g_symbol.margin_currency=SymbolInfoString(_Symbol,SYMBOL_CURRENCY_MARGIN);
   string s=_Symbol; StringToUpper(s);
   if(StringFind(s,"XAU")>=0 || StringFind(s,"GOLD")>=0) g_symbol.asset_class="METAL";
   else if(StringLen(g_symbol.base_currency)==3 && StringLen(g_symbol.profit_currency)==3) g_symbol.asset_class="FOREX";
   else g_symbol.asset_class="CFD";
   g_symbol.valid=(g_symbol.digits>=0 && Positive(g_symbol.point) && Positive(g_symbol.tick_size) &&
                   Positive(g_symbol.volume_min) && Positive(g_symbol.volume_max) && Positive(g_symbol.volume_step));
   if(!g_symbol.valid) { reason="SYMBOL_SPECIFICATION_INVALID"; return false; }
   if(!Positive(g_symbol.tick_value) && !Positive(g_symbol.tick_value_profit) && !Positive(g_symbol.tick_value_loss))
     { reason="SYMBOL_MONEY_MODEL_UNVERIFIED"; return false; }
   reason="SYMBOL_MODEL_READY";
   return true;
  }

bool ConfigureProfile(string &reason)
  {
   ENUM_TIMEFRAMES tf=(InpProfileMode==PROFILE_AUTO ? (ENUM_TIMEFRAMES)_Period : InpManualTimeframe);
   if(tf!=PERIOD_M1 && tf!=PERIOD_M5 && tf!=PERIOD_M30)
     { reason="ONLY_M1_M5_M30_ALLOWED"; return false; }
   g_profile.tf=tf;
   // R4: one stable family Magic. The source timeframe travels separately in
   // the order comment and position metadata, so a chart-period change cannot
   // orphan an open position from trailing/break-even/time-stop management.
   g_magic=InpMagicNumber;
   if(InpProfileMode==PROFILE_MANUAL)
     {
      g_profile.setup_mode=InpManualSetupMode;
      g_profile.entry_mode=InpManualEntryMode;
      g_profile.name="MANUAL";
      g_profile.max_structure_bars=InpMaxStructureBars;
      g_profile.max_retest_bars=InpMaxRetestBars;
      g_profile.max_bars_trade=InpManualMaxBarsInTrade;
      g_profile.minimum_score=InpMinimumQualityScore;
      g_profile.risk_percent=InpRiskPercent;
      g_profile.max_spread_atr=InpMaxSpreadATRRatio;
     }
   else if(tf==PERIOD_M1)
     {
      g_profile.setup_mode=SETUP_REVERSAL; g_profile.entry_mode=ENTRY_CONFIRMATION;
      g_profile.name="M1 TACTICAL"; g_profile.max_structure_bars=3; g_profile.max_retest_bars=0;
      g_profile.max_bars_trade=20; g_profile.minimum_score=72.0;
      g_profile.risk_percent=MathMin(InpRiskPercent,0.15); g_profile.max_spread_atr=MathMin(InpMaxSpreadATRRatio,0.08);
     }
   else if(tf==PERIOD_M5)
     {
      g_profile.setup_mode=SETUP_ADAPTIVE; g_profile.entry_mode=ENTRY_RETEST;
      g_profile.name="M5 ADAPTIVE"; g_profile.max_structure_bars=4; g_profile.max_retest_bars=6;
      g_profile.max_bars_trade=36; g_profile.minimum_score=72.0;
      g_profile.risk_percent=MathMin(InpRiskPercent,0.25); g_profile.max_spread_atr=MathMin(InpMaxSpreadATRRatio,0.06);
     }
   else
     {
      g_profile.setup_mode=SETUP_CONTINUATION; g_profile.entry_mode=ENTRY_RETEST;
      g_profile.name="M30 STRUCTURAL"; g_profile.max_structure_bars=3; g_profile.max_retest_bars=8;
      g_profile.max_bars_trade=24; g_profile.minimum_score=70.0;
      g_profile.risk_percent=MathMin(InpRiskPercent,0.35); g_profile.max_spread_atr=MathMin(InpMaxSpreadATRRatio,0.05);
     }
   reason="PROFILE_READY";
   return true;
  }

int CSVFlags(const bool read=false)
  {
   // CSV telemetry is append-only. FILE_WRITE by itself truncates the file on
   // every event, which was why only the most recent Nexus row remained.
   int flags=FILE_READ|FILE_WRITE|FILE_TXT|FILE_ANSI|FILE_SHARE_READ|FILE_SHARE_WRITE;
   if(InpCSVInCommonFolder) flags|=FILE_COMMON;
   return flags;
  }

string CSVSafeToken(string value)
  {
   StringReplace(value," ","_"); StringReplace(value,"/","_"); StringReplace(value,"\\","_");
   StringReplace(value,":","_"); StringReplace(value,"*","_"); StringReplace(value,"?","_");
   StringReplace(value,"\"","_"); StringReplace(value,"<","_"); StringReplace(value,">","_");
   StringReplace(value,"|","_");
   return value;
  }

string CSVSubjectFile(const string subject,const datetime when=0)
  {
   datetime stamp=(when>0 ? when : TimeTradeServer());
   if(stamp<=0) stamp=TimeLocal();
   string day=TimeToString(stamp,TIME_DATE); StringReplace(day,".","");
   string prefix=(StringLen(InpCSVPrefix)>0 ? InpCSVPrefix : "Nexus_Matrix_R6_4_1");
   return StringFormat("%s_%s_%s_%s_%s.csv",CSVSafeToken(prefix),CSVSafeToken(subject),
                       CSVSafeToken(_Symbol),CSVSafeToken(TimeframeShort(g_profile.tf)),day);
  }

string CSVFolderText()
  { return (InpCSVInCommonFolder ? "Terminal\\Common\\Files" : "MQL5\\Files"); }

string CSVCell(string value)
  {
   bool quote=(StringFind(value,";")>=0 || StringFind(value,"\"")>=0 ||
               StringFind(value,"\r")>=0 || StringFind(value,"\n")>=0);
   StringReplace(value,"\"","\"\""); StringReplace(value,"\r"," "); StringReplace(value,"\n"," ");
   return (quote ? "\""+value+"\"" : value);
  }

void CSVAdd(string &row,const string value)
  {
   if(StringLen(row)>0) row+=";";
   row+=CSVCell(value);
  }

void CSVAddI(string &row,const long value)
  { CSVAdd(row,StringFormat("%I64d",value)); }

void CSVAddU(string &row,const ulong value)
  { CSVAdd(row,StringFormat("%I64u",value)); }

void CSVAddD(string &row,const double value,const int digits=6)
  { CSVAdd(row,DoubleToString(value,digits)); }

bool CSVAppendLine(const string file_name,const string header,const string row,const string subject)
  {
   ResetLastError();
   int h=FileOpen(file_name,CSVFlags(false));
   if(h==INVALID_HANDLE)
     {
      PrintFormat("NMX|CSV_OPEN_FAILED|subject=%s|file=%s|folder=%s|error=%d",
                  subject,file_name,CSVFolderText(),GetLastError());
      return false;
     }
   bool empty=(FileSize(h)==0); FileSeek(h,0,SEEK_END);
   if(empty) FileWriteString(h,header+"\r\n");
   uint written=FileWriteString(h,row+"\r\n");
   FileFlush(h); FileClose(h);
   if(written==0)
     {
      PrintFormat("NMX|CSV_WRITE_FAILED|subject=%s|file=%s|folder=%s|error=%d",
                  subject,file_name,CSVFolderText(),GetLastError());
      return false;
     }
   return true;
  }

bool CSVEnsureFile(const string file_name,const string header,const string subject)
  {
   ResetLastError();
   int h=FileOpen(file_name,CSVFlags(false));
   if(h==INVALID_HANDLE)
     {
      PrintFormat("NMX|CSV_OPEN_FAILED|subject=%s|file=%s|folder=%s|error=%d",
                  subject,file_name,CSVFolderText(),GetLastError());
      return false;
     }
   if(FileSize(h)==0) FileWriteString(h,header+"\r\n");
   FileFlush(h); FileClose(h);
   return true;
  }

string AuditCSVHeader()
  {
   return "ea_name;release;version;sequence;run_id;server_time;local_time;tick_ms;magic;account_mode;chart_id;symbol;asset_class;timeframe;profile;state;event;reason;detail;blocking_gate;last_event;last_event_reason;last_action;last_action_result;runtime_trading_enabled;entries_paused;config_blocked;config_detail;protection_mode;risk_cap_mode;hard_risk_enforced_at_entry;delayed_stop_minutes;candidate_valid;setup;direction;candidate_event_time;candidate_age_bars;score_live;score_closed;minimum_score;signal_anchor;micro_break;liquidity_type;liquidity_price;bid;ask;spread_points;spread_atr;atr;regime;regime_er;regime_move_atr;mtf_m1;mtf_m1_er;mtf_m5;mtf_m5_er;mtf_m30;mtf_m30_er;news_status;news_name;news_time;balance;equity;daily_net;daily_realized_profit;daily_realized_loss;account_daily_loss_percent;account_peak_drawdown_percent;trades;wins;losses;position_ticket;position_origin_tf;position_type;position_volume;position_open;position_sl;position_tp;position_profit_gross;position_swap;position_net_estimate;position_mfe_estimate;position_mae_estimate;position_duration_seconds;trailing_activation_remaining;negative_since;negative_elapsed_seconds;trailing_active";
  }

string CandleCSVHeader()
  {
   return "ea_name;release;version;run_id;server_time;local_time;bar_time;bar_close_time;symbol;asset_class;timeframe;profile;magic;account_mode;open;high;low;close;tick_volume;real_volume;bar_spread_points;market_bid;market_ask;market_spread_points;market_spread_atr;atr;atr_ratio;vwap;regime;regime_er;regime_move_atr;mtf_m1;mtf_m1_er;mtf_m5;mtf_m5_er;mtf_m30;mtf_m30_er;mtf_alignment;nearest_level;state;reason;blocking_gate;last_event;last_event_reason;runtime_trading_enabled;entries_paused;config_blocked;config_detail;candidate_valid;setup;direction;candidate_event_time;candidate_age_bars;candidate_level_type;candidate_level_price;candidate_signal_anchor;candidate_micro_break;score_live;score_closed;minimum_score;live_structure_ready;live_projected_pass;news_status;news_name;news_time;protection_mode;risk_cap_mode;delayed_stop_minutes;position_ticket;position_origin_tf;position_type;position_volume;position_open;position_sl;position_tp;position_profit_gross;position_swap;position_net_estimate;position_mfe_estimate;position_mae_estimate;position_duration_seconds;trailing_activation_remaining;negative_since;negative_elapsed_seconds;trailing_active;balance;equity;daily_net;daily_realized_profit;daily_realized_loss;daily_gross;daily_costs;account_daily_loss_percent;account_peak_drawdown_percent;daily_trades;daily_wins;daily_losses;daily_breakeven;daily_blocked;daily_block_reason";
  }

void WriteAuditRow(const string event_name,const string clean)
  {
   if(!InpEnableAuditCSV) return;
   string file_name=CSVSubjectFile("Audit");
   string header=AuditCSVHeader();

   MqlTick tick; ZeroMemory(tick); SymbolInfoTick(_Symbol,tick);
   double spread_points=(Positive(g_symbol.point) ? (tick.ask-tick.bid)/g_symbol.point : 0.0);
   double spread_atr=(Positive(g_atr) ? (tick.ask-tick.bid)/g_atr : 0.0);
   PositionInfoNMX p; bool have_position=CurrentPosition(p);
   datetime negative_since=0; long negative_elapsed=0; bool trailing_active=false;
   if(have_position)
     {
      negative_since=(datetime)(long)ReadPositionState(p,"NEGATIVE_SINCE",0.0);
      if(negative_since>0) negative_elapsed=MathMax(0,(long)(TimeTradeServer()-negative_since));
      trailing_active=ReadPositionState(p,"TRAIL",0.0)>0.5;
     }
   g_audit_sequence++;
   string row="";
   CSVAdd(row,NMX_EA_NAME); CSVAdd(row,NMX_RELEASE); CSVAdd(row,NMX_VERSION);
   CSVAddU(row,g_audit_sequence); CSVAdd(row,g_run_id);
   CSVAdd(row,TimeToString(TimeTradeServer(),TIME_DATE|TIME_SECONDS));
   CSVAdd(row,TimeToString(TimeLocal(),TIME_DATE|TIME_SECONDS)); CSVAddU(row,GetTickCount64());
   CSVAddI(row,g_magic); CSVAdd(row,AccountModeText()); CSVAddI(row,ChartID());
   CSVAdd(row,_Symbol); CSVAdd(row,g_symbol.asset_class); CSVAdd(row,TimeframeShort(g_profile.tf)); CSVAdd(row,g_profile.name);
   CSVAdd(row,StateText(g_state)); CSVAdd(row,event_name); CSVAdd(row,g_reason); CSVAdd(row,clean);
   CSVAdd(row,g_blocking_gate); CSVAdd(row,g_last_event); CSVAdd(row,g_last_event_reason);
   CSVAdd(row,g_last_action); CSVAdd(row,g_last_action_result);
   CSVAdd(row,BoolText(g_runtime_trading_enabled)); CSVAdd(row,BoolText(g_entries_paused));
   CSVAdd(row,BoolText(g_config_blocked)); CSVAdd(row,g_config_detail);
   CSVAdd(row,ProtectionModeText()); CSVAdd(row,RiskCapModeText()); CSVAdd(row,BoolText(HardRiskEnforcedAtEntry())); CSVAddI(row,DelayedStopMinutes(g_profile.tf));
   CSVAdd(row,BoolText(g_candidate.valid)); CSVAdd(row,g_candidate.valid ? SetupText(g_candidate.setup) : "NONE");
   CSVAdd(row,g_candidate.valid ? DirectionText(g_candidate.direction) : "NONE");
   CSVAdd(row,g_candidate.valid ? TimeToString(g_candidate.event_time,TIME_DATE|TIME_SECONDS) : "");
   CSVAddI(row,CandidateAgeBars());
   CSVAddD(row,g_live_score_valid ? g_live_score : 0.0,2); CSVAddD(row,g_candidate.valid ? g_candidate.score : 0.0,2);
   CSVAddD(row,g_profile.minimum_score,2); CSVAddD(row,g_candidate.valid ? g_candidate.signal_anchor : 0.0,g_symbol.digits);
   CSVAddD(row,g_candidate.valid ? g_candidate.micro_break : 0.0,g_symbol.digits);
   CSVAdd(row,g_candidate.valid ? LevelText(g_candidate.level.type) : "NONE");
   CSVAddD(row,g_candidate.valid ? g_candidate.level.price : 0.0,g_symbol.digits);
   CSVAddD(row,tick.bid,g_symbol.digits); CSVAddD(row,tick.ask,g_symbol.digits);
   CSVAddD(row,spread_points,2); CSVAddD(row,spread_atr,6); CSVAddD(row,g_atr,g_symbol.digits);
   CSVAdd(row,RegimeText(g_regime)); CSVAddD(row,g_regime_efficiency,6); CSVAddD(row,g_regime_move_atr,6);
   CSVAdd(row,BiasText(0)); CSVAddD(row,g_mtf[0].efficiency,6); CSVAdd(row,BiasText(1)); CSVAddD(row,g_mtf[1].efficiency,6);
   CSVAdd(row,BiasText(2)); CSVAddD(row,g_mtf[2].efficiency,6);
   CSVAdd(row,g_news_status); CSVAdd(row,g_next_news_name);
   CSVAdd(row,g_next_news_time>0 ? TimeToString(g_next_news_time,TIME_DATE|TIME_SECONDS) : "");
   CSVAddD(row,AccountInfoDouble(ACCOUNT_BALANCE),2); CSVAddD(row,AccountInfoDouble(ACCOUNT_EQUITY),2);
   CSVAddD(row,g_stats.net,2); CSVAddD(row,g_stats.realized_profit,2); CSVAddD(row,g_stats.realized_loss,2);
   CSVAddD(row,g_stats.daily_loss_percent,4); CSVAddD(row,g_stats.drawdown_percent,4);
   CSVAddI(row,g_stats.trades); CSVAddI(row,g_stats.wins); CSVAddI(row,g_stats.losses);
   CSVAddU(row,have_position ? p.ticket : 0); CSVAdd(row,have_position ? TimeframeShort(p.origin_tf) : "");
   CSVAdd(row,have_position ? EnumToString(p.type) : ""); CSVAddD(row,have_position ? p.volume : 0.0,4);
   CSVAddD(row,have_position ? p.open_price : 0.0,g_symbol.digits); CSVAddD(row,have_position ? p.stop : 0.0,g_symbol.digits);
   CSVAddD(row,have_position ? p.target : 0.0,g_symbol.digits); CSVAddD(row,have_position ? p.profit : 0.0,2);
   double position_net=(have_position ? p.profit+p.swap : 0.0);
   CSVAddD(row,have_position ? p.swap : 0.0,2); CSVAddD(row,position_net,2);
   CSVAddD(row,have_position ? ReadPositionState(p,"PEAK",position_net) : 0.0,2);
   CSVAddD(row,have_position ? ReadPositionState(p,"TROUGH",position_net) : 0.0,2);
   CSVAddI(row,have_position ? MathMax(0,(long)(TimeTradeServer()-p.open_time)) : 0);
   CSVAddD(row,have_position && InpUseTrailing && InpTrailingMode==TRAIL_MONEY && !trailing_active ?
           MathMax(0.0,InpTrailingActivationMoney-position_net) : 0.0,2);
   CSVAdd(row,negative_since>0 ? TimeToString(negative_since,TIME_DATE|TIME_SECONDS) : "");
   CSVAddI(row,negative_elapsed); CSVAdd(row,BoolText(trailing_active));
   CSVAppendLine(file_name,header,row,"Audit");
  }

void WriteClosedCandleCSV()
  {
   if(!InpEnableCSV || !InpEnableCandleCSV || ArraySize(g_rates)<2 || g_rates[1].time<=0) return;
   string last_key=StringFormat("NMXCSV_%I64d_%s_%s",g_magic,CSVSafeToken(_Symbol),TimeframeShort(g_profile.tf));
   datetime last_time=(GlobalVariableCheck(last_key) ? (datetime)(long)GlobalVariableGet(last_key) : 0);
   if(last_time>=g_rates[1].time) return;
   int oldest_missing=1;
   if(last_time>0)
     {
      oldest_missing=0;
      for(int i=1;i<ArraySize(g_rates);i++)
        {
         if(g_rates[i].time<=last_time) break;
         oldest_missing=i;
        }
      if(oldest_missing<=0) return;
     }

   // Write oldest to newest.  This repairs candle gaps after terminal/EA
   // downtime using the loaded closed-bar history, without duplicating rows.
   for(int shift=oldest_missing;shift>=1;shift--)
     {
   MqlRates bar=g_rates[shift];
   string file_name=CSVSubjectFile("Candles",bar.time);
   string header=CandleCSVHeader();
   MqlTick tick; ZeroMemory(tick); SymbolInfoTick(_Symbol,tick);
   double spread_points=(Positive(g_symbol.point) ? (tick.ask-tick.bid)/g_symbol.point : 0.0);
   double spread_atr=(Positive(g_atr) ? (tick.ask-tick.bid)/g_atr : 0.0);
   PositionInfoNMX p; bool have_position=CurrentPosition(p);
   datetime negative_since=0; long negative_elapsed=0; bool trailing_active=false;
   if(have_position)
     {
      negative_since=(datetime)(long)ReadPositionState(p,"NEGATIVE_SINCE",0.0);
      if(negative_since>0) negative_elapsed=MathMax(0,(long)(TimeTradeServer()-negative_since));
      trailing_active=ReadPositionState(p,"TRAIL",0.0)>0.5;
     }
   string row="";
   CSVAdd(row,NMX_EA_NAME); CSVAdd(row,NMX_RELEASE); CSVAdd(row,NMX_VERSION); CSVAdd(row,g_run_id);
   CSVAdd(row,TimeToString(TimeTradeServer(),TIME_DATE|TIME_SECONDS)); CSVAdd(row,TimeToString(TimeLocal(),TIME_DATE|TIME_SECONDS));
   CSVAdd(row,TimeToString(bar.time,TIME_DATE|TIME_SECONDS));
   CSVAdd(row,TimeToString(bar.time+PeriodSeconds(g_profile.tf),TIME_DATE|TIME_SECONDS));
   CSVAdd(row,_Symbol); CSVAdd(row,g_symbol.asset_class); CSVAdd(row,TimeframeShort(g_profile.tf)); CSVAdd(row,g_profile.name);
   CSVAddI(row,g_magic); CSVAdd(row,AccountModeText());
   CSVAddD(row,bar.open,g_symbol.digits); CSVAddD(row,bar.high,g_symbol.digits); CSVAddD(row,bar.low,g_symbol.digits); CSVAddD(row,bar.close,g_symbol.digits);
   CSVAddI(row,bar.tick_volume); CSVAddI(row,bar.real_volume); CSVAddI(row,bar.spread);
   CSVAddD(row,tick.bid,g_symbol.digits); CSVAddD(row,tick.ask,g_symbol.digits); CSVAddD(row,spread_points,2); CSVAddD(row,spread_atr,6);
   CSVAddD(row,g_atr,g_symbol.digits); CSVAddD(row,g_atr_ratio,6); CSVAddD(row,g_vwap,g_symbol.digits);
   CSVAdd(row,RegimeText(g_regime)); CSVAddD(row,g_regime_efficiency,6); CSVAddD(row,g_regime_move_atr,6);
   CSVAdd(row,BiasText(0)); CSVAddD(row,g_mtf[0].efficiency,6); CSVAdd(row,BiasText(1)); CSVAddD(row,g_mtf[1].efficiency,6);
   CSVAdd(row,BiasText(2)); CSVAddD(row,g_mtf[2].efficiency,6); CSVAdd(row,MTFAlignmentText());
   CSVAdd(row,NearestLevelText()); CSVAdd(row,StateText(g_state)); CSVAdd(row,g_reason);
   CSVAdd(row,g_blocking_gate); CSVAdd(row,g_last_event); CSVAdd(row,g_last_event_reason);
   CSVAdd(row,BoolText(g_runtime_trading_enabled)); CSVAdd(row,BoolText(g_entries_paused)); CSVAdd(row,BoolText(g_config_blocked)); CSVAdd(row,g_config_detail);
   CSVAdd(row,BoolText(g_candidate.valid)); CSVAdd(row,g_candidate.valid ? SetupText(g_candidate.setup) : "NONE");
   CSVAdd(row,g_candidate.valid ? DirectionText(g_candidate.direction) : "NONE");
   CSVAdd(row,g_candidate.valid ? TimeToString(g_candidate.event_time,TIME_DATE|TIME_SECONDS) : "");
   CSVAddI(row,CandidateAgeBars()); CSVAdd(row,g_candidate.valid ? LevelText(g_candidate.level.type) : "NONE");
   CSVAddD(row,g_candidate.valid ? g_candidate.level.price : 0.0,g_symbol.digits);
   CSVAddD(row,g_candidate.valid ? g_candidate.signal_anchor : 0.0,g_symbol.digits);
   CSVAddD(row,g_candidate.valid ? g_candidate.micro_break : 0.0,g_symbol.digits);
   CSVAddD(row,g_live_score_valid ? g_live_score : 0.0,2); CSVAddD(row,g_candidate.valid ? g_candidate.score : 0.0,2); CSVAddD(row,g_profile.minimum_score,2);
   CSVAdd(row,BoolText(g_live_structure_ready)); CSVAdd(row,BoolText(g_live_prearmed));
   CSVAdd(row,g_news_status); CSVAdd(row,g_next_news_name); CSVAdd(row,g_next_news_time>0 ? TimeToString(g_next_news_time,TIME_DATE|TIME_SECONDS) : "");
   CSVAdd(row,ProtectionModeText()); CSVAdd(row,RiskCapModeText()); CSVAddI(row,DelayedStopMinutes(g_profile.tf));
   CSVAddU(row,have_position ? p.ticket : 0); CSVAdd(row,have_position ? TimeframeShort(p.origin_tf) : "");
   CSVAdd(row,have_position ? EnumToString(p.type) : ""); CSVAddD(row,have_position ? p.volume : 0.0,4);
   CSVAddD(row,have_position ? p.open_price : 0.0,g_symbol.digits); CSVAddD(row,have_position ? p.stop : 0.0,g_symbol.digits);
   CSVAddD(row,have_position ? p.target : 0.0,g_symbol.digits); CSVAddD(row,have_position ? p.profit : 0.0,2);
   double position_net=(have_position ? p.profit+p.swap : 0.0);
   CSVAddD(row,have_position ? p.swap : 0.0,2); CSVAddD(row,position_net,2);
   CSVAddD(row,have_position ? ReadPositionState(p,"PEAK",position_net) : 0.0,2);
   CSVAddD(row,have_position ? ReadPositionState(p,"TROUGH",position_net) : 0.0,2);
   CSVAddI(row,have_position ? MathMax(0,(long)(TimeTradeServer()-p.open_time)) : 0);
   CSVAddD(row,have_position && InpUseTrailing && InpTrailingMode==TRAIL_MONEY && !trailing_active ?
           MathMax(0.0,InpTrailingActivationMoney-position_net) : 0.0,2);
   CSVAdd(row,negative_since>0 ? TimeToString(negative_since,TIME_DATE|TIME_SECONDS) : ""); CSVAddI(row,negative_elapsed); CSVAdd(row,BoolText(trailing_active));
   CSVAddD(row,AccountInfoDouble(ACCOUNT_BALANCE),2); CSVAddD(row,AccountInfoDouble(ACCOUNT_EQUITY),2);
   CSVAddD(row,g_stats.net,2); CSVAddD(row,g_stats.realized_profit,2); CSVAddD(row,g_stats.realized_loss,2);
   CSVAddD(row,g_stats.gross,2); CSVAddD(row,g_stats.costs,2);
   CSVAddD(row,g_stats.daily_loss_percent,4); CSVAddD(row,g_stats.drawdown_percent,4);
   CSVAddI(row,g_stats.trades); CSVAddI(row,g_stats.wins); CSVAddI(row,g_stats.losses); CSVAddI(row,g_stats.breakeven);
   CSVAdd(row,BoolText(g_stats.blocked)); CSVAdd(row,g_stats.reason);
   if(CSVAppendLine(file_name,header,row,"Candles")) GlobalVariableSet(last_key,(double)bar.time);
     }
  }

void LogEvent(const string event_name,const string detail)
  {
   string clean=detail; StringReplace(clean,";","|"); StringReplace(clean,"\r"," "); StringReplace(clean,"\n"," ");
   g_last_event=event_name;
   g_last_event_reason=clean;
   if(InpVerboseJournal) PrintFormat("NMX|%s|%s|%s|%s",event_name,_Symbol,EnumToString(g_profile.tf),clean);
   WriteAuditRow(event_name,clean);
  }

bool LoadRatesAndATR()
  {
   ArraySetAsSeries(g_rates,true);
   int need=MathMax(InpBarsToLoad,InpMinimumHistoryBars+50);
   int copied=CopyRates(_Symbol,g_profile.tf,0,need,g_rates);
   if(copied<InpMinimumHistoryBars) { g_reason="INSUFFICIENT_HISTORY"; return false; }
   if(g_atr_handle==INVALID_HANDLE) return false;
   double values[]; ArraySetAsSeries(values,true);
   if(CopyBuffer(g_atr_handle,0,0,3,values)<3 || !Positive(values[1]))
     { g_reason="ATR_UNAVAILABLE"; return false; }
   g_atr=values[1];
   return true;
  }

bool IsNewBar()
  {
   datetime current=iTime(_Symbol,g_profile.tf,0);
   if(current<=0) return false;
   if(g_last_bar==0) { g_last_bar=current; return false; }
   if(current==g_last_bar) return false;
   g_last_bar=current;
   return true;
  }

double BarOverlap(const int shift)
  {
   if(shift+1>=ArraySize(g_rates)) return 1.0;
   double range=g_rates[shift].high-g_rates[shift].low;
   if(!Positive(range)) return 1.0;
   double overlap=MathMax(0.0,MathMin(g_rates[shift].high,g_rates[shift+1].high)-
                                        MathMax(g_rates[shift].low,g_rates[shift+1].low));
   return Clamp(overlap/range,0.0,1.0);
  }

double RelativeTickVolume(const int shift)
  {
   int end=MathMin(ArraySize(g_rates)-1,shift+InpRelativeVolumeLookback);
   double total=0.0; int count=0;
   for(int i=shift+1;i<=end;i++) { if(g_rates[i].tick_volume>0) { total+=(double)g_rates[i].tick_volume; count++; } }
   if(count==0) return 0.0;
   return (double)g_rates[shift].tick_volume/(total/count);
  }

bool CalculateFlow(const int shift,FlowSnapshot &f)
  {
   ZeroMemory(f);
   if(shift<1 || shift+2>=ArraySize(g_rates) || !Positive(g_atr)) return false;
   MqlRates b=g_rates[shift];
   f.range=b.high-b.low;
   if(!Positive(f.range)) return false;
   f.body_ratio=MathAbs(b.close-b.open)/f.range;
   f.upper_wick=(b.high-MathMax(b.open,b.close))/f.range;
   f.lower_wick=(MathMin(b.open,b.close)-b.low)/f.range;
   f.clv=(b.close-b.low)/f.range;
   f.range_atr=f.range/g_atr;
   f.overlap=BarOverlap(shift);
   f.relative_volume=RelativeTickVolume(shift);
   double net=MathAbs(b.close-g_rates[shift+2].close);
   double path=MathAbs(g_rates[shift].close-g_rates[shift+1].close)+
               MathAbs(g_rates[shift+1].close-g_rates[shift+2].close);
   f.efficiency=(path>0.0 ? Clamp(net/path,0.0,1.0) : 0.0);
   f.direction=(b.close>b.open ? 1 : (b.close<b.open ? -1 : 0));
   f.valid=true;
   return true;
  }

bool CalculateLiveFlow(FlowSnapshot &f,MqlRates &live_bar)
  {
   ZeroMemory(f); ZeroMemory(live_bar);
   if(ArraySize(g_rates)<InpRelativeVolumeLookback+3 || !Positive(g_atr)) return false;
   MqlRates current[]; ArraySetAsSeries(current,true);
   if(CopyRates(_Symbol,g_profile.tf,0,1,current)!=1) return false;
   live_bar=current[0];
   f.range=live_bar.high-live_bar.low;
   if(!Positive(f.range)) return false;
   f.body_ratio=MathAbs(live_bar.close-live_bar.open)/f.range;
   f.upper_wick=(live_bar.high-MathMax(live_bar.open,live_bar.close))/f.range;
   f.lower_wick=(MathMin(live_bar.open,live_bar.close)-live_bar.low)/f.range;
   f.clv=(live_bar.close-live_bar.low)/f.range;
   f.range_atr=f.range/g_atr;
   double overlap=MathMax(0.0,MathMin(live_bar.high,g_rates[1].high)-
                                MathMax(live_bar.low,g_rates[1].low));
   f.overlap=Clamp(overlap/f.range,0.0,1.0);
   double average_volume=0.0; int volume_count=0;
   int end=MathMin(ArraySize(g_rates)-1,InpRelativeVolumeLookback);
   for(int i=1;i<=end;i++)
     {
      if(g_rates[i].tick_volume<=0) continue;
      average_volume+=(double)g_rates[i].tick_volume; volume_count++;
     }
   f.relative_volume=(volume_count>0 ? (double)live_bar.tick_volume/(average_volume/volume_count) : 0.0);
   double net=MathAbs(live_bar.close-g_rates[2].close);
   double path=MathAbs(live_bar.close-g_rates[1].close)+MathAbs(g_rates[1].close-g_rates[2].close);
   f.efficiency=(path>0.0 ? Clamp(net/path,0.0,1.0) : 0.0);
   f.direction=(live_bar.close>live_bar.open ? 1 : (live_bar.close<live_bar.open ? -1 : 0));
   f.valid=true;
   return true;
  }

bool DirectionalDisplacement(const FlowSnapshot &f,const ENUM_NMX_DIRECTION d)
  {
   if(!f.valid) return false;
   bool direction=(d==DIR_BUY ? f.direction>0 && f.clv>=InpBuyCLVMin : f.direction<0 && f.clv<=InpSellCLVMax);
   return direction && f.range_atr>=InpMinDisplacementRangeATR &&
          f.body_ratio>=InpMinDisplacementBody && f.overlap<=InpMaxDisplacementOverlap;
  }

double DisplacementQuality(const FlowSnapshot &f,const ENUM_NMX_DIRECTION d)
  {
   if(!f.valid) return 0.0;
   double close_quality=(d==DIR_BUY ? f.clv : 1.0-f.clv)*100.0;
   double body=Clamp(f.body_ratio/MathMax(InpMinDisplacementBody,0.01)*70.0,0.0,100.0);
   double expansion=Clamp(f.range_atr/MathMax(InpMinDisplacementRangeATR,0.01)*65.0,0.0,100.0);
   double overlap=(1.0-f.overlap)*100.0;
   return Clamp(0.30*close_quality+0.25*body+0.25*expansion+0.20*overlap,0.0,100.0);
  }

bool CalculateVWAP(const int shift,double &vwap)
  {
   vwap=0.0; if(shift<1 || shift>=ArraySize(g_rates)) return false;
   datetime start=DayStart(g_rates[shift].time);
   double weighted=0.0,volume=0.0;
   for(int i=shift;i<ArraySize(g_rates);i++)
     {
      if(g_rates[i].time<start) break;
      double v=(double)g_rates[i].tick_volume;
      if(v<=0.0) continue;
      weighted+=(g_rates[i].high+g_rates[i].low+g_rates[i].close)/3.0*v;
      volume+=v;
     }
   if(volume<=0.0) return false;
   vwap=weighted/volume;
   return Positive(vwap);
  }

void CalculateRegime()
  {
   if(ArraySize(g_rates)<InpRegimeLookback+5 || !Positive(g_atr))
     { g_regime=REGIME_INSUFFICIENT_DATA; return; }
   int n=MathMax(5,InpRegimeLookback);
   double path=0.0;
   for(int i=1;i<n;i++) path+=MathAbs(g_rates[i].close-g_rates[i+1].close);
   double net=g_rates[1].close-g_rates[n].close;
   g_regime_efficiency=(path>0.0 ? MathAbs(net)/path : 0.0);
   g_regime_move_atr=MathAbs(net)/g_atr;
   int reference=MathMin(ArraySize(g_rates)-2,MathMax(20,InpRegimeLookback*3));
   double average_range=0.0;
   for(int i=2;i<=reference;i++) average_range+=g_rates[i].high-g_rates[i].low;
   average_range=(reference>1 ? average_range/(reference-1) : 0.0);
   g_atr_ratio=(Positive(average_range) ? g_atr/average_range : 0.0);
   FlowSnapshot recent;
   if(CalculateFlow(1,recent) && recent.range_atr>=InpEventShockATR)
     { g_regime=REGIME_EVENT_SHOCK; return; }
   if(g_regime_efficiency>=InpTrendEfficiencyMin && g_regime_move_atr>=InpTrendMoveATRMin)
      g_regime=(net>0.0 ? REGIME_TREND_UP : REGIME_TREND_DOWN);
   else if(g_regime_efficiency<=InpRangeEfficiencyMax) g_regime=REGIME_RANGE;
   else g_regime=REGIME_TRANSITION;
  }

bool CalculateTimeframeBias(const ENUM_TIMEFRAMES timeframe,TimeframeBias &bias)
  {
   ZeroMemory(bias);
   bias.timeframe=timeframe;
   bias.reason="INSUFFICIENT_DATA";
   int need=MathMax(InpRegimeLookback+2,InpATRPeriod+2);
   MqlRates rates[]; ArraySetAsSeries(rates,true);
   int copied=CopyRates(_Symbol,timeframe,1,need,rates);
   if(copied<MathMax(8,MathMax(InpRegimeLookback,InpATRPeriod)+1)) return false;

   int atr_count=MathMin(InpATRPeriod,copied-1);
   double atr_sum=0.0;
   for(int i=0;i<atr_count;i++)
     {
      double previous_close=rates[i+1].close;
      double true_range=MathMax(rates[i].high-rates[i].low,
                                MathMax(MathAbs(rates[i].high-previous_close),MathAbs(rates[i].low-previous_close)));
      atr_sum+=true_range;
     }
   bias.atr=(atr_count>0 ? atr_sum/atr_count : 0.0);
   if(!Positive(bias.atr)) { bias.reason="ATR_UNAVAILABLE"; return false; }

   int n=MathMin(InpRegimeLookback,copied-1);
   double path=0.0;
   for(int i=0;i<n-1;i++) path+=MathAbs(rates[i].close-rates[i+1].close);
   double net=rates[0].close-rates[n-1].close;
   bias.efficiency=(path>0.0 ? MathAbs(net)/path : 0.0);
   bias.move_atr=MathAbs(net)/bias.atr;
   bias.closed_bar_time=rates[0].time;
   bias.direction=(net>0.0 ? DIR_BUY : (net<0.0 ? DIR_SELL : DIR_NONE));
   bias.confirmed=false;

   if(bias.efficiency>=InpTrendEfficiencyMin && bias.move_atr>=InpTrendMoveATRMin)
     {
      bias.regime=(bias.direction==DIR_BUY ? REGIME_TREND_UP : REGIME_TREND_DOWN);
      bias.confirmed=true;
      bias.reason="CONFIRMED_TREND";
     }
   else if(bias.efficiency<=InpRangeEfficiencyMax)
     {
      bias.regime=REGIME_RANGE;
      bias.direction=DIR_NONE;
      bias.reason="RANGE";
     }
   else
     {
      bias.regime=REGIME_TRANSITION;
      bias.reason="TRANSITIONAL_BIAS";
     }
   bias.valid=true;
   return true;
  }

void UpdateMTFContext()
  {
   CalculateTimeframeBias(PERIOD_M1,g_mtf[0]);
   CalculateTimeframeBias(PERIOD_M5,g_mtf[1]);
   CalculateTimeframeBias(PERIOD_M30,g_mtf[2]);
   g_last_mtf_update=TimeTradeServer();
  }

bool FullMTFAligned(const ENUM_NMX_DIRECTION direction)
  {
   if(direction==DIR_NONE) return false;
   for(int i=0;i<3;i++)
      if(!g_mtf[i].valid || !g_mtf[i].confirmed || g_mtf[i].direction!=direction) return false;
   return true;
  }

ENUM_NMX_DIRECTION MTFConsensusDirection(int &aligned)
  {
   int buys=0,sells=0;
   for(int i=0;i<3;i++)
     {
      if(!g_mtf[i].valid || !g_mtf[i].confirmed) continue;
      if(g_mtf[i].direction==DIR_BUY) buys++;
      else if(g_mtf[i].direction==DIR_SELL) sells++;
     }
   aligned=MathMax(buys,sells);
   if(buys>=2 && buys>sells) return DIR_BUY;
   if(sells>=2 && sells>buys) return DIR_SELL;
   return DIR_NONE;
  }

bool IsPivotHigh(const int shift,const int strength)
  {
   if(shift-strength<1 || shift+strength>=ArraySize(g_rates)) return false;
   double p=g_rates[shift].high;
   for(int i=1;i<=strength;i++) if(g_rates[shift-i].high>=p || g_rates[shift+i].high>p) return false;
   return true;
  }

bool IsPivotLow(const int shift,const int strength)
  {
   if(shift-strength<1 || shift+strength>=ArraySize(g_rates)) return false;
   double p=g_rates[shift].low;
   for(int i=1;i<=strength;i++) if(g_rates[shift-i].low<=p || g_rates[shift+i].low<p) return false;
   return true;
  }

int CountLevelTests(const double price,const int side,const int oldest)
  {
   int tests=0; double tolerance=InpEqualToleranceATR*g_atr;
   for(int i=2;i<=oldest && i<ArraySize(g_rates);i++)
     {
      double v=(side>0 ? g_rates[i].high : g_rates[i].low);
      if(MathAbs(v-price)<=tolerance) tests++;
     }
   return tests;
  }

void AddLevel(const ENUM_NMX_LEVEL_TYPE type,const int side,const double price,const int age,const datetime source,const double base_quality)
  {
   if(!Positive(price) || !Positive(g_atr)) return;
   for(int i=0;i<ArraySize(g_levels);i++)
     {
      if(g_levels[i].side==side && MathAbs(g_levels[i].price-price)<=InpMergeToleranceATR*g_atr)
        {
         g_levels[i].price=(g_levels[i].price*g_levels[i].confluences+price)/(g_levels[i].confluences+1);
         g_levels[i].confluences++;
         g_levels[i].quality=Clamp(MathMax(g_levels[i].quality,base_quality)+7.0,0.0,100.0);
         return;
        }
     }
   int n=ArraySize(g_levels); ArrayResize(g_levels,n+1);
   g_levels[n].valid=true; g_levels[n].type=type; g_levels[n].side=side;
   g_levels[n].price=price; g_levels[n].age=age; g_levels[n].source_time=source;
   g_levels[n].tests=CountLevelTests(price,side,MathMin(age,InpLevelLookback));
   g_levels[n].confluences=1;
   g_levels[n].quality=Clamp(base_quality+MathMin(g_levels[n].tests,3)*5.0,0.0,100.0);
  }

bool PreviousPeriod(const ENUM_TIMEFRAMES tf,MqlRates &bar)
  {
   MqlRates one[]; ArraySetAsSeries(one,true);
   if(CopyRates(_Symbol,tf,1,1,one)!=1) return false;
   bar=one[0]; return bar.time>0 && Positive(bar.high) && Positive(bar.low);
  }

void AddPeriodLevels()
  {
   MqlRates d,w;
   if(PreviousPeriod(PERIOD_D1,d))
     {
      AddLevel(LEVEL_PDH,1,d.high,MathMax(2,iBarShift(_Symbol,g_profile.tf,d.time,false)),d.time,88.0);
      AddLevel(LEVEL_PDL,-1,d.low,MathMax(2,iBarShift(_Symbol,g_profile.tf,d.time,false)),d.time,88.0);
     }
   if(PreviousPeriod(PERIOD_W1,w))
     {
      AddLevel(LEVEL_PWH,1,w.high,MathMax(2,iBarShift(_Symbol,g_profile.tf,w.time,false)),w.time,82.0);
      AddLevel(LEVEL_PWL,-1,w.low,MathMax(2,iBarShift(_Symbol,g_profile.tf,w.time,false)),w.time,82.0);
     }
  }

void AddSessionLevels()
  {
   datetime day=DayStart(g_rates[1].time);
   double high=-DBL_MAX,low=DBL_MAX; int hs=-1,ls=-1;
   for(int i=2;i<ArraySize(g_rates);i++)
     {
      if(g_rates[i].time<day) break;
      if(g_rates[i].high>high) { high=g_rates[i].high; hs=i; }
      if(g_rates[i].low<low) { low=g_rates[i].low; ls=i; }
     }
   if(hs>1) AddLevel(LEVEL_SESSION_HIGH,1,high,hs,g_rates[hs].time,72.0);
   if(ls>1) AddLevel(LEVEL_SESSION_LOW,-1,low,ls,g_rates[ls].time,72.0);
  }

void AddSwingLevels()
  {
   int limit=MathMin(InpLevelLookback,ArraySize(g_rates)-InpSwingStrength-1);
   int hc=0,lc=0; double last_high=0.0,last_low=0.0; int last_hs=0,last_ls=0;
   for(int s=InpSwingStrength+2;s<=limit;s++)
     {
      if(hc<InpMaxLevelsPerSide && IsPivotHigh(s,InpSwingStrength))
        {
         AddLevel(LEVEL_SWING_HIGH,1,g_rates[s].high,s,g_rates[s].time,62.0);
         if(Positive(last_high) && MathAbs(last_high-g_rates[s].high)<=InpEqualToleranceATR*g_atr)
            AddLevel(LEVEL_EQUAL_HIGHS,1,(last_high+g_rates[s].high)/2.0,MathMin(s,last_hs),g_rates[s].time,78.0);
         last_high=g_rates[s].high; last_hs=s; hc++;
        }
      if(lc<InpMaxLevelsPerSide && IsPivotLow(s,InpSwingStrength))
        {
         AddLevel(LEVEL_SWING_LOW,-1,g_rates[s].low,s,g_rates[s].time,62.0);
         if(Positive(last_low) && MathAbs(last_low-g_rates[s].low)<=InpEqualToleranceATR*g_atr)
            AddLevel(LEVEL_EQUAL_LOWS,-1,(last_low+g_rates[s].low)/2.0,MathMin(s,last_ls),g_rates[s].time,78.0);
         last_low=g_rates[s].low; last_ls=s; lc++;
        }
      if(hc>=InpMaxLevelsPerSide && lc>=InpMaxLevelsPerSide) break;
     }
  }

bool BuildLevelMap()
  {
   ArrayResize(g_levels,0);
   AddPeriodLevels(); AddSessionLevels(); AddSwingLevels();
   return ArraySize(g_levels)>0;
  }

bool NearestOppositeLevel(const ENUM_NMX_DIRECTION d,const double entry,double &target)
  {
   target=0.0; double best=DBL_MAX;
   for(int i=0;i<ArraySize(g_levels);i++)
     {
      bool ok=(d==DIR_BUY ? g_levels[i].side>0 && g_levels[i].price>entry :
                            g_levels[i].side<0 && g_levels[i].price<entry);
      if(!ok) continue;
      double distance=MathAbs(g_levels[i].price-entry);
      if(distance<best) { best=distance; target=g_levels[i].price; }
     }
   return Positive(target);
  }

double RejectionQuality(const FlowSnapshot &f,const ENUM_NMX_DIRECTION d)
  {
   double wick=(d==DIR_BUY ? f.lower_wick : f.upper_wick);
   double close=(d==DIR_BUY ? f.clv : 1.0-f.clv);
   return Clamp(0.55*Clamp(wick/MathMax(InpMinRejectionWick,0.01)*70.0,0.0,100.0)+0.45*close*100.0,0.0,100.0);
  }

double CandidateScore(const Candidate &c,const double event_quality,const double structure_quality)
  {
   double level=c.level.quality;
   double flow=DisplacementQuality(c.flow,c.direction);
   double volume=(InpUseRelativeTickVolume ? Clamp(c.flow.relative_volume/1.50*100.0,0.0,100.0) : 50.0);
   double vwap_quality=50.0;
   if(InpUseVWAPContext && Positive(g_vwap))
     {
      bool aligned=(c.setup==NMX_SWEEP_REVERSAL ?
                    (c.direction==DIR_BUY ? c.signal_anchor<=g_vwap : c.signal_anchor>=g_vwap) :
                    (c.direction==DIR_BUY ? c.signal_anchor>=g_vwap : c.signal_anchor<=g_vwap));
      vwap_quality=(aligned ? 75.0 : 35.0);
     }
   return Clamp(0.25*level+0.20*event_quality+0.20*flow+0.25*structure_quality+0.05*volume+0.05*vwap_quality,0.0,100.0);
  }

void ResetLiveScoreTelemetry(const bool reset_log_state=true)
  {
   g_live_score=0.0;
   g_live_score_valid=false;
   g_live_structure_ready=false;
   g_live_prearmed=false;
   if(reset_log_state)
     {
      g_prearm_logged=false;
      g_last_audited_live_score=-DBL_MAX;
     }
  }

void ResetCandidateScores()
  {
   ResetLiveScoreTelemetry();
  }

int SecondsToCurrentBarClose()
  {
   datetime bar_open=iTime(_Symbol,g_profile.tf,0);
   int duration=PeriodSeconds(g_profile.tf);
   if(bar_open<=0 || duration<=0) return -1;
   long remaining=(long)(bar_open+duration-TimeTradeServer());
   if(remaining<0) remaining=0;
   return (int)remaining;
  }

void UpdateLiveCandidateScore()
  {
   g_live_score=0.0; g_live_score_valid=false; g_live_structure_ready=false; g_live_prearmed=false;
   if(!InpShowLiveScore || !g_candidate.valid || g_state!=ST_WAIT_STRUCTURE) return;
   FlowSnapshot live_flow; MqlRates live_bar;
   if(!CalculateLiveFlow(live_flow,live_bar)) return;
   double buffer=InpStructureBreakBufferATR*g_candidate.atr;
   double signed_penetration=(g_candidate.direction==DIR_BUY ?
                              live_bar.close-g_candidate.micro_break :
                              g_candidate.micro_break-live_bar.close);
   bool shifted=signed_penetration>buffer;
   g_live_structure_ready=shifted && DirectionalDisplacement(live_flow,g_candidate.direction);
   double penetration=(Positive(g_candidate.atr) ? signed_penetration/g_candidate.atr : 0.0);
   double structure_quality=Clamp(70.0+penetration*35.0,0.0,100.0);
   double event_quality=RejectionQuality(live_flow,g_candidate.direction);
   Candidate projected=g_candidate; projected.flow=live_flow; projected.signal_anchor=live_bar.close;
   g_live_score=CandidateScore(projected,event_quality,structure_quality);
   g_live_score_valid=MathIsValidNumber(g_live_score);
   int remaining=SecondsToCurrentBarClose();
   if(g_live_score_valid && InpEnableAuditCSV && Positive(InpAuditLiveScoreStep) &&
      (g_last_audited_live_score<=-DBL_MAX/2.0 ||
       MathAbs(g_live_score-g_last_audited_live_score)>=InpAuditLiveScoreStep))
     {
      g_last_audited_live_score=g_live_score;
      LogEvent("LIVE_SCORE_UPDATED",StringFormat("direction=%s|live_score=%.2f|min_score=%.2f|structure_ready=%s|seconds_to_close=%d|execution_authorized=false",
               DirectionText(g_candidate.direction),g_live_score,g_profile.minimum_score,
               BoolText(g_live_structure_ready),remaining));
     }
   g_live_prearmed=g_live_score_valid && g_live_structure_ready &&
                     g_live_score>=g_profile.minimum_score && remaining>=0 &&
                     remaining<=MathMax(0,InpLiveProjectionSeconds);
   if(g_live_prearmed && !g_prearm_logged)
     {
      g_prearm_logged=true;
      LogEvent("LIVE_SCORE_PROJECTED_PASS",StringFormat("direction=%s|live_score=%.2f|min_score=%.2f|seconds_to_close=%d|execution_before_close=false",
               DirectionText(g_candidate.direction),g_live_score,g_profile.minimum_score,remaining));
     }
  }

void ClearCandidate(const string reason)
  {
   if(g_candidate.valid) LogEvent("CANDIDATE_CLEARED",StringFormat("setup=%s|reason=%s",SetupText(g_candidate.setup),reason));
   ZeroMemory(g_candidate);
   ResetCandidateScores();
  }

int CandidateAgeBars()
  {
   if(!g_candidate.valid || g_candidate.event_time<=0) return 0;
   int age=iBarShift(_Symbol,g_profile.tf,g_candidate.event_time,false);
   return (age<0 ? 0 : MathMax(0,age-1));
  }

bool CandidatePipelineState()
  {
   return g_state==ST_WAIT_STRUCTURE || g_state==ST_WAIT_RETEST ||
          g_state==ST_SIGNAL_READY || g_state==ST_PREFLIGHT ||
          g_state==ST_ORDER_PENDING;
  }

void BlockFreshCandidate(const ENUM_NMX_STATE state,const string gate,const string reason)
  {
   if(g_candidate.valid) ClearCandidate("BLOCKED_"+gate+"_FRESH_SIGNAL_REQUIRED");
   g_blocking_gate=gate;
   g_state=state;
   g_reason=reason;
  }

bool SetupModeAllows(const ENUM_NMX_SETUP setup)
  {
   if(g_profile.setup_mode==SETUP_REVERSAL) return setup==NMX_SWEEP_REVERSAL;
   if(g_profile.setup_mode==SETUP_CONTINUATION) return setup==NMX_BREAKOUT_CONTINUATION;
   if(setup==NMX_SWEEP_REVERSAL) return g_regime==REGIME_RANGE;
   if(setup==NMX_BREAKOUT_CONTINUATION)
      return g_regime==REGIME_TREND_UP || g_regime==REGIME_TREND_DOWN;
   return false;
  }

bool DetectNewCandidate()
  {
   FlowSnapshot f; if(!CalculateFlow(1,f)) return false;
   double close=g_rates[1].close;
   for(int i=0;i<ArraySize(g_levels);i++)
     {
      MarketLevel level=g_levels[i];
      if(!level.valid || level.quality<InpMinimumLevelQuality) continue;
      if(MathAbs(close-level.price)>InpMaxLevelDistanceATR*g_atr) continue;
      double sweep=(level.side>0 ? g_rates[1].high-level.price : level.price-g_rates[1].low)/g_atr;
      bool close_inside=(level.side>0 ? close<level.price : close>level.price);
      ENUM_NMX_DIRECTION reversal_dir=(level.side>0 ? DIR_SELL : DIR_BUY);
      double wick=(reversal_dir==DIR_BUY ? f.lower_wick : f.upper_wick);
      bool reversal=sweep>=InpSweepMinATR && sweep<=InpSweepMaxATR && close_inside &&
                    wick>=InpMinRejectionWick && SetupModeAllows(NMX_SWEEP_REVERSAL);
      if(reversal)
        {
         ResetCandidateScores();
         ZeroMemory(g_candidate); g_candidate.valid=true; g_candidate.setup=NMX_SWEEP_REVERSAL;
         g_candidate.direction=reversal_dir; g_candidate.level=level; g_candidate.event_time=g_rates[1].time;
         g_candidate.state_time=g_rates[1].time; g_candidate.atr=g_atr; g_candidate.signal_anchor=close;
         g_candidate.extreme=(reversal_dir==DIR_BUY ? g_rates[1].low : g_rates[1].high);
         g_candidate.micro_break=(reversal_dir==DIR_BUY ? MathMax(g_rates[2].high,g_rates[3].high) :
                                                          MathMin(g_rates[2].low,g_rates[3].low));
         g_candidate.retest_level=g_candidate.micro_break; g_candidate.flow=f;
         NearestOppositeLevel(reversal_dir,close,g_candidate.opposite_target);
         g_state=ST_WAIT_STRUCTURE; g_reason="SWEEP_DETECTED";
         LogEvent("EVENT_DETECTED",StringFormat("setup=REVERSAL|direction=%s|level=%s|price=%.10f|sweep_atr=%.4f|wick=%.3f|clv=%.3f",
                  DirectionText(reversal_dir),LevelText(level.type),level.price,sweep,wick,f.clv));
         return true;
        }
      double break_distance=(level.side>0 ? close-level.price : level.price-close)/g_atr;
      ENUM_NMX_DIRECTION continuation_dir=(level.side>0 ? DIR_BUY : DIR_SELL);
      bool continuation=break_distance>=InpBreakoutBufferATR &&
                        DirectionalDisplacement(f,continuation_dir) && SetupModeAllows(NMX_BREAKOUT_CONTINUATION);
      if(continuation)
        {
         ResetCandidateScores();
         ZeroMemory(g_candidate); g_candidate.valid=true; g_candidate.setup=NMX_BREAKOUT_CONTINUATION;
         g_candidate.direction=continuation_dir; g_candidate.level=level; g_candidate.event_time=g_rates[1].time;
         g_candidate.state_time=g_rates[1].time; g_candidate.atr=g_atr; g_candidate.signal_anchor=close;
         g_candidate.extreme=(continuation_dir==DIR_BUY ? g_rates[1].low : g_rates[1].high);
         g_candidate.micro_break=level.price; g_candidate.retest_level=level.price; g_candidate.flow=f;
         NearestOppositeLevel(continuation_dir,close,g_candidate.opposite_target);
         double event_quality=Clamp(55.0+break_distance*40.0,0.0,100.0);
         g_candidate.score=CandidateScore(g_candidate,event_quality,75.0);
         if(g_candidate.score<g_profile.minimum_score)
           {
            LogEvent("CANDIDATE_REJECTED",StringFormat("reason=SCORE_TOO_LOW|score=%.2f",g_candidate.score));
            ClearCandidate("SCORE_TOO_LOW"); g_state=ST_COOLDOWN; g_reason="SCORE_TOO_LOW"; return false;
           }
         g_state=(g_profile.entry_mode==ENTRY_RETEST ? ST_WAIT_RETEST : ST_SIGNAL_READY);
         g_reason=(g_state==ST_WAIT_RETEST ? "BREAKOUT_ACCEPTED_WAIT_RETEST" : "BREAKOUT_ACCEPTED");
         LogEvent("EVENT_DETECTED",StringFormat("setup=CONTINUATION|direction=%s|level=%s|price=%.10f|break_atr=%.4f|score=%.2f",
                  DirectionText(continuation_dir),LevelText(level.type),level.price,break_distance,g_candidate.score));
         return true;
        }
     }
   return false;
  }

bool CandidateInvalidated()
  {
   if(!g_candidate.valid) return true;
   double buffer=InpRetestInvalidationATR*g_candidate.atr;
   if(g_candidate.setup==NMX_SWEEP_REVERSAL)
     {
      if(g_candidate.direction==DIR_BUY && g_rates[1].low<g_candidate.extreme-buffer) return true;
      if(g_candidate.direction==DIR_SELL && g_rates[1].high>g_candidate.extreme+buffer) return true;
     }
   else
     {
      if(g_candidate.direction==DIR_BUY && g_rates[1].close<g_candidate.level.price-buffer) return true;
      if(g_candidate.direction==DIR_SELL && g_rates[1].close>g_candidate.level.price+buffer) return true;
     }
   return false;
  }

void RejectCandidate(const string reason)
  {
   g_reason=reason; g_state=ST_COOLDOWN;
   LogEvent("CANDIDATE_REJECTED",StringFormat("setup=%s|direction=%s|reason=%s|bars=%d|score=%.2f",
            SetupText(g_candidate.setup),DirectionText(g_candidate.direction),reason,g_candidate.bars_waited,g_candidate.score));
   ClearCandidate(reason);
  }

void ProcessStructure()
  {
   if(!g_candidate.valid) return;
   bool was_prearmed=g_prearm_logged;
   int age=iBarShift(_Symbol,g_profile.tf,g_candidate.event_time,false);
   g_candidate.bars_waited=MathMax(0,age-1);
   if(g_candidate.bars_waited>g_profile.max_structure_bars) { RejectCandidate("NO_STRUCTURE_SHIFT"); return; }
   if(CandidateInvalidated()) { RejectCandidate("SETUP_INVALIDATED"); return; }
   FlowSnapshot f; if(!CalculateFlow(1,f)) return;
   double buffer=InpStructureBreakBufferATR*g_candidate.atr;
   bool shifted=(g_candidate.direction==DIR_BUY ? g_rates[1].close>g_candidate.micro_break+buffer :
                                                  g_rates[1].close<g_candidate.micro_break-buffer);
   if(!shifted || !DirectionalDisplacement(f,g_candidate.direction))
     {
      if(was_prearmed)
         LogEvent("LIVE_SCORE_REJECTED_AT_CLOSE",StringFormat("direction=%s|reason=STRUCTURE_NOT_CONFIRMED|closed_time=%s",
                  DirectionText(g_candidate.direction),TimeToString(g_rates[1].time,TIME_DATE|TIME_SECONDS)));
      ResetLiveScoreTelemetry();
      g_reason="WAITING_STRUCTURE_SHIFT"; return;
     }
   g_candidate.flow=f; g_candidate.signal_anchor=g_rates[1].close;
   double penetration=MathAbs(g_rates[1].close-g_candidate.micro_break)/g_candidate.atr;
   double event_quality=RejectionQuality(f,g_candidate.direction);
   double structure_quality=Clamp(70.0+penetration*35.0,0.0,100.0);
   g_candidate.score=CandidateScore(g_candidate,event_quality,structure_quality);
   ResetLiveScoreTelemetry();
   LogEvent("STRUCTURE_SHIFT",StringFormat("direction=%s|level=%.10f|close=%.10f|score=%.2f",
            DirectionText(g_candidate.direction),g_candidate.micro_break,g_rates[1].close,g_candidate.score));
   if(was_prearmed)
      LogEvent(g_candidate.score>=g_profile.minimum_score ? "LIVE_SCORE_CONFIRMED_AT_CLOSE" : "LIVE_SCORE_REJECTED_AT_CLOSE",
               StringFormat("direction=%s|closed_score=%.2f|min_score=%.2f|closed_time=%s",
               DirectionText(g_candidate.direction),g_candidate.score,g_profile.minimum_score,
               TimeToString(g_rates[1].time,TIME_DATE|TIME_SECONDS)));
   if(g_candidate.score<g_profile.minimum_score) { RejectCandidate("SCORE_TOO_LOW"); return; }
   if(g_profile.entry_mode==ENTRY_RETEST)
     {
      g_candidate.retest_level=g_candidate.micro_break;
      g_candidate.state_time=g_rates[1].time; g_state=ST_WAIT_RETEST; g_reason="WAITING_RETEST";
     }
   else
     {
      g_candidate.state_time=g_rates[1].time;
      g_state=ST_SIGNAL_READY; g_reason="SIGNAL_READY";
     }
  }

void ProcessRetest()
  {
   if(!g_candidate.valid) return;
   int age=iBarShift(_Symbol,g_profile.tf,g_candidate.state_time,false);
   g_candidate.bars_waited=MathMax(0,age-1);
   if(g_candidate.bars_waited>g_profile.max_retest_bars) { RejectCandidate("RETEST_EXPIRED"); return; }
   if(CandidateInvalidated()) { RejectCandidate("RETEST_INVALIDATED"); return; }
   double tolerance=InpRetestToleranceATR*g_candidate.atr;
   bool touched=(g_rates[1].low<=g_candidate.retest_level+tolerance &&
                 g_rates[1].high>=g_candidate.retest_level-tolerance);
   FlowSnapshot f; if(!CalculateFlow(1,f)) return;
   bool held=(g_candidate.direction==DIR_BUY ? g_rates[1].close>=g_candidate.retest_level :
                                               g_rates[1].close<=g_candidate.retest_level);
   bool confirmation=(g_candidate.direction==DIR_BUY ? f.clv>=0.55 : f.clv<=0.45);
   if(touched && held && confirmation)
      {
       g_candidate.flow=f; g_candidate.signal_anchor=g_rates[1].close;
       g_candidate.state_time=g_rates[1].time;
       g_state=ST_SIGNAL_READY; g_reason="RETEST_CONFIRMED";
      LogEvent("RETEST_CONFIRMED",StringFormat("direction=%s|level=%.10f|close=%.10f|bars=%d",
               DirectionText(g_candidate.direction),g_candidate.retest_level,g_rates[1].close,g_candidate.bars_waited));
     }
   else g_reason="WAITING_RETEST";
  }

void AppendConfigurationIssue(string &detail,const string issue)
  {
   if(detail!="") detail+=" | ";
   detail+=issue;
  }

bool EvaluateConfiguration(string &reason,string &detail)
  {
   reason=""; detail="";
   double equity=AccountInfoDouble(ACCOUNT_EQUITY);
   double hard_money=(Positive(equity) && Positive(InpHardMaxRiskPercent) ?
                      equity*InpHardMaxRiskPercent/100.0 : 0.0);

   if(InpRiskMode==RISK_FIXED_LOT && !Positive(InpFixedLot))
      AppendConfigurationIssue(detail,"LOTE FIXO INVALIDO");
   if(InpRiskMode==RISK_PERCENT_EQUITY && !Positive(InpRiskPercent))
      AppendConfigurationIssue(detail,"RISCO PERCENTUAL INVALIDO");
   if(InpRiskCapMode!=RISK_CAP_OFF && !Positive(InpHardMaxRiskPercent))
      AppendConfigurationIssue(detail,"HARD MAX DEVE SER MAIOR QUE ZERO");
   if((InpStopMode==STOP_MONEY || InpStopMode==STOP_STRUCTURE_CAPPED_BY_MONEY) && !Positive(InpStopMoney))
      AppendConfigurationIssue(detail,"STOP MONEY INVALIDO");
   if(InpProtectionMode==PROTECTION_DELAYED &&
      (InpDelayedStopM1Minutes<=0 || InpDelayedStopM5Minutes<=0 || InpDelayedStopM30Minutes<=0))
      AppendConfigurationIssue(detail,"TEMPO DE STOP ATRASADO INVALIDO");
   if((InpTargetMode==TARGET_MONEY || InpTargetMode==TARGET_MONEY_THEN_TRAILING) && !Positive(InpTargetMoney))
      AppendConfigurationIssue(detail,"TARGET MONEY INVALIDO");

   // STOP_MONEY with fixed lot requests an exact monetary loss.  It cannot be
   // reconciled silently with a lower hard percentage cap: one of the inputs
   // must be changed explicitly by the operator.
   if(HardRiskEnforcedAtEntry() && InpRiskMode==RISK_FIXED_LOT && InpStopMode==STOP_MONEY &&
      Positive(InpStopMoney) && Positive(hard_money) && InpStopMoney>hard_money+0.01)
      AppendConfigurationIssue(detail,StringFormat("SL $%.2f > HARD $%.2f (%.2f%%)",
                                                    InpStopMoney,hard_money,InpHardMaxRiskPercent));

   if(InpTargetMode==TARGET_TRAILING_ONLY || InpTargetMode==TARGET_MONEY_THEN_TRAILING)
     {
      if(!InpUseTrailing) AppendConfigurationIssue(detail,"MODO TARGET EXIGE TRAILING");
      if(InpTrailingMode==TRAIL_MONEY)
        {
         if(!Positive(InpTrailingActivationMoney)) AppendConfigurationIssue(detail,"ATIVACAO TRAIL MONEY INVALIDA");
         if(!Positive(InpTrailingDistanceMoney)) AppendConfigurationIssue(detail,"DISTANCIA TRAIL MONEY INVALIDA");
         if(!Positive(InpTrailingStepMoney)) AppendConfigurationIssue(detail,"PASSO TRAIL MONEY INVALIDO");
         if(InpTrailingMinimumLockMoney<0.0) AppendConfigurationIssue(detail,"LOCK MINIMO TRAIL INVALIDO");
         if(InpTrailingMinimumLockMoney>=InpTrailingActivationMoney)
            AppendConfigurationIssue(detail,StringFormat("LOCK $%.2f DEVE SER MENOR QUE ATIVACAO $%.2f",
                                                          InpTrailingMinimumLockMoney,InpTrailingActivationMoney));
         if(InpTargetMode==TARGET_MONEY_THEN_TRAILING && Positive(InpTargetMoney) &&
            InpTrailingActivationMoney>=InpTargetMoney)
            AppendConfigurationIssue(detail,StringFormat("TRAIL $%.2f NAO ATIVA ANTES DO TP $%.2f",
                                                          InpTrailingActivationMoney,InpTargetMoney));
        }
     }
   if(InpUseDailyProfitTarget && !Positive(InpDailyProfitTargetMoney))
      AppendConfigurationIssue(detail,"META DIARIA MONEY INVALIDA");
   if(InpUseDailyLossMoney && !Positive(InpDailyLossMoney))
      AppendConfigurationIssue(detail,"STOP DIARIO MONEY INVALIDO");
   if(InpUseAdaptiveSpread)
     {
      if(InpSpreadLearningWindow<20) AppendConfigurationIssue(detail,"JANELA DO SPREAD DEVE TER AO MENOS 20 AMOSTRAS");
      if(InpSpreadMinimumSamples<10 || InpSpreadMinimumSamples>InpSpreadLearningWindow)
         AppendConfigurationIssue(detail,"AMOSTRAS MINIMAS DO SPREAD INVALIDAS");
      if(InpSpreadPercentile<50.0 || InpSpreadPercentile>95.0)
         AppendConfigurationIssue(detail,"PERCENTIL DO SPREAD DEVE FICAR ENTRE 50 E 95");
      if(InpSpreadSafetyMultiplier<1.0)
         AppendConfigurationIssue(detail,"FOLGA DO SPREAD DEVE SER MAIOR OU IGUAL A 1");
      if(!Positive(InpSpreadMinimumATRLimit) || InpSpreadMaximumATRLimit<InpSpreadMinimumATRLimit)
         AppendConfigurationIssue(detail,"LIMITES ADAPTATIVOS DE SPREAD INVALIDOS");
      if(InpSpreadWarmupATRLimit<InpSpreadMinimumATRLimit || InpSpreadWarmupATRLimit>InpSpreadMaximumATRLimit)
         AppendConfigurationIssue(detail,"LIMITE INICIAL DO SPREAD FORA DA FAIXA");
     }

   if(detail!="") { reason="CONFIG_INVALIDA"; return false; }
   reason="CONFIG_OK"; return true;
  }

void RefreshConfigurationHealth(const bool emit_log)
  {
   string reason="",detail="";
   bool blocked=!EvaluateConfiguration(reason,detail);
   bool changed=(blocked!=g_config_blocked || reason!=g_config_reason || detail!=g_config_detail);
   g_config_blocked=blocked; g_config_reason=reason; g_config_detail=detail;
   if(blocked)
     {
      g_reason=reason;
      if(changed && emit_log) LogEvent("CONFIGURATION_BLOCKED",StringFormat("reason=%s|detail=%s",reason,detail));
     }
   else if(changed)
     {
      if(g_reason=="CONFIG_INVALIDA") g_reason="CONFIG_OK";
      if(emit_log) LogEvent("CONFIGURATION_READY","");
     }
  }

void RememberExecutionGate(const string reason,const TradeIntent &intent)
  {
   g_last_gate_reason=reason; g_last_gate_time=TimeTradeServer();
   if(reason=="HARD_MAX_RISK_EXCEEDED")
      g_last_gate_detail=StringFormat("RISCO $%.2f (%.2f%%) > HARD $%.2f (%.2f%%)",
                                     intent.effective_risk_money,intent.effective_risk_percent,
                                     intent.hard_max_risk_money,InpHardMaxRiskPercent);
   else g_last_gate_detail=reason;
  }

string OperationalDetailText()
  {
   if(g_config_blocked) return g_config_detail;
   if(g_last_gate_time>0 && TimeTradeServer()-g_last_gate_time<=24*60*60)
      return StringFormat("ULTIMO BLOQUEIO: %s",g_last_gate_detail);
   return g_reason;
  }

double RiskBudgetMoney()
  {
   double equity=AccountInfoDouble(ACCOUNT_EQUITY);
   if(InpRiskMode==RISK_PERCENT_EQUITY)
     {
      double percentage_budget=equity*g_profile.risk_percent/100.0;
      if(InpStopMode==STOP_MONEY || InpStopMode==STOP_STRUCTURE_CAPPED_BY_MONEY)
         return MathMin(percentage_budget,MathMax(0.0,InpStopMoney));
      return percentage_budget;
     }
   if(InpStopMode==STOP_MONEY || InpStopMode==STOP_STRUCTURE_CAPPED_BY_MONEY)
      return MathMax(0.0,InpStopMoney);
   return 0.0;
  }

bool ProfitAtPrice(const ENUM_ORDER_TYPE type,const double volume,const double entry,const double exit,double &result)
  {
   result=0.0; ResetLastError();
   return OrderCalcProfit(type,_Symbol,volume,entry,exit,result) && MathIsValidNumber(result);
  }

bool PriceForMoney(const ENUM_ORDER_TYPE type,const double volume,const double entry,const double money,const bool favorable,double &price)
  {
   price=0.0; if(!Positive(volume) || !Positive(entry) || !MathIsValidNumber(money)) return false;
   double probe=(type==ORDER_TYPE_BUY ? entry+g_symbol.tick_size : entry-g_symbol.tick_size);
   if(!favorable) probe=(type==ORDER_TYPE_BUY ? entry-g_symbol.tick_size : entry+g_symbol.tick_size);
   double per_tick=0.0;
   if(!ProfitAtPrice(type,volume,entry,probe,per_tick) || MathAbs(per_tick)<=0.0) return false;
   double ticks=MathCeil(MathAbs(money)/MathAbs(per_tick)-1e-10);
   ticks=MathMax(1.0,ticks);
   double sign=(type==ORDER_TYPE_BUY ? 1.0 : -1.0);
   if(!favorable) sign=-sign;
   price=NormalizePriceSide(entry+sign*ticks*g_symbol.tick_size,sign>0.0);
   return Positive(price);
  }

bool SizeForStop(const ENUM_ORDER_TYPE type,const double entry,const double stop,const double budget,double &calculated,double &executable,double &effective_loss,string &reason)
  {
   calculated=0.0; executable=0.0; effective_loss=0.0;
   double reference=NormalizeVolumeDown(MathMin(1.0,g_symbol.volume_max));
   if(!Positive(reference)) reference=g_symbol.volume_min;
   double loss=0.0;
   if(!ProfitAtPrice(type,reference,entry,stop,loss) || MathAbs(loss)<=0.0)
     { reason="SIZING_ORDER_CALC_PROFIT_FAILED"; return false; }
   double loss_per_lot=MathAbs(loss)/reference;
   calculated=(InpRiskMode==RISK_FIXED_LOT ? InpFixedLot : budget/loss_per_lot);
   executable=NormalizeVolumeDown(calculated);
   if(!Positive(executable)) { reason="MIN_VOLUME_EXCEEDS_MONEY_RISK"; return false; }
   if(!ProfitAtPrice(type,executable,entry,stop,loss)) { reason="EFFECTIVE_RISK_CALC_FAILED"; return false; }
   effective_loss=MathAbs(loss);
   if(Positive(budget) && effective_loss>budget+MathMax(0.01,budget*0.01))
     { reason="NORMALIZED_VOLUME_EXCEEDS_RISK"; executable=0.0; return false; }
   return true;
  }

bool TechnicalStop(const Candidate &c,const double entry,double &stop)
  {
   double buffer=MathMax(InpStopBufferATR*c.atr,InpStopBufferTicks*g_symbol.tick_size);
   if(InpStopMode==STOP_ATR)
      stop=(c.direction==DIR_BUY ? entry-InpStopATR*c.atr : entry+InpStopATR*c.atr);
   else
      stop=(c.direction==DIR_BUY ? c.extreme-buffer : c.extreme+buffer);
   stop=NormalizePriceSide(stop,c.direction==DIR_SELL);
   return (c.direction==DIR_BUY ? stop<entry : stop>entry) && Positive(stop);
  }

bool CalculateIntent(const Candidate &c,TradeIntent &intent,string &reason)
  {
   ZeroMemory(intent); MqlTick tick;
   if(!SymbolInfoTick(_Symbol,tick) || !Positive(tick.ask) || !Positive(tick.bid))
     { reason="INVALID_LIVE_PRICE"; return false; }
   intent.direction=c.direction; intent.setup=c.setup; intent.signal_anchor=c.signal_anchor;
   intent.entry=NormalizePrice(c.direction==DIR_BUY ? tick.ask : tick.bid);
   intent.drift_atr=(Positive(c.atr) ? MathAbs(intent.entry-c.signal_anchor)/c.atr : DBL_MAX);
   if(!MathIsValidNumber(intent.drift_atr) || intent.drift_atr>InpMaxEntryDriftATRRatio)
     { reason="ENTRY_DRIFT_TOO_HIGH"; return false; }
   double technical_stop=0.0;
   if(!TechnicalStop(c,intent.entry,technical_stop)) { reason="INVALID_TECHNICAL_STOP"; return false; }
   double equity=AccountInfoDouble(ACCOUNT_EQUITY);
   double budget=RiskBudgetMoney();
   intent.requested_stop_money=InpStopMoney;
   intent.hard_max_risk_money=(Positive(equity) ? equity*InpHardMaxRiskPercent/100.0 : 0.0);
   if(InpRiskMode==RISK_PERCENT_EQUITY && InpStopMode!=STOP_MONEY && InpStopMode!=STOP_STRUCTURE_CAPPED_BY_MONEY)
      budget=AccountInfoDouble(ACCOUNT_EQUITY)*g_profile.risk_percent/100.0;
   if(!Positive(budget) && InpRiskMode==RISK_PERCENT_EQUITY) { reason="INVALID_RISK_BUDGET"; return false; }
   ENUM_ORDER_TYPE type=(c.direction==DIR_BUY ? ORDER_TYPE_BUY : ORDER_TYPE_SELL);

   // First size against the structural/ATR stop. Pure money-stop mode then
   // converts its money cap into a broker-valid stop for the normalized lot.
   double calculated=0.0,volume=0.0,effective=0.0;
   if(InpStopMode==STOP_MONEY && InpRiskMode==RISK_FIXED_LOT)
     {
      calculated=InpFixedLot; volume=NormalizeVolumeDown(calculated);
      if(!Positive(volume)) { reason="INVALID_FIXED_VOLUME"; return false; }
     }
   else if(!SizeForStop(type,intent.entry,technical_stop,budget,calculated,volume,effective,reason)) return false;
   intent.calculated_volume=calculated; intent.volume=volume; intent.stop=technical_stop;
   if(InpStopMode==STOP_MONEY)
     {
      // In percentage mode the percentage budget may be tighter than the
      // requested money stop.  The smaller amount is authoritative; otherwise
      // selecting STOP_MONEY silently ignored InpRiskPercent.
      double effective_stop_money=(InpRiskMode==RISK_PERCENT_EQUITY ? budget : InpStopMoney);
      if(!PriceForMoney(type,volume,intent.entry,effective_stop_money,false,intent.stop))
        { reason="STOP_MONEY_CALCULATION_FAILED"; return false; }
      double money_loss=0.0;
      if(!ProfitAtPrice(type,volume,intent.entry,intent.stop,money_loss))
        { reason="STOP_MONEY_CALCULATION_FAILED"; return false; }
      effective=MathAbs(money_loss);
     }
   intent.risk_money=budget; intent.effective_risk_money=effective;
   intent.effective_risk_percent=(Positive(equity) ? effective/equity*100.0 : 100.0);
   if(HardRiskEnforcedAtEntry() && intent.effective_risk_percent>InpHardMaxRiskPercent+1e-8)
     { reason="HARD_MAX_RISK_EXCEEDED"; return false; }

   double stop_distance=MathAbs(intent.entry-intent.stop);
   double r_target=(c.direction==DIR_BUY ? intent.entry+InpTargetR*stop_distance : intent.entry-InpTargetR*stop_distance);
   if(InpTargetMode==TARGET_NONE || InpTargetMode==TARGET_TRAILING_ONLY) intent.target=0.0;
   else if(InpTargetMode==TARGET_FIXED_R) intent.target=r_target;
   else if(InpTargetMode==TARGET_MONEY || InpTargetMode==TARGET_MONEY_THEN_TRAILING)
     {
      if(!PriceForMoney(type,volume,intent.entry,InpTargetMoney,true,intent.target))
        { reason="TARGET_MONEY_CALCULATION_FAILED"; return false; }
     }
   else if(InpTargetMode==TARGET_OPPOSITE_LEVEL)
     {
      if(!Positive(c.opposite_target)) { reason="NO_OPPOSITE_LEVEL_TARGET"; return false; }
      intent.target=c.opposite_target;
     }
   else
     {
      if(Positive(c.opposite_target))
         intent.target=(c.direction==DIR_BUY ? MathMin(r_target,c.opposite_target) : MathMax(r_target,c.opposite_target));
      else intent.target=r_target;
     }
   if(Positive(intent.target))
     {
      intent.target=NormalizePriceSide(intent.target,c.direction==DIR_BUY);
      if(c.direction==DIR_BUY && intent.target<=intent.entry) { reason="INVALID_BUY_TARGET"; return false; }
      if(c.direction==DIR_SELL && intent.target>=intent.entry) { reason="INVALID_SELL_TARGET"; return false; }
      intent.expected_r=MathAbs(intent.target-intent.entry)/stop_distance;
      // MONEY_THEN_TRAILING intentionally permits a small initial broker TP:
      // when the configured trailing activates before that TP, it removes the
      // TP and manages the runner. Other target modes must satisfy fixed R:R.
      if(intent.expected_r<InpMinimumExpectedR && InpTargetMode!=TARGET_MONEY_THEN_TRAILING)
        { reason="RR_TOO_LOW"; return false; }
      if(!ProfitAtPrice(type,volume,intent.entry,intent.target,intent.expected_profit) || intent.expected_profit<=0.0)
        { reason="TARGET_PROFIT_ESTIMATE_FAILED"; return false; }
     }
   else { intent.expected_r=0.0; intent.expected_profit=0.0; }
   intent.tag=StringFormat("NMX_%s_%s_%s",TimeframeShort(g_profile.tf),
                           c.setup==NMX_SWEEP_REVERSAL ? "REV" : "CONT",
                           c.direction==DIR_BUY ? "B" : "S");
   intent.valid=true; reason="INTENT_READY"; return true;
  }

bool StopsRespectBroker(const TradeIntent &i,string &reason)
  {
   double minimum=(double)MathMax(g_symbol.stops_level,g_symbol.freeze_level)*g_symbol.point;
   if(InitialBrokerStopEnabled() && MathAbs(i.entry-i.stop)+1e-12<minimum)
     { reason="STOP_BELOW_BROKER_MINIMUM"; return false; }
   if(Positive(i.target) && MathAbs(i.target-i.entry)+1e-12<minimum)
     { reason="TARGET_BELOW_BROKER_MINIMUM"; return false; }
   return true;
  }

bool ImportanceBlocks(const ENUM_CALENDAR_EVENT_IMPORTANCE importance)
  {
   if(InpNewsImportance==NEWS_HIGH_ONLY) return importance==CALENDAR_IMPORTANCE_HIGH;
   if(InpNewsImportance==NEWS_MODERATE_OR_HIGHER)
      return importance==CALENDAR_IMPORTANCE_MODERATE || importance==CALENDAR_IMPORTANCE_HIGH;
   return importance==CALENDAR_IMPORTANCE_LOW || importance==CALENDAR_IMPORTANCE_MODERATE || importance==CALENDAR_IMPORTANCE_HIGH;
  }

bool CurrencyNews(const string currency,const datetime from,const datetime to,bool &unavailable,string &description,datetime &nearest)
  {
   unavailable=false; description=""; nearest=0;
   if(currency=="" || currency=="XAU" || currency=="XAG") return false;
   MqlCalendarValue values[]; ResetLastError();
   int count=CalendarValueHistory(values,from,to,NULL,currency);
   if(count<0) { unavailable=true; description=StringFormat("%s ERROR %d",currency,GetLastError()); return false; }
   datetime now=TimeTradeServer();
   for(int i=0;i<count;i++)
     {
      MqlCalendarEvent event;
      if(!CalendarEventById(values[i].event_id,event)) { unavailable=true; continue; }
      if(!ImportanceBlocks(event.importance)) continue;
      if(nearest==0 || MathAbs((long)(values[i].time-now))<MathAbs((long)(nearest-now)))
        { nearest=values[i].time; description=StringFormat("%s %s",currency,event.name); }
     }
   return nearest>0;
  }

void RelevantCurrencies(string &a,string &b)
  {
   a=g_symbol.base_currency; b=g_symbol.profit_currency;
   string symbol=_Symbol; StringToUpper(symbol);
   if(InpXAUUsesUSDNews && (StringFind(symbol,"XAU")>=0 || StringFind(symbol,"GOLD")>=0))
     { a="USD"; b=""; }
  }

bool CheckNews(string &reason)
  {
   reason="";
   if(!InpUseNewsFilter) { g_news_status="DISABLED"; return true; }
   datetime now=TimeTradeServer();
   datetime from=now-InpNewsMinutesAfter*60;
   datetime to=now+InpNewsMinutesBefore*60;
   string a,b; RelevantCurrencies(a,b);
   bool ua=false,ub=false; string da="",db=""; datetime ta=0,tb=0;
   bool ba=CurrencyNews(a,from,to,ua,da,ta);
   bool bb=false; if(b!="" && b!=a) bb=CurrencyNews(b,from,to,ub,db,tb);
   g_next_news_time=0; g_next_news_name="";
   if(ba || bb)
     {
      if(ba && (!bb || MathAbs((long)(ta-now))<=MathAbs((long)(tb-now))))
        { g_next_news_time=ta; g_next_news_name=da; }
      else { g_next_news_time=tb; g_next_news_name=db; }
      g_news_status=(g_next_news_time>=now ? "PRE-BLACKOUT" : "POST-EVENT");
      reason="NEWS_BLACKOUT"; return false;
     }
   if(ua || ub)
     {
      bool tester_bypass=((bool)MQLInfoInteger(MQL_TESTER) && InpTesterAllowWithoutCalendar);
      g_news_status=(tester_bypass ? "TESTER_CALENDAR_BYPASS" : "CALENDAR_UNAVAILABLE");
      // Historical tests often do not expose the broker economic calendar.
      // Bypass only inside Strategy Tester and keep FAIL_CLOSED intact on demo/real charts.
      if(InpNewsFailMode==NEWS_FAIL_CLOSED && !tester_bypass)
        { reason="CALENDAR_UNAVAILABLE"; return false; }
     }
   else g_news_status="CLEAR";
   // Separate, wider query supplies the next-event countdown for the panel.
   datetime future_to=now+24*60*60; bool ufa=false,ufb=false; string dfa="",dfb=""; datetime tfa=0,tfb=0;
   bool fa=CurrencyNews(a,now,future_to,ufa,dfa,tfa);
   bool fb=false; if(b!="" && b!=a) fb=CurrencyNews(b,now,future_to,ufb,dfb,tfb);
   if(fa || fb)
     {
      if(fa && (!fb || tfa<=tfb)) { g_next_news_time=tfa; g_next_news_name=dfa; }
      else { g_next_news_time=tfb; g_next_news_name=dfb; }
     }
   return true;
  }

int CountOwnPositions()
  {
   int count=0;
   for(int i=PositionsTotal()-1;i>=0;i--)
     {
      ulong ticket=PositionGetTicket(i); if(ticket==0) continue;
      if(IsNexusMagic(PositionGetInteger(POSITION_MAGIC))) count++;
     }
   return count;
  }

bool HasOwnPositionForSymbol(const string symbol)
  {
   for(int i=PositionsTotal()-1;i>=0;i--)
     {
      ulong ticket=PositionGetTicket(i); if(ticket==0) continue;
      if(!IsNexusMagic(PositionGetInteger(POSITION_MAGIC))) continue;
      if(PositionGetString(POSITION_SYMBOL)==symbol) return true;
     }
   return false;
  }

bool CurrencyExposureAllowed(string &reason)
  {
   string a,b; RelevantCurrencies(a,b); int count_a=0,count_b=0;
   for(int i=PositionsTotal()-1;i>=0;i--)
     {
      ulong ticket=PositionGetTicket(i); if(ticket==0 || !IsNexusMagic(PositionGetInteger(POSITION_MAGIC))) continue;
      string symbol=PositionGetString(POSITION_SYMBOL);
      string base=SymbolInfoString(symbol,SYMBOL_CURRENCY_BASE);
      string profit=SymbolInfoString(symbol,SYMBOL_CURRENCY_PROFIT);
      if(a!="" && (base==a || profit==a)) count_a++;
      if(b!="" && (base==b || profit==b)) count_b++;
     }
   if((a!="" && count_a>=InpMaxCurrencyExposures) || (b!="" && count_b>=InpMaxCurrencyExposures))
     { reason="CORRELATED_CURRENCY_EXPOSURE_LIMIT"; return false; }
   return true;
  }

void CalculateHistoryStats()
  {
   ZeroMemory(g_stats);
   datetime now=TimeTradeServer(),from=DayStart(now);
   string start_key=FamilyStateKey("DAY_START"); string equity_key=FamilyStateKey("DAY_EQUITY");
   string peak_key=FamilyStateKey("PEAK_EQUITY");
   double equity=AccountInfoDouble(ACCOUNT_EQUITY);
   if(!GlobalVariableCheck(start_key) || (datetime)(long)GlobalVariableGet(start_key)!=from)
     {
      GlobalVariableSet(start_key,(double)from);
      GlobalVariableSet(equity_key,equity);
      // The configured drawdown guard is a daily account-equity guard.  Reset
      // its peak together with the daily baseline, rather than carrying an
      // all-time family peak into every subsequent day.
      GlobalVariableSet(peak_key,equity);
     }
   g_stats.start_equity=GlobalVariableGet(equity_key);
   if(!Positive(g_stats.start_equity)) g_stats.start_equity=equity;
   g_stats.peak_equity=(GlobalVariableCheck(peak_key) ? GlobalVariableGet(peak_key) : equity);
   if(equity>g_stats.peak_equity) { g_stats.peak_equity=equity; GlobalVariableSet(peak_key,equity); }
   g_stats.daily_loss_percent=(g_stats.start_equity>0.0 ? MathMax(0.0,(g_stats.start_equity-equity)/g_stats.start_equity*100.0) : 100.0);
   g_stats.drawdown_percent=(g_stats.peak_equity>0.0 ? MathMax(0.0,(g_stats.peak_equity-equity)/g_stats.peak_equity*100.0) : 100.0);
   if(!HistorySelect(from,now)) return;
   ulong position_ids[]; double pnls[]; datetime closes[]; bool closed[];
   for(int i=0;i<HistoryDealsTotal();i++)
     {
      ulong deal=HistoryDealGetTicket(i); if(deal==0) continue;
      if(!IsNexusMagic(HistoryDealGetInteger(deal,DEAL_MAGIC))) continue;
      ENUM_DEAL_ENTRY entry=(ENUM_DEAL_ENTRY)HistoryDealGetInteger(deal,DEAL_ENTRY);
      double profit=HistoryDealGetDouble(deal,DEAL_PROFIT);
      double swap=HistoryDealGetDouble(deal,DEAL_SWAP);
      double commission=HistoryDealGetDouble(deal,DEAL_COMMISSION);
      double fee=HistoryDealGetDouble(deal,DEAL_FEE);
      g_stats.gross+=profit; g_stats.costs-=swap+commission+fee; g_stats.net+=profit+swap+commission+fee;
      ulong pid=(ulong)HistoryDealGetInteger(deal,DEAL_POSITION_ID); int idx=-1;
      for(int n=0;n<ArraySize(position_ids);n++) if(position_ids[n]==pid) { idx=n; break; }
      if(idx<0)
        {
         idx=ArraySize(position_ids); ArrayResize(position_ids,idx+1); ArrayResize(pnls,idx+1);
         ArrayResize(closes,idx+1); ArrayResize(closed,idx+1);
         position_ids[idx]=pid; pnls[idx]=0.0; closes[idx]=0; closed[idx]=false;
        }
      // Include entry-side commissions/fees in the final trade result.  The
      // previous implementation accumulated only exit-side costs in pnls[].
      pnls[idx]+=profit+swap+commission+fee;
      if(entry==DEAL_ENTRY_OUT || entry==DEAL_ENTRY_OUT_BY || entry==DEAL_ENTRY_INOUT)
        {
         closed[idx]=true;
         closes[idx]=(datetime)MathMax((long)closes[idx],HistoryDealGetInteger(deal,DEAL_TIME));
        }
     }
   g_stats.trades=0;
   for(int i=0;i<ArraySize(pnls);i++)
     {
      if(!closed[i]) continue;
      g_stats.trades++;
       if(pnls[i]>0.005)
         {
          g_stats.wins++;
          g_stats.realized_profit+=pnls[i];
         }
       else if(pnls[i]<-0.005)
         {
          g_stats.losses++;
          g_stats.realized_loss+=MathAbs(pnls[i]);
         }
       else g_stats.breakeven++;
     }
   bool used[]; ArrayResize(used,ArraySize(pnls)); ArrayInitialize(used,false);
   for(int n=0;n<g_stats.trades;n++)
     {
      int latest=-1; datetime latest_time=0;
      for(int i=0;i<ArraySize(pnls);i++)
         if(closed[i] && !used[i] && (latest<0 || closes[i]>latest_time))
           { latest=i; latest_time=closes[i]; }
      if(latest<0) break; used[latest]=true;
      if(pnls[latest]<-0.005) g_stats.consecutive_losses++; else break;
     }
   g_stats.blocked=false; g_stats.reason="";
   if(InpUseDailyProfitTarget && g_stats.net>=InpDailyProfitTargetMoney)
     { g_stats.blocked=true; g_stats.reason="DAILY_PROFIT_TARGET"; }
   else if(InpUseDailyLossMoney && g_stats.net<=-InpDailyLossMoney)
     { g_stats.blocked=true; g_stats.reason="DAILY_LOSS_MONEY"; }
   else if(g_stats.daily_loss_percent>=InpMaxDailyLossPercent) { g_stats.blocked=true; g_stats.reason="MAX_DAILY_LOSS"; }
   else if(g_stats.drawdown_percent>=InpMaxDrawdownPercent) { g_stats.blocked=true; g_stats.reason="MAX_EQUITY_DRAWDOWN"; }
   else if(g_stats.trades>=InpMaxTradesPerDay) { g_stats.blocked=true; g_stats.reason="MAX_TRADES_PER_DAY"; }
   else if(g_stats.consecutive_losses>=InpMaxConsecutiveLosses) { g_stats.blocked=true; g_stats.reason="MAX_CONSECUTIVE_LOSSES"; }
  }

bool MarketOpen()
  {
   MqlTick tick; if(!SymbolInfoTick(_Symbol,tick) || tick.time<=0 || !Positive(tick.bid) || !Positive(tick.ask)) return false;
   int freshness=MathMax(120,PeriodSeconds(g_profile.tf)*2);
   return (long)(TimeTradeServer()-tick.time)<=freshness;
  }

bool SpreadAllowed()
  {
   MqlTick tick; if(!SymbolInfoTick(_Symbol,tick) || !Positive(g_atr)) return false;
   double spread=tick.ask-tick.bid;
   g_last_spread_points=spread/g_symbol.point; g_last_spread_atr=spread/g_atr;
   ObserveAdaptiveSpread(tick);
   double effective_limit=EffectiveSpreadATRLimit();
   if(InpMaxSpreadPoints>0.0 && g_last_spread_points>InpMaxSpreadPoints) return false;
   return g_last_spread_atr<=effective_limit;
  }

bool Preflight(const TradeIntent &intent,MqlTradeRequest &request,MqlTradeCheckResult &check,string &reason)
  {
   g_state=ST_PREFLIGHT; LogEvent("PREFLIGHT_START",StringFormat("direction=%s|entry=%.10f|stop=%.10f|target=%.10f|volume=%.4f",
             DirectionText(intent.direction),intent.entry,intent.stop,intent.target,intent.volume));
   RefreshConfigurationHealth(false);
   if(g_config_blocked) { reason=g_config_reason; return false; }
   if(!g_runtime_trading_enabled) { reason="RUNTIME_TRADING_DISABLED"; return false; }
   if(g_entries_paused) { reason="MANUAL_ENTRY_PAUSE"; return false; }
   if(!TerminalInfoInteger(TERMINAL_CONNECTED)) { reason="TERMINAL_DISCONNECTED"; return false; }
   if(!TerminalInfoInteger(TERMINAL_TRADE_ALLOWED) || !MQLInfoInteger(MQL_TRADE_ALLOWED))
     { reason="TRADING_PERMISSION_DISABLED"; return false; }
   if(!AccountInfoInteger(ACCOUNT_TRADE_ALLOWED) || !AccountInfoInteger(ACCOUNT_TRADE_EXPERT))
     { reason="ACCOUNT_EXPERT_TRADE_DISABLED"; return false; }
   if(!MarketOpen()) { reason="MARKET_CLOSED_OR_STALE_TICK"; return false; }
   if(!SpreadAllowed()) { reason="SPREAD_TOO_WIDE_FOR_ATR"; return false; }
   if(g_stats.blocked) { reason=g_stats.reason; return false; }
   if(InpRequireFullMTFAlignment && !FullMTFAligned(intent.direction))
     { reason="MTF_FULL_ALIGNMENT_REQUIRED"; return false; }
   if(CountOwnPositions()>=InpMaxOpenPositions) { reason="MAX_OPEN_POSITIONS"; return false; }
   if(HasOwnPositionForSymbol(_Symbol)) { reason="SYMBOL_POSITION_ALREADY_OPEN"; return false; }
   if(!CurrencyExposureAllowed(reason)) return false;
   if(!CheckNews(reason)) return false;
   if(!StopsRespectBroker(intent,reason)) return false;
   ENUM_SYMBOL_TRADE_MODE mode=(ENUM_SYMBOL_TRADE_MODE)SymbolInfoInteger(_Symbol,SYMBOL_TRADE_MODE);
   if(mode==SYMBOL_TRADE_MODE_DISABLED || mode==SYMBOL_TRADE_MODE_CLOSEONLY)
     { reason="SYMBOL_TRADE_MODE_BLOCK"; return false; }
   if(mode==SYMBOL_TRADE_MODE_LONGONLY && intent.direction==DIR_SELL) { reason="SYMBOL_LONG_ONLY"; return false; }
   if(mode==SYMBOL_TRADE_MODE_SHORTONLY && intent.direction==DIR_BUY) { reason="SYMBOL_SHORT_ONLY"; return false; }
   ZeroMemory(request); ZeroMemory(check);
   request.action=TRADE_ACTION_DEAL; request.magic=(ulong)g_magic; request.symbol=_Symbol;
   request.volume=intent.volume; request.type=(intent.direction==DIR_BUY ? ORDER_TYPE_BUY : ORDER_TYPE_SELL);
   request.price=intent.entry;
   request.sl=(InitialBrokerStopEnabled() ? intent.stop : 0.0);
   request.tp=intent.target;
   request.deviation=(ulong)MathMax(0,InpMaxDeviationPoints); request.type_filling=FillingMode(); request.type_time=ORDER_TIME_GTC;
   request.comment=intent.tag;
   ResetLastError();
   if(!OrderCheck(request,check)) { reason=StringFormat("ORDER_CHECK_CALL_FAILED_%d",GetLastError()); return false; }
   LogEvent("ORDER_CHECK_RESULT",StringFormat("retcode=%u|comment=%s|balance=%.2f|equity=%.2f|projected_profit=%.2f|margin=%.2f|margin_free=%.2f|margin_level=%.2f|action=%d|order_type=%d|filling=%d|volume=%.4f|price=%.10f|sl=%.10f|tp=%.10f|last_error=%d",
            check.retcode,check.comment,check.balance,check.equity,check.profit,check.margin,
            check.margin_free,check.margin_level,(int)request.action,(int)request.type,(int)request.type_filling,
            request.volume,request.price,request.sl,request.tp,GetLastError()));
   // MqlTradeCheckResult is not MqlTradeResult: the official OrderCheck example
   // reports retcode=0 for a successful check. The boolean return above proves
   // that the check call itself succeeded; OrderSend still supplies the final
   // broker/tester execution retcode and remains fail-closed.
   bool check_accepted=(check.retcode==0 || check.retcode==TRADE_RETCODE_DONE ||
                        check.retcode==TRADE_RETCODE_PLACED);
   if(!check_accepted)
     { reason=StringFormat("ORDER_CHECK_REJECTED_%u",check.retcode); return false; }
   if(check.margin_level>0.0 && check.margin_level<InpMinimumMarginLevel)
     { reason="PROJECTED_MARGIN_LEVEL_TOO_LOW"; return false; }
   reason="EXECUTION_APPROVED"; return true;
  }

bool AcceptedRetcode(const uint code)
  { return code==TRADE_RETCODE_DONE || code==TRADE_RETCODE_DONE_PARTIAL || code==TRADE_RETCODE_PLACED; }

string TradeCSVHeader()
  {
   return "ea_name;release;version;run_id;server_time;local_time;magic;account_mode;symbol;asset_class;timeframe;profile;event;setup;direction;signal_anchor;executable_entry_price;entry_drift_atr;planned_stop;broker_stop_at_entry;target;target_mode;calculated_volume;executable_volume;risk_budget_money;effective_risk_money;effective_risk_percent;expected_gross_profit;expected_r;reason;check_or_trade_retcode;order_ticket;deal_ticket;position_id;execution_price;deal_entry;deal_type;deal_reason;deal_volume;deal_profit;commission;swap;fee;deal_net;position_final_net;position_result;classification_uses_net_result";
  }

void EnsureNexusCSVFiles()
  {
   if(InpEnableAuditCSV) CSVEnsureFile(CSVSubjectFile("Audit"),AuditCSVHeader(),"Audit");
   if(InpEnableCSV && InpEnableCandleCSV) CSVEnsureFile(CSVSubjectFile("Candles"),CandleCSVHeader(),"Candles");
   if(InpEnableCSV) CSVEnsureFile(CSVSubjectFile("Trades"),TradeCSVHeader(),"Trades");
  }

void WriteTradeCSV(const string event_name,const TradeIntent &intent,const string reason,const uint retcode,
                   const ulong order_ticket,const ulong deal_ticket,const double execution_price)
  {
   if(!InpEnableCSV) return;
   string row="";
   CSVAdd(row,NMX_EA_NAME); CSVAdd(row,NMX_RELEASE); CSVAdd(row,NMX_VERSION); CSVAdd(row,g_run_id);
   CSVAdd(row,TimeToString(TimeTradeServer(),TIME_DATE|TIME_SECONDS)); CSVAdd(row,TimeToString(TimeLocal(),TIME_DATE|TIME_SECONDS));
   CSVAddI(row,g_magic); CSVAdd(row,AccountModeText()); CSVAdd(row,_Symbol); CSVAdd(row,g_symbol.asset_class);
   CSVAdd(row,TimeframeShort(g_profile.tf)); CSVAdd(row,g_profile.name); CSVAdd(row,event_name);
   CSVAdd(row,SetupText(intent.setup)); CSVAdd(row,DirectionText(intent.direction));
   CSVAddD(row,intent.signal_anchor,g_symbol.digits); CSVAddD(row,intent.entry,g_symbol.digits); CSVAddD(row,intent.drift_atr,6);
   CSVAddD(row,intent.stop,g_symbol.digits); CSVAddD(row,InitialBrokerStopEnabled() ? intent.stop : 0.0,g_symbol.digits);
   CSVAddD(row,intent.target,g_symbol.digits); CSVAdd(row,EnumToString(InpTargetMode)); CSVAddD(row,intent.calculated_volume,4);
   CSVAdd(row,intent.valid ? DoubleToString(intent.volume,4) : ""); CSVAddD(row,intent.risk_money,2);
   CSVAddD(row,intent.effective_risk_money,2); CSVAddD(row,intent.effective_risk_percent,6);
   CSVAddD(row,intent.expected_profit,2); CSVAddD(row,intent.expected_r,6); CSVAdd(row,reason); CSVAddI(row,retcode);
   CSVAddU(row,order_ticket); CSVAddU(row,deal_ticket); CSVAdd(row,""); CSVAddD(row,execution_price,g_symbol.digits);
   for(int i=0;i<12;i++) CSVAdd(row,"");
   CSVAppendLine(CSVSubjectFile("Trades"),TradeCSVHeader(),row,"Trades");
  }

void WriteTradeDealCSV(const string event_name,const ulong deal_ticket,const ulong position_id,
                       const ENUM_DEAL_ENTRY entry,const ENUM_DEAL_TYPE deal_type,const ENUM_DEAL_REASON deal_reason,
                       const double volume,const double price,const double profit,const double commission,
                       const double swap,const double fee,const double position_final_net=0.0,
                       const string position_result="")
  {
   if(!InpEnableCSV) return;
   string row="";
   CSVAdd(row,NMX_EA_NAME); CSVAdd(row,NMX_RELEASE); CSVAdd(row,NMX_VERSION); CSVAdd(row,g_run_id);
   CSVAdd(row,TimeToString(TimeTradeServer(),TIME_DATE|TIME_SECONDS)); CSVAdd(row,TimeToString(TimeLocal(),TIME_DATE|TIME_SECONDS));
   CSVAddI(row,g_magic); CSVAdd(row,AccountModeText()); CSVAdd(row,_Symbol); CSVAdd(row,g_symbol.asset_class);
   CSVAdd(row,TimeframeShort(g_profile.tf)); CSVAdd(row,g_profile.name); CSVAdd(row,event_name);
   for(int i=0;i<17;i++) CSVAdd(row,"");
   CSVAddI(row,0); CSVAddU(row,0); CSVAddU(row,deal_ticket); CSVAddU(row,position_id); CSVAddD(row,price,g_symbol.digits);
   CSVAdd(row,EnumToString(entry)); CSVAdd(row,EnumToString(deal_type)); CSVAdd(row,EnumToString(deal_reason));
   CSVAddD(row,volume,4); CSVAddD(row,profit,2); CSVAddD(row,commission,2); CSVAddD(row,swap,2); CSVAddD(row,fee,2);
   CSVAddD(row,profit+commission+swap+fee,2);
   CSVAdd(row,StringLen(position_result)>0 ? DoubleToString(position_final_net,2) : "");
   CSVAdd(row,position_result); CSVAdd(row,StringLen(position_result)>0 ? "true" : "");
   CSVAppendLine(CSVSubjectFile("Trades"),TradeCSVHeader(),row,"Trades");
  }

bool ExecuteCandidate()
  {
   if(!g_candidate.valid) return false;
   TradeIntent intent; string reason="";
   if(!CalculateIntent(g_candidate,intent,reason))
     {
      g_reason=reason; RememberExecutionGate(reason,intent);
      WriteTradeCSV("INTENT_REJECTED",intent,reason,0,0,0,0.0);
      LogEvent("INTENT_REJECTED",StringFormat("reason=%s|calculated_volume=%.4f|executable_volume=null|requested_stop_money=%.2f|risk_budget_money=%.2f|effective_risk_money=%.2f|effective_risk_percent=%.4f|hard_max_risk_money=%.2f|hard_max_risk_percent=%.4f",
               reason,intent.calculated_volume,intent.requested_stop_money,intent.risk_money,
               intent.effective_risk_money,intent.effective_risk_percent,
               intent.hard_max_risk_money,InpHardMaxRiskPercent));
      ClearCandidate(reason); g_state=ST_COOLDOWN; return false;
     }
   MqlTradeRequest request; MqlTradeCheckResult check;
   if(!Preflight(intent,request,check,reason))
     {
      g_reason=reason; RememberExecutionGate(reason,intent);
      WriteTradeCSV("PREFLIGHT_REJECTED",intent,reason,check.retcode,0,0,0.0);
      LogEvent("PREFLIGHT_REJECTED",StringFormat("reason=%s|spread_points=%.1f|spread_atr=%.4f|spread_limit_atr=%.4f|spread_baseline_atr=%.4f|spread_samples=%d|spread_mode=%s|calculated_volume=%.4f|executable_volume=null",
               reason,g_last_spread_points,g_last_spread_atr,g_effective_spread_atr_limit,
               g_adaptive_spread_baseline,g_spread_sample_count,SpreadLearningText(),intent.calculated_volume));
      ClearCandidate(reason); g_state=ST_COOLDOWN; return false;
     }
   g_last_gate_reason=""; g_last_gate_detail=""; g_last_gate_time=0;
   LogEvent("INTENT_CREATED",StringFormat("signal_anchor=%.10f|executable_entry_price=%.10f|planned_stop=%.10f|broker_stop_at_entry=%.10f|target=%.10f|target_mode=%s|protection_mode=%s|hard_risk_enforced_at_entry=%s|expected_gross_profit=%.2f|expected_r=%.3f|calculated_volume=%.4f|executable_volume=%.4f",
            intent.signal_anchor,intent.entry,intent.stop,InitialBrokerStopEnabled() ? intent.stop : 0.0,
            intent.target,EnumToString(InpTargetMode),ProtectionModeText(),BoolText(HardRiskEnforcedAtEntry()),
            intent.expected_profit,intent.expected_r,intent.calculated_volume,intent.volume));
   g_pending_reference_stop=intent.stop;
   g_pending_reference_risk=MathAbs(intent.entry-intent.stop);
   g_state=ST_ORDER_PENDING; MqlTradeResult result; ZeroMemory(result); ResetLastError();
   bool sent=OrderSend(request,result); bool accepted=sent && AcceptedRetcode(result.retcode);
   WriteTradeCSV(accepted ? "ORDER_ACCEPTED" : "ORDER_REJECTED",intent,result.comment,result.retcode,
                 result.order,result.deal,result.price);
   LogEvent("ORDER_RESULT",StringFormat("sent=%s|accepted=%s|retcode=%u|order=%I64u|deal=%I64u|price=%.10f|comment=%s|last_error=%d",
            BoolText(sent),BoolText(accepted),result.retcode,result.order,result.deal,result.price,result.comment,GetLastError()));
   g_last_trade_bar=g_rates[0].time;
   if(accepted)
     {
      g_reason="ORDER_ACCEPTED"; g_state=(result.deal>0 ? ST_IN_POSITION : ST_ORDER_PENDING);
      StoreInitialRiskForNewPositions();
      ClearCandidate(""); return true;
     }
   g_pending_reference_stop=0.0; g_pending_reference_risk=0.0;
   g_reason=StringFormat("ORDER_REJECTED_%u",result.retcode); ClearCandidate(g_reason); g_state=ST_COOLDOWN; return false;
  }

bool LoadPosition(const ulong ticket,PositionInfoNMX &p)
  {
   ZeroMemory(p); if(!PositionSelectByTicket(ticket)) return false;
   long magic=PositionGetInteger(POSITION_MAGIC);
   if(PositionGetString(POSITION_SYMBOL)!=_Symbol || !IsNexusMagic(magic)) return false;
   p.valid=true; p.ticket=ticket; p.magic=magic;
   p.comment=PositionGetString(POSITION_COMMENT);
   p.origin_tf=PositionOriginTimeframe(magic,p.comment);
   double stored_origin=ReadPositionState(p,"ORIGIN_TF",(double)p.origin_tf);
   ENUM_TIMEFRAMES restored_origin=(ENUM_TIMEFRAMES)(int)stored_origin;
   if(restored_origin==PERIOD_M1 || restored_origin==PERIOD_M5 || restored_origin==PERIOD_M30)
      p.origin_tf=restored_origin;
   else WritePositionState(p,"ORIGIN_TF",(double)p.origin_tf);
   p.type=(ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE);
   p.identifier=(ulong)PositionGetInteger(POSITION_IDENTIFIER);
   p.volume=PositionGetDouble(POSITION_VOLUME); p.open_price=PositionGetDouble(POSITION_PRICE_OPEN);
   p.stop=PositionGetDouble(POSITION_SL); p.target=PositionGetDouble(POSITION_TP);
   p.profit=PositionGetDouble(POSITION_PROFIT); p.swap=PositionGetDouble(POSITION_SWAP);
   p.open_time=(datetime)PositionGetInteger(POSITION_TIME); return true;
  }

double InitialRiskDistance(const PositionInfoNMX &p)
  {
   double stored=ReadPositionState(p,"RISK",0.0);
   if(Positive(stored)) return stored;
   double inferred=MathAbs(p.open_price-p.stop);
   if(Positive(inferred)) { WritePositionState(p,"RISK",inferred); return inferred; }
   return 0.0;
  }

double PositionR(const PositionInfoNMX &p,const double risk)
  {
   if(!Positive(risk)) return 0.0; MqlTick tick; if(!SymbolInfoTick(_Symbol,tick)) return 0.0;
   return (p.type==POSITION_TYPE_BUY ? (tick.bid-p.open_price)/risk : (p.open_price-tick.ask)/risk);
  }

bool StopImproves(const PositionInfoNMX &p,const double stop)
  {
   MqlTick tick; if(!SymbolInfoTick(_Symbol,tick) || !Positive(stop)) return false;
   double minimum=(double)MathMax(g_symbol.stops_level,g_symbol.freeze_level)*g_symbol.point;
   if(p.type==POSITION_TYPE_BUY)
     {
      if(stop>=tick.bid-minimum) return false;
      if(Positive(p.stop) && stop<=p.stop+g_symbol.tick_size*0.25) return false;
     }
   else
     {
      if(stop<=tick.ask+minimum) return false;
      if(Positive(p.stop) && stop>=p.stop-g_symbol.tick_size*0.25) return false;
     }
   return true;
  }

bool ModifyPosition(const PositionInfoNMX &p,const double raw_stop,const double raw_target,const string reason)
  {
   double stop=NormalizePriceSide(raw_stop,p.type==POSITION_TYPE_SELL);
   double target=(Positive(raw_target) ? NormalizePrice(raw_target) : 0.0);
   if(!StopImproves(p,stop)) return false;
   MqlTradeRequest req; MqlTradeResult res; MqlTradeCheckResult check;
   ZeroMemory(req); ZeroMemory(res); ZeroMemory(check);
   req.action=TRADE_ACTION_SLTP; req.magic=(ulong)p.magic; req.position=p.ticket; req.symbol=_Symbol;
   req.sl=stop; req.tp=target;
   if(!OrderCheck(req,check))
     { LogEvent("TRAIL_UPDATE_REJECTED",StringFormat("ticket=%I64u|reason=%s|check=%u",p.ticket,reason,check.retcode)); return false; }
   bool sent=OrderSend(req,res); bool accepted=sent && (res.retcode==TRADE_RETCODE_DONE || res.retcode==TRADE_RETCODE_NO_CHANGES);
   LogEvent(accepted ? "POSITION_MODIFIED" : "TRAIL_UPDATE_REJECTED",
            StringFormat("ticket=%I64u|reason=%s|old_sl=%.10f|new_sl=%.10f|old_tp=%.10f|new_tp=%.10f|retcode=%u",
            p.ticket,reason,p.stop,stop,p.target,target,res.retcode));
   return accepted;
  }

bool ClosePosition(const PositionInfoNMX &p,const string reason)
  {
   MqlTick tick; if(!SymbolInfoTick(_Symbol,tick)) return false;
   MqlTradeRequest req; MqlTradeResult res; MqlTradeCheckResult check;
   ZeroMemory(req); ZeroMemory(res); ZeroMemory(check);
   req.action=TRADE_ACTION_DEAL; req.magic=(ulong)p.magic; req.position=p.ticket; req.symbol=_Symbol;
   req.volume=p.volume; req.type=(p.type==POSITION_TYPE_BUY ? ORDER_TYPE_SELL : ORDER_TYPE_BUY);
   req.price=(p.type==POSITION_TYPE_BUY ? tick.bid : tick.ask); req.deviation=(ulong)MathMax(0,InpMaxDeviationPoints);
   req.type_filling=FillingMode(); req.type_time=ORDER_TIME_GTC; req.comment="NMX_"+reason;
   if(!OrderCheck(req,check)) { LogEvent("POSITION_CLOSE_REJECTED",StringFormat("reason=%s|check=%u",reason,check.retcode)); return false; }
   bool sent=OrderSend(req,res); bool accepted=sent && AcceptedRetcode(res.retcode);
   LogEvent(accepted ? "POSITION_CLOSE_SENT" : "POSITION_CLOSE_REJECTED",StringFormat("ticket=%I64u|reason=%s|retcode=%u",p.ticket,reason,res.retcode));
   return accepted;
  }

double ATRForTimeframe(const ENUM_TIMEFRAMES tf)
  {
   if(tf==g_profile.tf && Positive(g_atr)) return g_atr;
   for(int i=0;i<3;i++)
      if(g_mtf[i].valid && g_mtf[i].timeframe==tf && Positive(g_mtf[i].atr)) return g_mtf[i].atr;
   MqlRates bars[]; ArraySetAsSeries(bars,true);
   int period=MathMax(2,InpATRPeriod);
   if(CopyRates(_Symbol,tf,0,period+2,bars)<period+2) return 0.0;
   double total=0.0;
   for(int i=1;i<=period;i++)
     {
      double previous=bars[i+1].close;
      total+=MathMax(bars[i].high-bars[i].low,
                     MathMax(MathAbs(bars[i].high-previous),MathAbs(bars[i].low-previous)));
     }
   return total/period;
  }

bool IsPivotLowInRates(const MqlRates &bars[],const int shift,const int strength)
  {
   if(shift-strength<0 || shift+strength>=ArraySize(bars)) return false;
   for(int j=1;j<=strength;j++)
      if(bars[shift].low>=bars[shift-j].low || bars[shift].low>bars[shift+j].low) return false;
   return true;
  }

bool IsPivotHighInRates(const MqlRates &bars[],const int shift,const int strength)
  {
   if(shift-strength<0 || shift+strength>=ArraySize(bars)) return false;
   for(int j=1;j<=strength;j++)
      if(bars[shift].high<=bars[shift-j].high || bars[shift].high<bars[shift+j].high) return false;
   return true;
  }

bool StructureTrailingStop(const PositionInfoNMX &p,double &stop)
  {
   stop=0.0; int strength=MathMax(1,InpSwingStrength);
   MqlRates bars[]; ArraySetAsSeries(bars,true);
   if(CopyRates(_Symbol,p.origin_tf,0,90,bars)<strength*2+10) return false;
   double atr=ATRForTimeframe(p.origin_tf); if(!Positive(atr)) return false;
   if(p.type==POSITION_TYPE_BUY)
     {
      for(int i=strength+1;i<MathMin(80,ArraySize(bars)-strength);i++)
         if(IsPivotLowInRates(bars,i,strength)) { stop=bars[i].low-InpStopBufferATR*atr; return true; }
     }
   else
     {
      for(int i=strength+1;i<MathMin(80,ArraySize(bars)-strength);i++)
         if(IsPivotHighInRates(bars,i,strength)) { stop=bars[i].high+InpStopBufferATR*atr; return true; }
     }
   return false;
  }

int MaxBarsInTradeForTimeframe(const ENUM_TIMEFRAMES tf)
  {
   if(InpProfileMode==PROFILE_MANUAL && tf==g_profile.tf) return InpManualMaxBarsInTrade;
   if(tf==PERIOD_M1) return 20;
   if(tf==PERIOD_M5) return 36;
   if(tf==PERIOD_M30) return 24;
   return InpManualMaxBarsInTrade;
  }

bool MoneyTrailStop(const PositionInfoNMX &p,const double desired_profit,double &stop)
  {
   ENUM_ORDER_TYPE type=(p.type==POSITION_TYPE_BUY ? ORDER_TYPE_BUY : ORDER_TYPE_SELL);
   double paid_costs=0.0;
   if(HistorySelectByPosition(p.identifier))
     {
      for(int i=0;i<HistoryDealsTotal();i++)
        {
         ulong deal=HistoryDealGetTicket(i); if(deal==0) continue;
         paid_costs+=HistoryDealGetDouble(deal,DEAL_COMMISSION)+HistoryDealGetDouble(deal,DEAL_FEE);
        }
     }
   double estimated_round_trip_costs=(paid_costs<0.0 ? paid_costs*2.0 : paid_costs);
   double required_gross=desired_profit-p.swap-estimated_round_trip_costs;
   return PriceForMoney(type,p.volume,p.open_price,MathMax(0.01,required_gross),true,stop);
  }

double PositionNetEstimate(const PositionInfoNMX &p)
  {
   double paid_costs=0.0;
   if(HistorySelectByPosition(p.identifier))
     {
      for(int i=0;i<HistoryDealsTotal();i++)
        {
         ulong deal=HistoryDealGetTicket(i); if(deal==0) continue;
         paid_costs+=HistoryDealGetDouble(deal,DEAL_COMMISSION)+HistoryDealGetDouble(deal,DEAL_FEE);
        }
     }
   return p.profit+p.swap+paid_costs;
  }

bool PlannedStopForPosition(const PositionInfoNMX &p,double &stop)
  {
   stop=ReadPositionState(p,"PLANNED_SL",0.0);
   if(Positive(stop)) return true;
   if(Positive(p.stop))
     {
      stop=p.stop;
      WritePositionState(p,"PLANNED_SL",stop);
      return true;
     }
   if(InpStopMode==STOP_MONEY && Positive(InpStopMoney))
     {
      ENUM_ORDER_TYPE type=(p.type==POSITION_TYPE_BUY ? ORDER_TYPE_BUY : ORDER_TYPE_SELL);
      if(PriceForMoney(type,p.volume,p.open_price,InpStopMoney,false,stop) && Positive(stop))
        {
         WritePositionState(p,"PLANNED_SL",stop);
         return true;
        }
     }
   return false;
  }

bool PlannedStopAlreadyBreached(const PositionInfoNMX &p,const double stop)
  {
   MqlTick tick; if(!SymbolInfoTick(_Symbol,tick)) return false;
   if(p.type==POSITION_TYPE_BUY) return tick.bid<=stop;
   return tick.ask>=stop;
  }

void ResetNegativeTimer(const PositionInfoNMX &p,const string event_name,const double current_profit)
  {
   datetime negative_since=(datetime)(long)ReadPositionState(p,"NEGATIVE_SINCE",0.0);
   if(negative_since<=0) return;
   long elapsed=MathMax(0,(long)(TimeTradeServer()-negative_since));
   WritePositionState(p,"NEGATIVE_SINCE",0.0);
   WritePositionState(p,"NEGATIVE_LAST_SEEN",0.0);
   WritePositionState(p,"NEGATIVE_LOG_BUCKET",-1.0);
   LogEvent(event_name,StringFormat("ticket=%I64u|origin_tf=%s|elapsed_seconds=%d|net_profit=%.2f",
            p.ticket,TimeframeShort(p.origin_tf),elapsed,current_profit));
  }

void ManageDelayedProtection(const PositionInfoNMX &p,const double current_profit,const bool trail_active)
  {
   if(trail_active || InpProtectionMode==PROTECTION_IMMEDIATE) return;
   if(InpProtectionMode==PROTECTION_NONE)
     {
      if(!Positive(p.stop) && ReadPositionState(p,"UNPROTECTED_LOGGED",0.0)<0.5)
        {
         WritePositionState(p,"UNPROTECTED_LOGGED",1.0);
         LogEvent("POSITION_UNPROTECTED",StringFormat("ticket=%I64u|origin_tf=%s|risk_limit_guaranteed=false",
                  p.ticket,TimeframeShort(p.origin_tf)));
        }
      return;
     }

   if(Positive(p.stop))
     {
      WritePositionState(p,"DELAYED_STOP_ACTIVE",1.0);
      return;
     }

   datetime now=TimeTradeServer();
   datetime negative_since=(datetime)(long)ReadPositionState(p,"NEGATIVE_SINCE",0.0);
   datetime last_seen=(datetime)(long)ReadPositionState(p,"NEGATIVE_LAST_SEEN",0.0);
   if(current_profit>=-0.005)
     {
      if(InpResetNegativeTimerOnRecovery)
         ResetNegativeTimer(p,"NEGATIVE_TIMER_RESET_RECOVERY",current_profit);
      return;
     }

   long monitoring_gap=(last_seen>0 ? (long)(now-last_seen) : 0);
   long maximum_gap=MathMax(30,MathMax(1,InpTimerSeconds)*4);
   if(negative_since>0 && monitoring_gap>maximum_gap)
     {
      ResetNegativeTimer(p,"NEGATIVE_TIMER_RESET_MONITOR_GAP",current_profit);
      negative_since=0;
     }
   if(negative_since<=0)
     {
      negative_since=now;
      WritePositionState(p,"NEGATIVE_SINCE",(double)negative_since);
      WritePositionState(p,"NEGATIVE_LOG_BUCKET",0.0);
      LogEvent("NEGATIVE_TIMER_STARTED",StringFormat("ticket=%I64u|origin_tf=%s|delay_minutes=%d|net_profit=%.2f",
               p.ticket,TimeframeShort(p.origin_tf),DelayedStopMinutes(p.origin_tf),current_profit));
     }
   WritePositionState(p,"NEGATIVE_LAST_SEEN",(double)now);

   long elapsed=MathMax(0,(long)(now-negative_since));
   long required=(long)DelayedStopMinutes(p.origin_tf)*60;
   int bucket=(int)(elapsed/60);
   int last_bucket=(int)ReadPositionState(p,"NEGATIVE_LOG_BUCKET",-1.0);
   if(bucket>last_bucket)
     {
      WritePositionState(p,"NEGATIVE_LOG_BUCKET",(double)bucket);
      LogEvent("NEGATIVE_TIMER_PROGRESS",StringFormat("ticket=%I64u|origin_tf=%s|elapsed_seconds=%d|required_seconds=%d|remaining_seconds=%d|net_profit=%.2f",
               p.ticket,TimeframeShort(p.origin_tf),elapsed,required,MathMax(0,required-elapsed),current_profit));
     }
   if(elapsed<required) return;

   double planned_stop=0.0;
   if(!PlannedStopForPosition(p,planned_stop))
     {
      LogEvent("DELAYED_STOP_REJECTED",StringFormat("ticket=%I64u|reason=PLANNED_STOP_UNAVAILABLE",p.ticket));
      return;
     }
   if(PlannedStopAlreadyBreached(p,planned_stop))
     {
      if(ReadPositionState(p,"DELAYED_BREACH_LOGGED",0.0)<0.5)
        {
         WritePositionState(p,"DELAYED_BREACH_LOGGED",1.0);
         LogEvent("DELAYED_STOP_ALREADY_BREACHED",StringFormat("ticket=%I64u|planned_sl=%.10f|net_profit=%.2f|action=MARKET_CLOSE",
                  p.ticket,planned_stop,current_profit));
        }
      ClosePosition(p,"DELAYED_STOP_ALREADY_BREACHED");
      return;
     }
   bool modified=ModifyPosition(p,planned_stop,p.target,"DELAYED_STOP_ACTIVATION");
   if(modified)
     {
      WritePositionState(p,"DELAYED_STOP_ACTIVE",1.0);
      LogEvent("DELAYED_STOP_ACTIVATED",StringFormat("ticket=%I64u|origin_tf=%s|elapsed_seconds=%d|broker_sl=%.10f|net_profit=%.2f",
               p.ticket,TimeframeShort(p.origin_tf),elapsed,planned_stop,current_profit));
     }
  }

void ManagePosition(const PositionInfoNMX &p,const bool new_bar)
  {
   double risk=InitialRiskDistance(p); double current_r=PositionR(p,risk);
   bool trail_active=ReadPositionState(p,"TRAIL",0.0)>0.5;
   double current_profit=PositionNetEstimate(p);
   double peak=ReadPositionState(p,"PEAK",current_profit);
   if(current_profit>peak) { peak=current_profit; WritePositionState(p,"PEAK",peak); }
   double trough=ReadPositionState(p,"TROUGH",current_profit);
   if(current_profit<trough) { trough=current_profit; WritePositionState(p,"TROUGH",trough); }

   ManageDelayedProtection(p,current_profit,trail_active);

   if(InpUseBreakEven && current_r>=InpBreakEvenTriggerR)
     {
      double be=(p.type==POSITION_TYPE_BUY ? p.open_price+InpBreakEvenOffsetTicks*g_symbol.tick_size :
                                             p.open_price-InpBreakEvenOffsetTicks*g_symbol.tick_size);
      ModifyPosition(p,be,p.target,"BREAK_EVEN");
     }

   if(InpUseTrailing)
     {
      bool activate=false;
      if(InpTrailingMode==TRAIL_MONEY) activate=current_profit>=InpTrailingActivationMoney;
      else if(InpTrailingMode==TRAIL_POINTS)
        {
         MqlTick tick; if(SymbolInfoTick(_Symbol,tick))
           {
            double favorable=(p.type==POSITION_TYPE_BUY ? tick.bid-p.open_price : p.open_price-tick.ask);
            activate=favorable/g_symbol.point>=InpTrailingActivationPoints;
           }
        }
      else activate=current_r>=InpTrailingActivationATR;
      if(activate && !trail_active && ReadPositionState(p,"TRAIL_THRESHOLD_LOGGED",0.0)<0.5)
        {
         WritePositionState(p,"TRAIL_THRESHOLD_LOGGED",1.0);
         LogEvent("TRAIL_THRESHOLD_REACHED",StringFormat("ticket=%I64u|origin_tf=%s|mode=%s|net_profit=%.2f|broker_sl_before=%.10f",
                  p.ticket,TimeframeShort(p.origin_tf),EnumToString(InpTrailingMode),current_profit,p.stop));
        }
      bool manage_trailing=trail_active || activate;
      if(manage_trailing)
        {
         double proposed=0.0; bool have=false; bool persist_money_lock=false;
         double pending_money_lock=0.0; MqlTick tick;
         if(InpTrailingMode==TRAIL_MONEY)
           {
             double lock=MathMax(InpTrailingMinimumLockMoney,peak-InpTrailingDistanceMoney);
             double last_lock=ReadPositionState(p,"LOCK",-DBL_MAX);
             if(lock>=last_lock+InpTrailingStepMoney-1e-8)
               {
                have=MoneyTrailStop(p,lock,proposed);
                if(have) { persist_money_lock=true; pending_money_lock=lock; }
               }
           }
         else if(InpTrailingMode==TRAIL_POINTS && SymbolInfoTick(_Symbol,tick))
           {
            proposed=(p.type==POSITION_TYPE_BUY ? tick.bid-InpTrailingDistancePoints*g_symbol.point :
                                                  tick.ask+InpTrailingDistancePoints*g_symbol.point); have=true;
           }
         else if(InpTrailingMode==TRAIL_ATR && SymbolInfoTick(_Symbol,tick))
           {
            double origin_atr=ATRForTimeframe(p.origin_tf);
            if(Positive(origin_atr))
              { proposed=(p.type==POSITION_TYPE_BUY ? tick.bid-InpTrailingDistanceATR*origin_atr : tick.ask+InpTrailingDistanceATR*origin_atr); have=true; }
           }
         else if(InpTrailingMode==TRAIL_STRUCTURE) have=StructureTrailingStop(p,proposed);
         if(have && Positive(p.stop))
           {
            double required_step=0.0;
            if(InpTrailingMode==TRAIL_POINTS) required_step=InpTrailingStepPoints*g_symbol.point;
            else if(InpTrailingMode==TRAIL_ATR) required_step=InpTrailingStepATR*ATRForTimeframe(p.origin_tf);
            if(required_step>0.0 && MathAbs(proposed-p.stop)<required_step) have=false;
           }
          double next_target=p.target;
          if(InpTargetMode==TARGET_MONEY_THEN_TRAILING) next_target=0.0;
          if(have)
            {
             bool modified=ModifyPosition(p,proposed,next_target,"TRAIL_"+EnumToString(InpTrailingMode));
             // Never advance the persisted lock before the broker accepts the
             // SL/TP change. Otherwise a transient rejection suppresses the
             // retry and can leave the original TP/SL unmanaged.
             if(modified)
               {
                if(persist_money_lock) WritePositionState(p,"LOCK",pending_money_lock);
                if(!trail_active)
                  {
                   WritePositionState(p,"TRAIL",1.0);
                   trail_active=true;
                   LogEvent("TRAIL_PROTECTION_ACTIVE",StringFormat("ticket=%I64u|origin_tf=%s|net_profit=%.2f|original_sl=%.10f|trailing_sl=%.10f|original_tp=%.10f|tp_after=%.10f|result=PROFIT_PROTECTED",
                            p.ticket,TimeframeShort(p.origin_tf),current_profit,p.stop,proposed,p.target,next_target));
                  }
               }
            }
         }
     }

   if(InpUseTimeStop && (new_bar || p.origin_tf!=g_profile.tf))
     {
      int bars=iBarShift(_Symbol,p.origin_tf,p.open_time,false);
      int maximum=MaxBarsInTradeForTimeframe(p.origin_tf);
      if(bars>=maximum) ClosePosition(p,"TIME_STOP");
     }
  }

int ManagePositions(const bool new_bar)
  {
   int count=0;
   for(int i=PositionsTotal()-1;i>=0;i--)
     {
      ulong ticket=PositionGetTicket(i); if(ticket==0) continue;
      PositionInfoNMX p; if(!LoadPosition(ticket,p)) continue;
      count++; ManagePosition(p,new_bar);
     }
   if(count>0) g_state=ST_IN_POSITION;
   return count;
  }

void StoreInitialRiskForNewPositions()
  {
   bool consumed_pending=false;
   for(int i=PositionsTotal()-1;i>=0;i--)
     {
      ulong ticket=PositionGetTicket(i); if(ticket==0) continue;
      PositionInfoNMX p; if(!LoadPosition(ticket,p)) continue;
      if(!HasPositionState(p,"ORIGIN_TF")) WritePositionState(p,"ORIGIN_TF",(double)p.origin_tf);
      double planned=ReadPositionState(p,"PLANNED_SL",0.0);
      if(!Positive(planned))
        {
         if(Positive(p.stop)) planned=p.stop;
         else if(Positive(g_pending_reference_stop))
           {
            planned=g_pending_reference_stop;
            consumed_pending=true;
           }
         else if(InpStopMode==STOP_MONEY && Positive(InpStopMoney))
           {
            ENUM_ORDER_TYPE type=(p.type==POSITION_TYPE_BUY ? ORDER_TYPE_BUY : ORDER_TYPE_SELL);
            PriceForMoney(type,p.volume,p.open_price,InpStopMoney,false,planned);
           }
         if(Positive(planned)) WritePositionState(p,"PLANNED_SL",planned);
        }
      if(!HasPositionState(p,"RISK"))
        {
         double risk=(Positive(g_pending_reference_risk) && consumed_pending ?
                      g_pending_reference_risk : MathAbs(p.open_price-planned));
         if(Positive(risk)) WritePositionState(p,"RISK",risk);
        }
      if(!HasPositionState(p,"OPEN_AUDITED"))
        {
         WritePositionState(p,"OPEN_AUDITED",1.0);
         LogEvent(Positive(p.stop) ? "POSITION_OPENED_WITH_SL" : "POSITION_OPENED_WITHOUT_SL",
                  StringFormat("ticket=%I64u|origin_tf=%s|protection_mode=%s|broker_sl=%.10f|planned_sl=%.10f|delay_minutes=%d",
                  p.ticket,TimeframeShort(p.origin_tf),ProtectionModeText(),p.stop,planned,DelayedStopMinutes(p.origin_tf)));
        }
     }
   if(consumed_pending)
     { g_pending_reference_stop=0.0; g_pending_reference_risk=0.0; }
  }

int SX(const int value)
  { return (int)MathRound(value*Clamp((double)InpPanelScalePercent,70.0,160.0)/100.0); }

int NativePanelYOffset()
  {
   // The MT5 one-click trading widget is native terminal UI, not a chart
   // object. No OBJPROP_ZORDER can draw over it, so reserve its top-left area.
   if(!InpAvoidNativeOneClickOverlay || InpPanelCorner!=CORNER_LEFT_UPPER) return 0;
   if(InpPanelX>=205 || !((bool)ChartGetInteger(0,CHART_SHOW_ONE_CLICK))) return 0;
   return MathMax(0,InpNativeTopOverlayHeight);
  }

int PanelY(const int y)
  { return InpPanelY+NativePanelYOffset()+SX(y); }

string O(const string suffix)
  { return g_prefix+"PNL_"+suffix; }

string L(const int index)
  { return g_prefix+StringFormat("LVL_%d",index); }

bool Rect(const string id,const int x,const int y,const int w,const int h,const color bg,const color border)
  {
   string name=O(id); if(ObjectFind(0,name)<0 && !ObjectCreate(0,name,OBJ_RECTANGLE_LABEL,0,0,0)) return false;
   ObjectSetInteger(0,name,OBJPROP_CORNER,InpPanelCorner); ObjectSetInteger(0,name,OBJPROP_XDISTANCE,InpPanelX+SX(x));
   ObjectSetInteger(0,name,OBJPROP_YDISTANCE,PanelY(y)); ObjectSetInteger(0,name,OBJPROP_XSIZE,SX(w));
   ObjectSetInteger(0,name,OBJPROP_YSIZE,SX(h)); ObjectSetInteger(0,name,OBJPROP_BGCOLOR,bg);
   ObjectSetInteger(0,name,OBJPROP_BORDER_COLOR,border); ObjectSetInteger(0,name,OBJPROP_BACK,false);
   ObjectSetInteger(0,name,OBJPROP_ZORDER,InpPanelZOrder); ObjectSetInteger(0,name,OBJPROP_SELECTABLE,false);
   ObjectSetInteger(0,name,OBJPROP_HIDDEN,true); return true;
  }

bool Label(const string id,const int x,const int y,const string value,const color c,const int size=8,const string font="Consolas")
  {
   string name=O(id); if(ObjectFind(0,name)<0 && !ObjectCreate(0,name,OBJ_LABEL,0,0,0)) return false;
   ObjectSetInteger(0,name,OBJPROP_CORNER,InpPanelCorner); ObjectSetInteger(0,name,OBJPROP_XDISTANCE,InpPanelX+SX(x));
   ObjectSetInteger(0,name,OBJPROP_YDISTANCE,PanelY(y)); ObjectSetInteger(0,name,OBJPROP_COLOR,c);
   ObjectSetInteger(0,name,OBJPROP_FONTSIZE,MathMax(6,SX(size))); ObjectSetString(0,name,OBJPROP_FONT,font);
   ObjectSetString(0,name,OBJPROP_TEXT,value); ObjectSetInteger(0,name,OBJPROP_BACK,false);
   ObjectSetInteger(0,name,OBJPROP_ZORDER,InpPanelZOrder+10); ObjectSetInteger(0,name,OBJPROP_SELECTABLE,false);
   ObjectSetInteger(0,name,OBJPROP_HIDDEN,true); return true;
  }

bool Button(const string id,const int x,const int y,const int w,const int h,const string value,const color bg,const color text_color)
  {
   string name=O(id); if(ObjectFind(0,name)<0 && !ObjectCreate(0,name,OBJ_BUTTON,0,0,0)) return false;
   ObjectSetInteger(0,name,OBJPROP_CORNER,InpPanelCorner); ObjectSetInteger(0,name,OBJPROP_XDISTANCE,InpPanelX+SX(x));
   ObjectSetInteger(0,name,OBJPROP_YDISTANCE,PanelY(y)); ObjectSetInteger(0,name,OBJPROP_XSIZE,SX(w));
   ObjectSetInteger(0,name,OBJPROP_YSIZE,SX(h)); ObjectSetInteger(0,name,OBJPROP_BGCOLOR,bg);
   ObjectSetInteger(0,name,OBJPROP_BORDER_COLOR,C_BORDER); ObjectSetInteger(0,name,OBJPROP_COLOR,text_color);
   ObjectSetInteger(0,name,OBJPROP_FONTSIZE,MathMax(6,SX(8))); ObjectSetString(0,name,OBJPROP_FONT,"Consolas");
   ObjectSetString(0,name,OBJPROP_TEXT,value); ObjectSetInteger(0,name,OBJPROP_BACK,false);
   ObjectSetInteger(0,name,OBJPROP_ZORDER,InpPanelZOrder+20); ObjectSetInteger(0,name,OBJPROP_HIDDEN,true); return true;
  }

void Block(const string id,const int y,const int h,const string title)
  {
   Rect(id+"_BG",2,y,NMX_PANEL_WIDTH-4,h,C_BLOCK,C_BORDER); Label(id+"_TITLE",8,y+4,title,C_BLUE,8);
  }

void BlockAt(const string id,const int x,const int y,const int w,const int h,const string title)
  {
   Rect(id+"_BG",x,y,w,h,C_BLOCK,C_BORDER); Label(id+"_TITLE",x+6,y+4,title,C_BLUE,8);
  }

color StateColor()
  {
   if(g_state==ST_BLOCKED) return C_RED;
   if(g_state==ST_PAUSED) return C_YELLOW;
   if(g_state==ST_IN_POSITION) return C_GREEN;
   if(g_state==ST_SIGNAL_READY || g_state==ST_PREFLIGHT) return C_CYAN;
   if(g_state==ST_WAIT_STRUCTURE || g_state==ST_WAIT_RETEST) return C_YELLOW;
   return C_TEXT;
  }

string NewsCountdown()
  {
   if(g_next_news_time<=0) return "";
   long seconds=(long)(g_next_news_time-TimeTradeServer());
   bool future=(seconds>=0); if(seconds<0) seconds=-seconds;
   return StringFormat("%s %02d:%02d:%02d",future ? "EM" : "HA",
                       (int)(seconds/3600),(int)((seconds%3600)/60),(int)(seconds%60));
  }

bool NewsBlocksNow()
  {
   if(!InpUseNewsFilter) return false;
   if(g_news_status=="PRE-BLACKOUT" || g_news_status=="POST-EVENT") return true;
   return g_news_status=="CALENDAR_UNAVAILABLE" && InpNewsFailMode==NEWS_FAIL_CLOSED;
  }

bool NewsWarningNow()
  {
   if(!InpUseNewsFilter || g_next_news_time<=TimeTradeServer()) return false;
   long seconds=(long)(g_next_news_time-TimeTradeServer());
   return seconds<=MathMax(0,InpNewsWarningMinutes)*60;
  }

string NewsPanelText()
  {
   if(!InpUseNewsFilter) return "NEWS: FILTRO DESATIVADO";
   if(g_news_status=="PRE-BLACKOUT")
      return StringFormat("NEWS: PAUSADO PRE-EVENTO | %s | %s",g_next_news_name,NewsCountdown());
   if(g_news_status=="POST-EVENT")
      return StringFormat("NEWS: PAUSADO POS-EVENTO | %s | %s",g_next_news_name,NewsCountdown());
   if(g_news_status=="CALENDAR_UNAVAILABLE")
      return InpNewsFailMode==NEWS_FAIL_CLOSED ? "NEWS: PAUSADO | CALENDARIO INDISPONIVEL" :
                                                "NEWS: ALERTA | CALENDARIO INDISPONIVEL / FAIL-OPEN";
   if(g_news_status=="TESTER_CALENDAR_BYPASS")
      return "NEWS: TESTER | CALENDARIO INDISPONIVEL / BYPASS AUDITADO";
   if(NewsWarningNow())
      return StringFormat("NEWS: ATENCAO PROXIMA | %s | %s",g_next_news_name,NewsCountdown());
   if(g_next_news_time>0)
      return StringFormat("NEWS: PROXIMA | %s | %s",g_next_news_name,NewsCountdown());
   return "NEWS: SEM EVENTO RELEVANTE NAS PROXIMAS 24H";
  }

string DirectionPT(const ENUM_NMX_DIRECTION direction)
  {
   if(direction==DIR_BUY) return "COMPRA";
   if(direction==DIR_SELL) return "VENDA";
   return "NEUTRA";
  }

string TrendDirectionPT(const ENUM_NMX_DIRECTION direction)
  {
   if(direction==DIR_BUY) return "ALTA";
   if(direction==DIR_SELL) return "BAIXA";
   return "NEUTRA";
  }

string BiasText(const int index)
  {
   if(index<0 || index>2 || !g_mtf[index].valid) return "SEM DADOS";
   if(g_mtf[index].confirmed) return TrendDirectionPT(g_mtf[index].direction);
   if(g_mtf[index].regime==REGIME_RANGE) return "LATERAL";
   if(g_mtf[index].direction==DIR_BUY) return "ALTA?";
   if(g_mtf[index].direction==DIR_SELL) return "BAIXA?";
   return "NEUTRA";
  }

color BiasColor(const int index)
  {
   if(index<0 || index>2 || !g_mtf[index].valid) return C_MUTED;
   if(!g_mtf[index].confirmed) return g_mtf[index].regime==REGIME_RANGE ? C_MUTED : C_YELLOW;
   return g_mtf[index].direction==DIR_BUY ? C_GREEN : C_RED;
  }

string MTFAlignmentText()
  {
   int aligned=0; ENUM_NMX_DIRECTION consensus=MTFConsensusDirection(aligned);
   if(aligned==3) return StringFormat("3/3 %s TOTAL",TrendDirectionPT(consensus));
   if(aligned==2) return StringFormat("2/3 %s PARCIAL",TrendDirectionPT(consensus));
   int buys=0,sells=0;
   for(int i=0;i<3;i++) if(g_mtf[i].valid && g_mtf[i].confirmed)
     { if(g_mtf[i].direction==DIR_BUY) buys++; else if(g_mtf[i].direction==DIR_SELL) sells++; }
   if(buys>0 && sells>0) return "DIVERGENTE ALTA/BAIXA";
   return "SEM CONSENSO";
  }

bool CurrentPosition(PositionInfoNMX &p)
  {
   for(int i=PositionsTotal()-1;i>=0;i--)
     { ulong ticket=PositionGetTicket(i); if(ticket>0 && LoadPosition(ticket,p)) return true; }
   ZeroMemory(p); return false;
  }

string DailyBlockText()
  {
   if(g_stats.reason=="DAILY_PROFIT_TARGET") return "PAUSADO | META DIARIA ATINGIDA";
   if(g_stats.reason=="DAILY_LOSS_MONEY" || g_stats.reason=="MAX_DAILY_LOSS") return "PAUSADO | STOP DIARIO ATINGIDO";
   if(g_stats.reason=="MAX_EQUITY_DRAWDOWN") return "PAUSADO | DRAWDOWN MAXIMO";
   if(g_stats.reason=="MAX_TRADES_PER_DAY") return "PAUSADO | LIMITE DE TRADES";
   if(g_stats.reason=="MAX_CONSECUTIVE_LOSSES") return "PAUSADO | PERDAS CONSECUTIVAS";
   return "PAUSADO | LIMITE DE RISCO";
  }

string MotorStatusText()
  {
   PositionInfoNMX position;
    if(CurrentPosition(position))
      return StringFormat("%s | %s %s ABERTA EM GESTAO",g_runtime_trading_enabled ? "ATIVO" : "DESATIVADO",
                           position.type==POSITION_TYPE_BUY ? "COMPRA" : "VENDA",TimeframeShort(position.origin_tf));
   if(g_config_blocked) return "PAUSADO | CONFIGURACAO INVALIDA";
   if(g_stats.blocked) return DailyBlockText();
   if(g_entries_paused) return "PAUSADO MANUALMENTE";
   if(NewsBlocksNow()) return g_news_status=="CALENDAR_UNAVAILABLE" ? "PAUSADO | CALENDARIO INDISPONIVEL" : "PAUSADO POR NOTICIA";

   if(g_candidate.valid)
     {
      string side=DirectionPT(g_candidate.direction);
      string prefix=(g_runtime_trading_enabled ? "ATIVO" : "DESATIVADO");
      if(g_state==ST_WAIT_STRUCTURE && g_live_prearmed)
         return StringFormat("%s | %s | SCORE LIVE PASSA | FECHA %ds",prefix,side,SecondsToCurrentBarClose());
      if(g_state==ST_WAIT_STRUCTURE) return StringFormat("%s | POSSIVEL %s | AGUARDA ESTRUTURA",prefix,side);
      if(g_state==ST_WAIT_RETEST) return StringFormat("%s | POSSIVEL %s | AGUARDA RETESTE",prefix,side);
      if(g_state==ST_SIGNAL_READY) return StringFormat("%s | %s PRONTA",prefix,side);
      if(g_state==ST_PREFLIGHT) return StringFormat("%s | VALIDANDO EXECUCAO",side);
      if(g_state==ST_ORDER_PENDING) return StringFormat("%s ENVIADA | AGUARDA CORRETORA",side);
     }

   int aligned=0; ENUM_NMX_DIRECTION consensus=MTFConsensusDirection(aligned);
   if(!g_runtime_trading_enabled && consensus!=DIR_NONE)
      return StringFormat("DESATIVADO | MODO ANALISE | VIES %s %d/3",DirectionPT(consensus),aligned);
   if(!g_runtime_trading_enabled) return "DESATIVADO | MODO ANALISE";
   if(consensus!=DIR_NONE) return StringFormat("ATIVO | AGUARDANDO %s | CONTEXTO %d/3",DirectionPT(consensus),aligned);
   return "ATIVO | AGUARDANDO | SEM CONSENSO MTF";
  }

color MotorStatusColor()
  {
   if(!g_runtime_trading_enabled) return C_RED;
   PositionInfoNMX position; if(CurrentPosition(position)) return C_GREEN;
   if(g_config_blocked) return C_RED;
   if(g_stats.blocked || NewsBlocksNow()) return C_RED;
   if(g_entries_paused) return C_YELLOW;
   if(g_candidate.valid && (g_state==ST_SIGNAL_READY || g_state==ST_PREFLIGHT)) return C_CYAN;
   if(g_candidate.valid) return C_YELLOW;
   int aligned=0; ENUM_NMX_DIRECTION consensus=MTFConsensusDirection(aligned);
   if(consensus==DIR_BUY) return C_GREEN;
   if(consensus==DIR_SELL) return C_RED;
   return C_TEXT;
  }

string ExecutionStatusText()
  { return g_runtime_trading_enabled ? "EXECUCAO ATIVA" : "EXECUCAO DESATIVADA"; }

color ExecutionStatusColor()
  { return g_runtime_trading_enabled ? C_GREEN : C_RED; }

string ShortDuration(const long seconds)
  {
   long safe=MathMax(0,seconds);
   long hours=safe/3600;
   long minutes=(safe%3600)/60;
   long secs=safe%60;
   if(hours>0) return StringFormat("%02d:%02d:%02d",(int)hours,(int)minutes,(int)secs);
   return StringFormat("%02d:%02d",(int)minutes,(int)secs);
  }

string PositionProtectionText(const PositionInfoNMX &p)
  {
   bool trail_active=ReadPositionState(p,"TRAIL",0.0)>0.5;
   if(trail_active)
      return StringFormat("TRAILING PROTEGE LUCRO | SL MOVEL %.*f",g_symbol.digits,p.stop);
   if(InpProtectionMode==PROTECTION_NONE)
      return "SEM STOP INICIAL | RISCO NAO LIMITADO";
   if(InpProtectionMode==PROTECTION_IMMEDIATE)
      return StringFormat("STOP IMEDIATO | SL BROKER %.*f",g_symbol.digits,p.stop);
   if(Positive(p.stop))
      return StringFormat("STOP ATRASADO ATIVO | SL %.*f",g_symbol.digits,p.stop);
   datetime since=(datetime)(long)ReadPositionState(p,"NEGATIVE_SINCE",0.0);
   if(since<=0) return StringFormat("STOP ATRASADO | AGUARDA NEGATIVO | %d MIN",DelayedStopMinutes(p.origin_tf));
   long required=(long)DelayedStopMinutes(p.origin_tf)*60;
   long elapsed=MathMax(0,(long)(TimeTradeServer()-since));
   return StringFormat("STOP ATIVA EM %s | NEGATIVO %s",ShortDuration(required-elapsed),ShortDuration(elapsed));
  }

string PositionDevelopmentState(const PositionInfoNMX &p,const double current_profit,const double peak)
  {
   if(ReadPositionState(p,"TRAIL",0.0)>0.5) return "LUCRO PROTEGIDO";
   if(InpUseTrailing && InpTrailingMode==TRAIL_MONEY && peak>=InpTrailingActivationMoney-0.005)
      return "GATILHO ATINGIDO / PROTECAO PENDENTE";
   if(current_profit<-0.005)
      return (peak>0.005 ? "REACAO FALHOU / SEM CONTINUIDADE" : "SEM CONTINUIDADE");
   if(current_profit>0.005) return "REACAO ABAIXO DO GATILHO";
   return "SEM DESLOCAMENTO";
  }

color PositionDevelopmentColor(const PositionInfoNMX &p,const double current_profit)
  {
   if(ReadPositionState(p,"TRAIL",0.0)>0.5) return C_GREEN;
   if(current_profit<-0.005) return C_RED;
   if(current_profit>0.005) return C_YELLOW;
   return C_TEXT;
  }

string PositionTrailProgressText(const PositionInfoNMX &p,const double current_profit)
  {
   if(ReadPositionState(p,"TRAIL",0.0)>0.5) return PositionProtectionText(p);
   string stop_state=(Positive(p.stop) ? "STOP ATIVO" : "STOP PENDENTE");
   if(!InpUseTrailing) return "TRAIL DESLIGADO | "+stop_state;
   if(InpTrailingMode!=TRAIL_MONEY) return "TRAIL AGUARDA GATILHO | "+stop_state;
   double remaining=MathMax(0.0,InpTrailingActivationMoney-current_profit);
   return StringFormat("TRAIL OFF | GAT $%.2f | FALTA $%.2f | %s",
                       InpTrailingActivationMoney,remaining,stop_state);
  }

color PositionProtectionColor(const PositionInfoNMX &p)
  {
   if(ReadPositionState(p,"TRAIL",0.0)>0.5) return C_GREEN;
   if(InpProtectionMode==PROTECTION_NONE) return C_RED;
   if(InpProtectionMode==PROTECTION_DELAYED && !Positive(p.stop)) return C_YELLOW;
   return C_TEXT;
  }

string NearestLevelText()
  {
   if(ArraySize(g_levels)==0 || ArraySize(g_rates)<2 || !Positive(g_atr)) return "--";
   double best=DBL_MAX; int idx=-1;
   for(int i=0;i<ArraySize(g_levels);i++)
     {
      double d=MathAbs(g_levels[i].price-g_rates[1].close);
      if(d<best) { best=d; idx=i; }
     }
   if(idx<0) return "--";
   return StringFormat("%s %.2f ATR",LevelText(g_levels[idx].type),best/g_atr);
  }

string ScorePipelineText()
  {
   if(g_candidate.valid && g_state==ST_WAIT_STRUCTURE)
      return (g_live_score_valid ? StringFormat("L%.0f/F--",g_live_score) : "L--/F--");
   if(g_candidate.valid && g_candidate.score>0.0) return StringFormat("F%.0f",g_candidate.score);
   return "--";
  }

string StructurePipelineText()
  {
   if(g_candidate.valid && g_state==ST_WAIT_STRUCTURE)
      return g_live_prearmed ? "L-OK" : (g_live_structure_ready ? "LIVE" : "--");
   return (g_state>=ST_WAIT_RETEST && g_candidate.valid ? "OK" : "--");
  }

string CandidatePanelText()
  {
   if(!g_candidate.valid) return "SETUP -- | DIRECAO -- | SCORE --";
   if(g_state==ST_WAIT_STRUCTURE)
      return StringFormat("%s | %s | LIVE %s | FECH --%s",SetupText(g_candidate.setup),
                          DirectionText(g_candidate.direction),
                          g_live_score_valid ? DoubleToString(g_live_score,0) : "--",
                          g_live_prearmed ? " | PROJ PASSA" : "");
   return StringFormat("%s | %s | FECH %.0f/100",SetupText(g_candidate.setup),
                       DirectionText(g_candidate.direction),g_candidate.score);
  }

string PipelineText()
  {
   string liq=(ArraySize(g_levels)>0 ? "OK" : "--");
   string evt=(g_candidate.valid ? "OK" : "--");
   string flow=(g_candidate.valid && g_candidate.flow.valid ? "OK" : "--");
   string str=StructurePipelineText();
   string score=ScorePipelineText();
   string ret=(g_profile.entry_mode==ENTRY_CONFIRMATION ? "N/A" : (g_state==ST_WAIT_RETEST ? "..." : (g_state>ST_WAIT_RETEST ? "OK" : "--")));
   string pre=(g_state==ST_PREFLIGHT ? "..." : (g_state>=ST_ORDER_PENDING ? "OK" : "--"));
   string ord=(g_state==ST_IN_POSITION ? "OK" : "--");
   return StringFormat("LIQ %s | EVT %s | FLOW %s | STR %s | SCR %s | RET %s | PRE %s | ORD %s",liq,evt,flow,str,score,ret,pre,ord);
  }

void RenderLiveScoreOnly()
  {
   if(!InpShowPanel || g_panel_mode!=PANEL_EXPANDED) return;
   ulong now=GetTickCount64();
   if(now-g_last_live_render_ms<(ulong)MathMax(100,InpLiveScoreRefreshMs)) return;
   g_last_live_render_ms=now;
   string pipeline=O("PIPELINE");
   if(ObjectFind(0,pipeline)>=0) ObjectSetString(0,pipeline,OBJPROP_TEXT,PipelineText());
   string state_value=O("STATE_VALUE");
   if(ObjectFind(0,state_value)>=0)
     {
      ObjectSetString(0,state_value,OBJPROP_TEXT,MotorStatusText());
      ObjectSetInteger(0,state_value,OBJPROP_COLOR,MotorStatusColor());
     }
   PositionInfoNMX position;
   if(!CurrentPosition(position))
     {
      string candidate=O("POS_1");
      if(ObjectFind(0,candidate)>=0)
        {
         ObjectSetString(0,candidate,OBJPROP_TEXT,CandidatePanelText());
         ObjectSetInteger(0,candidate,OBJPROP_COLOR,g_live_structure_ready ? C_CYAN : C_TEXT);
        }
     }
   ChartRedraw();
  }

void DeletePanel()
  {
   ObjectsDeleteAll(0,g_prefix);
   g_rendered_panel_mode=-1;
   ChartRedraw();
  }

void DeleteClearMenuObjects()
  {
   ObjectDelete(0,O("BTN_CACHE"));
   ObjectDelete(0,O("BTN_EAOBJ"));
   ObjectDelete(0,O("BTN_CHART"));
   ObjectDelete(0,O("BTN_CANCEL"));
  }

ENUM_LINE_STYLE LevelLineStyle(const ENUM_NMX_LEVEL_TYPE type)
  {
   if(type==LEVEL_PDH || type==LEVEL_PDL) return STYLE_SOLID;
   if(type==LEVEL_PWH || type==LEVEL_PWL) return STYLE_DASH;
   if(type==LEVEL_SESSION_HIGH || type==LEVEL_SESSION_LOW) return STYLE_DASHDOT;
   if(type==LEVEL_EQUAL_HIGHS || type==LEVEL_EQUAL_LOWS) return STYLE_DASHDOTDOT;
   return STYLE_DOT;
  }

string LevelRoleText(const MarketLevel &level)
  {
   string side=(level.side>0 ? "LIQUIDEZ ACIMA / POSSIVEL ALVO OU REACAO" :
                              "LIQUIDEZ ABAIXO / POSSIVEL ALVO OU REACAO");
   return StringFormat("%s | %s | QUAL %.0f | TESTES %d | CONFL %d",
                       LevelText(level.type),side,level.quality,level.tests,level.confluences);
  }

void DrawLevelLines()
  {
   ObjectsDeleteAll(0,g_prefix+"LVL_");
   if(!InpShowPanel || ArraySize(g_rates)<2) return;
   int drawn=0;
   while(drawn<12)
     {
      int idx=-1; double best=DBL_MAX;
      for(int i=0;i<ArraySize(g_levels);i++)
        {
         string name=L(i); if(ObjectFind(0,name)>=0) continue;
         double d=MathAbs(g_levels[i].price-g_rates[1].close);
         if(d<best) { best=d; idx=i; }
        }
      if(idx<0) break;
      string name=L(idx);
      if(ObjectCreate(0,name,OBJ_HLINE,0,0,g_levels[idx].price))
        {
         color c=(g_levels[idx].side>0 ? C_RED : C_CYAN);
         ObjectSetInteger(0,name,OBJPROP_COLOR,c); ObjectSetInteger(0,name,OBJPROP_STYLE,LevelLineStyle(g_levels[idx].type));
         ObjectSetInteger(0,name,OBJPROP_WIDTH,g_levels[idx].quality>=85.0 ? 2 : 1); ObjectSetInteger(0,name,OBJPROP_BACK,true);
         ObjectSetInteger(0,name,OBJPROP_SELECTABLE,false); ObjectSetInteger(0,name,OBJPROP_HIDDEN,true);
         ObjectSetString(0,name,OBJPROP_TEXT,LevelRoleText(g_levels[idx]));
         ObjectSetString(0,name,OBJPROP_TOOLTIP,LevelRoleText(g_levels[idx]));
        }
      drawn++;
     }
  }

void BuildPanel()
  {
   if(!InpShowPanel) return;
   int requested_mode=(int)g_panel_mode;
   if(g_rendered_panel_mode!=requested_mode)
     {
      ObjectsDeleteAll(0,g_prefix+"PNL_");
      g_rendered_panel_mode=requested_mode;
     }
   if(g_panel_mode==PANEL_MINIMIZED)
     {
      Rect("MIN_BG",0,0,NMX_PANEL_WIDTH,38,C_BG,C_BORDER);
       Label("MIN_TITLE",8,6,"NEXUS MATRIX V0.1 R6.4.1",C_TEXT,10);
      Label("MIN_STATUS",165,8,StringFormat("%s | %s",_Symbol,ExecutionStatusText()),ExecutionStatusColor(),8);
      Button("BTN_MAX",436,5,27,27,"+",C_BLOCK,C_CYAN);
      ChartRedraw(); return;
     }
   Rect("MAIN_BG",0,0,NMX_PANEL_WIDTH,572,C_BG,C_BORDER);
   Label("TITLE",8,5,"NEXUS MATRIX V0.1 R6.4.1",C_TEXT,11);
   Label("EXECUTION",245,7,ExecutionStatusText(),ExecutionStatusColor(),9);
   Label("SUBTITLE",8,24,StringFormat("%s | MOTOR %s > %s | %s",_Symbol,TimeframeShort(g_profile.tf),g_profile.name,AccountModeText()),C_MUTED,7);
   Button("BTN_MIN",436,4,27,27,"-",C_BLOCK,C_CYAN);

   Block("STATE",44,64,"ESTADO DO MOTOR / DECISAO");
   Label("STATE_VALUE",9,62,MotorStatusText(),MotorStatusColor(),9);
   Label("STATE_REASON",9,80,StringFormat("INTERNO: %s | %s",StateText(g_state),g_reason),C_TEXT,7);
   Label("NEWS",9,96,NewsPanelText(),NewsBlocksNow() ? C_RED : (NewsWarningNow() ? C_YELLOW : C_CYAN),7);

   Block("MARKET",112,136,"LEITURA DE MERCADO E REFERENCIA MTF");
   Label("REGIME_L",9,132,"REGIME",C_TEXT,8); Label("REGIME_V",225,132,RegimeText(g_regime),C_CYAN,8);
   Label("DIR_L",9,150,"DIRECIONALIDADE (ER)",C_TEXT,8); Label("DIR_V",225,150,StringFormat("%.3f / MOV %.2f ATR",g_regime_efficiency,g_regime_move_atr),C_YELLOW,8);
   Label("VOL_L",9,168,"VOLATILIDADE (ATR)",C_TEXT,8); Label("VOL_V",225,168,StringFormat("%.2fx NORMAL  %s",g_atr_ratio,DoubleToString(g_atr,g_symbol.digits)),C_CYAN,8);
   double spread_limit=EffectiveSpreadATRLimit();
   Label("SPREAD_L",9,186,"SPREAD",C_TEXT,8);
   Label("SPREAD_V",80,186,StringFormat("%.1f PTS | %.3f / LIM %.3f | %s",g_last_spread_points,g_last_spread_atr,spread_limit,SpreadLearningText()),g_last_spread_atr<=spread_limit ? C_CYAN : C_RED,8);
   Label("LEVEL_L",260,186,"NIVEL",C_TEXT,8); Label("LEVEL_V",312,186,NearestLevelText(),C_TEXT,8);
   Label("MTF_TITLE",9,204,"DIRECAO MTF [VELAS FECHADAS]",C_BLUE,7);
   Label("MTF_M1",9,220,StringFormat("M1 %s  ER %.2f",BiasText(0),g_mtf[0].efficiency),BiasColor(0),8);
   Label("MTF_M5",164,220,StringFormat("M5 %s  ER %.2f",BiasText(1),g_mtf[1].efficiency),BiasColor(1),8);
   Label("MTF_M30",320,220,StringFormat("M30 %s",BiasText(2)),BiasColor(2),8);
   Label("MTF_ALIGN",9,237,StringFormat("ALINHAMENTO %s | FILTRO %s",MTFAlignmentText(),InpRequireFullMTFAlignment ? "ATIVO" : "INFO"),C_TEXT,7);

   Block("PIPE",252,50,"PIPELINE");
   Label("PIPELINE",9,272,PipelineText(),C_TEXT,7);
   Label("PIPE_REASON",9,288,OperationalDetailText(),g_config_blocked ? C_RED : StateColor(),8);

   Block("POSITION",306,92,"CANDIDATO / POSICAO");
   PositionInfoNMX p;
   if(CurrentPosition(p))
     {
      double risk=InitialRiskDistance(p); double r=PositionR(p,risk);
      double net_position=PositionNetEstimate(p);
       double peak=ReadPositionState(p,"PEAK",net_position);
       double trough=ReadPositionState(p,"TROUGH",net_position);
       long duration=MathMax(0,(long)(TimeTradeServer()-p.open_time));
       Label("POS_STATE",9,326,"POSICAO ABERTA | "+PositionDevelopmentState(p,net_position,peak),
             PositionDevelopmentColor(p,net_position),9);
      Label("POS_1",9,346,StringFormat("%s %.2f | ENTRADA %.*f | SL %.*f | TP %s",p.type==POSITION_TYPE_BUY ? "BUY" : "SELL",p.volume,g_symbol.digits,p.open_price,g_symbol.digits,p.stop,Positive(p.target) ? DoubleToString(p.target,g_symbol.digits) : "OFF"),C_TEXT,8);
       Label("POS_2",9,364,StringFormat("P/L %.2f | TEMPO %s | MAX %.2f | MIN %.2f | R %.2f",
             net_position,ShortDuration(duration),peak,trough,r),
             net_position>0.005 ? C_GREEN : (net_position<-0.005 ? C_RED : C_TEXT),8);
       Label("POS_3",9,382,PositionTrailProgressText(p,net_position),PositionProtectionColor(p),7);
     }
   else
     {
      Label("POS_STATE",9,326,"SEM POSICAO ABERTA",C_TEXT,9);
      Label("POS_1",9,346,CandidatePanelText(),g_live_structure_ready ? C_CYAN : C_TEXT,8);
      Label("POS_2",9,364,InpRiskMode==RISK_FIXED_LOT ?
            StringFormat("LOTE FIXO %.3f | TP $%.2f | SL REF $%.2f",InpFixedLot,InpTargetMoney,InpStopMoney) :
            StringFormat("RISCO $%.2f | LOTE AUTO | TP $%.2f",RiskBudgetMoney(),InpTargetMoney),C_MUTED,8);
      Label("POS_3",9,382,StringFormat("%s | DELAY M1 %dm M5 %dm M30 %dm",ProtectionModeText(),
            InpDelayedStopM1Minutes,InpDelayedStopM5Minutes,InpDelayedStopM30Minutes),
            InpProtectionMode==PROTECTION_NONE ? C_RED : (InpProtectionMode==PROTECTION_DELAYED ? C_YELLOW : C_MUTED),7);
     }

   BlockAt("RESULT",2,402,230,102,"RESULTADO DO EA [GLOBAL]");
   Label("RES_1",9,424,StringFormat("LIQUIDO     %.2f",g_stats.net),g_stats.net>=0.0 ? C_TEXT : C_RED,8);
   Label("RES_2",9,442,StringFormat("GANHOS DIA  %.2f | PERDA DIA %.2f",g_stats.realized_profit,g_stats.realized_loss),
         g_stats.realized_loss>0.005 ? C_YELLOW : C_TEXT,8);
   Label("RES_3",9,460,StringFormat("BRUTO %.2f | CUSTOS %.2f",g_stats.gross,g_stats.costs),C_TEXT,8);
   Label("RES_4",9,478,StringFormat("W/L/BE %d/%d/%d | CONTA DIA %.2f%% | PICO %.2f%%",g_stats.wins,g_stats.losses,g_stats.breakeven,g_stats.daily_loss_percent,g_stats.drawdown_percent),g_stats.blocked ? C_RED : C_CYAN,7);

   BlockAt("STATS",236,402,230,102,"QUALIDADE ESTATISTICA");
   double winrate=(g_stats.trades>0 ? (double)g_stats.wins/g_stats.trades*100.0 : 0.0);
   Label("STAT_1",243,424,StringFormat("ASSERTIVIDADE  %.1f%%",winrate),C_YELLOW,8);
   Label("STAT_2",243,442,StringFormat("TRADES         %d",g_stats.trades),C_CYAN,8);
   Label("STAT_3",243,460,"EXPECTATIVA / PF  NAO CALCULADO",C_TEXT,7);
   Label("STAT_4",243,478,g_stats.trades<200 ? "AMOSTRA PEQUENA" : "AMOSTRA >=200 / EXIGE OOS",C_MUTED,7);

   Label("FOOT",8,510,StringFormat("BROKER %s | LOCAL %s | EQ %.2f",TimeToString(TimeTradeServer(),TIME_SECONDS),TimeToString(TimeLocal(),TIME_SECONDS),AccountInfoDouble(ACCOUNT_EQUITY)),C_TEXT,7);
   Button("BTN_EXPORT",2,536,112,32,"EXPORTAR CSV",C'31,86,144',C_TEXT);
   Button("BTN_CLEAR",118,536,100,32,g_clear_menu ? "FECHAR" : "LIMPAR",C_BLOCK,C_TEXT);
   Button("BTN_PAUSE",222,536,120,32,g_entries_paused ? "RETOMAR" : "PAUSAR ENTRADAS",g_entries_paused ? C_RED : C_BLOCK,C_TEXT);
   string power_text=(g_runtime_trading_enabled ? "DESATIVAR EA" : (TimeLocal()<=g_power_armed_until ? StringFormat("CONFIRMAR %s",AccountModeText()) : "ATIVAR EA"));
   color power_bg=(g_runtime_trading_enabled ? C_GREEN : (TimeLocal()<=g_power_armed_until ? C_RED : C'31,86,144'));
   Button("BTN_POWER",346,536,120,32,power_text,power_bg,g_runtime_trading_enabled ? C_BG : C_TEXT);
   if(g_clear_menu)
     {
      Button("BTN_CACHE",5,507,108,26,"CACHE",C_BLOCK,C_TEXT);
      Button("BTN_EAOBJ",117,507,108,26,"OBJETOS EA",C_BLOCK,C_TEXT);
      Button("BTN_CHART",229,507,108,26,TimeLocal()<=g_clear_armed_until ? "CONFIRMAR" : "GRAFICO TODO",C_RED,C_TEXT);
      Button("BTN_CANCEL",341,507,108,26,"CANCELAR",C_BLOCK,C_TEXT);
     }
   else DeleteClearMenuObjects();
   ChartRedraw();
  }

string SnapshotName()
  {
   MqlDateTime p; TimeToStruct(TimeLocal(),p);
   string prefix=(StringLen(InpCSVPrefix)>0 ? InpCSVPrefix : "Nexus_Matrix_R6_4_1");
   return StringFormat("%s_Snapshot_%s_%s_%04d%02d%02d_%02d%02d%02d.csv",
                       CSVSafeToken(prefix),CSVSafeToken(_Symbol),CSVSafeToken(TimeframeShort(g_profile.tf)),
                       p.year,p.mon,p.day,p.hour,p.min,p.sec);
  }

void ExportSnapshot()
  {
   g_last_action="EXPORT_CSV"; g_last_action_result="REQUESTED";
   EnsureNexusCSVFiles();
   WriteClosedCandleCSV();
   LogEvent("MANUAL_EXPORT_REQUESTED",StringFormat("folder=%s|audit=%s|candles=%s|trades=%s",
            CSVFolderText(),CSVSubjectFile("Audit"),CSVSubjectFile("Candles"),CSVSubjectFile("Trades")));
   string name=SnapshotName();
   int flags=FILE_WRITE|FILE_CSV|FILE_ANSI|FILE_SHARE_READ;
   if(InpCSVInCommonFolder) flags|=FILE_COMMON;
   int h=FileOpen(name,flags,';');
   if(h==INVALID_HANDLE) { g_last_action_result="FAILED"; LogEvent("EXPORT_FAILED",StringFormat("error=%d",GetLastError())); return; }
   FileWrite(h,"field","value");
   FileWrite(h,"ea_name",NMX_EA_NAME); FileWrite(h,"release",NMX_RELEASE); FileWrite(h,"version",NMX_VERSION);
   FileWrite(h,"run_id",g_run_id); FileWrite(h,"magic_family",g_magic); FileWrite(h,"account_mode",AccountModeText());
   FileWrite(h,"symbol",_Symbol); FileWrite(h,"asset_class",g_symbol.asset_class); FileWrite(h,"timeframe",EnumToString(g_profile.tf));
   FileWrite(h,"profile",g_profile.name); FileWrite(h,"state",StateText(g_state)); FileWrite(h,"reason",g_reason);
   FileWrite(h,"blocking_gate",g_blocking_gate); FileWrite(h,"last_event",g_last_event);
   FileWrite(h,"last_event_reason",g_last_event_reason); FileWrite(h,"last_action",g_last_action);
   FileWrite(h,"last_action_result",g_last_action_result);
   FileWrite(h,"regime",RegimeText(g_regime)); FileWrite(h,"atr",g_atr); FileWrite(h,"spread_points",g_last_spread_points);
   FileWrite(h,"spread_atr",g_last_spread_atr); FileWrite(h,"news_status",g_news_status); FileWrite(h,"next_news",g_next_news_name);
   FileWrite(h,"motor_status",MotorStatusText()); FileWrite(h,"mtf_m1",BiasText(0)); FileWrite(h,"mtf_m1_er",g_mtf[0].efficiency);
   FileWrite(h,"runtime_trading_enabled",BoolText(g_runtime_trading_enabled));
   FileWrite(h,"timeframe_switch_state_restored",BoolText(g_switch_state_restored));
   FileWrite(h,"risk_mode",EnumToString(InpRiskMode)); FileWrite(h,"fixed_lot",InpFixedLot);
   FileWrite(h,"risk_cap_mode",RiskCapModeText()); FileWrite(h,"hard_max_risk_percent",InpHardMaxRiskPercent);
   FileWrite(h,"stop_mode",EnumToString(InpStopMode)); FileWrite(h,"stop_money",InpStopMoney);
   FileWrite(h,"target_mode",EnumToString(InpTargetMode)); FileWrite(h,"target_money",InpTargetMoney);
   FileWrite(h,"mtf_m5",BiasText(1)); FileWrite(h,"mtf_m5_er",g_mtf[1].efficiency);
   FileWrite(h,"mtf_m30",BiasText(2)); FileWrite(h,"mtf_m30_er",g_mtf[2].efficiency);
   FileWrite(h,"mtf_alignment",MTFAlignmentText()); FileWrite(h,"mtf_filter_required",BoolText(InpRequireFullMTFAlignment));
   FileWrite(h,"digits",g_symbol.digits); FileWrite(h,"point",g_symbol.point); FileWrite(h,"tick_size",g_symbol.tick_size);
   FileWrite(h,"tick_value",g_symbol.tick_value); FileWrite(h,"contract_size",g_symbol.contract_size);
   FileWrite(h,"volume_min",g_symbol.volume_min); FileWrite(h,"volume_step",g_symbol.volume_step);
   FileWrite(h,"daily_net",g_stats.net); FileWrite(h,"daily_realized_profit",g_stats.realized_profit);
   FileWrite(h,"daily_realized_loss",g_stats.realized_loss); FileWrite(h,"daily_costs",g_stats.costs);
   FileWrite(h,"account_daily_loss_percent",g_stats.daily_loss_percent);
   FileWrite(h,"account_peak_drawdown_percent",g_stats.drawdown_percent);
   FileWrite(h,"trades",g_stats.trades);
   FileWrite(h,"wins",g_stats.wins); FileWrite(h,"losses",g_stats.losses);
   FileWrite(h,"candidate_score_closed",g_candidate.valid ? g_candidate.score : 0.0);
   FileWrite(h,"candidate_score_live",g_live_score_valid ? g_live_score : 0.0);
   FileWrite(h,"live_structure_ready",BoolText(g_live_structure_ready));
   FileWrite(h,"live_score_projected_pass",BoolText(g_live_prearmed));
   FileWrite(h,"seconds_to_bar_close",SecondsToCurrentBarClose());
   PositionInfoNMX position;
   if(CurrentPosition(position))
     {
       FileWrite(h,"position_ticket",position.ticket); FileWrite(h,"position_magic",position.magic);
       FileWrite(h,"position_origin_tf",TimeframeShort(position.origin_tf));
       double net_position=PositionNetEstimate(position);
       FileWrite(h,"position_duration_seconds",MathMax(0,(long)(TimeTradeServer()-position.open_time)));
       FileWrite(h,"position_mfe_estimate",ReadPositionState(position,"PEAK",net_position));
       FileWrite(h,"position_mae_estimate",ReadPositionState(position,"TROUGH",net_position));
       FileWrite(h,"position_development",PositionDevelopmentState(position,net_position,
                 ReadPositionState(position,"PEAK",net_position)));
     }
   FileFlush(h); ulong size=FileSize(h); FileClose(h);
   if(size<=0) { g_last_action_result="EMPTY"; LogEvent("EXPORT_FILE_EMPTY",StringFormat("folder=%s|file=%s",CSVFolderText(),name)); }
   else
     {
      g_last_export_file=name; g_last_action_result="SUCCESS";
      LogEvent("EXPORT_SUCCESS",StringFormat("folder=%s|file=%s|bytes=%I64u",CSVFolderText(),name,size));
     }
  }

void ClearVisualCache()
  {
   ResetLiveScoreTelemetry();
   g_last_action="CLEAR_PANEL_CACHE"; g_last_action_result="SUCCESS"; g_clear_menu=false;
   LogEvent("PANEL_CACHE_CLEARED",""); BuildPanel();
  }

void HandlePanelClick(const string object_name)
  {
   if(object_name==O("BTN_MIN")) { g_panel_mode=PANEL_MINIMIZED; BuildPanel(); return; }
   if(object_name==O("BTN_MAX")) { g_panel_mode=PANEL_EXPANDED; BuildPanel(); return; }
   if(object_name==O("BTN_EXPORT")) { ExportSnapshot(); BuildPanel(); return; }
   if(object_name==O("BTN_PAUSE"))
     {
      g_entries_paused=!g_entries_paused; g_reason=(g_entries_paused ? "MANUAL_ENTRY_PAUSE" : "ENTRIES_RESUMED");
      LogEvent(g_entries_paused ? "ENTRIES_PAUSED" : "ENTRIES_RESUMED",""); BuildPanel(); return;
     }
   if(object_name==O("BTN_POWER"))
     {
      if(g_runtime_trading_enabled)
        {
         g_runtime_trading_enabled=false; g_power_armed_until=0;
         g_reason="RUNTIME_TRADING_DISABLED_BY_PANEL";
         LogEvent("RUNTIME_TRADING_DISABLED",StringFormat("account_mode=%s",AccountModeText()));
         BuildPanel(); return;
        }
      if(TimeLocal()>g_power_armed_until)
        {
         g_power_armed_until=TimeLocal()+5;
         g_reason=StringFormat("CONFIRM_RUNTIME_ACTIVATION_%s",AccountModeText());
         BuildPanel(); return;
        }
      g_runtime_trading_enabled=true; g_power_armed_until=0; g_entries_paused=false;
      ClearCandidate("RUNTIME_ACTIVATION_REQUIRES_FRESH_SIGNAL");
      g_state=ST_WAIT_EVENT; g_reason="RUNTIME_TRADING_ENABLED_BY_PANEL";
      LogEvent("RUNTIME_TRADING_ENABLED",StringFormat("account_mode=%s|fresh_signal_required=true",AccountModeText()));
      BuildPanel(); return;
     }
   if(object_name==O("BTN_CLEAR")) { g_clear_menu=!g_clear_menu; BuildPanel(); return; }
   if(object_name==O("BTN_CANCEL")) { g_clear_menu=false; g_clear_armed_until=0; BuildPanel(); return; }
   if(object_name==O("BTN_CACHE")) { ClearVisualCache(); return; }
   if(object_name==O("BTN_EAOBJ"))
     {
      DeletePanel(); g_reason="EA_OBJECTS_CLEARED"; LogEvent("EA_OBJECTS_CLEARED","");
      BuildPanel(); DrawLevelLines(); ChartRedraw(); return;
     }
   if(object_name==O("BTN_CHART"))
     {
      if(TimeLocal()>g_clear_armed_until)
        { g_clear_armed_until=TimeLocal()+5; g_reason="CONFIRM_FULL_CHART_CLEAR"; BuildPanel(); return; }
      ObjectsDeleteAll(0); g_clear_armed_until=0; g_clear_menu=false;
      g_rendered_panel_mode=-1;
      g_reason="FULL_CHART_CLEAR_CONFIRMED"; LogEvent("FULL_CHART_CLEAR_CONFIRMED","");
      BuildPanel(); DrawLevelLines(); ChartRedraw(); return;
     }
  }

void ExecuteOrDisplayCandidate()
  {
   if(!g_candidate.valid || g_state!=ST_SIGNAL_READY) return;
   if(g_runtime_trading_enabled)
     {
      ExecuteCandidate();
      return;
     }
   int age=iBarShift(_Symbol,g_profile.tf,g_candidate.state_time,false);
   if(age>1)
     {
      ClearCandidate("ANALYSIS_SIGNAL_EXPIRED");
      g_state=ST_WAIT_EVENT;
      g_reason="ANALYSIS_SIGNAL_EXPIRED";
      return;
     }
   g_reason="SIGNAL_READY_ANALYSIS_ONLY";
  }

void ProcessNewBar()
  {
   if(!LoadRatesAndATR()) { BlockFreshCandidate(ST_BLOCKED,"DATA",g_reason); BuildPanel(); return; }
   CalculateRegime(); CalculateVWAP(1,g_vwap); BuildLevelMap(); DrawLevelLines(); UpdateMTFContext();
   CalculateHistoryStats();
   int positions=ManagePositions(true);
   if(positions>0) { g_blocking_gate=""; g_state=ST_IN_POSITION; g_reason="POSITION_MANAGEMENT"; BuildPanel(); return; }
   RefreshConfigurationHealth(true);
   if(g_config_blocked) { BlockFreshCandidate(ST_BLOCKED,"CONFIGURATION",g_config_reason); BuildPanel(); return; }
   if(g_entries_paused) { BlockFreshCandidate(ST_PAUSED,"MANUAL_PAUSE","MANUAL_ENTRY_PAUSE"); BuildPanel(); return; }
   if(g_regime==REGIME_INSUFFICIENT_DATA || g_regime==REGIME_EVENT_SHOCK)
     { BlockFreshCandidate(ST_BLOCKED,"REGIME",RegimeText(g_regime)); BuildPanel(); return; }
   if(g_stats.blocked) { BlockFreshCandidate(ST_BLOCKED,"DAILY_RISK",g_stats.reason); BuildPanel(); return; }
   string news_reason="";
   if(!CheckNews(news_reason)) { BlockFreshCandidate(ST_BLOCKED,"NEWS",news_reason); BuildPanel(); return; }
   g_blocking_gate="";

   // A candidate may only exist inside its own pipeline states.  R6.3 could
   // leave a candidate latched while ST_BLOCKED; after the blocker ended no
   // stage processed it and no fresh event could be detected.
   if(g_candidate.valid && !CandidatePipelineState())
     {
      ClearCandidate("PIPELINE_STATE_MISMATCH_FRESH_SIGNAL_REQUIRED");
      g_state=ST_WAIT_EVENT; g_reason="WAITING_FRESH_MARKET_EVENT";
     }

   if(g_state==ST_COOLDOWN)
     {
      int age=(g_last_trade_bar>0 ? iBarShift(_Symbol,g_profile.tf,g_last_trade_bar,false) : InpCooldownBars);
      if(age<InpCooldownBars) { g_reason="COOLDOWN"; BuildPanel(); return; }
      g_state=ST_WAIT_EVENT; g_reason="COOLDOWN_COMPLETE";
     }
   if(g_candidate.valid)
     {
      if(g_state==ST_WAIT_STRUCTURE) ProcessStructure();
      else if(g_state==ST_WAIT_RETEST) ProcessRetest();
      if(g_state==ST_SIGNAL_READY) ExecuteOrDisplayCandidate();
     }
   else
     {
      g_state=ST_WAIT_EVENT; g_reason="WAITING_MARKET_EVENT";
      DetectNewCandidate();
      if(g_state==ST_SIGNAL_READY) ExecuteOrDisplayCandidate();
     }
   BuildPanel();
  }

int OnInit()
  {
   string reason="";
   if(!ConfigureProfile(reason)) { PrintFormat("NMX|INIT_FAILED|%s",reason); return INIT_PARAMETERS_INCORRECT; }
   g_audit_sequence=0;
   ArrayResize(g_spread_samples_atr,MathMax(20,InpSpreadLearningWindow));
   ArrayInitialize(g_spread_samples_atr,0.0);
   g_spread_sample_count=0; g_spread_sample_cursor=0; g_last_spread_sample_ms=0;
   g_adaptive_spread_baseline=0.0; g_effective_spread_atr_limit=0.0;
   ZeroMemory(g_candidate);
   ResetCandidateScores();
   g_blocking_gate=""; g_last_event=""; g_last_event_reason="";
   g_last_action=""; g_last_action_result="";
   g_run_id=StringFormat("%I64d-%I64d-%I64d",AccountInfoInteger(ACCOUNT_LOGIN),ChartID(),(long)TimeLocal());
   g_last_audit_snapshot=0;
   g_runtime_trading_enabled=InpTradingEnabled;
   g_entries_paused=false; g_power_armed_until=0;
   g_switch_state_restored=RestoreTimeframeSwitchState();
   g_prefix=StringFormat("NMX_%I64d_%I64d_",g_magic,ChartID());
   if(!LoadSymbolModel(reason)) { PrintFormat("NMX|INIT_FAILED|%s",reason); return INIT_FAILED; }
   // Business-configuration conflicts remain visible in the panel instead of
   // aborting OnInit and making the EA appear dead.
   RefreshConfigurationHealth(false);
   g_atr_handle=iATR(_Symbol,g_profile.tf,InpATRPeriod);
   if(g_atr_handle==INVALID_HANDLE) { PrintFormat("NMX|INIT_FAILED|ATR_HANDLE_%d",GetLastError()); return INIT_FAILED; }
   g_panel_mode=(GlobalVariableCheck(StateKey("PANEL_MODE")) ?
                 (ENUM_NMX_PANEL_MODE)(int)GlobalVariableGet(StateKey("PANEL_MODE")) : PANEL_EXPANDED);
   int timer_seconds=MathMax(1,InpTimerSeconds);
   if((bool)MQLInfoInteger(MQL_TESTER)) timer_seconds=MathMax(60,timer_seconds);
   EventSetTimer(timer_seconds);
   g_state=ST_INITIALIZING; g_reason="INITIALIZING";
   if(LoadRatesAndATR())
     {
      g_last_bar=iTime(_Symbol,g_profile.tf,0); CalculateRegime(); CalculateVWAP(1,g_vwap); BuildLevelMap(); UpdateMTFContext();
      CalculateHistoryStats(); CheckNews(reason); StoreInitialRiskForNewPositions();
      g_state=(HasOwnPositionForSymbol(_Symbol) ? ST_IN_POSITION :
               (g_config_blocked ? ST_BLOCKED : (g_entries_paused ? ST_PAUSED : ST_WAIT_EVENT)));
      g_reason=(g_config_blocked ? g_config_reason :
                (g_switch_state_restored ? "TIMEFRAME_SWITCH_STATE_RESTORED" : "READY"));
     }
   else { g_state=ST_BLOCKED; }
   EnsureNexusCSVFiles();
   LogEvent("INIT",StringFormat("profile=%s|tf=%s|setup=%s|entry=%s|asset_class=%s|digits=%d|point=%.10f|tick_size=%.10f|tick_value=%.10f|contract_size=%.4f|volume_min=%.4f|volume_step=%.4f|account_mode=%s|input_trading_enabled=%s|runtime_trading_enabled=%s|paused=%s|switch_state_restored=%s|stable_magic=%I64d|legacy_magic_compat=true|mtf_filter=%s|risk_mode=%s|fixed_lot=%.4f|risk_percent=%.4f|hard_max_risk_percent=%.4f|stop_mode=%s|stop_money=%.2f|protection_mode=%s|hard_risk_enforced_at_entry=%s|delay_m1=%d|delay_m5=%d|delay_m30=%d|target_mode=%s|target_money=%.2f|trailing_mode=%s|trailing_activation_money=%.2f|trailing_minimum_lock_money=%.2f|news_fail_mode=%s|tester_calendar_bypass_enabled=%s|audit_snapshot_live_seconds=%d|audit_snapshot_tester_seconds=%d|csv_folder=%s|csv_prefix=%s|audit_csv=%s|candle_csv=%s|trade_csv=%s|config_blocked=%s|config_detail=%s",
              g_profile.name,EnumToString(g_profile.tf),EnumToString(g_profile.setup_mode),EnumToString(g_profile.entry_mode),
              g_symbol.asset_class,g_symbol.digits,g_symbol.point,g_symbol.tick_size,g_symbol.tick_value,
              g_symbol.contract_size,g_symbol.volume_min,g_symbol.volume_step,AccountModeText(),BoolText(InpTradingEnabled),
              BoolText(g_runtime_trading_enabled),BoolText(g_entries_paused),BoolText(g_switch_state_restored),g_magic,
              BoolText(InpRequireFullMTFAlignment),EnumToString(InpRiskMode),InpFixedLot,InpRiskPercent,
              InpHardMaxRiskPercent,EnumToString(InpStopMode),InpStopMoney,ProtectionModeText(),
              BoolText(HardRiskEnforcedAtEntry()),InpDelayedStopM1Minutes,InpDelayedStopM5Minutes,InpDelayedStopM30Minutes,
              EnumToString(InpTargetMode),InpTargetMoney,
               EnumToString(InpTrailingMode),InpTrailingActivationMoney,InpTrailingMinimumLockMoney,
               EnumToString(InpNewsFailMode),BoolText(InpTesterAllowWithoutCalendar),
               InpAuditSnapshotSeconds,InpTesterAuditSnapshotSeconds,
               CSVFolderText(),InpCSVPrefix,CSVSubjectFile("Audit"),CSVSubjectFile("Candles"),CSVSubjectFile("Trades"),
               BoolText(g_config_blocked),g_config_detail));
   if(g_config_blocked) LogEvent("CONFIGURATION_BLOCKED",StringFormat("reason=%s|detail=%s",g_config_reason,g_config_detail));
   WriteClosedCandleCSV();
   BuildPanel(); DrawLevelLines(); ChartRedraw(); return INIT_SUCCEEDED;
  }

void OnDeinit(const int reason)
  {
   if(reason==REASON_CHARTCHANGE) SaveTimeframeSwitchState();
   GlobalVariableSet(StateKey("PANEL_MODE"),(double)g_panel_mode);
   EnsureNexusCSVFiles();
   WriteClosedCandleCSV();
   LogEvent("DEINIT",StringFormat("reason=%d",reason));
   EventKillTimer(); if(g_atr_handle!=INVALID_HANDLE) IndicatorRelease(g_atr_handle);
   DeletePanel();
  }

void OnTick()
  {
   bool new_bar=IsNewBar();
   int positions=ManagePositions(false);
   if(positions>0) StoreInitialRiskForNewPositions();
   if(new_bar) { ProcessNewBar(); WriteClosedCandleCSV(); }
   UpdateLiveCandidateScore();
   RenderLiveScoreOnly();
  }

void OnTimer()
  {
   string news_reason="";
   if(TimeTradeServer()-g_last_news_check>=60)
     { CheckNews(news_reason); g_last_news_check=TimeTradeServer(); }
   if(TimeTradeServer()-g_last_mtf_update>=MathMax(5,InpMTFRefreshSeconds)) UpdateMTFContext();
   CalculateHistoryStats(); SpreadAllowed();
   RefreshConfigurationHealth(true);
   if(g_config_blocked && !HasOwnPositionForSymbol(_Symbol))
      BlockFreshCandidate(ST_BLOCKED,"CONFIGURATION",g_config_reason);
   UpdateLiveCandidateScore();
   if(g_clear_armed_until>0 && TimeLocal()>g_clear_armed_until) g_clear_armed_until=0;
   if(g_power_armed_until>0 && TimeLocal()>g_power_armed_until)
     { g_power_armed_until=0; if(StringFind(g_reason,"CONFIRM_RUNTIME_ACTIVATION_")==0) g_reason="RUNTIME_ACTIVATION_CANCELLED"; }
   int audit_snapshot_seconds=((bool)MQLInfoInteger(MQL_TESTER) ?
                               InpTesterAuditSnapshotSeconds : InpAuditSnapshotSeconds);
   if(InpEnableAuditCSV && audit_snapshot_seconds>0 &&
      (g_last_audit_snapshot<=0 || TimeTradeServer()-g_last_audit_snapshot>=audit_snapshot_seconds))
     {
      g_last_audit_snapshot=TimeTradeServer();
      // Snapshots belong in the detailed CSV. Repeating them in Journal hides
      // the actionable pipeline events and makes Strategy Tester logs enormous.
      string snapshot_detail=StringFormat("runtime_enabled=%s|entries_paused=%s|config_blocked=%s|news_status=%s",
                             BoolText(g_runtime_trading_enabled),BoolText(g_entries_paused),
                             BoolText(g_config_blocked),g_news_status);
      WriteAuditRow("AUDIT_SNAPSHOT",snapshot_detail);
     }
   BuildPanel();
  }

void OnChartEvent(const int id,const long &lparam,const double &dparam,const string &sparam)
  {
   if(id==CHARTEVENT_OBJECT_CLICK) HandlePanelClick(sparam);
  }

bool PositionIdentifierIsOpen(const ulong identifier)
  {
   for(int i=PositionsTotal()-1;i>=0;i--)
     {
      ulong ticket=PositionGetTicket(i); if(ticket==0) continue;
      if((ulong)PositionGetInteger(POSITION_IDENTIFIER)==identifier) return true;
     }
   return false;
  }

bool ClaimDealTelemetry(const ulong deal_ticket)
  {
   // Every EA instance receives the same terminal trade transaction.  A
   // terminal-global atomic claim guarantees one Journal/Audit/Trades record
   // per broker deal even when Nexus is attached to M1, M5 and M30 charts.
   string key=StringFormat("NMXDL.%I64d.%I64d.%I64u",AccountInfoInteger(ACCOUNT_LOGIN),InpMagicNumber,deal_ticket);
   if(!GlobalVariableCheck(key)) GlobalVariableTemp(key);
   double owner=(double)ChartID();
   if(owner==0.0) owner=1.0;
   return GlobalVariableSetOnCondition(key,owner,0.0);
  }

bool ClosedPositionNetResult(const ulong identifier,double &net,double &gross,double &costs)
  {
   net=0.0; gross=0.0; costs=0.0;
   if(!HistorySelectByPosition(identifier)) return false;
   int total=HistoryDealsTotal();
   if(total<=0) return false;
   for(int i=0;i<total;i++)
     {
      ulong deal=HistoryDealGetTicket(i); if(deal==0) continue;
      double profit=HistoryDealGetDouble(deal,DEAL_PROFIT);
      double swap=HistoryDealGetDouble(deal,DEAL_SWAP);
      double commission=HistoryDealGetDouble(deal,DEAL_COMMISSION);
      double fee=HistoryDealGetDouble(deal,DEAL_FEE);
      gross+=profit;
      costs+=swap+commission+fee;
      net+=profit+swap+commission+fee;
     }
   return true;
  }

string ResultClass(const double net)
  {
   if(net>0.005) return "PROFIT";
   if(net<-0.005) return "LOSS";
   return "BREAKEVEN";
  }

void OnTradeTransaction(const MqlTradeTransaction &trans,const MqlTradeRequest &request,const MqlTradeResult &result)
  {
   if(trans.type!=TRADE_TRANSACTION_DEAL_ADD || trans.deal==0) return;
   if(!HistoryDealSelect(trans.deal)) return;
   long magic=HistoryDealGetInteger(trans.deal,DEAL_MAGIC);
   string symbol=HistoryDealGetString(trans.deal,DEAL_SYMBOL);
   if(!IsNexusMagic(magic) || symbol!=_Symbol) return;
   if(!ClaimDealTelemetry(trans.deal)) return;

   ulong position_id=(ulong)HistoryDealGetInteger(trans.deal,DEAL_POSITION_ID);
   ENUM_DEAL_ENTRY entry=(ENUM_DEAL_ENTRY)HistoryDealGetInteger(trans.deal,DEAL_ENTRY);
   ENUM_DEAL_TYPE deal_type=(ENUM_DEAL_TYPE)HistoryDealGetInteger(trans.deal,DEAL_TYPE);
   ENUM_DEAL_REASON deal_reason=(ENUM_DEAL_REASON)HistoryDealGetInteger(trans.deal,DEAL_REASON);
   double volume=HistoryDealGetDouble(trans.deal,DEAL_VOLUME);
   double price=HistoryDealGetDouble(trans.deal,DEAL_PRICE);
   double profit=HistoryDealGetDouble(trans.deal,DEAL_PROFIT);
   double commission=HistoryDealGetDouble(trans.deal,DEAL_COMMISSION);
   double swap=HistoryDealGetDouble(trans.deal,DEAL_SWAP);
   double fee=HistoryDealGetDouble(trans.deal,DEAL_FEE);
   LogEvent("DEAL",StringFormat("deal=%I64u|position=%I64u|entry=%s|type=%s|reason=%s|volume=%.4f|price=%.10f|profit=%.2f|commission=%.2f|swap=%.2f|fee=%.2f",
            trans.deal,position_id,EnumToString(entry),EnumToString(deal_type),EnumToString(deal_reason),
            volume,price,profit,commission,swap,fee));
   WriteTradeDealCSV("DEAL",trans.deal,position_id,entry,deal_type,deal_reason,
                     volume,price,profit,commission,swap,fee);

   bool exit_deal=(entry==DEAL_ENTRY_OUT || entry==DEAL_ENTRY_OUT_BY || entry==DEAL_ENTRY_INOUT);
   if(exit_deal)
     {
      if(PositionIdentifierIsOpen(position_id))
         LogEvent("POSITION_PARTIAL_CLOSE",StringFormat("position=%I64u|deal=%I64u|reason=%s|deal_net=%.2f",
                  position_id,trans.deal,EnumToString(deal_reason),profit+commission+swap+fee));
      else
        {
          double position_net=0.0,position_gross=0.0,position_costs=0.0;
          if(ClosedPositionNetResult(position_id,position_net,position_gross,position_costs))
            {
             string final_result=ResultClass(position_net);
             LogEvent("POSITION_CLOSED",StringFormat("position=%I64u|deal=%I64u|exit_reason=%s|result=%s|net_profit=%.2f|gross_profit=%.2f|costs=%.2f|classification_uses_net_result=true",
                      position_id,trans.deal,EnumToString(deal_reason),final_result,
                      position_net,position_gross,position_costs));
             WriteTradeDealCSV("POSITION_CLOSED",trans.deal,position_id,entry,deal_type,deal_reason,
                               volume,price,profit,commission,swap,fee,position_net,final_result);
            }
          else
            LogEvent("POSITION_CLOSE_RESULT_UNAVAILABLE",StringFormat("position=%I64u|deal=%I64u|exit_reason=%s",
                     position_id,trans.deal,EnumToString(deal_reason)));
        }
     }
   StoreInitialRiskForNewPositions(); CalculateHistoryStats(); BuildPanel();
  }
