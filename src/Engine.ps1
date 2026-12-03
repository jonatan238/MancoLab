# =============================================================================
#  MancoLab 2.7 - Motor de diagnóstico y medición (sin interfaz; también corre en segundo plano)
#
#   · Diagnóstico de partida: relaciona métricas de la sesión y explica posibles causas,
#     con la evidencia y la confianza de cada conclusión (nunca como certeza).
#   · Laboratorio: veredicto de una prueba A-B-A-B sin inventar significancia estadística.
#   · Drivers instalados y estado de seguridad/actualización de Windows (solo lectura).
#   · Firma de actualizaciones (RSA): verificación con la clave pública incluida en la app.
# =============================================================================

# ============================================================================= diagnóstico de partida
# $S = resumen guardado de una sesión (ver Stop-ZenSession + Get-ZenSessionExtrasSummary)
function Get-ZenSessionDiagnosis($S) {
    $out = @()
    if (-not $S) { return $out }
    $min = [math]::Max(0.5, [double]$S.Minutes)
    $share = $S.BottleShare; if (-not ($share -is [hashtable])) { $share = @{} }
    $cpuPct = [double]$share.cpu; $gpuPct = [double]$share.gpu; $capPct = [double]$share.cap
    # 1) CPU al límite con la gráfica esperando
    if ($cpuPct -ge 40) {
        $out += @{ Sev = 'warn'; Title = 'El procesador limita a este juego'; Conf = $(if ($cpuPct -ge 60) { 'alta' } else { 'media' })
            Meaning = 'La gráfica podría dar más FPS pero espera a la CPU.'
            Evidence = "En el $([int]$cpuPct) % de la partida la CPU (o un núcleo) estaba al límite con la GPU por debajo del 80 % (uso medio: CPU $([int]$S.Cpu) %, GPU $(if ($null -ne $S.Gpu) { "$([int]$S.Gpu) %" } else { 'sin dato' }))."
            Rec = 'Baja los ajustes que cargan la CPU (distancia de visión, física, multitudes, NPC), cierra programas de fondo o limita los FPS a un valor estable. Mira «Estimador de FPS → Qué mejorar primero».' }
    }
    # 2) GPU al máximo: normal, no es un problema
    if ($gpuPct -ge 60 -and -not ([double]$S.TempMax -ge 85) -and -not $S.Throttle) {
        $out += @{ Sev = 'ok'; Title = 'La gráfica trabajó al máximo (es lo normal)'; Conf = 'alta'
            Meaning = 'Estás aprovechando toda la gráfica: no hay nada que optimizar en Windows para eso.'
            Evidence = "La GPU estuvo al 92 % o más el $([int]$gpuPct) % del tiempo, con temperatura máxima de $([int]$S.TempMax) °C."
            Rec = 'Si quieres más FPS, baja resolución, sombras o activa DLSS / FSR dentro del juego.' }
    }
    if ($capPct -ge 60) {
        $out += @{ Sev = 'info'; Title = 'Los FPS estaban limitados (V-Sync o límite de FPS)'; Conf = 'media'
            Meaning = 'El juego no fue más rápido porque algo lo frenó a propósito.'
            Evidence = "En el $([int]$capPct) % de la partida los FPS coincidían con la frecuencia del monitor o ni CPU ni GPU estaban al límite."
            Rec = 'Si es intencional (límite de FPS), está bien. Si no, desactiva V-Sync en el juego.' }
    }
    # 3) presión de memoria
    if ([int]$S.MemPressure -gt 0) {
        $out += @{ Sev = 'warn'; Title = 'Faltó memoria RAM durante la partida'; Conf = 'alta'
            Meaning = 'Windows tuvo que usar el disco como memoria: provoca tirones y cargas lentas.'
            Evidence = "Se detectó presión de memoria $($S.MemPressure) vez/veces (poca memoria disponible y muchas lecturas del disco)."
            Rec = 'Cierra el navegador y otros programas antes de jugar o amplía la RAM.' }
    }
    # 4) temperatura / throttling
    if ($S.Throttle -or [double]$S.TempMax -ge 85 -or [double]$S.CpuTempMax -ge 92) {
        $parts = @(); if ([double]$S.TempMax -ge 85) { $parts += "GPU a $([int]$S.TempMax) °C" }; if ([double]$S.CpuTempMax -ge 92) { $parts += "CPU a $([int]$S.CpuTempMax) °C" }; if ($S.Throttle) { $parts += "la gráfica bajó su velocidad $($S.Throttle)" }
        $out += @{ Sev = 'warn'; Title = 'Posible limitación por temperatura o consumo'; Conf = $(if ($S.Throttle) { 'alta' } else { 'media' })
            Meaning = 'Con calor (o al límite de consumo) los componentes bajan su frecuencia y pierdes FPS.'
            Evidence = ($parts -join ' · ') + '.'
            Rec = 'Limpia el polvo, revisa los ventiladores y la ventilación de la caja. En portátiles, usa una base refrigerante y juega enchufado.' }
    }
    # 5) frametime irregular / tirones
    $st = [double]$S.Stutters; $per10 = $st / $min * 10
    $ratio = $(if ([double]$S.Avg -gt 0 -and [double]$S.Low1 -gt 0) { [double]$S.Low1 / [double]$S.Avg } else { 1 })
    if ($per10 -ge 5 -or $ratio -lt 0.5) {
        $k = $S.StutterKinds; if (-not ($k -is [hashtable])) { $k = @{} }
        $tot = [math]::Max([double]1, [double]$k.disk + [double]$k.cpu + [double]$k.game)
        $cause = $(if ([double]$k.disk / $tot -ge 0.4) { 'Muchos tirones coincidieron con actividad de disco de otros programas: posible cuello de botella de almacenamiento (juego en disco mecánico, descargas o antivirus analizando).' }
            elseif ([double]$k.cpu / $tot -ge 0.4) { 'Muchos tirones coincidieron con otro programa usando la CPU: revisa la lista de culpables en el detalle.' }
            else { 'La mayoría no coincidió con otros programas: probablemente es el propio juego (compilación de shaders, carga del mapa o su recolector de memoria).' })
        $out += @{ Sev = 'warn'; Title = 'Frametime irregular (tirones)'; Conf = $(if ($st -ge 10) { 'media' } else { 'baja' })
            Meaning = 'Aunque la media de FPS sea buena, los fotogramas lentos se notan como saltos.'
            Evidence = "$([int]$st) tirones ($([math]::Round($per10, 1)) cada 10 min) · 1 % bajos = $([int]($ratio * 100)) % de la media. Culpables más frecuentes: $($S.StutterTop)."
            Rec = $cause }
    }
    if (-not @($out | Where-Object { $_.Sev -in 'warn', 'error' })) {
        $out = @(@{ Sev = 'ok'; Title = 'No se detectaron problemas relevantes'; Conf = 'media'; Meaning = 'Con los datos de esta partida no hay señales de cuello de botella anómalo, falta de memoria, calor ni tirones frecuentes.'
                Evidence = "Media $([int]$S.Avg) FPS · 1 % bajos $([int]$S.Low1) · $([int]$st) tirones en $([int]$min) min."; Rec = 'No hace falta cambiar nada.' }) + @($out | Where-Object { $_.Sev -ne 'ok' -or $_.Title -notlike 'No se detectaron*' })
    }
    return $out
}

# ============================================================================= Laboratorio: veredicto A-B-A-B
# $Segs = 4 tramos @{ Cond='A'|'B'; Avg; Low1; Low01; Frames; FtSd; Stutters; Seconds; GpuTemp }
function Get-ZenLabVerdict($Segs) {
    $A = @($Segs | Where-Object { $_.Cond -eq 'A' }); $B = @($Segs | Where-Object { $_.Cond -eq 'B' })
    $v = @{ Kind = 'insufficient'; Title = 'Datos insuficientes'; Notes = @() }
    if ($A.Count -lt 2 -or $B.Count -lt 2) { $v.Text = 'La prueba no completó los 4 tramos.'; return $v }
    $few = @($Segs | Where-Object { [double]$_.Frames -lt 300 })
    if ($few.Count) { $v.Text = 'Algún tramo tuvo muy pocos fotogramas (¿el juego estaba minimizado, en un menú o en pausa?).'; return $v }
    # tramo en el que la mayoría de segundos no se parecían entre sí: la imagen cambió de verdad
    for ($i = 0; $i -lt @($Segs).Count; $i++) {
        $sg = @($Segs)[$i]
        if ($null -ne $sg.Kept -and [double]$sg.Kept -lt 70) {
            $v.Kind = 'notcomparable'; $v.Title = 'Tramos no comparables'
            $v.Text = "En el tramo $($i + 1) los FPS saltaron mucho de un segundo a otro (entre $($sg.Min) y $($sg.Max)): la imagen cambió durante buena parte del tramo. ¿Te moviste de sitio, abriste un menú o el juego te sacó?"
            $v.Unstable = $i + 1
        }
    }
    $mean = { param($xs, $p) (@($xs | ForEach-Object { [double]$_.$p }) | Measure-Object -Average).Average }
    $aAvg = & $mean $A 'Avg'; $bAvg = & $mean $B 'Avg'; $aLow = & $mean $A 'Low1'; $bLow = & $mean $B 'Low1'
    $noise = [math]::Max([math]::Abs($A[0].Avg - $A[1].Avg) / $aAvg, [math]::Abs($B[0].Avg - $B[1].Avg) / $bAvg)
    $dAvg = ($bAvg - $aAvg) / $aAvg * 100; $dLow = $(if ($aLow -gt 0) { ($bLow - $aLow) / $aLow * 100 } else { 0 })
    $upAvg = ($B[0].Avg -gt $A[0].Avg -and $B[1].Avg -gt $A[1].Avg); $dnAvg = ($B[0].Avg -lt $A[0].Avg -and $B[1].Avg -lt $A[1].Avg)
    $upLow = ($B[0].Low1 -gt $A[0].Low1 -and $B[1].Low1 -gt $A[1].Low1); $dnLow = ($B[0].Low1 -lt $A[0].Low1 -and $B[1].Low1 -lt $A[1].Low1)
    $thr = [math]::Max([double]3, 2 * $noise * 100)
    $v.DAvg = [math]::Round($dAvg, 1); $v.DLow = [math]::Round($dLow, 1); $v.Noise = [math]::Round($noise * 100, 1); $v.Threshold = [math]::Round($thr, 1)
    $v.AAvg = [math]::Round($aAvg); $v.BAvg = [math]::Round($bAvg); $v.ALow = [math]::Round($aLow); $v.BLow = [math]::Round($bLow)
    $temps = @($Segs | Where-Object { $null -ne $_.GpuTemp } | ForEach-Object { [double]$_.GpuTemp })
    if ($temps.Count -ge 2 -and (($temps | Measure-Object -Maximum).Maximum - ($temps | Measure-Object -Minimum).Minimum) -gt 8) { $v.Notes += 'La temperatura de la gráfica cambió más de 8 °C entre tramos: puede influir en el resultado.' }
    $v.Notes += 'Son 2 repeticiones por configuración: indica una tendencia, no es una prueba estadística formal.'
    if ($v.Unstable) { }
    elseif ($noise -gt 0.10) {
        $v.Kind = 'notcomparable'; $v.Title = 'Tramos no comparables'
        $v.Text = "Los tramos con la misma configuración variaron un $($v.Noise) % entre sí: la imagen no fue la misma en todos los tramos. ¿Cambiaste de sitio, abriste un menú o el juego te avisó por inactividad? Repítela mirando siempre el mismo punto y moviéndote solo un poco (agacharte o un paso) cada 20-30 s."
    } elseif (($dAvg -ge $thr -and $upAvg) -or ($dLow -ge $thr + 2 -and $upLow)) {
        $v.Kind = 'better'; $v.Title = 'Mejora observada'
        $v.Text = "Con el cambio: $(Format-ZenSigned $dAvg) en FPS medio y $(Format-ZenSigned $dLow) en 1 % bajos, en las dos repeticiones (variación entre tramos iguales: $($v.Noise) %)."
    } elseif (($dAvg -le -$thr -and $dnAvg) -or ($dLow -le - ($thr + 2) -and $dnLow)) {
        $v.Kind = 'worse'; $v.Title = 'Empeoramiento observado'
        $v.Text = "Con el cambio: $(Format-ZenSigned $dAvg) en FPS medio y $(Format-ZenSigned $dLow) en 1 % bajos, en las dos repeticiones. Mejor no usarlo en este juego."
    } else {
        $v.Kind = 'nodiff'; $v.Title = 'Sin diferencia clara'
        $v.Text = "La diferencia ($(Format-ZenSigned $dAvg) de media, $(Format-ZenSigned $dLow) en 1 % bajos) está dentro de lo que varía el juego por sí solo (umbral $($v.Threshold) %). Este cambio no aporta en este juego."
    }
    return $v
}
# Resume los FPS segundo a segundo de un tramo: mediana, cuántos segundos son «normales» (±35 % de la mediana) y rango típico
function Get-ZenLabSecondStats([double[]]$Fps) {
    $r = @{ Median = $null; Kept = $null; Steady = $null; Min = $null; Max = $null; Trace = @() }
    $xs = @($Fps | Where-Object { $_ -gt 0 }); if ($xs.Count -lt 5) { return $r }
    $s = @($xs | Sort-Object); $med = $s[[int][math]::Floor($s.Count / 2)]
    $ok = @($xs | Where-Object { $_ -ge $med * 0.65 -and $_ -le $med * 1.35 })
    $r.Median = [math]::Round($med, 1)
    $r.Kept = [math]::Round($ok.Count / $xs.Count * 100)
    # % de segundos cerca de la mediana (±12 %): por debajo de 85 el tramo tuvo un bajón largo y conviene repetirlo
    $r.Steady = [math]::Round(@($xs | Where-Object { $_ -ge $med * 0.88 -and $_ -le $med * 1.12 }).Count / $xs.Count * 100)
    $r.Min = [math]::Round($s[[int][math]::Floor($s.Count * 0.1)]); $r.Max = [math]::Round($s[[int][math]::Min($s.Count - 1, [math]::Floor($s.Count * 0.9))])
    $r.Trace = @($xs | ForEach-Object { [int][math]::Round($_) })
    return $r
}
# Interpreta el uso de CPU y GPU del último minuto con contexto (no basta con «CPU 100 %»).
# Devuelve: Sev (ok | warn | nodata), Title, Meaning (qué se detectó), Evidence, Conf, Consequence, Rec.
function Get-ZenLoadInsight([double]$CpuAvg, $GpuAvg, [int]$Samples, [bool]$InGame, [string]$TopName = '', [double]$TopCpu = 0) {
    if ($Samples -lt 20) { return @{ Sev = 'nodata'; Title = 'Todavía no hay datos suficientes'; Meaning = 'MancoLab necesita observar el equipo al menos 20 segundos.'; Evidence = "$Samples muestras."; Conf = 'baja'; Consequence = ''; Rec = 'Vuelve en unos segundos.' } }
    $ev = "Procesador $([int]$CpuAvg) % de media en el último minuto$(if ($null -ne $GpuAvg) { " · gráfica $([int]$GpuAvg) %" })$(if ($TopName) { " · lo que más consume: $TopName ($([int]$TopCpu) %)" })."
    if ($CpuAvg -ge 85 -and -not $InGame) {
        return @{ Sev = 'warn'; Title = 'El procesador está trabajando al máximo sin ningún juego abierto'; Evidence = $ev; Conf = 'alta'
            Meaning = $(if ($TopName) { "Algo en segundo plano lo está ocupando, sobre todo $TopName." } else { 'Algo en segundo plano lo está ocupando.' })
            Consequence = 'Si abres un juego ahora, tendrá menos procesador disponible y pueden aparecer tirones.'
            Rec = $(if ($TopName) { "Revisa $TopName en Procesos: si no lo necesitas ahora, ciérralo." } else { 'Mira Procesos para ver qué está consumiendo.' }) }
    }
    if ($CpuAvg -ge 85 -and $InGame -and $null -ne $GpuAvg -and $GpuAvg -lt 85) {
        return @{ Sev = 'warn'; Title = 'Posible límite del procesador en este juego'; Evidence = $ev; Conf = 'media'
            Meaning = 'El procesador va al máximo mientras la gráfica tiene margen: es probable que el procesador esté poniendo el límite a tus FPS.'
            Consequence = 'Mejorar la gráfica o subir la resolución no daría más FPS; bajar ajustes que usan procesador (distancia de visión, física, multitudes) sí podría.'
            Rec = 'El diagnóstico de la partida lo confirma con más datos (cuánto tiempo limitó cada pieza). Cierra programas de fondo para darle margen.' }
    }
    if ($CpuAvg -ge 85 -and $InGame) {
        return @{ Sev = 'ok'; Title = 'Procesador y gráfica trabajando a fondo'; Evidence = $ev; Conf = 'media'; Meaning = 'Es lo normal en un juego exigente sin límite de FPS: ambas piezas se aprovechan.'; Consequence = ''; Rec = 'No hace falta hacer nada.' }
    }
    if ($InGame -and $null -ne $GpuAvg -and $GpuAvg -ge 95) {
        return @{ Sev = 'ok'; Title = 'La gráfica pone el límite (lo esperable)'; Evidence = $ev; Conf = 'media'; Meaning = 'La gráfica se aprovecha entera y el procesador tiene margen.'; Consequence = 'Para más FPS habría que bajar ajustes gráficos (resolución, sombras, efectos).'; Rec = 'No hace falta hacer nada salvo que quieras más FPS.' }
    }
    return @{ Sev = 'ok'; Title = 'El procesador tiene margen'; Evidence = $ev; Conf = 'alta'; Meaning = 'No hay nada ocupando el procesador de forma anormal.'; Consequence = ''; Rec = 'No hace falta hacer nada.' }
}

# Compara una partida con la anterior del mismo juego. No afirma causas: la escena, el mapa o los ajustes
# del juego pueden explicar la diferencia por sí solos.
function Compare-ZenSessions($Cur, $Prev) {
    if (-not $Cur -or -not $Prev -or -not [double]$Prev.Avg) { return $null }
    $pct = { param($a, $b) if ([double]$b -gt 0) { ([double]$a - [double]$b) / [double]$b * 100 } else { 0 } }
    $dA = & $pct $Cur.Avg $Prev.Avg; $dL = & $pct $Cur.Low1 $Prev.Low1
    $parts = @("FPS medio $(Format-ZenSigned $dA) ($([int]$Prev.Avg) → $([int]$Cur.Avg))", "1 % bajos $(Format-ZenSigned $dL) ($([int]$Prev.Low1) → $([int]$Cur.Low1))")
    if ($null -ne $Cur.Stutters -and $null -ne $Prev.Stutters -and [double]$Prev.Minutes -gt 0 -and [double]$Cur.Minutes -gt 0) {
        $rp = [double]$Prev.Stutters / [double]$Prev.Minutes; $rc = [double]$Cur.Stutters / [double]$Cur.Minutes
        $parts += "tirones por minuto $([math]::Round($rp, 1)) → $([math]::Round($rc, 1))"
    }
    $sev = $(if ($dA -le -10 -or $dL -le -15) { 'warn' } elseif ($dA -ge 10 -or $dL -ge 15) { 'ok' } else { 'what' })
    $head = $(if ($sev -eq 'warn') { 'Fue peor que la partida anterior' } elseif ($sev -eq 'ok') { 'Fue mejor que la partida anterior' } else { 'Parecida a la partida anterior' })
    return @{ Sev = $sev; Head = $head; Text = "$($parts -join ' · '). Puede deberse al mapa, la escena o los ajustes del juego: para saber si un cambio de Windows influye, usa el Laboratorio." }
}

function Format-ZenSigned([double]$P) { $(if ($P -ge 0) { '+' } else { '−' }) + ('{0:N1} %' -f [math]::Abs($P)) }

# ============================================================================= drivers y estado de Windows
function Get-ZenDriverList {
    $out = @()
    try {
        $drv = @(Get-CimInstance Win32_PnPSignedDriver -ErrorAction Stop | Where-Object { $_.DeviceName -and $_.DriverVersion })
        $pick = @(
            @{ Class = 'DISPLAY'; Label = 'Gráfica' }, @{ Class = 'NET'; Label = 'Red' }, @{ Class = 'MEDIA'; Label = 'Audio' }
        )
        foreach ($p in $pick) {
            foreach ($d in @($drv | Where-Object { [string]$_.DeviceClass -eq $p.Class -and [string]$_.DeviceName -notmatch 'Virtual|WAN Miniport|Microsoft|Bluetooth Device|Kernel Debug|Hyper-V' })) {
                $date = $null; try { $date = [datetime]$d.DriverDate } catch { }
                $out += @{ Kind = $p.Label; Name = [string]$d.DeviceName; Version = [string]$d.DriverVersion; Maker = [string]$d.DriverProviderName; Date = $(if ($date) { $date.ToString('dd/MM/yyyy') } else { '' }); AgeDays = $(if ($date) { [int]((Get-Date) - $date).TotalDays } else { $null }) }
            }
        }
        $chip = @($drv | Where-Object { [string]$_.DeviceClass -eq 'SYSTEM' -and [string]$_.DeviceName -match 'Chipset|SMBus|Management Engine|PCI Express Root|AMD GPIO|PSP|Serial IO' } | Sort-Object DriverDate -Descending | Select-Object -First 1)
        foreach ($d in $chip) { $date = $null; try { $date = [datetime]$d.DriverDate } catch { }; $out += @{ Kind = 'Chipset'; Name = [string]$d.DeviceName; Version = [string]$d.DriverVersion; Maker = [string]$d.DriverProviderName; Date = $(if ($date) { $date.ToString('dd/MM/yyyy') } else { '' }); AgeDays = $(if ($date) { [int]((Get-Date) - $date).TotalDays } else { $null }) } }
        $bad = @(Get-CimInstance Win32_PnPEntity -ErrorAction Stop | Where-Object { $_.ConfigManagerErrorCode -and [int]$_.ConfigManagerErrorCode -ne 0 -and [int]$_.ConfigManagerErrorCode -ne 22 })
        $why = @{ 1 = 'mal configurado'; 3 = 'el driver puede estar dañado'; 10 = 'no puede iniciarse'; 28 = 'no tiene driver instalado'; 31 = 'el driver no carga'; 43 = 'Windows lo detuvo porque informó un error'; 45 = 'no está conectado' }
        foreach ($b in $bad | Select-Object -First 6) { $c = [int]$b.ConfigManagerErrorCode; $out += @{ Kind = 'Con error'; Name = [string]$b.Name; Version = "$(if ($why[$c]) { $why[$c] } else { 'error' }) (código $c)"; Code = $c; Maker = ''; Date = ''; AgeDays = $null; Error = $true } }
    } catch { }
    return $out
}

function Get-ZenWindowsStatus {
    $r = @{ }
    try { $os = Get-CimInstance Win32_OperatingSystem -ErrorAction Stop; $r.Os = "$($os.Caption) · compilación $($os.BuildNumber)"; $r.Build = [int]$os.BuildNumber; $r.Win11 = ([int]$os.BuildNumber -ge 22000) } catch { }
    try {
        $mp = Get-MpComputerStatus -ErrorAction Stop
        $r.Defender = @{ Rtp = [bool]$mp.RealTimeProtectionEnabled; Av = [bool]$mp.AntivirusEnabled; SigAge = [int]$mp.AntivirusSignatureAge; Tamper = [bool]$mp.IsTamperProtected }
    } catch { $r.Defender = $null }
    try { $r.Firewall = @(Get-NetFirewallProfile -ErrorAction Stop | ForEach-Object { @{ Name = [string]$_.Name; On = [bool]$_.Enabled } }) } catch { $r.Firewall = @() }
    try { $hf = Get-HotFix -ErrorAction Stop | Where-Object { $_.InstalledOn } | Sort-Object InstalledOn -Descending | Select-Object -First 1; if ($hf) { $r.LastUpdate = ([datetime]$hf.InstalledOn).ToString('dd/MM/yyyy'); $r.UpdateAge = [int]((Get-Date) - [datetime]$hf.InstalledOn).TotalDays } } catch { }
    $r.RebootPending = (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired') -or (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending')
    return $r
}

# ============================================================================= firma de actualizaciones
# La clave PÚBLICA va en src\update-pubkey.xml. La privada nunca está en el proyecto: la crea
# build\New-SigningKey.ps1 donde elijas (por ejemplo, un pendrive).
function Get-ZenUpdatePublicKey {
    $p = Join-Path $ZenRoot 'src\update-pubkey.xml'
    if (Test-Path -LiteralPath $p) { return [IO.File]::ReadAllText($p) }
    return $null
}

function Test-ZenFileSignature([string]$File, [byte[]]$Signature, [string]$PublicXml) {
    try {
        $rsa = New-Object System.Security.Cryptography.RSACryptoServiceProvider
        $rsa.FromXmlString($PublicXml)
        $sha = [System.Security.Cryptography.SHA256]::Create()
        $hash = $sha.ComputeHash([IO.File]::ReadAllBytes($File))
        $ok = $rsa.VerifyHash($hash, [System.Security.Cryptography.CryptoConfig]::MapNameToOID('SHA256'), $Signature)
        $rsa.Dispose()
        return [bool]$ok
    } catch { return $false }
}

function New-ZenFileSignature([string]$File, [string]$PrivateXml) {
    $rsa = New-Object System.Security.Cryptography.RSACryptoServiceProvider
    $rsa.FromXmlString($PrivateXml)
    $sha = [System.Security.Cryptography.SHA256]::Create()
    $hash = $sha.ComputeHash([IO.File]::ReadAllBytes($File))
    $sig = $rsa.SignHash($hash, [System.Security.Cryptography.CryptoConfig]::MapNameToOID('SHA256'))
    $rsa.Dispose()
    return $sig
}
