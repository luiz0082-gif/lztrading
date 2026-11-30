//+------------------------------------------------------------------+
//|                                              ApexFlow_Scalper.mq5 |
//|  ApexFlow Scalper v1.05 - scalping seletivo por momentum de ticks|
//|  Lote fixo, SEM Stop Loss de preco (SL existe, desligado), scaling|
//|  somente sobre posicao anterior ja em lucro. Doc: docs/ApexFlow_Scalper.md
//|                                                                  |
//|  Fluxo por tick (tudo em OnTick, sem timer, sem esperar candle): |
//|   tick -> buffer -> registro de posicoes -> SAIDAS (independem de|
//|   sinal) -> RiskGuard + Regime -> Sinal -> CanOpenNew -> ordem.  |
//|                                                                  |
//|  HISTORICO: v1.00 implementacao da spec | v1.01 breaker nao arma em  |
//|  mercado fechado (10018) | v1.02 painel/TP$ com P/L liquido (comissao)|
//|  v1.03 telemetria: DEAL_OUT real, 10036 nao e erro, backoff ao fechar,|
//|  BLOCK sem repeticao quando so o numero muda                         |
//|  v1.04 limite diario so conta o P/L GERADO HOJE (fechado hoje + aberto|
//|  de posicoes abertas hoje); novo teto de perda flutuante TOTAL aberta |
//|  v1.05 filtro opcional 'vela esticada contra' (InpUseCandleFilter)    |
//|  RISCO REAL: sem SL, a exposicao fica aberta ate TP/trailing/    |
//|  tempo/desvio (opt-in). Gap, queda de conexao, margem e evento   |
//|  macro nao sao cobertos por stop. Ver docs/ApexFlow_Scalper.md.  |
//+------------------------------------------------------------------+
#property copyright "LZ Trading"
#property version   "1.05"   // = AFS_VERSION (painel, log INIT e CSV mostram a mesma versao)
#property strict
#property description "ApexFlow Scalper v1.05 - momentum de ticks, lote fixo, sem SL, scaling-in so sobre lucro"

#include <Trade\Trade.mqh>
#include <LZ\LZPanel.mqh>

#define AFS_NAME      "ApexFlow Scalper"
#define AFS_VERSION   "v1.05"
#define AFS_SCHEMA    1
#define AFS_BUF       128
#define AFS_MAXPOS    16

//==================================================================
// INPUTS (ordem padrao docs/INPUTS.md)
//==================================================================
input group "══════ 01 | IDENTIFICAÇÃO ══════"
input long   InpMagic               = 26102101;     // Magic number (nao colide com os EAs do projeto)
input string InpComment             = "AFS";        // Comentario das ordens

input group "══════ 03 | SINAL (momentum de ticks) ══════"
input int    InpTicksConfirm        = 4;            // Ticks consecutivos na mesma direcao (mudancas de preco)
input double InpThresholdVel        = 20.0;         // Velocidade minima (pontos por segundo) na sequencia
input int    InpSignalMaxWindowMs   = 1500;         // Janela maxima da sequencia (ms) - nao perseguir sequencia lenta/antiga
input bool   InpUseCandleFilter     = false;        // Bloqueia entrada quando a vela M1 atual ja esticou CONTRA a direcao (testado em 99 mil sinais: sem efeito mensuravel; desligado)
input double InpCandleAgainstATR    = 0.5;          // Esticada maxima contra a entrada, em multiplos do ATR M1 (so se o filtro estiver ligado)

input group "══════ 04 | FILTROS DE REGIME ══════"
input bool   InpUseSpreadFilter     = true;         // Filtro de spread
input int    InpMaxSpreadPts        = 30;           // Spread maximo (pontos)
input bool   InpUseATRFilter        = true;         // Filtro de volatilidade (ATR M1)
input int    InpATRPeriod           = 14;           // Periodo do ATR M1
input double InpATRMinPts           = 15.0;         // ATR M1 minimo (pontos)
input double InpATRMaxPts           = 80.0;         // ATR M1 maximo (pontos)
input bool   InpUseNewsFilter       = false;        // Bloqueio por noticia de alto impacto (calendario MQL5; nao funciona no tester)
input string InpNewsCurrencies      = "USD";        // Moedas monitoradas (separadas por virgula)
input int    InpNewsMinBefore       = 15;           // Minutos de bloqueio antes do evento
input int    InpNewsMinAfter        = 15;           // Minutos de bloqueio depois do evento

input group "══════ 05 | HORÁRIOS E SESSÕES (hora do servidor) ══════"
input bool   InpUseTimeFilter       = false;        // Restringe a uma janela de horario
input int    InpStartHour           = 8;            // Inicio - hora
input int    InpStartMin            = 0;            // Inicio - minuto
input int    InpEndHour             = 20;           // Fim - hora
input int    InpEndMin              = 0;            // Fim - minuto
input bool   InpUseSessionEdge      = true;         // Bloqueia primeiros/ultimos minutos de cada sessao do simbolo (indices)
input int    InpSkipOpenMin         = 3;            // Minutos bloqueados apos a abertura da sessao
input int    InpSkipCloseMin        = 3;            // Minutos bloqueados antes do fechamento da sessao

input group "══════ 06 | EXECUÇÃO ══════"
input int    InpSlippagePts         = 15;           // Slippage tolerado (pontos)
input int    InpMaxConsecErrors     = 5;            // Circuit breaker: erros de envio consecutivos que bloqueiam entradas
input int    InpErrorBackoffMs      = 1000;         // Espera apos erro de envio (ms)
input bool   InpSendBrokerTP        = true;         // Envia TP em pontos junto com a ordem (protege se o terminal cair)

input group "══════ 07 | GESTÃO DE RISCO ══════"
input double InpLotFixed            = 0.01;         // Lote fixo por ordem (sem progressao)
input int    InpMaxPosPerDir        = 3;            // Teto de posicoes na mesma direcao (por simbolo)
input bool   InpUseAccountCap       = true;         // Teto de posicoes de TODOS os simbolos com este magic
input int    InpAccountCapPos       = 12;           // Teto total de posicoes (conta, mesmo magic)
input bool   InpUseDeviationExit    = false;        // Saida por desvio maximo (equivale a stop; desligada por padrao)
input int    InpDeviationPts        = 200;          // Fecha se a posicao estiver contra alem de (pontos)

input group "══════ 08 | STOP LOSS (desativado) ══════"
input bool   InpUseStopLoss         = false;        // Usar Stop Loss de preco (NAO usar sem decisao explicita)
input int    InpStopLossPts         = 300;          // Distancia do SL (pontos), se ativado

input group "══════ 09 | PROFIT / ALVO ══════"
input bool   InpUseTPPoints         = true;         // TP em pontos
input int    InpTPPts               = 80;           // TP (pontos)
input bool   InpUseTPMoney          = false;        // TP em dinheiro (o primeiro que bater fecha)
input double InpTPMoney             = 1.50;         // TP por posicao (moeda da conta)
input bool   InpUseTimeExit         = false;        // Saida por tempo (fecha no que estiver)
input int    InpMaxSeconds          = 720;          // Tempo maximo da posicao (segundos)

input group "══════ 10 | GERENCIAMENTO DE POSIÇÃO ══════"
input int    InpScaleMarginPts      = 2;            // Margem sobre 2x spread para liberar scaling-in (pontos)
input int    InpCooldownMs          = 300;          // Cooldown entre entradas (ms)
input int    InpMaxOrdersPerBar     = 3;            // Maximo de ordens por vela M1
input bool   InpUseTrailing         = false;        // Trailing virtual (fecha a mercado ao tocar)
input int    InpTrailStartPts       = 40;           // Lucro que ativa o trailing (pontos)
input int    InpTrailStepPts        = 10;           // Passo minimo de avanco do trailing (pontos)
input int    InpTrailDistPts        = 25;           // Distancia do trailing atras do pico (pontos)

input group "══════ 11 | LIMITES DIÁRIOS (bloqueiam só novas entradas) ══════"
input bool   InpUseDailyGoal        = false;        // Meta diaria
input double InpDailyGoalMoney      = 20.0;         // Meta diaria (moeda); ao bater, para de abrir
input bool   InpUseDailyLoss        = true;         // Limite de perda diaria
input double InpDailyLossMoney      = 30.0;         // Perda diaria maxima (moeda): fechado hoje + flutuante das posicoes abertas HOJE; ao bater, para de abrir (nunca fecha a forca)
input bool   InpUseOpenLossCap      = true;         // Teto de perda flutuante TOTAL (todas as posicoes abertas, de qualquer dia)
input double InpOpenLossCapMoney    = 100.0;        // Perda flutuante total maxima (moeda); ao bater, para de abrir (nunca fecha a forca)

input group "══════ 12 | PAINEL ══════"
input bool   InpShowPanel           = true;         // Exibir painel
input int    InpPanelX              = 10;           // Posicao X (px)
input int    InpPanelY              = 20;           // Posicao Y (px)
input int    InpPanelScale          = 100;          // Escala (%)
input bool   InpClearChart          = true;         // Limpa objetos do grafico ao anexar

input group "══════ 13 | TELEMETRIA / CSV / LOGS ══════"
input int    InpLogLevel            = 2;            // 0=erros, 1=eventos, 2=decisoes e bloqueios
input bool   InpUseCsv              = true;         // CSV de eventos (MQL5/Files)

//==================================================================
// TIPOS
//==================================================================
struct SAfsTick { long msc; double bid; double ask; };

struct SAfsPos
{
   ulong    ticket;
   int      dir;          // +1 buy, -1 sell
   long     mscOpen;
   datetime tOpen;
   double   pOpen;
   double   vol;
   double   profitPts;
   double   profitMoney;    // liquido: lucro + swap + comissao/taxa ja cobradas
   double   commission;     // comissao + taxa da entrada (deal IN), negativa
   bool     commKnown;
   bool     trailOn;
   double   peakPts;
   double   stepPeakPts;
   double   trailStopPts;
   long     closeBackoffUntil;   // GetTickCount64 ate o qual nao tenta fechar de novo
};

//==================================================================
// GLOBAIS
//==================================================================
string   g_sym;
double   g_point;
int      g_digits;
double   g_vol;
CTrade   g_trade;
CLZPanel g_panel;

SAfsTick g_buf[AFS_BUF];
int      g_bufN    = 0;      // quantidade valida
int      g_bufHead = -1;     // indice do mais novo

SAfsPos  g_pos[AFS_MAXPOS];
int      g_posN = 0;

int      g_atrH = INVALID_HANDLE;
double   g_atrPts = 0.0;
datetime g_atrBar = 0;

long     g_lastEntryMsc = 0;
long     g_errorUntilMsc = 0;
int      g_consecErrors = 0;
bool     g_breaker = false;

datetime g_barTime = 0;
int      g_ordersThisBar = 0;

double   g_dayClosed = 0.0;
double   g_dayFloat = 0.0;     // flutuante das posicoes abertas HOJE (entra no limite diario)
double   g_openFloat = 0.0;    // flutuante de TODAS as posicoes abertas (teto de exposicao)
datetime g_dayStart = 0;
bool     g_histDirty = true;
long     g_histMsc = 0;

bool     g_newsBlock = false;
string   g_newsInfo = "";
long     g_newsCheckMsc = 0;
bool     g_newsWarned = false;

string   g_blockReason = "INIT";   // motivo atual de estar parado
string   g_lastLoggedReason = "";
string   g_lastEvent = "-";
string   g_signalTxt = "-";
int      g_signalDir = 0;
double   g_signalVel = 0.0;
int      g_signalCnt = 0;

long     g_panelMsc = 0;
string   g_csvFile;
int      g_nEntries = 0, g_nExits = 0;

// regimes (para o painel)
bool     g_okSpread = true, g_okTime = true, g_okEdge = true, g_okATR = true, g_okNews = true;
double   g_spreadPts = 0.0;

//==================================================================
// LOG / CSV
//==================================================================
void Log(const int lvl, const string msg)
{
   if(lvl <= InpLogLevel) Print("[AFS] ", msg);
}

void CsvEvent(const string ev, const int dir, const ulong ticket, const double price, const double vol,
              const double pPts, const double pMoney, const string reason, const int retcode, const string detail)
{
   g_lastEvent = ev + (reason != "" ? " " + reason : "");
   if(!InpUseCsv) return;
   int h = FileOpen(g_csvFile, FILE_READ | FILE_WRITE | FILE_CSV | FILE_SHARE_READ | FILE_ANSI, ';');
   if(h == INVALID_HANDLE) return;
   if(FileSize(h) == 0)
      FileWrite(h, "schema", "ts_server", "event", "symbol", "dir", "ticket", "price", "volume",
                "profit_pts", "profit_money", "spread_pts", "atr_pts", "reason", "retcode", "detail");
   FileSeek(h, 0, SEEK_END);
   FileWrite(h, AFS_SCHEMA, TimeToString(TimeCurrent(), TIME_DATE | TIME_SECONDS), ev, g_sym,
             dir, (long)ticket, DoubleToString(price, g_digits), DoubleToString(vol, 2),
             DoubleToString(pPts, 1), DoubleToString(pMoney, 2), DoubleToString(g_spreadPts, 1),
             DoubleToString(g_atrPts, 1), reason, retcode, detail);
   FileClose(h);
}

//==================================================================
// UTIL
//==================================================================
double NormVol(const double v)
{
   double step = SymbolInfoDouble(g_sym, SYMBOL_VOLUME_STEP);
   double mn   = SymbolInfoDouble(g_sym, SYMBOL_VOLUME_MIN);
   double mx   = SymbolInfoDouble(g_sym, SYMBOL_VOLUME_MAX);
   if(step <= 0) step = 0.01;
   double r = MathFloor(v / step + 1e-9) * step;
   r = MathMax(mn, MathMin(mx, r));
   return NormalizeDouble(r, 8);
}

double NormPrice(const double p)
{
   double ts = SymbolInfoDouble(g_sym, SYMBOL_TRADE_TICK_SIZE);
   if(ts <= 0) ts = g_point;
   return NormalizeDouble(MathRound(p / ts) * ts, g_digits);
}

string GvPk(const ulong t) { return "AFS_" + IntegerToString(InpMagic) + "_" + (string)t + "_pk"; }
string GvSt(const ulong t) { return "AFS_" + IntegerToString(InpMagic) + "_" + (string)t + "_st"; }
string GvSp(const ulong t) { return "AFS_" + IntegerToString(InpMagic) + "_" + (string)t + "_sp"; }

int FindPos(const ulong t)
{
   for(int i = 0; i < g_posN; i++) if(g_pos[i].ticket == t) return i;
   return -1;
}

int CountDir(const int dir)
{
   int c = 0;
   for(int i = 0; i < g_posN; i++) if(g_pos[i].dir == dir) c++;
   return c;
}

//==================================================================
// CTickBuffer
//==================================================================
void BufAdd(const MqlTick &t)
{
   if(g_bufHead >= 0 && g_buf[g_bufHead].msc == t.time_msc &&
      g_buf[g_bufHead].bid == t.bid && g_buf[g_bufHead].ask == t.ask) return;
   g_bufHead = (g_bufHead + 1) % AFS_BUF;
   g_buf[g_bufHead].msc = t.time_msc;
   g_buf[g_bufHead].bid = t.bid;
   g_buf[g_bufHead].ask = t.ask;
   if(g_bufN < AFS_BUF) g_bufN++;
}

//==================================================================
// CSignalEngine: sequencia de mudancas de bid na mesma direcao
//==================================================================
// retorna +1 / -1 / 0. Preenche contagem e velocidade (pts/s)
int DetectSignal(int &cnt, double &velPtsSec)
{
   cnt = 0; velPtsSec = 0.0;
   if(g_bufN < 2) return 0;
   int idx = g_bufHead;
   double newest = g_buf[idx].bid;
   long   newestMsc = g_buf[idx].msc;
   double ref = newest;           // ultimo preco distinto (indo para tras)
   long   refMsc = newestMsc;
   int dir = 0;
   for(int k = 1; k < g_bufN; k++)
   {
      int j = (g_bufHead - k + AFS_BUF) % AFS_BUF;
      double p = g_buf[j].bid;
      if(p == ref) continue;                       // tick sem mudanca de bid nao conta nem quebra
      int d = (ref > p) ? +1 : -1;                 // ref mais novo > p mais antigo => alta
      if(dir == 0) dir = d;
      else if(d != dir) break;                     // reversao encerra a sequencia
      cnt++;
      ref = p; refMsc = g_buf[j].msc;
      if(newestMsc - refMsc > InpSignalMaxWindowMs) { cnt--; break; }
      if(cnt >= InpTicksConfirm) break;
   }
   if(cnt < InpTicksConfirm || dir == 0) return 0;
   double el = (double)MathMax(1, (long)(newestMsc - refMsc)) / 1000.0;
   velPtsSec = MathAbs(newest - ref) / g_point / el;
   if(velPtsSec < InpThresholdVel) return 0;
   return dir;
}

//==================================================================
// CRegimeFilter
//==================================================================
void RefreshATR()
{
   if((!InpUseATRFilter && !InpUseCandleFilter) || g_atrH == INVALID_HANDLE) return;
   datetime bar = iTime(g_sym, PERIOD_M1, 0);
   if(bar == g_atrBar && g_atrPts > 0) return;
   double b[1];
   if(CopyBuffer(g_atrH, 0, 1, 1, b) == 1 && b[0] > 0)
   {
      g_atrPts = b[0] / g_point;
      g_atrBar = bar;
   }
}

bool SessionEdgeBlocked(const datetime now)
{
   if(!InpUseSessionEdge) return false;
   MqlDateTime dt; TimeToStruct(now, dt);
   int secNow = dt.hour * 3600 + dt.min * 60 + dt.sec;
   for(uint i = 0; i < 10; i++)
   {
      datetime from, to;
      if(!SymbolInfoSessionTrade(g_sym, (ENUM_DAY_OF_WEEK)dt.day_of_week, i, from, to)) break;
      int f = (int)from, t = (int)to;
      if(t <= f) continue;
      if(secNow >= f && secNow < f + InpSkipOpenMin * 60) return true;
      if(secNow >= t - InpSkipCloseMin * 60 && secNow <= t) return true;
   }
   return false;
}

bool TimeWindowOK(const datetime now)
{
   if(!InpUseTimeFilter) return true;
   MqlDateTime dt; TimeToStruct(now, dt);
   int m = dt.hour * 60 + dt.min;
   int a = InpStartHour * 60 + InpStartMin;
   int b = InpEndHour * 60 + InpEndMin;
   if(a == b) return true;
   if(a < b) return (m >= a && m < b);
   return (m >= a || m < b);                       // janela atravessa a meia-noite
}

void RefreshNews(const long nowMsc)
{
   if(!InpUseNewsFilter) { g_newsBlock = false; g_newsInfo = ""; return; }
   if(nowMsc - g_newsCheckMsc < 30000) return;
   g_newsCheckMsc = nowMsc;
   g_newsBlock = false; g_newsInfo = "";
   datetime now = TimeTradeServer();
   datetime from = now - InpNewsMinAfter * 60;
   datetime to   = now + InpNewsMinBefore * 60;
   string cur[];
   int n = StringSplit(InpNewsCurrencies, ',', cur);
   for(int c = 0; c < n; c++)
   {
      string cc = cur[c]; StringTrimLeft(cc); StringTrimRight(cc);
      if(cc == "") continue;
      MqlCalendarValue vals[];
      if(CalendarValueHistory(vals, from, to, NULL, cc) < 0)
      {
         if(!g_newsWarned) { Log(0, "Calendario indisponivel (tester/sem dados): filtro de noticias INATIVO"); g_newsWarned = true; }
         continue;
      }
      for(int i = 0; i < ArraySize(vals); i++)
      {
         MqlCalendarEvent ev;
         if(!CalendarEventById(vals[i].event_id, ev)) continue;
         if(ev.importance != CALENDAR_IMPORTANCE_HIGH) continue;
         g_newsBlock = true;
         g_newsInfo = cc + " " + ev.name + " " + TimeToString(vals[i].time, TIME_MINUTES);
         return;
      }
   }
}

// retorna "" se regime OK; senao o motivo
string RegimeCheck(const MqlTick &tk)
{
   string r = "";
   g_spreadPts = (tk.ask - tk.bid) / g_point;
   g_okSpread = !InpUseSpreadFilter || g_spreadPts <= InpMaxSpreadPts;
   datetime now = TimeCurrent();
   g_okTime = TimeWindowOK(now);
   g_okEdge = !SessionEdgeBlocked(now);
   g_okATR = true;
   if(InpUseATRFilter)
      g_okATR = (g_atrPts > 0) && g_atrPts >= InpATRMinPts && g_atrPts <= InpATRMaxPts;
   RefreshNews(tk.time_msc);
   g_okNews = !g_newsBlock;
   if(!g_okSpread)      r = "SPREAD " + DoubleToString(g_spreadPts, 0) + ">" + IntegerToString(InpMaxSpreadPts);
   else if(!g_okTime)   r = "HORARIO fora da janela";
   else if(!g_okEdge)   r = "BORDA DE SESSAO";
   else if(!g_okATR)    r = (g_atrPts <= 0) ? "ATR indisponivel" : "ATR " + DoubleToString(g_atrPts, 0) + " fora de " + DoubleToString(InpATRMinPts, 0) + "-" + DoubleToString(InpATRMaxPts, 0);
   else if(!g_okNews)   r = "NOTICIA " + g_newsInfo;
   return r;
}

//==================================================================
// CRiskGuard (so bloqueia novas entradas)
//==================================================================
void RefreshDay()
{
   datetime ds = iTime(g_sym, PERIOD_D1, 0);
   if(ds != g_dayStart) { g_dayStart = ds; g_histDirty = true; }
   long nowMsc = (long)GetTickCount64();
   if(g_histDirty || nowMsc - g_histMsc > 5000)
   {
      g_histDirty = false; g_histMsc = nowMsc;
      double s = 0.0;
      if(HistorySelect(g_dayStart, TimeCurrent() + 60))
      {
         int n = HistoryDealsTotal();
         for(int i = 0; i < n; i++)
         {
            ulong tk = HistoryDealGetTicket(i);
            if(tk == 0) continue;
            if(HistoryDealGetInteger(tk, DEAL_MAGIC) != InpMagic) continue;
            long en = HistoryDealGetInteger(tk, DEAL_ENTRY);
            if(en != DEAL_ENTRY_OUT && en != DEAL_ENTRY_INOUT && en != DEAL_ENTRY_OUT_BY) continue;
            s += HistoryDealGetDouble(tk, DEAL_PROFIT) + HistoryDealGetDouble(tk, DEAL_COMMISSION)
               + HistoryDealGetDouble(tk, DEAL_SWAP) + HistoryDealGetDouble(tk, DEAL_FEE);
         }
      }
      g_dayClosed = s;
   }
   double f = 0.0, ft = 0.0;
   for(int i = 0; i < g_posN; i++)
   {
      ft += g_pos[i].profitMoney;
      if(g_pos[i].tOpen >= g_dayStart) f += g_pos[i].profitMoney;
   }
   g_dayFloat = f; g_openFloat = ft;
}

int AccountPositions()
{
   int c = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong t = PositionGetTicket(i);
      if(t == 0) continue;
      if(PositionGetInteger(POSITION_MAGIC) == InpMagic) c++;
   }
   return c;
}

string StableKey(const string r)      // motivo sem digitos: so o numero mudar nao e um bloqueio novo
{
   string k = "";
   for(int i = 0; i < StringLen(r); i++)
   {
      ushort c = StringGetCharacter(r, i);
      if((c >= '0' && c <= '9') || c == '.' || c == '-') { if(StringLen(k) == 0 || StringGetCharacter(k, StringLen(k) - 1) != '#') k += "#"; }
      else k += ShortToString(c);
   }
   return k;
}

string RiskCheck()
{
   if(!TerminalInfoInteger(TERMINAL_TRADE_ALLOWED))  return "AUTOTRADING do terminal OFF";
   if(!MQLInfoInteger(MQL_TRADE_ALLOWED))            return "AutoTrading do EA OFF";
   if(!AccountInfoInteger(ACCOUNT_TRADE_ALLOWED))    return "CONTA sem permissao de trade";
   if(SymbolInfoInteger(g_sym, SYMBOL_TRADE_MODE) != SYMBOL_TRADE_MODE_FULL) return "SIMBOLO sem trade completo";
   if(g_breaker) return "CIRCUIT BREAKER (erros de envio)";
   double pnl = g_dayClosed + g_dayFloat;
   if(InpUseDailyGoal && pnl >= InpDailyGoalMoney)   return "META DIARIA atingida " + DoubleToString(pnl, 2);
   if(InpUseDailyLoss && pnl <= -InpDailyLossMoney)  return "LIMITE DE PERDA DIARIA " + DoubleToString(pnl, 2);
   if(InpUseOpenLossCap && g_openFloat <= -InpOpenLossCapMoney) return "TETO DE PERDA FLUTUANTE TOTAL " + DoubleToString(g_openFloat, 2);
   if(InpUseAccountCap && AccountPositions() >= InpAccountCapPos) return "TETO DE POSICOES DA CONTA";
   return "";
}

//==================================================================
// CPositionManager: registro proprio + CanOpenNew
//==================================================================
void SyncPositions(const MqlTick &tk)
{
   SAfsPos old[AFS_MAXPOS];
   int oldN = g_posN;
   for(int i = 0; i < oldN; i++) old[i] = g_pos[i];
   g_posN = 0;
   for(int i = PositionsTotal() - 1; i >= 0 && g_posN < AFS_MAXPOS; i--)
   {
      ulong t = PositionGetTicket(i);
      if(t == 0) continue;
      if(PositionGetInteger(POSITION_MAGIC) != InpMagic) continue;
      if(PositionGetString(POSITION_SYMBOL) != g_sym) continue;
      SAfsPos p;
      p.ticket = t;
      p.dir = (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY) ? +1 : -1;
      p.mscOpen = PositionGetInteger(POSITION_TIME_MSC);
      p.tOpen = (datetime)PositionGetInteger(POSITION_TIME);
      p.pOpen = PositionGetDouble(POSITION_PRICE_OPEN);
      p.vol = PositionGetDouble(POSITION_VOLUME);
      p.commission = 0.0; p.commKnown = false;
      for(int k = 0; k < oldN; k++)
         if(old[k].ticket == t) { p.commission = old[k].commission; p.commKnown = old[k].commKnown; break; }
      if(!p.commKnown && HistorySelectByPosition(t))        // comissao/taxa do deal de entrada
      {
         for(int h = 0; h < HistoryDealsTotal(); h++)
         {
            ulong dt = HistoryDealGetTicket(h);
            if(dt == 0 || HistoryDealGetInteger(dt, DEAL_ENTRY) != DEAL_ENTRY_IN) continue;
            p.commission = HistoryDealGetDouble(dt, DEAL_COMMISSION) + HistoryDealGetDouble(dt, DEAL_FEE);
            p.commKnown = true; break;
         }
      }
      p.profitMoney = PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP) + p.commission;
      p.profitPts = (p.dir > 0) ? (tk.bid - p.pOpen) / g_point : (p.pOpen - tk.ask) / g_point;
      p.trailOn = false; p.peakPts = 0; p.stepPeakPts = 0; p.trailStopPts = 0; p.closeBackoffUntil = 0;
      bool found = false;
      for(int k = 0; k < oldN; k++)
         if(old[k].ticket == t)
         {
            p.trailOn = old[k].trailOn; p.peakPts = old[k].peakPts;
            p.stepPeakPts = old[k].stepPeakPts; p.trailStopPts = old[k].trailStopPts; p.closeBackoffUntil = old[k].closeBackoffUntil;
            found = true; break;
         }
      if(!found && GlobalVariableCheck(GvSt(t)))      // recarga: recupera estado do trailing
      {
         p.trailOn = true;
         p.peakPts = GlobalVariableGet(GvPk(t));
         p.stepPeakPts = GlobalVariableGet(GvSp(t));
         p.trailStopPts = GlobalVariableGet(GvSt(t));
      }
      g_pos[g_posN++] = p;
   }
   // posicoes que sumiram: limpa GVs
   for(int k = 0; k < oldN; k++)
      if(FindPos(old[k].ticket) < 0)
      {
         GlobalVariableDel(GvPk(old[k].ticket)); GlobalVariableDel(GvSt(old[k].ticket)); GlobalVariableDel(GvSp(old[k].ticket));
         g_histDirty = true;
      }
}

// "" = liberado; senao motivo
string CanOpenNew(const int dir, const MqlTick &tk)
{
   int cnt = CountDir(dir);
   if(cnt >= InpMaxPosPerDir) return "MAX POSICOES na direcao (" + IntegerToString(cnt) + ")";
   if(tk.time_msc - g_lastEntryMsc < InpCooldownMs) return "COOLDOWN";
   if(tk.time_msc < g_errorUntilMsc) return "BACKOFF pos-erro";
   datetime bar = iTime(g_sym, PERIOD_M1, 0);
   if(bar != g_barTime) { g_barTime = bar; g_ordersThisBar = 0; }
   if(g_ordersThisBar >= InpMaxOrdersPerBar) return "MAX ORDENS por vela";
   if(cnt > 0)
   {
      int li = -1;
      for(int i = 0; i < g_posN; i++)
         if(g_pos[i].dir == dir && (li < 0 || g_pos[i].mscOpen > g_pos[li].mscOpen)) li = i;
      double minP = 2.0 * g_spreadPts + InpScaleMarginPts;
      if(g_pos[li].profitPts < minP)
         return "SCALING: ultima em " + DoubleToString(g_pos[li].profitPts, 0) + " < " + DoubleToString(minP, 0) + " pts";
   }
   return "";
}

//==================================================================
// Execution Engine
//==================================================================
bool OpenOrder(const int dir, const MqlTick &tk)
{
   double price = (dir > 0) ? tk.ask : tk.bid;
   ENUM_ORDER_TYPE ot = (dir > 0) ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
   double margin = 0.0;
   if(!OrderCalcMargin(ot, g_sym, g_vol, price, margin) || margin > AccountInfoDouble(ACCOUNT_MARGIN_FREE) * 0.9)
   {
      g_blockReason = "MARGEM insuficiente";
      CsvEvent("BLOCK", dir, 0, price, g_vol, 0, 0, "MARGEM", 0, "free=" + DoubleToString(AccountInfoDouble(ACCOUNT_MARGIN_FREE), 2));
      return false;
   }
   double sl = 0.0, tp = 0.0;
   long stopsLvl = SymbolInfoInteger(g_sym, SYMBOL_TRADE_STOPS_LEVEL);
   long freeze   = SymbolInfoInteger(g_sym, SYMBOL_TRADE_FREEZE_LEVEL);
   long minDist  = (long)MathMax(stopsLvl, freeze) + 1;
   if(InpUseStopLoss && InpStopLossPts > 0)
   {
      long d = (long)MathMax(InpStopLossPts, minDist);
      sl = NormPrice(dir > 0 ? price - d * g_point : price + d * g_point);
   }
   if(InpSendBrokerTP && InpUseTPPoints && InpTPPts > 0)
   {
      long d = (long)MathMax(InpTPPts, minDist);
      tp = NormPrice(dir > 0 ? price + d * g_point : price - d * g_point);
   }
   bool ok = (dir > 0) ? g_trade.Buy(g_vol, g_sym, 0.0, sl, tp, InpComment)
                       : g_trade.Sell(g_vol, g_sym, 0.0, sl, tp, InpComment);
   uint rc = g_trade.ResultRetcode();
   bool done = ok && (rc == TRADE_RETCODE_DONE || rc == TRADE_RETCODE_PLACED || rc == TRADE_RETCODE_DONE_PARTIAL);
   if(done)
   {
      g_consecErrors = 0;
      g_lastEntryMsc = tk.time_msc;
      g_ordersThisBar++; g_nEntries++;
      CsvEvent("ENTRY", dir, g_trade.ResultOrder(), g_trade.ResultPrice(), g_trade.ResultVolume(), 0, 0,
               "vel=" + DoubleToString(g_signalVel, 0) + " n=" + IntegerToString(g_signalCnt), (int)rc,
               "posDir=" + IntegerToString(CountDir(dir) + 1) + " tp=" + DoubleToString(tp, g_digits));
      Log(1, "ENTRY " + (dir > 0 ? "BUY" : "SELL") + " vol=" + DoubleToString(g_vol, 2) + " px=" + DoubleToString(g_trade.ResultPrice(), g_digits)
             + " vel=" + DoubleToString(g_signalVel, 0) + "pts/s ret=" + IntegerToString((int)rc));
      return true;
   }
   // mercado fechado / trade desabilitado nao e falha de execucao: espera 60 s e nao arma o breaker
   if(rc == TRADE_RETCODE_MARKET_CLOSED || rc == TRADE_RETCODE_TRADE_DISABLED || rc == TRADE_RETCODE_CLIENT_DISABLES_AT || rc == TRADE_RETCODE_SERVER_DISABLES_AT)
   {
      g_errorUntilMsc = tk.time_msc + 60000;
      CsvEvent("ORDER_REJECT", dir, 0, price, g_vol, 0, 0, g_trade.ResultRetcodeDescription(), (int)rc, "mercado fechado/trade off: sem breaker");
      Log(2, "Ordem recusada (" + g_trade.ResultRetcodeDescription() + "): aguardando 60 s, breaker NAO armado");
      return false;
   }
   g_consecErrors++;
   g_errorUntilMsc = tk.time_msc + InpErrorBackoffMs;
   CsvEvent("ORDER_ERROR", dir, 0, price, g_vol, 0, 0, g_trade.ResultRetcodeDescription(), (int)rc, "consec=" + IntegerToString(g_consecErrors));
   Log(0, "ORDEM REJEITADA retcode=" + IntegerToString((int)rc) + " " + g_trade.ResultRetcodeDescription() + " (consec " + IntegerToString(g_consecErrors) + ")");
   if(g_consecErrors >= InpMaxConsecErrors && !g_breaker)
   {
      g_breaker = true;
      Log(0, "CIRCUIT BREAKER: entradas bloqueadas; posicoes abertas continuam gerenciadas. Reanexe o EA para rearmar.");
      CsvEvent("BREAKER", dir, 0, price, 0, 0, 0, "erros consecutivos", (int)rc, "");
   }
   return false;
}

//==================================================================
// CExitManager (avalia cada posicao a cada tick; independe de sinal)
//==================================================================
void ClosePos(const int i, const string why)
{
   if((long)GetTickCount64() < g_pos[i].closeBackoffUntil) return;     // evita martelar o servidor a cada tick
   SAfsPos p = g_pos[i];
   if(g_trade.PositionClose(p.ticket, InpSlippagePts))
   {
      CsvEvent("EXIT", p.dir, p.ticket, g_trade.ResultPrice(), p.vol, p.profitPts, p.profitMoney, why, (int)g_trade.ResultRetcode(), "pedido de saida do EA (P/L real em DEAL_OUT)");
      Log(1, "EXIT " + why + " ticket=" + (string)p.ticket + " pts=" + DoubleToString(p.profitPts, 0) + " $=" + DoubleToString(p.profitMoney, 2));
      g_histDirty = true;
      return;
   }
   uint rc = g_trade.ResultRetcode();
   if(rc == TRADE_RETCODE_POSITION_CLOSED)       // o servidor (TP) fechou antes: nao e falha
   {
      g_pos[i].closeBackoffUntil = (long)GetTickCount64() + 2000;
      Log(2, "Posicao " + (string)p.ticket + " ja estava fechada no servidor (" + why + ")");
      g_histDirty = true;
      return;
   }
   g_pos[i].closeBackoffUntil = (long)GetTickCount64() + ((rc == TRADE_RETCODE_MARKET_CLOSED) ? 30000 : 1000);
   Log(0, "FALHA ao fechar " + (string)p.ticket + " (" + why + ") retcode=" + IntegerToString((int)rc) + " " + g_trade.ResultRetcodeDescription());
   CsvEvent("EXIT_ERROR", p.dir, p.ticket, 0, p.vol, p.profitPts, p.profitMoney, why, (int)rc, g_trade.ResultRetcodeDescription());
}

void ManageExits(const MqlTick &tk)
{
   for(int i = 0; i < g_posN; i++)
   {
      string why = "";
      if(InpUseTPPoints && g_pos[i].profitPts >= InpTPPts) why = "TP_PTS";
      else if(InpUseTPMoney && g_pos[i].profitMoney >= InpTPMoney) why = "TP_MONEY";

      if(why == "" && InpUseTrailing)
      {
         if(!g_pos[i].trailOn && g_pos[i].profitPts >= InpTrailStartPts)
         {
            g_pos[i].trailOn = true;
            g_pos[i].peakPts = g_pos[i].stepPeakPts = g_pos[i].profitPts;
            g_pos[i].trailStopPts = g_pos[i].peakPts - InpTrailDistPts;
            GlobalVariableSet(GvPk(g_pos[i].ticket), g_pos[i].peakPts);
            GlobalVariableSet(GvSp(g_pos[i].ticket), g_pos[i].stepPeakPts);
            GlobalVariableSet(GvSt(g_pos[i].ticket), g_pos[i].trailStopPts);
            Log(2, "TRAIL ON " + (string)g_pos[i].ticket + " stop=" + DoubleToString(g_pos[i].trailStopPts, 0));
         }
         else if(g_pos[i].trailOn)
         {
            if(g_pos[i].profitPts > g_pos[i].peakPts) g_pos[i].peakPts = g_pos[i].profitPts;
            if(g_pos[i].peakPts - g_pos[i].stepPeakPts >= InpTrailStepPts)
            {
               g_pos[i].stepPeakPts = g_pos[i].peakPts;
               g_pos[i].trailStopPts = g_pos[i].peakPts - InpTrailDistPts;
               GlobalVariableSet(GvPk(g_pos[i].ticket), g_pos[i].peakPts);
               GlobalVariableSet(GvSp(g_pos[i].ticket), g_pos[i].stepPeakPts);
               GlobalVariableSet(GvSt(g_pos[i].ticket), g_pos[i].trailStopPts);
            }
            if(g_pos[i].profitPts <= g_pos[i].trailStopPts) why = "TRAILING";
         }
      }
      if(why == "" && InpUseTimeExit && (TimeCurrent() - g_pos[i].tOpen) >= InpMaxSeconds) why = "TEMPO";
      if(why == "" && InpUseDeviationExit && g_pos[i].profitPts <= -InpDeviationPts) why = "DESVIO";
      if(why != "") ClosePos(i, why);
   }
}

//==================================================================
// Interface (padrao LZPanel)
//==================================================================
void DrawPanel(const MqlTick &tk)
{
   if(!InpShowPanel) return;
   color stClr = LZ_PROFIT; string st = "ARMADO";
   if(g_blockReason != "") { stClr = LZ_WARN; st = "BLOQUEADO"; }
   if(g_breaker) { stClr = LZ_LOSS; st = "BREAKER"; }
   g_panel.Begin();
   g_panel.HeaderEx(AFS_NAME, g_sym + " | tick/M1 | magic " + IntegerToString(InpMagic) + " | " + AFS_VERSION,
                    st, stClr, (g_posN > 0 ? "EM POSICAO" : "FLAT"), (g_posN > 0 ? LZ_INFO : LZ_MUTED),
                    TimeToString(TimeCurrent(), TIME_SECONDS) + " | " + TimeToString(TimeLocal(), TIME_SECONDS), stClr);
   if(!g_panel.Expanded()) { g_panel.End(); return; }
   g_panel.StripHero("MOTOR", g_blockReason == "" ? "OPERANDO - aguardando sinal" : g_blockReason,
                     g_blockReason == "" ? LZ_PROFIT : LZ_WARN);
   double fl = 0.0;
   for(int i = 0; i < g_posN; i++) fl += g_pos[i].profitMoney;
   double dayNet = g_dayClosed + fl;
   g_panel.Hero("LUCRO / PERDA DO DIA (liquido)", DoubleToString(dayNet, 2), dayNet >= 0 ? LZ_PROFIT : LZ_LOSS,
                "fechado " + DoubleToString(g_dayClosed, 2) + " | aberto " + DoubleToString(fl, 2), fl >= 0 ? LZ_PROFIT : LZ_LOSS);
   g_panel.Section("FILTROS DE REGIME");
   g_panel.ChipBegin();
   g_panel.ChipFlow("SPREAD " + DoubleToString(g_spreadPts, 0), g_okSpread ? LZ_PROFIT : LZ_LOSS);
   g_panel.ChipFlow("HORARIO", g_okTime ? LZ_PROFIT : (InpUseTimeFilter ? LZ_LOSS : LZ_MUTED));
   g_panel.ChipFlow("SESSAO", g_okEdge ? LZ_PROFIT : LZ_LOSS);
   g_panel.ChipFlow("ATR " + DoubleToString(g_atrPts, 0), g_okATR ? LZ_PROFIT : LZ_LOSS);
   g_panel.ChipFlow("NEWS", InpUseNewsFilter ? (g_okNews ? LZ_PROFIT : LZ_LOSS) : LZ_MUTED);
   g_panel.ChipEnd();
   g_panel.Section("SINAL");
   g_panel.KV("Momentum", g_signalTxt, g_signalDir == 0 ? LZ_MUTED : (g_signalDir > 0 ? LZ_ACCENT : LZ_SELL));
   g_panel.KV("Ultimo evento", g_lastEvent, LZ_TEXT);
   g_panel.Section("POSICOES (pilha de scaling-in)");
   if(g_posN == 0) g_panel.KV("-", "nenhuma", LZ_MUTED);
   for(int i = 0; i < g_posN && i < 6; i++)
      g_panel.KV((g_pos[i].dir > 0 ? "BUY  " : "SELL ") + (string)g_pos[i].ticket,
                 DoubleToString(g_pos[i].profitPts, 0) + " pts  " + DoubleToString(g_pos[i].profitMoney, 2),
                 g_pos[i].profitMoney >= 0 ? LZ_PROFIT : LZ_LOSS);
   g_panel.Section("RESULTADO DO DIA");
   double pnl = g_dayClosed + g_dayFloat;
   g_panel.KV("P/L do dia (limite)", DoubleToString(pnl, 2), pnl >= 0 ? LZ_PROFIT : LZ_LOSS);
   g_panel.KV("Meta", InpUseDailyGoal ? DoubleToString(InpDailyGoalMoney, 2) : "desligada", LZ_GOLD);
   g_panel.KV("Perda maxima do dia", InpUseDailyLoss ? DoubleToString(-InpDailyLossMoney, 2) : "desligada", LZ_LOSS);
   g_panel.KV("Flutuante total / teto", DoubleToString(g_openFloat, 2) + " / " + (InpUseOpenLossCap ? DoubleToString(-InpOpenLossCapMoney, 2) : "desligado"),
              g_openFloat >= 0 ? LZ_PROFIT : LZ_LOSS);
   g_panel.KV("Entradas / saidas", IntegerToString(g_nEntries) + " / " + IntegerToString(g_nExits), LZ_TEXT);
   g_panel.KV("Stop Loss", InpUseStopLoss ? "ATIVO" : "DESLIGADO (sem SL)", InpUseStopLoss ? LZ_PROFIT : LZ_WARN);
   g_panel.End();
}

//==================================================================
// EVENTOS
//==================================================================
void DumpInputs()
{
   Log(1, "INIT " + AFS_NAME + " " + AFS_VERSION + " sym=" + g_sym + " magic=" + IntegerToString(InpMagic) + " acct=" + (string)AccountInfoInteger(ACCOUNT_LOGIN)
          + " server=" + AccountInfoString(ACCOUNT_SERVER) + " point=" + DoubleToString(g_point, g_digits) + " lot=" + DoubleToString(g_vol, 2));
   Log(1, "03 SINAL: candleFilter=" + (string)InpUseCandleFilter + "/" + DoubleToString(InpCandleAgainstATR, 2) + " ticks=" + IntegerToString(InpTicksConfirm) + " vel>=" + DoubleToString(InpThresholdVel, 1) + "pts/s janela<=" + IntegerToString(InpSignalMaxWindowMs) + "ms");
   Log(1, "04 FILTROS: spread " + (string)InpUseSpreadFilter + "<=" + IntegerToString(InpMaxSpreadPts) + " | ATR " + (string)InpUseATRFilter + " " + DoubleToString(InpATRMinPts, 0) + "-" + DoubleToString(InpATRMaxPts, 0)
          + " | news " + (string)InpUseNewsFilter + " [" + InpNewsCurrencies + "] -" + IntegerToString(InpNewsMinBefore) + "/+" + IntegerToString(InpNewsMinAfter));
   Log(1, "05 HORARIOS: janela " + (string)InpUseTimeFilter + " " + IntegerToString(InpStartHour) + ":" + IntegerToString(InpStartMin) + "-" + IntegerToString(InpEndHour) + ":" + IntegerToString(InpEndMin)
          + " | borda sessao " + (string)InpUseSessionEdge + " " + IntegerToString(InpSkipOpenMin) + "/" + IntegerToString(InpSkipCloseMin) + "min");
   Log(1, "06 EXECUCAO: slippage=" + IntegerToString(InpSlippagePts) + " breaker=" + IntegerToString(InpMaxConsecErrors) + " brokerTP=" + (string)InpSendBrokerTP);
   Log(1, "07 RISCO: maxPosDir=" + IntegerToString(InpMaxPosPerDir) + " tetoConta=" + (string)InpUseAccountCap + "/" + IntegerToString(InpAccountCapPos) + " desvio=" + (string)InpUseDeviationExit + "/" + IntegerToString(InpDeviationPts));
   Log(1, "08 STOP LOSS: " + (string)InpUseStopLoss + " (" + IntegerToString(InpStopLossPts) + " pts)");
   Log(1, "09 PROFIT: TPpts " + (string)InpUseTPPoints + "/" + IntegerToString(InpTPPts) + " TP$ " + (string)InpUseTPMoney + "/" + DoubleToString(InpTPMoney, 2) + " tempo " + (string)InpUseTimeExit + "/" + IntegerToString(InpMaxSeconds) + "s");
   Log(1, "10 GERENCIAMENTO: margemScaling=" + IntegerToString(InpScaleMarginPts) + " cooldown=" + IntegerToString(InpCooldownMs) + "ms maxOrd/vela=" + IntegerToString(InpMaxOrdersPerBar)
          + " trailing " + (string)InpUseTrailing + " " + IntegerToString(InpTrailStartPts) + "/" + IntegerToString(InpTrailStepPts) + "/" + IntegerToString(InpTrailDistPts));
   Log(1, "11 LIMITES: meta " + (string)InpUseDailyGoal + "/" + DoubleToString(InpDailyGoalMoney, 2) + " perda " + (string)InpUseDailyLoss + "/" + DoubleToString(InpDailyLossMoney, 2) + " tetoFlutuante " + (string)InpUseOpenLossCap + "/" + DoubleToString(InpOpenLossCapMoney, 2));
   if(!InpUseStopLoss && !InpUseTimeExit && !InpUseDeviationExit)
      Log(0, "AVISO: sem SL, sem saida por tempo e sem desvio - posicao pode ficar aberta indefinidamente ate TP/trailing/manual.");
}

int OnInit()
{
   g_sym = _Symbol;
   g_point = SymbolInfoDouble(g_sym, SYMBOL_POINT);
   g_digits = (int)SymbolInfoInteger(g_sym, SYMBOL_DIGITS);
   if(g_point <= 0) { Print("[AFS] SYMBOL_POINT invalido"); return INIT_FAILED; }
   if(AccountInfoInteger(ACCOUNT_MARGIN_MODE) != ACCOUNT_MARGIN_MODE_RETAIL_HEDGING)
   {
      Print("[AFS] Conta NETTING: posicoes por direcao/scaling-in individual exigem conta HEDGING. EA nao iniciado.");
      return INIT_FAILED;
   }
   g_vol = NormVol(InpLotFixed);
   if(g_vol < SymbolInfoDouble(g_sym, SYMBOL_VOLUME_MIN) - 1e-9 || InpLotFixed <= 0)
   { Print("[AFS] Lote invalido"); return INIT_PARAMETERS_INCORRECT; }
   if(MathAbs(g_vol - InpLotFixed) > 1e-9)
      Print("[AFS] Lote ajustado ao step do simbolo: ", DoubleToString(InpLotFixed, 4), " -> ", DoubleToString(g_vol, 4));
   if(InpTicksConfirm < 2 || InpMaxPosPerDir < 1 || InpMaxPosPerDir > AFS_MAXPOS)
   { Print("[AFS] Parametros de sinal/posicoes invalidos"); return INIT_PARAMETERS_INCORRECT; }

   g_trade.SetExpertMagicNumber(InpMagic);
   g_trade.SetDeviationInPoints(InpSlippagePts);
   g_trade.SetTypeFillingBySymbol(g_sym);
   g_trade.SetAsyncMode(false);

   if(InpUseATRFilter || InpUseCandleFilter)
   {
      g_atrH = iATR(g_sym, PERIOD_M1, InpATRPeriod);
      if(g_atrH == INVALID_HANDLE) { Print("[AFS] iATR falhou"); return INIT_FAILED; }
   }
   g_csvFile = "ApexFlow_Scalper_" + g_sym + "_" + IntegerToString(InpMagic) + ".csv";
   g_bufN = 0; g_bufHead = -1; g_breaker = false; g_consecErrors = 0;
   g_histDirty = true; g_barTime = 0; g_ordersThisBar = 0;

   if(InpClearChart) ObjectsDeleteAll(0, -1, -1);
   if(InpShowPanel)
   {
      g_panel.Init("AFS_P_", InpPanelX, InpPanelY, 400);
      g_panel.SetScale(InpPanelScale);
   }
   DumpInputs();
   CsvEvent("INIT", 0, 0, 0, g_vol, 0, 0, AFS_VERSION, 0, "magic=" + IntegerToString(InpMagic));
   return INIT_SUCCEEDED;
}

void OnDeinit(const int reason)
{
   if(g_atrH != INVALID_HANDLE) IndicatorRelease(g_atrH);
   if(InpShowPanel) g_panel.Destroy();
   Log(1, "DEINIT reason=" + IntegerToString(reason) + " posicoes abertas=" + IntegerToString(g_posN) + " (permanecem abertas; estado do trailing preservado em GlobalVariables)");
   CsvEvent("DEINIT", 0, 0, 0, 0, 0, 0, "reason=" + IntegerToString(reason), 0, "");
}

void OnTradeTransaction(const MqlTradeTransaction &trans, const MqlTradeRequest &req, const MqlTradeResult &res)
{
   if(trans.type != TRADE_TRANSACTION_DEAL_ADD) return;
   g_histDirty = true;
   if(!HistoryDealSelect(trans.deal)) return;
   if(HistoryDealGetInteger(trans.deal, DEAL_MAGIC) != InpMagic) return;
   if(HistoryDealGetString(trans.deal, DEAL_SYMBOL) != g_sym) return;
   long en = HistoryDealGetInteger(trans.deal, DEAL_ENTRY);
   if(en != DEAL_ENTRY_OUT && en != DEAL_ENTRY_INOUT && en != DEAL_ENTRY_OUT_BY) return;
   double pr = HistoryDealGetDouble(trans.deal, DEAL_PROFIT), cm = HistoryDealGetDouble(trans.deal, DEAL_COMMISSION);
   double sw = HistoryDealGetDouble(trans.deal, DEAL_SWAP), fe = HistoryDealGetDouble(trans.deal, DEAL_FEE);
   long dr = HistoryDealGetInteger(trans.deal, DEAL_REASON);
   string rs = (dr == DEAL_REASON_TP) ? "TP_SERVIDOR" : (dr == DEAL_REASON_SL) ? "SL_SERVIDOR" : (dr == DEAL_REASON_EXPERT) ? "EA"
             : (dr == DEAL_REASON_CLIENT || dr == DEAL_REASON_MOBILE || dr == DEAL_REASON_WEB) ? "MANUAL" : "OUTRO_" + IntegerToString((int)dr);
   int dir = (HistoryDealGetInteger(trans.deal, DEAL_TYPE) == DEAL_TYPE_SELL) ? +1 : -1;   // deal de venda fecha compra
   g_nExits++;
   CsvEvent("DEAL_OUT", dir, (ulong)HistoryDealGetInteger(trans.deal, DEAL_POSITION_ID), HistoryDealGetDouble(trans.deal, DEAL_PRICE),
            HistoryDealGetDouble(trans.deal, DEAL_VOLUME), 0, pr + cm + sw + fe, rs, 0,
            "lucro=" + DoubleToString(pr, 2) + " comissao=" + DoubleToString(cm + fe, 2) + " swap=" + DoubleToString(sw, 2));
   Log(1, "DEAL_OUT " + rs + " pos=" + (string)HistoryDealGetInteger(trans.deal, DEAL_POSITION_ID) + " liquido=" + DoubleToString(pr + cm + sw + fe, 2));
}

void OnChartEvent(const int id, const long &lparam, const double &dparam, const string &sparam)
{
   if(!InpShowPanel) return;
   if(g_panel.OnEvent(id, sparam))
   {
      MqlTick tk;
      if(SymbolInfoTick(g_sym, tk)) DrawPanel(tk);
   }
}

void OnTick()
{
   MqlTick tk;
   if(!SymbolInfoTick(g_sym, tk) || tk.bid <= 0 || tk.ask <= 0) return;
   BufAdd(tk);
   RefreshATR();
   SyncPositions(tk);
   ManageExits(tk);                 // protecao de posicao aberta nao depende de sinal
   RefreshDay();

   string rsk = RiskCheck();
   string reg = RegimeCheck(tk);
   string reason = (rsk != "") ? rsk : reg;

   g_signalDir = 0;
   if(reason == "")
   {
      int cnt = 0; double vel = 0.0;
      int dir = DetectSignal(cnt, vel);
      g_signalDir = dir; g_signalCnt = cnt; g_signalVel = vel;
      if(dir == 0)
      {
         g_signalTxt = "sem sinal";
         reason = "";
      }
      else
      {
         g_signalTxt = (dir > 0 ? "BUY" : "SELL") + " n=" + IntegerToString(cnt) + " vel=" + DoubleToString(vel, 0) + " pts/s";
         string cn = "";
         if(InpUseCandleFilter && g_atrPts > 0)
         {
            double mv = (tk.bid - iOpen(g_sym, PERIOD_M1, 0)) / g_point * dir;   // movimento da vela atual a favor (+) / contra (-)
            if(mv < -InpCandleAgainstATR * g_atrPts) cn = "VELA ESTICADA CONTRA " + DoubleToString(mv / g_atrPts, 2) + " ATR";
         }
         if(cn == "") cn = CanOpenNew(dir, tk);
         if(cn != "") { reason = cn; }
         else
         {
            Log(2, "SINAL " + g_signalTxt + " -> enviando");
            if(!OpenOrder(dir, tk)) reason = (g_blockReason == "MARGEM insuficiente") ? g_blockReason : "ERRO DE ENVIO";
         }
      }
   }
   else g_signalTxt = "-";

   g_blockReason = reason;
   if(StableKey(reason) != g_lastLoggedReason)
   {
      g_lastLoggedReason = StableKey(reason);
      if(reason != "")
      {
         Log(2, "BLOQUEIO: " + reason);
         CsvEvent("BLOCK", g_signalDir, 0, tk.bid, g_vol, 0, 0, reason, 0, "");
      }
   }

   if(tk.time_msc - g_panelMsc >= 250)
   {
      g_panelMsc = tk.time_msc;
      DrawPanel(tk);
   }
}
//+------------------------------------------------------------------+
