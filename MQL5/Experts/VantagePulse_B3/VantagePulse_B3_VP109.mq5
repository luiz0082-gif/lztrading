//+------------------------------------------------------------------+
//|                                  VantagePulse_B3_VP109.mq5       |
//| VantagePulse B3 - versao-alvo 1.09 (VP-B3-SPEC-109, 01/12/2026)  |
//| Baseline: VantagePulse_B3_v1.08.mq5 (intacto, nao tocado)        |
//+------------------------------------------------------------------+
//| ARQUIVO SEPARADO. Ja existia um VantagePulse_B3_v1.09.mq5 (linha |
//| anterior do painel/otimizacao) que NAO foi alterado; por isso    |
//| esta implementacao da especificacao VP109 tem nome proprio.      |
//|                                                                  |
//| O QUE MUDA EM RELACAO A v1.08 (ver README_VP109.md)              |
//|  P0 ingestao   : CopyTicks em lotes, cursor composto (time_msc + |
//|                  registros ja consumidos naquele ms), backlog,   |
//|                  nenhum tick some em silencio.                   |
//|  P0 buffer     : dimensionado por atividade, cobertura medida;   |
//|                  janela lenta incompleta bloqueia a entrada.     |
//|  P0 dados      : quote x negocio x lado reportado x lado inferido|
//|                  em canais separados.                            |
//|  P0 sinal      : 3 familias independentes (A baseline v1.08, B   |
//|                  exaustao/fade, C pullback) com maquina de       |
//|                  estados por episodio; sinal vencido nao entra.  |
//|  P0 lucro      : MFE/MAE por posicao, saida por retencao do pico,|
//|                  por estagnacao + perda de forca, sinal oposto   |
//|                  com piso liquido, tempo so no lucro.            |
//|  Execucao      : maquina de estados da ordem, fill parcial,      |
//|                  fechamento parcial, retry com backoff,          |
//|                  reconciliacao antes de nova entrada.            |
//|  Telemetria    : manifesto, eventos, sinais (contrafactual),     |
//|                  operacoes e integridade dos dados (VP109_*).    |
//|  Modos         : DIAGNOSTIC_ONLY (padrao) / SHADOW_SIGNALS /     |
//|                  TRADE_ONE_EXPERIMENT.                           |
//|                                                                  |
//| REGRAS MANTIDAS: lote fixo, sem escada/martingale, Stop Loss     |
//| implementado e DESLIGADO por padrao, uma posicao por instancia.  |
//| SEM STOP, uma posicao perdedora pode ficar aberta ate fechamento |
//| manual ou de fim de sessao. Nao e promessa de lucro; os valores  |
//| das familias B/C e das saidas novas sao HIPOTESES a validar.     |
//+------------------------------------------------------------------+
#property copyright "VantagePulse Quantitative Systems"
#property version   "1.09"
#property strict
#property description "VantagePulse B3 VP109: ingestao de ticks em lotes, buffer por atividade, 3 familias de sinal,"
#property description "saida por retencao/estagnacao, execucao reconciliada e telemetria VP109. Padrao: so diagnostico."

#include <Trade/Trade.mqh>
#include <LZ/LZPanelM1Host.mqh>

#define VP_VERSION   "1.09-VP109"
#define VP_SPEC_ID   "VP-B3-SPEC-109"
#define VP_NH        7
#define VP_SIGMAX    256
#define VP_TPS_HIST  600

//------------------------------- Enums ------------------------------
enum VP_STOP_TYPE   { VP_STOP_OFF = 0, VP_STOP_POINTS = 1, VP_STOP_MONEY = 2 };
enum VP_OP_MODE     { VP_MODE_DIAGNOSTIC_ONLY = 0, VP_MODE_SHADOW_SIGNALS = 1, VP_MODE_TRADE_ONE_EXPERIMENT = 2 };
enum VP_SIGNAL_MODE { VP_SIG_BASELINE_MOMENTUM = 0, VP_SIG_IMPULSE_EXHAUSTION_FADE = 1, VP_SIG_PULLBACK_CONTINUATION = 2 };
enum VP_EX_STATE    { EX_FLAT = 0, EX_ENTRY_SENT = 1, EX_ENTRY_PLACED = 2, EX_ENTRY_PARTIAL = 3, EX_OPEN = 4, EX_EXIT_SENT = 5, EX_EXIT_PARTIAL = 6 };
enum VP_EP_STATE    { EP_IDLE = 0, EP_IMPULSE_DETECTED = 1, EP_DECELERATION = 2, EP_CONFIRMATION = 3, EP_SIGNAL_VALID = 4,
                      EP_ENTRY_PENDING = 5, EP_IN_POSITION = 6, EP_EXIT_PENDING = 7, EP_COOLDOWN = 8 };

//------------------------------- Inputs -----------------------------
input group "00 | MODO DE OPERACAO (VP109)"
input VP_OP_MODE     InpOperationMode      = VP_MODE_DIAGNOSTIC_ONLY;    // Modo: so diagnostico (padrao) / sombra de todas as familias / negociar UMA familia
input VP_SIGNAL_MODE InpSignalMode         = VP_SIG_BASELINE_MOMENTUM;   // Familia de sinal selecionada (a unica que pode enviar ordens)
input bool           InpShadowAllSignalFamilies = false;                 // Calcular e registrar tambem as outras familias (sem negociar)

input group "01 | IDENTIDADE E EXECUCAO"
input ulong  InpMagicNumber             = 6112109; // Magic exclusivo desta linha (v1.08 usa 6112026)
input double InpLots                    = 1.0;     // Volume fixo; sem escada nem progressao
input bool   InpAllowBuy                = true;    // Permitir compras
input bool   InpAllowSell               = true;    // Permitir vendas
input int    InpDeviationPoints         = 10;      // Desvio em SYMBOL_POINT da API (nao no ponto de indice); a conversao e registrada
input double InpPointSize               = 0.0;     // 0=auto: WIN/WDO usam 1.0; demais usam SYMBOL_POINT
input int    InpMaxOpenPositions        = 1;       // Posicoes por instancia (somente 1 e aceito na VP109)
input bool   InpLadderEnable            = false;   // Escada removida na VP109: true e recusado
input int    InpExecutionTimeoutMs      = 3000;    // Entrada/saida sem resolucao apos este prazo = reconciliar e cancelar

input group "02 | SINAL: TICK INTELLIGENCE (FAMILIA A = BASELINE V1.08)"
input int    InpFastWindowMs            = 500;     // Janela rapida
input int    InpMidWindowMs             = 1500;    // Janela de contexto
input int    InpSlowWindowMs            = 4000;    // Janela de regime
input int    InpMinFastTicks            = 4;       // Minimo de atualizacoes na janela rapida
input int    InpMinMidTicks             = 8;       // Minimo de atualizacoes na janela intermediaria
input double InpMinFastMovePoints       = 5.0;     // Deslocamento direcional minimo na janela rapida
input double InpMinMidMovePoints        = 12.0;    // Escala de referencia para o contexto intermediario no score
input double InpMinFastEfficiency       = 0.25;    // |deslocamento| / caminho, 0..1
input double InpMinDirectionalConsistency = 0.52;  // Fracao de alteracoes alinhadas ao sentido do movimento
input double InpMinSignalScore          = 52.0;    // Score minimo para entrada, 0..100
input double InpMaxMidCounterMovePts    = 10.0;    // Permite recuo moderado no contexto intermediario
input double InpMaxSlowCounterMovePts   = 25.0;    // Bloqueia entrada se contexto lento contradiz alem deste valor
input bool   InpUseReportedTradeFlags   = true;    // Usa fluxo de negocios (flags BUY/SELL do feed) no score
input bool   InpAllowInferredTradeSide  = true;    // Permite lado inferido por Last x Bid/Ask (proxy, sempre registrado a parte; true reproduz a v1.08)

input group "03 | SINAL: REGIME E ATIVIDADE"
input double InpMinMidRegimeEfficiency  = 0.08;    // Bloqueia contexto extremamente lateral
input double InpMinSlowRegimeEfficiency = 0.05;    // Bloqueia ausencia de deslocamento estrutural
input bool   InpBlockLowActivity        = true;    // Exige amostra minima de ticks

input group "04 | FREQUENCIA DE ENTRADAS"
input int    InpCooldownMs              = 600;     // Pausa entre entradas (market clock)
input int    InpMaxEntriesPerMinute     = 8;       // Limite de entradas por minuto do servidor
input int    InpMinEntryGapMs           = 500;     // Intervalo minimo absoluto entre entradas
input bool   InpUseSpreadFilter         = true;    // Bloquear entrada com spread acima do limite
input int    InpMaxSpreadPoints         = 15;      // Spread maximo em pontos de indice

input group "05 | DADOS: INGESTAO DE TICKS E BUFFER (VP109)"
input bool   InpUseTickCatchup          = true;    // true: CopyTicks em lotes a partir do cursor; false: so o snapshot do tick (comportamento v1.08, marcado no CSV)
input int    InpTickBatchSize           = 2000;    // Ticks novos por leitura
input int    InpMaxCatchupBatchesPerEvent = 5;     // Leituras por evento; sobra = backlog (bloqueia entrada)
input int    InpMaxSignalAgeMs          = 250;     // Idade maxima do sinal e atraso maximo do feed para entrar (ms de mercado)
input int    InpSignalEvalMinMs         = 20;      // Avalia as familias no maximo a cada X ms de mercado (todo tick continua entrando no buffer); 0 = a cada tick
input double InpPeakTicksPerSecond      = 1500.0;  // Prior de ticks/s no P99.9 (o EA usa o maior entre este e o medido)
input double InpBufferSafetyFactor      = 2.0;     // Capacidade >= ticks/s x janela lenta x fator (recomendado >= 2)
input int    InpBufferMaxCapacity       = 200000;  // Teto de memoria do buffer (ticks). Alcancado = entradas bloqueadas e evento critico
input double InpMinBufferCoveragePercent = 95.0;   // Cobertura minima da janela lenta pelo buffer, %
input int    InpDataGapBlockMs          = 5000;    // Intervalo entre ticks acima deste valor bloqueia entradas por uma janela lenta
input int    InpWarmupMs                = 10000;   // Historico de aquecimento carregado no init (nunca negocia ticks historicos)

input group "06 | FAMILIA B: EXAUSTAO DE IMPULSO / FADE (HIPOTESE, SO SOMBRA ATE VALIDAR)"
input int    InpFadeImpulseWindowMs     = 1500;    // Janela do impulso
input double InpFadeMinImpulsePoints    = 20.0;    // Piso absoluto de deslocamento do impulso (pts)
input double InpFadeAbnormalZ           = 2.5;     // Deslocamento e velocidade acima de media + Z desvios do proprio ativo (EWMA)
input int    InpFadeDistHalfLifeSec     = 300;     // Meia-vida da distribuicao recente (s)
input double InpFadeDecelRatioPct       = 50.0;    // Velocidade a favor do impulso <= X% do pico = desaceleracao
input int    InpFadePauseMs             = 400;     // Sem renovar o extremo por este tempo
input int    InpFadeMinRetraceTicks     = 3;       // Retracao minima desde o extremo, em ticks do ativo
input double InpFadeContraAgreement     = 0.58;    // Fracao de passos contrarios na janela rapida (evidencia de rejeicao)
input bool   InpFadeRequireReportedFlow = false;   // Exigir fluxo REPORTADO contrario (nunca proxy)
input double InpFadeInvalidationPoints  = 4.0;     // Extremo renovado alem deste valor, com velocidade, invalida a hipotese (pts)
input int    InpFadeEpisodeTimeoutMs    = 8000;    // Episodio sem sinal apos este prazo e descartado

input group "07 | FAMILIA C: PULLBACK / CONTINUACAO (HIPOTESE, SO SOMBRA ATE VALIDAR)"
input int    InpPbImpulseWindowMs       = 3000;    // Janela do impulso original
input double InpPbMinImpulsePoints      = 25.0;    // Impulso original minimo (pts)
input double InpPbMinImpulseEfficiency  = 0.35;    // Eficiencia minima do impulso
input double InpPbMinRetraceFracPct     = 15.0;    // Correcao minima, % do impulso
input double InpPbMaxRetraceFracPct     = 50.0;    // Correcao maxima, % do impulso (acima = reversao, descarta)
input double InpPbPressureWeakeningPct  = 25.0;    // Pressao contraria recente menor que a da correcao em X%
input int    InpPbMicroWindowMs         = 400;     // Janela do micro extremo e da pressao recente
input int    InpPbConfirmTicks          = 1;       // Rompimento do micro extremo por N ticks
input int    InpPbEpisodeTimeoutMs      = 10000;   // Episodio sem sinal apos este prazo e descartado

input group "08 | PROFIT: ALVO E SAIDAS DE LUCRO"
input bool   InpUseTakeProfit           = false;   // Opcional: usar alvo (TP) em pontos
input double InpTakeProfitPoints        = 0.0;     // TP fixo opcional; 0=desligado
input bool   InpUseTrailing             = true;    // Trailing legado v1.08 sobre o pico de lucro
input double InpTrailArmPoints          = 35.0;    // Arma o trailing/retencao quando o pico de lucro atinge N pontos
input double InpTrailArmNetMoney        = 0.0;     // Arma tambem quando o MFE liquido estimado atinge este valor (R$); 0=so pontos
input double InpTrailDistancePoints     = 15.0;    // Trailing legado: distancia fixa minima desde o pico
input double InpTrailPeakPercent        = 40.0;    // Trailing legado: distancia percentual do pico; vale o maior
input bool   InpUseRetentionExit        = false;   // NOVO: saida por retencao do MFE liquido (piso protegido)
input double InpProfitRetentionPercent  = 60.0;    // Retencao: manter ao menos X% do MFE liquido estimado
input double InpMinNetProfitToClose     = 0.0;     // Piso liquido (R$) de retencao/estagnacao
input double InpMaxGivebackPoints       = 0.0;     // Devolucao maxima do pico em pontos; 0=desligado
input double InpMaxGivebackMoney        = 0.0;     // Devolucao maxima do pico em R$; 0=desligado
input bool   InpUseStagnationExit       = false;   // NOVO: sai no lucro quando o preco para de renovar o pico E ha perda de forca
input int    InpStagnationMs            = 1500;    // Tempo sem novo pico favoravel
input double InpStagMinRetracePoints    = 3.0;     // Sinal de perda de forca: retracao minima do pico (pts); 0=nao usa
input double InpStagContraRatio         = 0.55;    // Sinal de perda de forca: passos contrarios na janela rapida
input double InpStagSpeedDropPercent    = 50.0;    // Sinal de perda de forca: velocidade a favor caiu X% do pico; 0=nao usa
input double InpStagReportedContra      = 0.30;    // Sinal de perda de forca: fluxo REPORTADO contrario (0..1); 0=nao usa
input bool   InpUseOppositeSignalExit   = true;    // Sair em sinal oposto forte quando houver lucro minimo
input double InpOppositeExitScore       = 78.0;    // Score contrario (familia A) para disparar saida
input double InpOppositeExitMinPoints   = 5.0;     // Lucro minimo bruto em pontos para saida por sinal oposto
input double InpOppositeExitMinNetMoney = 0.0;     // Piso liquido estimado (R$) para saida por sinal oposto
input bool   InpUseTimeExit             = true;    // Saida por tempo SOMENTE NO LUCRO (nunca fecha perda por tempo)
input int    InpTimeExitSeconds         = 25;      // Prazo da saida por tempo no lucro
input double InpTimeExitMinPoints       = 5.0;     // Lucro minimo bruto em pontos para a saida por tempo
input double InpTimeExitMinNetMoney     = 0.0;     // Piso liquido estimado (R$) para a saida por tempo

input group "09 | STOP LOSS (OPCIONAL, DESLIGADO POR PADRAO)"
input VP_STOP_TYPE InpStopType          = VP_STOP_OFF; // Stop loss: Desligado (padrao) / Pontos / Dinheiro
input double InpStopPoints              = 100.0;   // Stop em pontos (perda maxima por operacao)
input double InpStopMoney               = 150.0;   // Stop em R$ da posicao inteira
input bool   InpVirtualStops            = false;   // false=SL/TP no servidor; true=virtuais (nao protegem se o terminal cair)

input group "10 | EXECUCAO DE FECHAMENTO"
input int    InpCloseRetryMs            = 500;     // Backoff inicial entre tentativas de fechamento (dobra ate 8x)
input int    InpMaxCloseRetries         = 8;       // Apos N falhas: alerta no painel/log e entradas bloqueadas (continua tentando)
input int    InpPlacedOrderTimeoutMs    = 2000;    // Cancela ordem de mercado que permaneceu apenas colocada

input group "11 | SESSAO B3 (HORA DO SERVIDOR)"
input bool   InpUseSessionFilter        = true;    // Filtrar entradas por horario
input int    InpSessionStartHour        = 9;       // Inicio hora servidor
input int    InpSessionStartMinute      = 10;      // Inicio minuto servidor
input int    InpSessionEndHour          = 17;      // Fim exclusivo hora servidor
input int    InpSessionEndMinute        = 30;      // Fim exclusivo minuto servidor
input bool   InpForceEndOfDayClose      = true;    // Fechar posicao ao atingir horario limite
input int    InpEodHour                 = 17;      // Hora do fechamento
input int    InpEodMinute               = 40;      // Minuto do fechamento

input group "12 | RISCO DIARIO E CUSTOS (MOEDA DA CONTA)"
input bool   InpUseDailyLossLimit       = true;    // Parar e fechar ao atingir a perda diaria
input double InpDailyLossLimitMoney     = 300.0;   // Perda liquida diaria; 0=desligado
input double InpDailyProfitLimitMoney   = 0.0;     // Lucro liquido diario; 0=desligado
input bool   InpIncludeFloatingInDaily  = true;    // Inclui P/L flutuante proprio no limite diario
input double InpCostPerContractRT       = 0.0;     // Corretagem ida+volta por contrato (R$). 0 com taxas 0 = COST_UNKNOWN (nao e custo zero validado)
input double InpFeePerContractRT        = 0.0;     // Emolumentos/taxas ida+volta por contrato (R$)
input double InpSlippageEstPoints       = 0.0;     // Slippage estimado por lado (pts de indice)

input group "13 | PAINEL E TELEMETRIA"
input bool   InpShowPanel               = true;    // Exibir painel LZ Modelo 1
input int    InpPanelX                  = 14;      // Painel: distancia da borda esquerda (px)
input int    InpPanelY                  = 22;      // Painel: distancia do topo (px)
input bool   InpEnableCSV               = true;    // Gravar os CSV VP109_* em MQL5/Files/VP109
input int    InpFlushIntervalMs         = 1000;    // Gravar o buffer de telemetria a cada X ms
input bool   InpVerboseBlocks           = true;    // Registrar motivos de bloqueio de entrada
input int    InpDiagnosticEveryMs       = 1000;    // Intervalo do SIGNAL_DIAG e da linha de integridade (ms); 0=desliga

input group "14 | OPCIONAIS (nao alteram decisoes)"
input bool   InpManageOnTimer           = false;   // Reavaliar saidas tambem no timer quando nao chega tick
input bool   InpPersistState            = false;   // So ao vivo: persistir MFE/MAE/pico por ticket em variaveis globais

//------------------------------- Types ------------------------------
struct SWindowStats
{
   double net_points, path_points, efficiency, agreement, quote_imbalance;
   double trade_imbalance;       // combinado (v1.08): reportado + inferido quando permitido
   double trade_imb_reported;    // so flags BUY/SELL do feed
   double trade_imb_inferred;    // so proxy Last x Bid/Ask
   int    ticks, price_changes, trade_samples, rep_samples, inf_samples, quote_updates, trade_updates;
   long   span_ms;
};

struct SSignal
{
   bool   valid;
   long   id;
   long   episode;
   int    family;       // 0=A, 1=B, 2=C
   int    dir;
   long   ts_msc;       // tick que confirmou o sinal
   double score;
   string comp;
   string trig;
};

struct SEpisode
{
   int    state;
   long   id, start_msc, ext_msc, state_msc, corr_msc;
   int    dir;
   double ext_fav, ext_fav_at_decel, peak_speed, imp_size, corr_min_fav, settled_max, seg_max, ext_price;
   long   seg_start;
   int    renewals;
   long   last_end_msc;
   double last_ext_fav;
   int    last_dir;
};

struct SPos
{
   bool   active;
   ulong  ticket, pos_id;
   int    dir;
   double volume, req_volume, entry_price, ref_price, entry_spread, entry_slip_pts;
   long   open_msc, peak_msc, last_exp_msc, send_msc;
   double peak_pts, mae_pts, mfe_money_gross, mfe_money_net, mae_money, max_giveback_pts, peak_fast_speed;
   int    family;
   long   sig_id;
   long   sig_msc;
   string entry_reason;
   ulong  send_us, fill_us;
   bool   opp_logged;
};

struct SCf
{
   bool   active, entered, emitted;
   long   id, episode;
   int    family, dir, done;
   long   t0, ts;
   double bid0, ask0, mid0, spread0, score, mfe, mae;
   double exec_h[VP_NH], mid_h[VP_NH];
   string comp, gate, trig;
   double fast_net, mid_net, slow_net, fast_path, fast_eff, fast_speed, fast_accel, mid_speed, slow_speed;
   int    quote_upd, trade_upd, rep_samples, inf_samples;
   double rep_imb, inf_imb, cover_ms, age_ms;
   long   backlog_ms;
};

//------------------------------- Globals ----------------------------
CTrade   g_trade;
CLZM1Host g_ui;
MqlTick  g_last_tick;
bool     g_have_last = false;
MqlTick  g_tmp[];
MqlTick  g_edge[];
int      g_edge_n = 0;
long     g_cur_msc = 0;
bool     g_cur_set = false;
long     g_prev_raw_msc = 0;

MqlTick  g_buf[];
int      g_cap = 0, g_head = -1, g_count = 0;
double   g_point_unit = 0.0, g_ticksize_pts = 0.0, g_mpp = 0.0;
bool     g_hedging = true;
bool     g_init_ok = false;

SWindowStats g_fast, g_mid, g_slow;
bool     g_windows_ready = false;
double   g_buy_score = 0.0, g_sell_score = 0.0;
int      g_signal_direction = 0;
string   g_regime = "AGUARDANDO";
string   g_last_filter_reason = "inicializando";
string   g_last_block = "";
string   g_last_event = "INICIALIZANDO";

// contadores de integridade (cumulativos)
long c_copy_calls = 0, c_copy_err = 0, c_copy_zero = 0, c_recovered = 0, c_proc = 0, c_dup_boundary = 0, c_boundary_mismatch = 0;
long c_same_ms = 0, c_invalid = 0, c_ooo = 0, c_quote_upd = 0, c_trade_upd = 0, c_rep_side = 0, c_inf_side = 0;
long c_f_bid = 0, c_f_ask = 0, c_f_last = 0, c_f_vol = 0, c_f_buy = 0, c_f_sell = 0, c_gaps = 0, c_snapshot = 0, c_warm = 0;
long c_max_gap_ms = 0, c_max_backlog_ms = 0, c_buf_incomplete = 0, c_buf_grow = 0, c_stale = 0, c_ev_lost = 0, c_sig_lost = 0;
int  g_max_batch = 0, g_last_err = 0, g_peak_occ = 0;
bool g_last_batch_full = false;
long g_lag_ms = 0, g_latest_msc = 0, g_coverage_ms = 0;
bool g_buf_complete = false, g_warm_done = false, g_connected = true, g_buf_limit_warned = false;
long g_gap_block_until = 0, g_reconnect_block_until = 0;
ulong g_err_wall_ms = 0;
double g_ingest_us_last = 0.0;
long g_tps_hist[VP_TPS_HIST];
int  g_tps_n = 0, g_tps_head = 0;
long g_tps_sec = 0, g_tps_cnt = 0;
double g_tps_obs_max = 0.0;
double g_sp_min = 1e18, g_sp_max = 0.0, g_sp_sum = 0.0;
long g_sp_n = 0;
double g_sp_ring[2048];
int  g_sp_head = 0, g_sp_cnt = 0;
ulong g_last_integrity_ms = 0, g_last_diag_ms = 0, g_last_panel_ms = 0, g_last_flush_ms = 0, g_last_warn_ms = 0;

// sinais, episodios, contrafactual
SSignal  g_sig[3];
SEpisode g_ep[3];
long     g_signal_seq = 0, g_episode_seq = 0, g_stale_logged_id = 0;
int      g_regA_dir = 0;
long     g_regA_msc = 0, g_regA_ep = 0;
SCf      g_cf[VP_SIGMAX];
int      g_cf_n = 0;   // contrafactuais ativos (CfTick nao varre os 256 slots por tick)
long     g_last_eval_msc = 0;
bool     g_eval_pending = false, g_panel_built = false;
ulong    g_last_recon_wall2 = 0;
int      g_hz[VP_NH] = {100, 250, 500, 1000, 2000, 5000, 10000};
SWindowStats g_impB, g_impC;
double   g_mean_x = 0.0, g_var_x = 0.0, g_mean_s = 0.0, g_var_s = 0.0, g_dist_secs = 0.0;
long     g_dist_t = 0;

// execucao
VP_EX_STATE g_ex = EX_FLAT;
SPos     g_pos;
double   g_req_vol = 0.0;
int      g_req_dir = 0;
int      g_req_family = 0;
long     g_req_sig_id = 0, g_req_sig_msc = 0;
double   g_req_ref = 0.0, g_req_spread = 0.0;
ulong    g_req_wall = 0, g_req_us = 0;
ulong    g_pending_order = 0;
string   g_exit_reason = "";
int      g_close_fails = 0;
ulong    g_close_last_wall = 0, g_close_first_wall = 0;
bool     g_exit_critical = false, g_crit_lock = false;
long     g_last_close_msc = 0, g_last_entry_msc = 0;
long     g_reject_until_msc = 0;
datetime g_entry_minute_bucket = 0;
int      g_entries_this_minute = 0;
bool     g_recon_flag = false;
ulong    g_last_recon_wall = 0;
ulong    g_cancel_wall = 0;

int      g_day_key = 0;
datetime g_day_start = 0;
double   g_daily_closed = 0.0, g_daily_floating = 0.0, g_daily_net = 0.0;
bool     g_daily_loss_locked = false, g_daily_profit_locked = false;
int      g_daily_trades = 0, g_daily_wins = 0;
bool     g_paused = false;
ulong    g_last_daily_wall = 0;
long     g_last_trade_net_ts = 0;

// telemetria
string   g_buf_ev[], g_buf_sig[], g_buf_tr[], g_buf_int[];
int      g_n_ev = 0, g_n_sig = 0, g_n_tr = 0, g_n_int = 0;
string   g_dir_csv = "VP109";

//------------------------------- Helpers ----------------------------
string Number(const double v, const int d = 2) { return DoubleToString(v, d); }
double Clamp(const double x, const double lo, const double hi) { return MathMax(lo, MathMin(hi, x)); }
string DirName(const int d) { return d > 0 ? "BUY" : (d < 0 ? "SELL" : "NEUTRAL"); }
string Clip(const string t, const int n) { return (StringLen(t) > n) ? StringSubstr(t, 0, n - 2) + ".." : t; }
string Esc(const string s) { string r = s; StringReplace(r, ";", ","); StringReplace(r, "\r", " "); StringReplace(r, "\n", " "); return r; }
string Money(const double v) { return "R$ " + (v >= 0.0 ? "+" : "-") + DoubleToString(MathAbs(v), 2); }
string FamName(const int f) { return f == 0 ? "A_MOMENTUM_CONTINUATION" : (f == 1 ? "B_IMPULSE_EXHAUSTION_FADE" : "C_PULLBACK_CONTINUATION"); }
string FamShort(const int f) { return f == 0 ? "A" : (f == 1 ? "B" : "C"); }

// relogio de MERCADO (tick): estrategia, cooldown, idade de sinal. Nunca o relogio do PC no tester.
long MktMs() { return g_have_last ? (long)g_last_tick.time_msc : (long)TimeCurrent() * 1000; }
// relogio de PAREDE para timeouts/retry de execucao (no tester usa o relogio de mercado)
ulong WallMs() { return MQLInfoInteger(MQL_TESTER) ? (ulong)MktMs() : GetTickCount64(); }

double PointUnit()
{
   if(InpPointSize > 0.0) return InpPointSize;
   string sym = _Symbol;
   StringToUpper(sym);
   if(StringFind(sym, "WIN") == 0 || StringFind(sym, "WDO") == 0) return 1.0;
   return _Point;
}

double TickSizePrice()
{
   double ts = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   if(ts <= 0.0) ts = _Point;
   return ts;
}

double NormalizePriceToTick(const double price)
{
   double ts = TickSizePrice();
   return NormalizeDouble(MathRound(price / ts) * ts, _Digits);
}

int VolumeDigits(const double step)
{
   for(int d = 0; d <= 8; d++) if(MathAbs(step - NormalizeDouble(step, d)) < 1e-10) return d;
   return 8;
}

double NormalizeTradeVolume(const double requested)
{
   double vmin = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN), vmax = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
   double step = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
   if(vmin <= 0.0 || vmax <= 0.0 || step <= 0.0 || requested < vmin) return 0.0;
   double v = MathFloor(requested / step + 1e-9) * step;
   if(v < vmin) return 0.0;
   if(v > vmax) v = MathFloor(vmax / step + 1e-9) * step;
   return NormalizeDouble(v, VolumeDigits(step));
}

bool CostKnown() { return (InpCostPerContractRT > 0.0 || InpFeePerContractRT > 0.0); }
double CostRT(const double vol) { return (InpCostPerContractRT + InpFeePerContractRT) * vol; }
double MoneyOfPts(const double pts, const double vol) { return pts * g_mpp * vol; }
// P/L liquido estimado da posicao aberta (saida pelo preco executavel; spread ja esta no preco; so slippage de saida e custos)
double NetMoneyEst(const double gross_pts, const double vol) { return MoneyOfPts(gross_pts, vol) - CostRT(vol) - MoneyOfPts(InpSlippageEstPoints, vol); }
double CostPtsRoundTrip() { return (g_mpp > 0.0) ? (InpCostPerContractRT + InpFeePerContractRT) / g_mpp + 2.0 * InpSlippageEstPoints : 2.0 * InpSlippageEstPoints; }

//------------------------------- Telemetria (buffers + CSV) ----------
string DayStamp()
{
   MqlDateTime dt;
   TimeToStruct(TimeTradeServer(), dt);
   return StringFormat("%04d%02d%02d", dt.year, dt.mon, dt.day);
}

string CsvName(const string kind) { return g_dir_csv + "\\VP109_" + kind + "_" + _Symbol + "_" + DayStamp() + ".csv"; }

string EvHeader()
{
   return "server_time;tick_msc;event;exec_state;signal_state;detail;direction;score;bid;ask;spread_pts;value1;value2;daily_net";
}
string SigHeader()
{
   return "signal_id;episode_id;family;algo_version;direction;signal_time;entered;gate;trigger;score;score_components;"
          "fast_net;fast_path;fast_eff;fast_speed_ptsps;fast_accel;mid_net;mid_speed_ptsps;slow_net;slow_speed_ptsps;"
          "quote_updates_fast;trade_updates_fast;rep_samples;inf_samples;trade_imb_reported;trade_imb_inferred_proxy;"
          "spread_pts;buffer_coverage_ms;backlog_ms;signal_age_ms;bid0;ask0;"
          "exec_100ms;exec_250ms;exec_500ms;exec_1000ms;exec_2000ms;exec_5000ms;exec_10000ms;"
          "mid_100ms;mid_250ms;mid_500ms;mid_1000ms;mid_2000ms;mid_5000ms;mid_10000ms;"
          "net_est_100ms;net_est_250ms;net_est_500ms;net_est_1000ms;net_est_2000ms;net_est_5000ms;net_est_10000ms;"
          "mfe_exec_10s;mae_exec_10s;cost_status";
}
string TrHeader()
{
   return "position_id;ticket;entry_deals;exit_deals;family;signal_id;direction;volume;ref_price;fill_price;exit_price;"
          "signal_time;send_time;fill_time;close_time;lat_signal_to_send_ms_market;lat_send_to_fill_ms_market;hold_ms;"
          "spread_entry_pts;slip_entry_pts;slip_exit_pts;slip_exit_favorable_pts;"
          "mfe_pts;mae_pts;mfe_money_gross;mfe_money_net_est;mae_money;time_to_mfe_ms;max_giveback_pts;mfe_captured_pct;"
          "exit_reason;gross_pl;commission;fee;swap;slip_est_money;cost_est_money;net_realized;cost_status;entry_reason";
}
string IntHeader()
{
   return "server_time;tick_msc;ticks_received;ticks_recovered;ticks_processed;dup_boundary_removed;same_ms_preserved;boundary_mismatch;"
          "invalid_skipped;out_of_order_skipped;copy_calls;copy_errors;copy_zero;last_error;backlog_ms;backlog_full_batch;max_batch;"
          "buffer_capacity;buffer_occupancy;buffer_peak_occupancy;buffer_coverage_ms;slow_window_ms;buffer_complete;buffer_grow_events;buffer_incomplete_events;"
          "tps_obs_max;quote_updates;trade_updates;reported_side;inferred_side_proxy;"
          "spread_min;spread_avg;spread_p50;spread_p95;spread_max;flag_bid;flag_ask;flag_last;flag_volume;flag_buy;flag_sell;"
          "max_gap_ms;gap_events;sync_state;last_tick_age_ms;lag_ms;snapshot_mode_ticks;warmup_ticks;stale_signals;telemetry_lost";
}

void PushLine(string &arr[], int &n, const string line, const int cap)
{
   if(n >= cap) { c_ev_lost++; return; }
   if(ArraySize(arr) <= n) ArrayResize(arr, MathMin(cap, MathMax(256, n * 2)));
   arr[n++] = line;
}

string EpStateName(const int s);
string SigStateText()
{
   int f = (int)InpSignalMode;
   return (f == 0) ? ("A:" + (g_sig[0].valid ? "SIGNAL_VALID" : "IDLE")) : (FamShort(f) + ":" + EpStateName(g_ep[f].state));
}

void LogRow(const string event_name, const string detail, const int direction = 0, const double score = 0.0,
            const double value1 = 0.0, const double value2 = 0.0)
{
   g_last_event = event_name;
   Print("[VP109] ", event_name, " | ", detail);
   if(!InpEnableCSV) return;
   double sp = g_have_last ? (g_last_tick.ask - g_last_tick.bid) / MathMax(1e-9, g_point_unit) : 0.0;
   string line = TimeToString(TimeTradeServer(), TIME_DATE | TIME_SECONDS) + ";" + (string)(g_have_last ? (long)g_last_tick.time_msc : 0) + ";" + event_name + ";" +
                 EnumToString(g_ex) + ";" + SigStateText() + ";" + Esc(detail) + ";" + DirName(direction) + ";" + DoubleToString(score, 2) + ";" +
                 DoubleToString(g_have_last ? g_last_tick.bid : 0.0, _Digits) + ";" + DoubleToString(g_have_last ? g_last_tick.ask : 0.0, _Digits) + ";" +
                 DoubleToString(sp, 2) + ";" + DoubleToString(value1, 2) + ";" + DoubleToString(value2, 2) + ";" + DoubleToString(g_daily_net, 2);
   PushLine(g_buf_ev, g_n_ev, line, 20000);
}

bool CsvAppend(const string file, const string header, const string &lines[], const int n)
{
   if(n <= 0) return true;
   FolderCreate(g_dir_csv, 0);
   int h = FileOpen(file, FILE_READ | FILE_WRITE | FILE_TXT | FILE_ANSI | FILE_SHARE_READ | FILE_SHARE_WRITE);
   if(h == INVALID_HANDLE) { Print("[VP109] CSV indisponivel: ", file, " erro=", GetLastError()); return false; }
   if(FileSize(h) == 0) FileWriteString(h, header + "\r\n");
   FileSeek(h, 0, SEEK_END);
   for(int i = 0; i < n; i++) FileWriteString(h, lines[i] + "\r\n");
   FileClose(h);
   return true;
}

void FlushTelemetry(const bool force = false)
{
   ulong now = GetTickCount64();
   if(!force && now - g_last_flush_ms < (ulong)MathMax(100, InpFlushIntervalMs)) return;
   g_last_flush_ms = now;
   if(!InpEnableCSV) { g_n_ev = 0; g_n_sig = 0; g_n_tr = 0; g_n_int = 0; return; }
   if(c_ev_lost > 0 || c_sig_lost > 0)
   {
      Print("[VP109] TELEMETRY_LOSS eventos=", c_ev_lost, " sinais=", c_sig_lost, " (buffer cheio; contado e registrado)");
      string l = TimeToString(TimeTradeServer(), TIME_DATE | TIME_SECONDS) + ";0;TELEMETRY_LOSS;-;-;eventos=" + (string)c_ev_lost + " sinais=" + (string)c_sig_lost + ";NEUTRAL;0;0;0;0;0;0;0";
      c_ev_lost = 0; c_sig_lost = 0;
      if(ArraySize(g_buf_ev) <= g_n_ev) ArrayResize(g_buf_ev, g_n_ev + 1);
      g_buf_ev[g_n_ev++] = l;
   }
   if(g_n_ev > 0)  { CsvAppend(CsvName("events"), EvHeader(), g_buf_ev, g_n_ev); g_n_ev = 0; }
   if(g_n_sig > 0) { CsvAppend(CsvName("signals"), SigHeader(), g_buf_sig, g_n_sig); g_n_sig = 0; }
   if(g_n_tr > 0)  { CsvAppend(CsvName("trades"), TrHeader(), g_buf_tr, g_n_tr); g_n_tr = 0; }
   if(g_n_int > 0) { CsvAppend(CsvName("data_integrity"), IntHeader(), g_buf_int, g_n_int); g_n_int = 0; }
}

//------------------------------- Manifesto --------------------------
string InputsManifest()
{
   string m = "";
//@@MANIFEST_BEGIN@@
   m += "InpOperationMode=" + (string)InpOperationMode + ";";
   m += "InpSignalMode=" + (string)InpSignalMode + ";";
   m += "InpShadowAllSignalFamilies=" + (string)InpShadowAllSignalFamilies + ";";
   m += "InpMagicNumber=" + (string)InpMagicNumber + ";";
   m += "InpLots=" + (string)InpLots + ";";
   m += "InpAllowBuy=" + (string)InpAllowBuy + ";";
   m += "InpAllowSell=" + (string)InpAllowSell + ";";
   m += "InpDeviationPoints=" + (string)InpDeviationPoints + ";";
   m += "InpPointSize=" + (string)InpPointSize + ";";
   m += "InpMaxOpenPositions=" + (string)InpMaxOpenPositions + ";";
   m += "InpLadderEnable=" + (string)InpLadderEnable + ";";
   m += "InpExecutionTimeoutMs=" + (string)InpExecutionTimeoutMs + ";";
   m += "InpFastWindowMs=" + (string)InpFastWindowMs + ";";
   m += "InpMidWindowMs=" + (string)InpMidWindowMs + ";";
   m += "InpSlowWindowMs=" + (string)InpSlowWindowMs + ";";
   m += "InpMinFastTicks=" + (string)InpMinFastTicks + ";";
   m += "InpMinMidTicks=" + (string)InpMinMidTicks + ";";
   m += "InpMinFastMovePoints=" + (string)InpMinFastMovePoints + ";";
   m += "InpMinMidMovePoints=" + (string)InpMinMidMovePoints + ";";
   m += "InpMinFastEfficiency=" + (string)InpMinFastEfficiency + ";";
   m += "InpMinDirectionalConsistency=" + (string)InpMinDirectionalConsistency + ";";
   m += "InpMinSignalScore=" + (string)InpMinSignalScore + ";";
   m += "InpMaxMidCounterMovePts=" + (string)InpMaxMidCounterMovePts + ";";
   m += "InpMaxSlowCounterMovePts=" + (string)InpMaxSlowCounterMovePts + ";";
   m += "InpUseReportedTradeFlags=" + (string)InpUseReportedTradeFlags + ";";
   m += "InpAllowInferredTradeSide=" + (string)InpAllowInferredTradeSide + ";";
   m += "InpMinMidRegimeEfficiency=" + (string)InpMinMidRegimeEfficiency + ";";
   m += "InpMinSlowRegimeEfficiency=" + (string)InpMinSlowRegimeEfficiency + ";";
   m += "InpBlockLowActivity=" + (string)InpBlockLowActivity + ";";
   m += "InpCooldownMs=" + (string)InpCooldownMs + ";";
   m += "InpMaxEntriesPerMinute=" + (string)InpMaxEntriesPerMinute + ";";
   m += "InpMinEntryGapMs=" + (string)InpMinEntryGapMs + ";";
   m += "InpUseSpreadFilter=" + (string)InpUseSpreadFilter + ";";
   m += "InpMaxSpreadPoints=" + (string)InpMaxSpreadPoints + ";";
   m += "InpUseTickCatchup=" + (string)InpUseTickCatchup + ";";
   m += "InpTickBatchSize=" + (string)InpTickBatchSize + ";";
   m += "InpMaxCatchupBatchesPerEvent=" + (string)InpMaxCatchupBatchesPerEvent + ";";
   m += "InpMaxSignalAgeMs=" + (string)InpMaxSignalAgeMs + ";";
   m += "InpSignalEvalMinMs=" + (string)InpSignalEvalMinMs + ";";
   m += "InpPeakTicksPerSecond=" + (string)InpPeakTicksPerSecond + ";";
   m += "InpBufferSafetyFactor=" + (string)InpBufferSafetyFactor + ";";
   m += "InpBufferMaxCapacity=" + (string)InpBufferMaxCapacity + ";";
   m += "InpMinBufferCoveragePercent=" + (string)InpMinBufferCoveragePercent + ";";
   m += "InpDataGapBlockMs=" + (string)InpDataGapBlockMs + ";";
   m += "InpWarmupMs=" + (string)InpWarmupMs + ";";
   m += "InpFadeImpulseWindowMs=" + (string)InpFadeImpulseWindowMs + ";";
   m += "InpFadeMinImpulsePoints=" + (string)InpFadeMinImpulsePoints + ";";
   m += "InpFadeAbnormalZ=" + (string)InpFadeAbnormalZ + ";";
   m += "InpFadeDistHalfLifeSec=" + (string)InpFadeDistHalfLifeSec + ";";
   m += "InpFadeDecelRatioPct=" + (string)InpFadeDecelRatioPct + ";";
   m += "InpFadePauseMs=" + (string)InpFadePauseMs + ";";
   m += "InpFadeMinRetraceTicks=" + (string)InpFadeMinRetraceTicks + ";";
   m += "InpFadeContraAgreement=" + (string)InpFadeContraAgreement + ";";
   m += "InpFadeRequireReportedFlow=" + (string)InpFadeRequireReportedFlow + ";";
   m += "InpFadeInvalidationPoints=" + (string)InpFadeInvalidationPoints + ";";
   m += "InpFadeEpisodeTimeoutMs=" + (string)InpFadeEpisodeTimeoutMs + ";";
   m += "InpPbImpulseWindowMs=" + (string)InpPbImpulseWindowMs + ";";
   m += "InpPbMinImpulsePoints=" + (string)InpPbMinImpulsePoints + ";";
   m += "InpPbMinImpulseEfficiency=" + (string)InpPbMinImpulseEfficiency + ";";
   m += "InpPbMinRetraceFracPct=" + (string)InpPbMinRetraceFracPct + ";";
   m += "InpPbMaxRetraceFracPct=" + (string)InpPbMaxRetraceFracPct + ";";
   m += "InpPbPressureWeakeningPct=" + (string)InpPbPressureWeakeningPct + ";";
   m += "InpPbMicroWindowMs=" + (string)InpPbMicroWindowMs + ";";
   m += "InpPbConfirmTicks=" + (string)InpPbConfirmTicks + ";";
   m += "InpPbEpisodeTimeoutMs=" + (string)InpPbEpisodeTimeoutMs + ";";
   m += "InpUseTakeProfit=" + (string)InpUseTakeProfit + ";";
   m += "InpTakeProfitPoints=" + (string)InpTakeProfitPoints + ";";
   m += "InpUseTrailing=" + (string)InpUseTrailing + ";";
   m += "InpTrailArmPoints=" + (string)InpTrailArmPoints + ";";
   m += "InpTrailArmNetMoney=" + (string)InpTrailArmNetMoney + ";";
   m += "InpTrailDistancePoints=" + (string)InpTrailDistancePoints + ";";
   m += "InpTrailPeakPercent=" + (string)InpTrailPeakPercent + ";";
   m += "InpUseRetentionExit=" + (string)InpUseRetentionExit + ";";
   m += "InpProfitRetentionPercent=" + (string)InpProfitRetentionPercent + ";";
   m += "InpMinNetProfitToClose=" + (string)InpMinNetProfitToClose + ";";
   m += "InpMaxGivebackPoints=" + (string)InpMaxGivebackPoints + ";";
   m += "InpMaxGivebackMoney=" + (string)InpMaxGivebackMoney + ";";
   m += "InpUseStagnationExit=" + (string)InpUseStagnationExit + ";";
   m += "InpStagnationMs=" + (string)InpStagnationMs + ";";
   m += "InpStagMinRetracePoints=" + (string)InpStagMinRetracePoints + ";";
   m += "InpStagContraRatio=" + (string)InpStagContraRatio + ";";
   m += "InpStagSpeedDropPercent=" + (string)InpStagSpeedDropPercent + ";";
   m += "InpStagReportedContra=" + (string)InpStagReportedContra + ";";
   m += "InpUseOppositeSignalExit=" + (string)InpUseOppositeSignalExit + ";";
   m += "InpOppositeExitScore=" + (string)InpOppositeExitScore + ";";
   m += "InpOppositeExitMinPoints=" + (string)InpOppositeExitMinPoints + ";";
   m += "InpOppositeExitMinNetMoney=" + (string)InpOppositeExitMinNetMoney + ";";
   m += "InpUseTimeExit=" + (string)InpUseTimeExit + ";";
   m += "InpTimeExitSeconds=" + (string)InpTimeExitSeconds + ";";
   m += "InpTimeExitMinPoints=" + (string)InpTimeExitMinPoints + ";";
   m += "InpTimeExitMinNetMoney=" + (string)InpTimeExitMinNetMoney + ";";
   m += "InpStopType=" + (string)InpStopType + ";";
   m += "InpStopPoints=" + (string)InpStopPoints + ";";
   m += "InpStopMoney=" + (string)InpStopMoney + ";";
   m += "InpVirtualStops=" + (string)InpVirtualStops + ";";
   m += "InpCloseRetryMs=" + (string)InpCloseRetryMs + ";";
   m += "InpMaxCloseRetries=" + (string)InpMaxCloseRetries + ";";
   m += "InpPlacedOrderTimeoutMs=" + (string)InpPlacedOrderTimeoutMs + ";";
   m += "InpUseSessionFilter=" + (string)InpUseSessionFilter + ";";
   m += "InpSessionStartHour=" + (string)InpSessionStartHour + ";";
   m += "InpSessionStartMinute=" + (string)InpSessionStartMinute + ";";
   m += "InpSessionEndHour=" + (string)InpSessionEndHour + ";";
   m += "InpSessionEndMinute=" + (string)InpSessionEndMinute + ";";
   m += "InpForceEndOfDayClose=" + (string)InpForceEndOfDayClose + ";";
   m += "InpEodHour=" + (string)InpEodHour + ";";
   m += "InpEodMinute=" + (string)InpEodMinute + ";";
   m += "InpUseDailyLossLimit=" + (string)InpUseDailyLossLimit + ";";
   m += "InpDailyLossLimitMoney=" + (string)InpDailyLossLimitMoney + ";";
   m += "InpDailyProfitLimitMoney=" + (string)InpDailyProfitLimitMoney + ";";
   m += "InpIncludeFloatingInDaily=" + (string)InpIncludeFloatingInDaily + ";";
   m += "InpCostPerContractRT=" + (string)InpCostPerContractRT + ";";
   m += "InpFeePerContractRT=" + (string)InpFeePerContractRT + ";";
   m += "InpSlippageEstPoints=" + (string)InpSlippageEstPoints + ";";
   m += "InpShowPanel=" + (string)InpShowPanel + ";";
   m += "InpPanelX=" + (string)InpPanelX + ";";
   m += "InpPanelY=" + (string)InpPanelY + ";";
   m += "InpEnableCSV=" + (string)InpEnableCSV + ";";
   m += "InpFlushIntervalMs=" + (string)InpFlushIntervalMs + ";";
   m += "InpVerboseBlocks=" + (string)InpVerboseBlocks + ";";
   m += "InpDiagnosticEveryMs=" + (string)InpDiagnosticEveryMs + ";";
   m += "InpManageOnTimer=" + (string)InpManageOnTimer + ";";
   m += "InpPersistState=" + (string)InpPersistState + ";";
//@@MANIFEST_END@@
   m += "InpUiX=" + (string)InpUiX + ";InpUiY=" + (string)InpUiY + ";InpUiW=" + (string)InpUiW + ";InpUiMoeda=" + InpUiMoeda + ";";
   return m;
}

void WriteManifest()
{
   if(!InpEnableCSV) return;
   string kv[];
   int n = 0;
   ArrayResize(kv, 80);
   kv[n++] = "key;value";
   kv[n++] = "spec;" + VP_SPEC_ID;
   kv[n++] = "version;" + VP_VERSION;
   kv[n++] = "source_file;" + __FILE__;
   kv[n++] = "compiled;" + (string)__DATETIME__;
   kv[n++] = "terminal_build;" + (string)TerminalInfoInteger(TERMINAL_BUILD);
   kv[n++] = "company;" + AccountInfoString(ACCOUNT_COMPANY);
   kv[n++] = "server;" + AccountInfoString(ACCOUNT_SERVER);
   kv[n++] = "symbol;" + _Symbol;
   kv[n++] = "digits;" + (string)_Digits;
   kv[n++] = "point;" + DoubleToString(_Point, _Digits);
   kv[n++] = "point_unit;" + DoubleToString(g_point_unit, 4);
   kv[n++] = "tick_size;" + DoubleToString(TickSizePrice(), _Digits);
   kv[n++] = "tick_value;" + DoubleToString(SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE), 5);
   kv[n++] = "contract_size;" + DoubleToString(SymbolInfoDouble(_Symbol, SYMBOL_TRADE_CONTRACT_SIZE), 2);
   kv[n++] = "money_per_point_per_contract;" + DoubleToString(g_mpp, 5);
   kv[n++] = "volume_min_max_step;" + DoubleToString(SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN), 2) + "/" + DoubleToString(SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX), 2) + "/" + DoubleToString(SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP), 2);
   kv[n++] = "account_mode;" + (g_hedging ? "HEDGING" : "NETTING");
   kv[n++] = "account_currency;" + AccountInfoString(ACCOUNT_CURRENCY);
   kv[n++] = "account_leverage;" + (string)AccountInfoInteger(ACCOUNT_LEVERAGE);
   kv[n++] = "account_balance_at_init;" + DoubleToString(AccountInfoDouble(ACCOUNT_BALANCE), 2);
   kv[n++] = "tester;" + (string)MQLInfoInteger(MQL_TESTER);
   kv[n++] = "tester_visual;" + (string)MQLInfoInteger(MQL_VISUAL_MODE);
   kv[n++] = "tester_tick_model_origin;NAO_DISPONIVEL_NO_EA (registrar no relatorio do tester; exigir 'Every tick based on real ticks' e ticks de origem)";
   kv[n++] = "operation_mode;" + EnumToString(InpOperationMode);
   kv[n++] = "signal_family;" + EnumToString(InpSignalMode);
   kv[n++] = "cost_status;" + (CostKnown() ? "COST_KNOWN" : "COST_UNKNOWN");
   kv[n++] = "deviation_api_points;" + (string)InpDeviationPoints + " (SYMBOL_POINT=" + DoubleToString(_Point, _Digits) + ") = " + DoubleToString(InpDeviationPoints * _Point / MathMax(1e-9, g_point_unit), 2) + " pts de indice";
   kv[n++] = "tick_ingestion_mode;" + ((InpUseTickCatchup && !MQLInfoInteger(MQL_TESTER)) ? "COPYTICKS_BATCH_CURSOR" : (MQLInfoInteger(MQL_TESTER) ? "TESTER_ONE_TICK_PER_EVENT_SNAPSHOT" : "SNAPSHOT_V108"));
   kv[n++] = "buffer_capacity_initial;" + (string)g_cap;
   kv[n++] = "git_branch_commit_sha256;preencher com tools/vp109/make_manifest.py (o EA nao calcula hash)";
   kv[n++] = "inputs;" + Esc(InputsManifest());
   string arr[];
   ArrayResize(arr, n - 1);
   for(int i = 1; i < n; i++) arr[i - 1] = kv[i];
   CsvAppend(CsvName("manifest"), kv[0], arr, n - 1);
}

//------------------------------- Buffer de ticks --------------------
int BIdx(const int back) { return (g_head - back + g_cap) % g_cap; }

double RequiredCapacity()
{
   double tps = MathMax(InpPeakTicksPerSecond, g_tps_obs_max);
   return MathCeil(tps * (double)InpSlowWindowMs / 1000.0 * MathMax(1.0, InpBufferSafetyFactor));
}

void BufResize(const int newcap)
{
   MqlTick tmp[];
   ArrayResize(tmp, newcap);
   int n = MathMin(g_count, newcap);
   for(int i = 0; i < n; i++)
   {
      int back = n - 1 - i;            // do mais antigo ao mais novo
      tmp[i] = g_buf[BIdx(back)];
   }
   ArrayResize(g_buf, newcap);
   for(int i = 0; i < n; i++) g_buf[i] = tmp[i];
   g_cap = newcap;
   g_count = n;
   g_head = n - 1;
}

void BufPush(const MqlTick &tk)
{
   g_head = (g_head + 1) % g_cap;
   g_buf[g_head] = tk;
   if(g_count < g_cap) g_count++;
   if(g_count > g_peak_occ) g_peak_occ = g_count;
}

void TpsNote(const long time_msc)
{
   long sec = time_msc / 1000;
   if(sec != g_tps_sec)
   {
      if(g_tps_sec > 0)
      {
         g_tps_hist[g_tps_head] = g_tps_cnt;
         g_tps_head = (g_tps_head + 1) % VP_TPS_HIST;
         if(g_tps_n < VP_TPS_HIST) g_tps_n++;
         double mx = 0.0;
         for(int i = 0; i < g_tps_n; i++) if((double)g_tps_hist[i] > mx) mx = (double)g_tps_hist[i];
         g_tps_obs_max = mx;     // maximo dos ultimos 600 s (conservador p/ P99.9)
      }
      g_tps_sec = sec; g_tps_cnt = 0;
   }
   g_tps_cnt++;
}

void SpreadNote(const double sp)
{
   if(sp < g_sp_min) g_sp_min = sp;
   if(sp > g_sp_max) g_sp_max = sp;
   g_sp_sum += sp; g_sp_n++;
   g_sp_ring[g_sp_head] = sp;
   g_sp_head = (g_sp_head + 1) % 2048;
   if(g_sp_cnt < 2048) g_sp_cnt++;
}

double SpreadPct(const double q)
{
   if(g_sp_cnt <= 0) return 0.0;
   double a[];
   ArrayResize(a, g_sp_cnt);
   for(int i = 0; i < g_sp_cnt; i++) a[i] = g_sp_ring[i];
   ArraySort(a);
   int k = (int)MathFloor(q * (g_sp_cnt - 1));
   return a[k];
}

//------------------------------- Janelas e Familia A ---------------
void ResetWindow(SWindowStats &w)
{
   w.net_points = 0.0; w.path_points = 0.0; w.efficiency = 0.0; w.agreement = 0.0; w.quote_imbalance = 0.0;
   w.trade_imbalance = 0.0; w.trade_imb_reported = 0.0; w.trade_imb_inferred = 0.0;
   w.ticks = 0; w.price_changes = 0; w.trade_samples = 0; w.rep_samples = 0; w.inf_samples = 0; w.quote_updates = 0; w.trade_updates = 0;
   w.span_ms = 0;
}

// Trajetoria. quote_imbalance = persistencia de mudanca de mid, NAO e fluxo agressor.
// Lado REPORTADO (flags BUY/SELL) e INFERIDO (Last x Bid/Ask) ficam em canais separados.
void BuildWindowStats(const int window_ms, SWindowStats &w)
{
   ResetWindow(w);
   if(g_count < 2 || g_head < 0) return;
   long now_msc = g_buf[g_head].time_msc;
   double current_mid = (g_buf[g_head].bid + g_buf[g_head].ask) * 0.5;
   double oldest_mid = current_mid;
   long oldest_msc = now_msc;
   double path_price = 0.0;
   int aligned = 0, opposed = 0, q_buy = 0, q_sell = 0;
   double rep_buy = 0.0, rep_sell = 0.0, inf_buy = 0.0, inf_sell = 0.0;
   double tol = TickSizePrice() * 0.10;

   for(int i = 0; i < g_count; i++)
   {
      int idx = BIdx(i);
      long age = now_msc - g_buf[idx].time_msc;
      if(age < 0) continue;
      if(age > window_ms && i > 0) break;
      w.ticks++;
      double mid = (g_buf[idx].bid + g_buf[idx].ask) * 0.5;
      oldest_mid = mid;
      oldest_msc = g_buf[idx].time_msc;
      uint fl = g_buf[idx].flags;
      if((fl & (TICK_FLAG_BID | TICK_FLAG_ASK)) != 0) w.quote_updates++;
      bool flag_last = ((fl & TICK_FLAG_LAST) != 0);
      bool flag_vol = ((fl & TICK_FLAG_VOLUME) != 0);
      if((flag_last || flag_vol) && g_buf[idx].last > 0.0) w.trade_updates++;

      if(InpUseReportedTradeFlags)
      {
         bool fb = ((fl & TICK_FLAG_BUY) != 0), fs = ((fl & TICK_FLAG_SELL) != 0);
         int side = 0; bool reported = false;
         if(fb && !fs) { side = 1; reported = true; }
         else if(fs && !fb) { side = -1; reported = true; }
         else if(flag_last && g_buf[idx].last > 0.0)
         {
            if(g_buf[idx].last >= g_buf[idx].ask - tol) side = 1;
            else if(g_buf[idx].last <= g_buf[idx].bid + tol) side = -1;
         }
         if(side != 0)
         {
            double vol = g_buf[idx].volume_real;
            if(vol <= 0.0) vol = (double)g_buf[idx].volume;
            if(vol <= 0.0) vol = 1.0;
            if(reported) { if(side > 0) rep_buy += vol; else rep_sell += vol; w.rep_samples++; }
            else         { if(side > 0) inf_buy += vol; else inf_sell += vol; w.inf_samples++; }
         }
      }
      if(i + 1 < g_count)
      {
         int oidx = BIdx(i + 1);
         if(now_msc - g_buf[oidx].time_msc <= window_ms)
         {
            double delta = mid - (g_buf[oidx].bid + g_buf[oidx].ask) * 0.5;
            path_price += MathAbs(delta);
            if(delta > tol) { q_buy++; aligned++; w.price_changes++; }
            else if(delta < -tol) { q_sell++; opposed++; w.price_changes++; }
         }
      }
   }
   w.span_ms = (long)MathMax(0, now_msc - oldest_msc);
   w.net_points = (current_mid - oldest_mid) / g_point_unit;
   w.path_points = path_price / g_point_unit;
   if(w.path_points > 0.0) w.efficiency = Clamp(MathAbs(w.net_points) / w.path_points, 0.0, 1.0);
   int dt = aligned + opposed;
   if(dt > 0)
   {
      int da = (w.net_points >= 0.0) ? aligned : opposed;
      w.agreement = (double)da / (double)dt;
      w.quote_imbalance = (double)(q_buy - q_sell) / (double)dt;
   }
   double tr = rep_buy + rep_sell, ti = inf_buy + inf_sell;
   if(tr > 0.0) w.trade_imb_reported = (rep_buy - rep_sell) / tr;
   if(ti > 0.0) w.trade_imb_inferred = (inf_buy - inf_sell) / ti;
   // combinado v1.08: reportado + (inferido, se permitido)
   double cb = rep_buy + (InpAllowInferredTradeSide ? inf_buy : 0.0), cs = rep_sell + (InpAllowInferredTradeSide ? inf_sell : 0.0);
   w.trade_samples = w.rep_samples + (InpAllowInferredTradeSide ? w.inf_samples : 0);
   if(cb + cs > 0.0) w.trade_imbalance = (cb - cs) / (cb + cs);
}

double SpeedPtsPerSec(const SWindowStats &w) { return (w.span_ms > 0) ? w.net_points / (double)w.span_ms * 1000.0 : 0.0; }
double DirectionAgreement(const SWindowStats &w, const int direction) { return Clamp((1.0 + direction * w.quote_imbalance) * 0.5, 0.0, 1.0); }

double ScoreDirection(const int direction, const SWindowStats &fast, const SWindowStats &mid, const SWindowStats &slow, string &comp, const bool want_comp = false)
{
   comp = "";
   if(direction == 0) return 0.0;
   double fast_move = direction * fast.net_points, mid_move = direction * mid.net_points, slow_move = direction * slow.net_points;
   double amp_score = Clamp(fast_move / MathMax(1.0, InpMinFastMovePoints * 3.0), 0.0, 1.0);
   double context_score = Clamp((mid_move + InpMaxMidCounterMovePts) / MathMax(1.0, InpMinMidMovePoints + InpMaxMidCounterMovePts), 0.0, 1.0);
   double eff_score = Clamp((fast.efficiency - 0.10) / 0.65, 0.0, 1.0);
   double mid_eff_score = Clamp((mid.efficiency - 0.05) / 0.45, 0.0, 1.0);
   double fast_agreement = DirectionAgreement(fast, direction), mid_agreement = DirectionAgreement(mid, direction);
   double agreement_score = Clamp((fast_agreement - 0.45) / 0.45, 0.0, 1.0);
   double persistence_score = Clamp((mid_agreement - 0.40) / 0.50, 0.0, 1.0);
   double slow_score = Clamp(1.0 + slow_move / MathMax(1.0, InpMaxSlowCounterMovePts), 0.0, 1.0);
   double fds = (fast.span_ms > 0) ? fast_move / (double)fast.span_ms : 0.0;
   double mds = (mid.span_ms > 0) ? mid_move / (double)mid.span_ms : 0.0;
   double ref_speed = MathMax(0.002, MathAbs(mds));
   double acc_score = Clamp((fds / ref_speed - 0.65) / 1.35, 0.0, 1.0);
   double act_score = Clamp((double)fast.ticks / (double)MathMax(1, InpMinFastTicks * 3), 0.0, 1.0);
   // pesos somam 100; o fluxo de negocios so entra com amostras validas (ausente != neutro)
   double weighted = 20.0 * amp_score + 10.0 * context_score + 12.0 * eff_score + 8.0 * mid_eff_score + 18.0 * agreement_score +
                     10.0 * persistence_score + 8.0 * slow_score + 8.0 * acc_score + 6.0 * act_score;
   double wt = 100.0;
   double trade_score = -1.0;
   if(fast.trade_samples >= 3)
   {
      trade_score = Clamp((direction * fast.trade_imbalance + 1.0) * 0.5, 0.0, 1.0);
      weighted += 10.0 * trade_score;
      wt += 10.0;
   }
   if(want_comp)
   comp = StringFormat("amp=%.2f;ctx=%.2f;eff=%.2f;meff=%.2f;agree=%.2f;pers=%.2f;slow=%.2f;acc=%.2f;act=%.2f;trade=%s;wsum=%.0f",
                       amp_score, context_score, eff_score, mid_eff_score, agreement_score, persistence_score, slow_score, acc_score, act_score,
                       trade_score < 0.0 ? "NA" : DoubleToString(trade_score, 2), wt);
   return Clamp(weighted / wt * 100.0, 0.0, 100.0);
}

bool DirectionPassesFilters(const int direction, const SWindowStats &fast, const SWindowStats &mid, const SWindowStats &slow,
                            const double score, string &reason)
{
   reason = "";
   if(InpBlockLowActivity && (fast.ticks < InpMinFastTicks || mid.ticks < InpMinMidTicks)) { reason = "atividade insuficiente"; return false; }
   double fast_move = direction * fast.net_points, mid_move = direction * mid.net_points, slow_move = direction * slow.net_points;
   if(fast_move < InpMinFastMovePoints) { reason = "impulso rapido abaixo do minimo"; return false; }
   if(fast.efficiency < InpMinFastEfficiency) { reason = "eficiencia rapida insuficiente"; return false; }
   if(DirectionAgreement(fast, direction) < InpMinDirectionalConsistency) { reason = "consistencia direcional insuficiente"; return false; }
   if(mid_move < -InpMaxMidCounterMovePts) { reason = "contexto intermediario contrario"; return false; }
   if(mid.efficiency < InpMinMidRegimeEfficiency) { reason = "regime intermediario sem eficiencia"; return false; }
   if(slow.efficiency < InpMinSlowRegimeEfficiency) { reason = "regime lento sem eficiencia"; return false; }
   if(slow_move < -InpMaxSlowCounterMovePts) { reason = "contexto lento contrario"; return false; }
   if(score < InpMinSignalScore) { reason = "score abaixo do minimo"; return false; }
   return true;
}

string g_compA_buy = "", g_compA_sell = "";
void CalculateSignalsA()
{
   BuildWindowStats(InpFastWindowMs, g_fast);
   BuildWindowStats(InpMidWindowMs, g_mid);
   BuildWindowStats(InpSlowWindowMs, g_slow);
   string dummy;
   g_buy_score = ScoreDirection(1, g_fast, g_mid, g_slow, dummy, false);
   g_sell_score = ScoreDirection(-1, g_fast, g_mid, g_slow, dummy, false);
   g_signal_direction = 0;
   if(g_mid.efficiency < InpMinMidRegimeEfficiency || g_slow.efficiency < InpMinSlowRegimeEfficiency) g_regime = "LATERAL/BAIXA EFICIENCIA";
   else if(g_fast.efficiency >= 0.60 && MathAbs(g_fast.net_points) >= InpMinFastMovePoints) g_regime = "IMPULSIVO";
   else if(g_mid.efficiency >= 0.30) g_regime = "DIRECIONAL";
   else g_regime = "TRANSICAO";
   string br, sr;
   bool bok = DirectionPassesFilters(1, g_fast, g_mid, g_slow, g_buy_score, br);
   bool sok = DirectionPassesFilters(-1, g_fast, g_mid, g_slow, g_sell_score, sr);
   if(bok && sok) g_signal_direction = (g_buy_score >= g_sell_score) ? 1 : -1;
   else if(bok) g_signal_direction = 1;
   else if(sok) g_signal_direction = -1;
   if(g_signal_direction > 0) g_last_filter_reason = "BUY QUALIFICADO";
   else if(g_signal_direction < 0) g_last_filter_reason = "SELL QUALIFICADO";
   else g_last_filter_reason = "BUY: " + br + " | SELL: " + sr;
}

//------------------------------- Contrafactual de sinais -----------
double CostStatusNum() { return CostKnown() ? 1.0 : 0.0; }

void CfEmit(const int i)
{
   if(g_cf[i].emitted) return;
   g_cf[i].emitted = true;
   string r = (string)g_cf[i].id + ";" + (string)g_cf[i].episode + ";" + FamName(g_cf[i].family) + ";" + VP_VERSION + ";" + DirName(g_cf[i].dir) + ";" +
              TimeToString((datetime)(g_cf[i].ts / 1000), TIME_DATE | TIME_SECONDS) + StringFormat(".%03d", (int)(g_cf[i].ts % 1000)) + ";" +
              (g_cf[i].entered ? "1" : "0") + ";" + Esc(g_cf[i].gate) + ";" + Esc(g_cf[i].trig) + ";" + DoubleToString(g_cf[i].score, 1) + ";" + Esc(g_cf[i].comp) + ";" +
              DoubleToString(g_cf[i].fast_net, 1) + ";" + DoubleToString(g_cf[i].fast_path, 1) + ";" + DoubleToString(g_cf[i].fast_eff, 2) + ";" +
              DoubleToString(g_cf[i].fast_speed, 1) + ";" + DoubleToString(g_cf[i].fast_accel, 1) + ";" + DoubleToString(g_cf[i].mid_net, 1) + ";" +
              DoubleToString(g_cf[i].mid_speed, 1) + ";" + DoubleToString(g_cf[i].slow_net, 1) + ";" + DoubleToString(g_cf[i].slow_speed, 1) + ";" +
              (string)g_cf[i].quote_upd + ";" + (string)g_cf[i].trade_upd + ";" + (string)g_cf[i].rep_samples + ";" + (string)g_cf[i].inf_samples + ";" +
              (g_cf[i].rep_samples >= 3 ? DoubleToString(g_cf[i].rep_imb, 2) : "NA") + ";" + (g_cf[i].inf_samples >= 3 ? DoubleToString(g_cf[i].inf_imb, 2) : "NA") + ";" +
              DoubleToString(g_cf[i].spread0, 1) + ";" + DoubleToString(g_cf[i].cover_ms, 0) + ";" + (string)g_cf[i].backlog_ms + ";" + DoubleToString(g_cf[i].age_ms, 0) + ";" +
              DoubleToString(g_cf[i].bid0, _Digits) + ";" + DoubleToString(g_cf[i].ask0, _Digits);
   int done = g_cf[i].done;
   for(int h = 0; h < VP_NH; h++) r += ";" + (h < done ? DoubleToString(g_cf[i].exec_h[h], 1) : "NA");
   for(int h = 0; h < VP_NH; h++) r += ";" + (h < done ? DoubleToString(g_cf[i].mid_h[h], 1) : "NA");
   double cost_pts = CostPtsRoundTrip();     // base executavel: spread ja esta no preco; custos e slippage ida+volta separados
   for(int h = 0; h < VP_NH; h++) r += ";" + (h < done ? DoubleToString(g_cf[i].exec_h[h] - cost_pts, 1) : "NA");
   r += ";" + DoubleToString(g_cf[i].mfe, 1) + ";" + DoubleToString(g_cf[i].mae, 1) + ";" + (CostKnown() ? "COST_KNOWN" : "COST_UNKNOWN");
   if(InpEnableCSV) PushLine(g_buf_sig, g_n_sig, r, 20000);
   g_cf[i].active = false;
   if(g_cf_n > 0) g_cf_n--;
}

void CfRegister(const SSignal &s, const bool entered, const string gate)
{
   int slot = -1;
   for(int i = 0; i < VP_SIGMAX; i++) if(!g_cf[i].active) { slot = i; break; }
   if(slot < 0) { c_sig_lost++; return; }
   double bid0 = g_last_tick.bid, ask0 = g_last_tick.ask;
   g_cf_n++;
   g_cf[slot].active = true; g_cf[slot].emitted = false; g_cf[slot].entered = entered;
   g_cf[slot].id = s.id; g_cf[slot].episode = s.episode; g_cf[slot].family = s.family; g_cf[slot].dir = s.dir;
   g_cf[slot].done = 0; g_cf[slot].t0 = (long)g_last_tick.time_msc; g_cf[slot].ts = s.ts_msc;
   g_cf[slot].bid0 = bid0; g_cf[slot].ask0 = ask0; g_cf[slot].mid0 = (bid0 + ask0) * 0.5;
   g_cf[slot].spread0 = (ask0 - bid0) / g_point_unit;
   g_cf[slot].score = s.score; g_cf[slot].mfe = 0.0; g_cf[slot].mae = 0.0;
   g_cf[slot].comp = s.comp; g_cf[slot].gate = gate; g_cf[slot].trig = s.trig;
   g_cf[slot].fast_net = g_fast.net_points; g_cf[slot].fast_path = g_fast.path_points; g_cf[slot].fast_eff = g_fast.efficiency;
   g_cf[slot].fast_speed = SpeedPtsPerSec(g_fast); g_cf[slot].mid_net = g_mid.net_points; g_cf[slot].mid_speed = SpeedPtsPerSec(g_mid);
   g_cf[slot].slow_net = g_slow.net_points; g_cf[slot].slow_speed = SpeedPtsPerSec(g_slow);
   g_cf[slot].fast_accel = g_cf[slot].fast_speed - g_cf[slot].mid_speed;
   g_cf[slot].quote_upd = g_fast.quote_updates; g_cf[slot].trade_upd = g_fast.trade_updates;
   g_cf[slot].rep_samples = g_fast.rep_samples; g_cf[slot].inf_samples = g_fast.inf_samples;
   g_cf[slot].rep_imb = g_fast.trade_imb_reported; g_cf[slot].inf_imb = g_fast.trade_imb_inferred;
   g_cf[slot].cover_ms = (double)g_coverage_ms; g_cf[slot].age_ms = (double)(g_latest_msc - s.ts_msc);
   g_cf[slot].backlog_ms = g_lag_ms;
   for(int h = 0; h < VP_NH; h++) { g_cf[slot].exec_h[h] = 0.0; g_cf[slot].mid_h[h] = 0.0; }
}

void CfMarkEntered(const long sig_id)
{
   for(int i = 0; i < VP_SIGMAX; i++) if(g_cf[i].active && g_cf[i].id == sig_id) { g_cf[i].entered = true; g_cf[i].gate = "ENTRADA"; }
}

void CfTick(const MqlTick &tk)
{
   if(g_cf_n <= 0) return;
   long t = (long)tk.time_msc;
   double mid = (tk.bid + tk.ask) * 0.5;
   for(int i = 0; i < VP_SIGMAX; i++)
   {
      if(!g_cf[i].active) continue;
      if(t < g_cf[i].t0) continue;
      int d = g_cf[i].dir;
      double ex = (d > 0) ? (tk.bid - g_cf[i].ask0) / g_point_unit : (g_cf[i].bid0 - tk.ask) / g_point_unit;   // preco executavel
      long el = t - g_cf[i].t0;
      if(el <= 10000)
      {
         if(ex > g_cf[i].mfe) g_cf[i].mfe = ex;
         if(ex < g_cf[i].mae) g_cf[i].mae = ex;
      }
      while(g_cf[i].done < VP_NH && el >= g_hz[g_cf[i].done])
      {
         g_cf[i].exec_h[g_cf[i].done] = ex;
         g_cf[i].mid_h[g_cf[i].done] = d * (mid - g_cf[i].mid0) / g_point_unit;
         g_cf[i].done++;
      }
      if(g_cf[i].done >= VP_NH) CfEmit(i);
   }
}

//------------------------------- Episodios (familias B e C) --------
void EpInit(SEpisode &e)
{
   e.state = EP_IDLE; e.id = 0; e.start_msc = 0; e.ext_msc = 0; e.state_msc = 0; e.corr_msc = 0; e.dir = 0;
   e.ext_fav = 0.0; e.ext_fav_at_decel = 0.0; e.peak_speed = 0.0; e.imp_size = 0.0; e.corr_min_fav = 0.0; e.settled_max = -1e18; e.seg_max = -1e18; e.ext_price = 0.0;
   e.seg_start = 0; e.renewals = 0; e.last_end_msc = 0; e.last_ext_fav = 0.0; e.last_dir = 0;
}

string EpStateName(const int s)
{
   switch(s)
   {
      case EP_IDLE: return "IDLE";
      case EP_IMPULSE_DETECTED: return "IMPULSE_DETECTED";
      case EP_DECELERATION: return "DECELERATION";
      case EP_CONFIRMATION: return "CONFIRMATION";
      case EP_SIGNAL_VALID: return "SIGNAL_VALID";
      case EP_ENTRY_PENDING: return "ENTRY_PENDING";
      case EP_IN_POSITION: return "IN_POSITION";
      case EP_EXIT_PENDING: return "EXIT_PENDING";
      case EP_COOLDOWN: return "COOLDOWN";
   }
   return "?";
}

void EpSet(const int fam, const int to, const string why)
{
   if(g_ep[fam].state == to) return;
   LogRow("EP_TRANSITION", FamShort(fam) + " ep=" + (string)g_ep[fam].id + " " + EpStateName(g_ep[fam].state) + "->" + EpStateName(to) + " | " + why, g_ep[fam].dir);
   g_ep[fam].state = to;
   g_ep[fam].state_msc = MktMs();
}

void EpEnd(const int fam, const string why)
{
   g_ep[fam].last_end_msc = MktMs();
   g_ep[fam].last_ext_fav = g_ep[fam].ext_fav;
   g_ep[fam].last_dir = g_ep[fam].dir;
   if(g_sig[fam].valid) g_sig[fam].valid = false;
   EpSet(fam, EP_COOLDOWN, why);
}

// extremos por tick (barato): so quando ha episodio ativo
void EpTick(const MqlTick &tk)
{
   double mid = (tk.bid + tk.ask) * 0.5;
   long t = (long)tk.time_msc;
   for(int f = 1; f <= 2; f++)
   {
      int st = g_ep[f].state;
      if(st < EP_IMPULSE_DETECTED || st > EP_SIGNAL_VALID) continue;
      double fav = g_ep[f].dir * mid;
      if(fav > g_ep[f].ext_fav + 1e-12) { g_ep[f].ext_fav = fav; g_ep[f].ext_msc = t; g_ep[f].ext_price = mid; g_ep[f].renewals++; }
      if(f == 2 && (st == EP_DECELERATION || st == EP_CONFIRMATION))
      {
         if(fav < g_ep[f].corr_min_fav) { g_ep[f].corr_min_fav = fav; g_ep[f].settled_max = -1e18; g_ep[f].seg_max = -1e18; g_ep[f].seg_start = t; }
         else
         {
            if(g_ep[f].seg_start == 0) g_ep[f].seg_start = t;
            if(t - g_ep[f].seg_start >= InpPbMicroWindowMs)
            {
               if(g_ep[f].seg_max > g_ep[f].settled_max) g_ep[f].settled_max = g_ep[f].seg_max;
               g_ep[f].seg_start = t; g_ep[f].seg_max = fav;
            }
            else if(fav > g_ep[f].seg_max) g_ep[f].seg_max = fav;
         }
      }
   }
}

void UpdateDist(const SWindowStats &w)
{
   long now = MktMs();
   double x = MathAbs(w.net_points);
   double sp = (w.span_ms > 0) ? x / (double)w.span_ms * 1000.0 : 0.0;
   if(g_dist_t == 0) { g_dist_t = now; g_mean_x = x; g_mean_s = sp; g_var_x = 0.0; g_var_s = 0.0; return; }
   double dt = (double)(now - g_dist_t) / 1000.0;
   if(dt < 0.05) return;
   double a = 1.0 - MathExp(-0.693147 * dt / MathMax(1.0, (double)InpFadeDistHalfLifeSec));
   double dx = x - g_mean_x, ds = sp - g_mean_s;
   g_mean_x += a * dx; g_var_x = (1.0 - a) * (g_var_x + a * dx * dx);
   g_mean_s += a * ds; g_var_s = (1.0 - a) * (g_var_s + a * ds * ds);
   g_dist_t = now; g_dist_secs += dt;
}

void SigMake(const int fam, const int dir, const double score, const string comp, const string trig)
{
   g_signal_seq++;
   g_sig[fam].valid = true; g_sig[fam].id = g_signal_seq; g_sig[fam].episode = g_ep[fam].id; g_sig[fam].family = fam;
   g_sig[fam].dir = dir; g_sig[fam].ts_msc = (long)g_last_tick.time_msc; g_sig[fam].score = score; g_sig[fam].comp = comp; g_sig[fam].trig = trig;
   CfRegister(g_sig[fam], false, (InpOperationMode == VP_MODE_TRADE_ONE_EXPERIMENT && (int)InpSignalMode == fam) ? "AGUARDANDO_ENTRADA" : "SOMBRA");
}

void EvalFamilyB()
{
   BuildWindowStats(InpFadeImpulseWindowMs, g_impB);
   long now = (long)g_last_tick.time_msc;
   double mid = (g_last_tick.bid + g_last_tick.ask) * 0.5;
   double cur_speed = (g_ep[1].dir != 0 && g_fast.span_ms > 0) ? g_ep[1].dir * g_fast.net_points / (double)g_fast.span_ms * 1000.0 : 0.0;
   switch(g_ep[1].state)
   {
      case EP_COOLDOWN:
         EpSet(1, EP_IDLE, "novo episodio exige novo impulso apos o encerramento");
         break;
      case EP_IDLE:
      {
         double x = MathAbs(g_impB.net_points);
         double sp = (g_impB.span_ms > 0) ? x / (double)g_impB.span_ms * 1000.0 : 0.0;
         double thr_net = MathMax(InpFadeMinImpulsePoints, g_mean_x + InpFadeAbnormalZ * MathSqrt(MathMax(0.0, g_var_x)));
         double thr_sp = g_mean_s + InpFadeAbnormalZ * MathSqrt(MathMax(0.0, g_var_s));
         if(g_dist_secs >= 60.0 && g_impB.ticks >= InpMinFastTicks && x >= thr_net && sp >= thr_sp && now > g_ep[1].last_end_msc)
         {
            int dir = g_impB.net_points > 0.0 ? 1 : -1;
            double fav = dir * mid;
            // novo episodio: novo extremo alem do episodio anterior quando a direcao se repete
            if(g_ep[1].last_dir == dir && g_ep[1].last_end_msc > 0 && fav <= g_ep[1].last_ext_fav) break;
            g_episode_seq++;
            g_ep[1].id = g_episode_seq; g_ep[1].dir = dir; g_ep[1].start_msc = now; g_ep[1].ext_fav = fav; g_ep[1].ext_msc = now; g_ep[1].ext_price = mid;
            g_ep[1].peak_speed = sp; g_ep[1].imp_size = x; g_ep[1].renewals = 0;
            EpSet(1, EP_IMPULSE_DETECTED, StringFormat("net=%.1f vel=%.1f (limiar %.1f/%.1f)", g_impB.net_points, sp, thr_net, thr_sp));
         }
         break;
      }
      case EP_IMPULSE_DETECTED:
         if(cur_speed > g_ep[1].peak_speed) g_ep[1].peak_speed = cur_speed;
         if(now - g_ep[1].start_msc > InpFadeEpisodeTimeoutMs) { EpEnd(1, "timeout do episodio"); break; }
         if(now - g_ep[1].ext_msc >= InpFadePauseMs && cur_speed <= g_ep[1].peak_speed * InpFadeDecelRatioPct / 100.0)
         {
            g_ep[1].ext_fav_at_decel = g_ep[1].ext_fav; g_ep[1].renewals = 0;
            EpSet(1, EP_DECELERATION, StringFormat("pausa %d ms, vel %.1f <= %.0f%% do pico %.1f", (int)(now - g_ep[1].ext_msc), cur_speed, InpFadeDecelRatioPct, g_ep[1].peak_speed));
         }
         break;
      case EP_DECELERATION:
      case EP_CONFIRMATION:
      {
         if(now - g_ep[1].start_msc > InpFadeEpisodeTimeoutMs) { EpEnd(1, "timeout do episodio"); break; }
         double beyond = (g_ep[1].ext_fav - g_ep[1].ext_fav_at_decel) / g_point_unit;
         if(g_ep[1].renewals > 0 && beyond >= InpFadeInvalidationPoints && cur_speed >= g_ep[1].peak_speed * InpFadeDecelRatioPct / 100.0)
         { EpEnd(1, StringFormat("extremo renovado +%.1f pts com velocidade: hipotese invalidada", beyond)); break; }
         double retrace = (g_ep[1].ext_fav - g_ep[1].dir * mid) / g_point_unit;
         double retr_ticks = (g_ticksize_pts > 0.0) ? retrace / g_ticksize_pts : 0.0;
         if(retr_ticks < InpFadeMinRetraceTicks) break;
         if(g_ep[1].state == EP_DECELERATION) EpSet(1, EP_CONFIRMATION, StringFormat("retracao %.1f ticks", retr_ticks));
         double contra = 1.0 - DirectionAgreement(g_fast, g_ep[1].dir);
         bool contra_ok = (contra >= InpFadeContraAgreement);
         bool rep_ok = (g_fast.rep_samples >= 3 && g_ep[1].dir * g_fast.trade_imb_reported <= -0.20);
         bool evidence = InpFadeRequireReportedFlow ? rep_ok : (contra_ok || rep_ok);
         if(!evidence) break;
         string comp = StringFormat("decel=%.2f;retrace_ticks=%.1f;contra=%.2f;rep_contra=%s;imp=%.1f;peak_speed=%.1f;cur_speed=%.1f",
                                    g_ep[1].peak_speed > 0.0 ? cur_speed / g_ep[1].peak_speed : 0.0, retr_ticks, contra, rep_ok ? "1" : "0", g_ep[1].imp_size, g_ep[1].peak_speed, cur_speed);
         double score = Clamp(50.0 + 10.0 * MathMin(5.0, retr_ticks) + 20.0 * (contra - 0.5), 0.0, 100.0);
         EpSet(1, EP_SIGNAL_VALID, "rejeicao confirmada: fade contra o impulso");
         SigMake(1, -g_ep[1].dir, score, comp, StringFormat("FADE|ep=%d|imp=%.1f", (int)g_ep[1].id, g_ep[1].imp_size));
         break;
      }
      case EP_SIGNAL_VALID:
         if(g_latest_msc - g_sig[1].ts_msc > InpMaxSignalAgeMs && !(InpOperationMode == VP_MODE_TRADE_ONE_EXPERIMENT && InpSignalMode == VP_SIG_IMPULSE_EXHAUSTION_FADE && g_ex != EX_FLAT))
            EpEnd(1, "sinal vencido sem entrada (episodio encerrado)");
         break;
      default: break;
   }
}

void EvalFamilyC()
{
   BuildWindowStats(InpPbImpulseWindowMs, g_impC);
   long now = (long)g_last_tick.time_msc;
   double mid = (g_last_tick.bid + g_last_tick.ask) * 0.5;
   switch(g_ep[2].state)
   {
      case EP_COOLDOWN:
         EpSet(2, EP_IDLE, "novo episodio exige novo impulso apos o encerramento");
         break;
      case EP_IDLE:
      {
         double x = MathAbs(g_impC.net_points);
         if(g_impC.ticks >= InpMinFastTicks && x >= InpPbMinImpulsePoints && g_impC.efficiency >= InpPbMinImpulseEfficiency && now > g_ep[2].last_end_msc)
         {
            int dir = g_impC.net_points > 0.0 ? 1 : -1;
            double fav = dir * mid;
            if(g_ep[2].last_dir == dir && g_ep[2].last_end_msc > 0 && fav <= g_ep[2].last_ext_fav) break;
            g_episode_seq++;
            g_ep[2].id = g_episode_seq; g_ep[2].dir = dir; g_ep[2].start_msc = now; g_ep[2].ext_fav = fav; g_ep[2].ext_msc = now; g_ep[2].ext_price = mid;
            g_ep[2].imp_size = x; g_ep[2].renewals = 0;
            EpSet(2, EP_IMPULSE_DETECTED, StringFormat("impulso %.1f pts, eficiencia %.2f", g_impC.net_points, g_impC.efficiency));
         }
         break;
      }
      case EP_IMPULSE_DETECTED:
      {
         if(now - g_ep[2].start_msc > InpPbEpisodeTimeoutMs) { EpEnd(2, "timeout do episodio"); break; }
         double retr = (g_ep[2].ext_fav - g_ep[2].dir * mid) / g_point_unit;
         double frac = (g_ep[2].imp_size > 0.0) ? retr / g_ep[2].imp_size * 100.0 : 0.0;
         if(frac >= InpPbMinRetraceFracPct)
         {
            g_ep[2].corr_msc = now; g_ep[2].corr_min_fav = g_ep[2].dir * mid; g_ep[2].settled_max = -1e18; g_ep[2].seg_max = -1e18; g_ep[2].seg_start = now;
            EpSet(2, EP_DECELERATION, StringFormat("correcao iniciada: %.1f%% do impulso", frac));
         }
         break;
      }
      case EP_DECELERATION:
      case EP_CONFIRMATION:
      {
         if(now - g_ep[2].start_msc > InpPbEpisodeTimeoutMs) { EpEnd(2, "timeout do episodio"); break; }
         double retr = (g_ep[2].ext_fav - g_ep[2].dir * mid) / g_point_unit;
         double frac = (g_ep[2].imp_size > 0.0) ? retr / g_ep[2].imp_size * 100.0 : 0.0;
         if(frac > InpPbMaxRetraceFracPct) { EpEnd(2, StringFormat("correcao %.1f%% acima do limite: reversao, descartado", frac)); break; }
         if(g_ep[2].state == EP_DECELERATION)
         {
            SWindowStats rec, corr;
            BuildWindowStats(InpPbMicroWindowMs, rec);
            BuildWindowStats((int)MathMax(InpPbMicroWindowMs * 2, MathMin(now - g_ep[2].corr_msc, InpPbImpulseWindowMs)), corr);
            double c_rec = 1.0 - DirectionAgreement(rec, g_ep[2].dir), c_corr = 1.0 - DirectionAgreement(corr, g_ep[2].dir);
            if(c_corr >= 0.40 && c_rec <= c_corr * (1.0 - InpPbPressureWeakeningPct / 100.0))
               EpSet(2, EP_CONFIRMATION, StringFormat("pressao contraria enfraqueceu: %.2f -> %.2f", c_corr, c_rec));
            break;
         }
         double f = g_ep[2].dir * mid;
         double tick_price = TickSizePrice();
         if(g_ep[2].settled_max > g_ep[2].corr_min_fav && f > g_ep[2].settled_max + InpPbConfirmTicks * tick_price)
         {
            string comp = StringFormat("retrace_pct=%.1f;imp=%.1f;micro_break=%.1f", frac, g_ep[2].imp_size, (f - g_ep[2].settled_max) / g_point_unit);
            double score = Clamp(55.0 + (InpPbMaxRetraceFracPct - frac) * 0.4 + 5.0 * InpPbConfirmTicks, 0.0, 100.0);
            EpSet(2, EP_SIGNAL_VALID, "rompimento do micro extremo na direcao original");
            SigMake(2, g_ep[2].dir, score, comp, StringFormat("PULLBACK|ep=%d|imp=%.1f", (int)g_ep[2].id, g_ep[2].imp_size));
         }
         break;
      }
      case EP_SIGNAL_VALID:
         if(g_latest_msc - g_sig[2].ts_msc > InpMaxSignalAgeMs && !(InpOperationMode == VP_MODE_TRADE_ONE_EXPERIMENT && InpSignalMode == VP_SIG_PULLBACK_CONTINUATION && g_ex != EX_FLAT))
            EpEnd(2, "sinal vencido sem entrada (episodio encerrado)");
         break;
      default: break;
   }
}

bool FamilyActive(const int f)
{
   if(InpOperationMode == VP_MODE_SHADOW_SIGNALS) return true;
   if((int)InpSignalMode == f) return true;
   return InpShadowAllSignalFamilies;
}

void EvaluateFamilies()
{
   CalculateSignalsA();     // sempre: a saida por sinal oposto usa o score da familia A
   long now = (long)g_last_tick.time_msc;
   if(FamilyActive(0))
   {
      // sinal A: borda (novo episodio) + reemissao minima InpMinEntryGapMs para a mesma direcao
      if(g_signal_direction != 0)
      {
         bool newep = (g_signal_direction != g_regA_dir);
         if(newep || now - g_regA_msc >= InpMinEntryGapMs)
         {
            if(newep) { g_episode_seq++; g_regA_ep = g_episode_seq; }
            g_signal_seq++;
            g_sig[0].valid = true; g_sig[0].id = g_signal_seq; g_sig[0].episode = g_regA_ep; g_sig[0].family = 0; g_sig[0].dir = g_signal_direction;
            g_sig[0].ts_msc = now; g_sig[0].score = (g_signal_direction > 0) ? g_buy_score : g_sell_score;
            { string cc; ScoreDirection(g_signal_direction, g_fast, g_mid, g_slow, cc, true); g_sig[0].comp = cc; }
            g_sig[0].trig = "BASELINE_V108|" + g_regime;
            g_regA_dir = g_signal_direction; g_regA_msc = now;
            CfRegister(g_sig[0], false, (InpOperationMode == VP_MODE_TRADE_ONE_EXPERIMENT && InpSignalMode == VP_SIG_BASELINE_MOMENTUM) ? "AGUARDANDO_ENTRADA" : "SOMBRA");
         }
         else g_sig[0].ts_msc = now;
      }
      else { g_sig[0].valid = false; g_regA_dir = 0; }
   }
   else g_sig[0].valid = false;
   if(FamilyActive(1)) { EvalFamilyB(); UpdateDist(g_impB); }
   if(FamilyActive(2)) EvalFamilyC();
}

//------------------------------- Ingestao ---------------------------
bool TickSame(const MqlTick &a, const MqlTick &b)
{
   return a.time_msc == b.time_msc && a.flags == b.flags && a.bid == b.bid && a.ask == b.ask && a.last == b.last &&
          a.volume == b.volume && a.volume_real == b.volume_real;
}

void PositionTrackTick(const MqlTick &tk);

void IngestOne(const MqlTick &tk)
{
   c_proc++;
   // cursor composto: (ms, registros consumidos neste ms)
   if(g_cur_set && (long)tk.time_msc == g_cur_msc) { }
   else { g_cur_msc = (long)tk.time_msc; g_cur_set = true; g_edge_n = 0; }
   if(ArraySize(g_edge) <= g_edge_n) ArrayResize(g_edge, g_edge_n + 64);
   g_edge[g_edge_n++] = tk;
   if((long)tk.time_msc == g_prev_raw_msc) c_same_ms++;
   g_prev_raw_msc = (long)tk.time_msc;

   if(tk.bid <= 0.0 || tk.ask <= 0.0 || tk.ask < tk.bid) { c_invalid++; return; }
   if(g_have_last && (long)tk.time_msc < (long)g_last_tick.time_msc) { c_ooo++; return; }
   if(g_have_last)
   {
      long gap = (long)tk.time_msc - (long)g_last_tick.time_msc;
      if(gap > c_max_gap_ms) c_max_gap_ms = gap;
      if(gap > InpDataGapBlockMs)
      {
         c_gaps++;
         g_gap_block_until = (long)tk.time_msc + InpSlowWindowMs;
         LogRow("DATA_GAP", "intervalo de " + (string)gap + " ms entre ticks; entradas bloqueadas por uma janela lenta", 0, 0.0, (double)gap, 0.0);
      }
   }
   BufPush(tk);
   uint fl = tk.flags;
   if((fl & TICK_FLAG_BID) != 0) c_f_bid++;
   if((fl & TICK_FLAG_ASK) != 0) c_f_ask++;
   if((fl & TICK_FLAG_LAST) != 0) c_f_last++;
   if((fl & TICK_FLAG_VOLUME) != 0) c_f_vol++;
   bool buy = ((fl & TICK_FLAG_BUY) != 0), sell = ((fl & TICK_FLAG_SELL) != 0);
   if(buy) c_f_buy++;
   if(sell) c_f_sell++;
   if((fl & (TICK_FLAG_BID | TICK_FLAG_ASK)) != 0) c_quote_upd++;
   bool trade_upd = (((fl & (TICK_FLAG_LAST | TICK_FLAG_VOLUME)) != 0) && tk.last > 0.0);
   if(trade_upd) c_trade_upd++;
   if(buy != sell) c_rep_side++;
   else if(trade_upd && (fl & TICK_FLAG_LAST) != 0) c_inf_side++;
   TpsNote((long)tk.time_msc);
   SpreadNote((tk.ask - tk.bid) / g_point_unit);

   g_last_tick = tk;
   g_have_last = true;
   if(g_warm_done)
   {
      PositionTrackTick(tk);
      CfTick(tk);
      EpTick(tk);
   }
}

int IngestSnapshot()
{
   MqlTick cur;
   if(!SymbolInfoTick(_Symbol, cur)) return 0;
   if(cur.bid <= 0.0 || cur.ask <= 0.0 || cur.ask < cur.bid) return 0;
   if(g_have_last && TickSame(cur, g_last_tick)) return 0;
   c_snapshot++; c_recovered++;
   IngestOne(cur);
   return 1;
}

int DrainTicks()
{
   ulong us0 = GetMicrosecondCount();
   g_last_batch_full = false;
   int total = 0;
   // Strategy Tester: cada OnTick entrega exatamente UM tick (nao ha coalescencia), entao o snapshot E o tick;
   // evita um CopyTicks por tick, que no tester custava horas. Ao vivo: CopyTicks em lotes (se InpUseTickCatchup).
   if(!InpUseTickCatchup || MQLInfoInteger(MQL_TESTER)) { total = IngestSnapshot(); g_ingest_us_last = (double)(GetMicrosecondCount() - us0); return total; }
   if(!g_cur_set) { g_ingest_us_last = 0.0; return 0; }
   int batches = MathMax(1, InpMaxCatchupBatchesPerEvent);
   for(int b = 0; b < batches; b++)
   {
      uint want = (uint)(MathMax(10, InpTickBatchSize) + g_edge_n + 1);
      ResetLastError();
      int n = CopyTicks(_Symbol, g_tmp, COPY_TICKS_ALL, (ulong)g_cur_msc, want);
      c_copy_calls++;
      if(n < 0)
      {
         int err = GetLastError();
         c_copy_err++; g_last_err = err; g_err_wall_ms = WallMs();
         if(err == ERR_HISTORY_TIMEOUT || err == ERR_HISTORY_SMALL_BUFFER || WallMs() - g_last_warn_ms > 5000)
         {
            g_last_warn_ms = WallMs();
            LogRow("COPYTICKS_ERROR", "retorno -1 erro=" + (string)err + " (lote nao e considerado completo; entradas bloqueadas)", 0, 0.0, (double)err, 0.0);
         }
         break;
      }
      if(n == 0) { c_copy_zero++; break; }
      c_recovered += n;
      int i = 0, skipped = 0;
      while(i < n && (long)g_tmp[i].time_msc == g_cur_msc && skipped < g_edge_n)
      {
         if(!TickSame(g_tmp[i], g_edge[skipped]))
         {
            c_boundary_mismatch++;
            LogRow("BOUNDARY_MISMATCH", "registro da fronteira difere do ja consumido (historico revisado?); o restante e tratado como novo", 0, 0.0, (double)skipped, 0.0);
            break;
         }
         skipped++; i++; c_dup_boundary++;
      }
      int newn = 0;
      for(; i < n; i++) { IngestOne(g_tmp[i]); newn++; }
      total += newn;
      if(newn > g_max_batch) g_max_batch = newn;
      if(n >= (int)want) g_last_batch_full = true;
      else { g_last_batch_full = false; break; }
   }
   g_ingest_us_last = (double)(GetMicrosecondCount() - us0);
   return total;
}

void Warmup()
{
   MqlTick lt;
   long now_msc = (SymbolInfoTick(_Symbol, lt) && lt.time_msc > 0) ? (long)lt.time_msc : (long)TimeCurrent() * 1000;
   long from = now_msc - (long)MathMax(InpWarmupMs, InpSlowWindowMs);
   g_warm_done = false;
   ResetLastError();
   int n = CopyTicksRange(_Symbol, g_tmp, COPY_TICKS_ALL, (ulong)from, 0);
   if(n > 0)
   {
      for(int i = 0; i < n; i++) IngestOne(g_tmp[i]);
      c_warm = n;
   }
   else
   {
      g_cur_msc = now_msc; g_cur_set = true; g_edge_n = 0;
   }
   g_warm_done = true;
   LogRow("WARMUP", "ticks de aquecimento=" + (string)n + " de " + (string)(now_msc - from) + " ms; nenhum e negociado; cursor=" + (string)g_cur_msc + " erro=" + (string)GetLastError(),
          0, 0.0, (double)n, 0.0);
}

string DataBlockReason()
{
   if(!g_warm_done) return "DATA_NOT_READY: aquecimento";
   if(!g_connected) return "DATA_NOT_READY: terminal desconectado";
   if(!g_have_last) return "DATA_NOT_READY: sem ticks";
   if(InpUseTickCatchup && g_last_batch_full) return "DATA_NOT_READY: backlog de ticks";
   if(InpUseTickCatchup && g_last_err != 0 && WallMs() - g_err_wall_ms < (ulong)MathMax(1000, InpDataGapBlockMs)) return "DATA_NOT_READY: erro CopyTicks " + (string)g_last_err;
   if(g_lag_ms > InpMaxSignalAgeMs) return "DATA_NOT_READY: feed atrasado " + (string)g_lag_ms + " ms";
   if(!g_buf_complete) return "BUFFER_INCOMPLETE: cobertura " + (string)g_coverage_ms + " ms";
   if((long)g_last_tick.time_msc < g_gap_block_until) return "DATA_GAP: aguardando janela lenta";
   if((long)g_last_tick.time_msc < g_reconnect_block_until) return "DATA_NOT_READY: reconstruindo apos reconexao";
   return "";
}

void UpdateHealth()
{
   MqlTick t;
   if(!MQLInfoInteger(MQL_TESTER) && SymbolInfoTick(_Symbol, t) && t.time_msc > 0 && g_have_last) g_latest_msc = MathMax((long)t.time_msc, (long)g_last_tick.time_msc);
   else g_latest_msc = g_have_last ? (long)g_last_tick.time_msc : 0;
   g_lag_ms = g_have_last ? g_latest_msc - (long)g_last_tick.time_msc : 0;
   if(g_lag_ms > c_max_backlog_ms) c_max_backlog_ms = g_lag_ms;
   if(g_count > 0) g_coverage_ms = (long)g_buf[g_head].time_msc - (long)g_buf[BIdx(g_count - 1)].time_msc; else g_coverage_ms = 0;
   bool was = g_buf_complete;
   g_buf_complete = (g_coverage_ms >= (long)((double)InpSlowWindowMs * InpMinBufferCoveragePercent / 100.0));
   if(was && !g_buf_complete && g_warm_done)
   {
      c_buf_incomplete++;
      LogRow("BUFFER_INCOMPLETE", "cobertura " + (string)g_coverage_ms + " ms < janela lenta " + (string)InpSlowWindowMs + " ms; sinais invalidados e entradas bloqueadas",
             0, 0.0, (double)g_coverage_ms, (double)g_cap);
   }
   // crescimento do buffer por atividade medida
   int req = (int)MathMin((double)InpBufferMaxCapacity, MathMax(1024.0, RequiredCapacity()));
   if(req > g_cap)
   {
      BufResize(req); c_buf_grow++;
      LogRow("BUFFER_GROW", "capacidade " + (string)g_cap + " (tps medido max " + Number(g_tps_obs_max, 0) + ")", 0, 0.0, (double)g_cap, g_tps_obs_max);
   }
   if(RequiredCapacity() > (double)InpBufferMaxCapacity && !g_buf_limit_warned)
   {
      g_buf_limit_warned = true;
      LogRow("BUFFER_LIMIT_CRITICAL", "capacidade necessaria " + Number(RequiredCapacity(), 0) + " excede o teto " + (string)InpBufferMaxCapacity + "; entradas ficam bloqueadas se a cobertura faltar", 0, 0.0, RequiredCapacity(), (double)InpBufferMaxCapacity);
   }
}

void CheckConnection()
{
   bool conn = MQLInfoInteger(MQL_TESTER) ? true : (bool)TerminalInfoInteger(TERMINAL_CONNECTED);
   if(!conn && g_connected) { g_connected = false; LogRow("DISCONNECTED", "terminal sem conexao: entradas bloqueadas"); }
   else if(conn && !g_connected)
   {
      g_connected = true;
      g_recon_flag = true;
      g_reconnect_block_until = (g_have_last ? (long)g_last_tick.time_msc : 0) + InpSlowWindowMs;
      LogRow("RECONNECTED", "reconstruindo o estado (ticks, ordens e posicoes) antes de liberar entradas");
   }
}

void IntegritySnapshot(const bool force = false)
{
   if(!InpEnableCSV) return;
   ulong now = GetTickCount64();
   if(!force && (InpDiagnosticEveryMs <= 0 || now - g_last_integrity_ms < (ulong)InpDiagnosticEveryMs)) return;
   g_last_integrity_ms = now;
   string sync = DataBlockReason();
   if(sync == "") sync = "OK";
   double age = (g_have_last && !MQLInfoInteger(MQL_TESTER)) ? (double)((long)TimeCurrent() * 1000 - (long)g_last_tick.time_msc) : 0.0;
   string r = TimeToString(TimeTradeServer(), TIME_DATE | TIME_SECONDS) + ";" + (string)(g_have_last ? (long)g_last_tick.time_msc : 0) + ";" +
              (string)(c_proc + c_invalid + c_ooo) + ";" + (string)c_recovered + ";" + (string)c_proc + ";" + (string)c_dup_boundary + ";" + (string)c_same_ms + ";" + (string)c_boundary_mismatch + ";" +
              (string)c_invalid + ";" + (string)c_ooo + ";" + (string)c_copy_calls + ";" + (string)c_copy_err + ";" + (string)c_copy_zero + ";" + (string)g_last_err + ";" +
              (string)g_lag_ms + ";" + (g_last_batch_full ? "1" : "0") + ";" + (string)g_max_batch + ";" +
              (string)g_cap + ";" + (string)g_count + ";" + (string)g_peak_occ + ";" + (string)g_coverage_ms + ";" + (string)InpSlowWindowMs + ";" + (g_buf_complete ? "1" : "0") + ";" + (string)c_buf_grow + ";" + (string)c_buf_incomplete + ";" +
              Number(g_tps_obs_max, 0) + ";" + (string)c_quote_upd + ";" + (string)c_trade_upd + ";" + (string)c_rep_side + ";" + (string)c_inf_side + ";" +
              Number(g_sp_n > 0 ? g_sp_min : 0.0, 1) + ";" + Number(g_sp_n > 0 ? g_sp_sum / g_sp_n : 0.0, 2) + ";" + Number(SpreadPct(0.5), 1) + ";" + Number(SpreadPct(0.95), 1) + ";" + Number(g_sp_max, 1) + ";" +
              (string)c_f_bid + ";" + (string)c_f_ask + ";" + (string)c_f_last + ";" + (string)c_f_vol + ";" + (string)c_f_buy + ";" + (string)c_f_sell + ";" +
              (string)c_max_gap_ms + ";" + (string)c_gaps + ";" + Esc(sync) + ";" + Number(age, 0) + ";" + (string)g_lag_ms + ";" + (string)c_snapshot + ";" + (string)c_warm + ";" + (string)c_stale + ";" + (string)(c_ev_lost + c_sig_lost);
   PushLine(g_buf_int, g_n_int, r, 5000);
}

//------------------------------- Risco diario e sessao -------------
bool IsTradePermitted(string &reason)
{
   reason = "";
   if(!TerminalInfoInteger(TERMINAL_CONNECTED)) { reason = "terminal desconectado"; return false; }
   if(!TerminalInfoInteger(TERMINAL_TRADE_ALLOWED)) { reason = "Algo Trading do terminal desligado"; return false; }
   if(!MQLInfoInteger(MQL_TRADE_ALLOWED)) { reason = "trading do EA desabilitado"; return false; }
   if(!AccountInfoInteger(ACCOUNT_TRADE_ALLOWED) || !AccountInfoInteger(ACCOUNT_TRADE_EXPERT)) { reason = "conta nao permite Expert Advisors"; return false; }
   if(SymbolInfoInteger(_Symbol, SYMBOL_TRADE_MODE) != SYMBOL_TRADE_MODE_FULL) { reason = "simbolo nao esta em modo FULL"; return false; }
   return true;
}

bool SessionAllowed()
{
   if(!InpUseSessionFilter) return true;
   MqlDateTime dt;
   TimeToStruct(TimeTradeServer(), dt);
   int now_min = dt.hour * 60 + dt.min, s = InpSessionStartHour * 60 + InpSessionStartMinute, e = InpSessionEndHour * 60 + InpSessionEndMinute;
   if(s < e) return (now_min >= s && now_min < e);
   return (now_min >= s || now_min < e);
}

bool EndOfDayReached()
{
   if(!InpForceEndOfDayClose) return false;
   MqlDateTime dt;
   TimeToStruct(TimeTradeServer(), dt);
   return (dt.hour * 60 + dt.min >= InpEodHour * 60 + InpEodMinute);
}

void RefreshDailyPnl(const bool force = false)
{
   ulong nw = WallMs();
   if(!force && nw - g_last_daily_wall < (ulong)(g_pos.active ? 1000 : 5000)) return;
   g_last_daily_wall = nw;
   datetime now = TimeTradeServer();
   if(now <= 0) now = TimeCurrent();
   MqlDateTime dt;
   TimeToStruct(now, dt);
   int key = dt.year * 10000 + dt.mon * 100 + dt.day;
   if(key != g_day_key)
   {
      g_day_key = key;
      dt.hour = 0; dt.min = 0; dt.sec = 0;
      g_day_start = StructToTime(dt);
      g_daily_loss_locked = false; g_daily_profit_locked = false;
      g_entries_this_minute = 0; g_entry_minute_bucket = 0;
      LogRow("NEW_SERVER_DAY", "Reinicializando controles diarios");
   }
   g_daily_closed = 0.0; g_daily_trades = 0; g_daily_wins = 0;
   if(HistorySelect(g_day_start, now + 1))
   {
      int deals = HistoryDealsTotal();
      for(int i = 0; i < deals; i++)
      {
         ulong d = HistoryDealGetTicket(i);
         if(d == 0) continue;
         if(HistoryDealGetString(d, DEAL_SYMBOL) != _Symbol) continue;
         if((ulong)HistoryDealGetInteger(d, DEAL_MAGIC) != InpMagicNumber) continue;
         double dn = HistoryDealGetDouble(d, DEAL_PROFIT) + HistoryDealGetDouble(d, DEAL_COMMISSION) + HistoryDealGetDouble(d, DEAL_SWAP) + HistoryDealGetDouble(d, DEAL_FEE);
         g_daily_closed += dn;
         long de = HistoryDealGetInteger(d, DEAL_ENTRY);
         if(de == DEAL_ENTRY_OUT || de == DEAL_ENTRY_INOUT) { g_daily_trades++; if(dn > 0.0) g_daily_wins++; }
      }
   }
   g_daily_floating = 0.0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong t = PositionGetTicket(i);
      if(t == 0 || !PositionSelectByTicket(t)) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol || (ulong)PositionGetInteger(POSITION_MAGIC) != InpMagicNumber) continue;
      g_daily_floating += PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP);
   }
   g_daily_net = g_daily_closed + (InpIncludeFloatingInDaily ? g_daily_floating : 0.0);
   if(InpUseDailyLossLimit && InpDailyLossLimitMoney > 0.0 && g_daily_net <= -InpDailyLossLimitMoney)
   { if(!g_daily_loss_locked) LogRow("DAILY_LOSS_LOCK", "P/L diario atingiu limite: " + Number(g_daily_net)); g_daily_loss_locked = true; }
   if(InpDailyProfitLimitMoney > 0.0 && g_daily_net >= InpDailyProfitLimitMoney)
   { if(!g_daily_profit_locked) LogRow("DAILY_PROFIT_LOCK", "Meta diaria atingida: " + Number(g_daily_net)); g_daily_profit_locked = true; }
}

bool HasForeignPositionOnSymbol()
{
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong t = PositionGetTicket(i);
      if(t == 0 || !PositionSelectByTicket(t)) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if((ulong)PositionGetInteger(POSITION_MAGIC) != InpMagicNumber) return true;
   }
   return false;
}

int OwnPositions(ulong &first)
{
   first = 0;
   int n = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong t = PositionGetTicket(i);
      if(t == 0 || !PositionSelectByTicket(t)) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol || (ulong)PositionGetInteger(POSITION_MAGIC) != InpMagicNumber) continue;
      n++;
      if(first == 0) first = t;
   }
   return n;
}

int OwnOrders(ulong &first)
{
   first = 0;
   int n = 0;
   for(int i = OrdersTotal() - 1; i >= 0; i--)
   {
      ulong t = OrderGetTicket(i);
      if(t == 0) continue;
      if(OrderGetString(ORDER_SYMBOL) != _Symbol || (ulong)OrderGetInteger(ORDER_MAGIC) != InpMagicNumber) continue;
      n++;
      if(first == 0) first = t;
   }
   return n;
}

bool MarginAvailable(const int direction, const double volume, string &reason)
{
   reason = "";
   double margin = 0.0;
   ENUM_ORDER_TYPE type = (direction > 0) ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
   double price = (direction > 0) ? g_last_tick.ask : g_last_tick.bid;
   ResetLastError();
   if(!OrderCalcMargin(type, _Symbol, volume, price, margin))
   { reason = "OrderCalcMargin falhou; entrada bloqueada, erro=" + (string)GetLastError(); return false; }
   double free_margin = AccountInfoDouble(ACCOUNT_MARGIN_FREE);
   if(margin > free_margin * 0.95) { reason = "margem livre insuficiente; requerida=" + Number(margin) + " livre=" + Number(free_margin); return false; }
   return true;
}

double EffectiveStopPoints(const double volume)
{
   double best = 0.0;
   if(InpStopType == VP_STOP_POINTS && InpStopPoints > 0.0) best = InpStopPoints;
   if(InpStopType == VP_STOP_MONEY && InpStopMoney > 0.0 && volume > 0.0 && g_mpp > 0.0)
   {
      double pts = InpStopMoney / (g_mpp * volume);
      if(best <= 0.0 || pts < best) best = pts;
   }
   return best;
}

void BuildServerStops(const int direction, double &sl, double &tp, const double volume)
{
   sl = 0.0; tp = 0.0;
   if(InpVirtualStops) return;
   double min_stop = (double)SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL) * _Point;
   double freeze = (double)SymbolInfoInteger(_Symbol, SYMBOL_TRADE_FREEZE_LEVEL) * _Point;
   double min_distance = MathMax(min_stop, freeze) + TickSizePrice();
   double stop_pts = EffectiveStopPoints(volume);
   double hard_distance = MathMax(stop_pts * g_point_unit, min_distance);
   double tp_distance = (InpUseTakeProfit && InpTakeProfitPoints > 0.0) ? MathMax(InpTakeProfitPoints * g_point_unit, min_distance) : 0.0;
   if(direction > 0)
   {
      if(stop_pts > 0.0) sl = NormalizePriceToTick(MathMin(g_last_tick.ask - hard_distance, g_last_tick.bid - min_distance));
      if(tp_distance > 0.0) tp = NormalizePriceToTick(MathMax(g_last_tick.ask + tp_distance, g_last_tick.bid + min_distance));
   }
   else
   {
      if(stop_pts > 0.0) sl = NormalizePriceToTick(MathMax(g_last_tick.bid + hard_distance, g_last_tick.ask + min_distance));
      if(tp_distance > 0.0) tp = NormalizePriceToTick(MathMin(g_last_tick.bid - tp_distance, g_last_tick.ask - min_distance));
   }
}

//------------------------------- Posicao: MFE/MAE por tick ---------
string StateKey(const string what, const ulong ticket) { return "VP109_" + _Symbol + "_" + (string)InpMagicNumber + "_" + what + "_" + (string)ticket; }
void StateSave(const string what, const ulong ticket, const double v) { if(InpPersistState && !MQLInfoInteger(MQL_TESTER)) GlobalVariableSet(StateKey(what, ticket), v); }
bool StateLoad(const string what, const ulong ticket, double &v)
{
   if(!InpPersistState || MQLInfoInteger(MQL_TESTER)) return false;
   if(!GlobalVariableCheck(StateKey(what, ticket))) return false;
   v = GlobalVariableGet(StateKey(what, ticket));
   return true;
}
void StateClear(const ulong ticket)
{
   if(!InpPersistState || MQLInfoInteger(MQL_TESTER)) return;
   string names[] = {"MFE", "MAE", "PEAKMSC", "LASTEXP"};
   for(int i = 0; i < ArraySize(names); i++) GlobalVariableDel(StateKey(names[i], ticket));
}

void PositionTrackTick(const MqlTick &tk)
{
   if(!g_pos.active || g_pos.volume <= 0.0) return;
   double exit_price = (g_pos.dir > 0) ? tk.bid : tk.ask;
   double gross = g_pos.dir * (exit_price - g_pos.entry_price) / g_point_unit;
   long t = (long)tk.time_msc;
   if(gross > g_pos.peak_pts)
   {
      g_pos.peak_pts = gross; g_pos.peak_msc = t; g_pos.last_exp_msc = t;
      g_pos.mfe_money_gross = MoneyOfPts(gross, g_pos.volume);
      g_pos.mfe_money_net = NetMoneyEst(gross, g_pos.volume);
      StateSave("MFE", g_pos.ticket, g_pos.peak_pts); StateSave("PEAKMSC", g_pos.ticket, (double)t); StateSave("LASTEXP", g_pos.ticket, (double)t);
   }
   if(gross < g_pos.mae_pts)
   {
      g_pos.mae_pts = gross; g_pos.mae_money = MoneyOfPts(gross, g_pos.volume);
      StateSave("MAE", g_pos.ticket, g_pos.mae_pts);
   }
   double gb = g_pos.peak_pts - gross;
   if(gb > g_pos.max_giveback_pts) g_pos.max_giveback_pts = gb;
}

//------------------------------- Execucao: entrada ------------------
void EpOnExecState()
{
   int f = (int)InpSignalMode;
   if(InpOperationMode != VP_MODE_TRADE_ONE_EXPERIMENT || f == 0) return;
   if(g_ex == EX_ENTRY_SENT || g_ex == EX_ENTRY_PLACED || g_ex == EX_ENTRY_PARTIAL) EpSet(f, EP_ENTRY_PENDING, "ordem enviada");
   else if(g_ex == EX_OPEN) EpSet(f, EP_IN_POSITION, "posicao confirmada");
   else if(g_ex == EX_EXIT_SENT || g_ex == EX_EXIT_PARTIAL) EpSet(f, EP_EXIT_PENDING, "fechamento solicitado");
   else if(g_ex == EX_FLAT && (g_ep[f].state == EP_ENTRY_PENDING || g_ep[f].state == EP_IN_POSITION || g_ep[f].state == EP_EXIT_PENDING))
      EpEnd(f, "posicao encerrada; novo episodio exige novo impulso");
}

void SetEx(const VP_EX_STATE s, const string why)
{
   if(g_ex == s) return;
   LogRow("EXEC_STATE", EnumToString(g_ex) + "->" + EnumToString(s) + " | " + why);
   g_ex = s;
   EpOnExecState();
}

void CancelOwnOrders(const string why)
{
   for(int i = OrdersTotal() - 1; i >= 0; i--)
   {
      ulong t = OrderGetTicket(i);
      if(t == 0) continue;
      if(OrderGetString(ORDER_SYMBOL) != _Symbol || (ulong)OrderGetInteger(ORDER_MAGIC) != InpMagicNumber) continue;
      bool ok = g_trade.OrderDelete(t);
      LogRow(ok ? "ORDER_CANCEL_SENT" : "ORDER_CANCEL_FAILED", "ticket=" + (string)t + " " + why + " retcode=" + (string)g_trade.ResultRetcode());
   }
}

void PosInitFromOpen(const ulong ticket, const string src)
{
   if(!PositionSelectByTicket(ticket)) return;
   g_pos.active = true;
   g_pos.ticket = ticket;
   g_pos.pos_id = (ulong)PositionGetInteger(POSITION_IDENTIFIER);
   g_pos.dir = (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY) ? 1 : -1;
   g_pos.volume = PositionGetDouble(POSITION_VOLUME);
   g_pos.entry_price = PositionGetDouble(POSITION_PRICE_OPEN);
   g_pos.open_msc = PositionGetInteger(POSITION_TIME_MSC);
   double exit_p = g_have_last ? ((g_pos.dir > 0) ? g_last_tick.bid : g_last_tick.ask) : g_pos.entry_price;
   double cur = g_pos.dir * (exit_p - g_pos.entry_price) / g_point_unit;
   g_pos.peak_pts = MathMax(0.0, cur); g_pos.mae_pts = MathMin(0.0, cur);
   g_pos.peak_msc = MktMs(); g_pos.last_exp_msc = MktMs(); g_pos.max_giveback_pts = 0.0; g_pos.peak_fast_speed = 0.0; g_pos.opp_logged = false;
   double v;
   if(StateLoad("MFE", ticket, v)) g_pos.peak_pts = MathMax(g_pos.peak_pts, v);
   if(StateLoad("MAE", ticket, v)) g_pos.mae_pts = MathMin(g_pos.mae_pts, v);
   if(StateLoad("PEAKMSC", ticket, v)) g_pos.peak_msc = (long)v;
   if(StateLoad("LASTEXP", ticket, v)) g_pos.last_exp_msc = (long)v;
   g_pos.mfe_money_gross = MoneyOfPts(g_pos.peak_pts, g_pos.volume);
   g_pos.mfe_money_net = NetMoneyEst(g_pos.peak_pts, g_pos.volume);
   g_pos.mae_money = MoneyOfPts(g_pos.mae_pts, g_pos.volume);
   g_pos.fill_us = GetMicrosecondCount();
   if(src == "ENTRADA") g_pos.entry_slip_pts = (g_req_ref > 0.0) ? g_pos.dir * (g_pos.entry_price - g_req_ref) / g_point_unit : 0.0;
   else { g_pos.entry_slip_pts = 0.0; g_pos.family = -1; g_pos.sig_id = 0; g_pos.entry_reason = "POSICAO_ADOTADA"; g_pos.ref_price = 0.0; g_pos.entry_spread = 0.0; g_pos.req_volume = g_pos.volume; }
   LogRow(src == "ENTRADA" ? "POSITION_OPEN" : "POSITION_DISCOVERED", src + " ticket=" + (string)ticket + " vol=" + Number(g_pos.volume, 0) + " preco=" + Number(g_pos.entry_price, _Digits) +
          " slip_pts=" + Number(g_pos.entry_slip_pts, 1) + (InpStopType == VP_STOP_OFF ? " | SEM STOP: posicao perdedora pode ficar aberta ate fechamento manual ou de sessao" : ""),
          g_pos.dir, 0.0, g_pos.volume, g_pos.entry_price);
}

string EntryBlockReason(const int family)
{
   string r;
   if(InpOperationMode != VP_MODE_TRADE_ONE_EXPERIMENT) return "modo sem ordens";
   if(g_crit_lock) return "TRAVA CRITICA: posicao duplicada/fechamento sem resolucao";
   if(g_exit_critical) return "fechamento sem resolucao: entradas bloqueadas";
   if(g_ex != EX_FLAT) return "execucao em andamento: " + EnumToString(g_ex);
   if(!IsTradePermitted(r)) return r;
   if(!SessionAllowed()) return "fora da sessao permitida (hora servidor)";
   if(EndOfDayReached()) return "horario de fechamento atingido";
   if(g_daily_loss_locked) return "bloqueio de perda diaria";
   if(g_daily_profit_locked) return "bloqueio de meta diaria";
   if(g_paused || g_ui.Paused()) return "EA pausado pelo painel";
   double sp = (g_last_tick.ask - g_last_tick.bid) / g_point_unit;
   if(InpUseSpreadFilter && sp > InpMaxSpreadPoints) return "spread acima do limite";
   if(HasForeignPositionOnSymbol()) return "existe posicao de outro magic/operador neste simbolo";
   ulong o; ulong p;
   if(OwnOrders(o) > 0) return "existe ordem propria ainda ativa/aguardando execucao";
   if(OwnPositions(p) > 0) return "ja existe posicao propria aberta";
   long now = (long)g_last_tick.time_msc;
   if(now < g_reject_until_msc) return "pausa apos ordem recusada";
   if(g_last_entry_msc > 0 && now - g_last_entry_msc < (long)MathMax(InpCooldownMs, InpMinEntryGapMs)) return "cooldown entre entradas";
   datetime server_now = TimeTradeServer();
   datetime bucket = (datetime)((long)server_now / 60 * 60);
   if(bucket != g_entry_minute_bucket) { g_entry_minute_bucket = bucket; g_entries_this_minute = 0; }
   if(InpMaxEntriesPerMinute > 0 && g_entries_this_minute >= InpMaxEntriesPerMinute) return "limite de entradas por minuto";
   if(family == 0)
   {
      if(g_fast.efficiency < InpMinFastEfficiency || DirectionAgreement(g_fast, g_signal_direction) < InpMinDirectionalConsistency) return "qualidade da trajetoria insuficiente";
      if(g_mid.efficiency < InpMinMidRegimeEfficiency || g_slow.efficiency < InpMinSlowRegimeEfficiency) return "regime sem eficiencia minima";
   }
   return "";
}

bool SendEntry(const int family, const SSignal &s)
{
   double volume = NormalizeTradeVolume(InpLots);
   if(volume <= 0.0) { LogRow("ENTRY_BLOCK", "Volume solicitado fora dos limites/step do simbolo", s.dir); return false; }
   string mr;
   if(!MarginAvailable(s.dir, volume, mr)) { LogRow("ENTRY_BLOCK", mr, s.dir, s.score); return false; }
   double sl = 0.0, tp = 0.0;
   BuildServerStops(s.dir, sl, tp, volume);
   g_req_dir = s.dir; g_req_family = family; g_req_sig_id = s.id; g_req_sig_msc = s.ts_msc; g_req_vol = volume;
   g_req_ref = (s.dir > 0) ? g_last_tick.ask : g_last_tick.bid;
   g_req_spread = (g_last_tick.ask - g_last_tick.bid) / g_point_unit;
   g_req_wall = WallMs(); g_req_us = GetMicrosecondCount();
   g_last_entry_msc = (long)g_last_tick.time_msc;
   g_entries_this_minute++;
   SetEx(EX_ENTRY_SENT, FamShort(family) + " sinal " + (string)s.id + " " + DirName(s.dir));
   string cmt = "VP109 " + FamShort(family) + (s.dir > 0 ? " BUY" : " SELL");
   bool sent = (s.dir > 0) ? g_trade.Buy(volume, _Symbol, 0.0, sl, tp, cmt) : g_trade.Sell(volume, _Symbol, 0.0, sl, tp, cmt);
   ulong lat = GetMicrosecondCount() - g_req_us;
   uint rc = g_trade.ResultRetcode();
   ulong deal = g_trade.ResultDeal(), order = g_trade.ResultOrder();
   LogRow("ENTRY_REQUEST_RESULT", "sent=" + (string)sent + " retcode=" + (string)rc + " " + g_trade.ResultRetcodeDescription() + " deal=" + (string)deal + " ordem=" + (string)order +
          " lat_us=" + (string)lat + " ref=" + Number(g_req_ref, _Digits) + " spread=" + Number(g_req_spread, 1) + " vol=" + Number(volume, 0) + " fill_price=" + Number(g_trade.ResultPrice(), _Digits),
          s.dir, s.score, g_trade.ResultPrice(), g_trade.ResultVolume());
   g_pos.send_us = g_req_us;
   g_pos.send_msc = (long)g_last_tick.time_msc;
   if(sent && rc == TRADE_RETCODE_PLACED && order > 0)
   {
      g_pending_order = order;
      SetEx(EX_ENTRY_PLACED, "ordem apenas colocada; aguardando fill");
      return true;
   }
   if(sent && (rc == TRADE_RETCODE_DONE || rc == TRADE_RETCODE_DONE_PARTIAL))
   {
      g_pending_order = (order > 0 && OrderSelect(order)) ? order : 0;
      return true;      // a reconciliacao confirma posicao/volume antes de ir a OPEN
   }
   // recusada/ambigua
   g_reject_until_msc = (long)g_last_tick.time_msc + InpCooldownMs;
   SetEx(EX_FLAT, "entrada nao confirmada retcode=" + (string)rc);
   return false;
}

//------------------------------- Saidas -----------------------------
void FinalizeTrade(const string reason_default);

bool RequestClose(const string reason, const bool force)
{
   ulong tk = 0;
   if(OwnPositions(tk) <= 0) return false;
   ulong nw = WallMs();
   long backoff = (long)MathMax(100, InpCloseRetryMs) * (long)MathMin(8.0, MathPow(2.0, (double)MathMin(g_close_fails, 3)));
   if(!force && g_close_last_wall > 0 && (long)(nw - g_close_last_wall) < backoff) return false;
   g_close_last_wall = nw;
   if(g_exit_reason == "")
   {
      int cut = StringFind(reason, " |");
      g_exit_reason = (cut > 0) ? StringSubstr(reason, 0, cut) : reason;
   }
   if(g_close_first_wall == 0) g_close_first_wall = nw;
   double vol_before = 0.0;
   if(PositionSelectByTicket(tk)) vol_before = PositionGetDouble(POSITION_VOLUME);
   bool sent = g_trade.PositionClose(tk, (ulong)MathMax(0, InpDeviationPoints));
   uint rc = g_trade.ResultRetcode();
   bool done = (sent && (rc == TRADE_RETCODE_DONE || rc == TRADE_RETCODE_DONE_PARTIAL));
   if(g_ex == EX_OPEN || g_ex == EX_FLAT) SetEx(EX_EXIT_SENT, reason);
   if(done)
   {
      LogRow("EXIT_SENT", reason + " | retcode=" + (string)rc + " preco=" + Number(g_trade.ResultPrice(), _Digits) + " vol=" + Number(g_trade.ResultVolume(), 0), g_pos.dir, 0.0, g_trade.ResultPrice(), g_trade.ResultVolume());
      ulong t2;
      if(OwnPositions(t2) <= 0) { FinalizeTrade(reason); return true; }
      double vol_after = 0.0;
      if(PositionSelectByTicket(t2)) vol_after = PositionGetDouble(POSITION_VOLUME);
      if(vol_after < vol_before - 1e-9) { g_pos.volume = vol_after; SetEx(EX_EXIT_PARTIAL, "fechamento parcial: restam " + Number(vol_after, 0) + "; nova entrada bloqueada"); }
      return true;
   }
   g_close_fails++;
   LogRow("EXIT_FAILED", reason + " | tentativa=" + (string)g_close_fails + " retcode=" + (string)rc + " | " + g_trade.ResultRetcodeDescription());
   if(g_close_fails >= InpMaxCloseRetries && !g_exit_critical)
   {
      g_exit_critical = true;
      LogRow("CLOSE_TIMEOUT_CRITICAL", "fechamento sem resolucao apos " + (string)g_close_fails + " tentativas; entradas bloqueadas; continua tentando", g_pos.dir);
   }
   return false;
}

string EvaluateExit(const double opposite_score, const double cur_pts, const long hold_ms)
{
   double vol = g_pos.volume;
   double net_money = NetMoneyEst(cur_pts, vol);
   double net_pts = (g_mpp > 0.0 && vol > 0.0) ? net_money / (g_mpp * vol) : cur_pts;
   double stop_eff = EffectiveStopPoints(vol);
   if(g_daily_loss_locked) return "LIMITE_PERDA_DIARIA";
   if(g_daily_profit_locked) return "META_DIARIA";
   if(EndOfDayReached()) return "FIM_DIA";
   if(InpVirtualStops && stop_eff > 0.0 && cur_pts <= -stop_eff) return "STOP_VIRTUAL";
   if(InpUseTakeProfit && InpVirtualStops && InpTakeProfitPoints > 0.0 && cur_pts >= InpTakeProfitPoints) return "TP_VIRTUAL";
   // tempo SO no lucro
   if(InpUseTimeExit && hold_ms >= (long)InpTimeExitSeconds * 1000 && cur_pts >= InpTimeExitMinPoints && net_money >= InpTimeExitMinNetMoney) return "TEMPO_LUCRO";
   // trailing legado v1.08
   bool armed = (InpTrailArmPoints > 0.0 && g_pos.peak_pts >= InpTrailArmPoints) || (InpTrailArmNetMoney > 0.0 && g_pos.mfe_money_net >= InpTrailArmNetMoney);
   if(InpUseTrailing && InpTrailArmPoints > 0.0 && g_pos.peak_pts >= InpTrailArmPoints)
   {
      double pb = g_pos.peak_pts - cur_pts, req = InpTrailDistancePoints;
      if(InpTrailPeakPercent > 0.0) req = MathMax(req, g_pos.peak_pts * InpTrailPeakPercent / 100.0);
      if(pb >= req) return "TRAILING_PICO";
   }
   // retencao do MFE liquido (novo)
   if(InpUseRetentionExit && armed)
   {
      double floor_net = MathMax(InpMinNetProfitToClose, g_pos.mfe_money_net * InpProfitRetentionPercent / 100.0);
      if(net_money <= floor_net) return "RETENCAO_MFE";
      if(InpMaxGivebackPoints > 0.0 && (g_pos.peak_pts - cur_pts) >= InpMaxGivebackPoints) return "DEVOLUCAO_MAX_PTS";
      if(InpMaxGivebackMoney > 0.0 && (MoneyOfPts(g_pos.peak_pts, vol) - MoneyOfPts(cur_pts, vol)) >= InpMaxGivebackMoney) return "DEVOLUCAO_MAX_MONEY";
   }
   // estagnacao: sem novo pico + perda de forca; so no lucro liquido
   if(InpUseStagnationExit && g_pos.peak_pts > 0.0 && (long)g_last_tick.time_msc - g_pos.last_exp_msc >= InpStagnationMs && net_money >= InpMinNetProfitToClose && net_money > 0.0)
   {
      double cur_speed = (g_fast.span_ms > 0) ? g_pos.dir * g_fast.net_points / (double)g_fast.span_ms * 1000.0 : 0.0;
      bool weak = false;
      if(InpStagMinRetracePoints > 0.0 && (g_pos.peak_pts - cur_pts) >= InpStagMinRetracePoints) weak = true;
      if(InpStagContraRatio > 0.0 && (1.0 - DirectionAgreement(g_fast, g_pos.dir)) >= InpStagContraRatio) weak = true;
      if(InpStagSpeedDropPercent > 0.0 && g_pos.peak_fast_speed > 0.0 && cur_speed <= g_pos.peak_fast_speed * (1.0 - InpStagSpeedDropPercent / 100.0)) weak = true;
      if(InpStagReportedContra > 0.0 && g_fast.rep_samples >= 3 && g_pos.dir * g_fast.trade_imb_reported <= -InpStagReportedContra) weak = true;
      if(weak) return "ESTAGNACAO_PERDA_FORCA";
   }
   // sinal oposto com piso liquido
   bool opp = (opposite_score >= InpOppositeExitScore && cur_pts >= InpOppositeExitMinPoints && net_money >= InpOppositeExitMinNetMoney);
   if(opp)
   {
      if(InpUseOppositeSignalExit) return "SINAL_OPOSTO_FORTE";
      if(!g_pos.opp_logged) { g_pos.opp_logged = true; LogRow("OPPOSITE_EXIT_WOULD_HAVE", "saida oposta teria ocorrido (desligada): score=" + Number(opposite_score, 1) + " pts=" + Number(cur_pts, 1) + " liquido_est=" + Number(net_money, 2), g_pos.dir); }
   }
   return "";
}

void ManageOpenPosition()
{
   ulong tk = 0;
   if(OwnPositions(tk) <= 0) return;
   if(!PositionSelectByTicket(tk)) return;
   if(!g_pos.active || g_pos.ticket != tk) PosInitFromOpen(tk, "ADOTADA");
   g_pos.volume = PositionGetDouble(POSITION_VOLUME);
   if(!g_have_last) return;
   double exit_p = (g_pos.dir > 0) ? g_last_tick.bid : g_last_tick.ask;
   double cur = g_pos.dir * (exit_p - g_pos.entry_price) / g_point_unit;
   long hold_ms = (long)g_last_tick.time_msc - g_pos.open_msc;
   double cur_speed = (g_fast.span_ms > 0) ? g_pos.dir * g_fast.net_points / (double)g_fast.span_ms * 1000.0 : 0.0;
   if(cur_speed > g_pos.peak_fast_speed) g_pos.peak_fast_speed = cur_speed;
   double opp = (g_pos.dir > 0) ? g_sell_score : g_buy_score;
   string reason = EvaluateExit(opp, cur, hold_ms);
   if(reason != "")
      RequestClose(reason + " | pts=" + Number(cur, 1) + " pico=" + Number(g_pos.peak_pts, 1) + " liq_est=" + Number(NetMoneyEst(cur, g_pos.volume), 2), false);
}

//------------------------------- Fechamento: conta e CSV ------------
void FinalizeTrade(const string reason_default)
{
   if(!g_pos.active) { g_ex = EX_FLAT; g_exit_reason = ""; g_close_fails = 0; g_close_first_wall = 0; g_close_last_wall = 0; g_exit_critical = false; return; }
   double gross = 0.0, comm = 0.0, fee = 0.0, swp = 0.0, exit_price = 0.0, exit_vol = 0.0, entry_vol = 0.0;
   long close_msc = 0;
   int n_in = 0, n_out = 0;
   long last_reason = -1;
   if(HistorySelectByPosition(g_pos.pos_id))
   {
      int n = HistoryDealsTotal();
      for(int i = 0; i < n; i++)
      {
         ulong d = HistoryDealGetTicket(i);
         if(d == 0) continue;
         gross += HistoryDealGetDouble(d, DEAL_PROFIT);
         comm += HistoryDealGetDouble(d, DEAL_COMMISSION);
         fee += HistoryDealGetDouble(d, DEAL_FEE);
         swp += HistoryDealGetDouble(d, DEAL_SWAP);
         long en = HistoryDealGetInteger(d, DEAL_ENTRY);
         if(en == DEAL_ENTRY_IN) { n_in++; entry_vol += HistoryDealGetDouble(d, DEAL_VOLUME); }
         if(en == DEAL_ENTRY_OUT || en == DEAL_ENTRY_INOUT || en == DEAL_ENTRY_OUT_BY)
         {
            n_out++;
            double dv = HistoryDealGetDouble(d, DEAL_VOLUME);
            exit_price = (exit_price * exit_vol + HistoryDealGetDouble(d, DEAL_PRICE) * dv) / MathMax(1e-9, exit_vol + dv);
            exit_vol += dv;
            close_msc = HistoryDealGetInteger(d, DEAL_TIME_MSC);
            last_reason = HistoryDealGetInteger(d, DEAL_REASON);
         }
      }
   }
   string reason = (g_exit_reason != "") ? g_exit_reason : reason_default;
   if(g_exit_reason == "" && last_reason == DEAL_REASON_SL) reason = "STOP_SERVIDOR";
   else if(g_exit_reason == "" && last_reason == DEAL_REASON_TP) reason = "TP_SERVIDOR";
   else if(g_exit_reason == "" && reason_default == "") reason = "EXTERNO";
   double vol = (entry_vol > 0.0) ? entry_vol : g_pos.volume;
   double net = gross + comm + fee + swp;
   double slip_exit = 0.0, slip_exit_fav = 0.0;
   // slippage de saida: o preco executavel que a decisao viu (bid/ask do tick) contra o preco dos deals
   if(g_have_last && exit_price > 0.0)
   {
      double dec = (g_pos.dir > 0) ? g_last_tick.bid : g_last_tick.ask;
      double s = -g_pos.dir * (exit_price - dec) / g_point_unit;       // + = pior
      if(s >= 0.0) slip_exit = s; else slip_exit_fav = -s;
   }
   double slip_est_money = MoneyOfPts(2.0 * InpSlippageEstPoints, vol);
   double cost_est = CostRT(vol) + slip_est_money;
   double cap = (g_pos.peak_pts > 0.0 && g_mpp > 0.0 && vol > 0.0) ? 100.0 * (net / (g_mpp * vol)) / g_pos.peak_pts : 0.0;
   string cs = CostKnown() ? "COST_KNOWN" : "COST_UNKNOWN";
   ulong now_us = GetMicrosecondCount();
   string r = (string)g_pos.pos_id + ";" + (string)g_pos.ticket + ";" + (string)n_in + ";" + (string)n_out + ";" + (g_pos.family >= 0 ? FamName(g_pos.family) : "ADOTADA") + ";" + (string)g_pos.sig_id + ";" +
              DirName(g_pos.dir) + ";" + Number(vol, 0) + ";" + Number(g_pos.ref_price, _Digits) + ";" + Number(g_pos.entry_price, _Digits) + ";" + Number(exit_price, _Digits) + ";" +
              TimeToString((datetime)(g_pos.sig_msc / 1000), TIME_DATE | TIME_SECONDS) + StringFormat(".%03d", (int)(g_pos.sig_msc % 1000)) + ";" +
              TimeToString((datetime)(g_pos.send_msc / 1000), TIME_DATE | TIME_SECONDS) + StringFormat(".%03d", (int)(g_pos.send_msc % 1000)) + ";" + TimeToString((datetime)(g_pos.open_msc / 1000), TIME_DATE | TIME_SECONDS) + StringFormat(".%03d", (int)(g_pos.open_msc % 1000)) + ";" +
              TimeToString((datetime)(close_msc / 1000), TIME_DATE | TIME_SECONDS) + StringFormat(".%03d", (int)(close_msc % 1000)) + ";" +
              (string)MathMax(0, g_pos.send_msc - g_pos.sig_msc) + ";" + (string)MathMax(0, g_pos.open_msc - g_pos.send_msc) + ";" + (string)MathMax(0, close_msc - g_pos.open_msc) + ";" +
              Number(g_pos.entry_spread, 1) + ";" + Number(g_pos.entry_slip_pts, 1) + ";" + Number(slip_exit, 1) + ";" + Number(slip_exit_fav, 1) + ";" +
              Number(g_pos.peak_pts, 1) + ";" + Number(g_pos.mae_pts, 1) + ";" + Number(g_pos.mfe_money_gross, 2) + ";" + Number(g_pos.mfe_money_net, 2) + ";" + Number(g_pos.mae_money, 2) + ";" +
              (string)MathMax(0, g_pos.peak_msc - g_pos.open_msc) + ";" + Number(g_pos.max_giveback_pts, 1) + ";" + Number(cap, 1) + ";" +
              Esc(reason) + ";" + Number(gross, 2) + ";" + Number(comm, 2) + ";" + Number(fee, 2) + ";" + Number(swp, 2) + ";" + Number(slip_est_money, 2) + ";" + Number(cost_est, 2) + ";" + Number(net, 2) + ";" + cs + ";" + Esc(g_pos.entry_reason);
   if(InpEnableCSV) PushLine(g_buf_tr, g_n_tr, r, 5000);
   LogRow("POSITION_CLOSED", reason + " | liquido=" + Number(net, 2) + " bruto=" + Number(gross, 2) + " comissao=" + Number(comm, 2) + " taxas=" + Number(fee, 2) + " MFE=" + Number(g_pos.peak_pts, 1) +
          " MAE=" + Number(g_pos.mae_pts, 1) + " dur_ms=" + (string)MathMax(0, close_msc - g_pos.open_msc) + " " + cs, g_pos.dir, 0.0, net, g_pos.peak_pts);
   StateClear(g_pos.ticket);
   ZeroMemory(g_pos);
   g_last_close_msc = (close_msc > 0) ? close_msc : MktMs();
   g_exit_reason = ""; g_close_fails = 0; g_close_first_wall = 0; g_close_last_wall = 0; g_exit_critical = false; g_pending_order = 0;
   SetEx(EX_FLAT, "posicao encerrada e conferida");
   RefreshDailyPnl(true);
}

//------------------------------- Reconciliacao ----------------------
void Reconcile()
{
   ulong pt = 0, ot = 0;
   int np = OwnPositions(pt), no = OwnOrders(ot);
   ulong nw = WallMs();
   if(np > 1 && !g_crit_lock)
   {
      g_crit_lock = true;
      LogRow("POSITION_DUPLICATE_CRITICAL", "mais de uma posicao propria no mesmo simbolo/magic (" + (string)np + "); entradas bloqueadas ate conferencia manual");
   }
   if(np <= 1 && g_crit_lock && np == 0 && no == 0) { g_crit_lock = false; LogRow("CRITICAL_LOCK_CLEARED", "conta limpa"); }
   switch(g_ex)
   {
      case EX_FLAT:
         if(np >= 1) { PosInitFromOpen(pt, "ADOTADA"); SetEx(EX_OPEN, "posicao encontrada apos reinicio/reconexao"); }
         else if(no > 0 && nw - g_cancel_wall > 1000) { g_cancel_wall = nw; LogRow("ORPHAN_ORDER", "ordem propria sem entrada em andamento; cancelando"); CancelOwnOrders("orfa"); }
         break;
      case EX_ENTRY_SENT:
      case EX_ENTRY_PLACED:
      case EX_ENTRY_PARTIAL:
         if(np >= 1)
         {
            if(!g_pos.active || g_pos.ticket != pt)
            {
               g_pos.family = g_req_family; g_pos.sig_id = g_req_sig_id; g_pos.sig_msc = g_req_sig_msc; g_pos.ref_price = g_req_ref; g_pos.entry_spread = g_req_spread; g_pos.req_volume = g_req_vol;
               g_pos.entry_reason = (g_req_family >= 0 && g_req_family < 3) ? g_sig[g_req_family].trig : "";
               ulong su = g_pos.send_us;
               long sm = g_pos.send_msc;
               PosInitFromOpen(pt, "ENTRADA");
               g_pos.send_us = su; g_pos.send_msc = sm;
               g_pos.family = g_req_family; g_pos.sig_id = g_req_sig_id; g_pos.sig_msc = g_req_sig_msc; g_pos.ref_price = g_req_ref; g_pos.entry_spread = g_req_spread; g_pos.req_volume = g_req_vol;
               g_pos.entry_reason = (g_req_family >= 0 && g_req_family < 3) ? g_sig[g_req_family].trig : "";
               CfMarkEntered(g_req_sig_id);
            }
            if(PositionSelectByTicket(pt) && PositionGetDouble(POSITION_VOLUME) < g_req_vol - 1e-9)
            {
               SetEx(EX_ENTRY_PARTIAL, "fill parcial " + Number(PositionGetDouble(POSITION_VOLUME), 0) + " de " + Number(g_req_vol, 0) + "; cancelando o saldo");
               if(no > 0) CancelOwnOrders("saldo do fill parcial");
               if(no > 0) break;
            }
            if(no > 0 && g_ex != EX_ENTRY_PARTIAL) CancelOwnOrders("saldo apos fill");
            SetEx(EX_OPEN, "posicao confirmada pela conta");
         }
         else if(g_ex == EX_ENTRY_PLACED && no > 0)
         {
            if(nw - g_req_wall >= (ulong)MathMax(250, InpPlacedOrderTimeoutMs) && nw - g_cancel_wall >= 500) { g_cancel_wall = nw; CancelOwnOrders("timeout da ordem colocada"); }
         }
         else if(nw - g_req_wall > (ulong)MathMax(500, InpExecutionTimeoutMs))
         {
            LogRow("ENTRY_TIMEOUT", "sem posicao apos " + (string)InpExecutionTimeoutMs + " ms; ordens ativas=" + (string)no);
            if(no > 0) CancelOwnOrders("timeout de entrada");
            if(no == 0) { g_reject_until_msc = MktMs() + InpCooldownMs; SetEx(EX_FLAT, "entrada sem resolucao; conta sem posicao e sem ordem"); }
         }
         break;
      case EX_OPEN:
         if(np == 0) FinalizeTrade("");
         break;
      case EX_EXIT_SENT:
      case EX_EXIT_PARTIAL:
         if(np == 0) FinalizeTrade("");
         break;
   }
}

//------------------------------- Entrada: decisao -------------------
void TryEntry()
{
   if(InpOperationMode != VP_MODE_TRADE_ONE_EXPERIMENT) return;
   int f = (int)InpSignalMode;
   if(!g_sig[f].valid) { if(g_ex == EX_FLAT) g_last_block = "sem sinal qualificado"; return; }
   // sinal vencido nunca e executado
   long age = g_latest_msc - g_sig[f].ts_msc;
   if(age > InpMaxSignalAgeMs)
   {
      if(g_stale_logged_id != g_sig[f].id) { g_stale_logged_id = g_sig[f].id; c_stale++; LogRow("STALE_SIGNAL", FamShort(f) + " sinal " + (string)g_sig[f].id + " com " + (string)age + " ms; nenhuma ordem enviada", g_sig[f].dir, g_sig[f].score, (double)age, 0.0); }
      g_sig[f].valid = false;
      return;
   }
   if(g_ex != EX_FLAT) return;
   string db = DataBlockReason();
   string br = (db != "") ? db : EntryBlockReason(f);
   if(br == "" && g_sig[f].dir > 0 && !InpAllowBuy) br = "compra desabilitada";
   if(br == "" && g_sig[f].dir < 0 && !InpAllowSell) br = "venda desabilitada";
   if(br != "")
   {
      if(br != g_last_block) { if(InpVerboseBlocks) LogRow("ENTRY_BLOCK", br, g_sig[f].dir, g_sig[f].score); g_last_block = br; }
      return;
   }
   g_last_block = "";
   SSignal s = g_sig[f];
   if(SendEntry(f, s)) g_sig[f].valid = (f == 0) ? g_sig[f].valid : false;
}

//------------------------------- Painel -----------------------------
void CloseAllOwn(const string why)
{
   g_exit_reason = why;
   ulong t = 0;
   if(OwnPositions(t) > 0) { g_close_fails = 0; RequestClose(why, true); }
   CancelOwnOrders(why);
   LogRow("CLOSE_ALL", why);
}

void PanelBuild()
{
   if(!InpShowPanel) return;
   if(MQLInfoInteger(MQL_TESTER) && !MQLInfoInteger(MQL_VISUAL_MODE)) return;   // sem visual o painel so custa tempo
   g_ui.SetExternalControl(true);
   g_ui.SetPosition(InpPanelX, InpPanelY);
   g_ui.Init("VANTAGE PULSE", "v" + VP_VERSION, (long)InpMagicNumber, (long)InpMagicNumber, InpDeviationPoints);
   g_panel_built = true;
}

void PanelRefresh(const bool force = false)
{
   if(!InpShowPanel || !g_panel_built) return;
   ulong now = GetTickCount64();
   if(!force && now - g_last_panel_ms < 250) return;
   g_last_panel_ms = now;
   bool has_pos = g_pos.active;
   string db = DataBlockReason();
   string st = "DIAGNOSTICO";
   color stc = LZM1_MUTED;
   string why = db != "" ? db : "aguardando sinal";
   if(InpOperationMode == VP_MODE_SHADOW_SIGNALS) { st = "SOMBRA"; stc = LZM1_GOLD; }
   else if(InpOperationMode == VP_MODE_TRADE_ONE_EXPERIMENT) { st = "OPERANDO"; stc = LZM1_PROFIT; }
   if(g_crit_lock) { st = "TRAVA CRITICA"; stc = LZM1_LOSS; why = "posicao duplicada: conferir manualmente"; }
   else if(g_exit_critical) { st = "FECHAMENTO"; stc = LZM1_LOSS; why = "fechamento sem resolucao; tentando de novo"; }
   else if(g_ex == EX_EXIT_SENT || g_ex == EX_EXIT_PARTIAL) { st = "FECHANDO"; stc = LZM1_WARN; why = g_exit_reason; }
   else if(g_ex == EX_ENTRY_SENT || g_ex == EX_ENTRY_PLACED || g_ex == EX_ENTRY_PARTIAL) { st = "ENTRANDO"; stc = LZM1_WARN; why = "ordem enviada, conferindo a conta"; }
   else if(has_pos) { st = "EM OPERACAO"; stc = C'125,145,255'; why = g_pos.entry_reason; }
   else if(g_paused) { st = "PAUSADO"; stc = LZM1_WARN; why = "entradas suspensas pelo usuario"; }
   else if(g_daily_loss_locked) { st = "BLOQUEADO"; stc = LZM1_LOSS; why = "limite de perda diaria"; }
   else if(g_daily_profit_locked) { st = "META ATINGIDA"; stc = LZM1_GOLD; }
   else if(db != "") { st = "SEM DADOS"; stc = LZM1_WARN; }
   else if(!SessionAllowed() && InpOperationMode == VP_MODE_TRADE_ONE_EXPERIMENT) { st = "FORA DA SESSAO"; stc = LZM1_MUTED; why = "fora do horario"; }
   else if(g_last_block != "") why = g_last_block;
   g_ui.SetPaused(g_paused);
   g_ui.SetState(st, stc, Clip(why, 70));

   g_ui.BeginModule("VANTAGE PULSE VP109");
   g_ui.Row("Modo / familia", Clip(StringSubstr(EnumToString(InpOperationMode), 8), 14) + " / " + FamShort((int)InpSignalMode), LZM1_TEXT);
   if(has_pos)
   {
      double ex = (g_pos.dir > 0) ? g_last_tick.bid : g_last_tick.ask;
      double cur = g_pos.dir * (ex - g_pos.entry_price) / g_point_unit;
      g_ui.Row("Posicao", (g_pos.dir > 0 ? "COMPRA " : "VENDA ") + Number(g_pos.volume, 0) + " | " + Number(cur, 0) + " pts | liq " + Number(NetMoneyEst(cur, g_pos.volume), 0), cur >= 0.0 ? LZM1_PROFIT : LZM1_LOSS);
      g_ui.Row("Pico / queda", Number(g_pos.peak_pts, 0) + " / " + Number(g_pos.mae_pts, 0) + " pts", LZM1_TEXT);
   }
   else
   {
      g_ui.Row("Posicao", "SEM POSICAO", LZM1_MUTED);
      int f = (int)InpSignalMode;
      g_ui.Row("Sinal", f == 0 ? "A: C " + Number(g_buy_score, 0) + " | V " + Number(g_sell_score, 0) : FamShort(f) + ": " + EpStateName(g_ep[f].state),
               g_sig[f].valid ? (g_sig[f].dir > 0 ? LZM1_PROFIT : LZM1_LOSS) : LZM1_TEXT);
   }
   g_ui.Row("Dados", "cob " + (string)g_coverage_ms + "/" + (string)InpSlowWindowMs + " ms | lag " + (string)g_lag_ms, g_buf_complete ? LZM1_TEXT : LZM1_WARN);
   g_ui.Row("Spread / custo", Number(g_have_last ? (g_last_tick.ask - g_last_tick.bid) / g_point_unit : 0.0, 0) + " pts | " + (CostKnown() ? "conhecido" : "DESCONHECIDO"), CostKnown() ? LZM1_TEXT : LZM1_WARN);
   g_ui.Row("Stop loss", (InpStopType == VP_STOP_OFF) ? "SEM SL: perdedora fica aberta" : "LIGADO", (InpStopType == VP_STOP_OFF) ? LZM1_WARN : LZM1_TEXT);
   g_ui.Row("Limite diario", (InpUseDailyLossLimit && InpDailyLossLimitMoney > 0.0) ? ("-" + Number(InpDailyLossLimitMoney, 0)) : "OFF", LZM1_TEXT);
   g_ui.SetGoal(InpDailyProfitLimitMoney);
   string wlock = "";
   string perm;
   if(g_paused) wlock = "pausa do painel";
   else if(InpOperationMode != VP_MODE_TRADE_ONE_EXPERIMENT) wlock = "modo sem ordens";
   else if(!IsTradePermitted(perm)) wlock = perm;
   else if(g_daily_loss_locked) wlock = "limite de perda do dia";
   else if(db != "") wlock = db;
   int fam = (int)InpSignalMode;
   g_ui.BeginWait("O QUE ESTOU ESPERANDO", g_sig[fam].valid ? (g_sig[fam].dir > 0 ? "SINAL COMPRA" : "SINAL VENDA") : "SEM SINAL", g_sig[fam].valid ? LZM1_PROFIT : LZM1_TEXT);
   g_ui.WaitRow(wlock == "" ? LZM1_W_OK : LZM1_W_BLOCK, "Travas do EA", wlock == "" ? "nenhuma" : Clip(wlock, 28));
   g_ui.WaitRow(LZM1_W_INFO, "Mercado", g_regime);
   if(fam == 0)
   {
      g_ui.WaitRow(g_buy_score >= InpMinSignalScore ? LZM1_W_OK : LZM1_W_MISS, "Score compra", Number(g_buy_score, 0) + " / min " + Number(InpMinSignalScore, 0));
      g_ui.WaitRow(g_sell_score >= InpMinSignalScore ? LZM1_W_OK : LZM1_W_MISS, "Score venda", Number(g_sell_score, 0) + " / min " + Number(InpMinSignalScore, 0));
      if(g_signal_direction == 0)
      {
         string p[];
         if(StringSplit(g_last_filter_reason, '|', p) == 2)
         {
            StringReplace(p[0], "BUY: ", ""); StringReplace(p[1], " SELL: ", "");
            StringTrimLeft(p[0]); StringTrimRight(p[0]); StringTrimLeft(p[1]); StringTrimRight(p[1]);
            g_ui.WaitFoot("Falta p/ comprar: " + p[0]);
            g_ui.WaitFoot("Falta p/ vender: " + p[1]);
         }
      }
   }
   else
      g_ui.WaitRow(LZM1_W_INFO, "Episodio " + FamShort(fam), EpStateName(g_ep[fam].state));
   if(g_last_block != "") g_ui.WaitFoot("Ultimo bloqueio: " + Clip(g_last_block, 40));
   g_ui.WaitFootLife();
   g_ui.WaitFootLastEntry();
   g_ui.Refresh();
}

void PanelOnEvent(const int id, const string sparam)
{
   ENUM_LZM1_ACTION a = g_ui.Handle(id, sparam);
   if(a == LZM1_ACT_PAUSE_TOGGLE) { g_paused = !g_paused; LogRow(g_paused ? "PAUSED" : "RESUMED", "botao do painel"); }
   else if(a == LZM1_ACT_CLOSE_ALL) { g_paused = true; CloseAllOwn("PAINEL_FECHAR_TUDO"); }
   else if(a == LZM1_ACT_NONE) return;
   PanelRefresh(true);
}

void SignalDiag()
{
   ulong now = GetTickCount64();
   if(InpDiagnosticEveryMs <= 0 || now - g_last_diag_ms < (ulong)InpDiagnosticEveryMs) return;
   g_last_diag_ms = now;
   string d = StringFormat("reason=%s; regime=%s; ticks=%d/%d/%d; span_ms=%I64d/%I64d/%I64d; net=%.1f/%.1f/%.1f; eff=%.2f/%.2f/%.2f; score=%.1f/%.1f; qupd=%d tupd=%d rep=%d inf=%d; epB=%s epC=%s; block=%s",
                           g_last_filter_reason, g_regime, g_fast.ticks, g_mid.ticks, g_slow.ticks, g_fast.span_ms, g_mid.span_ms, g_slow.span_ms,
                           g_fast.net_points, g_mid.net_points, g_slow.net_points, g_fast.efficiency, g_mid.efficiency, g_slow.efficiency,
                           g_buy_score, g_sell_score, g_fast.quote_updates, g_fast.trade_updates, g_fast.rep_samples, g_fast.inf_samples,
                           EpStateName(g_ep[1].state), EpStateName(g_ep[2].state), g_last_block);
   LogRow("SIGNAL_DIAG", d, g_signal_direction, MathMax(g_buy_score, g_sell_score), g_fast.net_points, g_mid.net_points);
}

//------------------------------- Ciclo principal --------------------
void RunEngine(const bool from_timer)
{
   if(!g_init_ok) return;
   CheckConnection();
   int n = DrainTicks();
   if(!g_have_last) { PanelRefresh(); FlushTelemetry(); return; }
   UpdateHealth();
   // todo tick ja entrou no buffer; so a AVALIACAO das janelas/familias e limitada (barato e sem perder estatistica)
   bool do_eval = !g_windows_ready;
   if(n > 0 || g_eval_pending)
   {
      long now_mkt = (long)g_last_tick.time_msc;
      if(InpSignalEvalMinMs <= 0 || now_mkt - g_last_eval_msc >= InpSignalEvalMinMs || now_mkt < g_last_eval_msc) do_eval = true;
      else g_eval_pending = true;
   }
   if(do_eval)
   {
      EvaluateFamilies();
      g_windows_ready = true; g_eval_pending = false;
      g_last_eval_msc = (long)g_last_tick.time_msc;
   }
   RefreshDailyPnl(false);
   bool need_rec = (g_recon_flag || from_timer || g_ex != EX_FLAT);
   if(!need_rec && n > 0 && WallMs() - g_last_recon_wall2 >= 200) need_rec = true;
   if(need_rec) { Reconcile(); g_recon_flag = false; g_last_recon_wall2 = WallMs(); }
   if(g_ex == EX_OPEN && (n > 0 || (from_timer && InpManageOnTimer))) ManageOpenPosition();
   else if(g_ex == EX_EXIT_SENT || g_ex == EX_EXIT_PARTIAL) RequestClose(g_exit_reason == "" ? "RETRY" : g_exit_reason, false);
   if(do_eval && n > 0 && g_ex == EX_FLAT) TryEntry();
   SignalDiag();
   IntegritySnapshot();
   PanelRefresh();
   FlushTelemetry();
}

bool ValidateInputs()
{
   if(InpLots <= 0.0 || InpMagicNumber == 0) return false;
   if(InpMaxOpenPositions != 1 || InpLadderEnable) return false;
   if(InpFastWindowMs < 50 || InpMidWindowMs <= InpFastWindowMs || InpSlowWindowMs <= InpMidWindowMs) return false;
   if(InpMinFastTicks < 2 || InpMinMidTicks < InpMinFastTicks) return false;
   if(InpMinFastMovePoints <= 0.0 || InpMinMidMovePoints <= 0.0 || (InpStopType == VP_STOP_POINTS && InpStopPoints <= 0.0) ||
      (InpStopType == VP_STOP_MONEY && InpStopMoney <= 0.0) || (InpUseTimeExit && (InpTimeExitSeconds < 1 || InpTimeExitMinPoints < 0.0)) ||
      InpMaxMidCounterMovePts < 0.0 || InpMaxSlowCounterMovePts < 0.0) return false;
   if(InpMinFastEfficiency < 0.0 || InpMinFastEfficiency > 1.0 || InpMinDirectionalConsistency < 0.0 || InpMinDirectionalConsistency > 1.0) return false;
   if(InpMinSignalScore < 0.0 || InpMinSignalScore > 100.0) return false;
   if(InpTrailDistancePoints < 0.0 || InpTrailPeakPercent < 0.0) return false;
   if(InpSessionStartHour < 0 || InpSessionStartHour > 23 || InpSessionEndHour < 0 || InpSessionEndHour > 23 ||
      InpSessionStartMinute < 0 || InpSessionStartMinute > 59 || InpSessionEndMinute < 0 || InpSessionEndMinute > 59) return false;
   if(InpEodHour < 0 || InpEodHour > 23 || InpEodMinute < 0 || InpEodMinute > 59) return false;
   if(InpMaxSpreadPoints <= 0 || InpDeviationPoints < 0 || InpPlacedOrderTimeoutMs < 250 || InpDiagnosticEveryMs < 0) return false;
   if(InpTickBatchSize < 100 || InpMaxCatchupBatchesPerEvent < 1 || InpMaxSignalAgeMs < 1 || InpSignalEvalMinMs < 0) return false;
   if(InpPeakTicksPerSecond <= 0.0 || InpBufferSafetyFactor < 1.0 || InpBufferMaxCapacity < 1024) return false;
   if(InpMinBufferCoveragePercent <= 0.0 || InpMinBufferCoveragePercent > 100.0 || InpDataGapBlockMs < 100 || InpWarmupMs < InpSlowWindowMs) return false;
   if(InpFadeImpulseWindowMs < 100 || InpFadeMinImpulsePoints <= 0.0 || InpFadeAbnormalZ <= 0.0 || InpFadeDistHalfLifeSec < 10) return false;
   if(InpFadeDecelRatioPct <= 0.0 || InpFadeDecelRatioPct > 100.0 || InpFadeMinRetraceTicks < 1) return false;
   if(InpPbImpulseWindowMs < 200 || InpPbMinImpulsePoints <= 0.0 || InpPbMinRetraceFracPct < 0.0 || InpPbMaxRetraceFracPct <= InpPbMinRetraceFracPct) return false;
   if(InpPbMicroWindowMs < 50 || InpPbConfirmTicks < 0) return false;
   if(InpProfitRetentionPercent < 0.0 || InpProfitRetentionPercent > 100.0) return false;
   if(InpStagnationMs < 100 || InpCloseRetryMs < 100 || InpMaxCloseRetries < 1 || InpExecutionTimeoutMs < 500) return false;
   if(InpCostPerContractRT < 0.0 || InpFeePerContractRT < 0.0 || InpSlippageEstPoints < 0.0) return false;
   return true;
}

int OnInit()
{
   if(!ValidateInputs())
   {
      Print("[VP109] Inputs invalidos. Revise: InpMaxOpenPositions=1, InpLadderEnable=false, janelas, buffer, familias B/C e custos.");
      return INIT_PARAMETERS_INCORRECT;
   }
   g_point_unit = PointUnit();
   if(g_point_unit <= 0.0) return INIT_FAILED;
   if(!SymbolSelect(_Symbol, true)) return INIT_FAILED;
   g_ticksize_pts = TickSizePrice() / g_point_unit;
   double tv = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE), ts = TickSizePrice();
   g_mpp = (tv > 0.0 && ts > 0.0) ? tv / ts * g_point_unit : 0.0;
   g_hedging = ((ENUM_ACCOUNT_MARGIN_MODE)AccountInfoInteger(ACCOUNT_MARGIN_MODE) == ACCOUNT_MARGIN_MODE_RETAIL_HEDGING);
   if(g_mpp <= 0.0) Print("[VP109] AVISO: valor do ponto indisponivel (tick_value/tick_size); estimativas monetarias ficam zeradas.");

   g_trade.SetExpertMagicNumber(InpMagicNumber);
   g_trade.SetDeviationInPoints((ulong)InpDeviationPoints);
   if(!g_trade.SetTypeFillingBySymbol(_Symbol))
   {
      Print("[VP109] Nao foi possivel determinar o modo de preenchimento do simbolo.");
      if(InpOperationMode == VP_MODE_TRADE_ONE_EXPERIMENT) return INIT_FAILED;
   }
   g_trade.SetAsyncMode(false);
   g_trade.SetMarginMode();
   g_trade.LogLevel(LOG_LEVEL_ERRORS);

   for(int i = 0; i < 3; i++) { EpInit(g_ep[i]); g_sig[i].valid = false; g_sig[i].id = 0; }
   for(int i = 0; i < VP_SIGMAX; i++) g_cf[i].active = false;
   g_cf_n = 0;
   ZeroMemory(g_pos);
   ArrayResize(g_tmp, 0);
   ArrayResize(g_edge, 64);
   int cap = (int)MathMin((double)InpBufferMaxCapacity, MathMax(1024.0, RequiredCapacity()));
   g_cap = cap; g_head = -1; g_count = 0;
   ArrayResize(g_buf, g_cap);
   ArrayInitialize(g_tps_hist, 0);
   ArrayResize(g_buf_ev, 512); ArrayResize(g_buf_sig, 256); ArrayResize(g_buf_tr, 64); ArrayResize(g_buf_int, 256);

   RefreshDailyPnl(true);
   Warmup();
   WriteManifest();
   string pr;
   bool allowed = IsTradePermitted(pr);
   LogRow("INITIALIZED", "VantagePulse B3 " + VP_VERSION + " spec=" + VP_SPEC_ID + " modo=" + EnumToString(InpOperationMode) + " familia=" + EnumToString(InpSignalMode) +
          " point_unit=" + Number(g_point_unit, 4) + " tick_size=" + Number(TickSizePrice(), _Digits) + " mpp=" + Number(g_mpp, 4) + " conta=" + (g_hedging ? "HEDGING" : "NETTING") +
          " buffer=" + (string)g_cap + " catchup=" + (string)InpUseTickCatchup + " custo=" + (CostKnown() ? "CONHECIDO" : "COST_UNKNOWN") + " trade_allowed=" + (string)allowed + " " + pr);
   if(InpStopType == VP_STOP_OFF)
      LogRow("NO_STOP_WARNING", "Stop Loss desligado: uma posicao perdedora pode permanecer aberta ate fechamento manual ou fechamento de sessao");
   if(!CostKnown())
      LogRow("COST_UNKNOWN", "InpCostPerContractRT=0 e InpFeePerContractRT=0: custo desconhecido; relatorios NAO podem declarar lucro liquido nem aprovar a estrategia");
   if(!g_hedging && InpOperationMode == VP_MODE_TRADE_ONE_EXPERIMENT)
      LogRow("NETTING_ACCOUNT", "conta NETTING: o EA bloqueia a entrada se houver posicao de outro magic/operador no simbolo");
   g_init_ok = true;
   PanelBuild();
   if(MQLInfoInteger(MQL_TESTER) && !InpManageOnTimer) EventSetTimer(10);
   else EventSetMillisecondTimer(250);
   return INIT_SUCCEEDED;
}

void OnDeinit(const int reason)
{
   EventKillTimer();
   g_init_ok = false;
   CancelOwnOrders("deinit");
   for(int i = 0; i < VP_SIGMAX; i++) if(g_cf[i].active) CfEmit(i);
   LogRow("DEINITIALIZED", "reason=" + (string)reason + " ticks_processados=" + (string)c_proc + " recuperados=" + (string)c_recovered + " dup_fronteira=" + (string)c_dup_boundary +
          " mesmo_ms=" + (string)c_same_ms + " copy_erros=" + (string)c_copy_err + " buffer_incompleto=" + (string)c_buf_incomplete + " stale=" + (string)c_stale);
   IntegritySnapshot(true);
   FlushTelemetry(true);
   if(g_panel_built) g_ui.Destroy();
}

void OnTick()
{
   if(MQLInfoInteger(MQL_VISUAL_MODE))
   {
      string lzc = g_ui.TesterClick();
      long lzl = 0; double lzd = 0.0;
      if(lzc != "") OnChartEvent(CHARTEVENT_OBJECT_CLICK, lzl, lzd, lzc);
   }
   RunEngine(false);
}

void OnTimer() { RunEngine(true); }

// handler curto: so registra e marca reconciliacao; a conta e conferida fora daqui
void OnTradeTransaction(const MqlTradeTransaction &trans, const MqlTradeRequest &request, const MqlTradeResult &result)
{
   if(trans.type != TRADE_TRANSACTION_DEAL_ADD || trans.deal == 0) return;
   if(!HistoryDealSelect(trans.deal)) return;
   if(HistoryDealGetString(trans.deal, DEAL_SYMBOL) != _Symbol) return;
   if((ulong)HistoryDealGetInteger(trans.deal, DEAL_MAGIC) != InpMagicNumber) return;
   long entry = HistoryDealGetInteger(trans.deal, DEAL_ENTRY);
   LogRow("DEAL_TRANSACTION", "deal=" + (string)trans.deal + " entry=" + (string)entry + " profit=" + Number(HistoryDealGetDouble(trans.deal, DEAL_PROFIT)) +
          " commission=" + Number(HistoryDealGetDouble(trans.deal, DEAL_COMMISSION)) + " fee=" + Number(HistoryDealGetDouble(trans.deal, DEAL_FEE)) +
          " swap=" + Number(HistoryDealGetDouble(trans.deal, DEAL_SWAP)), 0, 0.0, trans.price, trans.volume);
   g_recon_flag = true;
}

void OnChartEvent(const int id, const long &lparam, const double &dparam, const string &sparam)
{
   PanelOnEvent(id, sparam);
}
//+------------------------------------------------------------------+
