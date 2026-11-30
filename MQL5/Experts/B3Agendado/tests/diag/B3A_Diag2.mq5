//+------------------------------------------------------------------+
//| B3A_Diag2.mq5 — DIAGNÓSTICO (não envia ordens).                   |
//| Imprime preços (vela M1 e bid) de um dia em horários pedidos.     |
//+------------------------------------------------------------------+
#property version "1.00"

input string InpDay    = "2026.10.21";
input double InpEntry  = 212230;
input double InpPtValue = 0.2;   // R$ por ponto por contrato

bool g_done = false;

void Dump()
{
   datetime d0 = StringToTime(InpDay);
   MqlRates r[];
   int n = CopyRates(_Symbol, PERIOD_M1, d0, d0 + 86399, r);
   if(n <= 0) { Print("DIAG2 sem velas"); return; }
   string marks[] = {"17:30", "17:45", "18:00", "18:15", "18:20", "18:25", "18:29"};
   for(int k = 0; k < ArraySize(marks); k++)
   {
      datetime t = StringToTime(InpDay + " " + marks[k]);
      for(int i = n - 1; i >= 0; i--)
         if(r[i].time <= t)
         {
            PrintFormat("DIAG2;%s;vela %s;close=%.0f;pts=%+.0f;R$=%+.2f", marks[k], TimeToString(r[i].time, TIME_MINUTES), r[i].close,
                        r[i].close - InpEntry, (r[i].close - InpEntry) * InpPtValue);
            break;
         }
   }
   double lo = r[0].low; datetime tlo = r[0].time;
   for(int i = 0; i < n; i++) if(r[i].low < lo) { lo = r[i].low; tlo = r[i].time; }
   PrintFormat("DIAG2;ULTIMA;vela %s;close=%.0f;pts=%+.0f;R$=%+.2f", TimeToString(r[n - 1].time, TIME_MINUTES), r[n - 1].close,
               r[n - 1].close - InpEntry, (r[n - 1].close - InpEntry) * InpPtValue);
   PrintFormat("DIAG2;MINIMA;vela %s;low=%.0f;pts=%+.0f;R$=%+.2f", TimeToString(tlo, TIME_MINUTES), lo, lo - InpEntry, (lo - InpEntry) * InpPtValue);
}

void OnTick()
{
   if(g_done) return;
   if(TimeCurrent() >= StringToTime(InpDay) + 86400 + 9 * 3600) { Dump(); g_done = true; }
}

void OnDeinit(const int reason) { if(!g_done) Dump(); }
