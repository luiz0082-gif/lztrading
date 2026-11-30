//+------------------------------------------------------------------+
//| WIN_MicroMomento85.mq5                                           |
//| LZ Trading - HFT de micro momento no WIN dentro das janelas dos  |
//| horarios do estudo (09:15, 09:45, 10:00, 11:45, 12:00, 12:30,    |
//| 13:45, 14:15, 14:45).                                            |
//|                                                                  |
//| O que faz:                                                       |
//|  - cada horario abre uma JANELA de 15 min (09:15 -> 09:30)        |
//|  - dentro da janela, a cada tick mede o micro momento do preco   |
//|    (meio bid/ask): deslocamento nos ultimos N ms, numero de ticks |
//|    e confirmacao no trecho mais recente                           |
//|  - momento para cima = COMPRA, para baixo = VENDA (os dois lados)|
//|  - fim da janela so encerra NOVAS entradas; posicoes abertas      |
//|    seguem ate o alvo/recuo colado                                 |
//|  - saida: alvo minimo + recuo colado (piso nunca abaixo do alvo)  |
//|  - stop loss implementado e DESATIVADO por padrao                 |
//|  - 17:30 (ou antes do fim da sessao): fecha TUDO, sem chave       |
//|                                                                  |
//| RISCO SEM STOP: entradas a favor do momento que nao andam ficam   |
//| abertas ate o alvo ou ate 17:30. Varias podem acumular (limite em |
//| InpMaxOpen / InpMaxPerSide). Piso e saidas sao VIRTUAIS: terminal |
//| desligado = nada fecha. Nada aqui e evidencia de lucro.           |
//+------------------------------------------------------------------+
#property copyright "LZ Trading"
#property version   "1.01"
#property description "COM ALAVANCAGEM (escada de contratos). HFT micro momento WIN nas janelas de 15 min."
#property description "Compra e venda pelo momento do preco. Saida: alvo + recuo colado. SL desligado. Fecha tudo 17:30."

#include <Trade\Trade.mqh>

// v1.01 (16/11/2026): meta diaria bate pelo REALIZADO (fechado). Antes somava o flutuante:
//   no teste do usuario (01/10) o realizado passou de R$ 300 e o EA seguiu abrindo, porque
//   5 posicoes presas deixavam realizado + flutuante abaixo da meta. Fechar as abertas ao bater
//   a meta agora nasce DESLIGADO (fecharia as presas no prejuizo).
// ALAV 1.00 (16/11/2026): base v1.01 + menu de ALAVANCAGEM (contratos por entrada):
//   FIXO, ESCADA APOS GANHO (padrao), ESCADA POR ENTRADA, PELO SALDO. Teto 10 por entrada
//   e teto de contratos abertos somados. Magic/comentario/CSV proprios.
// ALAV 1.01 (16/11/2026): margem. Antes de cada entrada confere se o nivel da escada cabe na
//   margem livre (OrderCalcMargin ou margem manual, usando ate InpLevMarginUsePct%). Nao cabe:
//   escada volta a base (padrao) ou usa o maximo que cabe. Recusa NO_MONEY da corretora tambem
//   volta a escada a base. Margem que a corretora nao informa = deixa passar (log mostra).
// ALAV 1.02 (16/11/2026): STOP QUE APERTA COM O TEMPO. Nos testes, posicoes que passam de 10 min
//   sem bater o alvo perdem (<10 min: +R$ 215 mil; >10 min: -R$ 177 mil). Com InpSLTimeTighten
//   ligado e o stop por pontos ligado, o stop cai em degraus conforme a posicao fica aberta
//   (nunca fica mais largo que InpSLPoints). Desligado = comportamento identico a v1.01.
// ALAV+REC 1.01 (17/11/2026): InpOneAtATime=true (menu 05): sinal novo so com tudo fechado; filhos do recovery nao sao bloqueados.
// ALAV+REC 1.00 (16/11/2026): ALAV 1.02 + RECOVERY por cesta (martingale). Posicao original + entradas
//   de recovery no MESMO lado quando o preco anda InpRecStepPts contra a ultima entrada; volume do nivel k =
//   InpRecBaseContracts x InpRecMultiplier^k; a cesta sai quando o PRECO MEDIO tem +InpRecTargetPts (recuo
//   colado). A escada de contratos nao muda com cestas em recovery. 17:30 fecha tudo. Conta netting: sem recovery.
#define MM_VERSION    "ALAV-REC-1.01"
#define MM_CSV_SCHEMA "MM85-1"
#define MM_MAXWIN     20
#define MM_BUF        8192

enum ENUM_MM_LEV
  {
   MM_LEV_FIXO    = 0,  // Fixo (InpContracts em toda entrada)
   MM_LEV_GANHO   = 1,  // Escada apos ganho (+passo a cada saida com lucro, volta a base na perda)
   MM_LEV_ENTRADA = 2,  // Escada por entrada (+passo a cada entrada, volta a base no teto)
   MM_LEV_SALDO   = 3   // Pelo saldo (1 contrato a cada R$ X de saldo)
  };

enum ENUM_MM_MARGIN
  {
   MM_MARGEM_BASE   = 0,  // Volta a escada para a base (1)
   MM_MARGEM_MAXIMO = 1   // Usa o maximo de contratos que cabe
  };

enum ENUM_MM_SIDES
  {
   MM_AMBOS     = 0,  // Compra e venda
   MM_SO_COMPRA = 1,  // So compra
   MM_SO_VENDA  = 2   // So venda
  };

//====================================================================
// INPUTS
//====================================================================
input group "01 IDENTIFICACAO"
input long   InpMagic   = 20261119;   // Magic number (diferente das versoes sem recovery)
input string InpComment = "MM85R";    // Prefixo do comentario das ordens

input group "02 JANELAS (horario do servidor = Brasilia na Clear)"
input string InpWindows       = "09:15,09:45,10:00,11:45,12:00,12:30,13:45,14:15,14:45"; // Inicio das janelas HH:MM
input int    InpWindowMinutes = 15;      // Duracao de cada janela (min)
input int    InpClockOffsetMin = 0;      // Ajuste servidor -> horario da agenda (min)
input string InpEntryEnd      = "17:00"; // Nenhuma entrada a partir deste horario

input group "03 SINAL - MICRO MOMENTO (ticks)"
input ENUM_MM_SIDES InpSides       = MM_AMBOS; // Lados permitidos
input int    InpMomWindowMs        = 2000;     // Janela do momento (ms)
input int    InpMomMinPts          = 25;       // Deslocamento minimo na janela (pts)
input int    InpMomMinTicks        = 5;        // Minimo de ticks na janela
input int    InpMomConfirmMs       = 500;      // Trecho final que precisa confirmar a direcao (ms)
input int    InpMomConfirmPts      = 5;        // Deslocamento minimo no trecho final (pts)
input int    InpCooldownMs         = 2000;     // Intervalo minimo entre entradas (ms)

input group "04 EXECUCAO"
input int  InpDeviationPts   = 50;     // Desvio maximo (pts)
input bool InpUseMaxSpread   = true;   // Limitar spread na entrada
input int  InpMaxSpreadPts   = 10;     // Spread maximo (pts)
input int  InpMaxQuoteAgeSec = 5;      // Cotacao mais velha que isso bloqueia a entrada (s)
input int  InpCloseRetrySec  = 1;      // Intervalo entre tentativas de fechamento (s)
input bool InpUseJumpFilter  = true;   // Ignorar cotacao com salto anormal (pico/saida)
input int  InpMaxJumpPts     = 500;    // Salto maximo aceito entre duas cotacoes (pts)

input group "05 GESTAO DE RISCO"
input double InpContracts          = 1;      // Contratos base por entrada (inicio da escada)
input bool   InpOneAtATime       = true;   // 1 operacao por vez: so abre sinal novo com tudo fechado (filhos do recovery nao contam)
input int    InpMaxOpen            = 6;      // Maximo de posicoes abertas ao mesmo tempo
input int    InpMaxPerSide         = 3;      // Maximo de posicoes abertas por lado
input int    InpMaxEntriesWindow   = 40;     // Maximo de entradas por janela
input bool   InpUseDailyLoss       = false;  // Limite de perda diaria (R$)
input double InpDailyLossMoney     = 500;    // Perda diaria maxima (R$, realizado + flutuante)
input bool   InpDailyLossCloseOpen = true;   // Ao bater a perda: fechar posicoes abertas
input double InpExtraCostPerSide   = 0;      // Custo extra por contrato por lado (R$)

input group "06 ALAVANCAGEM (contratos por entrada)"
input ENUM_MM_LEV InpLevMode            = MM_LEV_GANHO; // Tipo de alavancagem
input double      InpLevMaxContracts    = 10;    // Teto de contratos por entrada
input double      InpLevStep            = 1;     // Passo da escada (contratos)
input bool        InpLevResetOnDay      = true;  // Escada volta a base no inicio de cada dia
input double      InpLevBalancePerCtr   = 5000;  // Pelo saldo: R$ de saldo por contrato
input double      InpMaxOpenContracts   = 30;    // Teto de contratos abertos somados (todas as posicoes)
input bool        InpLevCheckMargin     = true;  // Conferir margem antes de cada entrada
input ENUM_MM_MARGIN InpLevMarginMode   = MM_MARGEM_BASE; // Se o nivel nao couber na margem
input double      InpLevMarginUsePct    = 90;    // Usar no maximo X% da margem livre
input bool        InpLevUseManualMargin = false; // Usar margem manual por contrato (se a corretora nao informar)
input double      InpLevManualMarginPerCtr = 150; // Margem manual por contrato (R$)

input group "07 RECOVERY (martingale por cesta - vale para todas as operacoes)"
input bool   InpUseRecovery            = true;  // Ativar recovery
input int    InpRecStepPts             = 300;   // Distancia contra a ultima entrada para nova entrada (pts)
input double InpRecBaseContracts       = 1;     // Contratos base do recovery (nivel k = base x multiplicador^k)
input double InpRecMultiplier          = 2.0;   // Multiplicador por nivel (1x2=2, 4, 8...)
input int    InpRecMaxLevels           = 3;     // Maximo de entradas de recovery por cesta
input double InpRecMaxTotalContracts   = 25;    // Teto de contratos da cesta (inclui a entrada original)
input int    InpRecMaxBaskets          = 1;     // Maximo de cestas em recovery ao mesmo tempo
input int    InpRecTargetPts           = 50;    // Alvo sobre o preco medio da cesta (pts, minimo = alvo da entrada)
input int    InpRecStopBeforeCloseMin  = 30;    // Sem novas entradas de recovery X min antes do fechamento

input group "08 PROFIT / ALVO (saida com lucro)"
input int    InpTargetPts     = 30;     // Alvo minimo por entrada (pts) - piso da saida
input bool   InpUseTrailing   = true;   // Depois do alvo, seguir com recuo colado
input int    InpTrailPts      = 15;     // Recuo colado: distancia do pico (pts)
input int    InpArmPts        = 10;     // Passar do alvo por X pts para travar o piso
input int    InpExitBufferPts = 5;      // Folga: manda sair X pts antes do piso
input bool   InpUseTPMoney    = false;  // TP por dinheiro, por entrada
input double InpTPMoney       = 20;     // TP por entrada (R$)

input group "09 STOP LOSS (desativado por padrao)"
input bool   InpUseStopLoss = false;  // Ativar stop loss
input bool   InpSLUsePoints = true;   // Stop por pontos
input int    InpSLPoints    = 300;    // Stop (pts)
input bool   InpSLUseMoney  = false;  // Stop por dinheiro, por entrada
input double InpSLMoney     = 60;     // Stop por entrada (R$)
input bool   InpSLTimeTighten = false; // Stop por pontos aperta com o tempo da posicao aberta
input int    InpSLStage1Min   = 10;    // Degrau 1: a partir de X min abertos
input int    InpSLStage1Pts   = 300;   // Degrau 1: stop passa a (pts)
input int    InpSLStage2Min   = 30;    // Degrau 2: a partir de X min abertos
input int    InpSLStage2Pts   = 150;   // Degrau 2: stop passa a (pts)

input group "10 META DIARIA"
input bool   InpUseDailyTarget       = false;  // Ativar meta diaria (R$)
input double InpDailyTargetMoney     = 300;    // Meta diaria (R$)
input bool   InpDailyTargetFloating  = false;  // Tambem bater a meta por realizado + flutuante (o realizado sozinho sempre bate)
input bool   InpDailyTargetCloseOpen = false;  // Ao bater a meta: fechar posicoes abertas (pode realizar prejuizo das presas)

input group "11 FECHAMENTO DO PREGAO (sempre ativo)"
input string InpCloseTime           = "17:30"; // Fecha todas as posicoes do EA neste horario
input bool   InpUseSessionEnd       = true;    // Fechar antes, se a sessao terminar mais cedo
input int    InpSessionEndBeforeMin = 10;      // Minutos antes do fim da sessao

input group "12 PAINEL E LOG"
input bool InpShowPanel   = true;   // Painel no grafico
input bool InpCSV         = true;   // Gravar CSV de eventos
input bool InpLogSignals  = false;  // Registrar sinais bloqueados (log grande)

//====================================================================
// ESTADO
//====================================================================
struct SCloseTry { ulong ticket; datetime last; string why; };

CTrade    g_trade;
SCloseTry g_ct[];
int       g_win[MM_MAXWIN];
int       g_nwin = 0;
string    g_pfx = "";
bool      g_netting = false, g_tester = false;
double    g_point = 0, g_tickSize = 0, g_tickValue = 0;
int       g_endMod = 0, g_closeCfg = 0, g_closeMod = 0;
int       g_dayKey = 0;
double    g_realized = 0;
datetime  g_realAt = 0;
bool      g_dirty = true;
datetime  g_panelAt = 0;
long      g_lastEntryMs = 0;
string    g_lastSignal = "";
string    g_lastBlock = "";
// buffer de ticks (anel)
long      g_tMs[MM_BUF];
double    g_tMid[MM_BUF];
int       g_head = -1, g_count = 0;

//====================================================================
// UTILITARIOS
//====================================================================
datetime NowSched()
  {
   datetime t = TimeTradeServer();
   if(t <= 0) t = TimeCurrent();
   return t + InpClockOffsetMin * 60;
  }
int ModOf(const datetime t) { MqlDateTime d; TimeToStruct(t, d); return d.hour * 60 + d.min; }
int DayKeyOf(const datetime t) { MqlDateTime d; TimeToStruct(t, d); return d.year * 10000 + d.mon * 100 + d.day; }
string ModStr(const int m) { return StringFormat("%02d:%02d", m / 60, m % 60); }

bool ParseHHMM(const string s, int &mod)
  {
   if(StringLen(s) != 5 || StringGetCharacter(s, 2) != ':') return false;
   for(int i = 0; i < 5; i++)
     {
      if(i == 2) continue;
      ushort c = StringGetCharacter(s, i);
      if(c < '0' || c > '9') return false;
     }
   int h = (int)StringToInteger(StringSubstr(s, 0, 2));
   int m = (int)StringToInteger(StringSubstr(s, 3, 2));
   if(h > 23 || m > 59) return false;
   mod = h * 60 + m;
   return true;
  }

double MoneyOfPts(const double pts, const double vol)
  {
   if(g_tickSize <= 0) return 0;
   return pts * g_point / g_tickSize * g_tickValue * vol;
  }

string GK(const string k) { return g_pfx + k; }
double GGet(const string k, const double def) { string n = GK(k); return GlobalVariableCheck(n) ? GlobalVariableGet(n) : def; }
void   GSet(const string k, const double v) { GlobalVariableSet(GK(k), v); }
void   GDel(const string k) { string n = GK(k); if(GlobalVariableCheck(n)) GlobalVariableDel(n); }

//====================================================================
// LOG / CSV
//====================================================================
void CsvWrite(const string line)
  {
   if(!InpCSV) return;
   MqlDateTime d; TimeToStruct(NowSched(), d);
   string fn = StringFormat("WIN_MicroMomento85\\MM85R_%s_%I64d_%04d%02d.csv", _Symbol, InpMagic, d.year, d.mon);
   int h = FileOpen(fn, FILE_READ | FILE_WRITE | FILE_TXT | FILE_ANSI | FILE_SHARE_READ);
   if(h == INVALID_HANDLE) return;
   if(FileSize(h) == 0)
      FileWriteString(h, "schema;data_hora_agenda;evento;janela;lado;ticket;preco;bid;ask;pts;rs;dia_realizado;motivo;retcode;detalhe;mfe_pts;mae_pts;segundos\r\n");
   FileSeek(h, 0, SEEK_END);
   FileWriteString(h, line + "\r\n");
   FileClose(h);
  }

void Ev(const string ev, const string win, const string side, const ulong ticket, const double price,
        const double pts, const double money, const string reason, const uint rc, const string detail,
        const string mfe = "", const string mae = "", const string secs = "")
  {
   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID), ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   PrintFormat("MM85 | %s | %s %s | ticket=%I64u preco=%s pts=%.0f R$=%.2f | %s | rc=%u %s",
               ev, win, side, ticket, DoubleToString(price, _Digits), pts, money, reason, rc, detail);
   CsvWrite(StringFormat("%s;%s;%s;%s;%s;%I64u;%s;%s;%s;%.0f;%.2f;%.2f;%s;%u;%s;%s;%s;%s",
                         MM_CSV_SCHEMA, TimeToString(NowSched(), TIME_DATE | TIME_SECONDS), ev, win, side, ticket,
                         DoubleToString(price, _Digits), DoubleToString(bid, _Digits), DoubleToString(ask, _Digits),
                         pts, money, g_realized, reason, rc, detail, mfe, mae, secs));
  }

//====================================================================
// JANELAS
//====================================================================
// indice da janela ativa no minuto "mod" (-1 = nenhuma). Janelas encostadas (09:45 e 10:00)
// viram janelas distintas; vale a de inicio mais recente.
int ActiveWindow(const int mod)
  {
   int best = -1;
   for(int i = 0; i < g_nwin; i++)
      if(mod >= g_win[i] && mod < g_win[i] + InpWindowMinutes)
         if(best < 0 || g_win[i] > g_win[best]) best = i;
   return best;
  }
string WinStr(const int w) { return w < 0 ? "" : ModStr(g_win[w]); }
string WinKey(const int w) { return IntegerToString(g_dayKey) + "_W" + StringSubstr(ModStr(g_win[w]), 0, 2) + StringSubstr(ModStr(g_win[w]), 3, 2); }

//====================================================================
// POSICOES
//====================================================================
bool IsMine() { return PositionGetString(POSITION_SYMBOL) == _Symbol && PositionGetInteger(POSITION_MAGIC) == InpMagic; }

void CountMine(int &tot, int &buys, int &sells)
  {
   tot = 0; buys = 0; sells = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong tk = PositionGetTicket(i);
      if(tk == 0 || !IsMine()) continue;
      tot++;
      if(PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY) buys++; else sells++;
     }
  }
int CountAll() { int t, b, s; CountMine(t, b, s); return t; }

bool ForeignOnSymbol()
  {
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong tk = PositionGetTicket(i);
      if(tk == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) == _Symbol && PositionGetInteger(POSITION_MAGIC) != InpMagic) return true;
     }
   return false;
  }

bool PositionIdExists(const long id)
  {
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong tk = PositionGetTicket(i);
      if(tk == 0) continue;
      if(PositionGetInteger(POSITION_IDENTIFIER) == id) return true;
     }
   return false;
  }

double CurPts(const bool buy, const double open)
  {
   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID), ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   if(bid <= 0 || ask <= 0 || g_point <= 0) return 0;
   return buy ? (bid - open) / g_point : (open - ask) / g_point;
  }

// janela do comentario "MM85 0915 C"
string WinFromComment(const string cmt)
  {
   int p = StringFind(cmt, " ");
   if(p < 0 || StringLen(cmt) < p + 5) return "";
   string hh = StringSubstr(cmt, p + 1, 4);
   return StringSubstr(hh, 0, 2) + ":" + StringSubstr(hh, 2, 2);
  }

//====================================================================
// RESULTADO DO DIA
//====================================================================
datetime DayStartServer()
  {
   datetime s = NowSched();
   MqlDateTime d; TimeToStruct(s, d);
   return s - (d.hour * 3600 + d.min * 60 + d.sec) - InpClockOffsetMin * 60;
  }

double RealizedToday()
  {
   if(!g_dirty && TimeCurrent() - g_realAt < 10) return g_realized;
   double sum = 0;
   if(HistorySelect(DayStartServer(), TimeCurrent() + 86400))
     {
      int n = HistoryDealsTotal();
      for(int i = 0; i < n; i++)
        {
         ulong d = HistoryDealGetTicket(i);
         if(d == 0) continue;
         if(HistoryDealGetString(d, DEAL_SYMBOL) != _Symbol) continue;
         if(HistoryDealGetInteger(d, DEAL_MAGIC) != InpMagic) continue;
         long et = HistoryDealGetInteger(d, DEAL_ENTRY);
         if(et != DEAL_ENTRY_IN && et != DEAL_ENTRY_OUT && et != DEAL_ENTRY_INOUT && et != DEAL_ENTRY_OUT_BY) continue;
         sum += HistoryDealGetDouble(d, DEAL_PROFIT) + HistoryDealGetDouble(d, DEAL_COMMISSION) + HistoryDealGetDouble(d, DEAL_SWAP);
         sum -= InpExtraCostPerSide * HistoryDealGetDouble(d, DEAL_VOLUME);
        }
     }
   g_realized = sum; g_realAt = TimeCurrent(); g_dirty = false;
   return sum;
  }

double FloatingNow()
  {
   double sum = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong tk = PositionGetTicket(i);
      if(tk == 0 || !IsMine()) continue;
      bool buy = PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY;
      double vol = PositionGetDouble(POSITION_VOLUME);
      sum += MoneyOfPts(CurPts(buy, PositionGetDouble(POSITION_PRICE_OPEN)), vol) - InpExtraCostPerSide * vol;
     }
   return sum;
  }

int DayBlock() { return (int)GGet(IntegerToString(g_dayKey) + "_BLK", 0); }

//====================================================================
// FECHAMENTO
//====================================================================
int CtFind(const ulong tk) { for(int i = 0; i < ArraySize(g_ct); i++) if(g_ct[i].ticket == tk) return i; return -1; }

void ClosePos(const ulong ticket, const string reason, const double pts, const double money)
  {
   int k = CtFind(ticket);
   datetime now = TimeCurrent();
   if(k >= 0 && now - g_ct[k].last < MathMax(1, InpCloseRetrySec)) return;
   // ordem ainda pendente (execucao em bolsa): nao reenvia
   for(int o = OrdersTotal() - 1; o >= 0; o--)
     {
      ulong ot = OrderGetTicket(o);
      if(ot == 0) continue;
      if(OrderGetString(ORDER_SYMBOL) == _Symbol && OrderGetInteger(ORDER_MAGIC) == InpMagic) return;
     }
   if(k < 0) { k = ArraySize(g_ct); ArrayResize(g_ct, k + 1); g_ct[k].ticket = ticket; }
   g_ct[k].last = now; g_ct[k].why = reason;
   if(!PositionSelectByTicket(ticket)) return;
   string cmt = PositionGetString(POSITION_COMMENT);
   string side = PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY ? "COMPRA" : "VENDA";
   bool ok = g_trade.PositionClose(ticket, InpDeviationPts);
   uint rc = g_trade.ResultRetcode();
   bool sent = ok && (rc == TRADE_RETCODE_DONE || rc == TRADE_RETCODE_DONE_PARTIAL || rc == TRADE_RETCODE_PLACED);
   Ev(sent ? "EXIT_SENT" : "EXIT_REJECTED", WinFromComment(cmt), side, ticket, g_trade.ResultPrice(), pts, money, reason, rc,
      sent ? "" : g_trade.ResultRetcodeDescription());
  }

void CloseAll(const string reason)
  {
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong tk = PositionGetTicket(i);
      if(tk == 0 || !IsMine()) continue;
      bool buy = PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY;
      double pts = CurPts(buy, PositionGetDouble(POSITION_PRICE_OPEN));
      ClosePos(tk, reason, pts, MoneyOfPts(pts, PositionGetDouble(POSITION_VOLUME)));
     }
  }

void ComputeCloseMod()
  {
   g_closeMod = g_closeCfg;
   if(!InpUseSessionEnd) return;
   MqlDateTime d; TimeToStruct(TimeTradeServer() > 0 ? TimeTradeServer() : TimeCurrent(), d);
   datetime from = 0, to = 0;
   int lastEnd = -1;
   for(uint s = 0; s < 10; s++)
     {
      if(!SymbolInfoSessionTrade(_Symbol, (ENUM_DAY_OF_WEEK)d.day_of_week, s, from, to)) break;
      int endMin = (int)(to / 60);
      if(endMin == 0) endMin = 24 * 60;
      if(endMin > lastEnd) lastEnd = endMin;
     }
   if(lastEnd <= 0) return;
   int e = lastEnd + InpClockOffsetMin - MathMax(0, InpSessionEndBeforeMin);
   if(e < g_closeMod && e > 9 * 60) g_closeMod = e;
  }

//====================================================================
// SAIDAS
//====================================================================
//====================================================================
// RECOVERY POR CESTA (martingale) - combinado com a escada de contratos
//====================================================================
// Cesta = posicao original + entradas de recovery do mesmo lado. Filhos levam no comentario
// "<prefixo> <HHMM> <C|V> R<nivel> <id_do_pai>". Estado persistente (GlobalVariable) por cesta:
//   G<pai>_LV nivel   G<pai>_LP preco da ultima entrada   G<pai>_VS volume enviado
//   G<pai>_PK pico (pts sobre o preco medio)   G<pai>_MN minimo   G<pai>_LC ultima cotacao   G<pai>_CAP aviso de teto
// A escada de contratos NAO muda com saidas de cestas em recovery.
struct SGrp
  {
   long     key;
   bool     buy;
   double   vol;
   double   sumPV;
   double   worst;
   int      n;
   datetime first;
   string   hh;
  };

datetime g_lastAddTry = 0;

long ParentFromComment(const string cmt)
  {
   string p[];
   int n = StringSplit(cmt, ' ', p);
   if(n >= 5 && StringLen(p[3]) >= 2 && StringSubstr(p[3], 0, 1) == "R") return (long)StringToInteger(p[4]);
   return 0;
  }

string HhmmOfComment(const string cmt)
  {
   string p[];
   int n = StringSplit(cmt, ' ', p);
   return n >= 2 ? p[1] : "";
  }

long GroupKeyOf(const string cmt, const long pid)
  {
   long par = ParentFromComment(cmt);
   return par > 0 ? par : pid;
  }

string GKy(const long key) { return "G" + IntegerToString(key); }
int    GroupLevel(const long key) { return (int)GGet(GKy(key) + "_LV", 0); }

// posicao pertence a uma cesta com recovery (filho, ou pai que ja recebeu recovery)?
bool InGroup(const long pid, const string cmt)
  {
   if(!InpUseRecovery) return false;
   if(ParentFromComment(cmt) > 0) return true;
   return GroupLevel(pid) > 0;
  }

int CollectGroups(SGrp &g[])
  {
   ArrayResize(g, 0);
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong tk = PositionGetTicket(i);
      if(tk == 0 || !IsMine()) continue;
      long   pid  = PositionGetInteger(POSITION_IDENTIFIER);
      string cmt  = PositionGetString(POSITION_COMMENT);
      if(!InGroup(pid, cmt)) continue;
      long   key  = GroupKeyOf(cmt, pid);
      bool   buy  = PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY;
      double open = PositionGetDouble(POSITION_PRICE_OPEN);
      double vol  = PositionGetDouble(POSITION_VOLUME);
      datetime ot = (datetime)PositionGetInteger(POSITION_TIME);
      int k = -1;
      for(int j = 0; j < ArraySize(g); j++) if(g[j].key == key) { k = j; break; }
      if(k < 0)
        {
         k = ArraySize(g); ArrayResize(g, k + 1);
         g[k].key = key; g[k].buy = buy; g[k].vol = 0; g[k].sumPV = 0; g[k].n = 0; g[k].worst = open;
         g[k].first = ot; g[k].hh = HhmmOfComment(cmt);
        }
      g[k].vol += vol; g[k].sumPV += open * vol; g[k].n++;
      if(buy ? open < g[k].worst : open > g[k].worst) g[k].worst = open;
      if(ot < g[k].first) g[k].first = ot;
     }
   return ArraySize(g);
  }

bool GroupHasPositions(const long key)
  {
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong tk = PositionGetTicket(i);
      if(tk == 0 || !IsMine()) continue;
      if(GroupKeyOf(PositionGetString(POSITION_COMMENT), PositionGetInteger(POSITION_IDENTIFIER)) == key) return true;
     }
   return false;
  }

void GroupClearState(const long key)
  {
   string sx[] = {"_LV", "_LP", "_VS", "_PK", "_MN", "_LC", "_CAP"};
   for(int j = 0; j < ArraySize(sx); j++) GDel(GKy(key) + sx[j]);
  }

void CloseGroup(const SGrp &gr, const string reason, const double pts, const double money)
  {
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong tk = PositionGetTicket(i);
      if(tk == 0 || !IsMine()) continue;
      if(GroupKeyOf(PositionGetString(POSITION_COMMENT), PositionGetInteger(POSITION_IDENTIFIER)) != gr.key) continue;
      ClosePos(tk, reason, pts, money);
     }
  }

double RecNormVol(double v)
  {
   double st = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
   double mn = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
   double mx = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
   if(st > 0) v = MathFloor(v / st + 1e-9) * st;
   return MathMax(mn, MathMin(mx, v));
  }

// volume da entrada de recovery numero k (1..max): base x multiplicador^k
double RecVolume(const int k) { return RecNormVol(InpRecBaseContracts * MathPow(InpRecMultiplier, k)); }

int CountRecBaskets()
  {
   SGrp g[];
   int n = CollectGroups(g), c = 0;
   for(int i = 0; i < n; i++) if(GroupLevel(g[i].key) > 0 || g[i].n > 1) c++;
   return c;
  }

// entrada de recovery na cesta "key" (mesmo lado). vol = volume atual da cesta; refPx = preco da ultima entrada
void TryRecovery(const long key, const bool buy, const double vol, const double openPx, const string hh)
  {
   if(!InpUseRecovery || g_netting) return;
   string gk = GKy(key);
   int lv = GroupLevel(key);
   if(lv >= InpRecMaxLevels) return;
   int mod = ModOf(NowSched());
   if(mod >= g_endMod || mod >= g_closeMod - MathMax(0, InpRecStopBeforeCloseMin)) return;
   if(DayBlock() != 0) return;

   double lp  = GGet(gk + "_LP", openPx);
   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID), ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   if(bid <= 0 || ask <= 0) return;
   double adv = buy ? (bid - lp) / g_point : (lp - ask) / g_point;   // negativo = contra
   if(adv > -InpRecStepPts) return;

   double vs = GGet(gk + "_VS", vol);
   if(vol + 1e-9 < vs) return;                                        // entrada anterior ainda nao virou posicao
   if(lv == 0 && CountRecBaskets() >= InpRecMaxBaskets) return;       // so N cestas em recovery ao mesmo tempo

   double add = RecVolume(lv + 1);
   if(vol + add > InpRecMaxTotalContracts + 1e-9)
     {
      if(GGet(gk + "_CAP", 0) == 0)
        {
         GSet(gk + "_CAP", 1);
         Ev("RECOVERY_CAP", hh, buy ? "COMPRA" : "VENDA", (ulong)key, 0, adv, 0, "TETO_DA_CESTA", 0,
            StringFormat("aberto %.0f + %.0f > teto %.0f", vol, add, InpRecMaxTotalContracts));
        }
      return;
     }
   if(OpenContracts() + add > InpMaxOpenContracts + 1e-9) return;
   double px = buy ? ask : bid;
   string mwhy = "";
   if(!LotFitsMargin(add, buy, px, mwhy))
     {
      if(GGet(gk + "_CAP", 0) == 0)
        {
         GSet(gk + "_CAP", 1);
         Ev("RECOVERY_CAP", hh, buy ? "COMPRA" : "VENDA", (ulong)key, 0, adv, 0, "SEM_MARGEM", 0, mwhy);
        }
      return;
     }
   if(TransientBlock() != "") return;
   if(TimeCurrent() - g_lastAddTry < 2) return;
   g_lastAddTry = TimeCurrent();

   string cmt = InpComment + " " + hh + " " + (buy ? "C" : "V") + " R" + IntegerToString(lv + 1) + " " + IntegerToString(key);
   GSet(gk + "_LV", lv + 1);            // gravado ANTES do envio: reinicio nunca duplica o nivel
   GSet(gk + "_VS", vs + add);
   Ev("RECOVERY_REQUESTED", hh, buy ? "COMPRA" : "VENDA", (ulong)key, px, adv, 0, StringFormat("NIVEL_%d", lv + 1), 0,
      StringFormat("vol=%.0f total=%.0f ultima=%s", add, vol + add, DoubleToString(lp, _Digits)));
   bool ok = buy ? g_trade.Buy(add, _Symbol, px, 0, 0, cmt) : g_trade.Sell(add, _Symbol, px, 0, 0, cmt);
   uint rc = g_trade.ResultRetcode();
   if(ok && RcOk(rc))
     {
      GSet(gk + "_LP", px);
      GDel(gk + "_PK");                 // a saida passa a contar do novo preco medio
      g_dirty = true;
      Ev("RECOVERY_OK", hh, buy ? "COMPRA" : "VENDA", g_trade.ResultOrder(), g_trade.ResultPrice(), adv, 0, StringFormat("NIVEL_%d", lv + 1), rc, cmt);
      return;
     }
   if(rc == TRADE_RETCODE_TIMEOUT || rc == TRADE_RETCODE_ERROR || (ok && rc == 0))
     {
      GSet(gk + "_LP", px);
      Ev("RECOVERY_AMBIGUOUS", hh, buy ? "COMPRA" : "VENDA", g_trade.ResultOrder(), 0, adv, 0, "SEM_REENVIO", rc, g_trade.ResultRetcodeDescription());
      return;
     }
   GSet(gk + "_LV", lv);                // nada executado: desfaz a reserva do nivel
   GSet(gk + "_VS", vs);
   Ev("RECOVERY_REJECTED", hh, buy ? "COMPRA" : "VENDA", 0, 0, adv, 0, "NAO_EXECUTADA", rc, g_trade.ResultRetcodeDescription());
  }

// saidas das cestas com recovery: stop/TP pela cesta (preco medio) e recuo colado a partir do alvo da cesta
void ManageGroups()
  {
   int mod = ModOf(NowSched());
   if(mod >= g_closeMod) return;                                  // fechamento do pregao e feito em ManagePositions
   int blk = DayBlock();
   if(blk == 1 && InpDailyTargetCloseOpen) return;
   if(blk == 2 && InpDailyLossCloseOpen) return;
   SGrp g[];
   int ng = CollectGroups(g);
   for(int k = 0; k < ng; k++)
     {
      long   key = g[k].key;
      string gk  = GKy(key);
      double avg = g[k].sumPV / g[k].vol;
      double cur = CurPts(g[k].buy, avg);
      double mny = MoneyOfPts(cur, g[k].vol) - InpExtraCostPerSide * g[k].vol;
      int    lv  = GroupLevel(key);
      string side = g[k].buy ? "COMPRA" : "VENDA";

      if(DayKeyOf(g[k].first + InpClockOffsetMin * 60) < g_dayKey) { CloseGroup(g[k], "DIA_ANTERIOR", cur, mny); continue; }

      double q = g[k].buy ? SymbolInfoDouble(_Symbol, SYMBOL_BID) : SymbolInfoDouble(_Symbol, SYMBOL_ASK);
      double lastQ = GGet(gk + "_LC", q);
      GSet(gk + "_LC", q);
      if(InpUseJumpFilter && MathAbs(q - lastQ) / g_point > InpMaxJumpPts)
        {
         Ev("QUOTE_IGNORED", g[k].hh, side, (ulong)key, q, cur, mny, "SALTO_ANORMAL", 0,
            StringFormat("de %s para %s", DoubleToString(lastQ, _Digits), DoubleToString(q, _Digits)));
         continue;
        }

      double peak = GGet(gk + "_PK", -1e9);
      if(cur > peak) { peak = cur; GSet(gk + "_PK", peak); }
      double low = GGet(gk + "_MN", 1e9);
      if(cur < low) { low = cur; GSet(gk + "_MN", low); }

      if(InpUseStopLoss && InpSLUsePoints && cur <= -InpSLPoints) { CloseGroup(g[k], "SL_PONTOS_CESTA", cur, mny); continue; }
      if(InpUseStopLoss && InpSLUseMoney && mny <= -InpSLMoney)    { CloseGroup(g[k], "SL_DINHEIRO_CESTA", cur, mny); continue; }
      if(InpUseTPMoney && mny >= InpTPMoney)                       { CloseGroup(g[k], "TP_DINHEIRO_CESTA", cur, mny); continue; }

      int tg = MathMax(InpRecTargetPts, InpTargetPts);
      bool closing = false;
      if(!InpUseTrailing)
        {
         if(cur >= tg) { CloseGroup(g[k], "ALVO_RECOVERY", cur, mny); closing = true; }
        }
      else if(peak >= tg + InpArmPts)
        {
         double floorPts = MathMax((double)tg, peak - InpTrailPts);
         if(cur <= floorPts + InpExitBufferPts)
           {
            CloseGroup(g[k], StringFormat("RECUO_RECOVERY pico=%.0f piso=%.0f nivel=%d", peak, floorPts, lv), cur, mny);
            closing = true;
           }
        }
      if(!closing) TryRecovery(key, g[k].buy, g[k].vol, g[k].worst, g[k].hh);
     }
  }

void ManagePositions()
  {
   int mod = ModOf(NowSched());
   if(mod >= g_closeMod)
     {
      if(CountAll() > 0) CloseAll("FECHAMENTO_PREGAO " + ModStr(g_closeMod));
      return;
     }

   double real = RealizedToday(), flt = FloatingNow();
   int blk = DayBlock();
   if(blk == 0)
     {
      bool metaReal = real >= InpDailyTargetMoney;
      bool metaFlt  = InpDailyTargetFloating && real + flt >= InpDailyTargetMoney;
      double totMeta = metaReal ? real : real + flt;
      if(InpUseDailyTarget && (metaReal || metaFlt))
        {
         GSet(IntegerToString(g_dayKey) + "_BLK", 1); blk = 1;
         Ev("DAILY_TARGET_HIT", "", "", 0, 0, 0, totMeta, "META_DIARIA", 0,
            StringFormat("realizado=%.2f flutuante=%.2f | por %s | novas entradas bloqueadas%s", real, flt,
                         metaReal ? "REALIZADO" : "REALIZADO+FLUTUANTE",
                         InpDailyTargetCloseOpen ? ", abertas serao fechadas" : ", abertas seguem ate o alvo/17:30"));
        }
      else if(InpUseDailyLoss && real + flt <= -InpDailyLossMoney)
        {
         GSet(IntegerToString(g_dayKey) + "_BLK", 2); blk = 2;
         Ev("DAILY_LOSS_HIT", "", "", 0, 0, 0, real + flt, "PERDA_DIARIA", 0, StringFormat("realizado=%.2f flutuante=%.2f", real, flt));
        }
     }
   if(blk == 1 && InpDailyTargetCloseOpen && CountAll() > 0) { CloseAll("META_DIARIA"); return; }
   if(blk == 2 && InpDailyLossCloseOpen && CountAll() > 0)   { CloseAll("PERDA_DIARIA"); return; }

   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong tk = PositionGetTicket(i);
      if(tk == 0 || !IsMine()) continue;
      long   id   = PositionGetInteger(POSITION_IDENTIFIER);
      if(InGroup(id, PositionGetString(POSITION_COMMENT))) continue;   // cestas com recovery: ManageGroups
      bool   buy  = PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY;
      double open = PositionGetDouble(POSITION_PRICE_OPEN);
      double vol  = PositionGetDouble(POSITION_VOLUME);
      datetime ot = (datetime)PositionGetInteger(POSITION_TIME) + InpClockOffsetMin * 60;
      double cur  = CurPts(buy, open);
      double mny  = MoneyOfPts(cur, vol);
      string sid  = "P" + IntegerToString(id);

      if(DayKeyOf(ot) < g_dayKey) { ClosePos(tk, "DIA_ANTERIOR", cur, mny); continue; }

      double lastCur = GGet(sid + "_LC", cur);
      GSet(sid + "_LC", cur);
      if(InpUseJumpFilter && MathAbs(cur - lastCur) > InpMaxJumpPts)
        {
         Ev("QUOTE_IGNORED", WinFromComment(PositionGetString(POSITION_COMMENT)), buy ? "COMPRA" : "VENDA", tk, 0, cur, mny,
            "SALTO_ANORMAL", 0, StringFormat("de %+.0f para %+.0f pts", lastCur, cur));
         continue;
        }

      double peak = GGet(sid + "_PK", -1e9);
      if(cur > peak) { peak = cur; GSet(sid + "_PK", peak); }
      double low = GGet(sid + "_MN", 1e9);
      if(cur < low) { low = cur; GSet(sid + "_MN", low); }

      if(InpUseStopLoss && InpSLUsePoints)
        {
         double slEff = InpSLPoints; int stg = 0;
         if(InpSLTimeTighten)
           {
            long openSec = (long)(TimeCurrent() - (datetime)PositionGetInteger(POSITION_TIME));
            if(openSec >= (long)InpSLStage1Min * 60 && InpSLStage1Pts < slEff) { slEff = InpSLStage1Pts; stg = 1; }
            if(openSec >= (long)InpSLStage2Min * 60 && InpSLStage2Pts < slEff) { slEff = InpSLStage2Pts; stg = 2; }
           }
         if(cur <= -slEff) { ClosePos(tk, stg == 0 ? "SL_PONTOS" : StringFormat("SL_TEMPO_%d", stg), cur, mny); continue; }
        }
      if(InpUseStopLoss && InpSLUseMoney && mny <= -InpSLMoney)    { ClosePos(tk, "SL_DINHEIRO", cur, mny); continue; }
      if(InpUseTPMoney && mny >= InpTPMoney)                       { ClosePos(tk, "TP_DINHEIRO", cur, mny); continue; }

      if(InpUseRecovery) TryRecovery(id, buy, vol, open, HhmmOfComment(PositionGetString(POSITION_COMMENT)));
      if(!InpUseTrailing)
        {
         if(cur >= InpTargetPts) ClosePos(tk, "ALVO", cur, mny);
         continue;
        }
      if(peak >= InpTargetPts + InpArmPts)
        {
         double floorPts = MathMax((double)InpTargetPts, peak - InpTrailPts);
         if(cur <= floorPts + InpExitBufferPts)
            ClosePos(tk, StringFormat("RECUO_COLADO pico=%.0f piso=%.0f", peak, floorPts), cur, mny);
        }
     }
  }

//====================================================================
// MICRO MOMENTO
//====================================================================
void PushTick(const long ms, const double mid)
  {
   if(g_count > 0 && ms == g_tMs[g_head] && mid == g_tMid[g_head]) return;
   g_head = (g_head + 1) % MM_BUF;
   g_tMs[g_head] = ms; g_tMid[g_head] = mid;
   if(g_count < MM_BUF) g_count++;
  }

// deslocamento (pts) entre o tick atual e o primeiro tick dentro de "winMs"; n = ticks na janela
// devolve false se o buffer nao cobre a janela inteira
bool MoveOver(const int winMs, double &movePts, int &n)
  {
   movePts = 0; n = 0;
   if(g_count < 2) return false;
   long now = g_tMs[g_head];
   long lim = now - winMs;
   int idx = g_head, ref = -1;
   for(int k = 0; k < g_count; k++)
     {
      if(g_tMs[idx] < lim) { ref = idx; break; }   // primeiro tick ANTES da janela = referencia
      n++;
      idx = (idx - 1 + MM_BUF) % MM_BUF;
     }
   if(ref < 0) return false;
   movePts = (g_tMid[g_head] - g_tMid[ref]) / g_point;
   return true;
  }

// +1 compra, -1 venda, 0 sem sinal; desc = detalhe para log
int Signal(string &desc)
  {
   double mv = 0, mc = 0; int n = 0, nc = 0;
   if(!MoveOver(InpMomWindowMs, mv, n)) { desc = "buffer curto"; return 0; }
   if(!MoveOver(InpMomConfirmMs, mc, nc)) { desc = "buffer curto"; return 0; }
   desc = StringFormat("mov %+.0f pts/%dms %d ticks | final %+.0f pts/%dms", mv, InpMomWindowMs, n, mc, InpMomConfirmMs);
   if(n < InpMomMinTicks) return 0;
   if(mv >= InpMomMinPts && mc >= InpMomConfirmPts) return 1;
   if(mv <= -InpMomMinPts && mc <= -InpMomConfirmPts) return -1;
   return 0;
  }

//====================================================================
// ENTRADAS
//====================================================================
string TransientBlock()
  {
   if(!TerminalInfoInteger(TERMINAL_CONNECTED))     return "TERMINAL_DESCONECTADO";
   if(!TerminalInfoInteger(TERMINAL_TRADE_ALLOWED)) return "ALGO_TRADING_DESLIGADO";
   if(!MQLInfoInteger(MQL_TRADE_ALLOWED))           return "EA_SEM_PERMISSAO";
   if(!AccountInfoInteger(ACCOUNT_TRADE_ALLOWED))   return "CONTA_SEM_NEGOCIACAO";
   long tm = SymbolInfoInteger(_Symbol, SYMBOL_TRADE_MODE);
   if(tm != SYMBOL_TRADE_MODE_FULL)                 return "SIMBOLO_SEM_NEGOCIACAO_LIVRE";
   MqlTick tk;
   if(!SymbolInfoTick(_Symbol, tk))                 return "SEM_COTACAO";
   if(tk.bid <= 0 || tk.ask <= 0 || tk.ask <= tk.bid) return "COTACAO_INVALIDA";
   datetime srv = TimeTradeServer() > 0 ? TimeTradeServer() : TimeCurrent();
   if(srv - tk.time > InpMaxQuoteAgeSec)            return "COTACAO_ANTIGA";
   if(InpUseMaxSpread && (tk.ask - tk.bid) / g_point > InpMaxSpreadPts) return "SPREAD_ALTO";
   return "";
  }

bool RcOk(const uint rc) { return rc == TRADE_RETCODE_DONE || rc == TRADE_RETCODE_DONE_PARTIAL || rc == TRADE_RETCODE_PLACED; }

void Block(const string why)
  {
   if(InpLogSignals && why != g_lastBlock) Ev("SIGNAL_BLOCKED", "", "", 0, 0, 0, 0, why, 0, g_lastSignal);
   g_lastBlock = why;
  }

void TryEntry(const long nowMs)
  {
   datetime now = NowSched();
   int mod = ModOf(now);
   int w = ActiveWindow(mod);
   if(w < 0) return;
   if(mod >= g_endMod || mod >= g_closeMod) return;
   if(DayBlock() != 0) { Block("DIA_BLOQUEADO"); return; }

   string desc = "";
   int dir = Signal(desc);
   g_lastSignal = desc;
   if(dir == 0) return;
   if(dir > 0 && InpSides == MM_SO_VENDA)  { Block("LADO_COMPRA_DESLIGADO"); return; }
   if(dir < 0 && InpSides == MM_SO_COMPRA) { Block("LADO_VENDA_DESLIGADO"); return; }
   if(nowMs - g_lastEntryMs < InpCooldownMs) return;

   int tot, buys, sells; CountMine(tot, buys, sells);
   if(InpOneAtATime && tot > 0) { Block("UMA_POR_VEZ"); return; }
   if(tot >= InpMaxOpen) { Block("MAX_POSICOES"); return; }
   if(dir > 0 && buys >= InpMaxPerSide) { Block("MAX_COMPRAS"); return; }
   if(dir < 0 && sells >= InpMaxPerSide) { Block("MAX_VENDAS"); return; }
   if(g_netting && tot > 0) { Block("NETTING_POSICAO_ABERTA"); return; }
   if(g_netting && ForeignOnSymbol()) { Block("NETTING_POSICAO_DE_OUTRO"); return; }
   for(int o = OrdersTotal() - 1; o >= 0; o--)
     {
      ulong ot = OrderGetTicket(o);
      if(ot != 0 && OrderGetString(ORDER_SYMBOL) == _Symbol && OrderGetInteger(ORDER_MAGIC) == InpMagic) { Block("ORDEM_PENDENTE"); return; }
     }
   string wk = WinKey(w);
   int nIn = (int)GGet(wk + "_N", 0);
   if(nIn >= InpMaxEntriesWindow) { Block("MAX_ENTRADAS_JANELA"); return; }
   string tb = TransientBlock();
   if(tb != "") { Block(tb); return; }

   bool   buy = dir > 0;
   double px  = buy ? SymbolInfoDouble(_Symbol, SYMBOL_ASK) : SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double lot = LotForEntry();

   // margem: se o nivel da escada nao cabe na margem livre, volta a base (ou usa o maximo que cabe)
   string mwhy = "";
   if(!LotFitsMargin(lot, buy, px, mwhy))
     {
      double fb = NormVol(InpContracts);
      if(InpLevMarginMode == MM_MARGEM_MAXIMO)
         while(fb + InpLevStep <= lot - 1e-9 && LotFitsMargin(fb + InpLevStep, buy, px, mwhy)) fb += InpLevStep;
      if(!LotFitsMargin(fb, buy, px, mwhy)) { Block("SEM_MARGEM_NEM_PARA_BASE " + mwhy); return; }
      Ev("MARGIN_FALLBACK", WinStr(w), buy ? "COMPRA" : "VENDA", 0, px, 0, 0,
         InpLevMarginMode == MM_MARGEM_MAXIMO ? "USA_O_QUE_CABE" : "VOLTA_A_BASE", 0,
         StringFormat("%.0f ctr nao cabem -> %.0f ctr | %s", lot, fb, mwhy));
      if(InpLevMode == MM_LEV_GANHO || InpLevMode == MM_LEV_ENTRADA)
         LevSet(fb, "MARGEM_INSUFICIENTE");
      lot = fb;
     }

   double openCtr = OpenContracts();
   if(openCtr + lot > InpMaxOpenContracts + 1e-9) { Block(StringFormat("TETO_CONTRATOS_ABERTOS %.0f+%.0f>%.0f", openCtr, lot, InpMaxOpenContracts)); return; }
   string hh  = WinStr(w);
   string cmt = InpComment + " " + StringSubstr(hh, 0, 2) + StringSubstr(hh, 3, 2) + " " + (buy ? "C" : "V");
   g_lastEntryMs = nowMs;
   GSet(wk + "_N", nIn + 1);   // conta antes do envio: reinicio nao ultrapassa o limite
   bool ok = buy ? g_trade.Buy(lot, _Symbol, px, 0, 0, cmt) : g_trade.Sell(lot, _Symbol, px, 0, 0, cmt);
   uint rc = g_trade.ResultRetcode();
   if(ok && RcOk(rc))
     {
      g_dirty = true;
      Ev("ORDER_OK", hh, buy ? "COMPRA" : "VENDA", g_trade.ResultOrder(), g_trade.ResultPrice(), 0, 0,
         StringFormat("ENTRADA_%d %.0f ctr", nIn + 1, lot), rc, desc);
      if(InpLevMode == MM_LEV_ENTRADA)
        {
         double nx = lot + InpLevStep;
         LevSet(nx > InpLevMaxContracts + 1e-9 ? InpContracts : nx, "ESCADA_ENTRADA");
        }
     }
   else
     {
      Ev("ORDER_REJECTED", hh, buy ? "COMPRA" : "VENDA", g_trade.ResultOrder(), px, 0, 0, "REJEITADA", rc,
         g_trade.ResultRetcodeDescription() + " | " + desc);
      // corretora recusou por falta de margem: a escada volta a base para a proxima entrada
      if(rc == TRADE_RETCODE_NO_MONEY && (InpLevMode == MM_LEV_GANHO || InpLevMode == MM_LEV_ENTRADA))
         LevSet(InpContracts, "SEM_MARGEM_NA_CORRETORA");
     }
   g_lastBlock = "";
  }

//====================================================================
// DIA / LIMPEZA
//====================================================================
void CleanupGV(const bool all)
  {
   string today = IntegerToString(g_dayKey);
   for(int i = GlobalVariablesTotal() - 1; i >= 0; i--)
     {
      string nm = GlobalVariableName(i);
      if(StringFind(nm, g_pfx) != 0) continue;
      if(all) { GlobalVariableDel(nm); continue; }
      string rest = StringSubstr(nm, StringLen(g_pfx));
      if(StringSubstr(rest, 0, 1) == "G")
        {
         int us2 = StringFind(rest, "_");
         long gid = (long)StringToInteger(StringSubstr(rest, 1, us2 - 1));
         if(!GroupHasPositions(gid)) GlobalVariableDel(nm);
         continue;
        }
      if(StringSubstr(rest, 0, 1) == "P")
        {
         int us = StringFind(rest, "_");
         long id = (long)StringToInteger(StringSubstr(rest, 1, us - 1));
         if(!PositionIdExists(id)) GlobalVariableDel(nm);
         continue;
        }
      if(StringLen(rest) >= 8 && StringSubstr(rest, 0, 8) != today) GlobalVariableDel(nm);
     }
  }

//====================================================================
// ALAVANCAGEM
//====================================================================
double NormVol(double v)
  {
   double st = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
   double mn = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
   double mx = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
   if(st > 0) v = MathFloor(v / st + 1e-9) * st;
   v = MathMin(v, InpLevMaxContracts);
   return MathMax(mn, MathMin(mx, v));
  }

// nivel atual da escada (persistido: recarga nao zera)
double LevLevel() { return GGet("LEV", InpContracts); }
void   LevSet(const double v, const string why)
  {
   double old = LevLevel();
   double nv = NormVol(MathMax(InpContracts, v));
   GSet("LEV", nv);
   if(MathAbs(nv - old) > 1e-9) Ev("LEVERAGE", "", "", 0, 0, 0, 0, why, 0, StringFormat("%.0f -> %.0f contratos", old, nv));
  }

double LotForEntry()
  {
   if(InpLevMode == MM_LEV_FIXO) return NormVol(InpContracts);
   if(InpLevMode == MM_LEV_SALDO)
     {
      double bal = AccountInfoDouble(ACCOUNT_BALANCE);
      return NormVol(MathMax(InpContracts, MathFloor(bal / InpLevBalancePerCtr)));
     }
   return NormVol(LevLevel());
  }

// margem exigida por "lot" contratos (R$). -1 = nao foi possivel calcular
double MarginNeeded(const double lot, const bool buy, const double px, string &src)
  {
   if(InpLevUseManualMargin) { src = "margem manual"; return lot * InpLevManualMarginPerCtr; }
   double m = 0;
   if(OrderCalcMargin(buy ? ORDER_TYPE_BUY : ORDER_TYPE_SELL, _Symbol, lot, px, m) && m > 0) { src = "corretora"; return m; }
   src = "corretora nao informou a margem";
   return -1;
  }

// true se "lot" cabe na margem livre (com a folga de seguranca). Margem desconhecida = deixa
// passar; a recusa da corretora (NO_MONEY) volta a escada a base depois.
bool LotFitsMargin(const double lot, const bool buy, const double px, string &why)
  {
   if(!InpLevCheckMargin) return true;
   string src = "";
   double need = MarginNeeded(lot, buy, px, src);
   double free = AccountInfoDouble(ACCOUNT_MARGIN_FREE) * InpLevMarginUsePct / 100.0;
   why = StringFormat("%.0f ctr precisa R$ %.2f (%s) | livre usavel R$ %.2f", lot, need, src, free);
   if(need < 0) return true;
   return need <= free;
  }

double OpenContracts()
  {
   double v = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong tk = PositionGetTicket(i);
      if(tk == 0 || !IsMine()) continue;
      v += PositionGetDouble(POSITION_VOLUME);
     }
   return v;
  }

void CheckDayRoll()
  {
   int dk = DayKeyOf(NowSched());
   if(dk == g_dayKey) return;
   int old = g_dayKey;
   g_dayKey = dk;
   ArrayResize(g_ct, 0);
   g_dirty = true;
   ComputeCloseMod();
   if(!g_tester) CleanupGV(false);
   if(old != 0 && InpLevResetOnDay && (InpLevMode == MM_LEV_GANHO || InpLevMode == MM_LEV_ENTRADA)) LevSet(InpContracts, "DIA_NOVO");
   Ev("DAY_ROLL", "", "", 0, 0, 0, 0, StringFormat("%d -> %d", old, dk), 0, "fechamento " + ModStr(g_closeMod));
  }

//====================================================================
// PAINEL
//====================================================================
void Panel()
  {
   if(!InpShowPanel || (g_tester && !MQLInfoInteger(MQL_VISUAL_MODE))) return;
   datetime now = NowSched();
   if(now == g_panelAt) return;
   g_panelAt = now;
   int mod = ModOf(now);
   int w = ActiveWindow(mod);
   double real = RealizedToday(), flt = FloatingNow();
   int tot, buys, sells; CountMine(tot, buys, sells);
   string estado;
   if(mod >= g_closeMod) estado = "PREGAO ENCERRADO (" + ModStr(g_closeMod) + ")";
   else if(DayBlock() == 1) estado = "META BATIDA";
   else if(DayBlock() == 2) estado = "PERDA DIARIA BATIDA";
   else if(w >= 0) estado = StringFormat("JANELA %s-%s ATIVA (%d/%d entradas)", WinStr(w), ModStr(g_win[w] + InpWindowMinutes),
                                         (int)GGet(WinKey(w) + "_N", 0), InpMaxEntriesWindow);
   else
     {
      int nxt = -1;
      for(int i = 0; i < g_nwin; i++) if(g_win[i] > mod && (nxt < 0 || g_win[i] < g_win[nxt])) nxt = i;
      estado = nxt >= 0 ? "fora de janela - proxima " + WinStr(nxt) : "fora de janela - sem mais janelas hoje";
     }
   string s = StringFormat("WIN_MicroMomento85 v%s | %s | %s | magic %I64d\n", MM_VERSION, _Symbol, g_netting ? "NETTING" : "HEDGING", InpMagic);
   s += StringFormat("Agenda %s | %s\n", TimeToString(now, TIME_SECONDS), estado);
   s += StringFormat("Dia: realizado R$ %.2f | flutuante R$ %.2f | total R$ %.2f\n", real, flt, real + flt);
   if(InpUseDailyTarget)
      s += StringFormat("Meta R$ %.2f pelo realizado: %s\n", InpDailyTargetMoney,
                        DayBlock() == 1 ? "BATIDA - sem novas entradas" : StringFormat("faltam R$ %.2f", InpDailyTargetMoney - real));
   s += StringFormat("Momento: %s\n", g_lastSignal);
   s += StringFormat("Ultimo bloqueio: %s\n", g_lastBlock == "" ? "-" : g_lastBlock);
   s += StringFormat("Alavancagem: %s | proxima entrada %.0f ctr (teto %.0f) | abertos %.0f/%.0f ctr\n",
                     EnumToString(InpLevMode), LotForEntry(), InpLevMaxContracts, OpenContracts(), InpMaxOpenContracts);
   s += StringFormat("Posicoes %d/%d (C %d / V %d) | alvo %d + recuo %d | stop %s | fecha %s\n",
                     tot, InpMaxOpen, buys, sells, InpTargetPts, InpTrailPts, InpUseStopLoss ? "LIGADO" : "DESLIGADO", ModStr(g_closeMod));
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong tk = PositionGetTicket(i);
      if(tk == 0 || !IsMine()) continue;
      long id = PositionGetInteger(POSITION_IDENTIFIER);
      bool buy = PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY;
      double cur = CurPts(buy, PositionGetDouble(POSITION_PRICE_OPEN));
      double pk = GGet("P" + IntegerToString(id) + "_PK", cur);
      string piso = pk >= InpTargetPts + InpArmPts ? StringFormat("PISO +%.0f", MathMax((double)InpTargetPts, pk - InpTrailPts)) : "aguardando alvo";
      s += StringFormat("#%I64u %s %+.0f pts R$ %.2f pico %+.0f %s\n", tk, PositionGetString(POSITION_COMMENT), cur,
                        MoneyOfPts(cur, PositionGetDouble(POSITION_VOLUME)), pk, piso);
     }
   if(InpUseRecovery)
     {
      SGrp g[];
      int ng = CollectGroups(g);
      s += StringFormat("Recovery: %d/%d cesta(s) ativa(s) | passo %d pts x%.1f | niveis %d | teto cesta %.0f ctr | alvo medio +%d\n",
                        ng, InpRecMaxBaskets, InpRecStepPts, InpRecMultiplier, InpRecMaxLevels, InpRecMaxTotalContracts, InpRecTargetPts);
      for(int k = 0; k < ng; k++)
        {
         double avg = g[k].sumPV / g[k].vol;
         double cur = CurPts(g[k].buy, avg);
         int lv = GroupLevel(g[k].key);
         double lp = GGet(GKy(g[k].key) + "_LP", g[k].worst);
         double nxt = g[k].buy ? lp - InpRecStepPts * g_point : lp + InpRecStepPts * g_point;
         string rc = lv >= InpRecMaxLevels ? "no maximo" : StringFormat("prox %s +%.0f ctr", DoubleToString(nxt, _Digits), RecVolume(lv + 1));
         s += StringFormat("  cesta %s %s %.0f ctr medio %s | %+.0f pts R$ %.2f | nivel %d/%d | %s\n", g[k].hh, g[k].buy ? "C" : "V", g[k].vol,
                           DoubleToString(avg, _Digits), cur, MoneyOfPts(cur, g[k].vol), lv, InpRecMaxLevels, rc);
        }
     }
   Comment(s);
  }

//====================================================================
// EVENTOS
//====================================================================
int OnInit()
  {
   g_tester = (bool)MQLInfoInteger(MQL_TESTER);
   string err = "";
   // janelas
   string parts[];
   int np = StringSplit(InpWindows, ',', parts);
   g_nwin = 0;
   for(int i = 0; i < np && err == ""; i++)
     {
      string p = parts[i]; StringTrimLeft(p); StringTrimRight(p);
      if(p == "") continue;
      int m = 0;
      if(!ParseHHMM(p, m)) { err = "janela invalida '" + p + "' (use HH:MM)"; break; }
      bool dup = false;
      for(int k = 0; k < g_nwin; k++) if(g_win[k] == m) dup = true;
      if(dup) continue;
      if(g_nwin >= MM_MAXWIN) { err = "janelas demais (max 20)"; break; }
      g_win[g_nwin++] = m;
     }
   if(err == "" && g_nwin == 0) err = "nenhuma janela";
   if(err == "" && (InpWindowMinutes < 1 || InpWindowMinutes > 120)) err = "InpWindowMinutes fora de 1-120";
   if(err == "" && !ParseHHMM(InpEntryEnd, g_endMod)) err = "InpEntryEnd invalido";
   if(err == "" && !ParseHHMM(InpCloseTime, g_closeCfg)) err = "InpCloseTime invalido";
   if(err == "" && InpMomWindowMs < 200) err = "InpMomWindowMs deve ser >= 200";
   if(err == "" && (InpMomConfirmMs < 50 || InpMomConfirmMs >= InpMomWindowMs)) err = "InpMomConfirmMs deve ficar entre 50 e InpMomWindowMs";
   if(err == "" && InpMomMinPts <= 0) err = "InpMomMinPts deve ser > 0";
   if(err == "" && InpTargetPts <= 0) err = "InpTargetPts deve ser > 0";
   if(err == "" && InpUseTrailing && (InpTrailPts <= InpExitBufferPts || InpArmPts <= InpExitBufferPts))
      err = "recuo e trava devem ser maiores que a folga de saida";
   if(err == "" && (InpMaxOpen < 1 || InpMaxPerSide < 1 || InpMaxEntriesWindow < 1)) err = "limites de posicoes/entradas devem ser >= 1";
   if(err == "" && InpUseStopLoss && !InpSLUsePoints && !InpSLUseMoney) err = "stop ligado sem pontos nem dinheiro";
   if(err == "" && InpUseStopLoss && InpSLUsePoints && InpSLPoints <= 0) err = "InpSLPoints deve ser > 0";
   if(err == "" && InpUseStopLoss && InpSLUseMoney && InpSLMoney <= 0) err = "InpSLMoney deve ser > 0";
   if(err == "" && InpSLTimeTighten && (InpSLStage1Pts <= 0 || InpSLStage2Pts <= 0 || InpSLStage1Min < 1 || InpSLStage2Min < InpSLStage1Min))
      err = "stop por tempo: degraus invalidos (minutos >= 1, degrau 2 depois do 1, pontos > 0)";
   if(err == "" && InpSLTimeTighten && !(InpUseStopLoss && InpSLUsePoints)) err = "stop por tempo exige stop ligado e stop por pontos";
   if(err == "" && InpUseDailyTarget && InpDailyTargetMoney <= 0) err = "meta diaria deve ser > 0";
   if(err == "" && InpUseDailyLoss && InpDailyLossMoney <= 0) err = "perda diaria deve ser > 0";

   g_point = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
   g_tickSize = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   g_tickValue = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE);
   if(err == "" && (g_point <= 0 || g_tickSize <= 0 || g_tickValue <= 0)) err = "propriedades do simbolo invalidas";
   double vmin = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN), vmax = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
   double vstep = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
   if(err == "" && (InpContracts < vmin || InpContracts > vmax)) err = StringFormat("contratos %.2f fora de [%.2f, %.2f]", InpContracts, vmin, vmax);
   if(err == "" && vstep > 0 && MathAbs(InpContracts / vstep - MathRound(InpContracts / vstep)) > 1e-8) err = "contratos fora do passo do simbolo";
   if(err == "" && InpUseTPMoney && InpTPMoney < MoneyOfPts(InpTargetPts, InpContracts)) err = "TP R$ menor que o alvo em pontos";
   if(err == "" && InpLevMaxContracts < InpContracts) err = "teto de contratos por entrada menor que a base";
   if(err == "" && InpLevStep <= 0) err = "passo da escada deve ser > 0";
   if(err == "" && (InpLevMarginUsePct <= 0 || InpLevMarginUsePct > 100)) err = "InpLevMarginUsePct deve ficar entre 1 e 100";
   if(err == "" && InpLevUseManualMargin && InpLevManualMarginPerCtr <= 0) err = "margem manual deve ser > 0";
   if(err == "" && InpLevMode == MM_LEV_SALDO && InpLevBalancePerCtr <= 0) err = "R$ por contrato deve ser > 0";
   if(err == "" && InpMaxOpenContracts < InpLevMaxContracts) err = "teto de contratos abertos menor que o teto por entrada";
   if(err == "" && InpUseRecovery)
     {
      if(InpRecStepPts < 10) err = "InpRecStepPts deve ser >= 10";
      else if(InpRecMultiplier < 1.0) err = "InpRecMultiplier deve ser >= 1";
      else if(InpRecMaxLevels < 1) err = "InpRecMaxLevels deve ser >= 1";
      else if(InpRecBaseContracts <= 0) err = "InpRecBaseContracts deve ser > 0";
      else if(InpRecMaxTotalContracts < InpLevMaxContracts) err = "teto de contratos da cesta menor que o teto por entrada";
      else if(InpRecMaxBaskets < 1) err = "InpRecMaxBaskets deve ser >= 1";
      else if(InpRecTargetPts < 1) err = "InpRecTargetPts deve ser >= 1";
      else if(InpUseJumpFilter && InpMaxJumpPts <= InpRecStepPts) err = "InpMaxJumpPts deve ser maior que InpRecStepPts";
     }
   if(err != "") { PrintFormat("MM85 | INIT_ERROR | %s", err); return INIT_PARAMETERS_INCORRECT; }

   if(StringFind(_Symbol, "WIN") < 0) PrintFormat("MM85 | INIT_WARN | %s nao parece WIN", _Symbol);
   g_netting = AccountInfoInteger(ACCOUNT_MARGIN_MODE) != ACCOUNT_MARGIN_MODE_RETAIL_HEDGING;
   if(g_netting) Print("MM85 | INIT_WARN | conta NETTING: uma posicao por vez (sinal oposto nao inverte)");
   if(g_netting && InpUseRecovery) Print("MM85 | INIT_WARN | conta NETTING: recovery DESLIGADO (as entradas se fundiriam na mesma posicao)");

   g_pfx = StringFormat("%s%I64d_%s_", g_tester ? "MM85RT_" : "MM85R_", InpMagic, _Symbol);
   if(g_tester) CleanupGV(true);
   g_trade.SetExpertMagicNumber((ulong)InpMagic);
   g_trade.SetDeviationInPoints((ulong)MathMax(0, InpDeviationPts));
   g_trade.SetTypeFillingBySymbol(_Symbol);
   g_trade.SetAsyncMode(false);
   g_trade.LogLevel(LOG_LEVEL_ERRORS);
   g_dayKey = 0;
   CheckDayRoll();

   string wl = "";
   for(int i = 0; i < g_nwin; i++) wl += (i ? "," : "") + ModStr(g_win[i]) + "-" + ModStr(g_win[i] + InpWindowMinutes);
   PrintFormat("MM85 | INIT v%s | %s | %s | point=%g tick=%g valor=%g R$/pt/ctr=%.2f", MM_VERSION, _Symbol,
               g_netting ? "NETTING" : "HEDGING", g_point, g_tickSize, g_tickValue, MoneyOfPts(1, 1));
   PrintFormat("MM85 | INIT_JANELAS | %s | entradas ate %s | fechamento %s (hoje %s)", wl, InpEntryEnd, InpCloseTime, ModStr(g_closeMod));
   PrintFormat("MM85 | INIT_SINAL | lados=%s | %d pts em %d ms, >= %d ticks, final %d pts em %d ms | intervalo %d ms",
               EnumToString(InpSides), InpMomMinPts, InpMomWindowMs, InpMomMinTicks, InpMomConfirmPts, InpMomConfirmMs, InpCooldownMs);
   PrintFormat("MM85 | INIT_RISCO | ctr=%.0f | uma por vez %s | max abertas %d (por lado %d) | max entradas/janela %d | spread %s %d | perda dia %s %.2f",
               InpContracts, InpOneAtATime ? "SIM" : "nao", InpMaxOpen, InpMaxPerSide, InpMaxEntriesWindow, InpUseMaxSpread ? "on" : "off", InpMaxSpreadPts,
               InpUseDailyLoss ? "on" : "off", InpDailyLossMoney);
   PrintFormat("MM85 | INIT_SAIDA | alvo %d | recuo %s %d arma +%d folga %d | TP R$ %s %.2f | SL %s pts:%s %d R$:%s %.2f | meta %s %.2f",
               InpTargetPts, InpUseTrailing ? "on" : "off", InpTrailPts, InpArmPts, InpExitBufferPts, InpUseTPMoney ? "on" : "off", InpTPMoney,
               InpUseStopLoss ? "ON" : "OFF", InpSLUsePoints ? "on" : "off", InpSLPoints, InpSLUseMoney ? "on" : "off", InpSLMoney,
               InpUseDailyTarget ? "on" : "off", InpDailyTargetMoney);
   PrintFormat("MM85 | INIT_MARGEM | conferir %s | %s | usa ate %.0f%% da margem livre | manual %s R$ %.2f/ctr | livre agora R$ %.2f",
               InpLevCheckMargin ? "on" : "off", EnumToString(InpLevMarginMode), InpLevMarginUsePct,
               InpLevUseManualMargin ? "on" : "off", InpLevManualMarginPerCtr, AccountInfoDouble(ACCOUNT_MARGIN_FREE));
   PrintFormat("MM85 | INIT_ALAV | %s | base %.0f | passo %.0f | teto por entrada %.0f | teto abertos %.0f | saldo/ctr %.0f | volta no dia %s | nivel atual %.0f",
               EnumToString(InpLevMode), InpContracts, InpLevStep, InpLevMaxContracts, InpMaxOpenContracts, InpLevBalancePerCtr,
               InpLevResetOnDay ? "s" : "n", LotForEntry());
   PrintFormat("MM85 | RISCO | alavancagem: uma presa com %.0f contratos a -1.650 pts = -R$ %.0f; ate %.0f contratos abertos somados",
               InpLevMaxContracts, MoneyOfPts(1650, InpLevMaxContracts), InpMaxOpenContracts);
   PrintFormat("MM85 | INIT_RECOVERY | %s | passo %d pts | base %.0f x%.1f | niveis %d | teto cesta %.0f ctr | cestas %d | alvo medio +%d | sem novas ate %d min antes do fechamento",
               (InpUseRecovery && !g_netting) ? "LIGADO" : "desligado", InpRecStepPts, InpRecBaseContracts, InpRecMultiplier, InpRecMaxLevels,
               InpRecMaxTotalContracts, InpRecMaxBaskets, InpRecTargetPts, InpRecStopBeforeCloseMin);
   if(InpUseRecovery && !g_netting)
      PrintFormat("MM85 | RISCO | recovery: uma cesta pode chegar a %.0f contratos; com a media a -1.000 pts as 17:30 = -R$ %.0f; stop da cesta %s",
                  InpRecMaxTotalContracts, MoneyOfPts(1000, InpRecMaxTotalContracts), InpUseStopLoss ? "LIGADO (pela media)" : "DESLIGADO");
   PrintFormat("MM85 | INIT_STOP_TEMPO | %s | degrau 1: %d min -> %d pts | degrau 2: %d min -> %d pts | base %d pts",
               InpSLTimeTighten ? "LIGADO" : "desligado", InpSLStage1Min, InpSLStage1Pts, InpSLStage2Min, InpSLStage2Pts, InpSLPoints);
   if(!InpUseStopLoss) Print("MM85 | RISCO | stop DESLIGADO: entradas sem alvo ficam abertas ate 17:30 (fim da janela nao fecha)");
   Ev("INIT", "", "", 0, 0, 0, 0, "v" + MM_VERSION, 0, wl);
   EventSetTimer(1);
   return INIT_SUCCEEDED;
  }

void OnDeinit(const int reason)
  {
   EventKillTimer();
   Comment("");
   Ev("DEINIT", "", "", 0, 0, 0, 0, IntegerToString(reason), 0, "");
   if(g_tester) CleanupGV(true);
  }

void OnTick()
  {
   MqlTick t;
   if(SymbolInfoTick(_Symbol, t) && t.bid > 0 && t.ask > 0 && t.ask > t.bid)
      PushTick(t.time_msc, (t.bid + t.ask) / 2.0);
   CheckDayRoll();
   ManagePositions();
   ManageGroups();
   if(g_count > 0) TryEntry(g_tMs[g_head]);
   Panel();
  }

void OnTimer()
  {
   CheckDayRoll();
   ManagePositions();
   ManageGroups();
   Panel();
  }

void OnTradeTransaction(const MqlTradeTransaction &trans, const MqlTradeRequest &req, const MqlTradeResult &res)
  {
   if(trans.type != TRADE_TRANSACTION_DEAL_ADD) return;
   if(!HistoryDealSelect(trans.deal)) return;
   if(HistoryDealGetString(trans.deal, DEAL_SYMBOL) != _Symbol) return;
   if(HistoryDealGetInteger(trans.deal, DEAL_MAGIC) != InpMagic) return;
   g_dirty = true;
   long   entry = HistoryDealGetInteger(trans.deal, DEAL_ENTRY);
   long   pid   = HistoryDealGetInteger(trans.deal, DEAL_POSITION_ID);
   double price = HistoryDealGetDouble(trans.deal, DEAL_PRICE);
   string cmt   = HistoryDealGetString(trans.deal, DEAL_COMMENT);
   long   outMs = HistoryDealGetInteger(trans.deal, DEAL_TIME_MSC);
   bool   dbuy  = HistoryDealGetInteger(trans.deal, DEAL_TYPE) == DEAL_TYPE_BUY;
   if(entry == DEAL_ENTRY_IN)
     {
      Ev("ENTRY_FILLED", WinFromComment(cmt), dbuy ? "COMPRA" : "VENDA", (ulong)pid, price, 0, 0, "DEAL_IN", 0,
         StringFormat("deal=%I64u", trans.deal));
      return;
     }
   double pr = HistoryDealGetDouble(trans.deal, DEAL_PROFIT) + HistoryDealGetDouble(trans.deal, DEAL_COMMISSION) +
               HistoryDealGetDouble(trans.deal, DEAL_SWAP);
   int k = CtFind((ulong)pid);
   string why = k >= 0 ? g_ct[k].why : "EXTERNO " + EnumToString((ENUM_DEAL_REASON)HistoryDealGetInteger(trans.deal, DEAL_REASON));
   double pts = 0; long inMs = 0; string side = "";
   if(HistorySelectByPosition(pid))
      for(int i = 0; i < HistoryDealsTotal(); i++)
        {
         ulong d = HistoryDealGetTicket(i);
         if(HistoryDealGetInteger(d, DEAL_ENTRY) != DEAL_ENTRY_IN) continue;
         inMs = HistoryDealGetInteger(d, DEAL_TIME_MSC);
         double op = HistoryDealGetDouble(d, DEAL_PRICE);
         bool buy = HistoryDealGetInteger(d, DEAL_TYPE) == DEAL_TYPE_BUY;
         side = buy ? "COMPRA" : "VENDA";
         pts = buy ? (price - op) / g_point : (op - price) / g_point;
         cmt = HistoryDealGetString(d, DEAL_COMMENT);
         break;
        }
   string sid = "P" + IntegerToString(pid);
   long   gkey = GroupKeyOf(cmt, pid);
   bool   recx = InpUseRecovery && (ParentFromComment(cmt) > 0 || GroupLevel(gkey) > 0);
   double mfe = recx ? GGet(GKy(gkey) + "_PK", pts) : MathMax(GGet(sid + "_PK", pts), pts);
   double mae = recx ? GGet(GKy(gkey) + "_MN", pts) : MathMin(GGet(sid + "_MN", pts), pts);
   long secs = (inMs > 0 && outMs >= inMs) ? (outMs - inMs) / 1000 : -1;
   Ev("EXIT_CONFIRMED", WinFromComment(cmt), side, (ulong)pid, price, pts, pr, why, 0,
      StringFormat("deal=%I64u%s", trans.deal, recx ? StringFormat(" cesta=%I64d nivel=%d", gkey, GroupLevel(gkey)) : ""),
      DoubleToString(mfe, 0), DoubleToString(mae, 0), IntegerToString(secs));
   if(!recx && InpLevMode == MM_LEV_GANHO)          // saidas de cestas em recovery nao mexem na escada
     {
      if(pts > 0) LevSet(LevLevel() + InpLevStep, "ESCADA_GANHO");
      else        LevSet(InpContracts, "ESCADA_VOLTA_BASE");
     }
   if(!PositionIdExists(pid)) { GDel(sid + "_PK"); GDel(sid + "_MN"); GDel(sid + "_LC"); }
   if(recx && !GroupHasPositions(gkey)) GroupClearState(gkey);
  }
//+------------------------------------------------------------------+
