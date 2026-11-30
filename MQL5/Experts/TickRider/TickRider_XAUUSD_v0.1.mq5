//+------------------------------------------------------------------+
//| TickRider_XAUUSD_v0.1.mq5                                          |
//| EA DE PESQUISA (nao producao). Hipotese NAO comprovada.            |
//|                                                                    |
//| ORIGEM: estudo do MicroMomentum v2.98 (impulso em ticks + TP curto |
//| + recoil/escape + freio de crash) e dos achados do CompressBreakout|
//| (a direcao da tendencia lenta separa lucro de prejuizo).           |
//|                                                                    |
//| TESE (hipotese): impulsos rapidos de ticks, tomados SO a favor da  |
//| tendencia lenta (EMA D1/H4), com alvo curto e saida inteligente,   |
//| dao muitas operacoes por dia com taxa de acerto alta e cauda menor |
//| que a do impulso sem filtro.                                       |
//|                                                                    |
//| NAO TEM: martingale, recovery, escada de lote, piramidagem.        |
//| Stop Loss existe e fica DESLIGADO por padrao (perfil do operador). |
//| Sem SL a cauda e controlada por emergencia monetaria, limite       |
//| diario e pausa por perdas -- o risco de gap/margem continua real.  |
//+------------------------------------------------------------------+
#property copyright "Luiz Zanon - build de pesquisa"
#property version   "0.10"
#property strict

#include <Trade/Trade.mqh>

enum ENUM_DIRM { DIRM_BOTH=0, DIRM_BUY=1, DIRM_SELL=2 };

input group "=== 01 Identificacao ==="
input long   InpMagic            = 991201;

input group "=== 02 Impulso (entrada por ticks) ==="
input int    InpMinPts           = 40;         // Impulso minimo (pts)
input int    InpWindowMs         = 1000;       // Janela do impulso (ms)
input int    InpMinTicks         = 4;          // Minimo de ticks na janela
input double InpMaxPullbackPct   = 35;         // Recuo maximo dentro do impulso (%)
input double InpMinDispToSpread  = 1.5;        // Impulso >= N x spread (0 = desliga)
input int    InpMaxImpulsePts    = 0;          // Teto de impulso (anti-pico), 0 = desliga
input int    InpCooldownMs       = 1000;       // Pausa apos entrada/saida
input int    InpMaxPerCandle     = 4;          // Maximo de entradas por vela M1
input int    InpMaxOpen          = 1;          // Maximo de posicoes abertas

input group "=== 02b Modo de entrada ==="
input int    InpEntryMode        = 0;          // 0 = segue o impulso; 1 = RETOMADA apos correcao contra o impulso na janela abaixo
input int    InpPullLookbackSec  = 90;         // Modo 1: janela (s) onde procura a correcao
input int    InpPullMinPts       = 150;        // Modo 1: profundidade minima da correcao (pts) antes da retomada

input group "=== 03 Direcao e tendencia lenta ==="
input ENUM_DIRM InpDirMode       = DIRM_BOTH;
input bool   InpTrendFilter      = true;       // So opera a favor da EMA (compra acima, venda abaixo)
input ENUM_TIMEFRAMES InpTrendTF = PERIOD_D1;
input int    InpTrendEMA         = 20;

input group "=== 04 Lote ==="
input double InpLot              = 0.10;       // Lote fixo (sem escada, sem recovery)

input group "=== 05 Profit / Alvo ==="
input int    InpTP_Pts           = 80;         // Take Profit (pts); 0 = sem TP
input bool   InpTrailEnabled     = true;       // Recuo/trailing de lucro (virtual)
input int    InpTrailArmPts      = 50;         // Arma depois de N pts de lucro
input int    InpTrailDistPts     = 25;         // Sai quando devolve N pts do topo

input group "=== 06 Saida anti-preso (ESCAPE) ==="
input bool   InpEscapeEnabled    = true;
input int    InpEscapeSec        = 10;         // Depois de N s, se esteve no negativo e voltou a >= 0 liquido, sai
input double InpEscapeArmUSD     = 0.30;       // "Esteve no negativo" = liquido <= -N USD

input group "=== 07 Gestao de risco (monetaria) ==="
input double InpEmergencyUSD     = 100;        // Fecha posicao se o liquido <= -N (0 = desliga)
input double InpDailyLossUSD     = 300;        // Para o dia (0 = desliga)
input double InpDailyGoalUSD     = 0;          // Meta diaria: para de abrir (0 = desliga)
input int    InpLossStreak       = 3;          // Pausa apos N perdas seguidas (0 = desliga)
input int    InpLossPauseMin     = 30;
input double InpCommRTPerLot     = 7.0;        // Comissao round-turn por lote 1,0 (IC raw ~US$7)

input group "=== 08 Stop Loss (DESLIGADO por padrao) ==="
input bool   InpUseStopLoss      = false;
input int    InpSL_Pts           = 300;

input group "=== 09 Freio de crash ==="
input bool   InpCrashEnabled     = true;
input int    InpCrashLookback    = 240;        // Barras M1 p/ faixa mediana
input double InpCrashRangeMult   = 8.0;
input int    InpCrashMinRangePts = 600;
input int    InpCrashHoldMin     = 15;

input group "=== 10 Sessao (hora do servidor) ==="
input bool   InpUseSession       = true;
input int    InpSessStartHour    = 7;
input int    InpSessEndHour      = 20;
input int    InpSpreadMaxPts     = 30;

input group "=== 11 Telemetria ==="
input bool   InpWriteCSV         = true;

//---------------------------------------------------------------------
CTrade trade;
const int BUFN=16384;
long   bt[]; double bp[];
int    bhead=0, btail=0;   // [btail, bhead) validos (circular)
int    g_hEMA=INVALID_HANDLE;
long   g_last_action_ms=0;
datetime g_candle=0; int g_candle_entries=0;
datetime g_day=0; double g_day_pl=0; bool g_day_halt=false;
int    g_loss_streak=0; datetime g_pause_until=0;
datetime g_crash_until=0;
string g_block="";
string g_csv="";
// por posicao
ulong  pk_t[]; double pk_peak[], pk_min[]; string pk_reason[];
int    c_entry=0,c_tp=0,c_trail=0,c_escape=0,c_emerg=0,c_other=0,c_blocked_trend=0,c_crash=0;

double Pt(){ return _Point; }

int  IdxN(){ return (bhead-btail+BUFN)%BUFN; }
void Push(long t,double p){ bt[bhead]=t; bp[bhead]=p; bhead=(bhead+1)%BUFN; if(bhead==btail) btail=(btail+1)%BUFN; }

int FindPos(ulong t){ for(int i=0;i<ArraySize(pk_t);i++) if(pk_t[i]==t) return i; return -1; }
int AddPos(ulong t){ int n=ArraySize(pk_t); ArrayResize(pk_t,n+1);ArrayResize(pk_peak,n+1);ArrayResize(pk_min,n+1);ArrayResize(pk_reason,n+1); pk_t[n]=t;pk_peak[n]=0;pk_min[n]=0;pk_reason[n]=""; return n; }
void DelPos(int i){ int n=ArraySize(pk_t); for(int k=i;k<n-1;k++){pk_t[k]=pk_t[k+1];pk_peak[k]=pk_peak[k+1];pk_min[k]=pk_min[k+1];pk_reason[k]=pk_reason[k+1];} ArrayResize(pk_t,n-1);ArrayResize(pk_peak,n-1);ArrayResize(pk_min,n-1);ArrayResize(pk_reason,n-1); }

int OwnPositions()
  {
   int n=0;
   for(int i=PositionsTotal()-1;i>=0;i--){ ulong t=PositionGetTicket(i); if(t==0) continue;
      if(PositionGetString(POSITION_SYMBOL)==_Symbol && PositionGetInteger(POSITION_MAGIC)==InpMagic) n++; }
   return n;
  }

double VolNorm(double v)
  {
   double mn=SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_MIN), mx=SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_MAX), st=SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_STEP);
   if(st>0) v=MathFloor(v/st+1e-9)*st; return MathMax(mn,MathMin(mx,v));
  }
double TickNorm(double p){ double ts=SymbolInfoDouble(_Symbol,SYMBOL_TRADE_TICK_SIZE); if(ts>0) p=MathRound(p/ts)*ts; return NormalizeDouble(p,_Digits); }

bool InSession()
  {
   if(!InpUseSession) return true;
   MqlDateTime dt; TimeToStruct(TimeTradeServer(),dt);
   if(InpSessStartHour<=InpSessEndHour) return (dt.hour>=InpSessStartHour && dt.hour<InpSessEndHour);
   return (dt.hour>=InpSessStartHour || dt.hour<InpSessEndHour);
  }

void NewDay()
  {
   MqlDateTime dt; TimeToStruct(TimeTradeServer(),dt); dt.hour=0;dt.min=0;dt.sec=0;
   datetime d=StructToTime(dt);
   if(d!=g_day){ g_day=d; g_day_pl=0; g_day_halt=false; g_loss_streak=0; }
  }

bool CrashActive()
  {
   if(!InpCrashEnabled) return false;
   if(TimeCurrent()<g_crash_until) return true;
   static datetime lastbar=0;
   datetime b=iTime(_Symbol,PERIOD_M1,0);
   if(b==lastbar) return false;
   lastbar=b;
   double h[],l[];
   int n=InpCrashLookback;
   if(CopyHigh(_Symbol,PERIOD_M1,1,n,h)!=n || CopyLow(_Symbol,PERIOD_M1,1,n,l)!=n) return false;
   double r[]; ArrayResize(r,n);
   for(int i=0;i<n;i++) r[i]=(h[i]-l[i])/_Point;
   ArraySort(r); double med=r[n/2];
   double cur=(iHigh(_Symbol,PERIOD_M1,0)-iLow(_Symbol,PERIOD_M1,0))/_Point;
   double prev=(iHigh(_Symbol,PERIOD_M1,1)-iLow(_Symbol,PERIOD_M1,1))/_Point;
   double rr=MathMax(cur,prev);
   if(rr>InpCrashRangeMult*med && rr>=InpCrashMinRangePts){ g_crash_until=TimeCurrent()+InpCrashHoldMin*60; c_crash++; return true; }
   return false;
  }

// -1 = venda, 0 = nenhuma, +1 = compra
int TrendDir()
  {
   if(!InpTrendFilter) return 0;
   double e[1]; double c=iClose(_Symbol,InpTrendTF,1);
   if(CopyBuffer(g_hEMA,0,1,1,e)!=1 || c<=0) return 99;
   return (c>e[0])?1:-1;
  }

double Net(ulong t,double lots)
  {
   return PositionGetDouble(POSITION_PROFIT)+PositionGetDouble(POSITION_SWAP)-InpCommRTPerLot*lots;
  }

void CsvLog(string line)
  {
   if(!InpWriteCSV) return;
   if(g_csv=="") g_csv="TR_"+(string)InpMagic+"_trades.csv";
   bool fresh=!FileIsExist(g_csv,FILE_COMMON);
   int h=FileOpen(g_csv,FILE_WRITE|FILE_READ|FILE_TXT|FILE_ANSI|FILE_COMMON|FILE_SHARE_READ);
   if(h==INVALID_HANDLE) return;
   FileSeek(h,0,SEEK_END);
   if(fresh) FileWriteString(h,"schema=1;time;dir;volume;price;profit;commission;reason;hold_s\r\n");
   FileWriteString(h,line+"\r\n"); FileClose(h);
  }

void CloseWhy(ulong t,string why)
  {
   int i=FindPos(t); if(i>=0) pk_reason[i]=why;
   if(!trade.PositionClose(t)) Print("[TR] ERRO fechar ",t," ",why," retcode=",trade.ResultRetcode()," ",trade.ResultRetcodeDescription());
  }

void Manage()
  {
   double bid=SymbolInfoDouble(_Symbol,SYMBOL_BID), ask=SymbolInfoDouble(_Symbol,SYMBOL_ASK);
   for(int i=PositionsTotal()-1;i>=0;i--)
     {
      ulong t=PositionGetTicket(i); if(t==0) continue;
      if(PositionGetString(POSITION_SYMBOL)!=_Symbol || PositionGetInteger(POSITION_MAGIC)!=InpMagic) continue;
      int k=FindPos(t); if(k<0) k=AddPos(t);
      long type=PositionGetInteger(POSITION_TYPE);
      double op=PositionGetDouble(POSITION_PRICE_OPEN), lots=PositionGetDouble(POSITION_VOLUME);
      double pts=(type==POSITION_TYPE_BUY)?(bid-op)/_Point:(op-ask)/_Point;
      double net=Net(t,lots);
      if(pts>pk_peak[k]) pk_peak[k]=pts;
      if(net<pk_min[k]) pk_min[k]=net;
      long held=(long)(TimeCurrent()-(datetime)PositionGetInteger(POSITION_TIME));

      if(InpEmergencyUSD>0 && net<=-InpEmergencyUSD){ CloseWhy(t,"EMERG"); continue; }
      if(InpTrailEnabled && pk_peak[k]>=InpTrailArmPts && (pk_peak[k]-pts)>=InpTrailDistPts && pts>0){ CloseWhy(t,"TRAIL"); continue; }
      if(InpEscapeEnabled && held>=InpEscapeSec && pk_min[k]<=-InpEscapeArmUSD && net>=0){ CloseWhy(t,"ESCAPE"); continue; }
     }
  }

void TryEntry()
  {
   int n=IdxN(); if(n<InpMinTicks) return;
   MqlTick tk; if(!SymbolInfoTick(_Symbol,tk)) return;
   long now=(tk.time_msc>0)?tk.time_msc:(long)tk.time*1000;
   if(now-g_last_action_ms<InpCooldownMs) return;
   // janela
   int first=-1,cnt=0; double mx=-DBL_MAX,mn=DBL_MAX;
   for(int k=0;k<n;k++){ int ix=(btail+k)%BUFN; if(bt[ix]>=now-InpWindowMs){ if(first<0) first=ix; cnt++; if(bp[ix]>mx) mx=bp[ix]; if(bp[ix]<mn) mn=bp[ix]; } }
   if(first<0 || cnt<InpMinTicks) return;
   double p0=bp[first], p1=bp[(bhead-1+BUFN)%BUFN];
   double disp=(p1-p0)/_Point;
   if(MathAbs(disp)<InpMinPts) return;
   if(InpMaxImpulsePts>0 && MathAbs(disp)>InpMaxImpulsePts) return;
   int dir=(disp>0)?1:-1;
   // recuo dentro do impulso
   double span=(dir>0)?(mx-p0):(p0-mn);
   if(span<=0) return;
   double pull=(dir>0)?(mx-p1):(p1-mn);
   if(pull/span*100.0>InpMaxPullbackPct) return;
   double spr=(tk.ask-tk.bid)/_Point;
   if(spr>InpSpreadMaxPts){ g_block="spread"; return; }
   if(InpMinDispToSpread>0 && MathAbs(disp)<InpMinDispToSpread*spr) return;

   if(InpEntryMode==1)
     {
      // correcao: para compra, queda (topo -> fundo) de pelo menos InpPullMinPts na janela e retomada a partir do fundo
      long t0=now-(long)InpPullLookbackSec*1000;
      int idxExt=-1; double ext=(dir>0)?DBL_MAX:-DBL_MAX;
      for(int k=0;k<n;k++){ int ix=(btail+k)%BUFN; if(bt[ix]<t0) continue;
         if(dir>0){ if(bp[ix]<ext){ ext=bp[ix]; idxExt=k; } } else { if(bp[ix]>ext){ ext=bp[ix]; idxExt=k; } } }
      if(idxExt<0) return;
      double ref=(dir>0)?-DBL_MAX:DBL_MAX;
      for(int k=0;k<=idxExt;k++){ int ix=(btail+k)%BUFN; if(bt[ix]<t0) continue;
         if(dir>0){ if(bp[ix]>ref) ref=bp[ix]; } else { if(bp[ix]<ref) ref=bp[ix]; } }
      double depth=(dir>0)?(ref-ext)/_Point:(ext-ref)/_Point;
      if(depth<InpPullMinPts) return;
     }
   if(InpDirMode==DIRM_BUY && dir<0) return;
   if(InpDirMode==DIRM_SELL && dir>0) return;
   int td=TrendDir();
   if(td==99){ g_block="EMA indisponivel"; return; }
   if(td!=0 && td!=dir){ c_blocked_trend++; g_block="contra tendencia lenta"; return; }

   if(g_day_halt){ g_block="limite diario"; return; }
   if(TimeCurrent()<g_pause_until){ g_block="pausa por perdas"; return; }
   if(!InSession()){ g_block="fora da sessao"; return; }
   if(CrashActive()){ g_block="freio de crash"; return; }
   datetime cb=iTime(_Symbol,PERIOD_M1,0);
   if(cb!=g_candle){ g_candle=cb; g_candle_entries=0; }
   if(InpMaxPerCandle>0 && g_candle_entries>=InpMaxPerCandle) return;
   if(OwnPositions()>=InpMaxOpen) return;
   if(InpDailyGoalUSD>0 && g_day_pl>=InpDailyGoalUSD){ g_block="meta diaria"; return; }

   double lot=VolNorm(InpLot);
   double tp=0,sl=0;
   double stl=(double)SymbolInfoInteger(_Symbol,SYMBOL_TRADE_STOPS_LEVEL)*_Point;
   if(dir>0)
     {
      if(InpTP_Pts>0) tp=TickNorm(tk.ask+MathMax(InpTP_Pts*_Point,stl+_Point));
      if(InpUseStopLoss) sl=TickNorm(tk.bid-MathMax(InpSL_Pts*_Point,stl+_Point));
      trade.SetExpertMagicNumber(InpMagic);
      if(trade.Buy(lot,_Symbol,0,sl,tp,"TR BUY")){ c_entry++; g_candle_entries++; g_last_action_ms=now; }
      else Print("[TR] FALHA Buy retcode=",trade.ResultRetcode()," ",trade.ResultRetcodeDescription());
     }
   else
     {
      if(InpTP_Pts>0) tp=TickNorm(tk.bid-MathMax(InpTP_Pts*_Point,stl+_Point));
      if(InpUseStopLoss) sl=TickNorm(tk.ask+MathMax(InpSL_Pts*_Point,stl+_Point));
      trade.SetExpertMagicNumber(InpMagic);
      if(trade.Sell(lot,_Symbol,0,sl,tp,"TR SELL")){ c_entry++; g_candle_entries++; g_last_action_ms=now; }
      else Print("[TR] FALHA Sell retcode=",trade.ResultRetcode()," ",trade.ResultRetcodeDescription());
     }
  }

void OnTradeTransaction(const MqlTradeTransaction &tr,const MqlTradeRequest &rq,const MqlTradeResult &rs)
  {
   if(tr.type!=TRADE_TRANSACTION_DEAL_ADD) return;
   if(!HistoryDealSelect(tr.deal)) return;
   if(HistoryDealGetInteger(tr.deal,DEAL_MAGIC)!=InpMagic) return;
   long entry=HistoryDealGetInteger(tr.deal,DEAL_ENTRY);
   if(entry!=DEAL_ENTRY_OUT && entry!=DEAL_ENTRY_INOUT) return;
   ulong pid=(ulong)HistoryDealGetInteger(tr.deal,DEAL_POSITION_ID);
   int k=FindPos(pid); string why="";
   if(k>=0) why=pk_reason[k];
   if(why==""){ long r=HistoryDealGetInteger(tr.deal,DEAL_REASON); why=(r==DEAL_REASON_TP)?"TP":((r==DEAL_REASON_SL)?"SL":"OUTRO"); }
   double pr=HistoryDealGetDouble(tr.deal,DEAL_PROFIT), cm=HistoryDealGetDouble(tr.deal,DEAL_COMMISSION), sw=HistoryDealGetDouble(tr.deal,DEAL_SWAP);
   double net=pr+cm+sw;
   if(why=="TP") c_tp++; else if(why=="TRAIL") c_trail++; else if(why=="ESCAPE") c_escape++; else if(why=="EMERG") c_emerg++; else c_other++;
   g_day_pl+=net;
   if(net<0){ g_loss_streak++; if(InpLossStreak>0 && g_loss_streak>=InpLossStreak){ g_pause_until=TimeCurrent()+InpLossPauseMin*60; g_loss_streak=0; } } else g_loss_streak=0;
   if(InpDailyLossUSD>0 && g_day_pl<=-InpDailyLossUSD) g_day_halt=true;
   long t=(long)HistoryDealGetInteger(tr.deal,DEAL_TIME);
   long dtype=HistoryDealGetInteger(tr.deal,DEAL_TYPE);
   CsvLog(TimeToString((datetime)t,TIME_DATE|TIME_SECONDS)+";"+(dtype==DEAL_TYPE_SELL?"BUY":"SELL")+";"+DoubleToString(HistoryDealGetDouble(tr.deal,DEAL_VOLUME),2)+";"
          +DoubleToString(HistoryDealGetDouble(tr.deal,DEAL_PRICE),_Digits)+";"+DoubleToString(pr,2)+";"+DoubleToString(cm,2)+";"+why+";0");
   if(k>=0) DelPos(k);
   MqlTick tk; if(SymbolInfoTick(_Symbol,tk)) g_last_action_ms=(tk.time_msc>0)?tk.time_msc:(long)tk.time*1000;
  }

int OnInit()
  {
   ArrayResize(bt,BUFN); ArrayResize(bp,BUFN);
   if(InpTrendFilter){ g_hEMA=iMA(_Symbol,InpTrendTF,InpTrendEMA,0,MODE_EMA,PRICE_CLOSE); if(g_hEMA==INVALID_HANDLE) return INIT_FAILED; }
   trade.SetDeviationInPoints(30); trade.SetExpertMagicNumber(InpMagic);
   NewDay();
   Print("[TR] INIT v0.10 ",_Symbol," impulso>=",InpMinPts,"pts/",InpWindowMs,"ms tend=",(InpTrendFilter?"ON":"OFF")," TP=",InpTP_Pts," SL=",(InpUseStopLoss?"ON":"OFF")," lote=",InpLot," HIPOTESE NAO COMPROVADA");
   return INIT_SUCCEEDED;
  }

void OnDeinit(const int reason)
  {
   Print("[TR] RESUMO entradas=",c_entry," TP=",c_tp," trail=",c_trail," escape=",c_escape," emerg=",c_emerg," outros=",c_other," bloqTendencia=",c_blocked_trend," crash=",c_crash);
   if(g_hEMA!=INVALID_HANDLE) IndicatorRelease(g_hEMA);
  }

void OnTick()
  {
   MqlTick tk; if(!SymbolInfoTick(_Symbol,tk)) return;
   if(tk.ask<tk.bid) return;   // tick cruzado
   long now=(tk.time_msc>0)?tk.time_msc:(long)tk.time*1000;
   Push(now,(tk.bid+tk.ask)/2.0);
   // descarta ticks fora da maior janela necessaria
   long keep=(long)MathMax(InpWindowMs,(InpEntryMode==1?InpPullLookbackSec*1000:0))+1000;
   while(btail!=bhead && bt[btail]<now-keep) btail=(btail+1)%BUFN;
   NewDay();
   if(OwnPositions()>0) Manage();
   TryEntry();
  }
//+------------------------------------------------------------------+
