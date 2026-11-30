//+------------------------------------------------------------------+
//|                                                VectraBridge.mq5  |
//|  Ponte do VectraGuard: liga e desliga robos a pedido do Vectra.   |
//+------------------------------------------------------------------+
#property copyright   "VectraGuard AI"
#property version     "1.00"
#property description "Ponte do VectraGuard. NAO negocia: so abre o grafico do robo e aplica o template (anexa o EA)"
#property description "ou fecha esse grafico (remove o EA; posicoes abertas continuam). Anexe UMA vez em qualquer grafico."
#property description "Comunicacao por arquivos na pasta deste terminal: MQL5\\Files\\Vectra\\cmd.txt (entrada) e status.txt (saida)."

input int InpPollMs = 500;   // Intervalo de leitura dos comandos (ms)

#define DIR        "Vectra\\"
#define F_CMD      DIR "cmd.txt"
#define F_STATUS   DIR "status.txt"
#define F_CHARTS   DIR "charts.txt"
#define GV_SEQ     "VectraBridgeSeq"
#define MAX_ACKS   20

struct Robo { string id; long chart; string symbol; int period; string expert; };
Robo   g_robos[];
string g_acks[];
long   g_last_seq = 0;
uint   g_last_status = 0;

//--- util -----------------------------------------------------------
bool ChartExiste(const long id)
{
   for(long c = ChartFirst(); c >= 0; c = ChartNext(c))
      if(c == id) return true;
   return false;
}

int Achar(const string id)
{
   for(int i = 0; i < ArraySize(g_robos); i++)
      if(g_robos[i].id == id) return i;
   return -1;
}

void Remover(const int i)
{
   int n = ArraySize(g_robos);
   for(int k = i; k < n - 1; k++) g_robos[k] = g_robos[k + 1];
   ArrayResize(g_robos, n - 1);
}

void SalvarMapa()
{
   int h = FileOpen(F_CHARTS, FILE_WRITE | FILE_TXT | FILE_ANSI);
   if(h == INVALID_HANDLE) return;
   for(int i = 0; i < ArraySize(g_robos); i++)
      FileWriteString(h, g_robos[i].id + "|" + IntegerToString(g_robos[i].chart) + "|" + g_robos[i].symbol + "|" +
                         IntegerToString(g_robos[i].period) + "|" + g_robos[i].expert + "\r\n");
   FileClose(h);
}

void CarregarMapa()
{
   ArrayResize(g_robos, 0);
   int h = FileOpen(F_CHARTS, FILE_READ | FILE_TXT | FILE_ANSI | FILE_SHARE_READ | FILE_SHARE_WRITE);
   if(h == INVALID_HANDLE) return;
   while(!FileIsEnding(h))
   {
      string s = FileReadString(h);
      StringTrimLeft(s); StringTrimRight(s);
      string p[];
      if(s == "" || StringSplit(s, '|', p) < 5) continue;
      long cid = StringToInteger(p[1]);
      if(!ChartExiste(cid)) continue;                       // grafico foi fechado: esquece
      int n = ArraySize(g_robos);
      ArrayResize(g_robos, n + 1);
      g_robos[n].id = p[0]; g_robos[n].chart = cid; g_robos[n].symbol = p[2];
      g_robos[n].period = (int)StringToInteger(p[3]); g_robos[n].expert = p[4];
   }
   FileClose(h);
}

void Ack(const long seq, const string resultado)
{
   int n = ArraySize(g_acks);
   if(n >= MAX_ACKS)
   {
      for(int k = 0; k < n - 1; k++) g_acks[k] = g_acks[k + 1];
      n--;
   }
   ArrayResize(g_acks, n + 1);
   g_acks[n] = "ack|" + IntegerToString(seq) + "|" + resultado;
}

//--- comandos -------------------------------------------------------
string ExecIniciar(const string id, const string symbol, const int period, const string tpl, const string expert)
{
   if(!TerminalInfoInteger(TERMINAL_TRADE_ALLOWED))
      return "ERR|Algo Trading esta desligado no terminal (botao Algo Trading do MT5)";
   if(!SymbolSelect(symbol, true))
      return "ERR|ativo indisponivel nesta corretora: " + symbol;
   int i = Achar(id);
   if(i >= 0 && ChartExiste(g_robos[i].chart) && ChartGetString(g_robos[i].chart, CHART_EXPERT_NAME) == expert)
      return "OK|ja estava rodando";
   long cid = (i >= 0 && ChartExiste(g_robos[i].chart)) ? g_robos[i].chart : ChartOpen(symbol, (ENUM_TIMEFRAMES)period);
   if(cid == 0)
      return "ERR|nao consegui abrir o grafico (erro " + IntegerToString(GetLastError()) + ")";
   ResetLastError();
   if(!ChartApplyTemplate(cid, tpl))
      return "ERR|template recusado (erro " + IntegerToString(GetLastError()) + ")";
   if(i < 0) { i = ArraySize(g_robos); ArrayResize(g_robos, i + 1); }
   g_robos[i].id = id; g_robos[i].chart = cid; g_robos[i].symbol = symbol; g_robos[i].period = period; g_robos[i].expert = expert;
   SalvarMapa();
   ChartRedraw(cid);
   return "OK|template aplicado";
}

string ExecParar(const string id, const string expert)
{
   int i = Achar(id);
   if(i < 0) return "OK|nao havia robo do Vectra com esse id";
   if(!ChartExiste(g_robos[i].chart)) { Remover(i); SalvarMapa(); return "OK|o grafico ja estava fechado"; }
   // So fecha o grafico se o EA que esta nele e o esperado (nunca um EA que o usuario tenha colocado depois).
   if(ChartGetString(g_robos[i].chart, CHART_EXPERT_NAME) != expert)
      return "ERR|o grafico guardado nao tem mais esse robo; nada foi fechado";
   long cid = g_robos[i].chart;
   Remover(i); SalvarMapa();
   if(!ChartClose(cid)) return "ERR|nao consegui fechar o grafico (erro " + IntegerToString(GetLastError()) + ")";
   return "OK|robo removido (posicoes abertas continuam)";
}

void ProcessarComandos()
{
   int h = FileOpen(F_CMD, FILE_READ | FILE_TXT | FILE_ANSI | FILE_SHARE_READ | FILE_SHARE_WRITE);
   if(h == INVALID_HANDLE) return;
   string linhas[];
   while(!FileIsEnding(h))
   {
      string s = FileReadString(h);
      StringTrimLeft(s); StringTrimRight(s);
      if(s == "") continue;
      int n = ArraySize(linhas);
      ArrayResize(linhas, n + 1);
      linhas[n] = s;
   }
   FileClose(h);
   for(int k = 0; k < ArraySize(linhas); k++)
   {
      string p[];
      int np = StringSplit(linhas[k], '|', p);
      if(np < 3) continue;
      long seq = StringToInteger(p[0]);
      if(seq <= g_last_seq) continue;
      string acao = p[1], id = p[2], res = "ERR|comando desconhecido";
      if(acao == "START" && np >= 7)
         res = ExecIniciar(id, p[3], (int)StringToInteger(p[4]), p[5], p[6]);
      else if(acao == "STOP" && np >= 4)
         res = ExecParar(id, p[3]);
      else if(acao == "PING")
         res = "OK|pong";
      g_last_seq = seq;
      GlobalVariableSet(GV_SEQ, (double)seq);
      Ack(seq, res);
      PrintFormat("VectraBridge: %s %s -> %s", acao, id, res);
      g_last_status = 0;      // publica o status ja
   }
}

//--- status ---------------------------------------------------------
void EscreverStatus()
{
   int h = FileOpen(F_STATUS, FILE_WRITE | FILE_TXT | FILE_ANSI | FILE_SHARE_READ);
   if(h == INVALID_HANDLE) return;
   FileWriteString(h, "bridge|" + IntegerToString((long)TimeGMT()) + "|" + IntegerToString(TerminalInfoInteger(TERMINAL_BUILD)) + "|" +
                      IntegerToString(AccountInfoInteger(ACCOUNT_LOGIN)) + "|" + IntegerToString(TerminalInfoInteger(TERMINAL_TRADE_ALLOWED)) + "|" +
                      IntegerToString(TerminalInfoInteger(TERMINAL_CONNECTED)) + "\r\n");
   for(int i = 0; i < ArraySize(g_robos); i++)
   {
      bool vivo = ChartExiste(g_robos[i].chart) && ChartGetString(g_robos[i].chart, CHART_EXPERT_NAME) == g_robos[i].expert;
      FileWriteString(h, "robot|" + g_robos[i].id + "|" + IntegerToString(g_robos[i].chart) + "|" + g_robos[i].symbol + "|" +
                         g_robos[i].expert + "|" + (vivo ? "1" : "0") + "\r\n");
   }
   for(int k = 0; k < ArraySize(g_acks); k++) FileWriteString(h, g_acks[k] + "\r\n");
   FileClose(h);
}

//--- ciclo de vida --------------------------------------------------
int OnInit()
{
   FolderCreate("Vectra");
   g_last_seq = GlobalVariableCheck(GV_SEQ) ? (long)GlobalVariableGet(GV_SEQ) : 0;
   CarregarMapa();
   EventSetMillisecondTimer(MathMax(100, InpPollMs));
   Comment("VectraGuard Bridge ativa\nLiga e desliga robos a pedido do Vectra.\nNao negocia.");
   EscreverStatus();
   return INIT_SUCCEEDED;
}

void OnDeinit(const int reason)
{
   EventKillTimer();
   Comment("");
   int h = FileOpen(F_STATUS, FILE_WRITE | FILE_TXT | FILE_ANSI);
   if(h != INVALID_HANDLE) { FileWriteString(h, "bridge|0|0|0|0|0\r\n"); FileClose(h); }   // avisa o Vectra que a ponte saiu
}

void OnTimer()
{
   ProcessarComandos();
   if(GetTickCount() - g_last_status >= 1000)
   {
      g_last_status = GetTickCount();
      EscreverStatus();
   }
}

void OnTick() {}
