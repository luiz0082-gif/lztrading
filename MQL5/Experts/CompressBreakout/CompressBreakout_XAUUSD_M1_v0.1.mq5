//+------------------------------------------------------------------+
//| CompressBreakout_XAUUSD_M1_v0.1.mq5                               |
//| EA DE PESQUISA (nao producao). Hipotese NAO comprovada.            |
//|                                                                    |
//| TESE (hipotese): depois de uma compressao de volatilidade em M1,   |
//| o rompimento da faixa pode render um deslocamento maior que o      |
//| custo (spread + comissao). O straddle anterior (StraddleImpulse)   |
//| armava a uma distancia fixa, a cada saida, e perdeu: preco ~US$    |
//| 0,24/op contra comissao US$ 0,70/op em 93 mil operacoes.           |
//|                                                                    |
//| DIFERENCAS vs StraddleImpulse:                                     |
//|  - ordens nos LIMITES da faixa comprimida (nao distancia fixa);    |
//|  - UMA tentativa por evento de compressao (sem rearme imediato);   |
//|  - filtro de custo: TP precisa ser >= N x custo estimado;          |
//|  - OCO como maquina de estados, com retcode e contagem de dupla    |
//|    execucao; perna isolada e cancelada se o par nao monta.         |
//|                                                                    |
//| OPERADOR NAO USA STOP LOSS: InpUseStopLoss = false por padrao.     |
//| Sem SL a exposicao fica aberta ate TP/trailing de lucro/saida por  |
//| tempo/emergencia monetaria. Isso e RISCO REAL (gap, margem).       |
//|                                                                    |
//| STATUS: sem backtest que demonstre lucratividade. Ver RESULTADOS.  |
//+------------------------------------------------------------------+
#property copyright "Luiz Zanon - build de pesquisa"
#property version   "0.10"
#property strict

#include <Trade/Trade.mqh>

//================================ INPUTS =============================
input group "=== 01 Identificacao ==="
input long   InpMagic            = 991101;     // Magic number

input group "=== 02 Deteccao de compressao ==="
input int    InpCompBars         = 10;         // Barras M1 fechadas que formam a faixa
input int    InpAtrPeriod        = 60;         // ATR M1 de referencia
input double InpCompMaxRangeATR  = 2.0;        // Compressao: faixa <= k x ATR
input double InpCompMinRangePts  = 30;         // Faixa minima (pts) p/ evitar faixa degenerada
input int    InpRearmNeutralBars = 5;          // Apos um evento exige N barras SEM compressao (1 tentativa por evento)

input group "=== 03 Entrada (ordens pendentes nos limites da faixa) ==="
input int    InpBufferPts        = 10;         // Folga alem da maxima/minima da faixa
input int    InpDirection        = 0;          // 0 = ambos (straddle), 1 = so compra, 2 = so venda
input double InpFixedLot         = 0.10;       // Lote fixo
input int    InpExpirationMin    = 10;         // Validade das ordens (min)
input double InpMaxSpreadPts     = 40;         // Spread maximo p/ armar (pts)

input group "=== 04 Filtro de custo ==="
input double InpCommissionPts    = 7;          // Comissao round-turn em pts equivalentes (IC raw: US$0,07/oz = 7 pts)
input double InpMinTPCostMult    = 5.0;        // TP >= mult x (spread + comissao); 0 = desligado

input group "=== 05 Profit / Alvo ==="
input int    InpTP_Pts           = 300;        // Take Profit (pts)

input group "=== 06 Trailing (trava de lucro) ==="
input bool   InpTrailEnabled     = true;
input int    InpTrailStartPts    = 150;        // Lucro minimo p/ ativar
input int    InpTrailDistPts     = 100;        // Distancia do trailing
input int    InpTrailStepPts     = 10;         // Passo minimo

input group "=== 07 Gestao de risco (monetaria) ==="
input double InpDailyLossLimitUSD = 300;       // Perda diaria maxima (0 = desligado)
input double InpEmergencyLossUSD  = 500;       // Perda flutuante que fecha a posicao (0 = desligado)
input int    InpMaxTradesDay     = 20;         // Maximo de eventos armados por dia (0 = sem limite)

input group "=== 08 Stop Loss (DESLIGADO por padrao) ==="
input bool   InpUseStopLoss      = false;
input int    InpSL_Pts           = 200;

input group "=== 09 Saida por tempo (opcional) ==="
input int    InpMaxHoldMin       = 0;          // Fecha posicao apos N min (0 = desligado)

input group "=== 10 Sessao ==="
input bool   InpUseSession       = true;
input int    InpSessionStartHour = 7;          // Hora do servidor
input int    InpSessionEndHour   = 20;

input group "=== 11 Filtro de tendencia (separa assimetria real de deriva) ==="
input bool   InpTrendFilter      = false;      // true = so opera a favor da EMA do timeframe de tendencia (compra acima, venda abaixo)
input ENUM_TIMEFRAMES InpTrendTF = PERIOD_M15; // Timeframe da EMA
input int    InpTrendEMA         = 50;         // Periodo da EMA

input group "=== 12 Saidas avancadas (todas desligadas por padrao) ==="
input double InpTPAtrMult        = 0.0;        // >0: TP = mult x ATR(M1) em vez de InpTP_Pts
input int    InpBEStartPts       = 0;          // >0: ao lucrar N pts, SL vai p/ abertura + offset (trava de lucro)
input int    InpBEOffsetPts      = 20;         // Offset do break-even
input double InpInvalidateFrac   = 0.0;        // >0: invalidacao logica: fecha se o preco volta p/ dentro da faixa (0,5 = metade da faixa)

input group "=== 13 Contexto: micro-tendencia, estrutura e indicadores rapidos (cada um desligado por padrao) ==="
input bool   InpMicroTrend       = false;      // Inclinacao da EMA M1 define a direcao permitida
input int    InpMicroEMA         = 20;
input int    InpMicroSlopeBars   = 5;          // Barras usadas na inclinacao
input bool   InpStructFilter     = false;      // Estrutura: topos/fundos mais baixos = so venda; mais altos = so compra; misto = nao opera
input int    InpStructBars       = 30;         // Barras M1 por metade da janela de estrutura
input bool   InpRsiFilter        = false;      // RSI M1 acima do meio = so compra; abaixo = so venda (momentum)
input int    InpRsiPeriod        = 14;
input double InpRsiMid           = 50;
input double InpAdxMin           = 0;          // >0: exige ADX M1 minimo (evita lateralidade)
input int    InpAdxPeriod        = 14;

input group "=== 14 Telemetria ==="
input bool   InpWriteCSV         = true;       // CSV de operacoes (Common\Files)
input bool   InpShowComment      = true;       // Status no grafico (fora do tester)

//================================ GLOBAIS =============================
CTrade   trade;
int      g_hATR = INVALID_HANDLE, g_hEMA = INVALID_HANDLE;
double   g_hh = 0, g_ll = 0;
int      g_dir_cycle = 0;
int      c_invalid = 0;
int      g_hMicro = INVALID_HANDLE, g_hRsi = INVALID_HANDLE, g_hAdx = INVALID_HANDLE;
datetime g_bar0 = 0;
datetime g_armed_time = 0;
bool     g_need_reset = false;
int      g_neutral_bars = 0;
datetime g_day = 0;
int      g_events_today = 0;
double   g_daily_pl = 0;
bool     g_halt = false;
int      g_fills_cycle = 0;
string   g_block = "";
double   g_last_range = 0, g_last_atr = 0;
string   g_csv = "";

// contadores
int c_armed=0,c_expired=0,c_fill_buy=0,c_fill_sell=0,c_double=0,c_emerg=0,c_timeout=0,c_order_fail=0,c_orphan=0,c_costblock=0,c_spreadblock=0;

//================================ UTIL =================================
bool InSession()
  {
   if(!InpUseSession) return true;
   MqlDateTime dt; TimeToStruct(TimeTradeServer(), dt);
   if(InpSessionStartHour <= InpSessionEndHour) return (dt.hour >= InpSessionStartHour && dt.hour < InpSessionEndHour);
   return (dt.hour >= InpSessionStartHour || dt.hour < InpSessionEndHour);
  }

void NewDayCheck()
  {
   MqlDateTime dt; TimeToStruct(TimeTradeServer(), dt);
   dt.hour=0; dt.min=0; dt.sec=0;
   datetime d = StructToTime(dt);
   if(d != g_day) { g_day=d; g_daily_pl=0; g_halt=false; g_events_today=0; }
  }

void RecalcDaily()
  {
   static datetime last=0;
   if(last!=0 && TimeCurrent()-last<5) return;
   last=TimeCurrent();
   double pl=0;
   if(HistorySelect(g_day, TimeCurrent()))
      for(int i=0;i<HistoryDealsTotal();i++)
        {
         ulong t=HistoryDealGetTicket(i);
         if(HistoryDealGetInteger(t,DEAL_MAGIC)!=InpMagic) continue;
         pl += HistoryDealGetDouble(t,DEAL_PROFIT)+HistoryDealGetDouble(t,DEAL_SWAP)+HistoryDealGetDouble(t,DEAL_COMMISSION);
        }
   g_daily_pl=pl;
   if(InpDailyLossLimitUSD>0 && pl<=-MathAbs(InpDailyLossLimitUSD) && !g_halt)
     { g_halt=true; Print("[CB] LIMITE_DIARIO atingido: ",DoubleToString(pl,2)); }
  }

int OwnPositions()
  {
   int n=0;
   for(int i=PositionsTotal()-1;i>=0;i--)
     {
      ulong t=PositionGetTicket(i);
      if(t==0) continue;
      if(PositionGetString(POSITION_SYMBOL)==_Symbol && PositionGetInteger(POSITION_MAGIC)==InpMagic) n++;
     }
   return n;
  }

int OwnPendings(ulong &tk[])
  {
   ArrayResize(tk,0);
   for(int i=OrdersTotal()-1;i>=0;i--)
     {
      ulong t=OrderGetTicket(i);
      if(t==0) continue;
      if(OrderGetString(ORDER_SYMBOL)==_Symbol && OrderGetInteger(ORDER_MAGIC)==InpMagic)
        { int s=ArraySize(tk); ArrayResize(tk,s+1); tk[s]=t; }
     }
   return ArraySize(tk);
  }

void CancelPendings(string why)
  {
   ulong tk[]; int n=OwnPendings(tk);
   for(int i=0;i<n;i++)
     {
      if(!trade.OrderDelete(tk[i]))
         Print("[CB] ERRO cancelar ordem ",tk[i]," (",why,") retcode=",trade.ResultRetcode()," ",trade.ResultRetcodeDescription());
     }
  }

bool RetOk()
  {
   uint r=trade.ResultRetcode();
   return (r==TRADE_RETCODE_DONE || r==TRADE_RETCODE_PLACED);
  }

double VolNorm(double v)
  {
   double mn=SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_MIN), mx=SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_MAX), st=SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_STEP);
   if(st>0) v=MathFloor(v/st+1e-9)*st;
   return MathMax(mn,MathMin(mx,v));
  }

double TickNorm(double p)
  {
   double ts=SymbolInfoDouble(_Symbol,SYMBOL_TRADE_TICK_SIZE);
   if(ts>0) p=MathRound(p/ts)*ts;
   return NormalizeDouble(p,_Digits);
  }

//================================ COMPRESSAO ===========================
// Avalia na abertura de cada barra M1 (apenas barras fechadas -> sem look-ahead).
bool Compression(double &hh,double &ll,double &atr)
  {
   double h[],l[],a[];
   if(CopyHigh(_Symbol,PERIOD_M1,1,InpCompBars,h)!=InpCompBars) return false;
   if(CopyLow (_Symbol,PERIOD_M1,1,InpCompBars,l)!=InpCompBars) return false;
   if(CopyBuffer(g_hATR,0,1,1,a)!=1 || a[0]<=0) return false;
   hh=h[ArrayMaximum(h)]; ll=l[ArrayMinimum(l)]; atr=a[0];
   g_last_range=(hh-ll)/_Point; g_last_atr=atr/_Point;
   return ((hh-ll)<=InpCompMaxRangeATR*atr && g_last_range>=InpCompMinRangePts);
  }

//================================ ARMAR ================================
void ArmBreakout(double hh,double ll)
  {
   double ask=SymbolInfoDouble(_Symbol,SYMBOL_ASK), bid=SymbolInfoDouble(_Symbol,SYMBOL_BID);
   long   spr=SymbolInfoInteger(_Symbol,SYMBOL_SPREAD);
   double stl=(double)SymbolInfoInteger(_Symbol,SYMBOL_TRADE_STOPS_LEVEL)*_Point;
   double buyp =TickNorm(hh+InpBufferPts*_Point);
   double sellp=TickNorm(ll-InpBufferPts*_Point);

   if(buyp<ask+stl || sellp>bid-stl) { g_block="faixa ja invalidada / dentro do stops level"; return; }
   if(InpMinTPCostMult>0 && ((InpTPAtrMult>0)?(int)MathRound(InpTPAtrMult*g_last_atr):InpTP_Pts) < InpMinTPCostMult*((double)spr+InpCommissionPts)) { c_costblock++; g_block="TP < mult x custo"; return; }

   int dir=InpDirection;
   if(InpTrendFilter)
     {
      double e[1]; double c=iClose(_Symbol,InpTrendTF,1);
      if(CopyBuffer(g_hEMA,0,1,1,e)!=1 || c<=0){ g_block="EMA indisponivel"; return; }
      int td=(c>e[0])?1:2;
      if(dir!=0 && dir!=td){ g_block="contra a tendencia"; return; }
      dir=td;
     }
   int mask=3;   // 1 = compra permitida, 2 = venda permitida
   if(InpMicroTrend)
     {
      int n=InpMicroSlopeBars+1; double m[];
      if(CopyBuffer(g_hMicro,0,1,n,m)!=n){ g_block="EMA micro indisponivel"; return; }
      double sp=m[n-1]-m[0]; mask&=(sp>0)?1:((sp<0)?2:0);
     }
   if(InpStructFilter)
     {
      int S=InpStructBars; double h[],l[];
      if(CopyHigh(_Symbol,PERIOD_M1,1,2*S,h)!=2*S || CopyLow(_Symbol,PERIOD_M1,1,2*S,l)!=2*S){ g_block="estrutura indisponivel"; return; }
      double hoM=-DBL_MAX,hnM=-DBL_MAX,loM=DBL_MAX,lnM=DBL_MAX;
      for(int i=0;i<S;i++){ hoM=MathMax(hoM,h[i]); loM=MathMin(loM,l[i]); }
      for(int i=S;i<2*S;i++){ hnM=MathMax(hnM,h[i]); lnM=MathMin(lnM,l[i]); }
      bool bull=(hnM>hoM && lnM>loM), bear=(hnM<hoM && lnM<loM);
      mask&=bull?1:(bear?2:0);
     }
   if(InpRsiFilter)
     {
      double r[1]; if(CopyBuffer(g_hRsi,0,1,1,r)!=1){ g_block="RSI indisponivel"; return; }
      mask&=(r[0]>InpRsiMid)?1:((r[0]<InpRsiMid)?2:0);
     }
   if(InpAdxMin>0)
     {
      double ax[1]; if(CopyBuffer(g_hAdx,0,1,1,ax)!=1 || ax[0]<InpAdxMin){ g_block="ADX baixo"; return; }
     }
   if(dir==1) mask&=1; else if(dir==2) mask&=2;
   if(mask==0){ g_block="contexto sem direcao permitida"; return; }
   dir=(mask==3)?0:mask;
   int tpPts=(InpTPAtrMult>0)?(int)MathRound(InpTPAtrMult*g_last_atr):InpTP_Pts;
   if(tpPts<=0){ g_block="TP invalido"; return; }
   double lot=VolNorm(InpFixedLot);
   double btp=TickNorm(buyp+tpPts*_Point), stp=TickNorm(sellp-tpPts*_Point);
   double bsl=0,ssl=0;
   if(InpUseStopLoss){ bsl=TickNorm(buyp-InpSL_Pts*_Point); ssl=TickNorm(sellp+InpSL_Pts*_Point); }
   datetime exp=TimeTradeServer()+InpExpirationMin*60;

   trade.SetExpertMagicNumber(InpMagic);
   bool okb=true;
   if(dir!=2) okb=trade.BuyStop(lot,buyp,_Symbol,bsl,btp,ORDER_TIME_SPECIFIED,exp,"CB BUY STOP") && RetOk();
   if(!okb){ c_order_fail++; Print("[CB] FALHA BuyStop retcode=",trade.ResultRetcode()," ",trade.ResultRetcodeDescription()); return; }
   bool oks=true;
   if(dir!=1) oks=trade.SellStop(lot,sellp,_Symbol,ssl,stp,ORDER_TIME_SPECIFIED,exp,"CB SELL STOP") && RetOk();
   if(!oks)
     {
      c_order_fail++; c_orphan++;
      Print("[CB] FALHA SellStop retcode=",trade.ResultRetcode()," ",trade.ResultRetcodeDescription()," -> cancelando perna Buy (sem exposicao unilateral)");
      CancelPendings("par incompleto");
      return;
     }
   c_armed++; g_events_today++; g_fills_cycle=0; g_armed_time=TimeCurrent();
   g_need_reset=true; g_neutral_bars=0; g_hh=hh; g_ll=ll; g_dir_cycle=dir;
   Print("[CB] ARMADO range=",DoubleToString(g_last_range,0),"pts atr=",DoubleToString(g_last_atr,0),"pts spread=",spr," buy=",buyp," sell=",sellp);
  }

//================================ GERENCIAMENTO ========================
void ManagePositions()
  {
   for(int i=PositionsTotal()-1;i>=0;i--)
     {
      ulong t=PositionGetTicket(i);
      if(t==0) continue;
      if(PositionGetString(POSITION_SYMBOL)!=_Symbol || PositionGetInteger(POSITION_MAGIC)!=InpMagic) continue;
      long type=PositionGetInteger(POSITION_TYPE);
      double op=PositionGetDouble(POSITION_PRICE_OPEN), sl=PositionGetDouble(POSITION_SL), tp=PositionGetDouble(POSITION_TP);
      double pl=PositionGetDouble(POSITION_PROFIT)+PositionGetDouble(POSITION_SWAP);
      datetime ot=(datetime)PositionGetInteger(POSITION_TIME);

      if(InpEmergencyLossUSD>0 && pl<=-InpEmergencyLossUSD)
        { c_emerg++; Print("[CB] EMERGENCIA fecha ticket ",t," pl=",DoubleToString(pl,2)); trade.PositionClose(t); continue; }
      if(InpMaxHoldMin>0 && TimeCurrent()-ot>=InpMaxHoldMin*60)
        { c_timeout++; Print("[CB] TEMPO fecha ticket ",t); trade.PositionClose(t); continue; }

      double bid=SymbolInfoDouble(_Symbol,SYMBOL_BID), ask=SymbolInfoDouble(_Symbol,SYMBOL_ASK);
      double stl=(double)SymbolInfoInteger(_Symbol,SYMBOL_TRADE_STOPS_LEVEL)*_Point;

      if(InpInvalidateFrac>0 && g_hh>g_ll)
        {
         double w=g_hh-g_ll;
         bool inv=(type==POSITION_TYPE_BUY)?(bid<=g_hh-InpInvalidateFrac*w):(ask>=g_ll+InpInvalidateFrac*w);
         if(inv){ c_invalid++; Print("[CB] INVALIDACAO logica: preco voltou p/ dentro da faixa; fecha ticket ",t); trade.PositionClose(t); continue; }
        }
      if(InpBEStartPts>0)
        {
         if(type==POSITION_TYPE_BUY && (bid-op)/_Point>=InpBEStartPts)
           { double n=TickNorm(op+InpBEOffsetPts*_Point); if((sl==0||n>sl) && bid-n>=stl) trade.PositionModify(t,n,tp); }
         if(type==POSITION_TYPE_SELL && (op-ask)/_Point>=InpBEStartPts)
           { double n=TickNorm(op-InpBEOffsetPts*_Point); if((sl==0||n<sl) && n-ask>=stl) trade.PositionModify(t,n,tp); }
         sl=PositionGetDouble(POSITION_SL);
        }
      if(!InpTrailEnabled) continue;
      if(type==POSITION_TYPE_BUY)
        {
         if((bid-op)/_Point < InpTrailStartPts) continue;
         double nsl=TickNorm(bid-InpTrailDistPts*_Point);
         if(nsl>op && (sl==0 || nsl>=sl+InpTrailStepPts*_Point) && bid-nsl>=stl)
            if(!trade.PositionModify(t,nsl,tp)) Print("[CB] trailing rejeitado BUY ",trade.ResultRetcode());
        }
      else
        {
         if((op-ask)/_Point < InpTrailStartPts) continue;
         double nsl=TickNorm(ask+InpTrailDistPts*_Point);
         if(nsl<op && (sl==0 || nsl<=sl-InpTrailStepPts*_Point) && nsl-ask>=stl)
            if(!trade.PositionModify(t,nsl,tp)) Print("[CB] trailing rejeitado SELL ",trade.ResultRetcode());
        }
     }
  }

//================================ CSV ==================================
void CsvLog(string line)
  {
   if(!InpWriteCSV) return;
   if(g_csv=="") g_csv="CB_"+(string)InpMagic+"_trades.csv";
   bool fresh=!FileIsExist(g_csv,FILE_COMMON);
   int h=FileOpen(g_csv,FILE_WRITE|FILE_READ|FILE_TXT|FILE_ANSI|FILE_COMMON|FILE_SHARE_READ);
   if(h==INVALID_HANDLE) return;
   FileSeek(h,0,SEEK_END);
   if(fresh) FileWriteString(h,"schema=1;time;dir;volume;price;profit;commission;swap;reason;range_pts;atr_pts;spread_pts\r\n");
   FileWriteString(h,line+"\r\n");
   FileClose(h);
  }

void OnTradeTransaction(const MqlTradeTransaction &tr,const MqlTradeRequest &rq,const MqlTradeResult &rs)
  {
   if(tr.type!=TRADE_TRANSACTION_DEAL_ADD) return;
   if(!HistoryDealSelect(tr.deal)) return;
   if(HistoryDealGetInteger(tr.deal,DEAL_MAGIC)!=InpMagic) return;
   long entry=HistoryDealGetInteger(tr.deal,DEAL_ENTRY), dtype=HistoryDealGetInteger(tr.deal,DEAL_TYPE);
   if(entry==DEAL_ENTRY_IN)
     {
      if(dtype==DEAL_TYPE_BUY) c_fill_buy++; else c_fill_sell++;
      g_fills_cycle++;
      if(g_fills_cycle>=2){ c_double++; Print("[CB] DUPLA EXECUCAO no mesmo ciclo (OCO nao evitou a segunda perna)"); }
      CancelPendings("OCO");
     }
   else if(entry==DEAL_ENTRY_OUT || entry==DEAL_ENTRY_INOUT)
     {
      string reason="";
      switch((int)HistoryDealGetInteger(tr.deal,DEAL_REASON)){case DEAL_REASON_TP:reason="TP";break;case DEAL_REASON_SL:reason="SL/TRAIL";break;default:reason="OUTRO";}
      CsvLog(TimeToString((datetime)HistoryDealGetInteger(tr.deal,DEAL_TIME),TIME_DATE|TIME_SECONDS)+";"+(dtype==DEAL_TYPE_SELL?"BUY":"SELL")+";"
             +DoubleToString(HistoryDealGetDouble(tr.deal,DEAL_VOLUME),2)+";"+DoubleToString(HistoryDealGetDouble(tr.deal,DEAL_PRICE),_Digits)+";"
             +DoubleToString(HistoryDealGetDouble(tr.deal,DEAL_PROFIT),2)+";"+DoubleToString(HistoryDealGetDouble(tr.deal,DEAL_COMMISSION),2)+";"
             +DoubleToString(HistoryDealGetDouble(tr.deal,DEAL_SWAP),2)+";"+reason+";"+DoubleToString(g_last_range,0)+";"+DoubleToString(g_last_atr,0)+";"
             +(string)SymbolInfoInteger(_Symbol,SYMBOL_SPREAD));
     }
  }

//================================ EVENTOS ==============================
int OnInit()
  {
   if(InpCompBars<2 || InpAtrPeriod<2){ Print("[CB] parametros invalidos"); return INIT_PARAMETERS_INCORRECT; }
   g_hATR=iATR(_Symbol,PERIOD_M1,InpAtrPeriod);
   if(InpMicroTrend){ g_hMicro=iMA(_Symbol,PERIOD_M1,InpMicroEMA,0,MODE_EMA,PRICE_CLOSE); if(g_hMicro==INVALID_HANDLE) return INIT_FAILED; }
   if(InpRsiFilter){ g_hRsi=iRSI(_Symbol,PERIOD_M1,InpRsiPeriod,PRICE_CLOSE); if(g_hRsi==INVALID_HANDLE) return INIT_FAILED; }
   if(InpAdxMin>0){ g_hAdx=iADX(_Symbol,PERIOD_M1,InpAdxPeriod); if(g_hAdx==INVALID_HANDLE) return INIT_FAILED; }
   if(InpTrendFilter){ g_hEMA=iMA(_Symbol,InpTrendTF,InpTrendEMA,0,MODE_EMA,PRICE_CLOSE); if(g_hEMA==INVALID_HANDLE) return INIT_FAILED; }
   if(g_hATR==INVALID_HANDLE) return INIT_FAILED;
   g_day=0; NewDayCheck();
   trade.SetExpertMagicNumber(InpMagic);
   trade.SetDeviationInPoints(30);
   Print("[CB] INIT v0.10 | ",_Symbol," | comp ",InpCompBars,"barras<=",InpCompMaxRangeATR,"xATR(",InpAtrPeriod,") | TP=",InpTP_Pts," | SL=",(InpUseStopLoss?"ON":"OFF"),
         " | trail=",(InpTrailEnabled?"ON":"OFF")," | lote=",InpFixedLot," | HIPOTESE NAO COMPROVADA");
   return INIT_SUCCEEDED;
  }

void OnDeinit(const int reason)
  {
   Print("[CB] RESUMO armados=",c_armed," buyFill=",c_fill_buy," sellFill=",c_fill_sell," dupla=",c_double," expiradas=",c_expired,
         " emergencia=",c_emerg," tempo=",c_timeout," falhaOrdem=",c_order_fail," perna_orfa=",c_orphan," invalidacao=",c_invalid," bloqCusto=",c_costblock," bloqSpread=",c_spreadblock);
   if(g_hATR!=INVALID_HANDLE) IndicatorRelease(g_hATR);
   Comment("");
  }

void OnTick()
  {
   NewDayCheck();
   RecalcDaily();

   // 1) protecao/gestao de posicao (independe de sinal)
   int npos=OwnPositions();
   if(npos>0){ CancelPendings("posicao aberta"); ManagePositions(); return; }

   // 2) ordens pendentes sem posicao: perna isolada ou expiracao
   ulong pk[]; int npend=OwnPendings(pk);
   if(npend>0)
     {
      if(npend==1 && g_fills_cycle==0 && g_dir_cycle==0){ c_orphan++; CancelPendings("perna isolada"); }
      else if(TimeCurrent()-g_armed_time>InpExpirationMin*60+5){ c_expired++; CancelPendings("expirada"); }
      return;
     }

   // 3) nova barra: avalia compressao
   datetime b0=iTime(_Symbol,PERIOD_M1,0);
   if(b0==g_bar0) return;
   g_bar0=b0;

   double hh,ll,atr;
   bool comp=Compression(hh,ll,atr);
   if(g_need_reset)
     {
      if(comp) g_neutral_bars=0; else g_neutral_bars++;
      if(g_neutral_bars>=InpRearmNeutralBars) g_need_reset=false; else { g_block="aguardando fim do evento anterior"; return; }
     }

   g_block="";
   if(!comp){ g_block="sem compressao"; return; }
   if(g_halt){ g_block="limite diario"; return; }
   if(InpMaxTradesDay>0 && g_events_today>=InpMaxTradesDay){ g_block="max eventos/dia"; return; }
   if(!InSession()){ g_block="fora da sessao"; return; }
   if(SymbolInfoInteger(_Symbol,SYMBOL_SPREAD)>InpMaxSpreadPts){ c_spreadblock++; g_block="spread alto"; return; }
   if(!TerminalInfoInteger(TERMINAL_TRADE_ALLOWED) || !MQLInfoInteger(MQL_TRADE_ALLOWED)){ g_block="trade nao permitido"; return; }

   ArmBreakout(hh,ll);

   if(InpShowComment && !MQLInfoInteger(MQL_TESTER))
      Comment("CompressBreakout v0.10 (PESQUISA)\nPL dia: ",DoubleToString(g_daily_pl,2),"  eventos: ",g_events_today,
              "\nbloqueio: ",g_block,"\nfaixa: ",DoubleToString(g_last_range,0)," pts | ATR: ",DoubleToString(g_last_atr,0)," pts | SL: ",(InpUseStopLoss?"ON":"OFF"));
  }
//+------------------------------------------------------------------+
