//+------------------------------------------------------------------+
//| CronometroVelas.mq5                                              |
//| LZ Trading - cronômetro de fechamento de velas (multi TF).       |
//|                                                                  |
//| Script que fica rodando no gráfico e mostra, para cada timeframe |
//| ligado no menu 3:                                                |
//| - quanto tempo falta para a vela atual fechar;                   |
//| - a direção da vela pela COR do texto (verde = alta,             |
//|   vermelho = baixa, cinza = sem corpo);                          |
//| - o tamanho do corpo em pontos (+ alta / - baixa);               |
//| - a força: corpo atual dividido pela média dos corpos das N      |
//|   velas fechadas anteriores do mesmo TF (1,0x = vela normal).    |
//| Não desenha velas nem setas, só texto. Não negocia nada.         |
//| Usa o relógio do servidor (TimeTradeServer), que anda mesmo sem  |
//| tick novo.                                                       |
//|                                                                  |
//| Para parar: botão direito no gráfico > Remover script, ou trocar |
//| o timeframe (o MT5 remove scripts ao trocar o período).          |
//+------------------------------------------------------------------+
#property copyright "LZ Trading"
#property version   "1.00"
#property description "Cronômetro de velas multi TF com direção (cor), corpo em pontos e força (não negocia)."
#property script_show_inputs

enum ENUM_CRON_POSICAO
  {
   CRON_AO_LADO = 0,   // Ao lado da vela (só TF do gráfico)
   CRON_CANTO   = 1,   // No canto (lista de timeframes)
   CRON_AMBOS   = 2    // Ao lado da vela e no canto
  };

enum ENUM_CRON_INFO
  {
   CRON_INFO_NADA  = 0,  // Só o tempo
   CRON_INFO_PTS   = 1,  // Tempo + corpo em pontos
   CRON_INFO_FORCA = 2,  // Tempo + força (x média)
   CRON_INFO_AMBOS = 3   // Tempo + corpo em pontos + força
  };

//--- 1. Exibição
input group "1. EXIBIÇÃO"
input ENUM_CRON_POSICAO InpPosicao       = CRON_AMBOS;          // Onde mostrar o cronômetro
input ENUM_CRON_INFO    InpInfo          = CRON_INFO_AMBOS;     // O que mostrar ao lado do tempo
input ENUM_BASE_CORNER  InpCanto         = CORNER_RIGHT_UPPER;  // Canto do gráfico
input int               InpDistX         = 15;                  // Distância horizontal do canto (px)
input int               InpDistY         = 25;                  // Distância vertical do canto (px)
input int               InpEspacoLinha   = 18;                  // Espaço entre linhas no canto (px)
input int               InpBarrasAfast   = 2;                   // Afastamento do texto à direita da vela (barras)
input int               InpAtualizarMs   = 250;                 // Intervalo de atualização (ms)

//--- 2. Aparência
input group "2. APARÊNCIA"
input string            InpFonte         = "Consolas";          // Fonte (monoespaçada alinha melhor)
input int               InpTamFonte      = 11;                  // Tamanho da fonte
input color             InpCorAlta       = clrLime;             // Cor da vela de alta
input color             InpCorBaixa      = clrRed;              // Cor da vela de baixa
input color             InpCorNeutra     = clrSilver;           // Cor da vela sem corpo (abertura = atual)
input color             InpCorAviso      = clrOrange;           // Cor de aviso (sem dados / aguardando tick / últimos segundos)
input bool              InpUsarAvisoFim  = false;               // Usar cor de aviso nos últimos segundos (troca a cor da direção)
input int               InpSegAviso      = 10;                  // Segundos finais para a cor de aviso

//--- 3. Timeframes no canto
input group "3. TIMEFRAMES NO CANTO"
input bool              InpTF_Grafico    = true;   // Incluir sempre o TF do gráfico (marcado com *)
input bool              InpTF_M1         = true;   // M1
input bool              InpTF_M2         = false;  // M2
input bool              InpTF_M3         = false;  // M3
input bool              InpTF_M5         = true;   // M5
input bool              InpTF_M10        = false;  // M10
input bool              InpTF_M15        = true;   // M15
input bool              InpTF_M30        = true;   // M30
input bool              InpTF_H1         = true;   // H1
input bool              InpTF_H2         = false;  // H2
input bool              InpTF_H4         = true;   // H4
input bool              InpTF_D1         = true;   // D1
input bool              InpTF_W1         = false;  // W1
input bool              InpTF_MN1        = false;  // MN1

//--- 4. Força da vela
input group "4. FORÇA DA VELA"
input int               InpMediaVelas    = 20;     // Velas fechadas na média do corpo (força = corpo / média)

#define CRON_OBJ_LADO   "LZ_CRON_LADO"
#define CRON_OBJ_CANTO  "LZ_CRON_CANTO_"

ENUM_TIMEFRAMES g_tfs[];
datetime        g_mediaBarra[];   // abertura da vela em que a média foi calculada
double          g_mediaCorpo[];   // média do corpo (preço) das N velas fechadas

//+------------------------------------------------------------------+
void AdicionarTF(const ENUM_TIMEFRAMES tf)
  {
   int n = ArraySize(g_tfs);
   for(int i = 0; i < n; i++)
      if(g_tfs[i] == tf) return;
   ArrayResize(g_tfs, n + 1);
   g_tfs[n] = tf;
  }

void MontarListaTF()
  {
   ArrayResize(g_tfs, 0);
   ENUM_TIMEFRAMES todos[] = {PERIOD_M1, PERIOD_M2, PERIOD_M3, PERIOD_M5, PERIOD_M10, PERIOD_M15,
                              PERIOD_M30, PERIOD_H1, PERIOD_H2, PERIOD_H4, PERIOD_D1, PERIOD_W1, PERIOD_MN1};
   bool liga[] = {InpTF_M1, InpTF_M2, InpTF_M3, InpTF_M5, InpTF_M10, InpTF_M15,
                  InpTF_M30, InpTF_H1, InpTF_H2, InpTF_H4, InpTF_D1, InpTF_W1, InpTF_MN1};
   for(int i = 0; i < ArraySize(todos); i++)
      if(liga[i] || (InpTF_Grafico && todos[i] == _Period))
         AdicionarTF(todos[i]);
   // TF do gráfico fora da lista padrão (ex.: M4, H3)
   if(InpTF_Grafico) AdicionarTF(_Period);
  }

int IndiceTF(const ENUM_TIMEFRAMES tf)
  {
   for(int i = 0; i < ArraySize(g_tfs); i++)
      if(g_tfs[i] == tf) return i;
   return -1;
  }

//+------------------------------------------------------------------+
//| Início da próxima vela do timeframe                              |
//+------------------------------------------------------------------+
datetime ProximaVela(const ENUM_TIMEFRAMES tf, const datetime abertura)
  {
   if(tf == PERIOD_MN1)
     {
      MqlDateTime t;
      TimeToStruct(abertura, t);
      t.mon++;
      if(t.mon > 12) { t.mon = 1; t.year++; }
      t.day = 1; t.hour = 0; t.min = 0; t.sec = 0;
      return StructToTime(t);
     }
   return abertura + PeriodSeconds(tf);
  }

string FormatarTempo(long seg)
  {
   if(seg < 0) seg = 0;
   long d = seg / 86400; seg %= 86400;
   long h = seg / 3600;  seg %= 3600;
   long m = seg / 60;    long s = seg % 60;
   if(d > 0) return StringFormat("%dd %02d:%02d:%02d", d, h, m, s);
   if(h > 0) return StringFormat("%02d:%02d:%02d", h, m, s);
   return StringFormat("%02d:%02d", m, s);
  }

string NomeTF(const ENUM_TIMEFRAMES tf)
  {
   string p = EnumToString(tf);   // ex.: PERIOD_M5
   StringReplace(p, "PERIOD_", "");
   return p;
  }

//+------------------------------------------------------------------+
//| Média do corpo das N velas fechadas (recalcula só em vela nova)  |
//| retorna 0 se não há histórico suficiente                         |
//+------------------------------------------------------------------+
double MediaCorpo(const int idx, const ENUM_TIMEFRAMES tf, const datetime abertura)
  {
   if(idx < 0 || InpMediaVelas <= 0) return 0.0;
   if(g_mediaBarra[idx] == abertura && g_mediaCorpo[idx] > 0.0)
      return g_mediaCorpo[idx];

   double ab[], fe[];
   int    n1 = CopyOpen(_Symbol, tf, 1, InpMediaVelas, ab);
   int    n2 = CopyClose(_Symbol, tf, 1, InpMediaVelas, fe);
   int    n  = MathMin(n1, n2);
   if(n <= 0) return 0.0;

   double soma = 0.0;
   for(int i = 0; i < n; i++) soma += MathAbs(fe[i] - ab[i]);

   g_mediaBarra[idx] = abertura;
   g_mediaCorpo[idx] = soma / n;
   return g_mediaCorpo[idx];
  }

//+------------------------------------------------------------------+
//| Texto e cor de um timeframe                                      |
//| tempo: cronômetro / info: corpo e força / cor: direção ou aviso  |
//+------------------------------------------------------------------+
bool Cronometro(const ENUM_TIMEFRAMES tf, const datetime agora,
                string &tempo, string &info, color &cor, datetime &abertura)
  {
   info     = "";
   abertura = iTime(_Symbol, tf, 0);   // também dispara a carga do histórico
   double ab = iOpen(_Symbol, tf, 0);
   double fe = iClose(_Symbol, tf, 0);
   if(abertura <= 0 || ab <= 0.0 || fe <= 0.0)
     {
      tempo = "carregando";
      cor   = InpCorAviso;
      return false;
     }

   //--- direção pela cor
   double corpo = fe - ab;
   double meio  = _Point * 0.5;
   if(corpo > meio)       cor = InpCorAlta;
   else if(corpo < -meio) cor = InpCorBaixa;
   else                   cor = InpCorNeutra;

   //--- tempo
   long restante = (long)(ProximaVela(tf, abertura) - agora);
   if(restante < 0)
     {
      // A vela já deveria ter fechado, mas não chegou tick para abrir a
      // próxima (mercado fechado, leilão ou ativo parado).
      tempo = "aguard.tick";
      cor   = InpCorAviso;
     }
   else
     {
      tempo = FormatarTempo(restante);
      if(InpUsarAvisoFim && InpSegAviso > 0 && restante <= InpSegAviso) cor = InpCorAviso;
     }

   //--- corpo em pontos e força
   long pts = (long)MathRound(corpo / _Point);
   string sPts = StringFormat("%+d pts", pts);

   string sForca = "  -- x";
   double media  = MediaCorpo(IndiceTF(tf), tf, abertura);
   if(media > 0.0)
      sForca = StringFormat("%5.1fx", MathAbs(corpo) / media);

   if(InpInfo == CRON_INFO_PTS)        info = StringFormat("%11s", sPts);
   else if(InpInfo == CRON_INFO_FORCA) info = sForca;
   else if(InpInfo == CRON_INFO_AMBOS) info = StringFormat("%11s %s", sPts, sForca);
   return true;
  }

//+------------------------------------------------------------------+
void DesenharLado(const string texto, const color cor, const datetime abertura)
  {
   if(ObjectFind(0, CRON_OBJ_LADO) < 0)
     {
      ObjectCreate(0, CRON_OBJ_LADO, OBJ_TEXT, 0, 0, 0);
      ObjectSetInteger(0, CRON_OBJ_LADO, OBJPROP_ANCHOR, ANCHOR_LEFT);
      ObjectSetInteger(0, CRON_OBJ_LADO, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, CRON_OBJ_LADO, OBJPROP_HIDDEN, true);
      ObjectSetInteger(0, CRON_OBJ_LADO, OBJPROP_BACK, false);
     }
   double preco = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   if(preco <= 0.0) preco = iClose(_Symbol, _Period, 0);
   datetime t = abertura + (datetime)(PeriodSeconds(_Period) * MathMax(InpBarrasAfast, 0));

   ObjectSetInteger(0, CRON_OBJ_LADO, OBJPROP_TIME, 0, t);
   ObjectSetDouble(0, CRON_OBJ_LADO, OBJPROP_PRICE, 0, preco);
   ObjectSetString(0, CRON_OBJ_LADO, OBJPROP_TEXT, texto);
   ObjectSetString(0, CRON_OBJ_LADO, OBJPROP_FONT, InpFonte);
   ObjectSetInteger(0, CRON_OBJ_LADO, OBJPROP_FONTSIZE, InpTamFonte);
   ObjectSetInteger(0, CRON_OBJ_LADO, OBJPROP_COLOR, cor);
  }

//+------------------------------------------------------------------+
//| Linha "linha" da lista do canto (0 = primeira)                   |
//+------------------------------------------------------------------+
void DesenharLinhaCanto(const int linha, const int total, const string texto, const color cor)
  {
   string nome = CRON_OBJ_CANTO + IntegerToString(linha);
   if(ObjectFind(0, nome) < 0)
     {
      ObjectCreate(0, nome, OBJ_LABEL, 0, 0, 0);
      ObjectSetInteger(0, nome, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, nome, OBJPROP_HIDDEN, true);
      ObjectSetInteger(0, nome, OBJPROP_BACK, false);
     }
   ENUM_ANCHOR_POINT ancora = ANCHOR_LEFT_UPPER;
   if(InpCanto == CORNER_RIGHT_UPPER) ancora = ANCHOR_RIGHT_UPPER;
   if(InpCanto == CORNER_LEFT_LOWER)  ancora = ANCHOR_LEFT_LOWER;
   if(InpCanto == CORNER_RIGHT_LOWER) ancora = ANCHOR_RIGHT_LOWER;

   // Nos cantos de baixo a lista cresce para cima, mantendo a ordem M1 -> MN1 de cima para baixo.
   bool baixo = (InpCanto == CORNER_LEFT_LOWER || InpCanto == CORNER_RIGHT_LOWER);
   int  pos   = (baixo ? (total - 1 - linha) : linha);

   ObjectSetInteger(0, nome, OBJPROP_CORNER, InpCanto);
   ObjectSetInteger(0, nome, OBJPROP_ANCHOR, ancora);
   ObjectSetInteger(0, nome, OBJPROP_XDISTANCE, InpDistX);
   ObjectSetInteger(0, nome, OBJPROP_YDISTANCE, InpDistY + pos * InpEspacoLinha);
   ObjectSetString(0, nome, OBJPROP_TEXT, texto);
   ObjectSetString(0, nome, OBJPROP_FONT, InpFonte);
   ObjectSetInteger(0, nome, OBJPROP_FONTSIZE, InpTamFonte);
   ObjectSetInteger(0, nome, OBJPROP_COLOR, cor);
  }

void RemoverObjetos()
  {
   ObjectDelete(0, CRON_OBJ_LADO);
   ObjectsDeleteAll(0, CRON_OBJ_CANTO);
   ChartRedraw(0);
  }

//+------------------------------------------------------------------+
//| Script                                                           |
//+------------------------------------------------------------------+
void OnStart()
  {
   int  espera = (InpAtualizarMs > 0 ? InpAtualizarMs : 250);
   bool lado   = (InpPosicao == CRON_AO_LADO || InpPosicao == CRON_AMBOS);
   bool canto  = (InpPosicao == CRON_CANTO   || InpPosicao == CRON_AMBOS);

   MontarListaTF();
   // O TF do gráfico entra no cache de média mesmo se não estiver no canto (texto ao lado da vela).
   bool tfGraficoNaLista = (IndiceTF(_Period) >= 0);
   AdicionarTF(_Period);
   int nCache = ArraySize(g_tfs);
   int n      = (tfGraficoNaLista ? nCache : nCache - 1);   // linhas do canto
   ArrayResize(g_mediaBarra, nCache);
   ArrayResize(g_mediaCorpo, nCache);
   ArrayInitialize(g_mediaBarra, 0);
   ArrayInitialize(g_mediaCorpo, 0.0);

   string lista = "";
   for(int i = 0; i < n; i++) lista += (i > 0 ? "," : "") + NomeTF(g_tfs[i]);
   PrintFormat("[CRON] INIT %s gráfico=%s | posição=%s | info=%s | média=%d velas | TFs=%s | atualização=%d ms",
               _Symbol, NomeTF(_Period), EnumToString(InpPosicao), EnumToString(InpInfo),
               InpMediaVelas, (n > 0 ? lista : "nenhum"), espera);
   if(canto && n == 0)
      Print("[CRON] aviso: nenhum timeframe ligado no menu 3, o canto fica vazio");

   while(!IsStopped())
     {
      datetime agora = TimeTradeServer();
      string   tempo, info;
      color    cor;
      datetime abertura;

      if(lado)
        {
         Cronometro(_Period, agora, tempo, info, cor, abertura);
         if(abertura > 0)
            DesenharLado("<- " + tempo + (info != "" ? "  " + info : ""), cor, abertura);
        }

      if(canto)
        {
         for(int i = 0; i < n; i++)
           {
            Cronometro(g_tfs[i], agora, tempo, info, cor, abertura);
            string marca = (g_tfs[i] == _Period ? "*" : " ");
            DesenharLinhaCanto(i, n, StringFormat("%s%-4s %11s %s", marca, NomeTF(g_tfs[i]), tempo, info), cor);
           }
        }

      ChartRedraw(0);
      Sleep(espera);
     }

   RemoverObjetos();
   Print("[CRON] script removido, objetos apagados");
  }
//+------------------------------------------------------------------+
