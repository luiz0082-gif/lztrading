# B3_DOM_Recorder

Utilitário de captura online de DOM (`MarketBookAdd`/`OnBookEvent`/`MarketBookGet`) e ticks (`CopyTicks`) para o WIN/WDO. **Não envia ordens.** Serve apenas para gravar dados que o `B3_OFI_HFT` e o Strategy Tester (via replay) poderão consumir, já que o MT5 não mantém histórico retrospectivo de DOM por padrão.

## Instalação

1. Anexar ao gráfico do contrato desejado (ex.: `WINZ26`, `WDOZ26` — use o nome exato do contrato vigente no seu broker).
2. Deixar `AllowLiveTrading` fora de escopo (este EA nunca negocia).
3. Rodar durante o horário de pregão que você quer capturar. Pode ficar aberto o dia todo; faz rotação diária de arquivo se `InpRotateDaily=true`.

## Saída

Arquivos em `MQL5/Files/<InpOutputSubfolder>/<capture_id>_<symbol>_<AAAAMMDD>_{ticks,book,control,meta}.csv`, schema versionado (`schema_version` no `_meta.csv`).

- `_ticks.csv`: um `TICK` por linha, com `tick_source` (`EXPLICIT_FLAG`/`QUOTE_RULE`/`UNKNOWN`) conforme a flag do feed realmente permitir identificar o lado agressor.
- `_book.csv`: um `BOOK` por nível/lado, com `book_hash` para detectar snapshots repetidos (`quality_flags=DUPLICATE`).
- `_control.csv`: eventos `START/STOP/FLUSH/GAP/SESSION_CHANGE/*_BUFFER_OVERFLOW`.
- `_meta.csv`: metadados e, ao final (`OnDeinit`), o relatório de qualidade da sessão (`session_quality_grade` A/B/C/INVALID, conforme `03_B3_DOM_CAPTURE_REPLAY.md §7`).

## Limitações conhecidas (declaradas, não escondidas)

- `OnBookEvent` é uma notificação; o snapshot lido em `MarketBookGet()` pode já ser posterior ao evento. Estados intermediários do livro podem não ser capturados — isso não é um bug do recorder, é um limite do MT5.
- O timestamp de recepção do book (`receive_time_msc`) combina o segundo do servidor com o contador local de milissegundos do terminal; não é um timestamp de rede preciso.
- `tick_source=EXPLICIT_FLAG` só aparece se o broker realmente preencher `TICK_FLAG_BUY/SELL`. Caso contrário, todo o fluxo de agressão do `B3_OFI_HFT` fica marcado como inferido.
- Overflow de buffer é contado e registrado (`*_BUFFER_OVERFLOW` em `_control.csv`), nunca descartado silenciosamente.

## Pendências a validar pelo usuário

- ~~Compilação real no MetaEditor~~ — feita em 2026-11-10 (0 erros/0 warnings, terminal da Clear).
- Qualidade real de captura no seu servidor/broker (DOM válido, flags de agressor, taxa de snapshots) — só se mede rodando de fato.
