//+------------------------------------------------------------------+
//| IRC_HFT_WDO.mq5 - Impulse Reversal & Continuation (mini-dolar)    |
//| Scalper de microestrutura por ticks: Fade na exaustao de um       |
//| impulso + Continuation a favor do impulso original apos           |
//| confirmacao de microestrutura. Sem TP fixo; SL OFF por padrao.    |
//| Especificacao: ESPECIFICACAO_IRC_HFT_WIN_WDO v1.0 (14/11/2026).   |
//| ESTRATEGIA NAO COMPROVADA. Usar Strategy Tester e conta demo.     |
//| LZ Trading                                                        |
//+------------------------------------------------------------------+
#property copyright   "LZ Trading"
#property version     "1.00"
#property description "IRC HFT WDO - Fade da exaustao + Continuation. SL OFF por padrao; InpEnableTrading=false por padrao."

//--- perfil WDO: sementes experimentais (secao 13.3), nao parametros otimizados
#define IRC_ASSET              "WDO"
#define IRC_D_MAGIC            7140201
#define IRC_D_DEVIATION        2
#define IRC_D_EXP_TICK_SIZE    0.5       // 0,50 na cotacao
#define IRC_D_EXP_TICK_VALUE   5.0       // USD 10 mil x 0,50/1000 = R$ 5,00 por tick por contrato
#define IRC_D_IMP_WINDOW_MS    700
#define IRC_D_BASE_WINDOW_MS   7000
#define IRC_D_MIN_DISP         5.0
#define IRC_D_MIN_PATH         6.0
#define IRC_D_MIN_VEL          7.0
#define IRC_D_MIN_REL_VEL      1.8
#define IRC_D_MIN_BASE_VEL     1.5
#define IRC_D_MIN_EFF          0.70
#define IRC_D_MIN_TICKS        4
#define IRC_D_MAX_IMPULSE      30.0      // 15,0 na cotacao: acima disso trata como noticia
#define IRC_D_PAUSE_MIN        200
#define IRC_D_PAUSE_MAX        1800
#define IRC_D_MIN_RETR         1.0
#define IRC_D_MIN_CRATIO       0.60
#define IRC_D_MIN_CEVENTS      2
#define IRC_D_MIN_CVEL         1.5
#define IRC_D_MAX_EXT          2.0
#define IRC_D_CONT_WINDOW      2500
#define IRC_D_PIVOT_CONF       1.0
#define IRC_D_MICRO_RETR       1.0
#define IRC_D_BREAKOUT         1.0
#define IRC_D_CONT_VEL         5.0
#define IRC_D_MAX_SPREAD       2.0
#define IRC_D_COOLDOWN         300
#define IRC_D_TRAIL_ACT        2.0
#define IRC_D_GIVEBACK         1.0
#define IRC_D_STALL_MS         300
#define IRC_D_MIN_PROFIT       1.0
#define IRC_D_STRONG_CRATIO    0.70
#define IRC_D_COMMISSION       0.0       // corretagem por lado (conferir na corretora)
#define IRC_D_OTHER_RT         1.20      // emolumentos/taxas ida e volta (estimativa a confirmar)
#define IRC_D_SLIP_SIDE        0.0
#define IRC_D_DAILY_LOSS       300.0

#include <IRC_HFT/IRC_Config.mqh>
#include <LZ/LZB3Eod.mqh>
#include <IRC_HFT/IRC_Main.mqh>

int  OnInit()                       { return IRC_Init(); }
void OnDeinit(const int reason)     { IRC_Deinit(reason); }
void OnTick()                       { IRC_Tick(); }
void OnTimer()                      { IRC_Timer(); }
void OnBookEvent(const string &symbol) { IRC_Book(symbol); }
double OnTester()                   { return IRC_OnTester(); }
void OnTradeTransaction(const MqlTradeTransaction &trans, const MqlTradeRequest &request, const MqlTradeResult &result)
  {
   IRC_Trans(trans, request, result);
  }
void OnChartEvent(const int id, const long &lparam, const double &dparam, const string &sparam)
  {
   PN_Chart(id, sparam);   // botoes do painel LZ (pausar / fechar tudo)
  }
