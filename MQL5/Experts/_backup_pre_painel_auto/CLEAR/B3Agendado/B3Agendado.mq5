//+------------------------------------------------------------------+
//|                                                   B3Agendado.mq5 |
//|                                   LZ Trading — EA B3 agendado    |
//|                                                                  |
//| Entradas a mercado em horários fixos (HH:MM) para WIN/WDO (B3).  |
//| Uma instância por gráfico/contrato. Opera somente _Symbol.       |
//|                                                                  |
//| RISCO REAL (leia): Stop Loss DESATIVADO por padrão. Sem SL, a    |
//| posição fica exposta a qualquer movimento contrário, gap, leilão |
//| e chamada de margem até que uma saída habilitada a feche:        |
//| TP por pontos, TP monetário, meta diária (se configurada para    |
//| fechar) ou fechamento de fim de pregão (17:30, ligado por        |
//| padrão). TP monetário, meta diária e fechamento 17:30 dependem   |
//| do terminal ligado e conectado; o EA não garante preço nem       |
//| execução.                                                        |
//|                                                                  |
//| v1.01: sexta-feira encerra novas entradas após 12:30 (inclusivo),|
//|        sem fechar posição (InpFridayCutoffEnable).               |
//| v1.02: opção de somar contratos na mesma direção com posição     |
//|        aberta (InpAllowStacking, desligada; limite só pela margem|
//|        ou InpStackMaxContracts). Direção oposta segue ignorada.  |
//| v1.03: painel em canvas (B3A_Panel.mqh): ganhas/perdidas, lucro e|
//|        perda líquidos realizados, semana/mês/ano, meta, operações|
//|        em andamento, zona da operação. Só exibição.              |
//| v1.04: InpPositionMode (padrão INDEPENDENTE): cada horário é uma |
//|        operação própria com TP próprio (hedging). TP também pelo |
//|        último negócio validado (InpTPTriggerByLastTrade).        |
//|                                                                  |
//| Não há grid, martingale, recuperação, piramidagem, trailing,     |
//| break-even, reversão, saída por tempo em posição ou por sinal.   |
//+------------------------------------------------------------------+
#property copyright   "LZ Trading"
#property version     "1.04"
#property description "Entradas a mercado em horarios fixos para WIN/WDO (B3)."
#property description "Stop Loss DESATIVADO por padrao. Sem grid, martingale, trailing ou reversao."
#property description "Saidas apenas: TP pontos, TP R$, meta diaria, fechamento 17:30 (se ativos)."

#include <Trade/Trade.mqh>
#include "B3A_Panel.mqh"

#define EA_NAME     "B3Agendado"
#define EA_VERSION  "1.04"
#define CSV_SCHEMA  "B3A-1"

//--- enums de configuração
enum ENUM_ASSET_PROFILE
{
   PROFILE_AUTO = 0,   // AUTO (detecta WIN/WDO no nome do símbolo)
   PROFILE_WIN  = 1,   // WIN (mini índice)
   PROFILE_WDO  = 2    // WDO (mini dólar)
};

enum ENUM_SCHED_CLOCK
{
   CLOCK_SERVER   = 0, // Horário do servidor (TimeTradeServer)
   CLOCK_LOCAL_PC = 1  // Horário local do computador (TimeLocal)
};

enum ENUM_POINT_UNIT
{
   UNIT_PRICE     = 0, // 1 ponto = 1,0 no preço cotado (padrão B3)
   UNIT_MT5_POINT = 1  // 1 ponto = SYMBOL_POINT do MT5
};

enum ENUM_POS_MODE
{
   POSMODE_INDEPENDENT = 0, // Cada horário = operação própria com TP próprio (conta hedging)
   POSMODE_SINGLE      = 1, // Uma posição por vez (horário com posição aberta é descartado)
   POSMODE_STACK       = 2  // Somar na mesma direção (TP sobre o preço médio do grupo)
};

enum ENUM_FILL_POLICY
{
   FILLPOL_AUTO   = 0, // AUTO (pelo símbolo, com fallback se a corretora recusar)
   FILLPOL_FOK    = 1, // FOK
   FILLPOL_IOC    = 2, // IOC
   FILLPOL_RETURN = 3  // RETURN
};

//--- status persistido de cada horário (valor da GlobalVariable)
enum ENUM_SLOT_STATUS
{
   ST_PENDING       = 0, // ainda não processado hoje
   ST_SENDING       = 1, // ordem sendo enviada / aguardando confirmação
   ST_CONFIRMED     = 2, // entrada confirmada
   ST_REJECTED      = 3, // ordem rejeitada / não executada
   ST_AMBIGUOUS     = 4, // resultado não comprovado (nunca repetido)
   ST_SKIP_POSITION = 5, // ignorado: posição/ordem do EA aberta
   ST_SKIP_EXPIRED  = 6, // ignorado: janela expirou sem condições
   ST_SKIP_BLOCKED  = 7  // ignorado: bloqueio definitivo (janela, meta, desabilitado...)
};

//==================================================================//
//                              INPUTS                              //
//==================================================================//
input group "══════ 01 | IDENTIFICAÇÃO ══════"
input long   InpMagicNumber  = 20261025; // Magic Number (não-zero; igual em WIN/WDO = meta combinada)
input string InpOrderComment = "B3A";    // Prefixo do comentário das ordens (máx. 20 caracteres)

input group "══════ 02 | SÍMBOLO E PERFIL ══════"
input ENUM_ASSET_PROFILE InpAssetProfile = PROFILE_AUTO; // Perfil do ativo
input ENUM_POINT_UNIT    InpPointUnit    = UNIT_PRICE;   // Unidade de "pontos" para TP/SL/spread

input group "══════ 03 | AGENDA DE ENTRADAS ══════"
input bool   InpEnableBuy    = true;                                   // Executar agenda de COMPRA
input bool   InpEnableSell   = true;                                   // Executar agenda de VENDA
input string InpWINBuyTimes  = "09:15,09:30,09:45,10:30,10:45,12:30";  // WIN COMPRA (HH:MM, separados por vírgula)
input string InpWINSellTimes = "";                                     // WIN VENDA (vazio = nenhuma)
input string InpWDOBuyTimes  = "09:05,10:05,11:00,13:50,14:20";        // WDO COMPRA (HH:MM, separados por vírgula)
input string InpWDOSellTimes = "09:10,10:50";                          // WDO VENDA (HH:MM, separados por vírgula)

input group "══════ 04 | FILTROS DE EXECUÇÃO ══════"
input double InpMaxSpreadPoints    = 0;  // Spread máximo (pontos, ver unidade; 0 = sem filtro)
input int    InpMaxQuoteAgeSeconds = 15; // Idade máxima da última cotação (segundos)

input group "══════ 05 | RELÓGIO E JANELA DE ENTRADAS ══════"
input ENUM_SCHED_CLOCK InpScheduleClockMode = CLOCK_SERVER; // Relógio usado pela agenda
input int    InpServerToScheduleOffsetMinutes = 0;          // Offset somado ao relógio escolhido (minutos)
input string InpEntryStartTime     = "09:00";               // Início de novas entradas (HH:MM, inclusivo)
input string InpEntryEndTime       = "17:00";               // Fim de novas entradas (HH:MM, exclusivo)
input int    InpEntryWindowSeconds = 5;                     // Tolerância após o horário agendado (segundos, 1-59)
input bool   InpFridayCutoffEnable = true;                  // Sexta-feira: encerrar novas entradas mais cedo
input string InpFridayLastEntryTime = "12:30";              // Sexta: último horário de entrada (HH:MM, INCLUSIVO; não fecha posição)

input group "══════ 06 | EXECUÇÃO ══════"
input int              InpMaxDeviationPoints    = 50;           // Desvio máximo (SYMBOL_POINT; ignorado em execução bolsa)
input ENUM_FILL_POLICY InpFillingMode           = FILLPOL_AUTO; // Política de preenchimento
input int              InpConfirmTimeoutSeconds = 20;           // Prazo para confirmar entrada/saída (segundos)
input int              InpCloseRetrySeconds     = 5;            // Intervalo entre tentativas de fechamento (segundos)

input group "══════ 07 | GESTÃO DE RISCO ══════"
input int    InpContracts = 1; // Contratos por entrada (validado contra min/max/step do símbolo)
input ENUM_POS_MODE InpPositionMode = POSMODE_INDEPENDENT; // Como cada horário vira operação
input bool   InpStackUseMaxContracts = false; // Limitar o total de contratos abertos (sem limite = só a margem)
input int    InpStackMaxContracts    = 10;    // Máximo de contratos abertos (só com o limite ativo)

input group "══════ 08 | STOP LOSS (desativado) ══════"
input bool   InpEnableStopLoss = false; // Usar Stop Loss (padrão: NÃO)
input double InpStopLossPoints = 0;     // Distância do SL (pontos, ver unidade) — só com SL ativo

input group "══════ 09 | PROFIT / ALVO ══════"
input bool   InpEnableTPPoints     = false; // Usar TP por pontos
input double InpTPPoints           = 0;     // TP: movimento favorável (pontos, ver unidade)
input bool   InpTPPointsServerSide = true;  // Também registrar o TP na corretora (servidor)
input bool   InpTPTriggerByLastTrade = true; // TP também quando um NEGÓCIO sai no alvo (como ordem limitada); last validado pelo bid/ask
input bool   InpEnableTPMoney      = false; // Usar TP monetário
input double InpTPMoney            = 0;     // TP: lucro da posição (moeda da conta, ex.: R$)

input group "══════ 10 | FECHAMENTO DE FIM DE PREGÃO ══════"
input bool   InpEnableForceClose = true;    // Fechar posição do EA no horário final
input string InpForceCloseTime   = "17:30"; // Horário do fechamento (HH:MM)

input group "══════ 11 | META DIÁRIA ══════"
input bool   InpEnableDailyTarget           = false; // Usar meta diária positiva
input double InpDailyTargetMoney            = 0;     // Meta do dia (moeda da conta, ex.: R$)
input bool   InpDailyTargetIncludesFloating = true;  // Meta considera realizado + flutuante
input bool   InpClosePositionOnDailyTarget  = true;  // Ao bater a meta, fechar posição do EA

input double InpExtraCostPerContractSide   = 0;     // Custo extra por contrato por lado não lançado pela corretora (R$; painel e meta)

input group "══════ 12 | PAINEL ══════"
input bool   InpShowPanel       = true;  // Painel gráfico (canvas)
input int    InpPanelX          = 10;    // Posição X do painel (px)
input int    InpPanelY          = 25;    // Posição Y do painel (px)
input bool   InpPanelAnimate    = true;  // Animar as barras quando os valores mudam
input bool   InpPanelHideTradeHistory = true; // Ocultar setas/linhas de negociações do gráfico (ficam por cima do painel)
input bool   InpStatsAllSymbols = true;  // Resultados: todos os ativos do Magic (false = só este símbolo)
input bool   InpShowComment     = false; // Diagnóstico em texto (Comment) quando o painel estiver desligado

input group "══════ 13 | TELEMETRIA / CSV ══════"
input bool   InpEnableCSVLog = true; // Gravar eventos em CSV (MQL5\Files\B3Agendado)

//==================================================================//
//                              ESTADO                              //
//==================================================================//
struct SSlot
{
   int    sec;        // segundo do dia (relógio da agenda)
   int    dir;        // +1 compra, -1 venda
   string hhmm;       // texto original normalizado "HH:MM"
   int    status;     // ENUM_SLOT_STATUS
   string lastBlock;  // último bloqueio transitório dentro da janela
};

CTrade  g_trade;
SSlot   g_slots[];

ENUM_ASSET_PROFILE      g_profile = PROFILE_AUTO;
string                  g_profileName = "";
string                  g_buyList = "", g_sellList = "";
int                     g_startSec = 0, g_endSec = 0, g_forceSec = 0;
int                     g_friEndSec = 0;      // sexta: fim EXCLUSIVO = último minuto permitido + 60 s
bool                    g_isFriday  = false;  // dia da semana do relógio da agenda
double                  g_point = 0, g_tick = 0, g_unit = 1.0;
int                     g_digits = 0;
double                  g_volume = 0;
bool                    g_netting = true;
string                  g_marginModeText = "";
ENUM_ORDER_TYPE_FILLING g_fill = ORDER_FILLING_RETURN;
string                  g_gvPrefix = "";
bool                    g_isTester = false;

int      g_curDate        = 0;      // yyyymmdd do relógio da agenda
bool     g_targetLatched  = false;  // meta diária atingida hoje
double   g_dayRealized    = 0;
double   g_dayFloating    = 0;
datetime g_lastRealizedAt = 0;

bool     g_busy = false;

// entrada aguardando confirmação
bool     g_entryPending  = false;
int      g_entrySlot     = -1;
ulong    g_entryOrder    = 0;
double   g_entryReqPrice = 0;
datetime g_entrySentAt   = 0;
bool     g_entryWaitLog  = false;
double   g_entryPrevVol   = 0;   // volume do EA no símbolo antes do envio (soma de contratos)
int      g_entryPrevCount = 0;   // nº de posições do EA antes do envio (hedging)
double   g_entryExecPrice = 0;   // preço informado pelo servidor na execução

// saída em andamento
bool     g_exitInFlight    = false;
ulong    g_exitTicket      = 0;
long     g_exitPosId       = 0;
string   g_exitReason      = "";
datetime g_exitSentAt      = 0;
datetime g_exitLastAttempt = 0;
int      g_exitFails       = 0;
datetime g_exitDeferLogAt  = 0;

// acompanhamento de posição
ulong    g_trackedPos   = 0;
long     g_trackedPosId = 0;
ulong    g_volWarnedPos = 0;
bool     g_foreignLogged = false;

datetime g_clockWarnAt = 0;
string   g_lastEvent   = "";
string   g_lastClosedText = "";   // última operação encerrada (painel)
bool     g_indep = false;          // modo efetivo: cada horário uma posição com TP próprio (só hedging)
bool     g_stack = false;          // modo efetivo: soma na mesma direção com preço médio
string   g_groupExitReason = "";  // saída disparada para o grupo de posições (hedging com soma)
string   g_groupExitDetail = "";
double   g_groupExitSum = 0;      // resultado acumulado do grupo que está sendo fechado
int      g_groupExitN   = 0;

// estatísticas do painel (recalculadas só em eventos de negociação, virada do dia ou a cada 60 s)
CB3APanel g_panel;
bool      g_panelOn    = false;
bool      g_statsDirty = true;
datetime  g_statsAt    = 0;
datetime  g_lastProcSec = 0;
int       g_stWinsDay = 0, g_stLossDay = 0, g_stWinsMonth = 0, g_stLossMonth = 0, g_stZeroDay = 0;
double    g_stProfitDay = 0, g_stLossDayAbs = 0, g_stNetDay = 0, g_stWeek = 0, g_stMonth = 0, g_stYear = 0;

struct SOpenLeg
{
   int      dir;
   datetime time;       // servidor
   double   price;
   double   vol;
   double   comm;       // comissão lançada no deal de entrada
   string   hhmm;       // horário agendado (do comentário) ou da execução
   bool     ctxOk;
   double   rangePct;   // posição do preço no range do dia até a entrada (0..1)
   double   vsOpen;     // pontos vs abertura do dia
   double   rangePts;   // range do dia até a entrada (pontos)
};
SOpenLeg  g_legs[];
bool     g_sessionUnknownLogged = false;

//==================================================================//
//                         UTILITÁRIOS                              //
//==================================================================//
datetime ServerNow()
{
   datetime t = TimeTradeServer();
   if(t <= 0) t = TimeCurrent();
   return t;
}

// Relógio da agenda = relógio escolhido + offset. ok=false se indisponível.
datetime SchedNow(bool &ok)
{
   datetime base = (InpScheduleClockMode == CLOCK_SERVER) ? ServerNow() : TimeLocal();
   ok = (base > D'2000.01.01');
   return base + (datetime)(InpServerToScheduleOffsetMinutes * 60);
}

int SecOfDay(const datetime t)
{
   MqlDateTime d;
   TimeToStruct(t, d);
   return d.hour * 3600 + d.min * 60 + d.sec;
}

int DateKey(const datetime t)
{
   MqlDateTime d;
   TimeToStruct(t, d);
   return d.year * 10000 + d.mon * 100 + d.day;
}

string Hhmm(const int sec)
{
   return StringFormat("%02d:%02d", sec / 3600, (sec % 3600) / 60);
}

string Hhmmss(const datetime t)
{
   return TimeToString(t, TIME_SECONDS);
}

string Ts(const datetime t)
{
   return TimeToString(t, TIME_DATE | TIME_SECONDS);
}

string Px(const double p)
{
   return DoubleToString(p, g_digits);
}

string SideText(const int dir)
{
   return dir > 0 ? "COMPRA" : (dir < 0 ? "VENDA" : "-");
}

bool FridayCutActive()
{
   return InpFridayCutoffEnable && g_isFriday;
}

// Fim EXCLUSIVO das novas entradas no dia corrente (sexta pode encerrar mais cedo).
int EntryEndSec()
{
   return FridayCutActive() ? MathMin(g_endSec, g_friEndSec) : g_endSec;
}

string EntryWindowText()
{
   if(FridayCutActive() && g_friEndSec < g_endSec)
      return StringFormat("%s-%s (sexta: último horário %s inclusivo)", InpEntryStartTime, InpFridayLastEntryTime, InpFridayLastEntryTime);
   return StringFormat("%s-%s (fim exclusivo)", InpEntryStartTime, InpEntryEndTime);
}

double PtsToPrice(const double pts)
{
   return pts * g_unit;
}

// Arredonda ao tick: mode 0 = mais próximo, +1 = para cima, -1 = para baixo
double TickRound(const double price, const int mode)
{
   if(g_tick <= 0) return NormalizeDouble(price, g_digits);
   double n = price / g_tick;
   double k;
   if(mode > 0)      k = MathCeil(n - 1e-9);
   else if(mode < 0) k = MathFloor(n + 1e-9);
   else              k = MathRound(n);
   return NormalizeDouble(k * g_tick, g_digits);
}

string StatusText(const int st)
{
   switch(st)
   {
      case ST_PENDING:       return "PENDENTE";
      case ST_SENDING:       return "ENVIANDO";
      case ST_CONFIRMED:     return "EXECUTADA";
      case ST_REJECTED:      return "REJEITADA";
      case ST_AMBIGUOUS:     return "AMBIGUA";
      case ST_SKIP_POSITION: return "IGNORADA_POSICAO";
      case ST_SKIP_EXPIRED:  return "IGNORADA_EXPIROU";
      case ST_SKIP_BLOCKED:  return "IGNORADA_BLOQUEIO";
   }
   return "?";
}

bool RcAccepted(const uint rc)
{
   return rc == TRADE_RETCODE_DONE || rc == TRADE_RETCODE_DONE_PARTIAL || rc == TRADE_RETCODE_PLACED;
}

// Retcodes cujo efeito real não é conhecido: exigem reconciliação, nunca nova tentativa às cegas.
bool RcAmbiguous(const uint rc)
{
   return rc == 0 || rc == TRADE_RETCODE_TIMEOUT || rc == TRADE_RETCODE_CONNECTION || rc == TRADE_RETCODE_ERROR;
}

string CsvSafe(string s)
{
   StringReplace(s, ";", ",");
   StringReplace(s, "\r", " ");
   StringReplace(s, "\n", " ");
   return s;
}

string SymbolTag()
{
   string s = _Symbol, out = "";
   for(int i = 0; i < StringLen(s); i++)
   {
      ushort c = StringGetCharacter(s, i);
      if((c >= '0' && c <= '9') || (c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z'))
         out += ShortToString(c);
   }
   if(StringLen(out) > 14)
   {
      uint h = 5381;
      for(int i = 0; i < StringLen(s); i++) h = h * 33 + StringGetCharacter(s, i);
      out = StringSubstr(out, 0, 6) + StringFormat("%08X", h);
   }
   return out;
}

//==================================================================//
//                       LOG / CSV (telemetria)                     //
//==================================================================//
void CsvWrite(const string evt, const string reason, const string detail, const string slot, const string side,
              const ulong order, const ulong deal, const ulong pos, const double preq, const double pexec,
              const double vol, const uint rc, const string rcdesc, const double profit)
{
   if(!InpEnableCSVLog) return;
   datetime srv = ServerNow();
   // um arquivo por mês (data do servidor)
   string fname = StringFormat("B3Agendado\\B3A_%s_%I64d_%d.csv", SymbolTag(), InpMagicNumber, DateKey(srv) / 100);
   int h = FileOpen(fname, FILE_READ | FILE_WRITE | FILE_TXT | FILE_ANSI | FILE_SHARE_READ | FILE_SHARE_WRITE);
   if(h == INVALID_HANDLE)
   {
      PrintFormat("[%s] CSV_ERROR | não abriu %s (erro %d)", EA_NAME, fname, GetLastError());
      return;
   }
   if(FileSize(h) == 0)
      FileWriteString(h, "schema_version;timestamp_utc;server_time;local_time;sched_time;ea_name;ea_version;"
                         "symbol;profile;magic;event_type;slot;side;reason_code;reason_detail;order;deal;position;"
                         "price_req;price_exec;volume;retcode;retcode_description;position_profit;"
                         "daily_realized;daily_floating;bid;ask;spread\r\n");
   FileSeek(h, 0, SEEK_END);
   bool ok;
   datetime sn = SchedNow(ok);
   MqlTick tk;
   double bid = 0, ask = 0;
   if(SymbolInfoTick(_Symbol, tk)) { bid = tk.bid; ask = tk.ask; }
   string line = StringFormat("%s;%s;%s;%s;%s;%s;%s;%s;%s;%I64d;%s;%s;%s;%s;%s;%I64u;%I64u;%I64u;%s;%s;%s;%u;%s;%s;%s;%s;%s;%s;%s",
                              CSV_SCHEMA, Ts(TimeGMT()), Ts(srv), Ts(TimeLocal()), ok ? Ts(sn) : "",
                              EA_NAME, EA_VERSION, _Symbol, g_profileName, InpMagicNumber,
                              evt, slot, side, CsvSafe(reason), CsvSafe(detail),
                              order, deal, pos,
                              preq > 0 ? Px(preq) : "", pexec > 0 ? Px(pexec) : "",
                              vol > 0 ? DoubleToString(vol, 2) : "", rc, CsvSafe(rcdesc),
                              DoubleToString(profit, 2), DoubleToString(g_dayRealized, 2), DoubleToString(g_dayFloating, 2),
                              Px(bid), Px(ask), (bid > 0 && ask > 0) ? DoubleToString((ask - bid) / g_unit, 2) : "");
   FileWriteString(h, line + "\r\n");
   FileClose(h);
}

// Evento único: Journal (Experts) + CSV.
void Ev(const string evt, const string reason, const string detail = "", const int slot = -1,
        const ulong order = 0, const ulong deal = 0, const ulong pos = 0,
        const double preq = 0, const double pexec = 0, const double vol = 0,
        const uint rc = 0, const string rcdesc = "", const double profit = 0)
{
   string slotTxt = "", sideTxt = "";
   if(slot >= 0 && slot < ArraySize(g_slots))
   {
      slotTxt = g_slots[slot].hhmm;
      sideTxt = SideText(g_slots[slot].dir);
   }
   string msg = StringFormat("[%s] %s", EA_NAME, evt);
   if(slotTxt != "")  msg += " | " + slotTxt + " " + sideTxt;
   if(reason != "")   msg += " | " + reason;
   if(detail != "")   msg += " | " + detail;
   if(order > 0)      msg += StringFormat(" | ordem=%I64u", order);
   if(deal > 0)       msg += StringFormat(" deal=%I64u", deal);
   if(pos > 0)        msg += StringFormat(" pos=%I64u", pos);
   if(preq > 0)       msg += " | req=" + Px(preq);
   if(pexec > 0)      msg += " exec=" + Px(pexec);
   if(vol > 0)        msg += " vol=" + DoubleToString(vol, 2);
   if(rc > 0 || rcdesc != "") msg += StringFormat(" | retcode=%u %s", rc, rcdesc);
   if(profit != 0)    msg += " | resultado=" + DoubleToString(profit, 2);
   Print(msg);
   g_lastEvent = Hhmmss(ServerNow()) + " " + evt + (slotTxt != "" ? " " + slotTxt : "") + (reason != "" ? " " + reason : "");
   CsvWrite(evt, reason, detail, slotTxt, sideTxt, order, deal, pos, preq, pexec, vol, rc, rcdesc, profit);
}

//==================================================================//
//                      PERSISTÊNCIA (GlobalVariables)              //
//==================================================================//
string SlotKey(const int date, const int i)
{
   string hm = g_slots[i].hhmm;
   StringReplace(hm, ":", "");
   return StringFormat("%s_%d_%s%s", g_gvPrefix, date, hm, g_slots[i].dir > 0 ? "B" : "S");
}

string TargetKey(const int date)
{
   return StringFormat("%s_%d_DT", g_gvPrefix, date);
}

bool GvWrite(const string key, const double value)
{
   if(GlobalVariableSet(key, value) == 0)
   {
      Ev("PERSIST_ERROR", "GlobalVariableSet falhou", StringFormat("%s erro=%d", key, GetLastError()));
      return false;
   }
   GlobalVariablesFlush();
   return true;
}

void MarkSlot(const int i, const int status)
{
   g_slots[i].status = status;
   if(g_curDate > 0) GvWrite(SlotKey(g_curDate, i), status);
}

// Remove registros de dias anteriores desta instância (conta+magic+símbolo).
void CleanupOldGlobals(const int today)
{
   string pre = g_gvPrefix + "_";
   for(int i = GlobalVariablesTotal() - 1; i >= 0; i--)
   {
      string name = GlobalVariableName(i);
      if(StringFind(name, pre) != 0) continue;
      int d = (int)StringToInteger(StringSubstr(name, StringLen(pre), 8));
      if(d > 0 && d < today) GlobalVariableDel(name);
   }
}

//==================================================================//
//                     POSIÇÕES / ORDENS DO EA                      //
//==================================================================//
bool IsOurPositionSelected()
{
   return PositionGetString(POSITION_SYMBOL) == _Symbol && PositionGetInteger(POSITION_MAGIC) == InpMagicNumber;
}

// Conta posições do EA neste símbolo; devolve a primeira.
int CountOurPositions(ulong &ticket)
{
   int n = 0;
   ticket = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong t = PositionGetTicket(i);
      if(t == 0) continue;
      if(!IsOurPositionSelected()) continue;
      if(n == 0) ticket = t;
      n++;
   }
   return n;
}

// Volume total do EA no símbolo; dir = +1/-1 da posição (0 sem posição, 2 se houver direções misturadas).
// avg = preço médio ponderado por volume (netting: o próprio preço da posição; hedging: média das posições do EA).
double OurExposure(int &count, int &dir, double &avg)
{
   double vol = 0, pv = 0;
   count = 0;
   dir = 0;
   avg = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong t = PositionGetTicket(i);
      if(t == 0 || !IsOurPositionSelected()) continue;
      int d = PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY ? +1 : -1;
      dir = (count == 0 || dir == d) ? d : 2;
      double v = PositionGetDouble(POSITION_VOLUME);
      vol += v;
      pv  += v * PositionGetDouble(POSITION_PRICE_OPEN);
      count++;
   }
   if(vol > 0) avg = pv / vol;
   return vol;
}

double OurExposure(int &count, int &dir)
{
   double avg;
   return OurExposure(count, dir, avg);
}

// Netting: posição do símbolo que NÃO é do EA (manual/outro EA). Qualquer ordem nossa se misturaria a ela.
bool HasForeignPosition(ulong &ticket, long &magic)
{
   ticket = 0;
   magic = 0;
   if(!g_netting) return false;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong t = PositionGetTicket(i);
      if(t == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if(PositionGetInteger(POSITION_MAGIC) == InpMagicNumber) continue;
      ticket = t;
      magic = PositionGetInteger(POSITION_MAGIC);
      return true;
   }
   return false;
}

bool HasOurPendingOrders()
{
   for(int i = OrdersTotal() - 1; i >= 0; i--)
   {
      ulong t = OrderGetTicket(i);
      if(t == 0) continue;
      if(OrderGetString(ORDER_SYMBOL) == _Symbol && OrderGetInteger(ORDER_MAGIC) == InpMagicNumber) return true;
   }
   return false;
}

//==================================================================//
//                     CONDIÇÕES DE NEGOCIAÇÃO                      //
//==================================================================//
bool SessionOpen(const datetime serverT)
{
   MqlDateTime d;
   TimeToStruct(serverT, d);
   int s = d.hour * 3600 + d.min * 60 + d.sec;
   bool any = false;
   for(uint k = 0; k < 10; k++)
   {
      datetime from, to;
      if(!SymbolInfoSessionTrade(_Symbol, (ENUM_DAY_OF_WEEK)d.day_of_week, k, from, to)) break;
      any = true;
      int f = (int)from, t = (int)to;
      if(t <= f) t += 86400;
      if(s >= f && s < t) return true;
   }
   if(any) return false;

   // Nenhuma sessão no dia: se o símbolo tem sessões em outros dias, o dia é fechado (fim de semana/feriado).
   for(int wd = 0; wd < 7; wd++)
   {
      datetime from, to;
      if(SymbolInfoSessionTrade(_Symbol, (ENUM_DAY_OF_WEEK)wd, 0, from, to)) return false;
   }
   // Símbolo sem nenhuma sessão cadastrada: não há dado para bloquear; o servidor decide (retcode).
   if(!g_sessionUnknownLogged)
   {
      g_sessionUnknownLogged = true;
      Ev("SESSION_UNKNOWN", "símbolo sem sessão de negociação cadastrada", "validação fica a cargo do retcode do servidor");
   }
   return true;
}

// dir: +1 compra, -1 venda, 0 fechamento.
bool CanTradeNow(const int dir, string &why)
{
   if(!g_isTester && !TerminalInfoInteger(TERMINAL_CONNECTED)) { why = "TERMINAL_DESCONECTADO"; return false; }
   if(!TerminalInfoInteger(TERMINAL_TRADE_ALLOWED))            { why = "ALGOTRADING_DESLIGADO_NO_TERMINAL"; return false; }
   if(!MQLInfoInteger(MQL_TRADE_ALLOWED))                      { why = "ALGOTRADING_DESLIGADO_NO_EA"; return false; }
   if(!AccountInfoInteger(ACCOUNT_TRADE_ALLOWED))              { why = "CONTA_SEM_PERMISSAO_DE_NEGOCIACAO"; return false; }
   if(!AccountInfoInteger(ACCOUNT_TRADE_EXPERT))               { why = "CONTA_NAO_PERMITE_EA"; return false; }
   long mode = SymbolInfoInteger(_Symbol, SYMBOL_TRADE_MODE);
   if(mode == SYMBOL_TRADE_MODE_DISABLED)                      { why = "SIMBOLO_DESABILITADO"; return false; }
   if(dir > 0 && (mode == SYMBOL_TRADE_MODE_SHORTONLY || mode == SYMBOL_TRADE_MODE_CLOSEONLY)) { why = "SIMBOLO_NAO_ACEITA_COMPRA"; return false; }
   if(dir < 0 && (mode == SYMBOL_TRADE_MODE_LONGONLY  || mode == SYMBOL_TRADE_MODE_CLOSEONLY)) { why = "SIMBOLO_NAO_ACEITA_VENDA"; return false; }
   if(!SessionOpen(ServerNow()))                               { why = "MERCADO_FECHADO_FORA_DA_SESSAO"; return false; }
   return true;
}

// why = código estável (usado para não repetir log); detail = valores do momento.
bool QuoteOk(MqlTick &tk, string &why, string &detail)
{
   if(!SymbolInfoTick(_Symbol, tk))                  { why = "SEM_COTACAO"; detail = ""; return false; }
   if(tk.bid <= 0 || tk.ask <= 0 || tk.ask < tk.bid) { why = "COTACAO_INVALIDA"; detail = StringFormat("bid=%s ask=%s", Px(tk.bid), Px(tk.ask)); return false; }
   long age = (long)(ServerNow() - tk.time);
   if(age > InpMaxQuoteAgeSeconds)                   { why = "COTACAO_ANTIGA"; detail = StringFormat("idade=%ds > máx=%ds", (int)age, InpMaxQuoteAgeSeconds); return false; }
   return true;
}

//==================================================================//
//                  ENVIO COM FALLBACK DE PREENCHIMENTO             //
//==================================================================//
int FillCandidates(ENUM_ORDER_TYPE_FILLING &c[])
{
   ArrayResize(c, 0);
   int n = 0;
   ArrayResize(c, 1);
   c[0] = g_fill;
   n = 1;
   if(InpFillingMode != FILLPOL_AUTO) return n;
   ENUM_ORDER_TYPE_FILLING all[3] = { ORDER_FILLING_RETURN, ORDER_FILLING_IOC, ORDER_FILLING_FOK };
   for(int k = 0; k < 3; k++)
   {
      if(all[k] == g_fill) continue;
      ArrayResize(c, n + 1);
      c[n++] = all[k];
   }
   return n;
}

// Envia ordem a mercado. Só troca o preenchimento se a corretora recusar com INVALID_FILL (nada foi executado).
uint SendMarket(const int dir, const double sl, const string cmt)
{
   ENUM_ORDER_TYPE_FILLING c[];
   int n = FillCandidates(c);
   uint rc = 0;
   for(int k = 0; k < n; k++)
   {
      g_trade.SetTypeFilling(c[k]);
      if(dir > 0) g_trade.Buy(g_volume, _Symbol, 0.0, sl, 0.0, cmt);
      else        g_trade.Sell(g_volume, _Symbol, 0.0, sl, 0.0, cmt);
      rc = g_trade.ResultRetcode();
      if(rc == TRADE_RETCODE_INVALID_FILL && k < n - 1)
      {
         Ev("FILL_FALLBACK", "corretora recusou o preenchimento (nada executado)",
            EnumToString(c[k]) + " -> " + EnumToString(c[k + 1]), -1, 0, 0, 0, 0, 0, 0, rc, g_trade.ResultRetcodeDescription());
         continue;
      }
      if(RcAccepted(rc)) g_fill = c[k];
      break;
   }
   g_trade.SetTypeFilling(g_fill);
   return rc;
}

uint ClosePosition(const ulong ticket)
{
   ENUM_ORDER_TYPE_FILLING c[];
   int n = FillCandidates(c);
   uint rc = 0;
   for(int k = 0; k < n; k++)
   {
      g_trade.SetTypeFilling(c[k]);
      g_trade.PositionClose(ticket, (ulong)InpMaxDeviationPoints);
      rc = g_trade.ResultRetcode();
      if(rc == TRADE_RETCODE_INVALID_FILL && k < n - 1)
      {
         Ev("FILL_FALLBACK", "corretora recusou o preenchimento no fechamento (nada executado)",
            EnumToString(c[k]) + " -> " + EnumToString(c[k + 1]), -1, 0, 0, ticket, 0, 0, 0, rc, g_trade.ResultRetcodeDescription());
         continue;
      }
      if(RcAccepted(rc)) g_fill = c[k];
      break;
   }
   g_trade.SetTypeFilling(g_fill);
   return rc;
}

//==================================================================//
//                       SL/TP NO SERVIDOR                          //
//==================================================================//
double StopsLevelPrice()
{
   return (double)SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL) * g_point;
}

double CalcSL(const int dir, const double basePrice)
{
   if(!InpEnableStopLoss) return 0.0;
   double d = PtsToPrice(InpStopLossPoints);
   return dir > 0 ? TickRound(basePrice - d, -1) : TickRound(basePrice + d, +1);
}

bool ServerTPAllowed()
{
   if(!InpEnableTPPoints || !InpTPPointsServerSide) return false;
   // No Strategy Tester o TP gravado na posição dispara pelo 'last' dos dados (congelado/zerado nos ticks da Clear)
   // e fecha a operação na hora, no preço de entrada. No tester o TP fica só no monitor do EA (bid/ask).
   if(g_isTester) return false;
   return PtsToPrice(InpTPPoints) > StopsLevelPrice();
}

double CalcTP(const int dir, const double basePrice)
{
   if(!ServerTPAllowed()) return 0.0;
   double d = PtsToPrice(InpTPPoints);
   return dir > 0 ? TickRound(basePrice + d, +1) : TickRound(basePrice - d, -1);
}

// Após a confirmação: recalcula SL/TP a partir do preço real de abertura.
// Com SL desativado, o SL da posição não é tocado (o EA nunca envia SL).
// Níveis calculados sobre o preço médio do grupo do EA (netting: a própria posição) e aplicados a todas as posições.
void AdjustProtection(const ulong ticket, const int slot)
{
   int cnt, dir;
   double avg;
   OurExposure(cnt, dir, avg);
   if(cnt == 0 || (!g_indep && dir != 1 && dir != -1)) return;

   ulong tickets[];
   ArrayResize(tickets, 0);
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong t = PositionGetTicket(i);
      if(t == 0 || !IsOurPositionSelected()) continue;
      int n = ArraySize(tickets);
      ArrayResize(tickets, n + 1);
      tickets[n] = t;
   }

   for(int k = 0; k < ArraySize(tickets); k++)
   {
      ulong t = tickets[k];
      if(!PositionSelectByTicket(t)) continue;
      double curSL = PositionGetDouble(POSITION_SL);
      double curTP = PositionGetDouble(POSITION_TP);
      int    pdir  = PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY ? +1 : -1;
      double base  = g_indep ? PositionGetDouble(POSITION_PRICE_OPEN) : avg;   // independente: o próprio preço
      if(g_indep && t != ticket) continue;                                      // independente: só a nova operação
      double wantSL = InpEnableStopLoss ? CalcSL(pdir, base) : curSL;
      double wantTP = ServerTPAllowed() ? CalcTP(pdir, base) : curTP;

      if(!InpEnableStopLoss && curSL != 0.0)
         Ev("WARN_SL_EXTERNO", "posição tem SL mas o SL do EA está desativado", "SL não foi enviado pelo EA; mantido como está",
            slot, 0, 0, t, 0, curSL);

      bool needSL = MathAbs(wantSL - curSL) >= g_tick * 0.5;
      bool needTP = MathAbs(wantTP - curTP) >= g_tick * 0.5;
      if(!needSL && !needTP) continue;

      g_trade.PositionModify(t, wantSL, wantTP);
      uint rc = g_trade.ResultRetcode();
      string det = StringFormat("%s=%s SL=%s TP=%s", g_indep ? "abertura" : "preço médio", DoubleToString(base, g_digits + 1), wantSL > 0 ? Px(wantSL) : "0", wantTP > 0 ? Px(wantTP) : "0");
      if(rc == TRADE_RETCODE_DONE || rc == TRADE_RETCODE_DONE_PARTIAL || rc == TRADE_RETCODE_PLACED || rc == TRADE_RETCODE_NO_CHANGES)
         Ev("TP_SL_SET", "níveis registrados no servidor", det, slot, 0, 0, t, 0, 0, 0, rc, g_trade.ResultRetcodeDescription());
      else
         Ev("TP_SL_REJECTED", InpEnableTPPoints ? "TP de pontos segue monitorado pelo EA (terminal precisa estar ligado)" : "modificação recusada",
            det, slot, 0, 0, t, 0, 0, 0, rc, g_trade.ResultRetcodeDescription());
   }
}

//==================================================================//
//                       RESULTADO DO DIA (meta)                    //
//==================================================================//
// Realizado: soma profit+commission+swap+fee de TODOS os deals com o Magic (todos os símbolos)
// desde o início do dia da agenda. Flutuante: POSITION_PROFIT+POSITION_SWAP das posições com o Magic.
// Limitação: taxas/emolumentos que a corretora não lança nos deals NÃO entram (não é "líquido garantido").
double CalcRealizedToday(const datetime dayStartServer)
{
   if(!HistorySelect(dayStartServer, ServerNow() + 3600)) return g_dayRealized;
   double sum = 0;
   int n = HistoryDealsTotal();
   for(int i = 0; i < n; i++)
   {
      ulong d = HistoryDealGetTicket(i);
      if(d == 0) continue;
      if(HistoryDealGetInteger(d, DEAL_MAGIC) != InpMagicNumber) continue;
      long type = HistoryDealGetInteger(d, DEAL_TYPE);
      if(type != DEAL_TYPE_BUY && type != DEAL_TYPE_SELL) continue;
      sum += HistoryDealGetDouble(d, DEAL_PROFIT) + HistoryDealGetDouble(d, DEAL_COMMISSION)
           + HistoryDealGetDouble(d, DEAL_SWAP) + HistoryDealGetDouble(d, DEAL_FEE)
           - InpExtraCostPerContractSide * HistoryDealGetDouble(d, DEAL_VOLUME);
   }
   return sum;
}

bool MultiPos() { return g_indep || g_stack; }

// TP por pontos atingido? Compra: bid >= alvo; venda: ask <= alvo. Com InpTPTriggerByLastTrade, também quando
// o último NEGÓCIO chega ao alvo (como uma ordem limitada seria executada), desde que o last seja coerente com o
// bid/ask atual (até 2 ticks fora) — protege contra 'last' congelado/zerado.
bool TPPointsHit(const int dir, const double open, MqlTick &tk, string &det)
{
   double d = PtsToPrice(InpTPPoints);
   double eps = g_tick * 1e-6;
   double alvo = dir > 0 ? open + d : open - d;
   bool lastOk = InpTPTriggerByLastTrade && tk.last > 0 && tk.last >= tk.bid - 2 * g_tick && tk.last <= tk.ask + 2 * g_tick;
   // Pelo último negócio só fecha se o preço de saída (bid/ask) estiver a no máximo 1 tick do alvo:
   // a saída é a mercado, então isso garante pelo menos (TP - 1 tick) e evita sair cedo pelo spread.
   if(dir > 0)
   {
      if(tk.bid >= alvo - eps)            { det = "bid=" + Px(tk.bid); return true; }
      if(lastOk && tk.last >= alvo - eps && tk.bid >= alvo - g_tick - eps)
                                          { det = "último negócio=" + Px(tk.last) + " bid=" + Px(tk.bid); return true; }
   }
   else
   {
      if(tk.ask <= alvo + eps)            { det = "ask=" + Px(tk.ask); return true; }
      if(lastOk && tk.last <= alvo + eps && tk.ask <= alvo + g_tick + eps)
                                          { det = "último negócio=" + Px(tk.last) + " ask=" + Px(tk.ask); return true; }
   }
   return false;
}

// Resultado REALIZÁVEL da posição selecionada: fecharia a bid (compra) / ask (venda).
// Na B3 o MT5 calcula POSITION_PROFIT pelo último negócio (last), que pode estar defasado ou zerado
// (visto nos ticks da Clear no tester); por isso TP R$ e meta usam este valor. Não inclui comissão/taxas.
bool ExecutablePL(double &pl)
{
   string sym  = PositionGetString(POSITION_SYMBOL);
   double open = PositionGetDouble(POSITION_PRICE_OPEN);
   double vol  = PositionGetDouble(POSITION_VOLUME);
   double ts   = SymbolInfoDouble(sym, SYMBOL_TRADE_TICK_SIZE);
   MqlTick tk;
   pl = 0;
   if(ts <= 0 || !SymbolInfoTick(sym, tk) || tk.bid <= 0 || tk.ask <= 0) return false;
   double diff = (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY) ? tk.bid - open : open - tk.ask;
   double tv = SymbolInfoDouble(sym, diff >= 0 ? SYMBOL_TRADE_TICK_VALUE_PROFIT : SYMBOL_TRADE_TICK_VALUE_LOSS);
   if(tv <= 0) tv = SymbolInfoDouble(sym, SYMBOL_TRADE_TICK_VALUE);
   if(tv <= 0) return false;
   pl = diff / ts * tv * vol + PositionGetDouble(POSITION_SWAP);
   return true;
}

double CalcFloatingAll()
{
   double sum = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong t = PositionGetTicket(i);
      if(t == 0) continue;
      if(PositionGetInteger(POSITION_MAGIC) != InpMagicNumber) continue;
      double pl;
      if(!ExecutablePL(pl)) pl = PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP);
      sum += pl;
   }
   return sum;
}

void UpdateDailyResult(const bool schedOk, const datetime schedNow, const bool forceRealized)
{
   if(!schedOk || g_curDate == 0) return;
   datetime now = ServerNow();
   if(forceRealized || now != g_lastRealizedAt)
   {
      datetime dayStartServer = now - (datetime)SecOfDay(schedNow);
      g_dayRealized = CalcRealizedToday(dayStartServer);
      g_lastRealizedAt = now;
   }
   g_dayFloating = CalcFloatingAll();

   if(!InpEnableDailyTarget || g_targetLatched) return;
   double res = g_dayRealized + (InpDailyTargetIncludesFloating ? g_dayFloating : 0.0);
   if(res >= InpDailyTargetMoney)
   {
      g_targetLatched = true;
      GvWrite(TargetKey(g_curDate), 1);
      Ev("DAILY_TARGET_HIT", InpClosePositionOnDailyTarget ? "meta atingida: fecha posição do EA e bloqueia novas entradas hoje"
                                                           : "meta atingida: bloqueia novas entradas hoje (posição NÃO é fechada pela meta)",
         StringFormat("resultado=%.2f (realizado=%.2f flutuante=%.2f modo=%s) meta=%.2f",
                      res, g_dayRealized, g_dayFloating, InpDailyTargetIncludesFloating ? "realizado+flutuante" : "realizado",
                      InpDailyTargetMoney));
   }
}

//==================================================================//
//                        VIRADA DO DIA / CARGA                     //
//==================================================================//
bool FindTodayEntryDeal(const int slot, const datetime fromServer)
{
   if(!HistorySelect(fromServer, ServerNow() + 3600)) return false;
   string hm = g_slots[slot].hhmm;
   StringReplace(hm, ":", "");
   string tag = hm + (g_slots[slot].dir > 0 ? "C" : "V");
   int n = HistoryDealsTotal();
   for(int i = 0; i < n; i++)
   {
      ulong d = HistoryDealGetTicket(i);
      if(d == 0) continue;
      if(HistoryDealGetInteger(d, DEAL_MAGIC) != InpMagicNumber) continue;
      if(HistoryDealGetString(d, DEAL_SYMBOL) != _Symbol) continue;
      if(HistoryDealGetInteger(d, DEAL_ENTRY) != DEAL_ENTRY_IN) continue;
      if(StringFind(HistoryDealGetString(d, DEAL_COMMENT), tag) >= 0) return true;
   }
   return false;
}

void LoadDay(const datetime schedNow)
{
   datetime dayStartServer = ServerNow() - (datetime)SecOfDay(schedNow);
   for(int i = 0; i < ArraySize(g_slots); i++)
   {
      g_slots[i].lastBlock = "";
      string key = SlotKey(g_curDate, i);
      g_slots[i].status = GlobalVariableCheck(key) ? (int)GlobalVariableGet(key) : ST_PENDING;

      // Envio interrompido (reinício durante a ordem): reconciliar, nunca reenviar.
      if(g_slots[i].status == ST_SENDING && !(g_entryPending && g_entrySlot == i))
      {
         ulong t;
         // Com soma ativa, posição existente não prova que ESTE horário executou: exige o deal do horário.
         if((!MultiPos() && CountOurPositions(t) > 0) || FindTodayEntryDeal(i, dayStartServer))
         {
            MarkSlot(i, ST_CONFIRMED);
            Ev("ORDER_CONFIRMED", "reconciliado após reinício: posição/deal do EA encontrado", "", i, 0, 0, t);
         }
         else
         {
            MarkSlot(i, ST_AMBIGUOUS);
            Ev("ORDER_AMBIGUOUS", "reinício durante envio sem evidência de execução", "horário NÃO será repetido", i);
         }
      }
   }
   g_targetLatched = InpEnableDailyTarget && GlobalVariableCheck(TargetKey(g_curDate));
   if(g_targetLatched)
      Ev("DAILY_TARGET_LOCK", "meta diária já atingida hoje (estado persistido): novas entradas bloqueadas");
   g_lastRealizedAt = 0;
   if(!g_isTester) CleanupOldGlobals(g_curDate);
}

void CheckDayRoll(const datetime schedNow)
{
   int d = DateKey(schedNow);
   if(d == g_curDate) return;
   int old = g_curDate;
   g_curDate = d;
   if(old != 0)
      Ev("DAY_ROLL", StringFormat("novo dia da agenda %d (anterior %d)", d, old), "agenda diária reiniciada");
   LoadDay(schedNow);
   g_statsDirty = true;
   ulong t;
   if(old != 0 && CountOurPositions(t) > 0)
      Ev("POSITION_CARRIED", "posição do EA atravessou a virada do dia", "segue gerida apenas pelas saídas habilitadas", -1, 0, 0, t);
}

//==================================================================//
//                    CONFIRMAÇÃO DE ENTRADA                        //
//==================================================================//
void ReconcilePendingEntry()
{
   if(!g_entryPending) return;
   int i = g_entrySlot;
   ulong t;
   int cnt, edir;
   double avgPx;
   double totVol = OurExposure(cnt, edir, avgPx);
   // Só confirma se a exposição do EA AUMENTOU (com soma ativa, a posição já existia antes do envio).
   if((totVol > g_entryPrevVol + 1e-9 || cnt > g_entryPrevCount) && CountOurPositions(t) > 0 && PositionSelectByTicket(t))
   {
      double open  = PositionGetDouble(POSITION_PRICE_OPEN);
      double added = totVol - g_entryPrevVol;
      double exec  = (g_entryPrevVol > 0 && g_netting && g_entryExecPrice > 0) ? g_entryExecPrice : open;
      string det   = StringFormat("slippage=%s pts", (g_entryReqPrice > 0 && exec > 0) ? DoubleToString((exec - g_entryReqPrice) * g_slots[i].dir / g_unit, 2) : "?");
      if(added + 1e-9 < g_volume) det += StringFormat(" | EXECUÇÃO PARCIAL %.2f/%.2f", added, g_volume);
      if(g_entryPrevVol > 0 && g_stack)
         det += StringFormat(" | SOMA: agora %.0f contratos em %d posição(ões), preço médio %s", totVol, cnt, DoubleToString(avgPx, g_digits + 1));
      else if(g_indep)
         det += StringFormat(" | operação independente, TP próprio | %d operação(ões) do EA abertas", cnt);
      MarkSlot(i, ST_CONFIRMED);
      g_entryPending = false;
      Ev("ORDER_CONFIRMED", g_entryPrevVol > 0 && g_stack ? "contratos somados à posição do EA" : "posição do EA aberta", det,
         i, g_entryOrder, 0, t, g_entryReqPrice, exec, added);
      g_trackedPos   = t;
      g_trackedPosId = PositionGetInteger(POSITION_IDENTIFIER);
      AdjustProtection(t, i);
      return;
   }

   if(HasOurPendingOrders())
   {
      if(!g_entryWaitLog && ServerNow() - g_entrySentAt > InpConfirmTimeoutSeconds)
      {
         g_entryWaitLog = true;
         Ev("ORDER_WAITING", "ordem do EA ainda pendente na corretora", "novas entradas bloqueadas até resolver", i, g_entryOrder);
      }
      return;
   }

   // Ordem saiu da lista de ativas sem posição: verificar o histórico.
   if(g_entryOrder > 0 && HistoryOrderSelect(g_entryOrder))
   {
      long st = HistoryOrderGetInteger(g_entryOrder, ORDER_STATE);
      if(st == ORDER_STATE_REJECTED || st == ORDER_STATE_CANCELED || st == ORDER_STATE_EXPIRED)
      {
         MarkSlot(i, ST_REJECTED);
         g_entryPending = false;
         Ev("ORDER_REJECTED", "ordem encerrada sem execução", EnumToString((ENUM_ORDER_STATE)st), i, g_entryOrder);
         return;
      }
      if(st == ORDER_STATE_FILLED || st == ORDER_STATE_PARTIAL)
      {
         MarkSlot(i, ST_CONFIRMED);
         g_entryPending = false;
         Ev("ORDER_CONFIRMED", "ordem executada, mas a posição já não está aberta", "verificar fechamento por TP/SL do servidor ou manual",
            i, g_entryOrder);
         return;
      }
   }

   if(ServerNow() - g_entrySentAt > InpConfirmTimeoutSeconds)
   {
      MarkSlot(i, ST_REJECTED);
      g_entryPending = false;
      Ev("ORDER_REJECTED", "sem confirmação no prazo: nenhuma posição, ordem ativa ou execução encontrada",
         StringFormat("prazo=%ds", InpConfirmTimeoutSeconds), i, g_entryOrder);
   }
}

//==================================================================//
//                          SAÍDAS                                  //
//==================================================================//
double ClosedPositionResult(const long posId, double &exitPrice, ulong &lastDeal, string &dealReason)
{
   exitPrice = 0;
   lastDeal = 0;
   dealReason = "";
   double sum = 0;
   if(posId <= 0 || !HistorySelectByPosition(posId)) return 0;
   int n = HistoryDealsTotal();
   for(int i = 0; i < n; i++)
   {
      ulong d = HistoryDealGetTicket(i);
      if(d == 0) continue;
      sum += HistoryDealGetDouble(d, DEAL_PROFIT) + HistoryDealGetDouble(d, DEAL_COMMISSION)
           + HistoryDealGetDouble(d, DEAL_SWAP) + HistoryDealGetDouble(d, DEAL_FEE);
      long entry = HistoryDealGetInteger(d, DEAL_ENTRY);
      if(entry == DEAL_ENTRY_OUT || entry == DEAL_ENTRY_OUT_BY || entry == DEAL_ENTRY_INOUT)
      {
         exitPrice  = HistoryDealGetDouble(d, DEAL_PRICE);
         lastDeal   = d;
         dealReason = EnumToString((ENUM_DEAL_REASON)HistoryDealGetInteger(d, DEAL_REASON));
      }
   }
   return sum;
}

void ConfirmExit()
{
   double px;
   ulong deal;
   string dr;
   double res = ClosedPositionResult(g_exitPosId, px, deal, dr);
   Ev("EXIT_CONFIRMED", g_exitReason, "posição encerrada; resultado inclui comissão lançada nos deals | " + dr,
      -1, 0, deal, g_exitTicket, 0, px, 0, 0, "", res);
   if(g_groupExitReason != "")
   {
      // grupo: o texto mostra o resultado somado das posições fechadas por esta saída
      g_groupExitSum += res;
      g_groupExitN++;
      g_lastClosedText = StringFormat("Última saída %s · %s · grupo de %d · %s", StringSubstr(Hhmmss(ServerNow()), 0, 5), g_exitReason,
                                      g_groupExitN, CB3APanel::Money(g_groupExitSum));
   }
   else
      g_lastClosedText = StringFormat("Última saída %s · %s · %s", StringSubstr(Hhmmss(ServerNow()), 0, 5), g_exitReason, CB3APanel::Money(res));
   g_statsDirty = true;
   g_exitInFlight = false;
   g_exitFails = 0;
   g_exitLastAttempt = 0;
   if(g_trackedPos == g_exitTicket) { g_trackedPos = 0; g_trackedPosId = 0; }
   g_exitTicket = 0;
   g_exitPosId = 0;
   g_exitReason = "";
   g_lastRealizedAt = 0;
}

void ReconcileExit()
{
   if(!g_exitInFlight) return;
   if(!PositionSelectByTicket(g_exitTicket)) { ConfirmExit(); return; }
   if(HasOurPendingOrders()) return;   // ordem de fechamento ainda trabalhando: não duplicar
   if(ServerNow() - g_exitSentAt >= 2)
   {
      g_exitInFlight = false;
      g_exitFails++;
      Ev("EXIT_REJECTED", g_exitReason, StringFormat("fechamento não confirmado: posição continua aberta (vol=%.2f); nova tentativa em %ds",
                                                     PositionGetDouble(POSITION_VOLUME), InpCloseRetrySeconds), -1, 0, 0, g_exitTicket);
   }
}

void RequestExit(const ulong ticket, const string reason, const string detail)
{
   datetime now = ServerNow();
   if(g_exitLastAttempt > 0 && g_exitTicket == ticket && now - g_exitLastAttempt < InpCloseRetrySeconds) return;

   string why = "";
   bool blocked = false;
   if(HasOurPendingOrders()) { why = "ORDEM_DO_EA_PENDENTE"; blocked = true; }
   else if(!CanTradeNow(0, why)) blocked = true;
   if(blocked)
   {
      if(now - g_exitDeferLogAt >= 60)
      {
         g_exitDeferLogAt = now;
         Ev("EXIT_DEFERRED", reason, "fechamento não enviado: " + why, -1, 0, 0, ticket);
      }
      return;
   }
   if(!PositionSelectByTicket(ticket)) return;
   double vol = PositionGetDouble(POSITION_VOLUME);
   double pl;
   if(!ExecutablePL(pl)) pl = PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP);

   g_exitTicket      = ticket;
   g_exitPosId       = PositionGetInteger(POSITION_IDENTIFIER);
   g_exitReason      = reason;
   g_exitLastAttempt = now;
   g_exitSentAt      = now;

   Ev("EXIT_REQUESTED", reason, detail, -1, 0, 0, ticket, 0, 0, vol, 0, "", pl);
   uint rc = ClosePosition(ticket);
   string rcd = g_trade.ResultRetcodeDescription();

   if(RcAccepted(rc) || RcAmbiguous(rc))
   {
      if(!PositionSelectByTicket(ticket)) { ConfirmExit(); return; }
      g_exitInFlight = true;
      Ev("EXIT_PENDING_CONFIRMATION", reason, RcAmbiguous(rc) ? "retcode ambíguo: reconciliando" : "aceito pelo servidor, aguardando posição encerrar",
         -1, g_trade.ResultOrder(), g_trade.ResultDeal(), ticket, 0, g_trade.ResultPrice(), vol, rc, rcd);
      return;
   }
   g_exitFails++;
   Ev("EXIT_REJECTED", reason, StringFormat("tentativa %d; nova tentativa em %ds", g_exitFails, InpCloseRetrySeconds),
      -1, 0, 0, ticket, 0, 0, vol, rc, rcd);
   if(g_exitFails == 3 && !g_isTester)
      Alert(StringFormat("%s %s: fechamento (%s) recusado 3 vezes. Verifique a posição manualmente.", EA_NAME, _Symbol, reason));
}

// Avalia saídas habilitadas sobre o GRUPO de posições do EA no símbolo (netting: uma posição; hedging com soma:
// várias). TP por pontos usa o preço médio; TP R$ usa o lucro realizável somado. Disparada uma saída, o grupo
// inteiro é fechado (g_groupExitReason), uma posição por vez. Nada além destas condições fecha posição.

// Modo independente: cada posição é avaliada sozinha (TP pontos pelo próprio preço, TP R$ pelo próprio lucro).
// Meta diária e fechamento 17:30 valem para todas. Uma saída por vez; as demais seguem nas próximas passagens.
void ManageExitsIndependent(const bool schedOk, const int schedSec)
{
   MqlTick tk;
   bool hasTk = SymbolInfoTick(_Symbol, tk) && tk.bid > 0 && tk.ask > 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong t = PositionGetTicket(i);
      if(t == 0 || !IsOurPositionSelected()) continue;
      int    dir  = PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY ? +1 : -1;
      double open = PositionGetDouble(POSITION_PRICE_OPEN);
      double pl = 0;
      bool   plOk = ExecutablePL(pl);
      string slot = SlotFromComment(PositionGetString(POSITION_COMMENT));
      string reason = "", detail = "";
      if(g_targetLatched && InpClosePositionOnDailyTarget)
      {
         reason = "DAILY_TARGET";
         detail = StringFormat("meta %.2f atingida (realizado=%.2f flutuante=%.2f)", InpDailyTargetMoney, g_dayRealized, g_dayFloating);
      }
      else if(InpEnableForceClose && schedOk && schedSec >= g_forceSec)
      {
         reason = "FORCE_CLOSE";
         detail = "horário de fechamento " + InpForceCloseTime + " (fecha com lucro ou prejuízo)";
      }
      else
      {
         string ptsDet = "";
         bool hitPts = InpEnableTPPoints && hasTk && TPPointsHit(dir, open, tk, ptsDet);
         bool hitMoney = InpEnableTPMoney && plOk && pl >= InpTPMoney;
         if(hitPts && hitMoney) { reason = "TP_POINTS+TP_MONEY"; detail = StringFormat("abertura=%s %s lucro=%.2f", Px(open), ptsDet, pl); }
         else if(hitPts)        { reason = "TP_POINTS"; detail = StringFormat("abertura=%s alvo=%s pts %s", Px(open), DoubleToString(InpTPPoints, 0), ptsDet); }
         else if(hitMoney)      { reason = "TP_MONEY";  detail = StringFormat("lucro realizável=%.2f >= alvo=%.2f", pl, InpTPMoney); }
      }
      if(reason != "")
      {
         RequestExit(t, reason, (slot != "" ? "operação " + slot + " | " : "") + detail);
         return;
      }
   }
}

void ManageExits(const bool schedOk, const int schedSec)
{
   if(g_exitInFlight) return;
   if(g_indep) { ManageExitsIndependent(schedOk, schedSec); return; }
   int cnt, gdir;
   double avg;
   double vol = OurExposure(cnt, gdir, avg);
   if(cnt == 0) { g_groupExitReason = ""; g_groupExitDetail = ""; return; }

   double pl = 0, plMt5 = 0;
   bool   plOk = true;
   ulong  first = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong t = PositionGetTicket(i);
      if(t == 0 || !IsOurPositionSelected()) continue;
      if(first == 0) first = t;
      double p;
      if(ExecutablePL(p)) pl += p; else plOk = false;
      plMt5 += PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP);
   }

   // Saída já disparada para o grupo: continua fechando o que restar, sem reavaliar a condição.
   if(g_groupExitReason != "")
   {
      RequestExit(first, g_groupExitReason, g_groupExitDetail + StringFormat(" | restam %d posição(ões)", cnt));
      return;
   }

   {
      long   type = gdir > 0 ? POSITION_TYPE_BUY : POSITION_TYPE_SELL;
      double open = avg;
      string reason = "", detail = "";

      if(g_targetLatched && InpClosePositionOnDailyTarget)
      {
         reason = "DAILY_TARGET";
         detail = StringFormat("meta %.2f atingida (realizado=%.2f flutuante=%.2f)", InpDailyTargetMoney, g_dayRealized, g_dayFloating);
      }
      else if(InpEnableForceClose && schedOk && schedSec >= g_forceSec)
      {
         reason = "FORCE_CLOSE";
         detail = "horário de fechamento " + InpForceCloseTime + " (fecha com lucro ou prejuízo)";
      }
      else
      {
         bool hitMoney = InpEnableTPMoney && plOk && pl >= InpTPMoney;
         bool hitPts = false;
         string ptsDet = "";
         MqlTick tk;
         if(InpEnableTPPoints && (gdir == 1 || gdir == -1) && SymbolInfoTick(_Symbol, tk) && tk.bid > 0 && tk.ask > 0)
            hitPts = TPPointsHit(type == POSITION_TYPE_BUY ? +1 : -1, open, tk, ptsDet);
         if(hitPts && hitMoney)
         {
            reason = "TP_POINTS+TP_MONEY";
            detail = StringFormat("ambos atingidos no mesmo instante: preço médio=%s %s lucro=%.2f", Px(open), ptsDet, pl);
         }
         else if(hitPts)
         {
            reason = "TP_POINTS";
            detail = StringFormat("preço médio=%s alvo=%s pts %s", Px(open), DoubleToString(InpTPPoints, 2), ptsDet);
         }
         else if(hitMoney)
         {
            reason = "TP_MONEY";
            detail = StringFormat("lucro realizável=%.2f >= alvo=%.2f (POSITION_PROFIT do MT5=%.2f)", pl, InpTPMoney, plMt5);
         }
      }
      if(reason != "")
      {
         detail += StringFormat(" | grupo: %.0f contratos em %d posição(ões)", vol, cnt);
         if(cnt > 1) { g_groupExitReason = reason; g_groupExitDetail = detail; g_groupExitSum = 0; g_groupExitN = 0; }
         RequestExit(first, reason, detail);   // uma saída por vez
      }
   }
}

// Detecta posição encerrada fora do EA (TP/SL no servidor, manual, corretora) e posição nova não esperada.
void TrackPositions()
{
   if(g_trackedPos != 0 && !g_exitInFlight && !PositionSelectByTicket(g_trackedPos))
   {
      double px;
      ulong deal;
      string dr;
      double res = ClosedPositionResult(g_trackedPosId, px, deal, dr);
      Ev("POSITION_CLOSED", "encerrada fora de um pedido do EA", "motivo do deal: " + dr, -1, 0, deal, g_trackedPos, 0, px, 0, 0, "", res);
      g_lastClosedText = StringFormat("Última saída %s · %s · %s", StringSubstr(Hhmmss(ServerNow()), 0, 5), dr, CB3APanel::Money(res));
      g_statsDirty = true;
      g_trackedPos = 0;
      g_trackedPosId = 0;
      g_lastRealizedAt = 0;
   }
   ulong t;
   int n = CountOurPositions(t);
   static bool firstScan = true;
   if(n > 0 && g_trackedPos == 0 && !g_entryPending && PositionSelectByTicket(t))
   {
      g_trackedPos = t;
      g_trackedPosId = PositionGetInteger(POSITION_IDENTIFIER);
      // Só é "encontrada" na primeira varredura (reinício); depois é a próxima posição do grupo já conhecida.
      if(firstScan)
         Ev("POSITION_FOUND", "posição do EA encontrada (ex.: após reinício)", "segue gerida apenas pelas saídas habilitadas",
            -1, 0, 0, t, 0, PositionGetDouble(POSITION_PRICE_OPEN), PositionGetDouble(POSITION_VOLUME));
   }
   firstScan = false;
   if(n > 1 && !MultiPos() && g_volWarnedPos != t)
   {
      g_volWarnedPos = t;
      Ev("WARN_MULTIPLE_POSITIONS", StringFormat("%d posições do EA no símbolo (esperado: 1)", n), "novas entradas bloqueadas enquanto existirem");
   }
   else if(n == 1 && !g_entryPending && PositionSelectByTicket(t) && g_volWarnedPos != t)
   {
      // Esperado: volume = contratos por entrada (ou múltiplo, com soma ativa).
      double v = PositionGetDouble(POSITION_VOLUME);
      double k = v / g_volume;
      bool ok = g_stack ? MathAbs(k - MathRound(k)) < 1e-6 : MathAbs(v - g_volume) < 1e-9;
      if(!ok)
      {
         g_volWarnedPos = t;
         Ev("WARN_VOLUME_DIVERGENTE", StringFormat("volume da posição %.2f não bate com %.2f por entrada", v, g_volume),
            "possível execução parcial ou ordem externa no mesmo símbolo/magic", -1, 0, 0, t);
      }
   }
}

//==================================================================//
//                         AGENDA / ENTRADAS                        //
//==================================================================//
void SkipSlot(const int i, const int status, const string evt, const string reason, const string detail = "")
{
   MarkSlot(i, status);
   Ev(evt, reason, detail, i);
}

// Bloqueio transitório dentro da janela: registra uma vez por motivo e espera o próximo segundo.
void BlockSlot(const int i, const string code, const string detail)
{
   if(g_slots[i].lastBlock == code) return;
   g_slots[i].lastBlock = code;
   Ev("ENTRY_BLOCKED", code, detail + " (aguardando dentro da janela)", i);
}

void TryEntry(const int i, const int schedSec)
{
   int dir = g_slots[i].dir;

   // ---- bloqueios definitivos: o horário é encerrado e NUNCA executado depois
   if((dir > 0 && !InpEnableBuy) || (dir < 0 && !InpEnableSell))
   { SkipSlot(i, ST_SKIP_BLOCKED, "SKIPPED_DISABLED", dir > 0 ? "compras desativadas (InpEnableBuy=false)" : "vendas desativadas (InpEnableSell=false)"); return; }

   if(schedSec < g_startSec || schedSec >= EntryEndSec())
   { SkipSlot(i, ST_SKIP_BLOCKED, FridayCutActive() && schedSec >= g_friEndSec ? "SKIPPED_FRIDAY_CUTOFF" : "SKIPPED_OUTSIDE_ENTRY_WINDOW",
              "fora da janela " + EntryWindowText()); return; }

   if(InpEnableForceClose && schedSec >= g_forceSec)
   { SkipSlot(i, ST_SKIP_BLOCKED, "SKIPPED_AFTER_FORCE_CLOSE", "após o horário de fechamento " + InpForceCloseTime); return; }

   if(g_targetLatched)
   { SkipSlot(i, ST_SKIP_BLOCKED, "SKIPPED_DAILY_TARGET", "meta diária atingida hoje"); return; }

   ulong pt;
   int npos = CountOurPositions(pt);
   int ecnt, edir;
   double evol = OurExposure(ecnt, edir);
   if(npos > 0 && !MultiPos())
   { SkipSlot(i, ST_SKIP_POSITION, "SKIPPED_POSITION_OPEN", StringFormat("posição do EA aberta (ticket %I64u): horário descartado, sem fila", pt)); return; }
   if(npos > 0 && g_stack && edir != dir)
   { SkipSlot(i, ST_SKIP_POSITION, "SKIPPED_OPPOSITE_POSITION",
              StringFormat("posição do EA em %s (%.0f contratos): horário na direção oposta descartado (não reduz, não inverte)",
                           edir > 0 ? "COMPRA" : (edir < 0 ? "VENDA" : "direções misturadas"), evol)); return; }
   if(npos > 0 && InpStackUseMaxContracts && evol + g_volume > InpStackMaxContracts + 1e-9)
   { SkipSlot(i, ST_SKIP_POSITION, "SKIPPED_MAX_CONTRACTS", StringFormat("%.0f abertos + %.0f > limite %d", evol, g_volume, InpStackMaxContracts)); return; }
   if(g_entryPending)
   { SkipSlot(i, ST_SKIP_POSITION, "SKIPPED_POSITION_OPEN", "entrada anterior aguardando confirmação: horário descartado, sem fila"); return; }
   if(g_exitInFlight && !g_indep)
   { SkipSlot(i, ST_SKIP_POSITION, "SKIPPED_POSITION_OPEN", "fechamento do EA em andamento: horário descartado, sem fila"); return; }
   if(!g_indep && HasOurPendingOrders())
   { SkipSlot(i, ST_SKIP_POSITION, "SKIPPED_POSITION_OPEN", "ordem do EA em andamento: horário descartado, sem fila"); return; }

   ulong ft;
   long fm;
   if(HasForeignPosition(ft, fm))
   { SkipSlot(i, ST_SKIP_BLOCKED, "SKIPPED_EXTERNAL_POSITION", StringFormat("conta netting com posição de outro dono no símbolo (ticket %I64u magic %I64d): o EA não mistura", ft, fm)); return; }

   if(InpEnableStopLoss && PtsToPrice(InpStopLossPoints) <= StopsLevelPrice())
   { SkipSlot(i, ST_SKIP_BLOCKED, "SKIPPED_INVALID_STOPS", StringFormat("SL %.2f pts não respeita o stops level do símbolo", InpStopLossPoints)); return; }

   // ---- bloqueios transitórios: dentro da janela tenta de novo; ao expirar vira SKIPPED_EXPIRED_WINDOW
   string why = "";
   if(!CanTradeNow(dir, why)) { BlockSlot(i, why, "negociação indisponível"); return; }

   MqlTick tk;
   string qdet = "";
   if(!QuoteOk(tk, why, qdet)) { BlockSlot(i, why, qdet); return; }

   double spreadPts = (tk.ask - tk.bid) / g_unit;
   if(InpMaxSpreadPoints > 0 && spreadPts > InpMaxSpreadPoints)
   { BlockSlot(i, "SPREAD_ALTO", StringFormat("spread=%.2f > máx=%.2f pts", spreadPts, InpMaxSpreadPoints)); return; }

   double price = dir > 0 ? tk.ask : tk.bid;
   double margin = 0;
   if(OrderCalcMargin(dir > 0 ? ORDER_TYPE_BUY : ORDER_TYPE_SELL, _Symbol, g_volume, price, margin))
   {
      double freeM = AccountInfoDouble(ACCOUNT_MARGIN_FREE);
      if(margin > freeM)
      { BlockSlot(i, "MARGEM_INSUFICIENTE", StringFormat("margem=%.2f livre=%.2f", margin, freeM)); return; }
   }
   else if(g_slots[i].lastBlock != "MARGEM_NAO_CALCULADA")
   {
      g_slots[i].lastBlock = "MARGEM_NAO_CALCULADA";
      Ev("WARN_MARGIN_CALC", "OrderCalcMargin falhou; o servidor validará a margem", StringFormat("erro=%d", GetLastError()), i);
   }

   // ---- envio: persistir ANTES de enviar (reinício no meio não duplica)
   double sl = CalcSL(dir, price);
   string hm = g_slots[i].hhmm;
   StringReplace(hm, ":", "");
   string cmt = InpOrderComment + " " + hm + (dir > 0 ? "C" : "V");

   MarkSlot(i, ST_SENDING);
   g_entryPending  = true;
   g_entrySlot     = i;
   g_entryOrder    = 0;
   g_entryReqPrice = price;
   g_entrySentAt   = ServerNow();
   g_entryWaitLog  = false;
   g_entryPrevVol   = evol;
   g_entryPrevCount = ecnt;
   g_entryExecPrice = 0;

   string stackTxt = evol > 0 ? (g_stack ? StringFormat(" | SOMA: já há %.0f contratos, total após execução %.0f", evol, evol + g_volume)
                                         : StringFormat(" | nova operação independente (já há %d aberta(s))", ecnt)) : "";
   Ev("ORDER_REQUESTED", evol > 0 && g_stack ? "horário agendado (soma na mesma direção)" : "horário agendado",
      StringFormat("bid=%s ask=%s last=%s spread=%.2f pts margem=%.2f SL=%s TP(servidor, após execução)=%s%s",
                   Px(tk.bid), Px(tk.ask), Px(tk.last), spreadPts, margin, sl > 0 ? Px(sl) : "0", ServerTPAllowed() ? "sim" : "não", stackTxt),
      i, 0, 0, 0, price, 0, g_volume);

   uint rc = SendMarket(dir, sl, cmt);
   string rcd = g_trade.ResultRetcodeDescription();
   g_entryOrder = g_trade.ResultOrder();
   g_entryExecPrice = g_trade.ResultPrice();

   if(RcAccepted(rc) || RcAmbiguous(rc))
   {
      if(RcAmbiguous(rc))
         Ev("ORDER_AMBIGUOUS_RETCODE", "retcode sem garantia de execução: reconciliando posição/ordens/deals", "", i,
            g_entryOrder, g_trade.ResultDeal(), 0, price, g_trade.ResultPrice(), g_volume, rc, rcd);
      ReconcilePendingEntry();
      return;
   }
   MarkSlot(i, ST_REJECTED);
   g_entryPending = false;
   Ev("ORDER_REJECTED", "recusada pelo servidor/terminal", "horário encerrado (uma tentativa por horário)", i,
      g_entryOrder, 0, 0, price, 0, g_volume, rc, rcd);
}

void ProcessSchedule(const int schedSec)
{
   for(int i = 0; i < ArraySize(g_slots); i++)
   {
      if(g_slots[i].status != ST_PENDING) continue;
      if(schedSec < g_slots[i].sec) continue;
      if(schedSec >= g_slots[i].sec + InpEntryWindowSeconds)
      {
         string r = g_slots[i].lastBlock != "" ? "último bloqueio: " + g_slots[i].lastBlock
                                               : "EA inativo/sem processamento durante a janela";
         SkipSlot(i, ST_SKIP_EXPIRED, "SKIPPED_EXPIRED_WINDOW", r,
                  StringFormat("janela %s+%ds encerrada; não entra atrasado", g_slots[i].hhmm, InpEntryWindowSeconds));
         continue;
      }
      TryEntry(i, schedSec);
   }
}

//==================================================================//
//                              PAINEL                              //
//==================================================================//
string EntryBlockSummary(const bool schedOk, const int schedSec)
{
   if(!schedOk) return "BLOQUEADO: relógio indisponível";
   if(g_targetLatched) return "BLOQUEADO: meta diária atingida";
   if(InpEnableForceClose && schedSec >= g_forceSec) return "BLOQUEADO: após fechamento " + InpForceCloseTime;
   if(FridayCutActive() && schedSec >= g_friEndSec && g_friEndSec < g_endSec)
      return "BLOQUEADO: sexta, entradas só até " + InpFridayLastEntryTime + " (posição não é fechada pelo corte)";
   if(schedSec >= g_endSec) return "BLOQUEADO: após " + InpEntryEndTime + " (fim de entradas)";
   if(schedSec < g_startSec) return "AGUARDANDO: entradas a partir de " + InpEntryStartTime;
   if(g_entryPending) return "AGUARDANDO confirmação de ordem";
   ulong t;
   if(CountOurPositions(t) > 0)
      return g_indep ? "OPERAÇÕES ABERTAS: cada horário segue com seu próprio TP"
                     : (g_stack ? "POSIÇÃO ABERTA: horários na mesma direção somam; opostos são ignorados"
                                : "POSIÇÃO ABERTA: horários serão ignorados");
   long fm;
   if(HasForeignPosition(t, fm)) return "BLOQUEADO: posição externa no símbolo";
   string why;
   if(!CanTradeNow(0, why)) return "ATENÇÃO: " + why;
   return "ATIVO";
}

//==================================================================//
//              ESTATÍSTICAS DO PAINEL (líquido realizado)          //
//==================================================================//
// "Operação" = cada ENTRADA do EA (deal IN), como as linhas OP 01, OP 02 do painel. Ao fechar a posição,
// o resultado da posição (profit + comissão + swap + fee - custo extra) é repartido entre as entradas:
// bruto de cada entrada pelo seu preço x preço médio de saída; o resíduo e os custos, por volume.
// A soma das operações = resultado exato da posição. Só conta posição JÁ encerrada (nunca flutuante).
// Período = pelo horário da última saída, nos dias/semana(seg)/mês/ano do relógio da agenda.
string PhaseName(const int sec)
{
   if(sec < 9 * 3600)              return "PRÉ-ABERTURA";
   if(sec < 10 * 3600 + 30 * 60)   return "ABERTURA (09:00-10:30)";
   if(sec < 12 * 3600)             return "MANHÃ (10:30-12:00)";
   if(sec < 14 * 3600)             return "MEIO-DIA (12:00-14:00)";
   if(sec < 16 * 3600)             return "TARDE (14:00-16:00)";
   if(sec < 17 * 3600)             return "FIM DA TARDE (16:00-17:00)";
   if(sec < 18 * 3600 + 30 * 60)   return "FECHAMENTO (17:00-18:30)";
   return "APÓS O PREGÃO";
}

string ZoneName(const double pct)
{
   if(pct >= 0.95) return "NA MÁXIMA DO DIA";
   if(pct <= 0.05) return "NA MÍNIMA DO DIA";
   if(pct >= 2.0 / 3.0) return "TERÇO SUPERIOR do dia";
   if(pct <= 1.0 / 3.0) return "TERÇO INFERIOR do dia";
   return "TERÇO MÉDIO do dia";
}

// Contexto do preço no dia até 'at' (servidor): abertura do dia, máx/mín até o minuto anterior + o próprio preço.
bool DayContext(const datetime at, const double price, double &pct, double &vsOpen, double &rangePts)
{
   MqlDateTime d;
   TimeToStruct(at, d);
   datetime dayStart = at - (d.hour * 3600 + d.min * 60 + d.sec);
   MqlRates r[];
   int n = CopyRates(_Symbol, PERIOD_M1, dayStart, at, r);
   if(n <= 0) return false;
   double hi = price, lo = price;
   for(int i = 0; i < n; i++)
   {
      if(r[i].time >= at - (at % 60)) break;   // não usa a barra do próprio minuto (evita olhar o futuro)
      hi = MathMax(hi, r[i].high);
      lo = MathMin(lo, r[i].low);
   }
   vsOpen   = (price - r[0].open) / g_unit;
   rangePts = (hi - lo) / g_unit;
   pct      = (hi - lo) > 0 ? (price - lo) / (hi - lo) : 0.5;
   return true;
}

string SlotFromComment(const string cmt)
{
   int p = StringFind(cmt, InpOrderComment + " ");
   if(p < 0) return "";
   string s = StringSubstr(cmt, p + StringLen(InpOrderComment) + 1, 4);
   if(StringLen(s) != 4) return "";
   return StringSubstr(s, 0, 2) + ":" + StringSubstr(s, 2, 2);
}

void RebuildOpenLegs()
{
   ArrayResize(g_legs, 0);
   long ids[];
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong t = PositionGetTicket(i);
      if(t == 0 || !IsOurPositionSelected()) continue;
      int n = ArraySize(ids);
      ArrayResize(ids, n + 1);
      ids[n] = PositionGetInteger(POSITION_IDENTIFIER);
   }
   long delta = 0;
   bool ok;
   datetime sn = SchedNow(ok);
   if(ok) delta = (long)(sn - ServerNow());
   for(int k = 0; k < ArraySize(ids); k++)
   {
      if(!HistorySelectByPosition(ids[k])) continue;
      int nd = HistoryDealsTotal();
      for(int j = 0; j < nd; j++)
      {
         ulong d = HistoryDealGetTicket(j);
         if(d == 0 || HistoryDealGetInteger(d, DEAL_ENTRY) != DEAL_ENTRY_IN) continue;
         int m = ArraySize(g_legs);
         ArrayResize(g_legs, m + 1);
         g_legs[m].dir   = HistoryDealGetInteger(d, DEAL_TYPE) == DEAL_TYPE_BUY ? +1 : -1;
         g_legs[m].time  = (datetime)HistoryDealGetInteger(d, DEAL_TIME);
         g_legs[m].price = HistoryDealGetDouble(d, DEAL_PRICE);
         g_legs[m].vol   = HistoryDealGetDouble(d, DEAL_VOLUME);
         g_legs[m].comm  = HistoryDealGetDouble(d, DEAL_COMMISSION) + HistoryDealGetDouble(d, DEAL_FEE);
         string slot = SlotFromComment(HistoryDealGetString(d, DEAL_COMMENT));
         g_legs[m].hhmm  = slot != "" ? slot : StringSubstr(Hhmmss(g_legs[m].time + (datetime)delta), 0, 5);
         g_legs[m].ctxOk = DayContext(g_legs[m].time, g_legs[m].price, g_legs[m].rangePct, g_legs[m].vsOpen, g_legs[m].rangePts);
      }
   }
   // ordem cronológica (OP 01 = primeira entrada)
   for(int a = 1; a < ArraySize(g_legs); a++)
      for(int b = a; b > 0 && g_legs[b - 1].time > g_legs[b].time; b--)
      {
         SOpenLeg tmp = g_legs[b];
         g_legs[b] = g_legs[b - 1];
         g_legs[b - 1] = tmp;
      }
}

void RebuildStats(const datetime schedNow)
{
   datetime srv = ServerNow();
   long delta = (long)(schedNow - srv);
   MqlDateTime d;
   TimeToStruct(schedNow, d);
   datetime dayS = schedNow - (datetime)(d.hour * 3600 + d.min * 60 + d.sec);
   datetime weekS = dayS - (datetime)(((d.day_of_week + 6) % 7) * 86400);
   MqlDateTime m = d;
   m.day = 1; m.hour = 0; m.min = 0; m.sec = 0;
   datetime monthS = StructToTime(m);
   m.mon = 1;
   datetime yearS = StructToTime(m);
   dayS -= (datetime)delta; weekS -= (datetime)delta; monthS -= (datetime)delta; yearS -= (datetime)delta;

   g_stWinsDay = g_stLossDay = g_stWinsMonth = g_stLossMonth = g_stZeroDay = 0;
   g_stProfitDay = g_stLossDayAbs = g_stNetDay = g_stWeek = g_stMonth = g_stYear = 0;

   datetime from = (weekS < yearS ? weekS : yearS) - 45 * 86400;   // inclui entradas de posições antigas
   if(!HistorySelect(from, srv + 3600)) return;

   // agregação por posição
   long     aId[];   int aDir[];   string aSym[];
   double   aInV[], aOutV[], aOutPV[], aProfit[], aOther[];
   datetime aLast[];
   int      lPos[];  double lPrice[], lVol[];
   int last = -1;
   int nd = HistoryDealsTotal();
   for(int i = 0; i < nd; i++)
   {
      ulong t = HistoryDealGetTicket(i);
      if(t == 0) continue;
      if(HistoryDealGetInteger(t, DEAL_MAGIC) != InpMagicNumber) continue;
      long type = HistoryDealGetInteger(t, DEAL_TYPE);
      if(type != DEAL_TYPE_BUY && type != DEAL_TYPE_SELL) continue;
      string sym = HistoryDealGetString(t, DEAL_SYMBOL);
      if(!InpStatsAllSymbols && sym != _Symbol) continue;
      long pid = HistoryDealGetInteger(t, DEAL_POSITION_ID);

      int k = -1;
      if(last >= 0 && aId[last] == pid) k = last;
      else
         for(int j = ArraySize(aId) - 1; j >= 0; j--) if(aId[j] == pid) { k = j; break; }
      if(k < 0)
      {
         k = ArraySize(aId);
         ArrayResize(aId, k + 1); ArrayResize(aDir, k + 1); ArrayResize(aSym, k + 1);
         ArrayResize(aInV, k + 1); ArrayResize(aOutV, k + 1); ArrayResize(aOutPV, k + 1);
         ArrayResize(aProfit, k + 1); ArrayResize(aOther, k + 1); ArrayResize(aLast, k + 1);
         aId[k] = pid; aDir[k] = 0; aSym[k] = sym; aInV[k] = 0; aOutV[k] = 0; aOutPV[k] = 0;
         aProfit[k] = 0; aOther[k] = 0; aLast[k] = 0;
      }
      last = k;
      double vol = HistoryDealGetDouble(t, DEAL_VOLUME);
      double px  = HistoryDealGetDouble(t, DEAL_PRICE);
      long entry = HistoryDealGetInteger(t, DEAL_ENTRY);
      aProfit[k] += HistoryDealGetDouble(t, DEAL_PROFIT);
      aOther[k]  += HistoryDealGetDouble(t, DEAL_COMMISSION) + HistoryDealGetDouble(t, DEAL_SWAP) + HistoryDealGetDouble(t, DEAL_FEE)
                  - InpExtraCostPerContractSide * vol;
      if(entry == DEAL_ENTRY_IN)
      {
         if(aDir[k] == 0) aDir[k] = (type == DEAL_TYPE_BUY) ? +1 : -1;
         aInV[k] += vol;
         int L = ArraySize(lPos);
         ArrayResize(lPos, L + 1); ArrayResize(lPrice, L + 1); ArrayResize(lVol, L + 1);
         lPos[L] = k; lPrice[L] = px; lVol[L] = vol;
      }
      else
      {
         aOutV[k]  += vol;
         aOutPV[k] += vol * px;
         aLast[k]   = (datetime)HistoryDealGetInteger(t, DEAL_TIME);
      }
   }

   // posições ainda abertas não entram
   long openIds[];
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong t = PositionGetTicket(i);
      if(t == 0 || PositionGetInteger(POSITION_MAGIC) != InpMagicNumber) continue;
      int n = ArraySize(openIds);
      ArrayResize(openIds, n + 1);
      openIds[n] = PositionGetInteger(POSITION_IDENTIFIER);
   }

   for(int k = 0; k < ArraySize(aId); k++)
   {
      if(aOutV[k] <= 0 || aLast[k] < yearS) continue;
      bool isOpen = false;
      for(int j = 0; j < ArraySize(openIds); j++) if(openIds[j] == aId[k]) { isOpen = true; break; }
      if(isOpen || aOutV[k] + 1e-9 < aInV[k]) continue;

      double total = aProfit[k] + aOther[k];
      // resultados por entrada
      double nets[];
      ArrayResize(nets, 0);
      if(aInV[k] <= 0)
      {
         ArrayResize(nets, 1);
         nets[0] = total;      // entrada fora da janela consultada: conta como uma operação
      }
      else
      {
         double xavg = aOutPV[k] / aOutV[k];
         double ts = SymbolInfoDouble(aSym[k], SYMBOL_TRADE_TICK_SIZE);
         double tv = SymbolInfoDouble(aSym[k], SYMBOL_TRADE_TICK_VALUE);
         double gsum = 0;
         double gross[];
         int cntL = 0;
         for(int L = 0; L < ArraySize(lPos); L++)
         {
            if(lPos[L] != k) continue;
            ArrayResize(gross, cntL + 1);
            gross[cntL] = (ts > 0 && tv > 0) ? aDir[k] * (xavg - lPrice[L]) / ts * tv * lVol[L] : 0;
            gsum += gross[cntL];
            cntL++;
         }
         double resid = aProfit[k] - gsum;
         ArrayResize(nets, cntL);
         int c = 0;
         for(int L = 0; L < ArraySize(lPos); L++)
         {
            if(lPos[L] != k) continue;
            double share = lVol[L] / aInV[k];
            nets[c] = gross[c] + (resid + aOther[k]) * share;
            c++;
         }
      }

      for(int q = 0; q < ArraySize(nets); q++)
      {
         double v = nets[q];
         datetime tl = aLast[k];
         if(tl >= yearS)  g_stYear  += v;
         if(tl >= monthS)
         {
            g_stMonth += v;
            if(v > 0.004) g_stWinsMonth++; else if(v < -0.004) g_stLossMonth++;
         }
         if(tl >= weekS)  g_stWeek  += v;
         if(tl >= dayS)
         {
            g_stNetDay += v;
            if(v > 0.004)       { g_stWinsDay++; g_stProfitDay += v; }
            else if(v < -0.004) { g_stLossDay++; g_stLossDayAbs += -v; }
            else                  g_stZeroDay++;   // fechou no zero: nem ganho nem perda
         }
      }
   }
}

// Preenche e desenha o painel em canvas.
void FillPanel(const bool schedOk, const datetime schedNow)
{
   datetime srv = ServerNow();
   if(g_statsDirty || srv - g_statsAt >= 60 || srv < g_statsAt)
   {
      if(schedOk) RebuildStats(schedNow);
      RebuildOpenLegs();
      g_statsDirty = false;
      g_statsAt = srv;
   }
   int sec = schedOk ? SecOfDay(schedNow) : -1;

   //--- cabeçalho e estado
   g_panel.title = "B3 AGENDADO";
   g_panel.sub   = StringFormat("v%s  ·  %s  ·  perfil %s  ·  magic %I64d  ·  %s", EA_VERSION, _Symbol, g_profileName, InpMagicNumber, g_marginModeText);
   g_panel.clock = schedOk ? Hhmmss(schedNow) : "--:--:--";
   string st = EntryBlockSummary(schedOk, sec);
   color sc = B3P_ACCENT;
   string chip = "AGUARDANDO";
   if(StringFind(st, "ATIVO") == 0)          { sc = B3P_PROFIT; chip = "ATIVO"; st = "Pronto · aguardando o próximo horário agendado"; }
   else if(StringFind(st, "POSIÇÃO") == 0)   { sc = B3P_INFO;   chip = "POSIÇÃO"; }
   else if(StringFind(st, "BLOQUEADO") == 0) { sc = B3P_WARN;   chip = "BLOQUEADO"; }
   else if(StringFind(st, "ATENÇÃO") == 0)   { sc = B3P_LOSS;   chip = "ATENÇÃO"; }
   if(g_exitInFlight) { sc = B3P_WARN; chip = "FECHANDO"; st = "FECHANDO posição: " + g_exitReason; }
   g_panel.chipText = chip;  g_panel.chipClr = sc;
   g_panel.stripText = st;   g_panel.stripClr = sc;

   //--- próxima entrada + barra de contagem (do horário anterior até o próximo)
   g_panel.nextProg = -1;
   g_panel.nextText = "Sem próximas entradas hoje";
   if(schedOk)
   {
      int prevSec = g_startSec;
      for(int i = 0; i < ArraySize(g_slots); i++)
      {
         if(g_slots[i].sec + InpEntryWindowSeconds <= sec) { prevSec = MathMax(prevSec, g_slots[i].sec); continue; }
         if(g_slots[i].status != ST_PENDING) continue;
         int left = MathMax(0, g_slots[i].sec - sec);
         g_panel.nextText = StringFormat("PRÓXIMA ENTRADA   %s %s   ·   em %02d:%02d:%02d", g_slots[i].hhmm, SideText(g_slots[i].dir),
                                         left / 3600, (left % 3600) / 60, left % 60);
         int span = g_slots[i].sec - MathMin(prevSec, g_slots[i].sec);
         g_panel.nextProg = span > 0 ? 1.0 - (double)left / span : 1.0;
         if(sec < prevSec) g_panel.nextProg = 0;
         break;
      }
   }

   //--- resultados realizados (líquidos)
   g_panel.winsDay = g_stWinsDay;     g_panel.lossDay = g_stLossDay;     g_panel.zeroDay = g_stZeroDay;
   g_panel.winsMonth = g_stWinsMonth; g_panel.lossMonth = g_stLossMonth;
   g_panel.profitDay = g_stProfitDay; g_panel.lossDayAbs = g_stLossDayAbs; g_panel.netDay = g_stNetDay;
   g_panel.week = g_stWeek; g_panel.month = g_stMonth; g_panel.year = g_stYear;
   g_panel.targetOn = InpEnableDailyTarget; g_panel.target = InpDailyTargetMoney; g_panel.targetHit = g_targetLatched;

   //--- operações em andamento (estimado líquido: bruto pelo preço executável - comissões ida/volta - custo extra)
   MqlTick tk;
   bool hasTk = SymbolInfoTick(_Symbol, tk) && tk.bid > 0 && tk.ask > 0;
   double tv = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE);
   int cnt, gdir;
   double avg;
   OurExposure(cnt, gdir, avg);
   int nl = ArraySize(g_legs);
   int show = MathMin(nl, B3P_MAX_LEGS);
   int first = nl - show;   // mostra as mais recentes se passar do limite
   g_panel.nLegs = show;
   g_panel.legsExtra = nl - show;
   g_panel.floatTotal = 0;
   for(int i = 0; i < nl; i++)
   {
      double exitPx = hasTk ? (g_legs[i].dir > 0 ? tk.bid : tk.ask) : g_legs[i].price;
      double pl = (g_tick > 0 && tv > 0) ? g_legs[i].dir * (exitPx - g_legs[i].price) / g_tick * tv * g_legs[i].vol : 0;
      pl += 2.0 * g_legs[i].comm - 2.0 * InpExtraCostPerContractSide * g_legs[i].vol;
      g_panel.floatTotal += pl;
      if(i < first) continue;
      int s = i - first;
      g_panel.legs[s].tag   = StringFormat("OP %02d", i + 1);
      g_panel.legs[s].when  = g_legs[i].hhmm;
      g_panel.legs[s].dir   = g_legs[i].dir;
      g_panel.legs[s].vol   = g_legs[i].vol;
      g_panel.legs[s].price = Px(g_legs[i].price);
      g_panel.legs[s].pl    = pl;
      g_panel.legs[s].tpProg = -1;
      if(g_indep && InpEnableTPPoints && hasTk)
      {
         double dist = PtsToPrice(InpTPPoints);
         g_panel.legs[s].tpProg = MathMax(0.0, MathMin(1.0, g_legs[i].dir * (exitPx - g_legs[i].price) / dist));
      }
   }
   // alvo do grupo: TP por pontos sobre o preço médio (é ele que fecha todas as operações juntas)
   g_panel.groupTpProg = -1;
   if(g_stack && InpEnableTPPoints && cnt > 0 && (gdir == 1 || gdir == -1) && hasTk)
   {
      double dist = PtsToPrice(InpTPPoints);
      double tpPx = avg + gdir * dist;
      double exitG = gdir > 0 ? tk.bid : tk.ask;
      g_panel.groupTpProg = MathMax(0.0, MathMin(1.0, gdir * (exitG - avg) / dist));
      g_panel.groupTpText = StringFormat("ALVO DO GRUPO %s (médio %s + %.0f pts)", Px(TickRound(tpPx, gdir)),
                                         DoubleToString(avg, g_digits + 1), InpTPPoints);
   }

   //--- informação da operação: a entrada mais recente; sem posição, o preço atual
   if(nl > 0)
   {
      int i = nl - 1;
      g_panel.infoTitle = StringFormat("OP %02d  ·  %s %s  ·  %.0f ct @ %s", nl, g_legs[i].hhmm, SideText(g_legs[i].dir), g_legs[i].vol, Px(g_legs[i].price));
      int ls = 0;
      if(ParseHHMM(g_legs[i].hhmm, ls)) g_panel.infoPhase = "Fase: " + PhaseName(ls);
      else                              g_panel.infoPhase = "Fase: --";
      if(g_legs[i].ctxOk)
      {
         g_panel.infoZone = StringFormat("Zona na entrada: %s (%.0f%%)", ZoneName(g_legs[i].rangePct), 100.0 * g_legs[i].rangePct);
         g_panel.infoRangePct = g_legs[i].rangePct;
         g_panel.infoExtra = StringFormat("%+.0f pts vs abertura  ·  range do dia até a entrada %.0f pts", g_legs[i].vsOpen, g_legs[i].rangePts);
      }
      else
      {
         g_panel.infoZone = "Zona na entrada: sem histórico M1 do dia";
         g_panel.infoRangePct = -1;
         g_panel.infoExtra = g_lastClosedText;
      }
   }
   else
   {
      g_panel.infoTitle = "SEM OPERAÇÃO ABERTA  ·  preço atual";
      g_panel.infoPhase = "Fase: " + (schedOk ? PhaseName(sec) : "--");
      double pct, vso, rng;
      if(hasTk && DayContext(srv, tk.bid, pct, vso, rng))
      {
         string zn = ZoneName(pct);
         StringReplace(zn, " do dia", "");
         g_panel.infoZone = StringFormat("Agora: %s (%.0f%%)  ·  %+.0f pts da abertura", zn, 100.0 * pct, vso);
         g_panel.infoRangePct = pct;
      }
      else
      {
         g_panel.infoZone = "Zona agora: sem histórico M1 do dia";
         g_panel.infoRangePct = -1;
      }
      g_panel.infoExtra = g_lastClosedText != "" ? g_lastClosedText : "Nenhuma saída registrada nesta sessão do EA";
   }

   //--- rodapé: risco e telemetria
   g_panel.chip1 = InpEnableStopLoss ? StringFormat("SL %.0f pts", InpStopLossPoints) : "SEM SL";
   g_panel.chip1Clr = InpEnableStopLoss ? B3P_INFO : B3P_WARN;
   g_panel.chip2 = "FECHA " + InpForceCloseTime + (InpEnableForceClose ? " ON" : " OFF");
   g_panel.chip2Clr = InpEnableForceClose ? B3P_ACCENT : B3P_MUTED;
   g_panel.chip3 = g_indep ? (InpStackUseMaxContracts ? StringFormat("TP POR OPERAÇÃO · MÁX %d", InpStackMaxContracts) : "TP POR OPERAÇÃO")
                 : (g_stack ? (InpStackUseMaxContracts ? StringFormat("SOMA ATÉ %d", InpStackMaxContracts) : "SOMA SEM LIMITE") : "1 POSIÇÃO");
   g_panel.chip3Clr = g_indep ? B3P_ACCENT : (g_stack ? B3P_WARN : B3P_MUTED);
   double spr = hasTk ? (tk.ask - tk.bid) / g_unit : 0;
   g_panel.footer = StringFormat("spread %.1f  ·  %s  ·  custo R$%.2f/ct  ·  %s",
                                 spr, InpStatsAllSymbols ? "magic" : _Symbol, InpExtraCostPerContractSide, g_lastEvent);
   g_panel.Render();
#ifdef B3A_SNAPSHOT
   // build de teste (B3Agendado_snap.mq5): prints do gráfico em horários fixos do tester visual
   if(schedOk && (sec == 10 * 3600 + 46 * 60 || sec == 11 * 3600 + 30 * 60 || sec == 12 * 3600 + 6 * 60))
   {
      for(int k = 0; k < 30; k++) if(g_panel.Animate()) g_panel.Draw();   // completa a animação antes do print
      g_panel.Draw();
      string fn = StringFormat("B3A_snap_%d_%02d%02d.bmp", g_curDate, sec / 3600, (sec % 3600) / 60);
      if(!g_panel.SaveBmp(fn)) PrintFormat("SNAPSHOT falhou %s erro %d", fn, GetLastError());
      else Print("SNAPSHOT Common\\Files\\", fn);
      if(sec == 12 * 3600 + 6 * 60) TesterStop();
   }
#endif
}

void UpdatePanel(const bool schedOk, const datetime schedNow)
{
   if(g_panelOn) { FillPanel(schedOk, schedNow); return; }
   if(!InpShowComment) return;
   int sec = schedOk ? SecOfDay(schedNow) : -1;
   string next = "nenhuma hoje";
   for(int i = 0; i < ArraySize(g_slots); i++)
      if(g_slots[i].status == ST_PENDING && sec < g_slots[i].sec + InpEntryWindowSeconds)
      { next = g_slots[i].hhmm + " " + SideText(g_slots[i].dir); break; }

   int done = 0, skipped = 0;
   for(int i = 0; i < ArraySize(g_slots); i++)
   {
      if(g_slots[i].status == ST_CONFIRMED) done++;
      else if(g_slots[i].status != ST_PENDING && g_slots[i].status != ST_SENDING) skipped++;
   }

   string pos = "sem posição do EA";
   int pcnt, pdir;
   double pavg;
   double pvol = OurExposure(pcnt, pdir, pavg);
   if(pcnt > 0)
   {
      double plSum = 0;
      bool plOk = true;
      for(int k = PositionsTotal() - 1; k >= 0; k--)
      {
         ulong pt = PositionGetTicket(k);
         if(pt == 0 || !IsOurPositionSelected()) continue;
         double p;
         if(ExecutablePL(p)) plSum += p; else plOk = false;
      }
      pos = StringFormat("%s %.0f contrato(s) @ médio %s | P/L realizável %s", pdir > 0 ? "COMPRA" : (pdir < 0 ? "VENDA" : "MISTA"),
                         pvol, DoubleToString(pavg, g_digits + 1), plOk ? DoubleToString(plSum, 2) : "sem cotação");
   }
   if(g_exitInFlight) pos += " | FECHANDO (" + g_exitReason + ")";

   string target = InpEnableDailyTarget
                   ? StringFormat("%.2f / meta %.2f %s", g_dayRealized + (InpDailyTargetIncludesFloating ? g_dayFloating : 0), InpDailyTargetMoney,
                                  g_targetLatched ? "(ATINGIDA)" : "")
                   : "OFF";

   string txt = StringFormat("%s v%s | %s | %s | magic %I64d | %s\n", EA_NAME, EA_VERSION, g_profileName, _Symbol, InpMagicNumber, g_marginModeText);
   txt += "Estado: " + EntryBlockSummary(schedOk, sec) + "\n";
   txt += StringFormat("Relógio %s | servidor %s | local %s | agenda %s (offset %+d min)\n",
                       InpScheduleClockMode == CLOCK_SERVER ? "SERVIDOR" : "LOCAL",
                       Hhmmss(ServerNow()), Hhmmss(TimeLocal()), schedOk ? Hhmmss(schedNow) : "--", InpServerToScheduleOffsetMinutes);
   txt += StringFormat("Entradas %s | fechamento %s %s\n", EntryWindowText(), InpForceCloseTime, InpEnableForceClose ? "ON" : "OFF");
   txt += "Próxima: " + next + StringFormat(" | hoje: %d executadas, %d ignoradas\n", done, skipped);
   txt += "Posição: " + pos + "\n";
   txt += StringFormat("TP pts: %s | TP R$: %s | SL: %s\n",
                       InpEnableTPPoints ? DoubleToString(InpTPPoints, 2) : "OFF",
                       InpEnableTPMoney ? DoubleToString(InpTPMoney, 2) : "OFF",
                       InpEnableStopLoss ? DoubleToString(InpStopLossPoints, 2) : "OFF (sem stop: exposição aberta)");
   txt += StringFormat("Dia: realizado %.2f | flutuante %.2f | meta: %s\n", g_dayRealized, g_dayFloating, target);
   txt += "Último: " + g_lastEvent;
   Comment(txt);
}

//==================================================================//
//                          CICLO PRINCIPAL                         //
//==================================================================//
void Process(const bool fromTimer)
{
   if(g_busy) return;   // impede reentrância (OnTick/OnTimer/OnTradeTransaction)
   g_busy = true;

   bool ok;
   datetime sn = SchedNow(ok);
   int sec = ok ? SecOfDay(sn) : -1;
   if(ok)
   {
      MqlDateTime sd;
      TimeToStruct(sn, sd);
      g_isFriday = (sd.day_of_week == FRIDAY);
      CheckDayRoll(sn);
   }
   else if(ServerNow() - g_clockWarnAt >= 60)
   {
      g_clockWarnAt = ServerNow();
      Ev("CLOCK_INVALID", "relógio da agenda indisponível", "novas entradas bloqueadas; saídas habilitadas seguem quando possível");
   }

   ReconcilePendingEntry();
   ReconcileExit();
   TrackPositions();
   UpdateDailyResult(ok, sn, false);
   ManageExits(ok, sec);
   if(ok) ProcessSchedule(sec);
   if(fromTimer) UpdatePanel(ok, sn);

   g_busy = false;
}

//==================================================================//
//                          INICIALIZAÇÃO                           //
//==================================================================//
bool ParseHHMM(const string raw, int &sec)
{
   string s = raw;
   StringTrimLeft(s);
   StringTrimRight(s);
   if(StringLen(s) != 5 || StringGetCharacter(s, 2) != ':') return false;
   int idx[4] = {0, 1, 3, 4};
   for(int k = 0; k < 4; k++)
   {
      ushort c = StringGetCharacter(s, idx[k]);
      if(c < '0' || c > '9') return false;
   }
   int h = (int)StringToInteger(StringSubstr(s, 0, 2));
   int m = (int)StringToInteger(StringSubstr(s, 3, 2));
   if(h > 23 || m > 59) return false;
   sec = h * 3600 + m * 60;
   return true;
}

bool ParseList(const string list, const int dir, const string name, string &err)
{
   string s = list;
   StringTrimLeft(s);
   StringTrimRight(s);
   if(s == "") return true;
   string parts[];
   int n = StringSplit(s, ',', parts);
   for(int k = 0; k < n; k++)
   {
      int sec;
      if(!ParseHHMM(parts[k], sec))
      {
         err = StringFormat("%s: valor inválido '%s' (use HH:MM separados por vírgula, ex.: 09:05,10:30)", name, parts[k]);
         return false;
      }
      int m = ArraySize(g_slots);
      ArrayResize(g_slots, m + 1);
      g_slots[m].sec = sec;
      g_slots[m].dir = dir;
      g_slots[m].hhmm = Hhmm(sec);
      g_slots[m].status = ST_PENDING;
      g_slots[m].lastBlock = "";
   }
   return true;
}

bool ValidateVolume(string &err)
{
   double vmin  = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
   double vmax  = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
   double vstep = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
   g_volume = (double)InpContracts;
   if(vmin <= 0 || vstep <= 0) { err = StringFormat("propriedades de volume inválidas (min=%.2f step=%.2f)", vmin, vstep); return false; }
   if(g_volume < vmin - 1e-9 || (vmax > 0 && g_volume > vmax + 1e-9))
   { err = StringFormat("InpContracts=%d fora do permitido [%.2f, %.2f]", InpContracts, vmin, vmax); return false; }
   double steps = (g_volume - vmin) / vstep;
   if(MathAbs(steps - MathRound(steps)) > 1e-6)
   { err = StringFormat("InpContracts=%d não respeita o passo %.2f (mínimo %.2f); o EA não arredonda", InpContracts, vstep, vmin); return false; }
   return true;
}

void PrintInit()
{
   bool ok;
   datetime sn = SchedNow(ok);
   long exeMode  = SymbolInfoInteger(_Symbol, SYMBOL_TRADE_EXEMODE);
   long fillMode = SymbolInfoInteger(_Symbol, SYMBOL_FILLING_MODE);
   string cur = AccountInfoString(ACCOUNT_CURRENCY);

   Ev("INIT", StringFormat("v%s perfil=%s símbolo=%s magic=%I64d contratos=%.2f", EA_VERSION, g_profileName, _Symbol, InpMagicNumber, g_volume),
      g_isTester ? "Strategy Tester" : "tempo real");
   Ev("INIT_SYMBOL", "propriedades do contrato",
      StringFormat("digits=%d point=%s tick_size=%s tick_value=%.4f vol_min=%.2f vol_max=%.2f vol_step=%.2f stops_level=%d trade_mode=%s exec=%s filling_flags=%d filling_usado=%s conta=%s moeda=%s",
                   g_digits, DoubleToString(g_point, g_digits), DoubleToString(g_tick, g_digits),
                   SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE),
                   SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN), SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX), SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP),
                   (int)SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL),
                   EnumToString((ENUM_SYMBOL_TRADE_MODE)SymbolInfoInteger(_Symbol, SYMBOL_TRADE_MODE)),
                   EnumToString((ENUM_SYMBOL_TRADE_EXECUTION)exeMode), (int)fillMode, EnumToString(g_fill), g_marginModeText, cur));
   Ev("INIT_CLOCK", "confira antes de operar: a agenda usa o horário 'agenda'",
      StringFormat("servidor=%s local=%s gmt=%s agenda=%s relógio=%s offset=%+d min",
                   Ts(ServerNow()), Ts(TimeLocal()), Ts(TimeGMT()), ok ? Ts(sn) : "INDISPONÍVEL",
                   InpScheduleClockMode == CLOCK_SERVER ? "SERVIDOR" : "LOCAL_PC", InpServerToScheduleOffsetMinutes));

   string sched = "";
   for(int i = 0; i < ArraySize(g_slots); i++)
      sched += (i > 0 ? ", " : "") + g_slots[i].hhmm + (g_slots[i].dir > 0 ? " C" : " V");
   Ev("INIT_SCHEDULE", StringFormat("compra='%s' venda='%s'", g_buyList, g_sellList), sched == "" ? "agenda vazia" : sched);

   Ev("INIT_PARAMS", "03 AGENDA", StringFormat("EnableBuy=%s EnableSell=%s", InpEnableBuy ? "true" : "false", InpEnableSell ? "true" : "false"));
   Ev("INIT_PARAMS", "04 FILTROS", StringFormat("MaxSpreadPoints=%.2f MaxQuoteAgeSeconds=%d", InpMaxSpreadPoints, InpMaxQuoteAgeSeconds));
   Ev("INIT_PARAMS", "05 RELÓGIO/JANELA", StringFormat("entradas %s-%s (fim exclusivo) tolerância=%ds | sexta: %s", InpEntryStartTime, InpEntryEndTime, InpEntryWindowSeconds,
                                                       InpFridayCutoffEnable ? "último horário " + InpFridayLastEntryTime + " inclusivo (só bloqueia entradas, não fecha posição)" : "igual aos outros dias"));
   Ev("INIT_PARAMS", "06 EXECUÇÃO", StringFormat("desvio=%d point filling=%s confirm=%ds retryClose=%ds",
                                                InpMaxDeviationPoints, EnumToString(InpFillingMode), InpConfirmTimeoutSeconds, InpCloseRetrySeconds));
   Ev("INIT_PARAMS", "07 RISCO", StringFormat("contratos=%d unidade_pontos=%s (1 ponto = %s no preço) soma=%s", InpContracts,
                                             InpPointUnit == UNIT_PRICE ? "PREÇO" : "SYMBOL_POINT", DoubleToString(g_unit, g_digits),
                                             g_indep ? (InpStackUseMaxContracts ? StringFormat("INDEPENDENTE (cada horário = operação com TP próprio), máx %d contratos", InpStackMaxContracts)
                                                                                : "INDEPENDENTE (cada horário = operação com TP próprio), sem limite (só margem)")
                                             : !g_stack ? "NÃO (uma posição por vez)"
                                             : (InpStackUseMaxContracts ? StringFormat("SIM, mesma direção, máx %d contratos", InpStackMaxContracts)
                                                                        : "SIM, mesma direção, SEM LIMITE (só margem)")));
   if(MultiPos())
      Ev("RISK_NOTICE", g_indep ? "VÁRIAS OPERAÇÕES SIMULTÂNEAS" : "SOMA DE CONTRATOS ATIVA", "cada horário na mesma direção aumenta a posição sem stop; exposição limitada só pela margem"
         + (InpStackUseMaxContracts ? StringFormat(" e pelo máximo de %d contratos", InpStackMaxContracts) : "")
         + "; TP/meta valem sobre o preço médio e o lucro total");
   Ev("INIT_PARAMS", "08 STOP LOSS", InpEnableStopLoss ? StringFormat("ATIVO %.2f pts = %s no preço", InpStopLossPoints, DoubleToString(PtsToPrice(InpStopLossPoints), g_digits))
                                                       : "DESATIVADO: ordens com SL=0; sem saída por prejuízo, tempo ou sinal");
   Ev("INIT_PARAMS", "09 PROFIT", StringFormat("TP pontos=%s TP servidor=%s TP R$=%s",
                                              InpEnableTPPoints ? StringFormat("%.2f (=%s no preço, %.1f ticks)", InpTPPoints, DoubleToString(PtsToPrice(InpTPPoints), g_digits), PtsToPrice(InpTPPoints) / g_tick) : "OFF",
                                              InpEnableTPPoints ? (ServerTPAllowed() ? "sim"
                                                                  : (g_isTester && InpTPPointsServerSide ? "não no TESTER (last dos dados não é confiável; monitor do EA pelo bid/ask)"
                                                                                                         : "não (monitor local)")) : "-",
                                              InpEnableTPMoney ? DoubleToString(InpTPMoney, 2) + " " + cur : "OFF"));
   Ev("INIT_PARAMS", "10 FECHAMENTO", InpEnableForceClose ? "ATIVO às " + InpForceCloseTime + " (depende do terminal ligado e conectado)" : "DESATIVADO");
   Ev("INIT_PARAMS", "11 META", InpEnableDailyTarget ? StringFormat("ATIVA %.2f %s modo=%s fecharPosição=%s", InpDailyTargetMoney, cur,
                                                                    InpDailyTargetIncludesFloating ? "realizado+flutuante" : "realizado",
                                                                    InpClosePositionOnDailyTarget ? "sim" : "não")
                                                     : "DESATIVADA");
   Ev("INIT_PARAMS", "13 CSV", InpEnableCSVLog ? "MQL5\\Files\\B3Agendado\\" : "desativado");

   Ev("RISK_NOTICE", InpEnableStopLoss ? "Stop Loss ativo" : "SEM STOP LOSS",
      "posição exposta a movimento contrário, gap, leilão e margem até uma saída habilitada; TP R$/meta/fechamento dependem do terminal ligado");
   if(g_netting)
      Ev("RISK_NOTICE", "conta netting", "não opere manualmente nem com outro EA neste símbolo: posições se misturam; o EA bloqueia entradas se achar posição de outro dono");
   if(StringFind(_Symbol, "$") >= 0)
      Ev("WARN_SYMBOL", "símbolo parece série contínua ($)", "normalmente não é negociável; use o contrato vigente (ex.: WINZ26/WDOX26)");
}

int OnInit()
{
   g_isTester = (bool)MQLInfoInteger(MQL_TESTER);

   if(InpMagicNumber == 0)                         { Print(EA_NAME, " INIT_ERROR: InpMagicNumber não pode ser 0"); return INIT_PARAMETERS_INCORRECT; }
   if(InpContracts <= 0)                           { Print(EA_NAME, " INIT_ERROR: InpContracts deve ser > 0"); return INIT_PARAMETERS_INCORRECT; }
   if(InpPositionMode != POSMODE_SINGLE && InpStackUseMaxContracts && InpStackMaxContracts < InpContracts)
                                                   { Print(EA_NAME, " INIT_ERROR: InpStackMaxContracts menor que InpContracts"); return INIT_PARAMETERS_INCORRECT; }
   if(StringLen(InpOrderComment) > 20)             { Print(EA_NAME, " INIT_ERROR: InpOrderComment com mais de 20 caracteres"); return INIT_PARAMETERS_INCORRECT; }
   if(InpEntryWindowSeconds < 1 || InpEntryWindowSeconds > 59)
                                                   { Print(EA_NAME, " INIT_ERROR: InpEntryWindowSeconds deve estar entre 1 e 59"); return INIT_PARAMETERS_INCORRECT; }
   if(InpMaxQuoteAgeSeconds < 1)                   { Print(EA_NAME, " INIT_ERROR: InpMaxQuoteAgeSeconds deve ser >= 1"); return INIT_PARAMETERS_INCORRECT; }
   if(InpConfirmTimeoutSeconds < 2)                { Print(EA_NAME, " INIT_ERROR: InpConfirmTimeoutSeconds deve ser >= 2"); return INIT_PARAMETERS_INCORRECT; }
   if(InpCloseRetrySeconds < 1)                    { Print(EA_NAME, " INIT_ERROR: InpCloseRetrySeconds deve ser >= 1"); return INIT_PARAMETERS_INCORRECT; }
   if(InpMaxDeviationPoints < 0)                   { Print(EA_NAME, " INIT_ERROR: InpMaxDeviationPoints deve ser >= 0"); return INIT_PARAMETERS_INCORRECT; }
   if(InpMaxSpreadPoints < 0)                      { Print(EA_NAME, " INIT_ERROR: InpMaxSpreadPoints deve ser >= 0"); return INIT_PARAMETERS_INCORRECT; }
   if(InpEnableTPPoints && InpTPPoints <= 0)       { Print(EA_NAME, " INIT_ERROR: TP por pontos ativado com InpTPPoints <= 0"); return INIT_PARAMETERS_INCORRECT; }
   if(InpEnableTPMoney && InpTPMoney <= 0)         { Print(EA_NAME, " INIT_ERROR: TP monetário ativado com InpTPMoney <= 0"); return INIT_PARAMETERS_INCORRECT; }
   if(InpEnableDailyTarget && InpDailyTargetMoney <= 0) { Print(EA_NAME, " INIT_ERROR: meta diária ativada com InpDailyTargetMoney <= 0"); return INIT_PARAMETERS_INCORRECT; }
   if(InpEnableStopLoss && InpStopLossPoints <= 0) { Print(EA_NAME, " INIT_ERROR: Stop Loss ativado com InpStopLossPoints <= 0"); return INIT_PARAMETERS_INCORRECT; }

   // ---- símbolo
   g_point  = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
   g_tick   = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   g_digits = (int)SymbolInfoInteger(_Symbol, SYMBOL_DIGITS);
   if(g_point <= 0 || g_tick <= 0)
   { PrintFormat("%s INIT_ERROR: propriedades do símbolo inválidas (point=%g tick_size=%g)", EA_NAME, g_point, g_tick); return INIT_FAILED; }
   g_unit = (InpPointUnit == UNIT_PRICE) ? 1.0 : g_point;
   if(InpEnableTPPoints && PtsToPrice(InpTPPoints) < g_tick)
   { PrintFormat("%s INIT_ERROR: TP de %.4f pts é menor que 1 tick (%g no preço)", EA_NAME, InpTPPoints, g_tick); return INIT_PARAMETERS_INCORRECT; }
   if(InpEnableStopLoss && PtsToPrice(InpStopLossPoints) < g_tick)
   { PrintFormat("%s INIT_ERROR: SL de %.4f pts é menor que 1 tick (%g no preço)", EA_NAME, InpStopLossPoints, g_tick); return INIT_PARAMETERS_INCORRECT; }

   string err = "";
   if(!ValidateVolume(err)) { Print(EA_NAME, " INIT_ERROR: ", err); return INIT_PARAMETERS_INCORRECT; }

   // ---- perfil
   string up = _Symbol;
   StringToUpper(up);
   bool hasWin = StringFind(up, "WIN") >= 0, hasWdo = StringFind(up, "WDO") >= 0;
   if(InpAssetProfile == PROFILE_WIN)      g_profile = PROFILE_WIN;
   else if(InpAssetProfile == PROFILE_WDO) g_profile = PROFILE_WDO;
   else if(hasWin && !hasWdo)              g_profile = PROFILE_WIN;
   else if(hasWdo && !hasWin)              g_profile = PROFILE_WDO;
   else
   {
      PrintFormat("%s INIT_ERROR: AUTO não identificou WIN/WDO em '%s'. Escolha InpAssetProfile=WIN ou WDO.", EA_NAME, _Symbol);
      return INIT_PARAMETERS_INCORRECT;
   }
   g_profileName = (g_profile == PROFILE_WIN) ? "WIN" : "WDO";
   g_buyList  = (g_profile == PROFILE_WIN) ? InpWINBuyTimes  : InpWDOBuyTimes;
   g_sellList = (g_profile == PROFILE_WIN) ? InpWINSellTimes : InpWDOSellTimes;

   // ---- agenda
   ArrayResize(g_slots, 0);
   if(!ParseList(g_buyList, +1, g_profileName + " COMPRA", err) || !ParseList(g_sellList, -1, g_profileName + " VENDA", err))
   { Print(EA_NAME, " INIT_ERROR: ", err); return INIT_PARAMETERS_INCORRECT; }
   int n = ArraySize(g_slots);
   for(int a = 0; a < n; a++)
      for(int b = a + 1; b < n; b++)
         if(g_slots[a].sec == g_slots[b].sec)
         {
            PrintFormat("%s INIT_ERROR: horário %s %s", EA_NAME, g_slots[a].hhmm,
                        g_slots[a].dir == g_slots[b].dir ? "duplicado na mesma lista" : "está na compra E na venda (conflito)");
            return INIT_PARAMETERS_INCORRECT;
         }
   for(int a = 1; a < n; a++)   // ordena por horário (só para painel/varredura; não altera a agenda)
      for(int b = a; b > 0 && g_slots[b - 1].sec > g_slots[b].sec; b--)
      {
         SSlot tmp = g_slots[b];
         g_slots[b] = g_slots[b - 1];
         g_slots[b - 1] = tmp;
      }

   // ---- horários
   if(!ParseHHMM(InpEntryStartTime, g_startSec)) { Print(EA_NAME, " INIT_ERROR: InpEntryStartTime inválido (HH:MM)"); return INIT_PARAMETERS_INCORRECT; }
   if(!ParseHHMM(InpEntryEndTime, g_endSec))     { Print(EA_NAME, " INIT_ERROR: InpEntryEndTime inválido (HH:MM)"); return INIT_PARAMETERS_INCORRECT; }
   if(!ParseHHMM(InpForceCloseTime, g_forceSec)) { Print(EA_NAME, " INIT_ERROR: InpForceCloseTime inválido (HH:MM)"); return INIT_PARAMETERS_INCORRECT; }
   if(g_startSec >= g_endSec)                    { Print(EA_NAME, " INIT_ERROR: início de entradas deve ser antes do fim"); return INIT_PARAMETERS_INCORRECT; }
   if(!ParseHHMM(InpFridayLastEntryTime, g_friEndSec)) { Print(EA_NAME, " INIT_ERROR: InpFridayLastEntryTime inválido (HH:MM)"); return INIT_PARAMETERS_INCORRECT; }
   if(InpFridayCutoffEnable && g_friEndSec < g_startSec) { Print(EA_NAME, " INIT_ERROR: último horário de sexta antes do início das entradas"); return INIT_PARAMETERS_INCORRECT; }
   g_friEndSec += 60;   // inclusivo: o minuto HH:MM inteiro (com a tolerância de segundos) ainda é permitido

   // ---- conta
   ENUM_ACCOUNT_MARGIN_MODE mm = (ENUM_ACCOUNT_MARGIN_MODE)AccountInfoInteger(ACCOUNT_MARGIN_MODE);
   g_netting = (mm != ACCOUNT_MARGIN_MODE_RETAIL_HEDGING);
   g_marginModeText = (mm == ACCOUNT_MARGIN_MODE_RETAIL_HEDGING) ? "HEDGING" : (mm == ACCOUNT_MARGIN_MODE_EXCHANGE ? "EXCHANGE(netting)" : "NETTING");
   g_indep = (InpPositionMode == POSMODE_INDEPENDENT) && !g_netting;
   g_stack = (InpPositionMode == POSMODE_STACK);
   if(InpPositionMode == POSMODE_INDEPENDENT && g_netting)
      PrintFormat("%s AVISO: conta %s não permite posições independentes no mesmo símbolo; operando UMA posição por vez.", EA_NAME, g_marginModeText);

   // ---- execução
   g_trade.SetExpertMagicNumber((ulong)InpMagicNumber);
   g_trade.SetDeviationInPoints((ulong)InpMaxDeviationPoints);
   g_trade.SetAsyncMode(false);
   g_trade.SetMarginMode();
   g_trade.LogLevel(LOG_LEVEL_ERRORS);
   if(InpFillingMode == FILLPOL_FOK)         g_fill = ORDER_FILLING_FOK;
   else if(InpFillingMode == FILLPOL_IOC)    g_fill = ORDER_FILLING_IOC;
   else if(InpFillingMode == FILLPOL_RETURN) g_fill = ORDER_FILLING_RETURN;
   else
   {
      long fm = SymbolInfoInteger(_Symbol, SYMBOL_FILLING_MODE);
      if((fm & SYMBOL_FILLING_FOK) != 0)      g_fill = ORDER_FILLING_FOK;
      else if((fm & SYMBOL_FILLING_IOC) != 0) g_fill = ORDER_FILLING_IOC;
      else                                    g_fill = ORDER_FILLING_RETURN;
   }
   g_trade.SetTypeFilling(g_fill);

   // ---- persistência: conta + magic + símbolo (+ data/horário/direção por chave)
   g_gvPrefix = StringFormat("%s%I64d_%I64d_%s", g_isTester ? "B3AT_" : "B3A_", AccountInfoInteger(ACCOUNT_LOGIN), InpMagicNumber, SymbolTag());
   if(StringLen(g_gvPrefix) + 16 > 63)
   { PrintFormat("%s INIT_ERROR: chave de persistência longa demais (%s)", EA_NAME, g_gvPrefix); return INIT_FAILED; }
   if(g_isTester) GlobalVariablesDeleteAll(g_gvPrefix);   // teste novo não herda estado de teste anterior

   if(InpEnableCSVLog) FolderCreate("B3Agendado");

   // Painel só onde há gráfico: tempo real ou tester visual. Com painel, timer de 100 ms para a animação;
   // a lógica de negociação continua rodando uma vez por segundo do servidor (OnTimer).
   g_panelOn = InpShowPanel && (!g_isTester || (bool)MQLInfoInteger(MQL_VISUAL_MODE));
   if(g_panelOn)
   {
      if(InpShowComment) Comment("");
      ChartSetInteger(0, CHART_FOREGROUND, false);
      if(InpPanelHideTradeHistory) ChartSetInteger(0, CHART_SHOW_TRADE_HISTORY, false);
      if(!g_panel.Create(StringFormat("B3AP_%I64d_", InpMagicNumber), InpPanelX, InpPanelY, InpPanelAnimate)) g_panelOn = false;
   }
   bool timerOk = g_panelOn ? EventSetMillisecondTimer(100) : EventSetTimer(1);
   if(!timerOk) { PrintFormat("%s INIT_ERROR: timer falhou (erro %d)", EA_NAME, GetLastError()); return INIT_FAILED; }
   g_statsDirty = true;

   g_curDate = 0;
   g_entryPending = false;
   g_exitInFlight = false;
   g_trackedPos = 0;

   PrintInit();
   Process(true);
   return INIT_SUCCEEDED;
}

void OnDeinit(const int reason)
{
   EventKillTimer();
   Ev("DEINIT", StringFormat("motivo=%d", reason), "estado do dia preservado (GlobalVariables)");
   if(g_isTester && g_gvPrefix != "") GlobalVariablesDeleteAll(g_gvPrefix);
   g_panel.Destroy();
   Comment("");
}

void OnTimer()
{
   if(!g_panelOn) { Process(true); return; }
   datetime s = ServerNow();
   if(s != g_lastProcSec)
   {
      g_lastProcSec = s;
      Process(true);                 // negociação + dados do painel (1x por segundo)
   }
   else if(g_panel.Animate())
      g_panel.Draw();                // só redesenha enquanto alguma barra está em movimento
}

void OnChartEvent(const int id, const long &lparam, const double &dparam, const string &sparam)
{
   if(g_panelOn && g_panel.OnEvent(id, sparam))
   {
      g_panel.Draw();
      ChartRedraw();
   }
}

void OnTick()
{
   Process(false);
}

void OnTradeTransaction(const MqlTradeTransaction &trans, const MqlTradeRequest &request, const MqlTradeResult &result)
{
   if(trans.type == TRADE_TRANSACTION_DEAL_ADD || trans.type == TRADE_TRANSACTION_ORDER_DELETE || trans.type == TRADE_TRANSACTION_HISTORY_ADD)
   {
      g_lastRealizedAt = 0;   // força recálculo do realizado
      g_statsDirty = true;    // e das estatísticas do painel
      Process(false);
   }
}
//+------------------------------------------------------------------+
