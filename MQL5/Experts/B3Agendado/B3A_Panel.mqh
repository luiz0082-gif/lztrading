//+------------------------------------------------------------------+
//|                                                 B3A_Panel.mqh    |
//|                       LZ Trading — painel em canvas do B3Agendado |
//|                                                                  |
//| Desenhado num OBJ_BITMAP_LABEL (CCanvas): cantos arredondados,   |
//| barras com gradiente e animação suave (easing) apenas quando um  |
//| valor muda. Cores = tokens do LZ Design System (docs/PAINEL_DS). |
//| O EA preenche os campos públicos e chama Render()/Animate().     |
//| Nenhuma decisão de negociação depende deste arquivo.             |
//+------------------------------------------------------------------+
#ifndef B3A_PANEL_MQH
#define B3A_PANEL_MQH

#include <Canvas/Canvas.mqh>

//--- tokens LZ (mesmos valores de MQL5/Include/LZ/LZPanel.mqh)
#define B3P_BG        C'7,11,20'
#define B3P_SURFACE   C'12,18,32'
#define B3P_SURFACE2  C'18,27,48'
#define B3P_LINE      C'32,46,76'
#define B3P_ACCENT    C'0,224,255'
#define B3P_ACCENT_D  C'0,96,120'
#define B3P_PROFIT    C'0,255,157'
#define B3P_LOSS      C'255,59,107'
#define B3P_WARN      C'255,184,0'
#define B3P_GOLD      C'255,214,10'
#define B3P_INFO      C'125,145,255'
#define B3P_SELL      C'255,122,69'
#define B3P_TEXT      C'226,234,248'
#define B3P_MUTED     C'112,130,162'

#define B3P_FONT_HEAD "Bahnschrift SemiBold"
#define B3P_FONT_NUM  "Bahnschrift"
#define B3P_FONT_UI   "Segoe UI"
#define B3P_FONT_UIB  "Segoe UI Semibold"

#define B3P_MAX_LEGS  6
#define B3P_W         640
#define B3P_PAD       12
#define B3P_HEADER_H  50

//--- índices de animação
#define B3A_AN_META    0
#define B3A_AN_ASSD    1
#define B3A_AN_ASSM    2
#define B3A_AN_WEEK    3
#define B3A_AN_MONTH   4
#define B3A_AN_YEAR    5
#define B3A_AN_NEXT    6
#define B3A_AN_RANGE   7
#define B3A_AN_GTP     8
#define B3A_AN_LEG0    9
#define B3A_AN_COUNT   (B3A_AN_LEG0 + B3P_MAX_LEGS)

struct SB3PLeg
{
   string tag;       // "OP 01"
   string when;      // "09:15"
   int    dir;       // +1 compra, -1 venda
   double vol;
   string price;     // preço formatado
   double pl;        // R$ estimado líquido
   double tpProg;    // 0..1 progresso até o TP; <0 sem TP
};

//+------------------------------------------------------------------+
class CB3APanel
{
public:
   //--- dados preenchidos pelo EA a cada atualização
   string title, sub, clock;
   string chipText;   color chipClr;
   string stripText;  color stripClr;
   string nextText;   double nextProg;            // nextProg < 0: sem próxima entrada
   int    winsDay, lossDay, winsMonth, lossMonth, zeroDay;
   double profitDay, lossDayAbs, netDay;
   bool   targetOn, targetHit;  double target;
   double week, month, year;
   int    nLegs, legsExtra;     SB3PLeg legs[B3P_MAX_LEGS];  double floatTotal;
   string groupTpText; double groupTpProg;            // alvo do grupo (TP pontos); groupTpProg < 0: sem TP
   string infoTitle, infoPhase, infoZone, infoExtra; double infoRangePct;  // infoRangePct < 0: sem gauge
   string chip1; color chip1Clr; string chip2; color chip2Clr; string chip3; color chip3Clr;
   string footer;

private:
   CCanvas m_cv;
   string  m_name, m_btn, m_gv;
   int     m_x, m_y, m_h;
   bool    m_ok, m_min, m_animate;
   double  m_disp[B3A_AN_COUNT], m_tgt[B3A_AN_COUNT];

   //--- utilitários de cor
   uint    A(const color c) { return ColorToARGB(c, 255); }
   color   Mix(const color a, const color b, const double t)   // t=0 -> a, t=1 -> b
   {
      int ar = (int)(a & 0xFF), ag = (int)((a >> 8) & 0xFF), ab = (int)((a >> 16) & 0xFF);
      int br = (int)(b & 0xFF), bg = (int)((b >> 8) & 0xFF), bb = (int)((b >> 16) & 0xFF);
      int r = (int)MathRound(ar + (br - ar) * t), g = (int)MathRound(ag + (bg - ag) * t), bl = (int)MathRound(ab + (bb - ab) * t);
      return (color)(r | (g << 8) | (bl << 16));
   }

   //--- primitivas
   void RRect(int x1, int y1, int x2, int y2, int r, const color c)
   {
      uint u = A(c);
      if(r * 2 > x2 - x1) r = (x2 - x1) / 2;
      if(r * 2 > y2 - y1) r = (y2 - y1) / 2;
      if(r <= 0) { m_cv.FillRectangle(x1, y1, x2, y2, u); return; }
      m_cv.FillRectangle(x1 + r, y1, x2 - r, y2, u);
      m_cv.FillRectangle(x1, y1 + r, x2, y2 - r, u);
      m_cv.FillCircle(x1 + r, y1 + r, r, u);
      m_cv.FillCircle(x2 - r, y1 + r, r, u);
      m_cv.FillCircle(x1 + r, y2 - r, r, u);
      m_cv.FillCircle(x2 - r, y2 - r, r, u);
   }

   // cartão com borda de 1 px
   void Card(int x1, int y1, int x2, int y2, const color fill, const color border)
   {
      RRect(x1, y1, x2, y2, 8, border);
      RRect(x1 + 1, y1 + 1, x2 - 1, y2 - 1, 7, fill);
   }

   // barra arredondada com gradiente c1->c2 e brilho no topo
   void Bar(int x, int y, int w, int h, double frac, const color c1, const color c2, const color track)
   {
      RRect(x, y, x + w, y + h, h / 2, track);
      if(frac <= 0) return;
      if(frac > 1) frac = 1;
      int fw = (int)MathRound(w * frac);
      if(fw < h) fw = h;
      int r = h / 2;
      for(int i = 0; i <= fw; i++)
      {
         color c = Mix(c1, c2, fw > 0 ? (double)i / fw : 0);
         int top = y, bot = y + h;
         // recorte das pontas arredondadas
         int dx = (i < r) ? r - i : ((i > fw - r) ? i - (fw - r) : 0);
         if(dx > 0)
         {
            double dy = r - MathSqrt(MathMax(0.0, (double)(r * r - dx * dx)));
            top = y + (int)MathRound(dy);
            bot = y + h - (int)MathRound(dy);
         }
         if(bot <= top) continue;
         m_cv.LineVertical(x + i, top, bot, A(c));
         if(h >= 6 && top + 1 < bot) m_cv.LineVertical(x + i, top + 1, top + 1, A(Mix(c, clrWhite, 0.35)));   // brilho
      }
   }

   void Text(int x, int y, const string s, const string font, const int size, const color c, const uint align = TA_LEFT | TA_TOP)
   {
      m_cv.FontSet(font, size);
      m_cv.TextOut(x, y, s, A(c), align);
   }

   int TextW(const string s, const string font, const int size)
   {
      m_cv.FontSet(font, size);
      return m_cv.TextWidth(s);
   }

   void Chip(int &x, int y, const string s, const color c)
   {
      if(s == "") return;
      int w = TextW(s, B3P_FONT_UIB, -80) + 14;
      RRect(x, y, x + w, y + 18, 9, Mix(B3P_BG, c, 0.55));
      RRect(x + 1, y + 1, x + w - 1, y + 17, 8, Mix(B3P_BG, c, 0.16));
      Text(x + w / 2, y + 9, s, B3P_FONT_UIB, -80, c, TA_CENTER | TA_VCENTER);
      x += w + 6;
   }

   void Section(int &y, const int x, const int w, const string label, const string right = "")
   {
      Text(x, y, label, B3P_FONT_UIB, -70, B3P_MUTED);
      int lw = TextW(label, B3P_FONT_UIB, -70);
      int rw = right != "" ? TextW(right, B3P_FONT_UIB, -70) + 8 : 0;
      if(right != "") Text(x + w, y, right, B3P_FONT_UIB, -70, B3P_TEXT, TA_RIGHT | TA_TOP);
      m_cv.LineHorizontal(x + lw + 8, x + w - rw, y + 7, A(B3P_LINE));
      y += 21;
   }

   // cartão de KPI: rótulo, valor grande, opcional barra
   void Kpi(int x1, int y1, int x2, int y2, const string label, const string value, const color vc, const int valSize,
            double barFrac = -1, color b1 = clrNONE, color b2 = clrNONE)
   {
      Card(x1, y1, x2, y2, B3P_SURFACE, B3P_LINE);
      m_cv.LineHorizontal(x1 + 9, x1 + 23, y1 + 1, A(vc));   // marca de cor no topo
      Text(x1 + 10, y1 + 8, label, B3P_FONT_UIB, -66, B3P_MUTED);
      Text(x1 + 10, y1 + 23, Ellip(value, B3P_FONT_HEAD, valSize, x2 - x1 - 16), B3P_FONT_HEAD, valSize, vc);
      if(barFrac >= 0) Bar(x1 + 9, y2 - 8, x2 - x1 - 18, 3, barFrac, b1, b2, B3P_SURFACE2);
   }

   string Ellip(const string s, const string font, const int size, const int maxW)
   {
      if(TextW(s, font, size) <= maxW) return s;
      string t = s;
      while(StringLen(t) > 1 && TextW(t + "...", font, size) > maxW) t = StringSubstr(t, 0, StringLen(t) - 1);
      return t + "...";
   }

public:
   CB3APanel() : m_ok(false), m_min(false), m_animate(true), m_h(0)
   {
      ArrayInitialize(m_disp, 0);
      ArrayInitialize(m_tgt, 0);
      nLegs = 0; legsExtra = 0; nextProg = -1; infoRangePct = -1; groupTpProg = -1; zeroDay = 0;
   }

   static string Money(const double v, const bool sign = true)
   {
      double a = MathAbs(v);
      string s = DoubleToString(a, 2);
      int dot = StringFind(s, ".");
      string ip = StringSubstr(s, 0, dot), dp = StringSubstr(s, dot + 1);
      string out = "";
      int n = StringLen(ip);
      for(int i = 0; i < n; i++)
      {
         out += StringSubstr(ip, i, 1);
         int rest = n - 1 - i;
         if(rest > 0 && rest % 3 == 0) out += ".";
      }
      string pre = (v < -0.004) ? "-" : ((sign && v > 0.004) ? "+" : "");
      return pre + "R$ " + out + "," + dp;
   }

   bool Create(const string prefix, const int x, const int y, const bool animate)
   {
      m_name = prefix + "cv";
      m_btn  = prefix + "min";
      m_gv   = prefix + "min";
      m_x = x; m_y = y; m_animate = animate;
      m_min = GlobalVariableCheck(m_gv) && GlobalVariableGet(m_gv) > 0.5;
      ObjectDelete(0, m_name);
      m_h = 200;
      if(!m_cv.CreateBitmapLabel(0, 0, m_name, x, y, B3P_W, m_h, COLOR_FORMAT_ARGB_NORMALIZE))
      {
         PrintFormat("B3A_Panel: falha ao criar canvas (erro %d)", GetLastError());
         return false;
      }
      ObjectSetInteger(0, m_name, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, m_name, OBJPROP_HIDDEN, true);
      ObjectSetInteger(0, m_name, OBJPROP_ZORDER, 0);

      ObjectDelete(0, m_btn);
      ObjectCreate(0, m_btn, OBJ_BUTTON, 0, 0, 0);
      ObjectSetInteger(0, m_btn, OBJPROP_CORNER, CORNER_LEFT_UPPER);
      ObjectSetInteger(0, m_btn, OBJPROP_XDISTANCE, x + B3P_W - 30);
      ObjectSetInteger(0, m_btn, OBJPROP_YDISTANCE, y + 10);
      ObjectSetInteger(0, m_btn, OBJPROP_XSIZE, 20);
      ObjectSetInteger(0, m_btn, OBJPROP_YSIZE, 18);
      ObjectSetInteger(0, m_btn, OBJPROP_BGCOLOR, B3P_SURFACE2);
      ObjectSetInteger(0, m_btn, OBJPROP_BORDER_COLOR, B3P_LINE);
      ObjectSetInteger(0, m_btn, OBJPROP_COLOR, B3P_ACCENT);
      ObjectSetInteger(0, m_btn, OBJPROP_FONTSIZE, 9);
      ObjectSetString(0, m_btn, OBJPROP_FONT, B3P_FONT_UIB);
      ObjectSetInteger(0, m_btn, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, m_btn, OBJPROP_HIDDEN, true);
      ObjectSetInteger(0, m_btn, OBJPROP_ZORDER, 10);
      ObjectSetString(0, m_btn, OBJPROP_TEXT, m_min ? "+" : "-");
      ObjectSetString(0, m_btn, OBJPROP_TOOLTIP, "Minimizar / restaurar painel");
      m_ok = true;
      return true;
   }

   void Destroy()
   {
      if(m_ok) m_cv.Destroy();
      ObjectDelete(0, m_btn);
      m_ok = false;
   }

   // Grava a imagem atual do painel como BMP 32 bits em Common\Files (diagnóstico/documentação).
   bool SaveBmp(const string file)
   {
      if(!m_ok) return false;
      uint px[], w = 0, h = 0;
      if(!ResourceReadImage(m_cv.ResourceName(), px, w, h) || w == 0 || h == 0) return false;
      int f = FileOpen(file, FILE_WRITE | FILE_BIN | FILE_COMMON);
      if(f == INVALID_HANDLE) return false;
      uint imgSize = w * h * 4;
      FileWriteInteger(f, 0x4D42, SHORT_VALUE);          // "BM"
      FileWriteInteger(f, (int)(54 + imgSize), INT_VALUE);
      FileWriteInteger(f, 0, INT_VALUE);
      FileWriteInteger(f, 54, INT_VALUE);
      FileWriteInteger(f, 40, INT_VALUE);
      FileWriteInteger(f, (int)w, INT_VALUE);
      FileWriteInteger(f, -(int)h, INT_VALUE);           // de cima para baixo
      FileWriteInteger(f, 1, SHORT_VALUE);
      FileWriteInteger(f, 32, SHORT_VALUE);
      FileWriteInteger(f, 0, INT_VALUE);
      FileWriteInteger(f, (int)imgSize, INT_VALUE);
      FileWriteInteger(f, 2835, INT_VALUE);
      FileWriteInteger(f, 2835, INT_VALUE);
      FileWriteInteger(f, 0, INT_VALUE);
      FileWriteInteger(f, 0, INT_VALUE);
      FileWriteArray(f, px);
      FileClose(f);
      return true;
   }

   bool OnEvent(const int id, const string sparam)
   {
      if(!m_ok || id != CHARTEVENT_OBJECT_CLICK || sparam != m_btn) return false;
      m_min = !m_min;
      GlobalVariableSet(m_gv, m_min ? 1.0 : 0.0);
      ObjectSetInteger(0, m_btn, OBJPROP_STATE, false);
      ObjectSetString(0, m_btn, OBJPROP_TEXT, m_min ? "+" : "-");
      return true;
   }

   // Avança a animação; true se algo mudou (precisa redesenhar).
   bool Animate()
   {
      bool changed = false;
      for(int k = 0; k < B3A_AN_COUNT; k++)
      {
         double d = m_tgt[k] - m_disp[k];
         if(MathAbs(d) < 0.002) { if(m_disp[k] != m_tgt[k]) { m_disp[k] = m_tgt[k]; changed = true; } continue; }
         m_disp[k] += m_animate ? d * 0.22 : d;
         changed = true;
      }
      return changed;
   }

   void Render()
   {
      if(!m_ok) return;

      //--- alvos de animação a partir dos dados atuais
      int tradesD = winsDay + lossDay, tradesM = winsMonth + lossMonth;
      m_tgt[B3A_AN_META]  = (targetOn && target > 0) ? MathMax(0.0, MathMin(1.0, netDay / target)) : 0;
      m_tgt[B3A_AN_ASSD]  = tradesD > 0 ? (double)winsDay / tradesD : 0;
      m_tgt[B3A_AN_ASSM]  = tradesM > 0 ? (double)winsMonth / tradesM : 0;
      double mx = MathMax(MathAbs(week), MathMax(MathAbs(month), MathAbs(year)));
      m_tgt[B3A_AN_WEEK]  = mx > 0 ? MathAbs(week) / mx : 0;
      m_tgt[B3A_AN_MONTH] = mx > 0 ? MathAbs(month) / mx : 0;
      m_tgt[B3A_AN_YEAR]  = mx > 0 ? MathAbs(year) / mx : 0;
      m_tgt[B3A_AN_NEXT]  = nextProg >= 0 ? nextProg : 0;
      m_tgt[B3A_AN_RANGE] = infoRangePct >= 0 ? infoRangePct : 0;
      m_tgt[B3A_AN_GTP]   = groupTpProg >= 0 ? groupTpProg : 0;
      double mxl = 0;
      for(int i = 0; i < nLegs; i++) mxl = MathMax(mxl, MathAbs(legs[i].pl));
      for(int i = 0; i < B3P_MAX_LEGS; i++)
      {
         double v = 0;
         if(i < nLegs) v = legs[i].tpProg >= 0 ? legs[i].tpProg : (mxl > 0 ? MathAbs(legs[i].pl) / mxl : 0);
         m_tgt[B3A_AN_LEG0 + i] = MathMax(0.0, MathMin(1.0, v));
      }
      Draw();
   }

   void Draw()
   {
      if(!m_ok) return;
      const int W = B3P_W, P = B3P_PAD;
      const int CW = (W - 3 * P) / 2;          // largura de cada coluna
      const int LX = P, RX = P + CW + P;       // x das colunas
      int needH = m_min ? B3P_HEADER_H : m_h;
      if(m_cv.Height() != needH) m_cv.Resize(W, needH);
      m_cv.Erase(A(B3P_BG));

      //--- moldura + faixa de acento
      m_cv.Rectangle(0, 0, W - 1, m_cv.Height() - 1, A(B3P_LINE));
      for(int x = 1; x < W - 1; x++)
         m_cv.LineVertical(x, 1, 2, A(Mix(B3P_ACCENT, B3P_INFO, (double)x / W)));

      //--- HEADER (título + chip + sub | relógio)
      Text(P, 9, title, B3P_FONT_HEAD, -140, B3P_TEXT);
      int cx = P + TextW(title, B3P_FONT_HEAD, -140) + 10;
      Chip(cx, 10, chipText, chipClr);
      Text(P, 31, Ellip(sub, B3P_FONT_UI, -75, W - 190), B3P_FONT_UI, -75, B3P_MUTED);
      Text(W - 40, 12, clock, B3P_FONT_NUM, -140, B3P_ACCENT, TA_RIGHT | TA_TOP);
      if(m_min) { m_cv.Update(); return; }

      int y = B3P_HEADER_H;

      //--- DECISÃO + PRÓXIMA ENTRADA (largura total)
      Card(P, y, W - P, y + 46, Mix(B3P_BG, stripClr, 0.08), Mix(B3P_BG, stripClr, 0.45));
      RRect(P + 1, y + 1, P + 5, y + 45, 2, stripClr);
      string nt = Ellip(nextText, B3P_FONT_UI, -82, CW);
      int ntw = TextW(nt, B3P_FONT_UI, -82);
      Text(W - P - 12, y + 8, nt, B3P_FONT_UI, -82, B3P_TEXT, TA_RIGHT | TA_TOP);
      Text(P + 14, y + 8, Ellip(stripText, B3P_FONT_UIB, -88, W - 2 * P - 26 - ntw - 18), B3P_FONT_UIB, -88, stripClr);
      if(nextProg >= 0) Bar(P + 14, y + 33, W - 2 * P - 28, 4, m_disp[B3A_AN_NEXT], B3P_ACCENT_D, B3P_ACCENT, B3P_SURFACE2);
      y += 54;
      const int top = y;

      //==================== COLUNA ESQUERDA ====================
      int ly = top;
      Section(ly, LX, CW, "RESULTADO DO DIA  ·  LÍQUIDO REALIZADO", zeroDay > 0 ? StringFormat("%d no zero", zeroDay) : "");
      int kw = (CW - 12) / 3;
      int k1 = LX, k2 = LX + kw + 6, k3 = LX + 2 * (kw + 6);
      int tradesD = winsDay + lossDay;
      string assD = tradesD > 0 ? DoubleToString(100.0 * winsDay / tradesD, 0) + "%" : "--";
      color assC = tradesD == 0 ? B3P_MUTED : (winsDay * 2 >= tradesD ? B3P_PROFIT : B3P_WARN);
      Kpi(k1, ly, k1 + kw, ly + 54, "GANHAS", IntegerToString(winsDay), B3P_PROFIT, -130);
      Kpi(k2, ly, k2 + kw, ly + 54, "PERDIDAS", IntegerToString(lossDay), B3P_LOSS, -130);
      Kpi(k3, ly, k3 + kw, ly + 54, "ASSERTIVIDADE", assD, assC, -130, m_disp[B3A_AN_ASSD], B3P_ACCENT, B3P_PROFIT);
      ly += 60;
      Kpi(k1, ly, k1 + kw, ly + 46, "LUCRO DIA", Money(profitDay, false), B3P_PROFIT, -95);
      Kpi(k2, ly, k2 + kw, ly + 46, "PERDA DIA", lossDayAbs > 0.004 ? "-" + Money(lossDayAbs, false) : Money(0, false), B3P_LOSS, -95);
      Kpi(k3, ly, k3 + kw, ly + 46, "SALDO DIA", Money(netDay), netDay > 0.004 ? B3P_PROFIT : (netDay < -0.004 ? B3P_LOSS : B3P_TEXT), -95);
      ly += 52;

      // meta
      Card(LX, ly, LX + CW, ly + 40, B3P_SURFACE, B3P_LINE);
      Text(LX + 10, ly + 7, "META DIÁRIA", B3P_FONT_UIB, -70, B3P_MUTED);
      string metaTxt = targetOn ? StringFormat("%s / %s  %s", Money(netDay), Money(target, false),
                                                target > 0 ? DoubleToString(100.0 * MathMax(0.0, netDay) / target, 0) + "%" : "")
                                : "DESLIGADA";
      Text(LX + CW - 10, ly + 6, metaTxt, B3P_FONT_NUM, -80, targetHit ? B3P_GOLD : (targetOn ? B3P_TEXT : B3P_MUTED), TA_RIGHT | TA_TOP);
      Bar(LX + 10, ly + 27, CW - 20, 6, targetOn ? m_disp[B3A_AN_META] : 0, Mix(B3P_GOLD, B3P_WARN, 0.6), B3P_GOLD, B3P_SURFACE2);
      ly += 48;

      // períodos
      int tradesM = winsMonth + lossMonth;
      string assM = tradesM > 0 ? StringFormat("mês %s%%  %dG/%dP", DoubleToString(100.0 * winsMonth / tradesM, 0), winsMonth, lossMonth) : "mês --";
      Section(ly, LX, CW, "PERÍODO  ·  LÍQUIDO", assM);
      string pl[3] = {"SEMANA", "MÊS", "ANO"};
      double pv[3];
      pv[0] = week; pv[1] = month; pv[2] = year;
      int pk[3] = {B3A_AN_WEEK, B3A_AN_MONTH, B3A_AN_YEAR};
      Card(LX, ly, LX + CW, ly + 76, B3P_SURFACE, B3P_LINE);
      for(int k = 0; k < 3; k++)
      {
         int ry = ly + 9 + k * 22;
         color vc = pv[k] > 0.004 ? B3P_PROFIT : (pv[k] < -0.004 ? B3P_LOSS : B3P_TEXT);
         Text(LX + 10, ry + 1, pl[k], B3P_FONT_UIB, -70, B3P_MUTED);
         Bar(LX + 62, ry + 5, CW - 170, 5, m_disp[pk[k]], pv[k] >= 0 ? Mix(B3P_PROFIT, B3P_ACCENT_D, 0.6) : Mix(B3P_LOSS, B3P_BG, 0.5),
             pv[k] >= 0 ? B3P_PROFIT : B3P_LOSS, B3P_SURFACE2);
         Text(LX + CW - 10, ry, Money(pv[k]), B3P_FONT_NUM, -85, vc, TA_RIGHT | TA_TOP);
      }
      ly += 76;

      //==================== COLUNA DIREITA ====================
      int ry0 = top;
      Section(ry0, RX, CW, "EM ANDAMENTO  ·  ESTIMADO LÍQUIDO", nLegs > 0 ? "total " + Money(floatTotal) : "");
      if(nLegs == 0)
      {
         Card(RX, ry0, RX + CW, ry0 + 34, B3P_SURFACE, B3P_LINE);
         Text(RX + 12, ry0 + 17, "Nenhuma operação aberta", B3P_FONT_UI, -80, B3P_MUTED, TA_LEFT | TA_VCENTER);
         ry0 += 42;
      }
      else
      {
         const int rowH = 31;
         int ch = nLegs * rowH + 8 + (legsExtra > 0 ? 16 : 0) + (groupTpProg >= 0 ? 34 : 0);
         Card(RX, ry0, RX + CW, ry0 + ch, B3P_SURFACE, B3P_LINE);
         for(int i = 0; i < nLegs; i++)
         {
            int ry = ry0 + 7 + i * rowH;
            color dc = legs[i].dir > 0 ? B3P_ACCENT : B3P_SELL;
            color vc = legs[i].pl > 0.004 ? B3P_PROFIT : (legs[i].pl < -0.004 ? B3P_LOSS : B3P_TEXT);
            int bx = RX + 8;
            RRect(bx, ry + 1, bx + 42, ry + 15, 7, Mix(B3P_BG, dc, 0.22));
            Text(bx + 21, ry + 8, legs[i].tag, B3P_FONT_UIB, -70, dc, TA_CENTER | TA_VCENTER);
            Text(bx + 48, ry + 1, StringFormat("%s %s %.0fct @ %s", legs[i].when, legs[i].dir > 0 ? "C" : "V", legs[i].vol, legs[i].price),
                 B3P_FONT_UI, -78, B3P_TEXT);
            Text(RX + CW - 8, ry, Money(legs[i].pl), B3P_FONT_NUM, -88, vc, TA_RIGHT | TA_TOP);
            bool tp = legs[i].tpProg >= 0;   // barra = progresso até o TP desta operação
            Bar(bx, ry + 21, CW - 16, 3, m_disp[B3A_AN_LEG0 + i],
                tp ? B3P_ACCENT_D : (legs[i].pl >= 0 ? Mix(B3P_PROFIT, B3P_BG, 0.5) : Mix(B3P_LOSS, B3P_BG, 0.5)),
                tp ? B3P_PROFIT : (legs[i].pl >= 0 ? B3P_PROFIT : B3P_LOSS), B3P_SURFACE2);
         }
         int gy0 = ry0 + 7 + nLegs * rowH;
         if(legsExtra > 0)
         {
            Text(RX + 8, gy0, StringFormat("+ %d mais antiga(s) (no total)", legsExtra), B3P_FONT_UI, -70, B3P_MUTED);
            gy0 += 16;
         }
         if(groupTpProg >= 0)
         {
            m_cv.LineHorizontal(RX + 8, RX + CW - 8, gy0, A(B3P_LINE));
            Text(RX + 8, gy0 + 7, Ellip(groupTpText, B3P_FONT_UIB, -70, CW - 60), B3P_FONT_UIB, -70, B3P_MUTED);
            Text(RX + CW - 8, gy0 + 7, DoubleToString(100.0 * groupTpProg, 0) + "%", B3P_FONT_NUM, -80, B3P_ACCENT, TA_RIGHT | TA_TOP);
            Bar(RX + 8, gy0 + 24, CW - 16, 4, m_disp[B3A_AN_GTP], B3P_ACCENT_D, B3P_PROFIT, B3P_SURFACE2);
         }
         ry0 += ch + 8;
      }

      Section(ry0, RX, CW, "INFORMAÇÃO DA OPERAÇÃO");
      int ih = infoRangePct >= 0 ? 112 : 84;
      Card(RX, ry0, RX + CW, ry0 + ih, B3P_SURFACE, B3P_LINE);
      Text(RX + 12, ry0 + 8, Ellip(infoTitle, B3P_FONT_UIB, -82, CW - 20), B3P_FONT_UIB, -82, B3P_TEXT);
      Text(RX + 12, ry0 + 29, Ellip(infoPhase, B3P_FONT_UI, -76, CW - 20), B3P_FONT_UI, -76, B3P_INFO);
      Text(RX + 12, ry0 + 48, Ellip(infoZone, B3P_FONT_UI, -76, CW - 20), B3P_FONT_UI, -76, B3P_TEXT);
      if(infoRangePct >= 0)
      {
         int gx = RX + 36, gw = CW - 72, gy = ry0 + 72;
         Bar(gx, gy, gw, 5, 1.0, Mix(B3P_LOSS, B3P_BG, 0.35), Mix(B3P_PROFIT, B3P_BG, 0.35), B3P_SURFACE2);
         int mxp = gx + (int)MathRound(gw * MathMax(0.0, MathMin(1.0, m_disp[B3A_AN_RANGE])));
         m_cv.FillCircle(mxp, gy + 2, 6, A(B3P_BG));
         m_cv.FillCircle(mxp, gy + 2, 5, A(B3P_TEXT));
         m_cv.FillCircle(mxp, gy + 2, 2, A(B3P_ACCENT));
         Text(gx - 8, gy + 2, "mín", B3P_FONT_UI, -65, B3P_MUTED, TA_RIGHT | TA_VCENTER);
         Text(gx + gw + 8, gy + 2, "máx", B3P_FONT_UI, -65, B3P_MUTED, TA_LEFT | TA_VCENTER);
      }
      Text(RX + 12, ry0 + ih - 14, Ellip(infoExtra, B3P_FONT_UI, -70, CW - 20), B3P_FONT_UI, -70, B3P_MUTED, TA_LEFT | TA_VCENTER);
      ry0 += ih;

      //--- RODAPÉ: chips de risco + telemetria numa linha
      y = MathMax(ly, ry0) + 10;
      int fx = P;
      Chip(fx, y, chip1, chip1Clr);
      Chip(fx, y, chip2, chip2Clr);
      Chip(fx, y, chip3, chip3Clr);
      y += 28;

      if(y != m_h)
      {
         m_h = y;
         m_cv.Resize(W, m_h);
         Draw();   // redesenha no tamanho certo
         return;
      }
      m_cv.Update();
   }
};

#endif
