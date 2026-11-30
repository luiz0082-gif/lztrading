param([string]$Out="$PSScriptRoot\fxopt")
$d="$env:APPDATA\MetaQuotes\Terminal\010E047102812FC0C18890992854220E"; $exe="C:\Program Files\MetaTrader 5 IC Markets Global\terminal64.exe"
New-Item -ItemType Directory -Force $Out | Out-Null
$p=Get-Process terminal64 | ? { $_.Path -eq $exe }
if($p){ $b="$env:TEMP\bk_ic_2511"; New-Item -ItemType Directory -Force $b|Out-Null; Copy-Item "$d\config" "$b\config" -Recurse -Force; Copy-Item "$d\MQL5\Profiles\Charts" "$b\Charts" -Recurse -Force
 [void]$p.CloseMainWindow(); "fechou: $($p.WaitForExit(90000))"; if(-not $p.HasExited){ exit 1 } }
Start-Sleep 3
$set=@"
InpMagic=26112530
InpLookback=2||2||8||10||Y
InpNetDirection=true
InpUseMinDepth=false
InpUseMinMove=false||false||0||true||Y
InpMinMove=0.5
InpNewSignal=1
InpMaxPositions=15
InpEodAtivo=false||false||0||true||Y
InpEodHora=22
InpEodMinuto=45
InpTakeXAU=3||3||5||18||Y
InpTrailAurelis=true
InpAurPctStart=60||60||20||80||Y
InpAurPctEnd=30
InpCommissionLot=7
InpUseDailyLoss=false
InpShowPanel=false
InpCsv=false
"@
[IO.File]::WriteAllText("$d\MQL5\Profiles\Tester\qvfx_opt.set",$set,[Text.Encoding]::Unicode)
foreach($j in @(@("M1A","M1","2026.11.11","2026.11.26"),@("M5A","M5","2026.11.11","2026.11.26"),@("M1B","M1","2026.10.28","2026.11.11"),@("M5B","M5","2026.10.28","2026.11.11"))){
 $ini="$env:TEMP\qvfx_$($j[0]).ini"
 [IO.File]::WriteAllText($ini,"[Tester]`r`nExpert=QuatroVelas_FX\QuatroVelas_FX.ex5`r`nExpertParameters=qvfx_opt.set`r`nSymbol=XAUUSD`r`nPeriod=$($j[1])`r`nModel=4`r`nExecutionMode=130`r`nOptimization=1`r`nOptimizationCriterion=0`r`nFromDate=$($j[2])`r`nToDate=$($j[3])`r`nForwardMode=0`r`nDeposit=10000`r`nCurrency=USD`r`nLeverage=500`r`nUseLocal=1`r`nUseRemote=0`r`nUseCloud=0`r`nVisual=0`r`nReport=qvfx_$($j[0])`r`nReplaceReport=1`r`nShutdownTerminal=1`r`n",[Text.Encoding]::Unicode)
 $t=Get-Date; $q=Start-Process $exe "/config:$ini" -WindowStyle Minimized -PassThru
 $ok=$q.WaitForExit(5400000); "$($j[0]) fim=$ok min=$([int]((Get-Date)-$t).TotalMinutes)"
 if(-not $ok){ "TEMPO: IC ficou aberta em teste"; exit 1 }
 Get-ChildItem "$d\qvfx_$($j[0])*" | % { $_.Name+' '+$_.Length; Copy-Item $_.FullName $Out -Force }
}
New-Item -ItemType Directory -Force (Join-Path $Out "cache") | Out-Null; Copy-Item (Join-Path $d "Tester\cache\QuatroVelas_FX*") (Join-Path $Out "cache") -Force
Start-Process $exe; "IC reaberta"
