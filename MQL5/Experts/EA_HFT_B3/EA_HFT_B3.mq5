//+------------------------------------------------------------------+
//|                                                  EA_HFT_B3.mq5   |
//|                          versão 1.10-B3 (WIN/WDO, sem SL)        |
//| v1.10: sessao em 2 JANELAS de hora do servidor (A 03-06 e B     |
//|        08-11, escolhidas pelos CSV 09-20/out): so cria pendentes |
//|        dentro delas. Nao fecha posicao no fim da janela.         |
//| v1.09: nenhuma saida forcada LIGADA por padrao (SemProgresso,   |
//|        InvalTend, PerdaFlutTot, TempoMax); invalidacao nao fecha|
//|        mais posicao HF_CTR (fechava com 0 s); guarda de         |
//|        AutoTrading desligado (2863 ORDER_FAIL 10027 em 5 h);    |
//|        falhas de ordem logadas 1x/60 s por retcode.             |
//| v1.08: precisão de tendência e menos posição "presa" (análise do |
//|        CSV 09-16/out: 100% das perdas vieram de posições >120 s; |
//|        174/264 entradas ocorreram com lado oposto aberto).       |
//|        - tendência com histerese ER entra/sai e flag "ativa";    |
//|          sem tendência ativa não cria pendentes (SEM_TENDENCIA)  |
//|        - veto de lock: lados opostos abertos => nada novo        |
//|        - saída lógica (não é SL): sem progresso em N s e         |
//|          tendência confirmada contra a posição                   |
//|        - sinal M1 atualizado mesmo com bloqueio ativo            |
//|        - PARAMS e ER/ATR no CSV de eventos                       |
//| v1.07: tendência estável (eficiência de 15 velas M1, com         |
//|        histerese) no lugar da direção de uma vela; CopyRates em  |
//|        ordem de série (sinal/ATR usavam a vela mais antiga);     |
//|        âncora só refeita por mudança de tendência, desvio de     |
//|        ATR ou ausência de pendentes; passo mínimo entre níveis;  |
//|        nível não nasce no preço de posição do mesmo lado.        |
//|        Veto de lado oposto (InpCancelaOposta) inalterado.        |
//| v1.06: risco flutuante, limite por posição, tempo máx., TP/SL    |
//|        verificados, pendentes com expiração, CSV de telemetria.  |
//| ATENÇÃO: o operador NÃO usa Stop Loss. A exposição aberta é      |
//| protegida por limites monetários (posição, total, diário) e      |
//| tempo máximo — não por ordem de stop. Gap/queda de conexão       |
//| podem exceder esses limites.                                     |
//+------------------------------------------------------------------+
#property copyright "EA HFT B3"
#property version   "1.10"
#property strict

#include <Trade\Trade.mqh>
#include <Trade\SymbolInfo.mqh>
#include <LZ/LZB3Eod.mqh>

//--- Inputs ---------------------------------------------------------
input group "=== Geral ==="
input int    InpContratos        = 1;      // QUANTIDADE DE CONTRATOS por ordem (inteiro: 1, 2, 20...)
#define InpLote ((double)InpContratos)
input string InpAllowedSymbols   = "WIN,WDO"; // Prefixos permitidos (virgula): WINZ26, WIN$N, WDOX26...
input long   InpMagico           = 26110205;
input int    InpSlippage         = 30;     // desvio em pontos (WIN 1 pt; WDO 0,001)
input bool   InpPendentesServidor = false; // true = ordens STOP reais no servidor; false = pendentes virtuais (disparo por bid/ask). No tester da Clear a ordem stop real enche no preco do ask/bid, ate 270 pts melhor que o nivel (artefato)
input bool   InpStopsServidor    = false;  // true = TP/SL/trailing como ordens no servidor; false = virtuais (software, por bid/ask). No tester da Clear o TP do servidor dispara falso (last congelado)

input group "=== Grid ==="
input int    InpNfavor           = 3;
input int    InpNcontra          = 2;
input double InpKdist            = 1.0;
input double InpMFavForte        = 0.5;
input double InpMFavFraca        = 0.8;
input double InpMFavMuitoFraca   = 1.0;
input double InpMCtrForte        = 2.0;
input double InpMCtrFraca        = 1.5;
input double InpMCtrMuitoFraca   = 1.2;
input double InpEscFav           = 0.15;
input double InpEscCtr           = 0.20;
input double InpAjusteSpreadBarato = 0.85;
input double InpMultiEstouro     = 1.30;
input double InpMultiRecuo       = 0.70;
input double InpDriftRecenterATR = 1.0;
input double InpPassoMinATR      = 0.30;   // passo mínimo entre níveis do mesmo lado (x ATR mediano); também >= 3x spread

input group "=== Tendência (define fav x ctr) ==="
input int    InpTendJanela       = 15;     // velas M1 fechadas (3..20)
input double InpTendERMin        = 0.35;   // eficiência mínima p/ declarar tendência (ativa a tendência)
input double InpTendERSai        = 0.25;   // abaixo disso a tendência fica inativa (histerese: entre SAI e MIN mantém o estado)
input bool   InpTendExigeAtiva   = true;   // sem tendência ativa não cria pendentes novas (mercado lateral = falso rompimento)

input group "=== RISCO: Anti-Lock (lados opostos) ==="
input bool   InpVetaLock         = true;   // com posições BUY e SELL abertas ao mesmo tempo: cancela pendentes e não cria novas

input group "=== SAIDA LOGICA (nao e Stop Loss) ==="
input bool   InpUsarSemProgresso = false;  // fecha a posição que após N s ainda não está no lucro (descontado o piso)
input int    InpSemProgressoSeg  = 90;     // segundos
input double InpSemProgressoMin  = 0.0;    // lucro mínimo em preço (WIN: pontos; WDO: preço) exigido após N s; abaixo disso fecha
input bool   InpUsarInvalTend    = false;  // fecha posição no prejuízo quando a tendência ativa virou CONTRA ela
input double InpInvalTendPerda   = 0.0;   // prejuízo mínimo em preço p/ acionar (0 = qualquer prejuízo)

input group "=== Score ==="
input double InpScoreForte       = 0.60;
input double InpScoreFraca       = 0.40;

input group "=== PROFIT: Alvo (TP) ==="
input double InpLucroPorOrdem    = 24.0;   // R$ por ordem (alvo minimo; WIN 1 contrato: 24 = 120 pts)
input double InpFTPAltaVol       = 0.4;
input double InpFTPNormVol       = 0.6;
input double InpFTPBaixaVol      = 0.8;

input group "=== PROFIT: Trailing ==="
input double InpTrailAtivPct     = 0.5;
input double InpTrailRecuoPct    = 0.25;
input double InpTrailPisoPreco   = 10.0;   // lucro mínimo travado (preço) — cobre spread+comissão

input group "=== PROFIT: Meta Diaria ==="
input double InpMetaLucroDiaria  = 150.0;  // R$; 0 = desativada. Conta realizado + flutuante

input group "=== RISCO: Perda Diaria ==="
input double InpPerdaMaxDiaria   = 100.0;  // R$; 0 = desativada (sem SL: limite e controle de risco). Conta realizado + flutuante

input group "=== RISCO: Exposicao Aberta (sem SL) ==="
input int    InpMaxPosicoes      = 3;      // máx. posições simultâneas (sem piramidagem além disto)
input bool   InpUsarPerdaPos     = false;  // fecha a posição se o flutuante dela passar do limite
input double InpPerdaPosRS       = 60.0;   // R$ por posição
input bool   InpUsarPerdaFlutTot = false;  // fecha tudo e pausa se o flutuante total passar do limite
input double InpPerdaFlutTotRS  = 150.0;  // R$ total flutuante
input bool   InpUsarTempoMax     = false;  // fecha posição aberta há mais que o limite
input int    InpTempoMaxMin      = 30;     // minutos
input bool   InpCancelaOposta    = true;   // ao encher um lado, cancela pendentes do lado oposto
input int    InpExpiraPendMin    = 15;     // expiração das pendentes (min); 0 = GTC
input bool   InpCancelaPendBloq  = true;   // spread/choque/sessão/pausa cancelam pendentes existentes
input int    InpMaxFalhaTP       = 5;      // tentativas de aplicar TP antes de fechar a posição

input group "=== STOP LOSS (desativado por padrao) ==="
input bool   InpUseStopLoss      = false;
input double InpSLPreco          = 450.0;  // distância do SL em preço (WIN: pontos; WDO: preço), usado só se ativado

input group "=== Filtros ==="
input double InpSpreadMaxPreco   = 15.0;   // spread máximo em preço (WIN: pontos; WDO: preço)
input int    InpTickThrottleMs   = 200;

input group "=== Trava Global ==="
input bool   InpTravaAtiva       = false;
input double InpTravaDDPct       = 5.0;
input int    InpTravaMaxOrdens   = 5;
input int    InpCooldownTravaMin = 15;

input group "=== Telemetria ==="
input bool   InpLogCSV           = true;

input group "=== Sessao (hora do SERVIDOR = Brasilia na Clear) ==="
input bool   InpUsarSessao       = true;   // so cria pendentes dentro da janela (posicao aberta segue ate o TP)
input int    InpSessaoIniHora    = 9;      // inicio: hora (0..23)
input int    InpSessaoIniMin     = 5;      // inicio: minuto (0..59)
input int    InpSessaoFimHora    = 17;     // fim: hora (0..23)
input int    InpSessaoFimMin     = 25;     // fim: minuto (0..59) (fechamento obrigatorio as 17:30)

input group "=== Pausa por choque de volatilidade (ATR, sem calendario) ==="
input bool   InpPausaChoque       = true;
input double InpChoqueATRMult      = 3.0;
input int    InpChoquePausaSeg     = 60;

//--- Estado ---------------------------------------------------------
enum EEstadoGrid { EST_ESTAVEL, EST_ESTOUROU_UP, EST_ESTOUROU_DN, EST_RECUO, EST_PAUSA };

struct SPosInfo
{
   ulong  ticket;
   double tp_dist;
   double preco_open;
   double peak;
   bool   trail_ativo;
   int    falhas_tp;
   double tp_v;   // TP virtual (usado quando InpStopsServidor=false)
   double sl_v;   // SL/trailing virtual
};

CTrade      trade;
CSymbolInfo sym;

double g_ponto, g_tick_size, g_valor_por_ponto;
int    g_digitos;

double g_atr_med = 0, g_atr_atual = 0;

double g_spread_buf[100];
int    g_spread_idx = 0, g_spread_count = 0;
double g_spread_med = 0;

EEstadoGrid g_estado = EST_ESTAVEL;
datetime    g_trava_ate = 0;
datetime    g_choque_pausa_ate = 0;

double   g_score_ultimo = 0;
int      g_dir_ultimo   = 1;
int      g_sinal_recuo  = 0;
double   g_tend_er      = 0;   // eficiência da janela de tendência (0..1)
bool     g_tend_ativa   = false; // true quando ER >= MIN; só volta a false com ER < SAI

datetime g_ultima_vela_m1 = 0;
uint     g_ultimo_check_ms = 0;

datetime g_dia_atual   = 0;
bool     g_meta_batida = false;
double   g_pl_dia      = 0;   // realizado + flutuante
double   g_pl_real     = 0;
double   g_pl_flut     = 0;
int      g_n_pos       = 0;
string   g_csv_eventos = "";
string   g_csv_trades  = "";
string   g_ultimo_bloq = "";
datetime g_ultimo_bloq_cancel = 0;

double      g_anchor_mid    = 0;
double      g_anchor_D_fav  = 0;
double      g_anchor_D_ctr  = 0;
int         g_dir_pendentes = 0;
EEstadoGrid g_estado_pendentes = EST_ESTAVEL;
bool        g_anchor_valido = false;

string  g_diag = "";
SPosInfo g_pos_info[];

//==================================================================//
//                    PAINEL — DESIGN SYSTEM                         //
//==================================================================//
#define PFX   "HFX_"
#define PX     12
#define PY     20
#define PW    300
#define PH    324

// Cores do design system
color CLR_BG      = C'10,16,26';      // fundo principal
color CLR_BG_HDR  = C'16,26,42';      // header
color CLR_ACCENT  = C'0,200,240';     // ciano principal
color CLR_TEXT    = C'228,238,252';   // texto primário
color CLR_MUTED   = C'126,148,180';   // texto secundário
color CLR_GREEN   = C'0,220,140';
color CLR_RED     = C'255,72,96';
color CLR_YELLOW  = C'255,196,60';
color CLR_PURPLE  = C'172,128,255';
color CLR_BORDER  = C'30,46,68';

//+------------------------------------------------------------------+
//| Helpers do painel                                                |
//+------------------------------------------------------------------+
void P_Rect(string name, int x, int y, int w, int h, color bg, color brd)
{
   string n = PFX + name;
   if(ObjectFind(0, n) < 0)
      ObjectCreate(0, n, OBJ_RECTANGLE_LABEL, 0, 0, 0);
   ObjectSetInteger(0, n, OBJPROP_XDISTANCE, x);
   ObjectSetInteger(0, n, OBJPROP_YDISTANCE, y);
   ObjectSetInteger(0, n, OBJPROP_XSIZE, w);
   ObjectSetInteger(0, n, OBJPROP_YSIZE, h);
   ObjectSetInteger(0, n, OBJPROP_BGCOLOR, bg);
   ObjectSetInteger(0, n, OBJPROP_BORDER_TYPE, BORDER_FLAT);
   ObjectSetInteger(0, n, OBJPROP_COLOR, brd);
   ObjectSetInteger(0, n, OBJPROP_WIDTH, 1);
   ObjectSetInteger(0, n, OBJPROP_BACK, false);
   ObjectSetInteger(0, n, OBJPROP_CORNER, CORNER_LEFT_UPPER);
   ObjectSetInteger(0, n, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, n, OBJPROP_HIDDEN, true);
   ObjectSetInteger(0, n, OBJPROP_ZORDER, 100);
}

void P_Lbl(string name, int x, int y, string txt, color clr, int size, string font)
{
   string n = PFX + name;
   if(ObjectFind(0, n) < 0)
      ObjectCreate(0, n, OBJ_LABEL, 0, 0, 0);
   ObjectSetInteger(0, n, OBJPROP_XDISTANCE, x);
   ObjectSetInteger(0, n, OBJPROP_YDISTANCE, y);
   ObjectSetInteger(0, n, OBJPROP_CORNER, CORNER_LEFT_UPPER);
   ObjectSetInteger(0, n, OBJPROP_COLOR, clr);
   ObjectSetInteger(0, n, OBJPROP_FONTSIZE, size);
   ObjectSetString (0, n, OBJPROP_FONT, font);
   ObjectSetString (0, n, OBJPROP_TEXT, txt);
   ObjectSetInteger(0, n, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, n, OBJPROP_HIDDEN, true);
   ObjectSetInteger(0, n, OBJPROP_ZORDER, 110);
}

//+------------------------------------------------------------------+
//| Bloco visual: título de seção                                    |
//+------------------------------------------------------------------+
void P_Section(int y, string title, color accent)
{
   P_Rect("sd_" + title, PX + 14, y + 4, 3, 8, accent, accent);
   P_Lbl ("st_" + title, PX + 24, y + 1, title, CLR_TEXT, 8, "Segoe UI Semibold");
}

//+------------------------------------------------------------------+
//| Linha com dois pares label/valor lado a lado                     |
//+------------------------------------------------------------------+
void P_Row2(int y, string l1, string v1, color c1,
                   string l2, string v2, color c2)
{
   string k = IntegerToString(y);
   P_Lbl("l1_" + k, PX + 18,  y + 1, l1, CLR_MUTED, 8, "Segoe UI");
   P_Lbl("v1_" + k, PX + 96,  y,     v1, c1,        9, "Consolas");
   P_Lbl("l2_" + k, PX + 186, y + 1, l2, CLR_MUTED, 8, "Segoe UI");
   P_Lbl("v2_" + k, PX + 244, y,     v2, c2,        9, "Consolas");
}

//+------------------------------------------------------------------+
//| Cores por estado                                                 |
//+------------------------------------------------------------------+
color EstadoCor(EEstadoGrid e)
{
   switch(e)
   {
      case EST_ESTAVEL:     return CLR_ACCENT;
      case EST_ESTOUROU_UP: return CLR_GREEN;
      case EST_ESTOUROU_DN: return CLR_RED;
      case EST_RECUO:       return CLR_YELLOW;
      case EST_PAUSA:       return CLR_MUTED;
   }
   return CLR_MUTED;
}

color ScoreCor(double s)
{
   if(s >= 0.60) return CLR_GREEN;
   if(s >= 0.40) return CLR_YELLOW;
   return CLR_MUTED;
}

//+------------------------------------------------------------------+
//| Pendentes virtuais: o EA guarda os niveis e envia a mercado       |
//| quando bid/ask cruza (nao depende do "last" do servidor)          |
//+------------------------------------------------------------------+
struct SVPend
{
   ENUM_ORDER_TYPE tipo;
   double          preco;
   string          com;
   datetime        expira;
};
SVPend g_vp[];

int VP_Count() { return ArraySize(g_vp); }

int VP_CountTipo(const ENUM_ORDER_TYPE t)
{
   int c = 0;
   for(int i = 0; i < ArraySize(g_vp); i++) if(g_vp[i].tipo == t) c++;
   return c;
}

void VP_RemoveAt(const int i)
{
   int n = ArraySize(g_vp);
   if(i < 0 || i >= n) return;
   for(int j = i; j < n - 1; j++) g_vp[j] = g_vp[j + 1];
   ArrayResize(g_vp, n - 1);
}

void VP_Clear() { ArrayResize(g_vp, 0); }

bool VP_Add(const ENUM_ORDER_TYPE tipo, const double preco, const string com, const datetime expira)
{
   if(ArraySize(g_vp) >= 64) return false;
   int n = ArraySize(g_vp);
   ArrayResize(g_vp, n + 1);
   g_vp[n].tipo = tipo; g_vp[n].preco = preco; g_vp[n].com = com; g_vp[n].expira = expira;
   return true;
}

// cria a pendente: real (servidor) ou virtual
bool HF_PlaceStop(const ENUM_ORDER_TYPE tipo, const double preco, const ENUM_ORDER_TYPE_TIME tipo_exp,
                  const datetime expira, const string com)
{
   if(InpPendentesServidor)
      return trade.OrderOpen(_Symbol, tipo, InpLote, 0.0, preco, 0.0, 0.0, tipo_exp, expira, com);
   return VP_Add(tipo, preco, com, (tipo_exp == ORDER_TIME_SPECIFIED ? expira : 0));
}

// dispara as pendentes virtuais cujo nivel foi cruzado pelo bid/ask
void VP_Process(const double bid, const double ask)
{
   for(int i = ArraySize(g_vp) - 1; i >= 0; i--)
   {
      if(g_vp[i].expira > 0 && TimeCurrent() >= g_vp[i].expira) { VP_RemoveAt(i); continue; }
      bool buy = (g_vp[i].tipo == ORDER_TYPE_BUY_STOP);
      bool hit = buy ? (ask >= g_vp[i].preco) : (bid <= g_vp[i].preco);
      if(!hit) continue;
      string com = g_vp[i].com; double nivel = g_vp[i].preco;
      bool ok = buy ? trade.Buy(InpLote, _Symbol, 0.0, 0.0, 0.0, com) : trade.Sell(InpLote, _Symbol, 0.0, 0.0, 0.0, com);
      if(ok && (trade.ResultRetcode() == TRADE_RETCODE_DONE || trade.ResultRetcode() == TRADE_RETCODE_PLACED))
      {
         double fill = trade.ResultPrice();
         LogEvento("VP_TRIGGER", trade.ResultOrder(), EnumToString(g_vp[i].tipo), nivel, InpLote,
                   com + " nivel=" + DoubleToString(nivel, 2) + " fill=" + DoubleToString(fill, 2) + " slip=" + DoubleToString(buy ? fill - nivel : nivel - fill, 2));
         VP_RemoveAt(i);
      }
      else if(DeveLogarFalha((int)trade.ResultRetcode()))
         LogEvento("ORDER_FAIL", 0, EnumToString(g_vp[i].tipo), nivel, InpLote, "VP ret=" + IntegerToString(trade.ResultRetcode()));
   }
}

//+------------------------------------------------------------------+
//| Desenha / atualiza o painel                                      |
//+------------------------------------------------------------------+
void P_Draw(double spread_preco)
{
   // Contagens
   int n_ord = 0, n_pos = 0;
   for(int i = 0; i < OrdersTotal(); i++)
   {
      ulong tk = OrderGetTicket(i);
      if(tk == 0) continue;
      if(OrderGetString(ORDER_SYMBOL) != _Symbol) continue;
      if(OrderGetInteger(ORDER_MAGIC) != InpMagico) continue;
      n_ord++;
   }
   n_ord += VP_Count();
   for(int i = 0; i < PositionsTotal(); i++)
   {
      ulong tk = PositionGetTicket(i);
      if(tk == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if(PositionGetInteger(POSITION_MAGIC) != InpMagico) continue;
      n_pos++;
   }

   // ===== Base =====
   P_Rect("bg",  PX, PY, PW, PH, CLR_BG, CLR_BORDER);
   P_Rect("hdr", PX, PY, PW, 36, CLR_BG_HDR, CLR_BG_HDR);
   P_Rect("acc", PX, PY, 3, PH, CLR_ACCENT, CLR_ACCENT);
   P_Rect("hdiv", PX, PY + 36, PW, 1, CLR_BORDER, CLR_BORDER);

   // ===== Header =====
   color sc = EstadoCor(g_estado);
   P_Lbl("title", PX + 16, PY + 8, "HFT B3", CLR_TEXT, 11, "Segoe UI Semibold");
   P_Lbl("ver",   PX + PW - 66, PY + 11, "v1.10", CLR_MUTED, 8, "Consolas");
   // status dot em duas camadas (efeito de glow sutil)
   P_Rect("dot_out", PX + PW - 26, PY + 14, 10, 10, CLR_BG_HDR, sc);
   P_Rect("dot_in",  PX + PW - 24, PY + 16,  6,  6, sc, sc);

   // ===== STATUS =====
   int y = PY + 48;
   P_Section(y, "STATUS", CLR_ACCENT);  y += 22;

   P_Row2(y,
      "Estado", EstadoStr(g_estado), sc,
      "Gate",   (g_diag == "" ? "OK" : g_diag),
                (g_diag == "" ? CLR_GREEN : CLR_YELLOW));
   y += 18;

   P_Row2(y,
      "Score", DoubleToString(g_score_ultimo, 3), ScoreCor(g_score_ultimo),
      "Dir",   (g_dir_ultimo > 0 ? "ALTA" : "BAIXA"),
                (g_dir_ultimo > 0 ? CLR_GREEN : CLR_RED));
   y += 24;

   // ===== MERCADO =====
   P_Section(y, "MERCADO", CLR_PURPLE);  y += 22;

   double vol = VolRelativa();
   P_Row2(y,
      "ATR med", DoubleToString(g_atr_med, 5), CLR_TEXT,
      "Vol rel", DoubleToString(vol, 2),
                 (vol > 1.5 ? CLR_YELLOW : (vol < 0.7 ? CLR_PURPLE : CLR_TEXT)));
   y += 18;

   P_Row2(y,
      "Spread", DoubleToString(spread_preco, 3) + " pts",
                (spread_preco > InpSpreadMaxPreco ? CLR_RED : CLR_GREEN),
      "Max",    DoubleToString(InpSpreadMaxPreco, 2), CLR_MUTED);
   y += 24;

   // ===== GRID =====
   P_Section(y, "GRID", CLR_GREEN);  y += 22;

   P_Row2(y,
      "Ancora", DoubleToString(g_anchor_mid, 2), CLR_TEXT,
      "D fav",  DoubleToString(g_anchor_D_fav, 4), CLR_MUTED);
   y += 18;

   P_Row2(y,
      "D ctr",  DoubleToString(g_anchor_D_ctr, 4), CLR_MUTED,
      "Est gr", EstadoStr(g_estado_pendentes), CLR_TEXT);
   y += 18;

   P_Row2(y,
      "Pend",   IntegerToString(n_ord), CLR_ACCENT,
      "Pos",    IntegerToString(n_pos), (n_pos > 0 ? CLR_YELLOW : CLR_MUTED));
   y += 24;

   // ===== P&L =====
   P_Section(y, "P&L  DIA", CLR_YELLOW);  y += 22;

   color plClr = (g_pl_dia >= 0 ? CLR_GREEN : CLR_RED);
   string plStr = (g_pl_dia >= 0 ? "+" : "") + DoubleToString(g_pl_dia, 2) + " R$";
   string metaStr = (InpMetaLucroDiaria > 0 ? DoubleToString(InpMetaLucroDiaria, 0) : "OFF") + " / " +
                    (InpPerdaMaxDiaria > 0 ? DoubleToString(InpPerdaMaxDiaria, 0) : "OFF");

   P_Row2(y,
      "Total", plStr, plClr,
      "Meta/Perda", metaStr, CLR_MUTED);
   y += 18;

   P_Row2(y,
      "Real", DoubleToString(g_pl_real, 2), (g_pl_real >= 0 ? CLR_GREEN : CLR_RED),
      "Flut", DoubleToString(g_pl_flut, 2), (g_pl_flut >= 0 ? CLR_GREEN : CLR_RED));
}

//+------------------------------------------------------------------+
//| Limpa todos os objetos do painel                                 |
//+------------------------------------------------------------------+
void P_Clear()
{
   ObjectsDeleteAll(0, PFX);
   ChartRedraw();
}

//==================================================================//
//                            CICLO DE VIDA                          //
//==================================================================//
int OnInit()
{
   if(!B3_IsAllowedSymbol(InpAllowedSymbols))
     { Print("[EA_HFT_B3] INIT_FAILED | SYMBOL_NOT_ALLOWED | ", _Symbol, " | allowed=", InpAllowedSymbols); return INIT_FAILED; }
   if(InpContratos < 1) { Print("[EA_HFT_B3] INIT_FAILED | InpContratos < 1"); return INIT_PARAMETERS_INCORRECT; }
   if(SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE) <= 0) { Print("[EA_HFT_B3] INIT_FAILED | INVALID_TICK_SIZE"); return INIT_FAILED; }
   if(AccountInfoInteger(ACCOUNT_MARGIN_MODE) == ACCOUNT_MARGIN_MODE_RETAIL_NETTING)
      Print("[EA_HFT_B3] AVISO | conta NETTING: ordens do mesmo simbolo se fundem numa posicao unica; ",
            "TP por ordem, veto de lock e contagem de posicoes ficam aproximados. Testar em conta hedging.");
   if(!InpUseStopLoss)
      Print("[EA_HFT_B3] AVISO | Sem stop loss: risco aberto (exposicao, gap, margem). Perda diaria R$ ",
            DoubleToString(InpPerdaMaxDiaria, 2), " | contratos=", InpContratos);
   string erro_sessao = ValidaSessao();
   if(erro_sessao != "") { Print("[EA_HFT] ", erro_sessao); return INIT_FAILED; }
   trade.SetExpertMagicNumber(InpMagico);
   trade.SetDeviationInPoints(InpSlippage);
   trade.SetTypeFillingBySymbol(_Symbol);
   trade.SetAsyncMode(false);

   if(!sym.Name(_Symbol)) return INIT_FAILED;
   sym.RefreshRates();

   g_digitos   = (int)SymbolInfoInteger(_Symbol, SYMBOL_DIGITS);
   g_ponto     = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
   g_tick_size = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   if(g_tick_size <= 0) g_tick_size = g_ponto;

   double tick_val = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE);
   if(tick_val <= 0) tick_val = 0.01;
   g_valor_por_ponto = tick_val * (g_ponto / g_tick_size);

   ArrayInitialize(g_spread_buf, 0);
   ArrayResize(g_pos_info, 0);

   AtualizarATR();
   AtualizarSpread((sym.Ask() - sym.Bid()) / g_ponto);

   MqlRates r[];
   int total = CopyRates(_Symbol, PERIOD_M1, 0, 3, r);
   if(total >= 2) g_ultima_vela_m1 = r[total-2].time;

   g_dia_atual = DiaAtual();
   CalcularSinal();

   g_csv_eventos = StringFormat("EA_HFT_B3_eventos_%s_%I64d.csv", _Symbol, InpMagico);
   g_csv_trades  = StringFormat("EA_HFT_B3_trades_%s_%I64d.csv",  _Symbol, InpMagico);

   // Estado de grid não sobrevive a reinício: remove pendentes antigas (âncora perdida)
   FecharPendentes();

   // Remove objetos antigos e desenha painel vazio
   P_Clear();
   P_Draw(sym.Ask() - sym.Bid());

   PrintFormat("EA HFT B3 v1.10 OK |Ponto=%.5f Dig=%d TickVal=%.4f ValPonto=%.4f | ATRmed=%.5f | Score=%.3f Dir=%d",
               g_ponto, g_digitos, tick_val, g_valor_por_ponto,
               g_atr_med, g_score_ultimo, g_dir_ultimo);
   PrintFormat("PARAMS | Lote=%.2f MaxPos=%d PerdaPos=%s/%.2f PerdaFlutTot=%s/%.2f TempoMax=%s/%dmin Meta=%.2f PerdaDia=%.2f SL=%s/%.2f ExpiraPend=%dmin CancelaOposta=%s",
               InpLote, InpMaxPosicoes, (InpUsarPerdaPos ? "ON" : "OFF"), InpPerdaPosRS,
               (InpUsarPerdaFlutTot ? "ON" : "OFF"), InpPerdaFlutTotRS,
               (InpUsarTempoMax ? "ON" : "OFF"), InpTempoMaxMin,
               InpMetaLucroDiaria, InpPerdaMaxDiaria,
               (InpUseStopLoss ? "ON" : "OFF"), InpSLPreco, InpExpiraPendMin,
               (InpCancelaOposta ? "ON" : "OFF"));
   PrintFormat("TENDENCIA | janela=%d ERmin=%.2f PassoMinATR=%.2f DriftATR=%.2f CancelaOposta=%s",
               InpTendJanela, InpTendERMin, InpPassoMinATR, InpDriftRecenterATR,
               (InpCancelaOposta ? "ON" : "OFF"));
   PrintFormat("v1.09 | TendExigeAtiva=%s ERmin=%.2f ERsai=%.2f VetaLock=%s SemProgresso=%s/%ds/%.2f InvalTend=%s/%.2f ativa=%s dir=%d er=%.3f",
               (InpTendExigeAtiva ? "ON" : "OFF"), InpTendERMin, InpTendERSai, (InpVetaLock ? "ON" : "OFF"),
               (InpUsarSemProgresso ? "ON" : "OFF"), InpSemProgressoSeg, InpSemProgressoMin,
               (InpUsarInvalTend ? "ON" : "OFF"), InpInvalTendPerda, (g_tend_ativa ? "S" : "N"), g_dir_ultimo, g_tend_er);
   LogEvento("INIT", 0, "", 0, 0, "v1.10");
   // inputs efetivos no CSV (a análise anterior não conseguia saber se TEMPO_MAX/PERDA_FLUT estavam ligados)
   LogEvento("PARAMS", 0, "", 0, InpLote,
             "lote=" + DoubleToString(InpLote, 2) + " maxpos=" + IntegerToString(InpMaxPosicoes) +
             " perdaPos=" + (InpUsarPerdaPos ? "ON/" : "OFF/") + DoubleToString(InpPerdaPosRS, 2) +
             " flutTot=" + (InpUsarPerdaFlutTot ? "ON/" : "OFF/") + DoubleToString(InpPerdaFlutTotRS, 2) +
             " tempoMax=" + (InpUsarTempoMax ? "ON/" : "OFF/") + IntegerToString(InpTempoMaxMin) +
             " metaDia=" + DoubleToString(InpMetaLucroDiaria, 2) + " perdaDia=" + DoubleToString(InpPerdaMaxDiaria, 2) +
             " SL=" + (InpUseStopLoss ? "ON" : "OFF") + " cancelaOposta=" + (InpCancelaOposta ? "ON" : "OFF") +
             " ERmin=" + DoubleToString(InpTendERMin, 2) + " ERsai=" + DoubleToString(InpTendERSai, 2) +
             " exigeAtiva=" + (InpTendExigeAtiva ? "ON" : "OFF") + " vetaLock=" + (InpVetaLock ? "ON" : "OFF") +
             " semProg=" + (InpUsarSemProgresso ? "ON/" : "OFF/") + IntegerToString(InpSemProgressoSeg) + "s/" + DoubleToString(InpSemProgressoMin, 2) +
             " invalTend=" + (InpUsarInvalTend ? "ON/" : "OFF/") + DoubleToString(InpInvalTendPerda, 2) +
             " sessao=" + JanelasTexto());
   PrintFormat("SESSAO | janelas=%s (hora do servidor; so impede pendentes novas, posicao aberta segue ate o TP)", JanelasTexto());
   return INIT_SUCCEEDED;
}

void OnDeinit(const int reason)
{
   LogEvento("DEINIT", 0, "", 0, 0, "reason=" + IntegerToString(reason));
   P_Clear();
}

//+------------------------------------------------------------------+
//| Telemetria CSV                                                   |
//+------------------------------------------------------------------+
void CsvAppend(string arquivo, string cabecalho, string linha)
{
   if(!InpLogCSV) return;
   int h = FileOpen(arquivo, FILE_READ|FILE_WRITE|FILE_TXT|FILE_ANSI|FILE_SHARE_READ|FILE_SHARE_WRITE);
   if(h == INVALID_HANDLE) return;
   if(FileSize(h) == 0) FileWriteString(h, cabecalho + "\r\n");
   FileSeek(h, 0, SEEK_END);
   FileWriteString(h, linha + "\r\n");
   FileClose(h);
}

// schema v1: time_server;schema;event;ticket;tipo;preco;volume;pl_real;pl_flut;n_pos;bid;ask;detalhe
void LogEvento(string evento, ulong ticket, string tipo, double preco, double vol, string detalhe)
{
   StringReplace(detalhe, ";", ",");
   string linha = StringFormat("%s;1;%s;%I64u;%s;%.2f;%.2f;%.2f;%.2f;%d;%.2f;%.2f;%s",
      TimeToString(TimeCurrent(), TIME_DATE|TIME_SECONDS), evento, ticket, tipo, preco, vol,
      g_pl_real, g_pl_flut, g_n_pos, SymbolInfoDouble(_Symbol, SYMBOL_BID),
      SymbolInfoDouble(_Symbol, SYMBOL_ASK), detalhe);
   CsvAppend(g_csv_eventos,
      "time_server;schema;event;ticket;tipo;preco;volume;pl_real;pl_flut;n_pos;bid;ask;detalhe", linha);
}

// schema v1: time_server;schema;deal;position;tipo;volume;preco;profit;swap;commission;comment;pl_real_dia
void OnTradeTransaction(const MqlTradeTransaction &trans, const MqlTradeRequest &req, const MqlTradeResult &res)
{
   if(trans.type != TRADE_TRANSACTION_DEAL_ADD) return;
   ulong dt = trans.deal;
   if(dt == 0 || !HistoryDealSelect(dt)) return;
   if(HistoryDealGetString(dt, DEAL_SYMBOL) != _Symbol) return;
   if(HistoryDealGetInteger(dt, DEAL_MAGIC) != InpMagico) return;
   long entry = HistoryDealGetInteger(dt, DEAL_ENTRY);
   long tipo  = HistoryDealGetInteger(dt, DEAL_TYPE);
   string ts  = (tipo == DEAL_TYPE_BUY ? "BUY" : (tipo == DEAL_TYPE_SELL ? "SELL" : "OUTRO"));
   string en  = (entry == DEAL_ENTRY_IN ? "IN" : (entry == DEAL_ENTRY_OUT ? "OUT" : "OTHER"));
   string linha = StringFormat("%s;1;%I64u;%I64d;%s_%s;%.2f;%.2f;%.2f;%.2f;%.2f;%s;%.2f",
      TimeToString((datetime)HistoryDealGetInteger(dt, DEAL_TIME), TIME_DATE|TIME_SECONDS),
      dt, HistoryDealGetInteger(dt, DEAL_POSITION_ID), en, ts,
      HistoryDealGetDouble(dt, DEAL_VOLUME), HistoryDealGetDouble(dt, DEAL_PRICE),
      HistoryDealGetDouble(dt, DEAL_PROFIT), HistoryDealGetDouble(dt, DEAL_SWAP),
      HistoryDealGetDouble(dt, DEAL_COMMISSION) + HistoryDealGetDouble(dt, DEAL_FEE),
      HistoryDealGetString(dt, DEAL_COMMENT), g_pl_real);
   StringReplace(linha, "\n", " ");
   CsvAppend(g_csv_trades,
      "time_server;schema;deal;position;tipo;volume;preco;profit;swap;commission;comment;pl_real_dia", linha);
}

//+------------------------------------------------------------------+
datetime DiaAtual()
{
   MqlDateTime dt; TimeToStruct(TimeCurrent(), dt);
   dt.hour = 0; dt.min = 0; dt.sec = 0;
   return StructToTime(dt);
}

// P&L realizado do dia: todos os deals do magic (IN traz comissão em várias corretoras)
double PLRealizadoDia()
{
   if(!HistorySelect(g_dia_atual, TimeCurrent())) return g_pl_real;
   double lucro = 0;
   int total = HistoryDealsTotal();
   for(int i = 0; i < total; i++)
   {
      ulong tk = HistoryDealGetTicket(i);
      if(tk == 0) continue;
      if(HistoryDealGetString(tk, DEAL_SYMBOL) != _Symbol) continue;
      if(HistoryDealGetInteger(tk, DEAL_MAGIC) != InpMagico) continue;
      long tp = HistoryDealGetInteger(tk, DEAL_TYPE);
      if(tp != DEAL_TYPE_BUY && tp != DEAL_TYPE_SELL) continue;
      lucro += HistoryDealGetDouble(tk, DEAL_PROFIT)
             + HistoryDealGetDouble(tk, DEAL_SWAP)
             + HistoryDealGetDouble(tk, DEAL_COMMISSION)
             + HistoryDealGetDouble(tk, DEAL_FEE);
   }
   return lucro;
}

// P&L flutuante das posições do EA; devolve também a contagem
double PLFlutuante(int &n)
{
   double f = 0; n = 0;
   for(int i = 0; i < PositionsTotal(); i++)
   {
      ulong tk = PositionGetTicket(i);
      if(tk == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if(PositionGetInteger(POSITION_MAGIC) != InpMagico) continue;
      f += B3_PosMoney();
      n++;
   }
   return f;
}

int ContaOrdensEA()
{
   int c = 0;
   for(int i = 0; i < OrdersTotal(); i++)
   {
      ulong tk = OrderGetTicket(i);
      if(tk == 0) continue;
      if(OrderGetString(ORDER_SYMBOL) != _Symbol) continue;
      if(OrderGetInteger(ORDER_MAGIC) != InpMagico) continue;
      c++;
   }
   return c + VP_Count();
}

void FecharPosicao(ulong tk, string motivo)
{
   if(!PositionSelectByTicket(tk)) return;
   double fl  = B3_PosMoney();
   double vol = PositionGetDouble(POSITION_VOLUME);
   if(trade.PositionClose(tk))
   {
      PrintFormat("FECHAR POS %I64u: %s | flut=%.2f", tk, motivo, fl);
      LogEvento("CLOSE_" + motivo, tk, "", fl, vol, "ret=" + IntegerToString(trade.ResultRetcode()));
   }
   else
   {
      PrintFormat("FALHA FECHAR POS %I64u (%s) ret=%d %s", tk, motivo, trade.ResultRetcode(), trade.ResultRetcodeDescription());
      LogEvento("CLOSE_FAIL_" + motivo, tk, "", fl, 0, "ret=" + IntegerToString(trade.ResultRetcode()) + " " + trade.ResultRetcodeDescription());
   }
}

// Fecha posições e remove pendentes. Retorna true se não sobrou nada do EA.
// Pode (e deve) ser chamada de novo enquanto houver sobras: não há mais "dispara uma vez".
bool FecharTudo(string motivo)
{
   PrintFormat("FECHAR TUDO: %s | real=%.2f flut=%.2f", motivo, g_pl_real, g_pl_flut);
   LogEvento("FECHAR_TUDO", 0, "", 0, 0, motivo);
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong tk = PositionGetTicket(i);
      if(tk == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if(PositionGetInteger(POSITION_MAGIC) != InpMagico) continue;
      FecharPosicao(tk, "TUDO");
   }
   for(int i = OrdersTotal() - 1; i >= 0; i--)
   {
      ulong tk = OrderGetTicket(i);
      if(tk == 0) continue;
      if(OrderGetString(ORDER_SYMBOL) != _Symbol) continue;
      if(OrderGetInteger(ORDER_MAGIC) != InpMagico) continue;
      if(!trade.OrderDelete(tk))
         PrintFormat("FALHA DELETE ORDEM %I64u ret=%d %s", tk, trade.ResultRetcode(), trade.ResultRetcodeDescription());
   }
   VP_Clear();
   ArrayResize(g_pos_info, 0);
   g_anchor_valido = false;
   int n = 0;
   PLFlutuante(n);
   return (n == 0 && ContaOrdensEA() == 0);
}

// true se há posição BUY e posição SELL abertas ao mesmo tempo (lock)
bool TemLock()
{
   int nb = 0, ns = 0;
   for(int i = 0; i < PositionsTotal(); i++)
   {
      ulong tk = PositionGetTicket(i);
      if(tk == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if(PositionGetInteger(POSITION_MAGIC) != InpMagico) continue;
      if(PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY) nb++; else ns++;
   }
   return (nb > 0 && ns > 0);
}

// Emergência por posição: perda flutuante, tempo máximo, saídas lógicas. Roda a cada tick.
void VerificarRiscoPosicoes()
{
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong tk = PositionGetTicket(i);
      if(tk == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if(PositionGetInteger(POSITION_MAGIC) != InpMagico) continue;
      double fl = B3_PosMoney();
      if(InpUsarPerdaPos && InpPerdaPosRS > 0 && fl <= -InpPerdaPosRS)
      { FecharPosicao(tk, "PERDA_POS"); continue; }

      // Saídas lógicas v1.08 (market close do EA, não ordem de stop). Lucro em preço
      // pelo preço de saída real: BUY sai no bid, SELL sai no ask.
      if(InpUsarSemProgresso || InpUsarInvalTend)
      {
         bool   eh_buy   = (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY);
         double p_open   = PositionGetDouble(POSITION_PRICE_OPEN);
         double lucro_p  = eh_buy ? (SymbolInfoDouble(_Symbol, SYMBOL_BID) - p_open)
                                  : (p_open - SymbolInfoDouble(_Symbol, SYMBOL_ASK));
         datetime t_pos  = (datetime)PositionGetInteger(POSITION_TIME);
         long idade      = (long)(TimeCurrent() - t_pos);

         // tese invalidada: tendência ativa virou contra a posição e ela está no prejuízo
         if(InpUsarInvalTend && g_tend_ativa && lucro_p < 0 && -lucro_p >= InpInvalTendPerda &&
            StringFind(PositionGetString(POSITION_COMMENT), "HF_CTR") != 0 &&      // CTR nasce contra a tendencia
            ((eh_buy && g_dir_ultimo < 0) || (!eh_buy && g_dir_ultimo > 0)))
         { FecharPosicao(tk, "INVAL_TEND"); continue; }

         // sem progresso: passado N s a posição não chegou ao lucro mínimo (100% das perdas do CSV
         // vieram de posições que passaram de 120 s sem sair)
         if(InpUsarSemProgresso && InpSemProgressoSeg > 0 && idade >= InpSemProgressoSeg &&
            lucro_p < InpSemProgressoMin)
         { FecharPosicao(tk, "SEM_PROGRESSO"); continue; }
      }
      if(InpUsarTempoMax && InpTempoMaxMin > 0)
      {
         datetime t = (datetime)PositionGetInteger(POSITION_TIME);
         if(TimeCurrent() - t >= InpTempoMaxMin * 60)
            FecharPosicao(tk, "TEMPO_MAX");
      }
   }
}

void FecharPendentes()
{
   VP_Clear();
   for(int i = OrdersTotal() - 1; i >= 0; i--)
   {
      ulong tk = OrderGetTicket(i);
      if(tk == 0) continue;
      if(OrderGetString(ORDER_SYMBOL) != _Symbol) continue;
      if(OrderGetInteger(ORDER_MAGIC) != InpMagico) continue;
      ENUM_ORDER_TYPE ot = (ENUM_ORDER_TYPE)OrderGetInteger(ORDER_TYPE);
      if(ot != ORDER_TYPE_BUY_STOP && ot != ORDER_TYPE_SELL_STOP) continue;
      trade.OrderDelete(tk);
   }
}


//+------------------------------------------------------------------+
//| B3: simbolo permitido e preco no tick size                        |
//+------------------------------------------------------------------+
bool B3_IsAllowedSymbol(const string allowed)
  {
   string list[];
   int n = StringSplit(allowed, ',', list);

   for(int i = 0; i < n; i++)
     {
      string p = list[i];
      StringTrimLeft(p);
      StringTrimRight(p);

      if(p != "" && StringFind(_Symbol, p) == 0)
         return true;
     }

   return false;
  }

double B3_NormTick(const double price)
  {
   double tk = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);

   if(tk <= 0)
      return NormalizeDouble(price, _Digits);

   return NormalizeDouble(MathRound(price / tk) * tk, _Digits);
  }

//--- lucro monetario realizavel da posicao selecionada (bid/ask, tick size): POSITION_PROFIT e
//--- invalido no tester da Clear (preco "last" congelado)
double B3_PosMoney()
  {
   double tk  = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   double tv  = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE);
   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   if(tk <= 0 || tv <= 0 || bid <= 0 || ask <= 0)
      return PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP);
   bool   buy = (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY);
   double d   = buy ? (bid - PositionGetDouble(POSITION_PRICE_OPEN)) : (PositionGetDouble(POSITION_PRICE_OPEN) - ask);
   return d / tk * tv * PositionGetDouble(POSITION_VOLUME) + PositionGetDouble(POSITION_SWAP);
  }

//+------------------------------------------------------------------+
void OnTick()
{
   if(LZEod_Tick(InpMagico, InpMagico, InpSlippage)) { VP_Clear(); return; }   // fechamento do dia (B3)
   sym.RefreshRates();
   double bid = sym.Bid();
   double ask = sym.Ask();
   if(bid <= 0 || ask <= 0) return;
   VP_Process(bid, ask);   // pendentes virtuais (bid/ask)

   double mid           = (bid + ask) * 0.5;
   double spread_pontos = (ask - bid) / g_ponto;
   double spread_preco  = ask - bid;

   AtualizarSpread(spread_pontos);
   AtualizarATR();

   ProcessarOrdensAbertas(bid, ask);
   VerificarRiscoPosicoes();

   uint agora = GetTickCount();
   if(agora - g_ultimo_check_ms < (uint)InpTickThrottleMs)
   {
      P_Draw(spread_preco);
      return;
   }
   g_ultimo_check_ms = agora;

   datetime hoje = DiaAtual();
   if(hoje != g_dia_atual) { g_dia_atual = hoje; g_meta_batida = false; }
   g_pl_real = PLRealizadoDia();
   g_pl_flut = PLFlutuante(g_n_pos);
   g_pl_dia  = g_pl_real + g_pl_flut;

   // v1.08: o sinal/tendência é atualizado a cada vela mesmo com bloqueio ativo
   // (antes só no ramo desbloqueado; com SEM_TENDENCIA isso travaria o desbloqueio)
   if(DetectarNovaVela()) CalcularSinal();

   string motivo = "";

   // Metas diárias consideram realizado + flutuante; enquanto sobrar posição/ordem, tenta fechar de novo
   if(g_meta_batida)
   {
      if(g_n_pos > 0 || ContaOrdensEA() > 0) FecharTudo("RETRY_META_DIA");
      motivo = (g_pl_dia >= 0 ? "META_LUCRO_BATIDA" : "META_PERDA_BATIDA");
   }
   else if(InpMetaLucroDiaria > 0 && g_pl_dia >= InpMetaLucroDiaria)
   {
      g_meta_batida = true;
      FecharTudo("META_LUCRO " + DoubleToString(g_pl_dia, 2));
      motivo = "META_LUCRO_BATIDA";
   }
   else if(InpPerdaMaxDiaria > 0 && g_pl_dia <= -InpPerdaMaxDiaria)
   {
      g_meta_batida = true;
      FecharTudo("META_PERDA " + DoubleToString(g_pl_dia, 2));
      motivo = "META_PERDA_BATIDA";
   }

   // Flutuante total: fecha tudo e pausa (cooldown), sem esperar o fechamento das posições
   if(motivo == "" && InpUsarPerdaFlutTot && InpPerdaFlutTotRS > 0 && g_pl_flut <= -InpPerdaFlutTotRS)
   {
      FecharTudo("PERDA_FLUT_TOTAL " + DoubleToString(g_pl_flut, 2));
      g_estado = EST_PAUSA;
      g_trava_ate = TimeCurrent() + InpCooldownTravaMin * 60;
      motivo = "PERDA_FLUT_TOTAL";
   }

   if(motivo == "" && g_estado == EST_PAUSA && TimeCurrent() < g_trava_ate) motivo = "COOLDOWN_RISCO";
   if(motivo == "" && InpUsarSessao && !PassouFiltroSessao()) motivo = "FORA_SESSAO";
   if(motivo == "" && InpTravaAtiva && TimeCurrent() < g_trava_ate)
   { g_estado = EST_PAUSA; motivo = "TRAVA_ATIVA"; }
   if(motivo == "" && (!TerminalInfoInteger(TERMINAL_TRADE_ALLOWED) || !MQLInfoInteger(MQL_TRADE_ALLOWED)))
      motivo = "AUTOTRADING_OFF";
   if(motivo == "" && !PassouFiltroNews()) motivo = "NEWS_PAUSA";
   if(motivo == "" && spread_preco > InpSpreadMaxPreco) motivo = "SPREAD_ALTO";
   if(motivo == "" && g_n_pos >= InpMaxPosicoes) motivo = "MAX_POSICOES";
   if(motivo == "" && InpTendExigeAtiva && !g_tend_ativa) motivo = "SEM_TENDENCIA";
   if(motivo == "" && InpVetaLock && TemLock()) motivo = "LOCK_LADOS_OPOSTOS";

   if(motivo == "")
   {
      AtualizarEstadoGrid();
      if(g_estado == EST_PAUSA) motivo = "ESTADO_PAUSA";
      else
      {
         if(InpCancelaOposta) CancelarPendentesOpostas();
         GerenciarPendentes(mid, spread_pontos);
      }
   }
   else if(InpCancelaPendBloq && !g_meta_batida && ContaOrdensEA() > 0)
   {
      // bloqueio ativo: pendentes já posicionadas não podem ficar expostas a spread/news/pausa
      FecharPendentes();
      g_anchor_valido = false;
   }

   if(motivo != g_ultimo_bloq)
   {
      if(motivo != "") LogEvento("BLOQUEIO", 0, "", 0, 0, motivo);
      else             LogEvento("DESBLOQUEIO", 0, "", 0, 0, g_ultimo_bloq);
      g_ultimo_bloq = motivo;
   }

   g_diag = motivo;
   P_Draw(spread_preco);
}

//+------------------------------------------------------------------+
//| Se há posição aberta, cancela pendentes do sentido oposto        |
//+------------------------------------------------------------------+
void CancelarPendentesOpostas()
{
   int n_buy = 0, n_sell = 0;
   for(int i = 0; i < PositionsTotal(); i++)
   {
      ulong tk = PositionGetTicket(i);
      if(tk == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if(PositionGetInteger(POSITION_MAGIC) != InpMagico) continue;
      if(PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY) n_buy++; else n_sell++;
   }
   if(n_buy == 0 && n_sell == 0) return;
   for(int i = ArraySize(g_vp) - 1; i >= 0; i--)   // pendentes virtuais
   {
      ENUM_ORDER_TYPE ot = g_vp[i].tipo;
      if(InpVetaLock && n_buy > 0 && n_sell > 0)
      { LogEvento("CANCEL_LOCK", 0, EnumToString(ot), g_vp[i].preco, 0, "lados opostos abertos (virtual)"); VP_RemoveAt(i); continue; }
      bool cancela_v = (ot == ORDER_TYPE_SELL_STOP && n_buy > 0 && n_sell == 0) ||
                       (ot == ORDER_TYPE_BUY_STOP  && n_sell > 0 && n_buy == 0);
      if(cancela_v) { LogEvento("CANCEL_OPOSTA", 0, EnumToString(ot), g_vp[i].preco, 0, "lado oposto da posicao (virtual)"); VP_RemoveAt(i); }
   }
   for(int i = OrdersTotal() - 1; i >= 0; i--)
   {
      ulong tk = OrderGetTicket(i);
      if(tk == 0) continue;
      if(OrderGetString(ORDER_SYMBOL) != _Symbol) continue;
      if(OrderGetInteger(ORDER_MAGIC) != InpMagico) continue;
      ENUM_ORDER_TYPE ot = (ENUM_ORDER_TYPE)OrderGetInteger(ORDER_TYPE);
      if(InpVetaLock && n_buy > 0 && n_sell > 0 &&
         (ot == ORDER_TYPE_BUY_STOP || ot == ORDER_TYPE_SELL_STOP))
      {
         if(trade.OrderDelete(tk))
            LogEvento("CANCEL_LOCK", tk, EnumToString(ot), 0, 0, "lados opostos abertos");
         continue;
      }
      bool cancela = (ot == ORDER_TYPE_SELL_STOP && n_buy > 0 && n_sell == 0) ||
                     (ot == ORDER_TYPE_BUY_STOP  && n_sell > 0 && n_buy == 0);
      if(cancela && trade.OrderDelete(tk))
         LogEvento("CANCEL_OPOSTA", tk, EnumToString(ot), 0, 0, "lado oposto da posicao");
   }
}

//+------------------------------------------------------------------+
void AtualizarSpread(double sp)
{
   g_spread_buf[g_spread_idx] = sp;
   g_spread_idx = (g_spread_idx + 1) % 100;
   if(g_spread_count < 100) g_spread_count++;
   double soma = 0;
   for(int i = 0; i < g_spread_count; i++) soma += g_spread_buf[i];
   g_spread_med = (g_spread_count > 0) ? soma / g_spread_count : sp;
}

void AtualizarATR()
{
   MqlRates r[];
   ArraySetAsSeries(r, true);   // r[0] = última vela fechada, r[i+1] = anterior
   int n = CopyRates(_Symbol, PERIOD_M1, 1, 25, r);
   if(n < 21) return;
   double buf[20];
   for(int i = 0; i < 20; i++)
   {
      double tr = MathMax(r[i].high - r[i].low,
                  MathMax(MathAbs(r[i].high - r[i+1].close),
                          MathAbs(r[i].low  - r[i+1].close)));
      buf[i] = tr;
   }
   g_atr_atual = buf[0];
   ArraySort(buf);
   g_atr_med = (buf[9] + buf[10]) * 0.5;
}

double VolRelativa()
{
   if(g_atr_med <= 0) return 1.0;
   return g_atr_atual / g_atr_med;
}

bool DetectarNovaVela()
{
   MqlRates r[];
   int n = CopyRates(_Symbol, PERIOD_M1, 0, 3, r);
   if(n < 2) return false;
   datetime t = r[n-2].time;
   if(t != g_ultima_vela_m1) { g_ultima_vela_m1 = t; return true; }
   return false;
}

void CalcularSinal()
{
   MqlRates r[];
   ArraySetAsSeries(r, true);   // r[0] = última vela fechada, r[k] = k velas atrás
   int n = CopyRates(_Symbol, PERIOD_M1, 1, 22, r);
   if(n < 21) { g_sinal_recuo = 0; return; }

   double O = r[0].open, H = r[0].high, L = r[0].low, C = r[0].close;
   long   V = r[0].tick_volume;
   double range = H - L;
   if(range <= 0) { g_sinal_recuo = 0; return; }

   double body  = MathAbs(C - O);
   double ratio = body / range;

   double soma = 0;
   for(int k = 1; k <= 20; k++) soma += (double)r[k].tick_volume;
   double Vmed = soma / 20.0;

   double comp_ratio = ratio;
   double comp_body  = MathMin(body / MathMax(g_atr_med, g_ponto), 1.5) / 1.5;
   double comp_vol   = MathMin((double)V / MathMax(Vmed, 1.0), 2.0) / 2.0;
   double comp_dir   = ratio;
   g_score_ultimo = 0.40*comp_ratio + 0.30*comp_body + 0.20*comp_vol + 0.10*comp_dir;

   // Tendência: eficiência (Kaufman) dos fechamentos das últimas N velas fechadas.
   // Só declara tendência com ER >= InpTendERMin; abaixo disso mantém a anterior (histerese).
   int    jan   = MathMax(3, MathMin(InpTendJanela, 20));
   double liq   = r[0].close - r[jan].close;
   double passo = 0;
   for(int i = 0; i < jan; i++) passo += MathAbs(r[i].close - r[i+1].close);
   g_tend_er = (passo > 0) ? MathAbs(liq) / passo : 0.0;

   // v1.08: no primeiro cálculo adota a direção real (antes ficava em ALTA por padrão até o ER liberar)
   static bool primeira = true;
   if(primeira)
   {
      if(liq != 0.0) g_dir_ultimo = (liq > 0 ? 1 : -1);
      primeira = false;
   }

   bool ativa_ant = g_tend_ativa;
   if(g_tend_er >= InpTendERMin && liq != 0.0)
   {
      int nova = (liq > 0 ? 1 : -1);
      if(nova != g_dir_ultimo)
         LogEvento("TENDENCIA", 0, (nova > 0 ? "ALTA" : "BAIXA"), r[0].close, 0,
                   "er=" + DoubleToString(g_tend_er, 3) + " liq=" + DoubleToString(liq, 2) +
                   " anterior=" + IntegerToString(g_dir_ultimo));
      g_dir_ultimo = nova;
      g_tend_ativa = true;
   }
   else if(g_tend_er < InpTendERSai)
      g_tend_ativa = false;      // entre SAI e MIN mantém o estado (histerese)
   if(g_tend_ativa != ativa_ant)
      LogEvento("TEND_ATIVA", 0, (g_tend_ativa ? "ON" : "OFF"), r[0].close, 0,
                "er=" + DoubleToString(g_tend_er, 3) + " dir=" + IntegerToString(g_dir_ultimo));

   g_sinal_recuo = 0;
   double upper = H - MathMax(O, C);
   double lower = MathMin(O, C) - L;
   if(range > 1.5 * g_atr_med)
   {
      if(lower > 0.5 * range) g_sinal_recuo = 1;
      if(upper > 0.5 * range) g_sinal_recuo = -1;
   }
}

//--- minuto do dia em [ini, fim); ini > fim cruza a meia-noite; ini == fim = janela vazia
bool MinutoNaJanela(const int m, const int ini, const int fim)
{
   if(ini == fim) return false;
   if(ini < fim) return (m >= ini && m < fim);
   return (m >= ini || m < fim);
}

bool PassouFiltroSessao()
{
   if(LZEod_NoNewEntries()) return false;   // sem novas entradas perto do fechamento
   if(!InpUsarSessao) return true;
   MqlDateTime dt; TimeToStruct(TimeCurrent(), dt);
   return MinutoNaJanela(dt.hour * 60 + dt.min, InpSessaoIniHora * 60 + InpSessaoIniMin, InpSessaoFimHora * 60 + InpSessaoFimMin);
}

//--- texto da janela para log
string JanelasTexto()
{
   if(!InpUsarSessao) return "OFF";
   return StringFormat("%02d:%02d-%02d:%02d servidor", InpSessaoIniHora, InpSessaoIniMin, InpSessaoFimHora, InpSessaoFimMin);
}

//--- valida a janela; "" = ok
string ValidaSessao()
{
   if(!InpUsarSessao) return "";
   if(InpSessaoIniHora < 0 || InpSessaoIniHora > 23 || InpSessaoFimHora < 0 || InpSessaoFimHora > 23 ||
      InpSessaoIniMin < 0 || InpSessaoIniMin > 59 || InpSessaoFimMin < 0 || InpSessaoFimMin > 59)
      return "janela: horas 0..23 e minutos 0..59";
   if(InpSessaoIniHora * 60 + InpSessaoIniMin == InpSessaoFimHora * 60 + InpSessaoFimMin)
      return "janela: inicio igual ao fim";
   return "";
}

bool PassouFiltroNews()
{
   if(!InpPausaChoque) return true;
   if(TimeCurrent() < g_choque_pausa_ate) return false;
   if(g_atr_med > 0 && g_atr_atual > InpChoqueATRMult * g_atr_med)
   { g_choque_pausa_ate = TimeCurrent() + InpChoquePausaSeg; return false; }
   return true;
}

void AtualizarEstadoGrid()
{
   if(g_estado == EST_PAUSA)
   {
      if(!InpTravaAtiva || TimeCurrent() >= g_trava_ate) g_estado = EST_ESTAVEL;
      else return;
   }
   if(g_sinal_recuo != 0) { g_estado = EST_RECUO; return; }

   for(int i = 0; i < PositionsTotal(); i++)
   {
      ulong tk = PositionGetTicket(i);
      if(tk == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if(PositionGetInteger(POSITION_MAGIC) != InpMagico) continue;
      datetime t = (datetime)PositionGetInteger(POSITION_TIME);
      if(TimeCurrent() - t < 60)
      {
         ENUM_POSITION_TYPE pt = (ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE);
         if(pt == POSITION_TYPE_BUY)  { g_estado = EST_ESTOUROU_UP; return; }
         if(pt == POSITION_TYPE_SELL) { g_estado = EST_ESTOUROU_DN; return; }
      }
   }
   g_estado = EST_ESTAVEL;
}

double StopsLevelPrice()
{
   long pts = SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL);
   return (double)pts * g_ponto;
}

double NormalizarPreco(double p)
{
   double ts = g_tick_size;
   if(ts <= 0) ts = g_ponto;
   return NormalizeDouble(MathRound(p / ts) * ts, g_digitos);
}

//+------------------------------------------------------------------+
//| true se já existe posição do mesmo lado do stop a menos de        |
//| 'passo' do preço do nível (evita empilhar no mesmo preço)         |
//+------------------------------------------------------------------+
bool NivelPertoDePosicao(ENUM_ORDER_TYPE tipo_stop, double preco, double passo)
{
   ENUM_POSITION_TYPE lado = (tipo_stop == ORDER_TYPE_BUY_STOP) ? POSITION_TYPE_BUY : POSITION_TYPE_SELL;
   for(int i = 0; i < PositionsTotal(); i++)
   {
      ulong tk = PositionGetTicket(i);
      if(tk == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if(PositionGetInteger(POSITION_MAGIC) != InpMagico) continue;
      if((ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE) != lado) continue;
      if(MathAbs(preco - PositionGetDouble(POSITION_PRICE_OPEN)) < passo) return true;
   }
   return false;
}

//+------------------------------------------------------------------+
//| Falhas de ordem: registra 1x por 60 s por retcode (antes: ate     |
//| 570 linhas/min com AutoTrading desligado)                         |
//+------------------------------------------------------------------+
datetime g_falha_log_t = 0;
int      g_falha_log_ret = 0;
bool DeveLogarFalha(const int ret)
{
   datetime n = TimeCurrent();
   if(ret == g_falha_log_ret && n - g_falha_log_t < 60) return false;
   g_falha_log_ret = ret; g_falha_log_t = n;
   return true;
}

//+------------------------------------------------------------------+
//| Grid ancorado                                                    |
//+------------------------------------------------------------------+
void GerenciarPendentes(double mid, double spread_pontos)
{
   if(g_atr_med <= 0) return;

   double m_fav, m_ctr;
   if(g_score_ultimo >= InpScoreForte)      { m_fav = InpMFavForte;      m_ctr = InpMCtrForte; }
   else if(g_score_ultimo >= InpScoreFraca) { m_fav = InpMFavFraca;      m_ctr = InpMCtrFraca; }
   else                                     { m_fav = InpMFavMuitoFraca; m_ctr = InpMCtrMuitoFraca; }

   double ajuste = 1.0;
   if(g_spread_med > 0 && spread_pontos < g_spread_med * 0.8) ajuste = InpAjusteSpreadBarato;

   double mult_ctr_estado = 1.0;
   if(g_estado == EST_ESTOUROU_UP || g_estado == EST_ESTOUROU_DN) mult_ctr_estado = InpMultiEstouro;
   else if(g_estado == EST_RECUO)                                  mult_ctr_estado = InpMultiRecuo;

   double D_fav = g_atr_med * InpKdist * m_fav * ajuste;
   double D_ctr = g_atr_med * InpKdist * m_ctr * ajuste * mult_ctr_estado;

   double d_min = MathMax(3 * (sym.Ask() - sym.Bid()), 5 * g_ponto);
   if(D_fav < d_min) D_fav = d_min;
   if(D_ctr < d_min) D_ctr = d_min;

   bool reancorar = false;
   if(!g_anchor_valido)                                       reancorar = true;
   if(g_dir_ultimo != g_dir_pendentes)                        reancorar = true;   // mudança de tendência
   // v1.07: mudança de estado (ESTOUROU/RECUO) não refaz mais a âncora; só tendência, desvio ou âncora inválida
   if(g_anchor_valido && g_atr_med > 0 &&
      MathAbs(mid - g_anchor_mid) > InpDriftRecenterATR * g_atr_med)
                                                              reancorar = true;

   if(reancorar)
   {
      FecharPendentes();
      g_anchor_mid       = mid;
      g_anchor_D_fav     = D_fav;
      g_anchor_D_ctr     = D_ctr;
      g_dir_pendentes    = g_dir_ultimo;
      g_estado_pendentes = g_estado;
      g_anchor_valido    = true;
   }

   ENUM_ORDER_TYPE tipo_fav, tipo_ctr;
   if(g_dir_ultimo >= 0) { tipo_fav = ORDER_TYPE_BUY_STOP;  tipo_ctr = ORDER_TYPE_SELL_STOP; }
   else                  { tipo_fav = ORDER_TYPE_SELL_STOP; tipo_ctr = ORDER_TYPE_BUY_STOP;  }

   int n_bs = 0, n_ss = 0, n_pb = 0, n_ps = 0;
   for(int i = 0; i < OrdersTotal(); i++)
   {
      ulong tk = OrderGetTicket(i);
      if(tk == 0) continue;
      if(OrderGetString(ORDER_SYMBOL) != _Symbol) continue;
      if(OrderGetInteger(ORDER_MAGIC) != InpMagico) continue;
      ENUM_ORDER_TYPE ot = (ENUM_ORDER_TYPE)OrderGetInteger(ORDER_TYPE);
      if(ot == ORDER_TYPE_BUY_STOP)  n_bs++;
      if(ot == ORDER_TYPE_SELL_STOP) n_ss++;
   }
   n_bs += VP_CountTipo(ORDER_TYPE_BUY_STOP);
   n_ss += VP_CountTipo(ORDER_TYPE_SELL_STOP);
   for(int i = 0; i < PositionsTotal(); i++)
   {
      ulong tk = PositionGetTicket(i);
      if(tk == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if(PositionGetInteger(POSITION_MAGIC) != InpMagico) continue;
      ENUM_POSITION_TYPE pt = (ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE);
      if(pt == POSITION_TYPE_BUY)  n_pb++;
      if(pt == POSITION_TYPE_SELL) n_ps++;
   }

   // com posição aberta só de um sentido, não recria pendentes do sentido oposto
   // (antes cada ciclo cancelava e recriava o lado oposto: milhares de ordens/hora)
   bool veta_buy_stop  = (InpCancelaOposta && n_ps > 0 && n_pb == 0);
   bool veta_sell_stop = (InpCancelaOposta && n_pb > 0 && n_ps == 0);

   int exist_fav =(tipo_fav == ORDER_TYPE_BUY_STOP) ? (n_bs + n_pb) : (n_ss + n_ps);
   int exist_ctr = (tipo_ctr == ORDER_TYPE_BUY_STOP) ? (n_bs + n_pb) : (n_ss + n_ps);

   double min_d = StopsLevelPrice();
   if(min_d <= 0) min_d = 2 * g_tick_size;

   datetime expira = (InpExpiraPendMin > 0) ? TimeCurrent() + InpExpiraPendMin * 60 : 0;
   ENUM_ORDER_TYPE_TIME tipo_exp = (InpExpiraPendMin > 0) ? ORDER_TIME_SPECIFIED : ORDER_TIME_GTC;
   int lim_fav = MathMin(InpNfavor,  InpMaxPosicoes);
   int lim_ctr = MathMin(InpNcontra, InpMaxPosicoes);

   // passo mínimo entre níveis: nunca menos que InpPassoMinATR x ATR nem 3x spread
   double passo_min = MathMax(InpPassoMinATR * g_atr_med, 3 * (sym.Ask() - sym.Bid()));

   for(int k = exist_fav; k < lim_fav; k++)
   {
      if(tipo_fav == ORDER_TYPE_BUY_STOP ? veta_buy_stop : veta_sell_stop) break;
      double dist  = g_anchor_D_fav + k * MathMax(g_anchor_D_fav * InpEscFav, passo_min);
      double preco = (tipo_fav == ORDER_TYPE_BUY_STOP) ? g_anchor_mid + dist
                                                       : g_anchor_mid - dist;
      if(tipo_fav == ORDER_TYPE_BUY_STOP  && preco < sym.Ask() + min_d) continue;
      if(tipo_fav == ORDER_TYPE_SELL_STOP && preco > sym.Bid() - min_d) continue;
      preco = NormalizarPreco(preco);
      if(NivelPertoDePosicao(tipo_fav, preco, passo_min)) continue;

      if(!HF_PlaceStop(tipo_fav, preco, tipo_exp, expira, "HF_FAV_" + IntegerToString(k+1)))
      {
         if(DeveLogarFalha((int)trade.ResultRetcode()))
         {
            PrintFormat("Falha FAV k=%d preco=%.5f ret=%d %s",
                        k, preco, trade.ResultRetcode(), trade.ResultRetcodeDescription());
            LogEvento("ORDER_FAIL", 0, EnumToString(tipo_fav), preco, InpLote,
                      "FAV k=" + IntegerToString(k) + " ret=" + IntegerToString(trade.ResultRetcode()));
         }
      }
      else
         LogEvento("ORDER_SENT", trade.ResultOrder(), EnumToString(tipo_fav), preco, InpLote,
                   "FAV k=" + IntegerToString(k) + " ancora=" + DoubleToString(g_anchor_mid, 2));
   }

   for(int k = exist_ctr; k < lim_ctr; k++)
   {
      if(tipo_ctr == ORDER_TYPE_BUY_STOP ? veta_buy_stop : veta_sell_stop) break;
      double dist  = g_anchor_D_ctr + k * MathMax(g_anchor_D_ctr * InpEscCtr, passo_min);
      double preco = (tipo_ctr == ORDER_TYPE_BUY_STOP) ? g_anchor_mid + dist
                                                       : g_anchor_mid - dist;
      if(tipo_ctr == ORDER_TYPE_BUY_STOP  && preco < sym.Ask() + min_d) continue;
      if(tipo_ctr == ORDER_TYPE_SELL_STOP && preco > sym.Bid() - min_d) continue;
      preco = NormalizarPreco(preco);
      if(NivelPertoDePosicao(tipo_ctr, preco, passo_min)) continue;

      if(!HF_PlaceStop(tipo_ctr, preco, tipo_exp, expira, "HF_CTR_" + IntegerToString(k+1)))
      {
         if(DeveLogarFalha((int)trade.ResultRetcode()))
         {
            PrintFormat("Falha CTR k=%d preco=%.5f ret=%d %s",
                        k, preco, trade.ResultRetcode(), trade.ResultRetcodeDescription());
            LogEvento("ORDER_FAIL", 0, EnumToString(tipo_ctr), preco, InpLote,
                      "CTR k=" + IntegerToString(k) + " ret=" + IntegerToString(trade.ResultRetcode()));
         }
      }
      else
         LogEvento("ORDER_SENT", trade.ResultOrder(), EnumToString(tipo_ctr), preco, InpLote,
                   "CTR k=" + IntegerToString(k) + " ancora=" + DoubleToString(g_anchor_mid, 2));
   }
}

//+------------------------------------------------------------------+
void ProcessarOrdensAbertas(double bid, double ask)
{
   SincronizarPosicoes();

   for(int i = 0; i < ArraySize(g_pos_info); i++)
   {
      ulong tk = g_pos_info[i].ticket;
      if(!PositionSelectByTicket(tk)) continue;

      ENUM_POSITION_TYPE pt = (ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE);
      double preco_open = PositionGetDouble(POSITION_PRICE_OPEN);
      double tp = InpStopsServidor ? PositionGetDouble(POSITION_TP) : g_pos_info[i].tp_v;
      double sl = InpStopsServidor ? PositionGetDouble(POSITION_SL) : g_pos_info[i].sl_v;

      double preco_atual = (pt == POSITION_TYPE_BUY) ? bid : ask;
      // TP/SL de software: o TP do servidor nao dispara no tester da Clear (last congelado)
      if(tp > 0 && ((pt == POSITION_TYPE_BUY && bid >= tp) || (pt == POSITION_TYPE_SELL && ask <= tp)))
        { FecharPosicao(tk, "TP_SW"); continue; }
      if(sl > 0 && ((pt == POSITION_TYPE_BUY && bid <= sl) || (pt == POSITION_TYPE_SELL && ask >= sl)))
        { FecharPosicao(tk, "SL_SW"); continue; }
      double tp_dist = g_pos_info[i].tp_dist;
      if(tp_dist <= 0) continue;

      double lucro_pts = (pt == POSITION_TYPE_BUY) ? (preco_atual - preco_open)
                                                   : (preco_open - preco_atual);
      double ativacao = tp_dist * InpTrailAtivPct;

      if(!g_pos_info[i].trail_ativo && lucro_pts >= ativacao)
      {
         g_pos_info[i].trail_ativo = true;
         g_pos_info[i].peak = preco_atual;
      }

      if(g_pos_info[i].trail_ativo)
      {
         if(pt == POSITION_TYPE_BUY  && preco_atual > g_pos_info[i].peak) g_pos_info[i].peak = preco_atual;
         if(pt == POSITION_TYPE_SELL && preco_atual < g_pos_info[i].peak) g_pos_info[i].peak = preco_atual;

         double recuo   = tp_dist * InpTrailRecuoPct;
         double novo_sl = (pt == POSITION_TYPE_BUY) ? g_pos_info[i].peak - recuo
                                                    : g_pos_info[i].peak + recuo;

         // piso cobre spread+comissão (InpTrailPisoPreco), nunca menos que 1 tick
         double folga = MathMax(InpTrailPisoPreco, g_tick_size);
         if(pt == POSITION_TYPE_BUY)
         { double piso = preco_open + folga; if(novo_sl < piso) novo_sl = piso; }
         else
         { double teto = preco_open - folga; if(novo_sl > teto) novo_sl = teto; }

         novo_sl = NormalizarPreco(novo_sl);

         // respeita STOPS_LEVEL: SL precisa ficar a min_d do preço de saída
         double min_d = StopsLevelPrice();
         if(min_d <= 0) min_d = 2 * g_tick_size;
         if(pt == POSITION_TYPE_BUY  && novo_sl > bid - min_d) continue;
         if(pt == POSITION_TYPE_SELL && novo_sl < ask + min_d) continue;

         bool melhora = (pt == POSITION_TYPE_BUY) ? (sl <= 0 || novo_sl > sl + 2 * g_tick_size)
                                                  : (sl <= 0 || novo_sl < sl - 2 * g_tick_size);
         if(melhora && !InpStopsServidor)
         {
            g_pos_info[i].sl_v = novo_sl;
            LogEvento("TRAIL_MOVE", tk, "", novo_sl, 0, "virtual peak=" + DoubleToString(g_pos_info[i].peak, 2));
            melhora = false;
         }
         if(melhora)
         {
            if(!trade.PositionModify(tk, novo_sl, tp))
            {
               if(trade.ResultRetcode() != TRADE_RETCODE_NO_CHANGES)
                  LogEvento("TRAIL_FAIL", tk, "", novo_sl, 0,
                            "ret=" + IntegerToString(trade.ResultRetcode()) + " " + trade.ResultRetcodeDescription());
            }
            else
               LogEvento("TRAIL_MOVE", tk, "", novo_sl, 0, "peak=" + DoubleToString(g_pos_info[i].peak, 2));
         }
      }
   }

   if(InpTravaAtiva) VerificarTrava();
}

void SincronizarPosicoes()
{
   int total = ArraySize(g_pos_info);
   for(int i = total - 1; i >= 0; i--)
   {
      if(!PositionSelectByTicket(g_pos_info[i].ticket))
      {
         for(int j = i; j < total - 1; j++) g_pos_info[j] = g_pos_info[j+1];
         ArrayResize(g_pos_info, total - 1);
         total--;
      }
   }

   int tot_pos = PositionsTotal();
   for(int i = 0; i < tot_pos; i++)
   {
      ulong tk = PositionGetTicket(i);
      if(tk == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if(PositionGetInteger(POSITION_MAGIC) != InpMagico) continue;

      bool existe = false;
      for(int j = 0; j < ArraySize(g_pos_info); j++)
         if(g_pos_info[j].ticket == tk) { existe = true; break; }
      if(existe) continue;

      ENUM_POSITION_TYPE pt = (ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE);
      double preco_open = PositionGetDouble(POSITION_PRICE_OPEN);
      double sl_atual = PositionGetDouble(POSITION_SL);
      double tp_atual = PositionGetDouble(POSITION_TP);

      double tp_dist;
      if(tp_atual > 0)
      {
         // posição já protegida/gerenciada (ex.: reinício do EA): preserva o TP original
         tp_dist = MathAbs(tp_atual - preco_open);
      }
      else
      {
         double vol_rel = VolRelativa();
         double f_tp = (vol_rel > 1.5) ? InpFTPAltaVol
                     : (vol_rel >= 0.7) ? InpFTPNormVol
                                        : InpFTPBaixaVol;
         tp_dist = g_atr_atual * f_tp;
         if(tp_dist <= 0) tp_dist = 100 * g_ponto;

         if(g_valor_por_ponto > 0 && InpLote > 0 && InpLucroPorOrdem > 0)
         {
            double tp_min = (InpLucroPorOrdem / g_valor_por_ponto / InpLote) * g_ponto;
            if(tp_dist < tp_min) tp_dist = tp_min;
         }
      }
      if(tp_dist <= 0) tp_dist = 100 * g_ponto;

      SPosInfo info;
      info.ticket = tk;
      info.tp_dist = tp_dist;
      info.preco_open = preco_open;
      info.peak = preco_open;
      info.trail_ativo = false;
      info.falhas_tp = 0;
      {
         bool eh_buy = (pt == POSITION_TYPE_BUY);
         info.tp_v = (tp_atual > 0) ? tp_atual : NormalizarPreco(eh_buy ? preco_open + tp_dist : preco_open - tp_dist);
         info.sl_v = (sl_atual > 0) ? sl_atual
                   : ((InpUseStopLoss && InpSLPreco > 0) ? NormalizarPreco(eh_buy ? preco_open - InpSLPreco : preco_open + InpSLPreco) : 0.0);
      }

      int n = ArraySize(g_pos_info);
      ArrayResize(g_pos_info, n+1);
      g_pos_info[n] = info;

      LogEvento("OPEN", tk, (pt == POSITION_TYPE_BUY ? "BUY" : "SELL"), preco_open,
                PositionGetDouble(POSITION_VOLUME),
                PositionGetString(POSITION_COMMENT) + " tp_dist=" + DoubleToString(tp_dist, 2) +
                " er=" + DoubleToString(g_tend_er, 3) + " dir=" + IntegerToString(g_dir_ultimo) +
                " ativa=" + (g_tend_ativa ? "S" : "N") + " atr=" + DoubleToString(g_atr_med, 2) +
                " score=" + DoubleToString(g_score_ultimo, 2));
   }

   // Garante TP (e SL opcional) em toda posição gerenciada; sem TP aplicado após N falhas, fecha.
   for(int i = ArraySize(g_pos_info) - 1; i >= 0; i--)
   {
      ulong tk = g_pos_info[i].ticket;
      if(!PositionSelectByTicket(tk)) continue;
      if(!InpStopsServidor) { g_pos_info[i].falhas_tp = 0; continue; }   // TP/SL virtuais: nada a enviar ao servidor
      double tp_atual = PositionGetDouble(POSITION_TP);
      double sl_atual = PositionGetDouble(POSITION_SL);
      bool precisa_tp = (tp_atual <= 0);
      bool precisa_sl = (InpUseStopLoss && InpSLPreco > 0 && sl_atual <= 0);
      if(!precisa_tp && !precisa_sl) { g_pos_info[i].falhas_tp = 0; continue; }

      ENUM_POSITION_TYPE pt = (ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE);
      double po = PositionGetDouble(POSITION_PRICE_OPEN);
      double td = g_pos_info[i].tp_dist;
      double novo_tp = tp_atual, novo_sl = sl_atual;
      if(precisa_tp) novo_tp = (pt == POSITION_TYPE_BUY) ? NormalizarPreco(po + td) : NormalizarPreco(po - td);
      if(precisa_sl) novo_sl = (pt == POSITION_TYPE_BUY) ? NormalizarPreco(po - InpSLPreco) : NormalizarPreco(po + InpSLPreco);

      if(trade.PositionModify(tk, novo_sl, novo_tp))
      {
         g_pos_info[i].falhas_tp = 0;
         LogEvento("PROTECAO_OK", tk, "", novo_tp, 0, "sl=" + DoubleToString(novo_sl, 2));
      }
      else
      {
         g_pos_info[i].falhas_tp++;
         PrintFormat("Falha TP/SL tk=%I64u ret=%d %s (tentativa %d/%d)", tk, trade.ResultRetcode(),
                     trade.ResultRetcodeDescription(), g_pos_info[i].falhas_tp, InpMaxFalhaTP);
         LogEvento("PROTECAO_FAIL", tk, "", novo_tp, 0, "ret=" + IntegerToString(trade.ResultRetcode()) +
                   " tent=" + IntegerToString(g_pos_info[i].falhas_tp));
         if(g_pos_info[i].falhas_tp >= InpMaxFalhaTP)
            FecharPosicao(tk, "SEM_TP");
      }
   }
}

void VerificarTrava()
{
   if(!InpTravaAtiva) return;

   double equity  = AccountInfoDouble(ACCOUNT_EQUITY);
   double balance = AccountInfoDouble(ACCOUNT_BALANCE);
   double dd = (balance > 0) ? (equity - balance) / balance * 100.0 : 0.0;

   int cont = 0;
   for(int i = 0; i < PositionsTotal(); i++)
   {
      ulong tk = PositionGetTicket(i);
      if(tk == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if(PositionGetInteger(POSITION_MAGIC) != InpMagico) continue;
      cont++;
   }

   bool dispara = false;
   if(dd <= -InpTravaDDPct)     { Print("TRAVA DD ", dd); dispara = true; }
   if(cont > InpTravaMaxOrdens) { Print("TRAVA Ordens ", cont); dispara = true; }
   if(!dispara) return;

   FecharTudo("TRAVA GLOBAL");
   g_estado = EST_PAUSA;
   g_trava_ate = TimeCurrent() + InpCooldownTravaMin * 60;
}

//+------------------------------------------------------------------+
string EstadoStr(EEstadoGrid e)
{
   switch(e)
   {
      case EST_ESTAVEL:     return "ESTAVEL";
      case EST_ESTOUROU_UP: return "ESTOUROU+";
      case EST_ESTOUROU_DN: return "ESTOUROU-";
      case EST_RECUO:       return "RECUO";
      case EST_PAUSA:       return "PAUSA";
   }
   return "?";
}
//+------------------------------------------------------------------+