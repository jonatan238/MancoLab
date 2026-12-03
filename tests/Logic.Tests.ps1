# [AUTO] Lógica pura: Laboratorio, diagnóstico, memoria, red y utilidades. No toca Windows.
foreach ($m in $ZenTestModules) { . $m }
Import-ZenFunction 'UI.Platform.ps1' 'Get-ZenLabAdvice'
Import-ZenFunction 'Assistant.ps1' 'Get-ZenHogs'

Describe '[AUTO] Procesos que más consumen (Get-ZenHogs)' {
    $script:ZenSystemProcs = 'System|Idle|svchost'
    $procs = @(
        @{ Name = 'chrome'; Cpu = 2.0; Memory = 300MB }
        @{ Name = 'chrome'; Cpu = 3.0; Memory = 200MB }
        @{ Name = 'Discord'; Cpu = 4.0; Memory = 100MB }
        @{ Name = 'svchost'; Cpu = 9.0; Memory = 50MB }
        @{ Name = 'VALORANT'; Cpu = 30.0; Memory = 2GB }
        @{ Name = 'obs64'; Cpu = 1.0; Memory = 900MB })
    It 'suma por nombre y ordena de mayor a menor CPU' { $h = @(Get-ZenHogs @{ Procs = $procs } '' 3); Assert-Equal 'VALORANT,chrome,Discord' (($h | ForEach-Object { $_.Name }) -join ','); Assert-True ([double]$h[1].Cpu -eq 5) "chrome sumó $($h[1].Cpu)" }
    It 'deja fuera los procesos del sistema' { $h = @(Get-ZenHogs @{ Procs = $procs } '' 10); Assert-False (@($h | Where-Object { $_.Name -eq 'svchost' }).Count) }
    It 'la exclusión no distingue mayúsculas (el juego en partida)' { $h = @(Get-ZenHogs @{ Procs = $procs } '^valorant$' 1); Assert-Equal 'chrome' $h[0].Name }
    It 'ordena por memoria si se pide' { $h = @(Get-ZenHogs @{ Procs = $procs } '' 2 'Memory'); Assert-Equal 'VALORANT,obs64' (($h | ForEach-Object { $_.Name }) -join ',') }
}

function New-Seg($Cond, $Avg, $Low = 100, $Kept = 100) { @{ Cond = $Cond; Avg = $Avg; Low1 = $Low; Frames = 15000; Kept = $Kept; Min = $Avg; Max = $Avg } }

Describe '[AUTO] Laboratorio · veredicto A-B-A-B' {
    It 'sin diferencia cuando todo es igual' { $v = Get-ZenLabVerdict @((New-Seg A 300), (New-Seg B 302), (New-Seg A 299), (New-Seg B 301)); Assert-Equal 'nodiff' $v.Kind }
    It 'mejora cuando B gana en las dos rondas' { $v = Get-ZenLabVerdict @((New-Seg A 300), (New-Seg B 330), (New-Seg A 301), (New-Seg B 331)); Assert-Equal 'better' $v.Kind }
    It 'empeora cuando B pierde en las dos rondas' { $v = Get-ZenLabVerdict @((New-Seg A 300), (New-Seg B 270), (New-Seg A 301), (New-Seg B 268)); Assert-Equal 'worse' $v.Kind }
    It 'no declara mejora si solo gana una ronda' { $v = Get-ZenLabVerdict @((New-Seg A 300), (New-Seg B 340), (New-Seg A 301), (New-Seg B 295)); Assert-True ($v.Kind -ne 'better') "dio $($v.Kind)" }
    It 'no comparable si el juego varió más de un 10 % solo' { $v = Get-ZenLabVerdict @((New-Seg A 300), (New-Seg B 300), (New-Seg A 250), (New-Seg B 300)); Assert-Equal 'notcomparable' $v.Kind }
    It 'datos insuficientes con menos de 4 tramos' { $v = Get-ZenLabVerdict @((New-Seg A 300), (New-Seg B 300)); Assert-Equal 'insufficient' $v.Kind }
    It 'datos insuficientes si un tramo tiene pocos fotogramas' { $s = New-Seg A 300; $s.Frames = 100; $v = Get-ZenLabVerdict @($s, (New-Seg B 300), (New-Seg A 300), (New-Seg B 300)); Assert-Equal 'insufficient' $v.Kind }
    It 'tramo inestable → no comparable con el número de tramo' { $v = Get-ZenLabVerdict @((New-Seg A 300), (New-Seg B 300 100 50), (New-Seg A 300), (New-Seg B 300)); Assert-Equal 'notcomparable' $v.Kind; Assert-Equal 2 $v.Unstable }
}

Describe '[AUTO] Laboratorio · FPS por segundo' {
    It 'la mediana ignora 5 s de menú' { $x = @(1..55 | ForEach-Object { 300 }) + @(1..5 | ForEach-Object { 120 }); $s = Get-ZenLabSecondStats $x; Assert-Equal 300 $s.Median; Assert-True ($s.Steady -ge 85) }
    It 'detecta el tramo con bajón largo de tu prueba real (56 % estable)' {
        $x = [double[]]@(410, 416, 413, 417, 405, 399, 410, 405, 401, 420, 419, 417, 415, 395, 121, 138, 154, 178, 204, 161, 222, 293, 340, 313, 387, 379, 415, 400, 404, 390, 328, 266, 342, 369, 367, 367, 342, 358, 379, 331, 290, 306, 375, 304, 361, 340, 334, 347, 363, 352, 378, 355, 340, 320, 267, 287, 356, 396, 400, 419, 424)
        $s = Get-ZenLabSecondStats $x; Assert-True ($s.Steady -lt 85) "estable $($s.Steady) %"
    }
    It 'sin datos devuelve mediana vacía' { $s = Get-ZenLabSecondStats @(1, 2); Assert-True ($null -eq $s.Median) }
}

Describe '[AUTO] Laboratorio · consejo en palabras simples' {
    $base = @{ Date = '2026-11-24T22:00:00'; Game = 'VALORANT'; TweakName = 'X' }
    It 'B mejor y estaba puesto → no te conviene (sacarlo)' { $r = $base.Clone(); $r.Orig = 'on'; $r.Verdict = @{ Kind = 'better'; AAvg = 300; ALow = 100; BAvg = 330; BLow = 110; DAvg = 10; DLow = 10; Threshold = 3; Noise = 1 }; $a = Get-ZenLabAdvice $r; Assert-Equal 'bad' $a.Status; Assert-Equal 'remove' $a.Action }
    It 'B mejor y estaba sin poner → te sirve (ponerlo)' { $r = $base.Clone(); $r.Orig = 'off'; $r.Verdict = @{ Kind = 'better'; AAvg = 300; ALow = 100; BAvg = 330; BLow = 110; DAvg = 10; DLow = 10; Threshold = 3; Noise = 1 }; $a = Get-ZenLabAdvice $r; Assert-Equal 'good' $a.Status; Assert-Equal 'apply' $a.Action }
    It 'resultado mixto → repetir (caso real de Power Throttling)' { $r = $base.Clone(); $r.Orig = 'on'; $r.Verdict = @{ Kind = 'nodiff'; AAvg = 228; ALow = 93; BAvg = 217; BLow = 106; DAvg = -4.8; DLow = 14; Threshold = 19.6; Noise = 9.8 }; $a = Get-ZenLabAdvice $r; Assert-Equal 'repeat' $a.Status }
    It 'sin diferencia estable → no cambia nada' { $r = $base.Clone(); $r.Orig = 'on'; $r.Verdict = @{ Kind = 'nodiff'; AAvg = 383; ALow = 184; BAvg = 378; BLow = 186; DAvg = -1.2; DLow = 1; Threshold = 3.4; Noise = 1.7 }; $a = Get-ZenLabAdvice $r; Assert-Equal 'same' $a.Status }
    It 'insuficiente → repetir con motivo' { $r = $base.Clone(); $r.Orig = 'on'; $r.Verdict = @{ Kind = 'insufficient' }; $a = Get-ZenLabAdvice $r; Assert-Equal 'repeat' $a.Status; Assert-True ($a.Why -match 'menú') }
}

Describe '[AUTO] Memoria · cuándo liberar la caché' {
    $GB = 1GB
    It 'RAM de sobra → no liberar' { $v = Get-ZenMemoryVerdict @{ Ok = $true; Total = 16 * $GB; Available = 9 * $GB; Free = 2 * $GB; Standby = 7 * $GB; Committed = 8 * $GB; CommitLimit = 20 * $GB; HardFaults = 10; Top = @() }; Assert-Equal 'ok' $v.Kind; Assert-False $v.Purge }
    It 'libre agotada + caché grande + lecturas de disco → liberar' { $v = Get-ZenMemoryVerdict @{ Ok = $true; Total = 16 * $GB; Available = 6 * $GB; Free = 0.1 * $GB; Standby = 6 * $GB; Committed = 10 * $GB; CommitLimit = 20 * $GB; HardFaults = 500; Top = @() }; Assert-Equal 'standby' $v.Kind; Assert-True $v.Purge }
    It 'presión real → diagnosticar, nunca liberar' { $v = Get-ZenMemoryVerdict @{ Ok = $true; Total = 8 * $GB; Available = 0.5 * $GB; Free = 0.1 * $GB; Standby = 0.4 * $GB; Committed = 9.5 * $GB; CommitLimit = 10 * $GB; HardFaults = 900; Top = @() }; Assert-Equal 'pressure' $v.Kind; Assert-False $v.Purge }
    It 'sin contadores → desconocido' { $v = Get-ZenMemoryVerdict $null; Assert-Equal 'unknown' $v.Kind }
}

Describe '[AUTO] Red · nota de bufferbloat' {
    It '0 ms añadidos → A+' { Assert-Equal 'A+' (Get-ZenBufferbloatGrade 0) }
    It '45 ms → B' { Assert-Equal 'B' (Get-ZenBufferbloatGrade 45) }
    It '500 ms → F' { Assert-Equal 'F' (Get-ZenBufferbloatGrade 500) }
}

Describe '[AUTO] Utilidades del registro' {
    It 'compara números y textos igual' { Assert-True (Test-ZenValueEqual 1 '1') }
    It 'compara listas de bytes' { Assert-True (Test-ZenValueEqual @(1, 2, 3) @(1, 2, 3)); Assert-False (Test-ZenValueEqual @(1, 2) @(1, 2, 3)) }
    It 'nulo solo es igual a nulo' { Assert-True (Test-ZenValueEqual $null $null); Assert-False (Test-ZenValueEqual $null 0) }
    It 'recupera el tipo guardado (DWord y binario)' { Assert-True ((ConvertFrom-ZenStoredValue '5' 'DWord') -is [int]); Assert-True ((ConvertFrom-ZenStoredValue @(1, 2) 'Binary') -is [byte[]]) }
}

Describe '[AUTO] Diagnóstico · carga con contexto' {
    It 'pocos datos → información insuficiente' { $r = Get-ZenLoadInsight 90 50 5 $false; Assert-Equal 'nodata' $r.Sev }
    It 'CPU al máximo sin juego → aviso con el proceso culpable' { $r = Get-ZenLoadInsight 95 10 60 $false 'chrome' 40; Assert-Equal 'warn' $r.Sev; Assert-True ($r.Rec -match 'chrome') }
    It 'CPU al máximo en partida con GPU libre → posible límite del procesador (confianza media)' { $r = Get-ZenLoadInsight 96 60 60 $true; Assert-Equal 'warn' $r.Sev; Assert-Equal 'media' $r.Conf }
    It 'CPU y GPU al máximo en partida → normal, no es un problema' { $r = Get-ZenLoadInsight 92 98 60 $true; Assert-Equal 'ok' $r.Sev }
    It 'GPU al máximo y CPU con margen → límite de la gráfica (esperable)' { $r = Get-ZenLoadInsight 50 99 60 $true; Assert-Equal 'ok' $r.Sev; Assert-True ($r.Title -match 'gráfica') }
    It 'CPU alta sin dato de GPU en partida → no culpa al procesador' { $r = Get-ZenLoadInsight 95 $null 60 $true; Assert-Equal 'ok' $r.Sev }
}
Describe '[AUTO] Sesiones · comparar con la partida anterior' {
    It 'sin partida anterior no compara' { Assert-True ($null -eq (Compare-ZenSessions @{ Avg = 300; Low1 = 100 } $null)) }
    It 'parecida si cambia poco' { $c = Compare-ZenSessions @{ Avg = 305; Low1 = 102; Stutters = 10; Minutes = 10 } @{ Avg = 300; Low1 = 100; Stutters = 12; Minutes = 10 }; Assert-Equal 'what' $c.Sev; Assert-True ($c.Text -match 'tirones por minuto') }
    It 'peor si los 1 % bajos caen mucho' { $c = Compare-ZenSessions @{ Avg = 300; Low1 = 70 } @{ Avg = 300; Low1 = 100 }; Assert-Equal 'warn' $c.Sev }
    It 'mejor si suben los FPS' { $c = Compare-ZenSessions @{ Avg = 340; Low1 = 105 } @{ Avg = 300; Low1 = 100 }; Assert-Equal 'ok' $c.Sev }
    It 'siempre aclara que puede ser la escena, no Windows' { $c = Compare-ZenSessions @{ Avg = 340; Low1 = 105 } @{ Avg = 300; Low1 = 100 }; Assert-True ($c.Text -match 'Laboratorio') }
}
Describe '[AUTO] Temperaturas · servidor web de LibreHardwareMonitor' {
    $json = '{"id":0,"Text":"Sensor","Value":"","Children":[{"id":1,"Text":"DESKTOP","Value":"","Children":[
      {"id":2,"Text":"Intel Core i3-9100F","ImageURL":"images_icon/cpu.png","Value":"","Children":[
        {"id":3,"Text":"Temperatures","Value":"","Children":[
          {"id":4,"Text":"CPU Core #1","Value":"52,0 °C","SensorId":"/intelcpu/0/temperature/0","Children":[]},
          {"id":5,"Text":"CPU Core #2","Value":"55,0 °C","SensorId":"/intelcpu/0/temperature/1","Children":[]},
          {"id":6,"Text":"CPU Package","Value":"57,0 °C","SensorId":"/intelcpu/0/temperature/4","Children":[]}]}]},
      {"id":7,"Text":"NVIDIA GeForce RTX 2060","ImageURL":"images_icon/nvidia.png","Value":"","Children":[
        {"id":8,"Text":"Temperatures","Value":"","Children":[{"id":9,"Text":"GPU Core","Value":"88,0 °C","SensorId":"/gpu-nvidia/0/temperature/0","Children":[]}]}]}]}]}'
    It 'toma la temperatura del paquete del procesador (con coma decimal)' { $r = ConvertFrom-ZenLhmJson $json; Assert-Equal 57 $r.Cpu }
    It 'lee cada núcleo' { $r = ConvertFrom-ZenLhmJson $json; Assert-Equal @(52, 55) @($r.Cores) }
    It 'no confunde la gráfica (88 °C) con el procesador' { $r = ConvertFrom-ZenLhmJson $json; Assert-True ($r.Cpu -ne 88) }
    It 'sin sensores de procesador no inventa un valor' { $r = ConvertFrom-ZenLhmJson '{"Text":"Sensor","Value":"","Children":[]}'; Assert-True ($null -eq $r.Cpu) }
}