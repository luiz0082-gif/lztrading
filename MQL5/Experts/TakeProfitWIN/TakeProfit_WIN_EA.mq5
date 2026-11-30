//+------------------------------------------------------------------+
//|                                           TakeProfit_WIN_EA.mq5  |
//|                  ROBÔ TAKE PROFIT - Canal de Keltner 20,14,1.2   |
//|  Regra: 1º candle rompe a banda + 2 candles da mesma cor → entrada no 4º |
//|  v1.15: 2ª estratégia (rompimento total do canal) + seletor de     |
//|         estratégia (só 1, só 2 ou as duas)                       |
//|  v1.14: UMA entrada por rompimento (só o 1º candle que fecha     |
//|         fora do canal conta como rompimento; novo rompimento só  |
//|         depois que o preço fechar dentro do canal)               |
//|  v1.13: Stop Loss corrigido (fechamento com vários fillings,     |
//|         stop ancorado no preço real de entrada, proteção ativa   |
//|         mesmo com robô pausado / meta atingida)                  |
//|  v1.12: Botões do painel corrigidos (ZORDER + clique por coord.) |
//|  v1.11: Painel moderno (tema escuro) com efeito RGB animado      |
//|  v1.10: % Dia/Mês corrigido (base = soma absoluta do mês)        |
//|  v1.09: Take de segurança (Last/Bid/Ask) + stop de segurança     |
//|         usando o SL real da posição (funciona com breakeven)     |
//|         Painel no gráfico + Breakeven/Trailing + Meta diária     |
//|                     + Horários de operação                       |
//|                     Mini Índice (WIN) - Tick = 5 pontos          |
//+------------------------------------------------------------------+
#property copyright "Robô Take Profit"
#property link      ""
#property version   "1.15"
#property description "Robô Take Profit - Keltner Channel + Breakeven/Trailing + Meta diária + Painel"
#property strict

#include <Trade\Trade.mqh>
CTrade trade;

//--- Cores do painel
#define C_BG       C'14,16,24'      // Fundo do painel
#define C_TITLE    C'22,25,38'      // Barra de título
#define C_BTN      C'34,38,56'      // Fundo dos botões
#define C_GREEN    C'0,225,130'     // Positivo / OK
#define C_RED      C'255,75,95'     // Negativo / alerta
#define C_BLACK    C'225,230,245'   // Texto principal (claro no tema escuro)
#define C_GRAY     C'140,148,170'   // Texto secundário
#define C_AMBER    C'255,176,40'    // Atenção
#define C_BLUE     C'60,140,255'    // Retomar
#define C_BOX      C'20,40,36'      // Caixa de latência (ok)
#define C_BOX_BAD  C'46,22,30'      // Caixa de latência (alta)
#define C_BOX_WARN C'46,36,18'      // Caixa de latência (regular)

//--- Seleção de estratégia
enum ENUM_STRATEGY
{
   STRAT_1    = 0,   // Somente Estratégia 1 (rompe + 2 candles da mesma cor)
   STRAT_2    = 1,   // Somente Estratégia 2 (rompimento total do canal)
   STRAT_BOTH = 2    // As duas estratégias
};

//--- Inputs
input group "=== Seleção de Estratégia ==="
input ENUM_STRATEGY InpStrategy  = STRAT_BOTH;  // Qual estratégia operar

input group "=== Estratégia 2: Rompimento total do canal ==="
input bool     InpS2FullyOutside = true;        // 2º candle TOTALMENTE fora (mínima acima da banda sup. / máxima abaixo da inf.)
input double   InpS2MaxWickPct   = 20.0;        // Pavio máx. no lado do rompimento (% do tamanho do candle)

input group "=== Configurações do Keltner Channel ==="
input int      InpMAPeriod       = 20;          // Período da EMA (Middle)
input int      InpRangePeriod    = 14;          // Período do Range
input double   InpMultiplier     = 1.2;         // Multiplicador do Range
input ENUM_APPLIED_PRICE InpPrice = PRICE_TYPICAL; // Preço para a EMA (Typical)

input group "=== Gestão de Risco (WIN - pontos) ==="
input double   InpLotSize        = 1.0;         // Número de contratos (lote)
input int      InpStopLoss       = 250;         // Stop Loss em pontos (0 = desativado)
input int      InpTakeProfit     = 250;         // Take Profit em pontos (0 = desativado)
input int      InpMagicNumber    = 20261010;    // Magic Number
input int      InpSlippage       = 10;          // Slippage máximo em pontos
input bool   InpStopsServidor   = true;   // Stop/alvo como ORDENS na corretora (true, recomendado ao vivo) ou VIRTUAIS por bid/ask (false; precisa do terminal ligado)
input bool   InpVirtualNoTester = true;   // No testador usar stop/alvo virtuais (o testador da Clear dispara ordens de servidor falso)

input group "=== Breakeven e Trailing ==="
input bool     InpUseBreakEven   = true;        // Ativar breakeven (zero a zero)
input int      InpBreakEvenPts   = 50;          // Pontos de ganho para mover o stop para o preço de entrada
input bool     InpUseTrailing    = true;        // Ativar trailing após o breakeven
input int      InpTrailStepPts   = 15;          // Passo do trailing (de 15 em 15 pontos)

input group "=== Meta Diária (em R$) ==="
input bool     InpUseDailyLimits = true;        // Ativar meta diária de ganho e perda
input double   InpDailyGoal      = 200.0;       // Meta de GANHO diário em R$ (0 = desativada)
input double   InpDailyMaxLoss   = 100.0;       // Limite de PERDA diária em R$ (0 = desativado, informar valor positivo)
input bool     InpCloseOnLimit   = true;        // Fechar posição aberta ao atingir a meta/limite

input group "=== Horário de Operação (horário do servidor, formato HH:MM) ==="
input bool     InpUseTradingHours = true;       // Ativar filtro de horário
input string   InpStartTime       = "09:15";    // Início: a partir daqui pode abrir operações
input string   InpEndTime         = "17:00";    // Fim: após este horário NÃO abre novas operações
input bool     InpUsePause        = false;      // Ativar pausa (ex.: almoço / horário de baixa liquidez)
input string   InpPauseStart      = "12:00";    // Início da pausa
input string   InpPauseEnd        = "13:30";    // Fim da pausa
input bool     InpCloseAtEnd      = true;       // Fechar posição aberta no horário de encerramento
input string   InpCloseTime       = "17:45";    // Horário de encerramento (zerar posição)

input group "=== Painel no Gráfico ==="
input bool     InpShowPanel      = true;        // Mostrar painel
input int      InpPanelX         = 10;          // Posição X do painel (pixels)
input int      InpPanelY         = 20;          // Posição Y do painel (pixels)
input double   InpIdealLatency   = 3.0;         // Latência ideal em ms (para a mensagem do painel)
input bool     InpPanelRGB       = true;        // Efeito RGB (cores alternando como luz de LED)
input int      InpRGBSpeed       = 90;          // Velocidade do RGB em graus/segundo (90 = volta completa em 4 s)

input group "=== Filtros da Estratégia ==="
input bool     InpOnlyOneTrade   = true;        // Apenas UMA operação por vez (obrigatório para 1 entrada por rompimento)
input bool     InpOnePerBreakout = true;        // Apenas UMA entrada por rompimento (só o 1º candle fora do canal vale)
input int      InpMaxSpread      = 20;          // Spread máximo permitido (pontos)
input int      InpCooldownBars   = 10;          // Cooldown mínimo entre entradas (em candles)

//--- Variáveis globais
int      handleMA = INVALID_HANDLE;
datetime lastBarTime = 0;
datetime lastBreakTime = 0;   // Tempo do último candle de rompimento que gerou entrada
datetime lastBreakTime2 = 0;  // Tempo do último candle de rompimento da Estratégia 2 que gerou entrada
datetime lastEntryTime = 0;   // Tempo da última entrada (para cooldown)
double   pointValue = 1.0;    // Valor do ponto do símbolo
bool     dailyBlocked = false;   // true = meta ou limite diário atingido
string   dailyBlockReason = "";  // "GAIN" ou "LOSS"
datetime dailyBlockDay = 0;      // Dia (00:00) em que o bloqueio foi ativado
int      startMin = 0, endMin = 0, closeMin = 0;   // Horários em minutos desde 00:00
int      pauseStartMin = 0, pauseEndMin = 0;

//--- Modo de stop/alvo: g_srv = true -> ordens na corretora; false -> virtuais por bid/ask
bool   g_srv = true;
double g_vSL = 0, g_vTP = 0;
string VKey(const string s) { return "TPW_" + IntegerToString((long)InpMagicNumber) + "_" + _Symbol + "_" + s; }
void   VSave() { if(MQLInfoInteger(MQL_TESTER)) return; GlobalVariableSet(VKey("SL"), g_vSL); GlobalVariableSet(VKey("TP"), g_vTP); }
void   VLoad() { if(GlobalVariableCheck(VKey("SL"))) g_vSL = GlobalVariableGet(VKey("SL")); if(GlobalVariableCheck(VKey("TP"))) g_vTP = GlobalVariableGet(VKey("TP")); }
bool   VSet(const double sl, const double tp) { g_vSL = sl; g_vTP = tp; VSave(); return true; }
void   VInit()
  {
   g_srv = InpStopsServidor && !(MQLInfoInteger(MQL_TESTER) && InpVirtualNoTester);
   if(!g_srv) VLoad();
   Print("Stop/alvo: ", g_srv ? "ORDENS na corretora" : "VIRTUAIS por bid/ask (sem ordem de proteção na corretora; precisa do terminal ligado)");
  }
//--- Lucro em aberto da posição selecionada: pelo preço no modo virtual (no testador da Clear POSITION_PROFIT vem errado)
double PosPLSel()
  {
   double sw = PositionGetDouble(POSITION_SWAP);
   double ts = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE), tv = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE);
   if(g_srv || ts <= 0 || tv <= 0) return PositionGetDouble(POSITION_PROFIT) + sw;
   double open = PositionGetDouble(POSITION_PRICE_OPEN);
   double d = (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY) ? SymbolInfoDouble(_Symbol, SYMBOL_BID) - open : open - SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   return d / ts * tv * PositionGetDouble(POSITION_VOLUME) + sw;
  }

//--- Painel
struct PeriodStats
{
   int    trades;
   int    wins;
   double profit;
   double absProfit;   // soma dos resultados em valor absoluto (base do % Dia/Mês)
};

const int PW = 440;           // Largura do painel
const int PH = 515;           // Altura do painel
bool     panelOn      = false;   // Painel habilitado nesta execução
bool     panelVisible = false;   // Painel existe no gráfico
bool     panelMin     = false;   // Painel minimizado
bool     eaPaused     = false;   // Robô encerrado pelo botão do painel
datetime confirmUntil = 0;       // Confirmação do botão Encerrar
datetime lastStatsTime = 0;      // Último recálculo das estatísticas (tempo do servidor/simulado)
bool     statsDirty    = true;   // true = recalcular na próxima atualização
datetime lastPanelTick = 0;      // Última atualização do painel pelo OnTick
bool     statsReady   = false;
uint     lastFullUpdate = 0;     // Última atualização completa do painel pelo timer
color    rgbNow       = C'0,225,130';   // Cor RGB atual (usada na borda do botão)
int      lastDealsTotal = -1;    // Qtde de deals vista na última atualização (detecta negócio novo)
PeriodStats stDay, stWeek, stMonth;

//+------------------------------------------------------------------+
//| Expert initialization function                                   |
//+------------------------------------------------------------------+
int OnInit()
{
   // Verifica se é um símbolo de Mini Índice (opcional, mas recomendado)
   string sym = _Symbol;
   if(StringFind(sym, "WIN") < 0)
      Print("AVISO: Este EA foi desenvolvido para Mini Índice (WIN). Símbolo atual: ", sym);

   // Cria handle da EMA (Middle Line)
   handleMA = iMA(_Symbol, PERIOD_CURRENT, InpMAPeriod, 0, MODE_EMA, InpPrice);
   if(handleMA == INVALID_HANDLE)
   {
      Print("Erro ao criar handle da EMA. Código: ", GetLastError());
      return(INIT_FAILED);
   }

   // Configura a trade
   trade.SetExpertMagicNumber(InpMagicNumber);
   trade.SetDeviationInPoints(InpSlippage);
   trade.SetTypeFilling(ORDER_FILLING_RETURN);  // Ajuste conforme corretora se necessário
   trade.SetAsyncMode(false);
   VInit();

   // Valor do ponto (WIN normalmente tem Point = 1 ou 5 dependendo do broker)
   // IMPORTANTE: no WIN, 1 "ponto" = 1 unidade de preço do índice (ex.: 130000 → 130250 = 250 pontos).
   // Algumas corretoras informam SYMBOL_POINT = 5, o que multiplicava o stop/take por 5 (250 virava 1250).
   double symPoint = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
   if(symPoint <= 0) symPoint = 1.0;
   pointValue = (StringFind(_Symbol, "WIN") >= 0) ? 1.0 : symPoint;
   Print("Point do símbolo: ", symPoint, " | Unidade usada para pontos: ", pointValue);

   // Converte e valida os horários de operação
   if(InpUseTradingHours)
   {
      bool ok1, ok2, ok3, ok4, ok5;
      startMin      = ParseTimeToMinutes(InpStartTime, ok1);
      endMin        = ParseTimeToMinutes(InpEndTime, ok2);
      closeMin      = ParseTimeToMinutes(InpCloseTime, ok3);
      pauseStartMin = ParseTimeToMinutes(InpPauseStart, ok4);
      pauseEndMin   = ParseTimeToMinutes(InpPauseEnd, ok5);

      if(!ok1 || !ok2 || !ok3 || !ok4 || !ok5)
      {
         Print("ERRO: horário inválido. Use o formato HH:MM (ex.: 09:15).");
         return(INIT_PARAMETERS_INCORRECT);
      }
      if(startMin >= endMin)
      {
         Print("ERRO: o horário de início deve ser menor que o horário de fim.");
         return(INIT_PARAMETERS_INCORRECT);
      }
      if(InpCloseAtEnd && closeMin < endMin)
      {
         Print("ERRO: o horário de encerramento deve ser maior ou igual ao horário de fim.");
         return(INIT_PARAMETERS_INCORRECT);
      }
      if(InpUsePause && pauseStartMin >= pauseEndMin)
      {
         Print("ERRO: o início da pausa deve ser menor que o fim da pausa.");
         return(INIT_PARAMETERS_INCORRECT);
      }
      Print("Horário: ", InpStartTime, " às ", InpEndTime,
            InpUsePause ? " | Pausa " + InpPauseStart + "-" + InpPauseEnd : "",
            InpCloseAtEnd ? " | Zerar às " + InpCloseTime : "");
   }

   Print("=== Robô Take Profit inicializado ===");
   Print("Símbolo: ", _Symbol, " | Timeframe: ", EnumToString(_Period));
   Print("Keltner: EMA(", InpMAPeriod, ") + Range(", InpRangePeriod, ") x ", InpMultiplier);
   Print("Lote: ", InpLotSize, " | SL: ", InpStopLoss, " pts | TP: ", InpTakeProfit, " pts");
   Print("Estratégia ativa: ", EnumToString(InpStrategy), " | S2 totalmente fora: ", InpS2FullyOutside ? "SIM" : "NÃO", " | S2 pavio máx: ", InpS2MaxWickPct, "%");
   Print("Uma entrada por rompimento: ", InpOnePerBreakout ? "ON" : "OFF");
   Print("Breakeven: ", InpUseBreakEven ? "ON" : "OFF", " aos ", InpBreakEvenPts, " pts | Trailing: ",
         InpUseTrailing ? "ON" : "OFF", " de ", InpTrailStepPts, " em ", InpTrailStepPts, " pts");
   Print("Meta diária: ", InpUseDailyLimits ? "ON" : "OFF", " | Ganho: R$ ", InpDailyGoal, " | Perda máx: R$ ", InpDailyMaxLoss);
   Print("Tick size: ", SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE), " | Point: ", pointValue);

   // Painel (no testador sem modo visual não desenha)
   panelOn = InpShowPanel && (!MQLInfoInteger(MQL_TESTER) || MQLInfoInteger(MQL_VISUAL_MODE));
   if(panelOn)
   {
      CreatePanel();
      // Timer de 50 ms para a animação RGB; sem RGB, 1 s é suficiente.
      // Os dados do painel (hora, latência, estatísticas) continuam atualizando a cada 1 s.
      int timerMs = (InpPanelRGB && InpRGBSpeed > 0) ? 50 : 1000;
      if(!EventSetMillisecondTimer(timerMs))
         Print("PAINEL: não foi possível iniciar o timer. Erro ", GetLastError());
      UpdatePanel();
      Print("PAINEL: criado em X=", InpPanelX, " Y=", InpPanelY, " (", ObjectsTotal(0, 0, -1), " objetos no gráfico)");
   }
   else if(!InpShowPanel)
      Print("PAINEL: desativado (InpShowPanel = false).");
   else
      Print("PAINEL: não é desenhado no testador sem o modo visual. Ative 'Visualização' no testador.");

   return(INIT_SUCCEEDED);
}

//+------------------------------------------------------------------+
//| Expert deinitialization function                                 |
//+------------------------------------------------------------------+
void OnDeinit(const int reason)
{
   EventKillTimer();
   DeletePanel();

   if(handleMA != INVALID_HANDLE)
      IndicatorRelease(handleMA);
}

//+------------------------------------------------------------------+
//| Timer: atualiza o painel                                         |
//+------------------------------------------------------------------+
void OnTimer()
{
   AnimatePanel();   // efeito RGB (leve)

   // Atualização completa (pesada) no máximo a cada 1 segundo
   uint nowTick = GetTickCount();
   if(nowTick - lastFullUpdate >= 1000)
   {
      lastFullUpdate = nowTick;
      UpdatePanel();
   }
}

//+------------------------------------------------------------------+
//| Registra no log CADA negócio do robô e o MOTIVO do fechamento    |
//| (útil para entender por que uma operação abriu e fechou rápido)  |
//+------------------------------------------------------------------+
void OnTradeTransaction(const MqlTradeTransaction &trans,
                        const MqlTradeRequest &request,
                        const MqlTradeResult &result)
{
   if(trans.type != TRADE_TRANSACTION_DEAL_ADD)
      return;

   statsDirty = true;   // um negócio novo entrou no histórico → recalcular o painel

   if(!HistoryDealSelect(trans.deal))
      return;
   if(HistoryDealGetInteger(trans.deal, DEAL_MAGIC) != InpMagicNumber)
      return;
   if(HistoryDealGetString(trans.deal, DEAL_SYMBOL) != _Symbol)
      return;

   long   entry  = HistoryDealGetInteger(trans.deal, DEAL_ENTRY);
   long   reason = HistoryDealGetInteger(trans.deal, DEAL_REASON);
   long   dtype  = HistoryDealGetInteger(trans.deal, DEAL_TYPE);
   double price  = HistoryDealGetDouble(trans.deal, DEAL_PRICE);
   double profit = HistoryDealGetDouble(trans.deal, DEAL_PROFIT);
   datetime t    = (datetime)HistoryDealGetInteger(trans.deal, DEAL_TIME);

   string kind = (dtype == DEAL_TYPE_BUY) ? "COMPRA" : "VENDA";

   if(entry == DEAL_ENTRY_IN)
   {
      Print("[NEGÓCIO] ENTRADA ", kind, " | ", TimeToString(t, TIME_DATE | TIME_SECONDS), " | Preço: ", price);
      return;
   }

   string r = "OUTRO";
   if(reason == DEAL_REASON_SL)          r = "STOP LOSS (inclui stop movido pelo breakeven/trailing)";
   else if(reason == DEAL_REASON_TP)     r = "TAKE PROFIT";
   else if(reason == DEAL_REASON_EXPERT) r = "ROBÔ (take/stop de segurança / meta diária / horário de encerramento / botão Encerrar)";
   else if(reason == DEAL_REASON_CLIENT) r = "MANUAL (terminal)";
   else if(reason == DEAL_REASON_SO)     r = "STOP OUT (margem)";

   Print("[NEGÓCIO] SAÍDA ", kind, " | ", TimeToString(t, TIME_DATE | TIME_SECONDS), " | Preço: ", price,
         " | Resultado: R$ ", DoubleToString(profit, 2), " | Motivo: ", r);
}

//+------------------------------------------------------------------+
//| Fecha uma posição tentando os modos de preenchimento até um      |
//| funcionar (corretoras da B3 costumam rejeitar o modo errado)     |
//+------------------------------------------------------------------+
bool ClosePositionSafe(ulong ticket, string motivo)
{
   ENUM_ORDER_TYPE_FILLING modes[3] = {ORDER_FILLING_RETURN, ORDER_FILLING_IOC, ORDER_FILLING_FOK};

   for(int k = 0; k < 3; k++)
   {
      trade.SetTypeFilling(modes[k]);
      if(trade.PositionClose(ticket))
      {
         Print("Posição ", ticket, " fechada (", motivo, ") | filling: ", EnumToString(modes[k]));
         trade.SetTypeFilling(ORDER_FILLING_RETURN);
         return true;
      }
      Print("Falha ao fechar (", motivo, ") com ", EnumToString(modes[k]), ": ",
            trade.ResultRetcode(), " - ", trade.ResultRetcodeDescription());
   }
   trade.SetTypeFilling(ORDER_FILLING_RETURN);
   return false;
}

//+------------------------------------------------------------------+
//| Proteção de segurança: garante SL e TP em toda posição do robô   |
//| e fecha a mercado se o preço tocar o Stop ou o Take              |
//| (considera Bid/Ask E o preço do último negócio - Last)           |
//| O stop é SEMPRE ancorado no preço REAL de entrada da posição.    |
//+------------------------------------------------------------------+
void EnforceStops()
{
   if(InpStopLoss <= 0 && InpTakeProfit <= 0)
      return;

   double bid  = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double ask  = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   double last = SymbolInfoDouble(_Symbol, SYMBOL_LAST);
   if(last <= 0) last = bid;

   double tickSize = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   if(tickSize <= 0) tickSize = pointValue;

   double maxLoss = InpStopLoss * pointValue;
   double target  = InpTakeProfit * pointValue;

   static uint lastFixTick = 0;   // evita spam de PositionModify (no máx. 1x por segundo)

   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if(PositionGetInteger(POSITION_MAGIC) != InpMagicNumber) continue;

      long   type  = PositionGetInteger(POSITION_TYPE);
      double open  = PositionGetDouble(POSITION_PRICE_OPEN);   // preço REAL de entrada
      double curSL = g_srv ? PositionGetDouble(POSITION_SL) : g_vSL;
      double curTP = g_srv ? PositionGetDouble(POSITION_TP) : g_vTP;
      bool   isBuy = (type == POSITION_TYPE_BUY);

      //--- Stop e take "duros", ancorados no preço real de entrada
      double hardSL = (InpStopLoss > 0)   ? NormalizePrice(isBuy ? open - maxLoss : open + maxLoss) : 0;
      double hardTP = (InpTakeProfit > 0) ? NormalizePrice(isBuy ? open + target  : open - target)  : 0;

      //--- Stop efetivo = o mais PROTETOR entre o SL da posição (breakeven/trailing) e o stop duro
      double slPrice = hardSL;
      if(!g_srv && hardSL == 0 && curSL > 0) slPrice = curSL;   // virtual: vigia o stop do breakeven/trailing
      if(hardSL > 0 && curSL > 0)
         slPrice = isBuy ? MathMax(curSL, hardSL) : MathMin(curSL, hardSL);

      //--- Tenta corrigir o SL/TP na corretora (no máx. 1x por segundo)
      uint nowTick = GetTickCount();
      if(nowTick - lastFixTick >= 1000)
      {
         bool slLoose = (hardSL > 0) && (curSL == 0 ||
                         (isBuy ? curSL < hardSL - tickSize / 2.0 : curSL > hardSL + tickSize / 2.0));
         bool tpMissing = (hardTP > 0 && curTP == 0);

         if(slLoose || tpMissing)
         {
            lastFixTick = nowTick;
            double newSL = slLoose ? hardSL : curSL;
            double newTP = tpMissing ? hardTP : curTP;
            if((g_srv ? trade.PositionModify(ticket, newSL, newTP) : VSet(newSL, newTP)))
               Print("SL/TP ajustados na posição | SL: ", newSL, " | TP: ", newTP);
            else
               Print("Não foi possível ajustar SL/TP na corretora (", trade.ResultRetcodeDescription(),
                     "). O robô vai vigiar o stop por conta própria em ", slPrice);
         }
      }

      //--- TAKE PROFIT de segurança
      double tpPrice = (curTP > 0) ? curTP : hardTP;
      if(tpPrice > 0)
      {
         bool hitTP = isBuy ? (bid >= tpPrice || (g_srv && last >= tpPrice))
                            : (ask <= tpPrice || (g_srv && last <= tpPrice));
         if(hitTP)
         {
            Print("!!! TAKE DE SEGURANÇA: preço tocou ", tpPrice, " | Last: ", last, " | Bid: ", bid, " | Ask: ", ask);
            ClosePositionSafe(ticket, "take de segurança");
            continue;
         }
      }

      //--- STOP LOSS de segurança
      if(slPrice > 0)
      {
         bool hitSL = isBuy ? (bid <= slPrice || (g_srv && last <= slPrice))
                            : (ask >= slPrice || (g_srv && last >= slPrice));
         if(hitSL)
         {
            Print("!!! STOP DE SEGURANÇA: preço tocou ", slPrice, " | Last: ", last, " | Bid: ", bid, " | Ask: ", ask);
            ClosePositionSafe(ticket, "stop de segurança");
         }
      }
   }
}

//+------------------------------------------------------------------+
//| Gerenciamento da posição: Breakeven + Trailing (roda a cada tick)|
//|                                                                  |
//| Lógica (exemplo compra, entrada em 100000):                      |
//|   lucro >= 50 pts  → SL = 100000 (zero a zero)                   |
//|   lucro >= 65 pts  → SL = 100015                                 |
//|   lucro >= 80 pts  → SL = 100030  ... e assim por diante         |
//+------------------------------------------------------------------+
void ManageOpenPositions()
{
   if(!InpUseBreakEven)
      return;

   double tickSize = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   if(tickSize <= 0) tickSize = pointValue;

   // Distância mínima exigida pela corretora entre preço e stop
   double minDist = (double)SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL) * SymbolInfoDouble(_Symbol, SYMBOL_POINT);

   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);

   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if(PositionGetInteger(POSITION_MAGIC) != InpMagicNumber) continue;

      long   type      = PositionGetInteger(POSITION_TYPE);
      double openPrice = PositionGetDouble(POSITION_PRICE_OPEN);
      double curSL     = g_srv ? PositionGetDouble(POSITION_SL) : g_vSL;
      double curTP     = g_srv ? PositionGetDouble(POSITION_TP) : g_vTP;

      if(type == POSITION_TYPE_BUY)
      {
         double profitPts = (bid - openPrice) / pointValue;
         if(profitPts < InpBreakEvenPts)
            continue;

         // Quantos "degraus" de trailing já foram atingidos acima do breakeven
         int steps = 0;
         if(InpUseTrailing && InpTrailStepPts > 0)
            steps = (int)MathFloor((profitPts - InpBreakEvenPts) / InpTrailStepPts);

         double newSL = NormalizePrice(openPrice + steps * InpTrailStepPts * pointValue);

         // Só move se for melhor que o SL atual
         if(curSL == 0 || newSL > curSL + tickSize / 2.0)
         {
            // Respeita distância mínima da corretora
            if(newSL <= bid - minDist)
            {
               if((g_srv ? trade.PositionModify(ticket, newSL, curTP) : VSet(newSL, curTP)))
                  Print(">>> BUY SL movido para ", newSL, " | Lucro atual: ", DoubleToString(profitPts, 0), " pts | Degrau: ", steps);
               else
                  Print("Erro ao mover SL (BUY): ", trade.ResultRetcodeDescription());
            }
         }
      }
      else if(type == POSITION_TYPE_SELL)
      {
         double profitPts = (openPrice - ask) / pointValue;
         if(profitPts < InpBreakEvenPts)
            continue;

         int steps = 0;
         if(InpUseTrailing && InpTrailStepPts > 0)
            steps = (int)MathFloor((profitPts - InpBreakEvenPts) / InpTrailStepPts);

         double newSL = NormalizePrice(openPrice - steps * InpTrailStepPts * pointValue);

         if(curSL == 0 || newSL < curSL - tickSize / 2.0)
         {
            if(newSL >= ask + minDist)
            {
               if((g_srv ? trade.PositionModify(ticket, newSL, curTP) : VSet(newSL, curTP)))
                  Print(">>> SELL SL movido para ", newSL, " | Lucro atual: ", DoubleToString(profitPts, 0), " pts | Degrau: ", steps);
               else
                  Print("Erro ao mover SL (SELL): ", trade.ResultRetcodeDescription());
            }
         }
      }
   }
}

//+------------------------------------------------------------------+
//| Retorna o início (00:00) do dia atual                            |
//+------------------------------------------------------------------+
datetime TodayStart()
{
   MqlDateTime dt;
   TimeToStruct(TimeCurrent(), dt);
   dt.hour = 0;
   dt.min  = 0;
   dt.sec  = 0;
   return StructToTime(dt);
}

//+------------------------------------------------------------------+
//| Resultado do dia em R$: operações fechadas + posição aberta      |
//| (somente deste símbolo e deste Magic Number)                     |
//+------------------------------------------------------------------+
double GetDailyProfit()
{
   double total = 0.0;
   datetime dayStart = TodayStart();

   // Resultado realizado (deals de hoje)
   if(HistorySelect(dayStart, TimeCurrent() + 86400))
   {
      for(int i = HistoryDealsTotal() - 1; i >= 0; i--)
      {
         ulong deal = HistoryDealGetTicket(i);
         if(deal == 0) continue;
         if(HistoryDealGetString(deal, DEAL_SYMBOL) != _Symbol) continue;
         if(HistoryDealGetInteger(deal, DEAL_MAGIC) != InpMagicNumber) continue;

         long dtype = HistoryDealGetInteger(deal, DEAL_TYPE);
         if(dtype != DEAL_TYPE_BUY && dtype != DEAL_TYPE_SELL) continue;

         total += HistoryDealGetDouble(deal, DEAL_PROFIT)
                + HistoryDealGetDouble(deal, DEAL_SWAP)
                + HistoryDealGetDouble(deal, DEAL_COMMISSION)
                + HistoryDealGetDouble(deal, DEAL_FEE);
      }
   }

   // Resultado em aberto (flutuante)
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if(PositionGetInteger(POSITION_MAGIC) != InpMagicNumber) continue;
      total += PosPLSel();
   }

   return total;
}

//+------------------------------------------------------------------+
//| Fecha as posições abertas deste EA                               |
//+------------------------------------------------------------------+
void CloseAllEAPositions()
{
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if(PositionGetInteger(POSITION_MAGIC) != InpMagicNumber) continue;

      ClosePositionSafe(ticket, "fechamento geral");
   }
}

//+------------------------------------------------------------------+
//| Verifica meta de ganho / limite de perda do dia                  |
//| Retorna true se o EA está bloqueado (não pode abrir operações)   |
//+------------------------------------------------------------------+
bool CheckDailyLimits()
{
   if(!InpUseDailyLimits)
      return false;

   // Novo dia → libera o EA
   if(dailyBlocked && dailyBlockDay != TodayStart())
   {
      dailyBlocked = false;
      dailyBlockReason = "";
      Print("=== Novo dia: EA liberado para operar ===");
   }

   if(dailyBlocked)
   {
      // Garante que nada fique aberto depois do bloqueio
      if(InpCloseOnLimit && PositionsTotal() > 0)
         CloseAllEAPositions();
      return true;
   }

   double dayProfit = GetDailyProfit();

   if(InpDailyGoal > 0 && dayProfit >= InpDailyGoal)
   {
      dailyBlocked     = true;
      dailyBlockReason = "GAIN";
      dailyBlockDay    = TodayStart();
      Print("*** META DIÁRIA DE GANHO ATINGIDA: R$ ", DoubleToString(dayProfit, 2), " | EA parado até amanhã ***");
   }
   else if(InpDailyMaxLoss > 0 && dayProfit <= -MathAbs(InpDailyMaxLoss))
   {
      dailyBlocked     = true;
      dailyBlockReason = "LOSS";
      dailyBlockDay    = TodayStart();
      Print("*** LIMITE DIÁRIO DE PERDA ATINGIDO: R$ ", DoubleToString(dayProfit, 2), " | EA parado até amanhã ***");
   }

   if(dailyBlocked)
   {
      if(InpCloseOnLimit)
         CloseAllEAPositions();
      return true;
   }

   return false;
}

//+------------------------------------------------------------------+
//| Converte "HH:MM" em minutos desde 00:00                          |
//+------------------------------------------------------------------+
int ParseTimeToMinutes(string s, bool &ok)
{
   ok = false;
   string parts[];
   if(StringSplit(s, ':', parts) != 2)
      return 0;

   int h = (int)StringToInteger(parts[0]);
   int m = (int)StringToInteger(parts[1]);
   if(h < 0 || h > 23 || m < 0 || m > 59)
      return 0;

   ok = true;
   return h * 60 + m;
}

//+------------------------------------------------------------------+
//| Minutos desde 00:00 do horário atual (servidor)                  |
//+------------------------------------------------------------------+
int MinutesNow()
{
   MqlDateTime dt;
   TimeToStruct(TimeCurrent(), dt);
   return dt.hour * 60 + dt.min;
}

//+------------------------------------------------------------------+
//| Está dentro do horário permitido para ABRIR operações?           |
//+------------------------------------------------------------------+
bool IsTradingTime()
{
   if(!InpUseTradingHours)
      return true;

   int now = MinutesNow();

   if(now < startMin || now >= endMin)
      return false;

   if(InpUsePause && now >= pauseStartMin && now < pauseEndMin)
      return false;

   return true;
}

//+------------------------------------------------------------------+
//| Zera a posição no horário de encerramento                        |
//+------------------------------------------------------------------+
void CheckCloseTime()
{
   if(!InpUseTradingHours || !InpCloseAtEnd)
      return;

   if(MinutesNow() >= closeMin && PositionsTotal() > 0)
      CloseAllEAPositions();
}

//+------------------------------------------------------------------+
//| Expert tick function                                             |
//+------------------------------------------------------------------+
void OnTick()
{
   // Atualiza o painel também pelo tick (necessário no testador, onde o timer é irregular)
   if(panelOn && TimeCurrent() != lastPanelTick)
   {
      lastPanelTick = TimeCurrent();
      UpdatePanel();
   }

   // Stop/take e breakeven rodam SEMPRE, a cada tick, mesmo com robô pausado ou meta atingida
   EnforceStops();
   ManageOpenPositions();

   // Robô encerrado pelo botão do painel: não abre novas entradas
   if(eaPaused)
      return;

   // Encerramento do dia: zera a posição no horário configurado
   CheckCloseTime();

   // Meta diária: se atingida, fecha tudo e bloqueia novas entradas
   if(CheckDailyLimits())
      return;

   // Fora do horário de operação: não abre novas entradas
   // (posições já abertas continuam sendo gerenciadas acima)
   if(!IsTradingTime())
      return;

   // Só processa entradas em nova barra (evita múltiplas entradas)
   datetime currentBarTime = iTime(_Symbol, PERIOD_CURRENT, 0);
   if(currentBarTime == lastBarTime)
      return;
   lastBarTime = currentBarTime;

   // Verifica se há barras suficientes
   if(Bars(_Symbol, PERIOD_CURRENT) < MathMax(InpMAPeriod, InpRangePeriod) + 10)
      return;

   // Verifica spread
   long spread = SymbolInfoInteger(_Symbol, SYMBOL_SPREAD);
   if(spread > InpMaxSpread)
   {
      Print("Spread muito alto: ", spread, " pontos. Aguardando...");
      return;
   }

   // Se já tem posição e opção de apenas uma trade
   if(InpOnlyOneTrade && PositionsTotal() > 0)
   {
      // Verifica se a posição é deste EA
      for(int i = PositionsTotal() - 1; i >= 0; i--)
      {
         if(PositionGetSymbol(i) == _Symbol && PositionGetInteger(POSITION_MAGIC) == InpMagicNumber)
            return; // Já tem posição aberta deste EA
      }
   }

   // Calcula os valores do Keltner
   double middle[], upper[], lower[];
   if(!CalculateKeltner(middle, upper, lower, 10)) // Calcula últimos 10 barras
      return;

   // Índices (ArraySetAsSeries = true):
   // 0 = barra atual (ainda em formação) → é a 4ª vela (entrada)
   // 1 = última fechada
   // 2 = anterior
   // 3 = candle que ROMPEU a banda (1º candle da sequência)
   // 4 = candle anterior ao rompimento (precisa estar DENTRO do canal)

   // === LÓGICA DE ENTRADA ===
   // 1º candle (shift 3) → rompe a banda (e é o PRIMEIRO fora do canal)
   // 2º e 3º candle (shift 2 e 1) → mesma cor do candle que rompeu
   // Entrada no 4º candle (barra atual - shift 0)

   bool useS1   = (InpStrategy == STRAT_1 || InpStrategy == STRAT_BOTH);
   bool useS2   = (InpStrategy == STRAT_2 || InpStrategy == STRAT_BOTH);
   bool entered = false;   // true = já entrou nesta barra (evita duas entradas no mesmo candle)

   // === ESTRATÉGIA 1 ===
   // --- Verifica COMPRA ---
   // O candle 3 só é "rompimento" se o candle anterior (shift 4) fechou DENTRO do canal
   bool firstBreakBuy = true;
   if(InpOnePerBreakout)
      firstBreakBuy = (iClose(_Symbol, PERIOD_CURRENT, 4) <= upper[4]);

   bool breakCandleBuy = firstBreakBuy
                      && (iClose(_Symbol, PERIOD_CURRENT, 3) > upper[3])
                      && IsBullishCandle(3);

   // Os dois candles seguintes (shift 2 e 1) são da mesma cor (bullish)
   bool continuationBuy = IsBullishCandle(2) && IsBullishCandle(1);

   // Tempo do candle de rompimento (para garantir 1 entrada por rompimento)
   datetime breakTime = iTime(_Symbol, PERIOD_CURRENT, 3);

   // Verifica cooldown (mínimo de InpCooldownBars candles desde a última entrada)
   bool cooldownOK = true;
   if(lastEntryTime > 0)
   {
      int barsSinceEntry = iBarShift(_Symbol, PERIOD_CURRENT, lastEntryTime, false);
      if(barsSinceEntry >= 0 && barsSinceEntry < InpCooldownBars)
         cooldownOK = false;
   }

   if(useS1 && !entered && breakCandleBuy && continuationBuy && breakTime != lastBreakTime && cooldownOK)
   {
      double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
      double sl = 0, tp = 0;

      if(InpStopLoss > 0)
         sl = ask - InpStopLoss * pointValue;
      if(InpTakeProfit > 0)
         tp = ask + InpTakeProfit * pointValue;

      sl = NormalizePrice(sl);
      tp = NormalizePrice(tp);

      trade.SetTypeFilling(ORDER_FILLING_RETURN);   // garante o filling padrão na entrada
      if(trade.Buy(InpLotSize, _Symbol, ask, g_srv ? sl : 0, g_srv ? tp : 0, "Take Profit BUY - Rompeu + 2 verdes"))
      {
         lastBreakTime = breakTime;          // Marca este rompimento como já operado
         lastEntryTime = TimeCurrent();      // Marca horário da entrada para cooldown
         if(!g_srv) VSet(0, 0);   // virtual: EnforceStops recoloca SL/TP a partir do preço real de entrada
         entered = true;
         Print(">>> COMPRA executada | Preço: ", ask, " | SL: ", sl, " | TP: ", tp);
         Print("   Sequência: Candle 3 rompeu Upper (verde) + Candle 2 e 1 verdes → Entrada no 4º");
         Print("   Cooldown ativado por ", InpCooldownBars, " candles");
      }
      else
         Print("Erro na ordem de COMPRA: ", trade.ResultRetcodeDescription());
   }

   // --- Verifica VENDA ---
   // O candle 3 só é "rompimento" se o candle anterior (shift 4) fechou DENTRO do canal
   bool firstBreakSell = true;
   if(InpOnePerBreakout)
      firstBreakSell = (iClose(_Symbol, PERIOD_CURRENT, 4) >= lower[4]);

   bool breakCandleSell = firstBreakSell
                       && (iClose(_Symbol, PERIOD_CURRENT, 3) < lower[3])
                       && IsBearishCandle(3);

   // Os dois candles seguintes (shift 2 e 1) são da mesma cor (bearish)
   bool continuationSell = IsBearishCandle(2) && IsBearishCandle(1);

   if(useS1 && !entered && breakCandleSell && continuationSell && breakTime != lastBreakTime && cooldownOK)
   {
      double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
      double sl = 0, tp = 0;

      if(InpStopLoss > 0)
         sl = bid + InpStopLoss * pointValue;
      if(InpTakeProfit > 0)
         tp = bid - InpTakeProfit * pointValue;

      sl = NormalizePrice(sl);
      tp = NormalizePrice(tp);

      trade.SetTypeFilling(ORDER_FILLING_RETURN);   // garante o filling padrão na entrada
      if(trade.Sell(InpLotSize, _Symbol, bid, g_srv ? sl : 0, g_srv ? tp : 0, "Take Profit SELL - Rompeu + 2 vermelhas"))
      {
         lastBreakTime = breakTime;          // Marca este rompimento como já operado
         lastEntryTime = TimeCurrent();      // Marca horário da entrada para cooldown
         if(!g_srv) VSet(0, 0);   // virtual: EnforceStops recoloca SL/TP a partir do preço real de entrada
         entered = true;
         Print(">>> VENDA executada | Preço: ", bid, " | SL: ", sl, " | TP: ", tp);
         Print("   Sequência: Candle 3 rompeu Lower (vermelho) + Candle 2 e 1 vermelhos → Entrada no 4º");
         Print("   Cooldown ativado por ", InpCooldownBars, " candles");
      }
      else
         Print("Erro na ordem de VENDA: ", trade.ResultRetcodeDescription());
   }

   // === ESTRATÉGIA 2: ROMPIMENTO TOTAL DO CANAL ===
   // 1º candle (shift 2) → rompe a banda (fecha fora, na direção do rompimento)
   // 2º candle (shift 1) → fecha TOTALMENTE fora do canal, com pouco pavio no lado do rompimento
   // Entrada no 3º candle (barra atual - shift 0)
   if(useS2 && !entered && cooldownOK)
   {
      datetime breakTime2 = iTime(_Symbol, PERIOD_CURRENT, 2);

      if(breakTime2 != lastBreakTime2)
      {
         double o1 = iOpen(_Symbol, PERIOD_CURRENT, 1);
         double h1 = iHigh(_Symbol, PERIOD_CURRENT, 1);
         double l1 = iLow(_Symbol, PERIOD_CURRENT, 1);
         double c1 = iClose(_Symbol, PERIOD_CURRENT, 1);
         double c2 = iClose(_Symbol, PERIOD_CURRENT, 2);
         double c3 = iClose(_Symbol, PERIOD_CURRENT, 3);
         double range1 = h1 - l1;
         double maxWick = range1 * InpS2MaxWickPct / 100.0;

         // --- COMPRA ---
         bool firstBuy2  = IsBullishCandle(2) && (c2 > upper[2])
                           && (!InpOnePerBreakout || c3 <= upper[3]);   // 1º candle fora do canal
         bool outsideBuy = InpS2FullyOutside ? (l1 > upper[1]) : (o1 > upper[1]);
         bool wickBuy    = (range1 > 0) && ((h1 - c1) <= maxWick);      // pouco pavio superior
         bool secondBuy  = IsBullishCandle(1) && (c1 > upper[1]) && outsideBuy && wickBuy;

         if(firstBuy2 && secondBuy)
         {
            double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
            double sl = 0, tp = 0;
            if(InpStopLoss > 0)   sl = NormalizePrice(ask - InpStopLoss * pointValue);
            if(InpTakeProfit > 0) tp = NormalizePrice(ask + InpTakeProfit * pointValue);

            trade.SetTypeFilling(ORDER_FILLING_RETURN);
            if(trade.Buy(InpLotSize, _Symbol, ask, g_srv ? sl : 0, g_srv ? tp : 0, "Estrategia 2 BUY - Rompimento total"))
            {
               lastBreakTime2 = breakTime2;
               lastEntryTime  = TimeCurrent();
               if(!g_srv) VSet(0, 0);
               entered = true;
               Print(">>> [ESTRATÉGIA 2] COMPRA executada | Preço: ", ask, " | SL: ", sl, " | TP: ", tp);
               Print("   Candle 2 rompeu Upper + Candle 1 totalmente fora com pavio sup. de ",
                     DoubleToString(range1 > 0 ? 100.0 * (h1 - c1) / range1 : 0, 1), "% → Entrada no 3º");
            }
            else
               Print("Erro na ordem de COMPRA (Estratégia 2): ", trade.ResultRetcodeDescription());
         }

         // --- VENDA ---
         if(!entered)
         {
            bool firstSell2  = IsBearishCandle(2) && (c2 < lower[2])
                               && (!InpOnePerBreakout || c3 >= lower[3]);
            bool outsideSell = InpS2FullyOutside ? (h1 < lower[1]) : (o1 < lower[1]);
            bool wickSell    = (range1 > 0) && ((c1 - l1) <= maxWick);   // pouco pavio inferior
            bool secondSell  = IsBearishCandle(1) && (c1 < lower[1]) && outsideSell && wickSell;

            if(firstSell2 && secondSell)
            {
               double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
               double sl = 0, tp = 0;
               if(InpStopLoss > 0)   sl = NormalizePrice(bid + InpStopLoss * pointValue);
               if(InpTakeProfit > 0) tp = NormalizePrice(bid - InpTakeProfit * pointValue);

               trade.SetTypeFilling(ORDER_FILLING_RETURN);
               if(trade.Sell(InpLotSize, _Symbol, bid, g_srv ? sl : 0, g_srv ? tp : 0, "Estrategia 2 SELL - Rompimento total"))
               {
                  lastBreakTime2 = breakTime2;
                  lastEntryTime  = TimeCurrent();
               if(!g_srv) VSet(0, 0);
                  entered = true;
                  Print(">>> [ESTRATÉGIA 2] VENDA executada | Preço: ", bid, " | SL: ", sl, " | TP: ", tp);
                  Print("   Candle 2 rompeu Lower + Candle 1 totalmente fora com pavio inf. de ",
                        DoubleToString(range1 > 0 ? 100.0 * (c1 - l1) / range1 : 0, 1), "% → Entrada no 3º");
               }
               else
                  Print("Erro na ordem de VENDA (Estratégia 2): ", trade.ResultRetcodeDescription());
            }
         }
      }
   }
}

//+------------------------------------------------------------------+
//| Calcula o Canal de Keltner (EMA + Average Range)                 |
//+------------------------------------------------------------------+
bool CalculateKeltner(double &middle[], double &upper[], double &lower[], int barsNeeded)
{
   ArraySetAsSeries(middle, true);
   ArraySetAsSeries(upper, true);
   ArraySetAsSeries(lower, true);
   ArrayResize(middle, barsNeeded + 5);
   ArrayResize(upper, barsNeeded + 5);
   ArrayResize(lower, barsNeeded + 5);

   // Copia valores da EMA (Middle)
   double maBuffer[];
   ArraySetAsSeries(maBuffer, true);
   if(CopyBuffer(handleMA, 0, 0, barsNeeded + 5, maBuffer) < barsNeeded)
   {
      Print("Erro ao copiar buffer da EMA");
      return false;
   }

   // Calcula Average Range manualmente (High - Low)
   for(int i = 0; i < barsNeeded + 2; i++)
   {
      middle[i] = maBuffer[i];

      // Average Range dos últimos InpRangePeriod barras
      double sumRange = 0.0;
      for(int j = 0; j < InpRangePeriod; j++)
      {
         double high = iHigh(_Symbol, PERIOD_CURRENT, i + j);
         double low  = iLow(_Symbol, PERIOD_CURRENT, i + j);
         sumRange += (high - low);
      }
      double avgRange = sumRange / InpRangePeriod;

      upper[i] = middle[i] + InpMultiplier * avgRange;
      lower[i] = middle[i] - InpMultiplier * avgRange;
   }

   return true;
}

//+------------------------------------------------------------------+
//| Verifica se a vela é bullish (fechamento > abertura)             |
//+------------------------------------------------------------------+
bool IsBullishCandle(int shift)
{
   double open  = iOpen(_Symbol, PERIOD_CURRENT, shift);
   double close = iClose(_Symbol, PERIOD_CURRENT, shift);
   return (close > open);
}

//+------------------------------------------------------------------+
//| Verifica se a vela é bearish (fechamento < abertura)             |
//+------------------------------------------------------------------+
bool IsBearishCandle(int shift)
{
   double open  = iOpen(_Symbol, PERIOD_CURRENT, shift);
   double close = iClose(_Symbol, PERIOD_CURRENT, shift);
   return (close < open);
}

//+------------------------------------------------------------------+
//| Normaliza o preço de acordo com o digitos do símbolo             |
//+------------------------------------------------------------------+
double NormalizePrice(double price)
{
   if(price <= 0) return 0;
   double tickSize = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   if(tickSize <= 0) tickSize = pointValue;
   return NormalizeDouble(MathRound(price / tickSize) * tickSize, (int)SymbolInfoInteger(_Symbol, SYMBOL_DIGITS));
}

//+==================================================================+
//|                         PAINEL NO GRÁFICO                        |
//+==================================================================+

//--- Cria um retângulo (fundo / caixa)
void PnlRect(string name, int x, int y, int w, int h, color bg, color border)
{
   if(!ObjectCreate(0, name, OBJ_RECTANGLE_LABEL, 0, 0, 0))
      Print("PAINEL: falha ao criar ", name, " | erro ", GetLastError());
   ObjectSetInteger(0, name, OBJPROP_CORNER, CORNER_LEFT_UPPER);
   ObjectSetInteger(0, name, OBJPROP_XDISTANCE, InpPanelX + x);
   ObjectSetInteger(0, name, OBJPROP_YDISTANCE, InpPanelY + y);
   ObjectSetInteger(0, name, OBJPROP_XSIZE, w);
   ObjectSetInteger(0, name, OBJPROP_YSIZE, h);
   ObjectSetInteger(0, name, OBJPROP_BGCOLOR, bg);
   ObjectSetInteger(0, name, OBJPROP_BORDER_TYPE, BORDER_FLAT);
   ObjectSetInteger(0, name, OBJPROP_COLOR, border);
   ObjectSetInteger(0, name, OBJPROP_BACK, false);
   ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, name, OBJPROP_HIDDEN, true);
}

//--- Cria um texto
void PnlLabel(string name, int x, int y, string text, color clr, int size,
              ENUM_ANCHOR_POINT anchor, string font = "Arial")
{
   if(!ObjectCreate(0, name, OBJ_LABEL, 0, 0, 0))
      Print("PAINEL: falha ao criar ", name, " | erro ", GetLastError());
   ObjectSetInteger(0, name, OBJPROP_CORNER, CORNER_LEFT_UPPER);
   ObjectSetInteger(0, name, OBJPROP_ANCHOR, anchor);
   ObjectSetInteger(0, name, OBJPROP_XDISTANCE, InpPanelX + x);
   ObjectSetInteger(0, name, OBJPROP_YDISTANCE, InpPanelY + y);
   ObjectSetString(0, name, OBJPROP_TEXT, text);
   ObjectSetString(0, name, OBJPROP_FONT, font);
   ObjectSetInteger(0, name, OBJPROP_FONTSIZE, size);
   ObjectSetInteger(0, name, OBJPROP_COLOR, clr);
   ObjectSetInteger(0, name, OBJPROP_BACK, false);
   ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, name, OBJPROP_HIDDEN, true);
}

//--- Cria um botão
void PnlButton(string name, int x, int y, int w, int h, string text, color bg, color txt, int size)
{
   if(!ObjectCreate(0, name, OBJ_BUTTON, 0, 0, 0))
      Print("PAINEL: falha ao criar ", name, " | erro ", GetLastError());
   ObjectSetInteger(0, name, OBJPROP_CORNER, CORNER_LEFT_UPPER);
   ObjectSetInteger(0, name, OBJPROP_XDISTANCE, InpPanelX + x);
   ObjectSetInteger(0, name, OBJPROP_YDISTANCE, InpPanelY + y);
   ObjectSetInteger(0, name, OBJPROP_XSIZE, w);
   ObjectSetInteger(0, name, OBJPROP_YSIZE, h);
   ObjectSetString(0, name, OBJPROP_TEXT, text);
   ObjectSetString(0, name, OBJPROP_FONT, "Arial");
   ObjectSetInteger(0, name, OBJPROP_FONTSIZE, size);
   ObjectSetInteger(0, name, OBJPROP_COLOR, txt);
   ObjectSetInteger(0, name, OBJPROP_BGCOLOR, bg);
   ObjectSetInteger(0, name, OBJPROP_BORDER_COLOR, bg);
   ObjectSetInteger(0, name, OBJPROP_STATE, false);
   ObjectSetInteger(0, name, OBJPROP_ZORDER, 100);   // botão recebe o clique antes dos retângulos de fundo
   ObjectSetInteger(0, name, OBJPROP_BACK, false);
   ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, name, OBJPROP_HIDDEN, true);
}

//--- Atualiza texto e cor de um label
void SetLbl(string name, string text, color clr)
{
   ObjectSetString(0, name, OBJPROP_TEXT, text);
   ObjectSetInteger(0, name, OBJPROP_COLOR, clr);
}

//--- Número com vírgula decimal (padrão brasileiro)
string FmtNum(double v, int digits)
{
   string s = DoubleToString(v, digits);
   StringReplace(s, ".", ",");
   return s;
}

string FmtMoney(double v)
{
   return FmtNum(v, 2) + " R$";
}

color SignColor(double v)
{
   return (v < 0) ? C_RED : C_GREEN;
}

//--- Converte um matiz (0-360°) em cor RGB saturada (efeito LED)
color HueToColor(double h)
{
   h = MathMod(h, 360.0);
   if(h < 0) h += 360.0;

   double x = 1.0 - MathAbs(MathMod(h / 60.0, 2.0) - 1.0);
   double r = 0, g = 0, b = 0;

   if(h < 60)        { r = 1; g = x; }
   else if(h < 120)  { r = x; g = 1; }
   else if(h < 180)  { g = 1; b = x; }
   else if(h < 240)  { g = x; b = 1; }
   else if(h < 300)  { r = x; b = 1; }
   else              { r = 1; b = x; }

   int ri = (int)(r * 255.0);
   int gi = (int)(g * 255.0);
   int bi = (int)(b * 255.0);
   return (color)((bi << 16) | (gi << 8) | ri);
}

//--- Anima as cores do painel (moldura, linha de destaque, logo e borda do botão)
//    Cada elemento usa um matiz defasado em 120°, criando o efeito de luz RGB correndo.
void AnimatePanel()
{
   if(!panelOn || !panelVisible || !InpPanelRGB || InpRGBSpeed <= 0)
      return;

   double hue = MathMod((double)GetTickCount64() * InpRGBSpeed / 1000.0, 360.0);
   color c1 = HueToColor(hue);
   color c2 = HueToColor(hue + 120.0);
   color c3 = HueToColor(hue + 240.0);
   rgbNow = c1;

   ObjectSetInteger(0, "TP_H_glow", OBJPROP_BGCOLOR, c1);
   ObjectSetInteger(0, "TP_H_glow", OBJPROP_COLOR,   c1);
   ObjectSetInteger(0, "TP_H_line", OBJPROP_BGCOLOR, c2);
   ObjectSetInteger(0, "TP_H_line", OBJPROP_COLOR,   c2);
   ObjectSetInteger(0, "TP_B_logo", OBJPROP_COLOR,   c3);

   // Borda do botão Encerrar acompanha o RGB só no estado normal
   if(confirmUntil == 0 && !eaPaused)
      ObjectSetInteger(0, "TP_B_btn_end", OBJPROP_BORDER_COLOR, c1);

   ChartRedraw();
}

//--- Monta o painel
void CreatePanel()
{
   DeletePanel();

   // --- Cabeçalho (sempre visível)
   color rgb0 = HueToColor(0);
   PnlRect("TP_H_glow", -2, -2, PW + 4, PH + 4, rgb0, rgb0);   // moldura RGB (atrás do painel)
   PnlRect("TP_H_bg", 0, 0, PW, PH, C_BG, C_BG);
   PnlRect("TP_H_bar", 0, 0, PW, 30, C_TITLE, C_TITLE);
   PnlRect("TP_H_line", 0, 30, PW, 2, rgb0, rgb0);             // linha de destaque RGB
   PnlLabel("TP_H_title", 8, 8, "ROBÔ TAKE PROFIT", clrWhite, 10, ANCHOR_LEFT_UPPER, "Arial Bold");
   PnlButton("TP_H_btn_min", PW - 62, 3, 26, 24, "-", C_TITLE, clrWhite, 12);
   PnlButton("TP_H_btn_close", PW - 32, 3, 26, 24, "x", C_TITLE, clrWhite, 10);

   // --- Hora / Ativo / Funcionamento / Data
   PnlLabel("TP_B_l_time", 8, 44, "Hora Servidor", C_BLACK, 9, ANCHOR_LEFT_UPPER);
   PnlLabel("TP_B_v_time", 8, 64, "--:--:--", C_GREEN, 9, ANCHOR_LEFT_UPPER);
   PnlLabel("TP_B_l_sym", PW - 8, 44, "Nome do Ativo", C_BLACK, 9, ANCHOR_RIGHT_UPPER);
   PnlLabel("TP_B_v_sym", PW - 8, 64, _Symbol, C_GREEN, 9, ANCHOR_RIGHT_UPPER);
   PnlLabel("TP_B_l_run", 8, 93, "Funcionamento", C_BLACK, 9, ANCHOR_LEFT_UPPER);
   PnlLabel("TP_B_v_run", 8, 113, "-", C_GREEN, 9, ANCHOR_LEFT_UPPER);
   PnlLabel("TP_B_l_date", PW - 8, 93, "Dia Atual", C_BLACK, 9, ANCHOR_RIGHT_UPPER);
   PnlLabel("TP_B_v_date", PW - 8, 113, "-", C_GREEN, 9, ANCHOR_RIGHT_UPPER);

   // --- Nome do robô no centro (no lugar do logo)
   PnlLabel("TP_B_logo", PW / 2, 56, "TAKE PROFIT", rgbNow, 18, ANCHOR_UPPER, "Arial Black");

   // --- Caixa de latência
   PnlRect("TP_B_lat_box", 8, 143, 423, 64, C_BOX, C_GREEN);
   PnlLabel("TP_B_lat_dot", 18, 151, "●", C_GREEN, 9, ANCHOR_LEFT_UPPER);
   PnlLabel("TP_B_lat_txt", 36, 151, "Latência: -", C_GREEN, 9, ANCHOR_LEFT_UPPER);
   PnlLabel("TP_B_lat_hint", 36, 178, "Latência ideal: abaixo de " + FmtNum(InpIdealLatency, 0) + " ms.", C_GRAY, 8, ANCHOR_LEFT_UPPER);

   // --- Tabela Eficiência / Lucro
   PnlLabel("TP_B_h_eff", 268, 212, "Eficiência", C_BLACK, 9, ANCHOR_RIGHT_UPPER);
   PnlLabel("TP_B_h_luc", PW - 19, 212, "Lucro", C_BLACK, 9, ANCHOR_RIGHT_UPPER);

   string keys[4]   = {"day", "week", "month", "pct"};
   string names[4]  = {"Dia", "Semana", "Mês", "% Dia/Mês"};
   for(int i = 0; i < 4; i++)
   {
      int y = 241 + i * 32;
      PnlLabel("TP_B_r_" + keys[i] + "_n", 8, y, names[i], C_BLACK, 9, ANCHOR_LEFT_UPPER);
      PnlLabel("TP_B_r_" + keys[i] + "_e", 268, y, "0/0 (0,0%)", C_GREEN, 9, ANCHOR_RIGHT_UPPER);
      PnlLabel("TP_B_r_" + keys[i] + "_l", PW - 19, y, "0,00 R$", C_GREEN, 9, ANCHOR_RIGHT_UPPER);
   }

   // --- Conta
   PnlLabel("TP_B_l_acc", 8, 368, "Tipo de Conta", C_BLACK, 9, ANCHOR_LEFT_UPPER);
   PnlLabel("TP_B_v_acc", 8, 388, "-", C_GREEN, 9, ANCHOR_LEFT_UPPER);
   PnlLabel("TP_B_l_cur", 268, 368, "Lucro Corrente", C_BLACK, 9, ANCHOR_RIGHT_UPPER);
   PnlLabel("TP_B_v_cur", 268, 388, "0,00 R$", C_GREEN, 9, ANCHOR_RIGHT_UPPER);
   PnlLabel("TP_B_l_bal", PW - 19, 368, "Saldo da Corretora", C_BLACK, 9, ANCHOR_RIGHT_UPPER);
   PnlLabel("TP_B_v_bal", PW - 19, 388, "0,00 R$", C_GREEN, 9, ANCHOR_RIGHT_UPPER);

   // --- Ordens
   PnlLabel("TP_B_o_h0", 8, 413, "Ordens", C_BLACK, 9, ANCHOR_LEFT_UPPER);
   PnlLabel("TP_B_o_h1", 131, 413, "Contratos", C_BLACK, 9, ANCHOR_RIGHT_UPPER);
   PnlLabel("TP_B_o_h2", 231, 413, "Pontos", C_BLACK, 9, ANCHOR_RIGHT_UPPER);
   PnlLabel("TP_B_o_h3", PW - 19, 413, "Situação", C_BLACK, 9, ANCHOR_RIGHT_UPPER);

   PnlLabel("TP_B_o_b0", 8, 436, "Compra", C_GREEN, 9, ANCHOR_LEFT_UPPER);
   PnlLabel("TP_B_o_b1", 131, 436, "0.00", C_BLACK, 9, ANCHOR_RIGHT_UPPER);
   PnlLabel("TP_B_o_b2", 231, 436, "0", C_GREEN, 9, ANCHOR_RIGHT_UPPER);
   PnlLabel("TP_B_o_b3", PW - 19, 436, "0,00 R$", C_GREEN, 9, ANCHOR_RIGHT_UPPER);

   PnlLabel("TP_B_o_s0", 8, 458, "Venda", C_RED, 9, ANCHOR_LEFT_UPPER);
   PnlLabel("TP_B_o_s1", 131, 458, "0.00", C_BLACK, 9, ANCHOR_RIGHT_UPPER);
   PnlLabel("TP_B_o_s2", 231, 458, "0", C_RED, 9, ANCHOR_RIGHT_UPPER);
   PnlLabel("TP_B_o_s3", PW - 19, 458, "0,00 R$", C_RED, 9, ANCHOR_RIGHT_UPPER);

   // --- Botão Encerrar
   PnlButton("TP_B_btn_end", 17, 483, 406, 24, "Encerrar", C_BTN, clrWhite, 10);
   UpdateEndButton();

   panelVisible = true;
   panelMin = false;
   ChartRedraw();
}

//--- Remove todos os objetos do painel
void DeletePanel()
{
   ObjectsDeleteAll(0, "TP_");
   panelVisible = false;
}

//--- Minimiza / restaura o painel
void ApplyMinimize()
{
   ObjectSetInteger(0, "TP_H_bg", OBJPROP_YSIZE, panelMin ? 32 : PH);
   ObjectSetInteger(0, "TP_H_glow", OBJPROP_YSIZE, panelMin ? 36 : PH + 4);
   ObjectSetString(0, "TP_H_btn_min", OBJPROP_TEXT, panelMin ? "+" : "-");

   int total = ObjectsTotal(0, 0, -1);
   for(int i = 0; i < total; i++)
   {
      string n = ObjectName(0, i, 0, -1);
      if(StringFind(n, "TP_B_") == 0)
         ObjectSetInteger(0, n, OBJPROP_TIMEFRAMES, panelMin ? OBJ_NO_PERIODS : OBJ_ALL_PERIODS);
   }
   ChartRedraw();
}

//--- Texto e cor do botão Encerrar
void UpdateEndButton()
{
   string txt = "Encerrar";
   color  bg  = C_BTN;
   color  fg  = clrWhite;
   color  bd  = rgbNow;      // estado normal: borda acompanha o RGB

   if(confirmUntil > 0)
   {
      txt = "Clique de novo para confirmar";
      bg  = C_AMBER;
      fg  = C'20,20,20';
      bd  = bg;
   }
   else if(eaPaused)
   {
      txt = "Retomar robô";
      bg  = C_BLUE;
      bd  = bg;
   }

   ObjectSetString(0, "TP_B_btn_end", OBJPROP_TEXT, txt);
   ObjectSetInteger(0, "TP_B_btn_end", OBJPROP_COLOR, fg);
   ObjectSetInteger(0, "TP_B_btn_end", OBJPROP_BGCOLOR, bg);
   ObjectSetInteger(0, "TP_B_btn_end", OBJPROP_BORDER_COLOR, bd);
}

//--- Clique no botão Encerrar / Retomar
void OnEndButton()
{
   // Já encerrado: retoma
   if(eaPaused)
   {
      eaPaused = false;
      confirmUntil = 0;
      Print("Robô retomado pelo painel.");
      UpdateEndButton();
      return;
   }

   // Segundo clique dentro de 4 segundos: confirma
   if(confirmUntil > 0 && TimeLocal() <= confirmUntil)
   {
      confirmUntil = 0;
      CloseAllEAPositions();
      eaPaused = true;
      Print("Robô encerrado pelo painel: posições fechadas e novas entradas bloqueadas.");
   }
   else
      confirmUntil = TimeLocal() + 4;

   UpdateEndButton();
}

//--- Controle para não executar o mesmo clique duas vezes
uint   lastBtnTick = 0;
string lastBtnName = "";

//--- Executa a ação de um botão do painel
void HandlePanelButton(string name)
{
   // O mesmo clique pode chegar por dois caminhos (objeto e gráfico): ignora o repetido
   uint nowTick = GetTickCount();
   if(name == lastBtnName && nowTick - lastBtnTick < 400)
      return;
   lastBtnName = name;
   lastBtnTick = nowTick;

   Print("[PAINEL] clique no botão: ", name);

   ObjectSetInteger(0, name, OBJPROP_STATE, false);   // solta o botão (visual)

   if(name == "TP_H_btn_min")
   {
      panelMin = !panelMin;
      ApplyMinimize();
      if(!panelMin)
         UpdatePanel();      // ao restaurar, já atualiza os valores
   }
   else if(name == "TP_H_btn_close")
   {
      DeletePanel();         // Fecha o painel (volta ao recarregar o robô)
      ChartRedraw();
   }
   else if(name == "TP_B_btn_end")
   {
      OnEndButton();
      ChartRedraw();
   }
}

//--- Verifica se o ponto (x,y) está dentro de uma caixa
bool InBox(int x, int y, int bx, int by, int bw, int bh)
{
   return (x >= bx && x <= bx + bw && y >= by && y <= by + bh);
}

//--- Descobre qual botão está sob o clique (pelas coordenadas na tela)
string HitTestButton(int x, int y)
{
   if(InBox(x, y, InpPanelX + PW - 62, InpPanelY + 3, 26, 24)) return "TP_H_btn_min";
   if(InBox(x, y, InpPanelX + PW - 32, InpPanelY + 3, 26, 24)) return "TP_H_btn_close";
   if(!panelMin && InBox(x, y, InpPanelX + 17, InpPanelY + 483, 406, 24)) return "TP_B_btn_end";
   return "";
}

//--- Cliques no gráfico (botões do painel)
void OnChartEvent(const int id, const long &lparam, const double &dparam, const string &sparam)
{
   if(!panelVisible)
      return;

   // Caminho 1: clique direto no objeto (botão)
   if(id == CHARTEVENT_OBJECT_CLICK)
   {
      if(sparam == "TP_H_btn_min" || sparam == "TP_H_btn_close" || sparam == "TP_B_btn_end")
         HandlePanelButton(sparam);
      return;
   }

   // Caminho 2: clique no gráfico por coordenadas (cobre o caso do clique não chegar ao botão)
   if(id == CHARTEVENT_CLICK)
   {
      string hit = HitTestButton((int)lparam, (int)dparam);
      if(hit != "")
         HandlePanelButton(hit);
   }
}

//--- Acumulador por posição (soma entrada + saída + comissões)
struct PosAgg
{
   ulong    id;
   double   net;
   bool     closed;
   datetime closeTime;
   long     type;         // tipo do deal de entrada (BUY = posição comprada)
   double   entryVol;
   double   entryPrice;   // preço médio de entrada
   double   exitVol;
   double   exitPrice;    // preço médio de saída
   double   dealProfit;   // soma de DEAL_PROFIT informada pela corretora
};

int FindPos(PosAgg &arr[], ulong id)
{
   for(int i = ArraySize(arr) - 1; i >= 0; i--)
      if(arr[i].id == id) return i;
   return -1;
}

//--- Calcula Dia / Semana / Mês pelo histórico, agrupando por POSIÇÃO
void CalcStats(bool verbose = false)
{
   stDay.trades = 0;   stDay.wins = 0;   stDay.profit = 0;   stDay.absProfit = 0;
   stWeek.trades = 0;  stWeek.wins = 0;  stWeek.profit = 0;  stWeek.absProfit = 0;
   stMonth.trades = 0; stMonth.wins = 0; stMonth.profit = 0; stMonth.absProfit = 0;

   datetime now      = TimeCurrent();
   datetime dayStart = TodayStart();

   MqlDateTime dt;
   TimeToStruct(now, dt);

   // Semana começa na segunda-feira
   int back = (dt.day_of_week == 0) ? 6 : dt.day_of_week - 1;
   datetime weekStart = dayStart - (datetime)(back * 86400);

   MqlDateTime m = dt;
   m.day = 1; m.hour = 0; m.min = 0; m.sec = 0;
   datetime monthStart = StructToTime(m);

   datetime from = (weekStart < monthStart) ? weekStart : monthStart;

   if(!HistorySelect(from, now + 86400))
      return;

   PosAgg pos[];
   int total = HistoryDealsTotal();

   // Deals em ordem cronológica: a entrada (com nosso magic) vem antes da saída,
   // então a saída é associada à posição pelo ID mesmo que o magic venha diferente.
   for(int i = 0; i < total; i++)
   {
      ulong deal = HistoryDealGetTicket(i);
      if(deal == 0) continue;
      if(HistoryDealGetString(deal, DEAL_SYMBOL) != _Symbol) continue;

      long dtype = HistoryDealGetInteger(deal, DEAL_TYPE);
      if(dtype != DEAL_TYPE_BUY && dtype != DEAL_TYPE_SELL) continue;

      ulong pid  = (ulong)HistoryDealGetInteger(deal, DEAL_POSITION_ID);
      bool  mine = (HistoryDealGetInteger(deal, DEAL_MAGIC) == InpMagicNumber);

      int idx = FindPos(pos, pid);
      if(idx < 0)
      {
         if(!mine) continue;
         idx = ArraySize(pos);
         ArrayResize(pos, idx + 1);
         pos[idx].id = pid;
         pos[idx].net = 0;
         pos[idx].closed = false;
         pos[idx].closeTime = 0;
         pos[idx].type = dtype;
         pos[idx].entryVol = 0;
         pos[idx].entryPrice = 0;
         pos[idx].exitVol = 0;
         pos[idx].exitPrice = 0;
         pos[idx].dealProfit = 0;
      }

      pos[idx].net += HistoryDealGetDouble(deal, DEAL_PROFIT)
                    + HistoryDealGetDouble(deal, DEAL_SWAP)
                    + HistoryDealGetDouble(deal, DEAL_COMMISSION)
                    + HistoryDealGetDouble(deal, DEAL_FEE);

      long   entry = HistoryDealGetInteger(deal, DEAL_ENTRY);
      double dPrice = HistoryDealGetDouble(deal, DEAL_PRICE);
      double dVol   = HistoryDealGetDouble(deal, DEAL_VOLUME);

      if(entry == DEAL_ENTRY_IN)
      {
         double nv = pos[idx].entryVol + dVol;
         if(nv > 0)
            pos[idx].entryPrice = (pos[idx].entryPrice * pos[idx].entryVol + dPrice * dVol) / nv;
         pos[idx].entryVol = nv;
         pos[idx].type = dtype;
      }
      else if(entry == DEAL_ENTRY_OUT || entry == DEAL_ENTRY_INOUT || entry == DEAL_ENTRY_OUT_BY)
      {
         double nv = pos[idx].exitVol + dVol;
         if(nv > 0)
            pos[idx].exitPrice = (pos[idx].exitPrice * pos[idx].exitVol + dPrice * dVol) / nv;
         pos[idx].exitVol = nv;
         pos[idx].dealProfit += HistoryDealGetDouble(deal, DEAL_PROFIT);
         pos[idx].closed = true;
         pos[idx].closeTime = (datetime)HistoryDealGetInteger(deal, DEAL_TIME);
      }
   }

   // Só posições FECHADAS entram; vitória = resultado líquido total > 0
   for(int i = 0; i < ArraySize(pos); i++)
   {
      if(!pos[i].closed) continue;

      datetime t = pos[i].closeTime;
      double   n = pos[i].net;

      // Se a corretora NÃO informou o lucro do negócio (DEAL_PROFIT = 0) mas o preço de
      // saída é diferente do de entrada, estima o resultado pelos preços (pontos x valor do tick)
      bool estimated = false;
      if(MathAbs(pos[i].dealProfit) < 0.000001 && pos[i].entryVol > 0 && pos[i].exitVol > 0 &&
         MathAbs(pos[i].exitPrice - pos[i].entryPrice) > 0.0000001)
      {
         double tSize = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
         double tVal  = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE_PROFIT);
         if(tVal <= 0) tVal = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE);
         if(tSize > 0 && tVal > 0)
         {
            double dir = (pos[i].type == DEAL_TYPE_BUY) ? 1.0 : -1.0;
            double pts = dir * (pos[i].exitPrice - pos[i].entryPrice);
            n += pts / tSize * tVal * pos[i].exitVol;
            estimated = true;
         }
      }
      bool   win = (n > 0);

      if(verbose)
         Print("[PAINEL] Posição ", pos[i].id, " | entrada ", pos[i].entryPrice, " saída ", pos[i].exitPrice,
               " | lucro corretora: ", DoubleToString(pos[i].dealProfit, 2),
               " | líquido usado: ", DoubleToString(n, 2), estimated ? " (ESTIMADO pelos preços)" : "");

      if(t >= monthStart) { stMonth.trades++; stMonth.profit += n; stMonth.absProfit += MathAbs(n); if(win) stMonth.wins++; }
      if(t >= weekStart)  { stWeek.trades++;  stWeek.profit  += n; stWeek.absProfit  += MathAbs(n); if(win) stWeek.wins++;  }
      if(t >= dayStart)   { stDay.trades++;   stDay.profit   += n; stDay.absProfit   += MathAbs(n); if(win) stDay.wins++;   }
   }
}

//--- Resumo das posições abertas (compra / venda)
void CalcPositions(double &buyVol, double &sellVol, double &buyPts, double &sellPts,
                   double &buyPL, double &sellPL)
{
   buyVol = 0; sellVol = 0; buyPts = 0; sellPts = 0; buyPL = 0; sellPL = 0;
   double bw = 0, sw = 0;

   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if(PositionGetInteger(POSITION_MAGIC) != InpMagicNumber) continue;

      double vol = PositionGetDouble(POSITION_VOLUME);
      double op  = PositionGetDouble(POSITION_PRICE_OPEN);
      double cur = PositionGetDouble(POSITION_PRICE_CURRENT);
      double pl  = PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP);

      if(PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY)
      {
         buyVol += vol;
         bw     += vol * (cur - op) / pointValue;
         buyPL  += pl;
      }
      else
      {
         sellVol += vol;
         sw      += vol * (op - cur) / pointValue;
         sellPL  += pl;
      }
   }

   if(buyVol > 0)  buyPts  = bw / buyVol;
   if(sellVol > 0) sellPts = sw / sellVol;
}

//--- Texto de eficiência: acertos/operações (taxa de acerto)
string EffText(PeriodStats &s)
{
   double rate = (s.trades > 0) ? 100.0 * s.wins / s.trades : 0.0;
   return IntegerToString(s.wins) + "/" + IntegerToString(s.trades) + " (" + FmtNum(rate, 1) + "%)";
}

//--- Tipo de conta (ex.: NETTING REAL)
string AccountTypeText()
{
   ENUM_ACCOUNT_MARGIN_MODE mm = (ENUM_ACCOUNT_MARGIN_MODE)AccountInfoInteger(ACCOUNT_MARGIN_MODE);
   string s = "NETTING";
   if(mm == ACCOUNT_MARGIN_MODE_RETAIL_HEDGING) s = "HEDGING";
   else if(mm == ACCOUNT_MARGIN_MODE_EXCHANGE)  s = "EXCHANGE";

   ENUM_ACCOUNT_TRADE_MODE tm = (ENUM_ACCOUNT_TRADE_MODE)AccountInfoInteger(ACCOUNT_TRADE_MODE);
   string t = "REAL";
   if(tm == ACCOUNT_TRADE_MODE_DEMO)         t = "DEMO";
   else if(tm == ACCOUNT_TRADE_MODE_CONTEST) t = "CONCURSO";

   return s + " " + t;
}

//--- Situação do robô
string RunStatusText(color &clr)
{
   clr = C_GREEN;

   if(eaPaused)
   {
      clr = C_RED;
      return "Encerrado";
   }
   if(!TerminalInfoInteger(TERMINAL_TRADE_ALLOWED) || !MQLInfoInteger(MQL_TRADE_ALLOWED))
   {
      clr = C_RED;
      return "Trading desativado";
   }
   if(AccountInfoDouble(ACCOUNT_BALANCE) <= 0)
   {
      clr = C_RED;
      return "Sem saldo";
   }
   if(dailyBlocked)
   {
      if(dailyBlockReason == "GAIN")
         return "Meta atingida";
      clr = C_RED;
      return "Limite de perda";
   }
   if(!IsTradingTime())
   {
      clr = C_AMBER;
      return "Fora do horário";
   }
   return "Operando";
}

//--- Atualiza todos os valores do painel
void UpdatePanel()
{
   if(!panelOn || !panelVisible || panelMin)
      return;

   // Fim da janela de confirmação do botão Encerrar
   if(confirmUntil > 0 && TimeLocal() > confirmUntil)
   {
      confirmUntil = 0;
      UpdateEndButton();
   }

   // --- Hora, data, ativo, situação
   datetime srv = TimeTradeServer();
   MqlDateTime dt;
   TimeToStruct(srv, dt);
   SetLbl("TP_B_v_time", StringFormat("%02d:%02d:%02d", dt.hour, dt.min, dt.sec), C_GREEN);
   SetLbl("TP_B_v_date", StringFormat("%02d.%02d.%04d", dt.day, dt.mon, dt.year), C_GREEN);
   SetLbl("TP_B_v_sym", _Symbol, C_GREEN);

   color runClr;
   string runTxt = RunStatusText(runClr);
   SetLbl("TP_B_v_run", runTxt, runClr);

   // --- Latência (ping em microssegundos → ms)
   long pingRaw = TerminalInfoInteger(TERMINAL_PING_LAST);
   color latClr = C_GREEN;
   string latTxt;
   if(pingRaw <= 0)
   {
      latTxt = "Latência: sem medição";
      latClr = C_GRAY;
   }
   else
   {
      double ms = pingRaw / 1000.0;
      string q;
      if(ms < InpIdealLatency)            { q = "Excelente"; latClr = C_GREEN; }
      else if(ms < InpIdealLatency * 3.0) { q = "Boa";       latClr = C_GREEN; }
      else if(ms < InpIdealLatency * 10.0){ q = "Regular";   latClr = C_AMBER; }
      else                                { q = "Alta";      latClr = C_RED;   }
      latTxt = "Latência: " + FmtNum(ms, 3) + " ms · " + q;
   }
   SetLbl("TP_B_lat_dot", "●", latClr);
   SetLbl("TP_B_lat_txt", latTxt, latClr);
   ObjectSetInteger(0, "TP_B_lat_box", OBJPROP_COLOR, latClr);
   ObjectSetInteger(0, "TP_B_lat_box", OBJPROP_BGCOLOR,
                    (latClr == C_GREEN) ? C_BOX : (latClr == C_RED ? C_BOX_BAD : C_BOX_WARN));

   // --- Estatísticas Dia / Semana / Mês
   // Recalcula quando entra um negócio novo ou a cada 3 s de tempo do servidor/simulado
   datetime nowT = TimeCurrent();

   // Detecta negócio novo pela quantidade de deals no histórico
   // (no testador o OnTradeTransaction pode disparar antes do deal entrar no histórico)
   bool newDeals = false;
   if(HistorySelect(0, nowT + 86400))
   {
      int dealsNow = HistoryDealsTotal();
      if(dealsNow != lastDealsTotal)
      {
         lastDealsTotal = dealsNow;
         newDeals = true;
      }
   }

   if(newDeals || statsDirty || !statsReady || nowT - lastStatsTime >= 3)
   {
      CalcStats(newDeals);
      lastStatsTime = nowT;
      statsReady = true;
      statsDirty = false;
      if(newDeals)
         Print("[PAINEL] Dia: ", stDay.wins, "/", stDay.trades, " | Lucro dia: R$ ", DoubleToString(stDay.profit, 2),
               " | Mês: ", stMonth.wins, "/", stMonth.trades, " | Lucro mês: R$ ", DoubleToString(stMonth.profit, 2));
   }

   SetLbl("TP_B_r_day_e",   EffText(stDay),   C_GREEN);
   SetLbl("TP_B_r_day_l",   FmtMoney(stDay.profit),   SignColor(stDay.profit));
   SetLbl("TP_B_r_week_e",  EffText(stWeek),  C_GREEN);
   SetLbl("TP_B_r_week_l",  FmtMoney(stWeek.profit),  SignColor(stWeek.profit));
   SetLbl("TP_B_r_month_e", EffText(stMonth), C_GREEN);
   SetLbl("TP_B_r_month_l", FmtMoney(stMonth.profit), SignColor(stMonth.profit));

   // % Dia/Mês: participação do dia nas operações e no resultado do mês.
   // O resultado usa como base a soma dos ganhos e perdas do mês em valor absoluto,
   // então o percentual fica sempre entre -100% e +100% (o sinal mostra se o dia foi ganho ou perda),
   // sem distorcer quando o lucro líquido do mês é pequeno, zero ou negativo.
   double pctTrades = (stMonth.trades > 0) ? 100.0 * stDay.trades / stMonth.trades : 0.0;
   double pctProfit = (stMonth.absProfit > 0) ? 100.0 * stDay.profit / stMonth.absProfit : 0.0;
   SetLbl("TP_B_r_pct_e", FmtNum(pctTrades, 2) + "%", C_GREEN);
   SetLbl("TP_B_r_pct_l", FmtNum(pctProfit, 2) + "%", SignColor(pctProfit));

   // --- Conta e posição
   double buyVol, sellVol, buyPts, sellPts, buyPL, sellPL;
   CalcPositions(buyVol, sellVol, buyPts, sellPts, buyPL, sellPL);
   double floating = buyPL + sellPL;

   SetLbl("TP_B_v_acc", AccountTypeText(), C_GREEN);
   SetLbl("TP_B_v_cur", FmtMoney(floating), SignColor(floating));
   SetLbl("TP_B_v_bal", FmtMoney(AccountInfoDouble(ACCOUNT_BALANCE)), C_GREEN);

   // --- Ordens
   SetLbl("TP_B_o_b1", DoubleToString(buyVol, 2), C_BLACK);
   SetLbl("TP_B_o_b2", DoubleToString(buyPts, 0), (buyVol > 0) ? SignColor(buyPts) : C_GREEN);
   SetLbl("TP_B_o_b3", FmtMoney(buyPL), (buyVol > 0) ? SignColor(buyPL) : C_GREEN);

   SetLbl("TP_B_o_s1", DoubleToString(sellVol, 2), C_BLACK);
   SetLbl("TP_B_o_s2", DoubleToString(sellPts, 0), (sellVol > 0 && sellPts >= 0) ? C_GREEN : C_RED);
   SetLbl("TP_B_o_s3", FmtMoney(sellPL), (sellVol > 0 && sellPL >= 0) ? C_GREEN : C_RED);

   ChartRedraw();
}
//+------------------------------------------------------------------+