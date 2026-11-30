//+------------------------------------------------------------------+
//|                                                          ZOE.mq5  |
//|  ZOE - MetaTrader 5 / MQL5                                        |
//|  ArchitectureBaselineID:                                          |
//|      ZOE_PRE_IMPLEMENTATION_ARCHITECTURE_BASELINE_1               |
//|                                                                   |
//|  This file is the ORCHESTRATOR ONLY (Sec.6). It contains no       |
//|  strategy logic, no risk arithmetic and no OrderSend - those live |
//|  in their own modules.                                            |
//|                                                                   |
//|  BUILD 1.2.0-OPERATIONAL-RELEASE-CANDIDATE                        |
//|  Corrective build against the independent static audit. Findings  |
//|  addressed here at orchestration level:                           |
//|    ZOE-AUD-002 restart rehydration lifecycle                      |
//|    ZOE-AUD-003 ConfigGeneration survives the restart              |
//|    ZOE-AUD-004 fill lineage never uses the last global decision   |
//|    ZOE-AUD-005 real exit execution path                           |
//|    ZOE-AUD-006 broker-side protection is executed, not implied    |
//|    ZOE-AUD-007 post-fill breach remediation                       |
//|    ZOE-AUD-010 netting + foreign exposure blocks new entries      |
//|    ZOE-AUD-011 multi-instance requirement comes from config       |
//|    ZOE-AUD-018 no auto-acknowledgment                             |
//|    ZOE-AUD-019 unknown Cross-TF is UNASSESSABLE                   |
//|    ZOE-AUD-022 real duplicate exposure detection                  |
//|    ZOE-AUD-024 committed configuration is the runtime authority   |
//|    ZOE-AUD-025 no invented input defaults                         |
//|    ZOE-AUD-026 every guarded read is checked                      |
//|                                                                   |
//|  AUTHORITY STATES (Sec.1 / Sec.176) - unchanged by this build:    |
//|    OperationalDeploymentAuthorizationState = DENIED               |
//|    LiveTradingAuthorizationState           = DENIED               |
//+------------------------------------------------------------------+
#property copyright "ZOE"
#property version   "1.20"
#property description "ZOE - implementation of ZOE_PRE_IMPLEMENTATION_ARCHITECTURE_BASELINE_1."
#property description "Build 1.2.0 OPERATIONAL_RELEASE_CANDIDATE - XAUUSD M1."
#property description "Deployment and live trading DENIED."
#property strict

#include "Core/ZoeEnums.mqh"
#include "Core/ZoeIDs.mqh"
#include "Core/ZoeResultTypes.mqh"
#include "Core/ZoeCoreTypes.mqh"
#include "Core/ZoeStateMachines.mqh"
#include "Core/ZoeBaselineManifest.mqh"

#include "Config/ZoeConfiguration.mqh"

#include "Persistence/ZoeJournal.mqh"
#include "Persistence/ZoeFencing.mqh"
#include "Persistence/ZoeRecovery.mqh"

#include "Telemetry/ZoeAuditEvents.mqh"
#include "Telemetry/ZoeTradeLedger.mqh"
#include "Telemetry/ZoeStateTimeline.mqh"

#include "Environment/ZoeSymbolEnvironment.mqh"
#include "Environment/ZoeContractSnapshot.mqh"
#include "Environment/ZoeSessions.mqh"
#include "Environment/ZoeNewsInterface.mqh"

#include "Data/ZoeRates.mqh"
#include "Data/ZoeIndicators.mqh"
#include "Data/ZoeSynchronization.mqh"

#include "Market/ZoeSwingEngine.mqh"
#include "Market/ZoeStructureEngine.mqh"
#include "Market/ZoeLiquidityEngine.mqh"
#include "Market/ZoeCandleFlow.mqh"
#include "Market/ZoeRegimeEngine.mqh"

#include "Strategy/ZoeStrategyBase.mqh"
#include "Strategy/ZoeLSR.mqh"
#include "Strategy/ZoeSPC.mqh"
#include "Strategy/ZoeBAR.mqh"
#include "Strategy/ZoeQuality.mqh"
#include "Strategy/ZoeRouter.mqh"
#include "Strategy/ZoeDecisionEngine.mqh"

#include "Risk/ZoeRiskEngine.mqh"
#include "Risk/ZoeSizing.mqh"
#include "Risk/ZoeReservation.mqh"
#include "Risk/ZoeRiskLedger.mqh"
#include "Risk/ZoeLossStreak.mqh"

#include "Execution/ZoeTradeIntent.mqh"
#include "Execution/ZoePreflight.mqh"
#include "Management/ZoeProfitManagement.mqh"
#include "Config/ZoeOperationalProfiles.mqh"
#include "Config/ZoeUiEnumMapping.mqh"
#include "Market/ZoeCrossTimeframe.mqh"
#include "Persistence/ZoeRehydrationLedger.mqh"
#include "Execution/ZoeExitPreflight.mqh"
#include "Execution/ZoeExecutionAdapter.mqh"
#include "Execution/ZoeOwnership.mqh"
#include "Execution/ZoeReconciliation.mqh"

#include "Management/ZoeTradeCycle.mqh"
#include "Management/ZoeExitArbiter.mqh"
#include "Management/ZoeProfitProtection.mqh"
#include "Management/ZoeEconomicLedger.mqh"

#include "UI/ZoePanel.mqh"
#include "UI/ZoePanelCommands.mqh"
#include "UI/ZoeOverlays.mqh"
#include "UI/ZoeConsole.mqh"

#include "Tester/ZoeTesterManifest.mqh"
#include "Tester/ZoeParity.mqh"
#include "Tester/ZoeFaultInjection.mqh"
#include "Tester/ZoeOptimizerGovernance.mqh"

//+------------------------------------------------------------------+
//| INPUTS                                                            |
//|                                                                   |
//| ZOE-AUD-025: no input carries an invented default. Numeric inputs |
//| default to the NOT-SUPPLIED sentinel (-1); boolean policies are    |
//| TRI-STATE so that "the operator supplied nothing" is distinct from |
//| "false"; the operational timeframe uses PERIOD_CURRENT to express  |
//| absence, because the chart timeframe is NOT the operational one.   |
//|                                                                   |
//| Sec.41 / GI-22: these inputs are NOT an optimizer surface.         |
//+------------------------------------------------------------------+
//====================================================================
//  MENU DA ZOE - PORTUGUES BRASIL
//  AUTORIDADE: ZOE_OPERATIONALIZATION_PATCH_1, Sec.56 a Sec.59
//
//  Sec.5 / Sec.58: a tela de configuracoes NAO mostra sentinelas nem
//  parametros de engenharia. NumericEpsilon, MinimumValidATR,
//  ClusterTolerance, tolerancias de reserva/protecao, internos de
//  fencing e persistencia e as geracoes de config/contrato vivem no
//  DIAGNOSTICO, somente leitura.
//
//  Precedencia: USER_OVERRIDE_VALIDADO > OPERATIONAL_PROFILE > FAIL_CLOSED
//  Cada campo abre com o valor operacional REAL do profile assinado.
//  Nao existe sentinela: 0 e zero, e um valor invalido e recusado.
//====================================================================

//--- Perfis disponiveis (Sec.6).
enum ENUM_ZOE_PERFIL
  {
   ZOE_PERFIL_AUTO             = 0,  // Automatico (pelo simbolo e timeframe)
   ZOE_PERFIL_XAUUSD_M1_PADRAO = 1   // XAUUSD M1 - Padrao ZOE v1
  };

//=====================================================================
// Sec.7/8 - MODO DE CONFIGURACAO
//
// O default de um enum do menu NAO e uma escolha do utilizador. Nao ha
// forma de perguntar ao MT5 "este campo foi tocado?", e inferi-lo era
// impossivel: `Modo do lote = RISCO_PERCENTUAL` era stageado como
// OVERRIDE_USUARIO mesmo quando ninguem abriu a janela.
//
// A pergunta certa nao e "o utilizador alterou isto?" mas sim "o
// utilizador quer configurar?". E essa pergunta tem uma resposta
// explicita:
//
//   USAR PERFIL PADRAO  ->  o runtime consome o profile assinado; os
//                           campos abaixo continuam visiveis, mas NAO
//                           sao candidatos e nao viram USER_OVERRIDE.
//   PERSONALIZADA       ->  os campos seguem
//                           Candidate -> Validate -> ACK -> Commit.
//=====================================================================
enum ENUM_ZOE_MODO_CONFIG
  {
   ZOE_CONFIG_PERFIL_PADRAO = 0,  // Usar perfil padrao
   ZOE_CONFIG_PERSONALIZADA = 1   // Personalizada
  };

//--- Sec.59: enumeracoes em portugues, sem sentinelas visiveis.
enum ENUM_ZOE_MODO_LOTE
  {
   ZOE_LOTE_RISCO_PERCENTUAL = 0,   // Risco percentual da conta
   ZOE_LOTE_FIXO             = 1,   // Lote fixo
   ZOE_LOTE_RISCO_DINHEIRO   = 2    // Risco fixo em dinheiro
  };

enum ENUM_ZOE_SIM_NAO
  {
   ZOE_USAR_PERFIL = 0,   // Usar o perfil
   ZOE_SIM         = 1,   // Sim
   ZOE_NAO         = 2    // Nao
  };

//--------------------------------------------------------------------
input group "=== 1. INICIO RAPIDO ==="
input ENUM_ZOE_MODO_CONFIG InpModoConfiguracao = ZOE_CONFIG_PERFIL_PADRAO; // Modo de configuracao
input ENUM_ZOE_PERFIL InpPerfil = ZOE_PERFIL_AUTO;              // Perfil operacional
input string InpInstanceLabel   = "ZOE-1";                      // Nome da instancia
input ENUM_TIMEFRAMES InpSignalTimeframe = PERIOD_CURRENT;      // Timeframe operacional (PERIOD_CURRENT = do perfil)
input bool   InpUseCommonFolder = false;                        // Compartilhar dados entre terminais

//--------------------------------------------------------------------
input group "=== 2. RISCO E LOTE ==="
input ENUM_ZOE_MODO_LOTE InpModoLote = ZOE_LOTE_RISCO_PERCENTUAL; // Modo de calculo do lote
input double InpRiscoPorOperacao   = 0.25;  // Risco por operacao (%)
input double InpLoteFixo           = 0.01;  // Lote fixo (usado apenas no modo Lote fixo)
input double InpRiscoFixoDinheiro  = 25.0;  // Risco fixo em dinheiro (usado apenas nesse modo)
input double InpPerdaMaximaDiaria  = 2.00;  // Perda maxima diaria (%)
input double InpDrawdownMaximo     = 8.00;  // Drawdown maximo (%)
input long   InpMaxPosicoes        = 1;     // Maximo de posicoes simultaneas
input long   InpMaxOperacoesDia    = 6;     // Maximo de operacoes por dia
input long   InpMaxPerdasSeguidas  = 4;     // Maximo de perdas consecutivas

//--------------------------------------------------------------------
input group "=== 3. STOP E PROTECAO ==="
input ENUM_ZOE_MODO_STOP InpModoStop = ZOE_STOP_HIBRIDO;   // Modo do Stop Loss
input ENUM_ZOE_SIM_NAO InpUsarStopLoss = ZOE_SIM;          // Usar Stop Loss no broker
input double InpBufferStopATR = 0.20;                      // Buffer estrutural do Stop (ATR)

//--------------------------------------------------------------------
input group "=== 4. LUCRO E TRAILING ==="
input ENUM_ZOE_META_LUCRO InpModoMetaLucro = ZOE_META_AUTOMATICA_R; // Modo da meta de lucro
input double InpMetaEmR            = 1.50;  // Meta em R
input double InpMetaDinheiro       = 30.0;  // Meta fixa em dinheiro (usada apenas nesse modo)
input ENUM_ZOE_TRAILING InpModoTrailing = ZOE_TRAILING_DINHEIRO;    // Modo do trailing
input double InpAtivacaoTrailing   = 0.80;  // Ativacao do trailing (R)
input double InpLucroInicialProtegido = 0.25;// Lucro inicial protegido (R)
input double InpPassoTrailing      = 0.20;  // Passo do trailing (R)
input double InpGivebackMaximo     = 0.35;  // Giveback maximo (R)
input ENUM_ZOE_SIM_NAO InpUsarExtensaoLucro = ZOE_SIM;      // Usar extensao de lucro
input ENUM_ZOE_SIM_NAO InpUsarBreakEven     = ZOE_NAO;      // Usar Break-even

//--------------------------------------------------------------------
input group "=== 5. FILTROS ==="
input ENUM_ZOE_SIM_NAO InpUsarFiltroNoticias = ZOE_SIM; // Usar filtro de noticias
input long   InpMinutosAntes  = 30;   // Minutos antes da noticia
input long   InpMinutosDepois = 15;   // Minutos depois da noticia
input double InpSpreadMaxATR  = 0.12; // Spread maximo relativo ao ATR

//--------------------------------------------------------------------
input group "=== 6. VISUAL ==="
input bool   InpPanelEnabled    = true;   // Exibir painel
input bool   InpOverlaysEnabled = true;   // Exibir estrutura, liquidez e sinais
input bool   InpExibirConsole   = true;   // Exibir console tecnico
input bool   InpVerboseInitReport = true; // Imprimir relatorio de inicializacao

//--------------------------------------------------------------------
input group "=== 7. AVANCADO (somente com validacao) ==="
input long   InpMagicCorrelation = 0;     // Numero magico - 0 = gerado automaticamente
input bool   InpRunSelfTest      = false; // Executar harness de engenharia (desligado na release)
input string InpHarnessReportFile = "ZOE_HARNESS_REPORT.txt"; // Arquivo do relatorio do harness

//+------------------------------------------------------------------+
//| GLOBAL SUBSYSTEMS                                                 |
//+------------------------------------------------------------------+
CZoeBaselineManifest       g_manifest;
CZoeIdFactory              g_ids;
CZoeConfiguration          g_config;

CZoeJournal                g_journal;
CZoeFencing                g_fence;
CZoeRecovery               g_recovery;

CZoeAuditEvents            g_audit;
CZoeTradeLedger            g_trade_ledger;
CZoeStateTimeline          g_timeline;

CZoeSymbolEnvironment      g_env;
CZoeContractSnapshot       g_contract;
CZoeSessions               g_sessions;
CZoeNewsInterface          g_news;
CZoeMt5CalendarProvider    g_news_provider;
//--- REPARO 2: dentro do Strategy Tester o calendario nativo nao responde.
//--- A alternativa NAO e desligar o filtro: e um calendario sintetico,
//--- deterministico e sem lookahead, que produz os mesmos quatro estados.
CZoeDeterministicNewsProvider g_news_provider_tester;

CZoeRates                  g_rates;
CZoeIndicators             g_indicators;
CZoeSynchronization        g_sync;
CZoeDataVisibilityBoundary g_boundary;

CZoeSwingEngine            g_swings;
CZoeStructureEngine        g_structure;
CZoeLiquidityEngine        g_liquidity;
CZoeCandleFlow             g_flow;
CZoeRegimeEngine           g_regime;

CZoeLSR                    g_lsr;
CZoeSPC                    g_spc;
CZoeBAR                    g_bar;
CZoeRouter                 g_router;
CZoeDecisionEngine         g_decision;

CZoeRiskEngine             g_risk;
CZoeRiskLedger             g_risk_ledger;
CZoeLossStreak             g_loss_streak;
CZoeReservationLedger      g_reservations;

CZoeTradeIntentRegistry    g_intents;
CZoePreflight              g_preflight;
CZoeExecutionAdapter       g_adapter;
CZoeOwnership              g_ownership;
//--- ZOE_OPERATIONALIZATION_PATCH_1
ZoeOperationalProfile      g_profile;          // perfil operacional ativo
CZoeCrossTimeframe         g_crosstf;          // motor M1/M5/M15
bool                       g_profile_loaded = false;
//--- Sec.31/32: evidencia de arranque que o relatorio de Fresh Boot e o
//--- de Restart precisam de citar, e que o painel mostra.
string                     g_config_boot_path = "";
//--- Sec.4: resultado do portao de completude do profile assinado.
bool                       g_signed_profile_complete = false;
//--- DEFEITO 4: o bind do escopo de risco foi mesmo aceite?
bool                       g_risk_bound = false;
string                     g_signed_profile_diag = "";
bool                       g_profile_committed_at_boot = false;
ENUM_ZOE_ASSET_RECOGNITION g_asset_class = ZOE_ASSETREC_UNASSESSABLE;
//--- Sec.41-53: um estado de gestao de lucro por TradeCycle vivo.
#define ZOE_MAX_PROFIT_STATES 16
ZoeProfitState             g_profit[ZOE_MAX_PROFIT_STATES];
int                        g_profit_count = 0;
string                     g_asset_diagnostic = "";
CZoeExitPreflight          g_exit_preflight;
CZoeReconciliation         g_reconciliation;
CZoeDuplicateDetector      g_duplicates;

CZoeTradeCycleRegistry     g_cycles;
CZoeExitArbiter            g_exit_arbiter;
CZoeProfitProtection       g_protection;
CZoeEconomicLedger         g_economics;

CZoePanel                  g_panel;
CZoePanelCommands          g_commands;
CZoeOverlays               g_overlays;
CZoeConsole                g_console;

CZoeTesterManifest         g_tester;
CZoeParity                 g_parity;
CZoeFaultInjection         g_faults;
CZoeOptimizerGovernance    g_optimizer;

//--- Run-scoped identity and state
string   g_instance_id      = "";
string   g_run_id           = "";
string   g_integrity_epoch  = "";
string   g_symbol           = "";
bool     g_core_initialized = false;
bool     g_identity_durable = false;
datetime g_last_bar_time    = 0;
ENUM_ZOE_OWNERSHIP_STATE g_symbol_ownership = ZOE_OWN_UNASSESSABLE;
ENUM_ZOE_NEWS_STATE      g_news_state       = ZOE_NEWS_UNASSESSABLE;
bool     g_session_open        = false;
bool     g_foreign_on_symbol   = true;   // fail-safe until proven otherwise
bool     g_netting_account     = true;   // fail-safe until read from the account
string   g_init_report         = "";
ENUM_ZOE_REHYDRATION_STATE g_rehydration = ZOE_REHYD_NOT_STARTED;
CZoeRehydrationLedger      g_rehyd_ledger;   // ZOE-REAUD2-001
string   g_rehydration_note    = "not started";

//--- ZOE-AUD-024: the committed effective configuration is the runtime
//--- authority. These caches are refreshed ONLY from the committed store,
//--- never from the raw inputs.
ENUM_TIMEFRAMES g_effective_tf    = PERIOD_CURRENT;
long            g_effective_magic = 0;
bool            g_have_magic      = false;
bool            g_news_required   = false;
bool            g_multi_instance  = false;
bool            g_physical_protection_required = false;
bool            g_config_usable   = false;

//--- Forward declarations (orchestration helpers)
void   ZoeEmit(const ENUM_ZOE_EVENT_TYPE type, const ZoeResult &res, const string module,
               const string message = "");
void   ZoeStageInputs(void);
void   ZoeLoadCommittedRuntimeValues(void);
void   ZoeLoadRiskLimits(void);
bool   ZoeInitializeConfiguredSubsystems(void);
void   ZoeBuildGateInputs(ZoeGateInputs &g);
void   ZoeBuildPanelModel(ZoePanelModel &m);
void   ZoeWriteTimeline(const bool state_changed);
void   ZoeRenderUI(void);
void   ZoeManageOpenCycles(void);
void   ZoeExecuteDecision(const ZoeDecisionRecord &record, const ZoeSignalCandidate &candidate,
                          const datetime as_of);
bool   ZoeRehydrate(void);
void   ZoeRunPostFillRemediation(void);
void   ZoeBuildStrategyInputs(ZoeStrategyInputs &in, const datetime as_of);
int    ZoeProfitStateIndex(const string trade_cycle_id, const bool create);
long   ZoeTradeCyclesOpenedToday(void);
double ZoeMedianATR240(void);
double ZoeMedianRawATRForTimeframe(const ENUM_TIMEFRAMES tf, int &observations, int &failures);
void   ZoeEvaluateAtrLanes(void);
double ZoeExecutionATR(void);
bool   ZoeDeriveSendDeviationPoints(long &deviation_points);

//--- Sec.21/22: estado DERIVADO de MinimumValidATR e quantas observacoes
//--- de ATR o suportam. Nada disto e configuracao.
ZoeMinimumATRDerivation g_minatr_derivation;
int                     g_atr_observations = 0;
//--- Sec.28/31: estado do bootstrap do ATR e falhas de leitura da serie.
ENUM_ZOE_ATR_BOOTSTRAP_STATE g_atr_bootstrap = ZOE_ATR_BOOTSTRAP_EMPTY;
//--- BLOCKER 2: um ciclo de bootstrap INDEPENDENTE por timeframe.
ZoeAtrLaneState         g_atr_lane[ZOE_ATR_LANE_COUNT];
//--- BLOCKER 3: epsilon derivado por barra, nao stageado como 2 x tick.
ZoeNumericEpsilonDerivation g_epsilon_derivation;
int                     g_atr_read_failures = 0;
double ZoeContextATR(void);
int    ZoeBarsSinceLastBOS(void);
void   ZoeManageProfit(const ZoeTradeCycle &cycle);
bool   ZoeApplyOperationalProfile(ZoeResult &res);
bool   ZoeSubmitExitForCycle(const ZoeTradeCycle &cycle, const ENUM_ZOE_EXIT_KIND kind,
                             const double volume, const ENUM_ZOE_EXIT_REASON reason,
                             ZoeResult &res);
bool   ZoeSubmitExitForPosition(const ZoeTradeCycle &cycle, const ulong position_ticket,
                                const ENUM_ZOE_EXIT_KIND kind, const double volume,
                                const ENUM_ZOE_EXIT_REASON reason, ZoeResult &res);
bool   ZoeInstallBrokerProtection(const ZoeTradeCycle &cycle, const double stop_price,
                                  ZoeResult &res);
bool   ZoeInstallBrokerProtectionOnPosition(const ZoeTradeCycle &cycle,
                                           const ulong position_ticket,
                                           const double stop_price, ZoeResult &res);
string ZoeBuildDiagnosticSnapshot(void);
void   ZoeExportDiagnosticView(void);
double ZoeVolumeStep(void);

//+------------------------------------------------------------------+
//| Helper: emit a structured result as an audit event                |
//+------------------------------------------------------------------+
void ZoeEmit(const ENUM_ZOE_EVENT_TYPE type, const ZoeResult &res, const string module,
             const string message)
  {
   ZoeEventContext ctx;
   ZoeEventContextInit(ctx);
   ctx.source_module       = module;
   ctx.symbol              = g_symbol;
   ctx.timeframe           = g_effective_tf;
   ctx.config_snapshot_id  = g_config.SnapshotID();
   ctx.config_generation   = g_config.Generation();
   ctx.contract_generation = g_contract.Generation();
   ctx.risk_scope          = g_risk.Scope();
   ctx.effective_risk_scope_identity = g_risk.ScopeIdentity();
   ctx.loss_streak_key     = g_risk.LossStreakKey();
   g_audit.EmitResult(type, res, ctx, message);
  }

//+------------------------------------------------------------------+
double ZoeVolumeStep(void)
  {
   ZoeContractSnapshotData c;
   if(g_contract.CurrentExecutionConstraints(c))
      return(c.volume_step);
   return(0.0);
  }

//+------------------------------------------------------------------+
//| Stage every SUPPLIED input into the configuration candidate store |
//|                                                                   |
//| ZOE-AUD-025: an input equal to its NOT-SUPPLIED sentinel is not    |
//| staged at all, so the registry entity stays UNRESOLVED and the     |
//| validator reports CONFIGURATION_REQUIRED.                          |
//+------------------------------------------------------------------+
void ZoeStageInputs(void)
  {
   ZoeResult r;
   const string src = "OVERRIDE_USUARIO";

   //==================================================================
   // Sec.7/8 - EM MODO PERFIL NADA AQUI E CANDIDATO DO UTILIZADOR
   //
   // As preferencias de interface sao a excepcao deliberada: mostrar o
   // painel, os overlays e o console nao altera risco, nao altera
   // execucao e nao entra no hash semantico da estrategia. Sao staged
   // com autoridade propria - PREFERENCIA_INTERFACE - para que fiquem
   // funcionais nos dois modos sem se disfarcarem de override de risco.
   //==================================================================
   const string ui_src = "PREFERENCIA_INTERFACE";
   g_config.StageBool(ZOE_P_PANEL_ENABLED, InpPanelEnabled, ui_src, r);
   g_config.StageBool(ZOE_P_OVERLAYS_ENABLED, InpOverlaysEnabled, ui_src, r);
   //--- Sec.29: o console e desligavel, e isto e o seu unico consumidor
   //--- de configuracao. O painel le o valor COMMITTED.
   g_config.StageBool(ZOE_P_CONSOLE_ENABLED, InpExibirConsole, ui_src, r);

   if(InpModoConfiguracao == ZOE_CONFIG_PERFIL_PADRAO)
     {
      //--- Sec.8: o profile assinado ja materializou tudo o resto. Sair
      //--- aqui e o que impede que um default do menu seja registado como
      //--- decisao do operador.
      g_config.StageString(ZOE_P_INSTANCE_LABEL, InpInstanceLabel, ui_src, r);
      if(InpSignalTimeframe != PERIOD_CURRENT)
         g_config.StageLong(ZOE_P_EFFECTIVE_SIGNAL_TF, (long)InpSignalTimeframe, src, r);
      else
         g_config.StageLong(ZOE_P_EFFECTIVE_SIGNAL_TF, (long)g_profile.tf_execution,
                            g_profile.profile_id, r);
      double tick_p = SymbolInfoDouble(g_symbol, SYMBOL_TRADE_TICK_SIZE);
      if(tick_p > 0.0)
         g_config.StageDouble(ZOE_P_NUMERIC_EPSILON, 2.0 * tick_p, g_profile.profile_id, r);
      g_config.StageDouble(ZOE_P_RISK_TOLERANCE_MONEY, 0.01, g_profile.profile_id, r);
      g_config.StageDouble(ZOE_P_PROTECTION_TOLERANCE_MONEY, 0.01, g_profile.profile_id, r);
      g_config.StageDouble(ZOE_P_RESERVATION_TOLERANCE_MONEY, 0.01, g_profile.profile_id, r);
      return;
     }

   //==================================================================
   // ZOE_OPERATIONALIZATION_PATCH_1 Sec.6 - PRECEDENCIA
   //
   //     USER_OVERRIDE_VALIDADO  >  OPERATIONAL_PROFILE  >  FAIL_CLOSED
   //
   // O perfil ja foi aplicado em ZoeApplyOperationalProfile(). Aqui
   // entram APENAS os campos que o usuario preencheu de facto. Um campo
   // deixado em 0 significa "usar o perfil" - nunca "o valor e zero".
   // Por isso nenhum ramo abaixo escreve um valor que o usuario nao
   // digitou, e nenhum sentinela chega a interface (Sec.5).
   //==================================================================
   g_config.StageString(ZOE_P_INSTANCE_LABEL, InpInstanceLabel, src, r);

   //--- Sec.8: 0 = Magic gerado automaticamente pelo hash deterministico,
   //--- que o perfil ja materializou. Um valor > 0 e override explicito.
   if(InpMagicCorrelation > 0)
      g_config.StageLong(ZOE_P_MAGIC_CORRELATION, InpMagicCorrelation, src, r);

   //--- Sec.10: PERIOD_CURRENT = nao fornecido; o timeframe do grafico
   //--- nunca vira o timeframe operacional por acidente.
   if(InpSignalTimeframe != PERIOD_CURRENT)
      g_config.StageLong(ZOE_P_EFFECTIVE_SIGNAL_TF, (long)InpSignalTimeframe, src, r);
   else
      g_config.StageLong(ZOE_P_EFFECTIVE_SIGNAL_TF, (long)g_profile.tf_execution, src, r);

   //--- 2. RISCO E LOTE ----------------------------------------------
   //--- Sec.7: traducao explicita, nunca cast numerico.
   ENUM_ZOE_SIZING_MODE core_sizing = ZOE_SIZE_UNRESOLVED;
   ZoeResult sizing_map;
   if(ZoeMapUiSizingModeToCore((int)InpModoLote, core_sizing, sizing_map))
      g_config.StageLong(ZOE_P_SIZING_MODE, (long)core_sizing, src, r);

   //=================================================================
   // Sem sentinelas: cada campo traz o valor operacional real, portanto
   // stageia-se o que la esta. Um valor invalido (<= 0) e recusado pelo
   // validador de dominio, em vez de ser reinterpretado como "usar o
   // perfil" - que era a ambiguidade anterior.
   //=================================================================
   g_config.StageDouble(ZOE_P_RISK_PERCENT, InpRiscoPorOperacao, src, r);
   g_config.StageDouble(ZOE_P_FIXED_LOT, InpLoteFixo, src, r);
   g_config.StageDouble(ZOE_P_MONEY_RISK, InpRiscoFixoDinheiro, src, r);
   g_config.StageDouble(ZOE_P_MAX_DAILY_LOSS_PERCENT, InpPerdaMaximaDiaria, src, r);
   g_config.StageDouble(ZOE_P_MAX_DRAWDOWN_PERCENT, InpDrawdownMaximo, src, r);
   g_config.StageLong(ZOE_P_MAX_OPEN_POSITIONS, InpMaxPosicoes, src, r);
   g_config.StageLong(ZOE_P_MAX_CONSECUTIVE_LOSSES, InpMaxPerdasSeguidas, src, r);

   //--- 3. STOP E PROTECAO -------------------------------------------
   //--- Sec.6: o mesmo mapeador explicito que o profile usa.
   ENUM_ZOE_STOP_MODE ui_core_stop = ZOE_STOPMODE_UNRESOLVED;
   bool ui_physical_protection = true;
   ZoeResult ui_stop_map;
   if(ZoeMapUiStopModeToCore((int)InpModoStop, ui_core_stop, ui_physical_protection, ui_stop_map))
      g_config.StageLong(ZOE_P_STOP_MODE, (long)ui_core_stop, src, r);
   if(InpBufferStopATR > 0.0)
      g_config.StageDouble(ZOE_P_STOP_BUFFER, InpBufferStopATR, src, r);
   else
      g_config.StageDouble(ZOE_P_STOP_BUFFER, g_profile.stop_buffer_atr,
                           g_profile.profile_id, r);

   //--- Sec.34: sem stop no broker o sizing usa o modelo de stress e o
   //--- risco autorizado e automaticamente limitado a 0,15%.
   if(InpModoStop == ZOE_STOP_SEM_STOP_BROKER)
     {
      g_config.StageBool(ZOE_P_PHYSICAL_PROTECTION_REQUIRED, false, src, r);
      double capped = MathMin((InpRiscoPorOperacao > 0.0 ? InpRiscoPorOperacao
                                                         : g_profile.risk_percent), 0.15);
      g_config.StageDouble(ZOE_P_RISK_PERCENT, capped, src, r);
     }
   else
      if(InpUsarStopLoss != ZOE_USAR_PERFIL)
         g_config.StageBool(ZOE_P_PHYSICAL_PROTECTION_REQUIRED,
                            (InpUsarStopLoss == ZOE_SIM), src, r);

   //--- 2b. BLOCKER 08: maximo de operacoes por dia (gate proprio).
   if(InpMaxOperacoesDia > 0)
      g_config.StageLong(ZOE_P_MAX_TRADES_PER_DAY, InpMaxOperacoesDia, src, r);

   //--- 4. LUCRO E TRAILING -------------------------------------------
   //--- BLOCKER 06/19/21/22: cada campo do menu tem um ParameterID real e
   //--- viaja por Candidate -> Validate -> Commit. O engine consome a
   //--- configuracao COMMITTED, nunca `g_profile` diretamente.
   g_config.StageLong(ZOE_P_PROFIT_TARGET_MODE, (long)InpModoMetaLucro, src, r);
   g_config.StageDouble(ZOE_P_PROFIT_TARGET_R, InpMetaEmR, src, r);
   g_config.StageDouble(ZOE_P_PROFIT_TARGET_MONEY, InpMetaDinheiro, src, r);

   g_config.StageLong(ZOE_P_TRAILING_MODE, (long)InpModoTrailing, src, r);
   g_config.StageDouble(ZOE_P_TRAILING_ACTIVATION_R, InpAtivacaoTrailing, src, r);
   g_config.StageDouble(ZOE_P_TRAILING_INITIAL_LOCK_R, InpLucroInicialProtegido, src, r);
   g_config.StageDouble(ZOE_P_TRAILING_STEP_R, InpPassoTrailing, src, r);
   g_config.StageDouble(ZOE_P_TRAILING_GIVEBACK_R, InpGivebackMaximo, src, r);

   g_config.StageBool(ZOE_P_PROFIT_EXTENSION_ENABLED, (InpUsarExtensaoLucro == ZOE_SIM), src, r);
   g_config.StageBool(ZOE_P_BREAKEVEN_ENABLED, (InpUsarBreakEven == ZOE_SIM), src, r);

   //--- 5. FILTROS ----------------------------------------------------
   g_config.StageBool(ZOE_P_NEWS_REQUIRED, (InpUsarFiltroNoticias == ZOE_SIM), src, r);
   g_config.StageLong(ZOE_P_NEWS_MINUTES_BEFORE, InpMinutosAntes, src, r);
   g_config.StageLong(ZOE_P_NEWS_MINUTES_AFTER, InpMinutosDepois, src, r);
   g_config.StageDouble(ZOE_P_MAX_SPREAD_ATR_RATIO, InpSpreadMaxATR, src, r);

   //--- 6. VISUAL: ja stageado no topo com autoridade PREFERENCIA_INTERFACE,
   //--- em ambos os modos. Nao se repete aqui como override de risco.

   //--- Valores de engenharia (Sec.58): NAO sao inputs. Vem do perfil e
   //--- aparecem apenas no DIAGNOSTICO, somente leitura.
   double tick = SymbolInfoDouble(g_symbol, SYMBOL_TRADE_TICK_SIZE);
   if(tick > 0.0)
     {
      //--- Sec.10/11: expressoes RESOLVIDAS pelo patch. Ficam materializadas
      //--- com um ATR de referencia do perfil e sao reavaliadas por barra.
      g_config.StageDouble(ZOE_P_NUMERIC_EPSILON, 2.0 * tick, g_profile.profile_id, r);
      //--- Sec.20/21: MinimumValidATR JA NAO e stageado como configuracao.
      //--- A politica (10 x Tick, 0.10 x MedianATR14_240, periodo 14,
      //--- janela 240) esta congelada em ZoeExecutionUnits.mqh; o valor e
      //--- estado derivado e vive em CZoeIndicators.
     }
   g_config.StageDouble(ZOE_P_RISK_TOLERANCE_MONEY, 0.01, g_profile.profile_id, r);
   g_config.StageDouble(ZOE_P_PROTECTION_TOLERANCE_MONEY, 0.01, g_profile.profile_id, r);
   g_config.StageDouble(ZOE_P_RESERVATION_TOLERANCE_MONEY, 0.01, g_profile.profile_id, r);
   //--- BLOCKER 04/05: as conversoes artificiais foram removidas.
   //--- `ATR ratio x 1000` nao e uma conversao, e um palpite. Os valores
   //--- em points passam a ser DERIVADOS no preflight/adapter a partir da
   //--- razao committed, do ATR corrente e do Point do simbolo.
  }

//+------------------------------------------------------------------+
//| ZOE-AUD-024: refresh the runtime caches from the COMMITTED store   |
//+------------------------------------------------------------------+
void ZoeLoadCommittedRuntimeValues(void)
  {
   long v = 0;
   bool b = false;

   g_effective_tf = PERIOD_CURRENT;
   if(g_config.GetLong(ZOE_P_EFFECTIVE_SIGNAL_TF, v))
      g_effective_tf = (ENUM_TIMEFRAMES)v;

   g_have_magic      = g_config.GetLong(ZOE_P_MAGIC_CORRELATION, v);
   g_effective_magic = g_have_magic ? v : 0;

   g_news_required   = (g_config.GetBool(ZOE_P_NEWS_REQUIRED, b) ? b : false);
   g_multi_instance  = (g_config.GetBool(ZOE_P_MULTI_INSTANCE_REQUIRED, b) ? b : true);
   g_physical_protection_required =
      (g_config.GetBool(ZOE_P_PHYSICAL_PROTECTION_REQUIRED, b) ? b : true);

   //--- Fail-safe readings above: when the policy is not materialized the
   //--- MORE RESTRICTIVE interpretation is used (coordination required,
   //--- physical protection required), and the configuration is INVALID
   //--- anyway because both are REQUIRED_ALWAYS.

   //=================================================================
   // Sec.15 - UNASSESSABLE NUNCA AUTORIZA
   //
   // Aqui estava `VALID || UNASSESSABLE`. UNASSESSABLE significa "nao
   // consegui responder se esta configuracao e valida" - e uma pergunta
   // sem resposta a autorizar decisoes novas e exatamente o que a GI-06
   // proibe. O motor de decisao ja exigia VALID; este ramo abria a porta
   // pelo lado do bootstrap.
   //=================================================================
   g_config_usable = (g_config.Validity() == ZOE_CFGV_VALID) &&
                     g_config.Generation() > 0 &&
                     g_effective_tf != PERIOD_CURRENT;
  }

//+------------------------------------------------------------------+
void ZoeLoadRiskLimits(void)
  {
   ZoeRiskLimits limits;
   g_config.GetGuardedDouble(ZOE_P_MAX_DAILY_LOSS_MONEY, limits.max_daily_loss_money);
   g_config.GetGuardedDouble(ZOE_P_MAX_DAILY_LOSS_PERCENT, limits.max_daily_loss_percent);
   g_config.GetGuardedDouble(ZOE_P_MAX_DRAWDOWN_PERCENT, limits.max_drawdown_percent);
   g_config.GetGuardedLong(ZOE_P_MAX_OPEN_POSITIONS, limits.max_open_positions);
   g_config.GetGuardedDouble(ZOE_P_MAXIMUM_RISK_PERCENT, limits.maximum_risk_percent);
   g_config.GetGuardedDouble(ZOE_P_MAXIMUM_RISK_MONEY, limits.maximum_risk_money);
   g_config.GetGuardedDouble(ZOE_P_RISK_TOLERANCE_MONEY, limits.risk_tolerance_money);
   g_config.GetGuardedDouble(ZOE_P_PROTECTION_TOLERANCE_MONEY, limits.protection_tolerance_money);
   g_config.GetGuardedLong(ZOE_P_MAX_CONSECUTIVE_LOSSES, limits.max_consecutive_losses);
   g_risk.SetLimits(limits);

   ZoeGuardedLong remediation;
   g_config.GetGuardedLong(ZOE_P_POSTFILL_REMEDIATION_MODE, remediation);
   g_risk.SetRemediationMode(remediation);

   ZoeGuardedDouble tol;
   g_config.GetGuardedDouble(ZOE_P_RESERVATION_TOLERANCE_MONEY, tol);
   g_reservations.SetTolerance(tol);

   //--- Sec.36: risk capital is expressed in the ACCOUNT currency.
   ZoeGuardedDouble capital;
   double equity = AccountInfoDouble(ACCOUNT_EQUITY);
   if(equity > 0.0)
      ZoeSetDouble(capital, equity, "ACCOUNT_EQUITY");
   else
      ZoeUnresolvedDouble(capital, ZOE_R_RISK_STATE_UNASSESSABLE);
   g_risk.SetRiskCapital(capital);
  }

//+------------------------------------------------------------------+
//| Initialize everything that depends on the COMMITTED configuration |
//+------------------------------------------------------------------+
bool ZoeInitializeConfiguredSubsystems(void)
  {
   ZoeLoadCommittedRuntimeValues();
   if(!g_config_usable)
     {
      ZoeResult res;
      ZoeResultInit(res, ZOE_STAGE_VALIDATION);
      ZoeResultBlock(res, ZOE_R_CFG_REQUIRED_VALUE_MISSING,
                     "no usable committed configuration: the operational timeframe and the "
                     "required parameters must be supplied (CONFIGURATION_REQUIRED)");
      ZoeEmit(ZOE_EV_CONFIGURATION_REJECTED, res, "ZOE.mq5");
      return(false);
     }

   //--- Environment / contract ----------------------------------------
   ZoeResult contract_res;
   bool contract_ok = g_contract.Initialize(g_symbol, contract_res);
   ZoeEmit(ZOE_EV_CONTRACT_SNAPSHOT_TAKEN, contract_res, "Environment/ZoeContractSnapshot");

   ZoeResult env_res;
   g_env.Initialize(g_symbol, g_effective_tf, g_ids.Next(ZOE_ID_ENVIRONMENT_SNAPSHOT),
                    g_config.Profile().asset_class, g_config.Profile().source,
                    g_config.Profile().profile_id, env_res);
   ZoeEmit(ZOE_EV_ENVIRONMENT_SNAPSHOT_TAKEN, env_res, "Environment/ZoeSymbolEnvironment");

   g_sessions.Initialize(g_symbol);
   //=================================================================
   // REPARO 2 - SELECAO DO PROVIDER
   //
   // A escolha e do AMBIENTE, nunca da politica: `NewsRequired` fica
   // exatamente como esta configurado nos dois casos, e nenhum dos
   // providers pode devolver CLEAR por nao saber responder.
   //=================================================================
   if(MQLInfoInteger(MQL_TESTER) || MQLInfoInteger(MQL_OPTIMIZATION) ||
      MQLInfoInteger(MQL_VISUAL_MODE))
     {
      g_news.AttachProvider(GetPointer(g_news_provider_tester));
      if(InpVerboseInitReport)
         Print("ZOE news: Strategy Tester detetado; calendario sintetico deterministico "
               "(ZOE_DETERMINISTIC_TESTER_CALENDAR). NewsRequired NAO foi alterado.");
     }
   else
      g_news.AttachProvider(GetPointer(g_news_provider));

   //--- Data ------------------------------------------------------------
   long warmup = 0;
   int depth = ZOE_RATES_BUFFER;
   if(g_config.GetLong(ZOE_P_WARMUP_BARS, warmup))
      depth = (int)MathMin(ZOE_RATES_BUFFER, MathMax(64, warmup + 64));
   g_rates.Initialize(g_symbol, g_effective_tf, depth);
   g_sync.Initialize(g_symbol, g_effective_tf);

   long atr_period = 0;
   //=====================================================================
   // Sec.21/22 - No arranque a mediana de 240 barras ainda nao existe.
   // O estado correto e WARMUP e o guarded fica UNRESOLVED: as decisoes
   // novas ficam bloqueadas ate a derivacao completa, em vez de correrem
   // com "10 x TickSize" a fingir que e a formula aprovada.
   //=====================================================================
   ZoeGuardedDouble min_atr;
   ZoeUnresolvedDouble(min_atr);
   ZoeMinimumATRDerivation boot_minatr;
   ZoeDeriveMinimumValidATR(SymbolInfoDouble(g_symbol, SYMBOL_TRADE_TICK_SIZE), 0.0, 0,
                            boot_minatr);
   g_minatr_derivation = boot_minatr;
   ZoeResult ind_res;
   if(g_config.GetLong(ZOE_P_ATR_PERIOD, atr_period))
      g_indicators.Initialize(g_symbol, g_effective_tf, (int)atr_period, min_atr, ind_res);
   else
     {
      ZoeResultInit(ind_res, ZOE_STAGE_DATA);
      ZoeResultBlock(ind_res, ZOE_R_RISK_PARAMETER_UNRESOLVED,
                     "ATRPeriod is not materialized; the ATR path stays blocked");
     }
   ZoeEmit(ZOE_EV_DATA_STATE_CHANGED, ind_res, "Data/ZoeIndicators");

   //--- Market ----------------------------------------------------------
   long lookback = 0;
   if(g_config.GetLong(ZOE_P_SWING_LOOKBACK, lookback))
      g_swings.Initialize((int)lookback);
   g_flow.Initialize(3);

   //--- ZOE_OPERATIONALIZATION_PATCH_1 Sec.21: motor Cross-TF M5/M15.
   ZoeResult xtf_init;
   g_crosstf.Initialize(g_symbol, g_profile.tf_structure, g_profile.tf_context,
                        (int)(atr_period > 0 ? atr_period : g_profile.atr_period),
                        (int)(lookback > 0 ? lookback : g_profile.swing_lookback),
                        512, min_atr, xtf_init);
   ZoeEmit(ZOE_EV_DATA_STATE_CHANGED, xtf_init, "Market/ZoeCrossTimeframe");
   long acc_mode = 0;
   g_liquidity.SetAcceptanceMode(g_config.GetLong(ZOE_P_ACCEPTANCE_MODE, acc_mode)
                                 ? (ENUM_ZOE_ACCEPTANCE_MODE)acc_mode
                                 : ZOE_ACC_UNRESOLVED);

   //--- Risk -------------------------------------------------------------
   long scope_raw = 0;
   ENUM_ZOE_RISK_SCOPE scope = g_config.GetLong(ZOE_P_RISK_SCOPE, scope_raw)
                               ? (ENUM_ZOE_RISK_SCOPE)scope_raw : ZOE_RS_UNRESOLVED;
   //=================================================================
   // DEFEITO 4 - O BIND DE RISCO RECUSADO ERA IGNORADO
   //
   // `BindScope()` devolve bool e o valor era descartado. Quando o bind
   // falhava - RiskScope UNRESOLVED, ou ja congelado - o arranque
   // continuava como se o risco estivesse bound, com ScopeIdentity
   // VAZIA. Dai em diante a chave de sequencia de perdas era invalida e
   // todo o accounting de risco corria sobre um escopo que nao existia.
   //=================================================================
   ZoeResult scope_res;
   g_risk_bound = g_risk.BindScope(scope, g_instance_id, g_effective_magic,
                                   AccountInfoInteger(ACCOUNT_LOGIN), g_symbol, scope_res);
   ZoeEmit(ZOE_EV_RISK_EVALUATED, scope_res, "Risk/ZoeRiskEngine");
   if(!g_risk_bound)
     {
      Print("ZOE RISCO: bind do escopo RECUSADO - ", scope_res.diagnostic,
            ". Nenhuma decisao nova sera autorizada ate isto ser resolvido.");
     }
   else
     {
      //=================================================================
      // DEFEITO 2 - bootstrap da sequencia de perdas
      //
      // So agora, com o escopo bound, a chave e construivel. Sem esta
      // declaracao, LimitBreached() devolvia true para sempre e o
      // primeiro TradeCycle era impossivel.
      //=================================================================
      ZoeResult streak_res;
      g_loss_streak.Bootstrap(g_risk.ScopeIdentity(), g_symbol, streak_res);
      ZoeEmit(ZOE_EV_RISK_EVALUATED, streak_res, "Risk/ZoeLossStreak");
      if(InpVerboseInitReport)
         Print("ZOE sequencia de perdas: ", streak_res.diagnostic);
     }
   ZoeLoadRiskLimits();

   //--- Execution / management -------------------------------------------
   g_ownership.Initialize(g_symbol, g_effective_magic, g_instance_id,
                          (ENUM_ACCOUNT_MARGIN_MODE)AccountInfoInteger(ACCOUNT_MARGIN_MODE)
                          == ACCOUNT_MARGIN_MODE_RETAIL_NETTING);
   g_reconciliation.Initialize(g_symbol, g_effective_magic);
   g_duplicates.Initialize(g_symbol, g_effective_magic);
   g_netting_account = ((ENUM_ACCOUNT_MARGIN_MODE)AccountInfoInteger(ACCOUNT_MARGIN_MODE)
                        != ACCOUNT_MARGIN_MODE_RETAIL_HEDGING);
   g_cycles.Initialize(!g_netting_account);

   bool emergency = false;
   g_exit_arbiter.SetAccountEmergencyAuthority(
      g_config.GetBool(ZOE_P_ACCOUNT_EMERGENCY_AUTHORITY, emergency) ? emergency : false);

   //--- UI ----------------------------------------------------------------
   bool panel_enabled = true, overlays_enabled = true;
   g_panel.SetEnabled(g_config.GetBool(ZOE_P_PANEL_ENABLED, panel_enabled) ? panel_enabled : true);
   g_overlays.SetEnabled(g_config.GetBool(ZOE_P_OVERLAYS_ENABLED, overlays_enabled)
                         ? overlays_enabled : true);
   g_overlays.SetContractGeneration(g_contract.Generation());

   return(contract_ok);
  }

//+------------------------------------------------------------------+
//| ZOE-AUD-002 - restart rehydration lifecycle                       |
//|                                                                   |
//| READ JOURNAL -> VALIDATE -> REBUILD AUTHORITATIVE ENTITIES ->     |
//| RECONCILE WITH PLATFORM -> REBUILD DERIVED RISK STATE ->          |
//| ENABLE ACTIVE MANAGEMENT -> only then evaluate new decisions.     |
//|                                                                   |
//| RECOVERY_SUMMARY_IS_NOT_RUNTIME_REHYDRATION.                      |
//+------------------------------------------------------------------+
bool ZoeRehydrate(void)
  {
   g_rehydration      = ZOE_REHYD_JOURNAL_READ;
   g_rehydration_note = "";
   ZoeRecoverySummary summary = g_recovery.Summary();

   //--- 1) Reservations -------------------------------------------------
   ZoeRecoveredEntity items[];
   g_rehyd_ledger.Reset();
   int n = g_recovery.CollectByType(ZOE_JR_RESERVATION_STATE, items);
   int restored_reservations = 0;
   for(int i = 0; i < n; i++)
     {
      if(!items[i].checksum_valid)
         { g_rehyd_ledger.NoteCorrupt(ZOE_RHF_RESERVATION); continue; }
      g_rehyd_ledger.NoteExpected(ZOE_RHF_RESERVATION);
      if(g_reservations.RestoreEntry(
            items[i].entity_id,
            CZoeRecovery::Field(items[i].payload, "State"),
            StringToDouble(CZoeRecovery::Field(items[i].payload, "Granted")),
            StringToDouble(CZoeRecovery::Field(items[i].payload, "Transferred")),
            StringToDouble(CZoeRecovery::Field(items[i].payload, "Released")),
            StringToDouble(CZoeRecovery::Field(items[i].payload, "Remaining")),
            CZoeRecovery::Field(items[i].payload, "TradeIntentID"),
            CZoeRecovery::Field(items[i].payload, "ScopeIdentity")))
        {
         restored_reservations++;
         g_rehyd_ledger.NoteRestored(ZOE_RHF_RESERVATION);
        }
      else
         g_rehyd_ledger.NoteRestoreFailed(ZOE_RHF_RESERVATION);
     }

   //--- 1a) Applied deals (ZOE-REAUD-001/002: exactly-once across restart)
   //--- This runs FIRST so that no later rehydration step, and no trade
   //--- transaction arriving during startup, can re-apply a deal that the
   //--- journal already proves was applied.
   n = g_recovery.CollectByType(ZOE_JR_DEAL_APPLIED, items);
   int restored_deals = 0, unreadable_deals = 0;
   for(int i = 0; i < n; i++)
     {
      if(!items[i].checksum_valid)
        {
         //--- A corrupt DEAL_APPLIED record means the exactly-once evidence
         //--- for that deal is UNREADABLE. It is counted and reported; it is
         //--- never treated as "was not applied".
         unreadable_deals++;
         g_rehyd_ledger.NoteUnassessable(ZOE_RHF_DEAL_LEDGER);
         continue;
        }
      ulong deal = (ulong)StringToInteger(CZoeRecovery::Field(items[i].payload, "Deal"));
      if(deal == 0)
        {
         unreadable_deals++;
         continue;
        }
      g_rehyd_ledger.NoteExpected(ZOE_RHF_DEAL_LEDGER);
      if(g_reconciliation.RestoreAppliedDeal(deal, items[i].written_at))
        {
         restored_deals++;
         g_rehyd_ledger.NoteRestored(ZOE_RHF_DEAL_LEDGER);
        }
      else
        {
         unreadable_deals++;
         //--- ZOE-REAUD2-001: a deal we KNOW was applied but cannot put back
         //--- into the ledger means the exactly-once guarantee is not
         //--- available for this run. That is a capacity/restore failure,
         //--- not a cosmetic gap.
         g_rehyd_ledger.NoteCapacityFailed(ZOE_RHF_DEAL_LEDGER);
        }
     }
   if(unreadable_deals > 0 || g_reconciliation.DealLedgerCapacityExceeded())
     {
      ZoeResult deal_res;
      ZoeResultInit(deal_res, ZOE_STAGE_CORE);
      ZoeResultUnassessable(deal_res, ZOE_R_PERSISTENCE_RECOVERY_INCOMPLETE,
                            StringFormat("%d applied-deal records were restored but %d could not "
                                         "be read (capacityExceeded=%s); exactly-once evidence is "
                                         "INCOMPLETE for this restart",
                                         restored_deals, unreadable_deals,
                                         (g_reconciliation.DealLedgerCapacityExceeded()
                                          ? "true" : "false")));
      ZoeEmit(ZOE_EV_PERSISTENCE_RECOVERY_COMPLETED, deal_res, "Persistence/ZoeRecovery");
     }

   //--- 1a-bis) ZOE-REAUD2-002: PROCESSING_INTENT records with no matching
   //--- APPLIED record. A crash struck between "about to apply" and
   //--- "applied", so the economic effect is UNKNOWN. Applied records were
   //--- restored above and always win; anything left here is UNRESOLVED and
   //--- is neither retried nor counted as applied.
   n = g_recovery.CollectByType(ZOE_JR_DEAL_PROCESSING_INTENT, items);
   int unresolved_deals = 0;
   for(int i = 0; i < n; i++)
     {
      if(!items[i].checksum_valid)
        { g_rehyd_ledger.NoteCorrupt(ZOE_RHF_DEAL_LEDGER); continue; }
      ulong deal = (ulong)StringToInteger(CZoeRecovery::Field(items[i].payload, "Deal"));
      if(deal == 0)
        { g_rehyd_ledger.NoteCorrupt(ZOE_RHF_DEAL_LEDGER); continue; }
      if(g_reconciliation.DealState(deal) == ZOE_DEALST_APPLIED)
         continue;                       // the durable APPLIED record wins
      if(g_reconciliation.RestoreProcessingIntent(deal, items[i].written_at))
        {
         unresolved_deals++;
         //--- The exactly-once guarantee is not provable for this deal until
         //--- the economics are re-derived, so the family is unassessable and
         //--- ZOE_REHYD_COMPLETE is denied (ZOE-REAUD2-001).
         g_rehyd_ledger.NoteUnassessable(ZOE_RHF_DEAL_LEDGER);
        }
      else
         g_rehyd_ledger.NoteCapacityFailed(ZOE_RHF_DEAL_LEDGER);
     }
   if(unresolved_deals > 0)
     {
      g_reconciliation.NoteEconomicIntegrity(ZOE_ECOINT_RECONCILIATION_REQUIRED);
      ZoeResult unres;
      ZoeResultInit(unres, ZOE_STAGE_CORE);
      ZoeResultUnassessable(unres, ZOE_R_PERSISTENCE_RECOVERY_INCOMPLETE,
                            StringFormat("%d deal(s) carry a durable PROCESSING_INTENT with no "
                                         "APPLIED record; the economic effect is UNKNOWN and is "
                                         "neither retried nor assumed. EconomicIntegrityState = "
                                         "RECONCILIATION_REQUIRED", unresolved_deals));
      ZoeEmit(ZOE_EV_PERSISTENCE_RECOVERY_COMPLETED, unres, "Persistence/ZoeRecovery");
     }

   //--- 1b) TradeIntents (ZOE-AUD-004 lineage across the restart) --------
   n = g_recovery.CollectByType(ZOE_JR_TRADE_INTENT, items);
   int restored_intents = 0;
   for(int i = 0; i < n; i++)
     {
      if(!items[i].checksum_valid)
         { g_rehyd_ledger.NoteCorrupt(ZOE_RHF_TRADE_INTENT); continue; }
      g_rehyd_ledger.NoteExpected(ZOE_RHF_TRADE_INTENT);
      if(g_intents.RestoreEntry(
            items[i].entity_id,
            CZoeRecovery::Field(items[i].payload, "DecisionRecordID"),
            CZoeRecovery::Field(items[i].payload, "Strategy"),
            CZoeRecovery::Field(items[i].payload, "Direction"),
            CZoeRecovery::Field(items[i].payload, "ConfigSnapshotID"),
            (long)StringToInteger(CZoeRecovery::Field(items[i].payload, "ConfigGeneration")),
            (long)StringToInteger(CZoeRecovery::Field(items[i].payload, "ContractGeneration")),
            (datetime)StringToInteger(CZoeRecovery::Field(items[i].payload, "ValidUntil")),
            (CZoeRecovery::Field(items[i].payload, "Consumed") == "1")))
        {
         restored_intents++;
         g_rehyd_ledger.NoteRestored(ZOE_RHF_TRADE_INTENT);
        }
      else
         g_rehyd_ledger.NoteRestoreFailed(ZOE_RHF_TRADE_INTENT);
     }

   //--- 2) Execution attempts -------------------------------------------
   n = g_recovery.CollectByType(ZOE_JR_EXECUTION_SUBMISSION, items);
   int restored_attempts = 0;
   for(int i = 0; i < n; i++)
     {
      if(!items[i].checksum_valid)
         { g_rehyd_ledger.NoteCorrupt(ZOE_RHF_EXECUTION_ATTEMPT); continue; }
      g_rehyd_ledger.NoteExpected(ZOE_RHF_EXECUTION_ATTEMPT);
      if(g_adapter.RestoreEntry(
            items[i].entity_id,
            CZoeRecovery::Field(items[i].payload, "State"),
            CZoeRecovery::Field(items[i].payload, "PreflightID"),
            CZoeRecovery::Field(items[i].payload, "TradeIntentID"),
            CZoeRecovery::Field(items[i].payload, "ReservationID"),
            CZoeRecovery::Field(items[i].payload, "TradeCycleID"),
            StringToDouble(CZoeRecovery::Field(items[i].payload, "RequestedVolume")),
            StringToDouble(CZoeRecovery::Field(items[i].payload, "FilledVolume")),
            StringToDouble(CZoeRecovery::Field(items[i].payload, "RequestedPrice")),
            StringToDouble(CZoeRecovery::Field(items[i].payload, "AvgFill")),
            (ulong)StringToInteger(CZoeRecovery::Field(items[i].payload, "Order")),
            (ulong)StringToInteger(CZoeRecovery::Field(items[i].payload, "Deal")),
            (ulong)StringToInteger(CZoeRecovery::Field(items[i].payload, "Position")),
            (CZoeRecovery::Field(items[i].payload, "IsExit") == "1"),
            //--- ZOE-REAUD-004: the ORIGINAL instants are restored, never
            //--- re-stamped with the rehydration time.
            (datetime)StringToInteger(CZoeRecovery::Field(items[i].payload, "PreparedAt")),
            (datetime)StringToInteger(CZoeRecovery::Field(items[i].payload, "SubmittedAt")),
            (datetime)StringToInteger(CZoeRecovery::Field(items[i].payload, "ResultObservedAt")),
            (ENUM_ZOE_MODIFICATION_KIND)StringToInteger(
               CZoeRecovery::Field(items[i].payload, "ModificationKind")),
            StringToDouble(CZoeRecovery::Field(items[i].payload, "DesiredSL")),
            StringToDouble(CZoeRecovery::Field(items[i].payload, "DesiredTP"))))
        {
         restored_attempts++;
         g_rehyd_ledger.NoteRestored(ZOE_RHF_EXECUTION_ATTEMPT);
        }
      else
         g_rehyd_ledger.NoteRestoreFailed(ZOE_RHF_EXECUTION_ATTEMPT);
     }

   //--- 2b) ZOE-REAUD3-003/004: cancellation lifecycle, restored from its OWN
   //--- record type so the ExecutionAttempt snapshot above is untouched.
   n = g_recovery.CollectByType(ZOE_JR_EXECUTION_CANCELLATION, items);
   int restored_cancellations = 0;
   for(int i = 0; i < n; i++)
     {
      if(!items[i].checksum_valid)
        { g_rehyd_ledger.NoteCorrupt(ZOE_RHF_EXECUTION_ATTEMPT); continue; }
      string att = CZoeRecovery::Field(items[i].payload, "ExecutionAttemptID");
      if(StringLen(att) == 0)
        { g_rehyd_ledger.NoteCorrupt(ZOE_RHF_EXECUTION_ATTEMPT); continue; }
      g_rehyd_ledger.NoteExpected(ZOE_RHF_EXECUTION_ATTEMPT);
      if(g_adapter.RestoreCancellation(
            att,
            (ENUM_ZOE_CANCEL_STATE)StringToInteger(
               CZoeRecovery::Field(items[i].payload, "CancelState")),
            (long)StringToInteger(
               CZoeRecovery::Field(items[i].payload, "CancellationGeneration")),
            (datetime)StringToInteger(CZoeRecovery::Field(items[i].payload, "RequestedAt")),
            (datetime)StringToInteger(CZoeRecovery::Field(items[i].payload, "SubmittedAt")),
            (datetime)StringToInteger(CZoeRecovery::Field(items[i].payload, "ResultObservedAt")),
            (uint)StringToInteger(CZoeRecovery::Field(items[i].payload, "Retcode"))))
        {
         restored_cancellations++;
         g_rehyd_ledger.NoteRestored(ZOE_RHF_EXECUTION_ATTEMPT);
        }
      else
         g_rehyd_ledger.NoteRestoreFailed(ZOE_RHF_EXECUTION_ATTEMPT);
     }

   //--- 3) TradeCycles ---------------------------------------------------
   n = g_recovery.CollectByType(ZOE_JR_TRADE_CYCLE_STATE, items);
   int restored_cycles = 0;
   for(int i = 0; i < n; i++)
     {
      if(!items[i].checksum_valid)
         { g_rehyd_ledger.NoteCorrupt(ZOE_RHF_TRADE_CYCLE); continue; }
      g_rehyd_ledger.NoteExpected(ZOE_RHF_TRADE_CYCLE);
      if(g_cycles.RestoreEntry(
            items[i].entity_id,
            CZoeRecovery::Field(items[i].payload, "State"),
            CZoeRecovery::Field(items[i].payload, "Strategy"),
            CZoeRecovery::Field(items[i].payload, "Direction"),
            CZoeRecovery::Field(items[i].payload, "Ownership"),
            CZoeRecovery::Field(items[i].payload, "ConfigSnapshotID"),
            (long)StringToInteger(CZoeRecovery::Field(items[i].payload, "ContractGeneration")),
            StringToDouble(CZoeRecovery::Field(items[i].payload, "EntryPrice")),
            StringToDouble(CZoeRecovery::Field(items[i].payload, "VolumeOpen")),
            StringToDouble(CZoeRecovery::Field(items[i].payload, "VolumeFilled")),
            StringToDouble(CZoeRecovery::Field(items[i].payload, "LockedProfitMoney")),
            (long)StringToInteger(CZoeRecovery::Field(items[i].payload,
                                                      "EconomicFinalizationSequence")),
            (datetime)StringToInteger(CZoeRecovery::Field(items[i].payload,
                                                          "FinalEconomicEvidenceTime")),
            CZoeRecovery::Field(items[i].payload, "OpeningTradeIntentID")))
        {
         restored_cycles++;
         g_rehyd_ledger.NoteRestored(ZOE_RHF_TRADE_CYCLE);
        }
      else
         g_rehyd_ledger.NoteRestoreFailed(ZOE_RHF_TRADE_CYCLE);
     }

   //--- 4) Position membership, re-proven against the platform -----------
   n = g_recovery.CollectByType(ZOE_JR_OWNERSHIP_ASSERTION, items);
   int reattached = 0;
   for(int i = 0; i < n; i++)
     {
      if(!items[i].checksum_valid)
         { g_rehyd_ledger.NoteCorrupt(ZOE_RHF_POSITION_MEMBER); continue; }
      //--- entity_id is "POS-<ticket>", payload is the ExecutionAttemptID.
      string key = items[i].entity_id;
      if(StringSubstr(key, 0, 4) != "POS-")
         continue;
      ulong ticket = (ulong)StringToInteger(StringSubstr(key, 4));
      ZoeExecutionAttempt att;
      if(!g_adapter.GetById(items[i].payload, att))
         continue;
      string cycle_id = (StringLen(att.trade_cycle_id) > 0)
                        ? att.trade_cycle_id : ("TCY-" + att.execution_attempt_id);
      //--- ZOE-REAUD-005 (1.1.2): a durably recorded assertion re-establishes
      //--- the RUNTIME lineage too, so a journal outage later in this run
      //--- cannot un-prove a position that recovery already proved is ours.
      g_ownership.NoteRuntimeLineage(ticket, items[i].payload, true);
      g_rehyd_ledger.NoteExpected(ZOE_RHF_POSITION_MEMBER);
      if(g_cycles.AttachPosition(cycle_id, ticket))
        {
         reattached++;
         g_rehyd_ledger.NoteRestored(ZOE_RHF_POSITION_MEMBER);
        }
      else
         g_rehyd_ledger.NoteRestoreFailed(ZOE_RHF_POSITION_MEMBER);
     }

   g_rehydration = ZOE_REHYD_ENTITIES_REBUILT;

   //--- 5) Economic history ---------------------------------------------
   n = g_recovery.CollectByType(ZOE_JR_ECONOMIC_FINALIZATION, items);
   int restored_economics = 0;
   for(int i = 0; i < n; i++)
     {
      if(!items[i].checksum_valid)
         { g_rehyd_ledger.NoteCorrupt(ZOE_RHF_ECONOMIC); continue; }
      g_rehyd_ledger.NoteRecovered(ZOE_RHF_ECONOMIC);
      //--- ZOE-REAUD-011: the HISTORICAL scope identity and symbol are read
      //--- back from the record. Falling back to the current configuration
      //--- would re-attribute a closed cycle's economics to whatever scope
      //--- happens to be configured now, corrupting the loss-streak keys.
      string hist_scope  = CZoeRecovery::Field(items[i].payload, "EffectiveRiskScopeIdentity");
      string hist_symbol = CZoeRecovery::Field(items[i].payload, "Symbol");
      if(StringLen(hist_scope) == 0 || StringLen(hist_symbol) == 0)
        {
         //--- Written by an older build that did not record them. The scope
         //--- is UNRESOLVED, not "the current one" (GI-06).
         ZoeResult scope_res;
         ZoeResultInit(scope_res, ZOE_STAGE_ECONOMIC);
         ZoeResultUnassessable(scope_res, ZOE_R_PERSISTENCE_RECOVERY_INCOMPLETE,
                               StringFormat("finalization %s carries no historical "
                                            "EffectiveRiskScopeIdentity; it is NOT assumed to be "
                                            "the current scope and is excluded from the derived "
                                            "risk rebuild", items[i].entity_id));
         ZoeEmit(ZOE_EV_ECONOMIC_FINALIZATION_COMMITTED, scope_res,
                 "Management/ZoeEconomicLedger");
         continue;
        }
      ZoeEconomicEntry e;
      e.trade_cycle_id      = items[i].entity_id;
      e.risk_scope_identity = hist_scope;
      e.symbol              = hist_symbol;
      e.sequence            = (long)StringToInteger(
                                 CZoeRecovery::Field(items[i].payload,
                                                     "EconomicFinalizationSequence"));
      e.finalized_at        = (datetime)StringToInteger(
                                 CZoeRecovery::Field(items[i].payload,
                                                     "FinalEconomicEvidenceTime"));
      string net = CZoeRecovery::Field(items[i].payload, "NetPnL");
      e.net_known           = (StringLen(net) > 0);
      e.net_pnl             = e.net_known ? StringToDouble(net) : 0.0;
      e.is_adjustment       = false;
      e.in_use              = true;
      g_rehyd_ledger.NoteExpected(ZOE_RHF_ECONOMIC);
      if(g_risk_ledger.RestoreEntry(e))
        {
         restored_economics++;
         g_rehyd_ledger.NoteRestored(ZOE_RHF_ECONOMIC);
        }
      else
         g_rehyd_ledger.NoteRestoreFailed(ZOE_RHF_ECONOMIC);
     }

   //--- 5b) Append-only post-finalization adjustments (Sec.61).
   n = g_recovery.CollectByType(ZOE_JR_POST_FINALIZATION_ADJUST, items);
   for(int i = 0; i < n; i++)
     {
      //=================================================================
      // ZOE-REAUD3-001: an adjustment participates in the SAME completeness
      // accounting as every other authoritative fact. Losing one silently
      // while declaring ZOE_REHYD_COMPLETE would mean resuming with a
      // corrected cycle whose correction is missing - the derived risk
      // state would be wrong and would look sound.
      //=================================================================
      g_rehyd_ledger.NoteRecovered(ZOE_RHF_ECONOMIC_ADJUSTMENT);
      if(!items[i].checksum_valid)
        {
         g_rehyd_ledger.NoteCorrupt(ZOE_RHF_ECONOMIC_ADJUSTMENT);
         continue;
        }
      g_rehyd_ledger.NoteExpected(ZOE_RHF_ECONOMIC_ADJUSTMENT);
      //--- ZOE-REAUD-011 residual (1.1.2): the adjustment carries the
      //--- HISTORICAL identity of the cycle it corrects. The current runtime
      //--- scope is never substituted here.
      string adj_scope  = CZoeRecovery::Field(items[i].payload,
                                              "OriginalEffectiveRiskScopeIdentity");
      string adj_symbol = CZoeRecovery::Field(items[i].payload, "OriginalSymbol");
      if(StringLen(adj_scope) == 0 || StringLen(adj_symbol) == 0)
        {
         ZoeResult adj_res;
         ZoeResultInit(adj_res, ZOE_STAGE_ECONOMIC);
         ZoeResultUnassessable(adj_res, ZOE_R_PERSISTENCE_RECOVERY_INCOMPLETE,
                               "a post-finalization adjustment carries no historical "
                               "RiskScopeIdentity; it is NOT filed under the current scope and "
                               "is excluded from the derived rebuild (ZOE-REAUD-011)");
         ZoeEmit(ZOE_EV_POST_FINALIZATION_ADJUSTMENT_RECORDED, adj_res,
                 "Management/ZoeEconomicLedger");
         g_rehyd_ledger.NoteUnassessable(ZOE_RHF_ECONOMIC_ADJUSTMENT);
         continue;
        }
      ZoeEconomicEntry e;
      e.trade_cycle_id      = CZoeRecovery::Field(items[i].payload, "TradeCycleID");
      e.risk_scope_identity = adj_scope;
      e.symbol              = adj_symbol;
      e.sequence            = (long)StringToInteger(
                                 CZoeRecovery::Field(items[i].payload, "OriginalSequence"));
      e.finalized_at        = items[i].written_at;
      e.net_known           = true;
      e.net_pnl             = StringToDouble(CZoeRecovery::Field(items[i].payload, "DeltaNetPnL"));
      e.is_adjustment       = true;
      e.in_use              = true;
      if(g_risk_ledger.RestoreEntry(e))
        {
         restored_economics++;
         g_rehyd_ledger.NoteRestored(ZOE_RHF_ECONOMIC_ADJUSTMENT);
        }
      else
        {
         //--- The economic entry table is finite. A correction that cannot be
         //--- placed is a LOST authoritative fact, not a cosmetic gap.
         g_rehyd_ledger.NoteCapacityFailed(ZOE_RHF_ECONOMIC_ADJUSTMENT);
         ZoeResult lost;
         ZoeResultInit(lost, ZOE_STAGE_ECONOMIC);
         ZoeResultUnassessable(lost, ZOE_R_PERSISTENCE_RECOVERY_INCOMPLETE,
                               StringFormat("a post-finalization adjustment for %s could not be "
                                            "restored into the risk ledger; the derived economic "
                                            "history is INCOMPLETE (ZOE-REAUD3-001)",
                                            e.trade_cycle_id));
         ZoeEmit(ZOE_EV_POST_FINALIZATION_ADJUSTMENT_RECORDED, lost,
                 "Management/ZoeEconomicLedger");
        }
     }

   //--- 6) Reconcile with the platform ------------------------------------
   //--- Every restored non-terminal attempt is resolved against orders,
   //--- deals and positions through the SAME exactly-once path used by
   //--- OnTradeTransaction (ZOE-AUD-009).
   int reconciled_attempts = 0;
   double vstep = ZoeVolumeStep();
   for(int i = 0; i < g_adapter.Count(); i++)
     {
      ZoeExecutionAttempt a;
      if(!g_adapter.Get(i, a) || !a.in_use)
         continue;
      if(a.state == ZOE_EXS_TERMINAL_NO_FILL || a.state == ZOE_EXS_TERMINAL_WITH_FILL)
         continue;
      ZoeResult rr;
      g_reconciliation.ResolveUncertain(a.execution_attempt_id, g_adapter, g_intents, g_decision,
                                        g_cycles, g_reservations, g_ownership, g_recovery,
                                        g_journal.IsOpen(), vstep, g_journal, g_fence,
                                        g_audit, rr);
      ZoeEmit(ZOE_EV_EXECUTION_RECONCILIATION_COMPLETED, rr, "Execution/ZoeReconciliation");
      reconciled_attempts++;
     }

   //--- Ownership is re-proven, never inherited from the journal alone.
   ZoeResult own_res;
   int owned = 0, foreign = 0;
   g_symbol_ownership = g_ownership.AssessSymbolExposure(g_recovery, g_journal.IsOpen(),
                                                         owned, foreign, own_res);
   g_foreign_on_symbol = (foreign > 0);
   g_rehydration = ZOE_REHYD_PLATFORM_RECONCILED;

   //--- 7) Rebuild the derived risk state ---------------------------------
   ZoeGuardedDouble capital;
   double equity = AccountInfoDouble(ACCOUNT_EQUITY);
   if(equity > 0.0)
      ZoeSetDouble(capital, equity, "ACCOUNT_EQUITY");
   else
      ZoeUnresolvedDouble(capital, ZOE_R_RISK_STATE_UNASSESSABLE);

   ZoeResult rebuild_res;
   bool rebuilt = g_risk_ledger.Rebuild(g_loss_streak, capital, TimeCurrent(), rebuild_res);
   ZoeEmit(ZOE_EV_RISK_DERIVED_STATE_REBUILD_COMPLETED, rebuild_res, "Risk/ZoeRiskLedger");
   if(rebuilt)
     {
      ZoeResult conv;
      g_risk_ledger.VerifyReplayConvergence(1e-8, conv);
      ZoeEmit(ZOE_EV_RISK_DERIVED_STATE_REBUILD_COMPLETED, conv, "Risk/ZoeRiskLedger");
     }
   g_rehydration = ZOE_REHYD_DERIVED_REBUILT;

   //--- 8) Active management is enabled regardless of entry eligibility
   //--- (GI-08). Entry eligibility is evaluated separately, afterwards.
   g_rehydration      = ZOE_REHYD_MANAGEMENT_ENABLED;
   g_rehydration_note = StringFormat(
                           "reservations=%d intents=%d attempts=%d cycles=%d positionsReattached=%d "
                           "economicFacts=%d attemptsReconciled=%d derivedRebuilt=%s "
                           "recoveryComplete=%s",
                           restored_reservations, restored_intents, restored_attempts,
                           restored_cycles, reattached, restored_economics, reconciled_attempts,
                           (rebuilt ? "true" : "false"),
                           (summary.complete ? "true" : "false"));

   //=================================================================
   // ZOE-REAUD2-001: RECOVERY_SOURCE_COMPLETE != RUNTIME_REHYDRATION_COMPLETE
   //
   // `summary.complete` says the durable source could be READ. It says
   // nothing about whether the runtime registries ABSORBED it: each has a
   // fixed capacity and `RestoreEntry()` can fail per entity. Build 1.1.1
   // read only the first dimension, so 15 recovered cycles and 14 restored
   // ones still produced COMPLETE and ZOE resumed blind to one cycle.
   //
   // COMPLETE now requires BOTH dimensions. Any restore failure, capacity
   // overflow, corrupt record or unassessable gap in a mandatory family
   // makes the runtime state INCOMPLETE, which blocks new decisions.
   //=================================================================
   string rehyd_diag = "";
   bool runtime_rebuilt = g_rehyd_ledger.RuntimeRehydrationComplete(rehyd_diag);
   g_rehydration_note += "; runtimeRehydration=" +
                         (runtime_rebuilt ? "COMPLETE" : "INCOMPLETE [" + rehyd_diag + "]");

   if(summary.complete && rebuilt && runtime_rebuilt)
      g_rehydration = ZOE_REHYD_COMPLETE;
   else
      g_rehydration = ZOE_REHYD_FAILED;

   ZoeResult res;
   ZoeResultInit(res, ZOE_STAGE_CORE);
   if(g_rehydration == ZOE_REHYD_COMPLETE)
      ZoeResultOk(res, ZOE_R_PERSISTENCE_RECOVERY_COMPLETED, g_rehydration_note);
   else
      ZoeResultUnassessable(res, ZOE_R_PERSISTENCE_RECOVERY_INCOMPLETE, g_rehydration_note);
   ZoeEmit(ZOE_EV_PERSISTENCE_RECOVERY_COMPLETED, res, "ZOE.mq5");
   return(g_rehydration == ZOE_REHYD_COMPLETE);
  }

//+------------------------------------------------------------------+
//| Build the gate inputs for the decision engine                     |
//+------------------------------------------------------------------+
void ZoeBuildGateInputs(ZoeGateInputs &g)
  {
   ZoeGateInputsInit(g);
   g.operator_paused       = g_commands.IsPaused();
   g.config_validity       = g_config.Validity();
   g.config_ack_state      = g_config.AckState();
   g.config_generation     = g_config.Generation();
   //--- BLOCKER 08: contagem de TradeCycles abertos no RiskDay corrente.
   g.trades_today = ZoeTradeCyclesOpenedToday();
   long max_per_day = 0;
   g.trades_per_day_known = g_config.GetLong(ZOE_P_MAX_TRADES_PER_DAY, max_per_day);
   g.max_trades_per_day   = max_per_day;

   //--- BLOCKER 03: spread medido como RAZAO DE ATR, na mesma unidade do
   //--- limite. Sem ATR valido o gate declara-se desconhecido em vez de
   //--- comparar numeros de dominios diferentes (GI-06).
   double spread_price = 0.0, atr_now = 0.0;
   double bid_now = SymbolInfoDouble(g_symbol, SYMBOL_BID);
   double ask_now = SymbolInfoDouble(g_symbol, SYMBOL_ASK);
   if(ask_now > 0.0 && bid_now > 0.0)
      spread_price = ask_now - bid_now;
   bool have_atr_gate = ZoeTryGet(g_regime.Snapshot().atr, atr_now);
   double max_ratio = 0.0;
   bool have_max_ratio = g_config.GetDouble(ZOE_P_MAX_SPREAD_ATR_RATIO, max_ratio);
   if(have_atr_gate && atr_now > 0.0 && spread_price > 0.0 && have_max_ratio)
     {
      g.spread_atr_ratio     = spread_price / atr_now;
      g.max_spread_atr_ratio = max_ratio;
      g.spread_ratio_known   = true;
     }

   g.contract_recon        = g_contract.ReconState();
   g.contract_blocks       = g_contract.BlocksNewDecisions();
   g.data_state            = g_sync.State();
   g.audit_assurance       = g_audit.MandatoryAuditAssurance();
   g.telemetry_integrity   = g_audit.Integrity();
   g.persistence_assurance = g_journal.Assurance();
   g.risk_derived_state    = g_risk_ledger.DerivedState();
   g.post_fill_risk        = g_risk.PostFillState();
   g.ownership             = g_symbol_ownership;
   g.news_state            = g_news_state;
   g.session_open          = g_session_open;
   g.fencing_capability    = g_fence.Capability();
   g.fencing_held          = g_fence.IsHeld();
   //--- ZOE-AUD-011: from the committed configuration, never hardcoded.
   g.multi_instance_mode_requested = g_multi_instance;
   //--- ZOE-AUD-010
   g.netting_account            = g_netting_account;
   g.foreign_exposure_on_symbol = g_foreign_on_symbol;

   ZoeResult risk_res;
   g.risk_limits_breached = g_risk.LimitsBlockNewRisk(g_risk_ledger, g_loss_streak,
                                                      g_reservations, risk_res);
   g.risk_block_reason    = risk_res.reason;

   ZoeResult netting_res;
   g.netting_conflict = !g_cycles.NettingAdmission(g_symbol, netting_res);
  }

//+------------------------------------------------------------------+
//--- Sec.68: acrescenta um motivo sem nunca ultrapassar a capacidade.
void ZoePanelAddBlocker(ZoePanelModel &m, const string reason_ptbr)
  {
   if(m.blocker_count >= ZOE_PANEL_MAX_BLOCKERS)
      return;
   m.blockers[m.blocker_count] = reason_ptbr;
   m.blocker_count++;
  }

void ZoeBuildPanelModel(ZoePanelModel &m)
  {
   //=================================================================
   // Sec.68 - motivos de bloqueio em ORDEM CAUSAL, traduzidos.
   // O primeiro e o que realmente impede a operacao; os seguintes sao
   // contexto. Tres no maximo: uma lista de trinta codigos nao informa.
   //=================================================================
   m.blocker_count   = 0;
   //--- Sec.58: vem da configuracao COMMITTED, nao do input diretamente.
   bool console_on = true;
   g_config.GetBool(ZOE_P_CONSOLE_ENABLED, console_on);
   m.console_enabled = console_on;

   //--- Sec.29: o painel precisa da contagem real, nao da palavra WARMUP.
   m.atr_observations          = g_atr_observations;
   m.atr_observations_required = ZOE_MINATR_MEDIAN_WINDOW;
   m.atr_bootstrap_label       = ZoeAtrBootstrapToStringPtBr(g_atr_bootstrap);
   m.atr_bootstrap_ready       = (g_atr_bootstrap == ZOE_ATR_BOOTSTRAP_READY);
   //--- Dependencia: o painel so mostra Dados/ATR como avaliados quando
   //--- a configuracao esta mesmo valida e committed.
   m.config_ready = (g_config.Validity() == ZOE_CFGV_VALID && g_config.Generation() > 0);
   if(g_rehydration != ZOE_REHYD_COMPLETE)
      ZoePanelAddBlocker(m, "Recuperacao de estado incompleta apos reinicio "
                            "(codigo tecnico: REHYDRATION_INCOMPLETE)");
   if(g_config.Validity() != ZOE_CFGV_VALID)
      ZoePanelAddBlocker(m, "Configuracao invalida ou aguardando confirmacao "
                            "(codigo tecnico: CFG_INVALID)");
   if(g_sync.State() != ZOE_DATA_OK)
      ZoePanelAddBlocker(m, StringFormat("Dados de mercado: %s "
                                         "(codigo tecnico: DATA_%s)",
                                         ZoeDataStateToString(g_sync.State()),
                                         ZoeDataStateToString(g_sync.State())));
   if(!g_journal.IsOpen())
      ZoePanelAddBlocker(m, "Persistencia autoritativa indisponivel "
                            "(codigo tecnico: PERSISTENCE_UNAVAILABLE)");
   if(g_commands.IsPaused())
      ZoePanelAddBlocker(m, "Entradas pausadas pelo operador "
                            "(codigo tecnico: PAUSED_BY_OPERATOR)");

   m.symbol              = g_symbol;
   m.signal_timeframe    = g_effective_tf;
   m.environment_mode    = CZoeSymbolEnvironment::DetectMode();
   m.run_short           = g_ids.RunShort();
   m.instance_short      = StringSubstr(g_instance_id, 0, 12);
   m.baseline_id         = ZOE_ARCHITECTURE_BASELINE_ID;
   m.build_version       = ZOE_BUILD_VERSION;
   m.core_initialized    = g_core_initialized;
   m.availability        = g_decision.Availability().availability;
   m.availability_vector = g_decision.Availability();
   m.config_validity     = g_config.Validity();
   m.config_ack          = g_config.AckState();
   m.config_generation   = g_config.Generation();
   m.data_state          = g_sync.State();
   g_audit.StateVector(m.telemetry);
   m.persistence         = g_journal.Assurance();
   m.fencing             = g_fence.Capability();

   ZoeStructureSnapshot ss = g_structure.Snapshot();
   m.structure_state       = ss.state;
   m.protected_available   = ss.protected_available;
   m.liquidity_interaction = g_liquidity.LastInteraction();
   m.candle_flow_available = g_flow.Available();
   m.regime                = g_regime.Snapshot();
   m.contract_generation   = g_contract.Generation();
   m.profile_id            = g_config.Profile().profile_id;
   m.asset_class           = g_config.Profile().asset_class;

   double spread = 0.0;
   ZoeResult sres;
   if(g_env.CurrentSpreadPoints(spread, sres))
      ZoeSetDouble(m.spread_points, spread, "SymbolInfoTick");
   else
      ZoeUnresolvedDouble(m.spread_points, ZOE_R_DATA_STALE);

   ZoeDecisionRecord rec;
   if(g_decision.LastRecord(rec))
     {
      m.candidate_strategy  = rec.strategy;
      m.candidate_direction = rec.direction;
      m.mandatory_result    = rec.hard_condition_result;
      m.quality             = rec.quality;
      m.router_state        = rec.router_result;
      m.decision_record_id  = rec.decision_record_id;
     }
   else
     {
      m.candidate_strategy  = ZOE_STRAT_NONE;
      m.candidate_direction = ZOE_DIR_NONE;
      m.mandatory_result    = ZOE_CR_NOT_EVALUATED;
      ZoeUnresolvedDouble(m.quality.score, ZOE_R_SIGNAL_QUALITY_WEIGHTS_UNAVAILABLE);
      m.quality.applicable_count   = 0;
      m.quality.valid_weight_count = 0;
      m.quality.weight_sum         = 0.0;
      m.quality.reason             = ZOE_REASON_NONE;
      m.quality.diagnostic         = "";
      m.router_state        = ZOE_ROUTE_IDLE;
      m.decision_record_id  = "";
     }

   g_risk.BuildStateVector(g_risk_ledger, g_loss_streak, g_reservations, m.risk);
   m.active_cycle_count = g_cycles.ActiveCount();
   m.paused             = g_commands.IsPaused();
   m.console_filter     = g_console.Filter();
   m.rehydration        = g_rehydration;
   m.physical_protection_required = g_physical_protection_required;
  }

//+------------------------------------------------------------------+
void ZoeWriteTimeline(const bool state_changed)
  {
   ZoeGuardedLong interval;
   g_config.GetGuardedLong(ZOE_P_STATE_TIMELINE_INTERVAL_SEC, interval);
   datetime now = TimeCurrent();
   if(!g_timeline.ShouldSnapshot(now, interval, state_changed))
      return;

   ZoeStateTimelineRow row;
   row.as_of                 = now;
   row.symbol                = g_symbol;
   row.timeframe             = g_effective_tf;
   row.data_state            = g_sync.State();
   ZoeStructureSnapshot ss   = g_structure.Snapshot();
   row.structure_state       = ss.state;
   row.last_structure_event  = ss.last_event;
   row.liquidity_interaction = g_liquidity.LastInteraction();
   row.candle_flow_available = g_flow.Available();
   ZoeRegimeSnapshot rs      = g_regime.Snapshot();
   row.structural_regime     = rs.structural;
   row.volatility_regime     = rs.volatility;
   row.market_condition      = rs.condition;
   row.availability          = g_decision.Availability();
   g_risk.BuildStateVector(g_risk_ledger, g_loss_streak, g_reservations, row.risk);
   row.config_validity       = g_config.Validity();
   row.config_generation     = g_config.Generation();
   row.contract_generation   = g_contract.Generation();
   g_audit.StateVector(row.telemetry);
   row.persistence_assurance = g_journal.Assurance();
   row.fencing_capability    = g_fence.Capability();

   double spread = 0.0;
   ZoeResult sres;
   if(g_env.CurrentSpreadPoints(spread, sres))
      ZoeSetDouble(row.spread, spread, "SymbolInfoTick");
   else
      ZoeUnresolvedDouble(row.spread, ZOE_R_DATA_STALE);
   row.spread_unit = ZOE_SPREAD_UNIT_POINTS;
   row.atr         = rs.atr;

   ZoeResult wres;
   g_timeline.Write(row, wres);
  }

//+------------------------------------------------------------------+
//| OnInit                                                            |
//+------------------------------------------------------------------+
int OnInit()
  {
   g_symbol = _Symbol;
   g_manifest.Build();
   g_config.Build();


   //--- 1) IDENTITY (Sec.8) -------------------------------------------
   ZoeInstanceIdentityResult identity;
   ZoeResolvePersistentInstanceID(InpInstanceLabel, g_symbol,
                                  AccountInfoInteger(ACCOUNT_LOGIN),
                                  AccountInfoString(ACCOUNT_SERVER),
                                  InpUseCommonFolder, identity);
   g_instance_id      = identity.instance_id;
   g_identity_durable = identity.persisted;

   g_run_id          = "RUN-" + StringSubstr(ZoeHex64(ZoeFnv1a64(
                          g_instance_id + IntegerToString((long)TimeLocal()) +
                          IntegerToString((long)GetMicrosecondCount()))), 0, 12);
   g_ids.Bind(g_instance_id, g_run_id);

   //=================================================================
   // Sec.3/4 - ORDEM CORRETA DO ARRANQUE
   //
   //    1. terminal e simbolo
   //    2. Parameter Registry            g_config.Build()
   //    3. PersistentInstanceID          <-- resolvido acima
   //    4. Audit
   //    5. Journal autoritativo
   //    6. Autoridade de bootstrap/config, com chave = InstanceID
   //    7. Recuperar configuracao committed anterior, se existir
   //    8. Sem configuracao anterior -> carregar e COMMITTAR o profile
   //       assinado; com configuracao anterior -> restaurar, NAO
   //       sobrepor
   //    9. Overrides explicitos do utilizador -> Validate -> ACK
   //   10. Commit -> EffectiveConfiguration
   //   11. Magic / RiskCoordinationDomain -> fencing final de execucao
   //   12. Subsistemas, rehidratacao, CoreReady
   //
   // O bug era o passo 8 acontecer antes dos passos 4-6: o proprio
   // Commit() exige Audit e Journal, entao o profile era validado,
   // assinado... e o commit falhava. Depois, com a infraestrutura ja
   // aberta, ninguem repetia a autoridade do profile assinado - e a
   // instalacao limpa ficava sem configuracao committed nenhuma.
   //
   // Sec.4 - a circularidade resolve-se separando as autoridades: o
   // commit da configuracao e ancorado no PersistentInstanceID, que
   // existe antes de tudo; o fencing FINAL de execucao, que precisa de
   // Magic e RiskScope, so e exigido depois de a configuracao existir.
   //=================================================================
   g_integrity_epoch = g_ids.Next(ZOE_ID_TELEMETRY_INTEGRITY_EPOCH);

   //--- 2) TELEMETRY ---------------------------------------------------
   bool audit_open    = g_audit.Open(g_instance_id, g_run_id, g_integrity_epoch, InpUseCommonFolder);
   bool ledger_open   = g_trade_ledger.Open(g_instance_id, InpUseCommonFolder);
   bool timeline_open = g_timeline.Open(g_instance_id, InpUseCommonFolder);

   //--- 3) FENCING (Sec.74/75) ----------------------------------------
   ZoeResult fence_res;
   g_fence.Acquire(g_instance_id + "|" + g_symbol, g_instance_id, InpUseCommonFolder, fence_res);
   ZoeEmit(ZOE_EV_EXECUTION_FENCING_STATE_CHANGED, fence_res, "Persistence/ZoeFencing");

   //--- 4) AUTHORITATIVE JOURNAL (Sec.73) ------------------------------
   ZoeResult journal_res;
   bool journal_open = g_journal.Open(g_instance_id, InpUseCommonFolder, journal_res);
   ZoeEmit(ZOE_EV_AUTHORITATIVE_PERSISTENCE_ASSURANCE_CHANGED, journal_res, "Persistence/ZoeJournal");

   //--- Declare the baseline as a MANDATORY_AUDIT event (GI-67).
   ZoeEventContext bctx;
   ZoeEventContextInit(bctx);
   bctx.source_module = "Core/ZoeBaselineManifest";
   bctx.symbol        = g_symbol;
   bctx.payload       = StringFormat("BaselineID=%s;BaselineHash=%s;Build=%s;"
                                     "EventRegistryRevision=%d;ReasonRegistryRevision=%d",
                                     ZOE_ARCHITECTURE_BASELINE_ID, g_manifest.BaselineHash(),
                                     ZOE_BUILD_VERSION, ZOE_EVENT_REGISTRY_REV,
                                     ZOE_REASON_CODE_REGISTRY_REVISION);
   g_audit.Emit(ZOE_EV_BASELINE_DECLARED, ZOE_STAGE_CORE, ZOE_SEVERITY_NOTICE,
                ZOE_OUTCOME_OK, ZOE_R_BASELINE_DECLARED, bctx,
                "ZOE build declares its ArchitectureBaselineID");

   if(journal_open)
     {
      ZoeResult start_res;
      g_journal.Append(ZOE_JR_INSTANCE_START, g_instance_id,
                       StringFormat("RunID=%s;Symbol=%s;Build=%s;IdentityDurable=%s",
                                    g_run_id, g_symbol, ZOE_BUILD_VERSION,
                                    (g_identity_durable ? "true" : "false")),
                       g_fence, start_res);
     }

   //--- 5) RECOVERY read (Sec.52 / GI-50) ------------------------------
   ZoeResult recovery_res;
   g_recovery.Run(g_journal, recovery_res);
   ZoeEmit(ZOE_EV_PERSISTENCE_RECOVERY_STARTED, recovery_res, "Persistence/ZoeRecovery");
   ZoeRecoverySummary rsum = g_recovery.Summary();
   g_cycles.SeedFinalizationSequence(rsum.max_finalization_sequence);

   //--- 6) CONFIGURATION -----------------------------------------------
   g_config.SetRunStarted(false, g_run_id);
   //--- Sec.9: a classe de ativo e reconhecida automaticamente a partir do
   //--- simbolo + metadata. Um conflito entre os dois produz
   //--- ASSET_CLASS_UNASSESSABLE e bloqueia, em vez de adivinhar.
   //=================================================================
   // Sec.12/13 - DETETAR A CLASSE DE ATIVO ANTES DE RESOLVER O PROFILE
   //
   //   NormalizeSymbol -> DetectAssetClass -> ResolveProfile
   //
   // `ResolveProfile()` era chamado com `g_asset_class` ainda por
   // reconhecer, porque o reconhecimento acontecia dentro de
   // ZoeApplyOperationalProfile(), mais tarde. O XAUUSD era reconhecido
   // - tarde demais: a metadata da configuracao ja tinha ficado com
   // AssetClass = UNRESOLVED, ProfileSource = NONE e ProfileID vazio, e
   // ninguem voltava atras para a corrigir.
   //=================================================================
   //--- O log do recognizer, exigido pela especificacao: a decisao fica
   //--- auditavel a partir do Journal, em vez de reconstruida por deducao.
   ZoeSymbolRecognition recog;
   g_asset_class = ZoeRecognizeAssetClassDetailed(g_symbol, recog);
   g_asset_diagnostic = ZoeRecognitionReport(recog);
   if(InpVerboseInitReport)
      Print("ZOE recognizer: ", g_asset_diagnostic);
   if(journal_open)
     {
      ZoeResult rec_res;
      g_journal.Append(ZOE_JR_INSTANCE_START, g_instance_id + "|RECOGNIZER",
                       g_asset_diagnostic, g_fence, rec_res);
     }
   ENUM_ZOE_ASSET_CLASS detected = ZOE_AC_UNRESOLVED;
   if(g_asset_class == ZOE_ASSETREC_PRECIOUS_METAL)
      detected = ZOE_AC_PRECIOUS_METAL;

   //=================================================================
   // BLOCKER 5 - PROVENIENCIA DO PROFILE
   //
   // Reconhecer XAUUSD e uma DETECCAO do sistema, nao uma escolha do
   // operador. `ResolveProfile()` marcava-a como USER_OVERRIDE, o que
   // fazia a proveniencia mentir sobre quem decidiu - e deixava o
   // ProfileID vazio, porque o caminho de override so conhece
   // "PROFILE_PRECIOUS_METAL" generico.
   //
   // ProfileSource passa a ser OPERATIONAL_PROFILE e o ProfileID e o
   // do profile assinado. As tres metadatas ja iam no payload do
   // commit; agora tambem voltam de la no restart.
   //=================================================================
   if(detected == ZOE_AC_PRECIOUS_METAL)
      g_config.ResolveOperationalProfile(detected, ZOE_PROFILE_XAUUSD_M1_PADRAO_V1, g_symbol);
   else
      g_config.ResolveProfile(detected, g_symbol);

   //--- ZOE-AUD-003: restore the committed configuration and its generation
   //--- from the journal BEFORE staging anything. The next commit will use
   //--- restored_generation + 1.
   long   restored_gen  = 0;
   string restored_blob = "";
   string restored_hash = "";
   string restored_profile_id = "";
   int    restored_src = 0, restored_ac = 0;
   if(g_recovery.LastConfigCommitWithProvenance(restored_gen, restored_blob, restored_hash,
                                                restored_profile_id, restored_src, restored_ac))
     {
      //--- BLOCKER 5: restaura tambem QUEM produziu esta configuracao.
      if(StringLen(restored_profile_id) > 0)
         g_config.RestoreProfileProvenance((ENUM_ZOE_ASSET_CLASS)restored_ac,
                                           (ENUM_ZOE_PROFILE_SOURCE)restored_src,
                                           restored_profile_id);
      ZoeResult restore_res;
      g_config.RestoreCommitted(restored_gen, restored_blob, restore_res);
      ZoeEmit(ZOE_EV_CONFIGURATION_LOADED, restore_res, "Config/ZoeConfiguration",
              StringFormat("restored ConfigGeneration=%I64d from the durable journal", restored_gen));
     }

   //=================================================================
   // Sec.3 passos 8/9 - PROFILE ASSINADO vs CONFIGURACAO RESTAURADA
   //
   // Um profile assinado nunca sobrepoe uma configuracao committed que
   // ja existe: a segunda representa decisoes que alguem tomou e que
   // foram gravadas de forma duravel. So numa instalacao limpa - sem
   // geracao restaurada - e que o profile e carregado e committed.
   //=================================================================
   //--- Sec.17: valida DE FACTO a configuracao restaurada antes de
   //--- decidir que ela existe. Antes decidia-se com um relatorio ainda
   //--- em UNASSESSABLE - uma pergunta que ainda nao tinha sido feita.
   string restored_diag = "";
   bool have_restored_config = g_config.ValidateRestoredConfiguration(restored_gen,
                                                                      restored_blob,
                                                                      restored_diag);
   g_config_boot_path = (have_restored_config ? "RESTORED_COMMITTED_CONFIGURATION"
                                              : "SIGNED_PROFILE_FRESH_INSTALL");
   ZoeResult profile_res;
   ZoeResultInit(profile_res, ZOE_STAGE_VALIDATION);
   if(!have_restored_config)
     {
      //--- Sec.5: o profile assinado NAO exige que o utilizador finja
      //--- confirmar valores que ja sao o baseline aprovado.
      g_profile_committed_at_boot = ZoeApplyOperationalProfile(profile_res);
     }
   else
     {
      ZoeLoadProfileXauusdM1(g_profile);
      g_asset_class = ZoeRecognizeAssetClass(g_symbol, g_asset_diagnostic);
      g_profile_loaded = true;
      ZoeResultOk(profile_res, ZOE_REASON_NONE,
                  StringFormat("configuracao committed anterior restaurada (geracao %I64d); "
                               "o profile assinado NAO a sobrepoe", restored_gen));
     }
   ZoeEmit(ZOE_EV_CONFIGURATION_VALIDATED, profile_res, "Config/ZoeOperationalProfiles");
   if(InpVerboseInitReport)
      Print("ZOE boot: ", g_config_boot_path, " | ", restored_diag);

   ZoeStageInputs();
   g_config.Validate(false);
   ZoeResult vres;
   ZoeResultInit(vres, ZOE_STAGE_VALIDATION);
   if(g_config.Validity() == ZOE_CFGV_VALID)
      ZoeResultOk(vres);
   else
      ZoeResultBlock(vres, ZOE_R_CFG_VALIDATION_UNASSESSABLE,
                     "configuration is not VALID; new decisions are blocked");
   ZoeEmit(ZOE_EV_CONFIGURATION_VALIDATED, vres, "Config/ZoeConfigValidator");

   //--- ZOE-AUD-018: NO auto-acknowledgment. When the candidate requires an
   //--- acknowledgment, the commit is deferred and the panel command
   //--- ACKNOWLEDGE CHANGE must be used by the operator.
   ZoeResult commit_res;
   ZoeResultInit(commit_res, ZOE_STAGE_VALIDATION);
   bool committed = false;
   if(g_config.AckState() == ZOE_ACK_REQUIRED_UNSATISFIED)
     {
      ZoeResultBlock(commit_res, ZOE_R_CFG_ACK_REQUIRED,
                     "an explicit acknowledgment is required before this configuration may be "
                     "committed (ACKNOWLEDGMENT_CANNOT_BE_DEFAULTED_TRUE)");
      ZoeEmit(ZOE_EV_CONFIGURATION_REJECTED, commit_res, "Config/ZoeConfiguration");
     }
   else
      committed = g_config.Commit(g_journal, g_fence, g_audit, commit_res);
   g_config.SetRunStarted(true, g_run_id);

   //--- 7) Subsystems that depend on the COMMITTED configuration --------
   bool subsystems_ok = ZoeInitializeConfiguredSubsystems();

   //--- 8) REHYDRATION (ZOE-AUD-002) ------------------------------------
   if(journal_open && subsystems_ok)
      ZoeRehydrate();
   else
     {
      g_rehydration      = ZOE_REHYD_FAILED;
      g_rehydration_note = "rehydration skipped: journal or configured subsystems unavailable";
     }

   //--- 9) Sec.159 EXECUTION GATE ----------------------------------------
   bool foundation_ok = (journal_open && audit_open && g_fence.IsHeld() &&
                         g_journal.SufficientForNewRisk() &&
                         g_audit.SufficientForNewDecisions() &&
                         g_rehydration == ZOE_REHYD_COMPLETE);
   g_adapter.EnableExecution(foundation_ok);

   //--- 10) TESTER --------------------------------------------------------
   g_tester.Probe(CZoeSymbolEnvironment::DetectMode(), journal_open, audit_open,
                  g_fence.Capability(), g_news_provider.Available());
   g_tester.DeclareRun(g_run_id, g_instance_id, g_symbol, g_effective_tf,
                       CZoeSymbolEnvironment::DetectMode(), g_config.SnapshotID(),
                       g_config.Registry().ConfiguredStateHash(),
                       g_config.Registry().EffectiveSemanticHash());
   ZoeResult role_res;
   g_tester.DeclareDatasetRole(ZOE_DSR_ENGINEERING_DEBUG, ZOE_LANE_ENGINEERING_PIPELINE, role_res);
   g_tester.DeclareClaimReadiness(ZOE_CRD_NOT_READY_MISSING_GOVERNANCE);

   g_optimizer.Build(g_config.Registry(), g_config.SnapshotID(),
                     g_config.Registry().EffectiveSemanticHash());
   g_optimizer.BindSemanticHash(g_config.Registry().EffectiveSemanticHash());

   //--- 11) NEGATIVE-PATH HARNESS (Sec.168) -------------------------------
   if(InpRunSelfTest)
     {
      g_faults.SetEnabled(true);
      //--- BLOCKER 18: sandbox obrigatorio. A configuracao de producao e
      //--- passada apenas para ser fotografada antes e depois.
      g_faults.RunIsolatedSelfTest(g_config);
      ZoeResult harness_res;
      ZoeResultInit(harness_res, ZOE_STAGE_TESTER);
      if(g_faults.FailedCount() == 0)
         ZoeResultOk(harness_res, ZOE_REASON_NONE,
                     StringFormat("self-test passed=%d unobserved=%d",
                                  g_faults.PassedCount(), g_faults.UnobservedCount()));
      else
         ZoeResultFail(harness_res, ZOE_R_VALIDATION_BRANCH_NOT_OBSERVABLE,
                       StringFormat("self-test FAILED checks=%d", g_faults.FailedCount()));
      ZoeEmit(ZOE_EV_FAULT_INJECTED, harness_res, "Tester/ZoeFaultInjection");

      //--- Spec section 25: consolidated run report on disk, so the evidence
      //--- is auditable instead of scattered across the Experts tab.
      if(StringLen(InpHarnessReportFile) > 0)
        {
         if(g_faults.WriteRunReport(InpHarnessReportFile, g_run_id, ZOE_BUILD_VERSION,
                                    ZOE_ARCHITECTURE_BASELINE_ID, g_symbol))
            Print("ZOE harness report written: ", InpHarnessReportFile);
         else
            Print("ZOE harness report COULD NOT be written: ", InpHarnessReportFile);
        }
      PrintFormat("ZOE HARNESS: checks=%d passed=%d failed=%d notExecuted=%d "
                  "injectionDependent=%d injectionEffective=%d",
                  g_faults.CheckCount(), g_faults.PassedCount(), g_faults.FailedCount(),
                  g_faults.UnobservedCount(), g_faults.InjectionTestCount(),
                  g_faults.EffectiveInjectionCount());
     }

   //--- 12) PARITY ---------------------------------------------------------
   g_parity.Evaluate(g_tester, g_config.Registry().ConfiguredStateHash(),
                     g_config.Registry().EffectiveSemanticHash(),
                     journal_open, audit_open, g_fence.Capability(),
                     g_boundary.Violations(), false);

   g_core_initialized = (subsystems_ok && journal_open && audit_open);

   //--- 13) INIT REPORT ------------------------------------------------------
   g_init_report  = "\n" + g_manifest.HeaderBlock();
   g_init_report += "\nPersistentInstanceID  = " + g_instance_id +
                    (g_identity_durable ? "  [DURABLE]" : "  [NOT PERSISTED - identity unproven]") + "\n";
   g_init_report += "RunID                 = " + g_run_id + "\n";
   g_init_report += "TelemetryIntegrityEpoch = " + g_integrity_epoch + "\n";
   g_init_report += "RehydrationState      = " + EnumToString(g_rehydration) + "\n";
   g_init_report += "  " + g_rehydration_note + "\n\n";
   g_init_report += g_journal.Report() + "\n";
   g_init_report += g_fence.Report() + "\n";
   g_init_report += g_recovery.Report() + "\n";
   g_init_report += g_audit.Report() + "\n";
   g_init_report += g_config.Report() + "\n";
   g_init_report += g_contract.Report() + "\n";
   g_init_report += g_env.Report() + "\n";
   g_init_report += g_risk.Report() + "\n";
   g_init_report += g_reservations.Report() + "\n";
   g_init_report += g_cycles.Report() + "\n";
   g_init_report += g_adapter.Report() + "\n";
   g_init_report += g_reconciliation.Report() + "\n";
   g_init_report += g_swings.Report() + "\n";
   g_init_report += g_liquidity.Report() + "\n";
   g_init_report += g_regime.Report() + "\n";
   g_init_report += g_lsr.Report() + g_spc.Report() + g_bar.Report() + "\n";
   g_init_report += g_router.Report() + "\n";
   g_init_report += g_exit_arbiter.Report() + "\n";
   g_init_report += g_tester.Report() + "\n";
   g_init_report += g_parity.Report() + "\n";
   g_init_report += g_optimizer.Report() + "\n";
   g_init_report += g_faults.Report() + "\n";
   g_init_report += g_faults.UninjectableReport() + "\n";
   g_init_report += g_manifest.ImplMatrixText() + "\n";
   g_init_report += g_manifest.InvariantMatrixText() + "\n";
   g_init_report += g_manifest.DebtText() + "\n";

   if(InpVerboseInitReport)
      Print(g_init_report);

   ZoeResult init_res;
   ZoeResultInit(init_res, ZOE_STAGE_CORE);
   if(g_core_initialized)
      ZoeResultOk(init_res, ZOE_R_LIFECYCLE_INIT_COMPLETED,
                  StringFormat("committed=%s executionEnabled=%s rehydration=%s",
                               (committed ? "true" : "false"),
                               (g_adapter.ExecutionEnabled() ? "true" : "false"),
                               EnumToString(g_rehydration)));
   else
      ZoeResultFail(init_res, ZOE_R_LIFECYCLE_INIT_FAILED,
                    "core subsystems are not fully available");
   ZoeEmit(ZOE_EV_INSTANCE_STARTED, init_res, "ZOE.mq5");

   Print("ZOE: OperationalDeploymentAuthorizationState = ",
         ZOE_OPERATIONAL_DEPLOYMENT_AUTH_STATE,
         " | LiveTradingAuthorizationState = ", ZOE_LIVE_TRADING_AUTH_STATE);

   EventSetTimer(5);
   return(INIT_SUCCEEDED);
  }

//+------------------------------------------------------------------+
void OnDeinit(const int reason)
  {
   EventKillTimer();

   ZoeResult res;
   ZoeResultInit(res, ZOE_STAGE_CORE);
   ZoeResultOk(res, ZOE_R_LIFECYCLE_DEINIT, StringFormat("reason=%d", reason));
   ZoeEmit(ZOE_EV_INSTANCE_STOPPED, res, "ZOE.mq5");

   if(g_journal.IsOpen())
     {
      ZoeResult jres;
      g_journal.Append(ZOE_JR_INSTANCE_STOP, g_instance_id,
                       StringFormat("RunID=%s;Reason=%d", g_run_id, reason), g_fence, jres);
     }

   g_panel.Remove();
   g_overlays.RemoveAll();
   g_indicators.Release();
   g_journal.Close();
   g_audit.Close();
   g_trade_ledger.Close();
   g_timeline.Close();
   g_fence.Release();
  }

//+------------------------------------------------------------------+
//| OnTick - orchestration only (Sec.6)                               |
//+------------------------------------------------------------------+
void OnTick()
  {
   datetime as_of = TimeCurrent();
   g_boundary.Arm(as_of);

   //--- 1) DATA -------------------------------------------------------
   ZoeGuardedLong warmup;
   g_config.GetGuardedLong(ZOE_P_WARMUP_BARS, warmup);
   ZoeResult data_res;
   bool data_ok = g_sync.Evaluate(g_rates, g_boundary, warmup, data_res);
   if(g_sync.StateChanged())
      ZoeEmit(ZOE_EV_DATA_STATE_CHANGED, data_res, "Data/ZoeSynchronization");

   bool new_bar = false;
   if(data_ok)
     {
      datetime last_closed = g_rates.LastClosedBarTime();
      if(last_closed != g_last_bar_time && last_closed > 0)
        {
         g_last_bar_time = last_closed;
         new_bar = true;
        }
     }

   if(data_ok && new_bar)
     {
      ZoeGuardedDouble min_excursion, epsilon;
      g_config.GetGuardedDouble(ZOE_P_MIN_SWING_EXCURSION_ATR, min_excursion);
      g_config.GetGuardedDouble(ZOE_P_NUMERIC_EPSILON, epsilon);
      //--- BLOCKER 3: o derivado tem precedencia sobre o piso do tick.
      if(g_epsilon_derivation.value_price > 0.0)
         ZoeSetDouble(epsilon, g_epsilon_derivation.value_price,
                      "DERIVADO: max(2 x TickSize, 0.01 x ATR fechado)");

      ZoeResult swing_res;
      g_swings.Process(g_rates, g_indicators, g_boundary, min_excursion,
                       "SWG", g_contract.Generation(), g_config.SnapshotID(), swing_res);

      ZoeResult struct_res;
      g_structure.Evaluate(g_swings, g_rates, g_boundary, g_contract.Generation(), struct_res);
      if(g_structure.StateChanged())
         ZoeEmit(ZOE_EV_STRUCTURE_STATE_CHANGED, struct_res, "Market/ZoeStructureEngine");

      ZoeResult flow_res;
      g_flow.Evaluate(g_rates, g_indicators, g_boundary, epsilon, flow_res);

      ZoeGuardedDouble zone_width;
      g_config.GetGuardedDouble(ZOE_P_ZONE_WIDTH_ATR, zone_width);
      ZoeResult zone_res;
      g_liquidity.SyncZones(g_swings, zone_width, g_contract.Generation(), zone_res);
      ZoeResult liq_res;
      g_liquidity.EvaluateInteractions(g_rates, g_indicators, g_boundary,
                                       g_flow.Features(), liq_res);

      ZoeGuardedDouble atr;
      ZoeResult atr_res;
      g_indicators.ATR(1, g_rates, g_boundary, atr, atr_res);
      ZoeResult regime_res;
      //=================================================================
      // BLOCKER 10/11/13 - a evidencia que os classificadores precisam.
      //
      // MedianATR14_240 alimenta o VolRatio E a expressao completa de
      // MinimumValidATR; os fechamentos alimentam o ER20. Sem estes dados
      // o resultado e UNKNOWN por FALTA DE EVIDENCIA - que e diferente de
      // "nao existe classificador".
      //=================================================================
      double median_atr = ZoeMedianATR240();
      double closes_for_er[];
      ArrayResize(closes_for_er, 24);
      ArrayInitialize(closes_for_er, 0.0);
      int closes_have = 0;
      for(int ci = 1; ci <= 23; ci++)
        {
         MqlRates rb;
         if(!g_rates.ClosedBar(ci, rb, g_boundary))
            break;
         closes_for_er[ci] = rb.close;
         closes_have = ci;
        }
      if(closes_have < 22)
         ArrayResize(closes_for_er, 0);

      int bos_ago = ZoeBarsSinceLastBOS();

      g_regime.Evaluate(g_structure.Snapshot(), g_flow.Features(), atr,
                        median_atr, closes_for_er, bos_ago, as_of, regime_res);

      //=================================================================
      // BLOCKER 13 - MinimumValidATR COMPLETO
      //     max(10 x TickSize, 0.10 x MedianATR14_240)
      //
      // No arranque so o termo do tick e conhecido, porque a mediana
      // precisa de 240 barras. Assim que a mediana existe, o valor e
      // recalculado e RE-COMMITTED - nao fica preso na metade da formula.
      //=================================================================
      //=================================================================
      // DEFEITO 5 - O ATR FICAVA ETERNAMENTE NAO MATERIALIZADO
      //
      // `ZoeMedianATR240()` percorre `g_indicators.RawATRClosedBar()`, que
      // le pelo buffer de rates e pela fronteira de visibilidade. Ao
      // arranque esse buffer ainda nao tem 240 barras FECHADAS visiveis,
      // o ciclo interrompia-se cedo, as observacoes nunca chegavam a 240
      // e a derivacao ficava presa em WARMUP - com o ATR operacional
      // permanentemente por materializar.
      //
      // A lane de execucao ja resolve isto: copia 240 barras diretamente
      // com CopyBuffer, independente da profundidade do buffer de rates.
      // Passa a ser ela a autoridade, e a mediana do buffer serve apenas
      // de diagnostico secundario.
      //=================================================================
      double tick_now = SymbolInfoDouble(g_symbol, SYMBOL_TRADE_TICK_SIZE);
      g_minatr_derivation = g_atr_lane[ZOE_ATR_LANE_EXECUTION].derivation;
      g_atr_observations  = g_atr_lane[ZOE_ATR_LANE_EXECUTION].observations_bars;
      if(g_minatr_derivation.state != ZOE_MINATR_DERIVED && median_atr > 0.0)
        {
         //--- Ainda assim, se o buffer de rates ja der uma mediana, ela
         //--- e evidencia legitima e nao se deita fora.
         ZoeDeriveMinimumValidATR(tick_now, median_atr, g_atr_observations,
                                  g_minatr_derivation);
        }
      g_indicators.ApplyDerivedMinimumValidATR(g_minatr_derivation);

      //=================================================================
      // Sec.22 - DATA SUFFICIENCY
      //
      // Antes de 240 observacoes de ATR a formula NAO esta derivada, e
      // meia formula nao autoriza decisoes. Bloqueia-se aqui, com causa
      // nomeada, em vez de deixar o gate de ATR passar por omissao.
      //=================================================================
      //=================================================================
      // Sec.28..31 - MAQUINA DE ESTADOS DO BOOTSTRAP DO ATR
      //
      // Sec.30: quando ha 240 RawATR validos e a derivacao e valida, o
      // estado passa a READY e a ZOE prossegue. Nao fica presa por uma
      // flag stale - o estado e recalculado a cada barra a partir da
      // contagem real de observacoes.
      //=================================================================
      //--- BLOCKER 2: as tres lanes correm ANTES do gate, cada uma com o
      //--- seu proprio ciclo RawATR -> Median240 -> piso derivado.
      ZoeEvaluateAtrLanes();

      //--- REPARO 1: os pisos REAIS de M5 e M15 entram nos indicadores
      //--- internos do Cross-TF. Antes ambos recebiam o piso do M1.
      g_crosstf.ApplyDerivedMinimumATR(g_atr_lane[ZOE_ATR_LANE_STRUCTURE].derivation,
                                       g_atr_lane[ZOE_ATR_LANE_CONTEXT].derivation);

      if(g_minatr_derivation.state == ZOE_MINATR_DERIVED)
         g_atr_bootstrap = ZOE_ATR_BOOTSTRAP_READY;
      else
         if(g_atr_read_failures > 0 && g_atr_observations >= ZOE_MINATR_MEDIAN_WINDOW)
            g_atr_bootstrap = ZOE_ATR_BOOTSTRAP_FAILED;   // Sec.31
         else
            if(g_atr_observations <= 0)
               g_atr_bootstrap = ZOE_ATR_BOOTSTRAP_EMPTY;
            else
               g_atr_bootstrap = ZOE_ATR_BOOTSTRAP_COLLECTING;

      //=================================================================
      // BLOCKER 2 - o filtro estrutural NAO e ignorado por falta de ATR
      //
      // Se a lane de estrutura ou a de contexto nao estiver pronta, o
      // Cross-TF nao tem evidencia. Continuar sem ela seria decidir com
      // metade da informacao e chamar-lhe sinal; o correto e BLOQUEAR
      // com a causa nomeada (fail-safe, GI-06).
      //=================================================================
      for(int lane = 0; lane < ZOE_ATR_LANE_COUNT; lane++)
        {
         if(g_atr_lane[lane].bootstrap == ZOE_ATR_BOOTSTRAP_READY)
            continue;
         ZoeResult lane_res;
         ZoeResultInit(lane_res, ZOE_STAGE_DATA);
         ZoeResultUnassessable(lane_res,
                               (g_atr_lane[lane].bootstrap == ZOE_ATR_BOOTSTRAP_FAILED
                                ? ZOE_R_DATA_ATR_INVALID : ZOE_R_DATA_INSUFFICIENT_HISTORY),
                               StringFormat("ATR da lane %s (%s): %d / %d observacoes (%s); o "
                                            "filtro estrutural fica UNASSESSABLE e as decisoes "
                                            "novas bloqueiam",
                                            ZoeAtrLaneName((ENUM_ZOE_ATR_LANE)lane),
                                            EnumToString(g_atr_lane[lane].timeframe),
                                            g_atr_lane[lane].observations_bars,
                                            ZOE_MINATR_MEDIAN_WINDOW,
                                            ZoeAtrBootstrapToStringPtBr(g_atr_lane[lane].bootstrap)));
         ZoeEmit(ZOE_EV_DATA_STATE_CHANGED, lane_res, "Core/ZoeExecutionUnits");
         g_boundary.Disarm();
         ZoeRenderUI();
         return;
        }

      //=================================================================
      // BLOCKER 3 - NumericEpsilon = max(2 x TickSize, 0.01 x ATR)
      //
      // O termo do ATR so existe depois de haver ATR fechado, portanto
      // isto e estado DERIVADO: recalculado por barra, sem commit, sem
      // geracao e sem ACK - tal como o piso.
      //=================================================================
      double atr_for_epsilon = 0.0;
      ZoeTryGet(atr, atr_for_epsilon);
      ZoeDeriveNumericEpsilon(tick_now, atr_for_epsilon, g_epsilon_derivation);

      if(g_atr_bootstrap != ZOE_ATR_BOOTSTRAP_READY)
        {
         ZoeResult warm;
         ZoeResultInit(warm, ZOE_STAGE_DATA);
         ENUM_ZOE_REASON warm_reason =
            (g_atr_bootstrap == ZOE_ATR_BOOTSTRAP_FAILED ? ZOE_R_DATA_ATR_INVALID
                                                         : ZOE_R_DATA_INSUFFICIENT_HISTORY);
         ZoeResultBlock(warm, warm_reason,
                        StringFormat("Aquecimento do ATR: %d / %d observacoes (%s); novas "
                                     "decisoes bloqueadas ate a derivacao completa",
                                     g_atr_observations, ZOE_MINATR_MEDIAN_WINDOW,
                                     ZoeAtrBootstrapToStringPtBr(g_atr_bootstrap)));
         ZoeEmit(ZOE_EV_DATA_STATE_CHANGED, warm, "Core/ZoeExecutionUnits");
         g_boundary.Disarm();
         ZoeRenderUI();
         return;
        }

      //=================================================================
      // BLOCKER 10 / Sec.29 - EXTREME e bloqueio OBRIGATORIO.
      // LOW / NORMAL / HIGH entram como contexto de qualidade e NAO
      // acrescentam veto proprio.
      //=================================================================
      if(g_regime.Snapshot().volatility == ZOE_VR_EXTREME)
        {
         ZoeResult vol_block;
         ZoeResultInit(vol_block, ZOE_STAGE_REGIME);
         ZoeResultBlock(vol_block, ZOE_R_REGIME_UNKNOWN,
                        "volatilidade EXTREMA: novas entradas bloqueadas");
         ZoeEmit(ZOE_EV_REGIME_STATE_CHANGED, vol_block, "Market/ZoeRegimeEngine");
         g_boundary.Disarm();
         ZoeRenderUI();
         return;
        }
      if(g_regime.StateChanged())
         ZoeEmit(ZOE_EV_REGIME_STATE_CHANGED, regime_res, "Market/ZoeRegimeEngine");
     }

   //--- 2) GI-08: management runs regardless of entry eligibility.
   ZoeManageOpenCycles();
   ZoeRunPostFillRemediation();

   //--- 3) ENTRY PATH -------------------------------------------------
   ZoeGateInputs gates;
   ZoeBuildGateInputs(gates);
   ZoeResult gate_res;
   bool entry_allowed = g_decision.EvaluateGates(gates, as_of, gate_res);

   if(!entry_allowed)
     {
      if(new_bar)
        {
         ZoeDecisionRecord blocked;
         g_decision.ProduceBlockedRecord(g_ids.Next(ZOE_ID_DECISION_RECORD),
                                         g_config.SnapshotID(), g_config.Generation(),
                                         g_contract.Generation(), as_of, blocked);
         ZoeEmit(ZOE_EV_DECISION_BLOCKED, gate_res, "Strategy/ZoeDecisionEngine");
        }
      g_boundary.Disarm();
      ZoeRenderUI();
      return;
     }

   if(!new_bar)
     {
      g_boundary.Disarm();
      ZoeRenderUI();
      return;
     }

   //--- 4) SIGNAL CANDIDATES ------------------------------------------
   ZoeStrategyContext sctx;
   ZoeStrategyContextInit(sctx);
   sctx.symbol                       = g_symbol;
   sctx.signal_timeframe             = g_effective_tf;
   sctx.decision_as_of               = as_of;
   sctx.time_basis                   = ZOE_TB_SERVER;
   sctx.structure                    = g_structure.Snapshot();
   sctx.regime                       = g_regime.Snapshot();
   sctx.flow                         = g_flow.Features();
   sctx.liquidity_interaction        = g_liquidity.LastInteraction();
   sctx.liquidity_geometry_available = g_liquidity.GeometryAvailable();
   sctx.atr                          = sctx.regime.atr;
   //=================================================================
   // BLOCKER 3 - o motor consome o epsilon DERIVADO
   //
   //   NumericEpsilon = max(2 x TickSize, 0.01 x ATR fechado)
   //
   // O valor committed cobre apenas o termo do tick, e existe para o
   // arranque - antes de haver ATR fechado nao ha termo de ATR. A
   // partir da primeira barra valida quem manda e o derivado.
   //=================================================================
   g_config.GetGuardedDouble(ZOE_P_NUMERIC_EPSILON, sctx.numeric_epsilon);
   if(g_epsilon_derivation.value_price > 0.0)
      ZoeSetDouble(sctx.numeric_epsilon, g_epsilon_derivation.value_price,
                   "DERIVADO: max(2 x TickSize, 0.01 x ATR fechado)");
   sctx.config_snapshot_id           = g_config.SnapshotID();
   sctx.config_generation            = g_config.Generation();
   sctx.contract_generation          = g_contract.Generation();
   //--- ZOE_OPERATIONALIZATION_PATCH_1 Sec.23/24/25: os tres contratos estao
   //--- transcritos em Strategy/ZoeLSR|SPC|BAR.mqh. O flag reflete o registry,
   //--- que agora os declara materializados por autoridade explicita.
   sctx.lsr_contract_materialized    = !g_config.IsBlocked(ZOE_P_LSR_CONTRACT);
   sctx.spc_contract_materialized    = !g_config.IsBlocked(ZOE_P_SPC_CONTRACT);
   sctx.bar_contract_materialized    = !g_config.IsBlocked(ZOE_P_BAR_CONTRACT);

   //--- ZOE_OPERATIONALIZATION_PATCH_1 Sec.21/22: o motor Cross-TF existe.
   //--- O estado passa a ser calculado; UNASSESSABLE agora significa "dados
   //--- do TF superior indisponiveis", nao "motor inexistente".
   ZoeGuardedDouble xtf_excursion;
   g_config.GetGuardedDouble(ZOE_P_MIN_SWING_EXCURSION_ATR, xtf_excursion);
   ZoeResult xtf_res;
   g_crosstf.Evaluate(xtf_excursion, g_contract.Generation(), g_config.SnapshotID(), xtf_res);
   //--- O estado depende da direcao candidata; aqui guardamos o estado
   //--- neutro do passe e cada estrategia recalcula para a sua direcao.
   sctx.cross_tf                     = ZOE_XTF_UNASSESSABLE;

   //=================================================================
   // ZOE_OPERATIONALIZATION_PATCH_1: evidencia MATERIAL para os predicados.
   // Sem isto as estrategias nao tinham como observar barras - era por isso
   // que nenhum contrato podia ser transcrito.
   //=================================================================
   ZoeStrategyInputs sin;
   ZoeStrategyInputsInit(sin);
   ZoeBuildStrategyInputs(sin, as_of);

   ZoeSignalCandidate candidates[ZOE_MAX_CANDIDATES];
   for(int i = 0; i < ZOE_MAX_CANDIDATES; i++)
      ZoeSignalCandidateInit(candidates[i]);

   ZoeResult lsr_res, spc_res, bar_res;
   g_lsr.Evaluate(sctx, sin, g_ids.Next(ZOE_ID_SIGNAL_CANDIDATE), candidates[0], lsr_res);
   g_spc.Evaluate(sctx, sin, g_ids.Next(ZOE_ID_SIGNAL_CANDIDATE), candidates[1], spc_res);
   g_bar.Evaluate(sctx, sin, g_ids.Next(ZOE_ID_SIGNAL_CANDIDATE), candidates[2], bar_res);
   ZoeEmit(ZOE_EV_SIGNAL_EVALUATED, lsr_res, "Strategy/ZoeLSR");
   ZoeEmit(ZOE_EV_SIGNAL_EVALUATED, spc_res, "Strategy/ZoeSPC");
   ZoeEmit(ZOE_EV_SIGNAL_EVALUATED, bar_res, "Strategy/ZoeBAR");

   //--- 5) ROUTER -----------------------------------------------------
   ZoeRouteResult route;
   ZoeResult route_res;
   g_router.Route(candidates, 3, route, route_res);
   ZoeEmit(ZOE_EV_ROUTING_COMPLETED, route_res, "Strategy/ZoeRouter");

   //--- 6) DECISION RECORD --------------------------------------------
   ZoeDecisionRecord record;
   ZoeResult decision_res;
   int idx = (route.selected_index >= 0 ? route.selected_index : 0);
   bool decided = g_decision.ProduceRecord(candidates[idx], route,
                                           g_ids.Next(ZOE_ID_DECISION_RECORD),
                                           g_config.SnapshotID(), g_config.Generation(),
                                           g_contract.Generation(), as_of, record, decision_res);
   g_decision.NoteSignalOutcome(decision_res.outcome, candidates[idx].candidate_id);
   ZoeEmit(decided ? ZOE_EV_DECISION_RECORDED : ZOE_EV_DECISION_BLOCKED,
           decision_res, "Strategy/ZoeDecisionEngine");

   if(decided)
      ZoeExecuteDecision(record, candidates[idx], as_of);

   g_boundary.Disarm();
   ZoeWriteTimeline(new_bar);
   ZoeRenderUI();
  }

//+------------------------------------------------------------------+
//| Decision -> Intent -> Risk -> Reservation -> Preflight -> Execute |
//+------------------------------------------------------------------+
void ZoeExecuteDecision(const ZoeDecisionRecord &record,
                        const ZoeSignalCandidate &candidate,
                        const datetime as_of)
  {
   //--- 1) TradeIntent with its OWN semantic snapshot (GI-56).
   ZoeIntentSemanticSnapshot semantics;
   semantics.config_snapshot_id  = g_config.SnapshotID();
   semantics.config_generation   = g_config.Generation();
   semantics.contract_generation = g_contract.Generation();
   long v = 0;
   semantics.stop_mode   = g_config.GetLong(ZOE_P_STOP_MODE, v) ? (ENUM_ZOE_STOP_MODE)v : ZOE_STOPMODE_UNRESOLVED;
   semantics.sizing_mode = g_config.GetLong(ZOE_P_SIZING_MODE, v) ? (ENUM_ZOE_SIZING_MODE)v : ZOE_SIZE_UNRESOLVED;
   semantics.risk_scope  = g_risk.Scope();
   semantics.effective_risk_scope_identity = g_risk.ScopeIdentity();
   g_config.GetGuardedDouble(ZOE_P_RISK_PERCENT, semantics.risk_percent);
   g_config.GetGuardedDouble(ZOE_P_MONEY_RISK, semantics.risk_money);
   g_config.GetGuardedDouble(ZOE_P_FIXED_LOT, semantics.fixed_lot);
   g_config.GetGuardedDouble(ZOE_P_STOP_BUFFER, semantics.stop_buffer);

   ZoeGuardedLong intent_validity;
   g_config.GetGuardedLong(ZOE_P_INTENT_VALIDITY_SECONDS, intent_validity);

   string intent_id = g_ids.Next(ZOE_ID_TRADE_INTENT);
   ZoeGuardedDouble money_risk;
   ZoeUnresolvedDouble(money_risk, ZOE_R_RISK_PARAMETER_UNRESOLVED);

   ZoeResult intent_res;
   if(!g_intents.Create(intent_id, record.decision_record_id, semantics,
                        record.direction, record.strategy,
                        candidate.reference_price, candidate.structural_stop_price,
                        candidate.target_price, money_risk, as_of, intent_validity, intent_res))
     {
      ZoeEmit(ZOE_EV_TRADE_INTENT_CREATED, intent_res, "Execution/ZoeTradeIntent");
      return;
     }
   ZoeEmit(ZOE_EV_TRADE_INTENT_CREATED, intent_res, "Execution/ZoeTradeIntent");

   //--- ZOE-AUD-004: the intent is journaled so its lineage survives a
   //--- restart. Without it, a fill arriving after a restart could not be
   //--- attributed to its own DecisionRecord.
   ZoeTradeIntent created_intent;
   if(g_intents.GetById(intent_id, created_intent))
     {
      ZoeResult ijres;
      g_journal.Append(ZOE_JR_TRADE_INTENT, intent_id,
                       CZoeTradeIntentRegistry::SerializeForJournal(created_intent),
                       g_fence, ijres);
     }

   //--- 2) Sizing (Sec.35..Sec.39)
   ZoeContractSnapshotData contract;
   if(!g_contract.CurrentExecutionConstraints(contract))
      return;

   ZoeSizingRequest sreq;
   sreq.mode      = semantics.sizing_mode;
   sreq.stop_mode = semantics.stop_mode;
   sreq.direction = record.direction;
   double bid = 0.0, ask = 0.0;
   ZoeResult price_res;
   if(!g_env.CurrentPrices(bid, ask, price_res))
     {
      g_decision.NoteRiskOutcome(price_res.outcome);
      return;
     }
   sreq.entry_price           = (record.direction == ZOE_DIR_LONG ? ask : bid);
   sreq.structural_stop_price = candidate.structural_stop_price;
   sreq.fixed_lot             = semantics.fixed_lot;
   sreq.risk_percent          = semantics.risk_percent;
   sreq.money_risk            = semantics.risk_money;
   sreq.stop_buffer           = semantics.stop_buffer;
   g_config.GetGuardedDouble(ZOE_P_MAXIMUM_RISK_MONEY, sreq.maximum_risk_money);
   g_config.GetGuardedDouble(ZOE_P_MAXIMUM_RISK_PERCENT, sreq.maximum_risk_percent);
   ZoeGuardedDouble capital;
   double equity = AccountInfoDouble(ACCOUNT_EQUITY);
   if(equity > 0.0)
      ZoeSetDouble(capital, equity, "ACCOUNT_EQUITY");
   else
      ZoeUnresolvedDouble(capital, ZOE_R_RISK_STATE_UNASSESSABLE);
   sreq.risk_capital = capital;

   //=================================================================
   // Sec.9 - TETO DO HIBRIDO DERIVADO DO ORCAMENTO DE RISCO
   //
   //   AuthorizedRiskMoney = RiskCapitalSnapshot x RiskPercent / 100
   //
   // Nao ha valor fixo em dolares inventado. Se o capital ou a
   // percentagem nao forem conhecidos, o guarded fica UNRESOLVED e o
   // sizing bloqueia - ausencia de teto nao e teto infinito.
   //=================================================================
   ZoeUnresolvedDouble(sreq.authorized_risk_money, ZOE_R_RISK_PARAMETER_UNRESOLVED);
   double capital_value = 0.0, pct_value = 0.0;
   if(ZoeTryGet(capital, capital_value) && ZoeTryGet(semantics.risk_percent, pct_value))
     {
      double authorized = 0.0;
      if(ZoeDeriveAuthorizedRiskMoney(capital_value, pct_value, authorized))
         ZoeSetDouble(sreq.authorized_risk_money, authorized,
                      "DERIVADO: RiskCapitalSnapshot x RiskPercent");
     }

   //=================================================================
   // BLOCKER 14/16 - geometria e stress alimentados a partir da
   // configuracao COMMITTED e do ATR real dos dois timeframes.
   //=================================================================
   sreq.atr_execution = g_regime.Snapshot().atr;
   ZoeUnresolvedDouble(sreq.atr_context, ZOE_R_DATA_ATR_INVALID);
   double atr_ctx = ZoeContextATR();
   if(atr_ctx > 0.0)
      ZoeSetDouble(sreq.atr_context, atr_ctx, "ATR do timeframe de contexto");
   g_config.GetGuardedDouble(ZOE_P_STOP_MIN_ATR, sreq.stop_min_atr);
   g_config.GetGuardedDouble(ZOE_P_STOP_MAX_ATR, sreq.stop_max_atr);

   //--- Sec.39: SEM STOP NO BROKER. O stress stop existe APENAS para
   //--- dimensionar risco; nao e um stop no broker e nao pode ser
   //--- apresentado como protecao.
   bool physical_protection = true;
   g_config.GetBool(ZOE_P_PHYSICAL_PROTECTION_REQUIRED, physical_protection);
   sreq.broker_stop_disabled = !physical_protection;

   ZoeSizingResult sizing;
   ZoeResult sizing_res;
   if(!CZoeSizing::Compute(sreq, contract, g_contract, sizing, sizing_res))
     {
      g_decision.NoteRiskOutcome(sizing_res.outcome);
      ZoeEmit(ZOE_EV_RISK_EVALUATED, sizing_res, "Risk/ZoeSizing");
      ZoeResult inv;
      g_intents.Invalidate(intent_id, sizing_res.reason, inv);
      return;
     }

   //--- 3) RiskReservation (Sec.42) BEFORE any execution.
   ZoeGuardedDouble capacity;
   g_risk.AvailableCapacity(capacity);
   //--- ZOE-AUD-026: a guarded read is never consumed without checking it.
   double projected = 0.0;
   if(!ZoeTryGet(sizing.money_risk_projected, projected))
     {
      ZoeResult unres;
      ZoeResultInit(unres, ZOE_STAGE_RISK);
      ZoeResultBlock(unres, ZOE_R_RISK_STATE_UNASSESSABLE,
                     "projected money risk is not materialized; no reservation may be requested");
      g_decision.NoteRiskOutcome(unres.outcome);
      ZoeEmit(ZOE_EV_RISK_EVALUATED, unres, "Risk/ZoeSizing");
      ZoeResult inv;
      g_intents.Invalidate(intent_id, unres.reason, inv);
      return;
     }

   string reservation_id = g_ids.Next(ZOE_ID_RISK_RESERVATION);
   ZoeResult rsv_res;
   if(!g_reservations.Request(reservation_id, intent_id, g_risk.ScopeIdentity(),
                              projected, capacity, g_journal, g_fence, rsv_res))
     {
      g_decision.NoteRiskOutcome(rsv_res.outcome);
      ZoeEmit(ZOE_EV_RISK_RESERVATION_REJECTED, rsv_res, "Risk/ZoeReservation");
      ZoeResult inv;
      g_intents.Invalidate(intent_id, rsv_res.reason, inv);
      return;
     }
   ZoeEmit(ZOE_EV_RISK_RESERVATION_GRANTED, rsv_res, "Risk/ZoeReservation");
   g_decision.NoteRiskOutcome(ZOE_OUTCOME_OK);

   //--- 4) ZOE-AUD-022: real duplicate detection before the preflight.
   ZoeResult dup_res;
   ENUM_ZOE_DUPLICATE_STATE dup = g_duplicates.Detect(intent_id, record.decision_record_id,
                                                      g_intents, g_cycles, g_adapter,
                                                      g_symbol_ownership, dup_res);

   //--- 5) Preflight (Sec.45) -----------------------------------------
   ZoePreflightInputs pin;
   pin.trade_intent_id             = intent_id;
   pin.reservation_id              = reservation_id;
   pin.direction                   = record.direction;
   pin.requested_volume            = sizing.volume;
   pin.reference_price             = sreq.entry_price;
   pin.stop_price                  = sizing.stop_price;
   pin.contract_generation         = g_contract.Generation();
   pin.config_snapshot_id          = g_config.SnapshotID();
   pin.config_validity             = g_config.Validity();
   pin.data_state                  = g_sync.State();
   pin.audit_assurance             = g_audit.MandatoryAuditAssurance();
   pin.persistence_assurance       = g_journal.Assurance();
   pin.ownership                   = g_symbol_ownership;
   pin.duplicate_state             = dup;
   pin.netting_account             = g_netting_account;
   pin.foreign_exposure_on_symbol  = g_foreign_on_symbol;
   ZoeResult netting_res;
   pin.netting_conflict            = !g_cycles.NettingAdmission(g_symbol, netting_res);
   //--- Sec.17: o preflight recebe RAZOES e o ATR de execucao. Nao existe
   //--- mais nenhum caminho que leia um limite em points a partir da
   //--- configuracao.
   g_config.GetGuardedDouble(ZOE_P_MAX_SPREAD_ATR_RATIO, pin.max_spread_atr_ratio);
   g_config.GetGuardedDouble(ZOE_P_MAX_PRICE_DRIFT_ATR_RATIO, pin.max_price_drift_atr_ratio);
   double atr_for_gates = ZoeExecutionATR();
   if(atr_for_gates > 0.0)
      ZoeSetDouble(pin.current_atr_price, atr_for_gates, "ATR_M1_EXECUCAO");
   else
      ZoeUnresolvedDouble(pin.current_atr_price);
   g_config.GetGuardedLong(ZOE_P_PREFLIGHT_VALIDITY_SECONDS, pin.preflight_validity_seconds);

   string preflight_id = g_ids.Next(ZOE_ID_PREFLIGHT);
   ZoeResult pf_res;
   bool approved = g_preflight.Run(preflight_id, pin, g_intents, g_env, g_contract,
                                   g_risk, g_risk_ledger, g_loss_streak, g_reservations,
                                   as_of, pf_res);
   g_decision.NotePreflightOutcome(pf_res.outcome);
   ZoeEmit(approved ? ZOE_EV_PREFLIGHT_APPROVED : ZOE_EV_PREFLIGHT_REJECTED,
           pf_res, "Execution/ZoePreflight");
   if(!approved)
     {
      ZoeResult close_res;
      g_reservations.ReleaseUnused(reservation_id, projected, true, g_journal, g_fence, close_res);
      g_reservations.Close(reservation_id, pf_res.reason, g_journal, g_fence, close_res);
      ZoeResult inv;
      g_intents.Invalidate(intent_id, pf_res.reason, inv);
      return;
     }

   //--- 6) Execution attempt + commit check + send (Sec.47/Sec.49) -----
   string attempt_id = g_ids.Next(ZOE_ID_EXECUTION_ATTEMPT);
   ZoeResult prep_res;
   if(!g_adapter.PrepareAttempt(attempt_id, preflight_id, intent_id, reservation_id,
                                sizing.volume, sreq.entry_price, g_journal, g_fence, prep_res))
     {
      ZoeEmit(ZOE_EV_EXECUTION_ATTEMPT_PREPARED, prep_res, "Execution/ZoeExecutionAdapter");
      return;
     }

   ZoeCommitCheckInputs cin;
   ZoeCommitCheckInputsInit(cin);
   cin.trade_intent_id              = intent_id;
   cin.preflight_id                 = preflight_id;
   cin.reservation_id               = reservation_id;
   cin.direction                    = record.direction;
   cin.expected_coordination_epoch  = g_fence.Epoch();
   cin.expected_fencing_token       = g_fence.Token();
   cin.expected_contract_generation = g_contract.Generation();
   cin.audit_assurance              = g_audit.MandatoryAuditAssurance();
   cin.persistence_assurance        = g_journal.Assurance();
   cin.ownership                    = g_symbol_ownership;
   cin.max_spread_atr_ratio         = pin.max_spread_atr_ratio;
   cin.max_price_drift_atr_ratio    = pin.max_price_drift_atr_ratio;
   cin.current_atr_price            = pin.current_atr_price;
   g_config.GetGuardedDouble(ZOE_P_DEVIATION_ATR_RATIO, cin.execution_deviation_atr_ratio);
   //--- ZOE-AUD-020: re-validated stop and freshly detected duplicate state.
   cin.stop_price_valid = ZoeTryGet(sizing.stop_price, cin.stop_price);
   ZoeResult dup_res2;
   cin.duplicate_state = g_duplicates.Detect(intent_id, record.decision_record_id,
                                             g_intents, g_cycles, g_adapter,
                                             g_symbol_ownership, dup_res2);

   ZoeResult commit_res;
   bool commit_ok = g_adapter.ExecutionCommitCheck(attempt_id, cin, g_intents, g_preflight,
                                                   g_reservations, g_env, g_contract, g_fence,
                                                   as_of, commit_res);
   ZoeEmit(ZOE_EV_EXECUTION_COMMIT_CHECK_COMPLETED, commit_res, "Execution/ZoeExecutionAdapter");
   if(!commit_ok)
     {
      ZoeResult inv_res;
      g_preflight.Invalidate(preflight_id, ZOE_R_PF_AUTHORITY_STALE, inv_res);
      g_adapter.MarkTerminal(attempt_id, false, g_journal, g_fence, inv_res);
      g_reservations.ReleaseUnused(reservation_id, projected, true, g_journal, g_fence, inv_res);
      g_reservations.Close(reservation_id, commit_res.reason, g_journal, g_fence, inv_res);
      return;
     }

   //--- Sec.15: o desvio ja foi DERIVADO dentro do commit check, com o
   //--- estado de mercado desse instante. Aqui apenas se le o resultado.
   //--- Nao existe leitura de configuracao: `ExecutionDeviationPoints` ja
   //--- nao e uma entidade governada.
   long deviation = 0;
   if(!g_adapter.DerivedDeviationPoints(attempt_id, deviation))
     {
      ZoeResult dev_res;
      ZoeResultInit(dev_res, ZOE_STAGE_EXECUTION);
      ZoeResultBlock(dev_res, ZOE_R_GOVERNANCE_VALUE_UNRESOLVED,
                     "o desvio de execucao nao foi derivado no commit check; o envio e "
                     "UNASSESSABLE e nenhum desvio e presumido (GI-06)");
      ZoeEmit(ZOE_EV_EXECUTION_SUBMISSION_STATE_CHANGED, dev_res,
              "Execution/ZoeExecutionAdapter");
      ZoeResult inv_dev;
      g_reservations.Close(reservation_id, dev_res.reason, g_journal, g_fence, inv_dev);
      return;
     }
   double stop_price = 0.0;
   if(!ZoeTryGet(sizing.stop_price, stop_price))
      stop_price = 0.0;              // OrderSend receives no stop; the preflight already
                                     // refused when a stop was required and missing

   ZoeResult send_res;
   g_adapter.Submit(attempt_id, g_symbol, record.direction, stop_price, deviation,
                    g_effective_magic, g_journal, g_fence, g_preflight, g_audit, send_res);
  }

//+------------------------------------------------------------------+
//| BLOCKER 2 - mediana de RawATR de UM timeframe qualquer            |
//|                                                                   |
//| Le o ATR diretamente do timeframe pedido, sem passar pelo piso de  |
//| nenhuma lane. E a mesma disciplina do RawATR de execucao: handle,  |
//| CopyBuffer, EMPTY_VALUE, finitude, positividade - e mais nada.     |
//| Nunca usa a barra 0.                                              |
//+------------------------------------------------------------------+
double ZoeMedianRawATRForTimeframe(const ENUM_TIMEFRAMES tf, int &observations, int &failures)
  {
   observations = 0;
   failures     = 0;

   long period = 14;
   g_config.GetLong(ZOE_P_ATR_PERIOD, period);
   int handle = iATR(g_symbol, tf, (int)period);
   if(handle == INVALID_HANDLE)
     {
      failures = 1;
      return(0.0);
     }

   double buf[];
   ArraySetAsSeries(buf, true);
   //--- shift 1 = primeira barra FECHADA. Zero lookahead.
   int copied = CopyBuffer(handle, 0, 1, ZOE_MINATR_MEDIAN_WINDOW, buf);
   IndicatorRelease(handle);
   if(copied <= 0)
     {
      failures = 1;
      return(0.0);
     }

   double samples[];
   ArrayResize(samples, copied);
   int n = 0;
   for(int i = 0; i < copied; i++)
     {
      double v = buf[i];
      if(v == EMPTY_VALUE || !MathIsValidNumber(v) || v <= 0.0)
        {
         failures++;
         continue;
        }
      samples[n] = v;
      n++;
     }
   observations = n;
   if(n <= 0)
      return(0.0);

   ArrayResize(samples, n);
   ArraySort(samples);
   if((n % 2) == 1)
      return(samples[n / 2]);
   return(0.5 * (samples[n / 2 - 1] + samples[n / 2]));
  }

//+------------------------------------------------------------------+
//| BLOCKER 2 - avalia as TRES lanes, cada uma no seu proprio ciclo   |
//|                                                                   |
//| Nenhuma delas consulta o piso de nenhuma outra, nem o seu proprio: |
//| a derivacao recebe TickSize, mediana e contagem, e mais nada. E    |
//| por isso que o ciclo nao pode voltar a fechar-se.                  |
//+------------------------------------------------------------------+
void ZoeEvaluateAtrLanes(void)
  {
   double tick = SymbolInfoDouble(g_symbol, SYMBOL_TRADE_TICK_SIZE);

   g_atr_lane[ZOE_ATR_LANE_EXECUTION].timeframe = g_effective_tf;
   g_atr_lane[ZOE_ATR_LANE_STRUCTURE].timeframe = g_profile.tf_structure;
   g_atr_lane[ZOE_ATR_LANE_CONTEXT].timeframe   = g_profile.tf_context;

   for(int i = 0; i < ZOE_ATR_LANE_COUNT; i++)
     {
      int obs = 0, fails = 0;
      double median = ZoeMedianRawATRForTimeframe(g_atr_lane[i].timeframe, obs, fails);
      ZoeAtrLaneEvaluate(g_atr_lane[i], tick, median, obs, fails);
     }
  }

//+------------------------------------------------------------------+
//| Sec.12/15 - ATR do timeframe de EXECUCAO (M1).                    |
//|                                                                   |
//| E a mesma evidencia que o resto do runtime usa: sai do snapshot do |
//| motor de regime, que por sua vez saiu de CZoeIndicators. Devolve   |
//| 0.0 quando nao ha ATR - e 0.0 significa "sem ATR", nunca "ATR      |
//| zero"; todos os chamadores verificam antes de dividir.             |
//+------------------------------------------------------------------+
double ZoeExecutionATR(void)
  {
   double atr = 0.0;
   ZoeRegimeSnapshot snap = g_regime.Snapshot();
   if(ZoeTryGet(snap.atr, atr) && atr > 0.0)
      return(atr);
   return(0.0);
  }

//+------------------------------------------------------------------+
//| Sec.15 - Desvio de execucao derivado no momento do send            |
//|                                                                    |
//|   DeviationPrice = max(2 x TickSize,                               |
//|                        min(Ratio x ATR_M1, 2 x SpreadPrice))       |
//|   DeviationPoints = ceil(DeviationPrice / Point)                   |
//|                                                                    |
//| A unica implementacao esta em ZoeExecutionUnits.mqh; aqui apenas se |
//| recolhe o estado de mercado corrente e se passa a razao committed.  |
//+------------------------------------------------------------------+
bool ZoeDeriveSendDeviationPoints(long &deviation_points)
  {
   deviation_points = 0;
   double ratio = 0.0;
   if(!g_config.GetDouble(ZOE_P_DEVIATION_ATR_RATIO, ratio))
      return(false);

   double atr = ZoeExecutionATR();
   if(atr <= 0.0)
      return(false);

   MqlTick tick;
   if(!SymbolInfoTick(g_symbol, tick) || tick.ask < tick.bid)
      return(false);

   double tick_size = SymbolInfoDouble(g_symbol, SYMBOL_TRADE_TICK_SIZE);
   double point     = SymbolInfoDouble(g_symbol, SYMBOL_POINT);

   ZoeDeviationDerivation d;
   if(!ZoeDeriveExecutionDeviation(atr, tick.ask - tick.bid, tick_size, point, ratio, d))
      return(false);

   deviation_points = d.deviation_points;
   return(true);
  }

//+------------------------------------------------------------------+
//| BLOCKER 16 - ATR do timeframe de CONTEXTO (M15), para o stress    |
//| stop. Devolve 0.0 quando nao ha evidencia; o chamador verifica.    |
//+------------------------------------------------------------------+
double ZoeContextATR(void)
  {
   long period = 14;
   g_config.GetLong(ZOE_P_ATR_PERIOD, period);
   int handle = iATR(g_symbol, g_profile.tf_context, (int)period);
   if(handle == INVALID_HANDLE)
      return(0.0);
   double buf[];
   ArraySetAsSeries(buf, true);
   int copied = CopyBuffer(handle, 0, 1, 1, buf);
   IndicatorRelease(handle);
   if(copied < 1 || buf[0] <= 0.0)
      return(0.0);
   return(buf[0]);
  }

//+------------------------------------------------------------------+
//| BLOCKER 10/13 - mediana do ATR14 sobre 240 barras FECHADAS.       |
//|                                                                   |
//| Alimenta duas coisas distintas: o VolRatio do regime e a expressao |
//| COMPLETA de MinimumValidATR. Devolve 0.0 quando nao ha evidencia   |
//| suficiente - e 0.0 aqui significa "sem mediana", nunca "mediana    |
//| zero"; todos os chamadores verificam antes de usar.                |
//+------------------------------------------------------------------+
double ZoeMedianATR240(void)
  {
   //=================================================================
   // Sec.25/26 - A MEDIANA E CONSTRUIDA COM RAW ATR
   //
   // Antes esta funcao chamava g_indicators.ATR(), que exige o piso
   // MinimumValidATR - que por sua vez precisava desta mediana. O ciclo
   // fechava-se aqui, e a ZOE ficava presa em warmup para sempre.
   //
   // O RawATR nao conhece piso nenhum. Le a barra fechada, verifica
   // CopyBuffer, EMPTY_VALUE, finitude, positividade e a fronteira de
   // visibilidade - e mais nada.
   //=================================================================
   double samples[];
   ArrayResize(samples, ZOE_MINATR_MEDIAN_WINDOW);
   int n = 0;
   int read_failures = 0;
   for(int shift = 1; shift <= ZOE_MINATR_MEDIAN_WINDOW; shift++)
     {
      double raw = 0.0;
      ZoeResult r;
      if(!g_indicators.RawATRClosedBar(shift, g_rates, g_boundary, raw, r))
        {
         //--- Sec.31: distinguir "acabou o historico" de "a serie e
         //--- invalida". A primeira e normal; a segunda e uma falha.
         if(r.reason == ZOE_R_DATA_ATR_INVALID ||
            r.reason == ZOE_R_DATA_COPY_BUFFER_FAILED)
            read_failures++;
         break;
        }
      samples[n] = raw;
      n++;
     }
   g_atr_read_failures = read_failures;
   //--- Sec.22/29: quantas observacoes suportam esta mediana. E este o
   //--- numero que o painel mostra como "137 / 240 observacoes".
   g_atr_observations = n;
   if(n < 30)
      return(0.0);      // evidencia insuficiente para uma mediana estavel
   ArrayResize(samples, n);
   ArraySort(samples);
   if((n % 2) == 1)
      return(samples[n / 2]);
   return(0.5 * (samples[n / 2 - 1] + samples[n / 2]));
  }

//+------------------------------------------------------------------+
//| BLOCKER 11 - ha quantas barras fechadas ocorreu o ultimo BOS?     |
//| -1 quando nao ha BOS conhecido na janela observavel.               |
//+------------------------------------------------------------------+
int ZoeBarsSinceLastBOS(void)
  {
   ZoeStructureSnapshot snap = g_structure.Snapshot();
   if(snap.last_event != ZOE_SEV_BOS || snap.last_event_time == 0)
      return(-1);
   for(int shift = 1; shift <= 30; shift++)
     {
      MqlRates rb;
      if(!g_rates.ClosedBar(shift, rb, g_boundary))
         break;
      if(rb.time <= snap.last_event_time)
         return(shift);
     }
   return(-1);
  }

//+------------------------------------------------------------------+
//| BLOCKER 08 - TradeCycles ABERTOS no RiskDay corrente.             |
//|                                                                   |
//| A unidade e o TradeCycle, contado uma unica vez quando o primeiro  |
//| fill o abre - nao deals, nao ordens, nao tentativas. Um ciclo com  |
//| tres fills parciais conta UMA operacao.                            |
//+------------------------------------------------------------------+
long ZoeTradeCyclesOpenedToday(void)
  {
   datetime now = TimeCurrent();
   MqlDateTime dt;
   TimeToStruct(now, dt);
   dt.hour = 0; dt.min = 0; dt.sec = 0;
   datetime day_start = StructToTime(dt);

   long n = 0;
   for(int i = 0; i < g_cycles.Count(); i++)
     {
      ZoeTradeCycle c;
      if(!g_cycles.Get(i, c) || !c.in_use)
         continue;
      if(c.opened_at >= day_start)
         n++;
     }
   return(n);
  }

//+------------------------------------------------------------------+
//| Sec.41-53 - GESTAO DE LUCRO                                       |
//+------------------------------------------------------------------+
int ZoeProfitStateIndex(const string trade_cycle_id, const bool create)
  {
   for(int i = 0; i < g_profit_count; i++)
      if(g_profit[i].in_use && g_profit[i].trade_cycle_id == trade_cycle_id)
         return(i);
   if(!create)
      return(-1);
   //--- reaproveita um slot livre antes de crescer
   for(int i = 0; i < g_profit_count; i++)
      if(!g_profit[i].in_use)
        {
         ZoeProfitStateInit(g_profit[i]);
         g_profit[i].trade_cycle_id = trade_cycle_id;
         g_profit[i].in_use = true;
         return(i);
        }
   if(g_profit_count >= ZOE_MAX_PROFIT_STATES)
      return(-1);
   int idx = g_profit_count;
   g_profit_count++;
   ZoeProfitStateInit(g_profit[idx]);
   g_profit[idx].trade_cycle_id = trade_cycle_id;
   g_profit[idx].in_use = true;
   return(idx);
  }

//+------------------------------------------------------------------+
//| Recalcula meta, pico, trailing, extensao e break-even de um ciclo. |
//|                                                                   |
//| Ordem deliberada:                                                 |
//|   1. PnL economico (Sec.44)                                        |
//|   2. pico protegivel                                               |
//|   3. candidato de lock em dinheiro / estrutural / hibrido          |
//|   4. break-even opcional                                           |
//|   5. extensao de lucro                                             |
//|   6. conversao para preco e instalacao da protecao no broker       |
//|                                                                   |
//| O lock so sobe. Toda a funcao esta escrita para tornar isso        |
//| estrutural: nenhum caminho escreve locked_profit_money diretamente,|
//| todos passam por ZoeApplyLockCandidate().                          |
//+------------------------------------------------------------------+
void ZoeManageProfit(const ZoeTradeCycle &cycle)
  {
   ZoeTradeCycle c_target_copy = cycle;
   if(cycle.position_count <= 0)
      return;
   int pi = ZoeProfitStateIndex(cycle.trade_cycle_id, true);
   if(pi < 0)
      return;

   //=================================================================
   // Sec.14 / BLOCKER 06+19+21+22 - SNAPSHOT DO TRADECYCLE
   //
   // Tudo o que a gestao de lucro precisa e lido UMA VEZ, da configuracao
   // EFETIVAMENTE COMMITTED, e congelado no ciclo. Duas consequencias
   // deliberadas:
   //
   //   1. se o utilizador configurar Ativacao=1.00R, Lock=0.30R,
   //      Passo=0.25R, Giveback=0.40R, e EXATAMENTE isso que o ciclo usa
   //      - nao os valores do profile;
   //   2. alterar a configuracao a meio de um ciclo NAO reinterpreta o
   //      ciclo ja aberto (TRADE_CYCLE_FROZEN).
   //=================================================================
   if(!g_profit[pi].config_frozen)
     {
      double risk_money = 0.0;
      if(!ZoeTryGet(cycle.projected_risk_money, risk_money) || risk_money <= 0.0)
        {
         //--- GI-06: sem risco autorizado nao se inventa meta nem trailing.
         g_profit[pi].diagnostic = "risco inicial nao materializado; gestao de lucro inativa";
         return;
        }

      long   target_mode = 0, trailing_mode = 0;
      double target_r = 0.0, target_money = 0.0;
      double act_r = 0.0, lock_r = 0.0, step_r = 0.0, give_r = 0.0;
      double be_act_r = 0.0, be_lock_r = 0.0;
      bool   ext_enabled = false, be_enabled = false;

      //--- Toda a leitura vem do store COMMITTED. Um valor que nao esteja
      //--- materializado desliga a funcionalidade correspondente em vez de
      //--- ser substituido por um numero (GI-06).
      bool have_mode = g_config.GetLong(ZOE_P_PROFIT_TARGET_MODE, target_mode);
      g_config.GetDouble(ZOE_P_PROFIT_TARGET_R, target_r);
      g_config.GetDouble(ZOE_P_PROFIT_TARGET_MONEY, target_money);
      bool have_trail = g_config.GetLong(ZOE_P_TRAILING_MODE, trailing_mode);
      g_config.GetDouble(ZOE_P_TRAILING_ACTIVATION_R, act_r);
      g_config.GetDouble(ZOE_P_TRAILING_INITIAL_LOCK_R, lock_r);
      g_config.GetDouble(ZOE_P_TRAILING_STEP_R, step_r);
      g_config.GetDouble(ZOE_P_TRAILING_GIVEBACK_R, give_r);
      g_config.GetBool(ZOE_P_PROFIT_EXTENSION_ENABLED, ext_enabled);
      g_config.GetBool(ZOE_P_BREAKEVEN_ENABLED, be_enabled);
      g_config.GetDouble(ZOE_P_BREAKEVEN_ACTIVATION_R, be_act_r);
      g_config.GetDouble(ZOE_P_BREAKEVEN_LOCK_R, be_lock_r);

      g_profit[pi].initial_risk_money = risk_money;
      g_profit[pi].target_mode = (have_mode ? (ENUM_ZOE_META_LUCRO)target_mode
                                            : ZOE_META_DESATIVADA);

      if(g_profit[pi].target_mode == ZOE_META_AUTOMATICA_R && target_r > 0.0)
         g_profit[pi].profit_target_money = target_r * risk_money;
      else
         if(g_profit[pi].target_mode == ZOE_META_DINHEIRO_FIXO && target_money > 0.0)
            g_profit[pi].profit_target_money = target_money;
         else
            g_profit[pi].profit_target_money = 0.0;

      g_profit[pi].trailing_mode = (have_trail ? (ENUM_ZOE_TRAILING)trailing_mode
                                               : ZOE_TRAILING_DESATIVADO);
      g_profit[pi].activation_money   = act_r  * risk_money;
      g_profit[pi].initial_lock_money = lock_r * risk_money;
      g_profit[pi].step_money         = step_r * risk_money;
      g_profit[pi].giveback_money     = give_r * risk_money;

      g_profit[pi].extension_enabled_snapshot = ext_enabled;
      g_profit[pi].breakeven_enabled_snapshot = be_enabled;
      g_profit[pi].breakeven_activation_money = be_act_r  * risk_money;
      g_profit[pi].breakeven_lock_money       = be_lock_r * risk_money;

      g_profit[pi].config_generation_at_open = g_config.Generation();
      g_profit[pi].config_frozen             = true;
     }

   //--- 2) PnL economico e pico protegivel (Sec.44 / Sec.47)
   double pnl = 0.0;
   bool   have_pnl = false;
   double total_volume = 0.0;
   for(int m = 0; m < cycle.position_count && m < ZOE_MAX_POSITIONS_PER_CYCLE; m++)
     {
      double member_pnl = 0.0;
      if(ZoeEconomicPnLOfPosition(cycle.position_tickets[m], member_pnl))
        {
         pnl += member_pnl;
         have_pnl = true;
         if(PositionSelectByTicket(cycle.position_tickets[m]))
            total_volume += PositionGetDouble(POSITION_VOLUME);
        }
     }
   if(!have_pnl)
     {
      //--- Posicao ilegivel: NAO se assume lucro zero (GI-06).
      g_profit[pi].diagnostic = "PnL economico nao legivel neste passe";
      return;
     }
   g_profit[pi].current_pnl_money = pnl;
   if(pnl > g_profit[pi].peak_profit_money)
      g_profit[pi].peak_profit_money = pnl;

   //--- 3) candidatos de lock
   double entry_price = cycle.entry_price;
   double atr = 0.0;
   ZoeTryGet(g_regime.Snapshot().atr, atr);

   double money_lock = ZoeMoneyTrailDesiredLock(g_profit[pi].peak_profit_money,
                                                g_profit[pi].activation_money,
                                                g_profit[pi].initial_lock_money,
                                                g_profit[pi].step_money,
                                                g_profit[pi].giveback_money);

   double structural_lock = 0.0, structural_price = 0.0;
   bool   have_structural = false;
   ZoeStructureSnapshot snap = g_structure.Snapshot();
   if(snap.protected_available && atr > 0.0 && total_volume > 0.0 &&
      g_profit[pi].peak_profit_money >= g_profit[pi].initial_risk_money)
     {
      double level = (cycle.direction == ZOE_DIR_LONG ? snap.protected_low_price
                                                      : snap.protected_high_price);
      have_structural = ZoeStructuralTrailCandidate(g_symbol, cycle.direction, total_volume,
                                                    entry_price, level, atr,
                                                    structural_lock, structural_price);
     }

   ENUM_ZOE_TRAILING mode = g_profit[pi].trailing_mode;
   bool raised = false;
   if(mode == ZOE_TRAILING_DINHEIRO && money_lock > 0.0)
      raised = ZoeApplyLockCandidate(g_profit[pi], money_lock, "trailing em dinheiro");
   else
      if(mode == ZOE_TRAILING_ESTRUTURAL && have_structural)
         raised = ZoeApplyLockCandidate(g_profit[pi], structural_lock, "trailing estrutural");
      else
         if(mode == ZOE_TRAILING_HIBRIDO)
           {
            //--- Sec.50: comparar EM DINHEIRO, nao em preco, e escolher a
            //--- protecao monetariamente mais forte.
            double best = money_lock;
            string src  = "trailing em dinheiro";
            if(have_structural && structural_lock > best)
              {
               best = structural_lock;
               src  = "trailing estrutural";
              }
            if(best > 0.0)
               raised = ZoeApplyLockCandidate(g_profit[pi], best, src + " (hibrido)");
           }

   if(g_profit[pi].locked_profit_money > 0.0)
      g_profit[pi].trailing_active = true;

   //--- 4) BLOCKER 22: break-even controlado pelo SNAPSHOT do ciclo.
   //--- Se estiver desligado o motor e simplesmente ignorado (bypass).
   if(g_profit[pi].breakeven_enabled_snapshot && !g_profit[pi].breakeven_applied &&
      g_profit[pi].breakeven_activation_money > 0.0 &&
      g_profit[pi].peak_profit_money >= g_profit[pi].breakeven_activation_money)
     {
      if(ZoeApplyLockCandidate(g_profit[pi], g_profit[pi].breakeven_lock_money, "break-even"))
         g_profit[pi].breakeven_applied = true;
     }

   //--- 5) extensao de lucro (Sec.52/53)
   if(g_profit[pi].extension_enabled_snapshot && g_profit[pi].profit_target_money > 0.0 &&
      g_profit[pi].extension_state != ZOE_EXT_ACTIVE &&
      g_profit[pi].extension_state != ZOE_EXT_REVOKED_BY_SAFETY &&
      g_profit[pi].current_pnl_money >= 0.90 * g_profit[pi].profit_target_money)
     {
      bool structure_ok = (snap.protected_available);
      bool xtf_ok = (g_crosstf.StateFor(cycle.direction) != ZOE_XTF_HARD_CONFLICT);
      bool flow_ok = true;
      ZoeCandleFlowFeatures ff = g_flow.Features();
      if(ff.available)
        {
         double clv = 0.0;
         if(ZoeTryGet(ff.clv, clv))
            flow_ok = (cycle.direction == ZOE_DIR_LONG ? clv > -0.50 : clv < 0.50);
        }
      g_profit[pi].extension_state = ZOE_EXT_ELIGIBLE;
      if(structure_ok && xtf_ok && flow_ok)
        {
         //--- Sec.18: uma vez ACTIVE nao volta silenciosamente a INACTIVE.
         g_profit[pi].extension_active = true;
         g_profit[pi].extension_state  = ZOE_EXT_ACTIVE;
         //--- Sec.53: ao ativar extensao protege-se >= 0.70 x meta, se a
         //--- geometria executavel permitir.
         double floor_lock = 0.70 * g_profit[pi].profit_target_money;
         ZoeApplyLockCandidate(g_profit[pi], floor_lock, "ativacao da extensao");
        }
     }

   //=================================================================
   // BLOCKER 07 / Sec.15/16 - A META TEM DE FECHAR A POSICAO.
   //
   // Ate aqui o ProfitTargetMoney era calculado e nunca fechava nada -
   // uma meta que so decora um painel. Agora ela gera um ExitIntent
   // REAL, que percorre o caminho normal:
   //
   //   ExitArbiter -> ExitPreflight -> CommitCheck -> Execution
   //                                              -> Reconciliation
   //
   // A gestao de lucro NAO chama OrderSend. O ExitArbiter continua a ser
   // a autoridade unica de saida (Sec.16).
   //=================================================================
   if(g_profit[pi].target_mode != ZOE_META_DESATIVADA &&
      g_profit[pi].profit_target_money > 0.0 &&
      g_profit[pi].extension_state != ZOE_EXT_ACTIVE &&
      g_profit[pi].current_pnl_money >= g_profit[pi].profit_target_money)
     {
      ZoeResult tp_res;
      bool sent = ZoeSubmitExitForCycle(c_target_copy, ZOE_EXITKIND_FULL,
                                        c_target_copy.volume_open, ZOE_EXIT_TAKE_PROFIT,
                                        tp_res);
      ZoeEmit(ZOE_EV_EXIT_INTENT_CREATED, tp_res, "Management/ZoeProfitManagement");
      g_profit[pi].diagnostic = StringFormat("meta de lucro atingida (%.2f >= %.2f): "
                                             "saida %s",
                                             g_profit[pi].current_pnl_money,
                                             g_profit[pi].profit_target_money,
                                             (sent ? "submetida" : "recusada a montante"));
      return;   // nao mexer na protecao no mesmo passe em que se fecha
     }

   //--- 6) conversao para preco e instalacao no broker (Sec.48)
   if(g_profit[pi].locked_profit_money > 0.0 && total_volume > 0.0)
     {
      double price = 0.0;
      if(ZoeMoneyToProtectionPrice(g_symbol, cycle.direction, total_volume, entry_price,
                                   g_profit[pi].locked_profit_money, price))
        {
         g_profit[pi].effective_protection_price = price;
         g_profit[pi].protection_price_available = true;
         if(raised)
           {
            ZoeResult prot_res;
            ZoeInstallBrokerProtection(cycle, price, prot_res);
            ZoeEmit(ZOE_EV_PROFIT_PROTECTION_UPDATED, prot_res,
                    "Management/ZoeProfitManagement");
           }
        }
      else
        {
         //--- Sec.48: sem conversao confiavel nao se envia um stop adivinhado.
         g_profit[pi].protection_price_available = false;
         g_profit[pi].diagnostic = "conversao dinheiro->preco indisponivel; "
                                   "protecao nao modificada";
        }
     }
  }

//+------------------------------------------------------------------+
//| ZOE_OPERATIONALIZATION_PATCH_1 - evidencia material do passe      |
//|                                                                   |
//| Copia as barras FECHADAS, o ATR, o epsilon, a zona interagida e a  |
//| estrutura protegida para a estrutura que os predicados consomem.   |
//| A barra em formacao nunca entra (GI-01).                          |
//+------------------------------------------------------------------+
void ZoeBuildStrategyInputs(ZoeStrategyInputs &in, const datetime as_of)
  {
   ZoeStrategyInputsInit(in);

   //--- barras fechadas, indice 1 = ultima fechada
   int n = 0;
   for(int shift = 1; shift < ZOE_STRATEGY_BAR_WINDOW; shift++)
     {
      MqlRates r;
      if(!g_rates.ClosedBar(shift, r, g_boundary))
         break;
      in.bars[shift].time  = r.time;
      in.bars[shift].open  = r.open;
      in.bars[shift].high  = r.high;
      in.bars[shift].low   = r.low;
      in.bars[shift].close = r.close;
      in.bars[shift].valid = true;
      n = shift;
     }
   in.bar_count = n + 1;

   //--- ATR e epsilon: valores guardados, nunca substituidos por zero
   ZoeGuardedDouble atr = g_regime.Snapshot().atr;
   double atr_value = 0.0;
   in.atr_ok = ZoeTryGet(atr, atr_value);
   in.atr    = (in.atr_ok ? atr_value : 0.0);

   ZoeGuardedDouble eps;
   g_config.GetGuardedDouble(ZOE_P_NUMERIC_EPSILON, eps);
   if(g_epsilon_derivation.value_price > 0.0)
      ZoeSetDouble(eps, g_epsilon_derivation.value_price,
                   "DERIVADO: max(2 x TickSize, 0.01 x ATR fechado)");
   double eps_value = 0.0;
   if(ZoeTryGet(eps, eps_value))
      in.numeric_epsilon = eps_value;
   else
      if(in.atr_ok)
        {
         //--- Sec.10: expressao resolvida, nao um palpite.
         in.numeric_epsilon = ZoeResolvedNumericEpsilon(
                                 SymbolInfoDouble(g_symbol, SYMBOL_TRADE_TICK_SIZE), in.atr);
        }

   in.tick_size = SymbolInfoDouble(g_symbol, SYMBOL_TRADE_TICK_SIZE);

   //--- zona de liquidez com que o preco interagiu
   ZoeLiquidityZone zone;
   if(g_liquidity.LastInteractedZone(zone) && zone.geometry_valid)
     {
      in.zone_available = true;
      in.zone_upper     = zone.upper;
      in.zone_lower     = zone.lower;
      in.zone_side      = zone.side;
      in.zone_id        = zone.zone_id;
     }

   //--- estrutura protegida vigente
   ZoeStructureSnapshot snap = g_structure.Snapshot();
   in.protected_available       = snap.protected_available;
   in.protected_high            = snap.protected_high_price;
   in.protected_low             = snap.protected_low_price;
   in.protected_high_id         = snap.protected_high_id;
   in.protected_low_id          = snap.protected_low_id;
   in.structure_state           = snap.state;
   in.last_structure_event      = snap.last_event;
   in.last_structure_event_time = snap.last_event_time;
   in.structural_regime         = g_regime.Snapshot().structural;

   //--- vies do TF estrutural e os dois vereditos Cross-TF (Sec.22)
   ZoeHigherTfView sv = g_crosstf.StructureView();
   in.structure_tf_available = sv.data_ok;
   if(sv.bias == ZOE_TFBIAS_BULLISH)
      in.structure_tf_direction = ZOE_DIR_LONG;
   else
      if(sv.bias == ZOE_TFBIAS_BEARISH)
         in.structure_tf_direction = ZOE_DIR_SHORT;

   in.cross_tf_long  = g_crosstf.StateFor(ZOE_DIR_LONG);
   in.cross_tf_short = g_crosstf.StateFor(ZOE_DIR_SHORT);
  }

//+------------------------------------------------------------------+
//| ZOE_OPERATIONALIZATION_PATCH_1 Sec.6 - carrega o perfil aprovado  |
//|                                                                   |
//|   USER_OVERRIDE_VALIDADO > OPERATIONAL_PROFILE > FAIL_CLOSED      |
//|                                                                   |
//| O perfil e assinado pelo baseline operacional, logo NAO exige um   |
//| acknowledgment manual do usuario (Sec.60). O que exige ACK e uma   |
//| alteracao do usuario sobre uma entidade critica - e isso continua  |
//| a exigir, sem auto-ack.                                           |
//+------------------------------------------------------------------+
bool ZoeApplyOperationalProfile(ZoeResult &res)
  {
   ZoeResultInit(res, ZOE_STAGE_VALIDATION);

   ZoeLoadProfileXauusdM1(g_profile);
   g_asset_class = ZoeRecognizeAssetClass(g_symbol, g_asset_diagnostic);

   //--- Sec.9: conflito entre nome e metadata bloqueia; nao se adivinha.
   if(g_asset_class == ZOE_ASSETREC_UNASSESSABLE)
     {
      ZoeResultUnassessable(res, ZOE_R_CFG_PROFILE_UNRESOLVED,
                            "classe de ativo NAO AVALIAVEL: " + g_asset_diagnostic);
      return(false);
     }

   //=================================================================
   // Sec.9 - InpPerfil TEM CONSUMIDOR
   //
   // Existe UM profile assinado nesta build. O seletor decide se ele se
   // aplica, e a resposta pode ser NAO:
   //
   //   AUTO                -> resolve por simbolo + timeframe do grafico
   //   XAUUSD_M1_PADRAO_V1 -> exige que o simbolo seja mesmo ouro
   //
   // Um XAUUSD/M1 aplicado silenciosamente a EURUSD/H1 seria pior do
   // que nao ter profile nenhum: seriam limites de outro mercado com
   // aparencia de autoridade. Sem profile compativel o estado e
   // PROFILE_NOT_AVAILABLE -> CONFIGURATION_REQUIRED.
   //=================================================================
   bool symbol_matches = (g_asset_class == ZOE_ASSETREC_PRECIOUS_METAL);
   ENUM_TIMEFRAMES chart_tf = (ENUM_TIMEFRAMES)Period();
   bool tf_matches = (InpSignalTimeframe == PERIOD_CURRENT)
                     ? (chart_tf == g_profile.tf_execution)
                     : (InpSignalTimeframe == g_profile.tf_execution);

   if(!symbol_matches)
     {
      g_profile_loaded = false;
      ZoeResultBlock(res, ZOE_R_CFG_PROFILE_UNRESOLVED,
                     StringFormat("PROFILE_NOT_AVAILABLE: %s nao e o ativo do unico profile "
                                  "assinado desta build (%s). CONFIGURATION_REQUIRED - a ZOE "
                                  "nao aplica um profile de outro mercado por semelhanca",
                                  g_symbol, g_profile.profile_id));
      return(false);
     }
   if(InpPerfil == ZOE_PERFIL_AUTO && !tf_matches)
     {
      g_profile_loaded = false;
      ZoeResultBlock(res, ZOE_R_CFG_PROFILE_UNRESOLVED,
                     "PROFILE_NOT_AVAILABLE: o profile assinado e M1 e o timeframe "
                     "resolvido nao e M1. CONFIGURATION_REQUIRED");
      return(false);
     }

   ZoeResult r;
   //--- dados / geometria
   g_config.StageLong(ZOE_P_ATR_PERIOD, g_profile.atr_period, g_profile.profile_id, r);
   g_config.StageLong(ZOE_P_WARMUP_BARS, g_profile.warmup_execution, g_profile.profile_id, r);
   g_config.StageLong(ZOE_P_SWING_LOOKBACK, g_profile.swing_lookback, g_profile.profile_id, r);
   g_config.StageDouble(ZOE_P_MIN_SWING_EXCURSION_ATR, g_profile.min_swing_excursion_atr,
                        g_profile.profile_id, r);
   g_config.StageDouble(ZOE_P_ZONE_WIDTH_ATR, g_profile.zone_width_atr, g_profile.profile_id, r);
   g_config.StageDouble(ZOE_P_CLUSTER_TOLERANCE_ATR, g_profile.cluster_tolerance_atr,
                        g_profile.profile_id, r);
   g_config.StageDouble(ZOE_P_EPSILON_TICK_MULTIPLIER, g_profile.epsilon_tick_multiplier,
                        g_profile.profile_id, r);
   g_config.StageDouble(ZOE_P_EPSILON_ATR_MULTIPLIER, g_profile.epsilon_atr_multiplier,
                        g_profile.profile_id, r);
   g_config.StageLong(ZOE_P_ACCEPTANCE_MODE, g_profile.acceptance_mode, g_profile.profile_id, r);

   //--- risco
   g_config.StageLong(ZOE_P_RISK_SCOPE, g_profile.risk_scope, g_profile.profile_id, r);
   g_config.StageLong(ZOE_P_SIZING_MODE, g_profile.sizing_mode, g_profile.profile_id, r);
   g_config.StageDouble(ZOE_P_RISK_PERCENT, g_profile.risk_percent, g_profile.profile_id, r);
   g_config.StageDouble(ZOE_P_MAXIMUM_RISK_PERCENT, g_profile.maximum_risk_percent,
                        g_profile.profile_id, r);
   g_config.StageDouble(ZOE_P_MAX_DAILY_LOSS_PERCENT, g_profile.max_daily_loss_percent,
                        g_profile.profile_id, r);
   g_config.StageDouble(ZOE_P_MAX_DRAWDOWN_PERCENT, g_profile.max_drawdown_percent,
                        g_profile.profile_id, r);
   g_config.StageLong(ZOE_P_MAX_OPEN_POSITIONS, g_profile.max_open_positions,
                      g_profile.profile_id, r);
   g_config.StageLong(ZOE_P_MAX_CONSECUTIVE_LOSSES, g_profile.max_consecutive_losses,
                      g_profile.profile_id, r);
   g_config.StageLong(ZOE_P_FAIL_MODE, g_profile.fail_mode, g_profile.profile_id, r);

   //--- execucao
   g_config.StageLong(ZOE_P_INTENT_VALIDITY_SECONDS, g_profile.intent_validity_seconds,
                      g_profile.profile_id, r);
   g_config.StageLong(ZOE_P_PREFLIGHT_VALIDITY_SECONDS, g_profile.preflight_validity_seconds,
                      g_profile.profile_id, r);

   //--- filtros e protecao
   g_config.StageBool(ZOE_P_NEWS_REQUIRED, g_profile.news_required, g_profile.profile_id, r);
   g_config.StageBool(ZOE_P_MULTI_INSTANCE_REQUIRED, g_profile.multi_instance_required,
                      g_profile.profile_id, r);
   g_config.StageBool(ZOE_P_PHYSICAL_PROTECTION_REQUIRED, g_profile.physical_protection_required,
                      g_profile.profile_id, r);

   //--- BLOCKER 03/04/05: UNIDADES EXPLICITAS.
   //--- O profile fala em RAZAO DE ATR. Antes esse numero era gravado em
   //--- MaxSpreadPoints e comparado com um spread em points - dimensional-
   //--- mente errado por tres ordens de grandeza. Agora cada razao tem o
   //--- seu proprio ParameterID terminado em _ATR_RATIO, e a conversao
   //--- para points acontece uma unica vez, no adapter de execucao.
   g_config.StageDouble(ZOE_P_MAX_SPREAD_ATR_RATIO, g_profile.max_spread_atr_ratio,
                        g_profile.profile_id, r);
   g_config.StageDouble(ZOE_P_MAX_PRICE_DRIFT_ATR_RATIO, g_profile.price_drift_atr,
                        g_profile.profile_id, r);
   g_config.StageDouble(ZOE_P_DEVIATION_ATR_RATIO, g_profile.deviation_atr,
                        g_profile.profile_id, r);

   //--- Sec.23: gate distinto de MaxOpenPositions.
   g_config.StageLong(ZOE_P_MAX_TRADES_PER_DAY, g_profile.max_trades_per_day,
                      g_profile.profile_id, r);

   //--- Sec.25: janela de noticias configurada, nunca hardcoded.
   g_config.StageLong(ZOE_P_NEWS_MINUTES_BEFORE, g_profile.news_minutes_before,
                      g_profile.profile_id, r);
   g_config.StageLong(ZOE_P_NEWS_MINUTES_AFTER, g_profile.news_minutes_after,
                      g_profile.profile_id, r);

   //--- Sec.12: gestao de lucro governada no registry.
   g_config.StageLong(ZOE_P_PROFIT_TARGET_MODE, g_profile.profit_target_mode,
                      g_profile.profile_id, r);
   g_config.StageDouble(ZOE_P_PROFIT_TARGET_R, g_profile.profit_target_r,
                        g_profile.profile_id, r);
   g_config.StageDouble(ZOE_P_PROFIT_TARGET_MONEY, g_profile.profit_target_money,
                        g_profile.profile_id, r);
   g_config.StageLong(ZOE_P_TRAILING_MODE, g_profile.trailing_mode, g_profile.profile_id, r);
   g_config.StageDouble(ZOE_P_TRAILING_ACTIVATION_R, g_profile.trail_activation_r,
                        g_profile.profile_id, r);
   g_config.StageDouble(ZOE_P_TRAILING_INITIAL_LOCK_R, g_profile.trail_initial_lock_r,
                        g_profile.profile_id, r);
   g_config.StageDouble(ZOE_P_TRAILING_STEP_R, g_profile.trail_step_r,
                        g_profile.profile_id, r);
   g_config.StageDouble(ZOE_P_TRAILING_GIVEBACK_R, g_profile.trail_giveback_r,
                        g_profile.profile_id, r);
   g_config.StageBool(ZOE_P_PROFIT_EXTENSION_ENABLED, g_profile.profit_extension_enabled,
                      g_profile.profile_id, r);
   g_config.StageBool(ZOE_P_BREAKEVEN_ENABLED, g_profile.breakeven_enabled,
                      g_profile.profile_id, r);
   g_config.StageDouble(ZOE_P_BREAKEVEN_ACTIVATION_R, g_profile.breakeven_activation_r,
                        g_profile.profile_id, r);
   g_config.StageDouble(ZOE_P_BREAKEVEN_LOCK_R, g_profile.breakeven_lock_r,
                        g_profile.profile_id, r);

   //--- Sec.36: geometria do stop que o engine realmente usa.
   g_config.StageDouble(ZOE_P_STOP_MIN_ATR, g_profile.stop_min_atr, g_profile.profile_id, r);
   g_config.StageDouble(ZOE_P_STOP_MAX_ATR, g_profile.stop_max_atr, g_profile.profile_id, r);
   g_config.StageBool(ZOE_P_CONSOLE_ENABLED, true, g_profile.profile_id, r);

   //=================================================================
   // Sec.3 - O PROFILE ASSINADO TEM DE MATERIALIZAR TUDO O QUE E
   //         REQUIRED_ALWAYS, ANTES DE Validate()
   //
   // Faltavam aqui, entre outros, StopMode e StopBuffer: eram staged
   // apenas dentro do ramo PERSONALIZADA de ZoeStageInputs(), que em
   // modo PERFIL nem sequer corre. O profile validava sem eles e a
   // configuracao ficava CONFIGURATION_REQUIRED para sempre.
   //=================================================================

   //--- Sec.5/6: TRADUCAO EXPLICITA do modo de stop.
   //
   // `p.stop_mode = 1` significa HIBRIDO no dominio da interface. No
   // dominio interno, 1 e ZOE_STOPMODE_MONEY. Um cast numerico aqui
   // trocava silenciosamente stop hibrido por stop em dinheiro - e o
   // sintoma so aparecia mais tarde, na validacao, a pedir um money cap
   // que ninguem tinha configurado.
   ENUM_ZOE_STOP_MODE core_stop = ZOE_STOPMODE_UNRESOLVED;
   bool profile_physical_protection = true;
   ZoeResult stop_map_res;
   if(!ZoeMapUiStopModeToCore((int)g_profile.stop_mode, core_stop,
                              profile_physical_protection, stop_map_res))
     {
      res = stop_map_res;
      return(false);
     }
   g_config.StageLong(ZOE_P_STOP_MODE, (long)core_stop, g_profile.profile_id, r);
   g_config.StageDouble(ZOE_P_STOP_BUFFER, g_profile.stop_buffer_atr, g_profile.profile_id, r);
   if(!profile_physical_protection)
      g_config.StageBool(ZOE_P_PHYSICAL_PROTECTION_REQUIRED, false, g_profile.profile_id, r);

   //--- Sec.3: identidade, timeframe e as tolerancias de engenharia.
   g_config.StageString(ZOE_P_INSTANCE_LABEL, InpInstanceLabel, g_profile.profile_id, r);
   g_config.StageLong(ZOE_P_EFFECTIVE_SIGNAL_TF,
                      (long)(InpSignalTimeframe != PERIOD_CURRENT ? InpSignalTimeframe
                                                                 : g_profile.tf_execution),
                      g_profile.profile_id, r);
   double tick_profile = SymbolInfoDouble(g_symbol, SYMBOL_TRADE_TICK_SIZE);
   if(tick_profile > 0.0)
      g_config.StageDouble(ZOE_P_NUMERIC_EPSILON, 2.0 * tick_profile, g_profile.profile_id, r);
   g_config.StageDouble(ZOE_P_RISK_TOLERANCE_MONEY, 0.01, g_profile.profile_id, r);
   g_config.StageDouble(ZOE_P_PROTECTION_TOLERANCE_MONEY, 0.01, g_profile.profile_id, r);
   g_config.StageDouble(ZOE_P_RESERVATION_TOLERANCE_MONEY, 0.01, g_profile.profile_id, r);
   g_config.StageBool(ZOE_P_PANEL_ENABLED, InpPanelEnabled, g_profile.profile_id, r);
   g_config.StageBool(ZOE_P_OVERLAYS_ENABLED, InpOverlaysEnabled, g_profile.profile_id, r);

   //--- Sec.8 / BLOCKER 02: Magic deterministico, calculado DEPOIS de o
   //--- PersistentInstanceID existir. O mesmo tuple produz sempre o mesmo
   //--- valor, e instancias diferentes nao colidem previsivelmente.
   long magic = ZoeDeterministicMagic(g_instance_id, g_symbol, g_profile.tf_execution);
   g_config.StageLong(ZOE_P_MAGIC_CORRELATION, magic, g_profile.profile_id, r);

   //=================================================================
   // BLOCKER 01 - CARGA ASSINADA DO PROFILE
   //
   //   Load -> Validate -> InternalProfileAuthorityCheck -> Commit
   //
   // A verificacao de autoridade confirma que TODO o staging veio do
   // proprio profile. Se um unico campo tiver origem no utilizador, a
   // assinatura nao se aplica e o ACK manual volta a ser exigido.
   //=================================================================
   //=================================================================
   // Sec.4 - PORTAO DE COMPLETUDE, ANTES DE ASSINAR E COMMITTAR
   //
   // A lista de obrigatorios sai do proprio ParameterRegistry. Se
   // faltar algum, o profile NAO e assinado nem committed, e o
   // diagnostico diz quais faltam - em vez de inventar valores.
   //=================================================================
   string completeness_diag = "";
   int    missing_required  = 0;
   g_signed_profile_complete = g_config.SignedProfileCompleteness(completeness_diag,
                                                                  missing_required);
   g_signed_profile_diag = completeness_diag;
   if(!g_signed_profile_complete)
     {
      ZoeResultBlock(res, ZOE_R_CFG_REQUIRED_VALUE_MISSING, completeness_diag);
      return(false);
     }

   g_config.Validate(false);

   string signed_diag = "";
   bool signed_ok = g_config.AcknowledgeSignedProfile(g_profile.profile_id,
                                                      ZOE_OPERATIONALIZATION_PATCH_ID,
                                                      signed_diag);
   if(!signed_ok)
     {
      ZoeResultBlock(res, ZOE_R_CFG_ACK_REQUIRED,
                     "carga do profile nao pode ser assinada: " + signed_diag);
      return(false);
     }

   //--- Revalida COM a assinatura presente, depois compromete.
   g_config.Validate(false);
   ZoeResult commit_res;
   bool committed = g_config.Commit(g_journal, g_fence, g_audit, commit_res);

   g_profile_loaded = committed;
   if(!committed)
     {
      res = commit_res;
      return(false);
     }
   ZoeResultOk(res, ZOE_REASON_NONE,
               StringFormat("perfil %s carregado, validado e COMMITTED (%s); Magic=%I64d; "
                            "geracao=%I64d; %s",
                            g_profile.profile_id, g_profile.display_name, magic,
                            g_config.Generation(), signed_diag));
   return(true);
  }

//+------------------------------------------------------------------+
//| ZOE-REAUD-007 - exit allocation across 1..N position membership   |
//|                                                                   |
//| A TradeCycle owns PositionMembership[], which on a hedging account |
//| may hold more than one platform position. Acting on member [0] and |
//| declaring the cycle exited silently leaves the remaining members   |
//| open: the cycle would be reported closed while exposure survives.  |
//|                                                                   |
//| The allocation is therefore explicit and deterministic:            |
//|   1 member                -> SINGLE_MEMBER                        |
//|   N members, full exit    -> ALL_MEMBERS (each member is exited)   |
//|   N members, partial exit -> NOT_AUTHORIZED -> BLOCK               |
//|                                                                   |
//| The last case blocks rather than guesses: distributing a partial   |
//| volume across several positions requires an allocation policy, and |
//| no such policy exists in                                           |
//| ZOE_PRE_IMPLEMENTATION_ARCHITECTURE_BASELINE_1. Inventing one here |
//| would be a strategy decision, so the golden rule applies.          |
//+------------------------------------------------------------------+
bool ZoeSubmitExitForCycle(const ZoeTradeCycle &cycle, const ENUM_ZOE_EXIT_KIND kind,
                           const double volume, const ENUM_ZOE_EXIT_REASON reason,
                           ZoeResult &res)
  {
   ZoeResultInit(res, ZOE_STAGE_EXIT_ARBITER);
   res.source_entity_id = cycle.trade_cycle_id;

   if(cycle.position_count <= 0)
     {
      ZoeResultBlock(res, ZOE_R_EXEC_RECONCILIATION_REQUIRED,
                     "the cycle has no platform position membership to exit");
      return(false);
     }

   //--- Volume currently open per member, read from the platform (the
   //--- authoritative source), never from a stored figure.
   double member_volume[ZOE_MAX_POSITIONS_PER_CYCLE];
   double total_open   = 0.0;
   int    live_members = 0;
   for(int i = 0; i < cycle.position_count && i < ZOE_MAX_POSITIONS_PER_CYCLE; i++)
     {
      member_volume[i] = 0.0;
      if(PositionSelectByTicket(cycle.position_tickets[i]))
        {
         member_volume[i] = PositionGetDouble(POSITION_VOLUME);
         total_open      += member_volume[i];
         live_members++;
        }
     }
   if(live_members <= 0)
     {
      ZoeResultBlock(res, ZOE_R_EXEC_RECONCILIATION_REQUIRED,
                     "no member of the cycle is open on the platform; reconcile before exiting");
      return(false);
     }

   bool full_exit = (volume >= total_open - 1e-9);

   ENUM_ZOE_EXIT_ALLOCATION allocation = ZOE_EXITALLOC_NOT_AUTHORIZED;
   if(live_members == 1)
      allocation = ZOE_EXITALLOC_SINGLE_MEMBER;
   else
      if(full_exit)
         allocation = ZOE_EXITALLOC_ALL_MEMBERS;

   if(allocation == ZOE_EXITALLOC_NOT_AUTHORIZED)
     {
      ZoeResultBlock(res, ZOE_R_EXEC_RECONCILIATION_REQUIRED,
                     StringFormat("partial exit of %.8f across %d position members has no "
                                  "authorized allocation policy in the frozen baseline; BLOCK "
                                  "instead of assuming a distribution (ZOE-REAUD-007)",
                                  volume, live_members));
      return(false);
     }

   //--- Every member travels the FULL exit lifecycle independently:
   //--- preflight, fresh ownership, commit check, single-use consumption.
   bool      all_ok = true;
   ZoeResult last_failure;
   ZoeResultInit(last_failure, ZOE_STAGE_EXIT_ARBITER);
   int attempted = 0, succeeded = 0;
   for(int i = 0; i < cycle.position_count && i < ZOE_MAX_POSITIONS_PER_CYCLE; i++)
     {
      if(member_volume[i] <= 0.0)
         continue;
      double this_volume = member_volume[i];
      if(allocation == ZOE_EXITALLOC_SINGLE_MEMBER)
         this_volume = MathMin(volume, member_volume[i]);
      ZoeResult member_res;
      attempted++;
      if(ZoeSubmitExitForPosition(cycle, cycle.position_tickets[i], kind, this_volume,
                                  reason, member_res))
         succeeded++;
      else
        {
         all_ok       = false;
         last_failure = member_res;
        }
     }

   if(all_ok)
     {
      string alloc_name = "SINGLE_MEMBER";
      if(allocation == ZOE_EXITALLOC_ALL_MEMBERS)
         alloc_name = "ALL_MEMBERS";
      ZoeResultOk(res, ZOE_R_EXIT_ARBITRATED,
                  StringFormat("exit allocated to %d of %d position members (allocation=%s)",
                               succeeded, attempted, alloc_name));
      return(true);
     }

   res = last_failure;
   res.diagnostic = StringFormat("exit incomplete: %d of %d members submitted; the cycle is NOT "
                                 "closed. %s", succeeded, attempted, last_failure.diagnostic);
   return(false);
  }

//+------------------------------------------------------------------+
//| ZOE-AUD-005 - real exit submission for ONE position member        |
//+------------------------------------------------------------------+
bool ZoeSubmitExitForPosition(const ZoeTradeCycle &cycle, const ulong position_ticket,
                              const ENUM_ZOE_EXIT_KIND kind, const double volume,
                              const ENUM_ZOE_EXIT_REASON reason, ZoeResult &res)
  {
   ZoeResultInit(res, ZOE_STAGE_EXIT_ARBITER);
   res.source_entity_id = cycle.trade_cycle_id;

   //--- Sec.70 / GI-58: ownership and authority are preconditions.
   ZoeManagementAction action;
   ZoeManagementActionInit(action);
   action.action_id      = g_ids.Next(ZOE_ID_EXIT_INTENT);
   action.trade_cycle_id = cycle.trade_cycle_id;
   action.effect         = ZOE_RE_PROVEN_RISK_REDUCING;   // a close reduces exposure
   action.is_exit        = true;
   action.exit_reason    = reason;
   action.volume         = volume;
   action.rationale      = EnumToString(kind);

   bool risk_known = (g_risk_ledger.DerivedState() == ZOE_DS_VALID);
   ZoeResult auth;
   if(!g_exit_arbiter.Authorize(action, cycle, risk_known, true, auth))
     {
      res = auth;
      return(false);
     }

   //--- Sec.70: no blind second close while a previous result is uncertain.
   for(int i = 0; i < g_adapter.Count(); i++)
     {
      ZoeExecutionAttempt a;
      if(!g_adapter.Get(i, a) || !a.in_use || !a.is_exit)
         continue;
      if(a.trade_cycle_id != cycle.trade_cycle_id)
         continue;
      if(a.state == ZOE_EXS_RESULT_UNCERTAIN || a.state == ZOE_EXS_RECONCILING)
        {
         ZoeResult second;
         g_exit_arbiter.MaySendSecondClose(false, second);
         res = second;
         return(false);
        }
     }

   double bid = 0.0, ask = 0.0;
   ZoeResult price_res;
   if(!g_env.CurrentPrices(bid, ask, price_res))
     {
      res = price_res;
      return(false);
     }
   double reference = (cycle.direction == ZOE_DIR_LONG ? bid : ask);

   //=================================================================
   // ZOE-REAUD-006 / P1-10 (1.1.2) - NORMALIZED EXIT LIFECYCLE ORDER
   //
   //   ExitIntent -> ExitArbiter -> ExitPreflight -> ExitExecutionCommitCheck
   //              -> ExecutionAttempt -> durable submission state -> OrderSend
   //
   // Build 1.1.1 prepared the ExecutionAttempt BEFORE the exit preflight,
   // which inverted the contract: an attempt existed - and had to be marked
   // terminal on every later refusal - before anything had authorized it.
   // The approval and the commit check now run first, so the attempt is
   // created only for an exit that is already authorized, and the resulting
   // safety execution mode is known when the attempt is prepared. That last
   // point is what makes the F5-D degraded path reachable at all: Prepare
   // itself needs to know it may proceed without persistence.
   //=================================================================
   bool required_safety_exit = (kind == ZOE_EXITKIND_SAFETY ||
                                kind == ZOE_EXITKIND_RISK ||
                                kind == ZOE_EXITKIND_POSTFILL_REMEDIATION);

   string exit_pf_id = g_ids.Next(ZOE_ID_PREFLIGHT);
   ZoeResult epf;
   if(!g_exit_preflight.Run(exit_pf_id, cycle, position_ticket, kind, volume,
                            required_safety_exit, g_ownership, g_recovery,
                            g_journal.IsOpen(), TimeCurrent(), 5, epf))
     {
      res = epf;
      ZoeEmit(ZOE_EV_EXIT_INTENT_CREATED, res, "Execution/ZoeExitPreflight");
      return(false);
     }

   ZoeContractSnapshotData contract_now;
   if(!g_contract.CurrentExecutionConstraints(contract_now))
     {
      ZoeResultBlock(res, ZOE_R_PF_ORDER_CHECK_FAILED,
                     "contract constraints unavailable at exit commit time");
      ZoeEmit(ZOE_EV_EXIT_INTENT_CREATED, res, "Execution/ZoeExitPreflight");
      return(false);
     }

   //--- P1-11 / P1-12: the commit check recomputes ownership from scratch and
   //--- re-reads permissions and market/session state at THIS instant.
   ENUM_ZOE_SAFETY_EXECUTION_MODE safety_mode = ZOE_SAFEEXEC_DENIED;
   ZoeResult commit_res;
   if(!g_exit_preflight.CommitCheck(exit_pf_id, g_ownership, g_recovery, g_env, contract_now,
                                    g_journal.IsOpen(), TimeCurrent(), safety_mode, commit_res))
     {
      res = commit_res;
      ZoeEmit(ZOE_EV_OWNERSHIP_ASSESSED, res, "Execution/ZoeExitPreflight");
      return(false);
     }

   //--- Only now does an ExecutionAttempt come into existence.
   string attempt_id = g_ids.Next(ZOE_ID_EXECUTION_ATTEMPT);
   ZoeResult prep;
   if(!g_adapter.PrepareExitAttempt(attempt_id, cycle.trade_cycle_id,
                                    position_ticket, kind, volume, reference,
                                    safety_mode, g_journal, g_fence, prep))
     {
      res = prep;
      ZoeEmit(ZOE_EV_EXIT_INTENT_CREATED, prep, "Execution/ZoeExecutionAdapter");
      return(false);
     }
   ZoeEmit(ZOE_EV_EXIT_INTENT_CREATED, prep, "Execution/ZoeExecutionAdapter");

   ENUM_ORDER_TYPE_FILLING filling = ORDER_FILLING_FOK;
   ZoeResult fill_res;
   if(!CZoeExecutionAdapter::ResolveFillingMode(g_symbol, true, filling, fill_res))
     {
      ZoeResult term;
      g_adapter.MarkTerminal(attempt_id, false, g_journal, g_fence, term);
      res = fill_res;
      return(false);
     }

   //--- Sec.15: tambem a saida deriva o seu desvio no momento do send, a
   //--- partir do ATR, do spread corrente e do tick size. Se a derivacao
   //--- nao for possivel, o envio e BLOQUEADO - nunca se presume zero.
   long deviation = 0;
   if(!ZoeDeriveSendDeviationPoints(deviation))
     {
      ZoeResult term;
      g_adapter.MarkTerminal(attempt_id, false, g_journal, g_fence, term);
      ZoeResultBlock(res, ZOE_R_GOVERNANCE_VALUE_UNRESOLVED,
                     "o desvio de execucao da saida nao e derivavel (ATR, spread ou tick size "
                     "indisponiveis); o envio e UNASSESSABLE e nenhum desvio e presumido");
      return(false);
     }

   //--- The approval is spent BEFORE the send: a send that turns out
   //--- UNCERTAIN must never find a reusable approval waiting for it.
   ZoeResult consume_res;
   g_exit_preflight.Consume(exit_pf_id, consume_res);

   return(g_adapter.SubmitExit(attempt_id, g_symbol, cycle.direction, deviation,
                               g_effective_magic, filling, safety_mode,
                               g_journal, g_fence, g_audit, res));
  }

//+------------------------------------------------------------------+
//| ZOE-REAUD-007 - protection across 1..N position membership        |
//|                                                                   |
//| Protecting member [0] and calling the cycle protected leaves every |
//| other member naked. The cycle reaches ACTIVE_BROKER_PROTECTION     |
//| only when EVERY live member confirmed; anything less is reported   |
//| as the partial state it is.                                       |
//+------------------------------------------------------------------+
bool ZoeInstallBrokerProtection(const ZoeTradeCycle &cycle, const double stop_price,
                                ZoeResult &res)
  {
   ZoeResultInit(res, ZOE_STAGE_MANAGEMENT);
   res.source_entity_id = cycle.trade_cycle_id;

   if(cycle.position_count <= 0)
     {
      ZoeResultBlock(res, ZOE_R_EXEC_RECONCILIATION_REQUIRED, "no position to protect");
      return(false);
     }

   bool      all_ok = true;
   ZoeResult last_failure;
   ZoeResultInit(last_failure, ZOE_STAGE_MANAGEMENT);
   int attempted = 0, succeeded = 0;
   for(int i = 0; i < cycle.position_count && i < ZOE_MAX_POSITIONS_PER_CYCLE; i++)
     {
      if(!PositionSelectByTicket(cycle.position_tickets[i]))
         continue;
      attempted++;
      ZoeResult member_res;
      if(ZoeInstallBrokerProtectionOnPosition(cycle, cycle.position_tickets[i], stop_price,
                                              member_res))
         succeeded++;
      else
        {
         all_ok       = false;
         last_failure = member_res;
        }
     }
   if(attempted <= 0)
     {
      ZoeResultBlock(res, ZOE_R_EXEC_RECONCILIATION_REQUIRED,
                     "no member of the cycle is open on the platform; nothing to protect");
      return(false);
     }
   if(all_ok)
     {
      ZoeResultOk(res, ZOE_R_PROFIT_PROTECTION_UPDATED,
                  StringFormat("broker protection confirmed on %d of %d position members",
                               succeeded, attempted));
      return(true);
     }
   res = last_failure;
   res.diagnostic = StringFormat("protection incomplete: %d of %d members protected; the cycle is "
                                 "NOT fully protected. %s",
                                 succeeded, attempted, last_failure.diagnostic);
   return(false);
  }

//+------------------------------------------------------------------+
//| ZOE-AUD-006 - install broker-side protection on ONE member        |
//+------------------------------------------------------------------+
bool ZoeInstallBrokerProtectionOnPosition(const ZoeTradeCycle &cycle,
                                          const ulong position_ticket,
                                          const double stop_price, ZoeResult &res)
  {
   ZoeResultInit(res, ZOE_STAGE_MANAGEMENT);
   res.source_entity_id = cycle.trade_cycle_id;

   //--- ZOE-REAUD-010 / GI-58: cycle.ownership is a HISTORICAL SNAPSHOT and
   //--- carries no execution authority. A modification is a destructive
   //--- action on someone's position, so ownership is recomputed HERE.
   ZoeResult own_res;
   ENUM_ZOE_OWNERSHIP_STATE own_now =
      g_ownership.AssessCurrentForAction(position_ticket, g_recovery, g_journal.IsOpen(), own_res);
   if(own_now != ZOE_OWN_PROVEN_OWNED)
     {
      res = own_res;
      if(res.outcome == ZOE_OUTCOME_OK)
         ZoeResultBlock(res, ZOE_R_OWNERSHIP_UNASSESSABLE,
                        "protection may not be modified without CURRENT proven ownership "
                        "(GI-13/GI-58)");
      return(false);
     }

   //--- Sec.81 / GI-55: a NEW modification is governed by the CURRENT
   //--- contract constraints, not by the cycle's frozen snapshot.
   ZoeContractSnapshotData contract;
   if(!g_contract.CurrentExecutionConstraints(contract))
     {
      ZoeResultBlock(res, ZOE_R_CONTRACT_UNASSESSABLE, "no valid current contract");
      return(false);
     }
   double bid = 0.0, ask = 0.0;
   ZoeResult price_res;
   if(!g_env.CurrentPrices(bid, ask, price_res))
     {
      res = price_res;
      return(false);
     }
   double market = (cycle.direction == ZOE_DIR_LONG ? bid : ask);
   ZoeResult stops_res;
   if(!g_contract.StopDistanceAdmissible(market, stop_price, stops_res))
     {
      res = stops_res;
      return(false);
     }

   string attempt_id = g_ids.Next(ZOE_ID_EXECUTION_ATTEMPT);
   ZoeResult prep;
   if(!g_adapter.PrepareExitAttempt(attempt_id, cycle.trade_cycle_id,
                                    position_ticket, ZOE_EXITKIND_PROTECTION_MODIFY,
                                    0.0, market, ZOE_SAFEEXEC_NORMAL,
                                    g_journal, g_fence, prep))
     {
      res = prep;
      return(false);
     }

   ZoeGuardedDouble submitting;
   ZoeUnresolvedDouble(submitting, ZOE_R_RISK_STOP_DISTANCE_INVALID);
   ZoeResult st;
   g_cycles.SetProtectionExecutionState(cycle.trade_cycle_id, ZOE_PROT_SUBMISSION_IN_PROGRESS,
                                        submitting, g_journal, g_fence, st);

   //=================================================================
   // ZOE-REAUD2-004 - AUTHORITY RE-DERIVATION (GI-06)
   //
   // GI-06: UNAVAILABLE / UNASSESSABLE / UNRESOLVED MUST_NOT_BECOME ZERO.
   //
   // Build 1.1.1 read an unmaterialized target as 0.0 and passed it to
   // TRADE_ACTION_SLTP. In MT5 that request carries BOTH fields, and tp=0
   // does not mean "leave the take profit alone" - it means "there is no
   // take profit". So an unknown target silently DELETED a live take
   // profit that the broker was holding. An absent value became a
   // destructive instruction: exactly what GI-06 forbids.
   //
   // Re-derivation. The modification is about the STOP. The target field
   // is not an opinion ZOE is expressing; it is a field the API forces it
   // to fill. When ZOE has no materialized target, the truthful content of
   // that field is "whatever is there now" - so the CURRENT broker-side
   // take profit is read back and re-sent unchanged. If it cannot be read,
   // there is no way to fill the field without asserting something ZOE
   // does not know, and the modification is BLOCKED rather than guessed.
   //=================================================================
   double target = 0.0;
   if(!ZoeTryGet(cycle.target_price, target))
     {
      if(!PositionSelectByTicket(position_ticket))
        {
         ZoeResultBlock(res, ZOE_R_EXEC_RECONCILIATION_REQUIRED,
                        "no materialized target and the live position could not be read; the "
                        "protection modification is BLOCKED rather than sent with tp=0, which "
                        "would delete a take profit ZOE cannot see (ZOE-REAUD2-004)");
         return(false);
        }
      //--- Preserve exactly what the broker currently holds. A genuine
      //--- absence there reads back as 0.0, which is then the truth rather
      //--- than a substitution.
      target = PositionGetDouble(POSITION_TP);
     }

   bool ok = g_adapter.SubmitProtectionModify(attempt_id, g_symbol,
                                              NormalizeDouble(stop_price, contract.digits),
                                              target, g_journal, g_fence, g_audit, res);

   ZoeGuardedDouble confirmed;
   if(ok)
     {
      ZoeSetDouble(confirmed, NormalizeDouble(stop_price, contract.digits),
                   "confirmed by the broker");
      g_cycles.SetProtectionExecutionState(cycle.trade_cycle_id,
                                           ZOE_PROT_ACTIVE_BROKER_PROTECTION,
                                           confirmed, g_journal, g_fence, st);
     }
   else
     {
      ZoeUnresolvedDouble(confirmed, ZOE_R_RISK_STOP_DISTANCE_INVALID);
      ENUM_ZOE_PROTECTION_EXECUTION_STATE fail_state =
         (res.outcome == ZOE_OUTCOME_UNCERTAIN) ? ZOE_PROT_RESULT_UNCERTAIN : ZOE_PROT_FAILED;
      g_cycles.SetProtectionExecutionState(cycle.trade_cycle_id, fail_state,
                                           confirmed, g_journal, g_fence, st);
     }
   return(ok);
  }

//+------------------------------------------------------------------+
//| ZOE-AUD-007 - post-fill breach remediation                        |
//+------------------------------------------------------------------+
void ZoeRunPostFillRemediation(void)
  {
   ZoeResult need;
   if(!g_risk.RemediationRequired(need))
      return;

   ZoeEmit(ZOE_EV_POST_FILL_RISK_ASSESSED, need, "Risk/ZoeRiskEngine");

   ENUM_ZOE_POSTFILL_REMEDIATION_MODE mode = g_risk.RemediationMode();
   if(mode == ZOE_PFRM_UNRESOLVED || mode == ZOE_PFRM_BLOCK_ONLY)
     {
      //--- Sec.3: without an authorized mode ZOE applies the blocking effect
      //--- only, and reports the gap. It does NOT invent a remediation.
      g_risk.MarkRemediationInProgress();
      return;
     }

   g_risk.MarkRemediationInProgress();
   int acted = 0;

   for(int i = 0; i < g_cycles.Count(); i++)
     {
      ZoeTradeCycle c;
      if(!g_cycles.Get(i, c) || !c.in_use)
         continue;
      if(c.state != ZOE_TC_OPEN && c.state != ZOE_TC_EXITING)
         continue;

      g_cycles.SetRemediationState(c.trade_cycle_id, ZOE_PFRS_IN_PROGRESS);

      //=================================================================
      // ZOE-REAUD-008 (1.1.2) - CANCEL THE REMAINDER, DO NOT MERELY OBSERVE IT
      //
      // GI-53 requires a confirmed post-fill breach to PREVENT additional
      // entry exposure wherever control exists. Build 1.1.1 ran
      // `ResolveUncertain()` here and called that the remediation, but
      // reconciliation only OBSERVES what the platform did - it never
      // removes a working order. The unfilled remainder stayed live and
      // could still add exposure.
      //
      // The sequence is now: reconcile (to learn the true state), then
      // actually send the cancellation, then gate the reservation on the
      // cancellation verdict.
      //=================================================================
      for(int k = 0; k < g_adapter.Count(); k++)
        {
         ZoeExecutionAttempt a;
         if(!g_adapter.Get(k, a) || !a.in_use || a.is_exit)
            continue;
         if(a.trade_cycle_id != c.trade_cycle_id)
            continue;
         if(a.state == ZOE_EXS_TERMINAL_NO_FILL || a.state == ZOE_EXS_TERMINAL_WITH_FILL)
            continue;

         //--- (a) Observe.
         ZoeResult rr;
         g_reconciliation.ResolveUncertain(a.execution_attempt_id, g_adapter, g_intents,
                                           g_decision, g_cycles, g_reservations, g_ownership,
                                           g_recovery, g_journal.IsOpen(), ZoeVolumeStep(),
                                           g_journal, g_fence, g_audit, rr);
         ZoeEmit(ZOE_EV_EXECUTION_RECONCILIATION_COMPLETED, rr, "Execution/ZoeReconciliation");

         //--- (b) Act: remove the live remainder.
         ZoeResult cancel_res;
         g_adapter.SubmitCancelRemainder(a.execution_attempt_id, g_journal, g_fence,
                                         g_audit, cancel_res);
         ZoeEmit(ZOE_EV_EXECUTION_SUBMISSION_STATE_CHANGED, cancel_res,
                 "Execution/ZoeExecutionAdapter");

         //--- (b2) ZOE-REAUD3-004: an uncertain cancellation is driven to a
         //--- terminal verdict instead of being left pending forever.
         ENUM_ZOE_CANCEL_STATE cst = g_adapter.CancelState(a.execution_attempt_id);
         if(cst == ZOE_CANCEL_RESULT_UNCERTAIN || cst == ZOE_CANCEL_RECONCILING ||
            cst == ZOE_CANCEL_ORDER_STILL_LIVE || cst == ZOE_CANCEL_UNASSESSABLE)
           {
            ZoeResult recon_res;
            g_adapter.ReconcileCancellation(a.execution_attempt_id, g_journal, g_fence,
                                            g_audit, recon_res);
            ZoeEmit(ZOE_EV_EXECUTION_RECONCILIATION_COMPLETED, recon_res,
                    "Execution/ZoeExecutionAdapter");
           }

         //--- (c) The reservation is released ONLY on a proven cancellation.
         //--- While the cancellation is uncertain the remainder may still
         //--- fill, so the risk it reserves is still real.
         if(!g_adapter.RemainderCancellationProven(a.execution_attempt_id))
           {
            ZoeResult hold;
            ZoeResultInit(hold, ZOE_STAGE_RESERVATION);
            ZoeResultUnassessable(hold, ZOE_R_EXEC_RECONCILIATION_REQUIRED,
                                  StringFormat("cancellation of %s is not proven (state=%d); the "
                                               "remainder reservation STAYS RESERVED and is not "
                                               "released by assumption",
                                               a.execution_attempt_id,
                                               (int)g_adapter.CancelState(
                                                  a.execution_attempt_id)));
            ZoeEmit(ZOE_EV_RISK_RESERVATION_REQUESTED, hold, "Risk/ZoeReservation");
           }
        }

      if(mode == ZOE_PFRM_CANCEL_REMAINDER)
        {
         //--- ZOE-REAUD-008: running the reconciliation is NOT the same as
         //--- proving the remainder is gone. The remediation completes only
         //--- when no non-terminal entry attempt survives for this cycle.
         //--- ZOE-REAUD-008 (1.1.2): completion requires a PROVEN cancellation
         //--- of every non-terminal entry attempt, not merely a reconciliation
         //--- pass over them.
         bool remainder_survives = false;
         for(int k = 0; k < g_adapter.Count(); k++)
           {
            ZoeExecutionAttempt a;
            if(!g_adapter.Get(k, a) || !a.in_use || a.is_exit)
               continue;
            if(a.trade_cycle_id != c.trade_cycle_id)
               continue;
            if(a.state == ZOE_EXS_TERMINAL_NO_FILL || a.state == ZOE_EXS_TERMINAL_WITH_FILL)
               continue;
            if(!g_adapter.RemainderCancellationProven(a.execution_attempt_id))
               remainder_survives = true;
           }
         if(remainder_survives)
           {
            ZoeResult pending;
            ZoeResultInit(pending, ZOE_STAGE_RECONCILIATION);
            ZoeResultUnassessable(pending, ZOE_R_EXEC_RECONCILIATION_REQUIRED,
                                  "an entry remainder is still not terminal; the cancellation is "
                                  "NOT proven and the remediation stays incomplete");
            ZoeEmit(ZOE_EV_MANAGEMENT_ACTION_EVALUATED, pending, "ZOE.mq5");
            g_cycles.SetRemediationState(c.trade_cycle_id, ZOE_PFRS_IN_PROGRESS);
            continue;
           }
         acted++;
         g_cycles.SetRemediationState(c.trade_cycle_id, ZOE_PFRS_COMPLETED);
         continue;
        }

      //--- 2) Reduce or flatten the owned exposure through the exit path.
      double volume = c.volume_open;
      if(mode == ZOE_PFRM_REDUCE_TO_LIMIT)
        {
         //--- Without a materialized target exposure the reduction size
         //--- cannot be computed, so the full owned exposure is closed only
         //--- when the mode explicitly says FLATTEN. Otherwise the breach
         //--- stays blocked and reported (Sec.3).
         //--- ZOE-REAUD-008: the reduction is sized from the ACTUAL measured
         //--- post-fill open risk and the effective cap that the breach was
         //--- declared against - never from the pre-fill projection, which
         //--- is precisely the figure the fill invalidated.
         ZoeGuardedDouble cap;
         g_risk.EffectiveRiskCap(cap);
         double cap_money = 0.0;
         if(!ZoeTryGet(cap, cap_money) || cap_money <= 0.0)
           {
            ZoeResult blocked;
            ZoeResultInit(blocked, ZOE_STAGE_RISK);
            ZoeResultBlock(blocked, ZOE_R_RISK_PARAMETER_UNRESOLVED,
                           "REDUCE_TO_LIMIT requires a materialized effective risk cap; "
                           "the breach remains blocked and unremediated");
            ZoeEmit(ZOE_EV_MANAGEMENT_ACTION_EVALUATED, blocked, "ZOE.mq5");
            g_cycles.SetRemediationState(c.trade_cycle_id, ZOE_PFRS_BLOCKED);
            continue;
           }
         ZoeGuardedDouble actual;
         g_risk.ActualPostFillOpenRisk(actual);
         double actual_money = 0.0;
         if(!ZoeTryGet(actual, actual_money) || actual_money <= 0.0)
           {
            //--- GI-06: an unreadable actual risk is UNASSESSABLE, not zero,
            //--- and an unassessable breach may not be sized away.
            g_cycles.SetRemediationState(c.trade_cycle_id, ZOE_PFRS_UNASSESSABLE);
            continue;
           }
         double keep_ratio = cap_money / actual_money;
         if(keep_ratio >= 1.0)
            continue;
         volume = c.volume_open * (1.0 - keep_ratio);
         double normalized = 0.0;
         ZoeResult nres;
         if(!g_contract.NormalizeVolume(volume, normalized, nres))
           {
            g_cycles.SetRemediationState(c.trade_cycle_id, ZOE_PFRS_BLOCKED);
            continue;
           }
         volume = normalized;
        }

      ZoeResult exit_res;
      if(ZoeSubmitExitForCycle(c, (mode == ZOE_PFRM_FLATTEN_OWNED_CYCLE
                                   ? ZOE_EXITKIND_POSTFILL_REMEDIATION
                                   : ZOE_EXITKIND_PARTIAL),
                               volume, ZOE_EXIT_SAFETY, exit_res))
        {
         //--- ZOE-REAUD-008: a submitted exit is a REQUEST, not a reduction.
         //--- The remediation stays IN_PROGRESS until the risk is measured
         //--- again and proven to be back within the cap. The re-measurement
         //--- happens on the reconciliation path once the deals land.
         acted++;
         g_cycles.SetRemediationState(c.trade_cycle_id, ZOE_PFRS_IN_PROGRESS);
        }
      else
         g_cycles.SetRemediationState(c.trade_cycle_id, ZOE_PFRS_BLOCKED);
      ZoeEmit(ZOE_EV_MANAGEMENT_ACTION_APPLIED, exit_res, "ZOE.mq5");
     }

   //--- ZOE-REAUD-008: completion is a MEASUREMENT, not a count of actions.
   //--- The latched breach is cleared only when the post-fill state has been
   //--- re-assessed and is no longer a confirmed breach. An UNASSESSABLE
   //--- re-assessment does NOT complete the remediation.
   if(acted > 0 && g_risk.PostFillState() == ZOE_PFR_WITHIN_LIMIT)
      g_risk.MarkRemediationCompleted();
  }

//+------------------------------------------------------------------+
//| Management of open cycles (GI-08)                                 |
//+------------------------------------------------------------------+
void ZoeManageOpenCycles(void)
  {
   ZoeContractSnapshotData contract;
   if(!g_contract.CurrentExecutionConstraints(contract))
      return;

   bool risk_state_known = (g_risk_ledger.DerivedState() == ZOE_DS_VALID);

   for(int i = 0; i < g_cycles.Count(); i++)
     {
      ZoeTradeCycle c;
      if(!g_cycles.Get(i, c) || !c.in_use)
         continue;
      if(c.state != ZOE_TC_OPEN && c.state != ZOE_TC_EXITING)
         continue;

      //--- Sec.41-53: gestao de lucro (meta, trailing, extensao, break-even).
      ZoeManageProfit(c);

      //--- Sec.115: recompute the protected money from the CURRENT stop.
      double locked = 0.0;
      ZoeResult lp_res;
      if(g_protection.ComputeLockedProfit(c, c.stop_price, contract, locked, lp_res))
        {
         ZoeTradeCycle updated = c;
         updated.locked_profit_money = locked;
         ZoeGuardedDouble eff_price;
         ZoeResult pp_res;
         bool have_price = g_protection.DeriveEffectiveProtectionPrice(updated, contract,
                                                                       eff_price, pp_res);
         ZoeResult apply_res;
         g_protection.Apply(g_cycles, c.trade_cycle_id, locked, eff_price,
                            g_journal, g_fence, apply_res);

         //--- ZOE-AUD-006: when the configuration requires PHYSICAL
         //--- protection, install it at the broker and confirm it. Until it
         //--- is confirmed the state stays INTERNAL_TARGET_ONLY and the UI
         //--- must not present it as broker-side protection.
         ZoeTradeCycle refreshed;
         if(g_cycles.GetById(c.trade_cycle_id, refreshed))
           {
            if(g_physical_protection_required && have_price &&
               refreshed.protection_execution_state != ZOE_PROT_ACTIVE_BROKER_PROTECTION &&
               refreshed.protection_execution_state != ZOE_PROT_SUBMISSION_IN_PROGRESS &&
               refreshed.protection_execution_state != ZOE_PROT_RESULT_UNCERTAIN)
              {
               double price = 0.0;
               if(ZoeTryGet(eff_price, price))
                 {
                  ZoeResult install_res;
                  ZoeInstallBrokerProtection(refreshed, price, install_res);
                  ZoeEmit(ZOE_EV_PROFIT_PROTECTION_UPDATED, install_res, "ZOE.mq5");
                 }
              }
            else
               if(!g_physical_protection_required &&
                  refreshed.protection_execution_state == ZOE_PROT_NONE)
                 {
                  ZoeGuardedDouble none_stop;
                  ZoeUnresolvedDouble(none_stop, ZOE_R_RISK_STOP_DISTANCE_INVALID);
                  ZoeResult st;
                  g_cycles.SetProtectionExecutionState(c.trade_cycle_id,
                                                       ZOE_PROT_INTERNAL_TARGET_ONLY,
                                                       none_stop, g_journal, g_fence, st);
                 }
           }
        }

      //--- Sec.78: classify and authorize the maintenance action.
      ZoeManagementAction action;
      ZoeManagementActionInit(action);
      action.action_id      = g_ids.Next(ZOE_ID_EXIT_INTENT);
      action.trade_cycle_id = c.trade_cycle_id;
      action.effect         = ZOE_RE_PROVEN_NON_INCREASING;
      action.is_exit        = false;
      action.rationale      = "profit protection maintenance";
      ZoeResult auth_res;
      g_exit_arbiter.Authorize(action, c, risk_state_known, false, auth_res);

      //--- Sec.127: the overlay is only "current" when protection is
      //--- assessable AND (when required) actually installed at the broker.
      ZoeTradeCycle final_state;
      if(g_cycles.GetById(c.trade_cycle_id, final_state))
        {
         bool assessable = final_state.effective_protection_price.has_value &&
                           (!g_physical_protection_required ||
                            final_state.protection_execution_state ==
                            ZOE_PROT_ACTIVE_BROKER_PROTECTION);
         g_overlays.RenderProtective(final_state, assessable);
        }
     }
  }

//+------------------------------------------------------------------+
void ZoeRenderUI(void)
  {
   g_overlays.RebuildFromCore(g_swings, g_structure, g_liquidity, g_cycles,
                              g_contract.Generation());
   ZoePanelModel model;
   ZoeBuildPanelModel(model);
   g_panel.Render(model, g_cycles, g_commands, g_console, g_audit);
  }

//+------------------------------------------------------------------+
//| OnTimer - housekeeping                                            |
//+------------------------------------------------------------------+
void OnTimer()
  {
   datetime now = TimeCurrent();

   //--- 1) Contract drift (Sec.80/82)
   ZoeResult contract_res;
   g_contract.Refresh(contract_res);
   if(contract_res.outcome == ZOE_OUTCOME_BLOCKED)
     {
      ZoeEmit(ZOE_EV_CONTRACT_RECONCILIATION_STATE_CHANGED, contract_res,
              "Environment/ZoeContractSnapshot");
      g_overlays.MarkAllStale("contract generation advanced");
     }

   //--- 2) Sessions
   ZoeResult session_res;
   g_session_open = g_sessions.Evaluate(session_res);

   //--- 3) News (Sec.151)
   ZoeResult news_res;
   //--- BLOCKER 09: a janela de noticias vem da configuracao COMMITTED.
   //--- 3600/3600 era um hardcode que ignorava por completo os campos do
   //--- menu; o padrao aprovado e 30 minutos antes / 15 depois.
   long news_before_min = 0, news_after_min = 0;
   long news_before_sec = 30 * 60;
   long news_after_sec  = 15 * 60;
   if(g_config.GetLong(ZOE_P_NEWS_MINUTES_BEFORE, news_before_min) && news_before_min >= 0)
      news_before_sec = news_before_min * 60;
   if(g_config.GetLong(ZOE_P_NEWS_MINUTES_AFTER, news_after_min) && news_after_min >= 0)
      news_after_sec = news_after_min * 60;
   g_news.Evaluate(g_symbol, g_news_required, (int)news_before_sec, (int)news_after_sec,
                   news_res);
   g_news_state = g_news.State();

   //--- 4) Ownership (Sec.64/68) and foreign exposure (ZOE-AUD-010)
   ZoeResult own_res;
   int owned = 0, foreign = 0;
   g_symbol_ownership   = g_ownership.AssessSymbolExposure(g_recovery, g_journal.IsOpen(),
                                                           owned, foreign, own_res);
   g_foreign_on_symbol  = (foreign > 0);
   ZoeGuardedLong open_count;
   ZoeSetLong(open_count, owned, "ownership assessment");
   g_risk.SetOpenPositionCount(open_count);

   //--- 5) Expired intents (Sec.32)
   ZoeResult sweep_res;
   g_intents.SweepExpired(now, sweep_res);

   //--- 6) Orphaned reservations (Sec.42)
   string orphans[];
   int n = g_reservations.DetectOrphans(now, 300, orphans);
   for(int i = 0; i < n; i++)
     {
      ZoeResult orphan_res;
      ZoeResultInit(orphan_res, ZOE_STAGE_RESERVATION);
      ZoeResultBlock(orphan_res, ZOE_R_RISK_RESERVATION_ORPHANED,
                     "GRANTED reservation with no terminal execution: " + orphans[i]);
      ZoeEmit(ZOE_EV_RISK_RESERVATION_RECONCILING, orphan_res, "Risk/ZoeReservation");
      g_reservations.MarkReconciling(orphans[i], orphan_res);
     }

   //--- 7) Uncertain executions (Sec.51)
   double vstep = ZoeVolumeStep();
   for(int i = 0; i < g_adapter.Count(); i++)
     {
      ZoeExecutionAttempt a;
      if(!g_adapter.Get(i, a))
         continue;
      if(a.state != ZOE_EXS_RESULT_UNCERTAIN && a.state != ZOE_EXS_RECONCILING)
         continue;
      ZoeResult res;
      g_reconciliation.ResolveUncertain(a.execution_attempt_id, g_adapter, g_intents, g_decision,
                                        g_cycles, g_reservations, g_ownership, g_recovery,
                                        g_journal.IsOpen(), vstep, g_journal, g_fence,
                                        g_audit, res);
      ZoeEmit(ZOE_EV_EXECUTION_RECONCILIATION_COMPLETED, res, "Execution/ZoeReconciliation");
     }

   //--- 8) Economic finalization (Sec.58/59), aggregating 1..N positions.
   for(int i = 0; i < g_cycles.Count(); i++)
     {
      ZoeTradeCycle c;
      if(!g_cycles.Get(i, c) || !c.in_use)
         continue;
      if(c.state != ZOE_TC_ECONOMIC_RECONCILIATION_PENDING)
         continue;

      ZoeEconomicComponents economics;
      datetime evidence_time = 0;
      double exit_price = 0.0;
      ZoeResult econ_res;
      if(!g_reconciliation.ReconcileEconomics(c, economics, evidence_time, exit_price, econ_res))
         continue;

      ZoeTradeLedgerRow row;
      ZoeTradeLedgerRowInit(row);
      row.symbol           = g_symbol;
      row.signal_timeframe = g_effective_tf;
      row.config_generation= g_config.Generation();
      row.risk_scope       = g_risk.Scope();
      row.account_currency = AccountInfoString(ACCOUNT_CURRENCY);
      row.exit_price       = exit_price;
      row.telemetry_epoch_at_entry = g_integrity_epoch;
      row.telemetry_epoch_at_close = g_audit.IntegrityEpochID();

      ZoeResult fin_res;
      g_economics.Finalize(g_cycles, c.trade_cycle_id, economics, evidence_time,
                           g_risk.ScopeIdentity(), g_symbol, g_risk_ledger, g_loss_streak,
                           g_trade_ledger, g_journal, g_fence, g_audit, row, fin_res);
      ZoeEmit(ZOE_EV_ECONOMIC_FINALIZATION_COMMITTED, fin_res, "Management/ZoeEconomicLedger");
     }

   //--- 9) Derived risk state rebuild (Sec.62)
   if(g_risk_ledger.DerivedState() == ZOE_DS_REBUILD_REQUIRED)
     {
      ZoeResult start_res;
      ZoeResultInit(start_res, ZOE_STAGE_RISK_DERIVED);
      ZoeResultOk(start_res, ZOE_R_RISK_DERIVED_STATE_REBUILD_REQUIRED,
                  g_risk_ledger.DerivedDiagnostic());
      ZoeEmit(ZOE_EV_RISK_DERIVED_STATE_REBUILD_STARTED, start_res, "Risk/ZoeRiskLedger");

      ZoeGuardedDouble capital;
      double equity = AccountInfoDouble(ACCOUNT_EQUITY);
      if(equity > 0.0)
         ZoeSetDouble(capital, equity, "ACCOUNT_EQUITY");
      else
         ZoeUnresolvedDouble(capital, ZOE_R_RISK_STATE_UNASSESSABLE);

      ZoeResult rebuild_res;
      g_risk_ledger.Rebuild(g_loss_streak, capital, now, rebuild_res);
      ZoeEmit(ZOE_EV_RISK_DERIVED_STATE_REBUILD_COMPLETED, rebuild_res, "Risk/ZoeRiskLedger");

      ZoeResult conv_res;
      g_risk_ledger.VerifyReplayConvergence(1e-8, conv_res);
     }

   //--- 10) Post-fill risk assessment (Sec.77)
   ZoeRiskStateVector rv;
   g_risk.BuildStateVector(g_risk_ledger, g_loss_streak, g_reservations, rv);
   ZoeResult pf_res;
   g_risk.AssessPostFill(rv.open_risk_money, pf_res);
   if(pf_res.outcome != ZOE_OUTCOME_OK)
      ZoeEmit(ZOE_EV_POST_FILL_RISK_ASSESSED, pf_res, "Risk/ZoeRiskEngine");
   ZoeRunPostFillRemediation();

   ZoeWriteTimeline(true);
   ZoeRenderUI();
  }

//+------------------------------------------------------------------+
//| OnTradeTransaction - central reconciliation authority (Sec.6)     |
//+------------------------------------------------------------------+
void OnTradeTransaction(const MqlTradeTransaction &trans,
                        const MqlTradeRequest &request,
                        const MqlTradeResult &result)
  {
   //--- ZOE-AUD-004: NO ZoeCycleOpenContext built from the last global
   //--- DecisionRecord. The reconciliation resolves the lineage itself.
   ZoeResult res;
   g_reconciliation.OnTransaction(trans, request, result, g_adapter, g_intents, g_decision,
                                  g_cycles, g_reservations, g_ownership, g_recovery,
                                  g_journal.IsOpen(), ZoeVolumeStep(),
                                  g_journal, g_fence, g_audit, res);
  }

//+------------------------------------------------------------------+
//| OnChartEvent - admitted panel commands only (Sec.122)             |
//+------------------------------------------------------------------+
void OnChartEvent(const int id, const long &lparam, const double &dparam, const string &sparam)
  {
   if(id == CHARTEVENT_OBJECT_DELETE || id == CHARTEVENT_OBJECT_DRAG)
     {
      g_overlays.NoteExternalObjectChange(sparam);
      return;
     }
   if(id != CHARTEVENT_OBJECT_CLICK)
      return;

   ENUM_ZOE_PANEL_COMMAND cmd = g_commands.FromObjectName(sparam, ZOE_PANEL_PREFIX);
   ZoeResult res;
   bool accepted = g_commands.Accept(cmd, res);
   ZoeEmit(ZOE_EV_PANEL_COMMAND_RECEIVED, res, "UI/ZoePanelCommands");
   ObjectSetInteger(0, sparam, OBJPROP_STATE, false);
   if(!accepted)
      return;

   switch(cmd)
     {
      case ZOE_CMD_VALIDATE_CONFIGURATION:
        {
         g_config.Validate(g_cycles.ActiveCount() > 0);
         ZoeResult vres;
         ZoeResultInit(vres, ZOE_STAGE_VALIDATION);
         ZoeResultOk(vres, ZOE_REASON_NONE, "CV0..CV9 executed on operator request");
         ZoeEmit(ZOE_EV_CONFIGURATION_VALIDATED, vres, "Config/ZoeConfigValidator");
         Print(CZoeConfigValidator::ReportText(g_config.LastReport()));
         break;
        }
      case ZOE_CMD_ACKNOWLEDGE_CONFIG_CHANGE:
        {
         //--- ZOE-AUD-018: the ONLY place an acknowledgment is created, and
         //--- it comes from an explicit operator action.
         g_config.Acknowledge("PANEL_OPERATOR");
         g_config.Validate(g_cycles.ActiveCount() > 0);
         ZoeResult ares;
         ZoeResultInit(ares, ZOE_STAGE_VALIDATION);
         ZoeResultOk(ares, ZOE_REASON_NONE,
                     "acknowledgment recorded by explicit operator action "
                     "(Sec.90: it is not a validation override)");
         ZoeEmit(ZOE_EV_CONFIGURATION_ACKNOWLEDGED, ares, "Config/ZoeConfiguration");
         break;
        }
      case ZOE_CMD_COMMIT_CONFIGURATION:
        {
         ZoeResult cres;
         if(g_config.Commit(g_journal, g_fence, g_audit, cres))
           {
            ZoeLoadCommittedRuntimeValues();
            ZoeLoadRiskLimits();
           }
         break;
        }
      case ZOE_CMD_OPEN_CONFIGURATION:
         Print(g_config.Report());
         break;
      case ZOE_CMD_REQUEST_DIAGNOSTIC_SNAPSHOT:
         ZoeWriteTimeline(true);
         Print(ZoeBuildDiagnosticSnapshot());
         break;
      //=================================================================
      // LIMPAR CACHE - so o que a ZOE reconstroi sozinha
      //
      // Objectos graficos e buffers de rates/indicadores. Nada mais.
      // A configuracao, o journal, o risk ledger, os deals, os
      // TradeCycles, o exactly-once e o ownership NAO sao tocados: sao
      // a memoria da conta, e apaga-los seria perder factos, nao cache.
      //=================================================================
      case ZOE_CMD_CLEAR_REBUILDABLE_CACHE:
        {
         g_panel.Remove();
         g_overlays.RemoveAll();
         ZoeResult cache_res;
         ZoeResultInit(cache_res, ZOE_STAGE_UI);
         ZoeResultOk(cache_res, ZOE_REASON_NONE,
                     "cache reconstruivel limpo: objectos graficos e overlays. Configuracao, "
                     "journal, risco, deals, TradeCycles, exactly-once, ownership e historico "
                     "NAO foram tocados");
         ZoeEmit(ZOE_EV_PANEL_COMMAND_RECEIVED, cache_res, "UI/ZoePanelCommands");
         break;
        }

      case ZOE_CMD_EXPORT_CURRENT_DIAGNOSTIC_VIEW:
         ZoeExportDiagnosticView();
         break;
      default:
         break;
     }
   ZoeRenderUI();
  }

//+------------------------------------------------------------------+
string ZoeBuildDiagnosticSnapshot(void)
  {
   string s = "\n===== ZOE DIAGNOSTIC SNAPSHOT =====\n";
   s += g_manifest.HeaderBlock() + "\n";
   s += "RehydrationState : " + EnumToString(g_rehydration) + "\n  " + g_rehydration_note + "\n\n";
   s += g_journal.Report() + "\n";
   s += g_fence.Report() + "\n";
   s += g_audit.Report() + "\n";
   s += g_recovery.Report() + "\n";
   s += g_config.Report() + "\n";
   s += g_contract.Report() + "\n";
   s += g_env.Report() + "\n";
   s += g_sessions.Report() + "\n";
   s += g_news.Report() + "\n";
   s += g_sync.Report() + "\n";
   s += g_boundary.Report() + "\n";
   s += g_swings.Report() + "\n";
   s += g_structure.Report() + "\n";
   s += g_liquidity.Report() + "\n";
   s += g_flow.Report() + "\n";
   s += g_regime.Report() + "\n";
   s += g_lsr.Report() + g_spc.Report() + g_bar.Report() + "\n";
   s += g_router.Report() + "\n";
   s += g_decision.Report() + "\n";
   s += g_risk.Report() + "\n";
   s += g_risk_ledger.Report() + "\n";
   s += g_loss_streak.Report() + "\n";
   s += g_reservations.Report() + "\n";
   s += g_intents.Report() + "\n";
   s += g_preflight.Report() + "\n";
   s += g_adapter.Report() + "\n";
   s += g_ownership.Report() + "\n";
   s += g_reconciliation.Report() + "\n";
   s += g_cycles.Report() + "\n";
   s += g_exit_arbiter.Report() + "\n";
   s += g_protection.Report() + "\n";
   s += g_economics.Report() + "\n";
   s += g_commands.Report() + "\n";
   s += g_overlays.Report() + "\n";
   s += g_tester.Report() + "\n";
   s += g_parity.Report() + "\n";
   s += g_optimizer.Report() + "\n";
   s += g_faults.Report() + "\n";
   s += g_faults.UninjectableReport() + "\n";
   s += g_manifest.ImplMatrixText() + "\n";
   s += g_manifest.InvariantMatrixText() + "\n";
   s += g_manifest.DebtText() + "\n";
   s += "===== END SNAPSHOT =====\n";
   return(s);
  }

//+------------------------------------------------------------------+
void ZoeExportDiagnosticView(void)
  {
   //--- ZOE-AUD-027: the export is UTF-8 like the CSV surface.
   int flags = ZOE_FILE_UTF8_FLAGS | (InpUseCommonFolder ? FILE_COMMON : 0);
   string path = ZOE_TELEMETRY_DIR + "\\ZOE_Diagnostic_" + g_instance_id + "_" +
                 IntegerToString((long)TimeCurrent()) + ".txt";
   int h = FileOpen(path, flags);
   ZoeResult res;
   ZoeResultInit(res, ZOE_STAGE_UI);
   if(h == INVALID_HANDLE)
      ZoeResultFail(res, ZOE_R_UI_RENDER_DEGRADED,
                    StringFormat("diagnostic export failed err=%d", GetLastError()));
   else
     {
      ZoeWriteUtf8(h, ZoeBuildDiagnosticSnapshot());
      FileFlush(h);
      FileClose(h);
      ZoeResultOk(res, ZOE_REASON_NONE, "diagnostic view exported to " + path);
     }
   ZoeEmit(ZOE_EV_DIAGNOSTIC_SNAPSHOT_REQUESTED, res, "UI/ZoePanel");
  }

//+------------------------------------------------------------------+
//| OnTester - the run result is NOT an authority (Sec.149/Sec.178)   |
//+------------------------------------------------------------------+
double OnTester()
  {
   ZoeResult res;
   ZoeResultInit(res, ZOE_STAGE_TESTER);
   ZoeResultUnassessable(res, ZOE_R_CALIBRATION_NOT_READY,
                         "CalibrationExecutionState = NOT_READY and "
                         "ThresholdCandidateInventoryState = ZERO_ADMITTED_CANDIDATES: "
                         "no empirical claim is admissible from this run");
   ZoeEmit(ZOE_EV_OPTIMIZER_SURFACE_EVALUATED, res, "Tester/ZoeOptimizerGovernance");
   Print(ZoeBuildDiagnosticSnapshot());
   return(0.0);
  }
