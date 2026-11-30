"""ShadowGridForward_WIN v2.00 (shodawngrid.mq5): copia de TESTE com Buy/Sell Stop, SL e trailing VIRTUAIS por bid/ask
e lucro em aberto pelo preco. Motivo: no tester da Clear ordens stop pendentes enchem ate ~270 pts melhor que o nivel
e SL de servidor/POSITION_PROFIT vem errados. Logica (distancias, trailing, max loss, meta, horarios) identica. Original nao e alterado."""
import os
E = os.path.expandvars(r'%APPDATA%\MetaQuotes\Terminal\698B86206820B42976F30D28CAC50412\MQL5\Experts')
s = open(E + r'\shodawngrid.mq5', encoding='utf-8', errors='ignore', newline='').read().replace('\r\n', '\n')


def rep(a, b, n=1):
    global s
    assert s.count(a) == n, (a[:60], s.count(a)); s = s.replace(a, b)


rep('datetime lastDayChecked = 0;\n', '''datetime lastDayChecked = 0;
//--- TESTE: pendentes e stop virtuais
double g_vBuy = 0, g_vBuySL = 0, g_vSell = 0, g_vSellSL = 0, g_vSL = 0;
double VPL()
{
   double pl = 0, bid = SymbolInfoDouble(_Symbol, SYMBOL_BID), ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   double ts = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE), tv = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE);
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong tk = PositionGetTicket(i); if(tk == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol || PositionGetInteger(POSITION_MAGIC) != InpMagic) continue;
      double o = PositionGetDouble(POSITION_PRICE_OPEN);
      double d = (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY) ? bid - o : o - ask;
      pl += d / ts * tv * PositionGetDouble(POSITION_VOLUME) + PositionGetDouble(POSITION_SWAP);
   }
   return pl;
}
void VTick()
{
   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID), ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   int n = 0; bool isBuy = false; ulong tk0 = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong tk = PositionGetTicket(i); if(tk == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol || PositionGetInteger(POSITION_MAGIC) != InpMagic) continue;
      n++; tk0 = tk; isBuy = (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY);
   }
   if(n > 0)
   {
      if(g_vSL > 0 && (isBuy ? bid <= g_vSL : ask >= g_vSL)) { trade.PositionClose(tk0); g_vSL = 0; }
      return;
   }
   if(g_vBuy > 0 && ask >= g_vBuy)
   {
      if(trade.Buy(NormLot(InpLot), _Symbol, 0, 0, 0, InpComment)) { g_vSL = g_vBuySL; currentDirection = 1; }
      g_vBuy = g_vSell = 0;
   }
   else if(g_vSell > 0 && bid <= g_vSell)
   {
      if(trade.Sell(NormLot(InpLot), _Symbol, 0, 0, 0, InpComment)) { g_vSL = g_vSellSL; currentDirection = -1; }
      g_vBuy = g_vSell = 0;
   }
}
''')
rep('void OnTick()\n{\n   CheckNewDay();\n', 'void OnTick()\n{\n   CheckNewDay();\n   VTick();\n')
# pendentes -> niveis virtuais
rep('''      if(buyStopTicket == 0 || !OrderExists(buyStopTicket))
      {
         // ORDER_TIME_DAY: a B3 normalmente não aceita GTC em ordens stop
         if(trade.BuyStop(lot, buyPrice, _Symbol, buySL, 0, ORDER_TIME_DAY, 0, InpComment))
            buyStopTicket = trade.ResultOrder();
         else
            Print("Falha BuyStop: ", trade.ResultRetcode(), " - ", trade.ResultRetcodeDescription());
      }''', '      if(g_vBuy == 0) { g_vBuy = buyPrice; g_vBuySL = buySL; }')
rep('''      if(sellStopTicket == 0 || !OrderExists(sellStopTicket))
      {
         if(trade.SellStop(lot, sellPrice, _Symbol, sellSL, 0, ORDER_TIME_DAY, 0, InpComment))
            sellStopTicket = trade.ResultOrder();
         else
            Print("Falha SellStop: ", trade.ResultRetcode(), " - ", trade.ResultRetcodeDescription());
      }''', '      if(g_vSell == 0) { g_vSell = sellPrice; g_vSellSL = sellSL; }')
rep('void CancelAllPending()\n{\n', 'void CancelAllPending()\n{\n   g_vBuy = g_vSell = 0;\n')
rep('   int count = 0;\n   for(int i = OrdersTotal() - 1; i >= 0; i--)', '   int count = (g_vBuy > 0) + (g_vSell > 0);\n   for(int i = OrdersTotal() - 1; i >= 0; i--)')
rep('void DeletePendingByType(ENUM_ORDER_TYPE type)\n{\n', 'void DeletePendingByType(ENUM_ORDER_TYPE type)\n{\n   if(type == ORDER_TYPE_BUY_STOP) g_vBuy = 0; else if(type == ORDER_TYPE_SELL_STOP) g_vSell = 0;\n')
# trailing virtual
rep('      double currentSL = pos.StopLoss();', '      double currentSL = g_vSL;')
rep('            trade.PositionModify(pos.Ticket(), newSL, pos.TakeProfit());', '            g_vSL = newSL;', 2)
# lucro em aberto pelo preco
rep('''   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      if(!pos.SelectByIndex(i)) continue;
      if(pos.Symbol() != _Symbol || pos.Magic() != InpMagic) continue;

      profit += pos.Profit() + pos.Swap();
   }''', '   profit += VPL();')
rep('''   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      if(!pos.SelectByIndex(i)) continue;
      if(pos.Symbol() != _Symbol || pos.Magic() != InpMagic) continue;

      totalProfit += pos.Profit() + pos.Swap();
   }''', '   totalProfit = VPL();')
os.makedirs(E + r'\ShadowGrid', exist_ok=True)
open(E + r'\ShadowGrid\ShadowGrid_V.mq5', 'w', encoding='utf-8', newline='').write(s.replace('\n', '\r\n'))
print('ok')
