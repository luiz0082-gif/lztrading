//+------------------------------------------------------------------+
//|                                              Meridian_B3_HFT.mq5 |
//|   MERIDIAN B3 HFT - Tick Impulse Scalper (lucro rapido e sai)    |
//|   LZ Trading                                                     |
//+------------------------------------------------------------------+
//  HFT: entra no impulso de ticks confirmado (deslocamento, eficiencia,
//  agressao e aceleracao) e sai em segundos: alvo, recuo do pico, corte
//  por falta de continuidade ou tempo maximo. Nao carrega posicao.
//  Sem martingale, sem grade, sem escada, sem recovery.
//  Todas as saidas sao executadas pelo EA (virtuais), a mercado.
//  Dependencia unica: <Trade\Trade.mqh> (biblioteca padrao do MT5).
//+------------------------------------------------------------------+
#property copyright   "LZ Trading - MERIDIAN B3 HFT"
#property version     "2.01"
#property description "MERIDIAN B3 HFT v2.01 - scalper de impulso de ticks: lucro rapido e sai."
#property description "Saidas: alvo, recuo do pico, sem continuidade, tempo maximo. Nao carrega posicao."
#property description "Sem martingale/grade/escada/recovery. Stop Loss implementado e DESLIGADO por padrao."
#property description "Nao ha garantia de lucro."

#include <Trade\Trade.mqh>

#define EA_NAME     "MERIDIAN B3 HFT"
#define EA_VERSION  "2.01"
#define TBUF        8192
#define MOD_MAX     1440
#define PFX         "MRH_"

enum ENUM_MRD_STATE { ST_INIT = 0, ST_READY, ST_PEND_OPEN, ST_IN_POS, ST_PEND_CLOSE, ST_BLOCKED };
enum ENUM_MRD_REGIME { RG_UNKNOWN = 0, RG_RANGE, RG_TREND, RG_HIGHVOL, RG_LOWVOL };
enum ENUM_LOT_MODE
{
   LOT_FIXED    = 0, // Contratos fixos
   LOT_RISK_PCT = 1  // Por risco: % do saldo ate o corte
};
enum ENUM_REJ
{
   REJ_SCORE = 0, REJ_SPREAD, REJ_WINDOW, REJ_MAXTRADES, REJ_DAYLOSS, REJ_DAYGOAL, REJ_CONSEC, REJ_DD,
   REJ_PROFILE, REJ_MICRO, REJ_DIR, REJ_COOLDOWN, REJ_MARGIN, REJ_TRADING, REJ_STRETCH, REJ_ABNORMAL,
   REJ_VWAP, REJ_BACKIN, REJ_EXTPOS, REJ_VOLUME, REJ_ORDER, REJ_N
};

input group "====== 01 | IDENTIFICACAO ======"
input long     InpMagic               = 4201;        // Magic number
input string   InpComment             = "MRH";       // Comentario das ordens

input group "====== 02 | SIMBOLO E TIMEFRAME ======"
input double   InpPointUnit           = 0.0;         // Tamanho de 1 ponto em preco (0 = SYMBOL_POINT; WIN = 1)

input group "====== 03 | ESTRATEGIA / SINAL (por tick) ======"
input bool     InpAllowBuy            = true;        // Permitir COMPRA
input bool     InpAllowSell           = true;        // Permitir VENDA
input double   InpImpulsePts          = 50.0;        // Impulso minimo na janela (pontos)
input int      InpFastMs              = 1000;        // Janela do impulso (ms)
input int      InpSlowMs              = 3000;        // Janela de contexto: aceleracao e agressao (ms)
input int      InpMinTicks            = 4;           // Ticks minimos na janela do impulso
input double   InpMaxPullbackPct      = 35.0;        // Recuo maximo dentro do impulso (% do impulso)
input double   InpMinER               = 0.15;        // Eficiencia minima do impulso: deslocamento/caminho (0-1)
input double   InpMinScore            = 55.0;        // Pontuacao minima da oportunidade (0-100)
input double   InpMaxImpulsePts       = 400.0;       // Impulso acima disso = esgotamento, nao persegue (pontos)

input group "====== 04 | FILTROS ======"
input int      InpMaxSpreadPts        = 10;          // Spread maximo para entrar (pontos)
input double   InpSpreadSpikeMult     = 3.0;         // Bloqueia se spread > N x a media recente
input int      InpMaxTickGapSec       = 20;          // Buraco de ticks acima disso = feed anormal (segundos)
input int      InpAfterGapQuietSec    = 15;          // Espera apos feed anormal (segundos)
input bool     InpTrendEnable         = true;        // Usar contexto de tendencia M1 (nao bloqueia, exige mais)
input int      InpTrendBars           = 10;          // Velas M1 fechadas na tendencia
input double   InpTrendMinER          = 0.35;        // Eficiencia minima para considerar tendencia (0-1)
input double   InpCTImpulseMult       = 1.5;         // Contra a tendencia exige impulso x N

input group "====== 05 | HORARIOS E SESSOES (hora do servidor) ======"
input int      InpFirstEntryHour      = 9;           // Primeira entrada: hora
input int      InpFirstEntryMin       = 5;           // Primeira entrada: minuto
input int      InpLastEntryHour       = 17;          // Ultima entrada: hora
input int      InpLastEntryMin        = 20;          // Ultima entrada: minuto
input bool     InpEodCloseEnable      = true;        // Fechar a posicao no fim do dia
input int      InpEodHour             = 17;          // Fechamento do dia: hora
input int      InpEodMin              = 30;          // Fechamento do dia: minuto

input group "====== 06 | EXECUCAO ======"
input int      InpDeviationPts        = 20;          // Desvio maximo da ordem a mercado (pontos do simbolo)
input int      InpRetries             = 1;           // Tentativas extras em recotacao/timeout
input int      InpConfirmTimeoutMs    = 5000;        // Tempo para confirmar a posicao (ms)
input int      InpOrderFailCoolSec    = 5;           // Pausa apos falha de ordem (segundos)
input int      InpCooldownMs          = 1000;        // Pausa entre operacoes (ms)
input int      InpMaxTradesPerCandle  = 3;           // Maximo de entradas por vela M1

input group "====== 07 | GESTAO DE RISCO ======"
input ENUM_LOT_MODE InpLotMode        = LOT_FIXED;   // Dimensionamento
input double   InpLots                = 1.0;         // Contratos fixos
input double   InpRiskPct             = 0.25;        // Modo risco: % do saldo ate o corte de emergencia
input double   InpMaxLots             = 5.0;         // Teto de contratos por operacao
input bool     InpUseTradeLossCap     = true;        // Emergencia: limite de perda por operacao (fecha a mercado)
input double   InpTradeLossCapMoney   = 30.0;        // Perda liquida maxima por operacao (moeda da conta)
input bool     InpUseEquityDDGuard    = true;        // Trava de drawdown desde o pico (bloqueia novas entradas)
input double   InpEquityDDPct         = 10.0;        // Drawdown do capital estimado que aciona a trava (%)
input int      InpMaxConsecLosses     = 0;           // Perdas seguidas que pausam o EA (0 = sem pausa)
input int      InpConsecPauseMin      = 15;          // Duracao da pausa por perdas seguidas (minutos)
input bool     InpCheckMargin         = true;        // Conferir margem livre antes de enviar
input double   InpFeePerSideMoney     = 0.25;        // Taxas por contrato por lado, para o liquido por pontos (moeda)

input group "====== 08 | STOP LOSS (desativado por padrao) ======"
input bool     InpUseStopLoss         = false;       // Usar Stop Loss de preco
input double   InpSLPoints            = 150.0;       // Distancia do stop (pontos)
input bool     InpSLServer            = false;       // true = stop real na corretora; false = stop virtual (EA)

input group "====== 09 | PROFIT / ALVO ======"
input bool     InpUseTakeProfit       = true;        // Usar alvo
input double   InpTPPoints            = 160.0;       // Alvo (pontos)
input bool     InpUseDailyGoal        = false;       // Usar meta diaria (fecha e para no dia)
input double   InpDailyGoalMoney      = 500.0;       // Meta diaria (moeda da conta)

input group "====== 10 | GERENCIAMENTO DE POSICAO (saida rapida) ======"
input bool     InpRecoilEnable        = true;        // Recuo do pico: realiza quando devolve parte do lucro
input double   InpRecoilArmPts        = 15.0;        // Lucro que arma o recuo (pontos)
input double   InpRecoilPoints        = 6.0;         // Devolucao minima que fecha (pontos)
input double   InpRecoilPctPeak       = 40.0;        // Devolucao em % do pico (usa o maior dos dois)
input bool     InpNoFollowEnable      = false;       // Corte rapido: sai se o impulso nao continuar
input int      InpNoFollowMs          = 3000;        // Tempo para o impulso continuar (ms)
input double   InpNoFollowMinPts      = 10.0;        // Lucro minimo que o pico precisa atingir nesse tempo (pontos)
input bool     InpMaxHoldEnable       = true;        // Tempo maximo: sai de qualquer jeito (HFT nao carrega posicao)
input int      InpMaxHoldSec          = 120;         // Tempo maximo da operacao (segundos)
input int      InpReentryCooldownMin  = 0;           // (reservado; a pausa entre operacoes esta no setor 06)

input group "====== 11 | LIMITES DIARIOS ======"
input bool     InpUseDailyLoss        = true;        // Usar limite de perda diaria
input double   InpDailyLossMoney      = 300.0;       // Perda maxima do dia, com flutuante (moeda da conta)
input bool     InpDailyLossClose      = true;        // Ao atingir o limite, fecha a posicao aberta
input int      InpMaxTradesDay        = 600;         // Maximo de operacoes por dia

input group "====== 12 | PAINEL ======"
input bool     InpShowPanel           = true;        // Mostrar painel
input int      InpPanelX              = 12;          // Posicao X (pixels)
input int      InpPanelY              = 24;          // Posicao Y (pixels)

input group "====== 13 | TELEMETRIA / CSV / LOGS ======"
input bool     InpTelemetry           = true;        // Gravar CSV (eventos, decisoes, operacoes, resumo)
input string   InpTelemetryRoot       = "Meridian_B3_HFT"; // Pasta dentro de MQL5\Files
input bool     InpLogDecisions        = true;        // Gravar toda avaliacao de sinal (aceita ou rejeitada)
input int      InpFlushSec            = 5;           // Intervalo de gravacao em disco (segundos)

input group "====== 14 | AVANCADO / DIAGNOSTICO ======"
input bool     InpNetFromPoints       = true;        // Liquido calculado por pontos (obrigatorio no tester da Clear)
input bool     InpDebug               = false;       // Log detalhado no Diario

//+------------------------------------------------------------------+
//| Estruturas                                                       |
//+------------------------------------------------------------------+
struct STk
{
   long   msc;
   double bid, ask, vol;
   uint   flags;
};

struct SMicro
{
   int    n_f, n_s;       // ticks nas janelas rapida e lenta
   double disp_f, disp_s; // deslocamento do mid (pontos, com sinal)
   double er_f, er_s;     // eficiencia = |deslocamento| / caminho
   double vel_f, vel_s;   // velocidade (pontos por segundo)
   double accel;          // vel_f - vel_s
   double imb;            // desequilibrio de agressao (-1..+1)
   double rate;           // ticks por segundo (janela lenta)
   bool   tape;           // true = agressor real (flags BUY/SELL); false = regra do tick
};

struct SDay
{
   datetime date;
   bool     ok;
   double   open, prev_close, hi, lo, last_close;
   double   vwap, path, atr;
   int      bars;
   datetime last_bar;
};

struct SDec
{
   int    mod, dir;
   double px, upper, lower, vwap, width, excess;
   double s_break, s_struct, s_eff, s_micro, s_vol, pen, score, thr;
   double vol_ratio, er_sess;
   int    regime;
   string action, reason;
};

struct SPos
{
   bool     on;
   ulong    ticket;
   long     pos_id;
   int      dir;
   double   vol, open;
   long     open_msc;
   datetime open_time;
   double   extreme, peak_pts, trough_pts, peak_net, trough_net;
   double   cur_pts, cur_net;
   double   score, width, sl_server;
   int      regime;
   bool     adopted;
   string   close_reason;
   long     close_sent_msc;
};

//+------------------------------------------------------------------+
//| Telemetria: arquivo CSV append-only                              |
//+------------------------------------------------------------------+
class CCsv
{
private:
   int    m_h;
public:
            CCsv() { m_h = INVALID_HANDLE; }
   bool     Open(const string path, const string header)
   {
      Close();
      m_h = FileOpen(path, FILE_READ | FILE_WRITE | FILE_SHARE_READ | FILE_TXT | FILE_ANSI);
      if(m_h == INVALID_HANDLE) return false;
      if(FileSize(m_h) == 0) FileWriteString(m_h, header + "\r\n");
      FileSeek(m_h, 0, SEEK_END);
      return true;
   }
   void     Row(const string s) { if(m_h != INVALID_HANDLE) FileWriteString(m_h, s + "\r\n"); }
   void     Flush()             { if(m_h != INVALID_HANDLE) FileFlush(m_h); }
   void     Close()             { if(m_h != INVALID_HANDLE) { FileClose(m_h); m_h = INVALID_HANDLE; } }
};

//+------------------------------------------------------------------+
//| Globais                                                          |
//+------------------------------------------------------------------+
CTrade         m_trade;
CCsv           c_events, c_dec, c_trades, c_summary;

// simbolo
double         g_point = 0, g_tick_size = 0, g_mpp = 0;   // ponto, tick, moeda por ponto por contrato
double         g_vol_min = 0, g_vol_max = 0, g_vol_step = 0;
bool           g_netting = false;

// ticks
STk            g_tb[TBUF];
int            g_th = -1, g_tn = 0;
MqlTick        g_tick;
double         g_spread = 0, g_spread_ema = 0;
long           g_quiet_until_msc = 0;
long           g_tick_count = 0, g_tick_bad = 0;

// perfil e dia
double         g_noise[MOD_MAX];    // media de |fechamento/abertura - 1| no minuto
double         g_rngp[MOD_MAX];     // media de (max-min ate o minuto)/abertura
int            g_prof_days = 0;
bool           g_prof_ok = false;
double         g_prev_close = 0;
SDay           g_day;
datetime       g_today = 0;
datetime       g_bar_time = 0;
int            g_sess_open_mod = 0, g_sess_close_mod = 0, g_first_mod = 0, g_last_mod = 0, g_eod_mod = 0;

// estado
ENUM_MRD_STATE g_state = ST_INIT;
string         g_block = "";
bool           g_paused = false, g_close_req = false;
SPos           g_pos;
SDec           g_dec;                // ultima avaliacao
int            g_pend_dir = 0;       // entrada aprovada aguardando microfluxo
long           g_pend_until_msc = 0;
long           g_open_deadline_msc = 0;
ulong          g_open_order = 0;
double         g_open_vol_req = 0;
long           g_order_cool_until = 0;   // TimeCurrent
long           g_seq = 0;

// risco / dia
double         g_day_net = 0;        // realizado no dia (liquido proprio)
int            g_day_trades = 0, g_day_wins = 0, g_day_fail = 0;
int            g_consec = 0;
datetime       g_pause_until = 0;
datetime       g_next_entry = 0;
bool           g_goal_hit = false, g_loss_hit = false, g_dd_block = false;
double         g_ledger = 0, g_ledger_peak = 0, g_base_balance = 0;
int            g_rej[REJ_N];
datetime       g_last_flush = 0;
ulong          g_last_panel = 0;

//+------------------------------------------------------------------+
//| Utilitarios                                                      |
//+------------------------------------------------------------------+
datetime DayOf(const datetime t)  { return (datetime)(t - (t % 86400)); }
int      ModOf(const datetime t)  { return (int)((t % 86400) / 60); }
string   D(const double v, const int dg) { return DoubleToString(v, dg); }
string   I(const long v)          { return IntegerToString(v); }
string   Q(const string s)        { string t = s; StringReplace(t, "\"", "'"); return "\"" + t + "\""; }
double   Clamp(const double v, const double a, const double b) { return MathMax(a, MathMin(b, v)); }
string   Hm(const int mod)        { return StringFormat("%02d:%02d", mod / 60, mod % 60); }

string TsMs(const long msc)
{
   return TimeToString((datetime)(msc / 1000), TIME_DATE | TIME_SECONDS) + "." + StringFormat("%03d", (int)(msc % 1000));
}

string RejName(const int r)
{
   switch(r)
   {
      case REJ_SCORE:     return "nota_baixa";
      case REJ_SPREAD:    return "spread";
      case REJ_WINDOW:    return "fora_do_horario";
      case REJ_MAXTRADES: return "limite_operacoes_dia";
      case REJ_DAYLOSS:   return "perda_diaria";
      case REJ_DAYGOAL:   return "meta_diaria";
      case REJ_CONSEC:    return "pausa_perdas_seguidas";
      case REJ_DD:        return "trava_drawdown";
      case REJ_PROFILE:   return "perfil_insuficiente";
      case REJ_MICRO:     return "microfluxo_contra";
      case REJ_DIR:       return "direcao_desabilitada";
      case REJ_COOLDOWN:  return "espera_reentrada";
      case REJ_MARGIN:    return "margem";
      case REJ_TRADING:   return "negociacao_bloqueada";
      case REJ_STRETCH:   return "esticado";
      case REJ_ABNORMAL:  return "mercado_anormal";
      case REJ_VWAP:      return "lado_errado_do_vwap";
      case REJ_BACKIN:    return "voltou_para_a_faixa";
      case REJ_EXTPOS:    return "posicao_externa_netting";
      case REJ_VOLUME:    return "volume_invalido";
      case REJ_ORDER:     return "falha_de_ordem";
   }
   return "outro";
}

string StateName(const ENUM_MRD_STATE s)
{
   switch(s)
   {
      case ST_INIT:       return "INIT";
      case ST_READY:      return "PRONTO";
      case ST_PEND_OPEN:  return "ENVIANDO";
      case ST_IN_POS:     return "POSICIONADO";
      case ST_PEND_CLOSE: return "FECHANDO";
      case ST_BLOCKED:    return "BLOQUEADO";
   }
   return "?";
}

string RegimeName(const int r)
{
   switch(r)
   {
      case RG_RANGE:   return "LATERAL";
      case RG_TREND:   return "DIRECIONAL";
      case RG_HIGHVOL: return "ALTA_VOL";
      case RG_LOWVOL:  return "BAIXA_VOL";
   }
   return "SEM_DADOS";
}

string GvKey(const string k) { return "MRD_" + _Symbol + "_" + I(InpMagic) + "_" + k; }

double NormPrice(const double p)
{
   if(g_tick_size <= 0) return NormalizeDouble(p, _Digits);
   return NormalizeDouble(MathRound(p / g_tick_size) * g_tick_size, _Digits);
}

double NormVol(const double v)
{
   if(g_vol_step <= 0) return 0;
   double x = MathFloor(v / g_vol_step + 1e-9) * g_vol_step;
   if(x < g_vol_min) return 0;
   if(x > g_vol_max) x = g_vol_max;
   return NormalizeDouble(x, 2);
}

//+------------------------------------------------------------------+
//| Diagnostic Logger                                                |
//+------------------------------------------------------------------+
string Core()
{
   g_seq++;
   return I(g_seq) + "," + TsMs(g_tick.time_msc) + "," + _Symbol + "," + I(InpMagic) + "," + EA_VERSION;
}

void LogEvent(const string level, const string code, const string msg)
{
   if(InpDebug || level != "INFO") Print(EA_NAME, " | ", level, " | ", code, " | ", msg);
   if(!InpTelemetry) return;
   c_events.Row(Core() + "," + level + "," + code + "," + Q(msg) + "," + StateName(g_state));
}

void TelOpen()
{
   if(!InpTelemetry) return;
   string dir = InpTelemetryRoot + "\\" + _Symbol + "_" + I(InpMagic) + "\\";
   c_events.Open(dir + "events.csv", "seq,t_server,symbol,magic,version,level,code,message,state");
   c_dec.Open(dir + "decisions.csv",
              "seq,t_server,symbol,magic,version,mod,dir,price,impulse_pts,pullback_pct,trend_dir,thr_pts,er_window,s_impulse,s_trend,s_er,s_tape,s_accel,penalty,score,threshold,trend,trend_er,accel,spread_pts,micro_disp_s,micro_er_s,micro_imb,micro_rate,tape,action,reason");
   c_trades.Open(dir + "trades.csv",
                 "seq,t_server,symbol,magic,version,ticket,dir,volume,open_time,open_price,close_time,close_price,pts,net,broker_net,hold_s,mfe_pts,mae_pts,mfe_net,mae_net,exit_reason,score,regime,width_pts,adopted,day_net,day_trades");
   c_summary.Open(dir + "summary.csv", "seq,t_server,symbol,magic,version,day,trades,wins,day_net,ledger,ticks,ticks_bad,rejections");
}

void TelFlush()
{
   c_events.Flush(); c_dec.Flush(); c_trades.Flush(); c_summary.Flush();
}

void LogDecision(const SDec &d, const SMicro &m)
{
   if(!InpTelemetry || !InpLogDecisions) return;
   c_dec.Row(Core() + "," + Hm(d.mod) + "," + I(d.dir) + "," + D(d.px, _Digits) + "," + D(d.upper, _Digits) + "," + D(d.lower, _Digits) + "," +
             D(d.vwap, _Digits) + "," + D(d.width, 1) + "," + D(d.excess, 3) + "," + D(d.s_break, 1) + "," + D(d.s_struct, 1) + "," + D(d.s_eff, 1) + "," +
             D(d.s_micro, 1) + "," + D(d.s_vol, 1) + "," + D(d.pen, 1) + "," + D(d.score, 1) + "," + D(d.thr, 1) + "," + RegimeName(d.regime) + "," +
             D(d.vol_ratio, 2) + "," + D(d.er_sess, 3) + "," + D(g_spread, 1) + "," + D(m.disp_s, 1) + "," + D(m.er_s, 2) + "," + D(m.imb, 2) + "," +
             D(m.rate, 1) + "," + (m.tape ? "1" : "0") + "," + d.action + "," + Q(d.reason));
}

void LogSummary()
{
   if(!InpTelemetry) return;
   string rj = "";
   for(int i = 0; i < REJ_N; i++) if(g_rej[i] > 0) rj += (rj == "" ? "" : ";") + RejName(i) + "=" + I(g_rej[i]);
   c_summary.Row(Core() + "," + TimeToString(g_today, TIME_DATE) + "," + I(g_day_trades) + "," + I(g_day_wins) + "," + D(g_day_net, 2) + "," +
                 D(g_ledger, 2) + "," + I(g_tick_count) + "," + I(g_tick_bad) + "," + Q(rj));
}

void Reject(const int r) { if(r >= 0 && r < REJ_N) g_rej[r]++; }

//+------------------------------------------------------------------+
//| Tick Processing Engine                                           |
//+------------------------------------------------------------------+
void TkPush(const MqlTick &t)
{
   g_th = (g_th + 1) % TBUF;
   g_tb[g_th].msc = t.time_msc;
   g_tb[g_th].bid = t.bid;
   g_tb[g_th].ask = t.ask;
   g_tb[g_th].vol = (t.volume_real > 0) ? t.volume_real : (double)t.volume;
   g_tb[g_th].flags = t.flags;
   if(g_tn < TBUF) g_tn++;
}

// Calculado sob demanda (decisao/painel), nao a cada tick.
void MicroCalc(SMicro &m)
{
   m.n_f = 0; m.n_s = 0; m.disp_f = 0; m.disp_s = 0; m.er_f = 0; m.er_s = 0;
   m.vel_f = 0; m.vel_s = 0; m.accel = 0; m.imb = 0; m.rate = 0; m.tape = false;
   if(g_tn < 2 || g_point <= 0) return;

   long   now = g_tb[g_th].msc;
   double mid_now = (g_tb[g_th].bid + g_tb[g_th].ask) * 0.5;
   double prev = mid_now, path = 0, path_f = 0, mid_f = mid_now, mid_s = mid_now;
   double vb = 0, vs = 0;
   int    up = 0, dn = 0;
   long   t_f = now, t_s = now;

   for(int i = 0; i < g_tn; i++)
   {
      int  k = (g_th - i + TBUF) % TBUF;
      long age = now - g_tb[k].msc;
      if(age > InpSlowMs) break;
      double mid = (g_tb[k].bid + g_tb[k].ask) * 0.5;
      double step = MathAbs(prev - mid);
      path += step;
      if(prev > mid) up++; else if(prev < mid) dn++;   // prev e mais novo que mid
      if((g_tb[k].flags & TICK_FLAG_BUY) != 0  && g_tb[k].vol > 0) vb += g_tb[k].vol;
      if((g_tb[k].flags & TICK_FLAG_SELL) != 0 && g_tb[k].vol > 0) vs += g_tb[k].vol;
      if(age <= InpFastMs) { path_f += step; mid_f = mid; t_f = g_tb[k].msc; m.n_f++; }
      mid_s = mid; t_s = g_tb[k].msc; m.n_s++;
      prev = mid;
   }

   m.disp_f = (mid_now - mid_f) / g_point;
   m.disp_s = (mid_now - mid_s) / g_point;
   m.er_f = (path_f > 0) ? MathAbs(mid_now - mid_f) / path_f : 0;
   m.er_s = (path > 0) ? MathAbs(mid_now - mid_s) / path : 0;
   double df = (double)(now - t_f) / 1000.0, ds = (double)(now - t_s) / 1000.0;
   m.vel_f = (df > 0) ? m.disp_f / df : 0;
   m.vel_s = (ds > 0) ? m.disp_s / ds : 0;
   m.accel = m.vel_f - m.vel_s;
   m.rate  = (ds > 0) ? (double)m.n_s / ds : 0;
   if(vb + vs > 0)       { m.imb = (vb - vs) / (vb + vs); m.tape = true; }
   else if(up + dn > 0)  { m.imb = (double)(up - dn) / (double)(up + dn); }
}

//+------------------------------------------------------------------+
//| Contexto de tendencia M1 (ponta viva + velas fechadas)           |
//+------------------------------------------------------------------+
long   g_cool_until_msc = 0, g_floor_msc = 0;
int    g_tw = -1;                 // indice do tick mais antigo dentro da janela do impulso
int    g_trend_dir = 0, g_trades_bar = 0;
double g_trend_er = 0;
ulong  g_trend_t = 0;
long   g_last_dec_msc = 0;
string g_last_dec_reason = "";

void TrendUpdate()
{
   g_trend_dir = 0; g_trend_er = 0;
   if(!InpTrendEnable) return;
   int n = MathMax(3, InpTrendBars);
   double c[];
   if(CopyClose(_Symbol, PERIOD_M1, 1, n, c) != n) return;
   double bid = g_tick.bid;
   double net = bid - c[0], path = 0, path_c = 0;
   for(int i = 1; i < n; i++) path_c += MathAbs(c[i] - c[i - 1]);
   path = path_c + MathAbs(bid - c[n - 1]);
   double er = (path > 0) ? MathAbs(net) / path : 0;
   if(er >= InpTrendMinER) { g_trend_dir = (net > 0) ? 1 : -1; g_trend_er = er; return; }
   // segunda opiniao so com velas fechadas (o repique ao vivo dilui a eficiencia)
   double net_c = c[n - 1] - c[0];
   double er_c = (path_c > 0) ? MathAbs(net_c) / path_c : 0;
   g_trend_er = MathMax(er, er_c);
   if(er_c >= InpTrendMinER) g_trend_dir = (net_c > 0) ? 1 : -1;
}

//+------------------------------------------------------------------+
//| Risk Management                                                  |
//+------------------------------------------------------------------+
double MoneyFromPts(const double pts, const double vol) { return pts * g_mpp * vol; }

double Floating() { return g_pos.on ? g_pos.cur_net : 0.0; }

bool TradingAllowed(string &why)
{
   why = "";
   if(!TerminalInfoInteger(TERMINAL_CONNECTED) && !MQLInfoInteger(MQL_TESTER)) { why = "terminal desconectado"; return false; }
   if(!TerminalInfoInteger(TERMINAL_TRADE_ALLOWED)) { why = "Algo Trading desligado no terminal"; return false; }
   if(!MQLInfoInteger(MQL_TRADE_ALLOWED))           { why = "Algo Trading desligado neste EA"; return false; }
   if(!AccountInfoInteger(ACCOUNT_TRADE_ALLOWED))   { why = "conta sem permissao de negociacao"; return false; }
   if(!AccountInfoInteger(ACCOUNT_TRADE_EXPERT))    { why = "conta nao permite EAs"; return false; }
   long tm = SymbolInfoInteger(_Symbol, SYMBOL_TRADE_MODE);
   if(tm == SYMBOL_TRADE_MODE_DISABLED || tm == SYMBOL_TRADE_MODE_CLOSEONLY) { why = "simbolo sem negociacao (modo " + I(tm) + ")"; return false; }
   return true;
}

bool ExternalPositionNetting()
{
   if(!g_netting) return false;
   if(!PositionSelect(_Symbol)) return false;
   return (PositionGetInteger(POSITION_MAGIC) != InpMagic);
}

void LedgerSave()
{
   if(MQLInfoInteger(MQL_TESTER)) return;
   GlobalVariableSet(GvKey("LEDGER"), g_ledger);
   GlobalVariableSet(GvKey("PEAK"), g_ledger_peak);
   GlobalVariableSet(GvKey("BASE"), g_base_balance);
   GlobalVariableSet(GvKey("DDBLOCK"), g_dd_block ? 1.0 : 0.0);
}

void LedgerLoad()
{
   g_ledger = 0; g_ledger_peak = 0; g_dd_block = false;
   g_base_balance = AccountInfoDouble(ACCOUNT_BALANCE);
   if(MQLInfoInteger(MQL_TESTER)) return;
   if(GlobalVariableCheck(GvKey("LEDGER")) && GlobalVariableCheck(GvKey("BASE")))
   {
      double b = GlobalVariableGet(GvKey("BASE"));
      double l = GlobalVariableGet(GvKey("LEDGER"));
      double p = GlobalVariableGet(GvKey("PEAK"));
      // validacao: valores finitos e coerentes; senao recomeca do zero
      if(MathIsValidNumber(b) && MathIsValidNumber(l) && MathIsValidNumber(p) && b > 0 && p >= l)
      {
         g_base_balance = b; g_ledger = l; g_ledger_peak = p;
         g_dd_block = (GlobalVariableGet(GvKey("DDBLOCK")) > 0.5);
      }
   }
}

void DDReset(const string why)
{
   g_ledger_peak = g_ledger + Floating();
   g_dd_block = false;
   LedgerSave();
   LogEvent("WARN", "DD_RESET", why);
}

// Capital estimado = saldo base + resultado proprio acumulado + flutuante proprio
void DDCheck()
{
   if(!InpUseEquityDDGuard) return;
   double cur = g_ledger + Floating();
   if(cur > g_ledger_peak) g_ledger_peak = cur;
   double eq_peak = g_base_balance + g_ledger_peak;
   if(eq_peak <= 0) return;
   double dd = (g_ledger_peak - cur) / eq_peak * 100.0;
   if(!g_dd_block && dd >= InpEquityDDPct)
   {
      g_dd_block = true;
      LedgerSave();
      LogEvent("ERROR", "DD_GUARD", "drawdown " + D(dd, 2) + "% >= " + D(InpEquityDDPct, 2) + "% | novas entradas bloqueadas ate RESET DD no painel");
   }
}

double CalcLots(const double stop_pts)
{
   double v = InpLots;
   if(InpLotMode == LOT_RISK_PCT)
   {
      double risk = AccountInfoDouble(ACCOUNT_BALANCE) * InpRiskPct / 100.0;
      double per  = MathMax(1.0, stop_pts) * g_mpp;
      v = (per > 0) ? risk / per : 0;
   }
   v = MathMin(v, InpMaxLots);
   return NormVol(v);
}

//+------------------------------------------------------------------+
//| Execution Engine                                                 |
//+------------------------------------------------------------------+
bool Retryable(const uint rc)
{
   return (rc == TRADE_RETCODE_REQUOTE || rc == TRADE_RETCODE_PRICE_CHANGED || rc == TRADE_RETCODE_PRICE_OFF ||
           rc == TRADE_RETCODE_TIMEOUT || rc == TRADE_RETCODE_CONNECTION || rc == TRADE_RETCODE_TOO_MANY_REQUESTS);
}

bool MarginOK(const int dir, const double vol, const double price)
{
   if(!InpCheckMargin) return true;
   double need = 0;
   ResetLastError();
   if(!OrderCalcMargin(dir > 0 ? ORDER_TYPE_BUY : ORDER_TYPE_SELL, _Symbol, vol, price, need)) return true;   // sem calculo: nao bloqueia, a corretora decide
   if(need <= 0) return true;
   return (need <= AccountInfoDouble(ACCOUNT_MARGIN_FREE));
}

double ServerSL(const int dir, const double price)
{
   if(!InpUseStopLoss || !InpSLServer || InpSLPoints <= 0) return 0.0;
   double lvl = (double)SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL) * _Point;
   double dist = MathMax(InpSLPoints * g_point, lvl + g_tick_size);
   return NormPrice(dir > 0 ? price - dist : price + dist);
}

bool ExecOpen(const int dir, const double vol)
{
   uint rc = 0;
   for(int a = 0; a <= InpRetries; a++)
   {
      MqlTick t;
      if(!SymbolInfoTick(_Symbol, t)) continue;
      double price = (dir > 0) ? t.ask : t.bid;
      double sl = ServerSL(dir, price);
      ulong t0 = GetMicrosecondCount();
      bool sent = (dir > 0) ? m_trade.Buy(vol, _Symbol, price, sl, 0.0, InpComment) : m_trade.Sell(vol, _Symbol, price, sl, 0.0, InpComment);
      ulong lat = GetMicrosecondCount() - t0;
      rc = m_trade.ResultRetcode();
      bool ok = (sent && (rc == TRADE_RETCODE_DONE || rc == TRADE_RETCODE_DONE_PARTIAL || rc == TRADE_RETCODE_PLACED));
      LogEvent(ok ? "INFO" : "ERROR", "ORDER_OPEN", (dir > 0 ? "BUY " : "SELL ") + D(vol, 2) + " req=" + D(price, _Digits) + " sl=" + D(sl, _Digits) +
               " tentativa=" + I(a) + " retcode=" + I(rc) + " " + m_trade.ResultRetcodeDescription() + " ordem=" + I((long)m_trade.ResultOrder()) +
               " negocio=" + I((long)m_trade.ResultDeal()) + " lat_us=" + I((long)lat));
      if(ok)
      {
         g_open_order = m_trade.ResultOrder();
         g_open_vol_req = vol;
         g_open_deadline_msc = g_tick.time_msc + InpConfirmTimeoutMs;
         g_pos.sl_server = sl;
         return true;
      }
      if(!Retryable(rc)) break;
      if(!MQLInfoInteger(MQL_TESTER)) Sleep(120);
   }
   g_order_cool_until = (long)TimeCurrent() + InpOrderFailCoolSec;
   Reject(REJ_ORDER);
   return false;
}

void ExecClose(const string reason)
{
   if(!g_pos.on) return;
   if(g_state == ST_PEND_CLOSE && g_tick.time_msc - g_pos.close_sent_msc < 1000) return;   // nao duplica o fechamento
   g_pos.close_reason = reason;
   g_pos.close_sent_msc = g_tick.time_msc;
   ulong t0 = GetMicrosecondCount();
   bool sent = m_trade.PositionClose(g_pos.ticket, (ulong)InpDeviationPts);
   ulong lat = GetMicrosecondCount() - t0;
   uint rc = m_trade.ResultRetcode();
   bool ok = (sent && (rc == TRADE_RETCODE_DONE || rc == TRADE_RETCODE_DONE_PARTIAL || rc == TRADE_RETCODE_PLACED));
   LogEvent(ok ? "INFO" : "ERROR", "ORDER_CLOSE", "ticket=" + I((long)g_pos.ticket) + " motivo=" + reason + " retcode=" + I(rc) + " " +
            m_trade.ResultRetcodeDescription() + " lat_us=" + I((long)lat));
   g_state = ST_PEND_CLOSE;   // mesmo em falha: SyncPosition volta para POSICIONADO e a protecao tenta de novo apos 1 s
}

//+------------------------------------------------------------------+
//| Position Management: reconciliacao com a corretora               |
//+------------------------------------------------------------------+
bool FindOwnPosition(ulong &ticket)
{
   ticket = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong tk = PositionGetTicket(i);
      if(tk == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if(PositionGetInteger(POSITION_MAGIC) != InpMagic) continue;
      ticket = tk;
      return true;
   }
   return false;
}

void PosClear()
{
   g_pos.on = false; g_pos.ticket = 0; g_pos.pos_id = 0; g_pos.dir = 0; g_pos.vol = 0; g_pos.open = 0;
   g_pos.open_msc = 0; g_pos.open_time = 0; g_pos.extreme = 0; g_pos.peak_pts = 0; g_pos.trough_pts = 0;
   g_pos.peak_net = 0; g_pos.trough_net = 0; g_pos.cur_pts = 0; g_pos.cur_net = 0; g_pos.score = 0;
   g_pos.width = 0; g_pos.sl_server = 0; g_pos.regime = RG_UNKNOWN; g_pos.adopted = false;
   g_pos.close_reason = ""; g_pos.close_sent_msc = 0;
}

void PosAdopt(const ulong ticket, const bool adopted)
{
   if(!PositionSelectByTicket(ticket)) return;
   double keep_sl = g_pos.sl_server;
   PosClear();
   g_pos.on = true;
   g_pos.ticket = ticket;
   g_pos.pos_id = PositionGetInteger(POSITION_IDENTIFIER);
   g_pos.dir = (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY) ? 1 : -1;
   g_pos.vol = PositionGetDouble(POSITION_VOLUME);
   g_pos.open = PositionGetDouble(POSITION_PRICE_OPEN);
   g_pos.open_msc = PositionGetInteger(POSITION_TIME_MSC);
   g_pos.open_time = (datetime)PositionGetInteger(POSITION_TIME);
   g_pos.extreme = g_pos.open;
   g_pos.sl_server = adopted ? PositionGetDouble(POSITION_SL) : keep_sl;
   g_pos.adopted = adopted;
   if(!adopted) { g_pos.score = g_dec.score; g_pos.regime = g_dec.regime; g_pos.width = g_dec.width; }
   g_state = ST_IN_POS;
   LogEvent("INFO", adopted ? "POSITION_ADOPTED" : "POSITION_OPENED", "ticket=" + I((long)ticket) + (g_pos.dir > 0 ? " BUY " : " SELL ") + D(g_pos.vol, 2) +
            " @ " + D(g_pos.open, _Digits) + " sl_servidor=" + D(g_pos.sl_server, _Digits) + " nota=" + D(g_pos.score, 1) + " regime=" + RegimeName(g_pos.regime));
   if(!adopted && MathAbs(g_pos.vol - g_open_vol_req) > 1e-8)
      LogEvent("WARN", "PARTIAL_FILL", "pedido=" + D(g_open_vol_req, 2) + " executado=" + D(g_pos.vol, 2));
}

void PosUpdate()
{
   if(!g_pos.on) return;
   double px = (g_pos.dir > 0) ? g_tick.bid : g_tick.ask;
   g_pos.cur_pts = g_pos.dir * (px - g_pos.open) / g_point;
   g_pos.cur_net = MoneyFromPts(g_pos.cur_pts, g_pos.vol) - 2.0 * InpFeePerSideMoney * g_pos.vol;
   if(!InpNetFromPoints && PositionSelectByTicket(g_pos.ticket))
      g_pos.cur_net = PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP);
   if(g_pos.dir > 0) { if(px > g_pos.extreme) g_pos.extreme = px; }
   else              { if(px < g_pos.extreme) g_pos.extreme = px; }
   if(g_pos.cur_pts > g_pos.peak_pts)     g_pos.peak_pts = g_pos.cur_pts;
   if(g_pos.cur_pts < g_pos.trough_pts)   g_pos.trough_pts = g_pos.cur_pts;
   if(g_pos.cur_net > g_pos.peak_net)     g_pos.peak_net = g_pos.cur_net;
   if(g_pos.cur_net < g_pos.trough_net)   g_pos.trough_net = g_pos.cur_net;
}

string DealReasonText(const long r)
{
   switch((int)r)
   {
      case DEAL_REASON_SL:     return "SL_SERVIDOR";
      case DEAL_REASON_TP:     return "TP_SERVIDOR";
      case DEAL_REASON_SO:     return "STOP_OUT";
      case DEAL_REASON_CLIENT: return "MANUAL";
      case DEAL_REASON_MOBILE: return "MANUAL_MOBILE";
      case DEAL_REASON_WEB:    return "MANUAL_WEB";
      case DEAL_REASON_EXPERT: return "EXPERT";
   }
   return "EXTERNO_" + I(r);
}

// Resultado real pela historia de negocios da posicao (precos de execucao, nao o bid/ask da decisao).
bool HistFill(const long pos_id, double &px_in, double &px_out, double &vol_out, double &broker_net, long &reason, long &t_out_msc)
{
   px_in = 0; px_out = 0; vol_out = 0; broker_net = 0; reason = -1; t_out_msc = 0;
   if(!HistorySelectByPosition(pos_id)) return false;
   double vin = 0, sin = 0, sout = 0;
   int n = HistoryDealsTotal();
   for(int i = 0; i < n; i++)
   {
      ulong dk = HistoryDealGetTicket(i);
      if(dk == 0) continue;
      long   e = HistoryDealGetInteger(dk, DEAL_ENTRY);
      double v = HistoryDealGetDouble(dk, DEAL_VOLUME), p = HistoryDealGetDouble(dk, DEAL_PRICE);
      broker_net += HistoryDealGetDouble(dk, DEAL_PROFIT) + HistoryDealGetDouble(dk, DEAL_SWAP) +
                    HistoryDealGetDouble(dk, DEAL_COMMISSION) + HistoryDealGetDouble(dk, DEAL_FEE);
      if(e == DEAL_ENTRY_IN) { vin += v; sin += v * p; }
      else if(e == DEAL_ENTRY_OUT || e == DEAL_ENTRY_OUT_BY || e == DEAL_ENTRY_INOUT)
      {
         vol_out += v; sout += v * p;
         reason = HistoryDealGetInteger(dk, DEAL_REASON);
         t_out_msc = HistoryDealGetInteger(dk, DEAL_TIME_MSC);
      }
   }
   if(vin > 0)     px_in = sin / vin;
   if(vol_out > 0) px_out = sout / vol_out;
   return (vol_out > 0 && px_out > 0);
}

void OnPositionClosed()
{
   double px_in = 0, px_out = 0, vout = 0, bnet = 0;
   long reason = -1, tmsc = 0;
   bool hist = HistFill(g_pos.pos_id, px_in, px_out, vout, bnet, reason, tmsc);
   if(!hist)
   {
      px_in = g_pos.open; px_out = (g_pos.dir > 0) ? g_tick.bid : g_tick.ask; vout = g_pos.vol; tmsc = g_tick.time_msc;
      LogEvent("WARN", "CLOSE_NO_HISTORY", "ticket=" + I((long)g_pos.ticket) + " sem negocio de saida no historico; usando o preco atual");
   }
   if(px_in <= 0) px_in = g_pos.open;
   double pts = g_pos.dir * (px_out - px_in) / g_point;
   double net = InpNetFromPoints ? (MoneyFromPts(pts, g_pos.vol) - 2.0 * InpFeePerSideMoney * g_pos.vol) : bnet;
   string why = g_pos.close_reason;
   if(why == "") why = DealReasonText(reason);

   g_day_net += net; g_day_trades++;
   g_ledger += net;
   if(g_ledger > g_ledger_peak) g_ledger_peak = g_ledger;
   if(net > 0) { g_day_wins++; g_consec = 0; }
   else
   {
      g_consec++;
      if(StringFind(why, "INVALIDACAO") == 0) g_day_fail++;
      if(InpMaxConsecLosses > 0 && g_consec >= InpMaxConsecLosses)
      {
         g_pause_until = TimeCurrent() + InpConsecPauseMin * 60;
         LogEvent("WARN", "CONSEC_PAUSE", I(g_consec) + " perdas seguidas | pausa ate " + TimeToString(g_pause_until, TIME_DATE | TIME_MINUTES));
         g_consec = 0;
      }
   }
   g_cool_until_msc = g_tick.time_msc + InpCooldownMs;
   LedgerSave();

   double hold = (double)(tmsc - g_pos.open_msc) / 1000.0;
   if(InpTelemetry)
      c_trades.Row(Core() + "," + I((long)g_pos.ticket) + "," + I(g_pos.dir) + "," + D(g_pos.vol, 2) + "," + TsMs(g_pos.open_msc) + "," + D(px_in, _Digits) + "," +
                   TsMs(tmsc) + "," + D(px_out, _Digits) + "," + D(pts, 1) + "," + D(net, 2) + "," + D(bnet, 2) + "," + D(hold, 0) + "," +
                   D(g_pos.peak_pts, 1) + "," + D(g_pos.trough_pts, 1) + "," + D(g_pos.peak_net, 2) + "," + D(g_pos.trough_net, 2) + "," + why + "," +
                   D(g_pos.score, 1) + "," + RegimeName(g_pos.regime) + "," + D(g_pos.width, 1) + "," + (g_pos.adopted ? "1" : "0") + "," +
                   D(g_day_net, 2) + "," + I(g_day_trades));
   LogEvent("INFO", "POSITION_CLOSED", "ticket=" + I((long)g_pos.ticket) + " motivo=" + why + " pts=" + D(pts, 1) + " liquido=" + D(net, 2) +
            " corretora=" + D(bnet, 2) + " dia=" + D(g_day_net, 2));
   PosClear();
   g_close_req = false;
   g_state = ST_READY;
}

void SyncPosition()
{
   ulong tk = 0;
   bool has = FindOwnPosition(tk);

   if(g_pos.on)
   {
      if(!has || tk != g_pos.ticket)
      {
         if(!PositionSelectByTicket(g_pos.ticket)) { OnPositionClosed(); }
      }
      else if(g_state == ST_PEND_CLOSE && g_tick.time_msc - g_pos.close_sent_msc >= 2000)
      {
         // fechamento nao confirmado em 2 s: a posicao continua aberta -> reenvia com o mesmo motivo
         string again = g_pos.close_reason;
         g_state = ST_IN_POS;
         LogEvent("ERROR", "CLOSE_UNCONFIRMED", "ticket=" + I((long)g_pos.ticket) + " motivo=" + again + " | reenviando");
         if(again != "") ExecClose(again);
      }
      if(g_pos.on) { PosUpdate(); return; }
      has = FindOwnPosition(tk);
   }

   if(has)
   {
      PosAdopt(tk, g_state != ST_PEND_OPEN);
      PosUpdate();
      return;
   }

   if(g_state == ST_PEND_OPEN && g_tick.time_msc > g_open_deadline_msc)
   {
      LogEvent("ERROR", "OPEN_UNCONFIRMED", "ordem " + I((long)g_open_order) + " sem posicao apos " + I(InpConfirmTimeoutMs) + " ms");
      g_order_cool_until = (long)TimeCurrent() + InpOrderFailCoolSec;
      g_state = ST_READY;
   }
}

//+------------------------------------------------------------------+
//| Exit Engine: saida rapida (independente do sinal)                |
//+------------------------------------------------------------------+
void ManageTick()
{
   if(!g_pos.on || g_state == ST_PEND_CLOSE) return;
   string why = "";
   int  mod  = ModOf(TimeCurrent());
   long hold = g_tick.time_msc - g_pos.open_msc;

   if(InpEodCloseEnable && mod >= g_eod_mod)                                      why = "FIM_DIA";
   else if(g_close_req)                                                           why = "FECHAR_PAINEL";
   else if(InpUseTradeLossCap && g_pos.cur_net <= -MathAbs(InpTradeLossCapMoney)) why = "EMERGENCIA_PERDA";
   else if(InpUseStopLoss && !InpSLServer && g_pos.cur_pts <= -InpSLPoints)       why = "SL_VIRTUAL";
   else if(InpUseDailyLoss && InpDailyLossClose && g_day_net + g_pos.cur_net <= -MathAbs(InpDailyLossMoney)) why = "LIMITE_DIARIO";
   else if(InpUseDailyGoal && g_day_net + g_pos.cur_net >= InpDailyGoalMoney)     why = "META_DIARIA";
   else if(InpUseTakeProfit && g_pos.cur_pts >= InpTPPoints)                      why = "TP";
   else if(InpRecoilEnable && g_pos.peak_pts >= InpRecoilArmPts && g_pos.cur_net > 0 &&
           (g_pos.peak_pts - g_pos.cur_pts) >= MathMax(InpRecoilPoints, InpRecoilPctPeak / 100.0 * g_pos.peak_pts)) why = "RECUO";
   else if(InpNoFollowEnable && hold >= InpNoFollowMs && g_pos.peak_pts < InpNoFollowMinPts) why = "SEM_CONTINUIDADE";
   else if(InpMaxHoldEnable && hold >= (long)InpMaxHoldSec * 1000)                why = "TEMPO_MAX";

   if(why == "LIMITE_DIARIO") g_loss_hit = true;
   if(why == "META_DIARIA")   g_goal_hit = true;
   if(why != "") ExecClose(why);
}

//+------------------------------------------------------------------+
//| Controller: bloqueios de entrada                                 |
//+------------------------------------------------------------------+
string EntryBlock(int &rej, bool &hard)
{
   rej = -1; hard = true;   // hard = bloqueio que invalida os ticks acumulados (sinal velho)
   string w = "";
   if(g_paused)                      { return "pausado no painel"; }
   if(!TradingAllowed(w))            { rej = REJ_TRADING; return w; }
   if(g_dd_block)                    { rej = REJ_DD; return "trava de drawdown (use RESET DD)"; }
   if(g_loss_hit || (InpUseDailyLoss && g_day_net <= -MathAbs(InpDailyLossMoney))) { rej = REJ_DAYLOSS; return "limite de perda diaria"; }
   if(g_goal_hit || (InpUseDailyGoal && g_day_net >= InpDailyGoalMoney)) { rej = REJ_DAYGOAL; return "meta diaria atingida"; }
   if(TimeCurrent() < g_pause_until) { rej = REJ_CONSEC; return "pausa por perdas seguidas ate " + TimeToString(g_pause_until, TIME_MINUTES); }
   int mod = ModOf(TimeCurrent());
   if(mod < g_first_mod || mod > g_last_mod || (InpEodCloseEnable && mod >= g_eod_mod)) { rej = REJ_WINDOW; return "fora do horario de entrada " + Hm(g_first_mod) + "-" + Hm(g_last_mod); }
   if(g_tick.time_msc < g_quiet_until_msc) { rej = REJ_ABNORMAL; return "feed anormal: aguardando estabilizar"; }
   hard = false;
   if(g_day_trades >= InpMaxTradesDay) { rej = REJ_MAXTRADES; return "limite de " + I(InpMaxTradesDay) + " operacoes no dia"; }
   if(g_trades_bar >= InpMaxTradesPerCandle) { rej = REJ_MAXTRADES; return "limite de entradas na vela M1"; }
   if(g_tick.time_msc < g_cool_until_msc) { rej = REJ_COOLDOWN; return "pausa entre operacoes"; }
   if((long)TimeCurrent() < g_order_cool_until) { rej = REJ_ORDER; return "pausa apos falha de ordem"; }
   if(g_spread > InpMaxSpreadPts)    { rej = REJ_SPREAD; return "spread " + D(g_spread, 0) + " > " + I(InpMaxSpreadPts); }
   if(g_spread_ema > 0 && g_spread > InpSpreadSpikeMult * g_spread_ema && g_spread > g_tick_size / g_point) { rej = REJ_ABNORMAL; return "pico de spread"; }
   if(ExternalPositionNetting())     { rej = REJ_EXTPOS; return "posicao de outro EA/manual no simbolo (conta netting)"; }
   return "";
}

//+------------------------------------------------------------------+
//| Signal Intelligence + Entry Engine (por tick)                    |
//| Campos de SDec reaproveitados: upper=impulso pts, lower=recuo %, |
//| vwap=direcao da tendencia, width=limiar pts, excess=eficiencia,  |
//| s_break=impulso, s_struct=tendencia, s_eff=eficiencia,           |
//| s_micro=agressao, s_vol=aceleracao, vol_ratio=ER da tendencia,   |
//| er_sess=aceleracao (pts/s).                                      |
//+------------------------------------------------------------------+
void DecLog(SDec &d, const SMicro &m, const string action, const string reason, const int rej)
{
   d.action = action; d.reason = reason;
   if(action == "SKIP")
   {
      Reject(rej);
      // nao repete a mesma rejeicao a cada tick
      if(reason == g_last_dec_reason && g_tick.time_msc - g_last_dec_msc < 1000) { g_dec = d; return; }
      g_last_dec_reason = reason; g_last_dec_msc = g_tick.time_msc;
   }
   g_dec = d;
   LogDecision(d, m);
}

void SignalStep()
{
   // janela deslizante: indice do tick mais antigo dentro da janela do impulso (custo amortizado O(1))
   if(g_tw < 0) g_tw = g_th;
   long now = g_tick.time_msc;
   while(g_tw != g_th && now - g_tb[g_tw].msc > InpFastMs) g_tw = (g_tw + 1) % TBUF;

   int rej = -1; bool hard = false;
   string blk = EntryBlock(rej, hard);
   if(blk != "")
   {
      if(hard) g_floor_msc = now;   // ticks de pausa/bloqueio nao formam sinal ao retomar
      return;
   }
   if(g_tb[g_tw].msc < g_floor_msc) return;

   double mid_now = (g_tick.bid + g_tick.ask) * 0.5;
   double mid_old = (g_tb[g_tw].bid + g_tb[g_tw].ask) * 0.5;
   double gate = MathAbs(mid_now - mid_old) / g_point;
   if(gate < InpImpulsePts * 0.6) return;   // porta barata: sem deslocamento, nem calcula

   // extremos da janela do impulso
   double hi = mid_now, lo = mid_now;
   int n = 0;
   for(int k = g_th; ; k = (k - 1 + TBUF) % TBUF)
   {
      if(now - g_tb[k].msc > InpFastMs || g_tb[k].msc < g_floor_msc) break;
      double md = (g_tb[k].bid + g_tb[k].ask) * 0.5;
      if(md > hi) hi = md;
      if(md < lo) lo = md;
      n++;
      if(k == g_tw || n >= g_tn) break;
   }
   double up = (mid_now - lo) / g_point, dn = (hi - mid_now) / g_point;
   int dir = 0;
   if(up >= InpImpulsePts && dn <= up * InpMaxPullbackPct / 100.0) dir = 1;
   else if(dn >= InpImpulsePts && up <= dn * InpMaxPullbackPct / 100.0) dir = -1;
   if(dir == 0 || n < InpMinTicks) return;

   double mv = (dir > 0) ? up : dn, pb = (dir > 0) ? dn : up;
   SMicro m;
   MicroCalc(m);
   if(GetTickCount64() - g_trend_t >= 500 || MQLInfoInteger(MQL_TESTER)) { g_trend_t = GetTickCount64(); TrendUpdate(); }

   SDec d;
   d.mod = ModOf(TimeCurrent()); d.dir = dir; d.px = (dir > 0) ? g_tick.ask : g_tick.bid;
   d.upper = mv; d.lower = (mv > 0) ? pb / mv * 100.0 : 0; d.vwap = g_trend_dir; d.width = InpImpulsePts; d.excess = m.er_f;
   d.vol_ratio = g_trend_er; d.er_sess = m.accel; d.pen = 0; d.thr = InpMinScore;
   bool ct = (g_trend_dir != 0 && dir == -g_trend_dir);
   d.regime = (g_trend_dir == 0) ? RG_RANGE : RG_TREND;
   d.s_break  = 15.0 + 15.0 * Clamp(mv / InpImpulsePts - 1.0, 0, 1);                  // tamanho do impulso (15-30)
   d.s_eff    = 25.0 * Clamp(m.er_f / 0.8, 0, 1);                                     // limpeza do movimento (0-25)
   d.s_micro  = m.tape ? 25.0 * Clamp(dir * m.imb / 0.4, 0, 1) : 12.5;                // agressao a favor (0-25); sem fita = neutro
   d.s_vol    = (dir * m.accel > 0) ? 10.0 : 0.0;                                     // acelerando a favor (0-10)
   d.s_struct = (g_trend_dir == 0) ? 5.0 : (ct ? 0.0 : 10.0);                         // tendencia M1 (0-10)
   d.score = Clamp(d.s_break + d.s_eff + d.s_micro + d.s_vol + d.s_struct, 0, 100);
   d.action = ""; d.reason = "";

   if((dir > 0 && !InpAllowBuy) || (dir < 0 && !InpAllowSell)) { DecLog(d, m, "SKIP", RejName(REJ_DIR), REJ_DIR); return; }
   if(mv > InpMaxImpulsePts)                                   { DecLog(d, m, "SKIP", RejName(REJ_STRETCH), REJ_STRETCH); return; }
   if(m.er_f < InpMinER)                                       { DecLog(d, m, "SKIP", "impulso_sujo", REJ_MICRO); return; }
   if(ct && mv < InpImpulsePts * InpCTImpulseMult)             { DecLog(d, m, "SKIP", "contra_tendencia_fraco", REJ_VWAP); return; }
   if(d.score < d.thr)                                         { DecLog(d, m, "SKIP", RejName(REJ_SCORE), REJ_SCORE); return; }

   double stop_pts = InpUseStopLoss ? InpSLPoints : (InpUseTradeLossCap && g_mpp > 0 ? InpTradeLossCapMoney / g_mpp : 200.0);
   double vol = CalcLots(stop_pts);
   if(vol <= 0)                       { DecLog(d, m, "SKIP", RejName(REJ_VOLUME), REJ_VOLUME); return; }
   if(!MarginOK(dir, vol, d.px))      { DecLog(d, m, "SKIP", RejName(REJ_MARGIN), REJ_MARGIN); return; }

   DecLog(d, m, "ENTER", ct ? "ok_contra_tendencia" : "ok", -1);
   g_state = ST_PEND_OPEN;
   if(ExecOpen(dir, vol)) { g_trades_bar++; g_cool_until_msc = now + InpCooldownMs; }
   else g_state = ST_READY;
}

//+------------------------------------------------------------------+
//| Dia                                                              |
//+------------------------------------------------------------------+
void DayStatsRebuild()
{
   g_day_net = 0; g_day_trades = 0; g_day_wins = 0;
   if(!HistorySelect(g_today, TimeCurrent() + 60)) return;
   long   ids[];
   double pin[], vin[];
   int    dirs[];
   int n = HistoryDealsTotal(), k = 0;
   for(int i = 0; i < n; i++)
   {
      ulong dk = HistoryDealGetTicket(i);
      if(dk == 0) continue;
      if(HistoryDealGetString(dk, DEAL_SYMBOL) != _Symbol) continue;
      if(HistoryDealGetInteger(dk, DEAL_MAGIC) != InpMagic) continue;
      long   e = HistoryDealGetInteger(dk, DEAL_ENTRY);
      long   pid = HistoryDealGetInteger(dk, DEAL_POSITION_ID);
      double v = HistoryDealGetDouble(dk, DEAL_VOLUME), p = HistoryDealGetDouble(dk, DEAL_PRICE);
      if(e == DEAL_ENTRY_IN)
      {
         k++;
         ArrayResize(ids, k); ArrayResize(pin, k); ArrayResize(vin, k); ArrayResize(dirs, k);
         ids[k - 1] = pid; pin[k - 1] = p; vin[k - 1] = v;
         dirs[k - 1] = (HistoryDealGetInteger(dk, DEAL_TYPE) == DEAL_TYPE_BUY) ? 1 : -1;
      }
      else if(e == DEAL_ENTRY_OUT || e == DEAL_ENTRY_OUT_BY)
      {
         double net = HistoryDealGetDouble(dk, DEAL_PROFIT) + HistoryDealGetDouble(dk, DEAL_SWAP) +
                      HistoryDealGetDouble(dk, DEAL_COMMISSION) + HistoryDealGetDouble(dk, DEAL_FEE);
         if(InpNetFromPoints)
         {
            for(int j = k - 1; j >= 0; j--)
               if(ids[j] == pid)
               {
                  net = MoneyFromPts(dirs[j] * (p - pin[j]) / g_point, v) - 2.0 * InpFeePerSideMoney * v;
                  break;
               }
         }
         g_day_net += net; g_day_trades++;
         if(net > 0) g_day_wins++;
      }
   }
}

void DayRoll(const bool first)
{
   if(!first) { LogSummary(); TelFlush(); }
   g_today = DayOf(TimeCurrent());
   ArrayInitialize(g_rej, 0);
   g_goal_hit = false; g_loss_hit = false;
   DayStatsRebuild();
   LogEvent("INFO", "NEW_DAY", TimeToString(g_today, TIME_DATE) + " dia_liquido=" + D(g_day_net, 2) + " operacoes=" + I(g_day_trades));
}

//+------------------------------------------------------------------+
//| Painel                                                           |
//+------------------------------------------------------------------+
bool PanelOn() { return (InpShowPanel && (!MQLInfoInteger(MQL_TESTER) || MQLInfoInteger(MQL_VISUAL_MODE))); }

void UiLabel(const string n, const int x, const int y, const string t, const color c, const int fs = 9)
{
   string nm = PFX + n;
   if(ObjectFind(0, nm) < 0)
   {
      ObjectCreate(0, nm, OBJ_LABEL, 0, 0, 0);
      ObjectSetInteger(0, nm, OBJPROP_CORNER, CORNER_LEFT_UPPER);
      ObjectSetInteger(0, nm, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, nm, OBJPROP_HIDDEN, true);
      ObjectSetString(0, nm, OBJPROP_FONT, "Consolas");
   }
   ObjectSetInteger(0, nm, OBJPROP_XDISTANCE, InpPanelX + x);
   ObjectSetInteger(0, nm, OBJPROP_YDISTANCE, InpPanelY + y);
   ObjectSetInteger(0, nm, OBJPROP_FONTSIZE, fs);
   ObjectSetInteger(0, nm, OBJPROP_COLOR, c);
   ObjectSetString(0, nm, OBJPROP_TEXT, t);
}

void UiButton(const string n, const int x, const int y, const int w, const string t, const color c)
{
   string nm = PFX + n;
   if(ObjectFind(0, nm) < 0)
   {
      ObjectCreate(0, nm, OBJ_BUTTON, 0, 0, 0);
      ObjectSetInteger(0, nm, OBJPROP_CORNER, CORNER_LEFT_UPPER);
      ObjectSetInteger(0, nm, OBJPROP_FONTSIZE, 8);
      ObjectSetString(0, nm, OBJPROP_FONT, "Consolas");
      ObjectSetInteger(0, nm, OBJPROP_BGCOLOR, C'18,24,38');
      ObjectSetInteger(0, nm, OBJPROP_BORDER_COLOR, c);
      ObjectSetInteger(0, nm, OBJPROP_HIDDEN, true);
   }
   ObjectSetInteger(0, nm, OBJPROP_XDISTANCE, InpPanelX + x);
   ObjectSetInteger(0, nm, OBJPROP_YDISTANCE, InpPanelY + y);
   ObjectSetInteger(0, nm, OBJPROP_XSIZE, w);
   ObjectSetInteger(0, nm, OBJPROP_YSIZE, 20);
   ObjectSetInteger(0, nm, OBJPROP_COLOR, c);
   ObjectSetString(0, nm, OBJPROP_TEXT, t);
   ObjectSetInteger(0, nm, OBJPROP_STATE, false);
}

void PanelUpdate()
{
   if(!PanelOn()) return;
   color cT = C'230,236,245', cD = C'130,145,170', cG = C'0,220,130', cR = C'255,80,90', cA = C'255,190,60', cC = C'0,200,255';
   string nm = PFX + "BG";
   if(ObjectFind(0, nm) < 0)
   {
      ObjectCreate(0, nm, OBJ_RECTANGLE_LABEL, 0, 0, 0);
      ObjectSetInteger(0, nm, OBJPROP_CORNER, CORNER_LEFT_UPPER);
      ObjectSetInteger(0, nm, OBJPROP_BGCOLOR, C'10,14,24');
      ObjectSetInteger(0, nm, OBJPROP_BORDER_TYPE, BORDER_FLAT);
      ObjectSetInteger(0, nm, OBJPROP_COLOR, cC);
      ObjectSetInteger(0, nm, OBJPROP_HIDDEN, true);
   }
   ObjectSetInteger(0, nm, OBJPROP_XDISTANCE, InpPanelX);
   ObjectSetInteger(0, nm, OBJPROP_YDISTANCE, InpPanelY);
   ObjectSetInteger(0, nm, OBJPROP_XSIZE, 400);
   ObjectSetInteger(0, nm, OBJPROP_YSIZE, 226);

   SMicro m;
   MicroCalc(m);
   int rj = -1; bool hard = false;
   string blk = g_pos.on ? "" : EntryBlock(rj, hard);
   color cs = (g_state == ST_IN_POS) ? cC : (blk != "" ? cA : cG);
   UiLabel("T", 10, 8, EA_NAME + "  v" + EA_VERSION, cC, 11);
   UiLabel("S", 270, 10, g_paused ? "PAUSADO" : StateName(blk != "" && !g_pos.on ? ST_BLOCKED : g_state), cs, 10);
   UiLabel("L1", 10, 34, "MOTIVO   " + (blk == "" ? (g_pos.on ? "gerenciando posicao" : "aguardando impulso de " + D(InpImpulsePts, 0) + " pts") : StringSubstr(blk, 0, 44)), blk == "" ? cD : cA);
   UiLabel("L2", 10, 52, "TICKS    " + D(m.disp_f, 0) + " pts em " + I(InpFastMs) + " ms   ef " + D(m.er_f, 2) + "   agr " + D(m.imb, 2) + (m.tape ? " (fita)" : " (regra)"), cT);
   UiLabel("L3", 10, 70, "TEND M1  " + (g_trend_dir > 0 ? "ALTA" : (g_trend_dir < 0 ? "QUEDA" : "SEM")) + "  ef " + D(g_trend_er, 2) + "   SPREAD " + D(g_spread, 0) + " / " + I(InpMaxSpreadPts), g_spread > InpMaxSpreadPts ? cR : cT);
   UiLabel("L4", 10, 88, "ULT.NOTA " + D(g_dec.score, 0) + " / " + D(g_dec.thr, 0) + "  " + g_dec.action + " " + StringSubstr(g_dec.reason, 0, 26), cD);
   if(g_pos.on)
   {
      UiLabel("L5", 10, 110, (g_pos.dir > 0 ? "COMPRA " : "VENDA ") + D(g_pos.vol, 0) + " @ " + D(g_pos.open, _Digits) + "   P/L " + D(g_pos.cur_net, 2) + " (" + D(g_pos.cur_pts, 0) + " pts)", g_pos.cur_net >= 0 ? cG : cR, 10);
      UiLabel("L6", 10, 130, "PICO " + D(g_pos.peak_pts, 0) + "  PIOR " + D(g_pos.trough_pts, 0) + "  " + D((double)(g_tick.time_msc - g_pos.open_msc) / 1000.0, 1) + " s de " + I(InpMaxHoldSec), cD);
   }
   else
   {
      UiLabel("L5", 10, 110, "SEM POSICAO", cD, 10);
      UiLabel("L6", 10, 130, "TP " + (InpUseTakeProfit ? D(InpTPPoints, 0) : "OFF") + "  RECUO " + (InpRecoilEnable ? D(InpRecoilArmPts, 0) + "/" + D(InpRecoilPoints, 0) : "OFF") + "  CORTE " + (InpNoFollowEnable ? I(InpNoFollowMs) + "ms" : "OFF") +
              "  SL " + (InpUseStopLoss ? D(InpSLPoints, 0) : "OFF") + "  EMERG " + (InpUseTradeLossCap ? D(-InpTradeLossCapMoney, 0) : "OFF"), cD);
   }
   double dpl = g_day_net + Floating();
   UiLabel("L7", 10, 150, "DIA      " + D(dpl, 2) + "   ops " + I(g_day_trades) + " (" + I(g_day_wins) + " ganhos)   limite " + (InpUseDailyLoss ? D(-InpDailyLossMoney, 0) : "OFF"), dpl >= 0 ? cG : cR);
   double eqp = g_base_balance + g_ledger_peak;
   double dd = (eqp > 0) ? (g_ledger_peak - (g_ledger + Floating())) / eqp * 100.0 : 0;
   UiLabel("L8", 10, 168, "ACUM     " + D(g_ledger, 2) + "   DD " + D(dd, 2) + "% / " + (InpUseEquityDDGuard ? D(InpEquityDDPct, 1) + "%" : "OFF") + (g_dd_block ? "  TRAVADO" : ""), g_dd_block ? cR : cD);
   UiButton("B_PAUSE", 10, 194, 110, g_paused ? "RETOMAR" : "PAUSAR", cA);
   UiButton("B_CLOSE", 128, 194, 120, "FECHAR POSICAO", cR);
   UiButton("B_DD", 256, 194, 130, "RESET DD", cC);
   ChartRedraw(0);
}

void PanelDelete() { ObjectsDeleteAll(0, PFX); }

//+------------------------------------------------------------------+
//| Init / Deinit                                                    |
//+------------------------------------------------------------------+
bool ValidateInputs(string &err)
{
   err = "";
   if(InpImpulsePts <= 0)                             err = "Impulso minimo deve ser > 0";
   else if(InpFastMs <= 0 || InpSlowMs < InpFastMs)   err = "Janelas de ticks invalidas";
   else if(InpMinScore < 0 || InpMinScore > 100)      err = "Pontuacao minima deve estar entre 0 e 100";
   else if(InpMaxImpulsePts < InpImpulsePts)          err = "Teto do impulso deve ser >= impulso minimo";
   else if(InpLots <= 0 || InpMaxLots <= 0)           err = "Contratos invalidos";
   else if(InpUseTradeLossCap && InpTradeLossCapMoney <= 0) err = "Limite de perda por operacao deve ser > 0";
   else if(InpUseDailyLoss && InpDailyLossMoney <= 0) err = "Limite de perda diaria deve ser > 0";
   else if(InpUseStopLoss && InpSLPoints <= 0)        err = "Stop Loss ligado exige distancia > 0";
   else if(InpUseTakeProfit && InpTPPoints <= 0)      err = "Alvo ligado exige distancia > 0";
   else if(InpMaxHoldEnable && InpMaxHoldSec <= 0)    err = "Tempo maximo deve ser > 0";
   else if(InpCTImpulseMult < 1.0)                    err = "Multiplicador contra-tendencia deve ser >= 1";
   else if(g_first_mod >= g_last_mod)                 err = "Horario de entrada invalido";
   return (err == "");
}

void LogInit()
{
   LogEvent("INFO", "INIT", EA_NAME + " v" + EA_VERSION + " | " + _Symbol + " | conta " + I(AccountInfoInteger(ACCOUNT_LOGIN)) + " " + AccountInfoString(ACCOUNT_SERVER) +
            " | " + (g_netting ? "NETTING" : "HEDGING") + " | tester=" + I(MQLInfoInteger(MQL_TESTER)));
   LogEvent("INFO", "SYMBOL", "ponto=" + D(g_point, 8) + " tick=" + D(g_tick_size, 8) + " moeda_por_ponto=" + D(g_mpp, 4) + " vol_min=" + D(g_vol_min, 2) + " passo=" + D(g_vol_step, 2) +
            " stops_level=" + I(SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL)) + " filling=" + I(SymbolInfoInteger(_Symbol, SYMBOL_FILLING_MODE)));
   LogEvent("INFO", "PARAMS_03_SINAL", "buy=" + I(InpAllowBuy) + " sell=" + I(InpAllowSell) + " impulso=" + D(InpImpulsePts, 0) + " janelas_ms=" + I(InpFastMs) + "/" + I(InpSlowMs) +
            " ticks_min=" + I(InpMinTicks) + " recuo%=" + D(InpMaxPullbackPct, 0) + " ef_min=" + D(InpMinER, 2) + " nota_min=" + D(InpMinScore, 0) + " teto=" + D(InpMaxImpulsePts, 0));
   LogEvent("INFO", "PARAMS_04_FILTROS", "spread_max=" + I(InpMaxSpreadPts) + " tendencia=" + I(InpTrendEnable) + " " + I(InpTrendBars) + "/" + D(InpTrendMinER, 2) + " ct_x=" + D(InpCTImpulseMult, 2));
   LogEvent("INFO", "PARAMS_05_06", "entradas=" + Hm(g_first_mod) + "-" + Hm(g_last_mod) + " fim_dia=" + (InpEodCloseEnable ? Hm(g_eod_mod) : "OFF") + " cooldown_ms=" + I(InpCooldownMs) + " max_vela=" + I(InpMaxTradesPerCandle));
   LogEvent("INFO", "PARAMS_07_RISCO", "contratos=" + D(InpLots, 2) + " modo=" + I(InpLotMode) + " emerg=" + (InpUseTradeLossCap ? D(InpTradeLossCapMoney, 2) : "OFF") +
            " dd=" + (InpUseEquityDDGuard ? D(InpEquityDDPct, 1) + "%" : "OFF") + " taxa_lado=" + D(InpFeePerSideMoney, 2));
   LogEvent("INFO", "PARAMS_08_STOP", "usar=" + I(InpUseStopLoss) + " pts=" + D(InpSLPoints, 0) + " servidor=" + I(InpSLServer) +
            (InpUseStopLoss ? "" : " | SEM STOP de preco: emergencia, corte por tempo e limite diario sao executados pelo EA (falham sem terminal/VPS e em gap)"));
   LogEvent("INFO", "PARAMS_09_10", "tp=" + (InpUseTakeProfit ? D(InpTPPoints, 0) : "OFF") + " recuo=" + I(InpRecoilEnable) + " " + D(InpRecoilArmPts, 0) + "/" + D(InpRecoilPoints, 0) + "/" + D(InpRecoilPctPeak, 0) +
            "% corte=" + I(InpNoFollowEnable) + " " + I(InpNoFollowMs) + "ms/" + D(InpNoFollowMinPts, 0) + " tempo_max=" + I(InpMaxHoldEnable) + " " + I(InpMaxHoldSec) + "s");
   LogEvent("INFO", "PARAMS_11_LIMITES", "perda_dia=" + (InpUseDailyLoss ? D(InpDailyLossMoney, 2) : "OFF") + " max_ops=" + I(InpMaxTradesDay) + " liquido_por_pontos=" + I(InpNetFromPoints));
}

int OnInit()
{
   g_point = (InpPointUnit > 0) ? InpPointUnit : SymbolInfoDouble(_Symbol, SYMBOL_POINT);
   g_tick_size = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   double tv = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE);
   if(g_point <= 0 || g_tick_size <= 0 || tv <= 0) { Print(EA_NAME, ": especificacao do simbolo invalida"); return INIT_FAILED; }
   g_mpp = tv / g_tick_size * g_point;
   g_vol_min = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
   g_vol_max = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
   g_vol_step = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
   g_netting = ((ENUM_ACCOUNT_MARGIN_MODE)AccountInfoInteger(ACCOUNT_MARGIN_MODE) != ACCOUNT_MARGIN_MODE_RETAIL_HEDGING);
   g_first_mod = InpFirstEntryHour * 60 + InpFirstEntryMin;
   g_last_mod  = InpLastEntryHour * 60 + InpLastEntryMin;
   g_eod_mod   = InpEodHour * 60 + InpEodMin;

   string err;
   if(!ValidateInputs(err)) { Print(EA_NAME, ": parametro invalido - ", err); return INIT_PARAMETERS_INCORRECT; }

   m_trade.SetExpertMagicNumber(InpMagic);
   m_trade.SetDeviationInPoints(InpDeviationPts);
   m_trade.SetTypeFillingBySymbol(_Symbol);
   m_trade.SetMarginMode();
   m_trade.SetAsyncMode(false);
   m_trade.LogLevel(LOG_LEVEL_ERRORS);

   ZeroMemory(g_tick);
   SymbolInfoTick(_Symbol, g_tick);
   g_th = -1; g_tn = 0; g_tw = -1; g_seq = 0; g_tick_count = 0; g_tick_bad = 0;
   g_spread = 0; g_spread_ema = 0; g_quiet_until_msc = 0; g_floor_msc = 0; g_cool_until_msc = 0;
   g_paused = false; g_close_req = false; g_consec = 0; g_pause_until = 0; g_order_cool_until = 0; g_trades_bar = 0;
   ArrayInitialize(g_rej, 0);
   PosClear();
   g_dec.action = "NONE"; g_dec.reason = ""; g_dec.score = 0; g_dec.thr = InpMinScore; g_dec.dir = 0; g_dec.regime = RG_UNKNOWN;
   g_dec.upper = 0; g_dec.lower = 0; g_dec.vwap = 0; g_dec.width = 0; g_dec.mod = 0; g_dec.px = 0; g_dec.excess = 0;
   g_dec.s_break = 0; g_dec.s_struct = 0; g_dec.s_eff = 0; g_dec.s_micro = 0; g_dec.s_vol = 0; g_dec.pen = 0; g_dec.vol_ratio = 0; g_dec.er_sess = 0;

   TelOpen();
   LedgerLoad();
   LogInit();
   g_state = ST_READY;
   DayRoll(true);
   g_bar_time = iTime(_Symbol, PERIOD_M1, 0);

   ulong tk = 0;
   if(FindOwnPosition(tk)) { PosAdopt(tk, true); PosUpdate(); }

   if(MQLInfoInteger(MQL_TESTER)) EventSetTimer(60); else EventSetTimer(1);
   PanelUpdate();
   TelFlush();
   return INIT_SUCCEEDED;
}

void OnDeinit(const int reason)
{
   EventKillTimer();
   LogSummary();
   LogEvent("INFO", "DEINIT", "motivo=" + I(reason) + " posicao_aberta=" + (g_pos.on ? "1" : "0") + " acumulado=" + D(g_ledger, 2));
   LedgerSave();
   c_events.Close(); c_dec.Close(); c_trades.Close(); c_summary.Close();
   PanelDelete();
}

//+------------------------------------------------------------------+
//| OnTick: dados -> estado -> protecoes -> gerenciamento -> sinal   |
//+------------------------------------------------------------------+
void OnTick()
{
   MqlTick t;
   if(!SymbolInfoTick(_Symbol, t)) return;
   if(t.bid <= 0 || t.ask <= 0 || t.ask < t.bid) { g_tick_bad++; return; }   // B3: cotacao cruzada/vazia e ignorada

   long prev_msc = g_tick.time_msc;
   g_tick = t;
   g_tick_count++;
   TkPush(t);
   g_spread = (t.ask - t.bid) / g_point;
   g_spread_ema = (g_spread_ema <= 0) ? g_spread : (0.98 * g_spread_ema + 0.02 * g_spread);

   if(prev_msc > 0 && DayOf((datetime)(prev_msc / 1000)) == DayOf((datetime)(t.time_msc / 1000)) && (t.time_msc - prev_msc) > (long)InpMaxTickGapSec * 1000)
   {
      g_quiet_until_msc = t.time_msc + (long)InpAfterGapQuietSec * 1000;
      LogEvent("WARN", "TICK_GAP", "buraco de " + D((double)(t.time_msc - prev_msc) / 1000.0, 1) + " s | sem novas entradas por " + I(InpAfterGapQuietSec) + " s");
   }

   if(DayOf(TimeCurrent()) != g_today) DayRoll(false);
   datetime bt = iTime(_Symbol, PERIOD_M1, 0);
   if(bt != g_bar_time) { g_bar_time = bt; g_trades_bar = 0; }

   SyncPosition();          // reconcilia com a corretora
   DDCheck();
   ManageTick();            // saidas por tick (nao dependem do sinal)

   if(g_state == ST_READY && !g_pos.on) SignalStep();
   else if(g_tw >= 0) { while(g_tw != g_th && t.time_msc - g_tb[g_tw].msc > InpFastMs) g_tw = (g_tw + 1) % TBUF; }

   if(InpTelemetry && TimeCurrent() - g_last_flush >= InpFlushSec) { g_last_flush = TimeCurrent(); TelFlush(); }
   if(PanelOn() && GetTickCount64() - g_last_panel >= 500) { g_last_panel = GetTickCount64(); PanelUpdate(); }
}

void OnTimer()
{
   if(MQLInfoInteger(MQL_TESTER)) return;
   if(g_tick.time_msc > 0) SyncPosition();
   TelFlush();
   PanelUpdate();
}

void OnTradeTransaction(const MqlTradeTransaction &trans, const MqlTradeRequest &request, const MqlTradeResult &result)
{
   if(trans.symbol != _Symbol) return;
   if(trans.type == TRADE_TRANSACTION_DEAL_ADD && g_tick.time_msc > 0) SyncPosition();
}

void OnChartEvent(const int id, const long &lparam, const double &dparam, const string &sparam)
{
   if(id != CHARTEVENT_OBJECT_CLICK) return;
   if(sparam == PFX + "B_PAUSE")      { g_paused = !g_paused; LogEvent("INFO", "PANEL_PAUSE", g_paused ? "pausado" : "retomado"); }
   else if(sparam == PFX + "B_CLOSE") { if(g_pos.on) { g_close_req = true; LogEvent("WARN", "PANEL_CLOSE", "fechamento pedido no painel"); } }
   else if(sparam == PFX + "B_DD")    { DDReset("reset manual pelo painel"); }
   PanelUpdate();
}
//+------------------------------------------------------------------+
