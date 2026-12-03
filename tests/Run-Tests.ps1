# =============================================================================
#  MancoLab - Pruebas automáticas (sin dependencias externas)
#
#  Uso:   powershell -NoProfile -ExecutionPolicy Bypass -File tests\Run-Tests.ps1 [-Filter texto]
#
#  Cada archivo *.Tests.ps1 se ejecuta en su propio proceso de PowerShell, con una carpeta de datos
#  temporal (MANCOLAB_DATA): nunca toca %ProgramData%\MancoLab.
#  Tipos de prueba (se indican en cada bloque):
#    [AUTO]      lógica pura, sin tocar Windows
#    [SIMULADO]  el registro y los servicios se sustituyen por unos en memoria: prueba el motor
#                de aplicar/revertir de verdad, pero NO escribe en el Windows real
#  Las pruebas en Windows real (Sandbox o PC de pruebas) se documentan aparte en docs\PRUEBAS.md.
# =============================================================================
param([string]$Filter = '')
$ErrorActionPreference = 'Continue'
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$files = @(Get-ChildItem -LiteralPath $here -Filter '*.Tests.ps1' | Where-Object { -not $Filter -or $_.Name -match $Filter } | Sort-Object Name)
$total = @{ Pass = 0; Fail = 0 }
$failures = @()
foreach ($f in $files) {
    $data = Join-Path ([IO.Path]::GetTempPath()) ("mancolab-test-" + [guid]::NewGuid().ToString('N').Substring(0, 8))
    New-Item -ItemType Directory -Path $data -Force | Out-Null
    $out = & powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "`$env:MANCOLAB_DATA='$data'; . '$here\TestKit.ps1'; . '$($f.FullName)'; Complete-ZenTests" 2>&1
    foreach ($line in $out) {
        $s = [string]$line
        if ($s -match '^RESULT (\d+) (\d+)$') { $total.Pass += [int]$Matches[1]; $total.Fail += [int]$Matches[2]; continue }
        if ($s -match '^\s+✗') { $failures += "$($f.Name): $($s.Trim())" }
        Write-Host $s
    }
    Remove-Item -LiteralPath $data -Recurse -Force -ErrorAction SilentlyContinue
}
Write-Host ''
Write-Host ("=" * 70)
Write-Host "Resultado: $($total.Pass) correctas · $($total.Fail) fallidas · $($files.Count) archivos"
if ($failures.Count) { Write-Host 'Fallidas:'; $failures | ForEach-Object { Write-Host "  $_" } }
exit $(if ($total.Fail -gt 0) { 1 } else { 0 })
