# Copia os fontes do IRC HFT para o terminal Clear, compila WIN e WDO e copia .ex5/log de volta ao projeto.
$T = 'C:\Users\luiz_\AppData\Roaming\MetaQuotes\Terminal\698B86206820B42976F30D28CAC50412\MQL5'
$P = Join-Path $PSScriptRoot '..\..\MQL5'
New-Item -ItemType Directory -Force "$T\Include\IRC_HFT", "$T\Experts\IRC_HFT", "$T\Include\LZ" | Out-Null
Copy-Item "$P\Include\IRC_HFT\*.mqh" "$T\Include\IRC_HFT\" -Force
Copy-Item "$P\Include\LZ\LZB3Eod.mqh" "$T\Include\LZ\" -Force
Copy-Item "$P\Experts\IRC_HFT\*.mq5" "$T\Experts\IRC_HFT\" -Force
foreach ($a in 'WIN', 'WDO') {
    $log = "$T\Experts\IRC_HFT\compile_$a.log"
    Start-Process -Wait -FilePath 'C:\Program Files\Clear Investimentos MT5 Terminal\MetaEditor64.exe' `
        -ArgumentList "/compile:`"$T\Experts\IRC_HFT\IRC_HFT_$a.mq5`"", "/log:`"$log`""
    "== $a"
    Get-Content $log -Encoding Unicode | Select-String 'error|warning|Result' | Select-Object -First 30 | ForEach-Object { $_.Line -replace '^.*\\MQL5\\', '' }
    Copy-Item $log "$P\Experts\IRC_HFT\" -Force
    Copy-Item "$T\Experts\IRC_HFT\IRC_HFT_$a.ex5" "$P\Experts\IRC_HFT\" -Force
}
