//+------------------------------------------------------------------+
//|                                               LZAuto_Begin.mqh   |
//|  Painel padrao LZ (Modelo 1 ou 2) + CSV padrao LZ para EAs       |
//|  existentes, SEM alterar a logica de negociacao do EA.           |
//|                                                                  |
//|  Como usar (o gerador tools/lzauto/lzauto_apply.py faz isso):    |
//|    1a linha do EA:                                               |
//|       #define LZA_HAS_ONINIT / ONTICK / ONTIMER / ... (os que o  |
//|               EA tiver)                                          |
//|       #define LZA_MODEL2           (opcional; sem ele = Modelo 1) |
//|       #define LZA_MAGIC_EXPR InpMagic  (opcional)                |
//|       #include <LZ/LZAuto_Begin.mqh>                             |
//|    ultima linha do EA:                                           |
//|       #include <LZ/LZAuto_End.mqh>                               |
//|                                                                  |
//|  O que este arquivo faz, por macro (texto), antes do codigo do EA:|
//|   - renomeia OnInit/OnTick/... do EA para LZA_EA_*; o End.mqh    |
//|     define os handlers reais, chama os do EA PRIMEIRO e depois   |
//|     atualiza painel/CSV;                                         |
//|   - OrderSend/OrderSendAsync passam por LZA_OrderSend: registra  |
//|     a ordem e o retcode no CSV de eventos. Unico efeito sobre a  |
//|     negociacao: com o botao PAUSAR ligado, bloqueia a abertura   |
//|     de um NOVO ciclo (sem posicao aberta do EA). Pernas de       |
//|     recuperacao, fechamentos e modificacoes continuam.           |
//|   - Comment() vira no-op e objetos de painel do EA antigo        |
//|     (OBJ_LABEL, OBJ_RECTANGLE_LABEL, OBJ_BUTTON, OBJ_EDIT,       |
//|     OBJ_BITMAP_LABEL) nao sao criados: o painel novo substitui o |
//|     antigo. Desenhos no grafico (setas, linhas, retangulos de    |
//|     preco/tempo) continuam. #define LZA_KEEP_OLD_PANEL desliga.  |
//|  Somente ASCII.                                                  |
//+------------------------------------------------------------------+
#ifndef LZ_AUTO_BEGIN_MQH
#define LZ_AUTO_BEGIN_MQH

#define LZA_SCHEMA "LZA-1.0"

//==================================================================
// Estado compartilhado (lido/escrito pelo wrapper e pelo End.mqh)
//==================================================================
bool     g_lza_paused    = false;   // pausa do painel (so novas entradas)
bool     g_lza_csvOn     = false;   // CSV de eventos/trades ativo
bool     g_lza_started   = false;
long     g_lza_magic     = -1;      // magic do EA (input detectado ou aprendido)
long     g_lza_learned   = -1;      // magic visto na 1a ordem enviada
int      g_lza_sent      = 0;       // ordens aceitas hoje
int      g_lza_fail      = 0;       // ordens recusadas hoje
int      g_lza_blocked   = 0;       // entradas bloqueadas pela pausa hoje
uint     g_lza_lastRet   = 0;
datetime g_lza_lastRetT  = 0;
string   g_lza_name      = "";
string   g_lza_ver       = "";
string   g_lza_dir       = "";
double   g_lza_dayNet    = 0.0;
long     g_lza_evtSeq    = 0;
int      g_lza_hEvt      = INVALID_HANDLE;
string   g_lza_evtFile   = "";

//--- o que o EA escreve para o usuario (Comment e painel antigo), mostrado
//    no bloco "O EA DIZ" do painel novo
string   g_lza_cmt       = "";
#define  LZA_LBL_MAX 160
string   g_lza_lblN[LZA_LBL_MAX];
string   g_lza_lblT[LZA_LBL_MAX];
int      g_lza_lblX[LZA_LBL_MAX];
int      g_lza_lblY[LZA_LBL_MAX];
datetime g_lza_lblAt[LZA_LBL_MAX];
int      g_lza_lblCnt    = 0;

//--- condicoes proprias do EA (opcional): o EA define LZA_HAS_WAIT e a
//    funcao void LZA_EA_Wait(), que chama LZA_WaitSide/LZA_WaitRow/LZA_WaitFoot
#define  LZA_W_OK    0
#define  LZA_W_MISS  1
#define  LZA_W_BLOCK 2
#define  LZA_W_INFO  3
int      g_lza_wN = 0, g_lza_wFN = 0;
int      g_lza_wS[8];
string   g_lza_wK[8], g_lza_wV[8], g_lza_wF[4];
string   g_lza_wSide = "";
int      g_lza_wSideTone = 0;   // 0 neutro, 1 compra/ok, -1 venda/alerta
void LZA_WaitSide(const string side, const int tone = 0) { g_lza_wSide = side; g_lza_wSideTone = tone; }
void LZA_WaitRow(const int st, const string k, const string v)
{
   if(g_lza_wN >= 8) return;
   g_lza_wS[g_lza_wN] = st; g_lza_wK[g_lza_wN] = k; g_lza_wV[g_lza_wN] = v; g_lza_wN++;
}
void LZA_WaitFoot(const string t)
{
   if(g_lza_wFN >= 4 || t == "") return;
   g_lza_wF[g_lza_wFN++] = t;
}

//==================================================================
// Utilitarios de texto/CSV
//==================================================================
string LZA_Ts(const datetime t)
{
   if(t <= 0) return "";
   string s = TimeToString(t, TIME_DATE | TIME_SECONDS);   // YYYY.MM.DD HH:MM:SS
   StringReplace(s, ".", "-");
   return s;
}

string LZA_Esc(string s)
{
   StringReplace(s, ";", ",");
   StringReplace(s, "\r", " ");
   StringReplace(s, "\n", " ");
   StringReplace(s, "\"", "'");
   return s;
}

string LZA_Px(const double v)
{
   if(v == 0.0) return "";
   return DoubleToString(v, (int)SymbolInfoInteger(_Symbol, SYMBOL_DIGITS));
}

string LZA_Num(const double v, const int dg) { return DoubleToString(v, dg); }

string LZA_RetDesc(const uint r)
{
   switch(r)
   {
      case 0:     return "";
      case 10004: return "REQUOTE";
      case 10006: return "REJECT";
      case 10007: return "CANCEL";
      case 10008: return "PLACED";
      case 10009: return "DONE";
      case 10010: return "DONE_PARTIAL";
      case 10011: return "ERROR";
      case 10012: return "TIMEOUT";
      case 10013: return "INVALID";
      case 10014: return "INVALID_VOLUME";
      case 10015: return "INVALID_PRICE";
      case 10016: return "INVALID_STOPS";
      case 10017: return "TRADE_DISABLED";
      case 10018: return "MARKET_CLOSED";
      case 10019: return "NO_MONEY";
      case 10020: return "PRICE_CHANGED";
      case 10021: return "PRICE_OFF";
      case 10022: return "INVALID_EXPIRATION";
      case 10023: return "ORDER_CHANGED";
      case 10024: return "TOO_MANY_REQUESTS";
      case 10025: return "NO_CHANGES";
      case 10026: return "SERVER_DISABLES_AT";
      case 10027: return "CLIENT_DISABLES_AT";
      case 10028: return "LOCKED";
      case 10029: return "FROZEN";
      case 10030: return "INVALID_FILL";
      case 10031: return "CONNECTION";
      case 10032: return "ONLY_REAL";
      case 10033: return "LIMIT_ORDERS";
      case 10034: return "LIMIT_VOLUME";
      case 10035: return "INVALID_ORDER";
      case 10036: return "POSITION_CLOSED";
      case 10038: return "INVALID_CLOSE_VOLUME";
      case 10039: return "CLOSE_ORDER_EXIST";
      case 10040: return "LIMIT_POSITIONS";
      case 10041: return "REJECT_CANCEL";
      case 10042: return "LONG_ONLY";
      case 10043: return "SHORT_ONLY";
      case 10044: return "CLOSE_ONLY";
      case 10045: return "FIFO_CLOSE";
   }
   return "RET_" + IntegerToString((long)r);
}

bool LZA_MagicOk(const long mg)
{
   if(g_lza_magic < 0) return true;
   return mg == g_lza_magic;
}

//--- posicoes do EA neste simbolo
int LZA_OwnPositions(double &vol, double &flt)
{
   int n = 0; vol = 0; flt = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong tk = PositionGetTicket(i);
      if(tk == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if(!LZA_MagicOk(PositionGetInteger(POSITION_MAGIC))) continue;
      n++;
      vol += PositionGetDouble(POSITION_VOLUME);
      flt += PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP);
   }
   return n;
}

//==================================================================
// CSV de EVENTOS  (MQL5/Files/LZTrading/<EA>/events/<EA>_events_YYYY-MM.csv)
//==================================================================
#define LZA_EXEC_EMPTY ";;;;;;;;;;;;;"   // 14 colunas de execucao vazias

string LZA_EvtHeader()
{
   return "schema_version;timestamp_utc;server_time;local_time;ea_name;ea_version;symbol;timeframe;magic;"
          "account_currency;broker;event_id;event_type;severity;state;reason_code;reason_detail;"
          "bid;ask;spread_points;balance;equity;position_count;position_volume;floating_money;daily_net;"
          "request_action;order_type;requested_volume;request_price;request_sl;request_tp;deviation_points;"
          "retcode;retcode_description;order_id;deal_id;execution_price;executed_volume;latency_ms";
}

bool LZA_EvtOpen()
{
   if(g_lza_dir == "") return false;
   MqlDateTime t; TimeToStruct(TimeTradeServer(), t);
   string f = StringFormat("%s\\events\\%s_events_%04d-%02d.csv", g_lza_dir, g_lza_name, t.year, t.mon);
   if(f == g_lza_evtFile && g_lza_hEvt != INVALID_HANDLE) return true;
   if(g_lza_hEvt != INVALID_HANDLE) { FileClose(g_lza_hEvt); g_lza_hEvt = INVALID_HANDLE; }
   int h = FileOpen(f, FILE_READ | FILE_WRITE | FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_TXT | FILE_ANSI);
   if(h == INVALID_HANDLE)
   {
      PrintFormat("%s | EVENT=LZA_CSV_OPEN_FAIL | File=%s | Err=%d", g_lza_name, f, GetLastError());
      return false;
   }
   FileSeek(h, 0, SEEK_END);
   if(FileTell(h) == 0) FileWriteString(h, LZA_EvtHeader() + "\r\n");
   g_lza_hEvt = h; g_lza_evtFile = f;
   return true;
}

void LZA_EvtClose()
{
   if(g_lza_hEvt != INVALID_HANDLE) { FileClose(g_lza_hEvt); g_lza_hEvt = INVALID_HANDLE; }
   g_lza_evtFile = "";
}

//--- exec: 14 colunas de execucao ja formatadas (ou LZA_EXEC_EMPTY)
void LZA_Evt(const string type, const string sev, const string state, const string code,
             const string detail, const string exec = LZA_EXEC_EMPTY)
{
   if(!g_lza_csvOn) return;
   if(!LZA_EvtOpen()) return;
   MqlTick tk; ZeroMemory(tk); SymbolInfoTick(_Symbol, tk);
   double pt = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
   double vol, flt; int n = LZA_OwnPositions(vol, flt);
   g_lza_evtSeq++;
   string row = LZA_SCHEMA + ";" + LZA_Ts(TimeGMT()) + ";" + LZA_Ts(TimeTradeServer()) + ";" + LZA_Ts(TimeLocal()) + ";" +
                LZA_Esc(g_lza_name) + ";" + LZA_Esc(g_lza_ver) + ";" + _Symbol + ";" + StringSubstr(EnumToString((ENUM_TIMEFRAMES)_Period), 7) + ";" +
                (g_lza_magic < 0 ? "" : IntegerToString(g_lza_magic)) + ";" +
                AccountInfoString(ACCOUNT_CURRENCY) + ";" + LZA_Esc(AccountInfoString(ACCOUNT_COMPANY)) + ";" +
                IntegerToString(g_lza_evtSeq) + ";" + type + ";" + sev + ";" + state + ";" + code + ";" + LZA_Esc(detail) + ";" +
                LZA_Px(tk.bid) + ";" + LZA_Px(tk.ask) + ";" +
                (pt > 0 && tk.ask > 0 && tk.bid > 0 ? IntegerToString((long)MathRound((tk.ask - tk.bid) / pt)) : "") + ";" +
                LZA_Num(AccountInfoDouble(ACCOUNT_BALANCE), 2) + ";" + LZA_Num(AccountInfoDouble(ACCOUNT_EQUITY), 2) + ";" +
                IntegerToString(n) + ";" + LZA_Num(vol, 2) + ";" + LZA_Num(flt, 2) + ";" + LZA_Num(g_lza_dayNet, 2) + ";" +
                exec;
   FileWriteString(g_lza_hEvt, row + "\r\n");
   FileFlush(g_lza_hEvt);
}

//==================================================================
// 1) Comment() -> no-op  (o painel novo substitui o painel por Comment)
//==================================================================
void LZA_RealCommentClear() { Comment(""); }

#ifndef LZA_KEEP_OLD_PANEL
template<typename T1> void LZA_Comment(T1 a1) { string s = ""; s += (string)a1; g_lza_cmt = s; }
template<typename T1, typename T2> void LZA_Comment(T1 a1, T2 a2) { string s = ""; s += (string)a1; s += (string)a2; g_lza_cmt = s; }
template<typename T1, typename T2, typename T3> void LZA_Comment(T1 a1, T2 a2, T3 a3) { string s = ""; s += (string)a1; s += (string)a2; s += (string)a3; g_lza_cmt = s; }
template<typename T1, typename T2, typename T3, typename T4> void LZA_Comment(T1 a1, T2 a2, T3 a3, T4 a4) { string s = ""; s += (string)a1; s += (string)a2; s += (string)a3; s += (string)a4; g_lza_cmt = s; }
template<typename T1, typename T2, typename T3, typename T4, typename T5> void LZA_Comment(T1 a1, T2 a2, T3 a3, T4 a4, T5 a5) { string s = ""; s += (string)a1; s += (string)a2; s += (string)a3; s += (string)a4; s += (string)a5; g_lza_cmt = s; }
template<typename T1, typename T2, typename T3, typename T4, typename T5, typename T6> void LZA_Comment(T1 a1, T2 a2, T3 a3, T4 a4, T5 a5, T6 a6) { string s = ""; s += (string)a1; s += (string)a2; s += (string)a3; s += (string)a4; s += (string)a5; s += (string)a6; g_lza_cmt = s; }
template<typename T1, typename T2, typename T3, typename T4, typename T5, typename T6, typename T7> void LZA_Comment(T1 a1, T2 a2, T3 a3, T4 a4, T5 a5, T6 a6, T7 a7) { string s = ""; s += (string)a1; s += (string)a2; s += (string)a3; s += (string)a4; s += (string)a5; s += (string)a6; s += (string)a7; g_lza_cmt = s; }
template<typename T1, typename T2, typename T3, typename T4, typename T5, typename T6, typename T7, typename T8> void LZA_Comment(T1 a1, T2 a2, T3 a3, T4 a4, T5 a5, T6 a6, T7 a7, T8 a8) { string s = ""; s += (string)a1; s += (string)a2; s += (string)a3; s += (string)a4; s += (string)a5; s += (string)a6; s += (string)a7; s += (string)a8; g_lza_cmt = s; }
template<typename T1, typename T2, typename T3, typename T4, typename T5, typename T6, typename T7, typename T8, typename T9> void LZA_Comment(T1 a1, T2 a2, T3 a3, T4 a4, T5 a5, T6 a6, T7 a7, T8 a8, T9 a9) { string s = ""; s += (string)a1; s += (string)a2; s += (string)a3; s += (string)a4; s += (string)a5; s += (string)a6; s += (string)a7; s += (string)a8; s += (string)a9; g_lza_cmt = s; }
template<typename T1, typename T2, typename T3, typename T4, typename T5, typename T6, typename T7, typename T8, typename T9, typename T10> void LZA_Comment(T1 a1, T2 a2, T3 a3, T4 a4, T5 a5, T6 a6, T7 a7, T8 a8, T9 a9, T10 a10) { string s = ""; s += (string)a1; s += (string)a2; s += (string)a3; s += (string)a4; s += (string)a5; s += (string)a6; s += (string)a7; s += (string)a8; s += (string)a9; s += (string)a10; g_lza_cmt = s; }
template<typename T1, typename T2, typename T3, typename T4, typename T5, typename T6, typename T7, typename T8, typename T9, typename T10, typename T11> void LZA_Comment(T1 a1, T2 a2, T3 a3, T4 a4, T5 a5, T6 a6, T7 a7, T8 a8, T9 a9, T10 a10, T11 a11) { string s = ""; s += (string)a1; s += (string)a2; s += (string)a3; s += (string)a4; s += (string)a5; s += (string)a6; s += (string)a7; s += (string)a8; s += (string)a9; s += (string)a10; s += (string)a11; g_lza_cmt = s; }
template<typename T1, typename T2, typename T3, typename T4, typename T5, typename T6, typename T7, typename T8, typename T9, typename T10, typename T11, typename T12> void LZA_Comment(T1 a1, T2 a2, T3 a3, T4 a4, T5 a5, T6 a6, T7 a7, T8 a8, T9 a9, T10 a10, T11 a11, T12 a12) { string s = ""; s += (string)a1; s += (string)a2; s += (string)a3; s += (string)a4; s += (string)a5; s += (string)a6; s += (string)a7; s += (string)a8; s += (string)a9; s += (string)a10; s += (string)a11; s += (string)a12; g_lza_cmt = s; }
template<typename T1, typename T2, typename T3, typename T4, typename T5, typename T6, typename T7, typename T8, typename T9, typename T10, typename T11, typename T12, typename T13> void LZA_Comment(T1 a1, T2 a2, T3 a3, T4 a4, T5 a5, T6 a6, T7 a7, T8 a8, T9 a9, T10 a10, T11 a11, T12 a12, T13 a13) { string s = ""; s += (string)a1; s += (string)a2; s += (string)a3; s += (string)a4; s += (string)a5; s += (string)a6; s += (string)a7; s += (string)a8; s += (string)a9; s += (string)a10; s += (string)a11; s += (string)a12; s += (string)a13; g_lza_cmt = s; }
template<typename T1, typename T2, typename T3, typename T4, typename T5, typename T6, typename T7, typename T8, typename T9, typename T10, typename T11, typename T12, typename T13, typename T14> void LZA_Comment(T1 a1, T2 a2, T3 a3, T4 a4, T5 a5, T6 a6, T7 a7, T8 a8, T9 a9, T10 a10, T11 a11, T12 a12, T13 a13, T14 a14) { string s = ""; s += (string)a1; s += (string)a2; s += (string)a3; s += (string)a4; s += (string)a5; s += (string)a6; s += (string)a7; s += (string)a8; s += (string)a9; s += (string)a10; s += (string)a11; s += (string)a12; s += (string)a13; s += (string)a14; g_lza_cmt = s; }
template<typename T1, typename T2, typename T3, typename T4, typename T5, typename T6, typename T7, typename T8, typename T9, typename T10, typename T11, typename T12, typename T13, typename T14, typename T15> void LZA_Comment(T1 a1, T2 a2, T3 a3, T4 a4, T5 a5, T6 a6, T7 a7, T8 a8, T9 a9, T10 a10, T11 a11, T12 a12, T13 a13, T14 a14, T15 a15) { string s = ""; s += (string)a1; s += (string)a2; s += (string)a3; s += (string)a4; s += (string)a5; s += (string)a6; s += (string)a7; s += (string)a8; s += (string)a9; s += (string)a10; s += (string)a11; s += (string)a12; s += (string)a13; s += (string)a14; s += (string)a15; g_lza_cmt = s; }
template<typename T1, typename T2, typename T3, typename T4, typename T5, typename T6, typename T7, typename T8, typename T9, typename T10, typename T11, typename T12, typename T13, typename T14, typename T15, typename T16> void LZA_Comment(T1 a1, T2 a2, T3 a3, T4 a4, T5 a5, T6 a6, T7 a7, T8 a8, T9 a9, T10 a10, T11 a11, T12 a12, T13 a13, T14 a14, T15 a15, T16 a16) { string s = ""; s += (string)a1; s += (string)a2; s += (string)a3; s += (string)a4; s += (string)a5; s += (string)a6; s += (string)a7; s += (string)a8; s += (string)a9; s += (string)a10; s += (string)a11; s += (string)a12; s += (string)a13; s += (string)a14; s += (string)a15; s += (string)a16; g_lza_cmt = s; }
template<typename T1, typename T2, typename T3, typename T4, typename T5, typename T6, typename T7, typename T8, typename T9, typename T10, typename T11, typename T12, typename T13, typename T14, typename T15, typename T16, typename T17> void LZA_Comment(T1 a1, T2 a2, T3 a3, T4 a4, T5 a5, T6 a6, T7 a7, T8 a8, T9 a9, T10 a10, T11 a11, T12 a12, T13 a13, T14 a14, T15 a15, T16 a16, T17 a17) { string s = ""; s += (string)a1; s += (string)a2; s += (string)a3; s += (string)a4; s += (string)a5; s += (string)a6; s += (string)a7; s += (string)a8; s += (string)a9; s += (string)a10; s += (string)a11; s += (string)a12; s += (string)a13; s += (string)a14; s += (string)a15; s += (string)a16; s += (string)a17; g_lza_cmt = s; }
template<typename T1, typename T2, typename T3, typename T4, typename T5, typename T6, typename T7, typename T8, typename T9, typename T10, typename T11, typename T12, typename T13, typename T14, typename T15, typename T16, typename T17, typename T18> void LZA_Comment(T1 a1, T2 a2, T3 a3, T4 a4, T5 a5, T6 a6, T7 a7, T8 a8, T9 a9, T10 a10, T11 a11, T12 a12, T13 a13, T14 a14, T15 a15, T16 a16, T17 a17, T18 a18) { string s = ""; s += (string)a1; s += (string)a2; s += (string)a3; s += (string)a4; s += (string)a5; s += (string)a6; s += (string)a7; s += (string)a8; s += (string)a9; s += (string)a10; s += (string)a11; s += (string)a12; s += (string)a13; s += (string)a14; s += (string)a15; s += (string)a16; s += (string)a17; s += (string)a18; g_lza_cmt = s; }
template<typename T1, typename T2, typename T3, typename T4, typename T5, typename T6, typename T7, typename T8, typename T9, typename T10, typename T11, typename T12, typename T13, typename T14, typename T15, typename T16, typename T17, typename T18, typename T19> void LZA_Comment(T1 a1, T2 a2, T3 a3, T4 a4, T5 a5, T6 a6, T7 a7, T8 a8, T9 a9, T10 a10, T11 a11, T12 a12, T13 a13, T14 a14, T15 a15, T16 a16, T17 a17, T18 a18, T19 a19) { string s = ""; s += (string)a1; s += (string)a2; s += (string)a3; s += (string)a4; s += (string)a5; s += (string)a6; s += (string)a7; s += (string)a8; s += (string)a9; s += (string)a10; s += (string)a11; s += (string)a12; s += (string)a13; s += (string)a14; s += (string)a15; s += (string)a16; s += (string)a17; s += (string)a18; s += (string)a19; g_lza_cmt = s; }
template<typename T1, typename T2, typename T3, typename T4, typename T5, typename T6, typename T7, typename T8, typename T9, typename T10, typename T11, typename T12, typename T13, typename T14, typename T15, typename T16, typename T17, typename T18, typename T19, typename T20> void LZA_Comment(T1 a1, T2 a2, T3 a3, T4 a4, T5 a5, T6 a6, T7 a7, T8 a8, T9 a9, T10 a10, T11 a11, T12 a12, T13 a13, T14 a14, T15 a15, T16 a16, T17 a17, T18 a18, T19 a19, T20 a20) { string s = ""; s += (string)a1; s += (string)a2; s += (string)a3; s += (string)a4; s += (string)a5; s += (string)a6; s += (string)a7; s += (string)a8; s += (string)a9; s += (string)a10; s += (string)a11; s += (string)a12; s += (string)a13; s += (string)a14; s += (string)a15; s += (string)a16; s += (string)a17; s += (string)a18; s += (string)a19; s += (string)a20; g_lza_cmt = s; }
template<typename T1, typename T2, typename T3, typename T4, typename T5, typename T6, typename T7, typename T8, typename T9, typename T10, typename T11, typename T12, typename T13, typename T14, typename T15, typename T16, typename T17, typename T18, typename T19, typename T20, typename T21> void LZA_Comment(T1 a1, T2 a2, T3 a3, T4 a4, T5 a5, T6 a6, T7 a7, T8 a8, T9 a9, T10 a10, T11 a11, T12 a12, T13 a13, T14 a14, T15 a15, T16 a16, T17 a17, T18 a18, T19 a19, T20 a20, T21 a21) { string s = ""; s += (string)a1; s += (string)a2; s += (string)a3; s += (string)a4; s += (string)a5; s += (string)a6; s += (string)a7; s += (string)a8; s += (string)a9; s += (string)a10; s += (string)a11; s += (string)a12; s += (string)a13; s += (string)a14; s += (string)a15; s += (string)a16; s += (string)a17; s += (string)a18; s += (string)a19; s += (string)a20; s += (string)a21; g_lza_cmt = s; }
template<typename T1, typename T2, typename T3, typename T4, typename T5, typename T6, typename T7, typename T8, typename T9, typename T10, typename T11, typename T12, typename T13, typename T14, typename T15, typename T16, typename T17, typename T18, typename T19, typename T20, typename T21, typename T22> void LZA_Comment(T1 a1, T2 a2, T3 a3, T4 a4, T5 a5, T6 a6, T7 a7, T8 a8, T9 a9, T10 a10, T11 a11, T12 a12, T13 a13, T14 a14, T15 a15, T16 a16, T17 a17, T18 a18, T19 a19, T20 a20, T21 a21, T22 a22) { string s = ""; s += (string)a1; s += (string)a2; s += (string)a3; s += (string)a4; s += (string)a5; s += (string)a6; s += (string)a7; s += (string)a8; s += (string)a9; s += (string)a10; s += (string)a11; s += (string)a12; s += (string)a13; s += (string)a14; s += (string)a15; s += (string)a16; s += (string)a17; s += (string)a18; s += (string)a19; s += (string)a20; s += (string)a21; s += (string)a22; g_lza_cmt = s; }
template<typename T1, typename T2, typename T3, typename T4, typename T5, typename T6, typename T7, typename T8, typename T9, typename T10, typename T11, typename T12, typename T13, typename T14, typename T15, typename T16, typename T17, typename T18, typename T19, typename T20, typename T21, typename T22, typename T23> void LZA_Comment(T1 a1, T2 a2, T3 a3, T4 a4, T5 a5, T6 a6, T7 a7, T8 a8, T9 a9, T10 a10, T11 a11, T12 a12, T13 a13, T14 a14, T15 a15, T16 a16, T17 a17, T18 a18, T19 a19, T20 a20, T21 a21, T22 a22, T23 a23) { string s = ""; s += (string)a1; s += (string)a2; s += (string)a3; s += (string)a4; s += (string)a5; s += (string)a6; s += (string)a7; s += (string)a8; s += (string)a9; s += (string)a10; s += (string)a11; s += (string)a12; s += (string)a13; s += (string)a14; s += (string)a15; s += (string)a16; s += (string)a17; s += (string)a18; s += (string)a19; s += (string)a20; s += (string)a21; s += (string)a22; s += (string)a23; g_lza_cmt = s; }
template<typename T1, typename T2, typename T3, typename T4, typename T5, typename T6, typename T7, typename T8, typename T9, typename T10, typename T11, typename T12, typename T13, typename T14, typename T15, typename T16, typename T17, typename T18, typename T19, typename T20, typename T21, typename T22, typename T23, typename T24> void LZA_Comment(T1 a1, T2 a2, T3 a3, T4 a4, T5 a5, T6 a6, T7 a7, T8 a8, T9 a9, T10 a10, T11 a11, T12 a12, T13 a13, T14 a14, T15 a15, T16 a16, T17 a17, T18 a18, T19 a19, T20 a20, T21 a21, T22 a22, T23 a23, T24 a24) { string s = ""; s += (string)a1; s += (string)a2; s += (string)a3; s += (string)a4; s += (string)a5; s += (string)a6; s += (string)a7; s += (string)a8; s += (string)a9; s += (string)a10; s += (string)a11; s += (string)a12; s += (string)a13; s += (string)a14; s += (string)a15; s += (string)a16; s += (string)a17; s += (string)a18; s += (string)a19; s += (string)a20; s += (string)a21; s += (string)a22; s += (string)a23; s += (string)a24; g_lza_cmt = s; }
template<typename T1, typename T2, typename T3, typename T4, typename T5, typename T6, typename T7, typename T8, typename T9, typename T10, typename T11, typename T12, typename T13, typename T14, typename T15, typename T16, typename T17, typename T18, typename T19, typename T20, typename T21, typename T22, typename T23, typename T24, typename T25> void LZA_Comment(T1 a1, T2 a2, T3 a3, T4 a4, T5 a5, T6 a6, T7 a7, T8 a8, T9 a9, T10 a10, T11 a11, T12 a12, T13 a13, T14 a14, T15 a15, T16 a16, T17 a17, T18 a18, T19 a19, T20 a20, T21 a21, T22 a22, T23 a23, T24 a24, T25 a25) { string s = ""; s += (string)a1; s += (string)a2; s += (string)a3; s += (string)a4; s += (string)a5; s += (string)a6; s += (string)a7; s += (string)a8; s += (string)a9; s += (string)a10; s += (string)a11; s += (string)a12; s += (string)a13; s += (string)a14; s += (string)a15; s += (string)a16; s += (string)a17; s += (string)a18; s += (string)a19; s += (string)a20; s += (string)a21; s += (string)a22; s += (string)a23; s += (string)a24; s += (string)a25; g_lza_cmt = s; }
template<typename T1, typename T2, typename T3, typename T4, typename T5, typename T6, typename T7, typename T8, typename T9, typename T10, typename T11, typename T12, typename T13, typename T14, typename T15, typename T16, typename T17, typename T18, typename T19, typename T20, typename T21, typename T22, typename T23, typename T24, typename T25, typename T26> void LZA_Comment(T1 a1, T2 a2, T3 a3, T4 a4, T5 a5, T6 a6, T7 a7, T8 a8, T9 a9, T10 a10, T11 a11, T12 a12, T13 a13, T14 a14, T15 a15, T16 a16, T17 a17, T18 a18, T19 a19, T20 a20, T21 a21, T22 a22, T23 a23, T24 a24, T25 a25, T26 a26) { string s = ""; s += (string)a1; s += (string)a2; s += (string)a3; s += (string)a4; s += (string)a5; s += (string)a6; s += (string)a7; s += (string)a8; s += (string)a9; s += (string)a10; s += (string)a11; s += (string)a12; s += (string)a13; s += (string)a14; s += (string)a15; s += (string)a16; s += (string)a17; s += (string)a18; s += (string)a19; s += (string)a20; s += (string)a21; s += (string)a22; s += (string)a23; s += (string)a24; s += (string)a25; s += (string)a26; g_lza_cmt = s; }
template<typename T1, typename T2, typename T3, typename T4, typename T5, typename T6, typename T7, typename T8, typename T9, typename T10, typename T11, typename T12, typename T13, typename T14, typename T15, typename T16, typename T17, typename T18, typename T19, typename T20, typename T21, typename T22, typename T23, typename T24, typename T25, typename T26, typename T27> void LZA_Comment(T1 a1, T2 a2, T3 a3, T4 a4, T5 a5, T6 a6, T7 a7, T8 a8, T9 a9, T10 a10, T11 a11, T12 a12, T13 a13, T14 a14, T15 a15, T16 a16, T17 a17, T18 a18, T19 a19, T20 a20, T21 a21, T22 a22, T23 a23, T24 a24, T25 a25, T26 a26, T27 a27) { string s = ""; s += (string)a1; s += (string)a2; s += (string)a3; s += (string)a4; s += (string)a5; s += (string)a6; s += (string)a7; s += (string)a8; s += (string)a9; s += (string)a10; s += (string)a11; s += (string)a12; s += (string)a13; s += (string)a14; s += (string)a15; s += (string)a16; s += (string)a17; s += (string)a18; s += (string)a19; s += (string)a20; s += (string)a21; s += (string)a22; s += (string)a23; s += (string)a24; s += (string)a25; s += (string)a26; s += (string)a27; g_lza_cmt = s; }
template<typename T1, typename T2, typename T3, typename T4, typename T5, typename T6, typename T7, typename T8, typename T9, typename T10, typename T11, typename T12, typename T13, typename T14, typename T15, typename T16, typename T17, typename T18, typename T19, typename T20, typename T21, typename T22, typename T23, typename T24, typename T25, typename T26, typename T27, typename T28> void LZA_Comment(T1 a1, T2 a2, T3 a3, T4 a4, T5 a5, T6 a6, T7 a7, T8 a8, T9 a9, T10 a10, T11 a11, T12 a12, T13 a13, T14 a14, T15 a15, T16 a16, T17 a17, T18 a18, T19 a19, T20 a20, T21 a21, T22 a22, T23 a23, T24 a24, T25 a25, T26 a26, T27 a27, T28 a28) { string s = ""; s += (string)a1; s += (string)a2; s += (string)a3; s += (string)a4; s += (string)a5; s += (string)a6; s += (string)a7; s += (string)a8; s += (string)a9; s += (string)a10; s += (string)a11; s += (string)a12; s += (string)a13; s += (string)a14; s += (string)a15; s += (string)a16; s += (string)a17; s += (string)a18; s += (string)a19; s += (string)a20; s += (string)a21; s += (string)a22; s += (string)a23; s += (string)a24; s += (string)a25; s += (string)a26; s += (string)a27; s += (string)a28; g_lza_cmt = s; }
template<typename T1, typename T2, typename T3, typename T4, typename T5, typename T6, typename T7, typename T8, typename T9, typename T10, typename T11, typename T12, typename T13, typename T14, typename T15, typename T16, typename T17, typename T18, typename T19, typename T20, typename T21, typename T22, typename T23, typename T24, typename T25, typename T26, typename T27, typename T28, typename T29> void LZA_Comment(T1 a1, T2 a2, T3 a3, T4 a4, T5 a5, T6 a6, T7 a7, T8 a8, T9 a9, T10 a10, T11 a11, T12 a12, T13 a13, T14 a14, T15 a15, T16 a16, T17 a17, T18 a18, T19 a19, T20 a20, T21 a21, T22 a22, T23 a23, T24 a24, T25 a25, T26 a26, T27 a27, T28 a28, T29 a29) { string s = ""; s += (string)a1; s += (string)a2; s += (string)a3; s += (string)a4; s += (string)a5; s += (string)a6; s += (string)a7; s += (string)a8; s += (string)a9; s += (string)a10; s += (string)a11; s += (string)a12; s += (string)a13; s += (string)a14; s += (string)a15; s += (string)a16; s += (string)a17; s += (string)a18; s += (string)a19; s += (string)a20; s += (string)a21; s += (string)a22; s += (string)a23; s += (string)a24; s += (string)a25; s += (string)a26; s += (string)a27; s += (string)a28; s += (string)a29; g_lza_cmt = s; }
template<typename T1, typename T2, typename T3, typename T4, typename T5, typename T6, typename T7, typename T8, typename T9, typename T10, typename T11, typename T12, typename T13, typename T14, typename T15, typename T16, typename T17, typename T18, typename T19, typename T20, typename T21, typename T22, typename T23, typename T24, typename T25, typename T26, typename T27, typename T28, typename T29, typename T30> void LZA_Comment(T1 a1, T2 a2, T3 a3, T4 a4, T5 a5, T6 a6, T7 a7, T8 a8, T9 a9, T10 a10, T11 a11, T12 a12, T13 a13, T14 a14, T15 a15, T16 a16, T17 a17, T18 a18, T19 a19, T20 a20, T21 a21, T22 a22, T23 a23, T24 a24, T25 a25, T26 a26, T27 a27, T28 a28, T29 a29, T30 a30) { string s = ""; s += (string)a1; s += (string)a2; s += (string)a3; s += (string)a4; s += (string)a5; s += (string)a6; s += (string)a7; s += (string)a8; s += (string)a9; s += (string)a10; s += (string)a11; s += (string)a12; s += (string)a13; s += (string)a14; s += (string)a15; s += (string)a16; s += (string)a17; s += (string)a18; s += (string)a19; s += (string)a20; s += (string)a21; s += (string)a22; s += (string)a23; s += (string)a24; s += (string)a25; s += (string)a26; s += (string)a27; s += (string)a28; s += (string)a29; s += (string)a30; g_lza_cmt = s; }
template<typename T1, typename T2, typename T3, typename T4, typename T5, typename T6, typename T7, typename T8, typename T9, typename T10, typename T11, typename T12, typename T13, typename T14, typename T15, typename T16, typename T17, typename T18, typename T19, typename T20, typename T21, typename T22, typename T23, typename T24, typename T25, typename T26, typename T27, typename T28, typename T29, typename T30, typename T31> void LZA_Comment(T1 a1, T2 a2, T3 a3, T4 a4, T5 a5, T6 a6, T7 a7, T8 a8, T9 a9, T10 a10, T11 a11, T12 a12, T13 a13, T14 a14, T15 a15, T16 a16, T17 a17, T18 a18, T19 a19, T20 a20, T21 a21, T22 a22, T23 a23, T24 a24, T25 a25, T26 a26, T27 a27, T28 a28, T29 a29, T30 a30, T31 a31) { string s = ""; s += (string)a1; s += (string)a2; s += (string)a3; s += (string)a4; s += (string)a5; s += (string)a6; s += (string)a7; s += (string)a8; s += (string)a9; s += (string)a10; s += (string)a11; s += (string)a12; s += (string)a13; s += (string)a14; s += (string)a15; s += (string)a16; s += (string)a17; s += (string)a18; s += (string)a19; s += (string)a20; s += (string)a21; s += (string)a22; s += (string)a23; s += (string)a24; s += (string)a25; s += (string)a26; s += (string)a27; s += (string)a28; s += (string)a29; s += (string)a30; s += (string)a31; g_lza_cmt = s; }
template<typename T1, typename T2, typename T3, typename T4, typename T5, typename T6, typename T7, typename T8, typename T9, typename T10, typename T11, typename T12, typename T13, typename T14, typename T15, typename T16, typename T17, typename T18, typename T19, typename T20, typename T21, typename T22, typename T23, typename T24, typename T25, typename T26, typename T27, typename T28, typename T29, typename T30, typename T31, typename T32> void LZA_Comment(T1 a1, T2 a2, T3 a3, T4 a4, T5 a5, T6 a6, T7 a7, T8 a8, T9 a9, T10 a10, T11 a11, T12 a12, T13 a13, T14 a14, T15 a15, T16 a16, T17 a17, T18 a18, T19 a19, T20 a20, T21 a21, T22 a22, T23 a23, T24 a24, T25 a25, T26 a26, T27 a27, T28 a28, T29 a29, T30 a30, T31 a31, T32 a32) { string s = ""; s += (string)a1; s += (string)a2; s += (string)a3; s += (string)a4; s += (string)a5; s += (string)a6; s += (string)a7; s += (string)a8; s += (string)a9; s += (string)a10; s += (string)a11; s += (string)a12; s += (string)a13; s += (string)a14; s += (string)a15; s += (string)a16; s += (string)a17; s += (string)a18; s += (string)a19; s += (string)a20; s += (string)a21; s += (string)a22; s += (string)a23; s += (string)a24; s += (string)a25; s += (string)a26; s += (string)a27; s += (string)a28; s += (string)a29; s += (string)a30; s += (string)a31; s += (string)a32; g_lza_cmt = s; }
template<typename T1, typename T2, typename T3, typename T4, typename T5, typename T6, typename T7, typename T8, typename T9, typename T10, typename T11, typename T12, typename T13, typename T14, typename T15, typename T16, typename T17, typename T18, typename T19, typename T20, typename T21, typename T22, typename T23, typename T24, typename T25, typename T26, typename T27, typename T28, typename T29, typename T30, typename T31, typename T32, typename T33> void LZA_Comment(T1 a1, T2 a2, T3 a3, T4 a4, T5 a5, T6 a6, T7 a7, T8 a8, T9 a9, T10 a10, T11 a11, T12 a12, T13 a13, T14 a14, T15 a15, T16 a16, T17 a17, T18 a18, T19 a19, T20 a20, T21 a21, T22 a22, T23 a23, T24 a24, T25 a25, T26 a26, T27 a27, T28 a28, T29 a29, T30 a30, T31 a31, T32 a32, T33 a33) { string s = ""; s += (string)a1; s += (string)a2; s += (string)a3; s += (string)a4; s += (string)a5; s += (string)a6; s += (string)a7; s += (string)a8; s += (string)a9; s += (string)a10; s += (string)a11; s += (string)a12; s += (string)a13; s += (string)a14; s += (string)a15; s += (string)a16; s += (string)a17; s += (string)a18; s += (string)a19; s += (string)a20; s += (string)a21; s += (string)a22; s += (string)a23; s += (string)a24; s += (string)a25; s += (string)a26; s += (string)a27; s += (string)a28; s += (string)a29; s += (string)a30; s += (string)a31; s += (string)a32; s += (string)a33; g_lza_cmt = s; }
template<typename T1, typename T2, typename T3, typename T4, typename T5, typename T6, typename T7, typename T8, typename T9, typename T10, typename T11, typename T12, typename T13, typename T14, typename T15, typename T16, typename T17, typename T18, typename T19, typename T20, typename T21, typename T22, typename T23, typename T24, typename T25, typename T26, typename T27, typename T28, typename T29, typename T30, typename T31, typename T32, typename T33, typename T34> void LZA_Comment(T1 a1, T2 a2, T3 a3, T4 a4, T5 a5, T6 a6, T7 a7, T8 a8, T9 a9, T10 a10, T11 a11, T12 a12, T13 a13, T14 a14, T15 a15, T16 a16, T17 a17, T18 a18, T19 a19, T20 a20, T21 a21, T22 a22, T23 a23, T24 a24, T25 a25, T26 a26, T27 a27, T28 a28, T29 a29, T30 a30, T31 a31, T32 a32, T33 a33, T34 a34) { string s = ""; s += (string)a1; s += (string)a2; s += (string)a3; s += (string)a4; s += (string)a5; s += (string)a6; s += (string)a7; s += (string)a8; s += (string)a9; s += (string)a10; s += (string)a11; s += (string)a12; s += (string)a13; s += (string)a14; s += (string)a15; s += (string)a16; s += (string)a17; s += (string)a18; s += (string)a19; s += (string)a20; s += (string)a21; s += (string)a22; s += (string)a23; s += (string)a24; s += (string)a25; s += (string)a26; s += (string)a27; s += (string)a28; s += (string)a29; s += (string)a30; s += (string)a31; s += (string)a32; s += (string)a33; s += (string)a34; g_lza_cmt = s; }
template<typename T1, typename T2, typename T3, typename T4, typename T5, typename T6, typename T7, typename T8, typename T9, typename T10, typename T11, typename T12, typename T13, typename T14, typename T15, typename T16, typename T17, typename T18, typename T19, typename T20, typename T21, typename T22, typename T23, typename T24, typename T25, typename T26, typename T27, typename T28, typename T29, typename T30, typename T31, typename T32, typename T33, typename T34, typename T35> void LZA_Comment(T1 a1, T2 a2, T3 a3, T4 a4, T5 a5, T6 a6, T7 a7, T8 a8, T9 a9, T10 a10, T11 a11, T12 a12, T13 a13, T14 a14, T15 a15, T16 a16, T17 a17, T18 a18, T19 a19, T20 a20, T21 a21, T22 a22, T23 a23, T24 a24, T25 a25, T26 a26, T27 a27, T28 a28, T29 a29, T30 a30, T31 a31, T32 a32, T33 a33, T34 a34, T35 a35) { string s = ""; s += (string)a1; s += (string)a2; s += (string)a3; s += (string)a4; s += (string)a5; s += (string)a6; s += (string)a7; s += (string)a8; s += (string)a9; s += (string)a10; s += (string)a11; s += (string)a12; s += (string)a13; s += (string)a14; s += (string)a15; s += (string)a16; s += (string)a17; s += (string)a18; s += (string)a19; s += (string)a20; s += (string)a21; s += (string)a22; s += (string)a23; s += (string)a24; s += (string)a25; s += (string)a26; s += (string)a27; s += (string)a28; s += (string)a29; s += (string)a30; s += (string)a31; s += (string)a32; s += (string)a33; s += (string)a34; s += (string)a35; g_lza_cmt = s; }
template<typename T1, typename T2, typename T3, typename T4, typename T5, typename T6, typename T7, typename T8, typename T9, typename T10, typename T11, typename T12, typename T13, typename T14, typename T15, typename T16, typename T17, typename T18, typename T19, typename T20, typename T21, typename T22, typename T23, typename T24, typename T25, typename T26, typename T27, typename T28, typename T29, typename T30, typename T31, typename T32, typename T33, typename T34, typename T35, typename T36> void LZA_Comment(T1 a1, T2 a2, T3 a3, T4 a4, T5 a5, T6 a6, T7 a7, T8 a8, T9 a9, T10 a10, T11 a11, T12 a12, T13 a13, T14 a14, T15 a15, T16 a16, T17 a17, T18 a18, T19 a19, T20 a20, T21 a21, T22 a22, T23 a23, T24 a24, T25 a25, T26 a26, T27 a27, T28 a28, T29 a29, T30 a30, T31 a31, T32 a32, T33 a33, T34 a34, T35 a35, T36 a36) { string s = ""; s += (string)a1; s += (string)a2; s += (string)a3; s += (string)a4; s += (string)a5; s += (string)a6; s += (string)a7; s += (string)a8; s += (string)a9; s += (string)a10; s += (string)a11; s += (string)a12; s += (string)a13; s += (string)a14; s += (string)a15; s += (string)a16; s += (string)a17; s += (string)a18; s += (string)a19; s += (string)a20; s += (string)a21; s += (string)a22; s += (string)a23; s += (string)a24; s += (string)a25; s += (string)a26; s += (string)a27; s += (string)a28; s += (string)a29; s += (string)a30; s += (string)a31; s += (string)a32; s += (string)a33; s += (string)a34; s += (string)a35; s += (string)a36; g_lza_cmt = s; }
template<typename T1, typename T2, typename T3, typename T4, typename T5, typename T6, typename T7, typename T8, typename T9, typename T10, typename T11, typename T12, typename T13, typename T14, typename T15, typename T16, typename T17, typename T18, typename T19, typename T20, typename T21, typename T22, typename T23, typename T24, typename T25, typename T26, typename T27, typename T28, typename T29, typename T30, typename T31, typename T32, typename T33, typename T34, typename T35, typename T36, typename T37> void LZA_Comment(T1 a1, T2 a2, T3 a3, T4 a4, T5 a5, T6 a6, T7 a7, T8 a8, T9 a9, T10 a10, T11 a11, T12 a12, T13 a13, T14 a14, T15 a15, T16 a16, T17 a17, T18 a18, T19 a19, T20 a20, T21 a21, T22 a22, T23 a23, T24 a24, T25 a25, T26 a26, T27 a27, T28 a28, T29 a29, T30 a30, T31 a31, T32 a32, T33 a33, T34 a34, T35 a35, T36 a36, T37 a37) { string s = ""; s += (string)a1; s += (string)a2; s += (string)a3; s += (string)a4; s += (string)a5; s += (string)a6; s += (string)a7; s += (string)a8; s += (string)a9; s += (string)a10; s += (string)a11; s += (string)a12; s += (string)a13; s += (string)a14; s += (string)a15; s += (string)a16; s += (string)a17; s += (string)a18; s += (string)a19; s += (string)a20; s += (string)a21; s += (string)a22; s += (string)a23; s += (string)a24; s += (string)a25; s += (string)a26; s += (string)a27; s += (string)a28; s += (string)a29; s += (string)a30; s += (string)a31; s += (string)a32; s += (string)a33; s += (string)a34; s += (string)a35; s += (string)a36; s += (string)a37; g_lza_cmt = s; }
template<typename T1, typename T2, typename T3, typename T4, typename T5, typename T6, typename T7, typename T8, typename T9, typename T10, typename T11, typename T12, typename T13, typename T14, typename T15, typename T16, typename T17, typename T18, typename T19, typename T20, typename T21, typename T22, typename T23, typename T24, typename T25, typename T26, typename T27, typename T28, typename T29, typename T30, typename T31, typename T32, typename T33, typename T34, typename T35, typename T36, typename T37, typename T38> void LZA_Comment(T1 a1, T2 a2, T3 a3, T4 a4, T5 a5, T6 a6, T7 a7, T8 a8, T9 a9, T10 a10, T11 a11, T12 a12, T13 a13, T14 a14, T15 a15, T16 a16, T17 a17, T18 a18, T19 a19, T20 a20, T21 a21, T22 a22, T23 a23, T24 a24, T25 a25, T26 a26, T27 a27, T28 a28, T29 a29, T30 a30, T31 a31, T32 a32, T33 a33, T34 a34, T35 a35, T36 a36, T37 a37, T38 a38) { string s = ""; s += (string)a1; s += (string)a2; s += (string)a3; s += (string)a4; s += (string)a5; s += (string)a6; s += (string)a7; s += (string)a8; s += (string)a9; s += (string)a10; s += (string)a11; s += (string)a12; s += (string)a13; s += (string)a14; s += (string)a15; s += (string)a16; s += (string)a17; s += (string)a18; s += (string)a19; s += (string)a20; s += (string)a21; s += (string)a22; s += (string)a23; s += (string)a24; s += (string)a25; s += (string)a26; s += (string)a27; s += (string)a28; s += (string)a29; s += (string)a30; s += (string)a31; s += (string)a32; s += (string)a33; s += (string)a34; s += (string)a35; s += (string)a36; s += (string)a37; s += (string)a38; g_lza_cmt = s; }
template<typename T1, typename T2, typename T3, typename T4, typename T5, typename T6, typename T7, typename T8, typename T9, typename T10, typename T11, typename T12, typename T13, typename T14, typename T15, typename T16, typename T17, typename T18, typename T19, typename T20, typename T21, typename T22, typename T23, typename T24, typename T25, typename T26, typename T27, typename T28, typename T29, typename T30, typename T31, typename T32, typename T33, typename T34, typename T35, typename T36, typename T37, typename T38, typename T39> void LZA_Comment(T1 a1, T2 a2, T3 a3, T4 a4, T5 a5, T6 a6, T7 a7, T8 a8, T9 a9, T10 a10, T11 a11, T12 a12, T13 a13, T14 a14, T15 a15, T16 a16, T17 a17, T18 a18, T19 a19, T20 a20, T21 a21, T22 a22, T23 a23, T24 a24, T25 a25, T26 a26, T27 a27, T28 a28, T29 a29, T30 a30, T31 a31, T32 a32, T33 a33, T34 a34, T35 a35, T36 a36, T37 a37, T38 a38, T39 a39) { string s = ""; s += (string)a1; s += (string)a2; s += (string)a3; s += (string)a4; s += (string)a5; s += (string)a6; s += (string)a7; s += (string)a8; s += (string)a9; s += (string)a10; s += (string)a11; s += (string)a12; s += (string)a13; s += (string)a14; s += (string)a15; s += (string)a16; s += (string)a17; s += (string)a18; s += (string)a19; s += (string)a20; s += (string)a21; s += (string)a22; s += (string)a23; s += (string)a24; s += (string)a25; s += (string)a26; s += (string)a27; s += (string)a28; s += (string)a29; s += (string)a30; s += (string)a31; s += (string)a32; s += (string)a33; s += (string)a34; s += (string)a35; s += (string)a36; s += (string)a37; s += (string)a38; s += (string)a39; g_lza_cmt = s; }
template<typename T1, typename T2, typename T3, typename T4, typename T5, typename T6, typename T7, typename T8, typename T9, typename T10, typename T11, typename T12, typename T13, typename T14, typename T15, typename T16, typename T17, typename T18, typename T19, typename T20, typename T21, typename T22, typename T23, typename T24, typename T25, typename T26, typename T27, typename T28, typename T29, typename T30, typename T31, typename T32, typename T33, typename T34, typename T35, typename T36, typename T37, typename T38, typename T39, typename T40> void LZA_Comment(T1 a1, T2 a2, T3 a3, T4 a4, T5 a5, T6 a6, T7 a7, T8 a8, T9 a9, T10 a10, T11 a11, T12 a12, T13 a13, T14 a14, T15 a15, T16 a16, T17 a17, T18 a18, T19 a19, T20 a20, T21 a21, T22 a22, T23 a23, T24 a24, T25 a25, T26 a26, T27 a27, T28 a28, T29 a29, T30 a30, T31 a31, T32 a32, T33 a33, T34 a34, T35 a35, T36 a36, T37 a37, T38 a38, T39 a39, T40 a40) { string s = ""; s += (string)a1; s += (string)a2; s += (string)a3; s += (string)a4; s += (string)a5; s += (string)a6; s += (string)a7; s += (string)a8; s += (string)a9; s += (string)a10; s += (string)a11; s += (string)a12; s += (string)a13; s += (string)a14; s += (string)a15; s += (string)a16; s += (string)a17; s += (string)a18; s += (string)a19; s += (string)a20; s += (string)a21; s += (string)a22; s += (string)a23; s += (string)a24; s += (string)a25; s += (string)a26; s += (string)a27; s += (string)a28; s += (string)a29; s += (string)a30; s += (string)a31; s += (string)a32; s += (string)a33; s += (string)a34; s += (string)a35; s += (string)a36; s += (string)a37; s += (string)a38; s += (string)a39; s += (string)a40; g_lza_cmt = s; }
template<typename T1, typename T2, typename T3, typename T4, typename T5, typename T6, typename T7, typename T8, typename T9, typename T10, typename T11, typename T12, typename T13, typename T14, typename T15, typename T16, typename T17, typename T18, typename T19, typename T20, typename T21, typename T22, typename T23, typename T24, typename T25, typename T26, typename T27, typename T28, typename T29, typename T30, typename T31, typename T32, typename T33, typename T34, typename T35, typename T36, typename T37, typename T38, typename T39, typename T40, typename T41> void LZA_Comment(T1 a1, T2 a2, T3 a3, T4 a4, T5 a5, T6 a6, T7 a7, T8 a8, T9 a9, T10 a10, T11 a11, T12 a12, T13 a13, T14 a14, T15 a15, T16 a16, T17 a17, T18 a18, T19 a19, T20 a20, T21 a21, T22 a22, T23 a23, T24 a24, T25 a25, T26 a26, T27 a27, T28 a28, T29 a29, T30 a30, T31 a31, T32 a32, T33 a33, T34 a34, T35 a35, T36 a36, T37 a37, T38 a38, T39 a39, T40 a40, T41 a41) { string s = ""; s += (string)a1; s += (string)a2; s += (string)a3; s += (string)a4; s += (string)a5; s += (string)a6; s += (string)a7; s += (string)a8; s += (string)a9; s += (string)a10; s += (string)a11; s += (string)a12; s += (string)a13; s += (string)a14; s += (string)a15; s += (string)a16; s += (string)a17; s += (string)a18; s += (string)a19; s += (string)a20; s += (string)a21; s += (string)a22; s += (string)a23; s += (string)a24; s += (string)a25; s += (string)a26; s += (string)a27; s += (string)a28; s += (string)a29; s += (string)a30; s += (string)a31; s += (string)a32; s += (string)a33; s += (string)a34; s += (string)a35; s += (string)a36; s += (string)a37; s += (string)a38; s += (string)a39; s += (string)a40; s += (string)a41; g_lza_cmt = s; }
template<typename T1, typename T2, typename T3, typename T4, typename T5, typename T6, typename T7, typename T8, typename T9, typename T10, typename T11, typename T12, typename T13, typename T14, typename T15, typename T16, typename T17, typename T18, typename T19, typename T20, typename T21, typename T22, typename T23, typename T24, typename T25, typename T26, typename T27, typename T28, typename T29, typename T30, typename T31, typename T32, typename T33, typename T34, typename T35, typename T36, typename T37, typename T38, typename T39, typename T40, typename T41, typename T42> void LZA_Comment(T1 a1, T2 a2, T3 a3, T4 a4, T5 a5, T6 a6, T7 a7, T8 a8, T9 a9, T10 a10, T11 a11, T12 a12, T13 a13, T14 a14, T15 a15, T16 a16, T17 a17, T18 a18, T19 a19, T20 a20, T21 a21, T22 a22, T23 a23, T24 a24, T25 a25, T26 a26, T27 a27, T28 a28, T29 a29, T30 a30, T31 a31, T32 a32, T33 a33, T34 a34, T35 a35, T36 a36, T37 a37, T38 a38, T39 a39, T40 a40, T41 a41, T42 a42) { string s = ""; s += (string)a1; s += (string)a2; s += (string)a3; s += (string)a4; s += (string)a5; s += (string)a6; s += (string)a7; s += (string)a8; s += (string)a9; s += (string)a10; s += (string)a11; s += (string)a12; s += (string)a13; s += (string)a14; s += (string)a15; s += (string)a16; s += (string)a17; s += (string)a18; s += (string)a19; s += (string)a20; s += (string)a21; s += (string)a22; s += (string)a23; s += (string)a24; s += (string)a25; s += (string)a26; s += (string)a27; s += (string)a28; s += (string)a29; s += (string)a30; s += (string)a31; s += (string)a32; s += (string)a33; s += (string)a34; s += (string)a35; s += (string)a36; s += (string)a37; s += (string)a38; s += (string)a39; s += (string)a40; s += (string)a41; s += (string)a42; g_lza_cmt = s; }
template<typename T1, typename T2, typename T3, typename T4, typename T5, typename T6, typename T7, typename T8, typename T9, typename T10, typename T11, typename T12, typename T13, typename T14, typename T15, typename T16, typename T17, typename T18, typename T19, typename T20, typename T21, typename T22, typename T23, typename T24, typename T25, typename T26, typename T27, typename T28, typename T29, typename T30, typename T31, typename T32, typename T33, typename T34, typename T35, typename T36, typename T37, typename T38, typename T39, typename T40, typename T41, typename T42, typename T43> void LZA_Comment(T1 a1, T2 a2, T3 a3, T4 a4, T5 a5, T6 a6, T7 a7, T8 a8, T9 a9, T10 a10, T11 a11, T12 a12, T13 a13, T14 a14, T15 a15, T16 a16, T17 a17, T18 a18, T19 a19, T20 a20, T21 a21, T22 a22, T23 a23, T24 a24, T25 a25, T26 a26, T27 a27, T28 a28, T29 a29, T30 a30, T31 a31, T32 a32, T33 a33, T34 a34, T35 a35, T36 a36, T37 a37, T38 a38, T39 a39, T40 a40, T41 a41, T42 a42, T43 a43) { string s = ""; s += (string)a1; s += (string)a2; s += (string)a3; s += (string)a4; s += (string)a5; s += (string)a6; s += (string)a7; s += (string)a8; s += (string)a9; s += (string)a10; s += (string)a11; s += (string)a12; s += (string)a13; s += (string)a14; s += (string)a15; s += (string)a16; s += (string)a17; s += (string)a18; s += (string)a19; s += (string)a20; s += (string)a21; s += (string)a22; s += (string)a23; s += (string)a24; s += (string)a25; s += (string)a26; s += (string)a27; s += (string)a28; s += (string)a29; s += (string)a30; s += (string)a31; s += (string)a32; s += (string)a33; s += (string)a34; s += (string)a35; s += (string)a36; s += (string)a37; s += (string)a38; s += (string)a39; s += (string)a40; s += (string)a41; s += (string)a42; s += (string)a43; g_lza_cmt = s; }
template<typename T1, typename T2, typename T3, typename T4, typename T5, typename T6, typename T7, typename T8, typename T9, typename T10, typename T11, typename T12, typename T13, typename T14, typename T15, typename T16, typename T17, typename T18, typename T19, typename T20, typename T21, typename T22, typename T23, typename T24, typename T25, typename T26, typename T27, typename T28, typename T29, typename T30, typename T31, typename T32, typename T33, typename T34, typename T35, typename T36, typename T37, typename T38, typename T39, typename T40, typename T41, typename T42, typename T43, typename T44> void LZA_Comment(T1 a1, T2 a2, T3 a3, T4 a4, T5 a5, T6 a6, T7 a7, T8 a8, T9 a9, T10 a10, T11 a11, T12 a12, T13 a13, T14 a14, T15 a15, T16 a16, T17 a17, T18 a18, T19 a19, T20 a20, T21 a21, T22 a22, T23 a23, T24 a24, T25 a25, T26 a26, T27 a27, T28 a28, T29 a29, T30 a30, T31 a31, T32 a32, T33 a33, T34 a34, T35 a35, T36 a36, T37 a37, T38 a38, T39 a39, T40 a40, T41 a41, T42 a42, T43 a43, T44 a44) { string s = ""; s += (string)a1; s += (string)a2; s += (string)a3; s += (string)a4; s += (string)a5; s += (string)a6; s += (string)a7; s += (string)a8; s += (string)a9; s += (string)a10; s += (string)a11; s += (string)a12; s += (string)a13; s += (string)a14; s += (string)a15; s += (string)a16; s += (string)a17; s += (string)a18; s += (string)a19; s += (string)a20; s += (string)a21; s += (string)a22; s += (string)a23; s += (string)a24; s += (string)a25; s += (string)a26; s += (string)a27; s += (string)a28; s += (string)a29; s += (string)a30; s += (string)a31; s += (string)a32; s += (string)a33; s += (string)a34; s += (string)a35; s += (string)a36; s += (string)a37; s += (string)a38; s += (string)a39; s += (string)a40; s += (string)a41; s += (string)a42; s += (string)a43; s += (string)a44; g_lza_cmt = s; }
template<typename T1, typename T2, typename T3, typename T4, typename T5, typename T6, typename T7, typename T8, typename T9, typename T10, typename T11, typename T12, typename T13, typename T14, typename T15, typename T16, typename T17, typename T18, typename T19, typename T20, typename T21, typename T22, typename T23, typename T24, typename T25, typename T26, typename T27, typename T28, typename T29, typename T30, typename T31, typename T32, typename T33, typename T34, typename T35, typename T36, typename T37, typename T38, typename T39, typename T40, typename T41, typename T42, typename T43, typename T44, typename T45> void LZA_Comment(T1 a1, T2 a2, T3 a3, T4 a4, T5 a5, T6 a6, T7 a7, T8 a8, T9 a9, T10 a10, T11 a11, T12 a12, T13 a13, T14 a14, T15 a15, T16 a16, T17 a17, T18 a18, T19 a19, T20 a20, T21 a21, T22 a22, T23 a23, T24 a24, T25 a25, T26 a26, T27 a27, T28 a28, T29 a29, T30 a30, T31 a31, T32 a32, T33 a33, T34 a34, T35 a35, T36 a36, T37 a37, T38 a38, T39 a39, T40 a40, T41 a41, T42 a42, T43 a43, T44 a44, T45 a45) { string s = ""; s += (string)a1; s += (string)a2; s += (string)a3; s += (string)a4; s += (string)a5; s += (string)a6; s += (string)a7; s += (string)a8; s += (string)a9; s += (string)a10; s += (string)a11; s += (string)a12; s += (string)a13; s += (string)a14; s += (string)a15; s += (string)a16; s += (string)a17; s += (string)a18; s += (string)a19; s += (string)a20; s += (string)a21; s += (string)a22; s += (string)a23; s += (string)a24; s += (string)a25; s += (string)a26; s += (string)a27; s += (string)a28; s += (string)a29; s += (string)a30; s += (string)a31; s += (string)a32; s += (string)a33; s += (string)a34; s += (string)a35; s += (string)a36; s += (string)a37; s += (string)a38; s += (string)a39; s += (string)a40; s += (string)a41; s += (string)a42; s += (string)a43; s += (string)a44; s += (string)a45; g_lza_cmt = s; }
template<typename T1, typename T2, typename T3, typename T4, typename T5, typename T6, typename T7, typename T8, typename T9, typename T10, typename T11, typename T12, typename T13, typename T14, typename T15, typename T16, typename T17, typename T18, typename T19, typename T20, typename T21, typename T22, typename T23, typename T24, typename T25, typename T26, typename T27, typename T28, typename T29, typename T30, typename T31, typename T32, typename T33, typename T34, typename T35, typename T36, typename T37, typename T38, typename T39, typename T40, typename T41, typename T42, typename T43, typename T44, typename T45, typename T46> void LZA_Comment(T1 a1, T2 a2, T3 a3, T4 a4, T5 a5, T6 a6, T7 a7, T8 a8, T9 a9, T10 a10, T11 a11, T12 a12, T13 a13, T14 a14, T15 a15, T16 a16, T17 a17, T18 a18, T19 a19, T20 a20, T21 a21, T22 a22, T23 a23, T24 a24, T25 a25, T26 a26, T27 a27, T28 a28, T29 a29, T30 a30, T31 a31, T32 a32, T33 a33, T34 a34, T35 a35, T36 a36, T37 a37, T38 a38, T39 a39, T40 a40, T41 a41, T42 a42, T43 a43, T44 a44, T45 a45, T46 a46) { string s = ""; s += (string)a1; s += (string)a2; s += (string)a3; s += (string)a4; s += (string)a5; s += (string)a6; s += (string)a7; s += (string)a8; s += (string)a9; s += (string)a10; s += (string)a11; s += (string)a12; s += (string)a13; s += (string)a14; s += (string)a15; s += (string)a16; s += (string)a17; s += (string)a18; s += (string)a19; s += (string)a20; s += (string)a21; s += (string)a22; s += (string)a23; s += (string)a24; s += (string)a25; s += (string)a26; s += (string)a27; s += (string)a28; s += (string)a29; s += (string)a30; s += (string)a31; s += (string)a32; s += (string)a33; s += (string)a34; s += (string)a35; s += (string)a36; s += (string)a37; s += (string)a38; s += (string)a39; s += (string)a40; s += (string)a41; s += (string)a42; s += (string)a43; s += (string)a44; s += (string)a45; s += (string)a46; g_lza_cmt = s; }
template<typename T1, typename T2, typename T3, typename T4, typename T5, typename T6, typename T7, typename T8, typename T9, typename T10, typename T11, typename T12, typename T13, typename T14, typename T15, typename T16, typename T17, typename T18, typename T19, typename T20, typename T21, typename T22, typename T23, typename T24, typename T25, typename T26, typename T27, typename T28, typename T29, typename T30, typename T31, typename T32, typename T33, typename T34, typename T35, typename T36, typename T37, typename T38, typename T39, typename T40, typename T41, typename T42, typename T43, typename T44, typename T45, typename T46, typename T47> void LZA_Comment(T1 a1, T2 a2, T3 a3, T4 a4, T5 a5, T6 a6, T7 a7, T8 a8, T9 a9, T10 a10, T11 a11, T12 a12, T13 a13, T14 a14, T15 a15, T16 a16, T17 a17, T18 a18, T19 a19, T20 a20, T21 a21, T22 a22, T23 a23, T24 a24, T25 a25, T26 a26, T27 a27, T28 a28, T29 a29, T30 a30, T31 a31, T32 a32, T33 a33, T34 a34, T35 a35, T36 a36, T37 a37, T38 a38, T39 a39, T40 a40, T41 a41, T42 a42, T43 a43, T44 a44, T45 a45, T46 a46, T47 a47) { string s = ""; s += (string)a1; s += (string)a2; s += (string)a3; s += (string)a4; s += (string)a5; s += (string)a6; s += (string)a7; s += (string)a8; s += (string)a9; s += (string)a10; s += (string)a11; s += (string)a12; s += (string)a13; s += (string)a14; s += (string)a15; s += (string)a16; s += (string)a17; s += (string)a18; s += (string)a19; s += (string)a20; s += (string)a21; s += (string)a22; s += (string)a23; s += (string)a24; s += (string)a25; s += (string)a26; s += (string)a27; s += (string)a28; s += (string)a29; s += (string)a30; s += (string)a31; s += (string)a32; s += (string)a33; s += (string)a34; s += (string)a35; s += (string)a36; s += (string)a37; s += (string)a38; s += (string)a39; s += (string)a40; s += (string)a41; s += (string)a42; s += (string)a43; s += (string)a44; s += (string)a45; s += (string)a46; s += (string)a47; g_lza_cmt = s; }
template<typename T1, typename T2, typename T3, typename T4, typename T5, typename T6, typename T7, typename T8, typename T9, typename T10, typename T11, typename T12, typename T13, typename T14, typename T15, typename T16, typename T17, typename T18, typename T19, typename T20, typename T21, typename T22, typename T23, typename T24, typename T25, typename T26, typename T27, typename T28, typename T29, typename T30, typename T31, typename T32, typename T33, typename T34, typename T35, typename T36, typename T37, typename T38, typename T39, typename T40, typename T41, typename T42, typename T43, typename T44, typename T45, typename T46, typename T47, typename T48> void LZA_Comment(T1 a1, T2 a2, T3 a3, T4 a4, T5 a5, T6 a6, T7 a7, T8 a8, T9 a9, T10 a10, T11 a11, T12 a12, T13 a13, T14 a14, T15 a15, T16 a16, T17 a17, T18 a18, T19 a19, T20 a20, T21 a21, T22 a22, T23 a23, T24 a24, T25 a25, T26 a26, T27 a27, T28 a28, T29 a29, T30 a30, T31 a31, T32 a32, T33 a33, T34 a34, T35 a35, T36 a36, T37 a37, T38 a38, T39 a39, T40 a40, T41 a41, T42 a42, T43 a43, T44 a44, T45 a45, T46 a46, T47 a47, T48 a48) { string s = ""; s += (string)a1; s += (string)a2; s += (string)a3; s += (string)a4; s += (string)a5; s += (string)a6; s += (string)a7; s += (string)a8; s += (string)a9; s += (string)a10; s += (string)a11; s += (string)a12; s += (string)a13; s += (string)a14; s += (string)a15; s += (string)a16; s += (string)a17; s += (string)a18; s += (string)a19; s += (string)a20; s += (string)a21; s += (string)a22; s += (string)a23; s += (string)a24; s += (string)a25; s += (string)a26; s += (string)a27; s += (string)a28; s += (string)a29; s += (string)a30; s += (string)a31; s += (string)a32; s += (string)a33; s += (string)a34; s += (string)a35; s += (string)a36; s += (string)a37; s += (string)a38; s += (string)a39; s += (string)a40; s += (string)a41; s += (string)a42; s += (string)a43; s += (string)a44; s += (string)a45; s += (string)a46; s += (string)a47; s += (string)a48; g_lza_cmt = s; }
#define Comment LZA_Comment
#endif

//==================================================================
// 2) Objetos de painel do EA antigo nao sao criados
//==================================================================
bool LZA_AllowObject(const string name, const ENUM_OBJECT type)
{
#ifdef LZA_KEEP_OLD_PANEL
   return true;
#else
   if(StringFind(name, "LZUI_") == 0) return true;            // painel novo
   if(type == OBJ_LABEL || type == OBJ_RECTANGLE_LABEL || type == OBJ_BUTTON ||
      type == OBJ_EDIT  || type == OBJ_BITMAP_LABEL)
      return false;                                           // painel antigo
   return true;                                               // desenhos de preco/tempo
#endif
}

bool LZA_ObjectCreate(const long c, const string n, const ENUM_OBJECT t, const int w, const datetime t1 = 0, const double p1 = 0)
{
   if(!LZA_AllowObject(n, t)) return true;
   return ObjectCreate(c, n, t, w, t1, p1);
}
bool LZA_ObjectCreate(const long c, const string n, const ENUM_OBJECT t, const int w, const datetime t1, const double p1,
                      const datetime t2, const double p2)
{
   if(!LZA_AllowObject(n, t)) return true;
   return ObjectCreate(c, n, t, w, t1, p1, t2, p2);
}
bool LZA_ObjectCreate(const long c, const string n, const ENUM_OBJECT t, const int w, const datetime t1, const double p1,
                      const datetime t2, const double p2, const datetime t3, const double p3)
{
   if(!LZA_AllowObject(n, t)) return true;
   return ObjectCreate(c, n, t, w, t1, p1, t2, p2, t3, p3);
}
bool LZA_ObjectCreate(const long c, const string n, const ENUM_OBJECT t, const int w, const datetime t1, const double p1,
                      const datetime t2, const double p2, const datetime t3, const double p3, const datetime t4, const double p4)
{
   if(!LZA_AllowObject(n, t)) return true;
   return ObjectCreate(c, n, t, w, t1, p1, t2, p2, t3, p3, t4, p4);
}
#define ObjectCreate LZA_ObjectCreate

//--- texto e posicao dos rotulos do painel antigo (para o bloco "O EA DIZ")
int LZA_LblIx(const string n, const bool create)
{
   for(int i = 0; i < g_lza_lblCnt; i++) if(g_lza_lblN[i] == n) return i;
   if(!create) return -1;
   int ix = g_lza_lblCnt;
   if(ix >= LZA_LBL_MAX)
   {
      ix = 0;
      for(int i = 1; i < LZA_LBL_MAX; i++) if(g_lza_lblAt[i] < g_lza_lblAt[ix]) ix = i;
   }
   else g_lza_lblCnt++;
   g_lza_lblN[ix] = n; g_lza_lblT[ix] = ""; g_lza_lblX[ix] = 0; g_lza_lblY[ix] = 0; g_lza_lblAt[ix] = 0;
   return ix;
}
bool LZA_OldPanelObj(const long c, const string n)
{
#ifdef LZA_KEEP_OLD_PANEL
   return false;
#else
   if(StringFind(n, "LZUI_") == 0) return false;
   return ObjectFind(c, n) < 0;
#endif
}
bool LZA_ObjectSetString(const long c, const string n, const ENUM_OBJECT_PROPERTY_STRING p, const string v)
{
   if(p == OBJPROP_TEXT && LZA_OldPanelObj(c, n))
   {
      int ix = LZA_LblIx(n, true);
      g_lza_lblT[ix] = v; g_lza_lblAt[ix] = TimeLocal();
      return true;
   }
   return ObjectSetString(c, n, p, v);
}
bool LZA_ObjectSetString(const long c, const string n, const ENUM_OBJECT_PROPERTY_STRING p, const int m, const string v)
{ return ObjectSetString(c, n, p, m, v); }
bool LZA_ObjectSetInteger(const long c, const string n, const ENUM_OBJECT_PROPERTY_INTEGER p, const long v)
{
   if((p == OBJPROP_XDISTANCE || p == OBJPROP_YDISTANCE) && LZA_OldPanelObj(c, n))
   {
      int ix = LZA_LblIx(n, true);
      if(p == OBJPROP_XDISTANCE) g_lza_lblX[ix] = (int)v; else g_lza_lblY[ix] = (int)v;
      return true;
   }
   return ObjectSetInteger(c, n, p, v);
}
bool LZA_ObjectSetInteger(const long c, const string n, const ENUM_OBJECT_PROPERTY_INTEGER p, const int m, const long v)
{ return ObjectSetInteger(c, n, p, m, v); }
#define ObjectSetString  LZA_ObjectSetString
#define ObjectSetInteger LZA_ObjectSetInteger

//==================================================================
// 3) OrderSend / OrderSendAsync: telemetria + pausa do painel
//==================================================================
//--- a ordem abre um NOVO ciclo? (fechamento/reducao/modificacao nunca e bloqueado)
bool LZA_IsEntry(const MqlTradeRequest &rq)
{
   if(rq.action == TRADE_ACTION_PENDING) return true;
   if(rq.action != TRADE_ACTION_DEAL) return false;
   if(rq.position != 0 || rq.position_by != 0) return false;
   if(rq.type != ORDER_TYPE_BUY && rq.type != ORDER_TYPE_SELL) return false;
   if((ENUM_ACCOUNT_MARGIN_MODE)AccountInfoInteger(ACCOUNT_MARGIN_MODE) != ACCOUNT_MARGIN_MODE_RETAIL_HEDGING &&
      PositionSelect(rq.symbol))
   {
      long pt = PositionGetInteger(POSITION_TYPE);
      if((pt == POSITION_TYPE_BUY && rq.type == ORDER_TYPE_SELL) ||
         (pt == POSITION_TYPE_SELL && rq.type == ORDER_TYPE_BUY))
         return false;                                        // netting: reduz/fecha
   }
   return true;
}

bool LZA_HasOwnPosition(const string lzaSym, const long lzaMg)
{
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong tk = PositionGetTicket(i);
      if(tk == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != lzaSym) continue;
      if(PositionGetInteger(POSITION_MAGIC) != lzaMg) continue;
      return true;
   }
   return false;
}

string LZA_ActStr(const ENUM_TRADE_REQUEST_ACTIONS a)
{
   switch(a)
   {
      case TRADE_ACTION_DEAL:     return "DEAL";
      case TRADE_ACTION_PENDING:  return "PENDING";
      case TRADE_ACTION_SLTP:     return "SLTP";
      case TRADE_ACTION_MODIFY:   return "MODIFY";
      case TRADE_ACTION_REMOVE:   return "REMOVE";
      case TRADE_ACTION_CLOSE_BY: return "CLOSE_BY";
   }
   return "OTHER";
}

string LZA_TypeStr(const ENUM_ORDER_TYPE t)
{
   string s = EnumToString(t);
   StringReplace(s, "ORDER_TYPE_", "");
   return s;
}

string LZA_ExecCols(const MqlTradeRequest &rq, const MqlTradeResult &rs, const double latMs)
{
   return LZA_ActStr(rq.action) + ";" +
          ((rq.action == TRADE_ACTION_DEAL || rq.action == TRADE_ACTION_PENDING) ? LZA_TypeStr(rq.type) : "") + ";" +
          (rq.volume > 0 ? LZA_Num(rq.volume, 2) : "") + ";" + LZA_Px(rq.price) + ";" + LZA_Px(rq.sl) + ";" + LZA_Px(rq.tp) + ";" +
          (rq.deviation > 0 ? IntegerToString((long)rq.deviation) : "") + ";" +
          IntegerToString((long)rs.retcode) + ";" + LZA_RetDesc(rs.retcode) + ";" +
          (rs.order > 0 ? IntegerToString((long)rs.order) : "") + ";" + (rs.deal > 0 ? IntegerToString((long)rs.deal) : "") + ";" +
          LZA_Px(rs.price) + ";" + (rs.volume > 0 ? LZA_Num(rs.volume, 2) : "") + ";" + LZA_Num(latMs, 2);
}

bool LZA_PauseBlocks(const MqlTradeRequest &rq, MqlTradeResult &rs)
{
   if(!g_lza_paused) return false;
   if(!LZA_IsEntry(rq)) return false;
   if(LZA_HasOwnPosition(rq.symbol, rq.magic)) return false;  // ciclo aberto: deixa o EA gerenciar
   ZeroMemory(rs);
   rs.retcode = TRADE_RETCODE_REJECT;
   rs.comment = "LZ: pausado pelo painel";
   g_lza_blocked++;
   LZA_Evt("BLOCK", "WARN", "PAUSED", "UI_PAUSED", "Entrada bloqueada pela pausa do painel | " + rq.comment,
           LZA_ExecCols(rq, rs, 0));
   return true;
}

void LZA_AfterSend(const MqlTradeRequest &rq, const MqlTradeResult &rs, const bool ok, const double latMs, const bool async)
{
   if(rq.magic != 0 && g_lza_learned < 0) g_lza_learned = (long)rq.magic;
   bool good = ok && (rs.retcode == TRADE_RETCODE_DONE || rs.retcode == TRADE_RETCODE_PLACED ||
                      rs.retcode == TRADE_RETCODE_DONE_PARTIAL || rs.retcode == TRADE_RETCODE_NO_CHANGES);
   if(rq.action == TRADE_ACTION_DEAL || rq.action == TRADE_ACTION_PENDING)
   {
      if(good) g_lza_sent++; else g_lza_fail++;
   }
   g_lza_lastRet = rs.retcode; g_lza_lastRetT = TimeTradeServer();
   string type = good ? "ORDER_SEND" : "ORDER_REJECTED";
   if(good && (rq.action == TRADE_ACTION_SLTP || rq.action == TRADE_ACTION_MODIFY)) type = "POSITION_MODIFY";
   LZA_Evt(type, good ? "INFO" : "WARN", g_lza_paused ? "PAUSED" : "ACTIVE", async ? "ASYNC" : "SYNC",
           rq.comment + (rs.comment != "" ? " | " + rs.comment : ""), LZA_ExecCols(rq, rs, latMs));
}

bool LZA_OrderSend(const MqlTradeRequest &rq, MqlTradeResult &rs)
{
   if(LZA_PauseBlocks(rq, rs)) return false;
   ulong t0 = GetMicrosecondCount();
   bool ok = OrderSend(rq, rs);
   LZA_AfterSend(rq, rs, ok, (GetMicrosecondCount() - t0) / 1000.0, false);
   return ok;
}

bool LZA_OrderSendAsync(const MqlTradeRequest &rq, MqlTradeResult &rs)
{
   if(LZA_PauseBlocks(rq, rs)) return false;
   ulong t0 = GetMicrosecondCount();
   bool ok = OrderSendAsync(rq, rs);
   LZA_AfterSend(rq, rs, ok, (GetMicrosecondCount() - t0) / 1000.0, true);
   return ok;
}
#define OrderSend      LZA_OrderSend
#define OrderSendAsync LZA_OrderSendAsync

//==================================================================
// 4) Handlers do EA sao renomeados; LZAuto_End.mqh define os reais
//==================================================================
#ifdef LZA_HAS_ONINIT
#define OnInit LZA_EA_OnInit
#endif
#ifdef LZA_HAS_ONDEINIT
#define OnDeinit LZA_EA_OnDeinit
#endif
#ifdef LZA_HAS_ONTICK
#define OnTick LZA_EA_OnTick
#endif
#ifdef LZA_HAS_ONTIMER
#define OnTimer LZA_EA_OnTimer
#endif
#ifdef LZA_HAS_ONCHARTEVENT
#define OnChartEvent LZA_EA_OnChartEvent
#endif

#endif // LZ_AUTO_BEGIN_MQH
