//+------------------------------------------------------------------+
//|                                           MicroMomentum_v298.mq5 |
//|                         Micro-Momentum Tick Scalper  v2.98       |
//|   Telemetria total em CSV (append-only) + Painel HUD futurista   |
//+------------------------------------------------------------------+
#property copyright   "MicroMomentum v2.98"
#property version     "2.98"
#property description "Scalper de micro-momentum em ticks. TP e SL independentes (SL opcional)."
#property description "v2.98: stop de TEMPO (opcional): fecha no negativo apos N min."
#property description "v2.97: perna de recovery sem TP proprio."
#property description "v2.96: Master por ordem pendente."
#property description "v2.95: encerramento obrigatorio pela janela da sessao."
#property description "v2.94: MASTER 3 DE EMERGENCIA (ultimo recurso)."
#property description "Telemetria CSV append-only por sessao. Painel HUD com controles."

#include <Trade\Trade.mqh>

#define EA_VERSION "2.98"
#define BUF_CAP    4096

//+------------------------------------------------------------------+
//| Enums                                                            |
//+------------------------------------------------------------------+
enum ENUM_EXIT_MODE
{
   EXIT_OFF    = 0, // Desligado
   EXIT_POINTS = 1, // Em pontos
   EXIT_MONEY  = 2  // Em dinheiro ($)
};

enum ENUM_PROFIT_STYLE
{
   PS_RECUO    = 0, // RECUO: TP fixo + sai quando o preco devolve N pts do topo (padrao)
   PS_TRAILING = 1  // TRAILING: sem TP; arma ao ganhar N pts e sai ao devolver D pts do topo
};

enum ENUM_DIR_MODE
{
   DIR_BOTH = 0, // Compra e Venda
   DIR_BUY  = 1, // Somente Compra
   DIR_SELL = 2  // Somente Venda
};

enum ENUM_TIME_BASE
{
   TB_UTC    = 0, // UTC (TimeGMT): nao muda com o horario de verao do servidor
   TB_SERVER = 1  // Hora do servidor (TimeTradeServer)
};

enum ENUM_EA_STATE
{
   ST_INIT = 0,
   ST_SCANNING,
   ST_IN_POSITION,
   ST_COOLDOWN,
   ST_BLOCK_CANDLE,
   ST_BLOCK_SPREAD,
   ST_BLOCK_GOAL,
   ST_BLOCK_STOP,
   ST_BLOCK_LOSSES,
   ST_BLOCK_SESSION,
   ST_BLOCK_TRADING,
   ST_PAUSED
};

//+------------------------------------------------------------------+
//| Inputs                                                           |
//+------------------------------------------------------------------+
input group "=== Momentum (Entrada) ==="
input double         InpLotSize               = 0.01;      // LOTE FIXO: so vale com a ESCADA DESLIGADA. Com a escada ligada o lote vem so da escada (grupo Alavancagem)
input ENUM_DIR_MODE  InpDirMode               = DIR_BOTH;  // Direcao permitida
input int            InpMinPointsDisplacement = 30;        // Impulso minimo (pontos)
input int            InpMaxMilliseconds       = 1000;      // Janela do impulso (ms)
input int            InpMinTicksInWindow      = 4;         // Minimo de ticks na janela
input double         InpMaxPullbackPct        = 35.0;      // Pullback maximo dentro do impulso (%)
input double         InpMinDispToSpread       = 1.5;       // Impulso >= N x spread (0 = desliga)
input int            InpCooldownMs            = 1000;      // Pausa apos entrada/saida (ms)
input int            InpMaxTradesPerCandle    = 4;         // Max. entradas por vela M1
input int            InpMaxOpenPositions      = 1;         // Max. posicoes abertas simultaneas
input bool           InpAllowHedge            = false;     // Permitir posicao oposta (hedge)

input group "=== Alavancagem (escada de lote) ==="
input bool           InpLadderEnable          = true;      // Escada ligada: cada entrada sobe o lote; desligada = sempre o inicial
input double         InpLadderUnitLot         = 0.01;      // LOTE da escada: nivel 1 = 1 unidade (XAUUSD: 0.01), depois +1, +2... conforme os niveis
input int            InpLadderLevels          = 10;        // Quantidade de niveis (entradas) antes de voltar ao inicial
input double         InpLadderMaxLot          = 1.00;      // Teto de LOTE por ordem (a escada nunca passa disso)

input group "=== Recovery (cesto com pernas de recuperacao) ==="
input bool           InpRecEnable             = true;      // Ligar recovery: com o preco contra, abre pernas na mesma direcao
input int            InpRecMaxLevels          = 4;         // Maximo de pernas de recovery por cesto
input double         InpRecDistPts            = 120;       // Distancia (pts) CONTRA a ultima perna para abrir a proxima (XAUUSD: 100 pts = US$ 1,00)
input double         InpRecDistMult           = 1.0;       // Multiplicador da distancia a cada perna (1.0 = fixa)
input double         InpRecLotMult            = 1.0;       // Lote da perna = anterior x N (1.0 = mesmo lote da entrada)
input double         InpRecTPPoints           = 40;        // Alvo do CESTO em pts sobre o PRECO MEDIO (fecha tudo)
input double         InpRecMaxTotalLots       = 1.00;      // Teto de lotes somados no cesto (perna que passaria disso nao abre)

input group "=== Recovery MASTER (depois que todas as pernas normais falharam) ==="
input bool           InpMasterEnable          = true;      // Ligar o Recovery Master
input int            InpMasterMaxTries        = 1;         // Tentativas por cesto (padrao 1, maximo 2)
input bool           InpMasterByTrend         = true;      // GATILHO 1: tendencia contra esticou, perdeu forca e deu sinal de volta (ver abaixo)
input bool           InpMasterByPoints        = true;      // GATILHO 2: preco foi longe da ultima perna de recovery
input double         InpMasterPointsFar       = 2200;      // ... N pontos alem da ultima perna (XAUUSD: 2200 pts = US$ 22,00)
input bool           InpMasterByTime          = true;      // GATILHO 3: N minutos sem o preco voltar ao nivel da ultima perna de recovery
input int            InpMasterWaitMin         = 30;        // ... minutos (o relogio zera se o preco voltar ao nivel da ultima perna)
input ENUM_TIMEFRAMES InpMasterTF             = PERIOD_M15; // TF onde mede a forca da tendencia contra
input double         InpMasterStretchATR      = 2.5;       // Forca: fechamento a N ATRs da EMA20 do TF, no sentido contra
input int            InpMasterFadeBars        = 2;         // Perda de forca: N barras fechadas seguidas sem novo extremo contra
input double         InpMasterFadeRangeATR    = 1.0;       // ... e com faixa (alta-baixa) <= N x ATR
input double         InpMasterRetraceATR      = 0.5;       // Sinal de volta: preco devolveu N x ATR a partir do extremo contra
input double         InpMasterReachPts        = 150;       // Dimensiona o lote p/ o cesto fechar no alvo se o preco voltar so N pts a favor
input double         InpMasterMaxLotMult      = 2.0;       // Lote do master <= N x lote total do cesto
input double         InpMasterMaxTotalLots    = 2.00;      // Teto de lotes somados no cesto COM o master
input double         InpMasterRetryAdvPts     = 150;       // 2a tentativa: preco precisa ir N pts alem da ultima perna

input group "=== Master por ORDEM PENDENTE (programada; o EA pode afastar ou cancelar) ==="
input bool           InpMPEnable              = true;      // Master vira ORDEM PENDENTE (Buy/Sell Limit) nos pontos abaixo, em vez de entrar a mercado pelos gatilhos. false = comportamento antigo
input double         InpMP1Pts                = 2200;      // Master 1: pendente fica N pts alem da ULTIMA ordem do cesto (XAUUSD: 2200 pts = US$ 22,00)
input double         InpMP2Pts                = 4500;      // Master 2: N pts alem da ultima ordem (contada a partir do preenchimento do Master 1)
input bool           InpMPAdaptive            = true;      // O EA pode AFASTAR/CANCELAR a pendente enquanto a tendencia contra estiver forte (forca do grupo Master acima)
input double         InpMPNearPts             = 400;       // Afasta a pendente quando o preco chega a N pts dela com a tendencia contra ainda forte
input double         InpMPStepPts             = 500;       // ... afastando N pts a cada vez (o lote e recalculado)
input double         InpMPMaxExtraPts         = 3000;      // Afastamento maximo acumulado; passou disso, cancela a pendente
input int            InpMPMaxWaitMin          = 240;       // Cancela a pendente se o preco nao a atingir em N minutos (0 = nao cancela por tempo)
input int            InpMPCoolMin             = 30;        // Depois de cancelar, so recoloca apos N minutos e com a tendencia favoravel
input bool           InpMPCancelOnCrash       = true;      // Cancela a pendente enquanto o freio de crash estiver ativo (recoloca quando acabar)
input double         InpMPArmPts              = 800;       // ZONA DE ARMAR: a pendente so existe com o preco a ate N pts do ponto programado (longe = nada parado no mercado)
input double         InpMPSpeedPts            = 500;       // GUARDA DE VELOCIDADE: preco correndo N pts em direcao ao ponto dentro da janela abaixo => cancela NA HORA (0 = desliga)
input int            InpMPSpeedMs             = 3000;      // ... janela em milissegundos
input int            InpMPSpeedCoolSec        = 90;        // ... depois de cancelar por velocidade, espera N segundos antes de recolocar
input int            InpMPRecalcSec           = 5;         // RECALCULO: a cada N segundos confere ponto e lote da pendente; mudou => cancela e recoloca (0 = desliga)

input group "=== Master 3 - EMERGENCIA (ultimo recurso; so apos recovery e Masters 1/2 esgotados) ==="
input bool           InpEmEnable              = false;     // Ligar o Master 3 de emergencia (ALTO RISCO: aumenta a posicao contra o movimento; sem SL a perda continua crescendo)
input double         InpEmTriggerPts          = 8000;      // Dispara quando o preco esta N pts alem da ULTIMA ordem do cesto (XAUUSD: 8000 pts = US$ 80,00)
input double         InpEmReachPts            = 300;       // Dimensiona o lote p/ o cesto fechar no alvo se o preco voltar so N pts a favor (> alvo do cesto)
input double         InpEmMaxLotMult          = 3.0;       // Lote do Master 3 <= N x lote total do cesto
input double         InpEmMaxLot              = 5.00;      // Teto ABSOLUTO do lote do Master 3
input double         InpEmMaxTotalLots        = 12.00;     // Teto de lotes somados no cesto COM o Master 3
input double         InpEmMinMarginLevel      = 300;       // So dispara se o nivel de margem apos a ordem ficar >= N % (0 = so exige margem livre)
input bool           InpEmIgnoreBrake         = true;      // Dispara mesmo com o freio de crash ativo (e emergencia)

input group "=== Stop Loss do CESTO (opcional; conta TODAS as pernas, inclusive recovery/master) ==="
input bool           InpBasketSLEnable        = false;     // Ligar SL do cesto (desligado por padrao)
input ENUM_EXIT_MODE InpBasketSLMode          = EXIT_MONEY; // Modo: dinheiro (perda flutuante somada) ou pontos (contra o preco medio)
input double         InpBasketSLMoney         = 50.00;     // SL do cesto em dinheiro ($): soma do P/L de todas as ordens do cesto
input double         InpBasketSLPoints        = 600;       // SL do cesto em pontos contra o PRECO MEDIO do cesto

input group "=== Take Profit (independente) ==="
input ENUM_EXIT_MODE InpTPMode                = EXIT_POINTS; // Modo do Take Profit (pontos: o ganho escala com o lote da escada)
input double         InpTPMoney               = 2.00;      // TP em dinheiro ($ liquido)
input int            InpTPPoints              = 40;        // TP em pontos

input group "=== Stop Loss (opcional, independente) ==="
input ENUM_EXIT_MODE InpSLMode                = EXIT_OFF;  // Modo do Stop Loss
input double         InpSLMoney               = 10.00;     // SL em dinheiro ($)
input int            InpSLPoints              = 500;       // SL em pontos
input bool           InpServerSideStops       = true;      // Enviar SL/TP tambem ao servidor

input group "=== Stop de TEMPO (opcional, independente; so posicao sem cesto de recovery) ==="
input bool           InpTimeStopEnable        = false;     // Ligar o stop de tempo (desligado por padrao)
input int            InpTimeStopMin           = 20;        // Apos N min de posicao: se o liquido estiver NEGATIVO, fecha (STOP_TEMPO)
input int            InpTimeStopWindowSec     = 5;         // Janela (s) depois de N min em que a checagem vale; fora dela nao fecha (uma checagem so)

input group "=== Freio de crash (congela NOVO risco em movimento violento) ==="
input bool           InpCrashEnable           = true;      // Ligar o freio: durante o crash nao abre entrada, perna de recovery nem Master (o cesto aberto nao e fechado)
input int            InpCrashLookbackBars     = 240;       // Velas M1 usadas p/ a faixa mediana normal (240 = 4 h)
input double         InpCrashRangeMult        = 8.0;       // Dispara se a faixa da vela M1 atual passar de N x a mediana
input double         InpCrashMinRangePts      = 600;       // ... e de pelo menos N pts (evita disparo com mediana muito baixa)
input int            InpCrashWindowMin        = 5;         // OU dispara se o preco andar contra o cesto em N minutos (1 a 480 = ate 8 h; sem cesto vale no max. 15 min) ...
input double         InpCrashMovePts          = 1500;      // ... mais de N pts (sem cesto: em qualquer direcao)
input int            InpCrashHoldMin          = 15;        // Fica congelado N min depois do ultimo disparo

input group "=== Hedge de protecao (so conta HEDGING; desligado por padrao) ==="
input bool           InpHedgeEnable           = false;     // No crash, abre posicao OPOSTA ao cesto para travar a perda (magic proprio, fora do cesto)
input double         InpHedgeLossPct          = 5.0;       // So protege se o prejuizo flutuante do cesto passar de N % do saldo
input double         InpHedgeRatio            = 1.0;       // Lote do hedge = lotes do cesto x N (1.0 = trava total)
input int            InpHedgeReleaseRetracePts = 800;      // Desfaz com LUCRO quando o preco devolve N pts do extremo da queda
input int            InpHedgeBackPts          = 500;       // Desfaz com prejuizo se o preco voltar N pts acima da abertura do hedge
input int            InpHedgeMaxPerBasket     = 1;         // Maximo de hedges por cesto

input group "=== Encerramento do dia / sexta (OBRIGATORIO: nao fica posicionado no fechamento) ==="
input bool           InpEodEnable             = true;      // A partir da janela: nenhuma entrada NOVA; so o cesto aberto age (recovery/Master)
input bool           InpEodAuto               = true;      // Janela pelo FIM REAL da sessao do simbolo (SymbolInfoSessionTrade, hora do servidor, segue o horario de verao); false = usa InpEodStart/End
input int            InpEodMinBefore          = 120;       // AUTO: a janela abre N min antes do fim da sessao do dia (pausa diaria da corretora)
input int            InpEodFriMinBefore       = 240;       // AUTO: no ultimo fechamento antes do fim de semana (sexta), N min antes
input string         InpEodStart              = "22:30";   // MANUAL (so se InpEodAuto=false): inicio, HORA DO SERVIDOR da corretora
input string         InpEodEnd                = "01:00";   // MANUAL: fim da janela sem entradas, hora do servidor (aceita virada de dia)
input bool           InpEodMaster             = true;      // Na janela, o Master ganha o gatilho FECHAMENTO (retorno a favor desde o pior ponto)
input double         InpEodRetracePts         = 100;       // FECHAMENTO: exige o preco voltar N pts a favor desde o pior ponto da janela (sinal de volta)
input bool           InpEodForce              = true;      // OBRIGATORIO: na janela com cesto aberto: recovery com distancia reduzida; freio de crash e bloqueios de meta/stop NAO travam o cesto; Master dispara assim que o recovery esgota (gatilho ENCERRAMENTO) e o cesto fecha no lucro
input double         InpEodRecDistMult        = 0.5;       // Na janela: distancia das pernas de recovery x N (0.1 a 1.0; menor = esgota o recovery mais cedo)
input double         InpEodMasterMaxLotMult   = 3.0;       // Na janela: lote do Master <= N x lote total do cesto
input double         InpEodMasterMaxTotalLots = 0.50;      // Na janela: teto de lotes somados no cesto COM o Master (ALTO RISCO: so aqui o teto normal do Master e ampliado)
input double         InpEodCloseProfitMoney   = 0.0;       // Na janela: fecha o cesto/posicoes a mercado quando o liquido passar de $ N (so no lucro; nunca fecha no prejuizo)

input group "=== Saida de lucro da posicao (sem recovery): recuo ou trailing ==="
input ENUM_PROFIT_STYLE InpProfitStyle        = PS_RECUO;  // RECUO (padrao) ou TRAILING. No TRAILING o TP fica DESATIVADO e o recuo nao e usado
input int            InpTrailActPts           = 80;        // TRAILING: arma depois de N pts de lucro (so vale no modo TRAILING)
input int            InpTrailDistPts          = 30;        // TRAILING: sai quando o preco devolve D pts do topo (D < ativacao)

input group "=== Saidas Adicionais ==="
input bool           InpRecoilEnable          = true;      // Sair por recuo (recoil) com lucro
input int            InpRecoilPoints          = 10;        // Recuo desde o extremo (pontos)
input double         InpRecoilMinProfit       = 0.00;      // Lucro liquido minimo p/ recoil ($)
input int            InpMaxHoldSec            = 0;         // Tempo maximo (s, 0 = off). So fecha no zero a zero ou lucro, nunca no negativo

input group "=== Anti-preso (reacao: sai no zero a zero) ==="
input int            InpEscapeSec             = 8;         // Apos N s, ativa o escape (0 = off)
input int            InpCTEscapeSec           = 4;         // Idem, para entrada contra-tendencia (0 = usa o normal)
input double         InpEscapeArmMoney        = 0.30;      // So arma se o liquido ja chegou a -$ (MAE)
input double         InpEscapeMinMoney        = 0.00;      // Sai quando liquido >= este valor ($)

input group "=== Contexto de Tendencia (leve, nao bloqueia) ==="
input bool           InpTrendEnable           = true;      // Detectar tendencia M1
input int            InpTrendBars             = 10;        // Velas M1 fechadas analisadas (+ bid atual)
input double         InpTrendMinER            = 0.35;      // Eficiencia minima p/ considerar tendencia (0..1)
input double         InpCTImpulseMult         = 1.5;       // Contra-tendencia exige impulso x N

input group "=== v2.20 Filtros de entrada (0 / vazio = desligado) ==="
input int            InpMaxImpulsePts         = 0;         // Teto de impulso (pts): acima disso nao entra (anti-pico)
input string         InpBlockWindows          = "";        // Janelas sem entrada, hora do servidor: "HH:MM-HH:MM;HH:MM-HH:MM"
input double         InpStackGateMoney        = 0.0;       // Nao empilha se alguma posicao aberta estiver pior que -$ (liquido)
input int            InpStackMinGapMs         = 0;         // Intervalo minimo entre entradas com posicao aberta (ms)

input group "=== v2.20 Entrada por micro-pullback (ordem virtual, sem pendente) ==="
input bool           InpPullbackEntry         = false;     // Esperar recuo do impulso antes de entrar
input double         InpPullbackPct           = 30.0;      // Entra quando recuar N% do impulso desde o extremo
input double         InpPullbackInvalidPct    = 70.0;      // Cancela se recuar mais que N% (impulso morreu)
input int            InpPullbackWaitMs        = 1500;      // Cancela se nao recuar em N ms

input group "=== v2.20 Anti-slippage (reacao, sai no zero a zero) ==="
input int            InpSlipHighPts           = 0;         // Slippage de entrada >= N pts marca a posicao (0 = off)
input int            InpSlipEscapeSec         = 3;         // Escape mais cedo (s) para posicao marcada; exige InpEscapeSec > 0

input group "=== v2.50 Horarios permitidos (so opera dentro das janelas) ==="
input bool           InpAllowWindowsEnable    = false;     // Ligar a lista de horarios permitidos
input ENUM_TIME_BASE InpAllowTimeBase         = TB_UTC;    // Base de tempo das janelas
input string         InpAllowWindows          = "";        // Janelas permitidas "HH:MM-HH:MM;HH:MM-HH:MM" (fim exclusivo; aceita virada de dia)

input group "=== Risco & Filtros ==="
input int            InpMaxSpreadPoints       = 30;        // Spread maximo (pontos)
input bool           InpDailyGoalEnable       = true;      // Ativar meta diaria
input double         InpDailyGoalMoney        = 15.0;      // Meta diaria ($)
input bool           InpDailyStopEnable       = true;      // Ativar stop diario
input double         InpDailyStopMoney        = 50.0;      // Perda diaria maxima ($, valor positivo)
input bool           InpCloseOnDailyLimit     = true;      // Fechar posicoes ao bater meta/stop
input int            InpMaxConsecLosses       = 0;         // Pausar apos N perdas seguidas (0 = off)
input int            InpPauseMinutes          = 15;        // Duracao da pausa (min)
input bool           InpSessionEnable         = false;     // Filtrar por horario (servidor)
input int            InpSessionStartHour      = 1;         // Hora inicial
input int            InpSessionEndHour        = 23;        // Hora final
input int            InpDeviationPoints       = 20;        // Desvio maximo (pontos)
input int            InpRetries               = 1;         // Tentativas extras (requote)

input group "=== Telemetria CSV ==="
input bool           InpEnableTelemetry       = true;      // Gravar telemetria
input bool           InpLogEveryTick          = true;      // Gravar TODOS os ticks
input int            InpMaxFileMB             = 64;        // Rotacionar arquivo ao passar de (MB)
input int            InpFlushMs               = 500;       // Flush periodico (ms)
input string         InpTelemetryRoot         = "MicroMomentum_V296"; // Pasta raiz (MQL5\Files\)

input group "=== Painel & Grafico ==="
input bool           InpShowPanel             = true;      // Mostrar painel HUD
input int            InpPanelX                = 12;        // Painel X
input int            InpPanelY                = 24;        // Painel Y
input bool           InpApplyTheme            = true;      // Aplicar tema escuro no grafico
input bool           InpDrawMarks             = true;      // Marcar entradas/saidas no grafico

input group "=== Sistema ==="
input ulong          InpMagicNumber           = 2981;      // Magic Number (diferente das outras versoes)

//+------------------------------------------------------------------+
//| Estruturas                                                       |
//+------------------------------------------------------------------+
struct SSig
{
   int      dir;      // +1 compra, -1 venda, 0 nada
   double   up;       // alta (pts) do minimo da janela ate o bid atual
   double   dn;       // queda (pts) do maximo da janela ate o bid atual
   int      n;        // ticks na janela
   long     span;     // duracao real coberta (ms)
   string   note;     // motivo/diagnostico
};

struct SPos
{
   ulong    ticket;
   long     type;
   double   volume;
   double   open_price;
   long     open_msc;
   double   extreme;
   double   cur;
   double   net;
   double   pts;
   double   peak_net, trough_net;
   double   peak_pts, trough_pts;
   double   sl, tp;
   double   comm;       // comissao/fee dos deals de entrada (historico)
   bool     seen;
   ulong    last_close_try;
   string   exit_reason;
   double   e_up, e_dn, e_spread, e_slip;
   int      e_n;
   ulong    e_lat;
   bool     ct;         // entrada contra a tendencia M1
   long     mae_ms;     // ms desde a abertura ate o pior ponto (pts)
   double   p1, p3, p5; // pts em ~1s/3s/5s apos a abertura (DBL_MAX = nao amostrado)
   double   e_imp;      // impulso (pts) na direcao da entrada
   double   e_pbwait, e_pbret; // espera (ms) e recuo (%) quando entrou por pullback (DBL_MAX = n/a)
   bool     slip_high;  // slippage de entrada >= InpSlipHighPts
};

//+------------------------------------------------------------------+
//| Classe CSV: append-only, rotacao por tamanho, nunca sobrescreve   |
//+------------------------------------------------------------------+
long g_max_bytes = 64 * 1024 * 1024;

class CCsv
{
public:
   string name, header, folder;
   int    h;
   long   rows, bytes;
   int    part;
   bool   crit;

   CCsv() { h = INVALID_HANDLE; rows = 0; bytes = 0; part = 1; crit = false; }

   bool Open(const string dir, const string nm, const string hdr, const bool critical)
   {
      folder = dir; name = nm; header = hdr; crit = critical; part = 1;
      return Reopen();
   }

   bool Reopen()
   {
      string fn = folder + "\\" + name + (part > 1 ? "_p" + StringFormat("%03d", part) : "") + ".csv";
      h = FileOpen(fn, FILE_READ | FILE_WRITE | FILE_TXT | FILE_ANSI | FILE_SHARE_READ | FILE_SHARE_WRITE);
      if(h == INVALID_HANDLE)
      {
         Print("[MMX] FileOpen falhou: ", fn, " err=", GetLastError());
         return false;
      }
      FileSeek(h, 0, SEEK_END);
      bytes = (long)FileSize(h);
      if(bytes == 0) Raw(header);
      return true;
   }

   void Raw(const string line)
   {
      uint n = FileWriteString(h, line + "\r\n");
      bytes += (long)n;
      rows++;
   }

   void Write(const string line)
   {
      if(h == INVALID_HANDLE) return;
      Raw(line);
      if(crit) FileFlush(h);
      if(bytes > g_max_bytes)
      {
         FileClose(h);
         h = INVALID_HANDLE;
         part++;
         Reopen();
      }
   }

   void Flush() { if(h != INVALID_HANDLE) FileFlush(h); }

   void Close()
   {
      if(h != INVALID_HANDLE) { FileFlush(h); FileClose(h); h = INVALID_HANDLE; }
   }
};

//+------------------------------------------------------------------+
//| Cabecalhos dos CSVs                                              |
//+------------------------------------------------------------------+
const string PFX_H = "seq,t_server,t_local,mono_us";

const string H_TICKS  = PFX_H + ",tick_msc,dt_ms,bid,ask,last,volume,flags,spread_pts,win_ticks,win_span_ms,up_pts,dn_pts,cand_dir,note,state,block_reason,own_pos,float_net,daily_pl";
const string H_BARS   = PFX_H + ",bar_time,open,high,low,close,tick_volume,spread,real_volume";
const string H_SIGS   = PFX_H + ",dir,action,reason,up_pts,dn_pts,win_ticks,win_span_ms,spread_pts,bid,ask,thr_pts,window_ms,trend_dir,trend_er";
const string H_ORDERS = PFX_H + ",action,dir,volume,req_price,sl,tp,attempt,ok,retcode,retcode_desc,fill_price,slip_pts,deal,order,latency_us,bid,ask,spread_pts,comment";
const string H_TRANS  = PFX_H + ",mine,type,order,deal,position,symbol,order_type,order_state,deal_type,price,sl,tp,volume,req_retcode,req_comment";
const string H_POS    = PFX_H + ",ticket,dir,volume,open_price,cur_price,pts,net,peak_net,trough_net,peak_pts,trough_pts,extreme,pull_from_extreme_pts,hold_ms,sl,tp";
const string H_TRADES = PFX_H + ",ticket,dir,volume,open_time,open_price,close_time,close_price,pts,profit,commission,swap,fee,net,hold_ms,mfe_pts,mae_pts,mfe_money,mae_money,exit_reason,entry_up_pts,entry_dn_pts,entry_ticks,entry_spread,entry_slip_pts,entry_latency_us,sl,tp,counter_trend,mae_ms,pts_1s,pts_3s,pts_5s,entry_impulse_pts,pb_wait_ms,pb_retrace_pct,slip_high";
const string H_ACCT   = PFX_H + ",balance,equity,margin,free_margin,margin_level,profit,daily_real,daily_float,daily_pl,trades_today,wins_today,losses_today,ping_us,connected,ticks_per_s";
const string H_EVENTS = PFX_H + ",level,code,message,state";
const string H_CHART  = PFX_H + ",event,lparam,dparam,sparam,chart_w,chart_h,first_bar,bars_visible,price_min,price_max,scale";
const string H_PARAMS = PFX_H + ",key,value";

//+------------------------------------------------------------------+
//| Globais                                                          |
//+------------------------------------------------------------------+
CTrade        m_trade;
MqlTick       g_tick;
MqlTick       g_prev_tick;

// buffer circular de ticks
double        g_bid[BUF_CAP];
long          g_msc[BUF_CAP];
int           g_head  = -1;
int           g_count = 0;

// estado
ENUM_EA_STATE g_state   = ST_INIT;
string        g_reason  = "";
SSig          g_sig;
double        g_point   = 0.0;
double        g_spread  = 0.0;
bool          g_paused  = false;
bool          g_close_all_req = false;
bool          g_minimized = false;

long          g_cooldown_until = 0;
datetime      g_bar_time = 0;
int           g_trades_candle = 0;
datetime      g_pause_until = 0;
int           g_consec_losses = 0;
long          g_last_skip_ms = 0;
string        g_last_skip = "";

// tendencia M1 (contexto)
int           g_trend_dir = 0;
double        g_trend_er  = 0.0;
ulong         g_t_trend   = 0;

// posicoes
SPos          g_pos[];
int           g_own_count = 0, g_own_buy = 0, g_own_sell = 0;
double        g_float = 0.0;

// contexto de entrada aguardando o registro da posicao
bool          g_ctx_valid = false;
ulong         g_ctx_ms = 0;
SSig          g_ctx_sig;
double        g_ctx_spread = 0, g_ctx_slip = 0;
ulong         g_ctx_lat = 0;
bool          g_ctx_ct = false;
double        g_ctx_imp = DBL_MAX, g_ctx_pbwait = DBL_MAX, g_ctx_pbret = DBL_MAX;
long          g_last_entry_msc = 0;

// horarios permitidos (minutos do dia na base escolhida)
int           g_aw_n = 0;
int           g_aw_s[];
int           g_aw_e[];


// v2.20: pullback virtual
bool          g_pb_on = false;
int           g_pb_dir = 0;
long          g_pb_t0 = 0;
double        g_pb_ext = 0, g_pb_base = 0;
SSig          g_pb_sig;
double        g_pb_fire_wait = DBL_MAX, g_pb_fire_pct = DBL_MAX;

// v2.20: janelas sem entrada (minutos do dia, hora do servidor)
int           g_win_n = 0;
int           g_win_s[];
int           g_win_e[];

// diario
datetime      g_day0 = 0;
double        g_daily_real = 0, g_daily_pl = 0;
bool          g_block_goal = false, g_block_stop = false;
int           g_d_n = 0, g_d_w = 0, g_d_l = 0;
double        g_d_gp = 0, g_d_gl = 0;

// tempos / contadores
ulong         g_t_panel = 0, g_t_flush = 0, g_t_acct = 0, g_t_daily = 0, g_t_rate = 0;
ulong         g_tick_count = 0, g_tc_prev = 0;
double        g_tick_rate = 0.0;
ulong         g_seq = 0;
string        g_env_sig = "";

// telemetria
string        g_session = "", g_day_tag = "", g_dir = "";
string        g_last_event = "INIT", g_last_event_msg = "";
CCsv          c_ticks, c_bars, c_sigs, c_orders, c_trans, c_pos, c_trades, c_acct, c_events, c_chart, c_params;

// painel
string        g_ui_all[];
string        g_ui_det[];
int           g_pw = 376;

const color C_BG    = C'6,10,20';
const color C_PANEL = C'12,18,34';
const color C_LINE  = C'28,42,70';
const color C_CYAN  = C'0,229,255';
const color C_GREEN = C'0,255,156';
const color C_RED   = C'255,59,107';
const color C_AMBER = C'255,184,0';
const color C_MAG   = C'214,74,255';
const color C_TXT   = C'214,226,245';
const color C_DIM   = C'110,128,160';

//+------------------------------------------------------------------+
//| Utilitarios                                                      |
//+------------------------------------------------------------------+
string StateName(const ENUM_EA_STATE s)
{
   switch(s)
   {
      case ST_INIT:          return "INIT";
      case ST_SCANNING:      return "SCANNING";
      case ST_IN_POSITION:   return "IN_POSITION";
      case ST_COOLDOWN:      return "COOLDOWN";
      case ST_BLOCK_CANDLE:  return "BLOCK_CANDLE";
      case ST_BLOCK_SPREAD:  return "BLOCK_SPREAD";
      case ST_BLOCK_GOAL:    return "BLOCK_GOAL";
      case ST_BLOCK_STOP:    return "BLOCK_STOP";
      case ST_BLOCK_LOSSES:  return "BLOCK_LOSSES";
      case ST_BLOCK_SESSION: return "BLOCK_SESSION";
      case ST_BLOCK_TRADING: return "BLOCK_TRADING";
      case ST_PAUSED:        return "PAUSED";
   }
   return "?";
}

string TsMs(const long msc)
{
   datetime t = (datetime)(msc / 1000);
   return TimeToString(t, TIME_DATE | TIME_SECONDS) + "." + StringFormat("%03d", (int)(msc % 1000));
}

long NowMsc()
{
   long srv = (long)TimeTradeServer() * 1000;
   return (g_tick.time_msc > srv) ? g_tick.time_msc : srv;
}

string Pfx()
{
   g_seq++;
   return IntegerToString((long)g_seq) + "," + TsMs(NowMsc()) + "," +
          TimeToString(TimeLocal(), TIME_DATE | TIME_SECONDS) + "," +
          IntegerToString((long)GetMicrosecondCount());
}

string Q(string s)
{
   StringReplace(s, "\"", "'");
   StringReplace(s, "\r", " ");
   StringReplace(s, "\n", " ");
   return "\"" + s + "\"";
}

string D(const double v, const int dig) { return DoubleToString(v, dig); }
string Sg(const double v)               { return (v >= 0 ? "+" : "") + DoubleToString(v, 2); }
string I(const long v)                  { return IntegerToString(v); }
string OptD(const double v, const int dig) { return (v == DBL_MAX) ? "" : DoubleToString(v, dig); }

datetime DayStart(const datetime t)
{
   MqlDateTime d;
   TimeToStruct(t, d);
   d.hour = 0; d.min = 0; d.sec = 0;
   return StructToTime(d);
}

//+------------------------------------------------------------------+
//| Escada de lote (alavancagem), em UNIDADES de InpLadderUnitLot    |
//| Passo conforme as unidades atuais: <10 => +1 | 10..59 => +5 |   |
//| >=60 => +10 (teto InpLadderMaxLot).                            |
//| Ex.: inicio 1 un (0.01 lot) e 10 niveis: 0.01, 0.02 ... 0.10.    |
//| Avanca a cada ordem ENVIADA COM SUCESSO, independente do         |
//| resultado. As pernas de recovery nao avancam a escada.           |
//+------------------------------------------------------------------+
void LogEvent(const string level, const string code, const string msg);

int g_lad[];            // unidades de cada nivel
int g_lad_n   = 0;      // niveis efetivos
int g_lad_idx = 0;      // proximo nivel a usar (0-based)

int LadderNext(const int v)
{
   if(v < 10) return v + 1;
   if(v < 60) return v + 5;
   return v + 10;
}

//--- um so lote vale: escada ligada => comeca em 1 unidade (InpLadderUnitLot); desligada => InpLotSize
int LadderStartUnits() { return InpLadderEnable ? 1 : MathMax(1, (int)MathRound(InpLotSize / InpLadderUnitLot)); }
double BaseLot() { return InpLadderEnable ? InpLadderUnitLot : InpLotSize; }

void LadderBuild()
{
   ArrayResize(g_lad, 0);
   int v = LadderStartUnits();
   int cap = MathMax(1, (int)MathFloor(InpLadderMaxLot / InpLadderUnitLot + 1e-9));
   int want = InpLadderEnable ? MathMax(1, InpLadderLevels) : 1;
   for(int i = 0; i < want; i++)
   {
      if(v > cap) break;
      ArrayResize(g_lad, i + 1);
      g_lad[i] = v;
      v = LadderNext(v);
   }
   if(ArraySize(g_lad) == 0) { ArrayResize(g_lad, 1); g_lad[0] = MathMin(LadderStartUnits(), cap); }
   g_lad_n = ArraySize(g_lad);
}

string LadderKey() { return "MMX_LAD_" + _Symbol + "_" + (string)InpMagicNumber; }

void LadderLoad()
{
   g_lad_idx = 0;
   if(MQLInfoInteger(MQL_TESTER) || !InpLadderEnable) return;
   string k = LadderKey();
   if(GlobalVariableCheck(k)) g_lad_idx = ((int)GlobalVariableGet(k)) % MathMax(1, g_lad_n);
   if(g_lad_idx < 0) g_lad_idx = 0;
}

void LadderSave()
{
   if(MQLInfoInteger(MQL_TESTER) || !InpLadderEnable) return;
   GlobalVariableSet(LadderKey(), (double)g_lad_idx);
}

int    LadderUnits() { return (g_lad_n > 0) ? g_lad[g_lad_idx % g_lad_n] : LadderStartUnits(); }
double LadderLots()  { return LadderUnits() * InpLadderUnitLot; }

void LadderAdvance()
{
   if(!InpLadderEnable || g_lad_n <= 1) return;
   int prev = g_lad_idx;
   g_lad_idx = (g_lad_idx + 1) % g_lad_n;
   LadderSave();
   LogEvent("INFO", "LADDER_STEP", "nivel " + I(prev + 1) + "/" + I(g_lad_n) + " (" + D(g_lad[prev] * InpLadderUnitLot, 2) + " lot) -> proximo nivel " + I(g_lad_idx + 1) + " (" + D(LadderLots(), 2) + " lot)" + (g_lad_idx == 0 ? " | VOLTOU AO INICIO" : ""));
}

//+------------------------------------------------------------------+
//| Recovery em cesto                                                |
//| A 1a entrada segue o fluxo normal (escada). Com o preco contra a |
//| ultima perna em InpRecDistPts, abre outra perna. Com perna aberta|
//| as saidas por posicao ficam suspensas: o cesto fecha no alvo     |
//| sobre o preco medio. A escada NAO avanca nas pernas de recovery: |
//| ao fechar o cesto ela segue do nivel seguinte ao da 1a entrada.  |
//+------------------------------------------------------------------+
int    g_rec_lvl = 0;          // pernas de recovery abertas no cesto
int    g_rec_dir = 0;          // direcao do cesto (0 = sem cesto)
double g_rec_last_px = 0.0;    // preco de fill da ultima perna
double g_rec_lot_last = 0.0;   // volume (lotes) da ultima perna
long   g_rec_next_ms = 0;      // anti-rajada
double g_last_fill_px = 0.0;   // ultimo preco de fill (SendMarket)
bool   g_rec_cap_warned = false;
int    g_em_cnt = 0;           // Master 3 de emergencia usado no cesto (0/1)
int    g_master_cnt = 0;       // tentativas do master usadas no cesto
ulong  g_mp_tk = 0;           // Master pendente: ticket da ordem pendente ativa
int    g_mp_slot = 0;         // 1/2 = Master 1/2, 3 = emergencia
double g_mp_px = 0.0;         // preco da pendente
double g_mp_extra = 0.0;      // afastamento acumulado (pts)
long   g_mp_placed_ms = 0;    // instante em que a pendente foi colocada
long   g_mp_cool_ms = 0;      // nao recoloca antes deste instante
long   g_mp_mod_ms = 0;       // limite de taxa para afastar
long   g_mp_gone_ms = 0;      // pendente sumiu e ainda nao achada no historico
bool   g_mp_warn = false;     // aviso MP_PASSED ja emitido
double g_mp_ref = 0.0;        // guarda de velocidade: maior distancia recente ate o ponto programado
long   g_mp_ref_ms = 0;       // ... e o instante dela
long   g_mp_rc_ms = 0;        // proximo recalculo da pendente
bool   g_m_stretch = false;    // tendencia contra ja se esticou (forca)
int    g_m_fade = 0;           // barras seguidas sem novo extremo contra
double g_m_ext = 0.0;          // extremo adverso desde o esticamento
double g_m_atr = 0.0;          // ATR do TF do master
datetime g_m_bar = 0;          // ultima barra do TF processada
double g_eod_ext = 0.0;        // pior preco (contra o cesto) desde o inicio da janela de encerramento
double g_crash_med = 0.0;      // faixa M1 mediana (pts)
datetime g_crash_bar = 0;      // ultima vela M1 usada p/ a mediana
long   g_crash_until_ms = 0;   // congelado ate
long   g_crash_next_ms = 0;
bool   g_crash_prev = false;
double g_crash_adv = 0.0;      // pts contra o cesto na janela
bool   g_hedge_on = false;     // ha hedge de protecao aberto
double g_hedge_ext = 0.0;      // extremo a favor do hedge
int    g_hedge_cnt = 0;        // hedges abertos no cesto atual
long   g_hedge_next_ms = 0;
int    g_eod_s = -1, g_eod_e = -1; // janela de encerramento em minutos do dia (servidor)
int    g_eod_prev = -1;        // estado anterior da janela (log de transicao)
long   g_rec_last_ms = 0;      // instante da ultima perna (normal/master) ou do ultimo retorno ao nivel dela

string RecKey(const string f) { return "MMX_REC_" + _Symbol + "_" + (string)InpMagicNumber + "_" + f; }

void RecSave()
{
   if(MQLInfoInteger(MQL_TESTER)) return;
   GlobalVariableSet(RecKey("L"), (double)g_rec_lvl);
   GlobalVariableSet(RecKey("D"), (double)g_rec_dir);
   GlobalVariableSet(RecKey("P"), g_rec_last_px);
   GlobalVariableSet(RecKey("V"), g_rec_lot_last);
   GlobalVariableSet(RecKey("M"), (double)g_master_cnt);
   GlobalVariableSet(RecKey("E"), (double)g_em_cnt);
}

void RecReset()
{
   g_rec_lvl = 0; g_rec_dir = 0; g_rec_last_px = 0.0; g_rec_lot_last = 0.0; g_rec_cap_warned = false;
   g_mp_tk = 0; g_mp_slot = 0; g_mp_extra = 0.0; g_mp_cool_ms = 0; g_mp_warn = false; g_master_cnt = 0; g_m_stretch = false; g_m_fade = 0; g_m_ext = 0.0; g_m_atr = 0.0; g_m_bar = 0; g_rec_last_ms = 0; g_hedge_cnt = 0; g_em_cnt = 0;
   if(!MQLInfoInteger(MQL_TESTER))
   {
      GlobalVariableDel(RecKey("L")); GlobalVariableDel(RecKey("D"));
      GlobalVariableDel(RecKey("P")); GlobalVariableDel(RecKey("V")); GlobalVariableDel(RecKey("M")); GlobalVariableDel(RecKey("E"));
   }
}

double NormVol(double v)
{

   double mn = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
   double mx = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
   double st = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
   if(st <= 0) st = mn;
   if(st <= 0) return 0;
   v = MathFloor(v / st + 1e-9) * st;
   v = MathMax(mn, MathMin(mx, v));
   int vd = (int)MathMax(0, MathRound(-MathLog10(st)));
   return NormalizeDouble(v, vd);
}

double TickValue()
{
   double tv = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE_PROFIT);
   if(tv <= 0) tv = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE);
   return tv;
}

// dinheiro -> distancia de preco
double MoneyToDist(const double money, const double vol)
{
   double tv = TickValue();
   double ts = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   if(tv <= 0 || ts <= 0 || vol <= 0) return 0;
   return money / (vol * tv / ts);
}

// pontos -> dinheiro
double PtsToMoney(const double pts, const double vol)
{
   double tv = TickValue();
   double ts = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   if(ts <= 0) return 0;
   return pts * g_point / ts * tv * vol;
}

string ExitDesc(const ENUM_EXIT_MODE m, const double pts, const double money, const double vol)
{
   if(m == EXIT_OFF) return "OFF";
   if(m == EXIT_POINTS) return D(pts, 0) + " pts (~$" + D(PtsToMoney(pts, vol), 2) + ")";
   return "$" + D(money, 2) + " (~" + D(MoneyToDist(money, vol) / g_point, 0) + " pts)";
}

bool TradingAllowed(string &why)
{
   why = "";
   if(!TerminalInfoInteger(TERMINAL_TRADE_ALLOWED)) { why = "AlgoTrading do terminal DESLIGADO"; return false; }
   if(!MQLInfoInteger(MQL_TRADE_ALLOWED))           { why = "Trading do EA desabilitado nas propriedades"; return false; }
   if(!AccountInfoInteger(ACCOUNT_TRADE_ALLOWED))   { why = "Conta sem permissao de trade"; return false; }
   if(!AccountInfoInteger(ACCOUNT_TRADE_EXPERT))    { why = "Conta nao permite EAs"; return false; }
   if(!TerminalInfoInteger(TERMINAL_CONNECTED))     { why = "Terminal desconectado"; return false; }
   if(SymbolInfoInteger(_Symbol, SYMBOL_TRADE_MODE) != SYMBOL_TRADE_MODE_FULL) { why = "Simbolo nao esta em modo FULL"; return false; }
   return true;
}

//+------------------------------------------------------------------+
//| Telemetria: abrir / fechar / logs                                |
//+------------------------------------------------------------------+
void TelOpen()
{
   g_max_bytes = (long)MathMax(4, InpMaxFileMB) * 1024 * 1024;
   MqlDateTime d;
   TimeToStruct(TimeTradeServer(), d);
   g_day_tag = StringFormat("%04d%02d%02d", d.year, d.mon, d.day);

   string p1 = InpTelemetryRoot;
   string p2 = p1 + "\\" + _Symbol + "_" + IntegerToString((long)InpMagicNumber);
   string p3 = p2 + "\\" + g_day_tag;
   string p4 = p3 + "\\" + g_session;
   FolderCreate(p1);
   FolderCreate(p2);
   FolderCreate(p3);
   FolderCreate(p4);
   g_dir = p4;

   c_events.Open(g_dir, "events",       H_EVENTS, true);
   c_params.Open(g_dir, "params",       H_PARAMS, true);
   c_orders.Open(g_dir, "orders",       H_ORDERS, true);
   c_trades.Open(g_dir, "trades",       H_TRADES, true);
   c_trans.Open(g_dir,  "transactions", H_TRANS,  true);
   c_sigs.Open(g_dir,   "signals",      H_SIGS,   true);
   c_bars.Open(g_dir,   "bars",         H_BARS,   true);
   c_chart.Open(g_dir,  "chart",        H_CHART,  true);
   c_acct.Open(g_dir,   "account",      H_ACCT,   false);
   c_pos.Open(g_dir,    "positions",    H_POS,    false);
   c_ticks.Open(g_dir,  "ticks",        H_TICKS,  false);
}

void TelClose()
{
   c_ticks.Close(); c_bars.Close(); c_sigs.Close(); c_orders.Close(); c_trans.Close();
   c_pos.Close(); c_trades.Close(); c_acct.Close(); c_events.Close(); c_chart.Close(); c_params.Close();
}

void TelFlush()
{
   c_ticks.Flush(); c_bars.Flush(); c_sigs.Flush(); c_orders.Flush(); c_trans.Flush();
   c_pos.Flush(); c_trades.Flush(); c_acct.Flush(); c_events.Flush(); c_chart.Flush(); c_params.Flush();
}

long TelRows()
{
   return c_ticks.rows + c_bars.rows + c_sigs.rows + c_orders.rows + c_trans.rows + c_pos.rows +
          c_trades.rows + c_acct.rows + c_events.rows + c_chart.rows + c_params.rows;
}

long TelBytes()
{
   return c_ticks.bytes + c_bars.bytes + c_sigs.bytes + c_orders.bytes + c_trans.bytes + c_pos.bytes +
          c_trades.bytes + c_acct.bytes + c_events.bytes + c_chart.bytes + c_params.bytes;
}

void LogEvent(const string level, const string code, const string msg)
{
   g_last_event = code;
   g_last_event_msg = msg;
   Print("[MMX] ", level, " ", code, " | ", msg);
   if(!InpEnableTelemetry) return;
   c_events.Write(Pfx() + "," + level + "," + code + "," + Q(msg) + "," + StateName(g_state));
}

void LogParam(const string k, const string v)
{
   if(!InpEnableTelemetry) return;
   c_params.Write(Pfx() + "," + Q(k) + "," + Q(v));
}

void LogTick(const SSig &s)
{
   if(!InpEnableTelemetry || !InpLogEveryTick) return;
   long dt = (g_prev_tick.time_msc > 0) ? (g_tick.time_msc - g_prev_tick.time_msc) : 0;
   c_ticks.Write(Pfx() + "," + I(g_tick.time_msc) + "," + I(dt) + "," + D(g_tick.bid, _Digits) + "," +
                 D(g_tick.ask, _Digits) + "," + D(g_tick.last, _Digits) + "," + I((long)g_tick.volume) + "," +
                 I((long)g_tick.flags) + "," + D(g_spread, 0) + "," + I(s.n) + "," + I(s.span) + "," +
                 D(s.up, 1) + "," + D(s.dn, 1) + "," + I(s.dir) + "," + s.note + "," + StateName(g_state) + "," +
                 Q(g_reason) + "," + I(g_own_count) + "," + D(g_float, 2) + "," + D(g_daily_pl, 2));
}

void LogSignal(const SSig &s, const string action, const string reason)
{
   if(!InpEnableTelemetry) return;
   c_sigs.Write(Pfx() + "," + I(s.dir) + "," + action + "," + Q(reason) + "," + D(s.up, 1) + "," + D(s.dn, 1) + "," +
                I(s.n) + "," + I(s.span) + "," + D(g_spread, 0) + "," + D(g_tick.bid, _Digits) + "," +
                D(g_tick.ask, _Digits) + "," + I(InpMinPointsDisplacement) + "," + I(InpMaxMilliseconds) + "," +
                I(g_trend_dir) + "," + D(g_trend_er, 3));
}

void LogOrder(const string action, const int dir, const double vol, const double req, const double sl, const double tp,
              const int attempt, const bool ok, const ulong lat_us, const string cmt)
{
   if(!InpEnableTelemetry) return;
   double fp = m_trade.ResultPrice();
   double slip = (fp > 0) ? ((dir > 0) ? (fp - req) / g_point : (req - fp) / g_point) : 0;
   c_orders.Write(Pfx() + "," + action + "," + I(dir) + "," + D(vol, 2) + "," + D(req, _Digits) + "," +
                  D(sl, _Digits) + "," + D(tp, _Digits) + "," + I(attempt) + "," + (ok ? "1" : "0") + "," +
                  I((long)m_trade.ResultRetcode()) + "," + Q(m_trade.ResultRetcodeDescription()) + "," +
                  D(fp, _Digits) + "," + D(slip, 1) + "," + I((long)m_trade.ResultDeal()) + "," +
                  I((long)m_trade.ResultOrder()) + "," + I((long)lat_us) + "," + D(g_tick.bid, _Digits) + "," +
                  D(g_tick.ask, _Digits) + "," + D(g_spread, 0) + "," + Q(cmt + " | " + m_trade.ResultComment()));
}

void LogPosRow(const int k)
{
   if(!InpEnableTelemetry) return;
   double pull = (g_pos[k].type == POSITION_TYPE_BUY) ? (g_pos[k].extreme - g_pos[k].cur) / g_point
                                                       : (g_pos[k].cur - g_pos[k].extreme) / g_point;
   c_pos.Write(Pfx() + "," + I((long)g_pos[k].ticket) + "," + (g_pos[k].type == POSITION_TYPE_BUY ? "1" : "-1") + "," +
               D(g_pos[k].volume, 2) + "," + D(g_pos[k].open_price, _Digits) + "," + D(g_pos[k].cur, _Digits) + "," +
               D(g_pos[k].pts, 1) + "," + D(g_pos[k].net, 2) + "," + D(g_pos[k].peak_net, 2) + "," +
               D(g_pos[k].trough_net, 2) + "," + D(g_pos[k].peak_pts, 1) + "," + D(g_pos[k].trough_pts, 1) + "," +
               D(g_pos[k].extreme, _Digits) + "," + D(pull, 1) + "," + I(g_tick.time_msc - g_pos[k].open_msc) + "," +
               D(g_pos[k].sl, _Digits) + "," + D(g_pos[k].tp, _Digits));
}

void LogAccount()
{
   if(!InpEnableTelemetry) return;
   c_acct.Write(Pfx() + "," + D(AccountInfoDouble(ACCOUNT_BALANCE), 2) + "," + D(AccountInfoDouble(ACCOUNT_EQUITY), 2) + "," +
                D(AccountInfoDouble(ACCOUNT_MARGIN), 2) + "," + D(AccountInfoDouble(ACCOUNT_MARGIN_FREE), 2) + "," +
                D(AccountInfoDouble(ACCOUNT_MARGIN_LEVEL), 2) + "," + D(AccountInfoDouble(ACCOUNT_PROFIT), 2) + "," +
                D(g_daily_real, 2) + "," + D(g_float, 2) + "," + D(g_daily_pl, 2) + "," + I(g_d_n) + "," + I(g_d_w) + "," +
                I(g_d_l) + "," + I(TerminalInfoInteger(TERMINAL_PING_LAST)) + "," +
                (TerminalInfoInteger(TERMINAL_CONNECTED) ? "1" : "0") + "," + D(g_tick_rate, 1));
}

void LogBar(const MqlRates &r)
{
   if(!InpEnableTelemetry) return;
   c_bars.Write(Pfx() + "," + TimeToString(r.time, TIME_DATE | TIME_SECONDS) + "," + D(r.open, _Digits) + "," +
                D(r.high, _Digits) + "," + D(r.low, _Digits) + "," + D(r.close, _Digits) + "," + I(r.tick_volume) + "," +
                I(r.spread) + "," + I(r.real_volume));
}

string ChartEvName(const int id)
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
   return "ID_" + IntegerToString(id);
}

string ReasonText(const int r)
{
   switch(r)
   {
      case REASON_PROGRAM:     return "PROGRAM (ExpertRemove)";
      case REASON_REMOVE:      return "REMOVE (EA removido do grafico)";
      case REASON_RECOMPILE:   return "RECOMPILE";
      case REASON_CHARTCHANGE: return "CHARTCHANGE (simbolo/periodo)";
      case REASON_CHARTCLOSE:  return "CHARTCLOSE";
      case REASON_PARAMETERS:  return "PARAMETERS (inputs alterados)";
      case REASON_ACCOUNT:     return "ACCOUNT (troca de conta/reconexao)";
      case REASON_TEMPLATE:    return "TEMPLATE";
      case REASON_INITFAILED:  return "INITFAILED";
      case REASON_CLOSE:       return "CLOSE (terminal fechado)";
   }
   return "REASON_" + IntegerToString(r);
}

//+------------------------------------------------------------------+
//| Buffer de ticks + analise do impulso                             |
//+------------------------------------------------------------------+
void BufPush(const MqlTick &t)
{
   g_head = (g_head + 1) % BUF_CAP;
   g_bid[g_head] = t.bid;
   g_msc[g_head] = t.time_msc;
   if(g_count < BUF_CAP) g_count++;
}

void Analyze(SSig &s)
{
   s.dir = 0; s.up = 0; s.dn = 0; s.n = 0; s.span = 0; s.note = "";
   if(g_count < 2 || g_head < 0) { s.note = "buffer"; return; }

   double bid_now = g_bid[g_head];
   long   now     = g_msc[g_head];
   double lo = bid_now, hi = bid_now;
   long   t_old = now;
   int    n = 0;

   for(int i = 0; i < g_count; i++)
   {
      int idx = (g_head - i + BUF_CAP) % BUF_CAP;
      if(now - g_msc[idx] > InpMaxMilliseconds) break;
      if(g_bid[idx] < lo) lo = g_bid[idx];
      if(g_bid[idx] > hi) hi = g_bid[idx];
      t_old = g_msc[idx];
      n++;
   }

   s.up   = (bid_now - lo) / g_point;
   s.dn   = (hi - bid_now) / g_point;
   s.n    = n;
   s.span = now - t_old;

   if(n < InpMinTicksInWindow) { s.note = "poucos_ticks"; return; }

   double thr = (double)InpMinPointsDisplacement;
   bool buy  = (s.up >= thr && s.dn <= s.up * InpMaxPullbackPct / 100.0);
   bool sell = (s.dn >= thr && s.up <= s.dn * InpMaxPullbackPct / 100.0);
   if(buy && sell) { buy = (s.up >= s.dn); sell = !buy; }

   if(!buy && !sell)
   {
      s.note = (s.up >= thr || s.dn >= thr) ? "pullback_excedido" : "sem_impulso";
      return;
   }

   double mv = buy ? s.up : s.dn;
   if(InpMinDispToSpread > 0 && mv < InpMinDispToSpread * g_spread) { s.note = "fraco_vs_spread"; return; }

   s.dir  = buy ? 1 : -1;
   s.note = "SINAL";
}

//+------------------------------------------------------------------+
//| Contexto de tendencia M1 (Efficiency Ratio, ponta viva no bid)   |
//| ER = |liquido| / caminho percorrido. 0 = lateral, 1 = tendencia   |
//+------------------------------------------------------------------+
void TrendUpdate()
{
   g_trend_dir = 0;
   g_trend_er  = 0;
   if(!InpTrendEnable) return;

   int n = MathMax(3, InpTrendBars);
   double c[];
   if(CopyClose(_Symbol, PERIOD_M1, 1, n, c) != n) return;   // c[0] = mais antiga fechada

   // ponta viva: o bid atual entra como ultimo ponto, entao a tendencia reage
   // DENTRO da vela, sem esperar o fechamento dela
   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   if(bid <= 0) return;

   double net = bid - c[0], path = 0;
   for(int i = 1; i < n; i++) path += MathAbs(c[i] - c[i - 1]);
   path += MathAbs(bid - c[n - 1]);

   g_trend_er = (path > 0) ? MathAbs(net) / path : 0;
   if(g_trend_er >= InpTrendMinER) g_trend_dir = (net > 0) ? 1 : -1;
}

//+------------------------------------------------------------------+
//| v2.70: contexto de tendencia maior (M15 + H1), so leitura         |
//| Retorna +1/-1 quando M15 E H1 apontam a mesma direcao com ER     |
//| alto; 0 caso contrario. Nao cria input nem bloqueio.             |
//+------------------------------------------------------------------+
int HtfRun(const ENUM_TIMEFRAMES tf, const int maxN)
{
   // sequencia de velas fechadas da mesma cor, da mais recente para tras
   MqlRates r[];
   if(CopyRates(_Symbol, tf, 1, maxN, r) != maxN) return 0;
   int d = 0, run = 0;
   for(int i = maxN - 1; i >= 0; i--)
   {
      int di = (r[i].close > r[i].open) ? 1 : (r[i].close < r[i].open ? -1 : 0);
      if(di == 0 || (d != 0 && di != d)) break;
      d = di; run++;
   }
   return d * run;   // sinal = direcao, modulo = quantidade de velas
}

// Tendencia FORTE: >= 5 velas M15 seguidas e >= 2 velas H1 seguidas, mesma direcao,
// e o preco ainda andando nessa direcao (bid alem do fechamento da vela M15 anterior)
int HtfTrend()
{
   int m = HtfRun(PERIOD_M15, 12), h = HtfRun(PERIOD_H1, 8);
   if(MathAbs(m) < 5 || MathAbs(h) < 2 || (m > 0) != (h > 0)) return 0;
   double c1[];
   if(CopyClose(_Symbol, PERIOD_M15, 1, 1, c1) != 1) return 0;
   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   return (m > 0 ? (bid >= c1[0] ? 1 : 0) : (bid <= c1[0] ? -1 : 0));
}

//+------------------------------------------------------------------+
//| Estado                                                           |
//+------------------------------------------------------------------+
//--- lista de janelas "HH:MM-HH:MM;..." -> minutos do dia
bool ParseAllowWindows()
{
   g_aw_n = 0;
   ArrayResize(g_aw_s, 0);
   ArrayResize(g_aw_e, 0);
   string txt = InpAllowWindows;
   StringTrimLeft(txt); StringTrimRight(txt);
   if(txt == "") return false;

   string parts[];
   int n = StringSplit(txt, ';', parts);
   for(int i = 0; i < n; i++)
   {
      StringTrimLeft(parts[i]); StringTrimRight(parts[i]);
      if(parts[i] == "") continue;
      string hh[];
      if(StringSplit(parts[i], '-', hh) != 2) return false;
      string a[], b[];
      if(StringSplit(hh[0], ':', a) != 2 || StringSplit(hh[1], ':', b) != 2) return false;
      int s0 = (int)StringToInteger(a[0]) * 60 + (int)StringToInteger(a[1]);
      int e0 = (int)StringToInteger(b[0]) * 60 + (int)StringToInteger(b[1]);
      if(s0 < 0 || s0 > 1439 || e0 < 0 || e0 > 1439 || s0 == e0) return false;
      ArrayResize(g_aw_s, g_aw_n + 1);
      ArrayResize(g_aw_e, g_aw_n + 1);
      g_aw_s[g_aw_n] = s0;
      g_aw_e[g_aw_n] = e0;
      g_aw_n++;
   }
   return (g_aw_n > 0);
}

bool InAllowWindow()
{
   if(!InpAllowWindowsEnable) return true;
   datetime t = (InpAllowTimeBase == TB_UTC) ? TimeGMT() : TimeTradeServer();
   MqlDateTime d;
   TimeToStruct(t, d);
   int m = d.hour * 60 + d.min;
   for(int i = 0; i < g_aw_n; i++)
   {
      if(g_aw_s[i] < g_aw_e[i]) { if(m >= g_aw_s[i] && m < g_aw_e[i]) return true; }
      else                      { if(m >= g_aw_s[i] || m < g_aw_e[i]) return true; }
   }
   return false;
}

//--- Pausa pelo Vectra: o Vectra cria MQL5\Files\Vectra\pausa_<magic>.txt para pausar e apaga para retomar.
//    Mesmo efeito do botao PAUSAR do painel (nao abre entrada nova, continua gerenciando o que esta aberto). O robo confirma
//    criando pausada_<magic>.txt enquanto estiver pausado, para o Vectra saber que ele realmente obedeceu.
bool VectraPausado()
{
   static datetime ult = 0;
   static bool     val = false;
   datetime agora = TimeLocal();
   if(agora != ult)
   {
      ult = agora;
      string mg  = IntegerToString((long)InpMagicNumber);
      string req = "Vectra\\pausa_" + mg + ".txt";
      string ack = "Vectra\\pausada_" + mg + ".txt";
      val = FileIsExist(req);
      bool tem = FileIsExist(ack);
      if(val && !tem) { int h = FileOpen(ack, FILE_WRITE | FILE_TXT | FILE_ANSI); if(h != INVALID_HANDLE) { FileWriteString(h, "pausado"); FileClose(h); } }
      if(!val && tem) FileDelete(ack);
   }
   return val;
}

ENUM_EA_STATE ComputeState(string &why)
{
   why = "";
   if(g_paused) { why = "pausa manual (painel)"; return ST_PAUSED; }
   if(VectraPausado()) { why = "pausa pelo Vectra"; return ST_PAUSED; }

   string pw;
   if(!TradingAllowed(pw)) { why = pw; return ST_BLOCK_TRADING; }

   if(g_block_goal) { why = "meta diaria atingida"; return ST_BLOCK_GOAL; }
   if(g_block_stop) { why = "stop diario atingido"; return ST_BLOCK_STOP; }

   if(InpMaxConsecLosses > 0 && TimeCurrent() < g_pause_until)
   {
      why = "pausa por perdas seguidas ate " + TimeToString(g_pause_until, TIME_SECONDS);
      return ST_BLOCK_LOSSES;
   }

   if(InpSessionEnable)
   {
      MqlDateTime d;
      TimeToStruct(TimeTradeServer(), d);
      if(d.hour < InpSessionStartHour || d.hour >= InpSessionEndHour)
      {
         why = "fora do horario " + IntegerToString(InpSessionStartHour) + "-" + IntegerToString(InpSessionEndHour) + "h";
         return ST_BLOCK_SESSION;
      }
   }

   if(InpAllowWindowsEnable && !InAllowWindow())
   {
      why = "fora das janelas permitidas (" + (InpAllowTimeBase == TB_UTC ? "UTC" : "servidor") + " " + InpAllowWindows + ")";
      return ST_BLOCK_SESSION;
   }

   if(g_own_count >= InpMaxOpenPositions) { why = "limite de posicoes abertas"; return ST_IN_POSITION; }
   if(g_tick.time_msc < g_cooldown_until) { why = "cooldown " + I(g_cooldown_until - g_tick.time_msc) + "ms"; return ST_COOLDOWN; }
   if(g_trades_candle >= InpMaxTradesPerCandle) { why = "limite de entradas na vela M1"; return ST_BLOCK_CANDLE; }
   if(g_spread > InpMaxSpreadPoints) { why = "spread " + D(g_spread, 0) + " > " + I(InpMaxSpreadPoints); return ST_BLOCK_SPREAD; }

   return ST_SCANNING;
}

//+------------------------------------------------------------------+
//| Stops do servidor                                                |
//+------------------------------------------------------------------+
void BuildStops(const int dir, const double price, const double vol, double &sl, double &tp)
{
   sl = 0; tp = 0;
   if(!InpServerSideStops) return;

   double tpd = 0, sld = 0;
   if(InpProfitStyle == PS_TRAILING) tpd = 0;   // trailing: sem TP
   else if(InpTPMode == EXIT_POINTS) tpd = InpTPPoints * g_point;
   else if(InpTPMode == EXIT_MONEY)  tpd = MoneyToDist(InpTPMoney, vol);
   if(InpSLMode == EXIT_POINTS)      sld = InpSLPoints * g_point;
   else if(InpSLMode == EXIT_MONEY)  sld = MoneyToDist(InpSLMoney, vol);

   double lvl = MathMax((double)SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL),
                        (double)SymbolInfoInteger(_Symbol, SYMBOL_TRADE_FREEZE_LEVEL)) * g_point;
   double bid = g_tick.bid, ask = g_tick.ask;

   if(dir > 0)
   {
      if(tpd > 0) tp = MathMax(price + tpd, bid + lvl + g_point);
      if(sld > 0) sl = MathMin(price - sld, bid - lvl - g_point);
   }
   else
   {
      if(tpd > 0) tp = MathMin(price - tpd, ask - lvl - g_point);
      if(sld > 0) sl = MathMax(price + sld, ask + lvl + g_point);
   }
   if(tp > 0) tp = NormalizeDouble(tp, _Digits);
   if(sl > 0) sl = NormalizeDouble(sl, _Digits);
}

bool MarginOK(const int dir, const double vol)
{
   double m = 0;
   ENUM_ORDER_TYPE ot = (dir > 0) ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
   double price = (dir > 0) ? g_tick.ask : g_tick.bid;
   if(!OrderCalcMargin(ot, _Symbol, vol, price, m)) return true;
   return (m <= AccountInfoDouble(ACCOUNT_MARGIN_FREE));
}

//+------------------------------------------------------------------+
//| Envio de ordem a mercado                                         |
//+------------------------------------------------------------------+
//--- comentario da ordem (aparece no MT5 e no orders.csv): identifica o tipo e o nivel
//    ESC n/N = entrada da escada (alavancagem) no nivel n de N | ENTRADA = escada desligada
//    REC n/M = perna de recovery n de M | MASTER n/T = Recovery Master n de T | EMERG = Master 3 de emergencia
string OrderComment(const SSig &s)
{
   string c;
   if(s.note == "recovery")                  c = "MMX REC " + I(g_rec_lvl + 1) + "/" + I(InpRecMaxLevels);
   else if(s.note == "recovery_master")      c = "MMX MASTER " + I(g_master_cnt + 1) + "/" + I(MathMin(2, InpMasterMaxTries));
   else if(s.note == "recovery_emergencia")  c = "MMX EMERG";
   else if(InpLadderEnable && g_lad_n > 1)   c = "MMX ESC " + I(g_lad_idx + 1) + "/" + I(g_lad_n) + (g_ctx_ct ? " CT" : "");
   else                                      c = "MMX ENTRADA" + (g_ctx_ct ? " CT" : "");
   return c;
}

bool SendMarket(const int dir, const double vol, const SSig &s)
{
   bool use_stops = true;
   for(int a = 0; a <= InpRetries + 1; a++)
   {
      if(!SymbolInfoTick(_Symbol, g_tick)) break;
      g_spread = (g_tick.ask - g_tick.bid) / g_point;
      double price = (dir > 0) ? g_tick.ask : g_tick.bid;
      double sl = 0, tp = 0;
      if(use_stops) BuildStops(dir, price, vol, sl, tp);
      if(s.note == "recovery") tp = 0;   // v2.97: perna de recovery nasce sem TP proprio; BasketApplyTP poe o alvo do cesto logo apos o preenchimento

      ulong t0 = GetMicrosecondCount();
      string ocmt = OrderComment(s);
      bool sent = (dir > 0) ? m_trade.Buy(vol, _Symbol, price, sl, tp, ocmt)
                            : m_trade.Sell(vol, _Symbol, price, sl, tp, ocmt);
      ulong lat = GetMicrosecondCount() - t0;
      uint  rc  = m_trade.ResultRetcode();
      bool  done = (rc == TRADE_RETCODE_DONE || rc == TRADE_RETCODE_DONE_PARTIAL || rc == TRADE_RETCODE_PLACED);

      LogOrder("OPEN", dir, vol, price, sl, tp, a, done, lat, sent ? "sent" : "send_failed");

      if(done)
      {
         double fp = m_trade.ResultPrice();
         g_last_fill_px = (fp > 0) ? fp : price;
         g_ctx_valid  = true;
         g_ctx_ms     = GetTickCount64();
         g_ctx_sig    = s;
         g_ctx_spread = g_spread;
         g_ctx_slip   = (fp > 0) ? ((dir > 0) ? (fp - price) / g_point : (price - fp) / g_point) : 0;
         g_ctx_lat    = lat;
         g_ctx_imp    = (dir > 0) ? s.up : s.dn;
         g_ctx_pbwait = g_pb_fire_wait;
         g_ctx_pbret  = g_pb_fire_pct;
         LogEvent("INFO", "ENTRY_FILLED", (dir > 0 ? "BUY " : "SELL ") + D(vol, 2) + " @ " + D(fp > 0 ? fp : price, _Digits) +
                  " up=" + D(s.up, 1) + " dn=" + D(s.dn, 1) + " ticks=" + I(s.n) + " lat_us=" + I((long)lat) +
                  (g_ctx_ct ? " [CONTRA-TENDENCIA]" : "") + " | " + ocmt);
         return true;
      }

      LogEvent("ERROR", "ENTRY_REJECTED", "retcode=" + I((long)rc) + " " + m_trade.ResultRetcodeDescription() +
               " attempt=" + I(a) + " err=" + I(GetLastError()));

      if(rc == TRADE_RETCODE_INVALID_STOPS && use_stops) { use_stops = false; continue; }
      if(rc == TRADE_RETCODE_REQUOTE || rc == TRADE_RETCODE_PRICE_CHANGED || rc == TRADE_RETCODE_PRICE_OFF) continue;
      break;
   }
   return false;
}

//--- janelas sem entrada: "HH:MM-HH:MM;HH:MM-HH:MM" (hora do servidor; fim exclusivo; aceita virada de dia)
bool ParseWindows()
{
   g_win_n = 0;
   ArrayResize(g_win_s, 0);
   ArrayResize(g_win_e, 0);
   string txt = InpBlockWindows;
   StringTrimLeft(txt); StringTrimRight(txt);
   if(txt == "") return true;

   string parts[];
   int n = StringSplit(txt, ';', parts);
   for(int i = 0; i < n; i++)
   {
      StringTrimLeft(parts[i]); StringTrimRight(parts[i]);
      if(parts[i] == "") continue;
      string hh[];
      if(StringSplit(parts[i], '-', hh) != 2) return false;
      string a[], b[];
      if(StringSplit(hh[0], ':', a) != 2 || StringSplit(hh[1], ':', b) != 2) return false;
      int s0 = (int)StringToInteger(a[0]) * 60 + (int)StringToInteger(a[1]);
      int e0 = (int)StringToInteger(b[0]) * 60 + (int)StringToInteger(b[1]);
      if(s0 < 0 || s0 > 1439 || e0 < 0 || e0 > 1439 || s0 == e0) return false;
      ArrayResize(g_win_s, g_win_n + 1);
      ArrayResize(g_win_e, g_win_n + 1);
      g_win_s[g_win_n] = s0;
      g_win_e[g_win_n] = e0;
      g_win_n++;
   }
   return true;
}

void BasketStats(double &vol, double &avg, double &pts);

bool ParseHM(const string txt, int &mins)
{
   string a[];
   if(StringSplit(txt, ':', a) != 2) return false;
   int h = (int)StringToInteger(a[0]), m = (int)StringToInteger(a[1]);
   if(h < 0 || h > 23 || m < 0 || m > 59) return false;
   mins = h * 60 + m;
   return true;
}

//--- fim REAL da sessao de negociacao corrente (sessoes contiguas unidas) e se depois dela vem o fim de semana
datetime g_sess_chk = 0;
int      g_sess_secs = -1;        // segundos ate o fim da sessao corrente (-1 = sem dado/mercado fechado)
bool     g_sess_weekend = false;  // a proxima abertura e > 24 h depois
bool     g_sess_have = false;     // o simbolo informa sessoes

void SessionRefresh()
{
   datetime now = TimeTradeServer();
   if(g_sess_chk != 0 && now - g_sess_chk < 15 && now >= g_sess_chk) return;
   g_sess_chk = now;
   g_sess_secs = -1; g_sess_weekend = false; g_sess_have = false;
   MqlDateTime d; TimeToStruct(now, d);
   datetime day0 = now - (datetime)(d.hour * 3600 + d.min * 60 + d.sec);
   datetime fr[64], to[64]; int n = 0;
   for(int off = 0; off < 9 && n < 60; off++)
   {
      datetime dd = day0 + (datetime)(off * 86400);
      MqlDateTime m; TimeToStruct(dd, m);
      for(uint i = 0; i < 12 && n < 62; i++)
      {
         datetime f, t;
         if(!SymbolInfoSessionTrade(_Symbol, (ENUM_DAY_OF_WEEK)m.day_of_week, i, f, t)) break;
         datetime a = dd + f, b = dd + t;
         if(t <= f) continue;
         if(n > 0 && a <= to[n - 1] + 60) { if(b > to[n - 1]) to[n - 1] = b; }   // contigua com a anterior: une
         else { fr[n] = a; to[n] = b; n++; }
      }
   }
   if(n == 0) return;
   g_sess_have = true;
   for(int i = 0; i < n; i++)
   {
      if(now >= fr[i] && now < to[i])
      {
         g_sess_secs = (int)(to[i] - now);
         g_sess_weekend = (i + 1 >= n) || (fr[i + 1] - to[i] > 24 * 3600);
         return;
      }
   }
}

bool InEodWindow()
{
   if(!InpEodEnable) return false;
   if(InpEodAuto)
   {
      SessionRefresh();
      if(g_sess_have)
      {
         if(g_sess_secs < 0) return false;   // mercado fechado agora: nada a fazer
         int lim = (g_sess_weekend ? InpEodFriMinBefore : InpEodMinBefore) * 60;
         return (g_sess_secs <= lim);
      }
      // simbolo sem sessoes informadas: cai na janela manual
   }
   if(g_eod_s < 0 || g_eod_e < 0) return false;
   MqlDateTime d;
   TimeToStruct(TimeTradeServer(), d);
   int m = d.hour * 60 + d.min;
   if(g_eod_s < g_eod_e) return (m >= g_eod_s && m < g_eod_e);
   return (m >= g_eod_s || m < g_eod_e);
}

//--- log de entrada/saida da janela de encerramento (com o estado do cesto) e zera o pior ponto
void EodTick()
{
   if(!InpEodEnable) return;
   int now = InEodWindow() ? 1 : 0;
   if(now == g_eod_prev) return;
   g_eod_prev = now;
   g_eod_ext = 0.0;
   double bv = 0, ba = 0, bp = 0;
   if(g_own_count > 0 && InpRecEnable && (g_rec_lvl > 0 || g_master_cnt > 0)) BasketStats(bv, ba, bp);
   LogEvent("INFO", now ? "EOD_WINDOW_START" : "EOD_WINDOW_END",
            "posicoes=" + I(g_own_count) + " recovery=" + I(g_rec_lvl) + "/" + I(InpRecMaxLevels) + " master=" + I(g_master_cnt) +
            (now ? (InpEodAuto && g_sess_have ? " | fim_sessao_em=" + I(g_sess_secs / 60) + "min" + (g_sess_weekend ? " (FIM DE SEMANA)" : "") : " | janela manual") : "") +
            " cesto=" + D(bv, 2) + " lot, pts_vs_medio=" + D(bp, 0) + " float=$" + D(g_float, 2) +
            (now == 0 && g_own_count > 0 ? " | POSICIONADO apos a janela" : ""));
   if(now == 0 && g_own_count > 0 && InpEodForce)
      LogEvent("ERROR", "EOD_POSICIONADO", "ENCERRAMENTO NAO CONCLUIDO: cesto ainda aberto ao fim da janela (sem fechamento forcado no prejuizo). posicoes=" + I(g_own_count) + " float=$" + D(g_float, 2));
}

//--- encerramento obrigatorio ativo (janela + cesto/posicao aberta)
bool EodForceOn()
{
   return (InpEodEnable && InpEodForce && g_own_count > 0 && InEodWindow());
}

//--- estados em que o cesto aberto pode agir (no encerramento obrigatorio, meta/stop/limites nao travam o cesto)
bool BasketStateOK()
{
   if(g_state == ST_IN_POSITION || g_state == ST_COOLDOWN) return true;
   if(!EodForceOn()) return false;
   return (g_state != ST_BLOCK_TRADING && g_state != ST_PAUSED && g_state != ST_INIT);
}

bool CrashActive()
{
   return (InpCrashEnable && g_tick.time_msc < g_crash_until_ms);
}

//--- detecta movimento violento: faixa da vela M1 >> mediana OU queda rapida contra o cesto
void CrashUpdate()
{
   if(!InpCrashEnable) return;
   if(g_tick.time_msc < g_crash_next_ms) return;
   g_crash_next_ms = g_tick.time_msc + 250;

   datetime t0 = iTime(_Symbol, PERIOD_M1, 0);
   if(t0 != 0 && t0 != g_crash_bar)
   {
      g_crash_bar = t0;
      MqlRates r[];
      ArraySetAsSeries(r, true);
      int n = CopyRates(_Symbol, PERIOD_M1, 1, InpCrashLookbackBars, r);
      if(n >= 30)
      {
         double rg[];
         ArrayResize(rg, n);
         for(int i = 0; i < n; i++) rg[i] = (r[i].high - r[i].low) / g_point;
         ArraySort(rg);
         g_crash_med = rg[n / 2];
      }
   }
   if(g_crash_med <= 0) return;

   double cur = (iHigh(_Symbol, PERIOD_M1, 0) - iLow(_Symbol, PERIOD_M1, 0)) / g_point;
   double adv = 0.0;
   int win = (g_rec_dir == 0) ? MathMin(InpCrashWindowMin, 15) : InpCrashWindowMin;   // sem cesto, janela longa travaria entradas normais
   double cN = iClose(_Symbol, PERIOD_M1, win);
   if(cN > 0)
   {
      if(g_rec_dir > 0)      adv = (cN - g_tick.bid) / g_point;
      else if(g_rec_dir < 0) adv = (g_tick.ask - cN) / g_point;
      else                   adv = MathMax(cN - g_tick.bid, g_tick.ask - cN) / g_point;
   }
   g_crash_adv = adv;

   bool spike = (cur >= InpCrashRangeMult * g_crash_med && cur >= InpCrashMinRangePts);
   bool move  = (adv >= InpCrashMovePts);
   if(spike || move)
   {
      g_crash_until_ms = g_tick.time_msc + (long)InpCrashHoldMin * 60000;
      if(!g_crash_prev)
         LogEvent("WARN", "CRASH_FREEZE", string(spike ? "faixa_M1" : "queda_rapida") + " faixa=" + D(cur, 0) + " pts (mediana " + D(g_crash_med, 0) + ") contra_cesto=" + D(adv, 0) +
                  " pts em " + I(InpCrashWindowMin) + " min | posicoes=" + I(g_own_count) + " recovery=" + I(g_rec_lvl) + " master=" + I(g_master_cnt) + " float=$" + D(g_float, 2));
   }
   bool now = (g_tick.time_msc < g_crash_until_ms);
   if(g_crash_prev && !now) LogEvent("INFO", "CRASH_RELEASE", "movimento normalizado; novo risco liberado");
   g_crash_prev = now;
}

bool InBlockWindow()
{
   if(g_win_n == 0) return false;
   MqlDateTime d;
   TimeToStruct(TimeTradeServer(), d);
   int m = d.hour * 60 + d.min;
   for(int i = 0; i < g_win_n; i++)
   {
      if(g_win_s[i] < g_win_e[i]) { if(m >= g_win_s[i] && m < g_win_e[i]) return true; }
      else                        { if(m >= g_win_s[i] || m < g_win_e[i]) return true; }
   }
   return false;
}

void TryEntry(const SSig &s)
{
   string skip = "";
   if(InpDirMode == DIR_BUY && s.dir < 0)       skip = "modo_somente_compra";
   else if(InpDirMode == DIR_SELL && s.dir > 0) skip = "modo_somente_venda";
   else if(!InpAllowHedge && ((s.dir > 0 && g_own_sell > 0) || (s.dir < 0 && g_own_buy > 0))) skip = "posicao_oposta_aberta";

   double vol = NormVol(LadderLots());
   if(skip == "" && vol <= 0) skip = "volume_invalido";
   if(skip == "" && !MarginOK(s.dir, vol)) skip = "margem_insuficiente";

   // contra a tendencia M1: nao bloqueia, apenas exige impulso maior
   bool ct = (InpTrendEnable && g_trend_dir != 0 && s.dir == -g_trend_dir);
   if(skip == "" && ct)
   {
      double mv = (s.dir > 0) ? s.up : s.dn;
      if(mv < InpMinPointsDisplacement * InpCTImpulseMult) skip = "contra_tendencia_fraco";
   }
   // v2.70: contra tendencia FORTE M15+H1 (varias velas seguidas) so entra com forca real:
   // impulso x2 sobre o minimo; a leitura M1 acima continua valendo
   int htf = HtfTrend();
   bool cth = (htf != 0 && s.dir == -htf);
   if(skip == "" && cth)
   {
      double mh = (s.dir > 0) ? s.up : s.dn;
      if(mh < InpMinPointsDisplacement * InpCTImpulseMult * 2.0) skip = "contra_tendencia_M15_H1";
   }
   if(cth) ct = true;
   // v2.20: filtros de entrada (todos desligados por padrao)
   double mvv = (s.dir > 0) ? s.up : s.dn;
   if(skip == "" && InpMaxImpulsePts > 0 && mvv > InpMaxImpulsePts) skip = "impulso_excessivo";
   if(skip == "" && InBlockWindow()) skip = "janela_bloqueada";
   if(skip == "" && InEodWindow())   skip = "janela_encerramento";
   if(skip == "" && CrashActive())   skip = "freio_crash";
   if(skip == "" && g_hedge_on)      skip = "hedge_ativo";
   if(skip == "" && InpStackGateMoney > 0)
   {
      for(int q = 0; q < ArraySize(g_pos); q++)
         if(g_pos[q].seen && g_pos[q].net <= -InpStackGateMoney) { skip = "pilha_posicao_negativa"; break; }
   }
   if(skip == "" && InpStackMinGapMs > 0 && g_own_count > 0 && g_last_entry_msc > 0 &&
      g_tick.time_msc - g_last_entry_msc < InpStackMinGapMs) skip = "pilha_intervalo";
   g_ctx_ct = ct;

   if(skip != "")
   {
      if(skip != g_last_skip || g_tick.time_msc - g_last_skip_ms > 500)
      {
         LogSignal(s, "SKIP", skip);
         g_last_skip = skip;
         g_last_skip_ms = g_tick.time_msc;
      }
      return;
   }

   LogSignal(s, "ENTER", ct ? "ok_contra_tendencia" : "ok");
   if(SendMarket(s.dir, vol, s))
   {
      LadderAdvance();
      if(InpRecEnable)
      {
         g_rec_lvl = 0; g_rec_dir = s.dir; g_rec_last_px = g_last_fill_px; g_rec_lot_last = vol; g_rec_next_ms = 0; g_rec_cap_warned = false;
         g_master_cnt = 0; g_em_cnt = 0; MasterResetCycle(); g_m_bar = 0; g_rec_last_ms = g_tick.time_msc;
         RecSave();
      }
      g_trades_candle++;
      g_last_entry_msc = g_tick.time_msc;
      g_cooldown_until = g_tick.time_msc + InpCooldownMs;
      SyncPositions();
   }
   else
   {
      g_cooldown_until = g_tick.time_msc + MathMax(InpCooldownMs, 1000);
   }
}

//+------------------------------------------------------------------+
//| v2.20: entrada por micro-pullback (ordem virtual)                |
//| Em vez de entrar no fim do impulso, arma e espera recuar N% do   |
//| impulso. Cancela se recuar demais ou se o tempo acabar.          |
//+------------------------------------------------------------------+
void PbCancel(const string why)
{
   if(!g_pb_on) return;
   LogSignal(g_pb_sig, "SKIP", why);
   g_pb_on = false;
}

void PullbackStep()
{
   if(g_pb_on)
   {
      if(g_state != ST_SCANNING) { PbCancel("pullback_cancelado_estado"); return; }

      double bid = g_tick.bid;
      if(g_pb_dir > 0) { if(bid > g_pb_ext) g_pb_ext = bid; }
      else             { if(bid < g_pb_ext) g_pb_ext = bid; }

      double range = (g_pb_dir > 0) ? (g_pb_ext - g_pb_base) : (g_pb_base - g_pb_ext);
      double retr  = (g_pb_dir > 0) ? (g_pb_ext - bid)       : (bid - g_pb_ext);
      double pct   = (range > 0) ? retr / range * 100.0 : 0.0;
      long   el    = g_tick.time_msc - g_pb_t0;

      if(pct > InpPullbackInvalidPct) { PbCancel("pullback_invalidado"); return; }
      if(el > InpPullbackWaitMs)      { PbCancel("pullback_expirou");    return; }
      if(pct >= InpPullbackPct)
      {
         SSig s = g_pb_sig;
         s.dir = g_pb_dir;
         g_pb_on = false;
         g_pb_fire_wait = (double)el;
         g_pb_fire_pct  = pct;
         TryEntry(s);
         g_pb_fire_wait = DBL_MAX;
         g_pb_fire_pct  = DBL_MAX;
      }
      return;
   }

   if(g_state == ST_SCANNING && g_sig.dir != 0)
   {
      g_pb_on   = true;
      g_pb_dir  = g_sig.dir;
      g_pb_t0   = g_tick.time_msc;
      g_pb_sig  = g_sig;
      g_pb_ext  = g_tick.bid;
      g_pb_base = (g_sig.dir > 0) ? g_tick.bid - g_sig.up * g_point : g_tick.bid + g_sig.dn * g_point;
      LogSignal(g_sig, "WAIT", "aguarda_pullback");
   }
}

void EntryFlow()
{
   if(!InpPullbackEntry)
   {
      if(g_state == ST_SCANNING && g_sig.dir != 0) TryEntry(g_sig);
      return;
   }
   if(g_pb_on && g_sig.dir == -g_pb_dir) PbCancel("pullback_sinal_oposto");
   PullbackStep();
}

//+------------------------------------------------------------------+
//| Posicoes                                                         |
//+------------------------------------------------------------------+
int FindPos(const ulong ticket)
{
   for(int i = 0; i < ArraySize(g_pos); i++)
      if(g_pos[i].ticket == ticket) return i;
   return -1;
}

void PosInit(SPos &p)
{
   p.ticket = 0; p.type = 0; p.volume = 0; p.open_price = 0; p.open_msc = 0;
   p.extreme = 0; p.cur = 0; p.net = 0; p.pts = 0;
   p.peak_net = -DBL_MAX; p.trough_net = DBL_MAX; p.peak_pts = -DBL_MAX; p.trough_pts = DBL_MAX;
   p.sl = 0; p.tp = 0; p.comm = 0; p.seen = true; p.last_close_try = 0; p.exit_reason = "";
   p.e_up = 0; p.e_dn = 0; p.e_spread = 0; p.e_slip = 0; p.e_n = 0; p.e_lat = 0;
   p.ct = false;
   p.mae_ms = -1; p.p1 = DBL_MAX; p.p3 = DBL_MAX; p.p5 = DBL_MAX;
   p.e_imp = DBL_MAX; p.e_pbwait = DBL_MAX; p.e_pbret = DBL_MAX; p.slip_high = false;
}

void DrawMark(const string nm, const long msc, const double price, const ENUM_OBJECT type, const color c)
{
   if(!InpDrawMarks) return;
   string name = "MMX_M_" + nm;
   if(ObjectFind(0, name) >= 0) return;
   if(ObjectCreate(0, name, type, 0, (datetime)(msc / 1000), price))
   {
      ObjectSetInteger(0, name, OBJPROP_COLOR, c);
      ObjectSetInteger(0, name, OBJPROP_WIDTH, 2);
      ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, name, OBJPROP_HIDDEN, true);
   }
}

//--- comissao/fee acumulada dos deals da posicao (substitui POSITION_COMMISSION, obsoleto)
double DealsCommission(const ulong pos_ticket)
{
   double c = 0;
   if(!HistorySelectByPosition(pos_ticket)) return 0;
   int n = HistoryDealsTotal();
   for(int i = 0; i < n; i++)
   {
      ulong d = HistoryDealGetTicket(i);
      if(d == 0) continue;
      c += HistoryDealGetDouble(d, DEAL_COMMISSION) + HistoryDealGetDouble(d, DEAL_FEE);
   }
   return c;
}

int AddPos(const ulong tk)
{
   int k = ArraySize(g_pos);
   ArrayResize(g_pos, k + 1);
   PosInit(g_pos[k]);
   g_pos[k].ticket     = tk;
   g_pos[k].type       = PositionGetInteger(POSITION_TYPE);
   g_pos[k].volume     = PositionGetDouble(POSITION_VOLUME);
   g_pos[k].open_price = PositionGetDouble(POSITION_PRICE_OPEN);
   g_pos[k].open_msc   = PositionGetInteger(POSITION_TIME_MSC);
   g_pos[k].sl         = PositionGetDouble(POSITION_SL);
   g_pos[k].tp         = PositionGetDouble(POSITION_TP);
   g_pos[k].extreme    = (g_pos[k].type == POSITION_TYPE_BUY) ? g_tick.bid : g_tick.ask;
   g_pos[k].comm       = DealsCommission(tk);

   if(g_ctx_valid && GetTickCount64() - g_ctx_ms < 5000)
   {
      g_pos[k].e_up = g_ctx_sig.up; g_pos[k].e_dn = g_ctx_sig.dn; g_pos[k].e_n = g_ctx_sig.n;
      g_pos[k].e_spread = g_ctx_spread; g_pos[k].e_slip = g_ctx_slip; g_pos[k].e_lat = g_ctx_lat;
      g_pos[k].ct = g_ctx_ct;
      g_pos[k].e_imp = g_ctx_imp; g_pos[k].e_pbwait = g_ctx_pbwait; g_pos[k].e_pbret = g_ctx_pbret;
      g_pos[k].slip_high = (InpSlipHighPts > 0 && g_ctx_slip >= InpSlipHighPts);
      g_ctx_valid = false;
   }

   bool buy = (g_pos[k].type == POSITION_TYPE_BUY);
   LogEvent("INFO", "POSITION_OPENED", "ticket=" + I((long)tk) + (buy ? " BUY " : " SELL ") + D(g_pos[k].volume, 2) +
            " @ " + D(g_pos[k].open_price, _Digits) + " sl=" + D(g_pos[k].sl, _Digits) + " tp=" + D(g_pos[k].tp, _Digits) +
            (g_pos[k].ct ? " CT" : ""));
   DrawMark(I((long)tk) + "_E", g_pos[k].open_msc, g_pos[k].open_price, buy ? OBJ_ARROW_BUY : OBJ_ARROW_SELL, buy ? C_GREEN : C_RED);
   return k;
}

void SyncPositions()
{
   for(int k = 0; k < ArraySize(g_pos); k++) g_pos[k].seen = false;
   g_own_count = 0; g_own_buy = 0; g_own_sell = 0; g_float = 0;

   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong tk = PositionGetTicket(i);
      if(tk == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if(PositionGetInteger(POSITION_MAGIC) != (long)InpMagicNumber) continue;

      int k = FindPos(tk);
      if(k < 0) k = AddPos(tk);
      g_pos[k].seen = true;

      long type = PositionGetInteger(POSITION_TYPE);
      double net = PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP) + g_pos[k].comm;
      double cur = (type == POSITION_TYPE_BUY) ? g_tick.bid : g_tick.ask;

      g_pos[k].type = type;
      g_pos[k].volume = PositionGetDouble(POSITION_VOLUME);
      g_pos[k].sl = PositionGetDouble(POSITION_SL);
      g_pos[k].tp = PositionGetDouble(POSITION_TP);
      g_pos[k].cur = cur;
      g_pos[k].net = net;
      g_pos[k].pts = (type == POSITION_TYPE_BUY) ? (cur - g_pos[k].open_price) / g_point : (g_pos[k].open_price - cur) / g_point;

      if(type == POSITION_TYPE_BUY) { if(cur > g_pos[k].extreme) g_pos[k].extreme = cur; g_own_buy++; }
      else                          { if(cur < g_pos[k].extreme) g_pos[k].extreme = cur; g_own_sell++; }

      if(net > g_pos[k].peak_net) g_pos[k].peak_net = net;
      if(net < g_pos[k].trough_net) g_pos[k].trough_net = net;
      if(g_pos[k].pts > g_pos[k].peak_pts) g_pos[k].peak_pts = g_pos[k].pts;
      if(g_pos[k].pts < g_pos[k].trough_pts)
      {
         g_pos[k].trough_pts = g_pos[k].pts;
         g_pos[k].mae_ms = g_tick.time_msc - g_pos[k].open_msc;
      }
      long age = g_tick.time_msc - g_pos[k].open_msc;
      if(g_pos[k].p1 == DBL_MAX && age >= 1000 && age <= 3000) g_pos[k].p1 = g_pos[k].pts;
      if(g_pos[k].p3 == DBL_MAX && age >= 3000 && age <= 5000) g_pos[k].p3 = g_pos[k].pts;
      if(g_pos[k].p5 == DBL_MAX && age >= 5000 && age <= 7000) g_pos[k].p5 = g_pos[k].pts;

      g_own_count++;
      g_float += net;
   }

   for(int k = ArraySize(g_pos) - 1; k >= 0; k--)
   {
      if(g_pos[k].seen) continue;
      OnPositionClosed(k);
      int n = ArraySize(g_pos);
      for(int j = k; j < n - 1; j++) g_pos[j] = g_pos[j + 1];
      ArrayResize(g_pos, n - 1);
   }

   for(int k = 0; k < ArraySize(g_pos); k++) LogPosRow(k);
   if(g_own_count == 0) g_close_all_req = false;
}

string DealReasonText(const long r)
{
   switch((int)r)
   {
      case DEAL_REASON_SL:       return "SL_SERVIDOR";
      case DEAL_REASON_TP:       return "TP_SERVIDOR";
      case DEAL_REASON_SO:       return "STOP_OUT";
      case DEAL_REASON_CLIENT:   return "MANUAL_TERMINAL";
      case DEAL_REASON_MOBILE:   return "MANUAL_MOBILE";
      case DEAL_REASON_WEB:      return "MANUAL_WEB";
      case DEAL_REASON_EXPERT:   return "EA";
      case DEAL_REASON_ROLLOVER: return "ROLLOVER";
   }
   return "OUTRO_" + IntegerToString((int)r);
}

void OnPositionClosed(const int k)
{
   SPos p = g_pos[k];
   double profit = 0, comm = 0, swap = 0, fee = 0, cprice = 0;
   long   cmsc = 0, creason = -1;
   bool   found = false;

   if(HistorySelectByPosition(p.ticket))
   {
      int n = HistoryDealsTotal();
      for(int i = 0; i < n; i++)
      {
         ulong d = HistoryDealGetTicket(i);
         if(d == 0) continue;
         profit += HistoryDealGetDouble(d, DEAL_PROFIT);
         comm   += HistoryDealGetDouble(d, DEAL_COMMISSION);
         swap   += HistoryDealGetDouble(d, DEAL_SWAP);
         fee    += HistoryDealGetDouble(d, DEAL_FEE);
         long en = HistoryDealGetInteger(d, DEAL_ENTRY);
         if(en == DEAL_ENTRY_OUT || en == DEAL_ENTRY_INOUT || en == DEAL_ENTRY_OUT_BY)
         {
            cprice  = HistoryDealGetDouble(d, DEAL_PRICE);
            cmsc    = HistoryDealGetInteger(d, DEAL_TIME_MSC);
            creason = HistoryDealGetInteger(d, DEAL_REASON);
            found   = true;
         }
      }
   }

   double net;
   string why = p.exit_reason;
   if(found)
   {
      net = profit + comm + swap + fee;
      if(why == "") why = DealReasonText(creason);
   }
   else
   {
      net = p.net; cprice = p.cur; cmsc = g_tick.time_msc;
      if(why == "") why = "DESCONHECIDO_hist_pendente";
   }

   bool buy = (p.type == POSITION_TYPE_BUY);
   double pts = buy ? (cprice - p.open_price) / g_point : (p.open_price - cprice) / g_point;
   double peak_net = (p.peak_net == -DBL_MAX) ? 0 : p.peak_net;
   double tr_net   = (p.trough_net == DBL_MAX) ? 0 : p.trough_net;
   double peak_pts = (p.peak_pts == -DBL_MAX) ? 0 : p.peak_pts;
   double tr_pts   = (p.trough_pts == DBL_MAX) ? 0 : p.trough_pts;

   if(InpEnableTelemetry)
   {
      c_trades.Write(Pfx() + "," + I((long)p.ticket) + "," + (buy ? "1" : "-1") + "," + D(p.volume, 2) + "," +
                     TsMs(p.open_msc) + "," + D(p.open_price, _Digits) + "," + TsMs(cmsc) + "," + D(cprice, _Digits) + "," +
                     D(pts, 1) + "," + D(profit, 2) + "," + D(comm, 2) + "," + D(swap, 2) + "," + D(fee, 2) + "," + D(net, 2) + "," +
                     I(cmsc - p.open_msc) + "," + D(peak_pts, 1) + "," + D(tr_pts, 1) + "," + D(peak_net, 2) + "," + D(tr_net, 2) + "," +
                     Q(why) + "," + D(p.e_up, 1) + "," + D(p.e_dn, 1) + "," + I(p.e_n) + "," + D(p.e_spread, 0) + "," +
                     D(p.e_slip, 1) + "," + I((long)p.e_lat) + "," + D(p.sl, _Digits) + "," + D(p.tp, _Digits) + "," +
                     (p.ct ? "1" : "0") + "," + (p.mae_ms >= 0 ? I(p.mae_ms) : "") + "," + OptD(p.p1, 1) + "," + OptD(p.p3, 1) + "," +
                     OptD(p.p5, 1) + "," + OptD(p.e_imp, 1) + "," + OptD(p.e_pbwait, 0) + "," + OptD(p.e_pbret, 1) + "," +
                     (p.slip_high ? "1" : "0"));
   }

   LogEvent("INFO", "POSITION_CLOSED", "ticket=" + I((long)p.ticket) + " " + why + " pts=" + D(pts, 1) + " net=" + Sg(net) +
            " hold_ms=" + I(cmsc - p.open_msc));
   DrawMark(I((long)p.ticket) + "_X", cmsc, cprice, OBJ_ARROW_CHECK, net >= 0 ? C_CYAN : C_AMBER);

   if(net < 0) g_consec_losses++; else g_consec_losses = 0;
   if(InpMaxConsecLosses > 0 && g_consec_losses >= InpMaxConsecLosses)
   {
      g_pause_until = TimeCurrent() + InpPauseMinutes * 60;
      LogEvent("WARN", "LOSS_STREAK_PAUSE", I(g_consec_losses) + " perdas seguidas. Pausa de " + I(InpPauseMinutes) + " min");
      g_consec_losses = 0;
   }

   g_cooldown_until = g_tick.time_msc + InpCooldownMs;
   DailyRefresh(true);
}

void ClosePos(const int k, const string reason)
{
   ulong now = GetTickCount64();
   if(now - g_pos[k].last_close_try < 250) return;
   g_pos[k].last_close_try = now;
   g_pos[k].exit_reason = reason;

   ulong t0 = GetMicrosecondCount();
   bool ok = m_trade.PositionClose(g_pos[k].ticket, InpDeviationPoints);
   ulong lat = GetMicrosecondCount() - t0;
   uint rc = m_trade.ResultRetcode();
   bool done = (rc == TRADE_RETCODE_DONE || rc == TRADE_RETCODE_DONE_PARTIAL);
   int dir = (g_pos[k].type == POSITION_TYPE_BUY) ? 1 : -1;
   double req = (dir > 0) ? g_tick.bid : g_tick.ask;

   LogOrder("CLOSE", dir, g_pos[k].volume, req, 0, 0, 0, done, lat, reason + (ok ? "" : " send_failed"));
   if(!done)
      LogEvent("ERROR", "CLOSE_FAILED", "ticket=" + I((long)g_pos[k].ticket) + " motivo=" + reason + " retcode=" + I((long)rc) +
               " " + m_trade.ResultRetcodeDescription());
}

//+------------------------------------------------------------------+
//| Recovery: estatistica do cesto, alvo comum e abertura de pernas  |
//+------------------------------------------------------------------+
void BasketStats(double &vol, double &avg, double &pts)
{
   vol = 0; avg = 0; pts = 0;
   double sv = 0, sp = 0;
   int dir = 0;
   for(int k = 0; k < ArraySize(g_pos); k++)
   {
      if(!g_pos[k].seen) continue;
      sv += g_pos[k].volume; sp += g_pos[k].volume * g_pos[k].open_price;
      dir = (g_pos[k].type == POSITION_TYPE_BUY) ? 1 : -1;
   }
   if(sv <= 0) return;
   vol = sv; avg = sp / sv;
   pts = (dir > 0) ? (g_tick.bid - avg) / g_point : (avg - g_tick.ask) / g_point;
}

void BasketApplyTP()
{
   if(!InpServerSideStops || InpRecTPPoints <= 0) return;
   double vol, avg, pts;
   BasketStats(vol, avg, pts);
   if(vol <= 0) return;
   double lvl = MathMax((double)SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL),
                        (double)SymbolInfoInteger(_Symbol, SYMBOL_TRADE_FREEZE_LEVEL)) * _Point;
   double tp = (g_rec_dir > 0) ? MathMax(avg + InpRecTPPoints * g_point, g_tick.bid + lvl + _Point)
                               : MathMin(avg - InpRecTPPoints * g_point, g_tick.ask - lvl - _Point);
   tp = NormalizeDouble(tp, _Digits);
   double bsl = 0.0;   // SL do cesto no servidor (so se ligado); o fechamento por software continua valendo
   if(InpBasketSLEnable)
   {
      double sd = (InpBasketSLMode == EXIT_POINTS) ? InpBasketSLPoints * g_point : MoneyToDist(InpBasketSLMoney, vol);
      if(sd > 0)
      {
         bsl = (g_rec_dir > 0) ? avg - sd : avg + sd;
         bool okSide = (g_rec_dir > 0) ? (bsl < g_tick.bid - lvl - _Point) : (bsl > g_tick.ask + lvl + _Point);
         bsl = okSide ? NormalizeDouble(bsl, _Digits) : 0.0;
      }
   }
   for(int k = 0; k < ArraySize(g_pos); k++)
   {
      if(!g_pos[k].seen) continue;
      if(!PositionSelectByTicket(g_pos[k].ticket)) continue;
      double curSL = PositionGetDouble(POSITION_SL);
      double newSL = (bsl > 0) ? bsl : curSL;
      if(MathAbs(g_pos[k].tp - tp) < _Point * 0.5 && MathAbs(curSL - newSL) < _Point * 0.5) continue;
      if(!m_trade.PositionModify(g_pos[k].ticket, newSL, tp))
         LogEvent("ERROR", "REC_TP_MODIFY_FAILED", "ticket=" + I((long)g_pos[k].ticket) + " tp=" + D(tp, _Digits) + " retcode=" + I((long)m_trade.ResultRetcode()) + " " + m_trade.ResultRetcodeDescription());
   }
   LogEvent("INFO", "REC_BASKET_TP", "lotes=" + D(vol, 2) + " preco_medio=" + D(avg, _Digits) + " tp_cesto=" + D(tp, _Digits));
}

//+------------------------------------------------------------------+
//| RECOVERY MASTER                                                  |
//| Roda so depois que TODAS as pernas do recovery normal abriram e  |
//| o cesto continua no negativo. Espera, em TF maior, a tendencia   |
//| contra se ESTICAR (fechamento longe da EMA20 em ATRs) e depois   |
//| PERDER FORCA (barras sem novo extremo adverso e de faixa pequena)|
//| e so entao, com o preco voltando (retracao do extremo em ATRs),  |
//| abre UMA perna grande dimensionada para o cesto fechar no alvo   |
//| com o preco andando apenas InpMasterReachPts a favor.            |
//+------------------------------------------------------------------+
void MasterResetCycle()
{
   g_m_stretch = false; g_m_fade = 0; g_m_ext = 0.0; g_eod_ext = 0.0;
}

void MasterBarUpdate(const int dir)
{
   datetime t = iTime(_Symbol, InpMasterTF, 0);
   if(t == 0 || t == g_m_bar) return;
   g_m_bar = t;

   MqlRates r[];
   ArraySetAsSeries(r, true);
   if(CopyRates(_Symbol, InpMasterTF, 1, 40, r) < 30) return;   // r[0] = ultima barra FECHADA

   double atr = 0.0;
   for(int i = 0; i < 14; i++)
   {
      double pc = r[i + 1].close;
      double tr = MathMax(r[i].high - r[i].low, MathMax(MathAbs(r[i].high - pc), MathAbs(r[i].low - pc)));
      atr += tr;
   }
   atr /= 14.0;
   if(atr <= 0) return;
   g_m_atr = atr;

   int n = ArraySize(r);
   double ema = r[n - 1].close, k = 2.0 / 21.0;
   for(int i = n - 2; i >= 0; i--) ema = r[i].close * k + ema * (1.0 - k);

   double stretch = (dir > 0) ? (ema - r[0].close) / atr : (r[0].close - ema) / atr;   // ATRs alem da EMA, no sentido adverso
   double barExt  = (dir > 0) ? r[0].low : r[0].high;
   double range   = r[0].high - r[0].low;

   if(stretch >= InpMasterStretchATR)
   {
      if(!g_m_stretch) LogEvent("INFO", "MASTER_STRETCH", "forca contra: " + D(stretch, 1) + " ATR alem da EMA20 (" + EnumToString(InpMasterTF) + ") atr=" + D(atr, _Digits));
      g_m_stretch = true; g_m_fade = 0;
      g_m_ext = (g_m_ext == 0.0) ? barExt : ((dir > 0) ? MathMin(g_m_ext, barExt) : MathMax(g_m_ext, barExt));
      return;
   }
   if(!g_m_stretch) return;

   bool newExt = (dir > 0) ? (barExt < g_m_ext) : (barExt > g_m_ext);
   if(newExt)
   {
      g_m_ext = barExt; g_m_fade = 0;
   }
   else if(range <= InpMasterFadeRangeATR * atr)
   {
      g_m_fade++;
      LogEvent("INFO", "MASTER_FADE", "barra sem novo extremo e de faixa curta: " + I(g_m_fade) + "/" + I(InpMasterFadeBars));
   }
   else g_m_fade = 0;   // barra grande sem novo extremo: ainda vai e volta forte
}

void MasterStep()
{
   if(!InpRecEnable || !InpMasterEnable) return;
   bool eodf = EodForceOn();
   int maxTries = eodf ? 2 : MathMin(2, InpMasterMaxTries);
   if(g_master_cnt >= maxTries) return;
   if(!BasketStateOK()) return;
   if(g_spread > InpMaxSpreadPoints) return;
   if(g_tick.time_msc < g_rec_next_ms) return;

   // relogio do gatilho por tempo: zera sempre que o preco volta ao nivel da ultima perna
   if(g_rec_last_ms <= 0) g_rec_last_ms = g_tick.time_msc;
   if((g_rec_dir > 0 && g_tick.bid >= g_rec_last_px) || (g_rec_dir < 0 && g_tick.ask <= g_rec_last_px)) g_rec_last_ms = g_tick.time_msc;

   double advLast = (g_rec_dir > 0) ? (g_rec_last_px - g_tick.bid) / g_point : (g_tick.ask - g_rec_last_px) / g_point;   // pts alem da ultima perna
   string trig = "";
   double ret = 0.0;

   if(InpMasterByTrend)
   {
      MasterBarUpdate(g_rec_dir);
      if(g_m_stretch && g_m_fade >= InpMasterFadeBars && g_m_atr > 0)
      {
         ret = (g_rec_dir > 0) ? (g_tick.bid - g_m_ext) : (g_m_ext - g_tick.ask);   // retracao a favor a partir do extremo contra
         if(ret >= InpMasterRetraceATR * g_m_atr) trig = "TENDENCIA";
      }
   }
   if(trig == "" && InpMasterByPoints && advLast >= InpMasterPointsFar) trig = "PONTOS";
   if(trig == "" && InpMasterByTime && g_tick.time_msc - g_rec_last_ms >= (long)InpMasterWaitMin * 60000) trig = "TEMPO";
   // FECHAMENTO: na janela de encerramento, com o preco voltando N pts a favor desde o pior ponto, tenta fechar o cesto no dia
   if(InpEodEnable && InpEodMaster && InEodWindow())
   {
      double exq = (g_rec_dir > 0) ? g_tick.bid : g_tick.ask;
      if(g_eod_ext == 0.0) g_eod_ext = exq;
      else g_eod_ext = (g_rec_dir > 0) ? MathMin(g_eod_ext, exq) : MathMax(g_eod_ext, exq);
      double rte = (g_rec_dir > 0) ? (g_tick.bid - g_eod_ext) : (g_eod_ext - g_tick.ask);
      if(trig == "" && rte / g_point >= InpEodRetracePts) { trig = "FECHAMENTO"; ret = rte; }
   }
   // ENCERRAMENTO OBRIGATORIO: recovery esgotado dentro da janela -> o Master entra ja, sem esperar retorno
   if(trig == "" && eodf) trig = "ENCERRAMENTO";
   if(trig == "") return;

   // 2a tentativa: o preco precisa ter ido bem mais longe contra a ultima perna
   if(g_master_cnt > 0)
   {
      double adv = (g_rec_dir > 0) ? (g_rec_last_px - g_tick.bid) / g_point : (g_tick.ask - g_rec_last_px) / g_point;
      if(adv < InpMasterRetryAdvPts) return;
   }

   double tv, ta, tpp;
   BasketStats(tv, ta, tpp);
   if(tv <= 0 || tpp >= 0) return;   // so entra com o cesto no negativo

   double P = (g_rec_dir > 0) ? g_tick.ask : g_tick.bid;
   double gap = (g_rec_dir > 0) ? (ta - P) / g_point : (P - ta) / g_point;     // pts do preco medio acima do preco de entrada (cesto de compra)
   double R = InpMasterReachPts - InpRecTPPoints;
   if(R <= 0) return;
   double want = tv * (gap / R - 1.0);                                          // lote para o cesto fechar no alvo com InpMasterReachPts a favor
   if(want <= 0) want = BaseLot();
   double capMult = eodf ? InpEodMasterMaxLotMult : InpMasterMaxLotMult;
   double capTot  = eodf ? MathMax(InpMasterMaxTotalLots, InpEodMasterMaxTotalLots) : InpMasterMaxTotalLots;
   double cap1 = tv * capMult, cap2 = capTot - tv;
   double stp = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
   double wantUp = (stp > 0) ? MathCeil(want / stp - 1e-9) * stp : want;      // arredonda PARA CIMA ao step: nao fica curto
   double lim = MathMin(cap1, cap2);
   double vol = NormVol(MathMin(wantUp, lim));
   bool capped = (lim + 1e-9 < want);
   if(vol <= 0 || tv + vol > capTot + 1e-9)
   {
      if(!g_rec_cap_warned) { LogEvent("WARN", "MASTER_BLOCKED", "teto de lotes do master: cesto " + D(tv, 2) + " + " + D(vol, 2) + " > " + D(capTot, 2)); g_rec_cap_warned = true; }
      return;
   }
   if(!MarginOK(g_rec_dir, vol))
   {
      if(!g_rec_cap_warned) { LogEvent("WARN", "MASTER_BLOCKED", "margem insuficiente para " + D(vol, 2) + " lot"); g_rec_cap_warned = true; }
      return;
   }

   SSig rs = g_sig;
   rs.dir = g_rec_dir; rs.note = "recovery_master";
   LogEvent("INFO", "MASTER_TRY", "tentativa " + I(g_master_cnt + 1) + "/" + I(maxTries) + " gatilho=" + trig + " lote=" + D(vol, 2) + " (ideal " + D(want, 2) + (capped ? ", LIMITADO pelo teto" : "") +
            ") cesto=" + D(tv, 2) + " lot, medio=" + D(ta, _Digits) + ", gap=" + D(gap, 0) + " pts, alem_da_ultima_perna=" + D(advLast, 0) + " pts, parado=" + D((double)(g_tick.time_msc - g_rec_last_ms) / 60000.0, 1) + " min");
   if(SendMarket(g_rec_dir, vol, rs))
   {
      g_master_cnt++;
      g_rec_last_px = g_last_fill_px;
      g_rec_last_ms = g_tick.time_msc;
      g_rec_next_ms = g_tick.time_msc + 500;
      g_rec_cap_warned = false;
      MasterResetCycle();
      RecSave();
      SyncPositions();
      BasketApplyTP();
   }
   else g_rec_next_ms = g_tick.time_msc + 1000;
}

//--- MASTER 3 DE EMERGENCIA: ultimo recurso, 1 vez por cesto, depois de recovery e Masters 1/2 esgotados
void EmergencyStep()
{
   if(!InpEmEnable || !InpRecEnable || g_em_cnt >= 1) return;
   if(g_rec_dir == 0 || g_rec_lvl < InpRecMaxLevels) return;
   if(g_master_cnt < (InpMasterEnable ? MathMin(2, InpMasterMaxTries) : 0)) return;
   if(g_hedge_on) return;                                   // hedge de protecao ja trava o cesto
   if(!InpEmIgnoreBrake && CrashActive()) return;
   if(g_state != ST_IN_POSITION && g_state != ST_COOLDOWN) return;
   if(g_spread > InpMaxSpreadPoints) return;
   if(g_tick.time_msc < g_rec_next_ms || g_rec_last_px <= 0) return;

   double adv = (g_rec_dir > 0) ? (g_rec_last_px - g_tick.bid) / g_point : (g_tick.ask - g_rec_last_px) / g_point;
   if(adv < InpEmTriggerPts) return;

   double tv, ta, tpp;
   BasketStats(tv, ta, tpp);
   if(tv <= 0 || tpp >= 0) return;

   double P = (g_rec_dir > 0) ? g_tick.ask : g_tick.bid;
   double gap = (g_rec_dir > 0) ? (ta - P) / g_point : (P - ta) / g_point;
   double R = InpEmReachPts - InpRecTPPoints;
   if(R <= 0) return;
   double want = tv * (gap / R - 1.0);
   if(want <= 0) want = BaseLot();
   double stp = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
   double wantUp = (stp > 0) ? MathCeil(want / stp - 1e-9) * stp : want;
   double lim = MathMin(MathMin(tv * InpEmMaxLotMult, InpEmMaxLot), InpEmMaxTotalLots - tv);
   double vol = NormVol(MathMin(wantUp, lim));
   bool capped = (lim + 1e-9 < want);
   if(vol <= 0 || tv + vol > InpEmMaxTotalLots + 1e-9)
   {
      if(!g_rec_cap_warned) { LogEvent("WARN", "EM_BLOCKED", "teto de lotes do Master 3: cesto " + D(tv, 2) + " + " + D(vol, 2) + " > " + D(InpEmMaxTotalLots, 2)); g_rec_cap_warned = true; }
      return;
   }
   ENUM_ORDER_TYPE ot = (g_rec_dir > 0) ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
   double mreq = 0.0;
   bool mok = MarginOK(g_rec_dir, vol);
   if(mok && InpEmMinMarginLevel > 0 && OrderCalcMargin(ot, _Symbol, vol, P, mreq))
   {
      double used = AccountInfoDouble(ACCOUNT_MARGIN) + mreq;
      if(used > 0 && AccountInfoDouble(ACCOUNT_EQUITY) / used * 100.0 < InpEmMinMarginLevel) mok = false;
   }
   if(!mok)
   {
      if(!g_rec_cap_warned) { LogEvent("WARN", "EM_BLOCKED", "margem/nivel de margem insuficiente para " + D(vol, 2) + " lot (minimo " + D(InpEmMinMarginLevel, 0) + "%)"); g_rec_cap_warned = true; }
      return;
   }

   SSig rs = g_sig;
   rs.dir = g_rec_dir; rs.note = "recovery_emergencia";
   LogEvent("WARN", "EM_TRY", "MASTER 3 EMERGENCIA lote=" + D(vol, 2) + " (ideal " + D(want, 2) + (capped ? ", LIMITADO pelo teto" : "") + ") cesto=" + D(tv, 2) + " lot, medio=" + D(ta, _Digits) +
            ", gap=" + D(gap, 0) + " pts, alem_da_ultima_ordem=" + D(adv, 0) + " pts, float=$" + D(g_float, 2) + ", freio=" + (CrashActive() ? "ativo" : "inativo"));
   if(SendMarket(g_rec_dir, vol, rs))
   {
      g_em_cnt++;
      g_rec_last_px = g_last_fill_px;
      g_rec_last_ms = g_tick.time_msc;
      g_rec_next_ms = g_tick.time_msc + 500;
      g_rec_cap_warned = false;
      RecSave();
      SyncPositions();
      BasketApplyTP();
   }
   else g_rec_next_ms = g_tick.time_msc + 1000;
}

ulong HedgeMagic() { return InpMagicNumber + 10000; }

bool HedgeFind(double &vol, double &openpx, int &dir)
{
   vol = 0; openpx = 0; dir = 0;
   double sp = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong tk = PositionGetTicket(i);
      if(tk == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if(PositionGetInteger(POSITION_MAGIC) != (long)HedgeMagic()) continue;
      double v = PositionGetDouble(POSITION_VOLUME);
      vol += v; sp += v * PositionGetDouble(POSITION_PRICE_OPEN);
      dir = (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY) ? 1 : -1;
   }
   if(vol <= 0) return false;
   openpx = sp / vol;
   return true;
}

void HedgeClose(const string why)
{
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong tk = PositionGetTicket(i);
      if(tk == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol) continue;
      if(PositionGetInteger(POSITION_MAGIC) != (long)HedgeMagic()) continue;
      double pl = PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP);
      double vv = PositionGetDouble(POSITION_VOLUME);
      bool ok = m_trade.PositionClose(tk, InpDeviationPoints);
      uint rc = m_trade.ResultRetcode();
      LogEvent(ok ? "INFO" : "ERROR", ok ? "HEDGE_CLOSE" : "HEDGE_CLOSE_FAIL",
               "ticket=" + I((long)tk) + " motivo=" + why + " lote=" + D(vv, 2) + " resultado=$" + D(pl, 2) + " retcode=" + I((long)rc));
   }
   g_hedge_next_ms = g_tick.time_msc + 2000;
}

//--- hedge de protecao: no crash contra o cesto, trava a perda com posicao oposta (magic proprio, invisivel ao cesto)
void HedgeStep()
{
   if(!InpHedgeEnable) return;

   double hv, hpx; int hdir;
   bool has = HedgeFind(hv, hpx, hdir);
   g_hedge_on = has;
   if(has)
   {
      double ex = (hdir < 0) ? g_tick.ask : g_tick.bid;
      if(g_hedge_ext == 0.0) g_hedge_ext = ex;
      else g_hedge_ext = (hdir < 0) ? MathMin(g_hedge_ext, ex) : MathMax(g_hedge_ext, ex);
      double gain = (hdir < 0) ? (hpx - g_tick.ask) / g_point : (g_tick.bid - hpx) / g_point;     // pts a favor do hedge
      double retr = (hdir < 0) ? (g_tick.ask - g_hedge_ext) / g_point : (g_hedge_ext - g_tick.bid) / g_point;
      string why = "";
      if(g_own_count == 0)                              why = "CESTO_ENCERRADO";
      else if(gain > 0 && retr >= InpHedgeReleaseRetracePts) why = "RETRACAO_COM_LUCRO";
      else if(gain <= -InpHedgeBackPts)                 why = "PRECO_VOLTOU";
      if(why != "") HedgeClose(why);
      return;
   }
   g_hedge_ext = 0.0;

   if(!InpRecEnable || g_own_count == 0 || g_rec_dir == 0) return;
   if(g_hedge_cnt >= InpHedgeMaxPerBasket) return;
   if(!CrashActive()) return;
   if(g_tick.time_msc < g_hedge_next_ms) return;
   if(g_crash_adv < InpCrashMovePts * 0.5) return;

   double bv, ba, bp;
   BasketStats(bv, ba, bp);
   if(bv <= 0) return;
   double net = 0;
   for(int q = 0; q < ArraySize(g_pos); q++) if(g_pos[q].seen) net += g_pos[q].net;
   if(net > -AccountInfoDouble(ACCOUNT_BALANCE) * InpHedgeLossPct / 100.0) return;

   int hd = -g_rec_dir;
   double vol = NormVol(bv * InpHedgeRatio);
   if(vol <= 0) return;
   if(!MarginOK(hd, vol))
   {
      LogEvent("WARN", "HEDGE_BLOCKED", "margem insuficiente para " + D(vol, 2) + " lot");
      g_hedge_next_ms = g_tick.time_msc + 5000;
      return;
   }

   m_trade.SetExpertMagicNumber(HedgeMagic());
   bool ok = (hd > 0) ? m_trade.Buy(vol, _Symbol, g_tick.ask, 0, 0, "MMX_HEDGE") : m_trade.Sell(vol, _Symbol, g_tick.bid, 0, 0, "MMX_HEDGE");
   uint rc = m_trade.ResultRetcode();
   m_trade.SetExpertMagicNumber(InpMagicNumber);
   bool done = (rc == TRADE_RETCODE_DONE || rc == TRADE_RETCODE_DONE_PARTIAL);
   if(ok && done)
   {
      g_hedge_cnt++;
      g_hedge_ext = 0.0;
      g_hedge_on = true;
      LogEvent("WARN", "HEDGE_OPEN", string(hd > 0 ? "BUY " : "SELL ") + D(vol, 2) + " @ " + D(m_trade.ResultPrice(), _Digits) + " cesto=" + D(bv, 2) + " lot, medio=" + D(ba, _Digits) +
               ", flutuante=$" + D(net, 2) + ", contra_cesto=" + D(g_crash_adv, 0) + " pts");
   }
   else
   {
      LogEvent("ERROR", "HEDGE_REJECTED", "retcode=" + I((long)rc) + " " + m_trade.ResultRetcodeDescription());
      g_hedge_next_ms = g_tick.time_msc + 3000;
   }
}

//+------------------------------------------------------------------+
//| MASTER POR ORDEM PENDENTE (InpMPEnable)                          |
//| O Master e colocado como Buy/Sell Limit a N pts da ultima ordem  |
//| do cesto. O EA mantem, AFASTA (tendencia contra forte) ou        |
//| CANCELA (tempo, freio, hedge, bloqueio) a pendente. Lote         |
//| dimensionado no preco da pendente; ao afastar, e recalculado.    |
//+------------------------------------------------------------------+
int MPSlot()
{
   if(g_rec_dir == 0 || g_rec_lvl < InpRecMaxLevels) return 0;
   int mt = InpMasterEnable ? MathMin(2, InpMasterMaxTries) : 0;
   if(g_master_cnt < mt) return g_master_cnt + 1;
   if(InpEmEnable && g_em_cnt < 1) return 3;
   return 0;
}

string MPComment(const int slot)
{
   if(slot == 3) return "MMX EMERG PEND";
   return "MMX MASTER " + I(slot) + "/" + I(MathMin(2, InpMasterMaxTries)) + " PEND";
}

bool MPFind(ulong &tk, double &px, string &cmt)
{
   tk = 0; px = 0.0; cmt = "";
   for(int i = OrdersTotal() - 1; i >= 0; i--)
   {
      ulong t = OrderGetTicket(i);
      if(t == 0) continue;
      if(OrderGetString(ORDER_SYMBOL) != _Symbol) continue;
      if(OrderGetInteger(ORDER_MAGIC) != (long)InpMagicNumber) continue;
      string c = OrderGetString(ORDER_COMMENT);
      if(StringFind(c, "PEND") < 0) continue;
      tk = t; px = OrderGetDouble(ORDER_PRICE_OPEN); cmt = c;
      return true;
   }
   return false;
}

void MPDelete(const string why)
{
   ulong tk; double px; string cmt;
   for(int n = 0; n < 5 && MPFind(tk, px, cmt); n++)
   {
      ulong t0 = GetMicrosecondCount();
      m_trade.OrderDelete(tk);
      ulong lat = GetMicrosecondCount() - t0;
      uint rc = m_trade.ResultRetcode();
      bool done = (rc == TRADE_RETCODE_DONE);
      LogOrder("PEND_DELETE", g_rec_dir, 0.0, px, 0.0, 0.0, n, done, lat, why);
      LogEvent(done ? "INFO" : "ERROR", done ? "MP_CANCEL" : "MP_CANCEL_FAIL", "pendente " + cmt + " @ " + D(px, _Digits) + " cancelada: " + why +
               (done ? "" : " | retcode=" + I((long)rc) + " " + m_trade.ResultRetcodeDescription()));
      if(!done) break;
   }
   g_mp_tk = 0;
}

//--- dimensiona o lote do Master para o cesto fechar no alvo se o preco voltar so N pts a favor a partir de 'px'
bool MPSize(const int slot, const double px, double &vol, double &want, bool &capped, string &why)
{
   double tv, ta, tpp;
   BasketStats(tv, ta, tpp);
   if(tv <= 0) { why = "cesto vazio"; return false; }
   double reach = InpMasterReachPts, mult = InpMasterMaxLotMult, mxLot = 1e9, mxTot = InpMasterMaxTotalLots;
   if(slot == 3) { reach = InpEmReachPts; mult = InpEmMaxLotMult; mxLot = InpEmMaxLot; mxTot = InpEmMaxTotalLots; }
   double gap = (g_rec_dir > 0) ? (ta - px) / g_point : (px - ta) / g_point;
   double R = reach - InpRecTPPoints;
   if(R <= 0) { why = "alcance <= alvo do cesto"; return false; }
   want = tv * (gap / R - 1.0);
   if(want <= 0) want = BaseLot();
   double stp = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
   double wantUp = (stp > 0) ? MathCeil(want / stp - 1e-9) * stp : want;
   double lim = MathMin(MathMin(tv * mult, mxLot), mxTot - tv);
   vol = NormVol(MathMin(wantUp, lim));
   capped = (lim + 1e-9 < want);
   if(vol <= 0 || tv + vol > mxTot + 1e-9) { why = "teto de lotes: cesto " + D(tv, 2) + " + " + D(vol, 2) + " > " + D(mxTot, 2); return false; }
   ENUM_ORDER_TYPE ot = (g_rec_dir > 0) ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
   double m = 0.0;
   if(OrderCalcMargin(ot, _Symbol, vol, px, m))
   {
      if(m > AccountInfoDouble(ACCOUNT_MARGIN_FREE)) { why = "margem livre insuficiente para " + D(vol, 2) + " lot"; return false; }
      if(slot == 3 && InpEmMinMarginLevel > 0)
      {
         double used = AccountInfoDouble(ACCOUNT_MARGIN) + m;
         if(used > 0 && AccountInfoDouble(ACCOUNT_EQUITY) / used * 100.0 < InpEmMinMarginLevel) { why = "nivel de margem abaixo de " + D(InpEmMinMarginLevel, 0) + "%"; return false; }
      }
   }
   return true;
}

double MPDist(const int slot)
{
   double d = (slot == 1) ? InpMP1Pts : InpMP2Pts;
   if(slot == 3) d = InpEmTriggerPts;
   return d;
}

//--- preco programado do Master (ultima ordem do cesto +/- distancia +/- afastamento), alinhado ao tick
double MPLevel(const int slot)
{
   double extra = (slot < 3) ? g_mp_extra : 0.0;
   double ts = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   if(ts <= 0) ts = g_point;
   double d = MPDist(slot) + extra;
   double px = (g_rec_dir > 0) ? g_rec_last_px - d * g_point : g_rec_last_px + d * g_point;
   return NormalizeDouble(MathRound(px / ts) * ts, _Digits);
}

bool MPPlace(const int slot)
{
   double dist = MPDist(slot);
   double extra = (slot < 3) ? g_mp_extra : 0.0;
   double px = MPLevel(slot);

   double lvl = MathMax((double)SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL),
                        (double)SymbolInfoInteger(_Symbol, SYMBOL_TRADE_FREEZE_LEVEL)) * g_point;
   bool valid = (g_rec_dir > 0) ? (px <= g_tick.ask - lvl) : (px >= g_tick.bid + lvl);
   if(!valid)
   {
      if(!g_mp_warn) { LogEvent("WARN", "MP_PASSED", "o preco ja passou do ponto programado " + D(px, _Digits) + " (ask=" + D(g_tick.ask, _Digits) + " bid=" + D(g_tick.bid, _Digits) + "): pendente so entra quando o preco voltar"); g_mp_warn = true; }
      return false;
   }

   double vol = 0.0, want = 0.0; bool capped = false; string why = "";
   if(!MPSize(slot, px, vol, want, capped, why))
   {
      if(!g_rec_cap_warned) { LogEvent("WARN", "MP_BLOCKED", "Master pendente " + I(slot) + " nao colocado: " + why); g_rec_cap_warned = true; }
      return false;
   }

   string cmt = MPComment(slot);
   ulong t0 = GetMicrosecondCount();
   m_trade.SetTypeFilling(ORDER_FILLING_RETURN);
   if(g_rec_dir > 0) m_trade.BuyLimit(vol, px, _Symbol, 0.0, 0.0, ORDER_TIME_GTC, 0, cmt);
   else              m_trade.SellLimit(vol, px, _Symbol, 0.0, 0.0, ORDER_TIME_GTC, 0, cmt);
   m_trade.SetTypeFillingBySymbol(_Symbol);
   ulong lat = GetMicrosecondCount() - t0;
   uint rc = m_trade.ResultRetcode();
   bool done = (rc == TRADE_RETCODE_DONE || rc == TRADE_RETCODE_PLACED);
   LogOrder("PEND_PLACE", g_rec_dir, vol, px, 0.0, 0.0, 0, done, lat, cmt);
   if(!done)
   {
      LogEvent("ERROR", "MP_REJECTED", "pendente " + cmt + " @ " + D(px, _Digits) + " lote=" + D(vol, 2) + " retcode=" + I((long)rc) + " " + m_trade.ResultRetcodeDescription());
      g_rec_next_ms = g_tick.time_msc + 2000;
      return false;
   }
   g_mp_tk = m_trade.ResultOrder();
   g_mp_slot = slot; g_mp_px = px; g_mp_placed_ms = g_tick.time_msc; g_mp_warn = false; g_rec_cap_warned = false;
   LogEvent("INFO", "MP_PLACED", cmt + " " + (g_rec_dir > 0 ? "BUY LIMIT " : "SELL LIMIT ") + D(vol, 2) + " @ " + D(px, _Digits) + " (ideal " + D(want, 2) + (capped ? ", LIMITADO pelo teto" : "") +
            ") alem_da_ultima_ordem=" + D(dist + extra, 0) + " pts (afastamento " + D(extra, 0) + ")");
   return true;
}

//--- confere se a pendente foi executada / sumiu; adota uma pendente orfa (recarga do EA)
void MPReconcile()
{
   if(g_mp_tk != 0)
   {
      if(OrderSelect(g_mp_tk)) { g_mp_gone_ms = 0; return; }
      if(!HistoryOrderSelect(g_mp_tk))
      {
         if(g_mp_gone_ms == 0) g_mp_gone_ms = g_tick.time_msc;
         if(g_tick.time_msc - g_mp_gone_ms > 10000) { LogEvent("WARN", "MP_LOST", "pendente " + I((long)g_mp_tk) + " nao encontrada no historico"); g_mp_tk = 0; g_mp_gone_ms = 0; }
         return;
      }
      g_mp_gone_ms = 0;
      ulong old = g_mp_tk; g_mp_tk = 0;
      long st = HistoryOrderGetInteger(old, ORDER_STATE);
      if(st != ORDER_STATE_FILLED && st != ORDER_STATE_PARTIAL)
      {
         LogEvent("WARN", "MP_GONE", "pendente " + I((long)old) + " saiu sem executar (estado " + I(st) + ")");
         return;
      }
      double fpx = g_mp_px;
      long pid = HistoryOrderGetInteger(old, ORDER_POSITION_ID);
      if(pid > 0 && HistorySelectByPosition(pid))
      {
         for(int i = HistoryDealsTotal() - 1; i >= 0; i--)
         {
            ulong d = HistoryDealGetTicket(i);
            if(d != 0 && HistoryDealGetInteger(d, DEAL_ENTRY) == DEAL_ENTRY_IN) { fpx = HistoryDealGetDouble(d, DEAL_PRICE); break; }
         }
      }
      int slot = g_mp_slot;
      if(slot == 3) g_em_cnt++; else g_master_cnt++;
      g_rec_last_px = fpx;
      g_rec_last_ms = g_tick.time_msc;
      g_rec_next_ms = g_tick.time_msc + 500;
      g_rec_cap_warned = false;
      g_mp_extra = 0.0; g_mp_cool_ms = 0; g_mp_warn = false;
      MasterResetCycle();
      RecSave();
      SyncPositions();
      BasketApplyTP();
      LogEvent("INFO", "MP_FILLED", "Master pendente " + I(slot) + " executado @ " + D(fpx, _Digits) + " (programado " + D(g_mp_px, _Digits) + ") | master=" + I(g_master_cnt));
      return;
   }
   ulong tk; double px; string cmt;
   if(MPFind(tk, px, cmt))
   {
      g_mp_tk = tk; g_mp_px = px; g_mp_placed_ms = g_tick.time_msc;
      g_mp_slot = g_master_cnt + 1;
      if(StringFind(cmt, "EMERG") >= 0) g_mp_slot = 3;
      LogEvent("WARN", "MP_ADOPTED", "pendente existente adotada: " + cmt + " @ " + D(px, _Digits));
   }
}

//--- perto do fim da sessao (janela de encerramento) ou mercado fechado: nenhuma pendente pode ficar pendurada
bool MPNearClose()
{
   if(InEodWindow()) return true;
   if(InpEodAuto) { SessionRefresh(); if(g_sess_have && g_sess_secs < 0) return true; }
   return false;
}

void MasterPendStep()
{
   MPReconcile();
   int slot = MPSlot();
   long now = g_tick.time_msc;

   bool stateOK = (g_state == ST_IN_POSITION || g_state == ST_COOLDOWN);
   bool brake = (InpMPCancelOnCrash && CrashActive());
   if(slot == 3 && InpEmIgnoreBrake) brake = false;
   string why = "";
   if(slot == 0)             why = "sem Master pendente neste estado do cesto";
   else if(g_hedge_on)        why = "hedge ativo";
   else if(!stateOK)         why = "bloqueio do EA (" + "estado" + ")";
   else if(brake)            why = "freio de crash ativo";
   else if(g_mp_tk != 0 && slot != g_mp_slot) why = "slot mudou";
   if(why != "")
   {
      if(g_mp_tk != 0) MPDelete(why);
      return;
   }

   bool adaptive = (slot < 3 && InpMPAdaptive);
   if(adaptive) MasterBarUpdate(g_rec_dir);
   bool unfav = (adaptive && g_m_stretch && g_m_fade < InpMasterFadeBars);   // tendencia contra esticou e ainda nao perdeu forca

   double lvl = MPLevel(slot);
   double toLvl = (g_rec_dir > 0) ? (g_tick.ask - lvl) / g_point : (lvl - g_tick.bid) / g_point;   // pts do preco ate o ponto programado

   // GUARDA DE VELOCIDADE (reacao rapida): preco correndo para o ponto programado => cancela na hora e espera acalmar
   if(slot < 3 && InpMPSpeedPts > 0 && toLvl <= InpMPArmPts * 2.0)
   {
      if(toLvl > g_mp_ref || now - g_mp_ref_ms > InpMPSpeedMs) { g_mp_ref = toLvl; g_mp_ref_ms = now; }
      else if(g_mp_ref - toLvl >= InpMPSpeedPts)
      {
         LogEvent("WARN", "MP_SPEED", "preco correndo para o ponto programado: " + D(g_mp_ref - toLvl, 0) + " pts em " + I(now - g_mp_ref_ms) + " ms (a " + D(toLvl, 0) + " pts)");
         if(g_mp_tk != 0) MPDelete("movimento rapido: preco correndo para a pendente");
         g_mp_cool_ms = now + (long)InpMPSpeedCoolSec * 1000;
         g_mp_ref = toLvl; g_mp_ref_ms = now;
         return;
      }
   }
   else { g_mp_ref = toLvl; g_mp_ref_ms = now; }

   if(g_mp_tk != 0)
   {
      double toPend = (g_rec_dir > 0) ? (g_tick.ask - g_mp_px) / g_point : (g_mp_px - g_tick.bid) / g_point;
      if(toPend > InpMPArmPts * 2.0)
      {
         MPDelete("preco longe (" + D(toPend, 0) + " pts): pendente so fica dentro da zona de armar (" + D(InpMPArmPts, 0) + " pts)");
         g_mp_cool_ms = now + 15000;   // evita abrir e fechar a pendente em ciclos curtos na borda da zona
         return;
      }
      if(InpMPRecalcSec > 0 && now >= g_mp_rc_ms)
      {
         g_mp_rc_ms = now + (long)InpMPRecalcSec * 1000;
         double nlvl = MPLevel(slot);
         double ovol = OrderSelect(g_mp_tk) ? OrderGetDouble(ORDER_VOLUME_CURRENT) : 0.0;
         double nvol = 0.0, nwant = 0.0; bool ncap = false; string nwhy = "";
         bool nok = MPSize(slot, nlvl, nvol, nwant, ncap, nwhy);
         if(!nok || MathAbs(nlvl - g_mp_px) > g_point * 0.5 || MathAbs(nvol - ovol) > 1e-9)
         {
            long keep = g_mp_placed_ms;
            double opx = g_mp_px;
            MPDelete("recalculo: ponto " + D(opx, _Digits) + " -> " + D(nlvl, _Digits) + ", lote " + D(ovol, 2) + " -> " + (nok ? D(nvol, 2) : "invalido (" + nwhy + ")"));
            if(nok && MPPlace(slot)) { g_mp_placed_ms = keep; LogEvent("INFO", "MP_RECALC", "pendente recalculada: ponto " + D(opx, _Digits) + " -> " + D(g_mp_px, _Digits) + ", lote " + D(ovol, 2) + " -> " + D(nvol, 2)); }
            return;
         }
      }
      if(slot < 3 && InpMPMaxWaitMin > 0 && now - g_mp_placed_ms >= (long)InpMPMaxWaitMin * 60000)
      {
         MPDelete("tempo: o preco nao atingiu a pendente em " + I(InpMPMaxWaitMin) + " min");
         g_mp_cool_ms = now + (long)InpMPCoolMin * 60000;
         return;
      }
      if(unfav && now >= g_mp_mod_ms && toPend <= InpMPNearPts)
      {
         g_mp_mod_ms = now + 1000;
         g_mp_extra += InpMPStepPts;
         if(g_mp_extra > InpMPMaxExtraPts)
         {
            g_mp_extra = InpMPMaxExtraPts;
            MPDelete("tendencia contra ainda forte alem do afastamento maximo (" + D(InpMPMaxExtraPts, 0) + " pts)");
            g_mp_cool_ms = now + (long)InpMPCoolMin * 60000;
            return;
         }
         long keep = g_mp_placed_ms;
         double oldpx = g_mp_px;
         MPDelete("afastando: tendencia contra forte, preco a " + D(toPend, 0) + " pts da pendente");
         if(MPPlace(slot)) { g_mp_placed_ms = keep; LogEvent("INFO", "MP_MOVE", "pendente afastada de " + D(oldpx, _Digits) + " para " + D(g_mp_px, _Digits) + " (afastamento " + D(g_mp_extra, 0) + " pts)"); }
      }
      return;
   }

   if(now < g_mp_cool_ms || now < g_rec_next_ms) return;
   if(g_spread > InpMaxSpreadPoints) return;
   if(unfav) return;                  // espera a tendencia contra perder forca antes de colocar
   if(toLvl > InpMPArmPts) return;    // fora da zona de armar: nada parado no mercado
   double tv, ta, tpp;
   BasketStats(tv, ta, tpp);
   if(tv <= 0 || tpp >= 0) return;
   MPPlace(slot);
}

void RecoveryStep()
{
   if(!InpRecEnable) return;

   if(g_own_count == 0)
   {
      if(InpMPEnable && (g_mp_tk != 0 || OrdersTotal() > 0)) MPDelete("cesto encerrado");
      if(g_rec_dir != 0 || g_rec_lvl > 0)
      {
         LogEvent("INFO", "REC_BASKET_END", "pernas_recovery=" + I(g_rec_lvl) + " | escada segue no nivel " + I(g_lad_idx + 1) + "/" + I(g_lad_n) + " (" + D(LadderLots(), 2) + " lot)");
         RecReset();
      }
      return;
   }

   // cesto aberto sem estado (recarga do EA): recarrega o salvo ou reconstroi dos dados das posicoes
   if(g_rec_dir == 0)
   {
      if(!MQLInfoInteger(MQL_TESTER) && GlobalVariableCheck(RecKey("D")))
      {
         g_rec_lvl = (int)GlobalVariableGet(RecKey("L")); g_rec_dir = (int)GlobalVariableGet(RecKey("D"));
         g_rec_last_px = GlobalVariableGet(RecKey("P")); g_rec_lot_last = GlobalVariableGet(RecKey("V"));
         if(GlobalVariableCheck(RecKey("M"))) g_master_cnt = (int)GlobalVariableGet(RecKey("M"));
         if(GlobalVariableCheck(RecKey("E"))) g_em_cnt = (int)GlobalVariableGet(RecKey("E"));
      }
      else
      {
         int w = -1;
         for(int k = 0; k < ArraySize(g_pos); k++)
         {
            if(!g_pos[k].seen) continue;
            bool b = (g_pos[k].type == POSITION_TYPE_BUY);
            g_rec_dir = b ? 1 : -1;
            if(w < 0 || (b ? g_pos[k].open_price < g_pos[w].open_price : g_pos[k].open_price > g_pos[w].open_price)) w = k;
         }
         if(w >= 0) { g_rec_last_px = g_pos[w].open_price; g_rec_lot_last = g_pos[w].volume; }
         g_rec_lvl = MathMax(0, g_own_count - 1);
      }
      g_rec_last_ms = g_tick.time_msc;
      LogEvent("WARN", "REC_STATE_RESTORED", "dir=" + I(g_rec_dir) + " pernas=" + I(g_rec_lvl) + " ultima=" + D(g_rec_last_px, _Digits));
   }

   bool mpclose = (InpMPEnable && MPNearClose());   // perto do fim da sessao / mercado fechado: nada de pendente
   if(mpclose && (g_mp_tk != 0 || OrdersTotal() > 0)) MPDelete("encerramento: nenhuma ordem pendente ate o fim da sessao");
   if(InpMPEnable && !mpclose) MasterPendStep(); else EmergencyStep();   // Master pendente (v2.96) ou Master 3 a mercado
   bool eodf = EodForceOn();
   if((CrashActive() && !eodf) || g_hedge_on) return;   // freio de crash / hedge ativo: nenhuma perna nem Master novos (no encerramento obrigatorio o freio nao trava o cesto)
   if(g_rec_lvl >= InpRecMaxLevels) { if(!InpMPEnable || mpclose) MasterStep(); return; }
   if(!BasketStateOK()) return;     // bloqueios (meta/stop, trading) valem tambem aqui, exceto no encerramento obrigatorio
   if(g_spread > InpMaxSpreadPoints) return;
   if(g_tick.time_msc < g_rec_next_ms) return;
   if(g_rec_last_px <= 0) return;

   double adverse = (g_rec_dir > 0) ? (g_rec_last_px - g_tick.bid) / g_point : (g_tick.ask - g_rec_last_px) / g_point;
   double need = InpRecDistPts * MathPow(MathMax(1.0, InpRecDistMult), (double)g_rec_lvl);
   if(eodf) need *= MathMax(0.1, MathMin(1.0, InpEodRecDistMult));
   if(adverse < need) return;

   double lot = (g_rec_lvl == 0) ? g_rec_lot_last : g_rec_lot_last * MathMax(1.0, InpRecLotMult);
   double vol = NormVol(lot);
   double tv, ta, tpp;
   BasketStats(tv, ta, tpp);
   if(vol <= 0) return;
   if(tv + vol > InpRecMaxTotalLots + 1e-9)
   {
      if(!g_rec_cap_warned) { LogEvent("WARN", "REC_BLOCKED", "teto de contratos do cesto: " + D(tv, 2) + " + " + D(vol, 2) + " > " + D(InpRecMaxTotalLots, 2)); g_rec_cap_warned = true; }
      if(eodf) MasterStep();   // encerramento obrigatorio: recovery travado pelo teto = esgotado; passa ao Master
      return;
   }
   if(!MarginOK(g_rec_dir, vol))
   {
      if(!g_rec_cap_warned) { LogEvent("WARN", "REC_BLOCKED", "margem insuficiente para " + D(vol, 2) + " lot"); g_rec_cap_warned = true; }
      if(eodf) MasterStep();
      return;
   }

   SSig rs = g_sig;
   rs.dir = g_rec_dir; rs.note = "recovery";
   LogEvent("INFO", "REC_LEG_TRY", "perna " + I(g_rec_lvl + 1) + "/" + I(InpRecMaxLevels) + " contra=" + D(adverse, 0) + " pts (>= " + D(need, 0) + ") lot=" + D(vol, 2));
   if(SendMarket(g_rec_dir, vol, rs))
   {
      g_rec_lvl++;
      g_rec_last_px = g_last_fill_px;
      g_rec_last_ms = g_tick.time_msc;
      g_rec_lot_last = vol;
      g_rec_next_ms = g_tick.time_msc + 500;
      g_rec_cap_warned = false;
      RecSave();
      SyncPositions();
      BasketApplyTP();
   }
   else g_rec_next_ms = g_tick.time_msc + 1000;
}

void ManageExits()
{
   bool force_close = ((g_block_goal || g_block_stop) && InpCloseOnDailyLimit);
   bool basket = (InpRecEnable && (g_rec_lvl > 0 || g_master_cnt > 0));
   double bk_vol = 0, bk_avg = 0, bk_pts = 0;
   if(basket) BasketStats(bk_vol, bk_avg, bk_pts);
   double bk_net = 0;
   if(basket) for(int q = 0; q < ArraySize(g_pos); q++) if(g_pos[q].seen) bk_net += g_pos[q].net;
   // encerramento obrigatorio: na janela, cesto/posicoes com liquido acima do minimo fecham a mercado (so no lucro)
   bool eod_close = false;
   if(EodForceOn())
   {
      double all_net = 0;
      for(int q = 0; q < ArraySize(g_pos); q++) if(g_pos[q].seen) all_net += g_pos[q].net;
      eod_close = (all_net > InpEodCloseProfitMoney);
   }

   for(int k = ArraySize(g_pos) - 1; k >= 0; k--)
   {
      string why = "";
      double net = g_pos[k].net, pts = g_pos[k].pts;
      bool buy = (g_pos[k].type == POSITION_TYPE_BUY);
      long hold = g_tick.time_msc - g_pos[k].open_msc;

      if(force_close)             why = g_block_goal ? "META_DIARIA" : "STOP_DIARIO";
      else if(g_close_all_req)    why = "FECHAR_TUDO_PAINEL";
      else if(eod_close)          why = "ENCERRAMENTO_LUCRO";

      // cesto com perna de recovery: as saidas por posicao ficam suspensas, so o alvo do cesto (preco medio) e o que sobra
      if(basket)
      {
         if(why == "" && InpBasketSLEnable && InpBasketSLMode == EXIT_MONEY  && bk_net <= -InpBasketSLMoney)  why = "SL_CESTO_MONEY";
         if(why == "" && InpBasketSLEnable && InpBasketSLMode == EXIT_POINTS && bk_pts <= -InpBasketSLPoints) why = "SL_CESTO_POINTS";
         if(why == "" && bk_pts >= InpRecTPPoints) why = "TP_CESTO";
         if(why != "") ClosePos(k, why);
         continue;
      }

      bool trl = (InpProfitStyle == PS_TRAILING);
      if(why == "" && !trl && InpTPMode == EXIT_MONEY  && net >= InpTPMoney)    why = "TP_MONEY";
      if(why == "" && !trl && InpTPMode == EXIT_POINTS && pts >= InpTPPoints)   why = "TP_POINTS";
      if(why == "" && InpSLMode == EXIT_MONEY  && net <= -InpSLMoney)   why = "SL_MONEY";
      if(why == "" && InpSLMode == EXIT_POINTS && pts <= -InpSLPoints)  why = "SL_POINTS";
      // v2.98: stop de tempo. Uma checagem na janela [N min, N min + janela]: liquido negativo -> fecha; positivo segue ate TP/RECOIL/SL
      if(why == "" && InpTimeStopEnable && InpTimeStopMin > 0)
      {
         long t0 = (long)InpTimeStopMin * 60000;
         if(hold >= t0 && hold < t0 + (long)InpTimeStopWindowSec * 1000 && net < 0) why = "STOP_TEMPO";
      }

      if(why == "" && trl)
      {
         // trailing: topo de lucro em pontos desde a abertura; arma em N pts e sai ao devolver D pts (sempre com lucro)
         double peak = buy ? (g_pos[k].extreme - g_pos[k].open_price) / g_point : (g_pos[k].open_price - g_pos[k].extreme) / g_point;
         double pullt = buy ? (g_pos[k].extreme - g_pos[k].cur) / g_point : (g_pos[k].cur - g_pos[k].extreme) / g_point;
         if(peak >= InpTrailActPts && pullt >= InpTrailDistPts && pts > 0) why = "TRAILING";
      }
      if(why == "" && !trl && InpRecoilEnable && net > InpRecoilMinProfit)
      {
         double pull = buy ? (g_pos[k].extreme - g_pos[k].cur) / g_point : (g_pos[k].cur - g_pos[k].extreme) / g_point;
         if(pull >= InpRecoilPoints) why = "RECOIL";
      }

      // ANTI-PRESO: a posicao foi pro negativo e voltou ao zero a zero -> sai na hora.
      // Nunca fecha no negativo: so reage quando o preco devolve o que tirou.
      if(why == "" && InpEscapeSec > 0)
      {
         int esc = (g_pos[k].ct && InpCTEscapeSec > 0) ? InpCTEscapeSec : InpEscapeSec;
         bool slip_fast = (g_pos[k].slip_high && InpSlipEscapeSec > 0 && InpSlipEscapeSec < esc);
         if(slip_fast) esc = InpSlipEscapeSec;
         if(hold >= (long)esc * 1000 && g_pos[k].trough_net <= -InpEscapeArmMoney && net >= InpEscapeMinMoney)
            why = slip_fast ? "ESCAPE_SLIP" : (g_pos[k].ct ? "ESCAPE_CT" : "ESCAPE");
      }

      // tempo maximo (opcional): tambem so fecha no zero a zero ou lucro
      if(why == "" && InpMaxHoldSec > 0 && hold >= (long)InpMaxHoldSec * 1000 && net >= InpEscapeMinMoney)
         why = "TEMPO_MAX";

      if(why != "") ClosePos(k, why);
   }
}

//+------------------------------------------------------------------+
//| Resultado diario                                                 |
//+------------------------------------------------------------------+
void DailyRefresh(const bool force)
{
   ulong now = GetTickCount64();
   if(!force && now - g_t_daily < 500) return;
   g_t_daily = now;

   datetime d0 = DayStart(TimeTradeServer());
   if(d0 != g_day0)
   {
      if(g_day0 != 0) LogEvent("INFO", "NEW_DAY", "Novo dia de trading. Metas e bloqueios reiniciados");
      g_day0 = d0;
      g_block_goal = false;
      g_block_stop = false;
      g_consec_losses = 0;
   }

   double real = 0, gp = 0, gl = 0;
   int n = 0, w = 0, l = 0;
   if(HistorySelect(d0, TimeCurrent() + 3600))
   {
      int total = HistoryDealsTotal();
      for(int i = 0; i < total; i++)
      {
         ulong t = HistoryDealGetTicket(i);
         if(t == 0) continue;
         if(HistoryDealGetString(t, DEAL_SYMBOL) != _Symbol) continue;
         if(HistoryDealGetInteger(t, DEAL_MAGIC) != (long)InpMagicNumber) continue;
         long typ = HistoryDealGetInteger(t, DEAL_TYPE);
         if(typ != DEAL_TYPE_BUY && typ != DEAL_TYPE_SELL) continue;

         double v = HistoryDealGetDouble(t, DEAL_PROFIT) + HistoryDealGetDouble(t, DEAL_COMMISSION) +
                    HistoryDealGetDouble(t, DEAL_SWAP) + HistoryDealGetDouble(t, DEAL_FEE);
         real += v;
         long en = HistoryDealGetInteger(t, DEAL_ENTRY);
         if(en == DEAL_ENTRY_OUT || en == DEAL_ENTRY_INOUT || en == DEAL_ENTRY_OUT_BY)
         {
            n++;
            if(v > 0) { w++; gp += v; } else { l++; gl += -v; }
         }
      }
   }
   g_daily_real = real;
   g_daily_pl   = real + g_float;
   g_d_n = n; g_d_w = w; g_d_l = l; g_d_gp = gp; g_d_gl = gl;

   if(InpDailyGoalEnable && !g_block_goal && g_daily_pl >= InpDailyGoalMoney)
   {
      g_block_goal = true;
      LogEvent("WARN", "DAILY_GOAL_HIT", "P/L diario " + Sg(g_daily_pl) + " >= meta " + D(InpDailyGoalMoney, 2));
   }
   if(InpDailyStopEnable && !g_block_stop && g_daily_pl <= -MathAbs(InpDailyStopMoney))
   {
      g_block_stop = true;
      LogEvent("WARN", "DAILY_STOP_HIT", "P/L diario " + Sg(g_daily_pl) + " <= stop -" + D(MathAbs(InpDailyStopMoney), 2));
   }
}

//+------------------------------------------------------------------+
//| Nova vela / ambiente                                             |
//+------------------------------------------------------------------+
void NewBarCheck()
{
   datetime t = iTime(_Symbol, PERIOD_M1, 0);
   if(t == 0 || t == g_bar_time) return;
   if(g_bar_time != 0)
   {
      MqlRates r[];
      if(CopyRates(_Symbol, PERIOD_M1, 1, 1, r) == 1) LogBar(r[0]);
   }
   g_bar_time = t;
   g_trades_candle = 0;
   TrendUpdate();
   LogEvent("INFO", "NEW_BAR", "M1 " + TimeToString(t, TIME_DATE | TIME_SECONDS) +
            " trend=" + I(g_trend_dir) + " er=" + D(g_trend_er, 2));
}

void WatchEnv()
{
   string sig = StringFormat("%d%d%d%d", (int)TerminalInfoInteger(TERMINAL_TRADE_ALLOWED), (int)MQLInfoInteger(MQL_TRADE_ALLOWED),
                             (int)AccountInfoInteger(ACCOUNT_TRADE_ALLOWED), (int)TerminalInfoInteger(TERMINAL_CONNECTED));
   if(sig != g_env_sig)
   {
      if(g_env_sig != "")
         LogEvent("WARN", "ENV_CHANGE", "algo_terminal/algo_ea/conta/conectado: " + g_env_sig + " -> " + sig);
      g_env_sig = sig;
   }
}

void RotateDayIfNeeded()
{
   if(!InpEnableTelemetry) return;
   MqlDateTime d;
   TimeToStruct(TimeTradeServer(), d);
   string day = StringFormat("%04d%02d%02d", d.year, d.mon, d.day);
   if(day == g_day_tag) return;
   LogEvent("INFO", "TELEMETRY_ROTATE_DAY", "Novo dia " + day + ". Pasta anterior preservada: " + g_dir);
   TelClose();
   TelOpen();
   LogEvent("INFO", "TELEMETRY_ROTATED", "Nova pasta: " + g_dir);
}

//+------------------------------------------------------------------+
//| Tema do grafico (com backup/restauracao)                         |
//+------------------------------------------------------------------+
int g_theme_props[] = { CHART_COLOR_BACKGROUND, CHART_COLOR_FOREGROUND, CHART_COLOR_GRID, CHART_COLOR_CHART_UP,
                        CHART_COLOR_CHART_DOWN, CHART_COLOR_CHART_LINE, CHART_COLOR_CANDLE_BULL, CHART_COLOR_CANDLE_BEAR,
                        CHART_COLOR_BID, CHART_COLOR_ASK, CHART_SHOW_GRID };

void ThemeApply()
{
   long vals[11];
   vals[0]  = C'5,8,16';    vals[1]  = C'150,170,200'; vals[2]  = C'16,24,40';
   vals[3]  = C'0,229,170'; vals[4]  = C'255,59,107';  vals[5]  = C'0,229,255';
   vals[6]  = C'0,229,170'; vals[7]  = C'255,59,107';  vals[8]  = C'0,229,255';
   vals[9]  = C'255,184,0'; vals[10] = 0;
   for(int i = 0; i < 11; i++)
   {
      string key = "MMX_BK_" + IntegerToString(ChartID()) + "_" + IntegerToString(i);
      if(!GlobalVariableCheck(key)) GlobalVariableSet(key, (double)ChartGetInteger(0, (ENUM_CHART_PROPERTY_INTEGER)g_theme_props[i]));
      ChartSetInteger(0, (ENUM_CHART_PROPERTY_INTEGER)g_theme_props[i], vals[i]);
   }
}

void ThemeRestore()
{
   for(int i = 0; i < 11; i++)
   {
      string key = "MMX_BK_" + IntegerToString(ChartID()) + "_" + IntegerToString(i);
      if(GlobalVariableCheck(key))
      {
         ChartSetInteger(0, (ENUM_CHART_PROPERTY_INTEGER)g_theme_props[i], (long)GlobalVariableGet(key));
         GlobalVariableDel(key);
      }
   }
}

//+------------------------------------------------------------------+
//| PAINEL HUD                                                       |
//+------------------------------------------------------------------+
void UiReg(const string n, const bool detail)
{
   int k = ArraySize(g_ui_all);
   ArrayResize(g_ui_all, k + 1);
   g_ui_all[k] = n;
   if(detail)
   {
      k = ArraySize(g_ui_det);
      ArrayResize(g_ui_det, k + 1);
      g_ui_det[k] = n;
   }
}

void UiRect(const string n, const int x, const int y, const int w, const int h, const color bg, const color border, const bool detail = true)
{
   ObjectCreate(0, n, OBJ_RECTANGLE_LABEL, 0, 0, 0);
   ObjectSetInteger(0, n, OBJPROP_CORNER, CORNER_LEFT_UPPER);
   ObjectSetInteger(0, n, OBJPROP_XDISTANCE, InpPanelX + x);
   ObjectSetInteger(0, n, OBJPROP_YDISTANCE, InpPanelY + y);
   ObjectSetInteger(0, n, OBJPROP_XSIZE, w);
   ObjectSetInteger(0, n, OBJPROP_YSIZE, h);
   ObjectSetInteger(0, n, OBJPROP_BGCOLOR, bg);
   ObjectSetInteger(0, n, OBJPROP_BORDER_TYPE, BORDER_FLAT);
   ObjectSetInteger(0, n, OBJPROP_COLOR, border);
   ObjectSetInteger(0, n, OBJPROP_WIDTH, 1);
   ObjectSetInteger(0, n, OBJPROP_BACK, false);
   ObjectSetInteger(0, n, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, n, OBJPROP_HIDDEN, true);
   UiReg(n, detail);
}

void UiLabel(const string n, const int x, const int y, const string t, const color c, const int fs,
             const string font = "Consolas", const ENUM_ANCHOR_POINT anc = ANCHOR_LEFT_UPPER, const bool detail = true)
{
   ObjectCreate(0, n, OBJ_LABEL, 0, 0, 0);
   ObjectSetInteger(0, n, OBJPROP_CORNER, CORNER_LEFT_UPPER);
   ObjectSetInteger(0, n, OBJPROP_ANCHOR, anc);
   ObjectSetInteger(0, n, OBJPROP_XDISTANCE, InpPanelX + x);
   ObjectSetInteger(0, n, OBJPROP_YDISTANCE, InpPanelY + y);
   ObjectSetString(0, n, OBJPROP_TEXT, t);
   ObjectSetString(0, n, OBJPROP_FONT, font);
   ObjectSetInteger(0, n, OBJPROP_FONTSIZE, fs);
   ObjectSetInteger(0, n, OBJPROP_COLOR, c);
   ObjectSetInteger(0, n, OBJPROP_BACK, false);
   ObjectSetInteger(0, n, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, n, OBJPROP_HIDDEN, true);
   UiReg(n, detail);
}

void UiButton(const string n, const int x, const int y, const int w, const int h, const string t, const color fg, const color border)
{
   ObjectCreate(0, n, OBJ_BUTTON, 0, 0, 0);
   ObjectSetInteger(0, n, OBJPROP_CORNER, CORNER_LEFT_UPPER);
   ObjectSetInteger(0, n, OBJPROP_XDISTANCE, InpPanelX + x);
   ObjectSetInteger(0, n, OBJPROP_YDISTANCE, InpPanelY + y);
   ObjectSetInteger(0, n, OBJPROP_XSIZE, w);
   ObjectSetInteger(0, n, OBJPROP_YSIZE, h);
   ObjectSetString(0, n, OBJPROP_TEXT, t);
   ObjectSetString(0, n, OBJPROP_FONT, "Consolas");
   ObjectSetInteger(0, n, OBJPROP_FONTSIZE, 9);
   ObjectSetInteger(0, n, OBJPROP_COLOR, fg);
   ObjectSetInteger(0, n, OBJPROP_BGCOLOR, C_PANEL);
   ObjectSetInteger(0, n, OBJPROP_BORDER_COLOR, border);
   ObjectSetInteger(0, n, OBJPROP_BACK, false);
   ObjectSetInteger(0, n, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, n, OBJPROP_HIDDEN, true);
   ObjectSetInteger(0, n, OBJPROP_ZORDER, 10);
   UiReg(n, false);
}

void UiText(const string n, const string t, const color c = clrNONE)
{
   if(ObjectGetString(0, n, OBJPROP_TEXT) != t) ObjectSetString(0, n, OBJPROP_TEXT, t);
   if(c != clrNONE && (color)ObjectGetInteger(0, n, OBJPROP_COLOR) != c) ObjectSetInteger(0, n, OBJPROP_COLOR, c);
}

void UiBar(const string n, const double frac, const color c, const int maxw)
{
   int w = (int)MathRound(MathMax(0.0, MathMin(1.0, frac)) * maxw);
   if(w < 1) w = 1;
   if((int)ObjectGetInteger(0, n, OBJPROP_XSIZE) != w) ObjectSetInteger(0, n, OBJPROP_XSIZE, w);
   if((color)ObjectGetInteger(0, n, OBJPROP_BGCOLOR) != c)
   {
      ObjectSetInteger(0, n, OBJPROP_BGCOLOR, c);
      ObjectSetInteger(0, n, OBJPROP_COLOR, c);
   }
}

void UiDivider(const string n, const int y)
{
   UiRect(n, 10, y, g_pw - 20, 1, C_LINE, C_LINE);
}

void UiRow(const string key, const int y, const string label)
{
   UiLabel("MMX_L_" + key, 14, y, label, C_DIM, 9);
   UiLabel("MMX_V_" + key, 88, y, "-", C_TXT, 9);
}

void UiBarRow(const string key, const int y, const string label)
{
   UiRow(key, y, label);
   UiRect("MMX_T_" + key, 226, y + 5, g_pw - 240, 6, C_PANEL, C_LINE);
   UiRect("MMX_F_" + key, 226, y + 5, 1, 6, C_CYAN, C_CYAN);
}

void PanelBuild()
{
   ArrayResize(g_ui_all, 0);
   ArrayResize(g_ui_det, 0);
   int H = 512;

   UiRect("MMX_BG", 0, 0, g_pw, H, C_BG, C_CYAN, false);
   UiRect("MMX_ACC", 0, 0, g_pw, 3, C_CYAN, C_CYAN, false);
   UiLabel("MMX_TITLE", 14, 10, "◢ MICRO MOMENTUM", C_CYAN, 13, "Segoe UI Semibold", ANCHOR_LEFT_UPPER, false);
   UiLabel("MMX_VER", g_pw - 14, 14, "v" + EA_VERSION, C_DIM, 9, "Consolas", ANCHOR_RIGHT_UPPER, false);
   UiLabel("MMX_SUB", 14, 36, _Symbol + " · " + EnumToString((ENUM_TIMEFRAMES)_Period) + " · #" + IntegerToString((long)InpMagicNumber), C_DIM, 9, "Consolas", ANCHOR_LEFT_UPPER, false);
   UiLabel("MMX_STATUS", g_pw - 14, 36, "● INICIANDO", C_AMBER, 9, "Consolas", ANCHOR_RIGHT_UPPER, false);

   UiDivider("MMX_D1", 56);
   UiLabel("MMX_S1", 14, 62, "▍MOTOR", C_CYAN, 8);
   UiRow("ST", 80, "ESTADO");
   UiLabel("MMX_V_WHY", g_pw - 14, 82, "", C_DIM, 8, "Consolas", ANCHOR_RIGHT_UPPER);
   UiBarRow("SP", 100, "SPREAD");
   UiBarRow("UP", 120, "▲ ALTA");
   UiBarRow("DN", 140, "▼ QUEDA");
   UiRow("TK", 160, "TICKS");
   UiDivider("MMX_D2", 182);

   UiLabel("MMX_S2", 14, 188, "▍POSIÇÃO", C_CYAN, 8);
   UiLabel("MMX_P1", 14, 206, "-", C_TXT, 9);
   UiLabel("MMX_P2", 14, 226, "-", C_TXT, 9);
   UiLabel("MMX_P3", 14, 246, "-", C_DIM, 8);
   UiDivider("MMX_D3", 268);

   UiLabel("MMX_S3", 14, 274, "▍SESSÃO & RISCO  ·  LUCRO DO DIA LÍQUIDO (FECHADO)", C_CYAN, 8);
   UiLabel("MMX_PL", 14, 292, "$ 0.00", C_TXT, 16, "Segoe UI Semibold");
   UiLabel("MMX_LIM", g_pw - 14, 298, "", C_DIM, 8, "Consolas", ANCHOR_RIGHT_UPPER);
   UiRect("MMX_RT", 14, 324, g_pw - 28, 8, C_PANEL, C_LINE);
   UiRect("MMX_RF", g_pw / 2, 324, 1, 8, C_GREEN, C_GREEN);
   UiRect("MMX_RC", g_pw / 2 - 1, 321, 2, 14, C_DIM, C_DIM);
   UiLabel("MMX_R1", 14, 340, "-", C_TXT, 9);
   UiLabel("MMX_R2", 14, 360, "-", C_DIM, 8);
   UiDivider("MMX_D4", 382);

   UiLabel("MMX_S4", 14, 388, "▍TELEMETRIA", C_CYAN, 8);
   UiLabel("MMX_E1", 14, 406, "-", C_TXT, 9);
   UiLabel("MMX_E2", 14, 426, "-", C_DIM, 8);
   UiLabel("MMX_E3", 14, 444, "-", C_DIM, 8);
   UiDivider("MMX_D5", 466);

   UiButton("MMX_BTN_PAUSE", 14, 476, 110, 26, "▮▮ PAUSAR", C_AMBER, C_AMBER);
   UiButton("MMX_BTN_CLOSE", 132, 476, 130, 26, "✕ FECHAR TUDO", C_RED, C_RED);
   UiButton("MMX_BTN_MIN", 270, 476, 92, 26, "▾ MINIMIZAR", C_CYAN, C_CYAN);
}

void PanelLayout()
{
   // minimizado: apenas cabecalho + botoes
   for(int i = 0; i < ArraySize(g_ui_det); i++)
      ObjectSetInteger(0, g_ui_det[i], OBJPROP_TIMEFRAMES, g_minimized ? OBJ_NO_PERIODS : OBJ_ALL_PERIODS);

   int by = g_minimized ? 60 : 476;
   ObjectSetInteger(0, "MMX_BTN_PAUSE", OBJPROP_YDISTANCE, InpPanelY + by);
   ObjectSetInteger(0, "MMX_BTN_CLOSE", OBJPROP_YDISTANCE, InpPanelY + by);
   ObjectSetInteger(0, "MMX_BTN_MIN", OBJPROP_YDISTANCE, InpPanelY + by);
   ObjectSetInteger(0, "MMX_BG", OBJPROP_YSIZE, g_minimized ? 96 : 512);
   UiText("MMX_BTN_MIN", g_minimized ? "▴ EXPANDIR" : "▾ MINIMIZAR");
}

void PanelDelete()
{
   for(int i = 0; i < ArraySize(g_ui_all); i++) ObjectDelete(0, g_ui_all[i]);
}

color StateColor(const ENUM_EA_STATE s)
{
   switch(s)
   {
      case ST_SCANNING:      return C_GREEN;
      case ST_IN_POSITION:   return C_CYAN;
      case ST_COOLDOWN:      return C_AMBER;
      case ST_BLOCK_CANDLE:  return C_AMBER;
      case ST_BLOCK_SPREAD:  return C_AMBER;
      case ST_PAUSED:        return C_MAG;
      case ST_INIT:          return C_DIM;
   }
   return C_RED;
}

string Clip(const string s, const int n)
{
   if(StringLen(s) <= n) return s;
   return StringSubstr(s, 0, n - 1) + "…";
}

void PanelUpdate()
{
   if(!InpShowPanel) return;

   //--- status pill
   string pill; color pc;
   if(g_paused)                                   { pill = "■ PAUSADO";    pc = C_MAG; }
   else if(g_state == ST_BLOCK_TRADING)           { pill = "✖ SEM PERMISSÃO"; pc = C_RED; }
   else if(g_state >= ST_BLOCK_GOAL && g_state <= ST_BLOCK_SESSION) { pill = "✖ BLOQUEADO"; pc = C_RED; }
   else if(g_own_count > 0)                       { pill = "◆ EM POSIÇÃO"; pc = C_CYAN; }
   else                                           { pill = "● OPERANDO";   pc = C_GREEN; }
   UiText("MMX_STATUS", pill, pc);
   UiText("MMX_BTN_PAUSE", g_paused ? "▶ RETOMAR" : "▮▮ PAUSAR", g_paused ? C_GREEN : C_AMBER);

   if(!g_minimized)
   {
      //--- motor
      UiText("MMX_V_ST", StateName(g_state), StateColor(g_state));
      UiText("MMX_V_WHY", Clip(g_reason, 30), C_DIM);

      double sp_frac = (InpMaxSpreadPoints > 0) ? g_spread / InpMaxSpreadPoints : 0;
      UiText("MMX_V_SP", D(g_spread, 0) + " / " + I(InpMaxSpreadPoints), sp_frac > 1.0 ? C_RED : C_TXT);
      UiBar("MMX_F_SP", sp_frac, sp_frac > 1.0 ? C_RED : (sp_frac > 0.7 ? C_AMBER : C_GREEN), g_pw - 240);

      double thr = MathMax(1, InpMinPointsDisplacement);
      bool sb = (g_sig.dir > 0), ss = (g_sig.dir < 0);
      UiText("MMX_V_UP", D(g_sig.up, 0) + " / " + D(thr, 0), sb ? C_GREEN : C_TXT);
      UiBar("MMX_F_UP", g_sig.up / thr, sb ? C_GREEN : C_CYAN, g_pw - 240);
      UiText("MMX_V_DN", D(g_sig.dn, 0) + " / " + D(thr, 0), ss ? C_RED : C_TXT);
      UiBar("MMX_F_DN", g_sig.dn / thr, ss ? C_RED : C_MAG, g_pw - 240);
      string tr = (g_trend_dir > 0) ? "▲" : (g_trend_dir < 0 ? "▼" : "—");
      UiText("MMX_V_TK", I(g_sig.n) + " tk · " + D(g_tick_rate, 0) + " t/s · TR " + tr + " " + D(g_trend_er, 2) + " · " + Clip(g_sig.note, 14), C_TXT);

      //--- posicao
      double vol = NormVol(LadderLots());
      if(g_own_count == 0)
      {
         UiText("MMX_P1", "SEM POSIÇÃO ABERTA", C_DIM);
         UiText("MMX_P2", "Aguardando impulso de " + I(InpMinPointsDisplacement) + " pts · ESCADA " + I(g_lad_idx + 1) + "/" + I(g_lad_n) + " = " + D(LadderLots(), 2) + " lot", C_DIM);
      }
      else
      {
         int k = 0;
         for(int i = 1; i < ArraySize(g_pos); i++) if(MathAbs(g_pos[i].net) > MathAbs(g_pos[k].net)) k = i;
         bool buy = (g_pos[k].type == POSITION_TYPE_BUY);
         string extra = (g_own_count > 1) ? "  (+" + I(g_own_count - 1) + ")" : "";
         UiText("MMX_P1", (buy ? "▲ BUY " : "▼ SELL ") + D(g_pos[k].volume, 2) + " @ " + D(g_pos[k].open_price, _Digits) +
                (g_pos[k].ct ? "  [CT]" : "") + extra, buy ? C_GREEN : C_RED);
         double pk = (g_pos[k].peak_net == -DBL_MAX) ? 0 : g_pos[k].peak_net;
         double trn = (g_pos[k].trough_net == DBL_MAX) ? 0 : g_pos[k].trough_net;
         UiText("MMX_P2", "P/L " + Sg(g_pos[k].net) + " · " + D(g_pos[k].pts, 0) + " pts · MFE " + Sg(pk) + " · MAE " + Sg(trn),
                g_pos[k].net >= 0 ? C_GREEN : C_RED);
      }
      UiText("MMX_P3", "TP " + ExitDesc(InpTPMode, InpTPPoints, InpTPMoney, vol) + "  ·  SL " +
             ExitDesc(InpSLMode, InpSLPoints, InpSLMoney, vol) + (InpProfitStyle == PS_TRAILING ? "  ·  TRAIL " + I(InpTrailActPts) + "/" + I(InpTrailDistPts) : "  ·  RECOIL " + (InpRecoilEnable ? I(InpRecoilPoints) : "OFF")) +
             "  ·  ESC " + (InpEscapeSec > 0 ? I(InpEscapeSec) + "s" : "OFF") + (InpEodEnable ? (InEodWindow() ? "  ·  ENCERRAMENTO ATIVO" : "  ·  EOD " + InpEodStart) : "") +
             (CrashActive() ? "  ·  FREIO DE CRASH" : "") + (g_hedge_on ? "  ·  HEDGE ATIVO" : "") + (InpEmEnable ? "  ·  MASTER3 " + I(g_em_cnt) + "/1 @" + D(InpEmTriggerPts, 0) : "") +
             (g_mp_tk != 0 ? "  ·  MASTER PEND " + I(g_mp_slot) + " @" + D(g_mp_px, _Digits) : "") + (InpRecEnable ? "  ·  REC " + I(g_rec_lvl) + "/" + I(InpRecMaxLevels) + " (" + D(InpRecDistPts, 0) + "pts, alvo cesto " + D(InpRecTPPoints, 0) + ")" + (InpMasterEnable ? "  ·  MASTER " + I(g_master_cnt) + "/" + I(MathMin(2, InpMasterMaxTries)) + (g_m_stretch ? " forca" + (g_m_fade > 0 ? "/fade " + I(g_m_fade) : "") : "") : "") : ""), C_DIM);

      //--- sessao: lucro do dia LIQUIDO e FECHADO (fixo). A meta/stop continuam usando g_daily_pl (com flutuante)
      double dpl = g_daily_real;
      UiText("MMX_PL", "$ " + Sg(dpl), dpl >= 0 ? C_GREEN : C_RED);
      string lim = "META " + (InpDailyGoalEnable ? "+" + D(InpDailyGoalMoney, 2) : "OFF") + "  STOP " +
                   (InpDailyStopEnable ? "-" + D(MathAbs(InpDailyStopMoney), 2) : "OFF");
      UiText("MMX_LIM", lim, C_DIM);

      double goal = (InpDailyGoalEnable && InpDailyGoalMoney > 0) ? InpDailyGoalMoney : 10.0;
      double stp  = (InpDailyStopEnable && MathAbs(InpDailyStopMoney) > 0) ? MathAbs(InpDailyStopMoney) : 10.0;
      int half = (g_pw - 28) / 2;
      int cx = InpPanelX + 14 + half;
      if(dpl >= 0)
      {
         int w = (int)MathMax(1, MathMin(1.0, dpl / goal) * half);
         ObjectSetInteger(0, "MMX_RF", OBJPROP_XDISTANCE, cx);
         ObjectSetInteger(0, "MMX_RF", OBJPROP_XSIZE, w);
         ObjectSetInteger(0, "MMX_RF", OBJPROP_BGCOLOR, C_GREEN);
         ObjectSetInteger(0, "MMX_RF", OBJPROP_COLOR, C_GREEN);
      }
      else
      {
         int w = (int)MathMax(1, MathMin(1.0, -dpl / stp) * half);
         ObjectSetInteger(0, "MMX_RF", OBJPROP_XDISTANCE, cx - w);
         ObjectSetInteger(0, "MMX_RF", OBJPROP_XSIZE, w);
         ObjectSetInteger(0, "MMX_RF", OBJPROP_BGCOLOR, C_RED);
         ObjectSetInteger(0, "MMX_RF", OBJPROP_COLOR, C_RED);
      }

      double pf = (g_d_gl > 0) ? g_d_gp / g_d_gl : (g_d_gp > 0 ? 99.0 : 0.0);
      double hit = (g_d_n > 0) ? 100.0 * g_d_w / g_d_n : 0.0;
      UiText("MMX_R1", "TRADES " + I(g_d_n) + " · W " + I(g_d_w) + " · L " + I(g_d_l) + " · HIT " + D(hit, 0) + "% · PF " + D(pf, 2), C_TXT);
      UiText("MMX_R2", "SEQ.PERDAS " + I(g_consec_losses) + (InpMaxConsecLosses > 0 ? "/" + I(InpMaxConsecLosses) : "") +
             " · VELA " + I(g_trades_candle) + "/" + I(InpMaxTradesPerCandle) + " · ABERTAS " + I(g_own_count) + "/" + I(InpMaxOpenPositions) +
             " · PING " + D(TerminalInfoInteger(TERMINAL_PING_LAST) / 1000.0, 0) + "ms", C_DIM);

      //--- telemetria
      if(InpEnableTelemetry)
         UiText("MMX_E1", "● REC  " + I(TelRows()) + " linhas · " + D(TelBytes() / 1048576.0, 2) + " MB · 11 arquivos", C_GREEN);
      else
         UiText("MMX_E1", "○ TELEMETRIA DESLIGADA", C_AMBER);
      UiText("MMX_E2", "› " + Clip(g_last_event + " · " + g_last_event_msg, 52), C_DIM);
      string path = InpEnableTelemetry ? g_dir : "-";
      if(StringLen(path) > 50) path = "…" + StringSubstr(path, StringLen(path) - 49);
      UiText("MMX_E3", path, C_DIM);
   }
   ChartRedraw();
}

//+------------------------------------------------------------------+
//| Manutencao periodica                                             |
//+------------------------------------------------------------------+
void Housekeeping()
{
   ulong now = GetTickCount64();

   if(now - g_t_rate >= 1000)
   {
      double dt = (double)(now - g_t_rate) / 1000.0;
      g_tick_rate = (double)(g_tick_count - g_tc_prev) / dt;
      g_tc_prev = g_tick_count;
      g_t_rate = now;
   }
   if(now - g_t_trend >= 250) { g_t_trend = now; TrendUpdate(); }
   if(now - g_t_panel >= 200) { g_t_panel = now; PanelUpdate(); }
   if(now - g_t_flush >= (ulong)MathMax(50, InpFlushMs)) { g_t_flush = now; if(InpEnableTelemetry) TelFlush(); }
   if(now - g_t_acct >= 1000)
   {
      g_t_acct = now;
      WatchEnv();
      RotateDayIfNeeded();
      LogAccount();
   }
}

//+------------------------------------------------------------------+
//| Init / Deinit                                                    |
//+------------------------------------------------------------------+
bool ValidateInputs()
{
   string err = "";
   if(InpLotSize <= 0 || InpLadderUnitLot <= 0) err = "Volume invalido";
   if(BaseLot() < SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN) - 1e-9) err = "Lote inicial abaixo do minimo do simbolo";
   if(InpLadderLevels < 1 || InpLadderMaxLot < BaseLot()) err = "Escada: niveis >= 1 e teto de lote >= lote inicial";
   if(InpMasterEnable && !InpMPEnable && (!(InpMasterByTrend || InpMasterByPoints || InpMasterByTime) || (InpMasterByPoints && InpMasterPointsFar <= 0) || (InpMasterByTime && InpMasterWaitMin < 1)))
                                       err = "Master: ligue ao menos um gatilho; pontos > 0 e minutos >= 1";
   if(InpMPEnable && (InpMP1Pts <= 0 || (InpMasterMaxTries >= 2 && InpMP2Pts <= 0) || InpMPStepPts <= 0 || InpMPNearPts < 0 || InpMPMaxExtraPts < 0 || InpMPMaxWaitMin < 0 || InpMPCoolMin < 0 || InpMPArmPts <= 0 || InpMPArmPts < InpMPNearPts || InpMPSpeedPts < 0 || InpMPSpeedMs < 100 || InpMPSpeedCoolSec < 0 || InpMPRecalcSec < 0))
                                       err = "Master pendente: pontos > 0, passo > 0, demais >= 0";
   if(InpMasterEnable && (InpMasterMaxTries < 0 || InpMasterMaxTries > 2 || InpMasterStretchATR <= 0 || InpMasterFadeBars < 1 || InpMasterFadeRangeATR <= 0 ||
                          InpMasterRetraceATR <= 0 || InpMasterReachPts <= InpRecTPPoints || InpMasterMaxLotMult <= 0 || InpMasterMaxTotalLots < InpRecMaxTotalLots))
                                       err = "Master: tentativas 0..2, ATRs>0, barras>=1, alcance > alvo do cesto e teto de lotes >= teto do recovery";
   if(InpBasketSLEnable && ((InpBasketSLMode != EXIT_MONEY && InpBasketSLMode != EXIT_POINTS) || (InpBasketSLMode == EXIT_MONEY && InpBasketSLMoney <= 0) || (InpBasketSLMode == EXIT_POINTS && InpBasketSLPoints <= 0)))
                                       err = "SL do cesto: escolha modo dinheiro ou pontos com valor > 0";
   if(InpRecEnable && (InpRecMaxLevels < 0 || InpRecDistPts <= 0 || InpRecDistMult < 1.0 || InpRecLotMult < 1.0 || InpRecTPPoints <= 0 || InpRecMaxTotalLots < BaseLot()))
                                       err = "Recovery: niveis>=0, distancia>0, multiplicadores>=1, alvo>0 e teto de lotes >= lote inicial";
   if(InpCrashEnable && (InpCrashLookbackBars < 30 || InpCrashRangeMult <= 1.0 || InpCrashMinRangePts <= 0 || InpCrashWindowMin < 1 || InpCrashWindowMin > 480 || InpCrashMovePts <= 0 || InpCrashHoldMin < 1))
                                       err = "Freio de crash: lookback >= 30, multiplicador > 1, janela 1..480 min, pontos > 0, espera >= 1 min";
   if(InpHedgeEnable && (InpHedgeLossPct <= 0 || InpHedgeRatio <= 0 || InpHedgeRatio > 2.0 || InpHedgeReleaseRetracePts <= 0 || InpHedgeBackPts <= 0 || InpHedgeMaxPerBasket < 1))
                                       err = "Hedge: perda % > 0, razao 0..2, desfazer/voltar > 0 pts e maximo >= 1";
   if(InpHedgeEnable && AccountInfoInteger(ACCOUNT_MARGIN_MODE) != ACCOUNT_MARGIN_MODE_RETAIL_HEDGING)
                                       err = "Hedge de protecao exige conta HEDGING (esta conta e netting)";
   if(InpEmEnable && (!InpRecEnable || InpEmTriggerPts <= 0 || InpEmReachPts <= InpRecTPPoints || InpEmMaxLotMult <= 0 || InpEmMaxLot <= 0 || InpEmMaxTotalLots < InpRecMaxTotalLots || InpEmMinMarginLevel < 0))
                                       err = "Master 3: exige recovery ligado; pontos > 0; alcance > alvo do cesto; multiplicador/teto > 0; teto total >= teto do recovery";
   if(InpHedgeEnable && !InpCrashEnable) err = "Hedge de protecao depende do freio de crash ligado";
   bool eod_ok = (ParseHM(InpEodStart, g_eod_s) && ParseHM(InpEodEnd, g_eod_e) && g_eod_s != g_eod_e);
   if(InpEodEnable && ((!InpEodAuto && !eod_ok) || InpEodRetracePts <= 0 || InpEodMinBefore < 1 || InpEodFriMinBefore < 1 || InpEodRecDistMult <= 0 || InpEodMasterMaxLotMult <= 0))
                                       err = "Encerramento: use HH:MM (hora do servidor), inicio diferente do fim e retorno > 0 pts";
   if(InpProfitStyle == PS_TRAILING && (InpTrailDistPts <= 0 || InpTrailActPts <= InpTrailDistPts))
                                       err = "Trailing: distancia > 0 e ativacao maior que a distancia";
   if(InpMinPointsDisplacement <= 0)   err = "Impulso minimo deve ser > 0";
   if(InpMaxMilliseconds <= 0)         err = "Janela deve ser > 0 ms";
   if(InpMaxOpenPositions < 1)         err = "Max. posicoes deve ser >= 1";
   if(InpMaxPullbackPct < 0)           err = "Pullback nao pode ser negativo";
   if(InpCTImpulseMult < 1.0)          err = "Multiplicador contra-tendencia deve ser >= 1";
   if(InpMaxImpulsePts < 0 || (InpMaxImpulsePts > 0 && InpMaxImpulsePts < InpMinPointsDisplacement))
                                       err = "Teto de impulso deve ser 0 (off) ou >= impulso minimo";
   if(InpStackGateMoney < 0 || InpStackMinGapMs < 0) err = "Porteira de empilhamento nao pode ser negativa";
   if(InpPullbackPct <= 0 || InpPullbackPct >= 100 || InpPullbackInvalidPct <= InpPullbackPct || InpPullbackInvalidPct > 100)
                                       err = "Pullback: 0 < pct < invalido <= 100";
   if(InpPullbackWaitMs <= 0)          err = "Pullback: espera deve ser > 0 ms";
   if(InpSlipHighPts < 0 || InpSlipEscapeSec < 0) err = "Anti-slippage nao pode ser negativo";
   if(!ParseWindows())                 err = "InpBlockWindows invalido (use HH:MM-HH:MM;HH:MM-HH:MM)";
   if(InpAllowWindowsEnable && !ParseAllowWindows()) err = "InpAllowWindows vazio ou invalido (use HH:MM-HH:MM;HH:MM-HH:MM)";
   if(err != "") { Print("[MMX] INPUT INVALIDO: ", err); return false; }
   return true;
}

void LogInit()
{
   LogParam("ea", "MicroMomentum v" + EA_VERSION);
   LogParam("terminal_build", I(TerminalInfoInteger(TERMINAL_BUILD)));
   LogParam("account_login", I(AccountInfoInteger(ACCOUNT_LOGIN)));
   LogParam("account_server", AccountInfoString(ACCOUNT_SERVER));
   LogParam("account_currency", AccountInfoString(ACCOUNT_CURRENCY));
   LogParam("account_leverage", I(AccountInfoInteger(ACCOUNT_LEVERAGE)));
   LogParam("account_margin_mode", I(AccountInfoInteger(ACCOUNT_MARGIN_MODE)) + " (0=netting,2=hedging)");
   LogParam("symbol", _Symbol);
   LogParam("period", EnumToString((ENUM_TIMEFRAMES)_Period));
   LogParam("digits", I(_Digits));
   LogParam("point", DoubleToString(_Point, 8));
   LogParam("contract_size", D(SymbolInfoDouble(_Symbol, SYMBOL_TRADE_CONTRACT_SIZE), 2));
   LogParam("tick_size", DoubleToString(SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE), 8));
   LogParam("tick_value", DoubleToString(TickValue(), 8));
   LogParam("volume_min", D(SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN), 4));
   LogParam("volume_max", D(SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX), 2));
   LogParam("volume_step", D(SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP), 4));
   LogParam("stops_level_pts", I(SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL)));
   LogParam("freeze_level_pts", I(SymbolInfoInteger(_Symbol, SYMBOL_TRADE_FREEZE_LEVEL)));
   LogParam("filling_mode_flags", I(SymbolInfoInteger(_Symbol, SYMBOL_FILLING_MODE)));
   LogParam("trade_mode", I(SymbolInfoInteger(_Symbol, SYMBOL_TRADE_MODE)));
   LogParam("spread_now_pts", I(SymbolInfoInteger(_Symbol, SYMBOL_SPREAD)));

   double vol = NormVol(LadderLots());
   LogParam("lot_effective", D(vol, 2));
   string lseq = ""; for(int li = 0; li < g_lad_n; li++) lseq += (li ? "," : "") + D(g_lad[li] * InpLadderUnitLot, 2);
   LogParam("ladder_sequence_lots", lseq);
   LogParam("ladder_start_idx", I(g_lad_idx));
   LogParam("master_enable", (string)InpMasterEnable);
   LogParam("master_tries", I(MathMin(2, InpMasterMaxTries)));
   LogParam("master_by_trend", (string)InpMasterByTrend);
   LogParam("master_by_points", (string)InpMasterByPoints);
   LogParam("master_points_far", D(InpMasterPointsFar, 0));
   LogParam("master_by_time", (string)InpMasterByTime);
   LogParam("master_wait_min", I(InpMasterWaitMin));
   LogParam("master_tf", EnumToString(InpMasterTF));
   LogParam("master_stretch_atr", D(InpMasterStretchATR, 2));
   LogParam("master_fade_bars", I(InpMasterFadeBars));
   LogParam("master_fade_range_atr", D(InpMasterFadeRangeATR, 2));
   LogParam("master_retrace_atr", D(InpMasterRetraceATR, 2));
   LogParam("master_reach_pts", D(InpMasterReachPts, 0));
   LogParam("master_max_lot_mult", D(InpMasterMaxLotMult, 2));
   LogParam("master_max_total_lots", D(InpMasterMaxTotalLots, 2));
   LogParam("mp_enable", (string)InpMPEnable);
   LogParam("mp1_pts", D(InpMP1Pts, 0));
   LogParam("mp2_pts", D(InpMP2Pts, 0));
   LogParam("mp_adaptive", (string)InpMPAdaptive);
   LogParam("mp_near_pts", D(InpMPNearPts, 0));
   LogParam("mp_step_pts", D(InpMPStepPts, 0));
   LogParam("mp_max_extra_pts", D(InpMPMaxExtraPts, 0));
   LogParam("mp_max_wait_min", I(InpMPMaxWaitMin));
   LogParam("mp_cool_min", I(InpMPCoolMin));
   LogParam("mp_cancel_on_crash", (string)InpMPCancelOnCrash);
   LogParam("mp_arm_pts", D(InpMPArmPts, 0));
   LogParam("mp_speed_pts", D(InpMPSpeedPts, 0));
   LogParam("mp_speed_ms", I(InpMPSpeedMs));
   LogParam("mp_speed_cool_sec", I(InpMPSpeedCoolSec));
   LogParam("mp_recalc_sec", I(InpMPRecalcSec));
   LogParam("basket_sl_enable", (string)InpBasketSLEnable);
   LogParam("basket_sl_mode", EnumToString(InpBasketSLMode));
   LogParam("basket_sl_money", D(InpBasketSLMoney, 2));
   LogParam("basket_sl_points", D(InpBasketSLPoints, 0));
   LogParam("rec_enable", (string)InpRecEnable);
   LogParam("rec_levels", I(InpRecMaxLevels));
   LogParam("rec_dist_pts", D(InpRecDistPts, 1));
   LogParam("rec_dist_mult", D(InpRecDistMult, 2));
   LogParam("rec_lot_mult", D(InpRecLotMult, 2));
   LogParam("rec_tp_pts", D(InpRecTPPoints, 1));
   LogParam("rec_max_total_lots", D(InpRecMaxTotalLots, 2));
   LogParam("tp_effective", ExitDesc(InpTPMode, InpTPPoints, InpTPMoney, vol));
   LogParam("sl_effective", ExitDesc(InpSLMode, InpSLPoints, InpSLMoney, vol));

   LogParam("InpDirMode", EnumToString(InpDirMode));
   LogParam("InpMinPointsDisplacement", I(InpMinPointsDisplacement));
   LogParam("InpMaxMilliseconds", I(InpMaxMilliseconds));
   LogParam("InpMinTicksInWindow", I(InpMinTicksInWindow));
   LogParam("InpMaxPullbackPct", D(InpMaxPullbackPct, 1));
   LogParam("InpMinDispToSpread", D(InpMinDispToSpread, 2));
   LogParam("InpCooldownMs", I(InpCooldownMs));
   LogParam("InpMaxTradesPerCandle", I(InpMaxTradesPerCandle));
   LogParam("InpMaxOpenPositions", I(InpMaxOpenPositions));
   LogParam("InpAllowHedge", (string)InpAllowHedge);
   LogParam("InpCrashEnable", (string)InpCrashEnable);
   LogParam("InpCrashLookbackBars", I(InpCrashLookbackBars));
   LogParam("InpCrashRangeMult", D(InpCrashRangeMult, 1));
   LogParam("InpCrashMinRangePts", D(InpCrashMinRangePts, 0));
   LogParam("InpCrashWindowMin", I(InpCrashWindowMin));
   LogParam("InpCrashMovePts", D(InpCrashMovePts, 0));
   LogParam("InpCrashHoldMin", I(InpCrashHoldMin));
   LogParam("InpHedgeEnable", (string)InpHedgeEnable);
   LogParam("InpHedgeLossPct", D(InpHedgeLossPct, 1));
   LogParam("InpHedgeRatio", D(InpHedgeRatio, 2));
   LogParam("InpHedgeReleaseRetracePts", I(InpHedgeReleaseRetracePts));
   LogParam("InpHedgeBackPts", I(InpHedgeBackPts));
   LogParam("InpHedgeMaxPerBasket", I(InpHedgeMaxPerBasket));
   LogParam("InpEmEnable", (string)InpEmEnable);
   LogParam("InpEmTriggerPts", D(InpEmTriggerPts, 0));
   LogParam("InpEmReachPts", D(InpEmReachPts, 0));
   LogParam("InpEmMaxLotMult", D(InpEmMaxLotMult, 2));
   LogParam("InpEmMaxLot", D(InpEmMaxLot, 2));
   LogParam("InpEmMaxTotalLots", D(InpEmMaxTotalLots, 2));
   LogParam("InpEmMinMarginLevel", D(InpEmMinMarginLevel, 0));
   LogParam("InpEmIgnoreBrake", (string)InpEmIgnoreBrake);
   LogParam("account_margin_mode_hedging", (string)(AccountInfoInteger(ACCOUNT_MARGIN_MODE) == ACCOUNT_MARGIN_MODE_RETAIL_HEDGING));
   LogParam("InpEodEnable", (string)InpEodEnable);
   LogParam("InpEodAuto", (string)InpEodAuto);
   LogParam("InpEodMinBefore", I(InpEodMinBefore));
   LogParam("InpEodFriMinBefore", I(InpEodFriMinBefore));
   LogParam("InpEodForce", (string)InpEodForce);
   LogParam("InpEodRecDistMult", D(InpEodRecDistMult, 2));
   LogParam("InpEodMasterMaxLotMult", D(InpEodMasterMaxLotMult, 2));
   LogParam("InpEodMasterMaxTotalLots", D(InpEodMasterMaxTotalLots, 2));
   LogParam("InpEodCloseProfitMoney", D(InpEodCloseProfitMoney, 2));
   LogParam("InpEodStart", InpEodStart);
   LogParam("InpEodEnd", InpEodEnd);
   LogParam("InpEodMaster", (string)InpEodMaster);
   LogParam("InpEodRetracePts", D(InpEodRetracePts, 0));
   LogParam("InpProfitStyle", EnumToString(InpProfitStyle));
   LogParam("InpTrailActPts", I(InpTrailActPts));
   LogParam("InpTrailDistPts", I(InpTrailDistPts));
   LogParam("InpTPMode", EnumToString(InpTPMode));
   LogParam("InpTPMoney", D(InpTPMoney, 2));
   LogParam("InpTPPoints", I(InpTPPoints));
   LogParam("InpSLMode", EnumToString(InpSLMode));
   LogParam("InpSLMoney", D(InpSLMoney, 2));
   LogParam("InpSLPoints", I(InpSLPoints));
   LogParam("InpServerSideStops", (string)InpServerSideStops);
   LogParam("InpRecoilEnable", (string)InpRecoilEnable);
   LogParam("InpRecoilPoints", I(InpRecoilPoints));
   LogParam("InpRecoilMinProfit", D(InpRecoilMinProfit, 2));
   LogParam("InpMaxHoldSec", I(InpMaxHoldSec));
   LogParam("InpTimeStopEnable", (string)InpTimeStopEnable);
   LogParam("InpTimeStopMin", I(InpTimeStopMin));
   LogParam("InpTimeStopWindowSec", I(InpTimeStopWindowSec));
   LogParam("InpEscapeSec", I(InpEscapeSec));
   LogParam("InpCTEscapeSec", I(InpCTEscapeSec));
   LogParam("InpEscapeArmMoney", D(InpEscapeArmMoney, 2));
   LogParam("InpEscapeMinMoney", D(InpEscapeMinMoney, 2));
   LogParam("InpTrendEnable", (string)InpTrendEnable);
   LogParam("InpTrendBars", I(InpTrendBars));
   LogParam("InpTrendMinER", D(InpTrendMinER, 2));
   LogParam("InpCTImpulseMult", D(InpCTImpulseMult, 2));
   LogParam("InpMaxSpreadPoints", I(InpMaxSpreadPoints));
   LogParam("InpDailyGoalEnable", (string)InpDailyGoalEnable);
   LogParam("InpDailyGoalMoney", D(InpDailyGoalMoney, 2));
   LogParam("InpDailyStopEnable", (string)InpDailyStopEnable);
   LogParam("InpDailyStopMoney", D(InpDailyStopMoney, 2));
   LogParam("InpCloseOnDailyLimit", (string)InpCloseOnDailyLimit);
   LogParam("InpMaxConsecLosses", I(InpMaxConsecLosses));
   LogParam("InpPauseMinutes", I(InpPauseMinutes));
   LogParam("InpSessionEnable", (string)InpSessionEnable);
   LogParam("InpSessionHours", I(InpSessionStartHour) + "-" + I(InpSessionEndHour));
   LogParam("InpDeviationPoints", I(InpDeviationPoints));
   LogParam("InpRetries", I(InpRetries));
   LogParam("InpMaxImpulsePts", I(InpMaxImpulsePts));
   LogParam("InpBlockWindows", InpBlockWindows);
   LogParam("InpStackGateMoney", D(InpStackGateMoney, 2));
   LogParam("InpStackMinGapMs", I(InpStackMinGapMs));
   LogParam("InpPullbackEntry", (string)InpPullbackEntry);
   LogParam("InpPullbackPct", D(InpPullbackPct, 1));
   LogParam("InpPullbackInvalidPct", D(InpPullbackInvalidPct, 1));
   LogParam("InpPullbackWaitMs", I(InpPullbackWaitMs));
   LogParam("InpSlipHighPts", I(InpSlipHighPts));
   LogParam("InpSlipEscapeSec", I(InpSlipEscapeSec));
   LogParam("InpAllowWindowsEnable", (string)InpAllowWindowsEnable);
   LogParam("InpAllowTimeBase", EnumToString(InpAllowTimeBase));
   LogParam("InpAllowWindows", InpAllowWindows);
   LogParam("server_minus_gmt_sec", I((long)(TimeTradeServer() - TimeGMT())));
   LogParam("expiration_mode_flags", I(SymbolInfoInteger(_Symbol, SYMBOL_EXPIRATION_MODE)));
   LogParam("trade_exemode", I(SymbolInfoInteger(_Symbol, SYMBOL_TRADE_EXEMODE)));
   LogParam("InpMagicNumber", I((long)InpMagicNumber));
   LogParam("InpLogEveryTick", (string)InpLogEveryTick);
   LogParam("InpMaxFileMB", I(InpMaxFileMB));
   LogParam("telemetry_dir", g_dir);
}

int OnInit()
{
   if(!ValidateInputs()) return INIT_PARAMETERS_INCORRECT;

   LadderBuild();
   LadderLoad();
   g_point = _Point;
   if(g_point <= 0) return INIT_FAILED;
   SymbolSelect(_Symbol, true);

   m_trade.SetExpertMagicNumber(InpMagicNumber);
   m_trade.SetDeviationInPoints(InpDeviationPoints);
   m_trade.SetTypeFillingBySymbol(_Symbol);
   m_trade.SetMarginMode();
   m_trade.SetAsyncMode(false);
   m_trade.LogLevel(LOG_LEVEL_ERRORS);

   ArrayResize(g_pos, 0);
   g_head = -1; g_count = 0;
   g_sig.dir = 0; g_sig.up = 0; g_sig.dn = 0; g_sig.n = 0; g_sig.span = 0; g_sig.note = "init";
   ZeroMemory(g_tick);
   ZeroMemory(g_prev_tick);
   SymbolInfoTick(_Symbol, g_tick);
   g_spread = (g_tick.ask - g_tick.bid) / g_point;

   MqlDateTime l;
   TimeToStruct(TimeLocal(), l);
   g_session = StringFormat("S%02d%02d%02d", l.hour, l.min, l.sec);

   if(InpEnableTelemetry) TelOpen();

   ChartSetInteger(0, CHART_EVENT_OBJECT_CREATE, true);
   ChartSetInteger(0, CHART_EVENT_OBJECT_DELETE, true);
   if(InpApplyTheme) ThemeApply();

   LogEvent("INFO", "EA_STARTED", "MicroMomentum v" + EA_VERSION + " iniciado em " + _Symbol);
   LogInit();

   string pw;
   if(!TradingAllowed(pw)) LogEvent("WARN", "TRADING_NOT_ALLOWED", pw + " -> NENHUMA ORDEM SERA ENVIADA ate corrigir");

   g_t_panel = g_t_flush = g_t_acct = g_t_daily = g_t_rate = GetTickCount64();
   g_env_sig = "";
   WatchEnv();
   TrendUpdate();
   DailyRefresh(true);
   SyncPositions();

   if(InpShowPanel) { PanelBuild(); PanelLayout(); }
   PanelUpdate();

   EventSetMillisecondTimer(100);
   return INIT_SUCCEEDED;
}

void OnDeinit(const int reason)
{
   EventKillTimer();
   LogEvent("INFO", "EA_STOPPED", ReasonText(reason) + " | ticks=" + I((long)g_tick_count) + " | posicoes abertas=" + I(g_own_count));
   if(InpEnableTelemetry) TelClose();
   PanelDelete();
   if(InpApplyTheme && (reason == REASON_REMOVE || reason == REASON_PROGRAM || reason == REASON_CLOSE)) ThemeRestore();
   Comment("");
   ChartRedraw();
}

//+------------------------------------------------------------------+
//| OnTick                                                           |
//+------------------------------------------------------------------+
void OnTick()
{
   g_prev_tick = g_tick;
   if(!SymbolInfoTick(_Symbol, g_tick))
   {
      LogEvent("ERROR", "TICK_FAIL", "SymbolInfoTick falhou err=" + I(GetLastError()));
      return;
   }
   if(g_tick.bid <= 0 || g_tick.ask <= 0) return;

   g_tick_count++;
   g_spread = (g_tick.ask - g_tick.bid) / g_point;
   BufPush(g_tick);

   NewBarCheck();
   SyncPositions();
   DailyRefresh(false);
   CrashUpdate();
   ManageExits();
   RecoveryStep();
   EodTick();
   HedgeStep();

   Analyze(g_sig);

   ENUM_EA_STATE ns = ComputeState(g_reason);
   if(ns != g_state)
   {
      LogEvent("INFO", "STATE_CHANGE", StateName(g_state) + " -> " + StateName(ns) + " | " + g_reason);
      g_state = ns;
   }

   EntryFlow();

   LogTick(g_sig);
   Housekeeping();
}

void OnTimer()
{
   Housekeeping();
}

//+------------------------------------------------------------------+
//| Transacoes de trade                                              |
//+------------------------------------------------------------------+
void OnTradeTransaction(const MqlTradeTransaction &trans, const MqlTradeRequest &request, const MqlTradeResult &result)
{
   if(!InpEnableTelemetry) return;
   if(trans.symbol != "" && trans.symbol != _Symbol) return;

   bool mine = (trans.position > 0 && FindPos(trans.position) >= 0);
   if(trans.type == TRADE_TRANSACTION_REQUEST && request.magic == InpMagicNumber) mine = true;

   c_trans.Write(Pfx() + "," + (mine ? "1" : "0") + "," + EnumToString(trans.type) + "," + I((long)trans.order) + "," +
                 I((long)trans.deal) + "," + I((long)trans.position) + "," + trans.symbol + "," +
                 EnumToString(trans.order_type) + "," + EnumToString(trans.order_state) + "," + EnumToString(trans.deal_type) + "," +
                 D(trans.price, _Digits) + "," + D(trans.price_sl, _Digits) + "," + D(trans.price_tp, _Digits) + "," +
                 D(trans.volume, 2) + "," + I((long)result.retcode) + "," + Q(result.comment));
}

//+------------------------------------------------------------------+
//| Eventos do grafico e botoes                                      |
//+------------------------------------------------------------------+
void OnChartEvent(const int id, const long &lparam, const double &dparam, const string &sparam)
{
   if(InpEnableTelemetry)
   {
      string geo = ",,,,,,";
      if(id == CHARTEVENT_CHART_CHANGE)
      {
         geo = I(ChartGetInteger(0, CHART_WIDTH_IN_PIXELS)) + "," + I(ChartGetInteger(0, CHART_HEIGHT_IN_PIXELS)) + "," +
               I(ChartGetInteger(0, CHART_FIRST_VISIBLE_BAR)) + "," + I(ChartGetInteger(0, CHART_VISIBLE_BARS)) + "," +
               D(ChartGetDouble(0, CHART_PRICE_MIN), _Digits) + "," + D(ChartGetDouble(0, CHART_PRICE_MAX), _Digits) + "," +
               I(ChartGetInteger(0, CHART_SCALE));
      }
      c_chart.Write(Pfx() + "," + ChartEvName(id) + "," + I(lparam) + "," + D(dparam, 4) + "," + Q(sparam) + "," + geo);
   }

   if(id != CHARTEVENT_OBJECT_CLICK) return;

   if(sparam == "MMX_BTN_PAUSE")
   {
      g_paused = !g_paused;
      LogEvent("INFO", "PANEL_PAUSE", g_paused ? "EA pausado pelo painel" : "EA retomado pelo painel");
   }
   else if(sparam == "MMX_BTN_CLOSE")
   {
      g_close_all_req = true;
      LogEvent("WARN", "PANEL_CLOSE_ALL", "Fechar tudo solicitado pelo painel");
   }
   else if(sparam == "MMX_BTN_MIN")
   {
      g_minimized = !g_minimized;
      PanelLayout();
      LogEvent("INFO", "PANEL_MINIMIZE", g_minimized ? "Painel minimizado" : "Painel expandido");
   }
   else return;

   ObjectSetInteger(0, sparam, OBJPROP_STATE, false);
   PanelUpdate();
}
//+------------------------------------------------------------------+