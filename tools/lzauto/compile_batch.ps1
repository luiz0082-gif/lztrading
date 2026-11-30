# Compila os EAs listados num JSON do lzauto_apply.py (so os aplicados) e resume o resultado.
# Uso: powershell -File compile_batch.ps1 -Term IC -Json applied_IC.json
param([string]$Term, [string]$Json, [string]$Only = "")
$ids = @{ IC = '010E047102812FC0C18890992854220E'; FP = '5194A13C185A318E8062DFAE26191AE3'; CLEAR = '698B86206820B42976F30D28CAC50412' }
$me  = @{ IC = 'C:\Program Files\MetaTrader 5 IC Markets Global\metaeditor64.exe'
          FP = 'C:\Program Files\FP Markets MT5 Terminal\metaeditor64.exe'
          CLEAR = 'C:\Program Files\Clear Investimentos MT5 Terminal\metaeditor64.exe' }
$exp = "$env:APPDATA\MetaQuotes\Terminal\$($ids[$Term])\MQL5\Experts"
$items = @((Get-Content $Json -Raw | ConvertFrom-Json)) | Where-Object { $_.model }
if ($Only -ne "") { $items = $items | Where-Object { $_.file -like $Only } }
$logDir = Join-Path $env:TEMP "lza_logs_$Term"   # MetaEditor nao grava log em caminho com acento/&
New-Item -ItemType Directory -Force $logDir | Out-Null
$out = @()
foreach ($it in $items) {
    $f = Join-Path $exp $it.file
    $log = Join-Path $logDir (($it.file -replace '[\\/ ]', '_') + '.log')
    & $me[$Term] /compile:"$f" /log:"$log" | Out-Null
    $txt = Get-Content $log -Encoding Unicode -ErrorAction SilentlyContinue
    $res = ($txt | Select-String -Pattern 'Result:').Line
    $out += "{0}`t{1}" -f $it.file, $res
}
$out
