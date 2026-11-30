# Especificação técnica — EA B3 agendado para WIN/WDO

**Status:** especificação inicial para implementação.  
**Plataforma:** MetaTrader 5 (MT5).  
**Linguagem:** MQL5.  
**Objetivo:** executar ordens a mercado em horários previamente configurados para contratos futuros da B3, com controle de volume, saídas explicitamente ativadas, meta diária e proteção de encerramento do pregão.

---

## 1. Escopo e princípios obrigatórios

O EA deve executar entradas programadas para WIN e WDO. Não deve tentar descobrir os horários, otimizar os horários, interpretar indicadores ou criar sinais adicionais. Os horários são fornecidos pelo usuário e serão ampliados futuramente editando os parâmetros.

Princípios inegociáveis:

1. **Stop-loss desligado por padrão.** `EnableStopLoss=false` e nenhuma ordem deve receber SL enquanto essa opção estiver falsa.
2. **Nenhum fechamento implícito.** Não encerrar uma posição por mudança de horário de entrada, fim da janela de novas entradas, sinal oposto, reinicialização do EA, troca de candle, trailing stop, break-even, tempo máximo em posição ou qualquer outra regra não listada como saída habilitada.
3. **Saídas explícitas.** A posição só pode ser encerrada por TP de pontos ativado, TP monetário ativado, meta diária configurada para encerrar posições, fechamento forçado de fim de pregão ativado, ou intervenção manual/ação externa da corretora. O EA não controla liquidações impostas pelo broker ou pela bolsa.
4. **Uma posição por vez por símbolo e Magic Number.** Se houver posição correspondente aberta, bloquear novas entradas nesse símbolo. Horários que ocorram enquanto a posição estiver aberta são ignorados definitivamente; não colocar a entrada em fila nem executá-la atrasada quando a posição fechar.
5. **Uma tentativa de entrada por horário por dia.** Nunca abrir ordens duplicadas por receber vários ticks, por `OnTimer` e `OnTick` no mesmo minuto ou por reiniciar o terminal.
6. **Sem estratégias adicionais.** Não implementar grid, martingale, recuperação de perdas, médias de preço, piramidagem ou reversão automática.
7. **Código completo e independente.** Usar bibliotecas nativas do MT5 quando possível (por exemplo, `Trade/Trade.mqh`). Sem funções fictícias, placeholders, dependências ocultas ou trechos “a completar”.

## 2. Arquitetura operacional

### 2.1 Uma instância por gráfico/contrato

O mesmo arquivo EA será usado em instâncias separadas:

- uma instância anexada ao gráfico do contrato WIN vigente;
- uma instância anexada ao gráfico do contrato WDO vigente.

Cada instância opera apenas o símbolo do seu próprio gráfico (`_Symbol`), a menos que uma evolução futura seja autorizada explicitamente. Não assumir que o nome negociável é literalmente `WIN` ou `WDO`: contratos podem incluir vencimento, sufixos ou convenções próprias da corretora.

Parâmetro `AssetProfile`:
- `AUTO`: tenta identificar WIN/WDO no nome do símbolo e falha com mensagem clara se não conseguir;
- `WIN`: aplica a agenda WIN;
- `WDO`: aplica a agenda WDO.

O perfil explícito deve funcionar mesmo se a identificação automática da corretora falhar. Não trocar automaticamente o contrato no vencimento na versão inicial; o usuário seleciona/anexa a instância ao símbolo do contrato vigente.

### 2.2 Ciclo de eventos

Usar `OnInit`, `OnDeinit`, `OnTick`, `OnTimer` e, se útil, `OnTradeTransaction`.

- `OnTimer`, com frequência aproximada de 1 segundo, verifica horários agendados, janela de entrada, meta diária e hora de encerramento. Não enviar ordem se não houver cotação válida/recente.
- `OnTick` trata TP monetário e outras verificações que precisem reagir a preço atualizado.
- `OnTradeTransaction` pode reconciliar ordens/deals e atualizar o estado de execução.
- Toda ordem/fechamento precisa validar o `ResultRetcode()`/retcode real e registrar o resultado. O booleano retornado por uma chamada de `CTrade` não basta para declarar que o negócio foi executado.
- Impedir reentrância: não permitir que duas rotinas enviem ordens simultâneas para a mesma instância.

## 3. Horários iniciais de entrada

Os horários abaixo devem ser parâmetros editáveis de texto, não arrays fixos que exijam recompilação para cada ajuste. Formato preferido: lista separada por vírgulas, `HH:MM`, com validação na inicialização. Rejeitar valores inválidos e informar o erro no log.

### 3.1 Perfil WDO

**VENDA (`SellTimes`)**

`09:10,10:50`

**COMPRA (`BuyTimes`)**

`09:05,10:05,11:00,13:50,14:20`

### 3.2 Perfil WIN

**COMPRA (`BuyTimes`)**

`09:15,09:30,09:45,10:30,10:45,12:30`

**VENDA (`SellTimes`)**

Vazio/desativado por enquanto. Preparar o campo para novas horas de venda WIN quando fornecidas pelo usuário, mas não inventar horários.

### 3.3 Regras do agendador

- Cada horário é uma janela de entrada de minuto, acionada no primeiro momento elegível após o horário-alvo e dentro da tolerância configurada.
- Criar parâmetro `EntryWindowSeconds`, com padrão de 5 segundos. Se não houver condições de execução/cotação válidas dentro dessa janela, registrar `SKIPPED_EXPIRED_WINDOW` e não entrar atrasado.
- Tolerância configurável não pode fazer o EA executar uma entrada vários minutos depois.
- Um horário tem no máximo uma execução bem-sucedida por dia e símbolo/perfil. Persistir um identificador da ocorrência com data + horário + direção + símbolo + Magic Number. A persistência deve proteger contra reinicialização do terminal, sem causar ordens duplicadas. Se uma solicitação de ordem tiver resultado ambíguo, reconciliar posições/deals antes de tentar de novo.
- Se houver posição aberta do EA no horário marcado, registrar `SKIPPED_POSITION_OPEN`; não executar mais tarde.
- Se a janela de novas entradas estiver fechada, meta diária tiver bloqueado novas operações, o mercado não estiver negociável, margem for insuficiente ou a cotação estiver inválida/antiga, não enviar a ordem. Registrar motivo claro.
- Não duplicar uma ordem se `OnTick` e `OnTimer` detectarem o mesmo horário.
- Entradas apenas a mercado. Não criar ordens pendentes na versão inicial.

## 4. Horário e relógio

Parâmetros:

- `ScheduleClockMode`: `SERVER_TIME` (padrão), `LOCAL_PC_TIME` ou modo equivalente que o implementador possa reproduzir de forma consistente em tempo real e no Strategy Tester.
- `ServerToScheduleOffsetMinutes`: `0` por padrão; permite ajuste manual entre o relógio do servidor e a referência usada para a agenda.
- `EntryStartTime = 09:00`.
- `EntryEndTime = 17:00`.
- `ForceCloseTime = 17:30`.

A janela para novas entradas é **inclusiva às 09:00 e exclusiva às 17:00**. Não abrir posição a partir de 17:00, mesmo se houver horário configurado indevidamente após esse limite.

No log inicial e no painel/diagnóstico, se houver, mostrar pelo menos horário de servidor, horário do computador, horário normalizado usado pela agenda e o offset aplicado. Não presumir silenciosamente que relógio do broker coincide com Brasília. O usuário deve validar o relógio em conta demo antes de habilitar execução real.

Quando o relógio escolhido estiver indisponível ou não puder ser calculado, bloquear novas entradas por segurança, mas continuar tentando gerenciar uma posição existente de acordo com regras de saída habilitadas e horário final quando possível.

## 5. Parâmetros de trading

Todos os nomes podem seguir convenção `Inp...`, desde que sejam claros e documentados.

| Parâmetro | Tipo | Padrão | Comportamento |
|---|---|---:|---|
| `AssetProfile` | enum | `AUTO` | `AUTO`, `WIN` ou `WDO` |
| `Contracts` | inteiro | `1` | Quantidade de contratos por entrada; validar min/max/step do símbolo |
| `MagicNumber` | inteiro longo | valor fixo não-zero | Identifica operações do EA; compartilhar entre instâncias se desejar meta diária combinada |
| `EnableBuy` | bool | `true` | Permite executar agendas de compra |
| `EnableSell` | bool | `true` | Permite executar agendas de venda; agenda WIN sell permanece vazia por enquanto |
| `BuyTimes` | string | conforme perfil | Horários da agenda de compra do perfil |
| `SellTimes` | string | conforme perfil | Horários da agenda de venda do perfil |
| `EntryStartTime` | string | `09:00` | Início permitido para novas entradas |
| `EntryEndTime` | string | `17:00` | Limite exclusivo para novas entradas |
| `EnableTPPoints` | bool | `false` | Habilita take-profit por movimento de preço |
| `TPPoints` | número | `0` | Distância favorável em pontos cotados do ativo |
| `EnableTPMoney` | bool | `false` | Habilita take-profit por resultado monetário da posição |
| `TPMoney` | número | `0` | Alvo monetário na moeda da conta; se conta em BRL, valor em reais |
| `EnableDailyTarget` | bool | `false` | Habilita meta diária positiva |
| `DailyTargetMoney` | número | `0` | Valor monetário da meta diária |
| `DailyTargetIncludesFloating` | bool | `true` | Se verdadeiro, inclui lucro/prejuízo flutuante do EA ao avaliar a meta |
| `ClosePositionOnDailyTarget` | bool | `true` | Ao atingir a meta ativa, encerra posição do EA antes de bloquear novas entradas |
| `EnableStopLoss` | bool | `false` | Stop-loss desativado por padrão |
| `StopLossPoints` | número | `0` | Só usado com `EnableStopLoss=true` |
| `EnableForceClose` | bool | `true` | Se verdadeiro, tenta fechar posição do EA no horário final |
| `ForceCloseTime` | string | `17:30` | Horário de tentativa de encerramento |
| `EntryWindowSeconds` | inteiro | `5` | Tolerância máxima após o minuto agendado |
| `MaxDeviationPoints` | inteiro | configuração conservadora | Desvio máximo autorizado ao executar/fechar ordem, com unidade definida claramente no código |
| `MaxSpreadPoints` | número | `0` | `0` desabilita filtro de spread; se configurado, bloquear entradas acima do limite |
| `EnableCSVLog` | bool | `true` | Exporta eventos/ordens para CSV além do log do terminal |

Os padrões para TP, TP monetário e meta diária ficam desativados porque os valores não foram informados. Não inventar valores financeiros. O stop-loss começa desligado. O fechamento forçado às 17:30 começa ligado e pode ser desligado pelo usuário.

## 6. Semântica de pontos e validações do símbolo

`TPPoints` significa variação favorável do preço cotado do ativo, não número arbitrário de casas decimais, “pip” ou tick. O código deve converter a distância usando propriedades reais do símbolo, incluindo `SYMBOL_TRADE_TICK_SIZE` e `SYMBOL_POINT`, e normalizar preços para o tick válido.

Não presumir que WIN e WDO têm o mesmo tick size, valor monetário por ponto, volume mínimo ou regra de preenchimento. Ler as propriedades do símbolo no MT5 e validar ordem/SL/TP conforme regras informadas pela corretora. Se os dados do símbolo forem inválidos, bloquear a entrada e registrar erro; nunca corrigir silenciosamente a quantidade ou arredondar para um volume diferente sem informar.

O alvo monetário usa a moeda da conta. Para uma conta em BRL, `TPMoney` e `DailyTargetMoney` devem ser interpretados em BRL. A rotina de apuração deve ser documentada e distinguir lucro flutuante de resultado realizado. Se a corretora apresentar comissões/taxas fora do lucro flutuante reportado pela posição, o EA deve declarar essa limitação no log/documentação e não chamar estimativa bruta de “líquido garantido”.

## 7. Regras de posição e bloqueio

- No máximo uma posição por símbolo + Magic Number para esta estratégia.
- Antes da entrada, procurar posição e ordens em andamento que pertençam ao EA nesse símbolo.
- Não interferir em posições manuais (Magic Number 0) ou de outro EA.
- Ao encontrar posição correspondente aberta, bloquear novas entradas do símbolo.
- Não fechar posição por sinal de direção oposta. Um horário de venda não é comando para inverter uma compra já aberta.
- Se execução estiver em conta netting, não misturar a gestão desta estratégia com operações manuais ou de outro EA no mesmo símbolo. Registrar aviso de risco operacional e adotar identificação consistente por símbolo/Magic/deals conforme as limitações do MT5.
- Se uma posição surgir de maneira externa ou não puder ser identificada com segurança como pertencente ao EA, não a fechar automaticamente. Emitir aviso e suspender novas entradas dessa instância conforme a regra de segurança implementada.

## 8. Regras de take-profit e stop-loss

### 8.1 TP por pontos

Quando `EnableTPPoints=true` e `TPPoints>0`, encerrar quando a posição alcançar o movimento favorável configurado, calculado pelo lado de saída negociável: Bid para compra e Ask para venda. Preferir TP servidor-side quando viável e aceito pela corretora, para não depender apenas de terminal conectado. Confirmar que o nível enviado respeita o tick size e as regras do símbolo.

### 8.2 TP monetário

Quando `EnableTPMoney=true` e `TPMoney>0`, encerrar a posição do EA ao alcançar ou superar o alvo monetário monitorado. Revalidar o resultado no momento do pedido de fechamento, verificar retcode e registrar slippage/resultado real. O TP monetário depende do terminal estar ativo enquanto o alvo é monitorado, a menos que o broker ofereça uma ordem equivalente; explicar isso na documentação.

Se TP por pontos e TP monetário estiverem ambos ativados, **o primeiro que for atingido encerra a posição**. Não modificar o alvo para outro valor sem ordem explícita do usuário.

### 8.3 Stop-loss

- `EnableStopLoss=false` é o padrão.
- Quando falso, enviar `SL=0` e não ativar saída por prejuízo, valor negativo, tempo em posição ou distância adversa.
- Quando verdadeiro e `StopLossPoints>0`, aplicar apenas o SL explicitamente configurado e validado segundo o tick size/restrições do símbolo.
- Não existe stop monetário na especificação inicial.

## 9. Meta diária

A meta diária é desativada por padrão até o valor ser informado.

- Com `EnableDailyTarget=true` e `DailyTargetMoney>0`, calcular o resultado do dia para as operações desta família de EA, identificadas por Magic Number.
- `DailyTargetIncludesFloating=true`: considerar realizado + flutuante do EA conforme o método documentado.
- `DailyTargetIncludesFloating=false`: considerar somente o resultado realizado.
- Quando a meta for atingida, se `ClosePositionOnDailyTarget=true`, tentar encerrar a posição pertencente ao EA e bloquear novas entradas pelo resto do dia. Se falso, bloquear novas entradas, mas não encerrar a posição aberta por causa da meta; as regras de saída já habilitadas continuam valendo.
- Não converter a meta de lucro em limite de perda nem inventar stop diário de perda.
- Persistir estado de meta diária para impedir nova entrada após reiniciar o terminal no mesmo dia.
- Se as instâncias WIN e WDO usarem o mesmo Magic Number, a opção de meta combinada deve somar as operações de ambas. Se usarem Magic Numbers diferentes, a meta será separada, salvo implementação explicitamente documentada de outra configuração.

## 10. Fechamento de fim de pregão

Padrão: `EnableForceClose=true`, `ForceCloseTime=17:30`.

- No horário configurado, tentar encerrar a posição pertencente ao EA daquele símbolo/Magic, independentemente de estar com lucro ou prejuízo. O objetivo é não manter a posição aberta por escolha do EA após o horário de proteção.
- Fechar a preço disponível no mercado; não prometer preço máximo, prejuízo mínimo ou ausência de slippage.
- Após o horário de fechamento, bloquear qualquer nova entrada até o próximo dia do calendário usado pelo agendador.
- Repetir tentativas de fechamento apenas de forma controlada, com verificação de retcode e intervalo, sem criar múltiplas solicitações simultâneas. Registrar cada tentativa e a razão de eventual falha.
- O encerramento depende de terminal/EA ativo, conexão, mercado negociável e aceitação do servidor. Se o terminal estiver desligado, sem conexão ou se o broker rejeitar a ordem, não há garantia de fechamento às 17:30. Exibir aviso claro.
- Se `EnableForceClose=false`, não fechar posição por atingir 17:30 ou sair da janela de entrada. Ela permanece gerida somente pelos TPs/SL explicitamente ativos, pela meta diária configurada ou por intervenção externa/manual.

## 11. Persistência, reinício e virada do dia

Persistir no terminal, de forma com chaveamento por conta + símbolo + Magic Number + data + horário + direção, a ocorrência dos horários e o bloqueio de meta diária. A implementação precisa evitar reentrada duplicada quando:

- o EA é removido e anexado novamente;
- o MT5 reinicia;
- há reconexão após queda;
- `OnTick` e `OnTimer` processam o mesmo horário;
- a ordem foi enviada, mas a resposta ficou ambígua.

Resetar a agenda diária na mudança da data do relógio selecionado. Não resetar um evento de entrada do dia apenas porque o EA foi reiniciado. O comportamento em Strategy Tester deve ser previsível e não contaminado por variáveis globais persistentes de um teste anterior.

## 12. Logs e auditoria

Registrar no Journal e, por padrão, em CSV:

- inicialização, versão, perfil, símbolo, Magic Number, volume e propriedades relevantes do contrato;
- horário do servidor, horário local, horário normalizado da estratégia e offset;
- horário agendado, compra/venda, resultado da validação e decisão tomada;
- ordem enviada, ticket/deal quando disponíveis, preço solicitado/real, volume, retcode e descrição;
- bloqueio por posição aberta, fora da janela, alvo diário, spread, mercado fechado, margem, cotação inválida ou horário expirado;
- disparo de TP por pontos, TP monetário, stop-loss habilitado, meta diária e fechamento 17:30;
- cada falha/retentativa de fechamento e resultado confirmado;
- motivo exato de qualquer entrada ignorada ou encerramento solicitado.

O log precisa distinguir claramente `ORDER_REQUESTED`, `ORDER_CONFIRMED`, `ORDER_REJECTED`, `EXIT_REQUESTED`, `EXIT_CONFIRMED` e `EXIT_REJECTED`. Não registrar senha, dados sensíveis ou informações de conta além do necessário para identificar eventos.

## 13. Diagnóstico visual mínimo

Não é obrigatório criar HUD elaborado na primeira versão. No mínimo, disponibilizar mensagens claras no Journal/Experts e/ou comentário do gráfico mostrando:

- perfil/símbolo e estado habilitado/desabilitado;
- relógio usado e horário normalizado atual;
- próxima entrada prevista (se houver);
- estado da posição (sem posição / posição do EA aberta);
- status da meta diária e do fechamento final.

Evitar poluir o gráfico com linhas/objetos desnecessários.

## 14. Tratamento de erros e segurança

Antes de cada ordem de entrada:

1. perfil e símbolo validados;
2. horário permitido e ocorrência ainda não consumida;
3. `EnableBuy`/`EnableSell` correspondente habilitado;
4. meta diária não atingida;
5. sem posição ou solicitação pendente do EA no símbolo;
6. cotação válida e recente;
7. símbolo negociável e sessão aberta;
8. volume dentro de min/max/step;
9. margem e parâmetros aceitos;
10. SL/TP consistentes com opções e limites do símbolo.

O código deve detectar e reportar retorno de ordem/fechamento diferente de sucesso. Usar `CTrade` corretamente, definir Magic Number, política de preenchimento compatível com o símbolo e desvio máximo configurado. Não supor que `CTrade.PositionClose()` retornando `true` significa que o fechamento aconteceu: verificar `ResultRetcode()` e reconciliar com a posição/deals.

Se houver dados insuficientes ou estado contraditório, bloquear novas entradas, preservar posições existentes e informar o motivo. Nunca presumir que falhar é igual a executar.

## 15. Itens deliberadamente fora do escopo v1

- Estratégia por indicadores, candle, price action ou modelo de previsão.
- Descoberta/otimização automática de horários.
- Venda WIN até o usuário fornecer os horários.
- Auto-roll de contratos no vencimento.
- Multi-instância a partir de um único gráfico controlando vários símbolos.
- Gestão de ordens manuais ou de outros EAs.
- Trailing stop, break-even, stop monetário, stop diário de perda, grid, martingale ou recuperação.
- Promessa de rentabilidade ou de preço de execução.

## 16. Critérios de aceite

A implementação só será considerada entregue quando:

- o `.mq5` estiver completo e compilar no MetaEditor sem erros;
- entradas ocorrerem somente nos horários configurados e uma única vez por ocorrência;
- a agenda inicial corresponder exatamente às listas WIN/WDO desta especificação;
- com SL desativado, não existir SL enviado nem fechamento oculto por prejuízo ou tempo;
- TP por pontos e TP monetário operarem independentemente e, quando ambos ativos, o primeiro a atingir fechar a posição;
- a trava de posição impedir nova entrada e pular horários sobrepostos sem os executar atrasados;
- a meta diária bloquear novas entradas conforme o modo configurado;
- o fechamento 17:30 tentar fechar apenas a posição do EA e registrar resultado real/retcode;
- reinicialização não causar duplicidade de entrada;
- logs permitirem auditar por que cada entrada foi executada, ignorada ou rejeitada;
- os testes obrigatórios em `PLANO_DE_TESTES.md` forem executados, com resultados reais documentados.

## 17. Referências técnicas oficiais

- B3 — Futuro de Ibovespa / minicontrato WIN (página do produto e características): https://www.b3.com.br/pt_br/produtos-e-servicos/negociacao/renda-variavel/mercado-de-acoes/futuro-de-ibovespa.htm
- B3 — Futuro mini de dólar / WDO (página do produto e características): https://b3.com.br/pt_br/produtos-e-servicos/negociacao/moedas/futuro-mini-de-taxa-de-cambio-de-reais-por-dolar-comercial.htm
- MetaQuotes — evento `OnTimer`: https://www.mql5.com/en/docs/event_handlers/ontimer
- MetaQuotes — classe `CTrade`: https://www.mql5.com/en/docs/standardlibrary/tradeclasses/ctrade
- MetaQuotes — `CTrade::PositionClose` e verificação de `ResultRetcode()`: https://www.mql5.com/en/docs/standardlibrary/tradeclasses/ctrade/ctradepositionclose

As sessões e regras específicas podem variar por calendário, contrato, configuração de símbolo e corretora. O EA deve validar o estado negociável reportado pelo MT5; as horas configuradas pelo usuário continuam sendo a agenda da estratégia, não uma afirmação de que haverá negociação/execução garantida em toda data.
