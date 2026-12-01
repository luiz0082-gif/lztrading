//+------------------------------------------------------------------+
//|                                     XAUUSD_MicroImpulse_v110.mq5 |
//|   Motor de microimpulsos por ticks para XAUUSD                   |
//+------------------------------------------------------------------+
//| VERSAO 1.10 (01/12/2026) - correcao conforme                     |
//| "XAUUSD Micro Impulse - Especificacao de Correcao e Reconstrucao |
//|  do Nucleo, versao 1.1". Base: v1.00 blob 8c3cb814 (b18df42),    |
//| que continua intacta em XAUUSD_MicroImpulse.mq5 (arquivo separado)|
//|                                                                  |
//| ALTERACOES (codigo do documento entre colchetes)                 |
//|  [BUG-01] velocidade so com dt de mercado > 0; mesmo time_msc =  |
//|           velocidade indisponivel (nada de 10 ms ou janela       |
//|           nominal inventada). Metricas por sequencia separadas.  |
//|  [BUG-02] cada janela guarda duracao nominal e efetiva.          |
//|  [BUG-03] contadores separados: atualizacao de cotacao, mudanca  |
//|           de preco, passos up/down, mesmo milissegundo,          |
//|           duplicata exata.                                       |
//|  [BUG-04] entrada = gatilho rapido + 1 confirmacao leve          |
//|           (aceleracao OU persistencia). Score 0-100 e janelas    |
//|           de contexto viraram telemetria (veto so se o usuario   |
//|           ligar o modo experimental).                            |
//|  [BUG-05] movimento esperado linear = telemetria; gate opcional, |
//|           desligado. Markout medido de cada sinal (50/100/250/   |
//|           500/1000 ms) em CSV proprio.                           |
//|  [BUG-06] gestao valida as features; preco de protecao vem      |
//|           sempre de SymbolInfoTick (cotacao atual).              |
//|  [BUG-07] invalidacao rapida separada do limite maximo por ciclo |
//|           (hard max adverse independe de score/aceleracao).      |
//|  [BUG-08] backlog, tempo de ingestao e idade do tick medidos;    |
//|           sem entrada com lote atrasado; decisao so no tick mais |
//|           recente.                                               |
//|  [BUG-09] SERVER_OCO continua experimental; enumera todas as     |
//|           pendentes do EA, confirma remocao/modificacao e trata  |
//|           execucao dupla.                                        |
//|  [BUG-10] limite de ciclos/min desligado (0) e fora do sinal;   |
//|           limitador de requisicoes por segundo separado.         |
//|  [BUG-11] distancia do trailing por range, RMS ou dispersao      |
//|           robusta (escolhida), com minimo e maximo; tudo         |
//|           registrado por ciclo.                                  |
//|  [BUG-12] comissao real por lote medida nos deals e comparada    |
//|           com o input; valor do ponto pelas propriedades reais.  |
//|  Sem cooldown apos operacao: rearma na cotacao seguinte depois   |
//|  de flat confirmado. Cooldown so apos recusa.                    |
//|  Modo observador (Fase B): registra sinais e markout sem ordens. |
//|  Estagnacao = preco sem novo pico por InpStagnationMs, com ou sem |
//|  trailing; no lucro liquido sai com o lucro (STAGNATION_PROFIT).   |
//|  Stop emergencial no servidor LIGADO por padrao (regra de        |
//|  protecao 8.3 do documento v1.1, por ordem do operador).         |
//|                                                                  |
//| LIMITES: time_msc tem resolucao de ms; microssegundos medem so   |
//| processamento local. Nao e promessa de lucro. A v1.00 testada no |
//| Strategy Tester (tools/gopt/RELATORIO_MICROIMPULSE_2026-12-01)   |
//| perdeu em todas as configuracoes; a 1.10 ainda nao foi testada.  |
//+------------------------------------------------------------------+
#property copyright "LZ Trading"
#property link      "https://www.mql5.com"
#property version   "1.10"
#property description "XAUUSD Micro Impulse 1.10: gatilho rapido + confirmacao leve, tempo de mercado real,"
#property description "markout de cada sinal, invalidacao e perda maxima separadas, stop emergencial no servidor."

#define LZ_UI_DEFAULT_CURRENCY "$ "
#define LZ_UI_DEFAULT_ACCENT C'212,175,106'

//+------------------------------------------------------------------+
//| ENUMS                                                            |
//+------------------------------------------------------------------+
enum ENUM_MI_ENTRY_MODE
  {
   MI_VIRTUAL_DUAL_TRIGGER = 0, // Virtual: BUY e SELL em memoria, ordem a mercado (padrao)
   MI_SERVER_OCO           = 1  // Server OCO (EXPERIMENTAL): Buy Stop + Sell Stop reais
  };

enum ENUM_MI_SCORE_MODE
  {
   MI_SCORE_DIAGNOSTIC = 0,     // Score so diagnostico/auxiliar (padrao)
   MI_SCORE_VETO       = 1      // Score como veto (EXPERIMENTAL, so apos validar markout)
  };

enum ENUM_MI_TRAIL_VOL
  {
   MI_TVOL_RANGE  = 0,          // Amplitude (max - min do mid) na janela fixa
   MI_TVOL_RMS    = 1,          // RMS dos passos normalizado pela duracao efetiva
   MI_TVOL_ROBUST = 2           // Dispersao robusta (mediana de |passo| x raiz(n))
  };

enum ENUM_MI_STATE
  {
   ST_DISARMED   = 0,
   ST_ARMED      = 1,           // ARMED_BOTH
   ST_ENTRY_SENT = 2,
   ST_POSITION   = 3,
   ST_CLOSE_SENT = 4,
   ST_RECONCILE  = 5,
   ST_SAFE_LOCK  = 6
  };

enum ENUM_MI_TRAIL
  {
   TR_OFF       = 0,
   TR_ARMED     = 1,
   TR_EXPANSION = 2,
   TR_DEFENSE   = 3
  };

//+------------------------------------------------------------------+
//| INPUTS                                                           |
//+------------------------------------------------------------------+
input group "====== 01 | IDENTIFICACAO ======"
input string InpSymbol                 = "";        // Simbolo (vazio = simbolo do grafico)
input ulong  InpMagic                  = 30113110;  // Magic Number exclusivo (diferente da v1.00)
input string InpComment                = "MIMP";    // Comentario das ordens
input bool   InpAllowNonXau            = false;     // Permitir simbolo que nao seja XAU (fora do escopo)

input group "====== 03 | ENTRADA: GATILHO RAPIDO + CONFIRMACAO MINIMA ======"
input int    InpFastWindowMs           = 100;       // Janela rapida nominal (ms de mercado)
input int    InpFastMinChanges         = 2;         // Minimo de mudancas de preco na janela rapida (estende a janela)
input double InpTriggerDispPts         = 15.0;      // Gatilho A: deslocamento minimo do mid na janela rapida (pts)
input int    InpTriggerSeqSteps        = 3;         // Gatilho B: mudancas direcionais seguidas (0 = desligado)
input int    InpSeqMaxSpanMs           = 300;       // Gatilho B: duracao maxima da sequencia (ms de mercado)
input bool   InpUseAccelConfirm        = true;      // Confirmacao 1: aceleracao favoravel
input bool   InpUsePersistConfirm      = true;      // Confirmacao 2: persistencia direcional
input double InpPersistMinRatio        = 0.60;      // Persistencia: fracao minima de passos a favor na janela rapida
input int    InpCtxWindow1Ms           = 250;       // Janela de contexto 1 (ms) - so contexto/telemetria
input int    InpCtxWindow2Ms           = 500;       // Janela de contexto 2 (ms) - so contexto/telemetria
input ENUM_MI_SCORE_MODE InpScoreMode  = MI_SCORE_DIAGNOSTIC; // Modo do score 0-100
input double InpScoreMin               = 60.0;      // Score minimo (usado so no modo veto)

input group "====== 04 | CUSTO E SPREAD ======"
input double InpMaxSpreadPts           = 15.0;      // Spread maximo absoluto (pts do broker)
input double InpSpreadMedianMult       = 2.0;       // Spread > X vezes a mediana recente = bloqueia (0 = desligado)
input double InpCommissionPerLot       = 7.0;       // Comissao ida+volta por 1.00 lote (moeda da conta)
input double InpSlippageEstPts         = 3.0;       // Slippage estimado por lado (pts); ida+volta = 2x
input bool   InpUseExpectedMoveGate    = false;     // Usar movimento esperado como gate (EXPERIMENTAL, sem markout validado)
input int    InpExpectedHorizonMs      = 500;       // Horizonte do movimento esperado (ms) - telemetria
input double InpEdgeMarginPts          = 5.0;       // Margem de edge alem do custo (pts) - so com o gate ligado

input group "====== 05 | HORARIOS (HORA DO SERVIDOR) ======"
input bool   InpUseSession             = false;     // Restringir a uma janela de operacao
input string InpSessionStart           = "01:05";   // Inicio (HH:MM)
input string InpSessionEnd             = "23:50";   // Fim de novas entradas (HH:MM)
input string InpBlockWindows           = "";        // Janelas bloqueadas (HH:MM-HH:MM;...) - vazio = nenhuma

input group "====== 06 | EXECUCAO ======"
input ENUM_MI_ENTRY_MODE InpEntryMode  = MI_VIRTUAL_DUAL_TRIGGER; // Modo de entrada
input bool   InpObserverOnly           = false;     // Modo observador (Fase B): so sinais e markout, sem ordens
input double InpLots                   = 0.01;      // Lote fixo por ciclo
input int    InpMaxSlippagePts         = 30;        // Desvio maximo aceito na execucao (pts)
input bool   InpUseAsync               = true;      // Enviar com OrderSendAsync (resultado via OnTradeTransaction)
input int    InpRequestTimeoutMs       = 3000;      // Sem resposta apos X ms = reconciliar
input int    InpMaxRequestsPerSec      = 20;        // Limitador de requisicoes por segundo (fechamento nunca e bloqueado)
input int    InpRejectCooldownMs       = 1000;      // Pausa apenas apos ordem recusada (ms)
input int    InpMaxCyclesPerMinute     = 0;         // Limite de ciclos por minuto (0 = desligado)
input int    InpFeedMaxAgeMs           = 3000;      // Feed obsoleto apos X ms sem tick (bloqueia entrada)
input int    InpMaxBacklogMs           = 250;       // Lote de ticks atrasados maior que X ms = sem entrada neste tick
input int    InpOcoOffsetPts           = 40;        // OCO: distancia das pendentes ao Ask/Bid (pts)
input int    InpOcoRepositionPts       = 15;        // OCO: reposiciona se o preco andar X pts do centro
input int    InpOcoMinModifyMs         = 500;       // OCO: intervalo minimo entre reposicionamentos (ms)
input bool   InpSafeLockAutoResume     = true;      // SAFE_LOCK: retomar so com conta limpa e sem request pendente
input int    InpSafeLockResumeMs       = 5000;      // SAFE_LOCK: tempo com a conta limpa antes de retomar (ms)

input group "====== 07 | GESTAO DE RISCO ======"
input double InpMarginUsePct           = 90.0;      // Usar no maximo X% da margem livre
input int    InpMaxConsecutiveLosses   = 6;         // Perdas seguidas para o circuito de perdas (0 = desligado)
input int    InpLossStreakPauseMin     = 5;         // Pausa do circuito de perdas (min)

input group "====== 08 | PERDA: INVALIDACAO, LIMITE MAXIMO E EMERGENCIA ======"
input bool   InpUseInvalidationExit    = true;      // Invalidation Exit: sair quando o gatilho rapido virar contra
input double InpInvalidDispPts         = 10.0;      // Invalidacao: deslocamento contrario na janela rapida (pts)
input int    InpInvalidGraceMs         = 0;         // Invalidacao: tempo minimo de posicao antes de avaliar (ms)
input bool   InpUseHardMaxAdversePts   = true;      // Hard Max Adverse em pontos (independe de score/aceleracao)
input int    InpHardMaxAdversePts      = 300;       // Perda maxima por ciclo (pts)
input bool   InpUseHardMaxAdverseMoney = false;     // Hard Max Adverse em dinheiro
input double InpHardMaxAdverseMoney    = 5.0;       // Perda maxima por ciclo (moeda da conta)
input bool   InpUseEmergencySL         = true;      // Emergency Server SL (stop de catastrofe no servidor)
input int    InpEmergencySLPts         = 1500;      // Distancia do stop emergencial (pts)

input group "====== 09 | PROFIT: SMART TRAILING ======"
input double InpTrailActivateNet       = 10.0;      // Armar com lucro liquido estimado >= X pts (ja sem comissao e slippage de saida)
input double InpTrailMinDistance       = 8.0;       // Distancia minima do trailing (pts)
input double InpTrailMaxDistance       = 80.0;      // Distancia maxima do trailing (pts)
input double InpTrailKStrong           = 2.0;       // K em expansao (x volatilidade curta)
input double InpTrailKWeak             = 0.8;       // K em defesa (x volatilidade curta)
input ENUM_MI_TRAIL_VOL InpTrailVolMode = MI_TVOL_RANGE; // Medida de volatilidade da distancia
input int    InpVolWindowMs            = 2000;      // Janela fixa da volatilidade curta (ms)
input bool   InpTrailSyncServerSL      = false;     // Copiar o piso protegido para o SL do servidor
input bool   InpUseExhaustionExit      = true;      // Sair por exaustao forte do impulso
input double InpExhaustionExitScore    = 70.0;      // Score de exaustao que fecha (0-100)
input bool   InpUseStagnationExit      = true;      // Sair por estagnacao: preco sem novo pico (com ou sem trailing)
input int    InpStagnationMs           = 5000;      // Tempo sem novo pico para estagnacao (ms); no lucro sai com o lucro

input group "====== 11 | LIMITES DIARIOS ======"
input bool   InpUseDailyLoss           = true;      // Daily Risk Lock
input double InpMaxDailyLoss           = 30.0;      // Perda diaria maxima, realizado + flutuante (moeda da conta)
input bool   InpDailyLossClosePosition = true;      // Ao bater o limite, fechar a posicao aberta

input group "====== 13 | TELEMETRIA / CSV ======"
input bool   InpCSVTelemetry           = true;      // Gravar CSV (eventos, ciclos, sinais com markout)
input int    InpCsvFlushSec            = 2;         // Gravar o buffer a cada X s (fora do caminho critico)
input int    InpDebugLevel             = 1;         // Log: 0 = so erros, 1 = eventos, 2 = detalhado

input group "====== 14 | AVANCADO: PESOS DO SCORE AUXILIAR ======"
input double InpWeightDispVel          = 30.0;      // Peso: deslocamento/velocidade
input double InpWeightAccel            = 25.0;      // Peso: aceleracao
input double InpWeightPersistence      = 20.0;      // Peso: persistencia
input double InpWeightContext          = 15.0;      // Peso: alinhamento de contexto (nao e veto)
input double InpWeightSpread           = 10.0;      // Peso: qualidade do spread
input double InpVelRefPtsSec           = 60.0;      // Velocidade de referencia (pts/s) - escala do score
input double InpAccelRefPtsSec2        = 150.0;     // Aceleracao de referencia (pts/s2) - escala do score/exaustao

#include <LZ/LZPanelM2Host.mqh>

//+------------------------------------------------------------------+
//| CONSTANTES E ESTRUTURAS                                          |
//+------------------------------------------------------------------+
#define MI_NAME      "XAUUSD_MicroImpulse_v110"
#define MI_VER       "1.10"
#define MI_BUF       8192
#define MI_LAT_N     1024
#define MI_SPR_N     512
#define MI_EVBUF     4096
#define MI_MARK_N    256
#define MI_NH        5
#define MI_NW        5     // 0 rapida, 1 ctx1, 2 ctx2, 3 vol, 4 taxa de mudancas (1 s)

// janela movel incremental sobre MUDANCAS DE PRECO: [tail .. ultimo]
struct MiWin
  {
   int    win_ms;          // duracao nominal
   int    min_changes;     // minimo de mudancas (estende a janela)
   long   tail;
   long   up, dn;
   long   path2;           // soma |passo| em meios pontos
   long   sq4;             // soma passo^2 em (meio ponto)^2
  };

struct MiWinView
  {
   int    n;               // mudancas de preco na janela
   double nominal_ms;
   double eff_ms;          // duracao efetiva (tempo de mercado entre a cauda e o ultimo tick)
   double disp;            // pts
   bool   vel_valid;       // so com eff_ms > 0
   double vel;             // pts/s
   long   up, dn;
   double eff;             // eficiencia do caminho [0,1]
  };

struct MiFeatures
  {
   bool      valid;
   double    bid, ask, mid, spread_pts;
   MiWinView w[3];         // rapida, ctx1, ctx2
   bool      accel_valid;
   double    accel;        // pts/s2 (rapida vs ctx1, duracoes efetivas comparaveis)
   double    vol_rms;      // pts, RMS dos passos na janela de vol, normalizado por 1 s de tempo efetivo
   double    vol_eff_ms;
   int       vol_n;
   double    price_rate;   // mudancas de preco por segundo (1 s)
   double    quote_rate;   // atualizacoes de cotacao por segundo (1 s)
   int       run_up, run_dn;
   double    run_span_ms;
  };

struct MiCycle
  {
   long   id;
   int    dir;
   double score, expected, cost_est, spread_sig;
   string trig;
   double req_price, fill_price, entry_slip_pts;
   double req_vol, fill_vol;
   ulong  entry_req_id, entry_order, entry_deal;
   ulong  pos_ticket, pos_id;
   ulong  signal_msc, open_msc;
   double mfe, mae, peak;
   ulong  peak_msc;          // hora do ultimo novo pico (progresso)
   double floor_pts, trail_dist;
   int    trail;
   double peak_vel;
   double exit_req_price;
   ulong  exit_req_msc, exit_req_id;
   string exit_reason;
   double exit_vel, exit_exh, exit_pullback;
   double t2d_us, d2s_us, s2t_ms, close_lat_ms;
   ulong  send_us, close_send_us;
   int    reject_count;
  };

struct MiMark
  {
   bool   active;
   long   id;
   int    dir;
   ulong  t0;
   double mid0, bid0, ask0, spread0, cost_est;
   double score, expected;
   string trig, ctx, gate;
   bool   entered;
   int    done;              // horizontes preenchidos
   double exec_h[MI_NH];     // markout executavel (pts)
   double mid_h[MI_NH];      // markout mid (pts)
   double mfe, mae;          // executavel, ate 1000 ms
  };

//+------------------------------------------------------------------+
//| GLOBAIS                                                          |
//+------------------------------------------------------------------+
CLZM2Host     g_ui;
string        g_sym = "";

// simbolo
double        g_point = 0.0, g_tick_size = 0.0, g_tick_value = 0.0, g_pt_value_lot = 0.0;
double        g_vol_min = 0.0, g_vol_max = 0.0, g_vol_step = 0.0;
int           g_digits = 0, g_stops_level = 0, g_freeze_level = 0;
double        g_commission_pts = 0.0;
bool          g_hedging = true;
ENUM_ORDER_TYPE_FILLING g_filling = ORDER_FILLING_FOK;
string        g_currency = "";

// buffer de mudancas de preco
ulong         g_t[MI_BUF];
double        g_mid[MI_BUF], g_bid[MI_BUF], g_ask[MI_BUF];
long          g_step2[MI_BUF];
long          g_seq = 0;
MiWin         g_win[MI_NW];
int           g_run_up = 0, g_run_dn = 0;
ulong         g_run_start = 0;

// atualizacoes de cotacao (todas as validas)
ulong         g_qt[MI_BUF];
long          g_qseq = 0, g_qtail = 0;
double        g_last_q_bid = 0.0, g_last_q_ask = 0.0;
ulong         g_last_q_msc = 0;
double        g_last_q_last = 0.0, g_last_q_vol = 0.0;
uint          g_last_q_flags = 0;

// contadores do feed
long          g_quote_updates = 0;    // atualizacoes validas (com ou sem mudanca de preco)
long          g_price_changes = 0;    // mudancas de bid/ask/mid
long          g_up_steps = 0, g_dn_steps = 0;
long          g_same_ms = 0;          // eventos no mesmo time_msc do anterior
long          g_dup_exact = 0;        // duplicata exata descartada
long          g_invalid_ticks = 0;
long          g_out_of_order = 0;
long          g_ticks_total = 0;
long          g_rejects = 0;

// ingestao
ulong         g_last_msc = 0;
int           g_last_msc_skip = 0;
ulong         g_last_tick_local_us = 0;
int           g_batch_n = 0;
double        g_batch_span_ms = 0.0;
double        g_ingest_us = 0.0;
long          g_batch_max = 0;

// spread
double        g_spr[MI_SPR_N];
int           g_spr_head = 0, g_spr_count = 0;
double        g_spr_median = 0.0;

// estado
ENUM_MI_STATE g_state = ST_DISARMED;
string        g_reason = "INICIO";
MiFeatures    g_f;
double        g_qbid = 0.0, g_qask = 0.0;        // cotacao atual executavel (SymbolInfoTick)
bool          g_qvalid = false;
double        g_score_buy = 0.0, g_score_sell = 0.0;
double        g_em_buy = 0.0, g_em_sell = 0.0, g_cost_pts = 0.0;
bool          g_fire_buy = false, g_fire_sell = false;
bool          g_prev_fire_buy = false, g_prev_fire_sell = false;
string        g_trig_buy = "", g_trig_sell = "";
string        g_gate = "INICIO";
string        g_last_entry_reason = "-", g_last_exit_reason = "-";
double        g_exh_score = 0.0;
MiCycle       g_cyc;
long          g_cycle_seq = 0;
long          g_signal_seq = 0;
ulong         g_req_id = 0;
ulong         g_req_send_us = 0;
ulong         g_req_msc = 0;
ulong         g_reject_until = 0;
ulong         g_safe_clean_since = 0;
datetime      g_pause_until = 0;
ulong         g_tick_recv_us = 0;
ulong         g_req_times[256];
int           g_req_head = 0;
ulong         g_cycle_starts[600];
int           g_cs_head = 0;

// OCO
double        g_oco_center = 0.0;
ulong         g_oco_last_mod = 0;

// diario
int           g_day_key = 0;
double        g_day_net = 0.0;
int           g_day_cycles = 0, g_day_wins = 0, g_loss_streak = 0;
bool          g_daily_locked = false;
double        g_comm_real_sum = 0.0, g_comm_real_lots = 0.0;   // comissao real medida nos deals

// conexao e trabalho adiado
bool          g_connected = true;
bool          g_need_reconcile = false;
bool          g_pending_finalize = false;
bool          g_pending_reconcile = false;

// latencias locais
double        g_lat_t2d[MI_LAT_N], g_lat_d2s[MI_LAT_N], g_lat_s2t[MI_LAT_N];
int           g_lat_t2d_n = 0, g_lat_d2s_n = 0, g_lat_s2t_n = 0;
int           g_lat_t2d_h = 0, g_lat_d2s_h = 0, g_lat_s2t_h = 0;
double        g_p95_t2d = 0.0, g_p95_d2s = 0.0, g_p95_s2t = 0.0;

// markout
MiMark        g_mark[MI_MARK_N];
int           g_horizons[MI_NH] = {50, 100, 250, 500, 1000};

// CSV
string        g_evbuf[MI_EVBUF];
int           g_evn = 0;
long          g_ev_lost = 0;
string        g_cycbuf[512];
int           g_cycn = 0;
string        g_sigbuf[MI_EVBUF];
int           g_sign = 0;
long          g_sig_lost = 0;
long          g_cyc_lost = 0;
ulong         g_last_flush_us = 0;
string        g_dir_files = "XAUUSD_MicroImpulse_v110";

//+------------------------------------------------------------------+
//| UTILITARIOS                                                      |
//+------------------------------------------------------------------+
double Clamp01(const double v) { return (v < 0.0) ? 0.0 : ((v > 1.0) ? 1.0 : v); }
double ClampD(const double v, const double a, const double b) { return (v < a) ? a : ((v > b) ? b : v); }
long   SeqIdx(const long s) { return s % MI_BUF; }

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
   return (cur >= a || cur < b);
  }

string StateStr(const ENUM_MI_STATE s)
  {
   switch(s)
     {
      case ST_DISARMED:   return "DISARMED";
      case ST_ARMED:      return "ARMED_BOTH";
      case ST_ENTRY_SENT: return "ENTRY_SENT";
      case ST_POSITION:   return "POSITION";
      case ST_CLOSE_SENT: return "CLOSE_SENT";
      case ST_RECONCILE:  return "RECONCILE";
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
      case TR_DEFENSE:   return "TRAIL_DEFENSE";
     }
   return "?";
  }

string VolModeStr()
  {
   if(InpTrailVolMode == MI_TVOL_RANGE) return "RANGE";
   if(InpTrailVolMode == MI_TVOL_RMS)   return "RMS";
   return "ROBUST";
  }

// tempo de mercado (ms do ultimo tick); nunca o relogio do PC
ulong NowMsc() { return (g_last_msc > 0) ? g_last_msc : (ulong)TimeCurrent() * 1000ULL; }

string MscStr(const ulong msc)
  {
   if(msc == 0) return "";
   return TimeToString((datetime)(msc / 1000), TIME_DATE | TIME_SECONDS) + StringFormat(".%03d", (int)(msc % 1000));
  }

string D(const double v, const int dg) { return DoubleToString(v, dg); }
string L(const long v) { return IntegerToString(v); }
string U(const ulong v) { return StringFormat("%I64u", v); }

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
//| TELEMETRIA (buffer em memoria; gravacao no OnTimer)              |
//+------------------------------------------------------------------+
string EvHeader()
  {
   return "server_time;market_msc;local_us;cycle_id;event;state;dir;"
          "bid;ask;mid;spread_pts;spread_median;tick_flags;last;volume;quote_updates;price_changes;up_steps;down_steps;same_ms;dup_exact;"
          "feed_age_ms;backlog_ticks;backlog_span_ms;ingest_us;"
          "fast_nom_ms;fast_eff_ms;fast_n;fast_disp;fast_vel_valid;fast_vel;fast_up;fast_dn;fast_eff;"
          "ctx1_nom_ms;ctx1_eff_ms;ctx1_n;ctx1_disp;ctx1_vel_valid;ctx1_vel;ctx1_eff;"
          "ctx2_nom_ms;ctx2_eff_ms;ctx2_n;ctx2_disp;ctx2_vel_valid;ctx2_vel;ctx2_eff;"
          "accel_valid;accel;run_up;run_dn;run_span_ms;price_rate;quote_rate;vol_rms;"
          "fire_buy;fire_sell;trig_buy;trig_sell;score_buy;score_sell;expected_buy;expected_sell;cost_est_pts;commission_pts;"
          "gate;rejects;detail";
  }

string FeatSnapshot()
  {
   string r = "";
   r += D(g_f.bid, g_digits) + ";" + D(g_f.ask, g_digits) + ";" + D(g_f.mid, g_digits + 1) + ";" + D(g_f.spread_pts, 1) + ";" + D(g_spr_median, 1) + ";";
   r += StringFormat("%u", g_last_q_flags) + ";" + D(g_last_q_last, g_digits) + ";" + D(g_last_q_vol, 2) + ";";
   r += L(g_quote_updates) + ";" + L(g_price_changes) + ";" + L(g_up_steps) + ";" + L(g_dn_steps) + ";" + L(g_same_ms) + ";" + L(g_dup_exact) + ";";
   double age = (g_last_tick_local_us > 0 && !MQLInfoInteger(MQL_TESTER)) ? (GetMicrosecondCount() - g_last_tick_local_us) / 1000.0 : 0.0;
   r += D(age, 1) + ";" + IntegerToString(g_batch_n) + ";" + D(g_batch_span_ms, 0) + ";" + D(g_ingest_us, 0) + ";";
   for(int k = 0; k < 3; k++)
     {
      r += D(g_f.w[k].nominal_ms, 0) + ";" + D(g_f.w[k].eff_ms, 0) + ";" + IntegerToString(g_f.w[k].n) + ";" + D(g_f.w[k].disp, 1) + ";" +
           (g_f.w[k].vel_valid ? "1" : "0") + ";" + (g_f.w[k].vel_valid ? D(g_f.w[k].vel, 1) : "NA") + ";";
      if(k == 0) r += L(g_f.w[k].up) + ";" + L(g_f.w[k].dn) + ";";
      r += D(g_f.w[k].eff, 2) + ";";
     }
   r += (g_f.accel_valid ? "1" : "0") + string(";") + (g_f.accel_valid ? D(g_f.accel, 1) : "NA") + ";";
   r += IntegerToString(g_f.run_up) + ";" + IntegerToString(g_f.run_dn) + ";" + D(g_f.run_span_ms, 0) + ";";
   r += D(g_f.price_rate, 1) + ";" + D(g_f.quote_rate, 1) + ";" + D(g_f.vol_rms, 1) + ";";
   r += (g_fire_buy ? "1" : "0") + string(";") + (g_fire_sell ? "1" : "0") + ";" + g_trig_buy + ";" + g_trig_sell + ";";
   r += D(g_score_buy, 1) + ";" + D(g_score_sell, 1) + ";" + D(g_em_buy, 1) + ";" + D(g_em_sell, 1) + ";" + D(g_cost_pts, 1) + ";" + D(g_commission_pts, 1) + ";";
   return r;
  }

void Ev(const string event, const int dir, const string detail)
  {
   if(InpDebugLevel >= 2)
      PrintFormat("%s | %s | dir=%d | %s", MI_NAME, event, dir, detail);
   if(!InpCSVTelemetry) return;
   if(g_evn >= MI_EVBUF) { g_ev_lost++; return; }
   g_evbuf[g_evn++] = TimeToString(TimeTradeServer(), TIME_DATE | TIME_SECONDS) + ";" + U(NowMsc()) + ";" + U(GetMicrosecondCount()) + ";" +
                      L(g_cyc.id) + ";" + event + ";" + StateStr(g_state) + ";" + IntegerToString(dir) + ";" +
                      FeatSnapshot() + g_gate + ";" + L(g_rejects) + ";" + detail;
  }

string CycHeader()
  {
   return "cycle_id;symbol;magic;account_mode;build;currency;dir;trigger;signal_time;open_time;close_time;score_aux;expected_move_pts;"
          "cost_est_pts;spread_at_signal;requested_price;fill_price;entry_slippage_pts;requested_volume;filled_volume;"
          "mfe_pts;mae_pts;peak_pts;trail_state;trail_floor_pts;trail_distance_pts;trail_vol_mode;"
          "exit_reason;exit_pullback_pts;exit_velocity;exit_exhaustion;exit_req_price;exit_price;exit_slippage_pts;"
          "gross_pnl;commission_real;commission_est;swap;fee;net_pnl;net_pts;hold_ms;"
          "tick_size;point;tick_value;value_per_point_lot;"
          "tick_to_decision_us;decision_to_send_us;send_to_transaction_ms;close_latency_ms;rejects;"
          "entry_request_id;entry_order;entry_deal;exit_request_id;exit_deal";
  }

string SigHeader()
  {
   return "signal_id;signal_time;dir;entered;gate;trigger;context;score_aux;expected_move_pts;bid0;ask0;mid0;spread0;cost_est_pts;"
          "exec_50ms;exec_100ms;exec_250ms;exec_500ms;exec_1000ms;mid_50ms;mid_100ms;mid_250ms;mid_500ms;mid_1000ms;"
          "mfe_exec_1s;mae_exec_1s;net_est_250ms;net_est_500ms;net_est_1000ms";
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
   if(!InpCSVTelemetry) { g_evn = 0; g_cycn = 0; g_sign = 0; return; }
   MqlDateTime t;
   TimeToStruct(TimeTradeServer(), t);
   string base = StringFormat("%s\\%s_%I64u_", g_dir_files, g_sym, InpMagic);
   if(g_ev_lost > 0 || g_sig_lost > 0 || g_cyc_lost > 0)
     {
      // perda de telemetria nunca e silenciosa
      PrintFormat("%s | TELEMETRY_LOSS | eventos %I64d | sinais %I64d | ciclos %I64d (buffer cheio)", MI_NAME, g_ev_lost, g_sig_lost, g_cyc_lost);
      string note = StringFormat("eventos %I64d sinais %I64d ciclos %I64d", g_ev_lost, g_sig_lost, g_cyc_lost);
      g_ev_lost = 0; g_sig_lost = 0; g_cyc_lost = 0;
      if(g_evn < MI_EVBUF) g_evbuf[g_evn++] = TimeToString(TimeTradeServer(), TIME_DATE | TIME_SECONDS) + ";" + U(NowMsc()) + ";" +
                                               U(GetMicrosecondCount()) + ";0;TELEMETRY_LOSS;" + StateStr(g_state) + ";0;" +
                                               FeatSnapshot() + g_gate + ";" + L(g_rejects) + ";" + note;
     }
   if(g_evn > 0)  { CsvAppend(base + StringFormat("events_%04d%02d%02d.csv", t.year, t.mon, t.day), EvHeader(), g_evbuf, g_evn); g_evn = 0; }
   if(g_sign > 0) { CsvAppend(base + StringFormat("signals_%04d%02d%02d.csv", t.year, t.mon, t.day), SigHeader(), g_sigbuf, g_sign); g_sign = 0; }
   if(g_cycn > 0) { CsvAppend(base + StringFormat("cycles_%04d%02d.csv", t.year, t.mon), CycHeader(), g_cycbuf, g_cycn); g_cycn = 0; }
  }

//+------------------------------------------------------------------+
//| DIAGNOSTICO DO SIMBOLO [BUG-12]                                  |
//+------------------------------------------------------------------+
bool LoadSymbolSpec(string &err)
  {
   g_digits       = (int)SymbolInfoInteger(g_sym, SYMBOL_DIGITS);
   g_point        = SymbolInfoDouble(g_sym, SYMBOL_POINT);
   g_tick_size    = SymbolInfoDouble(g_sym, SYMBOL_TRADE_TICK_SIZE);
   double tv_loss = SymbolInfoDouble(g_sym, SYMBOL_TRADE_TICK_VALUE_LOSS);
   double tv_prof = SymbolInfoDouble(g_sym, SYMBOL_TRADE_TICK_VALUE_PROFIT);
   double tv      = SymbolInfoDouble(g_sym, SYMBOL_TRADE_TICK_VALUE);
   g_tick_value   = (tv_loss > 0.0) ? tv_loss : tv;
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
   string pcur    = SymbolInfoString(g_sym, SYMBOL_CURRENCY_PROFIT);
   string mcur    = SymbolInfoString(g_sym, SYMBOL_CURRENCY_MARGIN);
   g_currency     = AccountInfoString(ACCOUNT_CURRENCY);

   if((fill & SYMBOL_FILLING_FOK) != 0)      g_filling = ORDER_FILLING_FOK;
   else if((fill & SYMBOL_FILLING_IOC) != 0) g_filling = ORDER_FILLING_IOC;
   else                                      g_filling = ORDER_FILLING_RETURN;

   g_hedging = ((ENUM_ACCOUNT_MARGIN_MODE)AccountInfoInteger(ACCOUNT_MARGIN_MODE) == ACCOUNT_MARGIN_MODE_RETAIL_HEDGING);
   // valor de 1 ponto (SYMBOL_POINT) por 1.00 lote, na moeda da conta, pelas propriedades reais do simbolo
   g_pt_value_lot   = (g_tick_size > 0.0) ? g_tick_value * g_point / g_tick_size : 0.0;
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
                              "moedas lucro %s margem %s conta %s | valor do ponto por 1.00 lote %.5f | volume min %.2f max %.2f step %.2f | "
                              "spread %d (%s) | stops level %d | freeze level %d | execucao %s | modo %s | filling %s | conta %s | "
                              "sessoes hoje: %s | comissao input %.2f/lote = %.2f pts",
                              g_sym, g_digits, D(g_point, g_digits), D(g_tick_size, g_digits), tv_loss, tv_prof, csize,
                              pcur, mcur, g_currency, g_pt_value_lot, g_vol_min, g_vol_max, g_vol_step,
                              (int)spr, sprfloat ? "flutuante" : "fixo", g_stops_level, g_freeze_level,
                              EnumToString((ENUM_SYMBOL_TRADE_EXECUTION)exe), EnumToString((ENUM_SYMBOL_TRADE_MODE)tmode),
                              EnumToString(g_filling), g_hedging ? "HEDGING" : "NETTING", sess, InpCommissionPerLot, g_commission_pts);
   PrintFormat("%s | INIT | %s", MI_NAME, diag);
   Ev("INIT_SYMBOL", 0, diag);

   if(g_point <= 0.0)       { err = "SYMBOL_POINT invalido";           return false; }
   if(g_tick_size <= 0.0)   { err = "SYMBOL_TRADE_TICK_SIZE invalido"; return false; }
   if(g_tick_value <= 0.0)  { err = "tick value invalido";             return false; }
   if(g_vol_min <= 0.0 || g_vol_step <= 0.0 || g_vol_max < g_vol_min) { err = "volume min/max/step invalido"; return false; }
   if(tmode == SYMBOL_TRADE_MODE_DISABLED) { err = "negociacao desabilitada no simbolo"; return false; }
   return true;
  }

// [BUG-12] comissao real por lote medida no historico (30 dias) do simbolo, comparada com o input
void MeasureRealCommission()
  {
   if(MQLInfoInteger(MQL_TESTER)) return;
   datetime to = TimeTradeServer() + 60, from = to - 30 * 86400;
   if(!HistorySelect(from, to)) return;
   double c = 0.0, lots = 0.0;
   int n = HistoryDealsTotal();
   for(int i = 0; i < n; i++)
     {
      ulong d = HistoryDealGetTicket(i);
      if(d == 0) continue;
      if(HistoryDealGetString(d, DEAL_SYMBOL) != g_sym) continue;
      long en = HistoryDealGetInteger(d, DEAL_ENTRY);
      c += HistoryDealGetDouble(d, DEAL_COMMISSION) + HistoryDealGetDouble(d, DEAL_FEE);
      if(en == DEAL_ENTRY_IN) lots += HistoryDealGetDouble(d, DEAL_VOLUME);
     }
   if(lots > 0.0)
     {
      double per_lot = -c / lots;
      bool div = (MathAbs(per_lot - InpCommissionPerLot) > 0.2 * MathMax(1.0, InpCommissionPerLot));
      PrintFormat("%s | COMMISSION_CHECK | historico 30 dias do simbolo: %.2f %s por 1.00 lote ida+volta (input %.2f)%s",
                  MI_NAME, per_lot, g_currency, InpCommissionPerLot, div ? " | DIVERGENTE: conferir InpCommissionPerLot" : "");
      Ev("COMMISSION_CHECK", 0, StringFormat("historico %.2f por lote | input %.2f%s", per_lot, InpCommissionPerLot, div ? " | DIVERGENTE" : ""));
     }
  }

//+------------------------------------------------------------------+
//| TICK ENGINE [BUG-01/02/03/08]                                    |
//+------------------------------------------------------------------+
void WinInit(MiWin &w, const int win_ms, const int min_changes)
  {
   w.win_ms = win_ms; w.min_changes = min_changes;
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

// cauda sai enquanto estiver fora do tempo nominal E a janela tiver mais que o minimo de mudancas.
// Quando o minimo estende a janela, a duracao efetiva (registrada) fica maior que a nominal [BUG-02].
void WinAdvance(MiWin &w, const long newest)
  {
   ulong tn = g_t[SeqIdx(newest)];
   while(w.tail < newest)
     {
      bool too_old  = (tn - g_t[SeqIdx(w.tail)]) > (ulong)w.win_ms;
      bool too_many = (newest - w.tail) > w.min_changes;
      bool overflow = (newest - w.tail) >= (MI_BUF - 2);
      if(!overflow && !(too_old && too_many)) break;
      WinRemoveStep(w, g_step2[SeqIdx(w.tail + 1)]);
      w.tail++;
     }
  }

void EngineInit()
  {
   WinInit(g_win[0], InpFastWindowMs, InpFastMinChanges);
   WinInit(g_win[1], InpCtxWindow1Ms, InpFastMinChanges);
   WinInit(g_win[2], InpCtxWindow2Ms, InpFastMinChanges);
   WinInit(g_win[3], InpVolWindowMs, 2);
   WinInit(g_win[4], 1000, 0);
   g_seq = 0; g_qseq = 0; g_qtail = 0;
   g_run_up = 0; g_run_dn = 0; g_run_start = 0;
   g_last_q_bid = 0.0; g_last_q_ask = 0.0; g_last_q_msc = 0;
  }

void UpdateMarkouts(const ulong t, const double bid, const double ask, const double mid);

void PushTick(const MqlTick &tk)
  {
   g_ticks_total++;
   double bid = tk.bid, ask = tk.ask;
   if(bid <= 0.0 || ask <= 0.0 || ask < bid) { g_invalid_ticks++; return; }        // cotacao invalida
   ulong tm = (ulong)tk.time_msc;
   if(g_last_q_msc > 0 && tm < g_last_q_msc) { g_out_of_order++; return; }         // fora de ordem
   // duplicata exata (todos os campos iguais) nao e um evento novo
   if(g_last_q_msc > 0 && tm == g_last_q_msc && bid == g_last_q_bid && ask == g_last_q_ask &&
      tk.last == g_last_q_last && tk.volume_real == g_last_q_vol && tk.flags == g_last_q_flags)
     { g_dup_exact++; return; }

   // atualizacao de cotacao valida (com ou sem mudanca de preco) [BUG-03]
   g_quote_updates++;
   if(g_last_q_msc > 0 && tm == g_last_q_msc) g_same_ms++;
   g_qt[SeqIdx(g_qseq)] = tm;
   g_qseq++;
   while(g_qtail < g_qseq - 1 && (tm - g_qt[SeqIdx(g_qtail)] > 1000 || g_qseq - g_qtail >= MI_BUF - 2)) g_qtail++;
   double half_tick = ((g_tick_size > 0.0) ? g_tick_size : g_point) * 0.5;
   bool price_changed = (g_last_q_msc == 0) || MathAbs(bid - g_last_q_bid) >= half_tick || MathAbs(ask - g_last_q_ask) >= half_tick;
   g_last_q_bid = bid; g_last_q_ask = ask; g_last_q_msc = tm;
   g_last_q_last = tk.last; g_last_q_vol = tk.volume_real; g_last_q_flags = tk.flags;

   double sp = (ask - bid) / g_point;
   g_spr[g_spr_head] = sp;
   g_spr_head = (g_spr_head + 1) % MI_SPR_N;
   if(g_spr_count < MI_SPR_N) g_spr_count++;

   if(!price_changed) return;

   // mudanca de preco: entra no buffer de trajetoria
   g_price_changes++;
   long s = g_seq;
   long i = SeqIdx(s);
   g_t[i]   = tm;
   g_bid[i] = bid;
   g_ask[i] = ask;
   g_mid[i] = (bid + ask) * 0.5;
   long st = 0;
   if(s > 0) st = (long)MathRound(2.0 * (g_mid[i] - g_mid[SeqIdx(s - 1)]) / g_point);   // meios pontos (mid pode ter meio ponto)
   g_step2[i] = st;
   g_seq++;
   if(st > 0)
     {
      g_up_steps++;
      if(g_run_up == 0) g_run_start = (s > 0) ? g_t[SeqIdx(s - 1)] : tm;
      g_run_up++; g_run_dn = 0;
     }
   else if(st < 0)
     {
      g_dn_steps++;
      if(g_run_dn == 0) g_run_start = (s > 0) ? g_t[SeqIdx(s - 1)] : tm;
      g_run_dn++; g_run_up = 0;
     }
   for(int w = 0; w < MI_NW; w++)
     {
      if(s > 0) WinAddStep(g_win[w], st);
      WinAdvance(g_win[w], s);
     }
   UpdateMarkouts(tm, bid, ask, g_mid[i]);
  }

// recupera TODOS os ticks ainda nao processados, em ordem, com deduplicacao de borda; mede o lote [BUG-08]
void IngestTicks()
  {
   ulong us0 = GetMicrosecondCount();
   g_batch_n = 0;
   g_batch_span_ms = 0.0;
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
            g_batch_n = 1;
           }
         g_ingest_us = (double)(GetMicrosecondCount() - us0);
         return;
        }
      for(int i = 0; i < copied; i++) PushTick(batch[i]);
      g_batch_n = 1;   // historico inicial: aquecimento, nao conta como atraso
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
            g_batch_n = 1;
           }
         g_ingest_us = (double)(GetMicrosecondCount() - us0);
         return;
        }
      int skipped = 0, fresh = 0;
      ulong first_t = 0;
      for(int i = 0; i < copied; i++)
        {
         if((ulong)batch[i].time_msc == g_last_msc && skipped < g_last_msc_skip) { skipped++; continue; }
         if(first_t == 0) first_t = (ulong)batch[i].time_msc;
         PushTick(batch[i]);
         fresh++;
        }
      g_batch_n = fresh;
      if(fresh > g_batch_max) g_batch_max = fresh;
      if(fresh > 1) g_batch_span_ms = (double)((ulong)batch[copied - 1].time_msc - first_t);
      if(fresh == 0) { g_ingest_us = (double)(GetMicrosecondCount() - us0); return; }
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
   g_ingest_us = (double)(GetMicrosecondCount() - us0);
  }

void ViewWindow(const int w, MiWinView &v)
  {
   long newest = g_seq - 1;
   long tl = g_win[w].tail;
   v.n = (int)(newest - tl);
   v.nominal_ms = g_win[w].win_ms;
   v.eff_ms = (double)(g_t[SeqIdx(newest)] - g_t[SeqIdx(tl)]);
   v.disp = (g_mid[SeqIdx(newest)] - g_mid[SeqIdx(tl)]) / g_point;
   // [BUG-01] velocidade so com tempo de mercado observado > 0; nada de duracao inventada
   v.vel_valid = (v.n > 0 && v.eff_ms > 0.0);
   v.vel = v.vel_valid ? v.disp / (v.eff_ms / 1000.0) : 0.0;
   v.up = g_win[w].up;
   v.dn = g_win[w].dn;
   double path = g_win[w].path2 / 2.0;
   v.eff = (path > 0.0) ? MathAbs(v.disp) / path : 0.0;
  }

void ComputeFeatures()
  {
   g_f.valid = false;
   if(g_seq < MathMax(3, InpFastMinChanges + 1)) return;
   long k0 = SeqIdx(g_seq - 1);
   // cotacao de referencia = ultima atualizacao valida do feed (pode nao ter mudado o preco)
   g_f.bid = g_last_q_bid;
   g_f.ask = g_last_q_ask;
   g_f.mid = (g_f.bid + g_f.ask) * 0.5;
   g_f.spread_pts = (g_f.ask - g_f.bid) / g_point;
   for(int k = 0; k < 3; k++) ViewWindow(k, g_f.w[k]);
   // aceleracao: so entre janelas comparaveis (duracoes efetivas validas e diferentes)
   g_f.accel_valid = (g_f.w[0].vel_valid && g_f.w[1].vel_valid && g_f.w[1].eff_ms > g_f.w[0].eff_ms);
   g_f.accel = g_f.accel_valid ? (g_f.w[0].vel - g_f.w[1].vel) / ((g_f.w[1].eff_ms - g_f.w[0].eff_ms) / 2000.0) : 0.0;
   // volatilidade curta RMS normalizada por 1 s de tempo efetivo
   long newest = g_seq - 1;
   g_f.vol_n = (int)(newest - g_win[3].tail);
   g_f.vol_eff_ms = (double)(g_t[k0] - g_t[SeqIdx(g_win[3].tail)]);
   double rms = MathSqrt((double)g_win[3].sq4) / 2.0;
   g_f.vol_rms = (g_f.vol_eff_ms > 0.0) ? rms * MathSqrt(1000.0 / MathMax(g_f.vol_eff_ms, 1.0)) : rms;
   g_f.price_rate = (double)(newest - g_win[4].tail);
   g_f.quote_rate = (double)(g_qseq - g_qtail);
   g_f.run_up = g_run_up;
   g_f.run_dn = g_run_dn;
   g_f.run_span_ms = (g_run_start > 0) ? (double)(g_t[k0] - g_run_start) : 0.0;
   g_f.valid = true;
  }

// medidas de volatilidade da janela fixa (so durante a posicao; laco limitado a janela) [BUG-11]
void TrailVolMeasures(double &vrange, double &vrms, double &vrobust)
  {
   vrange = 0.0; vrms = g_f.vol_rms; vrobust = 0.0;
   long newest = g_seq - 1;
   long tl = g_win[3].tail;
   if(newest - tl < 1) return;
   double mx = g_mid[SeqIdx(tl)], mn = mx;
   int n = (int)(newest - tl);
   double a[];
   ArrayResize(a, n);
   for(long s = tl + 1; s <= newest; s++)
     {
      double m = g_mid[SeqIdx(s)];
      if(m > mx) mx = m;
      if(m < mn) mn = m;
      a[(int)(s - tl - 1)] = MathAbs((double)g_step2[SeqIdx(s)]) / 2.0;
     }
   vrange = (mx - mn) / g_point;
   ArraySort(a);
   vrobust = a[n / 2] * MathSqrt((double)n);
  }

//+------------------------------------------------------------------+
//| GATILHO RAPIDO + CONFIRMACAO MINIMA [BUG-04]                     |
//+------------------------------------------------------------------+
bool FastTrigger(const int d, string &why)
  {
   why = "";
   if(!g_f.valid || g_f.w[0].n < 1) return false;
   double dispd = d * g_f.w[0].disp;
   bool disp_ok = (InpTriggerDispPts > 0.0 && dispd >= InpTriggerDispPts);
   int  run = (d > 0) ? g_f.run_up : g_f.run_dn;
   bool seq_ok = (InpTriggerSeqSteps > 0 && run >= InpTriggerSeqSteps && g_f.run_span_ms <= InpSeqMaxSpanMs);
   if(!disp_ok && !seq_ok) return false;
   // confirmacao minima: aceleracao favoravel OU persistencia direcional (uma basta)
   bool acc_ok  = InpUseAccelConfirm && g_f.accel_valid && d * g_f.accel > 0.0;
   long fav = (d > 0) ? g_f.w[0].up : g_f.w[0].dn;
   long tot = g_f.w[0].up + g_f.w[0].dn;
   double ratio = (tot > 0) ? (double)fav / tot : 0.0;
   bool pers_ok = InpUsePersistConfirm && tot > 0 && ratio >= InpPersistMinRatio;
   bool any_conf = InpUseAccelConfirm || InpUsePersistConfirm;
   if(any_conf && !acc_ok && !pers_ok) return false;
   why = StringFormat("%s%s|%s%s|d=%.1f n=%d eff_ms=%.0f run=%d ratio=%.2f",
                      disp_ok ? "DISP" : "", seq_ok ? (disp_ok ? "+SEQ" : "SEQ") : "",
                      acc_ok ? "ACC" : "", pers_ok ? (acc_ok ? "+PERS" : "PERS") : "",
                      dispd, g_f.w[0].n, g_f.w[0].eff_ms, run, ratio);
   return true;
  }

string ContextStr(const int d)
  {
   return StringFormat("ctx1 %+.1f/%.0fms ctx2 %+.1f/%.0fms eff %.2f/%.2f",
                       d * g_f.w[1].disp, g_f.w[1].eff_ms, d * g_f.w[2].disp, g_f.w[2].eff_ms, g_f.w[1].eff, g_f.w[2].eff);
  }

// score auxiliar 0-100: telemetria (veto so no modo experimental)
double AuxScore(const int d)
  {
   if(!g_f.valid) return 0.0;
   double v  = g_f.w[0].vel_valid ? d * g_f.w[0].vel : 0.0;
   double s1 = Clamp01(0.5 * v / MathMax(1e-9, InpVelRefPtsSec) + 0.5 * d * g_f.w[0].disp / MathMax(1e-9, InpTriggerDispPts * 2.0));
   double s2 = g_f.accel_valid ? Clamp01(d * g_f.accel / MathMax(1e-9, InpAccelRefPtsSec2)) : 0.0;
   long fav = (d > 0) ? g_f.w[0].up : g_f.w[0].dn;
   long tot = g_f.w[0].up + g_f.w[0].dn;
   double s3 = (tot > 0) ? (double)fav / tot : 0.0;
   int ok = 0, all = 0;
   for(int k = 0; k < 3; k++) { if(g_f.w[k].n <= 0) continue; all++; if(d * g_f.w[k].disp > 0.0) ok++; }
   double s4 = (all > 0) ? (double)ok / all : 0.0;
   double s5 = Clamp01(1.0 - g_f.spread_pts / MathMax(1e-9, InpMaxSpreadPts));
   double ws = InpWeightDispVel + InpWeightAccel + InpWeightPersistence + InpWeightContext + InpWeightSpread;
   if(ws <= 0.0) return 0.0;
   return 100.0 * (InpWeightDispVel * s1 + InpWeightAccel * s2 + InpWeightPersistence * s3 + InpWeightContext * s4 + InpWeightSpread * s5) / ws;
  }

// [BUG-05] projecao linear: so telemetria (gate opcional, desligado)
double ExpectedMove(const int d)
  {
   if(!g_f.valid || !g_f.w[1].vel_valid) return 0.0;
   double v = d * g_f.w[1].vel;
   if(v <= 0.0) return 0.0;
   return v * InpExpectedHorizonMs / 1000.0;
  }

// exaustao do impulso a favor da posicao (0-100); so com features validas
double ExhaustionScore(const int d, const double peak_vel)
  {
   if(!g_f.valid) return 0.0;
   double cur  = g_f.w[0].vel_valid ? d * g_f.w[0].vel : 0.0;
   double drop = (peak_vel > 0.0) ? Clamp01(1.0 - cur / peak_vel) : 0.0;
   double cacc = g_f.accel_valid ? Clamp01(-d * g_f.accel / MathMax(1e-9, InpAccelRefPtsSec2)) : 0.0;
   double ineff = (d * g_f.w[1].disp < 0.0) ? 1.0 : Clamp01((0.4 - g_f.w[1].eff) / 0.4);
   int    run  = (d > 0) ? g_f.run_dn : g_f.run_up;
   double crun = Clamp01((double)run / 4.0);
   return 100.0 * (0.30 * drop + 0.25 * cacc + 0.20 * ineff + 0.25 * crun);
  }

//+------------------------------------------------------------------+
//| MARKOUT DE CADA SINAL [BUG-05 / Fase B]                          |
//+------------------------------------------------------------------+
void RegisterSignal(const int d, const bool entered, const string gate, const string trig)
  {
   int slot = -1;
   for(int i = 0; i < MI_MARK_N; i++) if(!g_mark[i].active) { slot = i; break; }
   g_signal_seq++;
   if(slot < 0) { g_sig_lost++; return; }
   g_mark[slot].active   = true;
   g_mark[slot].id       = g_signal_seq;
   g_mark[slot].dir      = d;
   g_mark[slot].t0       = NowMsc();
   g_mark[slot].bid0     = g_qvalid ? g_qbid : g_f.bid;
   g_mark[slot].ask0     = g_qvalid ? g_qask : g_f.ask;
   g_mark[slot].mid0     = (g_mark[slot].bid0 + g_mark[slot].ask0) * 0.5;
   g_mark[slot].spread0  = (g_mark[slot].ask0 - g_mark[slot].bid0) / g_point;
   g_mark[slot].cost_est = g_commission_pts + 2.0 * InpSlippageEstPts;     // base executavel: spread ja esta no preco
   g_mark[slot].score    = (d > 0) ? g_score_buy : g_score_sell;
   g_mark[slot].expected = (d > 0) ? g_em_buy : g_em_sell;
   g_mark[slot].trig     = trig;
   g_mark[slot].ctx      = ContextStr(d);
   g_mark[slot].gate     = gate;
   g_mark[slot].entered  = entered;
   g_mark[slot].done     = 0;
   g_mark[slot].mfe      = 0.0;
   g_mark[slot].mae      = 0.0;
   for(int h = 0; h < MI_NH; h++) { g_mark[slot].exec_h[h] = 0.0; g_mark[slot].mid_h[h] = 0.0; }
  }

void EmitMark(const int i)
  {
   string r = L(g_mark[i].id) + ";" + MscStr(g_mark[i].t0) + ";" + (g_mark[i].dir > 0 ? "BUY" : "SELL") + ";" +
              (g_mark[i].entered ? "1" : "0") + ";" + g_mark[i].gate + ";" + g_mark[i].trig + ";" + g_mark[i].ctx + ";" +
              D(g_mark[i].score, 1) + ";" + D(g_mark[i].expected, 1) + ";" + D(g_mark[i].bid0, g_digits) + ";" +
              D(g_mark[i].ask0, g_digits) + ";" + D(g_mark[i].mid0, g_digits + 1) + ";" + D(g_mark[i].spread0, 1) + ";" + D(g_mark[i].cost_est, 1);
   int done = g_mark[i].done;
   for(int h = 0; h < MI_NH; h++) r += ";" + (h < done ? D(g_mark[i].exec_h[h], 1) : "NA");
   for(int h = 0; h < MI_NH; h++) r += ";" + (h < done ? D(g_mark[i].mid_h[h], 1) : "NA");
   r += ";" + D(g_mark[i].mfe, 1) + ";" + D(g_mark[i].mae, 1);
   for(int h = 2; h < MI_NH; h++) r += ";" + (h < done ? D(g_mark[i].exec_h[h] - g_mark[i].cost_est, 1) : "NA");
   if(InpCSVTelemetry)
     {
      if(g_sign < MI_EVBUF) g_sigbuf[g_sign++] = r;
      else g_sig_lost++;
     }
   g_mark[i].active = false;
  }

// cada mudanca de preco (em ordem de mercado) preenche os horizontes vencidos
void UpdateMarkouts(const ulong t, const double bid, const double ask, const double mid)
  {
   for(int i = 0; i < MI_MARK_N; i++)
     {
      if(!g_mark[i].active) continue;
      if(t < g_mark[i].t0) continue;
      int d = g_mark[i].dir;
      double ex = (d > 0) ? (bid - g_mark[i].ask0) / g_point : (g_mark[i].bid0 - ask) / g_point;   // preco executavel
      ulong el = t - g_mark[i].t0;
      if(el <= 1000)
        {
         if(ex > g_mark[i].mfe) g_mark[i].mfe = ex;
         if(ex < g_mark[i].mae) g_mark[i].mae = ex;
        }
      while(g_mark[i].done < MI_NH && el >= (ulong)g_horizons[g_mark[i].done])
        {
         g_mark[i].exec_h[g_mark[i].done] = ex;
         g_mark[i].mid_h[g_mark[i].done]  = d * (mid - g_mark[i].mid0) / g_point;
         g_mark[i].done++;
        }
      if(g_mark[i].done >= MI_NH) EmitMark(i);
     }
  }

//+------------------------------------------------------------------+
//| GATES                                                            |
//+------------------------------------------------------------------+
void UpdateSpreadMedian()
  {
   if(g_spr_count <= 0) return;
   double tmp[];
   ArrayResize(tmp, g_spr_count);
   for(int i = 0; i < g_spr_count; i++) tmp[i] = g_spr[i];
   ArraySort(tmp);
   g_spr_median = tmp[g_spr_count / 2];
  }

double FeedAgeMs()
  {
   if(MQLInfoInteger(MQL_TESTER) || g_last_tick_local_us == 0) return 0.0;
   return (GetMicrosecondCount() - g_last_tick_local_us) / 1000.0;
  }

bool SpreadOk(const double spread_pts, string &why)
  {
   if(spread_pts > InpMaxSpreadPts) { why = StringFormat("SPREAD %.0f > %.0f", spread_pts, InpMaxSpreadPts); return false; }
   if(InpSpreadMedianMult > 0.0 && g_spr_median > 0.0 && spread_pts > InpSpreadMedianMult * g_spr_median)
     { why = StringFormat("SPREAD %.0f > %.1fx MEDIANA %.0f", spread_pts, InpSpreadMedianMult, g_spr_median); return false; }
   return true;
  }

bool MarketOpen(string &why)
  {
   long tmode = SymbolInfoInteger(g_sym, SYMBOL_TRADE_MODE);
   if(tmode != SYMBOL_TRADE_MODE_FULL) { why = "MERCADO " + EnumToString((ENUM_SYMBOL_TRADE_MODE)tmode); return false; }
   if(!TerminalInfoInteger(TERMINAL_TRADE_ALLOWED) || !MQLInfoInteger(MQL_TRADE_ALLOWED)) { why = "ALGO TRADING DESLIGADO"; return false; }
   MqlDateTime t;
   TimeToStruct(TimeTradeServer(), t);
   int cur = t.hour * 3600 + t.min * 60 + t.sec;
   datetime from, to;
   bool any = false, inside = false;
   for(int i = 0; i < 8; i++)
     {
      if(!SymbolInfoSessionTrade(g_sym, (ENUM_DAY_OF_WEEK)t.day_of_week, i, from, to)) break;
      any = true;
      if(to - from >= 86400) { inside = true; break; }
      int a = (int)(from % 86400), b = (int)(to % 86400);
      if((a <= b && cur >= a && cur < b) || (a > b && (cur >= a || cur < b))) { inside = true; break; }
     }
   if(any && !inside) { why = "FORA DA SESSAO DO SIMBOLO"; return false; }
   return true;
  }

bool TimeWindowOk(string &why)
  {
   MqlDateTime t;
   TimeToStruct(TimeTradeServer(), t);
   int cur = t.hour * 60 + t.min;
   if(InpUseSession)
     {
      int a = ParseHHMM(InpSessionStart), b = ParseHHMM(InpSessionEnd);
      if(a >= 0 && b >= 0 && !InWindow(cur, a, b)) { why = "FORA DA JANELA " + InpSessionStart + "-" + InpSessionEnd; return false; }
     }
   if(StringLen(InpBlockWindows) > 0)
     {
      string parts[];
      int n = StringSplit(InpBlockWindows, ';', parts);
      for(int i = 0; i < n; i++)
        {
         string ab[];
         if(StringSplit(parts[i], '-', ab) != 2) continue;
         if(InWindow(cur, ParseHHMM(ab[0]), ParseHHMM(ab[1]))) { why = "JANELA BLOQUEADA " + parts[i]; return false; }
        }
     }
   return true;
  }

bool MarginOk(const int dir, string &why)
  {
   double m = 0.0;
   double px = (dir > 0) ? g_qask : g_qbid;
   if(!OrderCalcMargin(dir > 0 ? ORDER_TYPE_BUY : ORDER_TYPE_SELL, g_sym, NormVolume(InpLots), px, m) || m <= 0.0) return true;
   double free = AccountInfoDouble(ACCOUNT_MARGIN_FREE) * InpMarginUsePct / 100.0;
   if(m > free) { why = StringFormat("MARGEM %.2f > LIVRE %.2f", m, free); return false; }
   return true;
  }

int RequestsLastSecond()
  {
   ulong now = NowMsc();
   int c = 0;
   for(int i = 0; i < ArraySize(g_req_times); i++) if(g_req_times[i] > 0 && now - g_req_times[i] < 1000) c++;
   return c;
  }

void NoteRequest()
  {
   g_req_times[g_req_head] = NowMsc();
   g_req_head = (g_req_head + 1) % ArraySize(g_req_times);
  }

// gates essenciais (secao 6.3). Devolve o codigo exato do bloqueio.
bool EntryGates(string &why)
  {
   if(!g_qvalid)                         { why = "G_FEED COTACAO INVALIDA";        return false; }
   if(!g_f.valid)                        { why = "G_FEED AMOSTRAS INSUFICIENTES";  return false; }
   if(FeedAgeMs() > InpFeedMaxAgeMs)     { why = "G_FEED OBSOLETO";                return false; }
   if(g_batch_span_ms > InpMaxBacklogMs) { why = StringFormat("G_FEED ATRASADO %.0fms", g_batch_span_ms); return false; }
   if(!g_connected)                      { why = "G_EXEC SEM CONEXAO";             return false; }
   if(g_need_reconcile)                  { why = "G_EXEC RECONCILIANDO";           return false; }
   if(g_req_id != 0)                     { why = "G_EXEC REQUEST PENDENTE";        return false; }
   if(g_ui.Paused())                     { why = "G_EXEC PAUSADO PELO USUARIO";    return false; }
   if(NowMsc() < g_reject_until)         { why = "G_EXEC PAUSA APOS RECUSA";       return false; }
   if(InpMaxRequestsPerSec > 0 && RequestsLastSecond() >= InpMaxRequestsPerSec) { why = "G_EXEC LIMITE DE REQUISICOES"; return false; }
   if(InpMaxCyclesPerMinute > 0)
     {
      ulong now = NowMsc();
      int c = 0;
      for(int i = 0; i < ArraySize(g_cycle_starts); i++) if(g_cycle_starts[i] > 0 && now - g_cycle_starts[i] < 60000) c++;
      if(c >= InpMaxCyclesPerMinute) { why = "G_EXEC LIMITE CICLOS/MIN"; return false; }
     }
   if(g_daily_locked)                    { why = "G_RISK LIMITE DIARIO";           return false; }
   if(g_pause_until > TimeTradeServer()) { why = "G_RISK CIRCUITO DE PERDAS";      return false; }
   string w = "";
   if(!MarketOpen(w))                    { why = "G_MKT " + w; return false; }
   if(!TimeWindowOk(w))                  { why = "G_MKT " + w; return false; }
   if(!SpreadOk((g_qask - g_qbid) / g_point, w)) { why = "G_SPREAD " + w; return false; }
   return true;
  }

//+------------------------------------------------------------------+
//| EXECUCAO                                                         |
//+------------------------------------------------------------------+
bool SendRequest(MqlTradeRequest &req, MqlTradeResult &res)
  {
   ZeroMemory(res);
   NoteRequest();
   return InpUseAsync ? OrderSendAsync(req, res) : OrderSend(req, res);
  }

bool IsSendOk(const uint rc) { return (rc == TRADE_RETCODE_DONE || rc == TRADE_RETCODE_DONE_PARTIAL || rc == TRADE_RETCODE_PLACED); }

double EmergencySL(const int dir, const double ref_bid, const double ref_ask)
  {
   if(!InpUseEmergencySL || InpEmergencySLPts <= 0) return 0.0;
   int minpts = MathMax(g_stops_level, g_freeze_level) + 1;
   int dist = MathMax(InpEmergencySLPts, minpts);
   return NormPrice(dir > 0 ? ref_bid - dist * g_point : ref_ask + dist * g_point);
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
   req.price        = (dir > 0) ? g_qask : g_qbid;          // preco executavel atual
   req.deviation    = (ulong)MathMax(0, InpMaxSlippagePts);
   req.magic        = InpMagic;
   req.type_filling = g_filling;
   req.comment      = InpComment + (dir > 0 ? "_B" : "_S");
   req.sl           = EmergencySL(dir, g_qbid, g_qask);

   g_cyc.send_us = GetMicrosecondCount();
   g_cyc.d2s_us  = (double)(g_cyc.send_us - g_tick_recv_us) - g_cyc.t2d_us;
   g_req_send_us = g_cyc.send_us;
   g_req_msc     = NowMsc();
   bool ok = SendRequest(req, res);
   uint rc = res.retcode;
   if(!ok || !IsSendOk(rc))
     {
      g_cyc.reject_count++;
      g_rejects++;
      Ev("ENTRY_REJECTED", dir, StringFormat("%s | retcode %u %s | err %d", reason, rc, res.comment, GetLastError()));
      PrintFormat("%s | ENTRY_REJECTED | dir %d | retcode %u | %s", MI_NAME, dir, rc, res.comment);
      return false;
     }
   g_req_id = res.request_id;
   if(g_req_id == 0) g_req_id = 1;   // sincrono sem request_id: marca envio pendente ate a confirmacao
   g_cyc.req_price    = req.price;
   g_cyc.req_vol      = req.volume;
   g_cyc.entry_req_id = res.request_id;
   g_cyc.entry_order  = res.order;
   g_cycle_starts[g_cs_head] = NowMsc();
   g_cs_head = (g_cs_head + 1) % ArraySize(g_cycle_starts);
   LatPush(g_lat_d2s, g_lat_d2s_n, g_lat_d2s_h, g_cyc.d2s_us);
   Ev("ENTRY_SENT", dir, StringFormat("%s | req %I64u | preco %s | vol %.2f | sl %s | %s", reason, res.request_id,
                                      D(req.price, g_digits), req.volume, D(req.sl, g_digits), InpUseAsync ? "async" : "sync"));
   if(!InpUseAsync)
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
   req.price        = (ptype == POSITION_TYPE_BUY) ? g_qbid : g_qask;
   req.deviation    = (ulong)MathMax(0, InpMaxSlippagePts);
   req.magic        = InpMagic;
   req.type_filling = g_filling;
   req.comment      = InpComment + "_X";

   if(g_cyc.exit_reason == "") g_cyc.exit_reason = reason;
   g_cyc.exit_req_price = req.price;
   g_cyc.exit_req_msc   = NowMsc();
   g_cyc.close_send_us  = GetMicrosecondCount();
   g_cyc.exit_vel = (g_f.valid && g_f.w[0].vel_valid) ? g_cyc.dir * g_f.w[0].vel : 0.0;
   g_cyc.exit_exh = g_exh_score;
   bool ok = SendRequest(req, res);   // fechamento nunca e barrado pelo limitador
   uint rc = res.retcode;
   if(!ok || !IsSendOk(rc))
     {
      g_rejects++;
      Ev("CLOSE_REJECTED", g_cyc.dir, StringFormat("%s | retcode %u %s", reason, rc, res.comment));
      PrintFormat("%s | CLOSE_REJECTED | %s | retcode %u | %s", MI_NAME, reason, rc, res.comment);
      return false;
     }
   g_req_id = res.request_id;
   if(g_req_id == 0) g_req_id = 1;
   g_req_msc = NowMsc();
   g_cyc.exit_req_id = res.request_id;
   g_last_exit_reason = reason;
   Ev("CLOSE_SENT", g_cyc.dir, StringFormat("%s | req %I64u | preco %s | MFE %.1f MAE %.1f piso %.1f dist %.1f", reason, res.request_id,
                                            D(req.price, g_digits), g_cyc.mfe, g_cyc.mae, g_cyc.floor_pts, g_cyc.trail_dist));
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
   Ev("ORDER_DELETE", 0, StringFormat("%I64u | %s | retcode %u", ticket, why, res.retcode));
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
      Ev("SL_SYNC_FAIL", g_cyc.dir, StringFormat("sl %s | retcode %u", D(req.sl, g_digits), res.retcode));
      return false;
     }
   return true;
  }

//+------------------------------------------------------------------+
//| CONTA                                                            |
//+------------------------------------------------------------------+
int CountOwnPositions(ulong &first_ticket, ulong &last_ticket)
  {
   int n = 0;
   long tmin = LONG_MAX, tmax = -1;
   first_ticket = 0; last_ticket = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong tk = PositionGetTicket(i);
      if(tk == 0 || !PositionSelectByTicket(tk)) continue;
      if(PositionGetString(POSITION_SYMBOL) != g_sym) continue;
      if((ulong)PositionGetInteger(POSITION_MAGIC) != InpMagic) continue;
      n++;
      long t = PositionGetInteger(POSITION_TIME_MSC);
      if(t < tmin) { tmin = t; first_ticket = tk; }
      if(t > tmax) { tmax = t; last_ticket = tk; }
     }
   return n;
  }

// [BUG-09] enumera TODAS as ordens do EA; separa stops do OCO das demais
int CountOwnOrders(int &stops, int &others)
  {
   int n = 0;
   stops = 0; others = 0;
   for(int i = OrdersTotal() - 1; i >= 0; i--)
     {
      ulong tk = OrderGetTicket(i);
      if(tk == 0 || !OrderSelect(tk)) continue;
      if(OrderGetString(ORDER_SYMBOL) != g_sym) continue;
      if((ulong)OrderGetInteger(ORDER_MAGIC) != InpMagic) continue;
      n++;
      long ty = OrderGetInteger(ORDER_TYPE);
      if(ty == ORDER_TYPE_BUY_STOP || ty == ORDER_TYPE_SELL_STOP) stops++;
      else others++;
     }
   return n;
  }

void RemoveAllOwnOrders(const string why)
  {
   ulong list[];
   int k = 0;
   for(int i = OrdersTotal() - 1; i >= 0; i--)
     {
      ulong tk = OrderGetTicket(i);
      if(tk == 0 || !OrderSelect(tk)) continue;
      if(OrderGetString(ORDER_SYMBOL) != g_sym) continue;
      if((ulong)OrderGetInteger(ORDER_MAGIC) != InpMagic) continue;
      ArrayResize(list, k + 1);
      list[k++] = tk;
     }
   for(int i = 0; i < k; i++) DeleteOrder(list[i], why);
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
   SendRequest(req, res);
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
//| CICLO                                                            |
//+------------------------------------------------------------------+
void ResetCycle()
  {
   ZeroMemory(g_cyc);
   g_cyc.exit_reason = "";
   g_cyc.trig = "";
  }

void CancelResidualEntryOrders()
  {
   ulong list[];
   int k = 0;
   for(int i = OrdersTotal() - 1; i >= 0; i--)
     {
      ulong tk = OrderGetTicket(i);
      if(tk == 0 || !OrderSelect(tk)) continue;
      if(OrderGetString(ORDER_SYMBOL) != g_sym) continue;
      if((ulong)OrderGetInteger(ORDER_MAGIC) != InpMagic) continue;
      long ty = OrderGetInteger(ORDER_TYPE);
      if(ty == ORDER_TYPE_BUY || ty == ORDER_TYPE_SELL || ty == ORDER_TYPE_BUY_LIMIT || ty == ORDER_TYPE_SELL_LIMIT)
        { ArrayResize(list, k + 1); list[k++] = tk; }
     }
   for(int i = 0; i < k; i++) DeleteOrder(list[i], "SOBRA_FILL_PARCIAL");
  }

void OnPositionConfirmed(const ulong pos_ticket, const string src, const ulong deal = 0)
  {
   if(!PositionSelectByTicket(pos_ticket)) return;
   int dir = (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY) ? 1 : -1;
   if(g_cyc.id == 0)
     {
      g_cycle_seq++;
      g_cyc.id = g_cycle_seq;
      g_cyc.signal_msc = NowMsc();
      g_cyc.trig = src;
     }
   if(g_cyc.dir == 0) g_cyc.dir = dir;
   if(g_cyc.dir != dir) { EnterSafeLock(StringFormat("DIRECAO DA POSICAO (%d) DIFERENTE DO SINAL (%d)", dir, g_cyc.dir)); return; }
   g_cyc.pos_ticket = pos_ticket;
   g_cyc.pos_id     = (ulong)PositionGetInteger(POSITION_IDENTIFIER);
   g_cyc.fill_price = PositionGetDouble(POSITION_PRICE_OPEN);
   g_cyc.fill_vol   = PositionGetDouble(POSITION_VOLUME);
   g_cyc.open_msc   = (ulong)PositionGetInteger(POSITION_TIME_MSC);
   if(deal > 0) g_cyc.entry_deal = deal;
   if(g_cyc.req_price > 0.0) g_cyc.entry_slip_pts = dir * (g_cyc.fill_price - g_cyc.req_price) / g_point;   // + = pior
   g_cyc.trail     = TR_OFF;
   g_cyc.floor_pts = -DBL_MAX;
   g_cyc.mfe = 0.0; g_cyc.mae = 0.0; g_cyc.peak = 0.0;
   g_cyc.peak_msc = NowMsc();
   g_cyc.peak_vel = (g_f.valid && g_f.w[0].vel_valid) ? MathMax(0.0, dir * g_f.w[0].vel) : 0.0;
   g_req_id = 0;
   SetState(ST_POSITION, "POSICAO " + (dir > 0 ? "COMPRADA" : "VENDIDA"));
   Ev("POSITION_OPEN", dir, StringFormat("%s | ticket %I64u | fill %s | slip %.1f pts | vol %.2f de %.2f | %s",
                                         src, pos_ticket, D(g_cyc.fill_price, g_digits), g_cyc.entry_slip_pts,
                                         g_cyc.fill_vol, g_cyc.req_vol, g_cyc.trig));
   // execucao parcial: segue com o volume executado e cancela a sobra
   if(g_cyc.req_vol > 0.0 && g_cyc.fill_vol < g_cyc.req_vol - 1e-9)
     {
      Ev("PARTIAL_FILL", dir, StringFormat("executado %.2f de %.2f | segue com o executado", g_cyc.fill_vol, g_cyc.req_vol));
      PrintFormat("%s | PARTIAL_FILL | %.2f de %.2f", MI_NAME, g_cyc.fill_vol, g_cyc.req_vol);
      CancelResidualEntryOrders();
     }
   // OCO: remove todas as pendentes restantes (o estado so fica limpo apos a reconciliacao)
   if(InpEntryMode == MI_SERVER_OCO) RemoveAllOwnOrders("OCO_POSICAO_ABERTA");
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
   if(g_cyc.exit_reason == "") g_cyc.exit_reason = (last_reason >= 0) ? ExitReasonFromDeal(last_reason) : "EXTERNAL_CLOSE";
   if(last_reason == DEAL_REASON_SL) g_cyc.exit_reason = "EMERGENCY_SL";
   double exit_slip = 0.0;
   if(g_cyc.exit_req_price > 0.0 && exit_px > 0.0) exit_slip = -g_cyc.dir * (exit_px - g_cyc.exit_req_price) / g_point;   // + = pior
   if(g_cyc.close_send_us > 0) g_cyc.close_lat_ms = (double)(GetMicrosecondCount() - g_cyc.close_send_us) / 1000.0;
   double net_pts = (g_pt_value_lot > 0.0 && vol > 0.0) ? net / (g_pt_value_lot * vol) : 0.0;
   ulong hold = (close_msc > g_cyc.open_msc) ? close_msc - g_cyc.open_msc : 0;
   double comm_est = -InpCommissionPerLot * vol;

   // [BUG-12] comissao realizada por lote x input (estimativa pre-trade e custo pos-trade guardados separados)
   if(vol > 0.0)
     {
      g_comm_real_sum  += -(comm + fee);
      g_comm_real_lots += vol;
      double per_lot = -(comm + fee) / vol;
      if(MathAbs(per_lot - InpCommissionPerLot) > 0.2 * MathMax(1.0, InpCommissionPerLot) && InpDebugLevel >= 1)
         PrintFormat("%s | COMMISSION_DIVERGENT | ciclo %I64d: real %.2f por lote x input %.2f", MI_NAME, g_cyc.id, per_lot, InpCommissionPerLot);
     }

   g_day_net += net;
   g_day_cycles++;
   if(net > 0.0) { g_day_wins++; g_loss_streak = 0; }
   else if(net < 0.0) g_loss_streak++;
   if(InpMaxConsecutiveLosses > 0 && g_loss_streak >= InpMaxConsecutiveLosses)
     {
      g_pause_until = TimeTradeServer() + InpLossStreakPauseMin * 60;
      g_loss_streak = 0;
      Ev("RISK_PAUSE", 0, StringFormat("%d perdas seguidas | pausa %d min", InpMaxConsecutiveLosses, InpLossStreakPauseMin));
      PrintFormat("%s | RISK_PAUSE | ate %s", MI_NAME, TimeToString(g_pause_until, TIME_MINUTES | TIME_SECONDS));
     }

   string r = L(g_cyc.id) + ";" + g_sym + ";" + U(InpMagic) + ";" + (g_hedging ? "HEDGING" : "NETTING") + ";" + MI_VER + ";" + g_currency + ";" +
              (g_cyc.dir > 0 ? "BUY" : "SELL") + ";" + g_cyc.trig + ";" + MscStr(g_cyc.signal_msc) + ";" + MscStr(g_cyc.open_msc) + ";" + MscStr(close_msc) + ";" +
              D(g_cyc.score, 1) + ";" + D(g_cyc.expected, 1) + ";" + D(g_cyc.cost_est, 1) + ";" + D(g_cyc.spread_sig, 1) + ";" +
              D(g_cyc.req_price, g_digits) + ";" + D(g_cyc.fill_price, g_digits) + ";" + D(g_cyc.entry_slip_pts, 1) + ";" +
              D(g_cyc.req_vol, 2) + ";" + D(vol, 2) + ";" +
              D(g_cyc.mfe, 1) + ";" + D(g_cyc.mae, 1) + ";" + D(g_cyc.peak, 1) + ";" + TrailStr(g_cyc.trail) + ";" +
              D(g_cyc.floor_pts > -1e9 ? g_cyc.floor_pts : 0.0, 1) + ";" + D(g_cyc.trail_dist, 1) + ";" + VolModeStr() + ";" +
              g_cyc.exit_reason + ";" + D(g_cyc.exit_pullback, 1) + ";" + D(g_cyc.exit_vel, 1) + ";" + D(g_cyc.exit_exh, 1) + ";" +
              D(g_cyc.exit_req_price, g_digits) + ";" + D(exit_px, g_digits) + ";" + D(exit_slip, 1) + ";" +
              D(gross, 2) + ";" + D(comm + fee, 2) + ";" + D(comm_est, 2) + ";" + D(swp, 2) + ";" + D(fee, 2) + ";" + D(net, 2) + ";" + D(net_pts, 1) + ";" + U(hold) + ";" +
              D(g_tick_size, g_digits) + ";" + D(g_point, g_digits) + ";" + D(g_tick_value, 5) + ";" + D(g_pt_value_lot, 5) + ";" +
              D(g_cyc.t2d_us, 0) + ";" + D(g_cyc.d2s_us, 0) + ";" + D(g_cyc.s2t_ms, 1) + ";" + D(g_cyc.close_lat_ms, 1) + ";" + IntegerToString(g_cyc.reject_count) + ";" +
              U(g_cyc.entry_req_id) + ";" + U(g_cyc.entry_order) + ";" + U(g_cyc.entry_deal) + ";" + U(g_cyc.exit_req_id) + ";" + U(exit_deal);
   if(InpCSVTelemetry)
     {
      if(g_cycn < ArraySize(g_cycbuf)) g_cycbuf[g_cycn++] = r;
      else g_cyc_lost++;
     }
   g_last_exit_reason = g_cyc.exit_reason;
   Ev("POSITION_CLOSED", g_cyc.dir, StringFormat("%s | liquido %.2f (%.1f pts) | bruto %.2f | comissao %.2f | MFE %.1f MAE %.1f | %I64u ms",
                                                 g_cyc.exit_reason, net, net_pts, gross, comm + fee, g_cyc.mfe, g_cyc.mae, hold));
   if(InpDebugLevel >= 1)
      PrintFormat("%s | CICLO %I64d %s | %s | liquido %.2f (%.1f pts) | MFE %.1f MAE %.1f | %I64u ms",
                  MI_NAME, g_cyc.id, g_cyc.dir > 0 ? "BUY" : "SELL", g_cyc.exit_reason, net, net_pts, g_cyc.mfe, g_cyc.mae, hold);
   ResetCycle();
   g_req_id = 0;
   SetState(ST_RECONCILE, "FECHAMENTO CONFIRMADO");
  }

//+------------------------------------------------------------------+
//| LIMITE DIARIO (persistido ate o proximo dia do servidor)         |
//+------------------------------------------------------------------+
int DayKey()
  {
   MqlDateTime t;
   TimeToStruct(TimeTradeServer(), t);
   return t.year * 10000 + t.mon * 100 + t.day;
  }

string GvDayLock() { return StringFormat("XAUMI110_%s_%I64u_DAYLOCK", g_sym, InpMagic); }

void LoadDayFromHistory()
  {
   g_day_net = 0.0; g_day_cycles = 0; g_day_wins = 0;
   MqlDateTime t;
   TimeToStruct(TimeTradeServer(), t);
   t.hour = 0; t.min = 0; t.sec = 0;
   if(!HistorySelect(StructToTime(t), TimeTradeServer() + 60)) return;
   int n = HistoryDealsTotal();
   for(int i = 0; i < n; i++)
     {
      ulong d = HistoryDealGetTicket(i);
      if(d == 0) continue;
      if(HistoryDealGetString(d, DEAL_SYMBOL) != g_sym) continue;
      if((ulong)HistoryDealGetInteger(d, DEAL_MAGIC) != InpMagic) continue;
      g_day_net += HistoryDealGetDouble(d, DEAL_PROFIT) + HistoryDealGetDouble(d, DEAL_COMMISSION) +
                   HistoryDealGetDouble(d, DEAL_SWAP) + HistoryDealGetDouble(d, DEAL_FEE);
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
   g_loss_streak = 0;
   // trava diaria persiste ate o proximo dia do servidor (recarga nao libera)
   g_daily_locked = (!MQLInfoInteger(MQL_TESTER) && GlobalVariableCheck(GvDayLock()) && (int)GlobalVariableGet(GvDayLock()) == k);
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
      if(!MQLInfoInteger(MQL_TESTER)) GlobalVariableSet(GvDayLock(), (double)g_day_key);
      PrintFormat("%s | DAILY_RISK_LOCK | dia %.2f <= -%.2f", MI_NAME, tot, InpMaxDailyLoss);
      Ev("DAILY_RISK_LOCK", 0, StringFormat("dia %.2f <= -%.2f", tot, InpMaxDailyLoss));
     }
  }

//+------------------------------------------------------------------+
//| GESTAO DA POSICAO [BUG-06/07/11]                                 |
//+------------------------------------------------------------------+
void ManagePosition()
  {
   if(g_cyc.pos_ticket == 0 || !PositionSelectByTicket(g_cyc.pos_ticket)) return;
   if(!g_qvalid) return;   // sem cotacao atual valida: nao inventar preco; stop no servidor + reconciliacao
   int    d      = g_cyc.dir;
   double open   = PositionGetDouble(POSITION_PRICE_OPEN);
   double exit_p = (d > 0) ? g_qbid : g_qask;                     // preco executavel atual, independente das features
   double gross  = d * (exit_p - open) / g_point;                  // spread ja embutido
   double net    = gross - g_commission_pts - InpSlippageEstPts;   // comissao + reserva de slippage de saida
   double money  = PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP);
   if(gross > g_cyc.mfe) g_cyc.mfe = gross;
   if(gross < g_cyc.mae) g_cyc.mae = gross;
   ulong  now  = NowMsc();
   if(gross > g_cyc.peak) { g_cyc.peak = gross; g_cyc.peak_msc = now; }   // novo pico = progresso
   ulong  held = (now > g_cyc.open_msc) ? now - g_cyc.open_msc : 0;
   ulong  idle = (now > g_cyc.peak_msc) ? now - g_cyc.peak_msc : 0;      // tempo sem novo pico
   bool   fv   = g_f.valid && FeedAgeMs() <= InpFeedMaxAgeMs;   // features validas e atuais

   // 1. protecoes duras (independem de features, score e aceleracao)
   if(g_daily_locked && InpDailyLossClosePosition) { SendClose("DAILY_RISK_LOCK"); return; }
   if(InpUseHardMaxAdversePts && InpHardMaxAdversePts > 0 && gross <= -InpHardMaxAdversePts) { SendClose("HARD_MAX_ADVERSE"); return; }
   if(InpUseHardMaxAdverseMoney && InpHardMaxAdverseMoney > 0.0 && money <= -InpHardMaxAdverseMoney) { SendClose("HARD_MAX_ADVERSE"); return; }

   // 2. trailing ativo: fecha ao cruzar o piso pela cotacao executavel, sem esperar exaustao
   if(g_cyc.trail != TR_OFF && gross <= g_cyc.floor_pts)
     {
      g_cyc.exit_pullback = g_cyc.peak - gross;
      SendClose("TRAIL_RETRACE");
      return;
     }

   // 3. estagnacao: preco sem novo pico por InpStagnationMs, com ou sem trailing armado.
   //    No lucro liquido sai com o lucro; fora dele sai porque o impulso nao continuou.
   if(InpUseStagnationExit && InpStagnationMs > 0 && idle >= (ulong)InpStagnationMs)
     {
      g_cyc.exit_pullback = g_cyc.peak - gross;
      SendClose(net > 0.0 ? "STAGNATION_PROFIT" : "STAGNATION_TIMEOUT");
      return;
     }

   if(!fv) return;   // sem features validas: so protecoes duras e piso ja conquistado

   double v = g_f.w[0].vel_valid ? d * g_f.w[0].vel : 0.0;
   if(v > g_cyc.peak_vel) g_cyc.peak_vel = v;
   g_exh_score = ExhaustionScore(d, g_cyc.peak_vel);

   // 3. armar trailing
   if(g_cyc.trail == TR_OFF && net >= InpTrailActivateNet)
     {
      g_cyc.trail = TR_ARMED;
      g_cyc.floor_pts = MathMax(g_cyc.floor_pts, g_commission_pts + InpSlippageEstPts);   // piso inicial conservador: zero a zero liquido
      Ev("TRAIL_ARMED", d, StringFormat("liquido est %.1f pts | piso %.1f", net, g_cyc.floor_pts));
     }
   if(g_cyc.trail != TR_OFF)
     {
      double vrange, vrms, vrob;
      TrailVolMeasures(vrange, vrms, vrob);
      double vol = (InpTrailVolMode == MI_TVOL_RANGE) ? vrange : ((InpTrailVolMode == MI_TVOL_RMS) ? vrms : vrob);
      int    st;
      double K;
      bool   fav_dir    = (d * g_f.w[0].disp > 0.0);
      int    contra_run = (d > 0) ? g_f.run_dn : g_f.run_up;
      if(fav_dir && (!g_f.accel_valid || d * g_f.accel >= 0.0) && contra_run == 0) { st = TR_EXPANSION; K = InpTrailKStrong; }
      else                                                                          { st = TR_DEFENSE;   K = InpTrailKWeak; }
      double dist = ClampD(K * vol, InpTrailMinDistance, InpTrailMaxDistance);
      g_cyc.trail_dist = dist;
      double cand = g_cyc.peak - dist;
      if(cand > g_cyc.floor_pts)
        {
         double old = g_cyc.floor_pts;
         g_cyc.floor_pts = cand;                  // so sobe (volatilidade maior nao alarga protecao conquistada)
         if(InpDebugLevel >= 2 || cand - old >= 5.0)
            Ev("TRAIL_FLOOR", d, StringFormat("%s | pico %.1f | dist %.1f (range %.1f rms %.1f robusta %.1f) | piso %.1f",
                                              TrailStr(st), g_cyc.peak, dist, vrange, vrms, vrob, g_cyc.floor_pts));
         if(InpTrailSyncServerSL)
           {
            double sl = (d > 0) ? open + g_cyc.floor_pts * g_point : open - g_cyc.floor_pts * g_point;
            double mind = (MathMax(g_stops_level, g_freeze_level) + 1) * g_point;
            if((d > 0 && sl < g_qbid - mind) || (d < 0 && sl > g_qask + mind)) ModifyPositionSL(sl);
           }
        }
      g_cyc.trail = st;
      if(gross <= g_cyc.floor_pts) { g_cyc.exit_pullback = g_cyc.peak - gross; SendClose("TRAIL_RETRACE"); return; }
     }

   // 4. exaustao forte invalida a continuidade (com lucro)
   if(InpUseExhaustionExit && gross > 0.0 && g_exh_score >= InpExhaustionExitScore)
     { g_cyc.exit_pullback = g_cyc.peak - gross; SendClose("MOMENTUM_EXHAUSTION"); return; }

   // 5. Invalidation Exit: o gatilho rapido virou contra (sem perda minima fixa)
   if(InpUseInvalidationExit && g_cyc.trail == TR_OFF && held >= (ulong)MathMax(0, InpInvalidGraceMs))
     {
      double against = -d * g_f.w[0].disp;
      long   cont = (d > 0) ? g_f.w[0].dn : g_f.w[0].up;
      long   tot  = g_f.w[0].up + g_f.w[0].dn;
      bool   pers_against = (tot > 0 && (double)cont / tot >= InpPersistMinRatio);
      if(against >= InpInvalidDispPts && pers_against) { SendClose("INVALIDATION_EXIT"); return; }
     }

  }

//+------------------------------------------------------------------+
//| ENTRADA VIRTUAL BILATERAL                                        |
//+------------------------------------------------------------------+
void EvaluateVirtual()
  {
   string gate = "";
   bool gates_ok = EntryGates(gate);
   g_gate = gates_ok ? "LIBERADO" : gate;

   int dir = 0;
   if(g_fire_buy && g_fire_sell) { if(gates_ok) g_gate = "G_SIGNAL CONFLITO COMPRA/VENDA"; gates_ok = false; }
   else if(g_fire_buy)           dir = 1;
   else if(g_fire_sell)          dir = -1;

   if(dir != 0 && gates_ok)
     {
      double sc = (dir > 0) ? g_score_buy : g_score_sell;
      double em = (dir > 0) ? g_em_buy : g_em_sell;
      string w = "";
      if(InpScoreMode == MI_SCORE_VETO && sc < InpScoreMin)                  { g_gate = StringFormat("G_SCORE %.0f < %.0f", sc, InpScoreMin); gates_ok = false; }
      else if(InpUseExpectedMoveGate && em <= g_cost_pts + InpEdgeMarginPts) { g_gate = StringFormat("G_COST ESPERADO %.0f <= %.0f", em, g_cost_pts + InpEdgeMarginPts); gates_ok = false; }
      else if(!MarginOk(dir, w))                                             { g_gate = "G_MARGIN " + w; gates_ok = false; }
     }

   // sinal novo (borda) de cada lado: registra markout sempre, entrando ou nao
   bool new_buy  = g_fire_buy && !g_prev_fire_buy;
   bool new_sell = g_fire_sell && !g_prev_fire_sell;
   bool will_enter = (dir != 0 && gates_ok && !InpObserverOnly);
   string g_ok = InpObserverOnly ? "OBSERVADOR" : "ENTRADA";
   if(new_buy)  { RegisterSignal(1,  will_enter && dir > 0, (dir > 0 && gates_ok) ? g_ok : g_gate, g_trig_buy);  Ev("SIGNAL", 1,  g_trig_buy + " | " + ContextStr(1)); }
   if(new_sell) { RegisterSignal(-1, will_enter && dir < 0, (dir < 0 && gates_ok) ? g_ok : g_gate, g_trig_sell); Ev("SIGNAL", -1, g_trig_sell + " | " + ContextStr(-1)); }
   if(!will_enter) return;

   // entrada: um lado so; ENTRY_SENT impede o outro lado
   ResetCycle();
   g_cycle_seq++;
   g_cyc.id         = g_cycle_seq;
   g_cyc.dir        = dir;
   g_cyc.score      = (dir > 0) ? g_score_buy : g_score_sell;
   g_cyc.expected   = (dir > 0) ? g_em_buy : g_em_sell;
   g_cyc.cost_est   = g_cost_pts;
   g_cyc.spread_sig = (g_qask - g_qbid) / g_point;
   g_cyc.trig       = (dir > 0) ? g_trig_buy : g_trig_sell;
   g_cyc.signal_msc = NowMsc();
   g_cyc.t2d_us     = (double)(GetMicrosecondCount() - g_tick_recv_us);
   g_last_entry_reason = g_cyc.trig;
   if(SendMarketEntry(dir, g_cyc.trig))
      SetState(ST_ENTRY_SENT, "ENTRADA ENVIADA");
   else
     {
      ResetCycle();
      g_reject_until = NowMsc() + (ulong)MathMax(0, InpRejectCooldownMs);
     }
  }

//+------------------------------------------------------------------+
//| SERVER_OCO (EXPERIMENTAL) [BUG-09]                               |
//+------------------------------------------------------------------+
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
   int d = (type == ORDER_TYPE_BUY_STOP) ? 1 : -1;
   if(InpUseEmergencySL && InpEmergencySLPts > 0)
      req.sl = NormPrice(d > 0 ? req.price - InpEmergencySLPts * g_point : req.price + InpEmergencySLPts * g_point);
   bool ok = SendRequest(req, res);
   Ev("OCO_PLACE", d, StringFormat("preco %s | retcode %u %s", D(req.price, g_digits), res.retcode, res.comment));
   if(!ok || !IsSendOk(res.retcode)) { g_rejects++; g_reject_until = NowMsc() + (ulong)MathMax(0, InpRejectCooldownMs); }
  }

void OcoModifyAll(const double bp, const double sp)
  {
   double fz = (g_freeze_level + 1) * g_point;
   ulong tks[];
   int k = 0;
   for(int i = OrdersTotal() - 1; i >= 0; i--)
     {
      ulong tk = OrderGetTicket(i);
      if(tk == 0 || !OrderSelect(tk)) continue;
      if(OrderGetString(ORDER_SYMBOL) != g_sym || (ulong)OrderGetInteger(ORDER_MAGIC) != InpMagic) continue;
      ArrayResize(tks, k + 1);
      tks[k++] = tk;
     }
   for(int i = 0; i < k; i++)
     {
      if(!OrderSelect(tks[i])) continue;
      long ty = OrderGetInteger(ORDER_TYPE);
      double cur = OrderGetDouble(ORDER_PRICE_OPEN);
      double np  = (ty == ORDER_TYPE_BUY_STOP) ? bp : ((ty == ORDER_TYPE_SELL_STOP) ? sp : 0.0);
      if(np <= 0.0) continue;
      if((ty == ORDER_TYPE_BUY_STOP && MathAbs(cur - g_qask) <= fz) || (ty == ORDER_TYPE_SELL_STOP && MathAbs(g_qbid - cur) <= fz)) continue;
      MqlTradeRequest req;
      MqlTradeResult  res;
      ZeroMemory(req);
      req.action    = TRADE_ACTION_MODIFY;
      req.order     = tks[i];
      req.price     = NormPrice(np);
      req.type_time = ORDER_TIME_GTC;
      if(InpUseEmergencySL && InpEmergencySLPts > 0)
         req.sl = NormPrice(ty == ORDER_TYPE_BUY_STOP ? req.price - InpEmergencySLPts * g_point : req.price + InpEmergencySLPts * g_point);
      bool ok = SendRequest(req, res);
      if(!ok || !IsSendOk(res.retcode))
        { g_rejects++; Ev("OCO_MODIFY_FAIL", ty == ORDER_TYPE_BUY_STOP ? 1 : -1, StringFormat("%I64u retcode %u", tks[i], res.retcode)); }
     }
  }

void EvaluateOco()
  {
   string gate = "";
   int stops, others;
   CountOwnOrders(stops, others);
   if(!EntryGates(gate))
     {
      g_gate = gate;
      if(stops > 0) RemoveAllOwnOrders("OCO_DESARMA");
      return;
     }
   if(InpObserverOnly) { g_gate = "OBSERVADOR (OCO sem ordens)"; return; }
   if(others > 0) { EnterSafeLock(StringFormat("%d ORDEM(NS) INESPERADA(S) NO OCO", others)); return; }
   int min_pts = MathMax(InpOcoOffsetPts, MathMax(g_stops_level, g_freeze_level) + 1);
   double bp = g_qask + min_pts * g_point;
   double sp = g_qbid - min_pts * g_point;
   ulong now = NowMsc();
   if(stops > 2) { RemoveAllOwnOrders("OCO_EXCESSO_DE_PENDENTES"); return; }
   if(stops == 1) { RemoveAllOwnOrders("OCO_RECOMPOE_PAR"); return; }   // nunca deixa um lado orfao
   if(stops == 0)
     {
      string w = "";
      if(!MarginOk(1, w)) { g_gate = "G_MARGIN " + w; return; }
      OcoPlace(ORDER_TYPE_BUY_STOP, bp);
      OcoPlace(ORDER_TYPE_SELL_STOP, sp);
      g_oco_center = (g_qbid + g_qask) * 0.5;
      g_oco_last_mod = now;
      g_gate = "OCO ARMADO";
      return;
     }
   g_gate = "OCO ARMADO";
   double mid = (g_qbid + g_qask) * 0.5;
   if(MathAbs(mid - g_oco_center) / g_point >= InpOcoRepositionPts && now - g_oco_last_mod >= (ulong)MathMax(0, InpOcoMinModifyMs) &&
      (InpMaxRequestsPerSec <= 0 || RequestsLastSecond() + 2 <= InpMaxRequestsPerSec))
     {
      OcoModifyAll(bp, sp);
      g_oco_center = mid;
      g_oco_last_mod = now;
     }
  }

//+------------------------------------------------------------------+
//| RECONCILIACAO (autoridade unica sobre ordens/posicoes)           |
//+------------------------------------------------------------------+
void Reconcile(const bool from_timer)
  {
   ulong first, last;
   int np = CountOwnPositions(first, last);
   int stops, others;
   int no = CountOwnOrders(stops, others);
   ulong now = NowMsc();

   if(np > 1)
     {
      EnterSafeLock(StringFormat("%d POSICOES ABERTAS (execucao dupla?)", np));
      ClosePositionTicket(last, "EXPOSICAO_DUPLA_FECHA_A_ULTIMA");
      if(no > 0) RemoveAllOwnOrders("SAFE_LOCK");
      return;
     }

   switch(g_state)
     {
      case ST_SAFE_LOCK:
         // so retoma com conta limpa E sem request pendente (nunca com estado ambiguo)
         if(np == 0 && no == 0 && g_req_id == 0)
           {
            if(g_safe_clean_since == 0) g_safe_clean_since = now;
            if(InpSafeLockAutoResume && now - g_safe_clean_since >= (ulong)MathMax(0, InpSafeLockResumeMs))
              {
               Ev("SAFE_LOCK_RESUME", 0, "conta limpa e sem request pendente");
               ResetCycle();
               SetState(ST_ARMED, "CONTA LIMPA, REARMADO");
              }
           }
         else
           {
            g_safe_clean_since = 0;
            if(np == 1 && no == 0 && g_cyc.pos_ticket != first) { ResetCycle(); OnPositionConfirmed(first, "SAFE_LOCK_ADOTA"); }
            else if(no > 0) RemoveAllOwnOrders("SAFE_LOCK");
           }
         return;

      case ST_ENTRY_SENT:
         if(np == 1) { OnPositionConfirmed(first, from_timer ? "RECONCILIACAO" : "VERIFICACAO"); return; }
         if(now - g_req_msc > (ulong)MathMax(100, InpRequestTimeoutMs))
           {
            Ev("ENTRY_TIMEOUT", g_cyc.dir, StringFormat("sem posicao apos %d ms | ordens %d", InpRequestTimeoutMs, no));
            if(others > 0) { EnterSafeLock("ORDEM DE ENTRADA SEM RESOLUCAO"); return; }
            ResetCycle();
            g_req_id = 0;
            g_reject_until = now + (ulong)MathMax(0, InpRejectCooldownMs);
            SetState(ST_RECONCILE, "ENTRADA SEM RESPOSTA");
           }
         return;

      case ST_POSITION:
      case ST_CLOSE_SENT:
         if(np == 0) { FinalizeCycle(); return; }
         if(g_cyc.pos_ticket != first) { EnterSafeLock("POSICAO DIFERENTE DA RASTREADA"); return; }
         if(g_state == ST_CLOSE_SENT && now - g_req_msc > (ulong)MathMax(100, InpRequestTimeoutMs))
           {
            Ev("CLOSE_TIMEOUT", g_cyc.dir, g_cyc.exit_reason);
            g_req_id = 0;
            SetState(ST_POSITION, "FECHAMENTO SEM RESPOSTA, NOVA TENTATIVA");
           }
         if(InpEntryMode == MI_SERVER_OCO && no > 0) RemoveAllOwnOrders("POSICAO_ATIVA");
         return;

      case ST_RECONCILE:
      case ST_DISARMED:
      case ST_ARMED:
         if(np == 1)
           {
            if(g_cyc.id == 0 || g_cyc.pos_ticket != first)
              { ResetCycle(); OnPositionConfirmed(first, InpEntryMode == MI_SERVER_OCO ? "OCO_EXECUTADA" : "ADOTADA"); }
            return;
           }
         if(InpEntryMode == MI_VIRTUAL_DUAL_TRIGGER && no > 0) { EnterSafeLock(StringFormat("%d ORDEM(NS) PENDENTE(S) NO MODO VIRTUAL", no)); return; }
         if(InpEntryMode == MI_SERVER_OCO && others > 0)       { EnterSafeLock(StringFormat("%d ORDEM(NS) INESPERADA(S) NO OCO", others)); return; }
         // flat confirmado: rearma ja na proxima cotacao valida (sem cooldown)
         if(g_state != ST_ARMED && g_req_id == 0) SetState(ST_ARMED, "ARMADO COMPRA E VENDA");
         return;
     }
  }

//+------------------------------------------------------------------+
//| CONEXAO E TRABALHO ADIADO                                        |
//+------------------------------------------------------------------+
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
      HistorySelect(StructToTime(t), TimeTradeServer() + 60);
      Reconcile(true);
      if(g_state != ST_SAFE_LOCK && g_state != ST_ENTRY_SENT && g_state != ST_CLOSE_SENT)
        {
         g_need_reconcile = false;
         Ev("RECONCILED", 0, "conta conferida apos reconexao | estado " + StateStr(g_state));
         PrintFormat("%s | RECONCILED | estado %s", MI_NAME, StateStr(g_state));
        }
     }
  }

void ProcessDeferred()
  {
   if(g_pending_finalize)
     {
      g_pending_finalize = false;
      if(g_cyc.pos_ticket != 0 && !PositionSelectByTicket(g_cyc.pos_ticket)) FinalizeCycle();
     }
   if(g_pending_reconcile)
     {
      g_pending_reconcile = false;
      Reconcile(true);
     }
  }

//+------------------------------------------------------------------+
//| PAINEL (fora do caminho critico: OnTimer)                        |
//+------------------------------------------------------------------+
void UpdatePanel()
  {
   string label = "ARMADO";
   color  c     = LZM1_PROFIT;
   string why   = g_gate;
   switch(g_state)
     {
      case ST_ARMED:      label = (g_gate == "LIBERADO" || g_gate == "OCO ARMADO") ? "ARMADO" : "BLOQUEADO";
                          c = (label == "ARMADO") ? LZM1_PROFIT : LZM1_WARN; break;
      case ST_ENTRY_SENT: label = "ENVIANDO";  c = LZM1_WARN;  why = "Entrada enviada, aguardando confirmacao"; break;
      case ST_POSITION:   label = g_cyc.dir > 0 ? "COMPRADO" : "VENDIDO"; c = LZM1_PROFIT;
                          why = StringFormat("%s | %s", TrailStr(g_cyc.trail), g_cyc.trig); break;
      case ST_CLOSE_SENT: label = "FECHANDO";  c = LZM1_WARN;  why = g_cyc.exit_reason; break;
      case ST_RECONCILE:  label = "REARMANDO"; c = LZM1_MUTED; why = "Conferindo posicoes e ordens"; break;
      case ST_SAFE_LOCK:  label = "SAFE LOCK"; c = LZM1_LOSS;  why = g_reason; break;
      case ST_DISARMED:   label = "DESARMADO"; c = LZM1_MUTED; why = g_reason; break;
     }
   if(g_daily_locked) { label = "LIMITE DIA"; c = LZM1_LOSS; why = "Limite de perda diaria atingido | sem novos ciclos ate amanha"; }
   if(InpObserverOnly && g_state != ST_SAFE_LOCK) { label = "OBSERVADOR"; c = LZM1_WARN; why = "Fase B: so sinais e markout | " + g_gate; }
   g_ui.SetState(label, c, why);

   bool sl_on = InpUseEmergencySL;
   g_ui.BeginModule("MICRO IMPULSE 1.10");
   g_ui.Row("Lado/score", StringFormat("%s C%.0f V%.0f", g_fire_buy ? "COMPRA" : (g_fire_sell ? "VENDA" : "-"), g_score_buy, g_score_sell),
            (g_fire_buy || g_fire_sell) ? LZM1_STRONG : LZM1_TEXT);
   g_ui.Row("Desloc/vel", StringFormat("%+.0f | %s", g_f.w[0].disp, g_f.w[0].vel_valid ? StringFormat("%+.0f pt/s", g_f.w[0].vel) : "vel n/d"));
   g_ui.Row("Cotacoes/precos", StringFormat("%.0f | %.0f por s", g_f.quote_rate, g_f.price_rate));
   g_ui.Row("Spread/custo", StringFormat("%.0f(m%.0f) | %.0f pts", g_f.spread_pts, g_spr_median, g_cost_pts),
            g_f.spread_pts > InpMaxSpreadPts ? LZM1_WARN : LZM1_TEXT);
   if(g_state == ST_POSITION || g_state == ST_CLOSE_SENT)
      g_ui.Row("MFE/MAE/piso", StringFormat("%.0f/%.0f/%s", g_cyc.mfe, g_cyc.mae, g_cyc.floor_pts > -1e9 ? DoubleToString(g_cyc.floor_pts, 0) : "-"));
   else
      g_ui.Row("Ultima saida", g_last_exit_reason);
   g_ui.Row("Lat local/exec", StringFormat("%.0fus | %.0fms", g_p95_t2d, g_p95_s2t));
   g_ui.Row("Ciclos hoje", StringFormat("%d | %d ganhos", g_day_cycles, g_day_wins));
   g_ui.Row("Stop loss", sl_on ? StringFormat("EMERG %d pts", InpEmergencySLPts) : "SEM SL", sl_on ? LZM1_TEXT : LZM1_WARN);
   g_ui.Refresh();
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
   if(!SymbolSelect(g_sym, true)) { PrintFormat("%s | ERRO: simbolo %s indisponivel", MI_NAME, g_sym); return INIT_FAILED; }
   string up = g_sym;
   StringToUpper(up);
   if(StringFind(up, "XAU") < 0 && !InpAllowNonXau)
     {
      PrintFormat("%s | ERRO: simbolo %s nao e XAUUSD (escopo). Use InpAllowNonXau para forcar.", MI_NAME, g_sym);
      return INIT_PARAMETERS_INCORRECT;
     }

   string err = "";
   if(InpLots <= 0.0)                                            err = "InpLots deve ser > 0";
   else if(InpFastWindowMs <= 0 || InpCtxWindow1Ms <= 0 || InpCtxWindow2Ms <= 0 || InpVolWindowMs <= 0) err = "janelas devem ser > 0";
   else if(InpFastMinChanges <= 0)                               err = "InpFastMinChanges deve ser > 0";
   else if(InpTriggerDispPts <= 0.0 && InpTriggerSeqSteps <= 0)  err = "ligue ao menos um gatilho (deslocamento ou sequencia)";
   else if(InpMaxSpreadPts <= 0.0)                               err = "InpMaxSpreadPts deve ser > 0";
   else if(InpTrailMinDistance <= 0.0 || InpTrailMaxDistance < InpTrailMinDistance) err = "distancias do trailing invalidas (max >= min > 0)";
   else if(InpTrailKStrong < InpTrailKWeak)                      err = "InpTrailKStrong deve ser >= InpTrailKWeak";
   else if(InpMarginUsePct <= 0.0)                               err = "InpMarginUsePct deve ser > 0";
   if(err != "") { PrintFormat("%s | ERRO DE PARAMETRO: %s", MI_NAME, err); return INIT_PARAMETERS_INCORRECT; }

   if(!LoadSymbolSpec(err)) { PrintFormat("%s | ERRO NO SIMBOLO: %s", MI_NAME, err); Alert(MI_NAME, ": ", err); return INIT_FAILED; }
   if(NormVolume(InpLots) != InpLots)
      PrintFormat("%s | AVISO: lote %.2f ajustado para %.2f pelas regras do simbolo", MI_NAME, InpLots, NormVolume(InpLots));
   if(InpEntryMode == MI_SERVER_OCO)
      PrintFormat("%s | AVISO: SERVER_OCO e EXPERIMENTAL (cancelamento nao atomico). Execucao dupla leva a SAFE_LOCK.", MI_NAME);
   MeasureRealCommission();

   ZeroMemory(g_f);
   ResetCycle();
   for(int i = 0; i < MI_MARK_N; i++) g_mark[i].active = false;
   g_last_msc = 0; g_last_msc_skip = 0;
   EngineInit();
   ArrayInitialize(g_cycle_starts, 0);
   ArrayInitialize(g_req_times, 0);
   g_day_key = 0;
   CheckNewDay();

   string params = StringFormat("v%s | modo %s%s | %s | lote %.2f | gatilho disp %.1f pts em %d ms (min %d mudancas) ou seq %d em %d ms | "
                                "confirmacao acel %s pers %s (%.2f) | contexto %d/%d ms | score %s (min %.0f) | "
                                "custo: comissao %.2f pts + slip %.1fx2 | spread max %.0f, mediana x%.1f | gate esperado %s | "
                                "req/s %d | ciclos/min %d | feed max %d ms | backlog max %d ms",
                                MI_VER, EnumToString(InpEntryMode), InpObserverOnly ? " OBSERVADOR" : "", InpUseAsync ? "async" : "sync",
                                NormVolume(InpLots), InpTriggerDispPts, InpFastWindowMs, InpFastMinChanges, InpTriggerSeqSteps, InpSeqMaxSpanMs,
                                InpUseAccelConfirm ? "on" : "off", InpUsePersistConfirm ? "on" : "off", InpPersistMinRatio, InpCtxWindow1Ms, InpCtxWindow2Ms,
                                EnumToString(InpScoreMode), InpScoreMin, g_commission_pts, InpSlippageEstPts, InpMaxSpreadPts, InpSpreadMedianMult,
                                InpUseExpectedMoveGate ? "on" : "off", InpMaxRequestsPerSec, InpMaxCyclesPerMinute, InpFeedMaxAgeMs, InpMaxBacklogMs);
   params += StringFormat(" | invalidacao %s %.1f pts | hard max %s %d pts / %s %.2f | emergencia %s %d pts | "
                          "trailing arma %.1f liq, dist %.1f-%.1f, K %.1f/%.1f, vol %s %d ms | exaustao %s %.0f | estagnacao %s %d ms | "
                          "diario %s %.2f | perdas seguidas %d/%d min | sessao %s %s-%s | bloqueios '%s'",
                          InpUseInvalidationExit ? "on" : "off", InpInvalidDispPts, InpUseHardMaxAdversePts ? "on" : "off", InpHardMaxAdversePts,
                          InpUseHardMaxAdverseMoney ? "on" : "off", InpHardMaxAdverseMoney, InpUseEmergencySL ? "on" : "off", InpEmergencySLPts,
                          InpTrailActivateNet, InpTrailMinDistance, InpTrailMaxDistance, InpTrailKStrong, InpTrailKWeak, VolModeStr(), InpVolWindowMs,
                          InpUseExhaustionExit ? "on" : "off", InpExhaustionExitScore, InpUseStagnationExit ? "on" : "off", InpStagnationMs,
                          InpUseDailyLoss ? "on" : "off", InpMaxDailyLoss, InpMaxConsecutiveLosses, InpLossStreakPauseMin,
                          InpUseSession ? "on" : "off", InpSessionStart, InpSessionEnd, InpBlockWindows);
   PrintFormat("%s | PARAMETROS | %s", MI_NAME, params);
   Ev("INIT_PARAMS", 0, params);
   if(!InpUseEmergencySL)
      PrintFormat("%s | AVISO: stop emergencial no servidor DESLIGADO. Com terminal/VPS fora, nada limita a perda.", MI_NAME);

   g_ui.Init("XAU MICRO IMPULSE 1.10", "v" + MI_VER, (long)InpMagic, (long)InpMagic, InpMaxSlippagePts);
   EventSetMillisecondTimer(250);

   SetState(ST_DISARMED, "INICIALIZADO");
   Reconcile(true);
   CsvFlush();
   return INIT_SUCCEEDED;
  }

void OnDeinit(const int reason)
  {
   EventKillTimer();
   if(InpEntryMode == MI_SERVER_OCO && reason != REASON_CHARTCHANGE) RemoveAllOwnOrders("DEINIT");
   // markouts incompletos: horizontes nao alcancados ficam NA
   for(int i = 0; i < MI_MARK_N; i++) if(g_mark[i].active) EmitMark(i);
   string lat = StringFormat("tick->decisao p50 %.0f p95 %.0f p99 %.0f us | decisao->envio p50 %.0f p95 %.0f p99 %.0f us | "
                             "envio->transacao p50 %.1f p95 %.1f p99 %.1f ms",
                             LatPct(g_lat_t2d, g_lat_t2d_n, 50), LatPct(g_lat_t2d, g_lat_t2d_n, 95), LatPct(g_lat_t2d, g_lat_t2d_n, 99),
                             LatPct(g_lat_d2s, g_lat_d2s_n, 50), LatPct(g_lat_d2s, g_lat_d2s_n, 95), LatPct(g_lat_d2s, g_lat_d2s_n, 99),
                             LatPct(g_lat_s2t, g_lat_s2t_n, 50), LatPct(g_lat_s2t, g_lat_s2t_n, 95), LatPct(g_lat_s2t, g_lat_s2t_n, 99));
   string feed = StringFormat("ticks %I64d | cotacoes %I64d | mudancas %I64d | mesmo ms %I64d | duplicatas %I64d | invalidos %I64d | "
                              "fora de ordem %I64d | maior lote %I64d | sinais %I64d | ciclos %I64d | comissao real %.2f por lote em %.2f lotes",
                              g_ticks_total, g_quote_updates, g_price_changes, g_same_ms, g_dup_exact, g_invalid_ticks, g_out_of_order, g_batch_max,
                              g_signal_seq, g_cycle_seq, g_comm_real_lots > 0 ? g_comm_real_sum / g_comm_real_lots : 0.0, g_comm_real_lots);
   PrintFormat("%s | DEINIT %d | %s", MI_NAME, reason, lat);
   PrintFormat("%s | FEED | %s", MI_NAME, feed);
   Ev("DEINIT", 0, StringFormat("reason %d | %s | %s", reason, lat, feed));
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

   // cotacao atual executavel (decisao e protecao sempre no preco mais recente) [BUG-06/08]
   MqlTick q;
   g_qvalid = (SymbolInfoTick(g_sym, q) && q.bid > 0.0 && q.ask > 0.0 && q.ask >= q.bid);
   if(g_qvalid) { g_qbid = q.bid; g_qask = q.ask; }

   g_prev_fire_buy  = g_fire_buy;
   g_prev_fire_sell = g_fire_sell;
   g_fire_buy   = FastTrigger(1, g_trig_buy);
   g_fire_sell  = FastTrigger(-1, g_trig_sell);
   g_score_buy  = AuxScore(1);
   g_score_sell = AuxScore(-1);
   g_em_buy     = ExpectedMove(1);
   g_em_sell    = ExpectedMove(-1);
   g_cost_pts   = (g_qvalid ? (g_qask - g_qbid) / g_point : g_f.spread_pts) + g_commission_pts + 2.0 * InpSlippageEstPts;

   if(MQLInfoInteger(MQL_VISUAL_MODE)) g_ui.PollTester();
   CheckDailyLimit();

   bool evaluated = false;
   switch(g_state)
     {
      case ST_POSITION:
         ManagePosition();
         break;
      case ST_ENTRY_SENT:
      case ST_CLOSE_SENT:
      case ST_RECONCILE:
      case ST_DISARMED:
      case ST_SAFE_LOCK:
         Reconcile(false);
         if(g_state == ST_ARMED)   // flat confirmado agora: avalia ja neste tick (sem cooldown)
           {
            if(InpEntryMode == MI_VIRTUAL_DUAL_TRIGGER) EvaluateVirtual(); else EvaluateOco();
            evaluated = true;
           }
         break;
      case ST_ARMED:
         if(InpEntryMode == MI_VIRTUAL_DUAL_TRIGGER) EvaluateVirtual();
         else                                        EvaluateOco();
         evaluated = true;
         break;
     }
   // sinais novos fora do estado ARMED tambem entram no estudo de markout (sem entrada)
   if(!evaluated || InpEntryMode == MI_SERVER_OCO)
     {
      string why = (InpEntryMode == MI_SERVER_OCO && evaluated) ? "OCO" : "G_STATE " + StateStr(g_state);
      if(g_fire_buy && !g_prev_fire_buy)   RegisterSignal(1,  false, why, g_trig_buy);
      if(g_fire_sell && !g_prev_fire_sell) RegisterSignal(-1, false, why, g_trig_sell);
     }
   LatPush(g_lat_t2d, g_lat_t2d_n, g_lat_t2d_h, (double)(GetMicrosecondCount() - g_tick_recv_us));
  }

void OnTimer()
  {
   CheckConnection();
   ProcessDeferred();
   static ulong last_rec = 0;
   ulong nowus = GetMicrosecondCount();
   if(g_state != ST_ARMED || InpEntryMode == MI_SERVER_OCO || nowus - last_rec >= 1000000)
     {
      last_rec = nowus;
      Reconcile(true);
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
         if(g_ui.Paused() && InpEntryMode == MI_SERVER_OCO) RemoveAllOwnOrders("PAUSA");
        }
      UpdatePanel();
     }
  }

// handler curto: so atualiza estado e marca o trabalho pesado [7.1]
void OnTradeTransaction(const MqlTradeTransaction &trans, const MqlTradeRequest &request, const MqlTradeResult &result)
  {
   if(trans.type == TRADE_TRANSACTION_REQUEST)
     {
      if(g_req_id == 0 || result.request_id != g_req_id) return;
      double ms = (double)(GetMicrosecondCount() - g_req_send_us) / 1000.0;
      if(g_state == ST_ENTRY_SENT) { g_cyc.s2t_ms = ms; LatPush(g_lat_s2t, g_lat_s2t_n, g_lat_s2t_h, ms); }
      if(!IsSendOk(result.retcode))
        {
         g_rejects++;
         Ev(g_state == ST_ENTRY_SENT ? "ENTRY_REJECTED" : "CLOSE_REJECTED", g_cyc.dir, StringFormat("async | retcode %u %s", result.retcode, result.comment));
         g_req_id = 0;
         if(g_state == ST_ENTRY_SENT)
           {
            ResetCycle();
            g_reject_until = NowMsc() + (ulong)MathMax(0, InpRejectCooldownMs);
            g_pending_reconcile = true;           // confirma que nada abriu antes de rearmar
            SetState(ST_RECONCILE, "ENTRADA RECUSADA");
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
      if(g_state == ST_ENTRY_SENT || g_state == ST_ARMED || g_state == ST_RECONCILE)
        {
         if(g_state != ST_ENTRY_SENT) ResetCycle();   // OCO disparou no servidor / fill tardio
         OnPositionConfirmed(trans.position, "DEAL_IN", trans.deal);
        }
      else
         g_pending_reconcile = true;                    // entrada inesperada: reconciliacao decide
      return;
     }
   if(entry == DEAL_ENTRY_OUT || entry == DEAL_ENTRY_INOUT || entry == DEAL_ENTRY_OUT_BY)
     {
      if(g_cyc.pos_ticket != 0 && !PositionSelectByTicket(g_cyc.pos_ticket))
         g_pending_finalize = true;
      else if(g_cyc.pos_ticket != 0 && g_state == ST_CLOSE_SENT)
        {
         Ev("PARTIAL_CLOSE", g_cyc.dir, StringFormat("restam %.2f | reenviando", PositionGetDouble(POSITION_VOLUME)));
         string why = g_cyc.exit_reason;
         g_req_id = 0;
         SetState(ST_POSITION, "FECHAMENTO PARCIAL");
         SendClose(why);
        }
      else
         g_pending_reconcile = true;
     }
  }
//+------------------------------------------------------------------+
