//+------------------------------------------------------------------+
//|                                                FluxoVelas_B3.mq5 |
//|        Pure Candle Flow + Liquidity Sweep   |   v5.00            |
//|                             Engenharia Quantitativa de Precisao  |
//+------------------------------------------------------------------+
#property copyright "ZanonTrader Quant Engineering"
#property link      ""
#property version   "5.12"
#property description "FluxoVelas v5.12-B3 - Pure Candle Flow + Liquidity Sweep (WIN/WDO, sem SL)"
#property description "Telemetria CSV append-only (12 arquivos) + HUD futurista em Canvas"

#include <Trade\Trade.mqh>
#include <Trade\PositionInfo.mqh>
#include <Canvas\Canvas.mqh>
#include <LZ/LZB3Eod.mqh>
#include <LZ/LZB3Virtual.mqh>

#define OBJ_PREFIX   "ZTCF_B3_"
#define EA_VERSAO    "5.12-B3"

//--- ids dos arquivos de telemetria
#define NLOG            12
#define LOG_SESSAO       0
#define LOG_EVENTOS      1
#define LOG_TICKS        2
#define LOG_BARRAS       3
#define LOG_SINAIS       4
#define LOG_ORDENS       5
#define LOG_POSICOES     6
#define LOG_TRANSACOES   7
#define LOG_NEGOCIOS     8
#define LOG_CONTA        9
#define LOG_GRAFICO     10
#define LOG_ERROS       11

//--- HUD
#define HUD_W          360
#define HUD_H_FULL     576
#define HUD_H_MIN       50

#define C_BG     0xFF060A16
#define C_CARD   0xFF0E1630
#define C_TRACK  0xFF1B2747
#define C_CYAN   0xFF00E5FF
#define C_GREEN  0xFF00F5A0
#define C_RED    0xFFFF4060
#define C_AMBER  0xFFFFB83C
#define C_VIOLET 0xFF8A5CFF
#define C_TEXT   0xFFEAF2FF
#define C_MUTED  0xFF9DB1D3
#define C_WHITE  0xFFFFFFFF

enum ENUM_ESTADO_OPERACIONAL { ESTADO_PRONTO, ESTADO_AGUARDANDO, ESTADO_POSICAO_ABERTA, ESTADO_BLOQUEADO };

enum ENUM_MODO_LOTE   { LOTE_FIXO = 0, LOTE_RISCO_PERCENTUAL = 1, LOTE_RISCO_DINHEIRO = 2 };
enum ENUM_MODO_SL     { SL_ATR = 0, SL_PONTOS = 1 };
enum ENUM_MODO_TP     { TP_RR = 0, TP_PONTOS = 1, TP_DINHEIRO = 2, TP_PERCENTUAL = 3 };
enum ENUM_MODO_SAIDA_TEMPO { SAIDA_BREAKEVEN = 0, SAIDA_MERCADO = 1 };
enum ENUM_MODO_VALOR  { VAL_PONTOS = 0, VAL_DINHEIRO = 1, VAL_PERCENTUAL = 2 };   // usado nos limites diários

//+------------------------------------------------------------------+
//| INPUTS                                                           |
//+------------------------------------------------------------------+
input group "[1] GERAL"
input ulong  MagicNumber            = 26110207;  // Magic number
input ulong  Slippage               = 30;     // Desvio maximo (pontos)
input int    StartHour              = 9;      // Hora inicial (horario do servidor = Brasilia na Clear)
input int    EndHour                = 17;     // Hora final (horario do servidor) | iguais = dia inteiro

input group "[2] RISCO | DIMENSIONAMENTO DO LOTE"
input ENUM_MODO_LOTE ModoLote       = LOTE_FIXO; // Modo: lote fixo | risco em % do saldo | risco em dinheiro
input int    InpContratos           = 1;      // [LOTE_FIXO] QUANTIDADE DE CONTRATOS por entrada (inteiro: 1, 2, 20...)
#define FixedLot ((double)InpContratos)
input string InpAllowedSymbols      = "WIN,WDO"; // Prefixos permitidos (virgula): WINZ26, WIN$N, WDOX26...
input double RiscoPorOperacao       = 1.0;    // [LOTE_RISCO_PERCENTUAL] % do saldo arriscado por trade
input double RiscoDinheiro          = 10.0;   // [LOTE_RISCO_DINHEIRO] dinheiro arriscado por trade
input double LoteMaximo             = 0.0;    // Teto de lote (0 = sem teto)

input group "[3] RISCO | STOP LOSS DA OPERACAO"
input bool   UsarStopLoss           = false;  // master do SL principal (operador nao usa SL): false = nenhum SL de abertura/modificação
input ENUM_MODO_SL ModoStopLoss     = SL_ATR; // Modo: ATR | pontos (ignorado se UsarStopLoss = false)
input int    AtrPeriodo             = 14;     // Periodo do ATR
input double AtrMultiplicador       = 1.5;    // [SL_ATR] multiplicador do ATR
input double StopLossValor          = 100.0;  // [SL_PONTOS] distancia fixa em pontos
input bool   UsarStopEstrutural     = true;   // [SL_ATR] Sweep: stop alem do pavio da varredura
input double BufferStopATR          = 0.25;   // Folga do stop estrutural (x ATR)
input double StopMaxATR             = 3.0;    // Rejeita stop estrutural maior que (x ATR)

input group "[4] RISCO | STOP INDEPENDENTE (OPCIONAL)"
input bool   UsarStopIndependente   = false;  // emergencia: fecha a mercado no prejuizo monetario definido (R$)
input double StopIndepValor         = 100.0;  // Perda maxima flutuante em dinheiro (R$)

input group "[4b] SAIDA POR TEMPO (SEM SL)"
input bool   UsarSaidaTempo         = true;   // libera posicao presa: nao depende de novo sinal
input int    SaidaTempoMin          = 120;    // Idade minima da posicao (minutos) para ativar a saida
input ENUM_MODO_SAIDA_TEMPO ModoSaidaTempo = SAIDA_BREAKEVEN; // Breakeven: espera o preco voltar | A mercado: fecha ao atingir o tempo
input double SaidaTempoLucroMin     = 2.00;   // [BREAKEVEN] lucro liquido minimo em R$ para sair (cobre custos)

input group "[5] RISCO | LIMITES DO DIA"
input int    MaxTradesDia           = 20;     // Max trades por dia (0 = sem limite)
input int    MaxPerdasConsecutivas  = 4;      // Max perdas seguidas no dia (0 = sem limite)
input ENUM_MODO_VALOR PerdaDiariaModo = VAL_DINHEIRO; // Modo: pontos | dinheiro | % do saldo
input double PerdaDiariaValor       = 100.0;  // Perda diaria maxima (R$ no modo dinheiro; 0 = sem limite)

input group "[6] LUCRO | TAKE PROFIT"
input bool   UsarTakeProfit         = true;   // false = ordem sem TP (saida somente pelo SL/emergencia, se ativos)
input ENUM_MODO_TP ModoTakeProfit   = TP_DINHEIRO;  // Modo: RR (exige SL) | pontos | dinheiro | % do saldo
input double RiskRewardMinimo       = 2.0;    // [TP_RR] relacao TP / SL
input double TakeProfitValor        = 24.0;   // [PONTOS] pontos | [DINHEIRO] R$ (WIN 1 contrato: 24 = 120 pts) | [PERCENTUAL] % do saldo

input group "[8] LUCRO | META DIARIA"
input bool   UsarMetaDiaria         = false;  // true = para de operar ao atingir a meta do dia
input ENUM_MODO_VALOR MetaDiariaModo = VAL_DINHEIRO; // Modo: pontos | dinheiro | % do saldo
input double MetaDiariaValor        = 150.0;  // Meta diaria (R$ no modo dinheiro)

input group "[9] ESTRATEGIA | PURE CANDLE FLOW (DESLOCAMENTO)"
input bool   UsarSetupDeslocamento  = true;   // Ativa setup de deslocamento
input double ForcaMinimaCorpoPerc   = 55.0;   // Corpo minimo (% do range)
input double ClvThreshold           = 0.75;   // CLV minimo (0.5 a 1.0)
input double ExpansaoMinima         = 1.2;    // Range minimo (x ATR anterior)
input bool   ExigirRompimentoEstrutura = true;// Exige fechar alem da maxima/minima anterior

input group "[10] ESTRATEGIA | LIQUIDEZ (SWEEP)"
input bool   UsarSetupSweep         = true;   // Ativa setup de varredura de liquidez
input int    LiqLookback            = 20;     // Barras para mapear liquidez (max/min)
input double SweepWickMinPerc       = 40.0;   // Pavio de rejeicao minimo (% do range)
input double SweepPenetracaoMinATR  = 0.05;   // Penetracao minima alem da liquidez (x ATR)
input double SweepExpansaoMinima    = 0.8;    // Range minimo do candle de sweep (x ATR)

input group "[11] ESTRATEGIA | CONTEXTO"
input bool   UsarFiltroTendencia    = true;   // Opera so a favor da EMA
input ENUM_TIMEFRAMES TFTendencia   = PERIOD_M5; // Timeframe da EMA de tendencia
input int    EmaTendenciaPeriodo    = 50;     // Periodo da EMA
input int    VolumePeriodo          = 20;     // Media de volume (barras)
input double VolumeRelMinimo        = 0.8;    // Volume relativo minimo (0 = sem filtro)

input group "[12] EXECUCAO"
input double ScoreMinimoEntrada     = 60.0;   // Score minimo (0-100)
input int    CooldownSegundos       = 20;     // Pausa curta apos abrir/fechar trade
input double SpreadMaximo           = 30;     // Spread max em pontos (WIN 1 pt; WDO 0,001; 0 = desligado)
input double SpreadMaxPercStop      = 25.0;   // Spread max em % do stop (0 = desligado)
input int    ValidadeSinalSeg       = 45;     // Tempo de vida do sinal apos abrir a barra
input int    MaxTentativas          = 3;      // Tentativas de envio por sinal

input group "[13] TELEMETRIA CSV"
input bool   TelemetriaAtiva        = true;   // Liga telemetria
input string CsvPastaBase           = "FluxoVelas_Telemetria"; // Pasta base (dentro de MQL5\Files)
input bool   CsvUsarCommon          = false;  // Usar pasta Common (FILE_COMMON)
input bool   CsvDecimalVirgula      = false;  // Decimal com virgula (Excel pt-BR)
input bool   LogTicks               = false;  // Grava todos os ticks (B3: volume enorme de linhas; ligue so para pesquisa)
input int    LogTickIntervaloMs     = 0;      // Intervalo minimo entre ticks gravados (0 = todos)
input int    LogPosicaoIntervaloMs  = 0;      // Intervalo do snapshot de posicao (0 = todo tick)
input int    LogContaSeg            = 1;      // Intervalo do snapshot da conta (s)
input bool   LogMouse               = false;  // Grava movimento do mouse no grafico
input int    CsvLimiteMB            = 100;    // Divide arquivo em partes acima de (MB)

input group "[14] PAINEL"
input bool   MostrarPainel          = true;   // Mostra HUD
input int    PainelX                = 12;     // Posicao X
input int    PainelY                = 24;     // Posicao Y
input bool   PainelIniciaMinimizado = false;  // Inicia minimizado
input bool   DesenharNoGrafico      = true;   // Linhas de liquidez e setas de sinal
input string PainelFonte            = "Segoe UI";  // Fonte dos textos (se ficar borrado, teste Tahoma ou Verdana)
input string PainelFonteNumeros     = "Consolas";  // Fonte dos numeros
input double PainelEscalaFonte      = 1.0;    // Escala das letras (0.8 a 1.6)
input bool   PainelTextoReforcado   = true;   // Peso semibold nos textos (mais nitidez)

//+------------------------------------------------------------------+
//| ESTRUTURAS                                                       |
//+------------------------------------------------------------------+
struct SMetricas
{
   datetime t;
   double   o, h, l, c;
   long     vol;
   double   volRel, range, atr, atrAnt, expansao, clv, corpo, pavioSup, pavioInf;
   double   hhPrev, llPrev, ema, emaSlope;
   int      tend;
   double   sDispC, sDispV, sSwC, sSwV;
   string   fDispC, fDispV, fSwC, fSwV;
   int      melhorDir, melhorSetup;
   double   melhorScore;
   string   decisao, motivo;
   bool     valido;
};

struct SPend
{
   bool     ativo;
   int      dir;
   int      setup;
   double   score;
   double   extremo;
   datetime barra;
   datetime expira;
   datetime prox;
   int      tentativas;
   string   ultMotivo;
};

struct STrack
{
   ulong    id;
   datetime t0;
   double   open, sl0, tp0, risco, mfe, mae, score;
   string   setup, saida;
};

//+------------------------------------------------------------------+
//| GLOBAIS                                                          |
//+------------------------------------------------------------------+
CTrade          trade;
CPositionInfo   positionInfo;
CCanvas         g_cv;

datetime ultimaBarraTime = 0, ultimoTradeTime = 0, g_ultFech = 0, g_ultEntrada = 0;
double   ponto = 0.0, spreadPontos = 0.0, g_bid = 0.0, g_ask = 0.0, g_prevBid = 0.0;
int      digitos = 0;
int      handleATR = INVALID_HANDLE, handleEMA = INVALID_HANDLE;
string   motivoBloqueio = "INICIANDO";
ENUM_ESTADO_OPERACIONAL estadoAtual = ESTADO_PRONTO;

SMetricas g_m;
SPend     g_p;
STrack    g_tr[];

ulong    g_tickN = 0;
int      g_nPos = 0;
double   g_atrCache = 0.0, g_volMedia = 0.0;
bool     g_bootBarra = true;
string   g_falha = "";
int      g_fill = 0;
int      g_ultSetup = 0;
double   g_ultScore = 0.0;
double   g_ultRisco = 0.0;
ulong    g_ultStopIndepMs = 0;
ulong    g_ultSaidaTempoMs = 0;

// portoes
bool     f_conn = true, f_perm = true, f_mkt = true, f_hora = true, f_spread = true, f_cool = true, f_dia = true;
string   g_motGate = "";
string   g_motDia = "";

// dia
string   g_diaKey = "";
int      g_tradesHoje = 0, g_winsHoje = 0, g_lossHoje = 0, g_perdasConsec = 0;
double   g_pnlDia = 0.0, g_ptsDia = 0.0;

// ambiente
int      g_ambSig = -1;

// telemetria
string   g_logNome[NLOG], g_logHead[NLOG], g_logDia[NLOG];
int      g_logH[NLOG], g_logParte[NLOG];
ulong    g_logLinhas[NLOG];
bool     g_logCrit[NLOG];
string   g_pasta = "", g_sessao = "";
ulong    g_seq = 0, g_totalLinhas = 0;
long     g_ultTickMsc = 0;
ulong    g_ultPosMs = 0;
datetime g_ultConta = 0, g_ultHeart = 0;
int      g_errosLog = 0;

// hud
bool     g_hudOk = false, g_hudMin = false;
string   HUD_NAME = OBJ_PREFIX + "HUD";
ulong    g_ultToggleMs = 0;

//+------------------------------------------------------------------+
//| FORMATADORES CSV                                                 |
//+------------------------------------------------------------------+
string cN(double v, int d = 2)
{
   if(!MathIsValidNumber(v)) return "";
   string s = DoubleToString(v, d);
   if(CsvDecimalVirgula) StringReplace(s, ".", ",");
   return s;
}
string cP(double v) { return cN(v, digitos); }
string cI(long v)   { return IntegerToString(v); }
string cB(bool b)   { return b ? "1" : "0"; }
string cS(string s) { StringReplace(s, ";", ","); StringReplace(s, "\r", " "); StringReplace(s, "\n", " "); return s; }
string Ts(datetime t) { string s = TimeToString(t, TIME_DATE | TIME_SECONDS); StringReplace(s, ".", "-"); return s; }

string DiaKey(datetime t)
{
   MqlDateTime d; TimeToStruct(t, d);
   return StringFormat("%04d%02d%02d", d.year, d.mon, d.day);
}
datetime DiaInicio(datetime t)
{
   MqlDateTime d; TimeToStruct(t, d);
   d.hour = 0; d.min = 0; d.sec = 0;
   return StructToTime(d);
}

string EstadoNome(ENUM_ESTADO_OPERACIONAL e)
{
   switch(e)
   {
      case ESTADO_PRONTO:         return "PRONTO";
      case ESTADO_AGUARDANDO:     return "AGUARDANDO";
      case ESTADO_POSICAO_ABERTA: return "POSICAO_ABERTA";
      case ESTADO_BLOQUEADO:      return "BLOQUEADO";
   }
   return "?";
}
string SetupNome(int s) { return (s == 1) ? "DESLOC" : ((s == 2) ? "SWEEP" : "NENHUM"); }

string RazaoInit(int r)
{
   switch(r)
   {
      case REASON_PROGRAM:     return "PROGRAM";
      case REASON_REMOVE:      return "REMOVE";
      case REASON_RECOMPILE:   return "RECOMPILE";
      case REASON_CHARTCHANGE: return "CHARTCHANGE";
      case REASON_CHARTCLOSE:  return "CHARTCLOSE";
      case REASON_PARAMETERS:  return "PARAMETERS";
      case REASON_ACCOUNT:     return "ACCOUNT";
      case REASON_TEMPLATE:    return "TEMPLATE";
      case REASON_INITFAILED:  return "INITFAILED";
      case REASON_CLOSE:       return "CLOSE";
   }
   return IntegerToString(r);
}

string RazaoDeal(long r)
{
   switch((int)r)
   {
      case DEAL_REASON_CLIENT:  return "CLIENT";
      case DEAL_REASON_MOBILE:  return "MOBILE";
      case DEAL_REASON_WEB:     return "WEB";
      case DEAL_REASON_EXPERT:  return "EXPERT";
      case DEAL_REASON_SL:      return "SL";
      case DEAL_REASON_TP:      return "TP";
      case DEAL_REASON_SO:      return "STOPOUT";
   }
   return IntegerToString((long)r);
}

void AddF(string &s, string f) { if(s != "") s += "|"; s += f; }
double Cl(double v) { return MathMax(0.0, MathMin(1.0, v)); }

//+------------------------------------------------------------------+
//| TELEMETRIA - MOTOR DE LOG                                        |
//+------------------------------------------------------------------+
void InitLogs()
{
   g_logNome[LOG_SESSAO]     = "00_sessao";
   g_logHead[LOG_SESSAO]     = "Categoria;Chave;Valor";
   g_logNome[LOG_EVENTOS]    = "01_eventos";
   g_logHead[LOG_EVENTOS]    = "Categoria;Evento;Detalhe;Estado;Motivo";
   g_logNome[LOG_TICKS]      = "02_ticks";
   g_logHead[LOG_TICKS]      = "TickN;TimeMsc;Bid;Ask;Last;SpreadPts;VolTick;VolReal;Flags;Estado;Motivo;Posicoes;ATR;EMAtend;LimiteSpreadPts;SinalPendente";
   g_logNome[LOG_BARRAS]     = "03_barras";
   g_logHead[LOG_BARRAS]     = "BarraTime;Open;High;Low;Close;TickVol;VolRel;Range;ATR;ATRant;Expansao;CLV;Corpo;PavioSup;PavioInf;MaxPrev;MinPrev;EMAtend;EMAslope;Tend;ScoreDispC;ScoreDispV;ScoreSweepC;ScoreSweepV;FalhasDispC;FalhasDispV;FalhasSweepC;FalhasSweepV;MelhorDir;MelhorSetup;MelhorScore;Decisao;Motivo;SpreadAtual;PosAberta";
   g_logNome[LOG_SINAIS]     = "04_sinais";
   g_logHead[LOG_SINAIS]     = "BarraTime;Evento;Dir;Setup;Score;ScoreMin;Motivo;Tentativa;Bid;Ask;SpreadPts;LimiteSpreadPts;Estado";
   g_logNome[LOG_ORDENS]     = "05_ordens";
   g_logHead[LOG_ORDENS]     = "Acao;Tipo;Ticket;Setup;Score;Tentativa;Lote;PrecoSolic;SL;TP;DistStopPts;Bid;Ask;SpreadPts;Retcode;RetDesc;PrecoExec;SlippagePts;LatenciaMs;ErroMQL;Comentario";
   g_logNome[LOG_POSICOES]   = "06_posicoes";
   g_logHead[LOG_POSICOES]   = "Ticket;Tipo;Lote;PrecoAbertura;SL;TP;PrecoAtual;Lucro;Swap;LucroPts;RiscoPts;R;MFEPts;MAEPts;IdadeSeg;Bid;Ask";
   g_logNome[LOG_TRANSACOES] = "07_transacoes";
   g_logHead[LOG_TRANSACOES] = "TipoTrans;Deal;Ordem;Simbolo;TipoOrdem;EstadoOrdem;TipoDeal;Preco;PrecoSL;PrecoTP;Volume;Posicao;Magic;ReqAcao;ReqLote;ReqPreco;ReqSL;ReqTP;ReqDesvio;ReqComentario;ResRetcode;ResDeal;ResOrdem;ResVolume;ResPreco;ResBid;ResAsk;ResComentario;DoEA";
   g_logNome[LOG_NEGOCIOS]   = "08_negocios_fechados";
   g_logHead[LOG_NEGOCIOS]   = "DealTicket;PosId;TipoPosicao;Volume;PrecoAbertura;PrecoFechamento;LucroDeal;Swap;Comissao;Liquido;LucroPts;R;DuracaoSeg;MFEPts;MAEPts;Setup;ScoreEntrada;RazaoDeal;SaidaEA;PnLDiaAcum;TradesHoje";
   g_logNome[LOG_CONTA]      = "09_conta";
   g_logHead[LOG_CONTA]      = "Saldo;Equity;LucroFlutuante;Margem;MargemLivre;NivelMargem;PosTotais;PosEA;OrdensPend;PnLDiaEA;TradesHoje;PerdasConsec;Conectado;AutoTradingTerminal;PingUs";
   g_logNome[LOG_GRAFICO]    = "10_grafico_painel";
   g_logHead[LOG_GRAFICO]    = "Evento;Id;Lparam;Dparam;Sparam;Escala;BarraEsqVisivel;BarrasVisiveis;PrecoMin;PrecoMax;LarguraPx;AlturaPx;Periodo;Simbolo;Extra";
   g_logNome[LOG_ERROS]      = "11_erros";
   g_logHead[LOG_ERROS]      = "Origem;Codigo;Contexto";

   for(int i = 0; i < NLOG; i++)
   {
      g_logH[i] = INVALID_HANDLE;
      g_logDia[i] = "";
      g_logParte[i] = 1;
      g_logLinhas[i] = 0;
      g_logCrit[i] = false;
   }
   g_logCrit[LOG_SESSAO] = true;
   g_logCrit[LOG_EVENTOS] = true;
   g_logCrit[LOG_SINAIS] = true;
   g_logCrit[LOG_ORDENS] = true;
   g_logCrit[LOG_TRANSACOES] = true;
   g_logCrit[LOG_NEGOCIOS] = true;
   g_logCrit[LOG_ERROS] = true;
}

void CriarPastas()
{
   int fl = CsvUsarCommon ? FILE_COMMON : 0;
   string sym = _Symbol;
   string bad = "\\/:*?\"<>|";
   for(int i = 0; i < StringLen(bad); i++) StringReplace(sym, StringSubstr(bad, i, 1), "_");
   FolderCreate(CsvPastaBase, fl);
   g_pasta = CsvPastaBase + "\\" + sym + "_" + IntegerToString((long)MagicNumber);
   FolderCreate(g_pasta, fl);
}

int AbrirStream(int id)
{
   string arq = g_pasta + "\\" + g_logNome[id] + "_" + g_logDia[id];
   if(g_logParte[id] > 1) arq += "_p" + IntegerToString(g_logParte[id]);
   arq += ".csv";
   int flags = FILE_READ | FILE_WRITE | FILE_TXT | FILE_ANSI | FILE_SHARE_READ | FILE_SHARE_WRITE;
   if(CsvUsarCommon) flags |= FILE_COMMON;
   int h = FileOpen(arq, flags);
   if(h == INVALID_HANDLE)
   {
      if(g_errosLog < 20) PrintFormat("[TELEMETRIA] Falha ao abrir %s | erro %d", arq, GetLastError());
      g_errosLog++;
      return INVALID_HANDLE;
   }
   FileSeek(h, 0, SEEK_END);
   if(FileSize(h) == 0)
      FileWriteString(h, "Seq;SessaoID;HoraServidor;HoraLocal;TickMs;" + g_logHead[id] + "\r\n");
   return h;
}

void FecharStream(int id)
{
   if(g_logH[id] != INVALID_HANDLE)
   {
      FileFlush(g_logH[id]);
      FileClose(g_logH[id]);
      g_logH[id] = INVALID_HANDLE;
   }
}

void LogLinha(int id, string campos)
{
   if(!TelemetriaAtiva) return;
   string dia = DiaKey(TimeCurrent());
   if(g_logH[id] == INVALID_HANDLE || g_logDia[id] != dia)
   {
      FecharStream(id);
      if(g_logDia[id] != dia) g_logParte[id] = 1;
      g_logDia[id] = dia;
      g_logH[id] = AbrirStream(id);
   }
   if(g_logH[id] == INVALID_HANDLE) return;

   g_seq++;
   string linha = IntegerToString((long)g_seq) + ";" + g_sessao + ";" + Ts(TimeCurrent()) + ";" + Ts(TimeLocal()) + ";" +
                  IntegerToString((long)GetTickCount64()) + ";" + campos + "\r\n";
   if(FileWriteString(g_logH[id], linha) == 0)
   {
      FecharStream(id);   // reabre na proxima escrita
      return;
   }
   g_logLinhas[id]++;
   g_totalLinhas++;
   if(g_logCrit[id]) FileFlush(g_logH[id]);

   if((g_logLinhas[id] % 200) == 0)
   {
      ulong lim = (ulong)CsvLimiteMB * 1048576;
      if(CsvLimiteMB > 0 && FileSize(g_logH[id]) > lim)
      {
         FecharStream(id);
         g_logParte[id]++;
         g_logH[id] = AbrirStream(id);
      }
   }
}

void FlushLogs()
{
   for(int i = 0; i < NLOG; i++)
      if(g_logH[i] != INVALID_HANDLE) FileFlush(g_logH[i]);
}

void FecharLogs()
{
   for(int i = 0; i < NLOG; i++) FecharStream(i);
}

void LogSessao(string cat, string chave, string valor)
{
   LogLinha(LOG_SESSAO, cS(cat) + ";" + cS(chave) + ";" + cS(valor));
}

void LogEvento(string cat, string ev, string det)
{
   LogLinha(LOG_EVENTOS, cS(cat) + ";" + cS(ev) + ";" + cS(det) + ";" + EstadoNome(estadoAtual) + ";" + cS(motivoBloqueio));
}

void LogErro(string origem, int cod, string ctx)
{
   LogLinha(LOG_ERROS, cS(origem) + ";" + IntegerToString(cod) + ";" + cS(ctx));
}

string cLim()
{
   double l = LimiteSpreadPts();
   return (l > 1.0e8) ? "OFF" : cN(l, 1);
}

//+------------------------------------------------------------------+
//| SESSAO: parametros e ambiente                                    |
//+------------------------------------------------------------------+
void LogSessaoInicial()
{
   LogSessao("SESSAO", "Inicio", "EA " + EA_VERSAO + " iniciado");
   LogSessao("SESSAO", "Pasta", g_pasta);
   LogSessao("AMBIENTE", "Terminal_Build", (string)TerminalInfoInteger(TERMINAL_BUILD));
   LogSessao("AMBIENTE", "Terminal_Empresa", TerminalInfoString(TERMINAL_COMPANY));
   LogSessao("AMBIENTE", "Conta_Login", (string)AccountInfoInteger(ACCOUNT_LOGIN));
   LogSessao("AMBIENTE", "Conta_Servidor", AccountInfoString(ACCOUNT_SERVER));
   LogSessao("AMBIENTE", "Conta_Moeda", AccountInfoString(ACCOUNT_CURRENCY));
   LogSessao("AMBIENTE", "Conta_Alavancagem", (string)AccountInfoInteger(ACCOUNT_LEVERAGE));
   LogSessao("AMBIENTE", "Conta_ModoMargem", (string)AccountInfoInteger(ACCOUNT_MARGIN_MODE));
   LogSessao("AMBIENTE", "Tester", (string)MQLInfoInteger(MQL_TESTER));
   LogSessao("AMBIENTE", "OffsetServidorLocal_s", (string)(long)(TimeCurrent() - TimeGMT()));
   LogSessao("SIMBOLO", "Simbolo", _Symbol);
   LogSessao("SIMBOLO", "Periodo", EnumToString(_Period));
   LogSessao("SIMBOLO", "Digits", (string)digitos);
   LogSessao("SIMBOLO", "Point", DoubleToString(ponto, 8));
   LogSessao("SIMBOLO", "TickSize", DoubleToString(SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE), 8));
   LogSessao("SIMBOLO", "TickValue", DoubleToString(SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE), 8));
   LogSessao("SIMBOLO", "ContractSize", DoubleToString(SymbolInfoDouble(_Symbol, SYMBOL_TRADE_CONTRACT_SIZE), 4));
   LogSessao("SIMBOLO", "VolMin", DoubleToString(SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN), 4));
   LogSessao("SIMBOLO", "VolMax", DoubleToString(SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX), 4));
   LogSessao("SIMBOLO", "VolStep", DoubleToString(SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP), 4));
   LogSessao("SIMBOLO", "StopsLevel", (string)SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL));
   LogSessao("SIMBOLO", "FreezeLevel", (string)SymbolInfoInteger(_Symbol, SYMBOL_TRADE_FREEZE_LEVEL));
   LogSessao("SIMBOLO", "TradeMode", (string)SymbolInfoInteger(_Symbol, SYMBOL_TRADE_MODE));
   LogSessao("SIMBOLO", "FillingMode", (string)SymbolInfoInteger(_Symbol, SYMBOL_FILLING_MODE));
   LogSessao("SIMBOLO", "SpreadAtualPts", DoubleToString(spreadPontos, 1));

   LogSessao("INPUT", "MagicNumber", (string)MagicNumber);
   LogSessao("INPUT", "Slippage", (string)Slippage);
   LogSessao("INPUT", "StartHour", (string)StartHour);
   LogSessao("INPUT", "EndHour", (string)EndHour);
   LogSessao("INPUT", "ModoLote", EnumToString(ModoLote));
   LogSessao("INPUT", "FixedLot", (string)FixedLot);
   LogSessao("INPUT", "RiscoPorOperacao", (string)RiscoPorOperacao);
   LogSessao("INPUT", "RiscoDinheiro", (string)RiscoDinheiro);
   LogSessao("INPUT", "LoteMaximo", (string)LoteMaximo);
   LogSessao("INPUT", "UsarStopLoss", (string)UsarStopLoss);
   LogSessao("INPUT", "ModoStopLoss", EnumToString(ModoStopLoss));
   LogSessao("INPUT", "AtrPeriodo", (string)AtrPeriodo);
   LogSessao("INPUT", "AtrMultiplicador", (string)AtrMultiplicador);
   LogSessao("INPUT", "StopLossValor", (string)StopLossValor);
   LogSessao("INPUT", "UsarStopEstrutural", (string)UsarStopEstrutural);
   LogSessao("INPUT", "BufferStopATR", (string)BufferStopATR);
   LogSessao("INPUT", "StopMaxATR", (string)StopMaxATR);
   LogSessao("INPUT", "UsarStopIndependente", (string)UsarStopIndependente);
   LogSessao("INPUT", "StopIndepValor", (string)StopIndepValor);
   LogSessao("INPUT", "UsarSaidaTempo", (string)UsarSaidaTempo);
   LogSessao("INPUT", "SaidaTempoMin", (string)SaidaTempoMin);
   LogSessao("INPUT", "ModoSaidaTempo", EnumToString(ModoSaidaTempo));
   LogSessao("INPUT", "SaidaTempoLucroMin", (string)SaidaTempoLucroMin);
   LogSessao("INPUT", "MaxTradesDia", (string)MaxTradesDia);
   LogSessao("INPUT", "MaxPerdasConsecutivas", (string)MaxPerdasConsecutivas);
   LogSessao("INPUT", "PerdaDiariaModo", EnumToString(PerdaDiariaModo));
   LogSessao("INPUT", "PerdaDiariaValor", (string)PerdaDiariaValor);
   LogSessao("INPUT", "UsarTakeProfit", (string)UsarTakeProfit);
   LogSessao("INPUT", "ModoTakeProfit", EnumToString(ModoTakeProfit));
   LogSessao("INPUT", "RiskRewardMinimo", (string)RiskRewardMinimo);
   LogSessao("INPUT", "TakeProfitValor", (string)TakeProfitValor);
   LogSessao("INPUT", "UsarMetaDiaria", (string)UsarMetaDiaria);
   LogSessao("INPUT", "MetaDiariaModo", EnumToString(MetaDiariaModo));
   LogSessao("INPUT", "MetaDiariaValor", (string)MetaDiariaValor);
   LogSessao("INPUT", "UsarSetupDeslocamento", (string)UsarSetupDeslocamento);
   LogSessao("INPUT", "ForcaMinimaCorpoPerc", (string)ForcaMinimaCorpoPerc);
   LogSessao("INPUT", "ClvThreshold", (string)ClvThreshold);
   LogSessao("INPUT", "ExpansaoMinima", (string)ExpansaoMinima);
   LogSessao("INPUT", "ExigirRompimentoEstrutura", (string)ExigirRompimentoEstrutura);
   LogSessao("INPUT", "UsarSetupSweep", (string)UsarSetupSweep);
   LogSessao("INPUT", "LiqLookback", (string)LiqLookback);
   LogSessao("INPUT", "SweepWickMinPerc", (string)SweepWickMinPerc);
   LogSessao("INPUT", "SweepPenetracaoMinATR", (string)SweepPenetracaoMinATR);
   LogSessao("INPUT", "SweepExpansaoMinima", (string)SweepExpansaoMinima);
   LogSessao("INPUT", "UsarFiltroTendencia", (string)UsarFiltroTendencia);
   LogSessao("INPUT", "TFTendencia", EnumToString(TFTendencia));
   LogSessao("INPUT", "EmaTendenciaPeriodo", (string)EmaTendenciaPeriodo);
   LogSessao("INPUT", "VolumePeriodo", (string)VolumePeriodo);
   LogSessao("INPUT", "VolumeRelMinimo", (string)VolumeRelMinimo);
   LogSessao("INPUT", "ScoreMinimoEntrada", (string)ScoreMinimoEntrada);
   LogSessao("INPUT", "CooldownSegundos", (string)CooldownSegundos);
   LogSessao("INPUT", "SpreadMaximo", (string)SpreadMaximo);
   LogSessao("INPUT", "SpreadMaxPercStop", (string)SpreadMaxPercStop);
   LogSessao("INPUT", "ValidadeSinalSeg", (string)ValidadeSinalSeg);
   LogSessao("INPUT", "MaxTentativas", (string)MaxTentativas);
   LogSessao("INPUT", "LogTicks", (string)LogTicks);
   LogSessao("INPUT", "LogTickIntervaloMs", (string)LogTickIntervaloMs);
   LogSessao("INPUT", "LogPosicaoIntervaloMs", (string)LogPosicaoIntervaloMs);
   LogSessao("INPUT", "LogContaSeg", (string)LogContaSeg);
   LogSessao("INPUT", "LogMouse", (string)LogMouse);
   LogSessao("INPUT", "CsvLimiteMB", (string)CsvLimiteMB);
}

//+------------------------------------------------------------------+
//| INIT / DEINIT                                                    |
//+------------------------------------------------------------------+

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

//--- lucro realizavel (sem swap) da posicao selecionada, por bid/ask e tick size:
//--- POSITION_PROFIT e invalido no tester da Clear (preco "last" congelado)
double B3_PosProfit()
{
   double tk  = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   double tv  = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE);
   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   if(tk <= 0 || tv <= 0 || bid <= 0 || ask <= 0) return PositionGetDouble(POSITION_PROFIT);
   bool   buy = (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY);
   double d   = buy ? (bid - PositionGetDouble(POSITION_PRICE_OPEN)) : (PositionGetDouble(POSITION_PRICE_OPEN) - ask);
   return d / tk * tv * PositionGetDouble(POSITION_VOLUME);
}

int OnInit()
{
   if(!B3_IsAllowedSymbol(InpAllowedSymbols))
   { PrintFormat("[INIT] INIT_FAILED | SYMBOL_NOT_ALLOWED | %s | allowed=%s", _Symbol, InpAllowedSymbols); return(INIT_FAILED); }
   if(InpContratos < 1)
   { Print("[INIT] InpContratos deve ser >= 1."); return(INIT_PARAMETERS_INCORRECT); }
   if(SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE) <= 0.0)
   { Print("[INIT] INVALID_TICK_SIZE"); return(INIT_FAILED); }
   if(StartHour < 0 || StartHour > 23 || EndHour < 0 || EndHour > 23)
   { Print("[INIT] Horarios invalidos (0-23)."); return(INIT_PARAMETERS_INCORRECT); }
   if(AtrPeriodo < 1 || AtrMultiplicador <= 0.0)
   { Print("[INIT] AtrPeriodo/AtrMultiplicador invalidos."); return(INIT_PARAMETERS_INCORRECT); }
   if(UsarStopLoss && ModoStopLoss != SL_ATR && StopLossValor <= 0.0)
   { Print("[INIT] StopLossValor deve ser > 0 para este modo de stop."); return(INIT_PARAMETERS_INCORRECT); }
   if(!UsarStopLoss && ModoLote != LOTE_FIXO)
   { Print("[INIT] Sem stop loss, use ModoLote = LOTE_FIXO (nao ha distancia para calcular o risco)."); return(INIT_PARAMETERS_INCORRECT); }
   if(!UsarStopLoss && UsarTakeProfit && ModoTakeProfit == TP_RR)
   { Print("[INIT] Sem stop loss, o take profit RR nao funciona. Use TP em pontos, dinheiro ou %, ou desligue o TP."); return(INIT_PARAMETERS_INCORRECT); }
   if(!UsarStopLoss && !UsarStopIndependente)
      Print("[INIT] SEM PROTECAO DE PERDA POR POSICAO: SL principal OFF e emergencia OFF. Nenhum SL sera criado/modificado pelo EA.");
   if(ModoLote == LOTE_FIXO && FixedLot <= 0.0)
   { Print("[INIT] FixedLot deve ser > 0."); return(INIT_PARAMETERS_INCORRECT); }
   if(ModoLote == LOTE_RISCO_PERCENTUAL && RiscoPorOperacao <= 0.0)
   { Print("[INIT] RiscoPorOperacao deve ser > 0."); return(INIT_PARAMETERS_INCORRECT); }
   if(ModoLote == LOTE_RISCO_DINHEIRO && RiscoDinheiro <= 0.0)
   { Print("[INIT] RiscoDinheiro deve ser > 0."); return(INIT_PARAMETERS_INCORRECT); }
   if(UsarTakeProfit && ModoTakeProfit == TP_RR && RiskRewardMinimo <= 0.0)
   { Print("[INIT] RiskRewardMinimo deve ser > 0."); return(INIT_PARAMETERS_INCORRECT); }
   if(UsarTakeProfit && ModoTakeProfit != TP_RR && TakeProfitValor <= 0.0)
   { Print("[INIT] TakeProfitValor deve ser > 0."); return(INIT_PARAMETERS_INCORRECT); }
   if(UsarStopIndependente && StopIndepValor <= 0.0)
   { Print("[INIT] StopIndepValor deve ser > 0."); return(INIT_PARAMETERS_INCORRECT); }
   if(ClvThreshold <= 0.5 || ClvThreshold > 1.0)
   { Print("[INIT] ClvThreshold deve estar entre 0.5 e 1.0."); return(INIT_PARAMETERS_INCORRECT); }
   if(!UsarSetupDeslocamento && !UsarSetupSweep)
   { Print("[INIT] Ative ao menos um setup."); return(INIT_PARAMETERS_INCORRECT); }
   if(LiqLookback < 3)
   { Print("[INIT] LiqLookback deve ser >= 3."); return(INIT_PARAMETERS_INCORRECT); }

   trade.SetExpertMagicNumber(MagicNumber);
   trade.SetDeviationInPoints(Slippage);
   trade.SetTypeFillingBySymbol(_Symbol);

   ponto   = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
   digitos = (int)SymbolInfoInteger(_Symbol, SYMBOL_DIGITS);
   if(ponto <= 0.0) return(INIT_FAILED);

   handleATR = iATR(_Symbol, _Period, AtrPeriodo);
   if(handleATR == INVALID_HANDLE) return(INIT_FAILED);
   if(UsarFiltroTendencia)
   {
      ENUM_TIMEFRAMES tfT = (TFTendencia == PERIOD_CURRENT) ? _Period : TFTendencia;
      handleEMA = iMA(_Symbol, tfT, EmaTendenciaPeriodo, 0, MODE_EMA, PRICE_CLOSE);
      if(handleEMA == INVALID_HANDLE) return(INIT_FAILED);
   }

   g_sessao = "S" + TimeToString(TimeLocal(), TIME_DATE | TIME_SECONDS) + "_" + IntegerToString((long)(GetTickCount64() % 10000));
   StringReplace(g_sessao, ".", "");
   StringReplace(g_sessao, ":", "");
   StringReplace(g_sessao, " ", "");

   g_p.ativo = false; g_p.dir = 0; g_p.ultMotivo = "";
   g_m.valido = false; g_m.decisao = "AGUARDANDO BARRA"; g_m.motivo = "";
   g_m.fDispC = ""; g_m.fDispV = ""; g_m.fSwC = ""; g_m.fSwV = "";
   g_m.melhorDir = 0; g_m.melhorSetup = 0; g_m.melhorScore = 0.0;
   g_m.sDispC = 0; g_m.sDispV = 0; g_m.sSwC = 0; g_m.sSwV = 0;
   g_m.ema = 0; g_m.tend = 0;

   spreadPontos = (SymbolInfoDouble(_Symbol, SYMBOL_ASK) - SymbolInfoDouble(_Symbol, SYMBOL_BID)) / ponto;
   g_atrCache = LerATR(1);

   if(TelemetriaAtiva)
   {
      InitLogs();
      CriarPastas();
      LogSessaoInicial();
      if(g_logH[LOG_SESSAO] == INVALID_HANDLE)
         Print("[TELEMETRIA] ATENCAO: nao foi possivel gravar CSV. Verifique a pasta MQL5\\Files.");
   }

   ChartSetInteger(0, CHART_EVENT_OBJECT_CREATE, true);
   ChartSetInteger(0, CHART_EVENT_OBJECT_DELETE, true);
   ChartSetInteger(0, CHART_EVENT_MOUSE_MOVE, LogMouse);

   RecalcularDia();
   g_ambSig = AmbienteSig();
   AtualizarPortoes();

   bool semTela = (MQLInfoInteger(MQL_TESTER) != 0 && MQLInfoInteger(MQL_VISUAL_MODE) == 0);
   if(MostrarPainel && !semTela)
   {
      g_hudMin = PainelIniciaMinimizado;
      g_hudOk = HudCriar();
   }

   if(MQLInfoInteger(MQL_TESTER)) EventSetTimer(30);   // tester: timer de 250 ms dispara 130 mil vezes por noite sem ticks e trava o teste
   else EventSetMillisecondTimer(250);
   LogEvento("SISTEMA", "INIT", "EA iniciado | " + _Symbol + " " + EnumToString(_Period));
   PrintFormat("[INIT] FluxoVelas v%s ativo | %s | Telemetria: %s", EA_VERSAO, _Symbol, g_pasta);
   return(INIT_SUCCEEDED);
}

void OnDeinit(const int reason)
{
   EventKillTimer();
   LogEvento("SISTEMA", "DEINIT", "Razao=" + RazaoInit(reason));
   LogSessao("SESSAO", "Fim", "Razao=" + RazaoInit(reason) + " | linhas=" + IntegerToString((long)g_totalLinhas));
   FecharLogs();
   if(g_hudOk) g_cv.Destroy();
   if(handleATR != INVALID_HANDLE) IndicatorRelease(handleATR);
   if(handleEMA != INVALID_HANDLE) IndicatorRelease(handleEMA);
   ObjectsDeleteAll(0, OBJ_PREFIX);
   ChartRedraw();
}

//+------------------------------------------------------------------+
//| ONTICK                                                           |
//+------------------------------------------------------------------+
void OnTick()
{
   if(LZEod_Tick((long)MagicNumber, (long)MagicNumber, (int)Slippage)) return;   // fechamento do dia (B3)
   LZV_Manage((long)MagicNumber, (int)Slippage);   // TP/SL virtuais (bid/ask)
   g_tickN++;
   g_prevBid = g_bid;
   g_bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   g_ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   spreadPontos = (g_ask - g_bid) / ponto;

   LogTick();
   VerificarAmbiente();
   VerificarViradaDia();

   g_nPos = ContarPosicoesEA();
   bool temPos = (g_nPos > 0);

   if(NovaBarra()) AvaliarBarra(temPos);

   AtualizarPortoes();

   if(temPos)
   {
      if(g_p.ativo) CancelarPendente("POSICAO ABERTA");
      SetEstado(ESTADO_POSICAO_ABERTA, "POSICAO ATIVA");
      GerenciarPosicao();
   }
   else
   {
      if(g_p.ativo) ProcessarSinalPendente();
      if(!g_p.ativo)
      {
         if(g_motGate != "") SetEstado(ESTADO_BLOQUEADO, g_motGate);
         else                SetEstado(ESTADO_AGUARDANDO, "ANALISANDO FLUXO");
      }
   }
}

void OnTimer()
{
   VerificarAmbiente();
   VerificarViradaDia();
   if(TelemetriaAtiva)
   {
      if(LogContaSeg > 0 && (TimeLocal() - g_ultConta) >= LogContaSeg) { g_ultConta = TimeLocal(); LogConta(); }
      if((TimeLocal() - g_ultHeart) >= 10)
      {
         g_ultHeart = TimeLocal();
         LogEvento("SISTEMA", "HEARTBEAT", "ticks=" + IntegerToString((long)g_tickN) + " linhas=" + IntegerToString((long)g_totalLinhas));
      }
      FlushLogs();
   }
   if(g_hudOk) DesenharHud();
}

//+------------------------------------------------------------------+
//| ESTADO                                                           |
//+------------------------------------------------------------------+
void SetEstado(ENUM_ESTADO_OPERACIONAL e, string motivo)
{
   if(e != estadoAtual || motivo != motivoBloqueio)
   {
      LogEvento("ESTADO", "MUDANCA", EstadoNome(estadoAtual) + "|" + motivoBloqueio + " -> " + EstadoNome(e) + "|" + motivo);
      estadoAtual = e;
      motivoBloqueio = motivo;
   }
}

bool NovaBarra()
{
   datetime t = iTime(_Symbol, _Period, 0);
   if(t != 0 && t != ultimaBarraTime) { ultimaBarraTime = t; return true; }
   return false;
}

//+------------------------------------------------------------------+
//| AMBIENTE E PORTOES                                               |
//+------------------------------------------------------------------+
int AmbienteSig()
{
   int s = 0;
   if(TerminalInfoInteger(TERMINAL_CONNECTED) != 0)      s |= 1;
   if(TerminalInfoInteger(TERMINAL_TRADE_ALLOWED) != 0)  s |= 2;
   if(MQLInfoInteger(MQL_TRADE_ALLOWED) != 0)            s |= 4;
   if(AccountInfoInteger(ACCOUNT_TRADE_ALLOWED) != 0)    s |= 8;
   if(AccountInfoInteger(ACCOUNT_TRADE_EXPERT) != 0)     s |= 16;
   if(SymbolInfoInteger(_Symbol, SYMBOL_TRADE_MODE) == (long)SYMBOL_TRADE_MODE_FULL) s |= 32;
   return s;
}

void VerificarAmbiente()
{
   int s = AmbienteSig();
   if(s != g_ambSig)
   {
      string det = StringFormat("conectado=%d termTrade=%d eaTrade=%d contaTrade=%d contaExpert=%d mercadoFull=%d",
                                (s & 1) != 0, (s & 2) != 0, (s & 4) != 0, (s & 8) != 0, (s & 16) != 0, (s & 32) != 0);
      LogEvento("AMBIENTE", "MUDANCA", det);
      g_ambSig = s;
   }
}

bool VerificarHorario()
{
   if(LZEod_NoNewEntries()) return false;   // sem novas entradas perto do fechamento
   MqlDateTime dt; TimeToStruct(TimeCurrent(), dt);
   if(StartHour == EndHour) return true;
   return (StartHour < EndHour) ? (dt.hour >= StartHour && dt.hour < EndHour)
                                : (dt.hour >= StartHour || dt.hour < EndHour);
}

//--- conversoes entre pontos, dinheiro e percentual
double ValorPorPontoLote()
{
   double ts = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   double tv = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE_LOSS);
   if(tv <= 0.0) tv = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE);
   if(ts <= 0.0 || tv <= 0.0 || ponto <= 0.0) return 0.0;
   return tv / ts * ponto;
}

double DinheiroParaDistancia(double dinheiro, double lote)
{
   double vpp = ValorPorPontoLote();
   if(vpp <= 0.0 || lote <= 0.0) return 0.0;
   return dinheiro / (lote * vpp) * ponto;
}

double PercentualParaDinheiro(double perc) { return AccountInfoDouble(ACCOUNT_BALANCE) * perc / 100.0; }

// distancia base do stop (preco) conforme o modo escolhido
double DistanciaStopBase(double atr, string &mot)
{
   mot = "";
   double d = 0.0;
   if(ModoStopLoss == SL_ATR)
   {
      if(atr <= 0.0) { mot = "ATR INDISPONIVEL"; return 0.0; }
      d = atr * AtrMultiplicador;
   }
   else
      d = StopLossValor * ponto;

   if(d <= 0.0) mot = "STOP INVALIDO";
   return d;
}

double LimiteSpreadPts()
{
   double lim = 1.0e9;
   if(SpreadMaximo > 0.0) lim = SpreadMaximo;
   if(SpreadMaxPercStop > 0.0 && UsarStopLoss)
   {
      string m = "";
      double d = DistanciaStopBase(g_atrCache, m);
      if(d > 0.0) lim = MathMin(lim, (d / ponto) * SpreadMaxPercStop / 100.0);
   }
   return lim;
}

bool LimitesDiaOk(string &m)
{
   if(MaxTradesDia > 0 && g_tradesHoje >= MaxTradesDia) { m = "LIMITE TRADES DIA"; return false; }
   if(MaxPerdasConsecutivas > 0 && g_perdasConsec >= MaxPerdasConsecutivas) { m = "PERDAS CONSECUTIVAS"; return false; }
   double baseSaldo = AccountInfoDouble(ACCOUNT_BALANCE) - g_pnlDia;
   if(PerdaDiariaValor > 0.0)
   {
      bool estourou;
      if(PerdaDiariaModo == VAL_PONTOS)        estourou = (g_ptsDia <= -PerdaDiariaValor);
      else if(PerdaDiariaModo == VAL_DINHEIRO) estourou = (g_pnlDia <= -PerdaDiariaValor);
      else estourou = (baseSaldo > 0.0 && g_pnlDia <= -baseSaldo * PerdaDiariaValor / 100.0);
      if(estourou) { m = "PERDA DIARIA MAX"; return false; }
   }
   if(UsarMetaDiaria && MetaDiariaValor > 0.0)
   {
      bool bateu;
      if(MetaDiariaModo == VAL_PONTOS)        bateu = (g_ptsDia >= MetaDiariaValor);
      else if(MetaDiariaModo == VAL_DINHEIRO) bateu = (g_pnlDia >= MetaDiariaValor);
      else bateu = (baseSaldo > 0.0 && g_pnlDia >= baseSaldo * MetaDiariaValor / 100.0);
      if(bateu) { m = "META DIARIA ATINGIDA"; return false; }
   }
   return true;
}

// calcula todos os portoes; g_motGate = "" quando tudo liberado
void AtualizarPortoes()
{
   f_conn = (TerminalInfoInteger(TERMINAL_CONNECTED) != 0);
   f_perm = (TerminalInfoInteger(TERMINAL_TRADE_ALLOWED) != 0 && MQLInfoInteger(MQL_TRADE_ALLOWED) != 0 &&
             AccountInfoInteger(ACCOUNT_TRADE_ALLOWED) != 0 && AccountInfoInteger(ACCOUNT_TRADE_EXPERT) != 0);
   f_mkt  = (SymbolInfoInteger(_Symbol, SYMBOL_TRADE_MODE) == (long)SYMBOL_TRADE_MODE_FULL);
   f_hora = VerificarHorario();
   f_spread = (spreadPontos <= LimiteSpreadPts());
   datetime ref = (datetime)MathMax((double)ultimoTradeTime, (double)g_ultFech);
   f_cool = !(ref > 0 && (TimeCurrent() - ref) < CooldownSegundos);
   g_motDia = "";
   f_dia = LimitesDiaOk(g_motDia);

   if(!f_conn)        g_motGate = "SEM CONEXAO";
   else if(!f_perm)   g_motGate = "TRADING DESATIVADO";
   else if(!f_mkt)    g_motGate = "MERCADO FECHADO";
   else if(!f_hora)   g_motGate = "FORA DE HORARIO";
   else if(!f_spread) g_motGate = "SPREAD ALTO";
   else if(!f_cool)   g_motGate = "COOLDOWN";
   else if(!f_dia)    g_motGate = g_motDia;
   else               g_motGate = "";
}

//+------------------------------------------------------------------+
//| DIA                                                              |
//+------------------------------------------------------------------+
void VerificarViradaDia()
{
   if(DiaKey(TimeCurrent()) != g_diaKey) RecalcularDia();
}

void RecalcularDia()
{
   g_diaKey = DiaKey(TimeCurrent());
   datetime ini = DiaInicio(TimeCurrent());
   int trades = 0, wins = 0, loss = 0, consec = 0;
   double pnl = 0.0, pts = 0.0;
   double vpp = ValorPorPontoLote();
   if(HistorySelect(ini, TimeCurrent() + 60))
   {
      int n = HistoryDealsTotal();
      for(int i = 0; i < n; i++)
      {
         ulong tk = HistoryDealGetTicket(i);
         if(tk == 0) continue;
         if(HistoryDealGetInteger(tk, DEAL_MAGIC) != (long)MagicNumber) continue;
         if(HistoryDealGetString(tk, DEAL_SYMBOL) != _Symbol) continue;
         long ent = HistoryDealGetInteger(tk, DEAL_ENTRY);
         double com = HistoryDealGetDouble(tk, DEAL_COMMISSION) + HistoryDealGetDouble(tk, DEAL_FEE);
         if(ent == DEAL_ENTRY_IN) { trades++; pnl += com; }
         else if(ent == DEAL_ENTRY_OUT || ent == DEAL_ENTRY_OUT_BY || ent == DEAL_ENTRY_INOUT)
         {
            double p = HistoryDealGetDouble(tk, DEAL_PROFIT) + HistoryDealGetDouble(tk, DEAL_SWAP) + com;
            double dvol = HistoryDealGetDouble(tk, DEAL_VOLUME);
            pnl += p;
            if(vpp > 0.0 && dvol > 0.0) pts += p / (dvol * vpp);
            if(p > 0.0)      { wins++; consec = 0; }
            else if(p < 0.0) { loss++; consec++; }
         }
      }
   }
   g_tradesHoje = trades; g_winsHoje = wins; g_lossHoje = loss; g_perdasConsec = consec; g_pnlDia = pnl; g_ptsDia = pts;
   LogEvento("DIA", "STATS", StringFormat("pnl=%.2f pts=%.1f trades=%d wins=%d loss=%d consec=%d", pnl, pts, trades, wins, loss, consec));
}

//+------------------------------------------------------------------+
//| POSICOES                                                         |
//+------------------------------------------------------------------+
int ContarPosicoesEA()
{
   int n = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
      if(positionInfo.SelectByIndex(i) && positionInfo.Magic() == MagicNumber && positionInfo.Symbol() == _Symbol)
         n++;
   return n;
}

int TrackIdx(ulong id)
{
   for(int i = 0; i < ArraySize(g_tr); i++) if(g_tr[i].id == id) return i;
   return -1;
}

int TrackEnsure(ulong id, double open, double sl, double tp, datetime t0)
{
   int i = TrackIdx(id);
   if(i >= 0) return i;
   int n = ArraySize(g_tr);
   ArrayResize(g_tr, n + 1);
   g_tr[n].id = id; g_tr[n].t0 = t0; g_tr[n].open = open; g_tr[n].sl0 = sl; g_tr[n].tp0 = tp;
   bool recente = (g_ultEntrada > 0 && MathAbs((double)(t0 - g_ultEntrada)) <= 10.0);
   double r = 0.0;
   if(recente && g_ultRisco > 0.0) r = g_ultRisco;
   else if(sl > 0.0) r = MathAbs(open - sl);
   else if(tp > 0.0 && ModoTakeProfit == TP_RR && RiskRewardMinimo > 0.0) r = MathAbs(tp - open) / RiskRewardMinimo;
   g_tr[n].risco = r; g_tr[n].mfe = 0.0; g_tr[n].mae = 0.0; g_tr[n].saida = "";
   g_tr[n].setup = recente ? SetupNome(g_ultSetup) : "RECUPERADO";
   g_tr[n].score = recente ? g_ultScore : 0.0;
   LogEvento("POSICAO", "TRACK_NOVO", "id=" + IntegerToString((long)id) + " setup=" + g_tr[n].setup);
   return n;
}

void TrackRemove(int idx)
{
   int n = ArraySize(g_tr);
   for(int i = idx; i < n - 1; i++) g_tr[i] = g_tr[i + 1];
   ArrayResize(g_tr, n - 1);
}

bool StopIndependenteEstourou(double lucroMoeda)
{
   return ((-lucroMoeda) >= StopIndepValor);
}

void GerenciarPosicao()
{
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      if(!(positionInfo.SelectByIndex(i) && positionInfo.Magic() == MagicNumber && positionInfo.Symbol() == _Symbol))
         continue;

      ulong ticket = positionInfo.Ticket();
      double pOpen = positionInfo.PriceOpen(), sl = positionInfo.StopLoss(), tp = positionInfo.TakeProfit();
      if(!InpStopsServidor) LZV_Get(ticket, tp, sl);   // niveis virtuais
      ENUM_POSITION_TYPE tipo = positionInfo.PositionType();
      bool   compra = (tipo == POSITION_TYPE_BUY);
      double vol = positionInfo.Volume();
      double lucroMoeda = B3_PosProfit() + positionInfo.Swap();
      // TP/SL de software: o TP/SL do servidor nao dispara no tester da Clear (last congelado)
      {
         double bidSW = SymbolInfoDouble(_Symbol, SYMBOL_BID), askSW = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
         bool buySW = (positionInfo.PositionType() == POSITION_TYPE_BUY);
         bool hitTP = (tp > 0.0 && (buySW ? bidSW >= tp : askSW <= tp));
         bool hitSL = (sl > 0.0 && (buySW ? bidSW <= sl : askSW >= sl));
         if((hitTP || hitSL) && GetTickCount64() - g_ultStopIndepMs >= 500)
         {
            g_ultStopIndepMs = GetTickCount64();
            bool okSW = trade.PositionClose(ticket);
            PrintFormat("[GESTAO] %s por software ticket=%I64u ok=%s ret=%u", hitTP ? "TP_SW" : "SL_SW", ticket, okSW ? "S" : "N", trade.ResultRetcode());
            continue;
         }
      }
      double cotaAtual = compra ? g_bid : g_ask;
      double lucroPts  = compra ? (cotaAtual - pOpen) / ponto : (pOpen - cotaAtual) / ponto;

      int ti = TrackEnsure((ulong)positionInfo.Identifier(), pOpen, sl, tp, positionInfo.Time());
      if(lucroPts > g_tr[ti].mfe) g_tr[ti].mfe = lucroPts;
      if(lucroPts < g_tr[ti].mae) g_tr[ti].mae = lucroPts;

      double riscoPts = g_tr[ti].risco / ponto;
      if(riscoPts <= 0.0 && sl > 0.0) riscoPts = MathAbs(pOpen - sl) / ponto;

      LogPosicao(ticket, compra, vol, pOpen, sl, tp, cotaAtual, positionInfo.Profit(), positionInfo.Swap(),
                 lucroPts, riscoPts, g_tr[ti]);

      // --- Stop independente (opcional): fecha a mercado, nao depende do SL da ordem ---
      if(UsarStopIndependente && StopIndepValor > 0.0 && StopIndependenteEstourou(lucroMoeda))
      {
         if(GetTickCount64() - g_ultStopIndepMs >= 500)
         {
            g_ultStopIndepMs = GetTickCount64();
            g_tr[ti].saida = "STOP_INDEPENDENTE";
            LogEvento("RISCO", "STOP_INDEPENDENTE", "ticket=" + IntegerToString((long)ticket) + " lucroPts=" + DoubleToString(lucroPts, 1) +
                      " lucroMoeda=" + DoubleToString(lucroMoeda, 2) +
                      " limiteDinheiro=" + DoubleToString(StopIndepValor, 2));
            ulong t0 = GetTickCount64();
            ResetLastError();
            bool okc = trade.PositionClose(ticket);
            int err = GetLastError();
            LogOrdem("CLOSE", compra ? "BUY" : "SELL", ticket, 0, 0.0, 1, vol, cotaAtual, 0.0, 0.0, 0.0,
                     trade.ResultRetcode(), trade.ResultRetcodeDescription(), trade.ResultPrice(), 0.0, GetTickCount64() - t0, err,
                     okc ? "STOP_INDEP" : "STOP_INDEP_FALHA");
            if(!okc) PrintFormat("[RISCO] Stop independente falhou: %u (%s)", trade.ResultRetcode(), trade.ResultRetcodeDescription());
         }
         continue;
      }

      // --- Saida por tempo (opcional): libera posicao presa sem depender de SL ou de novo sinal ---
      if(UsarSaidaTempo && SaidaTempoMin > 0)
      {
         long idadeSeg = (long)(TimeCurrent() - positionInfo.Time());
         if(idadeSeg >= (long)SaidaTempoMin * 60)
         {
            bool fechar = (ModoSaidaTempo == SAIDA_MERCADO) || (lucroMoeda >= SaidaTempoLucroMin);
            if(fechar && GetTickCount64() - g_ultSaidaTempoMs >= 500)
            {
               g_ultSaidaTempoMs = GetTickCount64();
               g_tr[ti].saida = "SAIDA_TEMPO";
               LogEvento("GESTAO", "SAIDA_TEMPO", "ticket=" + IntegerToString((long)ticket) + " idadeSeg=" + IntegerToString(idadeSeg) +
                         " lucroMoeda=" + DoubleToString(lucroMoeda, 2) + " modo=" + EnumToString(ModoSaidaTempo));
               ulong t0 = GetTickCount64();
               ResetLastError();
               bool okc = trade.PositionClose(ticket);
               int err = GetLastError();
               LogOrdem("CLOSE", compra ? "BUY" : "SELL", ticket, 0, 0.0, 1, vol, cotaAtual, 0.0, 0.0, 0.0,
                        trade.ResultRetcode(), trade.ResultRetcodeDescription(), trade.ResultPrice(), 0.0, GetTickCount64() - t0, err,
                        okc ? "SAIDA_TEMPO" : "SAIDA_TEMPO_FALHA");
               if(!okc) PrintFormat("[GESTAO] Saida por tempo falhou: %u (%s)", trade.ResultRetcode(), trade.ResultRetcodeDescription());
            }
         }
      }

      // Protecoes desta versao: SL principal (UsarStopLoss), stop de emergencia monetario (UsarStopIndependente)
      // e saida por tempo (UsarSaidaTempo). Nao existe BE automatico de SL nem trailing.
   }
}

//+------------------------------------------------------------------+
//| UTILITARIOS DE NORMALIZACAO                                      |
//+------------------------------------------------------------------+
double NormalizarPreco(double preco)
{
   double tick = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   if(tick > 0.0) preco = MathRound(preco / tick) * tick;
   return NormalizeDouble(preco, digitos);
}

double NormalizarLote(double lote)
{
   double vMin  = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
   double vMax  = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
   double vStep = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
   if(vStep <= 0.0) return 0.0;
   lote = MathFloor(lote / vStep + 1e-9) * vStep;
   if(lote < vMin) return 0.0;
   if(lote > vMax) lote = vMax;
   int casas = 0;
   for(double s = vStep; s < 1.0 && casas < 8; s *= 10.0) casas++;
   return NormalizeDouble(lote, casas);
}

//+------------------------------------------------------------------+
//| METRICAS                                                         |
//+------------------------------------------------------------------+
double LerATR(int shift)
{
   if(handleATR == INVALID_HANDLE) return 0.0;
   if(BarsCalculated(handleATR) <= shift + 1) return 0.0;
   double buf[]; ArraySetAsSeries(buf, true);
   if(CopyBuffer(handleATR, 0, shift, 1, buf) < 1) return 0.0;
   return buf[0];
}

void CalcularMetricas(SMetricas &m)
{
   m.valido = false;
   m.t = iTime(_Symbol, _Period, 1);
   m.o = iOpen(_Symbol, _Period, 1);
   m.h = iHigh(_Symbol, _Period, 1);
   m.l = iLow(_Symbol, _Period, 1);
   m.c = iClose(_Symbol, _Period, 1);
   m.range = m.h - m.l;
   m.vol = iTickVolume(_Symbol, _Period, 1);

   int per = MathMax(1, VolumePeriodo);
   double soma = 0.0; int cnt = 0;
   for(int i = 2; i <= per + 1; i++)
   {
      long v = iTickVolume(_Symbol, _Period, i);
      if(v > 0) { soma += (double)v; cnt++; }
   }
   g_volMedia = (cnt > 0) ? soma / cnt : 0.0;
   m.volRel = (g_volMedia > 0.0) ? ((double)m.vol / g_volMedia) : 1.0;

   m.atr    = LerATR(1);
   m.atrAnt = LerATR(2);
   m.expansao = (m.atrAnt > 0.0) ? (m.range / m.atrAnt) : 0.0;
   m.clv      = (m.range > 0.0) ? ((m.c - m.l) / m.range) : 0.5;
   m.corpo    = (m.range > 0.0) ? (MathAbs(m.c - m.o) / m.range) : 0.0;
   m.pavioSup = (m.range > 0.0) ? ((m.h - MathMax(m.o, m.c)) / m.range) : 0.0;
   m.pavioInf = (m.range > 0.0) ? ((MathMin(m.o, m.c) - m.l) / m.range) : 0.0;

   int n = MathMax(3, LiqLookback);
   int ih = iHighest(_Symbol, _Period, MODE_HIGH, n, 2);
   int il = iLowest(_Symbol, _Period, MODE_LOW, n, 2);
   m.hhPrev = (ih >= 0) ? iHigh(_Symbol, _Period, ih) : 0.0;
   m.llPrev = (il >= 0) ? iLow(_Symbol, _Period, il) : 0.0;

   m.ema = 0.0; m.emaSlope = 0.0; m.tend = 0;
   if(handleEMA != INVALID_HANDLE)
   {
      double b[]; ArraySetAsSeries(b, true);
      if(CopyBuffer(handleEMA, 0, 1, 4, b) == 4)
      {
         m.ema = b[0];
         m.emaSlope = b[0] - b[3];
         if(m.c > b[0] && m.emaSlope >= 0.0)      m.tend = 1;
         else if(m.c < b[0] && m.emaSlope <= 0.0) m.tend = -1;
      }
   }
   m.valido = (m.atr > 0.0 && m.atrAnt > 0.0 && m.range > 0.0);
}

void AvaliarSetups(SMetricas &m)
{
   m.sDispC = 0.0; m.sDispV = 0.0; m.sSwC = 0.0; m.sSwV = 0.0;
   m.fDispC = ""; m.fDispV = ""; m.fSwC = ""; m.fSwV = "";
   m.melhorDir = 0; m.melhorSetup = 0; m.melhorScore = 0.0;
   m.motivo = "";

   if(!m.valido)
   {
      m.fDispC = "SEM_ATR"; m.fDispV = "SEM_ATR"; m.fSwC = "SEM_ATR"; m.fSwV = "SEM_ATR";
      m.decisao = "SEM_DADOS";
      return;
   }

   double corpoMin = ForcaMinimaCorpoPerc / 100.0;
   bool bull = (m.c > m.o), bear = (m.c < m.o);
   bool volOk = (VolumeRelMinimo <= 0.0 || m.volRel >= VolumeRelMinimo);
   bool tUp = (!UsarFiltroTendencia || m.tend == 1);
   bool tDn = (!UsarFiltroTendencia || m.tend == -1);
   double sVol = Cl(m.volRel / 2.0);

   // ---------- Setup 1: deslocamento ----------
   if(UsarSetupDeslocamento)
   {
      string f = "";
      if(!bull) AddF(f, "COR");
      if(m.clv < ClvThreshold) AddF(f, "CLV");
      if(m.corpo < corpoMin) AddF(f, "CORPO");
      if(m.expansao < ExpansaoMinima) AddF(f, "EXP");
      if(ExigirRompimentoEstrutura && !(m.c > m.hhPrev)) AddF(f, "BOS");
      if(!volOk) AddF(f, "VOL");
      if(!tUp) AddF(f, "TEND");
      m.fDispC = f;
      if(f == "")
         m.sDispC = Cl((m.clv - 0.5) / 0.5) * 25.0 + Cl(m.corpo) * 25.0 + Cl(m.expansao / 2.5) * 25.0 + sVol * 15.0
                    + ((m.c > m.hhPrev) ? 10.0 : 0.0);

      f = "";
      if(!bear) AddF(f, "COR");
      if((1.0 - m.clv) < ClvThreshold) AddF(f, "CLV");
      if(m.corpo < corpoMin) AddF(f, "CORPO");
      if(m.expansao < ExpansaoMinima) AddF(f, "EXP");
      if(ExigirRompimentoEstrutura && !(m.c < m.llPrev)) AddF(f, "BOS");
      if(!volOk) AddF(f, "VOL");
      if(!tDn) AddF(f, "TEND");
      m.fDispV = f;
      if(f == "")
         m.sDispV = Cl(((1.0 - m.clv) - 0.5) / 0.5) * 25.0 + Cl(m.corpo) * 25.0 + Cl(m.expansao / 2.5) * 25.0 + sVol * 15.0
                    + ((m.c < m.llPrev) ? 10.0 : 0.0);
   }
   else { m.fDispC = "OFF"; m.fDispV = "OFF"; }

   // ---------- Setup 2: sweep de liquidez ----------
   if(UsarSetupSweep)
   {
      double wickMin = SweepWickMinPerc / 100.0;
      double penMin  = SweepPenetracaoMinATR * m.atr;
      double penC = m.llPrev - m.l;   // varreu minimas (liquidez vendedora) -> compra
      double penV = m.h - m.hhPrev;   // varreu maximas (liquidez compradora) -> venda

      string f = "";
      if(!(m.llPrev > 0.0) || penC <= 0.0 || penC < penMin) AddF(f, "SEM_SWEEP");
      else if(m.c <= m.llPrev) AddF(f, "NAO_VOLTOU");
      if(m.pavioInf < wickMin) AddF(f, "PAVIO");
      if(m.expansao < SweepExpansaoMinima) AddF(f, "RANGE");
      if(!volOk) AddF(f, "VOL");
      if(!tUp) AddF(f, "TEND");
      m.fSwC = f;
      if(f == "")
         m.sSwC = Cl(m.pavioInf) * 30.0 + Cl(penC / (0.5 * m.atr)) * 10.0 + Cl((m.clv - 0.5) / 0.5) * 20.0
                  + Cl(m.expansao / 2.0) * 20.0 + sVol * 20.0;

      f = "";
      if(!(m.hhPrev > 0.0) || penV <= 0.0 || penV < penMin) AddF(f, "SEM_SWEEP");
      else if(m.c >= m.hhPrev) AddF(f, "NAO_VOLTOU");
      if(m.pavioSup < wickMin) AddF(f, "PAVIO");
      if(m.expansao < SweepExpansaoMinima) AddF(f, "RANGE");
      if(!volOk) AddF(f, "VOL");
      if(!tDn) AddF(f, "TEND");
      m.fSwV = f;
      if(f == "")
         m.sSwV = Cl(m.pavioSup) * 30.0 + Cl(penV / (0.5 * m.atr)) * 10.0 + Cl(((1.0 - m.clv) - 0.5) / 0.5) * 20.0
                  + Cl(m.expansao / 2.0) * 20.0 + sVol * 20.0;
   }
   else { m.fSwC = "OFF"; m.fSwV = "OFF"; }

   // ---------- melhor candidato ----------
   double best = 0.0;
   if(m.sDispC > best) { best = m.sDispC; m.melhorDir = 1;  m.melhorSetup = 1; }
   if(m.sDispV > best) { best = m.sDispV; m.melhorDir = -1; m.melhorSetup = 1; }
   if(m.sSwC   > best) { best = m.sSwC;   m.melhorDir = 1;  m.melhorSetup = 2; }
   if(m.sSwV   > best) { best = m.sSwV;   m.melhorDir = -1; m.melhorSetup = 2; }
   m.melhorScore = best;

   if(best <= 0.0)                     m.decisao = "SEM_SETUP";
   else if(best < ScoreMinimoEntrada)  m.decisao = "SCORE_ABAIXO";
   else                                m.decisao = "SINAL";
}

//+------------------------------------------------------------------+
//| AVALIACAO DA BARRA FECHADA                                       |
//+------------------------------------------------------------------+
void AvaliarBarra(bool temPos)
{
   g_atrCache = LerATR(1);
   CalcularMetricas(g_m);
   AvaliarSetups(g_m);

   if(g_m.valido && g_m.melhorDir != 0 && g_m.melhorScore >= ScoreMinimoEntrada)
   {
      if(temPos)
      {
         g_m.decisao = "SINAL_IGNORADO"; g_m.motivo = "POSICAO ABERTA";
         LogSinal("IGNORADO", g_m.melhorDir, g_m.melhorSetup, g_m.melhorScore, g_m.motivo, 0);
      }
      else if(g_bootBarra)
      {
         g_m.decisao = "SINAL_IGNORADO"; g_m.motivo = "BARRA INICIAL";
         LogSinal("IGNORADO", g_m.melhorDir, g_m.melhorSetup, g_m.melhorScore, g_m.motivo, 0);
      }
      else
      {
         g_p.ativo = true;
         g_p.dir = g_m.melhorDir;
         g_p.setup = g_m.melhorSetup;
         g_p.score = g_m.melhorScore;
         g_p.extremo = (g_m.melhorSetup == 2) ? ((g_m.melhorDir > 0) ? g_m.l : g_m.h) : 0.0;
         g_p.barra = g_m.t;
         g_p.expira = iTime(_Symbol, _Period, 0) + ValidadeSinalSeg;
         g_p.prox = 0;
         g_p.tentativas = 0;
         g_p.ultMotivo = "";
         LogSinal("CRIADO", g_p.dir, g_p.setup, g_p.score, "", 0);
         MarcarSinal(g_p.dir, g_p.setup, g_p.score);
      }
   }
   g_bootBarra = false;

   LogBarra(temPos);
   DesenharNiveis();
}

void CancelarPendente(string motivo)
{
   LogSinal("CANCELADO", g_p.dir, g_p.setup, g_p.score, motivo, g_p.tentativas);
   g_p.ativo = false;
}

void ProcessarSinalPendente()
{
   if(TimeCurrent() > g_p.expira)
   {
      LogSinal("EXPIRADO", g_p.dir, g_p.setup, g_p.score, g_p.ultMotivo, g_p.tentativas);
      g_p.ativo = false;
      return;
   }
   if(g_motGate != "")
   {
      if(g_motGate != g_p.ultMotivo)
      {
         g_p.ultMotivo = g_motGate;
         LogSinal("BLOQUEADO", g_p.dir, g_p.setup, g_p.score, g_motGate, g_p.tentativas);
      }
      SetEstado(ESTADO_BLOQUEADO, g_motGate);
      return;
   }
   if(TimeCurrent() < g_p.prox) return;

   g_p.tentativas++;
   SetEstado(ESTADO_AGUARDANDO, "EXECUTANDO SINAL");
   ENUM_ORDER_TYPE tp = (g_p.dir > 0) ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
   int r = AbrirOrdem(tp, g_p.setup, g_p.score, g_p.extremo, g_p.tentativas);
   if(r == 1)
   {
      LogSinal("EXECUTADO", g_p.dir, g_p.setup, g_p.score, "", g_p.tentativas);
      g_p.ativo = false;
   }
   else if(r < 0 || g_p.tentativas >= MaxTentativas)
   {
      LogSinal("FALHOU", g_p.dir, g_p.setup, g_p.score, g_falha, g_p.tentativas);
      g_p.ativo = false;
   }
   else g_p.prox = TimeCurrent() + 1;
}

//+------------------------------------------------------------------+
//| ORDENS                                                           |
//+------------------------------------------------------------------+
bool NiveisOrdem(ENUM_ORDER_TYPE tipo, int setup, double extremo, double &entry, double &sl, double &dist, string &motivo)
{
   double atr = LerATR(1);
   bool buy = (tipo == ORDER_TYPE_BUY);
   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID), ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   if(bid <= 0.0 || ask <= 0.0) { motivo = "SEM COTACAO"; return false; }
   entry = buy ? ask : bid;

   if(!UsarStopLoss) { sl = 0.0; dist = 0.0; return true; }   // ordem sem SL

   dist = DistanciaStopBase(atr, motivo);
   if(dist <= 0.0) return false;

   if(UsarStopEstrutural && ModoStopLoss == SL_ATR && setup == 2 && extremo > 0.0 && atr > 0.0)
   {
      double slEst = buy ? extremo - BufferStopATR * atr : extremo + BufferStopATR * atr;
      double dEst = MathAbs(entry - slEst);
      if(StopMaxATR > 0.0 && dEst > StopMaxATR * atr) { motivo = "STOP ESTRUTURAL LONGO"; return false; }
      dist = MathMax(dEst, 0.8 * atr);
   }

   // stop level + spread: o servidor mede o SL contra o lado oposto da cotacao
   double spread = ask - bid;
   long stopsLvl = SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL);
   double minD = (stopsLvl + 2) * ponto + spread;
   if(dist < minD) dist = minD;

   int dir = buy ? 1 : -1;
   sl = NormalizarPreco(entry - dir * dist);
   dist = MathAbs(entry - sl);
   return true;
}

double CalcularLote(double dist, string &mot)
{
   double lote;
   if(ModoLote == LOTE_FIXO) lote = NormalizarLote(FixedLot);
   else
   {
      if(dist <= 0.0) { mot = "SEM STOP PARA CALCULAR RISCO"; return 0.0; }
      double tickSize  = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
      double tickValue = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE_LOSS);
      if(tickValue <= 0.0) tickValue = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE);
      if(tickSize <= 0.0 || tickValue <= 0.0) { mot = "TICK VALUE INVALIDO"; return 0.0; }
      double perdaPorLote = (dist / tickSize) * tickValue;
      double riscoMoeda = (ModoLote == LOTE_RISCO_DINHEIRO) ? RiscoDinheiro
                                                            : AccountInfoDouble(ACCOUNT_BALANCE) * (RiscoPorOperacao / 100.0);
      lote = NormalizarLote(riscoMoeda / perdaPorLote);
   }
   if(LoteMaximo > 0.0 && lote > LoteMaximo) lote = NormalizarLote(LoteMaximo);
   if(lote <= 0.0) mot = "LOTE INVALIDO/RISCO BAIXO";
   return lote;
}

// take profit: RR | pontos | dinheiro | % do saldo (0 = sem TP)
double CalcularTP(bool buy, double entry, double dist, double lote)
{
   if(!UsarTakeProfit) return 0.0;
   double d = 0.0;
   if(ModoTakeProfit == TP_RR)            d = dist * RiskRewardMinimo;
   else if(ModoTakeProfit == TP_PONTOS)   d = TakeProfitValor * ponto;
   else if(ModoTakeProfit == TP_DINHEIRO) d = DinheiroParaDistancia(TakeProfitValor, lote);
   else                                   d = DinheiroParaDistancia(PercentualParaDinheiro(TakeProfitValor), lote);
   if(d <= 0.0) return 0.0;
   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID), ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   long lvl = SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL);
   double minD = (lvl + 2) * ponto + (ask - bid);
   if(d < minD) d = minD;
   return NormalizarPreco(entry + (buy ? 1 : -1) * d);
}

void TrocarFilling()
{
   g_fill++;
   switch(g_fill % 3)
   {
      case 0: trade.SetTypeFilling(ORDER_FILLING_FOK);    break;
      case 1: trade.SetTypeFilling(ORDER_FILLING_IOC);    break;
      default: trade.SetTypeFilling(ORDER_FILLING_RETURN); break;
   }
}

// retorna 1 = aberta | 0 = tentar de novo | -1 = abortar sinal
int AbrirOrdem(ENUM_ORDER_TYPE tipo, int setup, double score, double extremo, int tentativa)
{
   double entry = 0, sl = 0, tp = 0, dist = 0;
   string mot = "";
   bool buy = (tipo == ORDER_TYPE_BUY);
   string tipoStr = buy ? "BUY" : "SELL";

   if(!NiveisOrdem(tipo, setup, extremo, entry, sl, dist, mot))
   {
      g_falha = mot;
      LogOrdem("OPEN_ABORT", tipoStr, 0, setup, score, tentativa, 0.0, entry, sl, tp, dist / ponto, 0, "", 0.0, 0.0, 0, 0, mot);
      return -1;
   }

   double lote = CalcularLote(dist, mot);
   if(lote <= 0.0)
   {
      g_falha = mot;
      LogOrdem("OPEN_ABORT", tipoStr, 0, setup, score, tentativa, 0.0, entry, sl, tp, dist / ponto, 0, "", 0.0, 0.0, 0, 0, mot);
      return -1;
   }
   tp = CalcularTP(buy, entry, dist, lote);

   double margem = 0.0;
   if(OrderCalcMargin(tipo, _Symbol, lote, entry, margem) && margem > AccountInfoDouble(ACCOUNT_MARGIN_FREE))
   {
      g_falha = "MARGEM INSUFICIENTE";
      LogOrdem("OPEN_ABORT", tipoStr, 0, setup, score, tentativa, lote, entry, sl, tp, dist / ponto, 0, "", 0.0, 0.0, 0, 0, g_falha);
      return -1;
   }

   string com = StringFormat("FV %s %s %.0f", buy ? "B" : "S", (setup == 2) ? "SW" : "DS", score);
   ulong t0 = GetTickCount64();
   ResetLastError();
   double slSend = (InpStopsServidor ? sl : 0.0), tpSend = (InpStopsServidor ? tp : 0.0);   // virtuais: nada vai ao servidor
   bool ok = buy ? trade.Buy(lote, _Symbol, entry, slSend, tpSend, com)
                 : trade.Sell(lote, _Symbol, entry, slSend, tpSend, com);
   int err = GetLastError();
   ulong lat = GetTickCount64() - t0;
   uint rc = trade.ResultRetcode();
   bool sucesso = (ok && (rc == TRADE_RETCODE_DONE || rc == TRADE_RETCODE_PLACED || rc == TRADE_RETCODE_DONE_PARTIAL));
   double pe = trade.ResultPrice();
   double slip = (pe > 0.0) ? (pe - entry) / ponto : 0.0;

   LogOrdem("OPEN", tipoStr, trade.ResultOrder(), setup, score, tentativa, lote, entry, sl, tp, dist / ponto, rc,
            trade.ResultRetcodeDescription(), pe, slip, lat, err, com);

   if(sucesso)
   {
      if(!InpStopsServidor)
         LZV_Register((long)MagicNumber, tp, sl);
      ultimoTradeTime = TimeCurrent();
      g_ultEntrada = TimeCurrent();
      g_ultSetup = setup;
      g_ultScore = score;
      g_ultRisco = dist;
      return 1;
   }

   g_falha = StringFormat("retcode=%u %s", rc, trade.ResultRetcodeDescription());
   PrintFormat("[ORDEM] Falha: retcode=%u (%s)", rc, trade.ResultRetcodeDescription());
   if(rc == TRADE_RETCODE_INVALID_FILL) TrocarFilling();
   bool retry = (rc == TRADE_RETCODE_REQUOTE || rc == TRADE_RETCODE_PRICE_CHANGED || rc == TRADE_RETCODE_PRICE_OFF ||
                 rc == TRADE_RETCODE_REJECT || rc == TRADE_RETCODE_TIMEOUT || rc == TRADE_RETCODE_CONNECTION ||
                 rc == TRADE_RETCODE_TOO_MANY_REQUESTS || rc == TRADE_RETCODE_INVALID_FILL);
   return retry ? 0 : -1;
}

//+------------------------------------------------------------------+
//| EVENTOS DE TRADE                                                 |
//+------------------------------------------------------------------+
void OnTradeTransaction(const MqlTradeTransaction &trans, const MqlTradeRequest &request, const MqlTradeResult &result)
{
   long magic = -1;
   if(trans.type == TRADE_TRANSACTION_REQUEST) magic = (long)request.magic;
   else if(trans.deal > 0 && HistoryDealSelect(trans.deal)) magic = HistoryDealGetInteger(trans.deal, DEAL_MAGIC);
   bool doEA = (magic == (long)MagicNumber);

   string sim = (trans.type == TRADE_TRANSACTION_REQUEST) ? request.symbol : trans.symbol;
   string l = EnumToString(trans.type) + ";" + IntegerToString((long)trans.deal) + ";" + IntegerToString((long)trans.order) + ";" +
              cS(sim) + ";" + EnumToString(trans.order_type) + ";" + EnumToString(trans.order_state) + ";" +
              EnumToString(trans.deal_type) + ";" + cP(trans.price) + ";" + cP(trans.price_sl) + ";" + cP(trans.price_tp) + ";" +
              cN(trans.volume, 2) + ";" + IntegerToString((long)trans.position) + ";" + IntegerToString(magic) + ";";
   if(trans.type == TRADE_TRANSACTION_REQUEST)
   {
      l += EnumToString(request.action) + ";" + cN(request.volume, 2) + ";" + cP(request.price) + ";" + cP(request.sl) + ";" +
           cP(request.tp) + ";" + IntegerToString((long)request.deviation) + ";" + cS(request.comment) + ";" +
           IntegerToString((long)result.retcode) + ";" + IntegerToString((long)result.deal) + ";" +
           IntegerToString((long)result.order) + ";" + cN(result.volume, 2) + ";" + cP(result.price) + ";" +
           cP(result.bid) + ";" + cP(result.ask) + ";" + cS(result.comment) + ";";
   }
   else l += ";;;;;;;;;;;;;;;";
   l += cB(doEA);
   LogLinha(LOG_TRANSACOES, l);

   if(trans.type == TRADE_TRANSACTION_DEAL_ADD && doEA) ProcessarDeal(trans.deal);
}

void ProcessarDeal(ulong deal)
{
   if(!HistoryDealSelect(deal)) return;
   long tipo = HistoryDealGetInteger(deal, DEAL_TYPE);
   if(tipo != DEAL_TYPE_BUY && tipo != DEAL_TYPE_SELL) return;
   long ent = HistoryDealGetInteger(deal, DEAL_ENTRY);

   if(ent == DEAL_ENTRY_IN) { RecalcularDia(); return; }
   if(!(ent == DEAL_ENTRY_OUT || ent == DEAL_ENTRY_OUT_BY || ent == DEAL_ENTRY_INOUT)) return;

   ulong pid = (ulong)HistoryDealGetInteger(deal, DEAL_POSITION_ID);
   bool posBuy = (tipo == DEAL_TYPE_SELL);   // deal de venda fecha compra
   double px = HistoryDealGetDouble(deal, DEAL_PRICE);
   double vol = HistoryDealGetDouble(deal, DEAL_VOLUME);
   double lucro = HistoryDealGetDouble(deal, DEAL_PROFIT);
   double swap = HistoryDealGetDouble(deal, DEAL_SWAP);
   double com = HistoryDealGetDouble(deal, DEAL_COMMISSION) + HistoryDealGetDouble(deal, DEAL_FEE);
   long razao = HistoryDealGetInteger(deal, DEAL_REASON);
   datetime tdeal = (datetime)HistoryDealGetInteger(deal, DEAL_TIME);

   int ti = TrackIdx(pid);
   double open = 0, mfe = 0, mae = 0, score = 0, lucroPts = 0, R = 0;
   long dur = 0;
   string setup = "", saida = "";
   if(ti >= 0)
   {
      open = g_tr[ti].open; mfe = g_tr[ti].mfe; mae = g_tr[ti].mae; score = g_tr[ti].score;
      setup = g_tr[ti].setup; saida = g_tr[ti].saida;
      lucroPts = (posBuy ? (px - open) : (open - px)) / ponto;
      if(g_tr[ti].risco > 0.0) R = lucroPts / (g_tr[ti].risco / ponto);
      dur = (long)(tdeal - g_tr[ti].t0);
   }
   g_ultFech = TimeCurrent();
   RecalcularDia();

   string l = IntegerToString((long)deal) + ";" + IntegerToString((long)pid) + ";" + (posBuy ? "BUY" : "SELL") + ";" + cN(vol, 2) + ";" +
              cP(open) + ";" + cP(px) + ";" + cN(lucro, 2) + ";" + cN(swap, 2) + ";" + cN(com, 2) + ";" + cN(lucro + swap + com, 2) + ";" +
              cN(lucroPts, 1) + ";" + cN(R, 2) + ";" + IntegerToString(dur) + ";" + cN(mfe, 1) + ";" + cN(mae, 1) + ";" + cS(setup) + ";" +
              cN(score, 1) + ";" + RazaoDeal(razao) + ";" + cS(saida) + ";" + cN(g_pnlDia, 2) + ";" + IntegerToString(g_tradesHoje);
   LogLinha(LOG_NEGOCIOS, l);
   if(ti >= 0) TrackRemove(ti);
}

//+------------------------------------------------------------------+
//| LOGS ESPECIFICOS                                                 |
//+------------------------------------------------------------------+
void LogTick()
{
   if(!TelemetriaAtiva || !LogTicks) return;
   MqlTick tk;
   if(!SymbolInfoTick(_Symbol, tk)) { LogErro("SymbolInfoTick", GetLastError(), "LogTick"); return; }
   if(LogTickIntervaloMs > 0 && g_ultTickMsc > 0 && (tk.time_msc - g_ultTickMsc) < LogTickIntervaloMs) return;
   g_ultTickMsc = tk.time_msc;
   string l = IntegerToString((long)g_tickN) + ";" + IntegerToString(tk.time_msc) + ";" + cP(tk.bid) + ";" + cP(tk.ask) + ";" + cP(tk.last) + ";" +
              cN(spreadPontos, 1) + ";" + IntegerToString((long)tk.volume) + ";" + cN(tk.volume_real, 2) + ";" + IntegerToString((long)tk.flags) + ";" +
              EstadoNome(estadoAtual) + ";" + cS(motivoBloqueio) + ";" + IntegerToString(g_nPos) + ";" + cP(g_atrCache) + ";" + cP(g_m.ema) + ";" +
              cLim() + ";" + cB(g_p.ativo);
   LogLinha(LOG_TICKS, l);
}

void LogBarra(bool temPos)
{
   if(!TelemetriaAtiva) return;
   string l = Ts(g_m.t) + ";" + cP(g_m.o) + ";" + cP(g_m.h) + ";" + cP(g_m.l) + ";" + cP(g_m.c) + ";" + IntegerToString(g_m.vol) + ";" +
              cN(g_m.volRel, 2) + ";" + cP(g_m.range) + ";" + cP(g_m.atr) + ";" + cP(g_m.atrAnt) + ";" + cN(g_m.expansao, 2) + ";" +
              cN(g_m.clv, 3) + ";" + cN(g_m.corpo, 3) + ";" + cN(g_m.pavioSup, 3) + ";" + cN(g_m.pavioInf, 3) + ";" +
              cP(g_m.hhPrev) + ";" + cP(g_m.llPrev) + ";" + cP(g_m.ema) + ";" + cN(g_m.emaSlope, digitos) + ";" + IntegerToString(g_m.tend) + ";" +
              cN(g_m.sDispC, 1) + ";" + cN(g_m.sDispV, 1) + ";" + cN(g_m.sSwC, 1) + ";" + cN(g_m.sSwV, 1) + ";" +
              cS(g_m.fDispC) + ";" + cS(g_m.fDispV) + ";" + cS(g_m.fSwC) + ";" + cS(g_m.fSwV) + ";" +
              IntegerToString(g_m.melhorDir) + ";" + SetupNome(g_m.melhorSetup) + ";" + cN(g_m.melhorScore, 1) + ";" +
              cS(g_m.decisao) + ";" + cS(g_m.motivo) + ";" + cN(spreadPontos, 1) + ";" + cB(temPos);
   LogLinha(LOG_BARRAS, l);
}

void LogSinal(string ev, int dir, int setup, double score, string motivo, int tent)
{
   if(!TelemetriaAtiva) return;
   string l = Ts(g_m.t) + ";" + cS(ev) + ";" + IntegerToString(dir) + ";" + SetupNome(setup) + ";" + cN(score, 1) + ";" +
              cN(ScoreMinimoEntrada, 1) + ";" + cS(motivo) + ";" + IntegerToString(tent) + ";" + cP(g_bid) + ";" + cP(g_ask) + ";" +
              cN(spreadPontos, 1) + ";" + cLim() + ";" + EstadoNome(estadoAtual);
   LogLinha(LOG_SINAIS, l);
}

void LogOrdem(string acao, string tipo, ulong ticket, int setup, double score, int tent, double lote, double preco, double sl, double tp,
              double distPts, uint rc, string rd, double pexec, double slip, ulong lat, int err, string com)
{
   if(!TelemetriaAtiva) return;
   string l = cS(acao) + ";" + tipo + ";" + IntegerToString((long)ticket) + ";" + SetupNome(setup) + ";" + cN(score, 1) + ";" +
              IntegerToString(tent) + ";" + cN(lote, 2) + ";" + cP(preco) + ";" + cP(sl) + ";" + cP(tp) + ";" + cN(distPts, 1) + ";" +
              cP(g_bid) + ";" + cP(g_ask) + ";" + cN(spreadPontos, 1) + ";" + IntegerToString((long)rc) + ";" + cS(rd) + ";" +
              cP(pexec) + ";" + cN(slip, 1) + ";" + IntegerToString((long)lat) + ";" + IntegerToString(err) + ";" + cS(com);
   LogLinha(LOG_ORDENS, l);
}

void LogPosicao(ulong ticket, bool compra, double vol, double pOpen, double sl, double tp, double cota, double lucro, double swap,
                double lucroPts, double riscoPts, STrack &tr)
{
   if(!TelemetriaAtiva) return;
   if(LogPosicaoIntervaloMs > 0 && (GetTickCount64() - g_ultPosMs) < (ulong)LogPosicaoIntervaloMs) return;
   g_ultPosMs = GetTickCount64();
   double R = (riscoPts > 0.0) ? lucroPts / riscoPts : 0.0;
   string l = IntegerToString((long)ticket) + ";" + (compra ? "BUY" : "SELL") + ";" + cN(vol, 2) + ";" + cP(pOpen) + ";" + cP(sl) + ";" + cP(tp) + ";" +
              cP(cota) + ";" + cN(lucro, 2) + ";" + cN(swap, 2) + ";" + cN(lucroPts, 1) + ";" + cN(riscoPts, 1) + ";" + cN(R, 2) + ";" +
              cN(tr.mfe, 1) + ";" + cN(tr.mae, 1) + ";" + IntegerToString((long)(TimeCurrent() - tr.t0)) + ";" +
              cP(g_bid) + ";" + cP(g_ask);
   LogLinha(LOG_POSICOES, l);
}

void LogConta()
{
   string l = cN(AccountInfoDouble(ACCOUNT_BALANCE), 2) + ";" + cN(AccountInfoDouble(ACCOUNT_EQUITY), 2) + ";" +
              cN(AccountInfoDouble(ACCOUNT_PROFIT), 2) + ";" + cN(AccountInfoDouble(ACCOUNT_MARGIN), 2) + ";" +
              cN(AccountInfoDouble(ACCOUNT_MARGIN_FREE), 2) + ";" + cN(AccountInfoDouble(ACCOUNT_MARGIN_LEVEL), 2) + ";" +
              IntegerToString(PositionsTotal()) + ";" + IntegerToString(g_nPos) + ";" + IntegerToString(OrdersTotal()) + ";" +
              cN(g_pnlDia, 2) + ";" + IntegerToString(g_tradesHoje) + ";" + IntegerToString(g_perdasConsec) + ";" +
              cB(f_conn) + ";" + cB(TerminalInfoInteger(TERMINAL_TRADE_ALLOWED) != 0) + ";" +
              IntegerToString((long)TerminalInfoInteger(TERMINAL_PING_LAST));
   LogLinha(LOG_CONTA, l);
}

void LogGrafico(string ev, long id, long lp, double dp, string sp, string extra = "")
{
   if(!TelemetriaAtiva) return;
   string l = cS(ev) + ";" + IntegerToString(id) + ";" + IntegerToString(lp) + ";" + cN(dp, 4) + ";" + cS(sp) + ";" +
              IntegerToString(ChartGetInteger(0, CHART_SCALE)) + ";" + IntegerToString(ChartGetInteger(0, CHART_FIRST_VISIBLE_BAR)) + ";" +
              IntegerToString(ChartGetInteger(0, CHART_VISIBLE_BARS)) + ";" + cP(ChartGetDouble(0, CHART_PRICE_MIN)) + ";" +
              cP(ChartGetDouble(0, CHART_PRICE_MAX)) + ";" + IntegerToString(ChartGetInteger(0, CHART_WIDTH_IN_PIXELS)) + ";" +
              IntegerToString(ChartGetInteger(0, CHART_HEIGHT_IN_PIXELS)) + ";" + EnumToString(_Period) + ";" + _Symbol + ";" + cS(extra);
   LogLinha(LOG_GRAFICO, l);
}

//+------------------------------------------------------------------+
//| GRAFICO: eventos, niveis e marcas                                |
//+------------------------------------------------------------------+
string EventoGraficoNome(int id)
{
   switch(id)
   {
      case CHARTEVENT_KEYDOWN:        return "KEYDOWN";
      case CHARTEVENT_MOUSE_MOVE:     return "MOUSE_MOVE";
      case CHARTEVENT_OBJECT_CREATE:  return "OBJECT_CREATE";
      case CHARTEVENT_OBJECT_CHANGE:  return "OBJECT_CHANGE";
      case CHARTEVENT_OBJECT_DELETE:  return "OBJECT_DELETE";
      case CHARTEVENT_CLICK:          return "CLICK";
      case CHARTEVENT_OBJECT_CLICK:   return "OBJECT_CLICK";
      case CHARTEVENT_OBJECT_DRAG:    return "OBJECT_DRAG";
      case CHARTEVENT_OBJECT_ENDEDIT: return "OBJECT_ENDEDIT";
      case CHARTEVENT_CHART_CHANGE:   return "CHART_CHANGE";
   }
   if(id >= CHARTEVENT_CUSTOM) return "CUSTOM+" + IntegerToString(id - CHARTEVENT_CUSTOM);
   return "EVENTO_" + IntegerToString(id);
}

bool HudHit(long x, double y)
{
   if(!g_hudOk) return false;
   return (x >= PainelX && x <= PainelX + HUD_W && y >= PainelY && y <= PainelY + 48);
}

void HudToggle(string origem)
{
   if(!g_hudOk) return;
   if(GetTickCount64() - g_ultToggleMs < 300) return;
   g_ultToggleMs = GetTickCount64();
   g_hudMin = !g_hudMin;
   g_hudOk = HudCriar();
   if(g_hudOk) DesenharHud();
   LogGrafico("PAINEL_TOGGLE", 0, 0, 0, origem, g_hudMin ? "MINIMIZADO" : "EXPANDIDO");
}

void OnChartEvent(const int id, const long &lparam, const double &dparam, const string &sparam)
{
   if((id == CHARTEVENT_OBJECT_CLICK || id == CHARTEVENT_CLICK) && HudHit(lparam, dparam)) HudToggle("CLICK_HEADER");
   if(id == CHARTEVENT_KEYDOWN && lparam == 72) HudToggle("TECLA_H");

   if(!TelemetriaAtiva) return;
   if(id == CHARTEVENT_MOUSE_MOVE && !LogMouse) return;
   bool nosso = (StringFind(sparam, OBJ_PREFIX) == 0);
   if(nosso && (id == CHARTEVENT_OBJECT_CREATE || id == CHARTEVENT_OBJECT_DELETE ||
                id == CHARTEVENT_OBJECT_CHANGE || id == CHARTEVENT_OBJECT_DRAG)) return;
   LogGrafico(EventoGraficoNome(id), id, lparam, dparam, sparam);
}

void DesenharNiveis()
{
   if(!DesenharNoGrafico || !g_m.valido) return;
   string nh = OBJ_PREFIX + "LIQ_HI", nl = OBJ_PREFIX + "LIQ_LO";
   if(ObjectFind(0, nh) < 0)
   {
      ObjectCreate(0, nh, OBJ_HLINE, 0, 0, g_m.hhPrev);
      ObjectSetInteger(0, nh, OBJPROP_COLOR, C'138,92,255');
      ObjectSetInteger(0, nh, OBJPROP_STYLE, STYLE_DOT);
      ObjectSetInteger(0, nh, OBJPROP_SELECTABLE, false);
      ObjectSetString(0, nh, OBJPROP_TOOLTIP, "Liquidez: maxima das ultimas barras");
   }
   if(ObjectFind(0, nl) < 0)
   {
      ObjectCreate(0, nl, OBJ_HLINE, 0, 0, g_m.llPrev);
      ObjectSetInteger(0, nl, OBJPROP_COLOR, C'0,229,255');
      ObjectSetInteger(0, nl, OBJPROP_STYLE, STYLE_DOT);
      ObjectSetInteger(0, nl, OBJPROP_SELECTABLE, false);
      ObjectSetString(0, nl, OBJPROP_TOOLTIP, "Liquidez: minima das ultimas barras");
   }
   ObjectSetDouble(0, nh, OBJPROP_PRICE, g_m.hhPrev);
   ObjectSetDouble(0, nl, OBJPROP_PRICE, g_m.llPrev);
}

void MarcarSinal(int dir, int setup, double score)
{
   if(!DesenharNoGrafico) return;
   string n = OBJ_PREFIX + "SIG_" + IntegerToString((long)iTime(_Symbol, _Period, 0));
   datetime t = iTime(_Symbol, _Period, 0);
   double px = (dir > 0) ? iLow(_Symbol, _Period, 1) : iHigh(_Symbol, _Period, 1);
   if(ObjectFind(0, n) < 0)
      ObjectCreate(0, n, (dir > 0) ? OBJ_ARROW_BUY : OBJ_ARROW_SELL, 0, t, px);
   ObjectSetInteger(0, n, OBJPROP_COLOR, (dir > 0) ? C'0,245,160' : C'255,64,96');
   ObjectSetString(0, n, OBJPROP_TOOLTIP, SetupNome(setup) + " score " + DoubleToString(score, 1));
}

//+------------------------------------------------------------------+
//| HUD - PRIMITIVAS                                                 |
//+------------------------------------------------------------------+
uint HC(int r, int g, int b, int a = 255)
{
   return ((uint)a << 24) | ((uint)r << 16) | ((uint)g << 8) | (uint)b;
}

uint HL(uint c1, uint c2, double t)
{
   t = Cl(t);
   int r1 = (int)((c1 >> 16) & 0xFF), g1 = (int)((c1 >> 8) & 0xFF), b1 = (int)(c1 & 0xFF);
   int r2 = (int)((c2 >> 16) & 0xFF), g2 = (int)((c2 >> 8) & 0xFF), b2 = (int)(c2 & 0xFF);
   return HC((int)(r1 + (r2 - r1) * t), (int)(g1 + (g2 - g1) * t), (int)(b1 + (b2 - b1) * t));
}

void HRound(int x1, int y1, int x2, int y2, int r, uint clr)
{
   if(x2 <= x1 || y2 <= y1) return;
   int rr = MathMin(r, MathMin((x2 - x1) / 2, (y2 - y1) / 2));
   if(rr < 1) { g_cv.FillRectangle(x1, y1, x2, y2, clr); return; }
   g_cv.FillRectangle(x1 + rr, y1, x2 - rr, y2, clr);
   g_cv.FillRectangle(x1, y1 + rr, x2, y2 - rr, clr);
   g_cv.FillCircle(x1 + rr, y1 + rr, rr, clr);
   g_cv.FillCircle(x2 - rr, y1 + rr, rr, clr);
   g_cv.FillCircle(x1 + rr, y2 - rr, rr, clr);
   g_cv.FillCircle(x2 - rr, y2 - rr, rr, clr);
}

void HGrad(int x1, int y, int x2, int th, uint c1, uint c2)
{
   int w = x2 - x1;
   if(w <= 0) return;
   for(int x = x1; x < x2; x += 2)
      g_cv.FillRectangle(x, y, MathMin(x + 1, x2), y + th - 1, HL(c1, c2, (double)(x - x1) / w));
}

void HT(int x, int y, string s, uint clr, int sz = 12, bool bold = false, uint al = 0, string font = "")
{
   string fn = PainelFonte;
   if(font == "#NUM") fn = PainelFonteNumeros;
   else if(font != "") fn = font;
   double esc = MathMax(0.6, MathMin(2.0, PainelEscalaFonte));
   int px = (int)MathRound((sz + (sz <= 11 ? 1 : 0)) * esc);
   if(px < 9) px = 9;
   uint peso = bold ? FW_BOLD : (PainelTextoReforcado ? FW_SEMIBOLD : FW_NORMAL);
   g_cv.FontSet(fn, px, peso);
   g_cv.TextOut(x, y, s, clr, al);
}

void HBar(int x, int y, int w, int h, double v01, double thr01, uint clr)
{
   HRound(x, y, x + w, y + h, h / 2, C_TRACK);
   int fw = (int)(w * Cl(v01));
   if(fw >= h) HRound(x, y, x + fw, y + h, h / 2, clr);
   else if(fw > 0) g_cv.FillRectangle(x, y, x + fw, y + h, clr);
   if(thr01 >= 0.0)
   {
      int tx = x + (int)(w * Cl(thr01));
      g_cv.FillRectangle(tx, y - 2, tx + 1, y + h + 2, C_WHITE);
   }
}

void HSecao(int y, string titulo)
{
   HT(18, y, titulo, C_CYAN, 10, true);
   int w = g_cv.TextWidth(titulo);
   HGrad(18 + w + 8, y + 7, HUD_W - 18, 1, C_CYAN, C_BG);
}

void HChip(int x, int y, int w, int h, string rotulo, string valor, uint clr)
{
   HRound(x, y, x + w, y + h, 8, C_CARD);
   HT(x + 10, y + 5, rotulo, C_MUTED, 9);
   HT(x + 10, y + 18, valor, clr, 14, true, 0, "#NUM");
}

void HMetric(int y, string nome, string val, double v01, double thr01, bool pass)
{
   HT(18, y, nome, C_MUTED, 11);
   HBar(112, y + 4, HUD_W - 112 - 76, 9, v01, thr01, pass ? C_GREEN : C_AMBER);
   HT(HUD_W - 18, y, val, pass ? C_GREEN : C_TEXT, 11, true, TA_RIGHT, "#NUM");
}

void HGate(int x, int y, int w, string nome, string valor, bool ok, bool warn = false)
{
   uint c = ok ? C_GREEN : (warn ? C_AMBER : C_RED);
   g_cv.FillCircle(x + 5, y + 8, 6, HL(C_BG, c, 0.25));
   g_cv.FillCircle(x + 5, y + 8, 3, c);
   HT(x + 18, y, nome, C_TEXT, 11);
   HT(x + w, y, valor, ok ? C_MUTED : c, 11, false, TA_RIGHT, "#NUM");
}

bool HudCriar()
{
   int h = g_hudMin ? HUD_H_MIN : HUD_H_FULL;
   g_cv.Destroy();
   if(!g_cv.CreateBitmapLabel(HUD_NAME, PainelX, PainelY, HUD_W, h, COLOR_FORMAT_ARGB_NORMALIZE)) return false;
   ObjectSetInteger(0, HUD_NAME, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, HUD_NAME, OBJPROP_ZORDER, 10);
   return true;
}

//+------------------------------------------------------------------+
//| HUD - DESENHO                                                    |
//+------------------------------------------------------------------+
void DesenharHud()
{
   if(!g_hudOk) return;
   int W = HUD_W;
   int H = g_hudMin ? HUD_H_MIN : HUD_H_FULL;
   double pulso = 0.5 + 0.5 * MathSin((double)GetTickCount() / 450.0);

   g_cv.Erase(0);
   uint borda = HL(HC(20, 90, 140), C_CYAN, pulso);
   HRound(0, 0, W - 1, H - 1, 14, borda);
   HRound(1, 1, W - 2, H - 2, 13, C_BG);

   // ---------- cabecalho ----------
   HT(18, 8, "FLUXO", C_TEXT, 19, true);
   int wf = g_cv.TextWidth("FLUXO");
   HT(18 + wf + 6, 8, "VELAS", C_CYAN, 19, true);
   HT(18, 31, "PURE CANDLE FLOW  |  LIQUIDITY  |  v" + EA_VERSAO, C_MUTED, 9);

   string st; uint sc;
   if(estadoAtual == ESTADO_POSICAO_ABERTA)   { st = "EM POSICAO"; sc = C_GREEN; }
   else if(estadoAtual == ESTADO_BLOQUEADO)   { st = "BLOQUEADO";  sc = (f_cool && f_hora && f_spread && f_conn && f_perm && f_mkt) ? C_RED : C_AMBER; }
   else                                       { st = "ARMADO";     sc = C_CYAN; }
   HRound(W - 130, 12, W - 16, 36, 12, C_CARD);
   g_cv.FillCircle(W - 114, 24, 7, HL(C_CARD, sc, 0.25 + 0.35 * pulso));
   g_cv.FillCircle(W - 114, 24, 4, sc);
   HT(W - 100, 17, st, sc, 11, true);

   HGrad(14, 46, W - 14, 2, C_CYAN, C_VIOLET);
   if(g_hudMin) { g_cv.Update(); return; }

   // ---------- mercado ----------
   HT(18, 56, _Symbol + "  " + StringSubstr(EnumToString(_Period), 7), C_TEXT, 16, true);
   uint cp = (g_bid >= g_prevBid) ? C_GREEN : C_RED;
   HT(W - 18, 52, DoubleToString(g_bid, digitos), cp, 20, true, TA_RIGHT, "#NUM");
   HT(W - 18, 76, "ASK " + DoubleToString(g_ask, digitos), C_MUTED, 10, false, TA_RIGHT, "#NUM");

   double atrPts = (ponto > 0.0) ? g_atrCache / ponto : 0.0;
   HChip(14, 94, 104, 38, "SPREAD (pts)", DoubleToString(spreadPontos, 1), f_spread ? C_GREEN : C_RED);
   HChip(128, 94, 104, 38, "ATR (pts)", DoubleToString(atrPts, 0), C_CYAN);
   HChip(242, 94, 104, 38, "PING (ms)", DoubleToString(TerminalInfoInteger(TERMINAL_PING_LAST) / 1000.0, 0), C_VIOLET);

   // ---------- sinal ----------
   HSecao(142, "SINAL");
   double sBuy = MathMax(g_m.sDispC, g_m.sSwC), sSell = MathMax(g_m.sDispV, g_m.sSwV);
   double thr = ScoreMinimoEntrada / 100.0;
   HT(18, 162, "BUY", C_GREEN, 11, true);
   HBar(60, 166, W - 60 - 70, 10, sBuy / 100.0, thr, C_GREEN);
   HT(W - 18, 162, DoubleToString(sBuy, 1), (sBuy >= ScoreMinimoEntrada) ? C_GREEN : C_TEXT, 11, true, TA_RIGHT, "#NUM");
   HT(18, 184, "SELL", C_RED, 11, true);
   HBar(60, 188, W - 60 - 70, 10, sSell / 100.0, thr, C_RED);
   HT(W - 18, 184, DoubleToString(sSell, 1), (sSell >= ScoreMinimoEntrada) ? C_RED : C_TEXT, 11, true, TA_RIGHT, "#NUM");
   string diag = g_m.decisao;
   if(g_m.melhorSetup > 0) diag += "  " + SetupNome(g_m.melhorSetup);
   else
   {
      string f = (g_m.c >= g_m.o) ? (UsarSetupDeslocamento ? g_m.fDispC : g_m.fSwC) : (UsarSetupDeslocamento ? g_m.fDispV : g_m.fSwV);
      if(f != "") diag += "  falta: " + f;
   }
   if(g_m.motivo != "") diag += "  (" + g_m.motivo + ")";
   HT(18, 206, StringSubstr(diag, 0, 46), C_MUTED, 10);

   // ---------- vela ao vivo ----------
   HSecao(228, "VELA AO VIVO");
   double o = iOpen(_Symbol, _Period, 0), h = iHigh(_Symbol, _Period, 0), l = iLow(_Symbol, _Period, 0), c = iClose(_Symbol, _Period, 0);
   double rg = h - l;
   double clv = (rg > 0.0) ? (c - l) / rg : 0.5;
   bool bull = (c >= o);
   double dclv = bull ? clv : 1.0 - clv;
   double corpo = (rg > 0.0) ? MathAbs(c - o) / rg : 0.0;
   double atr1 = (g_atrCache > 0.0) ? g_atrCache : LerATR(1);
   double ex = (atr1 > 0.0) ? rg / atr1 : 0.0;
   double vr = (g_volMedia > 0.0) ? (double)iTickVolume(_Symbol, _Period, 0) / g_volMedia : 0.0;
   HMetric(248, bull ? "CLV (alta)" : "CLV (baixa)", DoubleToString(dclv, 2), dclv, ClvThreshold, dclv >= ClvThreshold);
   HMetric(270, "CORPO", DoubleToString(corpo * 100.0, 0) + "%", corpo, ForcaMinimaCorpoPerc / 100.0, corpo >= ForcaMinimaCorpoPerc / 100.0);
   HMetric(292, "EXPANSAO", DoubleToString(ex, 2) + "x", ex / 3.0, ExpansaoMinima / 3.0, ex >= ExpansaoMinima);
   HMetric(314, "VOLUME REL", DoubleToString(vr, 2) + "x", vr / 2.0, VolumeRelMinimo / 2.0, (VolumeRelMinimo <= 0.0 || vr >= VolumeRelMinimo));

   // ---------- portoes ----------
   HSecao(342, "PORTOES");
   int cx1 = 18, cx2 = 190, cw = 152;
   HGate(cx1, 362, cw, "CONEXAO", f_conn ? "OK" : "OFF", f_conn);
   HGate(cx1, 384, cw, "TRADING", f_perm ? "OK" : "OFF", f_perm);
   HGate(cx1, 406, cw, "MERCADO", f_mkt ? "ABERTO" : "FECHADO", f_mkt);
   HGate(cx1, 428, cw, "HORARIO", f_hora ? "OK" : "FORA", f_hora, true);
   double lim = LimiteSpreadPts();
   HGate(cx2, 362, cw, "SPREAD", (lim > 1.0e8) ? DoubleToString(spreadPontos, 0) : DoubleToString(spreadPontos, 0) + "/" + DoubleToString(lim, 0), f_spread);
   datetime ref = (datetime)MathMax((double)ultimoTradeTime, (double)g_ultFech);
   long restCool = (ref > 0) ? (long)CooldownSegundos - (long)(TimeCurrent() - ref) : 0;
   HGate(cx2, 384, cw, "COOLDOWN", f_cool ? "OK" : IntegerToString(restCool) + "s", f_cool, true);
   HGate(cx2, 406, cw, "LIMITE DIA", f_dia ? "OK" : "ATINGIDO", f_dia);
   string tdS = (g_m.tend == 1) ? "ALTA" : ((g_m.tend == -1) ? "BAIXA" : "NEUTRA");
   HGate(cx2, 428, cw, "TENDENCIA", UsarFiltroTendencia ? tdS : "OFF", (!UsarFiltroTendencia || g_m.tend != 0), true);

   // ---------- posicao ----------
   HSecao(456, "POSICAO");
   HRound(14, 474, W - 14, 522, 10, C_CARD);
   bool achou = false;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      if(!(positionInfo.SelectByIndex(i) && positionInfo.Magic() == MagicNumber && positionInfo.Symbol() == _Symbol)) continue;
      achou = true;
      bool compra = (positionInfo.PositionType() == POSITION_TYPE_BUY);
      double po = positionInfo.PriceOpen(), sl = positionInfo.StopLoss(), tp = positionInfo.TakeProfit();
      double px = compra ? g_bid : g_ask;
      double lp = positionInfo.Profit() + positionInfo.Swap();
      double ptsL = (compra ? (px - po) : (po - px)) / ponto;
      int ti = TrackIdx((ulong)positionInfo.Identifier());
      double rp = (ti >= 0 && g_tr[ti].risco > 0.0) ? ptsL / (g_tr[ti].risco / ponto) : 0.0;
      uint cc = (lp >= 0.0) ? C_GREEN : C_RED;
      HT(24, 480, (compra ? "BUY " : "SELL ") + DoubleToString(positionInfo.Volume(), 2) + " @ " + DoubleToString(po, digitos), compra ? C_GREEN : C_RED, 12, true, 0, "#NUM");
      HT(W - 24, 480, (lp >= 0.0 ? "+" : "") + DoubleToString(lp, 2) + "  " + (rp >= 0.0 ? "+" : "") + DoubleToString(rp, 2) + "R", cc, 12, true, TA_RIGHT, "#NUM");
      if(sl > 0.0 && tp > 0.0 && tp != sl)
      {
         int bx = 24, bw = W - 48, by = 506;
         double fe = Cl((po - sl) / (tp - sl)), fp = Cl((px - sl) / (tp - sl));
         HRound(bx, by, bx + bw, by + 6, 3, C_TRACK);
         int xe = bx + (int)(bw * fe);
         g_cv.FillRectangle(bx, by, xe, by + 6, HL(C_CARD, C_RED, 0.7));
         g_cv.FillRectangle(xe, by, bx + bw, by + 6, HL(C_CARD, C_GREEN, 0.7));
         g_cv.FillRectangle(xe, by - 3, xe + 1, by + 9, C_WHITE);
         g_cv.FillCircle(bx + (int)(bw * fp), by + 3, 5, cc);
      }
      break;
   }
   if(!achou)
   {
      if(g_p.ativo)
      {
         long resta = (long)(g_p.expira - TimeCurrent());
         HT(24, 480, "SINAL " + (g_p.dir > 0 ? "BUY " : "SELL ") + DoubleToString(g_p.score, 1), g_p.dir > 0 ? C_GREEN : C_RED, 12, true, 0, "#NUM");
         HT(24, 500, SetupNome(g_p.setup) + "  expira em " + IntegerToString(MathMax(resta, 0)) + "s  tent " + IntegerToString(g_p.tentativas), C_MUTED, 10);
      }
      else
      {
         HT(24, 480, "SEM POSICAO", C_MUTED, 12, true);
         HT(24, 500, StringSubstr(motivoBloqueio, 0, 40), C_MUTED, 10);
      }
   }

   // ---------- dia ----------
   HRound(14, 530, W - 14, 556, 8, C_CARD);
   uint cd = (g_pnlDia >= 0.0) ? C_GREEN : C_RED;
   HT(24, 536, "DIA " + (g_pnlDia >= 0.0 ? "+" : "") + DoubleToString(g_pnlDia, 2), cd, 11, true, 0, "#NUM");
   HT(W - 24, 536, "T" + IntegerToString(g_tradesHoje) + "  W" + IntegerToString(g_winsHoje) + "  L" + IntegerToString(g_lossHoje) +
      "  PC" + IntegerToString(g_perdasConsec), C_TEXT, 11, false, TA_RIGHT, "#NUM");

   // ---------- rodape ----------
   string tel = TelemetriaAtiva ? ("CSV ON  " + IntegerToString((long)g_totalLinhas) + " linhas") : "CSV OFF";
   HT(18, 559, tel + "  |  SL " + (UsarStopLoss ? "ON" : "OFF") + "  |  EM " + (UsarStopIndependente ? "ON" : "OFF") + "  |  H", C_MUTED, 9);

   g_cv.Update();
}
//+------------------------------------------------------------------+