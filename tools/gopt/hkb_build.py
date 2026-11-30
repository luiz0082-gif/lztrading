"""hackbot (astrahvh WIN M1 v5.0, EA de terceiro): copia de TESTE com stop/alvo/trailing virtuais por bid/ask.
Motivo: no tester da Clear stop/TP de servidor disparam falso (ver memoria tester-clear-artefatos).
Logica de sinal, filtros, lote, horarios e limites ficam identicos; so a execucao do SL/TP vira virtual.
O original do amigo NAO e alterado."""
import os, shutil
H = os.path.dirname(os.path.abspath(__file__))
SRC = r'C:\Users\luiz_\Downloads\hackbot.mq5'
CL = os.path.expandvars(r'%APPDATA%\MetaQuotes\Terminal\698B86206820B42976F30D28CAC50412\MQL5\Experts\hackbot')
s = open(SRC, encoding='utf-8', errors='ignore', newline='').read().replace('\r\n', '\n')


def rep(a, b, n=1):
    global s
    assert s.count(a) == n, (a, s.count(a)); s = s.replace(a, b)


rep('#include <Trade/Trade.mqh>\n', '#include <Trade/Trade.mqh>\ndouble g_vSL = 0, g_vTP = 0;   // TESTE: stop/alvo virtuais\n')
rep('m_trade.Buy(lot, _Symbol, 0, sl, tp, TradeComment)', 'm_trade.Buy(lot, _Symbol, 0, 0, 0, TradeComment)')
rep('m_trade.Sell(lot, _Symbol, 0, sl, tp, TradeComment);\n\n      if(!ok)',
    'm_trade.Sell(lot, _Symbol, 0, 0, 0, TradeComment);\n      if(ok) { g_vSL = sl; g_vTP = tp; }\n\n      if(!ok)')
# trailing: usa o stop virtual
rep('double curSL = PositionGetDouble(POSITION_SL);', 'double curSL = g_vSL;')
rep('m_trade.PositionModify(tk, newSL, curTP);', 'g_vSL = newSL;', 2)
# saida virtual (checada a cada tick, mesmo sem trailing)
rep('   void Manage()\n     {\n',
    '''   void VExit()
     {
      double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID), ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
      for(int i = PositionsTotal() - 1; i >= 0; i--)
        {
         ulong tk = PositionGetTicket(i);
         if(tk == 0) continue;
         if(PositionGetString(POSITION_SYMBOL) != _Symbol || PositionGetInteger(POSITION_MAGIC) != MagicNumber) continue;
         long type = PositionGetInteger(POSITION_TYPE);
         bool hit = (type == POSITION_TYPE_BUY) ? ((g_vSL > 0 && bid <= g_vSL) || (g_vTP > 0 && bid >= g_vTP))
                                                : ((g_vSL > 0 && ask >= g_vSL) || (g_vTP > 0 && ask <= g_vTP));
         if(hit) m_trade.PositionClose(tk);
        }
     }

   void Manage()
     {
''')
rep('         g_trd.Manage();                         // trailing (ativo mesmo pausado)\n',
    '         g_trd.Manage();                         // trailing (ativo mesmo pausado)\n         g_trd.VExit();\n')
os.makedirs(CL, exist_ok=True)
shutil.copy(SRC, os.path.join(CL, 'hackbot.mq5'))          # original intacto, para conferir depois
open(os.path.join(CL, 'hackbot_V.mq5'), 'w', encoding='utf-8', newline='').write(s.replace('\n', '\r\n'))
print('ok', CL)
