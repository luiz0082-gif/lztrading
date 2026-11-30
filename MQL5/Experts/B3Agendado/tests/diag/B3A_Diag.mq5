//+------------------------------------------------------------------+
//| B3A_Diag.mq5 — DIAGNÓSTICO (não envia ordens).                    |
//| Em cada horário da agenda WIN compara a vela M1 (último negócio)  |
//| com o bid/ask do tick e mede, até 17:30, a máxima das velas e a   |
//| máxima do bid. Mostra se o alvo de +80 pts seria atingido por     |
//| cada fonte de preço.                                              |
//+------------------------------------------------------------------+
#property version "1.00"

input string InpTimes  = "09:15,09:30,09:45,10:30,10:45,12:30";
input double InpTarget = 80;

int    g_sec[];
bool   g_on[];
double g_ask[], g_last[], g_barOpen[], g_maxBid[], g_maxHigh[];
datetime g_t0[];
int    g_day = 0;
bool   g_reported = false;

int SecOf(datetime t) { MqlDateTime d; TimeToStruct(t, d); return d.hour * 3600 + d.min * 60 + d.sec; }
int DayOf(datetime t) { MqlDateTime d; TimeToStruct(t, d); return d.year * 10000 + d.mon * 100 + d.day; }

int OnInit()
{
   string p[];
   int n = StringSplit(InpTimes, ',', p);
   ArrayResize(g_sec, n); ArrayResize(g_on, n); ArrayResize(g_ask, n); ArrayResize(g_last, n);
   ArrayResize(g_barOpen, n); ArrayResize(g_maxBid, n); ArrayResize(g_maxHigh, n); ArrayResize(g_t0, n);
   for(int i = 0; i < n; i++)
      g_sec[i] = (int)StringToInteger(StringSubstr(p[i], 0, 2)) * 3600 + (int)StringToInteger(StringSubstr(p[i], 3, 2)) * 60;
   Print("DIAG;dia;horario;ask_tick;last_tick;open_vela;alvo;max_bid_ate_1730;max_high_velas_ate_1730;bid_atinge;velas_atingem;hora_alvo_velas");
   return INIT_SUCCEEDED;
}

void Report()
{
   for(int i = 0; i < ArraySize(g_sec); i++)
   {
      if(!g_on[i]) continue;
      double entry = g_ask[i];
      double alvo  = entry + InpTarget;
      // velas M1 do horário até 17:30 (dados históricos do símbolo = último negócio)
      MqlRates r[];
      datetime from = g_t0[i] - (g_t0[i] % 60);
      datetime to   = from - SecOf(from) + 17 * 3600 + 30 * 60;
      int n = CopyRates(_Symbol, PERIOD_M1, from, to, r);
      double mh = 0;
      string hit = "-";
      for(int k = 0; k < n; k++)
      {
         if(r[k].high > mh) mh = r[k].high;
         if(hit == "-" && r[k].high >= alvo) hit = TimeToString(r[k].time, TIME_MINUTES);
      }
      PrintFormat("DIAG;%d;%02d:%02d;%.0f;%.0f;%.0f;%.0f;%.0f;%.0f;%s;%s;%s", g_day, g_sec[i] / 3600, (g_sec[i] % 3600) / 60,
                  entry, g_last[i], n > 0 ? r[0].open : 0, alvo, g_maxBid[i], mh,
                  g_maxBid[i] >= alvo ? "SIM" : "NAO", mh >= alvo ? "SIM" : "NAO", hit);
      g_on[i] = false;
   }
}

void OnTick()
{
   MqlTick tk;
   if(!SymbolInfoTick(_Symbol, tk)) return;
   int d = DayOf(tk.time), s = SecOf(tk.time);
   if(d != g_day) { Report(); g_day = d; g_reported = false; }
   for(int i = 0; i < ArraySize(g_sec); i++)
   {
      if(!g_on[i] && g_t0[i] < tk.time - 3600 * 12 && s >= g_sec[i] && s < g_sec[i] + 5 && tk.ask > 0 && tk.bid > 0 && tk.ask >= tk.bid)
      {
         g_on[i] = true; g_t0[i] = tk.time; g_ask[i] = tk.ask; g_last[i] = tk.last; g_maxBid[i] = tk.bid;
      }
      if(g_on[i] && s <= 17 * 3600 + 30 * 60 && tk.bid > g_maxBid[i]) g_maxBid[i] = tk.bid;
   }
   if(!g_reported && s >= 17 * 3600 + 31 * 60) { Report(); g_reported = true; }
}

void OnDeinit(const int reason) { Report(); }
