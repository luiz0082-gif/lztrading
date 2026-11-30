//+------------------------------------------------------------------+
//|                                            LZPanelDemo_M2.mq5    |
//|  Demonstracao do painel MODELO 2 (LZPanelM2.mqh).                |
//|  NAO abre ordens. Mostra dados REAIS da conta (historico, posicoes|
//|  abertas) e executa PAUSAR (flag persistente) e FECHAR TUDO      |
//|  (com confirmacao). Use como molde para integrar o painel a um EA.|
//+------------------------------------------------------------------+
#property copyright "LZ Trading"
#property version   "1.00"
#property strict

#include <Trade/Trade.mqh>
#include <LZ/LZPanelM2.mqh>

enum ENUM_LZ_MODULE { LZ_MOD_SCALPER = 0, LZ_MOD_GRID = 1, LZ_MOD_AGENDADO = 2 };

//--- [01] PAINEL
input group "=== [01] PAINEL ==="
input int    InpPanelX      = 16;      // Posicao X (px)
input int    InpPanelY      = 24;      // Posicao Y (px)
input int    InpPanelW      = 420;     // Largura (380..520)
input color  InpAccent      = C'139,124,255'; // Cor de destaque
input string InpCurrency    = "R$ ";   // Prefixo da moeda
input string InpEAName      = "LZ PANEL DEMO"; // Nome exibido

//--- [02] FILTRO DE RESULTADO
input group "=== [02] FILTRO DE RESULTADO ==="
input long   InpMagic       = -1;      // Magic (-1 = todos)
input bool   InpOnlySymbol  = true;    // Somente simbolo do grafico

//--- [03] MODULO DO EA
input group "=== [03] MODULO DO EA (exemplo) ==="
input ENUM_LZ_MODULE InpModule = LZ_MOD_SCALPER; // Tipo de modulo

//--- [04] FECHAMENTO MANUAL
input group "=== [04] FECHAR TUDO ==="
input int    InpDeviation   = 30;      // Desvio maximo (pontos)

CLZPanelM2  g_panel;
CLZM2Stats  g_stats;
CTrade      g_trade;
bool        g_paused   = false;
bool        g_dirty    = true;
string      g_lastEvt  = "-";
int         g_tick     = 0;
string      g_gvPause;

//+------------------------------------------------------------------+
double Floating(int &count, double &vol)
{
   double f = 0; count = 0; vol = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong tk = PositionGetTicket(i);
      if(tk == 0) continue;
      if(InpMagic >= 0 && PositionGetInteger(POSITION_MAGIC) != InpMagic) continue;
      if(InpOnlySymbol && PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      f += PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP);
      vol += PositionGetDouble(POSITION_VOLUME);
      count++;
   }
   return f;
}

//+------------------------------------------------------------------+
void CloseAll()
{
   int ok = 0, fail = 0;
   g_trade.SetDeviationInPoints(InpDeviation);
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong tk = PositionGetTicket(i);
      if(tk == 0) continue;
      if(InpMagic >= 0 && PositionGetInteger(POSITION_MAGIC) != InpMagic) continue;
      string sym = PositionGetString(POSITION_SYMBOL);
      if(InpOnlySymbol && sym != _Symbol) continue;
      g_trade.SetTypeFillingBySymbol(sym);
      if(g_trade.PositionClose(tk)) ok++;
      else
      {
         fail++;
         PrintFormat("LZM1 CLOSE_ALL erro ticket=%I64u retcode=%u (%s)", tk, g_trade.ResultRetcode(), g_trade.ResultRetcodeDescription());
      }
   }
   // fechar tudo tambem pausa novas entradas
   g_paused = true;
   GlobalVariableSet(g_gvPause, 1.0);
   g_lastEvt = StringFormat("fechar tudo: %d ok / %d falha", ok, fail);
   PrintFormat("LZM1 CLOSE_ALL concluido ok=%d falha=%d", ok, fail);
}

//+------------------------------------------------------------------+
void BuildAndDraw()
{
   SLZM2Data d;
   datetime now = TimeTradeServer();
   int cnt; double vol;
   double flt = Floating(cnt, vol);

   MqlDateTime t; TimeToStruct(now, t);
   string dow[7] = {"DOM", "SEG", "TER", "QUA", "QUI", "SEX", "SAB"};

   d.eaName   = InpEAName;
   d.eaSub    = _Symbol + " | " + StringSubstr(EnumToString(Period()), 7) + " | magic " + (InpMagic >= 0 ? IntegerToString(InpMagic) : "todos");
   d.currency = InpCurrency;
   d.clock    = StringFormat("%02d:%02d:%02d", t.hour, t.min, t.sec);
   d.clockSub = StringFormat("SERVIDOR  %s %02d/%02d", dow[t.day_of_week], t.day, t.mon);
   d.dayNet   = g_stats.day;   d.weekNet = g_stats.week;
   d.monthNet = g_stats.month; d.yearNet = g_stats.year;
   d.floating = flt;
   d.wins     = g_stats.wins;  d.losses = g_stats.losses;
   d.payoff   = g_stats.Payoff();
   d.paused   = g_paused;
   d.accent   = InpAccent;
   for(int i = 0; i < LZM2_SPARK_N; i++) d.spark[i] = g_stats.dayNet[i];
   d.tickN = g_stats.lastN;
   for(int i = 0; i < g_stats.lastN; i++) d.tick[i] = g_stats.last[i];

   if(g_paused)
   {
      d.stateLabel = "PAUSADO"; d.stateColor = LZM1_WARN;
      d.reason = "Pausa do usuario | novas entradas bloqueadas";
   }
   else
   {
      d.stateLabel = "ATIVO"; d.stateColor = LZM1_PROFIT;
      d.reason = "Demo: painel ativo, nenhuma estrategia operando";
   }
   if(!g_stats.ok) d.reason = "Historico indisponivel | resultado pode estar incompleto";

   string pos = cnt > 0 ? StringFormat("%d pos | %.2f lote(s)", cnt, vol) : "FLAT";
   if(InpModule == LZ_MOD_GRID)
   {
      d.modTitle = "GRID / CESTA";
      d.AddRow("Posicoes abertas", IntegerToString(cnt));
      d.AddRow("Lote total", DoubleToString(vol, 2));
      d.AddRow("Flutuante da cesta", LZM1_Money(flt, InpCurrency), LZM1_Tone(flt));
      d.AddRow("Ultimo evento", g_lastEvt, LZM1_MUTED);
   }
   else if(InpModule == LZ_MOD_AGENDADO)
   {
      d.modTitle = "AGENDADO";
      d.AddRow("Posicao", pos, cnt > 0 ? LZM1_PROFIT : LZM1_TEXT);
      d.AddRow("Proximo horario", "-- (exemplo)", LZM1_MUTED);
      d.AddRow("Ultimo evento", g_lastEvt, LZM1_MUTED);
   }
   else
   {
      d.modTitle = "SCALPER / HFT";
      d.AddRow("Simbolo | spread", _Symbol + " | " + IntegerToString((int)SymbolInfoInteger(_Symbol, SYMBOL_SPREAD)) + " pts");
      d.AddRow("Posicao", pos, cnt > 0 ? LZM1_PROFIT : LZM1_TEXT);
      d.AddRow("Sinal", g_paused ? "BLOQUEADO" : "DEMO", g_paused ? LZM1_WARN : LZM1_TEXT);
      d.AddRow("Ultimo evento", g_lastEvt, LZM1_MUTED);
   }
   g_panel.Draw(d);
}

//+------------------------------------------------------------------+
int OnInit()
{
   g_gvPause = StringFormat("LZM2_%s_%I64d_paused", _Symbol, InpMagic);
   g_paused  = GlobalVariableCheck(g_gvPause) && GlobalVariableGet(g_gvPause) > 0.5;
   string pfx = StringFormat("LZM2_%s_%I64d_", _Symbol, InpMagic);
   g_panel.Init(pfx, InpPanelX, InpPanelY, InpPanelW);
   g_stats.RefreshEx(InpMagic, InpOnlySymbol ? _Symbol : "", TimeTradeServer());
   PrintFormat("LZM1 INIT symbol=%s magic=%I64d paused=%s modulo=%d", _Symbol, InpMagic, g_paused ? "true" : "false", (int)InpModule);
   EventSetTimer(1);
   BuildAndDraw();
   return INIT_SUCCEEDED;
}

void OnDeinit(const int reason)
{
   EventKillTimer();
   g_panel.Destroy();
}

void OnTimer()
{
   g_tick++;
   if(g_dirty || g_tick % 3 == 0)
   {
      g_stats.RefreshEx(InpMagic, InpOnlySymbol ? _Symbol : "", TimeTradeServer());
      g_dirty = false;
   }
   BuildAndDraw();
}

void OnTradeTransaction(const MqlTradeTransaction &trans, const MqlTradeRequest &request, const MqlTradeResult &result)
{
   if(trans.type == TRADE_TRANSACTION_DEAL_ADD) g_dirty = true;
}

void OnChartEvent(const int id, const long &lparam, const double &dparam, const string &sparam)
{
   ENUM_LZM1_ACTION a = g_panel.OnEvent(id, sparam);
   if(a == LZM1_ACT_NONE) return;
   if(a == LZM1_ACT_PAUSE_TOGGLE)
   {
      g_paused = !g_paused;
      GlobalVariableSet(g_gvPause, g_paused ? 1.0 : 0.0);
      g_lastEvt = g_paused ? "pausado pelo usuario" : "retomado pelo usuario";
      PrintFormat("LZM1 PAUSE paused=%s", g_paused ? "true" : "false");
   }
   else if(a == LZM1_ACT_CLOSE_ALL)
   {
      PrintFormat("LZM1 CLOSE_ALL confirmado pelo usuario");
      CloseAll();
      g_dirty = true;
   }
   BuildAndDraw();
}
//+------------------------------------------------------------------+
