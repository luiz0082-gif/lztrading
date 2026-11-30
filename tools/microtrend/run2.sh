#!/bin/bash
cd "$(dirname "$0")"
A="/c/Users/luiz_/AppData/Roaming/MetaQuotes/Tester/698B86206820B42976F30D28CAC50412"
for n in MTC_IS_base; do
  for a in "$A"/Agent-*/MQL5/Files/LZTrading/MicroTrend_WIN; do rm -rf "$a/events" "$a/trades"; done
  python -X utf8 mt_run.py g2_$n.json res2.csv
  mkdir -p data/$n
  for a in "$A"/Agent-*/MQL5/Files/LZTrading/MicroTrend_WIN; do [ -d "$a/trades" ] && cp -r "$a/trades" "$a/events" data/$n/ ; done
done
echo FIM
