//+------------------------------------------------------------------+
//|                                               QuatroVelas_B3.mq5 |
//| Topo/fundo + contagem de 4 velas; entrada no fechamento da 4a.   |
//| Take ativa o trailing (WIN 60/25 pontos, WDO 1.5/0.5 ponto).     |
//| SEM Stop Loss por padrao: posicao perdedora fica aberta ate o    |
//| lucro ou ate o fechamento do dia (17:30); risco de gap e margem. |
//| Take, trailing e stop sao VIRTUAIS (bid/ask): terminal desligado |
//| = sem saida. Sem martingale e sem dobrar lote. Somente ASCII.    |
//+------------------------------------------------------------------+
#property copyright "LZ Trading"
#property version   "1.00"
#property description "QuatroVelas B3 - topo/fundo, 4 velas, take + trailing"

#define EA_NAME "QuatroVelas_B3"
#define EA_VER  "1.00"
#define CSV_SCHEMA "QV1"
#define QV_COUNT 4            // velas do padrao

enum ENUM_QV_NEWSIG
  {
   QV_IGNORE  = 0, // Ignorar ate a operacao atual fechar
   QV_OPEN    = 1, // Abrir outra operacao (so conta hedging)
   QV_REVERSE = 2  // Sinal contrario fecha (mesmo no prejuizo) e inverte
  };

input group "====== 01 | IDENTIFICACAO ======"
input long   InpMagic              = 26112401; // Magic (um por instancia/grafico)

input group "====== 03 | ESTRATEGIA (ATIVO E TIMEFRAME = OS DO GRAFICO) ======"
input bool   InpAllowBuy           = true;     // Operar COMPRA (fundos)
input bool   InpAllowSell          = true;     // Operar VENDA (topos)
input int    InpLookback           = 10;       // Topo/fundo: corpo mais extremo entre quantas velas anteriores
input bool   InpPivotPrev          = true;     // Aceitar topo/fundo na vela logo antes da vela 1 (cor contraria)
input bool   InpFirstColor         = true;     // Vela 1 na cor do sentido (vermelha = venda, verde = compra)
input bool   InpNetDirection       = true;     // 4a vela fecha no sentido (venda: abaixo da abertura da vela 1; compra: acima)
input bool   InpUseMinDepth        = true;     // Exigir topo/fundo esticado (movimento antes OU depois da virada)
input double InpMinDepth           = 2.6;      // Esticado: movimento minimo antes ou depois da virada (vezes a amplitude media das velas)
input bool   InpUseMinMove         = true;     // Bloquear topo/fundo raso (quase lateral)
input double InpMinMove            = 0.8;      // Raso: andamento minimo das 4 velas (vezes a amplitude media das velas anteriores)
input ENUM_QV_NEWSIG InpNewSignal  = QV_IGNORE; // Novo sinal com operacao aberta
input int    InpMaxPositions       = 3;        // Maximo de operacoes juntas (so no modo Abrir outra)

input group "====== 05 | HORARIOS (SERVIDOR) ======"
input int    InpStartHour          = 9;        // Inicio das entradas: hora
input int    InpStartMinute        = 0;        // Inicio das entradas: minuto
input int    InpEndHour            = 17;       // Fim das entradas: hora
input int    InpEndMinute          = 25;       // Fim das entradas: minuto

#include <LZ/LZB3Eod.mqh>

input group "====== 06 | EXECUCAO ======"
input int    InpDeviation          = 30;       // Desvio maximo (points)

input group "====== 07 | GESTAO DE RISCO ======"
input double InpLot                = 1.0;      // Contratos por operacao

input group "====== 08 | STOP LOSS (desativado) ======"
input bool   InpUseStopLoss        = false;    // Usar Stop na maxima (venda) ou minima (compra) da vela 1; virtual
input bool   InpUseStopPoints      = false;    // Usar Stop em PONTOS (virtual)
input double InpStopPointsWIN      = 150.0;    // WIN: stop (pontos)
input double InpStopPointsWDO      = 5.0;      // WDO: stop (pontos)
input bool   InpUseStopMoney       = false;    // Usar Stop em DINHEIRO (virtual)
input double InpStopMoney          = 30.0;     // Stop por contrato (R$)

input group "====== 09 | PROFIT / ALVO ======"
input double InpTakeWIN            = 60.0;     // WIN: take que ativa o trailing (pontos)
input double InpTakeWDO            = 1.5;      // WDO: take que ativa o trailing (pontos)
input bool   InpUseTakePoints      = false;    // Usar take FIXO em PONTOS (fecha tudo no alvo)
input double InpFixTakeWIN         = 60.0;     // WIN: take fixo (pontos)
input double InpFixTakeWDO         = 1.5;      // WDO: take fixo (pontos)
input bool   InpUseTakeMoney       = false;    // Usar take FIXO em DINHEIRO (fecha tudo no alvo)
input double InpFixTakeMoney       = 15.0;     // Take fixo por contrato (R$)
input bool   InpUseDailyGoal       = false;    // Usar meta diaria (bloqueia novas entradas)
input double InpDailyGoal          = 200.0;    // Meta diaria (R$, liquido realizado)

input group "====== 10 | TRAILING ======"
input bool   InpUseTrailing        = true;     // Usar trailing (ativado pelo take que ativa o trailing)
input double InpPullWIN            = 25.0;     // WIN: recuo que fecha (pontos)
input double InpPullWDO            = 0.5;      // WDO: recuo que fecha (pontos)

input group "====== 11 | LIMITES DIARIOS ======"
input bool   InpUseDailyLoss       = true;     // Usar limite de perda diaria (SO bloqueia novas entradas)
input double InpDailyLoss          = 500.0;    // Perda diaria (R$; realizado + flutuante)
input bool   InpUseMaxTrades       = false;    // Usar numero maximo de operacoes por dia
input int    InpMaxTrades          = 60;       // Operacoes por dia

input group "====== 12 | PAINEL ======"
input bool   InpShowPanel          = true;     // Mostrar painel (desligado sozinho no tester sem visual)

input group "====== 13 | TELEMETRIA / CSV ======"
input bool   InpCsv                = true;     // Gravar CSV (eventos, trades e decisoes)

#include <LZ/LZPanelM1Host.mqh>

CLZM1Host g_ui;
bool      g_panelOn = false;

bool   g_hedging = false;
bool   g_isWin = false;
double g_take = 0, g_pull = 0;    // pontos
datetime g_lastBar = 0;
datetime g_waitOpenUntil = 0;
ulong    g_tryTk[64];             // ultima tentativa de fechamento por ticket
datetime g_tryTm[64];
int      g_tryIx = 0;
int      g_revDir = 0;            // inversao pendente: 1 compra, -1 venda
datetime g_revUntil = 0;
datetime g_lastBlockLog = 0;
bool   g_dirty = true;
datetime g_dayKey = 0;
datetime g_lastScan = 0;
double g_dayNet = 0;
int    g_dayTrades = 0;
bool   g_histOk = false;
bool   g_lossLatched = false;
string g_lossGv = "";
string g_shallow = "";            // motivo do topo/fundo raso na ultima vela
string g_lastSigTxt = "-";
string g_lastBlock = "";
string g_stateReason = "Iniciando";
string g_stateLabel = "INICIANDO";
string g_exitTk[64];
int    g_exitIx = 0;

//+------------------------------------------------------------------+
//| CSV                                                              |
//+------------------------------------------------------------------+
string CsvTime(const datetime t) { return TimeToString(t, TIME_DATE | TIME_SECONDS); }

void CsvAppend(const string kind, const string header, const string line)
  {
   if(!InpCsv || MQLInfoInteger(MQL_OPTIMIZATION)) return;
   MqlDateTime t; TimeToStruct(TimeCurrent(), t);
   string f = StringFormat("LZ\\%s\\%s\\%s_%s_%s_%I64d_%04d-%02d.csv", EA_NAME, kind, EA_NAME, kind, _Symbol, InpMagic, t.year, t.mon);
   int h = FileOpen(f, FILE_READ | FILE_WRITE | FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_TXT | FILE_ANSI);
   if(h == INVALID_HANDLE)
     {
      static datetime lastErr = 0;
      if(TimeLocal() - lastErr >= 60) { lastErr = TimeLocal(); PrintFormat("%s | EVENT=CSV_ERROR | File=%s | Err=%d", EA_NAME, f, GetLastError()); }
      return;
     }
   FileSeek(h, 0, SEEK_END);
   if(FileTell(h) == 0) FileWriteString(h, header + "\r\n");
   FileWriteString(h, line + "\r\n");
   FileClose(h);
  }

void Event(const string type, const string reason, const long retcode = 0)
  {
   PrintFormat("%s | EVENT=%s | %s | Retcode=%I64d", EA_NAME, type, reason, retcode);
   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID), ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   int n; double vol; double flt = Floating(n, vol);
   CsvAppend("events",
      "schema_version;server_time;ea_name;ea_version;symbol;timeframe;magic;event_type;reason;bid;ask;equity;balance;daily_pnl;position_count;position_volume;floating;retcode",
      StringFormat("%s;%s;%s;%s;%s;%s;%I64d;%s;%s;%s;%s;%.2f;%.2f;%.2f;%d;%.2f;%.2f;%I64d", CSV_SCHEMA, CsvTime(TimeCurrent()), EA_NAME, EA_VER,
         _Symbol, EnumToString((ENUM_TIMEFRAMES)_Period), InpMagic, type, reason, DoubleToString(bid, _Digits), DoubleToString(ask, _Digits),
         AccountInfoDouble(ACCOUNT_EQUITY), AccountInfoDouble(ACCOUNT_BALANCE), g_dayNet, n, vol, flt, retcode));
  }

void Decision(const string dir, const string decision, const string reason)
  {
   CsvAppend("decisions",
      "schema_version;server_time;ea_name;ea_version;symbol;timeframe;magic;bar_time;candle1_time;direction;decision;reason;bid;ask",
      StringFormat("%s;%s;%s;%s;%s;%s;%I64d;%s;%s;%s;%s;%s;%s;%s", CSV_SCHEMA, CsvTime(TimeCurrent()), EA_NAME, EA_VER, _Symbol,
         EnumToString((ENUM_TIMEFRAMES)_Period), InpMagic, CsvTime(iTime(_Symbol, _Period, 0)), CsvTime(iTime(_Symbol, _Period, QV_COUNT)), dir, decision, reason,
         DoubleToString(SymbolInfoDouble(_Symbol, SYMBOL_BID), _Digits), DoubleToString(SymbolInfoDouble(_Symbol, SYMBOL_ASK), _Digits)));
   PrintFormat("%s | EVENT=SIGNAL | %s | %s | %s", EA_NAME, dir, decision, reason);
  }

//+------------------------------------------------------------------+
//| Posicoes                                                         |
//+------------------------------------------------------------------+
// true e seleciona a posicao se for deste EA
bool SelectMine(const int index, ulong &tk)
  {
   tk = PositionGetTicket(index);
   if(tk == 0) return false;
   return PositionGetString(POSITION_SYMBOL) == _Symbol && PositionGetInteger(POSITION_MAGIC) == InpMagic;
  }

// lucro da posicao selecionada por bid/ask (nao usa POSITION_PROFIT, que na B3 segue o "last")
bool SelectedMoney(double &money)
  {
   bool buy = PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY;
   double px = SymbolInfoDouble(_Symbol, buy ? SYMBOL_BID : SYMBOL_ASK);
   if(px <= 0) return false;
   double vol = PositionGetDouble(POSITION_VOLUME), op = PositionGetDouble(POSITION_PRICE_OPEN);
   if(OrderCalcProfit(buy ? ORDER_TYPE_BUY : ORDER_TYPE_SELL, _Symbol, vol, op, px, money)) return true;
   double ts = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE), tv = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE);
   if(ts <= 0 || tv <= 0) return false;
   money = (buy ? px - op : op - px) / ts * tv * vol;
   return true;
  }

// pontos de lucro da posicao selecionada, por bid/ask
double SelectedPts()
  {
   bool buy = PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY;
   double px = SymbolInfoDouble(_Symbol, buy ? SYMBOL_BID : SYMBOL_ASK), op = PositionGetDouble(POSITION_PRICE_OPEN);
   return NormalizeDouble(buy ? px - op : op - px, _Digits);
  }

double Floating(int &count, double &volume)
  {
   double f = 0; count = 0; volume = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong tk; if(!SelectMine(i, tk)) continue;
      count++; volume += PositionGetDouble(POSITION_VOLUME);
      double m; if(SelectedMoney(m)) f += m;
     }
   return f;
  }

// em conta netting a posicao e unica por simbolo: nao misturar com outro EA/manual
bool ForeignNetting()
  {
   if(g_hedging) return false;
   return PositionSelect(_Symbol) && PositionGetInteger(POSITION_MAGIC) != InpMagic;
  }

bool HasPendingOrder(const ulong posTk = 0)
  {
   for(int i = OrdersTotal() - 1; i >= 0; i--)
     {
      ulong tk = OrderGetTicket(i);
      if(tk == 0) continue;
      if(OrderGetString(ORDER_SYMBOL) != _Symbol || OrderGetInteger(ORDER_MAGIC) != InpMagic) continue;
      if(posTk == 0 || (ulong)OrderGetInteger(ORDER_POSITION_ID) == posTk) return true;
     }
   return false;
  }

//--- estado por posicao, persistido (recarga nao zera)
string GvKey(const string what, const ulong tk)
  { return StringFormat("QV_%s%I64d_%I64u", what, InpMagic, tk); }

double StateGet(const string what, const ulong tk)
  {
   string k = GvKey(what, tk);
   return GlobalVariableCheck(k) ? GlobalVariableGet(k) : 0.0;
  }
void StateSet(const string what, const ulong tk, const double v)
  {
   if(GlobalVariableSet(GvKey(what, tk), v) == 0)
     {
      static datetime last = 0;
      if(TimeCurrent() - last >= 60) { last = TimeCurrent(); Event("ERROR", "GlobalVariableSet " + GvKey(what, tk), GetLastError()); }
     }
  }

// stop da vela 1: maxima (venda) ou minima (compra); a entrada ocorre na vela seguinte a 4a
double StopPrice(const ulong tk)
  {
   double v = StateGet("S", tk);
   if(v > 0) return v;
   int sh = iBarShift(_Symbol, _Period, (datetime)PositionGetInteger(POSITION_TIME));
   if(sh < 0) return 0;
   bool buy = PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY;
   v = buy ? iLow(_Symbol, _Period, sh + QV_COUNT) : iHigh(_Symbol, _Period, sh + QV_COUNT);
   if(v > 0) StateSet("S", tk, v);
   return v;
  }

// take ativa; depois fecha no recuo a partir do melhor preco, sempre com lucro no momento da decisao
bool TrailExit(const ulong tk, const double pts)
  {
   double peak = StateGet("P", tk);
   if(peak <= 0)
     {
      if(pts + 1e-9 < g_take) return false;
      StateSet("P", tk, pts);
      Event("TRAIL_ON", StringFormat("ticket=%I64u lucro=%.2f pts", tk, pts));
      return false;
     }
   if(pts > peak) { StateSet("P", tk, pts); return false; }
   if(pts > peak - g_pull + 1e-9) return false;
   if(pts > 0) return true;
   // gap passou direto para o prejuizo: nao fecha no negativo, espera o take de novo
   StateSet("P", tk, 0);
   Event("TRAIL_RESET", StringFormat("gap alem da entrada ticket=%I64u lucro=%.2f pts", tk, pts));
   return false;
  }

void StatePrune()
  {
   string pre[2] = {"P", "S"};
   for(int i = GlobalVariablesTotal() - 1; i >= 0; i--)
     {
      string n = GlobalVariableName(i);
      for(int j = 0; j < 2; j++)
        {
         string q = StringFormat("QV_%s%I64d_", pre[j], InpMagic);
         if(StringFind(n, q) != 0) continue;
         ulong tk = (ulong)StringToInteger(StringSubstr(n, StringLen(q)));
         if(!PositionSelectByTicket(tk)) GlobalVariableDel(n);
         break;
        }
     }
  }

void ExitRemember(const ulong id, const string why)
  { g_exitTk[g_exitIx] = StringFormat("%I64u|%s", id, why); g_exitIx = (g_exitIx + 1) % 64; }

string ExitRecall(const ulong id)
  {
   string p = StringFormat("%I64u|", id);
   for(int k = 1; k <= 64; k++)
     {
      int i = (g_exitIx - k + 64) % 64;
      if(StringFind(g_exitTk[i], p) == 0) return StringSubstr(g_exitTk[i], StringLen(p));
     }
   return "";
  }

//+------------------------------------------------------------------+
//| Execucao                                                         |
//+------------------------------------------------------------------+
bool RetOk(const uint rc)
  { return rc == TRADE_RETCODE_DONE || rc == TRADE_RETCODE_PLACED || rc == TRADE_RETCODE_DONE_PARTIAL; }

bool TriedRecently(const ulong tk)
  {
   for(int i = 0; i < 64; i++)
      if(g_tryTk[i] == tk && TimeCurrent() - g_tryTm[i] < 2) return true;
   return false;
  }

bool ClosePos(const ulong tk, const string why)
  {
   if(TriedRecently(tk) || HasPendingOrder(tk)) return false;   // ja existe ordem em andamento
   if(!PositionSelectByTicket(tk)) return false;
   bool buy = PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY;
   ulong id = (ulong)PositionGetInteger(POSITION_IDENTIFIER);
   MqlTradeRequest rq; MqlTradeResult rs; ZeroMemory(rq); ZeroMemory(rs);
   rq.action = TRADE_ACTION_DEAL; rq.position = tk; rq.symbol = _Symbol;
   rq.volume = PositionGetDouble(POSITION_VOLUME);
   rq.type   = buy ? ORDER_TYPE_SELL : ORDER_TYPE_BUY;
   rq.price  = SymbolInfoDouble(_Symbol, buy ? SYMBOL_BID : SYMBOL_ASK);
   rq.deviation = (ulong)MathMax(InpDeviation, 0);
   rq.magic = (ulong)InpMagic; rq.type_filling = LZEod_Filling();
   rq.comment = "QV_" + why;
   ExitRemember(id, why);
   g_tryTk[g_tryIx] = tk; g_tryTm[g_tryIx] = TimeCurrent(); g_tryIx = (g_tryIx + 1) % 64;
   ResetLastError();
   bool ok = OrderSend(rq, rs) && RetOk(rs.retcode);
   Event(ok ? "POSITION_CLOSE" : "CLOSE_REJECTED", StringFormat("%s ticket=%I64u err=%d %s", why, tk, ok ? 0 : GetLastError(), rs.comment), rs.retcode);
   return ok;
  }

double NormLot(const double v)
  {
   double mn = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN), mx = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX), st = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
   if(st <= 0) st = 1.0;
   double r = MathFloor(v / st + 1e-9) * st;
   return NormalizeDouble(MathMin(MathMax(r, mn), mx), 2);
  }

bool OpenPos(const bool buy, const double lot)
  {
   MqlTradeRequest rq; MqlTradeResult rs; ZeroMemory(rq); ZeroMemory(rs);
   rq.action = TRADE_ACTION_DEAL; rq.symbol = _Symbol; rq.volume = lot;
   rq.type   = buy ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
   rq.price  = SymbolInfoDouble(_Symbol, buy ? SYMBOL_ASK : SYMBOL_BID);
   rq.deviation = (ulong)MathMax(InpDeviation, 0);
   rq.magic = (ulong)InpMagic; rq.type_filling = LZEod_Filling();
   rq.comment = buy ? "QV_COMPRA" : "QV_VENDA";

   double vmax = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_LIMIT);
   int n; double vol; Floating(n, vol);
   if(vmax > 0 && vol + lot > vmax + 1e-9) { Event("BLOCK", "limite de volume do simbolo"); return false; }
   double mg = 0;
   if(!OrderCalcMargin(rq.type, _Symbol, lot, rq.price, mg))
     {
      if(!MQLInfoInteger(MQL_TESTER)) { Event("BLOCK", "margem nao calculada", GetLastError()); return false; }
     }
   else if(mg > AccountInfoDouble(ACCOUNT_MARGIN_FREE))
     { Event("BLOCK", StringFormat("margem insuficiente: precisa %.2f", mg)); return false; }

   Event("ORDER_SEND", StringFormat("%s lote=%.2f preco=%s", buy ? "BUY" : "SELL", lot, DoubleToString(rq.price, _Digits)));
   g_waitOpenUntil = TimeCurrent() + 5;
   ResetLastError();
   bool ok = OrderSend(rq, rs) && RetOk(rs.retcode);
   if(!ok && rs.retcode != TRADE_RETCODE_TIMEOUT) g_waitOpenUntil = 0;
   Event(ok ? "ORDER_ACCEPTED" : "ORDER_REJECTED", StringFormat("ordem=%I64u deal=%I64u err=%d %s", rs.order, rs.deal, ok ? 0 : GetLastError(), rs.comment), rs.retcode);
   return ok;
  }

//+------------------------------------------------------------------+
//| Historico do dia (reconstruido: recarregar o EA nao zera nada)   |
//+------------------------------------------------------------------+
struct SPos { ulong id; double net; double vin; double vout; bool mine; datetime tout; };

datetime DayStart(const datetime t) { return t - t % 86400; }

void ScanDay()
  {
   datetime now = TimeCurrent();
   datetime d0 = DayStart(now);
   if(d0 != g_dayKey)
     {
      g_dayKey = d0; g_dirty = true;
      g_lossLatched = GlobalVariableCheck(g_lossGv) && (datetime)GlobalVariableGet(g_lossGv) == d0;
      Event("DAY_RESET", CsvTime(d0));
     }
   // releitura periodica: cobre eventos perdidos durante desconexao
   if(!g_dirty && now - g_lastScan < 10) return;
   g_lastScan = now;
   // janela recuada: entradas de dias anteriores que fecham hoje
   g_histOk = HistorySelect(d0 - 10 * 86400, now + 86400);
   if(!g_histOk) return;
   g_dirty = false;
   SPos p[]; int np = 0; g_dayTrades = 0; g_dayNet = 0;
   int nd = HistoryDealsTotal();
   for(int i = 0; i < nd; i++)
     {
      ulong d = HistoryDealGetTicket(i);
      if(d == 0 || HistoryDealGetString(d, DEAL_SYMBOL) != _Symbol) continue;
      long ty = HistoryDealGetInteger(d, DEAL_TYPE);
      if(ty != DEAL_TYPE_BUY && ty != DEAL_TYPE_SELL) continue;
      ulong id = (ulong)HistoryDealGetInteger(d, DEAL_POSITION_ID);
      bool in = HistoryDealGetInteger(d, DEAL_ENTRY) == DEAL_ENTRY_IN;
      bool magicOk = HistoryDealGetInteger(d, DEAL_MAGIC) == InpMagic;
      int k = -1;
      for(int j = np - 1; j >= 0; j--) if(p[j].id == id) { k = j; break; }
      if(k < 0)
        {
         ArrayResize(p, np + 1, 256); k = np++;
         p[k].id = id; p[k].net = 0; p[k].vin = 0; p[k].vout = 0; p[k].tout = 0; p[k].mine = magicOk;
        }
      double v = HistoryDealGetDouble(d, DEAL_VOLUME);
      datetime t = (datetime)HistoryDealGetInteger(d, DEAL_TIME);
      p[k].net += HistoryDealGetDouble(d, DEAL_PROFIT) + HistoryDealGetDouble(d, DEAL_COMMISSION)
                + HistoryDealGetDouble(d, DEAL_SWAP) + HistoryDealGetDouble(d, DEAL_FEE);
      if(in) { if(p[k].vin == 0 && p[k].mine && t >= d0) g_dayTrades++; p[k].vin += v; }
      else   { p[k].vout += v; p[k].tout = t; }
     }
   // apenas posicoes totalmente fechadas hoje
   for(int i = 0; i < np; i++)
      if(p[i].mine && p[i].tout >= d0 && p[i].vout + 1e-9 >= p[i].vin) g_dayNet += p[i].net;
  }

//+------------------------------------------------------------------+
//| Gerenciamento (a cada tick, independe de entrada)                |
//+------------------------------------------------------------------+
void CheckDailyLoss()
  {
   if(!InpUseDailyLoss || !g_histOk || g_lossLatched) return;
   int n; double v; double f = Floating(n, v);
   if(g_dayNet + f > -InpDailyLoss) return;
   g_lossLatched = true;
   GlobalVariableSet(g_lossGv, (double)g_dayKey);
   Event("KILL_SWITCH", StringFormat("perda diaria: realizado=%.2f flutuante=%.2f limite=%.2f", g_dayNet, f, InpDailyLoss));
  }

void Manage()
  {
   MqlTick q;
   if(!SymbolInfoTick(_Symbol, q) || q.bid <= 0 || q.ask <= 0) return;   // bid == ask e normal na B3: nao pode travar a saida
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong tk; if(!SelectMine(i, tk)) continue;
      bool buy = PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY;
      double pts = SelectedPts();
      double sl = StopPrice(tk);
      double m = 0, vol = PositionGetDouble(POSITION_VOLUME);
      if((InpUseTakeMoney || InpUseStopMoney) && (vol <= 0 || !SelectedMoney(m))) vol = 0;
      double perC = vol > 0 ? m / vol : 0;
      if(InpUseTakePoints && pts + 1e-9 >= (g_isWin ? InpFixTakeWIN : InpFixTakeWDO)) { ClosePos(tk, "TAKE_PONTOS"); continue; }
      if(InpUseTakeMoney && vol > 0 && perC + 1e-9 >= InpFixTakeMoney) { ClosePos(tk, "TAKE_DINHEIRO"); continue; }
      if(InpUseTrailing && TrailExit(tk, pts)) { ClosePos(tk, "TRAILING"); continue; }
      if(InpUseStopPoints && pts - 1e-9 <= -(g_isWin ? InpStopPointsWIN : InpStopPointsWDO)) { ClosePos(tk, "STOP_PONTOS"); continue; }
      if(InpUseStopMoney && vol > 0 && perC - 1e-9 <= -InpStopMoney) { ClosePos(tk, "STOP_DINHEIRO"); continue; }
      if(InpUseStopLoss && sl > 0 && (buy ? q.bid <= sl : q.ask >= sl)) ClosePos(tk, "STOP_VELA1");
     }
  }

//+------------------------------------------------------------------+
//| Porta de entrada: devolve o motivo do bloqueio ou ""             |
//+------------------------------------------------------------------+
string BlockReason()
  {
   if(g_ui.Paused()) return "Pausa do usuario";
   if(!TerminalInfoInteger(TERMINAL_TRADE_ALLOWED) || !MQLInfoInteger(MQL_TRADE_ALLOWED)) return "Algo Trading desligado";
   if(!AccountInfoInteger(ACCOUNT_TRADE_ALLOWED) || !AccountInfoInteger(ACCOUNT_TRADE_EXPERT)) return "Conta nao permite EA";
   if(!MQLInfoInteger(MQL_TESTER) && !TerminalInfoInteger(TERMINAL_CONNECTED)) return "Sem conexao";
   if(SymbolInfoInteger(_Symbol, SYMBOL_TRADE_MODE) != SYMBOL_TRADE_MODE_FULL) return "Simbolo sem negociacao";
   if(!g_histOk) return "Historico indisponivel";
   if(LZEod_NoNewEntries()) return "Fim do dia (B3)";
   int now = LZEod_MinutoDoDia();
   if(now < InpStartHour * 60 + InpStartMinute || now >= InpEndHour * 60 + InpEndMinute) return "Fora do horario";
   if(g_lossLatched) return "Limite de perda diaria";
   if(InpUseDailyGoal && g_dayNet >= InpDailyGoal) return "Meta diaria atingida";
   if(InpUseMaxTrades && g_dayTrades >= InpMaxTrades) return "Maximo de operacoes do dia";
   if(ForeignNetting()) return "Posicao de outro EA/manual no ativo";
   if(TimeCurrent() < g_waitOpenUntil || HasPendingOrder()) return "Ordem em andamento";
   MqlTick tk;
   if(!SymbolInfoTick(_Symbol, tk) || tk.bid <= 0 || tk.ask <= 0 || tk.ask < tk.bid) return "Cotacao invalida ou leilao";
   return "";
  }

//+------------------------------------------------------------------+
//| Sinal (so velas fechadas): 1 compra, -1 venda, 0 nada            |
//| Vela 1 = shift 4; vela 4 = shift 1                               |
//+------------------------------------------------------------------+
int CheckDir(const MqlRates &r[], const int dir)
  {
   // corpo na direcao do extremo, espelhado: maior valor = mais extremo
   double b[]; int n = ArraySize(r);
   ArrayResize(b, n);
   for(int i = 0; i < n; i++)
      b[i] = dir < 0 ? MathMax(r[i].open, r[i].close) : -MathMin(r[i].open, r[i].close);
   int v1 = QV_COUNT - 1;                          // r[0] = ultima vela fechada
   if(InpFirstColor && (dir < 0 ? r[v1].close >= r[v1].open : r[v1].close <= r[v1].open)) return 0;
   int pv = v1;
   if(b[v1 + 1] >= b[v1])
     {
      // extremo na vela anterior: so vale se ela nao for do sentido (senao ela mesma era a vela 1)
      if(!InpPivotPrev) { if(b[v1 + 1] > b[v1]) return 0; }
      else if(dir < 0 ? r[v1 + 1].close < r[v1 + 1].open : r[v1 + 1].close > r[v1 + 1].open) return 0;
      else pv = v1 + 1;
     }
   for(int i = pv + 1; i <= v1 + InpLookback; i++) if(b[i] > b[pv] + _Point * 0.1) return 0;
   for(int i = 0; i < v1; i++)                     if(b[i] > b[pv] + _Point * 0.1) return 0;   // perdeu o topo/fundo
   if(InpNetDirection && (dir < 0 ? r[0].close >= r[v1].open : r[0].close <= r[v1].open)) return 0;
   // raso: do corpo do topo/fundo ate o fechamento da 4a vela, contra a amplitude media (vela 1 + anteriores)
   double avg = 0;
   for(int i = v1; i <= v1 + InpLookback; i++) avg += r[i].high - r[i].low;
   avg /= InpLookback + 1;
   double depth = 0;
   for(int i = pv; i <= v1 + InpLookback; i++)
      depth = MathMax(depth, b[pv] - (dir < 0 ? MathMin(r[i].open, r[i].close) : -MathMax(r[i].open, r[i].close)));
   double move = dir < 0 ? b[pv] - r[0].close : r[0].close + b[pv];
   depth = MathMax(depth, move);               // esticado antes OU depois do topo/fundo
   if(InpUseMinDepth && depth + _Point * 0.1 < InpMinDepth * avg)
     {
      g_shallow = StringFormat("%s;%s pouco esticado: %.2f pts, minimo %.2f", dir < 0 ? "SELL" : "BUY", dir < 0 ? "topo" : "fundo", depth, InpMinDepth * avg);
      return 0;
     }
   if(InpUseMinMove && move + _Point * 0.1 < InpMinMove * avg)
     {
      g_shallow = StringFormat("%s;%s raso: andou %.2f pts, minimo %.2f", dir < 0 ? "SELL" : "BUY", dir < 0 ? "topo" : "fundo", move, InpMinMove * avg);
      return 0;
     }
   return dir;
  }

int Signal()
  {
   MqlRates r[]; ArraySetAsSeries(r, true);
   int need = QV_COUNT + InpLookback + 1;
   if(CopyRates(_Symbol, _Period, 1, need, r) != need)
     { Event("ERROR", "velas insuficientes", GetLastError()); return 0; }
   int s = InpAllowSell ? CheckDir(r, -1) : 0;
   int b = InpAllowBuy ? CheckDir(r, 1) : 0;
   if(s != 0 && b != 0) { Event("BLOCK", "sinal duplo ambiguo"); return 0; }
   return s + b;
  }

// direcao das posicoes do EA: 1, -1, 2 (misturado) ou 0
int MyDirection()
  {
   int d = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong tk; if(!SelectMine(i, tk)) continue;
      int k = PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY ? 1 : -1;
      if(d == 0) d = k; else if(d != k) d = 2;
     }
   return d;
  }

void CloseForReverse()
  {
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     { ulong tk; if(SelectMine(i, tk)) ClosePos(tk, "INVERSAO"); }
  }

void Enter(const int dir, const string why)
  {
   bool ok = OpenPos(dir > 0, NormLot(InpLot));
   Decision(dir > 0 ? "BUY" : "SELL", ok ? "ENTER" : "REJECTED", why);
  }

void OnNewBar()
  {
   datetime t0 = iTime(_Symbol, _Period, 0);
   if(t0 <= 0 || t0 == g_lastBar) return;
   g_lastBar = t0;
   g_shallow = "";
   int dir = Signal();
   if(dir == 0)
     {
      int k = StringFind(g_shallow, ";");
      if(k > 0) Decision(StringSubstr(g_shallow, 0, k), "BLOCK", StringSubstr(g_shallow, k + 1));
      return;
     }
   string d = dir > 0 ? "BUY" : "SELL";
   g_lastSigTxt = (dir > 0 ? "COMPRA " : "VENDA ") + TimeToString(t0, TIME_MINUTES);
   // a 4a vela fechou em outro dia: nao entra na abertura com sinal velho
   if(DayStart(t0) != DayStart(iTime(_Symbol, _Period, 1))) { Decision(d, "BLOCK", "sinal do dia anterior"); return; }
   string block = BlockReason();
   if(block != "") { Decision(d, "BLOCK", block); return; }
   int n; double v; Floating(n, v);
   if(n == 0) { Enter(dir, "4 velas"); return; }
   if(InpNewSignal == QV_OPEN && g_hedging)
     {
      if(n >= InpMaxPositions) { Decision(d, "BLOCK", "maximo de operacoes juntas"); return; }
      Enter(dir, "4 velas (adicional)"); return;
     }
   if(InpNewSignal == QV_REVERSE && MyDirection() == -dir)
     {
      g_revDir = dir; g_revUntil = TimeCurrent() + 10;
      Decision(d, "REVERSE", "fechar e inverter");
      CloseForReverse();
      return;
     }
   Decision(d, "BLOCK", "operacao aberta");
  }

void ProcessReverse()
  {
   if(g_revDir == 0) return;
   if(TimeCurrent() > g_revUntil) { Decision(g_revDir > 0 ? "BUY" : "SELL", "BLOCK", "inversao expirou"); g_revDir = 0; return; }
   if(MyDirection() == -g_revDir) { CloseForReverse(); return; }
   int dir = g_revDir;
   int n; double v; Floating(n, v);
   if(n > 0) { g_revDir = 0; return; }
   if(BlockReason() != "") return;                 // tenta de novo ate expirar
   g_revDir = 0;
   Enter(dir, "4 velas (inversao)");
  }

//+------------------------------------------------------------------+
//| Painel                                                           |
//+------------------------------------------------------------------+
void UpdateState(const string block)
  {
   int n; double v; Floating(n, v);
   g_stateLabel = n > 0 ? "POSICIONADO" : (block != "" ? "BLOQUEADO" : "AGUARDANDO");
   g_stateReason = block != "" ? block : (n > 0 ? "Operacao aberta: aguardando take/trailing" : "Aguardando topo ou fundo com 4 velas");
   if(block != g_lastBlock && TimeCurrent() - g_lastBlockLog >= 5)
     {
      g_lastBlock = block; g_lastBlockLog = TimeCurrent();
      Event(block == "" ? "MARKET_STATE" : "BLOCK", block == "" ? "liberado" : block);
     }
  }

void Draw()
  {
   if(!g_panelOn) return;
   g_ui.SetState(g_stateLabel, g_stateLabel == "BLOQUEADO" ? LZM1_WARN : LZM1_PROFIT, g_stateReason);
   int n; double v; double f = Floating(n, v);
   g_ui.SetFloating(f);
   string pos = "-", trail = "-";
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong tk; if(!SelectMine(i, tk)) continue;
      double pk = StateGet("P", tk);
      string tg = InpUseTakePoints ? StringFormat("%.1f pts", g_isWin ? InpFixTakeWIN : InpFixTakeWDO)
                : (InpUseTakeMoney ? StringFormat("R$%g", InpFixTakeMoney) : StringFormat("%.1f pts", g_take));
      pos = StringFormat("%.1f / %s", SelectedPts(), tg);
      trail = !InpUseTrailing ? "DESLIGADO" : pk > 0 ? StringFormat("sai em +%.1f pts", pk - g_pull) : "aguarda take";
      break;
     }
   g_ui.BeginModule("QUATRO VELAS");
   g_ui.Row("Ativo / TF", (g_isWin ? "WIN " : "WDO ") + StringSubstr(EnumToString((ENUM_TIMEFRAMES)_Period), 7));
   g_ui.Row("Ultimo sinal", g_lastSigTxt);
   g_ui.Row("Posicoes", StringFormat("%d (%.0f contr.)", n, v));
   g_ui.Row("Lucro / take", pos, f >= 0 ? LZM1_PROFIT : LZM1_LOSS);
   g_ui.Row("Trailing", trail);
   g_ui.Row("Operacoes hoje", InpUseMaxTrades ? StringFormat("%d / %d", g_dayTrades, InpMaxTrades) : IntegerToString(g_dayTrades));
   g_ui.Row("Limite diario", InpUseDailyLoss ? StringFormat("-%.2f%s", InpDailyLoss, g_lossLatched ? " ATINGIDO" : "") : "DESLIGADO",
            (g_lossLatched || !InpUseDailyLoss) ? LZM1_WARN : LZM1_TEXT);
   string sl = (InpUseStopLoss ? "VELA1 " : "") + (InpUseStopPoints ? StringFormat("%gpts ", g_isWin ? InpStopPointsWIN : InpStopPointsWDO) : "")
             + (InpUseStopMoney ? StringFormat("R$%g", InpStopMoney) : "");
   g_ui.Row("Stop loss", sl == "" ? "SEM SL" : sl, sl == "" ? LZM1_WARN : LZM1_TEXT);
   g_ui.Refresh();
  }

//+------------------------------------------------------------------+
//| Ciclo principal                                                  |
//+------------------------------------------------------------------+
void Cycle()
  {
   ScanDay();
   CheckDailyLoss();
   if(LZEod_Tick(InpMagic, InpMagic, InpDeviation)) { g_revDir = 0; UpdateState("Fechamento do dia (B3)"); return; }
   Manage();
   OnNewBar();
   ProcessReverse();
   UpdateState(BlockReason());
  }

int Fail(const string msg)
  {
   Print(EA_NAME, " | EVENT=INIT_FAILED | ", msg);
   return INIT_PARAMETERS_INCORRECT;
  }

int OnInit()
  {
   if(InpMagic <= 0) return Fail("Magic deve ser > 0");
   string s3 = StringSubstr(_Symbol, 0, 3);
   g_isWin = (s3 == "WIN");
   if(!g_isWin && s3 != "WDO") return Fail("use em WIN ou WDO");
   g_take = g_isWin ? InpTakeWIN : InpTakeWDO;
   g_pull = g_isWin ? InpPullWIN : InpPullWDO;
   if(InpUseTrailing && (g_take <= 0 || g_pull <= 0)) return Fail("trailing ligado: take que ativa e recuo devem ser maiores que 0");
   if(InpUseTrailing && g_pull >= g_take)
      Print(EA_NAME, " | AVISO | recuo (", g_pull, ") >= take que ativa (", g_take, "): so fecha quando o melhor lucro passar do recuo");
   if(InpLookback < 2) return Fail("velas anteriores deve ser >= 2");
   if(InpUseMinDepth && InpMinDepth <= 0) return Fail("filtro de esticado ligado com valor invalido");
   if(InpUseStopPoints && (g_isWin ? InpStopPointsWIN : InpStopPointsWDO) <= 0) return Fail("stop em pontos ligado com valor invalido");
   if(InpUseStopMoney && InpStopMoney <= 0) return Fail("stop em dinheiro ligado com valor invalido");
   if(InpUseTakePoints && (g_isWin ? InpFixTakeWIN : InpFixTakeWDO) <= 0) return Fail("take em pontos ligado com valor invalido");
   if(InpUseTakeMoney && InpFixTakeMoney <= 0) return Fail("take em dinheiro ligado com valor invalido");
   if(!InpUseTrailing && !InpUseTakePoints && !InpUseTakeMoney) return Fail("ligue trailing ou um take fixo (sem saida no lucro)");
   if(InpUseMinMove && InpMinMove <= 0) return Fail("filtro de raso ligado com valor invalido");
   if(!InpAllowBuy && !InpAllowSell) return Fail("compra e venda desligadas");
   if(InpNewSignal == QV_OPEN && InpMaxPositions < 1) return Fail("maximo de operacoes juntas deve ser >= 1");
   if(InpLot <= 0 || InpLot + 1e-9 < SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN)) return Fail("contratos menor que o minimo do simbolo");
   if(InpUseDailyLoss && InpDailyLoss <= 0) return Fail("perda diaria ligada com valor invalido");
   if(InpUseDailyGoal && InpDailyGoal <= 0) return Fail("meta diaria ligada com valor invalido");
   if(InpUseMaxTrades && InpMaxTrades < 1) return Fail("maximo de operacoes invalido");

   g_hedging = AccountInfoInteger(ACCOUNT_MARGIN_MODE) == ACCOUNT_MARGIN_MODE_RETAIL_HEDGING;
   if(!g_hedging && InpNewSignal == QV_OPEN) PrintFormat("%s | EVENT=WARNING | Conta netting: novo sinal sera ignorado com operacao aberta", EA_NAME);
   ArrayInitialize(g_tryTk, 0); ArrayInitialize(g_tryTm, 0);
   g_lossGv = StringFormat("QV_D%I64d_%s", InpMagic, _Symbol);
   if(!MQLInfoInteger(MQL_TESTER)) StatePrune();
   g_dirty = true; g_dayKey = 0; g_revDir = 0; g_waitOpenUntil = 0;
   ScanDay();
   g_lastBar = iTime(_Symbol, _Period, 0);         // nao entra em sinal de vela que ja abriu

   g_panelOn = InpShowPanel && (!MQLInfoInteger(MQL_TESTER) || MQLInfoInteger(MQL_VISUAL_MODE));
   if(g_panelOn) g_ui.Init(EA_NAME, "v" + EA_VER, InpMagic, InpMagic, InpDeviation);
   EventSetTimer(MQLInfoInteger(MQL_TESTER) ? 30 : 1);

   Event("INIT", StringFormat("conta=%s tf=%s compra=%s venda=%s anteriores=%d topo_vela_anterior=%s cor_vela1=%s saldo=%s raso=%s(%.2f) novo_sinal=%s max_juntas=%d",
         g_hedging ? "hedging" : "netting", EnumToString((ENUM_TIMEFRAMES)_Period), InpAllowBuy ? "on" : "off", InpAllowSell ? "on" : "off", InpLookback,
         InpPivotPrev ? "on" : "off", InpFirstColor ? "on" : "off", InpNetDirection ? "on" : "off", InpUseMinMove ? "on" : "off", InpMinMove, EnumToString(InpNewSignal), InpMaxPositions));
   Event("INIT", StringFormat("horario=%02d:%02d-%02d:%02d eod=%s %02d:%02d fecha=%s desvio=%d lote=%.2f", InpStartHour, InpStartMinute, InpEndHour, InpEndMinute,
         InpEodAtivo ? "on" : "off", InpEodHora, InpEodMinuto, InpEodFechaPosicoes ? "on" : "off", InpDeviation, InpLot));
   Event("INIT", StringFormat("SL=%s take=%.2f recuo=%.2f perda_dia=%s(%.2f) meta=%s(%.2f) max_ops=%s(%d)", InpUseStopLoss ? "on" : "off", g_take, g_pull,
         InpUseDailyLoss ? "on" : "off", InpDailyLoss, InpUseDailyGoal ? "on" : "off", InpDailyGoal, InpUseMaxTrades ? "on" : "off", InpMaxTrades));
   Event("INIT", StringFormat("esticado=%s(%.2f) trailing=%s take_fixo_pts=%s(%.2f) take_fixo_R$=%s(%.2f) stop_pts=%s(%.2f) stop_R$=%s(%.2f)",
         InpUseMinDepth ? "on" : "off", InpMinDepth, InpUseTrailing ? "on" : "off", InpUseTakePoints ? "on" : "off", g_isWin ? InpFixTakeWIN : InpFixTakeWDO,
         InpUseTakeMoney ? "on" : "off", InpFixTakeMoney, InpUseStopPoints ? "on" : "off", g_isWin ? InpStopPointsWIN : InpStopPointsWDO,
         InpUseStopMoney ? "on" : "off", InpStopMoney));
   Event("INIT", StringFormat("simbolo: tick=%g valor_tick=%g vol_min=%g passo=%g vol_max=%g", SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE),
         SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE), SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN),
         SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP), SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX)));
   return INIT_SUCCEEDED;
  }

void OnDeinit(const int reason)
  {
   EventKillTimer();
   Event("DEINIT", "motivo=" + IntegerToString(reason));
   if(g_panelOn) g_ui.Destroy();
  }

void OnTick() { if(g_panelOn) g_ui.PollTester(); Cycle(); Draw(); }

void OnTimer()
  {
   // sem tick (leilao/pausa): so gerencia historico, fim do dia e painel
   ScanDay();
   LZEod_Tick(InpMagic, InpMagic, InpDeviation);
   static datetime lastPrune = 0;
   if(TimeLocal() - lastPrune >= 300) { lastPrune = TimeLocal(); StatePrune(); }
   Draw();
  }

void OnChartEvent(const int id, const long &lparam, const double &dparam, const string &sparam)
  { if(g_panelOn) g_ui.OnChartEvent(id, sparam); }

//+------------------------------------------------------------------+
//| Trades                                                           |
//+------------------------------------------------------------------+
void WriteTrade(const ulong pid)
  {
   if(!HistorySelectByPosition(pid)) return;
   int nd = HistoryDealsTotal();
   double vin = 0, vout = 0, pin = 0, pout = 0, gross = 0, comm = 0, swp = 0, fee = 0;
   datetime tin = 0, tout = 0; string dir = "", cm = ""; long reason = -1; bool mine = false; int outs = 0;
   for(int i = 0; i < nd; i++)
     {
      ulong d = HistoryDealGetTicket(i);
      if(d == 0) continue;
      double v = HistoryDealGetDouble(d, DEAL_VOLUME), px = HistoryDealGetDouble(d, DEAL_PRICE);
      gross += HistoryDealGetDouble(d, DEAL_PROFIT); comm += HistoryDealGetDouble(d, DEAL_COMMISSION);
      swp += HistoryDealGetDouble(d, DEAL_SWAP); fee += HistoryDealGetDouble(d, DEAL_FEE);
      if(HistoryDealGetInteger(d, DEAL_ENTRY) == DEAL_ENTRY_IN)
        {
         if(tin == 0)
           {
            tin = (datetime)HistoryDealGetInteger(d, DEAL_TIME); cm = HistoryDealGetString(d, DEAL_COMMENT);
            dir = HistoryDealGetInteger(d, DEAL_TYPE) == DEAL_TYPE_BUY ? "BUY" : "SELL";
            mine = HistoryDealGetInteger(d, DEAL_MAGIC) == InpMagic;
           }
         vin += v; pin += v * px;
        }
      else
        { vout += v; pout += v * px; outs++; tout = (datetime)HistoryDealGetInteger(d, DEAL_TIME); reason = HistoryDealGetInteger(d, DEAL_REASON); }
     }
   if(!mine || vin <= 0 || vout + 1e-9 < vin) return;
   string why = ExitRecall(pid);
   if(why == "") why = reason == DEAL_REASON_EXPERT ? "EOD_OU_PAINEL" : (reason == DEAL_REASON_SO ? "EMERGENCY" : "MANUAL_OU_SERVIDOR");
   MqlDateTime t; TimeToStruct(tin, t);
   CsvAppend("trades",
      "schema_version;trade_id;ea_name;ea_version;symbol;timeframe;magic;direction;entry_time;exit_time;duration_sec;volume;entry_price;exit_price;"
      "gross_profit;commission;swap;fee;net_profit;exit_reason;deal_reason;exit_deals;day_of_week;account_currency;comment",
      StringFormat("%s;%I64u;%s;%s;%s;%s;%I64d;%s;%s;%s;%d;%.2f;%s;%s;%.2f;%.2f;%.2f;%.2f;%.2f;%s;%s;%d;%d;%s;%s", CSV_SCHEMA, pid, EA_NAME, EA_VER,
         _Symbol, EnumToString((ENUM_TIMEFRAMES)_Period), InpMagic, dir, CsvTime(tin), CsvTime(tout), (int)(tout - tin), vin, DoubleToString(pin / vin, _Digits),
         DoubleToString(pout / vout, _Digits), gross, comm, swp, fee, gross + comm + swp + fee, why, EnumToString((ENUM_DEAL_REASON)reason), outs,
         t.day_of_week, AccountInfoString(ACCOUNT_CURRENCY), cm));
   PrintFormat("%s | EVENT=TRADE_CLOSED | id=%I64u %s liquido=%.2f motivo=%s", EA_NAME, pid, dir, gross + comm + swp + fee, why);
  }

void OnTradeTransaction(const MqlTradeTransaction &tr, const MqlTradeRequest &rq, const MqlTradeResult &rs)
  {
   if(tr.type != TRADE_TRANSACTION_DEAL_ADD || tr.symbol != _Symbol) return;
   g_dirty = true;
   if(!HistoryDealSelect(tr.deal)) return;
   if(HistoryDealGetInteger(tr.deal, DEAL_ENTRY) == DEAL_ENTRY_IN)
     {
      if(HistoryDealGetInteger(tr.deal, DEAL_MAGIC) != InpMagic) return;
      g_waitOpenUntil = 0;
      Event("POSITION_OPEN", StringFormat("id=%I64d vol=%.2f preco=%s", HistoryDealGetInteger(tr.deal, DEAL_POSITION_ID),
            tr.volume, DoubleToString(tr.price, _Digits)));
     }
   else WriteTrade((ulong)HistoryDealGetInteger(tr.deal, DEAL_POSITION_ID));
  }
//+------------------------------------------------------------------+
