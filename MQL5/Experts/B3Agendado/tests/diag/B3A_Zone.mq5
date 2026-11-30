//+------------------------------------------------------------------+
//| B3A_Zone.mq5 — DIAGNÓSTICO (não envia ordens).                    |
//| Em cada horário grava a posição do preço (ask) no range do dia    |
//| até o minuto anterior (mesma regra do painel: sem olhar o futuro).|
//| Saída: Common\Files\B3A_zone.csv                                   |
//+------------------------------------------------------------------+
#property version "1.00"

input string InpTimes = "09:15,09:30,09:45,10:30,10:45,12:30";

int g_sec[];
int g_done[];
int g_day = 0;
int g_f = INVALID_HANDLE;

int SecOf(datetime t) { MqlDateTime d; TimeToStruct(t, d); return d.hour * 3600 + d.min * 60 + d.sec; }
int DayOf(datetime t) { MqlDateTime d; TimeToStruct(t, d); return d.year * 10000 + d.mon * 100 + d.day; }

int OnInit()
{
   string p[];
   int n = StringSplit(InpTimes, ',', p);
   ArrayResize(g_sec, n); ArrayResize(g_done, n);
   for(int i = 0; i < n; i++) g_sec[i] = (int)StringToInteger(StringSubstr(p[i], 0, 2)) * 3600 + (int)StringToInteger(StringSubstr(p[i], 3, 2)) * 60;
   g_f = FileOpen("B3A_zone.csv", FILE_WRITE | FILE_CSV | FILE_ANSI | FILE_COMMON, ';');
   if(g_f == INVALID_HANDLE) return INIT_FAILED;
   FileWrite(g_f, "dia", "horario", "ask", "abertura_dia", "max_ate", "min_ate", "pct_range", "vs_abertura");
   return INIT_SUCCEEDED;
}

void OnTick()
{
   MqlTick tk;
   if(!SymbolInfoTick(_Symbol, tk) || tk.bid <= 0 || tk.ask <= 0 || tk.ask < tk.bid) return;
   int d = DayOf(tk.time), s = SecOf(tk.time);
   if(d != g_day) { g_day = d; ArrayInitialize(g_done, 0); }
   for(int i = 0; i < ArraySize(g_sec); i++)
   {
      if(g_done[i] || s < g_sec[i] || s >= g_sec[i] + 5) continue;
      g_done[i] = 1;
      datetime d0 = tk.time - s;
      datetime slotMin = d0 + g_sec[i];
      MqlRates r[];
      int n = CopyRates(_Symbol, PERIOD_M1, d0, slotMin, r);
      double hi = tk.ask, lo = tk.ask, op = n > 0 ? r[0].open : tk.ask;
      for(int k = 0; k < n; k++)
      {
         if(r[k].time >= slotMin) break;           // não usa a vela do próprio minuto
         hi = MathMax(hi, r[k].high); lo = MathMin(lo, r[k].low);
      }
      double pct = hi > lo ? (tk.ask - lo) / (hi - lo) : 0.5;
      FileWrite(g_f, d, StringFormat("%02d:%02d", g_sec[i] / 3600, (g_sec[i] % 3600) / 60), DoubleToString(tk.ask, 0), DoubleToString(op, 0),
                DoubleToString(hi, 0), DoubleToString(lo, 0), DoubleToString(pct, 3), DoubleToString(tk.ask - op, 0));
   }
}

void OnDeinit(const int reason) { if(g_f != INVALID_HANDLE) FileClose(g_f); }
