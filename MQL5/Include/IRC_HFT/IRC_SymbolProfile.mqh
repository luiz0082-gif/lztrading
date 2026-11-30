//+------------------------------------------------------------------+
//| IRC_SymbolProfile.mqh - metadados do simbolo e conversoes         |
//| Unidade interna = tick negociavel (SYMBOL_TRADE_TICK_SIZE),       |
//| nunca SYMBOL_POINT.                                               |
//+------------------------------------------------------------------+
#ifndef IRC_SYMBOLPROFILE_MQH
#define IRC_SYMBOLPROFILE_MQH

#include "IRC_Config.mqh"

double g_ts = 0.0, g_point = 0.0, g_tvTick = 0.0, g_tvProfit = 0.0, g_tvLoss = 0.0;
double g_vMin = 0.0, g_vMax = 0.0, g_vStep = 0.0;
int    g_digits = 0;
long   g_stopsLvl = 0, g_freezeLvl = 0, g_symTradeMode = 0, g_execMode = 0, g_fillMask = 0;
ENUM_ORDER_TYPE_FILLING g_filling = ORDER_FILLING_RETURN;

void SP_Load()
  {
   g_point    = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
   g_digits   = (int)SymbolInfoInteger(_Symbol, SYMBOL_DIGITS);
   g_ts       = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   g_tvTick   = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE);
   g_tvProfit = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE_PROFIT);
   g_tvLoss   = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE_LOSS);
   g_vMin     = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
   g_vMax     = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
   g_vStep    = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
   g_stopsLvl = SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL);
   g_freezeLvl= SymbolInfoInteger(_Symbol, SYMBOL_TRADE_FREEZE_LEVEL);
   g_symTradeMode = SymbolInfoInteger(_Symbol, SYMBOL_TRADE_MODE);
   g_execMode = SymbolInfoInteger(_Symbol, SYMBOL_TRADE_EXEMODE);
   g_fillMask = SymbolInfoInteger(_Symbol, SYMBOL_FILLING_MODE);
   if((g_fillMask & SYMBOL_FILLING_IOC) != 0)      g_filling = ORDER_FILLING_IOC;
   else if((g_fillMask & SYMBOL_FILLING_FOK) != 0) g_filling = ORDER_FILLING_FOK;
   else                                            g_filling = ORDER_FILLING_RETURN;
  }

// "" = valido; senao, motivo do bloqueio
string SP_Validate()
  {
   string s = _Symbol;
   StringToUpper(s);
   if(StringFind(s, IRC_ASSET) != 0)
      return "SYMBOL_UNEXPECTED: " + _Symbol + " nao comeca com " + IRC_ASSET;
   if(g_ts <= 0.0)   return "TICK_SIZE_INVALIDO";
   if(g_point <= 0.0) return "POINT_INVALIDO";
   if(g_tvTick <= 0.0) return "TICK_VALUE_INVALIDO";
   if(g_vStep <= 0.0 || g_vMin <= 0.0 || g_vMax <= 0.0) return "VOLUME_SPEC_INVALIDA";
   if(InpValidateContractSpecs)
     {
      if(MathAbs(g_ts - IRC_D_EXP_TICK_SIZE) > 1e-6)
         return StringFormat("CONTRACT_SPEC_MISMATCH tick_size=%g esperado=%g", g_ts, IRC_D_EXP_TICK_SIZE);
      if(MathAbs(g_tvTick - IRC_D_EXP_TICK_VALUE) > 0.02 * IRC_D_EXP_TICK_VALUE)
         return StringFormat("CONTRACT_SPEC_MISMATCH tick_value=%g esperado=%g", g_tvTick, IRC_D_EXP_TICK_VALUE);
     }
   return "";
  }

double SP_ToTicks(const double delta) { return (g_ts > 0.0 ? delta / g_ts : 0.0); }
double SP_FromTicks(const double t)   { return t * g_ts; }

double SP_NormPrice(const double p)
  {
   if(g_ts <= 0.0) return NormalizeDouble(p, g_digits);
   return NormalizeDouble(MathRound(p / g_ts) * g_ts, g_digits);
  }

// volume normalizado pelo step; 0 = abaixo do minimo
double SP_NormVol(const double v)
  {
   if(g_vStep <= 0.0) return 0.0;
   double r = MathFloor(v / g_vStep + 1e-9) * g_vStep;
   r = NormalizeDouble(r, 8);
   if(r < g_vMin - 1e-9) return 0.0;
   return r;
  }

ulong SP_DeviationPoints()
  {
   double p = (g_point > 0.0 ? InpDeviationTicks * g_ts / g_point : 0.0);
   if(p < 1.0) p = 1.0;
   return (ulong)MathRound(p);
  }

double IRC_SpreadTicks()
  {
   if(g_bid <= 0.0 || g_ask <= 0.0 || g_ts <= 0.0) return 9999.0;
   return (g_ask - g_bid) / g_ts;
  }

string SP_Describe()
  {
   return StringFormat("simbolo=%s point=%g digits=%d tick_size=%g tick_value=%g (lucro %g / perda %g) vol[min %g max %g step %g] stops=%I64d freeze=%I64d trade_mode=%I64d exec=%I64d filling_mask=%I64d filling=%s conta=%s",
                       _Symbol, g_point, g_digits, g_ts, g_tvTick, g_tvProfit, g_tvLoss, g_vMin, g_vMax, g_vStep,
                       g_stopsLvl, g_freezeLvl, g_symTradeMode, g_execMode, g_fillMask, EnumToString(g_filling),
                       g_isHedging ? "HEDGING" : "NETTING/EXCHANGE");
  }

#endif
