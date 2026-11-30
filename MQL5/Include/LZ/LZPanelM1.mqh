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

   void Reset()
   {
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
   SLZM1Data() { Reset(); }
};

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
      SetI(n, OBJPROP_XDISTANCE, m_x + x);
      SetI(n, OBJPROP_YDISTANCE, m_y + y);
      SetI(n, OBJPROP_XSIZE, MathMax(1, w));
      SetI(n, OBJPROP_YSIZE, MathMax(1, h));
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
      SetI(n, OBJPROP_XDISTANCE, m_x + x);
      SetI(n, OBJPROP_YDISTANCE, m_y + y);
      SetI(n, OBJPROP_COLOR, c);
      SetI(n, OBJPROP_FONTSIZE, size);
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
      SetI(n, OBJPROP_XDISTANCE, m_x + x);
      SetI(n, OBJPROP_YDISTANCE, m_y + y);
      SetI(n, OBJPROP_XSIZE, w);
      SetI(n, OBJPROP_YSIZE, h);
      SetI(n, OBJPROP_BGCOLOR, filled ? accent : LZM1_BG);
      SetI(n, OBJPROP_BORDER_COLOR, accent);
      SetI(n, OBJPROP_COLOR, filled ? C'26,10,14' : accent);
      SetI(n, OBJPROP_FONTSIZE, fsize);
      SetS(n, OBJPROP_FONT, LZM1_FONT_HEAD);
      SetS(n, OBJPROP_TEXT, text);
      SetI(n, OBJPROP_STATE, false);
      m_used += ";" + id + ";";
   }

   string Fit(const string t, const int maxChars)
   {
      if(StringLen(t) <= maxChars) return t;
      return StringSubstr(t, 0, MathMax(1, maxChars - 2)) + "..";
   }

   void Hair(const int y) { Rect(0, y, m_w, 1, LZM1_LINE, LZM1_LINE); }

   void Reset()
   {
      ObjectsDeleteAll(0, m_p);
      m_maxr = m_maxl = 0; m_lastH = 96; m_sig = "";
   }

public:
   CLZPanelM1() : m_p("LZM1_"), m_x(16), m_y(24), m_w(340), m_cy(0), m_nr(0), m_nl(0),
                  m_maxr(0), m_maxl(0), m_min(false),
                  m_lastH(96), m_sig(""), m_used("") {}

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

   //--- desenha um frame completo
   void Draw(const SLZM1Data &d)
   {

      string sig = (m_min ? "1" : "0") + IntegerToString(d.modN);
      if(sig != m_sig) { ObjectsDeleteAll(0, m_p); m_maxr = m_maxl = 0; m_sig = sig; }

      m_nr = 0; m_nl = 0; m_used = "";
      int w = m_w;
      int cy = 0;

      // fundo + faixa dourada
      Rect(0, 0, w, m_lastH, LZM1_BG, LZM1_LINE);
      Rect(0, 0, w, 2, LZM1_GOLD, LZM1_GOLD);

      // cabecalho
      Rect(LZM1_PAD, 12, 30, 30, LZM1_BG, LZM1_GOLD);
      Text(LZM1_PAD + 15, 19, "LZ", LZM1_GOLD, 9, ANCHOR_UPPER, LZM1_FONT_HEAD);
      TL(54, 10, d.eaName, LZM1_STRONG, 10, LZM1_FONT_HEAD);
      TL(54, 29, Fit(d.eaSub, (w - 54 - 60) / 7), LZM1_MUTED, 8);
      Btn("min", w - 44, 15, 30, 24, m_min ? "+" : "-", LZM1_GOLD, false, 10);

      // barra de estado + relogio
      cy = 54;
      Rect(0, cy, w, 44, LZM1_BAR, LZM1_LINE);
      Rect(LZM1_PAD, cy + 18, 8, 8, d.stateColor, d.stateColor);
      TL(LZM1_PAD + 14, cy + 14, Fit(d.stateLabel, (w - 2 * LZM1_PAD - 14 - 92) / 8), d.stateColor, 9, LZM1_FONT_HEAD);
      TR(w - LZM1_PAD, cy + 5, d.clock, LZM1_STRONG, 12, LZM1_FONT_NUM);
      TR(w - LZM1_PAD, cy + 28, d.clockSub, LZM1_MUTED, 7, LZM1_FONT_HEAD);
      cy += 44;

      if(m_min)
      {
         Rect(0, cy, w, 34, LZM1_BG, LZM1_LINE);
         TL(LZM1_PAD, cy + 11, "DIA LIQUIDO", LZM1_GOLD, 7, LZM1_FONT_HEAD);
         TR(w - LZM1_PAD, cy + 8, LZM1_Money(d.dayNet, d.currency), LZM1_Tone(d.dayNet), 12, LZM1_FONT_NUM);
         cy += 34;
         Finish(cy);
         return;
      }

      // motivo de estado
      TL(LZM1_PAD, cy + 9, Fit(d.reason, (w - 2 * LZM1_PAD) / 6), LZM1_MUTED, 8);
      cy += 28; Hair(cy); cy += 1;

      // heroi: lucro do dia liquido
      TL(LZM1_PAD, cy + 12, "LUCRO DO DIA  |  LIQUIDO REALIZADO", LZM1_GOLD, 7, LZM1_FONT_HEAD);
      TL(LZM1_PAD, cy + 26, LZM1_Money(d.dayNet, d.currency), LZM1_Tone(d.dayNet), 20, LZM1_FONT_NUM);
      TL(LZM1_PAD, cy + 64, "FLUTUANTE (A PARTE)", LZM1_MUTED, 7, LZM1_FONT_HEAD);
      TR(w - LZM1_PAD, cy + 61, LZM1_Money(d.floating, d.currency), LZM1_Tone(d.floating), 9);
      cy += 84; Hair(cy); cy += 1;

      // semana / mes / ano
      int cw = w / 3;
      string pl[3] = {"SEMANA", "MES", "ANO"};
      double pv[3];
      pv[0] = d.weekNet; pv[1] = d.monthNet; pv[2] = d.yearNet;
      for(int i = 0; i < 3; i++)
      {
         if(i > 0) Rect(i * cw, cy, 1, 50, LZM1_LINE, LZM1_LINE);
         TL(i * cw + LZM1_PAD, cy + 10, pl[i], LZM1_MUTED, 7, LZM1_FONT_HEAD);
         TL(i * cw + LZM1_PAD, cy + 26, LZM1_Money(pv[i], d.currency), LZM1_Tone(pv[i]), 8, LZM1_FONT_NUM);
      }
      cy += 50; Hair(cy); cy += 1;

      // assertividade + win/loss/payoff
      int n = d.wins + d.losses;
      double rate = n > 0 ? 100.0 * d.wins / n : 0.0;
      string rs = n > 0 ? DoubleToString(rate, 1) + "%" : "--";
      StringReplace(rs, ".", ",");
      TL(LZM1_PAD, cy + 14, "ASSERTIVIDADE  |  HOJE", LZM1_GOLD, 7, LZM1_FONT_HEAD);
      TR(w - LZM1_PAD, cy + 8, rs, LZM1_STRONG, 12, LZM1_FONT_NUM);
      int bw = w - 2 * LZM1_PAD;
      Rect(LZM1_PAD, cy + 34, bw, 8, LZM1_LINE, LZM1_LINE);
      int ww = n > 0 ? (int)MathRound(bw * rate / 100.0) : 0;
      Rect(LZM1_PAD, cy + 34, MathMax(1, ww), 8, ww > 0 ? LZM1_PROFIT : LZM1_LINE, ww > 0 ? LZM1_PROFIT : LZM1_LINE);
      Rect(LZM1_PAD + ww, cy + 34, MathMax(1, (n > 0 && ww < bw) ? bw - ww : 1), 8,
           (n > 0 && ww < bw) ? LZM1_LOSS : LZM1_LINE, (n > 0 && ww < bw) ? LZM1_LOSS : LZM1_LINE);
      string pay = d.payoff > 0 ? DoubleToString(d.payoff, 2) : "--";
      StringReplace(pay, ".", ",");
      TL(LZM1_PAD, cy + 52, "WIN", LZM1_MUTED, 7, LZM1_FONT_HEAD);
      TL(LZM1_PAD, cy + 64, IntegerToString(d.wins), LZM1_PROFIT, 10, LZM1_FONT_NUM);
      TL(LZM1_PAD + cw, cy + 52, "LOSS", LZM1_MUTED, 7, LZM1_FONT_HEAD);
      TL(LZM1_PAD + cw, cy + 64, IntegerToString(d.losses), LZM1_LOSS, 10, LZM1_FONT_NUM);
      TL(LZM1_PAD + 2 * cw, cy + 52, "PAYOFF", LZM1_MUTED, 7, LZM1_FONT_HEAD);
      TL(LZM1_PAD + 2 * cw, cy + 64, pay, LZM1_TEXT, 10, LZM1_FONT_NUM);
      cy += 90; Hair(cy); cy += 1;

      // modulo especifico do EA
      if(d.modN > 0)
      {
         Rect(LZM1_PAD, cy + 14, 6, 6, LZM1_GOLD, LZM1_GOLD);
         TL(LZM1_PAD + 12, cy + 11, d.modTitle, LZM1_GOLD, 7, LZM1_FONT_HEAD);
         cy += 30;
         for(int i = 0; i < d.modN; i++)
         {
            TL(LZM1_PAD, cy + 2, d.modK[i], LZM1_MUTED, 8);
            TR(w - LZM1_PAD, cy + 2, Fit(d.modV[i], 24), d.modC[i], 9);
            Rect(LZM1_PAD, cy + 20, w - 2 * LZM1_PAD, 1, C'20,26,34', C'20,26,34');
            cy += 22;
         }
         cy += 8;
      }

      // acoes
      Rect(0, cy, w, 98, LZM1_BAR, LZM1_LINE);
      int bwid = (w - 2 * LZM1_PAD - 8) / 2;
      Btn("pause", LZM1_PAD, cy + 14, bwid, 36, d.paused ? "RETOMAR" : "PAUSAR", LZM1_GOLD, false);
      Btn("close", LZM1_PAD + bwid + 8, cy + 14, bwid, 36, "FECHAR TUDO", LZM1_LOSS, false);
      TL(LZM1_PAD, cy + 60, "Pausar bloqueia novas entradas; posicoes abertas", LZM1_MUTED, 7);
      TL(LZM1_PAD, cy + 72, "continuam sendo gerenciadas.", LZM1_MUTED, 7);
      cy += 98;
      Finish(cy);
   }

private:
   void Finish(const int cy)
   {
      m_lastH = cy;
      SetI(Name("r", 0), OBJPROP_YSIZE, MathMax(1, cy));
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
