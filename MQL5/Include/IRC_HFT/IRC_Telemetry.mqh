//+------------------------------------------------------------------+
//| IRC_Telemetry.mqh - CSV de eventos, operacoes, feed e ticks brutos|
//| Pasta: MQL5/Files/IRC_HFT/<ATIVO>/  (no tester: pasta do agente)  |
//| Cabecalhos estaveis; mudanca incompativel exige novo schema.      |
//+------------------------------------------------------------------+
#ifndef IRC_TELEMETRY_MQH
#define IRC_TELEMETRY_MQH

#include "IRC_SymbolProfile.mqh"

int    g_series = IRC_SER_NONE;   // serie de sinal escolhida
int    g_feed   = FEED_WARMUP;    // saude do feed
double g_bookImb = 0.0;           // ultimo desequilibrio do livro (se assinado)

int    g_hEvt = INVALID_HANDLE, g_hTrd = INVALID_HANDLE, g_hFeed = INVALID_HANDLE, g_hRaw = INVALID_HANDLE;
ulong  g_procStartUs = 0;
string g_rejCode[48];
long   g_rejMsc[48];
int    g_rejN = 0;

string TL_SerName()
  {
   if(g_series == IRC_SER_LAST) return "LAST";
   if(g_series == IRC_SER_MID)  return "MID";
   return "NONE";
  }

string TL_FeedName()
  {
   switch(g_feed)
     {
      case FEED_OK:      return "OK";
      case FEED_STALE:   return "STALE";
      case FEED_BACKLOG: return "BACKLOG";
      case FEED_WARMUP:  return "WARMUP";
     }
   return "?";
  }

string TL_TimeMs(const long msc)
  {
   if(msc <= 0) return "";
   return TimeToString((datetime)(msc / 1000), TIME_DATE | TIME_SECONDS) + StringFormat(".%03d", (int)(msc % 1000));
  }

int TL_Open(const string name, const string header)
  {
   string path = "IRC_HFT\\" + IRC_FILEKEY + "\\" + name;
   int h = FileOpen(path, FILE_READ | FILE_WRITE | FILE_TXT | FILE_ANSI | FILE_SHARE_READ);
   if(h == INVALID_HANDLE)
     {
      PrintFormat("IRC | ERRO ao abrir %s (erro %d)", path, GetLastError());
      return INVALID_HANDLE;
     }
   FileSeek(h, 0, SEEK_END);
   if(FileTell(h) == 0) FileWriteString(h, header + "\r\n");
   return h;
  }

void TL_Init()
  {
   if(!InpCSVEnabled) return;
   string a = IRC_FILEKEY;
   g_hEvt = TL_Open("IRC_" + a + "_events.csv",
                    "schema;server_time;server_time_msc;local_process_us;asset;magic;impulse_id;state_from;state_to;event_type;reason_code;"
                    "signal_price_mode;impulse_direction;displacement_ticks;path_ticks;velocity_ticks_sec;relative_velocity;directional_efficiency;"
                    "spread_ticks;pause_ms;retracement_ticks;counter_tick_ratio;counter_velocity_ticks_sec;feed_backlog_ms;entry_allowed;book_imbalance;detail");
   g_hTrd = TL_Open("IRC_" + a + "_trades.csv",
                    "schema;trade_id;impulse_id;leg_type;asset;symbol;magic;side;volume_requested;volume_filled;entry_request_time;entry_fill_time;"
                    "entry_requested_price;entry_fill_price;exit_request_time;exit_fill_time;exit_requested_price;exit_fill_price;entry_spread_ticks;"
                    "exit_spread_ticks;entry_slippage_ticks;exit_slippage_ticks;gross_profit_ticks;gross_profit_money;commission_money;"
                    "other_costs_estimated;slippage_cost_estimated;net_profit_estimated;mfe_ticks;mae_ticks;hold_time_ms;exit_reason;"
                    "entry_retcode;exit_retcode;recovered;decision_price;decision_time;signal_price_mode");
   g_hFeed = TL_Open("IRC_" + a + "_feed.csv",
                     "schema;period_start;period_end;asset;symbol;feed_state;signal_price_mode;ticks;series_points;last_ticks;bidask_ticks;"
                     "same_ms_repeats;max_gap_ms;spread_avg_ticks;spread_max_ticks;batches;max_batch_ticks;backlog_events;max_backlog_ms;"
                     "fetch_errors;buy_flag_ticks;sell_flag_ticks;book_events;state");
   if(InpDebugRawTickLog)
      g_hRaw = TL_Open("IRC_" + a + "_rawticks.csv", "schema;tag;impulse_id;idx;time_msc;time;price;side;volume");
  }

void TL_Flush()
  {
   if(g_hEvt != INVALID_HANDLE)  FileFlush(g_hEvt);
   if(g_hTrd != INVALID_HANDLE)  FileFlush(g_hTrd);
   if(g_hFeed != INVALID_HANDLE) FileFlush(g_hFeed);
   if(g_hRaw != INVALID_HANDLE)  FileFlush(g_hRaw);
  }

void TL_Close()
  {
   TL_Flush();
   if(g_hEvt != INVALID_HANDLE)  { FileClose(g_hEvt);  g_hEvt = INVALID_HANDLE; }
   if(g_hTrd != INVALID_HANDLE)  { FileClose(g_hTrd);  g_hTrd = INVALID_HANDLE; }
   if(g_hFeed != INVALID_HANDLE) { FileClose(g_hFeed); g_hFeed = INVALID_HANDLE; }
   if(g_hRaw != INVALID_HANDLE)  { FileClose(g_hRaw);  g_hRaw = INVALID_HANDLE; }
  }

//--- linha do events.csv (g_snap traz as metricas do momento)
void TL_Event(const string type, const string reason, const int from, const int to, const bool allowed, const string detail = "")
  {
   if(g_hEvt == INVALID_HANDLE) return;
   long now = IRC_NowMsc();
   ulong us = (g_procStartUs > 0 ? GetMicrosecondCount() - g_procStartUs : 0);
   string row = IRC_SCHEMA_EVT;
   row += ";" + TL_TimeMs(now);
   row += ";" + IRC_L(now);
   row += ";" + IntegerToString((long)us);
   row += ";" + IRC_ASSET;
   row += ";" + IntegerToString((long)InpMagic);
   row += ";" + (g_ep.active || g_ep.id != "" ? g_ep.id : "");
   row += ";" + IRC_StName(from);
   row += ";" + IRC_StName(to);
   row += ";" + type;
   row += ";" + reason;
   row += ";" + TL_SerName();
   row += ";" + IntegerToString(g_ep.dir);
   row += ";" + IRC_D(g_snap.disp, 2);
   row += ";" + IRC_D(g_snap.path, 2);
   row += ";" + IRC_D(g_snap.vel, 2);
   row += ";" + IRC_D(g_snap.relVel, 2);
   row += ";" + IRC_D(g_snap.eff, 3);
   row += ";" + IRC_D(IRC_SpreadTicks(), 2);
   row += ";" + IRC_L(g_snap.pauseMs);
   row += ";" + IRC_D(g_snap.retr, 2);
   row += ";" + IRC_D(g_snap.cratio, 3);
   row += ";" + IRC_D(g_snap.cvel, 2);
   row += ";" + IRC_L(g_backlogMs);
   row += ";" + (allowed ? "1" : "0");
   row += ";" + IRC_D(g_bookImb, 3);
   row += ";" + detail;
   FileWriteString(g_hEvt, row + "\r\n");
  }

// evento sem mudanca de estado
void TL_Ev(const string type, const string reason, const bool allowed = false, const string detail = "")
  {
   TL_Event(type, reason, g_state, g_state, allowed, detail);
  }

// rejeicao/bloqueio limitado a 1 registro por segundo por motivo
void TL_Reject(const string type, const string code, const string detail = "")
  {
   g_lastBlock = code;
   if(!InpLogRejections) return;
   long now = IRC_NowMsc();
   int k = -1;
   for(int i = 0; i < g_rejN; i++) if(g_rejCode[i] == code) { k = i; break; }
   if(k < 0)
     {
      if(g_rejN < 48) { k = g_rejN; g_rejN++; g_rejCode[k] = code; g_rejMsc[k] = 0; }
      else k = 47;
     }
   if(now - g_rejMsc[k] < 1000) return;
   g_rejMsc[k] = now;
   TL_Event(type, code, g_state, g_state, false, detail);
  }

void TL_Trade(const string row)
  {
   if(g_hTrd == INVALID_HANDLE) return;
   FileWriteString(g_hTrd, row + "\r\n");
   FileFlush(g_hTrd);
  }

void TL_FeedRow(const string row)
  {
   if(g_hFeed == INVALID_HANDLE) return;
   FileWriteString(g_hFeed, row + "\r\n");
  }

#endif
