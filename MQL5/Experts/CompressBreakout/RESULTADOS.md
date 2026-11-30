# CompressBreakout v0.1 e grade ampla do straddle — resultados (09/11/2026)

Ambiente: IC Markets raw demo, XAUUSD M1, ticks reais (100%), lote 0,10, depósito US$ 100 mil, comissão real do IC. Terminal isolado `C:\VectraGuard_MT5_Tester`. Scripts: `tools/cb/cb_run.py`, grades `tools/cb/grid*.json`. Descoberta abr–jul/2026; validação ago–out/2026 (já consultado em rodadas anteriores: não é intocado).

## Grade A — CompressBreakout, abr–jul (32 configs)
Base: 10 barras, faixa ≤ 2,0×ATR(60), buffer 10, TP 300, trailing 150/100, SL desligado, emergência US$ 500. Quase tudo negativo. Positivos: só venda +1.665 (PF 1,20), emergência 1.500 +899, hold 30 min +206, SL 400 +6.

## Validação ago–out
| Config | Abr–jul | Ago–out |
|---|---|---|
| Base | −1.597 | +538 |
| Só venda | +1.665 | +2.279 |
| Só compra | −3.301 | −2.488 |
| Emergência 1.500 | +899 | +381 |
| SL 400 | +6 | −1.743 |
| Hold 30 min | +206 | −905 |
| NY | −96 | −118 |

## Robustez só-venda (abr–jul / ago–out)
em300 +2.970/+973; em1000 +4.876/+561; em1500 +7.253/+3.237; k3,0 +213/+1.639; TP600 +1.464/+2.417; NY +562/+383; k1,5 −1.014/+1.004; bars15 +429/−4; Ásia +159/−507. Com SL ligado (400/800/1500): +464/−675, +600/−329, +1.876/−933.

## Straddle (v0.2), grade nova, abr–jul (cooldown 600 s, mov. mín. 40)
SL 1500 ou 5000 pts (≈ desligado), TP 150/300/600, trailing on/off. 11 de 12 negativas. Melhor: SL 1500, TP 300, sem trailing +4.545 (PF 1,08). Validação ago–out: +246 (PF 1,01); SL 1500/TP 300 com trailing +447; SL 5000/TP 300 com trailing −380.

## Leitura (hipóteses, não fatos)
- Só venda positivo e só compra negativo nos dois períodos: compatível com ouro em baixa nos meses testados; a deriva do preço não foi medida.
- Sem SL, o ganho vem de segurar posição contrária até ela voltar (acerto 96–99%, ganho US$ 17, perda US$ 300–1.500). Com SL ligado a vantagem desaparece na validação. Poucas perdas grandes por período (5–10): amostra estatisticamente fraca.
- O tester fecha a emergência sem slippage nem gap.
- Straddle: melhor célula rende ~US$ 0,15/op na validação: empate estatístico.
- Falta: janela intocada (jan–mar/2026 exige baixar ticks), controle de deriva, conta sem comissão.

## Grades F, G, H (atualizacao)
Novos recursos do EA (todos desligados por padrao): filtro de tendencia por EMA, break-even, invalidacao pela faixa, TP em ATR, micro-tendencia, estrutura, RSI, ADX.
- F (emerg. 1500): tendencia M15 EMA50 −913/+4.410; H1 EMA50 +116/+3.650; invalidacao 0,5 +603/−1.088; BE100 so venda +5.760/+1.932; TP em ATR so venda +6.990/+3.290.
- G (contexto, ambos os lados): micro −77/+1.582; micro EMA50 +1.615/−2.038; estrutura30 −693/−2.904; estrutura60 −2.110/−1.699; RSI −143/+317; ADX25 −4.828/−1.209; combos sem consistencia. Nenhum filtro positivo e estavel nos dois periodos.
- H (mes a mes, emerg. 1500, so venda / so compra): abr +2.111/−1.756; mai +2.841/−1.546; jun +1.875/−893; jul −106/+535; ago −1.628/+581; set +2.457/−1.971; out +1.942/−1.322.
- Deriva do ouro (preco medio das saidas do EA): abr 4.670 → jul 4.110 (queda), ago 4.070 → 4.430 (alta), set–out → 3.890.

**Conclusao:** o lado que ganha e sempre o lado da tendencia do mes (venda nos meses de queda, compra em jul/ago). O sinal "so venda" e deriva, nao borda do rompimento. Filtros de tendencia (EMA M15/H1) e de contexto nao anteciparam o regime de forma consistente. Sem SL, o perfil continua acerto 96–99% / perda grande ocasional.

## Grade I — tendencia lenta (ambos os lados, emerg. 1500), abr–jul / ago–out
D1 EMA10 +2.544/−1.274; D1 EMA20 +3.428/+931 (PF 1,69/1,20); D1 EMA50 +5.650/−1.040; H4 EMA200 +5.233/+1.020 (PF 2,32/1,22). Duas das quatro (D1 EMA20, H4 EMA200) positivas nos dois periodos operando AMBOS os lados; as outras duas falham em ago–out. Mesmo perfil sem SL (acerto 97–99%, perda ate US$ 1.500). Falta janela intocada (jan–mar) e custo de slippage/gap na emergencia.

## Grade J — estrutura de ganho (trailing largo/TP maior), filtro de tendencia lenta, emerg. 1500, abr–jul / ago–out
D1 EMA20: trail 400/300 TP1500 +3.641/+4.917 (PF 1,46/2,07; US$ 12,6 e 22,7 por op); trail 300/150 TP1000 +3.058/+3.428; trail 600/400 TP3000 +2.359/+6.265; rearm1 +3.429/+1.181; trail 400/300 + rearm1 +3.279/+5.218.
H4 EMA200: trail 400/300 +3.823/+4.683; 300/150 +3.126/+3.524; 600/400 +2.993/+1.445; rearm1 +5.415/+1.183; 400/300+rearm1 +3.479/+4.907.
20 de 20 positivas nos dois periodos. Ganho medio por operacao subiu de US$ 17 para US$ 31–69; mesmo perfil sem SL (acerto 96–99%, perda ate US$ 1.500). VIES: estrutura escolhida depois de ver ago–out; ainda falta janela intocada (jan–mar) e slippage/gap da emergencia.
