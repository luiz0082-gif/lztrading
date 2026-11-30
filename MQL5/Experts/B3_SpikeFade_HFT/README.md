# B3_SpikeFade_HFT v1.00

Fade de velas explosivas em WIN/WDO (tese = hipotese nao validada). Ver logica:
EXPLOSAO -> PAUSA -> FADE (contra) -> catraca de lucro -> FLIP a favor -> COOLDOWN.

- Catraca: arma com N pts; fecha quando devolve max(G fixo, G% do pico) ou quando o pico para (stall).
  Antes de armar, saida por fraqueza (pico >= WeakMin e parado WeakStall ms). Devolucao aperta quando a velocidade a favor morre.
- Flip: so apos fade fechado no lucro; preco precisa seguir FlipTrigger pts alem da saida em FlipWatch ms.
- Stop Loss: virtual, DESLIGADO (InpUseStopLoss=false). Defesa (SL/invalidacao) fica para a fase 2.
- Fecha tudo as 17:30 (LZB3Eod.mqh). Limite diario R$300 (bloqueia e fecha) e meta opcional.
- Risco sem SL: fade contra noticia/tendencia fica exposto ate voltar, limite diario ou 17:30; uma posicao por vez bloqueia novos episodios.
- Saidas virtuais (market): nao protegem se o terminal/VPS cair.
- CSV em MQL5/Files: SpikeFade_<simbolo>_<magic>_eventos.csv e _operacoes.csv (schema SF1).
- Presets: presets/*.set (WIN/WDO x moderado/agressivo). Valores iniciais de calibracao, NAO otimizados. WDO: pontos em unidades de preco (tick 0.5).
- Compilado 0 erros/0 avisos; nao testado em tester nem em conta.
