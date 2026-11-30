//+------------------------------------------------------------------+
//|                                                   ShadowGrid.mq5 |
//|      ShadowGrid Forward — Grid pra frente + Trailing + Fecha a outra |
//|      v1.12 — Backoff no rollover, log de estado e de ordens      |
//+------------------------------------------------------------------+
#property copyright "ShadowGrid Forward"
#property version   "1.12"
#property strict

#include <Trade\Trade.mqh>
#include <Trade\PositionInfo.mqh>
#include <Trade\OrderInfo.mqh>

#define EA_NAME     "ShadowGrid"
#define EA_VERSION  "1.12"
#define PFX         "SG_"

CTrade         trade;
CPositionInfo  pos;
COrderInfo     ord;

//==================================================================//
//                            PARÂMETROS                             //
//==================================================================//
input group "═════════ GERAL ═════════"
input int      InpMagic            = 20250928;     // Magic Number
input string   InpComment          = "ShadowGrid"; // Comentário das ordens
input double   InpLot              = 0.10;         // Lote por nível
input int      InpDeviationPts     = 30;           // Slippage máximo (pontos)

input group "═════════ ENTRADA E GRID ═════════"
input int      InpDistancePoints   = 150;          // Distância inicial Buy/Sell Stop (pontos)
input int      InpGridStepPoints   = 100;          // Passo do grid pra frente (pontos)
input int      InpMaxGridLevels    = 10;           // Máximo de níveis (posições abertas)
input int      InpPendingRefreshPts= 20;           // Só reposiciona a pendente se o preço andou X pontos

input group "═════════ FILTROS ═════════"
input bool     InpOnlyBuy          = false;        // Operar somente compras
input bool     InpOnlySell         = false;        // Operar somente vendas
input int      InpMaxSpreadPts     = 0;            // Spread máximo em pontos (0 = desliga)
input bool     InpUseTimeFilter    = false;        // Usar filtro de horário (hora do servidor)
input int      InpStartHour        = 9;            // Hora início
input int      InpEndHour          = 18;           // Hora fim
input bool     InpCloseOutOfHours  = false;        // Fechar tudo ao sair do horário

//------------------------------------------------------------------//
//  LUCRO                                                            //
//------------------------------------------------------------------//
input group "═════════ LUCRO ▸ TRAILING ═════════"
input int      InpTrailingStart    = 80;           // Começa com +X pontos de lucro
input int      InpTrailingDistance = 40;           // Distância do preço ao SL (pontos) — 0 desliga
input int      InpTrailingStep     = 10;           // Só move o SL se avançar X pontos

input group "═════════ LUCRO ▸ METAS ═════════"
input double   InpBasketTargetUSD  = 0.0;          // Fecha a cesta ao atingir +$ (0 = desliga)
input double   InpDailyTargetUSD   = 20.0;         // Meta diária em $ (0 = desliga)

//------------------------------------------------------------------//
//  RISCO                                                            //
//------------------------------------------------------------------//
input group "═════════ RISCO ▸ STOPS ═════════"
input double   InpMaxLossUSD       = 10.0;         // Perda máxima da cesta em $ (0 = desliga)
input double   InpDailyMaxLossUSD  = 0.0;          // Perda máxima do dia em $ (0 = desliga)
input int      InpHardStopPoints   = 0;            // SL de proteção por posição, em pontos (0 = desliga)
input int      InpCooldownMinAfterLoss = 0;        // Pausa (min) após estourar a perda da cesta

input group "═════════ RISCO ▸ MARGEM ═════════"
input bool     InpAutoReduceLot    = true;         // Reduz o lote se a margem livre não comportar (em vez de não abrir)

input group "═════════ PAINEL ═════════"
input bool     InpShowPanel        = true;         // Mostrar painel
input int      InpPanelX           = 16;           // Posição X
input int      InpPanelY           = 24;           // Posição Y
input int      InpPanelScale       = 100;          // Escala (%) — 125/150 em telas 4K
input bool     InpShowLines        = true;         // Linhas de preço médio e próximo nível

//==================================================================//
//                        DESIGN SYSTEM (PAINEL)                     //
//==================================================================//
// Cores (tokens semânticos)
#define C_BG      C'11,14,20'
#define C_CARD    C'19,23,32'
#define C_ELEV    C'27,32,44'
#define C_BORDER  C'40,47,63'
#define C_TXT     C'233,237,245'
#define C_MUTED   C'122,133,153'
#define C_ACCENT  C'96,165,250'
#define C_UP      C'52,211,153'
#define C_DOWN    C'248,100,100'
#define C_WARN    C'251,191,36'

// Tipografia
#define FONT_UI    "Segoe UI"
#define FONT_UI_B  "Segoe UI Semibold"
#define FONT_MONO  "Consolas"

// Escala da grade (px a 100%)
#define PANEL_W    344
#define PANEL_H    496
#define PANEL_H_MIN 52

//==================================================================//
//                              ESTADO                               //
//==================================================================//
enum ENUM_LOCK { LOCK_NONE = 0, LOCK_TARGET = 1, LOCK_LOSS = 2 };

struct BasketInfo
{
   int    count, buys, sells;
   double lots, floating, avgPrice, highestBuy, lowestSell;
   bool   lastIsBuy;
};

double    g_point  = 0.0;
int       g_digits = 0;

BasketInfo g_b;
int        g_direction   = 0;       // 1 = cesta de compra, -1 = venda, 0 = flat
ENUM_LOCK  g_lock        = LOCK_NONE;
datetime   g_lockUntil   = 0;       // pausa após perda da cesta
datetime   g_lastDay     = 0;
datetime   g_nextTry     = 0;       // backoff após falha de envio
double     g_nextGridPrice = 0.0;

// Modo de preenchimento / validade aceitos pela corretora para pendentes (descobertos em runtime)
ENUM_ORDER_TYPE_FILLING g_fill  = ORDER_FILLING_RETURN;
ENUM_ORDER_TYPE_TIME    g_otime = ORDER_TIME_GTC;

// Último problema de envio (mostrado no painel e no log)
string     g_issue     = "";
datetime   g_issueTime = 0;
uint       g_issueRc   = 0;
int        g_fails     = 0;        // falhas seguidas de envio (backoff progressivo)
string     g_why       = "#init";  // motivo atual de não operar ("" = livre)
int        g_prevCount = 0;

// Histórico do dia em cache (sem HistorySelect a cada tick)
bool       g_histDirty   = true;
datetime   g_lastRecalc  = 0;
double     g_closedPL    = 0.0;
int        g_dayTrades   = 0, g_dayWins = 0, g_dayLosses = 0;

// Painel
bool       g_collapsed   = false;
double     g_scale       = 1.0;
string     g_body[];
int        g_bodyCount   = 0;

//==================================================================//
//                               INIT                                //
//==================================================================//
int OnInit()
{
   if(InpLot <= 0 || InpDistancePoints <= 0 || InpGridStepPoints <= 0 || InpMaxGridLevels < 1)
   {
      Print("ShadowGrid: parâmetros inválidos (lote, distância, passo e níveis devem ser > 0).");
      return INIT_PARAMETERS_INCORRECT;
   }
   if(InpOnlyBuy && InpOnlySell)
   {
      Print("ShadowGrid: 'Somente compras' e 'Somente vendas' estão ligados ao mesmo tempo.");
      return INIT_PARAMETERS_INCORRECT;
   }
   if(InpUseTimeFilter && (InpStartHour < 0 || InpStartHour > 23 || InpEndHour < 0 || InpEndHour > 24))
   {
      Print("ShadowGrid: horário inválido (início 0-23, fim 0-24).");
      return INIT_PARAMETERS_INCORRECT;
   }

   g_point  = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
   g_digits = (int)SymbolInfoInteger(_Symbol, SYMBOL_DIGITS);
   g_scale  = MathMax(0.75, MathMin(3.0, InpPanelScale / 100.0));

   trade.SetExpertMagicNumber(InpMagic);
   trade.SetDeviationInPoints(InpDeviationPts);
   trade.SetTypeFillingBySymbol(_Symbol);

   if((ENUM_ACCOUNT_MARGIN_MODE)AccountInfoInteger(ACCOUNT_MARGIN_MODE) != ACCOUNT_MARGIN_MODE_RETAIL_HEDGING)
      Print("AVISO ShadowGrid: a conta NÃO é hedging. Em conta netting as posições do grid se fundem e a lógica de níveis não funciona.");
   if(!TerminalInfoInteger(TERMINAL_TRADE_ALLOWED))
      Print("AVISO ShadowGrid: AutoTrading desligado no terminal.");

   g_lastDay    = DayStart();
   g_lock       = LOCK_NONE;
   g_lockUntil  = 0;
   g_histDirty  = true;
   RecalcHistory();
   ScanBasket(g_b);

   if(InpShowPanel) { BuildPanel(); UpdatePanel(); }
   EventSetTimer(1);

   double mgn = 0.0;
   if(!OrderCalcMargin(ORDER_TYPE_BUY, _Symbol, NormalizeLots(InpLot), SymbolInfoDouble(_Symbol, SYMBOL_ASK), mgn))
      mgn = 0.0;
   PrintFormat("ShadowGrid: %s digits=%d ponto=%s stops=%d freeze=%d spread=%d | lote=%.2f margem~%.2f livre=%.2f",
               _Symbol, g_digits, DoubleToString(g_point, g_digits),
               (int)SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL),
               (int)SymbolInfoInteger(_Symbol, SYMBOL_TRADE_FREEZE_LEVEL),
               (int)SymbolInfoInteger(_Symbol, SYMBOL_SPREAD),
               NormalizeLots(InpLot), mgn, AccountInfoDouble(ACCOUNT_MARGIN_FREE));

   PrintFormat("%s v%s iniciado | lote=%.2f | dist=%d | passo=%d | níveis=%d | perda cesta=$%.2f | meta dia=$%.2f",
               EA_NAME, EA_VERSION, InpLot, InpDistancePoints, InpGridStepPoints,
               InpMaxGridLevels, InpMaxLossUSD, InpDailyTargetUSD);
   return INIT_SUCCEEDED;
}

void OnDeinit(const int reason)
{
   EventKillTimer();
   ObjectsDeleteAll(0, PFX);
}

//==================================================================//
//                          TICK / TIMER / EVENTOS                   //
//==================================================================//
void OnTick()
{
   CheckNewDay();
   if(g_histDirty) RecalcHistory();
   ScanBasket(g_b);

   if(g_b.count != g_prevCount)
   {
      PrintFormat("ShadowGrid: posicoes %d -> %d | lotes=%.2f | flutuante=%.2f", g_prevCount, g_b.count, g_b.lots, g_b.floating);
      g_prevCount = g_b.count;
   }

   // Proteções valem SEMPRE (antes só rodavam com posição aberta e dentro do horário)
   if(CheckProtections()) return;

   bool inHours = (!InpUseTimeFilter || IsTradingTime());

   if(g_b.count > 0)
   {
      if(!inHours && InpCloseOutOfHours)
      {
         Print("ShadowGrid: fora do horário — fechando tudo.");
         CloseAllPositions();
         CancelAllPending();
         g_direction = 0;
         return;
      }
      // Fora do horário só impede NOVOS níveis; a cesta aberta continua sendo gerida
      ManageInPosition(inHours && g_lock == LOCK_NONE);
      return;
   }

   // FLAT
   g_direction = 0;
   g_nextGridPrice = 0.0;

   string why = FlatBlockReason(inHours);
   SetWhy(why);
   if(why != "")
   {
      if(why != "spread acima do máximo") CancelAllPending();   // spread alto só pausa, não apaga
      return;
   }

   ManageFlatState();
}

void OnTimer()
{
   if(TimeCurrent() - g_lastRecalc >= 30) g_histDirty = true;   // rede de segurança
   if(g_histDirty) RecalcHistory();
   ScanBasket(g_b);
   if(InpShowPanel) UpdatePanel();
   if(InpShowLines) DrawLines();
   PrintDiag();
}

void OnTradeTransaction(const MqlTradeTransaction &trans, const MqlTradeRequest &request, const MqlTradeResult &result)
{
   if(trans.type == TRADE_TRANSACTION_DEAL_ADD) g_histDirty = true;
}

void OnChartEvent(const int id, const long &lparam, const double &dparam, const string &sparam)
{
   if(id == CHARTEVENT_OBJECT_CLICK && sparam == PFX + "btn")
   {
      g_collapsed = !g_collapsed;
      ObjectSetInteger(0, PFX + "btn", OBJPROP_STATE, false);
      ApplyCollapse();
      UpdatePanel();
   }
}

//==================================================================//
//                        DIA / HISTÓRICO                            //
//==================================================================//
datetime DayStart()
{
   MqlDateTime d; TimeToStruct(TimeCurrent(), d);
   d.hour = 0; d.min = 0; d.sec = 0;
   return StructToTime(d);
}

void CheckNewDay()
{
   datetime today = DayStart();
   if(today == g_lastDay) return;
   g_lastDay   = today;
   g_lock      = LOCK_NONE;
   g_lockUntil = 0;
   g_histDirty = true;
   Print("ShadowGrid: novo dia — trading liberado.");
}

// Resultado fechado do dia (inclui comissão de entrada). Recalcula só quando há deal novo.
void RecalcHistory()
{
   g_closedPL = 0.0; g_dayTrades = 0; g_dayWins = 0; g_dayLosses = 0;
   g_lastRecalc = TimeCurrent();
   g_histDirty  = false;

   if(!HistorySelect(g_lastDay, TimeCurrent() + 60)) { g_histDirty = true; return; }

   int total = HistoryDealsTotal();
   for(int i = 0; i < total; i++)
   {
      ulong t = HistoryDealGetTicket(i);
      if(t == 0) continue;
      if(HistoryDealGetString(t, DEAL_SYMBOL) != _Symbol) continue;
      if(HistoryDealGetInteger(t, DEAL_MAGIC) != InpMagic) continue;

      long   en   = HistoryDealGetInteger(t, DEAL_ENTRY);
      double comm = HistoryDealGetDouble(t, DEAL_COMMISSION);

      if(en == DEAL_ENTRY_IN) { g_closedPL += comm; continue; }

      if(en == DEAL_ENTRY_OUT || en == DEAL_ENTRY_OUT_BY || en == DEAL_ENTRY_INOUT)
      {
         double p = HistoryDealGetDouble(t, DEAL_PROFIT) + HistoryDealGetDouble(t, DEAL_SWAP) + comm;
         g_closedPL += p;
         g_dayTrades++;
         if(p >= 0) g_dayWins++; else g_dayLosses++;
      }
   }
}

double DayNet() { return g_closedPL + g_b.floating; }

//==================================================================//
//                         LEITURA DA CESTA                          //
//==================================================================//
void ScanBasket(BasketInfo &b)
{
   b.count = 0; b.buys = 0; b.sells = 0;
   b.lots = 0.0; b.floating = 0.0; b.avgPrice = 0.0;
   b.highestBuy = 0.0; b.lowestSell = 0.0; b.lastIsBuy = true;

   double wsum = 0.0, lowS = DBL_MAX;
   ulong  lastMsc = 0;

   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      if(!pos.SelectByIndex(i)) continue;
      if(pos.Symbol() != _Symbol || pos.Magic() != InpMagic) continue;

      double v = pos.Volume();
      b.count++;
      b.lots     += v;
      wsum       += pos.PriceOpen() * v;
      b.floating += pos.Profit() + pos.Swap();

      bool isBuy = (pos.PositionType() == POSITION_TYPE_BUY);
      if(isBuy) { b.buys++;  b.highestBuy = MathMax(b.highestBuy, pos.PriceOpen()); }
      else      { b.sells++; lowS = MathMin(lowS, pos.PriceOpen()); }

      ulong msc = pos.TimeMsc();
      if(msc >= lastMsc) { lastMsc = msc; b.lastIsBuy = isBuy; }
   }
   b.lowestSell = (lowS == DBL_MAX) ? 0.0 : lowS;
   b.avgPrice   = (b.lots > 0.0) ? wsum / b.lots : 0.0;
}

int CountPending()
{
   int n = 0;
   for(int i = OrdersTotal() - 1; i >= 0; i--)
   {
      if(!ord.SelectByIndex(i)) continue;
      if(ord.Symbol() == _Symbol && ord.Magic() == InpMagic) n++;
   }
   return n;
}

//==================================================================//
//                            PROTEÇÕES                              //
//==================================================================//
void LockDay(ENUM_LOCK why, string msg)
{
   Print("ShadowGrid: ", msg);
   CloseAllPositions();
   CancelAllPending();
   g_lock      = why;
   g_direction = 0;
   g_histDirty = true;
}

// Retorna true se fechou tudo neste tick
bool CheckProtections()
{
   double dayNet = DayNet();

   if(g_lock == LOCK_NONE)
   {
      if(InpDailyTargetUSD > 0 && dayNet >= InpDailyTargetUSD)
      {
         LockDay(LOCK_TARGET, StringFormat("META DIÁRIA atingida ($%.2f). Fechando tudo até amanhã.", dayNet));
         return true;
      }
      if(InpDailyMaxLossUSD > 0 && dayNet <= -InpDailyMaxLossUSD)
      {
         LockDay(LOCK_LOSS, StringFormat("PERDA DIÁRIA máxima atingida ($%.2f). Fechando tudo até amanhã.", dayNet));
         return true;
      }
   }

   if(g_b.count == 0) return false;

   if(InpBasketTargetUSD > 0 && g_b.floating >= InpBasketTargetUSD)
   {
      PrintFormat("ShadowGrid: alvo da cesta atingido ($%.2f). Fechando cesta.", g_b.floating);
      CloseAllPositions();
      CancelAllPending();
      g_direction = 0; g_histDirty = true;
      return true;
   }

   if(InpMaxLossUSD > 0 && g_b.floating <= -InpMaxLossUSD)
   {
      PrintFormat("ShadowGrid: MAX LOSS da cesta ($%.2f). Fechando posições e pendentes.", g_b.floating);
      CloseAllPositions();
      CancelAllPending();
      g_direction = 0; g_histDirty = true;
      if(InpCooldownMinAfterLoss > 0) g_lockUntil = TimeCurrent() + InpCooldownMinAfterLoss * 60;
      return true;
   }
   return false;
}

//==================================================================//
//                          ESTADO FLAT                              //
//==================================================================//
void ManageFlatState()
{
   // 1) Reconcilia pendentes: mantém 1 BuyStop e 1 SellStop; apaga órfãs/duplicadas
   //    (ex.: grid que sobrou depois do trailing fechar a cesta)
   ulong keepBuy = 0, keepSell = 0;
   for(int i = OrdersTotal() - 1; i >= 0; i--)
   {
      if(!ord.SelectByIndex(i)) continue;
      if(ord.Symbol() != _Symbol || ord.Magic() != InpMagic) continue;

      ENUM_ORDER_TYPE t = ord.OrderType();
      ulong tk = ord.Ticket();
      if(t == ORDER_TYPE_BUY_STOP && !InpOnlySell && keepBuy == 0)       keepBuy = tk;
      else if(t == ORDER_TYPE_SELL_STOP && !InpOnlyBuy && keepSell == 0) keepSell = tk;
      else trade.OrderDelete(tk);
   }

   // 2) Distância respeitando o stops level do servidor
   double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   long   stopsLvl = SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL);
   double dist     = MathMax((double)InpDistancePoints, (double)stopsLvl + 2.0) * g_point;
   double refresh  = MathMax(1.0, (double)InpPendingRefreshPts) * g_point;

   double buyPrice  = NormalizeDouble(ask + dist, g_digits);
   double sellPrice = NormalizeDouble(bid - dist, g_digits);

   if(!InpOnlySell)
   {
      if(keepBuy == 0)
      {
         if(TimeCurrent() >= g_nextTry) PlaceStop(true, buyPrice, InpLot, InpComment);
      }
      else if(ord.Select(keepBuy) && MathAbs(ord.PriceOpen() - buyPrice) >= refresh)
         ModifyPending(keepBuy, buyPrice, true);
   }
   if(!InpOnlyBuy)
   {
      if(keepSell == 0)
      {
         if(TimeCurrent() >= g_nextTry) PlaceStop(false, sellPrice, InpLot, InpComment);
      }
      else if(ord.Select(keepSell) && MathAbs(ord.PriceOpen() - sellPrice) >= refresh)
         ModifyPending(keepSell, sellPrice, false);
   }
}

//==================================================================//
//                         COM POSIÇÃO                               //
//==================================================================//
void ManageInPosition(bool allowNew)
{
   // Direção da cesta
   if(g_b.buys > 0 && g_b.sells == 0)      g_direction = 1;
   else if(g_b.sells > 0 && g_b.buys == 0) g_direction = -1;
   else
   {
      // As duas stops dispararam: mantém o lado da posição mais recente e fecha o oposto
      g_direction = g_b.lastIsBuy ? 1 : -1;
      Print("ShadowGrid: posições nos dois lados — fechando o lado oposto.");
      CloseSide(g_direction == 1 ? POSITION_TYPE_SELL : POSITION_TYPE_BUY);
      return;
   }

   // "Fecha a outra": remove pendentes do lado contrário
   DeletePendingByType(g_direction == 1 ? ORDER_TYPE_SELL_STOP : ORDER_TYPE_BUY_STOP);

   ApplyTrailingStop();
   PlaceForwardGrid(allowNew);
}

void PlaceForwardGrid(bool allowNew)
{
   bool buy = (g_direction == 1);
   ENUM_ORDER_TYPE type = buy ? ORDER_TYPE_BUY_STOP : ORDER_TYPE_SELL_STOP;
   g_nextGridPrice = 0.0;

   if(!allowNew || g_b.count >= InpMaxGridLevels)
   {
      DeletePendingByType(type);
      return;
   }
   if(!SpreadOK()) return;

   double ref = buy ? g_b.highestBuy : g_b.lowestSell;
   if(ref <= 0.0) return;

   double step   = InpGridStepPoints * g_point;
   double ask    = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   double bid    = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double minDst = (double)SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL) * g_point;

   double next = buy ? ref + step : ref - step;
   // Se o preço já passou do nível (gap), avança para o próximo nível válido em vez de travar o grid
   for(int k = 0; k < 100; k++)
   {
      if(buy  && next - ask >= minDst) break;
      if(!buy && bid - next >= minDst) break;
      next += buy ? step : -step;
   }
   next = NormalizeDouble(next, g_digits);
   g_nextGridPrice = next;

   if(TimeCurrent() < g_nextTry) return;
   EnsureGridPending(buy, next);
}

// Garante exatamente UMA pendente de grid no preço alvo
void EnsureGridPending(bool buy, double price)
{
   ENUM_ORDER_TYPE type = buy ? ORDER_TYPE_BUY_STOP : ORDER_TYPE_SELL_STOP;
   bool found = false;
   for(int i = OrdersTotal() - 1; i >= 0; i--)
   {
      if(!ord.SelectByIndex(i)) continue;
      if(ord.Symbol() != _Symbol || ord.Magic() != InpMagic) continue;
      if(ord.OrderType() != type) continue;

      if(!found && MathAbs(ord.PriceOpen() - price) < g_point * 2.0) found = true;
      else trade.OrderDelete(ord.Ticket());
   }
   if(!found) PlaceStop(buy, price, InpLot, InpComment + " Grid");
}

//==================================================================//
//                             TRAILING                              //
//==================================================================//
void ApplyTrailingStop()
{
   if(InpTrailingDistance <= 0) return;

   double stopsLvl = (double)SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL) * g_point;
   double freeze   = (double)SymbolInfoInteger(_Symbol, SYMBOL_TRADE_FREEZE_LEVEL) * g_point;
   double start    = InpTrailingStart * g_point;
   double dist     = MathMax(InpTrailingDistance * g_point, stopsLvl + 2.0 * g_point);
   double step     = MathMax(InpTrailingStep * g_point, g_point);

   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      if(!pos.SelectByIndex(i)) continue;
      if(pos.Symbol() != _Symbol || pos.Magic() != InpMagic) continue;

      double open = pos.PriceOpen();
      double curSL = pos.StopLoss();

      if(pos.PositionType() == POSITION_TYPE_BUY)
      {
         double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
         if(bid - open < start) continue;
         if(freeze > 0 && curSL > 0 && bid - curSL <= freeze) continue;
         double nSL = NormalizeDouble(bid - dist, g_digits);
         if(curSL == 0.0 || nSL - curSL >= step)
            if(!trade.PositionModify(pos.Ticket(), nSL, pos.TakeProfit()))
               Warn(StringFormat("ShadowGrid: trailing falhou #%I64u retcode=%u %s", pos.Ticket(),
                                 trade.ResultRetcode(), trade.ResultRetcodeDescription()));
      }
      else
      {
         double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
         if(open - ask < start) continue;
         if(freeze > 0 && curSL > 0 && curSL - ask <= freeze) continue;
         double nSL = NormalizeDouble(ask + dist, g_digits);
         if(curSL == 0.0 || curSL - nSL >= step)
            if(!trade.PositionModify(pos.Ticket(), nSL, pos.TakeProfit()))
               Warn(StringFormat("ShadowGrid: trailing falhou #%I64u retcode=%u %s", pos.Ticket(),
                                 trade.ResultRetcode(), trade.ResultRetcodeDescription()));
      }
   }
}

//==================================================================//
//                       ORDENS / AUXILIARES                         //
//==================================================================//
void Warn(string msg)
{
   static string   lastMsg = "";
   static datetime lastT   = 0;
   if(msg == lastMsg && TimeCurrent() - lastT < 60) return;
   lastMsg = msg; lastT = TimeCurrent();
   Print(msg);
}

void Issue(string shortTxt, string fullMsg, uint rc = 0)
{
   g_issue     = shortTxt;
   g_issueTime = TimeCurrent();
   g_issueRc   = rc;
   Warn(fullMsg);
}

// Registra mudança de estado uma única vez (não repete a cada tick)
void SetWhy(string w)
{
   if(w == g_why) return;
   g_why = w;
   if(w == "") Print("ShadowGrid: ordens liberadas — operando normalmente.");
   else        Print("ShadowGrid: ordens bloqueadas — " + w);
}

// Linha de diagnóstico a cada 60 s na aba Experts
void PrintDiag()
{
   static datetime last = 0;
   if(TimeCurrent() - last < 60) return;
   last = TimeCurrent();
   PrintFormat("[SG DIAG] posicoes=%d pendentes=%d travado=%d pausa=%s horario_ok=%s autotrading=%s spread=%d(max %d) dia=%.2f motivo='%s' aviso='%s'",
               g_b.count, CountPending(), (int)g_lock,
               (TimeCurrent() < g_lockUntil) ? "sim" : "nao",
               (!InpUseTimeFilter || IsTradingTime()) ? "sim" : "nao",
               TradingAllowed() ? "ok" : "BLOQUEADO",
               (int)SymbolInfoInteger(_Symbol, SYMBOL_SPREAD), InpMaxSpreadPts, DayNet(), g_why, g_issue);
}

string TradingBlockReason()
{
   if(!TerminalInfoInteger(TERMINAL_TRADE_ALLOWED)) return "AutoTrading desligado no terminal";
   if(!MQLInfoInteger(MQL_TRADE_ALLOWED))           return "EA sem permissão de Algo Trading (aba Comum)";
   if(!AccountInfoInteger(ACCOUNT_TRADE_ALLOWED))   return "conta sem permissão de trade";
   if(!AccountInfoInteger(ACCOUNT_TRADE_EXPERT))    return "corretora bloqueia EAs nesta conta";
   if(SymbolInfoInteger(_Symbol, SYMBOL_TRADE_MODE) != (long)SYMBOL_TRADE_MODE_FULL) return "símbolo com trade restrito";
   return "";
}

bool TradingAllowed() { return TradingBlockReason() == ""; }

// Motivo pelo qual NÃO se deve criar ordens no estado flat ("" = livre)
string FlatBlockReason(bool inHours)
{
   if(g_lock == LOCK_TARGET)         return "meta diária batida (parado até amanhã)";
   if(g_lock == LOCK_LOSS)           return "perda diária máxima (parado até amanhã)";
   if(TimeCurrent() < g_lockUntil)   return "pausa após perda da cesta";
   if(!inHours)                      return "fora do horário configurado";
   string tb = TradingBlockReason();
   if(tb != "")                      return tb;
   if(!SpreadOK())                   return "spread acima do máximo";
   return "";
}

bool SpreadOK()
{
   if(InpMaxSpreadPts <= 0) return true;
   return SymbolInfoInteger(_Symbol, SYMBOL_SPREAD) <= InpMaxSpreadPts;
}

bool IsTradingTime()
{
   MqlDateTime dt; TimeToStruct(TimeCurrent(), dt);
   if(InpStartHour <= InpEndHour) return (dt.hour >= InpStartHour && dt.hour < InpEndHour);
   return (dt.hour >= InpStartHour || dt.hour < InpEndHour);   // janela que vira a meia-noite
}

double NormalizeLots(double lots)
{
   double vmin  = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
   double vmax  = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
   double vstep = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
   if(vstep <= 0) vstep = 0.01;
   lots = MathFloor(lots / vstep + 1e-9) * vstep;
   if(lots < vmin) lots = vmin;
   if(lots > vmax) lots = vmax;
   return NormalizeDouble(lots, 2);
}

double HardStopFor(bool buy, double price)
{
   if(InpHardStopPoints <= 0) return 0.0;
   double lvl = (double)SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL);
   double d   = MathMax((double)InpHardStopPoints, lvl + 2.0) * g_point;
   return NormalizeDouble(buy ? price - d : price + d, g_digits);
}

ENUM_ORDER_TYPE_FILLING NextFill(ENUM_ORDER_TYPE_FILLING f)
{
   if(f == ORDER_FILLING_RETURN) return ORDER_FILLING_IOC;
   if(f == ORDER_FILLING_IOC)    return ORDER_FILLING_FOK;
   return ORDER_FILLING_RETURN;
}

bool PlaceStop(bool buy, double price, double lots, string cmt)
{
   string kind = buy ? "BuyStop" : "SellStop";
   lots = NormalizeLots(lots);
   double sl = HardStopFor(buy, price);

   // Margem: reduz o lote (se permitido) em vez de ficar sem abrir ordem
   ENUM_ORDER_TYPE mt = buy ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
   double need = 0.0, freeM = AccountInfoDouble(ACCOUNT_MARGIN_FREE);
   if(OrderCalcMargin(mt, _Symbol, lots, price, need) && need > freeM)
   {
      double vmin = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
      double l2   = (need > 0) ? lots * (freeM * 0.9) / need : 0.0;
      bool fixedIt = false;
      if(InpAutoReduceLot && l2 >= vmin)
      {
         l2 = NormalizeLots(l2);
         double need2 = 0.0;
         if(OrderCalcMargin(mt, _Symbol, l2, price, need2) && need2 <= freeM)
         {
            Warn(StringFormat("ShadowGrid: lote reduzido de %.2f para %.2f (margem livre %.2f, precisa %.2f)", lots, l2, freeM, need));
            lots = l2; fixedIt = true;
         }
      }
      if(!fixedIt)
      {
         Issue("Margem insuficiente", StringFormat("ShadowGrid: margem insuficiente para %s %.2f lote (precisa %.2f, livre %.2f)",
                                                   kind, lots, need, freeM));
         g_nextTry = TimeCurrent() + 5;
         return false;
      }
   }

   // Envio com fallback automático de preenchimento (10030) e validade (10022)
   bool ok = false;
   for(int attempt = 0; attempt < 4 && !ok; attempt++)
   {
      trade.SetTypeFilling(g_fill);
      ok = buy ? trade.BuyStop(lots, price, _Symbol, sl, 0, g_otime, 0, cmt)
               : trade.SellStop(lots, price, _Symbol, sl, 0, g_otime, 0, cmt);
      if(ok) break;

      uint rc = trade.ResultRetcode();
      if(rc == TRADE_RETCODE_INVALID_FILL)
      {
         g_fill = NextFill(g_fill);
         continue;
      }
      if(rc == TRADE_RETCODE_INVALID_EXPIRATION && g_otime == ORDER_TIME_GTC)
      {
         g_otime = ORDER_TIME_DAY;
         continue;
      }
      break;
   }

   if(ok)
   {
      g_issue = ""; g_issueRc = 0; g_fails = 0;
      PrintFormat("ShadowGrid: %s criada @ %s lote=%.2f", kind, DoubleToString(price, g_digits), lots);
      return true;
   }

   uint rc = trade.ResultRetcode();
   string desc = trade.ResultRetcodeDescription();
   g_fails++;
   int wait = 3 << (int)MathMin(g_fails - 1, 4);              // 3, 6, 12, 24, 48 s
   if(rc == TRADE_RETCODE_MARKET_CLOSED || rc == TRADE_RETCODE_TRADE_DISABLED ||
      rc == TRADE_RETCODE_CLIENT_DISABLES_AT || rc == TRADE_RETCODE_SERVER_DISABLES_AT)
      wait = 60;                                              // rollover / mercado fechado: não insistir a cada 3 s
   if(wait > 60) wait = 60;

   string shortTxt = (rc == TRADE_RETCODE_MARKET_CLOSED) ? "Mercado fechado"
                     : StringSubstr(StringFormat("%u %s", rc, desc), 0, 30);
   Issue(shortTxt,
         StringFormat("ShadowGrid: falha ao criar %s retcode=%u %s | nova tentativa em %ds", kind, rc, desc, wait), rc);
   g_nextTry = TimeCurrent() + wait;
   return false;
}

bool ModifyPending(ulong ticket, double price, bool buy)
{
   trade.SetTypeFilling(g_fill);
   bool ok = trade.OrderModify(ticket, price, HardStopFor(buy, price), 0, g_otime, 0);
   if(!ok)
   {
      Issue(StringSubstr(StringFormat("%u %s", trade.ResultRetcode(), trade.ResultRetcodeDescription()), 0, 30),
            StringFormat("ShadowGrid: falha ao reposicionar pendente #%I64u retcode=%u %s", ticket,
                         trade.ResultRetcode(), trade.ResultRetcodeDescription()));
      g_nextTry = TimeCurrent() + 2;
   }
   return ok;
}

void CloseAllPositions()
{
   trade.SetTypeFillingBySymbol(_Symbol);
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      if(!pos.SelectByIndex(i)) continue;
      if(pos.Symbol() != _Symbol || pos.Magic() != InpMagic) continue;
      ulong tk = pos.Ticket();
      if(!trade.PositionClose(tk))
         Warn(StringFormat("ShadowGrid: falha ao fechar #%I64u retcode=%u %s", tk,
                           trade.ResultRetcode(), trade.ResultRetcodeDescription()));
   }
}

void CloseSide(ENUM_POSITION_TYPE type)
{
   trade.SetTypeFillingBySymbol(_Symbol);
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      if(!pos.SelectByIndex(i)) continue;
      if(pos.Symbol() != _Symbol || pos.Magic() != InpMagic) continue;
      if(pos.PositionType() != type) continue;
      trade.PositionClose(pos.Ticket());
   }
}

void CancelAllPending()
{
   for(int i = OrdersTotal() - 1; i >= 0; i--)
   {
      if(!ord.SelectByIndex(i)) continue;
      if(ord.Symbol() != _Symbol || ord.Magic() != InpMagic) continue;
      trade.OrderDelete(ord.Ticket());
   }
}

void DeletePendingByType(ENUM_ORDER_TYPE type)
{
   for(int i = OrdersTotal() - 1; i >= 0; i--)
   {
      if(!ord.SelectByIndex(i)) continue;
      if(ord.Symbol() != _Symbol || ord.Magic() != InpMagic) continue;
      if(ord.OrderType() == type) trade.OrderDelete(ord.Ticket());
   }
}

//==================================================================//
//                   PAINEL — PRIMITIVAS (DESIGN SYSTEM)             //
//==================================================================//
int    S(int v) { return (int)MathRound(v * g_scale); }
int    F(int v) { return (int)MathMax(6, MathRound(v * g_scale)); }
string N(string id) { return PFX + id; }

color Mix(color a, color b, double t)
{
   int ia = (int)a, ib = (int)b;
   int r = (int)((ia & 0xFF)         + (((ib & 0xFF)         - (ia & 0xFF))         * t));
   int g = (int)(((ia >> 8) & 0xFF)  + ((((ib >> 8) & 0xFF)  - ((ia >> 8) & 0xFF))  * t));
   int bl= (int)(((ia >> 16) & 0xFF) + ((((ib >> 16) & 0xFF) - ((ia >> 16) & 0xFF)) * t));
   return (color)(r | (g << 8) | (bl << 16));
}

string Money(double v)
{
   return ((v >= 0) ? "+$" : "-$") + DoubleToString(MathAbs(v), 2);
}

color SignColor(double v)
{
   if(v > 0.004)  return C_UP;
   if(v < -0.004) return C_DOWN;
   return C_MUTED;
}

void Reg(string name, bool body)
{
   if(!body) return;
   ArrayResize(g_body, g_bodyCount + 1);
   g_body[g_bodyCount++] = name;
}

void UiRect(string id, int x, int y, int w, int h, color bg, color border, bool body = true)
{
   string n = N(id);
   if(ObjectFind(0, n) < 0) ObjectCreate(0, n, OBJ_RECTANGLE_LABEL, 0, 0, 0);
   ObjectSetInteger(0, n, OBJPROP_CORNER, CORNER_LEFT_UPPER);
   ObjectSetInteger(0, n, OBJPROP_XDISTANCE, x);
   ObjectSetInteger(0, n, OBJPROP_YDISTANCE, y);
   ObjectSetInteger(0, n, OBJPROP_XSIZE, w);
   ObjectSetInteger(0, n, OBJPROP_YSIZE, h);
   ObjectSetInteger(0, n, OBJPROP_BGCOLOR, bg);
   ObjectSetInteger(0, n, OBJPROP_COLOR, border);
   ObjectSetInteger(0, n, OBJPROP_BORDER_TYPE, BORDER_FLAT);
   ObjectSetInteger(0, n, OBJPROP_BACK, false);
   ObjectSetInteger(0, n, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, n, OBJPROP_HIDDEN, true);
   Reg(n, body);
}

void UiLabel(string id, string text, int x, int y, int size, color clr, string font,
             ENUM_ANCHOR_POINT anchor, bool body = true)
{
   string n = N(id);
   if(ObjectFind(0, n) < 0) ObjectCreate(0, n, OBJ_LABEL, 0, 0, 0);
   ObjectSetInteger(0, n, OBJPROP_CORNER, CORNER_LEFT_UPPER);
   ObjectSetInteger(0, n, OBJPROP_ANCHOR, anchor);
   ObjectSetInteger(0, n, OBJPROP_XDISTANCE, x);
   ObjectSetInteger(0, n, OBJPROP_YDISTANCE, y);
   ObjectSetString(0, n, OBJPROP_TEXT, text);
   ObjectSetString(0, n, OBJPROP_FONT, font);
   ObjectSetInteger(0, n, OBJPROP_FONTSIZE, size);
   ObjectSetInteger(0, n, OBJPROP_COLOR, clr);
   ObjectSetInteger(0, n, OBJPROP_BACK, false);
   ObjectSetInteger(0, n, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, n, OBJPROP_HIDDEN, true);
   Reg(n, body);
}

void UiButton(string id, string text, int x, int y, int w, int h)
{
   string n = N(id);
   if(ObjectFind(0, n) < 0) ObjectCreate(0, n, OBJ_BUTTON, 0, 0, 0);
   ObjectSetInteger(0, n, OBJPROP_CORNER, CORNER_LEFT_UPPER);
   ObjectSetInteger(0, n, OBJPROP_XDISTANCE, x);
   ObjectSetInteger(0, n, OBJPROP_YDISTANCE, y);
   ObjectSetInteger(0, n, OBJPROP_XSIZE, w);
   ObjectSetInteger(0, n, OBJPROP_YSIZE, h);
   ObjectSetString(0, n, OBJPROP_TEXT, text);
   ObjectSetString(0, n, OBJPROP_FONT, FONT_UI_B);
   ObjectSetInteger(0, n, OBJPROP_FONTSIZE, F(10));
   ObjectSetInteger(0, n, OBJPROP_COLOR, C_TXT);
   ObjectSetInteger(0, n, OBJPROP_BGCOLOR, C_ELEV);
   ObjectSetInteger(0, n, OBJPROP_BORDER_COLOR, C_BORDER);
   ObjectSetInteger(0, n, OBJPROP_STATE, false);
   ObjectSetInteger(0, n, OBJPROP_HIDDEN, true);
}

// Setters que só escrevem se mudou (sem flicker, sem custo à toa)
void SetText(string id, string t, color c = clrNONE)
{
   string n = N(id);
   if(ObjectGetString(0, n, OBJPROP_TEXT) != t) ObjectSetString(0, n, OBJPROP_TEXT, t);
   if(c != clrNONE && (color)ObjectGetInteger(0, n, OBJPROP_COLOR) != c)
      ObjectSetInteger(0, n, OBJPROP_COLOR, c);
}

void SetBg(string id, color c)
{
   string n = N(id);
   if((color)ObjectGetInteger(0, n, OBJPROP_BGCOLOR) != c)
   {
      ObjectSetInteger(0, n, OBJPROP_BGCOLOR, c);
      ObjectSetInteger(0, n, OBJPROP_COLOR, c);
   }
}

void SetBar(string id, int fullW, double pct, color fill, color track)
{
   pct = MathMax(0.0, MathMin(100.0, pct));
   int w = (int)MathRound(fullW * pct / 100.0);
   string n = N(id);
   if(w <= 0) { w = 1; fill = track; }
   if(ObjectGetInteger(0, n, OBJPROP_XSIZE) != w) ObjectSetInteger(0, n, OBJPROP_XSIZE, w);
   if((color)ObjectGetInteger(0, n, OBJPROP_BGCOLOR) != fill)
   {
      ObjectSetInteger(0, n, OBJPROP_BGCOLOR, fill);
      ObjectSetInteger(0, n, OBJPROP_COLOR, fill);
   }
}

// Legenda de seção: texto pequeno + fio horizontal
void UiSection(string id, string text, int x, int y, int w, int textW)
{
   UiLabel(id, text, x, y, F(7), C_MUTED, FONT_UI_B, ANCHOR_LEFT_UPPER);
   UiRect(id + "_l", x + textW, y + S(5), w - textW, 1, C_BORDER, C_BORDER);
}

void UiKpi(string id, string caption, int x, int y, int w, int h)
{
   UiRect(id, x, y, w, h, C_CARD, C_BORDER);
   UiLabel(id + "c", caption, x + S(10), y + S(9), F(7), C_MUTED, FONT_UI_B, ANCHOR_LEFT_UPPER);
   UiLabel(id + "v", "--", x + S(10), y + S(24), F(11), C_TXT, FONT_MONO, ANCHOR_LEFT_UPPER);
   UiRect(id + "a", x + 1, y + h - S(3), w - 2, S(2), C_BORDER, C_BORDER);
}

void UiRow(string id, string caption, int x, int y, int xr)
{
   UiLabel(id + "c", caption, x, y, F(8), C_MUTED, FONT_UI, ANCHOR_LEFT_UPPER);
   UiLabel(id + "v", "--", xr, y, F(8), C_TXT, FONT_MONO, ANCHOR_RIGHT_UPPER);
}

void UiMeter(string id, string caption, int x, int y, int xr, int barW)
{
   UiLabel(id + "c", caption, x, y, F(8), C_MUTED, FONT_UI, ANCHOR_LEFT_UPPER);
   UiLabel(id + "v", "--", xr, y, F(8), C_TXT, FONT_MONO, ANCHOR_RIGHT_UPPER);
   UiRect(id + "t", x, y + S(19), barW, S(4), C_ELEV, C_ELEV);
   UiRect(id + "b", x, y + S(19), 1, S(4), C_ELEV, C_ELEV);
}

//==================================================================//
//                      PAINEL — CONSTRUÇÃO                          //
//==================================================================//
int g_barW = 0;

void BuildPanel()
{
   g_bodyCount = 0;
   ArrayResize(g_body, 0);

   int X = InpPanelX, Y = InpPanelY;
   int W = S(PANEL_W);
   int P = S(16), G = S(8);
   int inner = W - 2 * P;

   // Casca + cabeçalho
   UiRect("bg", X, Y, W, S(PANEL_H), C_BG, C_BORDER, false);
   UiRect("hd", X + 1, Y + 1, W - 2, S(PANEL_H_MIN) - 1, C_CARD, C_CARD, false);
   UiRect("ac", X + 1, Y + 1, W - 2, S(2), C_ACCENT, C_ACCENT, false);

   UiLabel("t1", "ShadowGrid", X + P, Y + S(11), F(12), C_TXT, FONT_UI_B, ANCHOR_LEFT_UPPER, false);
   UiLabel("t2", StringFormat("%s  ·  %s  ·  #%d  ·  v%s", _Symbol,
                              StringSubstr(EnumToString((ENUM_TIMEFRAMES)Period()), 7), InpMagic, EA_VERSION),
           X + P, Y + S(30), F(7), C_MUTED, FONT_UI, ANCHOR_LEFT_UPPER, false);

   int bs = S(22);
   int bx = X + W - P - bs, by = Y + S(15);
   UiButton("btn", g_collapsed ? "+" : "–", bx, by, bs, bs);

   int pw = S(112);
   int px = bx - G - pw;
   UiRect("pill", px, by, pw, bs, Mix(C_CARD, C_ACCENT, 0.2), Mix(C_CARD, C_ACCENT, 0.2), false);
   UiLabel("pillt", "--", px + pw / 2, by + bs / 2, F(8), C_ACCENT, FONT_UI_B, ANCHOR_CENTER, false);

   // KPIs
   int kw = (inner - 2 * G) / 3;
   int ky = Y + S(64), kh = S(54);
   UiKpi("k0", "P/L CESTA", X + P,                 ky, kw, kh);
   UiKpi("k1", "P/L DIA",   X + P + (kw + G),      ky, kw, kh);
   UiKpi("k2", "SPREAD",    X + P + 2 * (kw + G),  ky, kw, kh);

   // Cesta
   UiSection("s1", "CESTA", X + P, Y + S(132), inner, S(42));
   int cy = Y + S(150), ch = S(112);
   UiRect("bc", X + P, cy, inner, ch, C_CARD, C_BORDER);
   int rx = X + P + S(12), rr = X + P + inner - S(12);
   for(int i = 0; i < 5; i++)
   {
      string ids[5] = {"r0", "r1", "r2", "r3", "r4"};
      string cap[5] = {"Direção", "Posições", "Lotes abertos", "Preço médio", "Pendentes"};
      UiRow(ids[i], cap[i], rx, cy + S(10) + i * S(20), rr);
   }

   // Metas e risco
   UiSection("s2", "METAS E RISCO", X + P, Y + S(274), inner, S(86));
   int my = Y + S(292), mh = S(124);
   UiRect("mc", X + P, my, inner, mh, C_CARD, C_BORDER);
   g_barW = inner - 2 * S(12);
   UiMeter("m0", "Meta diária",    rx, my + S(10),           rr, g_barW);
   UiMeter("m1", "Perda da cesta", rx, my + S(10) + S(38),   rr, g_barW);
   UiMeter("m2", "Níveis do grid", rx, my + S(10) + 2*S(38), rr, g_barW);

   // Rodapé
   int fy = Y + S(428);
   UiRect("fl", X + P, fy - S(6), inner, 1, C_BORDER, C_BORDER);
   UiLabel("f1l", "--", X + P, fy,        F(8), C_MUTED, FONT_UI,   ANCHOR_LEFT_UPPER);
   UiLabel("f1r", "--", X + P + inner, fy, F(8), C_TXT,  FONT_MONO, ANCHOR_RIGHT_UPPER);
   UiLabel("f2l", "--", X + P, fy + S(18),        F(8), C_MUTED, FONT_UI,   ANCHOR_LEFT_UPPER);
   UiLabel("f2r", "--", X + P + inner, fy + S(18), F(8), C_MUTED, FONT_MONO, ANCHOR_RIGHT_UPPER);
   UiLabel("f3l", "Aviso", X + P, fy + S(36), F(8), C_MUTED, FONT_UI, ANCHOR_LEFT_UPPER);
   UiLabel("f3r", "nenhum", X + P + inner, fy + S(36), F(8), C_MUTED, FONT_MONO, ANCHOR_RIGHT_UPPER);

   ApplyCollapse();
}

void ApplyCollapse()
{
   long tf = g_collapsed ? (long)OBJ_NO_PERIODS : (long)OBJ_ALL_PERIODS;
   for(int i = 0; i < g_bodyCount; i++)
      ObjectSetInteger(0, g_body[i], OBJPROP_TIMEFRAMES, tf);
   ObjectSetInteger(0, N("bg"), OBJPROP_YSIZE, g_collapsed ? S(PANEL_H_MIN) + 1 : S(PANEL_H));
   SetText("btn", g_collapsed ? "+" : "–");
   ChartRedraw(0);
}

//==================================================================//
//                      PAINEL — ATUALIZAÇÃO                         //
//==================================================================//
void GetStatus(string &txt, color &clr)
{
   if(!TerminalInfoInteger(TERMINAL_TRADE_ALLOWED) || !MQLInfoInteger(MQL_TRADE_ALLOWED))
      { txt = "SEM AUTOTRADING"; clr = C_DOWN; return; }
   if(g_lock == LOCK_TARGET)            { txt = "META BATIDA";   clr = C_UP;   return; }
   if(g_lock == LOCK_LOSS)              { txt = "LIMITE DO DIA"; clr = C_DOWN; return; }
   if(TimeCurrent() < g_lockUntil)      { txt = "EM PAUSA";      clr = C_WARN; return; }
   if(g_b.count > 0)
   {
      if(g_direction >= 0 && g_b.buys > 0 && g_b.sells == 0) { txt = "COMPRADO"; clr = C_UP;   return; }
      if(g_b.sells > 0 && g_b.buys == 0)                     { txt = "VENDIDO";  clr = C_DOWN; return; }
      txt = "EM POSIÇÃO"; clr = C_ACCENT; return;
   }
   if(InpUseTimeFilter && !IsTradingTime()) { txt = "FORA DO HORÁRIO"; clr = C_WARN; return; }
   if(g_issueRc == TRADE_RETCODE_MARKET_CLOSED && TimeCurrent() - g_issueTime < 120 && CountPending() == 0)
      { txt = "MERCADO FECHADO"; clr = C_WARN; return; }
   if(g_issue != "" && TimeCurrent() - g_issueTime < 30 && CountPending() == 0)
      { txt = "ERRO NA ORDEM"; clr = C_DOWN; return; }
   if(!SpreadOK())                          { txt = "SPREAD ALTO";     clr = C_WARN; return; }
   txt = "AGUARDANDO"; clr = C_ACCENT;
}

void UpdatePanel()
{
   if(!InpShowPanel) return;

   string st; color sc;
   GetStatus(st, sc);
   SetBg("pill", Mix(C_CARD, sc, 0.2));
   SetText("pillt", st, sc);

   if(g_collapsed) { ChartRedraw(0); return; }

   double dayNet = DayNet();
   long   spr    = SymbolInfoInteger(_Symbol, SYMBOL_SPREAD);
   bool   sprBad = (InpMaxSpreadPts > 0 && spr > InpMaxSpreadPts);

   // KPIs
   color c0 = (g_b.count > 0) ? SignColor(g_b.floating) : C_MUTED;
   SetText("k0v", (g_b.count > 0) ? Money(g_b.floating) : "--", (g_b.count > 0) ? c0 : C_MUTED);
   SetBg("k0a", (g_b.count > 0) ? c0 : C_BORDER);

   color c1 = SignColor(dayNet);
   SetText("k1v", Money(dayNet), c1);
   SetBg("k1a", (MathAbs(dayNet) > 0.004) ? c1 : C_BORDER);

   SetText("k2v", StringFormat("%dp", (int)spr), sprBad ? C_DOWN : C_TXT);
   SetBg("k2a", sprBad ? C_DOWN : C_BORDER);

   // Cesta
   if(g_b.count > 0 && g_b.buys > 0 && g_b.sells == 0)      SetText("r0v", "COMPRA", C_UP);
   else if(g_b.count > 0 && g_b.sells > 0 && g_b.buys == 0) SetText("r0v", "VENDA", C_DOWN);
   else if(g_b.count > 0)                                   SetText("r0v", "MISTA", C_WARN);
   else                                                     SetText("r0v", "FLAT", C_MUTED);

   SetText("r1v", StringFormat("%d / %d", g_b.count, InpMaxGridLevels), (g_b.count > 0) ? C_TXT : C_MUTED);
   SetText("r2v", (g_b.count > 0) ? DoubleToString(g_b.lots, 2) : "--", (g_b.count > 0) ? C_TXT : C_MUTED);
   SetText("r3v", (g_b.count > 0) ? DoubleToString(g_b.avgPrice, g_digits) : "--", (g_b.count > 0) ? C_TXT : C_MUTED);
   int np = CountPending();
   SetText("r4v", IntegerToString(np), (np > 0) ? C_TXT : C_MUTED);

   // Metas e risco
   if(InpDailyTargetUSD > 0)
   {
      double pct = dayNet / InpDailyTargetUSD * 100.0;
      SetText("m0v", StringFormat("%s / $%.2f", Money(dayNet), InpDailyTargetUSD), C_TXT);
      SetBar("m0b", g_barW, pct, (pct >= 100.0) ? C_UP : C_ACCENT, C_ELEV);
   }
   else { SetText("m0v", "desligada", C_MUTED); SetBar("m0b", g_barW, 0, C_ACCENT, C_ELEV); }

   if(InpMaxLossUSD > 0)
   {
      double used = (g_b.floating < 0) ? -g_b.floating : 0.0;
      double pct  = used / InpMaxLossUSD * 100.0;
      color  rc   = (pct < 50.0) ? C_UP : ((pct < 80.0) ? C_WARN : C_DOWN);
      SetText("m1v", StringFormat("$%.2f / $%.2f", used, InpMaxLossUSD), (pct < 50.0) ? C_TXT : rc);
      SetBar("m1b", g_barW, pct, rc, C_ELEV);
   }
   else { SetText("m1v", "desligada", C_MUTED); SetBar("m1b", g_barW, 0, C_UP, C_ELEV); }

   double gp = (double)g_b.count / (double)InpMaxGridLevels * 100.0;
   color  gc = (gp < 70.0) ? C_ACCENT : ((gp < 100.0) ? C_WARN : C_DOWN);
   SetText("m2v", StringFormat("%d / %d", g_b.count, InpMaxGridLevels), C_TXT);
   SetBar("m2b", g_barW, gp, gc, C_ELEV);

   // Rodapé
   double wr = (g_dayTrades > 0) ? (double)g_dayWins / g_dayTrades * 100.0 : 0.0;
   SetText("f1l", (g_dayTrades > 0)
                  ? StringFormat("Hoje  %d  ·  %dV %dP  ·  %.0f%%", g_dayTrades, g_dayWins, g_dayLosses, wr)
                  : "Hoje  sem operações fechadas", C_MUTED);
   SetText("f1r", StringFormat("Eq $%.2f", AccountInfoDouble(ACCOUNT_EQUITY)), C_TXT);
   double ml = AccountInfoDouble(ACCOUNT_MARGIN_LEVEL);
   SetText("f2l", (ml > 0) ? StringFormat("Margem  %.0f%%", ml) : "Margem  --", C_MUTED);
   SetText("f2r", TimeToString(TimeCurrent(), TIME_SECONDS) + " srv", C_MUTED);
   if(g_issue != "" && TimeCurrent() - g_issueTime < 300)      SetText("f3r", g_issue, C_WARN);
   else if(g_why != "" && g_why != "#init")                    SetText("f3r", StringSubstr(g_why, 0, 30), C_WARN);
   else                                                        SetText("f3r", "nenhum", C_MUTED);

   ChartRedraw(0);
}

//==================================================================//
//                    LINHAS NO GRÁFICO                              //
//==================================================================//
void DrawLine(string id, double price, color c, ENUM_LINE_STYLE style)
{
   string n = N(id);
   if(price <= 0.0)
   {
      if(ObjectFind(0, n) >= 0) ObjectDelete(0, n);
      return;
   }
   if(ObjectFind(0, n) < 0)
   {
      ObjectCreate(0, n, OBJ_HLINE, 0, 0, price);
      ObjectSetInteger(0, n, OBJPROP_COLOR, c);
      ObjectSetInteger(0, n, OBJPROP_STYLE, style);
      ObjectSetInteger(0, n, OBJPROP_WIDTH, 1);
      ObjectSetInteger(0, n, OBJPROP_BACK, true);
      ObjectSetInteger(0, n, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, n, OBJPROP_HIDDEN, true);
   }
   if(MathAbs(ObjectGetDouble(0, n, OBJPROP_PRICE) - price) > g_point * 0.5)
      ObjectSetDouble(0, n, OBJPROP_PRICE, price);
}

void DrawLines()
{
   DrawLine("ln_avg",  (g_b.count > 0) ? g_b.avgPrice : 0.0, C_ACCENT, STYLE_DOT);
   DrawLine("ln_next", (g_b.count > 0) ? g_nextGridPrice : 0.0, C_MUTED, STYLE_DASH);
}
//+------------------------------------------------------------------+