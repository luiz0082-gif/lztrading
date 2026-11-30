"""Ajusta os EAs ORIGINAIS do amigo (hackbot e TakeProfit_WIN), sem mudar sinal, filtros, horarios nem lote:
  InpStopsServidor   = true  -> ao vivo: stop/alvo como ordens na corretora (comportamento original, protegido se a conexao cair)
  InpVirtualNoTester = true  -> no TESTADOR usa stop/alvo/trailing virtuais por bid/ask (o testador da Clear dispara ordens de
                                servidor falso pelo `last`) e lucro em aberto pelo preco (POSITION_PROFIT vem errado la)
  InpStopsServidor = false   -> virtual tambem ao vivo (niveis salvos em variavel global do terminal; precisa do terminal ligado)
Versao mantida. Fonte do amigo em Downloads fica intacta como backup."""
import os, subprocess
H = os.path.dirname(os.path.abspath(__file__)); R = os.path.dirname(os.path.dirname(H))
EX = os.path.expandvars(r'%APPDATA%\MetaQuotes\Terminal\698B86206820B42976F30D28CAC50412\MQL5\Experts')
ME = r'C:\Program Files\Clear Investimentos MT5 Terminal\MetaEditor64.exe'


class P:
    def __init__(self, path): self.s = open(path, encoding='utf-8', errors='ignore', newline='').read().replace('\r\n', '\n')

    def rep(self, a, b, n=1):
        assert self.s.count(a) == n, (a[:70], self.s.count(a)); self.s = self.s.replace(a, b)


INP = ('input bool   InpStopsServidor   = true;   // Stop/alvo como ORDENS na corretora (true, recomendado ao vivo) ou VIRTUAIS por bid/ask (false; precisa do terminal ligado)\n'
       'input bool   InpVirtualNoTester = true;   // No testador usar stop/alvo virtuais (o testador da Clear dispara ordens de servidor falso)\n')

GLOB = '''
//--- Modo de stop/alvo: g_srv = true -> ordens na corretora; false -> virtuais por bid/ask
bool   g_srv = true;
double g_vSL = 0, g_vTP = 0;
string VKey(const string s) { return "%s_" + IntegerToString((long)%s) + "_" + _Symbol + "_" + s; }
void   VSave() { if(MQLInfoInteger(MQL_TESTER)) return; GlobalVariableSet(VKey("SL"), g_vSL); GlobalVariableSet(VKey("TP"), g_vTP); }
void   VLoad() { if(GlobalVariableCheck(VKey("SL"))) g_vSL = GlobalVariableGet(VKey("SL")); if(GlobalVariableCheck(VKey("TP"))) g_vTP = GlobalVariableGet(VKey("TP")); }
bool   VSet(const double sl, const double tp) { g_vSL = sl; g_vTP = tp; VSave(); return true; }
void   VInit()
  {
   g_srv = InpStopsServidor && !(MQLInfoInteger(MQL_TESTER) && InpVirtualNoTester);
   if(!g_srv) VLoad();
   Print("Stop/alvo: ", g_srv ? "ORDENS na corretora" : "VIRTUAIS por bid/ask (sem ordem de proteção na corretora; precisa do terminal ligado)");
  }
//--- Lucro em aberto da posição selecionada: pelo preço no modo virtual (no testador da Clear POSITION_PROFIT vem errado)
double PosPLSel()
  {
   double sw = PositionGetDouble(POSITION_SWAP);
   double ts = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE), tv = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE);
   if(g_srv || ts <= 0 || tv <= 0) return PositionGetDouble(POSITION_PROFIT) + sw;
   double open = PositionGetDouble(POSITION_PRICE_OPEN);
   double d = (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY) ? SymbolInfoDouble(_Symbol, SYMBOL_BID) - open : open - SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   return d / ts * tv * PositionGetDouble(POSITION_VOLUME) + sw;
  }
'''

# ---------------- hackbot ----------------
h = P(r'C:\Users\luiz_\Downloads\hackbot.mq5')
h.rep('input double TrailStepPts  = 10;                // Passo do trailing (pts)\n', 'input double TrailStepPts  = 10;                // Passo do trailing (pts)\n' + INP)
h.rep('input string TradeComment   = "astrahvh_WIN";   // Comentário das ordens\n', 'input string TradeComment   = "astrahvh_WIN";   // Comentário das ordens\n' + GLOB % ('HKB', 'MagicNumber'))
h.rep('            pl += PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP);', '            pl += PosPLSel();')
h.rep('         p.sl     = PositionGetDouble(POSITION_SL);\n         p.tp     = PositionGetDouble(POSITION_TP);\n         p.profit = PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP);',
      '         p.sl     = g_srv ? PositionGetDouble(POSITION_SL) : g_vSL;\n         p.tp     = g_srv ? PositionGetDouble(POSITION_TP) : g_vTP;\n         p.profit = PosPLSel();')
h.rep('m_trade.Buy(lot, _Symbol, 0, sl, tp, TradeComment)', 'm_trade.Buy(lot, _Symbol, 0, g_srv ? sl : 0, g_srv ? tp : 0, TradeComment)')
h.rep('m_trade.Sell(lot, _Symbol, 0, sl, tp, TradeComment);\n\n      if(!ok)\n',
      'm_trade.Sell(lot, _Symbol, 0, g_srv ? sl : 0, g_srv ? tp : 0, TradeComment);\n'
      '      if(ok && !g_srv) { VSet(sl, tp); PrintFormat("Stop/alvo VIRTUAIS: SL %.0f | TP %.0f", sl, tp); }\n'
      '      if(!ok && !g_srv)\n         PrintFormat("Falha ao enviar ordem: %d - %s", m_trade.ResultRetcode(), m_trade.ResultRetcodeDescription());\n\n'
      '      if(!ok && g_srv)\n')
h.rep('double curSL = PositionGetDouble(POSITION_SL);', 'double curSL = g_srv ? PositionGetDouble(POSITION_SL) : g_vSL;')
h.rep('m_trade.PositionModify(tk, newSL, curTP);', '{ if(g_srv) m_trade.PositionModify(tk, newSL, curTP); else { g_vSL = newSL; VSave(); } }', 2)
h.rep('   void Manage()\n     {\n', '''   //--- Saída virtual (g_srv = false), checada a cada tick
   void VExit()
     {
      if(g_srv) return;
      double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID), ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
      for(int i = PositionsTotal() - 1; i >= 0; i--)
        {
         ulong tk = PositionGetTicket(i);
         if(tk == 0) continue;
         if(PositionGetString(POSITION_SYMBOL) != _Symbol || PositionGetInteger(POSITION_MAGIC) != MagicNumber) continue;
         bool buy = (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY);
         if(g_vTP <= 0)   // reinício sem nível salvo: recompõe o alvo pelo preço de entrada
            g_vTP = RoundToTick(PositionGetDouble(POSITION_PRICE_OPEN) + (buy ? TP_Points : -TP_Points), 0);
         bool hitTP = buy ? (bid >= g_vTP) : (ask <= g_vTP);
         bool hitSL = (g_vSL > 0) && (buy ? (bid <= g_vSL) : (ask >= g_vSL));
         if(hitTP || hitSL)
           {
            PrintFormat("Saída virtual por %s | SL %.0f TP %.0f | bid %.0f ask %.0f", hitTP ? "ALVO" : "STOP", g_vSL, g_vTP, bid, ask);
            if(!m_trade.PositionClose(tk))
               PrintFormat("Falha ao fechar posição %I64u: %d - %s", tk, m_trade.ResultRetcode(), m_trade.ResultRetcodeDescription());
           }
        }
     }

   void Manage()
     {
''')
h.rep('         g_trd.Manage();                         // trailing (ativo mesmo pausado)\n',
      '         g_trd.Manage();                         // trailing (ativo mesmo pausado)\n         g_trd.VExit();                          // stop/alvo virtuais (se ativos)\n')
h.rep('   g_trd.Init();\n', '   g_trd.Init();\n   VInit();\n')

# ---------------- TakeProfit_WIN ----------------
t = P(r'C:\Users\luiz_\Downloads\TakeProfit_WIN_EA.mq5')
t.rep('input int      InpSlippage       = 10;          // Slippage máximo em pontos\n', 'input int      InpSlippage       = 10;          // Slippage máximo em pontos\n' + INP)
t.rep('int      pauseStartMin = 0, pauseEndMin = 0;\n', 'int      pauseStartMin = 0, pauseEndMin = 0;\n' + GLOB % ('TPW', 'InpMagicNumber'))
t.rep('double curSL = PositionGetDouble(POSITION_SL);', 'double curSL = g_srv ? PositionGetDouble(POSITION_SL) : g_vSL;')
t.rep('double curTP = PositionGetDouble(POSITION_TP);', 'double curTP = g_srv ? PositionGetDouble(POSITION_TP) : g_vTP;')
t.rep('double curSL     = PositionGetDouble(POSITION_SL);', 'double curSL     = g_srv ? PositionGetDouble(POSITION_SL) : g_vSL;')
t.rep('double curTP     = PositionGetDouble(POSITION_TP);', 'double curTP     = g_srv ? PositionGetDouble(POSITION_TP) : g_vTP;')
t.rep('trade.PositionModify(ticket, newSL, newTP)', '(g_srv ? trade.PositionModify(ticket, newSL, newTP) : VSet(newSL, newTP))')
t.rep('trade.PositionModify(ticket, newSL, curTP)', '(g_srv ? trade.PositionModify(ticket, newSL, curTP) : VSet(newSL, curTP))', 2)
t.rep('      double slPrice = hardSL;\n', '      double slPrice = hardSL;\n      if(!g_srv && hardSL == 0 && curSL > 0) slPrice = curSL;   // virtual: vigia o stop do breakeven/trailing\n')
for a, b in [('|| last >= tpPrice)', '|| (g_srv && last >= tpPrice))'), ('|| last <= tpPrice)', '|| (g_srv && last <= tpPrice))'),
             ('|| last <= slPrice)', '|| (g_srv && last <= slPrice))'), ('|| last >= slPrice)', '|| (g_srv && last >= slPrice))')]:
    t.rep(a, b)
for a in ['trade.Buy(InpLotSize, _Symbol, ask, sl, tp,', 'trade.Sell(InpLotSize, _Symbol, bid, sl, tp,']:
    t.rep(a, a.replace(', sl, tp,', ', g_srv ? sl : 0, g_srv ? tp : 0,'), 2)
t.rep('lastEntryTime = TimeCurrent();      // Marca horário da entrada para cooldown',
      'lastEntryTime = TimeCurrent();      // Marca horário da entrada para cooldown\n         if(!g_srv) VSet(0, 0);   // virtual: EnforceStops recoloca SL/TP a partir do preço real de entrada', 2)
t.rep('lastEntryTime  = TimeCurrent();', 'lastEntryTime  = TimeCurrent();\n               if(!g_srv) VSet(0, 0);', 2)
t.rep('      total += PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP);', '      total += PosPLSel();')
t.rep('   trade.SetAsyncMode(false);\n', '   trade.SetAsyncMode(false);\n   VInit();\n')

OUT = [(h, [EX + r'\hackbot.mq5', EX + r'\hackbot\hackbot.mq5', R + r'\MQL5\Experts\hackbot\hackbot.mq5']),
       (t, [EX + r'\TakeProfitWIN\TakeProfit_WIN_EA.mq5', R + r'\MQL5\Experts\TakeProfitWIN\TakeProfit_WIN_EA.mq5'])]
for p, dests in OUT:
    for d in dests:
        os.makedirs(os.path.dirname(d), exist_ok=True)
        open(d, 'w', encoding='utf-8', newline='').write(p.s.replace('\n', '\r\n'))
        log = os.path.expandvars(r'%TEMP%\ajusta.log')
        subprocess.run(f'"{ME}" /compile:"{d}" /log:"{log}"')
        r = [x.strip() for x in open(log, encoding='utf-16').read().split('\n') if 'Result' in x or ' error' in x or 'warning' in x]
        print(d, '|', r[-4:])
