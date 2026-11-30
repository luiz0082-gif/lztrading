#!/usr/bin/env python3
"""MBA_B3: consolida os candles M1 (schema B3-1) de um ou mais simbolos num cache pandas (somente leitura dos originais).

  python tools/mba/mba_b3_load.py --root "<Common>/Files/MarketBehaviorAnalyzer_B3/<corretora>" --out <cache_dir>

Para cada simbolo grava <out>/<simbolo>_M1.pkl com colunas numericas e o relogio:
  ts      = server_time (BRT na Clear: servidor UTC-3, sem horario de verao) como datetime64
  day     = data (date), mod = minuto do dia (0..1439), dow = 0 seg .. 4 sex
  e as colunas do coletor usadas na analise (OHLC, volumes, spread medido em ticks, fluxo, status do agressor, vencimento).
Partes de CSV com cabecalho diferente do ultimo sao tratadas separadamente (nunca misturadas); linhas duplicadas por event_key sao contadas.
"""
import argparse, glob, os, sys
import numpy as np
import pandas as pd

sys.stdout.reconfigure(encoding="utf-8")
KEEP = ["event_key", "server_time", "utc_time", "server_utc_offset_sec", "open", "high", "low", "close", "tick_volume", "real_volume",
        "tick_count", "tick_data_ok", "spread_avg_points", "spread_max_points", "spread_min_points", "bar_spread_points",
        "ohlc_vs_ticks", "ohlc_dev_points", "trade_count", "traded_volume", "buy_volume", "sell_volume", "delta_volume", "delta_ratio",
        "aggressor_coverage", "aggressor_status", "vwap", "min_since_open", "min_to_close", "min_since_ny_open", "contract_expiry",
        "days_to_expiry", "near_expiry", "gap_bars", "session", "schema_version"]


def load_symbol(live, tf="M1"):
    parts = sorted(glob.glob(os.path.join(live, "CANDLES", f"candles_{tf}_part*.csv")))
    frames, foreign = [], 0
    for p in parts:
        df = pd.read_csv(p, low_memory=False)
        if "schema_version" not in df.columns or (df["schema_version"].astype(str) != "B3-1").all():
            foreign += len(df)
            continue
        frames.append(df[[c for c in KEEP if c in df.columns]])
    if not frames:
        return None, 0, 0
    d = pd.concat(frames, ignore_index=True)
    n0 = len(d)
    d = d.drop_duplicates("event_key", keep="last")
    dup = n0 - len(d)
    d["ts"] = pd.to_datetime(d["server_time"], format="%Y.%m.%d %H:%M:%S")
    d = d.sort_values("ts").reset_index(drop=True)
    d["day"] = d["ts"].dt.normalize()
    d["mod"] = d["ts"].dt.hour * 60 + d["ts"].dt.minute
    d["dow"] = d["ts"].dt.dayofweek
    d["tick_ok"] = d["tick_data_ok"].astype(str).str.upper().eq("TRUE")
    return d, dup, foreign


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--root", required=True)
    ap.add_argument("--out", required=True)
    ap.add_argument("--symbols", default="WIN$N,WDO$N,WINZ26,WDOX26")
    a = ap.parse_args()
    os.makedirs(a.out, exist_ok=True)
    for s in a.symbols.split(","):
        d, dup, foreign = load_symbol(os.path.join(a.root, s, "LIVE"))
        if d is None:
            print(f"{s}: sem candles B3-1")
            continue
        name = s.replace("$", "S")
        d.to_pickle(os.path.join(a.out, f"{name}_M1.pkl"))
        print(f"{s}: {len(d)} candles M1 {d['ts'].min()} .. {d['ts'].max()}  duplicados removidos={dup}  linhas de outro schema={foreign}")


if __name__ == "__main__":
    main()
