//+------------------------------------------------------------------+
//| VectraGuard_FX.mq5                                               |
//| Sinais e análise do VectraGuard dentro do MT5, para forex e CFD  |
//| (pares de moedas, ouro, cripto, índices) em qualquer corretora.  |
//| O mesmo motor de sinais do app (estrutura de preço, sem repaint), |
//| tempos maiores, marcações, mercado agitado, calendário das moedas |
//| do ativo, diário dos sinais e — opcional — operação com trava de  |
//| segurança. Pips/pontos, moeda e lote lidos do próprio ativo.      |
//+------------------------------------------------------------------+
#property copyright "VectraGuard AI"
#property version   "1.00"
#property description "Sinais e análise do VectraGuard para forex, metais, cripto e índices."
#property description "Padrão: só sinais. Para operar, escolha o modo e libere a trava no painel."

#include "VG_Motor.mqh"
#include "VG_Ativo.mqh"
#include "VG_Dados.mqh"
#include "VG_Agitado.mqh"
#include "VG_Calendario.mqh"
#include "VG_Fluxo.mqh"
#include "VG_Diario.mqh"
#include "VG_Operacao.mqh"
#include "VG_Analise.mqh"
#include "VG_Visual.mqh"

//--- entradas
input group "Modo"
input VG_MODO InpModo              =VG_MODO_SINAIS; // Modo de trabalho
input bool    InpLiberarAoIniciar  =false;          // Operar: já carregar com a trava LIBERADA (cuidado)
input long    InpMagic             =880401;         // Número mágico (identifica as ordens deste EA)
input VG_UNID InpUnidade           =VG_UNID_AUTO;   // Unidade das distâncias (pips, pontos, preço)

input group "Sinais e filtros de qualidade"
input int     InpForcaMin          =0;              // Força mínima (0 = padrão do Vectra: 62, M1 = 72)
input bool    InpQualidade         =true;           // Só setups de qualidade (todos os tempos maiores a favor)
input double  InpCustoMaxPct      =10;             // Spread máximo aceito, em % do risco do sinal (padrão do Vectra: 10)
input bool    InpAvisarDescartados =false;          // Avisar também os padrões descartados (com o motivo)
input bool    InpExigirMarca       =false;          // Só sinais em marcação do gráfico (S/R, LTA/LTB, ontem, semana)
input bool    InpCenVarredura      =true;           // Cenário: varredura de liquidez
input bool    InpCenChoch          =true;           // Cenário: varredura + mudança de caráter
input bool    InpCenPullback       =true;           // Cenário: pullback ao nível rompido
input bool    InpCenReacao         =true;           // Cenário: reação em marcação
input int     InpAquecimento       =700;            // Velas lidas ao carregar (histórico do motor)

input group "Volume (de ticks)"
input double  InpVolumeRelMin      =0;              // Volume mínimo da vela do sinal (× média; 0 = desligado)

input group "Mercado agitado e calendário"
input bool    InpAgitado           =true;           // Vigiar mercado agitado (crash, disparada, vela de notícia)
input bool    InpPausaAgitado      =true;           // Não abrir operação com o mercado agitado
input int     InpPausaAgitadoNivel =2;              // A partir de qual nível pausa (1 atenção, 2 agitado, 3 crash)
input bool    InpCalendario        =true;           // Calendário econômico (países das moedas do ativo)
input bool    InpCalMedia          =false;          // Incluir eventos de importância média
input bool    InpPausaCal          =true;           // Não abrir operação perto de evento forte
input int     InpCalAntes          =10;             // Minutos antes do evento
input int     InpCalDepois         =5;              // Minutos depois do evento

input group "Trava de segurança e risco (0 = desligado)"
input double  InpLote              =0.01;           // Lote fixo
input double  InpRiscoReais        =0;              // Risco por operação, na moeda da conta (calcula o lote pelo stop; 0 = usa o lote fixo)
input double  InpLoteMax           =1;              // Lote máximo
input double  InpPerdaMaxDia       =0;              // Perda máxima do dia (moeda da conta)
input double  InpMetaGanhoDia      =0;              // Meta de ganho do dia (moeda da conta): para ao bater
input int     InpMaxOpsDia         =0;              // Máximo de operações por dia
input int     InpMaxPerdasSeguidas =0;              // Parar depois de X perdas seguidas
input double  InpSpreadMax         =0;              // Spread máximo, na unidade escolhida (pips/pontos)
input bool    InpUmaPosicao        =true;           // Uma posição por vez

input group "Horário (relógio do servidor)"
input bool    InpUsarJanela        =false;          // Só abrir operação dentro da janela
input string  InpHoraIni           ="09:00";        // Início da janela (ex.: abertura de Londres no servidor)
input string  InpHoraFim           ="20:00";        // Fim da janela
input bool    InpZerarFimDia       =false;          // Zerar a posição no fim do dia (evita swap e a virada do dia)
input string  InpHoraZerar         ="23:30";        // Horário de zerar

input group "Gestão da posição"
input bool    InpStopNaOrdem       =true;           // Enviar stop e alvo junto com a ordem (recomendado)
input double  InpParcialPct        =50;             // % realizado no alvo 1 (0 = sai tudo no alvo 1)
input bool    InpBreakEven         =true;           // No alvo 1, stop vai para a entrada
input int     InpStopTempo         =0;              // Stop de tempo: fecha se não chegar ao alvo 1 em N velas (0 = desligado)
input double  InpTrailingAtr       =0;              // Trailing depois do alvo 1, em ATR (0 = desligado)
input double  InpDesvio            =2;              // Desvio máximo de preço na execução, na unidade escolhida (pips/pontos)

input group "Custos"
input double  InpCustoContrato     =0;              // Comissão por lote, ida e volta (moeda da conta; o spread já entra no cálculo)

input group "Avisos"
input bool    InpAlertaTela        =true;           // Janela de alerta do MT5
input bool    InpSom               =true;           // Som
input bool    InpCelular           =false;          // Notificação no celular (MetaQuotes ID configurado no MT5)
input bool    InpEmail             =false;          // E-mail (configurado no MT5)

input group "Análise do Vectra (painel e avisos)"
input bool    InpPainelConsenso    =true;           // Painel: consenso dos indicadores (compra, venda, neutro)
input bool    InpPainelAguardar    =true;           // Painel: preços para aguardar (suportes, resistências, semana, ontem)
input bool    InpLeituraVela       =true;           // Leitura da vela ao passar o mouse (força, corpo, pavios, liquidez, volume)
input bool    InpAvisarConsenso    =false;          // Avisar quando o consenso vira compra ou venda
input bool    InpSilenciarFracos   =false;          // Não avisar sinal com confiança bem abaixo da média (precisa de 30+ parecidos)

input group "Desenhos opcionais no gráfico (tudo desligado = gráfico limpo)"
input bool    InpDesMM20           =false;          // Média móvel 20
input bool    InpDesMM50           =false;          // Média móvel 50
input bool    InpDesEMA20          =false;          // EMA 20
input bool    InpDesBB             =false;          // Bandas de Bollinger
input bool    InpDesVWAP           =false;          // VWAP do dia
input bool    InpDesKAMA           =false;          // KAMA
input bool    InpDesRSI            =false;          // RSI em faixa embaixo do gráfico
input bool    InpDesMACD           =false;          // MACD em faixa embaixo do gráfico
input int     InpIndVelas          =150;            // Quantas velas das linhas dos indicadores
input bool    InpDesBOS            =false;          // BOS / CHoCH (quebras de estrutura)
input bool    InpDesLiquidez       =false;          // Zona de liquidez (faixa de ~70% do volume e pico)
input int     InpLiqVelas          =100;            // Velas da zona de liquidez
input bool    InpDesAguardar       =false;          // Preços para aguardar como linhas
input bool    InpMarcarConsenso    =false;          // Marcar o gatilho do consenso na vela (◆)
input bool    InpMarcaDagua        =false;          // Marca d'água VECTRAGUARD

input group "Visual"
input bool    InpTema              =true;           // Tema VectraGuard no gráfico
input bool    InpPainel            =true;           // Painel
input bool    InpMarcas            =true;           // Desenhar marcações (S/R, LTA/LTB, ontem, semana)
input bool    InpPlano             =true;           // Desenhar o plano do último sinal
input int     InpHistSinais        =80;             // Quantos sinais antigos desenhar

input group "Teste"
input bool    InpDumpParidade      =false;          // (testador) gravar velas e sinais para conferir com o Vectra
input bool    InpFotoFinal         =false;          // (testador visual) manter os desenhos no fim do teste

//--- estado
string        g_sym,g_tf,g_ctxTf;
int           g_per,g_dig;
VGMotor       g_motor;
VGAtivo       g_at;
VGVies        g_vies[2];
int           g_nVies=0;
VGSerie       g_ctx;
bool          g_temCtx=false;
VGGuardaAgitado g_agit;
VGCalendario  g_cal;
VGDiario      g_diario;
VGOperacao    g_op;
VGVisual      g_vis;
bool          g_pronto=false;
bool          g_desenha=true;
datetime      g_ultAgit=0,g_ultPainel=0,g_ultTentativa=0;
bool          g_temUlt=false;
VGSinal       g_ult;
int           g_ultIdx=-1;
bool          g_ultFiltrado=false;
string        g_ultMotivoFiltro="";
string        g_ultAcao="";
VGFluxo       g_fluxoUlt,g_fluxoVela;
string        g_aviso="";
string        g_rej="";
int           g_sinaisRetro=0;
VGAnalise     g_an;
VGAlvos       g_alvos;
VGGatilho     g_gat[];
int           g_nGat=0;
int           g_postAnt=0;
int           g_aqIdx=0,g_aqTotal=0;
double        g_ultConf=-1,g_ultConfN=0,g_ultConfMedia=0;
string        g_ultConfComo="";
long          g_balaoT=0;
string        g_balaoTxt="";
datetime      g_ultSub=0,g_ultAguardar=0;
string        g_anLog[];
int           g_nAnLog=0;
long          g_mouseAnt=0;

//+------------------------------------------------------------------+
datetime Agora(void)
  {
   datetime t=TimeTradeServer();
   if(t==0) t=TimeCurrent();
   return t;
  }
int Minutos(const string hhmm)
  {
   string p[]; if(StringSplit(hhmm,':',p)!=2) return 0;
   return (int)StringToInteger(p[0])*60+(int)StringToInteger(p[1]);
  }
int CasasPreco(void)
  {
   const double ts=SymbolInfoDouble(g_sym,SYMBOL_TRADE_TICK_SIZE);
   if(ts<=0) return g_dig;
   int c=0; double x=ts;
   while(c<g_dig && MathAbs(x-MathRound(x))>1e-9) { x*=10; c++; }
   return c;
  }
string Px(const double p) { const double ts=SymbolInfoDouble(g_sym,SYMBOL_TRADE_TICK_SIZE); return VGFmt(ts>0 ? MathRound(p/ts)*ts : p,CasasPreco()); }
string Reais(const double v) { return g_at.Dinheiro(v); }

void Avisar(const string titulo,const string texto,const bool alarme=false)
  {
   const string msg=titulo+" — "+texto;
   Print(msg);
   if(MQLInfoInteger(MQL_TESTER)) return;
   if(InpAlertaTela) Alert(msg);
   else if(InpSom) PlaySound(alarme ? "timeout.wav" : "alert.wav");
   if(InpCelular) SendNotification(StringSubstr(msg,0,255));
   if(InpEmail) SendMail("VectraGuard · "+titulo,texto);
  }

bool CenarioLigado(const int c)
  {
   if(c==VG_SWEEP) return InpCenVarredura;
   if(c==VG_CHOCH) return InpCenChoch;
   if(c==VG_PULLBACK) return InpCenPullback;
   return InpCenReacao;
  }

// Filtros do EA além do motor (cenário, agressão, volume). Devolve o motivo, ou "" se passou.
string Filtro(const VGSinal &s,const VGFluxo &f)
  {
   if(!CenarioLigado(s.cenario)) return "cenário desligado";
   if(InpVolumeRelMin>0 && f.volRel>0 && f.volRel<InpVolumeRelMin) return "volume fraco ("+VGFmt(f.volRel,1)+"× a média)";
   return "";
  }

// Bloqueio vindo de mercado agitado ou calendário (vale só para abrir operação).
string BloqueioExterno(const datetime agora)
  {
   if(InpAgitado && InpPausaAgitado && g_agit.estado.nivel>=InpPausaAgitadoNivel)
      return StringFormat("%s",VG_NOME_AGITADO[g_agit.estado.nivel]);
   VGEvento e;
   if(InpCalendario && InpPausaCal && g_cal.EmJanela(agora,InpCalAntes,InpCalDepois,e))
      return "evento: "+e.pais+" · "+e.nome+" às "+TimeToString(e.t,TIME_MINUTES);
   return "";
  }

//+------------------------------------------------------------------+
//| Carga inicial                                                    |
//+------------------------------------------------------------------+
bool Carregar(void)
  {
   const long agora=(long)Agora();
   VGVela tmp[];
   // tempos maiores primeiro (o motor consulta a direção deles)
   for(int v=0;v<g_nVies;v++)
     {
      g_vies[v].Inicia(g_vies[v].s.tf);
      const int n=VGCopiaFechadas(g_sym,VGTfDe(g_vies[v].s.tf),0,600,agora,tmp);
      if(n<40) return false;
      for(int i=0;i<n;i++) g_vies[v].Add(tmp[i]);
     }
   if(g_temCtx)
     {
      g_ctx.Inicia(g_ctxTf);
      const int n=VGCopiaFechadas(g_sym,VGTfDe(g_ctxTf),0,600,agora,tmp);
      if(n<40) return false;
      for(int i=0;i<n;i++) g_ctx.Add(tmp[i]);
     }
   const int n=VGCopiaFechadas(g_sym,(ENUM_TIMEFRAMES)_Period,0,InpAquecimento,agora,tmp);
   if(n<80) return false;
   g_motor.Inicia(g_tf,SymbolInfoDouble(g_sym,SYMBOL_POINT),g_dig);
   g_motor.minForca=InpForcaMin; g_motor.qualidade=InpQualidade; g_motor.exigirMarca=InpExigirMarca; g_motor.custoMax=InpCustoMaxPct/100.0;
   g_motor.nVies=0; ArrayResize(g_motor.vies,0);
   for(int v=0;v<g_nVies;v++) g_motor.AddVies(GetPointer(g_vies[v]));
   g_motor.ctx=g_temCtx ? GetPointer(g_ctx) : NULL;
   g_sinaisRetro=0;
   g_nGat=0; ArrayResize(g_gat,0,256); g_postAnt=0; g_nAnLog=0; ArrayResize(g_anLog,0,1024);
   g_aqTotal=n;
   for(int i=0;i<n;i++) { g_aqIdx=i; NovaVela(tmp[i],false); }
   g_pronto=true;
   g_alvos.Prepara(g_motor,g_temCtx ? GetPointer(g_ctx) : NULL,g_tf,g_ctxTf);
   if(g_op.Recuperar()) Print("VectraGuard: reassumi a posição aberta #",g_op.pos.ticket);
   RedesenharTudo();
   Print(StringFormat("VectraGuard pronto: %s %s · %d velas · %d sinais no histórico · viés %s · S/R do %s",
                      g_sym,g_tf,n,g_sinaisRetro,g_nVies==2 ? g_vies[0].s.tf+"+"+g_vies[1].s.tf : g_nVies==1 ? g_vies[0].s.tf : "—",g_temCtx ? g_ctxTf : "—"));
   return true;
  }

//+------------------------------------------------------------------+
//| Análise (indicadores e consenso) numa vela fechada               |
//+------------------------------------------------------------------+
void AnalisaVela(const bool aoVivo)
  {
   if(!g_an.Calcula(g_motor.s,CasasPreco())) return;
   if(MQLInfoInteger(MQL_TESTER) && InpDumpParidade)
     {
      string z=IntegerToString(g_motor.s.Ultima())+";"+IntegerToString(g_an.compra)+";"+IntegerToString(g_an.venda)+";"+IntegerToString(g_an.neutro)+";"+IntegerToString(g_an.postura)+";"+(g_an.lateral ? "1" : "0")+";";
      for(int i=0;i<g_an.ni;i++) z+=g_an.it[i].id+":"+IntegerToString(g_an.it[i].v)+",";
      ArrayResize(g_anLog,g_nAnLog+1,1024); g_anLog[g_nAnLog++]=z;
     }
   const int p=g_an.postura;
   if(p!=g_postAnt)
     {
      if(p!=0)
        {
         VGGatilho g; g.t=g_motor.s.Ultima(); g.lado=p; g.preco=g_an.px; g.forca=g_an.alinh;
         g.por=""; g.res="";
         for(int i=0;i<g_an.ni;i++)
           {
            if(g_an.it[i].v==p) g.por+=(g.por!="" ? "\n" : "")+"• "+g_an.it[i].rotulo+": "+g_an.it[i].porque;
            else if(g_an.it[i].v==-p) g.res=VGJunta(g.res,g_an.it[i].rotulo+" contra");
           }
         if(g_an.lateral) g.res=VGJunta(g.res,"mercado lateral");
         ArrayResize(g_gat,g_nGat+1,256); g_gat[g_nGat++]=g;
         if(g_nGat>200) { for(int i=0;i<200;i++) g_gat[i]=g_gat[i+g_nGat-200]; g_nGat=200; ArrayResize(g_gat,200,256); }
         if(aoVivo)
           {
            Print("VectraGuard: consenso virou ",p>0 ? "COMPRA" : "VENDA"," em ",g_sym," ",g_tf," (",g_an.compra," compra × ",g_an.venda," venda de ",g_an.total,")");
            if(InpAvisarConsenso) Avisar("Consenso · "+(p>0 ? "COMPRA" : "VENDA")+" · "+g_sym+" "+g_tf,IntegerToString(g_an.compra)+" indicadores para compra × "+IntegerToString(g_an.venda)+" para venda de "+IntegerToString(g_an.total)+
                                         (g_an.lateral ? " · mercado lateral" : "")+" · "+g_an.Quem(p));
           }
        }
      g_postAnt=p;
     }
  }

//+------------------------------------------------------------------+
//| Uma vela fechada do período do gráfico                           |
//+------------------------------------------------------------------+
void NovaVela(const VGVela &v,const bool aoVivo)
  {
   // primeiro avalia os sinais antigos com esta vela, depois roda o motor nela
   const int fim=g_diario.Avalia(v);
   if(fim>0 && aoVivo && g_desenha) RedesenharSinais();
   VGSinal s;
   const bool saiu=g_motor.Add(v,s);
   const long agora=(long)Agora();
   if(aoVivo || g_aqIdx>=g_aqTotal-300) AnalisaVela(aoVivo);
   // padrão que apareceu mas não virou sinal: fica no log e no painel (antes sumia sem aviso)
   if(g_motor.rejNovo)
     {
      g_motor.rejNovo=false;
      if(aoVivo)
        {
         g_rej=TimeToString((datetime)g_motor.rejT,TIME_MINUTES)+" "+g_motor.rej;
         Print("VectraGuard: padrão descartado ",g_sym," ",g_tf," ",g_rej);
         if(InpAvisarDescartados) Avisar("Descartado · "+g_sym+" "+g_tf,g_rej);
        }
     }
   if(!saiu) return;
   const int idx=g_motor.s.n-1;
   const long atraso=agora-(s.t+g_per);
   // só vale entrar enquanto a vela de entrada não andou (mesma janela do Vectra: M1 25 s, M5 60 s, M15+ 90 s)
   const bool fresco=aoVivo && atraso<=MathMin(90,MathMax(25,(long)(g_per*0.2)));
   // visto ao vivo mas depois da janela de entrada (EA ocupado ou dado atrasado): avisa mesmo assim, só que não opera
   const bool vivo=aoVivo && atraso<=2*g_per;
   VGFluxo f; f.ok=false; f.volRel=0; f.saldoPct=0;
   if(aoVivo || (!MQLInfoInteger(MQL_TESTER) && idx>=g_motor.s.n-3)) f=VGFluxoVela(g_sym,g_motor.s,idx);
   string filtro=Filtro(s,f);
   // confiança aprendida só com sinais anteriores já resolvidos (igual ao Laboratório de sinais do Vectra)
   g_ultConf=-1; g_ultConfN=0; g_ultConfMedia=0; g_ultConfComo="";
   bool fraco=false;
   if(vivo)
     {
      double pc,nc,md; string como;
      if(VGConfianca(g_diario,s.cenario,s.t,pc,nc,md,como)) { g_ultConf=pc; g_ultConfN=nc; g_ultConfMedia=md; fraco=nc>=30 && pc<md-0.12; }
      else g_ultConfN=nc;
      g_ultConfComo=como;
      if(fraco && InpSilenciarFracos && filtro=="") filtro="confiança baixa ("+IntegerToString((int)MathRound(pc*100))+"% contra média de "+IntegerToString((int)MathRound(md*100))+"%)";
     }
   g_diario.Add(s,!vivo,filtro!="");
   if(!vivo) g_sinaisRetro++;
   g_temUlt=true; g_ult=s; g_ultIdx=idx; g_ultFiltrado=filtro!=""; g_ultMotivoFiltro=filtro; g_fluxoUlt=f; g_ultAcao="";
   if(!vivo) return;
   if(g_desenha) { RedesenharSinais(); g_vis.Plano(s,g_per,CasasPreco(),InpPlano); }
   const string lado=s.lado>0 ? "COMPRA" : "VENDA";
   const string conf=g_ultConf>=0 ? " · confiança "+IntegerToString((int)MathRound(g_ultConf*100))+"% ("+IntegerToString((int)g_ultConfN)+" parecidos)" : " · confiança: sem histórico suficiente";
   const string resumo=VGNomeCenario(s.cenario)+(s.temMarca ? " em "+s.marcaTipo : "")+" · força "+IntegerToString(s.forca)+
                       " · entrada "+Px(s.entrada)+" · stop "+Px(s.stop)+" · alvo "+Px(s.alvo1)+conf;
   if(filtro!="")
     {
      g_ultAcao="não avisado: "+filtro;
      Print("VectraGuard: sinal ",lado," filtrado (",filtro,") — ",resumo);
      return;
     }
   string acao="";
   if(!fresco) acao="chegou com "+IntegerToString((int)atraso)+" s de atraso: não operado";
   else if(InpModo!=VG_MODO_SINAIS)
     {
      string motivo;
      if(g_op.Pode(s,BloqueioExterno((datetime)agora),(datetime)agora,motivo))
        {
         string msg;
         if(g_op.Abrir(s,agora,msg)) acao=msg; else acao="não abriu: "+msg;
        }
      else acao="não operado: "+motivo;
     }
   g_ultAcao=acao;
   Avisar(lado+" · "+g_sym+" "+g_tf,resumo+(acao!="" ? " · "+acao : ""));
  }

//+------------------------------------------------------------------+
//| Ciclo: velas novas, mercado agitado, calendário, painel          |
//+------------------------------------------------------------------+
void AtualizarSerie(VGSerie &s,const long agora)
  {
   VGVela tmp[];
   const int n=VGCopiaFechadas(g_sym,VGTfDe(s.tf),s.Ultima(),0,agora,tmp);
   for(int i=0;i<n;i++) s.Add(tmp[i]);
  }

void Ciclo(void)
  {
   const datetime agora=Agora();
   if(!g_pronto)
     {
      if(agora-g_ultTentativa<2) return;
      g_ultTentativa=agora;
      if(!Carregar()) return;
     }
   g_op.NovoDia(agora);
   // velas novas: só quando a próxima vela do gráfico já deve ter fechado
   const long ult=g_motor.s.Ultima();
   if((long)agora>=ult+2*g_per)
     {
      for(int v=0;v<g_nVies;v++)
        {
         VGVela tmp[];
         const int n=VGCopiaFechadas(g_sym,VGTfDe(g_vies[v].s.tf),g_vies[v].s.Ultima(),0,(long)agora,tmp);
         for(int i=0;i<n;i++) g_vies[v].Add(tmp[i]);
        }
      if(g_temCtx) AtualizarSerie(g_ctx,(long)agora);
      VGVela nv[];
      const int n=VGCopiaFechadas(g_sym,(ENUM_TIMEFRAMES)_Period,ult,0,(long)agora,nv);
      for(int i=0;i<n;i++) NovaVela(nv[i],i==n-1);
      if(n>0)
        {
         g_fluxoVela=VGFluxoVela(g_sym,g_motor.s,g_motor.s.n-1);
         g_alvos.Prepara(g_motor,g_temCtx ? GetPointer(g_ctx) : NULL,g_tf,g_ctxTf);
         if(g_desenha && InpMarcas) g_vis.Marcas(g_motor,CasasPreco());
         if(g_desenha) DesenhaAnalise();
        }
     }
   // mercado agitado (a cada 8 s)
   if(InpAgitado && agora-g_ultAgit>=8)
     {
      g_ultAgit=agora;
      g_agit.Olhar(g_sym,(long)agora);
      if(g_agit.novoAviso)
        {
         const string lado=g_agit.estado.dir>0 ? " (alta)" : g_agit.estado.dir<0 ? " (queda)" : "";
         const bool comPos=g_op.pos.ativa;
         Avisar("⚠ "+VG_NOME_AGITADO[g_agit.estado.nivel]+" · "+g_sym+lado,g_agit.estado.motivos+
                (comPos ? " — há posição aberta deste EA. Veja se quer zerar." : " — pode haver derrapagem e spread maior ao entrar."),comPos);
        }
      if(g_desenha) g_vis.Faixa(g_agit.estado.nivel,VG_NOME_AGITADO[g_agit.estado.nivel]+" · "+g_agit.estado.motivos);
     }
   if(InpCalendario && (agora%60)>=20) g_cal.Atualiza(agora);   // longe do fechamento das velas: a leitura pode demorar
   // aviso: mercado fechado (fim de semana / feriado da corretora)
   g_aviso="";
   if(!MQLInfoInteger(MQL_TESTER))
     {
      MqlDateTime dt; TimeToStruct(agora,dt);
      datetime de,ate; bool aberto=false;
      for(int q=0;q<10 && SymbolInfoSessionTrade(g_sym,(ENUM_DAY_OF_WEEK)dt.day_of_week,q,de,ate);q++)
        {
         const long sm=(long)dt.hour*3600+dt.min*60+dt.sec;
         if(sm>=(long)de && sm<(long)ate) { aberto=true; break; }
        }
      if(!aberto) g_aviso="Mercado fechado agora para "+g_sym+" (sessão da corretora).";
     }
   if(g_desenha && InpDesAguardar && agora-g_ultAguardar>=15) { g_ultAguardar=agora; g_alvos.Monta(PrecoAgora(),4); g_vis.Aguardar(g_alvos,g_motor.s,true); }
   // faixas de RSI/MACD: se o gráfico ainda não estava pronto quando desenhou, tenta de novo
   if(g_desenha && g_an.ok && (InpDesRSI || InpDesMACD) && !g_vis.csOk) g_vis.SubJanela(g_an,InpDesRSI,InpDesMACD,PrecoAgora());
   if(g_desenha && agora!=g_ultPainel) { g_ultPainel=agora; Painel(); }
  }

//+------------------------------------------------------------------+
//| Desenho                                                          |
//+------------------------------------------------------------------+
void RedesenharSinais(void)
  {
   g_vis.Apaga("s_"); g_vis.Apaga("f_");
   const int de=MathMax(0,g_diario.n-InpHistSinais);
   for(int i=de;i<g_diario.n;i++)
     {
      const VGRegistro r=g_diario.r[i];
      // vela do sinal (para posicionar a seta)
      int lo=0,hi=g_motor.s.n-1,k=-1;
      while(lo<=hi) { const int m=(lo+hi)>>1; if(g_motor.s.b[m].t==r.s.t) { k=m; break; } if(g_motor.s.b[m].t<r.s.t) lo=m+1; else hi=m-1; }
      if(k<0) continue;
      g_vis.Sinal(r.s,g_motor.s.b[k].h,g_motor.s.b[k].l,g_per,r.estado,r.filtrado,CasasPreco());
     }
  }

void RedesenharTudo(void)
  {
   if(!g_desenha) return;
   RedesenharSinais();
   if(InpMarcas) g_vis.Marcas(g_motor,CasasPreco());
   if(g_temUlt) g_vis.Plano(g_ult,g_per,CasasPreco(),InpPlano && g_motor.s.n-1-g_ultIdx<=24);
   DesenhaAnalise();
   Painel();
   ChartRedraw();
  }

double PrecoAgora(void)
  {
   double p=SymbolInfoDouble(g_sym,SYMBOL_LAST);
   if(p<=0) p=SymbolInfoDouble(g_sym,SYMBOL_BID);
   if(p<=0 && g_motor.s.n>0) p=g_motor.s.b[g_motor.s.n-1].c;
   return p;
  }

void CurvaInd(const string nome,const bool liga,const double &v[],const color c,const ENUM_LINE_STYLE st,const string dica,const bool quebraDia=false)
  {
   if(!liga) { g_vis.Apaga(nome); return; }
   g_vis.Curva(nome,v,g_an.tj,g_an.m,InpIndVelas,c,st,1,dica,quebraDia);
  }

// Desenhos opcionais da análise (cada um só aparece se ligado nas entradas)
void DesenhaAnalise(void)
  {
   if(!g_desenha || !g_pronto) return;
   if(g_an.ok)
     {
      CurvaInd("i_m20_",InpDesMM20,g_an.sma20,VG_AMBER,STYLE_SOLID,"Média 20");
      CurvaInd("i_m50_",InpDesMM50,g_an.sma50,VG_BLUE,STYLE_SOLID,"Média 50");
      CurvaInd("i_e20_",InpDesEMA20,g_an.ema20,C'255,214,120',STYLE_SOLID,"EMA 20");
      CurvaInd("i_kama_",InpDesKAMA,g_an.kama,C'190,130,255',STYLE_SOLID,"KAMA");
      CurvaInd("i_vwap_",InpDesVWAP,g_an.vwap,VG_INK,STYLE_DOT,"VWAP do dia",true);
      CurvaInd("i_bbu_",InpDesBB,g_an.bbU,C'92,108,130',STYLE_SOLID,"Bollinger superior");
      CurvaInd("i_bbm_",InpDesBB,g_an.bbM,C'70,86,104',STYLE_DOT,"Bollinger média");
      CurvaInd("i_bbl_",InpDesBB,g_an.bbL,C'92,108,130',STYLE_SOLID,"Bollinger inferior");
      if(InpDesBOS) g_vis.Estrutura(g_an,4,CasasPreco()); else g_vis.Apaga("e_");
      g_vis.SubJanela(g_an,InpDesRSI,InpDesMACD,PrecoAgora());
     }
   g_vis.Liquidez(g_motor.s,InpLiqVelas,g_motor.point,InpDesLiquidez);
   g_alvos.Monta(PrecoAgora(),4);
   g_vis.Aguardar(g_alvos,g_motor.s,InpDesAguardar);
   g_vis.MarcaDagua(InpMarcaDagua);
   g_vis.Apaga("c_");
   if(InpMarcarConsenso)
     {
      const int de=MathMax(0,g_nGat-InpHistSinais);
      for(int i=de;i<g_nGat;i++)
        {
         int lo=0,hi=g_motor.s.n-1,k=-1;
         while(lo<=hi) { const int m=(lo+hi)>>1; if(g_motor.s.b[m].t==g_gat[i].t) { k=m; break; } if(g_motor.s.b[m].t<g_gat[i].t) lo=m+1; else hi=m-1; }
         if(k>=0) g_vis.Gatilho(g_gat[i],g_motor.s.b[k].h,g_motor.s.b[k].l,g_per);
        }
     }
  }

// Leitura da vela sob o mouse
// a vela k tem sinal ou gatilho do consenso desenhado?
bool TemMarca(const int k)
  {
   const long t=g_motor.s.b[k].t;
   if(InpMarcarConsenso) for(int i=g_nGat-1;i>=0;i--) if(g_gat[i].t==t) return true;
   for(int i=g_diario.n-1;i>=MathMax(0,g_diario.n-InpHistSinais);i--) if(g_diario.r[i].s.t==t) return true;
   return false;
  }
// explicação completa do sinal e do consenso desta vela (vai no balão: a dica nativa do MT5 corta texto longo)
string ExtrasVela(const int k)
  {
   const long t=g_motor.s.b[k].t;
   string x="";
   for(int i=g_diario.n-1;i>=MathMax(0,g_diario.n-InpHistSinais);i--)
      if(g_diario.r[i].s.t==t) { x+="\n \n"+g_vis.DicaSinal(g_diario.r[i].s,g_diario.r[i].estado,g_diario.r[i].filtrado); break; }
   if(InpMarcarConsenso) for(int i=g_nGat-1;i>=0;i--) if(g_gat[i].t==t) { x+="\n \n"+VGVisual::DicaGatilho(g_gat[i]); break; }
   return x;
  }

void MouseVela(const int x,const int y)
  {
   if(!g_desenha || !g_pronto || !InpLeituraVela) return;
   if(x<g_vis.px0+g_vis.S(335) && y<g_vis.py0+g_vis.cvH+g_vis.S(40)) { g_vis.ApagaBalao(); g_balaoT=0; return; }
   datetime t; double pr; int sub;
   if(!ChartXYToTimePrice(0,x,y,sub,t,pr) || sub!=0) { g_vis.ApagaBalao(); g_balaoT=0; return; }
   int lo=0,hi=g_motor.s.n-1,k=-1;
   while(lo<=hi) { const int m=(lo+hi)>>1; if(g_motor.s.b[m].t<=(long)t) { k=m; lo=m+1; } else hi=m-1; }
   if(k<0 || (long)t>=g_motor.s.b[k].t+g_per) { g_vis.ApagaBalao(); g_balaoT=0; return; }
   // com seta de sinal ou losango de consenso na vela, a área do mouse vai até eles
   const bool marca=TemMarca(k);
   const double folga=MathMax(g_an.ok ? g_an.atr*(marca ? 1.6 : 0.4) : 0.0,g_motor.point*2)+(marca ? (g_motor.s.b[k].h-g_motor.s.b[k].l)*0.8 : 0.0);
   if(pr<g_motor.s.b[k].l-folga || pr>g_motor.s.b[k].h+folga) { g_vis.ApagaBalao(); g_balaoT=0; return; }
   if(g_motor.s.b[k].t!=g_balaoT)
     {
      int sc;
      g_balaoTxt=VGLeVela(g_motor.s,k,g_at.unid,CasasPreco(),sc,g_at.unidNome,g_at.unidCasas)+ExtrasVela(k);
      g_balaoT=g_motor.s.b[k].t;
     }
   g_vis.Balao(g_balaoTxt,x,y);
  }

void Linha(VGLinha &l[],int &n,const string txt,const color c,const int estilo=0,const string dir="",const color cd=clrNONE)
  {
   ArrayResize(l,n+1,32);
   l[n].txt=txt; l[n].cor=c; l[n].estilo=estilo; l[n].dir=dir; l[n].corDir=cd==clrNONE ? c : cd; n++;
  }

string Seta(const int d) { return d>0 ? "▲ alta" : d<0 ? "▼ baixa" : "— lateral"; }
color  CorDir(const int d) { return d>0 ? VG_GREEN : d<0 ? VG_RED : VG_MUTED; }

void Painel(void)
  {
   if(!InpPainel) return;
   VGLinha l[]; int n=0;
   const datetime agora=Agora();
   const int cp=CasasPreco();
   if(!g_pronto)
     {
      Linha(l,n,"Carregando o histórico do ativo…",VG_INK2);
      g_vis.Painel(g_sym,g_tf,"CARREGANDO",VG_MUTED,l,n);
      return;
     }
   // leitura
   string direcoes="";
   Linha(l,n,"LEITURA",VG_MUTED,1);
   for(int v=0;v<g_nVies;v++)
     {
      const int d=g_vies[v].Dir((long)agora);
      Linha(l,n,"Direção "+g_vies[v].s.tf,VG_INK2,0,Seta(d),CorDir(d));
     }
   Linha(l,n,"Estrutura "+g_tf,VG_INK2,0,Seta(g_motor.tend),CorDir(g_motor.tend));
   const double atr=g_motor.s.n>15 ? VGAtr(g_motor.s.b,0,g_motor.s.n-1,14) : 0;
   Linha(l,n,"ATR(14)",VG_INK2,0,g_at.Dist(atr),VG_INK2);
   {
    const double spr=SymbolInfoDouble(g_sym,SYMBOL_ASK)-SymbolInfoDouble(g_sym,SYMBOL_BID);
    if(spr>0) Linha(l,n,"Spread agora",VG_INK2,0,g_at.Dist(spr)+(atr>0 ? " ("+IntegerToString((int)MathRound(spr/atr*100))+"% do ATR)" : ""),atr>0 && spr/atr>0.15 ? VG_AMBER : VG_INK2);
   }
   if(g_fluxoVela.ok) Linha(l,n,"Agressão (última vela)",VG_INK2,0,VGFluxoTxt(g_fluxoVela),g_fluxoVela.saldoPct>=0 ? VG_GREEN : VG_RED);
   if(g_fluxoVela.volRel>0) Linha(l,n,"Volume (última vela)",VG_INK2,0,VGFmt(g_fluxoVela.volRel,1)+"× a média",g_fluxoVela.volRel>=1.5 ? VG_AMBER : VG_INK2);
   // consenso dos indicadores (as regras do Vectra: cada indicador é uma regra simples e visível)
   if(InpPainelConsenso && g_an.ok)
     {
      const int pst=g_an.postura;
      Linha(l,n,"CONSENSO DOS INDICADORES",VG_MUTED,1,pst>0 ? "COMPRA" : pst<0 ? "VENDA" : "NEUTRO",CorDir(pst));
      Linha(l,n,"▲ "+IntegerToString(g_an.compra)+"    ▼ "+IntegerToString(g_an.venda)+"    — "+IntegerToString(g_an.neutro)+"   de "+IntegerToString(g_an.total),VG_INK2,0,
            g_an.lateral ? "lateral" : "tendência",g_an.lateral ? VG_AMBER : VG_INK2);
      if(g_an.compra>0) Linha(l,n,"▲ "+g_an.Quem(1),VG_GREEN,3);
      if(g_an.venda>0) Linha(l,n,"▼ "+g_an.Quem(-1),VG_RED,3);
      if(g_an.alerta) Linha(l,n,g_an.alertaTxt,VG_AMBER,3);
      else if(g_an.lateral) Linha(l,n,"Mercado lateral: o consenso exige 75% de acordo.",VG_MUTED,3);
      if(g_nGat>0)
        {
         int lo=0,hi=g_motor.s.n-1,k=-1;
         while(lo<=hi) { const int m=(lo+hi)>>1; if(g_motor.s.b[m].t==g_gat[g_nGat-1].t) { k=m; break; } if(g_motor.s.b[m].t<g_gat[g_nGat-1].t) lo=m+1; else hi=m-1; }
         if(k>=0) Linha(l,n,"Último gatilho: "+(g_gat[g_nGat-1].lado>0 ? "COMPRA" : "VENDA"),VG_MUTED,3,"há "+IntegerToString(g_motor.s.n-1-k)+" vela(s)",VG_MUTED);
        }
     }
   // sinal
   Linha(l,n,"ÚLTIMO SINAL",VG_MUTED,1,g_temUlt ? "há "+IntegerToString(g_motor.s.n-1-g_ultIdx)+" vela(s)" : "",VG_MUTED);
   if(g_temUlt)
     {
      const bool compra=g_ult.lado>0;
      int est=0; for(int i=g_diario.n-1;i>=0;i--) if(g_diario.r[i].s.id==g_ult.id) { est=g_diario.r[i].estado; break; }
      Linha(l,n,(compra ? "COMPRA" : "VENDA")+" · "+VGNomeCenario(g_ult.cenario),g_ultFiltrado ? VG_MUTED : (compra ? VG_GREEN : VG_RED),2,"força "+IntegerToString(g_ult.forca),VG_INK);
      Linha(l,n,"Entrada "+Px(g_ult.entrada)+"   Stop "+Px(g_ult.stop),VG_INK2,0,"risco "+g_at.Dist(MathAbs(g_ult.entrada-g_ult.stop)),VG_MUTED);
      Linha(l,n,"Alvo 1 "+Px(g_ult.alvo1)+"   Alvo 2 "+Px(g_ult.alvo2),VG_INK2,0,est>0 ? "✓ alvo 1" : est<0 ? "✕ stop" : "em aberto",est>0 ? VG_GREEN : est<0 ? VG_RED : VG_CYAN);
      if(g_ultConf>=0) Linha(l,n,"Confiança estimada",VG_INK2,0,IntegerToString((int)MathRound(g_ultConf*100))+"% ("+IntegerToString((int)g_ultConfN)+" parecidos)",g_ultConf>=g_ultConfMedia ? VG_GREEN : VG_AMBER);
      else if(g_ultConfComo!="") Linha(l,n,"Confiança: "+g_ultConfComo,VG_MUTED,3);
      string ls[]; const int nl=StringSplit(g_ult.motivos,'\n',ls);
      int mostrados=0;
      for(int i=1;i<nl && mostrados<3;i++)
        {
         const int p=StringFind(ls[i],"|"); const int pt=p>=0 ? (int)StringToInteger(StringSubstr(ls[i],p+1)) : 0;
         if(pt==0) continue;
         Linha(l,n,"· "+StringSubstr(ls[i],0,p),VG_MUTED,3,(pt>0 ? "+" : "")+IntegerToString(pt),pt>0 ? VG_GREEN : VG_RED);
         mostrados++;
        }
      if(g_ultFiltrado) Linha(l,n,"Filtrado: "+g_ultMotivoFiltro,VG_AMBER,3);
      else if(g_ultAcao!="") Linha(l,n,g_ultAcao,VG_AMBER,3);
     }
   else Linha(l,n,"Nenhum sinal no histórico carregado.",VG_MUTED,3);
   if(g_rej!="") Linha(l,n,"Descartado: "+g_rej,VG_MUTED,3);
   // preços para aguardar
   if(InpPainelAguardar && g_alvos.pronto)
     {
      const double prc=PrecoAgora();
      g_alvos.Monta(prc,2);
      if(g_alvos.nout>0)
        {
         Linha(l,n,"PREÇOS PARA AGUARDAR",VG_MUTED,1,"",VG_MUTED);
         for(int i=g_alvos.nout-1;i>=0;i--)
           {
            const VGAlvo x=g_alvos.out[i];
            if(x.lado<0) continue;
            string est=""; for(int q=0;q<x.forca;q++) est+="★";
            Linha(l,n,"Venda "+Px(x.preco)+" "+est+" · "+x.origens,C'200,110,120',3,g_at.Dist(x.preco-prc,true),VG_MUTED);
           }
         Linha(l,n,"● agora "+Px(prc),VG_INK2,3);
         for(int i=0;i<g_alvos.nout;i++)
           {
            const VGAlvo x=g_alvos.out[i];
            if(x.lado>0) continue;
            string est=""; for(int q=0;q<x.forca;q++) est+="★";
            Linha(l,n,"Compra "+Px(x.preco)+" "+est+" · "+x.origens,C'90,170,140',3,g_at.Dist(x.preco-prc,true),VG_MUTED);
           }
        }
     }
   // mercado
   Linha(l,n,"MERCADO",VG_MUTED,1);
   const int nv=g_agit.estado.nivel;
   Linha(l,n,"Agitação",VG_INK2,0,VG_NOME_AGITADO[nv],nv>=3 ? VG_RED : nv>=2 ? C'255,140,90' : nv>=1 ? VG_AMBER : VG_GREEN);
   if(nv>0) Linha(l,n,g_agit.estado.motivos,VG_AMBER,3);
   if(InpCalendario)
     {
      VGEvento e;
      if(MQLInfoInteger(MQL_TESTER)) Linha(l,n,"Calendário",VG_INK2,0,"indisponível no testador",VG_MUTED);
      else if(!g_cal.disponivel) Linha(l,n,"Calendário",VG_INK2,0,"sem dados da corretora",VG_MUTED);
      else if(g_cal.Proximo(agora,InpCalDepois,e))
        {
         const long dm=((long)e.t-(long)agora)/60;
         const string quando=dm>=0 ? (dm<60 ? "em "+IntegerToString(dm)+" min" : TimeToString(e.t,TIME_MINUTES)+(e.t/86400!=agora/86400 ? " (amanhã)" : "")) : "agora";
         Linha(l,n,e.pais+" · "+e.nome,dm<=InpCalAntes ? VG_AMBER : VG_INK2,0,quando,dm<=InpCalAntes ? VG_AMBER : VG_MUTED);
        }
      else Linha(l,n,"Calendário",VG_INK2,0,"sem evento forte",VG_MUTED);
     }
   // operação
   string pill="SÓ SINAIS"; color cp2=VG_CYAN;
   if(InpModo==VG_MODO_SIMULADO) { pill="SIMULADO"; cp2=VG_BLUE; }
   if(InpModo==VG_MODO_OPERAR) { pill=g_op.liberado ? "OPERANDO" : "TRAVADO"; cp2=g_op.liberado ? VG_GREEN : VG_AMBER; }
   if(InpModo!=VG_MODO_SINAIS)
     {
      Linha(l,n,"OPERAÇÃO",VG_MUTED,1,InpModo==VG_MODO_SIMULADO ? "no papel" : "",VG_MUTED);
      if(g_op.pos.ativa)
        {
         const double fl=g_op.Flutuante();
         Linha(l,n,(g_op.pos.lado>0 ? "Comprado " : "Vendido ")+g_at.Lote(g_op.pos.lotes)+" @ "+Px(g_op.pos.entrada),g_op.pos.lado>0 ? VG_GREEN : VG_RED,0,Reais(fl),fl>=0 ? VG_GREEN : VG_RED);
         Linha(l,n,"Stop "+Px(g_op.pos.stop)+"   Alvo "+Px(g_op.pos.parcial ? g_op.pos.alvo2 : g_op.pos.alvo1)+(g_op.pos.parcial ? "  (parcial feita)" : ""),VG_INK2,3);
        }
      else Linha(l,n,"Sem posição",VG_INK2);
      string lim="";
      if(InpMaxOpsDia>0) lim=IntegerToString(g_op.opsHoje)+"/"+IntegerToString(InpMaxOpsDia); else lim=IntegerToString(g_op.opsHoje);
      Linha(l,n,"Hoje: "+lim+" operação(ões)",VG_INK2,0,Reais(g_op.resultadoHoje),g_op.resultadoHoje>=0 ? VG_GREEN : VG_RED);
      if(g_op.perdasSeguidas>0) Linha(l,n,"Perdas seguidas",VG_INK2,0,IntegerToString(g_op.perdasSeguidas)+(InpMaxPerdasSeguidas>0 ? "/"+IntegerToString(InpMaxPerdasSeguidas) : ""),VG_AMBER);
      const string bx=BloqueioExterno(agora);
      if(bx!="") Linha(l,n,"Pausado: "+bx,VG_AMBER,3);
     }
   // diário
   int tot,alv; double sr; g_diario.Estat(-1,false,tot,alv,sr);
   int tv,av; double rv; g_diario.Estat(-1,true,tv,av,rv);
   Linha(l,n,"DIÁRIO DOS SINAIS",VG_MUTED,1,"alvo 1 × stop",VG_MUTED);
   if(tot>0)
      Linha(l,n,IntegerToString(tot)+" avaliados · acerto "+IntegerToString((int)MathRound(100.0*alv/tot))+"%",VG_INK2,0,(sr>=0 ? "+" : "")+VGFmt(sr/tot,2)+"R/sinal",sr>=0 ? VG_GREEN : VG_RED);
   else Linha(l,n,"Ainda sem sinais fechados",VG_MUTED,3);
   if(tv>0) Linha(l,n,"Ao vivo: "+IntegerToString(tv)+" · acerto "+IntegerToString((int)MathRound(100.0*av/tv))+"%",VG_INK2,3,(rv>=0 ? "+" : "")+VGFmt(rv/tv,2)+"R",rv>=0 ? VG_GREEN : VG_RED);
   if(g_aviso!="") { Linha(l,n,"",VG_MUTED,4); Linha(l,n,g_aviso,VG_AMBER,3); }
   // pouco espaço no gráfico (ou faixas de RSI/MACD ligadas): tira as linhas de detalhe, de baixo para cima, até caber
   {
    const int avail=(int)ChartGetInteger(0,CHART_HEIGHT_IN_PIXELS)-g_vis.py0-((InpDesRSI ? g_vis.S(70) : 0)+(InpDesMACD ? g_vis.S(84) : 0))-g_vis.S(44);
    while(!g_vis.recolhido && g_vis.AlturaLinhas(l,n)>avail)
      {
       int k=-1; for(int i=n-1;i>=0;i--) if(l[i].estilo==3) { k=i; break; }
       if(k<0) break;
       for(int i=k;i<n-1;i++) l[i]=l[i+1];
       n--;
      }
    // título de seção que ficou sem nenhuma linha embaixo também sai
    for(int i=n-1;i>=0;i--)
       if(l[i].estilo==1 && (i==n-1 || l[i+1].estilo==1))
         { for(int j=i;j<n-1;j++) l[j]=l[j+1]; n--; }
   }
   const int h=g_vis.Painel(g_sym,g_tf+(InpCustoContrato>0 ? "" : ""),pill,cp2,l,n);
   // botões embaixo do painel
   const int by=g_vis.py0+h+g_vis.S(6),bh=g_vis.S(22);
   int bx=g_vis.px0;
   g_vis.Botao("painel",g_vis.recolhido ? "Abrir painel" : "Recolher",bx,by,g_vis.S(84),bh,VG_PANEL,VG_INK2,"Mostra ou esconde os detalhes");
   bx+=g_vis.S(90);
   if(InpModo==VG_MODO_OPERAR)
     {
      g_vis.Botao("trava",g_op.liberado ? "TRAVAR" : "LIBERAR OPERAÇÃO",bx,by,g_vis.S(130),bh,g_op.liberado ? C'60,24,32' : C'15,52,43',g_op.liberado ? VG_RED : VG_GREEN,
                  g_op.liberado ? "Volta a travar: o EA para de abrir operações" : "Libera o EA para abrir operações reais");
      bx+=g_vis.S(136);
     }
   else ObjectDelete(0,VG_PFX+"b_trava");
   if(InpModo!=VG_MODO_SINAIS && g_op.pos.ativa) g_vis.Botao("zerar","ZERAR",bx,by,g_vis.S(70),bh,C'60,24,32',VG_RED,"Fecha a posição deste EA agora");
   else ObjectDelete(0,VG_PFX+"b_zerar");
   g_vis.Arruma();
   ChartRedraw();
  }

//+------------------------------------------------------------------+
//| Paridade com o Vectra (só no testador)                           |
//+------------------------------------------------------------------+
void GravaSerie(const string arq,const VGSerie &s)
  {
   const int h=FileOpen("VG_paridade\\"+arq,FILE_WRITE|FILE_CSV|FILE_ANSI|FILE_COMMON,';');
   if(h==INVALID_HANDLE) return;
   for(int i=0;i<s.n;i++) FileWrite(h,s.b[i].t,DoubleToString(s.b[i].o,8),DoubleToString(s.b[i].h,8),DoubleToString(s.b[i].l,8),DoubleToString(s.b[i].c,8),s.b[i].sp,s.b[i].tv);
   FileClose(h);
  }
void GravaParidade(void)
  {
   GravaSerie("main.csv",g_motor.s);
   for(int v=0;v<g_nVies;v++) GravaSerie("vies"+IntegerToString(v)+".csv",g_vies[v].s);
   if(g_temCtx) GravaSerie("ctx.csv",g_ctx);
   int h=FileOpen("VG_paridade\\meta.txt",FILE_WRITE|FILE_TXT|FILE_ANSI|FILE_COMMON);
   if(h!=INVALID_HANDLE)
     {
      FileWriteString(h,"tf="+g_tf+"\nper="+IntegerToString(g_per)+"\ndig="+IntegerToString(g_dig)+"\nvies="+(g_nVies>0 ? g_vies[0].s.tf : "")+(g_nVies>1 ? ","+g_vies[1].s.tf : "")+
                      "\nctx="+(g_temCtx ? g_ctxTf : "")+"\nsym="+g_sym+"\n");
      FileClose(h);
     }
   h=FileOpen("VG_paridade\\sinais.csv",FILE_WRITE|FILE_CSV|FILE_ANSI|FILE_COMMON,';');
   if(h!=INVALID_HANDLE)
     {
      for(int i=0;i<g_diario.n;i++)
        {
         const VGSinal s=g_diario.r[i].s;
         string m=s.motivos; StringReplace(m,"\n"," || ");
         FileWrite(h,s.id,s.lado,s.cenario,DoubleToString(s.entrada,8),DoubleToString(s.stop,8),DoubleToString(s.alvo1,8),DoubleToString(s.alvo2,8),s.forca,DoubleToString(s.rr,1),m);
        }
      FileClose(h);
     }
   h=FileOpen("VG_paridade\\analise.csv",FILE_WRITE|FILE_CSV|FILE_ANSI|FILE_COMMON,';');
   if(h!=INVALID_HANDLE) { for(int i=0;i<g_nAnLog;i++) FileWrite(h,g_anLog[i]); FileClose(h); }
   Print("VectraGuard: paridade gravada em Common\\Files\\VG_paridade (",g_diario.n," sinais)");
  }

//+------------------------------------------------------------------+
int OnInit(void)
  {
   g_sym=_Symbol; g_tf=VGTfNome((ENUM_TIMEFRAMES)_Period); g_per=PeriodSeconds((ENUM_TIMEFRAMES)_Period); g_dig=(int)SymbolInfoInteger(g_sym,SYMBOL_DIGITS);
   if(g_tf=="" || g_tf=="D1") { Alert("VectraGuard: use M1, M5, M15, M30, H1 ou H4."); return INIT_PARAMETERS_INCORRECT; }
   if(InpModo==VG_MODO_OPERAR && (InpLote<=0 && InpRiscoReais<=0)) { Alert("VectraGuard: defina o lote ou o risco por operação."); return INIT_PARAMETERS_INCORRECT; }
   g_at.Detecta(g_sym,InpUnidade);
   g_desenha=!MQLInfoInteger(MQL_TESTER) || MQLInfoInteger(MQL_VISUAL_MODE);
   string ctxs[]; g_nVies=VGContextos(g_tf,ctxs);
   for(int v=0;v<g_nVies;v++) g_vies[v].Inicia(ctxs[v]);
   g_ctxTf=VGContextoSR(g_tf); g_temCtx=g_ctxTf!="";
   g_motor.Inicia(g_tf,SymbolInfoDouble(g_sym,SYMBOL_POINT),g_dig);
   // diário
   g_diario.custoContrato=InpCustoContrato;
   g_diario.tickSize=SymbolInfoDouble(g_sym,SYMBOL_TRADE_TICK_SIZE);
   g_diario.tickValue=SymbolInfoDouble(g_sym,SYMBOL_TRADE_TICK_VALUE);
   g_diario.arquivo="VectraGuardFX\\"+g_sym+"_"+g_tf+"_sinais.csv";
   g_cal.incluirMedia=InpCalMedia;
   { string ms[]; g_at.Moedas(ms); if(!MQLInfoInteger(MQL_TESTER)) g_cal.Moedas(ms); }
   // operação
   VGConfigOp c;
   c.modo=InpModo; c.magic=InpMagic; c.lote=InpLote; c.riscoReais=InpRiscoReais; c.loteMax=InpLoteMax;
   c.perdaMaxDia=InpPerdaMaxDia; c.metaGanhoDia=InpMetaGanhoDia; c.maxOpsDia=InpMaxOpsDia; c.maxPerdasSeguidas=InpMaxPerdasSeguidas; c.spreadMaxTicks=g_at.tick>0 ? (int)MathRound(InpSpreadMax*g_at.unid/g_at.tick) : 0;
   c.umaPosicao=InpUmaPosicao; c.usarJanela=InpUsarJanela; c.iniMin=Minutos(InpHoraIni); c.fimMin=Minutos(InpHoraFim);
   c.zerarFimDia=InpZerarFimDia; c.zerarMin=Minutos(InpHoraZerar); c.stopNaOrdem=InpStopNaOrdem; c.parcialPct=InpParcialPct; c.breakEven=InpBreakEven;
   c.stopTempoBarras=InpStopTempo; c.trailingAtr=InpTrailingAtr; c.custoContrato=InpCustoContrato; c.desvioPts=g_at.point>0 ? (int)MathMax(1,MathRound(InpDesvio*g_at.unid/g_at.point)) : 10;
   g_op.Inicia(g_sym,g_per,c);
   g_op.liberado=InpLiberarAoIniciar || MQLInfoInteger(MQL_TESTER);
   // visual
   g_vis.Inicia();
   g_vis.dicaNoBalao=InpLeituraVela;
   g_vis.mercadoTxt=g_at.Mercado();
   g_vis.tick=SymbolInfoDouble(g_sym,SYMBOL_TRADE_TICK_SIZE); g_vis.casas=CasasPreco();
   if(g_desenha && InpTema) g_vis.AplicarTema();
   if(g_desenha && InpLeituraVela) { g_mouseAnt=ChartGetInteger(0,CHART_EVENT_MOUSE_MOVE); ChartSetInteger(0,CHART_EVENT_MOUSE_MOVE,true); }
   EventSetTimer(1);
   g_pronto=false;
   Ciclo();
   return INIT_SUCCEEDED;
  }

void OnDeinit(const int reason)
  {
   EventKillTimer();
   if(MQLInfoInteger(MQL_TESTER) && InpDumpParidade) GravaParidade();
   // no testador visual o gráfico fica como terminou (para conferir os desenhos)
   if(MQLInfoInteger(MQL_TESTER) && MQLInfoInteger(MQL_VISUAL_MODE) && InpFotoFinal) { RedesenharTudo(); return; }
   g_vis.Limpar();
   if(g_desenha && InpLeituraVela) ChartSetInteger(0,CHART_EVENT_MOUSE_MOVE,g_mouseAnt!=0);
   if(reason!=REASON_CHARTCHANGE && reason!=REASON_PARAMETERS) g_vis.RestaurarTema();
  }

void OnTick(void)
  {
   if(!g_pronto) { Ciclo(); return; }
   const double atr=g_motor.s.n>15 ? VGAtr(g_motor.s.b,0,g_motor.s.n-1,14) : 0;
   const VGFechou f=g_op.Gerir(Agora(),atr);
   if(f.houve)
     {
      Avisar((InpModo==VG_MODO_SIMULADO ? "Simulado · " : "")+"Posição encerrada · "+g_sym,f.como+" · "+Reais(f.reais)+" ("+(f.r>=0 ? "+" : "")+VGFmt(f.r,2)+"R)");
      g_ultPainel=0;
     }
   // no testador o timer é lento; o ciclo também roda pelo tick
   if(MQLInfoInteger(MQL_TESTER)) Ciclo();
  }

void OnTimer(void)
  {
   const ulong t0=GetTickCount64();
   Ciclo();
   const ulong dt=GetTickCount64()-t0;
   if(dt>3000) Print("VectraGuard: ciclo lento (",(int)dt," ms) em ",g_sym," ",g_tf);
  }

void OnChartEvent(const int id,const long &lparam,const double &dparam,const string &sparam)
  {
   if(id==CHARTEVENT_MOUSE_MOVE) { MouseVela((int)lparam,(int)dparam); return; }
   if(id==CHARTEVENT_CHART_CHANGE)
     {
      // rolou ou mudou o zoom: realinha as faixas de RSI/MACD (no máximo 3 vezes por segundo)
      if(g_desenha && g_pronto && g_an.ok && (InpDesRSI || InpDesMACD) && GetTickCount()-(uint)g_ultSub>300) { g_ultSub=(datetime)GetTickCount(); g_vis.csHash=""; g_vis.SubJanela(g_an,InpDesRSI,InpDesMACD,PrecoAgora()); }
      // rótulos: reacomoda para nada ficar em cima de nada
      if(g_desenha && g_vis.Arruma()) ChartRedraw();
      return;
     }
   if(id!=CHARTEVENT_OBJECT_CLICK) return;
   if(sparam==VG_PFX+"b_painel") { g_vis.recolhido=!g_vis.recolhido; g_vis.ultHash=""; }
   else if(sparam==VG_PFX+"b_trava")
     {
      if(!g_op.liberado)
        {
         const string q=StringFormat("Liberar o VectraGuard para abrir operações REAIS em %s?\n\nLote: %s · Perda máx. no dia: %s · Máx. operações: %s",
                                     g_sym,InpRiscoReais>0 ? "pelo risco de "+Reais(InpRiscoReais) : g_at.Lote(InpLote),
                                     InpPerdaMaxDia>0 ? Reais(InpPerdaMaxDia) : "sem limite",InpMaxOpsDia>0 ? IntegerToString(InpMaxOpsDia) : "sem limite");
         if(MessageBox(q,"VectraGuard · trava de segurança",MB_YESNO|MB_ICONWARNING)==IDYES) { g_op.liberado=true; Print("VectraGuard: operação LIBERADA"); }
        }
      else { g_op.liberado=false; Print("VectraGuard: operação TRAVADA"); }
     }
   else if(sparam==VG_PFX+"b_zerar")
     {
      if(MessageBox("Fechar agora a posição deste EA em "+g_sym+"?","VectraGuard",MB_YESNO|MB_ICONQUESTION)==IDYES)
        {
         VGFechou f; f.houve=false;
         g_op.FecharTudo("zerada pelo botão",f);
         if(f.houve) Avisar("Posição zerada · "+g_sym,Reais(f.reais));
        }
     }
   ObjectSetInteger(0,sparam,OBJPROP_STATE,false);
   g_ultPainel=0;
   Painel();
  }
//+------------------------------------------------------------------+
