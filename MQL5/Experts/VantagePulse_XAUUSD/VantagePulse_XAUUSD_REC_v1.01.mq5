//+------------------------------------------------------------------+
//|                                      VantagePulse_XAUUSD_REC_v1.01.mq5   |
//| Adaptive tick microstructure / momentum-quality scalper for XAUUSD (IC Markets)  |
//| Native MQL5. No DLL, Python, Web API, external model or martingale|
//+------------------------------------------------------------------+
#property copyright "VantagePulse Quantitative Systems"
#property version   "1.01"
#property strict
#property description "Tick-driven XAUUSD strategy using directional quality, regime context and optional reported trade-side flags."
#property description "RECOVERY opcional (martingale de cesta, DESLIGADO por padrao no codigo). Fixed volume, optional stop (OFF by default), adaptive profit exit, session and daily risk controls."

#include <Trade/Trade.mqh>
#include <LZ/LZPanelM1Host.mqh>

#define VP_VERSION "XAU-REC-1.01"
#define VP_BUFFER_CAPACITY 4096

//------------------------------- Inputs -----------------------------
enum VP_STOP_TYPE { VP_STOP_OFF = 0, VP_STOP_POINTS = 1, VP_STOP_MONEY = 2 };

input group "01 | IDENTIDADE E EXECUCAO"
input ulong  InpMagicNumber             = 6212027; // Magic exclusivo (XAUUSD REC; diferente do B3 e do XAUUSD sem recovery)
input double InpLots                    = 0.01;     // Volume fixo em LOTES (0,01 = 1 oz = US$1 por US$1 de movimento); sem progressao automatica
input bool   InpBlockOnForeignPosition  = false;   // false=opera mesmo com posicoes de OUTROS EAs/manuais no simbolo (exposicao soma; a cesta e o recovery deste EA contam so o proprio magic). true=nao abre entrada se houver posicao de outro magic
input bool   InpAllowBuy                = true;    // Permitir compras
input bool   InpAllowSell               = true;    // Permitir vendas
input int    InpDeviationPoints         = 30;      // Desvio em SYMBOL_POINT (0,01 = 30 pontos = US$0,30)
input double InpPointSize               = 0.0;     // 0=auto: usa SYMBOL_POINT (XAUUSD IC: 0,01). 1 ponto aqui = US$0,01

input group "02 | SINAL: TICK INTELLIGENCE"
input int    InpFastWindowMs            = 1000;     // Janela rapida
input int    InpMidWindowMs             = 3000;    // Janela de contexto
input int    InpSlowWindowMs            = 8000;    // Janela de regime
input int    InpMinFastTicks            = 3;       // Minimo de atualizacoes na janela rapida
input int    InpMinMidTicks             = 6;      // Minimo de atualizacoes na janela intermediaria
input double InpMinFastMovePoints       = 65.0;    // Deslocamento direcional minimo na janela rapida
input double InpMinMidMovePoints        = 100.0;    // Escala de referencia para o contexto intermediario no score
input double InpMinFastEfficiency       = 0.12;    // |deslocamento| / caminho, 0..1
input double InpMinDirectionalConsistency = 0.50;  // Fracao de alteracoes alinhadas ao sentido do movimento
input double InpMinSignalScore         = 34.0;    // Score minimo para entrada, 0..100
input double InpMaxMidCounterMovePts    = 47.0;    // Permite recuo moderado no contexto intermediario
input double InpMaxSlowCounterMovePts   = 95.0;    // Bloqueia entrada se contexto lento contradiz alem deste valor
input bool   InpUseReportedTradeFlags   = false;    // Usa flags BUY/SELL do tick quando o broker as fornece

input group "03 | SINAL: REGIME E ATIVIDADE"
input double InpMinMidRegimeEfficiency  = 0.0;    // Bloqueia contexto extremamente lateral
input double InpMinSlowRegimeEfficiency = 0.0;    // Bloqueia ausencia de deslocamento estrutural
input bool   InpBlockLowActivity        = true;    // Exige amostra minima de ticks

input group "04 | FREQUENCIA DE ENTRADAS"
input int    InpCooldownMs              = 200;     // Pausa entre entradas
input int    InpMaxEntriesPerMinute     = 20;       // Limite de entradas por minuto do servidor
input int    InpMinEntryGapMs           = 200;     // Intervalo minimo absoluto entre entradas
input bool   InpUseSpreadFilter        = true;    // Opcional: bloquear entrada com spread acima do limite
input int    InpMaxSpreadPoints         = 25;      // Spread maximo em pontos de indice (WIN: tipicamente 1-3 ticks)

input group "05 | ALAVANCAGEM (ESCADA DE CONTRATOS, OPCIONAL)"
input bool   InpLadderEnable            = false;   // false=volume fixo InpLots (padrao). true=+InpLadderStep contratos a cada entrada ate InpLadderLevels niveis, depois volta ao inicio (como o MM120). NAO e martingale: sobe por entrada, nunca por perda.
input int    InpLadderLevels            = 10;      // Niveis da escada (entradas) antes de voltar ao volume inicial
input double InpLadderStep              = 0.01;     // Contratos somados por nivel
input double InpLadderMaxLots           = 0.10;   // Teto absoluto de contratos por ordem

input group "06 | RECOVERY (MARTINGALE DE CESTA, OPCIONAL, DESLIGADO POR PADRAO)"
input bool   InpRecEnable               = false;   // false=EA sem recovery. true=quando a posicao anda contra InpRecStepPoints, soma uma perna MAIOR (x InpRecMultiplier) na mesma direcao. ATENCAO: AUMENTA o risco; sem stop a cesta pode ficar aberta por horas.
input double InpRecStepPoints           = 500.0;   // Distancia adversa (pontos; 100 = US$1,00) contra o preco da ULTIMA perna para abrir a proxima
input double InpRecMultiplier           = 2.0;     // Volume da proxima perna = volume da ultima x este fator (com lote 0,01 use >= 2: o passo do simbolo e 0,01)
input int    InpRecMaxLevels            = 3;       // Pernas EXTRAS maximas alem da entrada original (0 = nenhuma)
input double InpRecMaxTotalLots         = 0.15;    // Teto de volume total da cesta em lotes; perna que passaria disso nao abre
input int    InpRecMinLegGapMs          = 2000;    // Intervalo minimo entre pernas
input double InpRecTargetPoints         = 150.0;   // Alvo da cesta: fecha tudo quando o preco passa o PRECO MEDIO em N pontos (cobre spread+comissao)
input bool   InpRecUseBasketLoss        = false;   // Opcional: disjuntor monetario da cesta (fecha tudo ao atingir a perda flutuante abaixo). Desligado por padrao.
input double InpRecBasketLossMoney      = 100.0;   // Perda flutuante da cesta (USD) que dispara o disjuntor quando ligado

input group "07 | PROTECAO CONTRA QUEDA LIVRE / MARGEM (OPCIONAL, DESLIGADO POR PADRAO NO CODIGO)"
input bool   InpCrashGuardEnable        = false;   // true=detecta queda livre/disparada e BLOQUEIA entradas e pernas de recovery CONTRA o movimento. Nao fecha posicao.
input int    InpCrashWindowMin          = 15;      // Janela curta (minutos de M1)
input double InpCrashMovePoints         = 1500.0;  // Deslocamento liquido na janela curta que caracteriza crash (pontos; 100 = US$1,00)
input int    InpCrashSlowWindowMin      = 60;      // Janela longa (minutos de M1); 0 = desliga a janela longa
input double InpCrashSlowMovePoints     = 3000.0;  // Deslocamento liquido na janela longa (queda arrastada)
input double InpCrashMinEfficiency      = 0.35;    // |deslocamento| / caminho percorrido (0..1): evita confundir lateralidade nervosa com queda
input int    InpCrashCooldownMin        = 30;      // Minutos de bloqueio apos o ultimo sinal de crash
input double InpRecMaxAdversePoints     = 3000.0;  // Distancia maxima (pontos) entre o preco e a PRIMEIRA perna: alem disso nenhuma perna nova abre. 0 = desligado
input bool   InpMarginBlockEnable       = false;   // true=nao abre entrada nem perna se o nivel de margem da conta estiver abaixo do limite
input double InpMarginBlockLevel        = 400.0;   // Nivel de margem (%) abaixo do qual novas ordens ficam bloqueadas
input bool   InpMarginGuardEnable       = false;   // ULTIMO RECURSO: true=fecha a cesta deste EA se o nivel de margem cair abaixo do limite (realiza a perda)
input double InpMarginGuardLevel        = 150.0;   // Nivel de margem (%) que dispara o fechamento de emergencia

input group "08 | ALVO / PROFIT (OPCIONAL)"
input bool   InpUseTakeProfit          = true;   // Opcional: usar alvo (TP) em pontos
input double InpTakeProfitPoints        = 750.0;     // TP fixo opcional; 0=desligado, trailing/saidas assumem a gestao
input bool   InpUseTrailing            = true;    // Opcional: trailing sobre o pico de lucro
input double InpTrailArmPoints          = 125.0;    // Arma trailing quando o pico de lucro atinge N pontos
input double InpTrailDistancePoints    = 32.0;    // Distancia fixa minima desde o pico
input double InpTrailPeakPercent       = 40.0;    // Distancia percentual do pico; usa o maior entre fixa e percentual
input bool   InpUseOppositeSignalExit   = true;    // Sair em sinal oposto forte quando houver lucro minimo
input double InpOppositeExitScore      = 78.0;    // Score contrario para disparar saida
input double InpOppositeExitMinPoints  = 20.0;     // Lucro minimo em pontos para saida por sinal oposto

input group "09 | PROTECAO DE LUCRO (STOP GAIN) E SERVIDOR"
input bool   InpPLEnable                = true;    // Trava de lucro por degraus na 1a entrada (age junto com o trailing; vale o piso mais alto)
input double InpPLArm1Points            = 100.0;   // Degrau 1: arma quando o pico atinge N pontos (100 = US$1,00 no preco)
input double InpPLKeep1Percent          = 50.0;    // Degrau 1: % do pico garantido
input double InpPLArm2Points            = 250.0;   // Degrau 2: arma em N pontos
input double InpPLKeep2Percent          = 70.0;    // Degrau 2: % do pico garantido
input double InpPLArm3Points            = 400.0;   // Degrau 3: arma em N pontos
input double InpPLKeep3Percent          = 80.0;    // Degrau 3: % do pico garantido
input bool   InpPLBasketEnable          = true;    // Trava de lucro tambem na CESTA de recovery (pico medido a partir do preco medio)
input double InpPLBasketArmPoints       = 100.0;   // Cesta: arma quando o pico atinge N pontos acima do preco medio
input double InpPLBasketKeepPercent     = 60.0;    // Cesta: % do pico garantido
input bool   InpServerTP                = true;    // Envia o TP ao SERVIDOR (1a entrada: alvo em pontos; cesta: preco medio + alvo). Sem efeito se stops virtuais = true
input bool   InpServerLock              = true;    // Envia o STOP GAIN ao SERVIDOR (so no lado do lucro, so avanca). Nunca cria stop de perda. Sem efeito se stops virtuais = true
input double InpServerStepPoints        = 15.0;    // Avanco minimo do stop gain para reenviar ao servidor (pontos)
input int    InpServerMinGapMs          = 1000;    // Intervalo minimo entre envios ao servidor
input int    InpServerBackupMs          = 1500;    // Se o servidor nao executar neste prazo, o EA fecha a mercado

input group "10 | STOP LOSS (OPCIONAL, DESLIGADO POR PADRAO)"
input VP_STOP_TYPE InpStopType         = VP_STOP_OFF; // Stop loss: Desligado (padrao) / Pontos / Dinheiro. Um unico seletor.
input double InpStopPoints              = 250.0;   // Valor do stop quando o tipo = Pontos (perda maxima em pontos por operacao)
input double InpStopMoney               = 3.0;   // Valor do stop quando o tipo = Dinheiro (perda maxima em R$ da POSICAO inteira, todos os contratos)
input bool   InpVirtualStops            = false;   // false=SL/TP enviados ao servidor (padrao v1.02); true=SL/TP virtuais (EA fecha a mercado). Use true no tester da Clear: stops de servidor sao acionados a preco falso. Virtual NAO protege se o terminal/VPS cair.

input group "11 | SAIDA POR TEMPO E EXECUCAO DE FECHAMENTO"
input bool   InpUseTimeExit            = true;    // Saida por tempo SOMENTE NO LUCRO: apos o prazo fecha assim que estiver no positivo (se ja esta, fecha na hora; se esta no negativo, espera voltar ao lucro). NUNCA fecha perda por tempo; perda so por stop ou fechamento do dia.
input int    InpTimeExitSeconds        = 25;      // Prazo em segundos para a saida por tempo no lucro
input double InpTimeExitMinPoints      = 20.0;     // Lucro minimo em pontos para essa saida (cobre o spread)
input int    InpCloseRetryMs            = 500;     // Intervalo entre tentativas de fechamento
input int    InpPlacedOrderTimeoutMs    = 2000;    // Cancela ordem de mercado que permaneceu apenas colocada

input group "12 | SESSAO XAUUSD (HORA DO SERVIDOR IC; 10:00 = abertura de Londres no inverno)"
input bool   InpUseSessionFilter        = true;    // Filtrar entradas por horario
input int    InpSessionStartHour        = 10;       // Inicio hora servidor
input int    InpSessionStartMinute      = 0;      // Inicio minuto servidor
input int    InpSessionEndHour          = 22;      // Fim exclusivo hora servidor
input int    InpSessionEndMinute        = 0;      // Fim exclusivo minuto servidor
input bool   InpForceEndOfDayClose      = true;    // Fechar posicao ao atingir horario limite
input int    InpEodHour                 = 23;      // Hora do fechamento
input int    InpEodMinute               = 30;      // Minuto do fechamento

input group "13 | RISCO DIARIO (MOEDA DA CONTA = USD)"
input bool   InpUseDailyLossLimit      = false;    // Opcional: parar e fechar ao atingir a perda diaria
input double InpDailyLossLimitMoney     = 20.0;   // Bloqueia e fecha ao atingir perda liquida; 0=desligado
input double InpDailyProfitLimitMoney   = 0.0;     // Bloqueia e fecha ao atingir lucro liquido; 0=desligado
input bool   InpIncludeFloatingInDaily  = true;    // Inclui P/L flutuante proprio no limite diario

input group "14 | PAINEL E TELEMETRIA"
input bool   InpShowPanel               = true;    // Exibir painel textual no grafico
input int    InpPanelX                 = 14;      // Painel: distancia da borda esquerda (px)
input int    InpPanelY                 = 22;      // Painel: distancia do topo (px)
input bool   InpPanelStartMinimized    = false;   // Painel: iniciar minimizado
input bool   InpEnableCSV               = true;    // CSV de eventos em MQL5/Files
input int    InpFlushIntervalMs         = 1000;    // Flush de telemetria
input bool   InpVerboseBlocks           = false;    // Registrar motivos de bloqueio
input int    InpDiagnosticEveryMs       = 0;    // Registrar metricas e filtros periodicamente

//------------------------------- Types ------------------------------
struct SWindowStats
{
   double net_points;
   double path_points;
   double efficiency;
   double agreement;
   double quote_imbalance;
   double trade_imbalance;
   int    ticks;
   int    price_changes;
   int    trade_samples;
   long   span_ms;
};

//------------------------------- Globals ----------------------------
CTrade  g_trade;
CTrade  g_mod;   // v1.01: so modificacao de SL/TP, assincrona (nao trava o tick)
MqlTick g_tick; // snapshot do tick corrente, compartilhado pelos motores e telemetria
MqlTick g_tick_buffer[VP_BUFFER_CAPACITY];
int     g_head = -1;
int     g_count = 0;
double  g_point_unit = 0.0;
double  g_buy_score = 0.0;
double  g_sell_score = 0.0;
int     g_signal_direction = 0;
string  g_regime = "AGUARDANDO";
string  g_last_block = "";
string  g_last_filter_reason = "inicializando";
string  g_last_event = "INICIALIZANDO";

int     g_log_handle = INVALID_HANDLE;
string  g_log_filename = "";
ulong   g_last_flush_ms = 0;
ulong   g_last_entry_tick_ms = 0;
ulong   g_last_close_attempt_ms = 0;
ulong   g_pending_order_ticket = 0;
ulong   g_pending_order_started_ms = 0;
ulong   g_pending_cancel_attempt_ms = 0;
ulong   g_last_daily_refresh_ms = 0;
ulong   g_last_panel_ms = 0;
ulong   g_last_diagnostic_ms = 0;
datetime g_entry_minute_bucket = 0;
int     g_entries_this_minute = 0;

ulong   g_position_ticket = 0;
double  g_position_peak_points = 0.0;
bool    g_position_tracking_initialized = false;

int     g_day_key = 0;
datetime g_day_start = 0;
double  g_daily_closed = 0.0;
double  g_daily_floating = 0.0;
double  g_daily_net = 0.0;
bool    g_daily_loss_locked = false;
bool    g_daily_profit_locked = false;
int      g_daily_trades = 0;
int      g_daily_wins = 0;
bool     g_paused = false;

// ---- Recovery (cesta)
int      g_rec_level = 0;          // pernas na cesta atual (1 = so a entrada original)
double   g_rec_last_price = 0.0;   // preco de execucao da ULTIMA perna
double   g_rec_last_vol = 0.0;     // volume da ULTIMA perna
double   g_rec_first_price = 0.0;  // preco da PRIMEIRA perna (referencia do teto de distancia)
ulong    g_rec_last_leg_ms = 0;
ulong    g_rec_cap_warn_ms = 0;

// ---- v1.01: protecao de lucro (1a entrada e cesta)
double   g_pl_peak = 0.0;          // maior lucro em pontos desde o preco medio
double   g_pl_vol = 0.0;           // volume ao qual o pico pertence
double   g_pl_avg = 0.0;           // preco medio ao qual o pico pertence
double   g_pl_floor = 0.0;         // piso garantido em pontos (0 = nao armado)
bool     g_pl_loaded = false;
ulong    g_srv_last_ms = 0;
ulong    g_srv_wait_ms = 0;

//------------------------------- Helpers ----------------------------
// v1.03: relogio da logica de frequencia (cooldown, intervalo entre entradas, retry de fechamento,
// timeout de ordem). Usa o horario do TICK (ms), nao o relogio do PC: no Strategy Tester o relogio
// do PC corre muito mais rapido que o mercado e distorcia cooldown/frequencia (resultado irreprodutivel).
ulong NowMs()
{
   if(g_tick.time_msc > 0) return (ulong)g_tick.time_msc;
   return GetTickCount64();
}

int g_lad_idx = 0;
double CurrentLots()
{
   if(!InpLadderEnable) return InpLots;
   int lv = MathMax(1, InpLadderLevels);
   double v = InpLots + (g_lad_idx % lv) * InpLadderStep;
   return MathMin(v, MathMax(InpLots, InpLadderMaxLots));
}

double Clamp(const double x, const double lo, const double hi)
{
   return MathMax(lo, MathMin(hi, x));
}

string DirectionName(const int dir)
{
   if(dir > 0) return "BUY";
   if(dir < 0) return "SELL";
   return "NEUTRAL";
}

string Number(const double value, const int digits=2)
{
   return DoubleToString(value, digits);
}

double PointUnit()
{
   if(InpPointSize > 0.0) return InpPointSize;
   string sym = _Symbol;
   StringToUpper(sym);
   return _Point; // XAUUSD: 1 ponto = SYMBOL_POINT = US$0,01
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
   double rounded = MathRound(price / ts) * ts;
   return NormalizeDouble(rounded, _Digits);
}

int VolumeDigits(const double step)
{
   for(int d=0; d<=8; d++)
      if(MathAbs(step - NormalizeDouble(step, d)) < 1e-10) return d;
   return 8;
}

double NormalizeTradeVolume(const double requested)
{
   double vmin = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
   double vmax = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
   double step = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
   if(vmin <= 0.0 || vmax <= 0.0 || step <= 0.0 || requested < vmin)
      return 0.0;
   double v = MathFloor(requested / step + 1e-9) * step;
   if(v < vmin) return 0.0;
   if(v > vmax) v = MathFloor(vmax / step + 1e-9) * step;
   return NormalizeDouble(v, VolumeDigits(step));
}

void LogRow(const string event_name,
            const string detail,
            const int direction=0,
            const double score=0.0,
            const double value1=0.0,
            const double value2=0.0)
{
   g_last_event = event_name;
   Print("[VantagePulse] ", event_name, " | ", detail);
   if(!InpEnableCSV || g_log_handle == INVALID_HANDLE) return;

   FileWrite(g_log_handle,
             TimeToString(TimeTradeServer(), TIME_DATE|TIME_SECONDS),
             (long)g_tick.time_msc,
             event_name,
             detail,
             DirectionName(direction),
             DoubleToString(score, 2),
             DoubleToString(g_tick.bid, _Digits),
             DoubleToString(g_tick.ask, _Digits),
             DoubleToString((g_tick.ask-g_tick.bid)/g_point_unit, 2),
             DoubleToString(value1, 2),
             DoubleToString(value2, 2),
             DoubleToString(g_daily_net, 2));
}

void OpenTelemetry()
{
   if(!InpEnableCSV) return;
   MqlDateTime dt;
   TimeToStruct(TimeTradeServer(), dt);
   g_log_filename = "VantagePulseREC_" + _Symbol + "_" +
                    StringFormat("%04d%02d%02d", dt.year, dt.mon, dt.day) + ".csv";
   g_log_handle = FileOpen(g_log_filename,
                           FILE_READ|FILE_WRITE|FILE_CSV|FILE_ANSI|FILE_SHARE_READ|FILE_SHARE_WRITE,
                           ',');
   if(g_log_handle == INVALID_HANDLE)
   {
      Print("[VantagePulse] CSV indisponivel. Erro=", GetLastError());
      return;
   }
   if(FileSize(g_log_handle) == 0)
      FileWrite(g_log_handle, "server_time", "tick_time_msc", "event", "detail", "direction", "score",
                "bid", "ask", "spread_points", "value1", "value2", "daily_net");
   FileSeek(g_log_handle, 0, SEEK_END);
   FileFlush(g_log_handle);
}

void FlushTelemetry()
{
   if(g_log_handle == INVALID_HANDLE) return;
   ulong now = GetTickCount64();
   if(now - g_last_flush_ms >= (ulong)MathMax(100, InpFlushIntervalMs))
   {
      FileFlush(g_log_handle);
      g_last_flush_ms = now;
   }
}

void CloseTelemetry()
{
   if(g_log_handle != INVALID_HANDLE)
   {
      FileFlush(g_log_handle);
      FileClose(g_log_handle);
      g_log_handle = INVALID_HANDLE;
   }
}

//------------------------------- Tick buffer ------------------------
void PushTick(const MqlTick &tick)
{
   if(tick.bid <= 0.0 || tick.ask <= 0.0 || tick.ask < tick.bid) return;
   if(g_count > 0)
   {
      long previous_msc = g_tick_buffer[g_head].time_msc;
      if(tick.time_msc < previous_msc) return; // ignora evento fora de ordem
   }
   g_head = (g_head + 1) % VP_BUFFER_CAPACITY;
   g_tick_buffer[g_head] = tick;
   if(g_count < VP_BUFFER_CAPACITY) g_count++;
}

void ResetWindow(SWindowStats &w)
{
   w.net_points = 0.0;
   w.path_points = 0.0;
   w.efficiency = 0.0;
   w.agreement = 0.0;
   w.quote_imbalance = 0.0;
   w.trade_imbalance = 0.0;
   w.ticks = 0;
   w.price_changes = 0;
   w.trade_samples = 0;
   w.span_ms = 0;
}

// Estatistica de trajetoria. Quote imbalance e persistencia de mudanca de mid,
// nao e fluxo agressor. Trade imbalance so usa flags/precos de negocio observados.
void BuildWindowStats(const int window_ms, SWindowStats &w)
{
   ResetWindow(w);
   if(g_count < 2 || g_head < 0) return;

   long now_msc = g_tick_buffer[g_head].time_msc;
   double current_mid = (g_tick_buffer[g_head].bid + g_tick_buffer[g_head].ask) * 0.5;
   double oldest_mid = current_mid;
   long oldest_msc = now_msc;
   double path_price = 0.0;
   int aligned = 0;
   int opposed = 0;
   int q_buy = 0;
   int q_sell = 0;
   double trade_buy_volume = 0.0;
   double trade_sell_volume = 0.0;
   double tolerance = TickSizePrice() * 0.10;

   for(int i=0; i<g_count; i++)
   {
      int idx = (g_head - i + VP_BUFFER_CAPACITY) % VP_BUFFER_CAPACITY;
      MqlTick cur = g_tick_buffer[idx];
      long age = now_msc - cur.time_msc;
      if(age < 0) continue;
      if(age > window_ms && i > 0) break;

      w.ticks++;
      double mid = (cur.bid + cur.ask) * 0.5;
      oldest_mid = mid;
      oldest_msc = cur.time_msc;

      if(InpUseReportedTradeFlags)
      {
         int side = 0;
         bool flag_buy = ((cur.flags & TICK_FLAG_BUY) != 0);
         bool flag_sell = ((cur.flags & TICK_FLAG_SELL) != 0);
         bool flag_last = ((cur.flags & TICK_FLAG_LAST) != 0);
         if(flag_buy && !flag_sell) side = 1;
         else if(flag_sell && !flag_buy) side = -1;
         else if(flag_last && cur.last > 0.0)
         {
            if(cur.last >= cur.ask - tolerance) side = 1;
            else if(cur.last <= cur.bid + tolerance) side = -1;
         }

         if(side != 0)
         {
            double vol = cur.volume_real;
            if(vol <= 0.0) vol = (double)cur.volume;
            if(vol <= 0.0) vol = 1.0;
            if(side > 0) trade_buy_volume += vol;
            else trade_sell_volume += vol;
            w.trade_samples++;
         }
      }

      if(i + 1 < g_count)
      {
         int older_idx = (idx - 1 + VP_BUFFER_CAPACITY) % VP_BUFFER_CAPACITY;
         MqlTick older = g_tick_buffer[older_idx];
         if(now_msc - older.time_msc <= window_ms)
         {
            double older_mid = (older.bid + older.ask) * 0.5;
            double delta = mid - older_mid;
            path_price += MathAbs(delta);
            if(delta > tolerance)
            {
               q_buy++;
               aligned++;
               w.price_changes++;
            }
            else if(delta < -tolerance)
            {
               q_sell++;
               opposed++;
               w.price_changes++;
            }
         }
      }
   }

   w.span_ms = (long)MathMax(0, now_msc - oldest_msc);
   w.net_points = (current_mid - oldest_mid) / g_point_unit;
   w.path_points = path_price / g_point_unit;
   if(w.path_points > 0.0) w.efficiency = Clamp(MathAbs(w.net_points) / w.path_points, 0.0, 1.0);
   int directional_total = aligned + opposed;
   if(directional_total > 0)
   {
      int direction_aligned = (w.net_points >= 0.0) ? aligned : opposed;
      w.agreement = (double)direction_aligned / (double)directional_total;
      w.quote_imbalance = (double)(q_buy - q_sell) / (double)directional_total;
   }
   double total_trade_volume = trade_buy_volume + trade_sell_volume;
   if(total_trade_volume > 0.0)
      w.trade_imbalance = (trade_buy_volume - trade_sell_volume) / total_trade_volume;
}

double SpeedPointsPerMs(const SWindowStats &w)
{
   if(w.span_ms <= 0) return 0.0;
   return MathAbs(w.net_points) / (double)w.span_ms;
}

double DirectionAgreement(const SWindowStats &w, const int direction)
{
   // quote_imbalance = (ticks de cotacao para cima - para baixo) / total.
   // Converte para a fracao de mudancas alinhadas com a direcao avaliada.
   return Clamp((1.0 + direction*w.quote_imbalance) * 0.5, 0.0, 1.0);
}

double ScoreDirection(const int direction,
                      const SWindowStats &fast,
                      const SWindowStats &mid,
                      const SWindowStats &slow)
{
   if(direction == 0) return 0.0;

   double fast_move = direction * fast.net_points;
   double mid_move  = direction * mid.net_points;
   double slow_move = direction * slow.net_points;

   // Escalas suaves: os limites minimos nao precisam, sozinhos, gerar score alto.
   double amp_score       = Clamp(fast_move / MathMax(1.0, InpMinFastMovePoints*3.0), 0.0, 1.0);
   double context_score   = Clamp((mid_move + InpMaxMidCounterMovePts) /
                                  MathMax(1.0, InpMinMidMovePoints + InpMaxMidCounterMovePts), 0.0, 1.0);
   double eff_score       = Clamp((fast.efficiency - 0.10) / 0.65, 0.0, 1.0);
   double mid_eff_score   = Clamp((mid.efficiency - 0.05) / 0.45, 0.0, 1.0);

   // A consistencia de cotacoes aparece uma unica vez em cada janela.
   double fast_agreement  = DirectionAgreement(fast, direction);
   double mid_agreement   = DirectionAgreement(mid, direction);
   double agreement_score = Clamp((fast_agreement - 0.45) / 0.45, 0.0, 1.0);
   double persistence_score = Clamp((mid_agreement - 0.40) / 0.50, 0.0, 1.0);

   double slow_score = Clamp(1.0 + slow_move / MathMax(1.0, InpMaxSlowCounterMovePts), 0.0, 1.0);

   double fast_directional_speed = (fast.span_ms > 0) ? fast_move/(double)fast.span_ms : 0.0;
   double mid_directional_speed  = (mid.span_ms > 0) ? mid_move/(double)mid.span_ms : 0.0;
   double reference_speed = MathMax(0.006, MathAbs(mid_directional_speed));
   double acceleration_ratio = fast_directional_speed / reference_speed;
   double acceleration_score = Clamp((acceleration_ratio - 0.65) / 1.35, 0.0, 1.0);

   double activity_score = Clamp((double)fast.ticks / (double)MathMax(1, InpMinFastTicks*3), 0.0, 1.0);

   // Pesos somam 100. Nao ha um segundo peso para quote_imbalance,
   // que antes duplicava a mesma informacao de consistencia direcional.
   double weighted = 20.0*amp_score + 10.0*context_score + 12.0*eff_score +
                     8.0*mid_eff_score + 18.0*agreement_score +
                     10.0*persistence_score + 8.0*slow_score +
                     8.0*acceleration_score + 6.0*activity_score;
   double weight_total = 100.0;

   // Fluxo de negocios so entra quando o feed realmente fornece amostras validas.
   if(fast.trade_samples >= 3)
   {
      double trade_score = Clamp((direction*fast.trade_imbalance + 1.0)*0.5, 0.0, 1.0);
      weighted += 10.0*trade_score;
      weight_total += 10.0;
   }
   return Clamp(weighted/weight_total*100.0, 0.0, 100.0);
}

bool DirectionPassesFilters(const int direction,
                            const SWindowStats &fast,
                            const SWindowStats &mid,
                            const SWindowStats &slow,
                            const double score,
                            string &reason)
{
   reason = "";
   if(InpBlockLowActivity && (fast.ticks < InpMinFastTicks || mid.ticks < InpMinMidTicks))
   { reason = "atividade insuficiente"; return false; }

   double fast_move = direction*fast.net_points;
   double mid_move  = direction*mid.net_points;
   double slow_move = direction*slow.net_points;
   double directional_agreement = DirectionAgreement(fast, direction);

   if(fast_move < InpMinFastMovePoints)
   { reason = "impulso rapido abaixo do minimo"; return false; }
   if(fast.efficiency < InpMinFastEfficiency)
   { reason = "eficiencia rapida insuficiente"; return false; }
   if(directional_agreement < InpMinDirectionalConsistency)
   { reason = "consistencia direcional insuficiente"; return false; }
   if(mid_move < -InpMaxMidCounterMovePts)
   { reason = "contexto intermediario contrario"; return false; }
   if(mid.efficiency < InpMinMidRegimeEfficiency)
   { reason = "regime intermediario sem eficiencia"; return false; }
   if(slow.efficiency < InpMinSlowRegimeEfficiency)
   { reason = "regime lento sem eficiencia"; return false; }
   if(slow_move < -InpMaxSlowCounterMovePts)
   { reason = "contexto lento contrario"; return false; }
   if(score < InpMinSignalScore)
   { reason = "score abaixo do minimo"; return false; }
   return true;
}

void CalculateSignals(SWindowStats &fast, SWindowStats &mid, SWindowStats &slow)
{
   BuildWindowStats(InpFastWindowMs, fast);
   BuildWindowStats(InpMidWindowMs, mid);
   BuildWindowStats(InpSlowWindowMs, slow);

   g_buy_score = ScoreDirection(1, fast, mid, slow);
   g_sell_score = ScoreDirection(-1, fast, mid, slow);
   g_signal_direction = 0;

   if(mid.efficiency < InpMinMidRegimeEfficiency || slow.efficiency < InpMinSlowRegimeEfficiency)
      g_regime = "LATERAL/BAIXA EFICIENCIA";
   else if(fast.efficiency >= 0.60 && MathAbs(fast.net_points) >= InpMinFastMovePoints)
      g_regime = "IMPULSIVO";
   else if(mid.efficiency >= 0.30)
      g_regime = "DIRECIONAL";
   else
      g_regime = "TRANSICAO";

   string buy_reason, sell_reason;
   bool buy_ok = DirectionPassesFilters(1, fast, mid, slow, g_buy_score, buy_reason);
   bool sell_ok = DirectionPassesFilters(-1, fast, mid, slow, g_sell_score, sell_reason);

   if(buy_ok && sell_ok)
      g_signal_direction = (g_buy_score >= g_sell_score) ? 1 : -1;
   else if(buy_ok)
      g_signal_direction = 1;
   else if(sell_ok)
      g_signal_direction = -1;

   if(g_signal_direction > 0) g_last_filter_reason = "BUY QUALIFICADO";
   else if(g_signal_direction < 0) g_last_filter_reason = "SELL QUALIFICADO";
   else g_last_filter_reason = "BUY: "+buy_reason+" | SELL: "+sell_reason;
}

void LogSignalDiagnostics(const SWindowStats &fast,
                          const SWindowStats &mid,
                          const SWindowStats &slow)
{
   ulong now = GetTickCount64();
   if(InpDiagnosticEveryMs <= 0 || now-g_last_diagnostic_ms < (ulong)InpDiagnosticEveryMs) return;
   g_last_diagnostic_ms = now;

   double spread_points = (g_point_unit > 0.0) ? (g_tick.ask-g_tick.bid)/g_point_unit : 0.0;
   bool session_ok = SessionAllowed();
   string detail = StringFormat(
      "reason=%s; regime=%s; ticks=%d/%d/%d; span_ms=%I64d/%I64d/%I64d; " +
      "net=%.1f/%.1f/%.1f; eff=%.2f/%.2f/%.2f; agree_buy=%.2f; agree_sell=%.2f; " +
      "score=%.1f/%.1f; spread=%.1f; session=%s; entry_block=%s; server=%s",
      g_last_filter_reason, g_regime,
      fast.ticks, mid.ticks, slow.ticks,
      fast.span_ms, mid.span_ms, slow.span_ms,
      fast.net_points, mid.net_points, slow.net_points,
      fast.efficiency, mid.efficiency, slow.efficiency,
      DirectionAgreement(fast,1), DirectionAgreement(fast,-1),
      g_buy_score, g_sell_score, spread_points,
      (session_ok ? "OK" : "BLOCKED"), g_last_block,
      TimeToString(TimeTradeServer(), TIME_DATE|TIME_SECONDS));
   LogRow("SIGNAL_DIAG", detail, g_signal_direction,
          MathMax(g_buy_score,g_sell_score), fast.net_points, mid.net_points);
}

//------------------------------- Risk & session --------------------
bool IsTradePermitted(string &reason)
{
   reason = "";
   if(!TerminalInfoInteger(TERMINAL_CONNECTED)) { reason="terminal desconectado"; return false; }
   if(!TerminalInfoInteger(TERMINAL_TRADE_ALLOWED)) { reason="Algo Trading do terminal desligado"; return false; }
   if(!MQLInfoInteger(MQL_TRADE_ALLOWED)) { reason="trading do EA desabilitado"; return false; }
   if(!AccountInfoInteger(ACCOUNT_TRADE_ALLOWED) || !AccountInfoInteger(ACCOUNT_TRADE_EXPERT))
   { reason="conta nao permite Expert Advisors"; return false; }
   long mode = SymbolInfoInteger(_Symbol, SYMBOL_TRADE_MODE);
   if(mode != SYMBOL_TRADE_MODE_FULL) { reason="simbolo nao esta em modo FULL"; return false; }
   return true;
}

bool SessionAllowed()
{
   if(!InpUseSessionFilter) return true;
   MqlDateTime dt;
   TimeToStruct(TimeTradeServer(), dt);
   int now_min = dt.hour*60 + dt.min;
   int start_min = InpSessionStartHour*60 + InpSessionStartMinute;
   int end_min = InpSessionEndHour*60 + InpSessionEndMinute;
   if(start_min < end_min) return (now_min >= start_min && now_min < end_min);
   return (now_min >= start_min || now_min < end_min);
}

bool EndOfDayReached()
{
   if(!InpForceEndOfDayClose) return false;
   MqlDateTime dt;
   TimeToStruct(TimeTradeServer(), dt);
   return (dt.hour*60 + dt.min >= InpEodHour*60 + InpEodMinute);
}

void RefreshDailyPnl(const bool force=false)
{
   ulong now_tick = NowMs();
   if(!force && now_tick - g_last_daily_refresh_ms < 1000) return;
   g_last_daily_refresh_ms = now_tick;

   datetime now = TimeTradeServer();
   if(now <= 0) now = TimeCurrent();
   MqlDateTime dt;
   TimeToStruct(now, dt);
   int key = dt.year*10000 + dt.mon*100 + dt.day;
   if(key != g_day_key)
   {
      g_day_key = key;
      dt.hour = 0; dt.min = 0; dt.sec = 0;
      g_day_start = StructToTime(dt);
      g_daily_loss_locked = false;
      g_daily_profit_locked = false;
      g_entries_this_minute = 0;
      g_entry_minute_bucket = 0;
      LogRow("NEW_SERVER_DAY", "Reinicializando controles diarios");
   }

   g_daily_closed = 0.0;
   g_daily_trades = 0;
   g_daily_wins = 0;
   if(HistorySelect(g_day_start, now + 1))
   {
      int deals = HistoryDealsTotal();
      for(int i=0; i<deals; i++)
      {
         ulong deal = HistoryDealGetTicket(i);
         if(deal == 0) continue;
         if(HistoryDealGetString(deal, DEAL_SYMBOL) != _Symbol) continue;
         if((ulong)HistoryDealGetInteger(deal, DEAL_MAGIC) != InpMagicNumber) continue;
         double dnet = HistoryDealGetDouble(deal, DEAL_PROFIT) +
                       HistoryDealGetDouble(deal, DEAL_COMMISSION) +
                       HistoryDealGetDouble(deal, DEAL_SWAP) +
                       HistoryDealGetDouble(deal, DEAL_FEE);
         g_daily_closed += dnet;
         long dentry = HistoryDealGetInteger(deal, DEAL_ENTRY);
         if(dentry == DEAL_ENTRY_OUT || dentry == DEAL_ENTRY_INOUT)
         {
            g_daily_trades++;
            if(dnet > 0.0) g_daily_wins++;
         }
      }
   }

   g_daily_floating = 0.0;
   for(int i=PositionsTotal()-1; i>=0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0 || !PositionSelectByTicket(ticket)) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if((ulong)PositionGetInteger(POSITION_MAGIC) != InpMagicNumber) continue;
      g_daily_floating += PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP);
   }
   g_daily_net = g_daily_closed + (InpIncludeFloatingInDaily ? g_daily_floating : 0.0);

   if(InpUseDailyLossLimit && InpDailyLossLimitMoney > 0.0 && g_daily_net <= -InpDailyLossLimitMoney)
   {
      if(!g_daily_loss_locked) LogRow("DAILY_LOSS_LOCK", "P/L diario atingiu limite: "+Number(g_daily_net));
      g_daily_loss_locked = true;
   }
   if(InpDailyProfitLimitMoney > 0.0 && g_daily_net >= InpDailyProfitLimitMoney)
   {
      if(!g_daily_profit_locked) LogRow("DAILY_PROFIT_LOCK", "Meta diaria atingida: "+Number(g_daily_net));
      g_daily_profit_locked = true;
   }
}

bool HasForeignPositionOnSymbol()
{
   for(int i=PositionsTotal()-1; i>=0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0 || !PositionSelectByTicket(ticket)) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if((ulong)PositionGetInteger(POSITION_MAGIC) != InpMagicNumber)
         return true;
   }
   return false;
}

bool GetOwnPosition(ulong &ticket)
{
   ticket = 0;
   for(int i=PositionsTotal()-1; i>=0; i--)
   {
      ulong candidate = PositionGetTicket(i);
      if(candidate == 0 || !PositionSelectByTicket(candidate)) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if((ulong)PositionGetInteger(POSITION_MAGIC) != InpMagicNumber) continue;
      ticket = candidate;
      return true;
   }
   return false;
}

double MarginLevelPct()
{
   return AccountInfoDouble(ACCOUNT_MARGIN_LEVEL); // 0 quando nao ha posicoes abertas na conta
}

bool MarginAvailable(const int direction, const double volume, string &reason)
{
   reason = "";
   double margin = 0.0;
   ENUM_ORDER_TYPE type = (direction > 0) ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
   double price = (direction > 0) ? g_tick.ask : g_tick.bid;
   ResetLastError();
   if(!OrderCalcMargin(type, _Symbol, volume, price, margin))
   {
      reason = "OrderCalcMargin falhou; entrada bloqueada, erro="+IntegerToString(GetLastError());
      return false; // fail-closed: falha no calculo nunca autoriza a ordem
   }
   if(InpMarginBlockEnable)
   {
      double mlv = MarginLevelPct();
      if(mlv > 0.0 && mlv < InpMarginBlockLevel)
      { reason = "nivel de margem " + Number(mlv, 1) + "% abaixo do limite " + Number(InpMarginBlockLevel, 0) + "%"; return false; }
   }
   double free_margin = AccountInfoDouble(ACCOUNT_MARGIN_FREE);
   if(margin > free_margin*0.95)
   {
      reason = "margem livre insuficiente; requerida="+Number(margin)+" livre="+Number(free_margin);
      return false;
   }
   return true;
}

// v1.06: stop efetivo em pontos = o mais curto entre o stop em pontos e o stop em dinheiro.
// A conversao dinheiro->pontos usa SYMBOL_TRADE_TICK_VALUE (nao depende de POSITION_PROFIT).
double EffectiveStopPoints(const double volume)
{
   double best = 0.0;
   if(InpStopType == VP_STOP_POINTS && InpStopPoints > 0.0) best = InpStopPoints;
   if(InpStopType == VP_STOP_MONEY && InpStopMoney > 0.0 && volume > 0.0)
   {
      double tv = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE);
      double ts = TickSizePrice();
      if(tv > 0.0 && ts > 0.0 && g_point_unit > 0.0)
      {
         double money_per_point = tv / ts * g_point_unit * volume;
         double pts = InpStopMoney / money_per_point;
         if(best <= 0.0 || pts < best) best = pts;
      }
   }
   return best;
}

void BuildServerStops(const int direction, double &sl, double &tp, const double volume)
{
   sl = 0.0;
   tp = 0.0;
   if(InpVirtualStops) return; // v1.03: SL/TP virtuais sao tratados em ManageOwnPosition
   double min_stop = (double)SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL) * _Point;
   double freeze = (double)SymbolInfoInteger(_Symbol, SYMBOL_TRADE_FREEZE_LEVEL) * _Point;
   double min_distance = MathMax(min_stop, freeze) + TickSizePrice();
   double stop_pts = EffectiveStopPoints(volume);
   double hard_distance = MathMax(stop_pts*g_point_unit, min_distance);
   double tp_distance = (InpUseTakeProfit && InpTakeProfitPoints > 0.0) ? MathMax(InpTakeProfitPoints*g_point_unit, min_distance) : 0.0;

   if(direction > 0)
   {
      if(stop_pts > 0.0) sl = NormalizePriceToTick(MathMin(g_tick.ask-hard_distance, g_tick.bid-min_distance));
      if(tp_distance > 0.0) tp = NormalizePriceToTick(MathMax(g_tick.ask+tp_distance, g_tick.bid+min_distance));
   }
   else
   {
      if(stop_pts > 0.0) sl = NormalizePriceToTick(MathMax(g_tick.bid+hard_distance, g_tick.ask+min_distance));
      if(tp_distance > 0.0) tp = NormalizePriceToTick(MathMin(g_tick.bid-tp_distance, g_tick.ask-min_distance));
   }
}

bool HasOwnActiveOrder()
{
   for(int i=OrdersTotal()-1; i>=0; i--)
   {
      ulong ticket = OrderGetTicket(i);
      if(ticket == 0) continue;
      if(OrderGetString(ORDER_SYMBOL) != _Symbol) continue;
      if((ulong)OrderGetInteger(ORDER_MAGIC) != InpMagicNumber) continue;
      return true;
   }
   return false;
}

void ManagePendingEntryOrder()
{
   if(g_pending_order_ticket == 0) return;

   if(OrderSelect(g_pending_order_ticket))
   {
      ulong now = NowMs();
      if(now - g_pending_order_started_ms >= (ulong)MathMax(250, InpPlacedOrderTimeoutMs) &&
         now - g_pending_cancel_attempt_ms >= 500)
      {
         g_pending_cancel_attempt_ms = now;
         bool deleted = g_trade.OrderDelete(g_pending_order_ticket);
         uint rc = g_trade.ResultRetcode();
         LogRow(deleted ? "PENDING_ORDER_CANCEL_SENT" : "PENDING_ORDER_CANCEL_FAILED",
                "ticket="+(string)g_pending_order_ticket+" retcode="+(string)rc+" "+g_trade.ResultRetcodeDescription());
      }
      return;
   }

   ulong old_ticket = g_pending_order_ticket;
   if(HistoryOrderSelect(old_ticket))
   {
      long state = HistoryOrderGetInteger(old_ticket, ORDER_STATE);
      LogRow("PENDING_ORDER_RESOLVED", "ticket="+(string)old_ticket+" state="+(string)state);
   }
   else
      LogRow("PENDING_ORDER_NOT_ACTIVE", "ticket="+(string)old_ticket+" nao consta em ordens ativas/historico selecionavel");

   g_pending_order_ticket = 0;
   g_pending_order_started_ms = 0;
   g_pending_cancel_attempt_ms = 0;
}

void CancelOwnOrdersOnDeinit()
{
   for(int i=OrdersTotal()-1; i>=0; i--)
   {
      ulong ticket = OrderGetTicket(i);
      if(ticket == 0) continue;
      if(OrderGetString(ORDER_SYMBOL) != _Symbol) continue;
      if((ulong)OrderGetInteger(ORDER_MAGIC) != InpMagicNumber) continue;
      bool deleted = g_trade.OrderDelete(ticket);
      LogRow(deleted ? "DEINIT_ORDER_CANCEL_SENT" : "DEINIT_ORDER_CANCEL_FAILED",
             "ticket="+(string)ticket+" retcode="+(string)g_trade.ResultRetcode());
   }
}

//------------------------------- Position management ----------------
bool ClosePositionTicket(const ulong ticket, const string reason)
{
   ulong now = NowMs();
   if(now - g_last_close_attempt_ms < (ulong)MathMax(100, InpCloseRetryMs)) return false;
   g_last_close_attempt_ms = now;

   bool sent = g_trade.PositionClose(ticket, (ulong)MathMax(0, InpDeviationPoints));
   uint rc = g_trade.ResultRetcode();
   bool done = (sent && (rc == TRADE_RETCODE_DONE || rc == TRADE_RETCODE_DONE_PARTIAL));
   if(done)
   {
      g_last_entry_tick_ms = NowMs(); // impede reentrada imediata apos encerrar uma posicao
      LogRow("EXIT_SENT", reason+" | retcode="+(string)rc, 0, 0.0, g_trade.ResultPrice(), g_trade.ResultVolume());
   }
   else
      LogRow("EXIT_FAILED", reason+" | retcode="+(string)rc+" | "+g_trade.ResultRetcodeDescription());
   return done;
}

//------------------------------- Recovery (cesta) -------------------
// Agrega TODAS as posicoes deste simbolo+magic (hedging: varias pernas; netting: uma posicao agregada).
bool GetBasket(int &dir, double &vol, double &avg, int &legs, double &flt, double &newest_price, double &newest_vol)
{
   dir = 0; vol = 0.0; avg = 0.0; legs = 0; flt = 0.0; newest_price = 0.0; newest_vol = 0.0;
   double notional = 0.0;
   long newest_msc = -1;
   for(int i=PositionsTotal()-1; i>=0; i--)
   {
      ulong t = PositionGetTicket(i);
      if(t == 0 || !PositionSelectByTicket(t)) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if((ulong)PositionGetInteger(POSITION_MAGIC) != InpMagicNumber) continue;
      double v = PositionGetDouble(POSITION_VOLUME);
      double p = PositionGetDouble(POSITION_PRICE_OPEN);
      dir = (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY) ? 1 : -1;
      vol += v; notional += v*p; legs++;
      flt += PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP);
      long msc = PositionGetInteger(POSITION_TIME_MSC);
      if(msc > newest_msc) { newest_msc = msc; newest_price = p; newest_vol = v; }
   }
   if(legs == 0 || vol <= 0.0) return false;
   avg = notional / vol;
   return true;
}

string RecKey(const string what) { return "VPREC_" + _Symbol + "_" + (string)InpMagicNumber + "_" + what; }

void RecSave()
{
   if(MQLInfoInteger(MQL_TESTER)) return;
   GlobalVariableSet(RecKey("lvl"), (double)g_rec_level);
   GlobalVariableSet(RecKey("px"), g_rec_last_price);
   GlobalVariableSet(RecKey("vol"), g_rec_last_vol);
   GlobalVariableSet(RecKey("fpx"), g_rec_first_price);
}

void RecReset(const string why)
{
   LogRow("REC_RESET", why + " | nivel_anterior=" + (string)g_rec_level);
   g_rec_level = 0; g_rec_last_price = 0.0; g_rec_last_vol = 0.0; g_rec_first_price = 0.0; g_rec_last_leg_ms = 0;
   if(!MQLInfoInteger(MQL_TESTER))
   {
      GlobalVariableDel(RecKey("lvl")); GlobalVariableDel(RecKey("px")); GlobalVariableDel(RecKey("vol")); GlobalVariableDel(RecKey("fpx"));
   }
}

void RecRegisterLeg(const int level, const double price, const double volume)
{
   g_rec_level = (level == 1) ? 1 : g_rec_level + 1;
   g_rec_last_price = price; g_rec_last_vol = volume; g_rec_last_leg_ms = NowMs();
   if(level == 1) g_rec_first_price = price;
   RecSave();
}

// Recarga/reinicio: nunca zera a cesta. Restaura do GlobalVariable e, se faltar, reconstroi das posicoes abertas.
void RecSyncState(const int legs, const double newest_price, const double newest_vol)
{
   if(g_rec_level == 0 && !MQLInfoInteger(MQL_TESTER) && GlobalVariableCheck(RecKey("lvl")))
   {
      g_rec_level = (int)GlobalVariableGet(RecKey("lvl"));
      g_rec_last_price = GlobalVariableGet(RecKey("px"));
      g_rec_last_vol = GlobalVariableGet(RecKey("vol"));
      g_rec_first_price = GlobalVariableCheck(RecKey("fpx")) ? GlobalVariableGet(RecKey("fpx")) : 0.0;
      LogRow("REC_RESTORED", "nivel=" + (string)g_rec_level + " ultimo_preco=" + Number(g_rec_last_price, _Digits) + " ultimo_vol=" + Number(g_rec_last_vol, 2));
   }
   if(g_rec_level < legs) g_rec_level = legs;
   if(g_rec_level < 1) g_rec_level = 1;
   if(g_rec_last_price <= 0.0) g_rec_last_price = newest_price;
   if(g_rec_last_vol <= 0.0) g_rec_last_vol = newest_vol;
   if(g_rec_first_price <= 0.0) g_rec_first_price = g_rec_last_price; // aproximacao conservadora apos reinicio sem estado salvo
}

//------------------------------- v1.01: protecao de lucro e stops no servidor -------------------
double MoneyPerPoint(const double volume)
{
   double tv = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE);
   double ts = TickSizePrice();
   return (tv > 0.0 && ts > 0.0) ? tv / ts * g_point_unit * volume : 0.0;
}

void PlSave()
{
   if(MQLInfoInteger(MQL_TESTER)) return;
   GlobalVariableSet(RecKey("pk"), g_pl_peak);
   GlobalVariableSet(RecKey("pkv"), g_pl_vol);
   GlobalVariableSet(RecKey("pka"), g_pl_avg);
}

void PlReset()
{
   g_pl_peak = 0.0; g_pl_vol = 0.0; g_pl_avg = 0.0; g_pl_floor = 0.0; g_srv_wait_ms = 0; g_srv_last_ms = 0;
   if(!MQLInfoInteger(MQL_TESTER))
   { GlobalVariableDel(RecKey("pk")); GlobalVariableDel(RecKey("pkv")); GlobalVariableDel(RecKey("pka")); }
}

bool PlSame(const double vol, const double avg)
{
   return MathAbs(g_pl_vol - vol) < 1e-8 && MathAbs(g_pl_avg - avg) < TickSizePrice() * 0.5;
}

// Atualiza o pico. O pico pertence a um volume + preco medio: perna nova comeca outro pico. Sobrevive a recarga.
void PlTrack(const double vol, const double avg, const double pts)
{
   if(!g_pl_loaded)
   {
      g_pl_loaded = true;
      if(!MQLInfoInteger(MQL_TESTER) && GlobalVariableCheck(RecKey("pk")))
      {
         g_pl_peak = GlobalVariableGet(RecKey("pk"));
         g_pl_vol = GlobalVariableGet(RecKey("pkv"));
         g_pl_avg = GlobalVariableGet(RecKey("pka"));
         if(PlSame(vol, avg)) LogRow("LOCK_RESTORED", "pico=" + Number(g_pl_peak));
      }
   }
   if(!PlSame(vol, avg))
   {
      g_pl_vol = vol; g_pl_avg = avg; g_pl_peak = MathMax(0.0, pts); g_pl_floor = 0.0; g_srv_wait_ms = 0;
      PlSave();
   }
   else if(pts > g_pl_peak) { g_pl_peak = pts; PlSave(); }
}

// Piso de lucro garantido em pontos; 0 = nao armado. So cresce enquanto a posicao for a mesma.
double PlFloor(const bool basket, string &why)
{
   double f = 0.0, p = g_pl_peak;
   why = "";
   if(basket)
   {
      if(InpPLBasketEnable && p > 0.0 && p >= InpPLBasketArmPoints)
      { f = p * InpPLBasketKeepPercent / 100.0; why = "TRAVA_CESTA"; }
   }
   else
   {
      if(InpUseTrailing && InpTrailArmPoints > 0.0 && p >= InpTrailArmPoints)
      { f = p - MathMax(InpTrailDistancePoints, p * InpTrailPeakPercent / 100.0); why = "TRAILING_PICO"; }
      if(InpPLEnable)
      {
         double k = 0.0;
         if(p >= InpPLArm1Points) k = MathMax(k, InpPLKeep1Percent);
         if(p >= InpPLArm2Points) k = MathMax(k, InpPLKeep2Percent);
         if(p >= InpPLArm3Points) k = MathMax(k, InpPLKeep3Percent);
         double t = p * k / 100.0;
         if(t > f) { f = t; why = "TRAVA_LUCRO"; }
      }
   }
   if(f <= 0.0) f = 0.0;
   if(f > 0.0 && g_pl_floor <= 0.0)
      LogRow("LOCK_ARMED", why + " pico=" + Number(p) + " piso=" + Number(f) + " pts = " + Number(f * MoneyPerPoint(g_pl_vol)) + " na moeda da conta", 0, 0.0, p, f);
   g_pl_floor = MathMax(g_pl_floor, f);
   if(why == "" && g_pl_floor > 0.0) why = basket ? "TRAVA_CESTA" : "TRAVA_LUCRO";
   return g_pl_floor;
}

// Preco arredondado para o lado que NAO entrega menos que o alvo (compra: cima; venda: baixo)
double TargetPrice(const int dir, const double avg, const double pts)
{
   double ts = TickSizePrice(), raw = avg + dir * pts * g_point_unit;
   double q = (dir > 0) ? MathCeil(raw / ts - 1e-6) : MathFloor(raw / ts + 1e-6);
   return NormalizeDouble(q * ts, _Digits);
}

// Todas as pernas ja tem no servidor o TP (what=1) ou o stop gain (what=2) pedido?
bool ServerCovers(const int what, const int dir, const double price, const double tol)
{
   if(InpVirtualStops || price <= 0.0) return false;
   int n = 0;
   for(int i=PositionsTotal()-1; i>=0; i--)
   {
      ulong t = PositionGetTicket(i);
      if(t == 0 || !PositionSelectByTicket(t)) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if((ulong)PositionGetInteger(POSITION_MAGIC) != InpMagicNumber) continue;
      double v = PositionGetDouble(what == 1 ? POSITION_TP : POSITION_SL);
      if(v <= 0.0) return false;
      if(what == 1 && MathAbs(v - price) > tol) return false;
      if(what == 2 && dir * (v - price) < -tol) return false;
      n++;
   }
   return (n > 0);
}

// Saida atingida: se o servidor ja tem a ordem, da a ele InpServerBackupMs; senao o EA fecha na hora.
bool ExitNow(const bool covered)
{
   if(!covered) return true;
   if(g_srv_wait_ms == 0) { g_srv_wait_ms = NowMs(); return false; }
   return (NowMs() - g_srv_wait_ms >= (ulong)MathMax(0, InpServerBackupMs));
}

// Leva ao servidor o TP e o stop gain. Stop gain: so no lado do lucro e so avanca. Nunca remove nem afrouxa SL existente.
void SyncServerStops(const int dir, const double avg, const double tp_pts, const double floor_pts, const bool basket)
{
   if(InpVirtualStops) return;
   bool want_tp = InpServerTP && tp_pts > 0.0;
   bool want_sl = InpServerLock && floor_pts > 0.0;
   if(!want_tp && !want_sl) return;
   if(NowMs() - g_srv_last_ms < (ulong)MathMax(0, InpServerMinGapMs)) return;

   double ts = TickSizePrice();
   double min_dist = (double)MathMax(SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL), SymbolInfoInteger(_Symbol, SYMBOL_TRADE_FREEZE_LEVEL)) * _Point + ts;
   double exit_price = (dir > 0) ? g_tick.bid : g_tick.ask;
   double tp_price = want_tp ? TargetPrice(dir, avg, tp_pts) : 0.0;
   double sl_price = want_sl ? TargetPrice(dir, avg, floor_pts) : 0.0;
   bool tp_ok = want_tp && dir * (tp_price - exit_price) >= min_dist;
   bool sl_ok = want_sl && dir * (exit_price - sl_price) >= min_dist;
   double tp_tol = basket ? ts * 0.5 : MathMax(ts * 0.5, InpServerStepPoints * g_point_unit);
   int sent = 0, fail = 0;
   for(int i=PositionsTotal()-1; i>=0; i--)
   {
      ulong t = PositionGetTicket(i);
      if(t == 0 || !PositionSelectByTicket(t)) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if((ulong)PositionGetInteger(POSITION_MAGIC) != InpMagicNumber) continue;
      double sl = PositionGetDouble(POSITION_SL), tp = PositionGetDouble(POSITION_TP);
      double nsl = sl, ntp = tp;
      if(tp_ok && (tp <= 0.0 || MathAbs(tp - tp_price) > tp_tol)) ntp = tp_price;
      if(sl_ok && (sl <= 0.0 || dir * (sl_price - sl) >= MathMax(ts, InpServerStepPoints * g_point_unit))) nsl = sl_price;
      if(nsl == sl && ntp == tp) continue;
      if(g_mod.PositionModify(t, nsl, ntp)) sent++;
      else fail++;
   }
   if(sent + fail > 0)
   {
      g_srv_last_ms = NowMs();
      LogRow(fail == 0 ? "SERVER_SYNC" : "SERVER_SYNC_FAIL", (want_tp ? "tp=" + Number(tp_price, _Digits) : "tp=-") + (sl_ok ? " stop_gain=" + Number(sl_price, _Digits) : " stop_gain=-") +
             " enviadas=" + (string)sent + " falhas=" + (string)fail + (fail > 0 ? " retcode=" + (string)g_mod.ResultRetcode() + " " + g_mod.ResultRetcodeDescription() : ""), dir, 0.0, g_pl_peak, floor_pts);
   }
}

bool CloseBasket(const string reason)
{
   ulong now = NowMs();
   if(now - g_last_close_attempt_ms < (ulong)MathMax(100, InpCloseRetryMs)) return false;
   g_last_close_attempt_ms = now;
   int ok = 0, fail = 0;
   for(int i=PositionsTotal()-1; i>=0; i--)
   {
      ulong t = PositionGetTicket(i);
      if(t == 0 || !PositionSelectByTicket(t)) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if((ulong)PositionGetInteger(POSITION_MAGIC) != InpMagicNumber) continue;
      bool sent = g_trade.PositionClose(t, (ulong)MathMax(0, InpDeviationPoints));
      uint rc = g_trade.ResultRetcode();
      if(sent && (rc == TRADE_RETCODE_DONE || rc == TRADE_RETCODE_DONE_PARTIAL)) ok++;
      else
      {
         fail++;
         LogRow("EXIT_FAILED", "CESTA ticket=" + (string)t + " retcode=" + (string)rc + " " + g_trade.ResultRetcodeDescription());
      }
   }
   if(ok > 0) g_last_entry_tick_ms = NowMs();
   LogRow(fail == 0 ? "EXIT_SENT" : "EXIT_PARTIAL", "CESTA " + reason + " | fechadas=" + (string)ok + " falhas=" + (string)fail, 0, 0.0, (double)ok, (double)fail);
   return (fail == 0 && ok > 0);
}

// Retorna true quando a cesta tem 2+ pernas (modo recovery): nesse caso as saidas por perna (tempo, trailing,
// sinal oposto) ficam suspensas e valem so alvo da cesta, limites diarios, fim do dia e disjuntor opcional.
bool ManageBasket()
{
   int dir, legs; double vol, avg, flt, np, nv;
   if(!GetBasket(dir, vol, avg, legs, flt, np, nv)) return false;
   RecSyncState(legs, np, nv);
   if(g_rec_level < 2) return false;

   double exit_price = (dir > 0) ? g_tick.bid : g_tick.ask;
   double pts = dir * (exit_price - avg) / g_point_unit;
   string reason = "";
   if(g_daily_loss_locked) reason = "LIMITE_PERDA_DIARIA";
   else if(g_daily_profit_locked) reason = "META_DIARIA";
   else if(EndOfDayReached()) reason = "FIM_DIA";
   else if(InpRecUseBasketLoss && InpRecBasketLossMoney > 0.0 && flt <= -InpRecBasketLossMoney) reason = "CESTA_PERDA_MAX";
   else
   {
      string why;
      PlTrack(vol, avg, pts);
      double floor_pts = PlFloor(true, why);
      double tol = MathMax(TickSizePrice(), InpServerStepPoints * g_point_unit);
      if(pts >= InpRecTargetPoints)
      { if(ExitNow(InpServerTP && ServerCovers(1, dir, TargetPrice(dir, avg, InpRecTargetPoints), TickSizePrice() * 0.6))) reason = "ALVO_CESTA"; }
      else if(floor_pts > 0.0 && pts <= floor_pts)
      { if(ExitNow(InpServerLock && ServerCovers(2, dir, TargetPrice(dir, avg, floor_pts), tol))) reason = why + " pico=" + Number(g_pl_peak) + " piso=" + Number(floor_pts); }
      else g_srv_wait_ms = 0;
      if(reason == "") SyncServerStops(dir, avg, InpRecTargetPoints, floor_pts, true);
   }
   if(reason != "")
      CloseBasket(reason + " | pts_medio=" + Number(pts) + " pernas=" + (string)legs + " lotes=" + Number(vol, 2) + " flut=" + Number(flt, 2));
   return true;
}

void ManageRecovery()
{
   if(!InpRecEnable) return;
   int dir, legs; double vol, avg, flt, np, nv;
   if(!GetBasket(dir, vol, avg, legs, flt, np, nv)) return;
   RecSyncState(legs, np, nv);
   if(g_rec_level < 1 || g_rec_level >= 1 + MathMax(0, InpRecMaxLevels)) return;
   if(CrashBlocksDirection(dir))
   {
      if(NowMs() - g_rec_cap_warn_ms > 60000)
      { g_rec_cap_warn_ms = NowMs(); LogRow("REC_BLOCK", "crash guard ativo: perna de recovery contra o movimento bloqueada (net=" + Number(g_crash_net_pts, 0) + " pts)", dir); }
      return;
   }
   if(InpRecMaxAdversePoints > 0.0 && g_rec_first_price > 0.0)
   {
      double tot = ((dir > 0) ? (g_rec_first_price - g_tick.bid) : (g_tick.ask - g_rec_first_price)) / g_point_unit;
      if(tot >= InpRecMaxAdversePoints)
      {
         if(NowMs() - g_rec_cap_warn_ms > 60000)
         { g_rec_cap_warn_ms = NowMs(); LogRow("REC_BLOCK", "teto de distancia da cesta: " + Number(tot, 0) + " >= " + Number(InpRecMaxAdversePoints, 0) + " pts da primeira perna", dir); }
         return;
      }
   }
   if(g_daily_loss_locked || g_daily_profit_locked || EndOfDayReached() || !SessionAllowed()) return;
   string tr;
   if(!IsTradePermitted(tr)) return;
   if(HasOwnActiveOrder()) return;
   double spread_points = (g_tick.ask - g_tick.bid) / g_point_unit;
   if(InpUseSpreadFilter && spread_points > InpMaxSpreadPoints) return;
   if(NowMs() - g_rec_last_leg_ms < (ulong)MathMax(0, InpRecMinLegGapMs)) return;

   double adverse = (dir > 0) ? (g_rec_last_price - g_tick.bid) : (g_tick.ask - g_rec_last_price);
   adverse /= g_point_unit;
   if(adverse < InpRecStepPoints) return;

   double next = NormalizeTradeVolume(g_rec_last_vol * InpRecMultiplier);
   if(next <= 0.0)
   {
      LogRow("REC_BLOCK", "volume da proxima perna invalido (ultimo=" + Number(g_rec_last_vol, 2) + " x" + Number(InpRecMultiplier, 2) + ")");
      g_rec_last_leg_ms = NowMs();
      return;
   }
   if(vol + next > InpRecMaxTotalLots + 1e-9)
   {
      if(NowMs() - g_rec_cap_warn_ms > 60000)
      {
         g_rec_cap_warn_ms = NowMs();
         LogRow("REC_BLOCK", "teto de volume da cesta: atual=" + Number(vol, 2) + " + proxima=" + Number(next, 2) + " > " + Number(InpRecMaxTotalLots, 2));
      }
      return;
   }
   string margin_reason;
   if(!MarginAvailable(dir, next, margin_reason)) { LogRow("REC_BLOCK", margin_reason, dir); g_rec_last_leg_ms = NowMs(); return; }

   double sl = 0.0, tp = 0.0;
   BuildServerStops(dir, sl, tp, next);
   tp = 0.0;
   string cmt = "VantagePulse XAU REC L" + (string)(g_rec_level + 1);
   bool sent = (dir > 0) ? g_trade.Buy(next, _Symbol, 0.0, sl, tp, cmt) : g_trade.Sell(next, _Symbol, 0.0, sl, tp, cmt);
   uint rc = g_trade.ResultRetcode();
   bool ok = sent && (rc == TRADE_RETCODE_DONE || rc == TRADE_RETCODE_DONE_PARTIAL) && g_trade.ResultDeal() > 0;
   g_rec_last_leg_ms = NowMs();
   if(ok)
   {
      RecRegisterLeg(g_rec_level + 1, g_trade.ResultPrice(), g_trade.ResultVolume());
      LogRow("REC_LEG", "nivel=" + (string)g_rec_level + " vol=" + Number(g_trade.ResultVolume(), 2) + " preco=" + Number(g_trade.ResultPrice(), _Digits) +
             " adverso_pts=" + Number(adverse, 1) + " cesta_lotes=" + Number(vol + g_trade.ResultVolume(), 2) + " retcode=" + (string)rc,
             dir, 0.0, g_trade.ResultPrice(), g_trade.ResultVolume());
   }
   else
      LogRow("REC_LEG_FAILED", "retcode=" + (string)rc + " " + g_trade.ResultRetcodeDescription() + " vol=" + Number(next, 2), dir);
}

// Ultimo recurso: se o NIVEL DE MARGEM da conta cair abaixo do limite, fecha a cesta deste EA antes do stop-out do broker.
// Considera a conta inteira (outros EAs tambem consomem margem); fecha somente as posicoes deste EA (simbolo+magic).
void MarginGuard()
{
   if(!InpMarginGuardEnable) return;
   double ml = MarginLevelPct();
   if(ml <= 0.0 || ml >= InpMarginGuardLevel) return;
   int dir, legs; double vol, avg, flt, np, nv;
   if(!GetBasket(dir, vol, avg, legs, flt, np, nv)) return;
   if(NowMs() - g_margin_warn_ms > 5000)
   {
      g_margin_warn_ms = NowMs();
      LogRow("MARGIN_GUARD", "nivel de margem " + Number(ml, 1) + "% < " + Number(InpMarginGuardLevel, 0) + "% | fechando cesta: pernas=" + (string)legs +
             " lotes=" + Number(vol, 2) + " flut=" + Number(flt, 2), dir, 0.0, ml, flt);
   }
   CloseBasket("MARGEM_CRITICA nivel=" + Number(ml, 1) + "% flut=" + Number(flt, 2));
}

void ManageOwnPosition(const double opposite_score)
{
   ulong ticket = 0;
   if(!GetOwnPosition(ticket))
   {
      g_position_ticket = 0;
      g_position_tracking_initialized = false;
      if(g_pl_vol > 0.0) PlReset();
      if(g_rec_level != 0) RecReset("cesta encerrada");
      return;
   }
   if(!PositionSelectByTicket(ticket)) return;
   if(InpRecEnable && ManageBasket()) return; // cesta com 2+ pernas: valem so as saidas da cesta
   // v1.01 CORRECAO: GetBasket() percorre todas as posicoes da conta e deixa OUTRA selecionada (inclusive de outro EA).
   // Sem reselecionar, trailing, TP e sinal oposto eram calculados sobre a posicao errada.
   if(!PositionSelectByTicket(ticket)) return;

   long type = PositionGetInteger(POSITION_TYPE);
   int direction = (type == POSITION_TYPE_BUY) ? 1 : -1;
   double open_price = PositionGetDouble(POSITION_PRICE_OPEN);
   double own_volume = PositionGetDouble(POSITION_VOLUME);
   long open_time_msc = PositionGetInteger(POSITION_TIME_MSC);
   double exit_price = (direction > 0) ? g_tick.bid : g_tick.ask;
   double current_points = direction * (exit_price-open_price) / g_point_unit;
   long hold_ms = (long)g_tick.time_msc - open_time_msc;

   if(!g_position_tracking_initialized || g_position_ticket != ticket)
   {
      g_position_ticket = ticket;
      g_position_peak_points = MathMax(0.0, current_points);
      g_position_tracking_initialized = true;
      LogRow("POSITION_DISCOVERED", "Posicao propria identificada apos inicializacao/reconexao", direction, 0.0, current_points, hold_ms);
   }
   if(current_points > g_position_peak_points) g_position_peak_points = current_points;

   double stop_pts_eff = EffectiveStopPoints(own_volume);
   PlTrack(own_volume, open_price, current_points);
   g_position_peak_points = g_pl_peak;
   string lock_why = "";
   double floor_pts = PlFloor(false, lock_why);
   double lock_tol = MathMax(TickSizePrice(), InpServerStepPoints * g_point_unit);
   bool waiting = false;
   string exit_reason = "";
   if(g_daily_loss_locked) exit_reason = "LIMITE_PERDA_DIARIA";
   else if(g_daily_profit_locked) exit_reason = "META_DIARIA";
   else if(EndOfDayReached()) exit_reason = "FIM_DIA";
   else if(InpVirtualStops && stop_pts_eff > 0.0 && current_points <= -stop_pts_eff) exit_reason = "STOP_VIRTUAL";
   else if(InpUseTimeExit && hold_ms >= (long)InpTimeExitSeconds*1000 && current_points >= InpTimeExitMinPoints) exit_reason = "TEMPO_LUCRO";
   else if(InpUseTakeProfit && InpTakeProfitPoints > 0.0 && current_points >= InpTakeProfitPoints)
   {
      if(ExitNow(InpServerTP && ServerCovers(1, direction, TargetPrice(direction, open_price, InpTakeProfitPoints), lock_tol))) exit_reason = "TP_VIRTUAL";
      else waiting = true;
   }
   else if(floor_pts > 0.0 && current_points <= floor_pts)
   {
      if(ExitNow(InpServerLock && ServerCovers(2, direction, TargetPrice(direction, open_price, floor_pts), lock_tol))) exit_reason = lock_why;
      else waiting = true;
   }
   else g_srv_wait_ms = 0;

   if(exit_reason == "" && !waiting && InpUseOppositeSignalExit && opposite_score >= InpOppositeExitScore &&
      current_points >= InpOppositeExitMinPoints)
      exit_reason = "SINAL_OPOSITO_FORTE";

   if(exit_reason != "")
      ClosePositionTicket(ticket, exit_reason+" | pts="+Number(current_points)+" pico="+Number(g_position_peak_points)+" piso="+Number(floor_pts));
   else if(!waiting)
      SyncServerStops(direction, open_price, InpUseTakeProfit ? InpTakeProfitPoints : 0.0, floor_pts, false);
}

//------------------------------- Protecao contra queda livre (crash guard) -------------------
// Detecta movimento direcional rapido/persistente do preco usando fechamentos de M1 (janela curta e janela longa).
// Nao fecha posicao: so BLOQUEIA entradas e pernas de recovery CONTRA o movimento enquanto o regime durar
// (+ cooldown). O fechamento de emergencia e feito pela guarda de margem e pelo disjuntor da cesta (opcionais).
bool     g_crash_active = false;
int      g_crash_dir = 0;           // -1 = queda livre, +1 = disparada
datetime g_crash_until = 0;
ulong    g_crash_check_ms = 0;
double   g_crash_net_pts = 0.0;
double   g_crash_eff = 0.0;
ulong    g_margin_warn_ms = 0;

bool CrashWindowHit(const int win_min, const double move_pts, double &net_pts, double &eff)
{
   net_pts = 0.0; eff = 0.0;
   int win = MathMax(2, win_min);
   double c[];
   ArraySetAsSeries(c, true);
   if(CopyClose(_Symbol, PERIOD_M1, 0, win + 1, c) < win + 1) return false;
   double path = 0.0;
   for(int i=0; i<win; i++) path += MathAbs(c[i] - c[i+1]);
   double net = c[0] - c[win];
   net_pts = net / g_point_unit;
   path /= g_point_unit;
   eff = (path > 0.0) ? MathAbs(net_pts) / path : 0.0;
   return (MathAbs(net_pts) >= move_pts && eff >= InpCrashMinEfficiency);
}

void CrashUpdate()
{
   if(!InpCrashGuardEnable) { g_crash_active = false; g_crash_dir = 0; return; }
   ulong now = NowMs();
   if(now - g_crash_check_ms < 1000) return;
   g_crash_check_ms = now;

   double n1, e1, n2, e2;
   bool h1 = CrashWindowHit(InpCrashWindowMin, InpCrashMovePoints, n1, e1);
   bool h2 = (InpCrashSlowWindowMin > 0) && CrashWindowHit(InpCrashSlowWindowMin, InpCrashSlowMovePoints, n2, e2);
   datetime srv = TimeTradeServer();
   if(h1 || h2)
   {
      double net = h1 ? n1 : n2;
      int d = (net < 0.0) ? -1 : 1;
      if(!g_crash_active || d != g_crash_dir)
         LogRow("CRASH_DETECTED", string(d < 0 ? "QUEDA LIVRE" : "DISPARADA") + " janela=" + (h1 ? (string)InpCrashWindowMin : (string)InpCrashSlowWindowMin) +
                "min net_pts=" + Number(net, 0) + " eficiencia=" + Number(h1 ? e1 : e2, 2) + " bloqueio_ate=" + TimeToString(srv + InpCrashCooldownMin * 60, TIME_SECONDS),
                d, 0.0, net, h1 ? e1 : e2);
      g_crash_active = true; g_crash_dir = d;
      g_crash_until = srv + (datetime)(MathMax(1, InpCrashCooldownMin) * 60);
      g_crash_net_pts = net; g_crash_eff = h1 ? e1 : e2;
   }
   else if(g_crash_active && srv >= g_crash_until)
   {
      LogRow("CRASH_CLEARED", "regime normalizado apos cooldown", g_crash_dir);
      g_crash_active = false; g_crash_dir = 0;
   }
}

// true se abrir uma posicao NESTA direcao seria contra o crash em andamento
bool CrashBlocksDirection(const int direction)
{
   return (InpCrashGuardEnable && g_crash_active && direction == -g_crash_dir);
}

//------------------------------- Entry engine -----------------------
bool EntryConditions(string &reason, const SWindowStats &fast, const SWindowStats &mid, const SWindowStats &slow)
{
   reason = "";
   if(g_signal_direction == 0) { reason="sem sinal qualificado"; return false; }
   if(g_signal_direction > 0 && !InpAllowBuy) { reason="compra desabilitada"; return false; }
   if(g_signal_direction < 0 && !InpAllowSell) { reason="venda desabilitada"; return false; }

   string trade_reason;
   if(!IsTradePermitted(trade_reason)) { reason=trade_reason; return false; }
   if(!SessionAllowed()) { reason="fora da sessao permitida (hora servidor)"; return false; }
   if(EndOfDayReached()) { reason="horario de fechamento atingido"; return false; }
   if(g_daily_loss_locked) { reason="bloqueio de perda diaria"; return false; }
   if(g_daily_profit_locked) { reason="bloqueio de meta diaria"; return false; }
   if(g_paused) { reason="EA pausado pelo painel"; return false; }
   if(CrashBlocksDirection(g_signal_direction)) { reason="crash guard: " + string(g_crash_dir < 0 ? "queda livre, compra bloqueada" : "disparada, venda bloqueada"); return false; }

   double spread_points = (g_tick.ask-g_tick.bid)/g_point_unit;
   if(InpUseSpreadFilter && spread_points > InpMaxSpreadPoints) { reason="spread acima do limite"; return false; }
   if(InpBlockOnForeignPosition && HasForeignPositionOnSymbol()) { reason="existe posicao de outro magic/operador neste simbolo"; return false; }
   if(HasOwnActiveOrder()) { reason="existe ordem propria ainda ativa/aguardando execucao"; return false; }

   ulong own_ticket=0;
   if(GetOwnPosition(own_ticket)) { reason="ja existe posicao propria aberta"; return false; }

   ulong now = NowMs();
   if(now - g_last_entry_tick_ms < (ulong)MathMax(InpCooldownMs, InpMinEntryGapMs))
   { reason="cooldown entre entradas"; return false; }

   datetime server_now = TimeTradeServer();
   datetime minute_bucket = (datetime)((long)server_now/60*60);
   if(minute_bucket != g_entry_minute_bucket)
   {
      g_entry_minute_bucket = minute_bucket;
      g_entries_this_minute = 0;
   }
   if(InpMaxEntriesPerMinute > 0 && g_entries_this_minute >= InpMaxEntriesPerMinute)
   { reason="limite de entradas por minuto"; return false; }

   if(fast.efficiency < InpMinFastEfficiency || DirectionAgreement(fast, g_signal_direction) < InpMinDirectionalConsistency)
   { reason="qualidade da trajetoria insuficiente"; return false; }
   if(mid.efficiency < InpMinMidRegimeEfficiency || slow.efficiency < InpMinSlowRegimeEfficiency)
   { reason="regime sem eficiencia minima"; return false; }
   return true;
}

bool SendEntry(const int direction)
{
   double volume = NormalizeTradeVolume(CurrentLots());
   if(volume <= 0.0)
   {
      LogRow("ENTRY_BLOCK", "Volume solicitado fora dos limites/step do simbolo", direction, 0.0, InpLots, 0.0);
      return false;
   }

   string margin_reason;
   if(!MarginAvailable(direction, volume, margin_reason))
   {
      LogRow("ENTRY_BLOCK", margin_reason, direction, (direction>0?g_buy_score:g_sell_score));
      return false;
   }

   double sl=0.0, tp=0.0;
   BuildServerStops(direction, sl, tp, volume);
   if(InpRecEnable && !InpServerTP) tp = 0.0; // v1.01: TP vai ao servidor; ao virar cesta e reposicionado para preco medio + alvo
   bool sent = false;
   ulong start_us = GetMicrosecondCount();
   if(direction > 0)
      sent = g_trade.Buy(volume, _Symbol, 0.0, sl, tp, "VantagePulse XAU REC BUY");
   else
      sent = g_trade.Sell(volume, _Symbol, 0.0, sl, tp, "VantagePulse XAU REC SELL");
   ulong latency_us = GetMicrosecondCount() - start_us;
   uint rc = g_trade.ResultRetcode();
   ulong deal_ticket = g_trade.ResultDeal();
   ulong order_ticket = g_trade.ResultOrder();
   bool retcode_done = (rc == TRADE_RETCODE_DONE || rc == TRADE_RETCODE_DONE_PARTIAL);
   bool confirmed = sent && retcode_done && deal_ticket > 0;

   if(confirmed)
   {
      g_last_entry_tick_ms = NowMs();
      g_entries_this_minute++;
      if(InpRecEnable) RecRegisterLeg(1, g_trade.ResultPrice(), g_trade.ResultVolume());
      if(InpLadderEnable) g_lad_idx = (g_lad_idx + 1) % MathMax(1, InpLadderLevels); // sobe por ENTRADA, nunca por perda
      if(order_ticket > 0 && OrderSelect(order_ticket))
      {
         g_pending_order_ticket = order_ticket; // possivel saldo nao executado apos fill parcial
         g_pending_order_started_ms = NowMs();
         g_pending_cancel_attempt_ms = 0;
      }
      double score = (direction > 0) ? g_buy_score : g_sell_score;
      LogRow("ENTRY_CONFIRMED", "deal="+(string)deal_ticket+" ordem="+(string)order_ticket+
             " latency_us="+(string)latency_us+" retcode="+(string)rc,
             direction, score, g_trade.ResultPrice(), g_trade.ResultVolume());
      return true;
   }

   // PLACED significa ordem colocada, nao fill. Monitoramos e cancelamos se ficar ativa.
   if(sent && rc == TRADE_RETCODE_PLACED && order_ticket > 0)
   {
      g_pending_order_ticket = order_ticket;
      g_pending_order_started_ms = NowMs();
      g_pending_cancel_attempt_ms = 0;
      g_last_entry_tick_ms = NowMs();
      LogRow("ENTRY_ORDER_PLACED", "ticket="+(string)order_ticket+" aguardando fill; timeout_ms="+
             (string)InpPlacedOrderTimeoutMs+" latency_us="+(string)latency_us,
             direction, (direction > 0 ? g_buy_score : g_sell_score), g_trade.ResultPrice(), g_trade.ResultVolume());
      return false;
   }

   LogRow("ENTRY_NOT_CONFIRMED", "sent="+(string)sent+" deal="+(string)deal_ticket+
          " retcode="+(string)rc+" "+g_trade.ResultRetcodeDescription()+" latency_us="+(string)latency_us,
          direction, (direction > 0 ? g_buy_score : g_sell_score), g_trade.ResultPrice(), g_trade.ResultVolume());
   g_last_entry_tick_ms = NowMs(); // evita repeticao imediata apos resposta ambigua
   return false;
}

//------------------------------- Painel (LZ Modelo 1) --------------------
// Padrao do projeto: painel via LZPanelM1Host (pausa/fechar tudo/confirmacao continuam do EA, via Handle).
#define PX_PREFIX "VPX_"

bool   g_panel_min = false;
bool   g_panel_built = false;
ulong  g_panel_last_ms = 0;
int    g_last_fast_ticks = 0;

CLZM1Host g_ui;

string Clip(const string t, const int n)
{
   return (StringLen(t) > n) ? StringSubstr(t, 0, n - 1) + "…" : t;
}

void PanelRefresh();

void PanelDestroy()
{
   g_ui.Destroy();
   ObjectsDeleteAll(0, PX_PREFIX);
   g_panel_built = false;
}

void PanelBuild()
{
   if(!InpShowPanel || g_panel_built) return;
   g_ui.SetExternalControl(true);
   g_ui.SetPosition(InpPanelX, InpPanelY);
   g_ui.Init("VANTAGE PULSE REC", "v" + VP_VERSION, (long)InpMagicNumber, (long)InpMagicNumber, InpDeviationPoints);
   g_panel_built = true;
   g_panel_last_ms = 0;
   PanelRefresh();
}

void PanelRefresh()
{
   if(!InpShowPanel) return;
   ulong now_ui = GetTickCount64();
   if(g_panel_built && now_ui - g_panel_last_ms < 200) return;
   g_panel_last_ms = now_ui;
   if(!g_panel_built) { PanelBuild(); return; }

   int bdir = 0, blegs = 0; double bvol = 0.0, bavg = 0.0, bflt = 0.0, bnp = 0.0, bnv = 0.0;
   bool has_pos = GetBasket(bdir, bvol, bavg, blegs, bflt, bnp, bnv);

   string st = "OPERANDO";
   color stc = LZM1_PROFIT;
   if(g_paused) { st = "PAUSADO"; stc = LZM1_WARN; }
   else if(g_daily_loss_locked) { st = "BLOQUEADO"; stc = LZM1_LOSS; }
   else if(g_daily_profit_locked) { st = "META ATINGIDA"; stc = LZM1_GOLD; }
   else if(InpCrashGuardEnable && g_crash_active) { st = "QUEDA LIVRE"; stc = LZM1_LOSS; }
   else if(has_pos && g_rec_level >= 2) { st = "EM RECOVERY"; stc = LZM1_WARN; }
   else if(has_pos) { st = "EM OPERACAO"; stc = C'125,145,255'; }
   else if(!SessionAllowed()) { st = "FORA DA SESSAO"; stc = LZM1_MUTED; }
   string why = g_paused ? "novas entradas suspensas (pernas de recovery continuam)" :
                (g_daily_loss_locked ? "limite de perda diaria" : (g_last_block == "" ? "aguardando sinal" : g_last_block));
   g_ui.SetPaused(g_paused);
   g_ui.SetState(st, stc, why);

   g_ui.BeginModule("TICK SCALPER + RECOVERY");
   if(has_pos)
      g_ui.Row("Posicao", (bdir > 0 ? "COMPRA " : "VENDA ") + DoubleToString(bvol, 2) + " lote", LZM1_WARN);
   else g_ui.Row("Posicao", "SEM POSICAO", LZM1_MUTED);
   if(InpRecEnable)
   {
      if(has_pos)
      {
         double ex = (bdir > 0) ? g_tick.bid : g_tick.ask;
         double bp = (g_point_unit > 0.0) ? bdir * (ex - bavg) / g_point_unit : 0.0;
         g_ui.Row("Cesta", "nivel " + (string)MathMax(1, g_rec_level) + "/" + (string)(1 + MathMax(0, InpRecMaxLevels)) + " | " + (string)blegs + " ordens");
         if(g_pl_floor > 0.0)
            g_ui.Row("Stop gain", "garante " + AccountInfoString(ACCOUNT_CURRENCY) + " " + DoubleToString(g_pl_floor * MoneyPerPoint(bvol), 2) + " | +" + DoubleToString(g_pl_floor, 0), LZM1_PROFIT);
         else
            g_ui.Row("Stop gain", "pico " + DoubleToString(g_pl_peak, 0) + " | aguarda armar", LZM1_MUTED);
         g_ui.Row("Cesta pts", (bp >= 0 ? "+" : "") + DoubleToString(bp, 0) + " | alvo +" + DoubleToString(InpRecTargetPoints, 0), bp >= 0 ? LZM1_PROFIT : LZM1_LOSS);
      }
      else
         g_ui.Row("Recovery", "ligado | passo " + DoubleToString(InpRecStepPoints, 0) + " pts x" + DoubleToString(InpRecMultiplier, 1), LZM1_TEXT);
   }
   else g_ui.Row("Recovery", "DESLIGADO", LZM1_MUTED);
   g_ui.Row("Sinal", "BUY " + DoubleToString(g_buy_score, 0) + " | SELL " + DoubleToString(g_sell_score, 0),
            g_signal_direction > 0 ? LZM1_PROFIT : (g_signal_direction < 0 ? LZM1_LOSS : LZM1_TEXT));
   if(InpLadderEnable)
      g_ui.Row("Escada", (string)((g_lad_idx % MathMax(1, InpLadderLevels)) + 1) + "/" + (string)MathMax(1, InpLadderLevels) + "  prox " + DoubleToString(CurrentLots(), 2) + " lote");
   else
      g_ui.Row("Lote fixo", DoubleToString(InpLots, 2) + " lote");
   {
      string prot = "OFF";
      color pc = LZM1_MUTED;
      if(InpCrashGuardEnable)
      {
         double mlv = MarginLevelPct();
         prot = g_crash_active ? ((g_crash_dir < 0 ? "QUEDA " : "ALTA ") + DoubleToString(g_crash_net_pts, 0) + " pts") : "normal";
         if(mlv > 0.0) prot += " | marg " + DoubleToString(mlv, 0) + "%";
         pc = g_crash_active ? LZM1_LOSS : LZM1_PROFIT;
      }
      g_ui.Row("Protecao", prot, pc);
   }
   g_ui.Row("Stop loss", (InpStopType == VP_STOP_OFF) ? "SEM SL" : "LIGADO", (InpStopType == VP_STOP_OFF) ? LZM1_WARN : LZM1_TEXT);
   g_ui.Refresh();
}

void PanelDisarmIfExpired()
{
   // a confirmacao do FECHAR TUDO (8 s) expira dentro do painel LZ; nada a fazer aqui
}

// Fecha todas as posicoes e cancela as ordens DESTE EA (simbolo + magic). Nao toca em posicoes de outros magics.
int CloseAllOwn(const string why)
{
   int closed = 0, failed = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong t = PositionGetTicket(i);
      if(t == 0 || !PositionSelectByTicket(t)) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if((ulong)PositionGetInteger(POSITION_MAGIC) != InpMagicNumber) continue;
      bool sent = g_trade.PositionClose(t, (ulong)MathMax(0, InpDeviationPoints));
      uint rc = g_trade.ResultRetcode();
      if(sent && (rc == TRADE_RETCODE_DONE || rc == TRADE_RETCODE_DONE_PARTIAL)) closed++;
      else
      {
         failed++;
         LogRow("CLOSE_ALL_FAIL", "ticket=" + (string)t + " retcode=" + (string)rc + " " + g_trade.ResultRetcodeDescription());
      }
   }
   for(int i = OrdersTotal() - 1; i >= 0; i--)
   {
      ulong t = OrderGetTicket(i);
      if(t == 0) continue;
      if(OrderGetString(ORDER_SYMBOL) != _Symbol) continue;
      if((ulong)OrderGetInteger(ORDER_MAGIC) != InpMagicNumber) continue;
      g_trade.OrderDelete(t);
   }
   LogRow("CLOSE_ALL", why + " | fechadas=" + (string)closed + " falhas=" + (string)failed, 0, 0.0, (double)closed, (double)failed);
   return closed;
}

void PanelOnEvent(const int id, const string sparam)
{
   ENUM_LZM1_ACTION a = g_ui.Handle(id, sparam);
   if(a == LZM1_ACT_PAUSE_TOGGLE)
   {
      g_paused = !g_paused;
      LogRow(g_paused ? "PAUSED" : "RESUMED", "botao do painel");
   }
   else if(a == LZM1_ACT_CLOSE_ALL)
   {
      g_paused = true; // apos fechar tudo as entradas ficam suspensas ate o usuario retomar
      CloseAllOwn("botao do painel");
   }
   else if(a == LZM1_ACT_NONE) return;
   g_panel_last_ms = 0;
   PanelRefresh();
}


bool ValidateInputs()
{
   if(InpLots <= 0.0 || InpMagicNumber == 0) return false;
   if(InpCrashGuardEnable && (InpCrashWindowMin < 2 || InpCrashMovePoints <= 0.0 || InpCrashMinEfficiency < 0.0 || InpCrashMinEfficiency > 1.0 || InpCrashCooldownMin < 1)) return false;
   if(InpRecEnable && (InpRecStepPoints <= 0.0 || InpRecMultiplier < 1.0 || InpRecMaxLevels < 0 || InpRecTargetPoints <= 0.0 ||
      InpRecMaxTotalLots < InpLots || (InpRecUseBasketLoss && InpRecBasketLossMoney <= 0.0))) return false;
   if(InpFastWindowMs < 50 || InpMidWindowMs <= InpFastWindowMs || InpSlowWindowMs <= InpMidWindowMs) return false;
   if(InpMinFastTicks < 2 || InpMinMidTicks < InpMinFastTicks) return false;
   if(InpMinFastMovePoints <= 0.0 || InpMinMidMovePoints <= 0.0 || (InpStopType == VP_STOP_POINTS && InpStopPoints <= 0.0) || (InpStopType == VP_STOP_MONEY && InpStopMoney <= 0.0) || (InpUseTimeExit && (InpTimeExitSeconds < 1 || InpTimeExitMinPoints < 0.0)) ||
      InpMaxMidCounterMovePts < 0.0 || InpMaxSlowCounterMovePts < 0.0) return false;
   if(InpMinFastEfficiency < 0.0 || InpMinFastEfficiency > 1.0 ||
      InpMinDirectionalConsistency < 0.0 || InpMinDirectionalConsistency > 1.0) return false;
   if(InpMinSignalScore < 0.0 || InpMinSignalScore > 100.0) return false;
   if(InpPLEnable && (InpPLArm1Points <= 0.0 || InpPLArm2Points <= 0.0 || InpPLArm3Points <= 0.0 || InpPLKeep1Percent <= 0.0 || InpPLKeep2Percent <= 0.0 || InpPLKeep3Percent <= 0.0)) return false;
   if(InpPLBasketEnable && (InpPLBasketArmPoints <= 0.0 || InpPLBasketKeepPercent <= 0.0)) return false;
   if(InpTrailDistancePoints < 0.0 || InpTrailPeakPercent < 0.0) return false;
   if(InpSessionStartHour<0 || InpSessionStartHour>23 || InpSessionEndHour<0 || InpSessionEndHour>23 ||
      InpSessionStartMinute<0 || InpSessionStartMinute>59 || InpSessionEndMinute<0 || InpSessionEndMinute>59) return false;
   if(InpEodHour<0 || InpEodHour>23 || InpEodMinute<0 || InpEodMinute>59) return false;
   if(InpMaxSpreadPoints <= 0 || InpDeviationPoints < 0 ||
      InpPlacedOrderTimeoutMs < 250 || InpDiagnosticEveryMs < 0) return false;
   return true;
}

int OnInit()
{
   if(!ValidateInputs())
   {
      Print("[VantagePulse] Inputs invalidos. Revise janelas, limites e, se o stop estiver ligado, a distancia do stop.");
      return INIT_PARAMETERS_INCORRECT;
   }

   g_point_unit = PointUnit();
   { string su=_Symbol; StringToUpper(su); if(StringFind(su,"XAU")<0 && StringFind(su,"GOLD")<0) Print("[VantagePulse] AVISO: EA calibrado para XAUUSD; simbolo atual=",_Symbol); }
   if(g_point_unit <= 0.0) return INIT_FAILED;
   if(!SymbolSelect(_Symbol, true)) return INIT_FAILED;

   g_trade.SetExpertMagicNumber(InpMagicNumber);
   g_trade.SetDeviationInPoints((ulong)InpDeviationPoints);
   if(!g_trade.SetTypeFillingBySymbol(_Symbol))
   {
      Print("[VantagePulse] Nao foi possivel determinar o modo de preenchimento do simbolo.");
      return INIT_FAILED;
   }
   g_trade.SetAsyncMode(false);
   g_trade.SetMarginMode();
   g_mod.SetExpertMagicNumber(InpMagicNumber);
   g_mod.SetMarginMode();
   g_mod.SetAsyncMode(true);
   g_mod.LogLevel(LOG_LEVEL_ERRORS);
   g_trade.LogLevel(LOG_LEVEL_ERRORS);

   OpenTelemetry();
   RefreshDailyPnl(true);
   string reason;
   bool allowed = IsTradePermitted(reason);
   LogRow("INITIALIZED", "VantagePulse XAUUSD REC v"+VP_VERSION+" recovery="+(string)InpRecEnable+" crash_guard="+(string)InpCrashGuardEnable+" margin_guard="+(string)InpMarginGuardEnable+" trava="+(string)InpPLEnable+" trava_cesta="+(string)InpPLBasketEnable+" tp_servidor="+(string)(InpServerTP && !InpVirtualStops)+" stop_gain_servidor="+(string)(InpServerLock && !InpVirtualStops)+" point_unit="+Number(g_point_unit,4)+
          " tick_size="+Number(TickSizePrice(),_Digits)+" trade_allowed="+(string)allowed+" "+reason);

   g_panel_min = InpPanelStartMinimized;
   PanelBuild();
   EventSetMillisecondTimer(250);
   return INIT_SUCCEEDED;
}

void OnDeinit(const int reason)
{
   EventKillTimer();
   CancelOwnOrdersOnDeinit();
   LogRow("DEINITIALIZED", "reason="+(string)reason);
   CloseTelemetry();
   PanelDestroy();
}

void OnTick()
{
   if(MQLInfoInteger(MQL_VISUAL_MODE))   // botoes do painel no tester visual
   {
      string lzc = g_ui.TesterClick();
      long lzl = 0; double lzd = 0.0;
      if(lzc != "") OnChartEvent(CHARTEVENT_OBJECT_CLICK, lzl, lzd, lzc);
   }
   if(!SymbolInfoTick(_Symbol, g_tick)) return;
   if(g_tick.bid <= 0.0 || g_tick.ask <= 0.0 || g_tick.ask < g_tick.bid) return;
   PushTick(g_tick);
   CrashUpdate();

   SWindowStats fast, mid, slow;
   CalculateSignals(fast, mid, slow);
   RefreshDailyPnl(false);
   ManagePendingEntryOrder();

   ulong own_ticket=0;
   bool has_own = GetOwnPosition(own_ticket);
   double opposing_score = 0.0;
   if(has_own && PositionSelectByTicket(own_ticket))
   {
      long type = PositionGetInteger(POSITION_TYPE);
      opposing_score = (type == POSITION_TYPE_BUY) ? g_sell_score : g_buy_score;
   }
   MarginGuard();
   ManageOwnPosition(opposing_score);
   ManageRecovery();

   string block_reason;
   if(g_signal_direction != 0)
   {
      if(EntryConditions(block_reason, fast, mid, slow))
      {
         g_last_block = "";
         SendEntry(g_signal_direction);
      }
      else
      {
         if(block_reason != g_last_block)
         {
            if(InpVerboseBlocks) LogRow("ENTRY_BLOCK", block_reason, g_signal_direction,
                                        (g_signal_direction>0?g_buy_score:g_sell_score));
            g_last_block = block_reason;
         }
      }
   }
   else
   {
      g_last_block = "sem sinal qualificado";
   }

   LogSignalDiagnostics(fast, mid, slow);
   g_last_fast_ticks = fast.ticks;
   PanelRefresh();
   FlushTelemetry();
}

void OnTimer()
{
   RefreshDailyPnl(false);
   PanelDisarmIfExpired();
   PanelRefresh();
   FlushTelemetry();
}

void OnTradeTransaction(const MqlTradeTransaction &trans,
                        const MqlTradeRequest &request,
                        const MqlTradeResult &result)
{
   if(trans.type == TRADE_TRANSACTION_REQUEST && request.action == TRADE_ACTION_SLTP && request.symbol == _Symbol &&
      request.magic == InpMagicNumber && result.retcode != TRADE_RETCODE_DONE && result.retcode != TRADE_RETCODE_NO_CHANGES)
   {
      LogRow("SERVER_STOP_REJECTED", "ticket=" + (string)request.position + " sl=" + Number(request.sl, _Digits) + " tp=" + Number(request.tp, _Digits) + " retcode=" + (string)result.retcode + " " + result.comment);
      return;
   }
   if(trans.type != TRADE_TRANSACTION_DEAL_ADD || trans.deal == 0) return;
   if(!HistoryDealSelect(trans.deal)) return;
   if(HistoryDealGetString(trans.deal, DEAL_SYMBOL) != _Symbol) return;
   if((ulong)HistoryDealGetInteger(trans.deal, DEAL_MAGIC) != InpMagicNumber) return;

   long entry = HistoryDealGetInteger(trans.deal, DEAL_ENTRY);
   double profit = HistoryDealGetDouble(trans.deal, DEAL_PROFIT);
   long dreason = HistoryDealGetInteger(trans.deal, DEAL_REASON);
   if(entry == DEAL_ENTRY_OUT && (dreason == DEAL_REASON_TP || dreason == DEAL_REASON_SL || dreason == DEAL_REASON_SO))
   {
      g_last_entry_tick_ms = NowMs(); // mesmo intervalo de reentrada das saidas do EA
      LogRow("EXIT_SERVER", string(dreason == DEAL_REASON_TP ? "TP" : (dreason == DEAL_REASON_SL ? "STOP_GAIN/STOP" : "STOP_OUT")) + " deal=" + (string)trans.deal + " lucro=" + Number(profit) + " pico=" + Number(g_pl_peak) + " piso=" + Number(g_pl_floor), 0, 0.0, trans.price, trans.volume);
   }
   double commission = HistoryDealGetDouble(trans.deal, DEAL_COMMISSION);
   double fee = HistoryDealGetDouble(trans.deal, DEAL_FEE);
   double swap = HistoryDealGetDouble(trans.deal, DEAL_SWAP);
   LogRow("DEAL_TRANSACTION", "deal="+(string)trans.deal+" entry="+(string)entry+
          " profit="+Number(profit)+" commission="+Number(commission)+" fee="+Number(fee)+" swap="+Number(swap),
          0, 0.0, trans.price, trans.volume);
}
//+------------------------------------------------------------------+

void OnChartEvent(const int id, const long &lparam, const double &dparam, const string &sparam)
{
   PanelOnEvent(id, sparam);
}
