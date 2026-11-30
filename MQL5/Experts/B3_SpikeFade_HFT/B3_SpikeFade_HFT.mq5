//+------------------------------------------------------------------+
//|                                          B3_SpikeFade_HFT.mq5    |
//| HFT de fade de velas explosivas (WIN / WDO)                      |
//|                                                                  |
//| TESE (hipotese, nao fato): apos uma explosao unilateral ha uma   |
//| pausa de exaustao; o preco devolve parte do movimento. O EA abre |
//| CONTRA a explosao na pausa e sai pela "catraca de lucro": nao ha |
//| alvo fixo; arma ao atingir N pontos e fecha quando o lucro para  |
//| de crescer ou devolve G pontos do pico. Se a devolucao continua, |
//| abre A FAVOR dela (flip) com catraca propria.                    |
//|                                                                  |
//| STOP LOSS: implementado (virtual), DESLIGADO por padrao. Sem SL  |
//| uma "explosao" que continua (noticia) deixa a posicao contra sem |
//| limite ate voltar, ate o limite diario ou ate o fechamento 17:30.|
//| Saidas sao fechamentos a mercado feitos pelo EA (virtuais): nao  |
//| protegem se o terminal/VPS perder conexao.                       |
//| Sem martingale, sem piramidagem, uma posicao por vez.            |
//+------------------------------------------------------------------+
#property copyright "LZ Trading"
#property version   "1.00"
#property strict
#property description "Fade de velas explosivas em WIN/WDO com catraca de lucro e flip a favor. SL desligado por padrao."

#include <Trade/Trade.mqh>
#include <LZ/LZB3Eod.mqh>

#define SF_VERSION  "1.00"
#define SF_BUF      16384
#define SF_SCHEMA   "SF1"

//------------------------------- Enums -------------------------------
enum SF_ENTRY_MODE { SF_ENTRY_PAUSE = 0,    // Agressivo: entra na pausa
                     SF_ENTRY_CONFIRM = 1 };// Moderado: pausa + primeiro recuo
enum SF_STOP_TYPE  { SF_STOP_PTS = 0,       // Pontos
                     SF_STOP_MONEY = 1 };   // Dinheiro (R$ da posicao)
enum SF_STATE      { SF_IDLE = 0, SF_SPIKE, SF_FADE_OPEN, SF_FLIP_WATCH, SF_FLIP_OPEN, SF_COOLDOWN };

//------------------------------- Inputs ------------------------------
input group "══════ 01 | IDENTIFICACAO E EXECUCAO ══════"
input ulong  InpMagic              = 7112026;   // Magic exclusivo
input double InpLots               = 1.0;       // Contratos do fade (fixo, sem progressao)
input double InpFlipLots           = 1.0;       // Contratos do flip a favor
input bool   InpAllowBuy           = true;      // Permitir compras
input bool   InpAllowSell          = true;      // Permitir vendas
input int    InpDeviationPoints    = 5;         // Desvio maximo em SYMBOL_POINT (WIN: 1 = 5 pts de indice)
input double InpPointUnit          = 0.0;       // Unidade de "ponto" p/ inputs. 0=auto (WIN/WDO=1.0; outros=SYMBOL_POINT)
input int    InpTimerMs            = 20;        // Timer (ms) p/ avaliar pausa/stall sem tick

input group "══════ 02 | SINAL: DETECCAO DA EXPLOSAO ══════"
input int    InpSpikeWindowMs      = 1500;      // Janela maxima da explosao (ms)
input double InpSpikeMinPts        = 80.0;      // Extensao minima da explosao (pontos). WDO: ~3-6
input double InpSpikeMaxPts        = 400.0;     // Extensao maxima: acima disso = provavel noticia, NAO faz fade. 0=sem teto
input double InpSpikeMinVelPts     = 40.0;      // Velocidade minima (pontos/segundo)
input double InpSpikeMinEff        = 0.40;      // Eficiencia minima |liquido|/caminho (0..1)
input int    InpSpikeMinTicks      = 8;         // Minimo de ticks dentro da explosao
input double InpSpikeNearExtremeFr = 0.35;      // Preco atual deve estar a no max esta fracao da extensao do extremo
input double InpAdaptiveK          = 0.0;       // Limiar adaptativo: extensao >= K x media do range de 1s. 0=desligado
input int    InpSpikeMaxAgeMs      = 6000;      // Aborta episodio se a explosao ficar velha sem pausa/entrada (ms)

input group "══════ 03 | SINAL: PAUSA E ENTRADA CONTRA ══════"
input SF_ENTRY_MODE InpEntryMode   = SF_ENTRY_PAUSE; // Agressivo (na pausa) / Moderado (pausa + recuo)
input int    InpPauseMs            = 250;       // Sem novo extremo por este tempo = pausa (ms)
input double InpPauseVelFrac       = 0.50;      // Velocidade na pausa <= fracao da velocidade do pico (0..1)
input double InpConfirmPts         = 5.0;       // Moderado: recuo minimo desde o extremo p/ entrar (pontos)
input double InpMaxRetraceFrac     = 0.40;      // Nao persegue: se ja devolveu mais que esta fracao da explosao, descarta
input int    InpPauseMaxWaitMs     = 2500;      // Moderado: tempo maximo esperando confirmacao apos o extremo (ms)

input group "══════ 04 | FILTROS ══════"
input bool   InpUseSpreadFilter    = true;      // Bloquear entrada com spread alto
input double InpMaxSpreadPts       = 10.0;      // Spread maximo (pontos). WIN: 5 = 1 tick
input int    InpMaxEntriesPerMin   = 12;        // Maximo de entradas por minuto (fade+flip)
input int    InpCooldownMs         = 1500;      // Pausa apos fim de episodio (ms)

input group "══════ 05 | HORARIOS (HORA DO SERVIDOR) ══════"
input bool   InpUseSession         = true;      // Filtrar entradas por horario
input int    InpStartHour          = 9;         // Inicio: hora
input int    InpStartMinute        = 15;        // Inicio: minuto (evita o leilao de abertura)
input int    InpEndHour            = 17;        // Fim (exclusivo): hora
input int    InpEndMinute          = 20;        // Fim (exclusivo): minuto

input group "══════ 06 | PROFIT: CATRACA DO FADE ══════"
input double InpArmPts             = 20.0;      // Arma a catraca com N pontos de lucro
input double InpGivebackPts        = 6.0;       // Devolucao fixa do pico que fecha (pontos)
input double InpGivebackPct        = 25.0;      // Devolucao percentual do pico; vale o MAIOR entre fixa e %
input int    InpStallMs            = 700;       // Armada: sem novo pico por este tempo = fecha (ms)
input double InpMinLockPts         = 12.0;      // Lucro minimo p/ fechar por stall (cobre custos)
input bool   InpUseWeakExit        = true;      // Saida por fraqueza antes de armar
input double InpWeakMinPts         = 10.0;      // Fraqueza: pico minimo e lucro atual minimo (pontos)
input int    InpWeakStallMs        = 2500;      // Fraqueza: sem novo pico por este tempo (ms)
input bool   InpUseTighten         = true;      // Apertar a devolucao quando a velocidade a favor morre
input double InpWeakVelPtsSec      = 10.0;      // Velocidade a favor abaixo disso = "perdendo forca" (pts/s)
input double InpTightenFactor      = 0.50;      // Multiplica a devolucao quando perde forca (0..1)
input int    InpVelWindowMs        = 300;       // Janela da velocidade a favor (ms)

input group "══════ 07 | PROFIT: FLIP A FAVOR ══════"
input bool   InpUseFlip            = true;      // Abrir a favor da devolucao apos fechar o fade no lucro
input int    InpMaxFlips           = 1;         // Flips em cadeia por episodio
input double InpFlipTriggerPts     = 10.0;      // Preco precisa seguir N pontos alem da saida do fade
input int    InpFlipWatchMs        = 1500;      // Janela para o flip acontecer (ms)
input double InpFlipArmPts         = 10.0;      // Catraca do flip: arma (pontos)
input double InpFlipGivebackPts    = 4.0;       // Catraca do flip: devolucao fixa (pontos)
input double InpFlipGivebackPct    = 25.0;      // Catraca do flip: devolucao % do pico
input int    InpFlipStallMs        = 500;       // Catraca do flip: stall (ms)
input double InpFlipMinLockPts     = 6.0;       // Catraca do flip: lucro minimo p/ stall (pontos)

input group "══════ 08 | GESTAO DE RISCO ══════"
input bool   InpUseDailyLoss       = true;      // Limite de perda diaria (R$)
input double InpDailyLossMoney     = 300.0;     // Perda liquida do dia que aciona o limite (R$)
input bool   InpDailyLossClose     = true;      // Ao atingir: tambem fecha a posicao aberta (false = so bloqueia novas)
input bool   InpIncludeFloating    = true;      // Considerar P/L flutuante no limite
input double InpDailyGoalMoney     = 0.0;       // Meta diaria (R$): bloqueia novas entradas ao atingir. 0=desligado
input int    InpMaxEpisodesDay     = 0;         // Maximo de episodios por dia. 0=sem limite

input group "══════ 09 | STOP LOSS (DESLIGADO POR PADRAO) ══════"
input bool   InpUseStopLoss        = false;     // Usar Stop Loss VIRTUAL (EA fecha a mercado)
input SF_STOP_TYPE InpStopType     = SF_STOP_PTS; // Tipo do stop
input double InpStopPts            = 100.0;     // Stop em pontos (se tipo = Pontos)
input double InpStopMoney          = 100.0;     // Stop em R$ da posicao (se tipo = Dinheiro)

input group "══════ 09B | DEFESA LOGICA: INVALIDACAO E TEMPO (DESLIGADA POR PADRAO) ══════"
input bool   InpUseInvalidation    = false;     // Fade invalidado se o preco romper o extremo da explosao contra a posicao
input double InpInvalBeyondPts     = 15.0;      // Distancia alem do extremo da explosao que invalida (pontos)
input bool   InpUseTimeExit        = false;     // Fecha o fade nao armado que passou do tempo maximo
input int    InpMaxHoldMs          = 6000;      // Tempo maximo (ms) de uma perna nao armada
input bool   InpUseNoProgress      = false;     // Fecha perna no negativo sem progresso (nunca ficou positiva o bastante)
input int    InpNoProgressMs       = 2500;      // Tempo (ms) apos o qual MFE < NoProgressMfe e lucro < 0 fecha
input double InpNoProgressMfePts   = 5.0;       // MFE minimo (pontos) para NAO ser considerada sem progresso
input int    InpDefCooldownMs      = 0;         // Pausa de novas entradas (ms) apos saida por defesa/SL. 0=so o cooldown normal
input bool   InpDefenseOnFlip      = true;     // Aplicar tempo/sem progresso tambem ao flip

input group "══════ 10 | PAINEL E TELEMETRIA ══════"
input bool   InpShowPanel          = true;      // Exibir painel no grafico
input bool   InpEnableCSV          = true;      // Gravar CSV de eventos e de operacoes (MQL5/Files)
input bool   InpLogBlocks          = true;      // Registrar bloqueios e descartes
input int    InpCloseRetryMs       = 300;       // Intervalo entre tentativas de fechamento (ms)

//------------------------------- Types -------------------------------
struct SLeg
  {
   bool   active;       // perna viva (ordem enviada)
   bool   isFlip;
   ulong  ticket;       // 0 = ainda nao localizada
   ulong  ident;        // POSITION_IDENTIFIER
   int    dir;          // +1 compra, -1 venda
   double entry;
   double sigPrice;     // preco no instante da decisao
   double spreadEntry;
   double lots;
   long   sentMsc;
   long   openMsc;
   double mfe;          // maior lucro em pontos
   double mae;          // maior adverso em pontos (valor positivo)
   long   mfeMsc;
   bool   armed;
   long   armMsc;
   double arm, gbFix, gbPct, minLock;
   int    stallMs;
   bool   closeReq;
   long   closeTryMsc;
   string reason;
  };

struct SEpisode
  {
   int    id;
   SF_STATE state;
   int    dir;           // sentido da explosao
   double startPrice;
   double extreme;
   long   startMsc;
   long   peakMsc;
   long   detectMsc;
   double extent;
   double peakVel;
   long   pauseMsc;
   int    flips;
   int    flipDir;
   double exitRef;
   long   flipDeadline;
   long   cooldownUntil;
  };

//------------------------------- Globals -----------------------------
CTrade   g_trade;
MqlTick  g_tick;
long     g_bufMsc[SF_BUF];
double   g_bufMid[SF_BUF];
int      g_bufHead = -1;
int      g_bufCnt  = 0;
double   g_unit    = 1.0;
double   g_tickSize= 0.0;
SLeg     g_leg;
SEpisode g_ep;
int      g_epCounter = 0;
long     g_lastMsc   = 0;
double   g_lastBid   = 0, g_lastAsk = 0;
double   g_ema1s     = 0;
long     g_lastEmaMsc= 0;
long     g_cooldownLogMsc = 0;
string   g_block     = "-";
long     g_blockLogMsc = 0;
int      g_dayKey    = 0;
double   g_dayRealized = 0.0;
int      g_dayEpisodes = 0;
bool     g_dayLimitHit = false;
bool     g_dayGoalHit  = false;
int      g_entryTimesN = 0;
long     g_entryMsc[64];
int      g_statFade=0, g_statFlip=0, g_statWin=0, g_statLoss=0, g_statAborted=0;
double   g_statPtsSum=0.0;
int      g_hCsv = INVALID_HANDLE, g_hTrd = INVALID_HANDLE;
datetime g_lastFlush = 0;

//------------------------------- Utils -------------------------------
long NowMsc()
  {
   if(g_tick.time_msc > 0) return g_tick.time_msc;
   return (long)TimeCurrent() * 1000;
  }

double MidOf(const MqlTick &t)
  {
   if(t.bid > 0 && t.ask > 0) return (t.bid + t.ask) * 0.5;
   if(t.last > 0) return t.last;
   return (t.bid > 0 ? t.bid : t.ask);
  }

double SpreadPts()
  {
   if(g_tick.bid <= 0 || g_tick.ask <= 0) return 9999.0;
   return (g_tick.ask - g_tick.bid) / g_unit;
  }

string StateName(const SF_STATE s)
  {
   switch(s)
     {
      case SF_IDLE:       return "OCIOSO";
      case SF_SPIKE:      return "EXPLOSAO";
      case SF_FADE_OPEN:  return "FADE ABERTO";
      case SF_FLIP_WATCH: return "OLHA FLIP";
      case SF_FLIP_OPEN:  return "FLIP ABERTO";
      case SF_COOLDOWN:   return "COOLDOWN";
     }
   return "?";
  }

double NormPrice(const double p)
  {
   if(g_tickSize > 0) return NormalizeDouble(MathRound(p / g_tickSize) * g_tickSize, _Digits);
   return NormalizeDouble(p, _Digits);
  }

double NormVolume(const double v)
  {
   double mn = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
   double mx = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
   double st = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
   if(st <= 0) st = 1.0;
   double r = MathFloor(v / st + 1e-9) * st;
   if(r < mn) r = mn;
   if(r > mx) r = mx;
   return r;
  }

int DayKeyNow()
  {
   datetime t = TimeTradeServer();
   if(t <= 0) t = TimeCurrent();
   MqlDateTime d; TimeToStruct(t, d);
   return d.year * 10000 + d.mon * 100 + d.day;
  }

//------------------------------- CSV ---------------------------------
void CsvOpen()
  {
   if(!InpEnableCSV) return;
   string base = StringFormat("SpikeFade_%s_%I64u", _Symbol, InpMagic);
   g_hCsv = FileOpen(base + "_eventos.csv", FILE_READ | FILE_WRITE | FILE_CSV | FILE_ANSI | FILE_SHARE_READ | FILE_SHARE_WRITE, ';');
   if(g_hCsv != INVALID_HANDLE)
     {
      if(FileSize(g_hCsv) == 0)
         FileWrite(g_hCsv, "schema", "server_time", "time_msc", "episode", "event", "state", "dir", "price", "bid", "ask",
                   "spread_pts", "a", "b", "c", "detail");
      FileSeek(g_hCsv, 0, SEEK_END);
     }
   g_hTrd = FileOpen(base + "_operacoes.csv", FILE_READ | FILE_WRITE | FILE_CSV | FILE_ANSI | FILE_SHARE_READ | FILE_SHARE_WRITE, ';');
   if(g_hTrd != INVALID_HANDLE)
     {
      if(FileSize(g_hTrd) == 0)
         FileWrite(g_hTrd, "schema", "episode", "leg", "side", "open_time", "close_time", "entry", "exit", "lots", "hold_ms",
                   "mfe_pts", "mae_pts", "profit_pts", "profit_money_net", "exit_reason", "spike_pts", "spike_vel",
                   "pause_ms", "spread_entry", "slip_entry_pts", "armed");
      FileSeek(g_hTrd, 0, SEEK_END);
     }
  }

void CsvEvent(const string ev, const double a = 0, const double b = 0, const double c = 0, const string detail = "")
  {
   if(g_hCsv == INVALID_HANDLE) return;
   FileWrite(g_hCsv, SF_SCHEMA, TimeToString(TimeCurrent(), TIME_DATE | TIME_SECONDS), NowMsc(), g_ep.id, ev,
             StateName(g_ep.state), g_ep.dir, DoubleToString(MidOf(g_tick), _Digits),
             DoubleToString(g_tick.bid, _Digits), DoubleToString(g_tick.ask, _Digits),
             DoubleToString(SpreadPts(), 1), DoubleToString(a, 2), DoubleToString(b, 2), DoubleToString(c, 2), detail);
  }

void CsvFlush()
  {
   datetime n = TimeCurrent();
   if(n == g_lastFlush) return;
   g_lastFlush = n;
   if(g_hCsv != INVALID_HANDLE) FileFlush(g_hCsv);
   if(g_hTrd != INVALID_HANDLE) FileFlush(g_hTrd);
  }

void LogBlock(const string why)
  {
   g_block = why;
   if(!InpLogBlocks) return;
   long n = NowMsc();
   if(n - g_blockLogMsc < 1000) return;
   g_blockLogMsc = n;
   PrintFormat("SF | BLOQUEIO ep=%d: %s", g_ep.id, why);
   CsvEvent("BLOQUEIO", 0, 0, 0, why);
  }

//------------------------------- Buffer ------------------------------
void BufPush(const MqlTick &t)
  {
   double m = MidOf(t);
   if(m <= 0) return;
   g_bufHead = (g_bufHead + 1) % SF_BUF;
   g_bufMsc[g_bufHead] = (t.time_msc > 0 ? t.time_msc : (long)t.time * 1000);
   g_bufMid[g_bufHead] = m;
   if(g_bufCnt < SF_BUF) g_bufCnt++;
  }

// i=0 e o mais novo
long BufMsc(const int i) { return g_bufMsc[(g_bufHead - i + SF_BUF) % SF_BUF]; }
double BufMid(const int i) { return g_bufMid[(g_bufHead - i + SF_BUF) % SF_BUF]; }

// preco medio de "ms" atras (ou o mais antigo disponivel)
double PriceAgo(const long ms)
  {
   if(g_bufCnt == 0) return 0;
   long target = BufMsc(0) - ms;
   for(int i = 0; i < g_bufCnt; i++)
      if(BufMsc(i) <= target) return BufMid(i);
   return BufMid(g_bufCnt - 1);
  }

void UpdateEma1s()
  {
   long n = BufMsc(0);
   if(g_lastEmaMsc == 0) { g_lastEmaMsc = n; return; }
   if(n - g_lastEmaMsc < 1000) return;
   g_lastEmaMsc = n;
   double mx = -1e18, mn = 1e18;
   for(int i = 0; i < g_bufCnt; i++)
     {
      if(n - BufMsc(i) > 1000) break;
      double p = BufMid(i);
      if(p > mx) mx = p;
      if(p < mn) mn = p;
     }
   if(mx < mn) return;
   double r = (mx - mn) / g_unit;
   g_ema1s = (g_ema1s <= 0 ? r : 0.98 * g_ema1s + 0.02 * r);
  }

//------------------------------- Posicao -----------------------------
bool FindPosition(ulong &ticket, ulong &ident, double &price, double &vol, int &dir)
  {
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong tk = PositionGetTicket(i);
      if(tk == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if((ulong)PositionGetInteger(POSITION_MAGIC) != InpMagic) continue;
      ticket = tk;
      ident  = (ulong)PositionGetInteger(POSITION_IDENTIFIER);
      price  = PositionGetDouble(POSITION_PRICE_OPEN);
      vol    = PositionGetDouble(POSITION_VOLUME);
      dir    = (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY ? 1 : -1);
      return true;
     }
   return false;
  }

double PositionFloatingMoney()
  {
   double s = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong tk = PositionGetTicket(i);
      if(tk == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if((ulong)PositionGetInteger(POSITION_MAGIC) != InpMagic) continue;
      s += PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP);
     }
   return s;
  }

// resultado liquido realizado do dia (deals deste EA no simbolo)
double DayRealizedFromHistory()
  {
   datetime now = TimeTradeServer();
   if(now <= 0) now = TimeCurrent();
   MqlDateTime d; TimeToStruct(now, d);
   d.hour = 0; d.min = 0; d.sec = 0;
   datetime from = StructToTime(d);
   if(!HistorySelect(from, now + 60)) return g_dayRealized;
   double s = 0;
   int n = HistoryDealsTotal();
   for(int i = 0; i < n; i++)
     {
      ulong tk = HistoryDealGetTicket(i);
      if(tk == 0) continue;
      if(HistoryDealGetString(tk, DEAL_SYMBOL) != _Symbol) continue;
      if((ulong)HistoryDealGetInteger(tk, DEAL_MAGIC) != InpMagic) continue;
      long et = HistoryDealGetInteger(tk, DEAL_ENTRY);
      if(et != DEAL_ENTRY_IN && et != DEAL_ENTRY_OUT && et != DEAL_ENTRY_INOUT) continue;
      s += HistoryDealGetDouble(tk, DEAL_PROFIT) + HistoryDealGetDouble(tk, DEAL_COMMISSION)
         + HistoryDealGetDouble(tk, DEAL_SWAP) + HistoryDealGetDouble(tk, DEAL_FEE);
     }
   return s;
  }

// dados do fechamento de uma posicao (por identifier)
bool CloseDealInfo(const ulong ident, double &exitPrice, double &netMoney)
  {
   exitPrice = 0; netMoney = 0;
   if(!HistorySelectByPosition(ident)) return false;
   bool found = false;
   int n = HistoryDealsTotal();
   for(int i = 0; i < n; i++)
     {
      ulong tk = HistoryDealGetTicket(i);
      if(tk == 0) continue;
      netMoney += HistoryDealGetDouble(tk, DEAL_PROFIT) + HistoryDealGetDouble(tk, DEAL_COMMISSION)
                + HistoryDealGetDouble(tk, DEAL_SWAP) + HistoryDealGetDouble(tk, DEAL_FEE);
      long et = HistoryDealGetInteger(tk, DEAL_ENTRY);
      if(et == DEAL_ENTRY_OUT || et == DEAL_ENTRY_INOUT)
        {
         exitPrice = HistoryDealGetDouble(tk, DEAL_PRICE);
         found = true;
        }
     }
   return found;
  }

//------------------------------- Gates -------------------------------
bool SessionOpen()
  {
   if(!InpUseSession) return true;
   datetime t = TimeTradeServer();
   if(t <= 0) t = TimeCurrent();
   MqlDateTime d; TimeToStruct(t, d);
   int m = d.hour * 60 + d.min;
   return (m >= InpStartHour * 60 + InpStartMinute && m < InpEndHour * 60 + InpEndMinute);
  }

int EntriesLastMinute()
  {
   long n = NowMsc();
   int c = 0;
   for(int i = 0; i < g_entryTimesN; i++)
      if(n - g_entryMsc[i] <= 60000) c++;
   return c;
  }

void RegisterEntry()
  {
   long n = NowMsc();
   if(g_entryTimesN >= 64)
     {
      for(int i = 1; i < 64; i++) g_entryMsc[i - 1] = g_entryMsc[i];
      g_entryTimesN = 63;
     }
   g_entryMsc[g_entryTimesN++] = n;
  }

// devolve "" se pode abrir, senao o motivo do bloqueio
string EntryGate(const int dir)
  {
   if(!TerminalInfoInteger(TERMINAL_TRADE_ALLOWED)) return "terminal sem AlgoTrading";
   if(!MQLInfoInteger(MQL_TRADE_ALLOWED)) return "EA sem permissao de negociar";
   if(!AccountInfoInteger(ACCOUNT_TRADE_ALLOWED) || !AccountInfoInteger(ACCOUNT_TRADE_EXPERT)) return "conta sem permissao";
   if(SymbolInfoInteger(_Symbol, SYMBOL_TRADE_MODE) != SYMBOL_TRADE_MODE_FULL) return "simbolo fora do modo FULL";
   if(dir > 0 && !InpAllowBuy)  return "compra desabilitada";
   if(dir < 0 && !InpAllowSell) return "venda desabilitada";
   if(!SessionOpen()) return "fora do horario";
   if(LZEod_NoNewEntries()) return "janela de fechamento do dia";
   if(g_dayLimitHit) return "limite de perda diaria";
   if(g_dayGoalHit)  return "meta diaria atingida";
   if(InpUseSpreadFilter && SpreadPts() > InpMaxSpreadPts) return StringFormat("spread %.1f > %.1f", SpreadPts(), InpMaxSpreadPts);
   if(EntriesLastMinute() >= InpMaxEntriesPerMin) return "limite de entradas por minuto";
   return "";
  }

//------------------------------- Ordens ------------------------------
bool RetOk(const uint rc)
  {
   return (rc == TRADE_RETCODE_DONE || rc == TRADE_RETCODE_DONE_PARTIAL || rc == TRADE_RETCODE_PLACED);
  }

void LegReset()
  {
   ZeroMemory(g_leg);
   g_leg.reason = "";
  }

bool OpenLeg(const int dir, const double lots, const bool isFlip, const string tag)
  {
   double vol = NormVolume(lots);
   if(vol <= 0) { LogBlock("volume invalido"); return false; }
   LegReset();
   g_leg.isFlip   = isFlip;
   g_leg.dir      = dir;
   g_leg.lots     = vol;
   g_leg.sigPrice = (dir > 0 ? g_tick.ask : g_tick.bid);
   g_leg.spreadEntry = SpreadPts();
   g_leg.sentMsc  = NowMsc();
   g_leg.arm      = isFlip ? InpFlipArmPts       : InpArmPts;
   g_leg.gbFix    = isFlip ? InpFlipGivebackPts  : InpGivebackPts;
   g_leg.gbPct    = isFlip ? InpFlipGivebackPct  : InpGivebackPct;
   g_leg.stallMs  = isFlip ? InpFlipStallMs      : InpStallMs;
   g_leg.minLock  = isFlip ? InpFlipMinLockPts   : InpMinLockPts;

   g_trade.SetExpertMagicNumber(InpMagic);
   g_trade.SetDeviationInPoints((ulong)MathMax(InpDeviationPoints, 1));
   g_trade.SetTypeFilling(LZEod_Filling());
   string cmt = StringFormat("SF%d%s", g_ep.id, tag);
   bool ok = (dir > 0) ? g_trade.Buy(vol, _Symbol, 0.0, 0.0, 0.0, cmt)
                       : g_trade.Sell(vol, _Symbol, 0.0, 0.0, 0.0, cmt);
   uint rc = g_trade.ResultRetcode();
   PrintFormat("SF | ORDEM ep=%d %s %s vol=%.0f sig=%.2f ok=%s retcode=%u %s", g_ep.id, tag, dir > 0 ? "COMPRA" : "VENDA",
               vol, g_leg.sigPrice, ok ? "S" : "N", rc, g_trade.ResultRetcodeDescription());
   CsvEvent(isFlip ? "ORDEM_FLIP" : "ORDEM_FADE", g_leg.sigPrice, vol, rc, g_trade.ResultRetcodeDescription());
   if(!ok || !RetOk(rc))
     {
      LegReset();
      LogBlock(StringFormat("ordem recusada rc=%u", rc));
      return false;
     }
   g_leg.active = true;
   RegisterEntry();
   if(isFlip) g_statFlip++; else g_statFade++;
   return true;
  }

void RequestClose(const string reason)
  {
   if(!g_leg.active) return;
   long n = NowMsc();
   if(g_leg.closeReq && n - g_leg.closeTryMsc < InpCloseRetryMs) return;
   if(g_leg.ticket == 0) return;
   if(!g_leg.closeReq) g_leg.reason = reason;
   g_leg.closeReq = true;
   g_leg.closeTryMsc = n;
   g_trade.SetExpertMagicNumber(InpMagic);
   g_trade.SetDeviationInPoints((ulong)MathMax(InpDeviationPoints, 1) * 4);
   g_trade.SetTypeFilling(LZEod_Filling());
   bool ok = g_trade.PositionClose(g_leg.ticket);
   uint rc = g_trade.ResultRetcode();
   PrintFormat("SF | FECHA ep=%d motivo=%s ticket=%I64u ok=%s retcode=%u %s", g_ep.id, g_leg.reason, g_leg.ticket,
               ok ? "S" : "N", rc, g_trade.ResultRetcodeDescription());
   CsvEvent("FECHA_PEDIDO", g_leg.mfe, 0, rc, g_leg.reason + " | " + g_trade.ResultRetcodeDescription());
  }

//------------------------------- Episodio ----------------------------
void EpisodeEnd(const string why, const bool cooldown)
  {
   CsvEvent("EPISODIO_FIM", 0, 0, 0, why);
   g_ep.state = cooldown ? SF_COOLDOWN : SF_IDLE;
   if(cooldown) g_ep.cooldownUntil = NowMsc() + InpCooldownMs;
   g_ep.flips = 0;
  }

void EpisodeAbort(const string why)
  {
   g_statAborted++;
   PrintFormat("SF | DESCARTE ep=%d: %s", g_ep.id, why);
   CsvEvent("DESCARTE", g_ep.extent, 0, 0, why);
   EpisodeEnd(why, true);
  }

void FinalizeLeg()
  {
   // posicao sumiu: coleta resultado
   double exitPrice = 0, net = 0;
   bool got = CloseDealInfo(g_leg.ident, exitPrice, net);
   if(!got)
     {
      exitPrice = (g_leg.dir > 0 ? g_tick.bid : g_tick.ask);
      net = 0;
     }
   double profPts = (g_leg.dir > 0 ? exitPrice - g_leg.entry : g_leg.entry - exitPrice) / g_unit;
   string reason = (g_leg.reason == "" ? "EXTERNO" : g_leg.reason);
   long n = NowMsc();
   g_dayRealized = DayRealizedFromHistory();
   g_statPtsSum += profPts;
   if(profPts > 0) g_statWin++; else g_statLoss++;

   double slip = (g_leg.dir > 0 ? g_leg.entry - g_leg.sigPrice : g_leg.sigPrice - g_leg.entry) / g_unit;
   PrintFormat("SF | RESULTADO ep=%d %s %s entry=%.2f exit=%.2f pts=%.1f mfe=%.1f mae=%.1f liquido=%.2f motivo=%s",
               g_ep.id, g_leg.isFlip ? "FLIP" : "FADE", g_leg.dir > 0 ? "C" : "V", g_leg.entry, exitPrice, profPts,
               g_leg.mfe, g_leg.mae, net, reason);
   if(g_hTrd != INVALID_HANDLE)
      FileWrite(g_hTrd, SF_SCHEMA, g_ep.id, g_leg.isFlip ? "FLIP" : "FADE", g_leg.dir > 0 ? "BUY" : "SELL",
                TimeToString((datetime)(g_leg.openMsc / 1000), TIME_DATE | TIME_SECONDS),
                TimeToString(TimeCurrent(), TIME_DATE | TIME_SECONDS),
                DoubleToString(g_leg.entry, _Digits), DoubleToString(exitPrice, _Digits), DoubleToString(g_leg.lots, 0),
                n - g_leg.openMsc, DoubleToString(g_leg.mfe, 1), DoubleToString(g_leg.mae, 1), DoubleToString(profPts, 1),
                DoubleToString(net, 2), reason, DoubleToString(g_ep.extent, 1), DoubleToString(g_ep.peakVel, 1),
                g_ep.pauseMsc, DoubleToString(g_leg.spreadEntry, 1), DoubleToString(slip, 1), g_leg.armed ? 1 : 0);
   CsvEvent("RESULTADO", profPts, net, g_leg.mfe, reason);

   bool wasFlip = g_leg.isFlip;
   bool profit  = (profPts > 0);
   bool ratchet = (reason == "CATRACA" || reason == "STALL" || reason == "FRACO");
   SLeg old = g_leg;
   LegReset();

   // limite diario (apos realizar)
   if(InpUseDailyLoss && g_dayRealized <= -MathAbs(InpDailyLossMoney)) g_dayLimitHit = true;
   if(InpDailyGoalMoney > 0 && g_dayRealized >= InpDailyGoalMoney) g_dayGoalHit = true;

   // flip a favor: so apos fechar no lucro por catraca/stall/fraqueza
   if(InpUseFlip && profit && ratchet && g_ep.flips < InpMaxFlips && !g_dayLimitHit && !g_dayGoalHit)
     {
      g_ep.state = SF_FLIP_WATCH;
      g_ep.flipDir = old.dir;   // sentido da devolucao = sentido do fade (e do flip anterior)
      g_ep.exitRef = exitPrice;
      g_ep.flipDeadline = n + InpFlipWatchMs;
      CsvEvent("FLIP_OLHA", exitPrice, g_ep.flips, 0, "");
      return;
     }
   EpisodeEnd(wasFlip ? "flip encerrado" : "fade encerrado", true);
   if(InpDefCooldownMs > 0 && (reason == "INVALIDADO" || reason == "TEMPO" || reason == "SEM_PROGRESSO" || reason == "SL_VIRTUAL"))
     {
      g_ep.cooldownUntil = n + InpDefCooldownMs;   // defesa acionada: o movimento nao era fade; nao reentra no mesmo regime
      CsvEvent("DEFESA_PAUSA", InpDefCooldownMs, 0, 0, reason);
     }
  }

//------------------------------- Deteccao ----------------------------
void DetectSpike()
  {
   if(g_bufCnt < InpSpikeMinTicks + 2) return;
   long n = BufMsc(0);
   double cur = BufMid(0);
   double mx = -1e18, mn = 1e18;
   int ix = 0, in = 0;
   for(int i = 0; i < g_bufCnt; i++)
     {
      if(n - BufMsc(i) > InpSpikeWindowMs) break;
      double p = BufMid(i);
      if(p > mx) { mx = p; ix = i; }
      if(p < mn) { mn = p; in = i; }
     }
   double ext = (mx - mn) / g_unit;
   double minExt = InpSpikeMinPts;
   if(InpAdaptiveK > 0 && g_ema1s > 0) minExt = MathMax(minExt, InpAdaptiveK * g_ema1s);
   if(ext < minExt) return;

   // indice menor = mais novo. ix<in => maximo e mais novo que o minimo => ALTA
   int dir, iA, iB;        // iA = inicio (mais antigo), iB = extremo
   if(ix < in)      { dir = +1; iA = in; iB = ix; }
   else if(in < ix) { dir = -1; iA = ix; iB = in; }
   else return;

   double startP = (dir > 0 ? mn : mx);
   double extP   = (dir > 0 ? mx : mn);
   double nearTol = InpSpikeNearExtremeFr * ext;
   if(dir > 0 && (extP - cur) / g_unit > nearTol) return;
   if(dir < 0 && (cur - extP) / g_unit > nearTol) return;

   int ticks = iA - iB + 1;
   if(ticks < InpSpikeMinTicks) return;
   double path = 0;
   for(int i = iA; i > iB; i--)
      path += MathAbs(BufMid(i - 1) - BufMid(i));
   double net = MathAbs(extP - startP);
   double eff = (path > 0 ? net / path : 0);
   if(eff < InpSpikeMinEff) return;
   long dtMs = BufMsc(iB) - BufMsc(iA);
   double sec = MathMax(0.05, dtMs / 1000.0);
   double vel = ext / sec;
   if(vel < InpSpikeMinVelPts) return;

   // aceita a explosao: nova ocorrencia
   if(InpSpikeMaxPts > 0 && ext > InpSpikeMaxPts)
     {
      g_epCounter++;
      g_ep.id = g_epCounter;
      g_ep.dir = dir; g_ep.extent = ext; g_ep.peakVel = vel;
      CsvEvent("SPIKE_GRANDE", ext, vel, eff, "acima do teto: nao faz fade");
      PrintFormat("SF | SPIKE_GRANDE ep=%d ext=%.1f > teto %.1f: sem fade", g_ep.id, ext, InpSpikeMaxPts);
      g_statAborted++;
      EpisodeEnd("spike grande", true);
      return;
     }
   if(InpMaxEpisodesDay > 0 && g_dayEpisodes >= InpMaxEpisodesDay) { LogBlock("max episodios/dia"); return; }

   g_epCounter++;
   g_dayEpisodes++;
   g_ep.id = g_epCounter;
   g_ep.state = SF_SPIKE;
   g_ep.dir = dir;
   g_ep.startPrice = startP;
   g_ep.extreme = extP;
   g_ep.startMsc = BufMsc(iA);
   g_ep.peakMsc = BufMsc(iB);
   g_ep.detectMsc = n;
   g_ep.extent = ext;
   g_ep.peakVel = vel;
   g_ep.pauseMsc = 0;
   g_ep.flips = 0;
   PrintFormat("SF | EXPLOSAO ep=%d %s ext=%.1f vel=%.1f pts/s eff=%.2f ticks=%d", g_ep.id, dir > 0 ? "ALTA" : "BAIXA", ext, vel, eff, ticks);
   CsvEvent("SPIKE", ext, vel, eff, StringFormat("ticks=%d", ticks));
  }

void ManageSpike()
  {
   long n = NowMsc();
   double cur = MidOf(g_tick);
   int d = g_ep.dir;

   // novo extremo: a explosao continua
   if((d > 0 && cur > g_ep.extreme) || (d < 0 && cur < g_ep.extreme))
     {
      g_ep.extreme = cur;
      g_ep.peakMsc = n;
      g_ep.extent = MathAbs(g_ep.extreme - g_ep.startPrice) / g_unit;
      double sec = MathMax(0.05, (g_ep.peakMsc - g_ep.startMsc) / 1000.0);
      g_ep.peakVel = g_ep.extent / sec;
      if(InpSpikeMaxPts > 0 && g_ep.extent > InpSpikeMaxPts) { EpisodeAbort("explosao passou do teto (noticia?)"); return; }
      return;
     }
   if(n - g_ep.detectMsc > InpSpikeMaxAgeMs) { EpisodeAbort("explosao velha sem pausa/entrada"); return; }

   long sincePeak = n - g_ep.peakMsc;
   if(sincePeak < InpPauseMs) return;

   // pausa: velocidade morreu?
   double pAgo = PriceAgo(InpPauseMs);
   double pauseVel = MathAbs(cur - pAgo) / g_unit / (InpPauseMs / 1000.0);
   if(pauseVel > InpPauseVelFrac * g_ep.peakVel) return;

   double retrace = (d > 0 ? g_ep.extreme - cur : cur - g_ep.extreme) / g_unit;
   if(retrace < 0) retrace = 0;
   if(g_ep.extent > 0 && retrace / g_ep.extent > InpMaxRetraceFrac) { EpisodeAbort("tarde: ja devolveu " + DoubleToString(100.0 * retrace / g_ep.extent, 0) + "%"); return; }

   if(InpEntryMode == SF_ENTRY_CONFIRM)
     {
      if(retrace < InpConfirmPts)
        {
         if(sincePeak > InpPauseMaxWaitMs) EpisodeAbort("sem confirmacao de recuo");
         return;
        }
     }

   g_ep.pauseMsc = sincePeak;
   int fadeDir = -d;
   string gate = EntryGate(fadeDir);
   if(gate != "") { LogBlock(gate); EpisodeAbort("bloqueado: " + gate); return; }
   CsvEvent("PAUSA", sincePeak, pauseVel, retrace, "");
   if(OpenLeg(fadeDir, InpLots, false, "F"))
     {
      g_ep.state = SF_FADE_OPEN;
      g_block = "-";
     }
   else
      EpisodeAbort("ordem do fade recusada");
  }

void ManageFlipWatch()
  {
   long n = NowMsc();
   if(n > g_ep.flipDeadline) { EpisodeEnd("flip: janela expirou", true); return; }
   double cur = MidOf(g_tick);
   int d = g_ep.flipDir;
   double moved = (d > 0 ? cur - g_ep.exitRef : g_ep.exitRef - cur) / g_unit;
   if(moved < InpFlipTriggerPts) return;
   string gate = EntryGate(d);
   if(gate != "") { LogBlock(gate); EpisodeEnd("flip bloqueado: " + gate, true); return; }
   g_ep.flips++;
   CsvEvent("FLIP_GATILHO", moved, g_ep.flips, 0, "");
   if(OpenLeg(d, InpFlipLots, true, "L"))
      g_ep.state = SF_FLIP_OPEN;
   else
      EpisodeEnd("flip recusado", true);
  }

//------------------------------- Gestao da perna ---------------------
void ManageLeg()
  {
   long n = NowMsc();

   // localiza/valida a posicao
   ulong tk, id; double pr, vol; int dr;
   bool has = FindPosition(tk, id, pr, vol, dr);
   if(g_leg.ticket == 0)
     {
      if(has)
        {
         g_leg.ticket = tk; g_leg.ident = id; g_leg.entry = pr; g_leg.lots = vol; g_leg.dir = dr;
         g_leg.openMsc = n; g_leg.mfeMsc = n; g_leg.armMsc = 0;
         double slip = (dr > 0 ? pr - g_leg.sigPrice : g_leg.sigPrice - pr) / g_unit;
         CsvEvent(g_leg.isFlip ? "ABERTA_FLIP" : "ABERTA_FADE", pr, vol, slip, "");
         PrintFormat("SF | ABERTA ep=%d %s %s preco=%.2f slip=%.1f pts", g_ep.id, g_leg.isFlip ? "FLIP" : "FADE", dr > 0 ? "C" : "V", pr, slip);
        }
      else
        {
         if(n - g_leg.sentMsc > 3000)
           {
            PrintFormat("SF | ERRO ep=%d posicao nao apareceu 3s apos a ordem", g_ep.id);
            CsvEvent("ERRO", 0, 0, 0, "posicao nao apareceu apos ordem");
            LegReset();
            EpisodeEnd("posicao nao apareceu", true);
           }
         return;
        }
     }
   else if(!has)
     {
      FinalizeLeg();
      return;
     }

   // pedido de fechamento pendente: insiste
   if(g_leg.closeReq) { RequestClose(g_leg.reason); return; }

   // lucro atual em pontos (saida pelo lado oposto do book)
   double exitP = (g_leg.dir > 0 ? g_tick.bid : g_tick.ask);
   if(exitP <= 0) return;
   double profit = (g_leg.dir > 0 ? exitP - g_leg.entry : g_leg.entry - exitP) / g_unit;
   if(profit > g_leg.mfe) { g_leg.mfe = profit; g_leg.mfeMsc = n; }
   if(-profit > g_leg.mae) g_leg.mae = -profit;

   // limite diario com fechamento
   if(InpUseDailyLoss && InpDailyLossClose)
     {
      double tot = g_dayRealized + (InpIncludeFloating ? PositionFloatingMoney() : 0.0);
      if(tot <= -MathAbs(InpDailyLossMoney))
        {
         g_dayLimitHit = true;
         RequestClose("LIMITE_DIA");
         return;
        }
     }

   // stop loss virtual (desligado por padrao)
   if(InpUseStopLoss)
     {
      bool hit = false;
      if(InpStopType == SF_STOP_PTS) hit = (-profit >= InpStopPts);
      else hit = (PositionFloatingMoney() <= -MathAbs(InpStopMoney));
      if(hit) { RequestClose("SL_VIRTUAL"); return; }
     }

   // defesa logica (nao e stop de preco fixo): invalidacao, tempo, sem progresso
   if(!g_leg.armed)
     {
      if(InpUseInvalidation && !g_leg.isFlip)
        {
         double cur = MidOf(g_tick);
         int sd = g_ep.dir;   // sentido da explosao
         double beyond = (sd > 0 ? cur - g_ep.extreme : g_ep.extreme - cur) / g_unit;
         if(beyond >= InpInvalBeyondPts) { RequestClose("INVALIDADO"); return; }
        }
      if(!g_leg.isFlip || InpDefenseOnFlip)
        {
         long held = n - g_leg.openMsc;
         if(InpUseTimeExit && held >= InpMaxHoldMs) { RequestClose("TEMPO"); return; }
         if(InpUseNoProgress && held >= InpNoProgressMs && g_leg.mfe < InpNoProgressMfePts && profit < 0)
           { RequestClose("SEM_PROGRESSO"); return; }
        }
     }

   // arma a catraca
   if(!g_leg.armed && g_leg.mfe >= g_leg.arm)
     {
      g_leg.armed = true;
      g_leg.armMsc = n;
      CsvEvent("ARMADA", g_leg.mfe, profit, 0, "");
     }

   if(g_leg.armed)
     {
      double gb = MathMax(g_leg.gbFix, g_leg.mfe * g_leg.gbPct / 100.0);
      string tag = "";
      if(InpUseTighten)
        {
         double pAgo = PriceAgo(InpVelWindowMs);
         double mid = MidOf(g_tick);
         double favVel = (g_leg.dir > 0 ? mid - pAgo : pAgo - mid) / g_unit / (InpVelWindowMs / 1000.0);
         if(favVel < InpWeakVelPtsSec) { gb *= InpTightenFactor; tag = "~"; }
        }
      if(profit <= g_leg.mfe - gb)
        {
         RequestClose("CATRACA");
         return;
        }
      if(n - g_leg.mfeMsc >= g_leg.stallMs && profit >= g_leg.minLock)
        {
         RequestClose("STALL");
         return;
        }
     }
   else if(InpUseWeakExit && g_leg.mfe >= InpWeakMinPts && profit >= InpWeakMinPts
           && n - g_leg.mfeMsc >= InpWeakStallMs)
     {
      RequestClose("FRACO");
      return;
     }
  }

//------------------------------- Dia ---------------------------------
void DayRollCheck()
  {
   int k = DayKeyNow();
   if(k != g_dayKey)
     {
      g_dayKey = k;
      g_dayEpisodes = 0;
      g_dayLimitHit = false;
      g_dayGoalHit = false;
      g_dayRealized = DayRealizedFromHistory();
      PrintFormat("SF | NOVO DIA %d: realizado=%.2f", k, g_dayRealized);
     }
  }

//------------------------------- Painel ------------------------------
void Panel()
  {
   if(!InpShowPanel) return;
   string s = "";
   s += StringFormat("B3_SpikeFade_HFT v%s | %s | magic %I64u\n", SF_VERSION, _Symbol, InpMagic);
   s += StringFormat("Estado: %s | Episodio %d | Modo: %s\n", StateName(g_ep.state), g_ep.id, InpEntryMode == SF_ENTRY_PAUSE ? "AGRESSIVO" : "MODERADO");
   s += StringFormat("Spread: %.1f pts | Sessao: %s | Fechamento: %02d:%02d\n", SpreadPts(), SessionOpen() ? "ABERTA" : "FECHADA", InpEodHora, InpEodMinuto);
   s += "Bloqueio: " + g_block + "\n";
   if(g_ep.state == SF_SPIKE)
      s += StringFormat("Explosao %s: %.1f pts, vel %.0f pts/s\n", g_ep.dir > 0 ? "ALTA" : "BAIXA", g_ep.extent, g_ep.peakVel);
   if(g_leg.active)
     {
      double exitP = (g_leg.dir > 0 ? g_tick.bid : g_tick.ask);
      double pf = (g_leg.dir > 0 ? exitP - g_leg.entry : g_leg.entry - exitP) / g_unit;
      s += StringFormat("%s %s %.0f ctr | lucro %.1f pts | pico %.1f | adverso %.1f | %s\n", g_leg.isFlip ? "FLIP" : "FADE",
                        g_leg.dir > 0 ? "COMPRA" : "VENDA", g_leg.lots, pf, g_leg.mfe, g_leg.mae, g_leg.armed ? "CATRACA ARMADA" : "nao armada");
      s += StringFormat("P/L flutuante: R$ %.2f\n", PositionFloatingMoney());
     }
   s += StringFormat("Dia: realizado R$ %.2f | limite %s | episodios %d\n", g_dayRealized, g_dayLimitHit ? "ATINGIDO" : "ok", g_dayEpisodes);
   s += StringFormat("Fades %d | Flips %d | ganhos %d | perdas %d | descartes %d | soma %.0f pts\n", g_statFade, g_statFlip, g_statWin, g_statLoss, g_statAborted, g_statPtsSum);
   s += "SL: " + (InpUseStopLoss ? "LIGADO (virtual)" : "DESLIGADO") + " | sem SL a posicao contra fica exposta\n";
   Comment(s);
  }

//------------------------------- Motor -------------------------------
bool g_busy = false;

void Engine(const bool fromTick)
  {
   if(g_busy) return;
   g_busy = true;

   if(!SymbolInfoTick(_Symbol, g_tick)) { g_busy = false; return; }

   // fechamento obrigatorio do dia (17:30)
   if(LZEod_Tick((long)InpMagic, (long)InpMagic, InpDeviationPoints * 4))
     {
      if(g_leg.active && g_leg.ticket != 0)
        {
         ulong tk, id; double pr, vol; int dr;
         if(!FindPosition(tk, id, pr, vol, dr)) { g_leg.reason = (g_leg.reason == "" ? "EOD" : g_leg.reason); FinalizeLeg(); }
        }
      g_ep.state = (g_leg.active ? g_ep.state : SF_IDLE);
      Panel();
      g_busy = false;
      return;
     }

   // buffer: so acrescenta se mudou
   bool changed = (g_tick.time_msc != g_lastMsc || g_tick.bid != g_lastBid || g_tick.ask != g_lastAsk);
   if(changed)
     {
      BufPush(g_tick);
      g_lastMsc = g_tick.time_msc; g_lastBid = g_tick.bid; g_lastAsk = g_tick.ask;
      if(g_bufCnt > 0) UpdateEma1s();
     }
   if(g_bufCnt == 0) { g_busy = false; return; }

   DayRollCheck();

   // protecao de posicao aberta nao depende de sinal novo
   if(g_leg.active) ManageLeg();

   switch(g_ep.state)
     {
      case SF_IDLE:
         if(changed && !g_leg.active)
           {
            string gate = "";
            if(!SessionOpen()) gate = "fora do horario";
            else if(g_dayLimitHit) gate = "limite de perda diaria";
            else if(g_dayGoalHit) gate = "meta diaria atingida";
            if(gate != "") { g_block = gate; break; }
            g_block = "-";
            DetectSpike();
           }
         break;
      case SF_SPIKE:
         ManageSpike();
         break;
      case SF_FLIP_WATCH:
         ManageFlipWatch();
         break;
      case SF_COOLDOWN:
         if(NowMsc() >= g_ep.cooldownUntil && !g_leg.active) g_ep.state = SF_IDLE;
         break;
      default:
         break;
     }

   if(!g_leg.active && (g_ep.state == SF_FADE_OPEN || g_ep.state == SF_FLIP_OPEN))
      g_ep.state = SF_COOLDOWN;

   CsvFlush();
   Panel();
   g_busy = false;
  }

//------------------------------- Eventos -----------------------------
int OnInit()
  {
   if(StringFind(_Symbol, "WIN") == 0 || StringFind(_Symbol, "WDO") == 0)
      g_unit = 1.0;
   else
      g_unit = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
   if(InpPointUnit > 0) g_unit = InpPointUnit;
   if(g_unit <= 0) g_unit = _Point;
   g_tickSize = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);

   ZeroMemory(g_ep);
   g_ep.state = SF_IDLE;
   LegReset();
   g_epCounter = 0;
   g_bufHead = -1; g_bufCnt = 0;
   g_dayKey = DayKeyNow();
   g_dayRealized = DayRealizedFromHistory();
   g_dayLimitHit = (InpUseDailyLoss && g_dayRealized <= -MathAbs(InpDailyLossMoney));
   g_dayGoalHit  = (InpDailyGoalMoney > 0 && g_dayRealized >= InpDailyGoalMoney);

   // recarga nunca zera estado: se ja existe posicao do EA, assume a gestao
   ulong tk, id; double pr, vol; int dr;
   if(FindPosition(tk, id, pr, vol, dr))
     {
      LegReset();
      g_leg.active = true; g_leg.isFlip = false; g_leg.ticket = tk; g_leg.ident = id; g_leg.entry = pr;
      g_leg.lots = vol; g_leg.dir = dr; g_leg.sigPrice = pr; g_leg.openMsc = (long)TimeCurrent() * 1000;
      g_leg.mfeMsc = g_leg.openMsc; g_leg.sentMsc = g_leg.openMsc;
      g_leg.arm = InpArmPts; g_leg.gbFix = InpGivebackPts; g_leg.gbPct = InpGivebackPct;
      g_leg.stallMs = InpStallMs; g_leg.minLock = InpMinLockPts;
      g_ep.state = SF_FADE_OPEN;
      Print("SF | INIT: posicao existente assumida (catraca reiniciada a partir de agora)");
     }

   g_trade.SetExpertMagicNumber(InpMagic);
   g_trade.SetTypeFilling(LZEod_Filling());
   g_trade.SetDeviationInPoints((ulong)MathMax(InpDeviationPoints, 1));
   CsvOpen();
   // no tester um timer < 1 s trava o tempo simulado nas noites sem tick: la, pausa/stall so avaliam no proximo tick
   if(MQLInfoInteger(MQL_TESTER)) EventSetTimer(30);
   else if(InpTimerMs > 0) EventSetMillisecondTimer(InpTimerMs);

   PrintFormat("SF | INIT v%s %s unidade=%.4f tick=%.4f digits=%d margem=%s", SF_VERSION, _Symbol, g_unit, g_tickSize, _Digits,
               AccountInfoInteger(ACCOUNT_MARGIN_MODE) == ACCOUNT_MARGIN_MODE_RETAIL_HEDGING ? "HEDGING" : "NETTING/EXCHANGE");
   PrintFormat("SF | [02 SINAL] janela=%dms ext>=%.1f max=%.1f vel>=%.1f eff>=%.2f ticks>=%d adaptivo=%.2f", InpSpikeWindowMs, InpSpikeMinPts,
               InpSpikeMaxPts, InpSpikeMinVelPts, InpSpikeMinEff, InpSpikeMinTicks, InpAdaptiveK);
   PrintFormat("SF | [03 PAUSA] modo=%s pausa=%dms velFrac=%.2f confirma=%.1f maxRetr=%.2f", InpEntryMode == SF_ENTRY_PAUSE ? "AGRESSIVO" : "MODERADO",
               InpPauseMs, InpPauseVelFrac, InpConfirmPts, InpMaxRetraceFrac);
   PrintFormat("SF | [04 FILTROS] spreadMax=%.1f(%s) entradas/min=%d cooldown=%dms", InpMaxSpreadPts, InpUseSpreadFilter ? "on" : "off", InpMaxEntriesPerMin, InpCooldownMs);
   PrintFormat("SF | [05 HORARIO] %02d:%02d-%02d:%02d (%s) fechamento %02d:%02d", InpStartHour, InpStartMinute, InpEndHour, InpEndMinute,
               InpUseSession ? "on" : "off", InpEodHora, InpEodMinuto);
   PrintFormat("SF | [06 CATRACA] arma=%.1f gbFix=%.1f gb%%=%.0f stall=%dms minLock=%.1f fraco=%s(%.1f/%dms) aperto=%s(vel<%.1f x%.2f)",
               InpArmPts, InpGivebackPts, InpGivebackPct, InpStallMs, InpMinLockPts, InpUseWeakExit ? "on" : "off", InpWeakMinPts, InpWeakStallMs,
               InpUseTighten ? "on" : "off", InpWeakVelPtsSec, InpTightenFactor);
   PrintFormat("SF | [07 FLIP] %s max=%d gatilho=%.1f janela=%dms arma=%.1f gb=%.1f/%.0f%% stall=%dms lock=%.1f lotes=%.0f", InpUseFlip ? "on" : "off",
               InpMaxFlips, InpFlipTriggerPts, InpFlipWatchMs, InpFlipArmPts, InpFlipGivebackPts, InpFlipGivebackPct, InpFlipStallMs, InpFlipMinLockPts, InpFlipLots);
   PrintFormat("SF | [08 RISCO] lotes=%.0f perdaDia=%s R$%.2f fecha=%s flutuante=%s meta=%.2f maxEp=%d", InpLots, InpUseDailyLoss ? "on" : "off",
               InpDailyLossMoney, InpDailyLossClose ? "S" : "N", InpIncludeFloating ? "S" : "N", InpDailyGoalMoney, InpMaxEpisodesDay);
   PrintFormat("SF | [09 STOP LOSS] %s tipo=%s pts=%.1f R$=%.2f (virtual)", InpUseStopLoss ? "LIGADO" : "DESLIGADO",
               InpStopType == SF_STOP_PTS ? "pontos" : "dinheiro", InpStopPts, InpStopMoney);
   Print("SF | AVISO: SL desligado; saidas virtuais nao protegem se o terminal/VPS cair; fade contra noticia pode ficar exposto ate o limite diario/17:30.");
   CsvEvent("INIT", g_unit, g_tickSize, 0, "v" + SF_VERSION);
   return INIT_SUCCEEDED;
  }

void OnDeinit(const int reason)
  {
   EventKillTimer();
   Comment("");
   if(g_hCsv != INVALID_HANDLE) { CsvEvent("DEINIT", reason, 0, 0, ""); FileClose(g_hCsv); }
   if(g_hTrd != INVALID_HANDLE) FileClose(g_hTrd);
   PrintFormat("SF | DEINIT motivo=%d fades=%d flips=%d ganhos=%d perdas=%d descartes=%d soma=%.0f pts", reason, g_statFade, g_statFlip,
               g_statWin, g_statLoss, g_statAborted, g_statPtsSum);
  }

void OnTick()  { Engine(true); }
void OnTimer() { Engine(false); }
//+------------------------------------------------------------------+
