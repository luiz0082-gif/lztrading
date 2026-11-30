//+------------------------------------------------------------------+
//| StraddleImpulseTest_XAUUSD_M1_v0.2.mq5                           |
//|                                                                    |
//| NOME CANONICO : StraddleImpulseTest_XAUUSD_M1                     |
//| VERSAO        : v0.1  (build de pesquisa / teste, NAO producao)    |
//|                                                                    |
//| PROPOSITO                                                          |
//| Reconstrucao da logica observada em um EA de terceiros ("GOLD      |
//| HAMMER HFT EA v1.10", divulgado em video promocional de TikTok),   |
//| feita por engenharia reversa a partir do painel visivel no video:  |
//| straddle de ordens pendentes (Buy Stop + Sell Stop) ao redor do    |
//| preco, com um "motor de impulso" (Move/Speed/Strength) e trailing  |
//| stop. NAO e copia de codigo (nenhum codigo-fonte foi visto) -- e   |
//| uma reimplementacao de hipotese, para fins de TESTE E AUDITORIA.   |
//|                                                                    |
//| O QUE ESTE EA NAO E                                                 |
//| - Nao e uma estrategia validada. R:R nominal de 1:22 com SL curto  |
//|   em ativo volatil (XAUUSD) e bandeira de alerta, nao garantia de  |
//|   edge. Ver bloco de avisos no final do arquivo.                   |
//| - Nao tem filtro de regime (range x tendencia), nao tem filtro de  |
//|   noticia, nao tem position sizing por risco de conta. Isso foi    |
//|   deixado de fora de proposito para voce poder isolar a logica     |
//|   "crua" do straddle+impulso antes de empilhar filtros.            |
//|                                                                    |
//| v0.1.1 (09/11/2026): ChartIndicatorsDeleteAll nao existe em MQL5 (erro de
//|   compilacao do v0.1) e correcoes de tester, sem mexer na estrategia:
//|   tempo do impulso por time_msc do tick (GetTickCount e relogio real no
//|   tester), RecalcDailyPL no maximo a cada 5 s (HistorySelect a cada tick
//|   trava backtests longos), timer de 60 s no tester, painel desligado
//|   no tester sem visual.
//|
//| v0.2 (09/11/2026): controle de CUSTO. O v0.1.1 fez 93 mil operacoes em 7  |
//|   meses (resultado de preco +US$ 22,5 mil, comissao -US$ 65 mil, liquido  |
//|   -US$ 42,6 mil). Novos inputs, todos DESLIGADOS por padrao (0): filtro de|
//|   movimento minimo (InpMinMovePts), pausa entre straddles (InpCooldownSec)|
//|   e maximo de straddles por dia (InpMaxStraddlesDay).                     |
//|                                                                            |
//| O QUE FOI TESTADO: NADA AINDA. Este arquivo nao foi compilado nem  |
//| rodado no Strategy Tester. Compile e rode antes de confiar em      |
//| qualquer resultado.                                                |
//+------------------------------------------------------------------+
#property copyright "Luiz Zanon - build de pesquisa"
#property version   "0.10"
#property strict

#include <Trade/Trade.mqh>

//================================ INPUTS =============================

input group "=== Identificacao ==="
input long   InpMagic              = 991001;     // Magic number

input group "=== Signal Engine (Impulse) ==="
input int    InpImpulseSamples     = 20;         // Amostras na janela de impulso
input int    InpImpulseWindowMs    = 100;        // Janela de tempo (ms) de referencia
input double InpMinMovePts        = 0;          // Movimento minimo (pts) na janela de amostras para armar o straddle (0 = desligado)
input double InpMaxMovePts        = 0;          // Movimento MAXIMO (pts) na janela: so arma em mercado quieto/compressao (0 = desligado)
input double InpRegimeMinATRH1     = 0;          // Regime: ATR(14) do H1 (barras fechadas) minimo em PRECO, ex.: 34 = US$ 34 (0 = desligado). Ideia vista em repositorio publico (Nyao Straddle)
input double InpVolMinRatio        = 0;          // Regime: ATR(7) do M1 / media das ultimas 288 barras minimo, ex.: 2.0 (0 = desligado)
input double InpStrengthThreshold  = 0.0;        // Limiar minimo de forca p/ permitir straddle (0 = sem filtro, igual ao video)

input group "=== Execution Engine (Straddle) ==="
input int    InpStraddleDistPts    = 150;        // Distancia das ordens pendentes ao preco (pontos) -- NAO estava visivel no video, AJUSTAR
input double InpFixedLot           = 0.10;       // Lote fixo -- reduzido de proposito vs. o 1.00 do video; aumente so apos validar expectancia
input int    InpExpirationMin      = 15;
input int    InpCooldownSec        = 0;          // Pausa minima (s) apos armar ou fechar uma operacao (0 = desligado)
input int    InpMaxStraddlesDay    = 0;
input bool   InpFadeMode           = false;      // false = breakout (Buy Stop acima / Sell Stop abaixo); true = FADE (Sell Limit acima / Buy Limit abaixo): entra CONTRA o movimento (hipotese de inversao)          // Maximo de straddles armados por dia (0 = sem limite)         // Expiracao das ordens pendentes (min) se nao forem atingidas

input group "=== Risk Engine ==="
input int    InpSL_Pts             = 90;         // Stop Loss (pontos)
input int    InpTP_Pts             = 2000;       // Take Profit (pontos)
input double InpMaxSpreadPts       = 50;         // Spread maximo aceito p/ armar straddle (pontos)

input group "=== Position Management (Trailing) ==="
input bool   InpTrailEnabled       = true;
input int    InpTrailStartPts      = 60;         // Lucro minimo p/ ativar trailing
input int    InpTrailDistPts       = 40;         // Distancia do trailing
input int    InpTrailStepPts       = 5;          // Passo minimo p/ mover o SL
input bool   InpBreakEvenEnabled   = false;       // BE estava OFF no video; deixe assim so apos medir impacto de liga-lo

input group "=== Protection Layer ==="
input bool   InpUseSessionFilter   = true;
input int    InpSessionStartHour   = 7;          // Hora servidor - inicio (ajuste ao horario do seu broker)
input int    InpSessionEndHour     = 20;         // Hora servidor - fim
input double InpDailyLossLimitUSD  = 0;          // 0 = desabilitado. Pare de operar se perda do dia exceder isso.
input double InpDailyProfitTarget  = 0;          // 0 = desabilitado. Pare de operar se meta do dia for batida (igual ao "Target" do video).

input group "=== Interface ==="
input bool   InpShowPanel          = true;

//================================ GLOBAIS =============================

CTrade trade;

struct ImpulseSample { double price; long time_ms; };
ImpulseSample g_buf[];
int    g_buf_head = 0;
bool   g_buf_full  = false;

double g_impulse_move_pts  = 0;
double g_impulse_speed     = 0;
double g_impulse_strength  = 0;

datetime g_current_day     = 0;
datetime g_last_activity   = 0;   // ultimo straddle armado ou posicao fechada
int      g_straddles_today = 0;
double   g_daily_pl        = 0;
bool     g_daily_halt      = false;

datetime g_last_panel_draw = 0;
string   g_prefix          = "SIT_"; // prefixo de objetos do painel

//================================ UTIL =================================

double PointsToPrice(int pts)
  {
   return pts * _Point;
  }

bool IsWithinSession()
  {
   if(!InpUseSessionFilter) return true;
   MqlDateTime dt;
   TimeToStruct(TimeTradeServer(), dt);
   if(InpSessionStartHour <= InpSessionEndHour)
      return (dt.hour >= InpSessionStartHour && dt.hour < InpSessionEndHour);
   // sessao que cruza meia-noite
   return (dt.hour >= InpSessionStartHour || dt.hour < InpSessionEndHour);
  }

void ResetDailyStateIfNewDay()
  {
   MqlDateTime dt;
   TimeToStruct(TimeTradeServer(), dt);
   dt.hour = 0; dt.min = 0; dt.sec = 0;
   datetime day_start = StructToTime(dt);
   if(day_start != g_current_day)
     {
      g_current_day = day_start;
      g_daily_pl    = 0;
      g_daily_halt  = false;
      g_straddles_today = 0;
      Print("[SIT] Novo dia de sessao -- contadores diarios resetados.");
     }
  }

void RecalcDailyPL()
  {
   static datetime last_calc = 0;
   if(last_calc != 0 && TimeCurrent() - last_calc < 5) return;   // HistorySelect a cada tick trava backtests longos
   last_calc = TimeCurrent();
   double pl = 0;
   datetime from = g_current_day;
   if(HistorySelect(from, TimeCurrent()))
     {
      int total = HistoryDealsTotal();
      for(int i = 0; i < total; i++)
        {
         ulong ticket = HistoryDealGetTicket(i);
         if(HistoryDealGetInteger(ticket, DEAL_MAGIC) != InpMagic) continue;
         pl += HistoryDealGetDouble(ticket, DEAL_PROFIT)
             + HistoryDealGetDouble(ticket, DEAL_SWAP)
             + HistoryDealGetDouble(ticket, DEAL_COMMISSION);
        }
     }
   g_daily_pl = pl;

   if(InpDailyLossLimitUSD > 0 && g_daily_pl <= -MathAbs(InpDailyLossLimitUSD))
     {
      if(!g_daily_halt) Print("[SIT] Limite de perda diaria atingido (", g_daily_pl, "). Pausando novas entradas ate o proximo dia.");
      g_daily_halt = true;
     }
   if(InpDailyProfitTarget > 0 && g_daily_pl >= InpDailyProfitTarget)
     {
      if(!g_daily_halt) Print("[SIT] Meta diaria atingida (", g_daily_pl, "). Pausando novas entradas ate o proximo dia.");
      g_daily_halt = true;
     }
  }

//========================= SIGNAL ENGINE (IMPULSE) =====================

void PushImpulseSample()
  {
   int n = InpImpulseSamples;
   if(ArraySize(g_buf) != n) ArrayResize(g_buf, n);

   MqlTick tk;
   if(!SymbolInfoTick(_Symbol, tk)) return;
   g_buf[g_buf_head].price   = (tk.last > 0) ? tk.last : (tk.bid + tk.ask) / 2.0;
   g_buf[g_buf_head].time_ms = (tk.time_msc > 0) ? tk.time_msc : (long)tk.time * 1000;   // tempo do TICK (no tester GetTickCount e o relogio real)

   g_buf_head = (g_buf_head + 1) % n;
   if(g_buf_head == 0) g_buf_full = true;
  }

// Calcula move/speed/strength comparando a amostra mais antiga disponivel
// com a mais recente dentro da janela configurada. Isso e uma aproximacao
// do que o painel do video mostrava -- os pesos exatos da formula de
// "Strength" nao sao conhecidos (nao havia codigo-fonte visivel), entao
// aqui ela e definida como |move_pts| normalizado pela janela de tempo.
void UpdateImpulse()
  {
   int n = ArraySize(g_buf);
   if(n == 0 || (!g_buf_full && g_buf_head < 2)) return;

   int oldest_idx = g_buf_full ? g_buf_head : 0;
   int newest_idx = (g_buf_head - 1 + n) % n;

   double p_old = g_buf[oldest_idx].price;
   double p_new = g_buf[newest_idx].price;
   long   t_old = g_buf[oldest_idx].time_ms;
   long   t_new = g_buf[newest_idx].time_ms;

   long elapsed = t_new - t_old;
   if(elapsed <= 0) elapsed = 1;

   double move_pts = (p_new - p_old) / _Point;
   double speed     = move_pts / (double)elapsed; // pontos por ms

   g_impulse_move_pts = move_pts;
   g_impulse_speed    = speed;
   g_impulse_strength = MathAbs(move_pts) * MathAbs(speed);
  }

int    g_hATR_H1 = INVALID_HANDLE, g_hATR_M1 = INVALID_HANDLE;
datetime g_regime_bar = 0;
bool   g_regime_ok = true;

bool RegimeOk()
  {
   if(InpRegimeMinATRH1 <= 0 && InpVolMinRatio <= 0) return true;
   datetime bar = iTime(_Symbol, PERIOD_M1, 0);
   if(bar == g_regime_bar) return g_regime_ok;       // recalcula 1x por barra M1
   g_regime_bar = bar;
   g_regime_ok = false;
   if(g_hATR_H1 == INVALID_HANDLE) g_hATR_H1 = iATR(_Symbol, PERIOD_H1, 14);
   if(g_hATR_M1 == INVALID_HANDLE) g_hATR_M1 = iATR(_Symbol, PERIOD_M1, 7);
   if(InpRegimeMinATRH1 > 0)
     {
      double a[1];
      if(CopyBuffer(g_hATR_H1, 0, 1, 1, a) != 1 || a[0] < InpRegimeMinATRH1) return false;
     }
   if(InpVolMinRatio > 0)
     {
      double m[];
      if(CopyBuffer(g_hATR_M1, 0, 1, 288, m) != 288) return false;
      double sum = 0; for(int i = 0; i < 288; i++) sum += m[i];
      double avg = sum / 288.0;
      if(avg <= 0 || m[287] < InpVolMinRatio * avg) return false;   // m[287] = barra fechada mais recente
     }
   g_regime_ok = true;
   return true;
  }

bool ImpulsePassesFilter()
  {
   if(!RegimeOk()) return false;
   if(InpMinMovePts > 0 && MathAbs(g_impulse_move_pts) < InpMinMovePts) return false;
   if(InpMaxMovePts > 0 && MathAbs(g_impulse_move_pts) > InpMaxMovePts) return false;
   if(InpStrengthThreshold <= 0) return true; // replica o video: filtro efetivamente desligado
   return (g_impulse_strength >= InpStrengthThreshold);
  }

//========================= PROTECTION LAYER =============================

bool SpreadOk()
  {
   long spread = SymbolInfoInteger(_Symbol, SYMBOL_SPREAD);
   return (spread <= InpMaxSpreadPts);
  }

//========================= EXECUTION ENGINE (STRADDLE) ==================

bool HasOwnPosition()
  {
   for(int i = 0; i < PositionsTotal(); i++)
     {
      ulong ticket = PositionGetTicket(i);
      if(PositionGetString(POSITION_SYMBOL) == _Symbol && PositionGetInteger(POSITION_MAGIC) == InpMagic)
         return true;
     }
   return false;
  }

int CountOwnPendingOrders(ulong &tickets[])
  {
   int count = 0;
   ArrayResize(tickets, 0);
   for(int i = 0; i < OrdersTotal(); i++)
     {
      ulong ticket = OrderGetTicket(i);
      if(OrderGetString(ORDER_SYMBOL) == _Symbol && OrderGetInteger(ORDER_MAGIC) == InpMagic)
        {
         count++;
         int sz = ArraySize(tickets);
         ArrayResize(tickets, sz + 1);
         tickets[sz] = ticket;
        }
     }
   return count;
  }

void CancelAllOwnPending()
  {
   ulong tickets[];
   int n = CountOwnPendingOrders(tickets);
   for(int i = 0; i < n; i++)
      trade.OrderDelete(tickets[i]);
  }

void ArmStraddle()
  {
   double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);

   double buy_price  = NormalizeDouble(ask + PointsToPrice(InpStraddleDistPts), _Digits);
   double sell_price = NormalizeDouble(bid - PointsToPrice(InpStraddleDistPts), _Digits);

   double buy_sl  = NormalizeDouble(buy_price  - PointsToPrice(InpSL_Pts), _Digits);
   double buy_tp  = NormalizeDouble(buy_price  + PointsToPrice(InpTP_Pts), _Digits);
   double sell_sl = NormalizeDouble(sell_price + PointsToPrice(InpSL_Pts), _Digits);
   double sell_tp = NormalizeDouble(sell_price - PointsToPrice(InpTP_Pts), _Digits);

   datetime expiration = TimeTradeServer() + InpExpirationMin * 60;

   trade.SetExpertMagicNumber(InpMagic);

   if(InpFadeMode)
     {
      // fade: Sell Limit em Ask+d (SL acima, TP abaixo) e Buy Limit em Bid-d (SL abaixo, TP acima)
      double sl_price = NormalizeDouble(ask + PointsToPrice(InpStraddleDistPts), _Digits);
      double bl_price = NormalizeDouble(bid - PointsToPrice(InpStraddleDistPts), _Digits);
      if(!trade.SellLimit(InpFixedLot, sl_price, _Symbol, NormalizeDouble(sl_price + PointsToPrice(InpSL_Pts), _Digits),
                          NormalizeDouble(sl_price - PointsToPrice(InpTP_Pts), _Digits), ORDER_TIME_SPECIFIED, expiration, "SIT sell limit"))
         Print("[SIT] Falha ao armar Sell Limit: ", trade.ResultRetcodeDescription());
      if(!trade.BuyLimit(InpFixedLot, bl_price, _Symbol, NormalizeDouble(bl_price - PointsToPrice(InpSL_Pts), _Digits),
                         NormalizeDouble(bl_price + PointsToPrice(InpTP_Pts), _Digits), ORDER_TIME_SPECIFIED, expiration, "SIT buy limit"))
         Print("[SIT] Falha ao armar Buy Limit: ", trade.ResultRetcodeDescription());
      g_last_activity = TimeCurrent();
      g_straddles_today++;
      return;
     }

   if(!trade.BuyStop(InpFixedLot, buy_price, _Symbol, buy_sl, buy_tp, ORDER_TIME_SPECIFIED, expiration, "SIT buy stop"))
      Print("[SIT] Falha ao armar Buy Stop: ", trade.ResultRetcodeDescription());

   if(!trade.SellStop(InpFixedLot, sell_price, _Symbol, sell_sl, sell_tp, ORDER_TIME_SPECIFIED, expiration, "SIT sell stop"))
      Print("[SIT] Falha ao armar Sell Stop: ", trade.ResultRetcodeDescription());

   g_last_activity = TimeCurrent();
   g_straddles_today++;
  }

// Quando uma posicao propria existe, qualquer ordem pendente propria
// remanescente e a "perna" oposta do straddle que nao foi atingida --
// cancela (logica OCO).
void EnforceOCO()
  {
   if(HasOwnPosition())
      CancelAllOwnPending();
  }

//========================= POSITION MANAGEMENT (TRAILING) ===============

void ManageTrailing()
  {
   if(!InpTrailEnabled) return;

   for(int i = 0; i < PositionsTotal(); i++)
     {
      ulong ticket = PositionGetTicket(i);
      if(PositionGetString(POSITION_SYMBOL) != _Symbol || PositionGetInteger(POSITION_MAGIC) != InpMagic) continue;

      long   type        = PositionGetInteger(POSITION_TYPE);
      double open_price  = PositionGetDouble(POSITION_PRICE_OPEN);
      double cur_sl       = PositionGetDouble(POSITION_SL);
      double cur_tp       = PositionGetDouble(POSITION_TP);
      double bid          = SymbolInfoDouble(_Symbol, SYMBOL_BID);
      double ask          = SymbolInfoDouble(_Symbol, SYMBOL_ASK);

      double profit_pts = (type == POSITION_TYPE_BUY)
                           ? (bid - open_price) / _Point
                           : (open_price - ask) / _Point;

      // Breakeven (opcional, OFF por padrao igual ao video)
      if(InpBreakEvenEnabled && profit_pts >= InpTrailStartPts)
        {
         double be_sl = open_price;
         bool need_update = (type == POSITION_TYPE_BUY) ? (cur_sl < be_sl) : (cur_sl > be_sl || cur_sl == 0);
         if(need_update)
            trade.PositionModify(ticket, be_sl, cur_tp);
        }

      if(profit_pts < InpTrailStartPts) continue;

      double new_sl;
      if(type == POSITION_TYPE_BUY)
        {
         new_sl = NormalizeDouble(bid - PointsToPrice(InpTrailDistPts), _Digits);
         if(new_sl - cur_sl >= PointsToPrice(InpTrailStepPts))
            trade.PositionModify(ticket, new_sl, cur_tp);
        }
      else
        {
         new_sl = NormalizeDouble(ask + PointsToPrice(InpTrailDistPts), _Digits);
         if(cur_sl == 0 || cur_sl - new_sl >= PointsToPrice(InpTrailStepPts))
            trade.PositionModify(ticket, new_sl, cur_tp);
        }
     }
  }

//========================= INTERFACE (PAINEL SIMPLIFICADO) ==============
// Painel reduzido so para acompanhar o teste. NAO segue ainda a geometria
// oficial do padrao PDA XAUUSD M5 v2 (W=440 / colunas / blocos fixos) --
// se este EA avancar de "teste" para "familia oficial", portar para o
// padrao completo antes.

#define CLR_BG    C'10,13,16'
#define CLR_CARD  C'17,22,26'
#define CLR_TXT   C'224,232,236'
#define CLR_MUTED C'120,138,146'
#define CLR_UP    C'50,205,50'
#define CLR_DOWN  C'255,99,71'

void PanelLabel(string name, string text, int x, int y, color clr, int size = 9, string font = "Consolas")
  {
   if(ObjectFind(0, name) < 0)
     {
      ObjectCreate(0, name, OBJ_LABEL, 0, 0, 0);
      ObjectSetInteger(0, name, OBJPROP_CORNER, CORNER_LEFT_UPPER);
      ObjectSetInteger(0, name, OBJPROP_XDISTANCE, x);
      ObjectSetInteger(0, name, OBJPROP_YDISTANCE, y);
      ObjectSetString(0, name, OBJPROP_FONT, font);
      ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, name, OBJPROP_HIDDEN, true);
     }
   ObjectSetString(0, name, OBJPROP_TEXT, text);
   ObjectSetInteger(0, name, OBJPROP_FONTSIZE, size);
   ObjectSetInteger(0, name, OBJPROP_COLOR, clr);
  }

void DrawPanel()
  {
   if(!InpShowPanel) return;
   if(MQLInfoInteger(MQL_TESTER) && !MQLInfoInteger(MQL_VISUAL_MODE)) return;
   if(TimeCurrent() == g_last_panel_draw) return; // throttle simples (1x por tick de segundo)
   g_last_panel_draw = TimeCurrent();

   string bg = g_prefix + "bg";
   if(ObjectFind(0, bg) < 0)
     {
      ObjectCreate(0, bg, OBJ_RECTANGLE_LABEL, 0, 0, 0);
      ObjectSetInteger(0, bg, OBJPROP_CORNER, CORNER_LEFT_UPPER);
      ObjectSetInteger(0, bg, OBJPROP_XDISTANCE, 16);
      ObjectSetInteger(0, bg, OBJPROP_YDISTANCE, 16);
      ObjectSetInteger(0, bg, OBJPROP_XSIZE, 300);
      ObjectSetInteger(0, bg, OBJPROP_YSIZE, 170);
      ObjectSetInteger(0, bg, OBJPROP_BGCOLOR, CLR_BG);
      ObjectSetInteger(0, bg, OBJPROP_BORDER_TYPE, BORDER_FLAT);
      ObjectSetInteger(0, bg, OBJPROP_COLOR, CLR_CARD);
      ObjectSetInteger(0, bg, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, bg, OBJPROP_HIDDEN, true);
     }

   int x = 28, y = 28, step = 18;
   PanelLabel(g_prefix + "title", "STRADDLE IMPULSE TEST v0.1 [RESEARCH]", x, y, CLR_UP, 9, "Segoe UI Semibold"); y += step + 4;
   PanelLabel(g_prefix + "sym",   StringFormat("%s  spread:%d pts", _Symbol, (int)SymbolInfoInteger(_Symbol, SYMBOL_SPREAD)), x, y, CLR_TXT); y += step;
   PanelLabel(g_prefix + "imp",   StringFormat("Move:%.1f  Speed:%.4f  Str:%.2f", g_impulse_move_pts, g_impulse_speed, g_impulse_strength), x, y, CLR_MUTED); y += step;

   ulong tk[]; int pend = CountOwnPendingOrders(tk);
   PanelLabel(g_prefix + "pos",   StringFormat("Pendentes:%d  Posicoes(prop):%s", pend, HasOwnPosition() ? "SIM" : "nao"), x, y, CLR_TXT); y += step;

   color pl_clr = (g_daily_pl >= 0) ? CLR_UP : CLR_DOWN;
   PanelLabel(g_prefix + "pl",    StringFormat("P/L dia: %.2f", g_daily_pl), x, y, pl_clr); y += step;
   PanelLabel(g_prefix + "halt",  g_daily_halt ? "STATUS: PAUSADO (limite/meta diaria)" : "STATUS: ATIVO", x, y, g_daily_halt ? CLR_DOWN : CLR_UP); y += step;
   PanelLabel(g_prefix + "sess",  IsWithinSession() ? "Sessao: dentro do horario" : "Sessao: FORA do horario (sem novas entradas)", x, y, CLR_MUTED);
  }

void ClearPanel()
  {
   ObjectsDeleteAll(0, g_prefix);
  }

//================================ EVENTOS ===============================

int OnInit()
  {
   // limpa indicadores do grafico ao anexar (ChartIndicatorsDeleteAll nao existe em MQL5; fora do tester apenas)
   if(!MQLInfoInteger(MQL_TESTER))
      for(int w = (int)ChartGetInteger(0, CHART_WINDOWS_TOTAL) - 1; w >= 0; w--)
         for(int i = ChartIndicatorsTotal(0, w) - 1; i >= 0; i--)
            ChartIndicatorDelete(0, w, ChartIndicatorName(0, w, i));
   ObjectsDeleteAll(0, g_prefix);   // so os objetos do proprio EA (antes apagava todo o grafico)
   ArrayResize(g_buf, InpImpulseSamples);
   g_current_day = 0;
   ResetDailyStateIfNewDay();
   EventSetTimer(MQLInfoInteger(MQL_TESTER) ? 60 : 1);
   Print("[SIT] EA de pesquisa iniciado. Nenhum resultado foi validado ainda -- rodar em Strategy Tester antes de qualquer conta real.");
   return(INIT_SUCCEEDED);
  }

void OnDeinit(const int reason)
  {
   EventKillTimer();
   ClearPanel();
  }

void OnTimer()
  {
   DrawPanel();
  }

void OnTick()
  {
   ResetDailyStateIfNewDay();
   RecalcDailyPL();

   PushImpulseSample();
   UpdateImpulse();

   EnforceOCO();

   bool cooldown_ok = (InpCooldownSec <= 0 || g_last_activity == 0 || TimeCurrent() - g_last_activity >= InpCooldownSec);
   bool cap_ok      = (InpMaxStraddlesDay <= 0 || g_straddles_today < InpMaxStraddlesDay);
   bool can_trade = IsWithinSession() && SpreadOk() && !g_daily_halt && ImpulsePassesFilter() && cooldown_ok && cap_ok;

   ulong tk[];
   bool no_exposure = !HasOwnPosition() && CountOwnPendingOrders(tk) == 0;

   if(can_trade && no_exposure)
      ArmStraddle();

   ManageTrailing();
  }

void OnTradeTransaction(const MqlTradeTransaction &trans, const MqlTradeRequest &request, const MqlTradeResult &result)
  {
   if(trans.type == TRADE_TRANSACTION_DEAL_ADD)
     {
      if(HistoryDealSelect(trans.deal) && HistoryDealGetInteger(trans.deal, DEAL_MAGIC) == InpMagic &&
         HistoryDealGetInteger(trans.deal, DEAL_ENTRY) == DEAL_ENTRY_OUT)
         g_last_activity = TimeCurrent();   // reinicia a pausa quando uma posicao fecha
      EnforceOCO();
     } // uma perna foi preenchida -> cancela a outra no proximo tick tambem, isso aqui acelera
  }

//+------------------------------------------------------------------+
//| CHECKLIST ANTES DE RODAR (preencher apos cada etapa)               |
//+------------------------------------------------------------------+
// [ ] Compilou sem erros/warnings no MetaEditor
// [ ] Rodou em Strategy Tester (modo "Every tick based on real ticks")
//     em pelo menos 12 meses de XAUUSD M1
// [ ] Relatorio separado por regime (tendencia/range) e por sessao
//     (Asia / Londres / NY)
// [ ] Expectancia real calculada (nao o R:R nominal de 1:22)
// [ ] Quantidade de vezes que as duas pernas do straddle foram
//     atingidas na mesma sessao (straddle "mastigado")
// [ ] Teste de sensibilidade: variar InpStraddleDistPts, InpSL_Pts,
//     InpTrailStartPts em +-20% e observar se o resultado desmorona
// [ ] Simulacao com spread variavel/alargado (nao fixo) e slippage
// [ ] Drawdown maximo e tempo em drawdown
// [ ] Dias de noticia de alto impacto isolados do restante da amostra
//+------------------------------------------------------------------+
