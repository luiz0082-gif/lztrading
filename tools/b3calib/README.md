# Bateria de calibração B3 (WINZ26, ticks reais)

**O que é:** 24 execuções (8 EAs × 2–4 candidatos) no tester da Clear, 14–30/10/2026, WINZ26 com ticks reais (Model=4), depósito R$ 100.000. Cada candidato é uma **hipótese** (preset base + 1–2 mudanças justificadas em `make_calib.py`), não um valor otimizado.

**Como rodar**
1. Feche o terminal Clear.
2. `powershell -ExecutionPolicy Bypass -File tools\b3calib\run_calib.ps1` (ou `-Only HFT` para um EA). Cada execução leva alguns minutos; a bateria inteira leva horas.
3. Resultado: `docs\relatorios\calibracao\resumo.csv` e a tabela por EA no terminal (lucro, trades, acerto, fator de lucro, rebaixamento, pior dia, maior perda e diferença contra a BASE).

**Como ler (critérios antes de ver o resultado)**
- Só vale o candidato que: bate a BASE do mesmo EA, tem lucro líquido > 0 e fator de lucro ≥ 1,2, pelo menos 30 operações, e não piora o pior dia nem o rebaixamento da BASE.
- Diferença pequena entre candidatos = ruído (16 dias de dados). Escolher o melhor de 3 em 16 dias não é calibração: o vencedor precisa passar por uma janela posterior (setembro, ou novembro quando houver ticks) antes de virar preset oficial.
- Sem comissão/slippage no tester: descontar ~R$ 0,50 por contrato por operação.
- O fechamento das 17:30 está dentro dos resultados.

**Limites:** o tester da Clear tem `last` desalinhado do bid/ask; os EAs rodam com TP/SL e pendentes virtuais (por bid/ask) por isso. A execução ainda é otimista (sem fila). Só WIN; WDO fica para depois.
