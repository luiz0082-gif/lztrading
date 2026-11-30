"""TakeProfit_WIN_EA v1.15 (EA de terceiro): copia de TESTE com SL/TP/breakeven/trailing virtuais por bid/ask.
Motivo: no tester da Clear stop/TP de servidor e o preco `last` disparam falso. Logica de entrada, horarios e meta ficam identicos.
O original do amigo NAO e alterado (copia intacta vai para a mesma pasta para conferencia)."""
import os, shutil
SRC = r'C:\Users\luiz_\Downloads\TakeProfit_WIN_EA.mq5'
CL = os.path.expandvars(r'%APPDATA%\MetaQuotes\Terminal\698B86206820B42976F30D28CAC50412\MQL5\Experts\TakeProfitWIN')
s = open(SRC, encoding='utf-8', errors='ignore', newline='').read().replace('\r\n', '\n')


def rep(a, b, n=1):
    global s
    assert s.count(a) == n, (a, s.count(a)); s = s.replace(a, b)


rep('CTrade trade;\n', 'CTrade trade;\ndouble g_vSL = 0, g_vTP = 0;   // TESTE: SL/TP virtuais\nbool VSet(double sl, double tp) { g_vSL = sl; g_vTP = tp; return true; }\n')
rep('   double last = SymbolInfoDouble(_Symbol, SYMBOL_LAST);\n   if(last <= 0) last = bid;\n', '   double last = SymbolInfoDouble(_Symbol, SYMBOL_LAST);   // so para o log\n')
rep('double curSL = PositionGetDouble(POSITION_SL);', 'double curSL = g_vSL;')
rep('double curTP = PositionGetDouble(POSITION_TP);', 'double curTP = g_vTP;')
rep('double curSL     = PositionGetDouble(POSITION_SL);', 'double curSL     = g_vSL;')
rep('double curTP     = PositionGetDouble(POSITION_TP);', 'double curTP     = g_vTP;')
rep('trade.PositionModify(ticket, newSL, newTP)', 'VSet(newSL, newTP)')
rep('trade.PositionModify(ticket, newSL, curTP)', 'VSet(newSL, curTP)', 2)
# ao vivo o SL do breakeven fica no servidor mesmo com stop duro = 0; no virtual precisa ser vigiado aqui
rep('      double slPrice = hardSL;\n', '      double slPrice = hardSL;\n      if(hardSL == 0 && curSL > 0) slPrice = curSL;\n')
rep('(bid >= tpPrice || last >= tpPrice)', '(bid >= tpPrice)')
rep('(ask <= tpPrice || last <= tpPrice)', '(ask <= tpPrice)')
rep('(bid <= slPrice || last <= slPrice)', '(bid <= slPrice)')
rep('(ask >= slPrice || last >= slPrice)', '(ask >= slPrice)')
for a in ['trade.Buy(InpLotSize, _Symbol, ask, sl, tp,', 'trade.Sell(InpLotSize, _Symbol, bid, sl, tp,']:
    n = s.count(a); assert n == 2, a
    s = s.replace(a, a.replace(', sl, tp,', ', 0, 0,'))
# a cada entrada nova: zera o stop/alvo virtual (EnforceStops recoloca o duro a partir do preco real de entrada)
rep('lastEntryTime = TimeCurrent();      // Marca horário da entrada para cooldown', 'lastEntryTime = TimeCurrent(); g_vSL = 0; g_vTP = 0;', 2)
rep('lastEntryTime  = TimeCurrent();', 'lastEntryTime  = TimeCurrent(); g_vSL = 0; g_vTP = 0;', 2)
os.makedirs(CL, exist_ok=True)
shutil.copy(SRC, os.path.join(CL, 'TakeProfit_WIN_EA.mq5'))
open(os.path.join(CL, 'TakeProfit_WIN_V.mq5'), 'w', encoding='utf-8', newline='').write(s.replace('\n', '\r\n'))
print('ok', CL)
