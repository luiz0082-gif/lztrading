//+------------------------------------------------------------------+
//|                                          QuatroVelas_HFT_FX.mq5  |
//| FOREX e OURO. Sinal das 4 velas liga um MOVIMENTO. Enquanto ele  |
//| dura, o EA opera em serie, tick a tick: no sentido quando a perna|
//| anda e contra quando vem o repique. Para de entrar quando        |
//| lateraliza, forma fundo/topo contrario ou rompe o pivo.          |
//| Distancias: FOREX em PIPS; OURO e outros em preco (1.0 = US$ 1). |
//| Dinheiro: moeda da conta, LIQUIDO de comissao e swap.            |
//| SEM Stop Loss por padrao: perdedora fica aberta ate o lucro, sem |
//| limite de tempo (noite, gap de fim de semana, swap, margem).     |
//| Saidas VIRTUAIS: terminal desligado = sem saida. Sem martingale, |
//| sem dobrar lote. Exige conta hedging. Somente ASCII.             |
//+------------------------------------------------------------------+
#property copyright "LZ Trading"
#property version   "1.00"
#property description "QuatroVelas HFT FX - opera perna e repique ate lateralizar ou formar fundo/topo"

#define EA_NAME "QuatroVelas_HFT_FX_TESTE"
#define EA_VER  "1.00"
#define CSV_SCHEMA "QVHFX1"
input int XCase = 1;
input int XPer = 0;
ENUM_TIMEFRAMES g_tf = PERIOD_M1;
datetime g_w0 = 0, g_w1 = 0; int g_maxPos = 0; bool g_stopSent = false;
string g_cases[] = {"InpShowPanel=false;InpCsv=false;InpUseDailyLoss=false;InpTakeXAU=5",
"InpShowPanel=false;InpCsv=false;InpUseDailyLoss=false;InpTakeXAU=2",
"InpShowPanel=false;InpCsv=false;InpUseDailyLoss=false;InpTakeXAU=15",
"InpShowPanel=false;InpCsv=false;InpUseDailyLoss=false;InpTakeXAU=25",
"InpShowPanel=false;InpCsv=false;InpUseDailyLoss=false;InpTakeXAU=5;InpStepXAU=1",
"InpShowPanel=false;InpCsv=false;InpUseDailyLoss=false;InpTakeXAU=5;InpStepXAU=2",
"InpShowPanel=false;InpCsv=false;InpUseDailyLoss=false;InpTakeXAU=5;InpStepXAU=5",
"InpShowPanel=false;InpCsv=false;InpUseDailyLoss=false;InpTakeXAU=5;InpTurnXAU=3",
"InpShowPanel=false;InpCsv=false;InpUseDailyLoss=false;InpTakeXAU=5;InpTurnXAU=6",
"InpShowPanel=false;InpCsv=false;InpUseDailyLoss=false;InpTakeXAU=5;InpTradePullback=false",
"InpShowPanel=false;InpCsv=false;InpUseDailyLoss=false;InpTakeXAU=5;InpTradeTrend=false",
"InpShowPanel=false;InpCsv=false;InpUseDailyLoss=false;InpTakeXAU=5;InpMinIntervalMs=10000",
"InpShowPanel=false;InpCsv=false;InpUseDailyLoss=false;InpTakeXAU=5;InpMinIntervalMs=60000",
"InpShowPanel=false;InpCsv=false;InpUseDailyLoss=false;InpTakeXAU=5;TF=5",
"InpShowPanel=false;InpCsv=false;InpUseDailyLoss=false;InpTakeXAU=5;TF=15",
"InpShowPanel=false;InpCsv=false;InpUseDailyLoss=false;InpTakeXAU=5;InpLookback=10",
"InpShowPanel=false;InpCsv=false;InpUseDailyLoss=false;InpTakeXAU=5;InpNetDirection=false",
"InpShowPanel=false;InpCsv=false;InpUseDailyLoss=false;InpTakeXAU=5;InpUseMinMove=false",
"InpShowPanel=false;InpCsv=false;InpUseDailyLoss=false;InpTakeXAU=5;InpMinMove=1.0",
"InpShowPanel=false;InpCsv=false;InpUseDailyLoss=false;InpTakeXAU=5;InpUseMinDepth=true;InpMinDepth=2.6",
"InpShowPanel=false;InpCsv=false;InpUseDailyLoss=false;InpTakeXAU=5;InpEndOnReversal=false",
"InpShowPanel=false;InpCsv=false;InpUseDailyLoss=false;InpTakeXAU=5;InpEndOnLateral=false",
"InpShowPanel=false;InpCsv=false;InpUseDailyLoss=false;InpTakeXAU=5;InpEndOnPivot=false",
"InpShowPanel=false;InpCsv=false;InpUseDailyLoss=false;InpTakeXAU=5;InpUseMaxMinutes=true;InpMaxMinutes=15",
"InpShowPanel=false;InpCsv=false;InpUseDailyLoss=false;InpTakeXAU=5;InpCloseAtEnd=true",
"InpShowPanel=false;InpCsv=false;InpUseDailyLoss=false;InpTakeXAU=5;InpEodAtivo=true;InpEodHora=22;InpEodMinuto=45",
"InpShowPanel=false;InpCsv=false;InpUseDailyLoss=false;InpTakeXAU=5;InpStartHour=10;InpStartMinute=0;InpEndHour=18",
"InpShowPanel=false;InpCsv=false;InpUseDailyLoss=false;InpTakeXAU=5;InpMaxSpreadXAU=0.20",
"InpShowPanel=false;InpCsv=false;InpUseDailyLoss=false;InpTakeXAU=5;InpMaxPerSide=3;InpMaxPositions=6",
"InpShowPanel=false;InpCsv=false;InpUseDailyLoss=false;InpTakeXAU=5;InpMaxPerSide=20;InpMaxPositions=30",
"InpShowPanel=false;InpCsv=false;InpUseDailyLoss=false;InpTakeXAU=5;InpUseMaxFloat=true;InpMaxFloat=100",
"InpShowPanel=false;InpCsv=false;InpUseDailyLoss=false;InpTakeXAU=5;InpUseStopPoints=true;InpStopPointsXAU=5",
"InpShowPanel=false;InpCsv=false;InpUseDailyLoss=false;InpTakeXAU=5;InpUseStopPoints=true;InpStopPointsXAU=20",
"InpShowPanel=false;InpCsv=false;InpUseDailyLoss=false;InpTakeXAU=5;InpUseStopMoney=true;InpStopMoney=50",
"InpShowPanel=false;InpCsv=false;InpUseDailyLoss=false;InpTakeXAU=5;InpUseTakePoints=false;InpUseTrailing=true;InpTrailOnXAU=5;InpPullXAU=2",
"InpShowPanel=false;InpCsv=false;InpUseDailyLoss=false;InpTakeXAU=5;InpUseTakePoints=false;InpUseTrailing=true;InpTrailOnXAU=15;InpPullXAU=5"};
#define QV_COUNT 4            // velas do padrao
#define MAX_FLY  64           // ordens assincronas em voo


long   InpMagic              = 26112540; // Magic (um por instancia/grafico)


bool   InpAllowBuy           = true;     // Movimento de ALTA (fundo + 4 velas)
bool   InpAllowSell          = true;     // Movimento de QUEDA (topo + 4 velas)
int    InpLookback           = 2;        // Topo/fundo: corpo mais extremo entre quantas velas anteriores
bool   InpNetDirection       = true;     // 4a vela fecha no sentido
bool   InpUseMinDepth        = false;    // Exigir topo/fundo esticado
double InpMinDepth           = 1.5;      // Esticado: minimo (vezes a amplitude media)
bool   InpUseMinMove         = true;     // Bloquear topo/fundo raso
double InpMinMove            = 0.5;      // Raso: andamento minimo das 4 velas (vezes a amplitude media)


bool   InpTradeTrend         = true;     // Operar a PERNA (no sentido do movimento)
bool   InpTradePullback      = true;     // Operar o REPIQUE (contra o movimento)
double InpStepXAU            = 0.5;      // OURO/outros: nova entrada a cada avanco de (preco)
double InpStepFX             = 1.0;      // FOREX: nova entrada a cada avanco de (pips)
double InpTurnXAU            = 1.5;      // OURO/outros: volta que troca perna <-> repique (preco)
double InpTurnFX             = 3.0;      // FOREX: volta que troca perna <-> repique (pips)
int    InpMinIntervalMs      = 1000;     // Intervalo minimo entre entradas (milissegundos; 0 = sem)
bool   InpUseMaxSpread       = true;     // Bloquear entrada com spread alto
double InpMaxSpreadXAU       = 0.60;     // OURO/outros: spread maximo (preco)
double InpMaxSpreadFX        = 1.5;      // FOREX: spread maximo (pips)


bool   InpEndOnReversal      = true;     // Terminar quando formar fundo/topo contrario
double InpEndRetrace         = 1.5;      // Fundo/topo: vela contraria fecha a (x amplitude media) do extremo
bool   InpEndOnLateral       = true;     // Terminar quando lateralizar
int    InpLatBars            = 5;        // Lateral: velas sem novo extremo
double InpLatMult            = 2.0;      // Lateral: faixa dessas velas ate (x amplitude media)
bool   InpEndOnPivot         = true;     // Terminar quando o preco romper o topo/fundo do sinal
bool   InpUseMaxMinutes      = false;    // Terminar por tempo
int    InpMaxMinutes         = 60;       // Duracao maxima do movimento (minutos)
bool   InpCloseAtEnd         = false;    // No fim do movimento, fechar tudo (mesmo no prejuizo)


int    InpStartHour          = 1;        // Inicio das entradas: hora
int    InpStartMinute        = 5;        // Inicio das entradas: minuto
int    InpEndHour            = 23;       // Fim das entradas: hora (menor que o inicio = atravessa a meia-noite)
int    InpEndMinute          = 0;        // Fim das entradas: minuto
bool   InpUseFridayStop      = true;     // Sexta: parar novas entradas no horario abaixo (nao fecha posicoes)
int    InpFridayHour         = 20;       // Sexta: hora
int    InpFridayMinute       = 0;        // Sexta: minuto


bool   InpEodAtivo           = false;    // Fechar todas as posicoes do EA todo dia no horario abaixo
int    InpEodHora            = 23;       // Hora do fechamento (servidor)
int    InpEodMinuto          = 30;       // Minuto do fechamento (servidor)
bool   InpEodSoSexta         = false;    // Fechar apenas na sexta (com a opcao acima ligada)


int    InpDeviation          = 20;       // Desvio maximo (points)
double InpCommissionLot      = 7.0;      // Comissao ida+volta por 1 lote (moeda; 0 = conta sem comissao)
bool   InpAsync              = true;     // Enviar ordens assincronas (mais rapido)
bool   InpUseRejectPause     = true;     // Pausar entradas apos rejeicoes seguidas
int    InpMaxRejects         = 5;        // Rejeicoes seguidas que pausam
int    InpRejectPauseSec     = 60;       // Pausa apos rejeicoes (segundos)


double InpLot                = 0.01;     // Lotes por entrada
int    InpMaxPositions       = 15;       // Maximo de operacoes juntas (total)
int    InpMaxPerSide         = 10;       // Maximo de operacoes juntas por lado
bool   InpUseMaxFloat        = false;    // Bloquear novas entradas com flutuante negativo
double InpMaxFloat           = 200.0;    // Flutuante negativo que bloqueia (moeda)


bool   InpUseStopPoints      = false;    // Usar Stop em DISTANCIA (pips/preco; virtual)
double InpStopPointsXAU      = 20.0;     // OURO/outros: stop (preco)
double InpStopPointsFX       = 15.0;     // FOREX: stop (pips)
bool   InpUseStopMoney       = false;    // Usar Stop em DINHEIRO (virtual)
double InpStopMoney          = 5.0;      // Stop por 0.01 lote (moeda, liquido)


bool   InpUseTakePoints      = true;     // Usar alvo fixo em DISTANCIA (pips/preco)
double InpTakeXAU            = 1.0;      // OURO/outros: alvo (preco)
double InpTakeFX             = 2.0;      // FOREX: alvo (pips)
bool   InpUseTakeMoney       = false;    // Usar alvo fixo em DINHEIRO
double InpTakeMoney          = 1.0;      // Alvo por 0.01 lote (moeda, liquido)
bool   InpUseDailyGoal       = false;    // Usar meta diaria (bloqueia novas entradas)
double InpDailyGoal          = 50.0;     // Meta diaria (moeda, liquido realizado)


bool   InpUseTrailing        = false;    // Usar trailing (desligue o alvo fixo para deixar correr)
double InpTrailOnXAU         = 2.0;      // OURO/outros: ativa com lucro de (preco)
double InpTrailOnFX          = 4.0;      // FOREX: ativa com lucro de (pips)
double InpPullXAU            = 0.5;      // OURO/outros: recuo que fecha (preco)
double InpPullFX             = 1.0;      // FOREX: recuo que fecha (pips)


bool   InpUseDailyLoss       = true;     // Usar limite de perda diaria (SO bloqueia novas entradas)
double InpDailyLoss          = 100.0;    // Perda diaria (moeda; realizado + flutuante)
bool   InpUseMaxTrades       = false;    // Usar numero maximo de operacoes por dia
int    InpMaxTrades          = 300;      // Operacoes por dia


bool   InpShowPanel          = true;     // Mostrar painel (desligado sozinho no tester sem visual)


bool   InpCsv                = true;     // Gravar CSV (eventos, trades e decisoes)
bool   InpLogOrders          = false;    // Imprimir cada ordem no diario (CSV grava sempre)

#define LZ_UI_DEFAULT_CURRENCY "$ "
#include <LZ/LZPanelM1Host.mqh>

ENUM_ORDER_TYPE_FILLING Filling()
  {
   long fm = SymbolInfoInteger(_Symbol, SYMBOL_FILLING_MODE);
   if((fm & SYMBOL_FILLING_IOC) != 0) return ORDER_FILLING_IOC;
   if((fm & SYMBOL_FILLING_FOK) != 0) return ORDER_FILLING_FOK;
   return ORDER_FILLING_RETURN;
  }

int NowMin()
  {
   MqlDateTime d; TimeToStruct(TimeCurrent(), d);
   return d.hour * 60 + d.min;
  }

int WeekDay()
  {
   MqlDateTime d; TimeToStruct(TimeCurrent(), d);
   return d.day_of_week;
  }

bool EodNow()
  { return InpEodAtivo && (!InpEodSoSexta || WeekDay() == 5) && NowMin() >= InpEodHora * 60 + InpEodMinuto; }

bool InHours()
  {
   int n = NowMin(), a = InpStartHour * 60 + InpStartMinute, z = InpEndHour * 60 + InpEndMinute;
   return a <= z ? (n >= a && n < z) : (n >= a || n < z);
  }


struct SFly { bool on; uint req; ulong order; int dir; long ms; };

CLZM1Host g_ui;
bool   g_panelOn = false;
bool   g_fx = false;
double g_unit = 0;                 // preco de 1 pip (forex) ou 1.0 (ouro/outros)
string g_uTxt = "";
long   g_oldIds[];                 // posicoes do EA abertas antes de hoje
double g_step = 0, g_turn = 0, g_take = 0, g_trailOn = 0, g_pull = 0, g_spreadMax = 0;
long   g_now = 0;                  // relogio do ultimo tick (ms)
datetime g_lastBar = 0;

// movimento
int      g_mv = 0;                 // 1 alta, -1 queda, 0 nenhum
datetime g_mvStart = 0;            // abertura da vela seguinte ao sinal
datetime g_mvPivotBar = 0;         // abertura da vela 1
double   g_mvPivot = 0;            // preco que invalida (max/min das 4 velas)
long     g_mvCount = 0;            // entradas executadas no movimento
string   g_lastEnd = "-";
// perna corrente
int      g_leg = 0;
double   g_legExt = 0, g_anchor = 0;
long     g_lastEntryMs = 0;

SFly     g_fly[MAX_FLY];
long     g_uncertainUntil = 0;
ulong    g_tryTk[256];
long     g_tryMs[256];
int      g_tryIx = 0;
int      g_rejects = 0;
datetime g_rejPauseUntil = 0;

bool     g_dirty = true, g_histOk = false, g_lossLatched = false;
datetime g_dayKey = 0, g_lastScan = 0, g_lastBlockLog = 0;
double   g_dayNet = 0;
int      g_dayTrades = 0;
string   g_lossGv = "", g_shallow = "", g_lastSigTxt = "-", g_lastBlock = "";
string   g_stateReason = "Iniciando", g_stateLabel = "INICIANDO", g_lastEntryBlock = "";
string   g_exitTk[256];
int      g_exitIx = 0;
int      g_csvH[3] = {INVALID_HANDLE, INVALID_HANDLE, INVALID_HANDLE};
string   g_csvName[3] = {"", "", ""};

//+------------------------------------------------------------------+
//| CSV (arquivo aberto uma vez; flush pelo timer)                   |
//+------------------------------------------------------------------+
string CsvTime(const datetime t) { return TimeToString(t, TIME_DATE | TIME_SECONDS); }

void CsvAppend(const int ix, const string kind, const string header, const string line)
  {
   if(!InpCsv || MQLInfoInteger(MQL_OPTIMIZATION)) return;
   MqlDateTime t; TimeToStruct(TimeCurrent(), t);
   string f = StringFormat("LZ\\%s\\%s\\%s_%s_%s_%I64d_%04d-%02d.csv", EA_NAME, kind, EA_NAME, kind, _Symbol, InpMagic, t.year, t.mon);
   if(f != g_csvName[ix] || g_csvH[ix] == INVALID_HANDLE)
     {
      if(g_csvH[ix] != INVALID_HANDLE) FileClose(g_csvH[ix]);
      g_csvH[ix] = FileOpen(f, FILE_READ | FILE_WRITE | FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_TXT | FILE_ANSI);
      g_csvName[ix] = f;
      if(g_csvH[ix] == INVALID_HANDLE)
        {
         static datetime lastErr = 0;
         if(TimeLocal() - lastErr >= 60) { lastErr = TimeLocal(); PrintFormat("%s | EVENT=CSV_ERROR | File=%s | Err=%d", EA_NAME, f, GetLastError()); }
         return;
        }
      FileSeek(g_csvH[ix], 0, SEEK_END);
      if(FileTell(g_csvH[ix]) == 0) FileWriteString(g_csvH[ix], header + "\r\n");
     }
   FileWriteString(g_csvH[ix], line + "\r\n");
  }

void CsvFlush(const bool close)
  {
   for(int i = 0; i < 3; i++)
     {
      if(g_csvH[i] == INVALID_HANDLE) continue;
      if(close) { FileClose(g_csvH[i]); g_csvH[i] = INVALID_HANDLE; }
      else FileFlush(g_csvH[i]);
     }
  }

void Event(const string type, const string reason, const long retcode = 0, const bool print = true)
  {
   if(print || InpLogOrders) PrintFormat("%s | EVENT=%s | %s | Retcode=%I64d", EA_NAME, type, reason, retcode);
   if(!InpCsv || MQLInfoInteger(MQL_OPTIMIZATION)) return;
   int n, b; double vol; double flt = Floating(n, vol, b);
   CsvAppend(0, "events",
      "schema_version;server_time;ea_name;ea_version;symbol;timeframe;magic;event_type;reason;bid;ask;equity;balance;daily_pnl;position_count;position_volume;floating;movement;leg;retcode",
      StringFormat("%s;%s;%s;%s;%s;%s;%I64d;%s;%s;%s;%s;%.2f;%.2f;%.2f;%d;%.2f;%.2f;%d;%d;%I64d", CSV_SCHEMA, CsvTime(TimeCurrent()), EA_NAME, EA_VER,
         _Symbol, EnumToString((ENUM_TIMEFRAMES)g_tf), InpMagic, type, reason, DoubleToString(SymbolInfoDouble(_Symbol, SYMBOL_BID), _Digits),
         DoubleToString(SymbolInfoDouble(_Symbol, SYMBOL_ASK), _Digits), AccountInfoDouble(ACCOUNT_EQUITY), AccountInfoDouble(ACCOUNT_BALANCE),
         g_dayNet, n, vol, flt, g_mv, g_leg, retcode));
  }

void Decision(const string dir, const string decision, const string reason, const bool print = true)
  {
   CsvAppend(1, "decisions",
      "schema_version;server_time;ea_name;ea_version;symbol;timeframe;magic;bar_time;direction;decision;reason;bid;ask;movement;leg",
      StringFormat("%s;%s;%s;%s;%s;%s;%I64d;%s;%s;%s;%s;%s;%s;%d;%d", CSV_SCHEMA, CsvTime(TimeCurrent()), EA_NAME, EA_VER, _Symbol,
         EnumToString((ENUM_TIMEFRAMES)g_tf), InpMagic, CsvTime(iTime(_Symbol, g_tf, 0)), dir, decision, reason,
         DoubleToString(SymbolInfoDouble(_Symbol, SYMBOL_BID), _Digits), DoubleToString(SymbolInfoDouble(_Symbol, SYMBOL_ASK), _Digits), g_mv, g_leg));
   if(print || InpLogOrders) PrintFormat("%s | EVENT=SIGNAL | %s | %s | %s", EA_NAME, dir, decision, reason);
  }

//+------------------------------------------------------------------+
//| Posicoes                                                         |
//+------------------------------------------------------------------+
datetime DayStart(const datetime t) { return t - t % 86400; }

bool SelectMine(const int index, ulong &tk)
  {
   tk = PositionGetTicket(index);
   if(tk == 0) return false;
   return PositionGetString(POSITION_SYMBOL) == _Symbol && PositionGetInteger(POSITION_MAGIC) == InpMagic;
  }

// lucro LIQUIDO da posicao selecionada (bid/ask, menos comissao ida+volta, mais swap)
bool SelectedMoney(double &money)
  {
   bool buy = PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY;
   double px = SymbolInfoDouble(_Symbol, buy ? SYMBOL_BID : SYMBOL_ASK);
   if(px <= 0) return false;
   double vol = PositionGetDouble(POSITION_VOLUME), op = PositionGetDouble(POSITION_PRICE_OPEN);
   double cost = PositionGetDouble(POSITION_SWAP) - InpCommissionLot * vol;
   if(OrderCalcProfit(buy ? ORDER_TYPE_BUY : ORDER_TYPE_SELL, _Symbol, vol, op, px, money)) { money += cost; return true; }
   double ts = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE), tv = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE);
   if(ts <= 0 || tv <= 0) return false;
   money = (buy ? px - op : op - px) / ts * tv * vol + cost;
   return true;
  }

// lucro da posicao selecionada em pips (forex) ou preco (ouro/outros), por bid/ask
double SelectedPts()
  {
   bool buy = PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY;
   double px = SymbolInfoDouble(_Symbol, buy ? SYMBOL_BID : SYMBOL_ASK), op = PositionGetDouble(POSITION_PRICE_OPEN);
   return NormalizeDouble(buy ? px - op : op - px, _Digits) / g_unit;
  }

double Floating(int &count, double &volume, int &buys)
  {
   double f = 0; count = 0; volume = 0; buys = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong tk; if(!SelectMine(i, tk)) continue;
      double v = PositionGetDouble(POSITION_VOLUME), m;
      count++; volume += v;
      if(PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY) buys++;
      if(SelectedMoney(m)) f += m;
     }
   return f;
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

//--- estado persistido (recarga nao zera)
string GvKey(const string what, const ulong tk) { return StringFormat("QVHFX_%s%I64d_%I64u", what, InpMagic, tk); }
string GvMv(const string what) { return StringFormat("QVHFX_M%s%I64d_%s", what, InpMagic, _Symbol); }

double StateGet(const ulong tk)
  { string k = GvKey("P", tk); return GlobalVariableCheck(k) ? GlobalVariableGet(k) : 0.0; }

void StateSet(const ulong tk, const double v) { GlobalVariableSet(GvKey("P", tk), v); }

void StatePrune()
  {
   string q = StringFormat("QVHFX_P%I64d_", InpMagic);
   for(int i = GlobalVariablesTotal() - 1; i >= 0; i--)
     {
      string n = GlobalVariableName(i);
      if(StringFind(n, q) != 0) continue;
      if(!PositionSelectByTicket((ulong)StringToInteger(StringSubstr(n, StringLen(q))))) GlobalVariableDel(n);
     }
  }

void MvSave()
  {
   GlobalVariableSet(GvMv("D"), g_mv); GlobalVariableSet(GvMv("S"), (double)g_mvStart);
   GlobalVariableSet(GvMv("P"), g_mvPivot); GlobalVariableSet(GvMv("B"), (double)g_mvPivotBar);
   GlobalVariableSet(GvMv("T"), (double)g_tf);
   GlobalVariableSet(GvMv("A"), (double)TimeCurrent());
  }

void MvRestore()
  {
   if(MQLInfoInteger(MQL_TESTER) || !GlobalVariableCheck(GvMv("D")) || !GlobalVariableCheck(GvMv("S"))) return;
   if((int)GlobalVariableGet(GvMv("T")) != (int)g_tf) return;
   int d = (int)GlobalVariableGet(GvMv("D"));
   datetime s = (datetime)GlobalVariableGet(GvMv("S"));
   if(d == 0 || !GlobalVariableCheck(GvMv("A")) || TimeCurrent() - (datetime)GlobalVariableGet(GvMv("A")) > 1800) return;
   g_mv = d; g_mvStart = s; g_mvPivot = GlobalVariableGet(GvMv("P")); g_mvPivotBar = (datetime)GlobalVariableGet(GvMv("B"));
   g_leg = 0; g_lastSigTxt = (d > 0 ? "ALTA " : "QUEDA ") + TimeToString(s, TIME_MINUTES);
   Event("MOVE_RESTORED", StringFormat("%s desde %s", d > 0 ? "alta" : "queda", CsvTime(s)));
  }

void ExitRemember(const ulong id, const string why)
  { g_exitTk[g_exitIx] = StringFormat("%I64u|%s", id, why); g_exitIx = (g_exitIx + 1) % 256; }

string ExitRecall(const ulong id)
  {
   string p = StringFormat("%I64u|", id);
   for(int k = 1; k <= 256; k++)
     {
      int i = (g_exitIx - k + 256) % 256;
      if(StringFind(g_exitTk[i], p) == 0) return StringSubstr(g_exitTk[i], StringLen(p));
     }
   return "";
  }

//+------------------------------------------------------------------+
//| Execucao                                                         |
//+------------------------------------------------------------------+
bool RetOk(const uint rc)
  { return rc == TRADE_RETCODE_DONE || rc == TRADE_RETCODE_PLACED || rc == TRADE_RETCODE_DONE_PARTIAL; }

int FlyCount(const int dir = 0)
  {
   int n = 0;
   for(int i = 0; i < MAX_FLY; i++) if(g_fly[i].on && (dir == 0 || g_fly[i].dir == dir)) n++;
   return n;
  }

void FlyExpire()
  {
   for(int i = 0; i < MAX_FLY; i++)
     {
      if(!g_fly[i].on || g_now - g_fly[i].ms < 5000) continue;
      g_fly[i].on = false;
      // ordem sem confirmacao: novas entradas so depois de 10 s, com posicoes e ordens ja atualizadas
      g_uncertainUntil = g_now + 10000;
      Event("ORDER_TIMEOUT", "ordem sem confirmacao em 5 s");
     }
  }

void OnReject(const string what, const uint rc)
  {
   g_rejects++;
   if(InpUseRejectPause && g_rejects >= InpMaxRejects)
     {
      g_rejects = 0; g_rejPauseUntil = TimeCurrent() + InpRejectPauseSec;
      Event("CIRCUIT_BREAKER", StringFormat("%d rejeicoes seguidas (%s): entradas pausadas %d s", InpMaxRejects, what, InpRejectPauseSec), rc);
     }
  }

bool SendReq(MqlTradeRequest &rq, MqlTradeResult &rs)
  {
   ResetLastError();
   if(InpAsync) return OrderSendAsync(rq, rs);
   return OrderSend(rq, rs) && RetOk(rs.retcode);
  }

bool TriedRecently(const ulong tk)
  {
   for(int i = 0; i < 256; i++)
      if(g_tryTk[i] == tk && g_now - g_tryMs[i] < 1000) return true;
   return false;
  }

bool ClosePos(const ulong tk, const string why)
  {
   if(TriedRecently(tk) || HasPendingOrder(tk)) return false;
   if(!PositionSelectByTicket(tk)) return false;
   bool buy = PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY;
   ulong id = (ulong)PositionGetInteger(POSITION_IDENTIFIER);
   MqlTradeRequest rq; MqlTradeResult rs; ZeroMemory(rq); ZeroMemory(rs);
   rq.action = TRADE_ACTION_DEAL; rq.position = tk; rq.symbol = _Symbol;
   rq.volume = PositionGetDouble(POSITION_VOLUME);
   rq.type   = buy ? ORDER_TYPE_SELL : ORDER_TYPE_BUY;
   rq.price  = SymbolInfoDouble(_Symbol, buy ? SYMBOL_BID : SYMBOL_ASK);
   rq.deviation = (ulong)MathMax(InpDeviation, 0);
   rq.magic = (ulong)InpMagic; rq.type_filling = Filling();
   rq.comment = "QVHFX_" + why;
   ExitRemember(id, why);
   g_tryTk[g_tryIx] = tk; g_tryMs[g_tryIx] = g_now; g_tryIx = (g_tryIx + 1) % 256;
   bool ok = SendReq(rq, rs);
   Event(ok ? "CLOSE_SEND" : "CLOSE_REJECTED", StringFormat("%s ticket=%I64u err=%d %s", why, tk, ok ? 0 : GetLastError(), rs.comment), rs.retcode, !ok);
   return ok;
  }

double NormLot(const double v)
  {
   double mn = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN), mx = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX), st = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
   if(st <= 0) st = 1.0;
   return NormalizeDouble(MathMin(MathMax(MathFloor(v / st + 1e-9) * st, mn), mx), 2);
  }

bool OpenPos(const int dir, const string why)
  {
   int slot = -1;
   for(int i = 0; i < MAX_FLY; i++) if(!g_fly[i].on) { slot = i; break; }
   if(slot < 0) { EntryBlock(dir, "muitas ordens em voo"); return false; }
   bool buy = dir > 0;
   MqlTradeRequest rq; MqlTradeResult rs; ZeroMemory(rq); ZeroMemory(rs);
   rq.action = TRADE_ACTION_DEAL; rq.symbol = _Symbol; rq.volume = NormLot(InpLot);
   rq.type   = buy ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
   rq.price  = SymbolInfoDouble(_Symbol, buy ? SYMBOL_ASK : SYMBOL_BID);
   rq.deviation = (ulong)MathMax(InpDeviation, 0);
   rq.magic = (ulong)InpMagic; rq.type_filling = Filling();
   rq.comment = (dir == g_mv ? "QVHFX_PERNA" : "QVHFX_REPIQUE");
   int n, b; double vol; Floating(n, vol, b);
   double vmax = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_LIMIT);
   if(vmax > 0 && vol + (FlyCount() + 1) * rq.volume > vmax + 1e-9) { EntryBlock(dir, "limite de volume do simbolo"); return false; }
   double mg = 0;
   if(!OrderCalcMargin(rq.type, _Symbol, rq.volume, rq.price, mg))
     { if(!MQLInfoInteger(MQL_TESTER)) { EntryBlock(dir, "margem nao calculada"); return false; } }
   else if(mg > AccountInfoDouble(ACCOUNT_MARGIN_FREE)) { EntryBlock(dir, StringFormat("margem insuficiente: precisa %.2f", mg)); return false; }

   g_fly[slot].on = true; g_fly[slot].req = 0; g_fly[slot].order = 0; g_fly[slot].dir = dir; g_fly[slot].ms = g_now;
   g_lastEntryMs = g_now;
   bool ok = SendReq(rq, rs);
   if(!ok)
     {
      if(rs.retcode != TRADE_RETCODE_TIMEOUT) g_fly[slot].on = false;   // timeout: o slot expira sozinho e trava 10 s
      OnReject("entrada", rs.retcode);
     }
   else if(g_fly[slot].on) { g_fly[slot].req = rs.request_id; g_fly[slot].order = rs.order; }
   Event(ok ? "ORDER_SEND" : "ORDER_REJECTED", StringFormat("%s %s lote=%.2f preco=%s err=%d %s", buy ? "BUY" : "SELL", why, rq.volume,
         DoubleToString(rq.price, _Digits), ok ? 0 : GetLastError(), rs.comment), rs.retcode, !ok);
   return ok;
  }

//+------------------------------------------------------------------+
//| Historico do dia (recarregar o EA nao zera nada)                 |
//+------------------------------------------------------------------+
void ScanDay()
  {
   datetime now = TimeCurrent(), d0 = DayStart(now);
   if(d0 != g_dayKey)
     {
      if(!HistorySelect(d0 - 60 * 86400, d0 - 1)) { g_histOk = false; return; }   // entradas antigas que podem fechar hoje
      int od = HistoryDealsTotal(), no = 0;
      ArrayResize(g_oldIds, od);
      for(int i = 0; i < od; i++)
        {
         ulong d = HistoryDealGetTicket(i);
         if(d != 0 && HistoryDealGetString(d, DEAL_SYMBOL) == _Symbol && HistoryDealGetInteger(d, DEAL_MAGIC) == InpMagic
            && HistoryDealGetInteger(d, DEAL_ENTRY) == DEAL_ENTRY_IN) g_oldIds[no++] = HistoryDealGetInteger(d, DEAL_POSITION_ID);
        }
      ArrayResize(g_oldIds, no); if(no > 0) ArraySort(g_oldIds);
      g_dayKey = d0; g_dirty = true;
      g_lossLatched = GlobalVariableCheck(g_lossGv) && (datetime)GlobalVariableGet(g_lossGv) == d0;
      Event("DAY_RESET", CsvTime(d0));
     }
   if(!g_dirty && now - g_lastScan < 30) return;
   if(now == g_lastScan && g_histOk) return;         // no maximo uma releitura por segundo
   g_lastScan = now;
   g_histOk = HistorySelect(d0, now + 86400);
   if(!g_histOk) return;
   g_dirty = false;
   int nd = HistoryDealsTotal(), ni = 0;
   long ids[]; ArrayResize(ids, nd);
   g_dayNet = 0;
   for(int i = 0; i < nd; i++)
     {
      ulong d = HistoryDealGetTicket(i);
      if(d == 0 || HistoryDealGetString(d, DEAL_SYMBOL) != _Symbol || HistoryDealGetInteger(d, DEAL_MAGIC) != InpMagic) continue;
      if(HistoryDealGetInteger(d, DEAL_ENTRY) == DEAL_ENTRY_IN) ids[ni++] = HistoryDealGetInteger(d, DEAL_POSITION_ID);
     }
   ArrayResize(ids, ni); if(ni > 0) ArraySort(ids);
   g_dayTrades = ni;
   for(int i = 0; i < nd; i++)
     {
      ulong d = HistoryDealGetTicket(i);
      if(d == 0 || HistoryDealGetString(d, DEAL_SYMBOL) != _Symbol) continue;
      long ty = HistoryDealGetInteger(d, DEAL_TYPE);
      if(ty != DEAL_TYPE_BUY && ty != DEAL_TYPE_SELL) continue;
      bool mine = HistoryDealGetInteger(d, DEAL_MAGIC) == InpMagic;
      if(!mine)                                        // fechamento manual de posicao do EA
        {
         long id = HistoryDealGetInteger(d, DEAL_POSITION_ID);
         if(ni > 0) mine = ids[ArrayBsearch(ids, id)] == id;
         if(!mine && ArraySize(g_oldIds) > 0) mine = g_oldIds[ArrayBsearch(g_oldIds, id)] == id;
        }
      if(!mine) continue;
      g_dayNet += HistoryDealGetDouble(d, DEAL_PROFIT) + HistoryDealGetDouble(d, DEAL_COMMISSION)
                + HistoryDealGetDouble(d, DEAL_SWAP) + HistoryDealGetDouble(d, DEAL_FEE);
     }
  }

void CheckDailyLoss()
  {
   if(!InpUseDailyLoss || !g_histOk || g_lossLatched) return;
   int n, b; double v; double f = Floating(n, v, b);
   if(g_dayNet + f > -InpDailyLoss) return;
   g_lossLatched = true;
   GlobalVariableSet(g_lossGv, (double)g_dayKey);
   Event("KILL_SWITCH", StringFormat("perda diaria: realizado=%.2f flutuante=%.2f limite=%.2f", g_dayNet, f, InpDailyLoss));
  }

//+------------------------------------------------------------------+
//| Gerenciamento (a cada tick, independe de entrada)                |
//+------------------------------------------------------------------+
bool TrailExit(const ulong tk, const double pts)
  {
   double peak = StateGet(tk);
   if(peak <= 0) { if(pts + 1e-9 >= g_trailOn) StateSet(tk, pts); return false; }
   if(pts > peak) { StateSet(tk, pts); return false; }
   if(pts > peak - g_pull + 1e-9) return false;
   if(pts > 0) return true;
   StateSet(tk, 0);                                   // gap para o prejuizo: nao fecha no negativo
   return false;
  }

void Manage()
  {
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong tk; if(!SelectMine(i, tk)) continue;
      double pts = SelectedPts(), money; if(!SelectedMoney(money)) continue;
      double vol = PositionGetDouble(POSITION_VOLUME);
      double per = vol > 0 ? money * 0.01 / vol : 0;   // liquido por 0.01 lote
      // alvo e trailing so fecham com lucro LIQUIDO (apos comissao e swap)
      if(InpUseTakePoints && pts + 1e-9 >= g_take && money > 0) { ClosePos(tk, "ALVO_DIST"); continue; }
      if(InpUseTakeMoney && per + 1e-9 >= InpTakeMoney) { ClosePos(tk, "ALVO_DINHEIRO"); continue; }
      if(InpUseTrailing && TrailExit(tk, pts) && money > 0) { ClosePos(tk, "TRAILING"); continue; }
      if(InpUseStopPoints && pts - 1e-9 <= -(g_fx ? InpStopPointsFX : InpStopPointsXAU)) { ClosePos(tk, "STOP_DIST"); continue; }
      if(InpUseStopMoney && per - 1e-9 <= -InpStopMoney) ClosePos(tk, "STOP_DINHEIRO");
     }
  }

void CloseAll(const string why)
  {
   for(int i = PositionsTotal() - 1; i >= 0; i--) { ulong tk; if(SelectMine(i, tk)) ClosePos(tk, why); }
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
   if(EodNow()) return "Fechamento do dia";
   if(InpUseFridayStop && WeekDay() == 5 && NowMin() >= InpFridayHour * 60 + InpFridayMinute) return "Sexta: fim das entradas";
   if(!InHours()) return "Fora do horario";
   if(g_lossLatched) return "Limite de perda diaria";
   if(InpUseDailyGoal && g_dayNet >= InpDailyGoal) return "Meta diaria atingida";
   if(InpUseMaxTrades && g_dayTrades + FlyCount() >= InpMaxTrades) return "Maximo de operacoes do dia";
   if(TimeCurrent() < g_rejPauseUntil) return "Pausa por rejeicoes";
   if(g_now < g_uncertainUntil) return "Ordem sem confirmacao";
   MqlTick tk;
   if(!SymbolInfoTick(_Symbol, tk) || tk.bid <= 0 || tk.ask <= 0 || tk.ask < tk.bid) return "Cotacao invalida";
   if(InpUseMaxSpread && (tk.ask - tk.bid) / g_unit > g_spreadMax + 1e-9) return "Spread alto";
   return "";
  }

//+------------------------------------------------------------------+
//| Sinal (so velas fechadas): 1 alta, -1 queda, 0 nada              |
//| Igual a v2: vela 1 = ultima contraria (shift 4), vela 4 = shift 1|
//+------------------------------------------------------------------+
int CheckDir(const MqlRates &r[], const int dir)
  {
   double b[]; int n = ArraySize(r);
   ArrayResize(b, n);
   for(int i = 0; i < n; i++)
      b[i] = dir < 0 ? MathMax(r[i].open, r[i].close) : -MathMin(r[i].open, r[i].close);
   int v1 = QV_COUNT - 1, v2 = v1 - 1;
   if(dir < 0 ? r[v1].close < r[v1].open : r[v1].close > r[v1].open) return 0;
   if(dir < 0 ? r[v2].close >= r[v2].open : r[v2].close <= r[v2].open) return 0;
   int pv = b[v2] > b[v1] ? v2 : v1;
   for(int i = v1 + 1; i <= v1 + InpLookback; i++) if(b[i] > b[pv] + _Point * 0.1) return 0;
   for(int i = 0; i < v2; i++)                     if(b[i] > b[pv] + _Point * 0.1) return 0;
   if(InpNetDirection && (dir < 0 ? r[0].close >= r[v1].close : r[0].close <= r[v1].close)) return 0;
   double avg = 0;
   for(int i = v1; i <= v1 + InpLookback; i++) avg += r[i].high - r[i].low;
   avg /= InpLookback + 1;
   double depth = 0;
   for(int i = pv; i <= v1 + InpLookback; i++)
      depth = MathMax(depth, b[pv] - (dir < 0 ? MathMin(r[i].open, r[i].close) : -MathMax(r[i].open, r[i].close)));
   double move = dir < 0 ? b[pv] - r[0].close : r[0].close + b[pv];
   depth = MathMax(depth, move);
   if(InpUseMinDepth && depth + _Point * 0.1 < InpMinDepth * avg)
     {
      g_shallow = StringFormat("%s;%s pouco esticado: %.2f %s, minimo %.2f", dir < 0 ? "SELL" : "BUY", dir < 0 ? "topo" : "fundo", depth / g_unit, g_uTxt, InpMinDepth * avg / g_unit);
      return 0;
     }
   if(InpUseMinMove && move + _Point * 0.1 < InpMinMove * avg)
     {
      g_shallow = StringFormat("%s;%s raso: andou %.2f %s, minimo %.2f", dir < 0 ? "SELL" : "BUY", dir < 0 ? "topo" : "fundo", move / g_unit, g_uTxt, InpMinMove * avg / g_unit);
      return 0;
     }
   return dir;
  }

int Signal()
  {
   MqlRates r[]; ArraySetAsSeries(r, true);
   int need = QV_COUNT + InpLookback + 1;
   if(CopyRates(_Symbol, g_tf, 1, need, r) != need) { Event("ERROR", "velas insuficientes", GetLastError()); return 0; }
   int s = InpAllowSell ? CheckDir(r, -1) : 0;
   int b = InpAllowBuy ? CheckDir(r, 1) : 0;
   if(s != 0 && b != 0) { Event("BLOCK", "sinal duplo ambiguo"); return 0; }
   return s + b;
  }

//+------------------------------------------------------------------+
//| Movimento                                                        |
//+------------------------------------------------------------------+
void MoveStart(const int dir)
  {
   g_mv = dir; g_mvStart = iTime(_Symbol, g_tf, 0); g_mvPivotBar = iTime(_Symbol, g_tf, QV_COUNT); g_mvCount = 0; g_leg = 0;
   g_mvPivot = dir < 0 ? iHigh(_Symbol, g_tf, iHighest(_Symbol, g_tf, MODE_HIGH, QV_COUNT, 1))
                       : iLow(_Symbol, g_tf, iLowest(_Symbol, g_tf, MODE_LOW, QV_COUNT, 1));
   g_lastSigTxt = (dir > 0 ? "ALTA " : "QUEDA ") + TimeToString(g_mvStart, TIME_MINUTES);
   MvSave();
   Event("MOVE_START", StringFormat("%s pivo=%s", dir > 0 ? "alta" : "queda", DoubleToString(g_mvPivot, _Digits)));
   Decision(dir > 0 ? "BUY" : "SELL", "MOVE_START", "4 velas");
  }

void MoveEnd(const string why)
  {
   if(g_mv == 0) return;
   Event("MOVE_END", StringFormat("%s motivo=%s entradas=%I64d", g_mv > 0 ? "alta" : "queda", why, g_mvCount));
   Decision(g_mv > 0 ? "BUY" : "SELL", "MOVE_END", why);
   g_lastEnd = why + " " + TimeToString(TimeCurrent(), TIME_MINUTES);
   g_mv = 0; g_leg = 0;
   MvSave();
   if(InpCloseAtEnd) CloseAll("FIM_MOVIMENTO");
  }

// fim por fundo/topo contrario ou lateralizacao, com velas fechadas
void CheckMoveBars()
  {
   if(g_mv == 0) return;
   int first = iBarShift(_Symbol, g_tf, g_mvPivotBar);
   if(first < 1) return;
   int need = MathMax(first, MathMax(10, InpLatBars));
   MqlRates r[]; ArraySetAsSeries(r, true);
   if(CopyRates(_Symbol, g_tf, 1, need, r) != need) { Event("ERROR", "velas insuficientes no movimento", GetLastError()); return; }
   double avg = 0;
   for(int i = 0; i < 10; i++) avg += r[i].high - r[i].low;
   avg /= 10.0;
   if(avg <= 0) return;
   if(InpEndOnReversal)
     {
      double ext = g_mv < 0 ? DBL_MAX : -DBL_MAX;
      for(int i = 0; i < first; i++) ext = g_mv < 0 ? MathMin(ext, r[i].low) : MathMax(ext, r[i].high);
      double back = g_mv < 0 ? r[0].close - ext : ext - r[0].close;
      bool opposite = g_mv < 0 ? r[0].close > r[0].open : r[0].close < r[0].open;
      if(opposite && back + _Point * 0.1 >= InpEndRetrace * avg) { MoveEnd(g_mv < 0 ? "formou fundo" : "formou topo"); return; }
     }
   if(InpEndOnLateral)
     {
      int since = iBarShift(_Symbol, g_tf, g_mvStart);     // velas fechadas desde o sinal
      if(since < InpLatBars || first <= InpLatBars) return;
      double hi = -DBL_MAX, lo = DBL_MAX, oldExt = g_mv < 0 ? DBL_MAX : -DBL_MAX;
      for(int i = 0; i < InpLatBars; i++) { hi = MathMax(hi, r[i].high); lo = MathMin(lo, r[i].low); }
      for(int i = InpLatBars; i < first; i++) oldExt = g_mv < 0 ? MathMin(oldExt, r[i].low) : MathMax(oldExt, r[i].high);
      bool noNew = g_mv < 0 ? lo + _Point * 0.1 >= oldExt : hi - _Point * 0.1 <= oldExt;
      if(noNew && hi - lo <= InpLatMult * avg) MoveEnd("lateralizou");
     }
  }

void EntryBlock(const int dir, const string why)
  {
   if(why == g_lastEntryBlock) return;
   g_lastEntryBlock = why;
   Decision(dir > 0 ? "BUY" : "SELL", "BLOCK", why, false);
  }

void TryEntry(const int dir, const string why)
  {
   if(dir == g_mv ? !InpTradeTrend : !InpTradePullback) return;
   string block = BlockReason();
   if(block == "" && g_now - g_lastEntryMs < InpMinIntervalMs) block = "intervalo minimo";
   if(block == "")
     {
      int n, b; double v; double f = Floating(n, v, b);
      int side = dir > 0 ? b : n - b;
      if(n + FlyCount() >= InpMaxPositions) block = "maximo de operacoes juntas";
      else if(side + FlyCount(dir) >= InpMaxPerSide) block = "maximo por lado";
      else if(InpUseMaxFloat && f <= -InpMaxFloat) block = "flutuante negativo no limite";
     }
   if(block != "") { EntryBlock(dir, block); return; }
   g_lastEntryBlock = "";
   if(OpenPos(dir, why)) Decision(dir > 0 ? "BUY" : "SELL", "ENTER", why, false);
  }

// micro pernas: avanco de STEP entra de novo; volta de TURN troca perna <-> repique
void MicroTick(const MqlTick &q)
  {
   if(g_mv == 0) return;
   double mid = (q.bid + q.ask) / 2.0;
   if(InpEndOnPivot && (g_mv < 0 ? q.bid > g_mvPivot + _Point * 0.1 : q.ask < g_mvPivot - _Point * 0.1))
     { MoveEnd(g_mv < 0 ? "rompeu o topo" : "rompeu o fundo"); return; }
   if(InpUseMaxMinutes && TimeCurrent() - g_mvStart >= InpMaxMinutes * 60) { MoveEnd("tempo maximo"); return; }
   if(g_leg == 0) { g_leg = g_mv; g_legExt = mid; g_anchor = mid; TryEntry(g_mv, "inicio"); return; }
   if((mid - g_legExt) * g_leg > 0) g_legExt = mid;
   else if((g_legExt - mid) * g_leg + 1e-9 >= g_turn * g_unit)
     {
      g_leg = -g_leg; g_legExt = mid; g_anchor = mid;
      TryEntry(g_leg, g_leg == g_mv ? "volta a perna" : "repique");
      return;
     }
   if((mid - g_anchor) * g_leg + 1e-9 >= g_step * g_unit)
     {
      g_anchor = mid;                                 // nao persegue avanco bloqueado
      TryEntry(g_leg, g_leg == g_mv ? "avanco da perna" : "avanco do repique");
     }
  }

void OnNewBar()
  {
   datetime t0 = iTime(_Symbol, g_tf, 0);
   if(t0 <= 0 || t0 == g_lastBar) return;
   if(g_lastBar <= 0) { g_lastBar = t0; return; }      // historico carregou agora: espera a proxima vela
   g_lastBar = t0;
   // buraco (pausa diaria, fim de semana, feriado): encerra o movimento. Virada do dia sem buraco segue.
   bool gap = t0 - iTime(_Symbol, g_tf, 1) > PeriodSeconds(g_tf) + 1800;
   if(gap && g_mv != 0) MoveEnd("mercado fechou");
   g_shallow = "";
   int dir = Signal();
   if(dir == 0)
     {
      int k = StringFind(g_shallow, ";");
      if(k > 0) Decision(StringSubstr(g_shallow, 0, k), "BLOCK", StringSubstr(g_shallow, k + 1), false);
      CheckMoveBars();
      return;
     }
   if(gap) { Decision(dir > 0 ? "BUY" : "SELL", "BLOCK", "sinal velho (mercado fechado)"); return; }
   if(dir == g_mv) { CheckMoveBars(); if(g_mv != 0) return; }   // mesmo sentido: segue o movimento atual
   else if(g_mv != 0) MoveEnd("sinal contrario das 4 velas");
   MoveStart(dir);
  }

//+------------------------------------------------------------------+
//| Painel                                                           |
//+------------------------------------------------------------------+
void UpdateState(const string block)
  {
   g_stateLabel = block != "" ? "BLOQUEADO" : (g_mv != 0 ? (g_leg == g_mv ? "PERNA" : "REPIQUE") : "AGUARDANDO");
   g_stateReason = block != "" ? block : (g_mv != 0 ? (g_mv > 0 ? "Movimento de alta em andamento" : "Movimento de queda em andamento") : "Aguardando topo ou fundo com 4 velas");
   if(block != g_lastBlock && TimeCurrent() - g_lastBlockLog >= 5)
     {
      g_lastBlock = block; g_lastBlockLog = TimeCurrent();
      Event(block == "" ? "MARKET_STATE" : "BLOCK", block == "" ? "liberado" : block, 0, !MQLInfoInteger(MQL_TESTER));
     }
  }

void Draw()
  {
   if(!g_panelOn) return;
   static ulong last = 0;
   if(GetTickCount64() - last < 300) return;
   last = GetTickCount64();
   g_ui.SetState(g_stateLabel, g_stateLabel == "BLOQUEADO" ? LZM1_WARN : LZM1_PROFIT, g_stateReason);
   int n, b; double v; double f = Floating(n, v, b);
   g_ui.SetFloating(f);
   g_ui.BeginModule("QUATRO VELAS HFT");
   g_ui.Row("Movimento", g_mv == 0 ? "nenhum" : g_lastSigTxt);
   g_ui.Row("Ultimo fim", g_lastEnd);
   g_ui.Row("Posicoes C / V", StringFormat("%d / %d (max %d)", b, n - b, InpMaxPositions));
   g_ui.Row("Passo / alvo", StringFormat("%g / %s", g_step, InpUseTakePoints ? StringFormat("%g %s", g_take, g_uTxt) : InpUseTakeMoney ? StringFormat("%g moeda", InpTakeMoney) : "trailing"));
   g_ui.Row("Entradas do mov.", StringFormat("%I64d", g_mvCount));
   g_ui.Row("Operacoes hoje", InpUseMaxTrades ? StringFormat("%d / %d", g_dayTrades, InpMaxTrades) : IntegerToString(g_dayTrades));
   g_ui.Row("Limite diario", InpUseDailyLoss ? StringFormat("-%.2f%s", InpDailyLoss, g_lossLatched ? " ATINGIDO" : "") : "DESLIGADO",
            (g_lossLatched || !InpUseDailyLoss) ? LZM1_WARN : LZM1_TEXT);
   string sl = (InpUseStopPoints ? StringFormat("%g %s ", g_fx ? InpStopPointsFX : InpStopPointsXAU, g_uTxt) : "") + (InpUseStopMoney ? StringFormat("%g moeda", InpStopMoney) : "");
   g_ui.Row("Stop loss", sl == "" ? "SEM SL" : sl, sl == "" ? LZM1_WARN : LZM1_TEXT);
   g_ui.Refresh();
  }

//+------------------------------------------------------------------+
//| Ciclo principal                                                  |
//+------------------------------------------------------------------+
void Cycle()
  {
   MqlTick q;
   if(!SymbolInfoTick(_Symbol, q)) return;
   g_now = q.time_msc;
   ScanDay();
   FlyExpire();
   CheckDailyLoss();
   if(EodNow()) { if(g_mv != 0) MoveEnd("fim do dia"); CloseAll("FIM_DIA"); UpdateState("Fechamento do dia"); return; }
   if(q.bid > 0 && q.ask > 0) Manage();               // spread zero e normal: nao pode travar a saida
   OnNewBar();
   if(q.bid > 0 && q.ask >= q.bid) MicroTick(q);
   UpdateState(BlockReason());
  }

int Fail(const string msg)
  { Print(EA_NAME, " | EVENT=INIT_FAILED | ", msg); return INIT_PARAMETERS_INCORRECT; }

bool XSet(const string k, const string v)
  {
   if(k=="TF") { g_tf = v=="5" ? PERIOD_M5 : v=="15" ? PERIOD_M15 : v=="2" ? PERIOD_M2 : PERIOD_M1; return true; }
   if(k=="InpMagic") { InpMagic=StringToInteger(v); return true; }
   if(k=="InpAllowBuy") { InpAllowBuy=(v=="true"); return true; }
   if(k=="InpAllowSell") { InpAllowSell=(v=="true"); return true; }
   if(k=="InpLookback") { InpLookback=(int)StringToInteger(v); return true; }
   if(k=="InpNetDirection") { InpNetDirection=(v=="true"); return true; }
   if(k=="InpUseMinDepth") { InpUseMinDepth=(v=="true"); return true; }
   if(k=="InpMinDepth") { InpMinDepth=StringToDouble(v); return true; }
   if(k=="InpUseMinMove") { InpUseMinMove=(v=="true"); return true; }
   if(k=="InpMinMove") { InpMinMove=StringToDouble(v); return true; }
   if(k=="InpTradeTrend") { InpTradeTrend=(v=="true"); return true; }
   if(k=="InpTradePullback") { InpTradePullback=(v=="true"); return true; }
   if(k=="InpStepXAU") { InpStepXAU=StringToDouble(v); return true; }
   if(k=="InpStepFX") { InpStepFX=StringToDouble(v); return true; }
   if(k=="InpTurnXAU") { InpTurnXAU=StringToDouble(v); return true; }
   if(k=="InpTurnFX") { InpTurnFX=StringToDouble(v); return true; }
   if(k=="InpMinIntervalMs") { InpMinIntervalMs=(int)StringToInteger(v); return true; }
   if(k=="InpUseMaxSpread") { InpUseMaxSpread=(v=="true"); return true; }
   if(k=="InpMaxSpreadXAU") { InpMaxSpreadXAU=StringToDouble(v); return true; }
   if(k=="InpMaxSpreadFX") { InpMaxSpreadFX=StringToDouble(v); return true; }
   if(k=="InpEndOnReversal") { InpEndOnReversal=(v=="true"); return true; }
   if(k=="InpEndRetrace") { InpEndRetrace=StringToDouble(v); return true; }
   if(k=="InpEndOnLateral") { InpEndOnLateral=(v=="true"); return true; }
   if(k=="InpLatBars") { InpLatBars=(int)StringToInteger(v); return true; }
   if(k=="InpLatMult") { InpLatMult=StringToDouble(v); return true; }
   if(k=="InpEndOnPivot") { InpEndOnPivot=(v=="true"); return true; }
   if(k=="InpUseMaxMinutes") { InpUseMaxMinutes=(v=="true"); return true; }
   if(k=="InpMaxMinutes") { InpMaxMinutes=(int)StringToInteger(v); return true; }
   if(k=="InpCloseAtEnd") { InpCloseAtEnd=(v=="true"); return true; }
   if(k=="InpStartHour") { InpStartHour=(int)StringToInteger(v); return true; }
   if(k=="InpStartMinute") { InpStartMinute=(int)StringToInteger(v); return true; }
   if(k=="InpEndHour") { InpEndHour=(int)StringToInteger(v); return true; }
   if(k=="InpEndMinute") { InpEndMinute=(int)StringToInteger(v); return true; }
   if(k=="InpUseFridayStop") { InpUseFridayStop=(v=="true"); return true; }
   if(k=="InpFridayHour") { InpFridayHour=(int)StringToInteger(v); return true; }
   if(k=="InpFridayMinute") { InpFridayMinute=(int)StringToInteger(v); return true; }
   if(k=="InpEodAtivo") { InpEodAtivo=(v=="true"); return true; }
   if(k=="InpEodHora") { InpEodHora=(int)StringToInteger(v); return true; }
   if(k=="InpEodMinuto") { InpEodMinuto=(int)StringToInteger(v); return true; }
   if(k=="InpEodSoSexta") { InpEodSoSexta=(v=="true"); return true; }
   if(k=="InpDeviation") { InpDeviation=(int)StringToInteger(v); return true; }
   if(k=="InpCommissionLot") { InpCommissionLot=StringToDouble(v); return true; }
   if(k=="InpAsync") { InpAsync=(v=="true"); return true; }
   if(k=="InpUseRejectPause") { InpUseRejectPause=(v=="true"); return true; }
   if(k=="InpMaxRejects") { InpMaxRejects=(int)StringToInteger(v); return true; }
   if(k=="InpRejectPauseSec") { InpRejectPauseSec=(int)StringToInteger(v); return true; }
   if(k=="InpLot") { InpLot=StringToDouble(v); return true; }
   if(k=="InpMaxPositions") { InpMaxPositions=(int)StringToInteger(v); return true; }
   if(k=="InpMaxPerSide") { InpMaxPerSide=(int)StringToInteger(v); return true; }
   if(k=="InpUseMaxFloat") { InpUseMaxFloat=(v=="true"); return true; }
   if(k=="InpMaxFloat") { InpMaxFloat=StringToDouble(v); return true; }
   if(k=="InpUseStopPoints") { InpUseStopPoints=(v=="true"); return true; }
   if(k=="InpStopPointsXAU") { InpStopPointsXAU=StringToDouble(v); return true; }
   if(k=="InpStopPointsFX") { InpStopPointsFX=StringToDouble(v); return true; }
   if(k=="InpUseStopMoney") { InpUseStopMoney=(v=="true"); return true; }
   if(k=="InpStopMoney") { InpStopMoney=StringToDouble(v); return true; }
   if(k=="InpUseTakePoints") { InpUseTakePoints=(v=="true"); return true; }
   if(k=="InpTakeXAU") { InpTakeXAU=StringToDouble(v); return true; }
   if(k=="InpTakeFX") { InpTakeFX=StringToDouble(v); return true; }
   if(k=="InpUseTakeMoney") { InpUseTakeMoney=(v=="true"); return true; }
   if(k=="InpTakeMoney") { InpTakeMoney=StringToDouble(v); return true; }
   if(k=="InpUseDailyGoal") { InpUseDailyGoal=(v=="true"); return true; }
   if(k=="InpDailyGoal") { InpDailyGoal=StringToDouble(v); return true; }
   if(k=="InpUseTrailing") { InpUseTrailing=(v=="true"); return true; }
   if(k=="InpTrailOnXAU") { InpTrailOnXAU=StringToDouble(v); return true; }
   if(k=="InpTrailOnFX") { InpTrailOnFX=StringToDouble(v); return true; }
   if(k=="InpPullXAU") { InpPullXAU=StringToDouble(v); return true; }
   if(k=="InpPullFX") { InpPullFX=StringToDouble(v); return true; }
   if(k=="InpUseDailyLoss") { InpUseDailyLoss=(v=="true"); return true; }
   if(k=="InpDailyLoss") { InpDailyLoss=StringToDouble(v); return true; }
   if(k=="InpUseMaxTrades") { InpUseMaxTrades=(v=="true"); return true; }
   if(k=="InpMaxTrades") { InpMaxTrades=(int)StringToInteger(v); return true; }
   if(k=="InpShowPanel") { InpShowPanel=(v=="true"); return true; }
   if(k=="InpCsv") { InpCsv=(v=="true"); return true; }
   if(k=="InpLogOrders") { InpLogOrders=(v=="true"); return true; }
   return false;
  }

int OnInit()
  {
   if(XCase < 1 || XCase > ArraySize(g_cases)) return INIT_PARAMETERS_INCORRECT;
   string kv[]; int nk = StringSplit(g_cases[XCase-1], ';', kv);
   for(int q = 0; q < nk; q++) { string a[]; if(StringSplit(kv[q], '=', a) != 2 || !XSet(a[0], a[1])) return INIT_PARAMETERS_INCORRECT; }
   g_w0 = XPer==0 ? D'2026.10.28' : XPer==1 ? D'2026.11.11' : D'2026.10.14';
   g_w1 = XPer==0 ? D'2026.11.11' : XPer==1 ? D'2026.11.26' : D'2026.10.28';
   if(InpMagic <= 0) return Fail("Magic deve ser > 0");
   ENUM_SYMBOL_CALC_MODE cm = (ENUM_SYMBOL_CALC_MODE)SymbolInfoInteger(_Symbol, SYMBOL_TRADE_CALC_MODE);
   string up = _Symbol; StringToUpper(up);
   bool metal = StringFind(up, "XAU") >= 0 || StringFind(up, "XAG") >= 0 || StringFind(up, "GOLD") >= 0;
   g_fx = !metal && (cm == SYMBOL_CALC_MODE_FOREX || cm == SYMBOL_CALC_MODE_FOREX_NO_LEVERAGE);
   g_unit = g_fx ? (_Digits == 3 || _Digits == 5 ? _Point * 10.0 : _Point) : 1.0;
   g_uTxt = g_fx ? "pips" : "preco";
   if(g_unit <= 0) return Fail("simbolo sem dados de preco");
   if(InpCommissionLot < 0) return Fail("comissao nao pode ser negativa");
   if(AccountInfoInteger(ACCOUNT_MARGIN_MODE) != ACCOUNT_MARGIN_MODE_RETAIL_HEDGING) return Fail("exige conta HEDGING (compra e venda independentes)");
   g_step = g_fx ? InpStepFX : InpStepXAU; g_turn = g_fx ? InpTurnFX : InpTurnXAU; g_take = g_fx ? InpTakeFX : InpTakeXAU;
   g_trailOn = g_fx ? InpTrailOnFX : InpTrailOnXAU; g_pull = g_fx ? InpPullFX : InpPullXAU; g_spreadMax = g_fx ? InpMaxSpreadFX : InpMaxSpreadXAU;
   if(g_step <= 0 || g_turn <= 0) return Fail("passo e volta devem ser > 0");
   if(InpMinIntervalMs < 0) return Fail("intervalo deve ser >= 0");
   if(InpUseMaxSpread && g_spreadMax <= 0) return Fail("spread maximo invalido");
   if(!InpTradeTrend && !InpTradePullback) return Fail("perna e repique desligados");
   if(!InpAllowBuy && !InpAllowSell) return Fail("alta e queda desligadas");
   if(InpLookback < 2) return Fail("velas anteriores deve ser >= 2");
   if(InpUseMinDepth && InpMinDepth <= 0) return Fail("esticado invalido");
   if(InpUseMinMove && InpMinMove <= 0) return Fail("raso invalido");
   if(InpEndOnReversal && InpEndRetrace <= 0) return Fail("fim por fundo/topo invalido");
   if(InpEndOnLateral && (InpLatBars < 1 || InpLatMult <= 0)) return Fail("lateral invalido");
   if(InpUseMaxMinutes && InpMaxMinutes < 1) return Fail("tempo maximo invalido");
   if(InpUseTakePoints && g_take <= 0) return Fail("alvo em distancia invalido");
   if(InpUseTakeMoney && InpTakeMoney <= 0) return Fail("alvo em dinheiro invalido");
   if(InpUseTrailing && (g_trailOn <= 0 || g_pull <= 0)) return Fail("trailing invalido");
   if(!InpUseTakePoints && !InpUseTakeMoney && !InpUseTrailing) return Fail("ligue um alvo ou o trailing (sem saida no lucro)");
   if(InpUseStopPoints && (g_fx ? InpStopPointsFX : InpStopPointsXAU) <= 0) return Fail("stop em distancia invalido");
   if(InpUseStopMoney && InpStopMoney <= 0) return Fail("stop em dinheiro invalido");
   if(InpMaxPositions < 1 || InpMaxPerSide < 1) return Fail("maximo de operacoes deve ser >= 1");
   if(InpUseMaxFloat && InpMaxFloat <= 0) return Fail("flutuante maximo invalido");
   if(InpUseRejectPause && (InpMaxRejects < 1 || InpRejectPauseSec < 1)) return Fail("pausa por rejeicoes invalida");
   if(InpLot <= 0 || InpLot + 1e-9 < SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN)) return Fail("lote menor que o minimo do simbolo");
   if(InpUseDailyLoss && InpDailyLoss <= 0) return Fail("perda diaria invalida");
   if(InpUseDailyGoal && InpDailyGoal <= 0) return Fail("meta diaria invalida");
   if(InpUseMaxTrades && InpMaxTrades < 1) return Fail("maximo de operacoes invalido");

   for(int i = 0; i < MAX_FLY; i++) g_fly[i].on = false;
   ArrayInitialize(g_tryTk, 0); ArrayInitialize(g_tryMs, 0);
   g_lossGv = StringFormat("QVHFX_D%I64d_%s", InpMagic, _Symbol);
   if(!MQLInfoInteger(MQL_TESTER)) StatePrune();
   g_mv = 0; g_leg = 0; g_dirty = true; g_histOk = false; g_dayKey = 0; g_lastScan = 0; g_lastEntryMs = 0; g_uncertainUntil = 0; g_rejects = 0; g_rejPauseUntil = 0;
   ScanDay();
   g_lastBar = iTime(_Symbol, g_tf, 0);            // nao entra em sinal de vela que ja abriu
   MvRestore();

   g_panelOn = InpShowPanel && (!MQLInfoInteger(MQL_TESTER) || MQLInfoInteger(MQL_VISUAL_MODE));
   if(g_panelOn) g_ui.Init(EA_NAME, "v" + EA_VER, InpMagic, InpMagic, InpDeviation);
   EventSetTimer(MQLInfoInteger(MQL_TESTER) ? 30 : 1);

   Event("INIT", StringFormat("tf=%s alta=%s queda=%s velas=%d 4a_sentido=%s esticado=%s(%.2f) raso=%s(%.2f)", EnumToString((ENUM_TIMEFRAMES)g_tf),
         InpAllowBuy ? "on" : "off", InpAllowSell ? "on" : "off", InpLookback, InpNetDirection ? "on" : "off", InpUseMinDepth ? "on" : "off", InpMinDepth,
         InpUseMinMove ? "on" : "off", InpMinMove));
   Event("INIT", StringFormat("micro perna=%s repique=%s passo=%.2f volta=%.2f intervalo=%dms spread=%s(%.2f) async=%s lote=%.2f max=%d lado=%d flut=%s(%.2f)",
         InpTradeTrend ? "on" : "off", InpTradePullback ? "on" : "off", g_step, g_turn, InpMinIntervalMs, InpUseMaxSpread ? "on" : "off", g_spreadMax,
         InpAsync ? "on" : "off", InpLot, InpMaxPositions, InpMaxPerSide, InpUseMaxFloat ? "on" : "off", InpMaxFloat));
   Event("INIT", StringFormat("fim fundo=%s(%.2f) lateral=%s(%d/%.2f) pivo=%s tempo=%s(%d) fecha_no_fim=%s", InpEndOnReversal ? "on" : "off", InpEndRetrace,
         InpEndOnLateral ? "on" : "off", InpLatBars, InpLatMult, InpEndOnPivot ? "on" : "off", InpUseMaxMinutes ? "on" : "off", InpMaxMinutes, InpCloseAtEnd ? "on" : "off"));
   Event("INIT", StringFormat("alvo_dist=%s(%.2f) alvo_moeda=%s(%.2f) trailing=%s(%.2f/%.2f) stop_dist=%s stop_moeda=%s(%.2f) perda_dia=%s(%.2f) meta=%s(%.2f)",
         InpUseTakePoints ? "on" : "off", g_take, InpUseTakeMoney ? "on" : "off", InpTakeMoney, InpUseTrailing ? "on" : "off", g_trailOn, g_pull,
         InpUseStopPoints ? "on" : "off", InpUseStopMoney ? "on" : "off", InpStopMoney, InpUseDailyLoss ? "on" : "off", InpDailyLoss, InpUseDailyGoal ? "on" : "off", InpDailyGoal));
   Event("INIT", StringFormat("horario=%02d:%02d-%02d:%02d eod=%s %02d:%02d so_sexta=%s sexta=%s %02d:%02d unidade=%s comissao_lote=%.2f moeda=%s tick=%g valor_tick=%g", InpStartHour, InpStartMinute, InpEndHour, InpEndMinute,
         InpEodAtivo ? "on" : "off", InpEodHora, InpEodMinuto, InpEodSoSexta ? "on" : "off", InpUseFridayStop ? "on" : "off", InpFridayHour, InpFridayMinute,
         g_uTxt, InpCommissionLot, AccountInfoString(ACCOUNT_CURRENCY), SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE), SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE)));
   return INIT_SUCCEEDED;
  }

void OnDeinit(const int reason)
  {
   EventKillTimer();
   Event("DEINIT", "motivo=" + IntegerToString(reason));
   CsvFlush(true);
   if(g_panelOn) g_ui.Destroy();
  }

double OnTester()
  {
   double eot = 0; int neot = 0, win = 0, outs = 0;
   if(HistorySelect(0, TimeCurrent() + 86400))
      for(int i = HistoryDealsTotal() - 1; i >= 0; i--)
        {
         ulong d = HistoryDealGetTicket(i); if(HistoryDealGetInteger(d, DEAL_ENTRY) != DEAL_ENTRY_OUT) continue;
         double p = HistoryDealGetDouble(d, DEAL_PROFIT); outs++; if(p > 0) win++;
         if(StringFind(HistoryDealGetString(d, DEAL_COMMENT), "end of test") >= 0) { eot += p; neot++; }
        }
   int h = FileOpen(StringFormat("QVH50_%d_%d.txt", XCase, XPer), FILE_WRITE | FILE_TXT | FILE_ANSI | FILE_COMMON);
   if(h != INVALID_HANDLE)
     {
      FileWriteString(h, StringFormat("%d;%d;%.2f;%.0f;%.3f;%.2f;%d;%d;%.2f;%d;%.2f", XCase, XPer, TesterStatistics(STAT_PROFIT), TesterStatistics(STAT_TRADES),
         TesterStatistics(STAT_PROFIT_FACTOR), TesterStatistics(STAT_EQUITY_DDREL_PERCENT), win, neot, eot, g_maxPos, TesterStatistics(STAT_MAX_LOSSTRADE)));
      FileClose(h);
     }
   return TesterStatistics(STAT_PROFIT);
  }

void OnTick() {
   if(TimeCurrent() < g_w0 || g_stopSent) return;
   if(TimeCurrent() >= g_w1) { g_stopSent = true; TesterStop(); return; }
   g_maxPos = MathMax(g_maxPos, PositionsTotal()); if(g_panelOn) g_ui.PollTester(); Cycle(); Draw(); }

void OnTimer()
  {
   if(TimeCurrent() < g_w0 || g_stopSent) return;
   ScanDay();
   if(EodNow()) CloseAll("FIM_DIA");
   if(g_mv != 0) GlobalVariableSet(GvMv("A"), (double)TimeCurrent());
   static datetime lastPrune = 0;
   if(!MQLInfoInteger(MQL_TESTER) && TimeLocal() - lastPrune >= 300) { lastPrune = TimeLocal(); StatePrune(); }
   CsvFlush(false);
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
   int nd = HistoryDealsTotal(), outs = 0;
   double vin = 0, vout = 0, pin = 0, pout = 0, gross = 0, comm = 0, swp = 0, fee = 0;
   datetime tin = 0, tout = 0; string dir = "", cm = ""; long reason = -1; bool mine = false;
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
      else { vout += v; pout += v * px; outs++; tout = (datetime)HistoryDealGetInteger(d, DEAL_TIME); reason = HistoryDealGetInteger(d, DEAL_REASON); }
     }
   if(!mine || vin <= 0 || vout + 1e-9 < vin) return;
   string why = ExitRecall(pid);
   if(why == "") why = reason == DEAL_REASON_EXPERT ? "EA_OU_PAINEL" : (reason == DEAL_REASON_SO ? "EMERGENCY" : "MANUAL_OU_SERVIDOR");
   MqlDateTime t; TimeToStruct(tin, t);
   CsvAppend(2, "trades",
      "schema_version;trade_id;ea_name;ea_version;symbol;timeframe;magic;direction;entry_time;exit_time;duration_sec;volume;entry_price;exit_price;"
      "gross_profit;commission;swap;fee;net_profit;exit_reason;deal_reason;exit_deals;day_of_week;account_currency;comment",
      StringFormat("%s;%I64u;%s;%s;%s;%s;%I64d;%s;%s;%s;%d;%.2f;%s;%s;%.2f;%.2f;%.2f;%.2f;%.2f;%s;%s;%d;%d;%s;%s", CSV_SCHEMA, pid, EA_NAME, EA_VER,
         _Symbol, EnumToString((ENUM_TIMEFRAMES)g_tf), InpMagic, dir, CsvTime(tin), CsvTime(tout), (int)(tout - tin), vin, DoubleToString(pin / vin, _Digits),
         DoubleToString(pout / vout, _Digits), gross, comm, swp, fee, gross + comm + swp + fee, why, EnumToString((ENUM_DEAL_REASON)reason), outs,
         t.day_of_week, AccountInfoString(ACCOUNT_CURRENCY), cm));
   if(InpLogOrders) PrintFormat("%s | EVENT=TRADE_CLOSED | id=%I64u %s liquido=%.2f motivo=%s", EA_NAME, pid, dir, gross + comm + swp + fee, why);
  }

void OnTradeTransaction(const MqlTradeTransaction &tr, const MqlTradeRequest &rq, const MqlTradeResult &rs)
  {
   if(tr.type == TRADE_TRANSACTION_REQUEST)
     {
      if(rq.symbol != _Symbol || (long)rq.magic != InpMagic) return;
      bool ok = RetOk(rs.retcode);
      if(!ok && InpAsync)
        {
         if(rq.position == 0 && rs.retcode == TRADE_RETCODE_TIMEOUT) g_uncertainUntil = g_now + 10000;
         if(rq.position == 0) OnReject("entrada", rs.retcode);
         Event(rq.position == 0 ? "ORDER_REJECTED" : "CLOSE_REJECTED", StringFormat("resposta do servidor ticket=%I64u %s", rq.position, rs.comment), rs.retcode);
        }
      if(rq.position != 0) return;
      for(int i = 0; i < MAX_FLY; i++)
         if(g_fly[i].on && g_fly[i].req == rs.request_id && rs.request_id != 0)
           { if(ok) g_fly[i].order = rs.order; else if(rs.retcode != TRADE_RETCODE_TIMEOUT) g_fly[i].on = false; break; }
      return;
     }
   if(tr.type != TRADE_TRANSACTION_DEAL_ADD || tr.symbol != _Symbol) return;
   g_dirty = true;
   if(!HistoryDealSelect(tr.deal)) return;
   if(HistoryDealGetInteger(tr.deal, DEAL_ENTRY) == DEAL_ENTRY_IN)
     {
      if(HistoryDealGetInteger(tr.deal, DEAL_MAGIC) != InpMagic) return;
      int dir = tr.deal_type == DEAL_TYPE_BUY ? 1 : -1, hit = -1;
      for(int i = 0; i < MAX_FLY && hit < 0; i++) if(g_fly[i].on && g_fly[i].order == tr.order && tr.order != 0) hit = i;
      if(hit < 0)                                      // negocio chegou antes da resposta: libera o mais antigo do lado
         for(int i = 0; i < MAX_FLY; i++)
            if(g_fly[i].on && g_fly[i].dir == dir && g_fly[i].order == 0 && (hit < 0 || g_fly[i].ms < g_fly[hit].ms)) hit = i;
      if(hit >= 0) g_fly[hit].on = false;
      g_rejects = 0; g_mvCount++;
      Event("POSITION_OPEN", StringFormat("id=%I64d vol=%.2f preco=%s", HistoryDealGetInteger(tr.deal, DEAL_POSITION_ID), tr.volume, DoubleToString(tr.price, _Digits)), 0, false);
     }
   else WriteTrade((ulong)HistoryDealGetInteger(tr.deal, DEAL_POSITION_ID));
  }
//+------------------------------------------------------------------+
