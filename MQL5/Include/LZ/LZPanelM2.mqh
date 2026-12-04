//+------------------------------------------------------------------+
//|                                                  LZPanelM2.mqh   |
//|  LZ Panel - MODELO 2 "QUADROS" (bento: grafite + violeta/limao)  |
//|                                                                  |
//|  Mesmos dados e mesma API do Modelo 1 (acoes, estatisticas,      |
//|  formatacao), visual diferente: quadros em grade, mini-grafico   |
//|  de 14 dias e fileira das ultimas 20 operacoes.                  |
//|  Reaproveita de LZPanelM1.mqh: CLZM1Stats, SLZM1Data (base),     |
//|  ENUM_LZM1_ACTION, LZM1_Money, LZM1_Tone.                        |
//|  Nao ha controle de Stop Loss. O painel nao executa ordens.      |
//|  Somente ASCII.                                                  |
//+------------------------------------------------------------------+
#ifndef LZ_PANEL_M2_MQH
#define LZ_PANEL_M2_MQH

#include <LZ/LZPanelM1.mqh>

#ifndef LZM2_BG
#define LZM2_BG      C'18,20,28'
#endif
#ifndef LZM2_TILE
#define LZM2_TILE    C'26,29,40'
#endif
#ifndef LZM2_BTN
#define LZM2_BTN     C'28,31,42'
#endif
#define LZM2_POS     C'198,242,91'
#define LZM2_NEG     C'255,77,141'
#define LZM2_WARN    C'255,181,71'
#define LZM2_TEXT    C'236,238,245'
#define LZM2_MUTED   C'144,150,168'
#ifndef LZM2_EMPTY
#define LZM2_EMPTY   C'38,42,56'
#endif
#define LZM2_FONT_NUM "Consolas Bold"
#define LZM2_FONT_TXT "Consolas"
#define LZM2_FONT_UI  "Segoe UI Semibold"
#define LZM2_SPARK_N  14
#define LZM2_TICK_N   20

color LZM2_Tone(const double v)
{
   long c = (long)MathRound(v * 100.0);
   if(c > 0) return LZM2_POS;
   if(c < 0) return LZM2_NEG;
   return LZM2_TEXT;
}

//--- dados do modelo 2 = dados do modelo 1 + historico curto
struct SLZM2Data : SLZM1Data
{
   double spark[LZM2_SPARK_N];   // resultado liquido por dia, do mais antigo ao de hoje
   int    tickN;                 // quantas operacoes recentes (0..20)
   int    tick[LZM2_TICK_N];     // 1 = win, 0 = loss; ordem cronologica
   color  accent;
   string extra1, extra2;        // rotulos de botoes extras opcionais ("" = sem botao)

   void Reset2()
   {
      for(int i = 0; i < LZM2_SPARK_N; i++) spark[i] = 0;
      tickN = 0;
      for(int i = 0; i < LZM2_TICK_N; i++) tick[i] = 0;
      accent = C'139,124,255';
      extra1 = ""; extra2 = "";
   }
   SLZM2Data() { Reset2(); }
};

//--- estatisticas + mini-grafico + ultimas operacoes
class CLZM2Stats : public CLZM1Stats
{
public:
   double dayNet[LZM2_SPARK_N];
   int    last[LZM2_TICK_N];
   int    lastN;

   bool RefreshEx(const long magic, const string symbol, const datetime now, const long magicHi = -1)
   {
      bool r = Refresh(magic, symbol, now, magicHi);
      for(int i = 0; i < LZM2_SPARK_N; i++) dayNet[i] = 0;
      lastN = 0;

      MqlDateTime t; TimeToStruct(now, t);
      t.hour = 0; t.min = 0; t.sec = 0;
      datetime today = StructToTime(t);
      datetime from  = today - (datetime)((LZM2_SPARK_N - 1) * 86400);
      // janela longa o bastante para pegar as 20 ultimas saidas
      if(!HistorySelect(now - (datetime)(60 * 86400), now + 86400)) return false;

      int total = HistoryDealsTotal();
      int outs[];
      ArrayResize(outs, 0);
      double outRes[];
      ArrayResize(outRes, 0);
      CLZM1Ledger lg;
      for(int i = 0; i < total; i++)
      {
         ulong tk = HistoryDealGetTicket(i);
         if(tk == 0) continue;
         double net; bool isOut;
         if(!lg.Deal(tk, magic, magicHi, symbol, net, isOut)) continue;
         datetime dt = (datetime)HistoryDealGetInteger(tk, DEAL_TIME);
         if(dt >= from)
         {
            int idx = (int)((dt - from) / 86400);
            if(idx >= 0 && idx < LZM2_SPARK_N) dayNet[idx] += net;
         }
         if(net > 0 || net < 0)
         {
            int k = ArraySize(outRes);
            ArrayResize(outRes, k + 1, 64);
            outRes[k] = net;
         }
      }
      int n = ArraySize(outRes);
      int start = MathMax(0, n - LZM2_TICK_N);
      for(int i = start; i < n; i++) last[lastN++] = outRes[i] > 0 ? 1 : 0;
      return r;
   }
};

//==================================================================
// Painel
//==================================================================
class CLZPanelM2
{
private:
   string   m_p;
   int      m_x, m_y, m_w;
   int      m_nr, m_nl, m_maxr, m_maxl;
   bool     m_min;
   int      m_lastH;
   string   m_sig, m_used;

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
   { if(ObjectGetInteger(0, n, prop) != v) ObjectSetInteger(0, n, prop, v); }
   void SetS(const string n, const ENUM_OBJECT_PROPERTY_STRING prop, const string v)
   { if(ObjectGetString(0, n, prop) != v) ObjectSetString(0, n, prop, v); }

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
   void Tile(const int x, const int y, const int w, const int h) { Rect(x, y, w, h, LZM2_TILE, LZM2_TILE); }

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
   void TL(const int x, const int y, const string t, const color c, const int size = 9, const string font = LZM2_FONT_TXT)
   { Text(x, y, t, c, size, ANCHOR_LEFT_UPPER, font); }
   void TR(const int x, const int y, const string t, const color c, const int size = 9, const string font = LZM2_FONT_TXT)
   { Text(x, y, t, c, size, ANCHOR_RIGHT_UPPER, font); }

   void Btn(const string id, const int x, const int y, const int w, const int h,
            const string text, const color fg, const color bg, const int fsize = 9)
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
      SetI(n, OBJPROP_BGCOLOR, bg);
      SetI(n, OBJPROP_BORDER_COLOR, bg);
      SetI(n, OBJPROP_COLOR, fg);
      SetI(n, OBJPROP_FONTSIZE, S(fsize));
      SetS(n, OBJPROP_FONT, LZM2_FONT_UI);
      SetS(n, OBJPROP_TEXT, text);
      SetI(n, OBJPROP_STATE, false);
      m_used += ";" + id + ";";
   }

   string Fit(const string t, const int maxChars)
   {
      if(StringLen(t) <= maxChars) return t;
      return StringSubstr(t, 0, MathMax(1, maxChars - 2)) + "..";
   }

   void Finish(const int cy)
   {
      m_lastH = cy;
      SetI(Name("r", 0), OBJPROP_YSIZE, MathMax(1, S(cy)));
      for(int i = m_nr; i < m_maxr; i++) ObjectDelete(0, Name("r", i));
      for(int i = m_nl; i < m_maxl; i++) ObjectDelete(0, Name("l", i));
      m_maxr = m_nr; m_maxl = m_nl;
      string ids[7] = {"min", "pause", "close", "cancel", "ok", "x1", "x2"};
      for(int i = 0; i < 7; i++)
         if(StringFind(m_used, ";" + ids[i] + ";") < 0) ObjectDelete(0, m_p + ids[i]);
      ChartRedraw(0);
   }

public:
   CLZPanelM2() : m_p("LZM2_"), m_x(16), m_y(24), m_w(420), m_nr(0), m_nl(0), m_maxr(0), m_maxl(0),
                  m_min(false), m_lastH(100), m_sig(""), m_used(""), m_k(1.0), m_fullH(0), m_kFix(0) {}

   //--- escala: automatica (pela altura do grafico) ou fixa (qualquer valor maior que zero)
   void SetScale(const bool autoMode, const double fixedScale)
   { m_kFix = (!autoMode && fixedScale > 0) ? fixedScale : 0; }

   void Init(const string prefix, const int x, const int y, const int w = 420)
   {
      m_p = prefix; m_x = x; m_y = y; m_w = (int)MathMax(380, MathMin(520, w));
      string gv = m_p + "min";
      m_min = GlobalVariableCheck(gv) && GlobalVariableGet(gv) > 0.5;
      ObjectsDeleteAll(0, m_p);
      m_maxr = m_maxl = 0; m_lastH = 100; m_sig = "";
   }
   void Destroy() { ObjectsDeleteAll(0, m_p); m_maxr = m_maxl = 0; }
   bool Minimized() const { return m_min; }
   string Prefix() const { return m_p; }

   ENUM_LZM1_ACTION OnEvent(const int id, const string &sparam)
   {
      if(id != CHARTEVENT_OBJECT_CLICK) return LZM1_ACT_NONE;
      if(StringFind(sparam, m_p) != 0) return LZM1_ACT_NONE;
      string b = StringSubstr(sparam, StringLen(m_p));
      if(b == "min" || b == "pause" || b == "close" || b == "x1" || b == "x2")
         ObjectSetInteger(0, sparam, OBJPROP_STATE, false);
      if(b == "min")
      {
         m_min = !m_min;
         GlobalVariableSet(m_p + "min", m_min ? 1.0 : 0.0);
         return LZM1_ACT_REDRAW;
      }
      if(b == "pause")  return LZM1_ACT_PAUSE_TOGGLE;
      if(b == "close")  return LZM1_ACT_CLOSE_ALL;   // imediato, sem confirmacao
      if(b == "x1")     return LZM1_ACT_EXTRA1;
      if(b == "x2")     return LZM1_ACT_EXTRA2;
      return LZM1_ACT_NONE;
   }

   void Draw(const SLZM2Data &d)
   {
      int iw0 = m_w - 24;
      int chars = iw0 / 6;
      string rl[];
      int nr = LZM1_Wrap(d.reason, chars, rl, 3);
      int wchars = (iw0 - 24) / 6;
      string fl[]; color fc[]; int nf = 0;
      for(int i = 0; i < d.footN; i++)
      {
         string tmp[];
         int k = LZM1_Wrap(d.foot[i], wchars, tmp, 2);
         for(int j = 0; j < k; j++) { ArrayResize(fl, nf + 1); ArrayResize(fc, nf + 1); fl[nf] = tmp[j]; fc[nf] = d.footC[i]; nf++; }
      }
      int nm = d.msgN;
      bool hasWait = (d.waitTitle != "");
      string sig = (m_min ? "1" : "0") + IntegerToString(d.modN) + (d.extra1 != "" ? "a" : "") + (d.extra2 != "" ? "b" : "") +
                   "." + IntegerToString(nr) + "." + (hasWait ? IntegerToString(d.waitN) + "." + IntegerToString(nf) + "." + IntegerToString(nm) : "x") +
                   "." + IntegerToString((int)ChartGetInteger(0, CHART_HEIGHT_IN_PIXELS) / 40);
      if(sig != m_sig) { ObjectsDeleteAll(0, m_p); m_maxr = m_maxl = 0; m_sig = sig; }

      AutoScale();
      m_nr = 0; m_nl = 0; m_used = "";
      int w = m_w, pad = 10, iw = m_w - 2 * pad;
      int gap = 5;
      int hw = (iw - gap) / 2;
      color lzAcc = d.accent;

      Rect(0, 0, w, m_lastH, LZM2_BG, LZM2_BG);

      // topo: nome, relogio e minimizar
      int cy = 8;
      Rect(pad, cy, 28, 28, lzAcc, lzAcc);
      Text(pad + 14, cy + 7, "LZ", C'10,11,16', 8, ANCHOR_UPPER, LZM2_FONT_NUM);
      int nameChars = (iw - 36 - 34 - 74) / 7;
      TL(pad + 36, cy, Fit(d.eaName, nameChars), C'255,255,255', 9, LZM2_FONT_UI);
      TL(pad + 36, cy + 16, Fit(d.eaSub, (iw - 36 - 34 - 74) / 6), LZM2_MUTED, 7);
      TR(w - pad - 34, cy, d.clock, C'255,255,255', 10, LZM2_FONT_NUM);
      TR(w - pad - 34, cy + 17, d.clockSub, LZM2_MUTED, 6, LZM2_FONT_UI);
      Btn("min", w - pad - 28, cy, 28, 28, m_min ? "+" : "-", C'255,255,255', LZM2_BTN, 10);
      cy += 28 + gap;

      // faixa de estado em largura total
      Rect(pad, cy, iw, 20, d.stateColor, d.stateColor);
      Text(pad + iw / 2, cy + 4, Fit(d.stateLabel, (iw - 16) / 7), C'16,18,12', 7, ANCHOR_UPPER, LZM2_FONT_UI);
      cy += 20 + gap;

      // acoes logo no topo, sempre visiveis
      Btn("pause", pad, cy, hw, 26, d.paused ? "RETOMAR" : "PAUSAR", lzAcc, LZM2_BTN, 8);
      Btn("close", pad + hw + gap, cy, hw, 26, "FECHAR TUDO", LZM2_NEG, LZM2_BTN, 8);
      cy += 26 + gap;
      if(d.extra1 != "" || d.extra2 != "")
      {
         int xw = (d.extra1 != "" && d.extra2 != "") ? hw : iw;
         int xx = pad;
         if(d.extra1 != "") { Btn("x1", xx, cy, xw, 22, d.extra1, LZM2_MUTED, LZM2_BTN, 7); xx += xw + gap; }
         if(d.extra2 != "") Btn("x2", xx, cy, xw, 22, d.extra2, LZM2_MUTED, LZM2_BTN, 7);
         cy += 22 + gap;
      }

      if(m_min)
      {
         Tile(pad, cy, iw, 28);
         TL(pad + 10, cy + 8, "DIA LIQUIDO", LZM2_MUTED, 7, LZM2_FONT_UI);
         TR(w - pad - 10, cy + 5, LZM1_Money(d.dayNet, d.currency), LZM2_Tone(d.dayNet), 11, LZM2_FONT_NUM);
         cy += 28 + pad;
         Finish(cy);
         return;
      }

      // motivo do estado
      if(nr > 0)
      {
         for(int i = 0; i < nr; i++) TL(pad + 2, cy + i * 12, rl[i], LZM2_MUTED, 7);
         cy += nr * 12 + gap;
      }

      // o que o EA esta esperando
      if(hasWait)
      {
         int tileH = 22 + d.waitN * 15 + (nm > 0 ? 16 + nm * 12 : 0) + (nf > 0 ? 6 + nf * 12 : 0) + 4;
         Tile(pad, cy, iw, tileH);
         Rect(pad, cy, 3, tileH, lzAcc, lzAcc);
         TL(pad + 10, cy + 5, d.waitTitle, lzAcc, 7, LZM2_FONT_UI);
         TR(w - pad - 10, cy + 5, d.waitSide, d.waitSideC == LZM1_PROFIT ? LZM2_POS : (d.waitSideC == LZM1_LOSS ? LZM2_NEG :
            (d.waitSideC == LZM1_WARN ? LZM2_WARN : LZM2_TEXT)), 7, LZM2_FONT_UI);
         int yy = cy + 22;
         for(int i = 0; i < d.waitN; i++)
         {
            string tag = "OK"; color tc = LZM2_POS;
            if(d.waitS[i] == LZM1_W_MISS)       { tag = "FALTA"; tc = LZM2_WARN; }
            else if(d.waitS[i] == LZM1_W_BLOCK) { tag = "TRAVA"; tc = LZM2_NEG; }
            else if(d.waitS[i] == LZM1_W_INFO)  { tag = "--";    tc = LZM2_MUTED; }
            TL(pad + 10, yy, tag, tc, 7, LZM2_FONT_NUM);
            TL(pad + 52, yy, Fit(d.waitK[i], 22), d.waitS[i] == LZM1_W_OK ? LZM2_MUTED : LZM2_TEXT, 7);
            TR(w - pad - 10, yy, Fit(d.waitV[i], (iw - 62) / 6 - 20), d.waitS[i] == LZM1_W_OK ? LZM2_TEXT : tc, 7);
            yy += 15;
         }
         if(nm > 0)
         {
            TL(pad + 10, yy + 3, "O EA DIZ", lzAcc, 6, LZM2_FONT_UI);
            yy += 16;
            for(int i = 0; i < nm; i++) { TL(pad + 10, yy, Fit(d.msg[i], wchars), LZM2_TEXT, 7); yy += 12; }
         }
         if(nf > 0)
         {
            Rect(pad + 10, yy + 2, iw - 20, 1, LZM2_EMPTY, LZM2_EMPTY);
            yy += 6;
            for(int i = 0; i < nf; i++)
            {
               color c2 = fc[i] == LZM1_LOSS ? LZM2_NEG : (fc[i] == LZM1_WARN ? LZM2_WARN : LZM2_MUTED);
               TL(pad + 10, yy, fl[i], c2, 7); yy += 12;
            }
         }
         cy += tileH + gap;
      }

      // dia + mini-grafico + flutuante
      Tile(pad, cy, iw, 52);
      TL(pad + 10, cy + 5, "DIA  |  LIQUIDO REALIZADO", LZM2_MUTED, 6, LZM2_FONT_UI);
      TL(pad + 10, cy + 17, LZM1_Money(d.dayNet, d.currency), LZM2_Tone(d.dayNet), 14, LZM2_FONT_NUM);
      TL(pad + 10, cy + 39, "Flutuante " + LZM1_Money(d.floating, d.currency), LZM2_Tone(d.floating), 7);
      double mx = 0;
      for(int i = 0; i < LZM2_SPARK_N; i++) mx = MathMax(mx, MathAbs(d.spark[i]));
      int bx = w - pad - 10 - LZM2_SPARK_N * 8 + 3;
      for(int i = 0; i < LZM2_SPARK_N; i++)
      {
         int bh = mx > 0 ? (int)MathMax(2, MathRound(MathAbs(d.spark[i]) / mx * 38.0)) : 2;
         color bc = mx <= 0 ? LZM2_EMPTY : (d.spark[i] >= 0 ? LZM2_POS : LZM2_NEG);
         Rect(bx + i * 8, cy + 46 - bh, 5, bh, bc, bc);
      }
      cy += 52 + gap;

      // meta diaria (item fixo)
      Tile(pad, cy, iw, 26);
      TL(pad + 10, cy + 5, "META DO DIA", LZM2_MUTED, 6, LZM2_FONT_UI);
      int gw = 0;
      if(d.goalOn && d.goal > 0)
      {
         bool hit = d.dayNet >= d.goal;
         string gt = LZM1_Money(d.goal, d.currency, false) + (hit ? "  BATIDA" : "  falta " + LZM1_Money(d.goal - d.dayNet, d.currency, false));
         TR(w - pad - 10, cy + 4, Fit(gt, (iw - 90) / 6), hit ? LZM2_POS : LZM2_TEXT, 7, LZM2_FONT_NUM);
         gw = (int)MathRound((iw - 20) * MathMax(0.0, MathMin(1.0, d.dayNet / d.goal)));
      }
      else
         TR(w - pad - 10, cy + 4, "desligada", LZM2_MUTED, 7);
      Rect(pad + 10, cy + 19, iw - 20, 3, LZM2_EMPTY, LZM2_EMPTY);
      Rect(pad + 10, cy + 19, MathMax(1, gw), 3, gw > 0 ? lzAcc : LZM2_EMPTY, gw > 0 ? lzAcc : LZM2_EMPTY);
      cy += 26 + gap;

      // semana / mes / ano
      int tw = (iw - 2 * gap) / 3;
      string pl[3] = {"SEMANA", "MES", "ANO"};
      double pv[3]; pv[0] = d.weekNet; pv[1] = d.monthNet; pv[2] = d.yearNet;
      for(int i = 0; i < 3; i++)
      {
         int x = pad + i * (tw + gap);
         color c = LZM2_Tone(pv[i]);
         Tile(x, cy, tw, 32);
         Rect(x, cy, tw, 2, c, c);
         TL(x + 8, cy + 5, pl[i], LZM2_MUTED, 6, LZM2_FONT_UI);
         TL(x + 8, cy + 17, LZM1_Money(pv[i], d.currency), c, 7, LZM2_FONT_NUM);
      }
      cy += 32 + gap;

      // assertividade + win/loss + ultimas 20
      int n = d.wins + d.losses;
      double rate = n > 0 ? 100.0 * d.wins / n : 0.0;
      string rs = n > 0 ? DoubleToString(rate, 1) + "%" : "--";
      StringReplace(rs, ".", ",");
      string pay = d.payoff > 0 ? DoubleToString(d.payoff, 2) : "--";
      StringReplace(pay, ".", ",");
      Tile(pad, cy, iw, 36);
      TL(pad + 10, cy + 5, "ACERTO HOJE " + rs, C'255,255,255', 7, LZM2_FONT_NUM);
      TL(pad + iw / 3 + 14, cy + 5, "WIN " + IntegerToString(d.wins), LZM2_POS, 7, LZM2_FONT_NUM);
      TL(pad + iw / 3 + 76, cy + 5, "LOSS " + IntegerToString(d.losses), LZM2_NEG, 7, LZM2_FONT_NUM);
      TR(w - pad - 10, cy + 5, "PAYOFF " + pay, LZM2_MUTED, 7, LZM2_FONT_NUM);
      int sw = (iw - 20 - 19 * 3) / LZM2_TICK_N;
      for(int i = 0; i < LZM2_TICK_N; i++)
      {
         int slot = i - (LZM2_TICK_N - d.tickN);
         color tc = slot < 0 ? LZM2_EMPTY : (d.tick[slot] == 1 ? LZM2_POS : LZM2_NEG);
         Rect(pad + 10 + i * (sw + 3), cy + 22, sw, 8, tc, tc);
      }
      cy += 36 + gap;

      // modulo do EA em mini-quadros (so as fileiras que couberem na tela)
      if(d.modN > 0)
      {
         int room = (int)(((int)ChartGetInteger(0, CHART_HEIGHT_IN_PIXELS) - m_y - 6) / m_k) - cy - 17;
         m_fullH = cy + 17 + ((d.modN + 2) / 3) * 33;
         int rows = (int)MathMax(0, MathMin((d.modN + 2) / 3, room / 33));
         if(rows > 0)
         {
            TL(pad + 2, cy, d.modTitle, lzAcc, 6, LZM2_FONT_UI);
            cy += 13;
            int mw = (iw - 2 * gap) / 3;
            for(int i = 0; i < d.modN && i < rows * 3; i++)
            {
               int col = i % 3, row = i / 3;
               int x = pad + col * (mw + gap), y = cy + row * 33;
               Tile(x, y, mw, 29);
               TL(x + 8, y + 3, Fit(d.modK[i], mw / 6), LZM2_MUTED, 6, LZM2_FONT_UI);
               TL(x + 8, y + 15, Fit(d.modV[i], (mw - 12) / 6), d.modC[i], 7, LZM2_FONT_NUM);
            }
            cy += rows * 33;
         }
      }
      if(d.modN <= 0) m_fullH = cy + 4;
      cy += 4;
      Finish(cy);
   }
};

#endif
