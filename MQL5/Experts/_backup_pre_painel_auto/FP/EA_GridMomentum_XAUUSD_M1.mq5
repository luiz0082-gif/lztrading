//+------------------------------------------------------------------+
//| EA Grid Momentum - XAUUSD M1                                     |
//| Grid bidirecional persistente, momentum por price action, TP $,  |
//| trailing rotativo, Risk Guard, painel operacional e CSV.         |
//|                                                                  |
//| IMPORTANTE: primeiro teste em Strategy Tester e conta DEMO.      |
//| Trailing virtual depende do terminal conectado.                  |
//+------------------------------------------------------------------+
#property strict
#property version   "1.10"
#property description "Grid bidirecional persistente com expansao apos choque, TP monetario, trailing virtual e telemetria."

#include <Trade/Trade.mqh>
CTrade trade;

//============================== INPUTS ==============================
input group "01. Geral"
input ulong  InpMagic                       = 20241101;
input string InpOrderComment                = "GridMomentum";
input bool   InpAllowSymbolSuffix           = true;       // aceita XAUUSD.r e similares
input bool   InpRequireHedging              = true;
input bool   InpUseCommonFiles              = false;
input bool   InpEnableTrading               = true;
input int    InpDeviationPoints             = 30;
input int    InpTimerSeconds                = 1;

input group "02. Grid bidirecional"
input double InpLotPerOrder                 = 0.01;
input int    InpFavorOrders                 = 3;
input int    InpCounterOrders               = 2;
input int    InpMaxExposureSlots            = 5;          // posições + pendentes
input int    InpMaxOpenPositions            = 5;
input double InpNeutralDistanceATR          = 1.35;
input double InpFavorDistanceNormalATR      = 0.90;
input double InpCounterDistanceNormalATR    = 1.65;
input double InpFavorDistanceStrongATR      = 0.60;
input double InpCounterDistanceStrongATR    = 2.00;
input double InpExhaustFavorDistanceATR     = 1.35;
input double InpExhaustCounterDistanceATR   = 1.50;
input double InpGridStepATR                 = 0.55;
input double InpBreakoutCounterExpansion    = 1.30;
input int    InpBreakoutExpansionSeconds    = 60;
input double InpModifyThresholdATR          = 0.10;
input int    InpModifyCooldownSeconds       = 5;
input int    InpCloseCooldownSeconds        = 2;
input int    InpPendingMaxAgeMinutes         = 0;          // 0 = nao expira automaticamente; mantem a grade armada

input group "03. Sinal e volatilidade interna"
input int    InpHistoryBars                 = 122;
input double InpStrongScore                 = 70.0;
input double InpDirectionalScore            = 55.0;
input double InpOppositeStructuralScore     = 65.0;
input double InpWeakScore                   = 45.0;
input double InpVelocityLookbackSeconds     = 3.0;
input double InpShockMoveATR                = 0.25;
input double InpShockMinTicks               = 8.0;
input double InpShockBarRangeATR            = 2.50;

input group "04. TP monetário e custos"
input double InpTPMoney                     = 1.00;       // na moeda da conta, alvo mínimo estimado
input double InpCommissionRoundTurnPerLot   = 0.00;       // informar custo total ida+volta por 1 lote
input double InpSlippageReserveMoney        = 0.10;       // reserva de slippage por operação
input double InpTPFactorHighVol              = 0.40;
input double InpTPFactorNormalVol            = 0.60;
input double InpTPFactorLowVol               = 0.80;
input bool   InpEnableTrailing               = true;       // trailing virtual ativo por padrao
input bool   InpUseBrokerSLForTrail          = false;      // stop no servidor OFF por padrao
input double InpTrailActivationTPFraction    = 0.50;
input double InpTrailRetreatTPFraction       = 0.25;
input double InpTrailRetreatVolFraction      = 0.35;

input group "05. Risk Guard"
input bool   InpUseRiskGuard                 = false;      // OFF conforme configuracao solicitada
input double InpMaxBasketFloatingLossPct     = 0.0;        // 0 = desativado
input double InpMaxDailyLossPct               = 0.0;        // 0 = desativado
input double InpMaxEquityDrawdownPct          = 0.0;        // 0 = desativado
input bool   InpLossKillSwitchManualReset     = false;      // travas de perda OFF
input double InpDailyProfitTargetMoney        = 10.0;       // meta diaria ativa; moeda da conta
input bool   InpCloseBasketAtDailyTarget      = false;
input double InpMaxSpreadPoints               = 0.0;       // 0 = sem limite absoluto
input double InpMaxSpreadToVolatility         = 0.10;

input group "06. Sessão e calendário econômico"
input bool   InpUseSessionFilter              = false;      // grade 24h por padrao
input int    InpSessionStartHour              = 8;         // hora do servidor
input int    InpSessionEndHour                = 18;        // hora do servidor
input bool   InpUseEconomicCalendarFilter     = false;     // indisponibilidade do calendário bloqueia entradas
input int    InpNewsMinutesBefore             = 30;
input int    InpNewsMinutesAfter              = 30;

input group "07. Painel e telemetria"
input bool   InpShowDashboard                 = true;
input bool   InpWriteCSV                      = true;
input bool   InpVerboseLog                    = true;
input bool   InpDiagnosticTickLog             = false;     // OFF: CSV por tick gera muito volume

//============================== ENUMS ===============================
enum ENUM_GM_MARKET_STATE
  {
   GM_WARMUP=0,
   GM_NEUTRAL,
   GM_DIRECTIONAL_BUY,
   GM_DIRECTIONAL_SELL,
   GM_IMPULSE_BUY,
   GM_IMPULSE_SELL,
   GM_COUNTER_SETUP,
   GM_SHOCK_PAUSE,
   GM_RISK_LOCK
  };

//============================== STRUCTS =============================
struct DesiredPending
  {
   string tag;
   bool   is_buy;
   bool   is_favor;
   int    line;
   double price;
   double tp;
  };

//============================== GLOBALS =============================
MqlRates g_rates[];
int      g_rates_count=0;
datetime g_current_bar_time=0;
datetime g_run_start=0;

string   g_prefix="";
string   g_csv_signals="";
string   g_csv_orders="";
string   g_csv_trades="";
string   g_csv_operations="";
string   g_csv_risk="";
string   g_csv_runtime="";
string   g_run_id="";
string   g_csv_date_tag="";
string   g_ui_prefix="";

int      g_bias=0;                       // +1 buy, -1 sell, 0 neutral
int      g_last_candle_dir=0;
int      g_opposite_streak=0;
int      g_bias_age=0;
int      g_strong_dir=0;
bool     g_is_strong=false;
bool     g_counter_setup=false;
bool     g_exhaustion=false;
string   g_state_text="WARMUP";
string   g_last_decision="Inicializando";
string   g_last_block_reason="";
string   g_last_retcode="";

// Internal volatility and signal metrics
double   g_v_fast=0.0;
double   g_v_slow=0.0;
double   g_tp_cache_buy=0.0;
double   g_tp_cache_sell=0.0;
double   g_tp_cache_volume=0.0;
double   g_tp_cache_vfast=0.0;
double   g_tp_cache_spread=0.0;
double   g_tp_cache_mid=0.0;
datetime g_tp_cache_time=0;
double   g_m_micro=0.0;
double   g_vol_ratio=1.0;
double   g_body_ratio=0.0;
double   g_close_loc_buy=0.0;
double   g_close_loc_sell=0.0;
double   g_volume_ratio=1.0;
double   g_range_ratio=1.0;
double   g_score_buy=0.0;
double   g_score_sell=0.0;
double   g_velocity_delta=0.0;
bool     g_velocity_available=false;

// Recent ticks, using terminal monotonic microsecond clock
double   g_mid_buffer[512];
ulong    g_time_buffer[512];
int      g_tick_head=0;
int      g_tick_count=0;
double   g_previous_mid=0.0;
ulong    g_previous_tick_us=0;

datetime g_expansion_until=0;
datetime g_last_daily_snapshot=0;
string   g_operation_day_tag="";
int      g_operations_closed_today=0;
int      g_operations_wins_today=0;
double   g_last_operation_net=0.0;
datetime g_last_operation_time=0;
int      g_expansion_dir=0;
datetime g_last_grid_pass=0;
datetime g_last_liquidation_attempt=0;
datetime g_last_news_check=0;
bool     g_news_window=false;
bool     g_calendar_error=false;
bool     g_grid_dirty=true;
bool     g_manual_pause=false;
bool     g_risk_locked=false;
bool     g_daily_target_reached=false;
bool     g_initialized=false;
ulong    g_trailing_owner=0;

// Symbol contract properties
double   g_point=0.0;
double   g_tick_size=0.0;
int      g_digits=0;
long     g_stops_level=0;
long     g_freeze_level=0;
double   g_volume_min=0.0;
double   g_volume_max=0.0;
double   g_volume_step=0.0;

// Dashboard object names
string UI_BG="";
string UI_TITLE="";
string UI_LINES[16];
string UI_BTN_PAUSE="";
string UI_BTN_CANCEL="";
string UI_BTN_CLOSE="";
string UI_BTN_RESET="";

void LoadDailyOperationStats();
void WriteClosedOperationSummary(const ulong position_id);
bool IsPositionIdentifierOpen(const ulong ident);

//============================== UTILITIES ===========================
string BoolText(const bool v) { return(v ? "ON" : "OFF"); }
string DirectionText(const int d)
  {
   if(d>0) return("BUY");
   if(d<0) return("SELL");
   return("NEUTRAL");
  }

string GVKey(const string suffix)
  {
   return(g_prefix+"_"+suffix);
  }

string PosGVKey(const ulong ident,const string suffix)
  {
   return(g_prefix+"_P"+IntegerToString((long)ident)+"_"+suffix);
  }

string MakeTag(const bool favor,const int line,const bool is_buy)
  {
   return(InpOrderComment+"|GM|"+(favor ? "F" : "C")+"|"+IntegerToString(line)+"|"+(is_buy ? "B" : "S"));
  }

bool ParseTag(const string tag,bool &favor,int &line,bool &is_buy)
  {
   int marker=StringFind(tag,"|GM|");
   if(marker<0) return(false);
   string tail=StringSubstr(tag,marker+4);
   string parts[];
   ushort sep=StringGetCharacter("|",0);
   int n=StringSplit(tail,sep,parts);
   if(n<3) return(false);
   if(parts[0]!="F" && parts[0]!="C") return(false);
   if(parts[2]!="B" && parts[2]!="S") return(false);
   favor=(parts[0]=="F");
   line=(int)StringToInteger(parts[1]);
   is_buy=(parts[2]=="B");
   return(line>0);
  }

string PlanKeyFromParts(const bool favor,const int line,const bool is_buy,const string field)
  {
   return(GVKey("PL_"+(favor ? "F" : "C")+"_"+IntegerToString(line)+(is_buy ? "_B_" : "_S_")+field));
  }

string PlanKeyFromTag(const string tag,const string field)
  {
   bool favor,is_buy; int line=0;
   if(!ParseTag(tag,favor,line,is_buy)) return("");
   return(PlanKeyFromParts(favor,line,is_buy,field));
  }

void StorePendingPlan(const string tag,const double price,const double tp)
  {
   string kp=PlanKeyFromTag(tag,"PRICE"),kt=PlanKeyFromTag(tag,"TP"),kts=PlanKeyFromTag(tag,"TIME");
   if(kp!="") GlobalVariableSet(kp,price);
   if(kt!="") GlobalVariableSet(kt,tp);
   if(kts!="") GlobalVariableSet(kts,(double)TimeCurrent());
  }

void ClearPendingPlan(const string tag)
  {
   string kp=PlanKeyFromTag(tag,"PRICE"),kt=PlanKeyFromTag(tag,"TP"),kts=PlanKeyFromTag(tag,"TIME");
   if(kp!="") GlobalVariableDel(kp);
   if(kt!="") GlobalVariableDel(kt);
   if(kts!="") GlobalVariableDel(kts);
  }

bool IsOurMagic(const long magic) { return((ulong)magic==InpMagic); }

void DebugPrint(const string msg)
  {
   if(InpVerboseLog) Print("[GridMomentum] ",msg);
  }

double ClampValue(const double v,const double lo,const double hi)
  {
   return(MathMax(lo,MathMin(hi,v)));
  }

string CurrentTimestamp()
  {
   return(TimeToString(TimeCurrent(),TIME_DATE|TIME_SECONDS));
  }

string SafeSymbolForName()
  {
   string s=_Symbol;
   StringReplace(s,".","_");
   StringReplace(s,"#","_");
   StringReplace(s,"-","_");
   StringReplace(s," ","_");
   return(s);
  }

bool SymbolIsGold()
  {
   string s=_Symbol;
   StringToUpper(s);
   if(InpAllowSymbolSuffix)
      return(StringFind(s,"XAUUSD")>=0);
   return(s=="XAUUSD");
  }

bool TradeEnvironmentAllowed()
  {
   if(!InpEnableTrading) { g_last_block_reason="InpEnableTrading=false"; return(false); }
   if(!TerminalInfoInteger(TERMINAL_TRADE_ALLOWED)) { g_last_block_reason="Terminal sem permissao de negociacao"; return(false); }
   if(!MQLInfoInteger(MQL_TRADE_ALLOWED)) { g_last_block_reason="EA sem permissao de negociacao"; return(false); }
   if(!AccountInfoInteger(ACCOUNT_TRADE_ALLOWED)) { g_last_block_reason="Conta sem permissao de negociacao"; return(false); }
   if(!AccountInfoInteger(ACCOUNT_TRADE_EXPERT)) { g_last_block_reason="Negociacao por EA bloqueada na conta"; return(false); }
   return(true);
  }

//============================== PRICE / VOLUME ======================
double NormalizePriceUp(const double price)
  {
   if(g_tick_size<=0.0) return(NormalizeDouble(price,g_digits));
   double p=MathCeil(price/g_tick_size-1e-10)*g_tick_size;
   return(NormalizeDouble(p,g_digits));
  }

double NormalizePriceDown(const double price)
  {
   if(g_tick_size<=0.0) return(NormalizeDouble(price,g_digits));
   double p=MathFloor(price/g_tick_size+1e-10)*g_tick_size;
   return(NormalizeDouble(p,g_digits));
  }

double NormalizeVolume(const double requested)
  {
   if(g_volume_step<=0.0 || requested<=0.0) return(0.0);
   // Nunca elevar silenciosamente o lote pedido ate o minimo do broker.
   // Isso poderia multiplicar o risco sem autorizacao do usuario.
   if(requested<g_volume_min-1e-8 || requested>g_volume_max+1e-8) return(0.0);
   double v=MathFloor(requested/g_volume_step+1e-8)*g_volume_step;
   int vd=2;
   if(g_volume_step<0.01) vd=3;
   if(g_volume_step<0.001) vd=4;
   if(g_volume_step<0.0001) vd=5;
   v=NormalizeDouble(v,vd);
   if(v<g_volume_min-1e-8 || v>g_volume_max+1e-8) return(0.0);
   return(v);
  }

double CurrentSpread()
  {
   MqlTick t;
   if(!SymbolInfoTick(_Symbol,t) || t.ask<=0.0 || t.bid<=0.0) return(0.0);
   return(t.ask-t.bid);
  }

double CurrentMid()
  {
   MqlTick t;
   if(!SymbolInfoTick(_Symbol,t) || t.ask<=0.0 || t.bid<=0.0) return(0.0);
   return((t.ask+t.bid)*0.5);
  }

double MinimumEntryDistance()
  {
   double spread=CurrentSpread();
   return(MathMax(3.0*spread,MathMax((double)(g_stops_level+1)*g_point,5.0*g_tick_size)));
  }

//============================== CSV TELEMETRY =======================
int CsvFlags()
  {
   int flags=FILE_READ|FILE_WRITE|FILE_CSV|FILE_ANSI|FILE_SHARE_READ|FILE_SHARE_WRITE;
   if(InpUseCommonFiles) flags|=FILE_COMMON;
   return(flags);
  }

int OpenCsvAppend(const string name)
  {
   int h=FileOpen(name,CsvFlags(),',');
   if(h==INVALID_HANDLE)
     {
      Print("[GridMomentum] ERRO FileOpen ",name," err=",GetLastError());
      return(INVALID_HANDLE);
     }
   FileSeek(h,0,SEEK_END);
   return(h);
  }


bool UpdateCsvFileNames()
  {
   if(!InpWriteCSV) return(false);
   string tag=TimeToString(TimeCurrent(),TIME_DATE);
   StringReplace(tag,".","");
   if(tag==g_csv_date_tag) return(false);
   g_csv_date_tag=tag;
   string base="GM2_"+SafeSymbolForName()+"_"+IntegerToString((long)InpMagic)+"_"+tag;
   g_csv_signals="signals_"+base+".csv";
   g_csv_orders="orders_"+base+".csv";
   g_csv_trades="trades_"+base+".csv";
   g_csv_operations="operations_"+base+".csv";
   g_csv_risk="risk_events_"+base+".csv";
   g_csv_runtime="runtime_"+base+".csv";
   return(true);
  }

void EnsureCsvHeaders()
  {
   if(!InpWriteCSV) return;
   int h;
   h=OpenCsvAppend(g_csv_signals);
   if(h!=INVALID_HANDLE)
     {
      if(FileSize(h)==0) FileWrite(h,"timestamp","symbol","magic","run_id","bar_time","open","high","low","close","tick_volume","v_fast","v_slow","m_micro","vol_ratio","body_ratio","close_loc_buy","close_loc_sell","volume_ratio","range_ratio","velocity_delta","velocity_available","score_buy","score_sell","bias","state","exhaustion","counter_setup","decision");
      FileClose(h);
     }
   h=OpenCsvAppend(g_csv_orders);
   if(h!=INVALID_HANDLE)
     {
      if(FileSize(h)==0) FileWrite(h,"timestamp","symbol","magic","run_id","ticket","tag","action","type","volume","old_price","new_price","tp","spread","distance_price","distance_ticks","order_age_seconds","last_action_time","signal_valid_until","reason","retcode","retcode_description");
      FileClose(h);
     }
   h=OpenCsvAppend(g_csv_trades);
   if(h!=INVALID_HANDLE)
     {
      if(FileSize(h)==0) FileWrite(h,"timestamp","symbol","magic","run_id","deal","order","position_id","entry_type","deal_type","volume","price","profit_gross","commission","swap","fee","pnl_net","mfe_price","mae_price","trail_armed","trail_owner","entry_time","duration_seconds","planned_entry","actual_entry","planned_tp","actual_tp","slippage_ticks","comment");
      FileClose(h);
     }
   h=OpenCsvAppend(g_csv_operations);
   if(h!=INVALID_HANDLE)
     {
      if(FileSize(h)==0) FileWrite(h,"timestamp","symbol","magic","run_id","position_id","side","volume_opened","volume_closed","entry_time","exit_time","avg_entry","avg_exit","profit_gross","commission","swap","fee","pnl_net","duration_seconds","mfe_price","mae_price","trail_armed","close_reason","comment");
      FileClose(h);
     }
   h=OpenCsvAppend(g_csv_risk);
   if(h!=INVALID_HANDLE)
     {
      if(FileSize(h)==0) FileWrite(h,"timestamp","symbol","magic","run_id","event","equity","balance","ea_floating","ea_realized_today","drawdown_pct","positions","pending","risk_lock","manual_pause","daily_target_money","net_today","target_remaining","target_reached","operations_closed_today","wins_today","last_operation_net","detail");
      FileClose(h);
     }
   h=OpenCsvAppend(g_csv_runtime);
   if(h!=INVALID_HANDLE)
     {
      if(FileSize(h)==0) FileWrite(h,"timestamp","symbol","magic","run_id","event","detail","code","last_error");
      FileClose(h);
     }
  }

void LogRuntime(const string event,const string detail,const long code=0)
  {
   if(InpWriteCSV)
     {
      int h=OpenCsvAppend(g_csv_runtime);
      if(h!=INVALID_HANDLE)
        {
         FileWrite(h,CurrentTimestamp(),_Symbol,(long)InpMagic,g_run_id,event,detail,code,GetLastError());
         FileClose(h);
        }
     }
   DebugPrint(event+": "+detail);
  }

void LogOrderEvent(const ulong ticket,const string tag,const string action,const string type,const double volume,const double old_price,const double new_price,const double tp,const string reason,const long retcode,const string ret_desc)
  {
   if(!InpWriteCSV) return;
   int h=OpenCsvAppend(g_csv_orders);
   if(h==INVALID_HANDLE) return;
   double ref_mid=CurrentMid();
   double distance=(new_price>0.0 && ref_mid>0.0 ? MathAbs(new_price-ref_mid) : 0.0);
   double age_seconds=0.0;
   datetime setup_time=0;
   if(ticket>0 && OrderSelect(ticket))
     {
      setup_time=(datetime)OrderGetInteger(ORDER_TIME_SETUP);
      if(setup_time>0) age_seconds=(double)(TimeCurrent()-setup_time);
     }
   string action_key=GVKey("ACT_"+IntegerToString((long)ticket));
   datetime last_action=(GlobalVariableCheck(action_key) ? (datetime)GlobalVariableGet(action_key) : 0);
   datetime valid_until=(InpPendingMaxAgeMinutes>0 ? (setup_time>0 ? setup_time+InpPendingMaxAgeMinutes*60 : TimeCurrent()+InpPendingMaxAgeMinutes*60) : 0);
   FileWrite(h,CurrentTimestamp(),_Symbol,(long)InpMagic,g_run_id,ticket,tag,action,type,
             DoubleToString(volume,4),DoubleToString(old_price,g_digits),DoubleToString(new_price,g_digits),
             DoubleToString(tp,g_digits),DoubleToString(CurrentSpread(),g_digits),DoubleToString(distance,g_digits),
             DoubleToString((g_tick_size>0.0 ? distance/g_tick_size : 0.0),1),DoubleToString(age_seconds,0),
             (last_action>0 ? TimeToString(last_action,TIME_DATE|TIME_SECONDS) : ""),
             (valid_until>0 ? TimeToString(valid_until,TIME_DATE|TIME_SECONDS) : ""),reason,retcode,ret_desc);
   FileClose(h);
  }

void LogRiskEvent(const string event,const string detail)
  {
   int pc=0,oc=0;
   double floating=0.0;
   CountExposure(pc,oc);
   GetFloatingPnL(floating);
   double eq=AccountInfoDouble(ACCOUNT_EQUITY);
   double peak=eq;
   if(GlobalVariableCheck(GVKey("EQPEAK"))) peak=GlobalVariableGet(GVKey("EQPEAK"));
   double dd=(peak>0.0 ? MathMax(0.0,(peak-eq)/peak*100.0) : 0.0);
   double realized=GetRealizedPnlToday();
   if(InpWriteCSV)
     {
      int h=OpenCsvAppend(g_csv_risk);
      if(h!=INVALID_HANDLE)
        {
         double netToday=realized+floating;
         double targetRemaining=(InpDailyProfitTargetMoney>0.0 ? MathMax(0.0,InpDailyProfitTargetMoney-netToday) : 0.0);
         FileWrite(h,CurrentTimestamp(),_Symbol,(long)InpMagic,g_run_id,event,
                   DoubleToString(eq,2),DoubleToString(AccountInfoDouble(ACCOUNT_BALANCE),2),
                   DoubleToString(floating,2),DoubleToString(realized,2),DoubleToString(dd,2),
                   pc,oc,BoolText(g_risk_locked),BoolText(g_manual_pause),
                   DoubleToString(InpDailyProfitTargetMoney,2),DoubleToString(netToday,2),DoubleToString(targetRemaining,2),
                   BoolText(g_daily_target_reached),g_operations_closed_today,g_operations_wins_today,
                   DoubleToString(g_last_operation_net,2),detail);
         FileClose(h);
        }
     }
  }

void LogSignal()
  {
   if(!InpWriteCSV || g_rates_count<2) return;
   int h=OpenCsvAppend(g_csv_signals);
   if(h==INVALID_HANDLE) return;
   FileWrite(h,CurrentTimestamp(),_Symbol,(long)InpMagic,g_run_id,
             TimeToString(g_rates[1].time,TIME_DATE|TIME_MINUTES),
             DoubleToString(g_rates[1].open,g_digits),DoubleToString(g_rates[1].high,g_digits),
             DoubleToString(g_rates[1].low,g_digits),DoubleToString(g_rates[1].close,g_digits),
             (long)g_rates[1].tick_volume,DoubleToString(g_v_fast,g_digits),DoubleToString(g_v_slow,g_digits),
             DoubleToString(g_m_micro,g_digits),DoubleToString(g_vol_ratio,3),DoubleToString(g_body_ratio,3),
             DoubleToString(g_close_loc_buy,3),DoubleToString(g_close_loc_sell,3),DoubleToString(g_volume_ratio,3),
             DoubleToString(g_range_ratio,3),DoubleToString(g_velocity_delta,g_digits),BoolText(g_velocity_available),
             DoubleToString(g_score_buy,1),DoubleToString(g_score_sell,1),DirectionText(g_bias),g_state_text,
             BoolText(g_exhaustion),BoolText(g_counter_setup),g_last_decision);
   FileClose(h);
  }

void CleanupPositionState(const ulong position_id)
  {
   string suffixes[14]={"BEST","MAE","MFE","DTP","V","ARM","TRL","TIME","TPTRY","PPRICE","PTP","ETIME","EPRICE","TPREAL"};
   for(int i=0;i<ArraySize(suffixes);i++) GlobalVariableDel(PosGVKey(position_id,suffixes[i]));
   if(g_trailing_owner==position_id)
     {
      g_trailing_owner=0;
      GlobalVariableSet(GVKey("TRAIL_OWNER"),0.0);
     }
  }

void CaptureEntryPlanFromFill(const ulong deal,const ulong order,const ulong position_id,const double actual_price,const string deal_comment)
  {
   string tag=deal_comment;
   if(order>0 && HistoryOrderSelect(order))
     {
      string order_comment=HistoryOrderGetString(order,ORDER_COMMENT);
      bool favor,is_buy; int line=0;
      if(ParseTag(order_comment,favor,line,is_buy)) tag=order_comment;
     }
   double planned_entry=actual_price,planned_tp=0.0;
   string pk=PlanKeyFromTag(tag,"PRICE"),tk=PlanKeyFromTag(tag,"TP");
   if(pk!="" && GlobalVariableCheck(pk)) planned_entry=GlobalVariableGet(pk);
   if(tk!="" && GlobalVariableCheck(tk)) planned_tp=GlobalVariableGet(tk);
   datetime entry_time=(datetime)HistoryDealGetInteger(deal,DEAL_TIME);
   GlobalVariableSet(PosGVKey(position_id,"PPRICE"),planned_entry);
   GlobalVariableSet(PosGVKey(position_id,"PTP"),planned_tp);
   GlobalVariableSet(PosGVKey(position_id,"ETIME"),(double)entry_time);
   GlobalVariableSet(PosGVKey(position_id,"EPRICE"),actual_price);
   double actual_tp=0.0;
   for(int i=PositionsTotal()-1;i>=0;i--)
     {
      ulong ticket=PositionGetTicket(i);
      if(ticket==0) continue;
      if((ulong)PositionGetInteger(POSITION_IDENTIFIER)!=position_id) continue;
      if(PositionGetString(POSITION_SYMBOL)!=_Symbol || !IsOurMagic(PositionGetInteger(POSITION_MAGIC))) continue;
      actual_tp=PositionGetDouble(POSITION_TP);
      break;
     }
   GlobalVariableSet(PosGVKey(position_id,"TPREAL"),actual_tp);
   ClearPendingPlan(tag);
  }

void LogTradeDeal(const ulong deal,const ulong order,const ulong position_id,const long entry_type,const long deal_type,const double volume,const double price,const double gross,const double commission,const double swap,const double fee,const string comment)
  {
   if(!InpWriteCSV) return;
   double mfe=0.0,mae=0.0,armed=0.0;
   string k;
   k=PosGVKey(position_id,"MFE"); if(GlobalVariableCheck(k)) mfe=GlobalVariableGet(k);
   k=PosGVKey(position_id,"MAE"); if(GlobalVariableCheck(k)) mae=GlobalVariableGet(k);
   k=PosGVKey(position_id,"ARM"); if(GlobalVariableCheck(k)) armed=GlobalVariableGet(k);
   double planned_entry=price,actual_entry=price,planned_tp=0.0,actual_tp=0.0;
   datetime entry_time=0;
   k=PosGVKey(position_id,"PPRICE"); if(GlobalVariableCheck(k)) planned_entry=GlobalVariableGet(k);
   k=PosGVKey(position_id,"EPRICE"); if(GlobalVariableCheck(k)) actual_entry=GlobalVariableGet(k);
   k=PosGVKey(position_id,"PTP"); if(GlobalVariableCheck(k)) planned_tp=GlobalVariableGet(k);
   k=PosGVKey(position_id,"TPREAL"); if(GlobalVariableCheck(k)) actual_tp=GlobalVariableGet(k);
   k=PosGVKey(position_id,"ETIME"); if(GlobalVariableCheck(k)) entry_time=(datetime)GlobalVariableGet(k);
   datetime deal_time=(datetime)HistoryDealGetInteger(deal,DEAL_TIME);
   long duration=(entry_time>0 && deal_time>=entry_time ? (long)(deal_time-entry_time) : 0);
   double slippage_ticks=(g_tick_size>0.0 ? MathAbs(actual_entry-planned_entry)/g_tick_size : 0.0);
   int h=OpenCsvAppend(g_csv_trades);
   if(h==INVALID_HANDLE) return;
   FileWrite(h,CurrentTimestamp(),_Symbol,(long)InpMagic,g_run_id,deal,order,position_id,entry_type,deal_type,
             DoubleToString(volume,4),DoubleToString(price,g_digits),DoubleToString(gross,2),
             DoubleToString(commission,2),DoubleToString(swap,2),DoubleToString(fee,2),
             DoubleToString(gross+commission+swap+fee,2),DoubleToString(mfe,g_digits),DoubleToString(mae,g_digits),
             BoolText(armed>0.5),BoolText(g_trailing_owner==position_id),
             (entry_time>0 ? TimeToString(entry_time,TIME_DATE|TIME_SECONDS) : ""),duration,
             DoubleToString(planned_entry,g_digits),DoubleToString(actual_entry,g_digits),DoubleToString(planned_tp,g_digits),
             DoubleToString(actual_tp,g_digits),DoubleToString(slippage_ticks,1),comment);
   FileClose(h);
  }

void WriteClosedOperationSummary(const ulong position_id)
  {
   if(position_id==0) return;
   if(UpdateCsvFileNames()) EnsureCsvHeaders();
   string loggedKey=GVKey("OPLOG_"+IntegerToString((long)position_id));
   if(GlobalVariableCheck(loggedKey)) return;
   if(!HistorySelectByPosition(position_id))
     { LogRuntime("OP_SUMMARY_HISTORY_FAILED","position_id="+IntegerToString((long)position_id),GetLastError()); return; }

   double openedVol=0.0,closedVol=0.0,entryValue=0.0,exitValue=0.0;
   double gross=0.0,commission=0.0,swap=0.0,fee=0.0;
   datetime entryTime=0,exitTime=0;
   string side="UNKNOWN",closeReason="UNKNOWN",comment="";
   int n=HistoryDealsTotal();
   for(int i=0;i<n;i++)
     {
      ulong deal=HistoryDealGetTicket(i); if(deal==0) continue;
      if(HistoryDealGetString(deal,DEAL_SYMBOL)!=_Symbol || (ulong)HistoryDealGetInteger(deal,DEAL_MAGIC)!=InpMagic) continue;
      double vol=HistoryDealGetDouble(deal,DEAL_VOLUME);
      double price=HistoryDealGetDouble(deal,DEAL_PRICE);
      long en=HistoryDealGetInteger(deal,DEAL_ENTRY);
      long dt=HistoryDealGetInteger(deal,DEAL_TYPE);
      gross+=HistoryDealGetDouble(deal,DEAL_PROFIT);
      commission+=HistoryDealGetDouble(deal,DEAL_COMMISSION);
      swap+=HistoryDealGetDouble(deal,DEAL_SWAP);
      fee+=HistoryDealGetDouble(deal,DEAL_FEE);
      datetime tm=(datetime)HistoryDealGetInteger(deal,DEAL_TIME);
      if(en==DEAL_ENTRY_IN)
        {
         openedVol+=vol; entryValue+=price*vol;
         if(entryTime==0 || tm<entryTime) entryTime=tm;
         if(side=="UNKNOWN") side=(dt==DEAL_TYPE_BUY ? "BUY" : (dt==DEAL_TYPE_SELL ? "SELL" : "OTHER"));
        }
      if(en==DEAL_ENTRY_OUT || en==DEAL_ENTRY_OUT_BY || en==DEAL_ENTRY_INOUT)
        {
         closedVol+=vol; exitValue+=price*vol;
         if(tm>=exitTime)
           { exitTime=tm; closeReason=EnumToString((ENUM_DEAL_REASON)HistoryDealGetInteger(deal,DEAL_REASON)); comment=HistoryDealGetString(deal,DEAL_COMMENT); }
        }
     }
   if(exitTime==0) return;
   double net=gross+commission+swap+fee;
   double avgEntry=(openedVol>0.0 ? entryValue/openedVol : 0.0);
   double avgExit=(closedVol>0.0 ? exitValue/closedVol : 0.0);
   long duration=(entryTime>0 && exitTime>=entryTime ? (long)(exitTime-entryTime) : 0);
   double mfe=0.0,mae=0.0,arm=0.0;
   string k=PosGVKey(position_id,"MFE"); if(GlobalVariableCheck(k)) mfe=GlobalVariableGet(k);
   k=PosGVKey(position_id,"MAE"); if(GlobalVariableCheck(k)) mae=GlobalVariableGet(k);
   k=PosGVKey(position_id,"ARM"); if(GlobalVariableCheck(k)) arm=GlobalVariableGet(k);

   if(InpWriteCSV)
     {
      int h=OpenCsvAppend(g_csv_operations);
      if(h==INVALID_HANDLE) { LogRuntime("OP_SUMMARY_CSV_FAILED","position_id="+IntegerToString((long)position_id),GetLastError()); return; }
      FileWrite(h,CurrentTimestamp(),_Symbol,(long)InpMagic,g_run_id,position_id,side,
                DoubleToString(openedVol,4),DoubleToString(closedVol,4),
                (entryTime>0 ? TimeToString(entryTime,TIME_DATE|TIME_SECONDS) : ""),
                TimeToString(exitTime,TIME_DATE|TIME_SECONDS),DoubleToString(avgEntry,g_digits),DoubleToString(avgExit,g_digits),
                DoubleToString(gross,2),DoubleToString(commission,2),DoubleToString(swap,2),DoubleToString(fee,2),DoubleToString(net,2),
                duration,DoubleToString(mfe,g_digits),DoubleToString(mae,g_digits),BoolText(arm>0.5),closeReason,comment);
      FileClose(h);
     }

   LoadDailyOperationStats();
   if(exitTime>=ServerDayStart())
     {
      g_operations_closed_today++; if(net>0.0) g_operations_wins_today++;
      if(exitTime>=g_last_operation_time) { g_last_operation_time=exitTime; g_last_operation_net=net; }
      GlobalVariableSet(DailyOpKey("OPCOUNT",g_operation_day_tag),(double)g_operations_closed_today);
      GlobalVariableSet(DailyOpKey("OPWINS",g_operation_day_tag),(double)g_operations_wins_today);
      GlobalVariableSet(DailyOpKey("OPLASTNET",g_operation_day_tag),g_last_operation_net);
      GlobalVariableSet(DailyOpKey("OPLASTTIME",g_operation_day_tag),(double)g_last_operation_time);
     }
   GlobalVariableSet(loggedKey,1.0);
   LogRuntime("OPERATION_CLOSED","position_id="+IntegerToString((long)position_id)+" net="+DoubleToString(net,2)+" duration_s="+IntegerToString((int)duration));
  }

//============================== MEDIANS / TICK BUFFER ===============
double MedianValues(double &values[])
  {
   int n=ArraySize(values);
   if(n<=0) return(0.0);
   double tmp[];
   ArrayResize(tmp,n);
   ArrayCopy(tmp,values,0,0,n);
   ArraySort(tmp);
   if((n%2)==1) return(tmp[n/2]);
   return((tmp[n/2-1]+tmp[n/2])*0.5);
  }

double TrueRangeAt(const int i)
  {
   if(i<1 || i+1>=g_rates_count) return(0.0);
   double r1=g_rates[i].high-g_rates[i].low;
   double r2=MathAbs(g_rates[i].high-g_rates[i+1].close);
   double r3=MathAbs(g_rates[i].low-g_rates[i+1].close);
   return(MathMax(MathMax(r1,r2),MathMax(r3,g_tick_size)));
  }

bool RefreshRates()
  {
   ArraySetAsSeries(g_rates,true);
   int requested_bars=(InpHistoryBars>122 ? InpHistoryBars : 122);
   g_rates_count=CopyRates(_Symbol,PERIOD_M1,0,requested_bars,g_rates);
   if(g_rates_count<122)
     {
      g_state_text="WARMUP";
      g_last_block_reason="Historico M1 insuficiente: necessario >=122 velas";
      return(false);
     }
   ArraySetAsSeries(g_rates,true);
   return(true);
  }

void UpdateTickBuffer()
  {
   MqlTick tick;
   if(!SymbolInfoTick(_Symbol,tick) || tick.bid<=0.0 || tick.ask<=0.0) return;
   double mid=(tick.bid+tick.ask)*0.5;
   ulong now=GetMicrosecondCount();
   g_mid_buffer[g_tick_head]=mid;
   g_time_buffer[g_tick_head]=now;
   g_tick_head=(g_tick_head+1)%512;
   if(g_tick_count<512) g_tick_count++;
   g_previous_mid=mid;
   g_previous_tick_us=now;

   g_velocity_available=false;
   g_velocity_delta=0.0;
   if(g_tick_count<3) return;
   ulong target_age=(ulong)(MathMax(1.0,InpVelocityLookbackSeconds)*1000000.0);
   ulong best_diff=1000000000000000000;
   int best_index=-1;
   for(int i=0;i<g_tick_count;i++)
     {
      int idx=(g_tick_head-1-i+512)%512;
      ulong stamp=g_time_buffer[idx];
      if(stamp==0 || now<stamp) continue;
      ulong age=now-stamp;
      if(age<(ulong)(target_age*0.80) || age>(ulong)(target_age*2.0)) continue;
      ulong diff=(age>target_age ? age-target_age : target_age-age);
      if(diff<best_diff) { best_diff=diff; best_index=idx; }
     }
   if(best_index>=0)
     {
      g_velocity_delta=mid-g_mid_buffer[best_index];
      g_velocity_available=true;
     }
  }

//============================== SIGNAL ENGINE =======================
double CalculateStrength(const int direction,const bool velocity_ok,const double velocity_delta)
  {
   if(g_rates_count<22 || g_v_fast<=0.0) return(0.0);
   double range=MathMax(g_rates[1].high-g_rates[1].low,g_tick_size);
   double body=MathAbs(g_rates[1].close-g_rates[1].open)/range;
   bool aligned=(direction>0 ? g_rates[1].close>g_rates[1].open : g_rates[1].close<g_rates[1].open);
   double body_score=(aligned ? ClampValue((body-0.25)/0.50,0.0,1.0) : 0.0);
   double loc=(direction>0 ? (g_rates[1].close-g_rates[1].low)/range : (g_rates[1].high-g_rates[1].close)/range);
   double close_score=ClampValue((loc-0.50)/0.45,0.0,1.0);
   double vol_score=ClampValue((g_volume_ratio-0.80)/0.70,0.0,1.0);
   double range_score=ClampValue((g_range_ratio-0.80)/1.00,0.0,1.0);
   if(velocity_ok)
     {
      double aligned_delta=(double)direction*velocity_delta;
      double velocity_score=ClampValue(aligned_delta/MathMax(0.20*g_v_fast,g_tick_size),0.0,1.0);
      return(100.0*(0.30*body_score+0.25*close_score+0.15*vol_score+0.15*range_score+0.15*velocity_score));
     }
   // redistribui o peso de velocidade proporcionalmente se ainda nao ha amostra valida
   return(100.0*(0.30*body_score+0.25*close_score+0.15*vol_score+0.15*range_score)/0.85);
  }

bool CalculateScales()
  {
   if(g_rates_count<122) return(false);
   double fast[],slow[],micro[],vols[];
   ArrayResize(fast,20);
   ArrayResize(slow,100);
   ArrayResize(micro,8);
   ArrayResize(vols,20);
   for(int i=1;i<=20;i++) fast[i-1]=TrueRangeAt(i);
   for(int i=21;i<=120;i++) slow[i-21]=TrueRangeAt(i);
   for(int i=1;i<=8;i++) micro[i-1]=MathMax(g_rates[i].high-g_rates[i].low,g_tick_size);
   for(int i=2;i<=21;i++) vols[i-2]=(double)g_rates[i].tick_volume;
   g_v_fast=MathMax(MedianValues(fast),4.0*g_tick_size);
   g_v_slow=MathMax(MedianValues(slow),g_tick_size);
   g_m_micro=MathMax(MedianValues(micro),2.0*g_tick_size);
   g_vol_ratio=g_v_fast/MathMax(g_v_slow,g_tick_size);
   double median_volume=MedianValues(vols);
   g_volume_ratio=(double)g_rates[1].tick_volume/MathMax(median_volume,1.0);
   double br=MathMax(g_rates[1].high-g_rates[1].low,g_tick_size);
   g_body_ratio=MathAbs(g_rates[1].close-g_rates[1].open)/br;
   g_close_loc_buy=(g_rates[1].close-g_rates[1].low)/br;
   g_close_loc_sell=(g_rates[1].high-g_rates[1].close)/br;
   g_range_ratio=TrueRangeAt(1)/MathMax(g_v_fast,g_tick_size);
   g_score_buy=CalculateStrength(1,g_velocity_available,g_velocity_delta);
   g_score_sell=CalculateStrength(-1,g_velocity_available,g_velocity_delta);
   return(true);
  }

bool IsStructuralBreak(const int direction)
  {
   if(g_rates_count<4) return(false);
   if(direction>0) return(g_rates[1].close>MathMax(g_rates[2].high,g_rates[3].high));
   return(g_rates[1].close<MathMin(g_rates[2].low,g_rates[3].low));
  }

bool IsContinuous(const int direction)
  {
   if(g_rates_count<3) return(false);
   if(direction>0)
      return(g_rates[1].close>g_rates[1].open && g_rates[2].close>g_rates[2].open && g_rates[1].close>=g_rates[2].close);
   return(g_rates[1].close<g_rates[1].open && g_rates[2].close<g_rates[2].open && g_rates[1].close<=g_rates[2].close);
  }

bool DetectCounterSetup()
  {
   if(g_rates_count<3 || g_strong_dir==0) return(false);
   // g_strong_dir descreve o impulso armazenado da vela imediatamente anterior
   double range=MathMax(g_rates[1].high-g_rates[1].low,g_tick_size);
   double upper=g_rates[1].high-MathMax(g_rates[1].open,g_rates[1].close);
   double lower=MathMin(g_rates[1].open,g_rates[1].close)-g_rates[1].low;
   if(g_strong_dir>0)
     {
      bool reversalCandle=(g_rates[1].close<g_rates[1].open);
      bool rejection=(upper/range>=0.30 && g_rates[1].close<(g_rates[2].high+g_rates[2].low)*0.5);
      bool velocityOk=(!g_velocity_available || g_velocity_delta<=0.0);
      return(reversalCandle && rejection && velocityOk);
     }
   bool reversalCandle=(g_rates[1].close>g_rates[1].open);
   bool rejection=(lower/range>=0.30 && g_rates[1].close>(g_rates[2].high+g_rates[2].low)*0.5);
   bool velocityOk=(!g_velocity_available || g_velocity_delta>=0.0);
   return(reversalCandle && rejection && velocityOk);
  }

void RecalculateSignal(const bool force=false)
  {
   if(!RefreshRates())
     {
      g_state_text="WARMUP";
      return;
     }
   if(!force && g_rates[0].time==g_current_bar_time) return;
   g_current_bar_time=g_rates[0].time;
   int priorStrongDir=g_strong_dir;
   double priorImpulseHigh=0.0,priorImpulseLow=0.0,priorImpulseMid=0.0;
   string k;
   k=GVKey("IMP_H"); if(GlobalVariableCheck(k)) priorImpulseHigh=GlobalVariableGet(k);
   k=GVKey("IMP_L"); if(GlobalVariableCheck(k)) priorImpulseLow=GlobalVariableGet(k);
   k=GVKey("IMP_M"); if(GlobalVariableCheck(k)) priorImpulseMid=GlobalVariableGet(k);

   if(!CalculateScales()) { g_state_text="WARMUP"; return; }

   // Exaustao potencial da vela fechada.
   double range=MathMax(g_rates[1].high-g_rates[1].low,g_tick_size);
   double upper=g_rates[1].high-MathMax(g_rates[1].open,g_rates[1].close);
   double lower=MathMin(g_rates[1].open,g_rates[1].close)-g_rates[1].low;
   bool contraWick=(g_rates[1].close>=g_rates[1].open ? lower/range>=0.30 : upper/range>=0.30);
   g_exhaustion=(g_range_ratio>=1.80 && contraWick && g_body_ratio<=0.65);

   // Setup contrario so considera a vela posterior a um impulso registado.
   g_counter_setup=false;
   if(priorStrongDir!=0 && priorImpulseMid>0.0)
     {
      if(priorStrongDir>0)
         g_counter_setup=(g_rates[1].close<g_rates[1].open && upper/range>=0.30 &&
                          g_rates[1].close<priorImpulseMid && (!g_velocity_available || g_velocity_delta<=0.0));
      else
         g_counter_setup=(g_rates[1].close>g_rates[1].open && lower/range>=0.30 &&
                          g_rates[1].close>priorImpulseMid && (!g_velocity_available || g_velocity_delta>=0.0));
     }

   bool candleBuy=(g_rates[1].close>g_rates[1].open);
   bool candleSell=(g_rates[1].close<g_rates[1].open);
   bool strongBuy=(g_score_buy>=InpStrongScore && candleBuy && g_close_loc_buy>=0.70);
   bool strongSell=(g_score_sell>=InpStrongScore && candleSell && g_close_loc_sell>=0.70);
   bool breakBuy=IsStructuralBreak(1);
   bool breakSell=IsStructuralBreak(-1);
   bool validBuy=(g_score_buy>=InpDirectionalScore && (breakBuy || IsContinuous(1)));
   bool validSell=(g_score_sell>=InpDirectionalScore && (breakSell || IsContinuous(-1)));

   if(strongBuy)
     {
      g_bias=1; g_opposite_streak=0; g_bias_age=0;
      g_state_text="IMPULSE_BUY"; g_is_strong=true; g_strong_dir=1;
      GlobalVariableSet(GVKey("IMP_H"),g_rates[1].high);
      GlobalVariableSet(GVKey("IMP_L"),g_rates[1].low);
      GlobalVariableSet(GVKey("IMP_M"),(g_rates[1].high+g_rates[1].low)*0.5);
      GlobalVariableSet(GVKey("IMP_T"),(double)g_rates[1].time);
      g_last_decision="Impulso comprador forte";
     }
   else if(strongSell)
     {
      g_bias=-1; g_opposite_streak=0; g_bias_age=0;
      g_state_text="IMPULSE_SELL"; g_is_strong=true; g_strong_dir=-1;
      GlobalVariableSet(GVKey("IMP_H"),g_rates[1].high);
      GlobalVariableSet(GVKey("IMP_L"),g_rates[1].low);
      GlobalVariableSet(GVKey("IMP_M"),(g_rates[1].high+g_rates[1].low)*0.5);
      GlobalVariableSet(GVKey("IMP_T"),(double)g_rates[1].time);
      g_last_decision="Impulso vendedor forte";
     }
   else
     {
      g_is_strong=false;
      g_strong_dir=0;
      int candidate=0;
      bool structural=false;
      double candidateScore=0.0;
      if(validBuy && (!validSell || g_score_buy>=g_score_sell)) { candidate=1; structural=breakBuy; candidateScore=g_score_buy; }
      else if(validSell) { candidate=-1; structural=breakSell; candidateScore=g_score_sell; }

      if(candidate!=0)
        {
         if(g_bias==0 || candidate==g_bias)
           {
            g_bias=candidate; g_opposite_streak=0; g_bias_age=0;
           }
         else
           {
            g_opposite_streak++;
            if((structural && candidateScore>=InpOppositeStructuralScore) || g_opposite_streak>=2)
              {
               g_bias=candidate; g_opposite_streak=0; g_bias_age=0;
              }
           }
        }
      else
        {
         g_opposite_streak=0;
         g_bias_age++;
         if(MathMax(g_score_buy,g_score_sell)<InpWeakScore && g_bias_age>3) g_bias=0;
        }

      if(g_counter_setup)
        {
         g_state_text="COUNTER_SETUP";
         g_last_decision="Setup contrario confirmado: rejeicao e fechamento estrutural";
        }
      else if(g_exhaustion)
        {
         g_state_text="NEUTRAL";
         g_last_decision="Exaustao potencial: distancias conservadoras";
        }
      else if(g_bias>0) { g_state_text="DIRECTIONAL_BUY"; g_last_decision="Vies comprador confirmado"; }
      else if(g_bias<0) { g_state_text="DIRECTIONAL_SELL"; g_last_decision="Vies vendedor confirmado"; }
      else { g_state_text="NEUTRAL"; g_last_decision="Sem viés confirmado; grid neutro"; }
     }

   g_last_candle_dir=(candleBuy ? 1 : (candleSell ? -1 : g_last_candle_dir));
   if(g_state_text=="WARMUP") g_state_text="NEUTRAL";
   LogSignal();
   g_grid_dirty=true;
  }

//============================== TRADE INVENTORY =====================
void CountExposure(int &positions,int &pending)
  {
   positions=0; pending=0;
   for(int i=PositionsTotal()-1;i>=0;i--)
     {
      ulong ticket=PositionGetTicket(i);
      if(ticket==0) continue;
      if(PositionGetString(POSITION_SYMBOL)!=_Symbol) continue;
      if(!IsOurMagic(PositionGetInteger(POSITION_MAGIC))) continue;
      positions++;
     }
   for(int j=OrdersTotal()-1;j>=0;j--)
     {
      ulong ticket=OrderGetTicket(j);
      if(ticket==0) continue;
      if(OrderGetString(ORDER_SYMBOL)!=_Symbol) continue;
      if(!IsOurMagic(OrderGetInteger(ORDER_MAGIC))) continue;
      ENUM_ORDER_TYPE type=(ENUM_ORDER_TYPE)OrderGetInteger(ORDER_TYPE);
      if(type==ORDER_TYPE_BUY_STOP || type==ORDER_TYPE_SELL_STOP || type==ORDER_TYPE_BUY_STOP_LIMIT || type==ORDER_TYPE_SELL_STOP_LIMIT)
         pending++;
     }
  }

void GetFloatingPnL(double &pnl)
  {
   pnl=0.0;
   for(int i=PositionsTotal()-1;i>=0;i--)
     {
      ulong ticket=PositionGetTicket(i);
      if(ticket==0) continue;
      if(PositionGetString(POSITION_SYMBOL)!=_Symbol || !IsOurMagic(PositionGetInteger(POSITION_MAGIC))) continue;
      pnl+=PositionGetDouble(POSITION_PROFIT)+PositionGetDouble(POSITION_SWAP);
     }
  }

datetime ServerDayStart()
  {
   string d=TimeToString(TimeCurrent(),TIME_DATE);
   return(StringToTime(d));
  }

double GetRealizedPnlToday()
  {
   datetime from=ServerDayStart();
   datetime to=TimeCurrent();
   if(!HistorySelect(from,to)) return(0.0);
   double total=0.0;
   int n=HistoryDealsTotal();
   for(int i=0;i<n;i++)
     {
      ulong deal=HistoryDealGetTicket(i);
      if(deal==0) continue;
      if(HistoryDealGetString(deal,DEAL_SYMBOL)!=_Symbol) continue;
      if((ulong)HistoryDealGetInteger(deal,DEAL_MAGIC)!=InpMagic) continue;
      total+=HistoryDealGetDouble(deal,DEAL_PROFIT)+HistoryDealGetDouble(deal,DEAL_COMMISSION)+
             HistoryDealGetDouble(deal,DEAL_SWAP)+HistoryDealGetDouble(deal,DEAL_FEE);
     }
   return(total);
  }

double GetNetPnlToday()
  {
   double floating=0.0;
   GetFloatingPnL(floating);
   return(GetRealizedPnlToday()+floating);
  }

string CompactDate(const datetime when)
  {
   string d=TimeToString(when,TIME_DATE);
   StringReplace(d,".","");
   return(d);
  }

string DailyOpKey(const string field,const string day)
  {
   return(GVKey(field+"_"+day));
  }

void LoadDailyOperationStats()
  {
   string day=CompactDate(TimeCurrent());
   if(day==g_operation_day_tag) return;
   g_operation_day_tag=day;
   string kc=DailyOpKey("OPCOUNT",day), kw=DailyOpKey("OPWINS",day);
   string kl=DailyOpKey("OPLASTNET",day), kt=DailyOpKey("OPLASTTIME",day);
   bool initialized=(GlobalVariableCheck(kc) && GlobalVariableCheck(kw));
   if(initialized)
     {
      g_operations_closed_today=(int)GlobalVariableGet(kc);
      g_operations_wins_today=(int)GlobalVariableGet(kw);
      g_last_operation_net=(GlobalVariableCheck(kl) ? GlobalVariableGet(kl) : 0.0);
      g_last_operation_time=(GlobalVariableCheck(kt) ? (datetime)GlobalVariableGet(kt) : 0);
      return;
     }
   g_operations_closed_today=0; g_operations_wins_today=0;
   g_last_operation_net=0.0; g_last_operation_time=0;
   datetime from=ServerDayStart(),to=TimeCurrent();
   if(!HistorySelect(from,to)) return;
   ulong ids[]; double nets[]; datetime exits[]; bool exit_seen[];
   int total=HistoryDealsTotal();
   for(int i=0;i<total;i++)
     {
      ulong deal=HistoryDealGetTicket(i); if(deal==0) continue;
      if(HistoryDealGetString(deal,DEAL_SYMBOL)!=_Symbol || (ulong)HistoryDealGetInteger(deal,DEAL_MAGIC)!=InpMagic) continue;
      ulong pid=(ulong)HistoryDealGetInteger(deal,DEAL_POSITION_ID); if(pid==0) continue;
      int at=-1; for(int j=0;j<ArraySize(ids);j++) if(ids[j]==pid) { at=j; break; }
      if(at<0)
        {
         at=ArraySize(ids); ArrayResize(ids,at+1); ArrayResize(nets,at+1); ArrayResize(exits,at+1); ArrayResize(exit_seen,at+1);
         ids[at]=pid; nets[at]=0.0; exits[at]=0; exit_seen[at]=false;
        }
      nets[at]+=HistoryDealGetDouble(deal,DEAL_PROFIT)+HistoryDealGetDouble(deal,DEAL_COMMISSION)+HistoryDealGetDouble(deal,DEAL_SWAP)+HistoryDealGetDouble(deal,DEAL_FEE);
      long en=HistoryDealGetInteger(deal,DEAL_ENTRY);
      if(en==DEAL_ENTRY_OUT || en==DEAL_ENTRY_OUT_BY || en==DEAL_ENTRY_INOUT)
        {
         datetime dt=(datetime)HistoryDealGetInteger(deal,DEAL_TIME);
         if(dt>=exits[at]) exits[at]=dt; exit_seen[at]=true;
        }
     }
   for(int i=0;i<ArraySize(ids);i++)
     {
      if(!exit_seen[i] || IsPositionIdentifierOpen(ids[i])) continue;
      g_operations_closed_today++; if(nets[i]>0.0) g_operations_wins_today++;
      if(exits[i]>=g_last_operation_time) { g_last_operation_time=exits[i]; g_last_operation_net=nets[i]; }
     }
   GlobalVariableSet(kc,(double)g_operations_closed_today);
   GlobalVariableSet(kw,(double)g_operations_wins_today);
   GlobalVariableSet(kl,g_last_operation_net);
   GlobalVariableSet(kt,(double)g_last_operation_time);
  }

bool HasExposureTag(const string tag)
  {
   for(int i=PositionsTotal()-1;i>=0;i--)
     {
      ulong ticket=PositionGetTicket(i);
      if(ticket==0) continue;
      if(PositionGetString(POSITION_SYMBOL)!=_Symbol || !IsOurMagic(PositionGetInteger(POSITION_MAGIC))) continue;
      if(PositionGetString(POSITION_COMMENT)==tag) return(true);
     }
   for(int j=OrdersTotal()-1;j>=0;j--)
     {
      ulong ticket=OrderGetTicket(j);
      if(ticket==0) continue;
      if(OrderGetString(ORDER_SYMBOL)!=_Symbol || !IsOurMagic(OrderGetInteger(ORDER_MAGIC))) continue;
      if(OrderGetString(ORDER_COMMENT)==tag) return(true);
     }
   return(false);
  }

int FindOrderByTag(const string tag,const bool is_buy,ulong &ticket_out)
  {
   ticket_out=0;
   for(int i=OrdersTotal()-1;i>=0;i--)
     {
      ulong ticket=OrderGetTicket(i);
      if(ticket==0) continue;
      if(OrderGetString(ORDER_SYMBOL)!=_Symbol || !IsOurMagic(OrderGetInteger(ORDER_MAGIC))) continue;
      if(OrderGetString(ORDER_COMMENT)!=tag) continue;
      ENUM_ORDER_TYPE type=(ENUM_ORDER_TYPE)OrderGetInteger(ORDER_TYPE);
      if((is_buy && type==ORDER_TYPE_BUY_STOP) || (!is_buy && type==ORDER_TYPE_SELL_STOP))
        { ticket_out=ticket; return(i); }
     }
   return(-1);
  }

//============================== TP CALCULATION ======================
bool CalculateMoneyDistance(const bool is_buy,const double volume,const double entry,const double vol_scale,const double spread,double &distance)
  {
   distance=0.0;
   if(entry<=0.0 || volume<=0.0 || InpTPMoney<0.0) return(false);
   double costs=MathMax(0.0,InpCommissionRoundTurnPerLot)*volume+MathMax(0.0,InpSlippageReserveMoney);
   double required=MathMax(0.0,InpTPMoney)+costs;
   double lo=0.0;
   double hi=MathMax(MathMax(vol_scale,10.0*g_tick_size),4.0*(spread+g_tick_size));
   bool found=false;
   for(int grow=0;grow<24;grow++)
     {
      double exit_price=(is_buy ? entry+hi : entry-hi);
      double profit=0.0;
      if(!OrderCalcProfit(is_buy ? ORDER_TYPE_BUY : ORDER_TYPE_SELL,_Symbol,volume,entry,exit_price,profit)) return(false);
      if(profit>=required) { found=true; break; }
      hi*=2.0;
      if(hi>MathMax(1000.0*vol_scale,1000.0)) break;
     }
   if(!found) return(false);
   for(int iter=0;iter<48;iter++)
     {
      double mid=(lo+hi)*0.5;
      double exit_price=(is_buy ? entry+mid : entry-mid);
      double profit=0.0;
      if(!OrderCalcProfit(is_buy ? ORDER_TYPE_BUY : ORDER_TYPE_SELL,_Symbol,volume,entry,exit_price,profit)) return(false);
      if(profit>=required) hi=mid; else lo=mid;
     }
   distance=hi;
   return(distance>0.0);
  }

double TPDistanceFor(const bool is_buy,const double volume,const double entry,const double vscale,const bool force_recalculate=false)
  {
   double dmoney=0.0;
   double spread=CurrentSpread();
   if(force_recalculate)
     {
      if(!CalculateMoneyDistance(is_buy,volume,entry,vscale,spread,dmoney)) return(0.0);
     }
   else
     {
      double mid=CurrentMid();
      bool stale=(g_tp_cache_time==0 || TimeCurrent()-g_tp_cache_time>=5 ||
                  MathAbs(volume-g_tp_cache_volume)>1e-8 ||
                  MathAbs(vscale-g_tp_cache_vfast)>MathMax(g_tick_size,0.10*MathMax(g_tp_cache_vfast,g_tick_size)) ||
                  MathAbs(spread-g_tp_cache_spread)>=2.0*g_tick_size ||
                  MathAbs(mid-g_tp_cache_mid)>=MathMax(0.50*MathMax(vscale,g_tick_size),20.0*g_tick_size));
      if(stale)
        {
         double refEntry=(mid>0.0 ? mid : entry);
         double buyDist=0.0,sellDist=0.0;
         bool buyOk=CalculateMoneyDistance(true,volume,refEntry,vscale,spread,buyDist);
         bool sellOk=CalculateMoneyDistance(false,volume,refEntry,vscale,spread,sellDist);
         g_tp_cache_buy=(buyOk ? buyDist : 0.0);
         g_tp_cache_sell=(sellOk ? sellDist : 0.0);
         g_tp_cache_volume=volume; g_tp_cache_vfast=vscale; g_tp_cache_spread=spread; g_tp_cache_mid=refEntry; g_tp_cache_time=TimeCurrent();
        }
      dmoney=(is_buy ? g_tp_cache_buy : g_tp_cache_sell);
      if(dmoney<=0.0) return(0.0);
     }
   double k=InpTPFactorNormalVol;
   if(g_vol_ratio>1.50) k=InpTPFactorHighVol;
   else if(g_vol_ratio<0.75) k=InpTPFactorLowVol;
   double dvol=k*MathMax(vscale,g_tick_size);
   double dspread=4.0*(spread+g_tick_size);
   double dbroker=(double)(g_stops_level+1)*g_point;
   return(MathMax(dmoney,MathMax(dvol,MathMax(dspread,dbroker))));
  }

double TPPriceFor(const bool is_buy,const double entry,const double distance)
  {
   return(is_buy ? NormalizePriceUp(entry+distance) : NormalizePriceDown(entry-distance));
  }

//============================== GRID MANAGER ========================
bool IsEntrySpreadOK()
  {
   double spread=CurrentSpread();
   if(spread<=0.0) { g_last_block_reason="Cotacao/spread indisponivel"; return(false); }
   if(InpMaxSpreadPoints>0.0 && spread/g_point>InpMaxSpreadPoints)
     { g_last_block_reason="Spread acima do limite absoluto"; return(false); }
   if(g_v_fast>0.0 && spread/g_v_fast>InpMaxSpreadToVolatility)
     { g_last_block_reason="Spread relativo a volatilidade acima do limite"; return(false); }
   return(true);
  }

bool IsSessionOK()
  {
   if(!InpUseSessionFilter) return(true);
   MqlDateTime dt; TimeToStruct(TimeCurrent(),dt);
   if(InpSessionStartHour==InpSessionEndHour) return(true); // janela 24h
   if(InpSessionStartHour<InpSessionEndHour)
      return(dt.hour>=InpSessionStartHour && dt.hour<InpSessionEndHour);
   return(dt.hour>=InpSessionStartHour || dt.hour<InpSessionEndHour);
  }

bool CheckEconomicCalendar()
  {
   if(!InpUseEconomicCalendarFilter) { g_news_window=false; g_calendar_error=false; return(false); }
   datetime now=TimeCurrent();
   if(g_last_news_check>0 && now-g_last_news_check<15) return(g_news_window || g_calendar_error);
   g_last_news_check=now;
   g_calendar_error=false;
   g_news_window=false;
   MqlCalendarValue values[];
   datetime from=now-InpNewsMinutesAfter*60;
   datetime to=now+InpNewsMinutesBefore*60;
   ResetLastError();
   int count=CalendarValueHistory(values,from,to,NULL,"USD");
   if(count<0)
     {
      g_calendar_error=true;
      g_last_block_reason="Calendario economico indisponivel; filtro ativado bloqueia novas entradas";
      LogRuntime("CALENDAR_ERROR","CalendarValueHistory falhou; entries fail-closed",GetLastError());
      return(true);
     }
   for(int i=0;i<count;i++)
     {
      MqlCalendarEvent ev;
      if(!CalendarEventById(values[i].event_id,ev)) continue;
      if(ev.importance!=CALENDAR_IMPORTANCE_HIGH) continue;
      if(values[i].time>=now-InpNewsMinutesAfter*60 && values[i].time<=now+InpNewsMinutesBefore*60)
        { g_news_window=true; break; }
     }
   return(g_news_window);
  }

bool IsAnyEntryBlock(string &reason)
  {
   reason="";
   if(!TradeEnvironmentAllowed()) { reason=g_last_block_reason; return(true); }
   if(g_risk_locked) { reason="RISK_LOCK"; return(true); }
   if(g_manual_pause) { reason="Pausa manual"; return(true); }
   if(g_daily_target_reached) { reason="Meta diaria atingida"; return(true); }
   if(!IsSessionOK()) { reason="Fora da sessao configurada"; return(true); }
   if(CheckEconomicCalendar()) { reason=(g_calendar_error ? "Calendario indisponivel" : "Janela de noticia USD alto impacto"); return(true); }
   if(!IsEntrySpreadOK()) { reason=g_last_block_reason; return(true); }
   if(g_v_fast<=0.0 || g_state_text=="WARMUP") { reason="WARMUP: volatilidade/historico insuficiente"; return(true); }
   return(false);
  }

void GetGridDistanceBases(double &fav_base,double &counter_base)
  {
   if(g_bias==0)
     {
      fav_base=InpNeutralDistanceATR*g_v_fast;
      counter_base=InpNeutralDistanceATR*g_v_fast;
     }
   else if(g_counter_setup)
     {
      fav_base=1.50*g_v_fast;
      counter_base=1.15*g_v_fast;
     }
   else if(g_exhaustion)
     {
      fav_base=InpExhaustFavorDistanceATR*g_v_fast;
      counter_base=InpExhaustCounterDistanceATR*g_v_fast;
     }
   else if(g_is_strong && g_strong_dir==g_bias)
     {
      fav_base=InpFavorDistanceStrongATR*g_v_fast;
      counter_base=InpCounterDistanceStrongATR*g_v_fast;
     }
   else
     {
      fav_base=InpFavorDistanceNormalATR*g_v_fast;
      counter_base=InpCounterDistanceNormalATR*g_v_fast;
     }
   // A expansão por rompimento é aplicada por nível em BuildDesiredGrid,
   // depois de somar o espaçamento de cada linha.

  }

void AddDesired(DesiredPending &arr[],const string tag,const bool is_buy,const bool is_favor,const int line,const double price,const double tp)
  {
   int n=ArraySize(arr);
   ArrayResize(arr,n+1);
   arr[n].tag=tag; arr[n].is_buy=is_buy; arr[n].is_favor=is_favor; arr[n].line=line; arr[n].price=price; arr[n].tp=tp;
  }

bool TagIsDesired(DesiredPending &desired[],const string tag)
  {
   for(int i=0;i<ArraySize(desired);i++) if(desired[i].tag==tag) return(true);
   return(false);
  }

void BuildDesiredGrid(DesiredPending &desired[])
  {
   ArrayResize(desired,0);
   int inventory_dir=g_bias;
   if(inventory_dir==0) inventory_dir=(g_last_candle_dir!=0 ? g_last_candle_dir : 1);
   bool favorIsBuy=(inventory_dir>0);
   double fav_base=0.0,counter_base=0.0;
   GetGridDistanceBases(fav_base,counter_base);
   double dmin=MinimumEntryDistance();
   double step=MathMax(InpGridStepATR*g_v_fast,dmin);
   MqlTick tick;
   if(!SymbolInfoTick(_Symbol,tick)) return;
   int fav_count=MathMax(0,InpFavorOrders);
   int counter_count=MathMax(0,InpCounterOrders);
   for(int j=1;j<=fav_count;j++)
     {
      double d=MathMax(dmin,fav_base+(j-1)*step);
      bool is_buy=favorIsBuy;
      if(TimeCurrent()<g_expansion_until && g_expansion_dir!=0 && ((is_buy && g_expansion_dir<0) || (!is_buy && g_expansion_dir>0)))
         d*=InpBreakoutCounterExpansion;
      double price=(is_buy ? NormalizePriceUp(tick.ask+d) : NormalizePriceDown(tick.bid-d));
      double vol=NormalizeVolume(InpLotPerOrder);
      double dtp=TPDistanceFor(is_buy,vol,price,g_v_fast);
      if(dtp<=0.0) { g_last_block_reason="ENTRY_SKIPPED_TP_INVALID"; continue; }
      double tp=TPPriceFor(is_buy,price,MathMax(dtp,dmin));
      AddDesired(desired,MakeTag(true,j,is_buy),is_buy,true,j,price,tp);
     }
   for(int j=1;j<=counter_count;j++)
     {
      double d=MathMax(dmin,counter_base+(j-1)*step);
      bool is_buy=!favorIsBuy;
      if(TimeCurrent()<g_expansion_until && g_expansion_dir!=0 && ((is_buy && g_expansion_dir<0) || (!is_buy && g_expansion_dir>0)))
         d*=InpBreakoutCounterExpansion;
      double price=(is_buy ? NormalizePriceUp(tick.ask+d) : NormalizePriceDown(tick.bid-d));
      double vol=NormalizeVolume(InpLotPerOrder);
      double dtp=TPDistanceFor(is_buy,vol,price,g_v_fast);
      if(dtp<=0.0) { g_last_block_reason="ENTRY_SKIPPED_TP_INVALID"; continue; }
      double tp=TPPriceFor(is_buy,price,MathMax(dtp,dmin));
      AddDesired(desired,MakeTag(false,j,is_buy),is_buy,false,j,price,tp);
     }
  }

bool CanActionTicket(const ulong ticket,const string action)
  {
   string k=GVKey(action+"_"+IntegerToString((long)ticket));
   int cooldown=(action=="CANCEL" ? MathMax(1,InpCloseCooldownSeconds) : MathMax(1,InpModifyCooldownSeconds));
   if(GlobalVariableCheck(k))
     {
      datetime last=(datetime)GlobalVariableGet(k);
      if(TimeCurrent()-last<cooldown) return(false);
     }
   return(true);
  }

void MarkActionTicket(const ulong ticket,const string action)
  {
   GlobalVariableSet(GVKey(action+"_"+IntegerToString((long)ticket)),(double)TimeCurrent());
  }

bool CancelPendingTicket(const ulong ticket,const string reason)
  {
   if(!CanActionTicket(ticket,"CANCEL")) return(false);
   string tag=""; string type="";
   double vol=0,price=0,tp=0;
   if(OrderSelect(ticket))
     {
      tag=OrderGetString(ORDER_COMMENT);
      ENUM_ORDER_TYPE t=(ENUM_ORDER_TYPE)OrderGetInteger(ORDER_TYPE);
      type=EnumToString(t);
      vol=OrderGetDouble(ORDER_VOLUME_CURRENT);
      price=OrderGetDouble(ORDER_PRICE_OPEN);
      tp=OrderGetDouble(ORDER_TP);
     }
   ResetLastError();
   bool ok=trade.OrderDelete(ticket);
   long rc=trade.ResultRetcode();
   string desc=trade.ResultRetcodeDescription();
   LogOrderEvent(ticket,tag,"CANCEL",type,vol,price,0,tp,reason,rc,desc);
   if(ok && (rc==TRADE_RETCODE_DONE || rc==TRADE_RETCODE_PLACED))
     {
      MarkActionTicket(ticket,"CANCEL");
      ClearPendingPlan(tag);
      g_grid_dirty=true;
      return(true);
     }
   g_last_retcode=desc;
   MarkActionTicket(ticket,"CANCEL");
   return(false);
  }

void CancelAllPendings(const string reason)
  {
   for(int i=OrdersTotal()-1;i>=0;i--)
     {
      ulong ticket=OrderGetTicket(i);
      if(ticket==0) continue;
      if(OrderGetString(ORDER_SYMBOL)!=_Symbol || !IsOurMagic(OrderGetInteger(ORDER_MAGIC))) continue;
      ENUM_ORDER_TYPE t=(ENUM_ORDER_TYPE)OrderGetInteger(ORDER_TYPE);
      if(t==ORDER_TYPE_BUY_STOP || t==ORDER_TYPE_SELL_STOP || t==ORDER_TYPE_BUY_STOP_LIMIT || t==ORDER_TYPE_SELL_STOP_LIMIT)
         CancelPendingTicket(ticket,reason);
     }
  }

void CloseAllPositions(const string reason)
  {
   if(TimeCurrent()-g_last_liquidation_attempt<InpCloseCooldownSeconds) return;
   g_last_liquidation_attempt=TimeCurrent();
   for(int i=PositionsTotal()-1;i>=0;i--)
     {
      ulong ticket=PositionGetTicket(i);
      if(ticket==0) continue;
      if(PositionGetString(POSITION_SYMBOL)!=_Symbol || !IsOurMagic(PositionGetInteger(POSITION_MAGIC))) continue;
      ResetLastError();
      bool ok=trade.PositionClose(ticket,(ulong)InpDeviationPoints);
      long rc=trade.ResultRetcode();
      string desc=trade.ResultRetcodeDescription();
      LogRuntime(ok ? "POSITION_CLOSE_REQUESTED" : "POSITION_CLOSE_FAILED",reason+" ticket="+IntegerToString((long)ticket)+" ret="+desc,rc);
     }
  }

bool ModifyPendingIfNeeded(const DesiredPending &d,const ulong ticket)
  {
   if(!OrderSelect(ticket)) return(false);
   double old_price=OrderGetDouble(ORDER_PRICE_OPEN);
   double old_tp=OrderGetDouble(ORDER_TP);
   double volume=OrderGetDouble(ORDER_VOLUME_CURRENT);
   ENUM_ORDER_TYPE_TIME time_type=(ENUM_ORDER_TYPE_TIME)OrderGetInteger(ORDER_TYPE_TIME);
   datetime expiration=(datetime)OrderGetInteger(ORDER_TIME_EXPIRATION);
   double threshold=MathMax(2.0*g_tick_size,InpModifyThresholdATR*g_v_fast);
   bool price_change=(MathAbs(d.price-old_price)>=threshold);
   bool tp_change=(MathAbs(d.tp-old_tp)>=g_tick_size);
   if(!price_change && !tp_change) return(false);
   if(!CanActionTicket(ticket,"ACT")) return(false);
   if(g_freeze_level>0 && MathAbs(CurrentMid()-old_price)<(double)g_freeze_level*g_point)
     {
      LogRuntime("MODIFY_BLOCKED_FREEZE","ticket="+IntegerToString((long)ticket),g_freeze_level);
      MarkActionTicket(ticket,"ACT");
      return(false);
     }
   double minDist=MinimumEntryDistance();
   MqlTick tick;
   if(!SymbolInfoTick(_Symbol,tick)) return(false);
   if(d.is_buy && d.price-tick.ask<minDist) return(false);
   if(!d.is_buy && tick.bid-d.price<minDist) return(false);
   ResetLastError();
   bool ok=trade.OrderModify(ticket,d.price,0.0,d.tp,time_type,expiration,0.0);
   long rc=trade.ResultRetcode();
   string desc=trade.ResultRetcodeDescription();
   LogOrderEvent(ticket,d.tag,"MODIFY",d.is_buy ? "BUY_STOP" : "SELL_STOP",volume,old_price,d.price,d.tp,"Grid adaptativo",rc,desc);
   MarkActionTicket(ticket,"ACT");
   if(ok && (rc==TRADE_RETCODE_DONE || rc==TRADE_RETCODE_PLACED))
     { StorePendingPlan(d.tag,d.price,d.tp); return(true); }
   g_last_retcode=desc;
   return(false);
  }

bool PlaceDesiredPending(const DesiredPending &d)
  {
   string newKey=GVKey("NEW_"+(d.is_favor ? "F_" : "C_")+IntegerToString(d.line)+(d.is_buy ? "_B" : "_S"));
   if(GlobalVariableCheck(newKey) && TimeCurrent()-(datetime)GlobalVariableGet(newKey)<MathMax(1,InpModifyCooldownSeconds)) return(false);
   double volume=NormalizeVolume(InpLotPerOrder);
   if(volume<=0.0) { g_last_block_reason="Lote invalido para propriedades do simbolo"; return(false); }
   int p=0,o=0; CountExposure(p,o);
   if(p>=InpMaxOpenPositions) { g_last_block_reason="MaxOpenPositions atingido"; return(false); }
   if(p+o>=InpMaxExposureSlots) { g_last_block_reason="MaxExposureSlots atingido"; return(false); }
   MqlTick tick;
   if(!SymbolInfoTick(_Symbol,tick)) return(false);
   double minDist=MinimumEntryDistance();
   if(d.is_buy && d.price-tick.ask<minDist) return(false);
   if(!d.is_buy && tick.bid-d.price<minDist) return(false);
   // O nivel do TP e calculado a partir do preco esperado da pendente.
   GlobalVariableSet(newKey,(double)TimeCurrent());
   ResetLastError();
   bool ok=(d.is_buy ? trade.BuyStop(volume,d.price,_Symbol,0.0,d.tp,ORDER_TIME_GTC,0,d.tag)
                     : trade.SellStop(volume,d.price,_Symbol,0.0,d.tp,ORDER_TIME_GTC,0,d.tag));
   long rc=trade.ResultRetcode();
   string desc=trade.ResultRetcodeDescription();
   ulong ord=trade.ResultOrder();
   LogOrderEvent(ord,d.tag,"CREATE",d.is_buy ? "BUY_STOP" : "SELL_STOP",volume,0.0,d.price,d.tp,"GridManager",rc,desc);
   if(ok && (rc==TRADE_RETCODE_DONE || rc==TRADE_RETCODE_PLACED))
     {
      StorePendingPlan(d.tag,d.price,d.tp);
      g_grid_dirty=true;
      return(true);
     }
   g_last_retcode=desc;
   g_last_block_reason="Falha ao enviar pendente: "+desc;
   return(false);
  }

void ManageGrid()
  {
   if(g_state_text=="WARMUP" || g_v_fast<=0.0)
     {
      g_last_block_reason="WARMUP: grade existente preservada";
      return;
     }
   string blocked="";
   if(IsAnyEntryBlock(blocked))
     {
      g_last_block_reason=blocked;
      bool cancelGrid=(g_daily_target_reached || g_manual_pause || g_risk_locked || !InpEnableTrading);
      if(InpUseEconomicCalendarFilter && (StringFind(blocked,"noticia")>=0 || StringFind(blocked,"Calendario")>=0)) cancelGrid=true;
      if(InpUseSessionFilter && StringFind(blocked,"sessao")>=0) cancelGrid=true;
      if(cancelGrid) CancelAllPendings("ENTRY_BLOCK: "+blocked);
      else g_last_decision="Novas ordens bloqueadas; pendentes existentes preservadas";
      return;
     }
   int open_count=0,pending_count=0;
   CountExposure(open_count,pending_count);
   if(open_count>=InpMaxOpenPositions)
     {
      CancelAllPendings("MAX_OPEN_POSITIONS");
      g_last_block_reason="MaxOpenPositions atingido; pendentes canceladas";
      return;
     }

   DesiredPending desired[];
   BuildDesiredGrid(desired);
   // Primeiro remover pendentes que deixaram de fazer parte do grid atual.
   for(int i=OrdersTotal()-1;i>=0;i--)
     {
      ulong ticket=OrderGetTicket(i);
      if(ticket==0) continue;
      if(OrderGetString(ORDER_SYMBOL)!=_Symbol || !IsOurMagic(OrderGetInteger(ORDER_MAGIC))) continue;
      ENUM_ORDER_TYPE type=(ENUM_ORDER_TYPE)OrderGetInteger(ORDER_TYPE);
      if(type!=ORDER_TYPE_BUY_STOP && type!=ORDER_TYPE_SELL_STOP && type!=ORDER_TYPE_BUY_STOP_LIMIT && type!=ORDER_TYPE_SELL_STOP_LIMIT) continue;
      string tag=OrderGetString(ORDER_COMMENT);
      datetime setup_time=(datetime)OrderGetInteger(ORDER_TIME_SETUP);
      if(InpPendingMaxAgeMinutes>0 && setup_time>0 && TimeCurrent()-setup_time>=InpPendingMaxAgeMinutes*60)
        {
         CancelPendingTicket(ticket,"Pendente envelhecida; minutos="+IntegerToString((int)((TimeCurrent()-setup_time)/60)));
         return; // aguarda reconciliacao antes de criar nova pendente
        }
      if(!TagIsDesired(desired,tag))
        {
         CancelPendingTicket(ticket,"Tag obsoleta ou mudanca de vies");
         return; // aguarda reconciliacao antes de criar nova pendente
        }
     }

   for(int j=0;j<ArraySize(desired);j++)
     {
      DesiredPending d=desired[j];
      if(HasExposureTag(d.tag))
        {
         ulong existing=0;
         if(FindOrderByTag(d.tag,d.is_buy,existing)>=0) ModifyPendingIfNeeded(d,existing);
         continue; // a linha ja esta ocupada por ordem ou posicao
        }
      ulong existing=0;
      if(FindOrderByTag(d.tag,d.is_buy,existing)>=0)
        {
         ModifyPendingIfNeeded(d,existing);
         continue;
        }
      int pc=0,oc=0; CountExposure(pc,oc);
      if(pc+oc>=InpMaxExposureSlots) break;
      if(pc>=InpMaxOpenPositions) break;
      PlaceDesiredPending(d);
     }
   g_last_grid_pass=TimeCurrent();
   g_grid_dirty=false;
  }

//============================== RISK GUARD ==========================
void UpdateEquityReferences()
  {
   double equity=AccountInfoDouble(ACCOUNT_EQUITY);
   string peakKey=GVKey("EQPEAK");
   if(!GlobalVariableCheck(peakKey)) GlobalVariableSet(peakKey,equity);
   double peak=GlobalVariableGet(peakKey);
   if(equity>peak) GlobalVariableSet(peakKey,equity);

   string day=TimeToString(TimeCurrent(),TIME_DATE);
   StringReplace(day,".","");
   string dayKey=GVKey("DAYEQ_"+day);
   if(!GlobalVariableCheck(dayKey)) GlobalVariableSet(dayKey,equity);

   int p=0,o=0; CountExposure(p,o);
   string basketKey=GVKey("BASKET_EQ");
   if(p+o==0) GlobalVariableSet(basketKey,equity);
   else if(!GlobalVariableCheck(basketKey) || GlobalVariableGet(basketKey)<=0.0) GlobalVariableSet(basketKey,equity);

   if(InpUseRiskGuard && GlobalVariableCheck(GVKey("RISK_LOCK")) && GlobalVariableGet(GVKey("RISK_LOCK"))>0.5) g_risk_locked=true;
   else
     {
      g_risk_locked=false;
      if(!InpUseRiskGuard) GlobalVariableDel(GVKey("RISK_LOCK"));
     }
   if(GlobalVariableCheck(GVKey("MANUAL_PAUSE"))) g_manual_pause=(GlobalVariableGet(GVKey("MANUAL_PAUSE"))>0.5);
   string targetKey=GVKey("TARGET_"+day);
   if(GlobalVariableCheck(targetKey) && GlobalVariableGet(targetKey)>0.5) g_daily_target_reached=true;
   else g_daily_target_reached=false;
   // SHOCK_UNTIL legado e ignorado: choque nao pausa nem cancela a grade.
   GlobalVariableDel(GVKey("SHOCK_UNTIL"));
   if(GlobalVariableCheck(GVKey("EXP_DIR"))) g_expansion_dir=(int)GlobalVariableGet(GVKey("EXP_DIR"));
   if(GlobalVariableCheck(GVKey("EXP_UNTIL"))) g_expansion_until=(datetime)GlobalVariableGet(GVKey("EXP_UNTIL"));
   if(GlobalVariableCheck(GVKey("TRAIL_OWNER"))) g_trailing_owner=(ulong)GlobalVariableGet(GVKey("TRAIL_OWNER"));
  }

void TriggerRiskLock(const string reason)
  {
   bool was_locked=g_risk_locked;
   g_risk_locked=true;
   GlobalVariableSet(GVKey("RISK_LOCK"),1.0);
   g_state_text="RISK_LOCK";
   g_last_block_reason=reason;
   if(!was_locked) LogRiskEvent("RISK_LOCK_TRIGGERED",reason);
   if(TimeCurrent()-g_last_liquidation_attempt>=InpCloseCooldownSeconds)
     {
      CancelAllPendings("RISK_LOCK: "+reason);
      CloseAllPositions("RISK_LOCK: "+reason);
     }
  }

void ApplyDailyTarget()
  {
   g_daily_target_reached=false;
   if(InpDailyProfitTargetMoney<=0.0) return;
   string day=TimeToString(TimeCurrent(),TIME_DATE);
   StringReplace(day,".","");
   string targetKey=GVKey("TARGET_"+day);
   if(GlobalVariableCheck(targetKey) && GlobalVariableGet(targetKey)>0.5)
     { g_daily_target_reached=true; return; }
   double net=GetNetPnlToday();
   if(net>=InpDailyProfitTargetMoney)
     {
      GlobalVariableSet(targetKey,1.0);
      g_daily_target_reached=true;
      CancelAllPendings("DAILY_PROFIT_TARGET");
      if(InpCloseBasketAtDailyTarget) CloseAllPositions("DAILY_PROFIT_TARGET");
      LogRiskEvent("DAILY_TARGET_REACHED","Net PnL today="+DoubleToString(net,2));
     }
  }

void RunRiskGuard()
  {
   UpdateEquityReferences();
   ApplyDailyTarget();
   // Quando Risk Guard esta OFF, ignora e limpa qualquer trava persistida de uma execucao anterior.
   if(!InpUseRiskGuard)
     {
      g_risk_locked=false;
      GlobalVariableDel(GVKey("RISK_LOCK"));
      return;
     }
   if(g_risk_locked)
     {
      if(TimeCurrent()-g_last_liquidation_attempt>=InpCloseCooldownSeconds)
        {
         CancelAllPendings("PERSISTENT_RISK_LOCK");
         CloseAllPositions("PERSISTENT_RISK_LOCK");
        }
      return;
     }
   double equity=AccountInfoDouble(ACCOUNT_EQUITY);
   double peak=GlobalVariableGet(GVKey("EQPEAK"));
   double dd=(peak>0.0 ? MathMax(0.0,(peak-equity)/peak*100.0) : 0.0);
   double floating=0.0; GetFloatingPnL(floating);
   int pc=0,oc=0; CountExposure(pc,oc);
   double basketRef=GlobalVariableGet(GVKey("BASKET_EQ"));
   double basketLossPct=(basketRef>0.0 && floating<0.0 ? -floating/basketRef*100.0 : 0.0);
   string day_key_date=TimeToString(TimeCurrent(),TIME_DATE);
   StringReplace(day_key_date,".","");
   string day_equity_key=GVKey("DAYEQ_"+day_key_date);
   double dayRef=(GlobalVariableCheck(day_equity_key) ? GlobalVariableGet(day_equity_key) : equity);
   if(dayRef<=0.0) dayRef=equity;
   double dayNet=GetRealizedPnlToday()+floating;
   double dailyLossPct=(dayNet<0.0 && dayRef>0.0 ? -dayNet/dayRef*100.0 : 0.0);

   if(InpMaxBasketFloatingLossPct>0.0 && basketLossPct>=InpMaxBasketFloatingLossPct)
     { TriggerRiskLock("Perda flutuante da cesta >= "+DoubleToString(InpMaxBasketFloatingLossPct,2)+"%"); return; }
   if(InpMaxDailyLossPct>0.0 && dailyLossPct>=InpMaxDailyLossPct)
     { TriggerRiskLock("Perda diaria >= "+DoubleToString(InpMaxDailyLossPct,2)+"%"); return; }
   if(InpMaxEquityDrawdownPct>0.0 && dd>=InpMaxEquityDrawdownPct)
     { TriggerRiskLock("Drawdown de equity >= "+DoubleToString(InpMaxEquityDrawdownPct,2)+"%"); return; }
   if(pc>=InpMaxOpenPositions) CancelAllPendings("MAX_OPEN_POSITIONS");
  }

//============================== SHOCK / BREAKOUT EXPANSION ==========
void RegisterBreakoutExpansion(const int direction,const string event,const string detail)
  {
   if(direction==0) return;
   // Nao estende o temporizador em todos os ticks do mesmo choque.
   if(TimeCurrent()<g_expansion_until && direction==g_expansion_dir) return;
   g_expansion_dir=direction;
   g_expansion_until=TimeCurrent()+MathMax(1,InpBreakoutExpansionSeconds);
   GlobalVariableSet(GVKey("EXP_DIR"),(double)g_expansion_dir);
   GlobalVariableSet(GVKey("EXP_UNTIL"),(double)g_expansion_until);
   g_grid_dirty=true;
   g_last_decision="Movimento forte: afastar ordens contra "+DirectionText(direction);
   LogRiskEvent(event,"dir="+DirectionText(direction)+"; "+detail+"; grade mantida");
  }

void DetectShock()
  {
   if(g_v_fast<=0.0 || !g_velocity_available) return;
   double threshold=MathMax(InpShockMoveATR*g_v_fast,InpShockMinTicks*g_tick_size);
   if(MathAbs(g_velocity_delta)<threshold) return;
   int direction=(g_velocity_delta>0.0 ? 1 : -1);
   RegisterBreakoutExpansion(direction,"SHOCK_EXPANSION_TICK",
                             "mid_delta="+DoubleToString(g_velocity_delta,g_digits)+" threshold="+DoubleToString(threshold,g_digits));
  }

void DetectClosedBarShock()
  {
   if(g_rates_count<2 || g_v_fast<=0.0) return;
   double tr=TrueRangeAt(1);
   if(tr<=InpShockBarRangeATR*g_v_fast) return;
   int direction=(g_rates[1].close>g_rates[1].open ? 1 : (g_rates[1].close<g_rates[1].open ? -1 : g_last_candle_dir));
   RegisterBreakoutExpansion(direction,"SHOCK_EXPANSION_BAR",
                             "TR/Vfast="+DoubleToString(tr/g_v_fast,2));
  }

//============================== POSITION STATE / TRAILING ===========
bool IsTrailLevelProfitable(const bool is_buy,const double volume,const double entry,const double level)
  {
   double profit=0.0;
   if(!OrderCalcProfit(is_buy ? ORDER_TYPE_BUY : ORDER_TYPE_SELL,_Symbol,volume,entry,level,profit)) return(false);
   double costs=MathMax(0.0,InpCommissionRoundTurnPerLot)*volume+MathMax(0.0,InpSlippageReserveMoney);
   return(profit-costs>0.0);
  }

bool EnsurePositionState(const ulong ticket,const ulong ident,const bool is_buy,const double volume,const double entry,double &tp,const double current_sl,const double current_price,
                         double &best,double &mae,double &dtp,double &ventry,bool &armed,double &trail_level,datetime &opened)
  {
   string kBest=PosGVKey(ident,"BEST"),kMae=PosGVKey(ident,"MAE"),kDtp=PosGVKey(ident,"DTP"),kV=PosGVKey(ident,"V"),kArm=PosGVKey(ident,"ARM"),kTrail=PosGVKey(ident,"TRL"),kOpen=PosGVKey(ident,"TIME");
   opened=(datetime)PositionGetInteger(POSITION_TIME);
   string kPPrice=PosGVKey(ident,"PPRICE"),kPTP=PosGVKey(ident,"PTP"),kETime=PosGVKey(ident,"ETIME"),kEPrice=PosGVKey(ident,"EPRICE"),kTPReal=PosGVKey(ident,"TPREAL");
   string live_tag=PositionGetString(POSITION_COMMENT);
   string plan_price_key=PlanKeyFromTag(live_tag,"PRICE"),plan_tp_key=PlanKeyFromTag(live_tag,"TP");
   if(!GlobalVariableCheck(kPPrice)) GlobalVariableSet(kPPrice,(plan_price_key!="" && GlobalVariableCheck(plan_price_key) ? GlobalVariableGet(plan_price_key) : entry));
   if(!GlobalVariableCheck(kPTP)) GlobalVariableSet(kPTP,(plan_tp_key!="" && GlobalVariableCheck(plan_tp_key) ? GlobalVariableGet(plan_tp_key) : tp));
   if(!GlobalVariableCheck(kETime)) GlobalVariableSet(kETime,(double)opened);
   if(!GlobalVariableCheck(kEPrice)) GlobalVariableSet(kEPrice,entry);
   if(!GlobalVariableCheck(kTPReal)) GlobalVariableSet(kTPReal,tp);
   if(!GlobalVariableCheck(kBest)) GlobalVariableSet(kBest,current_price);
   if(!GlobalVariableCheck(kMae)) GlobalVariableSet(kMae,0.0);
   if(!GlobalVariableCheck(kV)) GlobalVariableSet(kV,MathMax(g_v_fast,g_tick_size));
   if(!GlobalVariableCheck(kDtp))
     {
      double d=0.0;
      if(tp>0.0) d=MathAbs(tp-entry);
      // Recalcula no preco real da posicao, incluindo a reserva configurada de custos.
      double recalculated=TPDistanceFor(is_buy,volume,entry,MathMax(g_v_fast,g_tick_size),true);
      if(recalculated>0.0) d=recalculated;
      if(d<=0.0) d=MathMax(4.0*(CurrentSpread()+g_tick_size),MathMax(g_v_fast,g_tick_size));
      GlobalVariableSet(kDtp,d);
     }
   if(!GlobalVariableCheck(kArm)) GlobalVariableSet(kArm,0.0);
   if(!GlobalVariableCheck(kTrail)) GlobalVariableSet(kTrail,0.0);
   if(!GlobalVariableCheck(kOpen)) GlobalVariableSet(kOpen,(double)opened);
   best=GlobalVariableGet(kBest); mae=GlobalVariableGet(kMae); dtp=GlobalVariableGet(kDtp); ventry=GlobalVariableGet(kV);
   armed=(GlobalVariableGet(kArm)>0.5); trail_level=GlobalVariableGet(kTrail);
   if(best<=0.0) best=current_price;
   if(dtp<=0.0) return(false);
   // Corrige TP uma vez a partir da execucao real, e depois preserva o alvo salvo.
   double desiredTP=TPPriceFor(is_buy,entry,dtp);
   double pointTol=MathMax(g_tick_size,0.5*g_point);
   string tpTryKey=PosGVKey(ident,"TPTRY");
   bool tpRetryAllowed=(!GlobalVariableCheck(tpTryKey) || TimeCurrent()-(datetime)GlobalVariableGet(tpTryKey)>=MathMax(5,InpModifyCooldownSeconds));
   if((tp<=0.0 || MathAbs(tp-desiredTP)>pointTol) && tpRetryAllowed)
     {
      GlobalVariableSet(tpTryKey,(double)TimeCurrent());
      ResetLastError();
      bool ok=trade.PositionModify(ticket,current_sl,desiredTP);
      long rc=trade.ResultRetcode();
      if(ok && (rc==TRADE_RETCODE_DONE || rc==TRADE_RETCODE_PLACED))
        {
         tp=desiredTP;
         GlobalVariableSet(kTPReal,desiredTP);
         LogRuntime("POSITION_TP_RECONCILED","ticket="+IntegerToString((long)ticket)+" tp="+DoubleToString(desiredTP,g_digits),rc);
        }
      else
         LogRuntime("POSITION_TP_RECONCILE_FAILED","ticket="+IntegerToString((long)ticket)+" "+trade.ResultRetcodeDescription(),rc);
     }
   return(true);
  }

void SyncBrokerStop(const ulong ticket,const bool is_buy,const double level,const double tp,const double current_sl)
  {
   if(!InpUseBrokerSLForTrail || level<=0.0) return;
   double improvement=(current_sl<=0.0 ? DBL_MAX : (is_buy ? level-current_sl : current_sl-level));
   if(improvement<MathMax(2.0*g_tick_size,0.05*g_v_fast)) return;
   if(!CanActionTicket(ticket,"SL")) return;
   MqlTick tick; if(!SymbolInfoTick(_Symbol,tick)) return;
   double minD=(double)(g_stops_level+1)*g_point;
   if(is_buy && tick.bid-level<minD) { LogRuntime("BROKER_SL_BLOCKED_STOPS_LEVEL","ticket="+IntegerToString((long)ticket)); MarkActionTicket(ticket,"SL"); return; }
   if(!is_buy && level-tick.ask<minD) { LogRuntime("BROKER_SL_BLOCKED_STOPS_LEVEL","ticket="+IntegerToString((long)ticket)); MarkActionTicket(ticket,"SL"); return; }
   double normalized=(is_buy ? NormalizePriceDown(level) : NormalizePriceUp(level));
   bool ok=trade.PositionModify(ticket,normalized,tp);
   long rc=trade.ResultRetcode();
   LogRuntime(ok ? "BROKER_SL_SYNC" : "BROKER_SL_SYNC_FAILED","ticket="+IntegerToString((long)ticket)+" level="+DoubleToString(normalized,g_digits)+" "+trade.ResultRetcodeDescription(),rc);
   MarkActionTicket(ticket,"SL");
  }

void ManagePositionsAndTrailing()
  {
   MqlTick tick;
   if(!SymbolInfoTick(_Symbol,tick)) return;
   ulong ids[]; ulong tickets[]; bool buys[]; double entries[]; double tps[]; double vols[]; double bests[]; double maes[]; double dtps[]; double ventries[]; bool arms[]; double trails[]; datetime opens[]; double sls[];
   int n=0;
   for(int i=PositionsTotal()-1;i>=0;i--)
     {
      ulong ticket=PositionGetTicket(i);
      if(ticket==0) continue;
      if(PositionGetString(POSITION_SYMBOL)!=_Symbol || !IsOurMagic(PositionGetInteger(POSITION_MAGIC))) continue;
      ulong ident=(ulong)PositionGetInteger(POSITION_IDENTIFIER);
      bool is_buy=(PositionGetInteger(POSITION_TYPE)==POSITION_TYPE_BUY);
      double entry=PositionGetDouble(POSITION_PRICE_OPEN);
      double tp=PositionGetDouble(POSITION_TP);
      double current_sl=PositionGetDouble(POSITION_SL);
      double vol=PositionGetDouble(POSITION_VOLUME);
      double current=(is_buy ? tick.bid : tick.ask);
      double best,mae,dtp,ventry,trail; bool armed; datetime opened;
      if(!EnsurePositionState(ticket,ident,is_buy,vol,entry,tp,current_sl,current,best,mae,dtp,ventry,armed,trail,opened)) continue;
      if(is_buy) best=MathMax(best,current); else best=MathMin(best,current);
      double favourable=(is_buy ? best-entry : entry-best);
      double adverse=(is_buy ? entry-current : current-entry);
      mae=MathMax(mae,MathMax(0.0,adverse));
      if(InpEnableTrailing && !armed && favourable>=InpTrailActivationTPFraction*dtp)
        {
         armed=true;
         double retreat=MathMax(CurrentSpread()+g_tick_size,MathMin(InpTrailRetreatTPFraction*dtp,InpTrailRetreatVolFraction*ventry));
         trail=(is_buy ? best-retreat : best+retreat);
         trail=(is_buy ? NormalizePriceDown(trail) : NormalizePriceUp(trail));
         if(IsTrailLevelProfitable(is_buy,vol,entry,trail))
           {
            GlobalVariableSet(PosGVKey(ident,"ARM"),1.0);
            GlobalVariableSet(PosGVKey(ident,"TRL"),trail);
            LogRuntime("TRAIL_ARMED","position="+IntegerToString((long)ident)+" line="+PositionGetString(POSITION_COMMENT)+" level="+DoubleToString(trail,g_digits));
           }
         else
           {
            armed=false;
            trail=0.0;
            LogRuntime("TRAIL_ARM_REJECTED_UNPROTECTED","position="+IntegerToString((long)ident));
           }
        }
      GlobalVariableSet(PosGVKey(ident,"BEST"),best);
      GlobalVariableSet(PosGVKey(ident,"MAE"),mae);
      string mfeKey=PosGVKey(ident,"MFE");
      if(!GlobalVariableCheck(mfeKey) || favourable>GlobalVariableGet(mfeKey))
         GlobalVariableSet(mfeKey,MathMax(0.0,favourable));

      int at=ArraySize(ids); ArrayResize(ids,at+1); ArrayResize(tickets,at+1); ArrayResize(buys,at+1); ArrayResize(entries,at+1); ArrayResize(tps,at+1); ArrayResize(vols,at+1); ArrayResize(bests,at+1); ArrayResize(maes,at+1); ArrayResize(dtps,at+1); ArrayResize(ventries,at+1); ArrayResize(arms,at+1); ArrayResize(trails,at+1); ArrayResize(opens,at+1); ArrayResize(sls,at+1);
      ids[at]=ident; tickets[at]=ticket; buys[at]=is_buy; entries[at]=entry; tps[at]=tp; vols[at]=vol; bests[at]=best; maes[at]=mae; dtps[at]=dtp; ventries[at]=ventry; arms[at]=armed; trails[at]=trail; opens[at]=opened; sls[at]=PositionGetDouble(POSITION_SL);
      n++;
     }

   // TP/telemetria continuam ativos mesmo se o trailing for desligado nos inputs.
   if(!InpEnableTrailing) { g_trailing_owner=0; GlobalVariableSet(GVKey("TRAIL_OWNER"),0.0); return; }

   // Trailing owner = posicao armada mais recente que protege P&L positivo apos custos.
   int currentOwnerIndex=-1,candidate=-1;
   for(int i=0;i<n;i++) if(ids[i]==g_trailing_owner) currentOwnerIndex=i;
   for(int i=0;i<n;i++)
     {
      if(!arms[i] || trails[i]<=0.0) continue;
      if(!IsTrailLevelProfitable(buys[i],vols[i],entries[i],trails[i])) continue;
      if(candidate<0 || opens[i]>opens[candidate] || (opens[i]==opens[candidate] && ids[i]>ids[candidate])) candidate=i;
     }
   if(currentOwnerIndex<0)
     {
      g_trailing_owner=(candidate>=0 ? ids[candidate] : 0);
     }
   else if(candidate>=0 && candidate!=currentOwnerIndex)
     {
      bool newer=(opens[candidate]>opens[currentOwnerIndex] || (opens[candidate]==opens[currentOwnerIndex] && ids[candidate]>ids[currentOwnerIndex]));
      bool oldProtected=IsTrailLevelProfitable(buys[currentOwnerIndex],vols[currentOwnerIndex],entries[currentOwnerIndex],trails[currentOwnerIndex]);
      if(newer && oldProtected) g_trailing_owner=ids[candidate];
     }
   GlobalVariableSet(GVKey("TRAIL_OWNER"),(double)g_trailing_owner);

   // Atualizacao dinamica so para o owner; os owners anteriores mantem nivel congelado.
   for(int i=0;i<n;i++)
     {
      if(!arms[i] || trails[i]<=0.0) continue;
      bool isOwner=(ids[i]==g_trailing_owner);
      double best=bests[i],trail=trails[i];
      double retreat=MathMax(CurrentSpread()+g_tick_size,MathMin(InpTrailRetreatTPFraction*dtps[i],InpTrailRetreatVolFraction*ventries[i]));
      if(isOwner)
        {
         double candidateLevel=(buys[i] ? best-retreat : best+retreat);
         candidateLevel=(buys[i] ? NormalizePriceDown(candidateLevel) : NormalizePriceUp(candidateLevel));
         if(buys[i]) trail=MathMax(trail,candidateLevel); else trail=MathMin(trail,candidateLevel);
         GlobalVariableSet(PosGVKey(ids[i],"TRL"),trail);
        }
      SyncBrokerStop(tickets[i],buys[i],trail,tps[i],sls[i]);
      bool hit=(buys[i] ? tick.bid<=trail : tick.ask>=trail);
      if(hit && CanActionTicket(tickets[i],"CLOSE"))
        {
         ResetLastError();
         bool ok=trade.PositionClose(tickets[i],(ulong)InpDeviationPoints);
         long rc=trade.ResultRetcode();
         LogRuntime(ok ? "TRAIL_CLOSE_REQUESTED" : "TRAIL_CLOSE_FAILED","position="+IntegerToString((long)ids[i])+" level="+DoubleToString(trail,g_digits)+" "+trade.ResultRetcodeDescription(),rc);
         MarkActionTicket(tickets[i],"CLOSE");
         if(ok) g_grid_dirty=true;
        }
     }
  }

//============================== DASHBOARD ===========================
void CreateLabel(const string name,const int x,const int y,const int size,const color clr,const string text)
  {
   if(ObjectFind(0,name)<0) ObjectCreate(0,name,OBJ_LABEL,0,0,0);
   ObjectSetInteger(0,name,OBJPROP_CORNER,CORNER_LEFT_UPPER);
   ObjectSetInteger(0,name,OBJPROP_XDISTANCE,x);
   ObjectSetInteger(0,name,OBJPROP_YDISTANCE,y);
   ObjectSetInteger(0,name,OBJPROP_FONTSIZE,size);
   ObjectSetInteger(0,name,OBJPROP_COLOR,clr);
   ObjectSetString(0,name,OBJPROP_FONT,"Consolas");
   ObjectSetString(0,name,OBJPROP_TEXT,text);
   ObjectSetInteger(0,name,OBJPROP_SELECTABLE,false);
   ObjectSetInteger(0,name,OBJPROP_HIDDEN,true);
  }

void CreateButton(const string name,const string text,const int x,const int y,const int width,const int height,const color bg)
  {
   if(ObjectFind(0,name)<0) ObjectCreate(0,name,OBJ_BUTTON,0,0,0);
   ObjectSetInteger(0,name,OBJPROP_CORNER,CORNER_LEFT_UPPER);
   ObjectSetInteger(0,name,OBJPROP_XDISTANCE,x); ObjectSetInteger(0,name,OBJPROP_YDISTANCE,y);
   ObjectSetInteger(0,name,OBJPROP_XSIZE,width); ObjectSetInteger(0,name,OBJPROP_YSIZE,height);
   ObjectSetInteger(0,name,OBJPROP_BGCOLOR,bg); ObjectSetInteger(0,name,OBJPROP_COLOR,clrWhite);
   ObjectSetInteger(0,name,OBJPROP_BORDER_COLOR,clrDimGray); ObjectSetInteger(0,name,OBJPROP_FONTSIZE,8);
   ObjectSetString(0,name,OBJPROP_FONT,"Consolas"); ObjectSetString(0,name,OBJPROP_TEXT,text);
   ObjectSetInteger(0,name,OBJPROP_HIDDEN,true);
  }

void CreateDashboard()
  {
   if(!InpShowDashboard) return;
   UI_BG=g_ui_prefix+"_BG"; UI_TITLE=g_ui_prefix+"_TITLE";
   if(ObjectFind(0,UI_BG)<0) ObjectCreate(0,UI_BG,OBJ_RECTANGLE_LABEL,0,0,0);
   ObjectSetInteger(0,UI_BG,OBJPROP_CORNER,CORNER_LEFT_UPPER);
   ObjectSetInteger(0,UI_BG,OBJPROP_XDISTANCE,10); ObjectSetInteger(0,UI_BG,OBJPROP_YDISTANCE,18);
   ObjectSetInteger(0,UI_BG,OBJPROP_XSIZE,600); ObjectSetInteger(0,UI_BG,OBJPROP_YSIZE,390);
   ObjectSetInteger(0,UI_BG,OBJPROP_BGCOLOR,C'12,20,31'); ObjectSetInteger(0,UI_BG,OBJPROP_COLOR,C'40,70,92');
   ObjectSetInteger(0,UI_BG,OBJPROP_BORDER_TYPE,BORDER_FLAT); ObjectSetInteger(0,UI_BG,OBJPROP_BACK,false);
   ObjectSetInteger(0,UI_BG,OBJPROP_SELECTABLE,false); ObjectSetInteger(0,UI_BG,OBJPROP_HIDDEN,true);
   CreateLabel(UI_TITLE,22,24,11,C'88,205,220',"GRID MOMENTUM  |  XAUUSD M1");
   for(int i=0;i<16;i++)
     {
      UI_LINES[i]=g_ui_prefix+"_L"+IntegerToString(i);
      CreateLabel(UI_LINES[i],22,48+i*17,9,clrGainsboro,"");
     }
   UI_BTN_PAUSE=g_ui_prefix+"_PAUSE"; UI_BTN_CANCEL=g_ui_prefix+"_CANCEL"; UI_BTN_CLOSE=g_ui_prefix+"_CLOSE"; UI_BTN_RESET=g_ui_prefix+"_RESET";
   CreateButton(UI_BTN_PAUSE,"PAUSAR ENTRADAS",22,350,105,25,C'35,75,105');
   CreateButton(UI_BTN_CANCEL,"CANCELAR PEND.",132,350,105,25,C'92,73,36');
   CreateButton(UI_BTN_CLOSE,"FECHAR EA",242,350,88,25,C'125,43,48');
   CreateButton(UI_BTN_RESET,"RESET TRAVA",335,350,100,25,C'45,95,70');
   ChartRedraw();
  }

void UpdateDashboard()
  {
   if(!InpShowDashboard) return;
   if(ObjectFind(0,UI_BG)<0) CreateDashboard();
   int p=0,o=0; CountExposure(p,o);
   double floating=0.0; GetFloatingPnL(floating);
   LoadDailyOperationStats();
   double realized=GetRealizedPnlToday();
   double netToday=realized+floating;
   double targetRemaining=(InpDailyProfitTargetMoney>0.0 ? MathMax(0.0,InpDailyProfitTargetMoney-netToday) : 0.0);
   double targetPct=(InpDailyProfitTargetMoney>0.0 ? ClampValue(100.0*netToday/InpDailyProfitTargetMoney,0.0,999.0) : 0.0);
   double spread=CurrentSpread();
   double peak=AccountInfoDouble(ACCOUNT_EQUITY);
   if(GlobalVariableCheck(GVKey("EQPEAK"))) peak=GlobalVariableGet(GVKey("EQPEAK"));
   double eq=AccountInfoDouble(ACCOUNT_EQUITY);
   double dd=(peak>0.0 ? MathMax(0.0,(peak-eq)/peak*100.0) : 0.0);
   string vol=(g_vol_ratio>1.50 ? "ALTA" : (g_vol_ratio<0.75 ? "BAIXA" : "NORMAL"));
   string owner=(g_trailing_owner>0 ? IntegerToString((long)g_trailing_owner) : "nenhum");
   string mode=(!InpEnableTrailing ? "OFF" : (InpUseBrokerSLForTrail ? "trailing+SL servidor" : "trailing virtual"));
   double winRate=(g_operations_closed_today>0 ? 100.0*g_operations_wins_today/g_operations_closed_today : 0.0);
   string lines[16];
   lines[0]="Estado: "+g_state_text+" | vies: "+DirectionText(g_bias)+" | score B/S: "+DoubleToString(g_score_buy,0)+"/"+DoubleToString(g_score_sell,0);
   lines[1]="Volatilidade: "+vol+" | Vfast: "+DoubleToString(g_v_fast,g_digits)+" | Vslow: "+DoubleToString(g_v_slow,g_digits);
   lines[2]="Spread: "+DoubleToString(spread/g_point,1)+" pts | spread/Vfast: "+DoubleToString((g_v_fast>0.0 ? spread/g_v_fast : 0.0),3);
   lines[3]="Pendentes: "+IntegerToString(o)+" | posicoes: "+IntegerToString(p)+" | slots: "+IntegerToString(p+o)+"/"+IntegerToString(InpMaxExposureSlots);
   lines[4]="P&L flutuante: "+DoubleToString(floating,2)+" | realizado hoje: "+DoubleToString(realized,2)+" "+AccountInfoString(ACCOUNT_CURRENCY);
   lines[5]="Meta diaria: "+DoubleToString(netToday,2)+" / "+DoubleToString(InpDailyProfitTargetMoney,2)+" | falta: "+DoubleToString(targetRemaining,2)+" | "+DoubleToString(targetPct,0)+"%"+(g_daily_target_reached ? " ATINGIDA" : "");
   lines[6]="Ultima operacao: "+DoubleToString(g_last_operation_net,2)+" | fechadas: "+IntegerToString(g_operations_closed_today)+" | acerto: "+DoubleToString(winRate,1)+"%";
   lines[7]="TP por operacao: "+DoubleToString(InpTPMoney,2)+" | comissao RT/lote: "+DoubleToString(InpCommissionRoundTurnPerLot,2);
   lines[8]="Trailing: "+BoolText(InpEnableTrailing)+" | owner: "+owner+" | modo: "+mode+" | SL servidor: "+BoolText(InpUseBrokerSLForTrail);
   lines[9]="Risk Guard: "+BoolText(InpUseRiskGuard)+" | LOCK: "+BoolText(g_risk_locked)+" | pausa manual: "+BoolText(g_manual_pause);
   lines[10]="Expansao contra ate: "+(g_expansion_until>TimeCurrent() ? TimeToString(g_expansion_until,TIME_SECONDS)+" dir="+DirectionText(g_expansion_dir) : "inativa");
   lines[11]="DD equity atual: "+DoubleToString(dd,2)+"% | protecao de perda: "+BoolText(InpUseRiskGuard);
   lines[12]="Sessao: "+BoolText(IsSessionOK())+" | noticia: "+(g_calendar_error ? "ERRO" : BoolText(g_news_window));
   lines[13]="Ultima decisao: "+g_last_decision;
   lines[14]="Bloqueio: "+(g_last_block_reason=="" ? "nenhum" : g_last_block_reason);
   lines[15]="Ultimo retcode: "+(g_last_retcode=="" ? "nenhum" : g_last_retcode);
   for(int i=0;i<16;i++) ObjectSetString(0,UI_LINES[i],OBJPROP_TEXT,lines[i]);
   ObjectSetString(0,UI_BTN_PAUSE,OBJPROP_TEXT,g_manual_pause ? "RETOMAR ENTRADAS" : "PAUSAR ENTRADAS");
   ChartRedraw();
  }

void DeleteDashboard()
  {
   if(UI_BG!="") ObjectDelete(0,UI_BG);
   if(UI_TITLE!="") ObjectDelete(0,UI_TITLE);
   for(int i=0;i<16;i++) if(UI_LINES[i]!="") ObjectDelete(0,UI_LINES[i]);
   if(UI_BTN_PAUSE!="") ObjectDelete(0,UI_BTN_PAUSE);
   if(UI_BTN_CANCEL!="") ObjectDelete(0,UI_BTN_CANCEL);
   if(UI_BTN_CLOSE!="") ObjectDelete(0,UI_BTN_CLOSE);
   if(UI_BTN_RESET!="") ObjectDelete(0,UI_BTN_RESET);
  }

//============================== EVENT HANDLERS ======================
bool ValidateInputs()
  {
   if(StringLen(InpOrderComment)>16) { Print("[GridMomentum] InpOrderComment deve ter no maximo 16 caracteres para preservar o identificador de linha."); return(false); }
   if(InpLotPerOrder<=0.0 || InpFavorOrders<0 || InpCounterOrders<0 || InpMaxExposureSlots<1 || InpMaxOpenPositions<1)
     { Print("[GridMomentum] Parametros de lote/ordens/exposicao invalidos."); return(false); }
   if(InpTPMoney<0.0 || InpCommissionRoundTurnPerLot<0.0 || InpSlippageReserveMoney<0.0)
     { Print("[GridMomentum] Parametros de TP/custos nao podem ser negativos."); return(false); }
   if(InpTrailActivationTPFraction<=0.0 || InpTrailRetreatTPFraction<=0.0 || InpTrailRetreatTPFraction>=0.50 || InpTrailRetreatVolFraction<=0.0)
     { Print("[GridMomentum] Parametros de trailing invalidos."); return(false); }
   if(InpBreakoutCounterExpansion<1.0 || InpGridStepATR<=0.0 || InpMaxSpreadToVolatility<=0.0)
     { Print("[GridMomentum] Multiplicadores/distance filters invalidos."); return(false); }
   if(InpSessionStartHour<0 || InpSessionStartHour>23 || InpSessionEndHour<0 || InpSessionEndHour>23)
     { Print("[GridMomentum] Horarios de sessao devem ficar entre 0 e 23."); return(false); }
   return(true);
  }

int OnInit()
  {
   if(!ValidateInputs()) return(INIT_PARAMETERS_INCORRECT);
   if(_Period!=PERIOD_M1)
     {
      Print("[GridMomentum] ERRO: anexe o EA a um grafico M1.");
      return(INIT_FAILED);
     }
   if(!SymbolIsGold())
     {
      Print("[GridMomentum] ERRO: simbolo nao parece ser XAUUSD: ",_Symbol);
      return(INIT_FAILED);
     }
   long margin_mode=AccountInfoInteger(ACCOUNT_MARGIN_MODE);
   if(InpRequireHedging && margin_mode!=ACCOUNT_MARGIN_MODE_RETAIL_HEDGING)
     {
      Print("[GridMomentum] ERRO: conta hedging obrigatoria. Modo atual=",margin_mode);
      return(INIT_FAILED);
     }
   if(!SymbolInfoDouble(_Symbol,SYMBOL_POINT,g_point) || g_point<=0.0) return(INIT_FAILED);
   SymbolInfoDouble(_Symbol,SYMBOL_TRADE_TICK_SIZE,g_tick_size);
   long digits_value=0;
   SymbolInfoInteger(_Symbol,SYMBOL_DIGITS,digits_value);
   g_digits=(int)digits_value;
   SymbolInfoInteger(_Symbol,SYMBOL_TRADE_STOPS_LEVEL,g_stops_level);
   SymbolInfoInteger(_Symbol,SYMBOL_TRADE_FREEZE_LEVEL,g_freeze_level);
   SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_MIN,g_volume_min);
   SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_MAX,g_volume_max);
   SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_STEP,g_volume_step);
   if(g_tick_size<=0.0) g_tick_size=g_point;
   if(g_volume_step<=0.0 || g_volume_min<=0.0 || g_volume_max<=0.0)
     {
      Print("[GridMomentum] ERRO: propriedades de volume invalidas.");
      return(INIT_FAILED);
     }
   if(!TradeEnvironmentAllowed()) DebugPrint("Aviso inicial de permissao: "+g_last_block_reason);

   g_prefix="GM_"+IntegerToString((long)InpMagic)+"_"+SafeSymbolForName();
   UpdateCsvFileNames();
   LoadDailyOperationStats();
   g_expansion_until=0;
   GlobalVariableDel(GVKey("SHOCK_UNTIL"));
   g_run_start=TimeCurrent();
   g_run_id=TimeToString(TimeLocal(),TIME_DATE|TIME_SECONDS)+"_"+IntegerToString((long)ChartID());
   StringReplace(g_run_id,".",""); StringReplace(g_run_id,":",""); StringReplace(g_run_id," ","_");
   g_ui_prefix="GMUI_"+IntegerToString((long)ChartID());

   trade.SetExpertMagicNumber(InpMagic);
   trade.SetDeviationInPoints(InpDeviationPoints);
   trade.SetAsyncMode(false);
   trade.SetTypeFillingBySymbol(_Symbol);

   UpdateEquityReferences();
   EnsureCsvHeaders();
   if(GlobalVariableCheck(GVKey("BIAS"))) g_bias=(int)GlobalVariableGet(GVKey("BIAS"));
   RecalculateSignal(true);
   GlobalVariableSet(GVKey("BIAS"),(double)g_bias);
   if(GlobalVariableCheck(GVKey("MANUAL_PAUSE"))) g_manual_pause=(GlobalVariableGet(GVKey("MANUAL_PAUSE"))>0.5);
   else GlobalVariableSet(GVKey("MANUAL_PAUSE"),0.0);
   if(InpUseRiskGuard && GlobalVariableCheck(GVKey("RISK_LOCK")))
      g_risk_locked=(GlobalVariableGet(GVKey("RISK_LOCK"))>0.5);
   else
     {
      g_risk_locked=false;
      if(!InpUseRiskGuard) GlobalVariableDel(GVKey("RISK_LOCK"));
     }
   for(int i=0;i<512;i++) { g_mid_buffer[i]=0.0; g_time_buffer[i]=0; }
   g_tick_head=0; g_tick_count=0;
   UpdateTickBuffer();
   EventSetTimer(MathMax(1,InpTimerSeconds));
   CreateDashboard();
   g_grid_dirty=true;
   g_initialized=true;
   if(InpCommissionRoundTurnPerLot<=0.0)
      LogRuntime("COST_WARNING","Commission round-turn configurada como zero; TP money nao confirma lucro liquido sem custo real conhecido.");
   if(InpEnableTrailing && !InpUseBrokerSLForTrail)
      LogRuntime("VIRTUAL_TRAIL_WARNING","Trailing virtual ativo; depende de terminal/EA conectado.");
   LogRuntime("CONFIG","TP_money="+DoubleToString(InpTPMoney,2)+" daily_target="+DoubleToString(InpDailyProfitTargetMoney,2)+" trailing="+BoolText(InpEnableTrailing)+" broker_SL="+BoolText(InpUseBrokerSLForTrail)+" risk_guard="+BoolText(InpUseRiskGuard));
   LogRuntime("INIT","EA iniciado. ModoConta="+IntegerToString(margin_mode)+" tick_size="+DoubleToString(g_tick_size,g_digits)+" stops="+IntegerToString(g_stops_level)+" freeze="+IntegerToString(g_freeze_level));
   return(INIT_SUCCEEDED);
  }

void OnDeinit(const int reason)
  {
   EventKillTimer();
   GlobalVariableSet(GVKey("BIAS"),(double)g_bias);
   LogRuntime("DEINIT","reason="+IntegerToString(reason));
   DeleteDashboard();
  }

void OnTick()
  {
   if(UpdateCsvFileNames()) EnsureCsvHeaders();
   UpdateTickBuffer();
   if(g_rates_count>=122 && g_v_fast>0.0)
     {
      g_score_buy=CalculateStrength(1,g_velocity_available,g_velocity_delta);
      g_score_sell=CalculateStrength(-1,g_velocity_available,g_velocity_delta);
      if(g_is_strong && ((g_strong_dir>0 && g_score_buy<InpWeakScore) || (g_strong_dir<0 && g_score_sell<InpWeakScore)))
        {
         g_is_strong=false;
         if(g_bias>0) g_state_text="DIRECTIONAL_BUY";
         else if(g_bias<0) g_state_text="DIRECTIONAL_SELL";
         else g_state_text="NEUTRAL";
        }
     }
   bool newBar=false;
   datetime bar0=iTime(_Symbol,PERIOD_M1,0);
   if(bar0>0 && bar0!=g_current_bar_time) newBar=true;
   if(newBar) RecalculateSignal(false);
   if(g_rates_count<122) RefreshRates();

   DetectShock();
   if(newBar) DetectClosedBarShock();
   RunRiskGuard();
   ManagePositionsAndTrailing();

   if(g_risk_locked)
     {
      g_state_text="RISK_LOCK";
      CancelAllPendings("RISK_LOCK");
      UpdateDashboard();
      return;
     }
   if(g_state_text=="RISK_LOCK")
     {
      if(g_is_strong && g_bias>0) g_state_text="IMPULSE_BUY";
      else if(g_is_strong && g_bias<0) g_state_text="IMPULSE_SELL";
      else if(g_bias>0) g_state_text="DIRECTIONAL_BUY";
      else if(g_bias<0) g_state_text="DIRECTIONAL_SELL";
      else g_state_text="NEUTRAL";
     }

   int p=0,o=0; CountExposure(p,o);
   static int lastSlots=-1;
   if(p+o!=lastSlots) { g_grid_dirty=true; lastSlots=p+o; }
   if(newBar || g_grid_dirty || TimeCurrent()-g_last_grid_pass>=1)
      ManageGrid();
   GlobalVariableSet(GVKey("BIAS"),(double)g_bias);
   UpdateDashboard();
  }

void OnTimer()
  {
   if(UpdateCsvFileNames()) EnsureCsvHeaders();
   UpdateEquityReferences();
   LoadDailyOperationStats();
   if(InpWriteCSV && (g_last_daily_snapshot==0 || TimeCurrent()-g_last_daily_snapshot>=60))
     {
      g_last_daily_snapshot=TimeCurrent();
      LogRiskEvent("DAILY_SNAPSHOT","target_progress; net_today="+DoubleToString(GetNetPnlToday(),2));
     }
   if(InpShowDashboard) UpdateDashboard();
   if(InpDiagnosticTickLog && InpWriteCSV)
     {
      int h=OpenCsvAppend(g_csv_runtime);
      if(h!=INVALID_HANDLE)
        {
         FileWrite(h,CurrentTimestamp(),_Symbol,(long)InpMagic,g_run_id,"DIAGNOSTIC_HEARTBEAT",
                   "bid/ask="+DoubleToString(SymbolInfoDouble(_Symbol,SYMBOL_BID),g_digits)+"/"+DoubleToString(SymbolInfoDouble(_Symbol,SYMBOL_ASK),g_digits),0,0);
         FileClose(h);
        }
     }
  }

bool IsPositionIdentifierOpen(const ulong ident)
  {
   for(int i=PositionsTotal()-1;i>=0;i--)
     {
      ulong ticket=PositionGetTicket(i);
      if(ticket==0) continue;
      if(PositionGetString(POSITION_SYMBOL)!=_Symbol || !IsOurMagic(PositionGetInteger(POSITION_MAGIC))) continue;
      if((ulong)PositionGetInteger(POSITION_IDENTIFIER)==ident) return(true);
     }
   return(false);
  }

void OnTradeTransaction(const MqlTradeTransaction &trans,const MqlTradeRequest &request,const MqlTradeResult &result)
  {
   if(trans.symbol!="" && trans.symbol!=_Symbol) return;
   g_grid_dirty=true;
   if(trans.type==TRADE_TRANSACTION_DEAL_ADD && trans.deal>0)
     {
      if(!HistoryDealSelect(trans.deal)) return;
      string sym=HistoryDealGetString(trans.deal,DEAL_SYMBOL);
      long magic=HistoryDealGetInteger(trans.deal,DEAL_MAGIC);
      if(sym!=_Symbol || !IsOurMagic(magic)) return;
      ulong deal=trans.deal;
      ulong order=(ulong)HistoryDealGetInteger(deal,DEAL_ORDER);
      ulong posid=(ulong)HistoryDealGetInteger(deal,DEAL_POSITION_ID);
      long entry=(long)HistoryDealGetInteger(deal,DEAL_ENTRY);
      long dealtype=(long)HistoryDealGetInteger(deal,DEAL_TYPE);
      double vol=HistoryDealGetDouble(deal,DEAL_VOLUME);
      double price=HistoryDealGetDouble(deal,DEAL_PRICE);
      double gross=HistoryDealGetDouble(deal,DEAL_PROFIT);
      double commission=HistoryDealGetDouble(deal,DEAL_COMMISSION);
      double swap=HistoryDealGetDouble(deal,DEAL_SWAP);
      double fee=HistoryDealGetDouble(deal,DEAL_FEE);
      string comment=HistoryDealGetString(deal,DEAL_COMMENT);
      if(entry==DEAL_ENTRY_IN || entry==DEAL_ENTRY_INOUT)
         CaptureEntryPlanFromFill(deal,order,posid,price,comment);
      LogTradeDeal(deal,order,posid,entry,dealtype,vol,price,gross,commission,swap,fee,comment);
      if(entry==DEAL_ENTRY_IN || entry==DEAL_ENTRY_INOUT)
        {
         int deal_dir=(dealtype==DEAL_TYPE_BUY ? 1 : (dealtype==DEAL_TYPE_SELL ? -1 : 0));
         // A expansao so acompanha um fill alinhado ao vies confirmado; fills contrarios nao sao presumidos como rompimento.
         if(deal_dir!=0 && g_bias!=0 && deal_dir==g_bias &&
            (deal_dir>0 ? g_score_buy>=InpDirectionalScore : g_score_sell>=InpDirectionalScore))
           {
            g_expansion_dir=deal_dir;
            g_expansion_until=TimeCurrent()+InpBreakoutExpansionSeconds;
            GlobalVariableSet(GVKey("EXP_DIR"),(double)g_expansion_dir);
            GlobalVariableSet(GVKey("EXP_UNTIL"),(double)g_expansion_until);
            LogRuntime("BREAKOUT_FILL","deal="+IntegerToString((long)deal)+" dir="+DirectionText(g_expansion_dir));
           }
        }
      if(entry==DEAL_ENTRY_OUT || entry==DEAL_ENTRY_OUT_BY || entry==DEAL_ENTRY_INOUT)
        {
         g_grid_dirty=true;
         LogRuntime("POSITION_EXIT_DEAL","deal="+IntegerToString((long)deal)+" net="+DoubleToString(gross+commission+swap+fee,2));
         if(entry==DEAL_ENTRY_INOUT || !IsPositionIdentifierOpen(posid))
           {
            WriteClosedOperationSummary(posid);
            CleanupPositionState(posid);
           }
        }
     }
   else if(trans.type==TRADE_TRANSACTION_ORDER_ADD || trans.type==TRADE_TRANSACTION_ORDER_DELETE || trans.type==TRADE_TRANSACTION_ORDER_UPDATE)
     {
      g_grid_dirty=true;
     }
  }

void OnChartEvent(const int id,const long &lparam,const double &dparam,const string &sparam)
  {
   if(id!=CHARTEVENT_OBJECT_CLICK) return;
   if(sparam==UI_BTN_PAUSE)
     {
      g_manual_pause=!g_manual_pause;
      GlobalVariableSet(GVKey("MANUAL_PAUSE"),g_manual_pause ? 1.0 : 0.0);
      if(g_manual_pause) CancelAllPendings("PAUSA_MANUAL");
      LogRiskEvent(g_manual_pause ? "MANUAL_PAUSE_ON" : "MANUAL_PAUSE_OFF","Painel operacional");
     }
   else if(sparam==UI_BTN_CANCEL)
     {
      CancelAllPendings("BOTAO_CANCELAR_PENDENTES");
      LogRiskEvent("MANUAL_CANCEL_PENDINGS","Acao pelo painel");
     }
   else if(sparam==UI_BTN_CLOSE)
     {
      CancelAllPendings("BOTAO_FECHAR_EA");
      CloseAllPositions("BOTAO_FECHAR_EA");
      LogRiskEvent("MANUAL_CLOSE_EA","Acao pelo painel: fechar posicoes do EA neste simbolo/magic");
     }
   else if(sparam==UI_BTN_RESET)
     {
      if(InpLossKillSwitchManualReset)
        {
         GlobalVariableDel(GVKey("RISK_LOCK"));
         g_risk_locked=false;
         LogRiskEvent("MANUAL_RISK_RESET","Reset solicitado pelo painel; limites ativos podem travar novamente");
        }
      else
         LogRuntime("RISK_RESET_DENIED","InpLossKillSwitchManualReset=false");
     }
   ObjectSetInteger(0,sparam,OBJPROP_STATE,false);
   g_grid_dirty=true;
   UpdateDashboard();
  }
//+------------------------------------------------------------------+
