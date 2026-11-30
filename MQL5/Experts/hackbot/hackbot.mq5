//+------------------------------------------------------------------+
//|                                   astrahvh_EA_WIN_M1_v5_Pro.mq5  |
//|   EA exclusivo para MINI ÍNDICE (WIN) com PAINEL profissional    |
//|                                                                  |
//|   v5.0 - Novidades                                               |
//|   [NOVO] Filtro ADX avançado (teto, ADX subindo, spread de DI)   |
//|          sem ATR: reage mais rápido                              |
//|   [1a]   Cooldown persistente: sinal separado de desenho e de    |
//|          estado; sem repaint por reprocessamento                 |
//|   [1g]   Estatísticas do dia em cache (OnTradeTransaction)       |
//|   [1h]   Dia de pregão configurável (meia-noite, hora fixa ou    |
//|          sessão do símbolo) + diagnóstico de fuso no log         |
//|   [3]    Classes, máquina de estados única, constantes nomeadas  |
//|          e validação completa de parâmetros                      |
//+------------------------------------------------------------------+
#property copyright   "astrahvh"
#property version     "5.00"
#property description "EA WIN M1 - RSI/EMA/ADX/CCI + filtro ADX avançado, painel e gestão de risco"
#property strict

#include <Trade/Trade.mqh>

//+------------------------------------------------------------------+
//| ENUMS                                                            |
//+------------------------------------------------------------------+
enum ENUM_HACKER { HACKER_ON = 1, HACKER_OFF = 2 };

enum ENUM_DAY_MODE
  {
   DAY_SERVER_MIDNIGHT = 0,   // Meia-noite do servidor
   DAY_CUSTOM_HOUR     = 1,   // Hora fixa (definida abaixo)
   DAY_SYMBOL_SESSION  = 2    // Início da sessão do símbolo
  };

enum ENUM_EA_STATE
  {
   ST_LOADING = 0,
   ST_PAUSED,
   ST_EOD,
   ST_DISCONNECTED,
   ST_NO_TRADE,
   ST_LIMIT,
   ST_OUT_OF_HOURS,
   ST_SPREAD,
   ST_READY
  };

enum ENUM_PANEL_ACTION
  {
   PA_NONE = 0,
   PA_MINIMIZE,
   PA_PAUSE,
   PA_CLOSE,
   PA_BUY,
   PA_SELL
  };

//+------------------------------------------------------------------+
//| INPUTS                                                           |
//+------------------------------------------------------------------+
input group "=== Painel ==="
input bool        ShowPanel    = true;          // Exibir painel
input int         PanelX       = 10;            // Posição X (px)
input int         PanelY       = 25;            // Posição Y (px)
input bool        StartPaused  = false;         // Iniciar com o robô pausado

input group "=== Visual dos sinais no gráfico ==="
input bool        ShowSignals  = true;          // Desenhar sinais no gráfico
input ENUM_HACKER hacker_sel   = HACKER_ON;     // Modo Hacker Visual
input bool        ShowNeutral  = false;         // Mostrar pontos NEUTRO
input int         HistoryBars  = 500;           // Velas de histórico com sinais desenhados

input group "=== Estratégia (mesma lógica do indicador) ==="
input int            period      = 20;          // Período da média do RSI
input ENUM_MA_METHOD fn          = MODE_SMA;    // Média Móvel do RSI
input ENUM_APPLIED_PRICE source1 = PRICE_CLOSE; // Fonte do RSI
input int    EmaFastP   = 9;                    // EMA rápida
input int    EmaSlowP   = 21;                   // EMA lenta
input int    SlopeBars  = 3;                    // Barras p/ inclinação EMA lenta
input int    ADXPeriod  = 14;                   // Período ADX
input double ADXMin     = 20.0;                 // ADX mínimo
input double RSIBuyMin  = 52.0;                 // RSI mínimo compra
input double RSIBuyMax  = 68.0;                 // RSI máximo compra
input double RSISellMax = 48.0;                 // RSI máximo venda
input double RSISellMin = 32.0;                 // RSI mínimo venda
input double CCIMax     = 180.0;                // |CCI| máximo
input double BodyMinPct = 50.0;                 // Corpo mínimo da vela (%)
input int    Cooldown   = 5;                    // Mín. de velas entre sinais
input bool   AllowBuy   = true;                 // Permitir compras
input bool   AllowSell  = true;                 // Permitir vendas

input group "=== Filtro ADX avançado (força / volatilidade) ==="
input bool   UseAdxFilter   = true;             // Usar filtro ADX avançado (além do ADX mínimo)
input double ADXMax         = 60.0;             // ADX máximo - acima = tendência esgotada (0 = off)
input int    ADXRiseBars    = 2;                // ADX deve estar subindo vs N velas atrás (0 = off)
input double ADXRiseMin     = 0.0;              // Subida mínima do ADX nesse intervalo (pontos de ADX)
input double DIMinSpread    = 5.0;              // |+DI - -DI| mínimo (0 = off)

input group "=== Stop, alvo e trailing (em PONTOS do índice) ==="
input double StopOffsetPts = 0;                 // Folga além da mín./máx. do candle (pts)
input double MaxStopPts    = 0;                 // Ignora sinal se stop > X pts (0 = sem limite)
input double TP_Points     = 50;                // Alvo em pontos
input bool   UseTrailing   = true;              // Usar trailing stop
input double TrailStartPts = 30;                // Lucro (pts) para ativar o trailing
input double TrailDistPts  = 30;                // Distância do trailing (pts)
input double TrailStepPts  = 10;                // Passo do trailing (pts)
input bool   InpStopsServidor   = true;   // Stop/alvo como ORDENS na corretora (true, recomendado ao vivo) ou VIRTUAIS por bid/ask (false; precisa do terminal ligado)
input bool   InpVirtualNoTester = true;   // No testador usar stop/alvo virtuais (o testador da Clear dispara ordens de servidor falso)

input group "=== Posição ==="
input bool   UseRiskPercent = false;            // true = contratos por % de risco
input double RiskPercent    = 0.5;              // % do saldo arriscado por trade
input double FixedLot       = 1;                // Contratos (se % desligado)
input double MaxSpreadPts   = 10;               // Spread máx. em pontos (0 = off)
input int    DeviationPts   = 20;               // Desvio máx. (slippage)

input group "=== Limites diários e horário (hora do servidor) ==="
input int    MaxTradesDay   = 0;                // Máx. de operações por dia (0 = sem limite)
input double MaxDailyLoss   = 0;                // Perda diária máx. em R$ (0 = off)
input double MaxDailyGain   = 0;                // Meta diária em R$ (0 = off)
input bool   UseTimeFilter  = true;             // Filtrar horário de entrada
input int    StartHour      = 9;                // Início - hora
input int    StartMin       = 5;                // Início - minuto
input int    EndHour        = 17;               // Fim das entradas - hora
input int    EndMin         = 0;                // Fim das entradas - minuto
input bool   CloseEOD       = true;             // Fechar tudo no fim do dia (day trade)
input int    CloseHour      = 17;               // Fechamento - hora
input int    CloseMin       = 45;               // Fechamento - minuto

input group "=== Dia de pregão (para resultado/limites diários) ==="
input ENUM_DAY_MODE DayMode = DAY_SERVER_MIDNIGHT; // Quando começa o "dia"
input int    DayStartHour   = 0;                // Hora fixa de início (modo hora fixa)
input int    DayStartMin    = 0;                // Minuto fixo de início (modo hora fixa)

input group "=== Geral ==="
input bool   RestrictToWIN  = true;             // Só roda em mini índice (WIN)
input long   MagicNumber    = 20260404;         // Magic Number
input string TradeComment   = "astrahvh_WIN";   // Comentário das ordens

//--- Modo de stop/alvo: g_srv = true -> ordens na corretora; false -> virtuais por bid/ask
bool   g_srv = true;
double g_vSL = 0, g_vTP = 0;
string VKey(const string s) { return "HKB_" + IntegerToString((long)MagicNumber) + "_" + _Symbol + "_" + s; }
void   VSave() { if(MQLInfoInteger(MQL_TESTER)) return; GlobalVariableSet(VKey("SL"), g_vSL); GlobalVariableSet(VKey("TP"), g_vTP); }
void   VLoad() { if(GlobalVariableCheck(VKey("SL"))) g_vSL = GlobalVariableGet(VKey("SL")); if(GlobalVariableCheck(VKey("TP"))) g_vTP = GlobalVariableGet(VKey("TP")); }
bool   VSet(const double sl, const double tp) { g_vSL = sl; g_vTP = tp; VSave(); return true; }
void   VInit()
  {
   g_srv = InpStopsServidor && !(MQLInfoInteger(MQL_TESTER) && InpVirtualNoTester);
   if(!g_srv) VLoad();
   Print("Stop/alvo: ", g_srv ? "ORDENS na corretora" : "VIRTUAIS por bid/ask (sem ordem de proteção na corretora; precisa do terminal ligado)");
  }
//--- Lucro em aberto da posição selecionada: pelo preço no modo virtual (no testador da Clear POSITION_PROFIT vem errado)
double PosPLSel()
  {
   double sw = PositionGetDouble(POSITION_SWAP);
   double ts = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE), tv = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE);
   if(g_srv || ts <= 0 || tv <= 0) return PositionGetDouble(POSITION_PROFIT) + sw;
   double open = PositionGetDouble(POSITION_PRICE_OPEN);
   double d = (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY) ? SymbolInfoDouble(_Symbol, SYMBOL_BID) - open : open - SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   return d / ts * tv * PositionGetDouble(POSITION_VOLUME) + sw;
  }

//+------------------------------------------------------------------+
//| CONSTANTES (sem números mágicos espalhados)                      |
//+------------------------------------------------------------------+
#define EA_VERSION              "v5.0"
#define PREFIX                  "astrahvhEA_"
#define PNL                     "astrahvhPNL_"

#define WARMUP                  200      // velas extras p/ aquecer indicadores
#define PERIOD_CCI              20       // período fixo do CCI
#define MAX_CATCHUP_BARS        20       // acima disso recarrega o histórico
#define MIN_HISTORY_BARS        50
#define MAX_HISTORY_BARS        5000

#define PANEL_REFRESH_MS        700      // throttle do painel no OnTick
#define DAY_CACHE_MAX_AGE_SEC   60       // revalida o cache do dia no máx. a cada 60 s
#define PROTECT_DELAY_MS        200      // espera antes de colocar SL/TP após fallback
#define ARROW_OFFSET_FACTOR     0.6      // afastamento das setas em relação ao range
#define ARROW_MIN_RANGE_TICKS   10       // range mínimo (em _Point) p/ afastar setas

#define PW                      320      // largura do painel
#define ROWH                    18       // altura da linha
#define FONT_N                  "Segoe UI"
#define FONT_B                  "Segoe UI Semibold"

//--- Cores do desenho
color color_buy = C'0,255,65', color_sell = C'255,0,85', color_yellow = C'255,234,0', color_cyan = C'0,229,255';

//--- Paleta do painel
color C_BG     = C'14,18,28';
color C_HDR    = C'22,30,50';
color C_STBG   = C'20,26,42';
color C_BORDER = C'44,56,84';
color C_SEP    = C'34,44,68';
color C_MUTED  = C'118,132,162';
color C_TEXT   = C'228,234,246';
color C_GREEN  = C'0,214,143';
color C_RED    = C'255,82,102';
color C_AMBER  = C'255,184,0';
color C_ACCENT = C'0,184,255';
color C_GRAY   = C'140,150,172';

//+------------------------------------------------------------------+
//| ESTRUTURAS                                                       |
//+------------------------------------------------------------------+
struct DayData
  {
   int    entries;
   int    wins;
   int    losses;
   double gw;
   double gl;
   double net;
  };

struct PosInfo
  {
   bool   has;
   long   type;
   double vol;
   double open;
   double cur;
   double sl;
   double tp;
   double profit;
  };

struct SigBar
  {
   datetime time;
   double   open, high, low, close;
   double   adx, adxRef, diSp;   // ADX atual, ADX de N velas atrás, |+DI - -DI|
   bool     volOk;
   int      raw;     // sinal bruto (antes do cooldown)
   int      dir;     // sinal final (+1 compra, -1 venda, 0 nada)
  };

struct PanelData
  {
   ENUM_EA_STATE state;
   DayData       day;
   datetime      dayStart;
   double        floating;
   double        bid, ask, spread;
   int           barSecLeft;
   datetime      lastSig;
   int           lastSigDir;
   int           coolRemaining;
   PosInfo       pos;
   bool          volValid;
   bool          volOk;
   double        adx, adxRef, diSp;
   bool          paused, allowBuy, allowSell;
  };

//+------------------------------------------------------------------+
//| UTILIDADES                                                       |
//+------------------------------------------------------------------+
int MinutesOfDay(datetime t)
  {
   MqlDateTime d;
   TimeToStruct(t, d);
   return d.hour * 60 + d.min;
  }
//+------------------------------------------------------------------+
double RoundToTick(double price, int mode) // mode: -1 baixo, 0 próximo, 1 cima
  {
   double ts = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   if(ts <= 0) return NormalizeDouble(price, _Digits);
   double q = price / ts;
   if(mode < 0)      q = MathFloor(q + 1e-9);
   else if(mode > 0) q = MathCeil(q - 1e-9);
   else              q = MathRound(q);
   return NormalizeDouble(q * ts, _Digits);
  }
//+------------------------------------------------------------------+
string Money(double v)
  {
   return (v >= 0 ? "+" : "-") + "R$ " + DoubleToString(MathAbs(v), 2);
  }
//+------------------------------------------------------------------+
bool TimeOk()
  {
   if(!UseTimeFilter) return true;
   int now   = MinutesOfDay(TimeCurrent());
   int start = StartHour * 60 + StartMin;
   int end   = EndHour * 60 + EndMin;
   return (now >= start && now < end);
  }
//+------------------------------------------------------------------+
bool IsAfterClose()
  {
   return CloseEOD && MinutesOfDay(TimeCurrent()) >= CloseHour * 60 + CloseMin;
  }
//+------------------------------------------------------------------+
string StateText(ENUM_EA_STATE s)
  {
   switch(s)
     {
      case ST_LOADING:      return "CARREGANDO...";
      case ST_PAUSED:       return "PAUSADO";
      case ST_EOD:          return "ENCERRADO (FIM DO DIA)";
      case ST_DISCONNECTED: return "SEM CONEXÃO";
      case ST_NO_TRADE:     return "TRADING DESABILITADO";
      case ST_LIMIT:        return "LIMITE DIÁRIO ATINGIDO";
      case ST_OUT_OF_HOURS: return "FORA DO HORÁRIO";
      case ST_SPREAD:       return "SPREAD ALTO";
      case ST_READY:        return "OPERANDO";
     }
   return "?";
  }
//+------------------------------------------------------------------+
color StateColor(ENUM_EA_STATE s)
  {
   switch(s)
     {
      case ST_READY:        return C_GREEN;
      case ST_PAUSED:
      case ST_SPREAD:       return C_AMBER;
      case ST_LIMIT:
      case ST_DISCONNECTED:
      case ST_NO_TRADE:     return C_RED;
      default:              return C_GRAY;
     }
  }
//+------------------------------------------------------------------+
//| VALIDAÇÃO DE PARÂMETROS                                          |
//+------------------------------------------------------------------+
bool ValidateInputs(string &err)
  {
   // Estratégia
   if(period < 2)                       { err = "period (média do RSI) deve ser >= 2"; return false; }
   if(EmaFastP < 1)                     { err = "EmaFastP deve ser >= 1"; return false; }
   if(EmaSlowP <= EmaFastP)             { err = "EmaSlowP deve ser maior que EmaFastP"; return false; }
   if(SlopeBars < 1)                    { err = "SlopeBars deve ser >= 1"; return false; }
   if(ADXPeriod < 2)                    { err = "ADXPeriod deve ser >= 2"; return false; }
   if(ADXMin < 0 || ADXMin > 100)       { err = "ADXMin deve estar entre 0 e 100"; return false; }
   if(RSIBuyMin < 0 || RSIBuyMax > 100 || RSIBuyMin >= RSIBuyMax)
                                        { err = "RSI compra: precisa 0 <= RSIBuyMin < RSIBuyMax <= 100"; return false; }
   if(RSISellMin < 0 || RSISellMax > 100 || RSISellMin >= RSISellMax)
                                        { err = "RSI venda: precisa 0 <= RSISellMin < RSISellMax <= 100"; return false; }
   if(CCIMax <= 0)                      { err = "CCIMax deve ser > 0"; return false; }
   if(BodyMinPct < 0 || BodyMinPct > 100) { err = "BodyMinPct deve estar entre 0 e 100"; return false; }
   if(Cooldown < 0)                     { err = "Cooldown deve ser >= 0"; return false; }
   if(HistoryBars < MIN_HISTORY_BARS || HistoryBars > MAX_HISTORY_BARS)
                                        { err = StringFormat("HistoryBars deve estar entre %d e %d", MIN_HISTORY_BARS, MAX_HISTORY_BARS); return false; }

   // Filtro ADX avançado
   if(ADXMax < 0 || ADXMax > 100)       { err = "ADXMax deve estar entre 0 e 100 (0 = off)"; return false; }
   if(ADXMax > 0 && ADXMax <= ADXMin)   { err = "ADXMax deve ser maior que ADXMin"; return false; }
   if(ADXRiseBars < 0 || ADXRiseBars > 20) { err = "ADXRiseBars deve estar entre 0 e 20"; return false; }
   if(ADXRiseMin < 0)                   { err = "ADXRiseMin deve ser >= 0"; return false; }
   if(DIMinSpread < 0)                  { err = "DIMinSpread deve ser >= 0"; return false; }

   // Stop / alvo / trailing
   if(StopOffsetPts < 0)                { err = "StopOffsetPts deve ser >= 0"; return false; }
   if(MaxStopPts < 0)                   { err = "MaxStopPts deve ser >= 0"; return false; }
   if(TP_Points <= 0)                   { err = "TP_Points deve ser > 0"; return false; }
   if(UseTrailing)
     {
      if(TrailStartPts <= 0 || TrailDistPts <= 0 || TrailStepPts <= 0)
                                        { err = "Trailing: início, distância e passo devem ser > 0"; return false; }
      if(TrailStartPts >= TP_Points)
         PrintFormat("AVISO: TrailStartPts (%.0f) >= TP_Points (%.0f): o trailing nunca será ativado antes do alvo.", TrailStartPts, TP_Points);
     }

   // Posição
   if(!UseRiskPercent && FixedLot <= 0) { err = "FixedLot deve ser > 0"; return false; }
   if(UseRiskPercent && (RiskPercent <= 0 || RiskPercent > 100))
                                        { err = "RiskPercent deve estar entre 0 e 100"; return false; }
   if(MaxSpreadPts < 0)                 { err = "MaxSpreadPts deve ser >= 0"; return false; }
   if(DeviationPts < 0)                 { err = "DeviationPts deve ser >= 0"; return false; }

   // Limites diários
   if(MaxTradesDay < 0 || MaxDailyLoss < 0 || MaxDailyGain < 0)
                                        { err = "Limites diários não podem ser negativos"; return false; }

   // Horários
   if(StartHour < 0 || StartHour > 23 || EndHour < 0 || EndHour > 23 || CloseHour < 0 || CloseHour > 23)
                                        { err = "Horas devem estar entre 0 e 23"; return false; }
   if(StartMin < 0 || StartMin > 59 || EndMin < 0 || EndMin > 59 || CloseMin < 0 || CloseMin > 59)
                                        { err = "Minutos devem estar entre 0 e 59"; return false; }
   if(UseTimeFilter && StartHour * 60 + StartMin >= EndHour * 60 + EndMin)
                                        { err = "Horário de início deve ser anterior ao fim das entradas"; return false; }
   if(CloseEOD && UseTimeFilter && CloseHour * 60 + CloseMin < EndHour * 60 + EndMin)
                                        { err = "Fechamento do dia deve ser igual/posterior ao fim das entradas"; return false; }
   if(DayStartHour < 0 || DayStartHour > 23 || DayStartMin < 0 || DayStartMin > 59)
                                        { err = "Início do dia de pregão inválido"; return false; }

   // Geral
   if(MagicNumber <= 0)                 { err = "MagicNumber deve ser > 0"; return false; }
   if(_Period != PERIOD_M1)
      PrintFormat("AVISO: o EA foi desenhado para M1 e está rodando em %s.", EnumToString(_Period));

   err = "";
   return true;
  }

//+------------------------------------------------------------------+
//| CLASSE: estatísticas do dia (com cache e dia de pregão)          |
//+------------------------------------------------------------------+
class CDayStats
  {
private:
   DayData  m_d;
   bool     m_dirty;
   datetime m_dayStart;
   datetime m_lastRefresh;

   void Refresh()
     {
      ZeroMemory(m_d);
      datetime now = TimeCurrent();
      if(!HistorySelect(m_dayStart, now))
        {
         m_dirty = true;     // tenta de novo no próximo acesso
         return;
        }

      int total = HistoryDealsTotal();
      for(int i = 0; i < total; i++)
        {
         ulong tk = HistoryDealGetTicket(i);
         if(tk == 0) continue;
         if(HistoryDealGetString(tk, DEAL_SYMBOL) != _Symbol) continue;
         if(HistoryDealGetInteger(tk, DEAL_MAGIC) != MagicNumber) continue;

         long entry = HistoryDealGetInteger(tk, DEAL_ENTRY);
         if(entry == DEAL_ENTRY_IN)
            m_d.entries++;
         if(entry == DEAL_ENTRY_OUT || entry == DEAL_ENTRY_OUT_BY || entry == DEAL_ENTRY_INOUT)
           {
            double pl = HistoryDealGetDouble(tk, DEAL_PROFIT) +
                        HistoryDealGetDouble(tk, DEAL_COMMISSION) +
                        HistoryDealGetDouble(tk, DEAL_SWAP) +
                        HistoryDealGetDouble(tk, DEAL_FEE);
            m_d.net += pl;
            if(pl > 0)      { m_d.wins++;   m_d.gw += pl; }
            else if(pl < 0) { m_d.losses++; m_d.gl += -pl; }
           }
        }
      m_dirty       = false;
      m_lastRefresh = now;
     }

   datetime ComputeDayStart()
     {
      datetime now = TimeCurrent();
      MqlDateTime dt;
      TimeToStruct(now, dt);
      int secNow       = dt.hour * 3600 + dt.min * 60 + dt.sec;
      datetime midnight = now - secNow;
      datetime start   = midnight;

      switch(DayMode)
        {
         case DAY_CUSTOM_HOUR:
            start = midnight + DayStartHour * 3600 + DayStartMin * 60;
            if(start > now) start -= 86400;       // sessão que vira a meia-noite
            break;

         case DAY_SYMBOL_SESSION:
           {
            datetime from = 0, to = 0;
            if(SymbolInfoSessionTrade(_Symbol, (ENUM_DAY_OF_WEEK)dt.day_of_week, 0, from, to))
               start = midnight + (int)from;
            if(start > now) start = midnight;     // ainda não abriu hoje
            break;
           }

         default:
            break;
        }
      return start;
     }

public:
   CDayStats() : m_dirty(true), m_dayStart(0), m_lastRefresh(0) { ZeroMemory(m_d); }

   void Invalidate() { m_dirty = true; }

   datetime DayStart() { return m_dayStart; }

   void Get(DayData &d)
     {
      datetime ds = ComputeDayStart();
      if(ds != m_dayStart)
        {
         m_dayStart = ds;
         m_dirty    = true;
        }
      if(!m_dirty && TimeCurrent() - m_lastRefresh >= DAY_CACHE_MAX_AGE_SEC)
         m_dirty = true;              // rede de segurança
      if(m_dirty)
         Refresh();
      d = m_d;
     }

   string DayModeText()
     {
      switch(DayMode)
        {
         case DAY_CUSTOM_HOUR:    return "hora fixa";
         case DAY_SYMBOL_SESSION: return "sessão";
         default:                 return "meia-noite";
        }
     }
  };

//+------------------------------------------------------------------+
//| CLASSE: motor de sinais (cálculo, cooldown e volatilidade)       |
//+------------------------------------------------------------------+
class CSignalEngine
  {
private:
   int      m_hEmaF, m_hEmaS, m_hAdx;
   int      m_calcBars;
   datetime m_lastSig;       // última vela com sinal APROVADO (estado persistente)
   int      m_lastDir;

   MqlRates m_r[];
   double   m_emaF[], m_emaS[], m_adxM[], m_adxP[], m_adxN[], m_p[], m_rsi[];

   double PriceOf(ENUM_APPLIED_PRICE t, const MqlRates &r)
     {
      switch(t)
        {
         case PRICE_OPEN:     return r.open;
         case PRICE_HIGH:     return r.high;
         case PRICE_LOW:      return r.low;
         case PRICE_MEDIAN:   return (r.high + r.low) / 2.0;
         case PRICE_TYPICAL:  return (r.high + r.low + r.close) / 3.0;
         case PRICE_WEIGHTED: return (r.high + r.low + 2.0 * r.close) / 4.0;
         default:             return r.close;
        }
     }

   double RawVal(const double &p[], int i, bool pos)
     {
      double d = p[i] - p[i - 1];
      return pos ? MathMax(d, 0.0) : MathMax(-d, 0.0);
     }

   double CalcAvg(ENUM_MA_METHOD m, const double &p[], int i, int per, bool pos, double prev)
     {
      double x = RawVal(p, i, pos);
      if((m == MODE_EMA || m == MODE_SMMA) && prev != EMPTY_VALUE)
        {
         if(m == MODE_EMA)
           {
            double a = 2.0 / (per + 1.0);
            return a * x + (1.0 - a) * prev;
           }
         return (prev * (per - 1) + x) / per;
        }
      if(m == MODE_LWMA)
        {
         double s = 0, w = 0;
         for(int j = 0; j < per; j++)
           {
            double wt = per - j;
            s += RawVal(p, i - j, pos) * wt;
            w += wt;
           }
         return s / w;
        }
      double s = 0;
      for(int j = 0; j < per; j++)
         s += RawVal(p, i - j, pos);
      return s / per;
     }

public:
   CSignalEngine() : m_hEmaF(INVALID_HANDLE), m_hEmaS(INVALID_HANDLE), m_hAdx(INVALID_HANDLE),
                     m_calcBars(0), m_lastSig(0), m_lastDir(0) {}

   bool Init(int calcBars)
     {
      m_calcBars = calcBars;
      m_hEmaF = iMA(_Symbol, _Period, EmaFastP, 0, MODE_EMA, PRICE_CLOSE);
      m_hEmaS = iMA(_Symbol, _Period, EmaSlowP, 0, MODE_EMA, PRICE_CLOSE);
      m_hAdx  = iADX(_Symbol, _Period, ADXPeriod);
      return (m_hEmaF != INVALID_HANDLE && m_hEmaS != INVALID_HANDLE &&
              m_hAdx  != INVALID_HANDLE);
     }

   void Release()
     {
      if(m_hEmaF != INVALID_HANDLE) IndicatorRelease(m_hEmaF);
      if(m_hEmaS != INVALID_HANDLE) IndicatorRelease(m_hEmaS);
      if(m_hAdx  != INVALID_HANDLE) IndicatorRelease(m_hAdx);
      m_hEmaF = m_hEmaS = m_hAdx = INVALID_HANDLE;
     }

   void     ResetCooldown()   { m_lastSig = 0; m_lastDir = 0; }
   datetime LastSigTime()     { return m_lastSig; }
   int      LastSigDir()      { return m_lastDir; }

   //--- Velas restantes de cooldown em relação à vela atual (em formação)
   int CooldownRemaining()
     {
      if(m_lastSig == 0) return 0;
      int bs  = Bars(_Symbol, _Period, m_lastSig, TimeCurrent()) - 1;
      int rem = Cooldown + 1 - bs;
      return (rem > 0) ? rem : 0;
     }

   //--- Filtro ADX avançado (aplicado a uma vela fechada).
   //    O ADX mínimo continua sendo checado à parte (ADXMin).
   bool AdxOk(double adx, double adxRef, double diP, double diN)
     {
      if(!UseAdxFilter) return true;
      if(ADXMax > 0 && adx > ADXMax) return false;                       // tendência esgotada
      if(ADXRiseBars > 0 && (adx - adxRef) < ADXRiseMin) return false;  // força não está crescendo
      if(DIMinSpread > 0 && MathAbs(diP - diN) < DIMinSpread) return false; // DIs colados = sem direção
      return true;
     }

   //--- Valores do ADX na última vela fechada (para o painel)
   bool LiveVol(double &adx, double &adxRef, double &diSp, bool &ok)
     {
      int cnt = ADXRiseBars + 1;
      double m[], p[], n[];
      ArraySetAsSeries(m, false); ArraySetAsSeries(p, false); ArraySetAsSeries(n, false);
      if(CopyBuffer(m_hAdx, 0, 1, cnt, m) < cnt) return false;
      if(CopyBuffer(m_hAdx, 1, 1, 1, p) < 1) return false;
      if(CopyBuffer(m_hAdx, 2, 1, 1, n) < 1) return false;
      adx    = m[cnt - 1];
      adxRef = m[0];
      diSp   = MathAbs(p[0] - n[0]);
      ok     = (adx >= ADXMin) && AdxOk(adx, adxRef, p[0], n[0]);
      return true;
     }

   //--- Etapa 1: calcula sinais BRUTOS das últimas evalBars velas fechadas.
   //    NÃO altera nenhum estado (cooldown, etc.).
   bool Scan(int evalBars, SigBar &out[])
     {
      ArrayResize(out, 0);
      ArraySetAsSeries(m_r, false);
      int n = CopyRates(_Symbol, _Period, 0, m_calcBars, m_r);

      int minIdx = MathMax(MathMax(period, EmaSlowP + SlopeBars),
                           MathMax(MathMax(ADXPeriod * 3, ADXRiseBars + 1), 50)) + 3;
      if(n < minIdx + 3) return false;

      if(BarsCalculated(m_hEmaF) < n || BarsCalculated(m_hEmaS) < n ||
         BarsCalculated(m_hAdx)  < n)
         return false;

      ArraySetAsSeries(m_emaF, false); ArraySetAsSeries(m_emaS, false);
      ArraySetAsSeries(m_adxM, false); ArraySetAsSeries(m_adxP, false);
      ArraySetAsSeries(m_adxN, false);
      if(CopyBuffer(m_hEmaF, 0, 0, n, m_emaF) < n) return false;
      if(CopyBuffer(m_hEmaS, 0, 0, n, m_emaS) < n) return false;
      if(CopyBuffer(m_hAdx,  0, 0, n, m_adxM) < n) return false;
      if(CopyBuffer(m_hAdx,  1, 0, n, m_adxP) < n) return false;
      if(CopyBuffer(m_hAdx,  2, 0, n, m_adxN) < n) return false;

      ArrayResize(m_p, n);
      ArrayResize(m_rsi, n);
      for(int k = 0; k < n; k++)
        {
         m_p[k]   = PriceOf(source1, m_r[k]);
         m_rsi[k] = 50.0;
        }
      double prevUp = EMPTY_VALUE, prevDn = EMPTY_VALUE;
      for(int j = period; j <= n - 2; j++)
        {
         double up = CalcAvg(fn, m_p, j, period, true,  prevUp);
         double dn = CalcAvg(fn, m_p, j, period, false, prevDn);
         prevUp = up;
         prevDn = dn;
         m_rsi[j] = (dn == 0.0) ? 100.0 : 100.0 - 100.0 / (1.0 + up / dn);
        }

      int startI = MathMax(minIdx, n - 1 - evalBars);
      int cnt    = n - 1 - startI;
      if(cnt < 1) return false;
      ArrayResize(out, cnt);

      for(int i = startI; i <= n - 2; i++)
        {
         double sumTp = 0;
         for(int j = 0; j < PERIOD_CCI; j++)
            sumTp += (m_r[i - j].high + m_r[i - j].low + m_r[i - j].close) / 3.0;
         double smaTp = sumTp / PERIOD_CCI, sumDev = 0;
         for(int j = 0; j < PERIOD_CCI; j++)
            sumDev += MathAbs((m_r[i - j].high + m_r[i - j].low + m_r[i - j].close) / 3.0 - smaTp);
         double denom = (sumDev / PERIOD_CCI) * 0.015;
         double tp    = (m_r[i].high + m_r[i].low + m_r[i].close) / 3.0;
         double cci   = (denom != 0.0) ? (tp - smaTp) / denom : 0.0;

         double rsi   = m_rsi[i];
         double range = m_r[i].high - m_r[i].low;
         double body  = MathAbs(m_r[i].close - m_r[i].open);
         bool bodyOk  = (range > 0 && body / range * 100.0 >= BodyMinPct);
         bool green   = (m_r[i].close >= m_r[i].open);
         bool red     = (m_r[i].close <  m_r[i].open);

         bool upTrend = (m_emaF[i] > m_emaS[i]) && (m_emaS[i] > m_emaS[i - SlopeBars]) && (m_r[i].close > m_emaF[i]);
         bool dnTrend = (m_emaF[i] < m_emaS[i]) && (m_emaS[i] < m_emaS[i - SlopeBars]) && (m_r[i].close < m_emaF[i]);
         bool adxOk   = (m_adxM[i] >= ADXMin);
         bool volOk   = AdxOk(m_adxM[i], m_adxM[i - ADXRiseBars], m_adxP[i], m_adxN[i]);

         bool buyRaw  = green && bodyOk && upTrend && adxOk && volOk && (m_adxP[i] > m_adxN[i]) &&
                        (rsi >= RSIBuyMin && rsi <= RSIBuyMax) && (cci > 0 && cci <= CCIMax);
         bool sellRaw = red && bodyOk && dnTrend && adxOk && volOk && (m_adxN[i] > m_adxP[i]) &&
                        (rsi <= RSISellMax && rsi >= RSISellMin) && (cci < 0 && cci >= -CCIMax);

         int k = i - startI;
         out[k].time  = m_r[i].time;
         out[k].open  = m_r[i].open;
         out[k].high  = m_r[i].high;
         out[k].low   = m_r[i].low;
         out[k].close = m_r[i].close;
         out[k].adx    = m_adxM[i];
         out[k].adxRef = m_adxM[i - ADXRiseBars];
         out[k].diSp   = MathAbs(m_adxP[i] - m_adxN[i]);
         out[k].volOk = volOk;
         out[k].raw   = buyRaw ? 1 : (sellRaw ? -1 : 0);
         out[k].dir   = out[k].raw;
        }
      return true;
     }

   //--- Etapa 2: aplica o cooldown em ordem cronológica e CONFIRMA o estado.
   //    Chamar exatamente uma vez para cada vela fechada.
   void ApplyCooldown(SigBar &out[])
     {
      for(int k = 0; k < ArraySize(out); k++)
        {
         out[k].dir = 0;
         if(out[k].raw == 0) continue;

         bool blocked = false;
         if(m_lastSig != 0)
           {
            int bs = Bars(_Symbol, _Period, m_lastSig, out[k].time) - 1;   // velas entre os sinais (por índice, imune a gaps)
            if(bs >= 0 && bs <= Cooldown) blocked = true;
           }
         if(blocked) continue;

         out[k].dir = out[k].raw;
         m_lastSig  = out[k].time;
         m_lastDir  = out[k].raw;
        }
     }
  };

//+------------------------------------------------------------------+
//| CLASSE: desenho dos sinais no gráfico                            |
//+------------------------------------------------------------------+
class CSignalDrawer
  {
private:
   void PutArrow(string name, datetime t, double price, int code, color clr, int width, ENUM_ARROW_ANCHOR anc)
     {
      if(ObjectFind(0, name) < 0)
         ObjectCreate(0, name, OBJ_ARROW, 0, t, price);
      ObjectSetInteger(0, name, OBJPROP_TIME, t);
      ObjectSetDouble(0, name, OBJPROP_PRICE, price);
      ObjectSetInteger(0, name, OBJPROP_ARROWCODE, code);
      ObjectSetInteger(0, name, OBJPROP_COLOR, clr);
      ObjectSetInteger(0, name, OBJPROP_WIDTH, width);
      ObjectSetInteger(0, name, OBJPROP_ANCHOR, anc);
      ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, name, OBJPROP_HIDDEN, true);
     }

   void PutText(string name, datetime t, double price, string txt, color clr, ENUM_ANCHOR_POINT anc)
     {
      if(ObjectFind(0, name) < 0)
         ObjectCreate(0, name, OBJ_TEXT, 0, t, price);
      ObjectSetInteger(0, name, OBJPROP_TIME, t);
      ObjectSetDouble(0, name, OBJPROP_PRICE, price);
      ObjectSetString(0, name, OBJPROP_TEXT, txt);
      ObjectSetInteger(0, name, OBJPROP_COLOR, clr);
      ObjectSetInteger(0, name, OBJPROP_FONTSIZE, 8);
      ObjectSetInteger(0, name, OBJPROP_ANCHOR, anc);
      ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, name, OBJPROP_HIDDEN, true);
     }

public:
   void Clear() { ObjectsDeleteAll(0, PREFIX); }

   void Draw(const SigBar &s)
     {
      string tk = IntegerToString((long)s.time);
      string names[] = {"N", "BX", "BA", "BS", "BT", "SX", "SA", "SS", "ST"};
      for(int k = 0; k < ArraySize(names); k++)
         ObjectDelete(0, PREFIX + names[k] + tk);

      double range  = s.high - s.low;
      double off    = MathMax(range, ARROW_MIN_RANGE_TICKS * _Point) * ARROW_OFFSET_FACTOR;
      bool   hacker = (hacker_sel == HACKER_ON);

      if(s.dir > 0)
        {
         double y = s.low - off;
         if(hacker)
           {
            PutArrow(PREFIX + "BX" + tk, s.time, y, 251, color_cyan, 3, ANCHOR_TOP);
            PutArrow(PREFIX + "BA" + tk, s.time, y, 108, color_buy,  3, ANCHOR_TOP);
           }
         PutArrow(PREFIX + "BS" + tk, s.time, y, 233, color_buy, 3, ANCHOR_TOP);
         PutText (PREFIX + "BT" + tk, s.time, s.low - off * 2.0, " COMPRA", color_buy, ANCHOR_UPPER);
        }
      else if(s.dir < 0)
        {
         double y = s.high + off;
         if(hacker)
           {
            PutArrow(PREFIX + "SX" + tk, s.time, y, 251, color_cyan, 3, ANCHOR_BOTTOM);
            PutArrow(PREFIX + "SA" + tk, s.time, y, 108, color_sell, 3, ANCHOR_BOTTOM);
           }
         PutArrow(PREFIX + "SS" + tk, s.time, y, 234, color_sell, 3, ANCHOR_BOTTOM);
         PutText (PREFIX + "ST" + tk, s.time, s.high + off * 2.0, " VENDA", color_sell, ANCHOR_LOWER);
        }
      else if(ShowNeutral)
         PutArrow(PREFIX + "N" + tk, s.time, s.high + off, 159, color_yellow, 1, ANCHOR_BOTTOM);
     }
  };

//+------------------------------------------------------------------+
//| CLASSE: execução e gestão de posição                             |
//+------------------------------------------------------------------+
class CTradeEngine
  {
private:
   CTrade m_trade;

   double CalcLot(double slDistance)
     {
      double minLot  = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
      double maxLot  = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
      double stepLot = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
      double lot     = FixedLot;

      if(UseRiskPercent)
        {
         double tickSize = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
         double tickVal  = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE_LOSS);
         if(tickVal <= 0) tickVal = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE);
         if(tickSize <= 0 || tickVal <= 0 || slDistance <= 0) return 0;

         double riskMoney  = AccountInfoDouble(ACCOUNT_BALANCE) * RiskPercent / 100.0;
         double moneyByLot = slDistance / tickSize * tickVal;
         lot = riskMoney / moneyByLot;
        }

      lot = MathFloor(lot / stepLot) * stepLot;
      if(lot < minLot)
        {
         PrintFormat("Contratos calculados (%.2f) abaixo do mínimo (%.2f). Trade ignorado.", lot, minLot);
         return 0;
        }
      lot = MathMin(lot, maxLot);
      int digits = (int)MathMax(0, MathRound(-MathLog10(stepLot)));
      return NormalizeDouble(lot, digits);
     }

public:
   void Init()
     {
      m_trade.SetExpertMagicNumber(MagicNumber);
      m_trade.SetDeviationInPoints(DeviationPts);
      m_trade.SetTypeFillingBySymbol(_Symbol);
      m_trade.SetAsyncMode(false);
     }

   bool HasPosition()
     {
      for(int i = PositionsTotal() - 1; i >= 0; i--)
        {
         ulong tk = PositionGetTicket(i);
         if(tk == 0) continue;
         if(PositionGetString(POSITION_SYMBOL) == _Symbol &&
            PositionGetInteger(POSITION_MAGIC) == MagicNumber)
            return true;
        }
      return false;
     }

   double FloatingPL()
     {
      double pl = 0;
      for(int i = PositionsTotal() - 1; i >= 0; i--)
        {
         ulong tk = PositionGetTicket(i);
         if(tk == 0) continue;
         if(PositionGetString(POSITION_SYMBOL) == _Symbol &&
            PositionGetInteger(POSITION_MAGIC) == MagicNumber)
            pl += PosPLSel();
        }
      return pl;
     }

   void GetPosition(PosInfo &p)
     {
      ZeroMemory(p);
      for(int i = PositionsTotal() - 1; i >= 0; i--)
        {
         ulong tk = PositionGetTicket(i);
         if(tk == 0) continue;
         if(PositionGetString(POSITION_SYMBOL) != _Symbol ||
            PositionGetInteger(POSITION_MAGIC) != MagicNumber) continue;
         p.has    = true;
         p.type   = PositionGetInteger(POSITION_TYPE);
         p.vol    = PositionGetDouble(POSITION_VOLUME);
         p.open   = PositionGetDouble(POSITION_PRICE_OPEN);
         p.cur    = PositionGetDouble(POSITION_PRICE_CURRENT);
         p.sl     = g_srv ? PositionGetDouble(POSITION_SL) : g_vSL;
         p.tp     = g_srv ? PositionGetDouble(POSITION_TP) : g_vTP;
         p.profit = PosPLSel();
         return;
        }
     }

   void CloseAll()
     {
      for(int i = PositionsTotal() - 1; i >= 0; i--)
        {
         ulong tk = PositionGetTicket(i);
         if(tk == 0) continue;
         if(PositionGetString(POSITION_SYMBOL) == _Symbol &&
            PositionGetInteger(POSITION_MAGIC) == MagicNumber)
            m_trade.PositionClose(tk);
        }
     }

   void Open(const SigBar &s)
     {
      int dir = s.dir;
      double tickSize = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
      double stopsLvl = SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL) * _Point;
      double minDist  = MathMax(stopsLvl, tickSize);

      double ask   = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
      double bid   = SymbolInfoDouble(_Symbol, SYMBOL_BID);
      double price = (dir > 0) ? ask : bid;

      double sl, tp;
      if(dir > 0)
        {
         sl = RoundToTick(s.low - StopOffsetPts, -1);
         if(price - sl < minDist) sl = RoundToTick(price - minDist, -1);
         tp = RoundToTick(price + TP_Points, 0);
        }
      else
        {
         sl = RoundToTick(s.high + StopOffsetPts, 1);
         if(sl - price < minDist) sl = RoundToTick(price + minDist, 1);
         tp = RoundToTick(price - TP_Points, 0);
        }

      double slDist = MathAbs(price - sl);
      if(MaxStopPts > 0 && slDist > MaxStopPts)
        {
         PrintFormat("Sinal ignorado: stop de %.0f pts maior que o máximo (%.0f).", slDist, MaxStopPts);
         return;
        }

      double lot = CalcLot(slDist);
      if(lot <= 0) return;

      double margin = 0;
      ENUM_ORDER_TYPE ot = (dir > 0) ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
      if(OrderCalcMargin(ot, _Symbol, lot, price, margin) &&
         margin > AccountInfoDouble(ACCOUNT_MARGIN_FREE))
        {
         Print("Margem livre insuficiente. Trade ignorado.");
         return;
        }

      bool ok = (dir > 0) ? m_trade.Buy(lot, _Symbol, 0, g_srv ? sl : 0, g_srv ? tp : 0, TradeComment)
                          : m_trade.Sell(lot, _Symbol, 0, g_srv ? sl : 0, g_srv ? tp : 0, TradeComment);
      if(ok && !g_srv) { VSet(sl, tp); PrintFormat("Stop/alvo VIRTUAIS: SL %.0f | TP %.0f", sl, tp); }
      if(!ok && !g_srv)
         PrintFormat("Falha ao enviar ordem: %d - %s", m_trade.ResultRetcode(), m_trade.ResultRetcodeDescription());

      if(!ok && g_srv)
        {
         PrintFormat("Ordem com SL/TP falhou (%d - %s). Tentando sem SL/TP...",
                     m_trade.ResultRetcode(), m_trade.ResultRetcodeDescription());
         ok = (dir > 0) ? m_trade.Buy(lot, _Symbol, 0, 0, 0, TradeComment)
                        : m_trade.Sell(lot, _Symbol, 0, 0, 0, TradeComment);
         if(ok)
           {
            Sleep(PROTECT_DELAY_MS);
            for(int i = PositionsTotal() - 1; i >= 0; i--)
              {
               ulong tk = PositionGetTicket(i);
               if(tk == 0) continue;
               if(PositionGetString(POSITION_SYMBOL) == _Symbol &&
                  PositionGetInteger(POSITION_MAGIC) == MagicNumber)
                 {
                  if(!m_trade.PositionModify(tk, sl, tp))
                    {
                     Print("Não foi possível definir SL/TP. Fechando posição por segurança.");
                     m_trade.PositionClose(tk);
                    }
                  break;
                 }
              }
           }
         else
            PrintFormat("Falha ao enviar ordem: %d - %s", m_trade.ResultRetcode(), m_trade.ResultRetcodeDescription());
        }
     }

   //--- Saída virtual (g_srv = false), checada a cada tick
   void VExit()
     {
      if(g_srv) return;
      double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID), ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
      for(int i = PositionsTotal() - 1; i >= 0; i--)
        {
         ulong tk = PositionGetTicket(i);
         if(tk == 0) continue;
         if(PositionGetString(POSITION_SYMBOL) != _Symbol || PositionGetInteger(POSITION_MAGIC) != MagicNumber) continue;
         bool buy = (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY);
         if(g_vTP <= 0)   // reinício sem nível salvo: recompõe o alvo pelo preço de entrada
            g_vTP = RoundToTick(PositionGetDouble(POSITION_PRICE_OPEN) + (buy ? TP_Points : -TP_Points), 0);
         bool hitTP = buy ? (bid >= g_vTP) : (ask <= g_vTP);
         bool hitSL = (g_vSL > 0) && (buy ? (bid <= g_vSL) : (ask >= g_vSL));
         if(hitTP || hitSL)
           {
            PrintFormat("Saída virtual por %s | SL %.0f TP %.0f | bid %.0f ask %.0f", hitTP ? "ALVO" : "STOP", g_vSL, g_vTP, bid, ask);
            if(!m_trade.PositionClose(tk))
               PrintFormat("Falha ao fechar posição %I64u: %d - %s", tk, m_trade.ResultRetcode(), m_trade.ResultRetcodeDescription());
           }
        }
     }

   void Manage()
     {
      if(!UseTrailing) return;

      double stopsLvl = SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL) * _Point;
      double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
      double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);

      for(int i = PositionsTotal() - 1; i >= 0; i--)
        {
         ulong tk = PositionGetTicket(i);
         if(tk == 0) continue;
         if(PositionGetString(POSITION_SYMBOL) != _Symbol ||
            PositionGetInteger(POSITION_MAGIC) != MagicNumber) continue;

         long   type  = PositionGetInteger(POSITION_TYPE);
         double open  = PositionGetDouble(POSITION_PRICE_OPEN);
         double curSL = g_srv ? PositionGetDouble(POSITION_SL) : g_vSL;
         double curTP = PositionGetDouble(POSITION_TP);

         if(type == POSITION_TYPE_BUY)
           {
            if(bid - open < TrailStartPts) continue;
            double newSL = RoundToTick(bid - TrailDistPts, -1);
            if((curSL == 0 || newSL >= curSL + TrailStepPts) && (bid - newSL) >= stopsLvl)
               { if(g_srv) m_trade.PositionModify(tk, newSL, curTP); else { g_vSL = newSL; VSave(); } }
           }
         else if(type == POSITION_TYPE_SELL)
           {
            if(open - ask < TrailStartPts) continue;
            double newSL = RoundToTick(ask + TrailDistPts, 1);
            if((curSL == 0 || newSL <= curSL - TrailStepPts) && (newSL - ask) >= stopsLvl)
               { if(g_srv) m_trade.PositionModify(tk, newSL, curTP); else { g_vSL = newSL; VSave(); } }
           }
        }
     }
  };

//+------------------------------------------------------------------+
//| CLASSE: painel                                                   |
//+------------------------------------------------------------------+
class CPanel
  {
private:
   bool m_on;
   bool m_min;
   int  m_x, m_y;

   void Rect(string n, int x, int y, int w, int h, color bg, color bd)
     {
      n = PNL + n;
      if(ObjectFind(0, n) < 0)
         ObjectCreate(0, n, OBJ_RECTANGLE_LABEL, 0, 0, 0);
      ObjectSetInteger(0, n, OBJPROP_CORNER, CORNER_LEFT_UPPER);
      ObjectSetInteger(0, n, OBJPROP_XDISTANCE, x);
      ObjectSetInteger(0, n, OBJPROP_YDISTANCE, y);
      ObjectSetInteger(0, n, OBJPROP_XSIZE, w);
      ObjectSetInteger(0, n, OBJPROP_YSIZE, h);
      ObjectSetInteger(0, n, OBJPROP_BGCOLOR, bg);
      ObjectSetInteger(0, n, OBJPROP_BORDER_TYPE, BORDER_FLAT);
      ObjectSetInteger(0, n, OBJPROP_COLOR, bd);
      ObjectSetInteger(0, n, OBJPROP_BACK, false);
      ObjectSetInteger(0, n, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, n, OBJPROP_HIDDEN, true);
     }

   void Lbl(string n, int x, int y, string txt, color clr, int sz, string font, ENUM_ANCHOR_POINT anc)
     {
      n = PNL + n;
      if(ObjectFind(0, n) < 0)
         ObjectCreate(0, n, OBJ_LABEL, 0, 0, 0);
      ObjectSetInteger(0, n, OBJPROP_CORNER, CORNER_LEFT_UPPER);
      ObjectSetInteger(0, n, OBJPROP_ANCHOR, anc);
      ObjectSetInteger(0, n, OBJPROP_XDISTANCE, x);
      ObjectSetInteger(0, n, OBJPROP_YDISTANCE, y);
      ObjectSetString(0, n, OBJPROP_TEXT, txt);
      ObjectSetString(0, n, OBJPROP_FONT, font);
      ObjectSetInteger(0, n, OBJPROP_FONTSIZE, sz);
      ObjectSetInteger(0, n, OBJPROP_COLOR, clr);
      ObjectSetInteger(0, n, OBJPROP_BACK, false);
      ObjectSetInteger(0, n, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, n, OBJPROP_HIDDEN, true);
     }

   void Btn(string n, int x, int y, int w, int h, string txt, color bg, color fg, color bd)
     {
      n = PNL + n;
      if(ObjectFind(0, n) < 0)
         ObjectCreate(0, n, OBJ_BUTTON, 0, 0, 0);
      ObjectSetInteger(0, n, OBJPROP_CORNER, CORNER_LEFT_UPPER);
      ObjectSetInteger(0, n, OBJPROP_XDISTANCE, x);
      ObjectSetInteger(0, n, OBJPROP_YDISTANCE, y);
      ObjectSetInteger(0, n, OBJPROP_XSIZE, w);
      ObjectSetInteger(0, n, OBJPROP_YSIZE, h);
      ObjectSetString(0, n, OBJPROP_TEXT, txt);
      ObjectSetString(0, n, OBJPROP_FONT, FONT_B);
      ObjectSetInteger(0, n, OBJPROP_FONTSIZE, 8);
      ObjectSetInteger(0, n, OBJPROP_BGCOLOR, bg);
      ObjectSetInteger(0, n, OBJPROP_COLOR, fg);
      ObjectSetInteger(0, n, OBJPROP_BORDER_COLOR, bd);
      ObjectSetInteger(0, n, OBJPROP_STATE, false);
      ObjectSetInteger(0, n, OBJPROP_BACK, false);
      ObjectSetInteger(0, n, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, n, OBJPROP_HIDDEN, true);
     }

   void SetVal(string key, string txt, color clr)
     {
      string n = PNL + "v_" + key;
      ObjectSetString(0, n, OBJPROP_TEXT, txt);
      ObjectSetInteger(0, n, OBJPROP_COLOR, clr);
     }

   void StyleBtn(string n, string txt, color bg, color fg)
     {
      string nm = PNL + n;
      ObjectSetString(0, nm, OBJPROP_TEXT, txt);
      ObjectSetInteger(0, nm, OBJPROP_BGCOLOR, bg);
      ObjectSetInteger(0, nm, OBJPROP_COLOR, fg);
      ObjectSetInteger(0, nm, OBJPROP_BORDER_COLOR, fg);
      ObjectSetInteger(0, nm, OBJPROP_STATE, false);
     }

   void Section(int idx, string title, int &y)
     {
      y += 6;
      Lbl("sec" + IntegerToString(idx), m_x + 14, y, title, C_ACCENT, 8, FONT_B, ANCHOR_LEFT_UPPER);
      Rect("sep" + IntegerToString(idx), m_x + 14, y + 17, PW - 28, 1, C_SEP, C_SEP);
      y += 22;
     }

   void Row(string key, string label, int &y)
     {
      Lbl("k_" + key, m_x + 14, y, label, C_MUTED, 8, FONT_N, ANCHOR_LEFT_UPPER);
      Lbl("v_" + key, m_x + PW - 14, y - 1, "-", C_TEXT, 9, FONT_B, ANCHOR_RIGHT_UPPER);
      y += ROWH;
     }

public:
   CPanel() : m_on(false), m_min(false), m_x(10), m_y(25) {}

   void Init(bool on, int x, int y) { m_on = on; m_x = x; m_y = y; }
   bool IsOn()        { return m_on; }
   bool IsMinimized() { return m_min; }
   void Destroy()     { ObjectsDeleteAll(0, PNL); }

   void Build()
     {
      ObjectsDeleteAll(0, PNL);
      int x = m_x, y = m_y;

      // Fundo (altura ajustada no final, conforme as linhas criadas)
      Rect("bg",  x, y, PW, 68, C_BG, C_BORDER);
      Rect("hdr", x + 1, y + 1, PW - 2, 36, C_HDR, C_HDR);
      Rect("acc", x + 1, y + 37, PW - 2, 2, C_ACCENT, C_ACCENT);

      Lbl("title", x + 14, y + 9, "ASTRAHVH", C_TEXT, 11, FONT_B, ANCHOR_LEFT_UPPER);
      string tf = StringSubstr(EnumToString(_Period), 7);
      Lbl("subtitle", x + 100, y + 12, "EA  |  " + _Symbol + "  |  " + tf, C_MUTED, 8, FONT_N, ANCHOR_LEFT_UPPER);
      Btn("btnMin", x + PW - 32, y + 8, 22, 22, m_min ? "+" : "-", C_HDR, C_TEXT, C_BORDER);

      Rect("stbg", x + 1, y + 39, PW - 2, 30, C_STBG, C_STBG);
      Lbl("status", x + 14, y + 46, "CARREGANDO...", C_GRAY, 10, FONT_B, ANCHOR_LEFT_UPPER);
      Lbl("ver", x + PW - 14, y + 49, EA_VERSION, C_MUTED, 8, FONT_N, ANCHOR_RIGHT_UPPER);

      if(m_min)
         return;

      int cy = y + 39 + 30;

      Section(1, "MERCADO", cy);
      Row("price",  "Preço / Spread", cy);
      Row("clock",  "Hora servidor / Vela fecha em", cy);
      Row("vol",    "ADX (var.) / Spread DI", cy);

      Section(2, "SINAL", cy);
      Row("lastsig", "Último sinal", cy);
      Row("cool",    "Cooldown", cy);

      Section(3, "POSIÇÃO", cy);
      Row("pstate", "Estado", cy);
      Row("pentry", "Entrada / Atual", cy);
      Row("pslt",   "Stop / Alvo", cy);
      Row("ppl",    "Resultado em aberto", cy);

      Section(4, "HOJE", cy);
      Row("dstart",  "Início do dia de pregão", cy);
      Row("dtrades", "Operações (ganhos / perdas)", cy);
      Row("dwin",    "Taxa de acerto", cy);
      Row("dnet",    "Resultado do dia", cy);
      Row("dpf",     "Fator de lucro", cy);

      Section(5, "CONFIGURAÇÃO", cy);
      Row("cfg1", "Alvo / Trailing (dist. / passo)", cy);
      Row("cfg2", "Stop", cy);
      Row("cfg3", "ADX mín. / máx. / subindo", cy);

      cy += 8;
      int bw = (PW - 28 - 8) / 2;
      Btn("btnPause", x + 14,          cy,      bw, 26, "PAUSAR",         C_STBG, C_AMBER, C_AMBER);
      Btn("btnClose", x + 14 + bw + 8, cy,      bw, 26, "FECHAR POSIÇÃO", C_STBG, C_RED,   C_RED);
      Btn("btnBuy",   x + 14,          cy + 32, bw, 26, "COMPRAS: ON",    C_STBG, C_GREEN, C_GREEN);
      Btn("btnSell",  x + 14 + bw + 8, cy + 32, bw, 26, "VENDAS: ON",     C_STBG, C_GREEN, C_GREEN);

      Lbl("foot", x + PW / 2, cy + 64, "Magic " + IntegerToString((int)MagicNumber) + "  |  astrahvh", C_MUTED, 7, FONT_N, ANCHOR_UPPER);

      // Altura real calculada a partir das linhas criadas
      ObjectSetInteger(0, PNL + "bg", OBJPROP_YSIZE, (cy + 64 + 16) - y);
     }

   void Update(const PanelData &pd)
     {
      if(!m_on) return;

      ObjectSetString(0, PNL + "status", OBJPROP_TEXT, "●  " + StateText(pd.state));
      ObjectSetInteger(0, PNL + "status", OBJPROP_COLOR, StateColor(pd.state));

      if(m_min)
        {
         ChartRedraw();
         return;
        }

      //--- Mercado
      SetVal("price", DoubleToString(pd.bid, _Digits) + "  /  " + DoubleToString(pd.spread, 0) + " pts", C_TEXT);
      SetVal("clock", TimeToString(TimeCurrent(), TIME_SECONDS) + "  /  " +
                      StringFormat("%02d:%02d", pd.barSecLeft / 60, pd.barSecLeft % 60), C_TEXT);
      if(pd.volValid)
         SetVal("vol", DoubleToString(pd.adx, 1) + " (" + (pd.adx >= pd.adxRef ? "+" : "") +
                       DoubleToString(pd.adx - pd.adxRef, 1) + ")  /  " + DoubleToString(pd.diSp, 1),
                pd.volOk ? C_GREEN : C_AMBER);
      else
         SetVal("vol", "n/d", C_GRAY);

      //--- Sinal
      if(pd.lastSigDir > 0)
         SetVal("lastsig", "COMPRA  " + TimeToString(pd.lastSig, TIME_MINUTES), C_GREEN);
      else if(pd.lastSigDir < 0)
         SetVal("lastsig", "VENDA  " + TimeToString(pd.lastSig, TIME_MINUTES), C_RED);
      else
         SetVal("lastsig", "Nenhum", C_GRAY);

      if(pd.coolRemaining > 0)
         SetVal("cool", IntegerToString(pd.coolRemaining) + " vela(s) restantes", C_AMBER);
      else
         SetVal("cool", "Liberado", C_GREEN);

      //--- Posição
      if(pd.pos.has)
        {
         bool   isBuy = (pd.pos.type == POSITION_TYPE_BUY);
         double pts   = isBuy ? (pd.pos.cur - pd.pos.open) : (pd.pos.open - pd.pos.cur);
         color  pc    = isBuy ? C_GREEN : C_RED;

         SetVal("pstate", (isBuy ? "COMPRADO  " : "VENDIDO  ") + DoubleToString(pd.pos.vol, 0) + " ct", pc);
         SetVal("pentry", DoubleToString(pd.pos.open, _Digits) + "  /  " + DoubleToString(pd.pos.cur, _Digits), C_TEXT);
         SetVal("pslt",   (pd.pos.sl > 0 ? DoubleToString(pd.pos.sl, _Digits) : "-") + "  /  " +
                          (pd.pos.tp > 0 ? DoubleToString(pd.pos.tp, _Digits) : "-"), C_TEXT);
         SetVal("ppl", Money(pd.pos.profit) + "  (" + (pts >= 0 ? "+" : "") + DoubleToString(pts, 0) + " pts)",
                pd.pos.profit > 0 ? C_GREEN : (pd.pos.profit < 0 ? C_RED : C_TEXT));
        }
      else
        {
         SetVal("pstate", "Sem posição", C_GRAY);
         SetVal("pentry", "-", C_GRAY);
         SetVal("pslt",   "-", C_GRAY);
         SetVal("ppl",    "-", C_GRAY);
        }

      //--- Hoje
      string dm = (DayMode == DAY_CUSTOM_HOUR) ? "hora fixa" : (DayMode == DAY_SYMBOL_SESSION ? "sessão" : "meia-noite");
      SetVal("dstart", TimeToString(pd.dayStart, TIME_DATE | TIME_MINUTES) + "  (" + dm + ")", C_TEXT);

      int closed = pd.day.wins + pd.day.losses;
      SetVal("dtrades", IntegerToString(pd.day.entries) + "  (" + IntegerToString(pd.day.wins) + " G / " +
                        IntegerToString(pd.day.losses) + " P)", C_TEXT);
      if(closed > 0)
        {
         double wr = 100.0 * pd.day.wins / closed;
         SetVal("dwin", DoubleToString(wr, 1) + " %", wr >= 50 ? C_GREEN : C_AMBER);
        }
      else
         SetVal("dwin", "n/d", C_GRAY);

      double net = pd.day.net + pd.floating;
      SetVal("dnet", Money(net), net > 0 ? C_GREEN : (net < 0 ? C_RED : C_TEXT));

      if(pd.day.gl > 0)       SetVal("dpf", DoubleToString(pd.day.gw / pd.day.gl, 2), pd.day.gw / pd.day.gl >= 1.0 ? C_GREEN : C_RED);
      else if(pd.day.gw > 0)  SetVal("dpf", "sem perdas", C_GREEN);
      else                    SetVal("dpf", "n/d", C_GRAY);

      //--- Configuração
      SetVal("cfg1", DoubleToString(TP_Points, 0) + " pts  /  " +
                     (UseTrailing ? DoubleToString(TrailDistPts, 0) + " / " + DoubleToString(TrailStepPts, 0) : "OFF"), C_TEXT);
      SetVal("cfg2", "Mín./Máx. do candle" + (StopOffsetPts > 0 ? " +" + DoubleToString(StopOffsetPts, 0) : ""), C_TEXT);
      SetVal("cfg3", DoubleToString(ADXMin, 0) + " / " + (UseAdxFilter && ADXMax > 0 ? DoubleToString(ADXMax, 0) : "-") +
                     " / " + (UseAdxFilter && ADXRiseBars > 0 ? IntegerToString(ADXRiseBars) + "v" : "OFF"), C_TEXT);

      //--- Botões
      if(pd.paused) StyleBtn("btnPause", "RETOMAR", C'8,52,40', C_GREEN);
      else          StyleBtn("btnPause", "PAUSAR",  C'58,44,0', C_AMBER);
      StyleBtn("btnClose", "FECHAR POSIÇÃO", pd.pos.has ? C'62,20,28' : C_STBG, pd.pos.has ? C_RED : C_GRAY);
      if(pd.allowBuy)  StyleBtn("btnBuy",  "COMPRAS: ON",  C'8,52,40', C_GREEN);
      else             StyleBtn("btnBuy",  "COMPRAS: OFF", C_STBG,     C_GRAY);
      if(pd.allowSell) StyleBtn("btnSell", "VENDAS: ON",   C'8,52,40', C_GREEN);
      else             StyleBtn("btnSell", "VENDAS: OFF",  C_STBG,     C_GRAY);

      ChartRedraw();
     }

   //--- Interpreta o clique. Minimizar é tratado aqui; o resto volta para o EA.
   ENUM_PANEL_ACTION OnClick(const string &sparam)
     {
      if(StringFind(sparam, PNL) != 0) return PA_NONE;

      ENUM_PANEL_ACTION a = PA_NONE;
      if(sparam == PNL + "btnMin")        { m_min = !m_min; Build(); a = PA_MINIMIZE; }
      else if(sparam == PNL + "btnPause")   a = PA_PAUSE;
      else if(sparam == PNL + "btnBuy")     a = PA_BUY;
      else if(sparam == PNL + "btnSell")    a = PA_SELL;
      else if(sparam == PNL + "btnClose")   a = PA_CLOSE;

      ObjectSetInteger(0, sparam, OBJPROP_STATE, false);
      return a;
     }
  };

//+------------------------------------------------------------------+
//| INSTÂNCIAS E ESTADO GLOBAL DO EA                                 |
//+------------------------------------------------------------------+
CSignalEngine g_sig;
CTradeEngine  g_trd;
CDayStats     g_day;
CPanel        g_panel;
CSignalDrawer g_drawer;

datetime g_lastBarTime = 0;
bool     g_historyDone = false;
bool     g_paused      = false;
bool     g_allowBuy    = true;
bool     g_allowSell   = true;
bool     g_drawOn      = false;
bool     g_panelOn     = false;
bool     g_tester      = false;

//+------------------------------------------------------------------+
//| REGRAS DE NEGÓCIO                                                |
//+------------------------------------------------------------------+
bool LimitsHit(const DayData &d, double floating)
  {
   double total = d.net + floating;
   if(MaxTradesDay > 0 && d.entries >= MaxTradesDay) return true;
   if(MaxDailyLoss > 0 && total <= -MaxDailyLoss)    return true;
   if(MaxDailyGain > 0 && total >=  MaxDailyGain)    return true;
   return false;
  }
//+------------------------------------------------------------------+
//| Máquina de estados ÚNICA: usada pelo painel e pelo OnTick        |
//+------------------------------------------------------------------+
ENUM_EA_STATE ComputeState(const DayData &d, double floating)
  {
   if(!g_historyDone)                                                       return ST_LOADING;
   if(g_paused)                                                             return ST_PAUSED;
   if(IsAfterClose())                                                       return ST_EOD;
   if(!g_tester && !TerminalInfoInteger(TERMINAL_CONNECTED))                return ST_DISCONNECTED;
   if(!TerminalInfoInteger(TERMINAL_TRADE_ALLOWED) || !MQLInfoInteger(MQL_TRADE_ALLOWED))
                                                                            return ST_NO_TRADE;
   if(LimitsHit(d, floating))                                               return ST_LIMIT;
   if(!TimeOk())                                                            return ST_OUT_OF_HOURS;
   double spread = SymbolInfoDouble(_Symbol, SYMBOL_ASK) - SymbolInfoDouble(_Symbol, SYMBOL_BID);
   if(MaxSpreadPts > 0 && spread > MaxSpreadPts)                            return ST_SPREAD;
   return ST_READY;
  }
//+------------------------------------------------------------------+
void FillPanelData(PanelData &pd)
  {
   g_day.Get(pd.day);
   pd.dayStart = g_day.DayStart();
   pd.floating = g_trd.FloatingPL();
   pd.state    = ComputeState(pd.day, pd.floating);

   pd.bid    = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   pd.ask    = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   pd.spread = pd.ask - pd.bid;

   int left = (int)(iTime(_Symbol, _Period, 0) + PeriodSeconds(_Period) - TimeCurrent());
   pd.barSecLeft = (left < 0) ? 0 : left;

   pd.lastSig       = g_sig.LastSigTime();
   pd.lastSigDir    = g_sig.LastSigDir();
   pd.coolRemaining = g_sig.CooldownRemaining();

   g_trd.GetPosition(pd.pos);

   pd.adx = 0; pd.adxRef = 0; pd.diSp = 0; pd.volOk = false;
   pd.volValid = g_sig.LiveVol(pd.adx, pd.adxRef, pd.diSp, pd.volOk);

   pd.paused    = g_paused;
   pd.allowBuy  = g_allowBuy;
   pd.allowSell = g_allowSell;
  }
//+------------------------------------------------------------------+
void RefreshPanel()
  {
   if(!g_panelOn) return;
   PanelData pd;
   FillPanelData(pd);
   g_panel.Update(pd);
  }
//+------------------------------------------------------------------+
void RefreshPanelThrottled()
  {
   static uint last = 0;
   uint now = GetTickCount();
   if(now - last < PANEL_REFRESH_MS) return;
   last = now;
   RefreshPanel();
  }
//+------------------------------------------------------------------+
//| Carrega/recarrega o histórico: calcula, aplica cooldown, desenha |
//+------------------------------------------------------------------+
bool LoadHistory()
  {
   SigBar sb[];
   g_sig.ResetCooldown();
   if(!g_sig.Scan(HistoryBars, sb))
      return false;
   g_sig.ApplyCooldown(sb);
   if(g_drawOn)
      for(int k = 0; k < ArraySize(sb); k++)
         g_drawer.Draw(sb[k]);

   g_lastBarTime = iTime(_Symbol, _Period, 0);   // não opera sinal "velho"
   g_historyDone = true;
   return true;
  }
//+------------------------------------------------------------------+
void LogEnvironment()
  {
   datetime srv = TimeCurrent();
   datetime gmt = TimeGMT();
   datetime loc = TimeLocal();
   PrintFormat("[Ambiente] Servidor: %s | GMT: %s | Local: %s | Offset servidor-GMT: %+.1f h",
               TimeToString(srv, TIME_DATE | TIME_SECONDS),
               TimeToString(gmt, TIME_DATE | TIME_SECONDS),
               TimeToString(loc, TIME_DATE | TIME_SECONDS),
               (double)(srv - gmt) / 3600.0);

   MqlDateTime dt;
   TimeToStruct(srv, dt);
   datetime from = 0, to = 0;
   if(SymbolInfoSessionTrade(_Symbol, (ENUM_DAY_OF_WEEK)dt.day_of_week, 0, from, to))
      PrintFormat("[Ambiente] Sessão de negociação de hoje (servidor): %02d:%02d - %02d:%02d",
                  (int)(from / 3600), (int)((from % 3600) / 60), (int)(to / 3600), (int)((to % 3600) / 60));
   else
      Print("[Ambiente] Sessão do símbolo indisponível; DAY_SYMBOL_SESSION usará meia-noite.");

   PrintFormat("[Ambiente] Janela de entradas %02d:%02d-%02d:%02d | fechamento %02d:%02d (hora do servidor). Confira com o seu pregão.",
               StartHour, StartMin, EndHour, EndMin, CloseHour, CloseMin);
  }

//+------------------------------------------------------------------+
//| EVENTOS                                                          |
//+------------------------------------------------------------------+
int OnInit()
  {
   string s = _Symbol;
   StringToUpper(s);
   if(RestrictToWIN && StringFind(s, "WIN") != 0)
     {
      Alert("astrahvh_EA_WIN: este EA roda apenas em mini índice (WIN). Símbolo atual: ", _Symbol);
      return INIT_FAILED;
     }

   string err;
   if(!ValidateInputs(err))
     {
      Alert("astrahvh_EA_WIN: parâmetro inválido - ", err);
      return INIT_PARAMETERS_INCORRECT;
     }

   if(!g_sig.Init(HistoryBars + WARMUP))
     {
      Print("Falha ao criar indicadores.");
      g_sig.Release();
      return INIT_FAILED;
     }
   g_trd.Init();
   VInit();

   g_tester  = (bool)MQLInfoInteger(MQL_TESTER);
   bool visual = (bool)MQLInfoInteger(MQL_VISUAL_MODE);
   g_drawOn  = ShowSignals && (!g_tester || visual);
   g_panelOn = ShowPanel   && (!g_tester || visual);

   g_paused    = StartPaused;
   g_allowBuy  = AllowBuy;
   g_allowSell = AllowSell;
   g_historyDone = false;
   g_lastBarTime = 0;

   g_drawer.Clear();
   g_panel.Destroy();
   g_day.Invalidate();

   LogEnvironment();

   g_panel.Init(g_panelOn, PanelX, PanelY);
   if(g_panelOn)
     {
      g_panel.Build();
      RefreshPanel();
      EventSetTimer(1);
     }
   return INIT_SUCCEEDED;
  }
//+------------------------------------------------------------------+
void OnDeinit(const int reason)
  {
   EventKillTimer();
   g_drawer.Clear();
   g_panel.Destroy();
   g_sig.Release();
  }
//+------------------------------------------------------------------+
void OnTimer()
  {
   RefreshPanel();
  }
//+------------------------------------------------------------------+
//| Deal novo => estatísticas do dia precisam ser recalculadas       |
//+------------------------------------------------------------------+
void OnTradeTransaction(const MqlTradeTransaction &trans,
                        const MqlTradeRequest &request,
                        const MqlTradeResult &result)
  {
   if(trans.type == TRADE_TRANSACTION_DEAL_ADD)
      g_day.Invalidate();
  }
//+------------------------------------------------------------------+
void OnChartEvent(const int id, const long &lparam, const double &dparam, const string &sparam)
  {
   if(!g_panelOn || id != CHARTEVENT_OBJECT_CLICK) return;

   switch(g_panel.OnClick(sparam))
     {
      case PA_PAUSE:
         g_paused = !g_paused;
         PrintFormat("Robô %s pelo painel.", g_paused ? "PAUSADO" : "RETOMADO");
         break;
      case PA_BUY:
         g_allowBuy = !g_allowBuy;
         break;
      case PA_SELL:
         g_allowSell = !g_allowSell;
         break;
      case PA_CLOSE:
        {
         if(g_trd.HasPosition())
           {
            bool go = true;
            if(!g_tester)
               go = (MessageBox("Fechar a posição a mercado agora?", "astrahvh EA", MB_YESNO | MB_ICONQUESTION) == IDYES);
            if(go)
              {
               g_trd.CloseAll();
               Print("Posição fechada manualmente pelo painel.");
              }
           }
         break;
        }
      default:
         break;
     }

   RefreshPanel();
   ChartRedraw();
  }
//+------------------------------------------------------------------+
void OnTick()
  {
   datetime now = TimeCurrent();
   RefreshPanelThrottled();

   //--- Primeira passada: histórico (desenha, sem operar)
   if(!g_historyDone)
     {
      if(LoadHistory())
         RefreshPanel();
      return;
     }

   //--- Gestão da posição aberta
   if(g_trd.HasPosition())
     {
      if(IsAfterClose())
         g_trd.CloseAll();                       // fim do dia
      else
        {
         g_trd.Manage();                         // trailing (ativo mesmo pausado)
         g_trd.VExit();                          // stop/alvo virtuais (se ativos)

         static datetime lastChk = 0;
         if(MaxDailyLoss > 0 && now != lastChk)
           {
            lastChk = now;
            DayData dd;
            g_day.Get(dd);
            if(dd.net + g_trd.FloatingPL() <= -MaxDailyLoss)
               g_trd.CloseAll();
           }
        }
     }

   //--- Nova vela?
   datetime barTime = iTime(_Symbol, _Period, 0);
   if(barTime == g_lastBarTime) return;

   int closedBars = Bars(_Symbol, _Period, g_lastBarTime, barTime) - 1;   // velas fechadas desde a última checagem
   if(closedBars < 1) closedBars = 1;
   g_lastBarTime = barTime;

   if(closedBars > MAX_CATCHUP_BARS)
     {
      PrintFormat("Lacuna de %d velas: recarregando histórico (sem operar).", closedBars);
      LoadHistory();
      return;
     }

   //--- Etapa 1: calcula (sem alterar estado) | Etapa 2: aplica cooldown (confirma estado) | Etapa 3: desenha
   SigBar sb[];
   if(!g_sig.Scan(closedBars, sb))
     {
      Print("Indicadores ainda não prontos: vela ignorada.");
      return;
     }
   g_sig.ApplyCooldown(sb);

   if(g_drawOn)
      for(int k = 0; k < ArraySize(sb); k++)
         g_drawer.Draw(sb[k]);

   int last = ArraySize(sb) - 1;
   if(last < 0) return;
   SigBar sig = sb[last];
   if(sig.dir == 0) return;

   string dirTxt = (sig.dir > 0) ? "COMPRA" : "VENDA";

   if(closedBars > 1)
     {
      PrintFormat("Sinal de %s ignorado: velas perdidas (%d), sinal antigo.", dirTxt, closedBars);
      return;
     }

   //--- Gate único: estado do EA
   DayData d;
   g_day.Get(d);
   ENUM_EA_STATE st = ComputeState(d, g_trd.FloatingPL());
   if(st != ST_READY)
     {
      PrintFormat("Sinal de %s ignorado: %s.", dirTxt, StateText(st));
      return;
     }
   if(g_trd.HasPosition())
     {
      PrintFormat("Sinal de %s ignorado: já existe posição.", dirTxt);
      return;
     }
   if(sig.dir > 0 && !g_allowBuy)  { Print("Sinal de COMPRA ignorado: compras desligadas."); return; }
   if(sig.dir < 0 && !g_allowSell) { Print("Sinal de VENDA ignorado: vendas desligadas."); return; }

   g_trd.Open(sig);
  }
//+------------------------------------------------------------------+