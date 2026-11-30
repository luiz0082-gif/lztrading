//+------------------------------------------------------------------+
//| IRC_Persistence.mqh - estado essencial em Global Variables,       |
//| arquivo de estado para auditoria e trava de instancia.            |
//| Chave = conta + servidor + simbolo + magic. Desligado no tester.  |
//+------------------------------------------------------------------+
#ifndef IRC_PERSISTENCE_MQH
#define IRC_PERSISTENCE_MQH

#include "IRC_ExecutionManager.mqh"

string g_psPrefix = "";
string g_lockName = "";
bool   g_lockOwned = false;
ulong  g_psLastSaveMs = 0;

uint PS_ServerHash()
  {
   string s = AccountInfoString(ACCOUNT_SERVER);
   uint h = 7;
   for(int i = 0; i < StringLen(s); i++) h = h * 31 + (uint)StringGetCharacter(s, i);
   return h % 100000;
  }

void PS_Init()
  {
   g_psPrefix = StringFormat("IRC%I64d_%u_%s_%I64u_", AccountInfoInteger(ACCOUNT_LOGIN), PS_ServerHash(), _Symbol, InpMagic);
   g_lockName = "IRCLK_" + g_psPrefix;
  }

void   PS_Set(const string k, const double v) { if(!g_isTester) GlobalVariableSet(g_psPrefix + k, v); }
double PS_Get(const string k, const double def)
  {
   string n = g_psPrefix + k;
   if(!GlobalVariableCheck(n)) return def;
   return GlobalVariableGet(n);
  }

void PS_Save()
  {
   if(g_isTester) return;
   PS_Set("st", g_state);
   PS_Set("lg", g_leg.leg);
   PS_Set("dr", g_leg.dir);
   PS_Set("tk", (double)g_leg.ticket);
   PS_Set("id", (double)g_leg.ident);
   PS_Set("fp", g_leg.fillPrice);
   PS_Set("vf", g_leg.volFilled);
   PS_Set("mf", g_leg.mfe);
   PS_Set("ma", g_leg.mae);
   PS_Set("ar", g_leg.armed ? 1.0 : 0.0);
   PS_Set("ed", g_ep.dir);
   PS_Set("ex", g_ep.extreme);
   PS_Set("sp", g_ep.startPrice);
   PS_Set("tu", g_ep.trades);
   PS_Set("cm", (double)g_curMsc);
   PS_Set("tm", (double)TimeCurrent());
   g_psDirty = false;
   g_psLastSaveMs = GetTickCount64();
  }

void PS_ClearLeg()
  {
   if(g_isTester) return;
   PS_Set("lg", 0); PS_Set("tk", 0); PS_Set("id", 0); PS_Set("mf", 0); PS_Set("ar", 0);
   PS_Set("st", g_state);
   PS_Set("tm", (double)TimeCurrent());
  }

// arquivo de estado (sobrescrito em aberturas/fechamentos)
void PS_WriteStateFile(const string why)
  {
   if(!InpCSVEnabled) return;
   string path = "IRC_HFT\\" + IRC_FILEKEY + "\\IRC_" + IRC_FILEKEY + "_state_" + IntegerToString((long)InpMagic) + ".txt";
   int h = FileOpen(path, FILE_WRITE | FILE_TXT | FILE_ANSI);
   if(h == INVALID_HANDLE) return;
   FileWriteString(h, "version=" + IRC_VERSION + "\r\n");
   FileWriteString(h, "evento=" + why + "\r\n");
   FileWriteString(h, "hora=" + TL_TimeMs(IRC_NowMsc()) + "\r\n");
   FileWriteString(h, "simbolo=" + _Symbol + "\r\nmagic=" + IntegerToString((long)InpMagic) + "\r\n");
   FileWriteString(h, "estado=" + IRC_StName(g_state) + "\r\n");
   FileWriteString(h, "impulse_id=" + g_ep.id + "\r\nimpulse_dir=" + IntegerToString(g_ep.dir) + "\r\n");
   FileWriteString(h, "extremo=" + DoubleToString(g_ep.extreme, g_digits + 1) + "\r\ninicio=" + DoubleToString(g_ep.startPrice, g_digits + 1) + "\r\n");
   FileWriteString(h, "perna=" + IRC_LegName(g_leg.leg) + "\r\nlado=" + IntegerToString(g_leg.dir) + "\r\n");
   FileWriteString(h, "ticket=" + IntegerToString((long)g_leg.ticket) + "\r\nidentifier=" + IntegerToString((long)g_leg.ident) + "\r\n");
   FileWriteString(h, "preco=" + DoubleToString(g_leg.fillPrice, g_digits) + "\r\nvolume=" + DoubleToString(g_leg.volFilled, 2) + "\r\n");
   FileWriteString(h, "mfe_ticks=" + IRC_D(g_leg.mfe, 1) + "\r\nmae_ticks=" + IRC_D(g_leg.mae, 1) + "\r\narmada=" + (g_leg.armed ? "1" : "0") + "\r\n");
   FileWriteString(h, "trades_episodio=" + IntegerToString(g_ep.trades) + "\r\nrecuperada=" + (g_leg.recovered ? "1" : "0") + "\r\n");
   FileClose(h);
  }

//--- trava de instancia (conta+servidor+simbolo+magic)
// ID do gráfico como número exato em double (a variavel global e double: um ChartID de 64 bits perderia precisao)
long PS_ChartKey(const long id) { return (long)((ulong)id & (ulong)0xFFFFFFFFFFFFF); }

bool PS_ChartAlive(const long key)
  {
   long c = ChartFirst();
   while(c >= 0)
     {
      if(PS_ChartKey(c) == key) return true;
      c = ChartNext(c);
     }
   return false;
  }

string PS_BeatName() { return g_lockName + "_HB"; }

// batimento da trava: so quem esta rodando renova. Trava sem batimento recente = instancia morta
// (recompilacao, reinicio do terminal, queda) e nao bloqueia ninguem.
void PS_LockBeat()
  {
   if(!g_lockOwned || g_isTester) return;
   GlobalVariableSet(PS_BeatName(), (double)TimeLocal());
  }

bool PS_Lock()
  {
   if(g_isTester || !InpUseInstanceLock) return true;
   long me = PS_ChartKey(ChartID());
   if(GlobalVariableCheck(g_lockName))
     {
      long other = (long)GlobalVariableGet(g_lockName);
      double hb = (GlobalVariableCheck(PS_BeatName()) ? GlobalVariableGet(PS_BeatName()) : 0.0);
      bool fresh = (hb > 0.0 && (double)TimeLocal() - hb <= 15.0);
      if(other != me && fresh && PS_ChartAlive(other))
        {
         PrintFormat("IRC | TRAVA: outra instancia ativa neste simbolo/magic (grafico %I64d, batimento ha %.0f s)", other, (double)TimeLocal() - hb);
         return false;
        }
      if(other != me)
         PrintFormat("IRC | TRAVA antiga ignorada (grafico %I64d, batimento %s): instancia anterior encerrada", other,
                     hb > 0.0 ? StringFormat("ha %.0f s", (double)TimeLocal() - hb) : "inexistente");
     }
   GlobalVariableSet(g_lockName, (double)me);
   g_lockOwned = true;
   PS_LockBeat();
   return true;
  }

void PS_Unlock()
  {
   if(!g_lockOwned) return;
   if(GlobalVariableCheck(g_lockName) && (long)GlobalVariableGet(g_lockName) == PS_ChartKey(ChartID()))
     {
      GlobalVariableDel(g_lockName);
      GlobalVariableDel(PS_BeatName());
     }
   g_lockOwned = false;
  }

#include "IRC_Leverage.mqh"

#endif
