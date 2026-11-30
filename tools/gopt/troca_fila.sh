#!/bin/bash
# espera o PriceAction M1 terminar e troca a fila (sem PH BOT M15 e MicroTrend; entra MM B3 v1.30)
cd "C:/Users/luiz_/OneDrive/Área de Trabalho Luiz/EA & INDICADOR/EA MT5/lztrading/tools/gopt"
until grep -q "\[pam1s\] FIM varredura" r3.log; do sleep 20; done
powershell -NoProfile -Command "Get-CimInstance Win32_Process -Filter \"Name='python.exe'\" | ?{\$_.CommandLine -like '*run_sweep.py pam1s*'} | %{Stop-Process -Id \$_.ProcessId -Force}; Get-Process terminal64,metatester64 -EA SilentlyContinue | ?{\$_.Path -like 'C:\Clear_GOPT\*'} | Stop-Process -Force"
sleep 5
echo "$(date '+%d/%m %H:%M:%S') --- fila trocada: pam5b phb5 mm130n mm130a mm130r ---" >> r3.log
python run_sweep.py pam5b phb5 mm130n mm130a mm130r > r3_sweep_stdout2.txt 2>&1
