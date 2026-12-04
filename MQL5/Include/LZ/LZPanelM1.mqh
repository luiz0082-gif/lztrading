//+------------------------------------------------------------------+
//|                                                  LZPanelM1.mqh   |
//|  LZ Panel - MODELO 1 "AURUM" (painel lateral, ouro sobre preto)  |
//|                                                                  |
//|  Padrao de painel operacional do projeto (modelo 1). Contem:     |
//|   - CLZM1Stats : lucro LIQUIDO REALIZADO dia/semana/mes/ano,     |
//|                  win/loss e payoff a partir do historico.        |
//|   - CLZPanelM1 : painel (objetos nativos, sem imagens/alpha).    |
//|                                                                  |
//|  Itens fixos: lucro do dia liquido (sem flutuante), semana, mes, |
//|  ano, assertividade, win/loss, horario do servidor, estado com   |
//|  motivo, PAUSAR, FECHAR TUDO (imediato)      , minimizar.       |
//|  Slot por tipo de EA: ate 8 linhas livres (SetModule).           |
//|                                                                  |
//|  O painel NAO executa ordens: OnEvent devolve a acao e o EA faz. |
//|  Nao existe controle de Stop Loss aqui (operador opera sem SL).  |
//|  Somente ASCII. Convive com LZPanel.mqh (v2) sem conflito:       |
//|  todos os nomes usam o prefixo LZM1.                             |
//+------------------------------------------------------------------+
#ifndef LZ_PANEL_M1_MQH
#define LZ_PANEL_M1_MQH

//--- cores (tokens)
#ifndef LZM1_BG
#define LZM1_BG        C'11,15,21'
#endif
#ifndef LZM1_BAR
#define LZM1_BAR       C'15,20,27'
#endif
#ifndef LZM1_LINE
#define LZM1_LINE      C'27,33,43'
#endif
#ifndef LZM1_GOLD
#define LZM1_GOLD      C'212,175,106'
#endif
#define LZM1_PROFIT    C'79,227,193'
#define LZM1_LOSS      C'255,107,129'
#define LZM1_WARN      C'240,182,74'
#define LZM1_TEXT      C'232,230,223'
#define LZM1_STRONG    C'244,241,232'
#define LZM1_MUTED     C'139,147,161'

//--- fontes seguras no Windows/MT5
#define LZM1_FONT_NUM  "Consolas Bold"
#define LZM1_FONT_TXT  "Consolas"
#define LZM1_FONT_HEAD "Bahnschrift SemiBold"

#define LZM1_PAD       14
#define LZM1_MAX_ROWS  8
#define LZM1_MAX_WAIT  8   // linhas do bloco "o que estou esperando"
#define LZM1_MAX_FOOT  6   // frases de rodape do bloco (quebram sozinhas)
#define LZM1_MAX_MSG   6   // linhas "o EA diz" (texto do proprio EA)

//--- situacao de cada linha do bloco de espera
#define LZM1_W_OK    0     // condicao cumprida
#define LZM1_W_MISS  1     // ainda falta
#define LZM1_W_BLOCK 2     // bloqueado
#define LZM1_W_INFO  3     // informativo / depende de outra

enum ENUM_LZM1_ACTION
{
   LZM1_ACT_NONE         = 0,  // nada a fazer
   LZM1_ACT_REDRAW       = 1,  // estado visual mudou: chamar Draw()
   LZM1_ACT_PAUSE_TOGGLE = 2,  // usuario clicou PAUSAR/RETOMAR
   LZM1_ACT_CLOSE_ALL    = 3,  // usuario clicou em FECHAR TUDO (imediato)
   LZM1_ACT_EXTRA1       = 4,  // botao extra 1 (so Modelo 2, opcional)
   LZM1_ACT_EXTRA2       = 5   // botao extra 2 (so Modelo 2, opcional)
};

//--- formata dinheiro em pt-BR: +R$ 1.284,50
string LZM1_Money(const double v, const string cur = "R$ ", const bool withSign = true)
{
   long cents = (long)MathRound(MathAbs(v) * 100.0);
   long ip = cents / 100;
   int  fp = (int)(cents % 100);
   string s = IntegerToString(ip), out = "";
   int n = StringLen(s);
   for(int i = 0; i < n; i++)
   {
      out += StringSubstr(s, i, 1);
      int rem = n - 1 - i;
      if(rem > 0 && rem % 3 == 0) out += ".";
   }
   string r = cur + out + "," + (fp < 10 ? "0" : "") + IntegerToString(fp);
   if(!withSign || cents == 0) return r;
   return (v > 0 ? "+" : "-") + r;
}

color LZM1_Tone(const double v)
{
   long cents = (long)MathRound(v * 100.0);
   if(cents > 0) return LZM1_PROFIT;
   if(cents < 0) return LZM1_LOSS;
   return LZM1_TEXT;
}

//==================================================================
// Dados exibidos
//==================================================================
struct SLZM1Data
{
   string eaName;        // ex.: "LZ SCALPER"
   string eaSub;         // ex.: "v1.00 | magic 20260101"
   string stateLabel;    // ATIVO / PAUSADO / BLOQUEADO / FALHA
   color  stateColor;
   string reason;        // por que opera / nao opera
   string clock;         // HH:MM:SS do servidor
   string clockSub;      // "SERVIDOR  TER 17/11"
   double dayNet, floating, weekNet, monthNet, yearNet;
   int    wins, losses;
   double payoff;        // <= 0 => "--"
   bool   paused;
   string currency;
   string modTitle;      // titulo do modulo do EA
   int    modN;          // linhas usadas (0..8)
   string modK[LZM1_MAX_ROWS];
   string modV[LZM1_MAX_ROWS];
   color  modC[LZM1_MAX_ROWS];

   //--- bloco opcional "o que estou esperando" (waitTitle vazio = nao desenha)
   string waitTitle, waitSide;
   color  waitSideC;
   int    waitN, footN;
   int    waitS[LZM1_MAX_WAIT];
   string waitK[LZM1_MAX_WAIT];
   string waitV[LZM1_MAX_WAIT];
   string foot[LZM1_MAX_FOOT];
   color  footC[LZM1_MAX_FOOT];
   int    msgN;                  // linhas que o proprio EA escreve (Comment/painel antigo)
   string msg[LZM1_MAX_MSG];

   //--- meta diaria (item fixo dos dois modelos)
   bool   goalOn;
   double goal;

   void Reset()
   {
      waitTitle = ""; waitSide = ""; waitSideC = LZM1_TEXT; waitN = 0; footN = 0; msgN = 0;
      goalOn = false; goal = 0;
      eaName = "LZ EA"; eaSub = ""; stateLabel = "ATIVO"; stateColor = LZM1_PROFIT;
      reason = ""; clock = "--:--:--"; clockSub = "SERVIDOR";
      dayNet = 0; floating = 0; weekNet = 0; monthNet = 0; yearNet = 0;
      wins = 0; losses = 0; payoff = 0; paused = false; currency = "R$ ";
      modTitle = "MODULO"; modN = 0;
      for(int i = 0; i < LZM1_MAX_ROWS; i++) { modK[i] = ""; modV[i] = ""; modC[i] = LZM1_TEXT; }
   }
   void AddRow(const string k, const string v, const color c = LZM1_TEXT)
   {
      if(modN >= LZM1_MAX_ROWS) return;
      modK[modN] = k; modV[modN] = v; modC[modN] = c; modN++;
   }
   void AddWait(const int st, const string k, const string v)
   {
      if(waitN >= LZM1_MAX_WAIT) return;
      waitS[waitN] = st; waitK[waitN] = k; waitV[waitN] = v; waitN++;
   }
   void AddFoot(const string t, const color c = LZM1_MUTED)
   {
      if(footN >= LZM1_MAX_FOOT || t == "") return;
      foot[footN] = t; footC[footN] = c; footN++;
   }
   void AddMsg(const string t)
   {
      if(msgN >= LZM1_MAX_MSG || t == "") return;
      msg[msgN++] = t;
   }
   SLZM1Data() { Reset(); }
};

//==================================================================
// Utilitarios do bloco "o que estou esperando" (usados pelos 2 modelos)
//==================================================================
string LZM1_Fit(const string t, const int maxChars)
{
   if(StringLen(t) <= maxChars) return t;
   return StringSubstr(t, 0, MathMax(1, maxChars - 2)) + "..";
}

// quebra o texto em linhas de ate maxChars, sem cortar (ate maxL linhas)
int LZM1_Wrap(const string t, const int maxChars, string &out[], const int maxL)
{
   ArrayResize(out, 0);
   string rest = t;
   int n = 0;
   while(StringLen(rest) > 0 && n < maxL)
   {
      string line = rest;
      if(StringLen(rest) > maxChars)
      {
         int cut = -1;
         for(int i = maxChars; i > 0; i--)
            if(StringGetCharacter(rest, i) == ' ') { cut = i; break; }
         if(cut < 0) cut = maxChars;
         line = StringSubstr(rest, 0, cut);
         rest = StringSubstr(rest, cut);
         StringTrimLeft(rest);
      }
      else rest = "";
      if(n == maxL - 1 && StringLen(rest) > 0) line = LZM1_Fit(line + " " + rest, maxChars);
      ArrayResize(out, n + 1);
      out[n++] = line;
   }
   return n;
}

string LZM1_Dur(long sec)
{
   if(sec < 0) sec = 0;
   if(sec < 60)    return IntegerToString((int)sec) + "s";
   if(sec < 3600)  return IntegerToString((int)(sec / 60)) + "min";
   if(sec < 86400) return StringFormat("%dh%02d", (int)(sec / 3600), (int)((sec % 3600) / 60));
   return StringFormat("%dd %dh", (int)(sec / 86400), (int)((sec % 86400) / 3600));
}

// mercado aberto pelas sessoes de negociacao declaradas pela corretora
bool LZM1_MarketOpen(const string lzSym)
{
   datetime now = TimeTradeServer();
   if(now <= 0) now = TimeCurrent();
   MqlDateTime t; TimeToStruct(now, t);
   int sec = t.hour * 3600 + t.min * 60 + t.sec;
   datetime f = 0, to = 0;
   for(int i = 0; i < 10; i++)
   {
      if(!SymbolInfoSessionTrade(lzSym, (ENUM_DAY_OF_WEEK)t.day_of_week, i, f, to)) break;
      int a = (int)f, b = (int)to;
      if(b <= a) b = 86400;
      if(sec >= a && sec < b) return true;
   }
   return false;
}

// ultima entrada do EA (magic lo..hi; lo < 0 = todos) nos ultimos 30 dias
datetime LZM1_LastEntry(const long lo, const long hi, const string lzSym)
{
   datetime now = TimeCurrent();
   if(!HistorySelect(now - 30 * 86400, now + 86400)) return 0;
   for(int i = HistoryDealsTotal() - 1; i >= 0; i--)
   {
      ulong tk = HistoryDealGetTicket(i);
      if(tk == 0) continue;
      if(HistoryDealGetInteger(tk, DEAL_ENTRY) != DEAL_ENTRY_IN) continue;
      if(lzSym != "" && HistoryDealGetString(tk, DEAL_SYMBOL) != lzSym) continue;
      long mg = HistoryDealGetInteger(tk, DEAL_MAGIC);
      if(lo >= 0 && (mg < lo || mg > (hi >= lo ? hi : lo))) continue;
      return (datetime)HistoryDealGetInteger(tk, DEAL_TIME);
   }
   return 0;
}

// linha de "sinal de vida": conexao, algo, ticks (para o rodape do bloco)
string LZM1_LifeText(const string lzSym, color &c)
{
   c = LZM1_MUTED;
   if(!TerminalInfoInteger(TERMINAL_CONNECTED)) { c = LZM1_LOSS; return "SEM CONEXAO com a corretora"; }
   if(!TerminalInfoInteger(TERMINAL_TRADE_ALLOWED) || !MQLInfoInteger(MQL_TRADE_ALLOWED))
   { c = LZM1_LOSS; return "ALGOTRADING DESLIGADO: o EA nao consegue enviar ordens"; }
   MqlTick q; ZeroMemory(q); SymbolInfoTick(lzSym, q);
   datetime now = TimeTradeServer();
   long age = q.time > 0 ? (long)(now - q.time) : 999999;
   if(age > 90) { c = LZM1_WARN; return "Sem ticks ha " + LZM1_Dur(age) + " (mercado parado ou fechado)"; }
   return "";
}

// bloco generico, usado quando o EA nao informa as proprias condicoes
void LZM1_AutoWait(SLZM1Data &d, const long lo, const long hi, const bool paused)
{
   int n = 0; double vol = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong tk = PositionGetTicket(i);
      if(tk == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      long mg = PositionGetInteger(POSITION_MAGIC);
      if(lo >= 0 && (mg < lo || mg > (hi >= lo ? hi : lo))) continue;
      n++; vol += PositionGetDouble(POSITION_VOLUME);
   }
   d.waitTitle = "O QUE ESTOU ESPERANDO";
   d.waitSide  = n > 0 ? "POSICIONADO" : "SEM POSICAO";
   d.waitSideC = n > 0 ? LZM1_WARN : LZM1_TEXT;
   d.waitN = 0; d.footN = 0;

   bool con  = (bool)TerminalInfoInteger(TERMINAL_CONNECTED);
   bool algo = (bool)TerminalInfoInteger(TERMINAL_TRADE_ALLOWED) && (bool)MQLInfoInteger(MQL_TRADE_ALLOWED);
   d.AddWait(con ? LZM1_W_OK : LZM1_W_BLOCK, "Conexao", con ? "conectado" : "SEM CONEXAO");
   d.AddWait(algo ? LZM1_W_OK : LZM1_W_BLOCK, "AlgoTrading", algo ? "ligado" : "DESLIGADO");

   MqlTick q; ZeroMemory(q); SymbolInfoTick(_Symbol, q);
   long age = q.time > 0 ? (long)(TimeTradeServer() - q.time) : 999999;
   if(!LZM1_MarketOpen(_Symbol))  d.AddWait(LZM1_W_BLOCK, "Mercado", "fechado");
   else if(age > 180)             d.AddWait(LZM1_W_MISS,  "Mercado", "sem ticks ha " + LZM1_Dur(age));
   else                           d.AddWait(LZM1_W_OK,    "Mercado", "aberto");

   d.AddWait(paused ? LZM1_W_BLOCK : LZM1_W_OK, "Pausa do painel", paused ? "PAUSADO" : "nao");

   double pt = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
   d.AddWait(LZM1_W_INFO, "Spread", (pt > 0 && q.ask > 0 && q.bid > 0) ? StringFormat("%.0f pts", (q.ask - q.bid) / pt) : "-");
   d.AddWait(LZM1_W_INFO, "Posicao", n > 0 ? StringFormat("%d | %.2f lote", n, vol) : "nenhuma");
}

//==================================================================
// Estatisticas realizadas (historico de deals)
//   REALIZADO = so posicoes (ou partes) FECHADAS. Cada deal de saida
//   leva profit + commission + swap + fee da saida + a parte da
//   comissao/fee da ENTRADA proporcional ao volume fechado.
//   A comissao de entrada de posicao ainda ABERTA nao entra (antes
//   entrava e o "liquido realizado" ficava menor que o real).
//   Saida conta pelo position id da entrada do EA (pega fechamento
//   manual/servidor com magic 0) ou, sem entrada registrada, pelo magic.
//   win/loss usa o mesmo liquido completo de cada saida.
//   Periodos usam a hora do SERVIDOR; semana comeca na segunda.
//==================================================================
class CLZM1Ledger
{
private:
   long   m_id[];
   double m_cost[], m_vol[];
   int    m_n;
   int Find(const long id) const
   {
      for(int i = m_n - 1; i >= 0; i--) if(m_id[i] == id) return i;
      return -1;
   }
public:
   CLZM1Ledger() : m_n(0) {}
   void Clear() { m_n = 0; }
   void AddIn(const long id, const double cost, const double vol)
   {
      int k = Find(id);
      if(k < 0)
      {
         k = m_n++;
         if(ArraySize(m_id) < m_n) { ArrayResize(m_id, m_n, 256); ArrayResize(m_cost, m_n, 256); ArrayResize(m_vol, m_n, 256); }
         m_id[k] = id; m_cost[k] = 0; m_vol[k] = 0;
      }
      m_cost[k] += cost; m_vol[k] += vol;
   }
   bool Known(const long id) const { return Find(id) >= 0; }
   // custo de entrada que cabe a uma saida de 'vol' lotes (consome o saldo)
   double TakeIn(const long id, const double vol)
   {
      int k = Find(id);
      if(k < 0 || m_vol[k] <= 0) return 0;
      double f = (vol >= m_vol[k]) ? 1.0 : vol / m_vol[k];
      double c = m_cost[k] * f;
      m_cost[k] -= c; m_vol[k] -= MathMin(vol, m_vol[k]);
      return c;
   }
   // percorre o historico JA selecionado. Devolve false se o deal nao conta.
   // Deal de entrada: registra e devolve false. Saida: net = liquido realizado completo.
   bool Deal(const ulong tk, const long magic, const long magicHi, const string symbol, double &net, bool &isOut)
   {
      net = 0; isOut = false;
      long type = HistoryDealGetInteger(tk, DEAL_TYPE);
      if(type != DEAL_TYPE_BUY && type != DEAL_TYPE_SELL) return false;
      if(symbol != "" && HistoryDealGetString(tk, DEAL_SYMBOL) != symbol) return false;
      long mg = HistoryDealGetInteger(tk, DEAL_MAGIC);
      bool mOk = (magic < 0) || (magicHi >= 0 ? (mg >= magic && mg <= magicHi) : (mg == magic));
      long entry = HistoryDealGetInteger(tk, DEAL_ENTRY);
      long pid = HistoryDealGetInteger(tk, DEAL_POSITION_ID);
      double vol = HistoryDealGetDouble(tk, DEAL_VOLUME);
      double own = HistoryDealGetDouble(tk, DEAL_PROFIT) + HistoryDealGetDouble(tk, DEAL_COMMISSION)
                 + HistoryDealGetDouble(tk, DEAL_SWAP)   + HistoryDealGetDouble(tk, DEAL_FEE);
      if(entry == DEAL_ENTRY_IN)
      {
         if(mOk) AddIn(pid, HistoryDealGetDouble(tk, DEAL_COMMISSION) + HistoryDealGetDouble(tk, DEAL_FEE), vol);
         return false;
      }
      if(entry != DEAL_ENTRY_OUT && entry != DEAL_ENTRY_OUT_BY && entry != DEAL_ENTRY_INOUT) return false;
      if(!mOk && !Known(pid)) return false;
      net = own + TakeIn(pid, vol);
      isOut = true;
      return true;
   }
};

class CLZM1Stats
{
public:
   double day, week, month, year;
   int    wins, losses;
   double sumWin, sumLoss;
   bool   ok;

   CLZM1Stats() : day(0), week(0), month(0), year(0), wins(0), losses(0), sumWin(0), sumLoss(0), ok(false) {}

   double Payoff() const
   {
      if(wins <= 0 || losses <= 0 || sumLoss >= 0.0) return 0.0;
      return (sumWin / wins) / (MathAbs(sumLoss) / losses);
   }
   double HitRate() const
   {
      int n = wins + losses;
      return n > 0 ? 100.0 * wins / n : 0.0;
   }

   // magic < 0 = todos; symbol "" = todos; magicHi >= 0 = faixa magic..magicHi
   bool Refresh(const long magic, const string symbol, const datetime now, const long magicHi = -1)
   {
      MqlDateTime t;
      TimeToStruct(now, t);
      t.hour = 0; t.min = 0; t.sec = 0;
      datetime dayStart = StructToTime(t);
      datetime weekStart = dayStart - (datetime)(((t.day_of_week + 6) % 7) * 86400);
      MqlDateTime m = t; m.day = 1;
      datetime monthStart = StructToTime(m);
      MqlDateTime y = t; y.mon = 1; y.day = 1;
      datetime yearStart = StructToTime(y);

      ok = HistorySelect(yearStart, now + 86400);
      day = week = month = year = 0; wins = losses = 0; sumWin = sumLoss = 0;
      if(!ok) return false;

      CLZM1Ledger lg;
      int total = HistoryDealsTotal();
      for(int i = 0; i < total; i++)
      {
         ulong tk = HistoryDealGetTicket(i);
         if(tk == 0) continue;
         double net; bool isOut;
         if(!lg.Deal(tk, magic, magicHi, symbol, net, isOut)) continue;

         datetime dt = (datetime)HistoryDealGetInteger(tk, DEAL_TIME);
         year += net;
         if(dt >= monthStart) month += net;
         if(dt >= weekStart)  week  += net;
         if(dt >= dayStart)
         {
            day += net;
            if(net > 0)      { wins++;   sumWin  += net; }
            else if(net < 0) { losses++; sumLoss += net; }
         }
      }
      return true;
   }
};

//==================================================================
// Painel
//==================================================================
class CLZPanelM1
{
private:
   string   m_p;
   int      m_x, m_y, m_w;
   int      m_cy;
   int      m_nr, m_nl, m_maxr, m_maxl;
   bool     m_min;
   int      m_lastH;
   string   m_sig;
   string   m_used;

   double   m_k;       // escala automatica pela altura do grafico (1.00 a 1.25)
   int      m_fullH;   // altura do painel completo, sem escala
   double   m_kFix;    // escala fixa escolhida pelo usuario (<= 0 = automatica)

   int S(const int v) const { return (int)MathRound(v * m_k); }
   void AutoScale()
   {
      if(m_kFix > 0) { m_k = m_kFix; return; }
      double k = 1.25;
      int ch = (int)ChartGetInteger(0, CHART_HEIGHT_IN_PIXELS);
      if(m_fullH > 0 && ch > 0) k = (double)(ch - m_y - 6) / m_fullH;
      k = MathFloor(MathMax(1.0, MathMin(1.25, k)) * 20.0) / 20.0;
      m_k = k;
   }

   string Name(const string kind, const int i) { return m_p + kind + IntegerToString(i); }

   void SetI(const string n, const ENUM_OBJECT_PROPERTY_INTEGER prop, const long v)
   {
      if(ObjectGetInteger(0, n, prop) != v) ObjectSetInteger(0, n, prop, v);
   }
   void SetS(const string n, const ENUM_OBJECT_PROPERTY_STRING prop, const string v)
   {
      if(ObjectGetString(0, n, prop) != v) ObjectSetString(0, n, prop, v);
   }

   void Rect(const int x, const int y, const int w, const int h, const color bg, const color border)
   {
      string n = Name("r", m_nr++);
      if(ObjectFind(0, n) < 0)
      {
         ObjectCreate(0, n, OBJ_RECTANGLE_LABEL, 0, 0, 0);
         ObjectSetInteger(0, n, OBJPROP_CORNER, CORNER_LEFT_UPPER);
         ObjectSetInteger(0, n, OBJPROP_SELECTABLE, false);
         ObjectSetInteger(0, n, OBJPROP_HIDDEN, true);
         ObjectSetInteger(0, n, OBJPROP_BACK, false);
         ObjectSetInteger(0, n, OBJPROP_BORDER_TYPE, BORDER_FLAT);
      }
      SetI(n, OBJPROP_XDISTANCE, m_x + S(x));
      SetI(n, OBJPROP_YDISTANCE, m_y + S(y));
      SetI(n, OBJPROP_XSIZE, MathMax(1, S(x + w) - S(x)));
      SetI(n, OBJPROP_YSIZE, MathMax(1, S(y + h) - S(y)));
      SetI(n, OBJPROP_BGCOLOR, bg);
      SetI(n, OBJPROP_COLOR, border);
      if(m_nr > m_maxr) m_maxr = m_nr;
   }

   void Text(const int x, const int y, const string t, const color c, const int size,
             const ENUM_ANCHOR_POINT anchor, const string font)
   {
      string n = Name("l", m_nl++);
      if(ObjectFind(0, n) < 0)
      {
         ObjectCreate(0, n, OBJ_LABEL, 0, 0, 0);
         ObjectSetInteger(0, n, OBJPROP_CORNER, CORNER_LEFT_UPPER);
         ObjectSetInteger(0, n, OBJPROP_SELECTABLE, false);
         ObjectSetInteger(0, n, OBJPROP_HIDDEN, true);
         ObjectSetInteger(0, n, OBJPROP_BACK, false);
      }
      SetI(n, OBJPROP_ANCHOR, anchor);
      SetI(n, OBJPROP_XDISTANCE, m_x + S(x));
      SetI(n, OBJPROP_YDISTANCE, m_y + S(y));
      SetI(n, OBJPROP_COLOR, c);
      SetI(n, OBJPROP_FONTSIZE, S(size));
      SetS(n, OBJPROP_FONT, font);
      SetS(n, OBJPROP_TEXT, t);
      if(m_nl > m_maxl) m_maxl = m_nl;
   }
   void TL(const int x, const int y, const string t, const color c, const int size = 9, const string font = LZM1_FONT_TXT)
   { Text(x, y, t, c, size, ANCHOR_LEFT_UPPER, font); }
   void TR(const int x, const int y, const string t, const color c, const int size = 9, const string font = LZM1_FONT_TXT)
   { Text(x, y, t, c, size, ANCHOR_RIGHT_UPPER, font); }

   void Btn(const string id, const int x, const int y, const int w, const int h,
            const string text, const color accent, const bool filled, const int fsize = 8)
   {
      string n = m_p + id;
      if(ObjectFind(0, n) < 0)
      {
         ObjectCreate(0, n, OBJ_BUTTON, 0, 0, 0);
         ObjectSetInteger(0, n, OBJPROP_CORNER, CORNER_LEFT_UPPER);
         ObjectSetInteger(0, n, OBJPROP_SELECTABLE, false);
         ObjectSetInteger(0, n, OBJPROP_HIDDEN, true);
         ObjectSetInteger(0, n, OBJPROP_ZORDER, 10);
      }
      SetI(n, OBJPROP_XDISTANCE, m_x + S(x));
      SetI(n, OBJPROP_YDISTANCE, m_y + S(y));
      SetI(n, OBJPROP_XSIZE, S(w));
      SetI(n, OBJPROP_YSIZE, S(h));
      SetI(n, OBJPROP_BGCOLOR, filled ? accent : LZM1_BG);
      SetI(n, OBJPROP_BORDER_COLOR, accent);
      SetI(n, OBJPROP_COLOR, filled ? C'26,10,14' : accent);
      SetI(n, OBJPROP_FONTSIZE, S(fsize));
      SetS(n, OBJPROP_FONT, LZM1_FONT_HEAD);
      SetS(n, OBJPROP_TEXT, text);
      SetI(n, OBJPROP_STATE, false);
      m_used += ";" + id + ";";
   }

   string Fit(const string t, const int maxChars) { return LZM1_Fit(t, maxChars); }
   int Wrap(const string t, const int maxChars, string &out[], const int maxL) { return LZM1_Wrap(t, maxChars, out, maxL); }

   void Hair(const int y) { Rect(0, y, m_w, 1, LZM1_LINE, LZM1_LINE); }

   void Reset()
   {
      ObjectsDeleteAll(0, m_p);
      m_maxr = m_maxl = 0; m_lastH = 96; m_sig = "";
   }

public:
   CLZPanelM1() : m_p("LZM1_"), m_x(16), m_y(24), m_w(340), m_cy(0), m_nr(0), m_nl(0),
                  m_maxr(0), m_maxl(0), m_min(false),
                  m_lastH(96), m_sig(""), m_used(""), m_k(1.0), m_fullH(0), m_kFix(0) {}

   //--- escala: automatica (pela altura do grafico) ou fixa (qualquer valor maior que zero)
   void SetScale(const bool autoMode, const double fixedScale)
   { m_kFix = (!autoMode && fixedScale > 0) ? fixedScale : 0; }

   //--- prefixo unico por instancia (ex.: "LZM1_"+symbol+magic+"_")
   void Init(const string prefix, const int x, const int y, const int w = 340)
   {
      m_p = prefix; m_x = x; m_y = y; m_w = (int)MathMax(300, MathMin(420, w));
      string gv = m_p + "min";
      m_min = GlobalVariableCheck(gv) && GlobalVariableGet(gv) > 0.5;
      Reset();
   }
   void Destroy() { ObjectsDeleteAll(0, m_p); m_maxr = m_maxl = 0; }
   bool Minimized() const { return m_min; }

   //--- chamar em OnChartEvent
   ENUM_LZM1_ACTION OnEvent(const int id, const string &sparam)
   {
      if(id != CHARTEVENT_OBJECT_CLICK) return LZM1_ACT_NONE;
      if(StringFind(sparam, m_p) != 0) return LZM1_ACT_NONE;
      string b = StringSubstr(sparam, StringLen(m_p));
      if(b == "min" || b == "pause" || b == "close")
         ObjectSetInteger(0, sparam, OBJPROP_STATE, false);

      if(b == "min")
      {
         m_min = !m_min;
         GlobalVariableSet(m_p + "min", m_min ? 1.0 : 0.0);
         return LZM1_ACT_REDRAW;
      }
      if(b == "pause")  return LZM1_ACT_PAUSE_TOGGLE;
      if(b == "close")  return LZM1_ACT_CLOSE_ALL;   // imediato, sem confirmacao
      return LZM1_ACT_NONE;
   }

   //--- desenha um frame completo (layout compacto: botoes no topo, sempre visiveis)
   void Draw(const SLZM1Data &d)
   {
      // quebras de linha calculadas antes: mudanca de altura recria os objetos
      int chars = (m_w - 2 * LZM1_PAD) / 6;
      string rl[];
      int nr = Wrap(d.reason, chars, rl, 3);
      string fl[];
      color  fc[];
      int nf = 0;
      for(int i = 0; i < d.footN; i++)
      {
         string tmp[];
         int k = Wrap(d.foot[i], chars, tmp, 2);
         for(int j = 0; j < k; j++)
         {
            ArrayResize(fl, nf + 1); ArrayResize(fc, nf + 1);
            fl[nf] = tmp[j]; fc[nf] = d.footC[i]; nf++;
         }
      }
      int nm = d.msgN;
      bool hasWait = (d.waitTitle != "");
      string sig = (m_min ? "1" : "0") + IntegerToString(d.modN) + "." + IntegerToString(nr) + "." +
                   (hasWait ? IntegerToString(d.waitN) + "." + IntegerToString(nf) + "." + IntegerToString(nm) : "x") +
                   "." + IntegerToString((int)ChartGetInteger(0, CHART_HEIGHT_IN_PIXELS) / 40);
      if(sig != m_sig) { ObjectsDeleteAll(0, m_p); m_maxr = m_maxl = 0; m_sig = sig; }

      AutoScale();
      m_nr = 0; m_nl = 0; m_used = "";
      int w = m_w;
      int cy = 0;

      // fundo + faixa dourada
      Rect(0, 0, w, m_lastH, LZM1_BG, LZM1_LINE);
      Rect(0, 0, w, 2, LZM1_GOLD, LZM1_GOLD);

      // cabecalho
      Rect(LZM1_PAD, 8, 26, 26, LZM1_BG, LZM1_GOLD);
      Text(LZM1_PAD + 13, 14, "LZ", LZM1_GOLD, 8, ANCHOR_UPPER, LZM1_FONT_HEAD);
      TL(48, 6, Fit(d.eaName, (w - 48 - 48) / 7), LZM1_STRONG, 9, LZM1_FONT_HEAD);
      TL(48, 23, Fit(d.eaSub, (w - 48 - 48) / 6), LZM1_MUTED, 7);
      Btn("min", w - 38, 10, 26, 22, m_min ? "+" : "-", LZM1_GOLD, false, 9);

      // barra de estado + relogio
      cy = 40;
      Rect(0, cy, w, 32, LZM1_BAR, LZM1_LINE);
      Rect(LZM1_PAD, cy + 12, 8, 8, d.stateColor, d.stateColor);
      TL(LZM1_PAD + 14, cy + 8, Fit(d.stateLabel, (w - 2 * LZM1_PAD - 14 - 92) / 8), d.stateColor, 9, LZM1_FONT_HEAD);
      TR(w - LZM1_PAD, cy + 2, d.clock, LZM1_STRONG, 10, LZM1_FONT_NUM);
      TR(w - LZM1_PAD, cy + 19, d.clockSub, LZM1_MUTED, 6, LZM1_FONT_HEAD);
      cy += 32;

      // acoes logo no topo
      int bwid = (w - 2 * LZM1_PAD - 8) / 2;
      Btn("pause", LZM1_PAD, cy + 5, bwid, 24, d.paused ? "RETOMAR" : "PAUSAR", LZM1_GOLD, false);
      Btn("close", LZM1_PAD + bwid + 8, cy + 5, bwid, 24, "FECHAR TUDO", LZM1_LOSS, false);
      cy += 34; Hair(cy); cy += 1;

      if(m_min)
      {
         TL(LZM1_PAD, cy + 8, "DIA LIQUIDO", LZM1_GOLD, 7, LZM1_FONT_HEAD);
         TR(w - LZM1_PAD, cy + 5, LZM1_Money(d.dayNet, d.currency), LZM1_Tone(d.dayNet), 11, LZM1_FONT_NUM);
         cy += 28;
         Finish(cy);
         return;
      }

      // motivo de estado (quebra em ate 3 linhas, sem cortar)
      if(nr > 0)
      {
         for(int i = 0; i < nr; i++) TL(LZM1_PAD, cy + 5 + i * 12, rl[i], LZM1_MUTED, 7);
         cy += 12 + nr * 12; Hair(cy); cy += 1;
      }

      // o que o EA esta esperando
      if(hasWait)
      {
         Rect(0, cy, 3, 20 + d.waitN * 15 + (nm > 0 ? 17 + nm * 12 : 0) + (nf > 0 ? 6 + nf * 12 : 0) + 4, LZM1_GOLD, LZM1_GOLD);
         TL(LZM1_PAD, cy + 5, d.waitTitle, LZM1_GOLD, 7, LZM1_FONT_HEAD);
         TR(w - LZM1_PAD, cy + 5, d.waitSide, d.waitSideC, 7, LZM1_FONT_HEAD);
         cy += 20;
         for(int i = 0; i < d.waitN; i++)
         {
            string tag = "OK";
            color  tc  = LZM1_PROFIT;
            if(d.waitS[i] == LZM1_W_MISS)       { tag = "FALTA"; tc = LZM1_WARN; }
            else if(d.waitS[i] == LZM1_W_BLOCK) { tag = "TRAVA"; tc = LZM1_LOSS; }
            else if(d.waitS[i] == LZM1_W_INFO)  { tag = "--";    tc = LZM1_MUTED; }
            TL(LZM1_PAD, cy + 1, tag, tc, 7, LZM1_FONT_NUM);
            TL(LZM1_PAD + 40, cy + 1, Fit(d.waitK[i], 20), d.waitS[i] == LZM1_W_OK ? LZM1_MUTED : LZM1_TEXT, 7);
            TR(w - LZM1_PAD, cy + 1, Fit(d.waitV[i], (w - 2 * LZM1_PAD - 40) / 6 - 18), d.waitS[i] == LZM1_W_OK ? LZM1_TEXT : tc, 7);
            cy += 15;
         }
         if(nm > 0)
         {
            TL(LZM1_PAD, cy + 4, "O EA DIZ", LZM1_GOLD, 6, LZM1_FONT_HEAD);
            cy += 17;
            for(int i = 0; i < nm; i++) { TL(LZM1_PAD, cy, Fit(d.msg[i], chars), LZM1_TEXT, 7); cy += 12; }
         }
         if(nf > 0)
         {
            Rect(LZM1_PAD, cy + 2, w - 2 * LZM1_PAD, 1, LZM1_LINE, LZM1_LINE);
            cy += 6;
            for(int i = 0; i < nf; i++) { TL(LZM1_PAD, cy, fl[i], fc[i], 7); cy += 12; }
         }
         cy += 4; Hair(cy); cy += 1;
      }

      // lucro do dia + flutuante + meta
      TL(LZM1_PAD, cy + 5, "LUCRO DO DIA (REALIZADO)", LZM1_GOLD, 6, LZM1_FONT_HEAD);
      TL(LZM1_PAD, cy + 18, LZM1_Money(d.dayNet, d.currency), LZM1_Tone(d.dayNet), 14, LZM1_FONT_NUM);
      TR(w - LZM1_PAD, cy + 5, "FLUTUANTE", LZM1_MUTED, 6, LZM1_FONT_HEAD);
      TR(w - LZM1_PAD, cy + 21, LZM1_Money(d.floating, d.currency), LZM1_Tone(d.floating), 9, LZM1_FONT_NUM);
      cy += 42;
      int gbw = w - 2 * LZM1_PAD;
      TL(LZM1_PAD, cy, "META DO DIA", LZM1_MUTED, 6, LZM1_FONT_HEAD);
      int gw = 0;
      if(d.goalOn && d.goal > 0)
      {
         bool hit = d.dayNet >= d.goal;
         string gt = LZM1_Money(d.goal, d.currency, false) + (hit ? "  BATIDA" : "  falta " + LZM1_Money(d.goal - d.dayNet, d.currency, false));
         TR(w - LZM1_PAD, cy - 1, Fit(gt, (gbw - 80) / 6), hit ? LZM1_PROFIT : LZM1_TEXT, 7);
         gw = (int)MathRound(gbw * MathMax(0.0, MathMin(1.0, d.dayNet / d.goal)));
      }
      else
         TR(w - LZM1_PAD, cy - 1, "desligada", LZM1_MUTED, 7);
      Rect(LZM1_PAD, cy + 13, gbw, 3, LZM1_LINE, LZM1_LINE);
      Rect(LZM1_PAD, cy + 13, MathMax(1, gw), 3, gw > 0 ? LZM1_GOLD : LZM1_LINE, gw > 0 ? LZM1_GOLD : LZM1_LINE);
      cy += 22; Hair(cy); cy += 1;

      // semana / mes / ano
      int cw = w / 3;
      string pl[3] = {"SEMANA", "MES", "ANO"};
      double pv[3];
      pv[0] = d.weekNet; pv[1] = d.monthNet; pv[2] = d.yearNet;
      for(int i = 0; i < 3; i++)
      {
         if(i > 0) Rect(i * cw, cy, 1, 32, LZM1_LINE, LZM1_LINE);
         TL(i * cw + LZM1_PAD, cy + 4, pl[i], LZM1_MUTED, 6, LZM1_FONT_HEAD);
         TL(i * cw + LZM1_PAD, cy + 16, LZM1_Money(pv[i], d.currency), LZM1_Tone(pv[i]), 7, LZM1_FONT_NUM);
      }
      cy += 32; Hair(cy); cy += 1;

      // assertividade + win/loss/payoff
      int n = d.wins + d.losses;
      double rate = n > 0 ? 100.0 * d.wins / n : 0.0;
      string rs = n > 0 ? DoubleToString(rate, 1) + "%" : "--";
      StringReplace(rs, ".", ",");
      string pay = d.payoff > 0 ? DoubleToString(d.payoff, 2) : "--";
      StringReplace(pay, ".", ",");
      TL(LZM1_PAD, cy + 5, "ACERTO HOJE " + rs, LZM1_STRONG, 7, LZM1_FONT_NUM);
      TL(LZM1_PAD + cw + 14, cy + 5, "WIN " + IntegerToString(d.wins), LZM1_PROFIT, 7, LZM1_FONT_NUM);
      TL(LZM1_PAD + cw + 68, cy + 5, "LOSS " + IntegerToString(d.losses), LZM1_LOSS, 7, LZM1_FONT_NUM);
      TR(w - LZM1_PAD, cy + 5, "PAYOFF " + pay, LZM1_TEXT, 7, LZM1_FONT_NUM);
      int ww = n > 0 ? (int)MathRound(gbw * rate / 100.0) : 0;
      Rect(LZM1_PAD, cy + 21, gbw, 4, n > 0 ? LZM1_LOSS : LZM1_LINE, n > 0 ? LZM1_LOSS : LZM1_LINE);
      Rect(LZM1_PAD, cy + 21, MathMax(1, ww), 4, ww > 0 ? LZM1_PROFIT : LZM1_LINE, ww > 0 ? LZM1_PROFIT : LZM1_LINE);
      cy += 31; Hair(cy); cy += 1;

      // modulo especifico do EA (so as linhas que couberem na tela)
      if(d.modN > 0)
      {
         int room = (int)(((int)ChartGetInteger(0, CHART_HEIGHT_IN_PIXELS) - m_y - 6) / m_k) - cy - 23;
         m_fullH = cy + 23 + d.modN * 15;
         int fit = (int)MathMax(0, MathMin(d.modN, room / 15));
         if(fit > 0)
         {
            TL(LZM1_PAD, cy + 5, d.modTitle, LZM1_GOLD, 6, LZM1_FONT_HEAD);
            cy += 19;
            for(int i = 0; i < fit; i++)
            {
               TL(LZM1_PAD, cy, d.modK[i], LZM1_MUTED, 7);
               TR(w - LZM1_PAD, cy, Fit(d.modV[i], 30), d.modC[i], 7);
               cy += 15;
            }
            cy += 4;
         }
      }
      else m_fullH = cy;
      Finish(cy);
   }

private:
   void Finish(const int cy)
   {
      m_lastH = cy;
      SetI(Name("r", 0), OBJPROP_YSIZE, MathMax(1, S(cy)));
      for(int i = m_nr; i < m_maxr; i++) ObjectDelete(0, Name("r", i));
      for(int i = m_nl; i < m_maxl; i++) ObjectDelete(0, Name("l", i));
      m_maxr = m_nr; m_maxl = m_nl;
      string ids[5] = {"min", "pause", "close", "cancel", "ok"};
      for(int i = 0; i < 5; i++)
         if(StringFind(m_used, ";" + ids[i] + ";") < 0) ObjectDelete(0, m_p + ids[i]);
      ChartRedraw(0);
   }
};

#endif
