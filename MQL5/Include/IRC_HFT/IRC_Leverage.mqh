//+------------------------------------------------------------------+
//| IRC_Leverage.mqh - alavancagem por escada de contratos (ALAV).    |
//| So ativa com #define IRC_ALAV antes dos includes. Sem ele, o lote |
//| e sempre InpLots (comportamento original, sem progressao).        |
//| A escada e persistida: recarga do EA nao zera o nivel.            |
//| Nao ha martingale: o nivel nunca sobe por causa de perda.         |
//+------------------------------------------------------------------+
#ifndef IRC_LEVERAGE_MQH
#define IRC_LEVERAGE_MQH

#ifdef IRC_ALAV

double g_lvLevel   = 0.0;   // contratos da proxima entrada (0 = ainda na base)
double g_lvSumLots = 0.0;   // contratos executados (custo estimado no otimizador)
int    g_lvDay     = 0;

string LV_Key(const string k) { return g_psPrefix + k; }

double LV_Level()
  {
   double l = (g_lvLevel > 0.0 ? g_lvLevel : InpLots);
   return MathMin(MathMax(l, InpLots), MathMax(InpLevMaxContracts, InpLots));
  }

void LV_Save()
  {
   if(g_isTester) return;
   GlobalVariableSet(LV_Key("lv"), g_lvLevel);
   GlobalVariableSet(LV_Key("lvday"), (double)g_lvDay);
  }

void LV_Set(const double v, const string why)
  {
   double nv = MathMin(MathMax(v, InpLots), MathMax(InpLevMaxContracts, InpLots));
   double old = LV_Level();
   g_lvLevel = nv;
   if(MathAbs(nv - old) < 1e-9) { LV_Save(); return; }
   LV_Save();
   TL_Ev("LEVERAGE", why, false, StringFormat("%.0f -> %.0f contratos (teto %.0f)", old, nv, InpLevMaxContracts));
  }

void LV_Init()
  {
   if(g_isTester) return;
   g_lvLevel = GlobalVariableCheck(LV_Key("lv")) ? GlobalVariableGet(LV_Key("lv")) : 0.0;
   g_lvDay   = GlobalVariableCheck(LV_Key("lvday")) ? (int)GlobalVariableGet(LV_Key("lvday")) : 0;
  }

// novo dia: a escada volta a base (so uma vez por dia; recarga no mesmo dia mantem o nivel)
void LV_DayRoll(const int dayKey)
  {
   if(dayKey == g_lvDay) return;
   g_lvDay = dayKey;
   if(InpLevResetOnDay && (InpLevMode == IRC_LEV_GANHO || InpLevMode == IRC_LEV_ENTRADA)) LV_Set(InpLots, "DIA_NOVO");
   else LV_Save();
  }

// contratos da proxima entrada
double LV_Lots(const int dir)
  {
   double lot;
   if(InpLevMode == IRC_LEV_FIXO)       lot = InpLots;
   else if(InpLevMode == IRC_LEV_SALDO) lot = MathMin(InpLevMaxContracts, MathMax(InpLots, MathFloor(AccountInfoDouble(ACCOUNT_BALANCE) / InpLevBalancePerCtr)));
   else                                 lot = LV_Level();
   lot = SP_NormVol(lot);
   double base = SP_NormVol(InpLots);
   if(InpLevCheckMargin && lot > base + 1e-9)
     {
      double margin = 0.0, price = (dir > 0 ? g_ask : g_bid);
      if(price > 0.0 && OrderCalcMargin(dir > 0 ? ORDER_TYPE_BUY : ORDER_TYPE_SELL, _Symbol, lot, price, margin) &&
         margin > AccountInfoDouble(ACCOUNT_MARGIN_FREE) * InpLevMarginUsePct / 100.0)
        {
         if(InpLevMode == IRC_LEV_GANHO || InpLevMode == IRC_LEV_ENTRADA) LV_Set(InpLots, "MARGEM_VOLTA_BASE");
         lot = base;
        }
     }
   return lot;
  }

// entrada confirmada: a escada por entrada sobe
void LV_OnFill()
  {
   if(InpLevMode != IRC_LEV_ENTRADA) return;
   double nx = LV_Level() + InpLevStep;
   LV_Set(nx > InpLevMaxContracts + 1e-9 ? InpLots : nx, "ESCADA_ENTRADA");
  }

// perna encerrada: a escada apos ganho sobe no lucro e volta a base na perda
void LV_OnClose(const double netMoney, const double vol)
  {
   g_lvSumLots += vol;
   if(InpLevMode != IRC_LEV_GANHO) return;
   if(netMoney > 0.0) LV_Set(LV_Level() + InpLevStep, "ESCADA_GANHO");
   else               LV_Set(InpLots, "ESCADA_VOLTA_BASE");
  }

// recusa de margem pela corretora: volta a base
void LV_OnNoMoney()
  {
   if(InpLevMode == IRC_LEV_GANHO || InpLevMode == IRC_LEV_ENTRADA) LV_Set(InpLots, "NO_MONEY_VOLTA_BASE");
  }

string LV_Validate()
  {
   if(InpLevMaxContracts < InpLots)  return "teto de contratos por entrada menor que a base (InpLots)";
   if(InpLevStep <= 0.0)             return "passo da escada deve ser > 0";
   if(InpLevMarginUsePct <= 0.0 || InpLevMarginUsePct > 100.0) return "InpLevMarginUsePct deve ficar entre 1 e 100";
   if(InpLevMode == IRC_LEV_SALDO && InpLevBalancePerCtr <= 0.0) return "R$ por contrato deve ser > 0";
   return "";
  }

#else

void   LV_Init()                     {}
void   LV_DayRoll(const int k)       {}
void   LV_OnFill()                   {}
void   LV_OnClose(const double n, const double v) {}
void   LV_OnNoMoney()                {}
string LV_Validate()                 { return ""; }
double LV_Lots(const int dir)        { return SP_NormVol(InpLots); }

#endif
#endif
