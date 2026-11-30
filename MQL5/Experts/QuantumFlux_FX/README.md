# FX_QuantumFlux_HFT v1.00

Conversão para Forex/CFD (XAUUSD, pares de moedas) do `WIN_QuantumFlux_HFT` 3.00 (Clear). A lógica de sinais, as 7 estratégias, a trava progressiva de lucro e a invalidação de tese são as mesmas do WIN. Criado em 27/11/2026, **compilado (0 erros, 0 avisos) e NUNCA testado**: não há backtest nem demo, e por isso não há preset.

## Onde está

| Local | Caminho | Versão |
|---|---|---|
| Projeto | `MQL5/Experts/QuantumFlux_FX/FX_QuantumFlux_HFT.mq5` (+ .ex5) | 1.00 |
| IC Markets | `%APPDATA%\MetaQuotes\Terminal\010E0471...\MQL5\Experts\QuantumFlux_FX\` | 1.00 |
| FP Markets | `%APPDATA%\MetaQuotes\Terminal\5194A13C...\MQL5\Experts\QuantumFlux_FX\` | 1.00 |

Depende de `Include/LZ/LZAuto_Begin.mqh` e `LZAuto_End.mqh` (painel M2 + CSV LZTrading), que já existem nos dois terminais.

## O que mudou em relação ao WIN

1. **Fonte do fluxo (menu 8).** O WIN só entra com negócio real (last/volume com flag de compra/venda). O Forex não tem isso, e o EA original nunca entraria. Agora:
   - `FLOW_AUTO` (padrão): usa negócio real se o feed tiver; se não aparecer nenhum por `InpAutoRealTradeTimeoutMs` (30 s), usa o proxy.
   - `FLOW_QUOTE_PROXY_ONLY`: cada mudança do preço médio (bid+ask)/2 conta como 1 "negócio" de volume 1. Se subiu, conta como agressão compradora; se desceu, vendedora.
   - `FLOW_REAL_TRADES_ONLY`: comportamento do WIN (no Forex não opera).
   - No proxy, "delta" e "frequência de negócios" são a contagem de subidas e descidas da cotação. **Não é volume real**: é a mesma informação do quote OFI, com outra janela. A VWAP só usa negócio real e fica N/A no Forex.
2. **Escala dos limiares internos (`InpInternalPtsScale`).** O WIN tinha cerca de 25 números fixos em pontos (ex.: tendência só com deslocamento ≥ 15 pts, compressão ≤ 35, faixa caótica ≥ 100, recuo mínimo do trailing 5, guarda de last 50). Todos agora são multiplicados pela escala; 1.0 = valores do WIN. Os inputs em pontos (alvo, trava, velocidade etc.) **não** são escalados: ajuste-os direto.
3. **Stop Loss em menu próprio (menu 4)**, com bool para cada stop (`InpUseStopLoss`, `InpUseStopLossMoney`), ambos **desligados**. O SL físico só é enviado se o stop em pontos estiver ligado.
4. **Menus separados**: Profit (2), Invalidação/tempo (3), Stop (4), Risco diário (5), Horários (6).
5. **Dinheiro na moeda da conta**, lote padrão 0.01, custo por 1.00 lote (padrão US$ 7, comissão típica de conta raw). O EA converte esse custo em pontos pelo valor do ponto do símbolo.
6. **Horários em hora do servidor**: entradas de 01:05 a 22:50. Fechamento forçado **desligado** (00:00). Janela que cruza a meia-noite não é suportada (início precisa ser menor que o fim).
7. **CSV de telemetria com o magic no nome** (`Telemetry_HFT\QFluxFX_<símbolo>_<magic>_telemetry_*.csv`). No WIN, duas instâncias no mesmo símbolo gravavam no mesmo arquivo e só a primeira registrava. O CSV estendido ganhou a coluna `flow_source`.
8. O arquivo de estado continua sendo apagado no testador (correção de 27/11 do WIN), para cada passagem começar limpa.

## Padrões que precisam de calibração (hipóteses, não testadas)

| Parâmetro | Padrão | Observação |
|---|---|---|
| `InpInternalPtsScale` | 1.0 | Ouro de 2 dígitos (100 pts = US$ 1 com 0.01 lote): movimento por segundo parecido com o WIN, então 1.0 é o ponto de partida. Par de 5 dígitos (EURUSD): começar perto de 0.2. |
| `InpMinVelocityPtsSec` / `InpMinAccelPtsSec2` | 25 / 18 | Valores do WIN. Em EURUSD dificilmente dispara; reduzir junto com a escala. |
| `InpMinTradeFreqPerSec` | 3 | No proxy = mudanças de preço por segundo (WIN usava 6 negócios/s). |
| `InpMinAbsorptionContracts` | 8 | No proxy = mudanças de preço na janela rápida. |
| `InpMaxSpreadPoints` | 40 | Ouro na IC/FP raw ~10–25 pts; EURUSD 0–10. |
| `InpTakeProfitPoints` / trava 20 / piso 10 | 85 / 20 / 10 | Valores do WIN. No ouro, o piso de 10 pts cobre a comissão de ~7 pts por 0.01 (US$ 7/lote). |
| `InpDailyLossLimitMoney` | 20 | Moeda da conta, para 0.01 lote. |
| `InpDailyProfitTargetMoney` | 0 | No WIN a meta diária cortava o lucro (estudo de 27/11). |

## Riscos (sem Stop Loss)

- Sem SL a posição só sai por prejuízo pela invalidação da tese, pelo tempo máximo (180 s), pela pausa de perdas seguidas ou pelo limite diário. **Todas são saídas virtuais**: com terminal ou VPS desligado, nada fecha a posição.
- Forex abre segunda com gap. Uma posição aberta na sexta à noite, se o terminal cair, fica exposta ao fim de semana. O EA não fecha sexta-feira sozinho; para isso, use `InpEndNewEntriesTime`/`InpForceCloseTime` nesse dia ou desligue o EA.
- Com ~1.800 ops/dia (ritmo do WIN), comissão e slippage reais dominam o resultado; o tester com spread fixo não serve como prova.

## Falsificação (o que precisa ser verdade antes de usar)

1. No tester com **ticks reais** (IC ou FP), XAUUSD M1, a versão com proxy precisa gerar operações; conferir a coluna `flow_source = AUTO:PROXY` no CSV estendido.
2. Resultado líquido de comissão positivo em pelo menos 3 janelas separadas de 5–7 dias, sem depender de 1 dia.
3. Inverter a direção (placebo) precisa piorar claramente. Se ficar igual, o "fluxo" do proxy não carrega informação.
4. Demo antes de real, com a latência real medida.
