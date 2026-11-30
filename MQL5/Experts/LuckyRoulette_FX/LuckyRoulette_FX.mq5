//+------------------------------------------------------------------+
//|                                             LuckyRoulette_FX.mq5 |
//| EA de entradas por IMPULSO (sorteio) para forex e metais.        |
//| Nao ha vantagem estatistica na entrada: e um experimento/placebo.|
//| SEM Stop Loss por padrao e sem fechamento por horario: a posicao |
//| perdedora fica aberta ate o alvo, podendo atravessar a noite e o |
//| fim de semana (swap, gap e margem).                              |
//| Sem martingale, sem recuperacao, sem dobrar lote.                |
//| Somente ASCII.                                                   |
//+------------------------------------------------------------------+
#property copyright "LZ Trading"
#property version   "1.00"
#property description "LuckyRoulette - entradas por impulso sorteadas (forex)"

#define EA_NAME "LuckyRoulette_FX"
#define EA_VER  "1.00"
#define CSV_SCHEMA "LRFX1"

enum ENUM_LR_UNIT
  {
   LR_MONEY  = 0, // Moeda (por 0.01 lote)
   LR_POINTS = 1  // Pontos do MT5 (point do simbolo)
  };

input group "====== 01 | IDENTIFICACAO ======"
input long   InpMagic              = 26112401; // Magic (um por instancia/grafico)

input group "====== 02 | SIMBOLO E TIMEFRAME ======"
input ENUM_TIMEFRAMES InpTF        = PERIOD_M1; // Vela observada (vela ATIVA, intrabar; simbolo = o do grafico)

input group "====== 03 | ROLETA (ENTRADA) ======"
input int    InpSpinMinSec         = 5;        // Giro: intervalo minimo (segundos)
input int    InpSpinMaxSec         = 20;       // Giro: intervalo maximo (segundos)
input double InpEntryChance        = 40.0;     // Chance de entrar em cada giro (%)
input int    InpWeightImpulse      = 35;       // Peso do humor IMPULSIVO (cara ou coroa)
input int    InpWeightWave         = 45;       // Peso do humor ONDA (a favor da vela ativa)
input int    InpWeightStubborn     = 20;       // Peso do humor TEIMOSO (contra a vela ativa)
input long   InpSeed               = 0;        // Semente do sorteio (0 = nova a cada inicio; outro valor = reproduzivel)

input group "====== 04 | FILTROS ======"
input bool   InpUseSpreadFilter    = true;     // Usar filtro de spread
input int    InpMaxSpreadPoints    = 30;       // Spread maximo (pontos do MT5)

input group "====== 05 | HORARIOS (SERVIDOR) ======"
input bool   InpUseHours           = true;     // Usar janela de entradas (pode virar a meia-noite)
input int    InpStartHour          = 1;        // Inicio das entradas: hora
input int    InpStartMinute        = 5;        // Inicio das entradas: minuto
input int    InpEndHour            = 23;       // Fim das entradas: hora
input int    InpEndMinute          = 30;       // Fim das entradas: minuto
input bool   InpUseFridayCut       = true;     // Sexta: parar novas entradas mais cedo (nao fecha posicoes)
input int    InpFridayHour         = 21;       // Sexta: hora do corte
input int    InpFridayMinute       = 0;        // Sexta: minuto do corte
input bool   InpUseFridayClose     = false;    // Sexta: FECHAR tudo no horario (pode fechar NO PREJUIZO)
input int    InpFridayCloseHour    = 23;       // Sexta: hora do fechamento
input int    InpFridayCloseMinute  = 0;        // Sexta: minuto do fechamento
input bool   InpUseDailyClose      = false;    // Todo dia: FECHAR tudo no horario (pode fechar NO PREJUIZO)
input int    InpDailyCloseHour     = 23;       // Todo dia: hora do fechamento
input int    InpDailyCloseMinute   = 40;       // Todo dia: minuto do fechamento

input group "====== 06 | EXECUCAO ======"
input int    InpDeviation          = 30;       // Desvio maximo (pontos do MT5)
input double InpCommissionLot      = 7.0;      // Comissao ida+volta por 1 lote (moeda; 0 = conta sem comissao)

input group "====== 07 | GESTAO DE RISCO ======"
input double InpLotMin             = 0.01;     // Lote sorteado: minimo (lotes)
input double InpLotMax             = 0.01;     // Lote sorteado: maximo (lotes)
input int    InpMaxPositions       = 1;        // Posicoes simultaneas (acima de 1 so em conta hedging)
input bool   InpUseLossStreak      = true;     // Usar pausa por perdas seguidas
input int    InpLossStreakCount    = 4;        // Perdas seguidas que disparam a pausa
input int    InpLossStreakMinutes  = 30;       // Duracao da pausa (minutos)

input group "====== 08 | STOP LOSS (desativado) ======"
input bool   InpUseStopLoss        = false;    // Usar Stop Loss por posicao
input double InpStopLossMoney      = 10.0;     // Stop por 0.01 lote (moeda; virtual, por bid/ask)

input group "====== 09 | PROFIT / ALVO ======"
input ENUM_LR_UNIT InpTargetUnit    = LR_MONEY; // Unidade do alvo: moeda ou pontos
input double InpTargetMin          = 1.0;      // Alvo sorteado: minimo por 0.01 lote (moeda, liquido)
input double InpTargetMax          = 4.0;     // Alvo sorteado: maximo por 0.01 lote (moeda, liquido)
input double InpTargetMinPts       = 100.0;     // Alvo sorteado: minimo (pontos, bruto)
input double InpTargetMaxPts       = 400.0;    // Alvo sorteado: maximo (pontos, bruto)
input bool   InpUseDailyGoal       = false;    // Usar meta diaria (bloqueia novas entradas)
input double InpDailyGoal          = 50.0;    // Meta diaria (moeda, liquido realizado)

input group "====== 10 | GERENCIAMENTO DE POSICAO ======"
input ENUM_LR_UNIT InpProfitUnit    = LR_MONEY; // Unidade de embolso, trava e tempo no lucro
input bool   InpUseCashOut         = true;     // Saida por impulso SO NO LUCRO
input double InpCashOutMin         = 0.6;      // Lucro minimo por 0.01 lote para o impulso (moeda)
input double InpCashOutMinPts      = 60.0;     // Lucro minimo para o impulso (pontos)
input double InpCashOutChance      = 10.0;     // Chance por giro de embolsar o lucro (%)
input bool   InpUseProfitLock      = true;     // Trava de lucro: fecha se devolver parte do pico (SO NO LUCRO)
input double InpLockArm            = 1.5;     // Trava: arma com este lucro por 0.01 lote (moeda)
input double InpLockArmPts         = 150.0;     // Trava: arma com este lucro (pontos)
input double InpLockGiveback       = 40.0;     // Trava: devolucao do pico que fecha (%)
input double InpLockFloor          = 0.6;      // Trava: nunca fecha com menos que isto por 0.01 lote (moeda)
input double InpLockFloorPts       = 60.0;     // Trava: nunca fecha com menos que isto (pontos)
input bool   InpUseProfitTime      = true;     // Tempo no lucro: fecha SO NO LUCRO quem nao armou a trava
input double InpProfitTimeMin      = 0.6;      // Tempo no lucro: lucro minimo por 0.01 lote (moeda)
input double InpProfitTimeMinPts   = 60.0;     // Tempo no lucro: lucro minimo (pontos)
input int    InpProfitTimeSec      = 45;       // Tempo no lucro: segundos seguidos acima do minimo
input bool   InpUseMindChange      = false;    // Mudar de ideia: pode fechar NO PREJUIZO
input double InpMindChangeChance   = 3.0;      // Chance por giro de mudar de ideia (%)
input bool   InpUseMaxTime         = false;    // Tempo maximo sorteado: pode fechar NO PREJUIZO
input int    InpMaxTimeMinSec      = 60;       // Tempo maximo: minimo (segundos)
input int    InpMaxTimeMaxSec      = 600;      // Tempo maximo: maximo (segundos)

input group "====== 11 | LIMITES DIARIOS ======"
input bool   InpUseDailyLoss       = true;     // Usar limite de perda diaria (bloqueia novas entradas)
input double InpDailyLoss          = 30.0;    // Perda diaria (moeda; realizado + flutuante)
input bool   InpDailyLossClose     = false;    // Ao bater a perda diaria, fechar tambem as posicoes abertas
input bool   InpUseMaxTrades       = true;     // Usar numero maximo de operacoes por dia
input int    InpMaxTrades          = 60;       // Operacoes por dia

input group "====== 12 | PAINEL ======"
input bool   InpShowPanel          = true;     // Mostrar painel (desligado sozinho no tester sem visual)

input group "====== 13 | TELEMETRIA / CSV ======"
input bool   InpCsv                = true;     // Gravar CSV (eventos e trades)
input bool   InpCsvSpins           = true;     // Gravar CSV de decisoes (cada giro)

#define LZ_UI_DEFAULT_CURRENCY "$ "
#include <LZ/LZPanelM1Host.mqh>

CLZM1Host g_ui;
bool      g_panelOn = false;

//--- sorteio (xorshift32)
uint   g_rng = 1;
uint   g_seedUsed = 1;
//--- estado
bool   g_hedging = false;
datetime g_nextSpin = 0;
datetime g_waitOpenUntil = 0;     // ordem enviada, aguardando a posicao aparecer
datetime g_lastCloseTry = 0;
datetime g_lastBlockLog = 0;
bool   g_dirty = true;            // historico do dia precisa ser relido
datetime g_dayKey = 0;
datetime g_lastScan = 0;
double g_dayNet = 0;              // liquido realizado do dia
int    g_dayTrades = 0;           // entradas do dia
int    g_streak = 0;              // perdas seguidas no fim da lista
datetime g_pauseUntil = 0;
bool   g_histOk = false;
bool   g_lossLatched = false;     // perda diaria atingida hoje
string g_lossGv = "";
string g_lastSpinTxt = "-";
string g_mood = "-";
string g_lastBlock = "";
string g_stateReason = "Iniciando";
string g_stateLabel = "INICIANDO";
string g_exitTk[64];              // "ticket|motivo" (fila circular)
int    g_exitIx = 0;

//+------------------------------------------------------------------+
//| Sorteio                                                          |
//+------------------------------------------------------------------+
uint RngNext()
  {
   g_rng ^= g_rng << 13;
   g_rng ^= g_rng >> 17;
   g_rng ^= g_rng << 5;
   return g_rng;
  }
double Rnd01() { return (double)RngNext() / 4294967296.0; }
double RndRange(const double a, const double b) { return a + (b - a) * Rnd01(); }
int    RndInt(const int a, const int b) { return a + (int)MathFloor(Rnd01() * (b - a + 1)); }

void RngInit()
  {
   ulong s = (ulong)InpSeed;
   if(InpSeed == 0)
      s = GetMicrosecondCount() ^ ((ulong)TimeLocal() * 2654435761) ^ (ulong)ChartID() ^ (ulong)GetTickCount64();
   g_seedUsed = (uint)(s ^ (s >> 32));
   if(g_seedUsed == 0) g_seedUsed = 88172645;
   g_rng = g_seedUsed;
   for(int i = 0; i < 16; i++) RngNext();
  }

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
         _Symbol, EnumToString(InpTF), InpMagic, type, reason, DoubleToString(bid, _Digits), DoubleToString(ask, _Digits),
         AccountInfoDouble(ACCOUNT_EQUITY), AccountInfoDouble(ACCOUNT_BALANCE), g_dayNet, n, vol, flt, retcode));
  }

void SpinCsv(const string mood, const string dir, const string decision, const string reason, const double lot)
  {
   if(!InpCsvSpins) return;
   CsvAppend("decisions",
      "schema_version;server_time;ea_name;ea_version;symbol;magic;seed;mood;direction;decision;reason;lot;bid;ask",
      StringFormat("%s;%s;%s;%s;%s;%I64d;%u;%s;%s;%s;%s;%.2f;%s;%s", CSV_SCHEMA, CsvTime(TimeCurrent()), EA_NAME, EA_VER, _Symbol, InpMagic,
         g_seedUsed, mood, dir, decision, reason, lot, DoubleToString(SymbolInfoDouble(_Symbol, SYMBOL_BID), _Digits),
         DoubleToString(SymbolInfoDouble(_Symbol, SYMBOL_ASK), _Digits)));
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

// lucro liquido da posicao selecionada por bid/ask: inclui swap e a comissao informada
bool SelectedMoney(double &money)
  {
   bool buy = PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY;
   double px = SymbolInfoDouble(_Symbol, buy ? SYMBOL_BID : SYMBOL_ASK);
   if(px <= 0) return false;
   double vol = PositionGetDouble(POSITION_VOLUME), op = PositionGetDouble(POSITION_PRICE_OPEN);
   double extra = PositionGetDouble(POSITION_SWAP) - InpCommissionLot * vol;
   if(!OrderCalcProfit(buy ? ORDER_TYPE_BUY : ORDER_TYPE_SELL, _Symbol, vol, op, px, money))
     {
      double ts = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE), tv = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE);
      if(ts <= 0 || tv <= 0) return false;
      money = (buy ? px - op : op - px) / ts * tv * vol;
     }
   money += extra;
   return true;
  }

//--- valores na unidade escolhida (pontos = point do MT5; ouro com 2 casas: 100 = 1 dolar)
bool   TgtPts()   { return InpTargetUnit == LR_POINTS; }
bool   ProPts()   { return InpProfitUnit == LR_POINTS; }
string TgtKey()   { return TgtPts() ? "U" : "T"; }          // chaves separadas: trocar a unidade nao mistura valores
string PeakKey()  { return ProPts() ? "Q" : "P"; }
string SinceKey() { return ProPts() ? "R" : "S"; }
double VTgtMin()  { return TgtPts() ? InpTargetMinPts : InpTargetMin; }
double VTgtMax()  { return TgtPts() ? InpTargetMaxPts : InpTargetMax; }
double VCash()    { return ProPts() ? InpCashOutMinPts : InpCashOutMin; }
double VArm()     { return ProPts() ? InpLockArmPts : InpLockArm; }
double VFloor()   { return ProPts() ? InpLockFloorPts : InpLockFloor; }
double VTime()    { return ProPts() ? InpProfitTimeMinPts : InpProfitTimeMin; }

// pontos de lucro da posicao selecionada, por bid/ask
double SelectedPts()
  {
   bool buy = PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY;
   double px = SymbolInfoDouble(_Symbol, buy ? SYMBOL_BID : SYMBOL_ASK), op = PositionGetDouble(POSITION_PRICE_OPEN);
   return NormalizeDouble((buy ? px - op : op - px) / _Point, 1);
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

bool HasPendingOrder()
  {
   for(int i = OrdersTotal() - 1; i >= 0; i--)
     {
      ulong tk = OrderGetTicket(i);
      if(tk == 0) continue;
      if(OrderGetString(ORDER_SYMBOL) == _Symbol && OrderGetInteger(ORDER_MAGIC) == InpMagic) return true;
     }
   return false;
  }

//--- alvo/tempo sorteados de cada posicao, persistidos (sobrevivem a recarga)
string GvKey(const string what, const ulong tk)
  { return StringFormat("LRF_%s%I64d_%I64u", what, InpMagic, tk); }

double PlanGet(const string what, const ulong tk, const double lo, const double hi)
  {
   string k = GvKey(what, tk);
   if(GlobalVariableCheck(k)) return GlobalVariableGet(k);
   double v = NormalizeDouble(RndRange(lo, hi), 2);
   if(GlobalVariableSet(k, v) == 0) Event("ERROR", "GlobalVariableSet " + k, GetLastError());
   Event("PLAN", StringFormat("ticket=%I64u %s=%.2f", tk, what == "T" ? "alvo_por_0.01" : (what == "U" ? "alvo_pontos" : "tempo_max_seg"), v));
   return v;
  }

//--- estado do lucro por posicao (pico e inicio do tempo no lucro), persistido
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

// atualiza pico/tempo; devolve o motivo de saida no lucro ou ""
string ProfitExit(const ulong tk, const double val)
  {
   double peak = StateGet(PeakKey(), tk);
   if(val > peak) { peak = val; StateSet(PeakKey(), tk, peak); }
   bool armed = InpUseProfitLock && peak >= VArm();
   if(armed && val >= VFloor() && val <= peak * (1.0 - InpLockGiveback / 100.0)) return "TRAVA";
   double since = StateGet(SinceKey(), tk);
   if(!InpUseProfitTime || val < VTime())
     {
      if(since > 0) StateSet(SinceKey(), tk, 0);             // saiu da faixa: zera o relogio
      return "";
     }
   if(since <= 0) { StateSet(SinceKey(), tk, (double)TimeCurrent()); return ""; }
   if(!armed && (double)TimeCurrent() - since >= InpProfitTimeSec) return "TEMPO_LUCRO";
   return "";
  }

void PlanPrune()
  {
   if(!MQLInfoInteger(MQL_TESTER) && !TerminalInfoInteger(TERMINAL_CONNECTED)) return;   // posicoes podem nao ter carregado
   string pre[7] = {"T", "U", "X", "P", "Q", "S", "R"};
   for(int i = GlobalVariablesTotal() - 1; i >= 0; i--)
     {
      string n = GlobalVariableName(i);
      string p = "";
      for(int j = 0; j < 7; j++)
        { string q = StringFormat("LRF_%s%I64d_", pre[j], InpMagic); if(StringFind(n, q) == 0) { p = q; break; } }
      if(p == "") continue;
      ulong tk = (ulong)StringToInteger(StringSubstr(n, StringLen(p)));
      if(!PositionSelectByTicket(tk)) GlobalVariableDel(n);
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
//| Horarios (servidor)                                              |
//+------------------------------------------------------------------+
datetime ServerNow()
  {
   datetime t = TimeTradeServer();
   return t > 0 ? t : TimeCurrent();
  }
int NowMinute() { MqlDateTime d; TimeToStruct(ServerNow(), d); return d.hour * 60 + d.min; }
bool IsFriday() { MqlDateTime d; TimeToStruct(ServerNow(), d); return d.day_of_week == 5; }

// janela meio-aberta; inicio > fim = atravessa a meia-noite
bool InHours(const int now)
  {
   if(!InpUseHours) return true;
   int a = InpStartHour * 60 + InpStartMinute, b = InpEndHour * 60 + InpEndMinute;
   return a < b ? (now >= a && now < b) : (now >= a || now < b);
  }

// motivo de fechamento por horario (opcional, desligado por padrao) ou ""
string CloseTimeReason()
  {
   int now = NowMinute();
   if(InpUseFridayClose && IsFriday() && now >= InpFridayCloseHour * 60 + InpFridayCloseMinute) return "FIM_SEMANA";
   if(InpUseDailyClose && now >= InpDailyCloseHour * 60 + InpDailyCloseMinute) return "FIM_DIA";
   return "";
  }

//+------------------------------------------------------------------+
//| Execucao                                                         |
//+------------------------------------------------------------------+
bool RetOk(const uint rc)
  { return rc == TRADE_RETCODE_DONE || rc == TRADE_RETCODE_PLACED || rc == TRADE_RETCODE_DONE_PARTIAL; }

ENUM_ORDER_TYPE_FILLING LR_Filling()
  {
   long fm = SymbolInfoInteger(_Symbol, SYMBOL_FILLING_MODE);
   if((fm & SYMBOL_FILLING_IOC) != 0) return ORDER_FILLING_IOC;
   if((fm & SYMBOL_FILLING_FOK) != 0) return ORDER_FILLING_FOK;
   return ORDER_FILLING_RETURN;
  }

bool ClosePos(const ulong tk, const string why)
  {
   if(HasPendingOrder()) return false;             // ja existe ordem em andamento
   if(!PositionSelectByTicket(tk)) return false;
   bool buy = PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY;
   ulong id = (ulong)PositionGetInteger(POSITION_IDENTIFIER);
   MqlTradeRequest rq; MqlTradeResult rs; ZeroMemory(rq); ZeroMemory(rs);
   rq.action = TRADE_ACTION_DEAL; rq.position = tk; rq.symbol = _Symbol;
   rq.volume = PositionGetDouble(POSITION_VOLUME);
   rq.type   = buy ? ORDER_TYPE_SELL : ORDER_TYPE_BUY;
   rq.price  = SymbolInfoDouble(_Symbol, buy ? SYMBOL_BID : SYMBOL_ASK);
   rq.deviation = (ulong)MathMax(InpDeviation, 0);
   rq.magic = (ulong)InpMagic; rq.type_filling = LR_Filling();
   rq.comment = "LR_" + why;
   ExitRemember(id, why);
   g_lastCloseTry = TimeCurrent();
   ResetLastError();
   bool ok = OrderSend(rq, rs) && RetOk(rs.retcode);
   Event(ok ? "POSITION_CLOSE" : "CLOSE_REJECTED", StringFormat("%s ticket=%I64u err=%d %s", why, tk, ok ? 0 : GetLastError(), rs.comment), rs.retcode);
   return ok;
  }

double NormLot(const double v)
  {
   double mn = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN), mx = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX), st = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
   if(st <= 0) st = 0.01;
   double r = MathFloor(v / st + 1e-9) * st;
   return NormalizeDouble(MathMin(MathMax(r, mn), mx), 2);
  }

double DrawLot()
  {
   double st = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
   if(st <= 0) st = 0.01;
   int k = (int)MathFloor((InpLotMax - InpLotMin) / st + 1e-9);
   return NormLot(InpLotMin + st * (k > 0 ? RndInt(0, k) : 0));
  }

bool OpenPos(const bool buy, const double lot, const string mood)
  {
   MqlTradeRequest rq; MqlTradeResult rs; ZeroMemory(rq); ZeroMemory(rs);
   rq.action = TRADE_ACTION_DEAL; rq.symbol = _Symbol; rq.volume = lot;
   rq.type   = buy ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
   rq.price  = SymbolInfoDouble(_Symbol, buy ? SYMBOL_ASK : SYMBOL_BID);
   rq.deviation = (ulong)MathMax(InpDeviation, 0);
   rq.magic = (ulong)InpMagic; rq.type_filling = LR_Filling();
   rq.comment = "LR_" + mood;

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

   Event("ORDER_SEND", StringFormat("%s lote=%.2f humor=%s preco=%s", buy ? "BUY" : "SELL", lot, mood, DoubleToString(rq.price, _Digits)));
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
   if(!g_dirty && (MQLInfoInteger(MQL_TESTER) || now - g_lastScan < 10)) return;
   g_lastScan = now;
   // janela recuada: entradas de dias anteriores que fecham hoje
   g_histOk = HistorySelect(d0 - 30 * 86400, now + 86400);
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
   // apenas posicoes totalmente fechadas hoje, em ordem de saida
   int ord[]; int no = 0;
   for(int i = 0; i < np; i++)
     {
      if(!p[i].mine || p[i].tout < d0 || p[i].vout + 1e-9 < p[i].vin) continue;
      g_dayNet += p[i].net;
      ArrayResize(ord, no + 1, 256);
      int j = no++;
      while(j > 0 && p[ord[j - 1]].tout > p[i].tout) { ord[j] = ord[j - 1]; j--; }
      ord[j] = i;
     }
   g_streak = 0; g_pauseUntil = 0;
   for(int i = 0; i < no; i++)
     {
      if(p[ord[i]].net < 0) g_streak++; else g_streak = 0;
      if(InpUseLossStreak && g_streak > 0 && g_streak % InpLossStreakCount == 0)
         g_pauseUntil = p[ord[i]].tout + InpLossStreakMinutes * 60;
     }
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

void Manage(const bool spin)
  {
   string ct = CloseTimeReason();
   if(TimeCurrent() - g_lastCloseTry < 2) return;      // evita reenviar antes do processamento
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong tk; if(!SelectMine(i, tk)) continue;
      double vol = PositionGetDouble(POSITION_VOLUME);
      datetime topen = (datetime)PositionGetInteger(POSITION_TIME);
      double m;
      if(vol <= 0 || !SelectedMoney(m)) continue;
      double perC = m / (vol / 0.01);
      string why = "";
      double tgt = PlanGet(TgtKey(), tk, VTgtMin(), VTgtMax());
      double pts = SelectedPts();
      string px = ProfitExit(tk, ProPts() ? pts : perC);
      if((TgtPts() ? pts : perC) >= tgt) why = "ALVO";
      else if(px != "") why = px;
      else if(ct != "") why = ct;
      else if(InpUseStopLoss && perC <= -InpStopLossMoney) why = "STOP";
      else if(InpDailyLossClose && g_lossLatched) why = "PERDA_DIA";
      else if(InpUseMaxTime && TimeCurrent() - topen >= (long)PlanGet("X", tk, InpMaxTimeMinSec, InpMaxTimeMaxSec)) why = "TEMPO";
      else if(spin && InpUseCashOut && (ProPts() ? pts : perC) >= VCash() && Rnd01() * 100.0 < InpCashOutChance) why = "EMBOLSO";
      else if(spin && InpUseMindChange && Rnd01() * 100.0 < InpMindChangeChance) why = "MUDEI_IDEIA";
      // no maximo um envio por passagem; nova tentativa apos 2 s
      if(why != "") { ClosePos(tk, why); return; }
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
   if(CloseTimeReason() != "") return "Horario de fechamento";
   int now = NowMinute();
   if(!InHours(now)) return "Fora do horario";
   if(InpUseFridayCut && IsFriday() && now >= InpFridayHour * 60 + InpFridayMinute) return "Sexta: entradas encerradas";
   if(g_lossLatched) return "Limite de perda diaria";
   if(InpUseDailyGoal && g_dayNet >= InpDailyGoal) return "Meta diaria atingida";
   if(InpUseMaxTrades && g_dayTrades >= InpMaxTrades) return "Maximo de operacoes do dia";
   if(InpUseLossStreak && TimeCurrent() < g_pauseUntil)
      return "Pausa por perdas ate " + TimeToString(g_pauseUntil, TIME_MINUTES);
   if(ForeignNetting()) return "Posicao de outro EA/manual no ativo";
   int n; double v; Floating(n, v);
   if(n >= (g_hedging ? InpMaxPositions : 1)) return "Posicao aberta: aguardando saida";
   if(TimeCurrent() < g_waitOpenUntil || HasPendingOrder()) return "Ordem em andamento";
   MqlTick tk;
   if(!SymbolInfoTick(_Symbol, tk) || tk.bid <= 0 || tk.ask < tk.bid) return "Cotacao invalida";
   if(InpUseSpreadFilter && (tk.ask - tk.bid) / _Point > InpMaxSpreadPoints + 1e-6) return "Spread alto";
   return "";
  }

//+------------------------------------------------------------------+
//| O giro da roleta                                                 |
//+------------------------------------------------------------------+
void Spin(const string block)
  {
   if(block != "")
     {
      SpinCsv("-", "-", "BLOCK", block, 0);
      g_lastSpinTxt = "bloqueado";
      return;
     }
   int total = InpWeightImpulse + InpWeightWave + InpWeightStubborn;
   int r = RndInt(1, total);
   string mood = r <= InpWeightImpulse ? "IMPULSIVO" : (r <= InpWeightImpulse + InpWeightWave ? "ONDA" : "TEIMOSO");
   g_mood = mood;
   if(Rnd01() * 100.0 >= InpEntryChance)
     {
      g_lastSpinTxt = "deixou passar";
      SpinCsv(mood, "-", "SKIP", "sorteio nao entrou", 0);
      return;
     }
   bool buy;
   if(mood == "IMPULSIVO") buy = Rnd01() < 0.5;
   else
     {
      double o = iOpen(_Symbol, InpTF, 0), bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
      if(o <= 0) { SpinCsv(mood, "-", "BLOCK", "vela indisponivel", 0); g_lastSpinTxt = "sem vela"; return; }
      if(bid == o) buy = Rnd01() < 0.5;                      // vela parada: cara ou coroa
      else buy = (mood == "ONDA") ? (bid > o) : (bid < o);
     }
   double lot = DrawLot();
   bool ok = OpenPos(buy, lot, mood);
   g_lastSpinTxt = (buy ? "COMPRA " : "VENDA ") + DoubleToString(lot, 2) + (ok ? "" : " recusada");
   SpinCsv(mood, buy ? "BUY" : "SELL", ok ? "ENTER" : "REJECTED", "sorteio", lot);
  }

//+------------------------------------------------------------------+
//| Painel                                                           |
//+------------------------------------------------------------------+
void UpdateState(const string block)
  {
   int n; double v; Floating(n, v);
   if(n > 0) g_stateLabel = "POSICIONADO";
   else if(block != "") g_stateLabel = "BLOQUEADO";
   else g_stateLabel = "GIRANDO";
   g_stateReason = block == "" ? "Roleta girando" : block;
   if(block != g_lastBlock && TimeCurrent() - g_lastBlockLog >= 5)   // evita inundar o log (spread oscilando)
     {
      g_lastBlock = block; g_lastBlockLog = TimeCurrent();
      Event(block == "" ? "MARKET_STATE" : "BLOCK", block == "" ? "liberado" : block);
     }
  }

void Draw()
  {
   if(!g_panelOn) return;
   color c = g_stateLabel == "BLOQUEADO" ? LZM1_WARN : LZM1_PROFIT;
   g_ui.SetState(g_stateLabel, c, g_stateReason);
   int n; double v; double f = Floating(n, v);
   g_ui.SetFloating(f);
   double tgt = 0, ptsNow = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     { ulong tk; if(SelectMine(i, tk) && GlobalVariableCheck(GvKey(TgtKey(), tk))) { tgt = GlobalVariableGet(GvKey(TgtKey(), tk)) * (TgtPts() ? 1.0 : PositionGetDouble(POSITION_VOLUME) / 0.01); ptsNow = SelectedPts(); break; } }
   g_ui.BeginModule("ROLETA");
   g_ui.Row("Humor", g_mood);
   g_ui.Row("Ultimo giro", g_lastSpinTxt);
   g_ui.Row("Proximo giro", StringFormat("%d s", (int)MathMax(0, (long)(g_nextSpin - TimeCurrent()))));
   g_ui.Row("Posicoes", StringFormat("%d (%.2f lote)", n, v));
   g_ui.Row("Flutuante / alvo", n > 0 ? (TgtPts() ? StringFormat("%.1f / %.1f pts", ptsNow, tgt) : StringFormat("%.2f / %.2f", f, tgt)) : "-", f >= 0 ? LZM1_PROFIT : LZM1_LOSS);
   g_ui.Row("Operacoes hoje", InpUseMaxTrades ? StringFormat("%d / %d", g_dayTrades, InpMaxTrades) : IntegerToString(g_dayTrades));
   g_ui.Row("Limite diario", InpUseDailyLoss ? StringFormat("-%.2f%s", InpDailyLoss, g_lossLatched ? " ATINGIDO" : "") : "DESLIGADO",
            (g_lossLatched || !InpUseDailyLoss) ? LZM1_WARN : LZM1_TEXT);
   g_ui.Row("Stop loss", InpUseStopLoss ? StringFormat("%.2f / 0.01 lote", InpStopLossMoney) : "SEM SL", InpUseStopLoss ? LZM1_TEXT : LZM1_WARN);
   g_ui.Refresh();
  }

//+------------------------------------------------------------------+
//| Ciclo principal                                                  |
//+------------------------------------------------------------------+
void Cycle()
  {
   ScanDay();
   CheckDailyLoss();
   bool spin = TimeCurrent() >= g_nextSpin;
   if(spin) g_nextSpin = TimeCurrent() + RndInt(InpSpinMinSec, InpSpinMaxSec);
   Manage(spin);
   string block = BlockReason();
   UpdateState(block);
   // nao abre no mesmo instante em que uma saida foi pedida
   if(spin && TimeCurrent() - g_lastCloseTry >= 2) Spin(block);
  }

bool TimeOk(const int h, const int m) { return h >= 0 && h <= 23 && m >= 0 && m <= 59; }

int Fail(const string msg)
  {
   Print(EA_NAME, " | EVENT=INIT_FAILED | ", msg);
   return INIT_PARAMETERS_INCORRECT;
  }

int OnInit()
  {
   if(InpMagic <= 0) return Fail("Magic deve ser > 0");
   if(InpSpinMinSec < 1 || InpSpinMaxSec < InpSpinMinSec) return Fail("intervalo do giro invalido");
   if(InpEntryChance <= 0 || InpEntryChance > 100) return Fail("chance de entrada deve ser 0..100");
   if(InpWeightImpulse < 0 || InpWeightWave < 0 || InpWeightStubborn < 0 || InpWeightImpulse + InpWeightWave + InpWeightStubborn <= 0) return Fail("pesos de humor invalidos");
   if(InpLotMin <= 0 || InpLotMax < InpLotMin) return Fail("faixa de lote invalida");
   if(InpLotMax + 1e-9 < SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN)) return Fail("lote maximo menor que o minimo do simbolo");
   if(InpMaxPositions < 1) return Fail("posicoes simultaneas deve ser >= 1");
   if(VTgtMin() <= 0 || VTgtMax() < VTgtMin()) return Fail("faixa de alvo invalida");
   if(InpUseStopLoss && InpStopLossMoney <= 0) return Fail("stop ligado com valor invalido");
   if(InpUseDailyLoss && InpDailyLoss <= 0) return Fail("perda diaria ligada com valor invalido");
   if(InpDailyLossClose && !InpUseDailyLoss) return Fail("InpDailyLossClose exige InpUseDailyLoss");
   if(InpUseDailyGoal && InpDailyGoal <= 0) return Fail("meta diaria ligada com valor invalido");
   if(InpUseMaxTrades && InpMaxTrades < 1) return Fail("maximo de operacoes invalido");
   if(InpUseLossStreak && (InpLossStreakCount < 1 || InpLossStreakMinutes < 1)) return Fail("pausa por perdas invalida");
   if(InpUseCashOut && (VCash() <= 0 || InpCashOutChance <= 0)) return Fail("embolso ligado com valor invalido");
   if(InpUseProfitLock && (VArm() <= 0 || VFloor() <= 0 || InpLockGiveback <= 0 || InpLockGiveback >= 100 || VFloor() > VArm() * (1.0 - InpLockGiveback / 100.0)))
      return Fail("trava de lucro invalida (piso deve caber em armar x (1 - devolucao))");
   if(InpUseProfitTime && (VTime() <= 0 || InpProfitTimeSec < 1)) return Fail("tempo no lucro invalido");
   if(InpUseMindChange && InpMindChangeChance <= 0) return Fail("mudar de ideia ligado com chance invalida");
   if(InpUseMaxTime && (InpMaxTimeMinSec < 1 || InpMaxTimeMaxSec < InpMaxTimeMinSec)) return Fail("tempo maximo invalido");
   if(InpCommissionLot < 0) return Fail("comissao deve ser >= 0");
   if(!TimeOk(InpStartHour, InpStartMinute) || !TimeOk(InpEndHour, InpEndMinute) || !TimeOk(InpFridayHour, InpFridayMinute) ||
      !TimeOk(InpFridayCloseHour, InpFridayCloseMinute) || !TimeOk(InpDailyCloseHour, InpDailyCloseMinute)) return Fail("horario invalido");
   if(InpUseHours && InpStartHour * 60 + InpStartMinute == InpEndHour * 60 + InpEndMinute) return Fail("janela de entradas vazia");
   if(InpUseSpreadFilter && InpMaxSpreadPoints < 1) return Fail("spread maximo invalido");

   g_hedging = AccountInfoInteger(ACCOUNT_MARGIN_MODE) == ACCOUNT_MARGIN_MODE_RETAIL_HEDGING;
   if(!g_hedging && InpMaxPositions > 1) PrintFormat("%s | EVENT=WARNING | Conta netting: limitado a 1 posicao", EA_NAME);
   g_lossGv = StringFormat("LRF_D%I64d_%s", InpMagic, _Symbol);
   RngInit();
   PlanPrune();
   g_dirty = true; g_dayKey = 0;
   ScanDay();
   g_nextSpin = TimeCurrent() + RndInt(InpSpinMinSec, InpSpinMaxSec);

   g_panelOn = InpShowPanel && (!MQLInfoInteger(MQL_TESTER) || MQLInfoInteger(MQL_VISUAL_MODE));
   if(g_panelOn) g_ui.Init(EA_NAME, "v" + EA_VER, InpMagic, InpMagic, InpDeviation);
   EventSetTimer(MQLInfoInteger(MQL_TESTER) ? 30 : 1);

   Event("INIT", StringFormat("seed=%u conta=%s giro=%d-%ds chance=%.1f%% pesos=%d/%d/%d lote=%.2f-%.2f maxpos=%d alvo=%.2f-%.2f", g_seedUsed,
         g_hedging ? "hedging" : "netting", InpSpinMinSec, InpSpinMaxSec, InpEntryChance, InpWeightImpulse, InpWeightWave, InpWeightStubborn,
         InpLotMin, InpLotMax, InpMaxPositions, VTgtMin(), VTgtMax()));
   Event("INIT", StringFormat("unidade_alvo=%s unidade_lucro=%s", TgtPts() ? "pontos" : "moeda", ProPts() ? "pontos" : "moeda"));
   Event("INIT", StringFormat("SL=%s(%.2f) embolso=%s(%.2f/%.1f%%) mudar_ideia=%s(%.1f%%) tempo=%s(%d-%d) perda_dia=%s(%.2f fecha=%s) meta=%s(%.2f)",
         InpUseStopLoss ? "on" : "off", InpStopLossMoney, InpUseCashOut ? "on" : "off", VCash(), InpCashOutChance,
         InpUseMindChange ? "on" : "off", InpMindChangeChance, InpUseMaxTime ? "on" : "off", InpMaxTimeMinSec, InpMaxTimeMaxSec,
         InpUseDailyLoss ? "on" : "off", InpDailyLoss, InpDailyLossClose ? "on" : "off", InpUseDailyGoal ? "on" : "off", InpDailyGoal));
   Event("INIT", StringFormat("tf=%s horario=%s %02d:%02d-%02d:%02d corte_sexta=%s %02d:%02d fecha_sexta=%s %02d:%02d fecha_dia=%s %02d:%02d comissao_lote=%.2f spread=%s(%d) max_ops=%s(%d) perdas_seguidas=%s(%d/%dmin) desvio=%d",
         EnumToString(InpTF), InpUseHours ? "on" : "off", InpStartHour, InpStartMinute, InpEndHour, InpEndMinute,
         InpUseFridayCut ? "on" : "off", InpFridayHour, InpFridayMinute, InpUseFridayClose ? "on" : "off", InpFridayCloseHour, InpFridayCloseMinute,
         InpUseDailyClose ? "on" : "off", InpDailyCloseHour, InpDailyCloseMinute, InpCommissionLot, InpUseSpreadFilter ? "on" : "off", InpMaxSpreadPoints, InpUseMaxTrades ? "on" : "off", InpMaxTrades,
         InpUseLossStreak ? "on" : "off", InpLossStreakCount, InpLossStreakMinutes, InpDeviation));
   Event("INIT", StringFormat("trava=%s(arma %.2f devolve %.1f%% piso %.2f) tempo_lucro=%s(%.2f/%ds)", InpUseProfitLock ? "on" : "off", VArm(), InpLockGiveback, VFloor(),
         InpUseProfitTime ? "on" : "off", VTime(), InpProfitTimeSec));
   Event("INIT", StringFormat("simbolo: point=%g tick=%g valor_tick=%g vol_min=%g passo=%g vol_max=%g", _Point, SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE),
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
   // sem tick: historico, fechamento por horario (se ligado) e painel
   ScanDay();
   if(CloseTimeReason() != "") Manage(false);
   static datetime lastPrune = 0;
   if(TimeLocal() - lastPrune >= 300) { lastPrune = TimeLocal(); PlanPrune(); }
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
   if(why == "") why = reason == DEAL_REASON_EXPERT ? "PAINEL" : (reason == DEAL_REASON_SO ? "EMERGENCY" : "MANUAL_OU_SERVIDOR");
   MqlDateTime t; TimeToStruct(tin, t);
   CsvAppend("trades",
      "schema_version;trade_id;ea_name;ea_version;symbol;timeframe;magic;direction;entry_time;exit_time;duration_sec;volume;entry_price;exit_price;"
      "gross_profit;commission;swap;fee;net_profit;exit_reason;deal_reason;exit_deals;day_of_week;account_currency;seed;comment",
      StringFormat("%s;%I64u;%s;%s;%s;%s;%I64d;%s;%s;%s;%d;%.2f;%s;%s;%.2f;%.2f;%.2f;%.2f;%.2f;%s;%s;%d;%d;%s;%u;%s", CSV_SCHEMA, pid, EA_NAME, EA_VER,
         _Symbol, EnumToString(InpTF), InpMagic, dir, CsvTime(tin), CsvTime(tout), (int)(tout - tin), vin, DoubleToString(pin / vin, _Digits),
         DoubleToString(pout / vout, _Digits), gross, comm, swp, fee, gross + comm + swp + fee, why, EnumToString((ENUM_DEAL_REASON)reason), outs,
         t.day_of_week, AccountInfoString(ACCOUNT_CURRENCY), g_seedUsed, cm));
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
      Event("POSITION_OPEN", StringFormat("id=%I64d vol=%.2f preco=%s", HistoryDealGetInteger(tr.deal, DEAL_POSITION_ID),
            tr.volume, DoubleToString(tr.price, _Digits)));
     }
   else WriteTrade((ulong)HistoryDealGetInteger(tr.deal, DEAL_POSITION_ID));
  }
//+------------------------------------------------------------------+
