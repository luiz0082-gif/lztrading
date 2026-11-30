//+------------------------------------------------------------------+
//| VectraB3.mq5                                                      |
//| Scalper de micro-impulso para WIN/WDO (B3).                       |
//| Conceito herdado do MicroMomentum (entrada por impulso, TP longo, |
//| trailing, sem stop); codigo proprio, modular e com alavancas de   |
//| ganho: reentrada rapida apos lucro, escada que sobe com lucro,    |
//| piramide opcional (desligada). Sem filtros que quebrem entradas.  |
//| Uma instancia = um simbolo = uma unidade de risco (magic proprio).|
//| SL existe, desligado por padrao. Fecha tudo ate 17:30 (LZB3Eod).  |
//+------------------------------------------------------------------+
#property copyright "LZ Trading"
#property version   "1.02"
#property description "VectraB3 - micro-impulso WIN/WDO | SL desligado | fecha ate 17:30"

#include <Trade\Trade.mqh>

#define VB_NAME   "VectraB3"
#define VB_VER    "1.02"
#define VB_SCHEMA "VB3-1"
#define BUF_CAP   4096
#define PN        "VB3_"

//--- enums
enum ENUM_DIR_MODE   { DIR_BOTH = 0, DIR_BUY = 1, DIR_SELL = 2 };
enum ENUM_VAL_TYPE   { VT_POINTS = 1, VT_MONEY = 2 };
enum ENUM_LADDER     { LAD_OFF = 0, LAD_EVERY_ORDER = 1, LAD_ON_WIN = 2 };
enum ENUM_LADDER_TOP { TOP_RESTART = 0, TOP_STAY = 1 };
enum ENUM_VB_STATE
{
   ST_SCANNING = 0, ST_IN_POSITION, ST_COOLDOWN, ST_PAUSED, ST_BLOCK_TRADING, ST_BLOCK_SESSION,
   ST_BLOCK_GOAL, ST_BLOCK_STOP, ST_BLOCK_SPREAD, ST_BLOCK_CANDLE, ST_BLOCK_EXPOSURE
};

//=== 01 | IDENTIFICACAO ============================================
input group "══════ 01 | IDENTIFICAÇÃO ══════"
input ulong  InpMagic               = 4001;        // Magic Number (um por simbolo: WIN 4001, WDO 4002)
input string InpOrderComment        = "VectraB3";  // Comentario das ordens

//=== 02 | SIMBOLO E TIMEFRAME ======================================
input group "══════ 02 | SÍMBOLO E UNIDADE ══════"
input double InpPointSize           = 0.0;         // Ponto de indice (0 = auto: WIN/WDO = 1.0; outro = SYMBOL_POINT)

//=== 03 | ESTRATEGIA / SINAL =======================================
input group "══════ 03 | ESTRATÉGIA / SINAL (impulso do bid) ══════"
input ENUM_DIR_MODE InpDirMode      = DIR_BOTH;    // Direcao permitida
input double InpImpulsePts          = 50;          // Impulso minimo na janela (pontos; WDO ~1)
input int    InpWindowMs            = 1000;        // Janela do impulso (ms)
input int    InpMinTicks            = 4;           // Minimo de ticks na janela
input double InpMaxPullbackPct      = 35.0;        // Pullback maximo dentro do impulso (% do impulso)
input double InpMinImpulseVsSpread  = 1.5;         // Impulso >= N x spread (0 = desliga; sanidade de execucao)
input int    InpCooldownMs          = 1000;        // Pausa apos entrada ou saida sem lucro (ms)
input int    InpCooldownWinMs       = 250;         // Pausa apos saida COM lucro = reentrada rapida (ms)
input int    InpMaxTradesPerCandle  = 8;           // Maximo de entradas por vela M1

//=== 04 | FILTROS (somente protecao de execucao; nao filtram sinal) =
input group "══════ 04 | FILTROS DE EXECUÇÃO ══════"
input int    InpMaxSpreadPts        = 10;          // Spread maximo para operar (pontos; WDO ~1)

//=== 05 | HORARIOS =================================================
input group "══════ 05 | HORÁRIOS (hora do servidor) ══════"
input string InpStartTime           = "09:05";     // Inicio das entradas (HH:MM)
input string InpEndTime             = "17:25";     // Fim das entradas (HH:MM); o fechamento do dia fica no grupo FECHAMENTO

//=== 06 | EXECUCAO =================================================
input group "══════ 06 | EXECUÇÃO ══════"
input int    InpDeviationPts        = 20;          // Desvio maximo (pontos)
input int    InpRetries             = 1;           // Tentativas extras em requote
input bool   InpServerTP            = true;        // Enviar TP tambem ao servidor (desligado automaticamente no tester)

//=== 07 | GESTAO DE RISCO ==========================================
input group "══════ 07 | GESTÃO DE RISCO (lote e escada) ══════"
input int    InpLotStart            = 1;           // Contratos da 1a entrada / inicio da escada
input ENUM_LADDER InpLadderMode     = LAD_ON_WIN;  // Escada: OFF | EVERY_ORDER (como o MM) | ON_WIN (sobe so apos operacao com lucro; perda volta ao inicio)
input int    InpLadderLevels        = 10;          // Niveis da escada
input ENUM_LADDER_TOP InpLadderTop  = TOP_RESTART; // No ultimo nivel: RESTART volta ao inicio | STAY fica no topo
input int    InpLadderMaxLots       = 100;         // Teto de contratos por ordem
input int    InpMaxContractsOpen    = 100;         // Teto de contratos abertos somados (exposicao)

input group "══════ 07 | GESTÃO DE RISCO - PIRÂMIDE (desligada) ══════"
input bool   InpUsePyramid          = false;       // Permitir novas entradas na mesma direcao com a posicao atual JA no lucro
input int    InpPyramidMax          = 1;           // Entradas extras simultaneas (alem da primeira)
input double InpPyramidMinProfitPts = 30;          // So adiciona se TODAS as abertas estiverem com esse lucro (pontos)
input int    InpPyramidLots         = 1;           // Contratos de cada entrada extra

//=== 08 | STOP LOSS ================================================
input group "══════ 08 | STOP LOSS (DESATIVADO por padrão) ══════"
input bool   InpUseStopLoss         = false;       // Usar Stop Loss (virtual, fecha a mercado)
input ENUM_VAL_TYPE InpSLType       = VT_POINTS;   // Tipo: pontos ou dinheiro
input double InpSLPoints            = 500;         // SL em pontos
input double InpSLMoney             = 150.0;       // SL em dinheiro (R$ liquido por posicao)

//=== 09 | PROFIT / ALVO ============================================
input group "══════ 09 | PROFIT / ALVO ══════"
input ENUM_VAL_TYPE InpTPType       = VT_POINTS;   // Tipo do alvo: pontos ou dinheiro
input double InpTPPoints            = 160;         // Take Profit em pontos (WDO ~1.5)
input double InpTPMoney             = 16.0;        // Take Profit em dinheiro (R$ liquido)
input int    InpHoldProfitSec       = 120;         // Saida por tempo: apos N s fecha se o liquido >= minimo abaixo (0 = off). Nunca fecha no negativo
input double InpHoldProfitMoney     = 5.0;         // Lucro liquido minimo p/ saida por tempo (R$)

//=== 10 | GERENCIAMENTO DE POSICAO =================================
input group "══════ 10 | GERENCIAMENTO DE POSIÇÃO ══════"
input bool   InpUseTrailing         = true;        // Trailing de lucro
input double InpTrailArmPts         = 15;          // Arma quando o lucro de pico chega a N pontos (WDO ~0.5)
input double InpTrailDistPts        = 6;           // Distancia minima do pico (pontos; WDO ~0.5)
input double InpTrailPctPeak        = 40.0;        // Distancia tambem de N% do pico (vale o maior)
input bool   InpUseEscape           = false;       // Anti-preso: sai no zero a zero depois de ter ido ao negativo
input int    InpEscapeSec           = 8;           // Apos N s ativa o escape
input double InpEscapeArmMoney      = 3.0;         // So arma se o liquido ja chegou a -R$ (MAE)
input double InpEscapeMinMoney      = 0.0;         // Sai quando o liquido >= este valor (R$)

//=== 11 | LIMITES DIARIOS ==========================================
input group "══════ 11 | LIMITES DIÁRIOS ══════"
input bool   InpUseDailyGoal        = false;       // Meta diaria: bloqueia novas entradas ao atingir
input double InpDailyGoalMoney      = 1000.0;      // Meta diaria (R$)
input bool   InpUseDailyStop        = true;        // Perda diaria maxima: bloqueia novas entradas ao atingir
input double InpDailyStopMoney      = 1500.0;      // Perda diaria maxima (R$, positivo; inclui flutuante)
input bool   InpDailyLimitClose     = false;       // Ao bater meta/perda, FECHAR as posicoes abertas (false = so bloqueia entradas)

//=== 12 | PAINEL ===================================================
input group "══════ 12 | PAINEL ══════"
input bool   InpShowPanel           = true;        // Mostrar painel
input int    InpPanelX              = 12;          // Painel X
input int    InpPanelY              = 24;          // Painel Y

//=== 13 | TELEMETRIA / CSV / LOGS ==================================
input group "══════ 13 | TELEMETRIA / CSV ══════"
input bool   InpTelemetry           = true;        // Gravar CSVs (events, trades, signals, params, account)
input string InpTelemetryRoot       = "VectraB3";  // Pasta raiz em MQL5\Files
input int    InpFlushMs             = 500;         // Flush dos CSVs (ms)

//=== 14 | AVANCADO / DIAGNOSTICO ===================================
input group "══════ 14 | AVANÇADO ══════"
input bool   InpNetFromPoints       = true;        // P/L flutuante por pontos x R$/ponto (POSITION_PROFIT nao e confiavel no tester B3)

//--- fechamento obrigatorio do dia (grupo de inputs proprio, depois dos setores 01-14)
#include <LZ\LZB3Eod.mqh>

//--- estruturas
struct SSig
{
   int    dir;
   double up, dn;
   int    n;
   long   span;
   string note;
};

struct SPos
{
   ulong  ticket;
   long   type;
   double volume, open_price;
   long   open_msc;
   double extreme, cur, net, pts;
   double peak_net, trough_net, peak_pts, trough_pts;
   double comm;
   bool   seen;
   long   last_close_msc;
   string exit_reason;
   bool   is_add;
   int    lad_level;
   double e_up, e_dn, e_spread, e_slip;
   int    e_n;
   ulong  e_lat;
   long   mae_ms;
   double p1, p3, p5;
   double day_pl_entry;
};

//+------------------------------------------------------------------+
//| CSV append-only                                                   |
//+------------------------------------------------------------------+
class CCsv
{
public:
   int    h;
   string buf;
   CCsv() : h(INVALID_HANDLE), buf("") {}
   bool Open(const string path, const string header)
   {
      h = FileOpen(path, FILE_READ | FILE_WRITE | FILE_TXT | FILE_ANSI | FILE_SHARE_READ | FILE_SHARE_WRITE);
      if(h == INVALID_HANDLE) return false;
      if(FileSize(h) == 0) FileWriteString(h, header + "\r\n");
      else FileSeek(h, 0, SEEK_END);
      return true;
   }
   void Write(const string line)
   {
      if(h == INVALID_HANDLE) return;
      buf += line + "\r\n";
      if(StringLen(buf) > 16384) Flush();
   }
   void Flush()
   {
      if(h == INVALID_HANDLE || buf == "") return;
      FileSeek(h, 0, SEEK_END);
      FileWriteString(h, buf);
      FileFlush(h);
      buf = "";
   }
   void Close()
   {
      Flush();
      if(h != INVALID_HANDLE) FileClose(h);
      h = INVALID_HANDLE;
   }
};

//--- estado global
CTrade   m_trade;
MqlTick  g_tick;
SSig     g_sig;
SPos     g_pos[];

double   g_bid[BUF_CAP];
long     g_msc[BUF_CAP];
int      g_head = -1, g_count = 0;

double   g_point = 1.0, g_spread = 0;
ENUM_VB_STATE g_state = ST_SCANNING;
string   g_reason = "";
bool     g_paused = false, g_close_all_req = false, g_min = false;
bool     g_use_server_tp = false;
bool     g_hedging = true;

long     g_cooldown_until = 0, g_sig_floor_msc = 0;
datetime g_bar_time = 0;
int      g_trades_candle = 0;
int      g_own_count = 0, g_own_buy = 0, g_own_sell = 0;
double   g_own_lots = 0, g_float = 0;
string   g_last_skip = "";
long     g_last_skip_msc = 0;

//--- contexto da ultima ordem enviada
bool     g_ctx_valid = false;
ulong    g_ctx_tick_ms = 0;
SSig     g_ctx_sig;
double   g_ctx_spread = 0, g_ctx_slip = 0;
ulong    g_ctx_lat = 0;
bool     g_ctx_add = false;
int      g_ctx_level = 0;

//--- escada
int      g_lad[];
int      g_lad_n = 1, g_lad_idx = 0;

//--- dia
datetime g_day0 = 0;
double   g_daily_real = 0, g_daily_pl = 0;
bool     g_block_goal = false, g_block_stop = false;
int      g_d_n = 0, g_d_w = 0, g_d_l = 0;
double   g_d_gp = 0, g_d_gl = 0;

//--- horarios
int      g_start_min = 545, g_end_min = 1045;

//--- telemetria
CCsv     c_events, c_trades, c_signals, c_params, c_account;
string   g_dir = "", g_session = "";
ulong    g_seq = 0;
ulong    g_t_flush = 0, g_t_panel = 0, g_t_acct = 0, g_t_daily = 0;
ulong    g_tick_count = 0, g_tc_prev = 0, g_t_rate = 0;
double   g_tick_rate = 0;
string   g_last_event = "INIT";
ulong    g_dec_us_max = 0, g_tick_t0 = 0;

//--- prototipos
void SyncPositions();
void OnPositionClosed(const int k);
void DailyRefresh(const bool force);

//+------------------------------------------------------------------+
//| Utilidades                                                        |
//+------------------------------------------------------------------+
string D(const double v, const int dig) { return DoubleToString(v, dig); }
string I(const long v)                  { return IntegerToString(v); }
string Sg(const double v)               { return (v >= 0 ? "+" : "") + DoubleToString(v, 2); }
string Q(string s)
{
   StringReplace(s, "\"", "'");
   return "\"" + s + "\"";
}
string OptD(const double v, const int dig) { return (v == DBL_MAX) ? "" : DoubleToString(v, dig); }

string TsMs(const long msc)
{
   datetime t = (datetime)(msc / 1000);
   return TimeToString(t, TIME_DATE | TIME_SECONDS) + StringFormat(".%03d", (int)(msc % 1000));
}

long NowMsc() { return (g_tick.time_msc > 0) ? g_tick.time_msc : (long)TimeCurrent() * 1000; }

//--- relogio dos temporizadores internos (caches, limites diarios, CSV de conta, painel).
//--- No tester usa o tempo SIMULADO: GetTickCount64 e tempo real e la passa horas de mercado em milissegundos.
bool g_is_tester = false;
ulong ClockMs()
{
   if(g_is_tester) return (ulong)MathMax(g_tick.time_msc, (long)TimeCurrent() * 1000);
   return GetTickCount64();
}

string Pfx()
{
   g_seq++;
   return I((long)g_seq) + "," + TsMs(NowMsc()) + "," + TimeToString(TimeLocal(), TIME_DATE | TIME_SECONDS);
}

datetime DayStart(const datetime t)
{
   MqlDateTime d;
   TimeToStruct(t, d);
   d.hour = 0; d.min = 0; d.sec = 0;
   return StructToTime(d);
}

double PointUnit()
{
   if(InpPointSize > 0) return InpPointSize;
   string u = _Symbol;
   StringToUpper(u);
   if(StringFind(u, "WIN") == 0 || StringFind(u, "WDO") == 0) return 1.0;
   return _Point;
}

double TickValue()
{
   double tv = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE_PROFIT);
   if(tv <= 0) tv = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE);
   return tv;
}

double PtsToMoney(const double pts, const double vol)
{
   double ts = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   if(ts <= 0) return 0;
   return pts * g_point / ts * TickValue() * vol;
}

double MoneyToPts(const double money, const double vol)
{
   double per_pt = PtsToMoney(1.0, vol);
   return (per_pt > 0) ? money / per_pt : 0;
}

double NormVol(double v)
{
   double mn = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
   double mx = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
   double st = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
   if(st <= 0) st = mn;
   if(st <= 0) return 0;
   v = MathFloor(v / st + 1e-9) * st;
   v = MathMax(mn, MathMin(mx, v));
   int vd = (int)MathMax(0, MathRound(-MathLog10(st)));
   return NormalizeDouble(v, vd);
}

int HHMM(const string s)
{
   string p[];
   if(StringSplit(s, ':', p) != 2) return -1;
   int h = (int)StringToInteger(p[0]), m = (int)StringToInteger(p[1]);
   if(h < 0 || h > 23 || m < 0 || m > 59) return -1;
   return h * 60 + m;
}

int ServerMinute()
{
   MqlDateTime d;
   TimeToStruct(TimeTradeServer(), d);
   return d.hour * 60 + d.min;
}

bool InEntryWindow()
{
   int m = ServerMinute();
   return (m >= g_start_min && m < g_end_min);
}

string StateName(const ENUM_VB_STATE s)
{
   switch(s)
   {
      case ST_SCANNING:       return "PROCURANDO";
      case ST_IN_POSITION:    return "EM POSICAO";
      case ST_COOLDOWN:       return "COOLDOWN";
      case ST_PAUSED:         return "PAUSADO";
      case ST_BLOCK_TRADING:  return "SEM PERMISSAO";
      case ST_BLOCK_SESSION:  return "FORA DO HORARIO";
      case ST_BLOCK_GOAL:     return "META DIA";
      case ST_BLOCK_STOP:     return "LIMITE PERDA DIA";
      case ST_BLOCK_SPREAD:   return "SPREAD ALTO";
      case ST_BLOCK_CANDLE:   return "LIMITE VELA";
      case ST_BLOCK_EXPOSURE: return "LIMITE EXPOSICAO";
   }
   return "?";
}

bool TradingAllowed(string &why)
{
   why = "";
   if(!TerminalInfoInteger(TERMINAL_TRADE_ALLOWED)) { why = "AlgoTrading do terminal DESLIGADO"; return false; }
   if(!MQLInfoInteger(MQL_TRADE_ALLOWED))           { why = "Trading do EA desabilitado nas propriedades"; return false; }
   if(!AccountInfoInteger(ACCOUNT_TRADE_ALLOWED))   { why = "Conta sem permissao de trade"; return false; }
   if(!AccountInfoInteger(ACCOUNT_TRADE_EXPERT))    { why = "Conta nao permite EAs"; return false; }
   if(!TerminalInfoInteger(TERMINAL_CONNECTED))     { why = "Terminal desconectado"; return false; }
   if(SymbolInfoInteger(_Symbol, SYMBOL_TRADE_MODE) != SYMBOL_TRADE_MODE_FULL) { why = "Simbolo nao esta em modo FULL"; return false; }
   return true;
}

//+------------------------------------------------------------------+
//| Telemetria                                                        |
//+------------------------------------------------------------------+
void MkDirs(const string path)
{
   string parts[];
   int n = StringSplit(path, '\\', parts);
   string cur = "";
   for(int i = 0; i < n; i++)
   {
      if(parts[i] == "") continue;
      cur += (cur == "" ? "" : "\\") + parts[i];
      FolderCreate(cur);
   }
}

void TelOpen()
{
   MqlDateTime l;
   TimeToStruct(TimeLocal(), l);
   g_session = StringFormat("S%02d%02d%02d", l.hour, l.min, l.sec);
   string day = StringFormat("%04d%02d%02d", l.year, l.mon, l.day);
   string root = InpTelemetryRoot;
   StringTrimLeft(root); StringTrimRight(root);
   g_dir = root + "\\" + _Symbol + "_" + I((long)InpMagic) + "\\" + day + "\\" + g_session;
   MkDirs(g_dir);
   string p = g_dir + "\\";
   bool ok = true;
   ok &= c_events.Open(p + "events.csv",   "seq,t_server,t_local,level,code,msg");
   ok &= c_trades.Open(p + "trades.csv",   "seq,t_server,t_local,ticket,dir,volume,lad_level,is_add,open_time,open_price,close_time,close_price,pts,profit,commission,swap,fee,net,hold_ms,mfe_pts,mae_pts,mfe_money,mae_money,exit_reason,entry_up,entry_dn,entry_ticks,entry_spread,entry_slip_pts,entry_latency_us,mae_ms,pts_1s,pts_3s,pts_5s,day_pl_at_entry");
   ok &= c_signals.Open(p + "signals.csv", "seq,t_server,t_local,dir,up,dn,ticks,span_ms,spread,action,reason,lots");
   ok &= c_params.Open(p + "params.csv",   "seq,t_server,t_local,key,value");
   ok &= c_account.Open(p + "account.csv", "seq,t_server,t_local,balance,equity,daily_real,float,daily_pl,own_count,own_lots,lad_idx,lots_next,ticks_per_s,ping_us,trades_today,wins_today,losses_today");
   if(!ok) Print(VB_NAME, ": falha ao abrir algum CSV em ", g_dir, " err=", GetLastError());
}

void TelFlush()
{
   c_events.Flush(); c_trades.Flush(); c_signals.Flush(); c_params.Flush(); c_account.Flush();
}

void TelClose()
{
   c_events.Close(); c_trades.Close(); c_signals.Close(); c_params.Close(); c_account.Close();
}

void LogEvent(const string level, const string code, const string msg)
{
   g_last_event = code;
   if(InpTelemetry) c_events.Write(Pfx() + "," + level + "," + code + "," + Q(msg));
   if(level != "INFO" || code == "EA_STARTED" || code == "EA_STOPPED")
      Print(VB_NAME, " [", level, "] ", code, " | ", msg);
}

void LP(const string k, const string v)
{
   if(InpTelemetry) c_params.Write(Pfx() + "," + Q(k) + "," + Q(v));
}

void LogSignal(const SSig &s, const string action, const string reason, const double lots)
{
   if(!InpTelemetry) return;
   c_signals.Write(Pfx() + "," + I(s.dir) + "," + D(s.up, 1) + "," + D(s.dn, 1) + "," + I(s.n) + "," + I(s.span) + "," +
                   D(g_spread, 1) + "," + action + "," + Q(reason) + "," + D(lots, 0));
}

void LogParams()
{
   LP("schema", VB_SCHEMA); LP("ea", VB_NAME + " " + VB_VER); LP("symbol", _Symbol);
   LP("account_login", I(AccountInfoInteger(ACCOUNT_LOGIN))); LP("account_server", AccountInfoString(ACCOUNT_SERVER));
   LP("margin_mode", EnumToString((ENUM_ACCOUNT_MARGIN_MODE)AccountInfoInteger(ACCOUNT_MARGIN_MODE)));
   LP("tester", MQLInfoInteger(MQL_TESTER) ? "1" : "0");
   LP("point_unit", D(g_point, 4)); LP("tick_size", D(SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE), 4));
   LP("tick_value", D(TickValue(), 4)); LP("vol_min", D(SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN), 2));
   LP("vol_step", D(SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP), 2));
   LP("01.magic", I((long)InpMagic));
   LP("03.dir", EnumToString(InpDirMode)); LP("03.impulse_pts", D(InpImpulsePts, 2)); LP("03.window_ms", I(InpWindowMs));
   LP("03.min_ticks", I(InpMinTicks)); LP("03.max_pullback_pct", D(InpMaxPullbackPct, 1)); LP("03.impulse_vs_spread", D(InpMinImpulseVsSpread, 2));
   LP("03.cooldown_ms", I(InpCooldownMs)); LP("03.cooldown_win_ms", I(InpCooldownWinMs)); LP("03.max_trades_candle", I(InpMaxTradesPerCandle));
   LP("04.max_spread", I(InpMaxSpreadPts));
   LP("05.start", InpStartTime); LP("05.end", InpEndTime);
   LP("06.deviation", I(InpDeviationPts)); LP("06.retries", I(InpRetries)); LP("06.server_tp_effective", g_use_server_tp ? "1" : "0");
   LP("07.lot_start", I(InpLotStart)); LP("07.ladder_mode", EnumToString(InpLadderMode)); LP("07.ladder_levels", I(InpLadderLevels));
   LP("07.ladder_top", EnumToString(InpLadderTop)); LP("07.ladder_max_lots", I(InpLadderMaxLots)); LP("07.max_contracts_open", I(InpMaxContractsOpen));
   LP("07.pyramid", InpUsePyramid ? "1" : "0"); LP("07.pyramid_max", I(InpPyramidMax)); LP("07.pyramid_min_profit_pts", D(InpPyramidMinProfitPts, 1));
   LP("07.pyramid_lots", I(InpPyramidLots));
   LP("08.use_sl", InpUseStopLoss ? "1" : "0"); LP("08.sl_type", EnumToString(InpSLType)); LP("08.sl_pts", D(InpSLPoints, 1)); LP("08.sl_money", D(InpSLMoney, 2));
   LP("09.tp_type", EnumToString(InpTPType)); LP("09.tp_pts", D(InpTPPoints, 2)); LP("09.tp_money", D(InpTPMoney, 2));
   LP("09.hold_profit_sec", I(InpHoldProfitSec)); LP("09.hold_profit_money", D(InpHoldProfitMoney, 2));
   LP("10.trailing", InpUseTrailing ? "1" : "0"); LP("10.trail_arm", D(InpTrailArmPts, 2)); LP("10.trail_dist", D(InpTrailDistPts, 2));
   LP("10.trail_pct", D(InpTrailPctPeak, 1)); LP("10.escape", InpUseEscape ? "1" : "0"); LP("10.escape_sec", I(InpEscapeSec));
   LP("10.escape_arm_money", D(InpEscapeArmMoney, 2)); LP("10.escape_min_money", D(InpEscapeMinMoney, 2));
   LP("11.goal", InpUseDailyGoal ? "1" : "0"); LP("11.goal_money", D(InpDailyGoalMoney, 2));
   LP("11.stop", InpUseDailyStop ? "1" : "0"); LP("11.stop_money", D(InpDailyStopMoney, 2)); LP("11.limit_close", InpDailyLimitClose ? "1" : "0");
   LP("eod.ativo", InpEodAtivo ? "1" : "0"); LP("eod.hora", I(InpEodHora)); LP("eod.minuto", I(InpEodMinuto));
   LP("eod.sem_entradas_min", I(InpEodSemEntradasMin)); LP("eod.fecha_posicoes", InpEodFechaPosicoes ? "1" : "0");
   LP("14.net_from_points", InpNetFromPoints ? "1" : "0");
}

//+------------------------------------------------------------------+
//| Escada de contratos                                               |
//+------------------------------------------------------------------+
int LadderNext(const int v)
{
   if(v < 10) return v + 1;
   if(v < 60) return v + 5;
   return v + 10;
}

void LadderBuild()
{
   ArrayResize(g_lad, 0);
   int v = MathMax(1, InpLotStart);
   int cap = MathMax(1, InpLadderMaxLots);
   int want = (InpLadderMode == LAD_OFF) ? 1 : MathMax(1, InpLadderLevels);
   for(int i = 0; i < want; i++)
   {
      if(v > cap) break;
      ArrayResize(g_lad, i + 1);
      g_lad[i] = v;
      v = LadderNext(v);
   }
   if(ArraySize(g_lad) == 0) { ArrayResize(g_lad, 1); g_lad[0] = MathMin(MathMax(1, InpLotStart), cap); }
   g_lad_n = ArraySize(g_lad);
}

string LadKey()    { return "VB3_LAD_" + _Symbol + "_" + I((long)InpMagic); }
string LadDayKey() { return "VB3_LADDAY_" + _Symbol + "_" + I((long)InpMagic); }

double DayNum(const datetime t)
{
   MqlDateTime d;
   TimeToStruct(t, d);
   return d.year * 10000.0 + d.mon * 100.0 + d.day;
}

void LadderSave()
{
   if(MQLInfoInteger(MQL_TESTER) || InpLadderMode == LAD_OFF) return;
   GlobalVariableSet(LadKey(), (double)g_lad_idx);
   GlobalVariableSet(LadDayKey(), DayNum(TimeTradeServer()));
}

void LadderLoad()
{
   g_lad_idx = 0;
   if(MQLInfoInteger(MQL_TESTER) || InpLadderMode == LAD_OFF) return;
   if(GlobalVariableCheck(LadKey()) && GlobalVariableCheck(LadDayKey()) &&
      GlobalVariableGet(LadDayKey()) == DayNum(TimeTradeServer()))
      g_lad_idx = MathMax(0, MathMin(g_lad_n - 1, (int)GlobalVariableGet(LadKey())));
}

int LadderLots() { return g_lad[MathMin(g_lad_idx, g_lad_n - 1)]; }

void LadderStep(const string why)
{
   if(InpLadderMode == LAD_OFF || g_lad_n <= 1) return;
   int prev = g_lad_idx;
   if(g_lad_idx + 1 >= g_lad_n) g_lad_idx = (InpLadderTop == TOP_STAY) ? g_lad_n - 1 : 0;
   else                         g_lad_idx++;
   LadderSave();
   LogEvent("INFO", "LADDER_UP", why + " | nivel " + I(prev + 1) + "/" + I(g_lad_n) + " (" + I(g_lad[prev]) + " ctr) -> " +
            I(g_lad_idx + 1) + " (" + I(LadderLots()) + " ctr)");
}

void LadderReset(const string why)
{
   if(InpLadderMode == LAD_OFF || g_lad_idx == 0) return;
   LogEvent("INFO", "LADDER_RESET", why + " | nivel " + I(g_lad_idx + 1) + " -> 1");
   g_lad_idx = 0;
   LadderSave();
}

//+------------------------------------------------------------------+
//| Sinal                                                             |
//+------------------------------------------------------------------+
void BufPush(const MqlTick &t)
{
   g_head = (g_head + 1) % BUF_CAP;
   g_bid[g_head] = t.bid;
   g_msc[g_head] = t.time_msc;
   if(g_count < BUF_CAP) g_count++;
}

void Analyze(SSig &s)
{
   s.dir = 0; s.up = 0; s.dn = 0; s.n = 0; s.span = 0; s.note = "";
   if(g_count < 2 || g_head < 0) { s.note = "buffer"; return; }

   double bid_now = g_bid[g_head];
   long   now = g_msc[g_head];
   double lo = bid_now, hi = bid_now;
   long   t_old = now;
   int    n = 0;
   for(int i = 0; i < g_count; i++)
   {
      int idx = (g_head - i + BUF_CAP) % BUF_CAP;
      if(now - g_msc[idx] > InpWindowMs) break;
      if(g_msc[idx] < g_sig_floor_msc) break;     // ignora ticks anteriores a ultima saida/retomada (impulso velho)
      if(g_bid[idx] < lo) lo = g_bid[idx];
      if(g_bid[idx] > hi) hi = g_bid[idx];
      t_old = g_msc[idx];
      n++;
   }
   s.up = (bid_now - lo) / g_point;
   s.dn = (hi - bid_now) / g_point;
   s.n = n;
   s.span = now - t_old;
   if(n < InpMinTicks) { s.note = "poucos_ticks"; return; }

   bool buy  = (s.up >= InpImpulsePts && s.dn <= s.up * InpMaxPullbackPct / 100.0);
   bool sell = (s.dn >= InpImpulsePts && s.up <= s.dn * InpMaxPullbackPct / 100.0);
   if(buy && sell) { buy = (s.up >= s.dn); sell = !buy; }
   if(!buy && !sell) { s.note = (s.up >= InpImpulsePts || s.dn >= InpImpulsePts) ? "pullback_excedido" : "sem_impulso"; return; }

   double mv = buy ? s.up : s.dn;
   if(InpMinImpulseVsSpread > 0 && mv < InpMinImpulseVsSpread * g_spread) { s.note = "fraco_vs_spread"; return; }
   s.dir = buy ? 1 : -1;
   s.note = "SINAL";
}

//+------------------------------------------------------------------+
//| Estado                                                            |
//+------------------------------------------------------------------+
int MaxOpenPositions() { return 1 + (InpUsePyramid ? MathMax(0, InpPyramidMax) : 0); }

ENUM_VB_STATE ComputeState(string &why)
{
   why = "";
   if(g_paused) { why = "pausa manual (painel)"; return ST_PAUSED; }

   static ulong t_ta = 0;
   static bool  ok_ta = true;
   static string why_ta = "";
   if(ClockMs() - t_ta >= 250) { t_ta = ClockMs(); ok_ta = TradingAllowed(why_ta); }
   if(!ok_ta) { why = why_ta; return ST_BLOCK_TRADING; }

   if(LZEod_NoNewEntries()) { why = "fechamento do dia (" + I(InpEodHora) + ":" + StringFormat("%02d", InpEodMinuto) + ")"; return ST_BLOCK_SESSION; }
   if(g_block_goal) { why = "meta diaria atingida"; return ST_BLOCK_GOAL; }
   if(g_block_stop) { why = "perda diaria maxima atingida"; return ST_BLOCK_STOP; }
   if(!InEntryWindow()) { why = "fora da janela " + InpStartTime + "-" + InpEndTime; return ST_BLOCK_SESSION; }
   if(g_own_count >= MaxOpenPositions()) { why = "limite de posicoes abertas"; return ST_IN_POSITION; }
   if(g_tick.time_msc < g_cooldown_until) { why = "cooldown " + I(g_cooldown_until - g_tick.time_msc) + "ms"; return ST_COOLDOWN; }
   if(g_trades_candle >= InpMaxTradesPerCandle) { why = "limite de entradas na vela M1"; return ST_BLOCK_CANDLE; }
   if(g_spread > InpMaxSpreadPts) { why = "spread " + D(g_spread, 1) + " > " + I(InpMaxSpreadPts); return ST_BLOCK_SPREAD; }
   if(g_own_lots + MathMax(1, InpLotStart) > InpMaxContractsOpen) { why = "exposicao maxima de contratos"; return ST_BLOCK_EXPOSURE; }
   return ST_SCANNING;
}

//+------------------------------------------------------------------+
//| Ordens                                                            |
//+------------------------------------------------------------------+
bool MarginOK(const int dir, const double vol)
{
   static ulong t_m = 0;
   static bool  ok_m = true;
   if(ClockMs() - t_m < 500) return ok_m;
   t_m = ClockMs();
   double m = 0;
   ENUM_ORDER_TYPE ot = (dir > 0) ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
   double price = (dir > 0) ? g_tick.ask : g_tick.bid;
   ok_m = !OrderCalcMargin(ot, _Symbol, vol, price, m) || (m <= AccountInfoDouble(ACCOUNT_MARGIN_FREE));
   return ok_m;
}

double BuildTP(const int dir, const double price, const double vol)
{
   if(!g_use_server_tp) return 0;
   double dist = (InpTPType == VT_POINTS) ? InpTPPoints * g_point : MoneyToPts(InpTPMoney, vol) * g_point;
   if(dist <= 0) return 0;
   double lvl = MathMax((double)SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL),
                        (double)SymbolInfoInteger(_Symbol, SYMBOL_TRADE_FREEZE_LEVEL)) * _Point;
   double tp = (dir > 0) ? MathMax(price + dist, g_tick.bid + lvl + _Point)
                         : MathMin(price - dist, g_tick.ask - lvl - _Point);
   return NormalizeDouble(tp, _Digits);
}

bool SendMarket(const int dir, const double vol, const bool is_add, const int level)
{
   bool use_tp = true;
   for(int a = 0; a <= MathMax(0, InpRetries); a++)   // 1 envio + InpRetries tentativas extras
   {
      if(!SymbolInfoTick(_Symbol, g_tick)) break;
      g_spread = (g_tick.ask - g_tick.bid) / g_point;
      double price = (dir > 0) ? g_tick.ask : g_tick.bid;
      double tp = use_tp ? BuildTP(dir, price, vol) : 0;

      ulong t0 = GetMicrosecondCount();
      bool sent = (dir > 0) ? m_trade.Buy(vol, _Symbol, price, 0, tp, InpOrderComment)
                            : m_trade.Sell(vol, _Symbol, price, 0, tp, InpOrderComment);
      ulong lat = GetMicrosecondCount() - t0;
      uint rc = m_trade.ResultRetcode();
      bool done = (rc == TRADE_RETCODE_DONE || rc == TRADE_RETCODE_DONE_PARTIAL || rc == TRADE_RETCODE_PLACED);

      if(done)
      {
         double fp = m_trade.ResultPrice();
         g_ctx_valid = true; g_ctx_tick_ms = ClockMs(); g_ctx_sig = g_sig;
         g_ctx_spread = g_spread;
         g_ctx_slip = (fp > 0) ? ((dir > 0) ? (fp - price) / g_point : (price - fp) / g_point) : 0;
         g_ctx_lat = lat; g_ctx_add = is_add; g_ctx_level = level;
         if(is_add && !g_hedging) g_ctx_valid = false;   // netting: a entrada extra soma na posicao existente, nao cria posicao nova
         LogEvent("INFO", "ENTRY_FILLED", (dir > 0 ? "BUY " : "SELL ") + D(vol, 0) + " @ " + D(fp > 0 ? fp : price, _Digits) +
                  " up=" + D(g_sig.up, 1) + " dn=" + D(g_sig.dn, 1) + " ticks=" + I(g_sig.n) + " lat_us=" + I((long)lat) +
                  (is_add ? " [PIRAMIDE]" : "") + " nivel=" + I(level + 1));
         return true;
      }
      LogEvent("ERROR", "ENTRY_REJECTED", "retcode=" + I((long)rc) + " " + m_trade.ResultRetcodeDescription() + " tentativa=" + I(a) +
               " enviado=" + (sent ? "1" : "0") + " err=" + I(GetLastError()));
      if(rc == TRADE_RETCODE_INVALID_STOPS && use_tp) { use_tp = false; continue; }
      if(rc == TRADE_RETCODE_REQUOTE || rc == TRADE_RETCODE_PRICE_CHANGED || rc == TRADE_RETCODE_PRICE_OFF) continue;
      break;
   }
   return false;
}

void TrySkip(const string reason, const double lots)
{
   if(reason != g_last_skip || g_tick.time_msc - g_last_skip_msc > 500)
   {
      LogSignal(g_sig, "SKIP", reason, lots);
      g_last_skip = reason;
      g_last_skip_msc = g_tick.time_msc;
   }
}

void TryEntry()
{
   const SSig s = g_sig;
   if(InpDirMode == DIR_BUY && s.dir < 0)  { TrySkip("modo_somente_compra", 0); return; }
   if(InpDirMode == DIR_SELL && s.dir > 0) { TrySkip("modo_somente_venda", 0); return; }
   if((s.dir > 0 && g_own_sell > 0) || (s.dir < 0 && g_own_buy > 0)) { TrySkip("posicao_oposta_aberta", 0); return; }

   bool is_add = (g_own_count > 0);
   if(is_add)
   {
      if(!InpUsePyramid) { TrySkip("posicao_aberta", 0); return; }
      for(int k = 0; k < ArraySize(g_pos); k++)
      {
         if(!g_pos[k].seen) continue;
         if(g_pos[k].pts < InpPyramidMinProfitPts || g_pos[k].net <= 0) { TrySkip("piramide_posicao_sem_lucro", 0); return; }
      }
   }

   int level = g_lad_idx;
   double vol = NormVol(is_add ? (double)InpPyramidLots : (double)LadderLots());
   if(vol <= 0) { TrySkip("volume_invalido", 0); return; }
   if(g_own_lots + vol > InpMaxContractsOpen) { TrySkip("exposicao_maxima", vol); return; }
   if(!MarginOK(s.dir, vol)) { TrySkip("margem_insuficiente", vol); return; }

   LogSignal(s, "ENTER", is_add ? "piramide" : "ok", vol);
   if(SendMarket(s.dir, vol, is_add, level))
   {
      if(!is_add && InpLadderMode == LAD_EVERY_ORDER) LadderStep("ordem enviada");
      g_trades_candle++;
      g_cooldown_until = g_tick.time_msc + InpCooldownMs;
      SyncPositions();
   }
   else
      g_cooldown_until = g_tick.time_msc + MathMax(InpCooldownMs, 1000);
}

//+------------------------------------------------------------------+
//| Posicoes                                                          |
//+------------------------------------------------------------------+
int FindPos(const ulong ticket)
{
   for(int i = 0; i < ArraySize(g_pos); i++)
      if(g_pos[i].ticket == ticket) return i;
   return -1;
}

void PosInit(SPos &p)
{
   p.ticket = 0; p.type = 0; p.volume = 0; p.open_price = 0; p.open_msc = 0;
   p.extreme = 0; p.cur = 0; p.net = 0; p.pts = 0;
   p.peak_net = -DBL_MAX; p.trough_net = DBL_MAX; p.peak_pts = -DBL_MAX; p.trough_pts = DBL_MAX;
   p.comm = 0; p.seen = true; p.last_close_msc = 0; p.exit_reason = ""; p.is_add = false; p.lad_level = 0;
   p.e_up = 0; p.e_dn = 0; p.e_spread = 0; p.e_slip = 0; p.e_n = 0; p.e_lat = 0;
   p.mae_ms = -1; p.p1 = DBL_MAX; p.p3 = DBL_MAX; p.p5 = DBL_MAX; p.day_pl_entry = 0;
}

double DealsCommission(const ulong pos_ticket)
{
   double c = 0;
   if(!HistorySelectByPosition(pos_ticket)) return 0;
   int n = HistoryDealsTotal();
   for(int i = 0; i < n; i++)
   {
      ulong d = HistoryDealGetTicket(i);
      if(d == 0) continue;
      c += HistoryDealGetDouble(d, DEAL_COMMISSION) + HistoryDealGetDouble(d, DEAL_FEE);
   }
   return c;
}

int AddPos(const ulong tk)
{
   int k = ArraySize(g_pos);
   ArrayResize(g_pos, k + 1);
   PosInit(g_pos[k]);
   g_pos[k].ticket     = tk;
   g_pos[k].type       = PositionGetInteger(POSITION_TYPE);
   g_pos[k].volume     = PositionGetDouble(POSITION_VOLUME);
   g_pos[k].open_price = PositionGetDouble(POSITION_PRICE_OPEN);
   g_pos[k].open_msc   = PositionGetInteger(POSITION_TIME_MSC);
   g_pos[k].extreme    = (g_pos[k].type == POSITION_TYPE_BUY) ? g_tick.bid : g_tick.ask;
   g_pos[k].comm       = DealsCommission(tk);
   g_pos[k].day_pl_entry = g_daily_pl;
   if(g_ctx_valid && ClockMs() - g_ctx_tick_ms < 5000)
   {
      g_pos[k].e_up = g_ctx_sig.up; g_pos[k].e_dn = g_ctx_sig.dn; g_pos[k].e_n = g_ctx_sig.n;
      g_pos[k].e_spread = g_ctx_spread; g_pos[k].e_slip = g_ctx_slip; g_pos[k].e_lat = g_ctx_lat;
      g_pos[k].is_add = g_ctx_add; g_pos[k].lad_level = g_ctx_level;
      g_ctx_valid = false;
   }
   bool buy = (g_pos[k].type == POSITION_TYPE_BUY);
   LogEvent("INFO", "POSITION_OPENED", "ticket=" + I((long)tk) + (buy ? " BUY " : " SELL ") + D(g_pos[k].volume, 0) +
            " @ " + D(g_pos[k].open_price, _Digits) + (g_pos[k].is_add ? " PIRAMIDE" : ""));
   return k;
}

void SyncPositions()
{
   for(int k = 0; k < ArraySize(g_pos); k++) g_pos[k].seen = false;
   g_own_count = 0; g_own_buy = 0; g_own_sell = 0; g_own_lots = 0; g_float = 0;

   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong tk = PositionGetTicket(i);
      if(tk == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if(PositionGetInteger(POSITION_MAGIC) != (long)InpMagic) continue;

      int k = FindPos(tk);
      if(k < 0) k = AddPos(tk);
      g_pos[k].seen = true;

      long type = PositionGetInteger(POSITION_TYPE);
      double vol = PositionGetDouble(POSITION_VOLUME);
      double cur = (type == POSITION_TYPE_BUY) ? g_tick.bid : g_tick.ask;
      double pts = (type == POSITION_TYPE_BUY) ? (cur - g_pos[k].open_price) / g_point : (g_pos[k].open_price - cur) / g_point;
      double net = PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP) + g_pos[k].comm;
      if(InpNetFromPoints) net = PtsToMoney(pts, vol) + PositionGetDouble(POSITION_SWAP) + g_pos[k].comm;

      g_pos[k].type = type; g_pos[k].volume = vol; g_pos[k].cur = cur; g_pos[k].net = net; g_pos[k].pts = pts;
      g_pos[k].open_price = PositionGetDouble(POSITION_PRICE_OPEN);
      if(type == POSITION_TYPE_BUY) { if(cur > g_pos[k].extreme) g_pos[k].extreme = cur; g_own_buy++; }
      else                          { if(cur < g_pos[k].extreme) g_pos[k].extreme = cur; g_own_sell++; }
      if(net > g_pos[k].peak_net) g_pos[k].peak_net = net;
      if(net < g_pos[k].trough_net) g_pos[k].trough_net = net;
      if(pts > g_pos[k].peak_pts) g_pos[k].peak_pts = pts;
      if(pts < g_pos[k].trough_pts) { g_pos[k].trough_pts = pts; g_pos[k].mae_ms = g_tick.time_msc - g_pos[k].open_msc; }
      long age = g_tick.time_msc - g_pos[k].open_msc;
      if(g_pos[k].p1 == DBL_MAX && age >= 1000 && age <= 3000) g_pos[k].p1 = pts;
      if(g_pos[k].p3 == DBL_MAX && age >= 3000 && age <= 5000) g_pos[k].p3 = pts;
      if(g_pos[k].p5 == DBL_MAX && age >= 5000 && age <= 7000) g_pos[k].p5 = pts;

      g_own_count++; g_own_lots += vol; g_float += net;
   }

   for(int k = ArraySize(g_pos) - 1; k >= 0; k--)
   {
      if(g_pos[k].seen) continue;
      OnPositionClosed(k);
      int n = ArraySize(g_pos);
      for(int j = k; j < n - 1; j++) g_pos[j] = g_pos[j + 1];
      ArrayResize(g_pos, n - 1);
   }
   if(g_own_count == 0) g_close_all_req = false;
}

string DealReasonText(const long r)
{
   switch((int)r)
   {
      case DEAL_REASON_SL:     return "SL_SERVIDOR";
      case DEAL_REASON_TP:     return "TP_SERVIDOR";
      case DEAL_REASON_SO:     return "STOP_OUT";
      case DEAL_REASON_CLIENT: return "MANUAL_TERMINAL";
      case DEAL_REASON_MOBILE: return "MANUAL_MOBILE";
      case DEAL_REASON_WEB:    return "MANUAL_WEB";
      case DEAL_REASON_EXPERT: return "EA";
   }
   return "OUTRO_" + IntegerToString((int)r);
}

void OnPositionClosed(const int k)
{
   SPos p = g_pos[k];
   double profit = 0, comm = 0, swap = 0, fee = 0, cprice = 0;
   long   cmsc = 0, creason = -1;
   bool   found = false;
   if(HistorySelectByPosition(p.ticket))
   {
      int n = HistoryDealsTotal();
      for(int i = 0; i < n; i++)
      {
         ulong d = HistoryDealGetTicket(i);
         if(d == 0) continue;
         profit += HistoryDealGetDouble(d, DEAL_PROFIT);
         comm   += HistoryDealGetDouble(d, DEAL_COMMISSION);
         swap   += HistoryDealGetDouble(d, DEAL_SWAP);
         fee    += HistoryDealGetDouble(d, DEAL_FEE);
         long en = HistoryDealGetInteger(d, DEAL_ENTRY);
         if(en == DEAL_ENTRY_OUT || en == DEAL_ENTRY_INOUT || en == DEAL_ENTRY_OUT_BY)
         {
            cprice = HistoryDealGetDouble(d, DEAL_PRICE);
            cmsc = HistoryDealGetInteger(d, DEAL_TIME_MSC);
            creason = HistoryDealGetInteger(d, DEAL_REASON);
            found = true;
         }
      }
   }
   double net;
   string why = p.exit_reason;
   if(found) { net = profit + comm + swap + fee; if(why == "") why = DealReasonText(creason); }
   else      { net = p.net; cprice = p.cur; cmsc = g_tick.time_msc; if(why == "") why = "DESCONHECIDO_hist_pendente"; }

   bool buy = (p.type == POSITION_TYPE_BUY);
   double pts = buy ? (cprice - p.open_price) / g_point : (p.open_price - cprice) / g_point;
   double pk = (p.peak_pts == -DBL_MAX) ? 0 : p.peak_pts, tr = (p.trough_pts == DBL_MAX) ? 0 : p.trough_pts;
   double pkn = (p.peak_net == -DBL_MAX) ? 0 : p.peak_net, trn = (p.trough_net == DBL_MAX) ? 0 : p.trough_net;
   if(why == "TP_SERVIDOR" && (cmsc - p.open_msc) < 300 && pk < 0.5 * pts) why = "TP_SERVIDOR_SUSPEITO";

   if(InpTelemetry)
      c_trades.Write(Pfx() + "," + I((long)p.ticket) + "," + (buy ? "1" : "-1") + "," + D(p.volume, 0) + "," + I(p.lad_level + 1) + "," +
                     (p.is_add ? "1" : "0") + "," + TsMs(p.open_msc) + "," + D(p.open_price, _Digits) + "," + TsMs(cmsc) + "," +
                     D(cprice, _Digits) + "," + D(pts, 1) + "," + D(profit, 2) + "," + D(comm, 2) + "," + D(swap, 2) + "," +
                     D(fee, 2) + "," + D(net, 2) + "," + I(cmsc - p.open_msc) + "," + D(pk, 1) + "," + D(tr, 1) + "," +
                     D(pkn, 2) + "," + D(trn, 2) + "," + Q(why) + "," + D(p.e_up, 1) + "," + D(p.e_dn, 1) + "," + I(p.e_n) + "," +
                     D(p.e_spread, 1) + "," + D(p.e_slip, 1) + "," + I((long)p.e_lat) + "," + (p.mae_ms >= 0 ? I(p.mae_ms) : "") + "," +
                     OptD(p.p1, 1) + "," + OptD(p.p3, 1) + "," + OptD(p.p5, 1) + "," + D(p.day_pl_entry, 2));

   LogEvent("INFO", "POSITION_CLOSED", "ticket=" + I((long)p.ticket) + " " + why + " pts=" + D(pts, 1) + " net=" + Sg(net) +
            " hold_ms=" + I(cmsc - p.open_msc) + " mae_pts=" + D(tr, 1));

   //--- escada ON_WIN: so as entradas principais mexem na escada
   if(InpLadderMode == LAD_ON_WIN && !p.is_add)
   {
      if(net > 0) LadderStep("saida com lucro " + Sg(net));
      else if(net < 0) LadderReset("saida com perda " + Sg(net));
   }

   //--- reentrada rapida apos lucro; ticks anteriores a saida nao formam novo impulso
   g_sig_floor_msc = g_tick.time_msc;
   g_cooldown_until = g_tick.time_msc + ((net > 0) ? InpCooldownWinMs : InpCooldownMs);
   DailyRefresh(true);
}

void ClosePos(const int k, const string reason)
{
   if(g_tick.time_msc - g_pos[k].last_close_msc < 250) return;
   g_pos[k].last_close_msc = g_tick.time_msc;
   g_pos[k].exit_reason = reason;
   bool ok = m_trade.PositionClose(g_pos[k].ticket, InpDeviationPts);
   uint rc = m_trade.ResultRetcode();
   bool done = (rc == TRADE_RETCODE_DONE || rc == TRADE_RETCODE_DONE_PARTIAL);
   if(done) return;
   if(!PositionSelectByTicket(g_pos[k].ticket))   // ja fechada (ex.: TP do servidor no mesmo instante): nao e erro
      LogEvent("INFO", "CLOSE_ALREADY_CLOSED", "ticket=" + I((long)g_pos[k].ticket) + " motivo=" + reason + " retcode=" + I((long)rc));
   else
      LogEvent("ERROR", "CLOSE_FAILED", "ticket=" + I((long)g_pos[k].ticket) + " motivo=" + reason + " retcode=" + I((long)rc) + " " +
               m_trade.ResultRetcodeDescription() + (ok ? "" : " envio_falhou"));
}

void ManageExits()
{
   bool force_close = ((g_block_goal || g_block_stop) && InpDailyLimitClose);
   for(int k = ArraySize(g_pos) - 1; k >= 0; k--)
   {
      string why = "";
      double net = g_pos[k].net, pts = g_pos[k].pts;
      bool buy = (g_pos[k].type == POSITION_TYPE_BUY);
      long hold = g_tick.time_msc - g_pos[k].open_msc;

      if(force_close)          why = g_block_goal ? "META_DIARIA" : "LIMITE_DIARIO";
      else if(g_close_all_req) why = "FECHAR_TUDO_PAINEL";

      if(why == "" && InpTPType == VT_POINTS && pts >= InpTPPoints)  why = "TP_POINTS";
      if(why == "" && InpTPType == VT_MONEY  && net >= InpTPMoney)   why = "TP_MONEY";
      if(why == "" && InpUseStopLoss && InpSLType == VT_POINTS && pts <= -InpSLPoints) why = "SL_POINTS";
      if(why == "" && InpUseStopLoss && InpSLType == VT_MONEY  && net <= -InpSLMoney)  why = "SL_MONEY";

      if(why == "" && InpUseTrailing && net > 0 && g_pos[k].peak_pts >= InpTrailArmPts)
      {
         double pull = buy ? (g_pos[k].extreme - g_pos[k].cur) / g_point : (g_pos[k].cur - g_pos[k].extreme) / g_point;
         double need = InpTrailDistPts;
         if(InpTrailPctPeak > 0) need = MathMax(need, InpTrailPctPeak / 100.0 * g_pos[k].peak_pts);
         if(pull >= need) why = "TRAILING";
      }
      if(why == "" && InpUseEscape && InpEscapeSec > 0 && hold >= (long)InpEscapeSec * 1000 &&
         g_pos[k].trough_net <= -InpEscapeArmMoney && net >= InpEscapeMinMoney)
         why = "ESCAPE";
      if(why == "" && InpHoldProfitSec > 0 && hold >= (long)InpHoldProfitSec * 1000 && net >= InpHoldProfitMoney)
         why = "TEMPO_LUCRO";

      if(why != "") ClosePos(k, why);
   }
}

//+------------------------------------------------------------------+
//| Resultado diario                                                  |
//+------------------------------------------------------------------+
//--- virada de dia: roda a cada tick, ANTES de qualquer entrada (a escada nunca usa o nivel de ontem)
datetime NewDayCheck()
{
   datetime d0 = DayStart(TimeTradeServer());
   if(d0 != g_day0)
   {
      if(g_day0 != 0)
      {
         LogEvent("INFO", "NEW_DAY", "Novo dia: metas, bloqueios e escada reiniciados (escada estava no nivel " + I(g_lad_idx + 1) + ")");
         g_lad_idx = 0;
         LadderSave();
      }
      g_day0 = d0;
      g_block_goal = false; g_block_stop = false;
   }
   return d0;
}

void DailyRefresh(const bool force)
{
   ulong now = ClockMs();
   if(!force && now - g_t_daily < 500) return;
   g_t_daily = now;

   datetime d0 = NewDayCheck();

   double real = 0, gp = 0, gl = 0;
   int n = 0, w = 0, l = 0;
   if(HistorySelect(d0, TimeCurrent() + 3600))
   {
      int total = HistoryDealsTotal();
      ulong mine[]; ArrayResize(mine, 0);
      for(int i = 0; i < total; i++)
      {
         ulong t0 = HistoryDealGetTicket(i);
         if(t0 == 0 || HistoryDealGetString(t0, DEAL_SYMBOL) != _Symbol) continue;
         if(HistoryDealGetInteger(t0, DEAL_MAGIC) != (long)InpMagic) continue;
         int q = ArraySize(mine); ArrayResize(mine, q + 1); mine[q] = (ulong)HistoryDealGetInteger(t0, DEAL_POSITION_ID);
      }
      for(int i = 0; i < total; i++)
      {
         ulong t = HistoryDealGetTicket(i);
         if(t == 0 || HistoryDealGetString(t, DEAL_SYMBOL) != _Symbol) continue;
         ulong pid = (ulong)HistoryDealGetInteger(t, DEAL_POSITION_ID);
         bool ok = false;
         for(int q = 0; q < ArraySize(mine); q++) if(mine[q] == pid) { ok = true; break; }
         if(!ok) continue;
         long typ = HistoryDealGetInteger(t, DEAL_TYPE);
         if(typ != DEAL_TYPE_BUY && typ != DEAL_TYPE_SELL) continue;
         double v = HistoryDealGetDouble(t, DEAL_PROFIT) + HistoryDealGetDouble(t, DEAL_COMMISSION) +
                    HistoryDealGetDouble(t, DEAL_SWAP) + HistoryDealGetDouble(t, DEAL_FEE);
         real += v;
         long en = HistoryDealGetInteger(t, DEAL_ENTRY);
         if(en == DEAL_ENTRY_OUT || en == DEAL_ENTRY_INOUT || en == DEAL_ENTRY_OUT_BY)
         {
            n++;
            if(v > 0) { w++; gp += v; } else { l++; gl += -v; }
         }
      }
   }
   g_daily_real = real;
   g_daily_pl = real + g_float;
   g_d_n = n; g_d_w = w; g_d_l = l; g_d_gp = gp; g_d_gl = gl;

   if(InpUseDailyGoal && !g_block_goal && g_daily_pl >= InpDailyGoalMoney)
   {
      g_block_goal = true;
      LogEvent("WARN", "DAILY_GOAL_HIT", "P/L diario " + Sg(g_daily_pl) + " >= meta " + D(InpDailyGoalMoney, 2));
   }
   if(InpUseDailyStop)
   {
      double lim = -MathAbs(InpDailyStopMoney);
      if(!g_block_stop && g_daily_pl <= lim)
      {
         g_block_stop = true;
         LogEvent("WARN", "DAILY_STOP_HIT", "P/L diario " + Sg(g_daily_pl) + " <= " + D(lim, 2) +
                  (InpDailyLimitClose ? " | fechando posicoes" : " | so bloqueia novas entradas"));
      }
      // modo "so bloqueia": se o gatilho foi o FLUTUANTE e o dia recuperou 20% da distancia, libera.
      // Perda REALIZADA no limite trava o dia inteiro.
      else if(g_block_stop && !InpDailyLimitClose && g_daily_real > lim && g_daily_pl > 0.8 * lim)
      {
         g_block_stop = false;
         LogEvent("INFO", "DAILY_STOP_RELEASED", "P/L diario recuperou para " + Sg(g_daily_pl) + " (realizado " + Sg(g_daily_real) + ")");
      }
   }
}

//+------------------------------------------------------------------+
//| Painel                                                            |
//+------------------------------------------------------------------+
#define NROWS 10

void UiBox(const string n, const int x, const int y, const int w, const int h)
{
   if(ObjectFind(0, n) < 0) ObjectCreate(0, n, OBJ_RECTANGLE_LABEL, 0, 0, 0);
   ObjectSetInteger(0, n, OBJPROP_CORNER, CORNER_LEFT_UPPER);
   ObjectSetInteger(0, n, OBJPROP_XDISTANCE, x); ObjectSetInteger(0, n, OBJPROP_YDISTANCE, y);
   ObjectSetInteger(0, n, OBJPROP_XSIZE, w); ObjectSetInteger(0, n, OBJPROP_YSIZE, h);
   ObjectSetInteger(0, n, OBJPROP_BGCOLOR, C'12,18,32');
   ObjectSetInteger(0, n, OBJPROP_BORDER_TYPE, BORDER_FLAT);
   ObjectSetInteger(0, n, OBJPROP_COLOR, C'32,46,76');
   ObjectSetInteger(0, n, OBJPROP_SELECTABLE, false); ObjectSetInteger(0, n, OBJPROP_HIDDEN, true);
   ObjectSetInteger(0, n, OBJPROP_BACK, false);
}

void UiLbl(const string n, const int x, const int y, const string t, const color c)
{
   if(ObjectFind(0, n) < 0) ObjectCreate(0, n, OBJ_LABEL, 0, 0, 0);
   ObjectSetInteger(0, n, OBJPROP_CORNER, CORNER_LEFT_UPPER);
   ObjectSetInteger(0, n, OBJPROP_XDISTANCE, x); ObjectSetInteger(0, n, OBJPROP_YDISTANCE, y);
   ObjectSetString(0, n, OBJPROP_FONT, "Consolas"); ObjectSetInteger(0, n, OBJPROP_FONTSIZE, 9);
   ObjectSetString(0, n, OBJPROP_TEXT, t); ObjectSetInteger(0, n, OBJPROP_COLOR, c);
   ObjectSetInteger(0, n, OBJPROP_SELECTABLE, false); ObjectSetInteger(0, n, OBJPROP_HIDDEN, true);
}

void UiBtn(const string n, const int x, const int y, const int w, const int h, const string t)
{
   if(ObjectFind(0, n) < 0) ObjectCreate(0, n, OBJ_BUTTON, 0, 0, 0);
   ObjectSetInteger(0, n, OBJPROP_CORNER, CORNER_LEFT_UPPER);
   ObjectSetInteger(0, n, OBJPROP_XDISTANCE, x); ObjectSetInteger(0, n, OBJPROP_YDISTANCE, y);
   ObjectSetInteger(0, n, OBJPROP_XSIZE, w); ObjectSetInteger(0, n, OBJPROP_YSIZE, h);
   ObjectSetString(0, n, OBJPROP_FONT, "Consolas"); ObjectSetInteger(0, n, OBJPROP_FONTSIZE, 8);
   ObjectSetString(0, n, OBJPROP_TEXT, t);
   ObjectSetInteger(0, n, OBJPROP_COLOR, C'226,234,248'); ObjectSetInteger(0, n, OBJPROP_BGCOLOR, C'18,27,48');
   ObjectSetInteger(0, n, OBJPROP_BORDER_COLOR, C'0,96,120'); ObjectSetInteger(0, n, OBJPROP_HIDDEN, true);
   ObjectSetInteger(0, n, OBJPROP_STATE, false);
}

void PanelDelete()
{
   ObjectsDeleteAll(0, PN);
}

void PanelBuild()
{
   if(!InpShowPanel) return;
   int x = InpPanelX, y = InpPanelY, w = 360;
   int h = g_min ? 30 : 30 + NROWS * 16 + 34;
   UiBox(PN + "BG", x, y, w, h);
   UiLbl(PN + "TITLE", x + 8, y + 6, VB_NAME + " " + VB_VER + "  " + _Symbol + "  #" + I((long)InpMagic), C'0,224,255');
   UiBtn(PN + "BTN_MIN", x + w - 30, y + 4, 24, 20, g_min ? "+" : "-");
   if(g_min)
   {
      for(int i = 0; i < NROWS; i++) ObjectDelete(0, PN + "R" + I(i));
      ObjectDelete(0, PN + "BTN_PAUSE"); ObjectDelete(0, PN + "BTN_CLOSE");
      return;
   }
   for(int i = 0; i < NROWS; i++) UiLbl(PN + "R" + I(i), x + 8, y + 28 + i * 16, "", C'226,234,248');
   UiBtn(PN + "BTN_PAUSE", x + 8, y + 32 + NROWS * 16, 170, 22, g_paused ? "RETOMAR" : "PAUSAR");
   UiBtn(PN + "BTN_CLOSE", x + 186, y + 32 + NROWS * 16, 166, 22, "FECHAR TUDO");
}

void RowSet(const int i, const string t, const color c)
{
   string n = PN + "R" + I(i);
   if(ObjectFind(0, n) < 0) return;
   ObjectSetString(0, n, OBJPROP_TEXT, t);
   ObjectSetInteger(0, n, OBJPROP_COLOR, c);
}

void PanelUpdate()
{
   if(!InpShowPanel) return;
   if(ObjectFind(0, PN + "BG") < 0 || (!g_min && ObjectFind(0, PN + "R0") < 0)) PanelBuild();
   if(g_min) return;
   color cg = C'0,255,157', cr = C'255,59,107', cw = C'255,184,0', ct = C'226,234,248', cm = C'112,130,162';
   color cs = (g_state == ST_SCANNING) ? cg : ((g_state == ST_IN_POSITION || g_state == ST_COOLDOWN) ? C'125,145,255' : cw);
   RowSet(0, "ESTADO  " + StateName(g_state), cs);
   RowSet(1, "MOTIVO  " + g_reason, cm);
   RowSet(2, "HOJE    real " + Sg(g_daily_real) + "  flut " + Sg(g_float), g_daily_pl >= 0 ? cg : cr);
   RowSet(3, "TOTAL   " + Sg(g_daily_pl) + "  ops " + I(g_d_n) + "  W/L " + I(g_d_w) + "/" + I(g_d_l), g_daily_pl >= 0 ? cg : cr);
   double avgw = (g_d_w > 0) ? g_d_gp / g_d_w : 0, avgl = (g_d_l > 0) ? g_d_gl / g_d_l : 0;
   RowSet(4, "MEDIA   ganho " + D(avgw, 2) + "  perda " + D(avgl, 2), ct);
   RowSet(5, "ESCADA  " + EnumToString(InpLadderMode) + "  nivel " + I(g_lad_idx + 1) + "/" + I(g_lad_n) + "  prox " + I(LadderLots()) + " ctr", ct);
   RowSet(6, "ABERTO  " + I(g_own_count) + " pos  " + D(g_own_lots, 0) + " ctr  (C" + I(g_own_buy) + "/V" + I(g_own_sell) + ")  piramide " + (InpUsePyramid ? "ON" : "off"), g_own_count > 0 ? C'125,145,255' : cm);
   RowSet(7, "SINAL   " + (g_sig.dir > 0 ? "COMPRA" : (g_sig.dir < 0 ? "VENDA" : "-")) + "  up " + D(g_sig.up, 1) + " dn " + D(g_sig.dn, 1) + "  tk " + I(g_sig.n) + "  spr " + D(g_spread, 1), ct);
   RowSet(8, "LIMITES meta " + (InpUseDailyGoal ? D(InpDailyGoalMoney, 0) : "off") + "  perda " + (InpUseDailyStop ? D(InpDailyStopMoney, 0) : "off") + "  SL " + (InpUseStopLoss ? "ON" : "OFF"), cw);
   RowSet(9, "EVENTO  " + g_last_event + "  tps " + D(g_tick_rate, 0), cm);
   ObjectSetString(0, PN + "BTN_PAUSE", OBJPROP_TEXT, g_paused ? "RETOMAR" : "PAUSAR");
   ChartRedraw();
}

//+------------------------------------------------------------------+
//| Init / Deinit / eventos                                           |
//+------------------------------------------------------------------+
bool ValidateInputs()
{
   string e = "";
   if(InpImpulsePts <= 0) e += "InpImpulsePts>0; ";
   if(InpWindowMs < 50) e += "InpWindowMs>=50; ";
   if(InpMinTicks < 2) e += "InpMinTicks>=2; ";
   if(InpLotStart < 1) e += "InpLotStart>=1; ";
   if(InpLadderLevels < 1) e += "InpLadderLevels>=1; ";
   if(InpTPType == VT_POINTS && InpTPPoints <= 0) e += "InpTPPoints>0; ";
   if(InpTPType == VT_MONEY && InpTPMoney <= 0) e += "InpTPMoney>0; ";
   if(InpUseStopLoss && InpSLType == VT_POINTS && InpSLPoints <= 0) e += "InpSLPoints>0; ";
   if(InpUseStopLoss && InpSLType == VT_MONEY && InpSLMoney <= 0) e += "InpSLMoney>0; ";
   if(InpMaxTradesPerCandle < 1) e += "InpMaxTradesPerCandle>=1; ";
   if(InpUsePyramid && (InpPyramidMax < 1 || InpPyramidLots < 1)) e += "pirâmide: max e lotes >=1; ";
   g_start_min = HHMM(InpStartTime); g_end_min = HHMM(InpEndTime);
   if(g_start_min < 0 || g_end_min < 0 || g_start_min >= g_end_min) e += "horario inicio/fim invalido; ";
   if(e != "") { Print(VB_NAME, ": parametros invalidos: ", e); return false; }
   return true;
}

int OnInit()
{
   if(!ValidateInputs()) return INIT_PARAMETERS_INCORRECT;
   g_point = PointUnit();
   if(g_point <= 0) return INIT_FAILED;
   SymbolSelect(_Symbol, true);

   g_is_tester = (MQLInfoInteger(MQL_TESTER) != 0);
   g_use_server_tp = InpServerTP && !MQLInfoInteger(MQL_TESTER);   // tester da B3 dispara TP de servidor a preco falso
   g_hedging = ((ENUM_ACCOUNT_MARGIN_MODE)AccountInfoInteger(ACCOUNT_MARGIN_MODE) == ACCOUNT_MARGIN_MODE_RETAIL_HEDGING);
   LadderBuild();
   LadderLoad();

   m_trade.SetExpertMagicNumber(InpMagic);
   m_trade.SetDeviationInPoints(InpDeviationPts);
   m_trade.SetTypeFillingBySymbol(_Symbol);
   m_trade.SetMarginMode();
   m_trade.SetAsyncMode(false);
   m_trade.LogLevel(LOG_LEVEL_ERRORS);

   ArrayResize(g_pos, 0);
   g_head = -1; g_count = 0;
   g_sig.dir = 0; g_sig.up = 0; g_sig.dn = 0; g_sig.n = 0; g_sig.span = 0; g_sig.note = "init";
   ZeroMemory(g_tick);
   SymbolInfoTick(_Symbol, g_tick);
   g_spread = (g_tick.ask - g_tick.bid) / g_point;
   g_sig_floor_msc = (long)TimeCurrent() * 1000;

   if(InpTelemetry) TelOpen();
   LogEvent("INFO", "EA_STARTED", VB_NAME + " " + VB_VER + " em " + _Symbol + " | SL " + (InpUseStopLoss ? "LIGADO" : "DESLIGADO") +
            " | escada " + EnumToString(InpLadderMode) + " | piramide " + (InpUsePyramid ? "ON" : "off") +
            " | TP servidor " + (g_use_server_tp ? "ON" : "off"));
   LogParams();
   if(!InpUseStopLoss)
      LogEvent("WARN", "RISCO_SEM_STOP", "Operando SEM Stop Loss: exposicao aberta, gap e margem sao o risco real. Limite diario " +
               (InpUseDailyStop ? D(InpDailyStopMoney, 0) : "DESLIGADO") + " | teto de contratos abertos " + I(InpMaxContractsOpen));
   if(InpUsePyramid && (ENUM_ACCOUNT_MARGIN_MODE)AccountInfoInteger(ACCOUNT_MARGIN_MODE) != ACCOUNT_MARGIN_MODE_RETAIL_HEDGING)
      LogEvent("WARN", "PIRAMIDE_NETTING", "Conta em netting: entradas extras somam volume na mesma posicao (preco medio)");
   string pw;
   if(!TradingAllowed(pw)) LogEvent("WARN", "TRADING_NOT_ALLOWED", pw + " -> nenhuma ordem sera enviada ate corrigir");

   g_t_flush = g_t_panel = g_t_acct = g_t_daily = g_t_rate = ClockMs();
   DailyRefresh(true);
   SyncPositions();
   if(InpShowPanel) PanelBuild();
   PanelUpdate();
   EventSetMillisecondTimer(100);
   return INIT_SUCCEEDED;
}

void OnDeinit(const int reason)
{
   EventKillTimer();
   LogEvent("INFO", "EA_STOPPED", "motivo=" + I(reason) + " ticks=" + I((long)g_tick_count) + " posicoes_abertas=" + I(g_own_count) +
            " escada_nivel=" + I(g_lad_idx + 1));
   LadderSave();
   if(InpTelemetry) TelClose();
   PanelDelete();
   ChartRedraw();
}

//--- fechamento obrigatorio do dia; true = horario passou e as posicoes estao sendo fechadas
bool EodStep()
{
   if(!LZEod_Fechamento()) return false;
   if(InpEodFechaPosicoes)
      for(int k = 0; k < ArraySize(g_pos); k++) if(g_pos[k].exit_reason == "") g_pos[k].exit_reason = "FIM_DIA";
   return LZEod_Tick((long)InpMagic, (long)InpMagic, InpDeviationPts);
}

void OnTick()
{
   g_tick_t0 = GetMicrosecondCount();
   if(!SymbolInfoTick(_Symbol, g_tick)) { LogEvent("ERROR", "TICK_FAIL", "SymbolInfoTick falhou err=" + I(GetLastError())); return; }
   if(g_tick.bid <= 0 || g_tick.ask <= 0 || g_tick.ask < g_tick.bid) return;   // B3: ticks cruzados sao ignorados

   g_tick_count++;
   g_spread = (g_tick.ask - g_tick.bid) / g_point;
   BufPush(g_tick);

   if(DayStart(TimeTradeServer()) != g_day0) DailyRefresh(true);   // virada de dia antes de qualquer entrada
   datetime bt = iTime(_Symbol, PERIOD_M1, 0);
   if(bt != g_bar_time) { g_bar_time = bt; g_trades_candle = 0; }

   SyncPositions();

   //--- fechamento obrigatorio do dia (independe de sinal)
   if(EodStep()) { SyncPositions(); return; }

   ManageExits();
   Analyze(g_sig);

   ENUM_VB_STATE ns = ComputeState(g_reason);
   if(ns != g_state)
   {
      LogEvent("INFO", "STATE_CHANGE", StateName(g_state) + " -> " + StateName(ns) + " | " + g_reason);
      if(g_state == ST_PAUSED || g_state == ST_BLOCK_TRADING) g_sig_floor_msc = g_tick.time_msc;   // retomada: descarta impulso velho
      g_state = ns;
   }

   if(g_state == ST_SCANNING && g_sig.dir != 0) TryEntry();   // com piramide, ComputeState so devolve EM POSICAO no limite de posicoes

   ulong dt = GetMicrosecondCount() - g_tick_t0;
   if(dt > g_dec_us_max) g_dec_us_max = dt;
}

void OnTimer()
{
   if(g_own_count > 0) EodStep();   // fecha no horario mesmo se o feed parar de mandar ticks
   DailyRefresh(false);
   ulong now = ClockMs();
   if(now - g_t_rate >= 1000)
   {
      g_tick_rate = (double)(g_tick_count - g_tc_prev) * 1000.0 / (double)(now - g_t_rate);
      g_tc_prev = g_tick_count; g_t_rate = now;
   }
   if(InpTelemetry && now - g_t_acct >= 5000)
   {
      g_t_acct = now;
      c_account.Write(Pfx() + "," + D(AccountInfoDouble(ACCOUNT_BALANCE), 2) + "," + D(AccountInfoDouble(ACCOUNT_EQUITY), 2) + "," +
                      D(g_daily_real, 2) + "," + D(g_float, 2) + "," + D(g_daily_pl, 2) + "," + I(g_own_count) + "," + D(g_own_lots, 0) + "," +
                      I(g_lad_idx + 1) + "," + I(LadderLots()) + "," + D(g_tick_rate, 0) + "," +
                      I(TerminalInfoInteger(TERMINAL_PING_LAST)) + "," + I(g_d_n) + "," + I(g_d_w) + "," + I(g_d_l));
   }
   if(InpTelemetry && now - g_t_flush >= (ulong)MathMax(100, InpFlushMs)) { g_t_flush = now; TelFlush(); }
   if(now - g_t_panel >= 250) { g_t_panel = now; PanelUpdate(); }
}

void OnChartEvent(const int id, const long &lparam, const double &dparam, const string &sparam)
{
   if(id != CHARTEVENT_OBJECT_CLICK) return;
   if(sparam == PN + "BTN_PAUSE")
   {
      g_paused = !g_paused;
      LogEvent("INFO", "PANEL_PAUSE", g_paused ? "EA pausado pelo painel" : "EA retomado pelo painel");
   }
   else if(sparam == PN + "BTN_CLOSE")
   {
      g_close_all_req = true;
      LogEvent("WARN", "PANEL_CLOSE_ALL", "Fechar tudo solicitado pelo painel");
   }
   else if(sparam == PN + "BTN_MIN")
   {
      g_min = !g_min;
      PanelBuild();
      LogEvent("INFO", "PANEL_MINIMIZE", g_min ? "Painel minimizado" : "Painel expandido");
   }
   else return;
   ObjectSetInteger(0, sparam, OBJPROP_STATE, false);
   PanelUpdate();
}
//+------------------------------------------------------------------+
