//+------------------------------------------------------------------+
//|                                                  Meridian_B3.mq5 |
//|   MERIDIAN B3 - Noise-Band Intraday Momentum Engine              |
//|   LZ Trading                                                     |
//+------------------------------------------------------------------+
//  TESE (hipotese, nao fato): o preco que sai da "faixa de ruido" do
//  horario (deslocamento medio desde a abertura naquele minuto, nos
//  ultimos N pregoes) tende a continuar no mesmo sentido ate o fim do
//  pregao. Entra a favor do rompimento, sai quando o preco volta para
//  dentro da faixa ou cruza o VWAP, e zera no fim do dia.
//  Sem martingale, sem grade, sem aumento de lote apos perda.
//  Sinal em candle M1 FECHADO; execucao e protecoes por tick.
//  Dependencia unica: <Trade\Trade.mqh> (biblioteca padrao do MT5).
//+------------------------------------------------------------------+
#property copyright   "LZ Trading - MERIDIAN B3"
#property version     "1.00"
#property description "MERIDIAN B3 v1.00 - momentum intradiario fora da faixa de ruido do horario."
#property description "Sinal em M1 fechado, execucao por tick, saida por invalidacao (faixa/VWAP), fim de dia 17:30."
#property description "Sem martingale/grade/recuperacao. Stop Loss implementado e DESLIGADO por padrao."
#property description "Hipotese NAO validada em backtest. Nao ha garantia de lucro."

#include <Trade\Trade.mqh>

#define EA_NAME     "MERIDIAN B3"
#define EA_VERSION  "1.00"
#define TBUF        8192
#define MOD_MAX     1440
#define PFX         "MRD_"

//+------------------------------------------------------------------+
//| Enums                                                            |
//+------------------------------------------------------------------+
enum ENUM_MRD_STATE
{
   ST_INIT = 0,      // iniciando
   ST_READY,         // pronto, procurando rompimento
   ST_PEND_OPEN,     // ordem de entrada enviada, aguardando confirmacao
   ST_IN_POS,        // posicionado
   ST_PEND_CLOSE,    // fechamento enviado, aguardando confirmacao
   ST_BLOCKED        // bloqueado (motivo em g_block)
};

enum ENUM_MRD_REGIME
{
   RG_UNKNOWN = 0,   // sem dados
   RG_RANGE,         // lateral (dentro da faixa / pouca eficiencia)
   RG_TREND,         // direcional
   RG_HIGHVOL,       // amplitude do dia muito acima do normal
   RG_LOWVOL         // amplitude do dia muito abaixo do normal
};

enum ENUM_LOT_MODE
{
   LOT_FIXED    = 0, // Contratos fixos
   LOT_RISK_PCT = 1  // Por risco: % do saldo ate a invalidacao
};

enum ENUM_REJ
{
   REJ_SCORE = 0, REJ_SPREAD, REJ_WINDOW, REJ_MAXTRADES, REJ_DAYLOSS, REJ_DAYGOAL, REJ_CONSEC, REJ_DD,
   REJ_PROFILE, REJ_MICRO, REJ_DIR, REJ_COOLDOWN, REJ_MARGIN, REJ_TRADING, REJ_STRETCH, REJ_ABNORMAL,
   REJ_VWAP, REJ_BACKIN, REJ_EXTPOS, REJ_VOLUME, REJ_ORDER, REJ_N
};

//+------------------------------------------------------------------+
//| Inputs                                                           |
//+------------------------------------------------------------------+
input group "====== 01 | IDENTIFICACAO ======"
input long     InpMagic               = 4101;        // Magic number (identifica as ordens deste EA)
input string   InpComment             = "MRD";       // Comentario das ordens

input group "====== 02 | SIMBOLO E TIMEFRAME ======"
input double   InpPointUnit           = 0.0;         // Tamanho de 1 ponto em preco (0 = SYMBOL_POINT; WIN = 1)
input int      InpProfileDays         = 14;          // Pregoes usados na faixa de ruido (dias)
input int      InpMinProfileDays      = 5;           // Minimo de pregoes validos para operar (dias)
input int      InpMinBarsDay          = 200;         // Minimo de candles M1 para um pregao contar (barras)

input group "====== 03 | ESTRATEGIA / SINAL ======"
input bool     InpAllowBuy            = true;        // Permitir COMPRA
input bool     InpAllowSell           = true;        // Permitir VENDA
input double   InpBandMult            = 1.00;        // Multiplicador da faixa de ruido (1.0 = media do horario)
input bool     InpGapAware            = true;        // Faixa considera o fechamento anterior (gap de abertura)
input int      InpEntryGridMin        = 5;           // Avalia entrada a cada N minutos (candle M1 fechado)
input bool     InpRequireVwapSide     = true;        // Exige preco do lado certo do VWAP
input double   InpMinScore            = 50.0;        // Pontuacao minima da oportunidade (0-100)
input double   InpExcessFull          = 0.25;        // Excesso (em larguras de ruido) que da nota maxima de rompimento
input double   InpExcessMax           = 1.50;        // Excesso acima disso = esticado, nao persegue (larguras de ruido)
input bool     InpMicroConfirm        = true;        // Aguardar o microfluxo parar de ir contra antes de enviar
input int      InpMicroWaitSec        = 20;          // Espera maxima pelo microfluxo (segundos)
input int      InpFastMs              = 2000;        // Janela rapida de ticks (ms)
input int      InpSlowMs              = 15000;       // Janela lenta de ticks (ms)

input group "====== 04 | FILTROS / REGIME ======"
input int      InpMaxSpreadPts        = 15;          // Spread maximo para entrar (pontos)
input double   InpSpreadSpikeMult     = 3.0;         // Bloqueia se spread > N x a media recente
input int      InpMaxTickGapSec       = 20;          // Buraco de ticks acima disso = feed anormal (segundos)
input int      InpAfterGapQuietSec    = 15;          // Espera apos feed anormal/reconexao (segundos)
input bool     InpRegimeAdaptive      = true;        // Ajustar a pontuacao minima pelo regime
input double   InpVolRatioLow         = 0.60;        // Amplitude do dia / normal abaixo disso = BAIXA VOL
input double   InpVolRatioHigh        = 1.80;        // Amplitude do dia / normal acima disso = ALTA VOL
input double   InpTrendER             = 0.18;        // Eficiencia do pregao a partir da qual e DIRECIONAL (0-1)
input double   InpAdjTrend            = -5.0;        // Ajuste da nota minima em regime DIRECIONAL (pontos de nota)
input double   InpAdjRange            = 8.0;         // Ajuste em regime LATERAL (pontos de nota)
input double   InpAdjHighVol          = 5.0;         // Ajuste em ALTA VOL (pontos de nota)
input double   InpAdjLowVol           = 10.0;        // Ajuste em BAIXA VOL (pontos de nota)

input group "====== 05 | HORARIOS E SESSOES (hora do servidor) ======"
input int      InpSessOpenHour        = 9;           // Abertura do pregao: hora
input int      InpSessOpenMin         = 0;           // Abertura do pregao: minuto
input int      InpSessCloseHour       = 18;          // Fim do pregao (para o perfil): hora
input int      InpSessCloseMin        = 25;          // Fim do pregao (para o perfil): minuto
input int      InpFirstEntryHour      = 9;           // Primeira entrada: hora
input int      InpFirstEntryMin       = 30;          // Primeira entrada: minuto
input int      InpLastEntryHour       = 16;          // Ultima entrada: hora
input int      InpLastEntryMin        = 30;          // Ultima entrada: minuto
input bool     InpEodCloseEnable      = true;        // Fechar a posicao no fim do dia
input int      InpEodHour             = 17;          // Fechamento do dia: hora
input int      InpEodMin              = 30;          // Fechamento do dia: minuto

input group "====== 06 | EXECUCAO ======"
input int      InpDeviationPts        = 20;          // Desvio maximo da ordem a mercado (pontos do simbolo)
input int      InpRetries             = 2;           // Tentativas extras em recotacao/timeout
input int      InpConfirmTimeoutMs    = 5000;        // Tempo para confirmar a posicao apos o envio (ms)
input int      InpOrderFailCoolSec    = 30;          // Pausa apos falha de ordem (segundos)

input group "====== 07 | GESTAO DE RISCO ======"
input ENUM_LOT_MODE InpLotMode        = LOT_FIXED;   // Dimensionamento
input double   InpLots                = 1.0;         // Contratos fixos
input double   InpRiskPct             = 0.50;        // Modo risco: % do saldo arriscado ate a invalidacao
input double   InpMaxLots             = 5.0;         // Teto de contratos por operacao
input bool     InpUseTradeLossCap     = true;        // Emergencia: limite de perda por operacao (fecha a mercado)
input double   InpTradeLossCapMoney   = 200.0;       // Perda liquida maxima por operacao (moeda da conta)
input bool     InpUseEquityDDGuard    = true;        // Trava de drawdown desde o pico (bloqueia novas entradas)
input double   InpEquityDDPct         = 10.0;        // Drawdown do capital estimado que aciona a trava (%)
input int      InpMaxConsecLosses     = 3;           // Perdas seguidas que pausam o EA (0 = sem pausa)
input int      InpConsecPauseMin      = 120;         // Duracao da pausa por perdas seguidas (minutos)
input bool     InpCheckMargin         = true;        // Conferir margem livre antes de enviar
input double   InpFeePerSideMoney     = 0.25;        // Taxas por contrato por lado, para o liquido por pontos (moeda)

input group "====== 08 | STOP LOSS (desativado por padrao) ======"
input bool     InpUseStopLoss         = false;       // Usar Stop Loss de preco
input double   InpSLPoints            = 600.0;       // Distancia do stop (pontos)
input bool     InpSLServer            = false;       // true = stop real na corretora; false = stop virtual (EA)

input group "====== 09 | PROFIT / ALVO ======"
input bool     InpUseTakeProfit       = false;       // Usar alvo fixo (a tese prefere deixar correr ate a invalidacao)
input double   InpTPPoints            = 1500.0;      // Alvo (pontos)
input bool     InpUseDailyGoal        = false;       // Usar meta diaria (fecha e para no dia)
input double   InpDailyGoalMoney      = 300.0;       // Meta diaria (moeda da conta)

input group "====== 10 | GERENCIAMENTO DE POSICAO ======"
input int      InpExitGridMin         = 5;           // Avalia a invalidacao a cada N minutos (candle M1 fechado)
input bool     InpExitOnBand          = true;        // Sai se o fechamento voltar para dentro da faixa
input bool     InpExitOnVwap          = true;        // Sai se o fechamento cruzar o VWAP contra a posicao
input bool     InpUseChandelier       = false;       // Trailing por ATR a partir do extremo (protecao de lucro)
input double   InpChandArmNoise       = 0.50;        // Arma o trailing apos lucro de N larguras de ruido
input double   InpChandATRMult        = 3.0;         // Distancia do trailing = N x ATR(M1,14)
input bool     InpUseBreakEven        = false;       // Trava no zero a zero apos lucro minimo
input double   InpBEArmPts            = 300.0;       // Lucro que arma a trava (pontos)
input double   InpBELockPts           = 20.0;        // Lucro garantido pela trava (pontos)
input bool     InpUseStaleExit        = false;       // Sai se a operacao nao andar (sem continuidade)
input int      InpStaleMin            = 45;          // Tempo sem progresso (minutos)
input double   InpStaleMinPts         = 50.0;        // Progresso minimo exigido nesse tempo (pontos)

input group "====== 11 | LIMITES DIARIOS ======"
input bool     InpUseDailyLoss        = true;        // Usar limite de perda diaria
input double   InpDailyLossMoney      = 300.0;       // Perda maxima do dia, com flutuante (moeda da conta)
input bool     InpDailyLossClose      = true;        // Ao atingir o limite, fecha a posicao aberta
input int      InpMaxTradesDay        = 4;           // Maximo de operacoes por dia
input int      InpReentryCooldownMin  = 15;          // Espera apos um fechamento antes de nova entrada (minutos)

input group "====== 12 | PAINEL ======"
input bool     InpShowPanel           = true;        // Mostrar painel
input int      InpPanelX              = 12;          // Posicao X (pixels)
input int      InpPanelY              = 24;          // Posicao Y (pixels)

input group "====== 13 | TELEMETRIA / CSV / LOGS ======"
input bool     InpTelemetry           = true;        // Gravar CSV (eventos, decisoes, operacoes, resumo)
input string   InpTelemetryRoot       = "Meridian_B3"; // Pasta dentro de MQL5\Files
input bool     InpLogDecisions        = true;        // Gravar toda avaliacao de entrada (aceita ou rejeitada)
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
              "seq,t_server,symbol,magic,version,mod,dir,price,upper,lower,vwap,width_pts,excess,s_break,s_struct,s_eff,s_micro,s_vol,penalty,score,threshold,regime,vol_ratio,er_session,spread_pts,micro_disp_s,micro_er_s,micro_imb,micro_rate,tape,action,reason");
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
//| Market Data Engine: perfil de ruido e contexto do dia            |
//+------------------------------------------------------------------+
bool ProfileBuild()
{
   ArrayInitialize(g_noise, 0.0);
   ArrayInitialize(g_rngp, 0.0);
   g_prof_days = 0; g_prof_ok = false; g_prev_close = 0;

   MqlRates r[];
   ArraySetAsSeries(r, false);
   int want = (InpProfileDays + 10) * 620;
   int n = CopyRates(_Symbol, PERIOD_M1, 1, want, r);
   if(n < InpMinBarsDay) { LogEvent("WARN", "PROFILE_NO_DATA", "CopyRates M1 devolveu " + I(n) + " barras"); return false; }

   datetime today = DayOf(TimeCurrent());
   int starts[], ends[];
   int nd = 0;
   datetime cur = 0;
   for(int i = 0; i < n; i++)
   {
      datetime d = DayOf(r[i].time);
      if(d >= today) break;
      if(d != cur)
      {
         nd++;
         ArrayResize(starts, nd); ArrayResize(ends, nd);
         starts[nd - 1] = i; cur = d;
      }
      ends[nd - 1] = i;
   }
   if(nd == 0) { LogEvent("WARN", "PROFILE_NO_DAYS", "sem pregoes anteriores no historico M1"); return false; }
   g_prev_close = r[ends[nd - 1]].close;

   static double sumN[MOD_MAX], sumR[MOD_MAX], dn[MOD_MAX], dr[MOD_MAX];
   static int    cnt[MOD_MAX];
   static bool   has[MOD_MAX];
   ArrayInitialize(sumN, 0.0); ArrayInitialize(sumR, 0.0); ArrayInitialize(cnt, 0);

   int used = 0;
   for(int k = nd - 1; k >= 0 && used < InpProfileDays; k--)
   {
      ArrayInitialize(has, false);
      double o = 0, hi = 0, lo = 0;
      int bars = 0;
      for(int i = starts[k]; i <= ends[k]; i++)
      {
         int mod = ModOf(r[i].time);
         if(mod < g_sess_open_mod || mod >= g_sess_close_mod) continue;
         if(o <= 0) { o = r[i].open; hi = r[i].high; lo = r[i].low; }
         if(r[i].high > hi) hi = r[i].high;
         if(r[i].low < lo)  lo = r[i].low;
         if(o <= 0) continue;
         dn[mod] = MathAbs(r[i].close / o - 1.0);
         dr[mod] = (hi - lo) / o;
         has[mod] = true;
         bars++;
      }
      if(bars < InpMinBarsDay || o <= 0) continue;
      double ln = 0, lr = 0;
      bool started = false;
      for(int m = g_sess_open_mod; m < g_sess_close_mod && m < MOD_MAX; m++)
      {
         if(has[m]) { ln = dn[m]; lr = dr[m]; started = true; }
         if(!started) continue;
         sumN[m] += ln; sumR[m] += lr; cnt[m]++;
      }
      used++;
   }

   for(int m = 0; m < MOD_MAX; m++)
      if(cnt[m] > 0) { g_noise[m] = sumN[m] / cnt[m]; g_rngp[m] = sumR[m] / cnt[m]; }

   g_prof_days = used;
   g_prof_ok = (used >= InpMinProfileDays);
   LogEvent(g_prof_ok ? "INFO" : "WARN", "PROFILE_BUILT", "pregoes_validos=" + I(used) + "/" + I(InpProfileDays) + " fechamento_anterior=" + D(g_prev_close, _Digits) +
            " ruido_10h=" + D(g_noise[600] * 100, 3) + "% ruido_12h=" + D(g_noise[720] * 100, 3) + "% ruido_16h=" + D(g_noise[960] * 100, 3) + "%");
   return g_prof_ok;
}

// Reconstroi o contexto de hoje a partir dos candles M1 FECHADOS (1x por minuto).
void DayRebuild()
{
   g_day.ok = false; g_day.bars = 0; g_day.open = 0; g_day.hi = 0; g_day.lo = 0; g_day.vwap = 0; g_day.path = 0; g_day.atr = 0;
   g_day.date = g_today; g_day.prev_close = g_prev_close; g_day.last_close = 0; g_day.last_bar = 0;

   MqlRates r[];
   ArraySetAsSeries(r, false);
   datetime from = g_today + g_sess_open_mod * 60;
   datetime cur_bar = iTime(_Symbol, PERIOD_M1, 0);
   if(cur_bar <= from) return;
   int n = CopyRates(_Symbol, PERIOD_M1, from, cur_bar - 1, r);
   if(n <= 0) return;

   double num = 0, den = 0, prevc = 0, trs = 0;
   int    trn = 0;
   for(int i = 0; i < n; i++)
   {
      if(r[i].time >= cur_bar) break;
      if(g_day.open <= 0) { g_day.open = r[i].open; g_day.hi = r[i].high; g_day.lo = r[i].low; prevc = r[i].open; }
      if(r[i].high > g_day.hi) g_day.hi = r[i].high;
      if(r[i].low < g_day.lo)  g_day.lo = r[i].low;
      double v = (r[i].real_volume > 0) ? (double)r[i].real_volume : (double)r[i].tick_volume;
      if(v <= 0) v = 1;
      num += (r[i].high + r[i].low + r[i].close) / 3.0 * v;
      den += v;
      g_day.path += MathAbs(r[i].close - prevc);
      if(i >= n - 14)
      {
         double tr = MathMax(r[i].high - r[i].low, MathMax(MathAbs(r[i].high - prevc), MathAbs(r[i].low - prevc)));
         trs += tr; trn++;
      }
      prevc = r[i].close;
      g_day.last_close = r[i].close;
      g_day.last_bar = r[i].time;
      g_day.bars++;
   }
   if(g_day.bars <= 0 || g_day.open <= 0) return;
   g_day.vwap = (den > 0) ? num / den : g_day.last_close;
   g_day.atr  = (trn > 0) ? trs / trn : 0;
   if(g_day.prev_close <= 0) g_day.prev_close = g_day.open;
   g_day.ok = true;
}

// Faixa de ruido no minuto 'mod'. Devolve false se nao ha perfil.
bool Bands(const int mod, double &upper, double &lower, double &width_pts)
{
   upper = 0; lower = 0; width_pts = 0;
   if(!g_prof_ok || !g_day.ok || mod < 0 || mod >= MOD_MAX) return false;
   double sig = g_noise[mod] * InpBandMult;
   if(sig <= 0) return false;
   double ub = g_day.open, lb = g_day.open;
   if(InpGapAware && g_day.prev_close > 0) { ub = MathMax(g_day.open, g_day.prev_close); lb = MathMin(g_day.open, g_day.prev_close); }
   upper = ub * (1.0 + sig);
   lower = lb * (1.0 - sig);
   width_pts = sig * g_day.open / g_point;
   return (width_pts > 0);
}

//+------------------------------------------------------------------+
//| Market Regime Detection                                          |
//+------------------------------------------------------------------+
int RegimeDetect(const int mod, const double px, const double upper, const double lower, double &vol_ratio, double &er_sess)
{
   vol_ratio = 0; er_sess = 0;
   if(!g_day.ok || g_day.open <= 0 || mod < 0 || mod >= MOD_MAX) return RG_UNKNOWN;
   double normal = g_rngp[mod];
   double today  = (g_day.hi - g_day.lo) / g_day.open;
   vol_ratio = (normal > 0) ? today / normal : 0;
   er_sess   = (g_day.path > 0) ? MathAbs(px - g_day.open) / g_day.path : 0;
   if(normal <= 0) return RG_UNKNOWN;
   if(vol_ratio < InpVolRatioLow)  return RG_LOWVOL;
   if(vol_ratio > InpVolRatioHigh) return RG_HIGHVOL;
   if(er_sess >= InpTrendER && (px > upper || px < lower)) return RG_TREND;
   return RG_RANGE;
}

double RegimeAdj(const int rg)
{
   if(!InpRegimeAdaptive) return 0;
   double a = 0;
   switch(rg)
   {
      case RG_TREND:   a = InpAdjTrend;   break;
      case RG_RANGE:   a = InpAdjRange;   break;
      case RG_HIGHVOL: a = InpAdjHighVol; break;
      case RG_LOWVOL:  a = InpAdjLowVol;  break;
   }
   return Clamp(a, -15.0, 25.0);   // adaptacao limitada: nunca muda a nota minima alem desta faixa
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
   g_next_entry = TimeCurrent() + InpReentryCooldownMin * 60;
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
//| Exit Engine (independente do sinal de entrada)                   |
//+------------------------------------------------------------------+
void ManageTick()
{
   if(!g_pos.on || g_state == ST_PEND_CLOSE) return;
   string why = "";
   int mod = ModOf(TimeCurrent());

   if(InpEodCloseEnable && mod >= g_eod_mod)                                    why = "FIM_DIA";
   else if(g_close_req)                                                         why = "FECHAR_PAINEL";
   else if(InpUseTradeLossCap && g_pos.cur_net <= -MathAbs(InpTradeLossCapMoney)) why = "EMERGENCIA_PERDA";
   else if(InpUseStopLoss && !InpSLServer && g_pos.cur_pts <= -InpSLPoints)     why = "SL_VIRTUAL";
   else if(InpUseDailyLoss && InpDailyLossClose && g_day_net + g_pos.cur_net <= -MathAbs(InpDailyLossMoney)) why = "LIMITE_DIARIO";
   else if(InpUseDailyGoal && g_day_net + g_pos.cur_net >= InpDailyGoalMoney)   why = "META_DIARIA";
   else if(InpUseTakeProfit && g_pos.cur_pts >= InpTPPoints)                    why = "TP";
   else if(InpUseBreakEven && g_pos.peak_pts >= InpBEArmPts && g_pos.cur_pts <= InpBELockPts) why = "BREAKEVEN";
   else if(InpUseChandelier && g_day.atr > 0 && g_pos.width > 0 && g_pos.peak_pts >= InpChandArmNoise * g_pos.width)
   {
      double px = (g_pos.dir > 0) ? g_tick.bid : g_tick.ask;
      double back = g_pos.dir * (g_pos.extreme - px);
      if(back >= InpChandATRMult * g_day.atr) why = "CHANDELIER";
   }

   if(why == "LIMITE_DIARIO") g_loss_hit = true;
   if(why == "META_DIARIA")   g_goal_hit = true;
   if(why != "") ExecClose(why);
}

// Invalidacao da tese: avaliada em candle M1 fechado, na grade de saida.
void ManageBar(const int closed_mod)
{
   if(!g_pos.on || g_state == ST_PEND_CLOSE) return;
   if(InpExitGridMin > 1 && ((closed_mod + 1) % InpExitGridMin) != 0) return;
   double up = 0, lo = 0, w = 0;
   if(!Bands(closed_mod, up, lo, w)) return;
   double c = g_day.last_close;
   string why = "";
   if(g_pos.dir > 0)
   {
      if(InpExitOnBand && c < up)              why = "INVALIDACAO_FAIXA";
      else if(InpExitOnVwap && c < g_day.vwap) why = "INVALIDACAO_VWAP";
   }
   else
   {
      if(InpExitOnBand && c > lo)              why = "INVALIDACAO_FAIXA";
      else if(InpExitOnVwap && c > g_day.vwap) why = "INVALIDACAO_VWAP";
   }
   if(why == "" && InpUseStaleExit && (TimeCurrent() - g_pos.open_time) >= InpStaleMin * 60 && g_pos.peak_pts < InpStaleMinPts) why = "SEM_CONTINUIDADE";
   if(why != "") ExecClose(why);
}

//+------------------------------------------------------------------+
//| Main controller: bloqueios                                       |
//+------------------------------------------------------------------+
// Devolve "" se pode abrir nova operacao; senao o motivo. 'rej' recebe o contador.
string EntryBlock(int &rej)
{
   rej = -1;
   string w = "";
   if(g_paused)                      { return "pausado no painel"; }
   if(!TradingAllowed(w))            { rej = REJ_TRADING; return w; }
   if(!g_prof_ok)                    { rej = REJ_PROFILE; return "perfil de ruido insuficiente (" + I(g_prof_days) + " pregoes)"; }
   if(!g_day.ok)                     { rej = REJ_PROFILE; return "sem candles do pregao de hoje"; }
   if(g_dd_block)                    { rej = REJ_DD; return "trava de drawdown (use RESET DD)"; }
   if(g_loss_hit || (InpUseDailyLoss && g_day_net <= -MathAbs(InpDailyLossMoney))) { rej = REJ_DAYLOSS; return "limite de perda diaria"; }
   if(g_goal_hit || (InpUseDailyGoal && g_day_net >= InpDailyGoalMoney)) { rej = REJ_DAYGOAL; return "meta diaria atingida"; }
   if(TimeCurrent() < g_pause_until) { rej = REJ_CONSEC; return "pausa por perdas seguidas ate " + TimeToString(g_pause_until, TIME_MINUTES); }
   if(g_day_trades >= InpMaxTradesDay) { rej = REJ_MAXTRADES; return "limite de " + I(InpMaxTradesDay) + " operacoes no dia"; }
   int mod = ModOf(TimeCurrent());
   if(mod < g_first_mod || mod > g_last_mod || (InpEodCloseEnable && mod >= g_eod_mod)) { rej = REJ_WINDOW; return "fora do horario de entrada " + Hm(g_first_mod) + "-" + Hm(g_last_mod); }
   if(TimeCurrent() < g_next_entry)  { rej = REJ_COOLDOWN; return "espera de reentrada ate " + TimeToString(g_next_entry, TIME_MINUTES); }
   if((long)TimeCurrent() < g_order_cool_until) { rej = REJ_ORDER; return "pausa apos falha de ordem"; }
   if(g_tick.time_msc < g_quiet_until_msc) { rej = REJ_ABNORMAL; return "feed anormal: aguardando estabilizar"; }
   if(g_spread > InpMaxSpreadPts)    { rej = REJ_SPREAD; return "spread " + D(g_spread, 0) + " > " + I(InpMaxSpreadPts); }
   if(g_spread_ema > 0 && g_spread > InpSpreadSpikeMult * g_spread_ema && g_spread > g_tick_size / g_point) { rej = REJ_ABNORMAL; return "pico de spread"; }
   if(ExternalPositionNetting())     { rej = REJ_EXTPOS; return "posicao de outro EA/manual no simbolo (conta netting)"; }
   return "";
}

//+------------------------------------------------------------------+
//| Signal Intelligence + Entry Engine                               |
//+------------------------------------------------------------------+
bool MicroVeto(const int dir, const SMicro &m)
{
   if(!InpMicroConfirm) return false;
   if(m.n_s < 5) return false;                                  // pouco tick: nao ha o que vetar
   double thr = MathMax(2.0 * g_spread, 0.15 * g_day.atr / g_point);
   return (dir * m.disp_s < -thr && m.er_s >= 0.5);             // queda/alta limpa contra a entrada nos ultimos segundos
}

void Evaluate(const int closed_mod, SMicro &m)
{
   SDec d;
   d.mod = closed_mod; d.dir = 0; d.px = g_day.last_close; d.vwap = g_day.vwap;
   d.upper = 0; d.lower = 0; d.width = 0; d.excess = 0;
   d.s_break = 0; d.s_struct = 0; d.s_eff = 0; d.s_micro = 0; d.s_vol = 0; d.pen = 0; d.score = 0; d.thr = InpMinScore;
   d.vol_ratio = 0; d.er_sess = 0; d.regime = RG_UNKNOWN; d.action = "NONE"; d.reason = "";

   if(!Bands(closed_mod, d.upper, d.lower, d.width)) { d.action = "SKIP"; d.reason = RejName(REJ_PROFILE); Reject(REJ_PROFILE); g_dec = d; LogDecision(d, m); return; }
   d.regime = RegimeDetect(closed_mod, d.px, d.upper, d.lower, d.vol_ratio, d.er_sess);
   d.thr = Clamp(InpMinScore + RegimeAdj(d.regime), 0, 100);

   if(d.px > d.upper)      { d.dir = 1;  d.excess = (d.px - d.upper) / (d.width * g_point); }
   else if(d.px < d.lower) { d.dir = -1; d.excess = (d.lower - d.px) / (d.width * g_point); }
   else                    { d.action = "NONE"; d.reason = "dentro_da_faixa"; g_dec = d; return; }   // sem rompimento: nao e rejeicao

   // 1) rompimento (0-30)
   d.s_break = 30.0 * Clamp(d.excess / MathMax(0.01, InpExcessFull), 0, 1);
   // 2) estrutura (0-20): lado do VWAP, lado da abertura, lado do fechamento anterior
   bool vw = (d.dir > 0) ? (d.px > d.vwap) : (d.px < d.vwap);
   if(vw) d.s_struct += 10;
   if(d.dir * (d.px - g_day.open) > 0) d.s_struct += 5;
   if(d.dir * (d.px - g_day.prev_close) > 0) d.s_struct += 5;
   // 3) eficiencia do pregao (0-20)
   d.s_eff = 20.0 * Clamp(d.er_sess / 0.25, 0, 1);
   // 4) microfluxo (0-20): deslocamento recente, agressao e ritmo a favor
   if(d.dir * m.disp_s > 0) d.s_micro += 8.0 * Clamp(m.er_s / 0.5, 0, 1);
   d.s_micro += 8.0 * Clamp(d.dir * m.imb / 0.30, 0, 1);
   if(m.rate >= 2.0) d.s_micro += 4.0;
   // 5) volatilidade (0-10): dia nem morto nem em panico
   if(d.vol_ratio >= InpVolRatioLow && d.vol_ratio <= InpVolRatioHigh) d.s_vol = 10;
   else if(d.vol_ratio > InpVolRatioHigh) d.s_vol = 4;
   // penalidade: rompimentos que ja falharam hoje
   d.pen = 5.0 * g_day_fail;
   d.score = Clamp(d.s_break + d.s_struct + d.s_eff + d.s_micro + d.s_vol - d.pen, 0, 100);

   int rej = -1;
   string blk = EntryBlock(rej);
   if(blk != "")                                         { d.action = "SKIP"; d.reason = blk; }
   else if((d.dir > 0 && !InpAllowBuy) || (d.dir < 0 && !InpAllowSell)) { d.action = "SKIP"; d.reason = RejName(REJ_DIR); rej = REJ_DIR; }
   else if(InpRequireVwapSide && !vw)                    { d.action = "SKIP"; d.reason = RejName(REJ_VWAP); rej = REJ_VWAP; }
   else if(d.excess > InpExcessMax)                      { d.action = "SKIP"; d.reason = RejName(REJ_STRETCH); rej = REJ_STRETCH; }
   else if(d.score < d.thr)                              { d.action = "SKIP"; d.reason = RejName(REJ_SCORE); rej = REJ_SCORE; }
   else                                                  { d.action = "ARM"; d.reason = "ok"; }

   if(d.action == "SKIP") Reject(rej);
   g_dec = d;
   LogDecision(d, m);

   if(d.action == "ARM")
   {
      g_pend_dir = d.dir;
      g_pend_until_msc = g_tick.time_msc + (long)InpMicroWaitSec * 1000;
   }
}

// Executa a entrada aprovada assim que o microfluxo deixa de ir contra.
void PendingStep()
{
   if(g_pend_dir == 0) return;
   SMicro m;
   MicroCalc(m);
   int rej = -1;
   string blk = EntryBlock(rej);
   double mid = (g_tick.bid + g_tick.ask) * 0.5;
   bool back = (g_pend_dir > 0) ? (mid < g_dec.upper) : (mid > g_dec.lower);
   string cancel = "";
   if(blk != "")                                  cancel = blk;
   else if(back)                                  { cancel = RejName(REJ_BACKIN); rej = REJ_BACKIN; }
   else if(g_tick.time_msc > g_pend_until_msc)    { cancel = RejName(REJ_MICRO); rej = REJ_MICRO; }

   if(cancel != "")
   {
      Reject(rej);
      g_dec.action = "CANCEL"; g_dec.reason = cancel;
      LogDecision(g_dec, m);
      g_pend_dir = 0;
      return;
   }
   if(MicroVeto(g_pend_dir, m)) return;   // ainda contra: espera

   // invalidacao prevista (para dimensionar): faixa ou VWAP, o mais proximo acima/abaixo do preco
   double inval = (g_pend_dir > 0) ? MathMax(g_dec.upper, InpExitOnVwap ? g_dec.vwap : g_dec.upper)
                                   : MathMin(g_dec.lower, InpExitOnVwap ? g_dec.vwap : g_dec.lower);
   double price = (g_pend_dir > 0) ? g_tick.ask : g_tick.bid;
   double stop_pts = MathAbs(price - inval) / g_point + (g_day.atr / g_point);
   if(InpUseStopLoss) stop_pts = MathMin(stop_pts, InpSLPoints);
   double vol = CalcLots(stop_pts);
   int dir = g_pend_dir;
   g_pend_dir = 0;

   if(vol <= 0)                  { Reject(REJ_VOLUME); g_dec.action = "CANCEL"; g_dec.reason = RejName(REJ_VOLUME); LogDecision(g_dec, m); return; }
   if(!MarginOK(dir, vol, price)) { Reject(REJ_MARGIN); g_dec.action = "CANCEL"; g_dec.reason = RejName(REJ_MARGIN); LogDecision(g_dec, m); return; }

   g_dec.action = "ENTER"; g_dec.reason = "stop_previsto_pts=" + D(stop_pts, 0) + " contratos=" + D(vol, 2);
   LogDecision(g_dec, m);
   g_state = ST_PEND_OPEN;
   if(!ExecOpen(dir, vol)) g_state = ST_READY;
}

//+------------------------------------------------------------------+
//| Dia: virada, reconstrucao das estatisticas                       |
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
   g_day_fail = 0; g_goal_hit = false; g_loss_hit = false; g_pend_dir = 0;
   g_next_entry = 0;
   DayStatsRebuild();
   ProfileBuild();
   DayRebuild();
   LogEvent("INFO", "NEW_DAY", TimeToString(g_today, TIME_DATE) + " perfil_ok=" + (g_prof_ok ? "1" : "0") + " pregoes=" + I(g_prof_days) +
            " dia_liquido=" + D(g_day_net, 2) + " operacoes=" + I(g_day_trades));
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
      ObjectSetInteger(0, nm, OBJPROP_BACK, false);
   }
   ObjectSetInteger(0, nm, OBJPROP_XDISTANCE, InpPanelX);
   ObjectSetInteger(0, nm, OBJPROP_YDISTANCE, InpPanelY);
   ObjectSetInteger(0, nm, OBJPROP_XSIZE, 400);
   ObjectSetInteger(0, nm, OBJPROP_YSIZE, 262);

   int mod = ModOf(TimeCurrent());
   double up = 0, lo = 0, w = 0, vr = 0, er = 0;
   bool hb = Bands(mod, up, lo, w);
   double mid = (g_tick.bid + g_tick.ask) * 0.5;
   int rg = hb ? RegimeDetect(mod, mid, up, lo, vr, er) : RG_UNKNOWN;
   SMicro m;
   MicroCalc(m);
   int rj = -1;
   string blk = g_pos.on ? "" : EntryBlock(rj);

   color cs = (g_state == ST_IN_POS) ? cC : (blk != "" ? cA : cG);
   UiLabel("T", 10, 8, EA_NAME + "  v" + EA_VERSION, cC, 11);
   UiLabel("S", 250, 10, g_paused ? "PAUSADO" : StateName(blk != "" && !g_pos.on ? ST_BLOCKED : g_state), cs, 10);
   UiLabel("L1", 10, 34, "MOTIVO   " + (blk == "" ? (g_pos.on ? "gerenciando posicao" : "aguardando rompimento da faixa") : StringSubstr(blk, 0, 44)), blk == "" ? cD : cA);
   UiLabel("L2", 10, 52, "REGIME   " + RegimeName(rg) + "   vol " + D(vr, 2) + "x   efic " + D(er, 2), cT);
   string pos = !hb ? "sem perfil" : (mid > up ? "ACIMA  +" + D((mid - up) / g_point, 0) : (mid < lo ? "ABAIXO -" + D((lo - mid) / g_point, 0) : "DENTRO"));
   UiLabel("L3", 10, 70, "FAIXA    " + D(lo, _Digits) + " / " + D(up, _Digits) + "   " + pos, (hb && (mid > up || mid < lo)) ? cG : cT);
   UiLabel("L4", 10, 88, "VWAP     " + D(g_day.vwap, _Digits) + "   ATR M1 " + D(g_day.atr / g_point, 0) + "   perfil " + I(g_prof_days) + "d", cT);
   UiLabel("L5", 10, 106, "SPREAD   " + D(g_spread, 0) + " / " + I(InpMaxSpreadPts) + "   MICRO " + D(m.disp_s, 0) + "pts ef " + D(m.er_s, 2) + " agr " + D(m.imb, 2) + (m.tape ? " T" : " r"), g_spread > InpMaxSpreadPts ? cR : cT);
   UiLabel("L6", 10, 124, "ULT.NOTA " + D(g_dec.score, 0) + " / " + D(g_dec.thr, 0) + "  " + g_dec.action + " " + StringSubstr(g_dec.reason, 0, 26), cD);
   if(g_pos.on)
   {
      UiLabel("L7", 10, 146, (g_pos.dir > 0 ? "COMPRA " : "VENDA ") + D(g_pos.vol, 0) + " @ " + D(g_pos.open, _Digits) + "   P/L " + D(g_pos.cur_net, 2) + " (" + D(g_pos.cur_pts, 0) + " pts)", g_pos.cur_net >= 0 ? cG : cR, 10);
      UiLabel("L8", 10, 166, "MFE " + D(g_pos.peak_pts, 0) + "  MAE " + D(g_pos.trough_pts, 0) + "  SL " + (InpUseStopLoss ? (InpSLServer ? "SERVIDOR" : "VIRTUAL") : "OFF") +
              "  EMERG " + (InpUseTradeLossCap ? D(-InpTradeLossCapMoney, 0) : "OFF"), cD);
   }
   else
   {
      UiLabel("L7", 10, 146, "SEM POSICAO", cD, 10);
      UiLabel("L8", 10, 166, "SL " + (InpUseStopLoss ? "ON" : "OFF") + "  EMERG " + (InpUseTradeLossCap ? D(-InpTradeLossCapMoney, 0) : "OFF") + "  risco sem SL: gap/desconexao", cD);
   }
   double dpl = g_day_net + Floating();
   UiLabel("L9", 10, 186, "DIA      " + D(dpl, 2) + "   ops " + I(g_day_trades) + "/" + I(InpMaxTradesDay) + "   limite " + (InpUseDailyLoss ? D(-InpDailyLossMoney, 0) : "OFF") +
           "   meta " + (InpUseDailyGoal ? D(InpDailyGoalMoney, 0) : "OFF"), dpl >= 0 ? cG : cR);
   double eqp = g_base_balance + g_ledger_peak;
   double dd = (eqp > 0) ? (g_ledger_peak - (g_ledger + Floating())) / eqp * 100.0 : 0;
   UiLabel("L10", 10, 204, "ACUM     " + D(g_ledger, 2) + "   DD " + D(dd, 2) + "% / " + (InpUseEquityDDGuard ? D(InpEquityDDPct, 1) + "%" : "OFF") + (g_dd_block ? "  TRAVADO" : ""), g_dd_block ? cR : cD);
   UiButton("B_PAUSE", 10, 230, 110, g_paused ? "RETOMAR" : "PAUSAR", cA);
   UiButton("B_CLOSE", 128, 230, 120, "FECHAR POSICAO", cR);
   UiButton("B_DD", 256, 230, 130, "RESET DD", cC);
   ChartRedraw(0);
}

void PanelDelete() { ObjectsDeleteAll(0, PFX); }

//+------------------------------------------------------------------+
//| Init / Deinit                                                    |
//+------------------------------------------------------------------+
bool ValidateInputs(string &err)
{
   err = "";
   if(InpProfileDays < 3 || InpMinProfileDays < 1 || InpMinProfileDays > InpProfileDays) err = "Perfil: dias invalidos";
   else if(InpBandMult <= 0)                         err = "Multiplicador da faixa deve ser > 0";
   else if(InpEntryGridMin < 1 || InpExitGridMin < 1) err = "Grades de entrada/saida devem ser >= 1 minuto";
   else if(InpMinScore < 0 || InpMinScore > 100)     err = "Pontuacao minima deve estar entre 0 e 100";
   else if(InpFastMs <= 0 || InpSlowMs <= InpFastMs) err = "Janelas de ticks: lenta deve ser maior que a rapida";
   else if(InpLots <= 0 || InpMaxLots <= 0)          err = "Contratos invalidos";
   else if(InpLotMode == LOT_RISK_PCT && InpRiskPct <= 0) err = "Risco % deve ser > 0";
   else if(InpUseTradeLossCap && InpTradeLossCapMoney <= 0) err = "Limite de perda por operacao deve ser > 0";
   else if(InpUseDailyLoss && InpDailyLossMoney <= 0) err = "Limite de perda diaria deve ser > 0";
   else if(InpUseStopLoss && InpSLPoints <= 0)       err = "Stop Loss ligado exige distancia > 0";
   else if(InpUseTakeProfit && InpTPPoints <= 0)     err = "Take Profit ligado exige distancia > 0";
   else if(InpMaxTradesDay < 1)                      err = "Maximo de operacoes por dia deve ser >= 1";
   else if(g_first_mod >= g_last_mod)                err = "Horario de entrada invalido";
   else if(g_sess_open_mod >= g_sess_close_mod)      err = "Horario do pregao invalido";
   return (err == "");
}

void LogInit()
{
   LogEvent("INFO", "INIT", EA_NAME + " v" + EA_VERSION + " | " + _Symbol + " | conta " + I(AccountInfoInteger(ACCOUNT_LOGIN)) + " " + AccountInfoString(ACCOUNT_SERVER) +
            " | " + (g_netting ? "NETTING" : "HEDGING") + " | tester=" + I(MQLInfoInteger(MQL_TESTER)));
   LogEvent("INFO", "SYMBOL", "ponto=" + D(g_point, 8) + " tick=" + D(g_tick_size, 8) + " moeda_por_ponto=" + D(g_mpp, 4) + " vol_min=" + D(g_vol_min, 2) + " vol_max=" + D(g_vol_max, 2) +
            " passo=" + D(g_vol_step, 2) + " stops_level=" + I(SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL)) + " freeze=" + I(SymbolInfoInteger(_Symbol, SYMBOL_TRADE_FREEZE_LEVEL)) +
            " filling=" + I(SymbolInfoInteger(_Symbol, SYMBOL_FILLING_MODE)) + " modo_negociacao=" + I(SymbolInfoInteger(_Symbol, SYMBOL_TRADE_MODE)));
   LogEvent("INFO", "PARAMS_03_SINAL", "buy=" + I(InpAllowBuy) + " sell=" + I(InpAllowSell) + " faixa_x=" + D(InpBandMult, 2) + " gap=" + I(InpGapAware) + " grade_ent=" + I(InpEntryGridMin) +
            " vwap=" + I(InpRequireVwapSide) + " nota_min=" + D(InpMinScore, 1) + " exc_full=" + D(InpExcessFull, 2) + " exc_max=" + D(InpExcessMax, 2) + " micro=" + I(InpMicroConfirm) +
            " espera_s=" + I(InpMicroWaitSec) + " janelas_ms=" + I(InpFastMs) + "/" + I(InpSlowMs) + " perfil_dias=" + I(InpProfileDays) + "/" + I(InpMinProfileDays));
   LogEvent("INFO", "PARAMS_04_FILTROS", "spread_max=" + I(InpMaxSpreadPts) + " pico_x=" + D(InpSpreadSpikeMult, 1) + " buraco_s=" + I(InpMaxTickGapSec) + " adapt=" + I(InpRegimeAdaptive) +
            " vol=" + D(InpVolRatioLow, 2) + "/" + D(InpVolRatioHigh, 2) + " er=" + D(InpTrendER, 2) + " ajustes=" + D(InpAdjTrend, 0) + "/" + D(InpAdjRange, 0) + "/" + D(InpAdjHighVol, 0) + "/" + D(InpAdjLowVol, 0));
   LogEvent("INFO", "PARAMS_05_HORARIOS", "pregao=" + Hm(g_sess_open_mod) + "-" + Hm(g_sess_close_mod) + " entradas=" + Hm(g_first_mod) + "-" + Hm(g_last_mod) +
            " fim_dia=" + (InpEodCloseEnable ? Hm(g_eod_mod) : "OFF"));
   LogEvent("INFO", "PARAMS_07_RISCO", "modo=" + (InpLotMode == LOT_FIXED ? "FIXO" : "RISCO%") + " contratos=" + D(InpLots, 2) + " risco%=" + D(InpRiskPct, 2) + " teto=" + D(InpMaxLots, 2) +
            " emerg=" + (InpUseTradeLossCap ? D(InpTradeLossCapMoney, 2) : "OFF") + " dd=" + (InpUseEquityDDGuard ? D(InpEquityDDPct, 1) + "%" : "OFF") +
            " perdas_seguidas=" + I(InpMaxConsecLosses) + "/" + I(InpConsecPauseMin) + "min taxa_lado=" + D(InpFeePerSideMoney, 2));
   LogEvent("INFO", "PARAMS_08_STOP", "usar=" + I(InpUseStopLoss) + " pts=" + D(InpSLPoints, 0) + " servidor=" + I(InpSLServer) +
            (InpUseStopLoss ? "" : " | SEM STOP: risco de gap, desconexao e margem; emergencia e limite diario sao executados pelo EA"));
   LogEvent("INFO", "PARAMS_09_ALVO", "tp=" + (InpUseTakeProfit ? D(InpTPPoints, 0) : "OFF") + " meta_dia=" + (InpUseDailyGoal ? D(InpDailyGoalMoney, 2) : "OFF"));
   LogEvent("INFO", "PARAMS_10_POSICAO", "grade_saida=" + I(InpExitGridMin) + " faixa=" + I(InpExitOnBand) + " vwap=" + I(InpExitOnVwap) + " chandelier=" + I(InpUseChandelier) + " " +
            D(InpChandArmNoise, 2) + "/" + D(InpChandATRMult, 1) + " be=" + I(InpUseBreakEven) + " " + D(InpBEArmPts, 0) + "/" + D(InpBELockPts, 0) + " parado=" + I(InpUseStaleExit) + " " +
            I(InpStaleMin) + "min/" + D(InpStaleMinPts, 0));
   LogEvent("INFO", "PARAMS_11_LIMITES", "perda_dia=" + (InpUseDailyLoss ? D(InpDailyLossMoney, 2) : "OFF") + " fecha=" + I(InpDailyLossClose) + " max_ops=" + I(InpMaxTradesDay) +
            " reentrada_min=" + I(InpReentryCooldownMin) + " liquido_por_pontos=" + I(InpNetFromPoints));
}

int OnInit()
{
   g_point = (InpPointUnit > 0) ? InpPointUnit : SymbolInfoDouble(_Symbol, SYMBOL_POINT);
   g_tick_size = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   double tv = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE);
   if(g_point <= 0 || g_tick_size <= 0 || tv <= 0) { Print(EA_NAME, ": especificacao do simbolo invalida (ponto/tick/valor)"); return INIT_FAILED; }
   g_mpp = tv / g_tick_size * g_point;
   g_vol_min = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
   g_vol_max = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
   g_vol_step = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
   g_netting = ((ENUM_ACCOUNT_MARGIN_MODE)AccountInfoInteger(ACCOUNT_MARGIN_MODE) != ACCOUNT_MARGIN_MODE_RETAIL_HEDGING);

   g_sess_open_mod  = InpSessOpenHour * 60 + InpSessOpenMin;
   g_sess_close_mod = InpSessCloseHour * 60 + InpSessCloseMin;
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
   g_th = -1; g_tn = 0; g_seq = 0; g_tick_count = 0; g_tick_bad = 0;
   g_spread = 0; g_spread_ema = 0; g_quiet_until_msc = 0;
   g_pend_dir = 0; g_paused = false; g_close_req = false; g_consec = 0; g_pause_until = 0; g_order_cool_until = 0;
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
//| OnTick: data -> estado -> protecoes -> gerenciamento -> sinal    |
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

   // feed anormal: buraco de ticks dentro do pregao (reconexao/leilao) -> espera estabilizar
   if(prev_msc > 0 && DayOf((datetime)(prev_msc / 1000)) == DayOf((datetime)(t.time_msc / 1000)) && (t.time_msc - prev_msc) > (long)InpMaxTickGapSec * 1000)
   {
      g_quiet_until_msc = t.time_msc + (long)InpAfterGapQuietSec * 1000;
      LogEvent("WARN", "TICK_GAP", "buraco de " + D((double)(t.time_msc - prev_msc) / 1000.0, 1) + " s | sem novas entradas por " + I(InpAfterGapQuietSec) + " s");
   }

   if(DayOf(TimeCurrent()) != g_today) DayRoll(false);

   // novo candle M1 -> contexto do dia
   bool new_bar = false;
   datetime bt = iTime(_Symbol, PERIOD_M1, 0);
   if(bt != g_bar_time) { g_bar_time = bt; new_bar = true; DayRebuild(); }

   SyncPosition();          // reconcilia com a corretora
   DDCheck();
   ManageTick();            // protecoes por tick (nao dependem do sinal)

   int closed_mod = (g_day.ok && g_day.last_bar > 0) ? ModOf(g_day.last_bar) : -1;
   if(new_bar && closed_mod >= 0)
   {
      ManageBar(closed_mod);   // invalidacao da tese em candle fechado
      if(g_state == ST_READY && !g_pos.on && g_pend_dir == 0 && ((closed_mod + 1) % InpEntryGridMin) == 0 &&
         closed_mod >= g_sess_open_mod && closed_mod < g_sess_close_mod)   // fora do pregao nao ha perfil: nem avalia
      {
         SMicro m;
         MicroCalc(m);
         Evaluate(closed_mod, m);
      }
   }

   if(g_state == ST_READY && !g_pos.on) PendingStep();

   if(InpTelemetry && TimeCurrent() - g_last_flush >= InpFlushSec) { g_last_flush = TimeCurrent(); TelFlush(); }
   if(PanelOn() && GetTickCount64() - g_last_panel >= 500) { g_last_panel = GetTickCount64(); PanelUpdate(); }
}

void OnTimer()
{
   if(MQLInfoInteger(MQL_TESTER)) return;
   // sem ticks o EA ainda reconcilia a posicao e mantem painel/arquivos em dia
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
   if(sparam == PFX + "B_PAUSE")
   {
      g_paused = !g_paused;
      g_pend_dir = 0;
      LogEvent("INFO", "PANEL_PAUSE", g_paused ? "pausado" : "retomado");
   }
   else if(sparam == PFX + "B_CLOSE")
   {
      if(g_pos.on) { g_close_req = true; LogEvent("WARN", "PANEL_CLOSE", "fechamento pedido no painel"); }
   }
   else if(sparam == PFX + "B_DD")
   {
      DDReset("reset manual pelo painel");
   }
   PanelUpdate();
}
//+------------------------------------------------------------------+
