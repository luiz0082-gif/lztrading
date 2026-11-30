# XAUUSD — tendência M5 + recuo + retomada no M1 (teste de falsificação)

Data: 2026-10-23. Script: `tools/mba/mba_xau_trend_pullback.py` (auditoria: `mba_xau_tp_audit.py`). Tabela completa: `resultados_completos.csv` (216 linhas).

## Hipótese e falsificação
H: em tendência M5, entrar na retomada após um recuo (M1) rende, depois do custo, mais que (a) entrar em tendência sem condição de recuo e (b) a mesma entrada invertida.
Falsificada se: retorno líquido ≤ 0 após custo, ou não melhor que baseline/placebo, ou não se repete na validação.

## Dados (fato)
Raw Trading XAUUSD M1, servidor, 2026-03-26 a 2026-10-23: 151 dias completos (~1379 barras/dia), 206.490 barras, 0 OHLC nulos, 0 fora de ordem; 1 linha isolada de 2024-01 descartada. Spread do feed ~7 pts (a FP real é ~25 pts) → custo round-turn testado: **8 pts** (feed) e **25 pts** (FP). Ponto = 0,01.
Divisão cronológica: treino até 2026-07-30 (60% dos dias), validação depois. Mesma ordem de amostra: 2.687–4.669 setups no treino e 1.840–3.173 na validação (sobrepostos no mesmo dia; IC por bootstrap de dias).

## Regras (sem look-ahead)
- Tendência: última barra M5 **fechada**: EMA20>EMA50, close>EMA50, EMA50 subindo em 6 barras; variante k=0,5 exige |EMA20−EMA50| ≥ 0,5·ATR5 (corta tendência fraca).
- Recuo: nos últimos 30 M1, topo→mínimo posterior com profundidade ≥ D·ATR1 (D=1,2,3), mínimo nos últimos 10 M1.
- Gatilho: M1 fecha acima da máxima anterior e é de alta; entrada na abertura da barra seguinte; cooldown 15 min. Venda simétrica.
- Saída: fechamento da barra a H minutos (15, 30, 60). Resultado líquido = movimento − custo.
- Grupos: SETUP, PLACEBO_INV (mesmo sinal, lado invertido), BASE_TREND (qualquer minuto em tendência, mesmo cooldown).
- Hipóteses testadas: 2 (k) × 3 (D) × 3 (H) × 2 (custo) × 3 grupos × 2 períodos = 216. Sem correção de múltiplos testes, pois nenhum resultado chegou perto de sobreviver.

## Resultado (fato observado, média líquida em pontos por trade)
- **Custo 25 pts (FP): todas as 18 combinações são negativas, no treino e na validação** (de −3 a −45).
- Custo 8 pts: SETUP oscila de sinal sem padrão entre treino e validação (ex.: D=3, H=30, k=0: −28,3 treino / +13,9 validação; D=1, H=15: −4,3 / −2,8). Nenhuma célula é positiva nos dois períodos de forma consistente.
- BASE_TREND (só estar em tendência) é ~−custo: o movimento bruto médio em tendência M5 é ≈ 0 neste período.
- O filtro de tendência forte (k=0,5) piorou o resultado.
- PLACEBO_INV também oscila de sinal entre períodos: o tamanho dessas oscilações é ruído.

## Inferência
Não há evidência de edge do padrão tendência+recuo+retomada em M1/M5 no ouro neste período: o bruto não se repete fora da amostra e é menor que o custo de 25 pts da FP.

## Limites
Só 7 meses e um regime (ouro de ~4.100–4.300); candles OHLC sem ordem intrabar (saída por horizonte fixo, sem alvo/stop); feed Raw Trading (spread menor que o da FP) usado como proxy de preço; spread histórico variável não modelado (custo fixo); uma única família de definição de tendência/recuo. Isso não prova que nenhuma versão funciona; prova que esta, como formalizada, não passa.

---
# Extensão (2026-10-23): mesma lógica em 10 ativos, custo menor
Script: `tools/mba/mba_tp_multi.py`; tabelas: `multi_<ativo>.csv`, `multi_todos.csv`. Dados M1 do MBA desde 2026-01-02 (XAUUSD/US30 desde 03-26), feeds Raw Trading (XAU, XAG, XTI, XBR, US500, USTEC, US30, DE40) e First Prudential (EURUSD, AUDUSD). Custo = 1× e 2× o spread mediano medido do feed (comissão do Raw **não** incluída: custo real é maior que o 1×). Mesmas regras, mesma divisão 60/40, 18 células por custo e ativo (360 células de SETUP).

| Ativo | Spread med. (pts) | Células >0 nos 2 períodos (custo 1×) | IC95 inferior >0 nos 2 |
|---|---|---|---|
| XAUUSD | 8,4 | 0/18 (mediana valid +0,8) | 0 |
| XBRUSD | 10 | 3/18 (+0,2 a +1,7 pts; ATR1≈80) | 0 |
| demais (AUD, EUR, XAG, XTI, US500, USTEC, US30, DE40) | 12–120 | 0/18 | 0 |

Nenhuma célula tem IC95 inferior positivo nos dois períodos. As 3 de XBRUSD têm média ≈ 0 e IC de ±25 pts: ruído, não edge. Com custo 2× nada passa. Conclusão: a lógica tendência+recuo+retomada em M1/M5 não sobrevive em nenhum dos 10 ativos, mesmo com custo ~1× spread.
Limites: 7–9 meses, saída por horizonte fixo, sem comissão, sem teste de outras definições de tendência/recuo ou de horizontes < 15 min.

---
# Extensão HFT em ticks reais (2026-10-23) — XAUUSD Raw Trading, 8,76 mi ticks, 2026-10-05..10-23 (15 dias)
Scripts: `mba_xau_ticks_hft.py`, `mba_xau_ticks_spread.py`, `mba_xau_ticks_lat.py`; tabelas `ticks_hft_xau*.csv`. Entrada no ask/bid real do tick em t+latência, saída no bid/ask real em t+latência+h (spread real pago nas duas pontas); sem comissão; cooldown 1 s; metades cronológicas (7 e 8 dias). Spread mediano 9 pts, p10 = 5.

Fatos: (1) continuação existe: sinais A_ea e spike S_W500_X40 têm resultado líquido −4,3 e −3,2 contra −8,5 de entrada aleatória, igual nas duas metades; FADE (contra) é pior (−12 a −16). Ganho bruto (mid) ≈ +4 a +7,5 pts. (2) Sem latência e só com spread ≤5 pts na entrada, líquido +0,1 a +2,2 pts/trade nas duas metades (IC95 inferior ≈ 0, não excluindo zero). (3) **Com latência o edge some**: líquido do melhor sinal (S_W500_X40, spread≤5, h=1 s): +1,96 (0 ms) → −1,50 (25 ms) → −2,30 (50) → −3,04 (100) → −4,17 (250). O ganho bruto cai de 7,55 para 3,3 pts em 50 ms.
Inferência: o efeito é de microestrutura de latência (sub-25 ms), consumido pelo spread; retail MT5 (VPS ~20–100 ms + slippage) fica no lado negativo. Limites: 15 dias, 1 feed, sem comissão, fill perfeito (sem requote/rejeição), latência modelada como atraso fixo.
