# Copia a VantagePulse v1.09 para o terminal Clear, compila com o MetaEditor (nao fecha o terminal) e traz .ex5/log de volta ao projeto.
$T = 'C:\Users\luiz_\AppData\Roaming\MetaQuotes\Terminal\698B86206820B42976F30D28CAC50412\MQL5'
$P = Join-Path $PSScriptRoot '..\..\MQL5'
Copy-Item "$P\Experts\VantagePulse_B3\VantagePulse_B3_v1.09.mq5" "$T\Experts\VantagePulse_B3_v1.09.mq5" -Force
$log = "$T\Experts\compile_vp109.log"
Start-Process -Wait -FilePath 'C:\Program Files\Clear Investimentos MT5 Terminal\MetaEditor64.exe' `
    -ArgumentList "/compile:`"$T\Experts\VantagePulse_B3_v1.09.mq5`"", "/log:`"$log`""
Get-Content $log -Encoding Unicode | Select-String 'error|warning|Result' | Select-Object -First 20 | ForEach-Object { $_.Line -replace '^.*\\MQL5\\', '' }
Copy-Item $log "$P\Experts\VantagePulse_B3\compilados\compile_v109.log" -Force
Copy-Item "$T\Experts\VantagePulse_B3_v1.09.ex5" "$P\Experts\VantagePulse_B3\compilados\VantagePulse_B3_v1.09.ex5" -Force
Copy-Item "$T\Experts\VantagePulse_B3_v1.09.ex5" "$P\Experts\VantagePulse_B3\VantagePulse_B3_v1.09.ex5" -Force
Get-Item "$T\Experts\VantagePulse_B3_v1.09.ex5" | Select-Object Name, Length, LastWriteTime | Format-List | Out-String
