# Busca de configurações — noite de 25 para 26/11/2026

**O que foi feito:** combinações de **todas as variáveis** de cada EA ao mesmo tempo. Ficaram fixos só magic, painel, CSV, comissão, envio de ordens e compra e venda sempre juntas.

**Método:**
1. 1.000 combinações sorteadas em 7 dias.
2. As 80 melhores em mais 2 janelas curtas.
3. 150 a 240 vizinhas das melhores, nas 3 janelas.
4. As 12 melhores em 30 dias.
5. Um período fora (não usado para escolher).
6. Os campeões rodados de novo no EA original.

**Ferramentas:** `tools/gopt/` (`gopt.py`, `specs.py`, `specs_b3.py`, `rank.py`, `verify.py`). Os resultados de cada etapa estão em `hfx/`, `hb3/` e `mm112/`: csv por passagem, xml do tester, caches e casos `.txt`.

## 1. QuatroVelas_HFT_FX — XAUUSD M1 (IC, ticks reais, US$ 10 mil, 0,01 lote, comissão cobrada, atraso 130 ms)

| Etapa | Resultado |
|---|---|
| 1.000 combinações em 02–10/11 | 181 positivas |
| 80 melhores em 16–25/11 e 19–27/10 | 6 positivas nas 3 janelas |
| 240 vizinhas das 5 melhores | 125 positivas nas 3 janelas (região estável) |
| 12 melhores em 30 dias (27/10–25/11) | 12/12 positivas: **+1.415 a +2.084** |
| Fora (28/09–16/10) | 10/12 positivas, fracas: **+91 a +342** |

**Campeão (RESUMO_hfx.csv, rank 6):** 30 dias **+2.083,60**, 3.179 operações, PF 1,21, queda máx. 582, pior dia −235, 6/22 dias negativos. Fora: +342. Conferido no EA original: **idêntico**.

Configuração do campeão:
- **Entrada:** só a PERNA. Passo 500, volta 100, velas 4, esticado 2,0 ligado, raso 0,8, spread 30.
- **Fim do movimento:** fundo/topo 1,0, lateral 3 velas × 1,5, tempo 240 min. Horário 01:05–18:30.
- **Posições:** até 30 (8 por lado), trava de flutuante 100.
- **Saídas:** alvo 500 pts. **Stop 1200 pts E stop US$ 20 ligados.** Meta diária 200.

**Sem stop (perfil do operador):**
- 1.000 combinações deram 182 positivas e 3 robustas nas 3 janelas curtas.
- Nos 30 dias, **11 de 12 negativas** (−410 a −789). Só uma ficou positiva: +249, e +119 no período fora.
- Conclusão: no ouro, sem stop, as posições carregadas de um trecho para outro desfazem o ganho. **Não há configuração sem stop que funcione.**

## 2. QuatroVelas_HFT_B3 — WIN M1 (Clear, WINZ26_R ticks reais e WINZ26; 1 contrato; tester SEM custos; atraso 10 ms)

| Etapa | Resultado |
|---|---|
| 1.000 combinações em 03–11/11 (WINZ26_R) | 301 positivas; padrão do EA +6.224 |
| 80 melhores em 12–24/11 e 20–28/10 | 80/80 positivas |
| 150 vizinhas | quase todas positivas |
| 12 melhores em 30 dias (24/10–24/11) | 12/12 positivas nos 2 símbolos: R **+10,7k a +29,1k**, WINZ26 **+10,7k a +20,8k** |
| 120 vizinhas direto em 30 dias | **107/120 positivas nos 2 símbolos** |
| Fora (06–16/10, WINZ26) | **9/9 positivas**: +272 a +15.296 |

**Campeão F1 (RESUMO_hb3_final.csv):**
- **30 dias:** WINZ26_R +25.721 (2.093 operações, pior dia −3.057, 5/20 dias negativos); WINZ26 +26.628.
- **Fora:** +15.296 em 8 pregões, pior dia −2.712.
- **Conferido no EA original:** idêntico (+25.721, 2.093 operações).

Configuração do campeão F1:
- **Entrada:** só o REPIQUE. Velas 10, raso desligado, passo 15, volta 15, intervalo 30 s. Horário 10:30–17:25.
- **Fim do movimento:** só lateral, tempo 120 min.
- **Posições:** até 10, trava de flutuante R$ 2.000.
- **Saídas:** trailing 150/40 e fecha 17:30. **Sem stop.**

**Cuidados:**
- O tester da Clear não cobra corretagem nem emolumentos. São ~2.000 operações por mês com 1 contrato.
- O WINZ26 tem queda máxima absurda no tester (R$ 590 mil), uma falha conhecida da leitura de patrimônio da Clear. O "pior dia" é o número confiável.
- Novembro foi de alta forte no WIN. Outubro (fora) também deu lucro, mas é só 1 contrato e 2 meses.

## 3. MicroMomentum_B3_v112 — WIN M1 (Clear, idem)

| Etapa | Resultado |
|---|---|
| 1.000 combinações em 03–11/11 | 252 positivas; config do usuário (WINZ26_R 24/11) +180 |
| 80 melhores em 2 janelas | 14 robustas |
| 180 vizinhas | várias robustas |
| 12 em 30 dias | 5/12 positivas nos 2 símbolos |
| 2ª rodada: 200 vizinhas + 12 em 30 dias | **8/12 positivas nos 2 símbolos** |
| Fora (06–16/10, WINZ26) | 9/9 positivas, mas pequenas: +8 a +1.090 |

**Campeão r1-2 (RESUMO_mm112.csv):**
- **30 dias:** WINZ26_R +3.399 (2.359 operações, pior dia −1.272); WINZ26 +3.431.
- **Fora:** +1.090.
- **No EA original:** **+3.021, 2.146 operações**, diferente. O MM112 usa o relógio do computador (GetTickCount64) em pausas e controles, então o resultado no tester varia com a velocidade e a carga do PC. Não é reproduzível exatamente.

Configuração do campeão r1-2:
- **Entrada:** impulso 50 pts em 1.500 ms, 2 ticks, recuo 50%, impulso ≥ 2× spread, sem pausa entre entradas, 3 por vela.
- **Posições:** até 3, empilhar só se nenhuma estiver pior que R$ 20.
- **Saídas:** TP em dinheiro R$ 20, trailing 15/3/20%, tempo 300 s com mínimo R$ 5, escape 15 s, sem tendência. **Sem stop.**
- **Horário e limites:** 09:05–15:30, spread 5, stop diário R$ 300 (só bloqueia).

**Mais estável:** r2-11, sem nenhum dia negativo em 20 pregões nos 2 símbolos: +2.307 / +2.688. O ganho é limitado pela meta diária de R$ 100; fora deu +12.

**Stop de servidor:** desligado em todas, por causa dos artefatos do tester da Clear. Na config do usuário, ligar ou desligar não mudou nada (+180 nos dois).

## Não feito / limites

- Nenhum preset criado (aguardando decisão).
- Nenhum teste em demo.
- WDO não testado.
- Custos da B3 não descontados.
- Os 30 dias entraram na escolha das finalistas: o único período realmente limpo é o "fora".
