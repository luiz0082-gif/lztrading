//+------------------------------------------------------------------+
//|              EA_PriceAction_B3.mq5 (V2.10 RC2 -> B3)            |
//|         Price Action Expert Advisor - MetaTrader 5 / MQL5         |
//|                                                                   |
//|  V2 - Reescrita do motor de sinal + camada de gestao em MONEY     |
//|                                                                   |
//|  O QUE MUDOU EM RELACAO A V1                                      |
//|  ------------------------------------------------------------     |
//|  1. A V1 exigia, ao mesmo tempo, TENDENCIA DE ALTA no TF maior    |
//|     e PRECO NA MINIMA DE 10 BARRAS do mesmo TF maior. Sao         |
//|     condicoes estatisticamente antagonicas: quando o preco esta   |
//|     no fundo da janela, o fechamento raramente esta acima da      |
//|     media. Resultado pratico: o EA quase nao operava.             |
//|     A V2 troca "extremo absoluto" por "pullback dentro da         |
//|     tendencia" - a zona de valor e a propria media do TF maior.   |
//|                                                                   |
//|  2. Todos os limiares deixaram de ser PONTOS ABSOLUTOS e passaram |
//|     a ser MULTIPLOS DE ATR. A versao B3 roda em WIN e WDO.        |
//|     Sem stop loss de corretora: a estrutura e a INVALIDACAO, nao  |
//|     uma ordem de stop (veja InpUsarStopLoss).                     |
//|                                                                   |
//|  3. O padrao de vela deixou de ser medido em pontos e passou a    |
//|     ser medido em RAZAO sobre o range da vela. Um pin bar e uma   |
//|     proporcao, nao um numero de pontos.                           |
//|                                                                   |
//|  4. Filtro de spread agora e RELATIVO A DISTANCIA DO STOP. Na V1  |
//|     era possivel operar com spread maior que o proprio stop.      |
//|                                                                   |
//|  5. Risco, alvo e trailing agora sao expressos em DINHEIRO. O     |
//|     stop continua estrutural (o mercado define ONDE), o dinheiro  |
//|     define QUANTO - e o lote e derivado dos dois.                 |
//|                                                                   |
//|  6. Travas diarias de GANHO e PERDA calculadas sobre resultado    |
//|     LIQUIDO (lucro + swap + comissao), nao sobre lucro bruto.     |
//|                                                                   |
//|  7. Painel operacional que reavalia o mercado por TEMPO, nao      |
//|     apenas no fechamento de vela.                                 |
//+------------------------------------------------------------------+
#property copyright "ZanonTrader Quant Engineer (B3)"
#property link      ""
#property version   "2.10"

#property description "Price Action V2.10 RC2 - correcao isolada da semantica de OrderCheck."
#include <LZ/LZB3Eod.mqh>
#include <LZ/LZB3Virtual.mqh>

//====================================================================
//                        1. PARAMETROS
//====================================================================

//---- ESTRATEGIA ----------------------------------------------------
input group "=== 1. ESTRATEGIA / REGIME ==="

input ENUM_TIMEFRAMES InpTFTendencia      = PERIOD_M15;
// Timeframe que define a TENDENCIA e a ZONA DE VALOR.
// O grafico onde o EA esta anexado e o timeframe de GATILHO.
// Regra pratica: use uma relacao de 3x a 5x. M5 gatilho -> M15/M30 tendencia.

input int      InpPeriodoMM               = 20;
// Periodo da media movel do TF de tendencia. Ela cumpre DOIS papeis:
// (a) define a direcao (preco acima = alta, abaixo = baixa);
// (b) define a ZONA DE VALOR onde o pullback e aceito.

input int      InpBarrasInclinacao        = 5;
// Quantas barras do TF maior sao usadas para medir a INCLINACAO da media.
// Preco acima da media nao basta - a media precisa estar SUBINDO.
// Isso elimina o caso classico de mercado lateral com o preco
// oscilando em cima da media sem tendencia nenhuma.

input double   InpInclinacaoMinATR        = 0.10;
// Inclinacao minima da media no periodo acima, expressa em ATR.
// 0.10 = a media precisa ter andado ao menos 10% de um ATR.
// Aumente para exigir tendencia mais forte (menos trades, mais limpos).
// Coloque 0 para desligar o filtro de inclinacao.

input double   InpZonaPullbackATR         = 0.60;
// Largura da ZONA DE VALOR ao redor da media, em ATR.
// A vela de sinal precisa ter TOCADO essa zona (minima entrou nela
// na compra / maxima entrou nela na venda) e ter FECHADO de volta
// do lado correto da media. Esse e o coracao do setup.
// Valor alto = aceita pullbacks rasos (mais trades, pior localizacao).
// Valor baixo = so aceita pullback profundo (menos trades, melhor preco).

//---- FILTRO DE REGIME ----------------------------------------------
input group "=== 2. FILTRO DE REGIME (anti-lateral) ==="

input int      InpPeriodoATR              = 14;
// Periodo do ATR no TF de gatilho. E a unidade de medida de TODO o EA.

input int      InpPeriodoER                = 20;
// Janela do Efficiency Ratio (Kaufman). ER = deslocamento liquido
// dividido pelo caminho total percorrido. Mede quanto do movimento
// foi DIRECIONAL e quanto foi vaivem.
// ER perto de 1.00 = tendencia limpa. ER perto de 0 = lateral/ruido.

input double   InpERMinimo                 = 0.28;
// ER minimo para permitir entrada. Abaixo disso o mercado esta
// lateral e o painel mostra "MERCADO LATERAL".
// Faixa util: 0.20 (permissivo) a 0.40 (seletivo).
// 0 desliga o filtro.

input double   InpATRMinimoRatio          = 0.60;
// ATR atual dividido pela media do ATR das ultimas 100 barras.
// Abaixo de 0.60 o mercado esta anormalmente parado (madrugada,
// pre-feriado) e o custo relativo de operar explode. 0 desliga.

input double   InpATRMaximoRatio          = 2.50;
// Teto oposto: acima disso houve um choque de volatilidade
// (noticia, gap, leilao). Stop estrutural fica largo demais e
// o slippage deixa de ser previsivel. 0 desliga.

//---- PADRAO DE VELA -------------------------------------------------
input group "=== 3. PADRAO DE VELA (proporcoes, nao pontos) ==="

input double   InpSombraMinRatio          = 0.50;
// Sombra de rejeicao dividida pelo range total da vela.
// 0.50 = a sombra precisa ocupar metade da vela.
// Esse e o parametro que define "e um pin bar de verdade".

input double   InpCorpoMaxRatio           = 0.35;
// Corpo dividido pelo range. Acima disso a vela tem conviccao
// direcional demais para ser considerada rejeicao.

input double   InpSombraOpostaMaxRatio    = 0.25;
// Sombra do lado contrario dividida pelo range. Limita velas
// indecisas (sombra dos dois lados) que nao sao rejeicao de nada.

input double   InpVelaMinATR              = 0.35;
// Range minimo da vela de sinal em ATR. Vela minuscula nao rejeita
// nada - e so ruido com formato bonito.

input double   InpVelaMaxATR              = 2.20;
// Range maximo da vela de sinal em ATR. Vela gigante gera stop
// estrutural largo, lote minusculo e alvo inatingivel.

//---- MEMORIA DE SETUP -----------------------------------------------
input group "=== 3B. SETUP SEQUENCIAL (V2.10) ==="

input int      InpJanelaSetupVelas        = 3;
// Depois de um pullback valido, o EA arma um candidato e observa
// SOMENTE as proximas N velas fechadas procurando o MESMO padrao de
// rejeicao da V2.02. A vela que tocou a zona NAO precisa ser o gatilho.
// Esta versao altera apenas a temporalidade do setup; ER, zona e pinbar
// mantem os mesmos limiares do baseline.

//---- GESTAO EM DINHEIRO ---------------------------------------------
//--------------------------------------------------------------------
// COMO O VOLUME DA OPERACAO E DECIDIDO.
//
// Existem tres filosofias e elas sao mutuamente exclusivas. Escolha
// UMA - o EA se comporta de forma completamente diferente em cada.
//
//  MODO 1 - RISCO_DEFINE_LOTE  (recomendado)
//     Voce define QUANTO quer perder (InpRiscoMoney).
//     O stop fica na ESTRUTURA (extremo da vela de sinal).
//     O LOTE e calculado para que aquele stop custe exatamente aquele
//     dinheiro. Consequencia: o lote MUDA a cada operacao - vela larga
//     gera lote menor, vela estreita gera lote maior. O risco fica
//     constante, que e o que interessa.
//
//  MODO 2 - LOTE_FIXO_STOP_ESTRUTURAL
//     Voce define o LOTE (InpLoteFixo). O stop continua na estrutura.
//     Consequencia: o RISCO EM DINHEIRO varia a cada operacao, porque
//     a distancia do stop varia. O EA calcula esse risco antes de
//     enviar e RECUSA a entrada se ultrapassar InpRiscoMoney ou o teto
//     de equity. E o modo de quem opera lote padronizado (ex.: 1
//     contrato de WIN) mas nao abre mao do teto de perda.
//
//  MODO 3 - LOTE_FIXO_STOP_POR_MONEY
//     Voce define o LOTE e o valor da perda (InpRiscoMoney).
//     A DISTANCIA do stop e derivada dos dois - o stop deixa de ser
//     estrutural e passa a ser puramente financeiro.
//     ATENCAO: neste modo o stop ignora onde esta o fundo/topo da
//     vela. Pode cair no meio do ruido. E o modo mais previsivel
//     financeiramente e o menos inteligente tecnicamente.
//--------------------------------------------------------------------
enum ENUM_MODO_LOTE
  {
   MODO_RISCO_DEFINE_LOTE = 0,   // 1: Risco fixo em dinheiro -> lote calculado
   MODO_LOTE_FIXO_STOP_EST = 1,  // 2: Lote fixo + stop estrutural
   MODO_LOTE_FIXO_STOP_MONEY = 2 // 3: Lote fixo + stop pelo valor em dinheiro
  };

input group "=== 4. VOLUME E GESTAO EM DINHEIRO ==="

input ENUM_MODO_LOTE InpModoLote          = MODO_LOTE_FIXO_STOP_EST;
// COMO O LOTE E DECIDIDO. Leia o bloco de comentarios acima - os tres
// modos produzem comportamentos muito diferentes.

input int      InpContratos               = 1;
// QUANTIDADE DE CONTRATOS por entrada (inteiro: 1, 2, 20...). Modos 2 e 3.
#define InpLoteFixo ((double)InpContratos)
input string   InpAllowedSymbols          = "WIN,WDO";
// Prefixos permitidos (virgula): WINZ26, WIN$N, WDOX26...
input bool     InpUsarStopLoss            = false;
// false (padrao): a ordem NAO leva stop loss. O stop estrutural continua calculado
// e e a INVALIDACAO da tese: define o risco previsto, recusa a entrada acima do teto
// (InpRiscoMoney) e filtra spread/custo, mas nao e enviado a corretora.
// true: envia o stop estrutural como SL real.
// LOTE QUE VOCE QUER OPERAR.
// Usado APENAS nos modos 2 e 3. Ignorado no modo 1.
// O valor e ajustado ao passo de volume do simbolo (SYMBOL_VOLUME_STEP)
// e truncado PARA BAIXO. Se voce digitar 0.15 num simbolo de passo
// 0.10, o EA opera 0.10 - nunca 0.20.

input double   InpRiscoMoney              = 100.0;
// PERDA MAXIMA por operacao, na moeda da conta.
// O stop continua sendo ESTRUTURAL (definido pela vela de sinal).
// O EA calcula o LOTE para que, se esse stop for atingido, a perda
// seja exatamente este valor. Se o lote necessario ficar abaixo do
// minimo do simbolo, o EA NAO OPERA - ele nunca aumenta o risco
// para caber no lote minimo.

input double   InpAlvoMoney               = 24.0;
// GANHO ALVO por operacao, na moeda da conta.
// 0 = sem take profit (posicao vive apenas do trailing e do time stop).
// A relacao Alvo/Risco e mostrada no painel. Abaixo de 1.0 voce
// precisa de assertividade muito alta para ter expectancia positiva.

input double   InpRiscoMaxPctEquity       = 0.0;
// Teto de seguranca: o risco em dinheiro nunca pode ultrapassar
// esta porcentagem do equity, mesmo que InpRiscoMoney seja maior.
// Protege contra digitar 500 numa conta de 1.000.

input int      InpContratosMax            = 5;
#define InpLoteMaximo ((double)InpContratosMax)
// TETO ABSOLUTO de volume. Vale nos TRES modos: mesmo que voce digite
// InpLoteFixo = 10.0, se este teto for 5.0 o EA opera 5.0.
// Este parametro nao define o lote operado - ele apenas limita.

//---- BREAKEVEN E TRAILING -------------------------------------------
input group "=== 5. BREAKEVEN E TRAILING (em dinheiro) ==="

input double   InpBreakevenMoney          = 10.0;
// Lucro aberto, em dinheiro, que dispara a ida do stop para o
// preco de entrada. 0 desliga o breakeven.
// Recomendacao: em torno de 40% a 60% do InpAlvoMoney.

input double   InpBreakevenTravaMoney     = 2.0;
// Quanto de lucro fica TRAVADO ao ir para breakeven, em dinheiro.
// Serve para cobrir spread e comissao - um breakeven exato no preco
// de entrada costuma virar prejuizo depois dos custos.

input bool     InpUsarTrailing            = true;

input double   InpTrailingStartMoney      = 18.0;
// Lucro aberto, em dinheiro, que ativa o trailing.

input double   InpTrailingDistMoney       = 9.0;
// Distancia que o stop mantem do preco atual, em dinheiro.
// Convertida em preco usando o lote REAL da posicao aberta.

input double   InpTrailingPassoMoney      = 3.0;
// O stop so e movido se o ganho de protecao for de ao menos este
// valor. Evita centenas de modificacoes de 1 tick, que a corretora
// pode recusar e que poluem o log.

input bool     InpDeixarCorrerAposAlvo    = true;
// Quando o trailing assume, o TAKE PROFIT e REMOVIDO da posicao.
// E o unico jeito de o resultado ir ALEM do valor em dinheiro
// configurado no alvo. Com false, a posicao sempre morre no alvo.

//---- TIME STOP -------------------------------------------------------
input group "=== 6. TIME STOP ==="

input bool     InpUsarTimeStop            = false;

input int      InpTimeStopVelas           = 8;
// Numero de velas do TF de gatilho apos a entrada.

input double   InpTimeStopProgressoMin    = 0.25;
// Fracao do alvo que a operacao precisa ter percorrido ate la.
// 0.25 = precisa ter feito 25% do caminho. Se nao fez, a tese
// nao se confirmou e a posicao e encerrada para liberar risco.

//---- TRAVAS DIARIAS --------------------------------------------------
input group "=== 7. TRAVAS DIARIAS (resultado LIQUIDO) ==="

input double   InpMetaGanhoDiaMoney       = 150.0;
// Meta de ganho do dia, em dinheiro LIQUIDO (lucro + swap + comissao).
// Ao atingir, o EA PARA de abrir novas posicoes ate a virada do dia.
// Posicoes ja abertas continuam sendo gerenciadas normalmente.
// 0 desliga.

input double   InpLimitePerdaDiaMoney     = 100.0;
// Limite de perda do dia, em dinheiro LIQUIDO, valor positivo.
// Ao atingir, o EA para de abrir novas posicoes. 0 desliga.
// Sem esta trava, "1 operacao arriscando 50" nao impede um dia de -250.

input bool     InpFecharPosicaoNaTrava    = false;
// true  = ao bater meta ou limite, encerra tambem a posicao aberta.
// false = deixa a posicao correr ate seu proprio SL/TP e apenas
//         bloqueia novas entradas. Mais conservador contra
//         encerramento no pior momento.

input int      InpMaxOperacoesDia         = 6;
// Teto de entradas por dia. 0 = sem limite.

input int      InpMaxPerdasSeguidas       = 3;
// Kill-switch por perdas consecutivas no dia. 0 desliga.

input int      InpCooldownSegundos        = 300;
// Tempo minimo entre o fechamento de uma posicao e a proxima
// entrada. Evita reentrada imediata no mesmo movimento que
// acabou de estopar.

//---- EXECUCAO --------------------------------------------------------
input group "=== 8. EXECUCAO E CUSTOS ==="

input long     InpMagicNumber             = 26110208;
// Identidade do EA. Duas instancias no mesmo simbolo PRECISAM ter
// magics diferentes, senao uma gerencia a posicao da outra.

input int      InpSlippagePontos          = 30;

input double   InpMaxEntryDriftATR        = 0.25;
// Desvio maximo entre o fechamento que confirmou o sinal e o preco real
// de entrada, medido em ATR do timeframe de gatilho. 0 desliga.

input double   InpSpreadMaxPctStop        = 12.0;
// Filtro de spread RELATIVO. O spread atual nao pode consumir mais
// que esta porcentagem da distancia do stop.
// Este e o filtro que faltava na V1: um spread absoluto de 30 pontos
// e irrelevante num stop de 300 pontos e fatal num stop de 15.

input double   InpComissaoPorLote         = 0.5;
// Comissao de ida+volta por 1.0 lote, na moeda da conta.
// Entra no calculo de risco e no filtro de custo. Se voce nao
// informar, o risco real sera maior que o configurado.

input double   InpCustoMaxPctRisco        = 20.0;
// Custo total estimado (spread + comissao) como porcentagem do
// risco em dinheiro. Acima disso a operacao e recusada.

//---- SESSAO -----------------------------------------------------------
input group "=== 9. JANELA DE OPERACAO (hora do servidor) ==="

input bool     InpUsarFiltroHorario       = true;
input int      InpHoraInicio              = 9;
input int      InpMinutoInicio            = 30;
input int      InpHoraFim                 = 17;
input int      InpMinutoFim               = 0;
input int      InpMinutosAntesFimSemNovas = 30;
// Quantos minutos antes do fim da janela o EA para de abrir novas
// posicoes. Evita entrar faltando 2 minutos para o encerramento.

input bool     InpFecharNoFimDaJanela     = false;
// Encerra posicao aberta ao fim da janela de operacao.

//---- PAINEL -----------------------------------------------------------
input group "=== 10. PAINEL ==="

input bool     InpMostrarPainel           = true;
input int      InpPainelX                 = 12;
input int      InpPainelY                 = 14;
input int      InpPainelRefreshSeg        = 3;
// De quantos em quantos segundos o painel REAVALIA o mercado.
// O painel nao espera vela fechar: se em 20 segundos o ER subiu e
// o mercado saiu da lateralidade, o painel mostra isso na hora.
// A ENTRADA continua so em vela fechada - o que muda em tempo real
// e o DIAGNOSTICO, nao a decisao de operar.

input bool     InpPainelIniciarRecolhido  = false;

input bool     InpLogDiagnostico          = true;
// Registra TRANSICOES SEMANTICAS de estado. Numeros variaveis (ER, ATR,
// distancia) ficam no detalhe e nao geram uma falsa "mudanca de estado".

input bool     InpLogFunilCadaVela        = true;
// Registra uma linha por VELA FECHADA com TODOS os gates do funil.
// Isso permite medir onde o EA perde sinais sem depender do primeiro erro.

input bool     InpLogPersistente          = true;
input string   InpArquivoLogPersistente   = "ea_pa_v210_eventos.csv";
// Log incremental persistente. Nao depende do buffer circular do painel.

input string   InpArquivoCSV              = "ea_pa_v210_registro.csv";
// Snapshot/exportacao manual do painel, salvo em MQL5/Files.

//====================================================================
//                        2. PALETA E FONTES
//====================================================================
#define PFX            "PAV2_"

#define CLR_BG         C'11,14,19'       // fundo geral
#define CLR_CARD       C'18,24,33'       // cartao
#define CLR_CARD_ALT   C'25,33,45'       // cartao alternado
#define CLR_LINE       C'42,56,74'       // divisoria
#define CLR_TXT        C'223,231,241'    // texto principal
#define CLR_MUTED      C'126,142,163'    // texto secundario
#define CLR_ACCENT     C'58,140,222'     // azul de destaque
#define CLR_ACCENT_DK  C'32,84,138'      // azul escuro (trilhos)
#define CLR_UP         C'40,190,150'
#define CLR_DOWN       C'232,88,102'
#define CLR_WARN       C'226,166,62'

#define FONT_UI        "Segoe UI"
#define FONT_UI_B      "Segoe UI Semibold"
#define FONT_MONO      "Consolas"

#define EA_TAG         "PA_B3_V2.10-RC2"
#define PANEL_W        392

//====================================================================
//                        3. ESTRUTURAS
//====================================================================

//--------------------------------------------------------------------
// Perfil do simbolo - lido uma vez e revalidado periodicamente.
// Centralizar aqui evita o erro classico de misturar _Point com
// tick size em simbolos onde os dois sao diferentes.
//--------------------------------------------------------------------
struct SymProfile
  {
   double   point;
   double   tickSize;
   double   volMin;
   double   volMax;
   double   volStep;
   int      digits;
   long     stopsLevel;
   long     freezeLevel;
   bool     ok;
  };

//--------------------------------------------------------------------
// Fotografia do mercado no instante da avaliacao. O painel e o motor
// de decisao leem EXATAMENTE esta estrutura - por isso nunca divergem.
//--------------------------------------------------------------------
struct Snapshot
  {
   bool     valido;
   string   erro;

   double   atr;              // ATR do TF de gatilho (vela de sinal, stop)
   double   atrTF;            // ATR do TF de tendencia (zona, inclinacao)
   double   atrMedia;         // media do ATR (100 barras)
   double   atrRatio;         // atr / atrMedia
   double   er;               // efficiency ratio
   double   ma;               // media do TF de tendencia
   double   inclinacaoATR;    // inclinacao da media em ATR
   double   closeTF;          // fechamento da barra 1 do TF maior
   double   spreadPreco;      // spread atual em PRECO
   double   distZonaATR;      // distancia da vela de sinal ate a zona, em ATR
   double   closeGatilho;      // fechamento da vela fechada avaliada

   int      direcaoTendencia; // +1 alta, -1 baixa, 0 indefinida
   bool     erOk;
   bool     volOk;
   bool     regimeOk;
   bool     entrouZona;
   bool     fechouLadoCorreto;
   bool     tocouZona;        // baseline V2.02 = entrouZona && fechouLadoCorreto
   bool     padraoOk;
   int      direcaoSinal;     // +1 compra, -1 venda, 0 nenhum

   double   velaRangeATR;
   double   sombraRatio;
   double   sombraOpostaRatio;
   double   corpoRatio;
   bool     rangeOk;
   bool     corpoOk;
   bool     sombraOk;
   bool     sombraOpostaOk;
   string   padraoFalha;

   double   extremoSetup;     // extremo estrutural do candidato armado
   bool     setupArmado;
   int      setupVelas;
   datetime setupBarraArmada;
   datetime hora;
  };

//--------------------------------------------------------------------
// Estado do candidato sequencial. A V2.10 separa LOCALIZACAO do
// GATILHO sem alterar os thresholds do baseline V2.02.
//--------------------------------------------------------------------
struct SetupState
  {
   bool     armado;
   int      dir;
   datetime barraArmada;
   int      velasDecorridas;
   double   extremo;          // menor minima (buy) / maior maxima (sell)
   double   atrArmamento;
   double   erArmamento;
  };

//--------------------------------------------------------------------
// Estatistica diaria. Tudo LIQUIDO: lucro + swap + comissao.
// Agrupada por POSITION_ID - um fechamento parcial gera varios deals
// e contar deal a deal inflaria artificialmente o numero de trades.
//--------------------------------------------------------------------
struct DayStats
  {
   double   liquido;
   double   bruto;
   double   custos;
   int      trades;
   int      wins;
   int      losses;
   int      zeros;
   double   somaGanhos;
   double   somaPerdas;      // valor positivo
   double   maiorGanho;
   double   maiorPerda;      // valor positivo
   int      perdasSeguidas;
   double   picoLiquido;
   double   valeLiquido;
  };

//====================================================================
//                        4. ESTADO GLOBAL
//====================================================================
SymProfile  gSym;
Snapshot    gSnap;
DayStats    gDia;
SetupState  gSetup;

int         gHandleMA        = INVALID_HANDLE;
int         gHandleATR       = INVALID_HANDLE;   // ATR do TF de GATILHO
int         gHandleATRTF     = INVALID_HANDLE;   // ATR do TF de TENDENCIA

datetime    gUltimaBarraProc = 0;
datetime    gInicioDia       = 0;
datetime    gUltimoFechamento= 0;

int         gEntradasDia     = 0;
bool        gTravaMetaAtiva  = false;
bool        gTravaPerdaAtiva = false;

bool        gPainelRecolhido = false;
bool        gPainelRedraw    = true;
datetime    gUltimoRefresh   = 0;
datetime    gUltimoRecalcDia = 0;

string      gMotivoBloqueio  = "INICIALIZANDO";
string      gUltimoMotivoLog = "";
int         gNivelStatus     = 1;   // 3 pronto, 2 bloqueado, 1 aguardando

bool        gTrailingAtivo   = false;
bool        gTPRemovido      = false;

// Buffer circular de eventos para o CSV e para o painel.
#define     LOG_MAX 1000
string      gLogLinha[LOG_MAX];
int         gLogCount        = 0;
int         gLogHead         = 0;

//====================================================================
//                        5. UTILIDADES BASICAS
//====================================================================

//--------------------------------------------------------------------
// Meia-noite do servidor. E o marco de virada do dia do EA e o mesmo
// marco usado pela corretora para o extrato - por isso o resultado do
// painel bate com o resultado da plataforma.
//--------------------------------------------------------------------
datetime InicioDoDia(datetime quando)
  {
   MqlDateTime dt;
   if(!TimeToStruct(quando,dt)) return 0;
   dt.hour=0; dt.min=0; dt.sec=0;
   return StructToTime(dt);
  }

//--------------------------------------------------------------------
// Relogio confiavel. TimeCurrent() congela fora do pregao porque e a
// hora do ULTIMO TICK. TimeTradeServer() continua correndo.
//--------------------------------------------------------------------
datetime HoraServidor()
  {
   datetime t=TimeTradeServer();
   if(t<=0) t=TimeCurrent();
   return t;
  }

bool CarregarPerfilSimbolo()
  {
   gSym.ok=false;
   gSym.point      = SymbolInfoDouble(_Symbol,SYMBOL_POINT);
   gSym.tickSize   = SymbolInfoDouble(_Symbol,SYMBOL_TRADE_TICK_SIZE);
   gSym.volMin     = SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_MIN);
   gSym.volMax     = SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_MAX);
   gSym.volStep    = SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_STEP);
   gSym.digits     = (int)SymbolInfoInteger(_Symbol,SYMBOL_DIGITS);
   gSym.stopsLevel = SymbolInfoInteger(_Symbol,SYMBOL_TRADE_STOPS_LEVEL);
   gSym.freezeLevel= SymbolInfoInteger(_Symbol,SYMBOL_TRADE_FREEZE_LEVEL);

   if(gSym.point<=0.0)    return false;
   if(gSym.tickSize<=0.0) gSym.tickSize=gSym.point;
   if(gSym.volStep<=0.0)  return false;
   if(gSym.volMin<=0.0)   return false;

   gSym.ok=true;
   return true;
  }

double NormalizarPreco(double preco)
  {
   double ts=(gSym.tickSize>0.0 ? gSym.tickSize : _Point);
   double n=MathRound(preco/ts)*ts;
   return NormalizeDouble(n,gSym.digits);
  }

//--------------------------------------------------------------------
// Volume SEMPRE arredondado PARA BAIXO. Arredondar para cima entrega
// mais risco do que o operador autorizou - e inaceitavel.
//--------------------------------------------------------------------
double NormalizarVolumeParaBaixo(double volume)
  {
   if(!gSym.ok) return 0.0;

   double limiteMax=MathMin(gSym.volMax,InpLoteMaximo);
   if(limiteMax<gSym.volMin) return 0.0;

   double n=MathFloor(volume/gSym.volStep+1e-10)*gSym.volStep;
   n=NormalizeDouble(n,8);

   if(n<gSym.volMin) return 0.0;
   if(n>limiteMax)
      n=NormalizeDouble(MathFloor(limiteMax/gSym.volStep+1e-10)*gSym.volStep,8);

   return n;
  }

bool ObterTick(MqlTick &tick)
  {
   ResetLastError();
   if(!SymbolInfoTick(_Symbol,tick)) return false;
   if(tick.bid<=0.0 || tick.ask<=0.0) return false;
   return true;
  }

double SpreadEmPreco()
  {
   MqlTick t;
   if(!ObterTick(t)) return DBL_MAX;
   return (t.ask-t.bid);
  }

//--------------------------------------------------------------------
// Distancia minima aceita pela corretora. Muitas corretoras retornam
// stopsLevel = 0 e usam distancia DINAMICA baseada no spread. Usar o
// maior entre stopsLevel, freezeLevel e o spread atual e o unico jeito
// de nao levar recusa silenciosa de SL/TP.
//--------------------------------------------------------------------
double DistanciaMinimaPreco()
  {
   double porNivel=(double)MathMax(gSym.stopsLevel,gSym.freezeLevel)*gSym.point;
   double sp=SpreadEmPreco();
   if(sp==DBL_MAX) sp=0.0;
   return MathMax(porNivel,sp*1.5);
  }

//====================================================================
//                6. CONVERSAO DINHEIRO <-> PRECO
//         (o coracao da gestao em money deste EA)
//====================================================================

//--------------------------------------------------------------------
// Quanto vale, na moeda da conta, 1 unidade de PRECO por 1.0 lote.
//
// Nao usamos SYMBOL_TRADE_TICK_VALUE direto porque ele nao considera
// conversao de moeda em varios simbolos cruzados. OrderCalcProfit e a
// funcao oficial que considera contrato, moeda do lucro e cotacao.
// Medimos com uma distancia de referencia e dividimos - o resultado e
// linear para instrumentos padrao.
//--------------------------------------------------------------------
double MoneyPorPrecoPorLote(ENUM_ORDER_TYPE tipo)
  {
   MqlTick t;
   if(!ObterTick(t)) return 0.0;

   double p0=(tipo==ORDER_TYPE_BUY ? t.ask : t.bid);
   double ref=1000.0*gSym.point;
   if(ref<=0.0) return 0.0;

   double p1=(tipo==ORDER_TYPE_BUY ? p0+ref : p0-ref);
   p0=NormalizarPreco(p0);
   p1=NormalizarPreco(p1);

   double lucro=0.0;
   ResetLastError();
   if(!OrderCalcProfit(tipo,_Symbol,1.0,p0,p1,lucro)) return 0.0;

   lucro=MathAbs(lucro);
   if(lucro<=0.0) return 0.0;

   return lucro/ref;   // dinheiro por 1 unidade de preco, por 1.0 lote
  }

// Converte uma distancia em PRECO para DINHEIRO, dado um volume.
double PrecoParaMoney(double distPreco,double lote,ENUM_ORDER_TYPE tipo)
  {
   double k=MoneyPorPrecoPorLote(tipo);
   if(k<=0.0 || lote<=0.0) return 0.0;
   return distPreco*k*lote;
  }

// Converte DINHEIRO para uma distancia em PRECO, dado um volume.
double MoneyParaPreco(double money,double lote,ENUM_ORDER_TYPE tipo)
  {
   double k=MoneyPorPrecoPorLote(tipo);
   if(k<=0.0 || lote<=0.0) return 0.0;
   return money/(k*lote);
  }

// Lucro/prejuizo aberto da posicao selecionada, ja liquido de swap
// e da comissao estimada.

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

//--- lucro realizavel (sem swap/comissao) da posicao selecionada, por bid/ask e tick size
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

double LucroAbertoLiquido()
  {
   double bruto=B3_PosProfit();
   double swap =PositionGetDouble(POSITION_SWAP);
   double vol  =PositionGetDouble(POSITION_VOLUME);
   double com  =InpComissaoPorLote*vol;
   return bruto+swap-com;
  }

//====================================================================
//                7. INDICADORES E SNAPSHOT DE MERCADO
//====================================================================

bool LerATR(double &atr,double &atrMedia)
  {
   atr=0.0; atrMedia=0.0;
   if(gHandleATR==INVALID_HANDLE) return false;

   double buf[];
   ArraySetAsSeries(buf,true);
   int n=100;
   if(CopyBuffer(gHandleATR,0,1,n,buf)<n)
     {
      // fallback: pelo menos o valor corrente
      double b1[1];
      if(CopyBuffer(gHandleATR,0,1,1,b1)!=1) return false;
      atr=b1[0]; atrMedia=b1[0];
      return (atr>0.0);
     }

   atr=buf[0];
   double soma=0.0;
   for(int i=0;i<n;i++) soma+=buf[i];
   atrMedia=soma/n;

   return (atr>0.0 && atrMedia>0.0);
  }

//--------------------------------------------------------------------
// Efficiency Ratio de Kaufman.
//   ER = |close[1] - close[1+N]| / soma(|close[i] - close[i+1]|)
// Le-se: "de todo o caminho que o preco andou, quanto virou
// deslocamento liquido". 1.00 = linha reta. 0.00 = vaivem puro.
//--------------------------------------------------------------------
bool CalcularER(double &er)
  {
   er=0.0;
   int N=InpPeriodoER;
   if(N<2) return false;

   double c[];
   ArraySetAsSeries(c,true);
   if(CopyClose(_Symbol,_Period,1,N+1,c)<N+1) return false;

   double desloc=MathAbs(c[0]-c[N]);
   double caminho=0.0;
   for(int i=0;i<N;i++) caminho+=MathAbs(c[i]-c[i+1]);

   if(caminho<=0.0) return false;
   er=desloc/caminho;
   return true;
  }

// Media do TF de tendencia, na barra fechada indicada.
bool LerMA(int shift,double &valor)
  {
   valor=0.0;
   if(gHandleMA==INVALID_HANDLE) return false;
   double b[1];
   if(CopyBuffer(gHandleMA,0,shift,1,b)!=1) return false;
   valor=b[0];
   return (valor>0.0);
  }

//--------------------------------------------------------------------
// Padrao de rejeicao medido em PROPORCAO. Note o tratamento do corpo
// zero: na V1, uma vela com corpo exatamente zero (doji perfeito, o
// caso mais limpo de rejeicao) era REJEITADA porque a condicao
// "sombraOposta < corpo" virava "sombraOposta < 0", impossivel.
//--------------------------------------------------------------------
bool AvaliarPadrao(int dir,int shift,double atr,
                   double &sombraRatio,double &sombraOpostaRatio,
                   double &corpoRatio,double &rangeATR,
                   bool &rangeOk,bool &corpoOk,bool &sombraOk,
                   bool &sombraOpostaOk,string &motivoFalha)
  {
   sombraRatio=0.0; sombraOpostaRatio=0.0; corpoRatio=0.0; rangeATR=0.0;
   rangeOk=false; corpoOk=false; sombraOk=false; sombraOpostaOk=false;
   motivoFalha="DADOS_INVALIDOS";

   double o=iOpen (_Symbol,_Period,shift);
   double c=iClose(_Symbol,_Period,shift);
   double h=iHigh (_Symbol,_Period,shift);
   double l=iLow  (_Symbol,_Period,shift);

   if(o<=0.0 || c<=0.0 || h<=0.0 || l<=0.0) return false;

   double range=h-l;
   if(range<=0.0 || atr<=0.0) return false;

   double corpo   = MathAbs(c-o);
   double supSomb = h-MathMax(o,c);
   double infSomb = MathMin(o,c)-l;
   double sombraRej  = (dir>0 ? infSomb : supSomb);
   double sombraOpos = (dir>0 ? supSomb : infSomb);

   rangeATR=range/atr;
   corpoRatio=corpo/range;
   sombraRatio=sombraRej/range;
   sombraOpostaRatio=sombraOpos/range;

   rangeOk=(rangeATR>=InpVelaMinATR && rangeATR<=InpVelaMaxATR);
   corpoOk=(corpoRatio<=InpCorpoMaxRatio);
   sombraOk=(sombraRatio>=InpSombraMinRatio);
   sombraOpostaOk=(sombraOpostaRatio<=InpSombraOpostaMaxRatio);

   if(rangeATR<InpVelaMinATR) { motivoFalha="RANGE_BAIXO"; return false; }
   if(rangeATR>InpVelaMaxATR) { motivoFalha="RANGE_ALTO"; return false; }
   if(!corpoOk)               { motivoFalha="CORPO_ALTO"; return false; }
   if(!sombraOk)              { motivoFalha="SOMBRA_REJEICAO_BAIXA"; return false; }
   if(!sombraOpostaOk)        { motivoFalha="SOMBRA_OPOSTA_ALTA"; return false; }

   motivoFalha="OK";
   return true;
  }

//--------------------------------------------------------------------
// AVALIACAO COMPLETA DO MERCADO.
//
// Esta funcao e chamada tanto pelo motor de decisao quanto pelo
// painel. Ela nao envia ordem e nao guarda estado - e uma leitura
// pura. Por isso o que o painel mostra e literalmente o que o EA
// esta pensando, e nao uma reconstrucao aproximada.
//--------------------------------------------------------------------
void ResetSnapshot(Snapshot &s)
  {
   // ZeroMemory nao deve ser usado em struct que contem string:
   // a documentacao MQL5 alerta para vazamento de memoria. Reset manual.
   s.valido=false;          s.erro="";
   s.atr=0.0;               s.atrMedia=0.0;        s.atrRatio=0.0;
   s.atrTF=0.0;
   s.er=0.0;                s.ma=0.0;              s.inclinacaoATR=0.0;
   s.closeTF=0.0;           s.spreadPreco=0.0;     s.distZonaATR=0.0;
   s.closeGatilho=0.0;
   s.direcaoTendencia=0;    s.erOk=false;          s.volOk=false;
   s.regimeOk=false;        s.entrouZona=false;    s.fechouLadoCorreto=false;
   s.tocouZona=false;       s.padraoOk=false;      s.direcaoSinal=0;
   s.velaRangeATR=0.0;      s.sombraRatio=0.0;     s.sombraOpostaRatio=0.0;
   s.corpoRatio=0.0;        s.rangeOk=false;       s.corpoOk=false;
   s.sombraOk=false;        s.sombraOpostaOk=false; s.padraoFalha="NAO_AVALIADO";
   s.extremoSetup=0.0;      s.setupArmado=false;    s.setupVelas=0;
   s.setupBarraArmada=0;      s.hora=0;
  }

void AvaliarMercado(Snapshot &s)
  {
   ResetSnapshot(s);
   s.hora=HoraServidor();

   //--- dados disponiveis? ------------------------------------------
   long sinc1=0,sinc2=0;
   SeriesInfoInteger(_Symbol,_Period,SERIES_SYNCHRONIZED,sinc1);
   SeriesInfoInteger(_Symbol,InpTFTendencia,SERIES_SYNCHRONIZED,sinc2);
   if(sinc1==0 || sinc2==0) { s.erro="SERIES_NAO_SINCRONIZADAS"; return; }

   int minBarras=MathMax(InpPeriodoMM+InpBarrasInclinacao+20,
                         MathMax(InpPeriodoER+5,InpPeriodoATR+120));
   if(Bars(_Symbol,_Period)<minBarras)          { s.erro="HISTORICO_TF_GATILHO_INSUFICIENTE"; return; }
   if(Bars(_Symbol,InpTFTendencia)<minBarras)   { s.erro="HISTORICO_TF_TENDENCIA_INSUFICIENTE"; return; }
   if(gHandleMA==INVALID_HANDLE || gHandleATR==INVALID_HANDLE ||
      gHandleATRTF==INVALID_HANDLE)
                                                { s.erro="HANDLE_INVALIDO"; return; }
   if(BarsCalculated(gHandleMA)<=InpPeriodoMM)  { s.erro="MEDIA_NAO_CALCULADA"; return; }
   if(BarsCalculated(gHandleATR)<=InpPeriodoATR){ s.erro="ATR_NAO_CALCULADO"; return; }
   if(BarsCalculated(gHandleATRTF)<=InpPeriodoATR){ s.erro="ATR_TF_MAIOR_NAO_CALCULADO"; return; }

   //--- volatilidade -------------------------------------------------
   if(!LerATR(s.atr,s.atrMedia)) { s.erro="ATR_INDISPONIVEL"; return; }

   // CORRECAO V2.02 - unidade correta por timeframe.
   // A media e a zona de valor pertencem ao TF DE TENDENCIA; medi-las
   // com o ATR do TF de GATILHO misturava escalas. Em M1 com
   // tendencia em M15 o ATR de M1 e ~4x menor que o de M15, entao a
   // zona de pullback ficava ~4x estreita demais e o preco praticamente
   // nunca "tocava" - o EA nunca gerava sinal.
   double bufTF[1];
   if(CopyBuffer(gHandleATRTF,0,1,1,bufTF)!=1 || bufTF[0]<=0.0)
     { s.erro="ATR_TF_MAIOR_INDISPONIVEL"; return; }
   s.atrTF=bufTF[0];
   s.atrRatio=(s.atrMedia>0.0 ? s.atr/s.atrMedia : 0.0);

   //--- direcionalidade ----------------------------------------------
   if(!CalcularER(s.er)) { s.erro="ER_INDISPONIVEL"; return; }

   //--- tendencia do TF maior ----------------------------------------
   double maAtual=0.0, maAntes=0.0;
   if(!LerMA(1,maAtual))                      { s.erro="MA_INDISPONIVEL"; return; }
   if(!LerMA(1+InpBarrasInclinacao,maAntes))  { s.erro="MA_HISTORICO_INSUFICIENTE"; return; }

   s.ma=maAtual;
   s.closeTF=iClose(_Symbol,InpTFTendencia,1);
   if(s.closeTF<=0.0) { s.erro="CLOSE_TF_MAIOR_INVALIDO"; return; }

   // Inclinacao da media do TF maior, medida no ATR do TF maior.
   s.inclinacaoATR=(s.atrTF>0.0 ? (maAtual-maAntes)/s.atrTF : 0.0);

   s.spreadPreco=SpreadEmPreco();
   if(s.spreadPreco==DBL_MAX) { s.erro="TICK_INDISPONIVEL"; return; }

   s.valido=true;

   //--- 1) direcao ----------------------------------------------------
   // Preco acima da media E media subindo. As duas coisas.
   bool alta  = (s.closeTF>maAtual) &&
                (InpInclinacaoMinATR<=0.0 || s.inclinacaoATR>= InpInclinacaoMinATR);
   bool baixa = (s.closeTF<maAtual) &&
                (InpInclinacaoMinATR<=0.0 || s.inclinacaoATR<=-InpInclinacaoMinATR);

   s.direcaoTendencia=(alta ? 1 : (baixa ? -1 : 0));

   //--- 2) regime -----------------------------------------------------
   s.erOk  = (InpERMinimo<=0.0        || s.er>=InpERMinimo);
   s.volOk = (InpATRMinimoRatio<=0.0  || s.atrRatio>=InpATRMinimoRatio) &&
             (InpATRMaximoRatio<=0.0  || s.atrRatio<=InpATRMaximoRatio);
   s.regimeOk=(s.erOk && s.volOk);

   //--- 3) pullback na zona de valor -----------------------------------
   // A vela de sinal precisa ter ENTRADO na zona ao redor da media e
   // ter FECHADO de volta do lado da tendencia. Isso e um pullback
   // rejeitado - nao um rompimento nem um fundo absoluto.
   // Zona de valor ao redor da media do TF maior: medida no ATR do
   // TF maior, nao no do grafico de gatilho.
   double zona=InpZonaPullbackATR*s.atrTF;
   double lowSinal =iLow (_Symbol,_Period,1);
   double highSinal=iHigh(_Symbol,_Period,1);
   double closeSinal=iClose(_Symbol,_Period,1);
   s.closeGatilho=closeSinal;

   if(lowSinal>0.0 && highSinal>0.0 && closeSinal>0.0 && s.atrTF>0.0)
     {
      if(s.direcaoTendencia>0)
        {
         s.distZonaATR=(lowSinal-maAtual)/s.atrTF;
         s.entrouZona=(lowSinal <= maAtual+zona);
         s.fechouLadoCorreto=(closeSinal > maAtual);
         s.tocouZona=(s.entrouZona && s.fechouLadoCorreto);
        }
      else
         if(s.direcaoTendencia<0)
           {
            s.distZonaATR=(maAtual-highSinal)/s.atrTF;
            s.entrouZona=(highSinal >= maAtual-zona);
            s.fechouLadoCorreto=(closeSinal < maAtual);
            s.tocouZona=(s.entrouZona && s.fechouLadoCorreto);
           }
     }

   //--- 4) padrao de vela ----------------------------------------------
   if(s.direcaoTendencia!=0)
      s.padraoOk=AvaliarPadrao(s.direcaoTendencia,1,s.atr,
                               s.sombraRatio,s.sombraOpostaRatio,
                               s.corpoRatio,s.velaRangeATR,
                               s.rangeOk,s.corpoOk,s.sombraOk,
                               s.sombraOpostaOk,s.padraoFalha);

   //--- 5) V2.10: o sinal NAO nasce mais de toque+padrao no mesmo candle.
   // O snapshot apenas projeta o estado do candidato. A maquina de estados
   // roda uma unica vez por vela fechada em ProcessarVelaFechada().
   s.setupArmado=gSetup.armado;
   s.setupVelas=gSetup.velasDecorridas;
   s.setupBarraArmada=gSetup.barraArmada;
   s.extremoSetup=gSetup.extremo;
   s.direcaoSinal=0;
  }

//====================================================================
//        8. ESTATISTICA DIARIA (LIQUIDA, AGRUPADA POR POSICAO)
//====================================================================

//--------------------------------------------------------------------
// Por que agrupar por POSITION_ID:
// um fechamento parcial gera 2+ deals de saida na MESMA operacao.
// Contando deal a deal, uma operacao vencedora fechada em duas partes
// vira "2 trades" e distorce a assertividade. Agrupando, 1 posicao =
// 1 trade, com resultado liquido somado.
//--------------------------------------------------------------------
void RecalcularDia()
  {
   ZeroMemory(gDia);

   datetime ini=InicioDoDia(HoraServidor());
   datetime fim=HoraServidor()+60;
   if(ini<=0) return;
   if(!HistorySelect(ini,fim)) return;

   ulong  ids[];
   double res[];
   long   horas[];
   bool   temEntrada[];
   bool   temSaida[];
   int    n=0;

   int total=HistoryDealsTotal();
   for(int i=0;i<total;i++)
     {
      ulong ticket=HistoryDealGetTicket(i);
      if(ticket==0) continue;

      if(HistoryDealGetString(ticket,DEAL_SYMBOL)!=_Symbol) continue;
      if(HistoryDealGetInteger(ticket,DEAL_MAGIC)!=InpMagicNumber) continue;

      long type=HistoryDealGetInteger(ticket,DEAL_TYPE);
      if(type!=DEAL_TYPE_BUY && type!=DEAL_TYPE_SELL) continue;

      long entry=HistoryDealGetInteger(ticket,DEAL_ENTRY);
      ulong pid=(ulong)HistoryDealGetInteger(ticket,DEAL_POSITION_ID);
      long  tm =(long)HistoryDealGetInteger(ticket,DEAL_TIME);

      double lucro=HistoryDealGetDouble(ticket,DEAL_PROFIT);
      double swap =HistoryDealGetDouble(ticket,DEAL_SWAP);
      double com  =HistoryDealGetDouble(ticket,DEAL_COMMISSION);
      double liq  =lucro+swap+com;

      // O resultado diario inclui custos de ENTRADA e de SAIDA.
      gDia.bruto  += lucro;
      gDia.custos += (swap+com);
      gDia.liquido+= liq;

      int idx=-1;
      for(int k=0;k<n;k++) if(ids[k]==pid) { idx=k; break; }

      if(idx<0)
        {
         ArrayResize(ids,n+1);
         ArrayResize(res,n+1);
         ArrayResize(horas,n+1);
         ArrayResize(temEntrada,n+1);
         ArrayResize(temSaida,n+1);
         ids[n]=pid; res[n]=0.0; horas[n]=tm;
         temEntrada[n]=false; temSaida[n]=false;
         idx=n; n++;
        }

      res[idx]+=liq;
      if(tm>horas[idx]) horas[idx]=tm;
      if(entry==DEAL_ENTRY_IN) temEntrada[idx]=true;
      if(entry==DEAL_ENTRY_OUT || entry==DEAL_ENTRY_INOUT || entry==DEAL_ENTRY_OUT_BY)
         temSaida[idx]=true;
     }

   // Uma posicao conta como UMA entrada mesmo se a corretora a preencher
   // em multiplos deals parciais.
   gDia.trades=0;
   for(int k=0;k<n;k++) if(temEntrada[k]) gDia.trades++;

   // Ordena por ultimo deal do POSITION_ID para sequencia de perdas.
   for(int a=0;a<n-1;a++)
      for(int b=a+1;b<n;b++)
         if(horas[b]<horas[a])
           {
            long th=horas[a]; horas[a]=horas[b]; horas[b]=th;
            double tr=res[a]; res[a]=res[b]; res[b]=tr;
            ulong ti=ids[a]; ids[a]=ids[b]; ids[b]=ti;
            bool te=temEntrada[a]; temEntrada[a]=temEntrada[b]; temEntrada[b]=te;
            bool ts=temSaida[a]; temSaida[a]=temSaida[b]; temSaida[b]=ts;
           }

   double acum=0.0;
   int seq=0;
   gDia.picoLiquido=0.0;
   gDia.valeLiquido=0.0;

   for(int k=0;k<n;k++)
     {
      // Operacao ainda aberta nao entra em win/loss; seus custos de entrada
      // permanecem corretamente no resultado liquido do dia.
      if(!temSaida[k]) continue;

      double r=res[k];
      if(r>0.0)
        {
         gDia.wins++;
         gDia.somaGanhos+=r;
         if(r>gDia.maiorGanho) gDia.maiorGanho=r;
         seq=0;
        }
      else if(r<0.0)
        {
         gDia.losses++;
         gDia.somaPerdas+=MathAbs(r);
         if(MathAbs(r)>gDia.maiorPerda) gDia.maiorPerda=MathAbs(r);
         seq++;
        }
      else
         gDia.zeros++;

      acum+=r;
      if(acum>gDia.picoLiquido) gDia.picoLiquido=acum;
      if(acum<gDia.valeLiquido) gDia.valeLiquido=acum;
     }

   gDia.perdasSeguidas=seq;
   gEntradasDia=gDia.trades;
  }

//--------------------------------------------------------------------
// AS METRICAS QUE EXPLICAM O PARADOXO 75% x RESULTADO NEGATIVO
//
// Assertividade sozinha nao diz nada. 75% de acerto com payoff 0.30
// e uma maquina de perder dinheiro. Estas sao as tres metricas que
// realmente decidem:
//
//   Payoff       = ganho medio / perda media
//   Profit Factor= soma dos ganhos / soma das perdas
//   Expectancia  = (acerto% x ganho medio) - (erro% x perda media)
//
// Expectancia e o valor esperado de UMA operacao. Se for negativa,
// nenhuma assertividade salva o sistema. O ponto de equilibrio do
// payoff, para uma dada assertividade, e:  payoffMin = (1-p)/p
//--------------------------------------------------------------------
double TaxaAcerto()
  {
   int dec=gDia.wins+gDia.losses;
   if(dec<=0) return 0.0;
   return (double)gDia.wins*100.0/(double)dec;
  }

double GanhoMedio()
  { return (gDia.wins>0 ? gDia.somaGanhos/gDia.wins : 0.0); }

double PerdaMedia()
  { return (gDia.losses>0 ? gDia.somaPerdas/gDia.losses : 0.0); }

double Payoff()
  {
   double pm=PerdaMedia();
   return (pm>0.0 ? GanhoMedio()/pm : 0.0);
  }

double ProfitFactor()
  { return (gDia.somaPerdas>0.0 ? gDia.somaGanhos/gDia.somaPerdas : 0.0); }

double Expectancia()
  {
   int dec=gDia.wins+gDia.losses;
   if(dec<=0) return 0.0;
   double p=(double)gDia.wins/(double)dec;
   return (p*GanhoMedio())-((1.0-p)*PerdaMedia());
  }

double PayoffMinimoNecessario()
  {
   int dec=gDia.wins+gDia.losses;
   if(dec<=0) return 0.0;
   double p=(double)gDia.wins/(double)dec;
   if(p<=0.0 || p>=1.0) return 0.0;
   return (1.0-p)/p;
  }

//--------------------------------------------------------------------
// Diagnostico em linguagem de operacao. Este e o texto que responde
// "como assim 75% de acerto e o dia esta negativo?".
//--------------------------------------------------------------------
string DiagnosticoQualidade(color &clr)
  {
   int dec=gDia.wins+gDia.losses;
   if(dec<3) { clr=CLR_MUTED; return "AMOSTRA PEQUENA - SEM CONCLUSAO"; }

   double pay=Payoff();
   double payMin=PayoffMinimoNecessario();
   double expct=Expectancia();

   if(expct>0.0 && pay>=payMin)
     {
      clr=CLR_UP;
      return "EXPECTANCIA POSITIVA - SISTEMA COERENTE";
     }

   if(TaxaAcerto()>=60.0 && pay<payMin)
     {
      clr=CLR_DOWN;
      return StringFormat("ACERTO ALTO, PAYOFF BAIXO - PERDA MEDIA %.2f x GANHO MEDIO %.2f",
                          PerdaMedia(),GanhoMedio());
     }

   if(TaxaAcerto()<40.0 && pay>=1.5)
     {
      clr=CLR_WARN;
      return "ACERTO BAIXO COMPENSADO POR PAYOFF - NORMAL EM SEGUIDOR";
     }

   clr=CLR_DOWN;
   return StringFormat("EXPECTANCIA NEGATIVA - PAYOFF %.2f, MINIMO EXIGIDO %.2f",pay,payMin);
  }

//====================================================================
//                        9. TRAVAS E JANELA
//====================================================================

bool DentroDaJanela(bool paraNovaEntrada)
  {
   if(paraNovaEntrada && LZEod_NoNewEntries()) return false;   // sem novas entradas perto do fechamento
   if(!InpUsarFiltroHorario) return true;

   MqlDateTime dt;
   if(!TimeToStruct(HoraServidor(),dt)) return false;

   int agora =dt.hour*60+dt.min;
   int ini   =InpHoraInicio*60+InpMinutoInicio;
   int fim   =InpHoraFim*60+InpMinutoFim;

   // O sentido da janela precisa ser decidido ANTES de subtrair o buffer.
   // Caso contrario, uma janela curta (ex.: 17:00-17:20) com buffer de 30
   // minutos faria fim<ini e o EA passaria a tratar como janela que cruza
   // a meia-noite - ou seja, o filtro de horario deixaria de existir.
   bool cruzaMeiaNoite=(ini>fim);

   if(paraNovaEntrada) fim-=InpMinutosAntesFimSemNovas;

   if(!cruzaMeiaNoite)
     {
      if(fim<ini) return false;   // buffer maior que a propria janela
      return (agora>=ini && agora<=fim);
     }

   if(fim<0) fim+=1440;
   return (agora>=ini || agora<=fim);
  }

//--------------------------------------------------------------------
// Avalia as travas diarias. Retorna "" se liberado, ou o codigo do
// bloqueio. Trabalha sempre sobre o LIQUIDO.
//--------------------------------------------------------------------
string AvaliarTravasDiarias()
  {
   if(InpMetaGanhoDiaMoney>0.0 && gDia.liquido>=InpMetaGanhoDiaMoney)
     {
      gTravaMetaAtiva=true;
      return "META_DIARIA_ATINGIDA";
     }

   if(InpLimitePerdaDiaMoney>0.0 && gDia.liquido<=-MathAbs(InpLimitePerdaDiaMoney))
     {
      gTravaPerdaAtiva=true;
      return "LIMITE_PERDA_DIARIA_ATINGIDO";
     }

   if(InpMaxPerdasSeguidas>0 && gDia.perdasSeguidas>=InpMaxPerdasSeguidas)
      return "PERDAS_CONSECUTIVAS_"+IntegerToString(gDia.perdasSeguidas);

   if(InpMaxOperacoesDia>0 && gEntradasDia>=InpMaxOperacoesDia)
      return "LIMITE_OPERACOES_DIA";

   if(InpCooldownSegundos>0 && gUltimoFechamento>0)
     {
      long resta=(long)InpCooldownSegundos-((long)HoraServidor()-(long)gUltimoFechamento);
      if(resta>0) return "COOLDOWN_"+IntegerToString((int)resta)+"S";
     }

   return "";
  }

//====================================================================
//                        10. POSICOES
//====================================================================

ulong TicketDoEA()
  {
   for(int i=PositionsTotal()-1;i>=0;i--)
     {
      ulong t=PositionGetTicket(i);
      if(t==0) continue;
      if(!PositionSelectByTicket(t)) continue;
      if(PositionGetInteger(POSITION_MAGIC)!=InpMagicNumber) continue;
      if(PositionGetString(POSITION_SYMBOL)!=_Symbol) continue;
      return t;
     }
   return 0;
  }

bool TemPosicao() { return (TicketDoEA()!=0); }

ENUM_ORDER_TYPE_FILLING ObterFilling()
  {
   long flags=SymbolInfoInteger(_Symbol,SYMBOL_FILLING_MODE);
   long exec =SymbolInfoInteger(_Symbol,SYMBOL_TRADE_EXEMODE);

   if((flags&SYMBOL_FILLING_IOC)==SYMBOL_FILLING_IOC) return ORDER_FILLING_IOC;
   if((flags&SYMBOL_FILLING_FOK)==SYMBOL_FILLING_FOK) return ORDER_FILLING_FOK;
   if(exec!=SYMBOL_TRADE_EXECUTION_MARKET)            return ORDER_FILLING_RETURN;
   return ORDER_FILLING_FOK;
  }

bool TradingPermitido()
  {
   if(!TerminalInfoInteger(TERMINAL_TRADE_ALLOWED)) return false;
   if(!MQLInfoInteger(MQL_TRADE_ALLOWED))           return false;

   long m=SymbolInfoInteger(_Symbol,SYMBOL_TRADE_MODE);
   if(m==SYMBOL_TRADE_MODE_DISABLED)  return false;
   if(m==SYMBOL_TRADE_MODE_CLOSEONLY) return false;
   return true;
  }

bool RetcodeOk(uint rc)
  { return (rc==TRADE_RETCODE_DONE || rc==TRADE_RETCODE_DONE_PARTIAL); }

// OrderCheck e OrderSend possuem contratos diferentes. No check, zero
// significa que a solicitacao passou pelo preflight. Os codigos
// TRADE_RETCODE_DONE/DONE_PARTIAL pertencem ao MqlTradeResult apos envio.
bool CheckRetcodeOk(uint rc)
  { return (rc==0); }

//====================================================================
//                        11. LOG E CSV
//====================================================================

void PersistirEventoCSV(datetime quando,string evento,string detalhe,double liquido,double equity)
  {
   if(!InpLogPersistente) return;

   int h=FileOpen(InpArquivoLogPersistente,
                  FILE_READ|FILE_WRITE|FILE_CSV|FILE_ANSI|FILE_SHARE_READ|FILE_SHARE_WRITE,';');
   if(h==INVALID_HANDLE)
     {
      Print(EA_TAG," | LOG_PERSISTENTE_FALHOU | erro=",GetLastError()," arquivo=",InpArquivoLogPersistente);
      return;
     }

   if(FileSize(h)==0)
      FileWrite(h,"DATA_HORA","SIMBOLO","EVENTO","DETALHE","LIQUIDO_DIA","EQUITY");

   FileSeek(h,0,SEEK_END);
   FileWrite(h,TimeToString(quando,TIME_DATE|TIME_SECONDS),_Symbol,evento,detalhe,
             DoubleToString(liquido,2),DoubleToString(equity,2));
   FileFlush(h);
   FileClose(h);
  }

void Registrar(string evento,string detalhe)
  {
   // ';' e o separador do CSV: sanear antes de gravar.
   StringReplace(detalhe,";",",");
   StringReplace(evento,";",",");

   datetime agora=HoraServidor();
   double equity=AccountInfoDouble(ACCOUNT_EQUITY);
   string linha=StringFormat("%s;%s;%s;%s;%.2f;%.2f",
                             TimeToString(agora,TIME_DATE|TIME_SECONDS),
                             _Symbol,evento,detalhe,gDia.liquido,equity);

   PersistirEventoCSV(agora,evento,detalhe,gDia.liquido,equity);

   gLogLinha[gLogHead]=linha;
   gLogHead=(gLogHead+1)%LOG_MAX;
   if(gLogCount<LOG_MAX) gLogCount++;

   Print(EA_TAG," | ",evento," | ",detalhe);
  }

//--------------------------------------------------------------------
// Exporta o buffer de eventos + o resumo estatistico do dia.
// Separador ';' e encoding ANSI para abrir direto no Excel pt-BR.
//--------------------------------------------------------------------
bool ExportarCSV()
  {
   int h=FileOpen(InpArquivoCSV,FILE_WRITE|FILE_CSV|FILE_ANSI,';');
   if(h==INVALID_HANDLE)
     {
      Registrar("CSV_ERRO","NAO_FOI_POSSIVEL_ABRIR_"+InpArquivoCSV);
      return false;
     }

   FileWrite(h,"EA","EA_PriceAction_V2_10",_Symbol,EnumToString(_Period));
   FileWrite(h,"GERADO_EM",TimeToString(HoraServidor(),TIME_DATE|TIME_SECONDS));
   FileWrite(h,"");

   FileWrite(h,"=== RESUMO DO DIA (LIQUIDO) ===");
   FileWrite(h,"Resultado_Liquido",  DoubleToString(gDia.liquido,2));
   FileWrite(h,"Resultado_Bruto",    DoubleToString(gDia.bruto,2));
   FileWrite(h,"Custos_Swap_Comissao",DoubleToString(gDia.custos,2));
   FileWrite(h,"Entradas",           IntegerToString(gDia.trades));
   FileWrite(h,"Vencedoras",         IntegerToString(gDia.wins));
   FileWrite(h,"Perdedoras",         IntegerToString(gDia.losses));
   FileWrite(h,"Assertividade_pct",  DoubleToString(TaxaAcerto(),2));
   FileWrite(h,"Ganho_Medio",        DoubleToString(GanhoMedio(),2));
   FileWrite(h,"Perda_Media",        DoubleToString(PerdaMedia(),2));
   FileWrite(h,"Payoff",             DoubleToString(Payoff(),3));
   FileWrite(h,"Payoff_Minimo_Necessario",DoubleToString(PayoffMinimoNecessario(),3));
   FileWrite(h,"Profit_Factor",      DoubleToString(ProfitFactor(),3));
   FileWrite(h,"Expectancia_por_Trade",DoubleToString(Expectancia(),2));
   FileWrite(h,"Pico_Liquido",       DoubleToString(gDia.picoLiquido,2));
   FileWrite(h,"Vale_Liquido",       DoubleToString(gDia.valeLiquido,2));
   FileWrite(h,"");

   FileWrite(h,"=== EVENTOS ===");
   FileWrite(h,"DATA_HORA","SIMBOLO","EVENTO","DETALHE","LIQUIDO_DIA","EQUITY");

   int inicio=(gLogCount<LOG_MAX ? 0 : gLogHead);
   for(int i=0;i<gLogCount;i++)
     {
      int idx=(inicio+i)%LOG_MAX;
      string partes[];
      int np=StringSplit(gLogLinha[idx],';',partes);
      if(np==6) FileWrite(h,partes[0],partes[1],partes[2],partes[3],partes[4],partes[5]);
      else      FileWrite(h,gLogLinha[idx]);
     }

   FileClose(h);
   Registrar("CSV_EXPORTADO",InpArquivoCSV+"_LINHAS_"+IntegerToString(gLogCount));
   return true;
  }

//--------------------------------------------------------------------
// "Limpar cache do painel": zera o buffer de eventos, apaga todos os
// objetos graficos, forca redesenho e RECALCULA a estatistica do dia
// direto do historico da corretora.
// Importante: isso NAO apaga operacoes nem altera resultado. E uma
// limpeza de estado visual - o numero volta reconstruido da fonte.
//--------------------------------------------------------------------
void LimparCachePainel()
  {
   gLogCount=0;
   gLogHead=0;
   for(int i=0;i<LOG_MAX;i++) gLogLinha[i]="";

   ObjectsDeleteAll(0,PFX);
   gPainelRedraw=true;

   RecalcularDia();
   Registrar("CACHE_PAINEL_LIMPO","ESTATISTICA_RECALCULADA_DO_HISTORICO");
   ChartRedraw(0);
  }

//====================================================================
//                        12. EXECUCAO
//====================================================================

//--------------------------------------------------------------------
// Stop ESTRUTURAL: alem da vela de sinal, com folga proporcional ao
// ATR (nao 2 pontos fixos como na V1 - 2 pontos e ruido puro em
// qualquer ativo liquido).
//--------------------------------------------------------------------
double CalcularStopEstrutural(int dir,double atr,double extremoSetup=0.0)
  {
   double l=iLow (_Symbol,_Period,1);
   double h=iHigh(_Symbol,_Period,1);
   if(l<=0.0 || h<=0.0 || atr<=0.0) return 0.0;

   double base=(extremoSetup>0.0 ? extremoSetup : (dir>0 ? l : h));
   double folga=0.15*atr;
   double stop=(dir>0 ? base-folga : base+folga);
   return NormalizarPreco(stop);
  }

//--------------------------------------------------------------------
// PREVIA DA PROXIMA OPERACAO.
//
// Roda exatamente a mesma matematica de AbrirPosicao, mas sem enviar
// nada. E o que permite o painel mostrar, ANTES do sinal, qual lote
// seria usado e quanto custaria o stop. Se o painel estimasse por
// conta propria, ele acabaria divergindo do motor - que e justamente
// o erro que esta arquitetura evita.
//--------------------------------------------------------------------
void PreverOperacao(int dir,const Snapshot &s,
                    double &lotePrev,double &riscoPrev,double &distPrev,
                    string &avisoPrev)
  {
   lotePrev=0.0; riscoPrev=0.0; distPrev=0.0; avisoPrev="";

   if(dir==0) dir=1;
   ENUM_ORDER_TYPE tipo=(dir>0 ? ORDER_TYPE_BUY : ORDER_TYPE_SELL);

   if(!s.valido || s.atr<=0.0) { avisoPrev="SEM DADOS"; return; }

   MqlTick t;
   if(!ObterTick(t)) { avisoPrev="SEM TICK"; return; }

   double k=MoneyPorPrecoPorLote(tipo);
   if(k<=0.0) { avisoPrev="CONVERSAO INDISPONIVEL"; return; }

   double entrada=(dir>0 ? t.ask : t.bid);
   double tetoRisco=InpRiscoMoney;
   if(InpRiscoMaxPctEquity>0.0)
     {
      double te=AccountInfoDouble(ACCOUNT_EQUITY)*(InpRiscoMaxPctEquity/100.0);
      if(tetoRisco>te) tetoRisco=te;
     }

   if(InpModoLote==MODO_LOTE_FIXO_STOP_MONEY)
     {
      lotePrev=NormalizarVolumeParaBaixo(InpLoteFixo);
      if(lotePrev<=0.0) { avisoPrev="LOTE FIXO INVALIDO"; return; }
      double riscoLiq=tetoRisco-InpComissaoPorLote*lotePrev;
      if(riscoLiq<=0.0) { avisoPrev="COMISSAO CONSOME O RISCO"; return; }
      distPrev=MoneyParaPreco(riscoLiq,lotePrev,tipo);
      riscoPrev=tetoRisco;
      if(distPrev<DistanciaMinimaPreco()) avisoPrev="STOP MENOR QUE O MINIMO - REDUZA O LOTE";
      return;
     }

   double stop=CalcularStopEstrutural(dir,s.atr,s.extremoSetup);
   if(stop<=0.0) { avisoPrev="SEM VELA DE REFERENCIA"; return; }
   distPrev=MathAbs(entrada-stop);
   if(distPrev<=0.0) { avisoPrev="DISTANCIA ZERO"; return; }

   if(InpModoLote==MODO_RISCO_DEFINE_LOTE)
     {
      double perdaPorLote=distPrev*k+InpComissaoPorLote;
      if(perdaPorLote<=0.0) { avisoPrev="CALCULO INVALIDO"; return; }
      lotePrev=NormalizarVolumeParaBaixo(tetoRisco/perdaPorLote);
      if(lotePrev<=0.0) { avisoPrev="LOTE NECESSARIO ABAIXO DO MINIMO"; return; }
     }
   else
     {
      lotePrev=NormalizarVolumeParaBaixo(InpLoteFixo);
      if(lotePrev<=0.0) { avisoPrev="LOTE FIXO INVALIDO"; return; }
     }

   riscoPrev=distPrev*k*lotePrev+InpComissaoPorLote*lotePrev;

   if(InpModoLote==MODO_LOTE_FIXO_STOP_EST && riscoPrev>tetoRisco)
      avisoPrev=StringFormat("RISCO %.2f ACIMA DO TETO %.2f - ENTRADA SERIA RECUSADA",
                             riscoPrev,tetoRisco);
  }

//--------------------------------------------------------------------
// Abertura de posicao.
//
// Ordem de raciocinio (e importante que seja nesta ordem):
//   1. estrutura define ONDE fica o stop;
//   2. o dinheiro define QUANTO se perde ali;
//   3. o lote e a consequencia dos dois;
//   4. o alvo e derivado do lote real, ja truncado;
//   5. o custo e comparado ao risco ANTES de enviar.
//--------------------------------------------------------------------
bool AbrirPosicao(int dir,const Snapshot &s)
  {
   ENUM_ORDER_TYPE tipo=(dir>0 ? ORDER_TYPE_BUY : ORDER_TYPE_SELL);

   if(!TradingPermitido()) { Registrar("ENTRADA_BLOQUEADA","TRADING_NAO_PERMITIDO"); return false; }
   if(TemPosicao())        { Registrar("ENTRADA_BLOQUEADA","POSICAO_JA_ABERTA");     return false; }

   MqlTick t;
   if(!ObterTick(t)) { Registrar("ENTRADA_BLOQUEADA","TICK_INVALIDO"); return false; }

   double entrada=(dir>0 ? t.ask : t.bid);
   double minDist=DistanciaMinimaPreco();

   if(InpMaxEntryDriftATR>0.0 && s.atr>0.0 && s.closeGatilho>0.0)
     {
      double driftATR=MathAbs(entrada-s.closeGatilho)/s.atr;
      if(driftATR>InpMaxEntryDriftATR)
        {
         Registrar("ENTRADA_BLOQUEADA",
                   StringFormat("ENTRY_DRIFT_%.3fATR_LIMITE_%.3f",driftATR,InpMaxEntryDriftATR));
         return false;
        }
     }

   //--- conversao dinheiro <-> preco (necessaria em todos os modos) ----
   double k=MoneyPorPrecoPorLote(tipo);
   if(k<=0.0) { Registrar("ENTRADA_BLOQUEADA","CONVERSAO_MONEY_INDISPONIVEL"); return false; }

   //--- teto de risco em dinheiro --------------------------------------
   double equity=AccountInfoDouble(ACCOUNT_EQUITY);
   double tetoRisco=InpRiscoMoney;
   if(InpRiscoMaxPctEquity>0.0)
     {
      double tetoEquity=equity*(InpRiscoMaxPctEquity/100.0);
      if(tetoRisco>tetoEquity)
        {
         tetoRisco=tetoEquity;
         Registrar("RISCO_LIMITADO",StringFormat("TETO_EQUITY_%.2f",tetoEquity));
        }
     }
   if(tetoRisco<=0.0) { Registrar("ENTRADA_BLOQUEADA","RISCO_ZERO"); return false; }

   double stop=0.0, distStop=0.0, lote=0.0;

   //====================================================================
   // DEFINICAO DO VOLUME - tres caminhos mutuamente exclusivos
   //====================================================================
   if(InpModoLote==MODO_RISCO_DEFINE_LOTE)
     {
      //---- MODO 1: a estrutura define o stop, o dinheiro define o lote
      stop=CalcularStopEstrutural(dir,s.atr,s.extremoSetup);
      if(stop<=0.0) { Registrar("ENTRADA_BLOQUEADA","STOP_ESTRUTURAL_INVALIDO"); return false; }

      distStop=MathAbs(entrada-stop);
      if(distStop<=0.0) { Registrar("ENTRADA_BLOQUEADA","DISTANCIA_STOP_ZERO"); return false; }
      if(distStop<minDist)
        {
         Registrar("ENTRADA_BLOQUEADA",
                   StringFormat("STOP_MENOR_QUE_MINIMO_CORRETORA_%.5f_vs_%.5f",distStop,minDist));
         return false;
        }

      double perdaPorLote=distStop*k+InpComissaoPorLote;
      if(perdaPorLote<=0.0) { Registrar("ENTRADA_BLOQUEADA","PERDA_POR_LOTE_INVALIDA"); return false; }

      double loteBruto=tetoRisco/perdaPorLote;
      lote=NormalizarVolumeParaBaixo(loteBruto);

      if(lote<=0.0)
        {
         // Nao aumentamos o risco para caber no lote minimo. Nunca.
         Registrar("ENTRADA_BLOQUEADA",
                   StringFormat("LOTE_NECESSARIO_%.4f_ABAIXO_DO_MINIMO_%.4f",loteBruto,gSym.volMin));
         return false;
        }
     }
   else
      if(InpModoLote==MODO_LOTE_FIXO_STOP_EST)
        {
         //---- MODO 2: voce define o lote, a estrutura define o stop,
         //     e o risco resultante e VALIDADO contra o teto.
         lote=NormalizarVolumeParaBaixo(InpLoteFixo);
         if(lote<=0.0)
           {
            Registrar("ENTRADA_BLOQUEADA",
                      StringFormat("LOTE_FIXO_%.4f_INVALIDO_MIN_%.4f_STEP_%.4f",
                                   InpLoteFixo,gSym.volMin,gSym.volStep));
            return false;
           }
         if(MathAbs(lote-InpLoteFixo)>1e-8)
            Registrar("LOTE_AJUSTADO",
                      StringFormat("PEDIDO_%.4f_AJUSTADO_AO_STEP_%.4f",InpLoteFixo,lote));

         stop=CalcularStopEstrutural(dir,s.atr,s.extremoSetup);
         if(stop<=0.0) { Registrar("ENTRADA_BLOQUEADA","STOP_ESTRUTURAL_INVALIDO"); return false; }

         distStop=MathAbs(entrada-stop);
         if(distStop<=0.0) { Registrar("ENTRADA_BLOQUEADA","DISTANCIA_STOP_ZERO"); return false; }
         if(distStop<minDist)
           {
            Registrar("ENTRADA_BLOQUEADA",
                      StringFormat("STOP_MENOR_QUE_MINIMO_CORRETORA_%.5f_vs_%.5f",distStop,minDist));
            return false;
           }

         // Com lote fixo o risco VARIA. Se a vela de sinal for larga,
         // aquele mesmo lote passa a custar mais caro. Recusar aqui e o
         // que impede o lote fixo de virar risco descontrolado.
         double riscoPrevisto=distStop*k*lote+InpComissaoPorLote*lote;
         if(riscoPrevisto>tetoRisco)
           {
            Registrar("ENTRADA_BLOQUEADA",
                      StringFormat("RISCO_%.2f_COM_LOTE_FIXO_%.4f_EXCEDE_TETO_%.2f",
                                   riscoPrevisto,lote,tetoRisco));
            return false;
           }
        }
      else
        {
         //---- MODO 3: voce define o lote E a perda; a distancia do stop
         //     e a consequencia. O stop deixa de ser estrutural.
         lote=NormalizarVolumeParaBaixo(InpLoteFixo);
         if(lote<=0.0)
           {
            Registrar("ENTRADA_BLOQUEADA",
                      StringFormat("LOTE_FIXO_%.4f_INVALIDO_MIN_%.4f_STEP_%.4f",
                                   InpLoteFixo,gSym.volMin,gSym.volStep));
            return false;
           }
         if(MathAbs(lote-InpLoteFixo)>1e-8)
            Registrar("LOTE_AJUSTADO",
                      StringFormat("PEDIDO_%.4f_AJUSTADO_AO_STEP_%.4f",InpLoteFixo,lote));

         // A comissao consome parte do risco antes de o preco andar.
         double riscoLiquido=tetoRisco-InpComissaoPorLote*lote;
         if(riscoLiquido<=0.0)
           {
            Registrar("ENTRADA_BLOQUEADA",
                      StringFormat("COMISSAO_%.2f_CONSOME_TODO_O_RISCO_%.2f",
                                   InpComissaoPorLote*lote,tetoRisco));
            return false;
           }

         distStop=MoneyParaPreco(riscoLiquido,lote,tipo);
         if(distStop<=0.0) { Registrar("ENTRADA_BLOQUEADA","DISTANCIA_STOP_ZERO"); return false; }

         if(distStop<minDist)
           {
            // Nao alargamos o stop silenciosamente: alargar aumentaria a
            // perda acima do valor que o operador autorizou.
            Registrar("ENTRADA_BLOQUEADA",
                      StringFormat("STOP_POR_MONEY_%.5f_MENOR_QUE_MINIMO_%.5f_REDUZA_O_LOTE",
                                   distStop,minDist));
            return false;
           }

         stop=NormalizarPreco(dir>0 ? entrada-distStop : entrada+distStop);
         distStop=MathAbs(entrada-stop);
        }

   //--- FILTRO DE SPREAD RELATIVO -------------------------------------
   // Este e o filtro que a V1 nao tinha. Spread absoluto nao significa
   // nada; spread como fracao do stop significa tudo.
   double spreadPct=(distStop>0.0 ? (s.spreadPreco/distStop)*100.0 : 999.0);
   if(InpSpreadMaxPctStop>0.0 && spreadPct>InpSpreadMaxPctStop)
     {
      Registrar("ENTRADA_BLOQUEADA",
                StringFormat("SPREAD_%.1fPCT_DO_STOP_LIMITE_%.1f",spreadPct,InpSpreadMaxPctStop));
      return false;
     }

   double riscoReal=distStop*k*lote+InpComissaoPorLote*lote;

   //--- CUSTO x RISCO ---------------------------------------------------
   double custoEstimado=s.spreadPreco*k*lote+InpComissaoPorLote*lote;
   double custoPct=(riscoReal>0.0 ? custoEstimado/riscoReal*100.0 : 999.0);
   if(InpCustoMaxPctRisco>0.0 && custoPct>InpCustoMaxPctRisco)
     {
      Registrar("ENTRADA_BLOQUEADA",
                StringFormat("CUSTO_%.1fPCT_DO_RISCO_LIMITE_%.1f",custoPct,InpCustoMaxPctRisco));
      return false;
     }

   //--- ALVO DERIVADO DO LOTE REAL ---------------------------------------
   double tp=0.0;
   if(InpAlvoMoney>0.0)
     {
      double distAlvo=MoneyParaPreco(InpAlvoMoney,lote,tipo);
      if(distAlvo>0.0)
        {
         if(distAlvo<minDist) distAlvo=minDist*1.2;
         tp=NormalizarPreco(dir>0 ? entrada+distAlvo : entrada-distAlvo);
        }
     }

   stop=NormalizarPreco(stop);

   //--- coerencia final ---------------------------------------------------
   if(dir>0 && stop>=entrada) { Registrar("ENTRADA_BLOQUEADA","SL_BUY_ACIMA_DA_ENTRADA");  return false; }
   if(dir<0 && stop<=entrada) { Registrar("ENTRADA_BLOQUEADA","SL_SELL_ABAIXO_DA_ENTRADA"); return false; }

   // MqlTradeRequest/Result contem membros string: usar inicializacao
   // por lista em vez de ZeroMemory (recomendacao da propria MQL5).
   MqlTradeRequest  req={};
   MqlTradeCheckResult chk={};
   MqlTradeResult   res={};

   req.action       = TRADE_ACTION_DEAL;
   req.symbol       = _Symbol;
   req.volume       = lote;
   req.type         = tipo;
   req.price        = NormalizarPreco(entrada);
   req.sl           = ((InpUsarStopLoss && InpStopsServidor) ? stop : 0.0);
   req.tp           = (InpStopsServidor ? tp : 0.0);
   req.deviation    = (ulong)InpSlippagePontos;
   req.magic        = (ulong)InpMagicNumber;
   req.comment      = "PA_V2";
   req.type_filling = ObterFilling();

   string signalId=StringFormat("%s_%I64d_%s",_Symbol,(long)s.hora,(dir>0?"BUY":"SELL"));

   ResetLastError();
   bool checkBool=OrderCheck(req,chk);
   int checkLastError=GetLastError();
   string checkTelemetry=
      StringFormat("SIGNAL_ID=%s DIRECTION=%s REQUESTED_VOLUME=%.4f REQUESTED_PRICE=%s SL=%s TP=%s "
                   "ORDER_TYPE=%d FILLING=%d DEVIATION=%I64u MAGIC=%I64u ORDER_CHECK_BOOL=%d "
                   "GET_LAST_ERROR=%d CHECK_RETCODE=%u CHECK_COMMENT=%s BALANCE_AFTER=%.2f "
                   "EQUITY_AFTER=%.2f PROFIT_AFTER=%.2f MARGIN_AFTER=%.2f FREE_MARGIN_AFTER=%.2f "
                   "MARGIN_LEVEL_AFTER=%.2f",
                   signalId,(dir>0?"BUY":"SELL"),req.volume,
                   DoubleToString(req.price,gSym.digits),DoubleToString(req.sl,gSym.digits),
                   (req.tp>0.0?DoubleToString(req.tp,gSym.digits):"SEM"),
                   (int)req.type,(int)req.type_filling,req.deviation,req.magic,(int)checkBool,
                   checkLastError,chk.retcode,chk.comment,chk.balance,chk.equity,chk.profit,
                   chk.margin,chk.margin_free,chk.margin_level);

   if(!checkBool)
     {
      Registrar("PREFLIGHT_FALHOU",checkTelemetry);
      return false;
     }
   if(!CheckRetcodeOk(chk.retcode))
     {
      Registrar("PREFLIGHT_RECUSADO",checkTelemetry);
      return false;
     }

   Registrar("PREFLIGHT_APROVADO",checkTelemetry);

   ResetLastError();
   if(!OrderSend(req,res))
     {
      Registrar("ORDEM_FALHOU",StringFormat("ERRO_%d_RETCODE_%d_%s",
                GetLastError(),res.retcode,res.comment));
      return false;
     }
   if(!RetcodeOk(res.retcode))
     {
      Registrar("ORDEM_RECUSADA",StringFormat("RETCODE_%d_%s",res.retcode,res.comment));
      return false;
     }

   // Registra o volume REALMENTE executado, nao o solicitado.
   // Preenchimento parcial muda o risco efetivo e precisa aparecer.
   double volExec=(res.volume>0.0 ? res.volume : lote);
   if(MathAbs(volExec-lote)>1e-8)
      Registrar("PREENCHIMENTO_PARCIAL",
                StringFormat("PEDIDO_%.4f_EXECUTADO_%.4f",lote,volExec));

   if(!InpStopsServidor)
      LZV_Register(InpMagicNumber,tp,(InpUsarStopLoss ? stop : 0.0));   // niveis virtuais

   gTrailingAtivo=false;
   gTPRemovido=false;
   // gEntradasDia NAO e incrementado aqui: RecalcularDia() o deriva do
   // historico real da corretora e OnTradeTransaction dispara logo apos
   // o deal. Incrementar aqui contaria a mesma entrada duas vezes.

   Registrar("ORDEM_EXECUTADA",
             StringFormat("%s_MODO_%d_VOL_%.4f_ENT_%s_SL_%s_TP_%s_RISCO_%.2f_ALVO_%.2f_SPREAD_%.1fPCT",
                          (dir>0?"COMPRA":"VENDA"),(int)InpModoLote,volExec,
                          DoubleToString(res.price>0.0?res.price:entrada,gSym.digits),
                          DoubleToString(stop,gSym.digits),
                          (tp>0.0?DoubleToString(tp,gSym.digits):"SEM"),
                          riscoReal,InpAlvoMoney,spreadPct));
   return true;
  }

//--------------------------------------------------------------------
// Modificacao de SL/TP com regra MONOTONICA: o stop nunca anda para
// tras, o risco nunca aumenta depois da entrada.
//--------------------------------------------------------------------
bool ModificarSLTP(ulong ticket,double novoSL,double novoTP,string motivo)
  {
   if(!PositionSelectByTicket(ticket)) return false;

   if(!InpStopsServidor)
     {
      // niveis virtuais: guarda e confere por bid/ask (nao envia SLTP ao servidor)
      LZV_Set(ticket,NormalizarPreco(novoTP),NormalizarPreco(novoSL));
      Registrar("SLTP_VIRTUAL",StringFormat("%s_SL_%s_TP_%s",motivo,DoubleToString(novoSL,gSym.digits),
                (novoTP>0.0?DoubleToString(novoTP,gSym.digits):"SEM")));
      return true;
     }

   ENUM_POSITION_TYPE tipo=(ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE);
   double slAtual=PositionGetDouble(POSITION_SL);

   novoSL=NormalizarPreco(novoSL);
   if(novoTP>0.0) novoTP=NormalizarPreco(novoTP);

   double tol=gSym.point*0.5;

   if(slAtual>0.0)
     {
      if(tipo==POSITION_TYPE_BUY  && novoSL<=slAtual+tol) return false;
      if(tipo==POSITION_TYPE_SELL && novoSL>=slAtual-tol) return false;
     }

   MqlTick t;
   if(!ObterTick(t)) return false;

   double minDist=DistanciaMinimaPreco();
   if(tipo==POSITION_TYPE_BUY  && novoSL>=t.bid-minDist)
     { Registrar("SL_RECUSADO_LOCAL","BUY_MUITO_PROXIMO_"+motivo); return false; }
   if(tipo==POSITION_TYPE_SELL && novoSL<=t.ask+minDist)
     { Registrar("SL_RECUSADO_LOCAL","SELL_MUITO_PROXIMO_"+motivo); return false; }

   MqlTradeRequest req={};
   MqlTradeResult  res={};

   req.action  = TRADE_ACTION_SLTP;
   req.symbol  = PositionGetString(POSITION_SYMBOL);
   req.position= ticket;
   req.sl      = novoSL;
   req.tp      = novoTP;

   ResetLastError();
   if(!OrderSend(req,res))
     {
      Registrar("SL_MOVE_FALHOU",StringFormat("ERRO_%d_%s",GetLastError(),motivo));
      return false;
     }
   if(res.retcode!=TRADE_RETCODE_DONE)
     {
      Registrar("SL_MOVE_RECUSADO",StringFormat("RETCODE_%d_%s_%s",res.retcode,res.comment,motivo));
      return false;
     }

   Registrar("SL_MOVIDO",StringFormat("%s_NOVO_SL_%s_TP_%s",motivo,
             DoubleToString(novoSL,gSym.digits),
             (novoTP>0.0?DoubleToString(novoTP,gSym.digits):"REMOVIDO")));
   return true;
  }

bool FecharPosicao(ulong ticket,string motivo)
  {
   if(!PositionSelectByTicket(ticket)) return false;

   string sym=PositionGetString(POSITION_SYMBOL);
   ENUM_POSITION_TYPE tipo=(ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE);
   double vol=PositionGetDouble(POSITION_VOLUME);

   MqlTick t;
   if(!SymbolInfoTick(sym,t)) return false;

   MqlTradeRequest req={};
   MqlTradeResult  res={};

   req.action      = TRADE_ACTION_DEAL;
   req.symbol      = sym;
   req.position    = ticket;
   req.volume      = vol;
   req.magic       = (ulong)InpMagicNumber;
   req.deviation   = (ulong)InpSlippagePontos;
   req.comment     = "PA_V2_CLOSE";
   req.type_filling= ObterFilling();

   if(tipo==POSITION_TYPE_BUY) { req.type=ORDER_TYPE_SELL; req.price=t.bid; }
   else                        { req.type=ORDER_TYPE_BUY;  req.price=t.ask; }

   ResetLastError();
   if(!OrderSend(req,res))
     {
      Registrar("FECHAMENTO_FALHOU",StringFormat("ERRO_%d_%s",GetLastError(),motivo));
      return false;
     }
   if(!RetcodeOk(res.retcode))
     {
      Registrar("FECHAMENTO_RECUSADO",StringFormat("RETCODE_%d_%s",res.retcode,motivo));
      return false;
     }

   Registrar("POSICAO_ENCERRADA",motivo);
   return true;
  }

//====================================================================
//                        13. GESTAO DA POSICAO
//====================================================================
void GerenciarPosicao()
  {
   ulong ticket=TicketDoEA();
   if(ticket==0) return;
   if(!PositionSelectByTicket(ticket)) return;

   ENUM_POSITION_TYPE tipo=(ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE);
   ENUM_ORDER_TYPE    ot  =(tipo==POSITION_TYPE_BUY ? ORDER_TYPE_BUY : ORDER_TYPE_SELL);

   double entrada =PositionGetDouble(POSITION_PRICE_OPEN);
   double sl      =PositionGetDouble(POSITION_SL);
   double tp      =PositionGetDouble(POSITION_TP);
   if(!InpStopsServidor)
      LZV_Get(ticket,tp,sl);
   double vol     =PositionGetDouble(POSITION_VOLUME);
   datetime abriu =(datetime)PositionGetInteger(POSITION_TIME);

   MqlTick t;
   if(!ObterTick(t)) return;

   double precoAtual=(tipo==POSITION_TYPE_BUY ? t.bid : t.ask);
   double lucroMoney=LucroAbertoLiquido();

   //--- 00) TP/SL de software: o do servidor nao dispara no tester da Clear (last congelado)
   if(tp>0.0 && (tipo==POSITION_TYPE_BUY ? t.bid>=tp : t.ask<=tp))
     { FecharPosicao(ticket,"TP_SW"); return; }
   if(sl>0.0 && (tipo==POSITION_TYPE_BUY ? t.bid<=sl : t.ask>=sl))
     { FecharPosicao(ticket,"SL_SW"); return; }

   //--- 0) travas diarias com fechamento imediato ---------------------
   if(InpFecharPosicaoNaTrava && (gTravaMetaAtiva || gTravaPerdaAtiva))
     {
      FecharPosicao(ticket,gTravaMetaAtiva?"TRAVA_META_DIARIA":"TRAVA_PERDA_DIARIA");
      return;
     }

   //--- 0b) fim da janela de operacao ----------------------------------
   if(InpFecharNoFimDaJanela && InpUsarFiltroHorario && !DentroDaJanela(false))
     {
      FecharPosicao(ticket,"FIM_DA_JANELA_DE_OPERACAO");
      return;
     }

   //--- 1) BREAKEVEN ----------------------------------------------------
   if(InpBreakevenMoney>0.0 && lucroMoney>=InpBreakevenMoney)
     {
      double travaPreco=MoneyParaPreco(MathMax(InpBreakevenTravaMoney,0.0),vol,ot);
      double alvoBE=(tipo==POSITION_TYPE_BUY ? entrada+travaPreco : entrada-travaPreco);
      alvoBE=NormalizarPreco(alvoBE);

      bool precisa=false;
      if(tipo==POSITION_TYPE_BUY)  precisa=(sl<=0.0 || sl<alvoBE-gSym.point*0.5);
      else                          precisa=(sl<=0.0 || sl>alvoBE+gSym.point*0.5);

      if(precisa && ModificarSLTP(ticket,alvoBE,tp,"BREAKEVEN"))
         sl=alvoBE;
     }

   //--- 2) TRAILING EM DINHEIRO ------------------------------------------
   // Quando o trailing assume e InpDeixarCorrerAposAlvo esta ligado, o
   // TAKE PROFIT e REMOVIDO. E o unico mecanismo que permite o resultado
   // ultrapassar o valor em dinheiro configurado como alvo.
   bool protecaoLucroAtiva=false;
   if(tipo==POSITION_TYPE_BUY)
      protecaoLucroAtiva=(sl>entrada+gSym.point*0.5);
   else
      protecaoLucroAtiva=(sl>0.0 && sl<entrada-gSym.point*0.5);

   if(InpUsarTrailing && InpTrailingStartMoney>0.0 && InpTrailingDistMoney>0.0 &&
      lucroMoney>=InpTrailingStartMoney)
     {
      double distPreco=MoneyParaPreco(InpTrailingDistMoney,vol,ot);
      double passoPreco=MoneyParaPreco(MathMax(InpTrailingPassoMoney,0.0),vol,ot);

      if(distPreco>0.0)
        {
         double novoSL=(tipo==POSITION_TYPE_BUY ? precoAtual-distPreco
                                                : precoAtual+distPreco);
         novoSL=NormalizarPreco(novoSL);

         // Duas exigencias: (a) o novo stop precisa melhorar a protecao
         // atual; (b) precisa estar do lado LUCRATIVO da entrada. Sem (b),
         // uma configuracao com TrailingDist >= TrailingStart faria o
         // primeiro stop do trailing nascer em prejuizo.
         bool melhora=false;
         if(tipo==POSITION_TYPE_BUY)
            melhora=(novoSL>entrada) && (sl<=0.0 || novoSL>sl+passoPreco);
         else
            melhora=(novoSL<entrada) && (sl<=0.0 || novoSL<sl-passoPreco);

         if(melhora)
           {
            double tpDesejado=tp;
            bool removerTP=(InpDeixarCorrerAposAlvo && tp>0.0);
            if(removerTP) tpDesejado=0.0;

            if(ModificarSLTP(ticket,novoSL,tpDesejado,"TRAILING"))
              {
               sl=novoSL;
               tp=tpDesejado;
               gTrailingAtivo=true;
               protecaoLucroAtiva=true;

               if(removerTP && !gTPRemovido)
                 {
                  gTPRemovido=true;
                  Registrar("TP_REMOVIDO","TRAILING_ASSUMIU_DEIXANDO_CORRER");
                 }
              }
           }
        }
     }

   //--- 3) TIME STOP ------------------------------------------------------
   if(InpUsarTimeStop && InpTimeStopVelas>0)
     {
      int barras=iBarShift(_Symbol,_Period,abriu,false);
      // iBarShift retorna -1 se o historico nao cobre a abertura
      // (posicao herdada, historico ainda carregando). Sem este
      // fallback o time stop simplesmente nunca dispararia.
      if(barras<0)
         barras=(int)((HoraServidor()-abriu)/PeriodSeconds(_Period));
      if(barras>=InpTimeStopVelas)
        {
         bool semProgresso=false;

         if(InpAlvoMoney>0.0)
            semProgresso=(lucroMoney < InpAlvoMoney*InpTimeStopProgressoMin);
         else
            semProgresso=(lucroMoney<=0.0);

         // Se o trailing ja assumiu, a operacao esta claramente andando;
         // encerrar por tempo aqui seria cortar o unico trade bom do dia.
         if(semProgresso && !protecaoLucroAtiva)
            FecharPosicao(ticket,StringFormat("TIME_STOP_%d_VELAS_LUCRO_%.2f",barras,lucroMoney));
        }
     }
  }

//====================================================================
//                        14. MOTOR DE DECISAO
//====================================================================

void ResetSetup()
  {
   gSetup.armado=false;
   gSetup.dir=0;
   gSetup.barraArmada=0;
   gSetup.velasDecorridas=0;
   gSetup.extremo=0.0;
   gSetup.atrArmamento=0.0;
   gSetup.erArmamento=0.0;
  }

void CancelarSetup(string motivo)
  {
   if(gSetup.armado)
      Registrar("SETUP_CANCELADO",
                StringFormat("MOTIVO_%s DIR_%d ARMADO_%s VELAS_%d EXTREMO_%s",
                             motivo,gSetup.dir,
                             TimeToString(gSetup.barraArmada,TIME_DATE|TIME_MINUTES),
                             gSetup.velasDecorridas,
                             DoubleToString(gSetup.extremo,gSym.digits)));
   ResetSetup();
  }

void ArmarSetup(const Snapshot &s,datetime barra)
  {
   double low=iLow(_Symbol,_Period,1);
   double high=iHigh(_Symbol,_Period,1);
   if(low<=0.0 || high<=0.0) return;

   gSetup.armado=true;
   gSetup.dir=s.direcaoTendencia;
   gSetup.barraArmada=barra;
   gSetup.velasDecorridas=0;
   gSetup.extremo=(gSetup.dir>0 ? low : high);
   gSetup.atrArmamento=s.atr;
   gSetup.erArmamento=s.er;

   Registrar("SETUP_ARMADO",
             StringFormat("%s VELA_%s ER_%.3f ATRX_%.2f DIST_%.3f EXTREMO_%s JANELA_%d",
                          (gSetup.dir>0?"COMPRA":"VENDA"),
                          TimeToString(barra,TIME_DATE|TIME_MINUTES),s.er,s.atrRatio,
                          s.distZonaATR,DoubleToString(gSetup.extremo,gSym.digits),
                          InpJanelaSetupVelas));
  }

bool BloqueioDuroNovaEntrada(const Snapshot &s,string &motivo)
  {
   motivo="";
   if(!TradingPermitido()) { motivo="TRADING_DESABILITADO"; return true; }
   if(!s.valido) { motivo=s.erro; return true; }
   if(InpUsarFiltroHorario && !DentroDaJanela(true))
     { motivo="FORA_DA_JANELA_DE_OPERACAO"; return true; }
   motivo=AvaliarTravasDiarias();
   return (motivo!="");
  }

//--------------------------------------------------------------------
// Traduz o estado interno em (nivel, motivo). O painel usa exatamente
// esta funcao - por isso nao existe divergencia entre "o que o painel
// mostra" e "o que o EA faz".
//   nivel 3 = pronto para operar
//   nivel 2 = bloqueado
//   nivel 1 = aguardando condicao de mercado
//--------------------------------------------------------------------
string AvaliarEstado(const Snapshot &s,int &nivel)
  {
   if(TemPosicao()) { nivel=3; return "POSICAO_ABERTA_EM_GESTAO"; }
   if(!TradingPermitido()) { nivel=2; return "TRADING_DESABILITADO"; }
   if(!s.valido) { nivel=2; return s.erro; }
   if(InpUsarFiltroHorario && !DentroDaJanela(true))
     { nivel=2; return "FORA_DA_JANELA_DE_OPERACAO"; }

   string trava=AvaliarTravasDiarias();
   if(trava!="") { nivel=2; return trava; }

   if(gSetup.armado)
     {
      nivel=1;
      if(s.direcaoTendencia!=gSetup.dir)
         return "SETUP_ARMADO_TENDENCIA_MUDOU";
      if(s.padraoOk && s.fechouLadoCorreto)
         return "SETUP_ARMADO_GATILHO_PRESENTE_AGUARDANDO_PROCESSAMENTO";
      return StringFormat("SETUP_ARMADO_AGUARDANDO_GATILHO_%d_DE_%d_FALHA_%s",
                          gSetup.velasDecorridas,InpJanelaSetupVelas,s.padraoFalha);
     }

   if(!s.regimeOk)
     {
      nivel=1;
      if(!s.erOk) return StringFormat("MERCADO_LATERAL_ER_%.2f_MIN_%.2f",s.er,InpERMinimo);
      if(InpATRMinimoRatio>0.0 && s.atrRatio<InpATRMinimoRatio)
         return StringFormat("VOLATILIDADE_BAIXA_ATR_%.2fx",s.atrRatio);
      if(InpATRMaximoRatio>0.0 && s.atrRatio>InpATRMaximoRatio)
         return StringFormat("VOLATILIDADE_EXTREMA_ATR_%.2fx",s.atrRatio);
      return "REGIME_DESFAVORAVEL";
     }

   if(s.direcaoTendencia==0)
     {
      nivel=1;
      return StringFormat("SEM_TENDENCIA_DEFINIDA_INCLIN_%.2f_ATR",s.inclinacaoATR);
     }

   if(!s.entrouZona)
     {
      nivel=1;
      return StringFormat("AGUARDANDO_PULLBACK_DIST_%.2f_ATR",s.distZonaATR);
     }

   nivel=1;
   return (s.fechouLadoCorreto ? "LOCALIZACAO_VALIDA_COM_RECLAIM_PRONTA_PARA_ARMAR_SETUP"
                               : "LOCALIZACAO_VALIDA_SEM_RECLAIM_PRONTA_PARA_ARMAR_SETUP");
  }

string CodigoSemanticoEstado(const Snapshot &s)
  {
   if(TemPosicao()) return "POSICAO_ABERTA_EM_GESTAO";
   if(!TradingPermitido()) return "TRADING_DESABILITADO";
   if(!s.valido) return s.erro;
   if(InpUsarFiltroHorario && !DentroDaJanela(true)) return "FORA_DA_JANELA_DE_OPERACAO";

   string trava=AvaliarTravasDiarias();
   if(trava!="")
     {
      if(StringFind(trava,"PERDAS_CONSECUTIVAS_")==0) return "PERDAS_CONSECUTIVAS";
      if(StringFind(trava,"COOLDOWN_")==0) return "COOLDOWN";
      return trava;
     }

   if(gSetup.armado)
     {
      if(s.direcaoTendencia!=gSetup.dir) return "SETUP_ARMADO_TENDENCIA_MUDOU";
      if(s.padraoOk && s.fechouLadoCorreto) return "SETUP_ARMADO_GATILHO_PRESENTE";
      return "SETUP_ARMADO_AGUARDANDO_GATILHO";
     }

   if(!s.erOk) return "MERCADO_LATERAL";
   if(!s.volOk)
     {
      if(InpATRMinimoRatio>0.0 && s.atrRatio<InpATRMinimoRatio) return "VOLATILIDADE_BAIXA";
      if(InpATRMaximoRatio>0.0 && s.atrRatio>InpATRMaximoRatio) return "VOLATILIDADE_EXTREMA";
      return "REGIME_DESFAVORAVEL";
     }
   if(s.direcaoTendencia==0) return "SEM_TENDENCIA_DEFINIDA";
   if(!s.entrouZona) return "AGUARDANDO_PULLBACK";
   return "LOCALIZACAO_VALIDA_PRONTA_PARA_ARMAR_SETUP";
  }

void RegistrarFunilVela(const Snapshot &s,datetime barra)
  {
   if(!InpLogFunilCadaVela) return;

   Registrar("FUNIL_VELA",
             StringFormat("VELA_%s VALID_%d TREND_%d ER_OK_%d ER_%.3f VOL_OK_%d ATRX_%.2f ZONA_ENTROU_%d RECLAIM_%d DIST_%.3f RANGE_OK_%d RANGE_%.2fATR CORPO_OK_%d CORPO_%.0fPCT SOMBRA_OK_%d SOMBRA_%.0fPCT OPOSTA_OK_%d OPOSTA_%.0fPCT PADRAO_%d FALHA_%s SETUP_%d SETUP_DIR_%d SETUP_VELAS_%d SINAL_%d POS_%d",
                          TimeToString(barra,TIME_DATE|TIME_MINUTES),
                          (int)s.valido,s.direcaoTendencia,(int)s.erOk,s.er,(int)s.volOk,s.atrRatio,
                          (int)s.entrouZona,(int)s.fechouLadoCorreto,s.distZonaATR,
                          (int)s.rangeOk,s.velaRangeATR,(int)s.corpoOk,s.corpoRatio*100.0,
                          (int)s.sombraOk,s.sombraRatio*100.0,(int)s.sombraOpostaOk,
                          s.sombraOpostaRatio*100.0,(int)s.padraoOk,s.padraoFalha,
                          (int)gSetup.armado,gSetup.dir,gSetup.velasDecorridas,
                          s.direcaoSinal,(int)TemPosicao()));
  }

//--------------------------------------------------------------------
// RASTREABILIDADE DO SILENCIO.
//
// Um EA que nao opera e nao explica por que e um EA impossivel de
// diagnosticar. Esta funcao grava no log a transicao de estado - e
// apenas a transicao, para nao inundar o Journal.
//--------------------------------------------------------------------
void RegistrarDiagnosticoSeMudou(const Snapshot &s)
  {
   if(!InpLogDiagnostico) return;

   int nivel=1;
   string detalheEstado=AvaliarEstado(s,nivel);
   string codigo=CodigoSemanticoEstado(s);
   if(codigo==gUltimoMotivoLog) return;

   gUltimoMotivoLog=codigo;

   string ctx=StringFormat("CODIGO=%s ER=%.3f ATRx=%.2f TEND=%d ZONA_ENTROU=%d RECLAIM=%d "
                           "DIST=%.2f PADRAO=%d FALHA=%s",
                           codigo,s.er,s.atrRatio,s.direcaoTendencia,(int)s.entrouZona,
                           (int)s.fechouLadoCorreto,s.distZonaATR,(int)s.padraoOk,s.padraoFalha);

   Registrar((nivel==2 ? "BLOQUEADO" : (nivel==3 ? "LIBERADO" : "AGUARDANDO")),
             detalheEstado+" | "+ctx);
  }

//--------------------------------------------------------------------
// Executado apenas UMA VEZ por vela fechada. O diagnostico roda a
// cada N segundos, mas a DECISAO de operar continua ancorada em vela
// fechada - e o unico jeito de nao ter repaint de sinal.
//--------------------------------------------------------------------
void ProcessarVelaFechada()
  {
   datetime barra=iTime(_Symbol,_Period,1);
   if(barra<=0) return;
   if(barra==gUltimaBarraProc) return;
   gUltimaBarraProc=barra;

   RegistrarFunilVela(gSnap,barra);

   if(TemPosicao())
     {
      CancelarSetup("POSICAO_JA_ABERTA");
      return;
     }

   string bloqueio="";
   if(BloqueioDuroNovaEntrada(gSnap,bloqueio))
     {
      CancelarSetup("BLOQUEIO_"+bloqueio);
      return;
     }

   // FASE 2/3: candidato ja armado. A partir daqui a zona e o ER do
   // armamento NAO precisam reaparecer. Exigimos apenas que a tendencia
   // superior continue na mesma direcao e que uma vela subsequente forme
   // o MESMO padrao de rejeicao do baseline, fechando do lado correto.
   if(gSetup.armado)
     {
      if(gSnap.direcaoTendencia!=gSetup.dir)
        {
         CancelarSetup("TENDENCIA_MUDOU");
         return;
        }

      gSetup.velasDecorridas++;

      double low=iLow(_Symbol,_Period,1);
      double high=iHigh(_Symbol,_Period,1);
      if(gSetup.dir>0 && low>0.0 && (gSetup.extremo<=0.0 || low<gSetup.extremo))
         gSetup.extremo=low;
      if(gSetup.dir<0 && high>0.0 && high>gSetup.extremo)
         gSetup.extremo=high;

      if(gSetup.velasDecorridas<=InpJanelaSetupVelas &&
         gSnap.padraoOk && gSnap.fechouLadoCorreto)
        {
         Snapshot sinal=gSnap;
         sinal.direcaoSinal=gSetup.dir;
         sinal.extremoSetup=gSetup.extremo;

         Registrar("SINAL_ACEITO",
                   StringFormat("%s_SETUP_%s_GATILHO_%s_VELA_%d_DE_%d_ER_ARM_%.3f_ER_GAT_%.3f_EXTREMO_%s",
                                (gSetup.dir>0?"COMPRA":"VENDA"),
                                TimeToString(gSetup.barraArmada,TIME_DATE|TIME_MINUTES),
                                TimeToString(barra,TIME_DATE|TIME_MINUTES),
                                gSetup.velasDecorridas,InpJanelaSetupVelas,
                                gSetup.erArmamento,gSnap.er,
                                DoubleToString(gSetup.extremo,gSym.digits)));

         bool abriu=AbrirPosicao(gSetup.dir,sinal);
         Registrar("SETUP_CONSUMIDO",abriu?"ORDEM_ENVIADA":"SINAL_VALIDO_MAS_EXECUCAO_BLOQUEADA");
         ResetSetup();
         return;
        }

      if(gSetup.velasDecorridas>=InpJanelaSetupVelas)
        {
         CancelarSetup("JANELA_EXPIRADA_SEM_GATILHO");
         return;
        }

      return;
     }

   // FASE 1: LOCALIZACAO pura. Contexto + regime continuam exigidos,
   // mas basta o preco ENTRAR na zona. O reclaim da media passa a fazer
   // parte da confirmacao nas velas seguintes junto com o pinbar.
   if(gSnap.direcaoTendencia!=0 && gSnap.regimeOk && gSnap.entrouZona)
     {
      ArmarSetup(gSnap,barra);
      return;
     }
  }

//====================================================================
//                        15. PAINEL - PRIMITIVAS
//====================================================================
void PainelRect(string nome,int x,int y,int w,int h,color bg,color borda)
  {
   string n=PFX+nome;
   if(ObjectFind(0,n)<0) ObjectCreate(0,n,OBJ_RECTANGLE_LABEL,0,0,0);
   if(w<1) w=1;
   if(h<1) h=1;
   ObjectSetInteger(0,n,OBJPROP_CORNER,CORNER_LEFT_UPPER);
   ObjectSetInteger(0,n,OBJPROP_XDISTANCE,x);
   ObjectSetInteger(0,n,OBJPROP_YDISTANCE,y);
   ObjectSetInteger(0,n,OBJPROP_XSIZE,w);
   ObjectSetInteger(0,n,OBJPROP_YSIZE,h);
   ObjectSetInteger(0,n,OBJPROP_BGCOLOR,bg);
   ObjectSetInteger(0,n,OBJPROP_BORDER_TYPE,BORDER_FLAT);
   ObjectSetInteger(0,n,OBJPROP_COLOR,borda);
   ObjectSetInteger(0,n,OBJPROP_STYLE,STYLE_SOLID);
   ObjectSetInteger(0,n,OBJPROP_WIDTH,1);
   ObjectSetInteger(0,n,OBJPROP_BACK,false);
   ObjectSetInteger(0,n,OBJPROP_SELECTABLE,false);
   ObjectSetInteger(0,n,OBJPROP_HIDDEN,true);
   ObjectSetInteger(0,n,OBJPROP_ZORDER,0);
  }

void PainelTexto(string nome,string txt,int x,int y,int size,color clr,
                 string fonte,ENUM_ANCHOR_POINT anchor)
  {
   string n=PFX+nome;
   if(ObjectFind(0,n)<0) ObjectCreate(0,n,OBJ_LABEL,0,0,0);
   ObjectSetInteger(0,n,OBJPROP_CORNER,CORNER_LEFT_UPPER);
   ObjectSetInteger(0,n,OBJPROP_ANCHOR,anchor);
   ObjectSetInteger(0,n,OBJPROP_XDISTANCE,x);
   ObjectSetInteger(0,n,OBJPROP_YDISTANCE,y);
   ObjectSetInteger(0,n,OBJPROP_COLOR,clr);
   ObjectSetInteger(0,n,OBJPROP_FONTSIZE,size);
   ObjectSetInteger(0,n,OBJPROP_SELECTABLE,false);
   ObjectSetInteger(0,n,OBJPROP_HIDDEN,true);
   ObjectSetInteger(0,n,OBJPROP_ZORDER,1);
   ObjectSetString(0,n,OBJPROP_FONT,fonte);
   ObjectSetString(0,n,OBJPROP_TEXT,txt);
  }

// OBJ_BUTTON e o unico objeto que dispara CHARTEVENT_OBJECT_CLICK de
// forma confiavel no MT5. Labels "clicaveis" nao funcionam.
void PainelBotao(string nome,string txt,int x,int y,int w,int h,int size,
                 color txtClr,color bordaClr,color bg)
  {
   string n=PFX+nome;
   if(ObjectFind(0,n)<0) ObjectCreate(0,n,OBJ_BUTTON,0,0,0);
   ObjectSetInteger(0,n,OBJPROP_CORNER,CORNER_LEFT_UPPER);
   ObjectSetInteger(0,n,OBJPROP_XDISTANCE,x);
   ObjectSetInteger(0,n,OBJPROP_YDISTANCE,y);
   ObjectSetInteger(0,n,OBJPROP_XSIZE,w);
   ObjectSetInteger(0,n,OBJPROP_YSIZE,h);
   ObjectSetInteger(0,n,OBJPROP_BGCOLOR,bg);
   ObjectSetInteger(0,n,OBJPROP_BORDER_COLOR,bordaClr);
   ObjectSetInteger(0,n,OBJPROP_COLOR,txtClr);
   ObjectSetInteger(0,n,OBJPROP_FONTSIZE,size);
   ObjectSetInteger(0,n,OBJPROP_STATE,false);
   ObjectSetInteger(0,n,OBJPROP_BACK,false);
   ObjectSetInteger(0,n,OBJPROP_SELECTABLE,false);
   ObjectSetInteger(0,n,OBJPROP_HIDDEN,true);
   ObjectSetInteger(0,n,OBJPROP_ZORDER,2);
   ObjectSetString(0,n,OBJPROP_FONT,FONT_UI_B);
   ObjectSetString(0,n,OBJPROP_TEXT,txt);
  }

void PainelBarra(string nome,int x,int y,int w,int h,double pct,color fill)
  {
   if(pct<0.0)   pct=0.0;
   if(pct>100.0) pct=100.0;
   PainelRect(nome+"_T",x,y,w,h,CLR_ACCENT_DK,CLR_ACCENT_DK);
   int fw=(int)MathRound(w*pct/100.0);
   if(fw<1) fw=1;
   if(fw>w) fw=w;
   PainelRect(nome+"_F",x,y,fw,h,fill,fill);
  }

void PainelLinha(string id,string rotulo,string valor,int x,int y,int wDir,color clrValor)
  {
   PainelTexto(id+"_C",rotulo,x,y,8,CLR_MUTED,FONT_UI,ANCHOR_LEFT_UPPER);
   PainelTexto(id+"_V",valor,x+wDir,y-1,9,clrValor,FONT_MONO,ANCHOR_RIGHT_UPPER);
  }

void PainelTitulo(string id,string txt,int x,int y)
  { PainelTexto(id,txt,x,y,7,CLR_ACCENT,FONT_UI_B,ANCHOR_LEFT_UPPER); }

string NomeModoLote()
  {
   if(InpModoLote==MODO_RISCO_DEFINE_LOTE)    return "RISCO FIXO -> LOTE CALCULADO";
   if(InpModoLote==MODO_LOTE_FIXO_STOP_EST)   return "LOTE FIXO + STOP ESTRUTURAL";
   return "LOTE FIXO + STOP POR DINHEIRO";
  }

string Money(double v)
  { return StringFormat("%s%.2f",(v>0.0?"+":""),v); }

color CorPL(double v)
  { return (v>0.0 ? CLR_UP : (v<0.0 ? CLR_DOWN : CLR_MUTED)); }

color CorNivel(int nivel)
  {
   if(nivel==3) return CLR_UP;
   if(nivel==2) return CLR_DOWN;
   return CLR_WARN;
  }

//--------------------------------------------------------------------
// Traducao dos codigos internos para linguagem de operacao. Mensagem
// generica ("sem sinal") nao ajuda ninguem a decidir nada.
//--------------------------------------------------------------------
string MotivoAmigavel(string codigo)
  {
   if(StringFind(codigo,"MERCADO_LATERAL")==0)        return "MERCADO LATERAL - SEM DIRECAO SUFICIENTE";
   if(StringFind(codigo,"AGUARDANDO_PULLBACK")==0)    return "PRECO LONGE DA ZONA DE VALOR";
   if(StringFind(codigo,"LOCALIZACAO_VALIDA")==0)     return "PRECO ENTROU NA ZONA - SETUP PRONTO PARA ARMAR";
   if(StringFind(codigo,"SETUP_ARMADO_AGUARDANDO")==0)return "SETUP ARMADO - AGUARDANDO VELA DE REJEICAO";
   if(StringFind(codigo,"SETUP_ARMADO_GATILHO")==0)   return "GATILHO PRESENTE - PROCESSANDO";
   if(StringFind(codigo,"SETUP_ARMADO_TENDENCIA")==0) return "SETUP ARMADO, MAS TENDENCIA MUDOU";
   if(StringFind(codigo,"SEM_PADRAO")==0)             return "SEM VELA DE REJEICAO";
   if(StringFind(codigo,"SEM_TENDENCIA")==0)          return "TENDENCIA INDEFINIDA NO TF MAIOR";
   if(StringFind(codigo,"VOLATILIDADE_BAIXA")==0)     return "VOLATILIDADE BAIXA DEMAIS";
   if(StringFind(codigo,"VOLATILIDADE_EXTREMA")==0)   return "VOLATILIDADE EXTREMA - FORA DO PADRAO";
   if(StringFind(codigo,"COOLDOWN")==0)               return "COOLDOWN APOS ULTIMA OPERACAO";
   if(StringFind(codigo,"PERDAS_CONSECUTIVAS")==0)    return "KILL-SWITCH - PERDAS CONSECUTIVAS";
   if(codigo=="META_DIARIA_ATINGIDA")                 return "META DIARIA ATINGIDA - DIA ENCERRADO";
   if(codigo=="LIMITE_PERDA_DIARIA_ATINGIDO")         return "LIMITE DE PERDA DIARIA - DIA ENCERRADO";
   if(codigo=="LIMITE_OPERACOES_DIA")                 return "LIMITE DE OPERACOES DO DIA";
   if(codigo=="FORA_DA_JANELA_DE_OPERACAO")           return "FORA DA JANELA DE OPERACAO";
   if(codigo=="POSICAO_ABERTA_EM_GESTAO")             return "POSICAO ABERTA - EM GESTAO";
   if(codigo=="SINAL_DE_COMPRA_VALIDO")               return "SINAL DE COMPRA VALIDO";
   if(codigo=="SINAL_DE_VENDA_VALIDO")                return "SINAL DE VENDA VALIDO";
   if(codigo=="TRADING_DESABILITADO")                 return "TRADING DESABILITADO NO TERMINAL";
   if(StringFind(codigo,"HISTORICO")>=0)              return "HISTORICO INSUFICIENTE - CARREGANDO";
   if(StringFind(codigo,"SERIES")>=0)                 return "SINCRONIZANDO DADOS";
   return codigo;
  }

//====================================================================
//                        16. PAINEL - LAYOUT
//====================================================================
void DesenharPainel()
  {
   if(!InpMostrarPainel) return;

   int X=InpPainelX, Y=InpPainelY, W=PANEL_W;
   int L=X+16;                 // margem esquerda do conteudo
   int R=X+W-16;               // margem direita
   int wDir=W-32;              // largura util para valores alinhados

   int nivel=1;
   string codigo=AvaliarEstado(gSnap,nivel);
   gMotivoBloqueio=codigo;
   gNivelStatus=nivel;

   //================== MODO RECOLHIDO ================================
   if(gPainelRecolhido)
     {
      PainelRect("BG",X,Y,W,96,CLR_BG,CLR_LINE);
      PainelRect("HD",X,Y,W,34,CLR_CARD_ALT,CLR_CARD_ALT);
      PainelTexto("T1","PRICE ACTION V2.10",L,Y+10,10,CLR_TXT,FONT_UI_B,ANCHOR_LEFT_UPPER);
      PainelTexto("T2",_Symbol+"  "+StringSubstr(EnumToString(_Period),7),
                  R-30,Y+12,8,CLR_ACCENT,FONT_MONO,ANCHOR_RIGHT_UPPER);
      PainelBotao("BTN_TOGGLE","+",X+W-40,Y+7,26,22,11,CLR_TXT,CLR_ACCENT,CLR_CARD);

      PainelRect("ST",X+8,Y+40,W-16,24,CLR_CARD,CLR_LINE);
      PainelTexto("STV",MotivoAmigavel(codigo),L,Y+47,8,CorNivel(nivel),FONT_UI_B,ANCHOR_LEFT_UPPER);

      PainelLinha("R_DIA","LIQUIDO DO DIA",Money(gDia.liquido),L,Y+72,wDir,CorPL(gDia.liquido));
      ChartRedraw(0);
      return;
     }

   //================== MODO COMPLETO =================================
   int H=628;
   PainelRect("BG",X,Y,W,H,CLR_BG,CLR_LINE);

   //--- cabecalho -----------------------------------------------------
   PainelRect("HD",X,Y,W,40,CLR_CARD_ALT,CLR_CARD_ALT);
   PainelRect("HD_AC",X,Y,3,40,CLR_ACCENT,CLR_ACCENT);
   PainelTexto("T1","PRICE ACTION V2.10",L,Y+8,11,CLR_TXT,FONT_UI_B,ANCHOR_LEFT_UPPER);
   PainelTexto("T2",_Symbol+"  "+StringSubstr(EnumToString(_Period),7)+
                    "  >  "+StringSubstr(EnumToString(InpTFTendencia),7),
               L,Y+24,7,CLR_MUTED,FONT_MONO,ANCHOR_LEFT_UPPER);
   PainelBotao("BTN_TOGGLE","-",X+W-40,Y+9,26,22,11,CLR_TXT,CLR_ACCENT,CLR_CARD);

   int y=Y+48;

   //--- STATUS --------------------------------------------------------
   PainelRect("ST",X+8,y,W-16,42,CLR_CARD,CLR_LINE);
   PainelRect("ST_AC",X+8,y,3,42,CorNivel(nivel),CorNivel(nivel));
   PainelTexto("ST_L","ESTADO DO MOTOR",L,y+6,7,CLR_MUTED,FONT_UI,ANCHOR_LEFT_UPPER);
   PainelTexto("ST_V",MotivoAmigavel(codigo),L,y+19,9,CorNivel(nivel),FONT_UI_B,ANCHOR_LEFT_UPPER);
   y+=50;

   //--- MERCADO (reavaliado a cada InpPainelRefreshSeg segundos) -------
   PainelTitulo("H_MK","LEITURA DE MERCADO   [ATUALIZA A CADA "+
                IntegerToString(InpPainelRefreshSeg)+"s]",L,y);
   y+=14;
   PainelRect("MK",X+8,y,W-16,104,CLR_CARD,CLR_LINE);
   y+=8;

   string txtTend="INDEFINIDA";
   color  clrTend=CLR_MUTED;
   if(gSnap.direcaoTendencia>0) { txtTend="ALTA";  clrTend=CLR_UP;   }
   if(gSnap.direcaoTendencia<0) { txtTend="BAIXA"; clrTend=CLR_DOWN; }

   PainelLinha("MK1","TENDENCIA TF MAIOR",
               StringFormat("%s  (incl %.2f ATR)",txtTend,gSnap.inclinacaoATR),
               L,y,wDir,clrTend);
   y+=17;

   color clrER=(gSnap.er>=InpERMinimo ? CLR_UP : CLR_WARN);
   PainelLinha("MK2","DIRECIONALIDADE (ER)",
               StringFormat("%.3f  / min %.2f",gSnap.er,InpERMinimo),L,y,wDir,clrER);
   y+=15;
   PainelBarra("MK2B",L,y,wDir,4,gSnap.er*100.0,clrER);
   y+=12;

   color clrVol=CLR_UP;
   if((InpATRMinimoRatio>0.0 && gSnap.atrRatio<InpATRMinimoRatio) ||
      (InpATRMaximoRatio>0.0 && gSnap.atrRatio>InpATRMaximoRatio)) clrVol=CLR_WARN;
   PainelLinha("MK3","VOLATILIDADE (ATR)",
               StringFormat("%.2fx normal  |  %s",gSnap.atrRatio,
                            DoubleToString(gSnap.atr,gSym.digits)),
               L,y,wDir,clrVol);
   y+=17;

   // Reconstroi EXATAMENTE a mesma distancia de stop que AbrirPosicao
   // usaria agora. Se o painel medisse outra coisa, ele estaria mentindo
   // sobre o filtro que de fato bloqueia a entrada.
   double spPct=0.0;
   if(gSnap.atr>0.0)
     {
      int dirRef=(gSnap.direcaoTendencia!=0 ? gSnap.direcaoTendencia : 1);
      double stopRef=CalcularStopEstrutural(dirRef,gSnap.atr,gSnap.extremoSetup);
      double refPreco=iClose(_Symbol,_Period,0);
      double dRef=MathAbs(refPreco-stopRef);
      if(stopRef>0.0 && refPreco>0.0 && dRef>0.0)
         spPct=(gSnap.spreadPreco/dRef)*100.0;
     }
   color clrSp=(spPct<=InpSpreadMaxPctStop ? CLR_UP : CLR_DOWN);
   PainelLinha("MK4","SPREAD vs STOP EST.",
               StringFormat("%.1f%%  / max %.0f%%",spPct,InpSpreadMaxPctStop),
               L,y,wDir,clrSp);
   y+=17;

   PainelLinha("MK5","DIST. ATE ZONA VALOR",
               StringFormat("%.2f ATR  / zona %.2f",gSnap.distZonaATR,InpZonaPullbackATR),
               L,y,wDir,(gSnap.tocouZona?CLR_UP:CLR_MUTED));
   y+=24;

   //--- POSICAO --------------------------------------------------------
   PainelTitulo("H_PO","POSICAO",L,y);
   y+=14;
   PainelRect("PO",X+8,y,W-16,106,CLR_CARD,CLR_LINE);
   y+=8;

   ulong tk=TicketDoEA();
   if(tk!=0 && PositionSelectByTicket(tk))
     {
      ENUM_POSITION_TYPE pt=(ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE);
      double pEnt=PositionGetDouble(POSITION_PRICE_OPEN);
      double pSL =PositionGetDouble(POSITION_SL);
      double pTP =PositionGetDouble(POSITION_TP);
      double pVol=PositionGetDouble(POSITION_VOLUME);
      double pl  =LucroAbertoLiquido();

      PainelLinha("PO1","DIRECAO / VOLUME",
                  StringFormat("%s  %.2f",(pt==POSITION_TYPE_BUY?"COMPRA":"VENDA"),pVol),
                  L,y,wDir,(pt==POSITION_TYPE_BUY?CLR_UP:CLR_DOWN));
      y+=17;
      PainelLinha("PO2","ENTRADA / SL / TP",
                  StringFormat("%s | %s | %s",
                               DoubleToString(pEnt,gSym.digits),
                               (pSL>0.0?DoubleToString(pSL,gSym.digits):"--"),
                               (pTP>0.0?DoubleToString(pTP,gSym.digits):"LIVRE")),
                  L,y,wDir,CLR_TXT);
      y+=17;
      PainelLinha("PO3","RESULTADO ABERTO",Money(pl),L,y,wDir,CorPL(pl));
      y+=17;

      string modo="ALVO FIXO";
      color  clrModo=CLR_MUTED;
      if(gTrailingAtivo)
        { modo=(gTPRemovido?"TRAILING LIVRE - SEM TETO":"TRAILING ATIVO"); clrModo=CLR_ACCENT; }
      PainelLinha("PO4","MODO DE SAIDA",modo,L,y,wDir,clrModo);
      y+=17;

      double pctAlvo=0.0;
      if(InpAlvoMoney>0.0) pctAlvo=pl/InpAlvoMoney*100.0;
      PainelBarra("PO5",L,y,wDir,4,pctAlvo,(pl>=0.0?CLR_UP:CLR_DOWN));
      y+=16;
     }
   else
     {
      double lotePrev=0.0,riscoPrev=0.0,distPrev=0.0;
      string avisoPrev="";
      PreverOperacao(gSnap.direcaoTendencia,gSnap,lotePrev,riscoPrev,distPrev,avisoPrev);

      PainelLinha("PO1","MODO DE VOLUME",NomeModoLote(),L,y,wDir,CLR_ACCENT);
      y+=17;
      PainelLinha("PO2","LOTE PREVISTO",
                  (lotePrev>0.0?StringFormat("%.2f",lotePrev):"--"),
                  L,y,wDir,(lotePrev>0.0?CLR_TXT:CLR_DOWN));
      y+=17;
      PainelLinha("PO3","RISCO / ALVO / R:R",
                  StringFormat("%.2f  /  %.2f  /  %.2f",riscoPrev,InpAlvoMoney,
                               (riscoPrev>0.0?InpAlvoMoney/riscoPrev:0.0)),
                  L,y,wDir,(riscoPrev>0.0?CLR_TXT:CLR_MUTED));
      y+=17;
      PainelLinha("PO4","DISTANCIA DO STOP",
                  (distPrev>0.0?DoubleToString(distPrev,gSym.digits):"--"),
                  L,y,wDir,CLR_MUTED);
      y+=16;
      if(avisoPrev!="")
         PainelTexto("PO5",avisoPrev,L,y,7,CLR_WARN,FONT_UI_B,ANCHOR_LEFT_UPPER);
      else
         PainelTexto("PO5","SEM POSICAO ABERTA",L,y,7,CLR_MUTED,FONT_UI,ANCHOR_LEFT_UPPER);
      y+=16;
     }

   //--- RESULTADO DO DIA ------------------------------------------------
   PainelTitulo("H_DI","RESULTADO DO DIA   [LIQUIDO]",L,y);
   y+=14;
   PainelRect("DI",X+8,y,W-16,92,CLR_CARD,CLR_LINE);
   y+=8;

   PainelLinha("DI1","LIQUIDO (c/ custos)",Money(gDia.liquido),L,y,wDir,CorPL(gDia.liquido));
   y+=17;
   PainelLinha("DI2","BRUTO / CUSTOS",
               StringFormat("%s  /  %s",Money(gDia.bruto),Money(gDia.custos)),
               L,y,wDir,CLR_MUTED);
   y+=17;

   // Barra dupla: progresso ate a meta OU consumo do limite de perda.
   if(gDia.liquido>=0.0 && InpMetaGanhoDiaMoney>0.0)
     {
      double pct=gDia.liquido/InpMetaGanhoDiaMoney*100.0;
      PainelLinha("DI3","META DE GANHO",
                  StringFormat("%.0f%%  de %.2f",pct,InpMetaGanhoDiaMoney),L,y,wDir,CLR_UP);
      y+=15;
      PainelBarra("DI3B",L,y,wDir,5,pct,CLR_UP);
     }
   else
      if(InpLimitePerdaDiaMoney>0.0)
        {
         double pct=MathAbs(gDia.liquido)/MathAbs(InpLimitePerdaDiaMoney)*100.0;
         PainelLinha("DI3","LIMITE DE PERDA",
                     StringFormat("%.0f%%  de %.2f",pct,InpLimitePerdaDiaMoney),L,y,wDir,CLR_DOWN);
         y+=15;
         PainelBarra("DI3B",L,y,wDir,5,pct,CLR_DOWN);
        }
      else
        {
         PainelLinha("DI3","TRAVAS DIARIAS","DESATIVADAS",L,y,wDir,CLR_MUTED);
         y+=15;
         PainelBarra("DI3B",L,y,wDir,5,0.0,CLR_MUTED);
        }
   y+=14;

   PainelLinha("DI4","ENTRADAS / SEQ. PERDAS",
               StringFormat("%d de %d   |   %d",gDia.trades,InpMaxOperacoesDia,gDia.perdasSeguidas),
               L,y,wDir,CLR_TXT);
   y+=24;

   //--- QUALIDADE (a parte "inteligente" da assertividade) --------------
   PainelTitulo("H_QA","QUALIDADE ESTATISTICA",L,y);
   y+=14;
   PainelRect("QA",X+8,y,W-16,102,CLR_CARD,CLR_LINE);
   y+=8;

   double acerto=TaxaAcerto();
   double pay   =Payoff();
   double payMin=PayoffMinimoNecessario();
   double expct =Expectancia();

   PainelLinha("QA1","ASSERTIVIDADE",
               StringFormat("%.1f%%   (%dV / %dP)",acerto,gDia.wins,gDia.losses),
               L,y,wDir,(acerto>=50.0?CLR_UP:CLR_WARN));
   y+=17;

   PainelLinha("QA2","GANHO / PERDA MEDIA",
               StringFormat("%.2f  /  %.2f",GanhoMedio(),PerdaMedia()),
               L,y,wDir,CLR_TXT);
   y+=17;

   // O par (payoff, payoff minimo) e o que explica o paradoxo:
   // payoff abaixo do minimo => expectancia negativa mesmo com
   // assertividade alta.
   PainelLinha("QA3","PAYOFF / MINIMO EXIG.",
               StringFormat("%.2f  /  %.2f",pay,payMin),
               L,y,wDir,(pay>=payMin && payMin>0.0 ? CLR_UP : CLR_DOWN));
   y+=17;

   PainelLinha("QA4","EXPECTANCIA / P.FACTOR",
               StringFormat("%s  /  %.2f",Money(expct),ProfitFactor()),
               L,y,wDir,CorPL(expct));
   y+=18;

   color clrDiag=CLR_MUTED;
   string diag=DiagnosticoQualidade(clrDiag);
   PainelTexto("QA5",diag,L,y,7,clrDiag,FONT_UI_B,ANCHOR_LEFT_UPPER);
   y+=26;

   //--- RELOGIO ---------------------------------------------------------
   datetime srv=HoraServidor();
   datetime loc=TimeLocal();
   PainelTexto("CLK_S","CORRETORA",L,y+1,7,CLR_MUTED,FONT_UI,ANCHOR_LEFT_UPPER);
   PainelTexto("CLK_SV",TimeToString(srv,TIME_MINUTES|TIME_SECONDS),
               L+72,y,8,CLR_TXT,FONT_MONO,ANCHOR_LEFT_UPPER);
   PainelTexto("CLK_L","LOCAL",L+150,y+1,7,CLR_MUTED,FONT_UI,ANCHOR_LEFT_UPPER);
   PainelTexto("CLK_LV",TimeToString(loc,TIME_MINUTES|TIME_SECONDS),
               L+190,y,8,CLR_ACCENT,FONT_MONO,ANCHOR_LEFT_UPPER);
   PainelTexto("CLK_EQ",StringFormat("EQ %.2f",AccountInfoDouble(ACCOUNT_EQUITY)),
               R,y+1,7,CLR_MUTED,FONT_MONO,ANCHOR_RIGHT_UPPER);
   y+=22;

   //--- BOTOES ------------------------------------------------------------
   int bw=(W-16-8)/2;
   PainelBotao("BTN_CSV","EXPORTAR CSV",X+8,y,bw,26,8,CLR_TXT,CLR_ACCENT,CLR_ACCENT_DK);
   PainelBotao("BTN_CACHE","LIMPAR CACHE",X+8+bw+8,y,bw,26,8,CLR_TXT,CLR_LINE,CLR_CARD_ALT);

   ChartRedraw(0);
  }

//====================================================================
//                        17. EVENTOS DO MT5
//====================================================================
int OnInit()
  {
   if(!B3_IsAllowedSymbol(InpAllowedSymbols))
     { Print(EA_TAG," | INIT_FALHOU | SYMBOL_NOT_ALLOWED | ",_Symbol," | allowed=",InpAllowedSymbols); return INIT_FAILED; }
   if(InpContratos<1 || InpContratosMax<1)
     { Print(EA_TAG," | INIT_FALHOU | InpContratos e InpContratosMax devem ser >= 1"); return INIT_PARAMETERS_INCORRECT; }
   if(SymbolInfoDouble(_Symbol,SYMBOL_TRADE_TICK_SIZE)<=0.0)
     { Print(EA_TAG," | INIT_FALHOU | INVALID_TICK_SIZE"); return INIT_FAILED; }
   if(!InpUsarStopLoss)
      Print(EA_TAG," | AVISO | Sem stop loss: risco aberto (exposicao, gap, margem). Stop estrutural = invalidacao, nao ordem. ",
            "Perda diaria R$ ",DoubleToString(InpLimitePerdaDiaMoney,2)," | contratos=",InpContratos);
   //--- validacao de parametros ---------------------------------------
   if(InpRiscoMoney<=0.0)
     { Print(EA_TAG," | INIT_FALHOU | InpRiscoMoney deve ser > 0"); return INIT_PARAMETERS_INCORRECT; }
   if(InpModoLote!=MODO_RISCO_DEFINE_LOTE && InpLoteFixo<=0.0)
     {
      Print(EA_TAG," | INIT_FALHOU | InpLoteFixo deve ser > 0 nos modos de lote fixo.");
      return INIT_PARAMETERS_INCORRECT;
     }
   if(InpLoteMaximo<=0.0)
     { Print(EA_TAG," | INIT_FALHOU | InpLoteMaximo deve ser > 0"); return INIT_PARAMETERS_INCORRECT; }
   if(InpPeriodoMM<2)
     { Print(EA_TAG," | INIT_FALHOU | InpPeriodoMM invalido");       return INIT_PARAMETERS_INCORRECT; }
   if(InpPeriodoATR<2)
     { Print(EA_TAG," | INIT_FALHOU | InpPeriodoATR invalido");      return INIT_PARAMETERS_INCORRECT; }
   if(InpPeriodoER<2)
     { Print(EA_TAG," | INIT_FALHOU | InpPeriodoER invalido");       return INIT_PARAMETERS_INCORRECT; }
   if(InpJanelaSetupVelas<1 || InpJanelaSetupVelas>20)
     { Print(EA_TAG," | INIT_FALHOU | InpJanelaSetupVelas deve estar entre 1 e 20"); return INIT_PARAMETERS_INCORRECT; }

   if(InpUsarFiltroHorario)
     {
      if(InpHoraInicio<0 || InpHoraInicio>23 || InpHoraFim<0 || InpHoraFim>23 ||
         InpMinutoInicio<0 || InpMinutoInicio>59 || InpMinutoFim<0 || InpMinutoFim>59 ||
         InpMinutosAntesFimSemNovas<0)
        {
         Print(EA_TAG," | INIT_FALHOU | Janela de horario invalida");
         return INIT_PARAMETERS_INCORRECT;
        }

      int iniMin=InpHoraInicio*60+InpMinutoInicio;
      int fimMin=InpHoraFim*60+InpMinutoFim;
      int duracao=(fimMin>=iniMin ? fimMin-iniMin : (1440-iniMin)+fimMin);
      if(duracao<=0 || InpMinutosAntesFimSemNovas>=duracao)
        {
         Print(EA_TAG," | INIT_FALHOU | Buffer sem novas entradas consome toda a janela. Duracao=",
               duracao," Buffer=",InpMinutosAntesFimSemNovas);
         return INIT_PARAMETERS_INCORRECT;
        }
     }

   if(InpSombraMinRatio<=0.0 || InpSombraMinRatio>=1.0)
     { Print(EA_TAG," | INIT_FALHOU | InpSombraMinRatio fora de 0..1"); return INIT_PARAMETERS_INCORRECT; }
   if(InpAlvoMoney<0.0)
     { Print(EA_TAG," | INIT_FALHOU | InpAlvoMoney nao pode ser negativo"); return INIT_PARAMETERS_INCORRECT; }
   if(InpTrailingDistMoney>0.0 && InpTrailingStartMoney>0.0 &&
      InpTrailingDistMoney>=InpTrailingStartMoney)
      Print(EA_TAG," | INIT_AVISO | TrailingDist >= TrailingStart: o stop nascera abaixo da entrada.");

   if(!CarregarPerfilSimbolo())
     { Print(EA_TAG," | INIT_FALHOU | Perfil do simbolo invalido"); return INIT_FAILED; }

   gHandleMA=iMA(_Symbol,InpTFTendencia,InpPeriodoMM,0,MODE_EMA,PRICE_CLOSE);
   if(gHandleMA==INVALID_HANDLE)
     { Print(EA_TAG," | INIT_FALHOU | Handle MA. Erro=",GetLastError()); return INIT_FAILED; }

   gHandleATR=iATR(_Symbol,_Period,InpPeriodoATR);
   if(gHandleATR==INVALID_HANDLE)
     { Print(EA_TAG," | INIT_FALHOU | Handle ATR gatilho. Erro=",GetLastError()); return INIT_FAILED; }

   gHandleATRTF=iATR(_Symbol,InpTFTendencia,InpPeriodoATR);
   if(gHandleATRTF==INVALID_HANDLE)
     { Print(EA_TAG," | INIT_FALHOU | Handle ATR do TF maior. Erro=",GetLastError()); return INIT_FAILED; }

   gInicioDia=InicioDoDia(HoraServidor());
   gPainelRecolhido=InpPainelIniciarRecolhido;
   gPainelRedraw=true;
   ResetSetup();

   // Nao reconstruir um candidato a partir de uma vela fechada ANTES do
   // carregamento do EA. O primeiro armamento nasce somente na proxima
   // vela que fechar depois do OnInit.
   gUltimaBarraProc=iTime(_Symbol,_Period,1);

   RecalcularDia();

   int refresh=MathMax(1,InpPainelRefreshSeg);
   if(!EventSetTimer(refresh))
      Print(EA_TAG," | INIT_AVISO | EventSetTimer falhou. Erro=",GetLastError());

   AvaliarMercado(gSnap);
   DesenharPainel();

   Registrar("EA_INICIADO",
             StringFormat("%s_%s_TFMAIOR_%s_VERSAO_2.10_SETUP_JANELA_%d_LIQUIDO_DIA_%.2f_ENTRADAS_%d",
                          _Symbol,EnumToString(_Period),EnumToString(InpTFTendencia),
                          InpJanelaSetupVelas,gDia.liquido,gDia.trades));

   //--- AVISO DE FUSO -------------------------------------------------
   // A janela de operacao usa HORA DO SERVIDOR. Confundir com a hora
   // local e o jeito mais rapido de o EA nunca operar sem dar erro.
   // Este bloco imprime os dois relogios e diz, agora, se a janela
   // esta aberta ou fechada.
   datetime srvIni=HoraServidor();
   datetime locIni=TimeLocal();
   int deltaMin=(int)MathRound((double)((long)srvIni-(long)locIni)/60.0);

   Registrar("RELOGIOS",
             StringFormat("SERVIDOR_%s LOCAL_%s DELTA_%+dh JANELA_%02d:%02d-%02d:%02d_SERVIDOR",
                          TimeToString(srvIni,TIME_MINUTES),
                          TimeToString(locIni,TIME_MINUTES),
                          deltaMin/60,
                          InpHoraInicio,InpMinutoInicio,InpHoraFim,InpMinutoFim));

   if(InpUsarFiltroHorario && !DentroDaJanela(true))
      Registrar("ATENCAO_JANELA_FECHADA",
                StringFormat("AGORA_SAO_%s_NO_SERVIDOR - O EA NAO ABRIRA POSICAO ATE %02d:%02d",
                             TimeToString(srvIni,TIME_MINUTES),InpHoraInicio,InpMinutoInicio));

   return INIT_SUCCEEDED;
  }

void OnDeinit(const int reason)
  {
   EventKillTimer();

   if(gHandleMA!=INVALID_HANDLE)  { IndicatorRelease(gHandleMA);  gHandleMA=INVALID_HANDLE;  }
   if(gHandleATR!=INVALID_HANDLE)   { IndicatorRelease(gHandleATR);   gHandleATR=INVALID_HANDLE;   }
   if(gHandleATRTF!=INVALID_HANDLE) { IndicatorRelease(gHandleATRTF); gHandleATRTF=INVALID_HANDLE; }

   ObjectsDeleteAll(0,PFX);
   ChartRedraw(0);

   Print(EA_TAG," | EA_ENCERRADO | reason=",reason);
  }

//--------------------------------------------------------------------
// Virada do dia: zera travas e recalcula a estatistica direto do
// historico da corretora (nao de um contador em memoria, que se perde
// em qualquer reinicializacao).
//--------------------------------------------------------------------
void VerificarViradaDoDia()
  {
   datetime hoje=InicioDoDia(HoraServidor());
   if(hoje==gInicioDia) return;

   gInicioDia=hoje;
   gTravaMetaAtiva=false;
   gTravaPerdaAtiva=false;
   gUltimoFechamento=0;
   CancelarSetup("VIRADA_DO_DIA");
   RecalcularDia();

   Registrar("VIRADA_DO_DIA",StringFormat("ENTRADAS_%d_LIQUIDO_%.2f",gDia.trades,gDia.liquido));
  }

void OnTick()
  {
   if(LZEod_Tick(InpMagicNumber, InpMagicNumber, InpSlippagePontos)) return;   // fechamento do dia (B3)
   LZV_Manage(InpMagicNumber, InpSlippagePontos);   // TP/SL virtuais (bid/ask)
   VerificarViradaDoDia();

   // Gestao roda a cada tick: trailing e breakeven precisam responder
   // ao mercado, nao ao relogio.
   GerenciarPosicao();

   if(TemPosicao()) return;

   AvaliarMercado(gSnap);
   AvaliarTravasDiarias();
   RegistrarDiagnosticoSeMudou(gSnap);
   ProcessarVelaFechada();
  }

//--------------------------------------------------------------------
// O TIMER e o que faz o painel "ler outra coisa daqui a 5 ou 20
// segundos" sem esperar vela fechar. Ele reavalia TODO o snapshot -
// ER, ATR, spread, distancia ate a zona - e redesenha.
// Tambem funciona como rede de seguranca da gestao em periodos sem
// tick (fim de semana, baixa liquidez).
//--------------------------------------------------------------------
void OnTimer()
  {
   VerificarViradaDoDia();
   GerenciarPosicao();

   datetime agora=HoraServidor();
   if(agora-gUltimoRefresh < MathMax(1,InpPainelRefreshSeg) && !gPainelRedraw) return;
   gUltimoRefresh=agora;
   gPainelRedraw=false;

   AvaliarMercado(gSnap);

   // RecalcularDia() varre o historico: caro para rodar a cada 3s.
   // O recalculo preciso ja acontece em OnTradeTransaction a cada deal;
   // aqui e apenas uma rede de seguranca periodica.
   if(agora-gUltimoRecalcDia>=30)
     {
      gUltimoRecalcDia=agora;
      RecalcularDia();
     }

   AvaliarTravasDiarias();
   RegistrarDiagnosticoSeMudou(gSnap);
   DesenharPainel();
  }

//--------------------------------------------------------------------
// Fecha o ciclo: quando um deal de SAIDA e registrado, recalcula o dia
// na hora e marca o inicio do cooldown. Sem isso, meta e limite diario
// so seriam vistos no proximo refresh.
//--------------------------------------------------------------------
void OnTradeTransaction(const MqlTradeTransaction &trans,
                        const MqlTradeRequest    &request,
                        const MqlTradeResult     &result)
  {
   if(trans.type!=TRADE_TRANSACTION_DEAL_ADD) return;
   if(trans.symbol!=_Symbol) return;

   RecalcularDia();

   if(!HistoryDealSelect(trans.deal)) return;
   if(HistoryDealGetInteger(trans.deal,DEAL_MAGIC)!=InpMagicNumber) return;

   long entry=HistoryDealGetInteger(trans.deal,DEAL_ENTRY);
   if(entry==DEAL_ENTRY_OUT || entry==DEAL_ENTRY_INOUT || entry==DEAL_ENTRY_OUT_BY)
     {
      gUltimoFechamento=HoraServidor();
      gTrailingAtivo=false;
      gTPRemovido=false;

      double liq=HistoryDealGetDouble(trans.deal,DEAL_PROFIT)+
                 HistoryDealGetDouble(trans.deal,DEAL_SWAP)+
                 HistoryDealGetDouble(trans.deal,DEAL_COMMISSION);

      Registrar("OPERACAO_FECHADA",
                StringFormat("RESULTADO_%.2f_LIQUIDO_DIA_%.2f",liq,gDia.liquido));

      string trava=AvaliarTravasDiarias();
      if(trava=="META_DIARIA_ATINGIDA" || trava=="LIMITE_PERDA_DIARIA_ATINGIDO")
         Registrar("TRAVA_DIARIA_ACIONADA",trava);
     }

   gPainelRedraw=true;
  }

//--------------------------------------------------------------------
// Interacao do painel. OBJ_BUTTON fica com OBJPROP_STATE=true depois
// do clique; precisa ser resetado ou o botao fica "afundado".
//--------------------------------------------------------------------
void OnChartEvent(const int id,const long &lparam,const double &dparam,const string &sparam)
  {
   if(id!=CHARTEVENT_OBJECT_CLICK) return;

   if(sparam==PFX+"BTN_TOGGLE")
     {
      ObjectSetInteger(0,sparam,OBJPROP_STATE,false);
      gPainelRecolhido=!gPainelRecolhido;
      ObjectsDeleteAll(0,PFX);
      gPainelRedraw=true;
      DesenharPainel();
      return;
     }

   if(sparam==PFX+"BTN_CSV")
     {
      ObjectSetInteger(0,sparam,OBJPROP_STATE,false);
      bool ok=ExportarCSV();
      PainelTexto("TOAST",(ok?"CSV SALVO EM MQL5/Files/"+InpArquivoCSV:"FALHA AO SALVAR CSV"),
                  InpPainelX+16,InpPainelY+(gPainelRecolhido?100:636),7,
                  (ok?CLR_UP:CLR_DOWN),
                  FONT_UI_B,ANCHOR_LEFT_UPPER);
      ChartRedraw(0);
      return;
     }

   if(sparam==PFX+"BTN_CACHE")
     {
      ObjectSetInteger(0,sparam,OBJPROP_STATE,false);
      LimparCachePainel();
      DesenharPainel();
      return;
     }
  }
//+------------------------------------------------------------------+
