#!/usr/bin/env python3
"""Auditoria de cobertura M1 XAUUSD (Raw Trading) antes do estudo tendencia+recuo."""
import sys, numpy as np, pandas as pd
sys.path.insert(0,'tools/mba'); import mba_report as r
sys.stdout.reconfigure(encoding='utf-8')
B="C:/Users/luiz_/AppData/Roaming/MetaQuotes/Terminal/Common/Files/MarketBehaviorAnalyzer/Raw_Trading_Ltd/XAUUSD/LIVE"
m=r.load_candles(B,'M1'); print('linhas',len(m),'dup event_key removidas ja; t:',m.t.min(),m.t.max())
print('fontes',m.data_source.value_counts().to_dict() if 'data_source' in m else '')
print('nulos ohlc',m[['open','high','low','close']].isna().sum().to_dict(), 'fora de ordem',(m.t.diff()<pd.Timedelta(0)).sum())
m['d']=m.t.dt.normalize(); c=m.groupby('d').size()
print('dias com dados',len(c)); print('barras/dia describe'); print(c.describe())
mon=m.groupby(m.t.dt.to_period('M')).size(); print(mon.to_string())
gap=m.t.diff().dt.total_seconds().div(60); print('gaps >5min:',(gap>5).sum(),' >60min:',(gap>60).sum())
print('spread col:', m['bar_spread_points'].describe().to_dict() if 'bar_spread_points' in m else 'sem')
print(m[['spread_avg_points','tick_count']].describe().to_string())
