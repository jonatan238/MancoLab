# =============================================================================
#  MancoLab - Catálogo de optimizaciones + motor de aplicar / revertir con backup
#
#  Cada ajuste puede tener:
#    Reg      = @( @{ P = ruta; N = nombre; V = valor; T = tipo; D = valor por defecto de Windows ($null = no existe) } )
#    RegFn    = scriptblock que devuelve entradas de registro dinámicas
#    Services = @( @{ N = servicio; D = modo por defecto } )   -> se deshabilitan
#    Apply / Revert / Test / Available = scriptblocks personalizados
#  Antes de modificar nada se guarda el estado original en backup.json.
# =============================================================================

$MMKey = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile'

# ----------------------------------------------------------------------------- helpers usados por los ajustes
function Get-ZenActiveTcpInterfaces {
    $base = 'HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip\Parameters\Interfaces'
    $res = @()
    foreach ($k in Get-ZenRegSubKeys $base) {
        $p = "$base\$k"
        $dhcp = [string](Read-ZenReg $p 'DhcpIPAddress').Value
        $ips = @(@((Read-ZenReg $p 'IPAddress').Value) | Where-Object { $_ -and $_ -ne '0.0.0.0' })
        if (($dhcp -and $dhcp -ne '0.0.0.0') -or $ips.Count -gt 0) { $res += $p }
    }
    return $res
}

function Get-ZenNicAdvanced([string[]]$Keywords) {
    $out = @()
    $adapters = @(Get-ZenNetAdapters -UpOnly)
    if ($adapters.Count -eq 0) { return @() }
    foreach ($a in $adapters) {
        foreach ($kw in $Keywords) {
            $p = Get-NetAdapterAdvancedProperty -Name $a.Name -RegistryKeyword $kw -ErrorAction SilentlyContinue
            if ($p) { $out += @{ Adapter = $a.Name; Keyword = $kw; Value = [string](@($p.RegistryValue)[0]) } }
        }
    }
    return $out
}

function Set-ZenNicAdvanced([string[]]$Keywords, [hashtable]$Data) {
    if (-not $Data.ContainsKey('nic')) { $Data.nic = @{} }
    foreach ($p in Get-ZenNicAdvanced $Keywords) {
        $key = "$($p.Adapter)|$($p.Keyword)"
        if (-not $Data.nic.ContainsKey($key)) { $Data.nic[$key] = $p.Value }
        if ($p.Value -ne '0') {
            Set-NetAdapterAdvancedProperty -Name $p.Adapter -RegistryKeyword $p.Keyword -RegistryValue '0' -ErrorAction SilentlyContinue
        }
    }
}

function Restore-ZenNicAdvanced([hashtable]$Data, [string]$DefaultValue = '1') {
    if ($Data -and $Data.nic) {
        foreach ($key in @($Data.nic.Keys)) {
            $parts = $key -split '\|', 2
            Set-NetAdapterAdvancedProperty -Name $parts[0] -RegistryKeyword $parts[1] -RegistryValue ([string]$Data.nic[$key]) -ErrorAction SilentlyContinue
        }
    }
}

function Sync-ZenMouseFromRegistry {
    $k = 'HKCU:\Control Panel\Mouse'
    $sp = [int](Read-ZenReg $k 'MouseSpeed').Value
    $t1 = [int](Read-ZenReg $k 'MouseThreshold1').Value
    $t2 = [int](Read-ZenReg $k 'MouseThreshold2').Value
    [void][MancoLab.Native]::SetMouseParams($t1, $t2, $sp)
}

function Sync-ZenKeyboardFromRegistry {
    $k = 'HKCU:\Control Panel\Keyboard'
    $d = (Read-ZenReg $k 'KeyboardDelay').Value; if ($null -eq $d) { $d = 1 }
    $s = (Read-ZenReg $k 'KeyboardSpeed').Value; if ($null -eq $s) { $s = 31 }
    [void][MancoLab.Native]::SetKeyboardDelay([int]$d)
    [void][MancoLab.Native]::SetKeyboardSpeed([int]$s)
}

function Test-ZenBcdFlag([string]$Name) {
    $out = (& bcdedit.exe /enum '{current}' 2>$null | Out-String)
    return ($out -match "(?im)^\s*$Name\s+(Yes|S[ií]|1|true)\s*$")
}

# ----------------------------------------------------------------------------- catálogo
$script:ZenTweaks = @(

    # ================================================================= RENDIMIENTO FPS
    @{ Id = 'UltimatePower'; Cat = 'fps'; Order = 0; Icon = 'E945'; Rec = $true
        Name = 'Plan de energía Máximo Rendimiento'
        Desc = 'Crea y activa el plan oculto "Ultimate Performance": la CPU no reduce su frecuencia ni entra en estados de reposo profundo. Mejora los FPS mínimos y elimina tirones. En portátiles consume más batería.'
        Impact = 'Alto'; Risk = 'Seguro'; Reboot = $false
        Test = { Test-ZenHighPerfActive }
        Apply = { param($d) if (-not $d.prev) { $d.prev = Get-ZenActiveScheme }; $g = Get-ZenUltimateScheme -Create; Set-ZenActiveScheme $g }
        Revert = { param($d) $p = $script:ZenGuidBalanced; if ($d -and $d.prev) { $p = $d.prev }; Set-ZenActiveScheme $p }
    }
    @{ Id = 'GameMode'; Cat = 'fps'; Icon = 'E7FC'; Rec = $true
        Name = 'Modo Juego de Windows'
        Desc = 'Prioriza CPU y GPU para el juego en primer plano y evita que Windows Update instale drivers o muestre avisos mientras juegas.'
        Impact = 'Alto'; Risk = 'Seguro'; Reboot = $false
        Reg = @(
            @{ P = 'HKCU:\Software\Microsoft\GameBar'; N = 'AutoGameModeEnabled'; V = 1; T = 'DWord'; D = $null }
            @{ P = 'HKCU:\Software\Microsoft\GameBar'; N = 'AllowAutoGameMode'; V = 1; T = 'DWord'; D = $null }
        )
        # Windows 10 (1903+) y 11 lo traen activado aunque las claves no existan: solo está apagado si vale 0
        Test = {
            foreach ($n in 'AutoGameModeEnabled', 'AllowAutoGameMode') { $r = Read-ZenReg 'HKCU:\Software\Microsoft\GameBar' $n; if ($r.Exists -and [int]$r.Value -eq 0) { return $false } }
            return $true
        }
    }
    @{ Id = 'HAGS'; Cat = 'fps'; Icon = 'E1E4'; Rec = $true
        Name = 'Programación de GPU acelerada por hardware'
        Desc = 'La GPU administra su propia memoria de vídeo: menos carga para la CPU y menor latencia de renderizado. Necesario para DLSS Frame Generation. Requiere GPU GTX 10xx / RX 5000 o superior.'
        Impact = 'Medio'; Risk = 'Seguro'; Reboot = $true
        Reg = @( @{ P = 'HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers'; N = 'HwSchMode'; V = 2; T = 'DWord'; D = 1 } )
    }
    @{ Id = 'WindowedOpt'; Cat = 'fps'; Icon = 'E7F4'
        Name = 'Optimizaciones para juegos en ventana'
        Desc = 'Función oficial de Windows 11: los juegos DirectX 10 y 11 en ventana o «ventana sin bordes» usan el modo de presentación moderno. Menos latencia y funcionan Auto HDR y la frecuencia variable (G-Sync / FreeSync).'
        Impact = 'Medio'; Risk = 'Seguro'; Reboot = $false
        Available = { [Environment]::OSVersion.Version.Build -ge 22000 }
        Test = { $r = Read-ZenReg 'HKCU:\Software\Microsoft\DirectX\UserGpuPreferences' 'DirectXUserGlobalSettings'; $r.Exists -and ([string]$r.Value -match '(^|;)SwapEffectUpgrade=1(;|$)') }
        Apply = {
            param($d)
            $k = 'HKCU:\Software\Microsoft\DirectX\UserGpuPreferences'
            $r = Read-ZenReg $k 'DirectXUserGlobalSettings'
            if (-not $d.ContainsKey('existed')) { $d.existed = [bool]$r.Exists; $d.prev = [string]$r.Value }
            # se conservan los otros valores que ya hubiera (por ejemplo VRROptimizeEnable o AutoHDREnable)
            $parts = @(([string]$r.Value -split ';') | Where-Object { $_ -and $_ -notmatch '^SwapEffectUpgrade=' })
            Write-ZenReg $k 'DirectXUserGlobalSettings' ((@($parts) + 'SwapEffectUpgrade=1' | ForEach-Object { "$_;" }) -join '') 'String'
        }
        Revert = {
            param($d)
            $k = 'HKCU:\Software\Microsoft\DirectX\UserGpuPreferences'
            if ($d -and $d.ContainsKey('existed')) {
                if ($d.existed) { Write-ZenReg $k 'DirectXUserGlobalSettings' ([string]$d.prev) 'String' } else { Remove-ZenReg $k 'DirectXUserGlobalSettings' }
            } else {
                $r = Read-ZenReg $k 'DirectXUserGlobalSettings'
                $parts = @(([string]$r.Value -split ';') | Where-Object { $_ -and $_ -notmatch '^SwapEffectUpgrade=' })
                if ($parts.Count) { Write-ZenReg $k 'DirectXUserGlobalSettings' (($parts | ForEach-Object { "$_;" }) -join '') 'String' } else { Remove-ZenReg $k 'DirectXUserGlobalSettings' }
            }
        }
    }
    @{ Id = 'GameDVR'; Cat = 'fps'; Icon = 'E714'; Rec = $true
        Name = 'Desactivar grabación en segundo plano (Game DVR)'
        Desc = 'La Xbox Game Bar graba continuamente en segundo plano consumiendo GPU y disco. Desactivarla mejora FPS y frametimes. Puedes seguir grabando con OBS, ShadowPlay o ReLive.'
        Impact = 'Alto'; Risk = 'Seguro'; Reboot = $false
        Reg = @(
            @{ P = 'HKCU:\System\GameConfigStore'; N = 'GameDVR_Enabled'; V = 0; T = 'DWord'; D = 1 }
            @{ P = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\GameDVR'; N = 'AppCaptureEnabled'; V = 0; T = 'DWord'; D = $null }
            @{ P = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\GameDVR'; N = 'AllowGameDVR'; V = 0; T = 'DWord'; D = $null }
        )
    }
    @{ Id = 'GamesPriority'; Cat = 'fps'; Icon = 'E9F5'; Rec = $true
        Name = 'Prioridad MMCSS máxima para juegos'
        Desc = 'Configura el programador multimedia de Windows (MMCSS) para dar prioridad alta de CPU, GPU y disco a los procesos de juego.'
        Impact = 'Medio'; Risk = 'Seguro'; Reboot = $false
        Reg = @(
            @{ P = "$MMKey\Tasks\Games"; N = 'Priority'; V = 6; T = 'DWord'; D = 2 }
            @{ P = "$MMKey\Tasks\Games"; N = 'Scheduling Category'; V = 'High'; T = 'String'; D = 'Medium' }
            @{ P = "$MMKey\Tasks\Games"; N = 'SFIO Priority'; V = 'High'; T = 'String'; D = 'Normal' }
        )
    }
    @{ Id = 'SystemResponsiveness'; Cat = 'fps'; Icon = 'E9D9'; Rec = $true
        Name = 'Liberar CPU reservada para segundo plano'
        Desc = 'Windows reserva el 20% de la CPU para tareas de baja prioridad cuando hay multimedia. Este ajuste se lo devuelve a tus juegos (SystemResponsiveness = 0).'
        Impact = 'Medio'; Risk = 'Seguro'; Reboot = $false
        Reg = @( @{ P = $MMKey; N = 'SystemResponsiveness'; V = 0; T = 'DWord'; D = 20 } )
    }
    @{ Id = 'PowerThrottling'; Cat = 'fps'; Icon = 'EC4A'; Rec = $true
        Name = 'Desactivar Power Throttling'
        Desc = 'Evita que Windows limite la CPU de procesos que considera en segundo plano, como overlays, Discord, OBS o launchers.'
        Impact = 'Medio'; Risk = 'Seguro'; Reboot = $false
        Reg = @( @{ P = 'HKLM:\SYSTEM\CurrentControlSet\Control\Power\PowerThrottling'; N = 'PowerThrottlingOff'; V = 1; T = 'DWord'; D = $null } )
    }
    @{ Id = 'CoreParking'; Cat = 'fps'; Icon = 'E950'; Rec = $true
        Name = 'Desactivar estacionamiento de núcleos'
        Desc = 'Mantiene todos los núcleos de la CPU despiertos en lugar de "aparcarlos". Elimina el retraso al reactivarlos durante picos de carga del juego.'
        Impact = 'Medio'; Risk = 'Seguro'; Reboot = $false
        Available = { $null -ne (Get-ZenPowerValue 'sub_processor' 'CPMINCORES') }
        Test = { (Get-ZenPowerValue 'sub_processor' 'CPMINCORES') -eq 100 }
        Apply = { param($d) if ($null -eq $d.prev) { $d.prev = Get-ZenPowerValue 'sub_processor' 'CPMINCORES' }; Set-ZenPowerValue 'sub_processor' 'CPMINCORES' 100 }
        Revert = { param($d) $v = 10; if ($d -and $null -ne $d.prev -and $d.prev -ne 100) { $v = [int]$d.prev }; Set-ZenPowerValue 'sub_processor' 'CPMINCORES' $v }
    }
    @{ Id = 'BackgroundApps'; Cat = 'fps'; Icon = 'E71D'; Rec = $true
        Name = 'Bloquear apps en segundo plano'
        Desc = 'Impide que las apps de Microsoft Store sigan ejecutándose en segundo plano consumiendo CPU, RAM y red mientras juegas.'
        Impact = 'Medio'; Risk = 'Seguro'; Reboot = $false
        Reg = @(
            @{ P = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\BackgroundAccessApplications'; N = 'GlobalUserDisabled'; V = 1; T = 'DWord'; D = 0 }
            @{ P = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Search'; N = 'BackgroundAppGlobalToggle'; V = 0; T = 'DWord'; D = $null }
        )
    }
    @{ Id = 'VisualFX'; Cat = 'fps'; Icon = 'E7B3'
        Name = 'Efectos visuales en modo rendimiento'
        Desc = 'Desactiva animaciones, sombras y efectos de ventanas manteniendo el suavizado de fuentes. Libera GPU y hace la interfaz más ágil. Se aplica por completo al cerrar sesión.'
        Impact = 'Bajo'; Risk = 'Seguro'; Reboot = $false
        Reg = @(
            @{ P = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\VisualEffects'; N = 'VisualFXSetting'; V = 3; T = 'DWord'; D = 0 }
            @{ P = 'HKCU:\Control Panel\Desktop'; N = 'UserPreferencesMask'; V = [byte[]](0x90, 0x12, 0x03, 0x80, 0x10, 0x00, 0x00, 0x00); T = 'Binary'; D = [byte[]](0x9E, 0x1E, 0x07, 0x80, 0x12, 0x00, 0x00, 0x00) }
            @{ P = 'HKCU:\Control Panel\Desktop\WindowMetrics'; N = 'MinAnimate'; V = '0'; T = 'String'; D = '1' }
            @{ P = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced'; N = 'TaskbarAnimations'; V = 0; T = 'DWord'; D = 1 }
            @{ P = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced'; N = 'ListviewAlphaSelect'; V = 0; T = 'DWord'; D = 1 }
            @{ P = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced'; N = 'ListviewShadow'; V = 0; T = 'DWord'; D = 1 }
            @{ P = 'HKCU:\Software\Microsoft\Windows\DWM'; N = 'EnableAeroPeek'; V = 0; T = 'DWord'; D = 1 }
        )
    }
    @{ Id = 'Transparency'; Cat = 'fps'; Icon = 'E790'
        Name = 'Desactivar transparencias'
        Desc = 'Quita el efecto acrílico de la barra de tareas, Inicio y menús. Ahorra recursos de GPU, sobre todo con gráficos integrados.'
        Impact = 'Bajo'; Risk = 'Seguro'; Reboot = $false
        Reg = @( @{ P = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize'; N = 'EnableTransparency'; V = 0; T = 'DWord'; D = 1 } )
    }
    @{ Id = 'HVCI'; Cat = 'fps'; Icon = 'EA18'
        Name = 'Desactivar Integridad de memoria (VBS / HVCI)'
        Desc = 'La Integridad de memoria puede costar entre un 5% y un 10% de FPS. Al desactivarla reduces la protección del kernel contra malware avanzado. Solo recomendado en PCs dedicados a jugar.'
        Impact = 'Alto'; Risk = 'Avanzado'; Reboot = $true
        Test = {
            $r = Read-ZenReg 'HKLM:\SYSTEM\CurrentControlSet\Control\DeviceGuard\Scenarios\HypervisorEnforcedCodeIntegrity' 'Enabled'
            if ($r.Exists) { return ([int]$r.Value -eq 0) }
            try {
                $dg = Get-CimInstance -Namespace 'root\Microsoft\Windows\DeviceGuard' -ClassName Win32_DeviceGuard -ErrorAction Stop
                return -not (@($dg.SecurityServicesRunning) -contains 2)
            } catch { return $true }
        }
        Reg = @( @{ P = 'HKLM:\SYSTEM\CurrentControlSet\Control\DeviceGuard\Scenarios\HypervisorEnforcedCodeIntegrity'; N = 'Enabled'; V = 0; T = 'DWord'; D = 1 } )
    }

    # ================================================================= INPUT LAG
    @{ Id = 'MouseAccel'; Cat = 'latency'; Icon = 'E962'; Rec = $true
        Name = 'Desactivar aceleración del mouse'
        Desc = 'Quita "Mejorar precisión del puntero": el cursor se mueve 1:1 con tu mano. Puntería consistente y memoria muscular real. Imprescindible en shooters.'
        Impact = 'Alto'; Risk = 'Seguro'; Reboot = $false
        Reg = @(
            @{ P = 'HKCU:\Control Panel\Mouse'; N = 'MouseSpeed'; V = '0'; T = 'String'; D = '1' }
            @{ P = 'HKCU:\Control Panel\Mouse'; N = 'MouseThreshold1'; V = '0'; T = 'String'; D = '6' }
            @{ P = 'HKCU:\Control Panel\Mouse'; N = 'MouseThreshold2'; V = '0'; T = 'String'; D = '10' }
        )
        Apply = { param($d) [void][MancoLab.Native]::SetMouseParams(0, 0, 0) }
        Revert = { param($d) Sync-ZenMouseFromRegistry }
    }
    @{ Id = 'Win32Priority'; Cat = 'latency'; Icon = 'E8CB'; Rec = $true
        Name = 'Priorizar la aplicación en primer plano'
        Desc = 'Ajusta el reparto de tiempo de CPU (Win32PrioritySeparation = 0x26): quantums cortos y prioridad para la ventana activa. El juego responde antes a tus entradas.'
        Impact = 'Medio'; Risk = 'Seguro'; Reboot = $false
        Reg = @( @{ P = 'HKLM:\SYSTEM\CurrentControlSet\Control\PriorityControl'; N = 'Win32PrioritySeparation'; V = 38; T = 'DWord'; D = 2 } )
    }
    @{ Id = 'FSO'; Cat = 'latency'; Icon = 'E7F4'
        Name = 'Desactivar optimizaciones de pantalla completa'
        Desc = 'Fuerza la pantalla completa exclusiva real en juegos DirectX 9/10/11 evitando la composición del escritorio. Puede reducir el input lag. Algunos juegos modernos ya funcionan bien sin este cambio.'
        Impact = 'Medio'; Risk = 'Moderado'; Reboot = $false
        Reg = @(
            @{ P = 'HKCU:\System\GameConfigStore'; N = 'GameDVR_FSEBehaviorMode'; V = 2; T = 'DWord'; D = 2 }
            @{ P = 'HKCU:\System\GameConfigStore'; N = 'GameDVR_HonorUserFSEBehaviorMode'; V = 1; T = 'DWord'; D = 0 }
            @{ P = 'HKCU:\System\GameConfigStore'; N = 'GameDVR_FSEBehavior'; V = 2; T = 'DWord'; D = $null }
            @{ P = 'HKCU:\System\GameConfigStore'; N = 'GameDVR_DXGIHonorFSEWindowsCompatible'; V = 1; T = 'DWord'; D = 0 }
        )
    }
    @{ Id = 'UsbSuspend'; Cat = 'latency'; Icon = 'E88E'; Rec = $true
        Name = 'Desactivar suspensión selectiva USB'
        Desc = 'Evita que Windows apague puertos USB para ahorrar energía. Elimina microcortes y retrasos en mouse, teclado, auriculares y mandos.'
        Impact = 'Medio'; Risk = 'Seguro'; Reboot = $false
        Available = { $null -ne (Get-ZenPowerValue '2a737441-1930-4402-8d77-b2bebba308a3' '48e6b7a6-50f5-4782-a5d4-53bb8f07e226') }
        Test = { (Get-ZenPowerValue '2a737441-1930-4402-8d77-b2bebba308a3' '48e6b7a6-50f5-4782-a5d4-53bb8f07e226') -eq 0 }
        Apply = { param($d) if ($null -eq $d.prev) { $d.prev = Get-ZenPowerValue '2a737441-1930-4402-8d77-b2bebba308a3' '48e6b7a6-50f5-4782-a5d4-53bb8f07e226' }; Set-ZenPowerValue '2a737441-1930-4402-8d77-b2bebba308a3' '48e6b7a6-50f5-4782-a5d4-53bb8f07e226' 0 }
        # vuelve al valor guardado; si ya estaba en 0 antes de MancoLab (otra herramienta), al de Windows (1)
        Revert = { param($d) $v = 1; if ($d -and $null -ne $d.prev -and $d.prev -ne 0) { $v = [int]$d.prev }; Set-ZenPowerValue '2a737441-1930-4402-8d77-b2bebba308a3' '48e6b7a6-50f5-4782-a5d4-53bb8f07e226' $v }
    }
    @{ Id = 'PcieAspm'; Cat = 'latency'; Icon = 'EEA1'
        Name = 'Desactivar ahorro de energía PCI Express'
        Desc = 'Apaga la administración de energía del enlace PCIe (ASPM) para la GPU, el SSD NVMe y la tarjeta de red. Menos latencia al salir de estados de bajo consumo.'
        Impact = 'Bajo'; Risk = 'Seguro'; Reboot = $false
        Available = { $null -ne (Get-ZenPowerValue 'sub_pciexpress' 'aspm') }
        Test = { (Get-ZenPowerValue 'sub_pciexpress' 'aspm') -eq 0 }
        Apply = { param($d) if ($null -eq $d.prev) { $d.prev = Get-ZenPowerValue 'sub_pciexpress' 'aspm' }; Set-ZenPowerValue 'sub_pciexpress' 'aspm' 0 }
        Revert = { param($d) $v = 1; if ($d -and $null -ne $d.prev -and $d.prev -ne 0) { $v = [int]$d.prev }; Set-ZenPowerValue 'sub_pciexpress' 'aspm' $v }
    }
    @{ Id = 'TimerRes'; Cat = 'latency'; Icon = 'E916'; CpuCaution = $true
        Name = 'Resolución de temporizador global'
        Desc = 'En Windows 11 permite que la resolución de 0.5 ms solicitada por un juego o por MancoLab se aplique a todo el sistema. Frametimes más estables y menor latencia.'
        Impact = 'Medio'; Risk = 'Moderado'; Reboot = $true
        Reg = @( @{ P = 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\kernel'; N = 'GlobalTimerResolutionRequests'; V = 1; T = 'DWord'; D = $null } )
    }
    @{ Id = 'DynamicTick'; Cat = 'latency'; Icon = 'ECC5'
        Name = 'Desactivar Dynamic Tick'
        Desc = 'El temporizador del kernel deja de "saltarse" interrupciones para ahorrar energía. Puede reducir latencia y jitter. Si usas BitLocker, ten a mano tu clave de recuperación antes de reiniciar.'
        Impact = 'Medio'; Risk = 'Avanzado'; Reboot = $true
        Test = { Test-ZenBcdFlag 'disabledynamictick' }
        Apply = { param($d) & bcdedit.exe /set '{current}' disabledynamictick yes 2>&1 | Out-Null; if ($LASTEXITCODE -ne 0) { throw 'bcdedit no pudo aplicar el cambio' } }
        Revert = { param($d) & bcdedit.exe /deletevalue '{current}' disabledynamictick 2>&1 | Out-Null }
    }
    @{ Id = 'KeyboardRepeat'; Cat = 'latency'; Icon = 'E8FD'
        Name = 'Respuesta de teclado más rápida'
        Desc = 'Retardo de repetición mínimo y velocidad máxima: el teclado reacciona antes al mantener una tecla pulsada.'
        Impact = 'Bajo'; Risk = 'Seguro'; Reboot = $false
        Reg = @(
            @{ P = 'HKCU:\Control Panel\Keyboard'; N = 'KeyboardDelay'; V = '0'; T = 'String'; D = '1' }
        )
        Apply = { param($d) [void][MancoLab.Native]::SetKeyboardDelay(0) }
        Revert = { param($d) Sync-ZenKeyboardFromRegistry }
    }
    @{ Id = 'StickyKeys'; Cat = 'latency'; Icon = 'E785'; Rec = $true
        Name = 'Desactivar atajos de Teclas especiales'
        Desc = 'Evita que pulsar Shift cinco veces o mantenerlo active las Teclas especiales / de filtro y te saque del juego en plena partida.'
        Impact = 'Bajo'; Risk = 'Seguro'; Reboot = $false
        Reg = @(
            @{ P = 'HKCU:\Control Panel\Accessibility\StickyKeys'; N = 'Flags'; V = '506'; T = 'String'; D = '510' }
            @{ P = 'HKCU:\Control Panel\Accessibility\Keyboard Response'; N = 'Flags'; V = '122'; T = 'String'; D = '126' }
            @{ P = 'HKCU:\Control Panel\Accessibility\ToggleKeys'; N = 'Flags'; V = '58'; T = 'String'; D = '62' }
        )
    }
    @{ Id = 'InputQueue'; Cat = 'latency'; Icon = 'E9D5'
        Name = 'Reducir búfer de mouse y teclado'
        Desc = 'Reduce la cola de eventos de entrada de 100 a 20. Algunos jugadores notan una respuesta más directa. Si percibes pulsaciones perdidas, reviértelo.'
        Impact = 'Bajo'; Risk = 'Avanzado'; Reboot = $true
        Reg = @(
            @{ P = 'HKLM:\SYSTEM\CurrentControlSet\Services\mouclass\Parameters'; N = 'MouseDataQueueSize'; V = 20; T = 'DWord'; D = $null }
            @{ P = 'HKLM:\SYSTEM\CurrentControlSet\Services\kbdclass\Parameters'; N = 'KeyboardDataQueueSize'; V = 20; T = 'DWord'; D = $null }
        )
    }

    # ================================================================= RED
    @{ Id = 'Nagle'; Cat = 'network'; Icon = 'E8AB'; Rec = $true
        Name = 'Desactivar algoritmo de Nagle'
        Desc = 'Envía cada paquete TCP al instante en lugar de agruparlos. Reduce la latencia en juegos que usan TCP (MMOs, MOBAs, juegos de cartas y estrategia).'
        Impact = 'Medio'; Risk = 'Seguro'; Reboot = $false
        Available = { @(Get-ZenActiveTcpInterfaces).Count -gt 0 }
        RegFn = {
            foreach ($p in Get-ZenActiveTcpInterfaces) {
                @{ P = $p; N = 'TcpAckFrequency'; V = 1; T = 'DWord'; D = $null }
                @{ P = $p; N = 'TCPNoDelay'; V = 1; T = 'DWord'; D = $null }
            }
        }
    }
    @{ Id = 'NetThrottling'; Cat = 'network'; Icon = 'EC4A'; Rec = $true
        Name = 'Quitar limitación de red multimedia'
        Desc = 'Elimina el límite de paquetes que Windows impone a la red mientras reproduce audio o vídeo (NetworkThrottlingIndex). Ping más estable con Discord o música de fondo.'
        Impact = 'Medio'; Risk = 'Seguro'; Reboot = $false
        Reg = @( @{ P = $MMKey; N = 'NetworkThrottlingIndex'; V = -1; T = 'DWord'; D = 10 } )
    }
    @{ Id = 'DeliveryOpt'; Cat = 'network'; Icon = 'EBD3'; Rec = $true
        Name = 'Desactivar actualizaciones P2P'
        Desc = 'Impide que Windows use tu conexión para enviar actualizaciones a otros equipos de internet (Optimización de distribución). Libera ancho de banda de subida.'
        Impact = 'Bajo'; Risk = 'Seguro'; Reboot = $false
        Reg = @( @{ P = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\DeliveryOptimization'; N = 'DODownloadMode'; V = 0; T = 'DWord'; D = $null } )
    }
    @{ Id = 'InterruptModeration'; Cat = 'network'; Icon = 'E839'; CpuCaution = $true
        Name = 'Desactivar moderación de interrupciones'
        Desc = 'La tarjeta de red procesa cada paquete al momento en lugar de agruparlos. Menor latencia a cambio de algo más de CPU. La conexión se reinicia unos segundos al aplicarlo.'
        Impact = 'Medio'; Risk = 'Moderado'; Reboot = $false
        Available = { @(Get-ZenNicAdvanced @('*InterruptModeration')).Count -gt 0 }
        Test = { $p = @(Get-ZenNicAdvanced @('*InterruptModeration')); ($p.Count -gt 0) -and -not ($p | Where-Object { $_.Value -ne '0' }) }
        Apply = { param($d) Set-ZenNicAdvanced @('*InterruptModeration') $d }
        Revert = { param($d) if ($d -and $d.nic) { Restore-ZenNicAdvanced $d } else { foreach ($p in Get-ZenNicAdvanced @('*InterruptModeration')) { Set-NetAdapterAdvancedProperty -Name $p.Adapter -RegistryKeyword $p.Keyword -RegistryValue '1' -ErrorAction SilentlyContinue } } }
    }
    @{ Id = 'NicPowerSaving'; Cat = 'network'; Icon = 'E7E8'
        Name = 'Desactivar Ethernet de bajo consumo'
        Desc = 'Desactiva Energy Efficient Ethernet / Green Ethernet y el ahorro de energía del adaptador, que pueden provocar picos de ping. La conexión se reinicia unos segundos.'
        Impact = 'Bajo'; Risk = 'Seguro'; Reboot = $false
        Available = { @(Get-ZenNicAdvanced @('*EEE', 'EEELinkAdvertisement', 'EnableGreenEthernet', 'GigaLite', 'PowerSavingMode', 'AdvancedEEE', 'ULPMode')).Count -gt 0 }
        Test = { $p = @(Get-ZenNicAdvanced @('*EEE', 'EEELinkAdvertisement', 'EnableGreenEthernet', 'GigaLite', 'PowerSavingMode', 'AdvancedEEE', 'ULPMode')); ($p.Count -gt 0) -and -not ($p | Where-Object { $_.Value -ne '0' }) }
        Apply = { param($d) Set-ZenNicAdvanced @('*EEE', 'EEELinkAdvertisement', 'EnableGreenEthernet', 'GigaLite', 'PowerSavingMode', 'AdvancedEEE', 'ULPMode') $d }
        Revert = { param($d) Restore-ZenNicAdvanced $d }
    }

    # ================================================================= WINDOWS
    @{ Id = 'MenuDelay'; Cat = 'windows'; Icon = 'E71D'; Rec = $true
        Name = 'Menús instantáneos'
        Desc = 'Los menús de Windows se abren al momento: el retraso pasa de 400 ms a 0 ms.'
        Impact = 'Bajo'; Risk = 'Seguro'; Reboot = $false
        Reg = @( @{ P = 'HKCU:\Control Panel\Desktop'; N = 'MenuShowDelay'; V = '0'; T = 'String'; D = '400' } )
    }
    @{ Id = 'StartupDelay'; Cat = 'windows'; Icon = 'E768'; Rec = $true
        Name = 'Eliminar retraso de inicio de apps'
        Desc = 'Quita la espera artificial que Windows aplica antes de iniciar los programas de arranque. El escritorio está listo antes.'
        Impact = 'Bajo'; Risk = 'Seguro'; Reboot = $false
        Reg = @(
            @{ P = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Serialize'; N = 'StartupDelayInMSec'; V = 0; T = 'DWord'; D = $null }
            @{ P = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Serialize'; N = 'WaitForIdleState'; V = 0; T = 'DWord'; D = $null }
        )
    }
    @{ Id = 'Hibernation'; Cat = 'windows'; Icon = 'E708'
        Name = 'Desactivar hibernación e Inicio rápido'
        Desc = 'Libera varios GB de disco (hiberfil.sys) y garantiza un arranque limpio del kernel y los drivers en cada reinicio.'
        Impact = 'Bajo'; Risk = 'Seguro'; Reboot = $false
        Test = { $r = Read-ZenReg 'HKLM:\SYSTEM\CurrentControlSet\Control\Power' 'HibernateEnabled'; $r.Exists -and [int]$r.Value -eq 0 }
        Apply = { param($d) & powercfg.exe /hibernate off 2>&1 | Out-Null }
        Revert = { param($d) & powercfg.exe /hibernate on 2>&1 | Out-Null }
    }
    @{ Id = 'AutoMaintenance'; Cat = 'windows'; Icon = 'E90F'
        Name = 'Desactivar mantenimiento automático'
        Desc = 'Evita que Windows lance desfragmentación, análisis y diagnósticos programados en mitad de una partida. Puedes ejecutar el mantenimiento manualmente.'
        Impact = 'Bajo'; Risk = 'Moderado'; Reboot = $false
        Reg = @( @{ P = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Schedule\Maintenance'; N = 'MaintenanceDisabled'; V = 1; T = 'DWord'; D = $null } )
    }
    @{ Id = 'NtfsLastAccess'; Cat = 'windows'; Icon = 'EDA2'
        Name = 'Desactivar registro de último acceso NTFS'
        Desc = 'Windows deja de escribir la fecha de último acceso cada vez que lee un archivo. Menos escrituras al cargar juegos con miles de archivos.'
        Impact = 'Bajo'; Risk = 'Seguro'; Reboot = $false
        Reg = @( @{ P = 'HKLM:\SYSTEM\CurrentControlSet\Control\FileSystem'; N = 'NtfsDisableLastAccessUpdate'; V = -2147483647; T = 'DWord'; D = -2147483646 } )
    }
    @{ Id = 'Widgets'; Cat = 'windows'; Icon = 'F0E2'
        Name = 'Desactivar Widgets'
        Desc = 'Elimina el panel de Widgets y su proceso en segundo plano (noticias, clima), que consume RAM y red.'
        Impact = 'Bajo'; Risk = 'Seguro'; Reboot = $false
        Reg = @( @{ P = 'HKLM:\SOFTWARE\Policies\Microsoft\Dsh'; N = 'AllowNewsAndInterests'; V = 0; T = 'DWord'; D = $null } )
    }
    @{ Id = 'Copilot'; Cat = 'windows'; Icon = 'E99A'
        Name = 'Desactivar Copilot'
        Desc = 'Desactiva el asistente Copilot integrado en Windows y su botón de la barra de tareas.'
        Impact = 'Bajo'; Risk = 'Seguro'; Reboot = $false
        Reg = @(
            @{ P = 'HKCU:\Software\Policies\Microsoft\Windows\WindowsCopilot'; N = 'TurnOffWindowsCopilot'; V = 1; T = 'DWord'; D = $null }
            @{ P = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsCopilot'; N = 'TurnOffWindowsCopilot'; V = 1; T = 'DWord'; D = $null }
        )
    }
    @{ Id = 'BingSearch'; Cat = 'windows'; Icon = 'E774'
        Name = 'Desactivar búsqueda web en Inicio'
        Desc = 'La búsqueda del menú Inicio deja de consultar Bing: resultados más rápidos y sin tráfico de red innecesario.'
        Impact = 'Bajo'; Risk = 'Seguro'; Reboot = $false
        Reg = @(
            @{ P = 'HKCU:\Software\Policies\Microsoft\Windows\Explorer'; N = 'DisableSearchBoxSuggestions'; V = 1; T = 'DWord'; D = $null }
            @{ P = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Search'; N = 'BingSearchEnabled'; V = 0; T = 'DWord'; D = $null }
        )
    }
    @{ Id = 'EndTask'; Cat = 'windows'; Icon = 'E711'
        Name = '«Finalizar tarea» con clic derecho en la barra'
        Desc = 'Añade «Finalizar tarea» al menú del clic derecho de la barra de tareas: cierras un juego o programa colgado sin abrir el Administrador de tareas.'
        Impact = 'Bajo'; Risk = 'Seguro'; Reboot = $false
        Available = { [Environment]::OSVersion.Version.Build -ge 22631 }
        Reg = @( @{ P = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced\TaskbarDeveloperSettings'; N = 'TaskbarEndTask'; V = 1; T = 'DWord'; D = $null } )
    }

    # ================================================================= PRIVACIDAD
    @{ Id = 'Location'; Cat = 'privacy'; Icon = 'E81D'
        Name = 'Desactivar la ubicación'
        Desc = 'Ninguna app puede saber dónde estás. Windows deja de consultar tu ubicación en segundo plano.'
        Impact = 'Bajo'; Risk = 'Seguro'; Reboot = $false
        Reg = @( @{ P = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\CapabilityAccessManager\ConsentStore\location'; N = 'Value'; V = 'Deny'; T = 'String'; D = 'Allow' } )
    }
    @{ Id = 'Telemetry'; Cat = 'privacy'; Icon = 'EC05'; Rec = $true
        Name = 'Desactivar telemetría de Windows'
        Desc = 'Detiene el envío de datos de diagnóstico a Microsoft y el servicio DiagTrack. Menos uso de CPU, disco y red en segundo plano. En Windows Home y Pro el nivel 0 funciona igual que el 1 (solo datos obligatorios).'
        Impact = 'Medio'; Risk = 'Seguro'; Reboot = $false
        Reg = @(
            @{ P = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection'; N = 'AllowTelemetry'; V = 0; T = 'DWord'; D = $null }
            # este valor lo administra Windows (Configuración → Diagnóstico): al revertir se restaura, no se borra
            @{ P = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\DataCollection'; N = 'AllowTelemetry'; V = 0; T = 'DWord'; D = 1 }
            @{ P = 'HKCU:\Software\Policies\Microsoft\Windows\CloudContent'; N = 'DisableTailoredExperiencesWithDiagnosticData'; V = 1; T = 'DWord'; D = $null }
        )
        Services = @( @{ N = 'DiagTrack'; D = 'auto' }, @{ N = 'dmwappushservice'; D = 'manual' } )
    }
    @{ Id = 'AdsSuggestions'; Cat = 'privacy'; Icon = 'E8EC'; Rec = $true
        Name = 'Desactivar anuncios y sugerencias'
        Desc = 'Quita las apps sugeridas en Inicio, los consejos, el ID de publicidad y la instalación silenciosa de apps promocionadas.'
        Impact = 'Bajo'; Risk = 'Seguro'; Reboot = $false
        Reg = @(
            @{ P = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager'; N = 'SystemPaneSuggestionsEnabled'; V = 0; T = 'DWord'; D = 1 }
            @{ P = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager'; N = 'SilentInstalledAppsEnabled'; V = 0; T = 'DWord'; D = 1 }
            @{ P = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager'; N = 'SoftLandingEnabled'; V = 0; T = 'DWord'; D = 1 }
            @{ P = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager'; N = 'SubscribedContent-338388Enabled'; V = 0; T = 'DWord'; D = 1 }
            @{ P = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager'; N = 'SubscribedContent-338389Enabled'; V = 0; T = 'DWord'; D = 1 }
            @{ P = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager'; N = 'SubscribedContent-353694Enabled'; V = 0; T = 'DWord'; D = 1 }
            @{ P = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager'; N = 'SubscribedContent-353696Enabled'; V = 0; T = 'DWord'; D = 1 }
            @{ P = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\AdvertisingInfo'; N = 'Enabled'; V = 0; T = 'DWord'; D = 1 }
        )
    }
    @{ Id = 'ActivityHistory'; Cat = 'privacy'; Icon = 'E81C'
        Name = 'Desactivar historial de actividad'
        Desc = 'Windows deja de registrar y sincronizar las apps y archivos que usas (línea de tiempo).'
        Impact = 'Bajo'; Risk = 'Seguro'; Reboot = $false
        Reg = @(
            @{ P = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\System'; N = 'EnableActivityFeed'; V = 0; T = 'DWord'; D = $null }
            @{ P = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\System'; N = 'PublishUserActivities'; V = 0; T = 'DWord'; D = $null }
            @{ P = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\System'; N = 'UploadUserActivities'; V = 0; T = 'DWord'; D = $null }
        )
    }
    @{ Id = 'Recall'; Cat = 'privacy'; Icon = 'E7B3'
        Name = 'Desactivar Recall y análisis de IA'
        Desc = 'Impide que Windows tome instantáneas periódicas de la pantalla para la función Recall (equipos Copilot+). Ahorra CPU, NPU y disco.'
        Impact = 'Bajo'; Risk = 'Seguro'; Reboot = $false
        Reg = @(
            @{ P = 'HKCU:\Software\Policies\Microsoft\Windows\WindowsAI'; N = 'DisableAIDataAnalysis'; V = 1; T = 'DWord'; D = $null }
            @{ P = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsAI'; N = 'DisableAIDataAnalysis'; V = 1; T = 'DWord'; D = $null }
        )
    }
    @{ Id = 'ErrorReporting'; Cat = 'privacy'; Icon = 'E783'
        Name = 'Desactivar informe de errores'
        Desc = 'Windows deja de recopilar y enviar informes cuando un programa o juego se cierra inesperadamente.'
        Impact = 'Bajo'; Risk = 'Seguro'; Reboot = $false
        Reg = @( @{ P = 'HKLM:\SOFTWARE\Microsoft\Windows\Windows Error Reporting'; N = 'Disabled'; V = 1; T = 'DWord'; D = 0 } )
    }

    # ================================================================= SERVICIOS
    @{ Id = 'SvcSysMain'; Cat = 'services'; Icon = 'E964'
        Name = 'Desactivar SysMain (Superfetch)'
        Desc = 'SysMain precarga apps en RAM y genera actividad de disco. Con un SSD apenas aporta y puede causar tirones. No recomendado si tu disco de sistema es HDD.'
        Impact = 'Bajo'; Risk = 'Moderado'; Reboot = $false
        Services = @( @{ N = 'SysMain'; D = 'auto' } )
    }
    @{ Id = 'SvcSearch'; Cat = 'services'; Icon = 'E721'
        Name = 'Desactivar indexación de búsqueda'
        Desc = 'Detiene Windows Search, que indexa archivos en segundo plano. Libera CPU y disco, pero la búsqueda de archivos en Inicio será más lenta.'
        Impact = 'Bajo'; Risk = 'Moderado'; Reboot = $false
        Services = @( @{ N = 'WSearch'; D = 'delayed' } )
    }
    @{ Id = 'SvcXbox'; Cat = 'services'; Icon = 'E7FC'
        Name = 'Desactivar servicios de Xbox Live'
        Desc = 'Deshabilita autenticación, guardado en la nube y red de Xbox. No lo actives si juegas con Game Pass, la app Xbox o juegos de Microsoft Store.'
        Impact = 'Bajo'; Risk = 'Moderado'; Reboot = $false
        Services = @( @{ N = 'XblAuthManager'; D = 'manual' }, @{ N = 'XblGameSave'; D = 'manual' }, @{ N = 'XboxNetApiSvc'; D = 'manual' } )
    }
    @{ Id = 'SvcPrint'; Cat = 'services'; Icon = 'E749'
        Name = 'Desactivar cola de impresión'
        Desc = 'Detiene el servicio de impresión (Spooler). Actívalo solo si no usas impresora: no podrás imprimir hasta revertirlo.'
        Impact = 'Bajo'; Risk = 'Moderado'; Reboot = $false
        Services = @( @{ N = 'Spooler'; D = 'auto' } )
    }
    @{ Id = 'SvcMisc'; Cat = 'services'; Icon = 'E9F5'
        Name = 'Desactivar servicios innecesarios'
        Desc = 'Deshabilita servicios que casi nadie usa en un PC gamer: Fax, Mapas sin conexión, Modo demo de tienda, uso compartido de Windows Media y el recolector de diagnósticos.'
        Impact = 'Bajo'; Risk = 'Seguro'; Reboot = $false
        Services = @(
            @{ N = 'Fax'; D = 'manual' }
            @{ N = 'MapsBroker'; D = 'delayed' }
            @{ N = 'RetailDemo'; D = 'manual' }
            @{ N = 'WMPNetworkSvc'; D = 'manual' }
            @{ N = 'diagnosticshub.standardcollector.service'; D = 'manual' }
        )
    }

    # ================================================================= AVANZADOS (v2.6)
    @{ Id = 'MsiMode'; Cat = 'latency'; Icon = 'E964'
        Name = 'Modo MSI para la gráfica y la red'
        Desc = 'Hace que la tarjeta gráfica y la de red avisen al procesador con interrupciones por mensaje (MSI) en lugar del sistema antiguo por líneas. En algunos equipos baja la latencia de los drivers y los picos de DPC.'
        Impact = 'Bajo'; Risk = 'Avanzado'; Reboot = $true
        Available = { @(Get-ZenMsiDevices).Count -gt 0 }
        RegFn = { foreach ($d in @(Get-ZenMsiDevices)) { @{ P = "HKLM:\SYSTEM\CurrentControlSet\Enum\$($d.Id)\Device Parameters\Interrupt Management\MessageSignaledInterruptProperties"; N = 'MSISupported'; V = 1; T = 'DWord' } } }
    }
    @{ Id = 'DefenderGames'; Cat = 'fps'; Icon = 'E83D'
        Name = 'Excluir tus juegos del análisis de Defender'
        Desc = 'El antivirus de Windows deja de analizar en tiempo real las carpetas de los juegos de tu lista. Menos tirones al cargar mapas y texturas, sobre todo en discos lentos. Los demás archivos se siguen analizando.'
        Impact = 'Medio'; Risk = 'Avanzado'; Reboot = $false
        Available = { try { $s = Get-MpComputerStatus -ErrorAction Stop; [bool]$s.RealTimeProtectionEnabled -and @(Get-ZenGameFolders).Count -gt 0 } catch { $false } }
        Test = {
            $f = @(Get-ZenGameFolders); if ($f.Count -eq 0) { return $false }
            try { $ex = @((Get-MpPreference -ErrorAction Stop).ExclusionPath) } catch { return $false }
            foreach ($x in $f) { if ($ex -notcontains $x) { return $false } }
            return $true
        }
        Apply = {
            param($d)
            $f = @(Get-ZenGameFolders)
            $ex = @((Get-MpPreference -ErrorAction Stop).ExclusionPath)
            $add = @($f | Where-Object { $ex -notcontains $_ })
            if ($add.Count) { Add-MpPreference -ExclusionPath $add -ErrorAction Stop }
            $d.paths = @(@($d.paths) + $add | Where-Object { $_ } | Select-Object -Unique)
        }
        Revert = { param($d) $p = @($d.paths | Where-Object { $_ }); if ($p.Count) { Remove-MpPreference -ExclusionPath $p -ErrorAction SilentlyContinue } }
    }
)

foreach ($t in $script:ZenTweaks) { if (-not $t.ContainsKey('Order')) { $t.Order = 10 } }

# -----------------------------------------------------------------------------
#  Explicaciones detalladas para la ventana de confirmación. Solo los ajustes
#  delicados (Moderado / Avanzado) piden confirmación antes de aplicarse.
#  What = qué cambia · Feel = qué notarás · Risk = lo que debes saber · Undo = cómo volver atrás
# -----------------------------------------------------------------------------
$script:ZenTweakDetails = @{
    HVCI = @{
        What = 'Apaga la «Integridad de memoria» de Seguridad de Windows (aislamiento del núcleo / VBS). Windows deja de ejecutar los drivers dentro de una máquina virtual protegida.'
        Feel = 'Entre un 5 % y un 10 % más de FPS en muchos juegos y menos variación de frametime, sobre todo en CPUs de gama media o baja.'
        Risk = 'Tu PC queda menos protegido frente a malware que intenta cargar drivers maliciosos. La mayoría de juegos, incluido VALORANT, funcionan con ella desactivada; solo si un anticheat (Vanguard, FACEIT…) muestra un aviso pidiéndola, vuelve a activarla.'
        Undo = 'Reviértelo desde MancoLab o en Seguridad de Windows → Seguridad del dispositivo → Aislamiento del núcleo. Necesita reiniciar en ambos sentidos.'
    }
    DynamicTick = @{
        What = 'Modifica el arranque de Windows (bcdedit) para que el temporizador del kernel funcione a ritmo fijo en lugar de pausarse para ahorrar energía.'
        Feel = 'Algo menos de latencia y jitter en algunos equipos. En otros la diferencia no es medible.'
        Risk = 'Algo más de consumo en reposo. Si usas BitLocker, Windows puede pedirte la clave de recuperación en el siguiente arranque: tenla a mano antes de reiniciar.'
        Undo = 'Reviértelo desde MancoLab y reinicia. El cambio queda guardado en la copia de seguridad.'
    }
    InputQueue = @{
        What = 'Reduce de 100 a 20 el tamaño de la cola donde Windows guarda los eventos del mouse y del teclado antes de entregarlos a la aplicación.'
        Feel = 'Algunos jugadores notan una respuesta un poco más directa. El efecto es pequeño.'
        Risk = 'Con mouse de mucha frecuencia de sondeo (4000-8000 Hz) o al teclear muy rápido pueden perderse pulsaciones o movimientos.'
        Undo = 'Si notas clics o teclas que no responden, reviértelo desde MancoLab y reinicia.'
    }
    FSO = @{
        What = 'Desactiva las «optimizaciones de pantalla completa» de Windows para que los juegos DirectX 9/10/11 usen pantalla completa exclusiva de verdad.'
        Feel = 'Posible reducción del input lag en juegos antiguos o en DirectX 11.'
        Risk = 'Cambiar de ventana con Alt+Tab será más lento y puede parpadear la pantalla. En juegos modernos (DirectX 12) no aporta nada.'
        Undo = 'Reviértelo desde MancoLab en cualquier momento. No necesita reiniciar.'
    }
    TimerRes = @{
        What = 'Permite que la resolución del temporizador de 0,5 ms que pide un juego (o MancoLab) se aplique a todo el sistema y no solo a la ventana activa.'
        Feel = 'Frametimes más estables y algo menos de latencia en procesadores de 6 núcleos o más.'
        Risk = 'Añade carga constante a la CPU. En procesadores de 4 hilos o menos puede causar tirones y microcortes en lugar de mejorarlos.'
        Undo = 'Reviértelo desde MancoLab y reinicia si notas tirones.'
    }
    InterruptModeration = @{
        What = 'Hace que la tarjeta de red avise a la CPU por cada paquete recibido en lugar de agruparlos.'
        Feel = 'Unos milisegundos menos de latencia de red en juegos online.'
        Risk = 'Más interrupciones = más trabajo para la CPU. En CPUs de 4 hilos puede bajar los FPS. Al aplicarlo la conexión se corta unos segundos.'
        Undo = 'Reviértelo desde MancoLab; la red vuelve a reiniciarse unos segundos.'
    }
    AutoMaintenance = @{
        What = 'Desactiva las tareas programadas de mantenimiento automático (optimización de discos, análisis y diagnósticos) que Windows lanza cuando el PC está inactivo.'
        Feel = 'Evitas que un análisis de disco arranque en mitad de una partida.'
        Risk = 'Windows deja de optimizar los discos (TRIM) y de hacer diagnósticos por su cuenta. Puedes lanzarlos tú desde Utilidades → TRIM.'
        Undo = 'Reviértelo desde MancoLab cuando quieras.'
    }
    SvcSysMain = @{
        What = 'Detiene y deshabilita el servicio SysMain (Superfetch), que precarga en la RAM las aplicaciones que más usas.'
        Feel = 'Menos actividad de disco en segundo plano y posibles menos tirones en SSD.'
        Risk = 'Si Windows está en un disco duro mecánico (HDD), los programas tardarán más en abrirse. No lo actives en ese caso.'
        Undo = 'Reviértelo desde MancoLab y el servicio vuelve a su modo de inicio original.'
    }
    SvcSearch = @{
        What = 'Detiene y deshabilita Windows Search, el servicio que indexa tus archivos en segundo plano.'
        Feel = 'Menos uso de CPU y disco en momentos aleatorios.'
        Risk = 'Buscar archivos desde Inicio o el Explorador será bastante más lento y Outlook puede no encontrar correos.'
        Undo = 'Reviértelo desde MancoLab; la indexación vuelve a empezar desde cero.'
    }
    SvcXbox = @{
        What = 'Deshabilita los servicios de Xbox Live: inicio de sesión, guardado en la nube y red de Xbox.'
        Feel = 'Algunos procesos menos en segundo plano.'
        Risk = 'Los juegos de Game Pass, de Microsoft Store o que usan cuenta Xbox (Forza, Minecraft, Halo…) pueden no abrir o no guardar en la nube.'
        Undo = 'Reviértelo desde MancoLab si un juego te pide iniciar sesión en Xbox.'
    }
    MsiMode = @{
        What = 'Activa «MSISupported» en el registro de la tarjeta gráfica y de la tarjeta de red, para que usen interrupciones por mensaje (MSI).'
        Feel = 'En equipos donde la gráfica o la red usaban interrupciones antiguas: menos latencia de drivers y frametimes algo más estables. Si ya usaban MSI (lo normal en gráficas modernas), no cambia nada.'
        Risk = 'Algunos dispositivos antiguos no funcionan bien con MSI: podrías quedarte sin imagen acelerada o sin red hasta revertirlo. MancoLab guarda el valor original de cada dispositivo.'
        Undo = 'Reviértelo desde MancoLab y reinicia. Si el PC no arrancara bien, entra en Modo seguro y revierte desde MancoLab o con el punto de restauración.'
    }
    DefenderGames = @{
        What = 'Añade las carpetas de tus juegos a las exclusiones de Microsoft Defender (Seguridad de Windows → Exclusiones).'
        Feel = 'Cargas más rápidas y menos tirones al entrar en mapas nuevos, porque Defender no revisa cada archivo que el juego abre.'
        Risk = 'Si un archivo con virus llegara a esas carpetas (mods, cracks, trampas), Defender no lo detectaría al abrirse. Hazlo solo con juegos de tiendas oficiales (Steam, Epic, Riot…).'
        Undo = 'Reviértelo desde MancoLab: se quitan exactamente las exclusiones que añadió.'
    }
    WindowedOpt = @{
        What = 'Activa «Optimizaciones para juegos en ventana» (Configuración → Sistema → Pantalla → Gráficos). MancoLab conserva el resto de tus opciones de gráficos.'
        Feel = 'Si juegas en ventana o ventana sin bordes con un juego DirectX 10/11: menos retraso, casi como en pantalla completa, y puedes usar Auto HDR y G-Sync/FreeSync.'
        Risk = 'Algún juego antiguo puede verse con parpadeos o capturas en negro en OBS. Si te pasa, reviértelo.'
        Undo = 'Reviértelo desde MancoLab: vuelve exactamente el valor que tenías.'
    }
    EndTask = @{
        What = 'Activa la opción de Windows 11 que añade «Finalizar tarea» al clic derecho de cada programa en la barra de tareas.'
        Feel = 'Si un juego se congela, lo cierras desde la barra sin abrir el Administrador de tareas.'
        Risk = 'Ninguno. Ojo: cierra el programa al momento y se pierde lo que no hayas guardado.'
        Undo = 'Reviértelo desde MancoLab y la opción desaparece del menú.'
    }
    Location = @{
        What = 'Desactiva el permiso de ubicación para todo el PC (Configuración → Privacidad → Ubicación).'
        Feel = 'Nada en los juegos. Ninguna app ni Windows consulta dónde estás.'
        Risk = 'El Tiempo, Mapas o «Buscar mi dispositivo» no sabrán tu ubicación. La zona horaria automática puede dejar de ajustarse sola.'
        Undo = 'Reviértelo desde MancoLab cuando quieras.'
    }
    SvcPrint = @{
        What = 'Detiene y deshabilita la cola de impresión (Spooler).'
        Feel = 'Un servicio menos ejecutándose y menos superficie de ataque.'
        Risk = 'No podrás imprimir ni usar «Imprimir en PDF» hasta revertirlo.'
        Undo = 'Reviértelo desde MancoLab cuando necesites imprimir.'
    }
}

# Por qué un ajuste aparece como «No disponible» en este PC
$script:ZenNaReasons = @{
    CoreParking         = 'Tu plan de energía no muestra la opción de estacionamiento de núcleos. Pasa con planes de fabricantes o con «Máximo rendimiento», donde los núcleos ya no se aparcan: no hace falta hacer nada.'
    UsbSuspend          = 'Tu plan de energía no tiene la opción «Suspensión selectiva de USB» (algunos planes de fabricante y portátiles la ocultan). Si notas cortes en el mouse, revisa el ahorro de energía del puerto USB en el Administrador de dispositivos.'
    PcieAspm            = 'Tu plan de energía no muestra «Administración de energía de estado de vínculo» de PCI Express. En muchos equipos se controla desde la BIOS (opción ASPM).'
    Nagle               = 'No hay ningún adaptador de red conectado con dirección IP en este momento. Conéctate a internet y vuelve a abrir esta página.'
    InterruptModeration = 'El driver de tu tarjeta de red no ofrece la opción «Moderación de interrupciones» (habitual en Wi-Fi, adaptadores USB y algunas tarjetas Realtek). Actualizar el driver del fabricante a veces la añade.'
    NicPowerSaving      = 'El driver de tu tarjeta de red no tiene opciones de ahorro de energía (Ethernet de bajo consumo / Green Ethernet). No hay nada que desactivar.'
    MsiMode             = 'No se encontró una tarjeta gráfica ni de red conectada por PCI Express (por ejemplo, en algunos portátiles con red USB).'
    DefenderGames       = 'Microsoft Defender no es tu antivirus activo (usas otro antivirus) o todavía no tienes juegos en tu lista. Añade tus juegos en «Juegos» y vuelve aquí.'
}
function Get-ZenNaReason($t) {
    if ($script:ZenNaReasons.ContainsKey($t.Id)) { return $script:ZenNaReasons[$t.Id] }
    if ($t.Services) { return 'Los servicios de Windows que desactiva este ajuste no están instalados en tu sistema (algunas ediciones de Windows no los incluyen), así que no hay nada que cambiar.' }
    return 'Tu versión de Windows o tu hardware no admiten este ajuste, o ya lo controla otra configuración del sistema.'
}

function Get-ZenTweakDetailRows([string]$Id, [string]$Fallback) {
    $d = $script:ZenTweakDetails[$Id]
    if (-not $d) { return , @('Qué hace', $Fallback, 'what') }
    return @(
        @('Qué cambia', $d.What, 'what'),
        @('Qué vas a notar', $d.Feel, 'feel'),
        @('Lo que debes saber', $d.Risk, 'warn'),
        @('Cómo deshacerlo', $d.Undo, 'undo')
    )
}

$script:ZenCategories = [ordered]@{
    fps      = @{ Title = 'Rendimiento FPS'; Sub = 'Ajustes de energía, GPU y planificador para exprimir cada fotograma.' }
    latency  = @{ Title = 'Input Lag'; Sub = 'Reduce la latencia entre tu mouse, teclado y lo que ves en pantalla.' }
    network  = @{ Title = 'Red'; Sub = 'Menos ping, menos jitter y una conexión más estable.' }
    windows  = @{ Title = 'Windows'; Sub = 'Un sistema más ligero, rápido y sin distracciones.' }
    privacy  = @{ Title = 'Privacidad'; Sub = 'Menos procesos espiando en segundo plano = más recursos para jugar.' }
    services = @{ Title = 'Servicios'; Sub = 'Servicios de Windows que puedes desactivar con seguridad.' }
}

# ----------------------------------------------------------------------------- perfiles
$script:ZenProfiles = [ordered]@{
    # Plantillas (2.7): solo ajustes con evidencia sólida o que dependen del equipo. Al aplicarlas se
    # cruzan con «Optimizar según tu PC»: lo que no conviene a tu hardware viene desmarcado y explicado.
    competitive = @{ Name = 'Competitivo'; Icon = 'ECAD'; Desc = 'Máxima estabilidad de FPS y respuesta para shooters y eSports.'
        Ids = @('UltimatePower', 'GameMode', 'HAGS', 'GameDVR', 'PowerThrottling', 'CoreParking', 'BackgroundApps', 'VisualFX',
            'MouseAccel', 'StickyKeys', 'UsbSuspend', 'DeliveryOpt', 'NicPowerSaving') }
    balanced    = @{ Name = 'Equilibrado'; Icon = 'E9E9'; Desc = 'Lo esencial y seguro, sin tocar la estética ni el consumo.'
        Ids = @('GameMode', 'HAGS', 'GameDVR', 'BackgroundApps', 'MouseAccel', 'StickyKeys', 'DeliveryOpt') }
    laptop      = @{ Name = 'Portátil'; Icon = 'E7F8'; Desc = 'Rendimiento sin destrozar la batería ni la temperatura.'
        Ids = @('GameMode', 'HAGS', 'GameDVR', 'BackgroundApps', 'Transparency', 'VisualFX', 'MouseAccel', 'StickyKeys', 'DeliveryOpt') }
    streaming   = @{ Name = 'Streaming'; Icon = 'E714'; Desc = 'Rendimiento estable para jugar y transmitir a la vez.'
        Ids = @('UltimatePower', 'GameMode', 'HAGS', 'PowerThrottling', 'CoreParking', 'MouseAccel', 'StickyKeys', 'UsbSuspend', 'DeliveryOpt', 'NicPowerSaving') }
}

# -----------------------------------------------------------------------------
#  Evidencia de cada ajuste (2.7). Criterio de MancoLab a partir de pruebas públicas conocidas
#  (medios técnicos, documentación de Microsoft y de los fabricantes), NO de mediciones propias
#  en muchos equipos. Para saber si un ajuste ayuda en TU PC: Laboratorio / antes y después.
#    solid        = evidencia pública sólida de que ayuda (o de que evita un problema real)
#    depends      = ayuda solo en cierto hardware o escenario
#    experimental = resultados contradictorios o sin pruebas suficientes
#    none         = sin beneficio demostrado en juegos actuales
#    harmful      = puede empeorar el rendimiento o la estabilidad en muchos equipos
#    nonperf      = no es de rendimiento: privacidad, comodidad o espacio
# -----------------------------------------------------------------------------
$script:ZenEvidenceLevels = [ordered]@{
    solid        = @{ Label = 'Evidencia sólida'; Brush = 'OkBrush'; Auto = $true }
    depends      = @{ Label = 'Depende de tu PC'; Brush = 'InfoBrush'; Auto = $true }
    experimental = @{ Label = 'Experimental'; Brush = 'WarnBrush'; Auto = $false }
    none         = @{ Label = 'Sin beneficio demostrado'; Brush = 'Text3Brush'; Auto = $false }
    harmful      = @{ Label = 'Puede perjudicar'; Brush = 'ErrBrush'; Auto = $false }
    nonperf      = @{ Label = 'No afecta a los FPS'; Brush = 'Text2Brush'; Auto = $false }
}
$script:ZenEvidence = @{
    UltimatePower        = @('depends', 'Ayuda en PCs de escritorio cuyo plan baja la frecuencia en plena partida. En portátiles cuesta batería y temperatura; en CPUs modernas con el plan Equilibrado la diferencia suele ser pequeña.')
    GameMode             = @('solid', 'Microsoft lo activa por defecto: prioriza el juego y frena Windows Update durante la partida. Solo hay que activarlo si alguien lo apagó.')
    HAGS                 = @('depends', 'Necesario para la generación de fotogramas (DLSS 3 / FSR 3). En otros casos el cambio de FPS suele ser mínimo y algunos juegos o drivers van peor.')
    GameDVR              = @('solid', 'La grabación en segundo plano de Xbox Game Bar consume GPU y disco de forma continua; desactivarla evita esa carga.')
    GamesPriority        = @('none', 'Solo afecta a programas que se registran en la tarea «Games» de MMCSS, y casi ningún juego lo hace. Las pruebas públicas no muestran diferencias.')
    SystemResponsiveness = @('none', 'Controla la reserva de CPU para tareas multimedia registradas en MMCSS (sobre todo audio). Sin diferencias medibles en juegos actuales.')
    PowerThrottling      = @('depends', 'Evita que Windows frene apps en segundo plano (OBS, Discord). Útil al transmitir o en portátiles con plan de ahorro; en escritorio con plan Máximo Rendimiento apenas cambia nada.')
    CoreParking          = @('depends', 'Puede ayudar a los FPS mínimos en algunas CPUs con planes de ahorro. Con el plan Máximo Rendimiento los núcleos ya no se aparcan.')
    BackgroundApps       = @('depends', 'Reduce procesos de apps de la Tienda en segundo plano. Se nota solo en PCs con poca RAM o CPU justa.')
    VisualFX             = @('depends', 'Libera algo de CPU y GPU del escritorio. Solo se nota en equipos muy justos; dentro del juego en pantalla completa no influye.')
    Transparency         = @('depends', 'Ahorra un poco de GPU en el escritorio. Solo tiene sentido en gráficas integradas o muy justas.')
    HVCI                 = @('depends', 'Microsoft y medios técnicos midieron entre 0 y 10 % de diferencia según CPU y juego (más en CPUs antiguas). A cambio reduce la seguridad del kernel: decisión del usuario, nunca automática.')
    DefenderGames        = @('experimental', 'Puede acortar cargas en discos lentos; en SSD la diferencia suele ser pequeña. Reduce la protección de esas carpetas.')
    MouseAccel           = @('solid', 'No sube FPS: hace que el movimiento del mouse sea 1:1 y la puntería constante. Es la recomendación estándar en juegos de puntería.')
    Win32Priority        = @('none', 'Cambia el reparto de tiempo de CPU entre primer y segundo plano. Las pruebas públicas no muestran diferencias en juegos.')
    FSO                  = @('experimental', 'Puede reducir el input lag en algunos juegos DirectX 9/11 antiguos. En DirectX 12 y con la presentación moderna de Windows 11 no aporta y puede dar parpadeos al cambiar de ventana.')
    UsbSuspend           = @('depends', 'Solo ayuda si tu mouse, teclado o auriculares se desconectan o se «duermen». Si no te pasa, no cambia nada.')
    PcieAspm             = @('experimental', 'La latencia al salir del ahorro de energía PCIe es de microsegundos; no hay pruebas de mejora en juegos.')
    TimerRes             = @('experimental', 'Los juegos ya piden su propia resolución de temporizador. Forzarla para todo el sistema puede estabilizar frametimes en algunos equipos y provocar tirones en CPUs de 4 hilos.')
    DynamicTick          = @('none', 'Cambio de arranque muy difundido en guías, sin pruebas reproducibles de mejora en juegos. Puede afectar a BitLocker.')
    KeyboardRepeat       = @('nonperf', 'Comodidad: el teclado repite antes al mantener una tecla. No afecta al input lag del juego.')
    StickyKeys           = @('nonperf', 'Comodidad: evita que la ventana de teclas especiales aparezca en mitad de una partida al pulsar Shift varias veces.')
    InputQueue           = @('harmful', 'Sin beneficio demostrado y con riesgo real de perder movimientos o pulsaciones con mouse de alta frecuencia (4000-8000 Hz).')
    MsiMode              = @('experimental', 'Las gráficas y tarjetas de red modernas ya usan MSI de fábrica. Puede ayudar con dispositivos antiguos que usan interrupciones por línea; sin pruebas generales.')
    Nagle                = @('none', 'Nagle solo afecta a conexiones TCP; la gran mayoría de juegos online usan UDP. Sin efecto en el ping de partida.')
    NetThrottling        = @('none', 'Límite pensado para Windows Vista/7 al reproducir multimedia. Sin efecto medible en Windows 10/11 con conexiones de juego.')
    DeliveryOpt          = @('depends', 'Evita que tu PC suba actualizaciones a otros equipos de internet mientras juegas. Ayuda en conexiones con poca subida.')
    InterruptModeration  = @('experimental', 'Puede bajar unos microsegundos la latencia de red a costa de más carga de CPU; en CPUs de 4 hilos puede bajar FPS.')
    NicPowerSaving       = @('depends', 'Evita microcortes en algunas tarjetas Ethernet con ahorro de energía. Si tu conexión es estable, no cambia nada.')
    MenuDelay            = @('nonperf', 'Comodidad: los menús del escritorio se abren sin espera.')
    StartupDelay         = @('nonperf', 'Comodidad: los programas de inicio arrancan antes al entrar a Windows.')
    Hibernation          = @('nonperf', 'Libera espacio en disco (el archivo de hibernación). Desactiva también el inicio rápido.')
    AutoMaintenance      = @('harmful', 'Evita tareas en mitad de una partida, pero también apaga el TRIM y el mantenimiento automático del SSD. Mejor dejarlo activo.')
    NtfsLastAccess       = @('none', 'Windows ya lo gestiona solo en los discos grandes; diferencia no medible en SSD.')
    Widgets              = @('nonperf', 'Quita los Widgets de la barra de tareas. Ahorro de recursos muy pequeño.')
    Copilot              = @('nonperf', 'Quita Copilot de Windows. Ahorro de recursos muy pequeño.')
    BingSearch           = @('nonperf', 'Búsqueda de Inicio sin resultados web. Privacidad y comodidad.')
    Telemetry            = @('nonperf', 'Privacidad: menos datos enviados a Microsoft. Impacto en FPS no medible.')
    AdsSuggestions       = @('nonperf', 'Privacidad: menos anuncios y apps sugeridas.')
    ActivityHistory      = @('nonperf', 'Privacidad.')
    Recall               = @('nonperf', 'Privacidad (Copilot+ PC).')
    ErrorReporting       = @('nonperf', 'Privacidad: no se envían informes de errores.')
    SvcSysMain           = @('depends', 'Con SSD y RAM de sobra reduce actividad de disco en segundo plano; con disco mecánico empeora los tiempos de carga.')
    SvcSearch            = @('depends', 'Quita la indexación en segundo plano, pero la búsqueda de Windows se vuelve lenta. Mejor la pausa temporal del modo juego.')
    SvcXbox              = @('none', 'Son servicios manuales que no se ejecutan si no los usas: deshabilitarlos no libera recursos y rompe Game Pass.')
    WindowedOpt          = @('depends', 'Microsoft documenta menos latencia en juegos DirectX 10/11 en ventana o ventana sin bordes. En pantalla completa exclusiva o DirectX 12 no cambia nada.')
    EndTask              = @('nonperf', 'Comodidad: cerrar un programa colgado desde la barra de tareas.')
    Location             = @('nonperf', 'Privacidad: las apps no pueden saber dónde estás.')
    SvcPrint             = @('nonperf', 'No mejora el rendimiento; quita la cola de impresión (menos superficie de ataque).')
    SvcMisc              = @('none', 'Servicios manuales que casi nunca se ejecutan: deshabilitarlos no libera recursos medibles.')
}
function Get-ZenEvidence([string]$Id) {
    $e = $script:ZenEvidence[$Id]
    if (-not $e) { return @{ Level = 'experimental'; Note = 'Sin clasificar.'; Label = 'Experimental'; Brush = 'WarnBrush'; Auto = $false } }
    $l = $script:ZenEvidenceLevels[$e[0]]
    return @{ Level = $e[0]; Note = $e[1]; Label = $l.Label; Brush = $l.Brush; Auto = $l.Auto }
}
# «Recomendado» = solo los de evidencia sólida (antes era una lista fija)
foreach ($t in $script:ZenTweaks) { $t.Rec = ((Get-ZenEvidence $t.Id).Level -eq 'solid') }

# ----------------------------------------------------------------------------- motor
function Get-ZenTweak([string]$Id) { $script:ZenTweaks | Where-Object { $_.Id -eq $Id } | Select-Object -First 1 }

function Get-ZenTweakRegistry($t) {
    if ($t.RegFn) { return @(& $t.RegFn) }
    if ($t.Reg) { return @($t.Reg) }
    return @()
}

function Read-ZenBackup {
    $b = Read-ZenJson 'backup.json' @{}
    if (-not ($b.tweaks -is [hashtable])) { $b.tweaks = @{} }
    return $b
}

function Save-ZenBackup($b) { Save-ZenJson 'backup.json' $b }

function Test-ZenTweak($t) {
    if ($t.Test) { return [bool](& $t.Test) }
    $any = $false
    foreach ($r in @(Get-ZenTweakRegistry $t)) {
        if (-not $r) { continue }
        $any = $true
        $cur = Read-ZenReg $r.P $r.N
        if (-not $cur.Exists) { return $false }
        if (-not (Test-ZenValueEqual $cur.Value $r.V)) { return $false }
    }
    foreach ($s in @($t.Services)) {
        if (-not $s) { continue }
        $st = Get-ZenServiceStart $s.N
        if ($null -eq $st) { continue }
        $any = $true
        if ($st -ne 'disabled') { return $false }
    }
    if (-not $any) {
        $b = Read-ZenBackup
        return [bool]($b.tweaks.ContainsKey($t.Id) -and $b.tweaks[$t.Id].applied)
    }
    return $true
}

function Get-ZenTweakState($t) {
    try {
        if ($t.Available) { if (-not (& $t.Available)) { return 'na' } }
        if ($t.Services -and -not $t.Reg -and -not $t.Apply) {
            $installed = @($t.Services | Where-Object { $_ -and (Get-ZenServiceStart $_.N) })
            if ($installed.Count -eq 0) { return 'na' }
        }
        if (Test-ZenTweak $t) { return 'on' }
        return 'off'
    } catch { return 'off' }
}

function Get-ZenAllTweakStates {
    $h = @{}
    foreach ($t in $script:ZenTweaks) { $h[$t.Id] = Get-ZenTweakState $t }
    return $h
}

# ¿Quedó aplicado de verdad? Vuelve a leer lo que se escribió (registro y servicios) y, si el ajuste tiene su
# propia comprobación (powercfg, bcdedit, red…), la usa. Devuelve el motivo si algo no coincide; $null si todo está bien.
function Test-ZenTweakApplied($t) {
    foreach ($r in @(Get-ZenTweakRegistry $t)) {
        if (-not $r) { continue }
        $cur = Read-ZenReg $r.P $r.N
        if (-not $cur.Exists -or -not (Test-ZenValueEqual $cur.Value $r.V)) { return "el valor $($r.N) no quedó como debía (puede que una directiva de Windows o un antivirus lo bloquee)" }
    }
    foreach ($s in @($t.Services)) {
        if (-not $s) { continue }
        $st = Get-ZenServiceStart $s.N
        if ($st -and $st -ne 'disabled') { return "el servicio $($s.N) sigue en modo «$st»" }
    }
    if ($t.Test) { if (-not [bool](& $t.Test)) { return 'Windows no muestra el cambio después de aplicarlo' } }
    return $null
}

# ¿Volvió todo a como estaba? Compara con los valores originales guardados en la copia.
function Test-ZenTweakRestored($Entry, $Tweak) {
    # valores que puso el ajuste (para saber si lo que quedó es «nuestro» o de Windows)
    $applied = @{}
    if ($Tweak) { foreach ($x in @(Get-ZenTweakRegistry $Tweak)) { if ($x) { $applied["$($x.P)|$($x.N)"] = $x.V } } }
    foreach ($r in @($Entry.reg)) {
        if (-not $r) { continue }
        $cur = Read-ZenReg $r.P $r.N
        if ($r.Existed) {
            if (-not $cur.Exists -or -not (Test-ZenValueEqual $cur.Value (ConvertFrom-ZenStoredValue $r.Value $r.Kind))) { return "el valor $($r.N) no volvió a su valor original" }
        } elseif ($cur.Exists) {
            # Windows volvió a crear el valor con uno propio (distinto del que puso MancoLab): el ajuste ya no está aplicado
            $k = "$($r.P)|$($r.N)"
            if ($applied.ContainsKey($k) -and -not (Test-ZenValueEqual $cur.Value $applied[$k])) { continue }
            return "el valor $($r.N) no se pudo borrar (sigue con el valor que puso MancoLab)"
        }
    }
    foreach ($s in @($Entry.svc)) {
        if (-not $s) { continue }
        $st = Get-ZenServiceStart $s.N
        if ($st -and $st -ne $s.Mode) { return "el servicio $($s.N) quedó en «$st» en vez de «$($s.Mode)»" }
    }
    return $null
}

function Invoke-ZenTweakApply($t) {
    try {
        $b = Read-ZenBackup
        $entry = $b.tweaks[$t.Id]
        if (-not $entry) {
            $entry = @{ applied = $false; reg = @(); svc = @(); data = @{} }
            foreach ($r in @(Get-ZenTweakRegistry $t)) {
                if (-not $r) { continue }
                $cur = Read-ZenReg $r.P $r.N
                $existed = $cur.Exists
                $val = $cur.Value
                $kind = $cur.Kind; if (-not $kind) { $kind = $r.T }
                if ($existed -and (Test-ZenValueEqual $cur.Value $r.V) -and $r.ContainsKey('D')) {
                    # Ya estaba aplicado (por otra herramienta): al revertir se usará el valor por defecto de Windows
                    if ($null -eq $r.D) { $existed = $false; $val = $null } else { $val = $r.D; $kind = $r.T }
                }
                if ($val -is [byte[]]) { $val = @($val | ForEach-Object { [int]$_ }) }
                $entry.reg += @{ P = $r.P; N = $r.N; Existed = $existed; Value = $val; Kind = $kind }
            }
            foreach ($s in @($t.Services)) {
                if (-not $s) { continue }
                $st = Get-ZenServiceStart $s.N
                if ($st) {
                    if ($st -eq 'disabled' -and $s.D) { $st = $s.D }
                    $entry.svc += @{ N = $s.N; Mode = $st }
                }
            }
            $b.tweaks[$t.Id] = $entry
            Save-ZenBackup $b   # la copia se guarda ANTES de tocar nada
        }
        if (-not ($entry.data -is [hashtable])) { $entry.data = @{} }

        foreach ($r in @(Get-ZenTweakRegistry $t)) { if ($r) { Write-ZenReg $r.P $r.N $r.V $r.T } }
        foreach ($s in @($t.Services)) { if ($s -and (Get-ZenServiceStart $s.N)) { Set-ZenServiceStart $s.N 'disabled' } }
        if ($t.Apply) { $null = & $t.Apply $entry.data }

        $entry.applied = $true
        $entry.date = (Get-Date).ToString('yyyy-MM-dd HH:mm')
        $entry.name = $t.Name
        $b.tweaks[$t.Id] = $entry
        Save-ZenBackup $b
        # comprobación posterior: la copia queda guardada igual, así que siempre se puede revertir
        $why = Test-ZenTweakApplied $t
        if ($why) {
            Write-ZenLog "Aplicado sin confirmar: $($t.Name) — $why" 'warn'
            return @{ Ok = $false; Error = "Se intentó aplicar, pero $why. Puedes revertirlo sin problema."; Unverified = $true }
        }
        Write-ZenLog "Aplicado: $($t.Name)" 'ok'
        return @{ Ok = $true }
    } catch {
        $msg = $_.Exception.Message
        Write-ZenLog "Error al aplicar '$($t.Name)': $msg" 'error'
        # Deshacer lo que se haya cambiado parcialmente usando la copia de seguridad
        try {
            $b2 = Read-ZenBackup
            if ($b2.tweaks.ContainsKey($t.Id) -and -not $b2.tweaks[$t.Id].applied) {
                [void](Invoke-ZenTweakRevert $t)
                Write-ZenLog "Cambios parciales de '$($t.Name)' deshechos" 'info'
            }
        } catch { }
        return @{ Ok = $false; Error = $msg }
    }
}

function Invoke-ZenTweakRevert($t) {
    try {
        $b = Read-ZenBackup
        $entry = $b.tweaks[$t.Id]
        if ($entry) {
            foreach ($r in @($entry.reg)) {
                if (-not $r) { continue }
                if ($r.Existed) { Write-ZenReg $r.P $r.N (ConvertFrom-ZenStoredValue $r.Value $r.Kind) $r.Kind }
                else { Remove-ZenReg $r.P $r.N }
            }
            foreach ($s in @($entry.svc)) {
                if (-not $s) { continue }
                Set-ZenServiceStart $s.N $s.Mode
                if ($s.Mode -in 'auto', 'delayed') { Start-Service -Name $s.N -ErrorAction SilentlyContinue }
            }
            $data = $entry.data; if (-not ($data -is [hashtable])) { $data = @{} }
            if ($t.Revert) { $null = & $t.Revert $data }
            # comprobación posterior: si algo no volvió, se conserva la copia para poder reintentarlo
            $why = Test-ZenTweakRestored $entry $t
            # segunda comprobación a los 2–3 s: Windows a veces reescribe sus valores justo después
            if ($why -and -not $script:ZenNoRecheck) { Start-Sleep -Milliseconds 2500; $why = Test-ZenTweakRestored $entry $t }
            if ($why) {
                Write-ZenLog "Revertido sin confirmar: $($t.Name) — $why" 'warn'
                return @{ Ok = $false; Error = "No se pudo dejar como estaba: $why. La copia original se conserva para reintentarlo." }
            }
            [void]$b.tweaks.Remove($t.Id)
            Save-ZenBackup $b
        } else {
            foreach ($r in @(Get-ZenTweakRegistry $t)) {
                if (-not $r -or -not $r.ContainsKey('D')) { continue }
                if ($null -eq $r.D) { Remove-ZenReg $r.P $r.N } else { Write-ZenReg $r.P $r.N $r.D $r.T }
            }
            foreach ($s in @($t.Services)) {
                if ($s -and $s.D -and (Get-ZenServiceStart $s.N)) { Set-ZenServiceStart $s.N $s.D }
            }
            if ($t.Revert) { $null = & $t.Revert @{} }
        }
        Write-ZenLog "Revertido: $($t.Name)" 'info'
        return @{ Ok = $true }
    } catch {
        Write-ZenLog "Error al revertir '$($t.Name)': $($_.Exception.Message)" 'error'
        return @{ Ok = $false; Error = $_.Exception.Message }
    }
}

function New-ZenRestorePoint([switch]$Enable) {
    $key = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\SystemRestore'
    $old = Read-ZenReg $key 'SystemRestorePointCreationFrequency'
    try {
        if ($Enable) { Enable-ComputerRestore -Drive "$env:SystemDrive\" -ErrorAction Stop }
        Write-ZenReg $key 'SystemRestorePointCreationFrequency' 0 'DWord'
        Checkpoint-Computer -Description ("MancoLab " + (Get-Date -Format 'yyyy-MM-dd HH:mm')) -RestorePointType MODIFY_SETTINGS -ErrorAction Stop
        Write-ZenLog 'Punto de restauración creado' 'ok'
        return @{ Ok = $true }
    } catch {
        $msg = $_.Exception.Message
        Write-ZenLog "No se pudo crear el punto de restauración: $msg" 'warn'
        return @{ Ok = $false; Error = $msg; Disabled = [bool]($msg -match 'deshabilit|disabled|desactiv|no est. habilitad|0x80042306|cannot be started|no se puede iniciar') }
    } finally {
        if ($old.Exists) { Write-ZenReg $key 'SystemRestorePointCreationFrequency' $old.Value 'DWord' }
        else { Remove-ZenReg $key 'SystemRestorePointCreationFrequency' }
    }
}

function Invoke-ZenTweakBatch([string[]]$Ids, [bool]$Apply, [bool]$RestorePoint) {
    $items = New-Object System.Collections.ArrayList
    $tweaks = @($Ids | ForEach-Object { Get-ZenTweak $_ } | Where-Object { $_ } | Sort-Object { $_.Order })
    $total = $tweaks.Count + [int]$RestorePoint
    $rp = $null
    $i = 0
    if ($RestorePoint) {
        $ZenSync.Progress = @{ Step = 'Creando punto de restauración…'; Index = 0; Total = $total; Items = @() }
        $rp = New-ZenRestorePoint
        [void]$items.Add(@{ Name = 'Punto de restauración del sistema'; Ok = $rp.Ok; Error = $rp.Error })
        $i++
    }
    $reboot = $false
    foreach ($t in $tweaks) {
        $ZenSync.Progress = @{ Step = $t.Name; Index = $i; Total = $total; Items = @($items) }
        $r = if ($Apply) { Invoke-ZenTweakApply $t } else { Invoke-ZenTweakRevert $t }
        if ($r.Ok -and $t.Reboot) { $reboot = $true }
        [void]$items.Add(@{ Name = $t.Name; Ok = $r.Ok; Error = $r.Error; Id = $t.Id })
        $i++
    }
    $ZenSync.Progress = @{ Step = 'Verificando el estado de los ajustes…'; Index = $total; Total = $total; Items = @($items) }
    $states = Get-ZenAllTweakStates
    return @{ Items = @($items); States = $states; Reboot = $reboot; RestorePoint = $rp }
}

# ============================================================================= motor de optimización (Etapa 6)
# El motor informa y recomienda; el usuario decide. Ningún ajuste compatible se oculta por tener poco impacto.

# Nivel de riesgo: 1 bajo · 2 moderado · 3 avanzado (con confirmación) · 4 bloqueado (incompatible o peligroso).
# Hoy ningún ajuste está bloqueado: todos son reversibles y los incompatibles ya aparecen como «No disponible».
$script:ZenBlocked = @{}
$script:ZenLevelNames = @{ 1 = 'Nivel 1 · bajo riesgo'; 2 = 'Nivel 2 · riesgo moderado'; 3 = 'Nivel 3 · avanzado'; 4 = 'Nivel 4 · bloqueado' }
function Get-ZenTweakLevel($t) {
    if ($script:ZenBlocked.ContainsKey([string]$t.Id)) { return 4 }
    switch ([string]$t.Risk) { 'Seguro' { return 1 } 'Moderado' { return 2 } default { return 3 } }
}

# Impacto potencial según la evidencia (no se promete ningún porcentaje de FPS)
$script:ZenImpactNames = [ordered]@{ alto = 'Impacto potencial alto'; medio = 'Impacto potencial medio'; bajo = 'Impacto potencial bajo'; nodemo = 'Impacto no demostrado'; funcional = 'Beneficio funcional o de comodidad' }
function Get-ZenTweakImpact($t) {
    switch ((Get-ZenEvidence $t.Id).Level) {
        'solid' { if ($t.Impact -eq 'Alto') { return 'alto' } else { return 'medio' } }
        'depends' { if ($t.Impact -eq 'Alto') { return 'medio' } else { return 'bajo' } }
        'nonperf' { return 'funcional' }
        default { return 'nodemo' }
    }
}

# Qué tipo de beneficio se espera (no todos los ajustes son de FPS)
function Get-ZenTweakBenefit($t) {
    if ((Get-ZenEvidence $t.Id).Level -eq 'nonperf') { return 'Comodidad o privacidad (sin efecto demostrado en FPS)' }
    switch ([string]$t.Cat) {
        'fps' { 'Más FPS o menos tirones, según tu PC' }
        'latency' { 'Menor latencia entre tus acciones y la pantalla' }
        'network' { 'Conexión más estable' }
        'windows' { 'Windows más ligero y con menos carga visual' }
        'privacy' { 'Menos actividad en segundo plano' }
        'services' { 'Menos actividad en segundo plano' }
        default { 'Menos consumo de recursos' }
    }
}

# Plan de un modo. balanced: lo que tiene evidencia y conviene a este PC. max: todo lo compatible
# (los avanzados y los desaconsejados vienen desmarcados, con su motivo, pero se pueden marcar).
# Devuelve @( @{ Id; Checked; Why } ) solo con ajustes que hoy están sin aplicar.
function Get-ZenModePlan([string]$Mode, $States, [int]$Threads = 8, $Smart = $null) {
    $items = @()
    foreach ($t in $script:ZenTweaks) {
        if ([string]$States[$t.Id] -ne 'off') { continue }
        $lvl = Get-ZenTweakLevel $t; if ($lvl -ge 4) { continue }
        $ev = Get-ZenEvidence $t.Id
        $weak = ($t.CpuCaution -and $Threads -le 4)
        if ($Mode -eq 'balanced') {
            $use = ($ev.Auto -and $lvl -le 2 -and -not $weak)
            $why = $ev.Note
            if ($Smart) { $si = @($Smart | Where-Object { $_.Id -eq $t.Id }) | Select-Object -First 1; if ($si) { $use = [bool]$si.Use; if ($si.Why) { $why = $si.Why } } }
            if ($use) { $items += @{ Id = $t.Id; Checked = $true; Why = $why } }
        } else {
            $why = $(if ($weak) { 'Desmarcado: en procesadores de 4 hilos suele provocar tirones.' }
                elseif ($ev.Level -eq 'harmful') { "Desmarcado: $($ev.Note)" }
                elseif ($lvl -ge 3) { 'Desmarcado: ajuste avanzado. Márcalo solo si entiendes lo que cambia.' }
                else { $ev.Note })
            $items += @{ Id = $t.Id; Checked = (-not $weak -and $ev.Level -ne 'harmful' -and $lvl -le 2); Why = $why }
        }
    }
    return $items
}

# Resumen antes de aplicar: cuántos, de qué riesgo, qué categorías, qué se pierde y qué se gana
function Get-ZenPlanSummary([string[]]$Ids) {
    $ts = @($Ids | ForEach-Object { Get-ZenTweak $_ } | Where-Object { $_ })
    $s = @{ Count = $ts.Count; L1 = 0; L2 = 0; L3 = 0; Reboot = 0; Cats = @(); Lose = @(); Gain = @() }
    foreach ($t in $ts) {
        switch (Get-ZenTweakLevel $t) { 1 { $s.L1++ } 2 { $s.L2++ } default { $s.L3++ } }
        if ($t.Reboot) { $s.Reboot++ }
        $c = $script:ZenCategories[[string]$t.Cat].Title; if ($c -and $s.Cats -notcontains $c) { $s.Cats += $c }
        $b = Get-ZenTweakBenefit $t; if ($s.Gain -notcontains $b) { $s.Gain += $b }
        $d = $script:ZenTweakDetails[$t.Id]; if ($d -and $d.Risk -and (Get-ZenTweakLevel $t) -ge 2) { $s.Lose += "$($t.Name): $($d.Risk)" }
    }
    return $s
}
