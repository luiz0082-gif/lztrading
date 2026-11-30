//+------------------------------------------------------------------+
//| IRC_Types.mqh - IRC HFT (Impulse Reversal & Continuation)         |
//| Enums, estruturas e estado global compartilhado pelos modulos.    |
//| LZ Trading                                                        |
//+------------------------------------------------------------------+
#ifndef IRC_TYPES_MQH
#define IRC_TYPES_MQH

#include <Trade/Trade.mqh>

#ifndef IRC_VERSION
#define IRC_VERSION      "1.00"
#endif
#ifndef IRC_FILEKEY
#define IRC_FILEKEY      IRC_ASSET   // pasta/nome dos CSV e do arquivo de estado (a versao ALAV usa outra, para nao misturar)
#endif
#define IRC_SCHEMA_EVT   "IRCE1"
#define IRC_SCHEMA_TRD   "IRCT1"
#define IRC_SCHEMA_FEED  "IRCF1"
#define IRC_SCHEMA_RAW   "IRCR1"
#define IRC_RING         16384     // pontos da serie de sinal em memoria
#define IRC_BASE_MAX     128       // amostras maximas do baseline de velocidade
#define IRC_MAX_TRADES_PER_IMPULSE 2   // invariante: 1 Fade + 1 Continuation
#define IRC_EPS          1e-9

//--- serie de preco do sinal (input)
enum IRC_PRICE_MODE
  {
   IRC_PRICE_AUTO      = 0,   // AUTO: valida o feed e escolhe LAST ou MID
   IRC_PRICE_LAST_ONLY = 1,   // Somente LAST (negocios)
   IRC_PRICE_MID_ONLY  = 2    // Somente MID ((Bid+Ask)/2)
  };

//--- maquina de estados (secao 10 da especificacao)
enum IRC_STATE
  {
   ST_BOOT = 0,
   ST_WARMUP,
   ST_IDLE,
   ST_IMPULSE_TRACKING,
   ST_EXHAUSTION_WAIT,
   ST_FADE_ENTRY_PENDING,
   ST_FADE_MANAGEMENT,
   ST_FADE_EXIT_PENDING,
   ST_CONTINUATION_SCAN,
   ST_CONTINUATION_ENTRY_PENDING,
   ST_CONTINUATION_MANAGEMENT,
   ST_CONTINUATION_EXIT_PENDING,
   ST_COOLDOWN,
   ST_FEED_RECOVERY,
   ST_RECOVERY_REQUIRED,
   ST_OWNERSHIP_CONFLICT,
   ST_DISABLED
  };

#define IRC_SER_NONE 0
#define IRC_SER_LAST 1
#define IRC_SER_MID  2

#define LEG_NONE 0
#define LEG_FADE 1
#define LEG_CONT 2

#define FEED_OK      0
#define FEED_STALE   1
#define FEED_BACKLOG 2
#define FEED_WARMUP  3

#define CP_OFF      0
#define CP_PULLBACK 1
#define CP_REACTION 2
#define CP_ARMED    3

//--- metricas de uma janela de ticks (unidade: tick negociavel do simbolo)
struct SIrcWin
  {
   double disp;      // deslocamento liquido (com sinal)
   double path;      // caminho percorrido
   double eff;       // eficiencia direcional
   double vel;       // |deslocamento| / segundo
   double svel;      // deslocamento / segundo (com sinal)
   double relVel;    // velocidade relativa ao baseline
   int    changes;   // alteracoes validas de preco
   int    up;
   int    down;
   long   elapsed;   // ms
   double pStart;
  };

//--- foto das metricas para a telemetria/painel
struct SIrcSnap
  {
   double disp, path, vel, relVel, eff, retr, cratio, cvel;
   long   pauseMs;
  };

//--- episodio de impulso
struct SIrcEpisode
  {
   string id;
   bool   active;
   int    dir;            // +1 impulso de alta, -1 de baixa
   double startPrice;
   double extreme;
   double waitExtreme;    // extremo no inicio da espera de exaustao
   long   startMsc;
   long   extremeMsc;
   long   detectMsc;
   double disp, path, vel, relVel, eff, spreadTicks;
   int    trades;         // entradas executadas no episodio (max 2)
   bool   fadeUsed;
   bool   contUsed;
   bool   contAllowed;
   bool   contInvalid;
   int    cphase;         // fase da microestrutura de continuacao
   double pullback;       // fundo (alta) / topo (baixa) da correcao
   double reaction;       // maxima/minima da reacao
   double trigger;        // referencia congelada de rompimento
   long   fadeCloseMsc;
   long   contDeadline;
   bool   fadeProfitable;
   double fadeGrossTicks;
   double fadeNetEst;
  };

//--- perna (operacao) em andamento
struct SIrcLeg
  {
   int    leg;            // LEG_FADE / LEG_CONT
   int    dir;            // +1 compra, -1 venda
   long   tradeId;
   ulong  ticket;
   ulong  ident;
   ulong  reqId;
   ulong  order;
   double volReq;
   double volFilled;
   double decisionPrice;
   double reqPrice;
   double fillPrice;
   double spreadEntry;
   long   decisionMsc;
   long   reqMsc;
   long   fillMsc;
   uint   entryRetcode;
   bool   rejected;
   double mfe;
   double mae;
   long   mfeMsc;
   bool   armed;
   int    gbCount;
   bool   exitReq;
   long   exitReqMsc;
   long   lastCloseTry;
   double exitReqPrice;
   double exitSpread;
   string exitReason;
   uint   exitRetcode;
   ulong  exitReqId;
   int    closeTries;
   bool   exitRejected;
   bool   recovered;
  };

//--- estado global
CTrade      g_trade;
int         g_state       = ST_BOOT;
SIrcEpisode g_ep;
SIrcLeg     g_leg;
SIrcSnap    g_snap;
int         g_epCounter   = 0;
long        g_tradeCounter= 0;
bool        g_isTester    = false;
bool        g_isHedging   = false;
double      g_bid = 0.0, g_ask = 0.0;
long        g_tickMsc     = 0;       // horario (feed) do ultimo tick processado
ulong       g_tickLocalMs = 0;       // GetTickCount64 no processamento desse tick
long        g_backlogMs   = 0;
long        g_cooldownUntil = 0;
bool        g_conflict    = false;
string      g_conflictWhy = "";
bool        g_instanceDup = false;
string      g_symErr      = "";
string      g_lastBlock   = "-";
string      g_lastExit    = "-";
bool        g_psDirty     = false;
//--- estatisticas da sessao
long g_stImpulses = 0, g_stFadeSignals = 0, g_stFade = 0, g_stCont = 0, g_stWin = 0, g_stLoss = 0;
double g_stNetEst = 0.0;
bool   g_uiPaused = false;   // pausa pelo painel LZ: so bloqueia NOVAS entradas (EX_Gate)

//+------------------------------------------------------------------+
//| "Agora" em ms no relogio do feed                                  |
//| Tester: tempo simulado. Ao vivo: ultimo tick + tempo local desde  |
//| o processamento (nao e latencia de rede).                         |
//+------------------------------------------------------------------+
long IRC_NowMsc()
  {
   if(g_isTester)
     {
      long t = (long)TimeCurrent() * 1000;
      return (t > g_tickMsc ? t : g_tickMsc);
     }
   if(g_tickMsc <= 0) return (long)TimeCurrent() * 1000;
   return g_tickMsc + (long)(GetTickCount64() - g_tickLocalMs);
  }

void IRC_LegReset()
  {
   g_leg.leg = LEG_NONE;      g_leg.dir = 0;            g_leg.tradeId = 0;
   g_leg.ticket = 0;          g_leg.ident = 0;          g_leg.reqId = 0;      g_leg.order = 0;
   g_leg.volReq = 0.0;        g_leg.volFilled = 0.0;
   g_leg.decisionPrice = 0.0; g_leg.reqPrice = 0.0;     g_leg.fillPrice = 0.0; g_leg.spreadEntry = 0.0;
   g_leg.decisionMsc = 0;     g_leg.reqMsc = 0;         g_leg.fillMsc = 0;
   g_leg.entryRetcode = 0;    g_leg.rejected = false;
   g_leg.mfe = 0.0;           g_leg.mae = 0.0;          g_leg.mfeMsc = 0;     g_leg.armed = false; g_leg.gbCount = 0;
   g_leg.exitReq = false;     g_leg.exitReqMsc = 0;     g_leg.lastCloseTry = 0;
   g_leg.exitReqPrice = 0.0;  g_leg.exitSpread = 0.0;   g_leg.exitReason = "";
   g_leg.exitRetcode = 0;     g_leg.exitReqId = 0;      g_leg.closeTries = 0; g_leg.exitRejected = false;
   g_leg.recovered = false;
  }

void IRC_EpReset()
  {
   g_ep.id = "";            g_ep.active = false;     g_ep.dir = 0;
   g_ep.startPrice = 0.0;   g_ep.extreme = 0.0;      g_ep.waitExtreme = 0.0;
   g_ep.startMsc = 0;       g_ep.extremeMsc = 0;     g_ep.detectMsc = 0;
   g_ep.disp = 0.0; g_ep.path = 0.0; g_ep.vel = 0.0; g_ep.relVel = 0.0; g_ep.eff = 0.0; g_ep.spreadTicks = 0.0;
   g_ep.trades = 0;         g_ep.fadeUsed = false;   g_ep.contUsed = false;
   g_ep.contAllowed = true; g_ep.contInvalid = false;
   g_ep.cphase = CP_OFF;    g_ep.pullback = 0.0;     g_ep.reaction = 0.0;  g_ep.trigger = 0.0;
   g_ep.fadeCloseMsc = 0;   g_ep.contDeadline = 0;
   g_ep.fadeProfitable = false; g_ep.fadeGrossTicks = 0.0; g_ep.fadeNetEst = 0.0;
  }

void IRC_SnapReset()
  {
   g_snap.disp = 0; g_snap.path = 0; g_snap.vel = 0; g_snap.relVel = 0; g_snap.eff = 0;
   g_snap.retr = 0; g_snap.cratio = 0; g_snap.cvel = 0; g_snap.pauseMs = 0;
  }

string IRC_StName(const int s)
  {
   switch(s)
     {
      case ST_BOOT:                       return "BOOT";
      case ST_WARMUP:                     return "WARMUP";
      case ST_IDLE:                       return "IDLE";
      case ST_IMPULSE_TRACKING:           return "IMPULSE_TRACKING";
      case ST_EXHAUSTION_WAIT:            return "EXHAUSTION_WAIT";
      case ST_FADE_ENTRY_PENDING:         return "FADE_ENTRY_PENDING";
      case ST_FADE_MANAGEMENT:            return "FADE_MANAGEMENT";
      case ST_FADE_EXIT_PENDING:          return "FADE_EXIT_PENDING";
      case ST_CONTINUATION_SCAN:          return "CONTINUATION_SCAN";
      case ST_CONTINUATION_ENTRY_PENDING: return "CONTINUATION_ENTRY_PENDING";
      case ST_CONTINUATION_MANAGEMENT:    return "CONTINUATION_MANAGEMENT";
      case ST_CONTINUATION_EXIT_PENDING:  return "CONTINUATION_EXIT_PENDING";
      case ST_COOLDOWN:                   return "COOLDOWN";
      case ST_FEED_RECOVERY:              return "FEED_RECOVERY";
      case ST_RECOVERY_REQUIRED:          return "RECOVERY_REQUIRED";
      case ST_OWNERSHIP_CONFLICT:         return "OWNERSHIP_CONFLICT";
      case ST_DISABLED:                   return "DISABLED";
     }
   return "?";
  }

string IRC_LegName(const int leg)
  {
   if(leg == LEG_FADE) return "FADE";
   if(leg == LEG_CONT) return "CONTINUATION";
   return "NONE";
  }

string IRC_D(const double v, const int n) { return DoubleToString(v, n); }
string IRC_L(const long v)               { return IntegerToString(v); }

#endif
