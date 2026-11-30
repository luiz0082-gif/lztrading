<#
 Roda a bateria de calibracao B3 no tester da Clear, uma execucao por vez, e resume os relatorios.
 Antes: FECHE o terminal Clear (o tester em linha de comando ignora /config com o terminal aberto).
 Uso:   powershell -ExecutionPolicy Bypass -File run_calib.ps1            (todas as 24)
        powershell -ExecutionPolicy Bypass -File run_calib.ps1 -Only HFT   (so as execucoes cujo nome contem HFT)
        -TimeoutMin 90 (limite por execucao)
 Saida: docs\relatorios\calibracao\CAL_*.htm, resumo.csv e tabela por EA no fim.
#>
param([string]$Only = "", [int]$TimeoutMin = 90)

$term  = "C:\Program Files\Clear Investimentos MT5 Terminal\terminal64.exe"
$data  = "C:\Users\luiz_\AppData\Roaming\MetaQuotes\Terminal\698B86206820B42976F30D28CAC50412"
$root  = "C:\Users\luiz_\OneDrive\Área de Trabalho Luiz\EA & INDICADOR\EA MT5\lztrading"
$ini   = Join-Path $root "tools\b3calib\ini"
$out   = Join-Path $root "docs\relatorios\calibracao"
New-Item -ItemType Directory -Force $out | Out-Null

$aberto = Get-Process terminal64 -ErrorAction SilentlyContinue | Where-Object { $_.Path -eq $term }
if ($aberto) { Write-Host "Feche o terminal Clear (MT5) antes de rodar e execute de novo." -ForegroundColor Yellow; exit 1 }

$files = Get-ChildItem $ini -Filter "CAL_*$Only*.ini" | Sort-Object Name
Write-Host ("{0} execucoes" -f $files.Count)
foreach ($f in $files) {
    $name = [IO.Path]::GetFileNameWithoutExtension($f.Name)
    $rep  = Join-Path $data ($name + ".htm")
    Remove-Item $rep -ErrorAction SilentlyContinue
    $t0 = Get-Date
    Write-Host ("[{0}] {1} ..." -f $t0.ToString("HH:mm:ss"), $name)
    $p = Start-Process -FilePath $term -ArgumentList "/config:`"$($f.FullName)`"" -PassThru
    if (-not $p.WaitForExit($TimeoutMin * 60000)) { Write-Host "   estourou $TimeoutMin min: encerrando" -ForegroundColor Red; $p.Kill(); Start-Sleep 5 }
    $dur = [int]((Get-Date) - $t0).TotalSeconds
    if (Test-Path $rep) { Copy-Item $rep (Join-Path $out ($name + ".htm")) -Force; Write-Host ("   ok em {0}s" -f $dur) -ForegroundColor Green }
    else { Write-Host ("   SEM RELATORIO ({0}s): veja o Diario do tester em {1}\Tester\*\Agent-*\logs" -f $dur, $env:APPDATA) -ForegroundColor Red }
}
python -X utf8 (Join-Path $root "tools\b3calib\summarize_calib.py")
