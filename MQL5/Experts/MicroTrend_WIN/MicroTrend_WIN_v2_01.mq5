//+------------------------------------------------------------------+
//|                                      MicroTrend_WIN_v2_01.mq5    |
//| WIN M1 - rompimento de volatilidade + momentum + trailing        |
//| v2.01: telemetria CSV padrao LZ (events/trades) e controle de    |
//|        perdas sem Stop Loss (ver README.md desta pasta).         |
//+------------------------------------------------------------------+
#property copyright "MicroTrend WIN"
#property version   "2.01"
#property strict

#include <Trade/Trade.mqh>

#define EA_NAME     "MicroTrend_WIN"
#define EA_VERSION  "2.01"
#define CSV_SCHEMA  "1.0"

//==================================================================//
//                              INPUTS                              //
//==================================================================//
input group "══════ 01 | IDENTIFICAÇÃO ══════"
input ulong    InpMagicNumber              = 20241105;  // Magic number

input group "══════ 02 | SÍMBOLO E TIMEFRAME ══════"
input ENUM_TIMEFRAMES InpSignalTF          = PERIOD_M1; // Timeframe do sinal

input group "══════ 03 | ESTRATÉGIA / SINAL ══════"
input int      InpATRPeriod                = 14;     // Período do ATR (barras)
input int      InpATRReferencePeriod       = 50;     // Período do ATR de referência (barras)
input int      InpFastEMAPeriod            = 9;      // EMA rápida (barras)
input int      InpSlowEMAPeriod            = 21;     // EMA lenta (barras)
input double   InpBreakoutBufferPoints     = 0.0;    // Folga além da máxima/mínima anterior (pontos)
input double   InpMaxChasePoints           = 15.0;   // NOVO: não perseguir; máx. distância do preço ao nível rompido (pontos)

input group "══════ 04 | FILTROS ══════"
input double   InpMinATRPoints             = 25.0;   // ATR(14) mínimo (pontos)
input double   InpATRExpansionFactor       = 0.90;   // ATR(14) >= ATR(50) * fator
input int      InpMaxSpreadTicks           = 2;      // Spread máximo (ticks); 0 = filtro desativado (v2.00 era 3)

input group "══════ 05 | HORÁRIOS E SESSÕES ══════"
input bool     InpUseTradingHours          = true;   // Operar só na janela B3
input bool     InpCloseAtSessionEnd        = true;   // Fechar posição ao sair da janela
input int      InpServerOffsetHours        = 0;      // hora B3 = hora servidor - offset (Clear: servidor = Brasília => 0; v2.00 usava 3)
input int      InpB3StartHour              = 9;      // Hora inicial B3 (h)
input int      InpB3EndHour                = 17;     // Hora final B3 (h, exclusiva)

input group "══════ 06 | EXECUÇÃO ══════"
input int      InpMaxEntriesPerBar         = 2;      // Entradas por candle; 0 = sem limite (v2.00 era 3)
input int      InpSlippageTicks            = 3;      // Desvio máximo (ticks)

input group "══════ 07 | GESTÃO DE RISCO ══════"
input double   InpLotSize                  = 1.0;    // Lote (contratos)
input bool     InpUseEmergencyExit         = true;   // NOVO: saída de emergência por perda monetária da posição
input double   InpEmergencyLossMoney       = 25.0;   // Perda máxima da posição aberta (R$)
input bool     InpUseLossCooldown          = true;   // NOVO: pausa após operação perdedora
input int      InpCooldownSecAfterLoss     = 90;     // Pausa após perda (segundos)

input group "══════ 08 | STOP LOSS (desativado por padrão) ══════"
input bool     InpUseStopLoss              = false;  // Usar Stop Loss (v2.00 era true)
input int      InpStopLossPoints           = 40;     // Distância do stop (pontos)

input group "══════ 09 | PROFIT / ALVO ══════"
input bool     InpUseTakeProfit            = true;   // Usar Take Profit
input int      InpTakeProfitPoints         = 120;    // Alvo (pontos)
input bool     InpUseTimeExit              = true;   // NOVO: saída por tempo se a posição não andou
input int      InpMaxHoldMinutes           = 8;      // Tempo máximo sem atingir o gatilho de break-even (minutos)

input group "══════ 10 | GERENCIAMENTO DE POSIÇÃO ══════"
input bool     InpUseInvalidationExit      = true;   // NOVO: sai se o rompimento falhar (preço volta ao nível rompido)
input int      InpInvalidationPoints       = 30;     // Retorno abaixo/acima do nível rompido que invalida (pontos)
input bool     InpUseBreakEven             = true;   // Usar break-even
input int      InpBreakEvenTriggerPoints   = 40;     // Lucro para ativar break-even (pontos)
input int      InpBreakEvenOffsetPoints    = 5;      // Offset do break-even (pontos)
input bool     InpTrailAfterBreakEven      = true;   // Usar trailing ATR
input int      InpTrailStartPoints         = 60;     // Lucro para iniciar trailing (pontos)
input double   InpTrailATRFactor           = 0.80;   // Distância do trailing = ATR * fator
input int      InpMinTrailPoints           = 20;     // Distância mínima do trailing (pontos)

input group "══════ 11 | LIMITES DIÁRIOS ══════"
input bool     InpUseDailyLossLimit        = true;   // NOVO: parar entradas ao atingir perda do dia
input double   InpMaxDailyLossMoney        = 40.0;   // Perda diária máxima (R$, realizado + flutuante)
input bool     InpUseDailyTarget           = false;  // NOVO: parar entradas ao atingir meta do dia
input double   InpDailyTargetMoney         = 60.0;   // Meta diária (R$)
input bool     InpUseMaxTradesPerDay       = true;   // NOVO: limitar operações por dia
input int      InpMaxTradesPerDay          = 30;     // Máximo de operações encerradas por dia

// Fechamento obrigatório 17:30 (padrão LZ) e TP/SL virtuais (tester da Clear)
#include <LZ/LZB3Eod.mqh>
#include <LZ/LZB3Virtual.mqh>

input group "══════ 12 | PAINEL ══════"
input bool     InpShowDashboard            = true;   // Mostrar painel
input int      InpPanelX                   = 10;     // Posição X (px)
input int      InpPanelY                   = 20;     // Posição Y (px)
input color    InpPanelBg                  = C'30,30,40';
input color    InpPanelFg                  = clrWhite;
input color    InpPanelBorder              = C'90,90,110';
input color    InpPanelLabelColor          = clrLightGray;
input color    InpPanelPositive            = clrLime;
input color    InpPanelNegative            = clrTomato;

input group "══════ 13 | TELEMETRIA / CSV / LOGS ══════"
input bool     InpCsvEnabled               = true;   // Gravar CSV padrão LZ (events + trades)
input bool     InpCsvMarketState           = true;   // Gravar MARKET_STATE a cada candle novo

input group "══════ 14 | AVANÇADO / DIAGNÓSTICO ══════"
input bool     InpDiagnosticMode           = true;   // Imprimir [BAR] a cada candle no Experts

//==================================================================//
//                          PAINEL (objetos)                        //
//==================================================================//
#define OBJ_BG      "MTWIN2_BG"
#define OBJ_TITLE   "MTWIN2_TITLE"
#define OBJ_L_PROF  "MTWIN2_L_PROF"
#define OBJ_V_PROF  "MTWIN2_V_PROF"
#define OBJ_L_WL    "MTWIN2_L_WL"
#define OBJ_V_WL    "MTWIN2_V_WL"
#define OBJ_L_WR    "MTWIN2_L_WR"
#define OBJ_V_WR    "MTWIN2_V_WR"
#define OBJ_L_TRD   "MTWIN2_L_TRD"
#define OBJ_V_TRD   "MTWIN2_V_TRD"
#define OBJ_L_BLK   "MTWIN2_L_BLK"
#define OBJ_V_BLK   "MTWIN2_V_BLK"
#define OBJ_L_NOTE  "MTWIN2_L_NOTE"

#define PANEL_W 300
#define PANEL_H 196

struct DailyStats
  {
   double profit;
   int    wins;
   int    losses;
   int    total;
  };

//==================================================================//
//                              ESTADO                              //
//==================================================================//
CTrade   trade;
int      atrHandle       = INVALID_HANDLE;
int      atrRefHandle    = INVALID_HANDLE;
int      fastEmaHandle   = INVALID_HANDLE;
int      slowEmaHandle   = INVALID_HANDLE;
double   pointSize       = 0.0;
double   tickSize        = 0.0;
double   tickValue       = 0.0;
int      g_devPts        = 10;
datetime lastBarTime     = 0;
datetime lastDashUpdate  = 0;
int      entriesThisBar  = 0;
bool     buyBreakArmed   = true;
bool     sellBreakArmed  = true;

// diário
int      g_dayKey        = 0;
double   g_dayRealized   = 0.0;   // líquido realizado hoje (R$)
int      g_tradesToday   = 0;
double   g_floatMoney    = 0.0;   // flutuante da posição do EA (R$, calculado por pontos)
string   g_blockTxt      = "-";

// cooldown
datetime g_lastLossTime  = 0;

// valores do último cálculo (para o CSV)
double   g_atrPts = 0.0, g_atrRefPts = 0.0, g_emaF = 0.0, g_emaS = 0.0;

// telemetria
string   g_instanceId    = "";
ulong    g_evSeq         = 0;
datetime g_initTime      = 0;
datetime g_lastBlockBar  = 0;
string   g_lastBlockCode = "";
int      g_lastBlockDir  = 0;
ulong    g_lastTradeDeal = 0;

// campos de trailing para o próximo evento POSITION_MODIFY
string   g_trMode = "";
bool     g_trActive = false;
double   g_trAct = EMPTY_VALUE, g_trDistT = EMPTY_VALUE, g_trDistA = EMPTY_VALUE;

// contexto da entrada em andamento
int      g_ctxDir        = 0;
double   g_ctxReq        = 0.0;
double   g_ctxSL         = 0.0;
double   g_ctxTP         = 0.0;
double   g_ctxLevel      = 0.0;
double   g_ctxAtrPts     = 0.0;
double   g_ctxSpreadTk   = 0.0;
double   g_ctxEmergency  = 0.0;

// posição ativa (uma por vez)
ulong    g_posId         = 0;
datetime g_openTime      = 0;
double   g_openPrice     = 0.0;
int      g_dir           = 0;
double   g_breakLevel    = 0.0;
double   g_mfePts        = 0.0;
double   g_maePts        = 0.0;
double   g_initSL        = 0.0;
double   g_initTP        = 0.0;
double   g_finalSL       = 0.0;
double   g_finalTP       = 0.0;
double   g_entryReq      = 0.0;
double   g_entryAtrPts   = 0.0;
double   g_entrySpreadTk = 0.0;
bool     g_beDone        = false;
bool     g_trailDone     = false;
string   g_pendingExit   = "";
datetime g_lastCloseTry  = 0;

//==================================================================//
//                              INIT                                //
//==================================================================//
int OnInit()
  {
   if(StringFind(_Symbol,"WIN") < 0)
     {
      Print("[FATAL] Este EA foi feito para símbolos WIN. Símbolo atual: ",_Symbol);
      return(INIT_FAILED);
     }
   if(InpATRPeriod < 2 || InpATRReferencePeriod < 2 ||
      InpFastEMAPeriod < 2 || InpSlowEMAPeriod < 2 ||
      InpMinATRPoints < 0.0 || InpATRExpansionFactor < 0.0 ||
      InpBreakoutBufferPoints < 0.0 || InpLotSize <= 0.0 ||
      InpMaxEntriesPerBar < 0 || InpMaxSpreadTicks < 0 ||
      InpMaxChasePoints < 0.0 || InpEmergencyLossMoney < 0.0 ||
      InpCooldownSecAfterLoss < 0 || InpMaxHoldMinutes < 0 ||
      InpInvalidationPoints < 0 || InpMaxDailyLossMoney < 0.0 ||
      InpMaxTradesPerDay < 0)
     {
      Print("[FATAL] Há parâmetros de entrada inválidos. Revise períodos, ATR, volume e limites.");
      return(INIT_FAILED);
     }

   pointSize = SymbolInfoDouble(_Symbol,SYMBOL_POINT);
   tickSize  = SymbolInfoDouble(_Symbol,SYMBOL_TRADE_TICK_SIZE);
   tickValue = SymbolInfoDouble(_Symbol,SYMBOL_TRADE_TICK_VALUE);
   if(pointSize <= 0.0 || tickSize <= 0.0 || tickValue <= 0.0)
     {
      Print("[FATAL] POINT, TICK_SIZE ou TICK_VALUE inválido.");
      return(INIT_FAILED);
     }

   atrHandle     = iATR(_Symbol,InpSignalTF,InpATRPeriod);
   atrRefHandle  = iATR(_Symbol,InpSignalTF,InpATRReferencePeriod);
   fastEmaHandle = iMA(_Symbol,InpSignalTF,InpFastEMAPeriod,0,MODE_EMA,PRICE_CLOSE);
   slowEmaHandle = iMA(_Symbol,InpSignalTF,InpSlowEMAPeriod,0,MODE_EMA,PRICE_CLOSE);

   if(atrHandle == INVALID_HANDLE || atrRefHandle == INVALID_HANDLE ||
      fastEmaHandle == INVALID_HANDLE || slowEmaHandle == INVALID_HANDLE)
     {
      Print("[FATAL] Falha ao criar um ou mais indicadores.");
      return(INIT_FAILED);
     }

   if(!IsVolumeValid(InpLotSize))
     {
      PrintFormat("[FATAL] Volume %.2f incompatível com mínimo/passos do ativo. Min=%.2f Step=%.2f Max=%.2f",
                  InpLotSize,
                  SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_MIN),
                  SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_STEP),
                  SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_MAX));
      return(INIT_FAILED);
     }

   g_devPts = (int)MathMax(1,InpSlippageTicks * tickSize / pointSize);
   trade.SetExpertMagicNumber(InpMagicNumber);
   trade.SetDeviationInPoints(g_devPts);
   trade.SetTypeFillingBySymbol(_Symbol);
   trade.SetAsyncMode(false);

   g_initTime   = TimeCurrent();
   g_instanceId = StringFormat("%I64u_%X",InpMagicNumber,(uint)TimeLocal());

   RollDayIfNeeded(true);

   if(InpShowDashboard)
     {
      CreateDashboard();
      UpdateDashboard();
     }

   MqlDateTime srv, b3;
   TimeToStruct(TimeCurrent(),srv);
   TimeToStruct(GetB3Now(),b3);

   Print("========================================================");
   Print("MicroTrend WIN v2.01 iniciado");
   Print("Símbolo=",_Symbol," | TF sinal=",EnumToString(InpSignalTF),
         " | Point=",DoubleToString(pointSize,_Digits),
         " | TickSize=",DoubleToString(tickSize,_Digits),
         " | TickValue=R$ ",DoubleToString(tickValue,2));
   PrintFormat("[01-05] Servidor=%02d:%02d | B3 calculado=%02d:%02d | Offset=%d h | janela B3 %02d-%02d | EOD %02d:%02d (servidor)",
               srv.hour,srv.min,b3.hour,b3.min,InpServerOffsetHours,InpB3StartHour,InpB3EndHour,InpEodHora,InpEodMinuto);
   PrintFormat("[03-04] EMA %d/%d | ATR %d/%d | ATR mín %.1f pts | expansão %.2f | spread máx %d ticks | chase máx %.0f pts",
               InpFastEMAPeriod,InpSlowEMAPeriod,InpATRPeriod,InpATRReferencePeriod,
               InpMinATRPoints,InpATRExpansionFactor,InpMaxSpreadTicks,InpMaxChasePoints);
   PrintFormat("[06-07] Lote %.2f | entradas/candle=%d | emergência %s R$ %.2f | cooldown pós-perda %s %d s",
               InpLotSize,InpMaxEntriesPerBar,(InpUseEmergencyExit?"ON":"OFF"),InpEmergencyLossMoney,
               (InpUseLossCooldown?"ON":"OFF"),InpCooldownSecAfterLoss);
   PrintFormat("[08-09] SL %s (%d pts) | TP %s (%d pts) | saída por tempo %s %d min | stops %s",
               (InpUseStopLoss?"ON":"OFF"),InpStopLossPoints,(InpUseTakeProfit?"ON":"OFF"),InpTakeProfitPoints,
               (InpUseTimeExit?"ON":"OFF"),InpMaxHoldMinutes,(InpStopsServidor?"SERVIDOR":"VIRTUAIS"));
   PrintFormat("[10] invalidação %s (%d pts) | BE %s %d/+%d | trailing %s a partir de %d / %.2f ATR",
               (InpUseInvalidationExit?"ON":"OFF"),InpInvalidationPoints,
               (InpUseBreakEven?"ON":"OFF"),InpBreakEvenTriggerPoints,InpBreakEvenOffsetPoints,
               (InpTrailAfterBreakEven?"ON":"OFF"),InpTrailStartPoints,InpTrailATRFactor);
   PrintFormat("[11] perda diária %s R$ %.2f | meta %s R$ %.2f | máx. operações %s %d",
               (InpUseDailyLossLimit?"ON":"OFF"),InpMaxDailyLossMoney,
               (InpUseDailyTarget?"ON":"OFF"),InpDailyTargetMoney,
               (InpUseMaxTradesPerDay?"ON":"OFF"),InpMaxTradesPerDay);
   Print("RISCO: sem Stop Loss de servidor a posição fica exposta até TP, invalidação, tempo, emergência ou 17:30.");
   Print("RISCO: saídas de emergência/invalidação/tempo são por software; sem terminal/VPS conectado não protegem.");
   Print("========================================================");

   Ev("INIT","INFO","","INIT",
      StringFormat("v%s tf=%s lot=%.2f sl=%s tp=%s offset=%d stops=%s emergency=%s/%.2f dailyloss=%s/%.2f",
                   EA_VERSION,EnumToString(InpSignalTF),InpLotSize,(InpUseStopLoss?"true":"false"),
                   (InpUseTakeProfit?"true":"false"),InpServerOffsetHours,(InpStopsServidor?"SERVER":"VIRTUAL"),
                   (InpUseEmergencyExit?"true":"false"),InpEmergencyLossMoney,
                   (InpUseDailyLossLimit?"true":"false"),InpMaxDailyLossMoney));
   return(INIT_SUCCEEDED);
  }

//+------------------------------------------------------------------+
void OnDeinit(const int reason)
  {
   Ev("DEINIT","INFO","","DEINIT",StringFormat("reason=%d",reason));
   if(atrHandle    != INVALID_HANDLE) IndicatorRelease(atrHandle);
   if(atrRefHandle != INVALID_HANDLE) IndicatorRelease(atrRefHandle);
   if(fastEmaHandle!= INVALID_HANDLE) IndicatorRelease(fastEmaHandle);
   if(slowEmaHandle!= INVALID_HANDLE) IndicatorRelease(slowEmaHandle);
   DestroyDashboard();
  }

//==================================================================//
//                              TICK                                //
//==================================================================//
void OnTick()
  {
   MqlTick tick;
   if(!SymbolInfoTick(_Symbol,tick) || tick.bid <= 0.0 || tick.ask <= 0.0)
      return;

   RollDayIfNeeded(false);

   if(InpShowDashboard && TimeCurrent()-lastDashUpdate >= 2)
     {
      UpdateDashboard();
      lastDashUpdate = TimeCurrent();
     }

   // Gestão vem antes dos filtros de entrada. Spread alto não pode congelar o trailing.
   LZV_Manage((long)InpMagicNumber,g_devPts);   // TP/SL virtuais (no-op com stops de servidor)
   double atrClosed = ReadOneBuffer(atrHandle,1);
   ManageOurPositions(tick.bid,tick.ask,atrClosed);

   // Fechamento obrigatório do dia (padrão LZ, 17:30 servidor)
   if(LZEod_Tick((long)InpMagicNumber,(long)InpMagicNumber,g_devPts))
      return;

   if(InpUseTradingHours && !IsTradingHour())
     {
      g_blockTxt = "SESSION_CLOSED";
      if(InpCloseAtSessionEnd)
         CloseOurPositions();
      return;
     }

   int neededBars = MathMax(InpATRReferencePeriod,InpSlowEMAPeriod) + 5;
   if(Bars(_Symbol,InpSignalTF) < neededBars)
     {
      g_blockTxt = "DATA_NOT_READY";
      return;
     }

   MqlRates rates[];
   ArraySetAsSeries(rates,true);
   if(CopyRates(_Symbol,InpSignalTF,0,3,rates) < 3)
      return;

   // CopyBuffer(start=1,count=2): índice 0 = candle shift 2; índice 1 = candle fechado shift 1.
   double fastEma[2], slowEma[2];
   if(CopyBuffer(fastEmaHandle,0,1,2,fastEma) != 2)
      return;
   if(CopyBuffer(slowEmaHandle,0,1,2,slowEma) != 2)
      return;

   double atrRef = ReadOneBuffer(atrRefHandle,1);
   if(atrClosed <= 0.0 || atrRef <= 0.0)
      return;

   bool isNewBar = (rates[0].time != lastBarTime);
   if(isNewBar)
     {
      lastBarTime    = rates[0].time;
      entriesThisBar = 0;
      buyBreakArmed  = true;
      sellBreakArmed = true;
     }

   double spreadTicks = (tick.ask-tick.bid)/tickSize;
   bool spreadOK = (InpMaxSpreadTicks <= 0 || spreadTicks <= InpMaxSpreadTicks);

   double atrPoints = atrClosed/pointSize;
   bool volatilityOK = (atrPoints >= InpMinATRPoints &&
                        atrClosed >= atrRef*InpATRExpansionFactor);

   double previousClose = rates[1].close;
   double emaFastClosed = fastEma[1];
   double emaSlowClosed = slowEma[1];
   g_atrPts = atrPoints; g_atrRefPts = atrRef/pointSize;
   g_emaF = emaFastClosed; g_emaS = emaSlowClosed;

   // Direção exige alinhamento das médias e preço do candle fechado do lado correto.
   bool buyTrend  = (emaFastClosed > emaSlowClosed && previousClose > emaFastClosed);
   bool sellTrend = (emaFastClosed < emaSlowClosed && previousClose < emaFastClosed);

   double buyLevel  = rates[1].high + InpBreakoutBufferPoints*pointSize;
   double sellLevel = rates[1].low  - InpBreakoutBufferPoints*pointSize;

   // O rompimento fica armado até ser executado ou o preço voltar para dentro da faixa.
   if(tick.bid <= buyLevel)  buyBreakArmed  = true;
   if(tick.bid >= sellLevel) sellBreakArmed = true;

   bool buyBreak  = (buyBreakArmed  && tick.bid > buyLevel);
   bool sellBreak = (sellBreakArmed && tick.bid < sellLevel);

   if(isNewBar)
     {
      if(InpDiagnosticMode)
        {
         MqlDateTime b3;
         TimeToStruct(rates[0].time-InpServerOffsetHours*3600,b3);
         PrintFormat("[BAR] %s B3=%02d:%02d C1=%.2f EMA%d=%.2f EMA%d=%.2f ATR=%.1f ATRref=%.1f spread=%.2f ticks | vol=%s | trend B/S=%s/%s",
                     TimeToString(rates[0].time,TIME_DATE|TIME_MINUTES),b3.hour,b3.min,
                     previousClose,InpFastEMAPeriod,emaFastClosed,InpSlowEMAPeriod,emaSlowClosed,
                     atrPoints,atrRef/pointSize,spreadTicks,
                     (volatilityOK?"OK":"BAIXA"),
                     (buyTrend?"SIM":"nao"),(sellTrend?"SIM":"nao"));
        }
      if(InpCsvMarketState)
         Ev("MARKET_STATE","INFO","","",
            StringFormat("vol=%s trendB=%s trendS=%s prevHigh=%.0f prevLow=%.0f prevClose=%.0f",
                         (volatilityOK?"OK":"LOW"),(buyTrend?"true":"false"),(sellTrend?"true":"false"),
                         rates[1].high,rates[1].low,previousClose));
     }

   // Uma posição por vez.
   if(HasOurPosition())
     {
      g_blockTxt = "EM_POSICAO";
      if(buyBreak)  buyBreakArmed  = false;
      if(sellBreak) sellBreakArmed = false;
      return;
     }

   int dir = 0;
   double level = 0.0, chase = 0.0;
   if(buyBreak && buyTrend)        { dir = 1;  level = buyLevel;  chase = (tick.bid-buyLevel)/pointSize; }
   else if(sellBreak && sellTrend) { dir = -1; level = sellLevel; chase = (sellLevel-tick.bid)/pointSize; }
   if(dir == 0)
     {
      g_blockTxt = "AGUARDA_SINAL";
      return;
     }

   // Portões de entrada (cada bloqueio vira evento BLOCK com reason_code)
   string rc = "", det = "";
   if(!volatilityOK)
     { rc = "VOLATILITY_LOW"; det = StringFormat("ATR %.1f pts (min %.1f) ref %.1f x %.2f",atrPoints,InpMinATRPoints,atrRef/pointSize,InpATRExpansionFactor); }
   else if(!spreadOK)
     { rc = "SPREAD_HIGH"; det = StringFormat("spread %.2f ticks > max %d",spreadTicks,InpMaxSpreadTicks); }
   else if(HasForeignNettingPosition())
     { rc = "MAX_POSITIONS"; det = "posição de outro magic/manual no símbolo (netting)"; }
   else if(InpMaxEntriesPerBar > 0 && entriesThisBar >= InpMaxEntriesPerBar)
     { rc = "MAX_ENTRIES_BAR"; det = StringFormat("%d entradas no candle (max %d)",entriesThisBar,InpMaxEntriesPerBar); }
   else if(LZEod_NoNewEntries())
     { rc = "SESSION_ENDING"; det = "faixa de minutos antes do fechamento do dia"; }
   else if(InpUseDailyLossLimit && (g_dayRealized+g_floatMoney) <= -InpMaxDailyLossMoney)
     { rc = "DAILY_LOSS_REACHED"; det = StringFormat("pnl dia R$ %.2f <= -%.2f",g_dayRealized+g_floatMoney,InpMaxDailyLossMoney); }
   else if(InpUseDailyTarget && (g_dayRealized+g_floatMoney) >= InpDailyTargetMoney)
     { rc = "DAILY_TARGET_REACHED"; det = StringFormat("pnl dia R$ %.2f >= %.2f",g_dayRealized+g_floatMoney,InpDailyTargetMoney); }
   else if(InpUseMaxTradesPerDay && g_tradesToday >= InpMaxTradesPerDay)
     { rc = "MAX_TRADES_DAY"; det = StringFormat("%d operações hoje (max %d)",g_tradesToday,InpMaxTradesPerDay); }
   else if(InpUseLossCooldown && g_lastLossTime > 0 && TimeCurrent()-g_lastLossTime < InpCooldownSecAfterLoss)
     { rc = "COOLDOWN"; det = StringFormat("%d s desde a última perda (pausa %d s)",(int)(TimeCurrent()-g_lastLossTime),InpCooldownSecAfterLoss); }
   else if(InpMaxChasePoints > 0.0 && chase > InpMaxChasePoints)
     { rc = "CHASE_TOO_FAR"; det = StringFormat("preço %.1f pts além do nível %.0f (max %.1f)",chase,level,InpMaxChasePoints); }

   if(rc != "")
     {
      g_blockTxt = rc;
      LogBlockOnce(rc,det,dir,rates[0].time);
      return;
     }

   g_blockTxt = "ENTRANDO";
   if(OpenTrade(dir,atrPoints,spreadTicks,level,chase))
     {
      entriesThisBar++;
      buyBreakArmed  = false;
      sellBreakArmed = false;
     }
  }

//+------------------------------------------------------------------+
void OnTradeTransaction(const MqlTradeTransaction &trans,
                        const MqlTradeRequest &request,
                        const MqlTradeResult &result)
  {
   if(trans.type != TRADE_TRANSACTION_DEAL_ADD)
      return;

   ulong deal = trans.deal;
   if(deal == 0 || !HistoryDealSelect(deal))
      return;
   if(HistoryDealGetString(deal,DEAL_SYMBOL) != _Symbol ||
      (ulong)HistoryDealGetInteger(deal,DEAL_MAGIC) != InpMagicNumber)
      return;

   long entry = HistoryDealGetInteger(deal,DEAL_ENTRY);
   if(entry == DEAL_ENTRY_IN)
      OnDealEntry(deal);
   else if(entry == DEAL_ENTRY_OUT || entry == DEAL_ENTRY_INOUT || entry == DEAL_ENTRY_OUT_BY)
      OnDealExit(deal);

   RefreshDaily();
   if(InpShowDashboard)
      UpdateDashboard();
  }

//==================================================================//
//                          UTILIDADES                              //
//==================================================================//
double ReadOneBuffer(const int handle,const int shift)
  {
   if(handle == INVALID_HANDLE)
      return 0.0;
   double value[1];
   if(CopyBuffer(handle,0,shift,1,value) != 1)
      return 0.0;
   return value[0];
  }

//+------------------------------------------------------------------+
datetime GetB3Now()
  {
   return (TimeCurrent()-(InpServerOffsetHours*3600));
  }

//+------------------------------------------------------------------+
bool IsTradingHour()
  {
   MqlDateTime dt;
   TimeToStruct(GetB3Now(),dt);
   if(InpB3StartHour == InpB3EndHour)
      return true;
   if(InpB3StartHour < InpB3EndHour)
      return (dt.hour >= InpB3StartHour && dt.hour < InpB3EndHour);
   return (dt.hour >= InpB3StartHour || dt.hour < InpB3EndHour);
  }

//+------------------------------------------------------------------+
double RoundToTick(const double price)
  {
   if(tickSize <= 0.0)
      return NormalizeDouble(price,_Digits);
   return NormalizeDouble(MathRound(price/tickSize)*tickSize,_Digits);
  }

//+------------------------------------------------------------------+
// Pontos -> R$ pelo tick value do contrato (não depende de POSITION_PROFIT,
// que no tester da Clear pode vir desalinhado do bid/ask).
double PointsToMoney(const double pts,const double volume)
  {
   return pts*pointSize/tickSize*tickValue*volume;
  }

//+------------------------------------------------------------------+
bool IsVolumeValid(const double volume)
  {
   double minVol = SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_MIN);
   double maxVol = SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_MAX);
   double step   = SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_STEP);
   if(step <= 0.0 || volume < minVol-1e-8 || volume > maxVol+1e-8)
      return false;
   double steps = (volume-minVol)/step;
   return (MathAbs(steps-MathRound(steps)) < 1e-7);
  }

//+------------------------------------------------------------------+
bool TradeRequestAccepted()
  {
   uint rc = trade.ResultRetcode();
   return (rc == TRADE_RETCODE_DONE || rc == TRADE_RETCODE_DONE_PARTIAL ||
           rc == TRADE_RETCODE_PLACED);
  }

//+------------------------------------------------------------------+
bool InitialStopsAreValid(const bool isBuy,const double bid,const double ask,
                          const double sl,const double tp)
  {
   long stopsLevel = SymbolInfoInteger(_Symbol,SYMBOL_TRADE_STOPS_LEVEL);
   double minDist = stopsLevel*pointSize;
   if(isBuy)
     {
      if(sl > 0.0 && bid-sl < minDist-1e-8) return false;
      if(tp > 0.0 && tp-bid < minDist-1e-8) return false;
     }
   else
     {
      if(sl > 0.0 && sl-ask < minDist-1e-8) return false;
      if(tp > 0.0 && ask-tp < minDist-1e-8) return false;
     }
   return true;
  }

//+------------------------------------------------------------------+
bool HasOurPosition()
  {
   for(int i=PositionsTotal()-1;i>=0;i--)
     {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0 || !PositionSelectByTicket(ticket))
         continue;
      if(PositionGetString(POSITION_SYMBOL) == _Symbol &&
         (ulong)PositionGetInteger(POSITION_MAGIC) == InpMagicNumber)
         return true;
     }
   return false;
  }

//+------------------------------------------------------------------+
bool HasForeignNettingPosition()
  {
   long marginMode = AccountInfoInteger(ACCOUNT_MARGIN_MODE);
   if(marginMode == ACCOUNT_MARGIN_MODE_RETAIL_HEDGING)
      return false;
   if(!PositionSelect(_Symbol))
      return false;
   return ((ulong)PositionGetInteger(POSITION_MAGIC) != InpMagicNumber);
  }

//==================================================================//
//                            ENTRADA                               //
//==================================================================//
bool OpenTrade(const int dir,const double atrPoints,const double spreadTicks,
               const double level,const double chase)
  {
   bool isBuy = (dir > 0);
   double ask = SymbolInfoDouble(_Symbol,SYMBOL_ASK);
   double bid = SymbolInfoDouble(_Symbol,SYMBOL_BID);
   if(ask <= 0.0 || bid <= 0.0)
      return false;

   double ref = (isBuy ? ask : bid);
   double sl = 0.0, tp = 0.0;
   if(InpUseStopLoss && InpStopLossPoints > 0)
      sl = RoundToTick(isBuy ? ref-InpStopLossPoints*pointSize : ref+InpStopLossPoints*pointSize);
   if(InpUseTakeProfit && InpTakeProfitPoints > 0)
      tp = RoundToTick(isBuy ? ref+InpTakeProfitPoints*pointSize : ref-InpTakeProfitPoints*pointSize);

   string sigTxt = (isBuy ? "BUY" : "SELL");
   if(InpStopsServidor && !InitialStopsAreValid(isBuy,bid,ask,sl,tp))
     {
      long sl_ = SymbolInfoInteger(_Symbol,SYMBOL_TRADE_STOPS_LEVEL);
      g_blockTxt = "STOPS_INVALID";
      Ev("BLOCK","WARN","BLOCK","STOPS_INVALID",
         StringFormat("SL/TP menor que a distância mínima do ativo. StopsLevel=%d pts",(int)sl_),sigTxt);
      return false;
     }

   // contexto antes do envio: o OnTradeTransaction pode chegar logo após o retorno
   g_ctxDir = dir; g_ctxReq = ref; g_ctxSL = sl; g_ctxTP = tp; g_ctxLevel = level;
   g_ctxAtrPts = atrPoints; g_ctxSpreadTk = spreadTicks;
   g_ctxEmergency = InpUseEmergencyExit ? InpEmergencyLossMoney : 0.0;

   Ev("SIGNAL","INFO","PASS","BREAKOUT",
      StringFormat("%s nível=%.0f chase=%.1f pts ATR=%.1f spread=%.2f ticks",sigTxt,level,chase,atrPoints,spreadTicks),sigTxt,
      0,"",ref);
   Ev("ORDER_SEND","INFO","","",
      StringFormat("%s lote=%.2f sl=%.0f tp=%.0f",sigTxt,InpLotSize,sl,tp),sigTxt,0,"",ref,0.0,InpLotSize);

   double srvSL = InpStopsServidor ? sl : 0.0;
   double srvTP = InpStopsServidor ? tp : 0.0;
   bool sent = isBuy ? trade.Buy(InpLotSize,_Symbol,0.0,srvSL,srvTP,"MicroTrend v2.01 BUY")
                     : trade.Sell(InpLotSize,_Symbol,0.0,srvSL,srvTP,"MicroTrend v2.01 SELL");
   if(!sent || !TradeRequestAccepted())
     {
      PrintFormat("[ERRO %s] ret=%u (%s) ref=%.2f SL=%.2f TP=%.2f",sigTxt,
                  trade.ResultRetcode(),trade.ResultRetcodeDescription(),ref,sl,tp);
      Ev("ORDER_REJECTED","ERROR","BLOCK","BROKER_REJECT",
         "ordem recusada pelo servidor",sigTxt,trade.ResultRetcode(),trade.ResultRetcodeDescription(),
         ref,0.0,InpLotSize,trade.ResultOrder());
      g_ctxDir = 0;
      return false;
     }

   if(!InpStopsServidor)
      LZV_Register((long)InpMagicNumber,tp,sl);

   PrintFormat("[%s EXECUTADO] preço=%.2f lote=%.2f ATR=%.1f pts spread=%.2f ticks SL=%.2f TP=%.2f",
               sigTxt,trade.ResultPrice(),InpLotSize,atrPoints,spreadTicks,sl,tp);
   Ev("ORDER_PLACED","INFO","PASS","",
      "ordem aceita",sigTxt,trade.ResultRetcode(),trade.ResultRetcodeDescription(),
      ref,trade.ResultPrice(),trade.ResultVolume(),trade.ResultOrder(),trade.ResultDeal());
   return true;
  }

//==================================================================//
//                    GERENCIAMENTO DA POSIÇÃO                      //
//==================================================================//
void ManageOurPositions(const double bid,const double ask,const double atrValue)
  {
   g_floatMoney = 0.0;
   for(int i=PositionsTotal()-1;i>=0;i--)
     {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0 || !PositionSelectByTicket(ticket))
         continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol ||
         (ulong)PositionGetInteger(POSITION_MAGIC) != InpMagicNumber)
         continue;
      ManagePosition(ticket,bid,ask,atrValue);
     }
  }

//+------------------------------------------------------------------+
// Fecha a posição por regra do EA registrando o motivo (exit_reason do CSV).
bool ClosePos(const ulong ticket,const string exitCode,const string detail)
  {
   datetime now = TimeCurrent();
   if(now == g_lastCloseTry)       // no máximo uma tentativa por segundo
      return false;
   g_lastCloseTry = now;
   if(!PositionSelectByTicket(ticket))
      return false;

   bool buy = (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY);
   MqlTradeRequest rq; MqlTradeResult rs; ZeroMemory(rq); ZeroMemory(rs);
   rq.action       = TRADE_ACTION_DEAL;
   rq.position     = ticket;
   rq.symbol       = _Symbol;
   rq.volume       = PositionGetDouble(POSITION_VOLUME);
   rq.type         = buy ? ORDER_TYPE_SELL : ORDER_TYPE_BUY;
   rq.price        = SymbolInfoDouble(_Symbol,buy ? SYMBOL_BID : SYMBOL_ASK);
   rq.deviation    = (ulong)MathMax(g_devPts,10);
   rq.magic        = InpMagicNumber;
   long fm = SymbolInfoInteger(_Symbol,SYMBOL_FILLING_MODE);
   rq.type_filling = ((fm & SYMBOL_FILLING_IOC) != 0) ? ORDER_FILLING_IOC :
                     (((fm & SYMBOL_FILLING_FOK) != 0) ? ORDER_FILLING_FOK : ORDER_FILLING_RETURN);
   rq.comment      = exitCode;

   g_pendingExit = exitCode;
   bool ok = OrderSend(rq,rs);
   bool acc = ok && (rs.retcode == TRADE_RETCODE_DONE || rs.retcode == TRADE_RETCODE_PLACED ||
                     rs.retcode == TRADE_RETCODE_DONE_PARTIAL);
   if(!acc)
     {
      g_pendingExit = "";
      PrintFormat("[ERRO FECHAMENTO %s] ticket=%I64u ret=%u (%s)",exitCode,ticket,rs.retcode,rs.comment);
      Ev("ERROR","ERROR","","CLOSE_FAILED",
         StringFormat("%s: %s",exitCode,detail),"",rs.retcode,rs.comment,rq.price,0.0,rq.volume,rs.order,rs.deal,ticket);
      return false;
     }
   PrintFormat("[FECHAMENTO %s] ticket=%I64u %s",exitCode,ticket,detail);
   Ev("RISK","WARN","","EXIT_"+exitCode,detail,"",rs.retcode,rs.comment,rq.price,rs.price,rq.volume,rs.order,rs.deal,ticket);
   return true;
  }

//+------------------------------------------------------------------+
void CloseOurPositions()
  {
   for(int i=PositionsTotal()-1;i>=0;i--)
     {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0 || !PositionSelectByTicket(ticket))
         continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol ||
         (ulong)PositionGetInteger(POSITION_MAGIC) != InpMagicNumber)
         continue;
      ClosePos(ticket,"SESSION_CLOSE","fim da janela de operação");
     }
  }

//+------------------------------------------------------------------+
// Reconstrói o estado após reinício do EA com posição aberta.
void RestoreState(const ulong ticket,const ulong pid,const double bid,const double ask)
  {
   long type = PositionGetInteger(POSITION_TYPE);
   g_posId      = pid;
   g_openTime   = (datetime)PositionGetInteger(POSITION_TIME);
   g_openPrice  = PositionGetDouble(POSITION_PRICE_OPEN);
   g_dir        = (type == POSITION_TYPE_BUY ? 1 : -1);
   g_breakLevel = g_openPrice;   // nível rompido desconhecido: usa o preço de entrada
   g_mfePts = 0.0; g_maePts = 0.0;
   g_trailDone = false;
   g_entryReq = g_openPrice; g_entryAtrPts = g_atrPts; g_entrySpreadTk = (ask-bid)/tickSize;
   g_initSL = PositionGetDouble(POSITION_SL);
   g_initTP = PositionGetDouble(POSITION_TP);

   double tp = g_initTP, sl = g_initSL;
   if(!InpStopsServidor && LZV_Find(ticket) < 0)
     {
      tp = 0.0; sl = 0.0;
      if(InpUseTakeProfit && InpTakeProfitPoints > 0)
         tp = RoundToTick(g_dir > 0 ? g_openPrice+InpTakeProfitPoints*pointSize : g_openPrice-InpTakeProfitPoints*pointSize);
      if(InpUseStopLoss && InpStopLossPoints > 0)
         sl = RoundToTick(g_dir > 0 ? g_openPrice-InpStopLossPoints*pointSize : g_openPrice+InpStopLossPoints*pointSize);
      LZV_Set(ticket,tp,sl);
      g_initSL = sl; g_initTP = tp;
     }
   g_finalSL = sl; g_finalTP = tp;
   g_beDone = (sl > 0.0 && (g_dir > 0 ? sl >= g_openPrice : sl <= g_openPrice));
   Ev("WARNING","WARN","","POSITION_RESTORED",
      StringFormat("estado reconstruído (MFE/MAE e nível rompido perdidos) tp=%.0f sl=%.0f",tp,sl),"",0,"",0.0,0.0,0.0,0,0,pid);
  }

//+------------------------------------------------------------------+
void ManagePosition(const ulong ticket,const double bid,const double ask,
                    const double atrValue)
  {
   if(!PositionSelectByTicket(ticket))
      return;

   ulong pid        = (ulong)PositionGetInteger(POSITION_IDENTIFIER);
   double volume    = PositionGetDouble(POSITION_VOLUME);
   double openPrice = PositionGetDouble(POSITION_PRICE_OPEN);
   long type        = PositionGetInteger(POSITION_TYPE);
   if(type != POSITION_TYPE_BUY && type != POSITION_TYPE_SELL)
      return;
   bool isBuy = (type == POSITION_TYPE_BUY);

   if(pid != g_posId)
      RestoreState(ticket,pid,bid,ask);

   double profitPts = isBuy ? (bid-openPrice)/pointSize : (openPrice-ask)/pointSize;
   g_floatMoney += PointsToMoney(profitPts,volume);
   if(profitPts > g_mfePts) g_mfePts = profitPts;
   if(profitPts < g_maePts) g_maePts = profitPts;

   // níveis efetivos (servidor ou virtuais)
   double currentSL = PositionGetDouble(POSITION_SL);
   double currentTP = PositionGetDouble(POSITION_TP);
   if(!InpStopsServidor)
      LZV_Get(ticket,currentTP,currentSL);

   // --- 1) Emergência monetária (sem SL, é o teto de perda por posição) ---
   if(InpUseEmergencyExit && InpEmergencyLossMoney > 0.0)
     {
      double lossMoney = -PointsToMoney(profitPts,volume);
      if(lossMoney >= InpEmergencyLossMoney)
        {
         ClosePos(ticket,"EMERGENCY",StringFormat("perda R$ %.2f >= limite %.2f (%.1f pts)",lossMoney,InpEmergencyLossMoney,profitPts));
         return;
        }
     }

   // --- 2) Invalidação: rompimento falhou (preço voltou ao nível rompido) ---
   if(InpUseInvalidationExit && !g_beDone && g_breakLevel > 0.0)
     {
      double back = isBuy ? (g_breakLevel-bid)/pointSize : (ask-g_breakLevel)/pointSize;
      if(back >= InpInvalidationPoints)
        {
         ClosePos(ticket,"SIGNAL_EXIT",StringFormat("rompimento invalidado: %.1f pts além do nível %.0f (limite %d)",back,g_breakLevel,InpInvalidationPoints));
         return;
        }
     }

   // --- 3) Saída por tempo: não andou até o gatilho de break-even ---
   if(InpUseTimeExit && InpMaxHoldMinutes > 0 && !g_beDone && g_openTime > 0 &&
      TimeCurrent()-g_openTime >= InpMaxHoldMinutes*60 &&
      profitPts < InpBreakEvenTriggerPoints)
     {
      ClosePos(ticket,"TIME_EXIT",StringFormat("%d s em posição, lucro %.1f pts < gatilho BE %d",(int)(TimeCurrent()-g_openTime),profitPts,InpBreakEvenTriggerPoints));
      return;
     }

   // --- 4) Break-even e trailing ATR: só apertam a trava de lucro ---
   double desiredSL = currentSL;
   bool hasDesiredSL = false;
   string mode = "";

   if(InpUseBreakEven && profitPts >= InpBreakEvenTriggerPoints)
     {
      desiredSL = RoundToTick(isBuy ? openPrice+InpBreakEvenOffsetPoints*pointSize
                                    : openPrice-InpBreakEvenOffsetPoints*pointSize);
      hasDesiredSL = true;
      mode = "BREAKEVEN";
     }

   double trailDistance = 0.0;
   if(InpTrailAfterBreakEven && profitPts >= InpTrailStartPoints && atrValue > 0.0)
     {
      trailDistance = MathMax(atrValue*InpTrailATRFactor,InpMinTrailPoints*pointSize);
      if(isBuy)
        {
         double trailSL = RoundToTick(bid-trailDistance);
         if(trailSL > openPrice && (!hasDesiredSL || trailSL > desiredSL))
           { desiredSL = trailSL; hasDesiredSL = true; mode = "ATR_TRAIL"; }
        }
      else
        {
         double trailSL = RoundToTick(ask+trailDistance);
         if(trailSL < openPrice && (!hasDesiredSL || trailSL < desiredSL))
           { desiredSL = trailSL; hasDesiredSL = true; mode = "ATR_TRAIL"; }
        }
     }

   if(!hasDesiredSL || desiredSL <= 0.0)
      return;

   bool improves = isBuy ? (currentSL == 0.0 || desiredSL > currentSL+tickSize*0.5)
                         : (currentSL == 0.0 || desiredSL < currentSL-tickSize*0.5);
   if(!improves)
      return;

   g_trMode = mode; g_trActive = (mode == "ATR_TRAIL");
   g_trAct = (mode == "ATR_TRAIL") ? (double)InpTrailStartPoints : (double)InpBreakEvenTriggerPoints;
   g_trDistT = (mode == "ATR_TRAIL") ? trailDistance/pointSize : EMPTY_VALUE;
   g_trDistA = isBuy ? (bid-desiredSL)/pointSize : (desiredSL-ask)/pointSize;

   if(InpStopsServidor)
     {
      long stopsLevel  = SymbolInfoInteger(_Symbol,SYMBOL_TRADE_STOPS_LEVEL);
      long freezeLevel = SymbolInfoInteger(_Symbol,SYMBOL_TRADE_FREEZE_LEVEL);
      double minDist = MathMax(stopsLevel,freezeLevel)*pointSize;
      if(isBuy && bid-desiredSL < minDist-1e-8) { ClearTrailFields(); return; }
      if(!isBuy && desiredSL-ask < minDist-1e-8) { ClearTrailFields(); return; }

      if(!trade.PositionModify(ticket,desiredSL,currentTP) || !TradeRequestAccepted())
        {
         PrintFormat("[ERRO MODIFY] ticket=%I64u ret=%u (%s) novoSL=%.2f",
                     ticket,trade.ResultRetcode(),trade.ResultRetcodeDescription(),desiredSL);
         Ev("ERROR","ERROR","","MODIFY_FAILED",
            StringFormat("novoSL=%.0f modo=%s",desiredSL,mode),"",
            trade.ResultRetcode(),trade.ResultRetcodeDescription(),0.0,0.0,0.0,0,0,pid,currentSL,desiredSL,profitPts);
         ClearTrailFields();
         return;
        }
     }
   else
      LZV_Set(ticket,currentTP,desiredSL);

   if(mode == "BREAKEVEN") g_beDone = true;
   else { g_beDone = true; g_trailDone = true; }
   g_finalSL = desiredSL; g_finalTP = currentTP;

   PrintFormat("[STOP AJUSTADO] ticket=%I64u modo=%s lucro=%.1f pts SL=%.2f (%s)",
               ticket,mode,profitPts,desiredSL,InpStopsServidor ? "servidor" : "virtual");
   Ev("POSITION_MODIFY","INFO","",mode,
      StringFormat("trava de lucro %s",mode),"",0,"",0.0,0.0,volume,0,0,pid,currentSL,desiredSL,profitPts);
   ClearTrailFields();
  }

//+------------------------------------------------------------------+
void ClearTrailFields()
  {
   g_trMode = ""; g_trActive = false;
   g_trAct = EMPTY_VALUE; g_trDistT = EMPTY_VALUE; g_trDistA = EMPTY_VALUE;
  }

//==================================================================//
//                       DEALS (abertura / saída)                   //
//==================================================================//
void OnDealEntry(const ulong deal)
  {
   ulong  pid   = (ulong)HistoryDealGetInteger(deal,DEAL_POSITION_ID);
   double price = HistoryDealGetDouble(deal,DEAL_PRICE);
   double vol   = HistoryDealGetDouble(deal,DEAL_VOLUME);
   long   dtype = HistoryDealGetInteger(deal,DEAL_TYPE);

   g_posId     = pid;
   g_openTime  = (datetime)HistoryDealGetInteger(deal,DEAL_TIME);
   g_openPrice = price;
   g_dir       = (dtype == DEAL_TYPE_BUY ? 1 : -1);
   g_breakLevel= (g_ctxDir == g_dir ? g_ctxLevel : price);
   g_mfePts = 0.0; g_maePts = 0.0;
   g_beDone = false; g_trailDone = false; g_pendingExit = "";
   g_initSL = g_ctxSL; g_initTP = g_ctxTP; g_finalSL = g_ctxSL; g_finalTP = g_ctxTP;
   g_entryReq = (g_ctxDir == g_dir ? g_ctxReq : price);
   g_entryAtrPts = g_ctxAtrPts; g_entrySpreadTk = g_ctxSpreadTk;

   double slip = (price-g_entryReq)/pointSize*g_dir;   // positivo = pior que o pedido
   Ev("POSITION_OPEN","INFO","PASS","",
      StringFormat("entrada %s preço=%.0f slippage=%.1f pts nível=%.0f",(g_dir>0?"BUY":"SELL"),price,slip,g_breakLevel),
      (g_dir>0?"BUY":"SELL"),0,"",g_entryReq,price,vol,
      (ulong)HistoryDealGetInteger(deal,DEAL_ORDER),deal,pid);
  }

//+------------------------------------------------------------------+
string ExitReasonFromDeal(const ulong deal)
  {
   if(g_pendingExit != "")
      return g_pendingExit;
   string cm = HistoryDealGetString(deal,DEAL_COMMENT);
   long rs   = HistoryDealGetInteger(deal,DEAL_REASON);
   if(rs == DEAL_REASON_TP || cm == "TP_SW")
      return "TP";
   if(rs == DEAL_REASON_SL || cm == "SL_SW")
     {
      if(g_trailDone) return "TRAIL";
      if(g_beDone)    return "BREAKEVEN";
      return "SL";
     }
   if(cm == "EOD_B3")
      return "SESSION_CLOSE";
   if(rs == DEAL_REASON_CLIENT || rs == DEAL_REASON_MOBILE || rs == DEAL_REASON_WEB)
      return "MANUAL";
   return "UNKNOWN";
  }

//+------------------------------------------------------------------+
void OnDealExit(const ulong deal)
  {
   if(deal == g_lastTradeDeal)
      return;
   g_lastTradeDeal = deal;

   ulong pid = (ulong)HistoryDealGetInteger(deal,DEAL_POSITION_ID);
   datetime exitTime  = (datetime)HistoryDealGetInteger(deal,DEAL_TIME);
   double   exitPrice = HistoryDealGetDouble(deal,DEAL_PRICE);
   string   reason    = ExitReasonFromDeal(deal);

   // totais da posição (entrada + saída)
   double gross = 0.0, comm = 0.0, swap = 0.0, vol = 0.0;
   datetime entryTime = g_openTime;
   double entryPrice = g_openPrice;
   if(HistorySelectByPosition(pid))
     {
      int n = HistoryDealsTotal();
      for(int i=0;i<n;i++)
        {
         ulong d = HistoryDealGetTicket(i);
         if(d == 0) continue;
         gross += HistoryDealGetDouble(d,DEAL_PROFIT);
         comm  += HistoryDealGetDouble(d,DEAL_COMMISSION) + HistoryDealGetDouble(d,DEAL_FEE);
         swap  += HistoryDealGetDouble(d,DEAL_SWAP);
         if(HistoryDealGetInteger(d,DEAL_ENTRY) == DEAL_ENTRY_IN)
           {
            vol = HistoryDealGetDouble(d,DEAL_VOLUME);
            entryTime  = (datetime)HistoryDealGetInteger(d,DEAL_TIME);
            entryPrice = HistoryDealGetDouble(d,DEAL_PRICE);
           }
        }
     }
   double net = gross+comm+swap;
   if(vol <= 0.0) vol = HistoryDealGetDouble(deal,DEAL_VOLUME);
   int dir = (g_posId == pid ? g_dir : (HistoryDealGetInteger(deal,DEAL_TYPE) == DEAL_TYPE_SELL ? 1 : -1));

   if(net < -0.0001)
      g_lastLossTime = TimeCurrent();

   Ev("POSITION_CLOSE","INFO","",reason,
      StringFormat("saída %s preço=%.0f líquido=R$ %.2f",reason,exitPrice,net),
      (dir>0?"BUY":"SELL"),0,"",0.0,exitPrice,vol,
      (ulong)HistoryDealGetInteger(deal,DEAL_ORDER),deal,pid);

   WriteTradeCsv(pid,dir,entryTime,exitTime,vol,entryPrice,exitPrice,gross,comm,swap,net,reason);

   g_posId = 0; g_pendingExit = "";
   if(g_ctxDir != 0 && g_ctxDir == dir) g_ctxDir = 0;
  }

//==================================================================//
//                         CSV (padrão LZ)                          //
//==================================================================//
string CsvSafe(string s)
  {
   StringReplace(s,";",",");
   StringReplace(s,"\r"," ");
   StringReplace(s,"\n"," ");
   return s;
  }

string Ts(const datetime t)
  {
   if(t <= 0) return "";
   MqlDateTime d; TimeToStruct(t,d);
   return StringFormat("%04d-%02d-%02d %02d:%02d:%02d",d.year,d.mon,d.day,d.hour,d.min,d.sec);
  }

string Px(const double v)   { return (v == EMPTY_VALUE || v <= 0.0) ? "" : DoubleToString(v,_Digits); }
string Num(const double v,const int dg) { return (v == EMPTY_VALUE) ? "" : DoubleToString(v,dg); }
string Bool(const bool b)   { return b ? "true" : "false"; }

string DowText(const datetime t)
  {
   MqlDateTime d; TimeToStruct(t,d);
   string n[] = {"SUN","MON","TUE","WED","THU","FRI","SAT"};
   return n[d.day_of_week];
  }

string EventsHeader()
  {
   return "schema_version;timestamp_utc;server_time;ea_name;ea_version;symbol;timeframe;magic;instance_id;"
          "event_id;event_type;severity;signal;decision;reason_code;reason_detail;"
          "bid;ask;spread_points;spread_ticks;equity;balance;daily_pnl;position_count;position_direction;"
          "position_volume;position_sl;position_tp;position_profit;"
          "request_price;execution_price;requested_volume;retcode;retcode_description;order_id;deal_id;position_id;"
          "atr_points;atr_ref_points;ema_fast;ema_slow;old_sl;new_sl;profit_points;"
          "trail_mode;trail_active;activation_profit;distance_target;distance_actual";
  }

string TradesHeader()
  {
   return "schema_version;trade_id;ea_name;ea_version;symbol;timeframe;magic;direction;entry_time;exit_time;duration_sec;"
          "volume;entry_price;exit_price;initial_sl;initial_tp;final_sl;final_tp;gross_profit;commission;swap;net_profit;"
          "risk_money;planned_rr;realized_r;mfe_price;mae_price;mfe_money;mae_money;exit_reason;setup;signal;regime;"
          "session;day_of_week;entry_slippage_points;spread_entry_ticks;atr_entry_points;break_level;mfe_points;"
          "mae_points;be_done;trail_done;emergency_loss_money;net_points";
  }

// Abre (ou cria) o arquivo mensal e garante cabeçalho único. Devolve handle posicionado no fim.
int CsvOpen(const string kind,const string header)
  {
   MqlDateTime d; TimeToStruct(TimeCurrent(),d);
   string ym = StringFormat("%04d-%02d",d.year,d.mon);
   string fn = StringFormat("LZTrading\\%s\\%s\\%s_%s_%s.csv",EA_NAME,kind,EA_NAME,kind,ym);
   for(int attempt=0; attempt<2; attempt++)
     {
      int h = FileOpen(fn,FILE_READ|FILE_WRITE|FILE_TXT|FILE_ANSI|FILE_SHARE_READ|FILE_SHARE_WRITE);
      if(h == INVALID_HANDLE)
        {
         PrintFormat("[%s] CSV_ERROR | não abriu %s (erro %d)",EA_NAME,fn,GetLastError());
         return INVALID_HANDLE;
        }
      if(FileSize(h) == 0)
        {
         FileWriteString(h,header+"\r\n");
         FileSeek(h,0,SEEK_END);
         return h;
        }
      FileSeek(h,0,SEEK_SET);
      string first = FileReadString(h);
      StringTrimRight(first);
      if(first == header)
        {
         FileSeek(h,0,SEEK_END);
         return h;
        }
      FileClose(h);
      // cabeçalho diferente: nunca misturar schemas no mesmo arquivo
      PrintFormat("[%s] CSV_ERROR | cabeçalho incompatível em %s; usando arquivo novo por versão",EA_NAME,fn);
      fn = StringFormat("LZTrading\\%s\\%s\\%s_%s_%s_v%s.csv",EA_NAME,kind,EA_NAME,kind,ym,EA_VERSION);
     }
   return INVALID_HANDLE;
  }

//+------------------------------------------------------------------+
void Ev(const string evt,const string sev,const string decision,const string reason,
        const string detail,const string signal="",const uint rc=0,const string rcdesc="",
        const double reqPx=0.0,const double exPx=0.0,const double vol=0.0,
        const ulong order=0,const ulong deal=0,const ulong pos=0,
        const double oldSl=EMPTY_VALUE,const double newSl=EMPTY_VALUE,const double profitPts=EMPTY_VALUE)
  {
   if(!InpCsvEnabled)
      return;
   int h = CsvOpen("events",EventsHeader());
   if(h == INVALID_HANDLE)
      return;

   MqlTick tk;
   double bid = 0.0, ask = 0.0;
   if(SymbolInfoTick(_Symbol,tk)) { bid = tk.bid; ask = tk.ask; }

   // snapshot da posição do EA
   int pcount = 0; string pdir = ""; double pvol = 0.0, psl = 0.0, ptp = 0.0, pprof = EMPTY_VALUE;
   for(int i=PositionsTotal()-1;i>=0;i--)
     {
      ulong tkt = PositionGetTicket(i);
      if(tkt == 0 || !PositionSelectByTicket(tkt)) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol ||
         (ulong)PositionGetInteger(POSITION_MAGIC) != InpMagicNumber) continue;
      pcount++;
      bool b = (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY);
      pdir = b ? "BUY" : "SELL";
      pvol = PositionGetDouble(POSITION_VOLUME);
      psl  = PositionGetDouble(POSITION_SL);
      ptp  = PositionGetDouble(POSITION_TP);
      if(!InpStopsServidor) LZV_Get(tkt,ptp,psl);
      double pts = b ? (bid-PositionGetDouble(POSITION_PRICE_OPEN))/pointSize
                     : (PositionGetDouble(POSITION_PRICE_OPEN)-ask)/pointSize;
      pprof = PointsToMoney(pts,pvol);
     }

   g_evSeq++;
   string line = StringFormat(
      "%s;%s;%s;%s;%s;%s;%s;%I64u;%s;"
      "%s_%I64u;%s;%s;%s;%s;%s;%s;"
      "%s;%s;%s;%s;%s;%s;%s;%d;%s;"
      "%s;%s;%s;%s;"
      "%s;%s;%s;%u;%s;%I64u;%I64u;%I64u;"
      "%s;%s;%s;%s;%s;%s;%s;"
      "%s;%s;%s;%s;%s",
      CSV_SCHEMA,Ts(TimeGMT()),Ts(TimeCurrent()),EA_NAME,EA_VERSION,_Symbol,EnumToString(InpSignalTF),InpMagicNumber,g_instanceId,
      g_instanceId,g_evSeq,evt,sev,signal,decision,CsvSafe(reason),CsvSafe(detail),
      Px(bid),Px(ask),(bid>0&&ask>0)?DoubleToString((ask-bid)/pointSize,1):"",
      (bid>0&&ask>0)?DoubleToString((ask-bid)/tickSize,2):"",
      DoubleToString(AccountInfoDouble(ACCOUNT_EQUITY),2),DoubleToString(AccountInfoDouble(ACCOUNT_BALANCE),2),
      DoubleToString(g_dayRealized+g_floatMoney,2),pcount,pdir,
      pcount>0?DoubleToString(pvol,2):"",Px(psl),Px(ptp),Num(pprof,2),
      Px(reqPx),Px(exPx),vol>0?DoubleToString(vol,2):"",rc,CsvSafe(rcdesc),order,deal,pos,
      Num(g_atrPts,1),Num(g_atrRefPts,1),Num(g_emaF,2),Num(g_emaS,2),
      Px(oldSl),Px(newSl),Num(profitPts,2),
      g_trMode,(g_trMode!=""?Bool(g_trActive):""),Num(g_trAct,1),Num(g_trDistT,1),Num(g_trDistA,1));
   FileWriteString(h,line+"\r\n");
   FileClose(h);
  }

//+------------------------------------------------------------------+
void LogBlockOnce(const string code,const string detail,const int dir,const datetime barTime)
  {
   if(barTime == g_lastBlockBar && code == g_lastBlockCode && dir == g_lastBlockDir)
      return;
   g_lastBlockBar = barTime; g_lastBlockCode = code; g_lastBlockDir = dir;
   if(InpDiagnosticMode)
      PrintFormat("[BLOCK] %s %s | %s",(dir>0?"BUY":"SELL"),code,detail);
   Ev("BLOCK","INFO","BLOCK",code,detail,(dir>0?"BUY":"SELL"));
  }

//+------------------------------------------------------------------+
void WriteTradeCsv(const ulong pid,const int dir,const datetime entryTime,const datetime exitTime,
                   const double vol,const double entryPrice,const double exitPrice,
                   const double gross,const double comm,const double swap,const double net,
                   const string reason)
  {
   if(!InpCsvEnabled)
      return;
   int h = CsvOpen("trades",TradesHeader());
   if(h == INVALID_HANDLE)
      return;

   bool known = (g_posId == pid);
   double iSL = known ? g_initSL : 0.0, iTP = known ? g_initTP : 0.0;
   double riskMoney = 0.0, rr = 0.0, realizedR = 0.0;
   bool hasRisk = (iSL > 0.0 && vol > 0.0);
   if(hasRisk)
     {
      double riskPts = MathAbs(entryPrice-iSL)/pointSize;
      riskMoney = PointsToMoney(riskPts,vol);
      if(iTP > 0.0 && riskPts > 0.0) rr = MathAbs(iTP-entryPrice)/pointSize/riskPts;
      if(riskMoney > 0.0) realizedR = net/riskMoney;
     }
   double mfeP = known ? g_mfePts : 0.0, maeP = known ? g_maePts : 0.0;
   double mfePrice = entryPrice + dir*mfeP*pointSize;
   double maePrice = entryPrice + dir*maeP*pointSize;
   double slip = known ? (entryPrice-g_entryReq)/pointSize*dir : EMPTY_VALUE;
   double netPts = (exitPrice-entryPrice)/pointSize*dir;
   MqlDateTime et; TimeToStruct(entryTime,et);

   string line = StringFormat(
      "%s;%I64u;%s;%s;%s;%s;%I64u;%s;%s;%s;%d;"
      "%s;%s;%s;%s;%s;%s;%s;%s;%s;%s;%s;"
      "%s;%s;%s;%s;%s;%s;%s;%s;%s;%s;%s;"
      "%s;%s;%s;%s;%s;%s;%s;"
      "%s;%s;%s;%s;%s",
      CSV_SCHEMA,pid,EA_NAME,EA_VERSION,_Symbol,EnumToString(InpSignalTF),InpMagicNumber,(dir>0?"BUY":"SELL"),
      Ts(entryTime),Ts(exitTime),(int)(exitTime-entryTime),
      DoubleToString(vol,2),Px(entryPrice),Px(exitPrice),Px(iSL),Px(iTP),
      Px(known?g_finalSL:0.0),Px(known?g_finalTP:0.0),
      DoubleToString(gross,2),DoubleToString(comm,2),DoubleToString(swap,2),DoubleToString(net,2),
      hasRisk?DoubleToString(riskMoney,2):"",(hasRisk&&rr>0.0)?DoubleToString(rr,2):"",hasRisk?DoubleToString(realizedR,2):"",
      Px(mfePrice),Px(maePrice),
      DoubleToString(PointsToMoney(mfeP,vol),2),DoubleToString(PointsToMoney(maeP,vol),2),
      reason,"BREAKOUT_MOMENTUM",(dir>0?"BUY":"SELL"),"VOL_OK",
      StringFormat("H%02d",et.hour),DowText(entryTime),
      Num(slip,1),known?DoubleToString(g_entrySpreadTk,2):"",known?DoubleToString(g_entryAtrPts,1):"",
      known?Px(g_breakLevel):"",DoubleToString(mfeP,1),DoubleToString(maeP,1),
      known?Bool(g_beDone):"",known?Bool(g_trailDone):"",
      InpUseEmergencyExit?DoubleToString(InpEmergencyLossMoney,2):"",DoubleToString(netPts,1));
   FileWriteString(h,line+"\r\n");
   FileClose(h);
  }

//==================================================================//
//                        DIA / ESTATÍSTICAS                        //
//==================================================================//
int DayKey(const datetime t)
  {
   MqlDateTime d; TimeToStruct(t,d);
   return d.year*10000+d.mon*100+d.day;
  }

void RollDayIfNeeded(const bool force)
  {
   int k = DayKey(GetB3Now());
   if(!force && k == g_dayKey)
      return;
   bool first = (g_dayKey == 0);
   g_dayKey = k;
   g_lastLossTime = 0;
   RefreshDaily();
   if(!first || force)
      if(!force)
         Ev("DAY_RESET","INFO","","DAY_RESET",StringFormat("dia B3 %d",k));
  }

void RefreshDaily()
  {
   DailyStats s = GetDailyStats();
   g_dayRealized = s.profit;
   g_tradesToday = s.total;
  }

//+------------------------------------------------------------------+
datetime GetB3DayStartServer()
  {
   datetime b3Now = GetB3Now();
   MqlDateTime dt;
   TimeToStruct(b3Now,dt);
   dt.hour = 0;
   dt.min  = 0;
   dt.sec  = 0;
   datetime b3Midnight = StructToTime(dt);
   return (b3Midnight+InpServerOffsetHours*3600);
  }

//+------------------------------------------------------------------+
DailyStats GetDailyStats()
  {
   DailyStats s;
   s.profit = 0.0;
   s.wins   = 0;
   s.losses = 0;
   s.total  = 0;

   datetime dayStart = GetB3DayStartServer();
   if(dayStart <= 0 || !HistorySelect(dayStart,TimeCurrent()+60))
      return s;

   int deals = HistoryDealsTotal();
   for(int i=0;i<deals;i++)
     {
      ulong ticket = HistoryDealGetTicket(i);
      if(ticket == 0)
         continue;
      if(HistoryDealGetString(ticket,DEAL_SYMBOL) != _Symbol)
         continue;
      if((ulong)HistoryDealGetInteger(ticket,DEAL_MAGIC) != InpMagicNumber)
         continue;

      double net = HistoryDealGetDouble(ticket,DEAL_PROFIT)
                 + HistoryDealGetDouble(ticket,DEAL_SWAP)
                 + HistoryDealGetDouble(ticket,DEAL_COMMISSION)
                 + HistoryDealGetDouble(ticket,DEAL_FEE);
      s.profit += net;

      long entry = HistoryDealGetInteger(ticket,DEAL_ENTRY);
      if(entry != DEAL_ENTRY_OUT && entry != DEAL_ENTRY_INOUT && entry != DEAL_ENTRY_OUT_BY)
         continue;

      // wins/losses pelo líquido da saída + custo da entrada seria ideal; aqui usa o líquido da saída
      if(net > 0.0001)
         s.wins++;
      else if(net < -0.0001)
         s.losses++;
      s.total++;
     }
   return s;
  }

//==================================================================//
//                              PAINEL                              //
//==================================================================//
void CreateDashboard()
  {
   ObjectCreate(0,OBJ_BG,OBJ_RECTANGLE_LABEL,0,0,0);
   ObjectSetInteger(0,OBJ_BG,OBJPROP_CORNER,CORNER_LEFT_UPPER);
   ObjectSetInteger(0,OBJ_BG,OBJPROP_XDISTANCE,InpPanelX);
   ObjectSetInteger(0,OBJ_BG,OBJPROP_YDISTANCE,InpPanelY);
   ObjectSetInteger(0,OBJ_BG,OBJPROP_XSIZE,PANEL_W);
   ObjectSetInteger(0,OBJ_BG,OBJPROP_YSIZE,PANEL_H);
   ObjectSetInteger(0,OBJ_BG,OBJPROP_BGCOLOR,InpPanelBg);
   ObjectSetInteger(0,OBJ_BG,OBJPROP_BORDER_TYPE,BORDER_FLAT);
   ObjectSetInteger(0,OBJ_BG,OBJPROP_COLOR,InpPanelBorder);
   ObjectSetInteger(0,OBJ_BG,OBJPROP_WIDTH,1);
   ObjectSetInteger(0,OBJ_BG,OBJPROP_BACK,false);
   ObjectSetInteger(0,OBJ_BG,OBJPROP_SELECTABLE,false);
   ObjectSetInteger(0,OBJ_BG,OBJPROP_HIDDEN,true);
   ObjectSetInteger(0,OBJ_BG,OBJPROP_ZORDER,0);

   MakeLabel(OBJ_TITLE,"MicroTrend WIN - v2.01",InpPanelX+14,InpPanelY+8,InpPanelFg,10,false);
   MakeLabel(OBJ_L_PROF,"Lucro líquido do dia:",InpPanelX+14,InpPanelY+38,InpPanelLabelColor,9,false);
   MakeLabel(OBJ_V_PROF,"R$ 0,00",InpPanelX+PANEL_W-14,InpPanelY+38,InpPanelFg,9,true);
   MakeLabel(OBJ_L_WL,"Wins / Losses:",InpPanelX+14,InpPanelY+62,InpPanelLabelColor,9,false);
   MakeLabel(OBJ_V_WL,"0 / 0",InpPanelX+PANEL_W-14,InpPanelY+62,InpPanelFg,9,true);
   MakeLabel(OBJ_L_WR,"Assertividade:",InpPanelX+14,InpPanelY+86,InpPanelLabelColor,9,false);
   MakeLabel(OBJ_V_WR,"0,0%",InpPanelX+PANEL_W-14,InpPanelY+86,InpPanelFg,9,true);
   MakeLabel(OBJ_L_TRD,"Saídas hoje:",InpPanelX+14,InpPanelY+110,InpPanelLabelColor,9,false);
   MakeLabel(OBJ_V_TRD,"0",InpPanelX+PANEL_W-14,InpPanelY+110,InpPanelFg,9,true);
   MakeLabel(OBJ_L_BLK,"Estado / bloqueio:",InpPanelX+14,InpPanelY+134,InpPanelLabelColor,9,false);
   MakeLabel(OBJ_V_BLK,"-",InpPanelX+PANEL_W-14,InpPanelY+134,InpPanelFg,9,true);
   MakeLabel(OBJ_L_NOTE,"Rompimento + momentum | sem SL: saídas por software",InpPanelX+14,InpPanelY+168,C'130,130,150',7,false);
   ChartRedraw();
  }

//+------------------------------------------------------------------+
void MakeLabel(const string name,const string text,const int x,const int y,
               const color clr,const int size,const bool rightAnchor)
  {
   if(ObjectFind(0,name) < 0)
      ObjectCreate(0,name,OBJ_LABEL,0,0,0);
   ObjectSetInteger(0,name,OBJPROP_CORNER,CORNER_LEFT_UPPER);
   ObjectSetInteger(0,name,OBJPROP_XDISTANCE,x);
   ObjectSetInteger(0,name,OBJPROP_YDISTANCE,y);
   ObjectSetInteger(0,name,OBJPROP_ANCHOR,rightAnchor?ANCHOR_RIGHT_UPPER:ANCHOR_LEFT_UPPER);
   ObjectSetString(0,name,OBJPROP_TEXT,text);
   ObjectSetInteger(0,name,OBJPROP_COLOR,clr);
   ObjectSetInteger(0,name,OBJPROP_FONTSIZE,size);
   ObjectSetString(0,name,OBJPROP_FONT,"Consolas");
   ObjectSetInteger(0,name,OBJPROP_SELECTABLE,false);
   ObjectSetInteger(0,name,OBJPROP_HIDDEN,true);
   ObjectSetInteger(0,name,OBJPROP_BACK,false);
   ObjectSetInteger(0,name,OBJPROP_ZORDER,10);
  }

//+------------------------------------------------------------------+
void DestroyDashboard()
  {
   string names[] = {OBJ_BG,OBJ_TITLE,OBJ_L_PROF,OBJ_V_PROF,OBJ_L_WL,OBJ_V_WL,
                     OBJ_L_WR,OBJ_V_WR,OBJ_L_TRD,OBJ_V_TRD,OBJ_L_BLK,OBJ_V_BLK,OBJ_L_NOTE};
   for(int i=0;i<ArraySize(names);i++)
      if(ObjectFind(0,names[i]) >= 0)
         ObjectDelete(0,names[i]);
   ChartRedraw();
  }

//+------------------------------------------------------------------+
void UpdateDashboard()
  {
   if(ObjectFind(0,OBJ_BG) < 0)
      return;

   DailyStats s = GetDailyStats();
   string profitStr = StringFormat("%.2f",s.profit);
   StringReplace(profitStr,".",",");
   profitStr = "R$ "+profitStr;

   string wlStr = StringFormat("%d / %d",s.wins,s.losses);
   int decided = s.wins+s.losses;
   double wr = (decided>0 ? s.wins*100.0/decided : 0.0);
   string wrStr = StringFormat("%.1f%%",wr);
   StringReplace(wrStr,".",",");

   ObjectSetString(0,OBJ_V_PROF,OBJPROP_TEXT,profitStr);
   ObjectSetInteger(0,OBJ_V_PROF,OBJPROP_COLOR,s.profit>=0?InpPanelPositive:InpPanelNegative);
   ObjectSetString(0,OBJ_V_WL,OBJPROP_TEXT,wlStr);
   ObjectSetInteger(0,OBJ_V_WL,OBJPROP_COLOR,InpPanelFg);
   ObjectSetString(0,OBJ_V_WR,OBJPROP_TEXT,wrStr);
   ObjectSetInteger(0,OBJ_V_WR,OBJPROP_COLOR,wr>=50.0?InpPanelPositive:InpPanelNegative);
   ObjectSetString(0,OBJ_V_TRD,OBJPROP_TEXT,IntegerToString(s.total));
   ObjectSetInteger(0,OBJ_V_TRD,OBJPROP_COLOR,InpPanelFg);
   ObjectSetString(0,OBJ_V_BLK,OBJPROP_TEXT,g_blockTxt);
   ObjectSetInteger(0,OBJ_V_BLK,OBJPROP_COLOR,(g_blockTxt=="AGUARDA_SINAL"||g_blockTxt=="EM_POSICAO"||g_blockTxt=="ENTRANDO")?InpPanelFg:InpPanelNegative);
   ChartRedraw();
  }
//+------------------------------------------------------------------+
