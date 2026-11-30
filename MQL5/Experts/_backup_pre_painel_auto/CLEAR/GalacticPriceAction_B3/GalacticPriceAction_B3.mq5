//+------------------------------------------------------------------+
//|                                          GalacticPriceAction.mq5 |
//|  Galactic Price Action v5.01 | adaptado para B3 (WIN/WDO)        |
//|  Liquidity Sweep + FVG + Bounce (score) | HUD | Telemetria total |
//+------------------------------------------------------------------+
#property copyright "Galactic Price Action"
#property version   "5.01"
#property description "Price Action + Liquidez | 3 modos com score | HUD futurista | Telemetria total por execucao"

#include <Trade\Trade.mqh>
#include <Canvas\Canvas.mqh>
#include <LZ/LZB3Eod.mqh>

#define GPA_VERSION "5.01-B3"

enum ENUM_TRAILING_MODE   { TRAIL_OFF = 0, TRAIL_MONEY_HWM = 1, TRAIL_POINTS = 2 };   // Desligado | Dinheiro (HWM por faixas) | Pontos
enum ENUM_NEWS_IMPORTANCE { NEWS_LOW = 0, NEWS_MODERATE = 1, NEWS_HIGH = 2 };
enum ENUM_SL_MODE         { SL_STRUCTURE = 0, SL_MONEY = 1, SL_NONE = 2 };
enum ENUM_TP_MODE         { TP_R_MULTIPLE = 0, TP_MONEY = 1, TP_NONE = 2, TP_POINTS = 3 };
enum ENUM_TREND_MODE      { TREND_OFF = 0, TREND_SOFT = 1, TREND_STRICT = 2 };
enum ENUM_PANEL_THEME     { THEME_CYBER = 0, THEME_MATRIX = 1, THEME_SOLAR = 2, THEME_ICE = 3 };

//+------------------------------------------------------------------+
//| Inputs                                                           |
//+------------------------------------------------------------------+
input group "=== 00 B3 / CONTRATOS ==="
input int      InpLots                  = 1;          // QUANTIDADE DE CONTRATOS por entrada (inteiro: 1, 2, 20...)
input string   InpAllowedSymbols        = "WIN,WDO";  // Prefixos permitidos (virgula): WINZ26, WIN$N, WDOX26...

input group "=== Geral ==="
input int      InpMagicNumber           = 26110202;   // Magic (use UM por instancia/grafico)
input bool     InpUseRiskPercent        = false;      // Lote por % de risco (SL estrutural)
input double   InpRiskPercent           = 1.0;
input int      InpMaxPositions          = 1;          // Max posicoes simultaneas deste EA/simbolo
input int      InpMaxTradesPerDay       = 30;         // 0 = ilimitado
input int      InpCooldownAfterLossMin  = 3;          // Pausa apos perda (min)
input int      InpCooldownAfterTradeMin = 1;          // Pausa apos qualquer entrada (min)
input int      InpSlippagePoints        = 20;

input group "=== Stop Loss ==="
input ENUM_SL_MODE InpSLMode            = SL_NONE;    // PADRAO B3: SEM stop loss. Estrutura / Dinheiro so se ligado de proposito
input double   InpSLBufferATR           = 0.25;       // Folga alem do extremo (x ATR M1)
input double   InpMinSL_ATR             = 1.2;        // SL minimo (x ATR M1)
input double   InpMaxSL_ATR             = 4.5;        // SL maximo (x ATR M1) - acima disso NAO entra
input double   InpStopLossMoney         = 15.0;       // Usado em SL_MONEY
input double   InpMaxRiskMoneyPerTrade  = 0.0;        // 0 = desligado

input group "=== Take Profit ==="
input ENUM_TP_MODE InpTPMode            = TP_POINTS;  // Pontos (padrao B3) / R / Dinheiro / Nenhum
input int      InpTakePointsB3          = 120;        // TP_POINTS: alvo em pontos (WIN: 1 ponto = R$ 0,20/contrato)
input double   InpTP_R                  = 1.5;        // TP = R x distancia do SL
input double   InpTakeProfitMoney       = 20.0;       // R$ - usado em TP_MONEY (e quando TP_R sem SL)

input group "=== Metas e Limites Diarios (SOMENTE realizado/fechado deste EA: simbolo + magic) ==="
input double   InpDailyProfitTarget     = 200.0;
input double   InpDailyLossLimit        = 100.0;
input bool     InpCloseAllOnDailyLimit  = true;

input group "=== Break-even ==="
input bool     InpUseBreakEven          = false;      // exige SL com risco definido (R); desligado sem SL
input double   InpBreakEvenTriggerR     = 0.8;        // Move SL p/ entrada ao atingir X R
input double   InpBreakEvenOffsetMoney  = 0.2;        // Folga alem da entrada ($)

input group "=== Trailing (dinheiro HWM por faixas ou pontos) ==="
input ENUM_TRAILING_MODE InpTrailingMode = TRAIL_POINTS; // Desligado | Dinheiro (HWM por faixas) | Pontos (distancia fixa)
input bool     InpTrailRemoveTP         = false;      // Ao ativar trailing, remove TP
input double   InpTrailingStartMoney    = 5.0;        // DINHEIRO: ativa com lucro de ($)
input string   InpTrailTiers            = "5:60;10:60;20:50;50:40;100:35;200:30"; // DINHEIRO: faixas "lucro maximo $ : distancia %" (distancia = % do lucro maximo que pode devolver)
input int      InpTrailStartPoints      = 80;         // PONTOS: ativa com lucro de (pontos)
input int      InpTrailDistancePoints   = 40;         // PONTOS: distancia do preco ao stop (pontos)
input int      InpTrailStepPoints       = 10;         // Passo minimo para mover o stop (pontos)

input group "=== Runner (parcial) ==="
input bool     InpUseRunner             = false;
input double   InpRunnerActivationMoney = 8.0;
input double   InpRunnerClosePercent    = 50.0;

input group "=== Filtros de Mercado ==="
input int      InpMaxSpreadPoints       = 30;
input double   InpMaxSpreadATR          = 0.30;       // Spread max = X * ATR M1 (0 = off)
input int      InpMinATRM1Points        = 40;         // Mercado morto abaixo disso (pts)

input group "=== Filtro de Tendencia (canal M5) ==="
input ENUM_TREND_MODE InpTrendMode      = TREND_SOFT; // OFF / SOFT (pontua) / STRICT (veta)
input int      InpCounterTrendPenalty   = 15;
input double   InpMinR2                 = 0.40;       // So no STRICT
input int      InpMinChannelScore       = 45;         // So no STRICT

input group "=== Filtro de Noticias ==="
input bool     InpUseNewsFilter         = false;      // calendario MT5 nao cobre B3
input ENUM_NEWS_IMPORTANCE InpNewsImportance = NEWS_HIGH;
input int      InpNewsMinutesBefore     = 15;
input int      InpNewsMinutesAfter      = 15;

input group "=== Sessao e Horario (hora do servidor) ==="
input bool     InpUseSessionDays        = true;
input bool     InpTradeMonday           = true;
input bool     InpTradeTuesday          = true;
input bool     InpTradeWednesday        = true;
input bool     InpTradeThursday         = true;
input bool     InpTradeFriday           = true;
input bool     InpUseTimeFilter         = true;
input string   InpTradeStartTime        = "09:15";
input string   InpTradeEndTime          = "17:00";

input group "=== Modos de Entrada (todos avaliados, vence o maior score) ==="
input bool     InpUseModeA_SweepRev     = true;       // A - Sweep + Reversao
input bool     InpUseModeB_FVGRej       = true;       // B - Rejeicao em FVG
input bool     InpUseModeC_LiqBounce    = true;       // C - Bounce em Liquidez
input int      InpMinEntryScore         = 55;         // Score minimo (0-100) para entrar

input group "=== Parametros dos Modos ==="
input int      InpModeA_LookbackBars    = 6;          // A - barras M1 para achar o sweep
input int      InpModeA_BreakPoints     = 10;         // A - rompimento minimo (pts, piso)
input double   InpModeA_BreakATR        = 0.08;       // A - rompimento minimo (x ATR M1)
input int      InpModeB_MinFVGScore     = 45;         // B - score minimo do FVG
input int      InpModeC_MinLiqScore     = 50;         // C - score minimo da liquidez
input int      InpModeC_ProximityPts    = 30;         // C - distancia minima (pts, piso)
input double   InpModeC_ProximityATR    = 0.60;       // C - distancia (x ATR M1)

input group "=== Estrutura M5 ==="
input int      InpLiquidityLookback     = 60;         // Barras M5 p/ topos e fundos (5h)
input int      InpSwingStrength         = 2;          // Barras de cada lado do swing
input int      InpEqualTolPoints        = 15;         // Tolerancia p/ topos/fundos iguais (pts, piso)
input double   InpEqualTolATR           = 0.10;       // Tolerancia (x ATR M5)
input int      InpFVGMinSizePoints      = 30;
input double   InpFVGMinATR             = 0.12;
input int      InpFVGLookback           = 40;
input int      InpChannelPeriod         = 60;
input double   InpChannelDeviation      = 2.0;

input group "=== Visual no Grafico ==="
input bool     InpUseHeatmap            = true;
input int      InpMaxLiquidityDraw      = 5;
input int      InpMinScoreToDraw        = 40;
input int      InpFVGAlpha              = 40;
input bool     InpFVGFilled             = true;
input int      InpLiquidityExtendBars   = 30;
input bool     InpShowLiquidity         = true;
input bool     InpShowChannel           = true;
input bool     InpShowFVG               = true;
input color    InpBuyArrowColor         = clrLime;
input color    InpSellArrowColor        = clrTomato;

input group "=== Painel HUD ==="
input bool     InpShowPanel             = true;
input ENUM_PANEL_THEME InpPanelTheme    = THEME_CYBER;
input int      InpPanelX                = 20;
input int      InpPanelY                = 24;
input bool     InpPanelStartMinimized   = false;
input int      InpPanelOpacity          = 235;        // 120-255
input int      InpPanelUpdateMs         = 250;

input group "=== Telemetria (uma pasta por execucao, CSV separados, nunca sobrescreve) ==="
input bool     InpTelemetryEnabled      = true;
input bool     InpTEL_UseCommonFolder   = false;      // true = pasta Common\Files (facil no Tester)
input int      InpTEL_MaxFileMB         = 20;         // Rotaciona PART### ao passar disso
input int      InpTEL_FlushMs           = 500;
input bool     InpTEL_Ticks             = true;       // Cada tick
input int      InpTEL_TickMinMs         = 0;          // 0 = todo tick
input bool     InpTEL_Candle            = true;
input bool     InpTEL_MarketState       = true;
input bool     InpTEL_Zones             = true;
input bool     InpTEL_SignalDecisions   = true;
input bool     InpTEL_SignalDetail      = true;
input bool     InpTEL_Risk              = true;
input bool     InpTEL_Execution         = true;
input bool     InpTEL_TradeLifecycle    = true;
input bool     InpTEL_PositionTrack     = true;
input bool     InpTEL_UI                = true;
input bool     InpTEL_ChartEvents       = true;
input bool     InpTEL_Diagnostic        = true;

//+------------------------------------------------------------------+
//| Estruturas                                                       |
//+------------------------------------------------------------------+
struct Level
  {
   double   price;
   datetime time;
   bool     isHigh;
   int      touches;
   int      age;
   int      baseScore;
   int      score;
   bool     swept;
   double   distATR;
   double   volRatio;
  };

struct FvgZone
  {
   double   top;
   double   bottom;
   datetime time;
   bool     bull;
   double   sizePts;
   double   fill;
   int      score;
   int      age;
  };

struct ChannelInfo
  {
   bool     valid;
   double   midStart, midEnd, upStart, upEnd, dnStart, dnEnd;
   datetime tStart, tEnd;
   double   slope, slopeATR, r2, widthPts, pos;
   int      score;
   int      trendDir;
  };

struct Cand
  {
   bool     valid;
   int      state;      // -1 OFF, 0 MISS, 1 ARMED, 2 HIT
   int      dir;
   string   mode;
   double   score;
   double   refLevel;
   double   slRef;
   datetime evtTime;
   double   levelScore;
   string   note;
  };

struct PosTrack
  {
   ulong    ticket;
   datetime openTime;
   int      type;
   double   openPrice;
   double   vol0;
   double   riskDist;
   string   mode;
   double   entryScore;
   double   mfe;
   double   mae;
   bool     beDone;
   bool     trailOn;
   bool     runnerDone;
   uint     lastModMs;
  };

struct Gates
  {
   bool     session, timeOk, news, spread, vol, pos, day, cool, trade;
   string   tradeWhy;
  };

struct Theme
  {
   color    bg1, bg2, accent, accent2, good, bad, warn, text, dim, line;
  };

//+------------------------------------------------------------------+
//| Globais                                                          |
//+------------------------------------------------------------------+
CTrade         trade;
CCanvas        canvas;
Theme          th;

int            hAtrM1 = INVALID_HANDLE;
int            hAtrM5 = INVALID_HANDLE;
double         gAtrM1 = 0, gAtrM5 = 0;
datetime       gLastM1 = 0, gLastM5 = 0;
ulong          gT0 = 0;
long           gSeq = 0;
long           gEvalID = 0;
ulong          gTicks = 0;
uint           gTickRateStamp = 0;
ulong          gTickRateCount = 0;
double         gTickRate = 0;
uint           gLastTickLogMs = 0;
uint           gLastTimerMs = 0;
uint           gLastPanelMs = 0;
uint           gLastPosLogMs = 0;
int            gLastLatencyMs = 0;
int            gFill = 0;             // 0 FOK, 1 IOC, 2 RETURN

string         gRunID = "", gInstanceID = "", gStrategyHash = "", gTelemetryHash = "";
string         gSymClean = "", gRunDir = "";

bool           gPaused = false;
bool           gShowLiq = true, gShowChan = true, gShowFvg = true;
bool           gVisualDirty = true;

// Dia
datetime       gDayStart = 0;
double         gDayRealized = 0, gDayFloat = 0;
int            gDayTrades = 0, gDayWins = 0, gDayLosses = 0;
bool           gDayLocked = false;
string         gDayLockReason = "";
datetime       gLastLossTime = 0, gLastTradeTime = 0;

// Estrutura
Level          gHighs[];
Level          gLows[];
FvgZone        gFvgs[];
ChannelInfo    gCh;
MqlRates       gM1[];
int            gM1n = 0;
double         gM1AvgVol = 0;

// Sinais
Gates          gG;
string         gLastDecision = "-", gLastReason = "-", gLastMode = "-";
double         gLastScore = 0;
int            gLastDir = 0;
string         gModeState[3];
double         gModeBuy[3], gModeSell[3];
string         gModeNote[3];
datetime       gKeySweepBuy = 0, gKeySweepSell = 0, gKeyFvgBuy = 0, gKeyFvgSell = 0;

// Posicoes
PosTrack       gTrk[];

// Noticias
datetime       gNewsTime[];
string         gNewsName[];
datetime       gNewsLoad = 0;
string         gNewsActiveName = "";

// Historico p/ sparkline
double         gPnlHist[120];
int            gPnlN = 0;

// Ticker do painel
string         gTicker = "Sistema iniciando...";

//+------------------------------------------------------------------+
//| Telemetria - estado                                              |
//+------------------------------------------------------------------+
#define TEL_ROOT     "GPA_Telemetry"
#define TEL_SCHEMA   "S3000"
#define TEL_NFAM     14
#define F_CONFIG     0
#define F_TICK       1
#define F_CANDLE     2
#define F_MARKET     3
#define F_ZONE       4
#define F_SIGNAL     5
#define F_SIGDET     6
#define F_RISK       7
#define F_EXEC       8
#define F_LIFE       9
#define F_POS        10
#define F_UI         11
#define F_CHART      12
#define F_DIAG       13

string gFamName[TEL_NFAM] = {"RUN_CONFIG","TICK_STREAM","CANDLE_SNAPSHOT","MARKET_STATE","ZONES",
                             "SIGNAL_DECISIONS","SIGNAL_DETAIL","RISK_STATE","EXECUTION",
                             "TRADE_LIFECYCLE","POSITION_TRACK","UI_EVENTS","CHART_EVENTS","DIAGNOSTIC"};
int    gTelH[TEL_NFAM];
long   gTelRows[TEL_NFAM];
long   gTelBytes[TEL_NFAM];
int    gTelPart[TEL_NFAM];
string gTelBuf[TEL_NFAM];
int    gTelBufN[TEL_NFAM];
uint   gTelLastFlush[TEL_NFAM];
long   gTelFamSeq[TEL_NFAM];
string gTelDate[TEL_NFAM];
bool   gTelOn[TEL_NFAM];
int    gTelFlag = 0;
long   gTelMaxBytes = 20971520;

//+------------------------------------------------------------------+
//| Utilidades                                                       |
//+------------------------------------------------------------------+
uint AR(color c, int a)
  {
   if(a < 0) a = 0;
   if(a > 255) a = 255;
   return ColorToARGB(c, (uchar)a);
  }

double Clamp01(double v)
  {
   if(v < 0) return 0;
   if(v > 1) return 1;
   return v;
  }

color LerpColor(color c1, color c2, double t)
  {
   t = Clamp01(t);
   int r1 = (int)(c1 & 0xFF), g1 = (int)((c1 >> 8) & 0xFF), b1 = (int)((c1 >> 16) & 0xFF);
   int r2 = (int)(c2 & 0xFF), g2 = (int)((c2 >> 8) & 0xFF), b2 = (int)((c2 >> 16) & 0xFF);
   int r = (int)MathRound(r1 + (r2 - r1) * t);
   int g = (int)MathRound(g1 + (g2 - g1) * t);
   int b = (int)MathRound(b1 + (b2 - b1) * t);
   return (color)((b << 16) | (g << 8) | r);
  }

string SymClean()
  {
   string s = _Symbol;
   StringReplace(s, ".", "_"); StringReplace(s, "#", "_"); StringReplace(s, " ", "_");
   StringReplace(s, "\\", "_"); StringReplace(s, "/", "_");
   return s;
  }

string TimeStr(datetime t) { return TimeToString(t, TIME_DATE | TIME_SECONDS); }
string DS(double v, int dg = 2) { return DoubleToString(v, dg); }
string IS(long v) { return IntegerToString(v); }
string BS(bool v) { return v ? "1" : "0"; }

string SafeStr(string s)
  {
   StringReplace(s, ";", ",");
   StringReplace(s, "\r", " ");
   StringReplace(s, "\n", " ");
   StringReplace(s, "\"", "'");
   return s;
  }

string Trunc(string s, int n)
  {
   if(StringLen(s) <= n) return s;
   return StringSubstr(s, 0, MathMax(0, n - 2)) + "..";
  }

string MoneyStr(double v)
  {
   string sg = (v >= 0) ? "+" : "-";
   return sg + "$" + DoubleToString(MathAbs(v), 2);
  }

double MoneyPerPoint(double vol)
  {
   double tv = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE);
   double ts = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   if(ts <= 0 || tv <= 0) return 0;
   return tv * (_Point / ts) * vol;
  }

double MoneyToPriceDist(double money, double vol)
  {
   double mpp = MoneyPerPoint(vol);
   if(mpp <= 0) return 0;
   return money / mpp * _Point;
  }

double NormalizeLots(double v)
  {
   double step = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
   double mn   = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
   double mx   = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
   if(step <= 0) step = 0.01;
   v = MathFloor(v / step + 1e-9) * step;
   if(v < mn) v = mn;
   if(v > mx) v = mx;
   int dg = (int)MathMax(0, MathCeil(-MathLog10(step) - 1e-9));
   return NormalizeDouble(v, dg);
  }


//+------------------------------------------------------------------+
//| B3: simbolo permitido e preco no tick size                        |
//+------------------------------------------------------------------+
bool B3_IsAllowedSymbol(const string allowed)
  {
   string list[];
   int n = StringSplit(allowed, ',', list);

   for(int i = 0; i < n; i++)
     {
      string p = list[i];
      StringTrimLeft(p);
      StringTrimRight(p);

      if(p != "" && StringFind(_Symbol, p) == 0)
         return true;
     }

   return false;
  }

double B3_NormTick(const double price)
  {
   double tk = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);

   if(tk <= 0)
      return NormalizeDouble(price, _Digits);

   return NormalizeDouble(MathRound(price / tk) * tk, _Digits);
  }

int ParseHM(string s)
  {
   string p[];
   if(StringSplit(s, ':', p) != 2) return -1;
   int h = (int)StringToInteger(p[0]), m = (int)StringToInteger(p[1]);
   if(h < 0 || h > 23 || m < 0 || m > 59) return -1;
   return h * 60 + m;
  }

datetime DayStartOf(datetime t) { return t - (t % 86400); }

//+------------------------------------------------------------------+
//| TELEMETRIA - nucleo                                              |
//+------------------------------------------------------------------+
string TEL_Hash(string s)
  {
   ulong h = 1469598103934665603;
   for(int i = 0; i < StringLen(s); i++) { h ^= (ulong)StringGetCharacter(s, i); h *= 1099511628211; }
   return StringFormat("%I64X", h);
  }

string TEL_Cols(int f)
  {
   switch(f)
     {
      case F_CONFIG: return "Key;Value";
      case F_TICK:   return "TimeMsc;Bid;Ask;Last;SpreadPts;TickVol;TickFlags;Positions;FloatPnL;DayPnL;ATR_M1;Status";
      case F_CANDLE: return "TF;BarTime;Open;High;Low;Close;Dir;RangePts;BodyPts;UpperWickPts;LowerWickPts;BodyPct;ClosePos;TickVolume;RelVolume;ATR;SpreadPts;BarClosed;FutureDataUsed";
      case F_MARKET: return "Trigger;BarTime;Bid;Ask;SpreadPts;ATR_M1_Pts;ATR_M5_Pts;ChScore;ChR2;ChSlopeATR;ChPos;TrendDir;BSL_Price;BSL_Score;SSL_Price;SSL_Score;NLevelsH;NLevelsL;NFVG;BestFVG_Score;SessionOK;TimeOK;NewsOK;SpreadOK;VolOK;PosOK;DayOK;CoolOK;TradeEnvOK;Positions;FloatPnL;DayRealized;Balance;Equity";
      case F_ZONE:   return "Trigger;Kind;Idx;Price;Top;Bottom;ZoneTime;Score;Touches;AgeBars;Swept;DistATR;Extra";
      case F_SIGNAL: return "SignalEvalID;BarTime;Dir;EntryMode;FinalScore;MinScore;SessionGate;TimeGate;NewsGate;SpreadGate;VolGate;PositionGate;DayGate;CooldownGate;TradeEnvGate;ModeA;ModeB;ModeC;TrendDir;FinalDecision;PrimaryReason;Zones;Scores";
      case F_SIGDET: return "SignalEvalID;BarTime;Mode;Side;State;RefPrice;LevelScore;BaseScore;FinalScore;Note";
      case F_RISK:   return "Trigger;Dir;Lots;RiskPct;SL_Points;TP_Points;RiskMoney;Balance;Equity;Margin;FreeMargin;MarginLevel;SpreadPts;ATR_M1_Pts;DayRealized;DayFloat;DayTarget;DayLimit;DayTrades;DayLocked";
      case F_EXEC:   return "Stage;Direction;Mode;Lots;ReqPrice;SL;TP;DeviationPts;Retcode;RetcodeText;Comment;OrderTicket;DealTicket;PositionTicket;FillPrice;SlippagePts;LatencyMs;Attempt;Success";
      case F_LIFE:   return "Ticket;Event;Type;Lots;OpenPrice;ClosePrice;SL;TP;Profit;Commission;Swap;Fee;NetProfit;Reason;DurationSec;MFE_Money;MAE_Money;Mode;Comment";
      case F_POS:    return "Ticket;Type;Lots;OpenPrice;Price;SL;TP;Profit;MFE;MAE;AgeSec;DistToSL_Pts;DistToTP_Pts;BE_Done;Trail_On";
      case F_UI:     return "Event;Target;Value;X;Y;Detail";
      case F_CHART:  return "EventID;Lparam;Dparam;Sparam;Detail";
      case F_DIAG:   return "Level;Code;Message;Context";
     }
   return "Data";
  }

void TEL_Manifest(int f, string fname)
  {
   string mf = gRunDir + "MANIFEST.csv";
   bool isNew = !FileIsExist(mf, gTelFlag);
   int h = FileOpen(mf, FILE_READ | FILE_WRITE | FILE_TXT | FILE_ANSI | FILE_SHARE_READ | FILE_SHARE_WRITE | gTelFlag);
   if(h == INVALID_HANDLE) return;
   FileSeek(h, 0, SEEK_END);
   if(isNew) FileWriteString(h, "TS_Server;Family;Part;File\r\n");
   FileWriteString(h, TimeStr(TimeCurrent()) + ";" + gFamName[f] + ";" + IS(gTelPart[f]) + ";" + fname + "\r\n");
   FileClose(h);
  }

string TEL_DateStr()
  {
   string d = TimeToString(TimeCurrent(), TIME_DATE);
   StringReplace(d, ".", "");
   return d;
  }

bool TEL_OpenPart(int f)
  {
   if(gTelH[f] != INVALID_HANDLE) { FileClose(gTelH[f]); gTelH[f] = INVALID_HANDLE; }
   string date = TEL_DateStr();
   string name = "";
   for(int tries = 0; tries < 2000; tries++)
     {
      gTelPart[f]++;
      name = gRunDir + "GPA_" + gFamName[f] + "_" + TEL_SCHEMA + "_" + date + "_" + gSymClean + "_M1_" +
             gStrategyHash + "_PART" + StringFormat("%03d", gTelPart[f]) + ".csv";
      if(!FileIsExist(name, gTelFlag)) break;      // nunca reaproveita/sobrescreve arquivo existente
     }
   int h = FileOpen(name, FILE_READ | FILE_WRITE | FILE_TXT | FILE_ANSI | FILE_SHARE_READ | FILE_SHARE_WRITE | gTelFlag);
   if(h == INVALID_HANDLE)
     {
      Print("GPA TEL: falha ao abrir ", name, " err=", GetLastError());
      return false;
     }
   FileSeek(h, 0, SEEK_END);
   string hdr = "Seq;FamSeq;TS_UTC;TS_Server;MonoMs;Symbol;Magic;" + TEL_Cols(f) + "\r\n";
   FileWriteString(h, hdr);
   FileFlush(h);
   gTelH[f] = h;
   gTelBytes[f] = StringLen(hdr);
   gTelDate[f] = date;
   TEL_Manifest(f, name);
   return true;
  }

void TEL_Flush(int f)
  {
   if(!gTelOn[f] || gTelBufN[f] == 0) return;
   if(gTelH[f] == INVALID_HANDLE)
     {
      if(!TEL_OpenPart(f))
        {
         if(StringLen(gTelBuf[f]) > 4000000) { gTelBuf[f] = ""; gTelBufN[f] = 0; }
         return;
        }
     }
   else if(gTelBytes[f] >= gTelMaxBytes || gTelDate[f] != TEL_DateStr())
     {
      if(!TEL_OpenPart(f)) return;
     }
   uint w = FileWriteString(gTelH[f], gTelBuf[f]);
   if(w == 0)
     {
      FileClose(gTelH[f]); gTelH[f] = INVALID_HANDLE;   // reabre na proxima tentativa; buffer preservado
      return;
     }
   FileFlush(gTelH[f]);
   gTelBytes[f] += StringLen(gTelBuf[f]);
   gTelRows[f]  += gTelBufN[f];
   gTelBuf[f] = ""; gTelBufN[f] = 0;
   gTelLastFlush[f] = GetTickCount();
  }

void TEL_FlushAll(bool force)
  {
   uint now = GetTickCount();
   for(int f = 0; f < TEL_NFAM; f++)
     {
      if(!gTelOn[f] || gTelBufN[f] == 0) continue;
      if(force || (now - gTelLastFlush[f]) >= (uint)InpTEL_FlushMs) TEL_Flush(f);
     }
  }

string TEL_Prefix(int f)
  {
   gSeq++; gTelFamSeq[f]++;
   return IS(gSeq) + ";" + IS(gTelFamSeq[f]) + ";" + TimeStr(TimeGMT()) + ";" + TimeStr(TimeCurrent()) + ";" +
          IS((long)(GetTickCount64() - gT0)) + ";" + gSymClean + ";" + IS(InpMagicNumber) + ";";
  }

void TEL_Emit(int f, string body)
  {
   if(!gTelOn[f]) return;
   gTelBuf[f] += TEL_Prefix(f) + body + "\r\n";
   gTelBufN[f]++;
   if(f != F_TICK || gTelBufN[f] >= 48) TEL_Flush(f);
  }

void TEL_Diag(string level, string code, string msg, string ctx = "")
  {
   TEL_Emit(F_DIAG, level + ";" + SafeStr(code) + ";" + SafeStr(msg) + ";" + SafeStr(ctx));
  }

void TEL_UI(string evt, string target, string value, int x = 0, int y = 0, string detail = "")
  {
   TEL_Emit(F_UI, SafeStr(evt) + ";" + SafeStr(target) + ";" + SafeStr(value) + ";" + IS(x) + ";" + IS(y) + ";" + SafeStr(detail));
  }

void TEL_Cfg(string key, string val) { TEL_Emit(F_CONFIG, SafeStr(key) + ";" + SafeStr(val)); }
void TEL_CfgD(string key, double v, int dg = 8) { TEL_Cfg(key, DS(v, dg)); }
void TEL_CfgI(string key, long v) { TEL_Cfg(key, IS(v)); }

void Ticker(string s)
  {
   gTicker = StringSubstr(TimeToString(TimeCurrent(), TIME_SECONDS), 0, 8) + "  " + s;
  }

void TEL_WriteRunConfig()
  {
   TEL_Cfg("EA_Version", GPA_VERSION);
   TEL_Cfg("Schema", TEL_SCHEMA);
   TEL_Cfg("RunID", gRunID);
   TEL_Cfg("InstanceID", gInstanceID);
   TEL_Cfg("StrategyHash", gStrategyHash);
   TEL_Cfg("TelemetryHash", gTelemetryHash);
   TEL_Cfg("RunDir", gRunDir);
   TEL_CfgI("TerminalBuild", TerminalInfoInteger(TERMINAL_BUILD));
   TEL_Cfg("Broker", AccountInfoString(ACCOUNT_COMPANY));
   TEL_Cfg("Server", AccountInfoString(ACCOUNT_SERVER));
   TEL_CfgI("Account", AccountInfoInteger(ACCOUNT_LOGIN));
   TEL_Cfg("Currency", AccountInfoString(ACCOUNT_CURRENCY));
   TEL_CfgI("Leverage", AccountInfoInteger(ACCOUNT_LEVERAGE));
   TEL_Cfg("AccountMode", EnumToString((ENUM_ACCOUNT_MARGIN_MODE)AccountInfoInteger(ACCOUNT_MARGIN_MODE)));
   TEL_Cfg("Tester", MQLInfoInteger(MQL_TESTER) ? "1" : "0");
   TEL_Cfg("Symbol", _Symbol);
   TEL_CfgI("Digits", _Digits);
   TEL_CfgD("Point", _Point);
   TEL_CfgD("TickSize", SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE));
   TEL_CfgD("TickValue", SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE));
   TEL_CfgD("ContractSize", SymbolInfoDouble(_Symbol, SYMBOL_TRADE_CONTRACT_SIZE));
   TEL_CfgD("VolMin", SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN));
   TEL_CfgD("VolStep", SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP));
   TEL_CfgD("VolMax", SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX));
   TEL_CfgI("StopsLevelPts", SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL));
   TEL_CfgI("FreezeLevelPts", SymbolInfoInteger(_Symbol, SYMBOL_TRADE_FREEZE_LEVEL));
   TEL_CfgI("FillingMask", SymbolInfoInteger(_Symbol, SYMBOL_FILLING_MODE));
   TEL_Cfg("TradeMode", EnumToString((ENUM_SYMBOL_TRADE_MODE)SymbolInfoInteger(_Symbol, SYMBOL_TRADE_MODE)));
   TEL_CfgI("ChartPeriod", (long)Period());
   // --- inputs
   TEL_CfgI("InpMagicNumber", InpMagicNumber);
   TEL_CfgD("InpLots", InpLots); TEL_Cfg("InpUseRiskPercent", BS(InpUseRiskPercent)); TEL_CfgD("InpRiskPercent", InpRiskPercent);
   TEL_CfgI("InpMaxPositions", InpMaxPositions); TEL_CfgI("InpMaxTradesPerDay", InpMaxTradesPerDay);
   TEL_CfgI("InpCooldownAfterLossMin", InpCooldownAfterLossMin); TEL_CfgI("InpCooldownAfterTradeMin", InpCooldownAfterTradeMin);
   TEL_CfgI("InpSlippagePoints", InpSlippagePoints);
   TEL_Cfg("InpSLMode", EnumToString(InpSLMode)); TEL_CfgD("InpSLBufferATR", InpSLBufferATR);
   TEL_CfgD("InpMinSL_ATR", InpMinSL_ATR); TEL_CfgD("InpMaxSL_ATR", InpMaxSL_ATR);
   TEL_CfgD("InpStopLossMoney", InpStopLossMoney); TEL_CfgD("InpMaxRiskMoneyPerTrade", InpMaxRiskMoneyPerTrade);
   TEL_Cfg("InpTPMode", EnumToString(InpTPMode)); TEL_CfgD("InpTP_R", InpTP_R); TEL_CfgD("InpTakeProfitMoney", InpTakeProfitMoney);
   TEL_CfgD("InpDailyProfitTarget", InpDailyProfitTarget); TEL_CfgD("InpDailyLossLimit", InpDailyLossLimit);
   TEL_Cfg("InpCloseAllOnDailyLimit", BS(InpCloseAllOnDailyLimit));
   TEL_Cfg("InpUseBreakEven", BS(InpUseBreakEven)); TEL_CfgD("InpBreakEvenTriggerR", InpBreakEvenTriggerR);
   TEL_CfgD("InpBreakEvenOffsetMoney", InpBreakEvenOffsetMoney);
   TEL_Cfg("InpTrailingMode", EnumToString(InpTrailingMode)); TEL_CfgD("InpTrailingStartMoney", InpTrailingStartMoney);
   TEL_Cfg("InpTrailTiers", InpTrailTiers); TEL_CfgI("InpTrailStartPoints", InpTrailStartPoints);
   TEL_CfgI("InpTrailDistancePoints", InpTrailDistancePoints); TEL_CfgI("InpTrailStepPoints", InpTrailStepPoints);
   TEL_Cfg("InpTrailRemoveTP", BS(InpTrailRemoveTP));
   TEL_Cfg("InpUseRunner", BS(InpUseRunner)); TEL_CfgD("InpRunnerActivationMoney", InpRunnerActivationMoney);
   TEL_CfgD("InpRunnerClosePercent", InpRunnerClosePercent);
   TEL_CfgI("InpMaxSpreadPoints", InpMaxSpreadPoints); TEL_CfgD("InpMaxSpreadATR", InpMaxSpreadATR);
   TEL_CfgI("InpMinATRM1Points", InpMinATRM1Points);
   TEL_Cfg("InpTrendMode", EnumToString(InpTrendMode)); TEL_CfgI("InpCounterTrendPenalty", InpCounterTrendPenalty);
   TEL_CfgD("InpMinR2", InpMinR2); TEL_CfgI("InpMinChannelScore", InpMinChannelScore);
   TEL_Cfg("InpUseNewsFilter", BS(InpUseNewsFilter)); TEL_Cfg("InpNewsImportance", EnumToString(InpNewsImportance));
   TEL_CfgI("InpNewsMinutesBefore", InpNewsMinutesBefore); TEL_CfgI("InpNewsMinutesAfter", InpNewsMinutesAfter);
   TEL_Cfg("InpUseSessionDays", BS(InpUseSessionDays));
   TEL_Cfg("InpDays", BS(InpTradeMonday) + BS(InpTradeTuesday) + BS(InpTradeWednesday) + BS(InpTradeThursday) + BS(InpTradeFriday));
   TEL_Cfg("InpUseTimeFilter", BS(InpUseTimeFilter)); TEL_Cfg("InpTradeStartTime", InpTradeStartTime); TEL_Cfg("InpTradeEndTime", InpTradeEndTime);
   TEL_Cfg("InpModes", BS(InpUseModeA_SweepRev) + BS(InpUseModeB_FVGRej) + BS(InpUseModeC_LiqBounce));
   TEL_CfgI("InpMinEntryScore", InpMinEntryScore);
   TEL_CfgI("InpModeA_LookbackBars", InpModeA_LookbackBars); TEL_CfgI("InpModeA_BreakPoints", InpModeA_BreakPoints);
   TEL_CfgD("InpModeA_BreakATR", InpModeA_BreakATR); TEL_CfgI("InpModeB_MinFVGScore", InpModeB_MinFVGScore);
   TEL_CfgI("InpModeC_MinLiqScore", InpModeC_MinLiqScore); TEL_CfgI("InpModeC_ProximityPts", InpModeC_ProximityPts);
   TEL_CfgD("InpModeC_ProximityATR", InpModeC_ProximityATR);
   TEL_CfgI("InpLiquidityLookback", InpLiquidityLookback); TEL_CfgI("InpSwingStrength", InpSwingStrength);
   TEL_CfgI("InpEqualTolPoints", InpEqualTolPoints); TEL_CfgD("InpEqualTolATR", InpEqualTolATR);
   TEL_CfgI("InpFVGMinSizePoints", InpFVGMinSizePoints); TEL_CfgD("InpFVGMinATR", InpFVGMinATR);
   TEL_CfgI("InpFVGLookback", InpFVGLookback); TEL_CfgI("InpChannelPeriod", InpChannelPeriod);
   TEL_CfgD("InpChannelDeviation", InpChannelDeviation);
   TEL_Cfg("InpTelemetryFamilies", BS(InpTEL_Ticks) + BS(InpTEL_Candle) + BS(InpTEL_MarketState) + BS(InpTEL_Zones) +
           BS(InpTEL_SignalDecisions) + BS(InpTEL_SignalDetail) + BS(InpTEL_Risk) + BS(InpTEL_Execution) +
           BS(InpTEL_TradeLifecycle) + BS(InpTEL_PositionTrack) + BS(InpTEL_UI) + BS(InpTEL_ChartEvents) + BS(InpTEL_Diagnostic));
   TEL_CfgI("InpTEL_MaxFileMB", InpTEL_MaxFileMB); TEL_CfgI("InpTEL_TickMinMs", InpTEL_TickMinMs);
  }

void TEL_Init()
  {
   gTelFlag = InpTEL_UseCommonFolder ? FILE_COMMON : 0;
   gTelMaxBytes = (long)MathMax(1, InpTEL_MaxFileMB) * 1048576;
   for(int f = 0; f < TEL_NFAM; f++)
     {
      gTelH[f] = INVALID_HANDLE; gTelRows[f] = 0; gTelBytes[f] = 0; gTelPart[f] = 0;
      gTelBuf[f] = ""; gTelBufN[f] = 0; gTelLastFlush[f] = GetTickCount(); gTelFamSeq[f] = 0;
      gTelDate[f] = ""; gTelOn[f] = false;
     }

   string stratCfg = IS(InpMagicNumber) + "|" + DS(InpLots, 4) + "|" + IS(InpUseRiskPercent) + "|" + DS(InpRiskPercent, 2) + "|" +
                     IS(InpSLMode) + "|" + DS(InpSLBufferATR, 2) + "|" + DS(InpMinSL_ATR, 2) + "|" + DS(InpMaxSL_ATR, 2) + "|" +
                     IS(InpTPMode) + "|" + DS(InpTP_R, 2) + "|" + DS(InpTakeProfitMoney, 2) + "|" + DS(InpStopLossMoney, 2) + "|" +
                     DS(InpDailyProfitTarget, 2) + "|" + DS(InpDailyLossLimit, 2) + "|" + IS(InpTrailingMode) + "|" +
                     DS(InpTrailingStartMoney, 2) + "|" + InpTrailTiers + "|" + IS(InpTrailStartPoints) + "|" + IS(InpTrailDistancePoints) + "|" + IS(InpTrailStepPoints) + "|" +
                     IS(InpUseBreakEven) + "|" + DS(InpBreakEvenTriggerR, 2) + "|" + IS(InpTrendMode) + "|" +
                     IS(InpUseModeA_SweepRev) + IS(InpUseModeB_FVGRej) + IS(InpUseModeC_LiqBounce) + "|" + IS(InpMinEntryScore) + "|" +
                     IS(InpLiquidityLookback) + "|" + IS(InpSwingStrength) + "|" + IS(InpFVGLookback) + "|" +
                     IS(InpMaxSpreadPoints) + "|" + IS(InpUseNewsFilter) + "|" + IS(InpModeA_LookbackBars);
   gStrategyHash  = TEL_Hash(stratCfg);
   gTelemetryHash = TEL_Hash(IS(InpTelemetryEnabled) + IS(InpTEL_MaxFileMB) + IS(InpTEL_Ticks) + IS(InpTEL_TickMinMs));
   string seed = TimeStr(TimeLocal()) + "|" + IS((long)GetTickCount64()) + "|" + IS(AccountInfoInteger(ACCOUNT_LOGIN)) + "|" + _Symbol + "|" + IS(MathRand());
   gRunID      = TEL_Hash(seed);
   gInstanceID = TEL_Hash(seed + "_inst");

   if(!InpTelemetryEnabled) return;

   string dts = TimeToString(TimeCurrent(), TIME_DATE | TIME_SECONDS);
   StringReplace(dts, ".", ""); StringReplace(dts, " ", "_"); StringReplace(dts, ":", "");
   string p1 = TEL_ROOT;
   string p2 = p1 + "\\" + gSymClean;
   string p3 = p2 + "\\" + dts + "_" + StringSubstr(gRunID, 0, 6);
   FolderCreate(p1, gTelFlag); FolderCreate(p2, gTelFlag); FolderCreate(p3, gTelFlag);
   gRunDir = p3 + "\\";

   gTelOn[F_CONFIG] = true;
   gTelOn[F_TICK]   = InpTEL_Ticks;
   gTelOn[F_CANDLE] = InpTEL_Candle;
   gTelOn[F_MARKET] = InpTEL_MarketState;
   gTelOn[F_ZONE]   = InpTEL_Zones;
   gTelOn[F_SIGNAL] = InpTEL_SignalDecisions;
   gTelOn[F_SIGDET] = InpTEL_SignalDetail;
   gTelOn[F_RISK]   = InpTEL_Risk;
   gTelOn[F_EXEC]   = InpTEL_Execution;
   gTelOn[F_LIFE]   = InpTEL_TradeLifecycle;
   gTelOn[F_POS]    = InpTEL_PositionTrack;
   gTelOn[F_UI]     = InpTEL_UI;
   gTelOn[F_CHART]  = InpTEL_ChartEvents;
   gTelOn[F_DIAG]   = InpTEL_Diagnostic;

   for(int f = 0; f < TEL_NFAM; f++) if(gTelOn[f]) TEL_OpenPart(f);
   TEL_WriteRunConfig();
   TEL_Diag("INFO", "TEL_INIT", "Telemetria inicializada", "RunID=" + gRunID + " dir=" + gRunDir);
   TEL_FlushAll(true);
  }

void TEL_Deinit(int reason)
  {
   TEL_Diag("INFO", "DEINIT", "EA finalizado", "reason=" + IS(reason));
   TEL_FlushAll(true);
   if(InpTelemetryEnabled && gRunDir != "")
     {
      string sm = gRunDir + "SESSION_SUMMARY.csv";
      bool isNew = !FileIsExist(sm, gTelFlag);
      int h = FileOpen(sm, FILE_READ | FILE_WRITE | FILE_TXT | FILE_ANSI | FILE_SHARE_READ | FILE_SHARE_WRITE | gTelFlag);
      if(h != INVALID_HANDLE)
        {
         FileSeek(h, 0, SEEK_END);
         string hd = "TS_Server;RunID;Reason;Ticks;Evals;DayTrades;DayWins;DayLosses;DayRealized;DayFloat";
         string ln = TimeStr(TimeCurrent()) + ";" + gRunID + ";" + IS(reason) + ";" + IS((long)gTicks) + ";" + IS(gEvalID) + ";" +
                     IS(gDayTrades) + ";" + IS(gDayWins) + ";" + IS(gDayLosses) + ";" + DS(gDayRealized) + ";" + DS(gDayFloat);
         for(int f = 0; f < TEL_NFAM; f++) { hd += ";Rows_" + gFamName[f]; ln += ";" + IS(gTelRows[f]); }
         if(isNew) FileWriteString(h, hd + "\r\n");
         FileWriteString(h, ln + "\r\n");
         FileClose(h);
        }
     }
   for(int f = 0; f < TEL_NFAM; f++)
      if(gTelH[f] != INVALID_HANDLE) { FileClose(gTelH[f]); gTelH[f] = INVALID_HANDLE; }
  }

//--- linhas especificas ---------------------------------------------
double RelVolume(ENUM_TIMEFRAMES tf, int shift)
  {
   MqlRates r[];
   if(CopyRates(_Symbol, tf, shift, 21, r) != 21) return 0;
   double s = 0;
   for(int i = 0; i < 20; i++) s += (double)r[i].tick_volume;
   s /= 20.0;
   return (s > 0) ? (double)r[20].tick_volume / s : 0;
  }

void TEL_CandleRow(string tfName, ENUM_TIMEFRAMES tf, int shift)
  {
   if(!gTelOn[F_CANDLE]) return;
   MqlRates r[];
   if(CopyRates(_Symbol, tf, shift, 1, r) != 1) return;
   double rng = r[0].high - r[0].low, body = MathAbs(r[0].close - r[0].open);
   double upW = r[0].high - MathMax(r[0].open, r[0].close), loW = MathMin(r[0].open, r[0].close) - r[0].low;
   double bodyPct = (rng > 0) ? body / rng * 100.0 : 0, cpos = (rng > 0) ? (r[0].close - r[0].low) / rng : 0;
   string dir = (r[0].close > r[0].open) ? "UP" : (r[0].close < r[0].open ? "DOWN" : "FLAT");
   double atr = (tf == PERIOD_M1) ? gAtrM1 : gAtrM5;
   TEL_Emit(F_CANDLE, tfName + ";" + TimeStr(r[0].time) + ";" + DS(r[0].open, _Digits) + ";" + DS(r[0].high, _Digits) + ";" +
            DS(r[0].low, _Digits) + ";" + DS(r[0].close, _Digits) + ";" + dir + ";" + DS(rng / _Point, 1) + ";" + DS(body / _Point, 1) + ";" +
            DS(upW / _Point, 1) + ";" + DS(loW / _Point, 1) + ";" + DS(bodyPct, 2) + ";" + DS(cpos, 4) + ";" + IS(r[0].tick_volume) + ";" +
            DS(RelVolume(tf, shift), 4) + ";" + DS(atr, 4) + ";" + IS(r[0].spread) + ";1;0");
  }

//+------------------------------------------------------------------+
//| ATR                                                              |
//+------------------------------------------------------------------+
double ReadATR(int handle, double fallback)
  {
   if(handle == INVALID_HANDLE) return fallback;
   double b[];
   if(CopyBuffer(handle, 0, 1, 1, b) != 1) return fallback;
   if(b[0] <= 0) return fallback;
   return b[0];
  }

void UpdateATR()
  {
   gAtrM1 = ReadATR(hAtrM1, gAtrM1);
   gAtrM5 = ReadATR(hAtrM5, gAtrM5);
  }

//+------------------------------------------------------------------+
//| Estrutura M5: swings (liquidez), FVG, canal                      |
//+------------------------------------------------------------------+
void AddLevel(Level &arr[], const Level &nl, double tol)
  {
   int n = ArraySize(arr);
   for(int i = 0; i < n; i++)
     {
      if(MathAbs(arr[i].price - nl.price) <= tol)
        {
         bool better = nl.isHigh ? (nl.price > arr[i].price) : (nl.price < arr[i].price);
         if(better) { arr[i].price = nl.price; arr[i].time = nl.time; }
         if(nl.age < arr[i].age) arr[i].age = nl.age;
         if(nl.volRatio > arr[i].volRatio) arr[i].volRatio = nl.volRatio;
         if(nl.swept) arr[i].swept = true;
         return;
        }
     }
   ArrayResize(arr, n + 1);
   arr[n] = nl;
  }

void ScoreLevels(Level &arr[], const MqlRates &r[], int LB, double tol, double wHi, double wLo)
  {
   double wRange = MathMax(wHi - wLo, _Point);
   for(int i = 0; i < ArraySize(arr); i++)
     {
      int touches = 0;
      for(int k = 0; k < LB; k++)
        {
         double px = arr[i].isHigh ? r[k].high : r[k].low;
         if(MathAbs(px - arr[i].price) <= tol) touches++;
        }
      arr[i].touches = touches;
      double sT = MathMin(30.0, touches * 10.0);
      double sA = 20.0 * (1.0 - (double)arr[i].age / (double)MathMax(LB, 1));
      double ext = arr[i].isHigh ? (wHi - arr[i].price) : (arr[i].price - wLo);
      double sM = 20.0 * Clamp01(1.0 - ext / (wRange * 0.5));
      double sV = 10.0 * Clamp01(arr[i].volRatio / 2.0);
      arr[i].baseScore = (int)MathRound(sT + sA + sM + sV);
      arr[i].score = arr[i].baseScore;
     }
  }

void RefreshLevelProximity()
  {
   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID), ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   double mid = (bid + ask) / 2.0;
   double atr = MathMax(gAtrM5, _Point * 10);
   for(int i = 0; i < ArraySize(gHighs); i++)
     {
      gHighs[i].distATR = MathAbs(mid - gHighs[i].price) / atr;
      double prox = 20.0 * Clamp01(1.0 - (gHighs[i].distATR - 0.5) / 5.5);
      gHighs[i].score = (int)MathMin(100.0, MathRound(gHighs[i].baseScore + prox));
     }
   for(int i = 0; i < ArraySize(gLows); i++)
     {
      gLows[i].distATR = MathAbs(mid - gLows[i].price) / atr;
      double prox = 20.0 * Clamp01(1.0 - (gLows[i].distATR - 0.5) / 5.5);
      gLows[i].score = (int)MathMin(100.0, MathRound(gLows[i].baseScore + prox));
     }
  }

int FvgScore(double size, double impulse, double fill, int age, int lookback)
  {
   double sSize = 35.0 * Clamp01(size / MathMax(gAtrM5 * 0.6, _Point));
   double sImp  = 25.0 * Clamp01(impulse / 1.2);
   double sFr   = 25.0 * (1.0 - Clamp01(fill));
   double sAge  = 15.0 * (1.0 - (double)age / (double)MathMax(lookback, 1));
   return (int)MathRound(MathMin(100.0, sSize + sImp + sFr + sAge));
  }

bool AnalyzeStructure()
  {
   UpdateATR();
   int N = MathMax(MathMax(InpLiquidityLookback, InpChannelPeriod), InpFVGLookback + 4) + 8;
   MqlRates r[];
   ArraySetAsSeries(r, true);
   int got = CopyRates(_Symbol, PERIOD_M5, 1, N, r);   // r[0] = ultima barra M5 FECHADA
   if(got < 30)
     {
      TEL_Diag("WARN", "STRUCT_DATA", "Barras M5 insuficientes", IS(got));
      return false;
     }
   double atr5 = MathMax(gAtrM5, _Point * 10);

   //--- swings -> liquidez
   int S  = MathMax(1, InpSwingStrength);
   int LB = MathMin(InpLiquidityLookback, got - S - 2);
   double tol = MathMax(InpEqualTolPoints * _Point, InpEqualTolATR * atr5);
   ArrayResize(gHighs, 0); ArrayResize(gLows, 0);

   double wHi = -DBL_MAX, wLo = DBL_MAX, avgVol = 0;
   for(int k = 0; k < LB; k++)
     {
      wHi = MathMax(wHi, r[k].high); wLo = MathMin(wLo, r[k].low);
      avgVol += (double)r[k].tick_volume;
     }
   avgVol /= (double)MathMax(LB, 1);

   for(int i = S; i < LB; i++)
     {
      bool isH = true, isL = true;
      for(int j = 1; j <= S; j++)
        {
         if(!(r[i].high > r[i - j].high && r[i].high > r[i + j].high)) isH = false;
         if(!(r[i].low  < r[i - j].low  && r[i].low  < r[i + j].low))  isL = false;
        }
      if(isH)
        {
         bool consumed = false, swept = false;
         for(int k = 0; k < i; k++)
           {
            if(r[k].close > r[i].high + tol) consumed = true;
            if(r[k].high  > r[i].high + tol) swept = true;
           }
         if(!consumed)
           {
            Level L; ZeroMemory(L);
            L.price = r[i].high; L.time = r[i].time; L.isHigh = true; L.age = i; L.swept = swept;
            L.volRatio = (avgVol > 0) ? (double)r[i].tick_volume / avgVol : 1.0;
            AddLevel(gHighs, L, tol);
           }
        }
      if(isL)
        {
         bool consumed = false, swept = false;
         for(int k = 0; k < i; k++)
           {
            if(r[k].close < r[i].low - tol) consumed = true;
            if(r[k].low   < r[i].low - tol) swept = true;
           }
         if(!consumed)
           {
            Level L; ZeroMemory(L);
            L.price = r[i].low; L.time = r[i].time; L.isHigh = false; L.age = i; L.swept = swept;
            L.volRatio = (avgVol > 0) ? (double)r[i].tick_volume / avgVol : 1.0;
            AddLevel(gLows, L, tol);
           }
        }
     }
   ScoreLevels(gHighs, r, LB, tol, wHi, wLo);
   ScoreLevels(gLows,  r, LB, tol, wHi, wLo);
   RefreshLevelProximity();

   //--- FVG (M5) - independente do desenho no grafico
   ArrayResize(gFvgs, 0);
   int FL = MathMin(InpFVGLookback, got - 3);
   double minSize = MathMax(InpFVGMinSizePoints * _Point, InpFVGMinATR * atr5);
   for(int i = 0; i < FL; i++)
     {
      double hi3 = r[i + 2].high, lo3 = r[i + 2].low, hi1 = r[i].high, lo1 = r[i].low;
      double impulse = MathAbs(r[i + 1].close - r[i + 1].open) / atr5;

      if(lo1 > hi3 && (lo1 - hi3) >= minSize)   // FVG de alta
        {
         double top = lo1, bot = hi3, size = top - bot, minLow = top;
         bool dead = false;
         for(int k = 0; k < i; k++) { if(r[k].close < bot) dead = true; minLow = MathMin(minLow, r[k].low); }
         double fill = (minLow < top) ? (top - MathMax(minLow, bot)) / size : 0;
         if(!dead && fill < 0.9)
           {
            FvgZone z; ZeroMemory(z);
            z.top = top; z.bottom = bot; z.time = r[i + 1].time; z.bull = true; z.sizePts = size / _Point;
            z.fill = fill; z.age = i; z.score = FvgScore(size, impulse, fill, i, FL);
            int n = ArraySize(gFvgs); ArrayResize(gFvgs, n + 1); gFvgs[n] = z;
           }
        }
      if(hi1 < lo3 && (lo3 - hi1) >= minSize)   // FVG de baixa
        {
         double top = lo3, bot = hi1, size = top - bot, maxHigh = bot;
         bool dead = false;
         for(int k = 0; k < i; k++) { if(r[k].close > top) dead = true; maxHigh = MathMax(maxHigh, r[k].high); }
         double fill = (maxHigh > bot) ? (MathMin(maxHigh, top) - bot) / size : 0;
         if(!dead && fill < 0.9)
           {
            FvgZone z; ZeroMemory(z);
            z.top = top; z.bottom = bot; z.time = r[i + 1].time; z.bull = false; z.sizePts = size / _Point;
            z.fill = fill; z.age = i; z.score = FvgScore(size, impulse, fill, i, FL);
            int n = ArraySize(gFvgs); ArrayResize(gFvgs, n + 1); gFvgs[n] = z;
           }
        }
     }

   //--- canal de regressao (somente barras fechadas)
   int P = MathMin(InpChannelPeriod, got);
   ZeroMemory(gCh);
   if(P >= 20)
     {
      double sumX = 0, sumY = 0, sumXY = 0, sumX2 = 0;
      for(int x = 0; x < P; x++)
        {
         double y = r[P - 1 - x].close;
         sumX += x; sumY += y; sumXY += x * y; sumX2 += (double)x * x;
        }
      double n = (double)P, den = n * sumX2 - sumX * sumX;
      if(den != 0)
        {
         double slope = (n * sumXY - sumX * sumY) / den, icpt = (sumY - slope * sumX) / n;
         double sse = 0, sst = 0, ym = sumY / n;
         for(int x = 0; x < P; x++)
           {
            double y = r[P - 1 - x].close, pr = icpt + slope * x;
            sse += (y - pr) * (y - pr); sst += (y - ym) * (y - ym);
           }
         double sd = MathSqrt(sse / n), r2 = (sst > 0) ? 1.0 - sse / sst : 0;
         if(r2 < 0) r2 = 0;
         double dev = MathMax(InpChannelDeviation * sd, _Point);
         gCh.valid = true; gCh.r2 = r2; gCh.slope = slope; gCh.slopeATR = slope / atr5;
         gCh.tStart = r[P - 1].time; gCh.tEnd = r[0].time;
         gCh.midStart = icpt; gCh.midEnd = icpt + slope * (P - 1);
         gCh.upStart = gCh.midStart + dev; gCh.upEnd = gCh.midEnd + dev;
         gCh.dnStart = gCh.midStart - dev; gCh.dnEnd = gCh.midEnd - dev;
         gCh.widthPts = 2.0 * dev / _Point;
         gCh.pos = Clamp01((r[0].close - gCh.dnEnd) / MathMax(gCh.upEnd - gCh.dnEnd, _Point));
         gCh.trendDir = (gCh.slopeATR > 0.02) ? 1 : (gCh.slopeATR < -0.02 ? -1 : 0);
         gCh.score = (int)MathRound(60.0 * r2 + 40.0 * Clamp01(MathAbs(gCh.slopeATR) / 0.10));
        }
     }
   gVisualDirty = true;
   return true;
  }

int BestLevelScore(bool highs)
  {
   int b = 0;
   if(highs) { for(int i = 0; i < ArraySize(gHighs); i++) if(gHighs[i].score > b) b = gHighs[i].score; }
   else      { for(int i = 0; i < ArraySize(gLows);  i++) if(gLows[i].score  > b) b = gLows[i].score; }
   return b;
  }

double BestLevelPrice(bool highs)
  {
   int b = -1; double p = 0;
   if(highs) { for(int i = 0; i < ArraySize(gHighs); i++) if(gHighs[i].score > b) { b = gHighs[i].score; p = gHighs[i].price; } }
   else      { for(int i = 0; i < ArraySize(gLows);  i++) if(gLows[i].score  > b) { b = gLows[i].score;  p = gLows[i].price; } }
   return p;
  }

int BestFvgScore()
  {
   int b = 0;
   for(int i = 0; i < ArraySize(gFvgs); i++) if(gFvgs[i].score > b) b = gFvgs[i].score;
   return b;
  }

void TEL_Zones(string trigger)
  {
   if(!gTelOn[F_ZONE]) return;
   for(int i = 0; i < ArraySize(gHighs); i++)
      TEL_Emit(F_ZONE, trigger + ";LIQ_HIGH;" + IS(i) + ";" + DS(gHighs[i].price, _Digits) + ";;;" + TimeStr(gHighs[i].time) + ";" +
               IS(gHighs[i].score) + ";" + IS(gHighs[i].touches) + ";" + IS(gHighs[i].age) + ";" + BS(gHighs[i].swept) + ";" +
               DS(gHighs[i].distATR, 2) + ";base=" + IS(gHighs[i].baseScore));
   for(int i = 0; i < ArraySize(gLows); i++)
      TEL_Emit(F_ZONE, trigger + ";LIQ_LOW;" + IS(i) + ";" + DS(gLows[i].price, _Digits) + ";;;" + TimeStr(gLows[i].time) + ";" +
               IS(gLows[i].score) + ";" + IS(gLows[i].touches) + ";" + IS(gLows[i].age) + ";" + BS(gLows[i].swept) + ";" +
               DS(gLows[i].distATR, 2) + ";base=" + IS(gLows[i].baseScore));
   for(int i = 0; i < ArraySize(gFvgs); i++)
      TEL_Emit(F_ZONE, trigger + ";" + (gFvgs[i].bull ? "FVG_BULL" : "FVG_BEAR") + ";" + IS(i) + ";;" + DS(gFvgs[i].top, _Digits) + ";" +
               DS(gFvgs[i].bottom, _Digits) + ";" + TimeStr(gFvgs[i].time) + ";" + IS(gFvgs[i].score) + ";;" + IS(gFvgs[i].age) + ";;;" +
               "fill=" + DS(gFvgs[i].fill, 2) + " size=" + DS(gFvgs[i].sizePts, 0));
   if(gCh.valid)
      TEL_Emit(F_ZONE, trigger + ";CHANNEL;0;" + DS(gCh.midEnd, _Digits) + ";" + DS(gCh.upEnd, _Digits) + ";" + DS(gCh.dnEnd, _Digits) + ";" +
               TimeStr(gCh.tEnd) + ";" + IS(gCh.score) + ";;;;;" + "r2=" + DS(gCh.r2, 4) + " slopeATR=" + DS(gCh.slopeATR, 4) +
               " pos=" + DS(gCh.pos, 2) + " dir=" + IS(gCh.trendDir));
  }

//+------------------------------------------------------------------+
//| Posicoes (sempre filtrando SIMBOLO + MAGIC)                      |
//+------------------------------------------------------------------+
bool IsMineSel()
  {
   return (PositionGetString(POSITION_SYMBOL) == _Symbol && PositionGetInteger(POSITION_MAGIC) == InpMagicNumber);
  }

int CountMyPositions()
  {
   int n = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong tk = PositionGetTicket(i);
      if(tk > 0 && IsMineSel()) n++;
     }
   return n;
  }

double MyFloatingPnL()
  {
   double s = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong tk = PositionGetTicket(i);
      if(tk > 0 && IsMineSel()) s += PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP);
     }
   return s;
  }

int TrkFind(ulong tk)
  {
   for(int i = 0; i < ArraySize(gTrk); i++) if(gTrk[i].ticket == tk) return i;
   return -1;
  }

int TrkAdopt(ulong tk)
  {
   int i = TrkFind(tk);
   if(i >= 0) return i;
   if(!PositionSelectByTicket(tk)) return -1;
   int n = ArraySize(gTrk);
   ArrayResize(gTrk, n + 1);
   gTrk[n].ticket = tk;
   gTrk[n].openTime = (datetime)PositionGetInteger(POSITION_TIME);
   gTrk[n].type = (int)PositionGetInteger(POSITION_TYPE);
   gTrk[n].openPrice = PositionGetDouble(POSITION_PRICE_OPEN);
   gTrk[n].vol0 = PositionGetDouble(POSITION_VOLUME);
   double sl = PositionGetDouble(POSITION_SL);
   gTrk[n].riskDist = (sl > 0) ? MathAbs(gTrk[n].openPrice - sl) : 0;
   gTrk[n].mode = "?";
   gTrk[n].entryScore = 0;
   gTrk[n].mfe = 0; gTrk[n].mae = 0;
   gTrk[n].beDone = false; gTrk[n].trailOn = false; gTrk[n].runnerDone = false;
   gTrk[n].lastModMs = 0;
   return n;
  }

void TrkRemove(int idx)
  {
   int n = ArraySize(gTrk);
   if(idx < 0 || idx >= n) return;
   for(int i = idx; i < n - 1; i++) gTrk[i] = gTrk[i + 1];
   ArrayResize(gTrk, n - 1);
  }

void SyncTrackers()
  {
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong tk = PositionGetTicket(i);
      if(tk > 0 && IsMineSel()) TrkAdopt(tk);
     }
   for(int i = ArraySize(gTrk) - 1; i >= 0; i--)
      if(!PositionSelectByTicket(gTrk[i].ticket)) { HwmDelete(gTrk[i].ticket); TrkRemove(i); }
  }

//+------------------------------------------------------------------+
//| Estatisticas do dia (realizado via historico)                    |
//+------------------------------------------------------------------+
void RebuildDayStats()
  {
   datetime now = TimeCurrent();
   gDayStart = DayStartOf(now);
   if(!HistorySelect(gDayStart, now + 3600)) return;
   int n = HistoryDealsTotal();
   ulong ids[]; int idn = 0;
   for(int i = 0; i < n; i++)
     {
      ulong t = HistoryDealGetTicket(i);
      if(t == 0) continue;
      if(HistoryDealGetString(t, DEAL_SYMBOL) != _Symbol) continue;
      if(HistoryDealGetInteger(t, DEAL_MAGIC) != InpMagicNumber) continue;
      ulong pid = (ulong)HistoryDealGetInteger(t, DEAL_POSITION_ID);
      bool have = false;
      for(int k = 0; k < idn; k++) if(ids[k] == pid) { have = true; break; }
      if(!have) { ArrayResize(ids, idn + 1); ids[idn] = pid; idn++; }
     }
   double realized = 0; int wins = 0, losses = 0, opened = 0;
   for(int i = 0; i < n; i++)
     {
      ulong t = HistoryDealGetTicket(i);
      if(t == 0) continue;
      if(HistoryDealGetString(t, DEAL_SYMBOL) != _Symbol) continue;
      ulong pid = (ulong)HistoryDealGetInteger(t, DEAL_POSITION_ID);
      bool mine = false;
      for(int k = 0; k < idn; k++) if(ids[k] == pid) { mine = true; break; }
      if(!mine) continue;
      long typ = HistoryDealGetInteger(t, DEAL_TYPE);
      if(typ != DEAL_TYPE_BUY && typ != DEAL_TYPE_SELL) continue;
      long entry = HistoryDealGetInteger(t, DEAL_ENTRY);
      double pr = HistoryDealGetDouble(t, DEAL_PROFIT), cm = HistoryDealGetDouble(t, DEAL_COMMISSION);
      double sw = HistoryDealGetDouble(t, DEAL_SWAP), fe = HistoryDealGetDouble(t, DEAL_FEE);
      realized += pr + cm + sw + fe;
      if(entry == DEAL_ENTRY_IN) opened++;
      if(entry == DEAL_ENTRY_OUT || entry == DEAL_ENTRY_OUT_BY || entry == DEAL_ENTRY_INOUT)
        { if(pr + cm + sw + fe >= 0) wins++; else losses++; }
     }
   gDayRealized = realized; gDayWins = wins; gDayLosses = losses;
   if(opened > gDayTrades) gDayTrades = opened;
  }

//+------------------------------------------------------------------+
//| Noticias (cache - nunca chama calendario dentro do tick)         |
//+------------------------------------------------------------------+
void NewsRefresh(bool force)
  {
   datetime now = TimeCurrent();
   if(!force && (now - gNewsLoad) < 600) return;
   gNewsLoad = now;
   ArrayResize(gNewsTime, 0); ArrayResize(gNewsName, 0);
   if(!InpUseNewsFilter) return;
   if(MQLInfoInteger(MQL_TESTER)) return;
   string cc[2];
   cc[0] = SymbolInfoString(_Symbol, SYMBOL_CURRENCY_BASE);
   cc[1] = SymbolInfoString(_Symbol, SYMBOL_CURRENCY_PROFIT);
   for(int c = 0; c < 2; c++)
     {
      if(cc[c] == "" || (c == 1 && cc[1] == cc[0])) continue;
      MqlCalendarValue vals[];
      int n = CalendarValueHistory(vals, now - 6 * 3600, now + 36 * 3600, NULL, cc[c]);
      if(n <= 0) continue;
      for(int i = 0; i < n; i++)
        {
         MqlCalendarEvent ev;
         if(!CalendarEventById(vals[i].event_id, ev)) continue;
         if(ev.type == CALENDAR_TYPE_HOLIDAY) continue;
         bool ok = false;
         if(InpNewsImportance == NEWS_HIGH)          ok = (ev.importance == CALENDAR_IMPORTANCE_HIGH);
         else if(InpNewsImportance == NEWS_MODERATE) ok = (ev.importance == CALENDAR_IMPORTANCE_HIGH || ev.importance == CALENDAR_IMPORTANCE_MODERATE);
         else                                        ok = (ev.importance != CALENDAR_IMPORTANCE_NONE);
         if(!ok) continue;
         int k = ArraySize(gNewsTime);
         ArrayResize(gNewsTime, k + 1); ArrayResize(gNewsName, k + 1);
         gNewsTime[k] = vals[i].time; gNewsName[k] = cc[c] + " " + ev.name;
        }
     }
   TEL_Diag("INFO", "NEWS_LOAD", "Calendario atualizado", "eventos=" + IS(ArraySize(gNewsTime)));
  }

bool IsNewsNow()
  {
   datetime now = TimeCurrent();
   gNewsActiveName = "";
   for(int i = 0; i < ArraySize(gNewsTime); i++)
      if(now >= gNewsTime[i] - InpNewsMinutesBefore * 60 && now <= gNewsTime[i] + InpNewsMinutesAfter * 60)
        { gNewsActiveName = gNewsName[i]; return true; }
   return false;
  }

string NextNewsText()
  {
   datetime now = TimeCurrent(), best = 0; string nm = "";
   for(int i = 0; i < ArraySize(gNewsTime); i++)
      if(gNewsTime[i] >= now && (best == 0 || gNewsTime[i] < best)) { best = gNewsTime[i]; nm = gNewsName[i]; }
   if(best == 0) return "sem eventos relevantes";
   int mins = (int)((best - now) / 60);
   return StringFormat("%dh%02dm - %s", mins / 60, mins % 60, Trunc(nm, 26));
  }

//+------------------------------------------------------------------+
//| Gates                                                            |
//+------------------------------------------------------------------+
bool IsSessionOk()
  {
   if(!InpUseSessionDays) return true;
   MqlDateTime dt; TimeToStruct(TimeCurrent(), dt);
   int d = dt.day_of_week;
   if(d == 1 && !InpTradeMonday)    return false;
   if(d == 2 && !InpTradeTuesday)   return false;
   if(d == 3 && !InpTradeWednesday) return false;
   if(d == 4 && !InpTradeThursday)  return false;
   if(d == 5 && !InpTradeFriday)    return false;
   return true;
  }

bool IsTimeOk()
  {
   if(LZEod_NoNewEntries()) return false;   // sem novas entradas perto do fechamento
   if(!InpUseTimeFilter) return true;
   int s = ParseHM(InpTradeStartTime), e = ParseHM(InpTradeEndTime);
   if(s < 0 || e < 0) return true;
   MqlDateTime dt; TimeToStruct(TimeCurrent(), dt);
   int cur = dt.hour * 60 + dt.min;
   if(s <= e) return (cur >= s && cur <= e);
   return (cur >= s || cur <= e);   // janela que cruza a meia-noite
  }

bool TradeEnvOK(string &why)
  {
   why = "";
   if(!TerminalInfoInteger(TERMINAL_CONNECTED))       { why = "SEM_CONEXAO"; return false; }
   if(!TerminalInfoInteger(TERMINAL_TRADE_ALLOWED))   { why = "TERMINAL_ALGO_OFF"; return false; }
   if(!MQLInfoInteger(MQL_TRADE_ALLOWED))             { why = "EA_TRADE_OFF"; return false; }
   if(!AccountInfoInteger(ACCOUNT_TRADE_ALLOWED))     { why = "CONTA_BLOQUEADA"; return false; }
   if(!AccountInfoInteger(ACCOUNT_TRADE_EXPERT))      { why = "CONTA_SEM_EA"; return false; }
   if(SymbolInfoInteger(_Symbol, SYMBOL_TRADE_MODE) != SYMBOL_TRADE_MODE_FULL) { why = "SIMBOLO_SEM_TRADE"; return false; }
   return true;
  }

bool CooldownOK()
  {
   datetime now = TimeCurrent();
   if(InpCooldownAfterLossMin > 0 && gLastLossTime > 0 && now < gLastLossTime + InpCooldownAfterLossMin * 60) return false;
   if(InpCooldownAfterTradeMin > 0 && gLastTradeTime > 0 && now < gLastTradeTime + InpCooldownAfterTradeMin * 60) return false;
   return true;
  }

int CooldownRemainingSec()
  {
   datetime now = TimeCurrent(); datetime until = 0;
   if(InpCooldownAfterLossMin > 0 && gLastLossTime > 0)  until = MathMax(until, gLastLossTime + InpCooldownAfterLossMin * 60);
   if(InpCooldownAfterTradeMin > 0 && gLastTradeTime > 0) until = MathMax(until, gLastTradeTime + InpCooldownAfterTradeMin * 60);
   return (until > now) ? (int)(until - now) : 0;
  }

void RefreshGates()
  {
   gG.session = IsSessionOk();
   gG.timeOk  = IsTimeOk();
   gG.news    = !(InpUseNewsFilter && IsNewsNow());
   double spr = (double)SymbolInfoInteger(_Symbol, SYMBOL_SPREAD);
   gG.spread  = (spr <= InpMaxSpreadPoints) && (InpMaxSpreadATR <= 0 || gAtrM1 <= 0 || spr * _Point <= InpMaxSpreadATR * gAtrM1);
   gG.vol     = (gAtrM1 <= 0) || (gAtrM1 / _Point >= InpMinATRM1Points);
   gG.pos     = (CountMyPositions() < InpMaxPositions);
   gG.day     = (!gDayLocked) && (InpMaxTradesPerDay <= 0 || gDayTrades < InpMaxTradesPerDay);
   gG.cool    = CooldownOK();
   gG.trade   = TradeEnvOK(gG.tradeWhy);
  }

string GateFailReason()
  {
   if(!gG.trade)   return "ENV_" + gG.tradeWhy;
   if(!gG.day)     return gDayLocked ? "DAY_LOCKED" : "MAX_TRADES_DAY";
   if(!gG.session) return "SESSION_BLOCKED";
   if(!gG.timeOk)  return "TIME_BLOCKED";
   if(!gG.news)    return "NEWS_BLOCKED";
   if(!gG.spread)  return "SPREAD_TOO_HIGH";
   if(!gG.vol)     return "VOL_TOO_LOW";
   if(!gG.pos)     return "POSITION_OPEN";
   if(!gG.cool)    return "COOLDOWN";
   return "";
  }

string PassFail(bool b) { return b ? "PASS" : "FAIL"; }

string StatusText()
  {
   if(gPaused) return "PAUSADO";
   if(gDayLocked) return "META/LIMITE";
   string r = GateFailReason();
   if(r == "") return "OPERANDO";
   if(r == "POSITION_OPEN") return "EM POSICAO";
   if(r == "COOLDOWN") return "COOLDOWN";
   return "BLOQUEADO";
  }

//+------------------------------------------------------------------+
//| Telemetria: mercado / risco / tick / posicao                     |
//+------------------------------------------------------------------+
void TEL_MarketState(string trigger)
  {
   if(!gTelOn[F_MARKET]) return;
   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID), ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   TEL_Emit(F_MARKET, trigger + ";" + TimeStr(iTime(_Symbol, PERIOD_M1, 0)) + ";" + DS(bid, _Digits) + ";" + DS(ask, _Digits) + ";" +
            IS(SymbolInfoInteger(_Symbol, SYMBOL_SPREAD)) + ";" + DS(gAtrM1 / _Point, 1) + ";" + DS(gAtrM5 / _Point, 1) + ";" +
            IS(gCh.valid ? gCh.score : 0) + ";" + DS(gCh.valid ? gCh.r2 : 0, 4) + ";" + DS(gCh.valid ? gCh.slopeATR : 0, 4) + ";" +
            DS(gCh.valid ? gCh.pos : 0, 3) + ";" + IS(gCh.valid ? gCh.trendDir : 0) + ";" +
            DS(BestLevelPrice(true), _Digits) + ";" + IS(BestLevelScore(true)) + ";" + DS(BestLevelPrice(false), _Digits) + ";" + IS(BestLevelScore(false)) + ";" +
            IS(ArraySize(gHighs)) + ";" + IS(ArraySize(gLows)) + ";" + IS(ArraySize(gFvgs)) + ";" + IS(BestFvgScore()) + ";" +
            BS(gG.session) + ";" + BS(gG.timeOk) + ";" + BS(gG.news) + ";" + BS(gG.spread) + ";" + BS(gG.vol) + ";" + BS(gG.pos) + ";" +
            BS(gG.day) + ";" + BS(gG.cool) + ";" + BS(gG.trade) + ";" + IS(CountMyPositions()) + ";" + DS(gDayFloat) + ";" + DS(gDayRealized) + ";" +
            DS(AccountInfoDouble(ACCOUNT_BALANCE)) + ";" + DS(AccountInfoDouble(ACCOUNT_EQUITY)));
  }

void TEL_Risk(string trigger, int dir, double lots, double slPts, double tpPts, double riskMoney)
  {
   if(!gTelOn[F_RISK]) return;
   TEL_Emit(F_RISK, trigger + ";" + IS(dir) + ";" + DS(lots, 2) + ";" + DS(InpRiskPercent, 2) + ";" + DS(slPts, 1) + ";" + DS(tpPts, 1) + ";" +
            DS(riskMoney, 2) + ";" + DS(AccountInfoDouble(ACCOUNT_BALANCE)) + ";" + DS(AccountInfoDouble(ACCOUNT_EQUITY)) + ";" +
            DS(AccountInfoDouble(ACCOUNT_MARGIN)) + ";" + DS(AccountInfoDouble(ACCOUNT_MARGIN_FREE)) + ";" +
            DS(AccountInfoDouble(ACCOUNT_MARGIN_LEVEL), 2) + ";" + IS(SymbolInfoInteger(_Symbol, SYMBOL_SPREAD)) + ";" +
            DS(gAtrM1 / _Point, 1) + ";" + DS(gDayRealized) + ";" + DS(gDayFloat) + ";" + DS(InpDailyProfitTarget) + ";" +
            DS(InpDailyLossLimit) + ";" + IS(gDayTrades) + ";" + BS(gDayLocked));
  }

void TEL_TickRow(const MqlTick &tk)
  {
   if(!gTelOn[F_TICK]) return;
   uint now = GetTickCount();
   if(InpTEL_TickMinMs > 0 && (now - gLastTickLogMs) < (uint)InpTEL_TickMinMs) return;
   gLastTickLogMs = now;
   TEL_Emit(F_TICK, IS(tk.time_msc) + ";" + DS(tk.bid, _Digits) + ";" + DS(tk.ask, _Digits) + ";" + DS(tk.last, _Digits) + ";" +
            IS(SymbolInfoInteger(_Symbol, SYMBOL_SPREAD)) + ";" + IS((long)tk.volume) + ";" + IS((long)tk.flags) + ";" +
            IS(CountMyPositions()) + ";" + DS(gDayFloat) + ";" + DS(gDayRealized) + ";" + DS(gAtrM1, 4) + ";" + StatusText());
  }

string RetcodeText(uint rc)
  {
   switch(rc)
     {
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
     }
   return "RC_" + IntegerToString((long)rc);
  }

void TEL_Exec(string stage, int dir, string mode, double lots, double price, double sl, double tp, int dev,
              uint rc, string comment, ulong ordTk, ulong dealTk, ulong posTk, double fill, int latMs, int attempt, bool ok)
  {
   double slip = (fill > 0 && price > 0) ? (fill - price) / _Point * (dir > 0 ? 1 : -1) : 0;
   TEL_Emit(F_EXEC, stage + ";" + IS(dir) + ";" + mode + ";" + DS(lots, 2) + ";" + DS(price, _Digits) + ";" + DS(sl, _Digits) + ";" +
            DS(tp, _Digits) + ";" + IS(dev) + ";" + IS((long)rc) + ";" + RetcodeText(rc) + ";" + SafeStr(comment) + ";" +
            IS((long)ordTk) + ";" + IS((long)dealTk) + ";" + IS((long)posTk) + ";" + DS(fill, _Digits) + ";" + DS(slip, 1) + ";" +
            IS(latMs) + ";" + IS(attempt) + ";" + BS(ok));
  }

void TEL_Life(ulong ticket, string evt, int type, double lots, double openP, double closeP, double sl, double tp,
              double profit, double comm, double swap, double fee, string reason, long durSec, double mfe, double mae,
              string mode, string comment)
  {
   TEL_Emit(F_LIFE, IS((long)ticket) + ";" + evt + ";" + IS(type) + ";" + DS(lots, 2) + ";" + DS(openP, _Digits) + ";" + DS(closeP, _Digits) + ";" +
            DS(sl, _Digits) + ";" + DS(tp, _Digits) + ";" + DS(profit) + ";" + DS(comm) + ";" + DS(swap) + ";" + DS(fee) + ";" +
            DS(profit + comm + swap + fee) + ";" + SafeStr(reason) + ";" + IS(durSec) + ";" + DS(mfe) + ";" + DS(mae) + ";" +
            SafeStr(mode) + ";" + SafeStr(comment));
  }

void TEL_PositionRows()
  {
   if(!gTelOn[F_POS]) return;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong tk = PositionGetTicket(i);
      if(tk == 0 || !IsMineSel()) continue;
      int ti = TrkFind(tk);
      double mfe = (ti >= 0) ? gTrk[ti].mfe : 0, mae = (ti >= 0) ? gTrk[ti].mae : 0;
      bool be = (ti >= 0) ? gTrk[ti].beDone : false, tr = (ti >= 0) ? gTrk[ti].trailOn : false;
      double px = PositionGetDouble(POSITION_PRICE_CURRENT), sl = PositionGetDouble(POSITION_SL), tp = PositionGetDouble(POSITION_TP);
      long type = PositionGetInteger(POSITION_TYPE);
      double dSL = (sl > 0) ? MathAbs(px - sl) / _Point : 0, dTP = (tp > 0) ? MathAbs(tp - px) / _Point : 0;
      TEL_Emit(F_POS, IS((long)tk) + ";" + IS(type) + ";" + DS(PositionGetDouble(POSITION_VOLUME), 2) + ";" +
               DS(PositionGetDouble(POSITION_PRICE_OPEN), _Digits) + ";" + DS(px, _Digits) + ";" + DS(sl, _Digits) + ";" + DS(tp, _Digits) + ";" +
               DS(PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP)) + ";" + DS(mfe) + ";" + DS(mae) + ";" +
               IS((long)(TimeCurrent() - (datetime)PositionGetInteger(POSITION_TIME))) + ";" + DS(dSL, 1) + ";" + DS(dTP, 1) + ";" + BS(be) + ";" + BS(tr));
     }
  }

//+------------------------------------------------------------------+
//| NUCLEO DE SINAIS                                                 |
//+------------------------------------------------------------------+
bool LoadM1()
  {
   ArraySetAsSeries(gM1, true);
   int n = CopyRates(_Symbol, PERIOD_M1, 1, 24, gM1);   // gM1[0] = ultima barra M1 FECHADA
   gM1n = n;
   if(n < 12) return false;
   double s = 0;
   for(int i = 1; i < n; i++) s += (double)gM1[i].tick_volume;
   gM1AvgVol = s / (double)(n - 1);
   return true;
  }

double ClosePos(const MqlRates &b)
  {
   double rng = b.high - b.low;
   return (rng > 0) ? (b.close - b.low) / rng : 0.5;
  }

double VolBonus(int j, double mx)
  {
   if(gM1AvgVol <= 0) return 0;
   double rv = (double)gM1[j].tick_volume / gM1AvgVol;
   return mx * Clamp01((rv - 0.8) / 1.2);
  }

void InitCand(Cand &c, string mode)
  {
   c.valid = false; c.state = 0; c.dir = 0; c.mode = mode; c.score = 0;
   c.refLevel = 0; c.slRef = 0; c.evtTime = 0; c.levelScore = 0; c.note = "";
  }

//--- MODO A: Sweep de liquidez + reversao (M1 sobre niveis M5)
void ModeA(int side, Cand &c)
  {
   InitCand(c, "A");
   if(!InpUseModeA_SweepRev) { c.state = -1; c.note = "OFF"; return; }
   double minBrk = MathMax(InpModeA_BreakPoints * _Point, InpModeA_BreakATR * gAtrM1);
   int LBk = MathMin(MathMax(2, InpModeA_LookbackBars), gM1n - 2);
   int nL = (side > 0) ? ArraySize(gLows) : ArraySize(gHighs);
   if(nL == 0) { c.note = "sem_niveis"; return; }

   double best = -1;
   bool armed = false, dup = false;
   int nBrk = 0, nRej = 0;
   for(int j = 0; j < LBk; j++)
     {
      for(int s = 0; s < nL; s++)
        {
         Level L; if(side > 0) L = gLows[s]; else L = gHighs[s];
         double brk = (side > 0) ? (L.price - gM1[j].low) : (gM1[j].high - L.price);
         if(brk < minBrk) continue;
         nBrk++;
         bool rej = (side > 0) ? (gM1[j].close > L.price) : (gM1[j].close < L.price);
         if(!rej) continue;
         nRej++;
         bool renewed = false;                                   // extremo do sweep nao pode ser renovado
         for(int k = 0; k < j; k++)
           {
            if(side > 0 && gM1[k].low  < gM1[j].low)  renewed = true;
            if(side < 0 && gM1[k].high > gM1[j].high) renewed = true;
           }
         if(renewed) continue;

         double cp = ClosePos(gM1[0]);
         bool conf;
         if(j == 0) conf = (side > 0) ? (cp >= 0.5) : (cp <= 0.5);
         else if(side > 0) conf = (gM1[0].close > gM1[j].high) || (gM1[0].close > gM1[0].open && gM1[0].close > L.price + 0.25 * gAtrM1);
         else              conf = (gM1[0].close < gM1[j].low)  || (gM1[0].close < gM1[0].open && gM1[0].close < L.price - 0.25 * gAtrM1);
         if(!conf) { armed = true; continue; }

         datetime key = gM1[j].time;
         if(key == ((side > 0) ? gKeySweepBuy : gKeySweepSell)) { dup = true; continue; }

         double rng = MathMax(gM1[j].high - gM1[j].low, _Point);
         double wick = (side > 0) ? (MathMin(gM1[j].open, gM1[j].close) - gM1[j].low) : (gM1[j].high - MathMax(gM1[j].open, gM1[j].close));
         double wr = wick / rng;
         double sc = 30.0 + 0.35 * L.score + (wr >= 0.5 ? 10.0 : (wr >= 0.35 ? 5.0 : 0.0)) + (j == 0 ? 5.0 : 0.0) + VolBonus(j, 10.0) + 10.0 * Clamp01(brk / (minBrk * 3.0));
         if(sc > best)
           {
            best = sc;
            c.valid = true; c.dir = side; c.score = sc; c.refLevel = L.price; c.evtTime = key; c.levelScore = L.score;
            double ext = gM1[0].low; double extH = gM1[0].high;
            for(int k = 0; k <= j; k++) { ext = MathMin(ext, gM1[k].low); extH = MathMax(extH, gM1[k].high); }
            c.slRef = (side > 0) ? ext : extH;
            c.note = StringFormat("lvl=%s lvlScore=%d brkPts=%.0f wickR=%.2f j=%d conf=1", DS(L.price, _Digits), L.score, brk / _Point, wr, j);
           }
        }
     }
   if(c.valid) { c.state = 2; return; }
   c.state = armed ? 1 : 0;
   c.note = StringFormat("breaks=%d rejects=%d armed=%d dup=%d minBrkPts=%.0f", nBrk, nRej, (int)armed, (int)dup, minBrk / _Point);
  }

//--- MODO B: Rejeicao em FVG M5
void ModeB(int side, Cand &c)
  {
   InitCand(c, "B");
   if(!InpUseModeB_FVGRej) { c.state = -1; c.note = "OFF"; return; }
   if(ArraySize(gFvgs) == 0) { c.note = "sem_fvg"; return; }
   MqlRates b = gM1[0];
   double cp = ClosePos(b), rng = MathMax(b.high - b.low, _Point);
   double bodyR = MathAbs(b.close - b.open) / rng;
   double best = -1; bool armed = false; int cnt = 0;
   for(int f = 0; f < ArraySize(gFvgs); f++)
     {
      FvgZone z = gFvgs[f];
      if(z.bull != (side > 0)) continue;
      if(z.score < InpModeB_MinFVGScore) continue;
      cnt++;
      double mid = (z.top + z.bottom) / 2.0;
      bool touch; bool rej;
      if(side > 0)
        {
         touch = (b.low <= z.top && b.low >= z.bottom - 0.5 * gAtrM1);
         rej   = (b.close > b.open) && (b.close > z.top || (b.close > mid && cp >= 0.6));
         if(!touch && b.low <= z.top + gAtrM1 && b.low > z.top) armed = true;
        }
      else
        {
         touch = (b.high >= z.bottom && b.high <= z.top + 0.5 * gAtrM1);
         rej   = (b.close < b.open) && (b.close < z.bottom || (b.close < mid && cp <= 0.4));
         if(!touch && b.high >= z.bottom - gAtrM1 && b.high < z.bottom) armed = true;
        }
      if(!touch) continue;
      if(!rej) { armed = true; continue; }
      if(z.time == ((side > 0) ? gKeyFvgBuy : gKeyFvgSell)) continue;
      double sc = 30.0 + 0.40 * z.score + (bodyR >= 0.5 ? 10.0 : 5.0) + VolBonus(0, 10.0) + 10.0 * (1.0 - z.fill);
      if(sc > best)
        {
         best = sc;
         c.valid = true; c.dir = side; c.score = sc; c.refLevel = mid; c.evtTime = z.time; c.levelScore = z.score;
         c.slRef = (side > 0) ? MathMin(b.low, z.bottom) : MathMax(b.high, z.top);
         c.note = StringFormat("fvg=[%s..%s] fvgScore=%d fill=%.2f bodyR=%.2f", DS(z.bottom, _Digits), DS(z.top, _Digits), z.score, z.fill, bodyR);
        }
     }
   if(c.valid) { c.state = 2; return; }
   c.state = armed ? 1 : 0;
   c.note = StringFormat("fvgs_lado=%d armed=%d", cnt, (int)armed);
  }

//--- MODO C: Bounce em liquidez (pin bar / engolfo)
void ModeC(int side, Cand &c)
  {
   InitCand(c, "C");
   if(!InpUseModeC_LiqBounce) { c.state = -1; c.note = "OFF"; return; }
   MqlRates b = gM1[0], p = gM1[1];
   double rng = MathMax(b.high - b.low, _Point), body = MathAbs(b.close - b.open);
   double prox = MathMax(InpModeC_ProximityPts * _Point, InpModeC_ProximityATR * gAtrM1);
   double cp = ClosePos(b);
   bool pin, engulf;
   if(side > 0)
     {
      double lw = MathMin(b.open, b.close) - b.low;
      pin    = (lw / rng >= 0.55 && body / rng <= 0.40 && cp >= 0.6);
      engulf = (b.close > b.open && p.close < p.open && b.close > p.open && b.open <= p.close);
     }
   else
     {
      double uw = b.high - MathMax(b.open, b.close);
      pin    = (uw / rng >= 0.55 && body / rng <= 0.40 && cp <= 0.4);
      engulf = (b.close < b.open && p.close > p.open && b.close < p.open && b.open >= p.close);
     }
   int nL = (side > 0) ? ArraySize(gLows) : ArraySize(gHighs);
   double best = -1; bool armed = false; int nNear = 0;
   for(int s = 0; s < nL; s++)
     {
      Level L; if(side > 0) L = gLows[s]; else L = gHighs[s];
      if(L.score < InpModeC_MinLiqScore) continue;
      double d = (side > 0) ? MathAbs(b.low - L.price) : MathAbs(b.high - L.price);
      if(d > prox) continue;
      nNear++;
      if(!(pin || engulf)) { armed = true; continue; }
      double sc = 30.0 + 0.40 * L.score + (engulf ? 12.0 : 10.0) + VolBonus(0, 8.0) + (d <= prox * 0.5 ? 5.0 : 0.0);
      if(sc > best)
        {
         best = sc;
         c.valid = true; c.dir = side; c.score = sc; c.refLevel = L.price; c.evtTime = b.time; c.levelScore = L.score;
         double ext = (side > 0) ? b.low : b.high;
         if(engulf) ext = (side > 0) ? MathMin(b.low, p.low) : MathMax(b.high, p.high);
         c.slRef = ext;
         c.note = StringFormat("lvl=%s lvlScore=%d distPts=%.0f pin=%d engulf=%d", DS(L.price, _Digits), L.score, d / _Point, (int)pin, (int)engulf);
        }
     }
   if(c.valid) { c.state = 2; return; }
   c.state = armed ? 1 : 0;
   c.note = StringFormat("near=%d pin=%d engulf=%d proxPts=%.0f", nNear, (int)pin, (int)engulf, prox / _Point);
  }

string StateStr(int s)
  {
   if(s < 0) return "OFF";
   if(s == 2) return "HIT";
   if(s == 1) return "ARMED";
   return "MISS";
  }

//+------------------------------------------------------------------+
//| Avaliacao a cada barra M1 fechada                                |
//+------------------------------------------------------------------+
void EvaluateSignals()
  {
   gEvalID++;
   if(!LoadM1()) { TEL_Diag("WARN", "M1_DATA", "Barras M1 insuficientes", IS(gM1n)); return; }
   RefreshGates();
   RefreshLevelProximity();
   datetime barT = gM1[0].time;

   Cand cs[6];
   for(int m = 0; m < 3; m++)
      for(int sd = 0; sd < 2; sd++)
        {
         int side = (sd == 0) ? 1 : -1;
         if(m == 0) ModeA(side, cs[m * 2 + sd]);
         if(m == 1) ModeB(side, cs[m * 2 + sd]);
         if(m == 2) ModeC(side, cs[m * 2 + sd]);
        }

   int hitsBuy = 0, hitsSell = 0;
   for(int i = 0; i < 6; i++) if(cs[i].valid) { if(cs[i].dir > 0) hitsBuy++; else hitsSell++; }

   double finalSc[6]; string adjNote[6];
   int bestIdx = -1; double bestSc = -1;
   for(int i = 0; i < 6; i++)
     {
      finalSc[i] = 0; adjNote[i] = "";
      if(!cs[i].valid) continue;
      double sc = cs[i].score; int dir = cs[i].dir;
      string an = "";
      bool veto = false;
      if(InpTrendMode != TREND_OFF && gCh.valid)
        {
         if(gCh.trendDir == dir)       { sc += 10; an += "trend+10 "; }
         else if(gCh.trendDir == -dir) { sc -= InpCounterTrendPenalty; an += "counter-" + IS(InpCounterTrendPenalty) + " "; }
         if(InpTrendMode == TREND_STRICT)
           {
            if(gCh.trendDir == -dir) { veto = true; an += "VETO_TREND "; }
            if(gCh.r2 < InpMinR2 || gCh.score < InpMinChannelScore) { veto = true; an += "VETO_CHANNEL "; }
           }
        }
      if(gCh.valid)
        {
         if(dir > 0) { if(gCh.pos <= 0.40) { sc += 5; an += "pos+5 "; } else if(gCh.pos >= 0.85) { sc -= 5; an += "pos-5 "; } }
         else        { if(gCh.pos >= 0.60) { sc += 5; an += "pos+5 "; } else if(gCh.pos <= 0.15) { sc -= 5; an += "pos-5 "; } }
        }
      if((dir > 0 ? hitsBuy : hitsSell) >= 2) { sc += 8; an += "confluencia+8 "; }
      if(sc > 100) sc = 100;
      if(sc < 0) sc = 0;
      finalSc[i] = veto ? 0 : sc;
      adjNote[i] = an;
      if(!veto && sc > bestSc) { bestSc = sc; bestIdx = i; }
     }

   // painel: melhor score por modo/lado
   for(int m = 0; m < 3; m++)
     {
      gModeBuy[m] = finalSc[m * 2]; gModeSell[m] = finalSc[m * 2 + 1];
      int stt = MathMax(cs[m * 2].state, cs[m * 2 + 1].state);
      if(cs[m * 2].state < 0 && cs[m * 2 + 1].state < 0) stt = -1;
      gModeState[m] = StateStr(stt);
      gModeNote[m] = (cs[m * 2].valid ? cs[m * 2].note : cs[m * 2 + 1].note);
     }

   // decisao
   string gateFail = GateFailReason();
   string decision = "NO_TRADE", reason = "NO_SIGNAL", entryMode = "-";
   int dirOut = 0;
   bool doTrade = false;
   if(bestIdx >= 0)
     {
      dirOut = cs[bestIdx].dir; entryMode = cs[bestIdx].mode;
      if(bestSc < InpMinEntryScore) { decision = "NO_TRADE"; reason = "SCORE_LOW"; }
      else if(gateFail != "")        { decision = "BLOCKED";  reason = gateFail; }
      else if(gPaused)               { decision = "BLOCKED";  reason = "EA_PAUSED"; }
      else                           { decision = "TRADE";    reason = "MODE_" + entryMode; doTrade = true; }
     }
   else if(gateFail != "") { reason = "NO_SIGNAL"; }

   gLastDecision = decision; gLastReason = reason; gLastMode = entryMode; gLastScore = (bestIdx >= 0 ? bestSc : 0); gLastDir = dirOut;

   if(gTelOn[F_SIGNAL])
      TEL_Emit(F_SIGNAL, IS(gEvalID) + ";" + TimeStr(barT) + ";" + IS(dirOut) + ";" + entryMode + ";" + DS(bestIdx >= 0 ? bestSc : 0, 1) + ";" +
               IS(InpMinEntryScore) + ";" + PassFail(gG.session) + ";" + PassFail(gG.timeOk) + ";" + PassFail(gG.news) + ";" + PassFail(gG.spread) + ";" +
               PassFail(gG.vol) + ";" + PassFail(gG.pos) + ";" + PassFail(gG.day) + ";" + PassFail(gG.cool) + ";" + PassFail(gG.trade) + ";" +
               StateStr(MathMax(cs[0].state, cs[1].state)) + ";" + StateStr(MathMax(cs[2].state, cs[3].state)) + ";" +
               StateStr(MathMax(cs[4].state, cs[5].state)) + ";" + IS(gCh.valid ? gCh.trendDir : 0) + ";" + decision + ";" + reason + ";" +
               "BSL=" + IS(ArraySize(gHighs)) + " SSL=" + IS(ArraySize(gLows)) + " FVG=" + IS(ArraySize(gFvgs)) + ";" +
               "Chan=" + IS(gCh.valid ? gCh.score : 0) + " BSLmax=" + IS(BestLevelScore(true)) + " SSLmax=" + IS(BestLevelScore(false)) +
               " FVGmax=" + IS(BestFvgScore()));

   if(gTelOn[F_SIGDET])
      for(int i = 0; i < 6; i++)
         TEL_Emit(F_SIGDET, IS(gEvalID) + ";" + TimeStr(barT) + ";" + cs[i].mode + ";" + ((i % 2 == 0) ? "BUY" : "SELL") + ";" + StateStr(cs[i].state) + ";" +
                  DS(cs[i].refLevel, _Digits) + ";" + DS(cs[i].levelScore, 0) + ";" + DS(cs[i].score, 1) + ";" + DS(finalSc[i], 1) + ";" +
                  SafeStr(cs[i].note + " " + adjNote[i]));

   if(decision == "TRADE") Ticker(StringFormat("SINAL %s %s score %.0f", (dirOut > 0 ? "BUY" : "SELL"), entryMode, bestSc));
   else if(decision == "BLOCKED" && bestIdx >= 0) Ticker(StringFormat("Sinal %s %s bloqueado: %s", (dirOut > 0 ? "BUY" : "SELL"), entryMode, reason));

   if(doTrade)
     {
      // chaves anti-duplicidade (mesmo sweep / mesma FVG nao entra duas vezes)
      if(cs[bestIdx].mode == "A") { if(dirOut > 0) gKeySweepBuy = cs[bestIdx].evtTime; else gKeySweepSell = cs[bestIdx].evtTime; }
      if(cs[bestIdx].mode == "B") { if(dirOut > 0) gKeyFvgBuy = cs[bestIdx].evtTime; else gKeyFvgSell = cs[bestIdx].evtTime; }
      string fail;
      if(!ExecuteEntry(cs[bestIdx], bestSc, fail))
        {
         gLastDecision = "REJECTED"; gLastReason = fail;
         TEL_Diag("WARN", "ENTRY_REJECTED", fail, "mode=" + entryMode + " dir=" + IS(dirOut) + " score=" + DS(bestSc, 1));
         Ticker("Entrada rejeitada: " + fail);
        }
     }
  }

//+------------------------------------------------------------------+
//| EXECUCAO                                                         |
//+------------------------------------------------------------------+
void ApplyFilling()
  {
   if(gFill == 0)      trade.SetTypeFilling(ORDER_FILLING_FOK);
   else if(gFill == 1) trade.SetTypeFilling(ORDER_FILLING_IOC);
   else                trade.SetTypeFilling(ORDER_FILLING_RETURN);
  }

void InitFilling()
  {
   long mask = SymbolInfoInteger(_Symbol, SYMBOL_FILLING_MODE);
   if((mask & SYMBOL_FILLING_FOK) != 0)      gFill = 0;
   else if((mask & SYMBOL_FILLING_IOC) != 0) gFill = 1;
   else                                      gFill = 2;
   ApplyFilling();
  }

ulong FindNewestMyPosition()
  {
   ulong best = 0; long bt = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong tk = PositionGetTicket(i);
      if(tk == 0 || !IsMineSel()) continue;
      long tm = PositionGetInteger(POSITION_TIME_MSC);
      if(tm >= bt) { bt = tm; best = tk; }
     }
   return best;
  }

bool ExecuteEntry(const Cand &c, double finalScore, string &failReason)
  {
   failReason = "";
   string why;
   if(!TradeEnvOK(why)) { failReason = "ENV_" + why; return false; }
   int dir = c.dir;
   MqlTick tk;
   if(!SymbolInfoTick(_Symbol, tk) || tk.ask <= 0 || tk.bid <= 0) { failReason = "NO_TICK"; return false; }

   double price  = (dir > 0) ? tk.ask : tk.bid;
   double spread = tk.ask - tk.bid;
   double stopsLvl = (double)SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL) * _Point;
   double minDist  = stopsLvl + spread;
   double atr1 = MathMax(gAtrM1, _Point * 10);
   double vol = NormalizeLots(InpLots);
   double slDist = 0, tpDist = 0, sl = 0, tp = 0;

   if(InpSLMode == SL_STRUCTURE)
     {
      double slp = (dir > 0) ? c.slRef - InpSLBufferATR * atr1 : c.slRef + InpSLBufferATR * atr1;
      bool invalid = (dir > 0 && slp >= price) || (dir < 0 && slp <= price);
      slDist = invalid ? 0 : MathAbs(price - slp);
      double dmin = MathMax(InpMinSL_ATR * atr1, minDist * 1.5);
      double dmax = InpMaxSL_ATR * atr1;
      if(slDist > dmax)
        {
         failReason = "SL_TOO_WIDE";
         TEL_Risk("REJECT_SL_WIDE", dir, vol, slDist / _Point, 0, (slDist / _Point) * MoneyPerPoint(vol));
         return false;
        }
      if(slDist < dmin) slDist = dmin;
     }
   else if(InpSLMode == SL_MONEY)
      slDist = MoneyToPriceDist(InpStopLossMoney, vol);
   if(slDist > 0 && slDist < minDist * 1.2) slDist = minDist * 1.2;

   if(InpUseRiskPercent && InpSLMode == SL_STRUCTURE && slDist > 0)
     {
      double riskMoney = AccountInfoDouble(ACCOUNT_BALANCE) * InpRiskPercent / 100.0;
      double mpp = MoneyPerPoint(1.0);
      if(mpp > 0) vol = NormalizeLots(riskMoney / ((slDist / _Point) * mpp));
     }
   double riskNow = (slDist > 0) ? (slDist / _Point) * MoneyPerPoint(vol) : 0;
   if(InpMaxRiskMoneyPerTrade > 0 && riskNow > InpMaxRiskMoneyPerTrade)
     {
      failReason = "RISK_TOO_HIGH";
      TEL_Risk("REJECT_RISK", dir, vol, slDist / _Point, 0, riskNow);
      return false;
     }

   if(InpTPMode == TP_POINTS)                        tpDist = InpTakePointsB3 * _Point;
   else if(InpTPMode == TP_R_MULTIPLE && slDist > 0) tpDist = InpTP_R * slDist;
   else if(InpTPMode != TP_NONE)                tpDist = MoneyToPriceDist(InpTakeProfitMoney, vol);
   if(tpDist > 0 && tpDist < minDist * 1.2) tpDist = minDist * 1.2;

   if(slDist > 0) sl = B3_NormTick((dir > 0) ? price - slDist : price + slDist);
   if(tpDist > 0) tp = B3_NormTick((dir > 0) ? price + tpDist : price - tpDist);

   double margin = 0;
   ENUM_ORDER_TYPE ot = (dir > 0) ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
   if(OrderCalcMargin(ot, _Symbol, vol, price, margin) && margin > AccountInfoDouble(ACCOUNT_MARGIN_FREE) * 0.9)
     {
      failReason = "NO_MARGIN";
      TEL_Risk("REJECT_MARGIN", dir, vol, slDist / _Point, tpDist / _Point, riskNow);
      return false;
     }

   TEL_Risk("PRE_TRADE", dir, vol, slDist / _Point, tpDist / _Point, riskNow);
   string cmt = "GPA " + c.mode + " " + IntegerToString((int)finalScore);
   bool ok = false; uint rc = 0; int lat = 0; int attempt = 0;
   ulong otk = 0, dtk = 0; double fillPx = 0;

   for(attempt = 1; attempt <= 3; attempt++)
     {
      if(!SymbolInfoTick(_Symbol, tk)) break;
      price = (dir > 0) ? tk.ask : tk.bid;
      TEL_Exec("REQUEST", dir, c.mode, vol, price, sl, tp, InpSlippagePoints, 0, cmt, 0, 0, 0, 0, 0, attempt, false);
      uint t0 = GetTickCount();
      ok = (dir > 0) ? trade.Buy(vol, _Symbol, price, sl, tp, cmt) : trade.Sell(vol, _Symbol, price, sl, tp, cmt);
      lat = (int)(GetTickCount() - t0);
      rc = trade.ResultRetcode(); otk = trade.ResultOrder(); dtk = trade.ResultDeal(); fillPx = trade.ResultPrice();
      gLastLatencyMs = lat;
      TEL_Exec("RESULT", dir, c.mode, vol, price, sl, tp, InpSlippagePoints, rc, trade.ResultComment(), otk, dtk, 0, fillPx, lat, attempt, ok);
      if(ok) break;
      if(rc == TRADE_RETCODE_INVALID_FILL) { gFill = (gFill + 1) % 3; ApplyFilling(); continue; }
      if(rc == TRADE_RETCODE_REQUOTE || rc == TRADE_RETCODE_PRICE_CHANGED || rc == TRADE_RETCODE_PRICE_OFF) { Sleep(60); continue; }
      break;
     }

   if(!ok)
     {
      failReason = "SEND_FAIL_" + RetcodeText(rc);
      TEL_Diag("ERROR", "ORDER_FAIL", RetcodeText(rc), trade.ResultComment());
      return false;
     }

   ulong ptk = FindNewestMyPosition();
   gLastTradeTime = TimeCurrent();
   gDayTrades++;
   int ti = (ptk > 0) ? TrkAdopt(ptk) : -1;
   if(ti >= 0)
     {
      gTrk[ti].mode = c.mode; gTrk[ti].entryScore = finalScore;
      gTrk[ti].riskDist = slDist; gTrk[ti].vol0 = vol; gTrk[ti].openPrice = (fillPx > 0 ? fillPx : price);
     }
   TEL_Life(ptk, "OPEN", dir > 0 ? 0 : 1, vol, fillPx > 0 ? fillPx : price, 0, sl, tp, 0, 0, 0, 0, "signal_" + c.mode, 0, 0, 0, c.mode,
            "score=" + DS(finalScore, 1) + " " + c.note);
   TEL_Diag("INFO", "ORDER_OK", "Ordem executada", "dir=" + IS(dir) + " vol=" + DS(vol, 2) + " mode=" + c.mode + " lat=" + IS(lat) + "ms");
   Ticker(StringFormat("%s %s %.2f @ %s (score %.0f)", (dir > 0 ? "BUY" : "SELL"), c.mode, vol, DS(price, _Digits), finalScore));
   DrawEntryArrow(dir, c.mode);
   return true;
  }

bool ModifyPos(ulong tk, double sl, double tp, string evt, string note)
  {
   if(!PositionSelectByTicket(tk)) return false;
   int type = (int)PositionGetInteger(POSITION_TYPE);
   double lots = PositionGetDouble(POSITION_VOLUME), op = PositionGetDouble(POSITION_PRICE_OPEN);
   double prof = PositionGetDouble(POSITION_PROFIT);
   uint t0 = GetTickCount();
   bool ok = trade.PositionModify(tk, sl, tp);
   int lat = (int)(GetTickCount() - t0);
   uint rc = trade.ResultRetcode();
   TEL_Exec("MODIFY", type == POSITION_TYPE_BUY ? 1 : -1, evt, lots, 0, sl, tp, 0, rc, note, 0, 0, tk, 0, lat, 1, ok);
   int ti = TrkFind(tk);
   if(ok) TEL_Life(tk, evt, type, lots, op, 0, sl, tp, prof, 0, 0, 0, note, 0, ti >= 0 ? gTrk[ti].mfe : 0, ti >= 0 ? gTrk[ti].mae : 0,
                   ti >= 0 ? gTrk[ti].mode : "?", note);
   else   TEL_Diag("WARN", "MODIFY_FAIL", evt + " " + RetcodeText(rc), "ticket=" + IS((long)tk) + " sl=" + DS(sl, _Digits));
   return ok;
  }

void CloseAllPositions(string reason)
  {
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong tk = PositionGetTicket(i);
      if(tk == 0 || !IsMineSel()) continue;
      int type = (int)PositionGetInteger(POSITION_TYPE);
      double lots = PositionGetDouble(POSITION_VOLUME);
      uint t0 = GetTickCount();
      bool ok = trade.PositionClose(tk);
      int lat = (int)(GetTickCount() - t0);
      TEL_Exec("CLOSE", type == POSITION_TYPE_BUY ? 1 : -1, reason, lots, 0, 0, 0, 0, trade.ResultRetcode(), trade.ResultComment(), 0, trade.ResultDeal(), tk, trade.ResultPrice(), lat, 1, ok);
      if(!ok) TEL_Diag("WARN", "CLOSE_FAIL", reason, RetcodeText(trade.ResultRetcode()));
     }
  }

//+------------------------------------------------------------------+
//| Trailing em DINHEIRO (HWM por faixas) e em PONTOS                |
//|  MaxProfit (HWM) -> TrailDistanceMoney = HWM x faixa%            |
//|  -> lucro protegido = HWM - distancia -> TrailStop               |
//+------------------------------------------------------------------+
struct GpaTier
  {
   double thr;   // lucro maximo (HWM) a partir do qual a faixa vale ($)
   double pct;   // distancia = % do lucro maximo que pode ser devolvido
  };

GpaTier gTiers[];

bool ParseTrailTiers()
  {
   ArrayResize(gTiers, 0);
   string parts[];
   int n = StringSplit(InpTrailTiers, ';', parts);
   double last = 0.0;
   bool ok = (n > 0);
   for(int i = 0; i < n && ok; i++)
     {
      string p = parts[i];
      StringTrimLeft(p);
      StringTrimRight(p);
      if(p == "") continue;
      string kv[];
      if(StringSplit(p, ':', kv) != 2) { ok = false; break; }
      string sa = kv[0];
      string sb = kv[1];
      StringTrimLeft(sa); StringTrimRight(sa);
      StringTrimLeft(sb); StringTrimRight(sb);
      double thr = StringToDouble(sa);
      double pct = StringToDouble(sb);
      if(thr <= 0.0 || pct <= 0.0 || pct > 100.0 || thr <= last) { ok = false; break; }
      int k = ArraySize(gTiers);
      ArrayResize(gTiers, k + 1);
      gTiers[k].thr = thr;
      gTiers[k].pct = pct;
      last = thr;
     }
   if(ok && ArraySize(gTiers) == 0) ok = false;
   if(!ok)
     {
      PrintFormat("GPA: InpTrailTiers invalido (%s). Usando o padrao 5:60;10:60;20:50;50:40;100:35;200:30", InpTrailTiers);
      double tt[6] = {5.0, 10.0, 20.0, 50.0, 100.0, 200.0};
      double pp[6] = {60.0, 60.0, 50.0, 40.0, 35.0, 30.0};
      ArrayResize(gTiers, 6);
      for(int i = 0; i < 6; i++) { gTiers[i].thr = tt[i]; gTiers[i].pct = pp[i]; }
     }
   return ok;
  }

double TrailPctFor(double hwm)
  {
   if(ArraySize(gTiers) == 0) ParseTrailTiers();
   double pct = gTiers[0].pct;
   for(int i = 0; i < ArraySize(gTiers); i++)
      if(hwm >= gTiers[i].thr) pct = gTiers[i].pct;
   return pct;
  }

// HWM (maior lucro aberto da posicao) persiste em variavel global do terminal: sobrevive a reinicio do EA
string HwmKey(ulong tk) { return StringFormat("GPA_HWM_%I64u", tk); }

double HwmUpdate(ulong tk, double profit)
  {
   string key = HwmKey(tk);
   double h;
   if(GlobalVariableCheck(key)) h = GlobalVariableGet(key);
   else { h = profit; GlobalVariableSet(key, h); }
   if(profit > h) { h = profit; GlobalVariableSet(key, h); }
   return h;
  }

void HwmDelete(ulong tk)
  {
   string key = HwmKey(tk);
   if(GlobalVariableCheck(key)) GlobalVariableDel(key);
  }

void ManagePositions()
  {
   double stopsLvl = (double)SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL) * _Point;
   double frzLvl   = (double)SymbolInfoInteger(_Symbol, SYMBOL_TRADE_FREEZE_LEVEL) * _Point;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong tk = PositionGetTicket(i);
      if(tk == 0 || !IsMineSel()) continue;
      int ti = TrkFind(tk);
      if(ti < 0) ti = TrkAdopt(tk);
      if(ti < 0) continue;

      double profit = PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP);
      if(profit > gTrk[ti].mfe) gTrk[ti].mfe = profit;
      if(profit < gTrk[ti].mae) gTrk[ti].mae = profit;
      double hwm = (InpTrailingMode == TRAIL_MONEY_HWM) ? HwmUpdate(tk, profit) : profit;
      if(GetTickCount() - gTrk[ti].lastModMs < 300) continue;

      double vol = PositionGetDouble(POSITION_VOLUME), open = PositionGetDouble(POSITION_PRICE_OPEN);
      double curSL = PositionGetDouble(POSITION_SL), curTP = PositionGetDouble(POSITION_TP);
      long type = PositionGetInteger(POSITION_TYPE);
      bool isBuy = (type == POSITION_TYPE_BUY);
      double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID), ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
      double cur = isBuy ? bid : ask;
      // respeita freeze level
      if(frzLvl > 0 && ((curSL > 0 && MathAbs(cur - curSL) <= frzLvl) || (curTP > 0 && MathAbs(cur - curTP) <= frzLvl))) continue;

      //--- Runner (parcial)
      if(InpUseRunner && !gTrk[ti].runnerDone && profit >= InpRunnerActivationMoney)
        {
         double minLot = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
         double cv = NormalizeLots(vol * InpRunnerClosePercent / 100.0);
         gTrk[ti].runnerDone = true;
         gTrk[ti].lastModMs = GetTickCount();
         if(cv >= minLot && vol - cv >= minLot - 1e-9)
           {
            uint t0 = GetTickCount();
            bool ok = trade.PositionClosePartial(tk, cv);
            TEL_Exec("CLOSE_PARTIAL", isBuy ? 1 : -1, "RUNNER", cv, 0, 0, 0, 0, trade.ResultRetcode(), trade.ResultComment(), 0, trade.ResultDeal(), tk,
                     trade.ResultPrice(), (int)(GetTickCount() - t0), 1, ok);
            if(ok && PositionSelectByTicket(tk))
              {
               double off = MoneyToPriceDist(InpBreakEvenOffsetMoney, PositionGetDouble(POSITION_VOLUME));
               double nsl = B3_NormTick(isBuy ? open + off : open - off);
               bool better = isBuy ? (curSL == 0 || nsl > curSL) : (curSL == 0 || nsl < curSL);
               bool valid  = isBuy ? (nsl < bid - stopsLvl) : (nsl > ask + stopsLvl);
               if(better && valid) ModifyPos(tk, nsl, PositionGetDouble(POSITION_TP), "RUNNER_BE", "SL->BE apos parcial");
              }
           }
         continue;
        }

      //--- Break-even por multiplo de R
      if(InpUseBreakEven && !gTrk[ti].beDone && gTrk[ti].riskDist > 0)
        {
         double moved = isBuy ? bid - open : open - ask;
         if(moved >= InpBreakEvenTriggerR * gTrk[ti].riskDist)
           {
            double off = MoneyToPriceDist(InpBreakEvenOffsetMoney, vol);
            double nsl = B3_NormTick(isBuy ? open + off : open - off);
            bool better = isBuy ? (curSL == 0 || nsl > curSL) : (curSL == 0 || nsl < curSL);
            bool valid  = isBuy ? (nsl < bid - stopsLvl) : (nsl > ask + stopsLvl);
            if(!better) gTrk[ti].beDone = true;
            else if(valid)
              {
               if(ModifyPos(tk, nsl, curTP, "BE_MOVE", "break-even")) gTrk[ti].beDone = true;
               gTrk[ti].lastModMs = GetTickCount();
               continue;
              }
           }
        }

      //--- Trailing: dinheiro (HWM por faixas) ou pontos
      if(InpTrailingMode != TRAIL_OFF)
        {
         double dirSgn = isBuy ? 1.0 : -1.0;
         double trailSL = 0.0;
         string note = "";
         if(InpTrailingMode == TRAIL_MONEY_HWM)
           {
            double unit = MoneyToPriceDist(1.0, vol);          // preco por $1 de lucro
            if(hwm >= InpTrailingStartMoney && unit > 0)
              {
               double pct = TrailPctFor(hwm);
               double distMoney = hwm * pct / 100.0;           // TrailDistanceMoney
               double lockMoney = hwm - distMoney;             // lucro protegido
               double swapMoney = PositionGetDouble(POSITION_SWAP);
               trailSL = open + dirSgn * (lockMoney - swapMoney) * unit;
               note = StringFormat("HWM=%.2f dist=%.0f%%=%.2f lock=%.2f", hwm, pct, distMoney, lockMoney);
              }
           }
         else if(InpTrailingMode == TRAIL_POINTS)
           {
            double movedPts = (isBuy ? bid - open : open - ask) / _Point;
            if(movedPts >= InpTrailStartPoints)
              {
               trailSL = cur - dirSgn * InpTrailDistancePoints * _Point;
               note = StringFormat("pontos move=%.0f dist=%d", movedPts, InpTrailDistancePoints);
              }
           }
         if(trailSL > 0)
           {
            // preco ja devolveu ate o stop do trailing e o stop nao pode ser colocado: fecha a mercado
            bool crossed = isBuy ? (cur <= trailSL) : (cur >= trailSL);
            if(crossed)
              {
               uint tc = GetTickCount();
               bool okc = trade.PositionClose(tk);
               int latc = (int)(GetTickCount() - tc);
               TEL_Exec("CLOSE", isBuy ? 1 : -1, "TRAIL_EXIT", vol, 0, 0, 0, 0, trade.ResultRetcode(), trade.ResultComment(), 0, trade.ResultDeal(), tk,
                        trade.ResultPrice(), latc, 1, okc);
               if(!okc) TEL_Diag("WARN", "CLOSE_FAIL", "TRAIL_EXIT", RetcodeText(trade.ResultRetcode()));
               gTrk[ti].lastModMs = GetTickCount();
               continue;
              }
            double limit = isBuy ? bid - stopsLvl - 2 * _Point : ask + stopsLvl + 2 * _Point;
            double nsl = isBuy ? MathMin(trailSL, limit) : MathMax(trailSL, limit);
            nsl = B3_NormTick(nsl);
            double stepPx = MathMax(1, InpTrailStepPoints) * _Point;
            bool moves = isBuy ? (curSL == 0 || nsl > curSL + stepPx) : (curSL == 0 || nsl < curSL - stepPx);
            if(moves)
              {
               double newTP = InpTrailRemoveTP ? 0.0 : curTP;
               if(ModifyPos(tk, nsl, newTP, "TRAIL_SL_MOVE", note)) gTrk[ti].trailOn = true;
               gTrk[ti].lastModMs = GetTickCount();
              }
           }
        }
     }
  }

//+------------------------------------------------------------------+
//| Limites diarios                                                  |
//+------------------------------------------------------------------+
void DayRolloverCheck()
  {
   datetime now = TimeCurrent();
   if(gDayStart != 0 && DayStartOf(now) == gDayStart) return;
   bool wasLocked = gDayLocked;
   gDayLocked = false; gDayLockReason = ""; gDayTrades = 0; gLastLossTime = 0;
   RebuildDayStats();
   if(wasLocked) TEL_Diag("INFO", "DAY_ROLLOVER", "Novo dia - trava diaria liberada", TimeStr(now));
  }

void CheckDailyLimits()
  {
   gDayFloat = MyFloatingPnL();            // apenas informativo - NAO entra na meta/limite
   if(gDayLocked) return;
   double total = gDayRealized;            // P&L do dia = somente trades FECHADOS deste EA
   if(InpDailyProfitTarget > 0 && total >= InpDailyProfitTarget)
     {
      gDayLocked = true; gDayLockReason = "META DIARIA";
      TEL_Diag("INFO", "DAY_TARGET", "Meta diaria atingida", DS(total));
      TEL_Risk("DAY_TARGET", 0, 0, 0, 0, 0);
      Ticker("META DIARIA atingida " + MoneyStr(total));
      if(InpCloseAllOnDailyLimit) CloseAllPositions("DAY_TARGET");
     }
   else if(InpDailyLossLimit > 0 && total <= -InpDailyLossLimit)
     {
      gDayLocked = true; gDayLockReason = "LIMITE DE PERDA";
      TEL_Diag("WARN", "DAY_LOSS", "Limite de perda diaria", DS(total));
      TEL_Risk("DAY_LOSS", 0, 0, 0, 0, 0);
      Ticker("LIMITE DE PERDA " + MoneyStr(total));
      if(InpCloseAllOnDailyLimit) CloseAllPositions("DAY_LOSS");
     }
  }

//+------------------------------------------------------------------+
//| Ciclo de vida (OnTradeTransaction)                               |
//+------------------------------------------------------------------+
void OnDealAdded(ulong deal)
  {
   if(!HistoryDealSelect(deal)) return;
   if(HistoryDealGetString(deal, DEAL_SYMBOL) != _Symbol) return;
   long dtype = HistoryDealGetInteger(deal, DEAL_TYPE);
   if(dtype != DEAL_TYPE_BUY && dtype != DEAL_TYPE_SELL) return;
   ulong pid = (ulong)HistoryDealGetInteger(deal, DEAL_POSITION_ID);
   long entry = HistoryDealGetInteger(deal, DEAL_ENTRY);
   int ti = TrkFind(pid);
   if(HistoryDealGetInteger(deal, DEAL_MAGIC) != InpMagicNumber && ti < 0) return;

   double price = HistoryDealGetDouble(deal, DEAL_PRICE), vol = HistoryDealGetDouble(deal, DEAL_VOLUME);
   double pr = HistoryDealGetDouble(deal, DEAL_PROFIT), cm = HistoryDealGetDouble(deal, DEAL_COMMISSION);
   double sw = HistoryDealGetDouble(deal, DEAL_SWAP), fe = HistoryDealGetDouble(deal, DEAL_FEE);
   datetime dt = (datetime)HistoryDealGetInteger(deal, DEAL_TIME);
   string reason = EnumToString((ENUM_DEAL_REASON)HistoryDealGetInteger(deal, DEAL_REASON));
   string cmt = HistoryDealGetString(deal, DEAL_COMMENT);

   if(entry == DEAL_ENTRY_IN)
     {
      if(ti < 0) ti = TrkAdopt(pid);
      TEL_Life(pid, "DEAL_IN", (int)(dtype == DEAL_TYPE_BUY ? 0 : 1), vol, price, 0, 0, 0, 0, cm, sw, fe, reason, 0, 0, 0,
               ti >= 0 ? gTrk[ti].mode : "?", cmt);
      return;
     }
   if(entry == DEAL_ENTRY_OUT || entry == DEAL_ENTRY_OUT_BY || entry == DEAL_ENTRY_INOUT)
     {
      int ptype = (dtype == DEAL_TYPE_BUY) ? 1 : 0;   // deal BUY fecha posicao SELL
      long dur = (ti >= 0) ? (long)(dt - gTrk[ti].openTime) : 0;
      double mfe = (ti >= 0) ? gTrk[ti].mfe : 0, mae = (ti >= 0) ? gTrk[ti].mae : 0;
      double op = (ti >= 0) ? gTrk[ti].openPrice : 0;
      bool still = PositionSelectByTicket(pid);
      if(!still) HwmDelete(pid);
      TEL_Life(pid, still ? "PARTIAL_CLOSE" : "CLOSE", ptype, vol, op, price, 0, 0, pr, cm, sw, fe, reason, dur, mfe, mae,
               ti >= 0 ? gTrk[ti].mode : "?", cmt);
      double net = pr + cm + sw + fe;
      if(net < 0) gLastLossTime = TimeCurrent();
      if(!still && ti >= 0) TrkRemove(ti);
      RebuildDayStats();
      Ticker(StringFormat("%s %s %s", still ? "PARCIAL" : "FECHADA", MoneyStr(net), reason));
      DrawExitMark(price, dt, net);
      gVisualDirty = true;
     }
  }

//+------------------------------------------------------------------+
//| VISUAL NO GRAFICO (redesenha so quando a estrutura muda)         |
//+------------------------------------------------------------------+
bool VisualsAllowed()
  {
   if(MQLInfoInteger(MQL_TESTER) && !MQLInfoInteger(MQL_VISUAL_MODE)) return false;
   return true;
  }

color HeatColor(int score, bool isHigh)
  {
   color hot = isHigh ? C'255,70,90' : C'0,255,170';
   color cold = C'70,80,110';
   if(!InpUseHeatmap) return hot;
   return LerpColor(cold, hot, Clamp01((score - 30) / 60.0));
  }

void DrawLevels(Level &arr[], bool isHigh, datetime tEnd)
  {
   int n = ArraySize(arr);
   if(n == 0) return;
   bool used[];
   ArrayResize(used, n);
   ArrayInitialize(used, false);
   int drawn = 0;
   string tag = isHigh ? "BSL" : "SSL";
   while(drawn < InpMaxLiquidityDraw)
     {
      int bi = -1, bs = -1;
      for(int i = 0; i < n; i++) if(!used[i] && arr[i].score > bs) { bs = arr[i].score; bi = i; }
      if(bi < 0 || bs < InpMinScoreToDraw) break;
      used[bi] = true;
      string nm = "GPA_LIQ_" + tag + "_" + IS(drawn);
      color c = HeatColor(arr[bi].score, isHigh);
      ObjectCreate(0, nm, OBJ_TREND, 0, arr[bi].time, arr[bi].price, tEnd, arr[bi].price);
      ObjectSetInteger(0, nm, OBJPROP_COLOR, c);
      ObjectSetInteger(0, nm, OBJPROP_WIDTH, arr[bi].score >= 70 ? 3 : (arr[bi].score >= 55 ? 2 : 1));
      ObjectSetInteger(0, nm, OBJPROP_STYLE, arr[bi].swept ? STYLE_DOT : STYLE_SOLID);
      ObjectSetInteger(0, nm, OBJPROP_RAY_RIGHT, false);
      ObjectSetInteger(0, nm, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, nm, OBJPROP_HIDDEN, true);
      string tn = nm + "_T";
      ObjectCreate(0, tn, OBJ_TEXT, 0, tEnd, arr[bi].price);
      ObjectSetString(0, tn, OBJPROP_TEXT, tag + " " + IS(arr[bi].score));
      ObjectSetInteger(0, tn, OBJPROP_COLOR, c);
      ObjectSetInteger(0, tn, OBJPROP_FONTSIZE, 8);
      ObjectSetString(0, tn, OBJPROP_FONT, "Consolas");
      ObjectSetInteger(0, tn, OBJPROP_ANCHOR, ANCHOR_LEFT);
      ObjectSetInteger(0, tn, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, tn, OBJPROP_HIDDEN, true);
      drawn++;
     }
  }

void DrawVisuals()
  {
   gVisualDirty = false;
   if(!VisualsAllowed()) return;
   ObjectsDeleteAll(0, "GPA_LIQ_");
   ObjectsDeleteAll(0, "GPA_FVG_");
   ObjectsDeleteAll(0, "GPA_CH_");
   datetime t0 = iTime(_Symbol, PERIOD_CURRENT, 0);
   if(t0 == 0) return;
   datetime tEnd = t0 + (datetime)(PeriodSeconds() * InpLiquidityExtendBars);

   if(InpShowLiquidity && gShowLiq)
     {
      DrawLevels(gHighs, true, tEnd);
      DrawLevels(gLows, false, tEnd);
     }

   if(InpShowFVG && gShowFvg)
      for(int i = 0; i < ArraySize(gFvgs); i++)
        {
         if(gFvgs[i].score < InpMinScoreToDraw) continue;
         string nm = "GPA_FVG_" + IS(i);
         color c = gFvgs[i].bull ? C'0,220,150' : C'255,80,110';
         ObjectCreate(0, nm, OBJ_RECTANGLE, 0, gFvgs[i].time, gFvgs[i].top, tEnd, gFvgs[i].bottom);
         ObjectSetInteger(0, nm, OBJPROP_COLOR, c);
         ObjectSetInteger(0, nm, OBJPROP_FILL, InpFVGFilled);
         ObjectSetInteger(0, nm, OBJPROP_BGCOLOR, ColorToARGB(c, (uchar)MathMin(255, MathMax(10, InpFVGAlpha))));
         ObjectSetInteger(0, nm, OBJPROP_BACK, true);
         ObjectSetInteger(0, nm, OBJPROP_SELECTABLE, false);
         ObjectSetInteger(0, nm, OBJPROP_HIDDEN, true);
        }

   if(InpShowChannel && gShowChan && gCh.valid)
     {
      string nm[3]; double p1[3], p2[3];
      nm[0] = "GPA_CH_UP"; nm[1] = "GPA_CH_MID"; nm[2] = "GPA_CH_DN";
      p1[0] = gCh.upStart; p1[1] = gCh.midStart; p1[2] = gCh.dnStart;
      p2[0] = gCh.upEnd;   p2[1] = gCh.midEnd;   p2[2] = gCh.dnEnd;
      color cc = (gCh.trendDir > 0) ? th.good : (gCh.trendDir < 0 ? th.bad : th.warn);
      for(int k = 0; k < 3; k++)
        {
         ObjectCreate(0, nm[k], OBJ_TREND, 0, gCh.tStart, p1[k], gCh.tEnd, p2[k]);
         ObjectSetInteger(0, nm[k], OBJPROP_COLOR, cc);
         ObjectSetInteger(0, nm[k], OBJPROP_STYLE, k == 1 ? STYLE_DOT : STYLE_SOLID);
         ObjectSetInteger(0, nm[k], OBJPROP_WIDTH, 1);
         ObjectSetInteger(0, nm[k], OBJPROP_RAY_RIGHT, true);
         ObjectSetInteger(0, nm[k], OBJPROP_SELECTABLE, false);
         ObjectSetInteger(0, nm[k], OBJPROP_HIDDEN, true);
        }
     }
   ChartRedraw(0);
  }

void DrawEntryArrow(int dir, string mode)
  {
   if(!VisualsAllowed()) return;
   datetime t = iTime(_Symbol, PERIOD_CURRENT, 0);
   double px = (dir > 0) ? SymbolInfoDouble(_Symbol, SYMBOL_ASK) : SymbolInfoDouble(_Symbol, SYMBOL_BID);
   string nm = "GPA_ENTRY_" + IS((long)t) + "_" + IS((long)GetTickCount());
   ObjectCreate(0, nm, OBJ_ARROW, 0, t, px);
   ObjectSetInteger(0, nm, OBJPROP_ARROWCODE, dir > 0 ? 233 : 234);
   ObjectSetInteger(0, nm, OBJPROP_COLOR, dir > 0 ? InpBuyArrowColor : InpSellArrowColor);
   ObjectSetInteger(0, nm, OBJPROP_WIDTH, 2);
   ObjectSetInteger(0, nm, OBJPROP_ANCHOR, dir > 0 ? ANCHOR_TOP : ANCHOR_BOTTOM);
   ObjectSetString(0, nm, OBJPROP_TEXT, mode);
   ObjectSetInteger(0, nm, OBJPROP_HIDDEN, true);
   ChartRedraw(0);
  }

void DrawExitMark(double price, datetime t, double net)
  {
   if(!VisualsAllowed()) return;
   string nm = "GPA_EXIT_" + IS((long)t) + "_" + IS((long)GetTickCount());
   ObjectCreate(0, nm, OBJ_TEXT, 0, t, price);
   ObjectSetString(0, nm, OBJPROP_TEXT, "x " + MoneyStr(net));
   ObjectSetInteger(0, nm, OBJPROP_COLOR, net >= 0 ? th.good : th.bad);
   ObjectSetInteger(0, nm, OBJPROP_FONTSIZE, 8);
   ObjectSetString(0, nm, OBJPROP_FONT, "Consolas");
   ObjectSetInteger(0, nm, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, nm, OBJPROP_HIDDEN, true);
  }

//+------------------------------------------------------------------+
//| HUD FUTURISTA                                                    |
//+------------------------------------------------------------------+
#define PANEL_OBJ "GPA_Panel"

struct HitBox { int x; int y; int w; int h; int id; };

int      gPW = 520, gPH = 700, gPHmin = 64;
int      gPX = 20, gPY = 24, gOp = 235;
bool     gPanelMin = false, gPanelReady = false;
int      gTab = 0;
HitBox   gHit[40];
int      gHitN = 0;
int      gHover = -1;
bool     gDrag = false, gPrevDown = false, gInside = false;
int      gDragDX = 0, gDragDY = 0;
uint     gCloseArm = 0;
uint     gLastPnlSample = 0;

void ApplyTheme()
  {
   switch(InpPanelTheme)
     {
      case THEME_MATRIX:
         th.bg1 = C'2,10,6';    th.bg2 = C'6,26,15';   th.accent = C'0,255,120';  th.accent2 = C'190,255,0';
         th.good = C'0,255,120'; th.bad = C'255,70,70'; th.warn = C'255,200,0';    th.text = C'210,255,225';
         th.dim = C'90,140,105'; th.line = C'22,64,40'; break;
      case THEME_SOLAR:
         th.bg1 = C'14,8,4';    th.bg2 = C'36,19,8';   th.accent = C'255,170,0';  th.accent2 = C'255,80,40';
         th.good = C'120,255,120'; th.bad = C'255,60,60'; th.warn = C'255,225,70'; th.text = C'255,238,215';
         th.dim = C'155,122,90'; th.line = C'74,46,20'; break;
      case THEME_ICE:
         th.bg1 = C'6,12,22';   th.bg2 = C'14,30,50';  th.accent = C'140,220,255'; th.accent2 = C'185,140,255';
         th.good = C'90,255,200'; th.bad = C'255,110,130'; th.warn = C'255,215,120'; th.text = C'235,245,255';
         th.dim = C'120,145,175'; th.line = C'32,54,84'; break;
      default:
         th.bg1 = C'5,8,20';    th.bg2 = C'14,20,46';  th.accent = C'0,229,255';  th.accent2 = C'255,45,149';
         th.good = C'0,255,163'; th.bad = C'255,59,92'; th.warn = C'255,184,0';    th.text = C'222,236,255';
         th.dim = C'112,132,168'; th.line = C'28,40,78'; break;
     }
  }

//--- primitivas ------------------------------------------------------
void PT(int x, int y, string s, color c, int size = 10, bool bold = false, int align = 0, bool mono = true)
  {
   canvas.FontSet(mono ? "Consolas" : "Bahnschrift", size, bold ? FW_BOLD : FW_NORMAL);
   int w = canvas.TextWidth(s);
   if(align == 1) x -= w / 2;
   else if(align == 2) x -= w;
   canvas.TextOut(x, y, s, AR(c, 255));
  }

void Fill(int x, int y, int w, int h, color c)
  {
   if(w <= 0 || h <= 0) return;
   canvas.FillRectangle(x, y, x + w - 1, y + h - 1, AR(c, gOp));
  }

void Frame(int x, int y, int w, int h, color c)
  {
   uint k = AR(c, 255);
   int x2 = x + w - 1, y2 = y + h - 1, ch = 4;
   canvas.Line(x + ch, y, x2 - ch, y, k);   canvas.Line(x2 - ch, y, x2, y + ch, k);
   canvas.Line(x2, y + ch, x2, y2 - ch, k); canvas.Line(x2, y2 - ch, x2 - ch, y2, k);
   canvas.Line(x2 - ch, y2, x + ch, y2, k); canvas.Line(x + ch, y2, x, y2 - ch, k);
   canvas.Line(x, y2 - ch, x, y + ch, k);   canvas.Line(x, y + ch, x + ch, y, k);
  }

void HitAdd(int x, int y, int w, int h, int id)
  {
   if(gHitN >= 40) return;
   gHit[gHitN].x = x; gHit[gHitN].y = y; gHit[gHitN].w = w; gHit[gHitN].h = h; gHit[gHitN].id = id;
   gHitN++;
  }

int HitAt(int mx, int my)
  {
   for(int i = gHitN - 1; i >= 0; i--)
      if(mx >= gHit[i].x && mx < gHit[i].x + gHit[i].w && my >= gHit[i].y && my < gHit[i].y + gHit[i].h) return gHit[i].id;
   return -1;
  }

void Btn(int x, int y, int w, int h, string label, int id, bool active, color acc)
  {
   bool hov = (gHover == id);
   color fill = active ? LerpColor(th.bg2, acc, 0.38) : (hov ? LerpColor(th.bg2, acc, 0.20) : LerpColor(th.bg1, th.line, 0.55));
   Fill(x, y, w, h, fill);
   Frame(x, y, w, h, (active || hov) ? acc : th.line);
   PT(x + w / 2, y + (h - 13) / 2, label, active ? th.text : (hov ? acc : th.dim), 9, true, 1, false);
   HitAdd(x, y, w, h, id);
  }

void Section(int x, int y, int w, string t)
  {
   Fill(x, y + 3, 3, 10, th.accent);
   PT(x + 10, y + 1, t, th.accent, 9, true, 0, false);
   int tw = canvas.TextWidth(t);
   canvas.Line(x + 18 + tw, y + 8, x + w, y + 8, AR(th.line, 255));
  }

void Bar(int x, int y, int w, int h, double v, color c, double marker = -1)
  {
   Fill(x, y, w, h, LerpColor(th.bg1, th.line, 0.65));
   int fw = (int)(w * Clamp01(v));
   if(fw > 0) { Fill(x, y, fw, h, c); Fill(x, y, fw, 1, LerpColor(c, clrWhite, 0.45)); }
   if(marker >= 0)
     {
      int mx = x + (int)(w * Clamp01(marker));
      canvas.Line(mx, y - 2, mx, y + h + 1, AR(th.text, 255));
     }
  }

void Led(int x, int y, bool ok, string label)
  {
   color c = ok ? th.good : th.bad;
   canvas.FillCircle(x + 7, y + 7, 7, AR(LerpColor(th.bg1, c, 0.30), gOp));
   canvas.FillCircle(x + 7, y + 7, 4, AR(c, 255));
   canvas.FillCircle(x + 6, y + 6, 1, AR(clrWhite, 255));
   PT(x + 20, y, label, ok ? th.text : th.dim, 10, false, 0);
  }

void Pill(int x, int y, int w, int h, string t, color c)
  {
   Fill(x, y, w, h, LerpColor(th.bg1, c, 0.22));
   Frame(x, y, w, h, c);
   PT(x + w / 2, y + (h - 13) / 2, t, c, 9, true, 1, false);
  }

void KV(int x, int y, int w, string k, string v, color c)
  {
   PT(x, y, k, th.dim, 10, false, 0);
   PT(x + w, y, v, c, 10, true, 2);
  }

void Gauge(int cx, int cy, int r, double v, color clr, string big, string sub)
  {
   int segs = 40;
   for(int i = 0; i < segs; i++)
     {
      double a1 = M_PI + M_PI * i / segs, a2 = M_PI + M_PI * (i + 1) / segs;
      bool on = ((i + 0.5) / segs) <= v;
      color c = on ? LerpColor(th.accent2, clr, (double)i / segs) : th.line;
      for(int k = 0; k < 6; k++)
        {
         int rr = r - k;
         canvas.LineAA(cx + (int)(rr * MathCos(a1)), cy + (int)(rr * MathSin(a1)),
                       cx + (int)(rr * MathCos(a2)), cy + (int)(rr * MathSin(a2)), AR(c, 255));
        }
     }
   double na = M_PI + M_PI * Clamp01(v);
   canvas.LineAA(cx, cy, cx + (int)((r - 12) * MathCos(na)), cy + (int)((r - 12) * MathSin(na)), AR(th.text, 255));
   canvas.FillCircle(cx, cy, 5, AR(clr, 255));
   PT(cx, cy - 34, big, th.text, 20, true, 1, false);
   PT(cx, cy + 10, sub, th.dim, 9, false, 1);
  }

void Spark(int x, int y, int w, int h)
  {
   Fill(x, y, w, h, LerpColor(th.bg1, th.bg2, 0.5));
   Frame(x, y, w, h, th.line);
   if(gPnlN < 2) { PT(x + w / 2, y + h / 2 - 6, "coletando dados...", th.dim, 9, false, 1); return; }
   double mn = 0, mx = 0;
   for(int i = 0; i < gPnlN; i++) { mn = MathMin(mn, gPnlHist[i]); mx = MathMax(mx, gPnlHist[i]); }
   if(mx - mn < 0.5) { mx += 0.25; mn -= 0.25; }
   int zy = y + h - 4 - (int)((0 - mn) / (mx - mn) * (h - 8));
   for(int xx = x + 2; xx < x + w - 2; xx += 6) canvas.Line(xx, zy, xx + 2, zy, AR(th.dim, 255));
   color c = (gPnlHist[gPnlN - 1] >= 0) ? th.good : th.bad;
   for(int i = 0; i < gPnlN - 1; i++)
     {
      int x1 = x + 3 + (int)((double)i * (w - 6) / (gPnlN - 1)), x2 = x + 3 + (int)((double)(i + 1) * (w - 6) / (gPnlN - 1));
      int y1 = y + h - 4 - (int)((gPnlHist[i] - mn) / (mx - mn) * (h - 8));
      int y2 = y + h - 4 - (int)((gPnlHist[i + 1] - mn) / (mx - mn) * (h - 8));
      canvas.LineAA(x1, y1, x2, y2, AR(c, 255));
     }
  }

void PnlSample()
  {
   double v = gDayRealized;
   if(gPnlN < 120) { gPnlHist[gPnlN] = v; gPnlN++; }
   else { for(int i = 0; i < 119; i++) gPnlHist[i] = gPnlHist[i + 1]; gPnlHist[119] = v; }
  }

color PnlColor(double v) { return (v >= 0) ? th.good : th.bad; }

//--- estrutura do quadro ---------------------------------------------
void PanelBackground(int W, int H)
  {
   for(int y = 0; y < H; y += 2)
     {
      color c = LerpColor(th.bg1, th.bg2, (double)y / MathMax(H - 1, 1));
      canvas.FillRectangle(0, y, W - 1, y + 1, AR(c, gOp));
     }
   color gc = LerpColor(th.bg2, th.line, 0.35);
   for(int x = 0; x < W; x += 36) canvas.Line(x, 0, x, H - 1, AR(gc, gOp));
   for(int y = 0; y < H; y += 36) canvas.Line(0, y, W - 1, y, AR(gc, gOp));
   int sy = (int)((GetTickCount() / 18) % (uint)MathMax(H, 1));           // scanline animada
   canvas.Line(0, sy, W - 1, sy, AR(LerpColor(th.bg2, th.accent, 0.10), gOp));
   Frame(0, 0, W, H, LerpColor(th.line, th.accent, 0.45));
   uint k = AR(th.accent, 255); int L = 16;                                 // colchetes de canto
   canvas.Line(0, 0, L, 0, k); canvas.Line(0, 0, 0, L, k);
   canvas.Line(W - 1, 0, W - 1 - L, 0, k); canvas.Line(W - 1, 0, W - 1, L, k);
   canvas.Line(0, H - 1, L, H - 1, k); canvas.Line(0, H - 1, 0, H - 1 - L, k);
   canvas.Line(W - 1, H - 1, W - 1 - L, H - 1, k); canvas.Line(W - 1, H - 1, W - 1, H - 1 - L, k);
  }

void PanelHeader(int W)
  {
   int cx = 32, cy = 30;
   for(int i = 0; i < 6; i++)                                               // logo hexagonal
     {
      double a1 = M_PI / 3.0 * i - M_PI / 6.0, a2 = M_PI / 3.0 * (i + 1) - M_PI / 6.0;
      canvas.LineAA(cx + (int)(17 * MathCos(a1)), cy + (int)(17 * MathSin(a1)), cx + (int)(17 * MathCos(a2)), cy + (int)(17 * MathSin(a2)), AR(th.accent, 255));
      canvas.LineAA(cx + (int)(9 * MathCos(a1)),  cy + (int)(9 * MathSin(a1)),  cx + (int)(9 * MathCos(a2)),  cy + (int)(9 * MathSin(a2)),  AR(th.accent2, 255));
     }
   canvas.FillCircle(cx, cy, 3, AR(th.text, 255));
   PT(60, 9, "GALACTIC PRICE ACTION", th.text, 13, true, 0, false);
   PT(60, 33, "v" + GPA_VERSION + "  |  " + _Symbol + "  |  RUN " + StringSubstr(gRunID, 0, 6), th.dim, 9, false, 0);

   string st = StatusText();
   color sc = th.good;
   if(st == "PAUSADO" || st == "COOLDOWN" || st == "EM POSICAO") sc = th.warn;
   if(st == "BLOQUEADO" || st == "META/LIMITE") sc = th.bad;
   int px = W - 34 - 10 - 140, py = 16;
   Fill(px, py, 140, 26, LerpColor(th.bg1, sc, 0.22));
   Frame(px, py, 140, 26, sc);
   bool pulse = ((GetTickCount() / 500) % 2) == 0;
   canvas.FillCircle(px + 14, py + 13, pulse ? 5 : 3, AR(sc, 255));
   PT(px + 82, py + 6, st, sc, 9, true, 1, false);

   bool hov = (gHover == 1);                                                // minimizar
   Fill(W - 34, 16, 24, 26, hov ? LerpColor(th.bg2, th.accent, 0.25) : LerpColor(th.bg1, th.line, 0.55));
   Frame(W - 34, 16, 24, 26, hov ? th.accent : th.line);
   canvas.Line(W - 28, 29, W - 16, 29, AR(th.text, 255));
   if(gPanelMin) canvas.Line(W - 22, 23, W - 22, 35, AR(th.text, 255));
   HitAdd(W - 34, 16, 24, 26, 1);

   int sx = (int)((GetTickCount() / 5) % (uint)W);                          // varredura no rodape do header
   canvas.Line(0, 58, W - 1, 58, AR(th.line, 255));
   for(int i = 0; i < 60; i++)
     {
      int xx = sx - i; if(xx < 0 || xx >= W) continue;
      canvas.Line(xx, 58, xx, 58, AR(LerpColor(th.line, th.accent, 1.0 - i / 60.0), 255));
     }
  }

void PanelTabs(int W)
  {
   string names[4]; names[0] = "CORE"; names[1] = "SINAIS"; names[2] = "RISCO"; names[3] = "SISTEMA";
   int x0 = 18, tw = (W - 36) / 4, y = 66;
   for(int i = 0; i < 4; i++)
     {
      int x = x0 + i * tw;
      bool act = (gTab == i), hov = (gHover == 10 + i);
      if(act) Fill(x, y, tw - 4, 24, LerpColor(th.bg2, th.accent, 0.16));
      else if(hov) Fill(x, y, tw - 4, 24, LerpColor(th.bg2, th.line, 0.5));
      PT(x + (tw - 4) / 2, y + 5, names[i], act ? th.accent : (hov ? th.text : th.dim), 9, true, 1, false);
      if(act) Fill(x, y + 23, tw - 4, 2, th.accent);
      HitAdd(x, y, tw - 4, 26, 10 + i);
     }
  }

void PanelFooter(int W, int H)
  {
   int y = H - 66, x = 18;
   Btn(x, y, 104, 30, gPaused ? "RETOMAR" : "PAUSAR", 20, gPaused, th.warn);
   bool armed = (gCloseArm != 0 && GetTickCount() - gCloseArm < 3000);
   Btn(x + 112, y, 112, 30, armed ? "CONFIRMAR?" : "FECHAR TUDO", 21, armed, th.bad);
   Btn(x + 232, y, 72, 30, "LIQ", 22, gShowLiq, th.accent);
   Btn(x + 312, y, 72, 30, "CANAL", 23, gShowChan, th.accent);
   Btn(x + 392, y, 72, 30, "FVG", 24, gShowFvg, th.accent);
   canvas.Line(14, H - 28, W - 15, H - 28, AR(th.line, 255));
   canvas.FillCircle(22, H - 15, 3, AR(th.accent, 255));
   PT(32, H - 22, Trunc(gTicker, 64), th.dim, 9, false, 0);
  }

//--- aba CORE ---------------------------------------------------------
void TabCore(int W)
  {
   int X0 = 18, CW = W - 36, y = 98;
   double dayPnl = gDayRealized;
   Section(X0, y, CW, "P&L DO DIA  (realizado, so este EA)");
   PT(X0, y + 20, MoneyStr(dayPnl), PnlColor(dayPnl), 26, true, 0, false);
   PT(X0 + CW, y + 20, "META  +" + DS(InpDailyProfitTarget, 0) + "   LIMITE  -" + DS(InpDailyLossLimit, 0), th.text, 10, false, 2);
   PT(X0 + CW, y + 38, "EM ABERTO (fora do P&L)  " + MoneyStr(gDayFloat), th.dim, 10, false, 2);
   PT(X0 + CW, y + 56, StringFormat("TRADES %d   W %d   L %d", gDayTrades, gDayWins, gDayLosses), th.dim, 10, false, 2);
   int by = y + 84, bh = 12, mid = X0 + CW / 2;
   Fill(X0, by, CW, bh, LerpColor(th.bg1, th.line, 0.65));
   if(dayPnl >= 0 && InpDailyProfitTarget > 0)
      Fill(mid, by, (int)(CW / 2 * Clamp01(dayPnl / InpDailyProfitTarget)), bh, th.good);
   else if(dayPnl < 0 && InpDailyLossLimit > 0)
     {
      int fw = (int)(CW / 2 * Clamp01(-dayPnl / InpDailyLossLimit));
      Fill(mid - fw, by, fw, bh, th.bad);
     }
   canvas.Line(mid, by - 3, mid, by + bh + 2, AR(th.text, 255));
   PT(X0, by + 15, "-" + DS(InpDailyLossLimit, 0), th.dim, 9, false, 0);
   PT(X0 + CW, by + 15, "+" + DS(InpDailyProfitTarget, 0), th.dim, 9, false, 2);
   if(gDayLocked) PT(mid, by + 15, gDayLockReason, th.warn, 9, true, 1, false);

   PT(X0, y + 120, "CURVA DO DIA (realizado)", th.dim, 8, false, 0);
   Spark(X0, y + 134, CW, 60);

   int gy = y + 206;
   Section(X0, gy, CW, "GATES DE ENTRADA");
   int cw3 = CW / 3, ry = gy + 22;
   Led(X0,           ry,      gG.session, "SESSAO");
   Led(X0 + cw3,     ry,      gG.timeOk,  "HORARIO");
   Led(X0 + 2 * cw3, ry,      gG.news,    "NOTICIA");
   Led(X0,           ry + 26, gG.spread,  "SPREAD");
   Led(X0 + cw3,     ry + 26, gG.vol,     "VOLATIL.");
   Led(X0 + 2 * cw3, ry + 26, gG.pos,     "POSICAO");
   Led(X0,           ry + 52, gG.day,     "DIA/LIMITE");
   Led(X0 + cw3,     ry + 52, gG.cool,    "COOLDOWN");
   Led(X0 + 2 * cw3, ry + 52, gG.trade,   "AMBIENTE");

   int sy = gy + 108;
   Section(X0, sy, CW, "ESTRUTURA DE MERCADO (M5)");
   double v = gCh.valid ? gCh.score / 100.0 : 0;
   color gc = !gCh.valid ? th.dim : (gCh.trendDir > 0 ? th.good : (gCh.trendDir < 0 ? th.bad : th.warn));
   Gauge(X0 + 86, sy + 108, 74, v, gc, IS(gCh.valid ? gCh.score : 0), "FORCA DO CANAL");
   int tx = X0 + 196, tw = CW - 196, ty = sy + 26;
   string tr = !gCh.valid ? "--" : (gCh.trendDir > 0 ? "ALTA" : (gCh.trendDir < 0 ? "BAIXA" : "LATERAL"));
   KV(tx, ty, tw, "TENDENCIA", tr, gc);
   KV(tx, ty + 18, tw, "R2 / SLOPE", gCh.valid ? StringFormat("%.2f / %.3f", gCh.r2, gCh.slopeATR) : "--", th.text);
   KV(tx, ty + 36, tw, "POS. NO CANAL", gCh.valid ? DS(gCh.pos * 100, 0) + "%" : "--", th.text);
   KV(tx, ty + 54, tw, "BSL TOP", StringFormat("%s (%d)", DS(BestLevelPrice(true), _Digits), BestLevelScore(true)), th.bad);
   KV(tx, ty + 72, tw, "SSL TOP", StringFormat("%s (%d)", DS(BestLevelPrice(false), _Digits), BestLevelScore(false)), th.good);
   KV(tx, ty + 90, tw, "FVG ATIVOS", StringFormat("%d  (max %d)", ArraySize(gFvgs), BestFvgScore()), th.accent);

   int dy = sy + 146;
   Section(X0, dy, CW, "ULTIMA DECISAO");
   color dc = (gLastDecision == "TRADE") ? th.good : (gLastDecision == "BLOCKED" || gLastDecision == "REJECTED" ? th.warn : th.dim);
   PT(X0, dy + 20, gLastDecision, dc, 12, true, 0, false);
   PT(X0 + 130, dy + 22, gLastReason, th.text, 10, false, 0);
   PT(X0, dy + 42, StringFormat("modo %s   score %.0f   dir %s   eval #%d", gLastMode, gLastScore, gLastDir > 0 ? "BUY" : (gLastDir < 0 ? "SELL" : "-"), (int)gEvalID), th.dim, 10, false, 0);
  }

//--- aba SINAIS --------------------------------------------------------
int TopIdxLevel(Level &arr[], bool &used[], int n)
  {
   int bi = -1, bs = -1;
   for(int i = 0; i < n; i++) if(!used[i] && arr[i].score > bs) { bs = arr[i].score; bi = i; }
   if(bi >= 0) used[bi] = true;
   return bi;
  }

void TabSignals(int W)
  {
   int X0 = 18, CW = W - 36, y = 98;
   Section(X0, y, CW, "RADAR DE MODOS  (linha branca = score minimo)");
   string tt[3]; tt[0] = "A  SWEEP"; tt[1] = "B  FVG"; tt[2] = "C  BOUNCE";
   int cw = (CW - 20) / 3;
   for(int m = 0; m < 3; m++)
     {
      int x = X0 + m * (cw + 10), cy = y + 22, ch = 170;
      string st = gModeState[m];
      color sc = (st == "HIT") ? th.good : (st == "ARMED" ? th.warn : (st == "OFF" ? th.line : th.dim));
      Fill(x, cy, cw, ch, LerpColor(th.bg1, th.bg2, 0.6));
      Frame(x, cy, cw, ch, (st == "HIT" || st == "ARMED") ? sc : th.line);
      PT(x + 10, cy + 8, tt[m], th.text, 10, true, 0, false);
      Pill(x + cw - 58, cy + 30, 50, 18, st, sc);
      double mn = InpMinEntryScore / 100.0;
      PT(x + 10, cy + 34, "BUY", th.good, 9, true, 0, false);
      Bar(x + 10, cy + 58, cw - 20, 10, gModeBuy[m] / 100.0, th.good, mn);
      PT(x + cw - 10, cy + 70, DS(gModeBuy[m], 0), th.text, 9, false, 2);
      PT(x + 10, cy + 88, "SELL", th.bad, 9, true, 0, false);
      Bar(x + 10, cy + 112, cw - 20, 10, gModeSell[m] / 100.0, th.bad, mn);
      PT(x + cw - 10, cy + 124, DS(gModeSell[m], 0), th.text, 9, false, 2);
      string nt = gModeNote[m];
      PT(x + 10, cy + 142, Trunc(nt, 22), th.dim, 8, false, 0);
      if(StringLen(nt) > 22) PT(x + 10, cy + 154, Trunc(StringSubstr(nt, 20), 22), th.dim, 8, false, 0);
     }

   int ly = y + 204;
   Section(X0, ly, CW, "LIQUIDEZ E FVG (top por score)");
   PT(X0, ly + 20, "TIPO", th.dim, 8, false, 0);
   PT(X0 + 90, ly + 20, "PRECO / ZONA", th.dim, 8, false, 0);
   PT(X0 + 330, ly + 20, "SCORE", th.dim, 8, false, 2);
   PT(X0 + CW, ly + 20, "DIST ATR", th.dim, 8, false, 2);
   int row = 0;
   int nH = ArraySize(gHighs), nL = ArraySize(gLows);
   bool uh[], ul[];
   ArrayResize(uh, MathMax(nH, 1)); ArrayResize(ul, MathMax(nL, 1));
   ArrayInitialize(uh, false); ArrayInitialize(ul, false);
   for(int r = 0; r < 3; r++)
     {
      int i = TopIdxLevel(gHighs, uh, nH);
      if(i < 0) break;
      int yy = ly + 36 + row * 17;
      PT(X0, yy, "BSL", th.bad, 10, true, 0);
      PT(X0 + 90, yy, DS(gHighs[i].price, _Digits), th.text, 10, false, 0);
      PT(X0 + 330, yy, IS(gHighs[i].score), th.text, 10, false, 2);
      PT(X0 + CW, yy, DS(gHighs[i].distATR, 2), th.dim, 10, false, 2);
      row++;
     }
   for(int r = 0; r < 3; r++)
     {
      int i = TopIdxLevel(gLows, ul, nL);
      if(i < 0) break;
      int yy = ly + 36 + row * 17;
      PT(X0, yy, "SSL", th.good, 10, true, 0);
      PT(X0 + 90, yy, DS(gLows[i].price, _Digits), th.text, 10, false, 0);
      PT(X0 + 330, yy, IS(gLows[i].score), th.text, 10, false, 2);
      PT(X0 + CW, yy, DS(gLows[i].distATR, 2), th.dim, 10, false, 2);
      row++;
     }
   int nF = 0;
   for(int i = 0; i < ArraySize(gFvgs) && nF < 2; i++)
     {
      int yy = ly + 36 + row * 17;
      PT(X0, yy, gFvgs[i].bull ? "FVG+" : "FVG-", gFvgs[i].bull ? th.good : th.bad, 10, true, 0);
      PT(X0 + 90, yy, DS(gFvgs[i].bottom, _Digits) + " - " + DS(gFvgs[i].top, _Digits), th.text, 10, false, 0);
      PT(X0 + 330, yy, IS(gFvgs[i].score), th.text, 10, false, 2);
      PT(X0 + CW, yy, "fill " + DS(gFvgs[i].fill * 100, 0) + "%", th.dim, 10, false, 2);
      row++; nF++;
     }
   if(row == 0) PT(X0, ly + 40, "aguardando estrutura M5...", th.dim, 10, false, 0);

   int ey = ly + 36 + 8 * 17 + 8;
   Section(X0, ey, CW, "ULTIMA AVALIACAO M1");
   color dc = (gLastDecision == "TRADE") ? th.good : (gLastDecision == "BLOCKED" ? th.warn : th.dim);
   PT(X0, ey + 20, gLastDecision + "  /  " + gLastReason, dc, 11, true, 0, false);
   PT(X0, ey + 42, StringFormat("melhor score %.0f  |  minimo %d  |  eval #%d", gLastScore, InpMinEntryScore, (int)gEvalID), th.dim, 10, false, 0);
  }

//--- aba RISCO -----------------------------------------------------------
void TabRisk(int W)
  {
   int X0 = 18, CW = W - 36, y = 98, half = CW / 2 - 10;
   Section(X0, y, CW, "CONTA");
   double bal = AccountInfoDouble(ACCOUNT_BALANCE), eq = AccountInfoDouble(ACCOUNT_EQUITY);
   double mg = AccountInfoDouble(ACCOUNT_MARGIN), fm = AccountInfoDouble(ACCOUNT_MARGIN_FREE), ml = AccountInfoDouble(ACCOUNT_MARGIN_LEVEL);
   KV(X0, y + 22, half, "SALDO", DS(bal), th.text);
   KV(X0 + half + 20, y + 22, half, "EQUITY", DS(eq), PnlColor(eq - bal));
   KV(X0, y + 42, half, "MARGEM", DS(mg), th.text);
   KV(X0 + half + 20, y + 42, half, "LIVRE", DS(fm), th.text);
   KV(X0, y + 62, half, "NIVEL MARGEM", ml > 0 ? DS(ml, 0) + "%" : "--", th.text);
   KV(X0 + half + 20, y + 62, half, "LOTE", DS(NormalizeLots(InpLots), 2), th.text);

   int my = y + 96;
   Section(X0, my, CW, "MERCADO");
   double spr = (double)SymbolInfoInteger(_Symbol, SYMBOL_SPREAD);
   PT(X0, my + 22, StringFormat("SPREAD %d / %d pts", (int)spr, InpMaxSpreadPoints), th.text, 10, false, 0);
   Bar(X0 + 230, my + 24, CW - 230, 10, spr / MathMax(InpMaxSpreadPoints, 1), spr <= InpMaxSpreadPoints ? th.good : th.bad);
   KV(X0, my + 46, half, "ATR M1 (pts)", DS(gAtrM1 / _Point, 0), th.text);
   KV(X0 + half + 20, my + 46, half, "ATR M5 (pts)", DS(gAtrM5 / _Point, 0), th.text);
   KV(X0, my + 66, half, "TICKS/s", DS(gTickRate, 1), th.text);
   KV(X0 + half + 20, my + 66, half, "LATENCIA ORDEM", IS(gLastLatencyMs) + " ms", th.text);

   int dy = my + 100;
   Section(X0, dy, CW, "DIA");
   KV(X0, dy + 22, half, "TRADES", IS(gDayTrades) + "/" + (InpMaxTradesPerDay > 0 ? IS(InpMaxTradesPerDay) : "inf"), th.text);
   KV(X0 + half + 20, dy + 22, half, "W / L", IS(gDayWins) + " / " + IS(gDayLosses), th.text);
   KV(X0, dy + 42, half, "P&L DIA (FECHADO)", MoneyStr(gDayRealized), PnlColor(gDayRealized));
   KV(X0 + half + 20, dy + 42, half, "ABERTO (nao conta)", MoneyStr(gDayFloat), th.dim);
   int cd = CooldownRemainingSec();
   KV(X0, dy + 62, half, "COOLDOWN", cd > 0 ? IS(cd) + " s" : "livre", cd > 0 ? th.warn : th.good);
   KV(X0 + half + 20, dy + 62, half, "TRAVA", gDayLocked ? gDayLockReason : "livre", gDayLocked ? th.bad : th.good);
   PT(X0, dy + 84, "PROX. NOTICIA  " + NextNewsText(), gG.news ? th.dim : th.warn, 10, false, 0);

   int py = dy + 116;
   Section(X0, py, CW, "POSICAO ABERTA");
   bool any = false;
   for(int i = PositionsTotal() - 1; i >= 0 && !any; i--)
     {
      ulong tk = PositionGetTicket(i);
      if(tk == 0 || !IsMineSel()) continue;
      any = true;
      int ti = TrkFind(tk);
      long type = PositionGetInteger(POSITION_TYPE);
      double pf = PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP);
      double sl = PositionGetDouble(POSITION_SL), tp = PositionGetDouble(POSITION_TP), px = PositionGetDouble(POSITION_PRICE_CURRENT);
      Fill(X0, py + 22, CW, 120, LerpColor(th.bg1, th.bg2, 0.6));
      Frame(X0, py + 22, CW, 120, type == POSITION_TYPE_BUY ? th.good : th.bad);
      PT(X0 + 12, py + 30, (type == POSITION_TYPE_BUY ? "BUY " : "SELL ") + DS(PositionGetDouble(POSITION_VOLUME), 2) + "  #" + IS((long)tk), th.text, 11, true, 0, false);
      PT(X0 + CW - 12, py + 28, MoneyStr(pf), PnlColor(pf), 16, true, 2, false);
      KV(X0 + 12, py + 56, half - 12, "ENTRADA", DS(PositionGetDouble(POSITION_PRICE_OPEN), _Digits), th.text);
      KV(X0 + half + 20, py + 56, half - 12, "ATUAL", DS(px, _Digits), th.text);
      KV(X0 + 12, py + 76, half - 12, "SL", sl > 0 ? DS(sl, _Digits) : "--", th.bad);
      KV(X0 + half + 20, py + 76, half - 12, "TP", tp > 0 ? DS(tp, _Digits) : "--", th.good);
      KV(X0 + 12, py + 96, half - 12, "MFE / MAE", ti >= 0 ? DS(gTrk[ti].mfe, 2) + " / " + DS(gTrk[ti].mae, 2) : "--", th.text);
      string ms = ti >= 0 ? (gTrk[ti].trailOn ? "TRAILING" : (gTrk[ti].beDone ? "BREAK-EVEN" : "INICIAL")) : "--";
      KV(X0 + half + 20, py + 96, half - 12, "ESTADO", ms, th.accent);
     }
   if(!any) PT(X0, py + 26, "sem posicao aberta", th.dim, 10, false, 0);
  }

//--- aba SISTEMA ---------------------------------------------------------
void TabSystem(int W)
  {
   int X0 = 18, CW = W - 36, y = 98;
   Section(X0, y, CW, "TELEMETRIA CSV  (linhas / parte / KB)");
   for(int f = 0; f < TEL_NFAM; f++)
     {
      int yy = y + 22 + f * 17;
      color c = gTelOn[f] ? th.text : th.line;
      canvas.FillCircle(X0 + 5, yy + 6, 3, AR(gTelOn[f] ? th.good : th.line, 255));
      PT(X0 + 16, yy, gFamName[f], c, 9, false, 0);
      PT(X0 + 300, yy, IS(gTelRows[f] + gTelBufN[f]), c, 9, false, 2);
      PT(X0 + 360, yy, "P" + IS(gTelPart[f]), th.dim, 9, false, 2);
      PT(X0 + CW, yy, IS(gTelBytes[f] / 1024) + " KB", th.dim, 9, false, 2);
     }
   int ey = y + 22 + TEL_NFAM * 17 + 10;
   Section(X0, ey, CW, "AMBIENTE");
   PT(X0, ey + 20, "PASTA  " + Trunc(gRunDir, 62), th.dim, 9, false, 0);
   KV(X0, ey + 40, CW, "RUN / INSTANCIA", StringSubstr(gRunID, 0, 8) + " / " + StringSubstr(gInstanceID, 0, 8), th.text);
   KV(X0, ey + 58, CW, "HASH ESTRATEGIA", gStrategyHash, th.text);
   KV(X0, ey + 76, CW, "HORA SERVIDOR / UTC", TimeToString(TimeCurrent(), TIME_SECONDS) + " / " + TimeToString(TimeGMT(), TIME_SECONDS), th.text);
   KV(X0, ey + 94, CW, "UPTIME", StringFormat("%dh %02dm", (int)((GetTickCount64() - gT0) / 3600000), (int)(((GetTickCount64() - gT0) / 60000) % 60)), th.text);
   KV(X0, ey + 112, CW, "TICKS / AVALIACOES", IS((long)gTicks) + " / " + IS(gEvalID), th.text);
   KV(X0, ey + 130, CW, "CONEXAO / ALGO", (TerminalInfoInteger(TERMINAL_CONNECTED) ? "OK" : "OFF") + " / " + (TerminalInfoInteger(TERMINAL_TRADE_ALLOWED) ? "ON" : "OFF"),
      (TerminalInfoInteger(TERMINAL_CONNECTED) && TerminalInfoInteger(TERMINAL_TRADE_ALLOWED)) ? th.good : th.bad);
  }

//--- render ----------------------------------------------------------------
void DrawPanel()
  {
   if(!gPanelReady) return;
   gHitN = 0;
   int W = gPW, H = gPanelMin ? gPHmin : gPH;
   canvas.Erase(0);
   PanelBackground(W, H);
   PanelHeader(W);
   if(!gPanelMin)
     {
      PanelTabs(W);
      switch(gTab)
        {
         case 0: TabCore(W);    break;
         case 1: TabSignals(W); break;
         case 2: TabRisk(W);    break;
         case 3: TabSystem(W);  break;
        }
      PanelFooter(W, H);
     }
   canvas.Update(true);
  }

bool PanelCreate()
  {
   ApplyTheme();
   gOp = (int)MathMax(120, MathMin(255, InpPanelOpacity));
   gPX = InpPanelX; gPY = InpPanelY; gPanelMin = InpPanelStartMinimized;
   if(!canvas.CreateBitmapLabel(PANEL_OBJ, gPX, gPY, gPW, gPanelMin ? gPHmin : gPH, COLOR_FORMAT_ARGB_NORMALIZE))
     {
      TEL_Diag("ERROR", "PANEL_CREATE", "Falha ao criar canvas", IS(GetLastError()));
      return false;
     }
   ObjectSetInteger(0, PANEL_OBJ, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, PANEL_OBJ, OBJPROP_ZORDER, 100);
   ChartSetInteger(0, CHART_EVENT_MOUSE_MOVE, true);
   gPanelReady = true;
   return true;
  }

void PanelAction(int id)
  {
   string nm = "id" + IS(id);
   switch(id)
     {
      case 1:
         gPanelMin = !gPanelMin; nm = "MINIMIZE";
         canvas.Resize(gPW, gPanelMin ? gPHmin : gPH);
         break;
      case 10: case 11: case 12: case 13: gTab = id - 10; nm = "TAB"; break;
      case 20: gPaused = !gPaused; nm = "PAUSE"; Ticker(gPaused ? "EA PAUSADO pelo usuario" : "EA retomado"); break;
      case 21:
         nm = "CLOSE_ALL";
         if(gCloseArm != 0 && GetTickCount() - gCloseArm < 3000) { gCloseArm = 0; CloseAllPositions("PANEL"); Ticker("Fechar tudo executado"); }
         else gCloseArm = GetTickCount();
         break;
      case 22: gShowLiq = !gShowLiq; gVisualDirty = true; nm = "TOGGLE_LIQ"; break;
      case 23: gShowChan = !gShowChan; gVisualDirty = true; nm = "TOGGLE_CHANNEL"; break;
      case 24: gShowFvg = !gShowFvg; gVisualDirty = true; nm = "TOGGLE_FVG"; break;
     }
   TEL_UI("CLICK", nm, "tab=" + IS(gTab) + " paused=" + BS(gPaused) + " min=" + BS(gPanelMin), gPX, gPY, "id=" + IS(id));
   DrawPanel();
  }

void PanelMouse(int mx, int my, uint flags)
  {
   if(!InpShowPanel || !gPanelReady) return;
   bool down = ((flags & 1) != 0);
   int lx = mx - gPX, ly = my - gPY, H = gPanelMin ? gPHmin : gPH;
   bool inside = (lx >= 0 && lx < gPW && ly >= 0 && ly < H);
   int hid = inside ? HitAt(lx, ly) : -1;
   if(hid != gHover) gHover = hid;
   if(inside != gInside && !gDrag) { gInside = inside; ChartSetInteger(0, CHART_MOUSE_SCROLL, !inside); }

   if(gDrag)
     {
      if(down)
        {
         int cw = (int)ChartGetInteger(0, CHART_WIDTH_IN_PIXELS), chh = (int)ChartGetInteger(0, CHART_HEIGHT_IN_PIXELS);
         gPX = (int)MathMax(0, MathMin(cw - 60, mx - gDragDX));
         gPY = (int)MathMax(0, MathMin(chh - 40, my - gDragDY));
         ObjectSetInteger(0, PANEL_OBJ, OBJPROP_XDISTANCE, gPX);
         ObjectSetInteger(0, PANEL_OBJ, OBJPROP_YDISTANCE, gPY);
        }
      else
        {
         gDrag = false;
         ChartSetInteger(0, CHART_MOUSE_SCROLL, !inside);
         TEL_UI("DRAG_END", "panel", "", gPX, gPY);
        }
     }
   else if(down && !gPrevDown && inside)
     {
      if(hid >= 0) PanelAction(hid);
      else if(ly < 58)
        {
         gDrag = true; gDragDX = mx - gPX; gDragDY = my - gPY;
         ChartSetInteger(0, CHART_MOUSE_SCROLL, false);
         TEL_UI("DRAG_START", "panel", "", gPX, gPY);
        }
     }
   gPrevDown = down;
  }

//+------------------------------------------------------------------+
//| Barras novas                                                     |
//+------------------------------------------------------------------+
void OnNewM5()
  {
   UpdateATR();
   TEL_CandleRow("M5", PERIOD_M5, 1);
   AnalyzeStructure();
   TEL_Zones("M5_CLOSE");
   TEL_MarketState("M5_CLOSE");
  }

void OnNewM1()
  {
   UpdateATR();
   TEL_CandleRow("M1", PERIOD_M1, 1);
   RefreshGates();
   EvaluateSignals();
   TEL_MarketState("M1_CLOSE");
   TEL_Risk("M1_SNAPSHOT", 0, 0, 0, 0, 0);
  }

//+------------------------------------------------------------------+
//| Init / Deinit                                                    |
//+------------------------------------------------------------------+
int OnInit()
  {
   gT0 = GetTickCount64();
   gTickRateStamp = GetTickCount();
   gSymClean = SymClean();
   ApplyTheme();

   if(!B3_IsAllowedSymbol(InpAllowedSymbols))
     {
      Print("GPA B3 | EVENT=INIT_FAILED | Reason=SYMBOL_NOT_ALLOWED | Symbol=", _Symbol, " | Allowed=", InpAllowedSymbols);
      return INIT_FAILED;
     }

   if(InpLots < 1 || InpMaxPositions < 1 || SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE) <= 0)
     {
      Print("GPA: parametros invalidos (contratos / max posicoes / tick size)");
      return INIT_PARAMETERS_INCORRECT;
     }

   if(InpTPMode == TP_POINTS && InpTakePointsB3 <= 0)
     {
      Print("GPA: TP em pontos invalido");
      return INIT_PARAMETERS_INCORRECT;
     }

   if(InpSLMode == SL_NONE)
      Print("GPA B3 | AVISO | Sem stop loss: risco aberto (exposicao, gap, margem). Limite diario R$ ", DoubleToString(InpDailyLossLimit, 2),
            " | fecha tudo no limite: ", (string)InpCloseAllOnDailyLimit);

   if((InpTrailingMode == TRAIL_MONEY_HWM && InpTrailingStartMoney <= 0) ||
      (InpTrailingMode == TRAIL_POINTS && InpTrailDistancePoints <= 0) || InpTrailStartPoints < 0 || InpTrailStepPoints < 0)
     {
      Print("GPA: parametros de trailing invalidos");
      return INIT_PARAMETERS_INCORRECT;
     }
   ParseTrailTiers();

   trade.SetExpertMagicNumber(InpMagicNumber);
   trade.SetDeviationInPoints(InpSlippagePoints);
   trade.SetAsyncMode(false);
   InitFilling();

   hAtrM1 = iATR(_Symbol, PERIOD_M1, 14);
   hAtrM5 = iATR(_Symbol, PERIOD_M5, 14);
   if(hAtrM1 == INVALID_HANDLE || hAtrM5 == INVALID_HANDLE)
     {
      Print("GPA: falha ao criar handles ATR err=", GetLastError());
      return INIT_FAILED;
     }

   gShowLiq = InpShowLiquidity; gShowChan = InpShowChannel; gShowFvg = InpShowFVG;

   TEL_Init();
   NewsRefresh(true);
   RebuildDayStats();
   SyncTrackers();
   UpdateATR();
   AnalyzeStructure();
   RefreshGates();
   TEL_Zones("INIT");
   TEL_MarketState("INIT");
   TEL_Risk("INIT", 0, 0, 0, 0, 0);

   if(CountMyPositions() > 0)
      TEL_Diag("INFO", "ADOPT", "Posicoes existentes adotadas pelo EA", "n=" + IS(CountMyPositions()));

   if(InpShowPanel && VisualsAllowed()) PanelCreate();
   ChartSetInteger(0, CHART_EVENT_OBJECT_CREATE, true);
   ChartSetInteger(0, CHART_EVENT_OBJECT_DELETE, true);

   if(MQLInfoInteger(MQL_TESTER)) EventSetTimer(30);   // tester: timer de 250 ms dispara 130 mil vezes por noite sem ticks e trava o teste
   else EventSetMillisecondTimer(250);
   gVisualDirty = true;
   Ticker("GPA v" + GPA_VERSION + " online - run " + StringSubstr(gRunID, 0, 6));
   PrintFormat("GPA v%s iniciado | %s | magic %d | telemetria: %s", GPA_VERSION, _Symbol, InpMagicNumber, gRunDir);
   return INIT_SUCCEEDED;
  }

void OnDeinit(const int reason)
  {
   EventKillTimer();
   TEL_Deinit(reason);
   if(gPanelReady) { canvas.Destroy(); gPanelReady = false; }
   ObjectsDeleteAll(0, "GPA_");
   ChartSetInteger(0, CHART_MOUSE_SCROLL, true);
   if(hAtrM1 != INVALID_HANDLE) IndicatorRelease(hAtrM1);
   if(hAtrM5 != INVALID_HANDLE) IndicatorRelease(hAtrM5);
   ChartRedraw(0);
  }

//+------------------------------------------------------------------+
//| Tick                                                             |
//+------------------------------------------------------------------+
void OnTick()
  {
   if(LZEod_Tick(InpMagicNumber, InpMagicNumber, InpSlippagePoints)) return;   // fechamento do dia (B3)
   gTicks++; gTickRateCount++;
   DayRolloverCheck();
   MqlTick tk;
   if(!SymbolInfoTick(_Symbol, tk)) return;

   ManagePositions();
   CheckDailyLimits();
   TEL_TickRow(tk);

   datetime t5 = iTime(_Symbol, PERIOD_M5, 0);
   if(t5 > 0 && t5 != gLastM5) { gLastM5 = t5; OnNewM5(); }
   datetime t1 = iTime(_Symbol, PERIOD_M1, 0);
   if(t1 > 0 && t1 != gLastM1) { gLastM1 = t1; OnNewM1(); }
  }

//+------------------------------------------------------------------+
//| Timer (250 ms): painel, flush de CSV, gates, log de posicao      |
//+------------------------------------------------------------------+
void OnTimer()
  {
   uint now = GetTickCount();
   if(now - gTickRateStamp >= 1000)
     {
      gTickRate = (double)gTickRateCount * 1000.0 / (double)(now - gTickRateStamp);
      gTickRateCount = 0; gTickRateStamp = now;
     }
   gDayFloat = MyFloatingPnL();
   RefreshGates();
   NewsRefresh(false);
   if(now - gLastPosLogMs >= 1000) { gLastPosLogMs = now; TEL_PositionRows(); }
   if(now - gLastPnlSample >= 5000) { gLastPnlSample = now; PnlSample(); }
   TEL_FlushAll(false);
   if(gVisualDirty) DrawVisuals();
   if(InpShowPanel && gPanelReady && now - gLastPanelMs >= (uint)MathMax(100, InpPanelUpdateMs))
     {
      gLastPanelMs = now;
      DrawPanel();
     }
  }

//+------------------------------------------------------------------+
//| Transacoes                                                       |
//+------------------------------------------------------------------+
void OnTradeTransaction(const MqlTradeTransaction &trans, const MqlTradeRequest &request, const MqlTradeResult &result)
  {
   if(trans.symbol != "" && trans.symbol != _Symbol) return;
   uint rc = 0; string cm = "state=" + EnumToString(trans.order_state);
   if(trans.type == TRADE_TRANSACTION_REQUEST) { rc = result.retcode; cm = result.comment; }
   TEL_Exec("TX:" + EnumToString(trans.type), 0, "-", trans.volume, trans.price, trans.price_sl, trans.price_tp, 0, rc, cm,
            trans.order, trans.deal, trans.position, 0, 0, 0, true);
   if(trans.type == TRADE_TRANSACTION_DEAL_ADD && trans.deal > 0) OnDealAdded(trans.deal);
  }

//+------------------------------------------------------------------+
//| Eventos de grafico                                               |
//+------------------------------------------------------------------+
void OnChartEvent(const int id, const long &lparam, const double &dparam, const string &sparam)
  {
   if(id == CHARTEVENT_MOUSE_MOVE) { PanelMouse((int)lparam, (int)dparam, (uint)StringToInteger(sparam)); return; }
   if(!gTelOn[F_CHART]) return;

   string name = "";
   switch(id)
     {
      case CHARTEVENT_CLICK:        name = "CLICK"; break;
      case CHARTEVENT_KEYDOWN:      name = "KEYDOWN"; break;
      case CHARTEVENT_OBJECT_CLICK: name = "OBJECT_CLICK"; break;
      case CHARTEVENT_OBJECT_CREATE:name = "OBJECT_CREATE"; break;
      case CHARTEVENT_OBJECT_DELETE:name = "OBJECT_DELETE"; break;
      case CHARTEVENT_OBJECT_DRAG:  name = "OBJECT_DRAG"; break;
      case CHARTEVENT_OBJECT_CHANGE:name = "OBJECT_CHANGE"; break;
      case CHARTEVENT_OBJECT_ENDEDIT:name = "OBJECT_ENDEDIT"; break;
      case CHARTEVENT_CHART_CHANGE: name = "CHART_CHANGE"; break;
      default: return;
     }
   if(StringFind(sparam, "GPA_") == 0) return;      // ignora objetos do proprio EA

   string detail = "";
   if(id == CHARTEVENT_CHART_CHANGE)
      detail = StringFormat("w=%d h=%d firstBar=%d visBars=%d period=%d scaleFix=%d",
                            (int)ChartGetInteger(0, CHART_WIDTH_IN_PIXELS), (int)ChartGetInteger(0, CHART_HEIGHT_IN_PIXELS),
                            (int)ChartGetInteger(0, CHART_FIRST_VISIBLE_BAR), (int)ChartGetInteger(0, CHART_VISIBLE_BARS),
                            (int)Period(), (int)ChartGetInteger(0, CHART_SCALEFIX));
   TEL_Emit(F_CHART, name + ";" + IS(lparam) + ";" + DS(dparam, 5) + ";" + SafeStr(sparam) + ";" + SafeStr(detail));
   if(id == CHARTEVENT_CHART_CHANGE) gVisualDirty = true;
  }