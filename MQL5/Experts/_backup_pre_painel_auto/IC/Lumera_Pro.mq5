//+------------------------------------------------------------------+
//|             Lumera_Pro.mq5              |
//|   LUMERA PRO - Intelligent Trading & Risk Protection          |
//|                                                                  |
//|   LUMERA PRO | ProductVersion 1.13 | Build RC6 | Schema 3       |
//|   Baseline de estrategia preservada: fonte funcional recebida.  |
//|   Dominance+Combined Score CONGELADO.                             |
//|                                                                  |
//|   [A] COMPILACAO                                                 |
//|    A1. LogEvent() era chamado na linha 342 (DoSinglePositionTrai-|
//|        ling) mas so era declarado na linha 508. MQL5 exige       |
//|        declaracao antes do uso -> a v1.07 NAO compilava          |
//|        ("'LogEvent' - undeclared identifier"). Todos os          |
//|        prototipos foram consolidados em um unico bloco no topo.  |
//|    A2. Removidas auto-atribuicoes de parametros (buyFlow=buyFlow)|
//|        que geravam warning e nao documentavam nada.              |
//|    A3. Removido #property strict (legado MQL4, sem efeito).      |
//|                                                                  |
//|   [B] EXECUCAO                                                   |
//|    B1. Filling mode: OrderCheck() usava GetFillingMode() enquanto|
//|        o envio real usava SetTypeFillingBySymbol(). Podia validar|
//|        um preflight com modo diferente do modo executado.        |
//|        Agora ambos usam o MESMO modo.                            |
//|    B2. NormalizeVolume(): arredondava para o step MAIS PROXIMO   |
//|        (podia enviar volume MAIOR que o calculado). Agora        |
//|        trunca para baixo. Digitos derivados do step real.        |
//|    B3. UpdateStaticBasketTP() nao aplicava SYMBOL_TRADE_STOPS_   |
//|        LEVEL. TP proximo demais era rejeitado (10016) e          |
//|        retentado a cada tick, em silencio. Agora aplica guarda   |
//|        e loga a falha com retcode.                               |
//|    B4. TODAS as chamadas PositionModify() falhas agora sao       |
//|        logadas com retcode (antes: falha silenciosa em loop).    |
//|    B5. AdjustProtectionPrices() agora invalida precos            |
//|        impossiveis em vez de devolver true cegamente.            |
//|                                                                  |
//|   [C] ESTADO DO CESTO                                            |
//|    C1. lastExecutedLot vinha da posicao de PIOR PRECO, nao da    |
//|        ULTIMA EXECUTADA. O multiplicador do martingale deve      |
//|        incidir sobre o ultimo lote executado. Agora usa          |
//|        POSITION_TIME_MSC/ticket para achar a mais recente.       |
//|    C2. basketFloatingLoss ignorava SWAP. O Basket Stop           |
//|        subestimava a perda real. Agora inclui swap.              |
//|    C3. LOG "BASKET_INCONSISTENT" disparava a cada tick por       |
//|        posicao (flood). Agora e' limitado por tempo.             |
//|                                                                  |
//|   [D] RISCO                                                      |
//|    D1. NOVO InpMinLockPoints: apos o trailing ativar, o SL nunca |
//|        fica abaixo de entrada/preco medio + X pontos.            |
//|        MOTIVO: com Ativacao=100 e Trailing=80, o TP elastico e'  |
//|        empurrado 150 pontos a frente do mercado a cada tick e    |
//|        NUNCA e' atingido. A saida passa a ser sempre o trailing, |
//|        entregando ~+20 pontos (single) / ~+30 (basket) em vez    |
//|        dos 150 configurados. Default 30. Coloque 0 para          |
//|        reproduzir exatamente o comportamento da v1.07.           |
//|    D2. NOVO InpPostEmergencyCooldownSeconds: bloqueia nova       |
//|        entrada logo apos um Basket Emergency Exit.               |
//|    D3. NOVO InpMaxAccountFloatingLossPct: piso de equity da      |
//|        CONTA (protege contra varias instancias/simbolos          |
//|        consumindo margem ao mesmo tempo). 0 = desligado.         |
//|    D4. Daily Risk usa RealizedDailyPnL + OwnFloatingPnL do EA.     |
//|        Floating de outras estrategias/magics nao entra no lock.  |
//|        Autoridade efetiva: EffectiveDailyPnL.                    |
//|    D5. Validacao de coerencia no OnInit + projecao de exposicao  |
//|        de pior caso (volume acumulado e margem estimada).        |
//|                                                                  |
//|   [E] PAINEL / DIAGNOSTICO                                       |
//|    E1. NOVO bloco "DIA": GANHO bruto, PERDA bruta, LIQUIDO,      |
//|        contagem de trades vencedores/perdedores e MES.           |
//|    E2. NOVO bloco "RISCO": consumo do limite diario, valor       |
//|        monetario do stop do cesto, exposicao atual.              |
//|    E3. O SCORE do painel divergia da logica de entrada (usava    |
//|        liquidez invalida). Agora espelha BuildInitialSignal().   |
//|    E4. DeletePanel() usa ObjectsDeleteAll por prefixo.           |
//|    E5. Botoes do painel nao ficam mais "presos" ao clique.       |
//|    E6. Painel operacional em layout NEXUS: mais largo, duas colunas,   |
//|        informacoes em portugues e detalhe completo nos CSVs.     |
//|                                                                  |
//|   [F] NEWS INTELLIGENCE RC5                                     |
//|    F1. Modo DIRECT_PROVIDERS com FED/BLS/BEA/GDELT/Kitco e      |
//|        adapters opcionais Benzinga/TradingEconomics/FXStreet.   |
//|    F2. Round-robin: no maximo um WebRequest por ciclo do Timer. |
//|    F3. Feed bruto possui autoridade WATCH somente; sem          |
//|        classificador validado nao cria BLOCK/SHOCK/direcao.     |
//|    F4. Credenciais nao entram em logs, CSVs ou ConfigHash.      |
//|    F5. Painel mostra resumo curto da ultima noticia externa vista.|
//|                                                                  |
//|   NAO ALTERADO: motor L0 EMA200+Liquidity+Flow+Dominance+Score,  |
//|   thresholds, multiplicador, max recovery e geometria do grid.   |
//|   MONEY trailing usa NetMoneyPnL; recovery mantem thesis guard.  |
//|                                                                  |
//|   ATENCAO: este arquivo NAO foi compilado neste ambiente         |
//|   (nao ha MetaEditor aqui). Compile no MetaEditor antes de usar. |
//+------------------------------------------------------------------+
#property copyright "ZanonTrader Quant Engineering"
#property version   "1.130"
#property description "LUMERA PRO - Intelligent Trading & Risk Protection"

#include <Trade/Trade.mqh>

CTrade trade;

#define DAY_PNL_MAX_POSITIONS 512

enum ENUM_TREND_FILTER_MODE
  {
   TREND_EMA200_HARD = 0,
   TREND_EMA200_SOFT = 1,
   TREND_FILTER_OFF  = 2
  };

enum ENUM_RECOVERY_GRID_MODE
  {
   RECOVERY_GRID_FIXED = 0,
   RECOVERY_GRID_ATR   = 1
  };

enum ENUM_BASKET_STOP_MODE
  {
   BASKET_STOP_EQUITY_PERCENT   = 0,
   BASKET_STOP_MONEY            = 1,
   BASKET_STOP_POINTS_FROM_WORST= 2,
   BASKET_STOP_DISABLED         = 3
  };

enum ENUM_EA_STATE
  {
   STATE_INIT = 0,
   STATE_FLAT,
   STATE_NEWS_LOCK,
   STATE_DAILY_TARGET_LOCK,
   STATE_DAILY_RISK_LOCK,
   STATE_SINGLE_BUY,
   STATE_SINGLE_SELL,
   STATE_BASKET_BUY,
   STATE_BASKET_SELL,
   STATE_RECOVERY_ARMED_BUY,
   STATE_RECOVERY_ARMED_SELL,
   STATE_RECOVERY_BLOCKED,
   STATE_EMERGENCY_EXIT,
   STATE_EMERGENCY_COOLDOWN,
   STATE_EMERGENCY_EXIT_PENDING,
   STATE_BASKET_INCONSISTENT,
   STATE_PERSISTENCE_MISMATCH,
   STATE_CATASTROPHIC_PROTECTION_FAILED,
   STATE_SESSION_LOCK
  };


// LUMERA PRO - estados de engenharia fail-safe.
enum ENUM_PERSISTENCE_STATE
  {
   PERSIST_NONE = 0,
   PERSIST_OK,
   PERSIST_MISMATCH
  };

enum ENUM_RECOVERY_THESIS_STATE
  {
   RECOVERY_THESIS_VALID = 0,
   RECOVERY_THESIS_WARNING,
   RECOVERY_THESIS_INVALIDATED
  };


enum ENUM_NEWS_STATE
  {
   NEWS_CLEAR = 0,
   NEWS_BLOCKED,
   NEWS_UNAVAILABLE
  };

//+------------------------------------------------------------------+
//| LUMERA PRO - External News Intelligence                           |
//| News externa e' informacao/protecao. Nunca possui autoridade      |
//| isolada para criar uma ordem ou elevar o score estrategico.       |
//+------------------------------------------------------------------+
enum ENUM_EXTERNAL_NEWS_MODE
  {
   EXTERNAL_NEWS_OFF      = 0,
   EXTERNAL_NEWS_OPTIONAL = 1,
   EXTERNAL_NEWS_REQUIRED = 2
  };

enum ENUM_EXTERNAL_NEWS_STATE
  {
   EXT_NEWS_CLEAR = 0,
   EXT_NEWS_WATCH,
   EXT_NEWS_CAUTION,
   EXT_NEWS_DIRECTIONAL_WATCH,
   EXT_NEWS_BLOCK_LONG,
   EXT_NEWS_BLOCK_SHORT,
   EXT_NEWS_FULL_BLOCK,
   EXT_NEWS_SHOCK,
   EXT_NEWS_UNAVAILABLE,
   EXT_NEWS_STALE
  };

enum ENUM_EXTERNAL_NEWS_SOURCE_MODE
  {
   EXTERNAL_NEWS_SOURCE_NORMALIZED_ENDPOINT = 0,
   EXTERNAL_NEWS_SOURCE_DIRECT_PROVIDERS     = 1
  };

enum ENUM_NEWS_PROVIDER_KIND
  {
   NEWS_PROVIDER_NONE = 0,
   NEWS_PROVIDER_EXTERNAL_HTTP,
   NEWS_PROVIDER_DIRECT_MULTI,
   NEWS_PROVIDER_HISTORICAL_REPLAY
  };

enum ENUM_DIRECT_NEWS_PROVIDER_ID
  {
   DIRECT_NEWS_FED = 0,
   DIRECT_NEWS_BLS,
   DIRECT_NEWS_BEA,
   DIRECT_NEWS_GDELT,
   DIRECT_NEWS_BENZINGA,
   DIRECT_NEWS_TRADING_ECONOMICS,
   DIRECT_NEWS_FXSTREET,
   DIRECT_NEWS_KITCO,
   DIRECT_NEWS_PROVIDER_COUNT
  };

// Contrato tecnico INewsProvider.
// Live/Demo pode usar endpoint normalizado unico OU provedores diretos.
// Tester continua separado e somente e' validado por replay historico.
struct INewsProvider
  {
   ENUM_NEWS_PROVIDER_KIND kind;
   string                  name;
   bool                    available;
   datetime                lastHeartbeatUTC;
   datetime                lastSuccessfulUpdateUTC;
  };

struct DirectNewsProviderStatus
  {
   string   name;
   bool     enabled;
   bool     configured;
   bool     available;
   int      lastHttpStatus;
   datetime lastPollUTC;
   datetime lastSuccessfulUpdateUTC;
   datetime lastPublishedUTC;
   string   lastEventId;
   string   lastTitle;
   string   lastError;
  };

struct ExternalNewsSnapshot
  {
   bool                     valid;
   ENUM_EXTERNAL_NEWS_STATE state;
   datetime                 firstSeenUTC;
   datetime                 publishedUTC;
   datetime                 receivedUTC;
   datetime                 lastUpdateUTC;
   datetime                 lastHeartbeatUTC;
   datetime                 lastSuccessfulUpdateUTC;
   int                      dataAgeSeconds;
   string                   providerState;
   string                   eventId;
   string                   eventClusterId;
   string                   sourceClass;
   int                      sourcesCount;
   string                   affectedCurrencies;
   string                   affectedAssets;
   string                   category;
   int                      severity;
   double                   confidence;
   string                   directionalHypothesis;
   string                   potentialDirection;
   int                      impactTTL;
   bool                     nativeCalendarMatch;
   bool                     marketConfirmation;
   bool                     strategyConfirmation;
   string                   reason;
  };


enum ENUM_RECOVERY_RISK_CAP_MODE
  {
   RECOVERY_RISK_CAP_MONEY = 0,
   RECOVERY_RISK_CAP_EQUITY_PERCENT = 1
  };

// LUMERA PRO - unidade do trailing.
// PONTOS trata 100 pontos como a mesma coisa com 0.01 ou com 0.31 lote.
// DINHEIRO normaliza pelo volume aberto: e' o que voce realmente arrisca.
enum ENUM_TRAIL_UNIT
  {
   TRAIL_UNIT_POINTS = 0,   // pontos (v1.08)
   TRAIL_UNIT_MONEY  = 1    // moeda da conta
  };

enum ENUM_PANEL_THEME
  {
   PANEL_THEME_PDA      = 0,   // padrao oficial (PDA XAU) - verde lima
   PANEL_THEME_GRAPHITE = 1,   // cinza / preto
   PANEL_THEME_PRICE    = 2,   // laranja / vermelho
   PANEL_THEME_CYAN     = 3,   // ciano
   PANEL_THEME_CUSTOM   = 4    // usa InpCustomAccent
  };

input group "=== Identidade / Execucao ==="

input string   InpAllowedSymbol                  = "XAUUSD";       // Simbolo permitido
input bool     InpAllowBrokerSuffix              = true;           // Aceitar sufixo da corretora (XAUUSDm, .raw)
input ulong    InpMagicNumber                    = 25082601;       // Magic number (identifica as ordens deste EA)
input bool     InpAllowBuy                       = true;           // Permitir COMPRA
input bool     InpAllowSell                      = true;           // Permitir VENDA
input int      InpDeviationPoints                = 30;             // Desvio maximo aceito na execucao (pontos)
input int      InpOrderFailureCooldownSeconds    = 60;             // Pausa apos ordem rejeitada (segundos)

input group "=== Lote / Recovery ==="
input double   InpInitialLot                     = 0.01;           // Lote da PRIMEIRA entrada
input double   InpMultiplier                     = 2.0;            // Multiplicador do lote a cada recovery
input int      InpMaxRecoveryLevels              = 6;             // Maximo de recoveries (0 = martingale desligado)
input ENUM_RECOVERY_GRID_MODE InpRecoveryGridMode= RECOVERY_GRID_ATR; // Distancia do grid: fixa ou por ATR
input int      InpGridDistancePoints             = 200;            // Grid FIXO: distancia entre pernas (pontos)
input double   InpGridATRMultiplier              = 2.00;           // Grid ATR: multiplo do ATR
// LUMERA PRO - piso e teto do grid. Sem piso, o ATR baixo da madrugada faz o
// grid encolher justamente na faixa de liquidez fina; sem teto, um pico
// de ATR abre um grid que nunca e' alcancado.
input int      InpGridMinPoints                  = 300;            // Grid: minimo em pontos
input int      InpGridMaxPoints                  = 800;            // Grid: maximo em pontos
// GLOSSARIO (vale para os dois blocos de trailing abaixo)
//
//   POSICAO UNICA = so existe 1 operacao aberta (ainda sem recovery).
//   CESTO         = 2 ou mais operacoes abertas (ja entrou no grid).
//                   O volume e' maior, entao os valores tambem sao.
//
//   ATIVA   = lucro necessario para o trailing comecar a agir.
//   RECUO   = quanto o preco pode voltar do pico antes de fechar.
//   PASSO   = movimento minimo para reposicionar o SL (evita spam).
//====================================================================
input group "=== Chave: pontos ou dinheiro ==="
input ENUM_TRAIL_UNIT InpTrailUnit               = TRAIL_UNIT_MONEY; // Unidade do trailing (pontos OU dinheiro)

input group "=== Alvos ==="
input int      InpInitialTPPoints                = 150;  // Alvo da posicao unica (pontos)
input int      InpBasketTPPoints                 = 150;  // Alvo do cesto sobre o preco medio (pontos)
input bool     InpUseElasticTP                   = false; // TP elastico: empurra o alvo p/ frente (nunca e' atingido)

input group "=== Trailing em PONTOS (so se Unidade=pontos) ==="
input bool     InpUseDynamicTrailing             = true; // POSICAO UNICA: ligar trailing
input int      InpTrailingActivationPoints       = 100;  // POSICAO UNICA: ATIVA com lucro de (pontos)
input int      InpTrailingPoints                 = 80;   // POSICAO UNICA: RECUO permitido do pico (pontos)
input int      InpTrailingStepPoints             = 20;   // POSICAO UNICA: PASSO minimo do SL (pontos)

input bool     InpUseBasketDynamicTrailing       = true; // CESTO: ligar trailing
input int      InpBasketTrailActivationPoints    = 100;  // CESTO: ATIVA com lucro de (pontos)
input int      InpBasketTrailingPoints           = 70;   // CESTO: RECUO permitido do pico (pontos)
input int      InpBasketTrailingStepPoints       = 20;   // CESTO: PASSO minimo do SL (pontos)

input int      InpMinLockPoints                  = 30;   // Lucro MINIMO garantido apos ativar (pontos)

input group "=== Trailing em DINHEIRO (so se Unidade=moeda da conta) ==="
// A conversao usa o volume ABERTO no momento: conforme o cesto cresce, a
// distancia em pontos encolhe sozinha e o dinheiro em risco fica constante.
input double   InpTrailActivationMoney           = 3.00;  // POSICAO UNICA: ATIVA com lucro de ($)
input double   InpTrailDistanceMoney             = 1.50;  // POSICAO UNICA: RECUO permitido do pico ($)
input double   InpTrailStepMoney                 = 0.30;  // POSICAO UNICA: PASSO minimo do SL ($)

input double   InpBasketTrailActivationMoney     = 10.00; // CESTO: ATIVA com lucro de ($)
input double   InpBasketTrailDistanceMoney       = 5.00;  // CESTO: RECUO permitido do pico ($)
input double   InpBasketTrailStepMoney           = 0.50;  // CESTO: PASSO minimo do SL ($)

input double   InpMinLockMoney                   = 0.50;  // Lucro MINIMO garantido apos ativar ($)
input int      InpTrailMinDistancePoints         = 25;    // Piso: SL nunca mais perto que (pontos)
input double   InpEstimatedExitCostPerLotFallback = 0.00;   // Fallback explicito se nao houver comissao real para estimar saida


input group "=== Tendencia / ATR ==="
input ENUM_TREND_FILTER_MODE InpTrendFilterMode  = TREND_EMA200_HARD; // Filtro de tendencia EMA200
input int      InpTrendEMAPeriod                 = 200;            // Periodo da EMA de tendencia
input int      InpTrendConfirmBars               = 5;              // Velas de confirmacao (modo HARD)
input int      InpATRPeriod                      = 14;             // Periodo do ATR

input group "=== Liquidez ==="
input int      InpSwingDepth                     = 2;              // Profundidade do pivo (velas de cada lado)
input int      InpLiquidityLookback              = 180;            // Velas analisadas para achar liquidez
input int      InpExtremeLookbackFast            = 60;             // Extremo rapido (velas)
input int      InpExtremeLookbackSlow            = 120;            // Extremo lento (velas)
input double   InpEqualLiquidityATR              = 0.08;           // Tolerancia de topos/fundos iguais (x ATR)
input int      InpEqualLiquidityMinPoints        = 30;             // Tolerancia minima de topos/fundos iguais (pontos)
input double   InpSweepMinATR                    = 0.03;           // Penetracao MINIMA para valer sweep (x ATR)
input double   InpSweepMaxATR                    = 0.80;           // Penetracao MAXIMA para valer sweep (x ATR)
input double   InpLiquidityNearATR               = 0.10;           // Distancia p/ considerar proximo do nivel (x ATR)
input double   InpMinEntryLiquidityScore         = 40.0;           // Score MINIMO de liquidez para entrar (0-100)

input group "=== Candle Flow ==="
input int      InpFlowLookback                   = 3;              // Velas usadas no fluxo
input bool     InpUseTickVolume                  = true;           // Usar volume de ticks no score
input int      InpVolumeLookback                 = 20;             // Velas para a media de volume
input double   InpVolumeFullScoreRatio           = 1.20;           // Razao de volume para pontuar cheio
input double   InpMinFlowScore                   = 60.0;           // Score MINIMO de fluxo para entrar (0-100)
input double   InpFlowDominance                  = 10.0;           // Vantagem minima de um lado sobre o outro
input double   InpMinCombinedScore               = 65.0;           // Score COMBINADO minimo para entrar (0-100)

input group "=== Risco / Stop do Basket ==="
input ENUM_BASKET_STOP_MODE InpBasketStopMode    = BASKET_STOP_MONEY; // Como calcular o stop do cesto
input double   InpBasketStopPercent              = 7.50;           // Stop do cesto: % da equity
input double   InpBasketStopMoney                = 150.00;         // Stop do cesto: valor fixo ($)
input int      InpBasketStopPoints               = 300;            // Stop do cesto: pontos alem da pior entrada
input double   InpDailyLossLimitPct              = 5.0;           // Limite de perda do dia (% do saldo inicial)
input bool     InpDailyLossUseFloating           = false;          // Compatibilidade: ignorado; Daily Risk sempre inclui floating owned
input double   InpMinMarginLevelPct              = 500.0;          // Nivel de margem minimo para abrir (%)
input double   InpMaxBasketVolume                = 0.65;            // Volume maximo do cesto (0 = sem limite)
input double   InpMaxSpreadATRPercent            = 25.0;                // Spread maximo aceito (% do ATR)
// LUMERA PRO - espaco minimo ate o stop do cesto, medido em GRIDS.
// Uma perna nova so faz sentido se o preco ainda tiver espaco para
// percorrer pelo menos 1 grid antes do stop disparar. Sem isso a perna
// nao recupera nada: so aumenta a exposicao e acelera a batida.
input double   InpMinStopRoomGrids               = 1.0;                 // Espaco minimo ate o stop (em grids)
input double   InpMaxAccountFloatingLossPct      = 12.0;            // Piso de equity da CONTA (% | 0 = off)
input int      InpPostEmergencyCooldownSeconds   = 300;            // Pausa apos stop de emergencia (segundos)

// LUMERA PRO - quando o Basket Stop operacional estiver OFF, recoveries
// continuam obrigadas a possuir um orcamento quantitativo independente.
input ENUM_RECOVERY_RISK_CAP_MODE InpRecoveryRiskCapMode = RECOVERY_RISK_CAP_MONEY;
input double   InpRecoveryRiskCapMoney           = 150.00;         // Cap independente de recovery ($)
input double   InpRecoveryRiskCapPercent         = 7.50;           // Cap independente (% equity no fill L0)
input bool     InpRequireCatastrophicBrokerStop  = true;           // Exigir ultima barreira broker-side


input group "=== Sessao do Simbolo (v1.09) ==="
// Le as sessoes reais do simbolo na corretora via SymbolInfoSessionTrade.
// Nada de horario fixo no codigo: funciona em qualquer broker/fuso.
input bool     InpUseSessionFilter               = true;           // Ligar filtro de sessao da corretora
input int      InpBlockMinutesAfterOpen          = 15;             // Nao operar nos primeiros X min da sessao
input int      InpBlockMinutesBeforeClose        = 30;             // Nao operar nos ultimos X min da sessao
input bool     InpForceCloseBeforeSessionEnd     = false;          // Fechar o cesto antes do fim da sessao
input int      InpForceCloseMinutesBefore        = 5;              // Fechar o cesto X min antes do fim

input group "=== Janelas de mercado (GMT) - v1.10 ==="
// GMT e' o unico referencial estavel: o horario do servidor muda com o
// DST da corretora e o seu horario local muda com o seu fuso. O offset
// do servidor e' medido em tempo real por TimeTradeServer()-TimeGMT().
// Formato: "HH:MM-HH:MM,HH:MM-HH:MM"  (aceita janela cruzando meia-noite)
input bool     InpUseMarketWindowFilter          = false;          // Bloquear janelas de mercado (GMT)
input string   InpBlackoutWindowsGMT             = "06:00-09:00";  // Janelas GMT bloqueadas

input group "=== Meta Diaria ==="
input double   InpDailyProfitTarget              = 150.00;         // Meta de lucro do dia - para de operar ($)

input group "=== Noticias ==="
input bool     InpUseNewsFilter                  = true;           // Ligar filtro de noticias
input int      InpMinutesBeforeNews              = 30;             // Bloquear X min ANTES da noticia
input int      InpMinutesAfterNews               = 30;             // Bloquear X min DEPOIS da noticia
input ENUM_CALENDAR_EVENT_IMPORTANCE InpMinNewsImportance = CALENDAR_IMPORTANCE_HIGH; // Importancia minima da noticia
input bool     InpTesterAllowNewsBypass           = false;          // Tester: bypass EXPLICITO; false = fail-closed
input double   InpRecoveryShockATRMultiplier      = 2.50;           // Choque: range M1 atual / ATR14


input group "=== External News Intelligence ==="
// Duas arquiteturas Live/Demo:
// 1) NORMALIZED_ENDPOINT: endpoint unico que ja devolve state/severity/confidence.
// 2) DIRECT_PROVIDERS: LUMERA consulta feeds/APIs individualmente em round-robin.
// Em DIRECT_PROVIDERS, noticias brutas geram WATCH informacional; elas NAO ganham
// autoridade de BLOCK/SHOCK sem classificador normalizado validado.
input ENUM_EXTERNAL_NEWS_MODE InpExternalNewsMode  = EXTERNAL_NEWS_OPTIONAL; // REQUIRED = fail-closed se a camada externa ficar indisponivel
input ENUM_EXTERNAL_NEWS_SOURCE_MODE InpExternalNewsSourceMode = EXTERNAL_NEWS_SOURCE_DIRECT_PROVIDERS;
input string   InpExternalNewsEndpoint             = "";             // Somente modo NORMALIZED_ENDPOINT
input string   InpExternalNewsHeaders              = "";             // Somente modo NORMALIZED_ENDPOINT; nao entra em log/CSV/hash
input int      InpExternalNewsPollSeconds          = 15;             // Cadencia do endpoint normalizado
input int      InpExternalNewsStaleSeconds         = 120;            // Heartbeat agregado mais antigo => STALE
input int      InpExternalNewsTimeoutMs            = 2500;           // Timeout MAXIMO por WebRequest
input string   InpHistoricalNewsReplayFile         = "";             // Tester: CSV de replay; vazio => NOT_VALIDATED

input group "=== News Providers Diretos ==="
// Credenciais abaixo NUNCA sao gravadas em log/CSV/ConfigHash.
// O scheduler executa no maximo UM WebRequest por ciclo do Timer.
input bool     InpNewsUseFedMonetary               = true;           // FED oficial: press_monetary.xml
input bool     InpNewsUseBlsLatest                 = true;           // BLS oficial: bls_latest.rss
input bool     InpNewsUseBeaReleases               = true;           // BEA oficial: rss.xml
input bool     InpNewsUseGdelt                     = true;           // GDELT DOC API - sem chave
input bool     InpNewsUseKitco                     = true;           // Kitco: endpoint legado pode nao fornecer RSS estruturado
input bool     InpNewsUseBenzinga                  = false;          // Requer API key
input string   InpBenzingaApiKey                   = "";             // Segredo: nao compartilhar/logar
input bool     InpNewsUseTradingEconomics          = false;          // Requer API key
input string   InpTradingEconomicsApiKey           = "";             // Segredo: enviado em Authorization header
input bool     InpNewsUseFxStreet                  = false;          // Feed especifico para MetaTrader
input string   InpFxStreetClientKey                = "";             // Client Key FXStreet - segredo
input string   InpFxStreetItem                     = "englishnewscharts";
input int      InpDirectBreakingPollSeconds        = 15;             // GDELT/Benzinga/FXStreet/Kitco
input int      InpDirectOfficialPollSeconds        = 60;             // FED/BLS/BEA/TradingEconomics
input int      InpDirectWatchTTLSeconds            = 300;            // WATCH informacional; baseline de engenharia
input int      InpDirectMinHealthyProviders        = 2;              // REQUIRED: minimo de providers saudaveis

input group "=== Diagnostico / Painel ==="
input bool     InpVerboseLogs                    = true;           // Log detalhado
input bool     InpShowPanel                      = true;           // Mostrar painel
input int      InpPanelX                         = 12;             // Painel: posicao X
input int      InpPanelY                         = 14;             // Painel: posicao Y
input ENUM_PANEL_THEME InpPanelTheme             = PANEL_THEME_CYAN; // Painel: tema de cores
input color    InpCustomAccent                   = C'0,214,255';   // Painel: cor de destaque (so no tema CUSTOM)
input bool     InpPanelStartMinimized            = false;          // Painel: iniciar recolhido
input int      InpExportDays                     = 7;              // CSV: quantos dias exportar

input group "=== Telemetria LUMERA PRO ==="
// Familias append-only: RUN_CONFIG, MARKET_STATE, SIGNAL_FUNNEL, BASKET_STATE,
// RECOVERY_DECISIONS, NEWS_INTELLIGENCE, RISK_STATE, EXECUTION,
// POSITION_MANAGEMENT e BASKET_SUMMARY.
input bool     InpEnableCsvTelemetry             = true;           // Ligar telemetria CSV
input bool     InpCsvBarsEveryBar                = true;           // MARKET_STATE por vela fechada
input string   InpCsvFolder                      = "LUMERA_PRO";   // Subpasta em MQL5\\Files
input int      InpCsvLiveIntervalSec             = 10;             // Snapshot extra com basket aberto (0=off)
input bool     InpTelemetryRequiredForTrading    = false;          // Falha persistente bloqueia apenas NOVA exposicao
input int      InpTelemetryMaxFileMB             = 25;             // Rotacao PARTxxx; nunca sobrescreve parte antiga
input int      InpTelemetryFailureThreshold      = 3;              // Falhas consecutivas para estado ERROR


#define LUMPRO_MAX_LEGS 16
#define LUMPRO_STATE_SCHEMA 1130
#define LUMPRO_EA_VERSION "1.130"
#define LUMPRO_PRODUCT_NAME "LUMERA PRO"
#define LUMPRO_PRODUCT_TAGLINE "Intelligent Trading & Risk Protection"
#define LUMPRO_PRODUCT_VERSION "1.13"
#define LUMPRO_BUILD_ID "LUMPRO-1.13.0-20260914-RC6-NEWS-HARDENING"
#define LUMPRO_RELEASE_STATE "RC"
#define LUMPRO_SCHEMA_VERSION "3"

struct BasketLegRecord
  {
   int                level;
   ulong              ticket;
   long               positionId;
   ulong              dealTicket;
   ENUM_POSITION_TYPE direction;
   double             volume;
   double             fillPrice;
   datetime           fillTime;
  };

struct BasketContractSnapshot
  {
   bool               active;
   ulong              basketId;
   long               accountLogin;
   string             server;
   string             symbol;
   ulong              magic;
   string             eaVersion;
   string             configHash;
   ENUM_POSITION_TYPE initialDirection;
   double             initialFillPrice;
   datetime           initialFillTime;

   ENUM_RECOVERY_GRID_MODE gridMode;
   int                gridDistancePoints;
   double             gridATRMultiplier;
   int                gridMinPoints;
   int                gridMaxPoints;
   double             multiplier;
   int                maxRecoveryLevels;

   ENUM_BASKET_STOP_MODE basketStopMode;
   double             basketStopConfiguredValue;
   double             basketRiskBudgetMoney;
   ENUM_RECOVERY_RISK_CAP_MODE recoveryRiskCapMode;
   double             recoveryRiskCapMoney;
   double             recoveryRiskCapPercent;
   double             maxBasketVolume;
   double             minStopRoomGrids;
   double             minMarginLevelPct;
   double             maxSpreadATRPercent;
   bool               catastrophicRequired;

   int                initialTPPoints;
   int                basketTPPoints;
   bool               useElasticTP;
   ENUM_TRAIL_UNIT    trailUnit;
   bool               useDynamicTrailing;
   int                trailActivationPoints;
   int                trailingPoints;
   int                trailingStepPoints;
   bool               useBasketDynamicTrailing;
   int                basketTrailActivationPoints;
   int                basketTrailingPoints;
   int                basketTrailingStepPoints;
   int                minLockPoints;
   double             trailActivationMoney;
   double             trailDistanceMoney;
   double             trailStepMoney;
   double             basketTrailActivationMoney;
   double             basketTrailDistanceMoney;
   double             basketTrailStepMoney;
   double             minLockMoney;
   int                trailMinDistancePoints;

   int                deviationPoints;
   ENUM_ORDER_TYPE_FILLING fillingMode;
   bool               useNewsFilter;
   int                minutesBeforeNews;
   int                minutesAfterNews;
   ENUM_CALENDAR_EVENT_IMPORTANCE minNewsImportance;
   bool               useSessionFilter;
   int                blockMinutesAfterOpen;
   int                blockMinutesBeforeClose;
   bool               forceCloseBeforeSessionEnd;
   int                forceCloseMinutesBefore;
   bool               useMarketWindowFilter;
   string             blackoutWindowsGMT;
   bool               testerAllowNewsBypass;
   double             recoveryShockATRMultiplier;
   double             estimatedExitCostPerLotFallback;

   int                recoveryLevel;
   datetime           basketStart;
   datetime           lastRecovery;
   double             peakProfit;
   bool               singleTrailActive;
   bool               basketTrailActive;
   ENUM_RECOVERY_THESIS_STATE thesisState;
   int                thesisConfirmCount;
   double             catastrophicStopPrice;
   bool               catastrophicConfirmed;
   double             peakNetMoney;
   double             moneyFloor;
   double             lastCommittedMoneyPeak;
   bool               moneyTrailActive;
  };

struct BasketState
  {
   bool               active;
   ENUM_POSITION_TYPE direction;
   int                positions;
   int                recoveryLevel;
   double             totalVolume;
   double             averagePrice;
   double             worstEntry;
   double             lastExecutedLot;
   double             basketProfit;
   double             basketFloatingLoss;
   double             maxAdverseExcursion;
   double             maxFavorableExcursion;
   datetime           basketStart;
   datetime           lastRecovery;
   ulong              basketId;
  };

struct SignalContext
  {
   datetime signalBar;
   datetime activationBar;
   int      direction;
   double   liquidityLevel;
   double   liquidityScore;
   double   buyFlowScore;
   double   sellFlowScore;
   double   combinedScore;
   double   atr;
   double   spread;
   string   liquidityType;
  };

// LUMERA PRO - fotografia do mercado na vela fechada. Fonte unica para o
// painel e para a telemetria: sem isto os dois recalculavam separado e
// podiam divergir.
struct MarketSnapshot
  {
   bool     valid;
   datetime bar;
   double   atr,bid,ask,spreadPts,spreadAtrPct;
   double   ema,close1,distEmaPts;
   bool     trendBuy,trendSell;
   double   liqBuyScore,liqSellScore,liqBuyLevel,liqSellLevel;
   string   liqBuyType,liqSellType;
   double   flowBuy,flowSell;
   double   combBuy,combSell,combBest;
   double   volRatio;
   string   flowSide,trendLabel;
  };

struct LiquidityContext
  {
   bool   valid;
   double level;
   double score;
   string type;
  };

int       gHandleEMA = INVALID_HANDLE;
int       gHandleATR = INVALID_HANDLE;
double    gEMA[];
double    gATR[];
BasketState   gBasket;
SignalContext gLastSignal;
MarketSnapshot gSnap;
ENUM_EA_STATE gState = STATE_INIT;

datetime  gLastBarTime = 0;
datetime  gLastOrderFailureTime = 0;
string    gLastOrderFailurePrimaryReason = "";
datetime  gLastRecoveryBlockLogTime = 0;
datetime  gLastInconsistentLogTime = 0;
datetime  gLastTPFailLogTime = 0;
datetime  gLastNewsCheck = 0;
bool      gCachedNewsBlocked = false;
string    gCachedNewsName = "";
string    gCachedNewsCurrency = "";
datetime  gCachedNewsTime = 0;

bool      gRecoveryArmed = false;
datetime  gRecoveryArmedTime = 0;
double    gRecoveryArmedPrice = 0.0;

bool      gDailyTargetLock = false;
bool      gDailyRiskLock = false;
datetime  gCurrentDayStart = 0;
double    gDayStartBalance = 0.0;
string    gExitReasonHint = "";
datetime  gLastEmergencyExitTime = 0;

bool      gPrevBasketActive = false;
int       gPrevBasketPositions = 0;
double    gLastKnownBasketTP = 0.0;

bool      gSingleDynamicTrailActive = false;
bool      gBasketDynamicTrailActive = false;

// LUMERA PRO (B6) - guarda anti-duplicacao de ordem.
// O terminal pode nao ter registrado a posicao recem aberta quando
// RefreshBasketState() roda logo apos o envio. Sem esta guarda, worstEntry
// e recoveryLevel ficam defasados e o mesmo nivel de grid pode ser enviado
// duas vezes no tick seguinte.
int       gExpectedPositions = 0;
datetime  gOrderSentTime     = 0;

// LUMERA PRO - cache do resultado do dia (bruto ganho / bruto perdido / liquido)
double    gDayGrossWin   = 0.0;
double    gDayGrossLoss  = 0.0;
double    gDayNet        = 0.0;
int       gDayWins       = 0;
int       gDayLosses     = 0;
datetime  gDayStatsRefresh = 0;
double    gWeekProfit  = 0.0;
double    gMonthProfit = 0.0;
datetime  gPeriodRefresh = 0;

// LUMERA PRO - diagnostico da telemetria (aparece no painel)
long      gCsvRows        = 0;
int       gCsvErrors      = 0;
int       gCsvLastError   = 0;
datetime  gCsvLastErrLog  = 0;
datetime  gCsvLastLive    = 0;
string    gCsvBtnFeedback = "";
datetime  gCsvBtnUntil    = 0;
double    gDayWorstMAE     = 0.0;   // pior excursao adversa fechada no dia

// LUMERA PRO - controles manuais do painel (padrao PDA)
bool      gUserEntryPause        = false;
bool      gUserCloseConfirmArmed = false;
datetime  gUserCloseConfirmUntil = 0;

ENUM_ORDER_TYPE_FILLING gFillingMode = ORDER_FILLING_IOC;

// LUMERA PRO - autoridade congelada do basket e estado persistente.
BasketContractSnapshot gContract;
BasketLegRecord        gLegs[LUMPRO_MAX_LEGS];
int                    gLegCount=0;
ENUM_PERSISTENCE_STATE gPersistenceState=PERSIST_NONE;
bool                   gBasketMixedDirection=false;
bool                   gCatastrophicProtectionFailed=false;
bool                   gEmergencyExitPending=false;
string                 gCurrentConfigHash="";
double                 gDailyEffectivePnL=0.0;
double                 gProjectedMarginLevel=0.0;
double                 gProjectedExposure=0.0;
double                 gPeakNetMoney=0.0;
double                 gMoneyFloor=0.0;
double                 gLastCommittedMoneyPeak=0.0;
bool                   gMoneyTrailActive=false;
double                 gLastNetMoneyPnL=0.0;
double                 gLastEstimatedExitCost=0.0;
string                 gLastExitCostSource="NONE";

string                 gLastPrimaryBlockReason="";
ENUM_NEWS_STATE        gNewsState=NEWS_CLEAR;
datetime               gLastThesisEvalBar=0;

// LUMERA PRO - identidade de runtime / telemetria causal
string                 gRunID="";
string                 gAccountHash="";
ulong                  gTelemetrySequence=0;
ulong                  gSignalCounter=0;
ulong                  gDecisionCounter=0;
ulong                  gIntentCounter=0;
ulong                  gEventCounter=0;
string                 gCurrentSignalID="";
string                 gCurrentDecisionID="";
string                 gCurrentIntentID="";
string                 gCurrentEventID="";
bool                   gTelemetryHealthy=true;
int                    gTelemetryConsecutiveErrors=0;
string                 gTelemetryLastError="";
string                 gCurrentCsvPart="PART001";
datetime               gLastTelemetryHealthProbe=0;

// LUMERA PRO - External News Intelligence
INewsProvider          gExternalProvider;
ExternalNewsSnapshot   gExternalNews;
datetime               gLastExternalNewsPollUTC=0;
string                 gExternalNewsParity="NOT_VALIDATED";
string                 gExternalNewsProtection="NOT_REPLAYED";
ENUM_EXTERNAL_NEWS_STATE gLastExternalNewsStateLogged=EXT_NEWS_UNAVAILABLE;
string                 gLastExternalEventLogged="";
string                 gRecoveryDecisionID="";

// Provedores diretos: estado isolado por fonte. O agregado gExternalNews
// nunca usa uma falha individual como se fosse uma noticia.
DirectNewsProviderStatus gDirectNews[DIRECT_NEWS_PROVIDER_COUNT];
int                    gDirectRoundRobin=0;
// Evento ativo: somente manchete com PublishedUTC valido e dentro do TTL.
datetime               gDirectLastEventUTC=0;
string                 gDirectLastEventProvider="";
string                 gDirectLastEventTitle="";
// Ultima manchete recebida: apenas observabilidade do painel, pode ser antiga.
datetime               gDirectLastHeadlinePublishedUTC=0;
datetime               gDirectLastHeadlineReceivedUTC=0;
string                 gDirectLastHeadlineProvider="";
string                 gDirectLastHeadlineTitle="";

// Pesquisa causal por basket / telemetria agregada
int                    gBasketNewsEvents=0;
int                    gBasketNewsBlocks=0;
int                    gBasketThesisBlocks=0;
int                    gBasketRiskBlocks=0;
double                 gStageMAE[LUMPRO_MAX_LEGS];
double                 gStageMFE[LUMPRO_MAX_LEGS];
bool                   gResearchRestored=false;
ENUM_NEWS_STATE        gLastNativeNewsStateLogged=NEWS_UNAVAILABLE;
datetime               gLastNativeNewsEventLogged=0;


// Execucao aceita pelo servidor, mas ainda sem pos-condicao comprovada.
bool          gExecutionPending=false;
bool          gPendingInitial=false;
int           gPendingDirection=0;
int           gPendingPositionsBefore=0;
double        gPendingRequestedVolume=0.0;
datetime      gPendingSentTime=0;
ulong         gPendingDealTicket=0;
SignalContext gPendingSignal;
string        gPendingIntentID="";
string        gPendingRequestID="";
double        gPendingRequestedPrice=0.0;
double        gPendingRequestedSL=0.0;
double        gPendingRequestedTP=0.0;
uint          gPendingTradeRetcode=0;
bool          gPendingOrderCheckBool=false;
uint          gPendingOrderCheckRetcode=0;
string        gPendingOrderCheckComment="";

// Ultimo OrderCheck, usado para telemetria EXECUTION sem alterar a autoridade do preflight.
bool          gLastOrderCheckBool=false;
uint          gLastOrderCheckRetcode=0;
string        gLastOrderCheckComment="";


string    PFX = "LUMPRO_PANEL_";

// LUMERA PRO - estado do painel (recolhido / expandido)
bool      gPanelMinimized   = false;
bool      gPanelForceRedraw = false;

// LUMERA PRO - motor de diagnostico do painel (o que esta acontecendo / aguardando)
string    gSetupHead   = "INICIANDO";
string    gSetupDetail = "";
int       gSetupLevel  = 0;   // 0=neutro  1=aguardando  2=bloqueado  3=pronto/ativo

//--- geometria do painel (a soma dos blocos tem que bater com PANEL_H_FULL)
#define PANEL_W       500
#define PANEL_H_FULL  634
#define PANEL_H_MIN   96
#define CLOCK_Y_FULL  578
#define CLOCK_Y_MIN   70

//--- paleta do painel (preenchida por ApplyPanelTheme no OnInit)
color gcBg, gcCard, gcCardAlt, gcLine, gcTxt, gcMuted, gcUp, gcDown, gcWarn, gcAccent, gcAccentDk;
#define FONT_UI       "Segoe UI"
#define FONT_UI_B     "Segoe UI Semibold"
#define FONT_MONO     "Consolas"

//+------------------------------------------------------------------+
//| PROTOTIPOS - bloco unico, antes de qualquer definicao.            |
//| CORRECAO A1: na v1.07 LogEvent() era chamado antes de existir.    |
//+------------------------------------------------------------------+
bool     IsAllowedSymbol();
bool     IsNewBar();
bool     RefreshIndicators(int needBars=220);
void     ResetSignal(SignalContext &s);
void     ResetBasketStruct(BasketState &b);
void     RefreshBasketState();
void     HandleBasketTransition();
void     UpdateDailyState();
datetime DayStart(datetime t);
double   GetProfitFrom(datetime from,datetime to);
void     GetDayPnLBreakdown(datetime from,datetime to,double &grossWin,double &grossLoss,double &net,int &wins,int &losses);
void     RefreshDayStats(bool force=false);
void     RefreshPeriodStats(bool force=false);
double   GetTodayProfit();
double   GetMonthProfit();
double   GetDailyLossLimitMoney();
string   GetLatestOwnExitReason();
bool     IsNewsBlocked(string &name,string &currency,datetime &when);
bool     CheckCurrencyNews(const string currency,const datetime now,string &event_name,datetime &event_time);
bool     IsSpreadAllowed(double atr,double &spreadPoints,double &spreadAtrPct);
bool     IsTrendAllowed(int direction);
void     EvaluateLiquidity(int direction,double atr,LiquidityContext &out);
bool     IsConfirmedSwingLow(int shift,int depth);
bool     IsConfirmedSwingHigh(int shift,int depth);
void     ConsiderLiquidityCandidate(int direction,double level,double baseScore,string type,double atr,LiquidityContext &best);
double   FindEqualLiquidityLevel(int direction,double atr);
double   FindExtremeLevel(int direction,int lookback);
void     CalculateFlowScores(double &buyScore,double &sellScore,bool logResult=true);
double   BodyScore(int direction,int shift);
double   CloseLocationScore(int direction,int shift);
double   WickScore(int direction,int shift);
double   PersistenceScore(int direction,int lookback);
double   MicrostructureScore(int direction);
double   VolumeScore();
bool     BuildInitialSignal(SignalContext &sig);
bool     CanOpenNewBasket(const SignalContext &sig,string &reason);
bool     CanAttemptRecovery(int direction,double atr,string &reason);
bool     SendInitialOrder(const SignalContext &sig);
bool     SendRecoveryOrder(int direction,double atr);
bool     PreflightOrder(ENUM_ORDER_TYPE type,double volume,double price,string &reason,double &projectedMarginLevel);
bool     TradeRetcodeSuccess(uint retcode);
ENUM_ORDER_TYPE_FILLING GetFillingMode();
double   NormalizeVolume(double lot);
double   ProjectedWorstCaseVolume();
void     ManageOpenBasketTick();
void     ArmRecoveryIfDistanceReached(double atr);
double   GetRecoveryDistancePrice(double atr);
void     UpdateBasketTP();
void     UpdateStaticBasketTP();
void     DoSinglePositionTrailing();
void     DoLegacySinglePositionTrailing();
void     DoBasketPositionTrailing();
bool     AdjustProtectionPrices(int direction,double &sl,double &tp);
double   ApplyMinLock(int direction,double desiredSL,double reference,double point,int lockPoints);
bool     SafePositionModify(ulong ticket,double sl,double tp,string scope);
string   ProfitRunnerPanelText();
void     EmergencyRiskCheck();
string   BasketStopModeToString();
string   BasketStopPanelText();
double   BasketStopMoneyValue();
void     CloseAllBasketPositions(string reason);
void     LogEvent(string event,string extra="");
string   StateToString(ENUM_EA_STATE state);
void     UpdateState();
void     CreatePanel();
void     DeletePanel();
void     UpdatePanel();
void     PanelRect(string name,int x,int y,int w,int h,color bg,color border);
void     PanelText(string name,string text,int x,int y,int size,color clr,string font,ENUM_ANCHOR_POINT anchor);
void     PanelBar(string name,int x,int y,int w,int h,double pct,color fill,color track);
void     PanelButton(string name,string text,int x,int y,int w,int h,int size,color txtClr,color bdClr,color bgClr);
void     TogglePanelMinimized();
void     ApplyPanelTheme();
void     UpdateClock();
int      ServerLocalDeltaMinutes();
string   DeltaHoursText(int deltaMin);
string   DayRolloverLocalText(int deltaMin);
void     PanelRow(string id,string caption,string value,int x,int y,int wRight,color valueClr);
void     PanelSection(string id,string txt,int x,int y);
string   PanelExternalNewsPt();
string   PanelExternalNewsSummaryPt();
string   PanelNativeNewsPt();
string   PanelRecoveryThesisPt();
string   PanelPersistencePt();
string   PanelCatastrophicPt();
string   PanelRecoveryPermissionPt();
color    PanelPLColor(double v);
color    PanelLevelColor(int level);
void     BuildSetupDiagnosis(double bf,double sf,LiquidityContext &bl,LiquidityContext &sl);
void     GetActivityStatus(string &head,string &det,int &level);
string   PtsText(double pts);
string   MoneyText(double v);
bool     IsEmergencyCooldownActive();
bool     IsAwaitingOrderConfirmation(string &reason);
bool     GetSessionBounds(bool &inSession,int &minsFromOpen,int &minsToClose);
bool     IsSessionWindowAllowed(string &reason);
bool     HasStopRoomForNextLeg(double atr,double newVolume,double &pointsToStop,double &gridPoints);
bool     IsMarketWindowAllowed(string &reason);
int      ServerGmtOffsetMinutes();
void     ClearCaches();
bool     ExportDealsCsv(string &outPath,int &rows);
datetime WeekStart(datetime t);
double   GetWeekProfit();
void     CaptureMarketSnapshot();
string   CsvFile(string kind);
bool     CsvWrite(string kind,string header,string line);
void     CsvBarRow(string decisao,string motivo);
void     CsvEventRow(string evento,string detalhe,double preco,double volume,string extra);
bool     CsvEventRow2(string evento,string detalhe);
void     CsvBasketRow(string reason,double realized,long durationSec,int prevPositions);
string   CsvNum(double v,int dig);
string   CsvSanitize(string t);
string   CsvErrText(int code);
double   MoneyToPoints(double money);
double   MoneyPerPoint();

// LUMERA PRO - contrato/persistencia/reconciliacao/confirmacao.
void     ResetContract(BasketContractSnapshot &c);
string   BuildCurrentConfigHash();
uint     Fnv1a32(const string s);
string   StateFileName();
bool     PersistBasketState(string reason);
bool     LoadPersistedBasketState();
void     ClearPersistedBasketState(string reason);
bool     ReconcileBasketStateAfterRestart();
void     CaptureOpenLegs();
bool     FreezeBasketContractFromConfirmedL0(ulong dealTicket,ulong positionTicket,double fillPrice,double fillVolume);
bool     ConfirmTradeFill(ulong dealTicket,int direction,double requestedVolume,ulong &positionTicket,double &fillPrice,double &fillVolume,long &positionId);
void     MarkExecutionPending(bool initial,int direction,int positionsBefore,double requestedVolume,ulong dealTicket,const SignalContext &sig);
void     ResolvePendingExecution();
bool     SafePositionClose(ulong ticket,string reason);
double   GetOwnFloatingPnL();
double   EffectiveBasketRiskBudgetMoney();
bool     ProjectedRiskHardGate(int direction,double newVolume,double price,double atr,string &reason,double &projectedLoss,double &projectedMargin,double &projectedMarginLevel);
bool     ApplyCatastrophicBrokerProtection(string cause);
double   ComputeCatastrophicStopPrice();
int      CfgMaxRecoveryLevels();
double   CfgMultiplier();
double   CfgMaxBasketVolume();
double   CfgMinStopRoomGrids();
ENUM_RECOVERY_GRID_MODE CfgGridMode();
int      CfgGridDistancePoints();
double   CfgGridATRMultiplier();
int      CfgGridMinPoints();
int      CfgGridMaxPoints();
ENUM_BASKET_STOP_MODE CfgBasketStopMode();
int      CfgInitialTPPoints();
int      CfgBasketTPPoints();
bool     CfgUseElasticTP();
ENUM_TRAIL_UNIT CfgTrailUnit();
ENUM_NEWS_STATE GetNewsState(string &name,string &currency,datetime &when);
bool     IsRecoveryShockBlocked(double atr,string &reason);
void     EvaluateRecoveryThesisOnClosedBar();
string   RecoveryThesisToString(ENUM_RECOVERY_THESIS_STATE s);
double   BasketEntryCostsRealized();
double   EstimateExitCost(string &source);
double   NetMoneyPnL();
void     DoTrueMoneyTrailing(bool basketMode);

// LUMERA PRO - identidade, News Intelligence e telemetria
datetime LUMPRO_NowUTC();
string   LUMPRO_AccountHash();
string   LUMPRO_NewId(string prefix,ulong &counter);
void     LUMPRO_InitializeRuntimeIdentity();
bool     LUMPRO_HasOwnedExposure();
void     LUMPRO_CleanupLegacyGlobalsIfSafe();

void     LUMPRO_ResetExternalNews();
string   LUMPRO_ExternalNewsStateText(ENUM_EXTERNAL_NEWS_STATE s);
ENUM_EXTERNAL_NEWS_STATE LUMPRO_ParseExternalNewsState(string s);
string   LUMPRO_PayloadValue(string payload,string key);
bool     LUMPRO_UpdateExternalNewsFromPayload(string payload,string providerName,datetime nowUtc);
bool     LUMPRO_UpdateLiveExternalNews(datetime nowUtc);
void     LUMPRO_InitDirectNewsProviders();
bool     LUMPRO_UpdateDirectExternalNews(datetime nowUtc);
bool     LUMPRO_PollOneDirectProvider(datetime nowUtc);
bool     LUMPRO_PollDirectProvider(int providerId,datetime nowUtc);
bool     LUMPRO_HttpGet(string url,string headers,int timeoutMs,string &body,int &httpStatus,string &errorText);
bool     LUMPRO_ExtractLatestRssTitle(string xml,string &title,string &eventId,datetime &publishedUTC);
bool     LUMPRO_ParsePublishedUtc(string raw,datetime &publishedUTC);
bool     LUMPRO_ExtractXmlTagValue(string xml,int startPos,string openTag,string closeTag,string &value);
bool     LUMPRO_JsonStringValue(string json,string key,string &value,int startPos=0);
bool     LUMPRO_JsonNumberValue(string json,string key,string &value,int startPos=0);
string   LUMPRO_JsonUnescape(string s);
string   LUMPRO_XmlUnescape(string s);
string   LUMPRO_DirectProviderName(int providerId);
bool     LUMPRO_DirectProviderEnabled(int providerId);
bool     LUMPRO_DirectProviderConfigured(int providerId);
int      LUMPRO_DirectProviderInterval(int providerId);
void     LUMPRO_RecomputeDirectNewsAggregate(datetime nowUtc);
void     LUMPRO_RecordDirectHeadline(int providerId,string eventId,string title,string sourceClass,datetime publishedUTC,datetime nowUtc);
bool     LUMPRO_DirectProviderIsHealthy(int providerId,datetime nowUtc);
string   LUMPRO_DirectProviderStatusShort(int providerId,datetime nowUtc);
string   LUMPRO_DirectProvidersPanelLine();
void     LUMPRO_WriteDirectProviderDiagnostic(int providerId,string trigger,string detail,datetime nowUtc);
int      LUMPRO_DirectHealthyCount(datetime nowUtc,int &configuredCount,int &enabledCount);
string   LUMPRO_DirectProviderHealthText();
bool     LUMPRO_UpdateHistoricalNewsReplay(datetime nowUtc);
void     LUMPRO_RefreshExternalNewsStaleness(datetime nowUtc);
void     LUMPRO_UpdateExternalNewsScheduler();
bool     LUMPRO_ExternalNewsAllowsDirection(int direction,string &reason);
void     LUMPRO_UpdateNewsMarketConfirmation();
string   LUMPRO_L0PermissionText();
string   LUMPRO_RecoveryPermissionNewsText();

string   LUMPRO_CommonTelemetryHeader();
string   LUMPRO_CommonTelemetryPrefix(string signalId="",string decisionId="",string intentId="",string eventId="");
string   LUMPRO_CsvEscape(string s);
string   LUMPRO_TelemetryFamilyForLegacyKind(string kind);
string   LUMPRO_TelemetryFilePath(string family,int part);
bool     LUMPRO_TelemetryWriteRaw(string family,string payloadHeader,string payload,bool critical=false);
bool     LUMPRO_TelemetryTradeAllowed(string &reason);
void     LUMPRO_WriteRunConfig();
void     LUMPRO_WriteSignalFunnel(const SignalContext &sig,bool hasSignal,string finalDecision,string primaryReason);
void     LUMPRO_WriteBasketState(string trigger);
void     LUMPRO_WriteRecoveryDecision(string decision,string primaryReason,string secondaryFlags,int requestedLevel,double requestedLot,double requiredDistance);
void     LUMPRO_WriteNewsIntelligence(string trigger);
void     LUMPRO_WriteRiskState(string trigger);
void     LUMPRO_WriteExecution(string requestId,string intentId,string action,double requestedVolume,double requestedPrice,double requestedSL,double requestedTP,bool orderCheckBool,uint orderCheckRetcode,string orderCheckComment,bool orderSendBool,uint tradeRetcode,string tradeComment,double executedPrice,double executedVolume,ulong dealId,long positionId,double slippagePoints,double slippageMoney,string finalState);
void     LUMPRO_WritePositionManagement(string action,string scope,ulong ticket,double requestedSL,double requestedTP,uint retcode,string finalState,string detail);
void     LUMPRO_WriteBasketSummary(string reason,double realized,long durationSec,int prevPositions);
string   LUMPRO_EffectiveInputsSnapshot();
string   LUMPRO_NativeNewsStateText();





//+------------------------------------------------------------------+
//| LUMERA PRO - Runtime identity                                     |
//+------------------------------------------------------------------+
datetime LUMPRO_NowUTC()
  {
   datetime srv=TimeTradeServer();
   if(srv<=0) srv=TimeCurrent();
   if(srv<=0) return TimeGMT();
   int off=ServerGmtOffsetMinutes();
   return srv-off*60;
  }

string LUMPRO_AccountHash()
  {
   string raw=StringFormat("%I64d|%s",
                           AccountInfoInteger(ACCOUNT_LOGIN),
                           AccountInfoString(ACCOUNT_SERVER));
   return StringFormat("%08X",Fnv1a32(raw));
  }

string LUMPRO_NewId(string prefix,ulong &counter)
  {
   counter++;
   return prefix+"_"+gRunID+"_"+StringFormat("%I64u",counter);
  }

bool LUMPRO_HasOwnedExposure()
  {
   for(int i=0;i<PositionsTotal();i++)
     {
      string sym=PositionGetSymbol(i);
      if(sym=="") continue;
      if((ulong)PositionGetInteger(POSITION_MAGIC)==InpMagicNumber)
         return true;
     }
   return false;
  }

void LUMPRO_CleanupLegacyGlobalsIfSafe()
  {
   if(LUMPRO_HasOwnedExposure())
     {
      Print(LUMPRO_PRODUCT_NAME,
            " | EVENT=LEGACY_NAMESPACE_CLEANUP_SKIPPED | Reason=OWNED_EXPOSURE_PRESENT");
      return;
     }

   // Prefixo antigo e' construido por codigo ASCII para que a identidade
   // anterior nao continue existindo como namespace/string ativa no fonte.
   string legacyPrefix=StringFormat("%c%c%c_",76,70,82);
   int removed=0;
   for(int i=GlobalVariablesTotal()-1;i>=0;i--)
     {
      string n=GlobalVariableName(i);
      if(StringFind(n,legacyPrefix)==0)
        {
         if(GlobalVariableDel(n)) removed++;
        }
     }

   Print(LUMPRO_PRODUCT_NAME,
         " | EVENT=LEGACY_NAMESPACE_CLEANUP | RemovedGlobalVariables=",
         removed,
         " | HistoricalCsvPreserved=true");
  }

void LUMPRO_InitializeRuntimeIdentity()
  {
   gAccountHash=LUMPRO_AccountHash();
   datetime nowUtc=LUMPRO_NowUTC();
   string seed=StringFormat("%I64d|%I64u|%s|%s|%I64u",
                            (long)nowUtc,
                            GetTickCount64(),
                            gAccountHash,
                            _Symbol,
                            InpMagicNumber);
   gRunID=StringFormat("RUN_%I64d_%08X",(long)nowUtc,Fnv1a32(seed));
   gTelemetrySequence=0;
   gSignalCounter=0;
   gDecisionCounter=0;
   gIntentCounter=0;
   gEventCounter=0;
   gCurrentSignalID="";
   gCurrentDecisionID="";
   gCurrentIntentID="";
   gCurrentEventID="";
   gRecoveryDecisionID="";
   gTelemetryHealthy=true;
   gTelemetryConsecutiveErrors=0;
   gTelemetryLastError="";
   gCurrentCsvPart="PART001";
   gResearchRestored=false;
   LUMPRO_ResetExternalNews();
   gExternalProvider.kind=NEWS_PROVIDER_NONE;
   gExternalProvider.name="NONE";
   gExternalProvider.available=false;
   gExternalProvider.lastHeartbeatUTC=0;
   gExternalProvider.lastSuccessfulUpdateUTC=0;
  }

//+------------------------------------------------------------------+
//| LUMERA PRO - External News Intelligence                           |
//+------------------------------------------------------------------+
void LUMPRO_ResetExternalNews()
  {
   ZeroMemory(gExternalNews);
   gExternalNews.valid=false;
   gExternalNews.state=(InpExternalNewsMode==EXTERNAL_NEWS_OFF ? EXT_NEWS_CLEAR : EXT_NEWS_UNAVAILABLE);
   gExternalNews.providerState=(InpExternalNewsMode==EXTERNAL_NEWS_OFF ? "DISABLED" : "UNAVAILABLE");
   gExternalNews.sourceClass="UNCONFIRMED";
   gExternalNews.directionalHypothesis="NONE";
   gExternalNews.potentialDirection="NONE";
   gExternalNews.reason=(InpExternalNewsMode==EXTERNAL_NEWS_OFF ? "MODE_OFF" : "NOT_UPDATED");
   gExternalNewsParity="NOT_VALIDATED";
   gExternalNewsProtection="NOT_REPLAYED";
   gDirectLastEventUTC=0;
   gDirectLastEventProvider="";
   gDirectLastEventTitle="";
   gDirectLastHeadlinePublishedUTC=0;
   gDirectLastHeadlineReceivedUTC=0;
   gDirectLastHeadlineProvider="";
   gDirectLastHeadlineTitle="";
   gDirectRoundRobin=0;
   LUMPRO_InitDirectNewsProviders();
  }

string LUMPRO_DirectProviderName(int providerId)
  {
   switch(providerId)
     {
      case DIRECT_NEWS_FED:               return "FED";
      case DIRECT_NEWS_BLS:               return "BLS";
      case DIRECT_NEWS_BEA:               return "BEA";
      case DIRECT_NEWS_GDELT:             return "GDELT";
      case DIRECT_NEWS_BENZINGA:          return "BENZINGA";
      case DIRECT_NEWS_TRADING_ECONOMICS: return "TRADING_ECONOMICS";
      case DIRECT_NEWS_FXSTREET:          return "FXSTREET";
      case DIRECT_NEWS_KITCO:             return "KITCO";
     }
   return "UNKNOWN";
  }

bool LUMPRO_DirectProviderEnabled(int providerId)
  {
   switch(providerId)
     {
      case DIRECT_NEWS_FED:               return InpNewsUseFedMonetary;
      case DIRECT_NEWS_BLS:               return InpNewsUseBlsLatest;
      case DIRECT_NEWS_BEA:               return InpNewsUseBeaReleases;
      case DIRECT_NEWS_GDELT:             return InpNewsUseGdelt;
      case DIRECT_NEWS_BENZINGA:          return InpNewsUseBenzinga;
      case DIRECT_NEWS_TRADING_ECONOMICS: return InpNewsUseTradingEconomics;
      case DIRECT_NEWS_FXSTREET:          return InpNewsUseFxStreet;
      case DIRECT_NEWS_KITCO:             return InpNewsUseKitco;
     }
   return false;
  }

bool LUMPRO_DirectProviderConfigured(int providerId)
  {
   if(!LUMPRO_DirectProviderEnabled(providerId)) return false;
   if(providerId==DIRECT_NEWS_BENZINGA)
      return (StringLen(InpBenzingaApiKey)>0);
   if(providerId==DIRECT_NEWS_TRADING_ECONOMICS)
      return (StringLen(InpTradingEconomicsApiKey)>0);
   if(providerId==DIRECT_NEWS_FXSTREET)
      return (StringLen(InpFxStreetClientKey)>0 && StringLen(InpFxStreetItem)>0);
   return true;
  }

int LUMPRO_DirectProviderInterval(int providerId)
  {
   int fast=(InpDirectBreakingPollSeconds<5 ? 5 : InpDirectBreakingPollSeconds);
   int slow=(InpDirectOfficialPollSeconds<15 ? 15 : InpDirectOfficialPollSeconds);
   if(providerId==DIRECT_NEWS_GDELT ||
      providerId==DIRECT_NEWS_BENZINGA ||
      providerId==DIRECT_NEWS_FXSTREET ||
      providerId==DIRECT_NEWS_KITCO)
      return fast;
   return slow;
  }

void LUMPRO_InitDirectNewsProviders()
  {
   for(int i=0;i<DIRECT_NEWS_PROVIDER_COUNT;i++)
     {
      ZeroMemory(gDirectNews[i]);
      gDirectNews[i].name=LUMPRO_DirectProviderName(i);
      gDirectNews[i].enabled=LUMPRO_DirectProviderEnabled(i);
      gDirectNews[i].configured=LUMPRO_DirectProviderConfigured(i);
      gDirectNews[i].available=false;
      gDirectNews[i].lastHttpStatus=0;
      gDirectNews[i].lastPollUTC=0;
      gDirectNews[i].lastSuccessfulUpdateUTC=0;
      gDirectNews[i].lastPublishedUTC=0;
      gDirectNews[i].lastEventId="";
      gDirectNews[i].lastTitle="";
      gDirectNews[i].lastError=(gDirectNews[i].enabled && !gDirectNews[i].configured ? "CREDENTIAL_NOT_CONFIGURED" : "");
     }
  }

string LUMPRO_JsonUnescape(string s)
  {
   StringReplace(s,"\\n"," ");
   StringReplace(s,"\\r"," ");
   StringReplace(s,"\\t"," ");
   StringReplace(s,"\\\"","\"");
   StringReplace(s,"\\/","/");
   StringReplace(s,"\\\\","\\");
   return s;
  }

string LUMPRO_XmlUnescape(string s)
  {
   StringReplace(s,"<![CDATA[","");
   StringReplace(s,"]]>", "");
   StringReplace(s,"&quot;","\"");
   StringReplace(s,"&#39;","'");
   StringReplace(s,"&apos;","'");
   StringReplace(s,"&lt;","<");
   StringReplace(s,"&gt;",">");
   StringReplace(s,"&amp;","&");
   StringTrimLeft(s);
   StringTrimRight(s);
   return s;
  }

bool LUMPRO_JsonStringValue(string json,string key,string &value,int startPos)
  {
   value="";
   string needle="\""+key+"\"";
   int p=StringFind(json,needle,startPos);
   if(p<0) return false;
   p=StringFind(json,":",p+StringLen(needle));
   if(p<0) return false;
   p++;
   int n=StringLen(json);
   while(p<n)
     {
      ushort c=StringGetCharacter(json,p);
      if(c!=' ' && c!='\t' && c!='\r' && c!='\n') break;
      p++;
     }
   if(p>=n) return false;
   if(StringGetCharacter(json,p)!='\"') return false;
   p++;
   string out="";
   bool esc=false;
   for(int i=p;i<n;i++)
     {
      ushort c=StringGetCharacter(json,i);
      if(esc)
        {
         if(c=='n' || c=='r' || c=='t') out+=" ";
         else out+=StringSubstr(json,i,1);
         esc=false;
         continue;
        }
      if(c=='\\')
        {
         esc=true;
         continue;
        }
      if(c=='\"')
        {
         value=LUMPRO_JsonUnescape(out);
         return true;
        }
      out+=StringSubstr(json,i,1);
     }
   return false;
  }

bool LUMPRO_JsonNumberValue(string json,string key,string &value,int startPos)
  {
   value="";
   string needle="\""+key+"\"";
   int p=StringFind(json,needle,startPos);
   if(p<0) return false;
   p=StringFind(json,":",p+StringLen(needle));
   if(p<0) return false;
   p++;
   int n=StringLen(json);
   while(p<n)
     {
      ushort c=StringGetCharacter(json,p);
      if(c!=' ' && c!='\t' && c!='\r' && c!='\n') break;
      p++;
     }
   int b=p;
   while(p<n)
     {
      ushort c=StringGetCharacter(json,p);
      if(c==',' || c=='}' || c==']' || c=='\r' || c=='\n') break;
      p++;
     }
   if(p<=b) return false;
   value=StringSubstr(json,b,p-b);
   StringTrimLeft(value);
   StringTrimRight(value);
   if(StringLen(value)>=2 && StringGetCharacter(value,0)=='\"' && StringGetCharacter(value,StringLen(value)-1)=='\"')
      value=StringSubstr(value,1,StringLen(value)-2);
   return (value!="");
  }

int LUMPRO_MonthNumber(string s)
  {
   StringToUpper(s);
   if(s=="JAN") return 1;
   if(s=="FEB") return 2;
   if(s=="MAR") return 3;
   if(s=="APR") return 4;
   if(s=="MAY") return 5;
   if(s=="JUN") return 6;
   if(s=="JUL") return 7;
   if(s=="AUG") return 8;
   if(s=="SEP") return 9;
   if(s=="OCT") return 10;
   if(s=="NOV") return 11;
   if(s=="DEC") return 12;
   return 0;
  }

bool LUMPRO_ParseClock(string s,int &hh,int &mm,int &ss)
  {
   hh=0; mm=0; ss=0;
   string p[];
   int n=StringSplit(s,':',p);
   if(n<2) return false;
   hh=(int)StringToInteger(p[0]);
   mm=(int)StringToInteger(p[1]);
   if(n>=3)
     {
      string sec=p[2];
      int dot=StringFind(sec,".");
      if(dot>=0) sec=StringSubstr(sec,0,dot);
      ss=(int)StringToInteger(sec);
     }
   return (hh>=0 && hh<=23 && mm>=0 && mm<=59 && ss>=0 && ss<=60);
  }

bool LUMPRO_ParseZoneOffsetSeconds(string z,int &offsetSeconds)
  {
   offsetSeconds=0;
   StringTrimLeft(z); StringTrimRight(z); StringToUpper(z);
   if(z=="" || z=="Z" || z=="UTC" || z=="GMT") return true;
   if(z=="EST") { offsetSeconds=-5*3600; return true; }
   if(z=="EDT") { offsetSeconds=-4*3600; return true; }
   if(z=="CST") { offsetSeconds=-6*3600; return true; }
   if(z=="CDT") { offsetSeconds=-5*3600; return true; }
   if(z=="MST") { offsetSeconds=-7*3600; return true; }
   if(z=="MDT") { offsetSeconds=-6*3600; return true; }
   if(z=="PST") { offsetSeconds=-8*3600; return true; }
   if(z=="PDT") { offsetSeconds=-7*3600; return true; }

   if(StringLen(z)>=5 && (StringGetCharacter(z,0)=='+' || StringGetCharacter(z,0)=='-'))
     {
      int sign=(StringGetCharacter(z,0)=='-' ? -1 : 1);
      string t=StringSubstr(z,1);
      StringReplace(t,":","");
      if(StringLen(t)<4) return false;
      int zh=(int)StringToInteger(StringSubstr(t,0,2));
      int zm=(int)StringToInteger(StringSubstr(t,2,2));
      if(zh>23 || zm>59) return false;
      offsetSeconds=sign*(zh*3600+zm*60);
      return true;
     }
   return false;
  }

bool LUMPRO_ParsePublishedUtc(string raw,datetime &publishedUTC)
  {
   publishedUTC=0;
   string s=LUMPRO_XmlUnescape(raw);
   StringTrimLeft(s); StringTrimRight(s);
   if(s=="") return false;

   if(StringLen(s)>=19 &&
      StringGetCharacter(s,4)=='-' &&
      StringGetCharacter(s,7)=='-')
     {
      int year=(int)StringToInteger(StringSubstr(s,0,4));
      int mon =(int)StringToInteger(StringSubstr(s,5,2));
      int day =(int)StringToInteger(StringSubstr(s,8,2));
      int hh=0,mm=0,ss=0;
      if(!LUMPRO_ParseClock(StringSubstr(s,11,8),hh,mm,ss)) return false;

      int zoneOffset=0;
      bool zoneKnown=false;
      int zp=StringFind(s,"Z",19);
      if(zp>=0) { zoneOffset=0; zoneKnown=true; }
      int plus=StringFind(s,"+",19);
      int minus=StringFind(s,"-",19);
      int op=(plus>=0 ? plus : minus);
      if(op>=0)
        {
         string zone=StringSubstr(s,op);
         zoneKnown=LUMPRO_ParseZoneOffsetSeconds(zone,zoneOffset);
        }
      if(!zoneKnown) return false;

      MqlDateTime dt; ZeroMemory(dt);
      dt.year=year; dt.mon=mon; dt.day=day; dt.hour=hh; dt.min=mm; dt.sec=ss;
      datetime localStamp=StructToTime(dt);
      if(localStamp<=0) return false;
      publishedUTC=localStamp-zoneOffset;
      return (publishedUTC>0);
     }

   if(StringLen(s)>=16 && StringGetCharacter(s,8)=='T')
     {
      string d=StringSubstr(s,0,8);
      string tm=StringSubstr(s,9,6);
      if((int)StringToInteger(d)>0)
        {
         MqlDateTime dt; ZeroMemory(dt);
         dt.year=(int)StringToInteger(StringSubstr(d,0,4));
         dt.mon =(int)StringToInteger(StringSubstr(d,4,2));
         dt.day =(int)StringToInteger(StringSubstr(d,6,2));
         dt.hour=(int)StringToInteger(StringSubstr(tm,0,2));
         dt.min =(int)StringToInteger(StringSubstr(tm,2,2));
         dt.sec =(int)StringToInteger(StringSubstr(tm,4,2));
         datetime t=StructToTime(dt);
         if(t>0) { publishedUTC=t; return true; }
        }
     }

   string r=s;
   StringReplace(r,","," ");
   while(StringFind(r,"  ")>=0) StringReplace(r,"  "," ");
   string a[];
   int n=StringSplit(r,' ',a);
   int mi=-1,mon=0;
   for(int i=0;i<n;i++)
     {
      int mn=LUMPRO_MonthNumber(a[i]);
      if(mn>0) { mi=i; mon=mn; break; }
     }
   if(mi>=1 && mi+2<n)
     {
      int day=(int)StringToInteger(a[mi-1]);
      int year=(int)StringToInteger(a[mi+1]);
      int hh=0,mm=0,ss=0;
      if(!LUMPRO_ParseClock(a[mi+2],hh,mm,ss)) return false;
      int zoneOffset=0;
      if(mi+3>=n || !LUMPRO_ParseZoneOffsetSeconds(a[mi+3],zoneOffset))
         return false;

      MqlDateTime dt; ZeroMemory(dt);
      dt.year=year; dt.mon=mon; dt.day=day; dt.hour=hh; dt.min=mm; dt.sec=ss;
      datetime localStamp=StructToTime(dt);
      if(localStamp<=0) return false;
      publishedUTC=localStamp-zoneOffset;
      return (publishedUTC>0);
     }

   return false;
  }

bool LUMPRO_ExtractXmlTagValue(string xml,int startPos,string openTag,string closeTag,string &value)
  {
   value="";
   int p=StringFind(xml,openTag,startPos);
   if(p<0) return false;
   p=StringFind(xml,">",p);
   if(p<0) return false;
   p++;
   int e=StringFind(xml,closeTag,p);
   if(e<=p) return false;
   value=LUMPRO_XmlUnescape(StringSubstr(xml,p,e-p));
   return (value!="");
  }

bool LUMPRO_ExtractLatestRssTitle(string xml,string &title,string &eventId,datetime &publishedUTC)
  {
   title="";
   eventId="";
   publishedUTC=0;
   int container=StringFind(xml,"<item");
   if(container<0) container=StringFind(xml,"<entry");
   if(container<0) return false;

   int tp=StringFind(xml,"<title",container);
   if(tp<0) return false;
   tp=StringFind(xml,">",tp);
   if(tp<0) return false;
   tp++;
   int te=StringFind(xml,"</title>",tp);
   if(te<0) return false;
   title=LUMPRO_XmlUnescape(StringSubstr(xml,tp,te-tp));
   if(title=="") return false;

   int gp=StringFind(xml,"<guid",container);
   string gclose="</guid>";
   if(gp<0) { gp=StringFind(xml,"<id",container); gclose="</id>"; }
   if(gp>=0)
     {
      gp=StringFind(xml,">",gp);
      if(gp>=0)
        {
         gp++;
         int ge=StringFind(xml,gclose,gp);
         if(ge>gp) eventId=LUMPRO_XmlUnescape(StringSubstr(xml,gp,ge-gp));
        }
     }

   string rawDate="";
   if(!LUMPRO_ExtractXmlTagValue(xml,container,"<pubDate","</pubDate>",rawDate))
      if(!LUMPRO_ExtractXmlTagValue(xml,container,"<published","</published>",rawDate))
         if(!LUMPRO_ExtractXmlTagValue(xml,container,"<updated","</updated>",rawDate))
            LUMPRO_ExtractXmlTagValue(xml,container,"<dc:date","</dc:date>",rawDate);
   if(rawDate!="") LUMPRO_ParsePublishedUtc(rawDate,publishedUTC);

   if(eventId=="") eventId=StringFormat("RSS_%08X",Fnv1a32(title));
   return true;
  }

bool LUMPRO_HttpGet(string url,string headers,int timeoutMs,string &body,int &httpStatus,string &errorText)
  {
   body="";
   errorText="";
   httpStatus=0;
   char data[];
   char result[];
   string responseHeaders="";
   string h=headers;
   if(StringFind(h,"Accept:")<0) h+="Accept: application/json, application/rss+xml, application/xml, text/xml, text/html\r\n";
   if(StringFind(h,"User-Agent:")<0) h+="User-Agent: LUMERA-PRO-MT5/1.13\r\n";

   int timeout=(timeoutMs<500 ? 500 : timeoutMs);
   ResetLastError();
   int http=WebRequest("GET",url,h,timeout,data,result,responseHeaders);
   httpStatus=http;
   if(http<200 || http>=300)
     {
      errorText="HTTP_"+IntegerToString(http)+"_ERR_"+IntegerToString(GetLastError());
      return false;
     }

   body=CharArrayToString(result,0,-1,CP_UTF8);
   if(StringLen(body)<=0)
     {
      errorText="EMPTY_RESPONSE";
      return false;
     }
   return true;
  }

void LUMPRO_RecordDirectHeadline(int providerId,string eventId,string title,string sourceClass,datetime publishedUTC,datetime nowUtc)
  {
   if(providerId<0 || providerId>=DIRECT_NEWS_PROVIDER_COUNT) return;
   if(title=="") return;

   string provider=LUMPRO_DirectProviderName(providerId);
   if(eventId=="") eventId=provider+"_"+StringFormat("%08X",Fnv1a32(title));
   else eventId=provider+"_"+eventId;

   if(gDirectNews[providerId].lastEventId==eventId) return;

   gDirectNews[providerId].lastEventId=eventId;
   gDirectNews[providerId].lastTitle=title;
   gDirectNews[providerId].lastPublishedUTC=publishedUTC;

   gDirectLastHeadlinePublishedUTC=publishedUTC;
   gDirectLastHeadlineReceivedUTC=nowUtc;
   gDirectLastHeadlineProvider=provider;
   gDirectLastHeadlineTitle=title;

   int watchTtl=(InpDirectWatchTTLSeconds<30 ? 30 : InpDirectWatchTTLSeconds);
   bool timestampKnown=(publishedUTC>0);
   int publishedAge=(timestampKnown ? (int)(nowUtc-publishedUTC) : 2147483647);
   bool notFromFuture=(timestampKnown && publishedUTC<=nowUtc+300);
   bool fresh=(timestampKnown && notFromFuture && publishedAge>=0 && publishedAge<=watchTtl);

   if(fresh && (gDirectLastEventUTC<=0 || publishedUTC>=gDirectLastEventUTC))
     {
      gDirectLastEventUTC=publishedUTC;
      gDirectLastEventProvider=provider;
      gDirectLastEventTitle=title;
     }

   ExternalNewsSnapshot prev=gExternalNews;
   gExternalNews.valid=true;
   gExternalNews.state=(fresh ? EXT_NEWS_WATCH : EXT_NEWS_CLEAR);
   gExternalNews.firstSeenUTC=nowUtc;
   gExternalNews.publishedUTC=publishedUTC;
   gExternalNews.receivedUTC=nowUtc;
   gExternalNews.lastUpdateUTC=nowUtc;
   gExternalNews.lastHeartbeatUTC=nowUtc;
   gExternalNews.lastSuccessfulUpdateUTC=nowUtc;
   gExternalNews.dataAgeSeconds=0;
   gExternalNews.providerState="DIRECT_ACTIVE";
   gExternalNews.eventId=eventId;
   gExternalNews.eventClusterId=eventId;
   gExternalNews.sourceClass=sourceClass;
   gExternalNews.sourcesCount=1;
   gExternalNews.affectedCurrencies="USD";
   gExternalNews.affectedAssets=_Symbol;
   gExternalNews.category="DIRECT_HEADLINE";
   gExternalNews.severity=0;
   gExternalNews.confidence=0.0;
   gExternalNews.directionalHypothesis="NONE";
   gExternalNews.potentialDirection="NONE";
   gExternalNews.impactTTL=watchTtl;
   gExternalNews.nativeCalendarMatch=false;

   if(fresh)
      gExternalNews.reason="DIRECT_FEED_WATCH_ONLY_CLASSIFIER_NOT_VALIDATED | Provider="+provider+
                           " | PublishedUTC="+TimeToString(publishedUTC,TIME_DATE|TIME_SECONDS)+
                           " | Title="+title;
   else if(!timestampKnown)
      gExternalNews.reason="DIRECT_HEADLINE_TIMESTAMP_UNKNOWN_NO_WATCH | Provider="+provider+" | Title="+title;
   else
      gExternalNews.reason="DIRECT_HEADLINE_OLD_NO_WATCH | Provider="+provider+
                           " | AgeSec="+IntegerToString(publishedAge<0?0:publishedAge)+
                           " | Title="+title;

   LUMPRO_UpdateNewsMarketConfirmation();
   if(prev.eventId!=gExternalNews.eventId || prev.state!=gExternalNews.state)
      LUMPRO_WriteNewsIntelligence(fresh ? "DIRECT_HEADLINE_FRESH" : "DIRECT_HEADLINE_INFORMATIONAL");
  }

bool LUMPRO_DirectProviderIsHealthy(int providerId,datetime nowUtc)
  {
   if(providerId<0 || providerId>=DIRECT_NEWS_PROVIDER_COUNT) return false;
   if(!LUMPRO_DirectProviderEnabled(providerId)) return false;
   if(!LUMPRO_DirectProviderConfigured(providerId)) return false;
   int ttl=InpExternalNewsStaleSeconds;
   int providerTtl=LUMPRO_DirectProviderInterval(providerId)*3;
   if(ttl<providerTtl) ttl=providerTtl;
   return (gDirectNews[providerId].available &&
           gDirectNews[providerId].lastSuccessfulUpdateUTC>0 &&
           (nowUtc-gDirectNews[providerId].lastSuccessfulUpdateUTC)<=ttl);
  }

string LUMPRO_DirectProviderStatusShort(int providerId,datetime nowUtc)
  {
   if(providerId<0 || providerId>=DIRECT_NEWS_PROVIDER_COUNT) return "ERR";
   if(!LUMPRO_DirectProviderEnabled(providerId)) return "OFF";
   if(!LUMPRO_DirectProviderConfigured(providerId)) return "N/C";
   if(LUMPRO_DirectProviderIsHealthy(providerId,nowUtc)) return "OK";
   string u=gDirectNews[providerId].lastError; StringToUpper(u);
   if(StringFind(u,"PARSE")>=0 || StringFind(u,"STRUCTURED")>=0) return "PARSE";
   if(StringFind(u,"TIMEOUT")>=0) return "T/O";
   if(StringFind(u,"HTTP_403")>=0) return "H403";
   if(StringFind(u,"HTTP_429")>=0) return "H429";
   if(StringFind(u,"HTTP_")>=0) return "HTTP";
   if(gDirectNews[providerId].lastSuccessfulUpdateUTC>0) return "STALE";
   if(gDirectNews[providerId].lastPollUTC<=0) return "AGD";
   return "ERRO";
  }

string LUMPRO_DirectProvidersPanelLine()
  {
   datetime nowUtc=LUMPRO_NowUTC();
   return "FED "+LUMPRO_DirectProviderStatusShort(DIRECT_NEWS_FED,nowUtc)+
          " | BLS "+LUMPRO_DirectProviderStatusShort(DIRECT_NEWS_BLS,nowUtc)+
          " | BEA "+LUMPRO_DirectProviderStatusShort(DIRECT_NEWS_BEA,nowUtc)+
          " | GDL "+LUMPRO_DirectProviderStatusShort(DIRECT_NEWS_GDELT,nowUtc)+
          " | KIT "+LUMPRO_DirectProviderStatusShort(DIRECT_NEWS_KITCO,nowUtc);
  }

int LUMPRO_DirectHealthyCount(datetime nowUtc,int &configuredCount,int &enabledCount)
  {
   configuredCount=0;
   enabledCount=0;
   int healthy=0;
   for(int i=0;i<DIRECT_NEWS_PROVIDER_COUNT;i++)
     {
      gDirectNews[i].enabled=LUMPRO_DirectProviderEnabled(i);
      gDirectNews[i].configured=LUMPRO_DirectProviderConfigured(i);
      if(!gDirectNews[i].enabled) continue;
      enabledCount++;
      if(!gDirectNews[i].configured) continue;
      configuredCount++;

      if(LUMPRO_DirectProviderIsHealthy(i,nowUtc))
         healthy++;
     }
   return healthy;
  }

string LUMPRO_DirectProviderHealthText()
  {
   int cfg=0,en=0;
   int healthy=LUMPRO_DirectHealthyCount(LUMPRO_NowUTC(),cfg,en);
   if(en<=0) return "0/0";
   return IntegerToString(healthy)+"/"+IntegerToString(cfg);
  }

void LUMPRO_RecomputeDirectNewsAggregate(datetime nowUtc)
  {
   int cfg=0,en=0;
   int healthy=LUMPRO_DirectHealthyCount(nowUtc,cfg,en);
   datetime maxSuccess=0;
   for(int i=0;i<DIRECT_NEWS_PROVIDER_COUNT;i++)
     {
      if(gDirectNews[i].lastSuccessfulUpdateUTC>maxSuccess)
         maxSuccess=gDirectNews[i].lastSuccessfulUpdateUTC;
     }

   gExternalProvider.kind=NEWS_PROVIDER_DIRECT_MULTI;
   gExternalProvider.name="DIRECT_MULTI";
   gExternalProvider.available=(healthy>0);
   gExternalProvider.lastSuccessfulUpdateUTC=maxSuccess;
   gExternalProvider.lastHeartbeatUTC=maxSuccess;

   gExternalNews.lastSuccessfulUpdateUTC=maxSuccess;
   gExternalNews.lastHeartbeatUTC=maxSuccess;
   gExternalNews.dataAgeSeconds=(maxSuccess>0 ? (int)MathMax(0.0,(double)(nowUtc-maxSuccess)) : 0);

   if(cfg<=0)
     {
      gExternalNews.valid=false;
      gExternalNews.state=EXT_NEWS_UNAVAILABLE;
      gExternalNews.providerState="DIRECT_NOT_CONFIGURED";
      gExternalNews.reason="NO_DIRECT_PROVIDER_CONFIGURED";
      return;
     }

   int required=(InpDirectMinHealthyProviders<1 ? 1 : InpDirectMinHealthyProviders);
   if(required>cfg) required=cfg;

   if(healthy<=0)
     {
      bool hadSuccess=(maxSuccess>0);
      gExternalNews.valid=false;
      gExternalNews.state=(hadSuccess ? EXT_NEWS_STALE : EXT_NEWS_UNAVAILABLE);
      gExternalNews.providerState=(hadSuccess ? "DIRECT_STALE" : "DIRECT_UNAVAILABLE");
      gExternalNews.reason=(hadSuccess ? "ALL_DIRECT_PROVIDERS_STALE" : "NO_DIRECT_PROVIDER_HEALTHY");
      return;
     }

   if(InpExternalNewsMode==EXTERNAL_NEWS_REQUIRED && healthy<required)
     {
      gExternalNews.valid=false;
      gExternalNews.state=EXT_NEWS_UNAVAILABLE;
      gExternalNews.providerState="DIRECT_DEGRADED_"+IntegerToString(healthy)+"_OF_"+IntegerToString(cfg);
      gExternalNews.reason="DIRECT_PROVIDER_QUORUM_NOT_MET";
      return;
     }

   int watchTtl=(InpDirectWatchTTLSeconds<30 ? 30 : InpDirectWatchTTLSeconds);
   bool activeWatch=(gDirectLastEventUTC>0 &&
                     gDirectLastEventUTC<=nowUtc+300 &&
                     (nowUtc-gDirectLastEventUTC)>=0 &&
                     (nowUtc-gDirectLastEventUTC)<=watchTtl);
   if(!activeWatch && gDirectLastEventUTC>0 && (nowUtc-gDirectLastEventUTC)>watchTtl)
     {
      gDirectLastEventUTC=0;
      gDirectLastEventProvider="";
      gDirectLastEventTitle="";
     }

   gExternalNews.valid=true;
   gExternalNews.providerState=(healthy==cfg ?
                                "DIRECT_ACTIVE_"+IntegerToString(healthy)+"_OF_"+IntegerToString(cfg) :
                                "DIRECT_DEGRADED_"+IntegerToString(healthy)+"_OF_"+IntegerToString(cfg));

   if(activeWatch)
     {
      gExternalNews.state=EXT_NEWS_WATCH;
      gExternalNews.reason="DIRECT_FEED_WATCH_ONLY_CLASSIFIER_NOT_VALIDATED | Provider="+gDirectLastEventProvider+
                           " | Title="+gDirectLastEventTitle;
      gExternalNews.impactTTL=watchTtl;
      return;
     }

   gExternalNews.state=EXT_NEWS_CLEAR;
   gExternalNews.severity=0;
   gExternalNews.confidence=0.0;
   gExternalNews.directionalHypothesis="NONE";
   gExternalNews.potentialDirection="NONE";
   gExternalNews.marketConfirmation=false;
   gExternalNews.strategyConfirmation=false;
   gExternalNews.reason=(healthy==cfg ? "DIRECT_FEEDS_HEALTHY_NO_ACTIVE_EVENT" : "DIRECT_FEEDS_DEGRADED_NO_ACTIVE_EVENT");
  }

bool LUMPRO_PollDirectProvider(int providerId,datetime nowUtc)
  {
   if(providerId<0 || providerId>=DIRECT_NEWS_PROVIDER_COUNT) return false;
   DirectNewsProviderStatus st=gDirectNews[providerId];
   bool wasAvailable=st.available;
   string previousError=st.lastError;
   st.enabled=LUMPRO_DirectProviderEnabled(providerId);
   st.configured=LUMPRO_DirectProviderConfigured(providerId);
   st.lastPollUTC=nowUtc;
   st.lastError="";

   if(!st.enabled)
     {
      gDirectNews[providerId]=st;
      return false;
     }

   if(!st.configured)
     {
      st.available=false;
      st.lastError="CREDENTIAL_NOT_CONFIGURED";
      gDirectNews[providerId]=st;
      return false;
     }

   string url="";
   string headers="";
   string sourceClass="TRUSTED_SECONDARY";

   switch(providerId)
     {
      case DIRECT_NEWS_FED:
         url="https://www.federalreserve.gov/feeds/press_monetary.xml";
         sourceClass="OFFICIAL";
         headers="Accept: application/rss+xml, application/xml, text/xml\r\n";
         break;
      case DIRECT_NEWS_BLS:
         url="https://www.bls.gov/feed/bls_latest.rss";
         sourceClass="OFFICIAL";
         headers="Accept: application/rss+xml, application/xml, text/xml\r\n";
         break;
      case DIRECT_NEWS_BEA:
         url="https://apps.bea.gov/rss/rss.xml";
         sourceClass="OFFICIAL";
         headers="Accept: application/rss+xml, application/xml, text/xml\r\n";
         break;
      case DIRECT_NEWS_GDELT:
         url="https://api.gdeltproject.org/api/v2/doc/doc?query=(gold%20OR%20XAUUSD%20OR%20%22Federal%20Reserve%22%20OR%20inflation%20OR%20%22interest%20rates%22%20OR%20war%20OR%20sanctions%20OR%20oil)&mode=artlist&maxrecords=10&format=jsonfeed&timespan=15min&sort=datedesc";
         sourceClass="TRUSTED_SECONDARY";
         headers="Accept: application/json\r\n";
         break;
      case DIRECT_NEWS_BENZINGA:
         url="https://api.benzinga.com/api/v2/news?pageSize=10&displayOutput=headline&importance=high&publishedSince="+
             StringFormat("%I64d",(long)nowUtc-300)+
             "&topics=gold,Federal%20Reserve,interest%20rates,inflation,war,sanctions,oil&sort=created:desc";
         sourceClass="PRIMARY_TRUSTED";
         headers="Authorization: token "+InpBenzingaApiKey+"\r\nAccept: application/json\r\n";
         break;
      case DIRECT_NEWS_TRADING_ECONOMICS:
         url="https://api.tradingeconomics.com/news/country/united%20states?f=json";
         sourceClass="PRIMARY_TRUSTED";
         headers="Authorization: "+InpTradingEconomicsApiKey+"\r\nAccept: application/json\r\n";
         break;
      case DIRECT_NEWS_FXSTREET:
         url="https://subscriptions.fxstreet.com/json/news.aspx?c="+InpFxStreetClientKey+"&i="+InpFxStreetItem;
         sourceClass="PRIMARY_TRUSTED";
         headers="Accept: application/json\r\n";
         break;
      case DIRECT_NEWS_KITCO:
         url="https://www.kitco.com/news/category/news/rss";
         sourceClass="TRUSTED_SECONDARY";
         headers="Accept: application/rss+xml, application/xml, text/xml, text/html\r\n";
         break;
      default:
         st.available=false;
         st.lastError="UNSUPPORTED_PROVIDER";
         gDirectNews[providerId]=st;
         return false;
     }

   string body="",err="";
   int http=0;
   bool ok=LUMPRO_HttpGet(url,headers,InpExternalNewsTimeoutMs,body,http,err);
   st.lastHttpStatus=http;
   if(!ok)
     {
      st.available=false;
      st.lastError=err;
      gDirectNews[providerId]=st;
      if(wasAvailable || previousError!=err)
        {
         LogEvent("NEWS_PROVIDER_ERROR","Provider="+st.name+" | HTTP="+IntegerToString(http)+" | Error="+err);
         LUMPRO_WriteDirectProviderDiagnostic(providerId,"DIRECT_PROVIDER_ERROR",err,nowUtc);
        }
      return false;
     }

   string title="",eventId="";
   datetime publishedUTC=0;
   bool parsed=false;
   if(providerId==DIRECT_NEWS_FED ||
      providerId==DIRECT_NEWS_BLS ||
      providerId==DIRECT_NEWS_BEA ||
      providerId==DIRECT_NEWS_KITCO)
     {
      parsed=LUMPRO_ExtractLatestRssTitle(body,title,eventId,publishedUTC);
     }
   else if(providerId==DIRECT_NEWS_FXSTREET)
     {
      parsed=LUMPRO_JsonStringValue(body,"Title",title,0);
      if(!parsed) parsed=LUMPRO_JsonStringValue(body,"title",title,0);
      if(!parsed) parsed=LUMPRO_JsonStringValue(body,"Headline",title,0);
      if(!parsed) parsed=LUMPRO_JsonStringValue(body,"headline",title,0);

      if(!LUMPRO_JsonStringValue(body,"Id",eventId,0) &&
         !LUMPRO_JsonStringValue(body,"id",eventId,0) &&
         !LUMPRO_JsonStringValue(body,"NewsId",eventId,0) &&
         !LUMPRO_JsonStringValue(body,"newsId",eventId,0))
        {
         string n="";
         if(LUMPRO_JsonNumberValue(body,"Id",n,0) ||
            LUMPRO_JsonNumberValue(body,"id",n,0) ||
            LUMPRO_JsonNumberValue(body,"NewsId",n,0) ||
            LUMPRO_JsonNumberValue(body,"newsId",n,0)) eventId=n;
        }
     }
   else
     {
      int jsonStart=0;
      if(providerId==DIRECT_NEWS_GDELT)
        {
         int itemsPos=StringFind(body,"\"items\"");
         if(itemsPos>=0) jsonStart=itemsPos;
        }

      parsed=LUMPRO_JsonStringValue(body,"title",title,jsonStart);
      if(!parsed) parsed=LUMPRO_JsonStringValue(body,"Title",title,jsonStart);
      if(!parsed) parsed=LUMPRO_JsonStringValue(body,"headline",title,jsonStart);
      if(!parsed) parsed=LUMPRO_JsonStringValue(body,"Headline",title,jsonStart);

      if(!LUMPRO_JsonStringValue(body,"id",eventId,jsonStart) &&
         !LUMPRO_JsonStringValue(body,"Id",eventId,jsonStart) &&
         !LUMPRO_JsonStringValue(body,"ID",eventId,jsonStart))
        {
         string n="";
         if(LUMPRO_JsonNumberValue(body,"id",n,jsonStart) ||
            LUMPRO_JsonNumberValue(body,"Id",n,jsonStart) ||
            LUMPRO_JsonNumberValue(body,"ID",n,jsonStart)) eventId=n;
        }

      if(eventId=="" && providerId==DIRECT_NEWS_GDELT)
         LUMPRO_JsonStringValue(body,"url",eventId,jsonStart);

      string rawPublished="";
      if(!LUMPRO_JsonStringValue(body,"date_published",rawPublished,jsonStart))
         if(!LUMPRO_JsonStringValue(body,"published",rawPublished,jsonStart))
            if(!LUMPRO_JsonStringValue(body,"published_at",rawPublished,jsonStart))
               if(!LUMPRO_JsonStringValue(body,"created_at",rawPublished,jsonStart))
                  if(!LUMPRO_JsonStringValue(body,"PublicationDate",rawPublished,jsonStart))
                     LUMPRO_JsonStringValue(body,"date",rawPublished,jsonStart);
      if(rawPublished!="") LUMPRO_ParsePublishedUtc(rawPublished,publishedUTC);

      if(publishedUTC<=0)
        {
         string epoch="";
         if(LUMPRO_JsonNumberValue(body,"created",epoch,jsonStart) ||
            LUMPRO_JsonNumberValue(body,"published",epoch,jsonStart) ||
            LUMPRO_JsonNumberValue(body,"timestamp",epoch,jsonStart))
           {
            long ep=(long)StringToInteger(epoch);
            if(ep>1000000000) publishedUTC=(datetime)ep;
           }
        }
     }

   if(providerId==DIRECT_NEWS_KITCO && parsed==false &&
      (StringFind(body,"<html")>=0 || StringFind(body,"<!DOCTYPE html")>=0))
     {
      st.available=false;
      st.lastError="KITCO_STRUCTURED_FEED_UNAVAILABLE";
      gDirectNews[providerId]=st;
      if(wasAvailable || previousError!=st.lastError)
        {
         LogEvent("NEWS_PROVIDER_ERROR","Provider="+st.name+" | HTTP="+IntegerToString(http)+" | Error="+st.lastError);
         LUMPRO_WriteDirectProviderDiagnostic(providerId,"DIRECT_PROVIDER_ERROR",st.lastError,nowUtc);
        }
      return false;
     }

   if(!parsed || title=="")
     {
      st.available=false;
      st.lastError="PAYLOAD_PARSE_FAILED";
      gDirectNews[providerId]=st;
      if(wasAvailable || previousError!="PAYLOAD_PARSE_FAILED")
        {
         LogEvent("NEWS_PROVIDER_ERROR","Provider="+st.name+" | HTTP="+IntegerToString(http)+" | Error=PAYLOAD_PARSE_FAILED");
         LUMPRO_WriteDirectProviderDiagnostic(providerId,"DIRECT_PROVIDER_ERROR","PAYLOAD_PARSE_FAILED",nowUtc);
        }
      return false;
     }

   if(eventId=="") eventId=StringFormat("%08X",Fnv1a32(title));
   st.available=true;
   st.lastSuccessfulUpdateUTC=nowUtc;
   st.lastPublishedUTC=publishedUTC;
   st.lastError="";
   gDirectNews[providerId]=st;
   if(!wasAvailable || previousError!="")
     {
      LogEvent("NEWS_PROVIDER_RECOVERED","Provider="+st.name+" | HTTP="+IntegerToString(http));
      LUMPRO_WriteDirectProviderDiagnostic(providerId,"DIRECT_PROVIDER_RECOVERED","HTTP_"+IntegerToString(http),nowUtc);
     }

   LUMPRO_RecordDirectHeadline(providerId,eventId,title,sourceClass,publishedUTC,nowUtc);
   return true;
  }

bool LUMPRO_PollOneDirectProvider(datetime nowUtc)
  {
   for(int k=0;k<DIRECT_NEWS_PROVIDER_COUNT;k++)
     {
      int idx=(gDirectRoundRobin+k)%DIRECT_NEWS_PROVIDER_COUNT;
      if(!LUMPRO_DirectProviderEnabled(idx)) continue;

      bool configured=LUMPRO_DirectProviderConfigured(idx);
      gDirectNews[idx].enabled=true;
      gDirectNews[idx].configured=configured;
      if(!configured)
        {
         gDirectNews[idx].available=false;
         gDirectNews[idx].lastError="CREDENTIAL_NOT_CONFIGURED";
         continue;
        }

      int interval=LUMPRO_DirectProviderInterval(idx);
      if(gDirectNews[idx].lastPollUTC>0 &&
         (nowUtc-gDirectNews[idx].lastPollUTC)<interval)
         continue;

      gDirectRoundRobin=(idx+1)%DIRECT_NEWS_PROVIDER_COUNT;
      return LUMPRO_PollDirectProvider(idx,nowUtc);
     }
   return false;
  }

bool LUMPRO_UpdateDirectExternalNews(datetime nowUtc)
  {
   ENUM_EXTERNAL_NEWS_STATE previousState=gExternalNews.state;
   string previousProviderState=gExternalNews.providerState;
   string previousEventId=gExternalNews.eventId;

   gExternalProvider.kind=NEWS_PROVIDER_DIRECT_MULTI;
   gExternalProvider.name="DIRECT_MULTI";

   // No maximo uma chamada HTTP por invocacao. Os providers possuem sua
   // propria cadencia; isso evita encadear varios timeouts no mesmo Timer.
   LUMPRO_PollOneDirectProvider(nowUtc);
   LUMPRO_RecomputeDirectNewsAggregate(nowUtc);

   if((previousState!=gExternalNews.state || previousProviderState!=gExternalNews.providerState) &&
      previousEventId==gExternalNews.eventId)
      LUMPRO_WriteNewsIntelligence("DIRECT_AGGREGATE_STATE_CHANGE");

   int cfg=0,en=0;
   int healthy=LUMPRO_DirectHealthyCount(nowUtc,cfg,en);
   return (cfg>0 && healthy>0);
  }

string LUMPRO_ExternalNewsStateText(ENUM_EXTERNAL_NEWS_STATE s)
  {
   switch(s)
     {
      case EXT_NEWS_CLEAR:             return "CLEAR";
      case EXT_NEWS_WATCH:             return "WATCH";
      case EXT_NEWS_CAUTION:           return "CAUTION";
      case EXT_NEWS_DIRECTIONAL_WATCH: return "DIRECTIONAL_WATCH";
      case EXT_NEWS_BLOCK_LONG:        return "BLOCK_LONG";
      case EXT_NEWS_BLOCK_SHORT:       return "BLOCK_SHORT";
      case EXT_NEWS_FULL_BLOCK:        return "FULL_BLOCK";
      case EXT_NEWS_SHOCK:             return "SHOCK";
      case EXT_NEWS_UNAVAILABLE:       return "UNAVAILABLE";
      case EXT_NEWS_STALE:             return "STALE";
     }
   return "UNAVAILABLE";
  }

ENUM_EXTERNAL_NEWS_STATE LUMPRO_ParseExternalNewsState(string s)
  {
   StringTrimLeft(s); StringTrimRight(s); StringToUpper(s);
   if(s=="CLEAR")             return EXT_NEWS_CLEAR;
   if(s=="WATCH")             return EXT_NEWS_WATCH;
   if(s=="CAUTION")           return EXT_NEWS_CAUTION;
   if(s=="DIRECTIONAL_WATCH") return EXT_NEWS_DIRECTIONAL_WATCH;
   if(s=="BLOCK_LONG")        return EXT_NEWS_BLOCK_LONG;
   if(s=="BLOCK_SHORT")       return EXT_NEWS_BLOCK_SHORT;
   if(s=="FULL_BLOCK")        return EXT_NEWS_FULL_BLOCK;
   if(s=="SHOCK")             return EXT_NEWS_SHOCK;
   if(s=="STALE")             return EXT_NEWS_STALE;
   return EXT_NEWS_UNAVAILABLE;
  }

string LUMPRO_PayloadValue(string payload,string key)
  {
   string parts[];
   int n=StringSplit(payload,';',parts);
   string wanted=key;
   StringToUpper(wanted);
   for(int i=0;i<n;i++)
     {
      string p=parts[i];
      int eq=StringFind(p,"=");
      if(eq<=0) continue;
      string k=StringSubstr(p,0,eq);
      string v=StringSubstr(p,eq+1);
      StringTrimLeft(k); StringTrimRight(k); StringToUpper(k);
      StringTrimLeft(v); StringTrimRight(v);
      if(k==wanted) return v;
     }
   return "";
  }

bool LUMPRO_UpdateExternalNewsFromPayload(string payload,string providerName,datetime nowUtc)
  {
   string stateText=LUMPRO_PayloadValue(payload,"state");
   if(stateText=="") return false;

   ExternalNewsSnapshot prev=gExternalNews;
   ENUM_EXTERNAL_NEWS_STATE st=LUMPRO_ParseExternalNewsState(stateText);
   if(st==EXT_NEWS_UNAVAILABLE && stateText!="UNAVAILABLE")
     {
      string tmp=stateText; StringToUpper(tmp);
      if(tmp!="UNAVAILABLE") return false;
     }

   gExternalNews.valid=true;
   gExternalNews.state=st;
   gExternalNews.providerState="ACTIVE";
   gExternalNews.lastSuccessfulUpdateUTC=nowUtc;
   gExternalNews.receivedUTC=nowUtc;

   string v="";
   v=LUMPRO_PayloadValue(payload,"severity");             if(v!="") gExternalNews.severity=(int)StringToInteger(v);
   v=LUMPRO_PayloadValue(payload,"confidence");           if(v!="") gExternalNews.confidence=StringToDouble(v);
   v=LUMPRO_PayloadValue(payload,"bias");                 if(v!="") gExternalNews.directionalHypothesis=v;
   v=LUMPRO_PayloadValue(payload,"potential_direction");  if(v!="") gExternalNews.potentialDirection=v;
   if(gExternalNews.potentialDirection=="" || gExternalNews.potentialDirection=="NONE")
      gExternalNews.potentialDirection=gExternalNews.directionalHypothesis;
   v=LUMPRO_PayloadValue(payload,"event_id");             if(v!="") gExternalNews.eventId=v;
   v=LUMPRO_PayloadValue(payload,"cluster_id");           if(v!="") gExternalNews.eventClusterId=v;
   v=LUMPRO_PayloadValue(payload,"source_class");         if(v!="") gExternalNews.sourceClass=v;
   v=LUMPRO_PayloadValue(payload,"sources_count");        if(v!="") gExternalNews.sourcesCount=(int)StringToInteger(v);
   v=LUMPRO_PayloadValue(payload,"affected_currencies");  if(v!="") gExternalNews.affectedCurrencies=v;
   v=LUMPRO_PayloadValue(payload,"affected_assets");      if(v!="") gExternalNews.affectedAssets=v;
   v=LUMPRO_PayloadValue(payload,"category");             if(v!="") gExternalNews.category=v;
   v=LUMPRO_PayloadValue(payload,"ttl");                  if(v!="") gExternalNews.impactTTL=(int)StringToInteger(v);
   v=LUMPRO_PayloadValue(payload,"native_match");         if(v!="") gExternalNews.nativeCalendarMatch=(StringToInteger(v)!=0 || v=="true" || v=="TRUE");
   v=LUMPRO_PayloadValue(payload,"reason");               if(v!="") gExternalNews.reason=v;

   v=LUMPRO_PayloadValue(payload,"first_seen_utc");
   if(v!="") gExternalNews.firstSeenUTC=(datetime)StringToInteger(v);
   v=LUMPRO_PayloadValue(payload,"published_utc");
   if(v!="") gExternalNews.publishedUTC=(datetime)StringToInteger(v);
   v=LUMPRO_PayloadValue(payload,"last_update_utc");
   gExternalNews.lastUpdateUTC=(v!="" ? (datetime)StringToInteger(v) : nowUtc);
   v=LUMPRO_PayloadValue(payload,"heartbeat_utc");
   gExternalNews.lastHeartbeatUTC=(v!="" ? (datetime)StringToInteger(v) : nowUtc);

   // Classificacao informacional defensiva. O EA nao inventa severidade:
   // apenas impede que uma fonte UNCONFIRMED, isolada e sem confirmacao
   // adicional ganhe autoridade de BLOCK/SHOCK.
   string srcClass=gExternalNews.sourceClass;
   StringToUpper(srcClass);
   if(srcClass=="") srcClass="UNCONFIRMED";
   if(srcClass!="OFFICIAL" && srcClass!="PRIMARY_TRUSTED" &&
      srcClass!="TRUSTED_SECONDARY" && srcClass!="UNCONFIRMED")
      return false;
   gExternalNews.sourceClass=srcClass;
   if(gExternalNews.sourcesCount<1) gExternalNews.sourcesCount=1;
   if(gExternalNews.eventClusterId=="") gExternalNews.eventClusterId=gExternalNews.eventId;

   LUMPRO_UpdateNewsMarketConfirmation();
   bool aggressive=(gExternalNews.state==EXT_NEWS_BLOCK_LONG ||
                    gExternalNews.state==EXT_NEWS_BLOCK_SHORT ||
                    gExternalNews.state==EXT_NEWS_FULL_BLOCK ||
                    gExternalNews.state==EXT_NEWS_SHOCK);
   bool additionalConfirmation=(gExternalNews.sourcesCount>=2 ||
                                gExternalNews.nativeCalendarMatch ||
                                gExternalNews.marketConfirmation);
   if(srcClass=="UNCONFIRMED" && aggressive && !additionalConfirmation)
     {
      gExternalNews.state=EXT_NEWS_CAUTION;
      gExternalNews.reason=(gExternalNews.reason!=""?gExternalNews.reason+" | ":"")+
                           "UNCONFIRMED_NOT_CORROBORATED";
     }

   gExternalNews.dataAgeSeconds=(int)MathMax(0.0,(double)(nowUtc-gExternalNews.lastUpdateUTC));
   if(InpExternalNewsStaleSeconds>0 &&
      gExternalNews.dataAgeSeconds>InpExternalNewsStaleSeconds)
     {
      gExternalNews.state=EXT_NEWS_STALE;
      gExternalNews.providerState="STALE";
     }

   gExternalProvider.name=providerName;
   gExternalProvider.available=true;
   gExternalProvider.lastHeartbeatUTC=gExternalNews.lastHeartbeatUTC;
   gExternalProvider.lastSuccessfulUpdateUTC=nowUtc;

   LUMPRO_UpdateNewsMarketConfirmation();

   bool changed=(prev.state!=gExternalNews.state ||
                 prev.eventId!=gExternalNews.eventId ||
                 prev.eventClusterId!=gExternalNews.eventClusterId ||
                 prev.severity!=gExternalNews.severity ||
                 MathAbs(prev.confidence-gExternalNews.confidence)>0.000001);
   if(changed)
      LUMPRO_WriteNewsIntelligence("EXTERNAL_UPDATE");

   return true;
  }

bool LUMPRO_UpdateLiveExternalNews(datetime nowUtc)
  {
   if(InpExternalNewsSourceMode==EXTERNAL_NEWS_SOURCE_DIRECT_PROVIDERS)
      return LUMPRO_UpdateDirectExternalNews(nowUtc);

   gExternalProvider.kind=NEWS_PROVIDER_EXTERNAL_HTTP;
   gExternalProvider.name="EXTERNAL_HTTP";

   if(InpExternalNewsEndpoint=="")
     {
      gExternalProvider.available=false;
      gExternalNews.valid=false;
      gExternalNews.state=EXT_NEWS_UNAVAILABLE;
      gExternalNews.providerState="UNAVAILABLE";
      gExternalNews.reason="ENDPOINT_NOT_CONFIGURED";
      return false;
     }

   char data[];
   char result[];
   string resultHeaders="";
   ResetLastError();
   int http=WebRequest("GET",
                       InpExternalNewsEndpoint,
                       InpExternalNewsHeaders,
                       InpExternalNewsTimeoutMs,
                       data,
                       result,
                       resultHeaders);

   if(http<200 || http>=300)
     {
      int err=GetLastError();
      gExternalProvider.available=false;
      gExternalNews.valid=false;
      gExternalNews.state=EXT_NEWS_UNAVAILABLE;
      gExternalNews.providerState="UNAVAILABLE";
      gExternalNews.reason="HTTP_"+IntegerToString(http)+"_ERR_"+IntegerToString(err);
      return false;
     }

   string payload=CharArrayToString(result,0,-1,CP_UTF8);
   if(StringLen(payload)<=0)
     {
      gExternalProvider.available=false;
      gExternalNews.valid=false;
      gExternalNews.state=EXT_NEWS_UNAVAILABLE;
      gExternalNews.providerState="UNAVAILABLE";
      gExternalNews.reason="EMPTY_PAYLOAD";
      return false;
     }

   bool ok=LUMPRO_UpdateExternalNewsFromPayload(payload,"EXTERNAL_HTTP",nowUtc);
   if(!ok)
     {
      gExternalProvider.available=false;
      gExternalNews.valid=false;
      gExternalNews.state=EXT_NEWS_UNAVAILABLE;
      gExternalNews.providerState="UNAVAILABLE";
      gExternalNews.reason="INVALID_PAYLOAD";
     }
   return ok;
  }

bool LUMPRO_UpdateHistoricalNewsReplay(datetime nowUtc)
  {
   gExternalProvider.kind=NEWS_PROVIDER_HISTORICAL_REPLAY;
   gExternalProvider.name="HISTORICAL_REPLAY";

   if(InpHistoricalNewsReplayFile=="")
     {
      gExternalProvider.available=false;
      gExternalNews.valid=false;
      gExternalNews.state=EXT_NEWS_UNAVAILABLE;
      gExternalNews.providerState="REPLAY_UNAVAILABLE";
      gExternalNews.reason="REPLAY_FILE_NOT_CONFIGURED";
      gExternalNewsParity="NOT_VALIDATED";
      gExternalNewsProtection="NOT_REPLAYED";
      return false;
     }

   if(!FileIsExist(InpHistoricalNewsReplayFile))
     {
      gExternalProvider.available=false;
      gExternalNews.valid=false;
      gExternalNews.state=EXT_NEWS_UNAVAILABLE;
      gExternalNews.providerState="REPLAY_UNAVAILABLE";
      gExternalNews.reason="REPLAY_FILE_NOT_FOUND";
      gExternalNewsParity="NOT_VALIDATED";
      gExternalNewsProtection="NOT_REPLAYED";
      return false;
     }

   ResetLastError();
   int h=FileOpen(InpHistoricalNewsReplayFile,FILE_READ|FILE_TXT|FILE_ANSI|FILE_SHARE_READ);
   if(h==INVALID_HANDLE)
     {
      gExternalProvider.available=false;
      gExternalNews.valid=false;
      gExternalNews.state=EXT_NEWS_UNAVAILABLE;
      gExternalNews.providerState="REPLAY_UNAVAILABLE";
      gExternalNews.reason="REPLAY_OPEN_FAILED_"+IntegerToString(GetLastError());
      gExternalNewsParity="NOT_VALIDATED";
      gExternalNewsProtection="NOT_REPLAYED";
      return false;
     }

   string expected=
      "effective_from_utc;effective_to_utc;state;severity;confidence;bias;event_id;cluster_id;"
      "source_class;sources_count;category;affected_currencies;affected_assets;reason";
   string header="";
   if(!FileIsEnding(h)) header=FileReadString(h);
   StringTrimRight(header);
   if(header!=expected)
     {
      FileClose(h);
      gExternalProvider.available=false;
      gExternalNews.valid=false;
      gExternalNews.state=EXT_NEWS_UNAVAILABLE;
      gExternalNews.providerState="REPLAY_UNAVAILABLE";
      gExternalNews.reason="REPLAY_SCHEMA_MISMATCH";
      gExternalNewsParity="NOT_VALIDATED";
      gExternalNewsProtection="NOT_REPLAYED";
      return false;
     }

   bool found=false;
   string payload="";
   while(!FileIsEnding(h))
     {
      string ln=FileReadString(h);
      StringTrimRight(ln);
      if(ln=="") continue;
      string f[];
      int n=StringSplit(ln,';',f);
      if(n<14) continue;
      datetime a=(datetime)StringToInteger(f[0]);
      datetime b=(datetime)StringToInteger(f[1]);
      if(nowUtc<a || nowUtc>b) continue;

      payload="state="+f[2]+
              ";severity="+f[3]+
              ";confidence="+f[4]+
              ";bias="+f[5]+
              ";potential_direction="+f[5]+
              ";event_id="+f[6]+
              ";cluster_id="+f[7]+
              ";source_class="+f[8]+
              ";sources_count="+f[9]+
              ";category="+f[10]+
              ";affected_currencies="+f[11]+
              ";affected_assets="+f[12]+
              ";reason="+f[13]+
              ";last_update_utc="+StringFormat("%I64d",(long)nowUtc)+
              ";heartbeat_utc="+StringFormat("%I64d",(long)nowUtc);
      found=true;
      break;
     }
   FileClose(h);

   if(!found)
     {
      gExternalProvider.available=false;
      gExternalNews.valid=false;
      gExternalNews.state=EXT_NEWS_UNAVAILABLE;
      gExternalNews.providerState="REPLAY_GAP";
      gExternalNews.reason="REPLAY_NO_COVERAGE_FOR_TIMESTAMP";
      gExternalNewsParity="NOT_VALIDATED";
      gExternalNewsProtection="NOT_REPLAYED";
      return false;
     }

   bool ok=LUMPRO_UpdateExternalNewsFromPayload(payload,"HISTORICAL_REPLAY",nowUtc);
   gExternalNewsParity=(ok ? "VALIDATED_BY_REPLAY_FILE" : "NOT_VALIDATED");
   gExternalNewsProtection=(ok ? "REPLAYED" : "NOT_REPLAYED");
   return ok;
  }

void LUMPRO_RefreshExternalNewsStaleness(datetime nowUtc)
  {
   // Em DIRECT_PROVIDERS a unica autoridade de health/stale e o agregador
   // dos providers. A rotina generica nao pode sobrescrever DIRECT_*.
   if(!(bool)MQLInfoInteger(MQL_TESTER) &&
      InpExternalNewsSourceMode==EXTERNAL_NEWS_SOURCE_DIRECT_PROVIDERS)
     {
      LUMPRO_RecomputeDirectNewsAggregate(nowUtc);
      return;
     }

   if(InpExternalNewsMode==EXTERNAL_NEWS_OFF)
     {
      gExternalNews.state=EXT_NEWS_CLEAR;
      gExternalNews.providerState="DISABLED";
      return;
     }

   if(gExternalNews.lastSuccessfulUpdateUTC<=0)
     {
      gExternalNews.state=EXT_NEWS_UNAVAILABLE;
      gExternalNews.providerState="UNAVAILABLE";
      return;
     }

   int age=(int)MathMax(0.0,(double)(nowUtc-gExternalNews.lastSuccessfulUpdateUTC));
   gExternalNews.dataAgeSeconds=age;
   if(InpExternalNewsStaleSeconds>0 && age>InpExternalNewsStaleSeconds)
     {
      if(gExternalNews.state!=EXT_NEWS_STALE)
        {
         gExternalNews.state=EXT_NEWS_STALE;
         gExternalNews.providerState="STALE";
         gExternalNews.reason="HEARTBEAT_EXPIRED";
         LUMPRO_WriteNewsIntelligence("STALE_TRANSITION");
        }
     }
  }

void LUMPRO_UpdateExternalNewsScheduler()
  {
   if(InpExternalNewsMode==EXTERNAL_NEWS_OFF)
     {
      gExternalNews.state=EXT_NEWS_CLEAR;
      gExternalNews.providerState="DISABLED";
      return;
     }

   datetime nowUtc=LUMPRO_NowUTC();
   bool tester=(bool)MQLInfoInteger(MQL_TESTER);

   if(tester)
     {
      // Tester nunca consulta a web. Replay historico e' a unica autoridade.
      int poll=(InpExternalNewsPollSeconds<1 ? 1 : InpExternalNewsPollSeconds);
      if(gLastExternalNewsPollUTC>0 && (nowUtc-gLastExternalNewsPollUTC)<poll)
         return;
      gLastExternalNewsPollUTC=nowUtc;

      bool okReplay=LUMPRO_UpdateHistoricalNewsReplay(nowUtc);
      if(!okReplay)
        {
         LUMPRO_RefreshExternalNewsStaleness(nowUtc);
         if(gExternalNews.lastSuccessfulUpdateUTC<=0)
           {
            gExternalNews.state=EXT_NEWS_UNAVAILABLE;
            gExternalNews.providerState="REPLAY_UNAVAILABLE";
           }
         LUMPRO_WriteNewsIntelligence("REPLAY_UPDATE_FAILED");
        }
      return;
     }

   if(InpExternalNewsSourceMode==EXTERNAL_NEWS_SOURCE_DIRECT_PROVIDERS)
     {
      // Round-robin direto: no maximo um WebRequest por Timer.
      // Cada provider decide se ja esta no seu intervalo de polling.
      LUMPRO_UpdateDirectExternalNews(nowUtc);
      return;
     }

   // Endpoint normalizado legado: uma chamada por cadencia global.
   LUMPRO_RefreshExternalNewsStaleness(nowUtc);
   int poll=(InpExternalNewsPollSeconds<1 ? 1 : InpExternalNewsPollSeconds);
   if(gLastExternalNewsPollUTC>0 && (nowUtc-gLastExternalNewsPollUTC)<poll)
      return;
   gLastExternalNewsPollUTC=nowUtc;

   bool ok=LUMPRO_UpdateLiveExternalNews(nowUtc);
   if(!ok)
     {
      LUMPRO_RefreshExternalNewsStaleness(nowUtc);
      if(gExternalNews.lastSuccessfulUpdateUTC<=0)
        {
         gExternalNews.state=EXT_NEWS_UNAVAILABLE;
         gExternalNews.providerState="UNAVAILABLE";
        }
      LUMPRO_WriteNewsIntelligence("LIVE_UPDATE_FAILED");
     }
  }

bool LUMPRO_ExternalNewsAllowsDirection(int direction,string &reason)
  {
   reason="";
   if(InpExternalNewsMode==EXTERNAL_NEWS_OFF) return true;

   LUMPRO_RefreshExternalNewsStaleness(LUMPRO_NowUTC());
   ENUM_EXTERNAL_NEWS_STATE st=gExternalNews.state;

   if(st==EXT_NEWS_FULL_BLOCK)
     { reason="EXTERNAL_NEWS_FULL_BLOCK"; return false; }
   if(st==EXT_NEWS_SHOCK)
     { reason="EXTERNAL_NEWS_SHOCK"; return false; }
   if(st==EXT_NEWS_BLOCK_LONG && direction>0)
     { reason="EXTERNAL_NEWS_BLOCK_LONG"; return false; }
   if(st==EXT_NEWS_BLOCK_SHORT && direction<0)
     { reason="EXTERNAL_NEWS_BLOCK_SHORT"; return false; }

   if((st==EXT_NEWS_UNAVAILABLE || st==EXT_NEWS_STALE) &&
      InpExternalNewsMode==EXTERNAL_NEWS_REQUIRED)
     {
      reason=(st==EXT_NEWS_STALE ? "EXTERNAL_NEWS_STALE" : "EXTERNAL_NEWS_UNAVAILABLE");
      return false;
     }

   // WATCH/CAUTION/DIRECTIONAL_WATCH nunca criam entrada nem alteram score.
   return true;
  }

void LUMPRO_UpdateNewsMarketConfirmation()
  {
   gExternalNews.marketConfirmation=false;
   gExternalNews.strategyConfirmation=false;

   string d=gExternalNews.potentialDirection;
   StringToUpper(d);

   if(d=="BUY" || d=="XAU_BULLISH" || d=="USD_BEARISH")
     {
      gExternalNews.marketConfirmation=
         (gSnap.trendBuy &&
          gSnap.flowBuy>=InpMinFlowScore &&
          gSnap.flowBuy>=gSnap.flowSell+InpFlowDominance);
      gExternalNews.strategyConfirmation=
         (gExternalNews.marketConfirmation &&
          gSnap.combBuy>=InpMinCombinedScore);
     }
   else if(d=="SELL" || d=="XAU_BEARISH" || d=="USD_BULLISH")
     {
      gExternalNews.marketConfirmation=
         (gSnap.trendSell &&
          gSnap.flowSell>=InpMinFlowScore &&
          gSnap.flowSell>=gSnap.flowBuy+InpFlowDominance);
      gExternalNews.strategyConfirmation=
         (gExternalNews.marketConfirmation &&
          gSnap.combSell>=InpMinCombinedScore);
     }
  }

string LUMPRO_NativeNewsStateText()
  {
   return NewsStateText();
  }

string LUMPRO_L0PermissionText()
  {
   string r="";
   if(!LUMPRO_ExternalNewsAllowsDirection(1,r) &&
      !LUMPRO_ExternalNewsAllowsDirection(-1,r))
      return "BLOCKED";
   if(InpExternalNewsMode==EXTERNAL_NEWS_REQUIRED &&
      (gExternalNews.state==EXT_NEWS_UNAVAILABLE || gExternalNews.state==EXT_NEWS_STALE))
      return "BLOCKED";
   return "BY_DIRECTION";
  }

string LUMPRO_RecoveryPermissionNewsText()
  {
   if(!gBasket.active) return "N/A";
   int dir=(gBasket.direction==POSITION_TYPE_BUY?1:-1);
   string r="";
   return (LUMPRO_ExternalNewsAllowsDirection(dir,r) ? "ALLOWED_BY_NEWS" : "BLOCKED_"+r);
  }

//+------------------------------------------------------------------+
//| LUMERA PRO - Telemetry append-only                                |
//+------------------------------------------------------------------+
string LUMPRO_CsvEscape(string s)
  {
   StringReplace(s,"\r"," ");
   StringReplace(s,"\n"," ");
   StringReplace(s,";"," , ");
   return s;
  }

string LUMPRO_CommonTelemetryHeader()
  {
   return
      "SchemaVersion;ProductName;ProductVersion;BuildID;ReleaseState;RunID;ConfigHash;"
      "AccountHash;Broker;Server;Symbol;Magic;BasketID;SignalID;DecisionID;IntentID;EventID;"
      "TimestampServer;TimestampUTC;SequenceNumber";
  }

string LUMPRO_CommonTelemetryPrefix(string signalId="",string decisionId="",string intentId="",string eventId="")
  {
   gTelemetrySequence++;
   datetime srv=TimeTradeServer(); if(srv<=0) srv=TimeCurrent();
   datetime utc=LUMPRO_NowUTC();
   string basketId=(gBasket.basketId>0 ? StringFormat("%I64u",gBasket.basketId) :
                    (gContract.active ? StringFormat("%I64u",gContract.basketId) : ""));
   return
      LUMPRO_SCHEMA_VERSION+";"+
      LUMPRO_PRODUCT_NAME+";"+
      LUMPRO_PRODUCT_VERSION+";"+
      LUMPRO_BUILD_ID+";"+
      LUMPRO_RELEASE_STATE+";"+
      gRunID+";"+
      gCurrentConfigHash+";"+
      gAccountHash+";"+
      LUMPRO_CsvEscape(AccountInfoString(ACCOUNT_COMPANY))+";"+
      LUMPRO_CsvEscape(AccountInfoString(ACCOUNT_SERVER))+";"+
      LUMPRO_CsvEscape(_Symbol)+";"+
      StringFormat("%I64u",InpMagicNumber)+";"+
      basketId+";"+
      LUMPRO_CsvEscape(signalId)+";"+
      LUMPRO_CsvEscape(decisionId)+";"+
      LUMPRO_CsvEscape(intentId)+";"+
      LUMPRO_CsvEscape(eventId)+";"+
      TimeToString(srv,TIME_DATE|TIME_SECONDS)+";"+
      TimeToString(utc,TIME_DATE|TIME_SECONDS)+";"+
      StringFormat("%I64u",gTelemetrySequence);
  }

string LUMPRO_TelemetryFamilyForLegacyKind(string kind)
  {
   string k=kind; StringToUpper(k);
   if(k=="BARS")    return "MARKET_STATE";
   if(k=="EVENTS")  return "EXECUTION";
   if(k=="BASKETS") return "BASKET_SUMMARY";
   return k;
  }

string LUMPRO_TelemetryFilePath(string family,int part)
  {
   string fld=CsvSanitize(InpCsvFolder);
   if(fld=="") fld="LUMERA_PRO";
   string fam=family; StringToUpper(fam);
   string d=TimeToString(LUMPRO_NowUTC(),TIME_DATE);
   StringReplace(d,".","-");
   string p=StringFormat("PART%03d",part);
   return StringFormat("%s\\LUMERA_PRO_%s_%s_%s_%I64u_%s.csv",
                       fld,fam,d,CsvSanitize(_Symbol),InpMagicNumber,p);
  }

bool LUMPRO_TelemetryWriteRaw(string family,string payloadHeader,string payload,bool critical=false)
  {
   if(!InpEnableCsvTelemetry) return false;

   string fld=CsvSanitize(InpCsvFolder);
   if(fld=="") fld="LUMERA_PRO";
   FolderCreate(fld);

   string fullHeader=LUMPRO_CommonTelemetryHeader();
   if(payloadHeader!="") fullHeader+=";"+payloadHeader;

   string fullLine=LUMPRO_CommonTelemetryPrefix(gCurrentSignalID,
                                                 gCurrentDecisionID,
                                                 gCurrentIntentID,
                                                 gCurrentEventID);
   if(payload!="") fullLine+=";"+payload;

   ulong maxBytes=(ulong)MathMax(1,InpTelemetryMaxFileMB)*1024*1024;
   int lastErr=0;

   for(int part=1;part<=999;part++)
     {
      string fn=LUMPRO_TelemetryFilePath(family,part);
      bool exists=FileIsExist(fn);

      if(exists)
        {
         ResetLastError();
         int rh=FileOpen(fn,FILE_READ|FILE_TXT|FILE_ANSI|FILE_SHARE_READ);
         if(rh==INVALID_HANDLE)
           {
            lastErr=GetLastError();
            continue; // conflito persistente -> nova PART
           }

         string existingHeader="";
         string firstRecord="";
         if(!FileIsEnding(rh)) existingHeader=FileReadString(rh);
         if(!FileIsEnding(rh)) firstRecord=FileReadString(rh);
         StringTrimRight(existingHeader);
         StringTrimRight(firstRecord);
         ulong sz=FileSize(rh);
         FileClose(rh);

         bool schemaCompatible=true;
         if(firstRecord!="")
           {
            string expectedSchemaPrefix=LUMPRO_SCHEMA_VERSION+";";
            schemaCompatible=(StringFind(firstRecord,expectedSchemaPrefix)==0);
           }

         // Mudanca de SchemaVersion nunca reutiliza arquivo antigo.
         // Como os CSVs sao append-only, a proxima PART e criada.
         if(existingHeader!=fullHeader || !schemaCompatible || sz>=maxBytes)
            continue;
        }

      ResetLastError();
      int h;
      if(!exists)
         h=FileOpen(fn,FILE_WRITE|FILE_TXT|FILE_ANSI);
      else
         h=FileOpen(fn,FILE_READ|FILE_WRITE|FILE_TXT|FILE_ANSI);

      if(h==INVALID_HANDLE)
        {
         lastErr=GetLastError();
         continue;
        }

      if(exists) FileSeek(h,0,SEEK_END);
      else FileWriteString(h,fullHeader+"\r\n");

      FileWriteString(h,fullLine+"\r\n");
      if(critical) FileFlush(h);
      FileClose(h);

      gCurrentCsvPart=StringFormat("PART%03d",part);
      gCsvRows++;
      gCsvLastError=0;
      gTelemetryConsecutiveErrors=0;
      gTelemetryHealthy=true;
      gTelemetryLastError="";
      return true;
     }

   if(lastErr==0) lastErr=GetLastError();
   gCsvErrors++;
   gCsvLastError=lastErr;
   gTelemetryConsecutiveErrors++;
   gTelemetryLastError="TELEMETRY_IO_ERROR_"+IntegerToString(lastErr);
   if(InpTelemetryFailureThreshold<1 ||
      gTelemetryConsecutiveErrors>=InpTelemetryFailureThreshold)
      gTelemetryHealthy=false;

   Print(LUMPRO_PRODUCT_NAME,
         " | EVENT=TELEMETRY_IO_ERROR | Family=",family,
         " | Error=",lastErr,
         " | Consecutive=",gTelemetryConsecutiveErrors,
         " | ExistingFilesPreserved=true");
   return false;
  }

bool LUMPRO_TelemetryTradeAllowed(string &reason)
  {
   reason="";
   if(!InpTelemetryRequiredForTrading) return true;
   if(gTelemetryHealthy) return true;
   reason="TELEMETRY_REQUIRED_IO_ERROR";
   return false;
  }

string LUMPRO_EffectiveInputsSnapshot()
  {
   // Snapshot efetivo para auditoria. Header de autenticacao externa e' secreto:
   // nunca entra em CSV/hash/log.
   return
      "AllowedSymbol="+InpAllowedSymbol+
      "|AllowBrokerSuffix="+IntegerToString((int)InpAllowBrokerSuffix)+
      "|Magic="+StringFormat("%I64u",InpMagicNumber)+
      "|AllowBuy="+IntegerToString((int)InpAllowBuy)+
      "|AllowSell="+IntegerToString((int)InpAllowSell)+
      "|InitialLot="+CsvNum(InpInitialLot,8)+
      "|Multiplier="+CsvNum(InpMultiplier,8)+
      "|MaxRecoveryLevels="+IntegerToString(InpMaxRecoveryLevels)+
      "|GridMode="+IntegerToString((int)InpRecoveryGridMode)+
      "|GridFixed="+IntegerToString(InpGridDistancePoints)+
      "|GridATR="+CsvNum(InpGridATRMultiplier,8)+
      "|GridMin="+IntegerToString(InpGridMinPoints)+
      "|GridMax="+IntegerToString(InpGridMaxPoints)+
      "|TrendMode="+IntegerToString((int)InpTrendFilterMode)+
      "|EMA="+IntegerToString(InpTrendEMAPeriod)+
      "|ATR="+IntegerToString(InpATRPeriod)+
      "|MinFlow="+CsvNum(InpMinFlowScore,2)+
      "|Dominance="+CsvNum(InpFlowDominance,2)+
      "|MinCombined="+CsvNum(InpMinCombinedScore,2)+
      "|MinLiquidity="+CsvNum(InpMinEntryLiquidityScore,2)+
      "|BasketStopMode="+IntegerToString((int)InpBasketStopMode)+
      "|DailyLossPct="+CsvNum(InpDailyLossLimitPct,4)+
      "|MinMarginPct="+CsvNum(InpMinMarginLevelPct,2)+
      "|MaxBasketVolume="+CsvNum(InpMaxBasketVolume,4)+
      "|ExternalNewsMode="+IntegerToString((int)InpExternalNewsMode)+
      "|ExternalSourceMode="+IntegerToString((int)InpExternalNewsSourceMode)+
      "|ExternalEndpoint="+LUMPRO_CsvEscape(InpExternalNewsEndpoint)+
      "|ExternalPollSec="+IntegerToString(InpExternalNewsPollSeconds)+
      "|ExternalStaleSec="+IntegerToString(InpExternalNewsStaleSeconds)+
      "|ExternalTimeoutMs="+IntegerToString(InpExternalNewsTimeoutMs)+
      "|DirectFastPollSec="+IntegerToString(InpDirectBreakingPollSeconds)+
      "|DirectOfficialPollSec="+IntegerToString(InpDirectOfficialPollSeconds)+
      "|DirectWatchTTL="+IntegerToString(InpDirectWatchTTLSeconds)+
      "|DirectMinHealthy="+IntegerToString(InpDirectMinHealthyProviders)+
      "|UseFED="+IntegerToString((int)InpNewsUseFedMonetary)+
      "|UseBLS="+IntegerToString((int)InpNewsUseBlsLatest)+
      "|UseBEA="+IntegerToString((int)InpNewsUseBeaReleases)+
      "|UseGDELT="+IntegerToString((int)InpNewsUseGdelt)+
      "|UseKitco="+IntegerToString((int)InpNewsUseKitco)+
      "|UseBenzinga="+IntegerToString((int)InpNewsUseBenzinga)+
      "|BenzingaConfigured="+IntegerToString((int)(StringLen(InpBenzingaApiKey)>0))+
      "|UseTradingEconomics="+IntegerToString((int)InpNewsUseTradingEconomics)+
      "|TradingEconomicsConfigured="+IntegerToString((int)(StringLen(InpTradingEconomicsApiKey)>0))+
      "|UseFXStreet="+IntegerToString((int)InpNewsUseFxStreet)+
      "|FXStreetConfigured="+IntegerToString((int)(StringLen(InpFxStreetClientKey)>0))+
      "|FXStreetItem="+LUMPRO_CsvEscape(InpFxStreetItem)+
      "|ReplayFile="+LUMPRO_CsvEscape(InpHistoricalNewsReplayFile)+
      "|TelemetryRequired="+IntegerToString((int)InpTelemetryRequiredForTrading)+
      "|TelemetryMaxMB="+IntegerToString(InpTelemetryMaxFileMB);
  }

void LUMPRO_WriteRunConfig()
  {
   string header=
      "EffectiveInputs;AccountMode;Leverage;Digits;Point;TickSize;TickValue;VolumeMin;VolumeMax;VolumeStep;"
      "NativeCalendarEnabled;ExternalNewsMode;ExternalProviderState;NewsParity;ExternalNewsProtection;TelemetrySchema";
   string line=
      LUMPRO_CsvEscape(LUMPRO_EffectiveInputsSnapshot())+";"+
      LUMPRO_CsvEscape(EnumToString((ENUM_ACCOUNT_MARGIN_MODE)AccountInfoInteger(ACCOUNT_MARGIN_MODE)))+";"+
      StringFormat("%I64d",AccountInfoInteger(ACCOUNT_LEVERAGE))+";"+
      IntegerToString((int)SymbolInfoInteger(_Symbol,SYMBOL_DIGITS))+";"+
      CsvNum(SymbolInfoDouble(_Symbol,SYMBOL_POINT),_Digits)+";"+
      CsvNum(SymbolInfoDouble(_Symbol,SYMBOL_TRADE_TICK_SIZE),_Digits)+";"+
      CsvNum(SymbolInfoDouble(_Symbol,SYMBOL_TRADE_TICK_VALUE),4)+";"+
      CsvNum(SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_MIN),4)+";"+
      CsvNum(SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_MAX),4)+";"+
      CsvNum(SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_STEP),4)+";"+
      IntegerToString((int)InpUseNewsFilter)+";"+
      IntegerToString((int)InpExternalNewsMode)+";"+
      LUMPRO_CsvEscape(gExternalNews.providerState)+";"+
      gExternalNewsParity+";"+
      gExternalNewsProtection+";"+
      LUMPRO_SCHEMA_VERSION;
   LUMPRO_TelemetryWriteRaw("RUN_CONFIG",header,line,true);
  }

void LUMPRO_WriteSignalFunnel(const SignalContext &sig,bool hasSignal,string finalDecision,string primaryReason)
  {
   bool liqValid=false,flowValid=false,trendValid=false,domValid=false;
   if(sig.direction>0)
     {
      liqValid=(sig.liquidityScore>=InpMinEntryLiquidityScore);
      flowValid=(sig.buyFlowScore>=InpMinFlowScore);
      trendValid=IsTrendAllowed(1);
      domValid=(sig.buyFlowScore>=sig.sellFlowScore+InpFlowDominance);
     }
   else if(sig.direction<0)
     {
      liqValid=(sig.liquidityScore>=InpMinEntryLiquidityScore);
      flowValid=(sig.sellFlowScore>=InpMinFlowScore);
      trendValid=IsTrendAllowed(-1);
      domValid=(sig.sellFlowScore>=sig.buyFlowScore+InpFlowDominance);
     }

   string extReason="";
   bool extAllowed=(sig.direction==0 ? true : LUMPRO_ExternalNewsAllowsDirection(sig.direction,extReason));
   string nn="",nc=""; datetime nt=0;
   ENUM_NEWS_STATE ns=GetNewsState(nn,nc,nt);
   bool nativeAllowed=(ns==NEWS_CLEAR);

   string sessionReason="";
   bool sessionAllowed=(IsSessionWindowAllowed(sessionReason) && IsMarketWindowAllowed(sessionReason));

   double sp=0.0,spPct=0.0;
   bool spreadAllowed=(sig.atr>0.0 ? IsSpreadAllowed(sig.atr,sp,spPct) : false);

   string telemReason="";
   bool riskAllowed=(!gDailyRiskLock && LUMPRO_TelemetryTradeAllowed(telemReason));

   string header=
      "CandidateDirection;HasStrategySignal;LiquidityValid;FlowValid;TrendValid;DominanceValid;CombinedScore;"
      "NativeNewsAllowed;ExternalNewsState;ExternalNewsAllowed;SpreadAllowed;SessionAllowed;RiskAllowed;"
      "FinalDecision;PrimaryBlockReason;SecondaryBlockFlags";
   string secondary="";
   if(!nativeAllowed) secondary+="NATIVE_NEWS|";
   if(!extAllowed) secondary+="EXTERNAL_NEWS|";
   if(!spreadAllowed) secondary+="SPREAD|";
   if(!sessionAllowed) secondary+="SESSION|";
   if(!riskAllowed) secondary+="RISK|";

   string line=
      (sig.direction>0?"BUY":(sig.direction<0?"SELL":"NONE"))+";"+
      IntegerToString((int)hasSignal)+";"+
      IntegerToString((int)liqValid)+";"+
      IntegerToString((int)flowValid)+";"+
      IntegerToString((int)trendValid)+";"+
      IntegerToString((int)domValid)+";"+
      CsvNum(sig.combinedScore,2)+";"+
      IntegerToString((int)nativeAllowed)+";"+
      LUMPRO_ExternalNewsStateText(gExternalNews.state)+";"+
      IntegerToString((int)extAllowed)+";"+
      IntegerToString((int)spreadAllowed)+";"+
      IntegerToString((int)sessionAllowed)+";"+
      IntegerToString((int)riskAllowed)+";"+
      LUMPRO_CsvEscape(finalDecision)+";"+
      LUMPRO_CsvEscape(primaryReason)+";"+
      LUMPRO_CsvEscape(secondary);

   LUMPRO_TelemetryWriteRaw("SIGNAL_FUNNEL",header,line,false);
  }

void LUMPRO_WriteSignalFunnelSnapshot(int direction,string finalDecision,string primaryReason)
  {
   SignalContext s;
   ResetSignal(s);
   s.direction=direction;
   s.signalBar=gSnap.bar;
   s.activationBar=iTime(_Symbol,PERIOD_M1,0);
   s.atr=gSnap.atr;
   s.spread=gSnap.spreadPts;
   s.buyFlowScore=gSnap.flowBuy;
   s.sellFlowScore=gSnap.flowSell;
   if(direction>0)
     {
      s.liquidityType=gSnap.liqBuyType;
      s.liquidityScore=gSnap.liqBuyScore;
      s.liquidityLevel=gSnap.liqBuyLevel;
      s.combinedScore=gSnap.combBuy;
     }
   else
     {
      s.liquidityType=gSnap.liqSellType;
      s.liquidityScore=gSnap.liqSellScore;
      s.liquidityLevel=gSnap.liqSellLevel;
      s.combinedScore=gSnap.combSell;
     }
   LUMPRO_WriteSignalFunnel(s,false,finalDecision,primaryReason);
  }


void LUMPRO_WriteBasketState(string trigger)
  {
   if(!gBasket.active && !gContract.active) return;
   string header=
      "Trigger;Direction;Level;TotalVolume;WeightedAverage;WorstEntry;CurrentPnL;MAE;MFE;PeakProfit;"
      "ThesisState;RecoveryState;NativeNewsState;ExternalNewsState;StopState;TrailingState;AgeSec";
   datetime start=(gContract.active?gContract.basketStart:gBasket.basketStart);
   string line=
      LUMPRO_CsvEscape(trigger)+";"+
      (gBasket.direction==POSITION_TYPE_BUY?"BUY":"SELL")+";"+
      IntegerToString(gBasket.recoveryLevel)+";"+
      CsvNum(gBasket.totalVolume,4)+";"+
      CsvNum(gBasket.averagePrice,_Digits)+";"+
      CsvNum(gBasket.worstEntry,_Digits)+";"+
      CsvNum(gBasket.basketProfit,2)+";"+
      CsvNum(gBasket.maxAdverseExcursion,2)+";"+
      CsvNum(gBasket.maxFavorableExcursion,2)+";"+
      CsvNum(gContract.active?gContract.peakProfit:0.0,2)+";"+
      (gContract.active?RecoveryThesisToString(gContract.thesisState):"N/A")+";"+
      RecoveryPermissionText()+";"+
      NewsStateText()+";"+
      LUMPRO_ExternalNewsStateText(gExternalNews.state)+";"+
      BasketStopPanelText()+";"+
      ProfitRunnerPanelText()+";"+
      IntegerToString(start>0?(int)(TimeCurrent()-start):0);
   LUMPRO_TelemetryWriteRaw("BASKET_STATE",header,line,false);
  }

void LUMPRO_WriteRecoveryDecision(string decision,string primaryReason,string secondaryFlags,int requestedLevel,double requestedLot,double requiredDistance)
  {
   if(!gBasket.active) return;

   double ask=SymbolInfoDouble(_Symbol,SYMBOL_ASK);
   double bid=SymbolInfoDouble(_Symbol,SYMBOL_BID);
   double px=(gBasket.direction==POSITION_TYPE_BUY?ask:bid);
   double point=SymbolInfoDouble(_Symbol,SYMBOL_POINT);
   double adverse=0.0;
   if(point>0.0 && gBasket.worstEntry>0.0)
      adverse=(gBasket.direction==POSITION_TYPE_BUY ?
               (gBasket.worstEntry-px)/point :
               (px-gBasket.worstEntry)/point);

   double stopRoomPts=0.0,gridPts=0.0;
   double nextLot=requestedLot;
   if(nextLot<=0.0)
     {
      double base=(gBasket.lastExecutedLot>0.0?gBasket.lastExecutedLot:InpInitialLot);
      nextLot=NormalizeVolume(base*CfgMultiplier());
     }
   HasStopRoomForNextLeg(gSnap.atr,nextLot,stopRoomPts,gridPts);

   double budget=EffectiveBasketRiskBudgetMoney();
   double used=gBasket.basketFloatingLoss;
   double remaining=(budget>0.0 ? MathMax(0.0,budget-used) : 0.0);

   string header=
      "RecoveryLevelRequested;CurrentLevel;AdverseDistancePoints;RequiredDistancePoints;GridMode;CurrentLot;"
      "RequestedLot;TotalLotBefore;ProjectedTotalLot;ThesisState;TrendState;BuyFlow;SellFlow;NativeNewsState;"
      "ExternalNewsState;ExternalNewsSeverity;ExternalNewsConfidence;ShockState;SpreadPoints;StopRoomPoints;"
      "RiskUsed;RiskRemaining;CurrentMarginLevel;ProjectedMarginLevel;Decision;PrimaryBlockReason;SecondaryBlockFlags";
   string line=
      IntegerToString(requestedLevel)+";"+
      IntegerToString(gBasket.recoveryLevel)+";"+
      CsvNum(adverse,1)+";"+
      CsvNum(point>0.0?requiredDistance/point:0.0,1)+";"+
      (CfgGridMode()==RECOVERY_GRID_ATR?"ATR":"FIXED")+";"+
      CsvNum(gBasket.lastExecutedLot,4)+";"+
      CsvNum(nextLot,4)+";"+
      CsvNum(gBasket.totalVolume,4)+";"+
      CsvNum(gBasket.totalVolume+nextLot,4)+";"+
      (gContract.active?RecoveryThesisToString(gContract.thesisState):"N/A")+";"+
      gSnap.trendLabel+";"+
      CsvNum(gSnap.flowBuy,2)+";"+
      CsvNum(gSnap.flowSell,2)+";"+
      NewsStateText()+";"+
      LUMPRO_ExternalNewsStateText(gExternalNews.state)+";"+
      IntegerToString(gExternalNews.severity)+";"+
      CsvNum(gExternalNews.confidence,4)+";"+
      (gLastPrimaryBlockReason=="RECOVERY_BLOCKED_SHOCK"?"SHOCK":"CLEAR")+";"+
      CsvNum(gSnap.spreadPts,1)+";"+
      CsvNum(stopRoomPts,1)+";"+
      CsvNum(used,2)+";"+
      CsvNum(remaining,2)+";"+
      CsvNum(AccountInfoDouble(ACCOUNT_MARGIN_LEVEL),2)+";"+
      CsvNum(gProjectedMarginLevel,2)+";"+
      LUMPRO_CsvEscape(decision)+";"+
      LUMPRO_CsvEscape(primaryReason)+";"+
      LUMPRO_CsvEscape(secondaryFlags);

   LUMPRO_TelemetryWriteRaw("RECOVERY_DECISIONS",header,line,true);
  }

void LUMPRO_WriteDirectProviderDiagnostic(int providerId,string trigger,string detail,datetime nowUtc)
  {
   if(providerId<0 || providerId>=DIRECT_NEWS_PROVIDER_COUNT) return;

   string header=
      "Trigger;EventClusterID;FirstSeenUTC;PublishedUTC;ReceivedUTC;LastUpdateUTC;SourceClass;SourcesCount;"
      "AffectedCurrencies;AffectedAssets;Category;Severity;Confidence;DirectionalHypothesis;ImpactTTL;"
      "NativeCalendarMatch;ExternalEvent;NewsStateBefore;NewsStateAfter;PotentialDirection;MarketConfirmation;"
      "StrategyConfirmation;BlockL0;BlockRecovery;Reason;ProviderState;HeartbeatUTC;DataAgeSeconds;NewsParity;"
      "ExternalNewsProtection";

   string oldEventID=gCurrentEventID;
   string provider=LUMPRO_DirectProviderName(providerId);
   gCurrentEventID="PROVIDER_"+provider+"_"+StringFormat("%I64d",(long)nowUtc);

   int age=0;
   if(gDirectNews[providerId].lastSuccessfulUpdateUTC>0)
      age=(int)MathMax(0.0,(double)(nowUtc-gDirectNews[providerId].lastSuccessfulUpdateUTC));

   string stateText=LUMPRO_ExternalNewsStateText(gExternalNews.state);
   string providerState=provider+"|"+LUMPRO_DirectProviderStatusShort(providerId,nowUtc)+
                        "|HTTP="+IntegerToString(gDirectNews[providerId].lastHttpStatus);

   string line=
      LUMPRO_CsvEscape(trigger)+";;"+
      StringFormat("%I64d",(long)nowUtc)+";"+
      StringFormat("%I64d",(long)gDirectNews[providerId].lastPublishedUTC)+";"+
      StringFormat("%I64d",(long)nowUtc)+";"+
      StringFormat("%I64d",(long)nowUtc)+";"+
      "PROVIDER_DIAGNOSTIC;1;;;DIRECT_PROVIDER_HEALTH;0;0.0000;NONE;0;0;1;"+
      stateText+";"+stateText+";NONE;0;0;0;0;"+
      LUMPRO_CsvEscape(detail)+";"+
      LUMPRO_CsvEscape(providerState)+";"+
      StringFormat("%I64d",(long)gDirectNews[providerId].lastSuccessfulUpdateUTC)+";"+
      IntegerToString(age)+";"+
      gExternalNewsParity+";"+
      gExternalNewsProtection;

   LUMPRO_TelemetryWriteRaw("NEWS_INTELLIGENCE",header,line,true);
   gCurrentEventID=oldEventID;
  }

void LUMPRO_WriteNewsIntelligence(string trigger)
  {
   gCurrentEventID=(gExternalNews.eventId!="" ? gExternalNews.eventId : LUMPRO_NewId("EVT",gEventCounter));

   string header=
      "Trigger;EventClusterID;FirstSeenUTC;PublishedUTC;ReceivedUTC;LastUpdateUTC;SourceClass;SourcesCount;"
      "AffectedCurrencies;AffectedAssets;Category;Severity;Confidence;DirectionalHypothesis;ImpactTTL;"
      "NativeCalendarMatch;ExternalEvent;NewsStateBefore;NewsStateAfter;PotentialDirection;MarketConfirmation;"
      "StrategyConfirmation;BlockL0;BlockRecovery;Reason;ProviderState;HeartbeatUTC;DataAgeSeconds;NewsParity;"
      "ExternalNewsProtection";

   string dirReason="";
   bool allowBuy=LUMPRO_ExternalNewsAllowsDirection(1,dirReason);
   string r2="";
   bool allowSell=LUMPRO_ExternalNewsAllowsDirection(-1,r2);
   bool blockL0=(!allowBuy && !allowSell) ||
                (InpExternalNewsMode==EXTERNAL_NEWS_REQUIRED &&
                 (gExternalNews.state==EXT_NEWS_UNAVAILABLE || gExternalNews.state==EXT_NEWS_STALE));

   bool blockRecovery=false;
   if(gBasket.active)
     {
      int dir=(gBasket.direction==POSITION_TYPE_BUY?1:-1);
      string rr="";
      blockRecovery=!LUMPRO_ExternalNewsAllowsDirection(dir,rr);
     }

   string line=
      LUMPRO_CsvEscape(trigger)+";"+
      LUMPRO_CsvEscape(gExternalNews.eventClusterId)+";"+
      StringFormat("%I64d",(long)gExternalNews.firstSeenUTC)+";"+
      StringFormat("%I64d",(long)gExternalNews.publishedUTC)+";"+
      StringFormat("%I64d",(long)gExternalNews.receivedUTC)+";"+
      StringFormat("%I64d",(long)gExternalNews.lastUpdateUTC)+";"+
      LUMPRO_CsvEscape(gExternalNews.sourceClass)+";"+
      IntegerToString(gExternalNews.sourcesCount)+";"+
      LUMPRO_CsvEscape(gExternalNews.affectedCurrencies)+";"+
      LUMPRO_CsvEscape(gExternalNews.affectedAssets)+";"+
      LUMPRO_CsvEscape(gExternalNews.category)+";"+
      IntegerToString(gExternalNews.severity)+";"+
      CsvNum(gExternalNews.confidence,4)+";"+
      LUMPRO_CsvEscape(gExternalNews.directionalHypothesis)+";"+
      IntegerToString(gExternalNews.impactTTL)+";"+
      IntegerToString((int)gExternalNews.nativeCalendarMatch)+";1;"+
      LUMPRO_ExternalNewsStateText(gLastExternalNewsStateLogged)+";"+
      LUMPRO_ExternalNewsStateText(gExternalNews.state)+";"+
      LUMPRO_CsvEscape(gExternalNews.potentialDirection)+";"+
      IntegerToString((int)gExternalNews.marketConfirmation)+";"+
      IntegerToString((int)gExternalNews.strategyConfirmation)+";"+
      IntegerToString((int)blockL0)+";"+
      IntegerToString((int)blockRecovery)+";"+
      LUMPRO_CsvEscape(gExternalNews.reason)+";"+
      LUMPRO_CsvEscape(gExternalNews.providerState)+";"+
      StringFormat("%I64d",(long)gExternalNews.lastHeartbeatUTC)+";"+
      IntegerToString(gExternalNews.dataAgeSeconds)+";"+
      gExternalNewsParity+";"+
      gExternalNewsProtection;

   LUMPRO_TelemetryWriteRaw("NEWS_INTELLIGENCE",header,line,true);
   if(gBasket.active && gExternalNews.eventId!="" && gExternalNews.eventId!=gLastExternalEventLogged)
      gBasketNewsEvents++;
   gLastExternalNewsStateLogged=gExternalNews.state;
   gLastExternalEventLogged=gExternalNews.eventId;
  }

string LUMPRO_NativeNewsStateText(ENUM_NEWS_STATE state)
  {
   if(state==NEWS_BLOCKED) return "BLOCKED";
   if(state==NEWS_UNAVAILABLE) return "UNAVAILABLE";
   return "CLEAR";
  }

void LUMPRO_RecordNativeNewsIfChanged(string eventName,string currency,datetime eventTime,ENUM_NEWS_STATE state)
  {
   if(state==gLastNativeNewsStateLogged && eventTime==gLastNativeNewsEventLogged) return;

   string eventId=(eventTime>0 ? "NATIVE_"+currency+"_"+StringFormat("%I64d",(long)eventTime) : "NATIVE_STATE");
   gCurrentEventID=eventId;
   string header=
      "Trigger;EventClusterID;FirstSeenUTC;PublishedUTC;ReceivedUTC;LastUpdateUTC;SourceClass;SourcesCount;"
      "AffectedCurrencies;AffectedAssets;Category;Severity;Confidence;DirectionalHypothesis;ImpactTTL;"
      "NativeCalendarMatch;ExternalEvent;NewsStateBefore;NewsStateAfter;PotentialDirection;MarketConfirmation;"
      "StrategyConfirmation;BlockL0;BlockRecovery;Reason;ProviderState;HeartbeatUTC;DataAgeSeconds;NewsParity;"
      "ExternalNewsProtection";

   datetime utc=LUMPRO_NowUTC();
   bool block=(state==NEWS_BLOCKED || state==NEWS_UNAVAILABLE);
   string line=
      "NATIVE_CALENDAR;"+
      LUMPRO_CsvEscape(eventId)+";"+
      StringFormat("%I64d",(long)utc)+";"+
      StringFormat("%I64d",(long)eventTime)+";"+
      StringFormat("%I64d",(long)utc)+";"+
      StringFormat("%I64d",(long)utc)+";"+
      "OFFICIAL_NATIVE_CALENDAR;1;"+
      LUMPRO_CsvEscape(currency)+";"+LUMPRO_CsvEscape(_Symbol)+";ECONOMIC_CALENDAR;"+
      (state==NEWS_BLOCKED?"3":"0")+";1.0000;;0;1;0;"+
      LUMPRO_NativeNewsStateText(gLastNativeNewsStateLogged)+";"+
      LUMPRO_NativeNewsStateText(state)+";;0;0;"+
      IntegerToString((int)block)+";"+
      IntegerToString((int)(block && gBasket.active))+";"+
      LUMPRO_CsvEscape(eventName)+";NATIVE_CALENDAR;"+
      StringFormat("%I64d",(long)utc)+";0;NATIVE_CALENDAR;NATIVE_CALENDAR";

   LUMPRO_TelemetryWriteRaw("NEWS_INTELLIGENCE",header,line,true);
   if(gBasket.active && eventTime>0 && eventTime!=gLastNativeNewsEventLogged)
      gBasketNewsEvents++;
   gLastNativeNewsStateLogged=state;
   gLastNativeNewsEventLogged=eventTime;
  }


void LUMPRO_WriteRiskState(string trigger)
  {
   double budget=EffectiveBasketRiskBudgetMoney();
   double used=gBasket.basketFloatingLoss;
   double remaining=(budget>0.0 ? MathMax(0.0,budget-used) : 0.0);
   double stopRoom=0.0,grid=0.0;
   if(gBasket.active)
     {
      double nextLot=NormalizeVolume((gBasket.lastExecutedLot>0.0?gBasket.lastExecutedLot:InpInitialLot)*CfgMultiplier());
      HasStopRoomForNextLeg(gSnap.atr,nextLot,stopRoom,grid);
     }

   string header=
      "Trigger;Balance;Equity;OwnFloatingPnL;BasketPnL;TotalLot;ProjectedTotalLot;Margin;FreeMargin;"
      "MarginLevel;ProjectedMarginLevel;StopRoomPoints;BasketRiskUsed;RecoveryRiskRemaining;DailyRealized;"
      "DailyEffective;AccountSafetyState";
   string safety=(gDailyRiskLock?"DAILY_RISK_LOCK":
                  (gPersistenceState==PERSIST_MISMATCH?"PERSISTENCE_MISMATCH":
                   (gCatastrophicProtectionFailed?"CATASTROPHIC_FAILED":"NORMAL")));
   string line=
      LUMPRO_CsvEscape(trigger)+";"+
      CsvNum(AccountInfoDouble(ACCOUNT_BALANCE),2)+";"+
      CsvNum(AccountInfoDouble(ACCOUNT_EQUITY),2)+";"+
      CsvNum(GetOwnFloatingPnL(),2)+";"+
      CsvNum(gBasket.basketProfit,2)+";"+
      CsvNum(gBasket.totalVolume,4)+";"+
      CsvNum(gProjectedExposure,4)+";"+
      CsvNum(AccountInfoDouble(ACCOUNT_MARGIN),2)+";"+
      CsvNum(AccountInfoDouble(ACCOUNT_MARGIN_FREE),2)+";"+
      CsvNum(AccountInfoDouble(ACCOUNT_MARGIN_LEVEL),2)+";"+
      CsvNum(gProjectedMarginLevel,2)+";"+
      CsvNum(stopRoom,1)+";"+
      CsvNum(used,2)+";"+
      CsvNum(remaining,2)+";"+
      CsvNum(gDayNet,2)+";"+
      CsvNum(gDailyEffectivePnL,2)+";"+
      safety;
   LUMPRO_TelemetryWriteRaw("RISK_STATE",header,line,false);
  }

void LUMPRO_WriteExecution(string requestId,string intentId,string action,double requestedVolume,double requestedPrice,double requestedSL,double requestedTP,bool orderCheckBool,uint orderCheckRetcode,string orderCheckComment,bool orderSendBool,uint tradeRetcode,string tradeComment,double executedPrice,double executedVolume,ulong dealId,long positionId,double slippagePoints,double slippageMoney,string finalState)
  {
   string header=
      "RequestID;IntentIDPayload;Action;RequestedVolume;RequestedPrice;RequestedSL;RequestedTP;OrderCheckBool;"
      "OrderCheckRetcode;OrderCheckComment;OrderSendBool;TradeRetcode;TradeComment;ExecutedPrice;ExecutedVolume;"
      "DealID;PositionID;SlippagePoints;SlippageMoney;FinalState";
   string line=
      LUMPRO_CsvEscape(requestId)+";"+
      LUMPRO_CsvEscape(intentId)+";"+
      LUMPRO_CsvEscape(action)+";"+
      CsvNum(requestedVolume,4)+";"+
      CsvNum(requestedPrice,_Digits)+";"+
      CsvNum(requestedSL,_Digits)+";"+
      CsvNum(requestedTP,_Digits)+";"+
      IntegerToString((int)orderCheckBool)+";"+
      IntegerToString((int)orderCheckRetcode)+";"+
      LUMPRO_CsvEscape(orderCheckComment)+";"+
      IntegerToString((int)orderSendBool)+";"+
      IntegerToString((int)tradeRetcode)+";"+
      LUMPRO_CsvEscape(tradeComment)+";"+
      CsvNum(executedPrice,_Digits)+";"+
      CsvNum(executedVolume,4)+";"+
      StringFormat("%I64u",dealId)+";"+
      StringFormat("%I64d",positionId)+";"+
      CsvNum(slippagePoints,2)+";"+
      CsvNum(slippageMoney,2)+";"+
      LUMPRO_CsvEscape(finalState);
   LUMPRO_TelemetryWriteRaw("EXECUTION",header,line,true);
  }

void LUMPRO_WritePositionManagement(string action,string scope,ulong ticket,double requestedSL,double requestedTP,uint retcode,string finalState,string detail)
  {
   string header=
      "Action;Scope;PositionTicket;RequestedSL;RequestedTP;ResultRetcode;PeakNetPnL;ProtectedPnL;"
      "EmergencyState;FinalState;Detail";
   string line=
      LUMPRO_CsvEscape(action)+";"+
      LUMPRO_CsvEscape(scope)+";"+
      StringFormat("%I64u",ticket)+";"+
      CsvNum(requestedSL,_Digits)+";"+
      CsvNum(requestedTP,_Digits)+";"+
      IntegerToString((int)retcode)+";"+
      CsvNum(gPeakNetMoney,2)+";"+
      CsvNum(gMoneyFloor,2)+";"+
      (gEmergencyExitPending?"PENDING":"NORMAL")+";"+
      LUMPRO_CsvEscape(finalState)+";"+
      LUMPRO_CsvEscape(detail);
   LUMPRO_TelemetryWriteRaw("POSITION_MANAGEMENT",header,line,true);
  }

bool LUMPRO_IsBasketPositionId(long positionId)
  {
   if(positionId==0) return false;
   for(int i=0;i<gLegCount;i++)
      if(gLegs[i].positionId==positionId) return true;
   return false;
  }

void LUMPRO_BasketCosts(double &commission,double &swap)
  {
   commission=0.0;
   swap=0.0;
   datetime from=(gContract.active?gContract.basketStart:gBasket.basketStart);
   if(from<=0) return;
   datetime to=TimeCurrent();
   if(!HistorySelect(from,to)) return;
   int total=HistoryDealsTotal();
   for(int i=0;i<total;i++)
     {
      ulong deal=HistoryDealGetTicket(i);
      if(deal==0) continue;
      if(HistoryDealGetString(deal,DEAL_SYMBOL)!=_Symbol) continue;
      if((ulong)HistoryDealGetInteger(deal,DEAL_MAGIC)!=InpMagicNumber) continue;
      long pid=(long)HistoryDealGetInteger(deal,DEAL_POSITION_ID);
      if(gLegCount>0 && !LUMPRO_IsBasketPositionId(pid)) continue;
      ENUM_DEAL_TYPE dt=(ENUM_DEAL_TYPE)HistoryDealGetInteger(deal,DEAL_TYPE);
      if(dt!=DEAL_TYPE_BUY && dt!=DEAL_TYPE_SELL) continue;
      commission+=HistoryDealGetDouble(deal,DEAL_COMMISSION);
      swap+=HistoryDealGetDouble(deal,DEAL_SWAP);
     }
  }

void LUMPRO_ResetBasketResearchMetrics()
  {
   gBasketNewsEvents=0;
   gBasketNewsBlocks=0;
   gBasketThesisBlocks=0;
   gBasketRiskBlocks=0;
   for(int i=0;i<LUMPRO_MAX_LEGS;i++)
     {
      gStageMAE[i]=0.0;
      gStageMFE[i]=0.0;
     }
  }

void LUMPRO_UpdateStageExcursions()
  {
   if(!gBasket.active) return;
   int stage=gBasket.recoveryLevel;
   if(stage<0) stage=0;
   if(stage>=LUMPRO_MAX_LEGS) stage=LUMPRO_MAX_LEGS-1;
   if(gBasket.basketProfit<0.0)
     {
      double adverse=-gBasket.basketProfit;
      if(adverse>gStageMAE[stage]) gStageMAE[stage]=adverse;
     }
   else if(gBasket.basketProfit>0.0)
     {
      if(gBasket.basketProfit>gStageMFE[stage]) gStageMFE[stage]=gBasket.basketProfit;
     }
  }

void LUMPRO_WriteBasketSummary(string reason,double realized,long durationSec,int prevPositions)
  {
   double totalExecuted=RecordedLegTotalVolume();
   int maxLevel=(gContract.active?gContract.recoveryLevel:gBasket.recoveryLevel);
   double commission=0.0,swap=0.0;
   LUMPRO_BasketCosts(commission,swap);

   string header=
      "OpenTime;CloseTime;Direction;MaxRecoveryLevel;Legs;TotalVolumeExecuted;WorstMAE;BestMFE;FinalNetPnL;"
      "Commission;Swap;DurationSec;NewsEventsEncountered;RecoveriesBlockedByNews;RecoveriesBlockedByThesis;"
      "RecoveriesBlockedByRisk;ExitReason;BasketConfigHash;BasketRunID;"
      "MAE_L0;MFE_L0;MAE_AFTER_L1;MFE_AFTER_L1;MAE_AFTER_L2;MFE_AFTER_L2;"
      "MAE_AFTER_L3;MFE_AFTER_L3;MAE_AFTER_L4;MFE_AFTER_L4;MAE_AFTER_L5;MFE_AFTER_L5;MAE_AFTER_L6;MFE_AFTER_L6";

   string line=
      TimeToString(gContract.active?gContract.basketStart:gBasket.basketStart,TIME_DATE|TIME_SECONDS)+";"+
      TimeToString(TimeCurrent(),TIME_DATE|TIME_SECONDS)+";"+
      (gBasket.direction==POSITION_TYPE_BUY?"BUY":"SELL")+";"+
      IntegerToString(maxLevel)+";"+
      IntegerToString(prevPositions)+";"+
      CsvNum(totalExecuted,4)+";"+
      CsvNum(gBasket.maxAdverseExcursion,2)+";"+
      CsvNum(gBasket.maxFavorableExcursion,2)+";"+
      CsvNum(realized,2)+";"+
      CsvNum(commission,2)+";"+
      CsvNum(swap,2)+";"+
      IntegerToString((int)durationSec)+";"+
      IntegerToString(gBasketNewsEvents)+";"+
      IntegerToString(gBasketNewsBlocks)+";"+
      IntegerToString(gBasketThesisBlocks)+";"+
      IntegerToString(gBasketRiskBlocks)+";"+
      LUMPRO_CsvEscape(reason)+";"+
      (gContract.active?gContract.configHash:gCurrentConfigHash)+";"+
      gRunID+";"+
      CsvNum(gStageMAE[0],2)+";"+CsvNum(gStageMFE[0],2)+";"+
      CsvNum(gStageMAE[1],2)+";"+CsvNum(gStageMFE[1],2)+";"+
      CsvNum(gStageMAE[2],2)+";"+CsvNum(gStageMFE[2],2)+";"+
      CsvNum(gStageMAE[3],2)+";"+CsvNum(gStageMFE[3],2)+";"+
      CsvNum(gStageMAE[4],2)+";"+CsvNum(gStageMFE[4],2)+";"+
      CsvNum(gStageMAE[5],2)+";"+CsvNum(gStageMFE[5],2)+";"+
      CsvNum(gStageMAE[6],2)+";"+CsvNum(gStageMFE[6],2);

   LUMPRO_TelemetryWriteRaw("BASKET_SUMMARY",header,line,true);
  }

//+------------------------------------------------------------------+
//| LUMERA PRO - Contrato congelado / persistencia / pos-condicoes    |
//+------------------------------------------------------------------+
void ResetContract(BasketContractSnapshot &c)
  {
   ZeroMemory(c);
   c.active=false;
   c.initialDirection=POSITION_TYPE_BUY;
   c.gridMode=RECOVERY_GRID_ATR;
   c.basketStopMode=BASKET_STOP_DISABLED;
   c.recoveryRiskCapMode=RECOVERY_RISK_CAP_MONEY;
   c.trailUnit=TRAIL_UNIT_MONEY;
   c.fillingMode=ORDER_FILLING_IOC;
   c.thesisState=RECOVERY_THESIS_VALID;
  }

uint Fnv1a32(const string s)
  {
   uint h=2166136261;
   int n=StringLen(s);
   for(int i=0;i<n;i++)
     {
      h^=(uint)StringGetCharacter(s,i);
      h*=16777619;
     }
   return h;
  }

string BuildCurrentConfigHash()
  {
   string s=StringFormat(
      "sym=%s|magic=%I64u|buy=%d|sell=%d|lot=%.8f|mult=%.8f|maxrec=%d|gmode=%d|gfix=%d|gatr=%.8f|gmin=%d|gmax=%d|"
      "tp0=%d|tpb=%d|elastic=%d|trailunit=%d|dt=%d|ta=%d|td=%d|ts=%d|bdt=%d|bta=%d|btd=%d|bts=%d|minlock=%d|"
      "tam=%.8f|tdm=%.8f|tsm=%.8f|btam=%.8f|btdm=%.8f|btsm=%.8f|minlm=%.8f|tmin=%d|trendmode=%d|ema=%d|tcb=%d|atr=%d|"
      "swing=%d|liqlook=%d|exf=%d|exs=%d|equalatr=%.8f|equalmin=%d|swmin=%.8f|swmax=%.8f|near=%.8f|minliq=%.8f|"
      "flowlook=%d|tickvol=%d|vollb=%d|volfull=%.8f|minflow=%.8f|dom=%.8f|mincomb=%.8f|stopmode=%d|stoppct=%.8f|stopmoney=%.8f|stoppts=%d|"
      "dailyloss=%.8f|minmargin=%.8f|maxvol=%.8f|maxspread=%.8f|minroom=%.8f|acctdd=%.8f|rcmode=%d|rcmoney=%.8f|rcpct=%.8f|cat=%d|"
      "session=%d|afteropen=%d|beforeclose=%d|forceclose=%d|forcebefore=%d|mktwin=%d|blackout=%s|news=%d|nb=%d|na=%d|nimp=%d|testerNewsBypass=%d|shock=%.8f|exitfallback=%.8f|dev=%d",
      _Symbol,InpMagicNumber,(int)InpAllowBuy,(int)InpAllowSell,InpInitialLot,InpMultiplier,InpMaxRecoveryLevels,(int)InpRecoveryGridMode,
      InpGridDistancePoints,InpGridATRMultiplier,InpGridMinPoints,InpGridMaxPoints,InpInitialTPPoints,InpBasketTPPoints,(int)InpUseElasticTP,(int)InpTrailUnit,
      (int)InpUseDynamicTrailing,InpTrailingActivationPoints,InpTrailingPoints,InpTrailingStepPoints,(int)InpUseBasketDynamicTrailing,
      InpBasketTrailActivationPoints,InpBasketTrailingPoints,InpBasketTrailingStepPoints,InpMinLockPoints,InpTrailActivationMoney,InpTrailDistanceMoney,
      InpTrailStepMoney,InpBasketTrailActivationMoney,InpBasketTrailDistanceMoney,InpBasketTrailStepMoney,InpMinLockMoney,InpTrailMinDistancePoints,
      (int)InpTrendFilterMode,InpTrendEMAPeriod,InpTrendConfirmBars,InpATRPeriod,InpSwingDepth,InpLiquidityLookback,InpExtremeLookbackFast,InpExtremeLookbackSlow,
      InpEqualLiquidityATR,InpEqualLiquidityMinPoints,InpSweepMinATR,InpSweepMaxATR,InpLiquidityNearATR,InpMinEntryLiquidityScore,InpFlowLookback,(int)InpUseTickVolume,
      InpVolumeLookback,InpVolumeFullScoreRatio,InpMinFlowScore,InpFlowDominance,InpMinCombinedScore,(int)InpBasketStopMode,InpBasketStopPercent,InpBasketStopMoney,
      InpBasketStopPoints,InpDailyLossLimitPct,InpMinMarginLevelPct,InpMaxBasketVolume,InpMaxSpreadATRPercent,InpMinStopRoomGrids,InpMaxAccountFloatingLossPct,
      (int)InpRecoveryRiskCapMode,InpRecoveryRiskCapMoney,InpRecoveryRiskCapPercent,(int)InpRequireCatastrophicBrokerStop,(int)InpUseSessionFilter,
      InpBlockMinutesAfterOpen,InpBlockMinutesBeforeClose,(int)InpForceCloseBeforeSessionEnd,InpForceCloseMinutesBefore,(int)InpUseMarketWindowFilter,
      InpBlackoutWindowsGMT,(int)InpUseNewsFilter,InpMinutesBeforeNews,InpMinutesAfterNews,(int)InpMinNewsImportance,(int)InpTesterAllowNewsBypass,InpRecoveryShockATRMultiplier,InpEstimatedExitCostPerLotFallback,InpDeviationPoints);
   s+=StringFormat("|extmode=%d|extsource=%d|endpoint=%s|poll=%d|stale=%d|directFast=%d|directSlow=%d|directTTL=%d|directMinHealthy=%d|"
                   "timeout=%d|fed=%d|bls=%d|bea=%d|gdelt=%d|kitco=%d|benz=%d|benzcfg=%d|te=%d|tecfg=%d|fxs=%d|fxscfg=%d|fxsitem=%s|"
                   "replay=%s|telemetry=%d|telemetryRequired=%d|maxmb=%d|schema=%s",
                   (int)InpExternalNewsMode,(int)InpExternalNewsSourceMode,InpExternalNewsEndpoint,
                   InpExternalNewsPollSeconds,InpExternalNewsStaleSeconds,InpDirectBreakingPollSeconds,InpDirectOfficialPollSeconds,
                   InpDirectWatchTTLSeconds,InpDirectMinHealthyProviders,InpExternalNewsTimeoutMs,
                   (int)InpNewsUseFedMonetary,(int)InpNewsUseBlsLatest,(int)InpNewsUseBeaReleases,(int)InpNewsUseGdelt,(int)InpNewsUseKitco,
                   (int)InpNewsUseBenzinga,(int)(StringLen(InpBenzingaApiKey)>0),
                   (int)InpNewsUseTradingEconomics,(int)(StringLen(InpTradingEconomicsApiKey)>0),
                   (int)InpNewsUseFxStreet,(int)(StringLen(InpFxStreetClientKey)>0),InpFxStreetItem,
                   InpHistoricalNewsReplayFile,(int)InpEnableCsvTelemetry,(int)InpTelemetryRequiredForTrading,
                   InpTelemetryMaxFileMB,LUMPRO_SCHEMA_VERSION);
   return StringFormat("%08X",Fnv1a32(s));
  }

string StateFileName()
  {
   string srv=AccountInfoString(ACCOUNT_SERVER);
   StringReplace(srv,"\\","_"); StringReplace(srv,"/","_"); StringReplace(srv,":","_"); StringReplace(srv," ","_");
   string sym=_Symbol; StringReplace(sym,"/","_"); StringReplace(sym,"\\","_");
   string ah=(gAccountHash!=""?gAccountHash:LUMPRO_AccountHash());
   return StringFormat("LUMPRO_STATE_%s_%s_%s_%I64u.dat",ah,srv,sym,InpMagicNumber);
  }

string SafeField(string s)
  { StringReplace(s,"|","_"); StringReplace(s,"\r","_"); StringReplace(s,"\n","_"); return s; }

void CaptureOpenLegs()
  {
   gLegCount=0;
   for(int i=0;i<LUMPRO_MAX_LEGS;i++) ZeroMemory(gLegs[i]);
   for(int i=0;i<PositionsTotal() && gLegCount<LUMPRO_MAX_LEGS;i++)
     {
      string sym=PositionGetSymbol(i);
      if(sym!=_Symbol) continue;
      if((ulong)PositionGetInteger(POSITION_MAGIC)!=InpMagicNumber) continue;
      BasketLegRecord r;
      ZeroMemory(r);
      r.ticket=(ulong)PositionGetInteger(POSITION_TICKET);
      r.positionId=(long)PositionGetInteger(POSITION_IDENTIFIER);
      r.dealTicket=0;
      r.direction=(ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE);
      r.volume=PositionGetDouble(POSITION_VOLUME);
      r.fillPrice=PositionGetDouble(POSITION_PRICE_OPEN);
      r.fillTime=(datetime)PositionGetInteger(POSITION_TIME);
      if(HistorySelect(r.fillTime-60,TimeCurrent()+60))
        {
         for(int d=HistoryDealsTotal()-1;d>=0;d--)
           {
            ulong dt=HistoryDealGetTicket(d); if(dt==0) continue;
            if((long)HistoryDealGetInteger(dt,DEAL_POSITION_ID)!=r.positionId) continue;
            if((ulong)HistoryDealGetInteger(dt,DEAL_MAGIC)!=InpMagicNumber) continue;
            ENUM_DEAL_ENTRY en=(ENUM_DEAL_ENTRY)HistoryDealGetInteger(dt,DEAL_ENTRY);
            if(en==DEAL_ENTRY_IN || en==DEAL_ENTRY_INOUT) { r.dealTicket=dt; break; }
           }
        }
      gLegs[gLegCount++]=r;
     }
   // Sequencia L0/L1/... e autoridade cronologica reconstruivel.
   for(int a=0;a<gLegCount-1;a++)
      for(int b=a+1;b<gLegCount;b++)
         if(gLegs[b].fillTime<gLegs[a].fillTime || (gLegs[b].fillTime==gLegs[a].fillTime && gLegs[b].positionId<gLegs[a].positionId))
           { BasketLegRecord tmp=gLegs[a]; gLegs[a]=gLegs[b]; gLegs[b]=tmp; }
   for(int i=0;i<gLegCount;i++) gLegs[i].level=i;
  }

bool PersistBasketState(string reason)
  {
   if(!gContract.active) return true;
   CaptureOpenLegs();
   gContract.recoveryLevel=gBasket.recoveryLevel;
   gContract.basketStart=gBasket.basketStart;
   gContract.lastRecovery=gBasket.lastRecovery;
   gContract.peakProfit=MathMax(gContract.peakProfit,gBasket.maxFavorableExcursion);
   gContract.singleTrailActive=gSingleDynamicTrailActive;
   gContract.basketTrailActive=gBasketDynamicTrailActive;
   gContract.peakNetMoney=gPeakNetMoney; gContract.moneyFloor=gMoneyFloor; gContract.lastCommittedMoneyPeak=gLastCommittedMoneyPeak; gContract.moneyTrailActive=gMoneyTrailActive;

   string payload="";
   payload+="CONTRACT|"+(gContract.active?"1":"0")+"|"+StringFormat("%I64u",gContract.basketId)+"|"+StringFormat("%I64d",gContract.accountLogin)+"|"+
            SafeField(gContract.server)+"|"+SafeField(gContract.symbol)+"|"+StringFormat("%I64u",gContract.magic)+"|"+SafeField(gContract.eaVersion)+"|"+gContract.configHash+"|"+
            IntegerToString((int)gContract.initialDirection)+"|"+DoubleToString(gContract.initialFillPrice,10)+"|"+StringFormat("%I64d",(long)gContract.initialFillTime)+"|"+
            IntegerToString((int)gContract.gridMode)+"|"+IntegerToString(gContract.gridDistancePoints)+"|"+DoubleToString(gContract.gridATRMultiplier,10)+"|"+
            IntegerToString(gContract.gridMinPoints)+"|"+IntegerToString(gContract.gridMaxPoints)+"|"+DoubleToString(gContract.multiplier,10)+"|"+IntegerToString(gContract.maxRecoveryLevels)+"|"+
            IntegerToString((int)gContract.basketStopMode)+"|"+DoubleToString(gContract.basketStopConfiguredValue,10)+"|"+DoubleToString(gContract.basketRiskBudgetMoney,10)+"|"+
            IntegerToString((int)gContract.recoveryRiskCapMode)+"|"+DoubleToString(gContract.recoveryRiskCapMoney,10)+"|"+DoubleToString(gContract.recoveryRiskCapPercent,10)+"|"+
            DoubleToString(gContract.maxBasketVolume,10)+"|"+DoubleToString(gContract.minStopRoomGrids,10)+"|"+DoubleToString(gContract.minMarginLevelPct,10)+"|"+DoubleToString(gContract.maxSpreadATRPercent,10)+"|"+(gContract.catastrophicRequired?"1":"0")+"|"+IntegerToString(gContract.initialTPPoints)+"|"+IntegerToString(gContract.basketTPPoints)+"|"+
            (gContract.useElasticTP?"1":"0")+"|"+IntegerToString((int)gContract.trailUnit)+"|"+(gContract.useDynamicTrailing?"1":"0")+"|"+IntegerToString(gContract.trailActivationPoints)+"|"+
            IntegerToString(gContract.trailingPoints)+"|"+IntegerToString(gContract.trailingStepPoints)+"|"+(gContract.useBasketDynamicTrailing?"1":"0")+"|"+IntegerToString(gContract.basketTrailActivationPoints)+"|"+
            IntegerToString(gContract.basketTrailingPoints)+"|"+IntegerToString(gContract.basketTrailingStepPoints)+"|"+IntegerToString(gContract.minLockPoints)+"|"+
            DoubleToString(gContract.trailActivationMoney,10)+"|"+DoubleToString(gContract.trailDistanceMoney,10)+"|"+DoubleToString(gContract.trailStepMoney,10)+"|"+
            DoubleToString(gContract.basketTrailActivationMoney,10)+"|"+DoubleToString(gContract.basketTrailDistanceMoney,10)+"|"+DoubleToString(gContract.basketTrailStepMoney,10)+"|"+
            DoubleToString(gContract.minLockMoney,10)+"|"+IntegerToString(gContract.trailMinDistancePoints)+"|"+IntegerToString(gContract.deviationPoints)+"|"+IntegerToString((int)gContract.fillingMode)+"|"+
            (gContract.useNewsFilter?"1":"0")+"|"+IntegerToString(gContract.minutesBeforeNews)+"|"+IntegerToString(gContract.minutesAfterNews)+"|"+IntegerToString((int)gContract.minNewsImportance)+"|"+
            (gContract.useSessionFilter?"1":"0")+"|"+IntegerToString(gContract.blockMinutesAfterOpen)+"|"+IntegerToString(gContract.blockMinutesBeforeClose)+"|"+(gContract.forceCloseBeforeSessionEnd?"1":"0")+"|"+
            IntegerToString(gContract.forceCloseMinutesBefore)+"|"+(gContract.useMarketWindowFilter?"1":"0")+"|"+SafeField(gContract.blackoutWindowsGMT)+"|"+(gContract.testerAllowNewsBypass?"1":"0")+"|"+DoubleToString(gContract.recoveryShockATRMultiplier,10)+"|"+DoubleToString(gContract.estimatedExitCostPerLotFallback,10)+"\n";
   payload+="RUNTIME|"+IntegerToString(gContract.recoveryLevel)+"|"+StringFormat("%I64d",(long)gContract.basketStart)+"|"+StringFormat("%I64d",(long)gContract.lastRecovery)+"|"+
            DoubleToString(gContract.peakProfit,10)+"|"+(gContract.singleTrailActive?"1":"0")+"|"+(gContract.basketTrailActive?"1":"0")+"|"+
            IntegerToString((int)gContract.thesisState)+"|"+IntegerToString(gContract.thesisConfirmCount)+"|"+DoubleToString(gContract.catastrophicStopPrice,10)+"|"+(gContract.catastrophicConfirmed?"1":"0")+"|"+
            DoubleToString(gContract.peakNetMoney,10)+"|"+DoubleToString(gContract.moneyFloor,10)+"|"+DoubleToString(gContract.lastCommittedMoneyPeak,10)+"|"+(gContract.moneyTrailActive?"1":"0")+"|"+
            DoubleToString(gBasket.maxAdverseExcursion,10)+"|"+DoubleToString(gBasket.maxFavorableExcursion,10)+"\n";
   payload+="SIGNAL|"+StringFormat("%I64d",(long)gLastSignal.signalBar)+"|"+StringFormat("%I64d",(long)gLastSignal.activationBar)+"|"+IntegerToString(gLastSignal.direction)+"|"+
            DoubleToString(gLastSignal.liquidityLevel,10)+"|"+DoubleToString(gLastSignal.liquidityScore,10)+"|"+DoubleToString(gLastSignal.buyFlowScore,10)+"|"+
            DoubleToString(gLastSignal.sellFlowScore,10)+"|"+DoubleToString(gLastSignal.combinedScore,10)+"|"+DoubleToString(gLastSignal.atr,10)+"|"+DoubleToString(gLastSignal.spread,10)+"|"+SafeField(gLastSignal.liquidityType)+"\n";
   payload+="RESEARCH|"+IntegerToString(gBasketNewsEvents)+"|"+IntegerToString(gBasketNewsBlocks)+"|"+IntegerToString(gBasketThesisBlocks)+"|"+IntegerToString(gBasketRiskBlocks);
   for(int rs=0;rs<7;rs++)
      payload+="|"+DoubleToString(gStageMAE[rs],10)+"|"+DoubleToString(gStageMFE[rs],10);
   payload+="\n";
   payload+="LEGS|"+IntegerToString(gLegCount)+"\n";
   for(int i=0;i<gLegCount;i++)
      payload+="LEG|"+IntegerToString(gLegs[i].level)+"|"+StringFormat("%I64u",gLegs[i].ticket)+"|"+StringFormat("%I64d",gLegs[i].positionId)+"|"+StringFormat("%I64u",gLegs[i].dealTicket)+"|"+
               IntegerToString((int)gLegs[i].direction)+"|"+DoubleToString(gLegs[i].volume,10)+"|"+DoubleToString(gLegs[i].fillPrice,10)+"|"+StringFormat("%I64d",(long)gLegs[i].fillTime)+"\n";

   uint sum=Fnv1a32(payload);
   string content="LUMPRO_STATE|"+IntegerToString(LUMPRO_STATE_SCHEMA)+"|"+StringFormat("%08X",sum)+"\n"+payload;
   string fn=StateFileName(),tmp=fn+".tmp";
   ResetLastError();
   int h=FileOpen(tmp,FILE_WRITE|FILE_TXT|FILE_ANSI|FILE_COMMON);
   if(h==INVALID_HANDLE)
     { LogEvent("STATE_PERSIST_FAILED","Reason=OPEN_TMP | Error="+IntegerToString(GetLastError())); return false; }
   FileWriteString(h,content); FileFlush(h); FileClose(h);
   // Commit atomico best-effort: o arquivo valido anterior permanece se o move falhar.
   ResetLastError();
   if(!FileMove(tmp,FILE_COMMON,fn,FILE_COMMON|FILE_REWRITE))
     { LogEvent("STATE_PERSIST_FAILED","Reason=MOVE | Error="+IntegerToString(GetLastError())); return false; }
   gPersistenceState=PERSIST_OK;
   if(InpVerboseLogs) LogEvent("STATE_PERSISTED","Reason="+reason+" | ConfigHash="+gContract.configHash+" | Legs="+IntegerToString(gLegCount));
   return true;
  }

bool ParseBool(string s) { return (s=="1" || s=="true" || s=="TRUE"); }

bool LoadPersistedBasketState()
  {
   ResetContract(gContract); gLegCount=0; gPersistenceState=PERSIST_NONE;
   string fn=StateFileName();
   if(!FileIsExist(fn,FILE_COMMON)) return false;
   int h=FileOpen(fn,FILE_READ|FILE_TXT|FILE_ANSI|FILE_COMMON);
   if(h==INVALID_HANDLE) { gPersistenceState=PERSIST_MISMATCH; return false; }
   string lines[]; int n=0;
   while(!FileIsEnding(h)) { string l=FileReadString(h); ArrayResize(lines,n+1); lines[n++]=l; }
   FileClose(h);
   while(n>0 && lines[n-1]=="") n--;
   if(n<6) { gPersistenceState=PERSIST_MISMATCH; return false; }
   string hdr[]; int hn=StringSplit(lines[0],'|',hdr);
   if(hn<3 || hdr[0]!="LUMPRO_STATE" || (int)StringToInteger(hdr[1])!=LUMPRO_STATE_SCHEMA) { gPersistenceState=PERSIST_MISMATCH; return false; }
   string payload=""; for(int i=1;i<n;i++) payload+=lines[i]+"\n";
   if(StringFormat("%08X",Fnv1a32(payload))!=hdr[2]) { gPersistenceState=PERSIST_MISMATCH; LogEvent("STATE_MISMATCH","Reason=CHECKSUM"); return false; }

   string a[]; int c=StringSplit(lines[1],'|',a); if(c<67 || a[0]!="CONTRACT") { gPersistenceState=PERSIST_MISMATCH; return false; }
   int k=1;
   gContract.active=ParseBool(a[k++]); gContract.basketId=(ulong)StringToInteger(a[k++]); gContract.accountLogin=(long)StringToInteger(a[k++]);
   gContract.server=a[k++]; gContract.symbol=a[k++]; gContract.magic=(ulong)StringToInteger(a[k++]); gContract.eaVersion=a[k++]; gContract.configHash=a[k++];
   gContract.initialDirection=(ENUM_POSITION_TYPE)StringToInteger(a[k++]); gContract.initialFillPrice=StringToDouble(a[k++]); gContract.initialFillTime=(datetime)StringToInteger(a[k++]);
   gContract.gridMode=(ENUM_RECOVERY_GRID_MODE)StringToInteger(a[k++]); gContract.gridDistancePoints=(int)StringToInteger(a[k++]); gContract.gridATRMultiplier=StringToDouble(a[k++]);
   gContract.gridMinPoints=(int)StringToInteger(a[k++]); gContract.gridMaxPoints=(int)StringToInteger(a[k++]); gContract.multiplier=StringToDouble(a[k++]); gContract.maxRecoveryLevels=(int)StringToInteger(a[k++]);
   gContract.basketStopMode=(ENUM_BASKET_STOP_MODE)StringToInteger(a[k++]); gContract.basketStopConfiguredValue=StringToDouble(a[k++]); gContract.basketRiskBudgetMoney=StringToDouble(a[k++]);
   gContract.recoveryRiskCapMode=(ENUM_RECOVERY_RISK_CAP_MODE)StringToInteger(a[k++]); gContract.recoveryRiskCapMoney=StringToDouble(a[k++]); gContract.recoveryRiskCapPercent=StringToDouble(a[k++]);
   gContract.maxBasketVolume=StringToDouble(a[k++]); gContract.minStopRoomGrids=StringToDouble(a[k++]); gContract.minMarginLevelPct=StringToDouble(a[k++]); gContract.maxSpreadATRPercent=StringToDouble(a[k++]); gContract.catastrophicRequired=ParseBool(a[k++]); gContract.initialTPPoints=(int)StringToInteger(a[k++]); gContract.basketTPPoints=(int)StringToInteger(a[k++]);
   gContract.useElasticTP=ParseBool(a[k++]); gContract.trailUnit=(ENUM_TRAIL_UNIT)StringToInteger(a[k++]); gContract.useDynamicTrailing=ParseBool(a[k++]);
   gContract.trailActivationPoints=(int)StringToInteger(a[k++]); gContract.trailingPoints=(int)StringToInteger(a[k++]); gContract.trailingStepPoints=(int)StringToInteger(a[k++]);
   gContract.useBasketDynamicTrailing=ParseBool(a[k++]); gContract.basketTrailActivationPoints=(int)StringToInteger(a[k++]); gContract.basketTrailingPoints=(int)StringToInteger(a[k++]);
   gContract.basketTrailingStepPoints=(int)StringToInteger(a[k++]); gContract.minLockPoints=(int)StringToInteger(a[k++]); gContract.trailActivationMoney=StringToDouble(a[k++]);
   gContract.trailDistanceMoney=StringToDouble(a[k++]); gContract.trailStepMoney=StringToDouble(a[k++]); gContract.basketTrailActivationMoney=StringToDouble(a[k++]);
   gContract.basketTrailDistanceMoney=StringToDouble(a[k++]); gContract.basketTrailStepMoney=StringToDouble(a[k++]); gContract.minLockMoney=StringToDouble(a[k++]);
   gContract.trailMinDistancePoints=(int)StringToInteger(a[k++]); gContract.deviationPoints=(int)StringToInteger(a[k++]); gContract.fillingMode=(ENUM_ORDER_TYPE_FILLING)StringToInteger(a[k++]);
   gContract.useNewsFilter=ParseBool(a[k++]); gContract.minutesBeforeNews=(int)StringToInteger(a[k++]); gContract.minutesAfterNews=(int)StringToInteger(a[k++]);
   gContract.minNewsImportance=(ENUM_CALENDAR_EVENT_IMPORTANCE)StringToInteger(a[k++]); gContract.useSessionFilter=ParseBool(a[k++]); gContract.blockMinutesAfterOpen=(int)StringToInteger(a[k++]);
   gContract.blockMinutesBeforeClose=(int)StringToInteger(a[k++]); gContract.forceCloseBeforeSessionEnd=ParseBool(a[k++]); gContract.forceCloseMinutesBefore=(int)StringToInteger(a[k++]);
   gContract.useMarketWindowFilter=ParseBool(a[k++]); gContract.blackoutWindowsGMT=a[k++]; gContract.testerAllowNewsBypass=ParseBool(a[k++]); gContract.recoveryShockATRMultiplier=StringToDouble(a[k++]); gContract.estimatedExitCostPerLotFallback=StringToDouble(a[k++]);

   string r[]; int rn=StringSplit(lines[2],'|',r); if(rn<17 || r[0]!="RUNTIME") { gPersistenceState=PERSIST_MISMATCH; return false; }
   k=1; gContract.recoveryLevel=(int)StringToInteger(r[k++]); gContract.basketStart=(datetime)StringToInteger(r[k++]); gContract.lastRecovery=(datetime)StringToInteger(r[k++]);
   gContract.peakProfit=StringToDouble(r[k++]); gContract.singleTrailActive=ParseBool(r[k++]); gContract.basketTrailActive=ParseBool(r[k++]);
   gContract.thesisState=(ENUM_RECOVERY_THESIS_STATE)StringToInteger(r[k++]); gContract.thesisConfirmCount=(int)StringToInteger(r[k++]);
   gContract.catastrophicStopPrice=StringToDouble(r[k++]); gContract.catastrophicConfirmed=ParseBool(r[k++]);
   gContract.peakNetMoney=StringToDouble(r[k++]); gContract.moneyFloor=StringToDouble(r[k++]); gContract.lastCommittedMoneyPeak=StringToDouble(r[k++]); gContract.moneyTrailActive=ParseBool(r[k++]);
   double savedMAE=StringToDouble(r[k++]),savedMFE=StringToDouble(r[k++]);

   string s[]; int sn=StringSplit(lines[3],'|',s); if(sn>=12 && s[0]=="SIGNAL")
     { k=1; gLastSignal.signalBar=(datetime)StringToInteger(s[k++]); gLastSignal.activationBar=(datetime)StringToInteger(s[k++]); gLastSignal.direction=(int)StringToInteger(s[k++]);
       gLastSignal.liquidityLevel=StringToDouble(s[k++]); gLastSignal.liquidityScore=StringToDouble(s[k++]); gLastSignal.buyFlowScore=StringToDouble(s[k++]);
       gLastSignal.sellFlowScore=StringToDouble(s[k++]); gLastSignal.combinedScore=StringToDouble(s[k++]); gLastSignal.atr=StringToDouble(s[k++]); gLastSignal.spread=StringToDouble(s[k++]); gLastSignal.liquidityType=s[k++]; }

   LUMPRO_ResetBasketResearchMetrics();
   string rs[]; int rsn=StringSplit(lines[4],'|',rs);
   if(rsn>=19 && rs[0]=="RESEARCH")
     {
      int z=1;
      gBasketNewsEvents=(int)StringToInteger(rs[z++]);
      gBasketNewsBlocks=(int)StringToInteger(rs[z++]);
      gBasketThesisBlocks=(int)StringToInteger(rs[z++]);
      gBasketRiskBlocks=(int)StringToInteger(rs[z++]);
      for(int stage=0;stage<7;stage++)
        {
         gStageMAE[stage]=StringToDouble(rs[z++]);
         gStageMFE[stage]=StringToDouble(rs[z++]);
        }
      gResearchRestored=true;
     }
   else { gPersistenceState=PERSIST_MISMATCH; return false; }

   int li=5; string lh[]; int lhn=StringSplit(lines[li],'|',lh); int expected=(lhn>=2 && lh[0]=="LEGS" ? (int)StringToInteger(lh[1]) : 0); li++;
   for(int i=0;i<expected && li<n && i<LUMPRO_MAX_LEGS;i++,li++)
     { string q[]; int qn=StringSplit(lines[li],'|',q); if(qn<9 || q[0]!="LEG") break; int z=1; BasketLegRecord br; ZeroMemory(br);
       br.level=(int)StringToInteger(q[z++]); br.ticket=(ulong)StringToInteger(q[z++]); br.positionId=(long)StringToInteger(q[z++]); br.dealTicket=(ulong)StringToInteger(q[z++]); br.direction=(ENUM_POSITION_TYPE)StringToInteger(q[z++]);
       br.volume=StringToDouble(q[z++]); br.fillPrice=StringToDouble(q[z++]); br.fillTime=(datetime)StringToInteger(q[z++]); gLegs[gLegCount++]=br; }
   gBasket.maxAdverseExcursion=savedMAE; gBasket.maxFavorableExcursion=savedMFE;
   gPersistenceState=PERSIST_OK;
   return true;
  }

void ClearPersistedBasketState(string reason)
  {
   string fn=StateFileName(); FileDelete(fn,FILE_COMMON); FileDelete(fn+".tmp",FILE_COMMON);
   ResetContract(gContract); gLegCount=0; gPersistenceState=PERSIST_NONE; gCatastrophicProtectionFailed=false;
   LogEvent("STATE_CLEARED","Reason="+reason);
  }

bool ConfirmTradeFill(ulong dealTicket,int direction,double requestedVolume,ulong &positionTicket,double &fillPrice,double &fillVolume,long &positionId)
  {
   positionTicket=0; fillPrice=0.0; fillVolume=0.0; positionId=0;
   if(dealTicket==0 || !HistoryDealSelect(dealTicket)) return false;
   if(HistoryDealGetString(dealTicket,DEAL_SYMBOL)!=_Symbol) return false;
   if((ulong)HistoryDealGetInteger(dealTicket,DEAL_MAGIC)!=InpMagicNumber) return false;
   ENUM_DEAL_TYPE dt=(ENUM_DEAL_TYPE)HistoryDealGetInteger(dealTicket,DEAL_TYPE);
   if(direction>0 && dt!=DEAL_TYPE_BUY) return false;
   if(direction<0 && dt!=DEAL_TYPE_SELL) return false;
   ENUM_DEAL_ENTRY en=(ENUM_DEAL_ENTRY)HistoryDealGetInteger(dealTicket,DEAL_ENTRY);
   if(en!=DEAL_ENTRY_IN && en!=DEAL_ENTRY_INOUT) return false;
   fillPrice=HistoryDealGetDouble(dealTicket,DEAL_PRICE); fillVolume=HistoryDealGetDouble(dealTicket,DEAL_VOLUME);
   positionId=(long)HistoryDealGetInteger(dealTicket,DEAL_POSITION_ID);
   if(fillPrice<=0.0 || fillVolume<=0.0 || positionId==0) return false;
   double minVol=SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_STEP); if(minVol<=0.0) minVol=0.0000001;
   if(fillVolume+minVol*0.5<requestedVolume && trade.ResultRetcode()!=TRADE_RETCODE_DONE_PARTIAL) return false;
   for(int i=0;i<PositionsTotal();i++)
     {
      string sym=PositionGetSymbol(i); if(sym!=_Symbol) continue;
      if((ulong)PositionGetInteger(POSITION_MAGIC)!=InpMagicNumber) continue;
      if((long)PositionGetInteger(POSITION_IDENTIFIER)!=positionId) continue;
      ENUM_POSITION_TYPE pt=(ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE);
      if((direction>0 && pt!=POSITION_TYPE_BUY) || (direction<0 && pt!=POSITION_TYPE_SELL)) return false;
      positionTicket=(ulong)PositionGetInteger(POSITION_TICKET);
      return true;
     }
   return false;
  }

void MarkExecutionPending(bool initial,int direction,int positionsBefore,double requestedVolume,ulong dealTicket,const SignalContext &sig)
  {
   gExecutionPending=true; gPendingInitial=initial; gPendingDirection=direction; gPendingPositionsBefore=positionsBefore;
   gPendingRequestedVolume=requestedVolume; gPendingSentTime=TimeCurrent(); gPendingDealTicket=dealTicket; gPendingSignal=sig;
   gExpectedPositions=positionsBefore+1; gOrderSentTime=TimeCurrent();
  }

bool FreezeBasketContractFromConfirmedL0(ulong dealTicket,ulong positionTicket,double fillPrice,double fillVolume)
  {
   if(gContract.active) return true;
   ResetContract(gContract);
   gContract.active=true;
   long pid=0; if(PositionSelectByTicket(positionTicket)) pid=(long)PositionGetInteger(POSITION_IDENTIFIER);
   gContract.basketId=(pid>0 ? (ulong)pid : (ulong)TimeCurrent());
   gContract.accountLogin=(long)AccountInfoInteger(ACCOUNT_LOGIN); gContract.server=AccountInfoString(ACCOUNT_SERVER); gContract.symbol=_Symbol; gContract.magic=InpMagicNumber;
   gContract.eaVersion=LUMPRO_EA_VERSION; gContract.configHash=gCurrentConfigHash;
   gContract.initialDirection=(gPendingDirection>0?POSITION_TYPE_BUY:POSITION_TYPE_SELL); gContract.initialFillPrice=fillPrice; gContract.initialFillTime=TimeCurrent();
   if(dealTicket>0 && HistoryDealSelect(dealTicket)) gContract.initialFillTime=(datetime)HistoryDealGetInteger(dealTicket,DEAL_TIME);
   gContract.gridMode=InpRecoveryGridMode; gContract.gridDistancePoints=InpGridDistancePoints; gContract.gridATRMultiplier=InpGridATRMultiplier; gContract.gridMinPoints=InpGridMinPoints; gContract.gridMaxPoints=InpGridMaxPoints;
   gContract.multiplier=InpMultiplier; gContract.maxRecoveryLevels=InpMaxRecoveryLevels; gContract.basketStopMode=InpBasketStopMode;
   if(InpBasketStopMode==BASKET_STOP_EQUITY_PERCENT) { gContract.basketStopConfiguredValue=InpBasketStopPercent; gContract.basketRiskBudgetMoney=AccountInfoDouble(ACCOUNT_EQUITY)*InpBasketStopPercent/100.0; }
   else if(InpBasketStopMode==BASKET_STOP_MONEY) { gContract.basketStopConfiguredValue=InpBasketStopMoney; gContract.basketRiskBudgetMoney=InpBasketStopMoney; }
   else if(InpBasketStopMode==BASKET_STOP_POINTS_FROM_WORST) { gContract.basketStopConfiguredValue=InpBasketStopPoints; gContract.basketRiskBudgetMoney=0.0; }
   else { gContract.basketStopConfiguredValue=0.0; gContract.basketRiskBudgetMoney=0.0; }
   gContract.recoveryRiskCapMode=InpRecoveryRiskCapMode; gContract.recoveryRiskCapPercent=InpRecoveryRiskCapPercent;
   gContract.recoveryRiskCapMoney=(InpRecoveryRiskCapMode==RECOVERY_RISK_CAP_EQUITY_PERCENT ? AccountInfoDouble(ACCOUNT_EQUITY)*InpRecoveryRiskCapPercent/100.0 : InpRecoveryRiskCapMoney);
   gContract.maxBasketVolume=InpMaxBasketVolume; gContract.minStopRoomGrids=InpMinStopRoomGrids; gContract.minMarginLevelPct=InpMinMarginLevelPct; gContract.maxSpreadATRPercent=InpMaxSpreadATRPercent; gContract.catastrophicRequired=InpRequireCatastrophicBrokerStop;
   gContract.initialTPPoints=InpInitialTPPoints; gContract.basketTPPoints=InpBasketTPPoints; gContract.useElasticTP=InpUseElasticTP; gContract.trailUnit=InpTrailUnit;
   gContract.useDynamicTrailing=InpUseDynamicTrailing; gContract.trailActivationPoints=InpTrailingActivationPoints; gContract.trailingPoints=InpTrailingPoints; gContract.trailingStepPoints=InpTrailingStepPoints;
   gContract.useBasketDynamicTrailing=InpUseBasketDynamicTrailing; gContract.basketTrailActivationPoints=InpBasketTrailActivationPoints; gContract.basketTrailingPoints=InpBasketTrailingPoints; gContract.basketTrailingStepPoints=InpBasketTrailingStepPoints;
   gContract.minLockPoints=InpMinLockPoints; gContract.trailActivationMoney=InpTrailActivationMoney; gContract.trailDistanceMoney=InpTrailDistanceMoney; gContract.trailStepMoney=InpTrailStepMoney;
   gContract.basketTrailActivationMoney=InpBasketTrailActivationMoney; gContract.basketTrailDistanceMoney=InpBasketTrailDistanceMoney; gContract.basketTrailStepMoney=InpBasketTrailStepMoney; gContract.minLockMoney=InpMinLockMoney;
   gContract.trailMinDistancePoints=InpTrailMinDistancePoints; gContract.deviationPoints=InpDeviationPoints; gContract.fillingMode=gFillingMode;
   gContract.useNewsFilter=InpUseNewsFilter; gContract.minutesBeforeNews=InpMinutesBeforeNews; gContract.minutesAfterNews=InpMinutesAfterNews; gContract.minNewsImportance=InpMinNewsImportance;
   gContract.useSessionFilter=InpUseSessionFilter; gContract.blockMinutesAfterOpen=InpBlockMinutesAfterOpen; gContract.blockMinutesBeforeClose=InpBlockMinutesBeforeClose;
   gContract.forceCloseBeforeSessionEnd=InpForceCloseBeforeSessionEnd; gContract.forceCloseMinutesBefore=InpForceCloseMinutesBefore; gContract.useMarketWindowFilter=InpUseMarketWindowFilter; gContract.blackoutWindowsGMT=InpBlackoutWindowsGMT; gContract.testerAllowNewsBypass=InpTesterAllowNewsBypass; gContract.recoveryShockATRMultiplier=InpRecoveryShockATRMultiplier; gContract.estimatedExitCostPerLotFallback=InpEstimatedExitCostPerLotFallback;
   gContract.recoveryLevel=0; gContract.basketStart=gContract.initialFillTime; gContract.lastRecovery=0; gContract.peakProfit=0.0; gContract.thesisState=RECOVERY_THESIS_VALID; gContract.thesisConfirmCount=0; gContract.peakNetMoney=0.0; gContract.moneyFloor=0.0; gContract.lastCommittedMoneyPeak=0.0; gContract.moneyTrailActive=false;
   gBasket.basketId=gContract.basketId; gBasket.recoveryLevel=0; gBasket.basketStart=gContract.basketStart;
   gLastSignal=gPendingSignal;
   LogEvent("BASKET_CREATED","BasketId="+StringFormat("%I64u",gContract.basketId)+" | Direction="+(gContract.initialDirection==POSITION_TYPE_BUY?"BUY":"SELL")+" | Fill="+DoubleToString(fillPrice,_Digits)+" | Volume="+DoubleToString(fillVolume,2)+" | ConfigHash="+gContract.configHash);
   LogEvent("BASKET_CONTRACT_FROZEN","ConfigHash="+gContract.configHash+" | Fill="+DoubleToString(fillPrice,_Digits)+" | Volume="+DoubleToString(fillVolume,2)+" | Deal="+StringFormat("%I64u",dealTicket));
   if(!PersistBasketState("L0_CONFIRMED")) { gPersistenceState=PERSIST_MISMATCH; return false; }
   return true;
  }

void ResolvePendingExecution()
  {
   if(!gExecutionPending) return;
   RefreshBasketState();

   ulong pt=0;
   double fp=0.0,fv=0.0;
   long pid=0;
   bool confirmed=ConfirmTradeFill(gPendingDealTicket,
                                   gPendingDirection,
                                   gPendingRequestedVolume,
                                   pt,fp,fv,pid);

   if(!confirmed && (TimeCurrent()-gPendingSentTime)<=10)
      return;

   double point=SymbolInfoDouble(_Symbol,SYMBOL_POINT);
   double slippagePts=(point>0.0 && fp>0.0 && gPendingRequestedPrice>0.0 ?
                       MathAbs(fp-gPendingRequestedPrice)/point : 0.0);
   double tickValue=SymbolInfoDouble(_Symbol,SYMBOL_TRADE_TICK_VALUE);
   double tickSize=SymbolInfoDouble(_Symbol,SYMBOL_TRADE_TICK_SIZE);
   double slippageMoney=(tickValue>0.0 && tickSize>0.0 && fp>0.0 && gPendingRequestedPrice>0.0 ?
                         MathAbs(fp-gPendingRequestedPrice)/tickSize*tickValue*fv : 0.0);
   string action=(gPendingInitial?"INITIAL_ENTRY":"RECOVERY");

   if(!confirmed)
     {
      gPersistenceState=PERSIST_MISMATCH;
      gLastPrimaryBlockReason="EXECUTION_POSTCONDITION_UNRESOLVED";
      LUMPRO_WriteExecution(gPendingRequestID,gPendingIntentID,action,
                            gPendingRequestedVolume,gPendingRequestedPrice,
                            gPendingRequestedSL,gPendingRequestedTP,
                            gPendingOrderCheckBool,gPendingOrderCheckRetcode,gPendingOrderCheckComment,
                            true,gPendingTradeRetcode,"POSTCONDITION_TIMEOUT",
                            fp,fv,gPendingDealTicket,pid,slippagePts,slippageMoney,
                            "POSTCONDITION_UNRESOLVED");
      LogEvent("STATE_MISMATCH",
               "RequestID="+gPendingRequestID+
               " | IntentID="+gPendingIntentID+
               " | Reason=EXECUTION_POSTCONDITION_UNRESOLVED | Deal="+
               StringFormat("%I64u",gPendingDealTicket));
      gExecutionPending=false;
      return;
     }

   LUMPRO_WriteExecution(gPendingRequestID,gPendingIntentID,action,
                         gPendingRequestedVolume,gPendingRequestedPrice,
                         gPendingRequestedSL,gPendingRequestedTP,
                         gPendingOrderCheckBool,gPendingOrderCheckRetcode,gPendingOrderCheckComment,
                         true,gPendingTradeRetcode,"DEAL_CONFIRMED",
                         fp,fv,gPendingDealTicket,pid,slippagePts,slippageMoney,
                         "DEAL_CONFIRMED");

   gLastOrderFailureTime=0;
   gLastOrderFailurePrimaryReason="";

   if(gPendingInitial)
     {
      if(!FreezeBasketContractFromConfirmedL0(gPendingDealTicket,pt,fp,fv))
        {
         gExecutionPending=false;
         return;
        }
      LogEvent("INITIAL_DEAL_CONFIRMED",
               "RequestID="+gPendingRequestID+
               " | IntentID="+gPendingIntentID+
               " | Deal="+StringFormat("%I64u",gPendingDealTicket)+
               " | Position="+StringFormat("%I64u",pt)+
               " | Fill="+DoubleToString(fp,_Digits)+
               " | Volume="+DoubleToString(fv,2));
     }
   else
     {
      if(!gContract.active)
        {
         gPersistenceState=PERSIST_MISMATCH;
         gLastPrimaryBlockReason="RECOVERY_WITHOUT_CONTRACT";
         gExecutionPending=false;
         return;
        }

      // Nivel somente avanca depois da pos-condicao DEAL_CONFIRMED.
      gContract.recoveryLevel++;
      gContract.lastRecovery=TimeCurrent();
      gBasket.recoveryLevel=gContract.recoveryLevel;
      gBasket.lastRecovery=gContract.lastRecovery;

      LUMPRO_WriteRecoveryDecision("DEAL_CONFIRMED","", "",
                                   gContract.recoveryLevel,fv,GetRecoveryDistancePrice(gSnap.atr));
      LogEvent("RECOVERY_DEAL_CONFIRMED",
               "DecisionID="+gRecoveryDecisionID+
               " | RequestID="+gPendingRequestID+
               " | IntentID="+gPendingIntentID+
               " | Deal="+StringFormat("%I64u",gPendingDealTicket)+
               " | Position="+StringFormat("%I64u",pt)+
               " | Fill="+DoubleToString(fp,_Digits)+
               " | Volume="+DoubleToString(fv,2)+
               " | Level="+IntegerToString(gContract.recoveryLevel));
      PersistBasketState("RECOVERY_CONFIRMED");
     }

   gExecutionPending=false;
   gExpectedPositions=0;
   gOrderSentTime=0;
   RefreshBasketState();
   LUMPRO_WriteBasketState(gPendingInitial?"L0_CONFIRMED":"RECOVERY_CONFIRMED");
   LUMPRO_WriteRiskState(gPendingInitial?"L0_CONFIRMED":"RECOVERY_CONFIRMED");

   if(!ApplyCatastrophicBrokerProtection(gPendingInitial?"L0_FILL":"RECOVERY_FILL"))
     {
      gCatastrophicProtectionFailed=true;
      gContract.catastrophicConfirmed=false;
      PersistBasketState("CATASTROPHIC_FAILED");
      if(CfgCatastrophicRequired())
        {
         gLastPrimaryBlockReason="CATASTROPHIC_PROTECTION_FAILED";
         LogEvent("CATASTROPHIC_PROTECTION_FAILED","Action=DEFENSIVE_EXIT");
         CloseAllBasketPositions("CATASTROPHIC_PROTECTION_FAILED");
        }
     }
  }


bool ReconcileBasketStateAfterRestart()
  {
   RefreshBasketState();
   if(gPersistenceState==PERSIST_MISMATCH) return false;
   if(!gContract.active)
     {
      if(gBasket.active) { gPersistenceState=PERSIST_MISMATCH; gLastPrimaryBlockReason="OPEN_POSITIONS_WITHOUT_CONTRACT"; LogEvent("STATE_MISMATCH","Reason=OPEN_POSITIONS_WITHOUT_CONTRACT"); return false; }
      return true;
     }
   if(gContract.accountLogin!=(long)AccountInfoInteger(ACCOUNT_LOGIN) || gContract.server!=AccountInfoString(ACCOUNT_SERVER) || gContract.symbol!=_Symbol || gContract.magic!=InpMagicNumber)
     { gPersistenceState=PERSIST_MISMATCH; gLastPrimaryBlockReason="IDENTITY_MISMATCH"; LogEvent("STATE_MISMATCH","Reason=IDENTITY_MISMATCH"); return false; }
   if(!gBasket.active)
     {
      // O broker pode ter executado SL/TP enquanto o terminal estava desligado.
      ClearPersistedBasketState("NO_OPEN_POSITIONS_AFTER_RESTART");
      return true;
     }
   if(gBasketMixedDirection) { gLastPrimaryBlockReason="BASKET_INCONSISTENT_MIXED_DIRECTION"; LogEvent("BASKET_INCONSISTENT_MIXED_DIRECTION","Phase=RESTART_RECONCILE | Action=BLOCK_NEW_EXPOSURE"); return false; }
   if(gBasket.direction!=gContract.initialDirection || gBasket.positions!=(gContract.recoveryLevel+1))
     { gPersistenceState=PERSIST_MISMATCH; gLastPrimaryBlockReason="POSITION_COUNT_OR_DIRECTION_MISMATCH"; LogEvent("STATE_MISMATCH","Reason=POSITION_COUNT_OR_DIRECTION_MISMATCH | PersistedLevel="+IntegerToString(gContract.recoveryLevel)+" | ObservedPositions="+IntegerToString(gBasket.positions)); return false; }
   if(gLegCount!=gBasket.positions)
     { gPersistenceState=PERSIST_MISMATCH; gLastPrimaryBlockReason="LEG_COUNT_MISMATCH"; LogEvent("STATE_MISMATCH","Reason=LEG_COUNT_MISMATCH | PersistedLegs="+IntegerToString(gLegCount)+" | ObservedPositions="+IntegerToString(gBasket.positions)); return false; }
   for(int i=0;i<gLegCount;i++)
     {
      if(gLegs[i].level!=i || gLegs[i].direction!=gContract.initialDirection)
        { gPersistenceState=PERSIST_MISMATCH; gLastPrimaryBlockReason="LEG_SEQUENCE_MISMATCH"; LogEvent("STATE_MISMATCH","Reason=LEG_SEQUENCE_MISMATCH | Index="+IntegerToString(i)+" | Level="+IntegerToString(gLegs[i].level)); return false; }
      if(gLegs[i].ticket>0 && !PositionSelectByTicket(gLegs[i].ticket))
        { gPersistenceState=PERSIST_MISMATCH; gLastPrimaryBlockReason="LEG_TICKET_MISSING"; LogEvent("STATE_MISMATCH","Reason=LEG_TICKET_MISSING | Ticket="+StringFormat("%I64u",gLegs[i].ticket)); return false; }
     }
   gBasket.basketId=gContract.basketId; gBasket.recoveryLevel=gContract.recoveryLevel; gBasket.basketStart=gContract.basketStart; gBasket.lastRecovery=gContract.lastRecovery;
   gSingleDynamicTrailActive=gContract.singleTrailActive; gBasketDynamicTrailActive=gContract.basketTrailActive; gPeakNetMoney=gContract.peakNetMoney; gMoneyFloor=gContract.moneyFloor; gLastCommittedMoneyPeak=gContract.lastCommittedMoneyPeak; gMoneyTrailActive=gContract.moneyTrailActive;
   gPersistenceState=PERSIST_OK;
   LogEvent("STATE_RESTORED","BasketId="+StringFormat("%I64u",gContract.basketId)+" | Level="+IntegerToString(gContract.recoveryLevel)+" | FrozenConfigHash="+gContract.configHash+" | CurrentConfigHash="+gCurrentConfigHash);
   if(!ApplyCatastrophicBrokerProtection("RESTART_RECONCILE"))
     { gCatastrophicProtectionFailed=true; if(CfgCatastrophicRequired()) { gLastPrimaryBlockReason="CATASTROPHIC_PROTECTION_FAILED"; return false; } }
   PersistBasketState("RESTART_RECONCILED");
   return true;
  }



double BasketEntryCostsRealized()
  {
   if(!gContract.active || gContract.basketStart<=0) return 0.0;
   if(!HistorySelect(gContract.basketStart-60,TimeCurrent())) return 0.0;
   double cost=0.0;
   for(int i=0;i<HistoryDealsTotal();i++)
     { ulong t=HistoryDealGetTicket(i); if(t==0)continue; if(HistoryDealGetString(t,DEAL_SYMBOL)!=_Symbol)continue; if((ulong)HistoryDealGetInteger(t,DEAL_MAGIC)!=InpMagicNumber)continue;
       ENUM_DEAL_ENTRY en=(ENUM_DEAL_ENTRY)HistoryDealGetInteger(t,DEAL_ENTRY); if(en!=DEAL_ENTRY_IN && en!=DEAL_ENTRY_INOUT)continue;
       cost+=HistoryDealGetDouble(t,DEAL_COMMISSION)+HistoryDealGetDouble(t,DEAL_FEE); }
   return cost;
  }

double EstimateExitCost(string &source)
  {
   source="NONE_ZERO"; if(!gContract.active || gBasket.totalVolume<=0.0)return 0.0;
   double entryAbs=0.0,entryVol=0.0;
   if(HistorySelect(gContract.basketStart-60,TimeCurrent()))
     for(int i=0;i<HistoryDealsTotal();i++)
       { ulong t=HistoryDealGetTicket(i); if(t==0)continue; if(HistoryDealGetString(t,DEAL_SYMBOL)!=_Symbol)continue; if((ulong)HistoryDealGetInteger(t,DEAL_MAGIC)!=InpMagicNumber)continue; ENUM_DEAL_ENTRY en=(ENUM_DEAL_ENTRY)HistoryDealGetInteger(t,DEAL_ENTRY); if(en!=DEAL_ENTRY_IN && en!=DEAL_ENTRY_INOUT)continue;
         double c=HistoryDealGetDouble(t,DEAL_COMMISSION)+HistoryDealGetDouble(t,DEAL_FEE); entryAbs+=MathAbs(c); entryVol+=HistoryDealGetDouble(t,DEAL_VOLUME); }
   if(entryVol>0.0 && entryAbs>0.0) { source="ENTRY_COMMISSION_PER_LOT_PROXY"; return (entryAbs/entryVol)*gBasket.totalVolume; }
   double fb=(gContract.active?gContract.estimatedExitCostPerLotFallback:InpEstimatedExitCostPerLotFallback);
   if(fb>0.0) { source="CONFIG_FALLBACK_PER_LOT"; return fb*gBasket.totalVolume; }
   return 0.0;
  }

double NetMoneyPnL()
  {
   double floating=0.0,swap=0.0;
   for(int i=0;i<PositionsTotal();i++) { string sym=PositionGetSymbol(i); if(sym!=_Symbol)continue; if((ulong)PositionGetInteger(POSITION_MAGIC)!=InpMagicNumber)continue; floating+=PositionGetDouble(POSITION_PROFIT); swap+=PositionGetDouble(POSITION_SWAP); }
   double entryCosts=BasketEntryCostsRealized(); string src=""; double exitCost=EstimateExitCost(src); gLastEstimatedExitCost=exitCost; gLastExitCostSource=src;
   gLastNetMoneyPnL=floating+swap+entryCosts-exitCost;
   return gLastNetMoneyPnL;
  }

void DoTrueMoneyTrailing(bool basketMode)
  {
   if(!gBasket.active || !gContract.active || gBasketMixedDirection)return;
   bool enabled=(basketMode?gContract.useBasketDynamicTrailing:gContract.useDynamicTrailing); if(!enabled)return;
   double activation=(basketMode?gContract.basketTrailActivationMoney:gContract.trailActivationMoney);
   double distance=(basketMode?gContract.basketTrailDistanceMoney:gContract.trailDistanceMoney);
   double step=(basketMode?gContract.basketTrailStepMoney:gContract.trailStepMoney);
   double minLock=gContract.minLockMoney; if(activation<=0.0 || distance<=0.0)return;
   double current=NetMoneyPnL();
   if(current>gPeakNetMoney) gPeakNetMoney=current;
   if(!gMoneyTrailActive)
     {
      if(gPeakNetMoney<activation)return;
      gMoneyTrailActive=true; gLastCommittedMoneyPeak=gPeakNetMoney; gMoneyFloor=MathMax(minLock,gPeakNetMoney-distance);
      gSingleDynamicTrailActive=!basketMode; gBasketDynamicTrailActive=basketMode;
      LogEvent("MONEY_TRAIL_ACTIVATED","Scope="+(basketMode?"BASKET":"SINGLE")+" | NetMoneyPnL="+DoubleToString(current,2)+" | Peak="+DoubleToString(gPeakNetMoney,2)+" | Floor="+DoubleToString(gMoneyFloor,2)+" | ExitCost="+DoubleToString(gLastEstimatedExitCost,2)+" | ExitCostSource="+gLastExitCostSource);
      PersistBasketState("MONEY_TRAIL_ACTIVATED");
     }
   if(step<=0.0)step=0.01;
   if(gPeakNetMoney>=gLastCommittedMoneyPeak+step)
     {
      gLastCommittedMoneyPeak=gPeakNetMoney; double nf=MathMax(minLock,gPeakNetMoney-distance); if(nf>gMoneyFloor)gMoneyFloor=nf;
      LogEvent("MONEY_TRAIL_FLOOR_UPDATED","Scope="+(basketMode?"BASKET":"SINGLE")+" | Peak="+DoubleToString(gPeakNetMoney,2)+" | Floor="+DoubleToString(gMoneyFloor,2)+" | Step="+DoubleToString(step,2)+" | NetMoneyPnL="+DoubleToString(current,2)+" | ExitCost="+DoubleToString(gLastEstimatedExitCost,2)+" | ExitCostSource="+gLastExitCostSource);
      PersistBasketState("MONEY_TRAIL_FLOOR_UPDATED");
     }
   if(gMoneyTrailActive && current<=gMoneyFloor)
     {
      LogEvent("MONEY_TRAIL_EXIT_INTENT","Scope="+(basketMode?"BASKET":"SINGLE")+" | CurrentNet="+DoubleToString(current,2)+" | Floor="+DoubleToString(gMoneyFloor,2)+" | Peak="+DoubleToString(gPeakNetMoney,2)+" | ExitCost="+DoubleToString(gLastEstimatedExitCost,2)+" | ExitCostSource="+gLastExitCostSource);
      CloseAllBasketPositions("MONEY_TRAIL_FLOOR");
     }
  }

string RecoveryThesisToString(ENUM_RECOVERY_THESIS_STATE s)
  { if(s==RECOVERY_THESIS_INVALIDATED)return "INVALIDATED"; if(s==RECOVERY_THESIS_WARNING)return "WARNING"; return "VALID"; }

ENUM_NEWS_STATE GetNewsState(string &name,string &currency,datetime &when)
  {
   name=""; currency=""; when=0;
   bool enabled=(gContract.active?gContract.useNewsFilter:InpUseNewsFilter);
   if(!enabled)
     {
      gNewsState=NEWS_CLEAR;
      LUMPRO_RecordNativeNewsIfChanged("FILTER_DISABLED","",0,gNewsState);
      return gNewsState;
     }

   bool tester=(bool)MQLInfoInteger(MQL_TESTER);
   bool bypass=(gContract.active?gContract.testerAllowNewsBypass:InpTesterAllowNewsBypass);
   if(tester)
     {
      if(bypass)
        {
         gNewsState=NEWS_CLEAR;
         LUMPRO_RecordNativeNewsIfChanged("TESTER_EXPLICIT_BYPASS","",0,gNewsState);
         return gNewsState;
        }
      gNewsState=NEWS_UNAVAILABLE;
      LUMPRO_RecordNativeNewsIfChanged("TESTER_NEWS_FILTER_UNAVAILABLE","",0,gNewsState);
      return gNewsState;
     }

   datetime now=TimeTradeServer(); if(now<=0) now=TimeCurrent();
   if(gLastNewsCheck>0 && (now-gLastNewsCheck)<15)
     {
      name=gCachedNewsName; currency=gCachedNewsCurrency; when=gCachedNewsTime;
      LUMPRO_RecordNativeNewsIfChanged(name,currency,when,gNewsState);
      return gNewsState;
     }

   gLastNewsCheck=now;
   gCachedNewsBlocked=false;
   gCachedNewsName="";
   gCachedNewsCurrency="";
   gCachedNewsTime=0;
   gNewsState=NEWS_CLEAR;

   string currencies[3];
   currencies[0]=SymbolInfoString(_Symbol,SYMBOL_CURRENCY_BASE);
   currencies[1]=SymbolInfoString(_Symbol,SYMBOL_CURRENCY_PROFIT);
   currencies[2]=SymbolInfoString(_Symbol,SYMBOL_CURRENCY_MARGIN);

   bool anyQuery=false;
   int beforeMin=(gContract.active?gContract.minutesBeforeNews:InpMinutesBeforeNews);
   int afterMin=(gContract.active?gContract.minutesAfterNews:InpMinutesAfterNews);
   ENUM_CALENDAR_EVENT_IMPORTANCE imp=(gContract.active?gContract.minNewsImportance:InpMinNewsImportance);

   for(int c=0;c<3;c++)
     {
      string cur=currencies[c];
      if(cur=="") continue;
      bool dup=false;
      for(int j=0;j<c;j++) if(currencies[j]==cur) { dup=true; break; }
      if(dup) continue;

      MqlCalendarValue values[];
      ResetLastError();
      int total=CalendarValueHistory(values,now-afterMin*60,now+beforeMin*60,"",cur);
      if(total<0)
        {
         gNewsState=NEWS_UNAVAILABLE;
         continue;
        }

      anyQuery=true;
      for(int i=0;i<total;i++)
        {
         MqlCalendarEvent ev;
         if(!CalendarEventById(values[i].event_id,ev)) continue;
         if(ev.time_mode!=CALENDAR_TIMEMODE_DATETIME || ev.importance<imp) continue;
         datetime t=values[i].time;
         if(now<t-beforeMin*60 || now>t+afterMin*60) continue;
         if(!gCachedNewsBlocked ||
            MathAbs((double)(t-now))<MathAbs((double)(gCachedNewsTime-now)))
           {
            gCachedNewsBlocked=true;
            gCachedNewsName=ev.name;
            gCachedNewsCurrency=cur;
            gCachedNewsTime=t;
           }
        }
     }

   if(!anyQuery && gNewsState==NEWS_UNAVAILABLE)
     {
      name="CALENDAR_UNAVAILABLE";
      LUMPRO_RecordNativeNewsIfChanged(name,"",0,gNewsState);
      return gNewsState;
     }

   if(gCachedNewsBlocked) gNewsState=NEWS_BLOCKED;
   else if(gNewsState!=NEWS_UNAVAILABLE) gNewsState=NEWS_CLEAR;

   name=gCachedNewsName;
   currency=gCachedNewsCurrency;
   when=gCachedNewsTime;
   LUMPRO_RecordNativeNewsIfChanged(name,currency,when,gNewsState);
   return gNewsState;
  }

bool IsRecoveryShockBlocked(double atr,string &reason)
  {
   reason=""; double mult=(gContract.active?gContract.recoveryShockATRMultiplier:InpRecoveryShockATRMultiplier); if(mult<=0.0 || atr<=0.0)return false;
   double hi=iHigh(_Symbol,PERIOD_M1,0),lo=iLow(_Symbol,PERIOD_M1,0); if(hi<=0.0 || lo<=0.0)return false;
   double range=hi-lo; if(range>=mult*atr) { reason="RECOVERY_BLOCKED_SHOCK"; return true; }
   return false;
  }

void EvaluateRecoveryThesisOnClosedBar()
  {
   if(!gContract.active || !gBasket.active || gBasketMixedDirection || gContract.thesisState==RECOVERY_THESIS_INVALIDATED) return;
   datetime bar=iTime(_Symbol,PERIOD_M1,1); if(bar<=0 || bar==gLastThesisEvalBar)return; gLastThesisEvalBar=bar;
   if(!RefreshIndicators())return; double bf=0.0,sf=0.0; CalculateFlowScores(bf,sf,false);
   bool trendOpp=false,flowOpp=false;
   if(gBasket.direction==POSITION_TYPE_BUY) { trendOpp=IsTrendAllowed(-1); flowOpp=(sf>=InpMinFlowScore && sf>=bf+InpFlowDominance); }
   else { trendOpp=IsTrendAllowed(1); flowOpp=(bf>=InpMinFlowScore && bf>=sf+InpFlowDominance); }
   if(trendOpp && flowOpp)
     {
      gContract.thesisConfirmCount++;
      if(gContract.thesisConfirmCount>=2) { gContract.thesisState=RECOVERY_THESIS_INVALIDATED; gLastPrimaryBlockReason="RECOVERY_CHAIN_FROZEN_THESIS_INVALIDATED"; LogEvent("RECOVERY_THESIS_INVALIDATED","Bar="+TimeToString(bar,TIME_DATE|TIME_MINUTES)+" | BuyFlow="+DoubleToString(bf,1)+" | SellFlow="+DoubleToString(sf,1)+" | ConfirmBars="+IntegerToString(gContract.thesisConfirmCount)); }
      else { gContract.thesisState=RECOVERY_THESIS_WARNING; LogEvent("RECOVERY_THESIS_WARNING","Reason=OPPOSITION_1_OF_2 | BuyFlow="+DoubleToString(bf,1)+" | SellFlow="+DoubleToString(sf,1)); }
     }
   else
     {
      gContract.thesisConfirmCount=0;
      if(trendOpp || flowOpp) { gContract.thesisState=RECOVERY_THESIS_WARNING; LogEvent("RECOVERY_THESIS_WARNING","Reason="+(trendOpp?"TREND_OPPOSITE":"FLOW_OPPOSITE")+" | BuyFlow="+DoubleToString(bf,1)+" | SellFlow="+DoubleToString(sf,1)); }
      else gContract.thesisState=RECOVERY_THESIS_VALID;
     }
   PersistBasketState("THESIS_EVAL");
  }

double GetOwnFloatingPnL()
  {
   double v=0.0;
   for(int i=0;i<PositionsTotal();i++)
     { string sym=PositionGetSymbol(i); if(sym!=_Symbol) continue; if((ulong)PositionGetInteger(POSITION_MAGIC)!=InpMagicNumber) continue; v+=PositionGetDouble(POSITION_PROFIT)+PositionGetDouble(POSITION_SWAP); }
   return v;
  }

int CfgMaxRecoveryLevels() { return (gContract.active ? gContract.maxRecoveryLevels : InpMaxRecoveryLevels); }
double CfgMultiplier() { return (gContract.active ? gContract.multiplier : InpMultiplier); }
double CfgMaxBasketVolume() { return (gContract.active ? gContract.maxBasketVolume : InpMaxBasketVolume); }
double CfgMinStopRoomGrids() { return (gContract.active ? gContract.minStopRoomGrids : InpMinStopRoomGrids); }
double CfgMinMarginLevelPct() { return (gContract.active ? gContract.minMarginLevelPct : InpMinMarginLevelPct); }
double CfgMaxSpreadATRPercent() { return (gContract.active ? gContract.maxSpreadATRPercent : InpMaxSpreadATRPercent); }
bool CfgCatastrophicRequired() { return (gContract.active ? gContract.catastrophicRequired : InpRequireCatastrophicBrokerStop); }
ENUM_RECOVERY_GRID_MODE CfgGridMode() { return (gContract.active ? gContract.gridMode : InpRecoveryGridMode); }
int CfgGridDistancePoints() { return (gContract.active ? gContract.gridDistancePoints : InpGridDistancePoints); }
double CfgGridATRMultiplier() { return (gContract.active ? gContract.gridATRMultiplier : InpGridATRMultiplier); }
int CfgGridMinPoints() { return (gContract.active ? gContract.gridMinPoints : InpGridMinPoints); }
int CfgGridMaxPoints() { return (gContract.active ? gContract.gridMaxPoints : InpGridMaxPoints); }
ENUM_BASKET_STOP_MODE CfgBasketStopMode() { return (gContract.active ? gContract.basketStopMode : InpBasketStopMode); }
int CfgInitialTPPoints() { return (gContract.active ? gContract.initialTPPoints : InpInitialTPPoints); }
int CfgBasketTPPoints() { return (gContract.active ? gContract.basketTPPoints : InpBasketTPPoints); }
bool CfgUseElasticTP() { return (gContract.active ? gContract.useElasticTP : InpUseElasticTP); }
ENUM_TRAIL_UNIT CfgTrailUnit() { return (gContract.active ? gContract.trailUnit : InpTrailUnit); }

double EffectiveBasketRiskBudgetMoney()
  {
   if(gContract.active)
     {
      if(gContract.basketStopMode==BASKET_STOP_MONEY || gContract.basketStopMode==BASKET_STOP_EQUITY_PERCENT) return gContract.basketRiskBudgetMoney;
      if(gContract.basketStopMode==BASKET_STOP_DISABLED)
        {
         return gContract.recoveryRiskCapMoney;
        }
      return 0.0;
     }
   if(InpBasketStopMode==BASKET_STOP_MONEY) return InpBasketStopMoney;
   if(InpBasketStopMode==BASKET_STOP_EQUITY_PERCENT) return AccountInfoDouble(ACCOUNT_EQUITY)*InpBasketStopPercent/100.0;
   if(InpBasketStopMode==BASKET_STOP_DISABLED)
     { if(InpRecoveryRiskCapMode==RECOVERY_RISK_CAP_MONEY) return InpRecoveryRiskCapMoney; return AccountInfoDouble(ACCOUNT_EQUITY)*InpRecoveryRiskCapPercent/100.0; }
   return 0.0;
  }

double ComputeCatastrophicStopPrice()
  {
   if(!gBasket.active || gBasketMixedDirection) return 0.0;
   double point=SymbolInfoDouble(_Symbol,SYMBOL_POINT); double bid=SymbolInfoDouble(_Symbol,SYMBOL_BID); double ask=SymbolInfoDouble(_Symbol,SYMBOL_ASK);
   if(point<=0.0 || bid<=0.0 || ask<=0.0 || gBasket.totalVolume<=0.0) return 0.0;
   int dir=(gBasket.direction==POSITION_TYPE_BUY?1:-1);
   ENUM_BASKET_STOP_MODE sm=CfgBasketStopMode();
   if(sm==BASKET_STOP_POINTS_FROM_WORST)
     { double pts=(gContract.active?gContract.basketStopConfiguredValue:InpBasketStopPoints); if(pts<=0.0 || gBasket.worstEntry<=0.0) return 0.0; return NormalizeDouble(gBasket.worstEntry+(dir>0?-1.0:1.0)*pts*point,_Digits); }
   double budget=EffectiveBasketRiskBudgetMoney(); if(budget<=0.0) return 0.0;
   double current=GetOwnFloatingPnL(); double remaining=budget+current; // current negativo reduz espaco
   if(remaining<=0.0) return 0.0;
   double tickValue=SymbolInfoDouble(_Symbol,SYMBOL_TRADE_TICK_VALUE); double tickSize=SymbolInfoDouble(_Symbol,SYMBOL_TRADE_TICK_SIZE);
   if(tickValue<=0.0 || tickSize<=0.0) return 0.0;
   double moneyPerPrice=gBasket.totalVolume*tickValue/tickSize; if(moneyPerPrice<=0.0) return 0.0;
   double dist=remaining/moneyPerPrice;
   return NormalizeDouble((dir>0?bid-dist:ask+dist),_Digits);
  }

bool ApplyCatastrophicBrokerProtection(string cause)
  {
   if(!gBasket.active || !CfgCatastrophicRequired()) return true;
   if(gBasketMixedDirection) return false;
   double stop=ComputeCatastrophicStopPrice(); if(stop<=0.0) return false;
   int dir=(gBasket.direction==POSITION_TYPE_BUY?1:-1); bool ok=true; int modified=0; double confirmedStop=0.0;
   for(int i=PositionsTotal()-1;i>=0;i--)
     { string sym=PositionGetSymbol(i); if(sym!=_Symbol) continue; if((ulong)PositionGetInteger(POSITION_MAGIC)!=InpMagicNumber) continue;
       ulong ticket=(ulong)PositionGetInteger(POSITION_TICKET); double tp=PositionGetDouble(POSITION_TP); double currentSL=PositionGetDouble(POSITION_SL); double sl=stop;
       // Nunca afrouxar uma protecao mais apertada ja confirmada (trailing/stop anterior).
       if(currentSL>0.0) sl=(dir>0?MathMax(sl,currentSL):MathMin(sl,currentSL));
       if(!AdjustProtectionPrices(dir,sl,tp)) { ok=false; continue; }
       if(!SafePositionModify(ticket,sl,tp,"CATASTROPHIC")) ok=false; else { modified++; if(confirmedStop==0.0 || (dir>0?sl>confirmedStop:sl<confirmedStop)) confirmedStop=sl; } }
   if(ok && confirmedStop>0.0) gContract.catastrophicStopPrice=confirmedStop; else gContract.catastrophicStopPrice=stop;
   gContract.catastrophicConfirmed=ok; gCatastrophicProtectionFailed=!ok;
   LogEvent(ok?"CATASTROPHIC_PROTECTION_CONFIRMED":"CATASTROPHIC_PROTECTION_FAILED","Cause="+cause+" | Stop="+DoubleToString(stop,_Digits)+" | PositionsConfirmed="+IntegerToString(modified));
   return ok;
  }

bool ProjectedRiskHardGate(int direction,double newVolume,double price,double atr,string &reason,double &projectedLoss,double &projectedMargin,double &projectedMarginLevel)
  {
   reason=""; projectedLoss=0.0; projectedMargin=0.0; projectedMarginLevel=0.0;
   if(gPersistenceState==PERSIST_MISMATCH) { reason="BASKET_STATE_MISMATCH"; return false; }
   if(gBasketMixedDirection) { reason="BASKET_INCONSISTENT_MIXED_DIRECTION"; return false; }
   if(gCatastrophicProtectionFailed && CfgCatastrophicRequired()) { reason="CATASTROPHIC_PROTECTION_FAILED"; return false; }
   double cap=CfgMaxBasketVolume(); if(cap>0.0 && gBasket.totalVolume+newVolume>cap+1e-10) { reason="EXPOSURE_CAP"; return false; }
   double pts=0.0,gr=0.0; if(!HasStopRoomForNextLeg(atr,newVolume,pts,gr)) { reason="STOP_ROOM_INSUFFICIENT"; return false; }
   double marginNew=0.0; ENUM_ORDER_TYPE ot=(direction>0?ORDER_TYPE_BUY:ORDER_TYPE_SELL);
   if(!OrderCalcMargin(ot,_Symbol,newVolume,price,marginNew)) { reason="PROJECTED_MARGIN_CALC_FAILED"; return false; }
   projectedMargin=AccountInfoDouble(ACCOUNT_MARGIN)+marginNew; double eq=AccountInfoDouble(ACCOUNT_EQUITY);
   projectedMarginLevel=(projectedMargin>0.0?eq/projectedMargin*100.0:DBL_MAX);
   if(CfgMinMarginLevelPct()>0.0 && projectedMarginLevel<CfgMinMarginLevelPct()) { reason="PROJECTED_MARGIN_LEVEL_LOW"; return false; }
   ENUM_BASKET_STOP_MODE sm=CfgBasketStopMode();
   double budget=EffectiveBasketRiskBudgetMoney();
   if(sm==BASKET_STOP_DISABLED && budget<=0.0) { reason="RECOVERY_RISK_CAP_MISSING"; return false; }
   if(sm==BASKET_STOP_POINTS_FROM_WORST)
     {
      double point=SymbolInfoDouble(_Symbol,SYMBOL_POINT);
      double stopPts=(gContract.active?gContract.basketStopConfiguredValue:InpBasketStopPoints);
      if(point<=0.0 || stopPts<=0.0 || gBasket.worstEntry<=0.0) { reason="PROJECTED_LOSS_CALC_FAILED"; return false; }
      double stopPrice=(gBasket.direction==POSITION_TYPE_BUY?gBasket.worstEntry-stopPts*point:gBasket.worstEntry+stopPts*point);
      double sum=0.0;
      for(int i=0;i<PositionsTotal();i++)
        {
         string sym=PositionGetSymbol(i); if(sym!=_Symbol) continue;
         if((ulong)PositionGetInteger(POSITION_MAGIC)!=InpMagicNumber) continue;
         ENUM_POSITION_TYPE pt=(ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE);
         ENUM_ORDER_TYPE typ=(pt==POSITION_TYPE_BUY?ORDER_TYPE_BUY:ORDER_TYPE_SELL);
         double pr=0.0;
         if(!OrderCalcProfit(typ,_Symbol,PositionGetDouble(POSITION_VOLUME),PositionGetDouble(POSITION_PRICE_OPEN),stopPrice,pr)) { reason="PROJECTED_LOSS_CALC_FAILED"; return false; }
         sum+=pr+PositionGetDouble(POSITION_SWAP);
        }
      double newPr=0.0; if(!OrderCalcProfit(ot,_Symbol,newVolume,price,stopPrice,newPr)) { reason="PROJECTED_LOSS_CALC_FAILED"; return false; }
      sum+=newPr; projectedLoss=MathMax(0.0,-sum);
     }
   else projectedLoss=budget;
   gProjectedMarginLevel=projectedMarginLevel; gProjectedExposure=gBasket.totalVolume+newVolume;
   return true;
  }

bool SafePositionClose(ulong ticket,string reason)
  {
   gCurrentIntentID=LUMPRO_NewId("INT",gIntentCounter);
   string requestId=LUMPRO_NewId("REQ",gIntentCounter);

   if(!PositionSelectByTicket(ticket))
     {
      LUMPRO_WritePositionManagement("CLOSE_POSTCONDITION",reason,ticket,0.0,0.0,0,"CONFIRMED","POSITION_ALREADY_ABSENT");
      return true;
     }

   double before=PositionGetDouble(POSITION_VOLUME);
   long positionId=(long)PositionGetInteger(POSITION_IDENTIFIER);
   if(before<=0.0)
     {
      LUMPRO_WritePositionManagement("CLOSE_POSTCONDITION",reason,ticket,0.0,0.0,0,"CONFIRMED","ZERO_VOLUME");
      return true;
     }

   LogEvent("POSITION_CLOSE_REQUEST","Ticket="+StringFormat("%I64u",ticket)+" | Reason="+reason+" | VolumeBefore="+DoubleToString(before,2));
   LUMPRO_WritePositionManagement("CLOSE_REQUEST",reason,ticket,0.0,0.0,0,"REQUESTED","VolumeBefore="+DoubleToString(before,4));

   ResetLastError();
   bool local=trade.PositionClose(ticket,(gContract.active?gContract.deviationPoints:InpDeviationPoints));
   uint rc=trade.ResultRetcode();
   double execPrice=trade.ResultPrice();
   double execVolume=trade.ResultVolume();
   ulong deal=trade.ResultDeal();

   if(!local || !TradeRetcodeSuccess(rc))
     {
      LUMPRO_WritePositionManagement("CLOSE_RESULT",reason,ticket,0.0,0.0,rc,"FAILED",trade.ResultRetcodeDescription());
      LUMPRO_WriteExecution(requestId,gCurrentIntentID,"POSITION_CLOSE",before,0.0,0.0,0.0,false,0,"",local,rc,trade.ResultRetcodeDescription(),execPrice,execVolume,deal,positionId,0.0,0.0,"FAILED");
      LogEvent("POSITION_CLOSE_FAILED","Ticket="+StringFormat("%I64u",ticket)+" | Reason="+reason+" | Retcode="+IntegerToString((int)rc)+" | Comment="+trade.ResultRetcodeDescription());
      return false;
     }

   bool exists=PositionSelectByTicket(ticket);
   if(!exists)
     {
      LUMPRO_WritePositionManagement("CLOSE_CONFIRMED",reason,ticket,0.0,0.0,rc,"CONFIRMED","Remaining=0");
      LUMPRO_WriteExecution(requestId,gCurrentIntentID,"POSITION_CLOSE",before,0.0,0.0,0.0,false,0,"",local,rc,trade.ResultRetcodeDescription(),execPrice,execVolume,deal,positionId,0.0,0.0,"CONFIRMED");
      LogEvent("POSITION_CLOSE_CONFIRMED","Ticket="+StringFormat("%I64u",ticket)+" | Reason="+reason+" | Remaining=0");
      return true;
     }

   double after=PositionGetDouble(POSITION_VOLUME);
   if(after<before-1e-10)
     {
      string detail="VolumeBefore="+DoubleToString(before,4)+" | Remaining="+DoubleToString(after,4);
      LUMPRO_WritePositionManagement("CLOSE_PARTIAL",reason,ticket,0.0,0.0,rc,"PARTIAL_NOT_FINAL",detail);
      LUMPRO_WriteExecution(requestId,gCurrentIntentID,"POSITION_CLOSE",before,0.0,0.0,0.0,false,0,"",local,rc,trade.ResultRetcodeDescription(),execPrice,execVolume,deal,positionId,0.0,0.0,"PARTIAL_NOT_FINAL");
      LogEvent("POSITION_CLOSE_PARTIAL_CONFIRMED","Ticket="+StringFormat("%I64u",ticket)+" | Reason="+reason+" | Remaining="+DoubleToString(after,2));
      return false;
     }

   LUMPRO_WritePositionManagement("CLOSE_POSTCONDITION",reason,ticket,0.0,0.0,rc,"FAILED","Remaining="+DoubleToString(after,4));
   LUMPRO_WriteExecution(requestId,gCurrentIntentID,"POSITION_CLOSE",before,0.0,0.0,0.0,false,0,"",local,rc,trade.ResultRetcodeDescription(),execPrice,execVolume,deal,positionId,0.0,0.0,"POSTCONDITION_FAILED");
   LogEvent("POSITION_CLOSE_POSTCONDITION_FAILED","Ticket="+StringFormat("%I64u",ticket)+" | Reason="+reason+" | Remaining="+DoubleToString(after,2));
   return false;
  }

//+------------------------------------------------------------------+
//| OnInit                                                           |
//+------------------------------------------------------------------+
int OnInit()
  {
   // Paleta antes de qualquer desenho.
   ApplyPanelTheme();

   if(!IsAllowedSymbol())
     {
      Print("LUMERA PRO | EVENT=INIT_FAILED | Reason=SYMBOL_NOT_ALLOWED | Symbol=",_Symbol," | Allowed=",InpAllowedSymbol);
      return INIT_FAILED;
     }

   if(_Period != PERIOD_M1)
     {
      Print("LUMERA PRO | EVENT=INIT_FAILED | Reason=TIMEFRAME_NOT_M1 | Period=",EnumToString((ENUM_TIMEFRAMES)_Period));
      return INIT_FAILED;
     }

   ENUM_ACCOUNT_MARGIN_MODE marginMode=(ENUM_ACCOUNT_MARGIN_MODE)AccountInfoInteger(ACCOUNT_MARGIN_MODE);
   if(marginMode != ACCOUNT_MARGIN_MODE_RETAIL_HEDGING)
     {
      Print("LUMERA PRO | EVENT=INIT_FAILED | Reason=HEDGING_ACCOUNT_REQUIRED | MarginMode=",EnumToString(marginMode));
      return INIT_FAILED;
     }

   if(InpInitialLot<=0.0 || InpMultiplier<1.0 || InpMaxRecoveryLevels<0)
     {
      Print("LUMERA PRO | EVENT=INIT_FAILED | Reason=INVALID_INPUTS");
      return INIT_PARAMETERS_INCORRECT;
     }

   if(InpBasketStopMode==BASKET_STOP_EQUITY_PERCENT && InpBasketStopPercent<=0.0)
     {
      Print("LUMERA PRO | EVENT=INIT_FAILED | Reason=INVALID_BASKET_STOP_PERCENT");
      return INIT_PARAMETERS_INCORRECT;
     }
   if(InpBasketStopMode==BASKET_STOP_MONEY && InpBasketStopMoney<=0.0)
     {
      Print("LUMERA PRO | EVENT=INIT_FAILED | Reason=INVALID_BASKET_STOP_MONEY");
      return INIT_PARAMETERS_INCORRECT;
     }
   if(InpBasketStopMode==BASKET_STOP_POINTS_FROM_WORST && InpBasketStopPoints<=0)
     {
      Print("LUMERA PRO | EVENT=INIT_FAILED | Reason=INVALID_BASKET_STOP_POINTS");
      return INIT_PARAMETERS_INCORRECT;
     }

   if(InpInitialTPPoints<=0 || InpBasketTPPoints<=0)
     {
      Print("LUMERA PRO | EVENT=INIT_FAILED | Reason=INVALID_TAKE_PROFIT");
      return INIT_PARAMETERS_INCORRECT;
     }
   if(InpUseDynamicTrailing &&
      (InpTrailingActivationPoints<=0 || InpTrailingPoints<=0 || InpTrailingStepPoints<=0))
     {
      Print("LUMERA PRO | EVENT=INIT_FAILED | Reason=INVALID_SINGLE_DYNAMIC_TRAILING");
      return INIT_PARAMETERS_INCORRECT;
     }
   if(InpUseBasketDynamicTrailing &&
      (InpBasketTrailActivationPoints<=0 || InpBasketTrailingPoints<=0 || InpBasketTrailingStepPoints<=0))
     {
      Print("LUMERA PRO | EVENT=INIT_FAILED | Reason=INVALID_BASKET_DYNAMIC_TRAILING");
      return INIT_PARAMETERS_INCORRECT;
     }
   if(InpMinLockPoints<0)
     {
      Print("LUMERA PRO | EVENT=INIT_FAILED | Reason=INVALID_MIN_LOCK_POINTS");
      return INIT_PARAMETERS_INCORRECT;
     }

   // CORRECAO B1: um unico filling mode para OrderCheck e para o envio real.
   gFillingMode=GetFillingMode();
   gCurrentConfigHash=BuildCurrentConfigHash();
   LUMPRO_InitializeRuntimeIdentity();
   LUMPRO_CleanupLegacyGlobalsIfSafe();
   ResetContract(gContract);
   LoadPersistedBasketState();
   trade.SetExpertMagicNumber(InpMagicNumber);
   trade.SetDeviationInPoints(InpDeviationPoints);
   trade.SetTypeFilling(gFillingMode);
   trade.SetAsyncMode(false);

   gHandleEMA=iMA(_Symbol,PERIOD_M1,InpTrendEMAPeriod,0,MODE_EMA,PRICE_CLOSE);
   gHandleATR=iATR(_Symbol,PERIOD_M1,InpATRPeriod);

   if(gHandleEMA==INVALID_HANDLE || gHandleATR==INVALID_HANDLE)
     {
      Print("LUMERA PRO | EVENT=INIT_FAILED | Reason=INDICATOR_HANDLE_FAILED | Error=",GetLastError());
      return INIT_FAILED;
     }

   ArraySetAsSeries(gEMA,true);
   ArraySetAsSeries(gATR,true);
   ResetBasketStruct(gBasket);
   ResetSignal(gLastSignal);

   gCurrentDayStart=DayStart(TimeCurrent());
   RefreshDayStats(true);
   RefreshPeriodStats(true);
   double today=gDayNet;
   gDayStartBalance=AccountInfoDouble(ACCOUNT_BALANCE)-today;
   if(gDayStartBalance<=0.0) gDayStartBalance=AccountInfoDouble(ACCOUNT_BALANCE);

   RefreshIndicators();
   RefreshBasketState();
   ReconcileBasketStateAfterRestart();
   RefreshBasketState();
   gPrevBasketActive=gBasket.active;
   gPrevBasketPositions=gBasket.positions;

   gPanelMinimized=InpPanelStartMinimized;
   if(InpShowPanel)
      CreatePanel();

   // Timer e' autoridade de scheduler: painel, heartbeat externo e health-check
   // de telemetria. WebRequest nunca roda a cada tick.
   EventSetTimer(1);
   if(InpUseNewsFilter && (bool)MQLInfoInteger(MQL_TESTER))
      LogEvent(InpTesterAllowNewsBypass?"TESTER_NEWS_BYPASS_EXPLICIT":"TESTER_NEWS_FILTER_UNAVAILABLE",
               InpTesterAllowNewsBypass?"NEWS_PARITY_NOT_VALIDATED":"FailClosed=true");

   gState=STATE_INIT;
   UpdateState();

   LogEvent("CONFIG",
            "Product="+LUMPRO_PRODUCT_NAME+" | ProductVersion="+LUMPRO_PRODUCT_VERSION+" | BuildID="+LUMPRO_BUILD_ID+" | ReleaseState="+LUMPRO_RELEASE_STATE+" | Schema="+LUMPRO_SCHEMA_VERSION+" | ConfigHash="+gCurrentConfigHash+" | TrendMode="+EnumToString(InpTrendFilterMode)+
            " | BasketStopMode="+BasketStopModeToString()+
            " | BasketStopPercent="+DoubleToString(InpBasketStopPercent,2)+
            " | BasketStopMoney="+DoubleToString(InpBasketStopMoney,2)+
            " | BasketStopPoints="+IntegerToString(InpBasketStopPoints)+
            " | InitialTP="+IntegerToString(InpInitialTPPoints)+
            " | BasketTP="+IntegerToString(InpBasketTPPoints)+
            " | ElasticTP="+(CfgUseElasticTP()?"true":"false")+
            " | MinLockPoints="+IntegerToString(InpMinLockPoints)+
            " | DynamicTrailing="+(InpUseDynamicTrailing?"true":"false")+
            " | BasketDynamicTrailing="+(InpUseBasketDynamicTrailing?"true":"false")+
            " | RecoveryMode=GRID_ELIGIBLE_WITH_THESIS_GUARD | ContractRisk=FROZEN_ON_L0_FILL"+
            " | FillingMode="+EnumToString(gFillingMode)+
            " | MaxSpreadATRPercent="+DoubleToString(InpMaxSpreadATRPercent,1)+
            " | TrailUnit="+(CfgTrailUnit()==TRAIL_UNIT_MONEY?"MONEY":"POINTS")+
            " | SessionFilter="+(InpUseSessionFilter?"true":"false")+
            " | BlockAfterOpen="+IntegerToString(InpBlockMinutesAfterOpen)+
            " | BlockBeforeClose="+IntegerToString(InpBlockMinutesBeforeClose)+
            " | ForceCloseBeforeEnd="+(InpForceCloseBeforeSessionEnd?"true":"false")+
            " | MinStopRoomGrids="+DoubleToString(InpMinStopRoomGrids,2)+
            " | MarketWindowFilter="+(InpUseMarketWindowFilter?"true":"false")+
            " | BlackoutGMT="+InpBlackoutWindowsGMT+
            " | ServerGmtOffsetMin="+IntegerToString(ServerGmtOffsetMinutes()));

   //--- CORRECAO D5: validacao de coerencia de risco, explicita no log.
   if(InpBasketStopMode==BASKET_STOP_EQUITY_PERCENT &&
      InpDailyLossLimitPct>0.0 && InpBasketStopPercent>InpDailyLossLimitPct)
      LogEvent("CONFIG_WARNING",
               "Reason=BASKET_STOP_ABOVE_DAILY_LIMIT"+
               " | BasketStopPercent="+DoubleToString(InpBasketStopPercent,2)+
               " | DailyLossLimitPct="+DoubleToString(InpDailyLossLimitPct,2)+
               " | Effect=UM_UNICO_CESTO_PODE_ULTRAPASSAR_O_LIMITE_DIARIO_DE_UMA_VEZ");

   if(InpTrailUnit==TRAIL_UNIT_POINTS && InpUseDynamicTrailing &&
      (InpTrailingActivationPoints-InpTrailingPoints)<InpMinLockPoints)
      LogEvent("CONFIG_WARNING",
               "Reason=SINGLE_TRAIL_GIVEBACK"+
               " | Activation="+IntegerToString(InpTrailingActivationPoints)+
               " | Trailing="+IntegerToString(InpTrailingPoints)+
               " | LockedAtActivation="+IntegerToString(InpTrailingActivationPoints-InpTrailingPoints)+
               " | MinLockPoints="+IntegerToString(InpMinLockPoints));

   if(InpTrailUnit==TRAIL_UNIT_POINTS && InpUseBasketDynamicTrailing &&
      (InpBasketTrailActivationPoints-InpBasketTrailingPoints)<InpMinLockPoints)
      LogEvent("CONFIG_WARNING",
               "Reason=BASKET_TRAIL_GIVEBACK"+
               " | Activation="+IntegerToString(InpBasketTrailActivationPoints)+
               " | Trailing="+IntegerToString(InpBasketTrailingPoints)+
               " | LockedAtActivation="+IntegerToString(InpBasketTrailActivationPoints-InpBasketTrailingPoints)+
               " | MinLockPoints="+IntegerToString(InpMinLockPoints));

   if(CfgTrailUnit()==TRAIL_UNIT_MONEY)
     {
      if(InpTrailActivationMoney<=InpTrailDistanceMoney)
         LogEvent("CONFIG_WARNING",
                  "Reason=MONEY_TRAIL_GIVEBACK_SINGLE"+
                  " | Activation="+DoubleToString(InpTrailActivationMoney,2)+
                  " | Distance="+DoubleToString(gContract.active?gContract.trailDistanceMoney:InpTrailDistanceMoney,2)+
                  " | Effect=PODE_DEVOLVER_TODO_O_GANHO");
      if(InpBasketTrailActivationMoney<=InpBasketTrailDistanceMoney)
         LogEvent("CONFIG_WARNING",
                  "Reason=MONEY_TRAIL_GIVEBACK_BASKET"+
                  " | Activation="+DoubleToString(InpBasketTrailActivationMoney,2)+
                  " | Distance="+DoubleToString(gContract.active?gContract.basketTrailDistanceMoney:InpBasketTrailDistanceMoney,2)+
                  " | Effect=PODE_DEVOLVER_TODO_O_GANHO");
     }

   if(CfgUseElasticTP())
      LogEvent("CONFIG_WARNING",
               "Reason=ELASTIC_TP_ACTIVE"+
               " | Effect=TP_NUNCA_E_ATINGIDO_APOS_ATIVAR_O_TRAILING"+
               " | Exit=SEMPRE_PELO_TRAILING_STOP");

   if(InpMaxBasketVolume<=0.0)
      LogEvent("CONFIG_WARNING","Reason=MAX_BASKET_VOLUME_DISABLED | InpMaxBasketVolume=0");

   //--- CORRECAO D5: projecao de pior caso.
   double worstVol=ProjectedWorstCaseVolume();
   double marginWorst=0.0;
   double refPrice=SymbolInfoDouble(_Symbol,SYMBOL_ASK);
   if(refPrice<=0.0) refPrice=SymbolInfoDouble(_Symbol,SYMBOL_BID);
   if(!OrderCalcMargin(ORDER_TYPE_BUY,_Symbol,NormalizeVolume(worstVol),refPrice,marginWorst))
      marginWorst=0.0;

   LogEvent("RISK_PROJECTION",
            "MaxRecoveryLevels="+IntegerToString(CfgMaxRecoveryLevels())+
            " | LastLevelLot="+DoubleToString(InpInitialLot*MathPow(InpMultiplier,(double)InpMaxRecoveryLevels),2)+
            " | WorstCaseTotalVolume="+DoubleToString(worstVol,2)+
            " | EstimatedMarginAtWorstCase="+DoubleToString(marginWorst,2)+
            " | Equity="+DoubleToString(AccountInfoDouble(ACCOUNT_EQUITY),2)+
            " | GridMode="+(InpRecoveryGridMode==RECOVERY_GRID_ATR?"ATR":"FIXO")+
            " | GridDistancePoints="+IntegerToString(InpGridDistancePoints)+
            " | GridATRMult="+DoubleToString(InpGridATRMultiplier,2)+
            " | GridMin="+IntegerToString(InpGridMinPoints)+
            " | GridMax="+IntegerToString(InpGridMaxPoints)+
            " | MaxAdverseRangeCoveredPoints="+IntegerToString(InpGridDistancePoints*InpMaxRecoveryLevels));

   //--- v1.09: registra as sessoes lidas da corretora, para conferencia.
   if(InpUseSessionFilter)
     {
      MqlDateTime dnow; TimeToStruct(TimeTradeServer(),dnow);
      ENUM_DAY_OF_WEEK dw=(ENUM_DAY_OF_WEEK)dnow.day_of_week;
      string sess="";
      datetime sf=0,st=0;
      for(int i=0;i<8;i++)
        {
         if(!SymbolInfoSessionTrade(_Symbol,dw,i,sf,st)) break;
         if(sess!="") sess+=" , ";
         sess+=TimeToString(sf,TIME_MINUTES)+"-"+TimeToString(st,TIME_MINUTES);
        }
      if(sess=="") sess="NENHUMA_DECLARADA";
      bool inS=false; int fo=0,tc=0;
      GetSessionBounds(inS,fo,tc);
      LogEvent("SESSION_INFO",
               "DayOfWeek="+EnumToString(dw)+
               " | Sessions="+sess+
               " | InSession="+(inS?"true":"false")+
               " | MinutesFromOpen="+IntegerToString(fo)+
               " | MinutesToClose="+IntegerToString(tc));
     }

   //--- LUMERA PRO: inicializa telemetria causal. No Tester, a camada
   // externa somente e' declarada validada se houver replay historico cobrindo o timestamp.
   if((bool)MQLInfoInteger(MQL_TESTER) && InpExternalNewsMode!=EXTERNAL_NEWS_OFF)
      LUMPRO_UpdateExternalNewsScheduler();

   if(InpEnableCsvTelemetry)
     {
      CaptureMarketSnapshot();
      RefreshPeriodStats(true);
      LUMPRO_WriteRunConfig();
      bool okCsv=CsvEventRow2("EA_INICIADO","telemetria append-only inicializada");
      LUMPRO_WriteNewsIntelligence("INITIAL_STATE");
      LogEvent(okCsv?"CSV_TELEMETRIA_OK":"CSV_TELEMETRIA_FALHOU",
               "Pasta="+TerminalInfoString(TERMINAL_DATA_PATH)+"\\MQL5\\Files\\"+InpCsvFolder+
               " | CurrentPart="+gCurrentCsvPart+
               " | Erro="+IntegerToString(gCsvLastError));
     }

   LogEvent("EA_INITIALIZED",
            "Product="+LUMPRO_PRODUCT_NAME+
            " | ProductVersion="+LUMPRO_PRODUCT_VERSION+
            " | BuildID="+LUMPRO_BUILD_ID+
            " | ReleaseState="+LUMPRO_RELEASE_STATE+
            " | Schema="+LUMPRO_SCHEMA_VERSION+
            " | RunID="+gRunID+
            " | CurrentOpenBarUsed=false | FutureDataUsed=false");
   UpdatePanel();
   return INIT_SUCCEEDED;
  }

void OnDeinit(const int reason)
  {
   if(gContract.active) PersistBasketState("DEINIT_"+IntegerToString(reason));
   EventKillTimer();
   if(gHandleEMA!=INVALID_HANDLE) IndicatorRelease(gHandleEMA);
   if(gHandleATR!=INVALID_HANDLE) IndicatorRelease(gHandleATR);
   DeletePanel();
   Comment("");
  }

//+------------------------------------------------------------------+
//| OnTimer - v1.08                                                   |
//| Redesenha SO os relogios. Nao chama UpdatePanel inteiro de        |
//| proposito: o painel le estado de posicoes, e disparar essa        |
//| leitura fora do fluxo de tick abriria espaco para efeito          |
//| colateral (ex.: timeout de confirmacao de ordem contado sem que   |
//| a lista de posicoes tenha sido atualizada por um tick).           |
//+------------------------------------------------------------------+
void OnTimer()
  {
   // WebRequest nunca e executado dentro de OnTick. Como os eventos do MT5
   // sao serializados, o scheduler limita a UM request por ciclo para reduzir
   // o atraso maximo que um timeout externo pode impor ao processamento.
   LUMPRO_UpdateExternalNewsScheduler();

   // Writer abre/fecha cada registro (flush implicito). Se havia falha,
   // uma sonda leve tenta recuperar o writer sem apagar arquivo existente.
   datetime now=TimeCurrent();
   if(InpEnableCsvTelemetry && !gTelemetryHealthy &&
      (gLastTelemetryHealthProbe==0 || now-gLastTelemetryHealthProbe>=30))
     {
      gLastTelemetryHealthProbe=now;
      LUMPRO_WriteRiskState("TELEMETRY_HEALTH_PROBE");
     }

   if(InpShowPanel)
     {
      UpdateClock();
      ChartRedraw(0);
     }
  }

//+------------------------------------------------------------------+
//| OnChartEvent - v1.08                                              |
//| Unico ponto de interacao do painel: o botao recolher/expandir.    |
//+------------------------------------------------------------------+
void OnChartEvent(const int id,const long &lparam,const double &dparam,const string &sparam)
  {
   if(id!=CHARTEVENT_OBJECT_CLICK) return;
   if(!InpShowPanel) return;

   // O botao volta ao estado solto imediatamente; sem isto ele fica
   // visualmente "afundado" apos o clique.
   ObjectSetInteger(0,sparam,OBJPROP_STATE,false);

   if(sparam==PFX+"BTN_TOGGLE")
     {
      TogglePanelMinimized();
      return;
     }

   if(sparam==PFX+"BTN_PAUSE")
     {
      gUserEntryPause=!gUserEntryPause;
      LogEvent("USER_ENTRY_PAUSE","Paused="+(gUserEntryPause?"true":"false"));
      gPanelForceRedraw=true; UpdatePanel(); ChartRedraw(0);
      return;
     }

   if(sparam==PFX+"BTN_CLOSE")
     {
      if(!gBasket.active) return;

      // Duplo clique com janela de 6s: fechar um cesto martingale por
      // engano custa caro demais para depender de um clique so.
      if(!gUserCloseConfirmArmed)
        {
         gUserCloseConfirmArmed=true;
         gUserCloseConfirmUntil=TimeCurrent()+6;
         LogEvent("USER_CLOSE_ARMED","Aguardando confirmacao por 6s");
        }
      else
        {
         gUserCloseConfirmArmed=false;
         LogEvent("USER_CLOSE_CONFIRMED",
                  "Positions="+IntegerToString(gBasket.positions)+
                  " | Volume="+DoubleToString(gBasket.totalVolume,2)+
                  " | Floating="+DoubleToString(gBasket.basketProfit,2));
         CloseAllBasketPositions("USER_MANUAL_CLOSE");
         RefreshBasketState();
        }
      gPanelForceRedraw=true; UpdatePanel(); ChartRedraw(0);
      return;
     }

   if(sparam==PFX+"BTN_CACHE")
     {
      ClearCaches();
      UpdatePanel(); ChartRedraw(0);
      return;
     }

   if(sparam==PFX+"BTN_CSV")
     {
      // Alem do arquivo de deals, forca uma linha em cada arquivo de
      // telemetria: assim um clique prova na hora se a escrita funciona.
      CsvBarRow("EXPORT_MANUAL","clique no painel");
      CsvEventRow("EXPORT_MANUAL","clique no painel",0.0,0.0,"");

      string path=""; int rows=0;
      bool ok=ExportDealsCsv(path,rows);

      if(ok)
        {
         gCsvBtnFeedback="CSV OK  "+IntegerToString(rows)+" linhas";
         Print("LUMERA PRO | CSV EXPORTADO | ",rows," linhas | ",path);
      // O Alert e' proposital: sem ele o usuario clica e nao sabe se
      // funcionou, que foi exatamente o que aconteceu na v1.11.
         Alert("LUMERA PRO: CSV exportado\n",rows," linhas\n",path);
        }
      else
        {
         gCsvBtnFeedback="CSV ERRO "+IntegerToString(gCsvLastError);
         Print("LUMERA PRO | FALHA AO EXPORTAR CSV | erro=",gCsvLastError," - ver aba Experts");
         Alert("LUMERA PRO: falha ao exportar CSV. Erro ",gCsvLastError,
               "\nVer aba Experts / Journal.");
        }
      gCsvBtnUntil=TimeCurrent()+8;
      gPanelForceRedraw=true; UpdatePanel(); ChartRedraw(0);
      return;
     }
  }

//+------------------------------------------------------------------+
//| OnTick                                                           |
//+------------------------------------------------------------------+
void OnTick()
  {
   ResolvePendingExecution();
   UpdateDailyState();
   RefreshBasketState();
   HandleBasketTransition();
   UpdateState();

   if(gEmergencyExitPending)
     {
      CloseAllBasketPositions("EMERGENCY_EXIT_RETRY");
      RefreshBasketState();
     }

   if(gBasket.active) ManageOpenBasketTick();

   if(InpEnableCsvTelemetry && InpCsvLiveIntervalSec>0 && gBasket.active)
     {
      datetime nowT=TimeCurrent();
      if(gCsvLastLive==0 || (nowT-gCsvLastLive)>=InpCsvLiveIntervalSec)
        {
         gCsvLastLive=nowT;
         CsvBarRow("LIVE",StateToString(gState));
         LUMPRO_WriteBasketState("LIVE");
         LUMPRO_WriteRiskState("LIVE");
        }
     }

   bool newBar=IsNewBar();
   if(newBar)
     {
      if(!RefreshIndicators()) { UpdatePanel(); return; }
      if(InpVerboseLogs) LogEvent("NEW_BAR","Bar="+TimeToString(iTime(_Symbol,PERIOD_M1,1),TIME_DATE|TIME_MINUTES)+" | CurrentOpenBarUsed=false | FutureDataUsed=false");
      CaptureMarketSnapshot(); RefreshPeriodStats();

      // No Tester, replay externo e' atualizado apenas em nova barra. Em Live/Demo,
      // WebRequest continua restrito ao OnTimer.
      if((bool)MQLInfoInteger(MQL_TESTER) && InpExternalNewsMode!=EXTERNAL_NEWS_OFF)
         LUMPRO_UpdateExternalNewsScheduler();
      LUMPRO_UpdateNewsMarketConfirmation();

      if(gBasket.active) EvaluateRecoveryThesisOnClosedBar();

      string csvDecisao="AGUARDA",csvMotivo="";
      double atr=(ArraySize(gATR)>1 ? gATR[1] : 0.0);
      gCurrentSignalID=LUMPRO_NewId("SIG",gSignalCounter);
      gCurrentDecisionID="";
      gCurrentIntentID="";

      if(atr>0.0 && !gBasket.active && gPersistenceState!=PERSIST_MISMATCH)
        {
         SignalContext sig; ResetSignal(sig);
         bool hasSignal=BuildInitialSignal(sig);
         if(hasSignal)
           {
            gCurrentDecisionID=LUMPRO_NewId("DEC",gDecisionCounter);
            string blockReason="";
            if(CanOpenNewBasket(sig,blockReason))
              {
               csvDecisao="ENTRADA"; csvMotivo=(sig.direction>0?"BUY":"SELL");
               LUMPRO_WriteSignalFunnel(sig,true,"APPROVED_FOR_EXECUTION","");
               LogEvent("SIGNAL_APPROVED","SignalID="+gCurrentSignalID+" | DecisionID="+gCurrentDecisionID+" | Direction="+(sig.direction>0?"BUY":"SELL")+" | Liquidity="+sig.liquidityType+" | Level="+DoubleToString(sig.liquidityLevel,_Digits)+" | LiquidityScore="+DoubleToString(sig.liquidityScore,1)+" | BuyFlow="+DoubleToString(sig.buyFlowScore,1)+" | SellFlow="+DoubleToString(sig.sellFlowScore,1)+" | Combined="+DoubleToString(sig.combinedScore,1)+" | CurrentOpenBarUsed=false | FutureDataUsed=false");
               SendInitialOrder(sig);
              }
            else
              {
               csvDecisao="BLOQUEADO"; csvMotivo=blockReason;
               LUMPRO_WriteSignalFunnel(sig,true,"BLOCKED",blockReason);
               LogEvent("SIGNAL_REJECTED","SignalID="+gCurrentSignalID+" | DecisionID="+gCurrentDecisionID+" | Reason="+blockReason+" | Direction="+(sig.direction>0?"BUY":"SELL")+" | Combined="+DoubleToString(sig.combinedScore,1));
              }
           }
         else
           {
            csvDecisao="SEM_SETUP"; csvMotivo=gSetupHead;
            gCurrentDecisionID=LUMPRO_NewId("DEC",gDecisionCounter);
            LUMPRO_WriteSignalFunnelSnapshot(1,"NO_STRATEGY_SIGNAL",gSetupHead);
            gCurrentDecisionID=LUMPRO_NewId("DEC",gDecisionCounter);
            LUMPRO_WriteSignalFunnelSnapshot(-1,"NO_STRATEGY_SIGNAL",gSetupHead);
           }
        }
      else if(gBasket.active)
        {
         csvDecisao="EM_GESTAO"; csvMotivo=StateToString(gState);
         LUMPRO_WriteBasketState("CLOSED_BAR");
        }
      else if(gPersistenceState==PERSIST_MISMATCH)
        {
         csvDecisao="BLOQUEADO"; csvMotivo="BASKET_STATE_MISMATCH";
        }

      CsvBarRow(csvDecisao,csvMotivo);
      LUMPRO_WriteRiskState("CLOSED_BAR");
     }
   UpdateState(); UpdatePanel();
  }



//+------------------------------------------------------------------+
//| Identidade / barra                                                |
//+------------------------------------------------------------------+
bool IsAllowedSymbol()
  {
   if(_Symbol==InpAllowedSymbol) return true;
   if(InpAllowBrokerSuffix && StringFind(_Symbol,InpAllowedSymbol)==0) return true;
   return false;
  }

bool IsNewBar()
  {
   datetime t=iTime(_Symbol,PERIOD_M1,0);
   if(t<=0) return false;
   if(t!=gLastBarTime)
     {
      gLastBarTime=t;
      return true;
     }
   return false;
  }

bool RefreshIndicators(int needBars=220)
  {
   int barsNeeded=needBars;
   int trendNeeded=InpTrendConfirmBars+5;
   if(trendNeeded>barsNeeded) barsNeeded=trendNeeded;
   if(InpLiquidityLookback+10>barsNeeded) barsNeeded=InpLiquidityLookback+10;
   if(CopyBuffer(gHandleEMA,0,0,barsNeeded,gEMA)<trendNeeded) return false;
   if(CopyBuffer(gHandleATR,0,0,10,gATR)<3) return false;
   return (gATR[1]>0.0);
  }

void ResetSignal(SignalContext &s)
  {
   s.signalBar=0; s.activationBar=0; s.direction=0;
   s.liquidityLevel=0.0; s.liquidityScore=0.0;
   s.buyFlowScore=0.0; s.sellFlowScore=0.0; s.combinedScore=0.0;
   s.atr=0.0; s.spread=0.0; s.liquidityType="NONE";
  }

void ResetBasketStruct(BasketState &b)
  {
   b.active=false; b.direction=POSITION_TYPE_BUY; b.positions=0; b.recoveryLevel=0;
   b.totalVolume=0.0; b.averagePrice=0.0; b.worstEntry=0.0; b.lastExecutedLot=0.0;
   b.basketProfit=0.0; b.basketFloatingLoss=0.0; b.maxAdverseExcursion=0.0;
   b.maxFavorableExcursion=0.0; b.basketStart=0; b.lastRecovery=0; b.basketId=0;
  }

//+------------------------------------------------------------------+
//| RefreshBasketState                                                |
//| CORRECAO C1: lastExecutedLot = volume da posicao MAIS RECENTE.    |
//| CORRECAO C2: floating inclui SWAP.                                |
//| CORRECAO C3: log de direcao mista limitado por tempo.             |
//+------------------------------------------------------------------+
void RefreshBasketState()
  {
   int count=0,sameCount=0;
   double totalVol=0.0,weighted=0.0,worst=0.0,lastLot=0.0,profit=0.0;
   ENUM_POSITION_TYPE dir=(gContract.active?gContract.initialDirection:POSITION_TYPE_BUY);
   datetime firstTime=0; long newestMsc=-1; bool dirSet=gContract.active; bool mixed=false;

   for(int i=PositionsTotal()-1;i>=0;i--)
     {
      string sym=PositionGetSymbol(i); if(sym!=_Symbol) continue;
      if((ulong)PositionGetInteger(POSITION_MAGIC)!=InpMagicNumber) continue;
      ENUM_POSITION_TYPE pt=(ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE);
      if(!dirSet) { dir=pt; dirSet=true; }
      if(pt!=dir) mixed=true;
      double vol=PositionGetDouble(POSITION_VOLUME); double price=PositionGetDouble(POSITION_PRICE_OPEN);
      double p=PositionGetDouble(POSITION_PROFIT)+PositionGetDouble(POSITION_SWAP); datetime opent=(datetime)PositionGetInteger(POSITION_TIME); long openMsc=(long)PositionGetInteger(POSITION_TIME_MSC);
      count++; totalVol+=vol; profit+=p; if(firstTime==0 || opent<firstTime) firstTime=opent;
      if(pt==dir)
        {
         sameCount++; weighted+=price*vol;
         if(sameCount==1) worst=price; else { if(dir==POSITION_TYPE_BUY && price<worst) worst=price; if(dir==POSITION_TYPE_SELL && price>worst) worst=price; }
         if(openMsc>newestMsc) { newestMsc=openMsc; lastLot=vol; }
        }
     }
   gBasketMixedDirection=mixed;
   if(mixed && (gLastInconsistentLogTime==0 || (TimeCurrent()-gLastInconsistentLogTime)>=30))
     { gLastInconsistentLogTime=TimeCurrent(); gLastPrimaryBlockReason="BASKET_INCONSISTENT_MIXED_DIRECTION"; LogEvent("BASKET_INCONSISTENT_MIXED_DIRECTION","Action=BLOCK_NEW_EXPOSURE | OwnedPositions="+IntegerToString(count)+" | AggregateVolume="+DoubleToString(totalVol,2)); }
   if(count<=0)
     {
      if(!gPrevBasketActive) ResetBasketStruct(gBasket); else { gBasket.active=false; gBasket.positions=0; gBasket.totalVolume=0.0; gBasket.basketProfit=0.0; gBasket.basketFloatingLoss=0.0; }
      return;
     }
   bool wasActive=gBasket.active; ulong oldId=gBasket.basketId; double oldMAE=gBasket.maxAdverseExcursion,oldMFE=gBasket.maxFavorableExcursion; datetime oldStart=gBasket.basketStart;
   gBasket.active=true; gBasket.direction=dir; gBasket.positions=count;
   gBasket.recoveryLevel=(gContract.active?gContract.recoveryLevel:(int)MathMax(0.0,(double)(sameCount-1)));
   gBasket.totalVolume=totalVol; gBasket.averagePrice=(totalVol>0.0 && !mixed ? weighted/totalVol : (sameCount>0?weighted/MathMax(0.00000001,totalVol):0.0));
   gBasket.worstEntry=worst; gBasket.lastExecutedLot=lastLot; gBasket.basketProfit=profit; gBasket.basketFloatingLoss=(profit<0.0?-profit:0.0);
   gBasket.basketStart=(gContract.active?gContract.basketStart:(oldStart>0?oldStart:firstTime)); gBasket.basketId=(gContract.active?gContract.basketId:(oldId>0?oldId:(ulong)TimeCurrent()));
   gBasket.lastRecovery=(gContract.active?gContract.lastRecovery:gBasket.lastRecovery);
   if(!wasActive)
     {
      gBasket.maxAdverseExcursion=0.0;
      gBasket.maxFavorableExcursion=0.0;
      if(!gResearchRestored) LUMPRO_ResetBasketResearchMetrics();
      gResearchRestored=false;
      if(!gContract.active) { gBasket.basketStart=firstTime; gBasket.basketId=(ulong)TimeCurrent(); }
     }
   else { gBasket.maxAdverseExcursion=oldMAE; gBasket.maxFavorableExcursion=oldMFE; }
   if(gBasket.basketProfit<0.0 && -gBasket.basketProfit>gBasket.maxAdverseExcursion) gBasket.maxAdverseExcursion=-gBasket.basketProfit;
   if(gBasket.basketProfit>0.0 && gBasket.basketProfit>gBasket.maxFavorableExcursion) gBasket.maxFavorableExcursion=gBasket.basketProfit;
   LUMPRO_UpdateStageExcursions();
   if(gContract.active) gContract.peakProfit=MathMax(gContract.peakProfit,gBasket.maxFavorableExcursion);
  }



void HandleBasketTransition()
  {
   if(!gPrevBasketActive && gBasket.active)
     {
      gSingleDynamicTrailActive=(gContract.active?gContract.singleTrailActive:false);
      gBasketDynamicTrailActive=(gContract.active?gContract.basketTrailActive:false);
      LogEvent("BASKET_STARTED","BasketId="+StringFormat("%I64u",gBasket.basketId)+" | Direction="+(gBasket.direction==POSITION_TYPE_BUY?"BUY":"SELL")+" | Positions="+IntegerToString(gBasket.positions)+" | Contract="+(gContract.active?"FROZEN":"PENDING"));
     }
   if(gPrevBasketActive && !gBasket.active)
     {
      string brokerReason=GetLatestOwnExitReason(); string reason=(gExitReasonHint!=""?gExitReasonHint:brokerReason); if(reason=="") reason=(gPrevBasketPositions>1?"TARGET_OR_BROKER_CLOSE":"TARGET_OR_TRAILING");
      datetime start=(gContract.active?gContract.basketStart:gBasket.basketStart); double realized=(start>0?GetProfitFrom(start,TimeCurrent()):0.0); long duration=(start>0?(long)(TimeCurrent()-start):0);
      string closeEvent=(brokerReason=="TP"?"BASKET_CLOSED_TARGET":"BASKET_CLOSED"); CsvBasketRow(reason,realized,duration,gPrevBasketPositions);
      LogEvent(closeEvent,"Reason="+reason+" | PreviousPositions="+IntegerToString(gPrevBasketPositions)+" | Realized="+DoubleToString(realized,2)+" | MAE="+DoubleToString(gBasket.maxAdverseExcursion,2)+" | MFE="+DoubleToString(gBasket.maxFavorableExcursion,2)+" | DurationSec="+IntegerToString((int)duration));
      gRecoveryArmed=false; gRecoveryArmedTime=0; gRecoveryArmedPrice=0.0; gExitReasonHint=""; gSingleDynamicTrailActive=false; gBasketDynamicTrailActive=false; gLastKnownBasketTP=0.0;
      if(gBasket.maxAdverseExcursion>gDayWorstMAE) gDayWorstMAE=gBasket.maxAdverseExcursion;
      gExpectedPositions=0; gOrderSentTime=0; gExecutionPending=false; gEmergencyExitPending=false; gMoneyTrailActive=false; gPeakNetMoney=0.0; gMoneyFloor=0.0; gLastCommittedMoneyPeak=0.0;
      ClearPersistedBasketState("BASKET_CLOSED"); ResetBasketStruct(gBasket); RefreshDayStats(true); RefreshPeriodStats(true);
     }
   gPrevBasketActive=gBasket.active; gPrevBasketPositions=gBasket.positions;
  }



//+------------------------------------------------------------------+
//| Estado diario / resultado do dia                                  |
//+------------------------------------------------------------------+
datetime DayStart(datetime t)
  {
   MqlDateTime dt; TimeToStruct(t,dt); dt.hour=0; dt.min=0; dt.sec=0; return StructToTime(dt);
  }

double GetProfitFrom(datetime from,datetime to)
  {
   if(!HistorySelect(from,to)) return 0.0;
   double result=0.0;
   int total=HistoryDealsTotal();
   for(int i=0;i<total;i++)
     {
      ulong ticket=HistoryDealGetTicket(i);
      if(ticket==0) continue;
      if(HistoryDealGetString(ticket,DEAL_SYMBOL)!=_Symbol) continue;
      if((ulong)HistoryDealGetInteger(ticket,DEAL_MAGIC)!=InpMagicNumber) continue;
      ENUM_DEAL_TYPE dt=(ENUM_DEAL_TYPE)HistoryDealGetInteger(ticket,DEAL_TYPE);
      if(dt!=DEAL_TYPE_BUY && dt!=DEAL_TYPE_SELL) continue;
      result+=HistoryDealGetDouble(ticket,DEAL_PROFIT);
      result+=HistoryDealGetDouble(ticket,DEAL_SWAP);
      result+=HistoryDealGetDouble(ticket,DEAL_COMMISSION);
     }
   return result;
  }

//+------------------------------------------------------------------+
//| LUMERA PRO - GetDayPnLBreakdown                                        |
//| Agrupa os deals por POSITION_ID e classifica cada posicao         |
//| fechada como ganho ou perda. grossWin+grossLoss == net.           |
//| Observacao honesta: uma posicao aberta ontem e fechada hoje tem   |
//| a comissao de entrada fora da janela (mesma convencao ja usada    |
//| pelo calculo de lucro diario da v1.07).                           |
//+------------------------------------------------------------------+
void GetDayPnLBreakdown(datetime from,datetime to,double &grossWin,double &grossLoss,double &net,int &wins,int &losses)
  {
   grossWin=0.0; grossLoss=0.0; net=0.0; wins=0; losses=0;
   if(!HistorySelect(from,to)) return;

   long   posIds[];
   double posNet[];
   int    n=0;

   int total=HistoryDealsTotal();
   for(int i=0;i<total;i++)
     {
      ulong ticket=HistoryDealGetTicket(i);
      if(ticket==0) continue;
      if(HistoryDealGetString(ticket,DEAL_SYMBOL)!=_Symbol) continue;
      if((ulong)HistoryDealGetInteger(ticket,DEAL_MAGIC)!=InpMagicNumber) continue;
      ENUM_DEAL_TYPE dt=(ENUM_DEAL_TYPE)HistoryDealGetInteger(ticket,DEAL_TYPE);
      if(dt!=DEAL_TYPE_BUY && dt!=DEAL_TYPE_SELL) continue;

      double v=HistoryDealGetDouble(ticket,DEAL_PROFIT)
              +HistoryDealGetDouble(ticket,DEAL_SWAP)
              +HistoryDealGetDouble(ticket,DEAL_COMMISSION);
      net+=v;

      long pid=(long)HistoryDealGetInteger(ticket,DEAL_POSITION_ID);
      int idx=-1;
      for(int k=0;k<n;k++)
         if(posIds[k]==pid) { idx=k; break; }

      if(idx<0)
        {
         if(n>=DAY_PNL_MAX_POSITIONS) continue;   // net continua correto
         ArrayResize(posIds,n+1);
         ArrayResize(posNet,n+1);
         posIds[n]=pid; posNet[n]=0.0; idx=n; n++;
        }
      posNet[idx]+=v;
     }

   for(int k=0;k<n;k++)
     {
      if(posNet[k]>0.0)      { grossWin+=posNet[k];  wins++;   }
      else if(posNet[k]<0.0) { grossLoss+=posNet[k]; losses++; }
     }
  }

void RefreshDayStats(bool force=false)
  {
   datetime now=TimeCurrent();
   if(!force && gDayStatsRefresh>0 && (now-gDayStatsRefresh)<5) return;
   gDayStatsRefresh=now;
   GetDayPnLBreakdown(DayStart(now),now,gDayGrossWin,gDayGrossLoss,gDayNet,gDayWins,gDayLosses);
  }

double GetTodayProfit()
  {
   RefreshDayStats();
   return gDayNet;
  }

double GetMonthProfit()
  {
   MqlDateTime dt; TimeToStruct(TimeCurrent(),dt); dt.day=1; dt.hour=0; dt.min=0; dt.sec=0;
   return GetProfitFrom(StructToTime(dt),TimeCurrent());
  }

double GetDailyLossLimitMoney()
  {
   if(InpDailyLossLimitPct<=0.0) return 0.0;
   double base=(gDayStartBalance>0.0 ? gDayStartBalance : AccountInfoDouble(ACCOUNT_BALANCE));
   return base*InpDailyLossLimitPct/100.0;
  }

void UpdateDailyState()
  {
   static datetime lastCheck=0; datetime now=TimeCurrent(); datetime ds=DayStart(now);
   if(ds==gCurrentDayStart && lastCheck>0 && (now-lastCheck)<5) return; lastCheck=now;
   if(ds!=gCurrentDayStart)
     { gCurrentDayStart=ds; gDailyTargetLock=false; gDailyRiskLock=false; gDayWorstMAE=0.0; gDayStartBalance=AccountInfoDouble(ACCOUNT_BALANCE); RefreshDayStats(true); LogEvent("NEW_TRADING_DAY","DayStartBalance="+DoubleToString(gDayStartBalance,2)); }
   RefreshDayStats(true); RefreshPeriodStats(true); double realized=gDayNet; if(gDayStartBalance<=0.0) gDayStartBalance=AccountInfoDouble(ACCOUNT_BALANCE)-realized;
   if(InpDailyProfitTarget>0.0 && realized>=InpDailyProfitTarget && !gDailyTargetLock) { gDailyTargetLock=true; LogEvent("DAILY_TARGET_REACHED","Today="+DoubleToString(realized,2)); }
   double ownFloating=GetOwnFloatingPnL(); gDailyEffectivePnL=realized+ownFloating;
   double dailyLossLimit=GetDailyLossLimitMoney();
   if(dailyLossLimit>0.0 && gDailyEffectivePnL<=-dailyLossLimit && !gDailyRiskLock)
     { gDailyRiskLock=true; LogEvent("DAILY_LOSS_LOCK","RealizedDailyPnL="+DoubleToString(realized,2)+" | OwnFloatingPnL="+DoubleToString(ownFloating,2)+" | EffectiveDailyPnL="+DoubleToString(gDailyEffectivePnL,2)+" | Limit="+DoubleToString(dailyLossLimit,2)); }
  }



string GetLatestOwnExitReason()
  {
   datetime now=TimeCurrent();
   if(!HistorySelect(now-600,now)) return "";
   for(int i=HistoryDealsTotal()-1;i>=0;i--)
     {
      ulong ticket=HistoryDealGetTicket(i);
      if(ticket==0) continue;
      if(HistoryDealGetString(ticket,DEAL_SYMBOL)!=_Symbol) continue;
      if((ulong)HistoryDealGetInteger(ticket,DEAL_MAGIC)!=InpMagicNumber) continue;
      ENUM_DEAL_ENTRY entry=(ENUM_DEAL_ENTRY)HistoryDealGetInteger(ticket,DEAL_ENTRY);
      if(entry!=DEAL_ENTRY_OUT && entry!=DEAL_ENTRY_OUT_BY) continue;
      ENUM_DEAL_REASON r=(ENUM_DEAL_REASON)HistoryDealGetInteger(ticket,DEAL_REASON);
      if(r==DEAL_REASON_TP) return "TP";
      if(r==DEAL_REASON_SL) return "SL_OR_TRAILING";
      if(r==DEAL_REASON_EXPERT) return "EXPERT_CLOSE";
      if(r==DEAL_REASON_CLIENT) return "CLIENT_CLOSE";
      if(r==DEAL_REASON_MOBILE) return "MOBILE_CLOSE";
      if(r==DEAL_REASON_WEB) return "WEB_CLOSE";
      return EnumToString(r);
     }
   return "";
  }

//+------------------------------------------------------------------+
//| Noticias                                                          |
//+------------------------------------------------------------------+
bool IsNewsBlocked(string &name,string &currency,datetime &when)
  {
   ENUM_NEWS_STATE st=GetNewsState(name,currency,when);
   return (st==NEWS_BLOCKED || st==NEWS_UNAVAILABLE);
  }



bool CheckCurrencyNews(const string currency,const datetime now,string &event_name,datetime &event_time)
  {
   event_name=""; event_time=0;
   if(InpMinutesBeforeNews<0 || InpMinutesAfterNews<0) return false;
   int before=InpMinutesBeforeNews*60,after=InpMinutesAfterNews*60;
   MqlCalendarValue values[];
   ResetLastError();
   int total=CalendarValueHistory(values,now-after,now+before,"",currency);
   if(total<=0) return false;
   bool found=false; double best=DBL_MAX;
   for(int i=0;i<total;i++)
     {
      MqlCalendarEvent ev; if(!CalendarEventById(values[i].event_id,ev)) continue;
      if(ev.time_mode!=CALENDAR_TIMEMODE_DATETIME) continue;
      if(ev.importance<InpMinNewsImportance) continue;
      datetime t=values[i].time;
      if(now<t-before || now>t+after) continue;
      double d=MathAbs((double)(t-now));
      if(!found || d<best) { found=true; best=d; event_name=ev.name; event_time=t; }
     }
   return found;
  }

//+------------------------------------------------------------------+
//| Spread / tendencia                                                |
//+------------------------------------------------------------------+
bool IsSpreadAllowed(double atr,double &spreadPoints,double &spreadAtrPct)
  {
   double ask=SymbolInfoDouble(_Symbol,SYMBOL_ASK),bid=SymbolInfoDouble(_Symbol,SYMBOL_BID);
   double point=SymbolInfoDouble(_Symbol,SYMBOL_POINT);
   if(point<=0.0 || atr<=0.0 || ask<=0.0 || bid<=0.0) return false;
   double spread=ask-bid; spreadPoints=spread/point; spreadAtrPct=(spread/atr)*100.0;
   double cap=CfgMaxSpreadATRPercent();
   if(cap<=0.0) return true;
   return (spreadAtrPct<=cap);
  }

bool IsTrendAllowed(int direction)
  {
   if(InpTrendFilterMode==TREND_FILTER_OFF) return true;
   if(ArraySize(gEMA)<=InpTrendConfirmBars+1) return false;
   if(InpTrendFilterMode==TREND_EMA200_SOFT)
     { double c=iClose(_Symbol,PERIOD_M1,1); return (direction>0 ? c>gEMA[1] : c<gEMA[1]); }

   int n=InpTrendConfirmBars; if(n<1) n=1;
   for(int i=1;i<=n;i++)
     {
      double lo=iLow(_Symbol,PERIOD_M1,i),hi=iHigh(_Symbol,PERIOD_M1,i);
      if(lo<=0.0 || hi<=0.0 || gEMA[i]<=0.0) return false;
      if(direction>0 && lo<=gEMA[i]) return false;
      if(direction<0 && hi>=gEMA[i]) return false;
     }
   return true;
  }

//+------------------------------------------------------------------+
//| Motor de liquidez (inalterado na logica)                          |
//+------------------------------------------------------------------+
bool IsConfirmedSwingLow(int shift,int depth)
  {
   if(shift<=depth || depth<1) return false;
   double v=iLow(_Symbol,PERIOD_M1,shift); if(v<=0.0) return false;
   for(int d=1;d<=depth;d++)
     { if(v>=iLow(_Symbol,PERIOD_M1,shift-d)) return false; if(v>=iLow(_Symbol,PERIOD_M1,shift+d)) return false; }
   return true;
  }

bool IsConfirmedSwingHigh(int shift,int depth)
  {
   if(shift<=depth || depth<1) return false;
   double v=iHigh(_Symbol,PERIOD_M1,shift); if(v<=0.0) return false;
   for(int d=1;d<=depth;d++)
     { if(v<=iHigh(_Symbol,PERIOD_M1,shift-d)) return false; if(v<=iHigh(_Symbol,PERIOD_M1,shift+d)) return false; }
   return true;
  }

void ConsiderLiquidityCandidate(int direction,double level,double baseScore,string type,double atr,LiquidityContext &best)
  {
   if(level<=0.0 || atr<=0.0) return;
   double point=SymbolInfoDouble(_Symbol,SYMBOL_POINT); if(point<=0.0) return;
   double lo=iLow(_Symbol,PERIOD_M1,1),hi=iHigh(_Symbol,PERIOD_M1,1),cl=iClose(_Symbol,PERIOD_M1,1);
   double minSweep=atr*InpSweepMinATR,maxSweep=atr*InpSweepMaxATR;
   double nearDist=MathMax(atr*InpLiquidityNearATR,InpEqualLiquidityMinPoints*point);
   double score=0.0; string evType="";

   if(direction>0)
     {
      double penetration=level-lo;
      if(lo<level && cl>level && penetration>=minSweep && penetration<=maxSweep) { score=baseScore; evType="SWEEP_"+type; }
      else if(MathAbs(lo-level)<=nearDist && cl>level) { score=MathMin(baseScore,50.0); evType="RETEST_"+type; }
      else if(MathAbs(cl-level)<=nearDist) { score=MathMin(baseScore,30.0); evType="NEAR_"+type; }
     }
   else
     {
      double penetration=hi-level;
      if(hi>level && cl<level && penetration>=minSweep && penetration<=maxSweep) { score=baseScore; evType="SWEEP_"+type; }
      else if(MathAbs(hi-level)<=nearDist && cl<level) { score=MathMin(baseScore,50.0); evType="RETEST_"+type; }
      else if(MathAbs(cl-level)<=nearDist) { score=MathMin(baseScore,30.0); evType="NEAR_"+type; }
     }

   if(score>best.score) { best.valid=(score>0.0); best.level=level; best.score=score; best.type=evType; }
  }

double FindEqualLiquidityLevel(int direction,double atr)
  {
   double point=SymbolInfoDouble(_Symbol,SYMBOL_POINT); if(point<=0.0 || atr<=0.0) return 0.0;
   double tol=MathMax(InpEqualLiquidityMinPoints*point,atr*InpEqualLiquidityATR);
   double swings[]; int count=0;
   int depth=InpSwingDepth; if(depth<1) depth=1;
   int maxShift=InpLiquidityLookback; if(maxShift<depth+5) maxShift=depth+5;

   for(int i=depth+1;i<=maxShift;i++)
     {
      bool ok=(direction>0 ? IsConfirmedSwingLow(i,depth) : IsConfirmedSwingHigh(i,depth));
      if(!ok) continue;
      double v=(direction>0 ? iLow(_Symbol,PERIOD_M1,i) : iHigh(_Symbol,PERIOD_M1,i));
      ArrayResize(swings,count+1); swings[count]=v; count++; if(count>=40) break;
     }
   if(count<2) return 0.0;

   double signalPrice=(direction>0 ? iLow(_Symbol,PERIOD_M1,1) : iHigh(_Symbol,PERIOD_M1,1));
   double bestLevel=0.0,bestDist=DBL_MAX;
   for(int a=0;a<count-1;a++)
      for(int b=a+1;b<count;b++)
         if(MathAbs(swings[a]-swings[b])<=tol)
           {
            double level=(swings[a]+swings[b])*0.5;
            double d=MathAbs(signalPrice-level);
            if(d<bestDist) { bestDist=d; bestLevel=level; }
           }
   return bestLevel;
  }

double FindExtremeLevel(int direction,int lookback)
  {
   if(lookback<5) lookback=5;
   double level=0.0;
   for(int i=2;i<2+lookback;i++)
     {
      double v=(direction>0 ? iLow(_Symbol,PERIOD_M1,i) : iHigh(_Symbol,PERIOD_M1,i));
      if(v<=0.0) continue;
      if(level==0.0) level=v;
      else { if(direction>0 && v<level) level=v; if(direction<0 && v>level) level=v; }
     }
   return level;
  }

void EvaluateLiquidity(int direction,double atr,LiquidityContext &out)
  {
   out.valid=false; out.level=0.0; out.score=0.0; out.type="NONE";
   double pd=(direction>0 ? iLow(_Symbol,PERIOD_D1,1) : iHigh(_Symbol,PERIOD_D1,1));
   ConsiderLiquidityCandidate(direction,pd,90.0,(direction>0?"PDL":"PDH"),atr,out);
   double equalLevel=FindEqualLiquidityLevel(direction,atr);
   if(equalLevel>0.0) ConsiderLiquidityCandidate(direction,equalLevel,100.0,(direction>0?"EQUAL_LOW":"EQUAL_HIGH"),atr,out);

   int depth=InpSwingDepth; if(depth<1) depth=1;
   int maxShift=InpLiquidityLookback; if(maxShift<depth+5) maxShift=depth+5;
   for(int i=depth+1;i<=maxShift;i++)
     {
      bool ok=(direction>0 ? IsConfirmedSwingLow(i,depth) : IsConfirmedSwingHigh(i,depth));
      if(!ok) continue;
      double level=(direction>0 ? iLow(_Symbol,PERIOD_M1,i) : iHigh(_Symbol,PERIOD_M1,i));
      ConsiderLiquidityCandidate(direction,level,80.0,(direction>0?"SWING_LOW":"SWING_HIGH"),atr,out);
     }

   ConsiderLiquidityCandidate(direction,FindExtremeLevel(direction,InpExtremeLookbackFast),70.0,(direction>0?"EXTREME_LOW_60":"EXTREME_HIGH_60"),atr,out);
   ConsiderLiquidityCandidate(direction,FindExtremeLevel(direction,InpExtremeLookbackSlow),70.0,(direction>0?"EXTREME_LOW_120":"EXTREME_HIGH_120"),atr,out);
  }

//+------------------------------------------------------------------+
//| Candle Flow (inalterado; removido o parametro atr nao utilizado)  |
//+------------------------------------------------------------------+
double BodyScore(int direction,int shift)
  {
   double o=iOpen(_Symbol,PERIOD_M1,shift),c=iClose(_Symbol,PERIOD_M1,shift),h=iHigh(_Symbol,PERIOD_M1,shift),l=iLow(_Symbol,PERIOD_M1,shift);
   double range=h-l; if(range<=0.0) return 0.0;
   bool dirOk=(direction>0 ? c>o : c<o); if(!dirOk) return 0.0;
   double ratio=MathAbs(c-o)/range;
   if(ratio>=0.70) return 30.0;
   if(ratio>=0.55) return 25.0;
   if(ratio>=0.40) return 18.0;
   if(ratio>=0.25) return 10.0;
   return 0.0;
  }

double CloseLocationScore(int direction,int shift)
  {
   double c=iClose(_Symbol,PERIOD_M1,shift),h=iHigh(_Symbol,PERIOD_M1,shift),l=iLow(_Symbol,PERIOD_M1,shift);
   double range=h-l; if(range<=0.0) return 0.0;
   double loc=(direction>0 ? (c-l)/range : (h-c)/range);
   if(loc>=0.85) return 20.0;
   if(loc>=0.70) return 15.0;
   if(loc>=0.60) return 10.0;
   if(loc>=0.50) return 5.0;
   return 0.0;
  }

double WickScore(int direction,int shift)
  {
   double o=iOpen(_Symbol,PERIOD_M1,shift),c=iClose(_Symbol,PERIOD_M1,shift),h=iHigh(_Symbol,PERIOD_M1,shift),l=iLow(_Symbol,PERIOD_M1,shift);
   double range=h-l; if(range<=0.0) return 0.0;
   double upper=h-MathMax(o,c),lower=MathMin(o,c)-l;
   double wick=(direction>0 ? lower : upper),opposite=(direction>0 ? upper : lower),ratio=wick/range;
   if(ratio>=0.45 && wick>opposite*1.25) return 15.0;
   if(ratio>=0.30 && wick>opposite) return 12.0;
   if(ratio>=0.20) return 8.0;
   if(ratio>=0.12) return 4.0;
   return 0.0;
  }

double PersistenceScore(int direction,int lookback)
  {
   if(lookback<2) lookback=2;
   double bull=0.0,bear=0.0;
   for(int i=1;i<=lookback;i++)
     {
      double o=iOpen(_Symbol,PERIOD_M1,i),c=iClose(_Symbol,PERIOD_M1,i);
      if(c>o) bull+=(c-o); else if(c<o) bear+=(o-c);
     }
   double total=bull+bear; if(total<=0.0) return 0.0;
   double ratio=(direction>0 ? bull : bear)/total;
   if(ratio>=0.80) return 15.0;
   if(ratio>=0.68) return 12.0;
   if(ratio>=0.58) return 8.0;
   if(ratio>=0.52) return 4.0;
   return 0.0;
  }

double MicrostructureScore(int direction)
  {
   double c1=iClose(_Symbol,PERIOD_M1,1),h1=iHigh(_Symbol,PERIOD_M1,1),l1=iLow(_Symbol,PERIOD_M1,1);
   double c2=iClose(_Symbol,PERIOD_M1,2),h2=iHigh(_Symbol,PERIOD_M1,2),l2=iLow(_Symbol,PERIOD_M1,2);
   double h3=iHigh(_Symbol,PERIOD_M1,3),l3=iLow(_Symbol,PERIOD_M1,3);
   if(direction>0)
     { if(c1>h2) return 10.0; if(l1>l2 && c1>c2) return 8.0; if(l2>l3 && c1>c2) return 5.0; }
   else
     { if(c1<l2) return 10.0; if(h1<h2 && c1<c2) return 8.0; if(h2<h3 && c1<c2) return 5.0; }
   return 0.0;
  }

double VolumeScore()
  {
   if(!InpUseTickVolume) return 0.0;
   int n=InpVolumeLookback; if(n<5) n=5;
   long v1=iVolume(_Symbol,PERIOD_M1,1); if(v1<=0) return 0.0;
   double avg=0.0; int cnt=0;
   for(int i=2;i<2+n;i++) { long v=iVolume(_Symbol,PERIOD_M1,i); if(v<=0) continue; avg+=(double)v; cnt++; }
   if(cnt<=0) return 0.0;
   avg/=cnt; if(avg<=0.0) return 0.0;
   double ratio=(double)v1/avg,full=InpVolumeFullScoreRatio; if(full<=1.0) full=1.20;
   if(ratio>=full) return 10.0;
   if(ratio>=1.10) return 7.0;
   if(ratio>=1.00) return 4.0;
   return 0.0;
  }

void CalculateFlowScores(double &buyScore,double &sellScore,bool logResult=true)
  {
   int lb=InpFlowLookback; if(lb<2) lb=2;
   double vScore=VolumeScore();
   buyScore =BodyScore(1,1)+CloseLocationScore(1,1)+WickScore(1,1)+PersistenceScore(1,lb)+MicrostructureScore(1)+vScore;
   sellScore=BodyScore(-1,1)+CloseLocationScore(-1,1)+WickScore(-1,1)+PersistenceScore(-1,lb)+MicrostructureScore(-1)+vScore;
   if(buyScore>100.0)  buyScore=100.0;
   if(sellScore>100.0) sellScore=100.0;
   if(logResult && InpVerboseLogs)
     {
      string ev="FLOW_NEUTRAL";
      if(buyScore>=InpMinFlowScore && buyScore>=sellScore+InpFlowDominance) ev="FLOW_BUY";
      else if(sellScore>=InpMinFlowScore && sellScore>=buyScore+InpFlowDominance) ev="FLOW_SELL";
      LogEvent(ev,"BuyFlow="+DoubleToString(buyScore,1)+" | SellFlow="+DoubleToString(sellScore,1));
     }
  }

bool BuildInitialSignal(SignalContext &sig)
  {
   ResetSignal(sig);
   double atr=(ArraySize(gATR)>1 ? gATR[1] : 0.0); if(atr<=0.0) return false;
   double buyFlow=0.0,sellFlow=0.0; CalculateFlowScores(buyFlow,sellFlow,true);
   LiquidityContext buyLiq,sellLiq; EvaluateLiquidity(1,atr,buyLiq); EvaluateLiquidity(-1,atr,sellLiq);

   if(InpVerboseLogs && buyLiq.valid)
     {
      string ev=(StringFind(buyLiq.type,"SWEEP_")==0 ? "LIQUIDITY_SWEEP" : (StringFind(buyLiq.type,"RETEST_")==0 ? "LIQUIDITY_RETEST" : "LIQUIDITY_DETECTED"));
      LogEvent(ev,"Direction=BUY | Type="+buyLiq.type+" | Level="+DoubleToString(buyLiq.level,_Digits)+" | Score="+DoubleToString(buyLiq.score,1));
     }
   if(InpVerboseLogs && sellLiq.valid)
     {
      string ev=(StringFind(sellLiq.type,"SWEEP_")==0 ? "LIQUIDITY_SWEEP" : (StringFind(sellLiq.type,"RETEST_")==0 ? "LIQUIDITY_RETEST" : "LIQUIDITY_DETECTED"));
      LogEvent(ev,"Direction=SELL | Type="+sellLiq.type+" | Level="+DoubleToString(sellLiq.level,_Digits)+" | Score="+DoubleToString(sellLiq.score,1));
     }

   bool buyOk=InpAllowBuy && IsTrendAllowed(1) && buyLiq.valid && buyLiq.score>=InpMinEntryLiquidityScore && buyFlow>=InpMinFlowScore && buyFlow>=sellFlow+InpFlowDominance;
   bool sellOk=InpAllowSell && IsTrendAllowed(-1) && sellLiq.valid && sellLiq.score>=InpMinEntryLiquidityScore && sellFlow>=InpMinFlowScore && sellFlow>=buyFlow+InpFlowDominance;
   double buyCombined=(buyLiq.valid ? 0.40*buyLiq.score+0.60*buyFlow : 0.0);
   double sellCombined=(sellLiq.valid ? 0.40*sellLiq.score+0.60*sellFlow : 0.0);

   if(buyOk && buyCombined>=InpMinCombinedScore && (!sellOk || buyCombined>=sellCombined))
     { sig.direction=1; sig.liquidityLevel=buyLiq.level; sig.liquidityScore=buyLiq.score; sig.liquidityType=buyLiq.type; sig.combinedScore=buyCombined; }
   else if(sellOk && sellCombined>=InpMinCombinedScore)
     { sig.direction=-1; sig.liquidityLevel=sellLiq.level; sig.liquidityScore=sellLiq.score; sig.liquidityType=sellLiq.type; sig.combinedScore=sellCombined; }
   else
     {
      if(InpVerboseLogs)
         LogEvent("SIGNAL_REJECTED",
                  "Reason=SETUP_SCORE_NOT_MET | BuyLiq="+DoubleToString(buyLiq.score,1)+
                  " | SellLiq="+DoubleToString(sellLiq.score,1)+
                  " | BuyFlow="+DoubleToString(buyFlow,1)+
                  " | SellFlow="+DoubleToString(sellFlow,1)+
                  " | BuyCombined="+DoubleToString(buyCombined,1)+
                  " | SellCombined="+DoubleToString(sellCombined,1));
      return false;
     }

   sig.signalBar=iTime(_Symbol,PERIOD_M1,1); sig.activationBar=iTime(_Symbol,PERIOD_M1,0);
   sig.buyFlowScore=buyFlow; sig.sellFlowScore=sellFlow; sig.atr=atr;
   double sp=0.0,spPct=0.0; IsSpreadAllowed(atr,sp,spPct); sig.spread=sp; gLastSignal=sig;
   return true;
  }

//+------------------------------------------------------------------+
//| Autorizacao                                                       |
//+------------------------------------------------------------------+
bool IsEmergencyCooldownActive()
  {
   if(InpPostEmergencyCooldownSeconds<=0) return false;
   if(gLastEmergencyExitTime<=0) return false;
   return ((TimeCurrent()-gLastEmergencyExitTime)<InpPostEmergencyCooldownSeconds);
  }

//+------------------------------------------------------------------+
//| LUMERA PRO (B6) - guarda anti-duplicacao.                              |
//| Bloqueia um novo envio enquanto a posicao anterior ainda nao       |
//| apareceu na lista do terminal. Sem isto, um grid pode ser          |
//| executado duas vezes com o mesmo lote.                             |
//+------------------------------------------------------------------+
bool IsAwaitingOrderConfirmation(string &reason)
  {
   reason="";
   if(gExecutionPending) { ResolvePendingExecution(); if(gExecutionPending) { reason="EXECUTION_POSTCONDITION_PENDING"; return true; } }
   if(gExpectedPositions<=0) return false;
   if(gBasket.positions>=gExpectedPositions) { gExpectedPositions=0; return false; }
   if((TimeCurrent()-gOrderSentTime)<10) { reason="AWAITING_ORDER_CONFIRMATION"; return true; }
   gPersistenceState=PERSIST_MISMATCH; reason="ORDER_CONFIRMATION_TIMEOUT"; gLastPrimaryBlockReason=reason;
   LogEvent("ORDER_CONFIRMATION_TIMEOUT","Expected="+IntegerToString(gExpectedPositions)+" | Observed="+IntegerToString(gBasket.positions)+" | Action=BLOCK_NEW_EXPOSURE");
   return true;
  }



//+------------------------------------------------------------------+
//| LUMERA PRO - SESSAO DO SIMBOLO                                         |
//|                                                                   |
//| Le as sessoes declaradas pela corretora. Nao ha horario fixo no   |
//| codigo: muda de broker ou de fuso e continua correto.             |
//|                                                                   |
//| O MT5 nunca devolve uma sessao cruzando a meia-noite: ela vem     |
//| partida em "termina 24:00" + "comeca 00:00" no dia seguinte.      |
//| Por isso a continuidade e' verificada nos dois sentidos, senao o  |
//| EA bloquearia um "fechamento" que nao existe.                     |
//+------------------------------------------------------------------+
bool GetSessionBounds(bool &inSession,int &minsFromOpen,int &minsToClose)
  {
   inSession=false; minsFromOpen=99999; minsToClose=99999;

   datetime now=TimeTradeServer();
   if(now<=0) now=TimeCurrent();
   if(now<=0) return false;

   MqlDateTime dt;
   TimeToStruct(now,dt);
   ENUM_DAY_OF_WEEK dow=(ENUM_DAY_OF_WEEK)dt.day_of_week;
   int sec=dt.hour*3600+dt.min*60+dt.sec;

   const int DAYSEC=86400;
   datetime f=0,t=0;

   for(int i=0;i<8;i++)
     {
      if(!SymbolInfoSessionTrade(_Symbol,dow,i,f,t)) break;
      int a=(int)f, b=(int)t;
      if(b<=a) b=DAYSEC;                 // sessao ate o fim do dia
      if(sec<a || sec>b) continue;       // nao e' esta sessao

      inSession=true;

      // Abertura: se a sessao comeca em 00:00 e o dia anterior termina
      // em 24:00, o mercado nunca fechou - nao existe "abertura" aqui.
      bool realOpen=true;
      if(a==0)
        {
         ENUM_DAY_OF_WEEK pv=(ENUM_DAY_OF_WEEK)((dow+6)%7);
         datetime pf=0,pt=0;
         for(int k=0;k<8;k++)
           {
            if(!SymbolInfoSessionTrade(_Symbol,pv,k,pf,pt)) break;
            if((int)pt>=DAYSEC) { realOpen=false; break; }
           }
        }

      // Fechamento: mesma logica no sentido oposto.
      bool realClose=true;
      if(b>=DAYSEC)
        {
         ENUM_DAY_OF_WEEK nx=(ENUM_DAY_OF_WEEK)((dow+1)%7);
         datetime nf=0,nt=0;
         if(SymbolInfoSessionTrade(_Symbol,nx,0,nf,nt) && (int)nf==0)
            realClose=false;
        }

      minsFromOpen=(realOpen  ? (sec-a)/60 : 99999);
      minsToClose =(realClose ? (b-sec)/60 : 99999);
      return true;
     }

   return true;   // consultou com sucesso, mas esta fora de sessao
  }

bool IsSessionWindowAllowed(string &reason)
  {
   reason="";
   bool useFilter=(gContract.active?gContract.useSessionFilter:InpUseSessionFilter);
   int blockAfter=(gContract.active?gContract.blockMinutesAfterOpen:InpBlockMinutesAfterOpen);
   int blockBefore=(gContract.active?gContract.blockMinutesBeforeClose:InpBlockMinutesBeforeClose);
   if(!useFilter) return true;

   bool inSession=false;
   int fromOpen=0,toClose=0;
   // Falha de leitura de sessao durante basket e' fail-closed para NOVA exposicao.
   if(!GetSessionBounds(inSession,fromOpen,toClose))
     { reason="SESSION_DATA_UNAVAILABLE"; return false; }

   if(!inSession)
     {
      reason="MARKET_CLOSED";
      return false;
     }

   if(blockAfter>0 && fromOpen<blockAfter)
     {
      reason="SESSION_OPEN_"+IntegerToString(blockAfter-fromOpen)+"MIN_LEFT";
      return false;
     }

   if(blockBefore>0 && toClose<=blockBefore)
     {
      reason="SESSION_CLOSE_IN_"+IntegerToString(toClose)+"MIN";
      return false;
     }

   return true;
  }


//+------------------------------------------------------------------+
//| LUMERA PRO - LUCRO DA SEMANA E DO MES                                  |
//| Semana comeca na SEGUNDA 00:00 do servidor (mesma base do dia).   |
//+------------------------------------------------------------------+
datetime WeekStart(datetime t)
  {
   MqlDateTime d; TimeToStruct(t,d);
   int dow=d.day_of_week;            // 0 = domingo
   int back=(dow==0 ? 6 : dow-1);
   return DayStart(t)-back*86400;
  }

double GetWeekProfit()
  {
   datetime now=TimeCurrent();
   return GetProfitFrom(WeekStart(now),now);
  }

void RefreshPeriodStats(bool force=false)
  {
   datetime now=TimeCurrent();
   if(!force && gPeriodRefresh>0 && (now-gPeriodRefresh)<15) return;
   gPeriodRefresh=now;
   gWeekProfit =GetWeekProfit();
   gMonthProfit=GetMonthProfit();
  }


//+------------------------------------------------------------------+
//| LUMERA PRO - TELEMETRIA CSV                                            |
//|                                                                   |
//| Tres arquivos por dia, em MQL5\Files\<InpCsvFolder>\:             |
//|   AAAA.MM.DD_SIMBOLO_MAGIC_bars.csv                               |
//|   AAAA.MM.DD_SIMBOLO_MAGIC_events.csv                             |
//|   AAAA.MM.DD_SIMBOLO_MAGIC_baskets.csv                            |
//|                                                                   |
//| Separados de proposito: misturar granularidades num arquivo so    |
//| inviabiliza tabela dinamica. bars = contexto continuo (o que o    |
//| log do MT5 nao tem), events = decisoes, baskets = resultado.      |
//|                                                                   |
//| Escrita abre/fecha a cada linha. E' mais lento que manter o       |
//| handle aberto, mas se o terminal cair nada se perde - e a         |
//| frequencia (1 linha/minuto) torna o custo irrelevante.            |
//+------------------------------------------------------------------+

// Ponto decimal fixo: com locale pt-BR o MT5 escreveria virgula e
// quebraria o separador do CSV.
string CsvNum(double v,int dig)
  {
   string t=DoubleToString(v,dig);
   StringReplace(t,",",".");
   return t;
  }

string CsvSanitize(string t)
  {
   // ':' e '.' no meio do nome sao aceitos, mas caracteres de caminho nao.
   StringReplace(t,":","");
   StringReplace(t,"/","-");
   StringReplace(t,"\\","-");
   StringReplace(t," ","_");
   return t;
  }

string CsvFile(string kind)
  {
   // Compatibilidade interna: somente MARKET_STATE ainda usa o helper legado.
   // O nome efetivo e a rotação são governados por LUMPRO_TelemetryFilePath().
   return LUMPRO_TelemetryFilePath(LUMPRO_TelemetryFamilyForLegacyKind(kind),1);
  }

string CsvErrText(int code)
  {
   switch(code)
     {
      case 5002: return "NOME_DE_ARQUIVO_INVALIDO";
      case 5004: return "NAO_CONSEGUIU_ABRIR";
      case 5018: return "CAMINHO_E_UMA_PASTA";
      case 5019: return "ARQUIVO_NAO_EXISTE";
      case 5020: return "NAO_CONSEGUIU_REESCREVER";
      case 5024: return "PASTA_INEXISTENTE";
     }
   return "ERRO_"+IntegerToString(code);
  }

//+------------------------------------------------------------------+
//| Escrita append.                                                   |
//|                                                                   |
//| CORRECAO LUMERA PRO: a versao anterior abria com FILE_READ|FILE_WRITE. |
//| No MT5 essa combinacao NAO cria arquivo novo - ela falha com      |
//| 5019 quando o arquivo ainda nao existe, e como a primeira         |
//| gravacao do dia e' sempre num arquivo novo, NADA era gravado.     |
//| Agora: arquivo novo -> FILE_WRITE (cria); existente -> READ|WRITE |
//| com seek no fim.                                                  |
//+------------------------------------------------------------------+
bool CsvWrite(string kind,string header,string line)
  {
   if(!InpEnableCsvTelemetry) return false;
   string family=LUMPRO_TelemetryFamilyForLegacyKind(kind);
   return LUMPRO_TelemetryWriteRaw(family,header,line,false);
  }

//+------------------------------------------------------------------+
//| Fotografia do mercado na vela fechada                             |
//+------------------------------------------------------------------+
void CaptureMarketSnapshot()
  {
   gSnap.valid=false;
   gSnap.bar=iTime(_Symbol,PERIOD_M1,1);

   double atr=(ArraySize(gATR)>1 ? gATR[1] : 0.0);
   gSnap.atr=atr;
   gSnap.bid=SymbolInfoDouble(_Symbol,SYMBOL_BID);
   gSnap.ask=SymbolInfoDouble(_Symbol,SYMBOL_ASK);

   double sp=0.0,spPct=0.0;
   IsSpreadAllowed(atr,sp,spPct);
   gSnap.spreadPts=sp; gSnap.spreadAtrPct=spPct;

   double point=SymbolInfoDouble(_Symbol,SYMBOL_POINT);
   gSnap.ema   =(ArraySize(gEMA)>1 ? gEMA[1] : 0.0);
   gSnap.close1=iClose(_Symbol,PERIOD_M1,1);
   gSnap.distEmaPts=(point>0.0 && gSnap.ema>0.0 ? (gSnap.close1-gSnap.ema)/point : 0.0);

   gSnap.trendBuy =IsTrendAllowed(1);
   gSnap.trendSell=IsTrendAllowed(-1);
   gSnap.trendLabel="NEUTRO";
   if(InpTrendFilterMode==TREND_FILTER_OFF)            gSnap.trendLabel="OFF";
   else if(gSnap.trendBuy && !gSnap.trendSell)         gSnap.trendLabel="COMPRA";
   else if(gSnap.trendSell && !gSnap.trendBuy)         gSnap.trendLabel="VENDA";

   gSnap.flowBuy=0.0; gSnap.flowSell=0.0;
   gSnap.liqBuyScore=0.0; gSnap.liqSellScore=0.0;
   gSnap.liqBuyLevel=0.0; gSnap.liqSellLevel=0.0;
   gSnap.liqBuyType="NONE"; gSnap.liqSellType="NONE";
   gSnap.combBuy=0.0; gSnap.combSell=0.0; gSnap.combBest=0.0;

   if(atr>0.0)
     {
      CalculateFlowScores(gSnap.flowBuy,gSnap.flowSell,false);

      LiquidityContext bl,sl;
      EvaluateLiquidity(1,atr,bl);
      EvaluateLiquidity(-1,atr,sl);
      gSnap.liqBuyScore=bl.score;  gSnap.liqBuyLevel=bl.level;  if(bl.type!="") gSnap.liqBuyType=bl.type;
      gSnap.liqSellScore=sl.score; gSnap.liqSellLevel=sl.level; if(sl.type!="") gSnap.liqSellType=sl.type;

      // Mesmas condicoes de BuildInitialSignal: o painel e o CSV nao
      // podem mostrar score que a logica de entrada nao reconheceria.
      bool buyOk =InpAllowBuy  && gSnap.trendBuy  && bl.valid &&
                  bl.score>=InpMinEntryLiquidityScore &&
                  gSnap.flowBuy>=InpMinFlowScore &&
                  gSnap.flowBuy>=gSnap.flowSell+InpFlowDominance;
      bool sellOk=InpAllowSell && gSnap.trendSell && sl.valid &&
                  sl.score>=InpMinEntryLiquidityScore &&
                  gSnap.flowSell>=InpMinFlowScore &&
                  gSnap.flowSell>=gSnap.flowBuy+InpFlowDominance;

      gSnap.combBuy =(buyOk  ? 0.40*bl.score+0.60*gSnap.flowBuy  : 0.0);
      gSnap.combSell=(sellOk ? 0.40*sl.score+0.60*gSnap.flowSell : 0.0);
      gSnap.combBest=MathMax(gSnap.combBuy,gSnap.combSell);
      gSnap.valid=true;
     }

   gSnap.flowSide="NEUTRO";
   if(gSnap.flowBuy>=InpMinFlowScore && gSnap.flowBuy>=gSnap.flowSell+InpFlowDominance)       gSnap.flowSide="COMPRA";
   else if(gSnap.flowSell>=InpMinFlowScore && gSnap.flowSell>=gSnap.flowBuy+InpFlowDominance) gSnap.flowSide="VENDA";

   // volume da vela contra a media das 20 anteriores
   gSnap.volRatio=0.0;
   long v1=iVolume(_Symbol,PERIOD_M1,1);
   if(v1>0)
     {
      double soma=0.0; int c=0;
      for(int i=2;i<22;i++) { long v=iVolume(_Symbol,PERIOD_M1,i); if(v>0){ soma+=(double)v; c++; } }
      if(c>0 && soma>0.0) gSnap.volRatio=(double)v1/(soma/c);
     }
  }

string PersistenceStateText()
  { if(gPersistenceState==PERSIST_OK)return "OK"; if(gPersistenceState==PERSIST_MISMATCH)return "MISMATCH"; return "NONE"; }

string NewsStateText()
  { if(gNewsState==NEWS_BLOCKED)return "BLOCKED"; if(gNewsState==NEWS_UNAVAILABLE)return "UNAVAILABLE"; return "CLEAR"; }

string CatastrophicStateText()
  { if(!gContract.active)return "N/A"; if(!gContract.catastrophicRequired)return "NOT_REQUIRED"; if(gCatastrophicProtectionFailed || !gContract.catastrophicConfirmed)return "FAILED"; return "CONFIRMED"; }

string RecoveryPermissionText()
  {
   if(!gBasket.active)return "N/A";
   if(gPersistenceState!=PERSIST_OK || gBasketMixedDirection || gEmergencyExitPending)return "BLOCKED";
   if(gContract.thesisState==RECOVERY_THESIS_INVALIDATED)return "BLOCKED";
   if(CfgCatastrophicRequired() && (gCatastrophicProtectionFailed || !gContract.catastrophicConfirmed))return "BLOCKED";
   if(gDailyRiskLock)return "BLOCKED";
   if(gBasket.recoveryLevel>=CfgMaxRecoveryLevels())return "MAX_LEVEL";
   return "ELIGIBLE_BY_DISTANCE_PENDING_GATES";
  }

double RecordedLegTotalVolume()
  { double v=0.0; for(int i=0;i<gLegCount;i++)v+=gLegs[i].volume; return v; }

double RecordedInitialLot()
  { if(gLegCount>0 && gLegs[0].volume>0.0)return gLegs[0].volume; return InpInitialLot; }

//+------------------------------------------------------------------+
//| bars.csv - contexto completo, 1 linha por vela                    |
//+------------------------------------------------------------------+
void CsvBarRow(string decisao,string motivo)
  {
   if(!InpEnableCsvTelemetry || !InpCsvBarsEveryBar) return;

   string header=
     "hora_servidor;hora_gmt;hora_local;vela;bid;ask;spread_pts;spread_atr_pct;atr;"
     "ema200;close1;dist_ema_pts;trend;trend_buy;trend_sell;"
     "liq_buy_tipo;liq_buy_score;liq_buy_nivel;liq_sell_tipo;liq_sell_score;liq_sell_nivel;"
     "flow_buy;flow_sell;flow_lado;vol_ratio;"
     "score_buy;score_sell;score_best;score_min;"
     "estado;decisao;motivo;"
     "cesto_ativo;cesto_dir;pernas;volume;preco_medio;pior_preco;alvo;flutuante;mae;mfe;recovery_nivel;"
     "grid_pts;dist_prox_grid_pts;espaco_ate_stop_pts;stop_consumido_pct;"
     "equity;balance;margem_livre;margin_level;"
     "dia_liquido;dia_ganho;dia_perda;dia_v;dia_p;semana_liquido;mes_liquido;"
     "news_bloqueio;news_evento;sessao_ok;min_ate_fechar;pausa_manual;"
     "build;config_hash_atual;config_hash_basket;contrato;persistencia;thesis;recovery_permission;block_reason;"
     "exposure_atual;exposure_projetada;margin_level_atual;margin_level_projetada;basket_net_pnl;money_peak;money_floor;catastrophic;daily_realized;daily_effective;news_state;"
     "external_news_state;external_severity;external_confidence;potential_bias;market_confirm;strategy_confirm;l0_permission;recovery_permission_news;telemetry_state;csv_part";

   datetime srv=TimeTradeServer(); if(srv<=0) srv=TimeCurrent();
   int delta=ServerGmtOffsetMinutes();
   double point=SymbolInfoDouble(_Symbol,SYMBOL_POINT);

   string nn="",nc=""; datetime nt=0;
   bool news=IsNewsBlocked(nn,nc,nt);
   string sessReason="";
   bool sessOk=IsSessionWindowAllowed(sessReason);
   bool inSess=false; int fOpen=0,tClose=0;
   GetSessionBounds(inSess,fOpen,tClose);

   double gridPts=0.0,distProx=0.0,espaco=0.0,stopPct=0.0;
   if(point>0.0)
     {
      gridPts=GetRecoveryDistancePrice(gSnap.atr)/point;
      if(gBasket.active && gBasket.worstEntry>0.0)
        {
         int dir=(gBasket.direction==POSITION_TYPE_BUY?1:-1);
         double px=(dir>0?gSnap.bid:gSnap.ask);
         double trig=(dir>0?gBasket.worstEntry-gridPts*point:gBasket.worstEntry+gridPts*point);
         distProx=(dir>0?px-trig:trig-px)/point;
        }
     }
   double stopMoney=BasketStopMoneyValue();
   if(stopMoney>0.0)
     {
      stopPct=gBasket.basketFloatingLoss/stopMoney*100.0;
      double mpp=MoneyPerPoint();
      if(mpp>0.0) espaco=(stopMoney-gBasket.basketFloatingLoss)/mpp;
     }

   string line=
     TimeToString(srv,TIME_DATE|TIME_MINUTES|TIME_SECONDS)+";"+
     TimeToString(srv-delta*60,TIME_DATE|TIME_MINUTES|TIME_SECONDS)+";"+
     TimeToString(TimeLocal(),TIME_DATE|TIME_MINUTES|TIME_SECONDS)+";"+
     TimeToString(gSnap.bar,TIME_DATE|TIME_MINUTES)+";"+
     CsvNum(gSnap.bid,_Digits)+";"+CsvNum(gSnap.ask,_Digits)+";"+
     CsvNum(gSnap.spreadPts,1)+";"+CsvNum(gSnap.spreadAtrPct,2)+";"+CsvNum(gSnap.atr,_Digits)+";"+
     CsvNum(gSnap.ema,_Digits)+";"+CsvNum(gSnap.close1,_Digits)+";"+CsvNum(gSnap.distEmaPts,0)+";"+
     gSnap.trendLabel+";"+(gSnap.trendBuy?"1":"0")+";"+(gSnap.trendSell?"1":"0")+";"+
     gSnap.liqBuyType+";"+CsvNum(gSnap.liqBuyScore,1)+";"+CsvNum(gSnap.liqBuyLevel,_Digits)+";"+
     gSnap.liqSellType+";"+CsvNum(gSnap.liqSellScore,1)+";"+CsvNum(gSnap.liqSellLevel,_Digits)+";"+
     CsvNum(gSnap.flowBuy,1)+";"+CsvNum(gSnap.flowSell,1)+";"+gSnap.flowSide+";"+CsvNum(gSnap.volRatio,2)+";"+
     CsvNum(gSnap.combBuy,1)+";"+CsvNum(gSnap.combSell,1)+";"+CsvNum(gSnap.combBest,1)+";"+
     CsvNum(InpMinCombinedScore,1)+";"+
     StateToString(gState)+";"+decisao+";"+motivo+";"+
     (gBasket.active?"1":"0")+";"+
     (gBasket.active?(gBasket.direction==POSITION_TYPE_BUY?"BUY":"SELL"):"")+";"+
     IntegerToString(gBasket.positions)+";"+CsvNum(gBasket.totalVolume,2)+";"+
     CsvNum(gBasket.averagePrice,_Digits)+";"+CsvNum(gBasket.worstEntry,_Digits)+";"+
     CsvNum(gLastKnownBasketTP,_Digits)+";"+CsvNum(gBasket.basketProfit,2)+";"+
     CsvNum(gBasket.maxAdverseExcursion,2)+";"+CsvNum(gBasket.maxFavorableExcursion,2)+";"+
     IntegerToString(gBasket.recoveryLevel)+";"+
     CsvNum(gridPts,0)+";"+CsvNum(distProx,0)+";"+CsvNum(espaco,0)+";"+CsvNum(stopPct,1)+";"+
     CsvNum(AccountInfoDouble(ACCOUNT_EQUITY),2)+";"+
     CsvNum(AccountInfoDouble(ACCOUNT_BALANCE),2)+";"+
     CsvNum(AccountInfoDouble(ACCOUNT_MARGIN_FREE),2)+";"+
     CsvNum(AccountInfoDouble(ACCOUNT_MARGIN_LEVEL),0)+";"+
     CsvNum(gDayNet,2)+";"+CsvNum(gDayGrossWin,2)+";"+CsvNum(gDayGrossLoss,2)+";"+
     IntegerToString(gDayWins)+";"+IntegerToString(gDayLosses)+";"+
     CsvNum(gWeekProfit,2)+";"+CsvNum(gMonthProfit,2)+";"+
     (news?"1":"0")+";"+nn+";"+(sessOk?"1":"0")+";"+IntegerToString(tClose)+";"+
     (gUserEntryPause?"1":"0")+";"+
     LUMPRO_EA_VERSION+";"+gCurrentConfigHash+";"+(gContract.active?gContract.configHash:"")+";"+(gContract.active?"FROZEN":"NONE")+";"+
     PersistenceStateText()+";"+(gContract.active?RecoveryThesisToString(gContract.thesisState):"N/A")+";"+RecoveryPermissionText()+";"+gLastPrimaryBlockReason+";"+
     CsvNum(gBasket.totalVolume,2)+";"+CsvNum(gProjectedExposure,2)+";"+CsvNum(AccountInfoDouble(ACCOUNT_MARGIN_LEVEL),1)+";"+CsvNum(gProjectedMarginLevel,1)+";"+
     CsvNum(gBasket.active?NetMoneyPnL():0.0,2)+";"+CsvNum(gPeakNetMoney,2)+";"+CsvNum(gMoneyFloor,2)+";"+CatastrophicStateText()+";"+
     CsvNum(gDayNet,2)+";"+CsvNum(gDailyEffectivePnL,2)+";"+NewsStateText()+";"+
     LUMPRO_ExternalNewsStateText(gExternalNews.state)+";"+IntegerToString(gExternalNews.severity)+";"+CsvNum(gExternalNews.confidence,4)+";"+
     LUMPRO_CsvEscape(gExternalNews.potentialDirection)+";"+IntegerToString((int)gExternalNews.marketConfirmation)+";"+IntegerToString((int)gExternalNews.strategyConfirmation)+";"+
     ((LUMPRO_ExternalNewsAllowsDirection(1,sessReason)||LUMPRO_ExternalNewsAllowsDirection(-1,sessReason))?"ALLOWED":"BLOCKED")+";"+
     (gBasket.active?(LUMPRO_ExternalNewsAllowsDirection(gBasket.direction==POSITION_TYPE_BUY?1:-1,sessReason)?"ALLOWED":"BLOCKED"):"N/A")+";"+
     (gTelemetryHealthy?"OK":"ERROR")+";"+gCurrentCsvPart;

   CsvWrite("bars",header,line);
  }

//+------------------------------------------------------------------+
//| events.csv - 1 linha por decisao, com o contexto do momento       |
//+------------------------------------------------------------------+
void CsvEventRow(string evento,string detalhe,double preco,double volume,string extra)
  {
   if(!InpEnableCsvTelemetry) return;
   string d=detalhe;
   if(extra!="") d+=(d!=""?" | ":"")+extra;
   if(preco!=0.0) d+=(d!=""?" | ":"")+"Price="+DoubleToString(preco,_Digits);
   if(volume!=0.0) d+=(d!=""?" | ":"")+"Volume="+DoubleToString(volume,4);
   // Eventos genéricos ficam no stream de gestão/diagnóstico; ações de ordem
   // possuem writer EXECUTION dedicado e não dependem deste registro.
   LUMPRO_WritePositionManagement("EVENT",evento,0,0.0,0.0,0,"OBSERVED",d);
  }

// Versao que devolve o resultado da escrita, usada no teste de arranque.
bool CsvEventRow2(string evento,string detalhe)
  {
   long antes=gCsvRows;
   CsvEventRow(evento,detalhe,0.0,0.0,"");
   return (gCsvRows>antes);
  }

//+------------------------------------------------------------------+
//| baskets.csv - 1 linha por cesto fechado                           |
//| Guarda o CONTEXTO DA ENTRADA junto do resultado: e' o arquivo     |
//| que permite responder "que tipo de setup vira perda grande".      |
//+------------------------------------------------------------------+
void CsvBasketRow(string reason,double realized,long durationSec,int prevPositions)
  {
   if(!InpEnableCsvTelemetry) return;
   LUMPRO_WriteBasketSummary(reason,realized,durationSec,prevPositions);
  }

//+------------------------------------------------------------------+
//| LUMERA PRO - JANELAS DE MERCADO EM GMT                                 |
//|                                                                   |
//| O horario do servidor nao serve de referencia: muda com o DST da  |
//| corretora. GMT e' fixo. O offset e' medido a cada chamada, entao  |
//| a virada de horario de verao nao quebra o filtro.                 |
//+------------------------------------------------------------------+
int ServerGmtOffsetMinutes()
  {
   datetime srv=TimeTradeServer();
   datetime gmt=TimeGMT();
   if(srv<=0 || gmt<=0) return 0;
   return (int)MathRound((double)((long)srv-(long)gmt)/60.0);
  }

bool IsMarketWindowAllowed(string &reason)
  {
   reason="";
   bool useFilter=(gContract.active?gContract.useMarketWindowFilter:InpUseMarketWindowFilter);
   string windows=(gContract.active?gContract.blackoutWindowsGMT:InpBlackoutWindowsGMT);
   if(!useFilter) return true;
   if(StringLen(windows)<=0) return true;

   datetime srv=TimeTradeServer();
   if(srv<=0) srv=TimeCurrent();
   if(srv<=0) return true;

   // minuto do dia em GMT
   int gmtMin=0;
     {
      MqlDateTime d;
      TimeToStruct(srv,d);
      gmtMin=d.hour*60+d.min-ServerGmtOffsetMinutes();
      gmtMin=((gmtMin%1440)+1440)%1440;
     }

   string parts[];
   int n=StringSplit(windows,',',parts);
   for(int i=0;i<n;i++)
     {
      string w=parts[i];
      StringTrimLeft(w); StringTrimRight(w);
      if(StringLen(w)<11) continue;               // "HH:MM-HH:MM"

      int a=(int)StringToInteger(StringSubstr(w,0,2))*60+(int)StringToInteger(StringSubstr(w,3,2));
      int b=(int)StringToInteger(StringSubstr(w,6,2))*60+(int)StringToInteger(StringSubstr(w,9,2));

      bool inside=(a<=b ? (gmtMin>=a && gmtMin<b)      // janela normal
                        : (gmtMin>=a || gmtMin<b));    // cruza a meia-noite
      if(inside)
        {
         reason="JANELA_GMT_"+StringSubstr(w,0,5)+"_"+StringSubstr(w,6,5);
         return false;
        }
     }
   return true;
  }

//+------------------------------------------------------------------+
//| LUMERA PRO - LIMPAR CACHE (botao do painel)                            |
//|                                                                   |
//| Zera tudo que o EA guarda para nao recalcular a cada tick:        |
//| calendario de noticias, resultado do dia, buffers de indicador,   |
//| estado do cesto e os objetos do painel. Nao mexe em posicao       |
//| aberta nem em trava de risco.                                     |
//+------------------------------------------------------------------+
void ClearCaches()
  {
   gLastNewsCheck=0; gCachedNewsBlocked=false;
   gCachedNewsName=""; gCachedNewsCurrency=""; gCachedNewsTime=0;

   gDayStatsRefresh=0;
   RefreshDayStats(true);

   RefreshIndicators();
   RefreshBasketState();

   gLastRecoveryBlockLogTime=0;
   gLastInconsistentLogTime=0;
   gLastTPFailLogTime=0;

   ObjectsDeleteAll(0,PFX);
   gPanelForceRedraw=true;

   LogEvent("CACHE_CLEARED",
            "Noticias=reset | ResultadoDia=recalculado | Indicadores=recarregados"
            " | Painel=redesenhado | Travas=intactas");
  }

//+------------------------------------------------------------------+
//| LUMERA PRO - EXPORTAR CSV                                              |
//|                                                                   |
//| Destino: <pasta de dados do terminal>\MQL5\Files\LUMPRO\         |
//| No MetaTrader: Arquivo > Abrir Pasta de Dados > MQL5 > Files >LUMPRO |
//| Exporta os DEALS reais do historico - nada reconstruido de        |
//| memoria, para o arquivo bater com o extrato da corretora.         |
//+------------------------------------------------------------------+
bool ExportDealsCsv(string &outPath,int &rows)
  {
   outPath=""; rows=0;

   int days=InpExportDays; if(days<1) days=1;
   datetime to=TimeCurrent();
   datetime from=DayStart(to)-(days-1)*86400;

   if(!HistorySelect(from,to))
     {
      LogEvent("CSV_EXPORT_FAILED","Motivo=HISTORY_SELECT_FALHOU | De="+
               TimeToString(from,TIME_DATE)+" Ate="+TimeToString(to,TIME_DATE));
      return false;
     }

   string d=TimeToString(to,TIME_DATE);
   StringReplace(d,".","-");
   string fld=CsvSanitize(InpCsvFolder); if(fld=="") fld="LUMERA_PRO";
   FolderCreate(fld);

   string base=StringFormat("%s\\LUMERA_PRO_DEALS_EXPORT_%s_%s_%I64u",
                            fld,d,CsvSanitize(_Symbol),InpMagicNumber);
   string fname="";
   for(int part=1;part<=999;part++)
     {
      string candidate=base+StringFormat("_PART%03d.csv",part);
      if(!FileIsExist(candidate)) { fname=candidate; break; }
     }
   if(fname=="")
     {
      LogEvent("CSV_EXPORT_FAILED","Motivo=NO_FREE_PART | ExistingFilesPreserved=true");
      return false;
     }

   ResetLastError();
   int h=FileOpen(fname,FILE_WRITE|FILE_CSV|FILE_ANSI,';');
   if(h==INVALID_HANDLE)
     {
      int err=GetLastError();
      LogEvent("CSV_EXPORT_FAILED",
               "Arquivo="+fname+
               " | Erro="+IntegerToString(err)+" ("+CsvErrText(err)+")"+
               " | Pasta="+TerminalInfoString(TERMINAL_DATA_PATH)+"\\MQL5\\Files");
      return false;
     }

   FileWrite(h,"SchemaVersion","ProductName","ProductVersion","BuildID","ReleaseState","RunID","ConfigHash","AccountHash",
               "data_hora_servidor","ticket","position_id","tipo","entrada",
               "volume","preco","comissao","swap","lucro","liquido","motivo","comentario");

   int total=HistoryDealsTotal();
   for(int i=0;i<total;i++)
     {
      ulong t=HistoryDealGetTicket(i);
      if(t==0) continue;
      if(HistoryDealGetString(t,DEAL_SYMBOL)!=_Symbol) continue;
      if((ulong)HistoryDealGetInteger(t,DEAL_MAGIC)!=InpMagicNumber) continue;

      ENUM_DEAL_TYPE dt=(ENUM_DEAL_TYPE)HistoryDealGetInteger(t,DEAL_TYPE);
      if(dt!=DEAL_TYPE_BUY && dt!=DEAL_TYPE_SELL) continue;

      double prof=HistoryDealGetDouble(t,DEAL_PROFIT);
      double swap=HistoryDealGetDouble(t,DEAL_SWAP);
      double comm=HistoryDealGetDouble(t,DEAL_COMMISSION);

      FileWrite(h,
         LUMPRO_SCHEMA_VERSION,LUMPRO_PRODUCT_NAME,LUMPRO_PRODUCT_VERSION,LUMPRO_BUILD_ID,LUMPRO_RELEASE_STATE,
         gRunID,gCurrentConfigHash,gAccountHash,
         TimeToString((datetime)HistoryDealGetInteger(t,DEAL_TIME),TIME_DATE|TIME_MINUTES|TIME_SECONDS),
         StringFormat("%I64u",t),
         StringFormat("%I64d",HistoryDealGetInteger(t,DEAL_POSITION_ID)),
         (dt==DEAL_TYPE_BUY?"BUY":"SELL"),
         EnumToString((ENUM_DEAL_ENTRY)HistoryDealGetInteger(t,DEAL_ENTRY)),
         DoubleToString(HistoryDealGetDouble(t,DEAL_VOLUME),2),
         DoubleToString(HistoryDealGetDouble(t,DEAL_PRICE),_Digits),
         DoubleToString(comm,2),
         DoubleToString(swap,2),
         DoubleToString(prof,2),
         DoubleToString(prof+swap+comm,2),
         EnumToString((ENUM_DEAL_REASON)HistoryDealGetInteger(t,DEAL_REASON)),
         HistoryDealGetString(t,DEAL_COMMENT));
      rows++;
     }

   FileFlush(h);
   FileClose(h);
   outPath=TerminalInfoString(TERMINAL_DATA_PATH)+"\\MQL5\\Files\\"+fname;
   LogEvent("CSV_EXPORTED","Linhas="+IntegerToString(rows)+" | Dias="+IntegerToString(days)+
            " | Arquivo="+outPath+" | AppendOnlyPart=true");
   return true;
  }

//+------------------------------------------------------------------+
//| LUMERA PRO - A PERNA NOVA CABE DENTRO DO STOP?                         |
//|                                                                   |
//| Achado nos logs de 27 e 28/08: as tres perdas do periodo tiveram  |
//| a MESMA assinatura - o EA abriu a ultima perna com 56%, 61% e 88% |
//| do stop ja consumido, e o cesto morreu 160s, 21s e 4s depois.     |
//| Em 28/08 03:23 o volume dobrou (0.31 -> 0.63) faltando $18 para   |
//| o stop de $150: essa perna nunca teve espaco para recuperar nada, |
//| so cortou pela metade a distancia que faltava para morrer.        |
//|                                                                   |
//| A conta: com o volume JA somado a perna nova, quantos pontos o    |
//| preco ainda pode andar contra antes do stop? Se for menos que um  |
//| grid, a perna nao consegue nem chegar ao proximo nivel - ela nao  |
//| e' recuperacao, e' aceleracao de perda.                           |
//+------------------------------------------------------------------+
bool HasStopRoomForNextLeg(double atr,double newVolume,double &pointsToStop,double &gridPoints)
  {
   pointsToStop=0.0; gridPoints=0.0;
   if(!gBasket.active || gBasketMixedDirection || newVolume<=0.0) return false;
   double point=SymbolInfoDouble(_Symbol,SYMBOL_POINT); double tickValue=SymbolInfoDouble(_Symbol,SYMBOL_TRADE_TICK_VALUE); double tickSize=SymbolInfoDouble(_Symbol,SYMBOL_TRADE_TICK_SIZE);
   if(point<=0.0 || tickValue<=0.0 || tickSize<=0.0) return false;
   gridPoints=GetRecoveryDistancePrice(atr)/point; if(gridPoints<=0.0) return false;
   double minGrids=CfgMinStopRoomGrids(); if(minGrids<=0.0) minGrids=1.0;
   ENUM_BASKET_STOP_MODE sm=CfgBasketStopMode();
   if(sm==BASKET_STOP_POINTS_FROM_WORST)
     {
      double stopPts=(gContract.active?gContract.basketStopConfiguredValue:InpBasketStopPoints); if(stopPts<=0.0 || gBasket.worstEntry<=0.0) return false;
      double bid=SymbolInfoDouble(_Symbol,SYMBOL_BID),ask=SymbolInfoDouble(_Symbol,SYMBOL_ASK); if(bid<=0.0 || ask<=0.0) return false;
      double stop=(gBasket.direction==POSITION_TYPE_BUY?gBasket.worstEntry-stopPts*point:gBasket.worstEntry+stopPts*point);
      pointsToStop=(gBasket.direction==POSITION_TYPE_BUY?(bid-stop)/point:(stop-ask)/point);
      return (pointsToStop>=gridPoints*minGrids);
     }
   double stopMoney=EffectiveBasketRiskBudgetMoney(); if(stopMoney<=0.0) return false;
   double room=stopMoney-gBasket.basketFloatingLoss; if(room<=0.0) return false;
   double volAfter=gBasket.totalVolume+newVolume; double mppAfter=volAfter*tickValue*point/tickSize; if(mppAfter<=0.0) return false;
   pointsToStop=room/mppAfter; return (pointsToStop>=gridPoints*minGrids);
  }



//+------------------------------------------------------------------+
//| LUMERA PRO - CONVERSAO DINHEIRO <-> PONTOS                             |
//|                                                                   |
//| Depende do volume ABERTO. 100 pontos com 0.01 lote nao e' o mesmo |
//| risco que 100 pontos com 0.31 lote - e o cesto passa por ambos.   |
//+------------------------------------------------------------------+
double MoneyPerPoint()
  {
   if(gBasket.totalVolume<=0.0) return 0.0;
   double tickValue=SymbolInfoDouble(_Symbol,SYMBOL_TRADE_TICK_VALUE);
   double tickSize =SymbolInfoDouble(_Symbol,SYMBOL_TRADE_TICK_SIZE);
   double point    =SymbolInfoDouble(_Symbol,SYMBOL_POINT);
   if(tickValue<=0.0 || tickSize<=0.0 || point<=0.0) return 0.0;
   return gBasket.totalVolume*tickValue*point/tickSize;
  }

double MoneyToPoints(double money)
  {
   if(money<=0.0) return 0.0;
   double mpp=MoneyPerPoint();
   if(mpp<=0.0) return 0.0;
   return money/mpp;
  }

bool CanOpenNewBasket(const SignalContext &sig,string &reason)
  {
   reason="";
   if(gPersistenceState==PERSIST_MISMATCH) { reason="BASKET_STATE_MISMATCH"; return false; }
   if(gExecutionPending) { reason="EXECUTION_POSTCONDITION_PENDING"; return false; }
   if(gBasket.active) { reason="BASKET_ALREADY_OPEN"; return false; }
   if(gDailyTargetLock) { reason="DAILY_TARGET_LOCK"; return false; }
   if(gDailyRiskLock) { reason="DAILY_RISK_LOCK"; return false; }
   if(gUserEntryPause) { reason="PAUSA_MANUAL"; return false; }
   string telemetryReason="";
   if(!LUMPRO_TelemetryTradeAllowed(telemetryReason)) { reason=telemetryReason; return false; }
   if(IsAwaitingOrderConfirmation(reason)) return false;
   if(!IsSessionWindowAllowed(reason)) return false;
   if(!IsMarketWindowAllowed(reason)) return false;
   if(IsEmergencyCooldownActive()) { reason="POST_EMERGENCY_COOLDOWN"; return false; }
   string nn="",nc=""; datetime nt=0; ENUM_NEWS_STATE ns=GetNewsState(nn,nc,nt); if(ns!=NEWS_CLEAR) { reason=(ns==NEWS_UNAVAILABLE?"NEWS_UNAVAILABLE":"NEWS_BLOCK"); LogEvent(ns==NEWS_UNAVAILABLE?"NEWS_UNAVAILABLE":"NEWS_BLOCK","Currency="+nc+" | Event="+nn+" | Time="+TimeToString(nt,TIME_DATE|TIME_MINUTES)); return false; }
   string extReason="";
   if(!LUMPRO_ExternalNewsAllowsDirection(sig.direction,extReason))
     {
      reason=extReason;
      LogEvent("EXTERNAL_NEWS_BLOCK","Direction="+(sig.direction>0?"BUY":"SELL")+" | State="+LUMPRO_ExternalNewsStateText(gExternalNews.state)+" | Reason="+extReason);
      return false;
     }
   double sp=0.0,spPct=0.0; if(!IsSpreadAllowed(sig.atr,sp,spPct)) { reason="SPREAD_BLOCK"; LogEvent("SPREAD_BLOCK","SpreadPoints="+DoubleToString(sp,1)+" | SpreadATRPercent="+DoubleToString(spPct,2)); return false; }
   if(gLastOrderFailureTime>0 && (TimeCurrent()-gLastOrderFailureTime)<InpOrderFailureCooldownSeconds) { reason="ORDER_FAILURE_COOLDOWN"; if(gLastOrderFailurePrimaryReason!="") gLastPrimaryBlockReason=gLastOrderFailurePrimaryReason; return false; }
   return true;
  }



//+------------------------------------------------------------------+
//| CanAttemptRecovery                                                |
//| CORRECAO A2: removidos os parametros buyFlow/sellFlow que eram    |
//| auto-atribuidos e nunca usados no modo GRID_IMMEDIATE.            |
//+------------------------------------------------------------------+
bool CanAttemptRecovery(int direction,double atr,string &reason)
  {
   reason="";
   if(!gBasket.active){reason="NO_BASKET";return false;}
   if(!gContract.active || gPersistenceState!=PERSIST_OK){reason="BASKET_STATE_MISMATCH";return false;}
   if(gBasketMixedDirection){reason="BASKET_INCONSISTENT_MIXED_DIRECTION";return false;}
   if(gExecutionPending || IsAwaitingOrderConfirmation(reason)){if(reason=="")reason="EXECUTION_POSTCONDITION_PENDING";return false;}
   if(gBasket.recoveryLevel>=CfgMaxRecoveryLevels()){reason="MAX_RECOVERY_LEVEL";return false;}
   if(gDailyRiskLock){reason="DAILY_RISK_LOCK";return false;}
   string telemetryReason="";
   if(!LUMPRO_TelemetryTradeAllowed(telemetryReason)){reason=telemetryReason;return false;}
   if(gContract.thesisState==RECOVERY_THESIS_INVALIDATED){reason="RECOVERY_BLOCKED_THESIS";return false;}
   if(gCatastrophicProtectionFailed && CfgCatastrophicRequired()){reason="CATASTROPHIC_PROTECTION_FAILED";return false;}
   // distancia apenas cria elegibilidade
   double dist=GetRecoveryDistancePrice(atr); if(dist<=0.0){reason="INVALID_RECOVERY_DISTANCE";return false;} double ask=SymbolInfoDouble(_Symbol,SYMBOL_ASK),bid=SymbolInfoDouble(_Symbol,SYMBOL_BID); if(ask<=0.0||bid<=0.0){reason="INVALID_PRICES";return false;}
   bool reached=(direction>0?ask<=gBasket.worstEntry-dist:bid>=gBasket.worstEntry+dist); if(!reached){reason="GRID_NOT_REACHED";return false;}
   // Safety gates: bloqueiam nova exposicao, nunca a gestao do basket.
   string sr=""; if(!IsSessionWindowAllowed(sr)){reason="RECOVERY_BLOCKED_SESSION_"+sr;return false;} if(!IsMarketWindowAllowed(sr)){reason="RECOVERY_BLOCKED_MARKET_WINDOW_"+sr;return false;}
   string nn="",nc=""; datetime nt=0; ENUM_NEWS_STATE ns=GetNewsState(nn,nc,nt); if(ns==NEWS_UNAVAILABLE){reason="RECOVERY_BLOCKED_NEWS_UNAVAILABLE";return false;} if(ns==NEWS_BLOCKED){reason="RECOVERY_BLOCKED_NEWS";return false;}
   string extReason="";
   if(!LUMPRO_ExternalNewsAllowsDirection(direction,extReason))
     {
      reason="RECOVERY_BLOCKED_"+extReason;
      return false;
     }
   double sp=0.0,spPct=0.0; if(!IsSpreadAllowed(atr,sp,spPct)){reason="RECOVERY_BLOCKED_SPREAD";return false;} if(IsRecoveryShockBlocked(atr,reason))return false;
   if(gLastOrderFailureTime>0 && TimeCurrent()-gLastOrderFailureTime<InpOrderFailureCooldownSeconds){reason="ORDER_FAILURE_COOLDOWN";if(gLastOrderFailurePrimaryReason!="")gLastPrimaryBlockReason=gLastOrderFailurePrimaryReason;return false;}
   double baseLot=(gBasket.lastExecutedLot>0.0?gBasket.lastExecutedLot:InpInitialLot),nextVol=NormalizeVolume(baseLot*CfgMultiplier()); double pl=0.0,pm=0.0,pml=0.0;
   if(!ProjectedRiskHardGate(direction,nextVol,(direction>0?ask:bid),atr,reason,pl,pm,pml))return false;
   return true;
  }





//+------------------------------------------------------------------+
//| Volume                                                            |
//| CORRECAO B2: trunca para baixo (nunca envia mais do que o         |
//| calculado) e deriva os digitos do step real do simbolo.           |
//+------------------------------------------------------------------+
double NormalizeVolume(double lot)
  {
   double minLot=SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_MIN);
   double maxLot=SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_MAX);
   double step  =SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_STEP);
   if(step<=0.0) step=(minLot>0.0 ? minLot : 0.01);

   // tolerancia de 1e-8 para nao perder um step por erro de ponto flutuante
   lot=MathFloor(lot/step+1e-8)*step;
   if(lot<minLot) lot=minLot;
   if(maxLot>0.0 && lot>maxLot) lot=maxLot;

   int digits=0;
   double s=step;
   while(digits<8 && MathAbs(s-MathRound(s))>1e-9) { s*=10.0; digits++; }
   return NormalizeDouble(lot,digits);
  }

double ProjectedWorstCaseVolume()
  {
   // Soma geometrica: L0 * (m^(n+1) - 1) / (m - 1), n = niveis de recovery.
   int n=InpMaxRecoveryLevels;
   if(InpMultiplier<=1.0) return InpInitialLot*(double)(n+1);
   return InpInitialLot*(MathPow(InpMultiplier,(double)(n+1))-1.0)/(InpMultiplier-1.0);
  }

ENUM_ORDER_TYPE_FILLING GetFillingMode()
  {
   long filling=SymbolInfoInteger(_Symbol,SYMBOL_FILLING_MODE);
   if((filling & SYMBOL_FILLING_FOK)==SYMBOL_FILLING_FOK) return ORDER_FILLING_FOK;
   if((filling & SYMBOL_FILLING_IOC)==SYMBOL_FILLING_IOC) return ORDER_FILLING_IOC;
   return ORDER_FILLING_RETURN;
  }

bool PreflightOrder(ENUM_ORDER_TYPE type,double volume,double price,string &reason,double &projectedMarginLevel)
  {
   reason=""; projectedMarginLevel=0.0;
   gLastOrderCheckBool=false;
   gLastOrderCheckRetcode=0;
   gLastOrderCheckComment="";
   if(!TerminalInfoInteger(TERMINAL_TRADE_ALLOWED)) { reason="TERMINAL_TRADE_DISABLED"; return false; }
   if(!MQLInfoInteger(MQL_TRADE_ALLOWED))           { reason="MQL_TRADE_DISABLED";      return false; }

   volume=NormalizeVolume(volume);
   double minLot=SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_MIN),maxLot=SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_MAX);
   if(volume<minLot || (maxLot>0.0 && volume>maxLot)) { reason="INVALID_VOLUME"; return false; }
   double capVol=(gBasket.active?CfgMaxBasketVolume():InpMaxBasketVolume);
   if(capVol>0.0 && gBasket.totalVolume+volume>capVol) { reason="MAX_BASKET_VOLUME"; return false; }

   double marginNew=0.0;
   if(!OrderCalcMargin(type,_Symbol,volume,price,marginNew)) { reason="ORDER_CALC_MARGIN_FAILED"; return false; }
   double equity=AccountInfoDouble(ACCOUNT_EQUITY),margin=AccountInfoDouble(ACCOUNT_MARGIN),projectedMargin=margin+marginNew;
   projectedMarginLevel=(projectedMargin>0.0 ? (equity/projectedMargin)*100.0 : DBL_MAX);
   if(CfgMinMarginLevelPct()>0.0 && projectedMarginLevel<CfgMinMarginLevelPct()) { reason="PROJECTED_MARGIN_LEVEL_LOW"; return false; }

   MqlTradeRequest req; MqlTradeCheckResult chk; ZeroMemory(req); ZeroMemory(chk);
   req.action=TRADE_ACTION_DEAL; req.magic=InpMagicNumber; req.symbol=_Symbol; req.volume=volume; req.type=type;
   req.price=price; req.deviation=(gContract.active?gContract.deviationPoints:InpDeviationPoints);
   req.type_filling=(gContract.active?gContract.fillingMode:gFillingMode);             // CORRECAO B1
   req.type_time=ORDER_TIME_GTC;
   ResetLastError();
   bool orderCheckLocal=OrderCheck(req,chk);
   gLastOrderCheckBool=orderCheckLocal;
   gLastOrderCheckRetcode=chk.retcode;
   gLastOrderCheckComment=chk.comment;
   if(!orderCheckLocal)
     {
      reason="ORDERCHECK_CALL_FAILED_"+IntegerToString(GetLastError());
      gLastOrderCheckComment=reason;
      return false;
     }

   // Em MqlTradeCheckResult, retcode 0 com comment "Done" representa preflight valido.
   if(chk.retcode!=0 &&
      chk.retcode!=TRADE_RETCODE_DONE &&
      chk.retcode!=TRADE_RETCODE_DONE_PARTIAL &&
      chk.retcode!=TRADE_RETCODE_PLACED)
     {
      reason="ORDERCHECK_REJECT_"+IntegerToString((int)chk.retcode)+"_"+chk.comment;
      return false;
     }

   if(InpVerboseLogs)
      LogEvent("ORDER_PREFLIGHT_OK",
               "CheckRetcode="+IntegerToString((int)chk.retcode)+
               " | CheckComment="+chk.comment+
               " | Volume="+DoubleToString(volume,2)+
               " | ProjectedMarginLevel="+DoubleToString(projectedMarginLevel,2));
   return true;
  }

bool TradeRetcodeSuccess(uint retcode)
  { return (retcode==TRADE_RETCODE_DONE || retcode==TRADE_RETCODE_DONE_PARTIAL || retcode==TRADE_RETCODE_PLACED); }

bool SendInitialOrder(const SignalContext &sig)
  {
   double volume=NormalizeVolume(InpInitialLot);
   double ask=SymbolInfoDouble(_Symbol,SYMBOL_ASK),bid=SymbolInfoDouble(_Symbol,SYMBOL_BID),point=SymbolInfoDouble(_Symbol,SYMBOL_POINT);
   if(point<=0.0 || ask<=0.0 || bid<=0.0) return false;

   gCurrentIntentID=LUMPRO_NewId("INT",gIntentCounter);
   string requestId="REQ_"+gCurrentIntentID;
   ENUM_ORDER_TYPE type=(sig.direction>0?ORDER_TYPE_BUY:ORDER_TYPE_SELL);
   double price=(sig.direction>0?ask:bid),tp=0.0,sl=0.0;

   if(InpInitialTPPoints>0)
      tp=NormalizeDouble(price+(sig.direction>0?1.0:-1.0)*CfgInitialTPPoints()*point,_Digits);

   if(tp>0.0 && !AdjustProtectionPrices(sig.direction,sl,tp))
     {
      LogEvent("INITIAL_ORDER_FAILED","IntentID="+gCurrentIntentID+" | Reason=INVALID_TP_VS_STOPS_LEVEL");
      LUMPRO_WriteExecution(requestId,gCurrentIntentID,"INITIAL_ENTRY",volume,price,sl,tp,
                            false,0,"NOT_RUN",false,0,"INVALID_TP",
                            0.0,0.0,0,0,0.0,0.0,"PRECHECK_REJECTED");
      return false;
     }

   string reason=""; double pml=0.0;
   if(!PreflightOrder(type,volume,price,reason,pml))
     {
      gLastOrderFailureTime=TimeCurrent();
      gLastOrderFailurePrimaryReason=reason;
      gLastPrimaryBlockReason=reason;
      LogEvent("INITIAL_ORDER_FAILED","IntentID="+gCurrentIntentID+" | Reason="+reason+" | Volume="+DoubleToString(volume,2)+" | ProjectedMarginLevel="+DoubleToString(pml,2));
      LUMPRO_WriteExecution(requestId,gCurrentIntentID,"INITIAL_ENTRY",volume,price,sl,tp,
                            gLastOrderCheckBool,gLastOrderCheckRetcode,gLastOrderCheckComment,
                            false,0,reason,0.0,0.0,0,0,0.0,0.0,"PREFLIGHT_REJECTED");
      return false;
     }

   int before=gBasket.positions;
   bool sent=false;
   ResetLastError();
   if(sig.direction>0)
      sent=trade.Buy(volume,_Symbol,ask,0.0,tp,"LUMERA PRO Initial Buy");
   else
      sent=trade.Sell(volume,_Symbol,bid,0.0,tp,"LUMERA PRO Initial Sell");

   uint rc=trade.ResultRetcode();
   ulong deal=trade.ResultDeal();
   double execPrice=trade.ResultPrice();
   double slippagePts=(point>0.0 && execPrice>0.0 ? MathAbs(execPrice-price)/point : 0.0);
   double tickValue=SymbolInfoDouble(_Symbol,SYMBOL_TRADE_TICK_VALUE);
   double tickSize=SymbolInfoDouble(_Symbol,SYMBOL_TRADE_TICK_SIZE);
   double slippageMoney=(tickValue>0.0 && tickSize>0.0 && execPrice>0.0 ?
                         MathAbs(execPrice-price)/tickSize*tickValue*volume : 0.0);

   LogEvent("INITIAL_ORDER_REQUEST",
            "RequestID="+requestId+
            " | IntentID="+gCurrentIntentID+
            " | Direction="+(sig.direction>0?"BUY":"SELL")+
            " | Volume="+DoubleToString(volume,2)+
            " | RequestedPrice="+DoubleToString(price,_Digits)+
            " | Retcode="+IntegerToString((int)rc)+
            " | Deal="+StringFormat("%I64u",deal));

   if(!sent || !TradeRetcodeSuccess(rc))
     {
      gLastOrderFailureTime=TimeCurrent();
      gLastOrderFailurePrimaryReason="TRADE_RETCODE_"+IntegerToString((int)rc);
      gLastPrimaryBlockReason=gLastOrderFailurePrimaryReason;
      LogEvent("INITIAL_ORDER_FAILED","IntentID="+gCurrentIntentID+" | Retcode="+IntegerToString((int)rc)+" | Comment="+trade.ResultRetcodeDescription());
      LUMPRO_WriteExecution(requestId,gCurrentIntentID,"INITIAL_ENTRY",volume,price,sl,tp,
                            gLastOrderCheckBool,gLastOrderCheckRetcode,gLastOrderCheckComment,
                            sent,rc,trade.ResultRetcodeDescription(),execPrice,0.0,deal,0,
                            slippagePts,slippageMoney,"SERVER_REJECTED");
      return false;
     }

   LUMPRO_WriteExecution(requestId,gCurrentIntentID,"INITIAL_ENTRY",volume,price,sl,tp,
                         gLastOrderCheckBool,gLastOrderCheckRetcode,gLastOrderCheckComment,
                         sent,rc,trade.ResultRetcodeDescription(),execPrice,0.0,deal,0,
                         slippagePts,slippageMoney,"SERVER_ACCEPTED_POSTCONDITION_PENDING");

   gRecoveryArmed=false;
   gExitReasonHint="";
   gLastKnownBasketTP=tp;
   gLastSignal=sig;
   gPendingIntentID=gCurrentIntentID;
   gPendingRequestID=requestId;
   gPendingRequestedPrice=price;
   gPendingRequestedSL=sl;
   gPendingRequestedTP=tp;
   gPendingTradeRetcode=rc;
   gPendingOrderCheckBool=gLastOrderCheckBool;
   gPendingOrderCheckRetcode=gLastOrderCheckRetcode;
   gPendingOrderCheckComment=gLastOrderCheckComment;
   MarkExecutionPending(true,sig.direction,before,volume,deal,sig);
   ResolvePendingExecution();

   CsvEventRow("INITIAL_ORDER_SENT",(sig.direction>0?"BUY":"SELL"),trade.ResultPrice(),volume,
               "intent="+gCurrentIntentID+
               " tp="+CsvNum(tp,_Digits)+
               " score="+CsvNum(sig.combinedScore,1)+
               " liq="+sig.liquidityType+
               " postcondition="+(gExecutionPending?"PENDING":"CONFIRMED"));
   return !gExecutionPending && gContract.active && gPersistenceState==PERSIST_OK;
  }


bool SendRecoveryOrder(int direction,double atr)
  {
   if(!gBasket.active || !gContract.active || gBasket.recoveryLevel>=CfgMaxRecoveryLevels())
      return false;

   double baseLot=(gBasket.lastExecutedLot>0.0?gBasket.lastExecutedLot:InpInitialLot);
   double volume=NormalizeVolume(baseLot*CfgMultiplier());
   double ask=SymbolInfoDouble(_Symbol,SYMBOL_ASK),bid=SymbolInfoDouble(_Symbol,SYMBOL_BID);
   double point=SymbolInfoDouble(_Symbol,SYMBOL_POINT);
   if(ask<=0.0 || bid<=0.0 || point<=0.0) return false;

   gCurrentIntentID=LUMPRO_NewId("INT",gIntentCounter);
   string requestId="REQ_"+gCurrentIntentID;
   ENUM_ORDER_TYPE type=(direction>0?ORDER_TYPE_BUY:ORDER_TYPE_SELL);
   double price=(direction>0?ask:bid);
   int before=gBasket.positions;

   string reason="";
   double projectedLoss=0.0,projectedMargin=0.0,pml=0.0;
   if(!ProjectedRiskHardGate(direction,volume,price,atr,reason,projectedLoss,projectedMargin,pml))
     {
      gLastPrimaryBlockReason=reason;
      gRecoveryArmed=false;
      LUMPRO_WriteRecoveryDecision("BLOCKED_PREFLIGHT",reason,"",gBasket.recoveryLevel+1,volume,GetRecoveryDistancePrice(atr));
      LUMPRO_WriteExecution(requestId,gCurrentIntentID,"RECOVERY",volume,price,0.0,0.0,
                            false,0,"NOT_RUN",false,0,reason,
                            0.0,0.0,0,0,0.0,0.0,"RISK_PREFLIGHT_REJECTED");
      LogEvent("RECOVERY_BLOCKED","DecisionID="+gRecoveryDecisionID+" | IntentID="+gCurrentIntentID+" | Reason="+reason+" | Volume="+DoubleToString(volume,2)+" | ProjectedExposure="+DoubleToString(gBasket.totalVolume+volume,2)+" | ProjectedMarginLevel="+DoubleToString(pml,2));
      return false;
     }

   if(!PreflightOrder(type,volume,price,reason,pml))
     {
      gLastOrderFailureTime=TimeCurrent();
      gLastOrderFailurePrimaryReason=reason;
      gRecoveryArmed=false;
      gLastPrimaryBlockReason=reason;
      LUMPRO_WriteRecoveryDecision("BLOCKED_ORDERCHECK",reason,"",gBasket.recoveryLevel+1,volume,GetRecoveryDistancePrice(atr));
      LUMPRO_WriteExecution(requestId,gCurrentIntentID,"RECOVERY",volume,price,0.0,0.0,
                            gLastOrderCheckBool,gLastOrderCheckRetcode,gLastOrderCheckComment,
                            false,0,reason,0.0,0.0,0,0,0.0,0.0,"PREFLIGHT_REJECTED");
      LogEvent(StringFind(reason,"MARGIN")>=0?"RECOVERY_BLOCKED_MARGIN":"RECOVERY_ORDER_FAILED",
               "DecisionID="+gRecoveryDecisionID+" | IntentID="+gCurrentIntentID+" | Reason="+reason+" | Volume="+DoubleToString(volume,2)+" | ProjectedMarginLevel="+DoubleToString(pml,2));
      return false;
     }

   LUMPRO_WriteRecoveryDecision("PREFLIGHT_PASS","", "",gBasket.recoveryLevel+1,volume,GetRecoveryDistancePrice(atr));
   LogEvent("RECOVERY_PREFLIGHT_PASS",
            "DecisionID="+gRecoveryDecisionID+
            " | IntentID="+gCurrentIntentID+
            " | Level="+IntegerToString(gBasket.recoveryLevel+1)+
            " | Volume="+DoubleToString(volume,2)+
            " | ProjectedExposure="+DoubleToString(gBasket.totalVolume+volume,2)+
            " | ProjectedLoss="+DoubleToString(projectedLoss,2)+
            " | ProjectedMargin="+DoubleToString(projectedMargin,2)+
            " | ProjectedMarginLevel="+DoubleToString(pml,2));

   bool sent=false;
   ResetLastError();
   if(direction>0)
      sent=trade.Buy(volume,_Symbol,ask,0.0,0.0,"LUMERA PRO Recovery Buy");
   else
      sent=trade.Sell(volume,_Symbol,bid,0.0,0.0,"LUMERA PRO Recovery Sell");

   uint rc=trade.ResultRetcode();
   ulong deal=trade.ResultDeal();
   double execPrice=trade.ResultPrice();
   double slippagePts=(execPrice>0.0 ? MathAbs(execPrice-price)/point : 0.0);
   double tickValue=SymbolInfoDouble(_Symbol,SYMBOL_TRADE_TICK_VALUE);
   double tickSize=SymbolInfoDouble(_Symbol,SYMBOL_TRADE_TICK_SIZE);
   double slippageMoney=(tickValue>0.0 && tickSize>0.0 && execPrice>0.0 ?
                         MathAbs(execPrice-price)/tickSize*tickValue*volume : 0.0);

   LogEvent("RECOVERY_ORDER_REQUEST",
            "DecisionID="+gRecoveryDecisionID+
            " | RequestID="+requestId+
            " | IntentID="+gCurrentIntentID+
            " | Level="+IntegerToString(gBasket.recoveryLevel+1)+
            " | RequestedPrice="+DoubleToString(price,_Digits)+
            " | Volume="+DoubleToString(volume,2)+
            " | Retcode="+IntegerToString((int)rc)+
            " | Deal="+StringFormat("%I64u",deal));

   if(!sent || !TradeRetcodeSuccess(rc))
     {
      gLastOrderFailureTime=TimeCurrent();
      gLastOrderFailurePrimaryReason="TRADE_RETCODE_"+IntegerToString((int)rc);
      gLastPrimaryBlockReason=gLastOrderFailurePrimaryReason;
      gRecoveryArmed=false;
      LUMPRO_WriteExecution(requestId,gCurrentIntentID,"RECOVERY",volume,price,0.0,0.0,
                            gLastOrderCheckBool,gLastOrderCheckRetcode,gLastOrderCheckComment,
                            sent,rc,trade.ResultRetcodeDescription(),execPrice,0.0,deal,0,
                            slippagePts,slippageMoney,"SERVER_REJECTED");
      LUMPRO_WriteRecoveryDecision("SERVER_REJECTED",gLastOrderFailurePrimaryReason,"",gBasket.recoveryLevel+1,volume,GetRecoveryDistancePrice(atr));
      LogEvent("RECOVERY_ORDER_FAILED","DecisionID="+gRecoveryDecisionID+" | IntentID="+gCurrentIntentID+" | Retcode="+IntegerToString((int)rc)+" | Comment="+trade.ResultRetcodeDescription()+" | Volume="+DoubleToString(volume,2));
      return false;
     }

   LUMPRO_WriteExecution(requestId,gCurrentIntentID,"RECOVERY",volume,price,0.0,0.0,
                         gLastOrderCheckBool,gLastOrderCheckRetcode,gLastOrderCheckComment,
                         sent,rc,trade.ResultRetcodeDescription(),execPrice,0.0,deal,0,
                         slippagePts,slippageMoney,"SERVER_ACCEPTED_POSTCONDITION_PENDING");

   LogEvent("RECOVERY_ORDER_SENT",
            "DecisionID="+gRecoveryDecisionID+
            " | IntentID="+gCurrentIntentID+
            " | Level="+IntegerToString(gBasket.recoveryLevel+1)+
            " | Volume="+DoubleToString(volume,2)+
            " | RequestedPrice="+DoubleToString(price,_Digits)+
            " | Retcode="+IntegerToString((int)rc)+
            " | Deal="+StringFormat("%I64u",deal));

   SignalContext dummy;
   ResetSignal(dummy);
   gPendingIntentID=gCurrentIntentID;
   gPendingRequestID=requestId;
   gPendingRequestedPrice=price;
   gPendingRequestedSL=0.0;
   gPendingRequestedTP=0.0;
   gPendingTradeRetcode=rc;
   gPendingOrderCheckBool=gLastOrderCheckBool;
   gPendingOrderCheckRetcode=gLastOrderCheckRetcode;
   gPendingOrderCheckComment=gLastOrderCheckComment;
   MarkExecutionPending(false,direction,before,volume,deal,dummy);
   gRecoveryArmed=false;
   gRecoveryArmedTime=0;
   gRecoveryArmedPrice=0.0;
   ResolvePendingExecution();

   if(!gExecutionPending && gPersistenceState==PERSIST_OK)
     {
      RefreshBasketState();
      gSingleDynamicTrailActive=false;
      gBasketDynamicTrailActive=false;
      gContract.singleTrailActive=false;
      gContract.basketTrailActive=false;
      gMoneyTrailActive=false;
      gPeakNetMoney=0.0;
      gMoneyFloor=0.0;
      gLastCommittedMoneyPeak=0.0;
      gContract.moneyTrailActive=false;
      gContract.peakNetMoney=0.0;
      gContract.moneyFloor=0.0;
      gContract.lastCommittedMoneyPeak=0.0;
      UpdateStaticBasketTP();
      PersistBasketState("POST_RECOVERY_TP");
     }

   CsvEventRow("RECOVERY_ORDER_SENT",(direction>0?"BUY":"SELL"),trade.ResultPrice(),volume,
               "decision="+gRecoveryDecisionID+
               " intent="+gCurrentIntentID+
               " nivel_intent="+IntegerToString(gBasket.recoveryLevel+1)+
               " base="+CsvNum(baseLot,2)+
               " postcondition="+(gExecutionPending?"PENDING":"CONFIRMED"));
   return !gExecutionPending && gPersistenceState==PERSIST_OK;
  }


//+------------------------------------------------------------------+
//| LUMERA PRO - DISTANCIA DO GRID, COM PISO E TETO                        |
//|                                                                   |
//| Motivo da mudanca (logs 27-28/08): com grid fixo de 200 pontos e  |
//| ATR M1 de ~175, cada 1,15 vela dispara um nivel. Um movimento de  |
//| US$ 8-10 numa direcao so - que o ouro faz varias vezes ao dia -   |
//| percorria 5-6 niveis e levava a perda de -3 para -141.            |
//|                                                                   |
//| Refazendo os 85 cestos reais do periodo com o deslocamento de     |
//| preco que de fato ocorreu:                                        |
//|   grid 200 -> MAE medio 11.66 | pior 159.14 | 1 estouro de stop   |
//|   grid 400 -> MAE medio  4.19 | pior  35.02 | 0 estouros          |
//| O cesto que perdeu -155.36 teria parado em 3 pernas e MAE 35.     |
//+------------------------------------------------------------------+
double GetRecoveryDistancePrice(double atr)
  {
   double point=SymbolInfoDouble(_Symbol,SYMBOL_POINT); if(point<=0.0) return 0.0;
   double pts=0.0;
   if(CfgGridMode()==RECOVERY_GRID_ATR)
     { if(atr<=0.0) return 0.0; pts=(atr/point)*CfgGridATRMultiplier(); }
   else pts=(double)CfgGridDistancePoints();
   if(CfgGridMinPoints()>0 && pts<CfgGridMinPoints()) pts=CfgGridMinPoints();
   if(CfgGridMaxPoints()>0 && pts>CfgGridMaxPoints()) pts=CfgGridMaxPoints();
   return pts*point;
  }



void ArmRecoveryIfDistanceReached(double atr)
  {
   if(!gBasket.active || gBasketMixedDirection || gPersistenceState!=PERSIST_OK || !gContract.active)return;
   if(gBasket.recoveryLevel>=CfgMaxRecoveryLevels())return;
   int direction=(gBasket.direction==POSITION_TYPE_BUY?1:-1); double dist=GetRecoveryDistancePrice(atr),ask=SymbolInfoDouble(_Symbol,SYMBOL_ASK),bid=SymbolInfoDouble(_Symbol,SYMBOL_BID); if(dist<=0.0||ask<=0.0||bid<=0.0)return;
   bool reached=(direction>0?ask<=gBasket.worstEntry-dist:bid>=gBasket.worstEntry+dist); if(!reached)return;
   if(!gRecoveryArmed)
     {
      gRecoveryArmed=true;
      gRecoveryArmedTime=TimeCurrent();
      gRecoveryArmedPrice=(direction>0?ask:bid);
      gRecoveryDecisionID=LUMPRO_NewId("DEC",gDecisionCounter);
      gCurrentDecisionID=gRecoveryDecisionID;
      LUMPRO_WriteRecoveryDecision("RECOVERY_ELIGIBLE","", "",gBasket.recoveryLevel+1,0.0,dist);
      LogEvent("RECOVERY_ELIGIBLE","DecisionID="+gRecoveryDecisionID+" | Mode=GRID_ELIGIBLE_WITH_THESIS_GUARD | NextLevel="+IntegerToString(gBasket.recoveryLevel+1)+" | TriggerPrice="+DoubleToString(gRecoveryArmedPrice,_Digits)+" | Thesis="+RecoveryThesisToString(gContract.thesisState));
     }

   gCurrentDecisionID=gRecoveryDecisionID;
   string reason="";
   if(!CanAttemptRecovery(direction,atr,reason))
     {
      if(reason!="GRID_NOT_REACHED" && (gLastRecoveryBlockLogTime==0 || TimeCurrent()-gLastRecoveryBlockLogTime>=10))
        {
         gLastRecoveryBlockLogTime=TimeCurrent();
         string primary=(reason=="ORDER_FAILURE_COOLDOWN" && gLastOrderFailurePrimaryReason!=""?gLastOrderFailurePrimaryReason:reason);
         string secondary=(reason=="ORDER_FAILURE_COOLDOWN"?"ORDER_FAILURE_COOLDOWN":"");
         static string countedDecision="";
         static bool countedNews=false,countedThesis=false,countedRisk=false;
         if(countedDecision!=gRecoveryDecisionID)
           { countedDecision=gRecoveryDecisionID; countedNews=false; countedThesis=false; countedRisk=false; }
         string pu=primary; StringToUpper(pu);
         if(StringFind(pu,"NEWS")>=0)
           { if(!countedNews) { gBasketNewsBlocks++; countedNews=true; } }
         else if(StringFind(pu,"THESIS")>=0)
           { if(!countedThesis) { gBasketThesisBlocks++; countedThesis=true; } }
         else
           { if(!countedRisk) { gBasketRiskBlocks++; countedRisk=true; } }
         gLastPrimaryBlockReason=primary;
         LUMPRO_WriteRecoveryDecision("BLOCKED",primary,secondary,gBasket.recoveryLevel+1,0.0,dist);
         LogEvent("RECOVERY_BLOCKED","DecisionID="+gRecoveryDecisionID+" | PrimaryReason="+primary+(secondary!=""?" | SecondaryReason="+secondary:"")+" | Thesis="+RecoveryThesisToString(gContract.thesisState)+" | NextLevel="+IntegerToString(gBasket.recoveryLevel+1));
        }
      return;
     }

   LUMPRO_WriteRecoveryDecision("APPROVED_FOR_PREFLIGHT","", "",gBasket.recoveryLevel+1,0.0,dist);
   SendRecoveryOrder(direction,atr);
  }





//+------------------------------------------------------------------+
//| Gestao por tick                                                   |
//+------------------------------------------------------------------+
void ManageOpenBasketTick()
  {
   if(!gBasket.active) return;
   ResolvePendingExecution();
   RefreshBasketState(); if(!gBasket.active) return;
   // Estado inconsistente bloqueia qualquer acao destrutiva automatica ate reconciliacao.
   // Mantemos apenas protecao broker-side quando a direcao permanece inequivoca.
   if(gBasketMixedDirection || gPersistenceState==PERSIST_MISMATCH)
     { if(CfgCatastrophicRequired() && !gBasketMixedDirection) ApplyCatastrophicBrokerProtection("DEFENSIVE_ONLY"); return; }
   EmergencyRiskCheck(); RefreshBasketState(); if(!gBasket.active) return;
   bool forceClose=(gContract.active?gContract.forceCloseBeforeSessionEnd:InpForceCloseBeforeSessionEnd); int forceMin=(gContract.active?gContract.forceCloseMinutesBefore:InpForceCloseMinutesBefore);
   if(forceClose && forceMin>0)
     { bool inSess=false; int fOpen=0,tClose=0; if(GetSessionBounds(inSess,fOpen,tClose) && inSess && tClose<=forceMin) { LogEvent("BASKET_SESSION_CLOSE","Reason=SESSION_END_IN_"+IntegerToString(tClose)+"MIN | Positions="+IntegerToString(gBasket.positions)+" | Volume="+DoubleToString(gBasket.totalVolume,2)+" | Floating="+DoubleToString(gBasket.basketProfit,2)); CloseAllBasketPositions("SESSION_END_PROTECTION"); RefreshBasketState(); if(!gBasket.active) return; } }
   double atr=(ArraySize(gATR)>1?gATR[1]:0.0); if(atr>0.0) ArmRecoveryIfDistanceReached(atr);
   RefreshBasketState(); if(!gBasket.active) return; UpdateBasketTP(); if(gBasket.positions==1) DoSinglePositionTrailing(); else DoBasketPositionTrailing();
   if(gContract.active) PersistBasketState("TICK_STATE");
  }



//+------------------------------------------------------------------+
//| Protecoes de preco                                                |
//| CORRECAO B5: agora invalida precos impossiveis em vez de devolver |
//| true cegamente (evitava loop de "invalid stops").                 |
//+------------------------------------------------------------------+
bool AdjustProtectionPrices(int direction,double &sl,double &tp)
  {
   double point=SymbolInfoDouble(_Symbol,SYMBOL_POINT);
   double bid=SymbolInfoDouble(_Symbol,SYMBOL_BID);
   double ask=SymbolInfoDouble(_Symbol,SYMBOL_ASK);
   if(point<=0.0 || bid<=0.0 || ask<=0.0) return false;

   long stopsLevel =(long)SymbolInfoInteger(_Symbol,SYMBOL_TRADE_STOPS_LEVEL);
   long freezeLevel=(long)SymbolInfoInteger(_Symbol,SYMBOL_TRADE_FREEZE_LEVEL);
   long guardPoints=(long)MathMax((double)stopsLevel,(double)freezeLevel)+2;
   double guard=guardPoints*point;

   if(direction>0)
     {
      if(sl>0.0)
        {
         double maxSL=bid-guard;
         if(sl>maxSL) sl=maxSL;
         if(sl<=0.0) return false;
        }
      if(tp>0.0)
        {
         double minTP=ask+guard;
         if(tp<minTP) tp=minTP;
        }
     }
   else
     {
      if(sl>0.0)
        {
         double minSL=ask+guard;
         if(sl<minSL) sl=minSL;
        }
      if(tp>0.0)
        {
         double maxTP=bid-guard;
         if(tp>maxTP) tp=maxTP;
         if(tp<=0.0) return false;
        }
     }

   if(sl>0.0) sl=NormalizeDouble(sl,_Digits);
   if(tp>0.0) tp=NormalizeDouble(tp,_Digits);
   return true;
  }

//+------------------------------------------------------------------+
//| LUMERA PRO (D1) - trava de lucro minimo apos o trailing ativar.        |
//+------------------------------------------------------------------+
double ApplyMinLock(int direction,double desiredSL,double reference,double point,int lockPoints)
  {
   if(lockPoints<=0 || reference<=0.0 || point<=0.0) return desiredSL;
   double lock=(direction>0
                ? reference+lockPoints*point
                : reference-lockPoints*point);
   return (direction>0 ? MathMax(desiredSL,lock) : MathMin(desiredSL,lock));
  }

//+------------------------------------------------------------------+
//| CORRECAO B4 - modificacao com log de falha (antes: silenciosa)    |
//+------------------------------------------------------------------+
bool SafePositionModify(ulong ticket,double sl,double tp,string scope)
  {
   gCurrentIntentID=LUMPRO_NewId("INT",gIntentCounter);
   string requestId=LUMPRO_NewId("REQ",gIntentCounter);
   LogEvent("POSITION_MODIFY_REQUEST","Scope="+scope+" | Ticket="+StringFormat("%I64u",ticket)+" | SL="+DoubleToString(sl,_Digits)+" | TP="+DoubleToString(tp,_Digits));
   LUMPRO_WritePositionManagement("MODIFY_REQUEST",scope,ticket,sl,tp,0,"REQUESTED","");

   ResetLastError();
   bool local=trade.PositionModify(ticket,sl,tp);
   uint rc=trade.ResultRetcode();

   if(!local || !TradeRetcodeSuccess(rc))
     {
      string detail="Comment="+trade.ResultRetcodeDescription()+" | LastError="+IntegerToString(GetLastError());
      LUMPRO_WritePositionManagement("MODIFY_RESULT",scope,ticket,sl,tp,rc,"FAILED",detail);
      LUMPRO_WriteExecution(requestId,gCurrentIntentID,"POSITION_MODIFY",0.0,0.0,sl,tp,false,0,"",local,rc,trade.ResultRetcodeDescription(),0.0,0.0,trade.ResultDeal(),0,0.0,0.0,"FAILED");
      if(rc!=10036 && (gLastTPFailLogTime==0 || TimeCurrent()-gLastTPFailLogTime>=10))
        {
         gLastTPFailLogTime=TimeCurrent();
         LogEvent("POSITION_MODIFY_FAILED","Scope="+scope+" | Ticket="+StringFormat("%I64u",ticket)+" | Retcode="+IntegerToString((int)rc)+" | Comment="+trade.ResultRetcodeDescription()+" | LastError="+IntegerToString(GetLastError()));
        }
      return false;
     }

   if(!PositionSelectByTicket(ticket))
     {
      LUMPRO_WritePositionManagement("MODIFY_POSTCONDITION",scope,ticket,sl,tp,rc,"FAILED","POSITION_NOT_RESELECTED");
      LUMPRO_WriteExecution(requestId,gCurrentIntentID,"POSITION_MODIFY",0.0,0.0,sl,tp,false,0,"",local,rc,trade.ResultRetcodeDescription(),0.0,0.0,trade.ResultDeal(),0,0.0,0.0,"POSTCONDITION_FAILED");
      LogEvent("POSITION_MODIFY_POSTCONDITION_FAILED","Scope="+scope+" | Ticket="+StringFormat("%I64u",ticket)+" | Reason=POSITION_NOT_RESELECTED");
      return false;
     }

   double actualSL=PositionGetDouble(POSITION_SL),actualTP=PositionGetDouble(POSITION_TP);
   double point=SymbolInfoDouble(_Symbol,SYMBOL_POINT); if(point<=0.0) point=0.00000001;
   bool slOk=(sl<=0.0?actualSL<=point*0.5:MathAbs(actualSL-sl)<=point*1.5);
   bool tpOk=(tp<=0.0?actualTP<=point*0.5:MathAbs(actualTP-tp)<=point*1.5);

   if(!slOk || !tpOk)
     {
      string detail="RequestedSL="+DoubleToString(sl,_Digits)+" | ActualSL="+DoubleToString(actualSL,_Digits)+
                    " | RequestedTP="+DoubleToString(tp,_Digits)+" | ActualTP="+DoubleToString(actualTP,_Digits);
      LUMPRO_WritePositionManagement("MODIFY_POSTCONDITION",scope,ticket,sl,tp,rc,"FAILED",detail);
      LUMPRO_WriteExecution(requestId,gCurrentIntentID,"POSITION_MODIFY",0.0,0.0,sl,tp,false,0,"",local,rc,trade.ResultRetcodeDescription(),0.0,0.0,trade.ResultDeal(),(long)PositionGetInteger(POSITION_IDENTIFIER),0.0,0.0,"POSTCONDITION_FAILED");
      LogEvent("POSITION_MODIFY_POSTCONDITION_FAILED","Scope="+scope+" | Ticket="+StringFormat("%I64u",ticket)+" | "+detail);
      return false;
     }

   long positionId=(long)PositionGetInteger(POSITION_IDENTIFIER);
   LUMPRO_WritePositionManagement("MODIFY_CONFIRMED",scope,ticket,sl,tp,rc,"CONFIRMED","ActualSL="+DoubleToString(actualSL,_Digits)+" | ActualTP="+DoubleToString(actualTP,_Digits));
   LUMPRO_WriteExecution(requestId,gCurrentIntentID,"POSITION_MODIFY",0.0,0.0,sl,tp,false,0,"",local,rc,trade.ResultRetcodeDescription(),0.0,0.0,trade.ResultDeal(),positionId,0.0,0.0,"CONFIRMED");
   LogEvent("POSITION_MODIFY_CONFIRMED","Scope="+scope+" | Ticket="+StringFormat("%I64u",ticket)+" | SL="+DoubleToString(actualSL,_Digits)+" | TP="+DoubleToString(actualTP,_Digits));
   return true;
  }



void UpdateBasketTP()
  {
   if(!gBasket.active) return;

   // Com TP elastico ligado, o alvo passa a ser gerido pelo trailing.
   if(CfgUseElasticTP())
     {
      if(gBasket.positions==1 && gSingleDynamicTrailActive) return;
      if(gBasket.positions>1  && gBasketDynamicTrailActive) return;
     }

   UpdateStaticBasketTP();
  }

//+------------------------------------------------------------------+
//| UpdateStaticBasketTP                                              |
//| CORRECAO B3: aplica stops level e loga falhas.                    |
//+------------------------------------------------------------------+
void UpdateStaticBasketTP()
  {
   if(!gBasket.active || gBasketMixedDirection || gBasket.totalVolume<=0.0 || gBasket.averagePrice<=0.0) return;
   double point=SymbolInfoDouble(_Symbol,SYMBOL_POINT); if(point<=0.0)return; int tpPoints=(gBasket.positions==1?CfgInitialTPPoints():CfgBasketTPPoints()); if(tpPoints<=0)return;
   int direction=(gBasket.direction==POSITION_TYPE_BUY?1:-1); double target=(direction>0?gBasket.averagePrice+tpPoints*point:gBasket.averagePrice-tpPoints*point);
   for(int i=PositionsTotal()-1;i>=0;i--)
     { string sym=PositionGetSymbol(i); if(sym!=_Symbol)continue; if((ulong)PositionGetInteger(POSITION_MAGIC)!=InpMagicNumber)continue; ulong ticket=(ulong)PositionGetInteger(POSITION_TICKET);
       double currentTP=PositionGetDouble(POSITION_TP),currentSL=PositionGetDouble(POSITION_SL),newSL=currentSL;
       if(gBasket.positions>1 && currentSL!=0.0 && !gBasketDynamicTrailActive && !gContract.catastrophicConfirmed) newSL=0.0;
       // Catastrophic SL nunca pode ser apagado pelo TP estatico.
       if(gContract.active && gContract.catastrophicConfirmed && gContract.catastrophicStopPrice>0.0)
         { if(direction>0) newSL=(currentSL>0.0?MathMax(currentSL,gContract.catastrophicStopPrice):gContract.catastrophicStopPrice); else newSL=(currentSL>0.0?MathMin(currentSL,gContract.catastrophicStopPrice):gContract.catastrophicStopPrice); }
       double newTP=target,slForCheck=newSL; if(!AdjustProtectionPrices(direction,slForCheck,newTP))continue; newSL=slForCheck;
       bool need=(MathAbs(currentTP-newTP)>point || MathAbs(newSL-currentSL)>point*0.5); if(!need)continue;
       if(SafePositionModify(ticket,newSL,newTP,"STATIC_TP")) { gLastKnownBasketTP=newTP; if(InpVerboseLogs) LogEvent("BASKET_TP_UPDATED","Ticket="+StringFormat("%I64u",ticket)+" | TP="+DoubleToString(newTP,_Digits)+" | AvgPrice="+DoubleToString(gBasket.averagePrice,_Digits)); }
     }
  }



//+------------------------------------------------------------------+
//| Trailing da posicao unica                                         |
//+------------------------------------------------------------------+
void DoSinglePositionTrailing()
  {
   if(!gBasket.active || gBasket.positions!=1) return;
   if(CfgTrailUnit()==TRAIL_UNIT_MONEY) { DoTrueMoneyTrailing(false); return; }

   gBasketDynamicTrailActive=false;

   if(!(gContract.active?gContract.useDynamicTrailing:InpUseDynamicTrailing))
     {
      gSingleDynamicTrailActive=false;
      DoLegacySinglePositionTrailing();
      return;
     }

   double point=SymbolInfoDouble(_Symbol,SYMBOL_POINT);
   double bid=SymbolInfoDouble(_Symbol,SYMBOL_BID);
   double ask=SymbolInfoDouble(_Symbol,SYMBOL_ASK);
   if(point<=0.0 || bid<=0.0 || ask<=0.0) return;

   int direction=(gBasket.direction==POSITION_TYPE_BUY ? 1 : -1);
   double favorablePoints=(direction>0 ?
                           (bid-gBasket.averagePrice)/point :
                           (gBasket.averagePrice-ask)/point);

   // Modo POINTS preserva a logica historica. MONEY retornou acima e
   // e' governado exclusivamente por NetMoneyPnL/Peak/Floor.
   int actPts =(gContract.active?gContract.trailActivationPoints:InpTrailingActivationPoints);
   int distPts=(gContract.active?gContract.trailingPoints:InpTrailingPoints);
   int stepPts=(gContract.active?gContract.trailingStepPoints:InpTrailingStepPoints);
   int lockPts=(gContract.active?gContract.minLockPoints:InpMinLockPoints);

   if(!gSingleDynamicTrailActive)
     {
      if(favorablePoints<actPts) return;

      gSingleDynamicTrailActive=true;
      LogEvent("PROFIT_TRAIL_ACTIVATED",
               "Scope=SINGLE"+
               " | Unit="+(CfgTrailUnit()==TRAIL_UNIT_MONEY?"MONEY":"POINTS")+
               " | FavorablePoints="+DoubleToString(favorablePoints,1)+
               " | FloatingMoney="+DoubleToString(gBasket.basketProfit,2)+
               " | Activation="+IntegerToString(actPts)+
               " | TrailDistance="+IntegerToString(distPts)+
               " | MinLock="+IntegerToString(lockPts)+
               " | MoneyPerPoint="+DoubleToString(MoneyPerPoint(),4)+
               " | DistanciaEfetivaMoney="+DoubleToString(distPts*MoneyPerPoint(),2)+
               " | PassoEfetivoMoney="+DoubleToString(stepPts*MoneyPerPoint(),2)+
               " | ElasticTP="+(CfgUseElasticTP()?"true":"false"));
     }

   double desiredSL=(direction>0 ?
                     bid-distPts*point :
                     ask+distPts*point);

   // LUMERA PRO (D1): garante um lucro minimo travado apos a ativacao.
   desiredSL=ApplyMinLock(direction,desiredSL,gBasket.averagePrice,point,lockPts);

   for(int i=PositionsTotal()-1;i>=0;i--)
     {
      string sym=PositionGetSymbol(i);
      if(sym!=_Symbol) continue;
      if((ulong)PositionGetInteger(POSITION_MAGIC)!=InpMagicNumber) continue;

      ulong ticket=(ulong)PositionGetInteger(POSITION_TICKET);
      double currentSL=PositionGetDouble(POSITION_SL);
      double currentTP=PositionGetDouble(POSITION_TP);

      double newSL=desiredSL;
      double newTP=currentTP;

      if(CfgUseElasticTP())
         newTP=(direction>0 ?
                bid+CfgInitialTPPoints()*point :
                ask-CfgInitialTPPoints()*point);

      if(direction>0)
        {
         if(currentSL>0.0) newSL=MathMax(newSL,currentSL);
         if(currentTP>0.0 && CfgUseElasticTP()) newTP=MathMax(newTP,currentTP);
        }
      else
        {
         if(currentSL>0.0) newSL=MathMin(newSL,currentSL);
         if(currentTP>0.0 && CfgUseElasticTP()) newTP=MathMin(newTP,currentTP);
        }

      if(!AdjustProtectionPrices(direction,newSL,newTP)) continue;

      double step=stepPts*point;
      bool slStep=(direction>0 ?
                   (currentSL==0.0 || newSL>=currentSL+step) :
                   (currentSL==0.0 || newSL<=currentSL-step));
      bool tpStep=false;
      if(CfgUseElasticTP())
         tpStep=(direction>0 ?
                 (currentTP==0.0 || newTP>=currentTP+step) :
                 (currentTP==0.0 || newTP<=currentTP-step));

      if(!slStep && !tpStep) continue;

      if(SafePositionModify(ticket,newSL,newTP,"SINGLE_TRAIL"))
        {
         gLastKnownBasketTP=newTP;
         LogEvent("DYNAMIC_TRAILING_UPDATED",
                  "Scope=SINGLE"+
                  " | Ticket="+StringFormat("%I64u",ticket)+
                  " | SL="+DoubleToString(newSL,_Digits)+
                  " | TP="+DoubleToString(newTP,_Digits)+
                  " | Elastic="+(CfgUseElasticTP()?"true":"false")+
                  " | FavorablePoints="+DoubleToString(favorablePoints,1));
        }
     }
  }

void DoLegacySinglePositionTrailing()
  {
   if(!gBasket.active || gBasket.positions!=1 || InpTrailingPoints<=0) return;
   double point=SymbolInfoDouble(_Symbol,SYMBOL_POINT); if(point<=0.0) return;
   double dist=InpTrailingPoints*point;
   double bid=SymbolInfoDouble(_Symbol,SYMBOL_BID),ask=SymbolInfoDouble(_Symbol,SYMBOL_ASK);
   if(bid<=0.0 || ask<=0.0) return;

   for(int i=PositionsTotal()-1;i>=0;i--)
     {
      string sym=PositionGetSymbol(i); if(sym!=_Symbol) continue;
      if((ulong)PositionGetInteger(POSITION_MAGIC)!=InpMagicNumber) continue;

      ulong ticket=(ulong)PositionGetInteger(POSITION_TICKET);
      ENUM_POSITION_TYPE pt=(ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE);
      double currentSL=PositionGetDouble(POSITION_SL);
      double currentTP=PositionGetDouble(POSITION_TP);
      double open=PositionGetDouble(POSITION_PRICE_OPEN);

      if(pt==POSITION_TYPE_BUY && bid-open>dist)
        {
         double newSL=bid-dist,tpTmp=currentTP;
         if(!AdjustProtectionPrices(1,newSL,tpTmp)) continue;
         if(currentSL==0.0 || newSL>currentSL)
            if(SafePositionModify(ticket,newSL,tpTmp,"LEGACY_TRAIL"))
               LogEvent("TRAILING_UPDATED","Ticket="+StringFormat("%I64u",ticket)+" | SL="+DoubleToString(newSL,_Digits));
        }
      else if(pt==POSITION_TYPE_SELL && open-ask>dist)
        {
         double newSL=ask+dist,tpTmp=currentTP;
         if(!AdjustProtectionPrices(-1,newSL,tpTmp)) continue;
         if(currentSL==0.0 || newSL<currentSL)
            if(SafePositionModify(ticket,newSL,tpTmp,"LEGACY_TRAIL"))
               LogEvent("TRAILING_UPDATED","Ticket="+StringFormat("%I64u",ticket)+" | SL="+DoubleToString(newSL,_Digits));
        }
     }
  }

//+------------------------------------------------------------------+
//| Trailing do cesto                                                 |
//+------------------------------------------------------------------+
void DoBasketPositionTrailing()
  {
   if(!gBasket.active || gBasket.positions<=1) return;
   if(CfgTrailUnit()==TRAIL_UNIT_MONEY) { DoTrueMoneyTrailing(true); return; }

   gSingleDynamicTrailActive=false;

   if(!(gContract.active?gContract.useBasketDynamicTrailing:InpUseBasketDynamicTrailing) || (gContract.active?gContract.basketTrailingPoints:InpBasketTrailingPoints)<=0)
     {
      gBasketDynamicTrailActive=false;
      return;
     }

   double point=SymbolInfoDouble(_Symbol,SYMBOL_POINT);
   double bid=SymbolInfoDouble(_Symbol,SYMBOL_BID);
   double ask=SymbolInfoDouble(_Symbol,SYMBOL_ASK);
   if(point<=0.0 || bid<=0.0 || ask<=0.0) return;

   int direction=(gBasket.direction==POSITION_TYPE_BUY ? 1 : -1);
   double favorablePoints=(direction>0 ?
                           (bid-gBasket.averagePrice)/point :
                           (gBasket.averagePrice-ask)/point);

   // Modo POINTS preserva a logica historica. MONEY retornou acima e
   // e' governado exclusivamente por NetMoneyPnL/Peak/Floor.
   int actPts =(gContract.active?gContract.basketTrailActivationPoints:InpBasketTrailActivationPoints);
   int distPts=(gContract.active?gContract.basketTrailingPoints:InpBasketTrailingPoints);
   int stepPts=(gContract.active?gContract.basketTrailingStepPoints:InpBasketTrailingStepPoints);
   int lockPts=(gContract.active?gContract.minLockPoints:InpMinLockPoints);

   if(!gBasketDynamicTrailActive)
     {
      if(favorablePoints<actPts) return;

      gBasketDynamicTrailActive=true;
      LogEvent("BASKET_PROFIT_TRAIL_ACTIVATED",
               "Unit="+(CfgTrailUnit()==TRAIL_UNIT_MONEY?"MONEY":"POINTS")+
               " | FavorablePoints="+DoubleToString(favorablePoints,1)+
               " | FloatingMoney="+DoubleToString(gBasket.basketProfit,2)+
               " | Activation="+IntegerToString(actPts)+
               " | TrailDistance="+IntegerToString(distPts)+
               " | MinLock="+IntegerToString(lockPts)+
               " | MoneyPerPoint="+DoubleToString(MoneyPerPoint(),4)+
               " | DistanciaEfetivaMoney="+DoubleToString(distPts*MoneyPerPoint(),2)+
               " | PassoEfetivoMoney="+DoubleToString(stepPts*MoneyPerPoint(),2)+
               " | ElasticTP="+(CfgUseElasticTP()?"true":"false")+
               " | Positions="+IntegerToString(gBasket.positions)+
               " | Volume="+DoubleToString(gBasket.totalVolume,2));
     }

   double desiredSL=(direction>0 ?
                     bid-distPts*point :
                     ask+distPts*point);

   desiredSL=ApplyMinLock(direction,desiredSL,gBasket.averagePrice,point,lockPts);

   bool modified=false;
   double panelTP=gLastKnownBasketTP;
   double loggedSL=desiredSL;

   for(int i=PositionsTotal()-1;i>=0;i--)
     {
      string sym=PositionGetSymbol(i);
      if(sym!=_Symbol) continue;
      if((ulong)PositionGetInteger(POSITION_MAGIC)!=InpMagicNumber) continue;

      ulong ticket=(ulong)PositionGetInteger(POSITION_TICKET);
      double currentSL=PositionGetDouble(POSITION_SL);
      double currentTP=PositionGetDouble(POSITION_TP);

      double newSL=desiredSL;
      double newTP=currentTP;

      if(CfgUseElasticTP())
         newTP=(direction>0 ?
                bid+CfgBasketTPPoints()*point :
                ask-CfgBasketTPPoints()*point);

      if(direction>0)
        {
         if(currentSL>0.0) newSL=MathMax(newSL,currentSL);
         if(currentTP>0.0 && CfgUseElasticTP()) newTP=MathMax(newTP,currentTP);
        }
      else
        {
         if(currentSL>0.0) newSL=MathMin(newSL,currentSL);
         if(currentTP>0.0 && CfgUseElasticTP()) newTP=MathMin(newTP,currentTP);
        }

      if(!AdjustProtectionPrices(direction,newSL,newTP)) continue;

      double step=stepPts*point;
      bool slStep=(direction>0 ?
                   (currentSL==0.0 || newSL>=currentSL+step) :
                   (currentSL==0.0 || newSL<=currentSL-step));
      bool tpStep=false;
      if(CfgUseElasticTP())
         tpStep=(direction>0 ?
                 (currentTP==0.0 || newTP>=currentTP+step) :
                 (currentTP==0.0 || newTP<=currentTP-step));

      if(!slStep && !tpStep) continue;

      if(SafePositionModify(ticket,newSL,newTP,"BASKET_TRAIL"))
        {
         modified=true;
         panelTP=newTP;
         loggedSL=newSL;
        }
     }

   if(modified)
     {
      gLastKnownBasketTP=panelTP;
      LogEvent("DYNAMIC_TRAILING_UPDATED",
               "Scope=BASKET"+
               " | CommonSL="+DoubleToString(loggedSL,_Digits)+
               " | TP="+DoubleToString(panelTP,_Digits)+
               " | Elastic="+(CfgUseElasticTP()?"true":"false")+
               " | FavorablePoints="+DoubleToString(favorablePoints,1)+
               " | Positions="+IntegerToString(gBasket.positions));
     }
  }

//+------------------------------------------------------------------+
//| Stop do cesto / emergencia                                        |
//+------------------------------------------------------------------+
string BasketStopModeToString()
  {
   switch(CfgBasketStopMode())
     { case BASKET_STOP_EQUITY_PERCENT:return "EQUITY_PERCENT"; case BASKET_STOP_MONEY:return "MONEY"; case BASKET_STOP_POINTS_FROM_WORST:return "POINTS_FROM_WORST"; case BASKET_STOP_DISABLED:return "DISABLED"; }
   return "UNKNOWN";
  }



string BasketStopPanelText()
  {
   ENUM_BASKET_STOP_MODE sm=CfgBasketStopMode();
   if(gContract.active)
     { if(sm==BASKET_STOP_EQUITY_PERCENT) return DoubleToString(gContract.basketStopConfiguredValue,2)+"% FROZEN"; if(sm==BASKET_STOP_MONEY) return "$"+DoubleToString(gContract.basketRiskBudgetMoney,2)+" FROZEN"; if(sm==BASKET_STOP_POINTS_FROM_WORST) return DoubleToString(gContract.basketStopConfiguredValue,0)+" pts"; if(sm==BASKET_STOP_DISABLED) return "OFF / CAP $"+DoubleToString(EffectiveBasketRiskBudgetMoney(),2); }
   if(sm==BASKET_STOP_EQUITY_PERCENT) return DoubleToString(InpBasketStopPercent,2)+"% EQ"; if(sm==BASKET_STOP_MONEY) return "$"+DoubleToString(InpBasketStopMoney,2); if(sm==BASKET_STOP_POINTS_FROM_WORST) return IntegerToString(InpBasketStopPoints)+" pts"; return "OFF";
  }



// Valor monetario do stop do cesto (0 quando o modo nao e' monetario).
double BasketStopMoneyValue()
  { return EffectiveBasketRiskBudgetMoney(); }



void EmergencyRiskCheck()
  {
   if(!gBasket.active) return;
   bool trigger=false; string reason="",detail=""; double equity=AccountInfoDouble(ACCOUNT_EQUITY),balance=AccountInfoDouble(ACCOUNT_BALANCE);
   if(InpMaxAccountFloatingLossPct>0.0 && balance>0.0)
     { double dd=(balance-equity)/balance*100.0; if(dd>=InpMaxAccountFloatingLossPct) { LogEvent("ACCOUNT_EQUITY_FLOOR_HIT","AccountFloatingDDPct="+DoubleToString(dd,2)+" | LimitPct="+DoubleToString(InpMaxAccountFloatingLossPct,2)); gState=STATE_EMERGENCY_EXIT; gLastEmergencyExitTime=TimeCurrent(); CloseAllBasketPositions("EMERGENCY_STOP_ACCOUNT_EQUITY_FLOOR"); return; } }
   ENUM_BASKET_STOP_MODE sm=CfgBasketStopMode();
   if(sm==BASKET_STOP_DISABLED) return;
   if(sm==BASKET_STOP_MONEY || sm==BASKET_STOP_EQUITY_PERCENT)
     { double maxLoss=EffectiveBasketRiskBudgetMoney(); if(maxLoss<=0.0) return; trigger=(gBasket.basketFloatingLoss>=maxLoss); reason=(sm==BASKET_STOP_MONEY?"EMERGENCY_STOP_MONEY":"EMERGENCY_STOP_EQUITY_PERCENT"); detail="FloatingLoss="+DoubleToString(gBasket.basketFloatingLoss,2)+" | FrozenLimitMoney="+DoubleToString(maxLoss,2); }
   else if(sm==BASKET_STOP_POINTS_FROM_WORST)
     { double pts=(gContract.active?gContract.basketStopConfiguredValue:InpBasketStopPoints); if(pts<=0.0 || gBasket.worstEntry<=0.0) return; double point=SymbolInfoDouble(_Symbol,SYMBOL_POINT),bid=SymbolInfoDouble(_Symbol,SYMBOL_BID),ask=SymbolInfoDouble(_Symbol,SYMBOL_ASK); if(point<=0.0||bid<=0.0||ask<=0.0)return; double sp=(gBasket.direction==POSITION_TYPE_BUY?gBasket.worstEntry-pts*point:gBasket.worstEntry+pts*point); trigger=(gBasket.direction==POSITION_TYPE_BUY?bid<=sp:ask>=sp); reason="EMERGENCY_STOP_POINTS_FROM_WORST"; detail="StopPrice="+DoubleToString(sp,_Digits)+" | StopPoints="+DoubleToString(pts,0); }
   if(trigger) { CsvEventRow("BASKET_EMERGENCY_EXIT",reason,0.0,gBasket.totalVolume,detail); LogEvent("BASKET_EMERGENCY_EXIT","StopMode="+BasketStopModeToString()+" | Volume="+DoubleToString(gBasket.totalVolume,2)+" | Positions="+IntegerToString(gBasket.positions)+" | "+detail); gState=STATE_EMERGENCY_EXIT; gLastEmergencyExitTime=TimeCurrent(); CloseAllBasketPositions(reason); }
  }



void CloseAllBasketPositions(string reason)
  {
   gExitReasonHint=reason; ulong tickets[LUMPRO_MAX_LEGS]; int n=0;
   for(int i=0;i<PositionsTotal() && n<LUMPRO_MAX_LEGS;i++) { string sym=PositionGetSymbol(i); if(sym!=_Symbol)continue; if((ulong)PositionGetInteger(POSITION_MAGIC)!=InpMagicNumber)continue; tickets[n++]=(ulong)PositionGetInteger(POSITION_TICKET); }
   bool all=true; for(int i=0;i<n;i++) if(!SafePositionClose(tickets[i],reason)) all=false;
   RefreshBasketState();
   if(gBasket.active || !all) { gEmergencyExitPending=true; gState=STATE_EMERGENCY_EXIT_PENDING; LogEvent("EMERGENCY_EXIT_PENDING","Reason="+reason+" | RemainingPositions="+IntegerToString(gBasket.positions)); }
   else { gEmergencyExitPending=false; LogEvent("EMERGENCY_EXIT_CONFIRMED","Reason="+reason+" | RemainingPositions=0"); }
  }



//+------------------------------------------------------------------+
//| Estado                                                            |
//+------------------------------------------------------------------+
void UpdateState()
  {
   if(gPersistenceState==PERSIST_MISMATCH) { gState=STATE_PERSISTENCE_MISMATCH; return; }
   if(gBasketMixedDirection) { gState=STATE_BASKET_INCONSISTENT; return; }
   if(gEmergencyExitPending) { gState=STATE_EMERGENCY_EXIT_PENDING; return; }
   if(gCatastrophicProtectionFailed && gBasket.active && CfgCatastrophicRequired()) { gState=STATE_CATASTROPHIC_PROTECTION_FAILED; return; }
   if(gDailyRiskLock) { gState=STATE_DAILY_RISK_LOCK; return; }
   if(!gBasket.active && gDailyTargetLock) { gState=STATE_DAILY_TARGET_LOCK; return; }
   if(!gBasket.active && IsEmergencyCooldownActive()) { gState=STATE_EMERGENCY_COOLDOWN; return; }
   string r=""; if(!gBasket.active && !IsSessionWindowAllowed(r)) { gState=STATE_SESSION_LOCK; return; } if(!gBasket.active && !IsMarketWindowAllowed(r)) { gState=STATE_SESSION_LOCK; return; }
   string nn="",nc=""; datetime nt=0; if(!gBasket.active && IsNewsBlocked(nn,nc,nt)) { gState=STATE_NEWS_LOCK; return; }
   if(!gBasket.active) { gState=STATE_FLAT; return; }
   if(gRecoveryArmed) { gState=(gBasket.direction==POSITION_TYPE_BUY?STATE_RECOVERY_ARMED_BUY:STATE_RECOVERY_ARMED_SELL); return; }
   if(gBasket.positions<=1) gState=(gBasket.direction==POSITION_TYPE_BUY?STATE_SINGLE_BUY:STATE_SINGLE_SELL); else gState=(gBasket.direction==POSITION_TYPE_BUY?STATE_BASKET_BUY:STATE_BASKET_SELL);
  }



string StateToString(ENUM_EA_STATE state)
  {
   switch(state)
     { case STATE_INIT:return "INIT"; case STATE_FLAT:return "FLAT"; case STATE_NEWS_LOCK:return "NEWS_LOCK"; case STATE_DAILY_TARGET_LOCK:return "META_DIA"; case STATE_DAILY_RISK_LOCK:return "RISCO_DIA";
       case STATE_SINGLE_BUY:return "SINGLE_BUY"; case STATE_SINGLE_SELL:return "SINGLE_SELL"; case STATE_BASKET_BUY:return "BASKET_BUY"; case STATE_BASKET_SELL:return "BASKET_SELL";
       case STATE_RECOVERY_ARMED_BUY:return "REC_ARM_BUY"; case STATE_RECOVERY_ARMED_SELL:return "REC_ARM_SELL"; case STATE_RECOVERY_BLOCKED:return "REC_BLOCK";
       case STATE_EMERGENCY_EXIT:return "EMERG_EXIT"; case STATE_EMERGENCY_COOLDOWN:return "EMERG_COOL"; case STATE_EMERGENCY_EXIT_PENDING:return "EMERG_PENDING";
       case STATE_BASKET_INCONSISTENT:return "MIXED_DIRECTION"; case STATE_PERSISTENCE_MISMATCH:return "STATE_MISMATCH"; case STATE_CATASTROPHIC_PROTECTION_FAILED:return "CAT_STOP_FAILED"; case STATE_SESSION_LOCK:return "SESSAO"; }
   return "UNKNOWN";
  }



void LogEvent(string event,string extra="")
  {
   string base=LUMPRO_PRODUCT_NAME+
               " | ProductVersion="+LUMPRO_PRODUCT_VERSION+
               " | BuildID="+LUMPRO_BUILD_ID+
               " | RunID="+gRunID+
               " | ConfigHash="+gCurrentConfigHash+
               " | FrozenHash="+(gContract.active?gContract.configHash:"NONE")+
               " | EVENT="+event+
               " | State="+StateToString(gState)+
               " | BasketId="+StringFormat("%I64u",gBasket.basketId)+
               " | Positions="+IntegerToString(gBasket.positions)+
               " | RecoveryLevel="+IntegerToString(gBasket.recoveryLevel)+
               " | AvgPrice="+DoubleToString(gBasket.averagePrice,_Digits)+
               " | WorstPrice="+DoubleToString(gBasket.worstEntry,_Digits)+
               " | Volume="+DoubleToString(gBasket.totalVolume,2)+
               " | Floating="+DoubleToString(gBasket.basketProfit,2)+
               " | Persistence="+(gPersistenceState==PERSIST_OK?"OK":(gPersistenceState==PERSIST_MISMATCH?"MISMATCH":"NONE"))+
               " | Catastrophic="+(gContract.active?(gContract.catastrophicConfirmed?"CONFIRMED":"FAILED_OR_PENDING"):"NONE")+
               " | NetMoney="+DoubleToString(gLastNetMoneyPnL,2);
   if(extra!="") base+=" | "+extra;
   Print(base);
  }



string ProfitRunnerPanelText()
  {
   if(gBasketDynamicTrailActive) return "BASKET ATIVO";
   if(gSingleDynamicTrailActive) return "SINGLE ATIVO";

   if(gBasket.active)
     {
      if(gBasket.positions>1 && InpUseBasketDynamicTrailing) return "BASKET PRONTO";
      if(gBasket.positions==1 && InpUseDynamicTrailing)      return "SINGLE PRONTO";
     }
   return "OFF";
  }

//+------------------------------------------------------------------+
//|                    PAINEL v1.08                                   |
//|  Primitivas de desenho + motor de diagnostico operacional         |
//+------------------------------------------------------------------+
//+------------------------------------------------------------------+
//| LUMERA PRO - TEMAS DO PAINEL                                           |
//|                                                                   |
//| PRICE: gradiente termico dourado -> laranja -> vermelho.          |
//| A leitura continua univoca porque a TEMPERATURA carrega o         |
//| significado: quanto mais quente, pior. Dourado = a favor,         |
//| laranja = aguardando/atencao, vermelho = contra/bloqueado.        |
//+------------------------------------------------------------------+
void ApplyPanelTheme()
  {
   switch(InpPanelTheme)
     {
      case PANEL_THEME_CYAN:
         gcBg      = C'11,13,17';
         gcCard    = C'19,22,29';
         gcCardAlt = C'24,28,36';
         gcLine    = C'40,46,58';
         gcTxt     = C'226,232,242';
         gcMuted   = C'112,124,145';
         gcUp      = C'0,224,150';
         gcWarn    = C'255,186,64';
         gcDown    = C'255,86,102';
         gcAccent  = C'0,214,255';
         gcAccentDk= C'0,64,80';
         break;

      case PANEL_THEME_CUSTOM:
         gcBg      = C'11,13,17';
         gcCard    = C'19,22,29';
         gcCardAlt = C'24,28,36';
         gcLine    = C'40,46,58';
         gcTxt     = C'226,232,242';
         gcMuted   = C'112,124,145';
         gcUp      = C'0,224,150';
         gcWarn    = C'255,186,64';
         gcDown    = C'255,86,102';
         gcAccent  = InpCustomAccent;
         gcAccentDk= C'40,46,58';
         break;

      case PANEL_THEME_PRICE:
         gcBg      = C'13,9,6';
         gcCard    = C'23,16,10';
         gcCardAlt = C'30,21,13';
         gcLine    = C'58,42,24';
         gcTxt     = C'242,232,220';
         gcMuted   = C'138,122,102';
         gcUp      = C'255,200,69';
         gcWarn    = C'255,138,0';
         gcDown    = C'255,45,63';
         gcAccent  = C'255,107,0';
         gcAccentDk= C'82,38,8';
         break;

      case PANEL_THEME_GRAPHITE:
         gcBg      = C'10,10,11';      // preto
         gcCard    = C'22,22,24';
         gcCardAlt = C'32,32,35';
         gcLine    = C'58,58,62';
         gcTxt     = C'232,232,236';
         gcMuted   = C'128,128,134';
         // Estrutura toda em cinza. O vermelho fica SO no negativo:
         // num painel de risco a perda precisa saltar - se ela ficar
         // cinza como o resto, o painel deixa de avisar.
         gcUp      = C'240,240,244';   // branco  - a favor
         gcWarn    = C'160,160,166';   // cinza   - aguardando
         gcDown    = C'255,77,90';     // vermelho- contra
         gcAccent  = C'186,186,194';   // cinza claro de destaque
         gcAccentDk= C'52,52,56';
         break;

      default:  // PANEL_THEME_PDA - identico ao PDA XAUUSD M5 v2
         gcBg      = C'10,13,16';
         gcCard    = C'17,22,26';
         gcCardAlt = C'23,30,35';
         gcLine    = C'44,56,62';
         gcTxt     = C'224,232,236';
         gcMuted   = C'120,138,146';
         gcUp      = C'50,205,50';     // clrLimeGreen - identidade PDA
         gcWarn    = C'230,168,60';
         gcDown    = C'255,99,71';     // clrTomato
         gcAccent  = C'50,205,50';
         gcAccentDk= C'26,84,26';
         break;
     }
  }

color PanelLevelColor(int level)
  {
   switch(level)
     {
      case 3:  return gcUp;              // pronto / operando bem
      case 2:  return gcDown;            // bloqueado
      case 1:  return gcWarn;            // aguardando condicao
     }
   return gcAccent;
  }

string PtsText(double pts)
  {
   if(pts<0.0) pts=0.0;
   return DoubleToString(pts,0)+"p";
  }

string MoneyText(double v)
  {
   return (v>0.0 ? "+" : "")+DoubleToString(v,2);
  }

void PanelRect(string name,int x,int y,int w,int h,color bg,color border)
  {
   string n=PFX+name;
   if(ObjectFind(0,n)<0)
      ObjectCreate(0,n,OBJ_RECTANGLE_LABEL,0,0,0);

   if(w<1) w=1;
   if(h<1) h=1;

   ObjectSetInteger(0,n,OBJPROP_CORNER,CORNER_LEFT_UPPER);
   ObjectSetInteger(0,n,OBJPROP_XDISTANCE,x);
   ObjectSetInteger(0,n,OBJPROP_YDISTANCE,y);
   ObjectSetInteger(0,n,OBJPROP_XSIZE,w);
   ObjectSetInteger(0,n,OBJPROP_YSIZE,h);
   ObjectSetInteger(0,n,OBJPROP_BGCOLOR,bg);
   ObjectSetInteger(0,n,OBJPROP_BORDER_TYPE,BORDER_FLAT);
   ObjectSetInteger(0,n,OBJPROP_COLOR,border);
   ObjectSetInteger(0,n,OBJPROP_STYLE,STYLE_SOLID);
   ObjectSetInteger(0,n,OBJPROP_WIDTH,1);
   ObjectSetInteger(0,n,OBJPROP_BACK,false);
   ObjectSetInteger(0,n,OBJPROP_SELECTABLE,false);
   ObjectSetInteger(0,n,OBJPROP_SELECTED,false);
   ObjectSetInteger(0,n,OBJPROP_HIDDEN,true);
   ObjectSetInteger(0,n,OBJPROP_ZORDER,0);
  }

void PanelText(string name,string text,int x,int y,int size,color clr,string font,ENUM_ANCHOR_POINT anchor)
  {
   string n=PFX+name;
   if(ObjectFind(0,n)<0)
      ObjectCreate(0,n,OBJ_LABEL,0,0,0);

   ObjectSetInteger(0,n,OBJPROP_CORNER,CORNER_LEFT_UPPER);
   ObjectSetInteger(0,n,OBJPROP_ANCHOR,anchor);
   ObjectSetInteger(0,n,OBJPROP_XDISTANCE,x);
   ObjectSetInteger(0,n,OBJPROP_YDISTANCE,y);
   ObjectSetInteger(0,n,OBJPROP_COLOR,clr);
   ObjectSetInteger(0,n,OBJPROP_FONTSIZE,size);
   ObjectSetInteger(0,n,OBJPROP_SELECTABLE,false);
   ObjectSetInteger(0,n,OBJPROP_SELECTED,false);
   ObjectSetInteger(0,n,OBJPROP_HIDDEN,true);
   ObjectSetInteger(0,n,OBJPROP_ZORDER,1);
   ObjectSetString(0,n,OBJPROP_FONT,font);
   ObjectSetString(0,n,OBJPROP_TEXT,text);
  }

//+------------------------------------------------------------------+
//| LUMERA PRO - botao clicavel (unico objeto do painel que recebe clique) |
//| OBJ_BUTTON e' o unico tipo que dispara CHARTEVENT_OBJECT_CLICK    |
//| de forma confiavel no MT5.                                        |
//+------------------------------------------------------------------+
void PanelButton(string name,string text,int x,int y,int w,int h,int size,color txtClr,color bdClr,color bgClr)
  {
   string n=PFX+name;
   if(ObjectFind(0,n)<0)
      ObjectCreate(0,n,OBJ_BUTTON,0,0,0);

   ObjectSetInteger(0,n,OBJPROP_CORNER,CORNER_LEFT_UPPER);
   ObjectSetInteger(0,n,OBJPROP_XDISTANCE,x);
   ObjectSetInteger(0,n,OBJPROP_YDISTANCE,y);
   ObjectSetInteger(0,n,OBJPROP_XSIZE,w);
   ObjectSetInteger(0,n,OBJPROP_YSIZE,h);
   ObjectSetInteger(0,n,OBJPROP_BGCOLOR,bgClr);
   ObjectSetInteger(0,n,OBJPROP_BORDER_COLOR,bdClr);
   ObjectSetInteger(0,n,OBJPROP_COLOR,txtClr);
   ObjectSetInteger(0,n,OBJPROP_FONTSIZE,size);
   ObjectSetInteger(0,n,OBJPROP_STATE,false);     // nunca fica preso
   ObjectSetInteger(0,n,OBJPROP_BACK,false);
   ObjectSetInteger(0,n,OBJPROP_SELECTABLE,false);
   ObjectSetInteger(0,n,OBJPROP_SELECTED,false);
   ObjectSetInteger(0,n,OBJPROP_HIDDEN,true);
   ObjectSetInteger(0,n,OBJPROP_ZORDER,2);
   ObjectSetString(0,n,OBJPROP_FONT,FONT_UI_B);
   ObjectSetString(0,n,OBJPROP_TEXT,text);
  }

//+------------------------------------------------------------------+
//| LUMERA PRO - RELOGIOS                                                  |
//|                                                                   |
//| TimeTradeServer() = hora do servidor de trade, calculada pelo     |
//|   terminal. Continua correndo com o mercado fechado.              |
//| TimeCurrent()     = hora do ULTIMO TICK. Congela fora do pregao,  |
//|   por isso NAO serve para relogio.                                |
//| TimeLocal()       = hora do PC.                                   |
//|                                                                   |
//| No Strategy Tester TimeLocal() acompanha o tempo simulado, entao  |
//| o delta aparece como 0. Isso e' comportamento do tester, nao erro.|
//+------------------------------------------------------------------+
int ServerLocalDeltaMinutes()
  {
   datetime srv=TimeTradeServer();
   if(srv<=0) srv=TimeCurrent();
   datetime loc=TimeLocal();
   if(srv<=0 || loc<=0) return 0;
   return (int)MathRound((double)((long)srv-(long)loc)/60.0);
  }

string DeltaHoursText(int deltaMin)
  {
   string sign=(deltaMin<0 ? "-" : "+");
   int a=(int)MathAbs((double)deltaMin);
   int h=a/60, m=a%60;
   if(m==0) return sign+IntegerToString(h)+"h";
   return sign+IntegerToString(h)+"h"+StringFormat("%02d",m);
  }

// Hora LOCAL em que a meia-noite do servidor acontece, ou seja, o
// momento em que o contador diario do EA zera.
string DayRolloverLocalText(int deltaMin)
  {
   int day=24*60;
   int v=((day-deltaMin)%day+day)%day;
   return StringFormat("%02d:%02d",v/60,v%60);
  }

//+------------------------------------------------------------------+
//| Redesenha SOMENTE os relogios.                                    |
//| Chamado tambem por OnTimer: sem isto o relogio congelaria quando  |
//| nao chegam ticks (fim de semana, mercado fechado).                |
//+------------------------------------------------------------------+
void UpdateClock()
  {
   if(!InpShowPanel) return;

   int X=InpPanelX, Y=InpPanelY, W=PANEL_W;
   int cy=Y+(gPanelMinimized ? CLOCK_Y_MIN : CLOCK_Y_FULL);

   datetime srv=TimeTradeServer();
   if(srv<=0) srv=TimeCurrent();
   datetime loc=TimeLocal();

   int    delta=ServerLocalDeltaMinutes();
   string srvTxt=(srv>0 ? TimeToString(srv,TIME_MINUTES|TIME_SECONDS) : "--:--:--");
   string locTxt=(loc>0 ? TimeToString(loc,TIME_MINUTES|TIME_SECONDS) : "--:--:--");

   int Lc=X+12;
   PanelText("CLK_LINE",
             "CORRETORA "+srvTxt+"   |   LOCAL "+locTxt+"   |   DIA VIRA "+DayRolloverLocalText(delta)+"   |   "+DeltaHoursText(delta),
             Lc,cy,7,gcMuted,FONT_MONO,ANCHOR_LEFT_UPPER);
  }

//+------------------------------------------------------------------+
//| Alterna recolhido / expandido.                                    |
//| Os objetos sao apagados e redesenhados porque os dois layouts     |
//| usam conjuntos diferentes de elementos - deixar sobras do layout  |
//| expandido por baixo do recolhido geraria lixo no grafico.         |
//+------------------------------------------------------------------+
void TogglePanelMinimized()
  {
   gPanelMinimized=!gPanelMinimized;
   ObjectsDeleteAll(0,PFX);
   gPanelForceRedraw=true;
   UpdatePanel();
   ChartRedraw(0);
  }

// Barra de progresso: trilho + preenchimento proporcional (0..100).
void PanelBar(string name,int x,int y,int w,int h,double pct,color fill,color track)
  {
   if(pct<0.0)   pct=0.0;
   if(pct>100.0) pct=100.0;
   PanelRect(name+"_T",x,y,w,h,track,track);

   int fw=(int)MathRound(w*pct/100.0);
   if(fw<1)
     {
      // sem progresso: preenchimento invisivel (mesma cor do trilho)
      PanelRect(name+"_F",x,y,1,h,track,track);
      return;
     }
   if(fw>w) fw=w;
   PanelRect(name+"_F",x,y,fw,h,fill,fill);
  }

// Linha "rotulo .......... valor" com valor alinhado a direita.
void PanelRow(string id,string caption,string value,int x,int y,int wRight,color valueClr)
  {
   PanelText(id+"_C",caption,x,y,8,gcMuted,FONT_UI,ANCHOR_LEFT_UPPER);
   PanelText(id+"_V",value,x+wRight,y-1,9,valueClr,FONT_MONO,ANCHOR_RIGHT_UPPER);
  }

// Titulo de secao: no padrao PDA ele usa a cor de destaque e peso
// semibold - e' o que separa visualmente os blocos sem precisar de
// mais linhas horizontais.
void PanelSection(string id,string txt,int x,int y)
  {
   PanelText(id,txt,x,y,7,gcAccent,FONT_UI_B,ANCHOR_LEFT_UPPER);
  }

// Traducoes exclusivas da interface. Nao alteram os estados internos,
// logs, CSVs ou qualquer autoridade operacional do EA.
string PanelExternalNewsPt()
  {
   if(InpExternalNewsMode==EXTERNAL_NEWS_OFF) return "DESATIVADA";

   if(!(bool)MQLInfoInteger(MQL_TESTER))
     {
      if(InpExternalNewsSourceMode==EXTERNAL_NEWS_SOURCE_NORMALIZED_ENDPOINT &&
         InpExternalNewsEndpoint=="")
         return "NAO CONFIGURADA";

      if(InpExternalNewsSourceMode==EXTERNAL_NEWS_SOURCE_DIRECT_PROVIDERS)
        {
         int cfg=0,en=0;
         int healthy=LUMPRO_DirectHealthyCount(LUMPRO_NowUTC(),cfg,en);
         if(cfg<=0) return "DIRETA NAO CONFIG.";
         string suffix=" "+IntegerToString(healthy)+"/"+IntegerToString(cfg);
         switch(gExternalNews.state)
           {
            case EXT_NEWS_CLEAR:             return "LIVRE"+suffix;
            case EXT_NEWS_WATCH:             return "OBSERVACAO"+suffix;
            case EXT_NEWS_CAUTION:           return "CAUTELA"+suffix;
            case EXT_NEWS_DIRECTIONAL_WATCH: return "VIES OBS."+suffix;
            case EXT_NEWS_BLOCK_LONG:        return "BLOQ COMPRA"+suffix;
            case EXT_NEWS_BLOCK_SHORT:       return "BLOQ VENDA"+suffix;
            case EXT_NEWS_FULL_BLOCK:        return "BLOQ TOTAL"+suffix;
            case EXT_NEWS_SHOCK:             return "CHOQUE"+suffix;
            case EXT_NEWS_STALE:             return "DESATUALIZADA"+suffix;
            case EXT_NEWS_UNAVAILABLE:       return "INDISPONIVEL"+suffix;
           }
        }
     }

   switch(gExternalNews.state)
     {
      case EXT_NEWS_CLEAR:             return "LIVRE";
      case EXT_NEWS_WATCH:             return "OBSERVACAO";
      case EXT_NEWS_CAUTION:           return "CAUTELA";
      case EXT_NEWS_DIRECTIONAL_WATCH: return "VIES EM OBSERVACAO";
      case EXT_NEWS_BLOCK_LONG:        return "BLOQUEIA COMPRA";
      case EXT_NEWS_BLOCK_SHORT:       return "BLOQUEIA VENDA";
      case EXT_NEWS_FULL_BLOCK:        return "BLOQUEIO TOTAL";
      case EXT_NEWS_SHOCK:             return "CHOQUE";
      case EXT_NEWS_STALE:             return "DESATUALIZADA";
      case EXT_NEWS_UNAVAILABLE:       return "INDISPONIVEL";
     }
   return "INDISPONIVEL";
  }

string PanelExternalNewsSummaryPt()
  {
   if(InpExternalNewsMode==EXTERNAL_NEWS_OFF)
      return "NOTICIAS EXTERNAS DESATIVADAS";

   datetime nowUtc=LUMPRO_NowUTC();

   // Em modo direto, mostra a ultima manchete RECEBIDA. O rotulo AGORA
   // depende de PublishedUTC, nunca do momento em que o terminal a encontrou.
   if(InpExternalNewsSourceMode==EXTERNAL_NEWS_SOURCE_DIRECT_PROVIDERS)
     {
      if(gDirectLastHeadlineTitle!="")
        {
         int ttl=(InpDirectWatchTTLSeconds<30 ? 30 : InpDirectWatchTTLSeconds);
         string title=gDirectLastHeadlineTitle;
         StringReplace(title,"\r"," ");
         StringReplace(title,"\n"," ");
         StringReplace(title,"\t"," ");
         while(StringFind(title,"  ")>=0) StringReplace(title,"  "," ");
         if(StringLen(title)>54) title=StringSubstr(title,0,51)+"...";

         string provider=(gDirectLastHeadlineProvider!="" ? gDirectLastHeadlineProvider : "FONTE EXTERNA");
         if(gDirectLastHeadlinePublishedUTC<=0)
            return provider+" | SEM DATA: "+title;

         int age=(int)MathMax(0.0,(double)(nowUtc-gDirectLastHeadlinePublishedUTC));
         if(age<=ttl && gDirectLastHeadlinePublishedUTC<=nowUtc+300)
            return provider+" | AGORA: "+title;
         return provider+" | ANTERIOR: "+title;
        }

      if(gExternalNews.state==EXT_NEWS_UNAVAILABLE) return "NENHUM PROVEDOR EXTERNO DISPONIVEL";
      if(gExternalNews.state==EXT_NEWS_STALE)       return "FEEDS EXTERNOS DESATUALIZADOS";
      return "NENHUMA MANCHETE EXTERNA RECENTE";
     }

   // Endpoint normalizado: usa os campos semanticos recebidos, sem
   // transformar a descricao em sinal operacional.
   string txt="";
   if(gExternalNews.category!="" && gExternalNews.category!="DIRECT_HEADLINE")
      txt=gExternalNews.category;
   if(gExternalNews.affectedCurrencies!="")
      txt+=(txt!="" ? " | " : "")+gExternalNews.affectedCurrencies;
   if(gExternalNews.affectedAssets!="")
      txt+=(txt!="" ? " | " : "")+gExternalNews.affectedAssets;
   if(gExternalNews.potentialDirection!="" && gExternalNews.potentialDirection!="NONE")
      txt+=(txt!="" ? " | " : "")+"POTENCIAL "+gExternalNews.potentialDirection;

   if(txt=="")
     {
      if(gExternalNews.state==EXT_NEWS_UNAVAILABLE) return "ENDPOINT EXTERNO INDISPONIVEL";
      if(gExternalNews.state==EXT_NEWS_STALE)       return "INFORMACAO EXTERNA DESATUALIZADA";
      if(gExternalNews.state==EXT_NEWS_CLEAR)       return "NENHUM EVENTO EXTERNO ATIVO";
      txt=gExternalNews.reason;
     }

   StringReplace(txt,"\r"," ");
   StringReplace(txt,"\n"," ");
   StringReplace(txt,"\t"," ");
   while(StringFind(txt,"  ")>=0) StringReplace(txt,"  "," ");
   if(StringLen(txt)>68) txt=StringSubstr(txt,0,65)+"...";
   return txt;
  }

string PanelNativeNewsPt()
  {
   if(gNewsState==NEWS_BLOCKED) return "BLOQUEADA";
   if(gNewsState==NEWS_UNAVAILABLE) return "INDISPONIVEL";
   return "LIVRE";
  }

string PanelRecoveryThesisPt()
  {
   if(!gContract.active) return "N/A";
   if(gContract.thesisState==RECOVERY_THESIS_INVALIDATED) return "INVALIDADA";
   if(gContract.thesisState==RECOVERY_THESIS_WARNING) return "ALERTA";
   return "VALIDA";
  }

string PanelPersistencePt()
  {
   if(gPersistenceState==PERSIST_OK) return "OK";
   if(gPersistenceState==PERSIST_MISMATCH) return "DIVERGENTE";
   return "SEM ESTADO";
  }

string PanelCatastrophicPt()
  {
   if(!gContract.active) return "N/A";
   if(!gContract.catastrophicRequired) return "NAO EXIGIDA";
   if(gCatastrophicProtectionFailed || !gContract.catastrophicConfirmed) return "FALHOU";
   return "CONFIRMADA";
  }

string PanelRecoveryPermissionPt()
  {
   if(!gBasket.active) return "N/A";
   if(gPersistenceState!=PERSIST_OK || gBasketMixedDirection || gEmergencyExitPending) return "BLOQUEADA";
   if(gContract.thesisState==RECOVERY_THESIS_INVALIDATED) return "BLOQUEADA";
   if(CfgCatastrophicRequired() && (gCatastrophicProtectionFailed || !gContract.catastrophicConfirmed)) return "BLOQUEADA";
   if(gDailyRiskLock) return "BLOQUEADA";
   if(gBasket.recoveryLevel>=CfgMaxRecoveryLevels()) return "NIVEL MAXIMO";
   return "ELEGIVEL / GATES";
  }

color PanelPLColor(double v)
  {
   if(v> 1e-8) return gcUp;
   if(v<-1e-8) return gcDown;
   return gcMuted;
  }

//+------------------------------------------------------------------+
//| MOTOR DE DIAGNOSTICO - parte de barra fechada (1x por vela)       |
//| Explica exatamente qual condicao de entrada esta faltando.        |
//+------------------------------------------------------------------+
void BuildSetupDiagnosis(double bf,double sf,LiquidityContext &bl,LiquidityContext &sl)
  {
   bool tBuy =IsTrendAllowed(1);
   bool tSell=IsTrendAllowed(-1);

   bool liqBuy =(bl.valid && bl.score>=InpMinEntryLiquidityScore);
   bool liqSell=(sl.valid && sl.score>=InpMinEntryLiquidityScore);

   bool flowBuy =(bf>=InpMinFlowScore && bf>=sf+InpFlowDominance);
   bool flowSell=(sf>=InpMinFlowScore && sf>=bf+InpFlowDominance);

   bool buyOk =(InpAllowBuy  && tBuy  && liqBuy  && flowBuy);
   bool sellOk=(InpAllowSell && tSell && liqSell && flowSell);

   double buyComb =(buyOk  ? 0.40*bl.score+0.60*bf : 0.0);
   double sellComb=(sellOk ? 0.40*sl.score+0.60*sf : 0.0);
   double comb=MathMax(buyComb,sellComb);

   if(buyOk || sellOk)
     {
      string dn=(buyComb>=sellComb ? "COMPRA" : "VENDA");
      if(comb>=InpMinCombinedScore)
        {
         gSetupHead  ="SETUP QUALIFICADO - "+dn;
         gSetupDetail="Score "+DoubleToString(comb,0)+" / "+DoubleToString(InpMinCombinedScore,0)+
                      "   Liquidez + Fluxo + EMA200 alinhados";
         gSetupLevel =3;
        }
      else
        {
         gSetupHead  ="SCORE INSUFICIENTE";
         gSetupDetail="Direcao "+dn+"   Score "+DoubleToString(comb,0)+" / "+DoubleToString(InpMinCombinedScore,0)+
                      "   faltam "+DoubleToString(InpMinCombinedScore-comb,0)+" pontos";
         gSetupLevel =1;
        }
      return;
     }

   gSetupLevel=1;

   if(!flowBuy && !flowSell)
     {
      gSetupHead  ="AGUARDANDO FLUXO DE VELA";
      gSetupDetail="Compra "+DoubleToString(bf,0)+"   Venda "+DoubleToString(sf,0)+
                   "   min "+DoubleToString(InpMinFlowScore,0)+" com dominancia "+DoubleToString(InpFlowDominance,0);
      return;
     }

   bool   isBuy=flowBuy;
   string dn   =(isBuy ? "COMPRA" : "VENDA");
   double fscore=(isBuy ? bf : sf);
   bool   allowOk=(isBuy ? InpAllowBuy : InpAllowSell);
   bool   trendOk=(isBuy ? tBuy : tSell);
   bool   liqOk  =(isBuy ? liqBuy : liqSell);
   double lscore =(isBuy ? bl.score : sl.score);
   string ltype  =(isBuy ? bl.type  : sl.type);
   if(ltype=="") ltype="NENHUMA";

   if(!allowOk)
     {
      gSetupHead  ="DIRECAO DESABILITADA";
      gSetupDetail="Fluxo aponta "+dn+" mas o parametro de "+dn+" esta desligado";
      gSetupLevel =2;
      return;
     }

   if(!trendOk)
     {
      gSetupHead  ="FLUXO CONTRA A TENDENCIA";
      gSetupDetail="Fluxo "+dn+" ("+DoubleToString(fscore,0)+")   EMA"+IntegerToString(InpTrendEMAPeriod)+
                   " nao autoriza "+dn;
      return;
     }

   if(!liqOk)
     {
      gSetupHead  ="AGUARDANDO LIQUIDEZ";
      gSetupDetail="Fluxo "+dn+" ok ("+DoubleToString(fscore,0)+")   Liquidez "+ltype+
                   " "+DoubleToString(lscore,0)+" / min "+DoubleToString(InpMinEntryLiquidityScore,0);
      return;
     }

   gSetupHead  ="AGUARDANDO CONFLUENCIA";
   gSetupDetail="Condicoes parciais em "+dn;
  }

//+------------------------------------------------------------------+
//| MOTOR DE DIAGNOSTICO - parte de tick                              |
//| Prioridade: bloqueios > cesto aberto > diagnostico de setup.      |
//+------------------------------------------------------------------+
void GetActivityStatus(string &head,string &det,int &level)
  {
   double point=SymbolInfoDouble(_Symbol,SYMBOL_POINT);
   double bid  =SymbolInfoDouble(_Symbol,SYMBOL_BID);
   double ask  =SymbolInfoDouble(_Symbol,SYMBOL_ASK);

   //--- 1. Invariantes de seguranca/estado (precedencia absoluta)
   if(gPersistenceState==PERSIST_MISMATCH)
     { head="ESTADO DO BASKET INCONSISTENTE"; det="Persistencia x conta divergiram - nenhuma nova exposicao"; level=2; return; }
   if(gBasketMixedDirection)
     { head="DIRECOES MISTAS - SAFE MODE"; det="Exposicao owned agregada; novas entradas/recoveries bloqueadas"; level=2; return; }
   if(gEmergencyExitPending)
     { head="SAIDA DE EMERGENCIA PENDENTE"; det="Fechamento ainda nao confirmado pelo servidor; tentativa continua"; level=2; return; }
   if(gCatastrophicProtectionFailed && gBasket.active && CfgCatastrophicRequired())
     { head="PROTECAO CATASTROFICA FALHOU"; det="Sem nova recovery; gestao defensiva ativa"; level=2; return; }

   //--- 2. Travas de risco
   if(gDailyRiskLock)
     {
      head ="LIMITE DIARIO DE PERDA ATINGIDO";
      det  ="Novas entradas e recovery bloqueados ate a virada do dia";
      level=2;
      return;
     }

   //--- 3. Cesto aberto: mostrar o que falta para o alvo e para o proximo grid
   if(gBasket.active && point>0.0 && bid>0.0 && ask>0.0)
     {
      int    dir =(gBasket.direction==POSITION_TYPE_BUY ? 1 : -1);
      string dirN=(dir>0 ? "COMPRA" : "VENDA");
      double px  =(dir>0 ? bid : ask);

      double favorable=(dir>0 ? bid-gBasket.averagePrice : gBasket.averagePrice-ask)/point;

      string toTarget="--";
      if(gLastKnownBasketTP>0.0)
        {
         double d=(dir>0 ? gLastKnownBasketTP-bid : ask-gLastKnownBasketTP)/point;
         toTarget=PtsText(d);
        }

      string toGrid="--";
      double atrNow=(ArraySize(gATR)>1 ? gATR[1] : 0.0);
      if(atrNow>0.0 && gBasket.recoveryLevel<CfgMaxRecoveryLevels() && gBasket.worstEntry>0.0)
        {
         double gd=GetRecoveryDistancePrice(atrNow);
         double trigger=(dir>0 ? gBasket.worstEntry-gd : gBasket.worstEntry+gd);
         double d=(dir>0 ? px-trigger : trigger-px)/point;
         toGrid=PtsText(d);
        }
      else if(gBasket.recoveryLevel>=CfgMaxRecoveryLevels())
         toGrid="ESGOTADO";

      if(gRecoveryArmed)
        {
         head ="RECOVERY DISPARADO - NIVEL "+IntegerToString(gBasket.recoveryLevel+1);
         det  ="Grid atingido   Enviando "+DoubleToString(gBasket.lastExecutedLot*CfgMultiplier(),2)+" lts em "+dirN;
         level=1;
         return;
        }

      if(gBasketDynamicTrailActive)
        {
         head ="TRAILING DO CESTO ATIVO - "+dirN;
         det  ="Lucro "+PtsText(favorable)+" = "+MoneyText(gBasket.basketProfit)+
               "   Recuo "+(CfgTrailUnit()==TRAIL_UNIT_MONEY
                            ? DoubleToString(gContract.active?gContract.basketTrailDistanceMoney:InpBasketTrailDistanceMoney,2)
                            : IntegerToString(InpBasketTrailingPoints)+"p");
         level=3;
         return;
        }

      if(gSingleDynamicTrailActive)
        {
         head ="RUNNER ATIVO - "+dirN;
         det  ="Lucro "+PtsText(favorable)+" = "+MoneyText(gBasket.basketProfit)+
               "   Recuo "+(CfgTrailUnit()==TRAIL_UNIT_MONEY
                            ? DoubleToString(gContract.active?gContract.trailDistanceMoney:InpTrailDistanceMoney,2)
                            : IntegerToString(InpTrailingPoints)+"p");
         level=3;
         return;
        }

      if(gBasket.positions>1)
        {
         head ="CESTO EM RECUPERACAO - "+dirN+"   NIVEL "+IntegerToString(gBasket.recoveryLevel)+
               "/"+IntegerToString(CfgMaxRecoveryLevels());
         det  ="Alvo em "+toTarget+"   Proximo grid em "+toGrid+"   "+
               DoubleToString(gBasket.totalVolume,2)+" lts";
         level=(gBasket.basketProfit>=0.0 ? 1 : 2);
         return;
        }

      int toArm=(int)MathMax(0.0,InpTrailingActivationPoints-favorable);
      head ="POSICAO ABERTA - "+dirN;
      det  ="Alvo em "+toTarget+"   Runner arma em "+PtsText((double)toArm)+"   Grid em "+toGrid;
      level=(gBasket.basketProfit>=0.0 ? 3 : 1);
      return;
     }

   //--- 4. Flat: motivos de bloqueio, em ordem de precedencia real
   if(!gBasket.active && gUserEntryPause)
     {
      head ="PAUSADO PELO USUARIO";
      det  ="Entradas novas bloqueadas pelo botao do painel";
      level=2;
      return;
     }

   if(gDailyTargetLock)
     {
      head ="META DIARIA ATINGIDA";
      det  ="Liquido "+MoneyText(gDayNet)+" / alvo "+DoubleToString(InpDailyProfitTarget,2)+
            "   Sem novas entradas hoje";
      level=3;
      return;
     }

   if(IsEmergencyCooldownActive())
     {
      int rest=InpPostEmergencyCooldownSeconds-(int)(TimeCurrent()-gLastEmergencyExitTime);
      head ="PAUSA POS-STOP DE EMERGENCIA";
      det  ="Evitando reentrada no mesmo movimento   Libera em "+IntegerToString(rest)+"s";
      level=2;
      return;
     }

   string mktReason="";
   if(!IsMarketWindowAllowed(mktReason))
     {
      head ="JANELA DE MERCADO BLOQUEADA";
      det  ="Horario GMT dentro de "+InpBlackoutWindowsGMT+"   sem novas entradas";
      level=2;
      return;
     }

   string sessReason="";
   if(!IsSessionWindowAllowed(sessReason))
     {
      bool inSess=false; int fOpen=0,tClose=0;
      GetSessionBounds(inSess,fOpen,tClose);
      if(!inSess)
        {
         head ="MERCADO FECHADO";
         det  ="Fora da sessao de negociacao do simbolo";
        }
      else if(fOpen<InpBlockMinutesAfterOpen)
        {
         head ="ABERTURA DE SESSAO";
         det  ="Aguardando "+IntegerToString(InpBlockMinutesAfterOpen-fOpen)+
               " min   spread e gap ainda instaveis";
        }
      else
        {
         head ="FIM DE SESSAO PROXIMO";
         det  ="Fecha em "+IntegerToString(tClose)+" min   sem novas entradas";
        }
      level=2;
      return;
     }

   string nn="",nc=""; datetime nt=0;
   if(IsNewsBlocked(nn,nc,nt))
     {
      head ="BLOQUEIO POR NOTICIA";
      det  =nc+" "+nn+"   "+TimeToString(nt,TIME_MINUTES)+
            "   janela -"+IntegerToString(InpMinutesBeforeNews)+"/+"+IntegerToString(InpMinutesAfterNews)+"min";
      level=2;
      return;
     }

   if(gLastOrderFailureTime>0 && (TimeCurrent()-gLastOrderFailureTime)<InpOrderFailureCooldownSeconds)
     {
      int rest=InpOrderFailureCooldownSeconds-(int)(TimeCurrent()-gLastOrderFailureTime);
      head ="COOLDOWN APOS FALHA DE ORDEM";
      det  ="Nao repetir envio rejeitado   Libera em "+IntegerToString(rest)+"s";
      level=2;
      return;
     }

   double atrNow=(ArraySize(gATR)>1 ? gATR[1] : 0.0);
   double sp=0.0,spPct=0.0;
   if(atrNow>0.0 && !IsSpreadAllowed(atrNow,sp,spPct))
     {
      head ="SPREAD ACIMA DO LIMITE";
      det  =DoubleToString(sp,0)+" pontos = "+DoubleToString(spPct,1)+"% do ATR   max "+
            DoubleToString(InpMaxSpreadATRPercent,1)+"%";
      level=2;
      return;
     }

   string awaitReason="";
   if(IsAwaitingOrderConfirmation(awaitReason))
     {
      head ="CONFIRMANDO ORDEM NO SERVIDOR";
      det  ="Aguardando o terminal registrar a posicao";
      level=1;
      return;
     }

   if(atrNow<=0.0)
     {
      head ="AGUARDANDO HISTORICO";
      det  ="Indicadores ainda sem barras suficientes";
      level=0;
      return;
     }

   //--- 4. Sem bloqueio: mostra qual condicao de entrada esta faltando
   head =gSetupHead;
   det  =gSetupDetail;
   level=gSetupLevel;
  }

//+------------------------------------------------------------------+
//| Construcao / destruicao                                           |
//+------------------------------------------------------------------+
void CreatePanel()
  {
   if(!InpShowPanel) return;
   UpdatePanel();
   ChartRedraw(0);
  }

void DeletePanel()
  {
   ObjectsDeleteAll(0,PFX);
   ChartRedraw(0);
  }

//+------------------------------------------------------------------+
//| UpdatePanel                                                       |
//+------------------------------------------------------------------+
void UpdatePanel()
  {
   if(!InpShowPanel) return;

   static ulong lastDraw=0;
   ulong nowMs=GetTickCount64();
   if(!gPanelForceRedraw && lastDraw>0 && (nowMs-lastDraw)<200) return;
   gPanelForceRedraw=false;
   lastDraw=nowMs;

   // Cache apenas de leitura visual. A estrategia continua usando suas
   // funcoes originais e independentes deste painel.
   static datetime cachedBar=0;
   static double bf=0.0,sf=0.0,lscore=0.0,comb=0.0;
   static double atrCache=0.0,spreadPtsCache=0.0,spreadAtrPctCache=0.0;
   static string liqType="--",trend="NEUTRA",flowSide="NEUTRO";

   datetime currentBar=iTime(_Symbol,PERIOD_M1,0);
   if(currentBar!=cachedBar)
     {
      cachedBar=currentBar;
      double atr=(ArraySize(gATR)>1 ? gATR[1] : 0.0);
      atrCache=atr;
      bf=0.0; sf=0.0; lscore=0.0; comb=0.0;
      liqType="--"; trend="NEUTRA"; flowSide="NEUTRO";

      if(atr>0.0)
        {
         CalculateFlowScores(bf,sf,false);

         LiquidityContext bl,sl;
         EvaluateLiquidity(1,atr,bl);
         EvaluateLiquidity(-1,atr,sl);

         if(bl.valid && (!sl.valid || bl.score>=sl.score)) { liqType=bl.type; lscore=bl.score; }
         else if(sl.valid)                                 { liqType=sl.type; lscore=sl.score; }

         bool buyOk =InpAllowBuy  && IsTrendAllowed(1)  && bl.valid &&
                     bl.score>=InpMinEntryLiquidityScore &&
                     bf>=InpMinFlowScore && bf>=sf+InpFlowDominance;
         bool sellOk=InpAllowSell && IsTrendAllowed(-1) && sl.valid &&
                     sl.score>=InpMinEntryLiquidityScore &&
                     sf>=InpMinFlowScore && sf>=bf+InpFlowDominance;
         comb=MathMax((buyOk ? 0.40*bl.score+0.60*bf : 0.0),
                      (sellOk? 0.40*sl.score+0.60*sf : 0.0));

         if(bf>=InpMinFlowScore && bf>=sf+InpFlowDominance)       flowSide="COMPRA";
         else if(sf>=InpMinFlowScore && sf>=bf+InpFlowDominance) flowSide="VENDA";

         IsSpreadAllowed(atr,spreadPtsCache,spreadAtrPctCache);
         BuildSetupDiagnosis(bf,sf,bl,sl);
        }

      bool tBuy=IsTrendAllowed(1);
      bool tSell=IsTrendAllowed(-1);
      if(InpTrendFilterMode==TREND_FILTER_OFF) trend="DESLIGADA";
      else if(tBuy && !tSell)                  trend="COMPRA";
      else if(tSell && !tBuy)                  trend="VENDA";
     }

   RefreshDayStats();
   RefreshPeriodStats();

   string nn="",nc=""; datetime nt=0;
   bool nativeBlocked=IsNewsBlocked(nn,nc,nt);

   string head="",det=""; int level=0;
   GetActivityStatus(head,det,level);
   color accent=PanelLevelColor(level);

   const int X=InpPanelX, Y=InpPanelY;
   const int W=PANEL_W;
   const int L=X+12;
   const int R=X+W-12;
   const int innerW=W-24;

   //================= RECOLHIDO =================
   if(gPanelMinimized)
     {
      PanelRect("P_BG",X,Y,W,PANEL_H_MIN,gcBg,gcLine);
      PanelRect("P_HD",X,Y,W,36,gcCardAlt,gcCardAlt);
      PanelRect("P_HD_AC",X,Y,3,36,gcAccent,gcAccent);
      PanelText("P_T1",LUMPRO_PRODUCT_NAME,L,Y+5,11,gcTxt,FONT_UI_B,ANCHOR_LEFT_UPPER);
      PanelText("P_T2",_Symbol+" | M1",L,Y+22,6,gcMuted,FONT_MONO,ANCHOR_LEFT_UPPER);
      PanelText("P_RUN",(gUserEntryPause?"ENTRADAS PAUSADAS":"EXECUCAO ATIVA"),R-38,Y+9,7,
                (gUserEntryPause?gcWarn:gcUp),FONT_UI_B,ANCHOR_RIGHT_UPPER);
      PanelButton("BTN_TOGGLE","+",X+W-36,Y+7,24,22,10,gcTxt,gcAccent,gcCard);

      PanelRect("P_ST",X+6,Y+41,W-12,25,gcCard,gcLine);
      PanelRect("P_ST_AC",X+6,Y+41,3,25,accent,accent);
      string mHead=head; if(StringLen(mHead)>58) mHead=StringSubstr(mHead,0,58);
      PanelText("P_STV",mHead,L,Y+48,8,accent,FONT_UI_B,ANCHOR_LEFT_UPPER);
      PanelText("P_MINPNL","DIA "+MoneyText(gDayNet),R,Y+74,8,PanelPLColor(gDayNet),FONT_MONO,ANCHOR_RIGHT_UPPER);
      ChartRedraw(0);
      return;
     }

   PanelRect("P_BG",X,Y,W,PANEL_H_FULL,gcBg,gcLine);

   // CABECALHO - inspirado no NEXUS: identidade a esquerda, estado a direita.
   PanelRect("P_HD",X,Y,W,40,gcCardAlt,gcCardAlt);
   PanelRect("P_HD_AC",X,Y,3,40,gcAccent,gcAccent);
   PanelText("P_T1",LUMPRO_PRODUCT_NAME,L,Y+5,11,gcTxt,FONT_UI_B,ANCHOR_LEFT_UPPER);
   PanelText("P_T2",LUMPRO_PRODUCT_TAGLINE+"  |  "+_Symbol+" M1",L,Y+22,6,gcMuted,FONT_MONO,ANCHOR_LEFT_UPPER);
   PanelText("P_RUN",(gUserEntryPause?"ENTRADAS PAUSADAS":"EXECUCAO ATIVA"),R-36,Y+8,7,
             (gUserEntryPause?gcWarn:gcUp),FONT_UI_B,ANCHOR_RIGHT_UPPER);
   PanelButton("BTN_TOGGLE","-",X+W-34,Y+7,22,22,10,gcTxt,gcAccent,gcCard);

   int y=Y+45;

   // ESTADO DO MOTOR / DECISAO
   PanelRect("P_ST",X+6,y,W-12,50,gcCard,gcLine);
   PanelRect("P_ST_AC",X+6,y,3,50,accent,accent);
   PanelText("P_ST_L","ESTADO DO MOTOR / DECISAO",L,y+5,7,gcAccent,FONT_UI_B,ANCHOR_LEFT_UPPER);
   string h=head; if(StringLen(h)>62) h=StringSubstr(h,0,62);
   string d=det;  if(StringLen(d)>79) d=StringSubstr(d,0,79);
   PanelText("P_ST_V",h,L,y+18,9,accent,FONT_UI_B,ANCHOR_LEFT_UPPER);
   PanelText("P_ST_D",d,L,y+34,7,gcMuted,FONT_MONO,ANCHOR_LEFT_UPPER);
   y+=56;

   // LEITURA DE MERCADO / REFERENCIA M1
   PanelSection("P_H_MK","LEITURA DE MERCADO / REFERENCIA M1",L,y); y+=11;
   PanelRect("P_MK",X+6,y,W-12,94,gcCard,gcLine);
   int my=y+7;
   color scoreClr=(comb>=InpMinCombinedScore?gcUp:(comb>=InpMinCombinedScore-8?gcWarn:gcMuted));
   string liqShort=liqType; if(StringLen(liqShort)>20) liqShort=StringSubstr(liqShort,0,20);
   color flowClr=(flowSide=="COMPRA"?gcUp:(flowSide=="VENDA"?gcDown:gcMuted));
   PanelRow("P_MK1","TENDENCIA",trend,L,my,innerW,gcTxt); my+=14;
   PanelRow("P_MK2","SCORE COMBINADO",StringFormat("%.0f / min %.0f",comb,InpMinCombinedScore),L,my,innerW,scoreClr); my+=14;
   PanelRow("P_MK3","LIQUIDEZ",StringFormat("%s  %.0f / min %.0f",liqShort,lscore,InpMinEntryLiquidityScore),L,my,innerW,(lscore>=InpMinEntryLiquidityScore?gcUp:gcMuted)); my+=14;
   PanelRow("P_MK4","FLUXO DE VELA C/V",StringFormat("%.0f / %.0f  %s",bf,sf,flowSide),L,my,innerW,flowClr); my+=14;
   PanelRow("P_MK5","SPREAD / ATR",StringFormat("%.0fp / %.1f%%  max %.1f%%",spreadPtsCache,spreadAtrPctCache,CfgMaxSpreadATRPercent()),L,my,innerW,(spreadAtrPctCache<=CfgMaxSpreadATRPercent()?gcTxt:gcDown)); my+=14;
   string extNews=PanelExternalNewsPt();
   PanelRow("P_MK6","NOTICIAS NATIVA / EXTERNA",PanelNativeNewsPt()+" / "+extNews,L,my,innerW,
            (nativeBlocked || gExternalNews.state==EXT_NEWS_SHOCK || gExternalNews.state==EXT_NEWS_FULL_BLOCK || gExternalNews.state==EXT_NEWS_STALE?gcDown:gcTxt));
   y+=100;

   // PIPELINE
   PanelRect("P_PIPE",X+6,y,W-12,28,gcCard,gcLine);
   PanelText("P_PIPE_L","PIPELINE",L,y+5,7,gcAccent,FONT_UI_B,ANCHOR_LEFT_UPPER);
   PanelText("P_PIPE_V","LIQ  >  TEND  >  FLOW  >  SCORE  >  NEWS  >  RISCO  >  PREFLIGHT",R,y+5,7,gcMuted,FONT_MONO,ANCHOR_RIGHT_UPPER);
   y+=34;

   // CANDIDATO / POSICAO
   PanelSection("P_H_PO","CANDIDATO / POSICAO",L,y); y+=11;
   PanelRect("P_PO",X+6,y,W-12,72,gcCard,gcLine);
   int py=y+7;
   const bool has_pos=gBasket.active;
   if(has_pos)
     {
      bool is_buy=(gBasket.direction==POSITION_TYPE_BUY);
      PanelRow("P_PO1","CESTO",StringFormat("%s | %.2f lots | nivel %d/%d",(is_buy?"COMPRA":"VENDA"),gBasket.totalVolume,gBasket.recoveryLevel,CfgMaxRecoveryLevels()),L,py,innerW,(is_buy?gcUp:gcDown)); py+=14;
      PanelRow("P_PO2","PRECO MEDIO / ALVO",DoubleToString(gBasket.averagePrice,_Digits)+" / "+(gLastKnownBasketTP>0.0?DoubleToString(gLastKnownBasketTP,_Digits):"SEM ALVO"),L,py,innerW,gcTxt); py+=14;
      double panelNet=(CfgTrailUnit()==TRAIL_UNIT_MONEY?NetMoneyPnL():gBasket.basketProfit);
      PanelRow("P_PO3","RESULTADO / TRAIL",MoneyText(panelNet)+" / "+(gMoneyTrailActive?MoneyText(gMoneyFloor):"NAO ATIVO"),L,py,innerW,PanelPLColor(panelNet)); py+=14;
      PanelRow("P_PO4","TESE / RECOVERY",PanelRecoveryThesisPt()+" / "+PanelRecoveryPermissionPt(),L,py,innerW,(gContract.thesisState==RECOVERY_THESIS_INVALIDATED?gcDown:gcMuted));
     }
   else
     {
      double pt=SymbolInfoDouble(_Symbol,SYMBOL_POINT);
      double gridPts=(pt>0.0 && atrCache>0.0 ? GetRecoveryDistancePrice(atrCache)/pt : 0.0);
      PanelRow("P_PO1","ESTADO","SEM POSICAO ABERTA",L,py,innerW,gcMuted); py+=14;
      PanelRow("P_PO2","LOTE / MULT / GRID",StringFormat("%.2f | x%.2f | %.0fp",InpInitialLot,InpMultiplier,gridPts),L,py,innerW,gcTxt); py+=14;
      PanelRow("P_PO3","ALVO INICIAL / CESTO",StringFormat("%dp / %dp",InpInitialTPPoints,InpBasketTPPoints),L,py,innerW,gcTxt); py+=14;
      PanelRow("P_PO4","EXPOSICAO MAXIMA",StringFormat("%.2f lots em %d niveis",ProjectedWorstCaseVolume(),InpMaxRecoveryLevels),L,py,innerW,gcMuted);
     }
   y+=78;

   // RESULTADO DO DIA | QUALIDADE ESTATISTICA - duas colunas como NEXUS
   const int gap=6;
   const int colW=(W-18-gap)/2;
   const int leftX=X+6;
   const int rightX=leftX+colW+gap;
   PanelRect("P_RES",leftX,y,colW,92,gcCard,gcLine);
   PanelRect("P_QLT",rightX,y,colW,92,gcCard,gcLine);
   PanelText("P_RES_H","RESULTADO DO DIA",leftX+8,y+5,7,gcAccent,FONT_UI_B,ANCHOR_LEFT_UPPER);
   PanelText("P_QLT_H","QUALIDADE ESTATISTICA",rightX+8,y+5,7,gcAccent,FONT_UI_B,ANCHOR_LEFT_UPPER);

   int ry=y+20;
   int rv=leftX+colW-8;
   PanelText("P_RES1C","LIQUIDO",leftX+8,ry,7,gcMuted,FONT_UI,ANCHOR_LEFT_UPPER);
   PanelText("P_RES1V",MoneyText(gDayNet),rv,ry-1,8,PanelPLColor(gDayNet),FONT_MONO,ANCHOR_RIGHT_UPPER); ry+=13;
   PanelText("P_RES2C","GANHOS",leftX+8,ry,7,gcMuted,FONT_UI,ANCHOR_LEFT_UPPER);
   PanelText("P_RES2V",MoneyText(gDayGrossWin),rv,ry-1,8,gcUp,FONT_MONO,ANCHOR_RIGHT_UPPER); ry+=13;
   PanelText("P_RES3C","PERDAS",leftX+8,ry,7,gcMuted,FONT_UI,ANCHOR_LEFT_UPPER);
   PanelText("P_RES3V",MoneyText(gDayGrossLoss),rv,ry-1,8,(gDayGrossLoss<0?gcDown:gcMuted),FONT_MONO,ANCHOR_RIGHT_UPPER); ry+=13;
   PanelText("P_RES4C","SEMANA / MES",leftX+8,ry,7,gcMuted,FONT_UI,ANCHOR_LEFT_UPPER);
   PanelText("P_RES4V",MoneyText(gWeekProfit)+" / "+MoneyText(gMonthProfit),rv,ry-1,8,PanelPLColor(gMonthProfit),FONT_MONO,ANCHOR_RIGHT_UPPER); ry+=13;
   string meta=(InpDailyProfitTarget>0.0?DoubleToString(gDayNet/InpDailyProfitTarget*100.0,0)+"% de "+DoubleToString(InpDailyProfitTarget,2):"DESLIGADA");
   PanelText("P_RES5C","META",leftX+8,ry,7,gcMuted,FONT_UI,ANCHOR_LEFT_UPPER);
   PanelText("P_RES5V",meta,rv,ry-1,8,gcTxt,FONT_MONO,ANCHOR_RIGHT_UPPER);

   const int totalTrades=gDayWins+gDayLosses;
   const double winrate=(totalTrades>0?(double)gDayWins/(double)totalTrades*100.0:0.0);
   const double avgWin=(gDayWins>0?gDayGrossWin/(double)gDayWins:0.0);
   const double avgLoss=(gDayLosses>0?MathAbs(gDayGrossLoss)/(double)gDayLosses:0.0);
   const double payoff=(avgLoss>1e-8?avgWin/avgLoss:0.0);
   const double expectancy=(totalTrades>0?gDayNet/(double)totalTrades:0.0);
   int qy=y+20;
   int qv=rightX+colW-8;
   PanelText("P_Q1C","ASSERTIVIDADE",rightX+8,qy,7,gcMuted,FONT_UI,ANCHOR_LEFT_UPPER);
   PanelText("P_Q1V",StringFormat("%.1f%%",winrate),qv,qy-1,8,(totalTrades>0?gcTxt:gcMuted),FONT_MONO,ANCHOR_RIGHT_UPPER); qy+=13;
   PanelText("P_Q2C","TRADES",rightX+8,qy,7,gcMuted,FONT_UI,ANCHOR_LEFT_UPPER);
   PanelText("P_Q2V",StringFormat("%dV / %dP",gDayWins,gDayLosses),qv,qy-1,8,gcTxt,FONT_MONO,ANCHOR_RIGHT_UPPER); qy+=13;
   PanelText("P_Q3C","PAYOFF",rightX+8,qy,7,gcMuted,FONT_UI,ANCHOR_LEFT_UPPER);
   PanelText("P_Q3V",(totalTrades>0?DoubleToString(payoff,2):"NAO CALCULADO"),qv,qy-1,8,gcTxt,FONT_MONO,ANCHOR_RIGHT_UPPER); qy+=13;
   PanelText("P_Q4C","EXPECTATIVA / OP",rightX+8,qy,7,gcMuted,FONT_UI,ANCHOR_LEFT_UPPER);
   PanelText("P_Q4V",(totalTrades>0?MoneyText(expectancy):"--"),qv,qy-1,8,PanelPLColor(expectancy),FONT_MONO,ANCHOR_RIGHT_UPPER); qy+=13;
   PanelText("P_Q5C","PIOR MAE",rightX+8,qy,7,gcMuted,FONT_UI,ANCHOR_LEFT_UPPER);
   PanelText("P_Q5V",(gDayWorstMAE>0.0?"-"+DoubleToString(gDayWorstMAE,2):"--"),qv,qy-1,8,(gDayWorstMAE>0.0?gcWarn:gcMuted),FONT_MONO,ANCHOR_RIGHT_UPPER);
   y+=98;

   // GOVERNANCA | NEWS SHIELD - duas colunas.
   PanelRect("P_GOV",leftX,y,colW,86,gcCard,gcLine);
   PanelRect("P_NWS",rightX,y,colW,86,gcCard,gcLine);
   PanelText("P_GOV_H","GOVERNANCA / RISCO",leftX+8,y+5,7,gcAccent,FONT_UI_B,ANCHOR_LEFT_UPPER);
   PanelText("P_NWS_H","NEWS SHIELD",rightX+8,y+5,7,gcAccent,FONT_UI_B,ANCHOR_LEFT_UPPER);

   string shortHash=gCurrentConfigHash; if(StringLen(shortHash)>8) shortHash=StringSubstr(shortHash,0,8);
   int gy=y+20, gv=leftX+colW-8;
   PanelText("P_G1C","CONTRATO / HASH",leftX+8,gy,7,gcMuted,FONT_UI,ANCHOR_LEFT_UPPER);
   PanelText("P_G1V",(gContract.active?"CONGELADO ":"NENHUM ")+shortHash,gv,gy-1,8,(gContract.active?gcAccent:gcMuted),FONT_MONO,ANCHOR_RIGHT_UPPER); gy+=13;
   PanelText("P_G2C","EXPOSICAO",leftX+8,gy,7,gcMuted,FONT_UI,ANCHOR_LEFT_UPPER);
   PanelText("P_G2V",StringFormat("%.2f / proj %.2f",gBasket.totalVolume,gProjectedExposure),gv,gy-1,8,gcTxt,FONT_MONO,ANCHOR_RIGHT_UPPER); gy+=13;
   PanelText("P_G3C","MARGEM",leftX+8,gy,7,gcMuted,FONT_UI,ANCHOR_LEFT_UPPER);
   PanelText("P_G3V",StringFormat("%.0f%% / proj %.0f%%",AccountInfoDouble(ACCOUNT_MARGIN_LEVEL),gProjectedMarginLevel),gv,gy-1,8,(gProjectedMarginLevel>0.0 && gProjectedMarginLevel<CfgMinMarginLevelPct()?gcDown:gcTxt),FONT_MONO,ANCHOR_RIGHT_UPPER); gy+=13;
   PanelText("P_G4C","CATASTROFICA",leftX+8,gy,7,gcMuted,FONT_UI,ANCHOR_LEFT_UPPER);
   PanelText("P_G4V",PanelCatastrophicPt(),gv,gy-1,8,(gCatastrophicProtectionFailed?gcDown:gcMuted),FONT_MONO,ANCHOR_RIGHT_UPPER); gy+=13;
   PanelText("P_G5C","PERSIST. / TELEMETRIA",leftX+8,gy,7,gcMuted,FONT_UI,ANCHOR_LEFT_UPPER);
   PanelText("P_G5V",PanelPersistencePt()+" / "+(gTelemetryHealthy?"OK":"ERRO"),gv,gy-1,8,(!gTelemetryHealthy || gPersistenceState==PERSIST_MISMATCH?gcDown:gcMuted),FONT_MONO,ANCHOR_RIGHT_UPPER);

   string nsReason="",nsReason2="";
   bool extBuy=LUMPRO_ExternalNewsAllowsDirection(1,nsReason);
   bool extSell=LUMPRO_ExternalNewsAllowsDirection(-1,nsReason2);
   bool l0Allowed=(extBuy || extSell);
   bool recAllowed=true;
   if(gBasket.active)
     {
      string rr="";
      recAllowed=LUMPRO_ExternalNewsAllowsDirection(gBasket.direction==POSITION_TYPE_BUY?1:-1,rr);
     }

   int ny=y+20, nv=rightX+colW-8;
   PanelText("P_N1C","CALENDARIO",rightX+8,ny,7,gcMuted,FONT_UI,ANCHOR_LEFT_UPPER);
   PanelText("P_N1V",PanelNativeNewsPt(),nv,ny-1,8,(gNewsState==NEWS_BLOCKED || gNewsState==NEWS_UNAVAILABLE?gcDown:gcTxt),FONT_MONO,ANCHOR_RIGHT_UPPER); ny+=13;
   PanelText("P_N2C","EXTERNA",rightX+8,ny,7,gcMuted,FONT_UI,ANCHOR_LEFT_UPPER);
   PanelText("P_N2V",PanelExternalNewsPt(),nv,ny-1,8,(gExternalNews.state==EXT_NEWS_UNAVAILABLE || gExternalNews.state==EXT_NEWS_STALE?gcDown:gcTxt),FONT_MONO,ANCHOR_RIGHT_UPPER); ny+=13;
   PanelText("P_N3C","SEVERIDADE / CONF.",rightX+8,ny,7,gcMuted,FONT_UI,ANCHOR_LEFT_UPPER);
   PanelText("P_N3V",IntegerToString(gExternalNews.severity)+" / "+DoubleToString(gExternalNews.confidence,2),nv,ny-1,8,gcTxt,FONT_MONO,ANCHOR_RIGHT_UPPER); ny+=13;
   PanelText("P_N4C","HIPOTESE / MERCADO",rightX+8,ny,7,gcMuted,FONT_UI,ANCHOR_LEFT_UPPER);
   PanelText("P_N4V",(gExternalNews.potentialDirection!=""?gExternalNews.potentialDirection:"NENHUMA")+" / "+(gExternalNews.marketConfirmation?"CONFIRMADO":"AGUARDA"),nv,ny-1,8,(gExternalNews.marketConfirmation?gcUp:gcMuted),FONT_MONO,ANCHOR_RIGHT_UPPER); ny+=13;
   PanelText("P_N5C","PERMISSAO L0 / REC.",rightX+8,ny,7,gcMuted,FONT_UI,ANCHOR_LEFT_UPPER);
   PanelText("P_N5V",(l0Allowed?"LIBERA":"BLOQ")+" / "+(gBasket.active?(recAllowed?"LIBERA":"BLOQ"):"N/A"),nv,ny-1,8,(!l0Allowed || (gBasket.active && !recAllowed)?gcDown:gcUp),FONT_MONO,ANCHOR_RIGHT_UPPER);
   y+=92;

   // Pequeno campo explicativo: mostra o que o feed externo realmente viu.
   // Nao altera score, sinal, bloqueios ou qualquer autoridade operacional.
   PanelRect("P_EXT_SEEN",X+6,y,W-12,38,gcCard,gcLine);
   PanelText("P_EXT_FEEDS_C","FEEDS",L,y+5,7,gcAccent,FONT_UI_B,ANCHOR_LEFT_UPPER);
   string providerLine=LUMPRO_DirectProvidersPanelLine();
   if(StringLen(providerLine)>67) providerLine=StringSubstr(providerLine,0,64)+"...";
   PanelText("P_EXT_FEEDS_V",providerLine,R,y+4,7,gcMuted,FONT_MONO,ANCHOR_RIGHT_UPPER);

   PanelText("P_EXT_SEEN_C","EXTERNA VIU",L,y+19,7,gcAccent,FONT_UI_B,ANCHOR_LEFT_UPPER);
   string extSeen=PanelExternalNewsSummaryPt();
   if(StringLen(extSeen)>67) extSeen=StringSubstr(extSeen,0,64)+"...";
   color extSeenClr=gcMuted;
   if(gExternalNews.state==EXT_NEWS_WATCH || gExternalNews.state==EXT_NEWS_CAUTION || gExternalNews.state==EXT_NEWS_DIRECTIONAL_WATCH) extSeenClr=gcWarn;
   if(gExternalNews.state==EXT_NEWS_BLOCK_LONG || gExternalNews.state==EXT_NEWS_BLOCK_SHORT || gExternalNews.state==EXT_NEWS_FULL_BLOCK || gExternalNews.state==EXT_NEWS_SHOCK || gExternalNews.state==EXT_NEWS_UNAVAILABLE || gExternalNews.state==EXT_NEWS_STALE) extSeenClr=gcDown;
   PanelText("P_EXT_SEEN_V",extSeen,R,y+18,7,extSeenClr,FONT_MONO,ANCHOR_RIGHT_UPPER);
   y+=42;

   // Rodape operacional: clocks + identidade de run sem criar outro bloco alto.
   UpdateClock();
   PanelText("P_FOOT_RUN","RUN "+gRunID+" | CSV "+gCurrentCsvPart,R,Y+CLOCK_Y_FULL,6,gcMuted,FONT_MONO,ANCHOR_RIGHT_UPPER);

   // BOTOES - quatro em uma unica linha, como no painel NEXUS.
   const int by=Y+600;
   const int bgap=5;
   const int bw=(W-12-(3*bgap))/4;
   int bx=X+6;
   PanelButton("BTN_CSV","EXPORTAR CSV",bx,by,bw,26,7,gcTxt,gcLine,gcCardAlt); bx+=bw+bgap;
   PanelButton("BTN_CACHE","LIMPAR CACHE",bx,by,bw,26,7,gcTxt,gcLine,gcCardAlt); bx+=bw+bgap;
   PanelButton("BTN_PAUSE",(gUserEntryPause?"RETOMAR":"PAUSAR ENTRADAS"),bx,by,bw,26,7,gcTxt,gcAccent,gcAccentDk); bx+=bw+bgap;
   PanelButton("BTN_CLOSE",(gUserCloseConfirmArmed?"CONFIRMAR":"FECHAR CESTO"),bx,by,bw,26,7,
               (has_pos?gcTxt:gcMuted),(gUserCloseConfirmArmed?gcDown:gcLine),gcCardAlt);
   ObjectSetInteger(0,PFX+"BTN_CLOSE",OBJPROP_SELECTABLE,has_pos);

   if(gCsvBtnUntil>0 && TimeCurrent()<=gCsvBtnUntil)
     {
      string csvBtn=gCsvBtnFeedback;
      bool erro=(StringFind(csvBtn,"ERRO")>=0);
      ObjectSetString(0,PFX+"BTN_CSV",OBJPROP_TEXT,csvBtn);
      ObjectSetInteger(0,PFX+"BTN_CSV",OBJPROP_COLOR,(erro?gcDown:gcUp));
      ObjectSetInteger(0,PFX+"BTN_CSV",OBJPROP_BORDER_COLOR,(erro?gcDown:gcUp));
     }

   if(gUserCloseConfirmArmed && TimeCurrent()>gUserCloseConfirmUntil)
      gUserCloseConfirmArmed=false;

   ChartRedraw(0);
  }

//+------------------------------------------------------------------+
//| End of file                                                      |
//+------------------------------------------------------------------+
