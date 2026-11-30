//+------------------------------------------------------------------+
//|             LiquidityFlow_Recovery_XAUUSD_M1_v1_12_RC2.mq5              |
//|   Liquidity + Candle Flow Entry + Governed Recovery EA          |
//|                                                                  |
//|   v1.120 FINAL - TRUE NET MONEY TRAILING + FINAL TELEMETRY       |
//|   Baseline preservada: v1_09. Motor L0 EMA200+Liquidity+Flow+    |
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
//|                                                                  |
//|   NAO ALTERADO: motor L0 EMA200+Liquidity+Flow+Dominance+Score,  |
//|   thresholds, multiplicador, max recovery e geometria do grid.   |
//|   MONEY trailing usa NetMoneyPnL; recovery mantem thesis guard.  |
//|                                                                  |
//|   ATENCAO: este arquivo NAO foi compilado neste ambiente         |
//|   (nao ha MetaEditor aqui). Compile no MetaEditor antes de usar. |
//+------------------------------------------------------------------+
#property copyright "ZanonTrader Quant Engineering"
#property version   "1.120"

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


// v1.11-RC1 - estados de engenharia fail-safe.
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

enum ENUM_RECOVERY_RISK_CAP_MODE
  {
   RECOVERY_RISK_CAP_MONEY = 0,
   RECOVERY_RISK_CAP_EQUITY_PERCENT = 1
  };

// v1.09 - unidade do trailing.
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
// v1.10 - piso e teto do grid. Sem piso, o ATR baixo da madrugada faz o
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
// v1.10 - espaco minimo ate o stop do cesto, medido em GRIDS.
// Uma perna nova so faz sentido se o preco ainda tiver espaco para
// percorrer pelo menos 1 grid antes do stop disparar. Sem isso a perna
// nao recupera nada: so aumenta a exposicao e acelera a batida.
input double   InpMinStopRoomGrids               = 1.0;                 // Espaco minimo ate o stop (em grids)
input double   InpMaxAccountFloatingLossPct      = 12.0;            // Piso de equity da CONTA (% | 0 = off)
input int      InpPostEmergencyCooldownSeconds   = 300;            // Pausa apos stop de emergencia (segundos)

// v1.11-RC1 - quando o Basket Stop operacional estiver OFF, recoveries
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


input group "=== Diagnostico / Painel ==="
input bool     InpVerboseLogs                    = true;           // Log detalhado
input bool     InpShowPanel                      = true;           // Mostrar painel
input int      InpPanelX                         = 12;             // Painel: posicao X
input int      InpPanelY                         = 14;             // Painel: posicao Y
input ENUM_PANEL_THEME InpPanelTheme             = PANEL_THEME_GRAPHITE; // Painel: tema de cores
input color    InpCustomAccent                   = C'0,214,255';   // Painel: cor de destaque (so no tema CUSTOM)
input bool     InpPanelStartMinimized            = false;          // Painel: iniciar recolhido
input int      InpExportDays                     = 7;              // CSV: quantos dias exportar

input group "=== Telemetria CSV (v1.11) ==="
// Grava 3 arquivos por dia em MQL5\\Files\\<pasta>\\:
//   _bars.csv    1 linha por vela M1 - contexto completo de mercado
//   _events.csv  1 linha por evento  - ordens, bloqueios, stops
//   _baskets.csv 1 linha por cesto   - resumo com contexto de entrada
input bool     InpEnableCsvTelemetry             = true;           // Ligar telemetria CSV
input bool     InpCsvBarsEveryBar                = true;           // Gravar 1 linha por vela
input string   InpCsvFolder                      = "LFR";          // Subpasta em MQL5\\Files
input int      InpCsvLiveIntervalSec             = 10;             // Linha extra a cada X seg com posicao aberta (0=off)


#define LFR_MAX_LEGS 16
#define LFR_STATE_SCHEMA 1122
#define LFR_EA_VERSION "1.120"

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

// v1.11 - fotografia do mercado na vela fechada. Fonte unica para o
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

// v1.08 (B6) - guarda anti-duplicacao de ordem.
// O terminal pode nao ter registrado a posicao recem aberta quando
// RefreshBasketState() roda logo apos o envio. Sem esta guarda, worstEntry
// e recoveryLevel ficam defasados e o mesmo nivel de grid pode ser enviado
// duas vezes no tick seguinte.
int       gExpectedPositions = 0;
datetime  gOrderSentTime     = 0;

// v1.08 - cache do resultado do dia (bruto ganho / bruto perdido / liquido)
double    gDayGrossWin   = 0.0;
double    gDayGrossLoss  = 0.0;
double    gDayNet        = 0.0;
int       gDayWins       = 0;
int       gDayLosses     = 0;
datetime  gDayStatsRefresh = 0;
double    gWeekProfit  = 0.0;
double    gMonthProfit = 0.0;
datetime  gPeriodRefresh = 0;

// v1.12 - diagnostico da telemetria (aparece no painel)
long      gCsvRows        = 0;
int       gCsvErrors      = 0;
int       gCsvLastError   = 0;
datetime  gCsvLastErrLog  = 0;
datetime  gCsvLastLive    = 0;
string    gCsvBtnFeedback = "";
datetime  gCsvBtnUntil    = 0;
double    gDayWorstMAE     = 0.0;   // pior excursao adversa fechada no dia

// v1.09 - controles manuais do painel (padrao PDA)
bool      gUserEntryPause        = false;
bool      gUserCloseConfirmArmed = false;
datetime  gUserCloseConfirmUntil = 0;

ENUM_ORDER_TYPE_FILLING gFillingMode = ORDER_FILLING_IOC;

// v1.11-RC1 - autoridade congelada do basket e estado persistente.
BasketContractSnapshot gContract;
BasketLegRecord        gLegs[LFR_MAX_LEGS];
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


// Execucao aceita pelo servidor, mas ainda sem pos-condicao comprovada.
bool          gExecutionPending=false;
bool          gPendingInitial=false;
int           gPendingDirection=0;
int           gPendingPositionsBefore=0;
double        gPendingRequestedVolume=0.0;
datetime      gPendingSentTime=0;
ulong         gPendingDealTicket=0;
SignalContext gPendingSignal;


string    PFX = "LFR_PANEL_";

// v1.08 - estado do painel (recolhido / expandido)
bool      gPanelMinimized   = false;
bool      gPanelForceRedraw = false;

// v1.08 - motor de diagnostico do painel (o que esta acontecendo / aguardando)
string    gSetupHead   = "INICIANDO";
string    gSetupDetail = "";
int       gSetupLevel  = 0;   // 0=neutro  1=aguardando  2=bloqueado  3=pronto/ativo

//--- geometria do painel (a soma dos blocos tem que bater com PANEL_H_FULL)
#define PANEL_W       440
#define PANEL_H_FULL  756
#define PANEL_H_MIN   96
#define CLOCK_Y_FULL  674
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

// v1.11-RC1 - contrato/persistencia/reconciliacao/confirmacao.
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





//+------------------------------------------------------------------+
//| v1.11-RC1 - Contrato congelado / persistencia / pos-condicoes    |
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
   return StringFormat("%08X",Fnv1a32(s));
  }

string StateFileName()
  {
   string srv=AccountInfoString(ACCOUNT_SERVER);
   StringReplace(srv,"\\","_"); StringReplace(srv,"/","_"); StringReplace(srv,":","_"); StringReplace(srv," ","_");
   string sym=_Symbol; StringReplace(sym,"/","_"); StringReplace(sym,"\\","_");
   return StringFormat("LFR_STATE_%I64d_%s_%s_%I64u.dat",AccountInfoInteger(ACCOUNT_LOGIN),srv,sym,InpMagicNumber);
  }

string SafeField(string s)
  { StringReplace(s,"|","_"); StringReplace(s,"\r","_"); StringReplace(s,"\n","_"); return s; }

void CaptureOpenLegs()
  {
   gLegCount=0;
   for(int i=0;i<LFR_MAX_LEGS;i++) ZeroMemory(gLegs[i]);
   for(int i=0;i<PositionsTotal() && gLegCount<LFR_MAX_LEGS;i++)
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
   payload+="LEGS|"+IntegerToString(gLegCount)+"\n";
   for(int i=0;i<gLegCount;i++)
      payload+="LEG|"+IntegerToString(gLegs[i].level)+"|"+StringFormat("%I64u",gLegs[i].ticket)+"|"+StringFormat("%I64d",gLegs[i].positionId)+"|"+StringFormat("%I64u",gLegs[i].dealTicket)+"|"+
               IntegerToString((int)gLegs[i].direction)+"|"+DoubleToString(gLegs[i].volume,10)+"|"+DoubleToString(gLegs[i].fillPrice,10)+"|"+StringFormat("%I64d",(long)gLegs[i].fillTime)+"\n";

   uint sum=Fnv1a32(payload);
   string content="LFR_STATE|"+IntegerToString(LFR_STATE_SCHEMA)+"|"+StringFormat("%08X",sum)+"\n"+payload;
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
   if(n<5) { gPersistenceState=PERSIST_MISMATCH; return false; }
   string hdr[]; int hn=StringSplit(lines[0],'|',hdr);
   if(hn<3 || hdr[0]!="LFR_STATE" || (int)StringToInteger(hdr[1])!=LFR_STATE_SCHEMA) { gPersistenceState=PERSIST_MISMATCH; return false; }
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

   int li=4; string lh[]; int lhn=StringSplit(lines[li],'|',lh); int expected=(lhn>=2 && lh[0]=="LEGS" ? (int)StringToInteger(lh[1]) : 0); li++;
   for(int i=0;i<expected && li<n && i<LFR_MAX_LEGS;i++,li++)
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
   gContract.eaVersion=LFR_EA_VERSION; gContract.configHash=gCurrentConfigHash;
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
   ulong pt=0; double fp=0.0,fv=0.0; long pid=0;
   bool confirmed=ConfirmTradeFill(gPendingDealTicket,gPendingDirection,gPendingRequestedVolume,pt,fp,fv,pid);
   if(!confirmed && (TimeCurrent()-gPendingSentTime)<=10) return;
   if(!confirmed)
     {
      gPersistenceState=PERSIST_MISMATCH; gLastPrimaryBlockReason="EXECUTION_POSTCONDITION_UNRESOLVED";
      LogEvent("STATE_MISMATCH","Reason=EXECUTION_POSTCONDITION_UNRESOLVED | Deal="+StringFormat("%I64u",gPendingDealTicket));
      gExecutionPending=false; return;
     }
   gLastOrderFailureTime=0; gLastOrderFailurePrimaryReason="";
   if(gPendingInitial)
     {
      if(!FreezeBasketContractFromConfirmedL0(gPendingDealTicket,pt,fp,fv)) { gExecutionPending=false; return; }
      LogEvent("INITIAL_DEAL_CONFIRMED","Deal="+StringFormat("%I64u",gPendingDealTicket)+" | Position="+StringFormat("%I64u",pt)+" | Fill="+DoubleToString(fp,_Digits)+" | Volume="+DoubleToString(fv,2));
     }
   else
     {
      if(!gContract.active) { gPersistenceState=PERSIST_MISMATCH; gLastPrimaryBlockReason="RECOVERY_WITHOUT_CONTRACT"; gExecutionPending=false; return; }
      gContract.recoveryLevel++;
      gContract.lastRecovery=TimeCurrent(); gBasket.recoveryLevel=gContract.recoveryLevel; gBasket.lastRecovery=gContract.lastRecovery;
      LogEvent("RECOVERY_DEAL_CONFIRMED","Deal="+StringFormat("%I64u",gPendingDealTicket)+" | Position="+StringFormat("%I64u",pt)+" | Fill="+DoubleToString(fp,_Digits)+" | Volume="+DoubleToString(fv,2)+" | Level="+IntegerToString(gContract.recoveryLevel));
      PersistBasketState("RECOVERY_CONFIRMED");
     }
   gExecutionPending=false; gExpectedPositions=0; gOrderSentTime=0;
   RefreshBasketState();
   if(!ApplyCatastrophicBrokerProtection(gPendingInitial?"L0_FILL":"RECOVERY_FILL"))
     {
      gCatastrophicProtectionFailed=true; gContract.catastrophicConfirmed=false; PersistBasketState("CATASTROPHIC_FAILED");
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
   if(!enabled) { gNewsState=NEWS_CLEAR; return gNewsState; }
   bool tester=(bool)MQLInfoInteger(MQL_TESTER); bool bypass=(gContract.active?gContract.testerAllowNewsBypass:InpTesterAllowNewsBypass);
   if(tester)
     {
      if(bypass) { gNewsState=NEWS_CLEAR; return gNewsState; }
      gNewsState=NEWS_UNAVAILABLE; return gNewsState;
     }
   datetime now=TimeTradeServer(); if(now<=0) now=TimeCurrent();
   if(gLastNewsCheck>0 && (now-gLastNewsCheck)<15) { name=gCachedNewsName; currency=gCachedNewsCurrency; when=gCachedNewsTime; return gNewsState; }
   gLastNewsCheck=now; gCachedNewsBlocked=false; gCachedNewsName=""; gCachedNewsCurrency=""; gCachedNewsTime=0; gNewsState=NEWS_CLEAR;
   string currencies[3]; currencies[0]=SymbolInfoString(_Symbol,SYMBOL_CURRENCY_BASE); currencies[1]=SymbolInfoString(_Symbol,SYMBOL_CURRENCY_PROFIT); currencies[2]=SymbolInfoString(_Symbol,SYMBOL_CURRENCY_MARGIN);
   bool anyQuery=false;
   int beforeMin=(gContract.active?gContract.minutesBeforeNews:InpMinutesBeforeNews); int afterMin=(gContract.active?gContract.minutesAfterNews:InpMinutesAfterNews); ENUM_CALENDAR_EVENT_IMPORTANCE imp=(gContract.active?gContract.minNewsImportance:InpMinNewsImportance);
   for(int c=0;c<3;c++)
     {
      string cur=currencies[c]; if(cur=="")continue; bool dup=false; for(int j=0;j<c;j++)if(currencies[j]==cur){dup=true;break;} if(dup)continue;
      MqlCalendarValue values[]; ResetLastError(); int total=CalendarValueHistory(values,now-afterMin*60,now+beforeMin*60,"",cur);
      if(total<0) { gNewsState=NEWS_UNAVAILABLE; continue; }
      anyQuery=true;
      for(int i=0;i<total;i++)
        { MqlCalendarEvent ev; if(!CalendarEventById(values[i].event_id,ev))continue; if(ev.time_mode!=CALENDAR_TIMEMODE_DATETIME || ev.importance<imp)continue; datetime t=values[i].time; if(now<t-beforeMin*60 || now>t+afterMin*60)continue;
          if(!gCachedNewsBlocked || MathAbs((double)(t-now))<MathAbs((double)(gCachedNewsTime-now))) { gCachedNewsBlocked=true; gCachedNewsName=ev.name; gCachedNewsCurrency=cur; gCachedNewsTime=t; } }
     }
   if(!anyQuery && gNewsState==NEWS_UNAVAILABLE) { name="CALENDAR_UNAVAILABLE"; return gNewsState; }
   if(gCachedNewsBlocked) gNewsState=NEWS_BLOCKED; else if(gNewsState!=NEWS_UNAVAILABLE) gNewsState=NEWS_CLEAR;
   name=gCachedNewsName; currency=gCachedNewsCurrency; when=gCachedNewsTime; return gNewsState;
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
   if(!PositionSelectByTicket(ticket)) return true;
   double before=PositionGetDouble(POSITION_VOLUME); if(before<=0.0) return true;
   LogEvent("POSITION_CLOSE_REQUEST","Ticket="+StringFormat("%I64u",ticket)+" | Reason="+reason+" | VolumeBefore="+DoubleToString(before,2));
   ResetLastError(); bool local=trade.PositionClose(ticket,(gContract.active?gContract.deviationPoints:InpDeviationPoints)); uint rc=trade.ResultRetcode();
   if(!local || !TradeRetcodeSuccess(rc))
     { LogEvent("POSITION_CLOSE_FAILED","Ticket="+StringFormat("%I64u",ticket)+" | Reason="+reason+" | Retcode="+IntegerToString((int)rc)+" | Comment="+trade.ResultRetcodeDescription()); return false; }
   bool exists=PositionSelectByTicket(ticket);
   if(!exists) { LogEvent("POSITION_CLOSE_CONFIRMED","Ticket="+StringFormat("%I64u",ticket)+" | Reason="+reason+" | Remaining=0"); return true; }
   double after=PositionGetDouble(POSITION_VOLUME);
   if(after<before-1e-10)
     { LogEvent("POSITION_CLOSE_PARTIAL_CONFIRMED","Ticket="+StringFormat("%I64u",ticket)+" | Reason="+reason+" | Remaining="+DoubleToString(after,2)); return false; }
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
      Print("LFR | EVENT=INIT_FAILED | Reason=SYMBOL_NOT_ALLOWED | Symbol=",_Symbol," | Allowed=",InpAllowedSymbol);
      return INIT_FAILED;
     }

   if(_Period != PERIOD_M1)
     {
      Print("LFR | EVENT=INIT_FAILED | Reason=TIMEFRAME_NOT_M1 | Period=",EnumToString((ENUM_TIMEFRAMES)_Period));
      return INIT_FAILED;
     }

   ENUM_ACCOUNT_MARGIN_MODE marginMode=(ENUM_ACCOUNT_MARGIN_MODE)AccountInfoInteger(ACCOUNT_MARGIN_MODE);
   if(marginMode != ACCOUNT_MARGIN_MODE_RETAIL_HEDGING)
     {
      Print("LFR | EVENT=INIT_FAILED | Reason=HEDGING_ACCOUNT_REQUIRED | MarginMode=",EnumToString(marginMode));
      return INIT_FAILED;
     }

   if(InpInitialLot<=0.0 || InpMultiplier<1.0 || InpMaxRecoveryLevels<0)
     {
      Print("LFR | EVENT=INIT_FAILED | Reason=INVALID_INPUTS");
      return INIT_PARAMETERS_INCORRECT;
     }

   if(InpBasketStopMode==BASKET_STOP_EQUITY_PERCENT && InpBasketStopPercent<=0.0)
     {
      Print("LFR | EVENT=INIT_FAILED | Reason=INVALID_BASKET_STOP_PERCENT");
      return INIT_PARAMETERS_INCORRECT;
     }
   if(InpBasketStopMode==BASKET_STOP_MONEY && InpBasketStopMoney<=0.0)
     {
      Print("LFR | EVENT=INIT_FAILED | Reason=INVALID_BASKET_STOP_MONEY");
      return INIT_PARAMETERS_INCORRECT;
     }
   if(InpBasketStopMode==BASKET_STOP_POINTS_FROM_WORST && InpBasketStopPoints<=0)
     {
      Print("LFR | EVENT=INIT_FAILED | Reason=INVALID_BASKET_STOP_POINTS");
      return INIT_PARAMETERS_INCORRECT;
     }

   if(InpInitialTPPoints<=0 || InpBasketTPPoints<=0)
     {
      Print("LFR | EVENT=INIT_FAILED | Reason=INVALID_TAKE_PROFIT");
      return INIT_PARAMETERS_INCORRECT;
     }
   if(InpUseDynamicTrailing &&
      (InpTrailingActivationPoints<=0 || InpTrailingPoints<=0 || InpTrailingStepPoints<=0))
     {
      Print("LFR | EVENT=INIT_FAILED | Reason=INVALID_SINGLE_DYNAMIC_TRAILING");
      return INIT_PARAMETERS_INCORRECT;
     }
   if(InpUseBasketDynamicTrailing &&
      (InpBasketTrailActivationPoints<=0 || InpBasketTrailingPoints<=0 || InpBasketTrailingStepPoints<=0))
     {
      Print("LFR | EVENT=INIT_FAILED | Reason=INVALID_BASKET_DYNAMIC_TRAILING");
      return INIT_PARAMETERS_INCORRECT;
     }
   if(InpMinLockPoints<0)
     {
      Print("LFR | EVENT=INIT_FAILED | Reason=INVALID_MIN_LOCK_POINTS");
      return INIT_PARAMETERS_INCORRECT;
     }

   // CORRECAO B1: um unico filling mode para OrderCheck e para o envio real.
   gFillingMode=GetFillingMode();
   gCurrentConfigHash=BuildCurrentConfigHash();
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
      Print("LFR | EVENT=INIT_FAILED | Reason=INDICATOR_HANDLE_FAILED | Error=",GetLastError());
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
     {
      CreatePanel();
      // Relogio de 1s: sem timer ele so andaria quando chegasse tick.
      EventSetTimer(1);
     }
   if(InpUseNewsFilter && (bool)MQLInfoInteger(MQL_TESTER))
      LogEvent(InpTesterAllowNewsBypass?"TESTER_NEWS_BYPASS_EXPLICIT":"TESTER_NEWS_FILTER_UNAVAILABLE",
               InpTesterAllowNewsBypass?"NEWS_PARITY_NOT_VALIDATED":"FailClosed=true");

   gState=STATE_INIT;
   UpdateState();

   LogEvent("CONFIG",
            "Version=1.11-RC1 | ConfigHash="+gCurrentConfigHash+" | TrendMode="+EnumToString(InpTrendFilterMode)+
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

   //--- v1.12: prova a escrita do CSV no arranque. Se a pasta ou o
   // nome estiverem errados, o erro aparece agora, nao dias depois.
   if(InpEnableCsvTelemetry)
     {
      CaptureMarketSnapshot();
      RefreshPeriodStats(true);
      bool okCsv=CsvEventRow2("EA_INICIADO","teste de escrita");
      LogEvent(okCsv?"CSV_TELEMETRIA_OK":"CSV_TELEMETRIA_FALHOU",
               "Pasta="+TerminalInfoString(TERMINAL_DATA_PATH)+"\\MQL5\\Files\\"+InpCsvFolder+
               " | Bars="+CsvFile("bars")+
               " | Erro="+IntegerToString(gCsvLastError));
     }

   LogEvent("EA_INITIALIZED","CurrentOpenBarUsed=false | FutureDataUsed=false");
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
   if(!InpShowPanel) return;
   UpdateClock();
   ChartRedraw(0);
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
         Print("LFR | CSV EXPORTADO | ",rows," linhas | ",path);
      // O Alert e' proposital: sem ele o usuario clica e nao sabe se
      // funcionou, que foi exatamente o que aconteceu na v1.11.
         Alert("LFR: CSV exportado\n",rows," linhas\n",path);
        }
      else
        {
         gCsvBtnFeedback="CSV ERRO "+IntegerToString(gCsvLastError);
         Print("LFR | FALHA AO EXPORTAR CSV | erro=",gCsvLastError," - ver aba Experts");
         Alert("LFR: falha ao exportar CSV. Erro ",gCsvLastError,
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
        { gCsvLastLive=nowT; CsvBarRow("LIVE",StateToString(gState)); }
     }

   bool newBar=IsNewBar();
   if(newBar)
     {
      if(!RefreshIndicators()) { UpdatePanel(); return; }
      if(InpVerboseLogs) LogEvent("NEW_BAR","Bar="+TimeToString(iTime(_Symbol,PERIOD_M1,1),TIME_DATE|TIME_MINUTES)+" | CurrentOpenBarUsed=false | FutureDataUsed=false");
      CaptureMarketSnapshot(); RefreshPeriodStats();
      if(gBasket.active) EvaluateRecoveryThesisOnClosedBar();
      string csvDecisao="AGUARDA",csvMotivo="";
      double atr=(ArraySize(gATR)>1 ? gATR[1] : 0.0);
      if(atr>0.0 && !gBasket.active && gPersistenceState!=PERSIST_MISMATCH)
        {
         SignalContext sig; ResetSignal(sig);
         if(BuildInitialSignal(sig))
           {
            string blockReason="";
            if(CanOpenNewBasket(sig,blockReason))
              {
               csvDecisao="ENTRADA"; csvMotivo=(sig.direction>0?"BUY":"SELL");
               LogEvent("SIGNAL_APPROVED","Direction="+(sig.direction>0?"BUY":"SELL")+" | Liquidity="+sig.liquidityType+" | Level="+DoubleToString(sig.liquidityLevel,_Digits)+" | LiquidityScore="+DoubleToString(sig.liquidityScore,1)+" | BuyFlow="+DoubleToString(sig.buyFlowScore,1)+" | SellFlow="+DoubleToString(sig.sellFlowScore,1)+" | Combined="+DoubleToString(sig.combinedScore,1)+" | CurrentOpenBarUsed=false | FutureDataUsed=false");
               SendInitialOrder(sig);
              }
            else { csvDecisao="BLOQUEADO"; csvMotivo=blockReason; LogEvent("SIGNAL_REJECTED","Reason="+blockReason+" | Direction="+(sig.direction>0?"BUY":"SELL")+" | Combined="+DoubleToString(sig.combinedScore,1)); }
           }
         else { csvDecisao="SEM_SETUP"; csvMotivo=gSetupHead; }
        }
      else if(gBasket.active) { csvDecisao="EM_GESTAO"; csvMotivo=StateToString(gState); }
      else if(gPersistenceState==PERSIST_MISMATCH) { csvDecisao="BLOQUEADO"; csvMotivo="BASKET_STATE_MISMATCH"; }
      CsvBarRow(csvDecisao,csvMotivo);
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
   if(!wasActive) { gBasket.maxAdverseExcursion=0.0; gBasket.maxFavorableExcursion=0.0; if(!gContract.active) { gBasket.basketStart=firstTime; gBasket.basketId=(ulong)TimeCurrent(); } }
   else { gBasket.maxAdverseExcursion=oldMAE; gBasket.maxFavorableExcursion=oldMFE; }
   if(gBasket.basketProfit<0.0 && -gBasket.basketProfit>gBasket.maxAdverseExcursion) gBasket.maxAdverseExcursion=-gBasket.basketProfit;
   if(gBasket.basketProfit>0.0 && gBasket.basketProfit>gBasket.maxFavorableExcursion) gBasket.maxFavorableExcursion=gBasket.basketProfit;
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
//| v1.08 - GetDayPnLBreakdown                                        |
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
//| v1.08 (B6) - guarda anti-duplicacao.                              |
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
//| v1.09 - SESSAO DO SIMBOLO                                         |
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
//| v1.11 - LUCRO DA SEMANA E DO MES                                  |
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
//| v1.11 - TELEMETRIA CSV                                            |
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
   datetime srv=TimeTradeServer(); if(srv<=0) srv=TimeCurrent();
   string d=TimeToString(srv,TIME_DATE);      // 2026.08.28
   StringReplace(d,".","-");                  // 2026-08-28
   string sym=CsvSanitize(_Symbol);
   string fld=CsvSanitize(InpCsvFolder);
   if(fld=="") fld="LFR";
   return StringFormat("%s\\%s_%s_%I64u_%s.csv",fld,d,sym,InpMagicNumber,kind);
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
//| CORRECAO v1.12: a versao anterior abria com FILE_READ|FILE_WRITE. |
//| No MT5 essa combinacao NAO cria arquivo novo - ela falha com      |
//| 5019 quando o arquivo ainda nao existe, e como a primeira         |
//| gravacao do dia e' sempre num arquivo novo, NADA era gravado.     |
//| Agora: arquivo novo -> FILE_WRITE (cria); existente -> READ|WRITE |
//| com seek no fim.                                                  |
//+------------------------------------------------------------------+
bool CsvWrite(string kind,string header,string line)
  {
   if(!InpEnableCsvTelemetry) return false;

   string fn=CsvFile(kind);
   bool existe=FileIsExist(fn);

   ResetLastError();
   int h;
   if(!existe) h=FileOpen(fn,FILE_WRITE|FILE_TXT|FILE_ANSI);
   else        h=FileOpen(fn,FILE_READ|FILE_WRITE|FILE_TXT|FILE_ANSI);

   if(h==INVALID_HANDLE)
     {
      int err=GetLastError();
      gCsvErrors++;
      gCsvLastError=err;
      // A PRIMEIRA falha sempre e' logada: silenciar a primeira e' o
      // motivo de um problema de telemetria passar dias despercebido.
      if(gCsvErrors==1 || gCsvLastErrLog==0 || (TimeCurrent()-gCsvLastErrLog)>=300)
        {
         gCsvLastErrLog=TimeCurrent();
         LogEvent("CSV_WRITE_FAILED",
                  "Arquivo="+fn+
                  " | Erro="+IntegerToString(err)+" ("+CsvErrText(err)+")"+
                  " | Pasta="+TerminalInfoString(TERMINAL_DATA_PATH)+"\\MQL5\\Files"+
                  " | Falhas="+IntegerToString(gCsvErrors));
        }
      return false;
     }

   if(existe) FileSeek(h,0,SEEK_END);
   if(!existe || FileTell(h)<=0) FileWriteString(h,header+"\r\n");
   FileWriteString(h,line+"\r\n");
   FileClose(h);

   gCsvRows++;
   gCsvLastError=0;
   return true;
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
     "exposure_atual;exposure_projetada;margin_level_atual;margin_level_projetada;basket_net_pnl;money_peak;money_floor;catastrophic;daily_realized;daily_effective;news_state";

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
     LFR_EA_VERSION+";"+gCurrentConfigHash+";"+(gContract.active?gContract.configHash:"")+";"+(gContract.active?"FROZEN":"NONE")+";"+
     PersistenceStateText()+";"+(gContract.active?RecoveryThesisToString(gContract.thesisState):"N/A")+";"+RecoveryPermissionText()+";"+gLastPrimaryBlockReason+";"+
     CsvNum(gBasket.totalVolume,2)+";"+CsvNum(gProjectedExposure,2)+";"+CsvNum(AccountInfoDouble(ACCOUNT_MARGIN_LEVEL),1)+";"+CsvNum(gProjectedMarginLevel,1)+";"+
     CsvNum(gBasket.active?NetMoneyPnL():0.0,2)+";"+CsvNum(gPeakNetMoney,2)+";"+CsvNum(gMoneyFloor,2)+";"+CatastrophicStateText()+";"+
     CsvNum(gDayNet,2)+";"+CsvNum(gDailyEffectivePnL,2)+";"+NewsStateText();

   CsvWrite("bars",header,line);
  }

//+------------------------------------------------------------------+
//| events.csv - 1 linha por decisao, com o contexto do momento       |
//+------------------------------------------------------------------+
void CsvEventRow(string evento,string detalhe,double preco,double volume,string extra)
  {
   if(!InpEnableCsvTelemetry) return;

   string header=
     "hora_servidor;hora_gmt;evento;detalhe;preco;volume;extra;"
     "estado;cesto_ativo;cesto_dir;pernas;volume_cesto;preco_medio;pior_preco;flutuante;recovery_nivel;"
     "atr;spread_pts;spread_atr_pct;score_best;flow_buy;flow_sell;trend;"
     "grid_pts;espaco_ate_stop_pts;stop_consumido_pct;equity;dia_liquido;"
     "build;config_hash_atual;config_hash_basket;contrato;persistencia;thesis;recovery_permission;block_reason;"
     "exposure_projetada;margin_level_projetada;basket_net_pnl;money_peak;money_floor;catastrophic;daily_effective;news_state";

   datetime srv=TimeTradeServer(); if(srv<=0) srv=TimeCurrent();
   int delta=ServerGmtOffsetMinutes();
   double point=SymbolInfoDouble(_Symbol,SYMBOL_POINT);
   double gridPts=(point>0.0 ? GetRecoveryDistancePrice(gSnap.atr)/point : 0.0);
   double stopMoney=BasketStopMoneyValue();
   double stopPct=(stopMoney>0.0 ? gBasket.basketFloatingLoss/stopMoney*100.0 : 0.0);
   double mpp=MoneyPerPoint();
   double espaco=((stopMoney>0.0 && mpp>0.0) ? (stopMoney-gBasket.basketFloatingLoss)/mpp : 0.0);

   string line=
     TimeToString(srv,TIME_DATE|TIME_MINUTES|TIME_SECONDS)+";"+
     TimeToString(srv-delta*60,TIME_DATE|TIME_MINUTES|TIME_SECONDS)+";"+
     evento+";"+detalhe+";"+CsvNum(preco,_Digits)+";"+CsvNum(volume,2)+";"+extra+";"+
     StateToString(gState)+";"+(gBasket.active?"1":"0")+";"+
     (gBasket.active?(gBasket.direction==POSITION_TYPE_BUY?"BUY":"SELL"):"")+";"+
     IntegerToString(gBasket.positions)+";"+CsvNum(gBasket.totalVolume,2)+";"+
     CsvNum(gBasket.averagePrice,_Digits)+";"+CsvNum(gBasket.worstEntry,_Digits)+";"+
     CsvNum(gBasket.basketProfit,2)+";"+IntegerToString(gBasket.recoveryLevel)+";"+
     CsvNum(gSnap.atr,_Digits)+";"+CsvNum(gSnap.spreadPts,1)+";"+CsvNum(gSnap.spreadAtrPct,2)+";"+
     CsvNum(gSnap.combBest,1)+";"+CsvNum(gSnap.flowBuy,1)+";"+CsvNum(gSnap.flowSell,1)+";"+
     gSnap.trendLabel+";"+
     CsvNum(gridPts,0)+";"+CsvNum(espaco,0)+";"+CsvNum(stopPct,1)+";"+
     CsvNum(AccountInfoDouble(ACCOUNT_EQUITY),2)+";"+CsvNum(gDayNet,2)+";"+
     LFR_EA_VERSION+";"+gCurrentConfigHash+";"+(gContract.active?gContract.configHash:"")+";"+(gContract.active?"FROZEN":"NONE")+";"+
     PersistenceStateText()+";"+(gContract.active?RecoveryThesisToString(gContract.thesisState):"N/A")+";"+RecoveryPermissionText()+";"+gLastPrimaryBlockReason+";"+
     CsvNum(gProjectedExposure,2)+";"+CsvNum(gProjectedMarginLevel,1)+";"+CsvNum(gBasket.active?NetMoneyPnL():0.0,2)+";"+CsvNum(gPeakNetMoney,2)+";"+CsvNum(gMoneyFloor,2)+";"+
     CatastrophicStateText()+";"+CsvNum(gDailyEffectivePnL,2)+";"+NewsStateText();

   CsvWrite("events",header,line);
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

   string header=
     "abertura_servidor;fechamento_servidor;fechamento_gmt;duracao_seg;direcao;"
     "pernas;volume_total;lote_inicial;multiplicador;preco_medio;pior_preco;alvo;"
     "mae;mfe;realizado;motivo_saida;"
     "ent_liq_tipo;ent_liq_score;ent_flow_buy;ent_flow_sell;ent_score;ent_atr;ent_spread_pts;ent_trend;"
     "cfg_grid_modo;cfg_grid_pts;cfg_max_niveis;cfg_stop;cfg_tp_cesto;cfg_trail_unidade;"
     "dia_liquido_apos;semana_liquido;mes_liquido;build;config_hash_basket;thesis_final;catastrophic_final;peak_net_money;money_floor;exit_cost_estimate;exit_cost_source";

   datetime srv=TimeTradeServer(); if(srv<=0) srv=TimeCurrent();
   int delta=ServerGmtOffsetMinutes();
   double point=SymbolInfoDouble(_Symbol,SYMBOL_POINT);
   double gridPts=(point>0.0 ? GetRecoveryDistancePrice(gLastSignal.atr>0.0?gLastSignal.atr:gSnap.atr)/point : 0.0);
   double recordedVolume=RecordedLegTotalVolume(); if(recordedVolume<=0.0) recordedVolume=gBasket.totalVolume;
   string exitCostSrc=(gLastExitCostSource!=""?gLastExitCostSource:"LAST_PRE_EXIT_ESTIMATE_UNAVAILABLE"); double exitCost=gLastEstimatedExitCost;

   string line=
     TimeToString(gBasket.basketStart,TIME_DATE|TIME_MINUTES|TIME_SECONDS)+";"+
     TimeToString(srv,TIME_DATE|TIME_MINUTES|TIME_SECONDS)+";"+
     TimeToString(srv-delta*60,TIME_DATE|TIME_MINUTES|TIME_SECONDS)+";"+
     IntegerToString((int)durationSec)+";"+
     (gBasket.direction==POSITION_TYPE_BUY?"BUY":"SELL")+";"+
     IntegerToString(prevPositions)+";"+CsvNum(recordedVolume,2)+";"+
     CsvNum(RecordedInitialLot(),2)+";"+CsvNum(CfgMultiplier(),2)+";"+
     CsvNum(gBasket.averagePrice,_Digits)+";"+CsvNum(gBasket.worstEntry,_Digits)+";"+
     CsvNum(gLastKnownBasketTP,_Digits)+";"+
     CsvNum(gBasket.maxAdverseExcursion,2)+";"+CsvNum(gBasket.maxFavorableExcursion,2)+";"+
     CsvNum(realized,2)+";"+reason+";"+
     gLastSignal.liquidityType+";"+CsvNum(gLastSignal.liquidityScore,1)+";"+
     CsvNum(gLastSignal.buyFlowScore,1)+";"+CsvNum(gLastSignal.sellFlowScore,1)+";"+
     CsvNum(gLastSignal.combinedScore,1)+";"+CsvNum(gLastSignal.atr,_Digits)+";"+
     CsvNum(gLastSignal.spread,1)+";"+gSnap.trendLabel+";"+
     (CfgGridMode()==RECOVERY_GRID_ATR?"ATR":"FIXO")+";"+CsvNum(gridPts,0)+";"+
     IntegerToString(CfgMaxRecoveryLevels())+";"+CsvNum(BasketStopMoneyValue(),2)+";"+
     IntegerToString(CfgBasketTPPoints())+";"+
     (CfgTrailUnit()==TRAIL_UNIT_MONEY?"MONEY":"POINTS")+";"+
     CsvNum(gDayNet,2)+";"+CsvNum(gWeekProfit,2)+";"+CsvNum(gMonthProfit,2)+";"+
     LFR_EA_VERSION+";"+(gContract.active?gContract.configHash:"")+";"+(gContract.active?RecoveryThesisToString(gContract.thesisState):"N/A")+";"+
     CatastrophicStateText()+";"+CsvNum(gPeakNetMoney,2)+";"+CsvNum(gMoneyFloor,2)+";"+CsvNum(exitCost,2)+";"+exitCostSrc;

   CsvWrite("baskets",header,line);
  }

//+------------------------------------------------------------------+
//| v1.10 - JANELAS DE MERCADO EM GMT                                 |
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
//| v1.10 - LIMPAR CACHE (botao do painel)                            |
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
//| v1.10 - EXPORTAR CSV                                              |
//|                                                                   |
//| Destino: <pasta de dados do terminal>\MQL5\Files\LFR\         |
//| No MetaTrader: Arquivo > Abrir Pasta de Dados > MQL5 > Files >LFR |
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
   string fld=CsvSanitize(InpCsvFolder); if(fld=="") fld="LFR";
   string fname=StringFormat("%s\\%s_%s_%I64u_deals.csv",
                             fld,d,CsvSanitize(_Symbol),InpMagicNumber);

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

   FileWrite(h,"data_hora_servidor","ticket","position_id","tipo","entrada",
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

   FileClose(h);
   outPath=TerminalInfoString(TERMINAL_DATA_PATH)+"\\MQL5\\Files\\"+fname;
   LogEvent("CSV_EXPORTED","Linhas="+IntegerToString(rows)+" | Dias="+IntegerToString(days)+
            " | Arquivo="+outPath);
   return true;
  }

//+------------------------------------------------------------------+
//| v1.10 - A PERNA NOVA CABE DENTRO DO STOP?                         |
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
//| v1.09 - CONVERSAO DINHEIRO <-> PONTOS                             |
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
   if(IsAwaitingOrderConfirmation(reason)) return false;
   if(!IsSessionWindowAllowed(reason)) return false;
   if(!IsMarketWindowAllowed(reason)) return false;
   if(IsEmergencyCooldownActive()) { reason="POST_EMERGENCY_COOLDOWN"; return false; }
   string nn="",nc=""; datetime nt=0; ENUM_NEWS_STATE ns=GetNewsState(nn,nc,nt); if(ns!=NEWS_CLEAR) { reason=(ns==NEWS_UNAVAILABLE?"NEWS_UNAVAILABLE":"NEWS_BLOCK"); LogEvent(ns==NEWS_UNAVAILABLE?"NEWS_UNAVAILABLE":"NEWS_BLOCK","Currency="+nc+" | Event="+nn+" | Time="+TimeToString(nt,TIME_DATE|TIME_MINUTES)); return false; }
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
   if(gContract.thesisState==RECOVERY_THESIS_INVALIDATED){reason="RECOVERY_BLOCKED_THESIS";return false;}
   if(gCatastrophicProtectionFailed && CfgCatastrophicRequired()){reason="CATASTROPHIC_PROTECTION_FAILED";return false;}
   // distancia apenas cria elegibilidade
   double dist=GetRecoveryDistancePrice(atr); if(dist<=0.0){reason="INVALID_RECOVERY_DISTANCE";return false;} double ask=SymbolInfoDouble(_Symbol,SYMBOL_ASK),bid=SymbolInfoDouble(_Symbol,SYMBOL_BID); if(ask<=0.0||bid<=0.0){reason="INVALID_PRICES";return false;}
   bool reached=(direction>0?ask<=gBasket.worstEntry-dist:bid>=gBasket.worstEntry+dist); if(!reached){reason="GRID_NOT_REACHED";return false;}
   // Safety gates: bloqueiam nova exposicao, nunca a gestao do basket.
   string sr=""; if(!IsSessionWindowAllowed(sr)){reason="RECOVERY_BLOCKED_SESSION_"+sr;return false;} if(!IsMarketWindowAllowed(sr)){reason="RECOVERY_BLOCKED_MARKET_WINDOW_"+sr;return false;}
   string nn="",nc=""; datetime nt=0; ENUM_NEWS_STATE ns=GetNewsState(nn,nc,nt); if(ns==NEWS_UNAVAILABLE){reason="RECOVERY_BLOCKED_NEWS_UNAVAILABLE";return false;} if(ns==NEWS_BLOCKED){reason="RECOVERY_BLOCKED_NEWS";return false;}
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
   if(!OrderCheck(req,chk))
     {
      reason="ORDERCHECK_CALL_FAILED_"+IntegerToString(GetLastError());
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
   double volume=NormalizeVolume(InpInitialLot); double ask=SymbolInfoDouble(_Symbol,SYMBOL_ASK),bid=SymbolInfoDouble(_Symbol,SYMBOL_BID),point=SymbolInfoDouble(_Symbol,SYMBOL_POINT);
   if(point<=0.0 || ask<=0.0 || bid<=0.0) return false;
   ENUM_ORDER_TYPE type=(sig.direction>0?ORDER_TYPE_BUY:ORDER_TYPE_SELL); double price=(sig.direction>0?ask:bid),tp=0.0,sl=0.0;
   if(InpInitialTPPoints>0) tp=NormalizeDouble(price+(sig.direction>0?1.0:-1.0)*CfgInitialTPPoints()*point,_Digits);
   if(tp>0.0 && !AdjustProtectionPrices(sig.direction,sl,tp)) { LogEvent("INITIAL_ORDER_FAILED","Reason=INVALID_TP_VS_STOPS_LEVEL"); return false; }
   string reason=""; double pml=0.0; if(!PreflightOrder(type,volume,price,reason,pml)) { gLastOrderFailureTime=TimeCurrent(); gLastOrderFailurePrimaryReason=reason; gLastPrimaryBlockReason=reason; LogEvent("INITIAL_ORDER_FAILED","Reason="+reason+" | Volume="+DoubleToString(volume,2)+" | ProjectedMarginLevel="+DoubleToString(pml,2)); return false; }
   int before=gBasket.positions; bool sent=false; ResetLastError(); if(sig.direction>0) sent=trade.Buy(volume,_Symbol,ask,0.0,tp,"LFR Initial Buy"); else sent=trade.Sell(volume,_Symbol,bid,0.0,tp,"LFR Initial Sell");
   uint rc=trade.ResultRetcode(); ulong deal=trade.ResultDeal();
   LogEvent("INITIAL_ORDER_REQUEST","Direction="+(sig.direction>0?"BUY":"SELL")+" | Volume="+DoubleToString(volume,2)+" | RequestedPrice="+DoubleToString(price,_Digits)+" | Retcode="+IntegerToString((int)rc)+" | Deal="+StringFormat("%I64u",deal));
   if(!sent || !TradeRetcodeSuccess(rc)) { gLastOrderFailureTime=TimeCurrent(); gLastOrderFailurePrimaryReason="TRADE_RETCODE_"+IntegerToString((int)rc); gLastPrimaryBlockReason=gLastOrderFailurePrimaryReason; LogEvent("INITIAL_ORDER_FAILED","Retcode="+IntegerToString((int)rc)+" | Comment="+trade.ResultRetcodeDescription()); return false; }
   gRecoveryArmed=false; gExitReasonHint=""; gLastKnownBasketTP=tp; gLastSignal=sig;
   MarkExecutionPending(true,sig.direction,before,volume,deal,sig); ResolvePendingExecution();
   CsvEventRow("INITIAL_ORDER_SENT",(sig.direction>0?"BUY":"SELL"),trade.ResultPrice(),volume,"tp="+CsvNum(tp,_Digits)+" score="+CsvNum(sig.combinedScore,1)+" liq="+sig.liquidityType+" postcondition="+(gExecutionPending?"PENDING":"CONFIRMED"));
   return !gExecutionPending && gContract.active && gPersistenceState==PERSIST_OK;
  }



bool SendRecoveryOrder(int direction,double atr)
  {
   if(!gBasket.active || !gContract.active || gBasket.recoveryLevel>=CfgMaxRecoveryLevels()) return false;
   double baseLot=(gBasket.lastExecutedLot>0.0?gBasket.lastExecutedLot:InpInitialLot); double volume=NormalizeVolume(baseLot*CfgMultiplier());
   double ask=SymbolInfoDouble(_Symbol,SYMBOL_ASK),bid=SymbolInfoDouble(_Symbol,SYMBOL_BID); if(ask<=0.0 || bid<=0.0) return false;
   ENUM_ORDER_TYPE type=(direction>0?ORDER_TYPE_BUY:ORDER_TYPE_SELL); double price=(direction>0?ask:bid); int before=gBasket.positions;
   string reason=""; double projectedLoss=0.0,projectedMargin=0.0,pml=0.0;
   if(!ProjectedRiskHardGate(direction,volume,price,atr,reason,projectedLoss,projectedMargin,pml)) { gLastPrimaryBlockReason=reason; gRecoveryArmed=false; LogEvent("RECOVERY_BLOCKED","Reason="+reason+" | Volume="+DoubleToString(volume,2)+" | ProjectedExposure="+DoubleToString(gBasket.totalVolume+volume,2)+" | ProjectedMarginLevel="+DoubleToString(pml,2)); return false; }
   if(!PreflightOrder(type,volume,price,reason,pml)) { gLastOrderFailureTime=TimeCurrent(); gLastOrderFailurePrimaryReason=reason; gRecoveryArmed=false; gLastPrimaryBlockReason=reason; LogEvent(StringFind(reason,"MARGIN")>=0?"RECOVERY_BLOCKED_MARGIN":"RECOVERY_ORDER_FAILED","Reason="+reason+" | Volume="+DoubleToString(volume,2)+" | ProjectedMarginLevel="+DoubleToString(pml,2)); return false; }
   LogEvent("RECOVERY_PREFLIGHT_PASS","Level="+IntegerToString(gBasket.recoveryLevel+1)+" | Volume="+DoubleToString(volume,2)+" | ProjectedExposure="+DoubleToString(gBasket.totalVolume+volume,2)+" | ProjectedLoss="+DoubleToString(projectedLoss,2)+" | ProjectedMargin="+DoubleToString(projectedMargin,2)+" | ProjectedMarginLevel="+DoubleToString(pml,2));
   bool sent=false; ResetLastError(); if(direction>0) sent=trade.Buy(volume,_Symbol,ask,0.0,0.0,"LFR Recovery Buy"); else sent=trade.Sell(volume,_Symbol,bid,0.0,0.0,"LFR Recovery Sell");
   uint rc=trade.ResultRetcode(); ulong deal=trade.ResultDeal();
   LogEvent("RECOVERY_ORDER_REQUEST","Level="+IntegerToString(gBasket.recoveryLevel+1)+" | RequestedPrice="+DoubleToString(price,_Digits)+" | Volume="+DoubleToString(volume,2)+" | Retcode="+IntegerToString((int)rc)+" | Deal="+StringFormat("%I64u",deal));
   if(!sent || !TradeRetcodeSuccess(rc)) { gLastOrderFailureTime=TimeCurrent(); gLastOrderFailurePrimaryReason="TRADE_RETCODE_"+IntegerToString((int)rc); gLastPrimaryBlockReason=gLastOrderFailurePrimaryReason; gRecoveryArmed=false; LogEvent("RECOVERY_ORDER_FAILED","Retcode="+IntegerToString((int)rc)+" | Comment="+trade.ResultRetcodeDescription()+" | Volume="+DoubleToString(volume,2)); return false; }
   LogEvent("RECOVERY_ORDER_SENT","Level="+IntegerToString(gBasket.recoveryLevel+1)+" | Volume="+DoubleToString(volume,2)+" | RequestedPrice="+DoubleToString(price,_Digits)+" | Retcode="+IntegerToString((int)rc)+" | Deal="+StringFormat("%I64u",deal));
   SignalContext dummy; ResetSignal(dummy); MarkExecutionPending(false,direction,before,volume,deal,dummy); gRecoveryArmed=false; gRecoveryArmedTime=0; gRecoveryArmedPrice=0.0; ResolvePendingExecution();
   if(!gExecutionPending && gPersistenceState==PERSIST_OK)
     { RefreshBasketState(); gSingleDynamicTrailActive=false; gBasketDynamicTrailActive=false; gContract.singleTrailActive=false; gContract.basketTrailActive=false; gMoneyTrailActive=false; gPeakNetMoney=0.0; gMoneyFloor=0.0; gLastCommittedMoneyPeak=0.0; gContract.moneyTrailActive=false; gContract.peakNetMoney=0.0; gContract.moneyFloor=0.0; gContract.lastCommittedMoneyPeak=0.0; UpdateStaticBasketTP(); PersistBasketState("POST_RECOVERY_TP"); }
   CsvEventRow("RECOVERY_ORDER_SENT",(direction>0?"BUY":"SELL"),trade.ResultPrice(),volume,"nivel_intent="+IntegerToString(gBasket.recoveryLevel+1)+" base="+CsvNum(baseLot,2)+" postcondition="+(gExecutionPending?"PENDING":"CONFIRMED"));
   return !gExecutionPending && gPersistenceState==PERSIST_OK;
  }



//+------------------------------------------------------------------+
//| v1.10 - DISTANCIA DO GRID, COM PISO E TETO                        |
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
   if(!gRecoveryArmed) { gRecoveryArmed=true; gRecoveryArmedTime=TimeCurrent(); gRecoveryArmedPrice=(direction>0?ask:bid); LogEvent("RECOVERY_ELIGIBLE","Mode=GRID_ELIGIBLE_WITH_THESIS_GUARD | NextLevel="+IntegerToString(gBasket.recoveryLevel+1)+" | TriggerPrice="+DoubleToString(gRecoveryArmedPrice,_Digits)+" | Thesis="+RecoveryThesisToString(gContract.thesisState)); }
   string reason=""; if(!CanAttemptRecovery(direction,atr,reason))
     { if(reason!="GRID_NOT_REACHED" && (gLastRecoveryBlockLogTime==0 || TimeCurrent()-gLastRecoveryBlockLogTime>=10)) { gLastRecoveryBlockLogTime=TimeCurrent(); string primary=(reason=="ORDER_FAILURE_COOLDOWN" && gLastOrderFailurePrimaryReason!=""?gLastOrderFailurePrimaryReason:reason); gLastPrimaryBlockReason=primary; LogEvent("RECOVERY_BLOCKED","PrimaryReason="+primary+(reason=="ORDER_FAILURE_COOLDOWN"?" | SecondaryReason=ORDER_FAILURE_COOLDOWN":"")+" | Thesis="+RecoveryThesisToString(gContract.thesisState)+" | NextLevel="+IntegerToString(gBasket.recoveryLevel+1)); } return; }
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
//| v1.08 (D1) - trava de lucro minimo apos o trailing ativar.        |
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
   LogEvent("POSITION_MODIFY_REQUEST","Scope="+scope+" | Ticket="+StringFormat("%I64u",ticket)+" | SL="+DoubleToString(sl,_Digits)+" | TP="+DoubleToString(tp,_Digits));
   ResetLastError(); bool local=trade.PositionModify(ticket,sl,tp); uint rc=trade.ResultRetcode();
   if(!local || !TradeRetcodeSuccess(rc))
     { if(rc!=10036 && (gLastTPFailLogTime==0 || TimeCurrent()-gLastTPFailLogTime>=10)) { gLastTPFailLogTime=TimeCurrent(); LogEvent("POSITION_MODIFY_FAILED","Scope="+scope+" | Ticket="+StringFormat("%I64u",ticket)+" | Retcode="+IntegerToString((int)rc)+" | Comment="+trade.ResultRetcodeDescription()+" | LastError="+IntegerToString(GetLastError())); } return false; }
   if(!PositionSelectByTicket(ticket)) { LogEvent("POSITION_MODIFY_POSTCONDITION_FAILED","Scope="+scope+" | Ticket="+StringFormat("%I64u",ticket)+" | Reason=POSITION_NOT_RESELECTED"); return false; }
   double actualSL=PositionGetDouble(POSITION_SL),actualTP=PositionGetDouble(POSITION_TP); double point=SymbolInfoDouble(_Symbol,SYMBOL_POINT); if(point<=0.0) point=0.00000001;
   bool slOk=(sl<=0.0?actualSL<=point*0.5:MathAbs(actualSL-sl)<=point*1.5); bool tpOk=(tp<=0.0?actualTP<=point*0.5:MathAbs(actualTP-tp)<=point*1.5);
   if(!slOk || !tpOk) { LogEvent("POSITION_MODIFY_POSTCONDITION_FAILED","Scope="+scope+" | Ticket="+StringFormat("%I64u",ticket)+" | RequestedSL="+DoubleToString(sl,_Digits)+" | ActualSL="+DoubleToString(actualSL,_Digits)+" | RequestedTP="+DoubleToString(tp,_Digits)+" | ActualTP="+DoubleToString(actualTP,_Digits)); return false; }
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

   // v1.08 (D1): garante um lucro minimo travado apos a ativacao.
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
   gExitReasonHint=reason; ulong tickets[LFR_MAX_LEGS]; int n=0;
   for(int i=0;i<PositionsTotal() && n<LFR_MAX_LEGS;i++) { string sym=PositionGetSymbol(i); if(sym!=_Symbol)continue; if((ulong)PositionGetInteger(POSITION_MAGIC)!=InpMagicNumber)continue; tickets[n++]=(ulong)PositionGetInteger(POSITION_TICKET); }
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
   string base="LFR | Build="+LFR_EA_VERSION+" | ConfigHash="+gCurrentConfigHash+" | FrozenHash="+(gContract.active?gContract.configHash:"NONE")+" | EVENT="+event+" | State="+StateToString(gState)+
               " | BasketId="+StringFormat("%I64u",gBasket.basketId)+" | Positions="+IntegerToString(gBasket.positions)+" | RecoveryLevel="+IntegerToString(gBasket.recoveryLevel)+
               " | AvgPrice="+DoubleToString(gBasket.averagePrice,_Digits)+" | WorstPrice="+DoubleToString(gBasket.worstEntry,_Digits)+" | Volume="+DoubleToString(gBasket.totalVolume,2)+
               " | Floating="+DoubleToString(gBasket.basketProfit,2)+" | Persistence="+(gPersistenceState==PERSIST_OK?"OK":(gPersistenceState==PERSIST_MISMATCH?"MISMATCH":"NONE"))+
               " | Catastrophic="+(gContract.active?(gContract.catastrophicConfirmed?"CONFIRMED":"FAILED_OR_PENDING"):"NONE")+" | NetMoney="+DoubleToString(gLastNetMoneyPnL,2);
   if(extra!="") base+=" | "+extra; Print(base);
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
//| v1.08 - TEMAS DO PAINEL                                           |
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
//| v1.08 - botao clicavel (unico objeto do painel que recebe clique) |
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
//| v1.08 - RELOGIOS                                                  |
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
   int rightX=X+W-16;

   datetime srv=TimeTradeServer();
   if(srv<=0) srv=TimeCurrent();
   datetime loc=TimeLocal();

   int    delta=ServerLocalDeltaMinutes();
   string srvTxt=(srv>0 ? TimeToString(srv,TIME_MINUTES|TIME_SECONDS) : "--:--:--");
   string locTxt=(loc>0 ? TimeToString(loc,TIME_MINUTES|TIME_SECONDS) : "--:--:--");

   int Lc=X+16;
   PanelText("CLK_SC","CORRETORA",Lc,cy+1,7,gcMuted,FONT_UI,ANCHOR_LEFT_UPPER);
   PanelText("CLK_SV",srvTxt,Lc+72,cy,8,gcTxt,FONT_MONO,ANCHOR_LEFT_UPPER);
   PanelText("CLK_LC","LOCAL",Lc+156,cy+1,7,gcMuted,FONT_UI,ANCHOR_LEFT_UPPER);
   PanelText("CLK_LV",locTxt,Lc+196,cy,8,gcAccent,FONT_MONO,ANCHOR_LEFT_UPPER);

   // O contador diario do EA usa a meia-noite do SERVIDOR, nao a sua.
   PanelText("CLK_INFO",DeltaHoursText(delta)+"  DIA VIRA "+DayRolloverLocalText(delta),
             rightX,cy+1,7,gcMuted,FONT_MONO,ANCHOR_RIGHT_UPPER);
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

   // Throttle de render: XAUUSD M1 gera muitos ticks e redesenhar o
   // grafico a cada um deles e' desperdicio puro.
   static ulong lastDraw=0;
   ulong nowMs=GetTickCount64();
   if(!gPanelForceRedraw && lastDraw>0 && (nowMs-lastDraw)<200) return;
   gPanelForceRedraw=false;
   lastDraw=nowMs;

   //--- cache por vela fechada
   static datetime cachedBar=0;
   static double bf=0.0,sf=0.0,lscore=0.0,comb=0.0;
   static double atrCache=0.0,spreadPtsCache=0.0,spreadAtrPctCache=0.0;
   static string liqType="--",trend="NEUTRO",flowSide="NEUTRO";

   datetime currentBar=iTime(_Symbol,PERIOD_M1,0);
   if(currentBar!=cachedBar)
     {
      cachedBar=currentBar;
      double atr=(ArraySize(gATR)>1 ? gATR[1] : 0.0);
      atrCache=atr;
      bf=0.0; sf=0.0; lscore=0.0; comb=0.0;
      liqType="--"; trend="NEUTRO"; flowSide="NEUTRO";

      if(atr>0.0)
        {
         CalculateFlowScores(bf,sf,false);

         LiquidityContext bl,sl;
         EvaluateLiquidity(1,atr,bl);
         EvaluateLiquidity(-1,atr,sl);

         if(bl.valid && (!sl.valid || bl.score>=sl.score)) { liqType=bl.type; lscore=bl.score; }
         else if(sl.valid)                                 { liqType=sl.type; lscore=sl.score; }

         // SCORE identico a BuildInitialSignal (sem divergencia painel x logica)
         bool buyOk =InpAllowBuy  && IsTrendAllowed(1)  && bl.valid &&
                     bl.score>=InpMinEntryLiquidityScore &&
                     bf>=InpMinFlowScore && bf>=sf+InpFlowDominance;
         bool sellOk=InpAllowSell && IsTrendAllowed(-1) && sl.valid &&
                     sl.score>=InpMinEntryLiquidityScore &&
                     sf>=InpMinFlowScore && sf>=bf+InpFlowDominance;
         comb=MathMax((buyOk ? 0.40*bl.score+0.60*bf : 0.0),
                      (sellOk? 0.40*sl.score+0.60*sf : 0.0));

         if(bf>=InpMinFlowScore && bf>=sf+InpFlowDominance)      flowSide="COMPRA";
         else if(sf>=InpMinFlowScore && sf>=bf+InpFlowDominance) flowSide="VENDA";

         IsSpreadAllowed(atr,spreadPtsCache,spreadAtrPctCache);
         BuildSetupDiagnosis(bf,sf,bl,sl);
        }

      bool tBuy=IsTrendAllowed(1);
      bool tSell=IsTrendAllowed(-1);
      if(InpTrendFilterMode==TREND_FILTER_OFF) trend="OFF";
      else if(tBuy && !tSell)                  trend="COMPRA";
      else if(tSell && !tBuy)                  trend="VENDA";
     }

   RefreshDayStats();

   RefreshPeriodStats();

   //--- dados de conta
   string nn="",nc=""; datetime nt=0;
   bool   news=IsNewsBlocked(nn,nc,nt);
   double marginLevel=AccountInfoDouble(ACCOUNT_MARGIN_LEVEL);

   string head="",det=""; int level=0;
   GetActivityStatus(head,det,level);
   color accent=PanelLevelColor(level);

   //====================================================================
   // GEOMETRIA - padrao oficial (PDA XAUUSD M5 v2)
   //
   // Coluna unica, W=440. Ritmo vertical: passo de linha 16, cartoes com
   // 7px de folga no topo. A soma dos blocos abaixo tem que bater com
   // PANEL_H_FULL - alterar um card sem ajustar a constante deixa fundo
   // sobrando ou faltando.
   //====================================================================
   const int X=InpPanelX, Y=InpPanelY;
   const int W=PANEL_W;
   const int L=X+16;
   const int R=X+W-16;
   const int wDir=W-32;

   //================= RECOLHIDO =================
   if(gPanelMinimized)
     {
      PanelRect("P_BG",X,Y,W,PANEL_H_MIN,gcBg,gcLine);
      PanelRect("P_HD",X,Y,W,34,gcCardAlt,gcCardAlt);
      PanelRect("P_HD_AC",X,Y,3,34,gcAccent,gcAccent);
      PanelText("P_T1","LIQUIDITYFLOW",L,Y+10,10,gcTxt,FONT_UI_B,ANCHOR_LEFT_UPPER);
      PanelText("P_T2",_Symbol+"  M1",R-30,Y+12,8,gcAccent,FONT_MONO,ANCHOR_RIGHT_UPPER);
      PanelButton("BTN_TOGGLE","+",X+W-40,Y+7,26,22,11,gcTxt,gcAccent,gcCard);

      PanelRect("P_ST",X+8,Y+40,W-16,24,gcCard,gcLine);
      PanelRect("P_ST_AC",X+8,Y+40,3,24,accent,accent);
      string mHead=head;
      if(StringLen(mHead)>44) mHead=StringSubstr(mHead,0,44);
      PanelText("P_STV",mHead,L,Y+47,8,accent,FONT_UI_B,ANCHOR_LEFT_UPPER);

      PanelRow("P_R_DIA","LIQUIDO DO DIA",MoneyText(gDayNet),L,Y+72,wDir,PanelPLColor(gDayNet));
      ChartRedraw(0);
      return;
     }

   //================= EXPANDIDO =================
   PanelRect("P_BG",X,Y,W,PANEL_H_FULL,gcBg,gcLine);

   //--- cabecalho (36)
   PanelRect("P_HD",X,Y,W,36,gcCardAlt,gcCardAlt);
   PanelRect("P_HD_AC",X,Y,3,36,gcAccent,gcAccent);
   PanelText("P_T1","LIQUIDITYFLOW RECOVERY",L,Y+6,11,gcTxt,FONT_UI_B,ANCHOR_LEFT_UPPER);
   PanelText("P_T2",_Symbol+"  M1  |  v1.120  |  MAGIC "+IntegerToString((int)InpMagicNumber)+
                    "  |  (c) 2026 Luiz Zanon",
             L,Y+22,7,gcMuted,FONT_MONO,ANCHOR_LEFT_UPPER);
   PanelButton("BTN_TOGGLE","-",X+W-40,Y+7,26,22,11,gcTxt,gcAccent,gcCard);

   int y=Y+42;

   //--- ESTADO DO MOTOR (38)
   PanelRect("P_ST",X+8,y,W-16,38,gcCard,gcLine);
   PanelRect("P_ST_AC",X+8,y,3,38,accent,accent);
   PanelText("P_ST_L","ESTADO DO MOTOR",L,y+5,7,gcMuted,FONT_UI,ANCHOR_LEFT_UPPER);
   PanelText("P_ST_V",head,L,y+17,9,accent,FONT_UI_B,ANCHOR_LEFT_UPPER);
   y+=46;

   //--- LEITURA DE MERCADO (12 + 92)
   PanelSection("P_H_MK","LEITURA DE MERCADO",L,y);
   y+=12;
   PanelRect("P_MK",X+8,y,W-16,92,gcCard,gcLine);
   y+=7;

   color scoreClr=gcMuted;
   if(comb>=InpMinCombinedScore)        scoreClr=gcUp;
   else if(comb>=InpMinCombinedScore-8) scoreClr=gcWarn;

   PanelRow("P_MK1","SCORE COMBINADO",
            StringFormat("%.0f      min %.0f",comb,InpMinCombinedScore),
            L,y,wDir,scoreClr);
   y+=14;
   PanelBar("P_MK1B",L,y,wDir,4,comb/InpMinCombinedScore*100.0,scoreClr,gcAccentDk);
   y+=10;

   // Liquidez e' o gargalo real de frequencia: exibir separada deixa
   // visivel quando o fluxo esta bom mas nao ha nivel para operar.
   string liqShort=liqType;
   if(StringLen(liqShort)>20) liqShort=StringSubstr(liqShort,0,20);
   PanelRow("P_MK2","LIQUIDEZ",
            StringFormat("%s   %.0f / min %.0f",liqShort,lscore,InpMinEntryLiquidityScore),
            L,y,wDir,(lscore>=InpMinEntryLiquidityScore?gcUp:gcMuted));
   y+=16;

   color flowClr=gcMuted;
   if(flowSide=="COMPRA")     flowClr=gcUp;
   else if(flowSide=="VENDA") flowClr=gcDown;
   PanelRow("P_MK3","FLUXO DE VELA  C / V",
            StringFormat("%.0f  /  %.0f      %s",bf,sf,flowSide),
            L,y,wDir,flowClr);
   y+=16;

   double panelSpreadCap=CfgMaxSpreadATRPercent(); bool spreadOk=(panelSpreadCap<=0.0 || spreadAtrPctCache<=panelSpreadCap);
   PanelRow("P_MK4","SPREAD / ATR",
            StringFormat("%.0fp   |   %.1f%%  / max %.0f%%",
                         spreadPtsCache,spreadAtrPctCache,panelSpreadCap),
            L,y,wDir,(spreadOk?gcUp:gcDown));
   y+=16;

   color trendClr=gcMuted;
   if(trend=="COMPRA")     trendClr=gcUp;
   else if(trend=="VENDA") trendClr=gcDown;
   PanelRow("P_MK5","TENDENCIA  |  NOTICIAS",
            StringFormat("%s   |   %s",trend,(news?"BLOQUEIO":"LIVRE")),
            L,y,wDir,(news?gcDown:trendClr));
   y+=21;

   //--- POSICAO (12 + 104)
   PanelSection("P_H_PO","POSICAO",L,y);
   y+=12;
   PanelRect("P_PO",X+8,y,W-16,104,gcCard,gcLine);
   y+=7;

   const bool has_pos=gBasket.active;

   if(has_pos)
     {
      const bool is_buy=(gBasket.direction==POSITION_TYPE_BUY);

      PanelRow("P_PO1","DIRECAO / VOLUME",
               StringFormat("%s %.2f | %s | %s",(is_buy?"COMPRA":"VENDA"),gBasket.totalVolume,RecoveryThesisToString(gContract.thesisState),(gPersistenceState==PERSIST_OK?"PERSIST OK":"PERSIST !")),
               L,y,wDir,(is_buy?gcUp:gcDown));
      y+=16;

      PanelRow("P_PO2","MEDIA / ALVO",
               StringFormat("%s  |  %s",
                            DoubleToString(gBasket.averagePrice,_Digits),
                            (gLastKnownBasketTP>0.0?DoubleToString(gLastKnownBasketTP,_Digits):"SEM ALVO")),
               L,y,wDir,gcTxt);
      y+=16;

      double panelNet=(CfgTrailUnit()==TRAIL_UNIT_MONEY?NetMoneyPnL():gBasket.basketProfit);
      PanelRow("P_PO3","PNL LIQUIDO / FLOOR",MoneyText(panelNet)+" / "+(gMoneyTrailActive?MoneyText(gMoneyFloor):"--"),
               L,y,wDir,PanelPLColor(panelNet));
      y+=16;

      // MAE/MFE do cesto vivo: o numero que a taxa de acerto esconde.
      PanelRow("P_PO4","MAE / MFE DO CESTO",
               StringFormat("-%.2f   /   +%.2f",
                            gBasket.maxAdverseExcursion,gBasket.maxFavorableExcursion),
               L,y,wDir,(gBasket.maxAdverseExcursion>BasketStopMoneyValue()*0.5
                         ? gcDown : gcMuted));
      y+=16;

      string gridTxt="ESGOTADO";
      if(gBasket.recoveryLevel<CfgMaxRecoveryLevels())
        {
         double atrNow=(ArraySize(gATR)>1 ? gATR[1] : 0.0);
         double pt=SymbolInfoDouble(_Symbol,SYMBOL_POINT);
         double bidNow=SymbolInfoDouble(_Symbol,SYMBOL_BID);
         double askNow=SymbolInfoDouble(_Symbol,SYMBOL_ASK);
         if(atrNow>0.0 && pt>0.0 && bidNow>0.0 && askNow>0.0 && gBasket.worstEntry>0.0)
           {
            double gd=GetRecoveryDistancePrice(atrNow);
            double trig=(is_buy ? gBasket.worstEntry-gd : gBasket.worstEntry+gd);
            double px=(is_buy ? bidNow : askNow);
            double dpts=(is_buy ? px-trig : trig-px)/pt;
            gridTxt=StringFormat("%.0fp",MathMax(0.0,dpts));
           }
         else gridTxt="--";
        }
      PanelRow("P_PO5","RECOVERY / PROX. GRID",
               StringFormat("%d de %d   |   %s",
                            gBasket.recoveryLevel,CfgMaxRecoveryLevels(),gridTxt),
               L,y,wDir,(gBasket.recoveryLevel>0?gcWarn:gcMuted));
      y+=14;

      double pct_alvo=0.0;
      if(gLastKnownBasketTP>0.0 && gBasket.averagePrice>0.0)
        {
         double pnow=SymbolInfoDouble(_Symbol,(is_buy?SYMBOL_BID:SYMBOL_ASK));
         double tot=MathAbs(gLastKnownBasketTP-gBasket.averagePrice);
         double don=(is_buy ? pnow-gBasket.averagePrice : gBasket.averagePrice-pnow);
         if(tot>0.0) pct_alvo=don/tot*100.0;
        }
      PanelBar("P_PO6",L,y,wDir,4,pct_alvo,(gBasket.basketProfit>=0.0?gcUp:gcDown),gcAccentDk);
      y+=9;
     }
   else
     {
      double atrNow0=(ArraySize(gATR)>1 ? gATR[1] : 0.0);
      double pt0=SymbolInfoDouble(_Symbol,SYMBOL_POINT);
      double gridNow=(pt0>0.0 ? GetRecoveryDistancePrice(atrNow0)/pt0 : 0.0);
      PanelRow("P_PO1","LOTE / MULT / GRID",
               StringFormat("%.2f  x%.2f   %.0fp",InpInitialLot,InpMultiplier,gridNow),
               L,y,wDir,gcAccent);
      y+=16;

      PanelRow("P_PO2","PROTECAO DO CESTO",
               (InpBasketStopMode==BASKET_STOP_DISABLED
                ? "NENHUMA - PERDA ILIMITADA"
                : BasketStopModeToString()+"  "+BasketStopPanelText()),
               L,y,wDir,(InpBasketStopMode==BASKET_STOP_DISABLED?gcDown:gcTxt));
      y+=16;

      PanelRow("P_PO3","ALVO CONFIGURADO",
               StringFormat("%dp inicial  |  %dp cesto",InpInitialTPPoints,InpBasketTPPoints),
               L,y,wDir,gcTxt);
      y+=16;

      PanelRow("P_PO4","PIOR MAE DO DIA",
               (gDayWorstMAE>0.0 ? StringFormat("-%.2f",gDayWorstMAE) : "--"),
               L,y,wDir,(gDayWorstMAE>0.0?gcWarn:gcMuted));
      y+=16;

      PanelRow("P_PO5","EXPOSICAO MAXIMA",
               StringFormat("%.2f lts em %d niveis",ProjectedWorstCaseVolume(),InpMaxRecoveryLevels),
               L,y,wDir,gcMuted);
      y+=14;
      PanelBar("P_PO6",L,y,wDir,4,0.0,gcMuted,gcAccentDk);
      y+=9;
     }
   y+=10;

   //--- RESULTADO DO DIA (12 + 88)
   PanelSection("P_H_DI","RESULTADO   [LIQUIDO, COM CUSTOS]",L,y);
   y+=12;
   PanelRect("P_DI",X+8,y,W-16,108,gcCard,gcLine);
   y+=7;

   PanelRow("P_DI1","DIA REALIZADO / EFETIVO",MoneyText(gDayNet)+" / "+MoneyText(gDailyEffectivePnL),L,y,wDir,PanelPLColor(gDailyEffectivePnL));
   y+=16;
   PanelRow("P_DI2","GANHO / PERDA BRUTOS",
            StringFormat("%s  /  %s",MoneyText(gDayGrossWin),MoneyText(gDayGrossLoss)),
            L,y,wDir,gcMuted);
   y+=16;
   PanelRow("P_DI2B","SEMANA  (desde segunda)",MoneyText(gWeekProfit),
            L,y,wDir,PanelPLColor(gWeekProfit));
   y+=16;
   PanelRow("P_DI2C","MES",MoneyText(gMonthProfit),L,y,wDir,PanelPLColor(gMonthProfit));
   y+=16;

   if(InpDailyProfitTarget>0.0)
     {
      double pct=gDayNet/InpDailyProfitTarget*100.0;
      PanelRow("P_DI3","META DE GANHO",
               StringFormat("%.0f%%  de %.2f",pct,InpDailyProfitTarget),L,y,wDir,gcUp);
      y+=14;
      PanelBar("P_DI3B",L,y,wDir,4,pct,gcUp,gcAccentDk);
     }
   else
     {
      PanelRow("P_DI3","META DIARIA","DESATIVADA",L,y,wDir,gcMuted);
      y+=14;
      PanelBar("P_DI3B",L,y,wDir,4,0.0,gcMuted,gcAccentDk);
     }
   y+=10;

   double dayLimit=GetDailyLossLimitMoney();
   double consumed=(gDailyEffectivePnL<0.0 ? -gDailyEffectivePnL : 0.0);
   double dayPct=(dayLimit>0.0 ? consumed/dayLimit*100.0 : 0.0);
   color  dayClr=gcMuted;
   if(dayLimit>0.0)
     {
      if(dayPct>=100.0)     dayClr=gcDown;
      else if(dayPct>=60.0) dayClr=gcWarn;
      else                  dayClr=gcUp;
     }
   PanelRow("P_DI4","LIMITE DE PERDA DO DIA",
            (dayLimit>0.0 ? StringFormat("%.2f de %.2f   (%.0f%%)",consumed,dayLimit,dayPct)
                          : "DESATIVADO"),
            L,y,wDir,dayClr);
   y+=25;

   //--- QUALIDADE ESTATISTICA (12 + 90)
   //  Assertividade sozinha nao diz nada quando o payoff e' menor que o
   //  minimo exigido. Este bloco existe para tornar esse par visivel.
   PanelSection("P_H_QA","QUALIDADE ESTATISTICA   [DIA]",L,y);
   y+=12;
   PanelRect("P_QA",X+8,y,W-16,90,gcCard,gcLine);
   y+=7;

   const int    tot_trades=gDayWins+gDayLosses;
   const double winrate   =(tot_trades>0 ? (double)gDayWins/(double)tot_trades*100.0 : 0.0);
   const double avg_win   =(gDayWins  >0 ? gDayGrossWin/(double)gDayWins : 0.0);
   const double avg_loss  =(gDayLosses>0 ? MathAbs(gDayGrossLoss)/(double)gDayLosses : 0.0);
   const double payoff    =(avg_loss>1e-8 ? avg_win/avg_loss : 0.0);
   const double payoff_min=(winrate>1e-8 ? (100.0-winrate)/winrate : 0.0);
   const double expectancy=(tot_trades>0
                            ? (winrate/100.0)*avg_win-(1.0-winrate/100.0)*avg_loss
                            : 0.0);

   PanelRow("P_QA1","ASSERTIVIDADE",
            StringFormat("%.1f%%   (%dV / %dP)",winrate,gDayWins,gDayLosses),
            L,y,wDir,(winrate>=50.0?gcUp:gcWarn));
   y+=16;

   PanelRow("P_QA2","GANHO / PERDA MEDIA",
            StringFormat("%.2f  /  %.2f",avg_win,avg_loss),L,y,wDir,gcTxt);
   y+=16;

   PanelRow("P_QA3","PAYOFF / MINIMO EXIG.",
            StringFormat("%.2f  /  %.2f",payoff,payoff_min),
            L,y,wDir,
            ((payoff_min>1e-8 && payoff>=payoff_min) ? gcUp
             : (tot_trades>0 ? gcDown : gcMuted)));
   y+=16;

   PanelRow("P_QA4","EXPECTANCIA / PIOR MAE",
            StringFormat("%s  /  -%.2f",MoneyText(expectancy),gDayWorstMAE),
            L,y,wDir,PanelPLColor(expectancy));
   y+=17;

   string diag="SEM OPERACOES FECHADAS HOJE";
   color  diag_clr=gcMuted;
   if(gDayLosses==0 && gDayWins>0 && gDayWorstMAE>1e-8)
     {
      // 100% de acerto com MAE alto = perda adiada, nao vantagem.
      diag=StringFormat("100%% DE ACERTO COM MAE DE %.2f - RISCO NAO REALIZADO",gDayWorstMAE);
      diag_clr=gcWarn;
     }
   else if(tot_trades>0 && expectancy>1e-8)
     {
      diag="EXPECTANCIA POSITIVA NO DIA";
      diag_clr=gcUp;
     }
   else if(tot_trades>0)
     {
      diag="EXPECTANCIA NEGATIVA - PAYOFF ABAIXO DO MINIMO";
      diag_clr=gcDown;
     }
   PanelText("P_QA5",diag,L,y,7,diag_clr,FONT_UI_B,ANCHOR_LEFT_UPPER);
   y+=22;

   //--- AUDITORIA / GOVERNANCA (12 + 108)
   PanelSection("P_H_AU","AUDITORIA / GOVERNANCA",L,y);
   y+=12;
   PanelRect("P_AU",X+8,y,W-16,108,gcCard,gcLine);
   y+=7;
   PanelRow("P_AU1","BASKET CONTRACT / HASH",(gContract.active?"FROZEN  "+gContract.configHash:"NONE  "+gCurrentConfigHash),L,y,wDir,(gContract.active?gcAccent:gcMuted)); y+=16;
   PanelRow("P_AU2","THESIS / RECOVERY",(gContract.active?RecoveryThesisToString(gContract.thesisState):"N/A")+"  |  "+RecoveryPermissionText(),L,y,wDir,(gContract.active && gContract.thesisState==RECOVERY_THESIS_INVALIDATED?gcDown:gcMuted)); y+=16;
   PanelRow("P_AU3","BLOCK REASON",(gLastPrimaryBlockReason!=""?gLastPrimaryBlockReason:"NONE"),L,y,wDir,(gLastPrimaryBlockReason!=""?gcWarn:gcMuted)); y+=16;
   PanelRow("P_AU4","EXPOSURE  ATUAL / PROJ.",StringFormat("%.2f / %.2f",gBasket.totalVolume,gProjectedExposure),L,y,wDir,gcTxt); y+=16;
   PanelRow("P_AU5","MARGIN %%  ATUAL / PROJ.",StringFormat("%.0f / %.0f",AccountInfoDouble(ACCOUNT_MARGIN_LEVEL),gProjectedMarginLevel),L,y,wDir,(gProjectedMarginLevel>0.0 && gProjectedMarginLevel<CfgMinMarginLevelPct()?gcDown:gcTxt)); y+=16;
   PanelRow("P_AU6","CAT / PERSIST / NEWS",CatastrophicStateText()+" | "+PersistenceStateText()+" | "+NewsStateText(),L,y,wDir,(gPersistenceState==PERSIST_MISMATCH || gCatastrophicProtectionFailed || gNewsState==NEWS_UNAVAILABLE?gcDown:gcMuted)); y+=17;
   y+=5;

   //--- RELOGIOS (20)
   UpdateClock();
   y+=20;

   //--- BOTOES (nomes preservados: OnChartEvent depende deles)
   //  Linha 1: acoes que MEXEM na operacao.
   //  Linha 2: acao que so libera travas.
   const int bw2=(W-16-8)/2;
   PanelButton("BTN_PAUSE",(gUserEntryPause ? "RETOMAR ENTRADAS" : "PAUSAR ENTRADAS"),
               X+8,y,bw2,26,8,gcTxt,gcAccent,gcAccentDk);

   PanelButton("BTN_CLOSE",(gUserCloseConfirmArmed ? "CONFIRMAR FECHAMENTO" : "FECHAR CESTO"),
               X+8+bw2+8,y,bw2,26,8,
               (has_pos ? gcTxt : gcMuted),
               (gUserCloseConfirmArmed ? gcDown : gcLine),
               gcCardAlt);
   ObjectSetInteger(0,PFX+"BTN_CLOSE",OBJPROP_SELECTABLE,has_pos);
   y+=30;

   PanelButton("BTN_CACHE","LIMPAR CACHE",X+8,y,bw2,24,7,gcTxt,gcLine,gcCardAlt);
   string csvBtn="EXPORTAR CSV";
   color  csvBtnClr=gcTxt, csvBtnBd=gcLine;
   if(gCsvBtnUntil>0 && TimeCurrent()<=gCsvBtnUntil)
     {
      csvBtn=gCsvBtnFeedback;
      bool erro=(StringFind(csvBtn,"ERRO")>=0);
      csvBtnClr=(erro?gcDown:gcUp);
      csvBtnBd =(erro?gcDown:gcUp);
     }
   PanelButton("BTN_CSV",csvBtn,X+8+bw2+8,y,bw2,24,7,csvBtnClr,csvBtnBd,gcCardAlt);

   // Expira a confirmacao de fechamento sem depender de clique.
   if(gUserCloseConfirmArmed && TimeCurrent()>gUserCloseConfirmUntil)
      gUserCloseConfirmArmed=false;

   ChartRedraw(0);
  }

//+------------------------------------------------------------------+
//| End of file                                                      |
//+------------------------------------------------------------------+
