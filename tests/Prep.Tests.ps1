# [SIMULADO] «Preparar y cerrar MancoLab»: lo que se cambia se deshace exactamente al volver a abrir.
# Procesos, servicios, plan de energía y registro se simulan en memoria: no toca este Windows.
foreach ($m in $ZenTestModules) { . $m }
Use-ZenFakeSystem
$global:FakeSvc = @{}; $global:FakePlan = 'equilibrado'; $global:Killed = @()
function global:Stop-ZenProcessByName([string]$Name) { if ($Name -in 'chrome', 'Discord') { $global:Killed += $Name; return 1 }; return 0 }
function global:Get-Service { param([string]$Name, $ErrorAction) if (-not $global:FakeSvc.ContainsKey($Name)) { throw 'no existe' }; [pscustomobject]@{ Status = $global:FakeSvc[$Name]; StartType = 'Manual' } }
function global:Stop-Service { param([string]$Name, [switch]$Force, $ErrorAction, $WarningAction) $global:FakeSvc[$Name] = 'Stopped' }
function global:Start-Service { param([string]$Name, $ErrorAction, $WarningAction) $global:FakeSvc[$Name] = 'Running' }
function global:Test-ZenHighPerfActive { $global:FakePlan -eq 'maximo' }
function global:Get-ZenActiveScheme { $global:FakePlan }
function global:Set-ZenActiveScheme([string]$G) { $global:FakePlan = $G }
function global:Get-ZenUltimateScheme([switch]$Create) { 'maximo' }

Describe '[SIMULADO] Preparar para jugar y cerrar MancoLab' {
    $global:FakeSvc = @{ wuauserv = 'Running'; BITS = 'Running'; DoSvc = 'Stopped'; WSearch = 'Running' }
    $game = 'C:\Juegos\VALORANT-Win64-Shipping.exe'
    $st = Start-ZenPrepForGame @('chrome', 'Discord', 'noabierta') @($game)
    It 'cierra solo las apps marcadas que estaban abiertas' { Assert-Equal @('chrome', 'Discord') @($st.Closed) }
    It 'pausa solo los servicios que estaban en marcha' { Assert-Equal 3 @($st.Svc).Count; Assert-Equal 'Stopped' $global:FakeSvc.wuauserv; Assert-Equal 'Stopped' $global:FakeSvc.DoSvc }
    It 'activa el plan de máximo rendimiento y recuerda el anterior' { Assert-Equal 'maximo' $global:FakePlan; Assert-Equal 'equilibrado' $st.PrevScheme }
    It 'deja el juego en prioridad alta guardada en Windows' { $v = Read-ZenReg "$script:ZenIfeo\VALORANT-Win64-Shipping.exe\PerfOptions" 'CpuPriorityClass'; Assert-True ($v.Exists -and [int]$v.Value -eq 3) }
    It 'lo anotado sobrevive a guardarse en settings.json' { Save-ZenJson 'settings.json' @{ PrepRestore = $st }; $back = (Read-ZenJson 'settings.json').PrepRestore; Assert-Equal @($st.Svc) @($back.Svc); Assert-Equal $st.PrevScheme $back.PrevScheme }
    It 'al volver a abrir, todo queda exactamente como estaba' {
        $back = (Read-ZenJson 'settings.json').PrepRestore
        $r = Undo-ZenPrepForGame $back
        Assert-True $r.Ok
        Assert-Equal 'Running' $global:FakeSvc.wuauserv; Assert-Equal 'Running' $global:FakeSvc.WSearch
        Assert-Equal 'Stopped' $global:FakeSvc.DoSvc 'DoSvc estaba parado y debía seguir así'
        Assert-Equal 'equilibrado' $global:FakePlan
        Assert-False (Read-ZenReg "$script:ZenIfeo\VALORANT-Win64-Shipping.exe\PerfOptions" 'CpuPriorityClass').Exists 'quedó la prioridad del juego'
    }
    It 'si el juego ya tenía prioridad alta por su perfil, no se la quita al deshacer' {
        Write-ZenReg "$script:ZenIfeo\VALORANT-Win64-Shipping.exe\PerfOptions" 'CpuPriorityClass' 3 'DWord'
        $s2 = Start-ZenPrepForGame @() @($game); Assert-Equal 0 @($s2.Prio).Count
        [void](Undo-ZenPrepForGame $s2)
        Assert-True (Read-ZenReg "$script:ZenIfeo\VALORANT-Win64-Shipping.exe\PerfOptions" 'CpuPriorityClass').Exists
    }
    It 'si el plan ya era de máximo rendimiento, no lo toca' { $global:FakePlan = 'maximo'; $s3 = Start-ZenPrepForGame @() @(); Assert-True ($null -eq $s3.PrevScheme); [void](Undo-ZenPrepForGame $s3); Assert-Equal 'maximo' $global:FakePlan }
}
