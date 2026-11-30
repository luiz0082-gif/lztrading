//+------------------------------------------------------------------+
//|                                                     Telemetry.mqh |
//|  CSVs obrigatorios: market_events, decisions, orders, deals,    |
//|  trades, health. Schemas de 09_CONFIGURACAO_TELEMETRIA_E_        |
//|  ACEITE.md §4. Flush em lote, fora do caminho critico.          |
//+------------------------------------------------------------------+
#ifndef B3OFIHFT_TELEMETRY_MQH
#define B3OFIHFT_TELEMETRY_MQH

#include "Config.mqh"

class CB3Telemetry
  {
private:
   int    m_h_events, m_h_decisions, m_h_orders, m_h_deals, m_h_trades, m_h_health;
   string m_folder;
   bool   m_enabled;

   int OpenOne(const string name, const string header_csv)
     {
      int h = FileOpen(m_folder+"\\"+name, FILE_WRITE|FILE_CSV|FILE_ANSI|FILE_COMMON, ',');
      if(h==INVALID_HANDLE)
        {
         Print("B3_OFI_HFT Telemetry: falha ao abrir ", name, " erro=", GetLastError());
         return INVALID_HANDLE;
        }
      FileWriteString(h, header_csv+"\r\n");
      return h;
     }

public:
   void Init(const string symbol, const bool enabled)
     {
      m_enabled = enabled;
      m_folder = StringFormat("B3_OFI_HFT\\%s_%s", symbol, TimeToString(TimeTradeServer(), TIME_DATE));
      StringReplace(m_folder, ".", "");
      m_h_events=INVALID_HANDLE; m_h_decisions=INVALID_HANDLE; m_h_orders=INVALID_HANDLE;
      m_h_deals=INVALID_HANDLE; m_h_trades=INVALID_HANDLE; m_h_health=INVALID_HANDLE;
      if(!m_enabled) return;

      m_h_events = OpenOne("market_events.csv",
         "timestamp,symbol,schema_version,capability,spread_ticks,ofi_z,depth_imbalance_l3,"
         "microprice_disp_ticks,aggressor_delta_z,velocity_ticks_sec,regime,data_quality");
      m_h_decisions = OpenOne("decisions.csv",
         "timestamp,symbol,signal_id,regime,long_score,short_score,feature_coverage,data_quality,"
         "spread,expected_move_ticks,estimated_cost_money,decision,block_reason,strategy_module,fibonacci_context");
      m_h_orders = OpenOne("orders.csv",
         "request_id,signal_id,request_time,symbol,side,volume,requested_price,order_type,filling,"
         "async_mode,retcode,retcode_external,broker_order_ticket,status");
      m_h_deals = OpenOne("deals.csv",
         "deal_ticket,order_ticket,position_id,entry_exit,time,symbol,side,volume,fill_price,"
         "commission,fee,swap,gross_pnl,net_pnl,slippage_estimate");
      m_h_trades = OpenOne("trades.csv",
         "trade_id,signal_id,symbol,entry_time,exit_time,side,volume,entry_price,exit_price,gross_pnl,"
         "commission,fees,swap,slippage,net_pnl,holding_ms,MAE,MFE,exit_reason,regime_entry,regime_exit,"
         "costs_estimated_vs_actual");
      m_h_health = OpenOne("health.csv",
         "timestamp,state,feed_age_ms,ticks_processed,backlog,gaps,duplicates,dom_valid,dom_levels,"
         "buffer_overflow,spread,slippage_p95,execution_errors,daily_loss_pct,kill_switch_reason");
     }

   void Deinit()
     {
      int handles[6] = {m_h_events,m_h_decisions,m_h_orders,m_h_deals,m_h_trades,m_h_health};
      for(int i=0;i<6;i++)
         if(handles[i]!=INVALID_HANDLE) { FileFlush(handles[i]); FileClose(handles[i]); }
     }

   void FlushAll()
     {
      int handles[6] = {m_h_events,m_h_decisions,m_h_orders,m_h_deals,m_h_trades,m_h_health};
      for(int i=0;i<6;i++)
         if(handles[i]!=INVALID_HANDLE) FileFlush(handles[i]);
     }

   void WriteMarketEvent(const long ts, const string symbol, const SB3FeatureSet &f, const ENUM_B3_REGIME regime)
     {
      if(!m_enabled || m_h_events==INVALID_HANDLE) return;
      FileWrite(m_h_events, ts, symbol, B3OFIHFT_CSV_SCHEMA, (int)f.capability, f.spread_ticks, f.ofi_z,
                f.depth_imbalance_l3, f.microprice_disp_ticks, f.aggressor_delta_z, f.velocity_ticks_sec,
                (int)regime, f.data_stale ? "STALE" : (f.book_valid ? "OK" : "DEGRADED"));
     }

   void WriteDecision(const long ts, const string symbol, const string signal_id, const ENUM_B3_REGIME regime,
                       const double long_score, const double short_score, const double coverage,
                       const string data_quality, const double spread, const double expected_move_ticks,
                       const double estimated_cost, const string decision, const ENUM_B3_BLOCK_REASON block,
                       const string strategy_module, const bool fib_context)
     {
      if(!m_enabled || m_h_decisions==INVALID_HANDLE) return;
      FileWrite(m_h_decisions, ts, symbol, signal_id, (int)regime, long_score, short_score, coverage,
                data_quality, spread, expected_move_ticks, estimated_cost, decision, (int)block,
                strategy_module, fib_context ? "true" : "false");
     }

   void WriteOrder(const string request_id, const string signal_id, const long request_time, const string symbol,
                    const string side, const double volume, const double price, const string order_type,
                    const string filling, const bool async_mode, const uint retcode, const long retcode_ext,
                    const ulong broker_ticket, const string status)
     {
      if(!m_enabled || m_h_orders==INVALID_HANDLE) return;
      FileWrite(m_h_orders, request_id, signal_id, request_time, symbol, side, volume, price, order_type,
                filling, async_mode ? "true" : "false", (long)retcode, retcode_ext, (long)broker_ticket, status);
     }

   void WriteDeal(const ulong deal_ticket, const ulong order_ticket, const long position_id, const string entry_exit,
                   const datetime time, const string symbol, const string side, const double volume,
                   const double fill_price, const double commission, const double fee, const double swap,
                   const double gross_pnl, const double net_pnl, const double slippage_estimate)
     {
      if(!m_enabled || m_h_deals==INVALID_HANDLE) return;
      FileWrite(m_h_deals, (long)deal_ticket, (long)order_ticket, position_id, entry_exit, time, symbol, side,
                volume, fill_price, commission, fee, swap, gross_pnl, net_pnl, slippage_estimate);
     }

   void WriteTrade(const string trade_id, const string signal_id, const string symbol, const datetime entry_time,
                    const datetime exit_time, const string side, const double volume, const double entry_price,
                    const double exit_price, const double gross_pnl, const double commission, const double fees,
                    const double swap, const double slippage, const double net_pnl, const long holding_ms,
                    const double mae, const double mfe, const string exit_reason, const ENUM_B3_REGIME regime_entry,
                    const ENUM_B3_REGIME regime_exit, const double costs_est_vs_actual)
     {
      if(!m_enabled || m_h_trades==INVALID_HANDLE) return;
      FileWrite(m_h_trades, trade_id, signal_id, symbol, entry_time, exit_time, side, volume, entry_price,
                exit_price, gross_pnl, commission, fees, swap, slippage, net_pnl, holding_ms, mae, mfe,
                exit_reason, (int)regime_entry, (int)regime_exit, costs_est_vs_actual);
     }

   void WriteHealth(const long ts, const ENUM_B3_STATE state, const long feed_age_ms, const long ticks_processed,
                     const long backlog, const long gaps, const long duplicates, const bool dom_valid,
                     const int dom_levels, const long buffer_overflow, const double spread,
                     const double slippage_p95, const int execution_errors, const double daily_loss_pct,
                     const string kill_switch_reason)
     {
      if(!m_enabled || m_h_health==INVALID_HANDLE) return;
      FileWrite(m_h_health, ts, (int)state, feed_age_ms, ticks_processed, backlog, gaps, duplicates,
                dom_valid ? "true":"false", dom_levels, buffer_overflow, spread, slippage_p95,
                execution_errors, daily_loss_pct, kill_switch_reason);
     }
  };

#endif // B3OFIHFT_TELEMETRY_MQH
