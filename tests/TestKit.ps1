# =============================================================================
#  MancoLab - Mini kit de pruebas: Describe / It / Assert-* y carga de módulos
# =============================================================================
$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [Text.Encoding]::UTF8
$script:ZenRoot = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
$ZenRoot = $script:ZenRoot
$script:TkPass = 0; $script:TkFail = 0
$ZenSync = [hashtable]::Synchronized(@{ LogQueue = (New-Object System.Collections.Concurrent.ConcurrentQueue[object]) })

# Módulos de lógica (los mismos que usa la aplicación, sin la interfaz). Cada prueba los carga con:
#   foreach ($m in $ZenTestModules) { . $m }      (a nivel de archivo, para que queden en el ámbito global)
$ZenTestModules = @('Core', 'Tweaks', 'Hardware', 'Network', 'Booster', 'Insights', 'Engine') | ForEach-Object { Join-Path $ZenRoot "src\$_.ps1" }

# Carga una sola función de un archivo de interfaz (sin cargar WPF)
function Import-ZenFunction([string]$File, [string]$Name) {
    $ast = [Management.Automation.Language.Parser]::ParseFile((Join-Path $ZenRoot "src\$File"), [ref]$null, [ref]$null)
    $fn = $ast.FindAll({ $args[0] -is [Management.Automation.Language.FunctionDefinitionAst] -and $args[0].Name -eq $Name }, $false) | Select-Object -First 1
    if (-not $fn) { throw "No se encontró $Name en $File" }
    $text = [regex]::Replace($fn.Extent.Text, '^function\s+' + [regex]::Escape($Name), "function global:$Name")
    . ([scriptblock]::Create($text))
}

function Describe([string]$Name, [scriptblock]$Body) { Write-Output ''; Write-Output "▸ $Name"; & $Body }
function It([string]$Name, [scriptblock]$Body) {
    try { & $Body; $script:TkPass++; Write-Output "    ✓ $Name" }
    catch { $script:TkFail++; Write-Output "    ✗ $Name — $($_.Exception.Message)" }
}
function Assert-True($Value, [string]$Msg = 'se esperaba verdadero') { if (-not $Value) { throw $Msg } }
function Assert-False($Value, [string]$Msg = 'se esperaba falso') { if ($Value) { throw $Msg } }
function Assert-Equal($Expected, $Actual, [string]$Msg = '') {
    $ok = $(if ($Expected -is [array] -or $Actual -is [array]) { (@($Expected) -join '|') -eq (@($Actual) -join '|') } else { [string]$Expected -eq [string]$Actual })
    if (-not $ok) { throw "$Msg esperado «$(@($Expected) -join ',')», obtenido «$(@($Actual) -join ',')»" }
}
function Assert-Throws([scriptblock]$Body, [string]$Msg = 'se esperaba un error') { $threw = $false; try { & $Body } catch { $threw = $true }; if (-not $threw) { throw $Msg } }
function Complete-ZenTests { Write-Output "RESULT $script:TkPass $script:TkFail" }

# ----------------------------------------------------------------------------- registro y servicios simulados
# Sustituye Read/Write/Remove-ZenReg y Set-ZenServiceStart por un almacén en memoria.
# $script:FakeReg['HKLM:\...\Clave|Nombre'] = @{ Value; Kind }. Permite simular bloqueos y fallos.
function Use-ZenFakeSystem {
    $global:FakeReg = @{}; $global:FakeLocked = @{}; $global:FakeFailAfter = -1; $global:FakeWrites = 0
    function global:Read-ZenReg([string]$Path, [string]$Name) {
        $k = "$Path|$Name"
        if ($global:FakeReg.ContainsKey($k)) { return @{ Exists = $true; Value = $global:FakeReg[$k].Value; Kind = $global:FakeReg[$k].Kind } }
        return @{ Exists = $false; Value = $null; Kind = $null }
    }
    function global:Write-ZenReg([string]$Path, [string]$Name, $Value, [string]$Kind = 'DWord') {
        $global:FakeWrites++
        if ($global:FakeFailAfter -ge 0 -and $global:FakeWrites -eq $global:FakeFailAfter + 1) { throw "Acceso denegado (simulado) en $Path\$Name" }   # falla solo esa escritura
        $k = "$Path|$Name"
        if ($global:FakeLocked.ContainsKey($k)) { return }   # una directiva lo pisa: la escritura «funciona» pero no cambia nada
        $global:FakeReg[$k] = @{ Value = $Value; Kind = $Kind }
    }
    function global:Remove-ZenReg([string]$Path, [string]$Name) { [void]$global:FakeReg.Remove("$Path|$Name") }
    function global:Get-ZenRegSubKeys([string]$Path) { @() }
    function global:Get-ZenRegValueNames([string]$Path) { @($global:FakeReg.Keys | Where-Object { $_ -like "$Path|*" } | ForEach-Object { ($_ -split '\|')[1] }) }
    function global:Set-ZenServiceStart([string]$Name, [string]$Mode) {
        $p = "HKLM:\SYSTEM\CurrentControlSet\Services\$Name"
        $v = @{ auto = 2; delayed = 2; manual = 3; disabled = 4 }[$Mode]; if ($null -eq $v) { return }
        Write-ZenReg $p 'Start' $v 'DWord'
        if ($Mode -eq 'delayed') { Write-ZenReg $p 'DelayedAutostart' 1 'DWord' } else { Remove-ZenReg $p 'DelayedAutostart' }
    }
    function global:Start-Service { param([Parameter(ValueFromRemainingArguments = $true)]$a) }
    function global:Stop-Service { param([Parameter(ValueFromRemainingArguments = $true)]$a) }
}
