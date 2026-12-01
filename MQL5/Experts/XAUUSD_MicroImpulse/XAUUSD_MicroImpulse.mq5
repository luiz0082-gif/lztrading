//+------------------------------------------------------------------+
//|                                          XAUUSD_MicroImpulse.mq5 |
//|   Motor de microimpulsos por ticks para XAUUSD                   |
//|   Base: "Especificacao Tecnica XAUUSD Micro Impulse v0.1"        |
//|   (30/11/2026). Versao do EA 1.00 (01/12/2026).                  |
//+------------------------------------------------------------------+
//| NUCLEO                                                           |
//|  Tick feed (OnTick + CopyTicksRange incremental, dedup na borda) |
//|  -> buffer circular -> features (5 janelas: desloc., velocidade, |
//|  aceleracao, consistencia, eficiencia, vol micro, taxa de ticks) |
//|  -> score BUY e SELL independentes (5 componentes com peso)      |
//|  -> hard gates G1..G5 + custo x movimento esperado               |
//|  -> VIRTUAL_DUAL_TRIGGER (padrao) ou SERVER_OCO (experimental)   |
//|  -> maquina de estados com confirmacao/reconciliacao/SAFE_LOCK   |
//|  -> Smart Trailing monotonico + exaustao + perda adaptativa      |
//|  -> fechamento confirmado -> rearma as duas direcoes.            |
//|                                                                  |
//| DIFERENCAS DECLARADAS EM RELACAO AO DOCUMENTO                    |
//|  - Regra do operador: Stop Loss (emergencial e limites de perda  |
//|    por ciclo) IMPLEMENTADO e DESLIGADO por padrao (menu 08). O   |
//|    documento pede o stop emergencial ligado; aqui e uma escolha  |
//|    do usuario. A saida adaptativa (invalidacao) fica ligada.     |
//|  - Janelas em ms com minimo de amostras: se a janela tiver menos |
//|    mudancas de preco que InpMinWindowSamples, ela e estendida    |
//|    ate esse numero de mudancas (o ouro de CFD tem poucos ticks   |
//|    por segundo; janelas de 25 ms ficariam vazias).               |
//|  - Janelas incrementais O(1): cada tick soma o seu passo e       |
//|    descarta o mais antigo de cada janela (sem varrer o buffer).  |
//|                                                                  |
//| RISCO SEM STOP: todas as saidas por prejuizo sao virtuais e      |
//| dependem do terminal ligado. Gap, noticia e queda de conexao     |
//| deixam a posicao exposta. Nao e promessa de lucro; frequencia    |
//| alta multiplica custo (spread + comissao) e falhas de execucao.  |
//+------------------------------------------------------------------+
#property copyright "LZ Trading"
#property link      "https://www.mql5.com"
#property version   "1.00"
#property description "XAUUSD Micro Impulse 1.00: microimpulsos por ticks, duas direcoes armadas,"
#property description "score ponderado, custo x movimento esperado, Smart Trailing monotonico."
#property description "Stop Loss implementado e DESLIGADO por padrao (regra do operador)."

#define LZ_UI_DEFAULT_CURRENCY "$ "
#define LZ_UI_DEFAULT_ACCENT C'212,175,106'

//+------------------------------------------------------------------+
//| ENUMS                                                            |
//+------------------------------------------------------------------+
enum ENUM_MI_ENTRY_MODE
  {
   MI_VIRTUAL_DUAL_TRIGGER = 0, // Virtual: dois gatilhos em memoria, ordem a mercado
   MI_SERVER_OCO           = 1  // Server OCO (experimental): Buy Stop + Sell Stop reais
  };

enum ENUM_MI_STATE
  {
   ST_DISARMED      = 0,
   ST_ARMED         = 1,
   ST_ENTRY_SENT    = 2,
   ST_POSITION      = 3,
   ST_CLOSE_SENT    = 4,
   ST_RECONCILE     = 5,
   ST_COOLDOWN      = 6,
   ST_SAFE_LOCK     = 7
  };

enum ENUM_MI_TRAIL
  {
   TR_OFF       = 0,
   TR_ARMED     = 1,
   TR_EXPANSION = 2,
   TR_TIGHTEN   = 3
  };

//+------------------------------------------------------------------+
//| INPUTS                                                           |
//+------------------------------------------------------------------+
input group "====== 01 | IDENTIFICACAO ======"
input string InpSymbol                 = "";        // Simbolo (vazio = simbolo do grafico)
input ulong  InpMagic                  = 30113101;  // Magic Number exclusivo
input string InpComment                = "MIMP";    // Comentario das ordens
input bool   InpAllowNonXau            = false;     // Permitir simbolo que nao seja XAU (fora do escopo)

input group "====== 03 | SINAL: MOTOR DE TICKS ======"
input int    InpWin1Ms                 = 25;        // Janela 1 - deteccao inicial (ms)
input int    InpWin2Ms                 = 50;        // Janela 2 - gatilho rapido (ms)
input int    InpWin3Ms                 = 100;       // Janela 3 - confirmacao leve (ms)
input int    InpWin4Ms                 = 250;       // Janela 4 - consolidacao (ms)
input int    InpWin5Ms                 = 500;       // Janela 5 - microtendencia (ms)
input int    InpMinWindowSamples       = 3;         // Minimo de mudancas de preco por janela (estende a janela)
input int    InpVolWindowMs            = 2000;      // Janela da volatilidade micro (ms)
input int    InpFeedStaleMs            = 5000;      // Feed obsoleto apos X ms sem tick (bloqueia entradas)

input group "====== 03 | SINAL: SCORE DE IMPULSO ======"
input double InpScoreBuyMin            = 70.0;      // Score minimo para COMPRA (0-100)
input double InpScoreSellMin           = 70.0;      // Score minimo para VENDA (0-100)
input double InpScoreConflictGap       = 10.0;      // Lado oposto a menos de X do limiar = conflito (sem entrada)
input double InpWeightDispVel          = 30.0;      // Peso: deslocamento/velocidade
input double InpWeightAccel            = 25.0;      // Peso: aceleracao
input double InpWeightConsistency      = 20.0;      // Peso: consistencia direcional
input double InpWeightAlignment        = 15.0;      // Peso: alinhamento entre escalas
input double InpWeightExecQuality      = 10.0;      // Peso: qualidade de execucao (spread)
input double InpVelRefPtsSec           = 60.0;      // Velocidade de referencia = nota maxima (pts/s)
input double InpDispRefPts             = 30.0;      // Deslocamento de referencia na janela 4 (pts)
input double InpAccelRefPtsSec2        = 150.0;     // Aceleracao de referencia = nota maxima (pts/s2)

input group "====== 03 | SINAL: CUSTO x MOVIMENTO ESPERADO ======"
input double InpCommissionPerLot       = 7.0;       // Comissao ida+volta por 1.00 lote (moeda da conta)
input double InpSlippageConservPts     = 5.0;       // Slippage conservador estimado (pts)
input double InpEdgeMarginPts          = 5.0;       // Margem minima de seguranca alem do custo (pts)
input int    InpExpectedMoveHorizonMs  = 500;       // Horizonte do movimento esperado (ms)
input double InpExpectedMoveMult       = 1.0;       // Multiplicador do movimento esperado
input double InpMaxChasePct            = 60.0;      // Cancela o sinal se o preco ja andou X% do esperado
input int    InpSignalExpireMs         = 300;       // Sinal nao enviado expira apos X ms

input group "====== 04 | FILTROS DE MERCADO ======"
input double InpSpreadCostCeiling      = 15.0;      // Spread maximo absoluto (pts)
input double InpSpreadAdaptiveMult     = 2.0;       // Spread > X vezes a mediana recente = bloqueia (0=desat.)

input group "====== 05 | HORARIOS (HORA DO SERVIDOR) ======"
input bool   InpUseSession             = false;     // Restringir a uma janela de operacao
input string InpSessionStart           = "01:05";   // Inicio (HH:MM)
input string InpSessionEnd             = "23:50";   // Fim de novas entradas (HH:MM)
input string InpBlockWindows           = "23:55-01:05"; // Janelas bloqueadas (HH:MM-HH:MM;...) ex. rolagem
input bool   InpCloseAtSessionEnd      = false;     // Fechar posicao ao sair da janela (SESSION_END)

input group "====== 06 | EXECUCAO ======"
input ENUM_MI_ENTRY_MODE InpEntryMode  = MI_VIRTUAL_DUAL_TRIGGER; // Modo de entrada
input bool   InpUseAsync               = true;      // Enviar com OrderSendAsync (resultado via OnTradeTransaction)
input int    InpMaxSlippagePts         = 30;        // Desvio maximo aceito na execucao (pts)
input int    InpRequestTimeoutMs       = 3000;      // Sem resposta apos X ms = reconciliar
input int    InpRearmDelayMs           = 150;       // Pausa entre fechamento confirmado e novo armamento (ms)
input int    InpRejectCooldownMs       = 1000;      // Pausa apos ordem recusada (ms)
input int    InpMaxCyclesPerMinute     = 60;        // Limite tecnico de ciclos por minuto (0=sem limite)
input int    InpOcoOffsetPts           = 40;        // OCO: distancia das pendentes ao Ask/Bid (pts)
input int    InpOcoRepositionPts       = 15;        // OCO: reposiciona se o preco andar X pts do centro
input int    InpOcoMinModifyMs         = 500;       // OCO: intervalo minimo entre reposicionamentos (ms)
input bool   InpSafeLockAutoResume     = true;      // SAFE_LOCK: retomar sozinho apos conta limpa
input int    InpSafeLockResumeMs       = 5000;      // SAFE_LOCK: espera com a conta limpa antes de retomar (ms)

input group "====== 07 | GESTAO DE RISCO ======"
input double InpLots                   = 0.01;      // Lote fixo por ciclo
input double InpMarginUsePct           = 90.0;      // Usar no maximo X% da margem livre
input int    InpMaxConsecutiveLosses   = 6;         // Perdas seguidas para pausar (0=desat.)
input int    InpLossStreakPauseMin     = 5;         // Pausa apos a sequencia de perdas (min)

input group "====== 08 | STOP LOSS (DESLIGADO POR PADRAO) ======"
input bool   InpUseEmergencySL         = false;     // Stop emergencial no servidor
input int    InpEmergencySLPts         = 1500;      // Distancia do stop emergencial (pts)
input bool   InpUseMaxAdversePts       = false;     // Perda maxima por ciclo em pontos
input int    InpMaxAdversePoints       = 150;       // Perda maxima por ciclo (pts)
input bool   InpUseMaxAdverseMoney     = false;     // Perda maxima por ciclo em dinheiro
input double InpMaxAdverseMoney        = 5.0;       // Perda maxima por ciclo (moeda da conta)

input group "====== 09 | PROFIT: SMART TRAILING ======"
input double InpTrailActivateNet       = 20.0;      // Lucro liquido (pts, ja sem comissao) para armar o trailing
input bool   InpTrailLockBreakeven     = true;      // Ao armar, piso inicial = zero a zero liquido
input double InpTrailMinDistance       = 10.0;      // Distancia minima do trailing (pts)
input double InpTrailKStrong           = 2.5;       // K com impulso forte (x vol micro)
input double InpTrailKWeak             = 1.0;       // K com impulso fraco (x vol micro)
input bool   InpTrailSyncServerSL      = false;     // Copiar o piso protegido para o SL do servidor
input bool   InpUseExhaustionExit      = true;      // Sair por exaustao do impulso
input double InpExhaustionExitScore    = 70.0;      // Score de exaustao que antecipa a saida (0-100)
input double InpExhaustionMinNetPts    = 0.0;       // Exaustao so fecha com lucro liquido >= X pts
input int    InpExhContraTicks         = 4;         // Mudancas contrarias seguidas = nota maxima

input group "====== 10 | GERENCIAMENTO: SAIDA ADAPTATIVA DE PERDA ======"
input bool   InpUseAdaptiveLossExit    = true;      // Sair quando o mercado vira contra com forca
input double InpAdaptiveMinAdversePts  = 15.0;      // Excursao adversa minima para avaliar (pts)
input bool   InpUseStagnationExit      = true;      // Sair por estagnacao (sem progresso)
input int    InpStagnationMs           = 8000;      // Tempo sem armar o trailing para estagnar (ms)
input bool   InpExitOnSpreadBlowout    = false;     // Fechar se o spread explodir com a posicao aberta

input group "====== 11 | LIMITES DIARIOS ======"
input bool   InpUseDailyLoss           = true;      // Limite de perda diaria
input double InpMaxDailyLoss           = 30.0;      // Perda diaria maxima, realizado + flutuante (moeda)
input bool   InpDailyLossClosePosition = true;      // Ao bater o limite, fechar a posicao aberta

input group "====== 13 | TELEMETRIA / CSV ======"
input bool   InpCSVTelemetry           = true;      // Gravar CSV (ciclos + eventos)
input int    InpCsvFlushSec            = 2;         // Gravar o buffer a cada X s (fora do caminho critico)
input double InpLogNearScore           = 55.0;      // Registrar nao-entrada quando o melhor score >= X
input int    InpLogNearMs              = 250;       // Intervalo minimo entre registros de nao-entrada (ms)
input int    InpDebugLevel             = 1;         // Log: 0 = so erros, 1 = eventos, 2 = detalhado

#include <LZ/LZPanelM2Host.mqh>

//+------------------------------------------------------------------+
//| CONSTANTES E ESTRUTURAS                                          |
//+------------------------------------------------------------------+
#define MI_NAME      "XAUUSD_MicroImpulse"
#define MI_VER       "1.00"
#define MI_BUF       8192
#define MI_NWIN      5
#define MI_LAT_N     1024
#define MI_SPR_N     512
#define MI_EVBUF     4096

struct MiFeatures
  {
   bool   valid;
   double mid, bid, ask;
   double spread_pts;
   double disp[MI_NWIN];      // pts
   double vel[MI_NWIN];       // pts/s
   int    n[MI_NWIN];
   double accel;              // pts/s2 (vel janela 3 - vel janela 5)
   double cons;               // [-1,1] na janela 4
   double eff;                // [0,1]  na janela 4
   double vol_micro;          // pts (raiz da soma dos quadrados dos passos)
   double tick_rate;          // mudancas de preco por segundo (1 s)
   int    contra_up_run;      // passos de alta seguidos na ponta
   int    contra_dn_run;      // passos de baixa seguidos na ponta
  };

// janela movel incremental: [tail .. ultimo tick]; passos em MEIOS pontos (inteiros, soma exata)
struct MiWin
  {
   int    win_ms;
   int    min_samples;
   long   tail;
   long   up, dn;
   long   path2;              // soma |passo| em meios pontos
   long   sq4;                // soma passo^2 em (meio ponto)^2
  };

struct MiSignal
  {
   bool   active;
   int    dir;
   double score;
   double expected;
   double cost;
   double price;              // preco de referencia na decisao (Ask compra / Bid venda)
   ulong  msc;                // hora do tick da decisao
   ulong  decision_us;
   string reason;
  };

struct MiCycle
  {
   long   id;
   int    dir;
   double score, expected, cost, spread_sig;
   double req_price, fill_price, entry_slip_pts;
   ulong  pos_ticket, pos_id;
   ulong  signal_msc, open_msc;
   double mfe, mae;           // pts brutos
   double floor_pts;
   int    trail;
   double peak_vel;
   double exit_req_price;
   ulong  exit_req_msc;
   string exit_reason;
   double t2d_us, d2s_us, s2t_ms, close_lat_ms;
   ulong  close_send_us;
   int    reject_count;
   double req_vol, fill_vol;
   ulong  entry_req_id, entry_order, entry_deal;
   ulong  exit_req_id;
  };

//+------------------------------------------------------------------+
//| GLOBAIS                                                          |
//+------------------------------------------------------------------+
CLZM2Host     g_ui;
string        g_sym = "";

// propriedades do simbolo
double        g_point = 0.0, g_tick_size = 0.0, g_tick_value = 0.0, g_pt_value_lot = 0.0;
double        g_vol_min = 0.0, g_vol_max = 0.0, g_vol_step = 0.0;
int           g_digits = 0, g_stops_level = 0, g_freeze_level = 0;
double        g_commission_pts = 0.0;
bool          g_hedging = true;
ENUM_ORDER_TYPE_FILLING g_filling = ORDER_FILLING_FOK;

// buffer circular
ulong         g_t[MI_BUF];
double        g_mid[MI_BUF], g_bid[MI_BUF], g_ask[MI_BUF];
int           g_head = 0, g_count = 0;
ulong         g_last_msc = 0;
int           g_last_msc_skip = 0;
ulong         g_last_tick_local_us = 0;
long          g_seq = 0;                 // ticks aceitos no buffer (o mais novo = g_seq-1)
long          g_step2[MI_BUF];           // passo do mid em meios pontos em relacao ao tick anterior
MiWin         g_win[MI_NWIN + 2];        // 0..4 janelas do score, 5 = vol micro, 6 = taxa de ticks (1 s)
int           g_run_up = 0, g_run_dn = 0;
uint          g_last_flags = 0;
long          g_rejects_total = 0;
ulong         g_cycle_starts[600];       // limite tecnico de ciclos por minuto
int           g_cs_head = 0;
long          g_dup_ticks = 0, g_batch_max = 0, g_ticks_total = 0;

// spreads recentes (mediana adaptativa)
double        g_spr[MI_SPR_N];
int           g_spr_head = 0, g_spr_count = 0;
double        g_spr_median = 0.0;

// estado
ENUM_MI_STATE g_state = ST_DISARMED;
string        g_reason = "INICIO";
MiFeatures    g_f;
double        g_score_buy = 0.0, g_score_sell = 0.0;
double        g_em_buy = 0.0, g_em_sell = 0.0, g_cost_pts = 0.0;
double        g_exh_score = 0.0;
string        g_gate = "INICIO";
MiSignal      g_sig;
MiCycle       g_cyc;
long          g_cycle_seq = 0;
ulong         g_req_id = 0;            // request_id do envio em andamento
ulong         g_req_send_us = 0;
ulong         g_req_msc = 0;           // hora (tick) do envio
ulong         g_cooldown_until = 0;    // hora (tick) para rearmar
ulong         g_reject_until = 0;
ulong         g_safe_clean_since = 0;
ulong         g_last_near_log = 0;
datetime      g_pause_until = 0;
ulong         g_tick_recv_us = 0;

// conexao e trabalho adiado (OnTradeTransaction curto)
bool          g_connected = true;
bool          g_need_reconcile = false;   // reconexao: bloqueia entradas ate reconciliar
bool          g_pending_finalize = false; // posicao rastreada fechou: registrar fora do handler
bool          g_pending_reconcile = false;

// OCO
ulong         g_oco_buy = 0, g_oco_sell = 0;
double        g_oco_center = 0.0;
ulong         g_oco_last_mod = 0;

// diario
int           g_day_key = 0;
double        g_day_net = 0.0;
int           g_day_cycles = 0, g_day_wins = 0, g_loss_streak = 0;
bool          g_daily_locked = false;

// latencias (ultimas MI_LAT_N)
double        g_lat_t2d[MI_LAT_N], g_lat_d2s[MI_LAT_N], g_lat_s2t[MI_LAT_N];
int           g_lat_t2d_n = 0, g_lat_d2s_n = 0, g_lat_s2t_n = 0;
int           g_lat_t2d_h = 0, g_lat_d2s_h = 0, g_lat_s2t_h = 0;
double        g_p95_t2d = 0.0, g_p95_d2s = 0.0, g_p95_s2t = 0.0;

// CSV
string        g_evbuf[MI_EVBUF];
int           g_evn = 0;
long          g_ev_lost = 0;
string        g_cycbuf[256];
int           g_cycn = 0;
ulong         g_last_flush_us = 0;
string        g_dir_files = "XAUUSD_MicroImpulse";

//+------------------------------------------------------------------+
//| UTILITARIOS                                                      |
//+------------------------------------------------------------------+
double Clamp01(const double v) { return (v < 0.0) ? 0.0 : ((v > 1.0) ? 1.0 : v); }

double NormPrice(const double p)
  {
   double ts = (g_tick_size > 0.0) ? g_tick_size : g_point;
   return NormalizeDouble(MathRound(p / ts) * ts, g_digits);
  }

double NormVolume(const double v)
  {
   double st = (g_vol_step > 0.0) ? g_vol_step : 0.01;
   double r  = MathFloor((v + 1e-9) / st) * st;
   if(r < g_vol_min) r = g_vol_min;
   if(r > g_vol_max) r = g_vol_max;
   return NormalizeDouble(r, 2);
  }

int ParseHHMM(const string s)
  {
   string p[];
   if(StringSplit(s, ':', p) < 2) return -1;
   int h = (int)StringToInteger(p[0]), m = (int)StringToInteger(p[1]);
   if(h < 0 || h > 23 || m < 0 || m > 59) return -1;
   return h * 60 + m;
  }

bool InWindow(const int cur, const int a, const int b)
  {
   if(a < 0 || b < 0) return false;
   if(a <= b) return (cur >= a && cur < b);
   return (cur >= a || cur < b);   // cruza a meia-noite
  }

int ServerMinute()
  {
   MqlDateTime t;
   TimeToStruct(TimeTradeServer(), t);
   return t.hour * 60 + t.min;
  }

string StateStr(const ENUM_MI_STATE s)
  {
   switch(s)
     {
      case ST_DISARMED:   return "DISARMED";
      case ST_ARMED:      return "ARMED";
      case ST_ENTRY_SENT: return "ENTRY_SENT";
      case ST_POSITION:   return "POSITION";
      case ST_CLOSE_SENT: return "CLOSE_SENT";
      case ST_RECONCILE:  return "RECONCILE";
      case ST_COOLDOWN:   return "COOLDOWN";
      case ST_SAFE_LOCK:  return "SAFE_LOCK";
     }
   return "?";
  }

string TrailStr(const int t)
  {
   switch(t)
     {
      case TR_OFF:       return "TRAIL_OFF";
      case TR_ARMED:     return "TRAIL_ARMED";
      case TR_EXPANSION: return "TRAIL_EXPANSION";
      case TR_TIGHTEN:   return "TRAIL_TIGHTEN";
     }
   return "?";
  }

ulong NowMsc() { return (g_last_msc > 0) ? g_last_msc : (ulong)TimeCurrent() * 1000ULL; }

void SetState(const ENUM_MI_STATE s, const string why)
  {
   if(s == g_state && why == g_reason) return;
   if(InpDebugLevel >= 2 || (InpDebugLevel >= 1 && s != g_state))
      PrintFormat("%s | STATE %s -> %s | %s", MI_NAME, StateStr(g_state), StateStr(s), why);
   g_state  = s;
   g_reason = why;
  }

void LatPush(double &arr[], int &n, int &h, const double v)
  {
   arr[h] = v;
   h = (h + 1) % MI_LAT_N;
   if(n < MI_LAT_N) n++;
  }

double LatPct(const double &arr[], const int n, const double pct)
  {
   if(n <= 0) return 0.0;
   double tmp[];
   ArrayResize(tmp, n);
   for(int i = 0; i < n; i++) tmp[i] = arr[i];
   ArraySort(tmp);
   int k = (int)MathFloor(pct / 100.0 * (n - 1));
   return tmp[k];
  }

//+------------------------------------------------------------------+
//| TELEMETRIA (buffer em memoria, gravado no OnTimer)               |
//+------------------------------------------------------------------+
string EvHeader()
  {
   return "server_time;tick_msc;local_us;cycle_id;event;state;dir;score_buy;score_sell;expected_buy;expected_sell;"
          "cost_pts;spread_pts;bid;ask;mid;tick_size;point;vel100;vel250;accel;cons;eff;vol_micro;tick_rate;gate;"
          "vel25;vel50;vel500;n25;n50;n100;n250;n500;tick_flags;rejects_total;duplicate_ticks;detail";
  }

void Ev(const string event, const int dir, const string detail)
  {
   if(InpDebugLevel >= 2)
      PrintFormat("%s | %s | dir=%d | %s", MI_NAME, event, dir, detail);
   if(!InpCSVTelemetry) return;
   if(g_evn >= MI_EVBUF) { g_ev_lost++; return; }
   string a1 = StringFormat("%s;%I64u;%I64u;%I64d;%s;%s;%d;%.1f;%.1f;%.1f;%.1f;%.1f;%.1f;%s;%s;%s;%s;%s;",
                            TimeToString(TimeTradeServer(), TIME_DATE | TIME_SECONDS), NowMsc(), GetMicrosecondCount(),
                            g_cyc.id, event, StateStr(g_state), dir, g_score_buy, g_score_sell, g_em_buy, g_em_sell,
                            g_cost_pts, g_f.spread_pts, DoubleToString(g_f.bid, g_digits), DoubleToString(g_f.ask, g_digits),
                            DoubleToString(g_f.mid, g_digits + 1), DoubleToString(g_tick_size, g_digits), DoubleToString(g_point, g_digits));
   string a2 = StringFormat("%.1f;%.1f;%.1f;%.2f;%.2f;%.1f;%.1f;%s;%.1f;%.1f;%.1f;%d;%d;%d;%d;%d;%u;%I64d;%I64d;%s",
                            g_f.vel[2], g_f.vel[3], g_f.accel, g_f.cons, g_f.eff, g_f.vol_micro, g_f.tick_rate, g_gate,
                            g_f.vel[0], g_f.vel[1], g_f.vel[4], g_f.n[0], g_f.n[1], g_f.n[2], g_f.n[3], g_f.n[4],
                            g_last_flags, g_rejects_total, g_dup_ticks, detail);
   g_evbuf[g_evn++] = a1 + a2;
  }

string CycHeader()
  {
   return "cycle_id;symbol;magic;account_mode;build;dir;signal_time;open_time;close_time;score;expected_move_pts;"
          "estimated_cost_pts;spread_at_signal;requested_price;fill_price;entry_slippage_pts;volume;mfe_pts;mae_pts;"
          "trail_state;trail_floor_pts;exit_reason;exit_req_price;exit_price;exit_slippage_pts;gross_pnl;commission;swap;fee;"
          "net_pnl;net_pts;hold_ms;tick_to_decision_us;decision_to_send_us;send_to_transaction_ms;close_latency_ms;rejects;"
          "requested_volume;entry_request_id;entry_order;entry_deal;exit_request_id;exit_deal";
  }

bool CsvAppend(const string file, const string header, const string &lines[], const int n)
  {
   if(n <= 0) return true;
   FolderCreate(g_dir_files, 0);
   int h = FileOpen(file, FILE_READ | FILE_WRITE | FILE_TXT | FILE_ANSI | FILE_SHARE_READ);
   if(h == INVALID_HANDLE)
     {
      PrintFormat("%s | ERRO CSV | %s | err=%d", MI_NAME, file, GetLastError());
      return false;
     }
   if(FileSize(h) == 0) FileWriteString(h, header + "\r\n");
   FileSeek(h, 0, SEEK_END);
   for(int i = 0; i < n; i++) FileWriteString(h, lines[i] + "\r\n");
   FileClose(h);
   return true;
  }

void CsvFlush()
  {
   if(!InpCSVTelemetry) { g_evn = 0; g_cycn = 0; return; }
   MqlDateTime t;
   TimeToStruct(TimeTradeServer(), t);
   string base = StringFormat("%s\\%s_%I64u_", g_dir_files, g_sym, InpMagic);
   if(g_evn > 0)
     {
      string f = base + StringFormat("events_%04d%02d%02d.csv", t.year, t.mon, t.day);
      CsvAppend(f, EvHeader(), g_evbuf, g_evn);
      g_evn = 0;
     }
   if(g_cycn > 0)
     {
      string f = base + StringFormat("cycles_%04d%02d.csv", t.year, t.mon);
      CsvAppend(f, CycHeader(), g_cycbuf, g_cycn);
      g_cycn = 0;
     }
   if(g_ev_lost > 0)
     {
      PrintFormat("%s | AVISO CSV: %I64d eventos descartados (buffer cheio)", MI_NAME, g_ev_lost);
      g_ev_lost = 0;
     }
  }

//+------------------------------------------------------------------+
//| DIAGNOSTICO DO SIMBOLO (OnInit)                                  |
//+------------------------------------------------------------------+
bool LoadSymbolSpec(string &err)
  {
   g_digits       = (int)SymbolInfoInteger(g_sym, SYMBOL_DIGITS);
   g_point        = SymbolInfoDouble(g_sym, SYMBOL_POINT);
   g_tick_size    = SymbolInfoDouble(g_sym, SYMBOL_TRADE_TICK_SIZE);
   g_tick_value   = SymbolInfoDouble(g_sym, SYMBOL_TRADE_TICK_VALUE_LOSS);
   if(g_tick_value <= 0.0) g_tick_value = SymbolInfoDouble(g_sym, SYMBOL_TRADE_TICK_VALUE);
   double tv_profit = SymbolInfoDouble(g_sym, SYMBOL_TRADE_TICK_VALUE_PROFIT);
   double csize   = SymbolInfoDouble(g_sym, SYMBOL_TRADE_CONTRACT_SIZE);
   g_vol_min      = SymbolInfoDouble(g_sym, SYMBOL_VOLUME_MIN);
   g_vol_max      = SymbolInfoDouble(g_sym, SYMBOL_VOLUME_MAX);
   g_vol_step     = SymbolInfoDouble(g_sym, SYMBOL_VOLUME_STEP);
   g_stops_level  = (int)SymbolInfoInteger(g_sym, SYMBOL_TRADE_STOPS_LEVEL);
   g_freeze_level = (int)SymbolInfoInteger(g_sym, SYMBOL_TRADE_FREEZE_LEVEL);
   long exe       = SymbolInfoInteger(g_sym, SYMBOL_TRADE_EXEMODE);
   long tmode     = SymbolInfoInteger(g_sym, SYMBOL_TRADE_MODE);
   long fill      = SymbolInfoInteger(g_sym, SYMBOL_FILLING_MODE);
   bool sprfloat  = (bool)SymbolInfoInteger(g_sym, SYMBOL_SPREAD_FLOAT);
   long spr       = SymbolInfoInteger(g_sym, SYMBOL_SPREAD);

   if((fill & SYMBOL_FILLING_FOK) != 0)      g_filling = ORDER_FILLING_FOK;
   else if((fill & SYMBOL_FILLING_IOC) != 0) g_filling = ORDER_FILLING_IOC;
   else                                      g_filling = ORDER_FILLING_RETURN;

   g_hedging = ((ENUM_ACCOUNT_MARGIN_MODE)AccountInfoInteger(ACCOUNT_MARGIN_MODE) == ACCOUNT_MARGIN_MODE_RETAIL_HEDGING);
   g_pt_value_lot = (g_tick_size > 0.0) ? g_tick_value * g_point / g_tick_size : 0.0;
   g_commission_pts = (g_pt_value_lot > 0.0) ? InpCommissionPerLot / g_pt_value_lot : 0.0;

   string sess = "";
   MqlDateTime t;
   TimeToStruct(TimeTradeServer(), t);
   datetime from, to;
   for(int i = 0; i < 4; i++)
     {
      if(!SymbolInfoSessionTrade(g_sym, (ENUM_DAY_OF_WEEK)t.day_of_week, i, from, to)) break;
      sess += StringFormat("%s-%s ", TimeToString(from, TIME_MINUTES), TimeToString(to, TIME_MINUTES));
     }

   string diag = StringFormat("SIMBOLO %s | digits %d | point %s | tick size %s | tick value perda %.5f lucro %.5f | contrato %.2f | "
                              "valor do ponto por lote %.5f %s | volume min %.2f max %.2f step %.2f | spread %d (%s) | "
                              "stops level %d | freeze level %d | execucao %s | modo %s | filling %s | conta %s | moeda %s | sessoes hoje: %s | "
                              "comissao %.2f/lote = %.1f pts",
                              g_sym, g_digits, DoubleToString(g_point, g_digits), DoubleToString(g_tick_size, g_digits),
                              g_tick_value, tv_profit, csize, g_pt_value_lot, AccountInfoString(ACCOUNT_CURRENCY),
                              g_vol_min, g_vol_max, g_vol_step, (int)spr, sprfloat ? "flutuante" : "fixo",
                              g_stops_level, g_freeze_level, EnumToString((ENUM_SYMBOL_TRADE_EXECUTION)exe),
                              EnumToString((ENUM_SYMBOL_TRADE_MODE)tmode), EnumToString(g_filling),
                              g_hedging ? "HEDGING" : "NETTING", AccountInfoString(ACCOUNT_CURRENCY), sess,
                              InpCommissionPerLot, g_commission_pts);
   PrintFormat("%s | INIT | %s", MI_NAME, diag);
   Ev("INIT_SYMBOL", 0, diag);

   if(g_point <= 0.0)         { err = "SYMBOL_POINT invalido";            return false; }
   if(g_tick_size <= 0.0)     { err = "SYMBOL_TRADE_TICK_SIZE invalido";  return false; }
   if(g_tick_value <= 0.0)    { err = "tick value invalido";              return false; }
   if(g_vol_min <= 0.0 || g_vol_step <= 0.0 || g_vol_max < g_vol_min) { err = "volume min/max/step invalido"; return false; }
   if(tmode == SYMBOL_TRADE_MODE_DISABLED) { err = "negociacao desabilitada no simbolo"; return false; }
   return true;
  }

//+------------------------------------------------------------------+
//| TICK FEED: CopyTicksRange incremental + buffer circular          |
//+------------------------------------------------------------------+
long SeqIdx(const long seq) { return seq % MI_BUF; }

void WinInit(MiWin &w, const int win_ms, const int min_samples)
  {
   w.win_ms = win_ms; w.min_samples = min_samples;
   w.tail = 0; w.up = 0; w.dn = 0; w.path2 = 0; w.sq4 = 0;
  }

void WinAddStep(MiWin &w, const long st)
  {
   if(st > 0) w.up++; else if(st < 0) w.dn++;
   w.path2 += (st >= 0 ? st : -st);
   w.sq4   += st * st;
  }

void WinRemoveStep(MiWin &w, const long st)
  {
   if(st > 0) w.up--; else if(st < 0) w.dn--;
   w.path2 -= (st >= 0 ? st : -st);
   w.sq4   -= st * st;
  }

// avanca a cauda: sai o tick mais antigo enquanto ele estiver fora do tempo E
// a janela ainda tiver mais que o minimo de mudancas. Custo amortizado O(1) por tick.
void WinAdvance(MiWin &w, const long newest)
  {
   ulong tn = g_t[SeqIdx(newest)];
   while(w.tail < newest)
     {
      bool too_old  = (tn - g_t[SeqIdx(w.tail)]) > (ulong)w.win_ms;
      bool too_many = (newest - w.tail) > w.min_samples;
      bool overflow = (newest - w.tail) >= (MI_BUF - 2);
      if(!overflow && !(too_old && too_many)) break;
      WinRemoveStep(w, g_step2[SeqIdx(w.tail + 1)]);
      w.tail++;
     }
  }

void WinsInit()
  {
   WinInit(g_win[0], InpWin1Ms, InpMinWindowSamples);
   WinInit(g_win[1], InpWin2Ms, InpMinWindowSamples);
   WinInit(g_win[2], InpWin3Ms, InpMinWindowSamples);
   WinInit(g_win[3], InpWin4Ms, InpMinWindowSamples);
   WinInit(g_win[4], InpWin5Ms, InpMinWindowSamples);
   WinInit(g_win[5], InpVolWindowMs, 0);
   WinInit(g_win[6], 1000, 0);
   g_seq = 0; g_run_up = 0; g_run_dn = 0;
  }

void PushTick(const MqlTick &tk)
  {
   g_ticks_total++;
   double bid = tk.bid, ask = tk.ask;
   if(bid <= 0.0 || ask <= 0.0 || ask < bid) return;              // G1: cotacao invalida
   if(g_seq > 0)
     {
      long last = SeqIdx(g_seq - 1);
      if(g_bid[last] == bid && g_ask[last] == ask) { g_dup_ticks++; return; }   // repeticao identica
      if((ulong)tk.time_msc < g_t[last]) return;                                 // fora de ordem
     }
   long sq = g_seq;
   long i  = SeqIdx(sq);
   g_t[i]   = (ulong)tk.time_msc;
   g_bid[i] = bid;
   g_ask[i] = ask;
   g_mid[i] = (bid + ask) * 0.5;
   g_last_flags = tk.flags;
   long st = 0;
   if(sq > 0)
      st = (long)MathRound(2.0 * (g_mid[i] - g_mid[SeqIdx(sq - 1)]) / g_point);
   g_step2[i] = st;
   g_seq++;
   g_head = (int)SeqIdx(g_seq);
   if(g_count < MI_BUF) g_count++;

   if(st > 0)      { g_run_up++; g_run_dn = 0; }
   else if(st < 0) { g_run_dn++; g_run_up = 0; }
   for(int w = 0; w < MI_NWIN + 2; w++)
     {
      if(sq > 0) WinAddStep(g_win[w], st);
      WinAdvance(g_win[w], sq);
     }

   double sp = (ask - bid) / g_point;
   g_spr[g_spr_head] = sp;
   g_spr_head = (g_spr_head + 1) % MI_SPR_N;
   if(g_spr_count < MI_SPR_N) g_spr_count++;
  }

void IngestTicks()
  {
   MqlTick batch[];
   int copied = 0;
   if(g_last_msc == 0)
     {
      copied = CopyTicks(g_sym, batch, COPY_TICKS_ALL, 0, 512);
      if(copied <= 0)
        {
         MqlTick cur;
         if(SymbolInfoTick(g_sym, cur) && cur.time_msc > 0)
           {
            PushTick(cur);
            g_last_msc = (ulong)cur.time_msc;
            g_last_msc_skip = 1;
            g_last_tick_local_us = GetMicrosecondCount();
           }
         return;
        }
      for(int i = 0; i < copied; i++) PushTick(batch[i]);
     }
   else
     {
      copied = CopyTicksRange(g_sym, batch, COPY_TICKS_ALL, g_last_msc, 0);
      if(copied <= 0)
        {
         MqlTick cur;
         if(SymbolInfoTick(g_sym, cur) && (ulong)cur.time_msc > g_last_msc)
           {
            PushTick(cur);
            g_last_msc = (ulong)cur.time_msc;
            g_last_msc_skip = 1;
            g_last_tick_local_us = GetMicrosecondCount();
           }
         return;
        }
      int skipped = 0, fresh = 0;
      for(int i = 0; i < copied; i++)
        {
         if((ulong)batch[i].time_msc == g_last_msc && skipped < g_last_msc_skip) { skipped++; continue; }   // borda ja vista
         PushTick(batch[i]);
         fresh++;
        }
      if(fresh > g_batch_max) g_batch_max = fresh;
      if(fresh == 0) return;
     }
   ulong newest = (ulong)batch[copied - 1].time_msc;
   int same = 0;
   for(int i = copied - 1; i >= 0; i--)
     {
      if((ulong)batch[i].time_msc == newest) same++;
      else break;
     }
   g_last_msc      = newest;
   g_last_msc_skip = same;
   g_last_tick_local_us = GetMicrosecondCount();
  }

//+------------------------------------------------------------------+
//| FEATURE ENGINE (le os agregados incrementais: O(1) por tick)     |
//+------------------------------------------------------------------+
void ComputeFeatures()
  {
   g_f.valid = false;
   if(g_seq < MathMax(5, InpMinWindowSamples + 2)) return;
   long   newest = g_seq - 1;
   long   k0     = SeqIdx(newest);
   ulong  now_t  = g_t[k0];
   g_f.bid = g_bid[k0];
   g_f.ask = g_ask[k0];
   g_f.mid = g_mid[k0];
   g_f.spread_pts = (g_f.ask - g_f.bid) / g_point;

   for(int w = 0; w < MI_NWIN; w++)
     {
      long tl = g_win[w].tail;
      long it = SeqIdx(tl);
      g_f.n[w]    = (int)(newest - tl);
      g_f.disp[w] = (g_f.mid - g_mid[it]) / g_point;
      double dt   = (double)(now_t - g_t[it]) / 1000.0;
      if(dt < 0.010) dt = MathMax(0.010, g_win[w].win_ms / 1000.0);   // varias mudancas no mesmo ms
      g_f.vel[w]  = (g_f.n[w] > 0) ? g_f.disp[w] / dt : 0.0;
     }
   double dt_acc = MathMax(0.05, (InpWin5Ms - InpWin3Ms) / 2000.0);
   g_f.accel = (g_f.vel[2] - g_f.vel[4]) / dt_acc;
   long up4 = g_win[3].up, dn4 = g_win[3].dn;
   g_f.cons  = (up4 + dn4 > 0) ? (double)(up4 - dn4) / (double)(up4 + dn4) : 0.0;
   double path4 = g_win[3].path2 / 2.0;
   g_f.eff   = (path4 > 0.0) ? MathAbs(g_f.disp[3]) / path4 : 0.0;
   g_f.vol_micro = MathSqrt((double)g_win[5].sq4) / 2.0;
   g_f.tick_rate = (double)(newest - g_win[6].tail);   // mudancas de preco no ultimo 1 s
   g_f.contra_up_run = g_run_up;
   g_f.contra_dn_run = g_run_dn;
   g_f.valid = true;
  }

//+------------------------------------------------------------------+
//| SCORE, CUSTO E GATES                                             |
//+------------------------------------------------------------------+
double DirScore(const int d)
  {
   if(!g_f.valid) return 0.0;
   double v3 = d * g_f.vel[2];
   double d4 = d * g_f.disp[3];
   double s1 = Clamp01(0.5 * v3 / MathMax(1e-9, InpVelRefPtsSec) + 0.5 * d4 / MathMax(1e-9, InpDispRefPts));
   double s2 = Clamp01(d * g_f.accel / MathMax(1e-9, InpAccelRefPtsSec2));
   if(v3 >= InpVelRefPtsSec) s2 = MathMax(s2, 0.6);          // segue em patamar elevado
   double s3 = Clamp01(d * g_f.cons);
   int ok = 0, tot = 0;
   for(int w = 0; w < MI_NWIN; w++)
     {
      if(g_f.n[w] <= 0) continue;
      tot++;
      if(d * g_f.disp[w] > 0.0) ok++;
     }
   double s4 = (tot > 0) ? (double)ok / tot : 0.0;
   double s5 = Clamp01(1.0 - g_f.spread_pts / MathMax(1e-9, InpSpreadCostCeiling));
   double wsum = InpWeightDispVel + InpWeightAccel + InpWeightConsistency + InpWeightAlignment + InpWeightExecQuality;
   if(wsum <= 0.0) return 0.0;
   return 100.0 * (InpWeightDispVel * s1 + InpWeightAccel * s2 + InpWeightConsistency * s3 +
                   InpWeightAlignment * s4 + InpWeightExecQuality * s5) / wsum;
  }

double ExpectedMove(const int d)
  {
   if(!g_f.valid) return 0.0;
   double v = d * g_f.vel[3];
   if(v <= 0.0) return 0.0;
   return v * InpExpectedMoveHorizonMs / 1000.0 * InpExpectedMoveMult;
  }

// exaustao do impulso a favor da posicao (0-100)
double ExhaustionScore(const int d, const double peak_vel)
  {
   if(!g_f.valid) return 0.0;
   double cur  = d * g_f.vel[2];
   double drop = (peak_vel > 0.0) ? Clamp01(1.0 - cur / peak_vel) : 0.0;
   double cacc = Clamp01(-d * g_f.accel / MathMax(1e-9, InpAccelRefPtsSec2));
   double ineff = (d * g_f.disp[3] < 0.0) ? 1.0 : Clamp01((0.4 - g_f.eff) / 0.4);
   int    run  = (d > 0) ? g_f.contra_dn_run : g_f.contra_up_run;
   double crun = Clamp01((double)run / MathMax(1, InpExhContraTicks));
   return 100.0 * (0.30 * drop + 0.25 * cacc + 0.20 * ineff + 0.25 * crun);
  }

void UpdateSpreadMedian()
  {
   if(g_spr_count <= 0) return;
   double tmp[];
   ArrayResize(tmp, g_spr_count);
   for(int i = 0; i < g_spr_count; i++) tmp[i] = g_spr[i];
   ArraySort(tmp);
   g_spr_median = tmp[g_spr_count / 2];
  }

bool FeedFresh()
  {
   if(g_last_msc == 0) return false;
   if(!MQLInfoInteger(MQL_TESTER) && g_last_tick_local_us > 0 &&
      (GetMicrosecondCount() - g_last_tick_local_us) > (ulong)InpFeedStaleMs * 1000ULL)
      return false;
   return true;
  }

bool SpreadOk(string &why)
  {
   if(g_f.spread_pts > InpSpreadCostCeiling)
     {
      why = StringFormat("SPREAD %.0f > teto %.0f", g_f.spread_pts, InpSpreadCostCeiling);
      return false;
     }
   if(InpSpreadAdaptiveMult > 0.0 && g_spr_median > 0.0 && g_f.spread_pts > InpSpreadAdaptiveMult * g_spr_median)
     {
      why = StringFormat("SPREAD %.0f > %.1fx mediana %.0f", g_f.spread_pts, InpSpreadAdaptiveMult, g_spr_median);
      return false;
     }
   return true;
  }

bool MarketOpen(string &why)
  {
   long tmode = SymbolInfoInteger(g_sym, SYMBOL_TRADE_MODE);
   if(tmode != SYMBOL_TRADE_MODE_FULL)
     {
      why = "MERCADO " + EnumToString((ENUM_SYMBOL_TRADE_MODE)tmode);
      return false;
     }
   if(!TerminalInfoInteger(TERMINAL_TRADE_ALLOWED) || !MQLInfoInteger(MQL_TRADE_ALLOWED))
     {
      why = "ALGO TRADING DESLIGADO";
      return false;
     }
   MqlDateTime t;
   datetime now = TimeTradeServer();
   TimeToStruct(now, t);
   int cur = t.hour * 3600 + t.min * 60 + t.sec;
   datetime from, to;
   bool any = false, inside = false;
   for(int i = 0; i < 8; i++)
     {
      if(!SymbolInfoSessionTrade(g_sym, (ENUM_DAY_OF_WEEK)t.day_of_week, i, from, to)) break;
      any = true;
      int a = (int)(from % 86400), b = (int)(to % 86400);
      if(to - from >= 86400) { inside = true; break; }
      if((a <= b && cur >= a && cur < b) || (a > b && (cur >= a || cur < b))) { inside = true; break; }
     }
   if(any && !inside)
     {
      why = "FORA DA SESSAO DO SIMBOLO";
      return false;
     }
   return true;
  }

bool TimeWindowOk(string &why)
  {
   int cur = ServerMinute();
   if(InpUseSession)
     {
      int a = ParseHHMM(InpSessionStart), b = ParseHHMM(InpSessionEnd);
      if(a >= 0 && b >= 0 && !InWindow(cur, a, b))
        {
         why = "FORA DA JANELA " + InpSessionStart + "-" + InpSessionEnd;
         return false;
        }
     }
   if(StringLen(InpBlockWindows) > 0)
     {
      string parts[];
      int n = StringSplit(InpBlockWindows, ';', parts);
      for(int i = 0; i < n; i++)
        {
         string ab[];
         if(StringSplit(parts[i], '-', ab) != 2) continue;
         int a = ParseHHMM(ab[0]), b = ParseHHMM(ab[1]);
         if(InWindow(cur, a, b))
           {
            why = "JANELA BLOQUEADA " + parts[i];
            return false;
           }
        }
     }
   return true;
  }

bool MarginOk(const int dir, string &why)
  {
   double m = 0.0;
   double px = (dir > 0) ? g_f.ask : g_f.bid;
   if(!OrderCalcMargin(dir > 0 ? ORDER_TYPE_BUY : ORDER_TYPE_SELL, g_sym, NormVolume(InpLots), px, m) || m <= 0.0)
      return true;   // corretora nao informa: a recusa NO_MONEY trata depois
   double free = AccountInfoDouble(ACCOUNT_MARGIN_FREE) * InpMarginUsePct / 100.0;
   if(m > free)
     {
      why = StringFormat("MARGEM %.2f > livre util %.2f", m, free);
      return false;
     }
   return true;
  }

// G1, G4, G5 + horario + pausa (independem da direcao)
bool CommonGates(string &why)
  {
   if(!g_f.valid)           { why = "G1 AMOSTRAS INSUFICIENTES"; return false; }
   if(!FeedFresh())         { why = "G1 FEED OBSOLETO";          return false; }
   if(!g_connected)         { why = "G1 SEM CONEXAO";             return false; }
   if(g_need_reconcile)     { why = "G3 RECONCILIANDO APOS RECONEXAO"; return false; }
   if(g_ui.Paused())        { why = "PAUSADO PELO USUARIO";      return false; }
   if(g_daily_locked)       { why = "G4 LIMITE DIARIO";          return false; }
   if(g_pause_until > TimeTradeServer()) { why = "G4 PAUSA POR PERDAS SEGUIDAS"; return false; }
   if(NowMsc() < g_reject_until)         { why = "PAUSA APOS RECUSA";            return false; }
   if(InpMaxCyclesPerMinute > 0)
     {
      ulong now = NowMsc();
      int c = 0;
      for(int i = 0; i < ArraySize(g_cycle_starts); i++)
         if(g_cycle_starts[i] > 0 && now - g_cycle_starts[i] < 60000) c++;
      if(c >= InpMaxCyclesPerMinute) { why = StringFormat("LIMITE %d CICLOS/MIN", InpMaxCyclesPerMinute); return false; }
     }
   string w = "";
   if(!MarketOpen(w))       { why = "G5 " + w; return false; }
   if(!TimeWindowOk(w))     { why = w;         return false; }
   if(!SpreadOk(w))         { why = "G2 " + w; return false; }
   return true;
  }

//+------------------------------------------------------------------+
//| EXECUCAO                                                         |
//+------------------------------------------------------------------+
bool SendRequest(MqlTradeRequest &req, MqlTradeResult &res)
  {
   ZeroMemory(res);
   bool ok = InpUseAsync ? OrderSendAsync(req, res) : OrderSend(req, res);
   return ok;
  }

bool IsSendOk(const uint rc)
  {
   return (rc == TRADE_RETCODE_DONE || rc == TRADE_RETCODE_DONE_PARTIAL || rc == TRADE_RETCODE_PLACED);
  }

bool SendMarketEntry(const int dir, const string reason)
  {
   MqlTradeRequest req;
   MqlTradeResult  res;
   ZeroMemory(req);
   req.action       = TRADE_ACTION_DEAL;
   req.symbol       = g_sym;
   req.volume       = NormVolume(InpLots);
   req.type         = (dir > 0) ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
   req.price        = (dir > 0) ? g_f.ask : g_f.bid;
   req.deviation    = (ulong)MathMax(0, InpMaxSlippagePts);
   req.magic        = InpMagic;
   req.type_filling = g_filling;
   req.comment      = InpComment + (dir > 0 ? "_B" : "_S");
   if(InpUseEmergencySL && InpEmergencySLPts > 0)
      req.sl = NormPrice(dir > 0 ? g_f.bid - InpEmergencySLPts * g_point : g_f.ask + InpEmergencySLPts * g_point);

   g_cyc.d2s_us = (double)(GetMicrosecondCount() - g_sig.decision_us);
   g_req_send_us = GetMicrosecondCount();
   g_req_msc     = NowMsc();
   bool ok = SendRequest(req, res);
   uint rc = res.retcode;
   if(!ok || !IsSendOk(rc))
     {
      g_cyc.reject_count++;
      g_rejects_total++;
      Ev("ENTRY_REJECTED", dir, StringFormat("%s | retcode %u %s | err %d", reason, rc, res.comment, GetLastError()));
      PrintFormat("%s | ENTRY_REJECTED | dir %d | retcode %u | %s", MI_NAME, dir, rc, res.comment);
      return false;
     }
   g_req_id = res.request_id;
   g_cyc.req_price    = req.price;
   g_cyc.req_vol      = req.volume;
   g_cyc.entry_req_id = res.request_id;
   g_cyc.entry_order  = res.order;
   g_cycle_starts[g_cs_head] = NowMsc();
   g_cs_head = (g_cs_head + 1) % ArraySize(g_cycle_starts);
   LatPush(g_lat_d2s, g_lat_d2s_n, g_lat_d2s_h, g_cyc.d2s_us);
   Ev("ENTRY_SENT", dir, StringFormat("%s | req %I64u | preco %s | vol %.2f | %s", reason, g_req_id,
                                      DoubleToString(req.price, g_digits), req.volume, InpUseAsync ? "async" : "sync"));
   if(!InpUseAsync && res.deal > 0)
     {
      g_cyc.s2t_ms = (double)(GetMicrosecondCount() - g_req_send_us) / 1000.0;
      LatPush(g_lat_s2t, g_lat_s2t_n, g_lat_s2t_h, g_cyc.s2t_ms);
     }
   return true;
  }

bool SendClose(const string reason)
  {
   if(g_cyc.pos_ticket == 0 || !PositionSelectByTicket(g_cyc.pos_ticket)) return false;
   MqlTradeRequest req;
   MqlTradeResult  res;
   ZeroMemory(req);
   long ptype = PositionGetInteger(POSITION_TYPE);
   req.action       = TRADE_ACTION_DEAL;
   req.symbol       = g_sym;
   req.position     = g_cyc.pos_ticket;
   req.volume       = PositionGetDouble(POSITION_VOLUME);
   req.type         = (ptype == POSITION_TYPE_BUY) ? ORDER_TYPE_SELL : ORDER_TYPE_BUY;
   req.price        = (ptype == POSITION_TYPE_BUY) ? g_f.bid : g_f.ask;
   req.deviation    = (ulong)MathMax(0, InpMaxSlippagePts);
   req.magic        = InpMagic;
   req.type_filling = g_filling;
   req.comment      = InpComment + "_X";

   g_cyc.exit_reason    = reason;
   g_cyc.exit_req_price = req.price;
   g_cyc.exit_req_msc   = NowMsc();
   g_cyc.close_send_us  = GetMicrosecondCount();
   bool ok = SendRequest(req, res);
   uint rc = res.retcode;
   if(!ok || !IsSendOk(rc))
     {
      g_rejects_total++;
      Ev("CLOSE_REJECTED", g_cyc.dir, StringFormat("%s | retcode %u %s", reason, rc, res.comment));
      PrintFormat("%s | CLOSE_REJECTED | %s | retcode %u | %s", MI_NAME, reason, rc, res.comment);
      return false;
     }
   g_req_id  = res.request_id;
   g_req_msc = NowMsc();
   g_cyc.exit_req_id = res.request_id;
   Ev("CLOSE_SENT", g_cyc.dir, StringFormat("%s | req %I64u | preco %s | MFE %.1f MAE %.1f piso %.1f", reason, g_req_id,
                                            DoubleToString(req.price, g_digits), g_cyc.mfe, g_cyc.mae, g_cyc.floor_pts));
   SetState(ST_CLOSE_SENT, reason);
   return true;
  }

bool DeleteOrder(const ulong ticket, const string why)
  {
   if(ticket == 0 || !OrderSelect(ticket)) return false;
   MqlTradeRequest req;
   MqlTradeResult  res;
   ZeroMemory(req);
   req.action = TRADE_ACTION_REMOVE;
   req.order  = ticket;
   bool ok = SendRequest(req, res);
   Ev("OCO_CANCEL", 0, StringFormat("%I64u | %s | retcode %u", ticket, why, res.retcode));
   return ok && IsSendOk(res.retcode);
  }

bool ModifyPositionSL(const double sl)
  {
   if(g_cyc.pos_ticket == 0 || !PositionSelectByTicket(g_cyc.pos_ticket)) return false;
   MqlTradeRequest req;
   MqlTradeResult  res;
   ZeroMemory(req);
   req.action   = TRADE_ACTION_SLTP;
   req.symbol   = g_sym;
   req.position = g_cyc.pos_ticket;
   req.sl       = NormPrice(sl);
   req.tp       = PositionGetDouble(POSITION_TP);
   req.magic    = InpMagic;
   bool ok = SendRequest(req, res);
   if(!ok || !IsSendOk(res.retcode))
     {
      Ev("SL_SYNC_FAIL", g_cyc.dir, StringFormat("sl %s | retcode %u", DoubleToString(req.sl, g_digits), res.retcode));
      return false;
     }
   return true;
  }

//+------------------------------------------------------------------+
//| CONTA: contagem de posicoes/ordens do EA (reconciliacao)         |
//+------------------------------------------------------------------+
int CountOwnPositions(ulong &first_ticket, ulong &last_ticket, int &dir_first)
  {
   int n = 0;
   long tmin = LONG_MAX, tmax = -1;
   first_ticket = 0; last_ticket = 0; dir_first = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong tk = PositionGetTicket(i);
      if(tk == 0 || !PositionSelectByTicket(tk)) continue;
      if(PositionGetString(POSITION_SYMBOL) != g_sym) continue;
      if((ulong)PositionGetInteger(POSITION_MAGIC) != InpMagic) continue;
      n++;
      long t = PositionGetInteger(POSITION_TIME_MSC);
      if(t < tmin) { tmin = t; first_ticket = tk; dir_first = (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY) ? 1 : -1; }
      if(t > tmax) { tmax = t; last_ticket = tk; }
     }
   return n;
  }

int CountOwnOrders(ulong &buy_stop, ulong &sell_stop, int &others)
  {
   int n = 0;
   buy_stop = 0; sell_stop = 0; others = 0;
   for(int i = OrdersTotal() - 1; i >= 0; i--)
     {
      ulong tk = OrderGetTicket(i);
      if(tk == 0 || !OrderSelect(tk)) continue;
      if(OrderGetString(ORDER_SYMBOL) != g_sym) continue;
      if((ulong)OrderGetInteger(ORDER_MAGIC) != InpMagic) continue;
      n++;
      long ty = OrderGetInteger(ORDER_TYPE);
      if(ty == ORDER_TYPE_BUY_STOP && buy_stop == 0)        buy_stop = tk;
      else if(ty == ORDER_TYPE_SELL_STOP && sell_stop == 0) sell_stop = tk;
      else others++;
     }
   return n;
  }

void ClosePositionTicket(const ulong tk, const string why)
  {
   if(!PositionSelectByTicket(tk)) return;
   MqlTradeRequest req;
   MqlTradeResult  res;
   ZeroMemory(req);
   long ptype = PositionGetInteger(POSITION_TYPE);
   req.action       = TRADE_ACTION_DEAL;
   req.symbol       = g_sym;
   req.position     = tk;
   req.volume       = PositionGetDouble(POSITION_VOLUME);
   req.type         = (ptype == POSITION_TYPE_BUY) ? ORDER_TYPE_SELL : ORDER_TYPE_BUY;
   req.price        = (ptype == POSITION_TYPE_BUY) ? SymbolInfoDouble(g_sym, SYMBOL_BID) : SymbolInfoDouble(g_sym, SYMBOL_ASK);
   req.deviation    = (ulong)MathMax(0, InpMaxSlippagePts);
   req.magic        = InpMagic;
   req.type_filling = g_filling;
   req.comment      = InpComment + "_SAFE";
   bool ok = SendRequest(req, res);
   Ev("SAFE_LOCK_CLOSE", 0, StringFormat("%I64u | %s | retcode %u", tk, why, res.retcode));
   PrintFormat("%s | SAFE_LOCK_CLOSE | %I64u | %s | retcode %u", MI_NAME, tk, why, res.retcode);
  }

void EnterSafeLock(const string why)
  {
   if(g_state != ST_SAFE_LOCK)
     {
      PrintFormat("%s | SAFE_LOCK | %s", MI_NAME, why);
      Alert(MI_NAME, " SAFE_LOCK: ", why);
      Ev("SAFE_LOCK", 0, why);
     }
   g_safe_clean_since = 0;
   SetState(ST_SAFE_LOCK, why);
  }

//+------------------------------------------------------------------+
//| CICLO: abertura, fechamento e registro                           |
//+------------------------------------------------------------------+
void ResetCycle()
  {
   ZeroMemory(g_cyc);
   g_cyc.exit_reason = "";
  }

void StartCycleFromSignal()
  {
   ResetCycle();
   g_cycle_seq++;
   g_cyc.id         = g_cycle_seq;
   g_cyc.dir        = g_sig.dir;
   g_cyc.score      = g_sig.score;
   g_cyc.expected   = g_sig.expected;
   g_cyc.cost       = g_sig.cost;
   g_cyc.spread_sig = g_f.spread_pts;
   g_cyc.signal_msc = g_sig.msc;
   g_cyc.t2d_us     = (double)(g_sig.decision_us - g_tick_recv_us);
  }

// posicao confirmada (deal IN ou reconciliacao)
// sobra de ordem de entrada (fill parcial com filling RETURN): cancela
void CancelResidualEntryOrders()
  {
   for(int i = OrdersTotal() - 1; i >= 0; i--)
     {
      ulong tk = OrderGetTicket(i);
      if(tk == 0 || !OrderSelect(tk)) continue;
      if(OrderGetString(ORDER_SYMBOL) != g_sym) continue;
      if((ulong)OrderGetInteger(ORDER_MAGIC) != InpMagic) continue;
      long ty = OrderGetInteger(ORDER_TYPE);
      if(ty == ORDER_TYPE_BUY || ty == ORDER_TYPE_SELL || ty == ORDER_TYPE_BUY_LIMIT || ty == ORDER_TYPE_SELL_LIMIT)
         DeleteOrder(tk, "SOBRA_FILL_PARCIAL");
     }
  }

void OnPositionConfirmed(const ulong pos_ticket, const string src, const ulong deal = 0)
  {
   if(!PositionSelectByTicket(pos_ticket)) return;
   int dir = (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY) ? 1 : -1;
   if(g_cyc.id == 0)
     {
      // posicao adotada (recarga do EA ou OCO): cria o ciclo agora
      g_cycle_seq++;
      g_cyc.id = g_cycle_seq;
      g_cyc.signal_msc = NowMsc();
     }
   if(g_cyc.dir == 0) g_cyc.dir = dir;
   if(g_cyc.dir != dir)
     {
      EnterSafeLock(StringFormat("DIRECAO DA POSICAO (%d) DIFERENTE DO SINAL (%d)", dir, g_cyc.dir));
      return;
     }
   g_cyc.pos_ticket = pos_ticket;
   g_cyc.pos_id     = (ulong)PositionGetInteger(POSITION_IDENTIFIER);
   g_cyc.fill_price = PositionGetDouble(POSITION_PRICE_OPEN);
   g_cyc.open_msc   = (ulong)PositionGetInteger(POSITION_TIME_MSC);
   if(g_cyc.req_price > 0.0)
      g_cyc.entry_slip_pts = dir * (g_cyc.fill_price - g_cyc.req_price) / g_point;   // + = pior
   g_cyc.fill_vol  = PositionGetDouble(POSITION_VOLUME);
   if(deal > 0) g_cyc.entry_deal = deal;
   g_cyc.trail     = TR_OFF;
   g_cyc.floor_pts = -DBL_MAX;
   g_cyc.mfe = 0.0; g_cyc.mae = 0.0;
   g_cyc.peak_vel = MathMax(0.0, dir * g_f.vel[2]);
   g_req_id = 0;
   SetState(ST_POSITION, "POSICAO " + (dir > 0 ? "COMPRADA" : "VENDIDA"));
   Ev("POSITION_OPEN", dir, StringFormat("%s | ticket %I64u | fill %s | slip %.1f pts | score %.1f | esperado %.1f | custo %.1f",
                                         src, pos_ticket, DoubleToString(g_cyc.fill_price, g_digits), g_cyc.entry_slip_pts,
                                         g_cyc.score, g_cyc.expected, g_cyc.cost));

   // execucao parcial: segue com o volume executado e cancela a sobra pendente da ordem de entrada
   if(g_cyc.req_vol > 0.0 && g_cyc.fill_vol < g_cyc.req_vol - 1e-9)
     {
      Ev("PARTIAL_FILL", dir, StringFormat("executado %.2f de %.2f | segue com o executado", g_cyc.fill_vol, g_cyc.req_vol));
      PrintFormat("%s | PARTIAL_FILL | %.2f de %.2f", MI_NAME, g_cyc.fill_vol, g_cyc.req_vol);
      CancelResidualEntryOrders();
     }

   // OCO: cancela o lado oposto (o estado so fica limpo apos a reconciliacao)
   if(InpEntryMode == MI_SERVER_OCO)
     {
      ulong bs, ss; int oth;
      CountOwnOrders(bs, ss, oth);
      if(bs > 0) DeleteOrder(bs, "OCO_POSICAO_ABERTA");
      if(ss > 0) DeleteOrder(ss, "OCO_POSICAO_ABERTA");
      g_oco_buy = 0; g_oco_sell = 0;
     }
  }

string ExitReasonFromDeal(const long reason)
  {
   switch((ENUM_DEAL_REASON)reason)
     {
      case DEAL_REASON_SL:     return "EMERGENCY_SL";
      case DEAL_REASON_TP:     return "BROKER_TP";
      case DEAL_REASON_SO:     return "STOP_OUT";
      case DEAL_REASON_CLIENT: return "MANUAL_CLOSE";
      case DEAL_REASON_MOBILE: return "MANUAL_CLOSE";
      case DEAL_REASON_WEB:    return "MANUAL_CLOSE";
      default: break;
     }
   return "EXTERNAL_CLOSE";
  }

void FinalizeCycle()
  {
   if(g_cyc.pos_id == 0) { ResetCycle(); return; }
   double gross = 0.0, comm = 0.0, swp = 0.0, fee = 0.0, vol = 0.0, exit_px = 0.0;
   ulong  close_msc = 0, exit_deal = 0;
   long   last_reason = -1;
   if(HistorySelectByPosition(g_cyc.pos_id))
     {
      int n = HistoryDealsTotal();
      for(int i = 0; i < n; i++)
        {
         ulong d = HistoryDealGetTicket(i);
         if(d == 0) continue;
         gross += HistoryDealGetDouble(d, DEAL_PROFIT);
         comm  += HistoryDealGetDouble(d, DEAL_COMMISSION);
         swp   += HistoryDealGetDouble(d, DEAL_SWAP);
         fee   += HistoryDealGetDouble(d, DEAL_FEE);
         long en = HistoryDealGetInteger(d, DEAL_ENTRY);
         if(en == DEAL_ENTRY_IN) vol += HistoryDealGetDouble(d, DEAL_VOLUME);
         if(en == DEAL_ENTRY_OUT || en == DEAL_ENTRY_INOUT || en == DEAL_ENTRY_OUT_BY)
           {
            exit_px     = HistoryDealGetDouble(d, DEAL_PRICE);
            close_msc   = (ulong)HistoryDealGetInteger(d, DEAL_TIME_MSC);
            last_reason = HistoryDealGetInteger(d, DEAL_REASON);
            exit_deal   = d;
           }
        }
     }
   double net = gross + comm + swp + fee;
   if(g_cyc.exit_reason == "")
      g_cyc.exit_reason = (last_reason >= 0) ? ExitReasonFromDeal(last_reason) : "EXTERNAL_CLOSE";
   double exit_slip = 0.0;
   if(g_cyc.exit_req_price > 0.0 && exit_px > 0.0)
      exit_slip = -g_cyc.dir * (exit_px - g_cyc.exit_req_price) / g_point;   // + = pior
   if(g_cyc.close_send_us > 0)
      g_cyc.close_lat_ms = (double)(GetMicrosecondCount() - g_cyc.close_send_us) / 1000.0;
   double net_pts = (g_pt_value_lot > 0.0 && vol > 0.0) ? net / (g_pt_value_lot * vol) : 0.0;
   ulong hold = (close_msc > g_cyc.open_msc) ? close_msc - g_cyc.open_msc : 0;

   // diario
   g_day_net += net;
   g_day_cycles++;
   if(net > 0.0) { g_day_wins++; g_loss_streak = 0; }
   else if(net < 0.0) g_loss_streak++;
   if(InpMaxConsecutiveLosses > 0 && g_loss_streak >= InpMaxConsecutiveLosses)
     {
      g_pause_until = TimeTradeServer() + InpLossStreakPauseMin * 60;
      g_loss_streak = 0;
      Ev("RISK_PAUSE", 0, StringFormat("%d perdas seguidas | pausa %d min", InpMaxConsecutiveLosses, InpLossStreakPauseMin));
      PrintFormat("%s | RISK_PAUSE | %d perdas seguidas | pausa ate %s", MI_NAME, InpMaxConsecutiveLosses,
                  TimeToString(g_pause_until, TIME_MINUTES | TIME_SECONDS));
     }

   string row = StringFormat("%I64d;%s;%I64u;%s;%s;%s;%s;%s;%s;%.1f;%.1f;%.1f;%.1f;%s;%s;%.1f;%.2f;%.1f;%.1f;%s;%.1f;%s;%s;%s;%.1f;%.2f;%.2f;%.2f;%.2f;%.2f;%.1f;%I64u;%.0f;%.0f;%.1f;%.1f;%d",
                             g_cyc.id, g_sym, InpMagic, g_hedging ? "HEDGING" : "NETTING", MI_VER, g_cyc.dir > 0 ? "BUY" : "SELL",
                             TimeToString((datetime)(g_cyc.signal_msc / 1000), TIME_DATE | TIME_SECONDS) + StringFormat(".%03I64u", g_cyc.signal_msc % 1000),
                             TimeToString((datetime)(g_cyc.open_msc / 1000), TIME_DATE | TIME_SECONDS) + StringFormat(".%03I64u", g_cyc.open_msc % 1000),
                             TimeToString((datetime)(close_msc / 1000), TIME_DATE | TIME_SECONDS) + StringFormat(".%03I64u", close_msc % 1000),
                             g_cyc.score, g_cyc.expected, g_cyc.cost, g_cyc.spread_sig,
                             DoubleToString(g_cyc.req_price, g_digits), DoubleToString(g_cyc.fill_price, g_digits), g_cyc.entry_slip_pts, vol,
                             g_cyc.mfe, g_cyc.mae, TrailStr(g_cyc.trail), (g_cyc.floor_pts > -1e9 ? g_cyc.floor_pts : 0.0), g_cyc.exit_reason,
                             DoubleToString(g_cyc.exit_req_price, g_digits), DoubleToString(exit_px, g_digits), exit_slip,
                             gross, comm, swp, fee, net, net_pts, hold, g_cyc.t2d_us, g_cyc.d2s_us, g_cyc.s2t_ms, g_cyc.close_lat_ms,
                             g_cyc.reject_count);
   row += StringFormat(";%.2f;%I64u;%I64u;%I64u;%I64u;%I64u", g_cyc.req_vol, g_cyc.entry_req_id, g_cyc.entry_order,
                       g_cyc.entry_deal, g_cyc.exit_req_id, exit_deal);
   if(InpCSVTelemetry && g_cycn < ArraySize(g_cycbuf)) g_cycbuf[g_cycn++] = row;
   Ev("POSITION_CLOSED", g_cyc.dir, StringFormat("%s | liquido %.2f (%.1f pts) | bruto %.2f | comissao %.2f | MFE %.1f MAE %.1f | %I64u ms",
                                                 g_cyc.exit_reason, net, net_pts, gross, comm, g_cyc.mfe, g_cyc.mae, hold));
   if(InpDebugLevel >= 1)
      PrintFormat("%s | CICLO %I64d %s | %s | liquido %.2f (%.1f pts) | MFE %.1f MAE %.1f | %I64u ms",
                  MI_NAME, g_cyc.id, g_cyc.dir > 0 ? "BUY" : "SELL", g_cyc.exit_reason, net, net_pts, g_cyc.mfe, g_cyc.mae, hold);
   ResetCycle();
   g_req_id = 0;
   g_cooldown_until = NowMsc() + (ulong)MathMax(0, InpRearmDelayMs);
   SetState(ST_RECONCILE, "FECHAMENTO CONFIRMADO");
  }

//+------------------------------------------------------------------+
//| LIMITE DIARIO                                                    |
//+------------------------------------------------------------------+
int DayKey()
  {
   MqlDateTime t;
   TimeToStruct(TimeTradeServer(), t);
   return t.year * 10000 + t.mon * 100 + t.day;
  }

void LoadDayFromHistory()
  {
   g_day_net = 0.0; g_day_cycles = 0; g_day_wins = 0;
   MqlDateTime t;
   TimeToStruct(TimeTradeServer(), t);
   t.hour = 0; t.min = 0; t.sec = 0;
   datetime d0 = StructToTime(t);
   if(!HistorySelect(d0, TimeTradeServer() + 60)) return;
   int n = HistoryDealsTotal();
   for(int i = 0; i < n; i++)
     {
      ulong d = HistoryDealGetTicket(i);
      if(d == 0) continue;
      if(HistoryDealGetString(d, DEAL_SYMBOL) != g_sym) continue;
      if((ulong)HistoryDealGetInteger(d, DEAL_MAGIC) != InpMagic) continue;
      double v = HistoryDealGetDouble(d, DEAL_PROFIT) + HistoryDealGetDouble(d, DEAL_COMMISSION) +
                 HistoryDealGetDouble(d, DEAL_SWAP) + HistoryDealGetDouble(d, DEAL_FEE);
      g_day_net += v;
      long en = HistoryDealGetInteger(d, DEAL_ENTRY);
      if(en == DEAL_ENTRY_OUT || en == DEAL_ENTRY_INOUT || en == DEAL_ENTRY_OUT_BY)
        {
         g_day_cycles++;
         if(HistoryDealGetDouble(d, DEAL_PROFIT) > 0.0) g_day_wins++;
        }
     }
  }

void CheckNewDay()
  {
   int k = DayKey();
   if(k == g_day_key) return;
   bool first = (g_day_key == 0);
   g_day_key = k;
   if(first) LoadDayFromHistory();
   else { g_day_net = 0.0; g_day_cycles = 0; g_day_wins = 0; }
   g_daily_locked = false;
   g_loss_streak  = 0;
   if(!first) Ev("NEW_DAY", 0, StringFormat("dia %d", k));
  }

double FloatingMoney()
  {
   if(g_cyc.pos_ticket == 0 || !PositionSelectByTicket(g_cyc.pos_ticket)) return 0.0;
   return PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP);
  }

void CheckDailyLimit()
  {
   if(!InpUseDailyLoss || InpMaxDailyLoss <= 0.0 || g_daily_locked) return;
   double tot = g_day_net + FloatingMoney();
   if(tot <= -InpMaxDailyLoss)
     {
      g_daily_locked = true;
      PrintFormat("%s | DAILY_RISK_LOCK | dia %.2f (realizado %.2f) <= -%.2f", MI_NAME, tot, g_day_net, InpMaxDailyLoss);
      Ev("DAILY_RISK_LOCK", 0, StringFormat("dia %.2f <= -%.2f", tot, InpMaxDailyLoss));
     }
  }

//+------------------------------------------------------------------+
//| GESTAO DA POSICAO: Smart Trailing, exaustao, perda adaptativa    |
//+------------------------------------------------------------------+
void ManagePosition()
  {
   if(g_cyc.pos_ticket == 0 || !PositionSelectByTicket(g_cyc.pos_ticket)) return;
   int    d      = g_cyc.dir;
   double open   = PositionGetDouble(POSITION_PRICE_OPEN);
   double exit_p = (d > 0) ? g_f.bid : g_f.ask;
   double gross  = d * (exit_p - open) / g_point;     // pts, ja com o spread
   double net    = gross - g_commission_pts;
   if(gross > g_cyc.mfe) g_cyc.mfe = gross;
   if(gross < g_cyc.mae) g_cyc.mae = gross;
   double v = d * g_f.vel[2];
   if(v > g_cyc.peak_vel) g_cyc.peak_vel = v;
   ulong  now  = NowMsc();
   ulong  held = (now > g_cyc.open_msc) ? now - g_cyc.open_msc : 0;
   double own  = (d > 0) ? g_score_buy : g_score_sell;
   double opp  = (d > 0) ? g_score_sell : g_score_buy;
   double oppMin = (d > 0) ? InpScoreSellMin : InpScoreBuyMin;
   double ownMin = (d > 0) ? InpScoreBuyMin : InpScoreSellMin;
   g_exh_score = ExhaustionScore(d, g_cyc.peak_vel);

   // 1. limite diario (prioridade sobre score)
   if(g_daily_locked && InpDailyLossClosePosition) { SendClose("DAILY_RISK_LOCK"); return; }

   // 2. stops por ciclo (menu 08, desligados por padrao)
   if(InpUseMaxAdversePts && InpMaxAdversePoints > 0 && gross <= -InpMaxAdversePoints) { SendClose("ADAPTIVE_MAX_LOSS"); return; }
   if(InpUseMaxAdverseMoney && InpMaxAdverseMoney > 0.0 &&
      (PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP)) <= -InpMaxAdverseMoney) { SendClose("ADAPTIVE_MAX_LOSS"); return; }

   // 3. fim da janela de operacao
   if(InpCloseAtSessionEnd)
     {
      string w = "";
      if(!TimeWindowOk(w)) { SendClose("SESSION_END"); return; }
     }

   // 4. spread explodiu durante a posicao
   if(InpExitOnSpreadBlowout)
     {
      string w = "";
      if(!SpreadOk(w)) { SendClose("SPREAD_BLOWOUT"); return; }
     }

   // 5. Smart Trailing (piso monotonico)
   if(g_cyc.trail == TR_OFF && net >= InpTrailActivateNet)
     {
      g_cyc.trail = TR_ARMED;
      if(InpTrailLockBreakeven) g_cyc.floor_pts = MathMax(g_cyc.floor_pts, g_commission_pts);
      Ev("TRAIL_ARMED", d, StringFormat("liquido %.1f pts | piso %.1f", net, g_cyc.floor_pts));
     }
   if(g_cyc.trail != TR_OFF)
     {
      double K;
      int    st;
      if(own >= ownMin && v >= InpVelRefPtsSec * 0.5) { K = InpTrailKStrong; st = TR_EXPANSION; }
      else if(g_exh_score >= 50.0)                    { K = InpTrailKWeak;   st = TR_TIGHTEN; }
      else { K = InpTrailKWeak + (InpTrailKStrong - InpTrailKWeak) * Clamp01(own / 100.0); st = TR_ARMED; }
      double dtrail = MathMax(InpTrailMinDistance, K * g_f.vol_micro);
      double cand   = g_cyc.mfe - dtrail;
      if(cand > g_cyc.floor_pts)
        {
         double old = g_cyc.floor_pts;
         g_cyc.floor_pts = cand;                                   // nunca volta para tras
         if(InpDebugLevel >= 2 || cand - old >= 5.0)
            Ev("TRAIL_FLOOR", d, StringFormat("%s | MFE %.1f | D %.1f | piso %.1f", TrailStr(st), g_cyc.mfe, dtrail, g_cyc.floor_pts));
         if(InpTrailSyncServerSL)
           {
            double sl = (d > 0) ? open + g_cyc.floor_pts * g_point : open - g_cyc.floor_pts * g_point;
            double mind = (MathMax(g_stops_level, g_freeze_level) + 1) * g_point;
            if((d > 0 && sl < g_f.bid - mind) || (d < 0 && sl > g_f.ask + mind))
               ModifyPositionSL(sl);
           }
        }
      g_cyc.trail = st;
      if(gross <= g_cyc.floor_pts) { SendClose("TRAIL_RETRACE"); return; }
     }

   // 6. exaustao do impulso (antes do recuo maximo)
   if(InpUseExhaustionExit && g_exh_score >= InpExhaustionExitScore && net >= InpExhaustionMinNetPts && gross > 0.0)
     {
      SendClose("MOMENTUM_EXHAUSTION");
      return;
     }

   // 7. saida adaptativa de perda
   if(InpUseAdaptiveLossExit && gross <= -InpAdaptiveMinAdversePts)
     {
      bool contra_acc = (-d * g_f.accel >= InpAccelRefPtsSec2 && -d * g_f.vel[2] >= InpVelRefPtsSec * 0.5);
      bool contra_scr = (opp >= oppMin);
      if(contra_acc || contra_scr)
        {
         SendClose(contra_acc ? "ADVERSE_ACCELERATION" : "ADAPTIVE_LOSS_PRESSURE");
         return;
        }
     }

   // 8. estagnacao: nao armou o trailing no tempo e o impulso sumiu
   if(InpUseStagnationExit && InpStagnationMs > 0 && g_cyc.trail == TR_OFF && held >= (ulong)InpStagnationMs && own < ownMin * 0.6)
     {
      SendClose("STAGNATION_TIMEOUT");
      return;
     }
  }

//+------------------------------------------------------------------+
//| ENTRADA: virtual e OCO                                           |
//+------------------------------------------------------------------+
void LogNoEntry(const string why)
  {
   double best = MathMax(g_score_buy, g_score_sell);
   if(best < InpLogNearScore) return;
   ulong now = NowMsc();
   if(now - g_last_near_log < (ulong)MathMax(0, InpLogNearMs)) return;
   g_last_near_log = now;
   Ev("NO_ENTRY", g_score_buy >= g_score_sell ? 1 : -1, why);
  }

void EvaluateVirtual()
  {
   string why = "";
   if(!CommonGates(why)) { g_gate = why; LogNoEntry(why); return; }

   // sinal pendente (envio anterior recusado por preco): expira ou cancela por perseguicao (8.3)
   ulong now = NowMsc();
   if(g_sig.active)
     {
      double ref   = (g_sig.dir > 0) ? g_f.ask : g_f.bid;
      double moved = g_sig.dir * (ref - g_sig.price) / g_point;
      if(now - g_sig.msc > (ulong)MathMax(0, InpSignalExpireMs))
        { Ev("SIGNAL_EXPIRED", g_sig.dir, g_sig.reason); g_sig.active = false; }
      else if(g_sig.expected > 0.0 && moved >= g_sig.expected * InpMaxChasePct / 100.0)
        { Ev("SIGNAL_CHASE_CANCEL", g_sig.dir, StringFormat("andou %.1f de %.1f esperados", moved, g_sig.expected)); g_sig.active = false; }
     }

   int dir = 0;
   double sc = 0.0, em = 0.0;
   bool buyOk  = (g_score_buy  >= InpScoreBuyMin);
   bool sellOk = (g_score_sell >= InpScoreSellMin);
   if(buyOk && g_score_sell >= InpScoreSellMin - InpScoreConflictGap) { g_gate = "CONFLITO COMPRA/VENDA"; LogNoEntry(g_gate); return; }
   if(sellOk && g_score_buy >= InpScoreBuyMin - InpScoreConflictGap)  { g_gate = "CONFLITO COMPRA/VENDA"; LogNoEntry(g_gate); return; }
   if(buyOk)       { dir = 1;  sc = g_score_buy;  em = g_em_buy; }
   else if(sellOk) { dir = -1; sc = g_score_sell; em = g_em_sell; }
   if(dir == 0) { g_gate = "SEM SINAL"; LogNoEntry(g_gate); return; }

   // G2: custo x movimento esperado
   if(em <= g_cost_pts + InpEdgeMarginPts)
     {
      g_gate = StringFormat("G2 ESPERADO %.0f <= CUSTO %.0f+%.0f", em, g_cost_pts, InpEdgeMarginPts);
      LogNoEntry(g_gate);
      return;
     }
   if(!MarginOk(dir, why)) { g_gate = "G4 " + why; LogNoEntry(g_gate); return; }

   g_gate = "LIBERADO";
   if(!g_sig.active || g_sig.dir != dir)
     {
      g_sig.active      = true;
      g_sig.dir         = dir;
      g_sig.score       = sc;
      g_sig.expected    = em;
      g_sig.cost        = g_cost_pts;
      g_sig.price       = (dir > 0) ? g_f.ask : g_f.bid;
      g_sig.msc         = now;
      g_sig.decision_us = GetMicrosecondCount();
      g_sig.reason      = StringFormat("%s score %.1f esperado %.1f custo %.1f", dir > 0 ? "BUY" : "SELL", sc, em, g_cost_pts);
      Ev("SIGNAL", dir, g_sig.reason);
     }
   StartCycleFromSignal();
   if(SendMarketEntry(dir, g_sig.reason))
     {
      g_sig.active = false;
      SetState(ST_ENTRY_SENT, "ENTRADA ENVIADA");
     }
   else
     {
      ResetCycle();
      // recusa por preco: sinal continua valido ate expirar (8.3); outras recusas: pausa
      g_reject_until = now + (ulong)MathMax(0, InpRejectCooldownMs);
      g_sig.active = false;
     }
  }

void OcoPlace(const ENUM_ORDER_TYPE type, const double price)
  {
   MqlTradeRequest req;
   MqlTradeResult  res;
   ZeroMemory(req);
   req.action       = TRADE_ACTION_PENDING;
   req.symbol       = g_sym;
   req.volume       = NormVolume(InpLots);
   req.type         = type;
   req.price        = NormPrice(price);
   req.magic        = InpMagic;
   req.type_filling = g_filling;
   req.type_time    = ORDER_TIME_GTC;
   req.comment      = InpComment + (type == ORDER_TYPE_BUY_STOP ? "_OB" : "_OS");
   if(InpUseEmergencySL && InpEmergencySLPts > 0)
      req.sl = NormPrice(type == ORDER_TYPE_BUY_STOP ? req.price - InpEmergencySLPts * g_point : req.price + InpEmergencySLPts * g_point);
   bool ok = SendRequest(req, res);
   Ev("OCO_PLACE", type == ORDER_TYPE_BUY_STOP ? 1 : -1, StringFormat("preco %s | retcode %u %s", DoubleToString(req.price, g_digits), res.retcode, res.comment));
   if(!ok || !IsSendOk(res.retcode)) g_reject_until = NowMsc() + (ulong)MathMax(0, InpRejectCooldownMs);
  }

void OcoModify(const ulong ticket, const double price)
  {
   if(!OrderSelect(ticket)) return;
   MqlTradeRequest req;
   MqlTradeResult  res;
   ZeroMemory(req);
   req.action    = TRADE_ACTION_MODIFY;
   req.order     = ticket;
   req.price     = NormPrice(price);
   req.type_time = ORDER_TIME_GTC;
   long ty = OrderGetInteger(ORDER_TYPE);
   if(InpUseEmergencySL && InpEmergencySLPts > 0)
      req.sl = NormPrice(ty == ORDER_TYPE_BUY_STOP ? req.price - InpEmergencySLPts * g_point : req.price + InpEmergencySLPts * g_point);
   bool ok = SendRequest(req, res);
   if(InpDebugLevel >= 2 || !ok || !IsSendOk(res.retcode))
      Ev("OCO_MODIFY", ty == ORDER_TYPE_BUY_STOP ? 1 : -1, StringFormat("%I64u -> %s | retcode %u", ticket, DoubleToString(req.price, g_digits), res.retcode));
  }

void OcoRemoveAll(const string why)
  {
   ulong bs, ss; int oth;
   CountOwnOrders(bs, ss, oth);
   if(bs > 0) DeleteOrder(bs, why);
   if(ss > 0) DeleteOrder(ss, why);
   g_oco_buy = 0; g_oco_sell = 0;
  }

void EvaluateOco()
  {
   string why = "";
   ulong bs, ss; int oth;
   CountOwnOrders(bs, ss, oth);
   if(!CommonGates(why))
     {
      g_gate = why;
      if(bs > 0 || ss > 0) OcoRemoveAll("DESARMA_" + why);
      return;
     }
   int min_pts = MathMax(InpOcoOffsetPts, MathMax(g_stops_level, g_freeze_level) + 1);
   double bp = g_f.ask + min_pts * g_point;
   double sp = g_f.bid - min_pts * g_point;
   ulong now = NowMsc();
   if(bs == 0 || ss == 0)
     {
      if(now < g_reject_until) { g_gate = "PAUSA APOS RECUSA"; return; }
      if(!MarginOk(1, why)) { g_gate = "G4 " + why; return; }
      if(bs == 0) OcoPlace(ORDER_TYPE_BUY_STOP, bp);
      if(ss == 0) OcoPlace(ORDER_TYPE_SELL_STOP, sp);
      g_oco_center = g_f.mid;
      g_oco_last_mod = now;
      g_gate = "OCO ARMADO";
      return;
     }
   g_oco_buy = bs; g_oco_sell = ss;
   g_gate = "OCO ARMADO";
   // reposiciona so quando compensa (distancia e intervalo minimo)
   if(MathAbs(g_f.mid - g_oco_center) / g_point >= InpOcoRepositionPts && now - g_oco_last_mod >= (ulong)MathMax(0, InpOcoMinModifyMs))
     {
      double fz = (g_freeze_level + 1) * g_point;
      if(OrderSelect(bs) && MathAbs(OrderGetDouble(ORDER_PRICE_OPEN) - g_f.ask) > fz) OcoModify(bs, bp);
      if(OrderSelect(ss) && MathAbs(g_f.bid - OrderGetDouble(ORDER_PRICE_OPEN)) > fz) OcoModify(ss, sp);
      g_oco_center = g_f.mid;
      g_oco_last_mod = now;
     }
  }

//+------------------------------------------------------------------+
//| RECONCILIACAO                                                    |
//+------------------------------------------------------------------+
void Reconcile(const bool from_timer)
  {
   ulong first, last; int dfirst;
   int np = CountOwnPositions(first, last, dfirst);
   ulong bs, ss; int oth;
   int no = CountOwnOrders(bs, ss, oth);
   ulong now = NowMsc();

   if(np > 1)
     {
      EnterSafeLock(StringFormat("%d POSICOES ABERTAS (execucao dupla?)", np));
      ClosePositionTicket(last, "EXPOSICAO_DUPLA_FECHA_A_ULTIMA");
      if(no > 0) OcoRemoveAll("SAFE_LOCK");
      return;
     }

   switch(g_state)
     {
      case ST_SAFE_LOCK:
         if(np == 0 && no == 0)
           {
            if(g_safe_clean_since == 0) g_safe_clean_since = now;
            if(InpSafeLockAutoResume && now - g_safe_clean_since >= (ulong)MathMax(0, InpSafeLockResumeMs))
              {
               Ev("SAFE_LOCK_RESUME", 0, "conta limpa");
               ResetCycle();
               SetState(ST_ARMED, "CONTA LIMPA, REARMADO");
              }
           }
         else
           {
            g_safe_clean_since = 0;
            if(np == 1 && no == 0 && g_cyc.pos_ticket != first)
              {
               ResetCycle();
               OnPositionConfirmed(first, "SAFE_LOCK_ADOTA");
              }
            else if(no > 0) OcoRemoveAll("SAFE_LOCK");
           }
         return;

      case ST_ENTRY_SENT:
         if(np == 1) { OnPositionConfirmed(first, from_timer ? "RECONCILIACAO" : "VERIFICACAO"); return; }
         if(now - g_req_msc > (ulong)MathMax(100, InpRequestTimeoutMs))
           {
            Ev("ENTRY_TIMEOUT", g_cyc.dir, StringFormat("sem posicao apos %d ms | ordens %d", InpRequestTimeoutMs, no));
            if(no > 0 && oth > 0) { EnterSafeLock("ORDEM DE ENTRADA SEM RESOLUCAO"); return; }
            ResetCycle();
            g_req_id = 0;
            g_reject_until = now + (ulong)MathMax(0, InpRejectCooldownMs);
            SetState(ST_ARMED, "ENTRADA SEM RESPOSTA");
           }
         return;

      case ST_POSITION:
      case ST_CLOSE_SENT:
         if(np == 0) { FinalizeCycle(); return; }
         if(g_cyc.pos_ticket != first) { EnterSafeLock("POSICAO DIFERENTE DA RASTREADA"); return; }
         if(g_state == ST_CLOSE_SENT && now - g_req_msc > (ulong)MathMax(100, InpRequestTimeoutMs))
           {
            Ev("CLOSE_TIMEOUT", g_cyc.dir, g_cyc.exit_reason);
            SetState(ST_POSITION, "FECHAMENTO SEM RESPOSTA, NOVA TENTATIVA");
           }
         if(InpEntryMode == MI_SERVER_OCO && no > 0) OcoRemoveAll("POSICAO_ATIVA");
         return;

      case ST_RECONCILE:
      case ST_COOLDOWN:
      case ST_DISARMED:
      case ST_ARMED:
         if(np == 1)
           {
            // OCO executado ou posicao existente apos recarga: adota
            if(g_cyc.id == 0 || g_cyc.pos_ticket != first) { ResetCycle(); OnPositionConfirmed(first, InpEntryMode == MI_SERVER_OCO ? "OCO_EXECUTADA" : "ADOTADA"); }
            return;
           }
         if(InpEntryMode == MI_VIRTUAL_DUAL_TRIGGER && no > 0)
           {
            EnterSafeLock(StringFormat("%d ORDEM(NS) PENDENTE(S) NO MODO VIRTUAL", no));
            return;
           }
         if(g_state == ST_RECONCILE)
            SetState(ST_COOLDOWN, "AGUARDANDO REARMAR");
         if(g_state == ST_COOLDOWN && now >= g_cooldown_until)
            SetState(ST_ARMED, "ARMADO COMPRA E VENDA");
         if(g_state == ST_DISARMED)
            SetState(ST_ARMED, "ARMADO COMPRA E VENDA");
         return;
     }
  }

//+------------------------------------------------------------------+
//| PAINEL (portugues)                                               |
//+------------------------------------------------------------------+
void UpdatePanel()
  {
   string label = "ARMADO";
   color  c     = LZM1_PROFIT;
   string why   = g_gate;
   switch(g_state)
     {
      case ST_ARMED:      label = (g_gate == "LIBERADO" || g_gate == "OCO ARMADO") ? "ARMADO" : "AGUARDANDO";
                          c = (label == "ARMADO") ? LZM1_PROFIT : LZM1_MUTED; break;
      case ST_ENTRY_SENT: label = "ENVIANDO";   c = LZM1_WARN;   why = "Entrada enviada, aguardando confirmacao"; break;
      case ST_POSITION:   label = g_cyc.dir > 0 ? "COMPRADO" : "VENDIDO"; c = LZM1_PROFIT;
                          why = StringFormat("%s | MFE %.0f pts | piso %s", TrailStr(g_cyc.trail), g_cyc.mfe,
                                             g_cyc.floor_pts > -1e9 ? DoubleToString(g_cyc.floor_pts, 0) : "-"); break;
      case ST_CLOSE_SENT: label = "FECHANDO";   c = LZM1_WARN;   why = g_cyc.exit_reason; break;
      case ST_RECONCILE:
      case ST_COOLDOWN:   label = "REARMANDO";  c = LZM1_MUTED;  why = "Fechamento confirmado, rearmando"; break;
      case ST_SAFE_LOCK:  label = "SAFE LOCK";  c = LZM1_LOSS;   why = g_reason; break;
      case ST_DISARMED:   label = "DESARMADO";  c = LZM1_MUTED;  why = g_reason; break;
     }
   if(g_daily_locked)        { label = "LIMITE DIA"; c = LZM1_LOSS; why = "Limite de perda diaria atingido | sem novos ciclos"; }
   g_ui.SetState(label, c, why);

   bool sl_on = (InpUseEmergencySL || InpUseMaxAdversePts || InpUseMaxAdverseMoney);
   g_ui.BeginModule("MICRO IMPULSE");
   g_ui.Row("Score C / V", StringFormat("%.0f / %.0f", g_score_buy, g_score_sell),
            MathMax(g_score_buy, g_score_sell) >= MathMin(InpScoreBuyMin, InpScoreSellMin) ? LZM1_STRONG : LZM1_TEXT);
   g_ui.Row("Esperado/custo", StringFormat("%.0f / %.0f pts", MathMax(g_em_buy, g_em_sell), g_cost_pts));
   g_ui.Row("Spread", StringFormat("%.0f pts (med %.0f)", g_f.spread_pts, g_spr_median), g_f.spread_pts > InpSpreadCostCeiling ? LZM1_WARN : LZM1_TEXT);
   g_ui.Row("Vel/vol micro", StringFormat("%+.0f pt/s | %.0f", g_f.vel[2], g_f.vol_micro));
   g_ui.Row("Ciclos hoje", StringFormat("%d | %d ganhos", g_day_cycles, g_day_wins));
   g_ui.Row("Latencia p95", StringFormat("%.0fus | %.0fms", g_p95_t2d, g_p95_s2t));
   g_ui.Row("Stop loss", sl_on ? "LIGADO" : "SEM SL", sl_on ? LZM1_TEXT : LZM1_WARN);
   g_ui.Row("Limite diario", InpUseDailyLoss ? StringFormat("%.2f", InpMaxDailyLoss) : "desligado", InpUseDailyLoss ? LZM1_TEXT : LZM1_WARN);
   //--- LZ ESPERA ini
   //--- o que estou esperando (so leitura)
   string wg = "";
   bool wok = CommonGates(wg);
   g_ui.BeginWait("O QUE ESTOU ESPERANDO", label, c);
   g_ui.WaitRow(wok ? LZM1_W_OK : LZM1_W_BLOCK, "Travas gerais", wok ? "nenhuma" : wg);
   g_ui.WaitRow(g_score_buy >= InpScoreBuyMin ? LZM1_W_OK : LZM1_W_MISS, "Score compra",
                StringFormat("%.0f / min %.0f", g_score_buy, (double)InpScoreBuyMin));
   g_ui.WaitRow(g_score_sell >= InpScoreSellMin ? LZM1_W_OK : LZM1_W_MISS, "Score venda",
                StringFormat("%.0f / min %.0f", g_score_sell, (double)InpScoreSellMin));
   g_ui.WaitRow(LZM1_W_INFO, "Movimento esperado", StringFormat("%.0f pts (custo %.0f)", MathMax(g_em_buy, g_em_sell), g_cost_pts));
   g_ui.WaitRow(LZM1_W_INFO, "Portao atual", g_gate);
   g_ui.WaitFootLife();
   g_ui.WaitFootLastEntry();
   //--- LZ ESPERA fim
   g_ui.Refresh();
  }

//+------------------------------------------------------------------+
//| CONEXAO E TRABALHO ADIADO                                        |
//+------------------------------------------------------------------+
// desconectado: bloqueia entradas. Ao reconectar: so libera depois de uma
// reconciliacao completa de posicoes/ordens/historico do EA.
void CheckConnection()
  {
   bool conn = MQLInfoInteger(MQL_TESTER) ? true : (bool)TerminalInfoInteger(TERMINAL_CONNECTED);
   if(!conn && g_connected)
     {
      g_connected = false;
      PrintFormat("%s | DISCONNECTED | entradas bloqueadas ate reconectar e reconciliar", MI_NAME);
      Ev("DISCONNECTED", 0, "terminal sem conexao com o servidor");
     }
   else if(conn && !g_connected)
     {
      g_connected = true;
      g_need_reconcile = true;
      PrintFormat("%s | RECONNECTED | reconciliando ordens, deals e posicoes", MI_NAME);
      Ev("RECONNECTED", 0, "reconciliacao obrigatoria antes de novas entradas");
     }
   if(g_connected && g_need_reconcile)
     {
      MqlDateTime t;
      TimeToStruct(TimeTradeServer(), t);
      t.hour = 0; t.min = 0; t.sec = 0;
      HistorySelect(StructToTime(t), TimeTradeServer() + 60);   // atualiza o historico do dia
      Reconcile(true);
      if(g_state != ST_SAFE_LOCK && g_state != ST_ENTRY_SENT && g_state != ST_CLOSE_SENT)
        {
         g_need_reconcile = false;
         Ev("RECONCILED", 0, "conta conferida apos reconexao | estado " + StateStr(g_state));
         PrintFormat("%s | RECONCILED | estado %s", MI_NAME, StateStr(g_state));
        }
     }
  }

// trabalho que o OnTradeTransaction so sinaliza (handler curto)
void ProcessDeferred()
  {
   if(g_pending_finalize)
     {
      g_pending_finalize = false;
      if(g_cyc.pos_ticket != 0 && !PositionSelectByTicket(g_cyc.pos_ticket))
         FinalizeCycle();
     }
   if(g_pending_reconcile)
     {
      g_pending_reconcile = false;
      Reconcile(true);
     }
  }

//+------------------------------------------------------------------+
//| CICLO DE VIDA                                                    |
//+------------------------------------------------------------------+
int OnInit()
  {
   g_sym = (StringLen(InpSymbol) > 0) ? InpSymbol : _Symbol;
   if(g_sym != _Symbol)
     {
      PrintFormat("%s | ERRO: anexe o EA ao grafico de %s (o motor usa os ticks do grafico; grafico atual %s)", MI_NAME, g_sym, _Symbol);
      return INIT_PARAMETERS_INCORRECT;
     }
   if(!SymbolSelect(g_sym, true))
     {
      PrintFormat("%s | ERRO: simbolo %s indisponivel", MI_NAME, g_sym);
      return INIT_FAILED;
     }
   string up = g_sym;
   StringToUpper(up);
   if(StringFind(up, "XAU") < 0 && !InpAllowNonXau)
     {
      PrintFormat("%s | ERRO: simbolo %s nao e XAUUSD (escopo da versao 1). Use InpAllowNonXau para forcar.", MI_NAME, g_sym);
      return INIT_PARAMETERS_INCORRECT;
     }

   // validacao dos inputs (so > 0 onde e quantidade; sem limites fixos)
   string err = "";
   if(InpLots <= 0.0)                                  err = "InpLots deve ser > 0";
   else if(InpWin1Ms <= 0 || InpWin2Ms <= 0 || InpWin3Ms <= 0 || InpWin4Ms <= 0 || InpWin5Ms <= 0) err = "janelas devem ser > 0";
   else if(InpWin5Ms <= InpWin3Ms)                     err = "InpWin5Ms deve ser maior que InpWin3Ms (aceleracao)";
   else if(InpMinWindowSamples <= 0)                   err = "InpMinWindowSamples deve ser > 0";
   else if(InpVelRefPtsSec <= 0 || InpDispRefPts <= 0 || InpAccelRefPtsSec2 <= 0) err = "referencias do score devem ser > 0";
   else if(InpSpreadCostCeiling <= 0)                  err = "InpSpreadCostCeiling deve ser > 0";
   else if(InpTrailKStrong < InpTrailKWeak)            err = "InpTrailKStrong deve ser >= InpTrailKWeak";
   else if(InpMarginUsePct <= 0)                       err = "InpMarginUsePct deve ser > 0";
   else if(InpExpectedMoveHorizonMs <= 0)              err = "InpExpectedMoveHorizonMs deve ser > 0";
   if(err != "")
     {
      PrintFormat("%s | ERRO DE PARAMETRO: %s", MI_NAME, err);
      return INIT_PARAMETERS_INCORRECT;
     }

   if(!LoadSymbolSpec(err))
     {
      PrintFormat("%s | ERRO NO SIMBOLO: %s", MI_NAME, err);
      Alert(MI_NAME, ": ", err);
      return INIT_FAILED;
     }
   if(NormVolume(InpLots) != InpLots)
      PrintFormat("%s | AVISO: lote %.2f ajustado para %.2f pelas regras do simbolo", MI_NAME, InpLots, NormVolume(InpLots));
   if(InpEntryMode == MI_SERVER_OCO && !g_hedging)
      PrintFormat("%s | AVISO: SERVER_OCO em conta NETTING: execucao dupla reduz/zera a posicao; o EA entra em SAFE_LOCK e reconcilia.", MI_NAME);

   ZeroMemory(g_f);
   ZeroMemory(g_sig);
   ResetCycle();
   g_head = 0; g_count = 0; g_last_msc = 0; g_last_msc_skip = 0;
   WinsInit();
   ArrayInitialize(g_cycle_starts, 0);
   g_day_key = 0;
   CheckNewDay();

   bool sl_on = (InpUseEmergencySL || InpUseMaxAdversePts || InpUseMaxAdverseMoney);
   string params = StringFormat("v%s | modo %s | %s | lote %.2f | score C %.0f V %.0f conflito %.0f | pesos %.0f/%.0f/%.0f/%.0f/%.0f | "
                                "ref vel %.0f desloc %.0f acel %.0f | janelas %d/%d/%d/%d/%d ms min %d amostras | "
                                "custo: comissao %.1f pts + slip %.1f + margem %.1f | horizonte %d ms x%.2f | spread teto %.0f adapt %.1fx | "
                                "limite %d ciclos/min | trailing ativa %.0f liq, Dmin %.0f, K %.1f/%.1f, BE %s | exaustao %s %.0f | perda adaptativa %s %.0f | "
                                "estagnacao %s %d ms | SL %s (emerg %s %d, pts %s %d, dinheiro %s %.2f) | diario %s %.2f | perdas seguidas %d/%d min | "
                                "janela %s %s-%s | bloqueios %s | CSV %s",
                                MI_VER, EnumToString(InpEntryMode), InpUseAsync ? "async" : "sync",
                                NormVolume(InpLots), InpScoreBuyMin, InpScoreSellMin, InpScoreConflictGap,
                                InpWeightDispVel, InpWeightAccel, InpWeightConsistency, InpWeightAlignment, InpWeightExecQuality,
                                InpVelRefPtsSec, InpDispRefPts, InpAccelRefPtsSec2, InpWin1Ms, InpWin2Ms, InpWin3Ms, InpWin4Ms, InpWin5Ms,
                                InpMinWindowSamples, g_commission_pts, InpSlippageConservPts, InpEdgeMarginPts, InpExpectedMoveHorizonMs,
                                InpExpectedMoveMult, InpSpreadCostCeiling, InpSpreadAdaptiveMult, InpMaxCyclesPerMinute, InpTrailActivateNet, InpTrailMinDistance,
                                InpTrailKStrong, InpTrailKWeak, InpTrailLockBreakeven ? "sim" : "nao", InpUseExhaustionExit ? "on" : "off",
                                InpExhaustionExitScore, InpUseAdaptiveLossExit ? "on" : "off", InpAdaptiveMinAdversePts,
                                InpUseStagnationExit ? "on" : "off", InpStagnationMs, sl_on ? "LIGADO" : "DESLIGADO",
                                InpUseEmergencySL ? "on" : "off", InpEmergencySLPts, InpUseMaxAdversePts ? "on" : "off", InpMaxAdversePoints,
                                InpUseMaxAdverseMoney ? "on" : "off", InpMaxAdverseMoney, InpUseDailyLoss ? "on" : "off", InpMaxDailyLoss,
                                InpMaxConsecutiveLosses, InpLossStreakPauseMin, InpUseSession ? "on" : "off", InpSessionStart, InpSessionEnd,
                                InpBlockWindows, InpCSVTelemetry ? "on" : "off");
   PrintFormat("%s | PARAMETROS | %s", MI_NAME, params);
   Ev("INIT_PARAMS", 0, params);
   if(!sl_on)
      PrintFormat("%s | AVISO: operando SEM STOP LOSS. Saidas por prejuizo sao virtuais (perda adaptativa, estagnacao, limite diario) e dependem do terminal ligado.", MI_NAME);

   g_ui.Init("XAU MICRO IMPULSE", "v" + MI_VER, (long)InpMagic, (long)InpMagic, InpMaxSlippagePts);
   EventSetMillisecondTimer(250);

   SetState(ST_DISARMED, "INICIALIZADO");
   Reconcile(true);   // adota posicao do EA ja aberta (recarga)
   CsvFlush();
   return INIT_SUCCEEDED;
  }

void OnDeinit(const int reason)
  {
   EventKillTimer();
   if(InpEntryMode == MI_SERVER_OCO && reason != REASON_CHARTCHANGE)
      OcoRemoveAll("DEINIT");
   g_p95_t2d = LatPct(g_lat_t2d, g_lat_t2d_n, 95);
   string lat = StringFormat("tick->decisao p50 %.0f p95 %.0f p99 %.0f us | decisao->envio p50 %.0f p95 %.0f us | envio->transacao p50 %.1f p95 %.1f ms | ticks %I64d duplicados %I64d maior lote %I64d",
                             LatPct(g_lat_t2d, g_lat_t2d_n, 50), LatPct(g_lat_t2d, g_lat_t2d_n, 95), LatPct(g_lat_t2d, g_lat_t2d_n, 99),
                             LatPct(g_lat_d2s, g_lat_d2s_n, 50), LatPct(g_lat_d2s, g_lat_d2s_n, 95),
                             LatPct(g_lat_s2t, g_lat_s2t_n, 50), LatPct(g_lat_s2t, g_lat_s2t_n, 95), g_ticks_total, g_dup_ticks, g_batch_max);
   PrintFormat("%s | DEINIT %d | %s", MI_NAME, reason, lat);
   Ev("DEINIT", 0, StringFormat("reason %d | %s", reason, lat));
   CsvFlush();
   g_ui.Destroy();
  }

void OnTick()
  {
   g_tick_recv_us = GetMicrosecondCount();
   IngestTicks();
   CheckConnection();
   ProcessDeferred();
   ComputeFeatures();
   CheckNewDay();

   g_score_buy  = DirScore(1);
   g_score_sell = DirScore(-1);
   g_em_buy     = ExpectedMove(1);
   g_em_sell    = ExpectedMove(-1);
   g_cost_pts   = g_f.spread_pts + g_commission_pts + InpSlippageConservPts;

   if(MQLInfoInteger(MQL_VISUAL_MODE)) g_ui.PollTester();
   CheckDailyLimit();

   switch(g_state)
     {
      case ST_POSITION:
         ManagePosition();
         break;
      case ST_ENTRY_SENT:
      case ST_CLOSE_SENT:
      case ST_RECONCILE:
      case ST_COOLDOWN:
      case ST_DISARMED:
      case ST_SAFE_LOCK:
         Reconcile(false);
         break;
      case ST_ARMED:
         if(InpEntryMode == MI_VIRTUAL_DUAL_TRIGGER) EvaluateVirtual();
         else                                        EvaluateOco();
         break;
     }
   // tick -> decisao (processamento local do tick ate a decisao final), em microssegundos
   LatPush(g_lat_t2d, g_lat_t2d_n, g_lat_t2d_h, (double)(GetMicrosecondCount() - g_tick_recv_us));
  }

void OnTimer()
  {
   CheckConnection();
   ProcessDeferred();
   // reconciliacao periodica (watchdog) fora do caminho critico
   if(g_state != ST_ARMED || InpEntryMode == MI_SERVER_OCO)
      Reconcile(true);
   else
     {
      static ulong last_rec = 0;
      ulong nowus = GetMicrosecondCount();
      if(nowus - last_rec >= 1000000) { last_rec = nowus; Reconcile(true); }
     }
   UpdateSpreadMedian();
   static int tcount = 0;
   tcount++;
   if(tcount % 8 == 0)
     {
      g_p95_t2d = LatPct(g_lat_t2d, g_lat_t2d_n, 95);
      g_p95_d2s = LatPct(g_lat_d2s, g_lat_d2s_n, 95);
      g_p95_s2t = LatPct(g_lat_s2t, g_lat_s2t_n, 95);
     }
   ulong nowus = GetMicrosecondCount();
   if(nowus - g_last_flush_us >= (ulong)MathMax(1, InpCsvFlushSec) * 1000000ULL)
     {
      g_last_flush_us = nowus;
      CsvFlush();
     }
   UpdatePanel();
  }

void OnChartEvent(const int id, const long &lparam, const double &dparam, const string &sparam)
  {
   bool was_paused = g_ui.Paused();
   if(g_ui.OnChartEvent(id, sparam))
     {
      if(g_ui.Paused() != was_paused)
        {
         Ev(g_ui.Paused() ? "UI_PAUSE" : "UI_RESUME", 0, "painel");
         if(g_ui.Paused() && InpEntryMode == MI_SERVER_OCO) OcoRemoveAll("PAUSA");
        }
      UpdatePanel();
     }
  }

void OnTradeTransaction(const MqlTradeTransaction &trans, const MqlTradeRequest &request, const MqlTradeResult &result)
  {
   // resposta do servidor a um envio deste EA
   if(trans.type == TRADE_TRANSACTION_REQUEST)
     {
      if(g_req_id == 0 || result.request_id != g_req_id) return;
      double ms = (double)(GetMicrosecondCount() - g_req_send_us) / 1000.0;
      if(g_state == ST_ENTRY_SENT)
        {
         g_cyc.s2t_ms = ms;
         LatPush(g_lat_s2t, g_lat_s2t_n, g_lat_s2t_h, ms);
        }
      if(!IsSendOk(result.retcode))
        {
         g_rejects_total++;
         Ev(g_state == ST_ENTRY_SENT ? "ENTRY_REJECTED" : "CLOSE_REJECTED", g_cyc.dir,
            StringFormat("async | retcode %u %s", result.retcode, result.comment));
         g_req_id = 0;
         if(g_state == ST_ENTRY_SENT)
           {
            ResetCycle();
            g_reject_until = NowMsc() + (ulong)MathMax(0, InpRejectCooldownMs);
            SetState(ST_ARMED, "ENTRADA RECUSADA");
           }
         else if(g_state == ST_CLOSE_SENT)
            SetState(ST_POSITION, "FECHAMENTO RECUSADO, NOVA TENTATIVA");
        }
      return;
     }

   if(trans.type != TRADE_TRANSACTION_DEAL_ADD) return;
   if(trans.symbol != g_sym) return;
   if(!HistoryDealSelect(trans.deal)) return;
   ulong magic = (ulong)HistoryDealGetInteger(trans.deal, DEAL_MAGIC);
   ulong pid   = (ulong)HistoryDealGetInteger(trans.deal, DEAL_POSITION_ID);
   if(magic != InpMagic && (g_cyc.pos_id == 0 || pid != g_cyc.pos_id)) return;
   long entry = HistoryDealGetInteger(trans.deal, DEAL_ENTRY);

   if(entry == DEAL_ENTRY_IN)
     {
      if(g_state == ST_ENTRY_SENT || g_state == ST_ARMED || g_state == ST_COOLDOWN || g_state == ST_RECONCILE)
        {
         if(g_state != ST_ENTRY_SENT) ResetCycle();   // OCO disparou no servidor
         OnPositionConfirmed(trans.position, "DEAL_IN", trans.deal);
        }
      else
         g_pending_reconcile = true;    // entrada inesperada (ex.: OCO duplo): reconciliacao decide fora do handler
      return;
     }
   if(entry == DEAL_ENTRY_OUT || entry == DEAL_ENTRY_INOUT || entry == DEAL_ENTRY_OUT_BY)
     {
      if(g_cyc.pos_ticket != 0 && !PositionSelectByTicket(g_cyc.pos_ticket))
         g_pending_finalize = true;     // leitura do historico e CSV fora do handler
      else if(g_cyc.pos_ticket != 0 && g_state == ST_CLOSE_SENT)
        {
         // fechamento parcial: reenvia o restante na hora
         Ev("PARTIAL_CLOSE", g_cyc.dir, StringFormat("restam %.2f | reenviando", PositionGetDouble(POSITION_VOLUME)));
         string why = g_cyc.exit_reason;
         SetState(ST_POSITION, "FECHAMENTO PARCIAL");
         SendClose(why);
        }
      else
         g_pending_reconcile = true;
     }
  }
//+------------------------------------------------------------------+
