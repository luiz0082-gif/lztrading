param([string]$Out="$PSScriptRoot\hftfx")
$d="$env:APPDATA\MetaQuotes\Terminal\010E047102812FC0C18890992854220E"; $exe="C:\Program Files\MetaTrader 5 IC Markets Global\terminal64.exe"
New-Item -ItemType Directory -Force $Out | Out-Null
$p=Get-Process terminal64 | ? { $_.Path -eq $exe }
if($p){ $b="$env:TEMP\bk_ic_2511h"; New-Item -ItemType Directory -Force $b|Out-Null; Copy-Item "$d\config" "$b\config" -Recurse -Force; Copy-Item "$d\MQL5\Profiles\Charts" "$b\Charts" -Recurse -Force
 [void]$p.CloseMainWindow(); "fechou: $($p.WaitForExit(90000))"; if(-not $p.HasExited){ exit 1 } }
Start-Sleep 3
# 10 combinacoes: alvo 1/3/5/7/9 x repique on/off; resto = padrao do EA, perda diaria desligada
$set=@"
InpMagic=26112540
InpTradePullback=false||false||0||true||Y
InpTakeXAU=1||1||2||9||Y
InpUseDailyLoss=false
InpShowPanel=false
InpCsv=false
"@
[IO.File]::WriteAllText("$d\MQL5\Profiles\Tester\qvh_opt.set",$set,[Text.Encoding]::Unicode)
$ini="$env:TEMP\qvh.ini"
[IO.File]::WriteAllText($ini,"[Tester]`r`nExpert=QuatroVelas_HFT_FX\QuatroVelas_HFT_FX.ex5`r`nExpertParameters=qvh_opt.set`r`nSymbol=XAUUSD`r`nPeriod=M1`r`nModel=4`r`nExecutionMode=130`r`nOptimization=1`r`nOptimizationCriterion=0`r`nFromDate=2026.11.11`r`nToDate=2026.11.26`r`nForwardMode=0`r`nDeposit=10000`r`nCurrency=USD`r`nLeverage=500`r`nUseLocal=1`r`nUseRemote=0`r`nUseCloud=0`r`nVisual=0`r`nReport=qvh_M1A`r`nReplaceReport=1`r`nShutdownTerminal=1`r`n",[Text.Encoding]::Unicode)
$t=Get-Date; $q=Start-Process $exe "/config:$ini" -WindowStyle Minimized -PassThru
$ok=$q.WaitForExit(3600000); "fim=$ok min=$([int]((Get-Date)-$t).TotalMinutes)"
if(-not $ok){ "TEMPO: IC ficou em teste"; exit 1 }
Get-ChildItem "$d\qvh_M1A*" | % { $_.Name+' '+$_.Length; Copy-Item $_.FullName $Out -Force }
Copy-Item (Join-Path $d "Tester\cache\QuatroVelas_HFT_FX*") $Out -Force
Remove-Item $ini,"$d\MQL5\Profiles\Tester\qvh_opt.set"
Start-Process $exe; "IC reaberta"
