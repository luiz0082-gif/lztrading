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
      SetI(n, OBJPROP_XDISTANCE, m_x + x);
      SetI(n, OBJPROP_YDISTANCE, m_y + y);
      SetI(n, OBJPROP_XSIZE, MathMax(1, w));
      SetI(n, OBJPROP_YSIZE, MathMax(1, h));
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
      SetI(n, OBJPROP_XDISTANCE, m_x + x);
      SetI(n, OBJPROP_YDISTANCE, m_y + y);
      SetI(n, OBJPROP_COLOR, c);
      SetI(n, OBJPROP_FONTSIZE, size);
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
      SetI(n, OBJPROP_XDISTANCE, m_x + x);
      SetI(n, OBJPROP_YDISTANCE, m_y + y);
      SetI(n, OBJPROP_XSIZE, w);
      SetI(n, OBJPROP_YSIZE, h);
      SetI(n, OBJPROP_BGCOLOR, bg);
      SetI(n, OBJPROP_BORDER_COLOR, bg);
      SetI(n, OBJPROP_COLOR, fg);
      SetI(n, OBJPROP_FONTSIZE, fsize);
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
      SetI(Name("r", 0), OBJPROP_YSIZE, MathMax(1, cy));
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
                  m_min(false), m_lastH(100), m_sig(""), m_used("") {}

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
      string sig = (m_min ? "1" : "0") + IntegerToString(d.modN) + (d.extra1 != "" ? "a" : "") + (d.extra2 != "" ? "b" : "");
      if(sig != m_sig) { ObjectsDeleteAll(0, m_p); m_maxr = m_maxl = 0; m_sig = sig; }

      m_nr = 0; m_nl = 0; m_used = "";
      int w = m_w, pad = 12, iw = m_w - 2 * pad;
      color lzAcc = d.accent;

      Rect(0, 0, w, m_lastH, LZM2_BG, LZM2_BG);

      // topo
      int cy = pad;
      Rect(pad, cy, 34, 34, lzAcc, lzAcc);
      Text(pad + 17, cy + 9, "LZ", C'10,11,16', 10, ANCHOR_UPPER, LZM2_FONT_NUM);
      int nameChars = (w - pad - 34 - 8 - (pad + 44) - 8) / 9;
      TL(pad + 44, cy + 2, Fit(d.eaName, nameChars), C'255,255,255', 11, LZM2_FONT_UI);
      TL(pad + 44, cy + 20, Fit(d.eaSub, (w - pad - 34 - 8 - (pad + 44) - 8) / 7), LZM2_MUTED, 8);
      Btn("min", w - pad - 34, cy, 34, 34, m_min ? "+" : "-", C'255,255,255', LZM2_BTN, 12);
      cy += 34 + 8;

      // faixa de estado em largura total: o texto do estado aparece sempre completo
      Rect(pad, cy, iw, 28, d.stateColor, d.stateColor);
      Text(pad + iw / 2, cy + 7, Fit(d.stateLabel, (iw - 16) / 8), C'16,18,12', 8, ANCHOR_UPPER, LZM2_FONT_UI);
      cy += 28 + 8;

      if(m_min)
      {
         Tile(pad, cy, iw, 48);
         TL(pad + 12, cy + 17, "DIA LIQUIDO", LZM2_MUTED, 8, LZM2_FONT_UI);
         TR(w - pad - 12, cy + 12, LZM1_Money(d.dayNet, d.currency), LZM2_Tone(d.dayNet), 14, LZM2_FONT_NUM);
         cy += 48 + pad;
         Finish(cy);
         return;
      }

      // heroi + mini-grafico
      Tile(pad, cy, iw, 84);
      TL(pad + 12, cy + 12, "DIA  |  LIQUIDO REALIZADO", LZM2_MUTED, 8, LZM2_FONT_UI);
      TL(pad + 12, cy + 34, LZM1_Money(d.dayNet, d.currency), LZM2_Tone(d.dayNet), 20, LZM2_FONT_NUM);
      double mx = 0;
      for(int i = 0; i < LZM2_SPARK_N; i++) mx = MathMax(mx, MathAbs(d.spark[i]));
      int bx = w - pad - 12 - LZM2_SPARK_N * 10 + 3;
      for(int i = 0; i < LZM2_SPARK_N; i++)
      {
         int bh = mx > 0 ? (int)MathMax(3, MathRound(MathAbs(d.spark[i]) / mx * 56.0)) : 3;
         color bc = mx <= 0 ? LZM2_EMPTY : (d.spark[i] >= 0 ? LZM2_POS : LZM2_NEG);
         Rect(bx + i * 10, cy + 74 - bh, 7, bh, bc, bc);
      }
      cy += 84 + 8;

      // semana / mes / ano
      int tw = (iw - 16) / 3;
      string pl[3] = {"SEMANA", "MES", "ANO"};
      double pv[3]; pv[0] = d.weekNet; pv[1] = d.monthNet; pv[2] = d.yearNet;
      for(int i = 0; i < 3; i++)
      {
         int x = pad + i * (tw + 8);
         color c = LZM2_Tone(pv[i]);
         Tile(x, cy, tw, 54);
         Rect(x, cy, tw, 2, c, c);
         TL(x + 10, cy + 10, pl[i], LZM2_MUTED, 7, LZM2_FONT_UI);
         TL(x + 10, cy + 28, LZM1_Money(pv[i], d.currency), c, 8, LZM2_FONT_NUM);
      }
      cy += 54 + 8;

      // assertividade + win/loss
      int n = d.wins + d.losses;
      double rate = n > 0 ? 100.0 * d.wins / n : 0.0;
      string rs = n > 0 ? DoubleToString(rate, 1) + "%" : "--";
      StringReplace(rs, ".", ",");
      int w1 = (int)((iw - 8) * 1.4 / 2.4);
      int w2 = iw - 8 - w1;
      Tile(pad, cy, w1, 88);
      TL(pad + 12, cy + 12, "ASSERTIVIDADE", LZM2_MUTED, 7, LZM2_FONT_UI);
      TR(pad + w1 - 12, cy + 6, rs, C'255,255,255', 14, LZM2_FONT_NUM);
      int sw = (w1 - 24 - 9 * 3) / 10;
      for(int i = 0; i < LZM2_TICK_N; i++)
      {
         int row = i / 10, col = i % 10;
         int slot = i - (LZM2_TICK_N - d.tickN);
         color tc = slot < 0 ? LZM2_EMPTY : (d.tick[slot] == 1 ? LZM2_POS : LZM2_NEG);
         Rect(pad + 12 + col * (sw + 3), cy + 38 + row * 13, sw, 10, tc, tc);
      }
      TL(pad + 12, cy + 68, "Ultimas 20 operacoes", LZM2_MUTED, 7, LZM2_FONT_UI);
      Tile(pad + w1 + 8, cy, w2, 88);
      int cx = pad + w1 + 8 + 12;
      TL(cx, cy + 14, "WIN", LZM2_MUTED, 7, LZM2_FONT_UI);
      TL(cx, cy + 30, IntegerToString(d.wins), LZM2_POS, 18, LZM2_FONT_NUM);
      TL(cx + w2 / 2 - 6, cy + 14, "LOSS", LZM2_MUTED, 7, LZM2_FONT_UI);
      TL(cx + w2 / 2 - 6, cy + 30, IntegerToString(d.losses), LZM2_NEG, 18, LZM2_FONT_NUM);
      string pay = d.payoff > 0 ? DoubleToString(d.payoff, 2) : "--";
      StringReplace(pay, ".", ",");
      TL(cx, cy + 66, "PAYOFF  " + pay, LZM2_MUTED, 8, LZM2_FONT_UI);
      cy += 88 + 8;

      // relogio + flutuante
      int hw = (iw - 8) / 2;
      Tile(pad, cy, hw, 64);
      TL(pad + 12, cy + 10, "HORARIO DA CORRETORA", LZM2_MUTED, 7, LZM2_FONT_UI);
      TL(pad + 12, cy + 24, d.clock, C'255,255,255', 13, LZM2_FONT_NUM);
      TL(pad + 12, cy + 48, d.clockSub, LZM2_MUTED, 7, LZM2_FONT_UI);
      Tile(pad + hw + 8, cy, hw, 64);
      TL(pad + hw + 20, cy + 10, "FLUTUANTE (A PARTE)", LZM2_MUTED, 7, LZM2_FONT_UI);
      TL(pad + hw + 20, cy + 24, LZM1_Money(d.floating, d.currency), LZM2_Tone(d.floating), 13, LZM2_FONT_NUM);
      TL(pad + hw + 20, cy + 48, "Nao entra no lucro do dia", LZM2_MUTED, 7, LZM2_FONT_UI);
      cy += 64 + 10;

      // modulo do EA em mini-quadros
      if(d.modN > 0)
      {
         TL(pad + 2, cy, d.modTitle, lzAcc, 7, LZM2_FONT_UI);
         cy += 16;
         int mw = (iw - 16) / 3;
         for(int i = 0; i < d.modN; i++)
         {
            int col = i % 3, row = i / 3;
            int x = pad + col * (mw + 8), y = cy + row * 52;
            Tile(x, y, mw, 44);
            TL(x + 10, y + 7, Fit(d.modK[i], mw / 6), LZM2_MUTED, 7, LZM2_FONT_UI);
            TL(x + 10, y + 22, Fit(d.modV[i], (mw - 16) / 7), d.modC[i], 9, LZM2_FONT_NUM);
         }
         cy += ((d.modN + 2) / 3) * 52 + 2;
      }

      // motivo + acoes
      TL(pad + 2, cy, Fit(d.reason, iw / 6), LZM2_MUTED, 8);
      cy += 22;
      Btn("pause", pad, cy, hw, 46, d.paused ? "RETOMAR" : "PAUSAR", lzAcc, LZM2_BTN);
      Btn("close", pad + hw + 8, cy, hw, 46, "FECHAR TUDO", LZM2_NEG, LZM2_BTN);
      cy += 46;
      if(d.extra1 != "" || d.extra2 != "")
      {
         cy += 8;
         int xw = (d.extra1 != "" && d.extra2 != "") ? hw : iw;
         int xx = pad;
         if(d.extra1 != "") { Btn("x1", xx, cy, xw, 34, d.extra1, LZM2_MUTED, LZM2_BTN, 8); xx += xw + 8; }
         if(d.extra2 != "") Btn("x2", xx, cy, xw, 34, d.extra2, LZM2_MUTED, LZM2_BTN, 8);
         cy += 34;
      }
      cy += pad;
      Finish(cy);
   }
};

#endif
