"""Gera Meridian_B3_HFT.mq5 (v2.00) reaproveitando a infraestrutura do Meridian_B3.mq5 (execucao, posicao, risco, telemetria)
e trocando sinal e saida por um motor HFT (impulso de ticks -> lucro rapido -> sai)."""
import os, re, sys
HERE = os.path.dirname(os.path.abspath(__file__))
V1 = os.path.join(HERE, "..", "..", "MQL5", "Experts", "Meridian_B3", "Meridian_B3.mq5")
OUT = os.path.join(HERE, "..", "..", "MQL5", "Experts", "Meridian_B3", "Meridian_B3_HFT.mq5")
s = open(V1, encoding="utf-8").read()


def cut(a, b):
    i = s.index(a); j = s.index(b, i)
    return s[i:j]

BAN = "//+------------------------------------------------------------------+\n"
A = cut(BAN + "//| Estruturas", BAN + "//| Market Data Engine")
RISK = cut(BAN + "//| Risk Management", BAN + "//| Exit Engine")
DAYSTATS = cut("void DayStatsRebuild()", "void DayRoll(")
PANELH = cut("bool PanelOn()", "void PanelUpdate()")

A = A.replace("mod,dir,price,upper,lower,vwap,width_pts,excess,s_break,s_struct,s_eff,s_micro,s_vol,penalty,score,threshold,regime,vol_ratio,er_session,",
              "mod,dir,price,impulse_pts,pullback_pct,trend_dir,thr_pts,er_window,s_impulse,s_trend,s_er,s_tape,s_accel,penalty,score,threshold,trend,trend_er,accel,")
assert "impulse_pts" in A
# espera de reentrada do v1 nao se aplica (HFT usa cooldown em ms)
RISK = RISK.replace("   g_next_entry = TimeCurrent() + InpReentryCooldownMin * 60;\n", "   g_cool_until_msc = g_tick.time_msc + InpCooldownMs;\n")
assert "g_cool_until_msc" in RISK

HEAD = r'''//+------------------------------------------------------------------+
//|                                              Meridian_B3_HFT.mq5 |
//|   MERIDIAN B3 HFT - Tick Impulse Scalper (lucro rapido e sai)    |
//|   LZ Trading                                                     |
//+------------------------------------------------------------------+
//  HFT: entra no impulso de ticks confirmado (deslocamento, eficiencia,
//  agressao e aceleracao) e sai em segundos: alvo, recuo do pico, corte
//  por falta de continuidade ou tempo maximo. Nao carrega posicao.
//  Sem martingale, sem grade, sem escada, sem recovery.
//  Todas as saidas sao executadas pelo EA (virtuais), a mercado.
//  Dependencia unica: <Trade\Trade.mqh> (biblioteca padrao do MT5).
//+------------------------------------------------------------------+
#property copyright   "LZ Trading - MERIDIAN B3 HFT"
#property version     "2.01"
#property description "MERIDIAN B3 HFT v2.01 - scalper de impulso de ticks: lucro rapido e sai."
#property description "Saidas: alvo, recuo do pico, sem continuidade, tempo maximo. Nao carrega posicao."
#property description "Sem martingale/grade/escada/recovery. Stop Loss implementado e DESLIGADO por padrao."
#property description "Nao ha garantia de lucro."

#include <Trade\Trade.mqh>

#define EA_NAME     "MERIDIAN B3 HFT"
#define EA_VERSION  "2.01"
#define TBUF        8192
#define MOD_MAX     1440
#define PFX         "MRH_"

enum ENUM_MRD_STATE { ST_INIT = 0, ST_READY, ST_PEND_OPEN, ST_IN_POS, ST_PEND_CLOSE, ST_BLOCKED };
enum ENUM_MRD_REGIME { RG_UNKNOWN = 0, RG_RANGE, RG_TREND, RG_HIGHVOL, RG_LOWVOL };
enum ENUM_LOT_MODE
{
   LOT_FIXED    = 0, // Contratos fixos
   LOT_RISK_PCT = 1  // Por risco: % do saldo ate o corte
};
enum ENUM_REJ
{
   REJ_SCORE = 0, REJ_SPREAD, REJ_WINDOW, REJ_MAXTRADES, REJ_DAYLOSS, REJ_DAYGOAL, REJ_CONSEC, REJ_DD,
   REJ_PROFILE, REJ_MICRO, REJ_DIR, REJ_COOLDOWN, REJ_MARGIN, REJ_TRADING, REJ_STRETCH, REJ_ABNORMAL,
   REJ_VWAP, REJ_BACKIN, REJ_EXTPOS, REJ_VOLUME, REJ_ORDER, REJ_N
};

input group "====== 01 | IDENTIFICACAO ======"
input long     InpMagic               = 4201;        // Magic number
input string   InpComment             = "MRH";       // Comentario das ordens

input group "====== 02 | SIMBOLO E TIMEFRAME ======"
input double   InpPointUnit           = 0.0;         // Tamanho de 1 ponto em preco (0 = SYMBOL_POINT; WIN = 1)

input group "====== 03 | ESTRATEGIA / SINAL (por tick) ======"
input bool     InpAllowBuy            = true;        // Permitir COMPRA
input bool     InpAllowSell           = true;        // Permitir VENDA
input double   InpImpulsePts          = 50.0;        // Impulso minimo na janela (pontos)
input int      InpFastMs              = 1000;        // Janela do impulso (ms)
input int      InpSlowMs              = 3000;        // Janela de contexto: aceleracao e agressao (ms)
input int      InpMinTicks            = 4;           // Ticks minimos na janela do impulso
input double   InpMaxPullbackPct      = 35.0;        // Recuo maximo dentro do impulso (% do impulso)
input double   InpMinER               = 0.15;        // Eficiencia minima do impulso: deslocamento/caminho (0-1)
input double   InpMinScore            = 55.0;        // Pontuacao minima da oportunidade (0-100)
input double   InpMaxImpulsePts       = 400.0;       // Impulso acima disso = esgotamento, nao persegue (pontos)

input group "====== 04 | FILTROS ======"
input int      InpMaxSpreadPts        = 10;          // Spread maximo para entrar (pontos)
input double   InpSpreadSpikeMult     = 3.0;         // Bloqueia se spread > N x a media recente
input int      InpMaxTickGapSec       = 20;          // Buraco de ticks acima disso = feed anormal (segundos)
input int      InpAfterGapQuietSec    = 15;          // Espera apos feed anormal (segundos)
input bool     InpTrendEnable         = true;        // Usar contexto de tendencia M1 (nao bloqueia, exige mais)
input int      InpTrendBars           = 10;          // Velas M1 fechadas na tendencia
input double   InpTrendMinER          = 0.35;        // Eficiencia minima para considerar tendencia (0-1)
input double   InpCTImpulseMult       = 1.5;         // Contra a tendencia exige impulso x N

input group "====== 05 | HORARIOS E SESSOES (hora do servidor) ======"
input int      InpFirstEntryHour      = 9;           // Primeira entrada: hora
input int      InpFirstEntryMin       = 5;           // Primeira entrada: minuto
input int      InpLastEntryHour       = 17;          // Ultima entrada: hora
input int      InpLastEntryMin        = 20;          // Ultima entrada: minuto
input bool     InpEodCloseEnable      = true;        // Fechar a posicao no fim do dia
input int      InpEodHour             = 17;          // Fechamento do dia: hora
input int      InpEodMin              = 30;          // Fechamento do dia: minuto

input group "====== 06 | EXECUCAO ======"
input int      InpDeviationPts        = 20;          // Desvio maximo da ordem a mercado (pontos do simbolo)
input int      InpRetries             = 1;           // Tentativas extras em recotacao/timeout
input int      InpConfirmTimeoutMs    = 5000;        // Tempo para confirmar a posicao (ms)
input int      InpOrderFailCoolSec    = 5;           // Pausa apos falha de ordem (segundos)
input int      InpCooldownMs          = 1000;        // Pausa entre operacoes (ms)
input int      InpMaxTradesPerCandle  = 3;           // Maximo de entradas por vela M1

input group "====== 07 | GESTAO DE RISCO ======"
input ENUM_LOT_MODE InpLotMode        = LOT_FIXED;   // Dimensionamento
input double   InpLots                = 1.0;         // Contratos fixos
input double   InpRiskPct             = 0.25;        // Modo risco: % do saldo ate o corte de emergencia
input double   InpMaxLots             = 5.0;         // Teto de contratos por operacao
input bool     InpUseTradeLossCap     = true;        // Emergencia: limite de perda por operacao (fecha a mercado)
input double   InpTradeLossCapMoney   = 30.0;        // Perda liquida maxima por operacao (moeda da conta)
input bool     InpUseEquityDDGuard    = true;        // Trava de drawdown desde o pico (bloqueia novas entradas)
input double   InpEquityDDPct         = 10.0;        // Drawdown do capital estimado que aciona a trava (%)
input int      InpMaxConsecLosses     = 0;           // Perdas seguidas que pausam o EA (0 = sem pausa)
input int      InpConsecPauseMin      = 15;          // Duracao da pausa por perdas seguidas (minutos)
input bool     InpCheckMargin         = true;        // Conferir margem livre antes de enviar
input double   InpFeePerSideMoney     = 0.25;        // Taxas por contrato por lado, para o liquido por pontos (moeda)

input group "====== 08 | STOP LOSS (desativado por padrao) ======"
input bool     InpUseStopLoss         = false;       // Usar Stop Loss de preco
input double   InpSLPoints            = 150.0;       // Distancia do stop (pontos)
input bool     InpSLServer            = false;       // true = stop real na corretora; false = stop virtual (EA)

input group "====== 09 | PROFIT / ALVO ======"
input bool     InpUseTakeProfit       = true;        // Usar alvo
input double   InpTPPoints            = 160.0;       // Alvo (pontos)
input bool     InpUseDailyGoal        = false;       // Usar meta diaria (fecha e para no dia)
input double   InpDailyGoalMoney      = 500.0;       // Meta diaria (moeda da conta)

input group "====== 10 | GERENCIAMENTO DE POSICAO (saida rapida) ======"
input bool     InpRecoilEnable        = true;        // Recuo do pico: realiza quando devolve parte do lucro
input double   InpRecoilArmPts        = 15.0;        // Lucro que arma o recuo (pontos)
input double   InpRecoilPoints        = 6.0;         // Devolucao minima que fecha (pontos)
input double   InpRecoilPctPeak       = 40.0;        // Devolucao em % do pico (usa o maior dos dois)
input bool     InpNoFollowEnable      = false;       // Corte rapido: sai se o impulso nao continuar
input int      InpNoFollowMs          = 3000;        // Tempo para o impulso continuar (ms)
input double   InpNoFollowMinPts      = 10.0;        // Lucro minimo que o pico precisa atingir nesse tempo (pontos)
input bool     InpMaxHoldEnable       = true;        // Tempo maximo: sai de qualquer jeito (HFT nao carrega posicao)
input int      InpMaxHoldSec          = 120;         // Tempo maximo da operacao (segundos)
input int      InpReentryCooldownMin  = 0;           // (reservado; a pausa entre operacoes esta no setor 06)

input group "====== 11 | LIMITES DIARIOS ======"
input bool     InpUseDailyLoss        = true;        // Usar limite de perda diaria
input double   InpDailyLossMoney      = 300.0;       // Perda maxima do dia, com flutuante (moeda da conta)
input bool     InpDailyLossClose      = true;        // Ao atingir o limite, fecha a posicao aberta
input int      InpMaxTradesDay        = 600;         // Maximo de operacoes por dia

input group "====== 12 | PAINEL ======"
input bool     InpShowPanel           = true;        // Mostrar painel
input int      InpPanelX              = 12;          // Posicao X (pixels)
input int      InpPanelY              = 24;          // Posicao Y (pixels)

input group "====== 13 | TELEMETRIA / CSV / LOGS ======"
input bool     InpTelemetry           = true;        // Gravar CSV (eventos, decisoes, operacoes, resumo)
input string   InpTelemetryRoot       = "Meridian_B3_HFT"; // Pasta dentro de MQL5\Files
input bool     InpLogDecisions        = true;        // Gravar toda avaliacao de sinal (aceita ou rejeitada)
input int      InpFlushSec            = 5;           // Intervalo de gravacao em disco (segundos)

input group "====== 14 | AVANCADO / DIAGNOSTICO ======"
input bool     InpNetFromPoints       = true;        // Liquido calculado por pontos (obrigatorio no tester da Clear)
input bool     InpDebug               = false;       // Log detalhado no Diario

'''

MARKET = r'''//+------------------------------------------------------------------+
//| Contexto de tendencia M1 (ponta viva + velas fechadas)           |
//+------------------------------------------------------------------+
long   g_cool_until_msc = 0, g_floor_msc = 0;
int    g_tw = -1;                 // indice do tick mais antigo dentro da janela do impulso
int    g_trend_dir = 0, g_trades_bar = 0;
double g_trend_er = 0;
ulong  g_trend_t = 0;
long   g_last_dec_msc = 0;
string g_last_dec_reason = "";

void TrendUpdate()
{
   g_trend_dir = 0; g_trend_er = 0;
   if(!InpTrendEnable) return;
   int n = MathMax(3, InpTrendBars);
   double c[];
   if(CopyClose(_Symbol, PERIOD_M1, 1, n, c) != n) return;
   double bid = g_tick.bid;
   double net = bid - c[0], path = 0, path_c = 0;
   for(int i = 1; i < n; i++) path_c += MathAbs(c[i] - c[i - 1]);
   path = path_c + MathAbs(bid - c[n - 1]);
   double er = (path > 0) ? MathAbs(net) / path : 0;
   if(er >= InpTrendMinER) { g_trend_dir = (net > 0) ? 1 : -1; g_trend_er = er; return; }
   // segunda opiniao so com velas fechadas (o repique ao vivo dilui a eficiencia)
   double net_c = c[n - 1] - c[0];
   double er_c = (path_c > 0) ? MathAbs(net_c) / path_c : 0;
   g_trend_er = MathMax(er, er_c);
   if(er_c >= InpTrendMinER) g_trend_dir = (net_c > 0) ? 1 : -1;
}

'''

CONTROL = r'''//+------------------------------------------------------------------+
//| Exit Engine: saida rapida (independente do sinal)                |
//+------------------------------------------------------------------+
void ManageTick()
{
   if(!g_pos.on || g_state == ST_PEND_CLOSE) return;
   string why = "";
   int  mod  = ModOf(TimeCurrent());
   long hold = g_tick.time_msc - g_pos.open_msc;

   if(InpEodCloseEnable && mod >= g_eod_mod)                                      why = "FIM_DIA";
   else if(g_close_req)                                                           why = "FECHAR_PAINEL";
   else if(InpUseTradeLossCap && g_pos.cur_net <= -MathAbs(InpTradeLossCapMoney)) why = "EMERGENCIA_PERDA";
   else if(InpUseStopLoss && !InpSLServer && g_pos.cur_pts <= -InpSLPoints)       why = "SL_VIRTUAL";
   else if(InpUseDailyLoss && InpDailyLossClose && g_day_net + g_pos.cur_net <= -MathAbs(InpDailyLossMoney)) why = "LIMITE_DIARIO";
   else if(InpUseDailyGoal && g_day_net + g_pos.cur_net >= InpDailyGoalMoney)     why = "META_DIARIA";
   else if(InpUseTakeProfit && g_pos.cur_pts >= InpTPPoints)                      why = "TP";
   else if(InpRecoilEnable && g_pos.peak_pts >= InpRecoilArmPts && g_pos.cur_net > 0 &&
           (g_pos.peak_pts - g_pos.cur_pts) >= MathMax(InpRecoilPoints, InpRecoilPctPeak / 100.0 * g_pos.peak_pts)) why = "RECUO";
   else if(InpNoFollowEnable && hold >= InpNoFollowMs && g_pos.peak_pts < InpNoFollowMinPts) why = "SEM_CONTINUIDADE";
   else if(InpMaxHoldEnable && hold >= (long)InpMaxHoldSec * 1000)                why = "TEMPO_MAX";

   if(why == "LIMITE_DIARIO") g_loss_hit = true;
   if(why == "META_DIARIA")   g_goal_hit = true;
   if(why != "") ExecClose(why);
}

//+------------------------------------------------------------------+
//| Controller: bloqueios de entrada                                 |
//+------------------------------------------------------------------+
string EntryBlock(int &rej, bool &hard)
{
   rej = -1; hard = true;   // hard = bloqueio que invalida os ticks acumulados (sinal velho)
   string w = "";
   if(g_paused)                      { return "pausado no painel"; }
   if(!TradingAllowed(w))            { rej = REJ_TRADING; return w; }
   if(g_dd_block)                    { rej = REJ_DD; return "trava de drawdown (use RESET DD)"; }
   if(g_loss_hit || (InpUseDailyLoss && g_day_net <= -MathAbs(InpDailyLossMoney))) { rej = REJ_DAYLOSS; return "limite de perda diaria"; }
   if(g_goal_hit || (InpUseDailyGoal && g_day_net >= InpDailyGoalMoney)) { rej = REJ_DAYGOAL; return "meta diaria atingida"; }
   if(TimeCurrent() < g_pause_until) { rej = REJ_CONSEC; return "pausa por perdas seguidas ate " + TimeToString(g_pause_until, TIME_MINUTES); }
   int mod = ModOf(TimeCurrent());
   if(mod < g_first_mod || mod > g_last_mod || (InpEodCloseEnable && mod >= g_eod_mod)) { rej = REJ_WINDOW; return "fora do horario de entrada " + Hm(g_first_mod) + "-" + Hm(g_last_mod); }
   if(g_tick.time_msc < g_quiet_until_msc) { rej = REJ_ABNORMAL; return "feed anormal: aguardando estabilizar"; }
   hard = false;
   if(g_day_trades >= InpMaxTradesDay) { rej = REJ_MAXTRADES; return "limite de " + I(InpMaxTradesDay) + " operacoes no dia"; }
   if(g_trades_bar >= InpMaxTradesPerCandle) { rej = REJ_MAXTRADES; return "limite de entradas na vela M1"; }
   if(g_tick.time_msc < g_cool_until_msc) { rej = REJ_COOLDOWN; return "pausa entre operacoes"; }
   if((long)TimeCurrent() < g_order_cool_until) { rej = REJ_ORDER; return "pausa apos falha de ordem"; }
   if(g_spread > InpMaxSpreadPts)    { rej = REJ_SPREAD; return "spread " + D(g_spread, 0) + " > " + I(InpMaxSpreadPts); }
   if(g_spread_ema > 0 && g_spread > InpSpreadSpikeMult * g_spread_ema && g_spread > g_tick_size / g_point) { rej = REJ_ABNORMAL; return "pico de spread"; }
   if(ExternalPositionNetting())     { rej = REJ_EXTPOS; return "posicao de outro EA/manual no simbolo (conta netting)"; }
   return "";
}

//+------------------------------------------------------------------+
//| Signal Intelligence + Entry Engine (por tick)                    |
//| Campos de SDec reaproveitados: upper=impulso pts, lower=recuo %, |
//| vwap=direcao da tendencia, width=limiar pts, excess=eficiencia,  |
//| s_break=impulso, s_struct=tendencia, s_eff=eficiencia,           |
//| s_micro=agressao, s_vol=aceleracao, vol_ratio=ER da tendencia,   |
//| er_sess=aceleracao (pts/s).                                      |
//+------------------------------------------------------------------+
void DecLog(SDec &d, const SMicro &m, const string action, const string reason, const int rej)
{
   d.action = action; d.reason = reason;
   if(action == "SKIP")
   {
      Reject(rej);
      // nao repete a mesma rejeicao a cada tick
      if(reason == g_last_dec_reason && g_tick.time_msc - g_last_dec_msc < 1000) { g_dec = d; return; }
      g_last_dec_reason = reason; g_last_dec_msc = g_tick.time_msc;
   }
   g_dec = d;
   LogDecision(d, m);
}

void SignalStep()
{
   // janela deslizante: indice do tick mais antigo dentro da janela do impulso (custo amortizado O(1))
   if(g_tw < 0) g_tw = g_th;
   long now = g_tick.time_msc;
   while(g_tw != g_th && now - g_tb[g_tw].msc > InpFastMs) g_tw = (g_tw + 1) % TBUF;

   int rej = -1; bool hard = false;
   string blk = EntryBlock(rej, hard);
   if(blk != "")
   {
      if(hard) g_floor_msc = now;   // ticks de pausa/bloqueio nao formam sinal ao retomar
      return;
   }
   if(g_tb[g_tw].msc < g_floor_msc) return;

   double mid_now = (g_tick.bid + g_tick.ask) * 0.5;
   double mid_old = (g_tb[g_tw].bid + g_tb[g_tw].ask) * 0.5;
   double gate = MathAbs(mid_now - mid_old) / g_point;
   if(gate < InpImpulsePts * 0.6) return;   // porta barata: sem deslocamento, nem calcula

   // extremos da janela do impulso
   double hi = mid_now, lo = mid_now;
   int n = 0;
   for(int k = g_th; ; k = (k - 1 + TBUF) % TBUF)
   {
      if(now - g_tb[k].msc > InpFastMs || g_tb[k].msc < g_floor_msc) break;
      double md = (g_tb[k].bid + g_tb[k].ask) * 0.5;
      if(md > hi) hi = md;
      if(md < lo) lo = md;
      n++;
      if(k == g_tw || n >= g_tn) break;
   }
   double up = (mid_now - lo) / g_point, dn = (hi - mid_now) / g_point;
   int dir = 0;
   if(up >= InpImpulsePts && dn <= up * InpMaxPullbackPct / 100.0) dir = 1;
   else if(dn >= InpImpulsePts && up <= dn * InpMaxPullbackPct / 100.0) dir = -1;
   if(dir == 0 || n < InpMinTicks) return;

   double mv = (dir > 0) ? up : dn, pb = (dir > 0) ? dn : up;
   SMicro m;
   MicroCalc(m);
   if(GetTickCount64() - g_trend_t >= 500 || MQLInfoInteger(MQL_TESTER)) { g_trend_t = GetTickCount64(); TrendUpdate(); }

   SDec d;
   d.mod = ModOf(TimeCurrent()); d.dir = dir; d.px = (dir > 0) ? g_tick.ask : g_tick.bid;
   d.upper = mv; d.lower = (mv > 0) ? pb / mv * 100.0 : 0; d.vwap = g_trend_dir; d.width = InpImpulsePts; d.excess = m.er_f;
   d.vol_ratio = g_trend_er; d.er_sess = m.accel; d.pen = 0; d.thr = InpMinScore;
   bool ct = (g_trend_dir != 0 && dir == -g_trend_dir);
   d.regime = (g_trend_dir == 0) ? RG_RANGE : RG_TREND;
   d.s_break  = 15.0 + 15.0 * Clamp(mv / InpImpulsePts - 1.0, 0, 1);                  // tamanho do impulso (15-30)
   d.s_eff    = 25.0 * Clamp(m.er_f / 0.8, 0, 1);                                     // limpeza do movimento (0-25)
   d.s_micro  = m.tape ? 25.0 * Clamp(dir * m.imb / 0.4, 0, 1) : 12.5;                // agressao a favor (0-25); sem fita = neutro
   d.s_vol    = (dir * m.accel > 0) ? 10.0 : 0.0;                                     // acelerando a favor (0-10)
   d.s_struct = (g_trend_dir == 0) ? 5.0 : (ct ? 0.0 : 10.0);                         // tendencia M1 (0-10)
   d.score = Clamp(d.s_break + d.s_eff + d.s_micro + d.s_vol + d.s_struct, 0, 100);
   d.action = ""; d.reason = "";

   if((dir > 0 && !InpAllowBuy) || (dir < 0 && !InpAllowSell)) { DecLog(d, m, "SKIP", RejName(REJ_DIR), REJ_DIR); return; }
   if(mv > InpMaxImpulsePts)                                   { DecLog(d, m, "SKIP", RejName(REJ_STRETCH), REJ_STRETCH); return; }
   if(m.er_f < InpMinER)                                       { DecLog(d, m, "SKIP", "impulso_sujo", REJ_MICRO); return; }
   if(ct && mv < InpImpulsePts * InpCTImpulseMult)             { DecLog(d, m, "SKIP", "contra_tendencia_fraco", REJ_VWAP); return; }
   if(d.score < d.thr)                                         { DecLog(d, m, "SKIP", RejName(REJ_SCORE), REJ_SCORE); return; }

   double stop_pts = InpUseStopLoss ? InpSLPoints : (InpUseTradeLossCap && g_mpp > 0 ? InpTradeLossCapMoney / g_mpp : 200.0);
   double vol = CalcLots(stop_pts);
   if(vol <= 0)                       { DecLog(d, m, "SKIP", RejName(REJ_VOLUME), REJ_VOLUME); return; }
   if(!MarginOK(dir, vol, d.px))      { DecLog(d, m, "SKIP", RejName(REJ_MARGIN), REJ_MARGIN); return; }

   DecLog(d, m, "ENTER", ct ? "ok_contra_tendencia" : "ok", -1);
   g_state = ST_PEND_OPEN;
   if(ExecOpen(dir, vol)) { g_trades_bar++; g_cool_until_msc = now + InpCooldownMs; }
   else g_state = ST_READY;
}

//+------------------------------------------------------------------+
//| Dia                                                              |
//+------------------------------------------------------------------+
'''

DAYROLL = r'''void DayRoll(const bool first)
{
   if(!first) { LogSummary(); TelFlush(); }
   g_today = DayOf(TimeCurrent());
   ArrayInitialize(g_rej, 0);
   g_goal_hit = false; g_loss_hit = false;
   DayStatsRebuild();
   LogEvent("INFO", "NEW_DAY", TimeToString(g_today, TIME_DATE) + " dia_liquido=" + D(g_day_net, 2) + " operacoes=" + I(g_day_trades));
}

//+------------------------------------------------------------------+
//| Painel                                                           |
//+------------------------------------------------------------------+
'''

TAIL = r'''void PanelUpdate()
{
   if(!PanelOn()) return;
   color cT = C'230,236,245', cD = C'130,145,170', cG = C'0,220,130', cR = C'255,80,90', cA = C'255,190,60', cC = C'0,200,255';
   string nm = PFX + "BG";
   if(ObjectFind(0, nm) < 0)
   {
      ObjectCreate(0, nm, OBJ_RECTANGLE_LABEL, 0, 0, 0);
      ObjectSetInteger(0, nm, OBJPROP_CORNER, CORNER_LEFT_UPPER);
      ObjectSetInteger(0, nm, OBJPROP_BGCOLOR, C'10,14,24');
      ObjectSetInteger(0, nm, OBJPROP_BORDER_TYPE, BORDER_FLAT);
      ObjectSetInteger(0, nm, OBJPROP_COLOR, cC);
      ObjectSetInteger(0, nm, OBJPROP_HIDDEN, true);
   }
   ObjectSetInteger(0, nm, OBJPROP_XDISTANCE, InpPanelX);
   ObjectSetInteger(0, nm, OBJPROP_YDISTANCE, InpPanelY);
   ObjectSetInteger(0, nm, OBJPROP_XSIZE, 400);
   ObjectSetInteger(0, nm, OBJPROP_YSIZE, 226);

   SMicro m;
   MicroCalc(m);
   int rj = -1; bool hard = false;
   string blk = g_pos.on ? "" : EntryBlock(rj, hard);
   color cs = (g_state == ST_IN_POS) ? cC : (blk != "" ? cA : cG);
   UiLabel("T", 10, 8, EA_NAME + "  v" + EA_VERSION, cC, 11);
   UiLabel("S", 270, 10, g_paused ? "PAUSADO" : StateName(blk != "" && !g_pos.on ? ST_BLOCKED : g_state), cs, 10);
   UiLabel("L1", 10, 34, "MOTIVO   " + (blk == "" ? (g_pos.on ? "gerenciando posicao" : "aguardando impulso de " + D(InpImpulsePts, 0) + " pts") : StringSubstr(blk, 0, 44)), blk == "" ? cD : cA);
   UiLabel("L2", 10, 52, "TICKS    " + D(m.disp_f, 0) + " pts em " + I(InpFastMs) + " ms   ef " + D(m.er_f, 2) + "   agr " + D(m.imb, 2) + (m.tape ? " (fita)" : " (regra)"), cT);
   UiLabel("L3", 10, 70, "TEND M1  " + (g_trend_dir > 0 ? "ALTA" : (g_trend_dir < 0 ? "QUEDA" : "SEM")) + "  ef " + D(g_trend_er, 2) + "   SPREAD " + D(g_spread, 0) + " / " + I(InpMaxSpreadPts), g_spread > InpMaxSpreadPts ? cR : cT);
   UiLabel("L4", 10, 88, "ULT.NOTA " + D(g_dec.score, 0) + " / " + D(g_dec.thr, 0) + "  " + g_dec.action + " " + StringSubstr(g_dec.reason, 0, 26), cD);
   if(g_pos.on)
   {
      UiLabel("L5", 10, 110, (g_pos.dir > 0 ? "COMPRA " : "VENDA ") + D(g_pos.vol, 0) + " @ " + D(g_pos.open, _Digits) + "   P/L " + D(g_pos.cur_net, 2) + " (" + D(g_pos.cur_pts, 0) + " pts)", g_pos.cur_net >= 0 ? cG : cR, 10);
      UiLabel("L6", 10, 130, "PICO " + D(g_pos.peak_pts, 0) + "  PIOR " + D(g_pos.trough_pts, 0) + "  " + D((double)(g_tick.time_msc - g_pos.open_msc) / 1000.0, 1) + " s de " + I(InpMaxHoldSec), cD);
   }
   else
   {
      UiLabel("L5", 10, 110, "SEM POSICAO", cD, 10);
      UiLabel("L6", 10, 130, "TP " + (InpUseTakeProfit ? D(InpTPPoints, 0) : "OFF") + "  RECUO " + (InpRecoilEnable ? D(InpRecoilArmPts, 0) + "/" + D(InpRecoilPoints, 0) : "OFF") + "  CORTE " + (InpNoFollowEnable ? I(InpNoFollowMs) + "ms" : "OFF") +
              "  SL " + (InpUseStopLoss ? D(InpSLPoints, 0) : "OFF") + "  EMERG " + (InpUseTradeLossCap ? D(-InpTradeLossCapMoney, 0) : "OFF"), cD);
   }
   double dpl = g_day_net + Floating();
   UiLabel("L7", 10, 150, "DIA      " + D(dpl, 2) + "   ops " + I(g_day_trades) + " (" + I(g_day_wins) + " ganhos)   limite " + (InpUseDailyLoss ? D(-InpDailyLossMoney, 0) : "OFF"), dpl >= 0 ? cG : cR);
   double eqp = g_base_balance + g_ledger_peak;
   double dd = (eqp > 0) ? (g_ledger_peak - (g_ledger + Floating())) / eqp * 100.0 : 0;
   UiLabel("L8", 10, 168, "ACUM     " + D(g_ledger, 2) + "   DD " + D(dd, 2) + "% / " + (InpUseEquityDDGuard ? D(InpEquityDDPct, 1) + "%" : "OFF") + (g_dd_block ? "  TRAVADO" : ""), g_dd_block ? cR : cD);
   UiButton("B_PAUSE", 10, 194, 110, g_paused ? "RETOMAR" : "PAUSAR", cA);
   UiButton("B_CLOSE", 128, 194, 120, "FECHAR POSICAO", cR);
   UiButton("B_DD", 256, 194, 130, "RESET DD", cC);
   ChartRedraw(0);
}

void PanelDelete() { ObjectsDeleteAll(0, PFX); }

//+------------------------------------------------------------------+
//| Init / Deinit                                                    |
//+------------------------------------------------------------------+
bool ValidateInputs(string &err)
{
   err = "";
   if(InpImpulsePts <= 0)                             err = "Impulso minimo deve ser > 0";
   else if(InpFastMs <= 0 || InpSlowMs < InpFastMs)   err = "Janelas de ticks invalidas";
   else if(InpMinScore < 0 || InpMinScore > 100)      err = "Pontuacao minima deve estar entre 0 e 100";
   else if(InpMaxImpulsePts < InpImpulsePts)          err = "Teto do impulso deve ser >= impulso minimo";
   else if(InpLots <= 0 || InpMaxLots <= 0)           err = "Contratos invalidos";
   else if(InpUseTradeLossCap && InpTradeLossCapMoney <= 0) err = "Limite de perda por operacao deve ser > 0";
   else if(InpUseDailyLoss && InpDailyLossMoney <= 0) err = "Limite de perda diaria deve ser > 0";
   else if(InpUseStopLoss && InpSLPoints <= 0)        err = "Stop Loss ligado exige distancia > 0";
   else if(InpUseTakeProfit && InpTPPoints <= 0)      err = "Alvo ligado exige distancia > 0";
   else if(InpMaxHoldEnable && InpMaxHoldSec <= 0)    err = "Tempo maximo deve ser > 0";
   else if(InpCTImpulseMult < 1.0)                    err = "Multiplicador contra-tendencia deve ser >= 1";
   else if(g_first_mod >= g_last_mod)                 err = "Horario de entrada invalido";
   return (err == "");
}

void LogInit()
{
   LogEvent("INFO", "INIT", EA_NAME + " v" + EA_VERSION + " | " + _Symbol + " | conta " + I(AccountInfoInteger(ACCOUNT_LOGIN)) + " " + AccountInfoString(ACCOUNT_SERVER) +
            " | " + (g_netting ? "NETTING" : "HEDGING") + " | tester=" + I(MQLInfoInteger(MQL_TESTER)));
   LogEvent("INFO", "SYMBOL", "ponto=" + D(g_point, 8) + " tick=" + D(g_tick_size, 8) + " moeda_por_ponto=" + D(g_mpp, 4) + " vol_min=" + D(g_vol_min, 2) + " passo=" + D(g_vol_step, 2) +
            " stops_level=" + I(SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL)) + " filling=" + I(SymbolInfoInteger(_Symbol, SYMBOL_FILLING_MODE)));
   LogEvent("INFO", "PARAMS_03_SINAL", "buy=" + I(InpAllowBuy) + " sell=" + I(InpAllowSell) + " impulso=" + D(InpImpulsePts, 0) + " janelas_ms=" + I(InpFastMs) + "/" + I(InpSlowMs) +
            " ticks_min=" + I(InpMinTicks) + " recuo%=" + D(InpMaxPullbackPct, 0) + " ef_min=" + D(InpMinER, 2) + " nota_min=" + D(InpMinScore, 0) + " teto=" + D(InpMaxImpulsePts, 0));
   LogEvent("INFO", "PARAMS_04_FILTROS", "spread_max=" + I(InpMaxSpreadPts) + " tendencia=" + I(InpTrendEnable) + " " + I(InpTrendBars) + "/" + D(InpTrendMinER, 2) + " ct_x=" + D(InpCTImpulseMult, 2));
   LogEvent("INFO", "PARAMS_05_06", "entradas=" + Hm(g_first_mod) + "-" + Hm(g_last_mod) + " fim_dia=" + (InpEodCloseEnable ? Hm(g_eod_mod) : "OFF") + " cooldown_ms=" + I(InpCooldownMs) + " max_vela=" + I(InpMaxTradesPerCandle));
   LogEvent("INFO", "PARAMS_07_RISCO", "contratos=" + D(InpLots, 2) + " modo=" + I(InpLotMode) + " emerg=" + (InpUseTradeLossCap ? D(InpTradeLossCapMoney, 2) : "OFF") +
            " dd=" + (InpUseEquityDDGuard ? D(InpEquityDDPct, 1) + "%" : "OFF") + " taxa_lado=" + D(InpFeePerSideMoney, 2));
   LogEvent("INFO", "PARAMS_08_STOP", "usar=" + I(InpUseStopLoss) + " pts=" + D(InpSLPoints, 0) + " servidor=" + I(InpSLServer) +
            (InpUseStopLoss ? "" : " | SEM STOP de preco: emergencia, corte por tempo e limite diario sao executados pelo EA (falham sem terminal/VPS e em gap)"));
   LogEvent("INFO", "PARAMS_09_10", "tp=" + (InpUseTakeProfit ? D(InpTPPoints, 0) : "OFF") + " recuo=" + I(InpRecoilEnable) + " " + D(InpRecoilArmPts, 0) + "/" + D(InpRecoilPoints, 0) + "/" + D(InpRecoilPctPeak, 0) +
            "% corte=" + I(InpNoFollowEnable) + " " + I(InpNoFollowMs) + "ms/" + D(InpNoFollowMinPts, 0) + " tempo_max=" + I(InpMaxHoldEnable) + " " + I(InpMaxHoldSec) + "s");
   LogEvent("INFO", "PARAMS_11_LIMITES", "perda_dia=" + (InpUseDailyLoss ? D(InpDailyLossMoney, 2) : "OFF") + " max_ops=" + I(InpMaxTradesDay) + " liquido_por_pontos=" + I(InpNetFromPoints));
}

int OnInit()
{
   g_point = (InpPointUnit > 0) ? InpPointUnit : SymbolInfoDouble(_Symbol, SYMBOL_POINT);
   g_tick_size = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   double tv = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE);
   if(g_point <= 0 || g_tick_size <= 0 || tv <= 0) { Print(EA_NAME, ": especificacao do simbolo invalida"); return INIT_FAILED; }
   g_mpp = tv / g_tick_size * g_point;
   g_vol_min = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
   g_vol_max = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
   g_vol_step = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
   g_netting = ((ENUM_ACCOUNT_MARGIN_MODE)AccountInfoInteger(ACCOUNT_MARGIN_MODE) != ACCOUNT_MARGIN_MODE_RETAIL_HEDGING);
   g_first_mod = InpFirstEntryHour * 60 + InpFirstEntryMin;
   g_last_mod  = InpLastEntryHour * 60 + InpLastEntryMin;
   g_eod_mod   = InpEodHour * 60 + InpEodMin;

   string err;
   if(!ValidateInputs(err)) { Print(EA_NAME, ": parametro invalido - ", err); return INIT_PARAMETERS_INCORRECT; }

   m_trade.SetExpertMagicNumber(InpMagic);
   m_trade.SetDeviationInPoints(InpDeviationPts);
   m_trade.SetTypeFillingBySymbol(_Symbol);
   m_trade.SetMarginMode();
   m_trade.SetAsyncMode(false);
   m_trade.LogLevel(LOG_LEVEL_ERRORS);

   ZeroMemory(g_tick);
   SymbolInfoTick(_Symbol, g_tick);
   g_th = -1; g_tn = 0; g_tw = -1; g_seq = 0; g_tick_count = 0; g_tick_bad = 0;
   g_spread = 0; g_spread_ema = 0; g_quiet_until_msc = 0; g_floor_msc = 0; g_cool_until_msc = 0;
   g_paused = false; g_close_req = false; g_consec = 0; g_pause_until = 0; g_order_cool_until = 0; g_trades_bar = 0;
   ArrayInitialize(g_rej, 0);
   PosClear();
   g_dec.action = "NONE"; g_dec.reason = ""; g_dec.score = 0; g_dec.thr = InpMinScore; g_dec.dir = 0; g_dec.regime = RG_UNKNOWN;
   g_dec.upper = 0; g_dec.lower = 0; g_dec.vwap = 0; g_dec.width = 0; g_dec.mod = 0; g_dec.px = 0; g_dec.excess = 0;
   g_dec.s_break = 0; g_dec.s_struct = 0; g_dec.s_eff = 0; g_dec.s_micro = 0; g_dec.s_vol = 0; g_dec.pen = 0; g_dec.vol_ratio = 0; g_dec.er_sess = 0;

   TelOpen();
   LedgerLoad();
   LogInit();
   g_state = ST_READY;
   DayRoll(true);
   g_bar_time = iTime(_Symbol, PERIOD_M1, 0);

   ulong tk = 0;
   if(FindOwnPosition(tk)) { PosAdopt(tk, true); PosUpdate(); }

   if(MQLInfoInteger(MQL_TESTER)) EventSetTimer(60); else EventSetTimer(1);
   PanelUpdate();
   TelFlush();
   return INIT_SUCCEEDED;
}

void OnDeinit(const int reason)
{
   EventKillTimer();
   LogSummary();
   LogEvent("INFO", "DEINIT", "motivo=" + I(reason) + " posicao_aberta=" + (g_pos.on ? "1" : "0") + " acumulado=" + D(g_ledger, 2));
   LedgerSave();
   c_events.Close(); c_dec.Close(); c_trades.Close(); c_summary.Close();
   PanelDelete();
}

//+------------------------------------------------------------------+
//| OnTick: dados -> estado -> protecoes -> gerenciamento -> sinal   |
//+------------------------------------------------------------------+
void OnTick()
{
   MqlTick t;
   if(!SymbolInfoTick(_Symbol, t)) return;
   if(t.bid <= 0 || t.ask <= 0 || t.ask < t.bid) { g_tick_bad++; return; }   // B3: cotacao cruzada/vazia e ignorada

   long prev_msc = g_tick.time_msc;
   g_tick = t;
   g_tick_count++;
   TkPush(t);
   g_spread = (t.ask - t.bid) / g_point;
   g_spread_ema = (g_spread_ema <= 0) ? g_spread : (0.98 * g_spread_ema + 0.02 * g_spread);

   if(prev_msc > 0 && DayOf((datetime)(prev_msc / 1000)) == DayOf((datetime)(t.time_msc / 1000)) && (t.time_msc - prev_msc) > (long)InpMaxTickGapSec * 1000)
   {
      g_quiet_until_msc = t.time_msc + (long)InpAfterGapQuietSec * 1000;
      LogEvent("WARN", "TICK_GAP", "buraco de " + D((double)(t.time_msc - prev_msc) / 1000.0, 1) + " s | sem novas entradas por " + I(InpAfterGapQuietSec) + " s");
   }

   if(DayOf(TimeCurrent()) != g_today) DayRoll(false);
   datetime bt = iTime(_Symbol, PERIOD_M1, 0);
   if(bt != g_bar_time) { g_bar_time = bt; g_trades_bar = 0; }

   SyncPosition();          // reconcilia com a corretora
   DDCheck();
   ManageTick();            // saidas por tick (nao dependem do sinal)

   if(g_state == ST_READY && !g_pos.on) SignalStep();
   else if(g_tw >= 0) { while(g_tw != g_th && t.time_msc - g_tb[g_tw].msc > InpFastMs) g_tw = (g_tw + 1) % TBUF; }

   if(InpTelemetry && TimeCurrent() - g_last_flush >= InpFlushSec) { g_last_flush = TimeCurrent(); TelFlush(); }
   if(PanelOn() && GetTickCount64() - g_last_panel >= 500) { g_last_panel = GetTickCount64(); PanelUpdate(); }
}

void OnTimer()
{
   if(MQLInfoInteger(MQL_TESTER)) return;
   if(g_tick.time_msc > 0) SyncPosition();
   TelFlush();
   PanelUpdate();
}

void OnTradeTransaction(const MqlTradeTransaction &trans, const MqlTradeRequest &request, const MqlTradeResult &result)
{
   if(trans.symbol != _Symbol) return;
   if(trans.type == TRADE_TRANSACTION_DEAL_ADD && g_tick.time_msc > 0) SyncPosition();
}

void OnChartEvent(const int id, const long &lparam, const double &dparam, const string &sparam)
{
   if(id != CHARTEVENT_OBJECT_CLICK) return;
   if(sparam == PFX + "B_PAUSE")      { g_paused = !g_paused; LogEvent("INFO", "PANEL_PAUSE", g_paused ? "pausado" : "retomado"); }
   else if(sparam == PFX + "B_CLOSE") { if(g_pos.on) { g_close_req = true; LogEvent("WARN", "PANEL_CLOSE", "fechamento pedido no painel"); } }
   else if(sparam == PFX + "B_DD")    { DDReset("reset manual pelo painel"); }
   PanelUpdate();
}
//+------------------------------------------------------------------+
'''

# o bloco RISK do v1 referencia g_cool_until_msc (declarado em MARKET): MARKET vem antes
out = HEAD + A + MARKET + RISK + CONTROL + DAYSTATS + DAYROLL + PANELH + TAIL
open(OUT, "w", encoding="utf-8", newline="\n").write(out)
print("gerado", OUT, len(out.splitlines()), "linhas")
