# O que sustenta uma boa entrada no WIN e no WDO? (regiões, zonas e contexto) — 2026-10-23

Scripts: `tools/mba/mba_b3_sustenta.py` (features e testes), `mba_b3_signals_table.py` (tabela de sinais com duas barreiras), `mba_b3_htf_context.py` (TF maior). Tabelas: `docs/relatorios/mba/b3/sustenta*/`; logs `docs/relatorios/mba/b3/logs/sustenta_*.txt`. Ticks gravados pelo MBA (Clear), 14–23/10/2026, 8 pregões, 09:05–17:50.

## Método
53 variáveis medidas no instante da entrada, sem look-ahead: micro-estrutura (impulso, ticks/s, spread, fluxo agressor), volatilidade e deriva (1/5/15/60 min), **regiões e zonas** (máxima, mínima e fechamento do dia anterior; extremos do dia; range de abertura 15 min; pivôs de swing M5 e M15; **zonas de oferta/demanda M5 frescas**; número redondo; TWAP do dia; posição no range), horário e sequência. "Entrada errada" = o preço andou contra a posição (WIN 60 pts, WDO 2 pts) antes de andar a favor (WIN 80 pts, WDO 1,5 pt) dentro de 120 s (duas barreiras, só medida, sem stop). Dois níveis: (1) os trades do replay (WIN 400, WDO 170) e (2) **todos os sinais, 1 por segundo** (WIN 4.940, WDO 1.863), que dá poder estatístico. Teste: AUC (Mann-Whitney) por variável, descoberta (≤ 20/10) × validação (≥ 21/10), BH, permutação do máximo (embaralha o alvo dentro do dia).

## Fatos
**Nos trades do replay nada sustenta** (poucos trades): maior |AUC − 0,5| = 0,055 no WIN (limiar de permutação 0,119) e 0,126 no WDO (limiar 0,165); BH q ≥ 0,24. Só indícios na mesma direção do que aparece abaixo.

**Nos sinais, vários fatores sustentam, nos dois ativos, e se confirmam na validação** (limiar de permutação 0,032 no WIN e 0,057 no WDO):
| Fator (no instante da entrada) | WIN: erro baixo → alto | WDO |
|---|---|---|
| **Espaço até a zona fresca oposta (oferta p/ compra, demanda p/ venda, M5)** | erro 53% com espaço ≥ 975 pts; **66% com < 610 pts**; AUC 0,43, q < 0,001, validação p = 0,003 | erro 53% com espaço ≥ 13,5 pts; **69% com < 6,5 pts**; AUC 0,42, q = 0,003, validação p = 0,02 |
| Já andou na direção da entrada (deriva 1/5/15/60 min, distância ao TWAP, distância ao extremo oposto do dia) | 56–57% → 62–63% (AUC 0,53–0,54; validação p ≤ 0,02) | mesma direção (AUC 0,56–0,59 nos trades; sem q < 0,10) |
| Pouco espaço até a borda do range de abertura / já fora dele na direção | 58% → 65% (AUC 0,465; validação p = 0,001) | AUC 0,47 |
| Pouco espaço até máxima/mínima/fechamento do dia anterior | 56% → 63% (q ≤ 0,04) | AUC 0,45 (q = 0,22) |
O tamanho do efeito é modesto: cada fator move a taxa de entrada errada de 6 a 13 pontos percentuais. O maior é a **zona oposta próxima**.

**Não sustentam:** fluxo agressor, ticks/s, spread, volume, número redondo, pivôs de swing isolados.

## Leitura (inferência) e limites
- O padrão é coerente: a entrada vai mal quando **persegue um movimento já esticado** ou **bate numa região que tende a segurar** (zona fresca, borda do range de abertura, nível do dia anterior). Explicação não testada: o impulso se esgota na zona.
- Os sinais saem 1 por segundo e se sobrepõem no mesmo movimento: o N efetivo é menor que 4.940 e os p-valores são otimistas; os dias da validação são só 3.
- O alvo é de duas barreiras (TP 80/adversa 60 em 120 s), **não** o P&L do EA com recuo e escape. Que o veto melhore o resultado do EA ainda não foi medido. `prev_brl` e `min_desde_trade_anterior` também apareceram, mas vêm da sobreposição dos sinais e foram descartados.
- Direção do TF maior (M5/M15/H1) não ajuda: entrar contra o rumo do TF maior não piorou o trade (relatório anterior).

## Teste do veto no replay do EA (mesmo dia, 8 pregões, latência 50 ms, taxas do usuário)
Motor `mba_b3_calib.py` com dois vetos automáticos (sem inputs de usuário): não entrar com menos de X de espaço até a zona M5 fresca oposta (`zone_room`) e não entrar se o preço já andou ≥ Y na direção nos últimos 5 min (`drift5`). Comparado ao mesmo EA sem veto, diferença média por dia com IC95 por dia:
- **WIN com escape** (base +R$ 1.303): espaço ≥ 300 pts +R$ 13/dia (IC [−3; +43], 1/8 dias melhores); ≥ 600 pts −R$ 13 (IC [−112; +76]); ≥ 975 pts −R$ 34 (IC [−121; +22]); veto de deriva 500/225 pts: +3 e −80 (ICs incluem zero).
- **WIN sem escape** (base +R$ 591): +R$ 22/dia com 300 pts (IC [0; +52], 2/8 dias melhores), demais combinações de −R$ 13 a +R$ 74 com ICs largos que incluem zero.
- **WDO impulso 1 sem escape** (base +R$ 451): vetar piora: espaço ≥ 3/6,5/13,5 pts −R$ 10/−12/−24 por dia; **veto de deriva −R$ 86 a −R$ 132/dia** (IC exclui zero para deriva ≥ 4 pts).
Conclusão (inferência): os fatores que aumentam a "entrada errada" medida pelas duas barreiras **não** se traduzem em melhor resultado do EA. Boa parte das entradas que vão contra primeiro se recupera e fecha no recuo ou no TP; vetar entradas esticadas ou perto de zona remove ganhos junto com perdas. Nenhum veto foi implementado. Os p-valores do nível de sinais são otimistas (sinais sobrepostos), e 8 pregões não dão poder para um efeito pequeno no P&L.
