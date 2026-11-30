//+------------------------------------------------------------------+
//|                                         QuantumVortex_B3_Pro.mq5 |
//|     Kinematic Order-Flow, Micro-Acceleration & Regime HFT Engine |
//|                        Arquitetura Quantitativa Modular Nível 12 |
//+------------------------------------------------------------------+
#property copyright   "ZanonQuant Engineering - QuantumVortex B3 Pro"
#property version     "1.03"
#property description "HFT de Microestrutura Cinematica, OFI (Order Flow Imbalance) e Regimes."
#property description "Zero Martingale, Zero Grid, Stop Loss opcional (OFF por padrao), corte monetario e Lote por Conviccao."
#property strict

#include <Trade\Trade.mqh>

#define QV_PRODUCT_NAME "QuantumVortex B3 Pro"
#define QV_VERSION      "1.03"
#define QV_TICK_BUF     4096

//+------------------------------------------------------------------+
//| ENUMS E DEFINIÇÕES DE ARQUITETURA                                |
//+------------------------------------------------------------------+
enum ENUM_QV_REGIME
  {
   REGIME_INIT               = 0, // Inicializando Dados
   REGIME_IMPULSE_TREND      = 1, // Tendência Impulsiva (Alta Eficiência)
   REGIME_VOLATILE_EXPANSION = 2, // Expansão de Volatilidade (Rompimento)
   REGIME_MEAN_REVERSION     = 3, // Lateral / Absorção (Reversão à Média)
   REGIME_LOW_QUALITY_NOISE  = 4  // Baixa Qualidade / Ruído (Bloqueado)
  };

enum ENUM_QV_STATE
  {
   STATE_QV_INIT          = 0,
   STATE_QV_SCANNING      = 1,
   STATE_QV_IN_POSITION   = 2,
   STATE_QV_COOLDOWN      = 3,
   STATE_QV_BLOCK_SPREAD  = 4,
   STATE_QV_BLOCK_REGIME  = 5,
   STATE_QV_BLOCK_DAILY   = 6,
   STATE_QV_BLOCK_STREAK  = 7,
   STATE_QV_BLOCK_SESSION = 8,
   STATE_QV_PAUSED        = 9
  };

enum ENUM_SIZING_MODE
  {
   SIZING_FIXED_LOT        = 0, // Lote Fixo Constante
   SIZING_SCORE_CONVICTION = 1, // Escala por Score da Oportunidade + Regime (Sem Martingale)
   SIZING_RISK_PERCENT     = 2  // Risco Percentual do Capital por Stop Loss
  };

//+------------------------------------------------------------------+
//| PARÂMETROS DE ENTRADA (INPUTS)                                   |
//+------------------------------------------------------------------+
input group "══════ 01 | IDENTIFICAÇÃO & ATIVO ══════"
input ulong            InpMagicNumber          = 770100;         // Magic Number único
input double           InpPointUnit            = 0.0;            // Unidade de ponto (0 = Auto: WIN/WDO=1.0, outros=_Point)

input group "══════ 03 | ESTRATÉGIA / SINAL (MOTOR CINEMÁTICO & SCORE) ══════"
input int              InpWindowMs             = 900;            // Janela de análise cinemática (ms)
input int              InpMinTicksWindow       = 5;              // Mínimo de ticks válidos na janela (ticks)
input double           InpMinDisplacementPts   = 40.0;           // Deslocamento mínimo base (pontos)
input double           InpMaxDisplacementPts   = 220.0;          // Teto anti-exaustão de impulso (pontos, 0=Off)
input double           InpMinPathEfficiency    = 0.52;           // Eficiência fractal mínima do movimento (0.1..1.0)
input double           InpMinOFIRatio          = 0.22;           // Desequilíbrio mínimo de agressão OFI (-1..+1)
input double           InpMinAccelFactor       = 0.85;           // Razão mínima velocidade recente / inicial
input double           InpMaxInternalPullback  = 28.0;           // Recuo interno máximo permitido no impulso (%)
input double           InpMinEntryScore        = 68.0;           // Pontuação mínima para entrada (0..100)
input bool             InpAllowMeanRevSweep    = true;           // Permitir entrada por absorção/sweep em lateralidade

input group "══════ 04 | FILTROS (REGIME, VOLATILIDADE, SPREAD) ══════"
input int              InpTrendBarsM1          = 12;             // Barras M1 para eficiência de regime (Kaufman ER, barras)
input double           InpRegimeTrendER        = 0.38;           // ER mínimo para regime direcional (0..1)
input int              InpATRPeriod            = 14;             // Período do ATR M1 (barras)
input double           InpMaxSpreadPoints      = 10.0;           // Spread máximo permitido (pontos)

input group "══════ 05 | HORÁRIOS E SESSÕES (HORA DO SERVIDOR) ══════"
input bool             InpUseSessionWindow     = true;           // Filtrar horário de negociação
input string           InpSessionWindow        = "09:05-17:25";  // Janela de entradas permitidas (HH:MM-HH:MM)
input bool             InpForceEodClose        = true;           // Encerrar posições no fim do pregão (regra B3: fechar até 17:30)
input int              InpEodCloseHour         = 17;             // Hora de encerramento compulsório (hora)
input int              InpEodCloseMinute       = 30;             // Minuto de encerramento compulsório (minuto)

input group "══════ 06 | EXECUÇÃO ══════"
input int              InpDeviationPoints      = 20;             // Slippage máximo aceito (pontos)
input int              InpCooldownMs           = 1200;           // Cooldown pós-operação (ms)
input int              InpMaxTradesPerBar      = 3;              // Máximo de operações por vela M1 (operações)

input group "══════ 07 | GESTÃO DE RISCO (ZERO MARTINGALE) ══════"
input ENUM_SIZING_MODE InpSizingMode           = SIZING_SCORE_CONVICTION; // Modo de dimensionamento de lote
input double           InpBaseLots             = 1.0;            // Lote base inicial (contratos)
input double           InpMaxLotsPerTrade      = 5.0;            // Teto absoluto de lote por operação (contratos)
input double           InpRiskPctPerTrade      = 0.50;           // Risco % por operação (se SIZING_RISK_PERCENT; usa a distância de risco do sinal)
input double           InpMaxLossPerTradeMoney = 80.0;           // Corte monetário de emergência por operação (R$, 0=Off; VIRTUAL, não protege se o terminal cair)

input group "══════ 08 | STOP LOSS (DESATIVADO POR PADRÃO) ══════"
input bool             InpUseStopLoss          = false;          // Usar Stop Loss real na corretora + segurança no EA
input double           InpStopLossPoints       = 130.0;          // Stop Loss inicial (pontos, se ativado)
input double           InpSL_ATR_Mult          = 1.15;           // Multiplicador ATR para o Stop Loss (se ativado/dimensionamento)

input group "══════ 09 | PROFIT / ALVO ══════"
input double           InpTakeProfitPoints     = 150.0;          // Take Profit base (pontos)
input bool             InpTpOnServer           = false;          // TP na corretora (false = alvo virtual no EA; no tester da Clear o TP de servidor dispara falso)
input bool             InpDynamicATRStops      = true;           // Adaptar alvo (e distância de risco) pela volatilidade ATR M1
input double           InpTP_ATR_Mult          = 1.45;           // Multiplicador ATR para o Take Profit
input double           InpDailyProfitTarget    = 250.0;          // Meta financeira diária líquida (R$, 0=Off)
input int              InpMaxHoldSec           = 150;            // Tempo máximo de retenção quando em lucro (s, 0=Off)

input group "══════ 10 | GERENCIAMENTO DE POSIÇÃO ══════"
input bool             InpUseTrailing          = true;           // Ativar trailing cinemático (devolução de pico)
input double           InpTrailArmPoints       = 25.0;           // Gatilho de ativação do trailing (pontos)
input double           InpTrailMinDistPoints   = 10.0;           // Distância mínima do trailing (pontos)
input double           InpTrailGivebackPct     = 35.0;           // Devolução máxima permitida do pico de lucro (%)
input bool             InpUseKinematicExhaust  = true;           // Sair se fluxo/OFI reverter fortemente com lucro
input double           InpExhaustMinProfitPts  = 15.0;           // Lucro mínimo para saída por exaustão (pontos)
input int              InpTimeDecaySec         = 12;             // Tempo para ativar defesa de operação lenta (s, 0=Off)

input group "══════ 11 | LIMITES DIÁRIOS / CIRCUIT BREAKER ══════"
input double           InpDailyMaxLoss         = 180.0;          // Limite de perda diária (R$, 0=Off)
input double           InpMaxDrawdownPct       = 6.0;            // Limite de drawdown diário de segurança (%, 0=Off)
input int              InpMaxConsecLosses      = 3;              // Máximo de perdas seguidas antes de pausa (0=Off)
input int              InpLossPauseMinutes     = 15;             // Tempo de pausa após sequência de perdas (min)

input group "══════ 12 | PAINEL ══════"
input bool             InpShowHUD              = true;           // Exibir painel gráfico HUD
input int              InpHUD_X                = 12;             // Posição X do painel (pixels)
input int              InpHUD_Y                = 20;             // Posição Y do painel (pixels)

input group "══════ 13 | TELEMETRIA / CSV ══════"
input bool             InpEnableTelemetry      = true;           // Exportar telemetria auditável em CSV
input string           InpTelemetryFolder      = "QuantumVortex_B3"; // Pasta de auditoria (MQL5\Files\)

//+------------------------------------------------------------------+
//| ESTRUTURAS DE DADOS INTERNAS                                     |
//+------------------------------------------------------------------+
struct STickSample
  {
   long              time_msc;
   double            bid;
   double            ask;
   double            mid;
   ulong             volume;
   uint              flags;
  };

struct SKinematicMetrics
  {
   bool              valid;
   int               tickCount;
   long              spanMs;
   double            upDisplacementPts;
   double            dnDisplacementPts;
   double            netDisplacementPts;
   double            totalPathPts;
   double            pathEfficiency;     // 0..1 (Deslocamento / Caminho)
   double            velFirstHalf;       // pts/s na 1ª metade da janela
   double            velSecondHalf;      // pts/s na 2ª metade da janela
   double            accelRatio;         // velSecondHalf / velFirstHalf
   double            ofiImbalance;       // -1..+1 (Order Flow Imbalance)
   double            internalPullbackPct;
   bool              absorptionDetected;
   int               absorptionDir;      // +1 absorção de queda (compra), -1 absorção de alta (venda)
  };

struct SSignalPacket
  {
   bool              qualified;
   int               direction;          // +1 BUY, -1 SELL, 0 NONE
   double            totalScore;         // 0..100
   double            kinematicScore;     // 0..35
   double            ofiScore;           // 0..25
   double            regimeScore;        // 0..20
   double            structureScore;     // 0..20
   double            slPoints;
   double            tpPoints;
   string            reasonCode;
  };

struct SPositionState
  {
   bool              active;
   ulong             ticket;
   ulong             posId;              // POSITION_IDENTIFIER (para resultado real no histórico)
   int               direction;          // +1 BUY, -1 SELL
   double            volume;
   double            openPrice;
   long              openTimeMsc;
   double            currentPrice;
   double            currentSL;
   double            currentTP;
   double            tpPts;              // alvo (pontos) definido na entrada
   double            profitPoints;
   double            netMoney;
   double            peakPoints;
   double            troughPoints;
   double            peakMoney;
   double            troughMoney;
   double            entryScore;
   ENUM_QV_REGIME    entryRegime;
  };

//+------------------------------------------------------------------+
//| MÓDULO 1: MARKET DATA ENGINE                                     |
//+------------------------------------------------------------------+
class CMarketDataEngine
  {
private:
   double            m_pointUnit;
   int               m_handleATR;
   double            m_atrBuf[];
   bool              m_isNetting;

public:
   MqlTick           currTick;
   MqlTick           prevTick;
   double            spreadPts;
   double            atrPoints;
   double            vwapPrice;
   double            cumPV;
   double            cumVol;
   datetime          vwapDay;

                     CMarketDataEngine() : m_pointUnit(0.0), m_handleATR(INVALID_HANDLE),
                                           m_isNetting(false), spreadPts(0.0), atrPoints(50.0),
                                           vwapPrice(0.0), cumPV(0.0), cumVol(0.0), vwapDay(0)
     {
      ZeroMemory(currTick);
      ZeroMemory(prevTick);
      ArraySetAsSeries(m_atrBuf, true);
     }

   bool              Init(double customPoint, int atrPeriod)
     {
      string sym = _Symbol;
      StringToUpper(sym);
      if(customPoint > 0.0)
         m_pointUnit = customPoint;
      else if(StringFind(sym, "WIN") == 0 || StringFind(sym, "WDO") == 0)
         m_pointUnit = 1.0;
      else
         m_pointUnit = SymbolInfoDouble(_Symbol, SYMBOL_POINT);

      if(m_pointUnit <= 0.0) return false;

      ENUM_ACCOUNT_MARGIN_MODE mm = (ENUM_ACCOUNT_MARGIN_MODE)AccountInfoInteger(ACCOUNT_MARGIN_MODE);
      m_isNetting = (mm != ACCOUNT_MARGIN_MODE_RETAIL_HEDGING);

      m_handleATR = iATR(_Symbol, PERIOD_M1, MathMax(3, atrPeriod));
      if(m_handleATR == INVALID_HANDLE) return false;

      return true;
     }

   void              Deinit()
     {
      if(m_handleATR != INVALID_HANDLE) IndicatorRelease(m_handleATR);
     }

   double            PointUnit() const { return m_pointUnit; }
   bool              IsNetting() const { return m_isNetting; }

   bool              OnNewTick()
     {
      prevTick = currTick;
      if(!SymbolInfoTick(_Symbol, currTick)) return false;
      if(currTick.bid <= 0.0 || currTick.ask <= 0.0 || currTick.ask < currTick.bid) return false;

      spreadPts = (currTick.ask - currTick.bid) / m_pointUnit;

      // Atualização incremental de VWAP Diária
      datetime today = currTick.time - (currTick.time % 86400);
      if(today != vwapDay)
        {
         vwapDay = today;
         cumPV   = 0.0;
         cumVol  = 0.0;
        }
      double w = (currTick.volume > 0 ? (double)currTick.volume : 1.0);
      double mid = 0.5 * (currTick.bid + currTick.ask);
      cumPV  += mid * w;
      cumVol += w;
      vwapPrice = (cumVol > 0.0 ? cumPV / cumVol : mid);
      return true;
     }

   void              RefreshBarIndicators()
     {
      if(CopyBuffer(m_handleATR, 0, 1, 2, m_atrBuf) >= 1 && m_atrBuf[0] > 0.0)
         atrPoints = m_atrBuf[0] / m_pointUnit;
     }

   double            NormalizePrice(double price, int dirRound = 0) const
     {
      double ts = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
      if(ts <= 0.0) ts = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
      if(ts <= 0.0) return NormalizeDouble(price, _Digits);
      double ticks = (dirRound > 0 ? MathCeil(price / ts - 1e-9) :
                     (dirRound < 0 ? MathFloor(price / ts + 1e-9) : MathRound(price / ts)));
      return NormalizeDouble(ticks * ts, _Digits);
     }

   double            NormalizeLot(double lot) const
     {
      double mn = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
      double mx = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
      double st = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
      if(st <= 0.0) st = (mn > 0.0 ? mn : 1.0);
      lot = MathFloor(lot / st + 1e-8) * st;
      if(lot < mn) lot = mn;
      if(mx > 0.0 && lot > mx) lot = mx;
      int d = 0; double x = st;
      while(d < 8 && x > 0.0 && MathAbs(x - MathRound(x)) > 1e-9) { x *= 10.0; d++; }
      return NormalizeDouble(lot, d);
     }

   double            PointsToMoney(double pts, double volume) const
     {
      double tv = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE_PROFIT);
      if(tv <= 0.0) tv = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE);
      double ts = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
      if(ts <= 0.0 || tv <= 0.0 || volume <= 0.0) return 0.0;
      return (pts * m_pointUnit / ts) * tv * volume;
     }
  };

//+------------------------------------------------------------------+
//| MÓDULO 2: TICK PROCESSING ENGINE (MICROESTRUTURA & OFI)          |
//+------------------------------------------------------------------+
class CTickProcessingEngine
  {
private:
   STickSample       m_buf[QV_TICK_BUF];
   int               m_head;
   int               m_count;

public:
   SKinematicMetrics metrics;

                     CTickProcessingEngine() : m_head(-1), m_count(0)
     {
      ZeroMemory(metrics);
     }

   void              PushTick(const MqlTick &t, double pointUnit, int windowMs, int minTicks)
     {
      m_head = (m_head + 1) % QV_TICK_BUF;
      m_buf[m_head].time_msc = t.time_msc;
      m_buf[m_head].bid      = t.bid;
      m_buf[m_head].ask      = t.ask;
      m_buf[m_head].mid      = 0.5 * (t.bid + t.ask);
      m_buf[m_head].volume   = (t.volume > 0 ? t.volume : 1);
      m_buf[m_head].flags    = t.flags;
      if(m_count < QV_TICK_BUF) m_count++;

      ComputeKinematics(pointUnit, windowMs, minTicks);
     }

   void              ComputeKinematics(double pointUnit, int windowMs, int minTicks)
     {
      ZeroMemory(metrics);
      if(m_count < 2 || m_head < 0 || pointUnit <= 0.0) return;

      long   nowMsc    = m_buf[m_head].time_msc;
      long   halfCut   = nowMsc - (windowMs / 2);
      double curMid    = m_buf[m_head].mid;
      double loMid     = curMid, hiMid = curMid;
      long   loTime    = nowMsc, hiTime = nowMsc;
      long   oldestMs  = nowMsc;

      double pathPts   = 0.0;
      double buyAggr   = 0.0, sellAggr = 0.0;
      double midAtHalf = curMid;
      double oldestMid = curMid;
      int    n         = 0;

      for(int i = 0; i < m_count; i++)
        {
         int idx = (m_head - i + QV_TICK_BUF) % QV_TICK_BUF;
         long age = nowMsc - m_buf[idx].time_msc;
         if(age > windowMs) break;

         double m = m_buf[idx].mid;
         if(m <= loMid) { loMid = m; loTime = m_buf[idx].time_msc; }
         if(m >= hiMid) { hiMid = m; hiTime = m_buf[idx].time_msc; }

         if(m_buf[idx].time_msc >= halfCut)
            midAtHalf = m;

         oldestMid = m;
         oldestMs  = m_buf[idx].time_msc;
         n++;

         if(i > 0)
           {
            int newerIdx = (m_head - (i - 1) + QV_TICK_BUF) % QV_TICK_BUF;
            double dm = (m_buf[newerIdx].mid - m) / pointUnit;
            pathPts += MathAbs(dm);

            double w = (double)m_buf[newerIdx].volume;
            uint   fl= m_buf[newerIdx].flags;
            bool   bFlag = ((fl & TICK_FLAG_BUY) != 0);
            bool   sFlag = ((fl & TICK_FLAG_SELL) != 0);

            if(bFlag && !sFlag)      buyAggr  += w * MathMax(1.0, MathAbs(dm));
            else if(sFlag && !bFlag) sellAggr += w * MathMax(1.0, MathAbs(dm));
            else
              {
               // Inferência Lee-Ready por variação de Bid e Ask
               double dBid = m_buf[newerIdx].bid - m_buf[idx].bid;
               double dAsk = m_buf[newerIdx].ask - m_buf[idx].ask;
               if(dAsk > 0.0 || dBid > 0.0) buyAggr  += w * MathMax(1.0, (dBid + dAsk) / (2.0 * pointUnit));
               if(dBid < 0.0 || dAsk < 0.0) sellAggr += w * MathMax(1.0, -(dBid + dAsk) / (2.0 * pointUnit));
              }
           }
        }

      metrics.tickCount = n;
      metrics.spanMs    = MathMax((long)1, nowMsc - oldestMs);
      if(n < minTicks) return;

      metrics.valid              = true;
      metrics.upDisplacementPts  = (curMid - loMid) / pointUnit;
      metrics.dnDisplacementPts  = (hiMid - curMid) / pointUnit;
      metrics.netDisplacementPts = (curMid - oldestMid) / pointUnit;
      metrics.totalPathPts       = pathPts;
      metrics.pathEfficiency     = (pathPts > 0.0 ? MathAbs(metrics.netDisplacementPts) / pathPts : 0.0);

      double dt1 = MathMax(0.05, (double)(halfCut - oldestMs) / 1000.0);
      double dt2 = MathMax(0.05, (double)(nowMsc - halfCut) / 1000.0);
      double disp1 = MathAbs(midAtHalf - oldestMid) / pointUnit;
      double disp2 = MathAbs(curMid - midAtHalf) / pointUnit;

      metrics.velFirstHalf  = disp1 / dt1;
      metrics.velSecondHalf = disp2 / dt2;
      metrics.accelRatio    = (metrics.velFirstHalf > 1.0 ? metrics.velSecondHalf / metrics.velFirstHalf :
                              (metrics.velSecondHalf > 0.0 ? 2.0 : 0.0));

      double totAggr = buyAggr + sellAggr;
      metrics.ofiImbalance = (totAggr > 0.0 ? (buyAggr - sellAggr) / totAggr : 0.0);

      double totalRange = (hiMid - loMid) / pointUnit;
      if(metrics.netDisplacementPts >= 0.0)
         metrics.internalPullbackPct = (totalRange > 0.0 ? (metrics.dnDisplacementPts / totalRange) * 100.0 : 0.0);
      else
         metrics.internalPullbackPct = (totalRange > 0.0 ? (metrics.upDisplacementPts / totalRange) * 100.0 : 0.0);

      // Detecção de Absorção / Sweep Intrabar:
      // Ticks elevados, fez extremo na 1ª metade e reverteu forte na 2ª metade com OFI invertido
      if(totalRange >= 35.0 && n >= minTicks * 2)
        {
         if(loTime <= halfCut && metrics.upDisplacementPts >= 0.55 * totalRange && metrics.ofiImbalance > 0.25)
           {
            metrics.absorptionDetected = true;
            metrics.absorptionDir      = 1;
           }
         else if(hiTime <= halfCut && metrics.dnDisplacementPts >= 0.55 * totalRange && metrics.ofiImbalance < -0.25)
           {
            metrics.absorptionDetected = true;
            metrics.absorptionDir      = -1;
           }
        }
     }
  };

//+------------------------------------------------------------------+
//| MÓDULO 3: MARKET REGIME DETECTION                                |
//+------------------------------------------------------------------+
class CMarketRegimeEngine
  {
public:
   ENUM_QV_REGIME    currentRegime;
   int               trendDir;        // +1 Alta, -1 Baixa, 0 Neutro
   double            kaufmanER;       // 0..1
   double            volatilityRatio; // Range M1 atual vs ATR

                     CMarketRegimeEngine() : currentRegime(REGIME_INIT), trendDir(0),
                                             kaufmanER(0.0), volatilityRatio(1.0) {}

   void              Evaluate(double pointUnit, double atrPts, double currentBid, int erBars, double minTrendER)
     {
      if(pointUnit <= 0.0 || currentBid <= 0.0) return;

      int n = MathMax(4, erBars);
      double closes[];
      if(CopyClose(_Symbol, PERIOD_M1, 1, n, closes) != n)
        {
         currentRegime = REGIME_IMPULSE_TREND;
         return;
        }

      double net = currentBid - closes[0];
      double path = 0.0;
      for(int i = 1; i < n; i++)
         path += MathAbs(closes[i] - closes[i - 1]);
      path += MathAbs(currentBid - closes[n - 1]);

      kaufmanER = (path > 0.0 ? MathAbs(net) / path : 0.0);
      trendDir  = (kaufmanER >= minTrendER ? (net >= 0.0 ? 1 : -1) : 0);

      double hi0 = iHigh(_Symbol, PERIOD_M1, 0);
      double lo0 = iLow(_Symbol, PERIOD_M1, 0);
      double curRangePts = (hi0 > lo0 ? (hi0 - lo0) / pointUnit : 0.0);
      volatilityRatio = (atrPts > 0.0 ? curRangePts / atrPts : 1.0);

      if(atrPts < 15.0 && volatilityRatio < 0.35)
         currentRegime = REGIME_LOW_QUALITY_NOISE;
      else if(volatilityRatio >= 1.65 && kaufmanER >= minTrendER * 0.85)
         currentRegime = REGIME_VOLATILE_EXPANSION;
      else if(kaufmanER >= minTrendER)
         currentRegime = REGIME_IMPULSE_TREND;
      else
         currentRegime = REGIME_MEAN_REVERSION;
     }

   string            RegimeName() const
     {
      switch(currentRegime)
        {
         case REGIME_IMPULSE_TREND:      return "IMPULSE_TREND";
         case REGIME_VOLATILE_EXPANSION: return "VOLATILE_EXPANSION";
         case REGIME_MEAN_REVERSION:     return "MEAN_REVERSION";
         case REGIME_LOW_QUALITY_NOISE:  return "LOW_QUALITY_NOISE";
         default:                        return "INIT";
        }
     }
  };

//+------------------------------------------------------------------+
//| MÓDULO 4 & 5: SIGNAL INTELLIGENCE & ENTRY ENGINE                 |
//+------------------------------------------------------------------+
class CSignalEntryEngine
  {
public:
   SSignalPacket     lastSignal;

                     CSignalEntryEngine() { ZeroMemory(lastSignal); }

   bool              EvaluateOpportunity(const CMarketDataEngine &md,
                                         const CTickProcessingEngine &tp,
                                         const CMarketRegimeEngine &rg)
     {
      ZeroMemory(lastSignal);
      if(!tp.metrics.valid)
        {
         lastSignal.reasonCode = "AGUARDANDO_TICKS";
         return false;
        }
      if(rg.currentRegime == REGIME_LOW_QUALITY_NOISE)
        {
         lastSignal.reasonCode = "REGIME_RUIDO_BAIXA_VOL";
         return false;
        }

      // Cópia por valor compatível com MQL5 (referências locais não são permitidas)
      SKinematicMetrics km = tp.metrics;

      // 1. Determinação do candidato direcional: Impulso Cinemático ou Absorção
      int candDir = 0;
      bool isSweepEntry = false;

      if(km.upDisplacementPts >= InpMinDisplacementPts &&
         km.internalPullbackPct <= InpMaxInternalPullback &&
         km.netDisplacementPts > 0.0)
        {
         candDir = 1;
        }
      else if(km.dnDisplacementPts >= InpMinDisplacementPts &&
              km.internalPullbackPct <= InpMaxInternalPullback &&
              km.netDisplacementPts < 0.0)
        {
         candDir = -1;
        }
      else if(InpAllowMeanRevSweep && rg.currentRegime == REGIME_MEAN_REVERSION && km.absorptionDetected)
        {
         candDir      = km.absorptionDir;
         isSweepEntry = true;
        }

      if(candDir == 0)
        {
         lastSignal.reasonCode = "SEM_IMPULSO_QUALIFICADO";
         return false;
        }

      double dispPts = (candDir > 0 ? km.upDisplacementPts : km.dnDisplacementPts);
      if(InpMaxDisplacementPts > 0.0 && dispPts > InpMaxDisplacementPts)
        {
         lastSignal.reasonCode = "IMPULSO_EXAUSTO_TETO";
         return false;
        }

      // 2. Pontuação Cinemática (0..35 pts): Deslocamento, Eficiência Fractal e Aceleração
      double effRatio = km.pathEfficiency / MathMax(0.10, InpMinPathEfficiency);
      double accRatio = km.accelRatio / MathMax(0.10, InpMinAccelFactor);
      if(!isSweepEntry && (km.pathEfficiency < InpMinPathEfficiency || km.accelRatio < InpMinAccelFactor))
        {
         lastSignal.reasonCode = (km.pathEfficiency < InpMinPathEfficiency ? "EFICIENCIA_FRACTAL_BAIXA" : "DESACELERACAO_DETECTADA");
         return false;
        }
      lastSignal.kinematicScore = MathMin(35.0, 15.0 * MathMin(1.5, dispPts / InpMinDisplacementPts) +
                                                10.0 * MathMin(1.2, effRatio) +
                                                10.0 * MathMin(1.2, accRatio));

      // 3. Pontuação de Fluxo de Agressão OFI (0..25 pts)
      double signedOFI = (candDir > 0 ? km.ofiImbalance : -km.ofiImbalance);
      if(signedOFI < InpMinOFIRatio)
        {
         lastSignal.reasonCode = "OFI_AGRESSAO_INSUFICIENTE";
         return false;
        }
      lastSignal.ofiScore = MathMin(25.0, 25.0 * MathMin(1.0, signedOFI / 0.65));

      // 4. Pontuação de Regime Adaptativo (0..20 pts)
      double regScore = 10.0;
      if(rg.currentRegime == REGIME_IMPULSE_TREND || rg.currentRegime == REGIME_VOLATILE_EXPANSION)
        {
         if(rg.trendDir == candDir) regScore = 20.0;
         else if(rg.trendDir == -candDir)
           {
            // Contra-tendência M1 só passa se o impulso e o OFI forem excepcionais
            if(dispPts < InpMinDisplacementPts * 1.45 || signedOFI < InpMinOFIRatio * 1.5)
              {
               lastSignal.reasonCode = "CONTRA_TENDENCIA_FILTRADO";
               return false;
              }
            regScore = 9.0;
           }
        }
      else if(rg.currentRegime == REGIME_MEAN_REVERSION)
        {
         regScore = (isSweepEntry ? 18.0 : 12.0);
        }
      lastSignal.regimeScore = regScore;

      // 5. Pontuação Estrutural VWAP & Spread (0..20 pts)
      double mid = 0.5 * (md.currTick.bid + md.currTick.ask);
      double distVwapPts = (mid - md.vwapPrice) / md.PointUnit();
      double structScore = 12.0;
      if(rg.currentRegime == REGIME_IMPULSE_TREND && ((candDir > 0 && distVwapPts >= -20.0) || (candDir < 0 && distVwapPts <= 20.0)))
         structScore += 5.0;
      else if(isSweepEntry && ((candDir > 0 && distVwapPts < -30.0) || (candDir < 0 && distVwapPts > 30.0)))
         structScore += 6.0;

      if(md.spreadPts <= MathMax(1.0, InpMaxSpreadPoints * 0.5))
         structScore += 3.0;

      lastSignal.structureScore = MathMin(20.0, structScore);

      // 6. Score Total e Qualificação
      lastSignal.totalScore = lastSignal.kinematicScore + lastSignal.ofiScore +
                              lastSignal.regimeScore + lastSignal.structureScore;
      lastSignal.direction  = candDir;

      if(lastSignal.totalScore < InpMinEntryScore)
        {
         lastSignal.reasonCode = "SCORE_ABAIXO_DO_MINIMO";
         return false;
        }

      // 7. Cálculo de SL e TP Estruturais Adaptativos por Volatilidade
      double slPts = InpStopLossPoints;
      double tpPts = InpTakeProfitPoints;
      if(InpDynamicATRStops && md.atrPoints > 15.0)
        {
         slPts = MathMax(InpStopLossPoints * 0.65, MathMin(InpStopLossPoints * 1.60, md.atrPoints * InpSL_ATR_Mult));
         tpPts = MathMax(InpTakeProfitPoints * 0.65, MathMin(InpTakeProfitPoints * 1.80, md.atrPoints * InpTP_ATR_Mult));
        }
      lastSignal.slPoints   = slPts;
      lastSignal.tpPoints   = tpPts;
      lastSignal.qualified  = true;
      lastSignal.reasonCode = (isSweepEntry ? "SWEEP_ABSORPTION_OK" : "KINEMATIC_IGNITION_OK");
      return true;
     }
  };

//+------------------------------------------------------------------+
//| MÓDULO 6: EXIT ENGINE (SAÍDA DINÂMICA, EXAUSTÃO & TRAILING)      |
//+------------------------------------------------------------------+
class CExitEngine
  {
public:
   bool              ShouldClosePosition(const SPositionState &pos,
                                         const CMarketDataEngine &md,
                                         const CTickProcessingEngine &tp,
                                         bool forceEod,
                                         bool forceDailyLimit,
                                         string &exitReason)
     {
      exitReason = "";
      if(!pos.active) return false;

      if(forceDailyLimit) { exitReason = "LIMITE_DIARIO_ATINGIDO"; return true; }
      if(forceEod)        { exitReason = "FIM_DE_PREGAO_B3";       return true; }

      // 1. Verificação de SL e TP por segurança no EA (caso o servidor sofra atraso)
      if(InpUseStopLoss && InpStopLossPoints > 0.0 && pos.profitPoints <= -InpStopLossPoints * 1.15)
        {
         exitReason = "SL_SEGURANCA_EA";
         return true;
        }
      // Corte monetario de emergencia (virtual): substitui o SL fixo para quem opera sem Stop
      if(InpMaxLossPerTradeMoney > 0.0 && pos.netMoney <= -InpMaxLossPerTradeMoney)
        {
         exitReason = "CORTE_MONETARIO_EMERGENCIA";
         return true;
        }
      double tpTarget = (pos.tpPts > 0.0 ? pos.tpPts : InpTakeProfitPoints);
      if(tpTarget > 0.0 && pos.profitPoints >= tpTarget * (InpTpOnServer ? 1.05 : 1.0))
        {
         exitReason = (InpTpOnServer ? "TP_SEGURANCA_EA" : "TP_VIRTUAL");
         return true;
        }

      long holdMs = md.currTick.time_msc - pos.openTimeMsc;

      // 2. Saída por Exaustão Cinemática / Reversão de Agressão (OFI)
      if(InpUseKinematicExhaust && pos.profitPoints >= InpExhaustMinProfitPts && tp.metrics.valid)
        {
         double againstOFI = (pos.direction > 0 ? -tp.metrics.ofiImbalance : tp.metrics.ofiImbalance);
         if(againstOFI >= 0.48 && tp.metrics.accelRatio >= 1.15)
           {
            exitReason = "EXAUSTAO_REVERSAO_OFI";
            return true;
           }
        }

      // 3. Trailing Stop Dinâmico por Devolução de Pico (Peak Giveback)
      if(InpUseTrailing && pos.peakPoints >= InpTrailArmPoints && pos.profitPoints > 0.0)
        {
         double givebackPts = pos.peakPoints - pos.profitPoints;
         double allowedGiveback = MathMax(InpTrailMinDistPoints, pos.peakPoints * (InpTrailGivebackPct / 100.0));
         if(givebackPts >= allowedGiveback)
           {
            exitReason = "TRAILING_CINEMATICO";
            return true;
           }
        }

      // 4. Defesa Temporal (Time-Decay Exit):
      // Se a posição ficou presa no negativo e depois de InpTimeDecaySec voltou ao zero a zero, sai protegido.
      // Se o OFI virar fortemente contra após o tempo, corta a perda antes do SL cheio.
      if(InpTimeDecaySec > 0 && holdMs >= (long)InpTimeDecaySec * 1000)
        {
         if(pos.troughPoints <= -25.0 && pos.profitPoints >= 2.0)
           {
            exitReason = "TIME_DECAY_BREAKEVEN";
            return true;
           }
         if(tp.metrics.valid && pos.profitPoints <= -45.0)
           {
            double againstOFI = (pos.direction > 0 ? -tp.metrics.ofiImbalance : tp.metrics.ofiImbalance);
            if(againstOFI >= 0.55 && tp.metrics.pathEfficiency >= 0.60)
              {
               exitReason = "INVALIDACAO_FLUXO_ADVERSO";
               return true;
              }
           }
        }

      // 5. Tempo Máximo de Retenção
      if(InpMaxHoldSec > 0 && holdMs >= (long)InpMaxHoldSec * 1000 && pos.profitPoints >= 0.0)
        {
         exitReason = "TEMPO_MAXIMO_POSICAO";
         return true;
        }

      return false;
     }
  };

//+------------------------------------------------------------------+
//| MÓDULO 7 & 10: RISK MANAGEMENT & PERFORMANCE MONITOR             |
//+------------------------------------------------------------------+
class CRiskPerformanceManager
  {
public:
   datetime          currentDayStart;
   double            dayStartBalance;
   double            dayRealizedNet;
   double            dayFloatingNet;
   double            dayTotalNet;
   double            dayPeakEquity;
   double            dayPeakNet;
   double            maxDrawdownPct;
   int               tradesToday;
   int               winsToday;
   int               lossesToday;
   double            grossProfitToday;
   double            grossLossToday;
   int               consecLosses;
   datetime          pauseUntilTime;
   bool              dailyGoalLocked;
   bool              dailyLossLocked;
   ulong             lastHistMs;

                     CRiskPerformanceManager() : currentDayStart(0), dayStartBalance(0.0),
                                                 dayRealizedNet(0.0), dayFloatingNet(0.0),
                                                 dayTotalNet(0.0), dayPeakEquity(0.0), dayPeakNet(0.0),
                                                 maxDrawdownPct(0.0), tradesToday(0),
                                                 winsToday(0), lossesToday(0),
                                                 grossProfitToday(0.0), grossLossToday(0.0),
                                                 consecLosses(0), pauseUntilTime(0),
                                                 dailyGoalLocked(false), dailyLossLocked(false), lastHistMs(0) {}

   void              RefreshDailyStats(ulong magic, double floatingPL, bool force = false)
     {
      datetime now = TimeTradeServer();
      if(now <= 0) now = TimeCurrent();
      MqlDateTime dt;
      TimeToStruct(now, dt);
      dt.hour = 0; dt.min = 0; dt.sec = 0;
      datetime d0 = StructToTime(dt);

      if(d0 != currentDayStart)
        {
         currentDayStart = d0;
         dayStartBalance = AccountInfoDouble(ACCOUNT_BALANCE);
         dayPeakEquity   = AccountInfoDouble(ACCOUNT_EQUITY);
         dayPeakNet      = 0.0;
         maxDrawdownPct  = 0.0;
         consecLosses    = 0;
         pauseUntilTime  = 0;
         dailyGoalLocked = false;
         dailyLossLocked = false;
         force           = true;
        }

      // Historico de deals: custoso por tick (HFT). Recalcula so em evento de deal, virada de dia ou a cada 2 s.
      ulong nowSec = (ulong)now;                    // segundos do servidor (tester-safe)
      if(force || nowSec < lastHistMs || nowSec - lastHistMs >= 2)
        {
         lastHistMs = nowSec;
         double realized = 0.0, gp = 0.0, gl = 0.0;
         int n = 0, w = 0, l = 0;

         if(HistorySelect(currentDayStart, now + 3600))
           {
            int total = HistoryDealsTotal();
            for(int i = 0; i < total; i++)
              {
               ulong d = HistoryDealGetTicket(i);
               if(d == 0) continue;
               if(HistoryDealGetString(d, DEAL_SYMBOL) != _Symbol) continue;
               if((ulong)HistoryDealGetInteger(d, DEAL_MAGIC) != magic) continue;
               long dtype = HistoryDealGetInteger(d, DEAL_TYPE);
               if(dtype != DEAL_TYPE_BUY && dtype != DEAL_TYPE_SELL) continue;

               double v = HistoryDealGetDouble(d, DEAL_PROFIT) +
                          HistoryDealGetDouble(d, DEAL_COMMISSION) +
                          HistoryDealGetDouble(d, DEAL_SWAP) +
                          HistoryDealGetDouble(d, DEAL_FEE);
               realized += v;

               long en = HistoryDealGetInteger(d, DEAL_ENTRY);
               if(en == DEAL_ENTRY_OUT || en == DEAL_ENTRY_INOUT || en == DEAL_ENTRY_OUT_BY)
                 {
                  n++;
                  if(v >= 0.0) { w++; gp += v; }
                  else          { l++; gl += -v; }
                 }
              }
           }

         dayRealizedNet   = realized;
         tradesToday      = n;
         winsToday        = w;
         lossesToday      = l;
         grossProfitToday = gp;
         grossLossToday   = gl;
        }

      dayFloatingNet = floatingPL;
      dayTotalNet    = dayRealizedNet + floatingPL;

      // Drawdown diario medido no resultado do proprio EA (realizado + flutuante), NAO no ACCOUNT_EQUITY:
      // o tester da Clear avalia posicao recem-aberta a preco zero (equity de -R$ 39 mil com 1 contrato) e travava o EA.
      if(dayTotalNet > dayPeakNet) dayPeakNet = dayTotalNet;
      double ddMoney = dayPeakNet - dayTotalNet;
      double ddBase  = MathMax(1.0, dayStartBalance);
      double ddPct   = 100.0 * ddMoney / ddBase;
      if(ddPct > maxDrawdownPct) maxDrawdownPct = ddPct;

      if(InpDailyProfitTarget > 0.0 && dayTotalNet >= InpDailyProfitTarget && !dailyGoalLocked)
        {
         dailyGoalLocked = true;
         PrintFormat("[%s] LIMITE: META DIARIA | total=%.2f realizado=%.2f flutuante=%.2f meta=%.2f dia=%s",
                     QV_PRODUCT_NAME, dayTotalNet, dayRealizedNet, dayFloatingNet, InpDailyProfitTarget, TimeToString(currentDayStart, TIME_DATE));
        }
      if(InpDailyMaxLoss > 0.0 && dayTotalNet <= -MathAbs(InpDailyMaxLoss) && !dailyLossLocked)
        {
         dailyLossLocked = true;
         PrintFormat("[%s] LIMITE: PERDA DIARIA | total=%.2f realizado=%.2f flutuante=%.2f limite=%.2f",
                     QV_PRODUCT_NAME, dayTotalNet, dayRealizedNet, dayFloatingNet, InpDailyMaxLoss);
        }
      if(InpMaxDrawdownPct > 0.0 && maxDrawdownPct >= InpMaxDrawdownPct && !dailyLossLocked)
        {
         dailyLossLocked = true;
         PrintFormat("[%s] LIMITE: DRAWDOWN DIARIO | dd=%.2f%% pico_resultado=%.2f atual=%.2f base=%.2f",
                     QV_PRODUCT_NAME, maxDrawdownPct, dayPeakNet, dayTotalNet, dayStartBalance);
        }
     }

   void              RegisterClosedTradeResult(double netMoney)
     {
      if(netMoney < 0.0)
        {
         consecLosses++;
         if(InpMaxConsecLosses > 0 && consecLosses >= InpMaxConsecLosses)
           {
            pauseUntilTime = TimeTradeServer() + InpLossPauseMinutes * 60;
            consecLosses   = 0;
           }
        }
      else
        {
         consecLosses = 0;
        }
     }

   double            CalculatePositionSize(const CMarketDataEngine &md,
                                           const SSignalPacket &sig,
                                           ENUM_QV_REGIME regime) const
     {
      double lot = InpBaseLots;

      if(InpSizingMode == SIZING_SCORE_CONVICTION)
        {
         // Escala racional por convicção matemática (NUNCA por perda anterior):
         // Sinal padrão (68..77): 1.0x | Sinal forte (78..87): 1.5x | Sinal elite (>=88 em tendência): 2.0x
         double mult = 1.0;
         if(sig.totalScore >= 88.0 && (regime == REGIME_IMPULSE_TREND || regime == REGIME_VOLATILE_EXPANSION))
            mult = 2.0;
         else if(sig.totalScore >= 78.0)
            mult = 1.5;

         // Redutor defensivo se houver perda consecutiva recente
         if(consecLosses > 0) mult = 1.0;
         lot = InpBaseLots * mult;
        }
      else if(InpSizingMode == SIZING_RISK_PERCENT)
        {
         double eq = AccountInfoDouble(ACCOUNT_EQUITY);
         double riskMoney = eq * (InpRiskPctPerTrade / 100.0);
         double moneyPerOneLotSL = md.PointsToMoney(MathMax(20.0, sig.slPoints), 1.0);
         if(moneyPerOneLotSL > 0.0)
            lot = riskMoney / moneyPerOneLotSL;
        }

      if(lot > InpMaxLotsPerTrade) lot = InpMaxLotsPerTrade;
      return md.NormalizeLot(lot);
     }
  };

//+------------------------------------------------------------------+
//| MÓDULO 8 & 9: POSITION & EXECUTION ENGINE                        |
//+------------------------------------------------------------------+
class CExecutionPositionEngine
  {
private:
   CTrade            m_trade;
   ulong             m_magic;
   ulong             m_lastCloseTryMs;

public:
   SPositionState    posState;

                     CExecutionPositionEngine() : m_magic(0), m_lastCloseTryMs(0)
     {
      ZeroMemory(posState);
     }

   void              Init(ulong magic, int deviationPts)
     {
      m_magic = magic;
      m_trade.SetExpertMagicNumber(magic);
      m_trade.SetDeviationInPoints(deviationPts);
      m_trade.SetAsyncMode(false);
     }

   bool              SyncPosition(const CMarketDataEngine &md, bool &justClosed, SPositionState &closedSnapshot)
     {
      justClosed = false;
      bool wasActive = posState.active;
      SPositionState prev = posState;

      bool found = false;
      for(int i = PositionsTotal() - 1; i >= 0; i--)
        {
         ulong tk = PositionGetTicket(i);
         if(tk == 0) continue;
         if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
         if(!md.IsNetting() && (ulong)PositionGetInteger(POSITION_MAGIC) != m_magic) continue;

         long ptype = PositionGetInteger(POSITION_TYPE);
         int dir = (ptype == POSITION_TYPE_BUY ? 1 : -1);
         double vol = PositionGetDouble(POSITION_VOLUME);
         double openPx = PositionGetDouble(POSITION_PRICE_OPEN);
         double curPx  = (dir > 0 ? md.currTick.bid : md.currTick.ask);
         double pts    = (dir > 0 ? (curPx - openPx) / md.PointUnit() : (openPx - curPx) / md.PointUnit());
         double net    = md.PointsToMoney(pts, vol) + PositionGetDouble(POSITION_SWAP);

         posState.active       = true;
         posState.ticket       = tk;
         posState.posId        = (ulong)PositionGetInteger(POSITION_IDENTIFIER);
         posState.direction    = dir;
         posState.volume       = vol;
         posState.openPrice    = openPx;
         posState.openTimeMsc  = PositionGetInteger(POSITION_TIME_MSC);
         posState.currentPrice = curPx;
         posState.currentSL    = PositionGetDouble(POSITION_SL);
         posState.currentTP    = PositionGetDouble(POSITION_TP);
         posState.profitPoints = pts;
         posState.netMoney     = net;

         if(!wasActive || prev.ticket != tk)
           {
            posState.peakPoints   = pts;
            posState.troughPoints = pts;
            posState.peakMoney    = net;
            posState.troughMoney  = net;
           }
         else
           {
            posState.peakPoints   = MathMax(prev.peakPoints, pts);
            posState.troughPoints = MathMin(prev.troughPoints, pts);
            posState.peakMoney    = MathMax(prev.peakMoney, net);
            posState.troughMoney  = MathMin(prev.troughMoney, net);
            posState.entryScore   = prev.entryScore;
            posState.entryRegime  = prev.entryRegime;
            posState.tpPts        = prev.tpPts;
           }

         found = true;
         break;
        }

      if(!found)
        {
         if(wasActive)
           {
            justClosed     = true;
            closedSnapshot = prev;
           }
         ZeroMemory(posState);
        }
      return posState.active;
     }

   bool              ExecuteEntry(const CMarketDataEngine &md,
                                  const SSignalPacket &sig,
                                  double volume,
                                  ENUM_QV_REGIME regime,
                                  uint &outRetcode,
                                  ulong &outLatencyUs)
     {
      outRetcode   = 0;
      outLatencyUs = 0;
      if(volume <= 0.0) return false;

      double price = (sig.direction > 0 ? md.currTick.ask : md.currTick.bid);
      double stopsLvl = (double)MathMax(SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL),
                                        SymbolInfoInteger(_Symbol, SYMBOL_TRADE_FREEZE_LEVEL)) * SymbolInfoDouble(_Symbol, SYMBOL_POINT);
      double minGuard = stopsLvl + 2.0 * SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);

      double sl = 0.0, tp = 0.0;
      if(InpUseStopLoss && sig.slPoints > 0.0)
        {
         double rawSL = (sig.direction > 0 ? price - sig.slPoints * md.PointUnit() : price + sig.slPoints * md.PointUnit());
         if(sig.direction > 0) rawSL = MathMin(rawSL, md.currTick.bid - minGuard);
         else                  rawSL = MathMax(rawSL, md.currTick.ask + minGuard);
         sl = md.NormalizePrice(rawSL, (sig.direction > 0 ? -1 : 1));
        }
      if(InpTpOnServer && sig.tpPoints > 0.0)
        {
         double rawTP = (sig.direction > 0 ? price + sig.tpPoints * md.PointUnit() : price - sig.tpPoints * md.PointUnit());
         if(sig.direction > 0) rawTP = MathMax(rawTP, md.currTick.ask + minGuard);
         else                  rawTP = MathMin(rawTP, md.currTick.bid - minGuard);
         tp = md.NormalizePrice(rawTP, (sig.direction > 0 ? 1 : -1));
        }

      // Validação de margem antes do disparo
      double reqMargin = 0.0;
      ENUM_ORDER_TYPE otype = (sig.direction > 0 ? ORDER_TYPE_BUY : ORDER_TYPE_SELL);
      if(OrderCalcMargin(otype, _Symbol, volume, price, reqMargin))
        {
         if(reqMargin > AccountInfoDouble(ACCOUNT_MARGIN_FREE))
           {
            outRetcode = TRADE_RETCODE_NO_MONEY;   // margem insuficiente (registrado no CSV, nao silencioso)
            return false;
           }
        }

      ENUM_ORDER_TYPE_FILLING fillings[3] = { ORDER_FILLING_IOC, ORDER_FILLING_RETURN, ORDER_FILLING_FOK };
      string comment = StringFormat("QV103 %s S%.0f", (sig.direction > 0 ? "BUY" : "SELL"), sig.totalScore);

      for(int f = 0; f < 3; f++)
        {
         m_trade.SetTypeFilling(fillings[f]);
         ulong t0 = GetMicrosecondCount();
         bool ok  = (sig.direction > 0 ? m_trade.Buy(volume, _Symbol, price, sl, tp, comment)
                                       : m_trade.Sell(volume, _Symbol, price, sl, tp, comment));
         outLatencyUs = GetMicrosecondCount() - t0;
         outRetcode   = m_trade.ResultRetcode();

         if(ok && (outRetcode == TRADE_RETCODE_DONE || outRetcode == TRADE_RETCODE_DONE_PARTIAL || outRetcode == TRADE_RETCODE_PLACED))
           {
            posState.entryScore  = sig.totalScore;
            posState.entryRegime = regime;
            posState.tpPts       = sig.tpPoints;
            return true;
           }
         if(outRetcode != TRADE_RETCODE_INVALID_FILL) break;
        }
      return false;
     }

   bool              CloseActivePosition(const CMarketDataEngine &md, const string reason)
     {
      if(!posState.active || posState.ticket == 0) return false;
      ulong nowMs = (ulong)md.currTick.time_msc;   // tempo do tick (valido no tester e ao vivo)
      if(m_lastCloseTryMs > 0 && nowMs >= m_lastCloseTryMs && nowMs - m_lastCloseTryMs < 200) return false;
      m_lastCloseTryMs = nowMs;

      ENUM_ORDER_TYPE_FILLING fillings[3] = { ORDER_FILLING_IOC, ORDER_FILLING_RETURN, ORDER_FILLING_FOK };
      for(int f = 0; f < 3; f++)
        {
         m_trade.SetTypeFilling(fillings[f]);
         if(m_trade.PositionClose(posState.ticket, InpDeviationPoints))
           {
            uint rc = m_trade.ResultRetcode();
            if(rc == TRADE_RETCODE_DONE || rc == TRADE_RETCODE_DONE_PARTIAL)
               return true;
           }
         if(m_trade.ResultRetcode() != TRADE_RETCODE_INVALID_FILL) break;
        }
      PrintFormat("[%s] FALHA AO FECHAR #%I64u (%s) | retcode=%u %s",
                  QV_PRODUCT_NAME, posState.ticket, reason,
                  m_trade.ResultRetcode(), m_trade.ResultRetcodeDescription());
      return false;
     }
  };

//+------------------------------------------------------------------+
//| MÓDULO 11: DIAGNOSTIC LOGGER & TELEMETRIA CSV                    |
//+------------------------------------------------------------------+
class CDiagnosticLogger
  {
private:
   bool              m_enabled;
   string            m_folder;
   long              m_seq;

   void              WriteLine(const string fileSuffix, const string header, const string line)
     {
      if(!m_enabled) return;
      FolderCreate(m_folder);
      string fn = StringFormat("%s\\QV_%s_%I64u_%s.csv", m_folder, _Symbol, InpMagicNumber, fileSuffix);
      bool exists = FileIsExist(fn);
      int h = FileOpen(fn, (exists ? FILE_READ | FILE_WRITE : FILE_WRITE) | FILE_TXT | FILE_ANSI | FILE_SHARE_READ | FILE_SHARE_WRITE);
      if(h == INVALID_HANDLE) return;
      if(exists) FileSeek(h, 0, SEEK_END);
      if(!exists || FileTell(h) == 0)
         FileWriteString(h, header + "\r\n");
      FileWriteString(h, line + "\r\n");
      FileClose(h);
     }

public:
                     CDiagnosticLogger() : m_enabled(true), m_folder("QuantumVortex_B3"), m_seq(0) {}

   void              Init(bool enable, string folder)
     {
      m_enabled = enable;
      m_folder  = folder;
     }

   void              LogSignalEvent(const string action,
                                    const SSignalPacket &sig,
                                    const SKinematicMetrics &km,
                                    const CMarketRegimeEngine &rg,
                                    double spreadPts)
     {
      m_seq++;
      string hdr = "Seq;ServerTime;Action;Dir;TotalScore;KinScore;OfiScore;RegScore;StructScore;DispUp;DispDn;PathEff;Accel;OFI;Regime;Spread;Reason";
      string row = StringFormat("%I64d;%s;%s;%d;%.1f;%.1f;%.1f;%.1f;%.1f;%.1f;%.1f;%.3f;%.2f;%.3f;%s;%.1f;%s",
                                m_seq, TimeToString(TimeTradeServer(), TIME_DATE | TIME_SECONDS),
                                action, sig.direction, sig.totalScore, sig.kinematicScore,
                                sig.ofiScore, sig.regimeScore, sig.structureScore,
                                km.upDisplacementPts, km.dnDisplacementPts, km.pathEfficiency,
                                km.accelRatio, km.ofiImbalance, rg.RegimeName(), spreadPts, sig.reasonCode);
      WriteLine("signals", hdr, row);
     }

   void              LogTradeClosed(const SPositionState &snap, const string reason, long holdMs)
     {
      m_seq++;
      string hdr = "Seq;CloseTime;Ticket;Dir;Volume;OpenPrice;ClosePrice;ProfitPts;NetMoney;MFE_Pts;MAE_Pts;EntryScore;EntryRegime;HoldMs;ExitReason";
      string row = StringFormat("%I64d;%s;%I64u;%d;%.2f;%.5f;%.5f;%.1f;%.2f;%.1f;%.1f;%.1f;%d;%I64d;%s",
                                m_seq, TimeToString(TimeTradeServer(), TIME_DATE | TIME_SECONDS),
                                snap.ticket, snap.direction, snap.volume, snap.openPrice,
                                snap.currentPrice, snap.profitPoints, snap.netMoney,
                                snap.peakPoints, snap.troughPoints, snap.entryScore,
                                (int)snap.entryRegime, holdMs, reason);
      WriteLine("trades", hdr, row);
      PrintFormat("[%s] TRADE CLOSED | Ticket=%I64u | Dir=%s | Vol=%.2f | Pts=%.1f | Net=R$ %.2f | MFE=%.1f | MAE=%.1f | Reason=%s",
                  QV_PRODUCT_NAME, snap.ticket, (snap.direction > 0 ? "BUY" : "SELL"),
                  snap.volume, snap.profitPoints, snap.netMoney, snap.peakPoints, snap.troughPoints, reason);
     }
  };

//+------------------------------------------------------------------+
//| MÓDULO 12: PAINEL VISUAL HUD (DESIGN SYSTEM OBSERVÁVEL)          |
//+------------------------------------------------------------------+
class CQuantumHUD
  {
private:
   string            m_pfx;
   int               m_x, m_y, m_w;

   void              Rect(string id, int x, int y, int w, int h, color bg, color bd)
     {
      string n = m_pfx + id;
      if(ObjectFind(0, n) < 0) ObjectCreate(0, n, OBJ_RECTANGLE_LABEL, 0, 0, 0);
      ObjectSetInteger(0, n, OBJPROP_CORNER, CORNER_LEFT_UPPER);
      ObjectSetInteger(0, n, OBJPROP_XDISTANCE, m_x + x);
      ObjectSetInteger(0, n, OBJPROP_YDISTANCE, m_y + y);
      ObjectSetInteger(0, n, OBJPROP_XSIZE, w);
      ObjectSetInteger(0, n, OBJPROP_YSIZE, h);
      ObjectSetInteger(0, n, OBJPROP_BGCOLOR, bg);
      ObjectSetInteger(0, n, OBJPROP_BORDER_TYPE, BORDER_FLAT);
      ObjectSetInteger(0, n, OBJPROP_COLOR, bd);
      ObjectSetInteger(0, n, OBJPROP_BACK, false);
      ObjectSetInteger(0, n, OBJPROP_HIDDEN, true);
     }

   void              Label(string id, int x, int y, string txt, color clr, int sz = 9, string fnt = "Consolas")
     {
      string n = m_pfx + id;
      if(ObjectFind(0, n) < 0) ObjectCreate(0, n, OBJ_LABEL, 0, 0, 0);
      ObjectSetInteger(0, n, OBJPROP_CORNER, CORNER_LEFT_UPPER);
      ObjectSetInteger(0, n, OBJPROP_XDISTANCE, m_x + x);
      ObjectSetInteger(0, n, OBJPROP_YDISTANCE, m_y + y);
      ObjectSetString(0, n, OBJPROP_TEXT, txt);
      ObjectSetString(0, n, OBJPROP_FONT, fnt);
      ObjectSetInteger(0, n, OBJPROP_FONTSIZE, sz);
      ObjectSetInteger(0, n, OBJPROP_COLOR, clr);
      ObjectSetInteger(0, n, OBJPROP_BACK, false);
      ObjectSetInteger(0, n, OBJPROP_HIDDEN, true);
     }

public:
                     CQuantumHUD() : m_pfx("QV_HUD_"), m_x(12), m_y(20), m_w(390) {}

   void              Init(int x, int y)
     {
      m_x = x; m_y = y;
      if(!InpShowHUD) return;
      Rect("BG", 0, 0, m_w, 310, C'10,14,24', C'0,214,255');
      Rect("HD", 0, 0, m_w, 34, C'18,25,42', C'18,25,42');
      Label("TITLE", 12, 8, "◢ QUANTUM VORTEX B3 PRO v" + QV_VERSION, C'0,229,255', 11, "Segoe UI Semibold");
     }

   void              Destroy() { ObjectsDeleteAll(0, m_pfx); }

   void              Render(ENUM_QV_STATE st,
                            const string blockWhy,
                            const CMarketDataEngine &md,
                            const CTickProcessingEngine &tp,
                            const CMarketRegimeEngine &rg,
                            const CSignalEntryEngine &se,
                            const CExecutionPositionEngine &ex,
                            const CRiskPerformanceManager &rk)
     {
      if(!InpShowHUD) return;

      Label("SUB", 12, 40, StringFormat("%s | %s | Spread: %.1f pts | ATR: %.0f pts",
            _Symbol, (md.IsNetting() ? "NETTING" : "HEDGING"), md.spreadPts, md.atrPoints), C'150,168,195', 8);

      Label("REG", 12, 62, StringFormat("REGIME : %-18s | ER: %.2f | Dir: %s",
            rg.RegimeName(), rg.kaufmanER, (rg.trendDir > 0 ? "ALTA" : (rg.trendDir < 0 ? "BAIXA" : "LATERAL"))), C'0,255,156', 9);

      Label("KIN", 12, 84, StringFormat("FLUXO  : Up %.0fp | Dn %.0fp | Eff %.2f | Acc %.2f | OFI %+.2f",
            tp.metrics.upDisplacementPts, tp.metrics.dnDisplacementPts,
            tp.metrics.pathEfficiency, tp.metrics.accelRatio, tp.metrics.ofiImbalance), C'220,230,245', 8);

      Label("SCR", 12, 106, StringFormat("SCORE  : %.1f / %.1f  [%s]",
            se.lastSignal.totalScore, InpMinEntryScore, se.lastSignal.reasonCode),
            (se.lastSignal.qualified ? C'0,255,156' : C'255,184,0'), 9);

      if(ex.posState.active)
        {
         Label("POS1", 12, 136, StringFormat("POSIÇÃO: %s %.2f ctr @ %.2f | Pts: %+.1f",
               (ex.posState.direction > 0 ? "BUY" : "SELL"), ex.posState.volume,
               ex.posState.openPrice, ex.posState.profitPoints),
               (ex.posState.netMoney >= 0.0 ? C'0,255,156' : C'255,75,95'), 9);
         Label("POS2", 12, 156, StringFormat("FLUTUANTE: R$ %+.2f | MFE: %.0fp | MAE: %.0fp",
               ex.posState.netMoney, ex.posState.peakPoints, ex.posState.troughPoints), C'220,230,245', 8);
        }
      else
        {
         Label("POS1", 12, 136, "POSIÇÃO: FLAT (MONITORANDO MICROESTRUTURA)", C'130,145,170', 9);
         Label("POS2", 12, 156, "STATUS : " + (blockWhy == "" ? "PRONTO PARA DISPARO" : blockWhy), C'255,184,0', 8);
        }

      double pf = (rk.grossLossToday > 0.0 ? rk.grossProfitToday / rk.grossLossToday : (rk.grossProfitToday > 0.0 ? 99.9 : 0.0));
      double wr = (rk.tradesToday > 0 ? 100.0 * (double)rk.winsToday / (double)rk.tradesToday : 0.0);

      Label("DAY1", 12, 190, StringFormat("LUCRO HOJE: R$ %+.2f (Fechado: R$ %+.2f)",
            rk.dayTotalNet, rk.dayRealizedNet), (rk.dayTotalNet >= 0.0 ? C'0,255,156' : C'255,75,95'), 10, "Segoe UI Semibold");
      Label("DAY2", 12, 214, StringFormat("TRADES: %d (W:%d / L:%d) | WR: %.0f%% | PF: %.2f | DD: %.2f%%",
            rk.tradesToday, rk.winsToday, rk.lossesToday, wr, pf, rk.maxDrawdownPct), C'220,230,245', 8);
      Label("DAY3", 12, 236, StringFormat("META: R$ %.0f | STOP DIA: -R$ %.0f | LOTE MODO: %s",
            InpDailyProfitTarget, InpDailyMaxLoss, EnumToString(InpSizingMode)), C'130,145,170', 8);
      Label("FOOT", 12, 268, StringFormat("ZERO MARTINGALE | ZERO GRID | SL %s | CORTE R$ %.0f",
            (InpUseStopLoss ? "ATIVO" : "OFF"), InpMaxLossPerTradeMoney), C'0,214,255', 8);

      ChartRedraw(0);
     }
  };

//+------------------------------------------------------------------+
//| INSTÂNCIAS GLOBAIS E CONTROLADOR PRINCIPAL (MÓDULO 12)           |
//+------------------------------------------------------------------+
CMarketDataEngine        g_market;
CTickProcessingEngine    g_ticks;
CMarketRegimeEngine      g_regime;
CSignalEntryEngine       g_signal;
CExitEngine              g_exit;
CRiskPerformanceManager  g_risk;
CExecutionPositionEngine g_exec;
CDiagnosticLogger        g_logger;
CQuantumHUD              g_hud;

ENUM_QV_STATE            g_eaState         = STATE_QV_INIT;
string                   g_blockReason     = "";
datetime                 g_lastM1BarTime   = 0;
int                      g_tradesInBar     = 0;
long                     g_cooldownUntilMs = 0;
long                     g_lastRejectLogMs = 0;
long                     g_lastPosBeatMsc  = 0;
ulong                    g_lastHudUpdateMs = 0;
int                      g_sessStartMin    = 545;  // 09:05
int                      g_sessEndMin      = 1045; // 17:25
string                   g_pendingExitReason = "";  // motivo da saida iniciada pelo EA (logado uma unica vez)
ulong                    g_pendingExitPosId  = 0;

//+------------------------------------------------------------------+
//| Funções Auxiliares de Horário e Sessão                           |
//+------------------------------------------------------------------+
bool ParseSessionString(const string windowStr, int &startMin, int &endMin)
  {
   string parts[];
   if(StringSplit(windowStr, '-', parts) != 2) return false;
   string hm1[], hm2[];
   if(StringSplit(parts[0], ':', hm1) != 2 || StringSplit(parts[1], ':', hm2) != 2) return false;
   startMin = (int)StringToInteger(hm1[0]) * 60 + (int)StringToInteger(hm1[1]);
   endMin   = (int)StringToInteger(hm2[0]) * 60 + (int)StringToInteger(hm2[1]);
   return (startMin >= 0 && startMin < 1440 && endMin >= 0 && endMin < 1440);
  }

bool IsInsideSessionWindow()
  {
   if(!InpUseSessionWindow) return true;
   MqlDateTime dt;
   TimeToStruct(TimeTradeServer(), dt);
   int curMin = dt.hour * 60 + dt.min;
   if(g_sessStartMin <= g_sessEndMin)
      return (curMin >= g_sessStartMin && curMin < g_sessEndMin);
   return (curMin >= g_sessStartMin || curMin < g_sessEndMin);
  }

// Resultado liquido REAL de uma posicao (lucro + comissao + swap + fee de todos os deals dela)
bool RealizedNetByPositionId(ulong posId, double &net)
  {
   net = 0.0;
   if(posId == 0 || !HistorySelectByPosition(posId)) return false;
   int total = HistoryDealsTotal();
   bool any = false;
   for(int i = 0; i < total; i++)
     {
      ulong d = HistoryDealGetTicket(i);
      if(d == 0) continue;
      long dtype = HistoryDealGetInteger(d, DEAL_TYPE);
      if(dtype != DEAL_TYPE_BUY && dtype != DEAL_TYPE_SELL) continue;
      net += HistoryDealGetDouble(d, DEAL_PROFIT) + HistoryDealGetDouble(d, DEAL_COMMISSION) +
             HistoryDealGetDouble(d, DEAL_SWAP) + HistoryDealGetDouble(d, DEAL_FEE);
      any = true;
     }
   return any;
  }

bool IsEndOfDayNow()
  {
   if(!InpForceEodClose) return false;
   MqlDateTime dt;
   TimeToStruct(TimeTradeServer(), dt);
   return (dt.hour * 60 + dt.min >= InpEodCloseHour * 60 + InpEodCloseMinute);
  }

//+------------------------------------------------------------------+
//| OnInit                                                           |
//+------------------------------------------------------------------+
int OnInit()
  {
   if(InpBaseLots <= 0.0 || InpWindowMs < 100 || InpMinDisplacementPts <= 0.0)
     {
      PrintFormat("[%s] ERRO: Parametros invalidos no OnInit.", QV_PRODUCT_NAME);
      return INIT_PARAMETERS_INCORRECT;
     }

   if(!ParseSessionString(InpSessionWindow, g_sessStartMin, g_sessEndMin))
     {
      g_sessStartMin = 9 * 60 + 5;
      g_sessEndMin   = 17 * 60 + 25;
     }

   if(!g_market.Init(InpPointUnit, InpATRPeriod))
     {
      PrintFormat("[%s] ERRO: Falha ao inicializar MarketDataEngine.", QV_PRODUCT_NAME);
      return INIT_FAILED;
     }

   g_exec.Init(InpMagicNumber, InpDeviationPoints);
   g_logger.Init(InpEnableTelemetry, InpTelemetryFolder);
   g_hud.Init(InpHUD_X, InpHUD_Y);

   g_market.RefreshBarIndicators();
   g_risk.RefreshDailyStats(InpMagicNumber, 0.0, true);

   if(MQLInfoInteger(MQL_TESTER)) EventSetTimer(30); else EventSetMillisecondTimer(250);
   g_eaState = STATE_QV_SCANNING;
   PrintFormat("[%s v%s] PARAMS 03|SINAL win=%dms ticks>=%d disp=%.0f..%.0f eff>=%.2f ofi>=%.2f acc>=%.2f pull<=%.0f%% score>=%.0f sweep=%s",
               QV_PRODUCT_NAME, QV_VERSION, InpWindowMs, InpMinTicksWindow, InpMinDisplacementPts, InpMaxDisplacementPts,
               InpMinPathEfficiency, InpMinOFIRatio, InpMinAccelFactor, InpMaxInternalPullback, InpMinEntryScore,
               (InpAllowMeanRevSweep ? "S" : "N"));
   PrintFormat("[%s v%s] PARAMS 04|FILTROS erBars=%d er>=%.2f atr=%d spread<=%.1f | 05|SESSAO %s eodForce=%s %02d:%02d",
               QV_PRODUCT_NAME, QV_VERSION, InpTrendBarsM1, InpRegimeTrendER, InpATRPeriod, InpMaxSpreadPoints,
               InpSessionWindow, (InpForceEodClose ? "S" : "N"), InpEodCloseHour, InpEodCloseMinute);
   PrintFormat("[%s v%s] PARAMS 07|RISCO sizing=%s lots=%.2f max=%.2f corteR$=%.0f | 08|SL use=%s pts=%.0f | 09|ALVO tp=%.0f atrDyn=%s meta=R$%.0f hold=%ds",
               QV_PRODUCT_NAME, QV_VERSION, EnumToString(InpSizingMode), InpBaseLots, InpMaxLotsPerTrade, InpMaxLossPerTradeMoney,
               (InpUseStopLoss ? "S" : "N"), InpStopLossPoints, InpTakeProfitPoints, (InpDynamicATRStops ? "S" : "N"),
               InpDailyProfitTarget, InpMaxHoldSec);
   PrintFormat("[%s v%s] PARAMS 10|GEST trail=%s arm=%.0f min=%.0f give=%.0f%% exhaust=%s/%.0f decay=%ds | 11|LIMITES perdaDia=R$%.0f dd=%.1f%% seq=%d/%dmin",
               QV_PRODUCT_NAME, QV_VERSION, (InpUseTrailing ? "S" : "N"), InpTrailArmPoints, InpTrailMinDistPoints, InpTrailGivebackPct,
               (InpUseKinematicExhaust ? "S" : "N"), InpExhaustMinProfitPts, InpTimeDecaySec,
               InpDailyMaxLoss, InpMaxDrawdownPct, InpMaxConsecLosses, InpLossPauseMinutes);
   PrintFormat("[%s v%s] Inicializado com sucesso em %s (PointUnit=%.5f | Modo=%s).",
               QV_PRODUCT_NAME, QV_VERSION, _Symbol, g_market.PointUnit(),
               (g_market.IsNetting() ? "NETTING" : "HEDGING"));
   return INIT_SUCCEEDED;
  }

//+------------------------------------------------------------------+
//| OnDeinit                                                         |
//+------------------------------------------------------------------+
void OnDeinit(const int reason)
  {
   EventKillTimer();
   g_hud.Destroy();
   g_market.Deinit();
   Comment("");
  }

//+------------------------------------------------------------------+
//| OnTick - Processamento Crítico em Tempo Real                     |
//+------------------------------------------------------------------+
void OnTick()
  {
   if(!g_market.OnNewTick()) return;

   // 1. Verificação de Nova Barra M1 e Indicadores de Contexto
   datetime barTime = iTime(_Symbol, PERIOD_M1, 0);
   if(barTime > 0 && barTime != g_lastM1BarTime)
     {
      g_lastM1BarTime = barTime;
      g_tradesInBar   = 0;
      g_market.RefreshBarIndicators();
      g_regime.Evaluate(g_market.PointUnit(), g_market.atrPoints, g_market.currTick.bid, InpTrendBarsM1, InpRegimeTrendER);
     }

   // 2. Processamento Cinemático de Ticks e OFI
   g_ticks.PushTick(g_market.currTick, g_market.PointUnit(), InpWindowMs, InpMinTicksWindow);

   // 3. Sincronização de Posições e Registro de Fechamentos
   bool justClosed = false;
   SPositionState closedSnap;
   bool hasPos = g_exec.SyncPosition(g_market, justClosed, closedSnap);

   if(justClosed)
     {
      long holdMs = MathMax((long)0, g_market.currTick.time_msc - closedSnap.openTimeMsc);
      double realNet = 0.0;
      if(RealizedNetByPositionId(closedSnap.posId, realNet))
         closedSnap.netMoney = realNet;          // resultado real (com comissao/fees), nao a estimativa flutuante
      string closeWhy = (closedSnap.posId != 0 && closedSnap.posId == g_pendingExitPosId && g_pendingExitReason != ""
                         ? g_pendingExitReason : "BROKER_TP_OU_EXTERNO");
      g_pendingExitReason = "";
      g_pendingExitPosId  = 0;
      g_risk.RegisterClosedTradeResult(closedSnap.netMoney);
      g_risk.RefreshDailyStats(InpMagicNumber, 0.0, true);
      g_logger.LogTradeClosed(closedSnap, closeWhy, holdMs);
      g_cooldownUntilMs = g_market.currTick.time_msc + InpCooldownMs;
     }

   g_risk.RefreshDailyStats(InpMagicNumber, (hasPos ? g_exec.posState.netMoney : 0.0));

   // 4. Gestão de Saída Dinâmica se Houver Posição Aberta
   bool eodNow   = IsEndOfDayNow();
   bool dailyLim = (g_risk.dailyGoalLocked || g_risk.dailyLossLocked);

   if(hasPos)
     {
      g_eaState     = STATE_QV_IN_POSITION;
      g_blockReason = "EM_POSICAO";
      string exitWhy = "";
      // Telemetria de exposicao aberta (1x por minuto de relogio do servidor)
      if(g_market.currTick.time_msc - g_lastPosBeatMsc >= 60000)
        {
         g_lastPosBeatMsc = g_market.currTick.time_msc;
         PrintFormat("[%s] POSICAO ABERTA | #%I64u %s %.2f | pts=%+.1f pico=%+.1f vale=%+.1f | R$ %+.2f | alvo=%.0f | hold=%ds | bid=%.0f ask=%.0f",
                     QV_PRODUCT_NAME, g_exec.posState.ticket, (g_exec.posState.direction > 0 ? "BUY" : "SELL"),
                     g_exec.posState.volume, g_exec.posState.profitPoints, g_exec.posState.peakPoints,
                     g_exec.posState.troughPoints, g_exec.posState.netMoney, g_exec.posState.tpPts,
                     (int)((g_market.currTick.time_msc - g_exec.posState.openTimeMsc) / 1000),
                     g_market.currTick.bid, g_market.currTick.ask);
        }
      if(g_exit.ShouldClosePosition(g_exec.posState, g_market, g_ticks, eodNow, dailyLim, exitWhy))
        {
         SPositionState snapBefore = g_exec.posState;
         if(g_exec.CloseActivePosition(g_market, exitWhy))
           {
            // O log do fechamento sai uma unica vez, no proximo SyncPosition (com resultado real)
            g_pendingExitReason = exitWhy;
            g_pendingExitPosId  = snapBefore.posId;
            g_cooldownUntilMs = g_market.currTick.time_msc + InpCooldownMs;
           }
        }
      return;
     }

   // 5. Verificação de Filtros de Estado e Proteções de Risco
   g_blockReason = "";
   if(eodNow || !IsInsideSessionWindow())
     {
      g_eaState     = STATE_QV_BLOCK_SESSION;
      g_blockReason = "FORA_DA_JANELA_OPERACIONAL";
      return;
     }
   if(dailyLim)
     {
      g_eaState     = STATE_QV_BLOCK_DAILY;
      g_blockReason = (g_risk.dailyGoalLocked ? "META_DIARIA_ATINGIDA" : "STOP_DIARIO_ATINGIDO");
      return;
     }
   if(InpMaxConsecLosses > 0 && TimeTradeServer() < g_risk.pauseUntilTime)
     {
      g_eaState     = STATE_QV_BLOCK_STREAK;
      g_blockReason = "PAUSA_SEQUENCIA_PERDAS";
      return;
     }
   if(g_market.currTick.time_msc < g_cooldownUntilMs)
     {
      g_eaState     = STATE_QV_COOLDOWN;
      g_blockReason = "COOLDOWN_ATIVO";
      return;
     }
   if(g_tradesInBar >= InpMaxTradesPerBar)
     {
      g_eaState     = STATE_QV_COOLDOWN;
      g_blockReason = "LIMITE_TRADES_VELA_M1";
      return;
     }
   if(g_market.spreadPts > InpMaxSpreadPoints)
     {
      g_eaState     = STATE_QV_BLOCK_SPREAD;
      g_blockReason = "SPREAD_ACIMA_DO_LIMITE";
      return;
     }

   // 6. Inteligência de Entrada e Execução
   g_eaState = STATE_QV_SCANNING;
   if(g_signal.EvaluateOpportunity(g_market, g_ticks, g_regime))
     {
      double vol = g_risk.CalculatePositionSize(g_market, g_signal.lastSignal, g_regime.currentRegime);
      uint   retcode = 0;
      ulong  latUs   = 0;
      if(g_exec.ExecuteEntry(g_market, g_signal.lastSignal, vol, g_regime.currentRegime, retcode, latUs))
        {
         g_tradesInBar++;
         g_cooldownUntilMs = g_market.currTick.time_msc + InpCooldownMs;
         g_logger.LogSignalEvent("ENTRY_EXECUTED", g_signal.lastSignal, g_ticks.metrics, g_regime, g_market.spreadPts);
        }
      else
        {
         g_cooldownUntilMs = g_market.currTick.time_msc + 1000;
         g_logger.LogSignalEvent("ENTRY_REJECTED_BROKER_" + IntegerToString((int)retcode),
                                 g_signal.lastSignal, g_ticks.metrics, g_regime, g_market.spreadPts);
        }
     }
   else
     {
      // Log amostrado de oportunidades rejeitadas com deslocamento relevante
      if((g_ticks.metrics.upDisplacementPts >= InpMinDisplacementPts ||
          g_ticks.metrics.dnDisplacementPts >= InpMinDisplacementPts) &&
         g_market.currTick.time_msc - g_lastRejectLogMs >= 1000)
        {
         g_lastRejectLogMs = g_market.currTick.time_msc;
         g_logger.LogSignalEvent("REJECTED", g_signal.lastSignal, g_ticks.metrics, g_regime, g_market.spreadPts);
        }
     }
  }

//+------------------------------------------------------------------+
//| OnTimer - Atualização de Painel e Contexto                       |
//+------------------------------------------------------------------+
void OnTimer()
  {
   ulong nowMs = GetTickCount64();
   if(nowMs - g_lastHudUpdateMs >= 250)
     {
      g_lastHudUpdateMs = nowMs;
      g_regime.Evaluate(g_market.PointUnit(), g_market.atrPoints, g_market.currTick.bid, InpTrendBarsM1, InpRegimeTrendER);
      g_hud.Render(g_eaState, g_blockReason, g_market, g_ticks, g_regime, g_signal, g_exec, g_risk);
     }
  }

//+------------------------------------------------------------------+
//| OnTradeTransaction                                               |
//+------------------------------------------------------------------+
void OnTradeTransaction(const MqlTradeTransaction &trans,
                        const MqlTradeRequest &request,
                        const MqlTradeResult &result)
  {
   if(trans.symbol != "" && trans.symbol != _Symbol) return;
   if(trans.type == TRADE_TRANSACTION_DEAL_ADD)
      g_risk.RefreshDailyStats(InpMagicNumber, (g_exec.posState.active ? g_exec.posState.netMoney : 0.0), true);
  }
//+------------------------------------------------------------------+