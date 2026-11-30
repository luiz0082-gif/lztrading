//+------------------------------------------------------------------+
//| WIN_Horarios85_REC.mq5 - versao COM RECOVERY (martingale)        |
//| Base: WIN_Horarios85 v1.02. Diferenca: cada operacao vira uma     |
//| CESTA. Se o preco andar InpRecStepPts contra a ultima entrada, o  |
//| EA entra de novo NO MESMO LADO com contratos x InpRecMultiplier^k |
//| (1, 2, 4, 8...), ate InpRecMaxLevels entradas extras e o teto      |
//| InpRecMaxTotalContracts. Com recovery, a cesta sai quando o preco |
//| MEDIO tiver +InpRecTargetPts (minimo 50) com o mesmo recuo colado.|
//| As 17:30 TUDO e fechado, com lucro ou prejuizo (sem chave).       |
//| RISCO: sem stop, a exposicao multiplica justamente quando o preco |
//| vai contra; um dia sem retorno fecha a cesta inteira no prejuizo  |
//| (ex.: 15 contratos com medio -1.000 pts = -R$ 3.000).             |
//|------------------------------------------------------------------|
//| LZ Trading - entradas agendadas no WIN nos 10 horarios do estudo |
//| "WIN-TABELA-COMPLETA-2026-10-20" (alvo minimo >= 85% e media > 0)|
//|                                                                  |
//| O que faz:                                                       |
//|  - entra a mercado SOMENTE nos horarios da agenda (HH:MM servidor)|
//|  - horario unico: executa o lado configurado                     |
//|  - horario repetido (ex.: 11:45 compra e venda): decide pelo lado |
//|    da tendencia medida em barras M1 JA FECHADAS                   |
//|  - saida com lucro: espera o alvo minimo do horario (>= 50 pts),  |
//|    depois segue com recuo colado; o piso nunca fica abaixo do     |
//|    alvo minimo -> sai com pelo menos o alvo minimo                |
//|  - stop loss implementado e DESATIVADO por padrao                 |
//|  - fechamento obrigatorio do pregao (17:30 ou antes do fim da     |
//|    sessao da corretora): nenhuma posicao fica aberta             |
//|                                                                  |
//| RISCO SEM STOP: a posicao fica exposta ate atingir o alvo, a meta|
//| diaria, o limite de perda (se ligado) ou o fechamento do pregao. |
//| O estudo mostrou perdas de -1.000 a -7.700 pts nos dias sem alvo.|
//| O piso de lucro e VIRTUAL (o EA envia a ordem): terminal desligado|
//| = nenhuma saida acontece; um salto de preco pode executar abaixo |
//| do piso.                                                         |
//+------------------------------------------------------------------+
#property copyright "LZ Trading"
#property version   "1.00"
#property description "COM RECOVERY (martingale por cesta). Agenda WIN: 10 horarios do estudo de alvo minimo >= 85%."
#property description "Horarios iguais: decide pela tendencia (M1 fechado). Saida: alvo minimo + recuo colado."
#property description "Stop loss desativado por padrao. Fecha tudo no fim do pregao."

#include <Trade\Trade.mqh>

// v1.01 (15/11/2026):
//  - folga de saida (InpExitBufferPts): a ordem sai 1 tick ANTES do piso, para que um
//    salto de 1 tick ainda execute no piso (v1.00 saia 40-45 com piso 50)
//  - trava passa a armar em alvo + 10 (InpArmPts), maior que a folga
//  - MFE/MAE por operacao gravados (GlobalVariable) e registrados no EXIT_CONFIRMED
//    (CSV schema H85-2: colunas mfe_pts, mae_pts, segundos)
//  - horario repetido: cotacao conferida ANTES de decidir a tendencia (v1.00 decidia
//    tendencia em dia sem pregao e logava escolha sem entrada)
// v1.02 (15/11/2026):
//  - filtro de salto anormal (InpUseJumpFilter/InpMaxJumpPts=500): cotacao que pula mais
//    que isso desde a anterior nao arma o piso, nao vira pico e nao dispara saida
//  - coluna segundos do CSV corrigida (v1.01 gravava sempre 0)
// REC 1.00 (15/11/2026): recovery por cesta sobre a base v1.02 (magic e comentario proprios)
#define H85_VERSION    "REC-1.00"
#define H85_NSLOTS     10
#define H85_CSV_SCHEMA "H85-2"

// estados de cada horario no dia (GlobalVariable)
#define ST_PENDENTE      0
#define ST_ENVIANDO      1
#define ST_ENVIADO       2
#define ST_PULADO        3
#define ST_REJEITADO     4
#define ST_AMBIGUO       5
#define ST_EXPIRADO      6
#define ST_NAO_ESCOLHIDO 7

enum ENUM_H85_SIDE
  {
   H85_COMPRA = 0,   // Compra
   H85_VENDA  = 1    // Venda
  };

enum ENUM_H85_TREND
  {
   H85_TR_MOMENTUM = 0,  // Momentum: fechamento M1 agora x N minutos atras
   H85_TR_EMA      = 1,  // EMA rapida x EMA lenta (M1 fechado)
   H85_TR_ABERTURA = 2   // Preco x abertura do dia
  };

enum ENUM_H85_NEUTRAL
  {
   H85_NEU_PULAR  = 0,   // Pular o horario
   H85_NEU_COMPRA = 1,   // Usar o lado de compra
   H85_NEU_VENDA  = 2    // Usar o lado de venda
  };

//====================================================================
// INPUTS
//====================================================================
input group "01 IDENTIFICACAO"
input long   InpMagic   = 20261116;   // Magic number (diferente da versao sem recovery)
input string InpComment = "H85R";     // Prefixo do comentario das ordens

input group "02 AGENDA (horario do servidor = Brasilia na Clear)"
input bool          InpS1On   = true;        // [1] Ativo
input string        InpS1Hora = "09:15";     // [1] Horario HH:MM
input ENUM_H85_SIDE InpS1Lado = H85_COMPRA;  // [1] Lado
input int           InpS1Alvo = 150;         // [1] Alvo minimo (pts)
input bool          InpS2On   = true;        // [2] Ativo
input string        InpS2Hora = "09:45";     // [2] Horario HH:MM
input ENUM_H85_SIDE InpS2Lado = H85_VENDA;   // [2] Lado
input int           InpS2Alvo = 50;          // [2] Alvo minimo (pts)
input bool          InpS3On   = true;        // [3] Ativo
input string        InpS3Hora = "10:00";     // [3] Horario HH:MM
input ENUM_H85_SIDE InpS3Lado = H85_VENDA;   // [3] Lado
input int           InpS3Alvo = 50;          // [3] Alvo minimo (pts)
input bool          InpS4On   = true;        // [4] Ativo
input string        InpS4Hora = "11:45";     // [4] Horario HH:MM
input ENUM_H85_SIDE InpS4Lado = H85_COMPRA;  // [4] Lado
input int           InpS4Alvo = 100;         // [4] Alvo minimo (pts)
input bool          InpS5On   = true;        // [5] Ativo
input string        InpS5Hora = "11:45";     // [5] Horario HH:MM
input ENUM_H85_SIDE InpS5Lado = H85_VENDA;   // [5] Lado
input int           InpS5Alvo = 50;          // [5] Alvo minimo (pts)
input bool          InpS6On   = true;        // [6] Ativo
input string        InpS6Hora = "12:00";     // [6] Horario HH:MM
input ENUM_H85_SIDE InpS6Lado = H85_COMPRA;  // [6] Lado
input int           InpS6Alvo = 100;         // [6] Alvo minimo (pts)
input bool          InpS7On   = true;        // [7] Ativo
input string        InpS7Hora = "12:30";     // [7] Horario HH:MM
input ENUM_H85_SIDE InpS7Lado = H85_COMPRA;  // [7] Lado
input int           InpS7Alvo = 50;          // [7] Alvo minimo (pts)
input bool          InpS8On   = true;        // [8] Ativo
input string        InpS8Hora = "13:45";     // [8] Horario HH:MM
input ENUM_H85_SIDE InpS8Lado = H85_VENDA;   // [8] Lado
input int           InpS8Alvo = 100;         // [8] Alvo minimo (pts)
input bool          InpS9On   = true;        // [9] Ativo
input string        InpS9Hora = "14:15";     // [9] Horario HH:MM
input ENUM_H85_SIDE InpS9Lado = H85_VENDA;   // [9] Lado
input int           InpS9Alvo = 100;         // [9] Alvo minimo (pts)
input bool          InpS10On   = true;       // [10] Ativo
input string        InpS10Hora = "14:45";    // [10] Horario HH:MM
input ENUM_H85_SIDE InpS10Lado = H85_VENDA;  // [10] Lado
input int           InpS10Alvo = 100;        // [10] Alvo minimo (pts)

input group "03 RELOGIO E JANELA DE ENTRADA"
input int    InpClockOffsetMin = 0;        // Ajuste servidor -> horario da agenda (min)
input int    InpEntryTolSec    = 5;        // Tolerancia apos o HH:MM (s); passou disso nao entra
input string InpEntryStart     = "09:00";  // Inicio da janela de entradas (inclusivo)
input string InpEntryEnd       = "17:00";  // Fim da janela de entradas (exclusivo)

input group "04 TENDENCIA (so para horarios iguais)"
input ENUM_H85_TREND   InpTrendMethod      = H85_TR_MOMENTUM; // Metodo
input int              InpTrendLookbackMin = 30;              // Momentum: minutos para tras
input int              InpEmaFast          = 9;               // EMA: periodo rapido (M1)
input int              InpEmaSlow          = 21;              // EMA: periodo lento (M1)
input int              InpTrendMinPts      = 0;               // Movimento minimo para definir tendencia (pts)
input ENUM_H85_NEUTRAL InpTrendNeutral     = H85_NEU_PULAR;   // Sem tendencia definida

input group "05 EXECUCAO"
input int  InpDeviationPts   = 50;     // Desvio maximo (pts)
input bool InpUseMaxSpread   = false;  // Limitar spread na entrada
input int  InpMaxSpreadPts   = 30;     // Spread maximo (pts)
input int  InpMaxQuoteAgeSec = 15;     // Cotacao mais velha que isso bloqueia a entrada (s)
input int  InpCloseRetrySec  = 2;      // Intervalo entre tentativas de fechamento (s)
input bool InpUseJumpFilter  = true;   // Ignorar cotacao com salto anormal (pico/saida)
input int  InpMaxJumpPts     = 500;    // Salto maximo aceito entre duas cotacoes (pts)

input group "06 GESTAO DE RISCO"
input double InpContracts          = 1;      // Contratos por operacao
input bool   InpUseMaxOpen         = false;  // Limitar posicoes abertas ao mesmo tempo
input int    InpMaxOpen            = 3;      // Maximo de posicoes abertas
input bool   InpUseDailyLoss       = false;  // Limite de perda diaria (R$)
input double InpDailyLossMoney     = 300;    // Perda diaria maxima (R$, realizado + flutuante)
input bool   InpDailyLossCloseOpen = true;   // Ao bater a perda: fechar posicoes abertas
input double InpExtraCostPerSide   = 0;      // Custo extra por contrato por lado (R$; corretagem/emolumentos)

input group "07 PROFIT / ALVO (saida com lucro)"
input int    InpMinExitPts  = 50;     // Piso absoluto: nenhuma saida por alvo abaixo disto (pts)
input bool   InpUseTrailing = true;   // Depois do alvo minimo, seguir com recuo colado
input int    InpTrailPts    = 25;     // Recuo colado: distancia do pico (pts)
input int    InpArmPts      = 10;     // Passar do alvo minimo por X pts para travar o piso
input int    InpExitBufferPts = 5;    // Folga: manda sair X pts antes do piso (1 tick = 5)
input bool   InpUseTPPoints = false;  // TP fixo maximo por pontos
input int    InpTPPoints    = 300;    // TP fixo (pts)
input bool   InpUseTPMoney  = false;  // TP por dinheiro, por operacao
input double InpTPMoney     = 60;     // TP por operacao (R$)

input group "08 RECOVERY (martingale - vale para todas as operacoes)"
input bool   InpUseRecovery            = true;  // Ativar recovery
input int    InpRecStepPts             = 300;   // Distancia contra a ultima entrada para nova entrada (pts)
input double InpRecMultiplier          = 2.0;   // Multiplicador de contratos por nivel (1, 2, 4, 8...)
input int    InpRecMaxLevels           = 3;     // Maximo de entradas de recovery por operacao
input double InpRecMaxTotalContracts   = 15;    // Teto de contratos abertos na cesta
input int    InpRecTargetPts           = 50;    // Alvo sobre o preco medio depois do recovery (pts)
input int    InpRecStopBeforeCloseMin  = 30;    // Sem novas entradas de recovery X min antes do fechamento

input group "09 STOP LOSS (desativado por padrao)"
input bool   InpUseStopLoss  = false;  // Ativar stop loss
input bool   InpSLUsePoints  = true;   // Stop por pontos
input int    InpSLPoints     = 1000;   // Stop (pts)
input bool   InpSLUseMoney   = false;  // Stop por dinheiro, por operacao
input double InpSLMoney      = 200;    // Stop por operacao (R$)
input bool   InpSLServerSide = false;  // Gravar o stop por pontos tambem no servidor

input group "10 META DIARIA"
input bool   InpUseDailyTarget       = false;  // Ativar meta diaria (R$)
input double InpDailyTargetMoney     = 100;    // Meta diaria (R$)
input bool   InpDailyTargetFloating  = true;   // Meta conta realizado + flutuante (false = so realizado)
input bool   InpDailyTargetCloseOpen = true;   // Ao bater a meta: fechar posicoes abertas

input group "11 FECHAMENTO DO PREGAO (sempre ativo)"
input string InpCloseTime          = "17:30"; // Fecha todas as posicoes do EA neste horario
input bool   InpUseSessionEnd      = true;    // Fechar antes, se a sessao da corretora terminar mais cedo
input int    InpSessionEndBeforeMin = 10;     // Minutos antes do fim da sessao

input group "12 PAINEL E LOG"
input bool InpShowPanel = true;   // Painel no grafico
input bool InpCSV       = true;   // Gravar CSV de eventos
input bool InpLogBlocks = true;   // Registrar bloqueios temporarios

//====================================================================
// ESTADO
//====================================================================
struct SSlot
  {
   bool   on;
   int    mod;      // minuto do dia
   int    side;     // 0 compra, 1 venda
   int    target;   // alvo minimo efetivo (pts)
   string hhmm;     // "HHMM"
   string label;    // "HH:MM"
   string why;      // ultimo motivo (painel)
   string trend;    // decisao de tendencia (painel)
  };

struct SCloseTry
  {
   ulong    ticket;
   datetime last;
   string   why;
  };

CTrade    g_trade;
SSlot     g_s[H85_NSLOTS];
SCloseTry g_ct[];
string    g_pfx       = "";
bool      g_netting   = false;
bool      g_tester    = false;
double    g_point     = 0;
double    g_tickSize  = 0;
double    g_tickValue = 0;
int       g_startMod  = 0;
int       g_endMod    = 0;
int       g_closeCfg  = 0;
int       g_closeMod  = 0;     // efetivo do dia (pode ser antecipado pela sessao)
int       g_dayKey    = 0;
double    g_realized  = 0;
datetime  g_realAt    = 0;
bool      g_dirty     = true;
datetime  g_panelAt   = 0;
string    g_blockNow  = "";
string    g_closeWhy  = "";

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
int SecOf(const datetime t) { MqlDateTime d; TimeToStruct(t, d); return d.sec; }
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

double NormPrice(const double p)
  {
   if(g_tickSize <= 0) return NormalizeDouble(p, _Digits);
   return NormalizeDouble(MathRound(p / g_tickSize) * g_tickSize, _Digits);
  }

// R$ de "pts" pontos com "vol" contratos
double MoneyOfPts(const double pts, const double vol)
  {
   if(g_tickSize <= 0) return 0;
   return pts * g_point / g_tickSize * g_tickValue * vol;
  }

string SideStr(const int side) { return side == 0 ? "COMPRA" : "VENDA"; }

// ---- GlobalVariables (estado persistente) ----
string GK(const string k) { return g_pfx + k; }
double GGet(const string k, const double def) { string n = GK(k); return GlobalVariableCheck(n) ? GlobalVariableGet(n) : def; }
void   GSet(const string k, const double v) { GlobalVariableSet(GK(k), v); }
void   GDel(const string k) { string n = GK(k); if(GlobalVariableCheck(n)) GlobalVariableDel(n); }

string SlotKey(const int i, const int day) { return IntegerToString(day) + "_" + g_s[i].hhmm + (g_s[i].side == 0 ? "C" : "V"); }
int    SlotState(const int i) { return (int)GGet(SlotKey(i, g_dayKey), ST_PENDENTE); }
void   SetSlotState(const int i, const int st) { GSet(SlotKey(i, g_dayKey), st); }

string StateStr(const int st)
  {
   switch(st)
     {
      case ST_PENDENTE:      return "aguardando";
      case ST_ENVIANDO:      return "enviando";
      case ST_ENVIADO:       return "ENTROU";
      case ST_PULADO:        return "pulado";
      case ST_REJEITADO:     return "rejeitado";
      case ST_AMBIGUO:       return "ambiguo (sem reenvio)";
      case ST_EXPIRADO:      return "expirou";
      case ST_NAO_ESCOLHIDO: return "outro lado escolhido";
     }
   return "?";
  }

//====================================================================
// LOG / CSV
//====================================================================
void CsvWrite(const string line)
  {
   if(!InpCSV) return;
   MqlDateTime d; TimeToStruct(NowSched(), d);
   string fn = StringFormat("WIN_Horarios85\\H85R_%s_%I64d_%04d%02d.csv", _Symbol, InpMagic, d.year, d.mon);
   int h = FileOpen(fn, FILE_READ | FILE_WRITE | FILE_TXT | FILE_ANSI | FILE_SHARE_READ);
   if(h == INVALID_HANDLE) return;
   if(FileSize(h) == 0)
      FileWriteString(h, "schema;data_hora_agenda;evento;horario;lado;alvo_pts;ticket;preco;bid;ask;pts;rs;dia_realizado;motivo;retcode;detalhe;mfe_pts;mae_pts;segundos\r\n");
   FileSeek(h, 0, SEEK_END);
   FileWriteString(h, line + "\r\n");
   FileClose(h);
  }

void Ev(const string ev, const int slot, const ulong ticket, const double price,
        const double pts, const double money, const string reason, const uint rc, const string detail,
        const string mfe = "", const string mae = "", const string secs = "")
  {
   string hor = "", lado = "", alvo = "";
   if(slot >= 0 && slot < H85_NSLOTS)
     {
      hor  = g_s[slot].label;
      lado = SideStr(g_s[slot].side);
      alvo = IntegerToString(g_s[slot].target);
     }
   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   PrintFormat("H85 | %s | %s %s alvo=%s | ticket=%I64u preco=%s pts=%.0f R$=%.2f | %s | rc=%u %s",
               ev, hor, lado, alvo, ticket, DoubleToString(price, _Digits), pts, money, reason, rc, detail);
   string line = StringFormat("%s;%s;%s;%s;%s;%s;%I64u;%s;%s;%s;%.0f;%.2f;%.2f;%s;%u;%s;%s;%s;%s",
                              H85_CSV_SCHEMA, TimeToString(NowSched(), TIME_DATE | TIME_SECONDS), ev, hor, lado, alvo,
                              ticket, DoubleToString(price, _Digits), DoubleToString(bid, _Digits), DoubleToString(ask, _Digits),
                              pts, money, g_realized, reason, rc, detail, mfe, mae, secs);
   CsvWrite(line);
  }

//====================================================================
// POSICOES DO EA
//====================================================================
bool IsMine()
  {
   return PositionGetString(POSITION_SYMBOL) == _Symbol && PositionGetInteger(POSITION_MAGIC) == InpMagic;
  }

int CountMine()
  {
   int n = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong tk = PositionGetTicket(i);
      if(tk == 0) continue;
      if(IsMine()) n++;
     }
   return n;
  }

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

// pontos a favor no preco executavel (compra sai no bid, venda sai no ask)
double CurPts(const bool buy, const double open)
  {
   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   if(bid <= 0 || ask <= 0 || g_point <= 0) return 0;
   return buy ? (bid - open) / g_point : (open - ask) / g_point;
  }

// horario do comentario "H85 0915C" -> indice do slot
int SlotFromComment(const string cmt)
  {
   int p = StringFind(cmt, " ");
   if(p < 0 || StringLen(cmt) < p + 6) return -1;
   string hh = StringSubstr(cmt, p + 1, 4);
   string sd = StringSubstr(cmt, p + 5, 1);
   for(int i = 0; i < H85_NSLOTS; i++)
      if(g_s[i].hhmm == hh && ((g_s[i].side == 0 && sd == "C") || (g_s[i].side == 1 && sd == "V"))) return i;
   return -1;
  }

int TargetOfPosition(const long id, const string cmt)
  {
   double tg = GGet("P" + IntegerToString(id) + "_TG", -1);
   if(tg < 0)
     {
      int s = SlotFromComment(cmt);
      tg = (s >= 0) ? g_s[s].target : InpMinExitPts;
      GSet("P" + IntegerToString(id) + "_TG", tg);
     }
   return (int)MathMax(tg, InpMinExitPts);
  }

//====================================================================
// RESULTADO DO DIA
//====================================================================
datetime DayStartServer()
  {
   datetime s = NowSched();
   MqlDateTime d; TimeToStruct(s, d);
   datetime startSched = s - (d.hour * 3600 + d.min * 60 + d.sec);
   return startSched - InpClockOffsetMin * 60;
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
   g_realized = sum;
   g_realAt   = TimeCurrent();
   g_dirty    = false;
   return sum;
  }

// flutuante realizavel (bid/ask x valor do tick), ja com o custo extra da saida
double FloatingNow()
  {
   double sum = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong tk = PositionGetTicket(i);
      if(tk == 0 || !IsMine()) continue;
      bool   buy = PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY;
      double vol = PositionGetDouble(POSITION_VOLUME);
      sum += MoneyOfPts(CurPts(buy, PositionGetDouble(POSITION_PRICE_OPEN)), vol) - InpExtraCostPerSide * vol;
     }
   return sum;
  }

// 0 = livre, 1 = meta batida, 2 = perda diaria batida (persistido no dia)
int DayBlock() { return (int)GGet(IntegerToString(g_dayKey) + "_BLK", 0); }

//====================================================================
// FECHAMENTO
//====================================================================
int CtFind(const ulong tk)
  {
   for(int i = 0; i < ArraySize(g_ct); i++) if(g_ct[i].ticket == tk) return i;
   return -1;
  }

void ClosePos(const ulong ticket, const string reason, const double pts, const double money)
  {
   int k = CtFind(ticket);
   datetime now = TimeCurrent();
   if(k >= 0 && now - g_ct[k].last < MathMax(1, InpCloseRetrySec)) return;
   if(k < 0) { k = ArraySize(g_ct); ArrayResize(g_ct, k + 1); g_ct[k].ticket = ticket; }
   g_ct[k].last = now;
   g_ct[k].why  = reason;

   // ordem de fechamento ainda pendente (execucao em bolsa): nao reenvia, evita
   // fechar duas vezes (em netting isso abriria posicao invertida)
   for(int o = OrdersTotal() - 1; o >= 0; o--)
     {
      ulong ot = OrderGetTicket(o);
      if(ot == 0) continue;
      if(OrderGetString(ORDER_SYMBOL) == _Symbol && OrderGetInteger(ORDER_MAGIC) == InpMagic) return;
     }
   if(!PositionSelectByTicket(ticket)) return;
   int slot = SlotFromComment(PositionGetString(POSITION_COMMENT));
   bool ok = g_trade.PositionClose(ticket, InpDeviationPts);
   uint rc = g_trade.ResultRetcode();
   bool sent = ok && (rc == TRADE_RETCODE_DONE || rc == TRADE_RETCODE_DONE_PARTIAL || rc == TRADE_RETCODE_PLACED);
   Ev(sent ? "EXIT_SENT" : "EXIT_REJECTED", slot, ticket, g_trade.ResultPrice(), pts, money, reason, rc,
      sent ? "aguardando confirmacao do deal" : g_trade.ResultRetcodeDescription());
  }

void CloseAll(const string reason)
  {
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong tk = PositionGetTicket(i);
      if(tk == 0 || !IsMine()) continue;
      bool   buy = PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY;
      double pts = CurPts(buy, PositionGetDouble(POSITION_PRICE_OPEN));
      ClosePos(tk, reason, pts, MoneyOfPts(pts, PositionGetDouble(POSITION_VOLUME)));
     }
  }

// horario efetivo de fechamento do dia: InpCloseTime ou antes do fim da sessao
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
      if(endMin == 0) endMin = 24 * 60;          // sessao ate a meia-noite
      if(endMin > lastEnd) lastEnd = endMin;
     }
   if(lastEnd <= 0) return;
   int sessEndSched = lastEnd + InpClockOffsetMin - MathMax(0, InpSessionEndBeforeMin);
   if(sessEndSched < g_closeMod && sessEndSched > g_startMod) g_closeMod = sessEndSched;
  }

//====================================================================
// CESTAS (operacao do horario + entradas de recovery)
//====================================================================
// Cesta = todas as posicoes do EA abertas pelo mesmo horario/lado hoje (comentario "H85R 0915C",
// "H85R 0915C R1"...). Em netting a cesta e a propria posicao (preco medio da corretora).
// Estado persistente por cesta (GlobalVariable, prefixo do dia):
//   _VS volume enviado (inicial + recovery)   _LV entradas de recovery enviadas
//   _LP preco da ultima entrada               _PK pico (pts sobre o medio)   _MN minimo
//   _LC ultima cotacao avaliada (filtro de salto)
struct SBasket
  {
   string tag;       // "0915C" ou "X<id>"
   int    slot;      // indice do horario (-1 = desconhecido)
   bool   buy;
   double vol;
   double sumPV;     // soma preco x volume
   double worst;     // pior preco de abertura (compra: menor, venda: maior)
   int    n;         // posicoes na cesta
   datetime firstTime;
  };

string BasketTag(const string cmt, const long id)
  {
   int s = SlotFromComment(cmt);
   if(s >= 0) return g_s[s].hhmm + (g_s[s].side == 0 ? "C" : "V");
   return "X" + IntegerToString(id);
  }

string BK(const string tag) { return IntegerToString(g_dayKey) + "_B" + tag; }

int CollectBaskets(SBasket &b[])
  {
   ArrayResize(b, 0);
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong tk = PositionGetTicket(i);
      if(tk == 0 || !IsMine()) continue;
      long   id   = PositionGetInteger(POSITION_IDENTIFIER);
      string cmt  = PositionGetString(POSITION_COMMENT);
      string tag  = BasketTag(cmt, id);
      bool   buy  = PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY;
      double open = PositionGetDouble(POSITION_PRICE_OPEN);
      double vol  = PositionGetDouble(POSITION_VOLUME);
      datetime ot = (datetime)PositionGetInteger(POSITION_TIME);
      int k = -1;
      for(int j = 0; j < ArraySize(b); j++) if(b[j].tag == tag && b[j].buy == buy) { k = j; break; }
      if(k < 0)
        {
         k = ArraySize(b); ArrayResize(b, k + 1);
         b[k].tag = tag; b[k].slot = SlotFromComment(cmt); b[k].buy = buy;
         b[k].vol = 0; b[k].sumPV = 0; b[k].n = 0; b[k].worst = open; b[k].firstTime = ot;
        }
      b[k].vol   += vol;
      b[k].sumPV += open * vol;
      b[k].n++;
      if(buy ? open < b[k].worst : open > b[k].worst) b[k].worst = open;
      if(ot < b[k].firstTime) b[k].firstTime = ot;
     }
   return ArraySize(b);
  }

double BasketAvg(const SBasket &bk) { return bk.vol > 0 ? bk.sumPV / bk.vol : 0; }

void CloseBasket(const SBasket &bk, const string reason, const double pts, const double money)
  {
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong tk = PositionGetTicket(i);
      if(tk == 0 || !IsMine()) continue;
      bool buy = PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY;
      if(buy != bk.buy) continue;
      if(BasketTag(PositionGetString(POSITION_COMMENT), PositionGetInteger(POSITION_IDENTIFIER)) != bk.tag) continue;
      ClosePos(tk, reason, pts, money);
     }
  }

// volume da entrada de recovery numero k (1..max): contratos x multiplicador^k, no passo do simbolo
double RecVolume(const int k)
  {
   double v = InpContracts * MathPow(InpRecMultiplier, k);
   double st = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
   double mn = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
   if(st > 0) v = MathFloor(v / st + 1e-9) * st;
   return MathMax(v, mn);
  }

datetime g_lastAddTry = 0;

// entrada de recovery na cesta (mesmo lado, volume multiplicado)
void TryRecovery(const SBasket &bk, const int mod)
  {
   if(!InpUseRecovery || bk.slot < 0) return;
   string key = BK(bk.tag);
   double vs = GGet(key + "_VS", bk.vol);
   if(!GlobalVariableCheck(GK(key + "_VS"))) GSet(key + "_VS", vs);
   if(bk.vol + 1e-9 < vs) return;                         // entrada anterior ainda nao virou posicao
   int lv = (int)GGet(key + "_LV", 0);
   if(lv >= InpRecMaxLevels) return;
   if(mod >= g_endMod || mod >= g_closeMod - MathMax(0, InpRecStopBeforeCloseMin)) return;
   if(DayBlock() != 0) return;

   double lp = GGet(key + "_LP", bk.worst);
   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID), ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   if(bid <= 0 || ask <= 0) return;
   double adv = bk.buy ? (bid - lp) / g_point : (lp - ask) / g_point;   // negativo = contra
   if(adv > -InpRecStepPts) return;

   double addVol = RecVolume(lv + 1);
   if(bk.vol + addVol > InpRecMaxTotalContracts + 1e-9)
     {
      if(GGet(key + "_CAP", 0) == 0)
        {
         GSet(key + "_CAP", 1);
         Ev("RECOVERY_CAP", bk.slot, 0, 0, adv, 0, "TETO_DE_CONTRATOS", 0,
            StringFormat("aberto %.0f + %.0f > teto %.0f", bk.vol, addVol, InpRecMaxTotalContracts));
        }
      return;
     }
   if(TransientBlock(bk.buy ? 0 : 1) != "") return;
   if(TimeCurrent() - g_lastAddTry < 2) return;
   g_lastAddTry = TimeCurrent();

   string cmt = InpComment + " " + bk.tag + " R" + IntegerToString(lv + 1);
   double px  = bk.buy ? ask : bid;
   GSet(key + "_LV", lv + 1);           // gravado ANTES do envio: reinicio nunca duplica o nivel
   GSet(key + "_VS", vs + addVol);
   Ev("RECOVERY_REQUESTED", bk.slot, 0, px, adv, 0, StringFormat("NIVEL_%d", lv + 1), 0,
      StringFormat("vol=%.0f total=%.0f medio=%s ultima=%s", addVol, bk.vol + addVol,
                   DoubleToString(BasketAvg(bk), _Digits), DoubleToString(lp, _Digits)));
   bool ok = bk.buy ? g_trade.Buy(addVol, _Symbol, px, 0, 0, cmt) : g_trade.Sell(addVol, _Symbol, px, 0, 0, cmt);
   uint rc = g_trade.ResultRetcode();
   if(ok && RcOk(rc))
     {
      GSet(key + "_LP", px);
      GDel(key + "_PK");                // a saida passa a contar do novo preco medio
      Ev("RECOVERY_OK", bk.slot, g_trade.ResultOrder(), g_trade.ResultPrice(), adv, 0, StringFormat("NIVEL_%d", lv + 1), rc, cmt);
      g_dirty = true;
      return;
     }
   if(RcAmbig(rc) || (ok && rc == 0))
     {
      GSet(key + "_LP", px);
      Ev("RECOVERY_AMBIGUOUS", bk.slot, g_trade.ResultOrder(), 0, adv, 0, "SEM_REENVIO", rc, g_trade.ResultRetcodeDescription());
      return;
     }
   // nada executado: desfaz a reserva do nivel (tenta de novo no proximo passo)
   GSet(key + "_LV", lv);
   GSet(key + "_VS", vs);
   Ev("RECOVERY_REJECTED", bk.slot, 0, 0, adv, 0, "NAO_EXECUTADA", rc, g_trade.ResultRetcodeDescription());
  }

//====================================================================
// GESTAO DAS POSICOES (saidas por cesta + recovery)
//====================================================================
void ManagePositions()
  {
   datetime now = NowSched();
   int mod = ModOf(now);

   // 1) fechamento obrigatorio do pregao: nada fica aberto
   if(mod >= g_closeMod)
     {
      if(CountMine() > 0) CloseAll("FECHAMENTO_PREGAO " + ModStr(g_closeMod));
      return;
     }

   // 2) meta diaria / perda diaria
   double real = RealizedToday();
   double flt  = FloatingNow();
   int blk = DayBlock();
   if(blk == 0)
     {
      double totMeta = InpDailyTargetFloating ? real + flt : real;
      if(InpUseDailyTarget && totMeta >= InpDailyTargetMoney)
        {
         GSet(IntegerToString(g_dayKey) + "_BLK", 1);
         blk = 1;
         Ev("DAILY_TARGET_HIT", -1, 0, 0, 0, totMeta, "META_DIARIA",
            0, StringFormat("realizado=%.2f flutuante=%.2f meta=%.2f", real, flt, InpDailyTargetMoney));
        }
      else if(InpUseDailyLoss && real + flt <= -InpDailyLossMoney)
        {
         GSet(IntegerToString(g_dayKey) + "_BLK", 2);
         blk = 2;
         Ev("DAILY_LOSS_HIT", -1, 0, 0, 0, real + flt, "PERDA_DIARIA",
            0, StringFormat("realizado=%.2f flutuante=%.2f limite=%.2f", real, flt, InpDailyLossMoney));
        }
     }
   if(blk == 1 && InpDailyTargetCloseOpen && CountMine() > 0) { CloseAll("META_DIARIA"); return; }
   if(blk == 2 && InpDailyLossCloseOpen && CountMine() > 0)   { CloseAll("PERDA_DIARIA"); return; }

   // 3) saidas e recovery por cesta
   SBasket b[];
   int nb = CollectBaskets(b);
   for(int k = 0; k < nb; k++)
     {
      double avg = BasketAvg(b[k]);
      double cur = CurPts(b[k].buy, avg);
      double mny = MoneyOfPts(cur, b[k].vol);
      string key = BK(b[k].tag);

      // posicao de dia anterior (terminal estava desligado no fechamento): sai ja
      if(DayKeyOf(b[k].firstTime + InpClockOffsetMin * 60) < g_dayKey) { CloseBasket(b[k], "DIA_ANTERIOR", cur, mny); continue; }

      // filtro de salto anormal (cotacao, nao o medio: o medio muda quando entra recovery)
      double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID), ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
      double q = b[k].buy ? bid : ask;
      double lastQ = GGet(key + "_LC", q);
      GSet(key + "_LC", q);
      if(InpUseJumpFilter && MathAbs(q - lastQ) / g_point > InpMaxJumpPts)
        {
         Ev("QUOTE_IGNORED", b[k].slot, 0, q, cur, mny, "SALTO_ANORMAL", 0,
            StringFormat("de %s para %s", DoubleToString(lastQ, _Digits), DoubleToString(q, _Digits)));
         continue;
        }

      int lv = (int)GGet(key + "_LV", 0);
      int tg = (lv > 0) ? InpRecTargetPts : (b[k].slot >= 0 ? g_s[b[k].slot].target : InpMinExitPts);
      tg = MathMax(tg, InpMinExitPts);

      double peak = GGet(key + "_PK", -1e9);
      if(cur > peak) { peak = cur; GSet(key + "_PK", peak); }
      double low = GGet(key + "_MN", 1e9);
      if(cur < low) { low = cur; GSet(key + "_MN", low); }

      if(InpUseStopLoss && InpSLUsePoints && cur <= -InpSLPoints) { CloseBasket(b[k], "SL_PONTOS", cur, mny); continue; }
      if(InpUseStopLoss && InpSLUseMoney && mny <= -InpSLMoney)    { CloseBasket(b[k], "SL_DINHEIRO", cur, mny); continue; }
      if(InpUseTPPoints && cur >= InpTPPoints)                     { CloseBasket(b[k], "TP_PONTOS", cur, mny); continue; }
      if(InpUseTPMoney && mny >= InpTPMoney)                       { CloseBasket(b[k], "TP_DINHEIRO", cur, mny); continue; }

      bool closing = false;
      if(!InpUseTrailing)
        {
         if(cur >= tg) { CloseBasket(b[k], lv > 0 ? "ALVO_RECOVERY" : "ALVO_MINIMO", cur, mny); closing = true; }
        }
      else if(peak >= tg + InpArmPts)
        {
         double floorPts = MathMax((double)tg, peak - InpTrailPts);
         if(cur <= floorPts + InpExitBufferPts)
           {
            CloseBasket(b[k], StringFormat("%s pico=%.0f piso=%.0f nivel=%d", lv > 0 ? "RECUO_RECOVERY" : "RECUO_COLADO", peak, floorPts, lv), cur, mny);
            closing = true;
           }
        }
      if(!closing) TryRecovery(b[k], mod);
     }
  }

//====================================================================
// TENDENCIA (horarios iguais) - so barras M1 fechadas
//====================================================================
int TrendDir(double &movePts, string &desc)
  {
   movePts = 0;
   if(InpTrendMethod == H85_TR_MOMENTUM)
     {
      int n = MathMax(1, InpTrendLookbackMin);
      double c[];
      ArraySetAsSeries(c, true);
      if(CopyClose(_Symbol, PERIOD_M1, 1, n + 1, c) < n + 1) { desc = "sem barras M1 suficientes"; return 0; }
      movePts = (c[0] - c[n]) / g_point;
      desc = StringFormat("MOMENTUM %dmin %+.0f pts", n, movePts);
     }
   else if(InpTrendMethod == H85_TR_EMA)
     {
      int need = MathMax(InpEmaSlow, InpEmaFast) * 5 + 10;
      double c[];
      ArraySetAsSeries(c, false);
      if(CopyClose(_Symbol, PERIOD_M1, 1, need, c) < need) { desc = "sem barras M1 suficientes"; return 0; }
      double aF = 2.0 / (InpEmaFast + 1.0), aS = 2.0 / (InpEmaSlow + 1.0);
      double eF = c[0], eS = c[0];
      for(int i = 1; i < need; i++) { eF += aF * (c[i] - eF); eS += aS * (c[i] - eS); }
      movePts = (eF - eS) / g_point;
      desc = StringFormat("EMA %d/%d %+.0f pts", InpEmaFast, InpEmaSlow, movePts);
     }
   else
     {
      double o  = iOpen(_Symbol, PERIOD_D1, 0);
      double c1 = iClose(_Symbol, PERIOD_M1, 1);
      if(o <= 0 || c1 <= 0) { desc = "sem abertura do dia"; return 0; }
      movePts = (c1 - o) / g_point;
      desc = StringFormat("ABERTURA %+.0f pts", movePts);
     }
   if(movePts > InpTrendMinPts)  return 1;
   if(movePts < -InpTrendMinPts) return -1;
   return 0;
  }

//====================================================================
// ENTRADAS
//====================================================================
// motivo definitivo (pula o horario) ou "" se livre
string DefinitiveBlock(const int mod)
  {
   if(mod < g_startMod || mod >= g_endMod) return "FORA_DA_JANELA";
   if(mod >= g_closeMod)                   return "DEPOIS_DO_FECHAMENTO";
   int blk = DayBlock();
   if(blk == 1) return "META_DIARIA_BATIDA";
   if(blk == 2) return "PERDA_DIARIA_BATIDA";
   if(g_netting && CountMine() > 0) return "NETTING_POSICAO_ABERTA";
   if(g_netting && ForeignOnSymbol()) return "NETTING_POSICAO_DE_OUTRO";
   if(InpUseMaxOpen && CountMine() >= InpMaxOpen) return "MAX_POSICOES_ABERTAS";
   return "";
  }

// motivo temporario (tenta de novo dentro da tolerancia) ou "" se livre
string TransientBlock(const int side)
  {
   if(!TerminalInfoInteger(TERMINAL_CONNECTED))       return "TERMINAL_DESCONECTADO";
   if(!TerminalInfoInteger(TERMINAL_TRADE_ALLOWED))   return "ALGO_TRADING_DESLIGADO";
   if(!MQLInfoInteger(MQL_TRADE_ALLOWED))             return "EA_SEM_PERMISSAO";
   if(!AccountInfoInteger(ACCOUNT_TRADE_ALLOWED))     return "CONTA_SEM_NEGOCIACAO";
   long tm = SymbolInfoInteger(_Symbol, SYMBOL_TRADE_MODE);
   if(tm == SYMBOL_TRADE_MODE_DISABLED || tm == SYMBOL_TRADE_MODE_CLOSEONLY) return "SIMBOLO_SEM_NEGOCIACAO";
   if(tm == SYMBOL_TRADE_MODE_LONGONLY && side == 1)  return "SIMBOLO_SO_COMPRA";
   if(tm == SYMBOL_TRADE_MODE_SHORTONLY && side == 0) return "SIMBOLO_SO_VENDA";
   MqlTick tk;
   if(!SymbolInfoTick(_Symbol, tk))                   return "SEM_COTACAO";
   if(tk.bid <= 0 || tk.ask <= 0 || tk.ask <= tk.bid) return "COTACAO_INVALIDA";
   datetime srv = TimeTradeServer() > 0 ? TimeTradeServer() : TimeCurrent();
   if(srv - tk.time > InpMaxQuoteAgeSec)              return "COTACAO_ANTIGA";
   if(InpUseMaxSpread && (tk.ask - tk.bid) / g_point > InpMaxSpreadPts) return "SPREAD_ALTO";
   return "";
  }

bool RcOk(const uint rc)    { return rc == TRADE_RETCODE_DONE || rc == TRADE_RETCODE_DONE_PARTIAL || rc == TRADE_RETCODE_PLACED; }
bool RcRetry(const uint rc) { return rc == TRADE_RETCODE_REQUOTE || rc == TRADE_RETCODE_PRICE_CHANGED || rc == TRADE_RETCODE_PRICE_OFF ||
                                     rc == TRADE_RETCODE_CONNECTION || rc == TRADE_RETCODE_TOO_MANY_REQUESTS || rc == TRADE_RETCODE_REJECT; }
bool RcAmbig(const uint rc) { return rc == TRADE_RETCODE_TIMEOUT || rc == TRADE_RETCODE_ERROR; }

void SendEntry(const int i)
  {
   string why = TransientBlock(g_s[i].side);
   if(why != "")
     {
      if(why != g_s[i].why && InpLogBlocks) Ev("ENTRY_BLOCKED", i, 0, 0, 0, 0, why, 0, "tenta de novo dentro da tolerancia");
      g_s[i].why = why;
      return;
     }

   bool   buy = g_s[i].side == 0;
   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   double px  = buy ? ask : bid;
   double sl  = 0;
   if(InpUseStopLoss && InpSLUsePoints && InpSLServerSide)
      sl = NormPrice(buy ? px - InpSLPoints * g_point : px + InpSLPoints * g_point);
   string cmt = InpComment + " " + g_s[i].hhmm + (buy ? "C" : "V");

   SetSlotState(i, ST_ENVIANDO);   // gravado ANTES do envio: reinicio nunca reenvia
   Ev("ORDER_REQUESTED", i, 0, px, 0, 0, g_s[i].trend == "" ? "HORARIO_UNICO" : g_s[i].trend, 0,
      StringFormat("vol=%.0f sl=%s", InpContracts, DoubleToString(sl, _Digits)));

   bool ok = buy ? g_trade.Buy(InpContracts, _Symbol, px, sl, 0, cmt)
                 : g_trade.Sell(InpContracts, _Symbol, px, sl, 0, cmt);
   uint  rc  = g_trade.ResultRetcode();
   ulong ord = g_trade.ResultOrder();

   if(ok && RcOk(rc))
     {
      SetSlotState(i, ST_ENVIADO);
      if(ord > 0) GSet("P" + IntegerToString((long)ord) + "_TG", g_s[i].target);
      g_s[i].why = "ordem " + IntegerToString((long)ord);
      Ev("ORDER_OK", i, ord, g_trade.ResultPrice(), 0, 0, "ENVIADA", rc, g_trade.ResultRetcodeDescription());
      g_dirty = true;
      return;
     }
   if(RcRetry(rc))
     {
      SetSlotState(i, ST_PENDENTE);   // nada executado: pode tentar de novo dentro da tolerancia
      g_s[i].why = "retcode " + IntegerToString(rc);
      Ev("ORDER_RETRY", i, ord, 0, 0, 0, "NAO_EXECUTADA", rc, g_trade.ResultRetcodeDescription());
      return;
     }
   if(RcAmbig(rc) || (ok && rc == 0))
     {
      SetSlotState(i, ST_AMBIGUO);
      if(ord > 0) GSet("P" + IntegerToString((long)ord) + "_TG", g_s[i].target);
      g_s[i].why = "resultado ambiguo";
      Ev("ORDER_AMBIGUOUS", i, ord, 0, 0, 0, "SEM_REENVIO", rc, g_trade.ResultRetcodeDescription());
      return;
     }
   SetSlotState(i, ST_REJEITADO);
   g_s[i].why = "rejeitada rc " + IntegerToString(rc);
   Ev("ORDER_REJECTED", i, ord, 0, 0, 0, "REJEITADA", rc,
      g_trade.ResultRetcodeDescription() + " err=" + IntegerToString(GetLastError()));
  }

// grupo = todos os slots ativos com o mesmo minuto
void ProcessGroup(const int gm, const int sec, const int mod)
  {
   int idx[];
   int n = 0;
   bool anyPend = false;
   for(int i = 0; i < H85_NSLOTS; i++)
     {
      if(!g_s[i].on || g_s[i].mod != gm) continue;
      ArrayResize(idx, n + 1); idx[n++] = i;
      int st = SlotState(i);
      if(st == ST_ENVIANDO)
        {
         // reinicio no meio de um envio: nao reenvia
         SetSlotState(i, ST_AMBIGUO);
         Ev("ORDER_AMBIGUOUS", i, 0, 0, 0, 0, "REINICIO_DURANTE_ENVIO", 0, "sem reenvio");
         continue;
        }
      if(st == ST_PENDENTE) anyPend = true;
     }
   if(n == 0 || !anyPend) return;

   // horario ja passou (ou passou da tolerancia): nunca entra atrasado
   if(mod > gm || (mod == gm && sec > InpEntryTolSec))
     {
      for(int k = 0; k < n; k++)
        {
         int i = idx[k];
         if(SlotState(i) != ST_PENDENTE) continue;
         SetSlotState(i, ST_EXPIRADO);
         string w = g_s[i].why == "" ? "EA sem rodar no horario" : g_s[i].why;
         Ev("SKIPPED_EXPIRED", i, 0, 0, 0, 0, "PASSOU_DA_TOLERANCIA", 0, w);
        }
      return;
     }
   if(mod != gm) return;   // ainda nao chegou

   // bloqueio definitivo: pula todos do grupo
   string def = DefinitiveBlock(mod);
   if(def != "")
     {
      for(int k = 0; k < n; k++)
        {
         int i = idx[k];
         if(SlotState(i) != ST_PENDENTE) continue;
         SetSlotState(i, ST_PULADO);
         g_s[i].why = def;
         Ev("SKIPPED", i, 0, 0, 0, 0, def, 0, "");
        }
      return;
     }

   // um slot so: executa
   int chosen = -1;
   int pendCount = 0;
   for(int k = 0; k < n; k++) if(SlotState(idx[k]) == ST_PENDENTE) { pendCount++; chosen = idx[k]; }
   if(n == 1)
     {
      if(chosen >= 0) SendEntry(chosen);
      return;
     }

   // varios slots no mesmo minuto: ja houve escolha? (retentativa dentro da tolerancia)
   if(pendCount == 1)
     {
      bool decided = false;
      for(int k = 0; k < n; k++) if(SlotState(idx[k]) == ST_NAO_ESCOLHIDO) decided = true;
      if(decided) { SendEntry(chosen); return; }
     }

   // cotacao/conexao antes de decidir: sem pregao nao ha decisao (tenta de novo na tolerancia)
   string tb = TransientBlock(-1);
   if(tb != "")
     {
      for(int k = 0; k < n; k++)
        {
         int i = idx[k];
         if(tb != g_s[i].why && InpLogBlocks) Ev("ENTRY_BLOCKED", i, 0, 0, 0, 0, tb, 0, "tendencia ainda nao decidida");
         g_s[i].why = tb;
        }
      return;
     }

   double mv = 0; string desc = "";
   int dir = TrendDir(mv, desc);
   int wantSide = -1;
   if(dir > 0) wantSide = 0;
   else if(dir < 0) wantSide = 1;
   else if(InpTrendNeutral == H85_NEU_COMPRA) wantSide = 0;
   else if(InpTrendNeutral == H85_NEU_VENDA)  wantSide = 1;

   chosen = -1;
   if(wantSide >= 0)
      for(int k = 0; k < n; k++)
         if(g_s[idx[k]].side == wantSide && SlotState(idx[k]) == ST_PENDENTE) { chosen = idx[k]; break; }

   string decision = desc + (dir == 0 ? " (neutra)" : "") + " -> " + (wantSide < 0 ? "PULAR" : SideStr(wantSide));
   for(int k = 0; k < n; k++)
     {
      int i = idx[k];
      g_s[i].trend = decision;
      if(i == chosen || SlotState(i) != ST_PENDENTE) continue;
      SetSlotState(i, chosen >= 0 ? ST_NAO_ESCOLHIDO : ST_PULADO);
      g_s[i].why = chosen >= 0 ? "tendencia escolheu " + SideStr(g_s[chosen].side) : "tendencia neutra";
      Ev(chosen >= 0 ? "TREND_NOT_CHOSEN" : "SKIPPED_TREND", i, 0, 0, mv, 0, decision, 0, "");
     }
   if(chosen >= 0)
     {
      Ev("TREND_CHOSEN", chosen, 0, 0, mv, 0, decision, 0, "");
      SendEntry(chosen);
     }
  }

void ProcessSchedule()
  {
   datetime now = NowSched();
   int mod = ModOf(now), sec = SecOf(now);
   int done[];
   int nd = 0;
   for(int i = 0; i < H85_NSLOTS; i++)
     {
      if(!g_s[i].on) continue;
      bool seen = false;
      for(int k = 0; k < nd; k++) if(done[k] == g_s[i].mod) { seen = true; break; }
      if(seen) continue;
      ArrayResize(done, nd + 1); done[nd++] = g_s[i].mod;
      ProcessGroup(g_s[i].mod, sec, mod);
     }
  }

//====================================================================
// VIRADA DO DIA / LIMPEZA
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
      if(StringSubstr(rest, 0, 1) == "P")
        {
         int us = StringFind(rest, "_");
         long id = (long)StringToInteger(StringSubstr(rest, 1, us - 1));
         if(!PositionIdExists(id) && g_dayKey > 0)
           {
            // so apaga alvo/pico de posicoes que ja nao existem e nao sao de hoje
            // (ordem enviada hoje pode ainda nao ter virado posicao)
            datetime gt = GlobalVariableTime(nm);
            if(DayKeyOf(gt + InpClockOffsetMin * 60) < g_dayKey) GlobalVariableDel(nm);
           }
         continue;
        }
      if(StringLen(rest) >= 8 && StringSubstr(rest, 0, 8) != today) GlobalVariableDel(nm);
     }
  }

void CheckDayRoll()
  {
   int dk = DayKeyOf(NowSched());
   if(dk == g_dayKey) return;
   int old = g_dayKey;
   g_dayKey = dk;
   for(int i = 0; i < H85_NSLOTS; i++) { g_s[i].why = ""; g_s[i].trend = ""; }
   ArrayResize(g_ct, 0);
   g_dirty = true;
   ComputeCloseMod();
   if(!g_tester) CleanupGV(false);
   Ev("DAY_ROLL", -1, 0, 0, 0, 0, StringFormat("%d -> %d", old, dk), 0,
      "fechamento do dia " + ModStr(g_closeMod));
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

   double real = RealizedToday(), flt = FloatingNow();
   int blk = DayBlock();
   string estado = "OPERANDO";
   if(mod >= g_closeMod) estado = "PREGAO ENCERRADO (" + ModStr(g_closeMod) + ")";
   else if(blk == 1) estado = "META BATIDA - sem novas entradas";
   else if(blk == 2) estado = "PERDA DIARIA BATIDA - sem novas entradas";
   else if(mod < g_startMod || mod >= g_endMod) estado = "FORA DA JANELA DE ENTRADAS";

   string s = StringFormat("WIN_Horarios85_REC %s | %s | %s | magic %I64d\n", H85_VERSION, _Symbol, g_netting ? "NETTING" : "HEDGING", InpMagic);
   s += StringFormat("Agenda %s | Estado: %s\n", TimeToString(now, TIME_SECONDS), estado);
   s += StringFormat("Dia: realizado R$ %.2f | flutuante R$ %.2f | total R$ %.2f\n", real, flt, real + flt);
   s += StringFormat("Meta: %s | Perda max: %s | Stop: %s | Fecha: %s\n",
                     InpUseDailyTarget ? StringFormat("R$ %.2f", InpDailyTargetMoney) : "desligada",
                     InpUseDailyLoss ? StringFormat("R$ %.2f", InpDailyLossMoney) : "desligada",
                     InpUseStopLoss ? "LIGADO" : "DESLIGADO",
                     ModStr(g_closeMod));
   s += StringFormat("Saida: alvo minimo do horario (piso %d) %s\n", InpMinExitPts,
                     InpUseTrailing ? StringFormat("+ recuo colado %d pts", InpTrailPts) : "fixo");
   s += "---- Agenda de hoje ----\n";
   for(int i = 0; i < H85_NSLOTS; i++)
     {
      if(!g_s[i].on) continue;
      int st = SlotState(i);
      s += StringFormat("%s %-6s alvo %3d  %s%s\n", g_s[i].label, SideStr(g_s[i].side), g_s[i].target, StateStr(st),
                        g_s[i].why != "" && st != ST_ENVIADO ? " (" + g_s[i].why + ")" : "");
      if(g_s[i].trend != "" && (i == 0 || g_s[i].mod != g_s[i - 1].mod || g_s[i - 1].trend == ""))
         s += "      tendencia: " + g_s[i].trend + "\n";
     }
   s += "---- Cestas (horario + recovery) ----\n";
   SBasket b[];
   int nb = CollectBaskets(b);
   for(int k = 0; k < nb; k++)
     {
      string key = BK(b[k].tag);
      double avg = BasketAvg(b[k]);
      double cur = CurPts(b[k].buy, avg);
      int    lv  = (int)GGet(key + "_LV", 0);
      int    tg  = (lv > 0) ? InpRecTargetPts : (b[k].slot >= 0 ? g_s[b[k].slot].target : InpMinExitPts);
      tg = MathMax(tg, InpMinExitPts);
      double pk  = GGet(key + "_PK", cur);
      string piso = "nao travado (trava em +" + IntegerToString(tg + InpArmPts) + ")";
      if(InpUseTrailing && pk >= tg + InpArmPts)
         piso = StringFormat("PISO +%.0f", MathMax((double)tg, pk - InpTrailPts));
      if(!InpUseTrailing) piso = "sai em +" + IntegerToString(tg);
      string rec = "";
      if(InpUseRecovery)
        {
         double lp = GGet(key + "_LP", b[k].worst);
         double nxt = b[k].buy ? lp - InpRecStepPts * g_point : lp + InpRecStepPts * g_point;
         rec = lv >= InpRecMaxLevels ? StringFormat(" | recovery %d/%d (no maximo)", lv, InpRecMaxLevels)
                                     : StringFormat(" | recovery %d/%d prox %s (+%.0f ctr)", lv, InpRecMaxLevels,
                                                    DoubleToString(nxt, _Digits), RecVolume(lv + 1));
        }
      s += StringFormat("%s %s %.0f ctr medio %s | %+.0f pts R$ %.2f | pico %+.0f | %s%s\n",
                        b[k].tag, b[k].buy ? "C" : "V", b[k].vol, DoubleToString(avg, _Digits),
                        cur, MoneyOfPts(cur, b[k].vol), pk, piso, rec);
     }
   if(nb == 0) s += "(nenhuma)\n";
   Comment(s);
  }

//====================================================================
// EVENTOS
//====================================================================
void LoadSlot(const int i, const bool on, const string hora, const ENUM_H85_SIDE lado, const int alvo)
  {
   g_s[i].on = on;
   g_s[i].side = (int)lado;
   g_s[i].target = alvo;
   g_s[i].label = hora;
   g_s[i].hhmm = StringSubstr(hora, 0, 2) + StringSubstr(hora, 3, 2);
   g_s[i].why = "";
   g_s[i].trend = "";
   g_s[i].mod = -1;
  }

int OnInit()
  {
   g_tester = (bool)MQLInfoInteger(MQL_TESTER);
   LoadSlot(0, InpS1On, InpS1Hora, InpS1Lado, InpS1Alvo);
   LoadSlot(1, InpS2On, InpS2Hora, InpS2Lado, InpS2Alvo);
   LoadSlot(2, InpS3On, InpS3Hora, InpS3Lado, InpS3Alvo);
   LoadSlot(3, InpS4On, InpS4Hora, InpS4Lado, InpS4Alvo);
   LoadSlot(4, InpS5On, InpS5Hora, InpS5Lado, InpS5Alvo);
   LoadSlot(5, InpS6On, InpS6Hora, InpS6Lado, InpS6Alvo);
   LoadSlot(6, InpS7On, InpS7Hora, InpS7Lado, InpS7Alvo);
   LoadSlot(7, InpS8On, InpS8Hora, InpS8Lado, InpS8Alvo);
   LoadSlot(8, InpS9On, InpS9Hora, InpS9Lado, InpS9Alvo);
   LoadSlot(9, InpS10On, InpS10Hora, InpS10Lado, InpS10Alvo);

   // ---- validacao ----
   string err = "";
   if(!ParseHHMM(InpEntryStart, g_startMod)) err = "InpEntryStart invalido";
   else if(!ParseHHMM(InpEntryEnd, g_endMod)) err = "InpEntryEnd invalido";
   else if(!ParseHHMM(InpCloseTime, g_closeCfg)) err = "InpCloseTime invalido";
   else if(g_endMod <= g_startMod) err = "janela de entradas vazia";
   else if(g_closeCfg <= g_startMod) err = "fechamento antes do inicio das entradas";
   int nOn = 0;
   for(int i = 0; i < H85_NSLOTS && err == ""; i++)
     {
      if(!g_s[i].on) continue;
      nOn++;
      int m = 0;
      if(!ParseHHMM(g_s[i].label, m)) { err = StringFormat("horario [%d] invalido '%s' (use HH:MM)", i + 1, g_s[i].label); break; }
      g_s[i].mod = m;
      if(g_s[i].target <= 0) { err = StringFormat("alvo [%d] deve ser > 0", i + 1); break; }
      if(g_s[i].target < InpMinExitPts)
        {
         PrintFormat("H85 | INIT_WARN | horario [%d] %s alvo %d < piso %d: usando %d",
                     i + 1, g_s[i].label, g_s[i].target, InpMinExitPts, InpMinExitPts);
         g_s[i].target = InpMinExitPts;
        }
      for(int k = 0; k < i; k++)
         if(g_s[k].on && g_s[k].mod == m && g_s[k].side == g_s[i].side)
            err = StringFormat("horario %s %s repetido nos slots [%d] e [%d]", g_s[i].label, SideStr(g_s[i].side), k + 1, i + 1);
     }
   if(err == "" && nOn == 0) err = "nenhum horario ativo";
   if(err == "" && InpMinExitPts <= 0) err = "InpMinExitPts deve ser > 0";
   if(err == "" && InpUseTrailing && InpTrailPts <= 0) err = "InpTrailPts deve ser > 0";
   if(err == "" && InpArmPts < 0) err = "InpArmPts nao pode ser negativo";
   if(err == "" && InpUseJumpFilter && InpMaxJumpPts < 50) err = "InpMaxJumpPts deve ser >= 50";
   if(err == "" && InpUseRecovery && InpRecStepPts < 10) err = "InpRecStepPts deve ser >= 10";
   if(err == "" && InpUseRecovery && InpRecMultiplier < 1.0) err = "InpRecMultiplier deve ser >= 1";
   if(err == "" && InpUseRecovery && InpRecMaxLevels < 1) err = "InpRecMaxLevels deve ser >= 1";
   if(err == "" && InpUseRecovery && InpRecMaxTotalContracts < InpContracts) err = "teto de contratos menor que os contratos por operacao";
   if(err == "" && InpUseRecovery && InpRecTargetPts < InpMinExitPts) err = "alvo do recovery menor que o piso de saida";
   if(err == "" && InpUseRecovery && InpUseJumpFilter && InpMaxJumpPts <= InpRecStepPts)
      err = "InpMaxJumpPts deve ser maior que InpRecStepPts";
   if(err == "" && InpExitBufferPts < 0) err = "InpExitBufferPts nao pode ser negativo";
   if(err == "" && InpUseTrailing && InpArmPts <= InpExitBufferPts) err = "InpArmPts deve ser maior que InpExitBufferPts (senao sai no instante em que trava)";
   if(err == "" && InpUseTrailing && InpTrailPts <= InpExitBufferPts) err = "InpTrailPts deve ser maior que InpExitBufferPts";
   if(err == "" && InpEntryTolSec < 1) err = "InpEntryTolSec deve ser >= 1";
   if(err == "" && InpUseTPPoints && InpTPPoints < InpMinExitPts) err = "TP fixo menor que o piso de saida";
   if(err == "" && InpUseStopLoss && !InpSLUsePoints && !InpSLUseMoney) err = "stop ligado sem pontos nem dinheiro";
   if(err == "" && InpUseStopLoss && InpSLUsePoints && InpSLPoints <= 0) err = "InpSLPoints deve ser > 0";
   if(err == "" && InpUseStopLoss && InpSLUseMoney && InpSLMoney <= 0) err = "InpSLMoney deve ser > 0";
   if(err == "" && InpUseDailyTarget && InpDailyTargetMoney <= 0) err = "meta diaria deve ser > 0";
   if(err == "" && InpUseDailyLoss && InpDailyLossMoney <= 0) err = "perda diaria deve ser > 0";
   if(err == "" && InpUseMaxOpen && InpMaxOpen < 1) err = "InpMaxOpen deve ser >= 1";
   if(err == "" && InpTrendMethod == H85_TR_EMA && (InpEmaFast < 1 || InpEmaSlow <= InpEmaFast)) err = "EMA: lenta deve ser maior que a rapida";

   // ---- simbolo ----
   g_point     = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
   g_tickSize  = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   g_tickValue = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE);
   if(err == "" && (g_point <= 0 || g_tickSize <= 0 || g_tickValue <= 0))
      err = StringFormat("propriedades do simbolo invalidas: point=%g tick=%g valor=%g", g_point, g_tickSize, g_tickValue);
   double vmin = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN), vmax = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
   double vstep = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
   if(err == "" && (InpContracts < vmin || InpContracts > vmax))
      err = StringFormat("contratos %.2f fora de [%.2f, %.2f]", InpContracts, vmin, vmax);
   if(err == "" && vstep > 0 && MathAbs(InpContracts / vstep - MathRound(InpContracts / vstep)) > 1e-8)
      err = StringFormat("contratos %.2f nao e multiplo do passo %.2f", InpContracts, vstep);
   if(err == "" && InpUseTPMoney && InpTPMoney < MoneyOfPts(InpMinExitPts, InpContracts))
      err = StringFormat("TP R$ %.2f menor que o piso de %d pts (R$ %.2f)", InpTPMoney, InpMinExitPts, MoneyOfPts(InpMinExitPts, InpContracts));

   if(err != "")
     {
      PrintFormat("H85 | INIT_ERROR | %s", err);
      return INIT_PARAMETERS_INCORRECT;
     }

   if(StringFind(_Symbol, "WIN") < 0)
      PrintFormat("H85 | INIT_WARN | simbolo %s nao parece WIN; os horarios vieram do estudo do WIN", _Symbol);
   if(StringFind(_Symbol, "$") >= 0)
      PrintFormat("H85 | INIT_WARN | %s e serie continua (nao negociavel em conta real); use o contrato vigente", _Symbol);

   long mm = AccountInfoInteger(ACCOUNT_MARGIN_MODE);
   g_netting = (mm != ACCOUNT_MARGIN_MODE_RETAIL_HEDGING);
   if(g_netting)
      Print("H85 | INIT_WARN | conta NETTING: so uma posicao do EA por vez; horario com posicao aberta e pulado");

   g_pfx = StringFormat("%s%I64d_%s_", g_tester ? "H85T_" : "H85_", InpMagic, _Symbol);
   if(StringLen(g_pfx) > 32) g_pfx = StringSubstr(g_pfx, 0, 32);
   if(g_tester) CleanupGV(true);

   g_trade.SetExpertMagicNumber((ulong)InpMagic);
   g_trade.SetDeviationInPoints((ulong)MathMax(0, InpDeviationPts));
   g_trade.SetTypeFillingBySymbol(_Symbol);
   g_trade.SetAsyncMode(false);
   g_trade.LogLevel(LOG_LEVEL_ERRORS);

   g_dayKey = 0;
   CheckDayRoll();

   PrintFormat("H85 | INIT v%s | %s | point=%g tick=%g valor_tick=%g R$/pt/ctr=%.2f | %s | magic=%I64d",
               H85_VERSION, _Symbol, g_point, g_tickSize, g_tickValue, MoneyOfPts(1, 1),
               g_netting ? "NETTING" : "HEDGING", InpMagic);
   PrintFormat("H85 | INIT_CLOCK | servidor=%s agenda=%s offset=%dmin | entradas %s-%s | fechamento %s (efetivo hoje %s)",
               TimeToString(TimeTradeServer(), TIME_SECONDS), TimeToString(NowSched(), TIME_SECONDS), InpClockOffsetMin,
               InpEntryStart, InpEntryEnd, InpCloseTime, ModStr(g_closeMod));
   for(int i = 0; i < H85_NSLOTS; i++)
      if(g_s[i].on) PrintFormat("H85 | INIT_SLOT [%d] %s %s alvo minimo %d pts", i + 1, g_s[i].label, SideStr(g_s[i].side), g_s[i].target);
   PrintFormat("H85 | INIT_PARAMS | folga saida=%d pts | filtro salto=%s %d pts", InpExitBufferPts,
               InpUseJumpFilter ? "on" : "off", InpMaxJumpPts);
   PrintFormat("H85 | INIT_RECOVERY | %s | passo %d pts | mult %.2f | niveis %d | teto %.0f ctr | alvo medio %d pts | para %d min antes do fechamento",
               InpUseRecovery ? "LIGADO" : "desligado", InpRecStepPts, InpRecMultiplier, InpRecMaxLevels,
               InpRecMaxTotalContracts, InpRecTargetPts, InpRecStopBeforeCloseMin);
   if(InpUseRecovery)
     {
      double tot = InpContracts;
      for(int k = 1; k <= InpRecMaxLevels; k++) tot += RecVolume(k);
      PrintFormat("H85 | RISCO | recovery: ate %.0f contratos por operacao (teto %.0f); a cesta inteira fecha as %s com o resultado que tiver",
                  MathMin(tot, InpRecMaxTotalContracts), InpRecMaxTotalContracts, ModStr(g_closeCfg));
     }
   PrintFormat("H85 | INIT_PARAMS | ctr=%.0f | piso=%d | recuo=%s %d pts arma +%d | TPpts=%s %d | TPR$=%s %.2f | SL=%s pts:%s %d R$:%s %.2f servidor:%s",
               InpContracts, InpMinExitPts, InpUseTrailing ? "on" : "off", InpTrailPts, InpArmPts,
               InpUseTPPoints ? "on" : "off", InpTPPoints, InpUseTPMoney ? "on" : "off", InpTPMoney,
               InpUseStopLoss ? "ON" : "OFF", InpSLUsePoints ? "on" : "off", InpSLPoints, InpSLUseMoney ? "on" : "off", InpSLMoney,
               InpSLServerSide ? "on" : "off");
   PrintFormat("H85 | INIT_PARAMS | meta=%s %.2f flut=%s fecha=%s | perda=%s %.2f fecha=%s | maxpos=%s %d | tendencia=%s look=%d ema=%d/%d min=%d neutro=%s | custo extra=%.2f",
               InpUseDailyTarget ? "on" : "off", InpDailyTargetMoney, InpDailyTargetFloating ? "s" : "n", InpDailyTargetCloseOpen ? "s" : "n",
               InpUseDailyLoss ? "on" : "off", InpDailyLossMoney, InpDailyLossCloseOpen ? "s" : "n",
               InpUseMaxOpen ? "on" : "off", InpMaxOpen, EnumToString(InpTrendMethod), InpTrendLookbackMin, InpEmaFast, InpEmaSlow,
               InpTrendMinPts, EnumToString(InpTrendNeutral), InpExtraCostPerSide);
   if(!InpUseStopLoss)
      Print("H85 | RISCO | stop loss DESLIGADO: posicao exposta ate alvo, meta, limite de perda (se ligado) ou fechamento do pregao");
   Ev("INIT", -1, 0, 0, 0, 0, "v" + H85_VERSION, 0, g_netting ? "NETTING" : "HEDGING");

   EventSetTimer(1);
   return INIT_SUCCEEDED;
  }

void OnDeinit(const int reason)
  {
   EventKillTimer();
   Comment("");
   Ev("DEINIT", -1, 0, 0, 0, 0, IntegerToString(reason), 0, "");
   if(g_tester) CleanupGV(true);
  }

void Work()
  {
   CheckDayRoll();
   ManagePositions();
   ProcessSchedule();
   Panel();
  }

void OnTick()  { Work(); }
void OnTimer() { Work(); }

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
   long   outMs = HistoryDealGetInteger(trans.deal, DEAL_TIME_MSC);   // lido antes de trocar a selecao do historico
   if(entry == DEAL_ENTRY_IN)
     {
      Ev("ENTRY_FILLED", SlotFromComment(cmt), (ulong)pid, price, 0, 0, "DEAL_IN", 0,
         StringFormat("deal=%I64u vol=%.0f", trans.deal, HistoryDealGetDouble(trans.deal, DEAL_VOLUME)));
      return;
     }
   double pr = HistoryDealGetDouble(trans.deal, DEAL_PROFIT) + HistoryDealGetDouble(trans.deal, DEAL_COMMISSION) +
               HistoryDealGetDouble(trans.deal, DEAL_SWAP);
   int k = CtFind((ulong)pid);
   string why = k >= 0 ? g_ct[k].why : "EXTERNO " + EnumToString((ENUM_DEAL_REASON)HistoryDealGetInteger(trans.deal, DEAL_REASON));
   // pontos realizados: preco de saida x preco de abertura da posicao
   double pts = 0;
   long   inMs = 0;
   if(HistorySelectByPosition(pid))
     {
      for(int i = 0; i < HistoryDealsTotal(); i++)
        {
         ulong d = HistoryDealGetTicket(i);
         if(HistoryDealGetInteger(d, DEAL_ENTRY) != DEAL_ENTRY_IN) continue;
         inMs = HistoryDealGetInteger(d, DEAL_TIME_MSC);
         double op = HistoryDealGetDouble(d, DEAL_PRICE);
         bool buy = HistoryDealGetInteger(d, DEAL_TYPE) == DEAL_TYPE_BUY;
         pts = buy ? (price - op) / g_point : (op - price) / g_point;
         cmt = HistoryDealGetString(d, DEAL_COMMENT);   // comentario da entrada identifica o horario
         break;
        }
     }
   // MFE/MAE da CESTA (pontos sobre o preco medio) + resultado desta posicao
   string tag = BasketTag(cmt, pid);
   string key = BK(tag);
   double mfe = GGet(key + "_PK", pts);
   double mae = GGet(key + "_MN", pts);
   long   secs = (inMs > 0 && outMs >= inMs) ? (outMs - inMs) / 1000 : -1;   // -1 = nao foi possivel medir
   Ev("EXIT_CONFIRMED", SlotFromComment(cmt), (ulong)pid, price, pts, pr, why, 0,
      StringFormat("deal=%I64u cesta=%s nivel=%d", trans.deal, tag, (int)GGet(key + "_LV", 0)),
      DoubleToString(mfe, 0), DoubleToString(mae, 0), IntegerToString(secs));
   // cesta encerrada: limpa o estado
   SBasket b[];
   int nb = CollectBaskets(b);
   bool alive = false;
   for(int j = 0; j < nb; j++) if(b[j].tag == tag) alive = true;
   if(!alive)
     {
      string sx[] = {"_PK", "_MN", "_LC", "_LV", "_VS", "_LP", "_CAP"};
      for(int j = 0; j < ArraySize(sx); j++) GDel(key + sx[j]);
     }
  }
//+------------------------------------------------------------------+
