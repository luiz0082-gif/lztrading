# Confere a troca para pontos: repete 2 testes antigos (periodo 28/10-10/11, fechado) e compara.
$d="$env:APPDATA\MetaQuotes\Terminal\010E047102812FC0C18890992854220E"; $exe="C:\Program Files\MetaTrader 5 IC Markets Global\terminal64.exe"
$Out="$PSScriptRoot\chk"; New-Item -ItemType Directory -Force $Out | Out-Null
$p=Get-Process terminal64 | ? { $_.Path -eq $exe }
if($p){ [void]$p.CloseMainWindow(); "fechou: $($p.WaitForExit(90000))"; if(-not $p.HasExited){ exit 1 } }
Start-Sleep 3
$set=(Get-Content "$PSScriptRoot\..\..\MQL5\Experts\QuatroVelas_FX\presets\QVFX_XAU_M1_1_take1800pts_dev80_minON.set" -Encoding Unicode) -replace '^InpShowPanel=true','InpShowPanel=false' -replace '^InpCsv=true','InpCsv=false'
[IO.File]::WriteAllText("$d\MQL5\Profiles\Tester\qvchk.set",($set -join "`r`n"),[Text.Encoding]::Unicode)
$ini="$env:TEMP\qvchk.ini"
[IO.File]::WriteAllText($ini,"[Tester]`r`nExpert=QuatroVelas_FX\QuatroVelas_FX.ex5`r`nExpertParameters=qvchk.set`r`nSymbol=XAUUSD`r`nPeriod=M1`r`nModel=4`r`nExecutionMode=130`r`nOptimization=0`r`nFromDate=2026.10.28`r`nToDate=2026.11.11`r`nForwardMode=0`r`nDeposit=10000`r`nCurrency=USD`r`nLeverage=500`r`nVisual=0`r`nReport=qvchk_fx`r`nReplaceReport=1`r`nShutdownTerminal=1`r`n",[Text.Encoding]::Unicode)
$t=Get-Date; $q=Start-Process $exe "/config:$ini" -WindowStyle Minimized -PassThru
$ok=$q.WaitForExit(3600000); "fx fim=$ok min=$([int]((Get-Date)-$t).TotalMinutes)"
if(-not $ok){ "TEMPO"; exit 1 }
Get-ChildItem "$d\qvchk_fx*" | % { Copy-Item $_.FullName $Out -Force; $_.Name }
Remove-Item $ini,"$d\MQL5\Profiles\Tester\qvchk.set"
