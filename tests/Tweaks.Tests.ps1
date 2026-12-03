# [SIMULADO] Motor de ajustes: aplicar → comprobar → revertir → comparar con el original.
# El registro y los servicios se sustituyen por unos en memoria (Use-ZenFakeSystem): se ejecuta el motor real
# de MancoLab, pero no se escribe nada en este Windows.
foreach ($m in $ZenTestModules) { . $m }
Use-ZenFakeSystem
$script:ZenNoRecheck = $true   # sin la espera de 2,5 s de la segunda comprobación

# Ajustes que el motor maneja solo con registro y servicios (los demás usan powercfg, bcdedit, red o Defender
# y necesitan un Windows real → Sandbox)
$pure = @($script:ZenTweaks | Where-Object { ($_.Reg -or $_.Services) -and -not $_.Apply -and -not $_.Revert -and -not $_.Test -and -not $_.Available -and -not $_.RegFn })
$custom = @($script:ZenTweaks | Where-Object { $pure -notcontains $_ })

# Estado «original» inventado pero realista: la mitad de los valores no existen y la otra mitad tienen otro valor
function Set-FakeOriginal($t, [int]$Seed) {
    $global:FakeReg = @{}; $global:FakeLocked = @{}; $global:FakeFailAfter = -1; $global:FakeWrites = 0
    $i = $Seed; $orig = @{}
    foreach ($r in @(Get-ZenTweakRegistry $t)) {
        if (-not $r) { continue }
        $k = "$($r.P)|$($r.N)"
        if (($i++ % 2) -eq 0) { $orig[$k] = $null; continue }
        $v = $(if ($r.T -in 'DWord', 'QWord') { [int]$r.V + 7 } elseif ($r.T -eq 'Binary') { @(9, 9, 9) } else { 'original' })
        $global:FakeReg[$k] = @{ Value = $v; Kind = $r.T }; $orig[$k] = $v
    }
    foreach ($s in @($t.Services)) { if ($s) { Set-ZenServiceStart $s.N 'manual'; $global:FakeWrites = 0 } }
    return $orig
}
function Assert-Original($t, $orig) {
    foreach ($k in $orig.Keys) {
        $p, $n = $k -split '\|', 2; $cur = Read-ZenReg $p $n
        if ($null -eq $orig[$k]) { Assert-False $cur.Exists "$n debía no existir" }
        else { Assert-True ($cur.Exists -and (Test-ZenValueEqual $cur.Value $orig[$k])) "$n no volvió a $($orig[$k]) (tiene $($cur.Value))" }
    }
    foreach ($s in @($t.Services)) { if ($s) { Assert-Equal 'manual' (Get-ZenServiceStart $s.N) "servicio $($s.N)" } }
}
function Reset-Backup { Save-ZenJson 'backup.json' @{ tweaks = @{} } }

Describe '[AUTO] Catálogo de ajustes' {
    It "hay $($script:ZenTweaks.Count) ajustes con identificador único" { $d = @($script:ZenTweaks | Group-Object { $_.Id } | Where-Object Count -gt 1); Assert-Equal 0 $d.Count "repetidos: $($d.Name -join ', ')" }
    It 'todos tienen nombre, categoría y riesgo válido' { foreach ($t in $script:ZenTweaks) { Assert-True ($t.Name -and $t.Cat) "$($t.Id) sin nombre o categoría"; Assert-True ($t.Risk -in 'Seguro', 'Moderado', 'Avanzado') "$($t.Id): riesgo «$($t.Risk)»" } }
    It 'todos tienen su nivel de evidencia' { foreach ($t in $script:ZenTweaks) { Assert-True ($script:ZenEvidence.ContainsKey($t.Id)) "$($t.Id) sin evidencia" } }
    It 'todo ajuste con aplicación propia tiene su reversión' { foreach ($t in $custom) { if ($t.Apply) { Assert-True ([bool]$t.Revert) "$($t.Id) no tiene Revert" } } }
    It 'ningún valor del registro lo cambian dos ajustes con valores distintos (conflictos)' {
        $seen = @{}; $bad = @()
        foreach ($t in $script:ZenTweaks) { foreach ($r in @($t.Reg)) { if (-not $r) { continue }; $k = "$($r.P)|$($r.N)"; if ($seen.ContainsKey($k) -and -not (Test-ZenValueEqual $seen[$k].V $r.V)) { $bad += "$($seen[$k].Id)/$($t.Id): $($r.N)" }; $seen[$k] = @{ Id = $t.Id; V = $r.V } } }
        Assert-Equal 0 $bad.Count "conflictos: $($bad -join '; ')"
    }
}

Describe "[SIMULADO] Aplicar y revertir cada ajuste de registro/servicios ($($pure.Count) ajustes)" {
    $n = 0
    foreach ($t in $pure) {
        $n++
        It "$($t.Id): aplica, se comprueba y vuelve exactamente al original" {
            Reset-Backup; $orig = Set-FakeOriginal $t $n
            $a = Invoke-ZenTweakApply $t; Assert-True $a.Ok "no aplicó: $($a.Error)"
            Assert-Equal 'on' (Get-ZenTweakState $t) 'estado tras aplicar'
            $r = Invoke-ZenTweakRevert $t; Assert-True $r.Ok "no revirtió: $($r.Error)"
            Assert-Original $t $orig
            Assert-False ((Read-ZenBackup).tweaks.ContainsKey($t.Id)) 'la copia debía borrarse tras revertir'
        }
    }
}

Describe '[SIMULADO] Situaciones de error' {
    $t = @($pure | Where-Object { @(Get-ZenTweakRegistry $_).Count -ge 2 })[0]
    It "aplicar dos veces no pisa el valor original guardado ($($t.Id))" {
        Reset-Backup; $orig = Set-FakeOriginal $t 1
        [void](Invoke-ZenTweakApply $t); [void](Invoke-ZenTweakApply $t)
        [void](Invoke-ZenTweakRevert $t); Assert-Original $t $orig
    }
    It 'si falla a mitad (acceso denegado en el 2.º valor), deshace lo que alcanzó a cambiar' {
        Reset-Backup; $orig = Set-FakeOriginal $t 1; $global:FakeFailAfter = 1
        $a = Invoke-ZenTweakApply $t; Assert-False $a.Ok 'debía fallar'
        $global:FakeFailAfter = -1; Assert-Original $t $orig
        Assert-False ((Read-ZenBackup).tweaks.ContainsKey($t.Id)) 'quedó una copia a medias'
    }
    It 'sin permisos (falla la primera escritura) no cambia nada' {
        Reset-Backup; $orig = Set-FakeOriginal $t 1; $global:FakeFailAfter = 0
        $a = Invoke-ZenTweakApply $t; Assert-False $a.Ok
        $global:FakeFailAfter = -1; Assert-Original $t $orig
    }
    It 'si una directiva bloquea el valor, avisa en vez de decir «aplicado» y se puede revertir' {
        Reset-Backup; $orig = Set-FakeOriginal $t 1
        $r0 = @(Get-ZenTweakRegistry $t)[0]; $global:FakeLocked["$($r0.P)|$($r0.N)"] = $true
        $a = Invoke-ZenTweakApply $t; Assert-False $a.Ok 'dijo aplicado'; Assert-True $a.Unverified
        Assert-True ((Read-ZenBackup).tweaks[$t.Id].applied) 'debía conservar la copia'
        $global:FakeLocked = @{}; $r = Invoke-ZenTweakRevert $t; Assert-True $r.Ok; Assert-Original $t $orig
    }
    It 'si al revertir un valor no vuelve, conserva la copia para reintentar' {
        Reset-Backup; $orig = Set-FakeOriginal $t 2
        [void](Invoke-ZenTweakApply $t)
        $r0 = @(Get-ZenTweakRegistry $t | Where-Object { $orig["$($_.P)|$($_.N)"] -ne $null })[0]
        if ($r0) {
            $global:FakeLocked["$($r0.P)|$($r0.N)"] = $true
            $r = Invoke-ZenTweakRevert $t; Assert-False $r.Ok 'dijo revertido'
            Assert-True ((Read-ZenBackup).tweaks.ContainsKey($t.Id)) 'borró la copia'
            $global:FakeLocked = @{}; $r = Invoke-ZenTweakRevert $t; Assert-True $r.Ok; Assert-Original $t $orig
        }
    }
    It 'un backup.json dañado no hace perder los valores originales' {
        Reset-Backup; $orig = Set-FakeOriginal $t 1
        [void](Invoke-ZenTweakApply $t); Save-ZenJson 'otro.json' @{}   # fuerza un .bak bueno con el ajuste aplicado
        $dir = Get-ZenDataDir; Copy-Item "$dir\backup.json" "$dir\backup.json.bak" -Force
        [IO.File]::WriteAllText("$dir\backup.json", '{"tweaks":')
        $r = Invoke-ZenTweakRevert $t; Assert-True $r.Ok; Assert-Original $t $orig
    }
    It 'por lotes: aplica varios y los revierte todos' {
        Reset-Backup; $global:FakeReg = @{}; $global:FakeLocked = @{}; $global:FakeFailAfter = -1
        $ids = @($pure | Select-Object -First 6 | ForEach-Object { $_.Id })
        $r = Invoke-ZenTweakBatch -Ids $ids -Apply $true -RestorePoint $false
        Assert-Equal $ids.Count @($r.Items | Where-Object { $_.Ok }).Count 'aplicados'
        $r = Invoke-ZenTweakBatch -Ids $ids -Apply $false -RestorePoint $false
        Assert-Equal $ids.Count @($r.Items | Where-Object { $_.Ok }).Count 'revertidos'
        Assert-Equal 0 $global:FakeReg.Count 'quedaron valores que no existían'
    }
}

Describe '[SIMULADO] Valores que Windows vuelve a crear al revertir (AllowTelemetry)' {
    $t = Get-ZenTweak 'Telemetry'
    $p = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\DataCollection'
    $entry = @{ reg = @(@{ P = $p; N = 'AllowTelemetry'; Existed = $false; Value = $null; Kind = 'DWord' }); svc = @() }
    It 'si Windows lo recrea con su propio valor, cuenta como revertido' {
        $global:FakeReg = @{}; $global:FakeLocked = @{}; $global:FakeFailAfter = -1
        $global:FakeReg["$p|AllowTelemetry"] = @{ Value = 1; Kind = 'DWord' }
        Assert-Equal $null (Test-ZenTweakRestored $entry $t)
    }
    It 'si sigue con el valor que puso MancoLab, avisa que no se pudo borrar' {
        $global:FakeReg = @{}; $global:FakeReg["$p|AllowTelemetry"] = @{ Value = 0; Kind = 'DWord' }
        $why = Test-ZenTweakRestored $entry $t
        Assert-True ([string]$why -match 'no se pudo borrar') "motivo: $why"
    }
    It 'si ya estaba en 0 antes de MancoLab, al revertir se restaura a 1 en vez de borrarse' {
        Reset-Backup; $global:FakeReg = @{}; $global:FakeLocked = @{}; $global:FakeFailAfter = -1
        $global:FakeReg["$p|AllowTelemetry"] = @{ Value = 0; Kind = 'DWord' }
        [void](Invoke-ZenTweakApply $t); $r = Invoke-ZenTweakRevert $t; Assert-True $r.Ok "no revirtió: $($r.Error)"
        $cur = Read-ZenReg $p 'AllowTelemetry'; Assert-True ($cur.Exists -and [int]$cur.Value -eq 1) "quedó en $($cur.Value)"
    }
}

Describe '[SIMULADO] Optimizaciones para juegos en ventana (valor compartido con otras opciones)' {
    $t = Get-ZenTweak 'WindowedOpt'; $k = 'HKCU:\Software\Microsoft\DirectX\UserGpuPreferences|DirectXUserGlobalSettings'
    It 'conserva las otras opciones de gráficos y vuelve exacto al revertir' {
        Reset-Backup; $global:FakeReg = @{}; $global:FakeLocked = @{}; $global:FakeFailAfter = -1
        $global:FakeReg[$k] = @{ Value = 'VRROptimizeEnable=0;AutoHDREnable=1;SwapEffectUpgrade=0;'; Kind = 'String' }
        $a = Invoke-ZenTweakApply $t; Assert-True $a.Ok "no aplicó: $($a.Error)"
        $v = [string](Read-ZenReg 'HKCU:\Software\Microsoft\DirectX\UserGpuPreferences' 'DirectXUserGlobalSettings').Value
        Assert-Equal 'VRROptimizeEnable=0;AutoHDREnable=1;SwapEffectUpgrade=1;' $v 'valor aplicado'
        $r = Invoke-ZenTweakRevert $t; Assert-True $r.Ok
        Assert-Equal 'VRROptimizeEnable=0;AutoHDREnable=1;SwapEffectUpgrade=0;' ([string](Read-ZenReg 'HKCU:\Software\Microsoft\DirectX\UserGpuPreferences' 'DirectXUserGlobalSettings').Value) 'valor original'
    }
    It 'si el valor no existía, al revertir se borra' {
        Reset-Backup; $global:FakeReg = @{}
        [void](Invoke-ZenTweakApply $t); Assert-Equal 'on' (Get-ZenTweakState $t)
        [void](Invoke-ZenTweakRevert $t); Assert-False (Read-ZenReg 'HKCU:\Software\Microsoft\DirectX\UserGpuPreferences' 'DirectXUserGlobalSettings').Exists
    }
}

Describe '[INFO] Ajustes que necesitan Windows real (no cubiertos por la simulación)' {
    It "$($custom.Count) ajustes con powercfg, bcdedit, red, Defender u otras comprobaciones: $(@($custom | ForEach-Object { $_.Id }) -join ', ')" { }
}

Describe '[AUTO] Motor de optimización · niveles, impacto y modos' {
    $all = @{}; foreach ($t in $script:ZenTweaks) { $all[$t.Id] = 'off' }
    It 'cada ajuste tiene nivel 1-3 (ninguno bloqueado hoy)' { foreach ($t in $script:ZenTweaks) { $l = Get-ZenTweakLevel $t; Assert-True ($l -ge 1 -and $l -le 3) "$($t.Id): nivel $l" } }
    It 'los de comodidad se marcan como beneficio funcional, no de FPS' { Assert-Equal 'funcional' (Get-ZenTweakImpact (Get-ZenTweak 'Widgets')) }
    It 'los sin evidencia se marcan como impacto no demostrado' { Assert-Equal 'nodemo' (Get-ZenTweakImpact (Get-ZenTweak 'Nagle')) }
    It 'equilibrado solo incluye ajustes con evidencia y de riesgo 1-2' { $p = @(Get-ZenModePlan 'balanced' $all 8); Assert-True ($p.Count -gt 0); foreach ($i in $p) { $t = Get-ZenTweak $i.Id; Assert-True ((Get-ZenEvidence $t.Id).Auto) "$($i.Id) sin evidencia"; Assert-True ((Get-ZenTweakLevel $t) -le 2) "$($i.Id) nivel alto" } }
    It 'rendimiento máximo muestra TODOS los ajustes compatibles, también los pequeños' { $p = @(Get-ZenModePlan 'max' $all 8); Assert-Equal $script:ZenTweaks.Count $p.Count }
    It 'rendimiento máximo deja desmarcados los perjudiciales y los avanzados, con su motivo' {
        $p = @(Get-ZenModePlan 'max' $all 8)
        foreach ($id in 'AutoMaintenance', 'InputQueue') { $i = @($p | Where-Object { $_.Id -eq $id })[0]; Assert-False $i.Checked "$id marcado"; Assert-True ([bool]$i.Why) }
        foreach ($i in $p) { if ((Get-ZenTweakLevel (Get-ZenTweak $i.Id)) -ge 3) { Assert-False $i.Checked "$($i.Id) avanzado marcado" } }
    }
    It 'con 4 hilos, los que cargan la CPU vienen desmarcados' { $p = @(Get-ZenModePlan 'max' $all 4); foreach ($i in $p) { if ((Get-ZenTweak $i.Id).CpuCaution) { Assert-False $i.Checked "$($i.Id) marcado" } } }
    It 'no propone lo que ya está aplicado ni lo no disponible' { $st = $all.Clone(); $st['GameMode'] = 'on'; $st['HAGS'] = 'na'; $p = @(Get-ZenModePlan 'max' $st 8); Assert-False (@($p | Where-Object { $_.Id -in 'GameMode', 'HAGS' }).Count) }
    It 'el resumen cuenta niveles, reinicios y lo que se sacrifica' { $s = Get-ZenPlanSummary @('GameMode', 'SvcSearch', 'HVCI'); Assert-Equal 3 $s.Count; Assert-Equal 1 $s.L1; Assert-Equal 1 $s.L2; Assert-Equal 1 $s.L3; Assert-True ($s.Reboot -ge 1); Assert-True (@($s.Lose).Count -ge 1) }
}