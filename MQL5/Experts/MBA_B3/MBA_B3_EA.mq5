//+------------------------------------------------------------------+
//| MBA_B3_EA.mq5                                                    |
//| Market-behavior research collector for B3 (non-trading)          |
//|                                                                  |
//| B3-1.00 - fork of MarketBehaviorAnalyzer v1.23 for the Brazilian |
//| exchange (futures WIN/WDO, equities). See docs/MBA_B3.md.        |
//|  * Trade ticks with aggressor side (TICK_FLAG_BUY/SELL): volume, |
//|    buy/sell volume, delta, VWAP, per candle and per tick row.    |
//|  * Analysis clock = BRT (UTC-3, no DST); session labels and      |
//|    minutes since open / to close come from the symbol's own      |
//|    trading sessions; minutes since the NY cash open (US DST).    |
//|  * Contract expiry / days to expiry / near-expiry flag per bar   |
//|    (continuous-series roll artefacts must be excluded).          |
//|  * Price unit chosen explicitly (POINT / TICK / CUSTOM).         |
//|  * OHLC audit against TRADE prices for LAST-based charts.        |
//|  * Order-book snapshots with top-of-book / top-5 imbalance.      |
//|  * Calendar defaults BRL + USD.                                  |
//|  * One instance per symbol (chart). No orders are ever sent.     |
//| Inherited from v1.23: deterministic keys, resume without         |
//| duplicates, back-fill, FORWARD / FORWARD_TIME, META/data_quality.|
//+------------------------------------------------------------------+
#property strict
#property version   "1.00"
#property description "Non-trading B3 market behavior research collector (candles, flow, book, calendar)."

#include "MBA_B3_Core.mqh"

enum MBA_DST_INPUT
  {
   MBA_DSTIN_AUTO=0,           // AUTO (server offset of the terminal; B3 has no DST)
   MBA_DSTIN_FIXED_CURRENT=2,  // current server offset for all history
   MBA_DSTIN_FIXED_INPUT=3     // InpAnalysisTimezoneOffset
  };

enum B3_UNIT_MODE
  {
   B3_UNIT_POINT=0,            // SYMBOL_POINT (WIN: 1 index point)
   B3_UNIT_TICK=1,             // SYMBOL_TRADE_TICK_SIZE (WIN: 5 points)
   B3_UNIT_CUSTOM=2,           // InpCustomUnit (e.g. WDO: 1.0 = R$10 per contract)
   B3_UNIT_AUTO=3              // WDO* -> 1.0 (dollar point); everything else -> SYMBOL_POINT
  };

// Collector only: it never sends orders, so there are no Profit / Risk / Stop Loss groups (docs/INPUTS.md does not apply to them).
input group "01 - STORAGE"
input string InpRootFolder             = "MarketBehaviorAnalyzer_B3";
input bool   InpUseCommonFolder        = true;
input bool   InpBrokerFolder           = true;       // root\<broker>\<symbol>\LIVE (avoids two terminals mixing the same symbol)
input int    InpPartSizeMB             = 25;
input int    InpFlushEveryRows         = 100;

input group "02 - CLOCK (analysis clock = BRT, UTC-3)"
input bool   InpUseDynamicUTC          = true;       // utc_time from the server offset
input MBA_DST_INPUT InpDstMode         = MBA_DSTIN_AUTO;
input int    InpAnalysisTimezoneOffset = 3;          // used by FIXED_INPUT: analysis(UTC) = server + this many hours (server UTC-3 -> +3)

input group "03 - PRICE UNIT / B3 CONTRACT"
input B3_UNIT_MODE InpUnitMode         = B3_UNIT_AUTO;  // unit of every *_points column (recorded in META/symbol_spec)
input double InpCustomUnit             = 1.0;        // only for B3_UNIT_CUSTOM
input bool   InpAutoTargets            = true;       // WDO*: targets 2/3/5 dollar points (R$20/30/50 per contract); other symbols use InpTimeFwdTargetP1..P3
input int    InpNearExpiryDays         = 5;          // near_expiry=TRUE when days_to_expiry <= this (futures roll window, ASSUMPTION - check per contract)
input int    InpFallbackOpenBRTMin     = 540;        // 09:00 BRT, used only if the terminal does not report trading sessions
input int    InpFallbackCloseBRTMin    = 1080;       // 18:00 BRT, same
input int    InpOpenWindowMin          = 60;         // minutes after the open labelled ABERTURA
input int    InpCloseWindowMin         = 60;         // minutes before the close labelled FECHAMENTO

input group "04 - CANDLES AND FEATURES"
input bool   InpWriteEvents            = true;
input bool   InpWriteForward           = true;
input int    InpForwardMaxBars         = 10;         // max 10
input int    InpATRPeriod              = 14;
input int    InpFeatureLookback        = 20;         // max 40
input double InpCommissionPerLotDeclared = 0.0;      // round-turn commission per contract declared by the user (0 = unknown)

input group "05 - HISTORY BACK-FILL"
input int    InpInitialBackfillDays    = 30;         // first run, when InpBackfillMaxHistory=false
input bool   InpBackfillMaxHistory     = true;       // first run: go back as far as the terminal/server allow
input int    InpBackfillMaxDays        = 3650;
input int    InpDaysM1                 = 1000;       // needs Max bars in chart >= ~1.000.000
input int    InpDaysM5                 = 520;
input int    InpDaysM15                = 1000;
input int    InpDaysM30                = 1000;
input int    InpDaysH1                 = 2000;
input int    InpDaysH4                 = 3650;
input int    InpDaysD1                 = 3650;
input int    InpDaysW1                 = 3650;
input int    InpDaysMN1                = 3650;
input int    InpBackfillSyncWaitSec    = 120;        // max seconds to wait per timeframe for the terminal to download history
input int    InpBackfillBudgetMs       = 700;        // max milliseconds per timer tick spent back-filling
input int    InpMaxCatchupBars         = 200000;     // (unused since v1.23.1)

input group "06 - TICKS AND ORDER FLOW"
input bool   InpWriteRawTicks          = true;       // RAW_TICKS via CopyTicksRange; includes trade_side (BUY/SELL aggressor)
input bool   InpWriteTickAggregates    = true;
input int    InpTickHistoryDays        = 120;        // ticks are rebuilt only for bars newer than this (0 = always try)
input int    InpRawTickBackfillDays    = 14;         // first run (no RAW_TICKS yet): ticks from the server this many days back (0 = from now)
input int    InpRawTickChunkSec        = 3600;
input int    InpRawTickBudgetMs        = 400;

input group "07 - ORDER BOOK (DOM)"
input bool   InpWriteDOM               = true;       // snapshots; B3 books are real (check total_*_volume is not constant on your broker)
input bool   InpWriteDOMLevels         = false;      // per-level rows (huge)
input int    InpDOMMinIntervalMs       = 1000;       // snapshot throttle

input group "08 - CALENDAR"
input bool   InpWriteNewsContext       = true;
input string InpNewsCurrencies         = "BRL,USD";  // comma separated; "" = all
input int    InpNewsMinImportance      = 2;          // 0 none,1 low,2 moderate,3 high
input int    InpNewsPollSec            = 30;
input int    InpNewsHistoryDays        = 1095;

input group "09 - TIME-BASED FORWARD (FORWARD_TIME)"
input bool   InpWriteTimeForward       = true;
input string InpTimeHorizonsMin        = "1,3,5,10,15,30,60,120,240"; // up to 16 horizons, 1..1440 minutes
input int    InpTimeFwdMaxTFSec        = 14400;      // events of timeframes with period <= this
input double InpTimeFwdTargetP1        = 100;        // absolute targets in the chosen price unit (WIN default = index points); <=0 disables
input double InpTimeFwdTargetP2        = 200;
input double InpTimeFwdTargetP3        = 300;
input int    InpTimeFwdCacheMin        = 20000;

input group "10 - INTEGRITY"
input int    InpMaxBarRetries          = 5;          // consecutive failures on one bar before CRITICAL:BarSkipped
input int    InpRetryDelayMs           = 2000;
input double InpOhlcTolerancePoints    = 1.0;        // server candle vs candle rebuilt from ticks, in the chosen price unit
input int    InpQualityIntervalSec     = 300;        // META/data_quality snapshot period

#define MBA_TC_MAX 40

CMBAWriter g_candles[MBA_TF_COUNT];
CMBAWriter g_events[MBA_TF_COUNT];
CMBAWriter g_forward[MBA_TF_COUNT];
CMBAWriter g_tfwd[MBA_TF_COUNT];
CMBAWriter g_tickagg[MBA_TF_COUNT];
CMBAWriter g_rawticks;
CMBAWriter g_runs;
CMBAWriter g_errors;
CMBAWriter g_news;
CMBAWriter g_dom_levels;
CMBAWriter g_dom_snapshots;
CMBAWriter g_spec;
CMBAWriter g_quality;
CMBANews   g_cal;

string g_run_id="";
string g_root="";
string g_broker="";
string g_server="";
long   g_rows_since_flush=0;

datetime g_last_bar[MBA_TF_COUNT];
datetime g_bf_first[MBA_TF_COUNT];    // maximum-history mode: first (oldest) bar to process
bool     g_bf_wait[MBA_TF_COUNT];     // waiting for the terminal to provide the deep history
datetime g_bf_t0[MBA_TF_COUNT];
long     g_bf_total[MBA_TF_COUNT];
int      g_bf_stable[MBA_TF_COUNT];
long     g_tc[MBA_TF_COUNT][MBA_TC_MAX];   // previous tick counts per timeframe (for tick_density_ratio)
int      g_tc_cnt[MBA_TF_COUNT];
bool     g_tc_seeded[MBA_TF_COUNT];

double   g_prev_tick_price=0;
bool     g_has_prev_tick=false;
string   g_news_seen[];
datetime g_cal_loaded_at=0;
datetime g_cal_from=0;
datetime g_last_news_poll=0;
ulong    g_last_dom_ms=0;
datetime g_last_err_time=0;

// ---- v1.23 state
int      g_dst_mode=MBA_DST_FIXED_CURRENT;     // resolved
int      g_fail_n[MBA_TF_COUNT];               // consecutive failures on the pending bar
ulong    g_retry_at[MBA_TF_COUNT];
// data-quality counters (this run)
datetime g_dq_first[MBA_TF_COUNT];
datetime g_dq_last[MBA_TF_COUNT];
long     g_dq_cndl[MBA_TF_COUNT],g_dq_evt[MBA_TF_COUNT],g_dq_fwd[MBA_TF_COUNT],g_dq_tagg[MBA_TF_COUNT],g_dq_tfwd[MBA_TF_COUNT],g_dq_tfwd_skip[MBA_TF_COUNT];
long     g_dq_retry[MBA_TF_COUNT],g_dq_skipped[MBA_TF_COUNT],g_dq_tickok[MBA_TF_COUNT],g_dq_tickmiss[MBA_TF_COUNT];
long     g_dq_ohlc_chk[MBA_TF_COUNT],g_dq_ohlc_diff[MBA_TF_COUNT],g_dq_gap_ev[MBA_TF_COUNT],g_dq_dst_mm[MBA_TF_COUNT];
double   g_dq_ohlc_dev[MBA_TF_COUNT];
int      g_dq_gap_max[MBA_TF_COUNT];
datetime g_last_quality=0;
// raw tick capture
bool     g_rt_ready=false;
ulong    g_rt_cursor=0;       // time_msc of the last tick written
int      g_rt_dupe=0;         // ticks already written with time_msc == g_rt_cursor
long     g_dq_raw=0;
long     g_rt_err=0;
long     g_rt_empty=0;
long     g_rt_lag_ms=0;
ulong    g_rt_last_call=0;
// time-based forward
int      g_hz[];
double   g_ptgt[3];
int      g_hmax=0;
bool     g_tfwd_on[MBA_TF_COUNT];
datetime g_tfwd_last[MBA_TF_COUNT];
int      g_tfwd_fail[MBA_TF_COUNT];
MqlRates g_m1c[];
datetime g_m1c_from=0;
datetime g_m1c_to=0;
datetime g_m1_nd_from=0;   // window known to have no M1 data in this terminal (skipped without further requests)
datetime g_m1_nd_to=0;
double   g_comm_points=0;

//+------------------------------------------------------------------+
void LogError(string where,string detail)
  {
   string f[]; MBA_Add(f,g_run_id);MBA_Add(f,MBA_DT(TimeCurrent(),true));MBA_Add(f,_Symbol);MBA_Add(f,where);MBA_Add(f,detail);MBA_AddL(f,GetLastError());
   g_errors.WriteFields(f);
  }

string BuildEventId(ENUM_TIMEFRAMES tf,datetime t)
  {
   return StringFormat("%s-%s-%s",MBA_SafeName(_Symbol),MBA_TFName(tf),TimeToString(t,TIME_DATE|TIME_MINUTES));
  }

// Deterministic identity of an observation. run_id is audit only and never part of the key.
string BuildEventKey(ENUM_TIMEFRAMES tf,datetime t)
  {
   return StringFormat("%s|%s|%s|%s|%s",g_broker,_Symbol,MBA_TFName(tf),TimeToString(t,TIME_DATE|TIME_MINUTES|TIME_SECONDS),"LIVE");
  }

int FixedInputOffsetSec()
  {
   return -InpAnalysisTimezoneOffset*3600;
  }

void WriteRun()
  {
   string f[];MBA_Add(f,g_run_id);MBA_Add(f,"LIVE");MBA_Add(f,_Symbol);MBA_Add(f,MBA_DT(TimeCurrent(),true));MBA_Add(f,"0");MBA_Add(f,"0");
   MBA_AddL(f,InpUseDynamicUTC?-MBA_ServerOffsetSec()/3600:InpAnalysisTimezoneOffset);
   MBA_AddL(f,InpPartSizeMB);MBA_Add(f,MBA_Bool(InpWriteRawTicks));MBA_Add(f,"FALSE");MBA_Add(f,MBA_VERSION);
   g_runs.WriteFields(f);g_runs.Flush();
  }

void WriteSpec()
  {
   string f[];
   string inputs=StringFormat("clock=BRT_UTC-3;unit=%d/%.8f;nearExpiryDays=%d;dstMode=%s;lookback=%d;atr=%d;fwd=%d;tfwd=%s/%s;rawticks=%s/%dd;dom=%s;news=%s/%d;ohlcTol=%.1f",(int)InpUnitMode,MBA_Unit(),InpNearExpiryDays,MBA_DstBasisName(g_dst_mode),InpFeatureLookback,InpATRPeriod,InpForwardMaxBars,MBA_Bool(InpWriteTimeForward),InpTimeHorizonsMin,MBA_Bool(InpWriteRawTicks),InpRawTickBackfillDays,MBA_Bool(InpWriteDOM),InpNewsCurrencies,InpNewsMinImportance,InpOhlcTolerancePoints);
   MBA_FillSpecRow(f,g_run_id,InpCommissionPerLotDeclared,inputs);
   g_spec.WriteFields(f);g_spec.Flush();
  }

bool InitWriters()
  {
   string base=InpRootFolder;
   if(InpBrokerFolder) base+="\\"+g_broker;
   g_root=base+"\\"+MBA_SafeName(_Symbol)+"\\LIVE";
   long mb=MathMax(1,InpPartSizeMB)*1024*1024;
   bool ok=true;
   for(int i=0;i<MBA_TF_COUNT;i++)
     {
      ok&=g_candles[i].Init(g_root+"\\CANDLES","candles_"+MBA_TFNames[i],MBA_CandleHeader(),mb,InpUseCommonFolder);
      ok&=g_events[i].Init(g_root+"\\EVENTS","events_"+MBA_TFNames[i],MBA_EventHeader(),mb,InpUseCommonFolder);
      ok&=g_forward[i].Init(g_root+"\\FORWARD","forward_"+MBA_TFNames[i],MBA_ForwardHeader(),mb,InpUseCommonFolder);
      ok&=g_tfwd[i].Init(g_root+"\\FORWARD_TIME","forward_time_"+MBA_TFNames[i],MBA_TimeFwdHeader(),mb,InpUseCommonFolder);
      ok&=g_tickagg[i].Init(g_root+"\\TICKS","tick_aggregate_"+MBA_TFNames[i],MBA_TickAggHeader(),mb,InpUseCommonFolder);
      g_last_bar[i]=0;g_tc_cnt[i]=0;g_tc_seeded[i]=false;g_bf_first[i]=0;g_bf_wait[i]=false;g_bf_t0[i]=0;g_bf_total[i]=-1;g_bf_stable[i]=0;
      g_fail_n[i]=0;g_retry_at[i]=0;
      g_dq_first[i]=0;g_dq_last[i]=0;g_dq_cndl[i]=0;g_dq_evt[i]=0;g_dq_fwd[i]=0;g_dq_tagg[i]=0;g_dq_tfwd[i]=0;g_dq_tfwd_skip[i]=0;
      g_dq_retry[i]=0;g_dq_skipped[i]=0;g_dq_tickok[i]=0;g_dq_tickmiss[i]=0;g_dq_ohlc_chk[i]=0;g_dq_ohlc_diff[i]=0;g_dq_gap_ev[i]=0;g_dq_dst_mm[i]=0;
      g_dq_ohlc_dev[i]=0;g_dq_gap_max[i]=0;
      g_tfwd_on[i]=false;g_tfwd_last[i]=0;g_tfwd_fail[i]=0;
     }
   ok&=g_rawticks.Init(g_root+"\\RAW_TICKS","raw_ticks","run_id,symbol,time_msc,time,bid,ask,last,volume,volume_real,flags,spread_points,tick_direction,trade_side,source",mb,InpUseCommonFolder);
   ok&=g_runs.Init(g_root+"\\RUNS","runs",MBA_RunHeader(),mb,InpUseCommonFolder);
   ok&=g_errors.Init(g_root+"\\LOGS","errors","run_id,time,symbol,where,detail,last_error",mb,InpUseCommonFolder);
   ok&=g_news.Init(g_root+"\\NEWS","news",MBA_NewsHeader(),mb,InpUseCommonFolder);
   ok&=g_dom_levels.Init(g_root+"\\DOM","dom_levels",MBA_DOMLevelHeader(),mb,InpUseCommonFolder);
   ok&=g_dom_snapshots.Init(g_root+"\\DOM","dom_snapshots",MBA_DOMSnapshotHeader(),mb,InpUseCommonFolder);
   ok&=g_spec.Init(g_root+"\\META","symbol_spec",MBA_SpecHeader(),mb,InpUseCommonFolder);
   ok&=g_quality.Init(g_root+"\\META","data_quality",MBA_QualityHeader(),mb,InpUseCommonFolder);
   return ok;
  }

void FlushAll()
  {
   for(int i=0;i<MBA_TF_COUNT;i++){g_candles[i].Flush();g_events[i].Flush();g_forward[i].Flush();g_tfwd[i].Flush();g_tickagg[i].Flush();}
   g_rawticks.Flush();g_runs.Flush();g_errors.Flush();g_news.Flush();g_dom_levels.Flush();g_dom_snapshots.Flush();g_spec.Flush();g_quality.Flush();g_rows_since_flush=0;
  }

//+------------------------------------------------------------------+
//| B3 session bounds                                                |
//+------------------------------------------------------------------+
// Reads the first open / last close of a typical weekday from the symbol's trading sessions (server time) and converts them to the BRT clock.
void B3_LoadSessionBounds()
  {
   g_b3_open_win=MathMax(1,InpOpenWindowMin);g_b3_close_win=MathMax(1,InpCloseWindowMin);
   g_b3_open_srv_sec=-1;g_b3_close_srv_sec=-1;g_b3_open_min=-1;g_b3_close_min=-1;
   int off=MBA_ServerOffsetSec();
   int mn=2147483647,mx=-1;
   for(uint k=0;k<16;k++)
     {
      datetime a=0,b=0;
      if(!SymbolInfoSessionTrade(_Symbol,WEDNESDAY,k,a,b)) break;
      int sa=(int)a,sb=(int)b;                       // seconds since 00:00 of the server day
      if(sb<=sa) continue;
      mn=MathMin(mn,sa);mx=MathMax(mx,sb);
     }
   string how="TERMINAL_SESSIONS";
   if(mx>0 && mn<2147483647)
     {
      g_b3_open_srv_sec=mn;g_b3_close_srv_sec=mx;
      int ob=((mn-off+B3_BRT_OFFSET_SEC)%86400+86400)%86400;
      int cb=((mx-off+B3_BRT_OFFSET_SEC)%86400+86400)%86400;
      if(mx==86400 && cb==ob) cb=ob;                 // degenerate 24h session: left unknown below
      g_b3_open_min=ob/60;g_b3_close_min=cb/60;
      if(g_b3_close_min<=g_b3_open_min){g_b3_open_srv_sec=-1;g_b3_close_srv_sec=-1;g_b3_open_min=-1;g_b3_close_min=-1;}
     }
   if(g_b3_open_min<0)
     {
      how="INPUT_FALLBACK";
      g_b3_open_min=InpFallbackOpenBRTMin;g_b3_close_min=InpFallbackCloseBRTMin;
      g_b3_open_srv_sec=((g_b3_open_min*60-B3_BRT_OFFSET_SEC+off)%86400+86400)%86400;
      g_b3_close_srv_sec=((g_b3_close_min*60-B3_BRT_OFFSET_SEC+off)%86400+86400)%86400;
     }
   LogError("INFO:SessionBounds",StringFormat("%s open_brt=%02d:%02d close_brt=%02d:%02d (server offset %d s; sessions read for Wednesday)",how,g_b3_open_min/60,g_b3_open_min%60,g_b3_close_min/60,g_b3_close_min%60,off));
  }

//+------------------------------------------------------------------+
//| Tick aggregates                                                  |
//+------------------------------------------------------------------+
bool WriteTickAggregateRow(ENUM_TIMEFRAMES tf,datetime from_time,datetime to_time,MBA_TickAgg &a,string source)
  {
   int idx=MBA_TFIndex(tf); if(idx<0) return false;
   string f[];
   MBA_FillTickAggRow(f,_Symbol,MBA_TFName(tf),from_time,to_time,a,source);
   return g_tickagg[idx].WriteFields(f);
  }

// Mean of the previous tick counts of a timeframe; seeds from server tick history for short timeframes.
void SeedTickHistory(int i,int shift)
  {
   g_tc_seeded[i]=true;
   ENUM_TIMEFRAMES tf=MBA_TFs[i];
   int sec=PeriodSeconds(tf);
   if(sec<=0 || sec>1800) return;                       // H1+ builds up from live bars (ticks of many hours are too heavy)
   int n=MathMin(InpFeatureLookback,MBA_TC_MAX);
   for(int k=n;k>=1;k--)
     {
      datetime bt=iTime(_Symbol,tf,shift+k);
      if(bt<=0) continue;
      datetime be=iTime(_Symbol,tf,shift+k-1)-1;
      if(be<=bt) be=bt+sec-1;
      be=MathMin(be,bt+sec-1);
      MBA_TickAgg a;
      if(!MBA_CopyTickAggregate(_Symbol,bt,be,a)) continue;
      PushTickCount(i,a.tick_count);
     }
  }

void PushTickCount(int i,long cnt)
  {
   int cap=MathMin(InpFeatureLookback,MBA_TC_MAX);
   if(g_tc_cnt[i]<cap){g_tc[i][g_tc_cnt[i]]=cnt;g_tc_cnt[i]++;return;}
   for(int k=1;k<cap;k++) g_tc[i][k-1]=g_tc[i][k];
   g_tc[i][cap-1]=cnt;
  }

double MeanTickCount(int i)
  {
   if(g_tc_cnt[i]<3) return 0.0;
   double s=0;for(int k=0;k<g_tc_cnt[i];k++) s+=(double)g_tc[i][k];
   return s/g_tc_cnt[i];
  }

//+------------------------------------------------------------------+
//| Calendar                                                         |
//+------------------------------------------------------------------+
bool NewsSeen(const string &key)
  {
   for(int i=ArraySize(g_news_seen)-1;i>=0;i--) if(g_news_seen[i]==key) return true;
   return false;
  }

void MarkNewsSeen(const string &key)
  {
   int n=ArraySize(g_news_seen);
   if(n<50000){ArrayResize(g_news_seen,n+1);g_news_seen[n]=key;}
  }

int CalendarDays()
  {
   return InpBackfillMaxHistory?MathMax(7,InpNewsHistoryDays):MathMax(7,InpInitialBackfillDays+2);
  }

void RefreshCalendarWindow()
  {
   if(!InpWriteNewsContext) return;
   datetime now=TimeTradeServer();
   if(g_cal_loaded_at>0 && now-g_cal_loaded_at<3600) return;
   // wide enough for the initial back-fill window (calendar importance is cached, so reloading is cheap)
   g_cal_from=now-(datetime)CalendarDays()*86400;
   g_cal.Load(g_cal_from,now+2*86400,InpNewsCurrencies,InpNewsMinImportance);
   g_cal_loaded_at=now;
  }

// Writes calendar values of [from,to] that are not in the CSV yet. Key = value_id|revision|actual_value (exactly as written in the file),
// so the same value is never written twice, including across restarts; a revision or a newly released actual creates a new row.
// source "CALENDAR" = live capture; "CALENDAR_BACKFILL" = values as the server holds them NOW (may include later revisions).
// v1.23: event_time_utc uses the DST rule of the event date (not the current offset).
int WriteCalendarRange(datetime from,datetime to,string source)
  {
   string cur[];int nc=0,written=0;
   if(StringLen(InpNewsCurrencies)>0) nc=StringSplit(InpNewsCurrencies,',',cur);
   for(int p=0;p<MathMax(1,nc);p++)
     {
      MqlCalendarValue v[];
      string c="";if(nc>0){c=cur[p];StringTrimLeft(c);StringTrimRight(c);}
      int n=(nc>0)?CalendarValueHistory(v,from,to,NULL,c):CalendarValueHistory(v,from,to,NULL,NULL);
      for(int i=0;i<n;i++)
        {
         int imp=g_cal.Importance(v[i].event_id);
         if(imp<InpNewsMinImportance) continue;
         string av=v[i].HasActualValue()?DoubleToString(v[i].GetActualValue(),6):"";
         string key=MBA_UD(v[i].id)+"|"+MBA_L((long)v[i].revision)+"|"+av;
         if(NewsSeen(key)) continue;
         MqlCalendarEvent ev;string name="",code="";int etype=0,sector=0;
         if(CalendarEventById(v[i].event_id,ev))
           {
            name=ev.name;etype=(int)ev.type;sector=(int)ev.sector;
            MqlCalendarCountry cc;if(CalendarCountryById(ev.country_id,cc))code=cc.code;
           }
         int off=MBA_OffsetAt(v[i].time,g_dst_mode,FixedInputOffsetSec());
         string f[];MBA_Add(f,g_run_id);MBA_Add(f,MBA_UD(v[i].event_id));MBA_Add(f,MBA_UD(v[i].id));MBA_Add(f,MBA_DT(v[i].time,true));MBA_Add(f,MBA_DT(v[i].time-off,true));MBA_Add(f,MBA_DT(v[i].period,true));MBA_AddL(f,(long)v[i].revision);
         MBA_Add(f,av);
         MBA_Add(f,v[i].HasPreviousValue()?DoubleToString(v[i].GetPreviousValue(),6):"");
         MBA_Add(f,v[i].HasRevisedValue()?DoubleToString(v[i].GetRevisedValue(),6):"");
         MBA_Add(f,v[i].HasForecastValue()?DoubleToString(v[i].GetForecastValue(),6):"");
         MBA_Add(f,(v[i].impact_type==CALENDAR_IMPACT_POSITIVE?"POSITIVE":(v[i].impact_type==CALENDAR_IMPACT_NEGATIVE?"NEGATIVE":"NA")));
         MBA_AddL(f,imp);MBA_Add(f,g_cal.Currency(v[i].event_id));MBA_Add(f,code);MBA_Add(f,name);MBA_AddL(f,etype);MBA_AddL(f,sector);
         MBA_Add(f,source);MBA_Add(f,MBA_SCHEMA_VERSION);
         g_news.WriteFields(f);MarkNewsSeen(key);g_rows_since_flush++;written++;
        }
     }
   return written;
  }

void CaptureLiveNews()
  {
   if(!InpWriteNewsContext) return;
   datetime now=TimeTradeServer();
   if(g_last_news_poll>0 && now-g_last_news_poll<InpNewsPollSec) return;
   g_last_news_poll=now;
   WriteCalendarRange(now-86400,now+86400,"CALENDAR");
  }

//+------------------------------------------------------------------+
//| DOM (throttled, optional)                                        |
//+------------------------------------------------------------------+
string DOMTypeName(ENUM_BOOK_TYPE type)
  {
   if(type==BOOK_TYPE_BUY) return "BUY";
   if(type==BOOK_TYPE_SELL) return "SELL";
   if(type==BOOK_TYPE_BUY_MARKET) return "BUY_MARKET";
   if(type==BOOK_TYPE_SELL_MARKET) return "SELL_MARKET";
   return "UNKNOWN";
  }

void CaptureDOM(const string &symbol)
  {
   if(!InpWriteDOM || symbol!=_Symbol)return;
   ulong ms=GetTickCount64();
   if(g_last_dom_ms>0 && ms-g_last_dom_ms<(ulong)MathMax(0,InpDOMMinIntervalMs)) return;
   g_last_dom_ms=ms;
   MqlBookInfo book[];if(!MarketBookGet(_Symbol,book))return;
   int nb=ArraySize(book);
   double best_bid=0,best_ask=0,total_bid=0,total_ask=0;int bid_levels=0,ask_levels=0;
   double bp[],bv[],ap[],av[];
   ArrayResize(bp,0);ArrayResize(bv,0);ArrayResize(ap,0);ArrayResize(av,0);
   for(int i=0;i<nb;i++)
     {
      double vol=(book[i].volume_real>0?book[i].volume_real:(double)book[i].volume);
      if(book[i].type==BOOK_TYPE_BUY || book[i].type==BOOK_TYPE_BUY_MARKET)
        {
         total_bid+=vol;bid_levels++;if(best_bid==0||book[i].price>best_bid)best_bid=book[i].price;
         int k=ArraySize(bp);ArrayResize(bp,k+1);ArrayResize(bv,k+1);bp[k]=book[i].price;bv[k]=vol;
        }
      if(book[i].type==BOOK_TYPE_SELL || book[i].type==BOOK_TYPE_SELL_MARKET)
        {
         total_ask+=vol;ask_levels++;if(best_ask==0||book[i].price<best_ask)best_ask=book[i].price;
         int k=ArraySize(ap);ArrayResize(ap,k+1);ArrayResize(av,k+1);ap[k]=book[i].price;av[k]=vol;
        }
      if(InpWriteDOMLevels)
        {
         string f[];MBA_Add(f,g_run_id);MBA_Add(f,_Symbol);MBA_Add(f,MBA_DT(TimeCurrent(),true));MBA_AddL(f,i);MBA_Add(f,DOMTypeName(book[i].type));MBA_AddD(f,book[i].price,MBA_Digits());MBA_AddL(f,(long)book[i].volume);MBA_AddD(f,book[i].volume_real,6);MBA_Add(f,"LIVE_DOM");
         g_dom_levels.WriteFields(f);
        }
     }
   // top of book: the 5 best price levels of each side (sorted by price, independent of the order MarketBookGet returns)
   double best_bid_sz=0,best_ask_sz=0,top5_bid=0,top5_ask=0;
   for(int r=0;r<5;r++)
     {
      int ib=-1,ia=-1;double pb=-DBL_MAX,pa=DBL_MAX;
      for(int k=0;k<ArraySize(bp);k++) if(bv[k]>=0 && bp[k]>pb){pb=bp[k];ib=k;}
      for(int k=0;k<ArraySize(ap);k++) if(av[k]>=0 && ap[k]<pa){pa=ap[k];ia=k;}
      if(ib>=0){if(r==0)best_bid_sz=bv[ib];top5_bid+=bv[ib];bv[ib]=-1;}
      if(ia>=0){if(r==0)best_ask_sz=av[ia];top5_ask+=av[ia];av[ia]=-1;}
     }
   double den=total_bid+total_ask;double imb=den>0?(total_bid-total_ask)/den:0;double spr=(best_bid>0&&best_ask>0)?(best_ask-best_bid)/MBA_Unit():0;
   double den5=top5_bid+top5_ask;double imb5=den5>0?(top5_bid-top5_ask)/den5:MBA_NaN();
   string f[];MBA_Add(f,g_run_id);MBA_Add(f,_Symbol);MBA_Add(f,MBA_DT(TimeCurrent(),true));MBA_AddD(f,best_bid,MBA_Digits());MBA_AddD(f,best_ask,MBA_Digits());MBA_AddD(f,spr,2);MBA_AddD(f,total_bid,6);MBA_AddD(f,total_ask,6);MBA_AddD(f,imb,6);MBA_AddL(f,bid_levels+ask_levels);
   MBA_AddD(f,best_bid_sz,6);MBA_AddD(f,best_ask_sz,6);MBA_AddD(f,top5_bid,6);MBA_AddD(f,top5_ask,6);MBA_AddD(f,imb5,6);MBA_Add(f,"LIVE_DOM");
   g_dom_snapshots.WriteFields(f);
  }

//+------------------------------------------------------------------+
//| Raw ticks (v1.23): CopyTicksRange + persistent cursor            |
//| OnTick() is only a trigger; the terminal may merge NewTick       |
//| events, so ticks are read as ranges from the stored cursor.      |
//+------------------------------------------------------------------+
bool WriteRawTick(const MqlTick &tk,string source)
  {
   // B3: tick_direction compares consecutive TRADE prices; quote-only ticks get 0. trade_side = aggressor flag of the trade.
   bool is_trade=((tk.flags&TICK_FLAG_LAST)!=0 && tk.last>0);
   int td=0;
   string side="NONE";
   if(is_trade)
     {
      if(g_has_prev_tick){if(tk.last>g_prev_tick_price)td=1;else if(tk.last<g_prev_tick_price)td=-1;}
      g_prev_tick_price=tk.last;g_has_prev_tick=true;
      bool b=((tk.flags&TICK_FLAG_BUY)!=0),sl=((tk.flags&TICK_FLAG_SELL)!=0);
      side=(b&&!sl)?"BUY":((sl&&!b)?"SELL":"UNKNOWN");
     }
   double spread=(tk.bid>0&&tk.ask>0)?(tk.ask-tk.bid)/MBA_Unit():0;
   string f[];MBA_Add(f,g_run_id);MBA_Add(f,_Symbol);MBA_AddU(f,tk.time_msc);MBA_Add(f,MBA_TimeMS(tk.time_msc));MBA_AddD(f,tk.bid,MBA_Digits());MBA_AddD(f,tk.ask,MBA_Digits());MBA_AddD(f,tk.last,MBA_Digits());MBA_AddL(f,(long)tk.volume);MBA_AddD(f,tk.volume_real,4);MBA_AddL(f,(long)tk.flags);MBA_AddD(f,spread,2);MBA_Add(f,IntegerToString(td));MBA_Add(f,side);MBA_Add(f,source);
   return g_rawticks.WriteFields(f);
  }

void InitRawTickCursor()
  {
   g_rt_ready=false;
   if(!InpWriteRawTicks) return;
   ulong now_ms=(ulong)TimeCurrent()*1000ULL;
   string tail[];
   int k=g_rawticks.TailLines(tail,300);
   if(k>0)
     {
      string c[];
      ulong last=0;
      if(StringSplit(tail[k-1],',',c)>2) last=(ulong)StringToInteger(c[2]);
      if(last>0)
        {
         int dupe=0;
         for(int q=k-1;q>=0;q--)
           {
            string d[];
            if(StringSplit(tail[q],',',d)>2 && (ulong)StringToInteger(d[2])==last) dupe++; else break;
           }
         g_rt_cursor=last;g_rt_dupe=dupe;
         if(InpRawTickBackfillDays>0 && now_ms>last && (now_ms-last)>(ulong)InpRawTickBackfillDays*86400000ULL)
           {
            ulong newc=now_ms-(ulong)InpRawTickBackfillDays*86400000ULL;
            LogError("WARN:RawTickGap",StringFormat("last stored tick %s is older than InpRawTickBackfillDays=%d; cursor moved to %s (ticks in between are NOT collected)",MBA_TimeMS(last),InpRawTickBackfillDays,MBA_TimeMS(newc)));
            g_rt_cursor=newc;g_rt_dupe=0;
           }
         g_rt_ready=true;
         return;
        }
     }
   g_rt_cursor=(InpRawTickBackfillDays>0)?(now_ms-(ulong)InpRawTickBackfillDays*86400000ULL):now_ms;
   g_rt_dupe=0;
   g_rt_ready=true;
   LogError("INFO:RawTickStart",StringFormat("first RAW_TICKS run, cursor=%s backfill_days=%d",MBA_TimeMS(g_rt_cursor),InpRawTickBackfillDays));
  }

void CaptureRawTicks()
  {
   if(!InpWriteRawTicks || !g_rt_ready) return;
   ulong t0=GetTickCount64();
   ulong chunk=(ulong)MathMax(60,InpRawTickChunkSec)*1000ULL;
   for(int guard=0;guard<500;guard++)
     {
      ulong now_ms=(ulong)TimeCurrent()*1000ULL;
      ulong from=g_rt_cursor;
      ulong to=0;
      bool chunked=false;
      if(now_ms>from && now_ms-from>chunk){to=from+chunk;chunked=true;}
      MqlTick tk[];
      ResetLastError();
      int n=CopyTicksRange(_Symbol,tk,COPY_TICKS_ALL,from,to);
      if(n<0)
        {
         g_rt_err++;
         if(g_rt_err<=20 || g_rt_err%100==0) LogError("CopyTicksRange",StringFormat("failed from=%s chunked=%s",MBA_TimeMS(from),MBA_Bool(chunked)));
         return;
        }
      string src=(now_ms>from && now_ms-from>5000)?"BACKFILL_RANGE":"CAPTURE_RANGE";
      int skipped=0;
      bool budget_hit=false;
      for(int k=0;k<n;k++)
        {
         if((ulong)tk[k].time_msc<g_rt_cursor) continue;
         if((ulong)tk[k].time_msc==g_rt_cursor && skipped<g_rt_dupe){skipped++;continue;}
         if(!WriteRawTick(tk[k],src)){g_rt_err++;LogError("WriteRawTick","write failed");return;}
         if((ulong)tk[k].time_msc==g_rt_cursor) g_rt_dupe++;
         else {g_rt_cursor=(ulong)tk[k].time_msc;g_rt_dupe=1;}
         g_dq_raw++;g_rows_since_flush++;
         if((k&1023)==1023 && (long)(GetTickCount64()-t0)>(long)MathMax(50,InpRawTickBudgetMs)){budget_hit=true;break;}
        }
      if(budget_hit) break;
      if(!chunked) break;
      // whole chunk consumed: move to its end (a tick exactly at `to` would already have moved the cursor there)
      if(g_rt_cursor<to){g_rt_cursor=to;g_rt_dupe=0;if(n==0)g_rt_empty++;}
      if((long)(GetTickCount64()-t0)>(long)MathMax(50,InpRawTickBudgetMs)) break;
     }
   long lag=(long)((ulong)TimeCurrent()*1000ULL)-(long)g_rt_cursor;
   g_rt_lag_ms=(lag>0?lag:0);
  }

//+------------------------------------------------------------------+
//| Forward: one row per (event, horizon), written when the horizon |
//| bar closes. rr[nr-1] is the horizon bar.                         |
//+------------------------------------------------------------------+
int WriteForwardForClosedBar(int tfIndex,const MqlRates &rr[],int nr,string source)
  {
   if(!InpWriteForward) return 0;
   ENUM_TIMEFRAMES tf=MBA_TFs[tfIndex];
   int hmax=MathMin(InpForwardMaxBars,MBA_MAX_FORWARD);
   int rows=0;
   for(int h=1;h<=hmax;h++)
     {
      int ei=nr-1-h;
      if(ei<1) break;
      double atr=MBA_ATRAt(rr,ei,InpATRPeriod);
      string ekey=BuildEventKey(tf,rr[ei].time);
      string f[];
      MBA_FillForwardRow(f,g_run_id,ekey,BuildEventId(tf,rr[ei].time),g_broker,g_server,"LIVE",MBA_TFName(tf),rr,ei,h,atr,source);
      if(g_forward[tfIndex].WriteFields(f)){rows++;g_rows_since_flush++;}
      else LogError("WriteForward",MBA_TFName(tf)+" "+ekey+" h="+IntegerToString(h));
     }
   return rows;
  }

//+------------------------------------------------------------------+
//| Process one closed bar (live or back-fill)                       |
//| The bar is marked as processed (g_last_bar) only after its       |
//| candle row is on disk. Failures are retried.                     |
//+------------------------------------------------------------------+
bool BarFailed(int i,datetime t,string why)
  {
   g_fail_n[i]++;g_dq_retry[i]++;
   LogError("ProcessBar",StringFormat("%s %s %s attempt=%d/%d",MBA_TFName(MBA_TFs[i]),why,TimeToString(t,TIME_DATE|TIME_MINUTES),g_fail_n[i],MathMax(1,InpMaxBarRetries)));
   if(g_fail_n[i]>=MathMax(1,InpMaxBarRetries))
     {
      // give up on this bar so the collector does not stall forever; the loss is explicit in the log and in META/data_quality
      LogError("CRITICAL:BarSkipped",StringFormat("%s %s was NOT collected (%s)",MBA_TFName(MBA_TFs[i]),TimeToString(t,TIME_DATE|TIME_MINUTES),why));
      g_dq_skipped[i]++;
      g_last_bar[i]=t;
      g_fail_n[i]=0;
      g_retry_at[i]=0;
     }
   else g_retry_at[i]=GetTickCount64()+(ulong)MathMax(200,InpRetryDelayMs);
   return false;
  }

bool ProcessBar(int i,int shift,string source)
  {
   ENUM_TIMEFRAMES tf=MBA_TFs[i];
   datetime t=iTime(_Symbol,tf,shift);
   if(t<=0){g_retry_at[i]=GetTickCount64()+(ulong)MathMax(200,InpRetryDelayMs);return false;}
   int want=MathMax(InpFeatureLookback+5,120);
   MqlRates rr[];
   int nr=CopyRates(_Symbol,tf,shift,want,rr);
   if(nr<3 || rr[nr-1].time!=t) return BarFailed(i,t,"rates unavailable");
   int idx=nr-1;
   MBA_BarCtx c;
   c.run_id=g_run_id;c.symbol=_Symbol;c.tf_name=MBA_TFName(tf);c.source=source;c.broker=g_broker;c.server=g_server;c.data_source="LIVE";
   c.bar=rr[idx];c.server_time=t;
   c.event_id=BuildEventId(tf,t);c.event_key=BuildEventKey(tf,t);
   // ---- time basis (v1.23: history is converted with the DST rule of the bar date)
   int off=0;
   bool dst_mismatch=false;
   if(InpUseDynamicUTC)
     {
      off=MBA_OffsetAt(t,g_dst_mode,FixedInputOffsetSec());
      if(g_dst_mode==MBA_DST_US_NY_CLOSE)
        {
         c.utc_basis=MBA_DstBasisName(g_dst_mode);
         // cross-check against the live clock when the bar just closed
         if(source=="LIVE_CAPTURE" && (TimeTradeServer()-t)<=(datetime)(PeriodSeconds(tf)+3600) && MBA_ServerOffsetSec()!=off) dst_mismatch=true;
        }
      else c.utc_basis=(source=="LIVE_CAPTURE"?"LIVE_CLOCK_OFFSET":"BACKFILL_ASSUMES_CURRENT_OFFSET");
     }
   else {off=FixedInputOffsetSec();c.utc_basis="FIXED_INPUT";}
   // Brazil had DST until 2019-02-17: older history converted with a fixed offset may be 1 h off (flagged, not corrected)
   if(t<D'2019.02.17 00:00' && g_dst_mode!=MBA_DST_US_NY_CLOSE) c.utc_basis+="_PRE2019_BR_DST_UNHANDLED";
   c.utc_offset_sec=off;c.utc_time=t-(datetime)off;
   c.analysis_time=c.utc_time+(datetime)B3_BRT_OFFSET_SEC;      // analysis clock = BRT (hour, minute, slot_hhmm, session are BRT)
   // ---- geometry
   c.range=MBA_Range(c.bar);c.body=MBA_Body(c.bar);c.uw=MBA_UpperWick(c.bar);c.lw=MBA_LowerWick(c.bar);
   double prev_close=rr[idx-1].close;
   c.true_range=MathMax(c.range,MathMax(MathAbs(c.bar.high-prev_close),MathAbs(c.bar.low-prev_close)));
   c.atr=MBA_ATRAt(rr,idx,InpATRPeriod);
   c.avg_tv=MBA_AvgTickVolumeAt(rr,idx,InpFeatureLookback);
   c.vr=c.avg_tv>0?(double)c.bar.tick_volume/c.avg_tv:1.0;
   c.rv_avg=MBA_AvgRealVolumeAt(rr,idx,InpFeatureLookback);
   c.rv_ratio=c.rv_avg>0?(double)c.bar.real_volume/c.rv_avg:MBA_NaN();
   c.bar_spread=(double)c.bar.spread*_Point/MBA_Unit();
   int sec=PeriodSeconds(tf);
   c.gap_bars=0;
   if(sec>0 && tf!=PERIOD_MN1){int g=(int)((t-rr[idx-1].time)/sec)-1;c.gap_bars=(g>0?g:0);}
   c.pattern=MBA_Patterns(rr,idx);
   c.structure_at_close=MBA_StateFromRates(rr,idx,InpFeatureLookback);
   c.structure_before=MBA_StateFromRates(rr,idx-1,InpFeatureLookback);
   c.vol_state=MBA_VolatilityState(MBA_SafeRatio(c.range,c.atr));
   // ---- ticks (single aggregate per bar)
   bool want_ticks=(InpTickHistoryDays<=0) || (t>=TimeTradeServer()-(datetime)InpTickHistoryDays*86400);
   if(want_ticks && !g_tc_seeded[i]) SeedTickHistory(i,shift);
   datetime nxt=(shift>=1?iTime(_Symbol,tf,shift-1):0);
   datetime end=(nxt>t?nxt-1:MBA_NextBarTime(t,tf)-1);
   if(sec>0 && tf!=PERIOD_MN1) end=MathMin(end,t+sec-1);
   MBA_TickAgg ta;
   MBA_ResetTickAgg(ta);
   c.tick_ok=want_ticks && MBA_CopyTickAggregate(_Symbol,t,end,ta);
   c.tick_count=c.tick_ok?ta.tick_count:0;
   c.tick_density=c.tick_ok?(double)ta.tick_count/MathMax(1.0,(double)MathMax(sec,60)/60.0):MBA_NaN();
   double mtc=MeanTickCount(i);
   c.tick_density_ratio=(c.tick_ok&&mtc>0)?(double)ta.tick_count/mtc:MBA_NaN();
   c.spread_avg=c.tick_ok?MBA_SafeRatio(ta.spread_sum,(double)MathMax(1,ta.tick_count)):MBA_NaN();
   c.spread_max=c.tick_ok?ta.spread_max:MBA_NaN();
   c.spread_min=c.tick_ok?ta.spread_min:MBA_NaN();
   // ---- order flow of the candle (trade ticks with aggressor side); NaN/0 when the tick history is unavailable
   double side_vol=ta.buy_volume+ta.sell_volume;
   c.trade_count=c.tick_ok?ta.trade_count:0;
   c.traded_volume=c.tick_ok?ta.traded_volume:MBA_NaN();
   c.buy_volume=c.tick_ok?ta.buy_volume:MBA_NaN();
   c.sell_volume=c.tick_ok?ta.sell_volume:MBA_NaN();
   c.aggr_status=c.tick_ok?MBA_AggressorStatus(ta):"NA";
   bool aggr_ok=(c.aggr_status=="OK");   // delta is only written when the aggressor flag looks real (raw buy/sell volume is always kept)
   c.delta_volume=(c.tick_ok&&aggr_ok)?ta.buy_volume-ta.sell_volume:MBA_NaN();
   c.delta_ratio=(c.tick_ok&&aggr_ok&&side_vol>0)?(ta.buy_volume-ta.sell_volume)/side_vol:MBA_NaN();
   c.aggressor_cov=(c.tick_ok&&ta.traded_volume>0)?side_vol/ta.traded_volume:MBA_NaN();
   c.vwap=(c.tick_ok&&ta.traded_volume>0)?ta.pv_sum/ta.traded_volume:MBA_NaN();
   // ---- session clock (BRT) and contract (known at the bar open)
   MqlDateTime dab;TimeToStruct(c.analysis_time,dab);
   int mod_brt=dab.hour*60+dab.min;
   c.min_since_open=(g_b3_open_min>=0)?(double)(mod_brt-g_b3_open_min):MBA_NaN();
   c.min_to_close=(g_b3_close_min>=0)?(double)(g_b3_close_min-mod_brt):MBA_NaN();
   MqlDateTime dub;TimeToStruct(c.utc_time,dub);
   c.min_since_ny=(double)(dub.hour*60+dub.min-B3_NyOpenUtcMinute(c.utc_time));
   c.contract_expiry=(datetime)SymbolInfoInteger(_Symbol,SYMBOL_EXPIRATION_TIME);
   if(c.contract_expiry<=0){c.days_to_expiry=MBA_NaN();c.near_expiry="NA";}
   else if(t>c.contract_expiry){c.days_to_expiry=MBA_NaN();c.near_expiry="UNKNOWN";}   // continuous series: the expiry read now does not describe this old bar
   else {c.days_to_expiry=(double)(c.contract_expiry-t)/86400.0;c.near_expiry=(c.days_to_expiry<=InpNearExpiryDays)?"TRUE":"FALSE";}
   // ---- audit: candle served by the broker vs candle rebuilt from the ticks (trade prices for LAST charts, bid for BID charts)
   MBA_OhlcCheck(c.bar,ta,c.tick_ok,InpOhlcTolerancePoints,c.ohlc_status,c.ohlc_dev);
   // ---- location / levels (all known before the event bar opens, except *_open which are the open of the period)
   double dopen=0,wopen=0,mopen=0,pdh=0,pdl=0;
   MqlRates d1[],w1[],mn[];
   if(CopyRates(_Symbol,PERIOD_D1,t-15*86400,t,d1)>0){dopen=MBA_OpenAtOrBefore(d1,t);MBA_PrevDayLevels(d1,t,pdh,pdl);}
   if(CopyRates(_Symbol,PERIOD_W1,t-21*86400,t,w1)>0) wopen=MBA_OpenAtOrBefore(w1,t);
   if(CopyRates(_Symbol,PERIOD_MN1,t-75*86400,t,mn)>0) mopen=MBA_OpenAtOrBefore(mn,t);
   double px=c.bar.close;
   c.d_open_pts=dopen>0?(px-dopen)/_Point:MBA_NaN();
   c.w_open_pts=wopen>0?(px-wopen)/_Point:MBA_NaN();
   c.m_open_pts=mopen>0?(px-mopen)/_Point:MBA_NaN();
   c.pdh_atr=MBA_DistATR(px,pdh,c.atr);c.pdl_atr=MBA_DistATR(px,pdl,c.atr);
   double ph=0,pl=0;int from=MathMax(0,idx-InpFeatureLookback);
   ph=rr[from].high;pl=rr[from].low;
   for(int j=from;j<idx;j++){ph=MathMax(ph,rr[j].high);pl=MathMin(pl,rr[j].low);}
   c.prev_high_atr=MBA_DistATR(px,ph,c.atr);c.prev_low_atr=MBA_DistATR(px,pl,c.atr);
   double sh=0,sl=0;MBA_SwingLevels(rr,idx,sh,sl);
   c.swing_high_atr=MBA_DistATR(px,sh,c.atr);c.swing_low_atr=MBA_DistATR(px,sl,c.atr);
   c.sess_high_atr=MBA_NaN();c.sess_low_atr=MBA_NaN();
   if(sec>0 && sec<=3600 && g_b3_open_srv_sec>=0)
     {
      // B3: "session" = trading day since the first open of the symbol (server clock), known before the event bar opens
      MqlDateTime ds;TimeToStruct(t,ds);
      datetime day0s=t-(datetime)(ds.hour*3600+ds.min*60+ds.sec);
      datetime sess_start_server=day0s+(datetime)g_b3_open_srv_sec;
      if(t>sess_start_server)
        {
         MqlRates m1[];
         if(CopyRates(_Symbol,PERIOD_M1,sess_start_server,t-1,m1)>0)
           {
            double shi=0,slo=0;
            if(MBA_SessionLevels(m1,sess_start_server,t,shi,slo)){c.sess_high_atr=MBA_DistATR(px,shi,c.atr);c.sess_low_atr=MBA_DistATR(px,slo,c.atr);}
           }
        }
     }
   // ---- multi-timeframe context: only bars closed BEFORE the event bar opens
   for(int s=0;s<MBA_TF_COUNT;s++)
     {
      ENUM_TIMEFRAMES htf=MBA_TFs[s];
      MqlRates hr[];
      int sh_i=iBarShift(_Symbol,htf,t,false);
      if(sh_i<0){c.mtf[s]="UNKNOWN";continue;}
      int nh=CopyRates(_Symbol,htf,sh_i,InpFeatureLookback+10,hr);
      c.mtf[s]=(nh>0)?MBA_StateClosedAt(hr,htf,t,InpFeatureLookback):"UNKNOWN";
     }
   // ---- calendar (scheduled events are known in advance; actual values are not used here)
   c.news_n=0;c.news_high_n=0;c.news_min_next=MBA_NaN();c.news_min_since=MBA_NaN();
   if(!InpWriteNewsContext) c.news_state="DISABLED";
   else if(g_cal.Count()<=0 || t<g_cal_from) c.news_state="UNAVAILABLE";
   else
     {
      g_cal.Context(t,3600,c.news_n,c.news_high_n,c.news_min_next,c.news_min_since);
      c.news_state=(c.news_n>0?StringFormat("EVENTS_%d_AROUND_60M",c.news_n):"NONE_60M");
     }
   // ---- write: the candle row decides whether the bar is done (nothing else is written before it, so a retry never duplicates)
   string f[];
   MBA_FillCandleRow(f,c);
   if(!g_candles[i].WriteFields(f)) return BarFailed(i,t,"candle write failed");
   g_dq_cndl[i]++;
   if(g_dq_first[i]==0) g_dq_first[i]=t;
   g_dq_last[i]=t;
   g_fail_n[i]=0;g_retry_at[i]=0;
   if(InpWriteEvents)
     {
      MBA_FillEventRow(f,c);
      if(g_events[i].WriteFields(f)) g_dq_evt[i]++;
      else LogError("WriteEvent",MBA_TFName(tf)+" "+TimeToString(t,TIME_DATE|TIME_MINUTES));
     }
   if(c.tick_ok)
     {
      if(InpWriteTickAggregates)
        {
         if(WriteTickAggregateRow(tf,t,end,ta,source)) g_dq_tagg[i]++;
         else LogError("WriteTickAggregate",MBA_TFName(tf)+" "+TimeToString(t,TIME_DATE|TIME_MINUTES));
        }
      PushTickCount(i,ta.tick_count);
      g_dq_tickok[i]++;
     }
   else g_dq_tickmiss[i]++;
   if(c.ohlc_status=="OK" || c.ohlc_status=="DIFF")
     {
      g_dq_ohlc_chk[i]++;
      if(c.ohlc_status=="DIFF") g_dq_ohlc_diff[i]++;
      if(c.ohlc_dev>g_dq_ohlc_dev[i]) g_dq_ohlc_dev[i]=c.ohlc_dev;
     }
   if(c.gap_bars>0){g_dq_gap_ev[i]++;if(c.gap_bars>g_dq_gap_max[i])g_dq_gap_max[i]=c.gap_bars;}
   if(dst_mismatch) g_dq_dst_mm[i]++;
   g_dq_fwd[i]+=WriteForwardForClosedBar(i,rr,nr,source);
   g_last_bar[i]=t;
   g_rows_since_flush++;
   return true;
  }

//+------------------------------------------------------------------+
//| Time-based forward engine (v1.23)                                |
//| For every event of a timeframe <= InpTimeFwdMaxTFSec, once the   |
//| longest horizon is complete, writes one row per horizon (minutes)|
//| measured on M1 bars. Cursor = last event_time in the file.       |
//+------------------------------------------------------------------+
bool EnsureM1Cache(datetime need_from,datetime need_to)
  {
   if(ArraySize(g_m1c)>0 && need_from>=g_m1c_from && need_to<=g_m1c_to) return true;
   datetime a=need_from-120;
   datetime b=need_to+(datetime)MathMax(600,InpTimeFwdCacheMin)*60;
   datetime lim=iTime(_Symbol,PERIOD_M1,0)-1;
   if(b>lim) b=lim;
   ArrayResize(g_m1c,0);
   int n=CopyRates(_Symbol,PERIOD_M1,a,b,g_m1c);
   if(n<=0)
     {
      ArrayResize(g_m1c,0);
      g_m1_nd_from=a;g_m1_nd_to=b;                  // no M1 bars at all in this window: later events inside it are skipped at once
      LogError("INFO:TimeFwdNoM1",StringFormat("no M1 bars between %s and %s in this terminal; FORWARD_TIME skipped for events in that window",TimeToString(a,TIME_DATE|TIME_MINUTES),TimeToString(b,TIME_DATE|TIME_MINUTES)));
      return false;
     }
   ArraySetAsSeries(g_m1c,false);
   g_m1c_from=a;g_m1c_to=b;
   return (need_to<=b);
  }

bool TimeFwdOne(int i)
  {
   if(!g_tfwd_on[i]) return false;
   ENUM_TIMEFRAMES tf=MBA_TFs[i];
   if(g_tfwd_last[i]==0)
     {
      string c[];
      string ll=g_tfwd[i].LastDataLine();
      if(StringLen(ll)>0 && StringSplit(ll,',',c)>9) g_tfwd_last[i]=StringToTime(c[9]);              // event_time of the last row
      else
        {
         string fl=g_candles[i].FirstDataLine();
         if(StringLen(fl)==0 || StringSplit(fl,',',c)<=8) return false;                              // no candle yet
         datetime ft=StringToTime(c[8]);
         if(ft<=0) return false;
         g_tfwd_last[i]=ft-1;
        }
      if(g_tfwd_last[i]==0) return false;
     }
   datetime m1_first=(datetime)SeriesInfoInteger(_Symbol,PERIOD_M1,SERIES_TERMINAL_FIRSTDATE);
   for(int it=0;it<3000;it++)
     {
      int sh=iBarShift(_Symbol,tf,g_tfwd_last[i],false);
      if(sh<0) return false;
      int ns=sh-1;
      if(ns<1) return false;
      datetime eo=iTime(_Symbol,tf,ns);
      if(eo<=0 || eo>g_last_bar[i]) return false;                 // candle of this event not written yet
      datetime ec=iTime(_Symbol,tf,ns-1);
      if(ec<=eo) ec=eo+(datetime)PeriodSeconds(tf);
      datetime need_to=ec+(datetime)(g_hmax*60);
      if(iTime(_Symbol,PERIOD_M1,0)<need_to) return false;        // longest horizon not complete yet
      if(ec<m1_first || m1_first<=0)                              // no M1 history that old in this terminal: cheap skip
        {
         g_tfwd_last[i]=eo;g_dq_tfwd_skip[i]++;
         continue;
        }
      if(ec>=g_m1_nd_from && need_to<=g_m1_nd_to)                 // inside a window already known to be empty
        {
         g_tfwd_last[i]=eo;g_dq_tfwd_skip[i]++;
         continue;
        }
      if(!EnsureM1Cache(ec,need_to-1))
        {
         g_tfwd_last[i]=eo;g_dq_tfwd_skip[i]++;                  // EnsureM1Cache logged the empty window
         continue;
        }
      int want=MathMax(InpFeatureLookback+5,120);
      MqlRates rr[];
      int nr=CopyRates(_Symbol,tf,ns,want,rr);
      if(nr<3 || rr[nr-1].time!=eo)
        {
         g_tfwd_fail[i]++;
         if(g_tfwd_fail[i]>=MathMax(1,InpMaxBarRetries))
           {
            LogError("CRITICAL:TimeFwdSkipped",StringFormat("%s %s event rates unavailable",MBA_TFName(tf),TimeToString(eo,TIME_DATE|TIME_MINUTES)));
            g_tfwd_last[i]=eo;g_tfwd_fail[i]=0;g_dq_tfwd_skip[i]++;
            continue;
           }
         return false;
        }
      g_tfwd_fail[i]=0;
      int idx=nr-1;
      MBA_TFwdEvent e;
      e.run_id=g_run_id;e.event_key=BuildEventKey(tf,eo);e.event_id=BuildEventId(tf,eo);e.broker=g_broker;e.server=g_server;e.symbol=_Symbol;
      e.tf_name=MBA_TFName(tf);e.data_source="LIVE";e.source="TIME_FORWARD";
      e.event_open=eo;e.event_close=ec;e.ref=rr[idx].close;e.atr=MBA_ATRAt(rr,idx,InpATRPeriod);
      e.spread_points=(double)rr[idx].spread*_Point/MBA_Unit();e.commission_points=g_comm_points;e.dir=MBA_Direction(rr[idx]);
      int r=MBA_WriteTimeForward(g_tfwd[i],e,g_m1c,g_hz,g_ptgt);
      if(r<0){LogError("WriteTimeForward",MBA_TFName(tf)+" "+TimeToString(eo,TIME_DATE|TIME_MINUTES));return false;}
      g_dq_tfwd[i]+=r;g_rows_since_flush+=r;
      g_tfwd_last[i]=eo;
      return true;                                                 // one expensive event per call
     }
   return true;
  }

//+------------------------------------------------------------------+
//| META/data_quality                                                |
//+------------------------------------------------------------------+
void WriteQuality()
  {
   g_last_quality=TimeTradeServer();
   for(int i=0;i<MBA_TF_COUNT;i++)
     {
      ENUM_TIMEFRAMES tf=MBA_TFs[i];
      long expected=0;
      if(g_dq_first[i]>0 && g_dq_last[i]>=g_dq_first[i])
        {
         // real bars held by the terminal between the first and last bar of this run (Bars(start,stop) over a history hole returns a theoretical count)
         int s1=iBarShift(_Symbol,tf,g_dq_first[i],true),s2=iBarShift(_Symbol,tf,g_dq_last[i],true);
         if(s1>=0 && s2>=0 && s1>=s2) expected=s1-s2+1;
        }
      long missing=expected-g_dq_cndl[i];
      long wfail=g_candles[i].WriteFailures()+g_events[i].WriteFailures()+g_forward[i].WriteFailures()+g_tickagg[i].WriteFailures()+g_tfwd[i].WriteFailures();
      string status="OK";
      if(g_bf_wait[i] && g_dq_cndl[i]==0) status="WAITING_HISTORY";
      else if(g_dq_cndl[i]==0) status="NO_BARS_THIS_RUN";
      else if(missing>0 || g_dq_skipped[i]>0 || wfail>0) status="CHECK";
      else if(missing<0) status="MORE_ROWS_THAN_BARS";
      string f[];
      MBA_Add(f,g_run_id);MBA_Add(f,MBA_DT(TimeTradeServer(),true));MBA_Add(f,MBA_DT(TimeGMT(),true));MBA_Add(f,_Symbol);MBA_Add(f,MBA_TFNames[i]);
      MBA_Add(f,g_dq_first[i]>0?MBA_DT(g_dq_first[i],true):"");MBA_Add(f,g_dq_last[i]>0?MBA_DT(g_dq_last[i],true):"");
      MBA_AddL(f,expected);MBA_AddL(f,g_dq_cndl[i]);MBA_AddL(f,missing);MBA_AddL(f,g_dq_evt[i]);MBA_AddL(f,g_dq_fwd[i]);MBA_AddL(f,g_dq_tagg[i]);MBA_AddL(f,g_dq_tfwd[i]);MBA_AddL(f,g_dq_tfwd_skip[i]);
      MBA_AddL(f,g_dq_retry[i]);MBA_AddL(f,g_dq_skipped[i]);MBA_AddL(f,wfail);MBA_AddL(f,g_dq_tickok[i]);MBA_AddL(f,g_dq_tickmiss[i]);
      MBA_AddL(f,g_dq_ohlc_chk[i]);MBA_AddL(f,g_dq_ohlc_diff[i]);MBA_AddD(f,g_dq_ohlc_dev[i],2);MBA_AddL(f,g_dq_gap_ev[i]);MBA_AddL(f,g_dq_gap_max[i]);MBA_AddL(f,g_dq_dst_mm[i]);
      MBA_Add(f,"");MBA_Add(f,"");MBA_Add(f,"");MBA_Add(f,"");MBA_Add(f,status);
      g_quality.WriteFields(f);
     }
   if(InpWriteRawTicks)
     {
      string f[];
      MBA_Add(f,g_run_id);MBA_Add(f,MBA_DT(TimeTradeServer(),true));MBA_Add(f,MBA_DT(TimeGMT(),true));MBA_Add(f,_Symbol);MBA_Add(f,"RAW_TICKS");
      for(int k=0;k<12;k++) MBA_Add(f,"");              // columns 6..17
      MBA_AddL(f,g_rawticks.WriteFailures());           // column 18: write_failures
      for(int k=0;k<8;k++) MBA_Add(f,"");               // columns 19..26
      MBA_AddL(f,g_dq_raw);MBA_Add(f,MBA_TimeMS(g_rt_cursor));MBA_AddL(f,g_rt_lag_ms);MBA_AddL(f,g_rt_err+g_rt_empty);
      MBA_Add(f,(g_rt_err>0)?"CHECK":"OK");
      g_quality.WriteFields(f);
     }
   g_quality.Flush();
  }

int DaysFor(ENUM_TIMEFRAMES tf)
  {
   int d=InpBackfillMaxDays;
   if(tf==PERIOD_M1) d=InpDaysM1;
   else if(tf==PERIOD_M5) d=InpDaysM5;
   else if(tf==PERIOD_M15) d=InpDaysM15;
   else if(tf==PERIOD_M30) d=InpDaysM30;
   else if(tf==PERIOD_H1) d=InpDaysH1;
   else if(tf==PERIOD_H4) d=InpDaysH4;
   else if(tf==PERIOD_D1) d=InpDaysD1;
   else if(tf==PERIOD_W1) d=InpDaysW1;
   else if(tf==PERIOD_MN1) d=InpDaysMN1;
   return MathMax(1,MathMin(d,InpBackfillMaxDays));
  }

// Maximum-history start: oldest bar the terminal can provide for a timeframe
// (bounded by the server first date, the terminal "Max bars in chart" setting and InpBackfillMaxDays).
bool ResolveBackfillStart(int i)
  {
   ENUM_TIMEFRAMES tf=MBA_TFs[i];
   datetime nowl=TimeLocal();
   if(g_bf_t0[i]==0) g_bf_t0[i]=nowl;
   int sec=PeriodSeconds(tf);
   if(sec<=0) sec=60;
   long maxb=TerminalInfoInteger(TERMINAL_MAXBARS);
   long want=(long)DaysFor(tf)*86400/sec+1;
   if(tf==PERIOD_MN1) want=(long)DaysFor(tf)/28+1;
   long deep=MathMin(maxb-1,want);
   MqlRates tmp[];
   CopyRates(_Symbol,tf,(int)deep,1,tmp);                 // asks the terminal to download the deepest bar it is allowed to hold
   long total=Bars(_Symbol,tf);
   bool sync=(bool)SeriesInfoInteger(_Symbol,tf,SERIES_SYNCHRONIZED);
   if(total==g_bf_total[i]) g_bf_stable[i]++; else {g_bf_stable[i]=0;g_bf_total[i]=total;}
   bool timeout=(nowl-g_bf_t0[i])>=InpBackfillSyncWaitSec;
   if(!(sync && g_bf_stable[i]>=3) && !timeout) return false;
   // history depth in BARS from the requested number of DAYS (weekends/breaks make bars-per-day < 86400/period)
   datetime cap_t=TimeTradeServer()-(datetime)DaysFor(tf)*86400;
   int sh_cap=iBarShift(_Symbol,tf,cap_t,false);
   long depth=MathMin(total,maxb)-1;
   if(sh_cap>0) depth=MathMin(depth,(long)sh_cap);
   if(depth<1) depth=1;
   int pad=InpFeatureLookback+3;                           // skip the first bars: not enough lookback for indicators
   long start_shift=depth-pad;
   if(start_shift<1) start_shift=1;
   datetime t0=iTime(_Symbol,tf,(int)start_shift);
   bool limited=(total>=maxb-1 && (sh_cap<=0 || sh_cap>maxb-1));
   string lf[];MBA_Add(lf,g_run_id);MBA_Add(lf,MBA_DT(TimeCurrent(),true));MBA_Add(lf,_Symbol);MBA_Add(lf,"INFO:BackfillStart");
   MBA_Add(lf,StringFormat("%s first_bar=%s requested_days=%d bars_local=%d max_bars_in_chart=%d server_first=%s limited_by_max_bars=%s timeout=%s",MBA_TFName(tf),MBA_DT(t0,true),DaysFor(tf),(int)total,(int)maxb,MBA_DT((datetime)SeriesInfoInteger(_Symbol,tf,SERIES_SERVER_FIRSTDATE),true),MBA_Bool(limited),MBA_Bool(timeout)));
   MBA_AddL(lf,0);
   g_errors.WriteFields(lf);
   g_bf_wait[i]=false;
   if(t0>0) g_bf_first[i]=t0;
   else g_last_bar[i]=iTime(_Symbol,tf,1);                  // nothing deep available: just go live
   return true;
  }

// Process ONE closed bar after g_last_bar (live bar, restart gap or initial history). Returns true when more bars remain.
bool CatchUpOne(int i)
  {
   ENUM_TIMEFRAMES tf=MBA_TFs[i];
   if(g_bf_wait[i]){ResolveBackfillStart(i);return false;}
   if(GetTickCount64()<g_retry_at[i]) return false;            // a failed bar waits before the next attempt
   if(g_bf_first[i]>0)
     {
      int sh0=iBarShift(_Symbol,tf,g_bf_first[i],true);
      if(sh0>=1)
        {
         // g_bf_first is cleared only after the bar is really processed (v1.22 cleared it first and a failure jumped to live, skipping the history)
         if(ProcessBar(i,sh0,(sh0==1)?"LIVE_CAPTURE":"BACKFILL_SERVER")) g_bf_first[i]=0;
         else if(g_last_bar[i]>=g_bf_first[i]) g_bf_first[i]=0;  // the bar was given up after the retry limit
         return (sh0>1) || g_bf_first[i]>0;
        }
      g_bf_first[i]=0;
     }
   datetime latest=iTime(_Symbol,tf,1);
   if(latest<=0 || latest<=g_last_bar[i]) return false;
   int shift=1;
   if(g_last_bar[i]>0)
     {
      int sh=iBarShift(_Symbol,tf,g_last_bar[i],true);
      // v1.23.1: always the NEXT bar after the last stored one. The old cap (MathMin(sh-1,InpMaxCatchupBars)) jumped to the bar InpMaxCatchupBars from now
      // whenever more bars were pending, silently skipping the rest of the history (M1 kept only 200001 candles).
      if(sh>1) shift=sh-1;
     }
   ProcessBar(i,shift,(shift==1)?"LIVE_CAPTURE":"BACKFILL_SERVER");
   return shift>1;
  }

//+------------------------------------------------------------------+
int OnInit()
  {
   g_broker=MBA_SafeToken(AccountInfoString(ACCOUNT_COMPANY));
   g_server=MBA_SafeToken(AccountInfoString(ACCOUNT_SERVER));
   g_run_id=StringFormat("LIVE_%s_%s",MBA_SafeName(_Symbol),TimeToString(TimeCurrent(),TIME_DATE|TIME_MINUTES|TIME_SECONDS));
   g_dst_mode=InpUseDynamicUTC?MBA_ResolveDstMode((int)InpDstMode):MBA_DST_FIXED_INPUT;
   // price unit of every *_points column (before any row or META is written)
   if(InpUnitMode==B3_UNIT_TICK) g_b3_unit=SymbolInfoDouble(_Symbol,SYMBOL_TRADE_TICK_SIZE);
   else if(InpUnitMode==B3_UNIT_CUSTOM) g_b3_unit=InpCustomUnit;
   else if(InpUnitMode==B3_UNIT_AUTO) g_b3_unit=(StringFind(_Symbol,"WDO")==0)?1.0:0.0;
   else g_b3_unit=0.0;
   if((InpUnitMode==B3_UNIT_TICK || InpUnitMode==B3_UNIT_CUSTOM) && !(g_b3_unit>0.0))
     {
      Print("MBA_B3: invalid price unit (tick size / custom unit must be > 0). Collection aborted.");
      return INIT_PARAMETERS_INCORRECT;
     }
   if(!InitWriters())
     {
      Print("MBA: could not open one or more output files (check the folder/permissions). Collection aborted.");
      return INIT_FAILED;
     }
   B3_LoadSessionBounds();
   WriteRun();
   WriteSpec();
   LogError("INFO:UtcMode",StringFormat("server_utc_offset_now=%d s, history conversion=%s",MBA_ServerOffsetSec(),MBA_DstBasisName(g_dst_mode)));
   // schema change: older parts with another header stay untouched; history is rebuilt under the new schema
   for(int i=0;i<MBA_TF_COUNT;i++)
      if(g_candles[i].HasForeignParts())
        {
         LogError("WARN:SchemaChange",MBA_TFName(MBA_TFs[i])+" has CSV parts with another header (older schema). Rows of schema "+MBA_SCHEMA_VERSION+" go to new parts; archive the old LIVE folder first to avoid mixing schemas.");
         break;
        }
   // time-based forward configuration
   ArrayResize(g_hz,0);
   if(InpWriteTimeForward) MBA_ParseHorizons(InpTimeHorizonsMin,g_hz);
   g_hmax=(ArraySize(g_hz)>0?g_hz[ArraySize(g_hz)-1]:0);
   g_ptgt[0]=InpTimeFwdTargetP1;g_ptgt[1]=InpTimeFwdTargetP2;g_ptgt[2]=InpTimeFwdTargetP3;
   if(InpAutoTargets && StringFind(_Symbol,"WDO")==0 && g_b3_unit==1.0){g_ptgt[0]=2;g_ptgt[1]=3;g_ptgt[2]=5;}
   double tv=SymbolInfoDouble(_Symbol,SYMBOL_TRADE_TICK_VALUE),ts=SymbolInfoDouble(_Symbol,SYMBOL_TRADE_TICK_SIZE);
   double vpp=(ts>0?tv*MBA_Unit()/ts:0);   // money per price unit per contract
   g_comm_points=(InpCommissionPerLotDeclared>0 && vpp>0)?InpCommissionPerLotDeclared/vpp:0;
   for(int i=0;i<MBA_TF_COUNT;i++)
     {
      int ps=PeriodSeconds(MBA_TFs[i]);
      g_tfwd_on[i]=(InpWriteTimeForward && g_hmax>0 && ps>0 && ps<=InpTimeFwdMaxTFSec);
     }
   // resume: continue after the last stored bar of each timeframe (no duplicates, gaps are back-filled)
   for(int i=0;i<MBA_TF_COUNT;i++)
     {
      datetime latest=iTime(_Symbol,MBA_TFs[i],1);
      g_last_bar[i]=latest;
      string ll=g_candles[i].LastDataLine();
      if(StringLen(ll)>0)
        {
         string c[];
         if(StringSplit(ll,',',c)>8)
           {
            datetime lt=StringToTime(c[8]);   // server_time column
            // resume from the stored bar even when the terminal series is still stale right after a start (latest < lt): CatchUpOne only advances when latest > g_last_bar, so nothing is rewritten
            if(lt>0) g_last_bar[i]=lt;
           }
        }
      else if(InpBackfillMaxHistory)
        {
         g_last_bar[i]=0;                      // set by ResolveBackfillStart once the terminal has the deep history
         g_bf_wait[i]=true;
        }
      else if(InpInitialBackfillDays>0)
        {
         // fresh start: begin InpInitialBackfillDays back; bars are produced in small batches by OnTimer
         int sh0=iBarShift(_Symbol,MBA_TFs[i],TimeCurrent()-(datetime)InpInitialBackfillDays*86400,false);
         if(sh0>1){datetime st=iTime(_Symbol,MBA_TFs[i],sh0);if(st>0)g_last_bar[i]=st;}
        }
     }
   // news de-duplication across restarts (calendar_value_id|revision|actual_value)
   ArrayResize(g_news_seen,0);
   if(InpWriteNewsContext)
     {
      string keys[];
      int nk=g_news.LoadKeys(keys,2,6,7);
      for(int k=0;k<nk;k++) MarkNewsSeen(keys[k]);
     }
   g_last_news_poll=0;g_cal_loaded_at=0;
   RefreshCalendarWindow();
   // calendar history for the whole back-fill window (surprise = actual vs forecast can then be studied); runs once, de-duplicated
   if(InpWriteNewsContext && (InpBackfillMaxHistory || InpInitialBackfillDays>0))
     {
      datetime now=TimeTradeServer();
      int nw=WriteCalendarRange(now-(datetime)CalendarDays()*86400,now,"CALENDAR_BACKFILL");
      string lf[];MBA_Add(lf,g_run_id);MBA_Add(lf,MBA_DT(TimeCurrent(),true));MBA_Add(lf,_Symbol);MBA_Add(lf,"INFO:CalendarBackfill");MBA_Add(lf,StringFormat("rows_written=%d days=%d",nw,CalendarDays()));MBA_AddL(lf,0);
      g_errors.WriteFields(lf);
     }
   InitRawTickCursor();
   if(InpWriteDOM)MarketBookAdd(_Symbol);
   g_last_quality=TimeTradeServer();
   EventSetTimer(1);
   return INIT_SUCCEEDED;
  }

void OnDeinit(const int reason)
  {
   EventKillTimer();
   if(InpWriteDOM)MarketBookRelease(_Symbol);
   WriteQuality();
   FlushAll();
   for(int i=0;i<MBA_TF_COUNT;i++){g_candles[i].Close();g_events[i].Close();g_forward[i].Close();g_tfwd[i].Close();g_tickagg[i].Close();}
   g_rawticks.Close();g_runs.Close();g_errors.Close();g_news.Close();g_dom_levels.Close();g_dom_snapshots.Close();g_spec.Close();g_quality.Close();
  }

void OnBookEvent(const string &symbol)
  {
   CaptureDOM(symbol);
  }

void OnTick()
  {
   ulong ms=GetTickCount64();
   if(ms-g_rt_last_call<250) return;                  // OnTick only triggers the range read; throttled
   g_rt_last_call=ms;
   CaptureRawTicks();
  }

void OnTimer()
  {
   RefreshCalendarWindow();
   CaptureLiveNews();
   CaptureRawTicks();
   // round-robin, one bar per timeframe per pass, within a time budget
   ulong t0=GetTickCount64();
   bool more=true;
   while(more && (long)(GetTickCount64()-t0)<(long)MathMax(100,InpBackfillBudgetMs))
     {
      more=false;
      for(int i=0;i<MBA_TF_COUNT;i++)
        {
         if(CatchUpOne(i)) more=true;
         if(TimeFwdOne(i)) more=true;
        }
     }
   if(g_rows_since_flush>=InpFlushEveryRows) FlushAll();
   if(InpQualityIntervalSec>0 && TimeTradeServer()-g_last_quality>=InpQualityIntervalSec) WriteQuality();
  }
