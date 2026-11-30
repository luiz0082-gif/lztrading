"""PH BOT (PH_Flow_Trader_EA v1.00): copia de TESTE com SL/TP/breakeven/trailing virtuais por bid/ask.
Motivo: no tester da Clear stop/TP de servidor disparam falso. Sinal, recuperacao (lote), horario: identicos.
O EA original nao e alterado."""
import os
E = os.path.expandvars(r'%APPDATA%\MetaQuotes\Terminal\698B86206820B42976F30D28CAC50412\MQL5\Experts')
s = open(E + r'\PH BOT.mq5', encoding='utf-8', errors='ignore', newline='').read().replace('\r\n', '\n')


def rep(a, b, n=1):
    global s
    assert s.count(a) == n, (a[:60], s.count(a)); s = s.replace(a, b)


rep('CTrade   trade;\n', 'CTrade   trade;\ndouble   g_vSL = 0, g_vTP = 0;   // TESTE: SL/TP virtuais\n')
rep('ok = trade.Buy(lot, _Symbol, 0, slp, tpp, tag + "Compra");', 'ok = trade.Buy(lot, _Symbol, 0, 0, 0, tag + "Compra");')
rep('ok = trade.Sell(lot, _Symbol, 0, slp, tpp, tag + "Venda");', 'ok = trade.Sell(lot, _Symbol, 0, 0, 0, tag + "Venda");')
rep('   if(!ok)\n      PrintFormat("Falha ao abrir ordem', '   if(ok) { g_vSL = slp; g_vTP = tpp; }\n   if(!ok)\n      PrintFormat("Falha ao abrir ordem')
rep('      double curSL = PositionGetDouble(POSITION_SL);\n      double curTP = PositionGetDouble(POSITION_TP);\n      double bid   = SymbolInfoDouble(_Symbol, SYMBOL_BID);',
    '      double curSL = g_vSL;\n      double curTP = g_vTP;\n      double bid   = SymbolInfoDouble(_Symbol, SYMBOL_BID);')
rep('            trade.PositionModify(ticket, newSL, curTP);', '            g_vSL = newSL;', 2)
rep('void OnTick()\n  {\n', '''void VExitPH()
  {
   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID), ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong tk = PositionGetTicket(i);
      if(tk == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol || PositionGetInteger(POSITION_MAGIC) != InpMagic) continue;
      bool buy = (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY);
      bool hit = buy ? ((g_vSL > 0 && bid <= g_vSL) || (g_vTP > 0 && bid >= g_vTP))
                     : ((g_vSL > 0 && ask >= g_vSL) || (g_vTP > 0 && ask <= g_vTP));
      if(hit) trade.PositionClose(tk);
     }
  }
void OnTick()
  {
   VExitPH();
''')
os.makedirs(E + r'\PHBOT', exist_ok=True)
open(E + r'\PHBOT\PHBOT_V.mq5', 'w', encoding='utf-8', newline='').write(s.replace('\n', '\r\n'))
print('ok')
