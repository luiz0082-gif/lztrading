//+------------------------------------------------------------------+
//| B3A_Diag3.mq5 — DIAGNÓSTICO (não envia ordens).                   |
//| Lê Common\Files\B3A_ops.csv (entrada;saída;horário;dir;preço in;  |
//| preço out;resultado;motivo) e mede, tick a tick, o pior preço     |
//| executável contra a operação entre a entrada e a saída (MAE).     |
//+------------------------------------------------------------------+
#property version "1.00"

input double InpPtValue = 0.2;   // R$ por ponto por contrato

datetime g_in[], g_out[];
string   g_slot[], g_why[];
int      g_dir[];
double   g_pin[], g_pout[], g_res[], g_worst[];
datetime g_tworst[];
int      g_n = 0;

int OnInit()
{
   int f = FileOpen("B3A_ops.csv", FILE_READ | FILE_TXT | FILE_ANSI | FILE_COMMON);
   if(f == INVALID_HANDLE) { Print("DIAG3 sem arquivo"); return INIT_FAILED; }
   while(!FileIsEnding(f))
   {
      string line = FileReadString(f);
      string p[];
      if(StringSplit(line, ';', p) < 8) continue;
      int k = g_n++;
      ArrayResize(g_in, g_n); ArrayResize(g_out, g_n); ArrayResize(g_slot, g_n); ArrayResize(g_why, g_n);
      ArrayResize(g_dir, g_n); ArrayResize(g_pin, g_n); ArrayResize(g_pout, g_n); ArrayResize(g_res, g_n);
      ArrayResize(g_worst, g_n); ArrayResize(g_tworst, g_n);
      g_in[k] = StringToTime(p[0]); g_out[k] = StringToTime(p[1]); g_slot[k] = p[2]; g_dir[k] = (int)StringToInteger(p[3]);
      g_pin[k] = StringToDouble(p[4]); g_pout[k] = StringToDouble(p[5]); g_res[k] = StringToDouble(p[6]); g_why[k] = p[7];
      g_worst[k] = g_pin[k]; g_tworst[k] = g_in[k];
   }
   FileClose(f);
   PrintFormat("DIAG3 %d operações", g_n);
   return INIT_SUCCEEDED;
}

void OnTick()
{
   MqlTick tk;
   if(!SymbolInfoTick(_Symbol, tk) || tk.bid <= 0 || tk.ask <= 0 || tk.ask < tk.bid) return;
   for(int k = 0; k < g_n; k++)
   {
      if(tk.time < g_in[k] || tk.time > g_out[k]) continue;
      double px = g_dir[k] > 0 ? tk.bid : tk.ask;      // preço pelo qual a operação seria encerrada
      if((g_dir[k] > 0 && px < g_worst[k]) || (g_dir[k] < 0 && px > g_worst[k])) { g_worst[k] = px; g_tworst[k] = tk.time; }
   }
}

void OnDeinit(const int reason)
{
   Print("DIAG3;entrada;horario;preco_in;pior_preco;hora_pior;mae_pts;mae_R$;saida;resultado;motivo");
   for(int k = 0; k < g_n; k++)
   {
      double mae = g_dir[k] * (g_worst[k] - g_pin[k]);
      PrintFormat("DIAG3;%s;%s;%.0f;%.0f;%s;%+.0f;%+.2f;%s;%+.2f;%s", TimeToString(g_in[k], TIME_DATE), g_slot[k], g_pin[k], g_worst[k],
                  TimeToString(g_tworst[k], TIME_SECONDS), mae, mae * InpPtValue, TimeToString(g_out[k], TIME_SECONDS), g_res[k], g_why[k]);
   }
}
