//+------------------------------------------------------------------+
//|                                              LZPanelM2Host.mqh   |
//|  Adaptador para integrar o painel MODELO 2 "QUADROS" (LZPanelM2.mqh) a um |
//|  EA existente com poucas linhas.                                 |
//|                                                                  |
//|  O host cuida de: estatisticas (dia/semana/mes/ano, win/loss),   |
//|  flutuante, relogio do servidor, PAUSA persistente e FECHAR TUDO |
//|  (posicoes + pendentes do EA, com retcode no log).               |
//|                                                                  |
//|  Uso no EA:                                                      |
//|    CLZM2Host g_ui;                                               |
//|    OnInit:   g_ui.Init("EA", "v1.00", magicLo, magicHi);          |
//|              EventSetTimer(1);   // se o EA ainda nao tiver      |
//|    OnTimer/OnTick: g_ui.SetState(label, cor, motivo);            |
//|              g_ui.BeginModule("TITULO");                         |
//|              g_ui.Row("Chave", "valor", cor);   // ate 8 linhas  |
//|              g_ui.Refresh();                                     |
//|    OnChartEvent: g_ui.OnChartEvent(id, sparam);                  |
//|    Porta de entrada: if(g_ui.Paused()) return;  // so novas      |
//|              entradas; gerenciamento de posicao abertas continua |
//|    OnDeinit: g_ui.Destroy();                                     |
//|                                                                  |
//|  Inputs (grupo proprio, sem Stop Loss):                          |
//|    InpUiX/InpUiY/InpUiW, InpUiMoeda                              |
//|  Somente ASCII.                                                  |
//+------------------------------------------------------------------+
#ifndef LZ_PANEL_M2_HOST_MQH
#define LZ_PANEL_M2_HOST_MQH

#include <Trade/Trade.mqh>
#include <LZ/LZPanelM2.mqh>

input group "=== PAINEL LZ (MODELO 2) ==="
input int    InpUiX     = 16;      // Painel: posicao X (px)
input int    InpUiY     = 24;      // Painel: posicao Y (px)
input int    InpUiW     = 420;     // Painel: largura (380..520)
#ifndef LZ_UI_DEFAULT_ACCENT
#define LZ_UI_DEFAULT_ACCENT C'139,124,255'   // o EA pode definir outra cor antes do #include
#endif
input color  InpUiAccent = LZ_UI_DEFAULT_ACCENT; // Painel: cor de destaque
#ifndef LZ_UI_DEFAULT_CURRENCY
#define LZ_UI_DEFAULT_CURRENCY "R$ "   // o EA pode definir outro prefixo antes do #include (ex.: "$ ")
#endif
input string InpUiMoeda = LZ_UI_DEFAULT_CURRENCY;   // Painel: prefixo da moeda
input bool   InpUiEscalaAuto = true;   // Painel: tamanho automatico pela altura do grafico
input double InpUiEscala     = 1.15;   // Painel: tamanho fixo se o automatico for false (1.00 = menor)

class CLZM2Host
{
private:
   CLZPanelM2 m_panel;
   CLZM2Stats m_stats;
   CTrade     m_trade;
   SLZM2Data  m_d;
   string     m_name, m_ver, m_gvPause, m_extraSub;
   long       m_lo, m_hi;
   bool       m_paused;
   bool       m_inited;
   int        m_px, m_py;   // posicao alternativa (SetPosition); INT_MIN = usar InpUiX/InpUiY
   bool       m_ext;        // true = o EA ja tem pausa/fechar tudo proprios (usa Handle)
   int        m_dev;
   datetime   m_lastDraw, m_lastStats;
   string     m_lastEvt;
   string     m_stLabel, m_stReason;
   datetime   m_waitT;      // ultima vez que o EA montou o bloco de espera (TimeLocal)
   bool       m_waitAuto;   // bloco atual e o generico do host
   datetime   m_lastEntry, m_lastEntryScan;
   color      m_stColor;

   bool MagicOk(const long mg) const
   {
      if(m_lo < 0) return true;
      return mg >= m_lo && mg <= m_hi;
   }

   double Floating(int &cnt)
   {
      double f = 0; cnt = 0;
      for(int i = PositionsTotal() - 1; i >= 0; i--)
      {
         ulong tk = PositionGetTicket(i);
         if(tk == 0) continue;
         if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
         if(!MagicOk(PositionGetInteger(POSITION_MAGIC))) continue;
         f += PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP);
         cnt++;
      }
      return f;
   }

   void CloseAll()
   {
      int ok = 0, fail = 0, canc = 0;
      m_trade.SetDeviationInPoints(m_dev);
      m_trade.SetTypeFillingBySymbol(_Symbol);
      for(int i = PositionsTotal() - 1; i >= 0; i--)
      {
         ulong tk = PositionGetTicket(i);
         if(tk == 0) continue;
         if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
         if(!MagicOk(PositionGetInteger(POSITION_MAGIC))) continue;
         if(m_trade.PositionClose(tk)) ok++;
         else
         {
            fail++;
            PrintFormat("%s | EVENT=UI_CLOSE_ALL_FAIL | Ticket=%I64u | Retcode=%u | %s", m_name, tk,
                        m_trade.ResultRetcode(), m_trade.ResultRetcodeDescription());
         }
      }
      for(int i = OrdersTotal() - 1; i >= 0; i--)
      {
         ulong tk = OrderGetTicket(i);
         if(tk == 0) continue;
         if(OrderGetString(ORDER_SYMBOL) != _Symbol) continue;
         if(!MagicOk(OrderGetInteger(ORDER_MAGIC))) continue;
         if(m_trade.OrderDelete(tk)) canc++;
         else
            PrintFormat("%s | EVENT=UI_CANCEL_FAIL | Ticket=%I64u | Retcode=%u | %s", m_name, tk,
                        m_trade.ResultRetcode(), m_trade.ResultRetcodeDescription());
      }
      m_paused = true;
      GlobalVariableSet(m_gvPause, 1.0);
      m_lastEvt = StringFormat("fechar tudo: %d ok, %d falha, %d pend.", ok, fail, canc);
      PrintFormat("%s | EVENT=UI_CLOSE_ALL | Closed=%d | Failed=%d | PendingCanceled=%d | Paused=true", m_name, ok, fail, canc);
      m_lastStats = 0;
   }

public:
   CLZM2Host() : m_name("EA"), m_ver(""), m_gvPause(""), m_extraSub(""), m_lo(-1), m_hi(-1), m_paused(false),
                 m_inited(false), m_px(INT_MIN), m_py(INT_MIN), m_ext(false), m_dev(30), m_lastDraw(0), m_lastStats(0), m_lastEvt("-"),
                 m_stLabel("ATIVO"), m_stReason("Operando"), m_stColor(LZM1_PROFIT),
                 m_waitT(0), m_waitAuto(false), m_lastEntry(0), m_lastEntryScan(0) {}

   //--- magicLo < 0 = todos os magics; magicLo..magicHi = faixa
   void Init(const string name, const string ver, const long magicLo, const long magicHi, const int deviation = 30)
   {
      m_name = name; m_ver = ver; m_lo = magicLo; m_hi = magicHi; m_dev = deviation;
      string key = StringFormat("%s_%s_%I64d", name, _Symbol, magicLo);
      StringReplace(key, " ", "_");
      m_gvPause = "LZUI_" + key + "_paused";
      m_paused  = GlobalVariableCheck(m_gvPause) && GlobalVariableGet(m_gvPause) > 0.5;
      m_panel.Init("LZUI_" + key + "_", m_px == INT_MIN ? InpUiX : m_px, m_py == INT_MIN ? InpUiY : m_py, InpUiW);
      m_panel.SetScale(InpUiEscalaAuto, InpUiEscala);
      m_inited = true;
      m_d.Reset();
      PrintFormat("%s | EVENT=UI_INIT | Panel=M2 | Paused=%s", m_name, m_paused ? "true" : "false");
      Refresh(true);
   }

   void Destroy() { m_panel.Destroy(); }
   bool Paused() const { return m_paused; }
   double DayNet() const { return m_stats.day; }   // liquido realizado do dia (ultimo Refresh)

   //--- modo externo: o EA mantem a propria pausa e o proprio fechar tudo.
   //    O painel so mostra o estado (SetPaused/SetState) e devolve a acao (Handle).
   void SetPosition(const int x, const int y) { m_px = x; m_py = y; }   // antes de Init
   void SetExternalControl(const bool v) { m_ext = v; }
   void SetPaused(const bool v) { m_paused = v; }
   void SetExtra(const string l1, const string l2) { m_d.extra1 = l1; m_d.extra2 = l2; }   // botoes extras opcionais (acoes LZM1_ACT_EXTRA1/2)
   ENUM_LZM1_ACTION Handle(const int id, const string &sparam)
   {
      if(!m_inited) return LZM1_ACT_NONE;
      ENUM_LZM1_ACTION a = m_panel.OnEvent(id, sparam);
      if(a == LZM1_ACT_REDRAW) Refresh(true);
      return a;
   }

   //--- meta diaria (item fixo do painel). goal <= 0 = sem meta
   void SetGoal(const double goal) { m_d.goalOn = goal > 0; m_d.goal = goal; }

   //--- bloco "o que estou esperando". Sem BeginWait ha mais de 5 s o host
   //    mostra um bloco generico (conexao, algo, mercado, pausa, spread, posicao).
   void BeginWait(const string title, const string side = "", const color sideColor = LZM1_TEXT)
   {
      m_d.waitTitle = title; m_d.waitSide = side; m_d.waitSideC = sideColor;
      m_d.waitN = 0; m_d.footN = 0; m_d.msgN = 0;
      m_waitT = TimeLocal(); m_waitAuto = false;
   }
   //--- bloco generico + espaco para o EA acrescentar linhas/rodape depois
   void AutoWait()
   {
      m_d.msgN = 0;
      LZM1_AutoWait(m_d, m_lo, m_hi, m_paused);
      m_waitT = TimeLocal(); m_waitAuto = true;
   }
   void WaitRow(const int status, const string k, const string v) { m_d.AddWait(status, k, v); }
   void WaitFoot(const string t, const color c = LZM1_MUTED) { m_d.AddFoot(t, c); }
   void WaitMsg(const string t) { m_d.AddMsg(t); }
   //--- rodape padrao: conexao/algo/ticks + ultima entrada do EA
   void WaitFootLife()
   {
      color c; string t = LZM1_LifeText(_Symbol, c);
      if(t != "") m_d.AddFoot(t, c);
   }
   void WaitFootLastEntry()
   {
      datetime nowL = TimeLocal();
      if(m_lastEntryScan == 0 || nowL - m_lastEntryScan >= 30)
      { m_lastEntry = LZM1_LastEntry(m_lo, m_hi, _Symbol); m_lastEntryScan = nowL; }
      m_d.AddFoot(m_lastEntry > 0 ? "Ultima entrada ha " + LZM1_Dur((long)(TimeCurrent() - m_lastEntry))
                                  : "Nenhuma entrada nos ultimos 30 dias");
   }

   //--- estado do EA (ignorado enquanto pausado)
   void SetState(const string label, const color c, const string reason)
   { m_stLabel = label; m_stColor = c; m_stReason = reason; }

   void BeginModule(const string title)
   {
      m_d.modTitle = title; m_d.modN = 0;
      for(int i = 0; i < LZM1_MAX_ROWS; i++) { m_d.modK[i] = ""; m_d.modV[i] = ""; m_d.modC[i] = LZM1_TEXT; }
   }
   void Row(const string k, const string v, const color c = LZM1_TEXT) { m_d.AddRow(k, v, c); }

   //--- redesenha (no maximo 1x por segundo, a menos que force)
   void Refresh(const bool force = false)
   {
      if(!m_inited) return;
      datetime now = TimeTradeServer();
      datetime lnow = TimeLocal();
      if(!force && lnow == m_lastDraw) return;
      m_lastDraw = lnow;

      if(m_lastStats == 0 || lnow - m_lastStats >= 3)
      {
         m_stats.RefreshEx(m_lo, _Symbol, now, m_hi > m_lo ? m_hi : -1);
         m_lastStats = lnow;
      }

      int cnt; double flt = Floating(cnt);
      MqlDateTime t; TimeToStruct(now, t);
      string dow[7] = {"DOM", "SEG", "TER", "QUA", "QUI", "SEX", "SAB"};

      m_d.eaName   = m_name;
      m_d.eaSub    = m_ver + " | " + _Symbol + " | " + (m_lo < 0 ? "todos" : IntegerToString(m_lo));
      m_d.currency = InpUiMoeda;
      m_d.clock    = StringFormat("%02d:%02d:%02d", t.hour, t.min, t.sec);
      m_d.clockSub = StringFormat("SERVIDOR  %s %02d/%02d", dow[t.day_of_week], t.day, t.mon);
      m_d.dayNet   = m_stats.day;  m_d.weekNet = m_stats.week;
      m_d.monthNet = m_stats.month; m_d.yearNet = m_stats.year;
      m_d.floating = flt;
      m_d.wins = m_stats.wins; m_d.losses = m_stats.losses; m_d.payoff = m_stats.Payoff();
      m_d.paused = m_paused;
      m_d.accent = InpUiAccent;
      for(int i = 0; i < LZM2_SPARK_N; i++) m_d.spark[i] = m_stats.dayNet[i];
      m_d.tickN = m_stats.lastN;
      for(int i = 0; i < m_stats.lastN; i++) m_d.tick[i] = m_stats.last[i];

      if(m_paused && !m_ext)
      {
         m_d.stateLabel = "PAUSADO"; m_d.stateColor = LZM1_WARN;
         m_d.reason = "Pausa do usuario | novas entradas bloqueadas (" + m_lastEvt + ")";
      }
      else
      {
         m_d.stateLabel = m_stLabel; m_d.stateColor = m_stColor; m_d.reason = m_stReason;
      }
      if(!m_stats.ok) m_d.reason = "Historico indisponivel | resultado pode estar incompleto";
      if(m_waitT == 0 || lnow - m_waitT > 5)
      {
         AutoWait();
         WaitFootLastEntry();
      }
      m_panel.Draw(m_d);
   }

   //--- o tester visual nao entrega OnChartEvent: devolve o nome do botao pressionado ("" = nenhum).
   //    Chamar a cada tick e repassar como CHARTEVENT_OBJECT_CLICK.
   string TesterClick()
   {
      if(!m_inited || !MQLInfoInteger(MQL_VISUAL_MODE)) return "";
      string ids[5] = {"close", "pause", "min", "x1", "x2"};
      for(int i = 0; i < 5; i++)
      {
         string n = m_panel.Prefix() + ids[i];
         if(ObjectFind(0, n) >= 0 && ObjectGetInteger(0, n, OBJPROP_STATE) != 0)
         {
            ObjectSetInteger(0, n, OBJPROP_STATE, false);
            return n;
         }
      }
      return "";
   }
   void PollTester()
   {
      if(m_ext) return;
      string n = TesterClick();
      if(n != "") OnChartEvent(CHARTEVENT_OBJECT_CLICK, n);
   }

   //--- chamar em OnChartEvent. Devolve true se o evento era do painel.
   bool OnChartEvent(const int id, const string &sparam)
   {
      if(!m_inited || m_ext) return false;
      ENUM_LZM1_ACTION a = m_panel.OnEvent(id, sparam);
      if(a == LZM1_ACT_NONE) return false;
      if(a == LZM1_ACT_PAUSE_TOGGLE)
      {
         m_paused = !m_paused;
         GlobalVariableSet(m_gvPause, m_paused ? 1.0 : 0.0);
         m_lastEvt = m_paused ? "pausado" : "retomado";
         PrintFormat("%s | EVENT=UI_PAUSE | Paused=%s", m_name, m_paused ? "true" : "false");
      }
      else if(a == LZM1_ACT_CLOSE_ALL)
      {
         PrintFormat("%s | EVENT=UI_CLOSE_ALL_CLICK", m_name);
         CloseAll();
      }
      Refresh(true);
      return true;
   }
};

#endif
