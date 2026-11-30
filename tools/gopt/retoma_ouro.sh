#!/bin/bash
# retoma a varredura do MM ouro quando a fila da Clear terminar (uma busca por vez: memoria)
cd "C:/Users/luiz_/OneDrive/Área de Trabalho Luiz/EA & INDICADOR/EA MT5/lztrading/tools/gopt"
until [ "$(grep -c 'FILA TERMINADA' r3.log)" -ge 1 ]; do sleep 30; done
echo "$(date '+%d/%m %H:%M:%S') --- retomada apos a fila da Clear ---" >> mm260b/varredura.log
python mm260_sweep.py > mm260b/varredura_stdout2.txt 2>&1
