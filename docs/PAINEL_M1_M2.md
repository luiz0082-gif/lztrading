# Painéis laterais — Modelo 1 (Aurum) e Modelo 2 (Quadros)

Padrões visuais de painel lateral para EAs do projeto. Complementam `docs/PAINEL.md` (hierarquia e regras) e `docs/PAINEL_DS.md` (HUD v2, ciano, `LZPanel.mqh`, que continua válido para os EAs que já o usam).

## Itens obrigatórios dos dois modelos

Lucro do dia **líquido e realizado** (sem flutuante), semana, mês, ano, assertividade, Win/Loss, payoff, horário do servidor da corretora, estado com linha de motivo, botões PAUSAR/RETOMAR, FECHAR TUDO (imediato) e minimizar/maximizar. Mais um módulo livre de até 8 linhas por tipo de EA.

## Arquivos

| Item | Caminho |
|---|---|
| Modelo 1 | `MQL5/Include/LZ/LZPanelM1.mqh` |
| Modelo 2 | `MQL5/Include/LZ/LZPanelM2.mqh` (inclui o M1 para estatísticas, formatação e ações) |
| EA demo M1 / M2 | `MQL5/Experts/LZPanel/LZPanelDemo_M1.mq5` / `LZPanelDemo_M2.mq5` (não abrem ordens) |
| Visuais de referência | `docs/painel-referencia/` (fontes `.dc.html` do canvas de Design) |

Versão compilada: ambos com 0 erros e 0 avisos no MetaEditor do IC Markets. **Não testados em gráfico.**

## Modelo 1 — Aurum
Coluna única de 340 px, preto `#0B0F15`, ouro `#D4AF6A` como assinatura, ganho `#4FE3C1`, perda `#FF6B81`, alerta `#F0B64A`. Fontes: Bahnschrift (rótulos), Consolas (números). Linhas finas de 1 px, módulo do EA em lista chave/valor, botões com contorno.

## Modelo 2 — Quadros
Painel de 420 px em quadros sobre grafite `#12141C`, violeta `#8B7CFF` (configurável), ganho `#C6F25B`, perda `#FF4D8D`. Fontes: Segoe UI Semibold e Consolas. Tem mini-gráfico de 14 dias dentro do quadro do lucro do dia, fileira das últimas 20 operações, módulo do EA em mini-quadros de 3 colunas e botões grandes sem contorno.

## Contrato de uso (igual nos dois)

```
CLZPanelM1 g_panel;  CLZM1Stats g_stats;        // M2: CLZPanelM2 / CLZM2Stats (RefreshEx)
OnInit:   g_panel.Init(prefixo_unico, x, y, largura);  EventSetTimer(1);
OnTimer:  g_stats.Refresh(magic, simbolo, TimeTradeServer());   // a cada ~3 s ou após DEAL_ADD
          monte SLZM1Data (ou SLZM2Data) e chame g_panel.Draw(d);
OnChartEvent: acao = g_panel.OnEvent(id, sparam);
          LZM1_ACT_PAUSE_TOGGLE -> o EA alterna e persiste a pausa
          LZM1_ACT_CLOSE_ALL    -> o EA fecha as posições (loga retcode) e pausa
```

O painel nunca executa ordens: devolve a ação e o EA decide. Use um prefixo único por símbolo e magic.

## Como os números são calculados
- Líquido **realizado** = só posições (ou partes) fechadas. Cada saída soma lucro + comissão + swap + taxa da própria saída **mais a comissão/taxa da entrada** proporcional ao volume fechado (`CLZM1Ledger`). Sem flutuante.
- A comissão de entrada de posição ainda aberta **não** entra; ela aparece quando a posição fecha. (Até 22/11/2026 ela entrava e o lucro do dia ficava menor que o real: ex. VantagePulse REC mostrava US$ 0,53 com um trade fechado de US$ 0,68 bruto, porque já descontava a comissão da cesta de 0,02 lote ainda aberta.)
- Filtro: entrada por magic e símbolo (`-1`/vazio = todos); a saída conta se a posição foi aberta pelo EA (pega fechamento manual ou pelo servidor, que vem com magic 0) ou, se a entrada está fora da janela lida, pelo magic.
- Períodos usam a hora do **servidor**: dia desde 00:00, semana desde segunda, mês desde o dia 1, ano desde 1º de janeiro.
- Win/Loss e payoff: contam as saídas do dia com o mesmo líquido completo (entrada + saída). Resultado zero não conta.
- Mini-gráfico (M2): líquido por dia nos últimos 14 dias do servidor. Fileira (M2): últimas 20 saídas com resultado diferente de zero.

## Regras de segurança
- Sem controle de Stop Loss nos painéis (operador opera sem SL). Risco é mostrado por exposição aberta, limite diário e flutuante.
- FECHAR TUDO é imediato no primeiro clique, sem confirmação (desde 25/11/2026), inclusive no tester visual (`TesterClick()`). Depois do fechamento o EA fica **pausado**.
- PAUSAR bloqueia só novas entradas; posições abertas continuam gerenciadas. Pausa e minimizado persistem em `GlobalVariable`.
- Informação crítica não depende de tooltip. A linha de motivo do estado é obrigatória.

## Limites conhecidos
- O MT5 não tem cantos arredondados, gradiente, sombra nem transparência por objeto; os modelos são planos de propósito.
- Os visuais de referência são mockups: payoff, latência, meta e histórico são dados de exemplo.
- `.dc.html` abre dentro do canvas de Design (precisa do `support.js` do canvas); fora dele servem como fonte de consulta de cores, medidas e textos.
- Valores monetários usam o prefixo `InpCurrency` ("R$ " por padrão); outras moedas exigem ajustar o prefixo.

## Integração em EAs existentes (`LZPanelM1Host.mqh`)

Adaptador que dá ao EA o painel M1 com poucas linhas: estatísticas, flutuante, relógio, pausa persistente e FECHAR TUDO (posições + pendentes do EA, com retcode no log). Dois modos:
- **Interno** (EA sem pausa própria): `g_ui.OnChartEvent(id, sparam)` e `g_ui.Paused()` na porta de entrada.
- **Externo** (EA que já tem pausa/fechar tudo): `SetExternalControl(true)`, `Handle(id, sparam)` devolve a ação e o EA executa a sua própria rotina.

Integrado **sem mudar versão nem nome de arquivo** (só o painel; originais em `MQL5/Experts/_backup_pre_painelM1/` e `_backup_pre_painelM2/`).

**Modelo 1:** EMA_Martingale_B3, WIN_MicroMomento85_ALAV, VectraB3, VantagePulse_B3_v1.09, MicroMomentum_B3_v113, AURELIS_B3.
**Modelo 2** (`LZPanelM2Host.mqh`): EA_EMA_Martingale_padrao_configurado (IC, XAUUSD, moeda `$ ` via `LZ_UI_DEFAULT_CURRENCY`; pausa so bloqueia a 1a ordem; CSV events/trades/baskets), FluxMatrix_B3, IRC_HFT_WIN e IRC_HFT_WDO (o painel do IRC fica no include compartilhado `IRC_Panel.mqh`).

Pontos de atenção:
- **EMA_Martingale_B3:** a pausa bloqueia só a 1ª ordem; as pernas de recuperação continuam (pausá-las deixaria o cesto aberto sem SL).
- **AURELIS_B3:** o HUD em canvas saiu; botão MAP, arraste e escala deixam de existir (mapa segue `InpDrawMarketMap`).
- **VantagePulse:** `InpPanelStartMinimized` é ignorado; o fechamento é imediato.
- **Vectra, MicroMomentum, AURELIS:** FECHAR TUDO mantém o comportamento anterior (fecha, não pausa).
- **EMA, WIN85, FluxMatrix, IRC:** o botão FECHAR TUDO é novo e também pausa novas entradas. No IRC o fechamento usa `EX_RequestClose` da máquina de estados.
- **FluxMatrix:** os botões CSV e ATUALIZAR DADOS viraram botões extras (`SetExtra`); o painel mostra 8 linhas da cesta em vez dos blocos antigos.
- **IRC:** novo bloqueio `UI_PAUSED` em `EX_Gate`; pausa persiste em GlobalVariable. O painel Comment() foi substituído.

## Regras para novos EAs (padrão do projeto)

1. **Painel de EA novo = Modelo 1 ou 2 via host** (`LZPanelM1Host.mqh` ou `LZPanelM2Host.mqh`). Não criar painel próprio nem usar `Comment()`. Itens obrigatórios: lucro do dia líquido (sem flutuante), semana, mês, ano, assertividade, Win/Loss, horário do servidor, estado com motivo, PAUSAR, FECHAR TUDO (imediato) e minimizar.
2. **Tudo em português** no painel: estado, motivo, rótulos e feed. Rótulos de estado curtos (até ~14 caracteres, caixa alta). Nomes internos em inglês (enums, CSV, log) ficam como estão; a tradução é feita só na camada do painel (ex.: `PN_StatePt`, `PanelStatePt`, `PanelReasonPt`). Termo sem tradução conhecida cai no texto original, nunca em branco.
3. **Texto nunca pode cortar:** o painel já ajusta a etiqueta de estado (M2: largura pelo texto; M1: abreviação) e abrevia valores longos com `..`. Ao criar linhas de módulo, manter chave curta (≤ 18 caracteres) e valor ≤ 24.
4. **Módulo do EA:** no máximo 8 linhas (M1) ou 8 mini-quadros (M2); sempre incluir uma linha "Stop loss" (`SEM SL` em âmbar quando desligado) e o limite diário.
5. **Pausa** bloqueia só novas entradas; posição aberta continua sendo gerenciada. Se o EA já tem pausa/fechar tudo próprios, usar `SetExternalControl(true)` + `Handle()` e preservar a rotina existente (inclusive telemetria).
6. **Botões extras do EA** (ex.: exportar CSV): Modelo 2 aceita até dois via `SetExtra()`.
7. **Ao atualizar um EA existente:** só trocar o painel, no mesmo arquivo, sem subir versão nem criar arquivo novo; backup em `MQL5/Experts/_backup_pre_painel*`; copiar fontes e includes para a pasta de dados do terminal Clear e compilar lá; lembrar que o EA anexado precisa ser recolocado no gráfico.
8. **Novo tema/modelo:** seguir os tokens do `docs/painel-referencia/Sistema_tokens.dc.html` e registrar aqui antes de usar.

## LZAuto — painel + CSV em lote nos EAs antigos (21/11/2026)

Para os EAs das pastas IC, FP e Clear que ainda não tinham M1/M2, o painel e o CSV padrão entraram **sem mexer na lógica de negociação**, por dois includes:

| Arquivo | Papel |
|---|---|
| `MQL5/Include/LZ/LZAuto_Begin.mqh` | 1ª linha do EA. Renomeia `OnInit/OnTick/...` do EA, envolve `OrderSend/OrderSendAsync` (telemetria + pausa), anula `Comment()` e não cria os objetos do painel antigo (`OBJ_LABEL`, `OBJ_RECTANGLE_LABEL`, `OBJ_BUTTON`, `OBJ_EDIT`, `OBJ_BITMAP_LABEL`). Setas, linhas e retângulos de preço continuam. |
| `MQL5/Include/LZ/LZAuto_End.mqh` | Última linha do EA. Handlers reais: chama **primeiro** o handler do EA e depois atualiza painel e CSV (no máximo 1×/s). |
| `tools/lzauto/lzauto_apply.py` | Gerador: detecta handlers, magic, versão, input de SL e limite diário; escolhe modelo e cor por família; faz backup e insere os dois includes. |
| `tools/lzauto/compile_batch.ps1` | Compila em lote no MetaEditor de cada corretora. |
| `tools/lzauto/applied_<IC/FP/CLEAR>.json` | O que foi aplicado em cada arquivo (modelo, cor, magic detectado). |

Backups dos originais: `MQL5/Experts/_backup_pre_painel_auto/<IC|FP|CLEAR>/`. Para desfazer num EA: apagar o bloco `LZAuto` do topo e a linha `#include <LZ/LZAuto_End.mqh>` do fim (ou restaurar o backup).

Regras do LZAuto:
- **Pausa** bloqueia só a abertura de um ciclo novo (ordem a mercado ou pendente sem posição aberta do EA). Pernas de recuperação, fechamentos e modificações continuam — o mesmo critério do EMA_Martingale.
- **Fechar tudo** fecha posições e cancela pendentes só do símbolo e magic do EA e depois pausa. Se o magic não for conhecido, recusa (não fecha posição de outro EA).
- Magic: input detectado (`LZA_MAGIC_EXPR`) ou aprendido na 1ª ordem enviada (guardado em GlobalVariable).
- Linha "Stop loss": usa o input de SL do EA quando detectado (`LZA_SL_EXPR`); senão mostra se as posições abertas têm SL.
- Linha "Limite diário": valor do input detectado (`LZA_DAILY_EXPR`), na unidade do próprio EA (dinheiro ou %).
- No Strategy Tester sem visualização o painel fica desligado (não pesa no backtest); o CSV continua.
- Família MicroMomentum: Modelo 1 com as cores padrão (Aurum). Demais famílias: modelo 1 ou 2 sorteado e cor de destaque única por família (matiz espalhado), igual nas três corretoras.
- Botões próprios dos painéis antigos (ex.: exportar CSV) deixam de existir; as funções automáticas do EA não mudam.
- Os EAs que já tinham M1/M2 (AURELIS_B3, EMA_Martingale_B3, EA_EMA_Martingale_padrao_configurado da IC, FluxMatrix_B3, FluxMatrix_PRO da raiz da IC, IRC_HFT, MicroMomentum_B3 v113/v114, VantagePulse_B3 v1.09/v1.10, VantagePulse_XAUUSD_REC, VectraB3, WIN_MicroMomento85_ALAV) **não** foram alterados.

Inputs novos no fim de cada EA: grupo do painel (`InpUiX/Y/W`, moeda e, no M2, cor de destaque) e `=== CSV LZ (PADRAO) ===` (`InpLzaCsv = true`, `InpLzaTicks = false`).

Resultado da aplicação (21/11/2026): IC 47, FP 35 e Clear 44 EAs, todos compilados com **0 erros**. Ficou de fora `StraddleImpulseTest_XAUUSD_M1_v0.1.mq5` da Clear: o original já não compila (usa `ChartIndicatorsDeleteAll`, que não existe no MQL5) e foi mantido como estava. Avisos restantes são antigos dos próprios EAs (descrição longa, versão fora do formato do Market) ou da biblioteca padrão (`digits` no shodawngrid). Nada foi testado em gráfico nem no Strategy Tester.

**Exceção (22/11/2026):** VectraGuard_FX (IC) e VectraGuard_B3 (Clear) **mantêm o painel próprio**, por ser outro tipo de EA. O original foi restaurado do backup e recompilado (0 erros). O gerador pula qualquer arquivo `VectraGuard*` (`KEEP_OWN_PANEL` em `lzauto_apply.py`).
**VectraBridge (IC e Clear)** também voltou ao original em 22/11/2026: não opera, não precisa do painel completo. Excluído no gerador (`KEEP_OWN_PANEL`).
**HFTShadow (IC), B3_DOM_Recorder e MBA_B3_EA (Clear)** também voltaram ao original em 22/11/2026: não operam. Regra: EA que não envia ordens não recebe o LZAuto. Total final com LZAuto: IC 45, FP 35, Clear 40.

## Layout compacto e bloco de espera (01/12/2026)

- PAUSAR e FECHAR TUDO ficam logo abaixo do estado, sempre visíveis. O módulo do EA é o último bloco e mostra só as linhas que cabem na altura do gráfico.
- Itens fixos novos: **META DO DIA** (`SetGoal`; no LZAuto, `#define LZA_GOAL_EXPR`) e bloco **O QUE ESTOU ESPERANDO** (`BeginWait`/`WaitRow`/`WaitFoot`; no LZAuto, `#define LZA_HAS_WAIT` + `void LZA_EA_Wait()`). Sem isso, o painel mostra o bloco genérico e, no LZAuto, "O EA DIZ".
- **Sem linha de margem** nos painéis (pedido do usuário). Não criar rodapé com frase óbvia ou que só descreve como o EA funciona.
- O bloco de espera é só leitura: não pode mudar decisão de entrada ou saída.
- **Tamanho do painel** (menu PAINEL LZ): `InpUiEscalaAuto = true` ajusta de 1,00 a 1,25 pela altura do gráfico; com `false`, vale `InpUiEscala` (qualquer valor maior que zero). Textos, linhas, largura e botões escalam juntos.
