//+------------------------------------------------------------------+
//| B3A_Sim.mq5 — SIMULAÇÃO (não envia ordens).                       |
//| Para cada horário de COMPRA: referência = ask no horário.         |
//| Variante (recuo P, espera W): compra quando ask <= ref - P dentro |
//| da espera; TP = entrada + InpTP (bid >= alvo, ou último negócio   |
//| no alvo com bid a <= 1 tick); sem alvo, sai às 17:30 pelo bid.    |
//| Grava Common\Files\B3A_sim.csv. Cada horário é independente.      |
//+------------------------------------------------------------------+
#property version "1.00"

input string InpTimes   = "09:15,09:30,09:45,10:30,10:45,12:30";
input string InpPulls   = "0,30,50,80,100";   // recuo antes de entrar (pts)
input string InpWaits   = "15,60,0";          // espera máxima (min); 0 = até 17:00
input double InpTP      = 80;
input double InpPtValue = 0.2;
input bool   InpLastRule = true;

struct SSim
{
   int      slot, pull, wait;
   int      state;          // 0 aguardando horário, 1 aguardando recuo, 2 posicionado, 3 encerrado
   double   ref, entry, exitp, worst;
   datetime tSlot, tEntry, tExit;
   string   why;
};

int    g_sec[];
int    g_pulls[], g_waits[];
SSim   g_s[];
int    g_day = 0;
int    g_file = INVALID_HANDLE;

int SecOf(datetime t) { MqlDateTime d; TimeToStruct(t, d); return d.hour * 3600 + d.min * 60 + d.sec; }
int DayOf(datetime t) { MqlDateTime d; TimeToStruct(t, d); return d.year * 10000 + d.mon * 100 + d.day; }

void ParseInts(const string s, int &out[], const bool hhmm)
{
   string p[];
   int n = StringSplit(s, ',', p);
   ArrayResize(out, n);
   for(int i = 0; i < n; i++)
      out[i] = hhmm ? (int)StringToInteger(StringSubstr(p[i], 0, 2)) * 3600 + (int)StringToInteger(StringSubstr(p[i], 3, 2)) * 60
                    : (int)StringToInteger(p[i]);
}

void ResetDay()
{
   int n = ArraySize(g_sec) * ArraySize(g_pulls) * ArraySize(g_waits);
   ArrayResize(g_s, n);
   int k = 0;
   for(int i = 0; i < ArraySize(g_sec); i++)
      for(int a = 0; a < ArraySize(g_pulls); a++)
         for(int b = 0; b < ArraySize(g_waits); b++, k++)
         {
            g_s[k].slot = i; g_s[k].pull = g_pulls[a]; g_s[k].wait = g_waits[b];
            g_s[k].state = 0; g_s[k].ref = 0; g_s[k].entry = 0; g_s[k].exitp = 0; g_s[k].worst = 0;
            g_s[k].tSlot = 0; g_s[k].tEntry = 0; g_s[k].tExit = 0; g_s[k].why = "";
         }
}

void Flush()
{
   if(g_day == 0) return;
   for(int k = 0; k < ArraySize(g_s); k++)
   {
      SSim s = g_s[k];
      if(s.state == 0) continue;                 // horário não ocorreu (fim de semana / sem cotação)
      double pts = s.state == 3 && s.entry > 0 ? s.exitp - s.entry : 0;
      FileWrite(g_file, g_day, StringFormat("%02d:%02d", g_sec[s.slot] / 3600, (g_sec[s.slot] % 3600) / 60), s.pull, s.wait,
                DoubleToString(s.ref, 0), s.entry > 0 ? "SIM" : "NAO", s.tEntry > 0 ? TimeToString(s.tEntry, TIME_SECONDS) : "",
                DoubleToString(s.entry, 0), s.tExit > 0 ? TimeToString(s.tExit, TIME_SECONDS) : "", DoubleToString(s.exitp, 0),
                DoubleToString(pts, 0), DoubleToString(pts * InpPtValue, 2), DoubleToString(s.entry > 0 ? s.worst - s.entry : 0, 0), s.why);
   }
}

int OnInit()
{
   ParseInts(InpTimes, g_sec, true);
   ParseInts(InpPulls, g_pulls, false);
   ParseInts(InpWaits, g_waits, false);
   g_file = FileOpen("B3A_sim.csv", FILE_WRITE | FILE_CSV | FILE_ANSI | FILE_COMMON, ';');
   if(g_file == INVALID_HANDLE) return INIT_FAILED;
   FileWrite(g_file, "dia", "horario", "recuo", "espera_min", "ref", "entrou", "hora_entrada", "entrada", "hora_saida", "saida", "pts", "R$", "mae_pts", "motivo");
   return INIT_SUCCEEDED;
}

void OnTick()
{
   MqlTick tk;
   if(!SymbolInfoTick(_Symbol, tk) || tk.bid <= 0 || tk.ask <= 0 || tk.ask < tk.bid) return;
   int d = DayOf(tk.time), sec = SecOf(tk.time);
   if(d != g_day) { Flush(); g_day = d; ResetDay(); }
   double tick = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   bool lastOk = InpLastRule && tk.last > 0 && tk.last >= tk.bid - 2 * tick && tk.last <= tk.ask + 2 * tick;

   for(int k = 0; k < ArraySize(g_s); k++)
   {
      int ss = g_sec[g_s[k].slot];
      if(g_s[k].state == 0)
      {
         if(sec >= ss && sec < ss + 5) { g_s[k].ref = tk.ask; g_s[k].tSlot = tk.time; g_s[k].state = 1; }
         else if(sec >= ss + 5) { g_s[k].state = 3; g_s[k].why = "SEM_COTACAO_NA_JANELA"; }
      }
      if(g_s[k].state == 1)
      {
         int deadline = g_s[k].wait > 0 ? SecOf(g_s[k].tSlot) + g_s[k].wait * 60 : 17 * 3600;
         if(sec >= deadline) { g_s[k].state = 3; g_s[k].why = "SEM_RECUO"; continue; }
         if(tk.ask <= g_s[k].ref - g_s[k].pull + 1e-6)
         { g_s[k].entry = tk.ask; g_s[k].tEntry = tk.time; g_s[k].worst = tk.bid; g_s[k].state = 2; }
      }
      if(g_s[k].state == 2)
      {
         if(tk.bid < g_s[k].worst) g_s[k].worst = tk.bid;
         double alvo = g_s[k].entry + InpTP;
         bool hit = tk.bid >= alvo - 1e-6 || (lastOk && tk.last >= alvo - 1e-6 && tk.bid >= alvo - tick - 1e-6);
         if(hit)                         { g_s[k].exitp = tk.bid; g_s[k].tExit = tk.time; g_s[k].state = 3; g_s[k].why = "TP"; }
         else if(sec >= 17 * 3600 + 30 * 60) { g_s[k].exitp = tk.bid; g_s[k].tExit = tk.time; g_s[k].state = 3; g_s[k].why = "FECHA_1730"; }
      }
   }
}

void OnDeinit(const int reason)
{
   Flush();
   if(g_file != INVALID_HANDLE) FileClose(g_file);
}
