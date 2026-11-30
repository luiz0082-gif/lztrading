import sys,glob,os,pandas as pd,numpy as np
sys.path.insert(0,'tools/mba'); import mba_report as r
sys.stdout.reconfigure(encoding='utf-8')
R="C:/Users/luiz_/AppData/Roaming/MetaQuotes/Terminal/Common/Files/MarketBehaviorAnalyzer"
for br in sorted(os.listdir(R)):
  for s in sorted(os.listdir(f"{R}/{br}")):
    live=f"{R}/{br}/{s}/LIVE"
    if not glob.glob(live+"/CANDLES/candles_M1_part*.csv"): print(br,s,'sem M1'); continue
    m=r.load_candles(live,'M1'); m=m[m.t>='2026-01-01']
    if len(m)<5000: print(br,s,'M1 curto',len(m)); continue
    raw=pd.read_csv(glob.glob(live+"/CANDLES/candles_M1_part001.csv")[0],nrows=200,dtype=str)
    dec=int(raw.close.str.split(".").str[1].str.len().max())
    sp=m.spread_avg_points.dropna(); 
    print(f"{br[:12]:12} {s:10} barras={len(m):7} {m.t.min().date()}..{m.t.max().date()} dias={m.t.dt.normalize().nunique():3} preco={m.close.median():.2f} dec={dec} spread_med={sp.median():.1f}pts p90={sp.quantile(.9):.1f} atr1med(pts)={ (m.atr/10.0**(-dec)).median():.0f}")
