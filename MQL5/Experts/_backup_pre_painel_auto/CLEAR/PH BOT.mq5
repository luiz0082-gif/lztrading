//+------------------------------------------------------------------+
//|                                          PH_Flow_Trader_EA.mq5   |
//|  EA baseado no indicador PH_Flow_Trader                          |
//|  - Compra/Venda: tendencia (EMA9, SMA20, SMA100) + pico volume   |
//|  - 1 operacao por vez (ignora sinais com posicao aberta)         |
//|  - SL, TP, Break-even (+20 pts) e trailing de 15 em 15 pts       |
//|  - Recuperacao: apos Stop, calcula o lote que cobre o prejuizo   |
//|    ao bater o TP; ao recuperar, volta ao lote inicial            |
//|  - Setas no grafico (incluindo historico) e painel de resultados |
//|  - Funciona em B3 (WIN, WDO, acoes...) e Forex                   |
//+------------------------------------------------------------------+
#property copyright "PH Flow Trader"
#property version   "1.00"
#property strict

#include <Trade\Trade.mqh>

//--- Entradas -------------------------------------------------------
input group "=== Operacional ==="
input double   InpLot            = 1.0;     // Lote / Contratos
input long     InpMagic          = 20260101;// Magic Number
input int      InpSlippage       = 10;      // Slippage maximo (pontos)
input int      InpMaxSpread      = 0;       // Spread maximo em pontos (0 = sem limite)

input group "=== Stop Loss / Take Profit (em PONTOS) ==="
input int      InpStopLoss       = 100;     // Stop Loss (0 = sem stop)
input int      InpTakeProfit     = 200;     // Take Profit (0 = sem alvo)

input group "=== Sistema de Recuperacao ==="
input bool     InpUseRecovery    = true;    // Usar recuperacao apos Stop
input bool     InpRecoverBaseProfit = false;// Recuperar tambem o lucro do lote inicial
input int      InpMaxLevels      = 5;       // Maximo de recuperacoes seguidas (0 = ilimitado)
input bool     InpResetOnMax     = true;    // Ao passar do maximo: aceita o prejuizo e volta ao lote inicial
input double   InpMaxLot         = 0;       // Lote maximo permitido (0 = limite do ativo)
input double   InpMarginUsePct   = 90;      // % maxima da margem livre que pode ser usada

input group "=== Protecao (Break-even e Trailing) ==="
input bool     InpUseProtection  = true;    // Usar protecao (apenas na 1a operacao)
input bool     InpProtectRecovery= false;   // Usar protecao tambem nas operacoes de recuperacao
input int      InpBETrigger      = 50;      // Pontos andados para ativar a protecao
input int      InpBEProtect      = 20;      // Pontos garantidos de lucro na 1a protecao
input int      InpTrailStep      = 15;      // Passo do trailing (de 15 em 15 pts)

input group "=== Parametros do Indicador ==="
input int      InpEMAPeriod      = 9;       // Periodo EMA
input int      InpSMA1Period     = 20;      // Periodo SMA curta
input int      InpSMA2Period     = 100;     // Periodo SMA longa
input int      InpVolPeriod      = 20;      // Candles para media de volume
input double   InpVolMult        = 1.5;     // Multiplicador do pico de volume

input group "=== Horario de Operacao ==="
input bool     InpUseTime        = false;   // Limitar horario
input int      InpStartHour      = 9;       // Hora inicial
input int      InpStartMin       = 15;      // Minuto inicial
input int      InpEndHour        = 17;      // Hora final
input int      InpEndMin         = 0;       // Minuto final
input bool     InpRecoveryIgnoreTime = true;// Em recuperacao, continuar operando fora do horario

input group "=== Visual ==="
input bool     InpDrawArrows     = true;    // Mostrar setas no grafico
input int      InpHistBars       = 1000;    // Barras historicas para desenhar setas
input color    InpBuyColor       = clrLime; // Cor seta compra
input color    InpSellColor      = clrRed;  // Cor seta venda
input bool     InpShowPanel      = true;    // Mostrar painel
input bool     InpPanelThisSymbolOnly = true; // Painel: apenas este ativo (false = todos do Magic)
input int      InpPanelX         = 10;      // Painel: posicao X
input int      InpPanelY         = 30;      // Painel: posicao Y

//--- Globais --------------------------------------------------------
CTrade   trade;
int      hEMA = INVALID_HANDLE, hSMA1 = INVALID_HANDLE, hSMA2 = INVALID_HANDLE;
datetime g_lastBar = 0;
string   PFX = "PHFT_";

// Estado da recuperacao
double   g_accLoss  = 0;   // prejuizo acumulado a recuperar (valor positivo, moeda da conta)
int      g_level    = 0;   // quantas recuperacoes seguidas
ulong    g_lastDeal = 0;   // ultimo deal de saida processado

//+------------------------------------------------------------------+
int OnInit()
  {
   hEMA  = iMA(_Symbol, _Period, InpEMAPeriod,  0, MODE_EMA, PRICE_CLOSE);
   hSMA1 = iMA(_Symbol, _Period, InpSMA1Period, 0, MODE_SMA, PRICE_CLOSE);
   hSMA2 = iMA(_Symbol, _Period, InpSMA2Period, 0, MODE_SMA, PRICE_CLOSE);
   if(hEMA == INVALID_HANDLE || hSMA1 == INVALID_HANDLE || hSMA2 == INVALID_HANDLE)
     { Print("Erro ao criar indicadores"); return INIT_FAILED; }

   trade.SetExpertMagicNumber(InpMagic);
   trade.SetDeviationInPoints(InpSlippage);
   trade.SetTypeFillingBySymbol(_Symbol);   // ajusta preenchimento (B3 / Forex)

   if(InpUseRecovery && InpTakeProfit <= 0)
      Print("ATENCAO: a recuperacao precisa de Take Profit > 0. Recuperacao desativada.");

   LoadState();

   if(InpDrawArrows) DrawHistoryArrows();
   if(InpShowPanel)  CreatePanel();

   EventSetTimer(1);
   UpdatePanel();
   return INIT_SUCCEEDED;
  }
//+------------------------------------------------------------------+
void OnDeinit(const int reason)
  {
   EventKillTimer();
   IndicatorRelease(hEMA);
   IndicatorRelease(hSMA1);
   IndicatorRelease(hSMA2);
   ObjectsDeleteAll(0, PFX);
   Comment("");
  }
//+------------------------------------------------------------------+
void OnTimer() { UpdatePanel(); }
//+------------------------------------------------------------------+
void OnTick()
  {
   // Protecao (break-even + trailing) em todo tick
   if(InpUseProtection) ManageProtection();

   // Sinal so em candle novo (usa candle fechado = sem repintar)
   datetime t = iTime(_Symbol, _Period, 0);
   if(t == g_lastBar) return;
   g_lastBar = t;

   int sig = GetSignal(1);
   if(sig == 0) return;

   if(InpDrawArrows) DrawArrow(1, sig);

   // Regra: so entra se NAO houver operacao em andamento
   if(HasPosition()) return;
   // Fora do horario so opera se estiver em recuperacao (e o input permitir)
   bool inRecovery = (InpUseRecovery && InpTakeProfit > 0 && g_accLoss > 0);
   if(!TimeOK() && !(inRecovery && InpRecoveryIgnoreTime)) return;
   if(!SpreadOK())   return;

   OpenTrade(sig);
  }
//+------------------------------------------------------------------+
//| Sinal: 1 = compra, -1 = venda, 0 = nenhum (shift em serie)       |
//+------------------------------------------------------------------+
int GetSignal(int shift)
  {
   int need = InpVolPeriod + 1;
   double ema[], s1[], s2[];
   MqlRates r[];
   ArraySetAsSeries(ema, true); ArraySetAsSeries(s1, true);
   ArraySetAsSeries(s2, true);  ArraySetAsSeries(r, true);

   if(CopyBuffer(hEMA,  0, shift, 1, ema) < 1) return 0;
   if(CopyBuffer(hSMA1, 0, shift, 1, s1)  < 1) return 0;
   if(CopyBuffer(hSMA2, 0, shift, 1, s2)  < 1) return 0;
   if(CopyRates(_Symbol, _Period, shift, need, r) < need) return 0;

   return EvalSignal(r[0].open, r[0].close, ema[0], s1[0], s2[0], r, InpVolPeriod);
  }

// r[0] = candle avaliado; r[1..vp] = candles anteriores (series)
int EvalSignal(double o, double c, double e, double a, double b,
               MqlRates &r[], int vp)
  {
   if(e == 0 || a == 0 || b == 0 || e == EMPTY_VALUE) return 0;

   bool up   = (c > e && c > a && c > b);
   bool down = (c < e && c < a && c < b);

   double sum = 0;
   for(int k = 1; k <= vp; k++) sum += (double)r[k].tick_volume;
   double avg = sum / vp;
   bool spike = ((double)r[0].tick_volume > avg * InpVolMult);

   if(up   && c > o && spike) return  1;
   if(down && c < o && spike) return -1;
   return 0;
  }
//+------------------------------------------------------------------+
//| Abertura de ordem                                                |
//+------------------------------------------------------------------+
void OpenTrade(int sig)
  {
   double pt    = _Point;
   double ask   = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   double bid   = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double lot   = GetTradeLot();   // lote inicial ou lote de recuperacao
   int    stopLv= (int)SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL);

   int sl = InpStopLoss, tp = InpTakeProfit;
   if(sl > 0 && sl < stopLv) sl = stopLv + 1;
   if(tp > 0 && tp < stopLv) tp = stopLv + 1;

   // Operacao de recuperacao ou operacao inicial (so a inicial recebe protecao)
   bool isRecovery = (InpUseRecovery && InpTakeProfit > 0 && g_accLoss > 0);
   string tag = isRecovery ? "PH Recup " : "PH Flow ";

   double slp = 0, tpp = 0;
   bool ok;
   if(sig > 0)
     {
      if(sl > 0) slp = NormPrice(ask - sl * pt);
      if(tp > 0) tpp = NormPrice(ask + tp * pt);
      ok = trade.Buy(lot, _Symbol, 0, slp, tpp, tag + "Compra");
     }
   else
     {
      if(sl > 0) slp = NormPrice(bid + sl * pt);
      if(tp > 0) tpp = NormPrice(bid - tp * pt);
      ok = trade.Sell(lot, _Symbol, 0, slp, tpp, tag + "Venda");
     }

   if(!ok)
      PrintFormat("Falha ao abrir ordem: %d - %s", trade.ResultRetcode(), trade.ResultRetcodeDescription());
  }
//+------------------------------------------------------------------+
//| SISTEMA DE RECUPERACAO                                           |
//+------------------------------------------------------------------+
string GVKey(string s) { return PFX + "GV_" + (string)InpMagic + "_" + _Symbol + "_" + s; }

void LoadState()
  {
   g_accLoss = GlobalVariableCheck(GVKey("LOSS"))  ? GlobalVariableGet(GVKey("LOSS"))       : 0;
   g_level   = GlobalVariableCheck(GVKey("LEVEL")) ? (int)GlobalVariableGet(GVKey("LEVEL")) : 0;
  }

void SaveState()
  {
   GlobalVariableSet(GVKey("LOSS"),  g_accLoss);
   GlobalVariableSet(GVKey("LEVEL"), (double)g_level);
  }

void ResetRecovery()
  {
   g_accLoss = 0;
   g_level   = 0;
   SaveState();
  }

// Valor em dinheiro de 1 ponto para 1 lote/contrato
double ValuePerPoint()
  {
   double tv = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE_PROFIT);
   if(tv <= 0) tv = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE);
   double ts = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   if(ts <= 0) ts = _Point;
   return tv * (_Point / ts);
  }

// Lote da proxima entrada: inicial, ou calculado para cobrir o prejuizo no TP
double GetTradeLot()
  {
   double base = NormalizeLot(InpLot);
   if(!InpUseRecovery || g_accLoss <= 0 || InpTakeProfit <= 0) return base;

   double vpp = ValuePerPoint();
   if(vpp <= 0) return base;

   double target = g_accLoss;
   if(InpRecoverBaseProfit) target += base * InpTakeProfit * vpp;

   double raw = target / (InpTakeProfit * vpp);          // lote que paga o prejuizo ao bater o TP
   double st  = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
   if(st <= 0) st = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
   double lot = MathCeil(raw / st - 1e-9) * st;           // arredonda PARA CIMA
   lot = MathMax(lot, base);

   // Limites: lote maximo do ativo / input / margem livre
   double mx = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
   if(InpMaxLot > 0) mx = MathMin(mx, InpMaxLot);

   double mrg = 0, ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   if(OrderCalcMargin(ORDER_TYPE_BUY, _Symbol, 1.0, ask, mrg) && mrg > 0)
     {
      double lotMargin = AccountInfoDouble(ACCOUNT_MARGIN_FREE) * InpMarginUsePct / 100.0 / mrg;
      mx = MathMin(mx, lotMargin);
     }

   if(lot > mx)
     {
      PrintFormat("Lote de recuperacao %.2f limitado para %.2f (maximo/margem)", lot, mx);
      lot = mx;
     }
   return NormalizeLot(lot);
  }

// Atualiza o prejuizo acumulado com o resultado liquido de uma operacao fechada
void UpdateRecovery(double net)
  {
   if(!InpUseRecovery) return;

   if(net < 0)
     {
      g_accLoss += -net;
      g_level++;
      if(InpMaxLevels > 0 && g_level > InpMaxLevels)
        {
         if(InpResetOnMax)
           {
            PrintFormat("Limite de %d recuperacoes atingido. Prejuizo de %.2f aceito, voltando ao lote inicial.",
                        InpMaxLevels, g_accLoss);
            ResetRecovery();
            return;
           }
         g_level = InpMaxLevels;   // continua no ultimo nivel
        }
     }
   else
     {
      g_accLoss -= net;
      if(g_accLoss <= 0.000001)    // prejuizo coberto -> volta para a entrada inicial
        {
         Print("Prejuizo recuperado. Voltando ao lote inicial.");
         ResetRecovery();
         return;
        }
     }
   SaveState();
   PrintFormat("Recuperacao: nivel %d | prejuizo a recuperar %.2f", g_level, g_accLoss);
  }

// Detecta o fechamento de posicao (Stop, TP ou protecao) e calcula o resultado liquido
void OnTradeTransaction(const MqlTradeTransaction &trans,
                        const MqlTradeRequest &request,
                        const MqlTradeResult &result)
  {
   if(trans.type != TRADE_TRANSACTION_DEAL_ADD) return;
   if(trans.deal == 0 || trans.deal == g_lastDeal) return;
   if(!HistoryDealSelect(trans.deal)) return;
   if(HistoryDealGetString(trans.deal, DEAL_SYMBOL) != _Symbol) return;
   if(HistoryDealGetInteger(trans.deal, DEAL_MAGIC) != InpMagic) return;

   long entry = HistoryDealGetInteger(trans.deal, DEAL_ENTRY);
   if(entry != DEAL_ENTRY_OUT && entry != DEAL_ENTRY_OUT_BY) return;

   g_lastDeal = trans.deal;
   ulong posId = (ulong)HistoryDealGetInteger(trans.deal, DEAL_POSITION_ID);
   if(!HistorySelectByPosition(posId)) return;

   // Soma entrada + saida (inclui comissao, taxas e swap)
   double net = 0;
   int n = HistoryDealsTotal();
   for(int i = 0; i < n; i++)
     {
      ulong tk = HistoryDealGetTicket(i);
      if(tk == 0) continue;
      net += HistoryDealGetDouble(tk, DEAL_PROFIT)
           + HistoryDealGetDouble(tk, DEAL_SWAP)
           + HistoryDealGetDouble(tk, DEAL_COMMISSION)
           + HistoryDealGetDouble(tk, DEAL_FEE);
     }

   UpdateRecovery(net);
   UpdatePanel();
  }

//+------------------------------------------------------------------+
//| Protecao: BE em +InpBEProtect e depois trailing a cada step      |
//+------------------------------------------------------------------+
void ManageProtection()
  {
   if(InpBETrigger <= 0 || InpTrailStep <= 0) return;

   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if(PositionGetInteger(POSITION_MAGIC) != InpMagic) continue;

      // Operacao de recuperacao: sem break-even e sem trailing (salvo se o input permitir)
      if(!InpProtectRecovery && StringFind(PositionGetString(POSITION_COMMENT), "PH Recup") == 0)
         continue;

      long   type  = PositionGetInteger(POSITION_TYPE);
      double open  = PositionGetDouble(POSITION_PRICE_OPEN);
      double curSL = PositionGetDouble(POSITION_SL);
      double curTP = PositionGetDouble(POSITION_TP);
      double bid   = SymbolInfoDouble(_Symbol, SYMBOL_BID);
      double ask   = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
      double stopLv= SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL) * _Point;

      if(type == POSITION_TYPE_BUY)
        {
         double profPts = (bid - open) / _Point;
         if(profPts < InpBETrigger) continue;
         int steps = (int)MathFloor((profPts - InpBETrigger) / InpTrailStep);
         double newSL = NormPrice(open + (InpBEProtect + steps * InpTrailStep) * _Point);
         if((curSL == 0 || newSL > curSL + _Point / 2) && newSL < bid - stopLv)
            trade.PositionModify(ticket, newSL, curTP);
        }
      else if(type == POSITION_TYPE_SELL)
        {
         double profPts = (open - ask) / _Point;
         if(profPts < InpBETrigger) continue;
         int steps = (int)MathFloor((profPts - InpBETrigger) / InpTrailStep);
         double newSL = NormPrice(open - (InpBEProtect + steps * InpTrailStep) * _Point);
         if((curSL == 0 || newSL < curSL - _Point / 2) && newSL > ask + stopLv)
            trade.PositionModify(ticket, newSL, curTP);
        }
     }
  }
//+------------------------------------------------------------------+
//| Auxiliares                                                       |
//+------------------------------------------------------------------+
bool HasPosition()
  {
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong tk = PositionGetTicket(i);
      if(tk == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) == _Symbol &&
         PositionGetInteger(POSITION_MAGIC) == InpMagic)
         return true;
     }
   return false;
  }

bool TimeOK()
  {
   if(!InpUseTime) return true;
   MqlDateTime d; TimeToStruct(TimeCurrent(), d);
   int now = d.hour * 60 + d.min;
   int st  = InpStartHour * 60 + InpStartMin;
   int en  = InpEndHour * 60 + InpEndMin;
   if(st <= en) return (now >= st && now < en);
   return (now >= st || now < en);
  }

bool SpreadOK()
  {
   if(InpMaxSpread <= 0) return true;
   return (SymbolInfoInteger(_Symbol, SYMBOL_SPREAD) <= InpMaxSpread);
  }

double NormPrice(double p)
  {
   double ts = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   if(ts <= 0) ts = _Point;
   return NormalizeDouble(MathRound(p / ts) * ts, _Digits);
  }

double NormalizeLot(double lot)
  {
   double mn = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
   double mx = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
   double st = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
   if(st <= 0) st = mn;
   lot = MathFloor(lot / st + 1e-9) * st;
   lot = MathMax(mn, MathMin(mx, lot));
   int dg = 0; double s = st;
   while(s < 1.0 && dg < 8) { s *= 10; dg++; }
   return NormalizeDouble(lot, dg);
  }
//+------------------------------------------------------------------+
//| Setas                                                            |
//+------------------------------------------------------------------+
void DrawArrow(int shift, int sig)
  {
   datetime t = iTime(_Symbol, _Period, shift);
   string name = PFX + "ARW_" + (string)(long)t;
   if(ObjectFind(0, name) >= 0) return;

   double price = (sig > 0) ? iLow(_Symbol, _Period, shift) : iHigh(_Symbol, _Period, shift);
   ENUM_OBJECT type = (sig > 0) ? OBJ_ARROW_UP : OBJ_ARROW_DOWN;

   ObjectCreate(0, name, type, 0, t, price);
   ObjectSetInteger(0, name, OBJPROP_COLOR, sig > 0 ? InpBuyColor : InpSellColor);
   ObjectSetInteger(0, name, OBJPROP_WIDTH, 3);
   ObjectSetInteger(0, name, OBJPROP_ANCHOR, sig > 0 ? ANCHOR_TOP : ANCHOR_BOTTOM);
   ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, name, OBJPROP_HIDDEN, true);
  }

void DrawHistoryArrows()
  {
   int total = Bars(_Symbol, _Period);
   int n = MathMin(InpHistBars, total - InpSMA2Period - InpVolPeriod - 5);
   if(n <= 1) return;

   int cnt = n + InpVolPeriod + 2;
   double ema[], s1[], s2[];
   MqlRates r[];
   ArraySetAsSeries(ema, true); ArraySetAsSeries(s1, true);
   ArraySetAsSeries(s2, true);  ArraySetAsSeries(r, true);

   if(CopyBuffer(hEMA,  0, 0, cnt, ema) < cnt) return;
   if(CopyBuffer(hSMA1, 0, 0, cnt, s1)  < cnt) return;
   if(CopyBuffer(hSMA2, 0, 0, cnt, s2)  < cnt) return;
   if(CopyRates(_Symbol, _Period, 0, cnt, r) < cnt) return;

   MqlRates win[];
   ArrayResize(win, InpVolPeriod + 1);
   ArraySetAsSeries(win, true);

   for(int s = 1; s <= n; s++)
     {
      for(int k = 0; k <= InpVolPeriod; k++) win[k] = r[s + k];
      int sig = EvalSignal(r[s].open, r[s].close, ema[s], s1[s], s2[s], win, InpVolPeriod);
      if(sig != 0) DrawArrow(s, sig);
     }
  }
//+------------------------------------------------------------------+
//| Estatisticas (lucro, operacoes e contratos) a partir de 'from'   |
//+------------------------------------------------------------------+
void GetStats(datetime from, double &profit, int &trades, double &volume)
  {
   profit = 0; trades = 0; volume = 0;
   if(!HistorySelect(from, TimeCurrent() + 3600)) return;

   int total = HistoryDealsTotal();
   for(int i = 0; i < total; i++)
     {
      ulong tk = HistoryDealGetTicket(i);
      if(tk == 0) continue;
      if(HistoryDealGetInteger(tk, DEAL_MAGIC) != InpMagic) continue;
      if(InpPanelThisSymbolOnly && HistoryDealGetString(tk, DEAL_SYMBOL) != _Symbol) continue;

      long dtype = HistoryDealGetInteger(tk, DEAL_TYPE);
      if(dtype != DEAL_TYPE_BUY && dtype != DEAL_TYPE_SELL) continue;

      long entry = HistoryDealGetInteger(tk, DEAL_ENTRY);
      if(entry != DEAL_ENTRY_OUT && entry != DEAL_ENTRY_INOUT && entry != DEAL_ENTRY_OUT_BY) continue;

      profit += HistoryDealGetDouble(tk, DEAL_PROFIT)
              + HistoryDealGetDouble(tk, DEAL_SWAP)
              + HistoryDealGetDouble(tk, DEAL_COMMISSION);
      trades++;
      volume += HistoryDealGetDouble(tk, DEAL_VOLUME);
     }
  }

datetime DayStart()
  {
   MqlDateTime d; TimeToStruct(TimeCurrent(), d);
   d.hour = 0; d.min = 0; d.sec = 0;
   return StructToTime(d);
  }

datetime WeekStart()
  {
   MqlDateTime d; TimeToStruct(TimeCurrent(), d);
   int back = (d.day_of_week == 0) ? 6 : d.day_of_week - 1;   // semana comeca na segunda
   return DayStart() - back * 86400;
  }

datetime MonthStart()
  {
   MqlDateTime d; TimeToStruct(TimeCurrent(), d);
   d.day = 1; d.hour = 0; d.min = 0; d.sec = 0;
   return StructToTime(d);
  }
//+------------------------------------------------------------------+
//| Painel                                                           |
//+------------------------------------------------------------------+
void MakeLabel(string id, string text, int x, int y, color clr, int size = 9, bool bold = false)
  {
   string name = PFX + id;
   if(ObjectFind(0, name) < 0)
     {
      ObjectCreate(0, name, OBJ_LABEL, 0, 0, 0);
      ObjectSetInteger(0, name, OBJPROP_CORNER, CORNER_LEFT_UPPER);
      ObjectSetInteger(0, name, OBJPROP_ANCHOR, ANCHOR_LEFT_UPPER);
      ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, name, OBJPROP_HIDDEN, true);
      ObjectSetString(0, name, OBJPROP_FONT, bold ? "Arial Bold" : "Arial");
     }
   ObjectSetInteger(0, name, OBJPROP_XDISTANCE, x);
   ObjectSetInteger(0, name, OBJPROP_YDISTANCE, y);
   ObjectSetInteger(0, name, OBJPROP_FONTSIZE, size);
   ObjectSetInteger(0, name, OBJPROP_COLOR, clr);
   ObjectSetString(0, name, OBJPROP_TEXT, text);
  }

void CreatePanel()
  {
   string bg = PFX + "BG";
   if(ObjectFind(0, bg) < 0)
     {
      ObjectCreate(0, bg, OBJ_RECTANGLE_LABEL, 0, 0, 0);
      ObjectSetInteger(0, bg, OBJPROP_CORNER, CORNER_LEFT_UPPER);
      ObjectSetInteger(0, bg, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, bg, OBJPROP_HIDDEN, true);
      ObjectSetInteger(0, bg, OBJPROP_BORDER_TYPE, BORDER_FLAT);
     }
   ObjectSetInteger(0, bg, OBJPROP_XDISTANCE, InpPanelX);
   ObjectSetInteger(0, bg, OBJPROP_YDISTANCE, InpPanelY);
   ObjectSetInteger(0, bg, OBJPROP_XSIZE, 330);
   ObjectSetInteger(0, bg, OBJPROP_YSIZE, 225);
   ObjectSetInteger(0, bg, OBJPROP_BGCOLOR, C'25,28,38');
   ObjectSetInteger(0, bg, OBJPROP_COLOR, clrDodgerBlue);
  }

color PLColor(double v) { return v > 0 ? clrLime : (v < 0 ? clrTomato : clrSilver); }

void UpdatePanel()
  {
   if(!InpShowPanel) return;
   CreatePanel();

   int x = InpPanelX + 10, y = InpPanelY + 8;
   string cur = AccountInfoString(ACCOUNT_CURRENCY);

   MakeLabel("T",  "PH FLOW TRADER  |  " + _Symbol, x, y, clrWhite, 10, true);

   MakeLabel("H0", "Periodo",   x,       y + 26, clrSilver);
   MakeLabel("H1", "Lucro",     x + 80,  y + 26, clrSilver);
   MakeLabel("H2", "Operacoes", x + 175, y + 26, clrSilver);
   MakeLabel("H3", "Contratos", x + 250, y + 26, clrSilver);

   string names[3] = {"Dia", "Semana", "Mes"};
   datetime starts[3];
   starts[0] = DayStart(); starts[1] = WeekStart(); starts[2] = MonthStart();

   for(int i = 0; i < 3; i++)
     {
      double p, v; int n;
      GetStats(starts[i], p, n, v);
      int yy = y + 46 + i * 20;
      MakeLabel("R" + (string)i + "a", names[i], x, yy, clrWhite);
      MakeLabel("R" + (string)i + "b", DoubleToString(p, 2) + " " + cur, x + 80, yy, PLColor(p));
      MakeLabel("R" + (string)i + "c", (string)n, x + 175, yy, clrWhite);
      MakeLabel("R" + (string)i + "d", DoubleToString(v, 2), x + 250, yy, clrWhite);
     }

   // Operacao em andamento
   bool   has = false;
   double fl = 0, vol = 0;
   string dir = "";
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong tk = PositionGetTicket(i);
      if(tk == 0) continue;
      if(PositionGetInteger(POSITION_MAGIC) != InpMagic) continue;
      if(InpPanelThisSymbolOnly && PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      has = true;
      fl  += PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP);
      vol += PositionGetDouble(POSITION_VOLUME);
      dir = (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY) ? "COMPRADO" : "VENDIDO";
     }

   int yb = y + 112;
   if(has)
     {
      MakeLabel("P1", "Operacao em andamento: SIM (" + dir + ")", x, yb, clrYellow, 9, true);
      MakeLabel("P2", "Contratos: " + DoubleToString(vol, 2) + "   Resultado: " + DoubleToString(fl, 2) + " " + cur,
                x, yb + 20, PLColor(fl));
     }
   else
     {
      MakeLabel("P1", "Operacao em andamento: NAO", x, yb, clrSilver, 9, true);
      MakeLabel("P2", "Aguardando proximo sinal...", x, yb + 20, clrSilver);
     }

   // Recuperacao
   if(InpUseRecovery && InpTakeProfit > 0)
     {
      string lvl = (string)g_level + (InpMaxLevels > 0 ? " / " + (string)InpMaxLevels : "");
      if(g_accLoss > 0)
        {
         MakeLabel("RC1", "RECUPERACAO ATIVA  |  Nivel: " + lvl, x, y + 152, clrOrange, 9, true);
         MakeLabel("RC2", "A recuperar: " + DoubleToString(g_accLoss, 2) + " " + cur +
                          "  |  Prox. lote: " + DoubleToString(GetTradeLot(), 2), x, y + 172, clrOrange);
        }
      else
        {
         MakeLabel("RC1", "Recuperacao: inativa (lote inicial)", x, y + 152, clrSilver, 9, true);
         MakeLabel("RC2", "Prox. lote: " + DoubleToString(NormalizeLot(InpLot), 2), x, y + 172, clrSilver);
        }
     }
   else
     {
      MakeLabel("RC1", "Recuperacao: desativada", x, y + 152, clrSilver, 9, true);
      MakeLabel("RC2", "", x, y + 172, clrSilver);
     }
   ChartRedraw();
  }
//+------------------------------------------------------------------+