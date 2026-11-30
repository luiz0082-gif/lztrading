# Relatório de todos os CSV dos EAs (terminais + tester) — 12/11/2026

> Gerado antes de qualquer limpeza. **Nenhum CSV havia sido apagado** quando este relatório foi escrito.
> Escopo: pastas de dados dos terminais MT5 (`%APPDATA%\MetaQuotes\Terminal\*`, incl. `Common`) e do tester (`%APPDATA%\MetaQuotes\Tester\*`).
> Fora do escopo: CSVs de análise já versionados em `docs/relatorios/` e `MQL5/Experts/*/tests/` (são relatórios, não saída de EA).

## 1. Inventário geral

| Local | CSVs | Tamanho |
|---|---:|---:|
| IC Markets (010E04…) | 4.659 | 19,3 GB |
| FP Markets (5194A1…) | 2.104 | 2,7 GB |
| Exness (53785E…) | 736 | 0,24 GB |
| Clear / B3 (698B86…) | 4.941 | 3,4 GB |
| **Common (compartilhada)** | 2.696 | **81,2 GB** |
| Tester – AvaTrade (9B1010…) | 341 | 0,70 GB |
| Tester – FP (5194A1…) | 39 | 0,14 GB |
| Tester – Clear (698B86…) | 4 | 0,004 GB |
| **Total** | **≈ 15.520** | **≈ 108 GB** |

AvaTrade real, VectraGuard e demais pastas: 0 CSV. Instalações em `Program Files`: 0 CSV.

### Onde está o volume (Common, 81 GB)
| Família | Tamanho | Observação |
|---|---:|---|
| MarketBehaviorAnalyzer (MBA, forex/metais/índices, Raw/First Prudential) | ≈ 24 GB (XAUUSD Raw sozinho 9,6 GB, ainda sendo gravado em 12/11) | base dos estudos em `docs/relatorios/mba` |
| MarketBehaviorAnalyzer_B3 (WIN/WDO) | ≈ 21,3 GB + 2,0 GB de arquivo do teste1 | coletor B3 ativo até 06/11 |
| FX_AdaptiveTickMomentum_HFT (XAUUSD) | 26,5 GB | gerado em 10–11/11; 191.502 linhas lidas só nos arquivos pequenos |
| B3_OFI_HFT (WINZ26) | 7,4 GB | gerado em 11/11 |
| Demais (AurumSage, HFT_Logs, NewsShockLab) | < 0,02 GB | |

### Onde está o volume (terminais)
| EA / pasta | Terminal | Tamanho | Período |
|---|---|---:|---|
| MicroMomentum_V296 (902961/902981/2961) | IC | 6,1 GB | 03–12/11 |
| MicroMomentum (XAUUSD 1001…1060 e outros) | IC | ≈ 6,4 GB | 29/09–30/10 |
| MicroMomentum_V292 | IC | 1,2 GB | 01–03/11 |
| VEGAR | IC / FP | 3,6 GB / 0,33 GB | 22/09–13/10 |
| MicroMomentum_B3 (WIN/WDO) | Clear | ≈ 3,4 GB | 21/10–12/11 |
| HFT_Logs (v25/v26) | IC | 0,76 GB | 07–22/10 |
| FluxoVelas_Telemetria XAUUSD | IC | 0,48 GB | 30/09–04/10 |
| GPA_Telemetry | IC / FP | 0,45 / 0,17 GB | 22/09–12/11 |
| NEXUS_GUARD_PRO(_TEL6) | IC / FP / Exness | 0,06 / 0,51 / 0,05 GB | 14/09–16/10 |
| PDA_XAUUSD_M5_V2 | FP | 0,91 GB | 16/09–14/10 |
| LUMERA_PRO / PLUS_FX | FP / Exness / IC | ≈ 0,3 GB | 14–21/09 |
| FluxMatrix_PRO | IC / FP / Tester FP | 0,16 / 0,06 / 0,14 GB | 21/09–12/11 |
| Demais (LFR, PieceTrend, ChainScalper, AccelChain, LondonDrop, AurumSage, ApexFlow, ZOE, HFTShadow…) | vários | < 0,3 GB cada | |

## 2. Resultado das operações (CSVs de trades/deals/fills)

Somas brutas do que está nos arquivos de operações. **Cautelas:** (a) moeda é a de cada conta (USD nas contas forex, R$ no Clear); (b) o mesmo EA aparece com versões e magics diferentes, então não some linhas de versões distintas; (c) pastas "Analisados" e backups podem duplicar linhas; (d) não é backtest nem validação — é o que ficou gravado, com spreads/execução reais ou do tester de cada terminal.

### Real / demo
| EA (pasta) | Terminal | Trades | Resultado | Acerto |
|---|---|---:|---:|---:|
| MicroMomentum_B3 WINZ26_3001 | Clear | 1.435 | R$ +7.057 | 93,7% |
| MicroMomentum_B3 WDOX26_3002 | Clear | 435 | R$ +3.155 | 95,4% |
| MicroMomentum_B3 WINZ26_3301 | Clear | 73 | R$ −3.621 | 76,7% |
| MicroMomentum_B3 WINZ26_903201 / 903301 | Clear | 25 / 27 | R$ +255 / +99 | 88% / 100% |
| B3Agendado (ops 14–20/10, raiz) | Clear | 756 | R$ +3.781 | 63,5% |
| MicroMomentum_V296 902961 | IC | 784 | **−11.044,67** | 73,6% |
| MicroMomentum_V296 902981 | IC | 767 | +22,08 | 85,3% |
| MicroMomentum_V296 2961 | IC | 34 | +89,10 | 79,4% |
| MicroMomentum_V292 2921 | IC | 451 | +526,81 | 73,4% |
| MicroMomentum XAUUSD 1001 | IC | 401 | +235,82 | 92,3% |
| MicroMomentum XAUUSD 1041 | IC | 127 | −399,90 | 89,8% |
| MicroMomentum XAUUSD 1044 | IC | 95 | +123,81 | 100% |
| MicroMomentum XAUUSD 1050 / 1060 / 1040 / 1031 | IC | 89 / 249 / 106 / 215 | +67,19 / −7,80 / −54,50 / −30,35 | 91 / 92 / 88 / 97% |
| MicroMomentum XAUUSD.r 1001 / 1040 | FP | 66 / 112 | +33,82 / +27,38 | 94% / 99% |
| MicroMomentum XBRUSD 1001 / 1060 | FP | 48 / 94 | +13,20 / −1,89 | 98% / 94% |
| MicroMomentum XAUUSD 1001 | Exness | 29 | −79,88 | 89,7% |
| HFT_Logs v25 / v25_m… / v26_m… | IC | 293 / 12 / 13 | +213,84 / +9,29 / +9,15 | 100% |
| LFR | FP / IC / Exness | 2.924 / 474 / 34 | +1.710,92 / +458,14 / −50,57 | 34% / 33% / 44% |
| LUMERA_PRO (+Analisados) | FP | 607 (+530) | +631,77 (+498,38) | 31–32% |
| LUMERA_PRO (+Analisados) | Exness | 266 (+1.984) | −314,11 (−165,69) | 35–36% |
| ApexFlow_Scalper | FP (raiz) | 1.224 | +60,41 | 44,9% |
| PDA_XAUUSD_M5_V2 | FP | 52 | +108,42 | 48,1% |
| ChainScalper | FP / IC | 293 / 74 | −435,48 / −69,36 | 77% |
| AccelChain | FP / IC | 58 / 32 | −4,38 / +10,23 | 52% / 84% |
| LondonDrop | IC | 12 | −192,64 | 83,3% |
| AurumSage | FP | 39 | −292,30 | 23,1% |
| PieceTrend | IC | 84 | +5,56 | 3,6% (poucos ganhos grandes? verificar — dado atípico) |
| Nexus_Matrix R6.4.1 | FP | — | arquivos com coluna de lucro em formato inconsistente, não somados | — |

Pontos de atenção que o dado mostra (sem concluir causa):
- **V296 902961: −11.044,67 com 73,6% de acerto** — padrão de perda concentrada (poucas perdas grandes); coerente com o que já está na memória do projeto sobre o cesto de 05/08.
- Vários MicroMomentum têm acerto alto (90%+) mas resultado próximo de zero ou negativo: assimetria payoff × perda.
- B3: WINZ26_3301 (versão 3301) perdeu R$ 3.621 enquanto 3001 e WDO 3002 ganharam; não comparar sem mesmas datas.
- LFR/LUMERA: acerto ~31–35%, só lucram com payoff grande.

### Tester
| EA | Terminal | Trades | Resultado | Acerto |
|---|---|---:|---:|---:|
| MicroMomentum_V295 | AvaTrade tester | 118 | +3.550,40 | 95,8% |
| LZTrading (B3Agendado) | Clear tester | 499 | R$ +1.363 | 40,7% |
| FluxMatrix_PRO | FP tester | 536 linhas (sem coluna de lucro direta) | — | — |

Lucro de tester não prova edge (ver CLAUDE.md: custos, spread, execução; artefatos do tester da Clear).

## 3. Telemetria, candles e ticks (não são trades)
- `account.csv` do MicroMomentum (todas as versões): ≈ 0,8 GB de séries de saldo/equity/margem/lucro flutuante; úteis só para drawdown e exposição.
- GPA_Telemetry, VEGAR, NEXUS_GUARD_PRO, FluxoVelas_Telemetria, FluxMatrix_PRO (eventos/audit): telemetria densa por tick/barra (≈ 8,5 GB); sem resultado direto.
- FX_AdaptiveTickMomentum_HFT e B3_OFI_HFT: gravações de ticks/eventos de 26,5 GB e 7,4 GB gerados em 10–11/11, sem coluna de resultado; ainda não analisados.
- MBA / MBA_B3: dados brutos de candles/ticks. Já tiveram estudos próprios (`docs/relatorios/mba`: 10 ativos, ouro 12:15 VENDA e iene 22:1x COMPRA marginais; AUDUSD, BTCUSD, DXY sem padrão operável; B3 sem padrão direcional confirmado).

## 4. Anomalias e limitações desta análise
1. Arquivos > 200 MB não foram abertos linha a linha; apenas cabeçalho e tamanho.
2. Um arquivo de 39.554 linhas no `Common` (raiz) foi lido com coluna `profit` mas parece ser lista de símbolos/especificação — **não** é resultado de EA e foi ignorado.
3. Seis arquivos (LUMERA DEALS_EXPORT e Nexus_Matrix Trades) têm tipos mistos e não entraram nas somas.
4. Fusos, duplicatas e linhas incompletas não foram auditados em todos os arquivos (a soma pode duplicar linhas em pastas "Analisados").
5. Nada aqui valida estratégia: sem OOS, sem custos reais do tester, com versões/magics misturados.

## 5. Estado da limpeza
Pendente de confirmação de escopo (ver mensagem do assistente): MBA (≈ 47 GB) é base de pesquisa não reproduzível; arquivos de EAs ainda abertos em 12/11 (MBA XAUUSD Raw, FluxMatrix_PRO, GPA_Telemetry, MicroMomentum_B3, V296 902981) podem estar em uso por terminal ativo.
