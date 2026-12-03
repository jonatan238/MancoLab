# =============================================================================
#  MancoLab - Inteligencia de rendimiento (sin interfaz: se usa también en segundo plano)
#
#   · Modo juego automático: prioridad, núcleos aparte para apps de fondo y pausa de
#     servicios pesados mientras juegas; todo se restaura al cerrar el juego.
#   · Culpables de los tirones, comprobaciones extra del diagnóstico (TRIM, antivirus,
#     USB, juegos en disco mecánico, software del fabricante, latencia de drivers).
#   · Estimador de FPS, recomendación de mejora de hardware, sensibilidad entre juegos,
#     guía del panel de la GPU y «optimizar solo lo que sirve en tu PC».
# =============================================================================

# ============================================================================= modo juego automático
# Apps de fondo que se pueden bajar de prioridad (y mandar a núcleos aparte) mientras juegas
$script:ZenBgApps = @{
    chrome = 'Google Chrome'; msedge = 'Microsoft Edge'; firefox = 'Firefox'; opera = 'Opera'; brave = 'Brave'; vivaldi = 'Vivaldi'
    Discord = 'Discord'; Spotify = 'Spotify'; steamwebhelper = 'Steam (navegador)'; EpicWebHelper = 'Epic (navegador)'
    Teams = 'Teams'; 'ms-teams' = 'Teams'; Slack = 'Slack'; WhatsApp = 'WhatsApp'; Telegram = 'Telegram'
    wallpaper32 = 'Wallpaper Engine'; wallpaper64 = 'Wallpaper Engine'; GoogleDriveFS = 'Google Drive'; Dropbox = 'Dropbox'
    Code = 'Visual Studio Code'; 'Creative Cloud' = 'Adobe Creative Cloud'; PhoneExperienceHost = 'Vincular al teléfono'
}
# Descargas y sincronización: prioridad mínima (siguen funcionando, pero sin robar al juego)
$script:ZenDownloaders = @{ steam = 'Steam'; EpicGamesLauncher = 'Epic Games'; OneDrive = 'OneDrive'; 'Battle.net' = 'Battle.net'; EADesktop = 'EA app'; upc = 'Ubisoft Connect'; GalaxyClient = 'GOG Galaxy'; RiotClientServices = 'Riot Client' }
# Servicios que se pausan durante la partida y se vuelven a iniciar al terminar
$script:ZenPauseServices = @(
    @{ N = 'wuauserv'; Name = 'Windows Update' }
    @{ N = 'BITS'; Name = 'Transferencia inteligente en segundo plano' }
    @{ N = 'DoSvc'; Name = 'Optimización de distribución' }
    @{ N = 'WSearch'; Name = 'Indexador de búsqueda' }
)

function Get-ZenBgMask([int]$Threads) {
    $n = $(if ($Threads -le 4) { 1 } elseif ($Threads -le 8) { 2 } else { [math]::Max([double]2, [math]::Floor($Threads / 4)) })
    $mask = [long]0
    for ($i = $Threads - $n; $i -lt $Threads; $i++) { $mask = $mask -bor ([long]1 -shl $i) }
    return @{ Mask = $mask; Cores = $n }
}

# Aplica el modo juego. $Opt = @{ Priority; Affinity; Pause }. Devuelve lo necesario para deshacerlo.
function Start-ZenGameMode([int]$GamePid, $Opt) {
    $st = @{ Prio = @(); Aff = @(); Svc = @(); Game = $null; Notes = @() }
    $threads = [Environment]::ProcessorCount
    $bg = Get-ZenBgMask $threads
    if ($Opt.Priority -and $GamePid) {
        try {
            $gp = Get-Process -Id $GamePid -ErrorAction Stop
            $old = [string]$gp.PriorityClass
            if ($old -in 'Normal', 'BelowNormal') { $gp.PriorityClass = 'High'; $st.Game = @{ Pid = $GamePid; Name = $gp.ProcessName; Old = $old }; $st.Notes += 'juego en prioridad alta' }
        } catch { }
    }
    $lowered = 0; $moved = 0
    foreach ($p in @(Get-Process -ErrorAction SilentlyContinue)) {
        if ($p.Id -eq $GamePid -or $p.Id -eq $PID) { continue }
        $isBg = $script:ZenBgApps.ContainsKey($p.ProcessName)
        $isDl = $script:ZenDownloaders.ContainsKey($p.ProcessName)
        if (-not $isBg -and -not $isDl) { continue }
        if ($Opt.Priority) {
            try {
                $old = [string]$p.PriorityClass
                $new = $(if ($isDl) { 'Idle' } else { 'BelowNormal' })
                if ($old -eq 'Normal' -or ($old -eq 'BelowNormal' -and $new -eq 'Idle')) {
                    $p.PriorityClass = $new; $st.Prio += @{ Pid = $p.Id; Name = $p.ProcessName; Old = $old }; $lowered++
                }
            } catch { }
        }
        if ($Opt.Affinity -and $isBg -and $threads -ge 4) {
            try {
                $old = [long]$p.ProcessorAffinity
                if ($old -ne $bg.Mask) { $p.ProcessorAffinity = [IntPtr]$bg.Mask; $st.Aff += @{ Pid = $p.Id; Name = $p.ProcessName; Old = $old }; $moved++ }
            } catch { }
        }
    }
    if ($lowered) { $st.Notes += "$lowered app(s) de fondo con menos prioridad" }
    if ($moved) { $st.Notes += "$moved app(s) en $(if ($bg.Cores -eq 1) { 'el último núcleo' } else { "los últimos $($bg.Cores) núcleos" })" }
    if ($Opt.Pause) {
        foreach ($s in $script:ZenPauseServices) {
            try {
                $svc = Get-Service -Name $s.N -ErrorAction Stop
                if ($svc.Status -eq 'Running' -and [string]$svc.StartType -ne 'Disabled') {
                    Stop-Service -Name $s.N -Force -ErrorAction Stop -WarningAction SilentlyContinue
                    $st.Svc += $s.N
                }
            } catch { }
        }
        if ($st.Svc.Count) { $st.Notes += "$($st.Svc.Count) servicios en pausa" }
    }
    Write-ZenLog ("Modo juego: " + $(if ($st.Notes.Count) { $st.Notes -join ', ' } else { 'nada que cambiar' })) 'info'
    return $st
}

# Deshace el modo juego (también sirve si MancoLab se cerró en mitad de una partida)
function Stop-ZenGameMode($St) {
    if (-not $St) { return }
    foreach ($x in @($St.Prio)) {
        if (-not $x) { continue }
        try { $p = Get-Process -Id $x.Pid -ErrorAction Stop; if ($p.ProcessName -eq $x.Name) { $p.PriorityClass = $x.Old } } catch { }
    }
    foreach ($x in @($St.Aff)) {
        if (-not $x) { continue }
        try { $p = Get-Process -Id $x.Pid -ErrorAction Stop; if ($p.ProcessName -eq $x.Name) { $p.ProcessorAffinity = [IntPtr][long]$x.Old } } catch { }
    }
    if ($St.Game) { try { $p = Get-Process -Id $St.Game.Pid -ErrorAction Stop; if ($p.ProcessName -eq $St.Game.Name) { $p.PriorityClass = $St.Game.Old } } catch { } }
    foreach ($n in @($St.Svc)) { if ($n) { try { Start-Service -Name $n -ErrorAction SilentlyContinue -WarningAction SilentlyContinue } catch { } } }
    Write-ZenLog 'Modo juego: prioridades, núcleos y servicios restaurados' 'info'
}

# ============================================================================= memoria (2.7)
# La memoria «disponible» incluye la caché en espera (standby): Windows la reutiliza al instante.
# Vaciarla casi nunca ayuda y obliga a volver a leer del disco lo que ya tenía en caché.
# Solo tiene sentido en el caso conocido de «memoria libre agotada con mucha caché en espera y
# lecturas del disco»; si falta memoria de verdad, lo correcto es diagnosticarlo, no purgar.
function Get-ZenMemoryState {
    $r = @{ Ok = $false }
    try {
        $m = Get-CimInstance Win32_PerfFormattedData_PerfOS_Memory -ErrorAction Stop
        $os = Get-CimInstance Win32_OperatingSystem -ErrorAction Stop
        $r.Total = [double]$os.TotalVisibleMemorySize * 1KB
        $r.Available = [double]$m.AvailableBytes
        $r.Free = [double]$m.FreeAndZeroPageListBytes
        $r.Standby = [double]$m.StandbyCacheNormalPriorityBytes + [double]$m.StandbyCacheReserveBytes + [double]$m.StandbyCacheCoreBytes
        $r.Modified = [double]$m.ModifiedPageListBytes
        $r.Committed = [double]$m.CommittedBytes; $r.CommitLimit = [double]$m.CommitLimit
        $r.HardFaults = [double]$m.PagesInputPersec      # páginas leídas del disco por segundo
        $top = Get-Process -ErrorAction SilentlyContinue | Sort-Object PrivateMemorySize64 -Descending | Select-Object -First 3
        $r.Top = @($top | ForEach-Object { @{ Name = $_.ProcessName; Bytes = [double]$_.PrivateMemorySize64 } })
        $r.Ok = $true
    } catch { }
    return $r
}

function Get-ZenMemoryVerdict($S) {
    if (-not $S -or -not $S.Ok) { return @{ Kind = 'unknown'; Purge = $false; Title = 'Sin datos de memoria'; Text = 'Windows no entregó los contadores de memoria.' } }
    $gb = { param($b) '{0:N1} GB' -f ($b / 1GB) }
    $availPct = $S.Available / [math]::Max([double]1, $S.Total)
    $commitPct = $S.Committed / [math]::Max([double]1, $S.CommitLimit)
    $freeLow = ($S.Free -lt [math]::Max(256MB, $S.Total * 0.02))
    $evid = "Disponible $(& $gb $S.Available) de $(& $gb $S.Total) (caché en espera $(& $gb $S.Standby), libre $(& $gb $S.Free)) · memoria comprometida $([int]($commitPct * 100)) % · lecturas del disco $([int]$S.HardFaults) páginas/s."
    $tops = (@($S.Top) | ForEach-Object { "$($_.Name) ($(& $gb $_.Bytes))" }) -join ', '
    if ($availPct -lt 0.10 -and ($S.HardFaults -gt 300 -or $commitPct -gt 0.90)) {
        return @{ Kind = 'pressure'; Purge = $false; Title = 'Presión de memoria real'
            Text = "Te falta memoria: Windows está usando el disco como RAM. Vaciar la caché no ayuda porque casi no queda. Cierra programas que no uses (los que más ocupan: $tops) o considera ampliar la RAM."; Evidence = $evid }
    }
    if ($freeLow -and $S.Standby -gt 2GB -and $S.HardFaults -gt 300) {
        return @{ Kind = 'standby'; Purge = $true; Title = 'Caché en espera que no se libera'
            Text = 'La memoria libre está agotada mientras la caché en espera ocupa mucho y hay lecturas del disco: es el caso concreto en que liberar la caché puede reducir tirones.'; Evidence = $evid }
    }
    return @{ Kind = 'ok'; Purge = $false; Title = 'La memoria está bien'
        Text = 'Hay memoria disponible de sobra para Windows. La caché en espera no es memoria perdida: Windows la reutiliza al instante. Vaciarla ahora haría que vuelva a leer del disco datos que ya tenía.'; Evidence = $evid }
}

# ============================================================================= tirones: ¿quién fue?
$script:ZenCulpritNames = @{
    TiWorker = 'Windows Update (instalando)'; TrustedInstaller = 'Windows Update (instalando)'; MoUsoCoreWorker = 'Windows Update'; wuauclt = 'Windows Update'; usocoreworker = 'Windows Update'
    MsMpEng = 'el antivirus de Windows (Defender) analizando'; MpDefenderCoreService = 'el antivirus de Windows'; SearchIndexer = 'el indexador de búsqueda de Windows'; SearchProtocolHost = 'el indexador de búsqueda'
    OneDrive = 'OneDrive sincronizando'; steam = 'Steam (descarga o actualización)'; steamwebhelper = 'Steam (navegador interno)'; EpicGamesLauncher = 'Epic Games (descarga)'
    chrome = 'Google Chrome'; msedge = 'Microsoft Edge'; firefox = 'Firefox'; opera = 'Opera'; brave = 'Brave'; Discord = 'Discord'; obs64 = 'OBS'; Spotify = 'Spotify'
    System = 'drivers del sistema (proceso System)'; dwm = 'el escritorio de Windows (dwm)'; audiodg = 'el audio de Windows'; 'Memory Compression' = 'la compresión de memoria (RAM llena)'
    wallpaper32 = 'Wallpaper Engine'; wallpaper64 = 'Wallpaper Engine'; CompatTelRunner = 'la telemetría de Windows'; svchost = 'un servicio de Windows (svchost)'
}

function Get-ZenCulprit($Procs, [int]$GamePid, [string]$GameProc) {
    $cand = @($Procs | Where-Object { $_.Pid -ne $GamePid -and $_.Pid -ne 0 -and $_.Name -ne 'Idle' -and $_.Name -ne $GameProc -and $_.Name -notmatch '^(MancoLab|powershell|pwsh)$' })
    $cpu = $cand | Sort-Object Cpu -Descending | Select-Object -First 1
    $io = $cand | Sort-Object Io -Descending | Select-Object -First 1
    if ($io -and $io.Io -gt 15MB) {
        $n = $(if ($script:ZenCulpritNames.ContainsKey($io.Name)) { $script:ZenCulpritNames[$io.Name] } else { $io.Name })
        return @{ Text = "$n usaba el disco ($('{0:N0}' -f ($io.Io / 1MB)) MB/s)"; Name = $io.Name; Kind = 'disk' }
    }
    if ($cpu -and $cpu.Cpu -gt 6) {
        $n = $(if ($script:ZenCulpritNames.ContainsKey($cpu.Name)) { $script:ZenCulpritNames[$cpu.Name] } else { $cpu.Name })
        return @{ Text = "$n usaba el $('{0:N0}' -f $cpu.Cpu) % de la CPU"; Name = $cpu.Name; Kind = 'cpu' }
    }
    return @{ Text = 'sin culpable externo: probablemente el propio juego (carga de mapa, shaders o recolector de memoria)'; Name = ''; Kind = 'game' }
}

# ============================================================================= GPU: ¿baja su velocidad? (solo NVIDIA, vía nvidia-smi)
function Get-ZenGpuThrottle {
    $smi = Get-ZenNvidiaSmi
    if (-not $smi) { return $null }
    foreach ($field in 'clocks_event_reasons.active', 'clocks_throttle_reasons.active') {
        try {
            $line = (& $smi "--query-gpu=$field,clocks.sm,clocks.max.sm,power.draw,power.limit,temperature.gpu,utilization.gpu" --format=csv,noheader,nounits 2>$null | Select-Object -First 1)
            if (-not $line -or $line -match 'Field .* is not a valid') { continue }
            $v = @($line -split ',' | ForEach-Object { $_.Trim() })
            if ($v.Count -lt 7 -or $v[0] -notmatch '^0x') { continue }
            $ci = [Globalization.CultureInfo]::InvariantCulture
            $mask = [Convert]::ToInt64($v[0], 16)
            $num = { param($s) if ($s -match '^[\d.]+$') { [double]::Parse($s, $ci) } else { $null } }
            $r = @{ Mask = $mask; Clock = (& $num $v[1]); MaxClock = (& $num $v[2]); Power = (& $num $v[3]); PowerLimit = (& $num $v[4]); Temp = (& $num $v[5]); Load = (& $num $v[6]); Reasons = @() ; Kind = '' }
            if ($mask -band 0x60) { $r.Reasons += 'temperatura'; $r.Kind = 'thermal' }
            if ($mask -band 0x80) { $r.Reasons += 'freno de energía de la fuente'; if (-not $r.Kind) { $r.Kind = 'power' } }
            if ($mask -band 0x4) { $r.Reasons += 'límite de consumo'; if (-not $r.Kind) { $r.Kind = 'power' } }
            if ($mask -band 0x8) { $r.Reasons += 'protección del hardware'; if (-not $r.Kind) { $r.Kind = 'hw' } }
            return $r
        } catch { }
    }
    return $null
}

# ============================================================================= comprobaciones extra del diagnóstico
function Get-ZenAntivirusList {
    $res = @()
    try {
        foreach ($a in Get-CimInstance -Namespace 'root/SecurityCenter2' -ClassName AntiVirusProduct -ErrorAction Stop) {
            $state = [int]$a.productState
            $on = ((($state -shr 8) -band 0xFF) -band 0x10) -ne 0
            $res += @{ Name = [string]$a.displayName; On = $on; Defender = ([string]$a.displayName -match 'Defender|Windows') }
        }
    } catch { }
    return $res
}

function Get-ZenTrimEnabled {
    # NTFS: DisableDeleteNotification = 0 significa TRIM activo
    $r = Read-ZenReg 'HKLM:\SYSTEM\CurrentControlSet\Control\FileSystem' 'DisableDeleteNotification'
    if (-not $r.Exists) { return $true }
    return ([int]$r.Value -eq 0)
}

# Letra de unidad -> tipo de disco (SSD / HDD)
function Get-ZenDriveMedia {
    $map = @{}
    try {
        $phys = @{}
        foreach ($d in Get-PhysicalDisk -ErrorAction Stop) {
            $m = [string]$d.MediaType
            if ([string]$d.BusType -eq 'NVMe') { $m = 'SSD' }
            $phys[[string]$d.DeviceId] = @{ Media = $m; Name = $d.FriendlyName }
        }
        foreach ($p in Get-Partition -ErrorAction Stop) {
            if (-not $p.DriveLetter -or $p.DriveLetter -eq [char]0) { continue }
            $x = $phys[[string]$p.DiskNumber]
            if ($x) { $map["$($p.DriveLetter):"] = $x }
        }
    } catch { }
    return $map
}

# Mouse y teclados conectados a través de un hub USB externo (no directo a la placa)
function Get-ZenInputUsb {
    $res = @()
    try {
        $devs = @(Get-PnpDevice -PresentOnly -ErrorAction Stop | Where-Object { $_.Class -in 'Mouse', 'Keyboard' -and $_.InstanceId -like 'HID\*' })
        foreach ($d in $devs | Select-Object -First 8) {
            $chain = @(); $id = $d.InstanceId; $hub = $null; $usbName = $null
            for ($i = 0; $i -lt 8 -and $id; $i++) {
                $par = $null
                try { $par = [string](Get-PnpDeviceProperty -InstanceId $id -KeyName 'DEVPKEY_Device_Parent' -ErrorAction Stop).Data } catch { }
                if (-not $par) { break }
                $pd = $null; try { $pd = Get-PnpDevice -InstanceId $par -ErrorAction Stop } catch { }
                if ($par -like 'USB\ROOT_HUB*') { break }
                if ($pd -and $par -like 'USB\VID_*') {
                    if ([string]$pd.FriendlyName -match 'hub' -and [string]$pd.Class -eq 'USB') { $hub = $pd.FriendlyName }
                    elseif (-not $usbName -and [string]$pd.FriendlyName -notmatch 'Compuesto|Composite') { $usbName = $pd.FriendlyName }
                }
                $id = $par
            }
            if ($d.InstanceId -notmatch 'VID_') { } # Bluetooth / PS2 / virtuales
            $res += @{ Name = [string]$d.FriendlyName; Kind = [string]$d.Class; Hub = $hub; Usb = $usbName }
        }
    } catch { }
    return $res
}

# Muestra rápida de tiempo de interrupciones (sin permisos ni drivers): señal de drivers problemáticos
function Get-ZenInterruptLoad {
    $dpc = @(); $isr = @()
    try {
        for ($i = 0; $i -lt 3; $i++) {
            $p = Get-CimInstance -ClassName Win32_PerfFormattedData_PerfOS_Processor -Filter "Name='_Total'" -ErrorAction Stop
            $dpc += [double]$p.PercentDPCTime; $isr += [double]$p.PercentInterruptTime
            Start-Sleep -Milliseconds 400
        }
    } catch { return $null }
    return @{ Dpc = ($dpc | Measure-Object -Average).Average; Isr = ($isr | Measure-Object -Average).Average }
}

function Get-ZenExtraChecks([object[]]$GamePaths) {
    $r = @{ Trim = $null; Av = @(); Usb = @(); Media = @{}; Games = @(); Irq = $null; Bloat = @() }
    try { $r.Trim = Get-ZenTrimEnabled } catch { }
    $r.Av = @(Get-ZenAntivirusList)
    $r.Media = Get-ZenDriveMedia
    foreach ($g in @($GamePaths)) {
        if (-not $g -or -not $g.Path) { continue }
        $root = [IO.Path]::GetPathRoot([string]$g.Path).TrimEnd('\')
        $m = $r.Media[$root.ToUpper()]
        $r.Games += @{ Name = $g.Name; Drive = $root.ToUpper(); Media = $(if ($m) { $m.Media } else { '' }); Source = $g.Source }
    }
    $r.Usb = @(Get-ZenInputUsb)
    $r.Irq = Get-ZenInterruptLoad
    try { $r.Bloat = @(Find-ZenBloat (Get-ZenInstalledPrograms)) } catch { }
    return $r
}

# ============================================================================= latencia de drivers (DPC)
$script:ZenDriverNames = @{
    'nvlddmkm.sys' = 'Driver de la gráfica NVIDIA'; 'amdkmdag.sys' = 'Driver de la gráfica AMD'; 'atikmdag.sys' = 'Driver de la gráfica AMD'; 'igdkmd64.sys' = 'Driver de gráficos Intel'; 'igdkmdn64.sys' = 'Driver de gráficos Intel'
    'dxgkrnl.sys' = 'Núcleo de gráficos de Windows (DirectX)'; 'ndis.sys' = 'Red (Windows NDIS)'; 'tcpip.sys' = 'Red TCP/IP de Windows'; 'wdf01000.sys' = 'Marco de drivers de Windows (varios dispositivos)'
    'acpi.sys' = 'Energía ACPI de la placa base'; 'storport.sys' = 'Controlador de discos'; 'stornvme.sys' = 'SSD NVMe (driver de Windows)'; 'storahci.sys' = 'Discos SATA (AHCI)'; 'iastora.sys' = 'Discos Intel RST'; 'iastorac.sys' = 'Discos Intel RST'
    'usbxhci.sys' = 'Controlador USB 3'; 'usbport.sys' = 'Controlador USB'; 'hdaudbus.sys' = 'Audio de alta definición (bus)'; 'portcls.sys' = 'Audio de Windows'; 'rtkvhd64.sys' = 'Audio Realtek'
    'rt640x64.sys' = 'Red Ethernet Realtek'; 'rt68cx21x64.sys' = 'Red Ethernet Realtek'; 'e1d68x64.sys' = 'Red Ethernet Intel'; 'e1i68x64.sys' = 'Red Ethernet Intel'; 'e2f68.sys' = 'Red Ethernet Intel'
    'netwtw10.sys' = 'Wi-Fi Intel'; 'netwtw12.sys' = 'Wi-Fi Intel'; 'netwtw14.sys' = 'Wi-Fi Intel'; 'netwtw08.sys' = 'Wi-Fi Intel'; 'netwtw06.sys' = 'Wi-Fi Intel'; 'qcamain10x64.sys' = 'Wi-Fi Qualcomm / Killer'; 'athw10x.sys' = 'Wi-Fi Atheros'
    'ntoskrnl.exe' = 'Núcleo de Windows'; 'hal.dll' = 'Núcleo de Windows (HAL)'; 'nvvad64v.sys' = 'Audio virtual NVIDIA'; 'nvhda64v.sys' = 'Audio HDMI NVIDIA'; 'bthport.sys' = 'Bluetooth'; 'btfilter.sys' = 'Bluetooth'
    'i8042prt.sys' = 'Teclado / touchpad del portátil'; 'kbdclass.sys' = 'Teclado'; 'mouclass.sys' = 'Mouse'; 'hidclass.sys' = 'Dispositivos USB de entrada'
}

function Get-ZenDriverFriendly([string]$File) {
    $k = $File.ToLower()
    if ($script:ZenDriverNames.ContainsKey($k)) { return $script:ZenDriverNames[$k] }
    if ($k -match '^netwtw') { return 'Wi-Fi Intel' }
    if ($k -match '^rt.*\.sys$') { return 'Dispositivo Realtek (red o audio)' }
    if ($k -match 'vmm|vbox|vmware') { return 'Virtualización' }
    return ''
}

function Invoke-ZenDpcMeasure([int]$Seconds = 10) {
    $list = [MancoLab.Dpc]::Measure($Seconds)
    if ($null -eq $list) { return @{ Ok = $false; Error = [MancoLab.Dpc]::LastError } }
    $rows = @()
    foreach ($d in @($list) | Select-Object -First 12) {
        $max = [math]::Max($d.MaxUs, $d.IsrMaxUs)
        $rows += @{ File = $d.File; Friendly = (Get-ZenDriverFriendly $d.File); MaxUs = [math]::Round($max, 0); Count = $d.Count + $d.IsrCount; TotalMs = [math]::Round($d.TotalUs / 1000, 1) }
    }
    $worst = $(if ($rows.Count) { $rows[0].MaxUs } else { 0 })
    return @{ Ok = $true; Rows = $rows; Worst = $worst; Events = [MancoLab.Dpc]::Events; Seconds = $Seconds; Date = (Get-Date).ToString('s'); Error = [MancoLab.Dpc]::LastError }
}

# ============================================================================= software del fabricante y extras
# Verdict: remove = se puede quitar sin problemas · depends = útil para algunos · keep = mejor dejarlo
$script:ZenBloatDb = @(
    @{ M = 'McAfee'; Name = 'McAfee'; V = 'remove'; Why = 'Antivirus de prueba que viene con el equipo. Consume bastante y Windows Defender ya te protege. Si lo pagaste y lo usas, déjalo.' }
    @{ M = 'Norton|Symantec'; Name = 'Norton'; V = 'remove'; Why = 'Antivirus de prueba preinstalado. Pesado en segundo plano; Defender ya te protege.' }
    @{ M = 'WildTangent'; Name = 'WildTangent Games'; V = 'remove'; Why = 'Juegos de publicidad preinstalados. No sirven para nada más.' }
    @{ M = 'Booking\.com|Booking Promo'; Name = 'Booking.com'; V = 'remove'; Why = 'Acceso directo publicitario.' }
    @{ M = 'ExpressVPN|Dropbox Promotion|Amazon Alexa'; Name = 'Apps de promoción'; V = 'remove'; Why = 'Instaladas por el fabricante para promocionar servicios.' }
    @{ M = 'HP Wolf Security|HP Sure Click|HP Security Update'; Name = 'HP Wolf Security'; V = 'depends'; Why = 'Seguridad extra de HP. Pesa bastante; en un PC para jugar con Defender suele sobrar. En equipos de trabajo, consulta antes.' }
    @{ M = 'HP Support Assistant|HP Documentation|HP JumpStart|HP Connection Optimizer'; Name = 'Utilidades de HP'; V = 'depends'; Why = 'Avisan de drivers y garantía. Puedes quitarlas y bajar los drivers desde la web de HP cuando haga falta.' }
    @{ M = 'Dell SupportAssist|Dell Digital Delivery|Dell Update'; Name = 'Utilidades de Dell'; V = 'depends'; Why = 'Actualizan drivers y BIOS. Útiles en portátiles Dell; si no las usas, se pueden quitar.' }
    @{ M = 'Lenovo Vantage|Lenovo Commercial Vantage'; Name = 'Lenovo Vantage'; V = 'keep'; Why = 'En portátiles Lenovo controla la batería, el modo de rendimiento y los ventiladores. Mejor dejarlo.' }
    @{ M = 'Lenovo Now|Lenovo Welcome|McAfee.*Lenovo'; Name = 'Extras de Lenovo'; V = 'remove'; Why = 'Bienvenida y promociones de Lenovo.' }
    @{ M = 'Armoury Crate'; Name = 'ASUS Armoury Crate'; V = 'depends'; Why = 'Controla RGB, ventiladores y modos de rendimiento en equipos ASUS. Es pesado: si no usas esas funciones, se puede quitar (con su desinstalador oficial).' }
    @{ M = 'MyASUS|ASUS GlideX|ASUS Business Manager|Virtual Pet'; Name = 'Extras de ASUS'; V = 'depends'; Why = 'Utilidades del fabricante. MyASUS es útil para la batería en portátiles; el resto suele sobrar.' }
    @{ M = 'Acer Care Center|Acer Jumpstart|Acer Collection|Acer Portal|AcerCloud'; Name = 'Extras de Acer'; V = 'depends'; Why = 'Utilidades de Acer. Se pueden quitar si no las usas; NitroSense/PredatorSense controla ventiladores: ese déjalo.' }
    @{ M = 'NitroSense|PredatorSense|Omen Gaming Hub|Alienware Command Center|Legion Zone|MSI Center|Dragon Center'; Name = 'Centro de control gaming'; V = 'keep'; Why = 'Controla ventiladores, modos de rendimiento y a veces la GPU. Sin él el portátil puede calentar más. Mejor dejarlo.' }
    @{ M = 'Nahimic|A-Volute|SteelSeries Sonic Studio'; Name = 'Nahimic (audio)'; V = 'depends'; Why = 'Mejora de audio conocida por causar tirones y uso de CPU en juegos. Si no usas sus efectos, desinstálalo.' }
    @{ M = 'Killer Control Center|Killer Intelligence|Killer Network Manager|Rivet Networks'; Name = 'Killer Control Center'; V = 'depends'; Why = 'Software de las tarjetas de red Killer, asociado a picos de latencia. Deja solo el driver de red básico.' }
    @{ M = 'Razer Cortex'; Name = 'Razer Cortex'; V = 'remove'; Why = 'Otro «optimizador» de juegos: hace lo mismo que MancoLab y puede chocar con sus cambios.' }
    @{ M = 'Driver Booster|DriverPack|Driver Easy|Driver Genius|Snappy Driver'; Name = 'Actualizadores de drivers'; V = 'remove'; Why = 'Instalan drivers genéricos o equivocados con frecuencia. Baja los drivers de la web oficial (NVIDIA, AMD, Intel, fabricante).' }
    @{ M = 'CCleaner|Advanced SystemCare|Wise Care|Glary Utilities|Restoro|Reimage|PC Cleaner|Avast Cleanup|AVG TuneUp'; Name = 'Limpiadores y optimizadores'; V = 'remove'; Why = 'Programas «optimizadores» que trabajan en segundo plano y muestran publicidad. MancoLab ya hace la limpieza.' }
    @{ M = 'Bonjour'; Name = 'Bonjour (Apple)'; V = 'depends'; Why = 'Servicio de red de Apple que instalan iTunes y otros. Si no usas impresoras o dispositivos Apple en red, se puede quitar.' }
    @{ M = 'Candy Crush|Bubble Witch|March of Empires|Hidden City|Farm Heroes|Disney Magic Kingdoms'; Name = 'Juegos preinstalados'; V = 'remove'; Why = 'Juegos de publicidad que vienen con Windows o el fabricante.' }
    @{ M = 'Microsoft 365 - |Microsoft Office.*(es-es|en-us).*Prueba|OneNote for Windows 10'; Name = 'Office de prueba'; V = 'depends'; Why = 'Versiones de prueba de Office preinstaladas. Si no tienes licencia y no lo usas, puedes quitarlo.' }
    @{ M = 'Intel.*Computing Improvement Program'; Name = 'Programa de mejora de Intel'; V = 'remove'; Why = 'Envía estadísticas de uso a Intel en segundo plano. No aporta nada a tu PC.' }
    @{ M = 'Cyberlink|PowerDVD|Power2Go|YouCam|PhotoDirector Essential'; Name = 'Software multimedia preinstalado'; V = 'remove'; Why = 'Versiones de prueba o limitadas que vienen con el equipo.' }
)

function Find-ZenBloat([object[]]$Programs) {
    $res = @()
    foreach ($p in @($Programs)) {
        if (-not $p -or -not $p.Name) { continue }
        foreach ($b in $script:ZenBloatDb) {
            if ($p.Name -match $b.M -or ([string]$p.Publisher -match $b.M -and $b.M -notmatch '\|')) {
                $res += @{ Program = $p; Name = $p.Name; Group = $b.Name; V = $b.V; Why = $b.Why; SizeBytes = $p.SizeBytes }
                break
            }
        }
    }
    return $res
}

# ============================================================================= sensibilidad entre juegos
# Yaw = grados que gira la cámara por cada «cuenta» del mouse con sensibilidad 1
$script:ZenSensGames = [ordered]@{
    cs2       = @{ Name = 'Counter-Strike 2'; Yaw = 0.022 }
    valorant  = @{ Name = 'VALORANT'; Yaw = 0.07 }
    apex      = @{ Name = 'Apex Legends'; Yaw = 0.022 }
    fortnite  = @{ Name = 'Fortnite (sensibilidad X en %)'; Yaw = 0.005555 }
    ow2       = @{ Name = 'Overwatch 2'; Yaw = 0.0066 }
    cod       = @{ Name = 'Call of Duty (MW / Warzone / BO, sensibilidad clásica)'; Yaw = 0.0066 }
    tf2       = @{ Name = 'Team Fortress 2 / juegos Source'; Yaw = 0.022 }
}

function Convert-ZenSens([string]$From, [double]$Sens, [int]$Dpi) {
    $f = $script:ZenSensGames[$From]
    if (-not $f -or $Sens -le 0 -or $Dpi -le 0) { return $null }
    $deg = $Sens * $f.Yaw * $Dpi                     # grados por pulgada
    $cm360 = 360 / $deg * 2.54
    $rows = @()
    foreach ($k in $script:ZenSensGames.Keys) {
        if ($k -eq $From) { continue }
        $g = $script:ZenSensGames[$k]
        $rows += @{ Key = $k; Name = $g.Name; Sens = ($Sens * $f.Yaw / $g.Yaw) }
    }
    return @{ Cm360 = $cm360; Rows = $rows; Edpi = $Sens * $Dpi }
}

# ============================================================================= estimador de FPS
# Índices de rendimiento aproximados (1080p). GPU: RTX 3060 = 100 · CPU para juegos: i5-12400 = 100.
# Son estimaciones a partir de pruebas públicas: el resultado real varía ±25 % según mapa, drivers y ajustes.
$script:ZenGpuScores = @(
    @('RTX\s*5090', 380), @('RTX\s*5080', 300), @('RTX\s*5070\s*Ti', 265), @('RTX\s*5070', 215), @('RTX\s*5060\s*Ti', 165), @('RTX\s*5060', 140), @('RTX\s*5050', 105)
    @('RTX\s*4090', 330), @('RTX\s*4080\s*S', 285), @('RTX\s*4080', 270), @('RTX\s*4070\s*Ti\s*S', 235), @('RTX\s*4070\s*Ti', 220), @('RTX\s*4070\s*S', 205), @('RTX\s*4070', 180)
    @('RTX\s*4060\s*Ti', 145), @('RTX\s*4060', 120), @('RTX\s*4050', 95)
    @('RTX\s*3090\s*Ti', 215), @('RTX\s*3090', 200), @('RTX\s*3080\s*Ti', 195), @('RTX\s*3080', 185), @('RTX\s*3070\s*Ti', 160), @('RTX\s*3070', 150), @('RTX\s*3060\s*Ti', 130), @('RTX\s*3060', 100), @('RTX\s*3050', 72)
    @('RTX\s*2080\s*Ti', 150), @('RTX\s*2080\s*S', 132), @('RTX\s*2080', 125), @('RTX\s*2070\s*S', 118), @('RTX\s*2070', 105), @('RTX\s*2060\s*S', 98), @('RTX\s*2060', 88)
    @('GTX\s*1660\s*Ti', 78), @('GTX\s*1660\s*S', 76), @('GTX\s*1660', 70), @('GTX\s*1650\s*S', 60), @('GTX\s*1650', 48), @('GTX\s*1630', 32)
    @('GTX\s*1080\s*Ti', 120), @('GTX\s*1080', 96), @('GTX\s*1070\s*Ti', 88), @('GTX\s*1070', 80), @('GTX\s*1060', 56), @('GTX\s*1050\s*Ti', 36), @('GTX\s*1050', 30)
    @('GTX\s*980\s*Ti', 70), @('GTX\s*980', 56), @('GTX\s*970', 48), @('GTX\s*960', 33), @('GTX\s*950', 28), @('GTX\s*750\s*Ti', 20), @('GT\s*1030', 17), @('GT\s*730', 6), @('GT\s*710', 4)
    @('RX\s*9070\s*XT', 245), @('RX\s*9070', 220), @('RX\s*9060\s*XT', 150)
    @('RX\s*7900\s*XTX', 270), @('RX\s*7900\s*XT', 235), @('RX\s*7900\s*GRE', 200), @('RX\s*7800\s*XT', 190), @('RX\s*7700\s*XT', 160), @('RX\s*7600\s*XT', 120), @('RX\s*7600', 115)
    @('RX\s*6950\s*XT', 205), @('RX\s*6900\s*XT', 195), @('RX\s*6800\s*XT', 185), @('RX\s*6800', 165), @('RX\s*6750\s*XT', 140), @('RX\s*6700\s*XT', 132), @('RX\s*6700', 120)
    @('RX\s*6650\s*XT', 112), @('RX\s*6600\s*XT', 108), @('RX\s*6600', 95), @('RX\s*6500\s*XT', 50), @('RX\s*6400', 40)
    @('RX\s*5700\s*XT', 102), @('RX\s*5700', 92), @('RX\s*5600\s*XT', 84), @('RX\s*5500\s*XT', 56), @('RX\s*590', 54), @('RX\s*580', 50), @('RX\s*570', 44), @('RX\s*560', 28), @('RX\s*550', 18)
    @('Vega\s*64', 76), @('Vega\s*56', 68), @('Radeon\s*VII', 95)
    @('Arc\s*B580', 120), @('Arc\s*B570', 105), @('Arc\s*A770', 105), @('Arc\s*A750', 95), @('Arc\s*A580', 85), @('Arc\s*A380', 38)
    @('890M', 42), @('880M', 38), @('780M', 35), @('760M', 30), @('680M', 30), @('660M', 22), @('Arc\s*(Graphics|140V|130V)', 30)
    @('Iris\s*Xe', 14), @('Radeon\s*Vega\s*11|Vega 11', 17), @('Radeon\s*Vega\s*8|Vega 8|Radeon\(TM\) Graphics', 15), @('UHD\s*(Graphics\s*)?7[3-7]0', 9), @('UHD\s*(Graphics\s*)?6[23]0', 6), @('HD\s*Graphics\s*[56]\d\d', 4)
)

$script:ZenCpuScores = @(
    @('9800X3D', 175), @('9950X3D', 175), @('7800X3D', 160), @('7950X3D', 160), @('9950X', 145), @('9900X', 142), @('9700X', 140), @('9600X', 135)
    @('7950X', 138), @('7900X', 135), @('7700X', 130), @('7700', 126), @('7600X', 125), @('7600', 120), @('8700G', 112), @('8600G', 105), @('8500G', 92)
    @('5800X3D', 125), @('5700X3D', 118), @('5950X', 110), @('5900X', 108), @('5800X', 105), @('5700X', 100), @('5600X', 98), @('5600', 95), @('5500', 84), @('5700G', 86), @('5600G', 80)
    @('3950X', 82), @('3900X', 80), @('3800X', 79), @('3700X', 78), @('3600X', 76), @('3600', 75), @('3300X', 70), @('3100', 60), @('3400G', 52), @('3200G', 48)
    @('2700X', 66), @('2700', 62), @('2600X', 63), @('2600', 60), @('2400G', 48), @('2200G', 44), @('1800X', 58), @('1700', 55), @('1600', 54), @('1500X', 50), @('1200', 42)
    @('7945HX', 135), @('7840HS|7840H', 112), @('8845HS', 114), @('7735HS|7735H', 95), @('6800H|6900HS|6800HS', 92), @('5900HX|5800H', 88), @('5600H', 82), @('4800H|4900H', 72), @('4600H', 68), @('7535HS', 85)
    @('Ultra\s*9\s*285', 150), @('Ultra\s*7\s*265', 145), @('Ultra\s*5\s*245', 133), @('Ultra\s*9\s*275HX', 140), @('Ultra\s*7\s*155H', 100), @('Ultra\s*5\s*125H', 92)
    @('14900', 150), @('14700', 145), @('14600', 135), @('14500', 118), @('14400', 112), @('14100', 95)
    @('13900', 148), @('13700', 140), @('13600', 132), @('13500', 116), @('13400', 108), @('13100', 92)
    @('12900', 130), @('12700', 125), @('12600K', 118), @('12600', 110), @('12500', 104), @('12400', 100), @('12100', 90)
    @('13980HX|13950HX', 140), @('13700H|13620H', 110), @('13500H|13420H', 102), @('12900H|12800H', 112), @('12700H', 105), @('12650H', 100), @('12500H', 98), @('12450H', 90)
    @('11980HK|11800H', 85), @('11400H', 80), @('11900', 98), @('11700', 94), @('11600', 92), @('11500', 88), @('11400', 85)
    @('10980HK|10870H|10750H', 70), @('10300H', 60), @('10900', 88), @('10850', 86), @('10700', 84), @('10600', 80), @('10500', 76), @('10400', 72), @('10320|10300', 64), @('10100', 62)
    @('9980HK|9880H|9750H', 66), @('9300H', 56), @('9900', 82), @('9700', 78), @('9600', 72), @('9500', 68), @('9400', 64), @('9350K|9320|9300', 58), @('9100', 55)
    @('8750H', 60), @('8300H', 52), @('8700', 74), @('8600', 68), @('8500', 64), @('8400', 62), @('8350K', 56), @('8300|8100', 50)
    @('7700K', 64), @('7700', 60), @('7600K', 56), @('7600', 54), @('7500', 52), @('7400', 48), @('7350K|7320|7300|7100', 42)
    @('6700K', 60), @('6700', 57), @('6600K', 52), @('6600', 50), @('6500', 48), @('6400', 45), @('6100', 40)
    @('4790K', 55), @('4790|4770K|4770', 50), @('4690K|4690', 46), @('4670|4590|4570', 43), @('4460|4440|4430', 40), @('3770K|3770', 42), @('3570K|3570|3470', 38), @('2600K|2700K', 36), @('2500K|2400', 32)
    @('FX-8350|FX-8370|FX-9590', 32), @('FX-63|FX-83', 28), @('Pentium|Celeron|Athlon', 25)
)

# Juegos: GPU = FPS a 1080p con una RTX 3060 en ajustes Bajos / Medios / Altos · Cpu = FPS máximos que
# permite un i5-12400 · Threads = hilos que pide el juego para ir fluido · Cap = límite del motor
$script:ZenGameDb = @(
    @{ Name = 'VALORANT'; Alias = 'valorant'; Low = 520; Med = 430; High = 360; Cpu = 450; Threads = 4; Vram = 3 }
    @{ Name = 'Counter-Strike 2'; Alias = 'counter.?strike|cs2|csgo'; Low = 360; Med = 290; High = 230; Cpu = 330; Threads = 6; Vram = 4 }
    @{ Name = 'Fortnite'; Alias = 'fortnite'; Low = 330; Med = 170; High = 95; Cpu = 260; Threads = 6; Vram = 6; Note = '«Bajo» = modo Rendimiento (el que usan los competitivos).' }
    @{ Name = 'Rocket League'; Alias = 'rocket.?league'; Low = 520; Med = 420; High = 330; Cpu = 450; Threads = 4; Vram = 2 }
    @{ Name = 'League of Legends'; Alias = 'league.?of.?legends|\blol\b'; Low = 520; Med = 450; High = 380; Cpu = 380; Threads = 4; Vram = 2 }
    @{ Name = 'Apex Legends'; Alias = 'apex'; Low = 230; Med = 185; High = 150; Cpu = 250; Threads = 6; Vram = 6; Cap = 300 }
    @{ Name = 'Overwatch 2'; Alias = 'overwatch'; Low = 340; Med = 260; High = 200; Cpu = 350; Threads = 6; Vram = 4; Cap = 600 }
    @{ Name = 'Dota 2'; Alias = 'dota'; Low = 260; Med = 230; High = 190; Cpu = 220; Threads = 4; Vram = 3 }
    @{ Name = 'Rainbow Six Siege X'; Alias = 'rainbow|siege|r6'; Low = 360; Med = 300; High = 240; Cpu = 340; Threads = 6; Vram = 4 }
    @{ Name = 'Marvel Rivals'; Alias = 'marvel.?rivals'; Low = 125; Med = 95; High = 72; Cpu = 140; Threads = 8; Vram = 6 }
    @{ Name = 'The Finals'; Alias = 'the.?finals'; Low = 165; Med = 130; High = 105; Cpu = 170; Threads = 8; Vram = 6 }
    @{ Name = 'PUBG: Battlegrounds'; Alias = 'pubg|battlegrounds'; Low = 185; Med = 150; High = 125; Cpu = 165; Threads = 6; Vram = 4 }
    @{ Name = 'Call of Duty: Black Ops 7'; Alias = 'black.?ops.?7|bo7'; Low = 130; Med = 108; High = 88; Cpu = 160; Threads = 8; Vram = 8; Note = 'Exige 8 hilos o más: con 4 hilos hay tirones aunque la media sea buena.' }
    @{ Name = 'Call of Duty: Black Ops 6 / Warzone'; Alias = 'black.?ops.?6|bo6|warzone|call.?of.?duty|\bcod\b'; Low = 140; Med = 115; High = 95; Cpu = 170; Threads = 8; Vram = 8; Note = 'Exige 8 hilos o más: con 4 hilos hay tirones aunque la media sea buena.' }
    @{ Name = 'Battlefield 6'; Alias = 'battlefield'; Low = 125; Med = 100; High = 85; Cpu = 140; Threads = 8; Vram = 8 }
    @{ Name = 'EA Sports FC 26'; Alias = 'ea.?sports.?fc|\bfc ?2[456]\b|fifa'; Low = 220; Med = 190; High = 160; Cpu = 200; Threads = 6; Vram = 6 }
    @{ Name = 'Minecraft (Java)'; Alias = 'minecraft'; Low = 400; Med = 320; High = 260; Cpu = 280; Threads = 4; Vram = 2; Note = 'Con mods o shaders el rendimiento cambia mucho.' }
    @{ Name = 'Roblox'; Alias = 'roblox'; Low = 240; Med = 220; High = 180; Cpu = 240; Threads = 4; Vram = 2; Cap = 240 }
    @{ Name = 'GTA V'; Alias = 'grand.?theft|gta.?v|gta ?5'; Low = 185; Med = 160; High = 130; Cpu = 150; Threads = 4; Vram = 4; Cap = 187 }
    @{ Name = 'Red Dead Redemption 2'; Alias = 'red.?dead'; Low = 95; Med = 80; High = 65; Cpu = 140; Threads = 8; Vram = 6 }
    @{ Name = 'Cyberpunk 2077'; Alias = 'cyberpunk'; Low = 95; Med = 78; High = 62; Cpu = 120; Threads = 8; Vram = 8 }
    @{ Name = 'Elden Ring'; Alias = 'elden.?ring'; Low = 60; Med = 60; High = 60; Cpu = 60; Threads = 6; Vram = 6; Cap = 60; Note = 'El juego está limitado a 60 FPS.' }
    @{ Name = 'Baldur''s Gate 3'; Alias = 'baldur'; Low = 110; Med = 95; High = 82; Cpu = 90; Threads = 8; Vram = 8 }
    @{ Name = 'Hogwarts Legacy'; Alias = 'hogwarts'; Low = 90; Med = 75; High = 62; Cpu = 90; Threads = 8; Vram = 8 }
    @{ Name = 'Forza Horizon 5'; Alias = 'forza'; Low = 150; Med = 125; High = 105; Cpu = 150; Threads = 6; Vram = 6 }
    @{ Name = 'Helldivers 2'; Alias = 'helldivers'; Low = 85; Med = 75; High = 62; Cpu = 80; Threads = 8; Vram = 6 }
    @{ Name = 'Black Myth: Wukong'; Alias = 'wukong'; Low = 78; Med = 62; High = 50; Cpu = 110; Threads = 8; Vram = 8 }
    @{ Name = 'Monster Hunter Wilds'; Alias = 'monster.?hunter'; Low = 62; Med = 52; High = 44; Cpu = 65; Threads = 8; Vram = 8 }
    @{ Name = 'Starfield'; Alias = 'starfield'; Low = 60; Med = 52; High = 44; Cpu = 70; Threads = 8; Vram = 8 }
    @{ Name = 'Assassin''s Creed Shadows'; Alias = 'assassin'; Low = 62; Med = 52; High = 44; Cpu = 70; Threads = 8; Vram = 8 }
    @{ Name = 'Rust'; Alias = '\brust\b'; Low = 100; Med = 85; High = 72; Cpu = 90; Threads = 6; Vram = 6 }
    @{ Name = 'Ghost of Tsushima'; Alias = 'tsushima'; Low = 100; Med = 88; High = 76; Cpu = 120; Threads = 6; Vram = 6 }
)

function Get-ZenScore([string]$Name, $Table) {
    foreach ($row in $Table) { if ($Name -match $row[0]) { return [double]$row[1] } }
    return $null
}

function Get-ZenHwScores($Inv) {
    $gpu = @($Inv.Gpus) | Where-Object { -not $_.Integrated } | Select-Object -First 1
    if (-not $gpu) { $gpu = @($Inv.Gpus) | Select-Object -First 1 }
    $gName = [string]$gpu.Name
    $gs = Get-ZenScore $gName $script:ZenGpuScores
    if ($gs -and $gName -match 'Laptop|Mobile|Max-Q') { $gs = $gs * $(if ($gName -match 'Max-Q') { 0.7 } else { 0.8 }) }
    $cName = [string]$Inv.Cpu.Name
    $cs = Get-ZenScore $cName $script:ZenCpuScores
    $threads = [int]$Inv.Cpu.Threads
    if (-not $cs -and $Inv.Cpu.MaxClock) { $cs = [math]::Min([double]110, [math]::Max([double]25, ($Inv.Cpu.MaxClock / 1000) * 14 + [math]::Min($threads, 16) * 1.5)) }
    return @{ Gpu = $gs; GpuName = $gName; GpuVram = [double]$gpu.VramBytes; Cpu = $cs; CpuName = [string]$Inv.Cpu.Short; Threads = $threads; RamGb = [math]::Round([double]$Inv.Ram.TotalBytes / 1GB) }
}

# Estimación para un juego. $Res: 1080 / 1440 / 2160
function Get-ZenFpsEstimate($Game, $Hw, [int]$Res = 1080) {
    if (-not $Hw.Gpu -or -not $Hw.Cpu) { return $null }
    $rf = $(switch ($Res) { 1440 { 0.68 } 2160 { 0.38 } default { 1.0 } })
    $tf = 1.0
    if ($Hw.Threads -lt $Game.Threads) { $tf = $(if ($Hw.Threads -le $Game.Threads / 2) { 0.62 } else { 0.8 }) }
    $cpuFps = $Game.Cpu * ($Hw.Cpu / 100) * $tf
    $out = @{ Name = $Game.Name; Note = $Game.Note; Presets = @(); ThreadWarn = ($tf -lt 1); VramWarn = $false }
    $vramGb = $Hw.GpuVram / 1GB
    foreach ($p in @(@('Bajo', $Game.Low), @('Medio', $Game.Med), @('Alto', $Game.High))) {
        $g = $p[1] * ($Hw.Gpu / 100) * $rf
        if ($p[0] -eq 'Alto' -and $vramGb -gt 0 -and $Game.Vram -and $vramGb -lt $Game.Vram) { $g *= 0.8; $out.VramWarn = $true }
        $fps = [math]::Min($g, $cpuFps)
        if ($Game.Cap) { $fps = [math]::Min($fps, $Game.Cap) }
        $lim = $(if ($Game.Cap -and $fps -ge $Game.Cap - 0.5) { 'cap' } elseif ($cpuFps -lt $g) { 'cpu' } else { 'gpu' })
        $out.Presets += @{ Name = $p[0]; Fps = [int][math]::Round($fps); Limit = $lim; Gpu = [int]$g; Cpu = [int]$cpuFps }
    }
    return $out
}

function Find-ZenGameDb([string]$Text) {
    if (-not $Text) { return $null }
    foreach ($g in $script:ZenGameDb) { if ($Text -match $g.Alias -or $Text -eq $g.Name) { return $g } }
    return $null
}

# Qué pieza conviene mejorar primero
function Get-ZenUpgradeAdvice($Inv, $Hw, [object[]]$Games) {
    $out = @()
    if (-not $Hw.Gpu -or -not $Hw.Cpu) { return $out }
    $cpuLim = 0; $gpuLim = 0; $sample = @()
    $list = @($Games | Where-Object { $_ }); if ($list.Count -eq 0) { $list = @($script:ZenGameDb | Select-Object -First 14) }
    foreach ($g in $list) {
        $e = Get-ZenFpsEstimate $g $Hw 1080
        $hi = $e.Presets[1]
        if ($hi.Limit -eq 'cpu') { $cpuLim++ } elseif ($hi.Limit -eq 'gpu') { $gpuLim++ }
        $sample += $g.Name
    }
    $ratio = $Hw.Gpu / $Hw.Cpu
    # sugerencias según plataforma
    $cn = [string]$Inv.Cpu.Name
    $cpuTip = $(switch -Regex ($cn) {
            'i[3579]-[89]\d{3}' { 'Sin cambiar de placa: un i7-9700F o i9-9900 usado (8 núcleos) en tu placa 300-series. Cambiando de plataforma: Ryzen 5 7600 o i5-14400F.' }
            'i[3579]-1[01]\d{3}' { 'Sin cambiar de placa: i7-10700F / i7-11700F. Cambiando de plataforma: Ryzen 5 7600 o i5-14400F.' }
            'i[3579]-1[234]\d{3}' { 'Sin cambiar de placa: i5-14600KF o i7-14700F (LGA1700).' }
            'Ryzen [3579] [1-5]\d{3}' { 'Sin cambiar de placa: Ryzen 7 5700X3D (AM4, ideal para juegos; puede necesitar actualizar la BIOS).' }
            'Ryzen [3579] [79]\d{3}' { 'Sin cambiar de placa: Ryzen 7 7800X3D / 9800X3D (AM5).' }
            'i[357]-[2-7]\d{3}' { 'Tu plataforma es antigua: lo más rentable es placa + CPU + RAM nuevas (Ryzen 5 7600 o i5-14400F con 16-32 GB DDR5/DDR4).' }
            default { 'Busca un procesador de 6 núcleos / 12 hilos o más de generación reciente (Ryzen 5 7600, i5-14400F o superior).' }
        })
    $total = [math]::Max([double]1, $cpuLim + $gpuLim)
    if ($cpuLim / $total -ge 0.55 -or ($Hw.Threads -le 4 -and $Hw.Cpu -lt 70)) {
        $out += @{ Part = 'Procesador'; Priority = 1; Title = "Tu procesador ($($Hw.CpuName)) es lo que más te limita"
            Text = "En $cpuLim de $total juegos analizados la CPU llega antes al límite que la gráfica$(if ($Hw.Threads -le 4) { ", y con $($Hw.Threads) hilos los juegos modernos dan tirones" }). Una CPU mejor sube los FPS y sobre todo los mínimos (menos tirones). $cpuTip" }
    }
    if ($gpuLim / $total -ge 0.55 -or $Hw.Gpu -lt 45) {
        $gt = $(if ($Hw.Gpu -lt 60) { 'Una RTX 4060 / 5060 o RX 7600 multiplicaría tus FPS en juegos exigentes.' } elseif ($Hw.Gpu -lt 110) { 'Una RTX 5060 Ti / 4070 o RX 9060 XT / 7700 XT sería un salto claro.' } else { 'Tu gráfica ya es potente: solo merece la pena cambiarla para 1440p/4K o trazado de rayos.' })
        $out += @{ Part = 'Tarjeta gráfica'; Priority = $(if ($out.Count) { 2 } else { 1 }); Title = "Tu gráfica ($($Hw.GpuName -replace '^(NVIDIA|AMD)\s+', '')) es la que más te limita"
            Text = "En $gpuLim de $total juegos analizados la gráfica llega antes al límite. $gt" }
    }
    $ram = $Inv.Ram
    if ($Hw.RamGb -lt 16) { $out += @{ Part = 'Memoria RAM'; Priority = 1; Title = "Solo tienes $($Hw.RamGb) GB de RAM"; Text = 'Los juegos actuales piden 16 GB. Con menos, Windows usa el disco como memoria y aparecen tirones fuertes. Es la mejora más barata y la que más se nota.' } }
    elseif ($ram.ChannelMode -eq 'single') { $out += @{ Part = 'Memoria RAM'; Priority = 1; Title = 'Tu RAM funciona en canal simple'; Text = 'Añadir un segundo módulo igual (para dual channel) puede subir un 10-25 % los FPS en juegos limitados por CPU. Es barato y se nota.' } }
    $sys = @($Inv.Disks) | Where-Object { $_.IsSystem } | Select-Object -First 1
    if ($sys -and $sys.Media -match 'HDD') { $out += @{ Part = 'Disco'; Priority = 1; Title = 'Windows está en un disco mecánico'; Text = 'Un SSD (aunque sea SATA) acaba con los tirones al cargar texturas y hace que todo abra al instante. Es la mejora con mejor relación precio/efecto.' } }
    if ($out.Count -eq 0) { $out += @{ Part = 'Equilibrado'; Priority = 3; Title = 'Tu PC está bien equilibrado'; Text = "La CPU y la gráfica rinden parecido en tus juegos. Si quieres más FPS, mejora la gráfica para subir calidad o la CPU para subir FPS en competitivos." } }
    return @($out | Sort-Object { $_.Priority })
}

# ============================================================================= guía del panel de la gráfica
function Get-ZenGpuGuide($Inv) {
    $gpu = @($Inv.Gpus) | Where-Object { -not $_.Integrated } | Select-Object -First 1
    if (-not $gpu) { $gpu = @($Inv.Gpus) | Select-Object -First 1 }
    $name = [string]$gpu.Name
    $hz = [int](@($Inv.Displays) | Select-Object -First 1).Hz
    $cap = $(if ($hz -ge 60) { $hz - 3 } else { 0 })
    $laptop = [bool]$Inv.Board.IsLaptop
    $vendor = $(if ($name -match 'NVIDIA|GeForce|RTX|GTX') { 'nvidia' } elseif ($name -match 'AMD|Radeon') { 'amd' } elseif ($name -match 'Intel|Arc') { 'intel' } else { '' })
    $rows = @()
    switch ($vendor) {
        'nvidia' {
            $rows += @{ T = 'Modo de baja latencia → Ultra'; W = 'Panel de control de NVIDIA → Administrar la configuración 3D → Modo de baja latencia'; Why = 'Reduce la cola de fotogramas que la CPU prepara por adelantado: menos input lag cuando la GPU va al 100 %. Si el juego tiene NVIDIA Reflex, actívalo dentro del juego (tiene prioridad y funciona mejor).' }
            $rows += @{ T = 'Modo de control de energía → Preferir máximo rendimiento'; W = 'Administrar la configuración 3D → Modo de control de energía'; Why = 'Evita que la gráfica baje frecuencias entre escenas y cause picos de frametime.' }
            $rows += @{ T = "Velocidad máxima de fotogramas → $(if ($cap) { "$cap FPS (con G-Sync)" } else { 'según tu monitor' })"; W = 'Administrar la configuración 3D → Velocidad de fotogramas máxima'; Why = "Con G-Sync / FreeSync: limita a $(if ($cap) { $cap } else { 'Hz − 3' }) y activa V-Sync en el panel (no en el juego): imagen sin cortes y mínimo retraso. Sin G-Sync: déjalo desactivado y usa el límite del propio juego." }
            $rows += @{ T = 'Tamaño de la caché del sombreador → 10 GB o Ilimitado'; W = 'Administrar la configuración 3D → Tamaño de caché del sombreador'; Why = 'Menos tirones por compilación de shaders en juegos grandes.' }
            $rows += @{ T = 'Filtrado de texturas - Calidad → Alto rendimiento'; W = 'Administrar la configuración 3D'; Why = 'Unos pocos FPS extra sin pérdida visible.' }
            if ($laptop) { $rows += @{ T = 'Procesador de gráficos preferido → Procesador NVIDIA de alto rendimiento'; W = 'Administrar la configuración 3D → Procesador de gráficos preferido'; Why = 'En portátiles evita que el juego arranque con la gráfica integrada.' } }
            $rows += @{ T = 'G-Sync activado (si tu monitor lo admite)'; W = 'Pantalla → Configurar G-SYNC'; Why = 'Elimina el tearing sin el retraso del V-Sync tradicional.' }
        }
        'amd' {
            $rows += @{ T = 'Radeon Anti-Lag → Activado'; W = 'AMD Software → Gaming → Gráficos'; Why = 'Reduce el input lag cuando la GPU va al 100 %. Si el juego tiene Anti-Lag 2, actívalo dentro del juego.' }
            $rows += @{ T = 'Radeon Chill y Boost → Desactivados'; W = 'AMD Software → Gaming → Gráficos'; Why = 'Varían los FPS a propósito; para competitivo es mejor un rendimiento constante.' }
            $rows += @{ T = "Frame Rate Target Control → $(if ($cap) { "$cap FPS con FreeSync" } else { 'según tu monitor' })"; W = 'AMD Software → Gaming → Gráficos → Avanzado'; Why = "Con FreeSync, limitar a Hz − 3 evita salir del rango y el tearing." }
            $rows += @{ T = 'AMD FreeSync → Activado'; W = 'AMD Software → Pantalla'; Why = 'Imagen sin cortes y con poco retraso.' }
            $rows += @{ T = 'Caché de sombreador → Optimizado por AMD'; W = 'AMD Software → Gaming → Gráficos → Avanzado'; Why = 'Evita recompilar shaders en cada partida.' }
        }
        'intel' {
            $rows += @{ T = 'Modo de baja latencia → Activado'; W = 'Intel Graphics Software → Gráficos → Juegos'; Why = 'Reduce la cola de fotogramas y el input lag.' }
            $rows += @{ T = 'Plan de energía de gráficos → Máximo rendimiento'; W = 'Intel Graphics Software → Sistema → Energía'; Why = 'Las gráficas integradas bajan mucho la frecuencia para ahorrar.' }
            $rows += @{ T = 'Memoria compartida: RAM en dual channel'; W = 'Hardware'; Why = 'Las gráficas integradas usan la RAM del sistema: con un solo módulo rinden hasta un 40 % menos.' }
        }
    }
    return @{ Vendor = $vendor; Name = $name; Hz = $hz; Cap = $cap; Rows = $rows }
}

# ============================================================================= optimizar solo lo que sirve en tu PC
function Get-ZenSmartPlan($Inv, $States, $Games) {
    $laptop = [bool]$Inv.Board.IsLaptop
    $threads = [int]$Inv.Cpu.Threads
    $hw = Get-ZenHwScores $Inv
    $sys = @($Inv.Disks) | Where-Object { $_.IsSystem } | Select-Object -First 1
    $hdd = ($sys -and $sys.Media -match 'HDD')
    $ramGb = [math]::Round([double]$Inv.Ram.TotalBytes / 1GB)
    $gpuName = [string]$hw.GpuName
    $hagsOk = ($gpuName -match 'RTX|GTX\s*1[0-6]|RX\s*[5-9]\d{3}|Arc') -and ([Environment]::OSVersion.Version.Build -ge 19041)
    $xbox = [bool](@($Games) | Where-Object { [string]$_.Source -match 'Xbox|Microsoft' })
    $weak = (($hw.Gpu -and $hw.Gpu -lt 60) -or ($hw.Cpu -and $hw.Cpu -lt 65))
    # 2.10: preguntar a WMI por las impresoras tarda ~200 ms; la respuesta se reutiliza 10 minutos
    if ($null -eq $script:ZenPrintersAt -or ([datetime]::Now - $script:ZenPrintersAt).TotalMinutes -gt 10) {
        $script:ZenPrinters = $false
        try { $script:ZenPrinters = [bool](@(Get-CimInstance Win32_Printer -ErrorAction Stop | Where-Object { $_.Name -notmatch 'PDF|XPS|OneNote|Fax' }).Count) } catch { }
        $script:ZenPrintersAt = [datetime]::Now
    }
    $printers = $script:ZenPrinters

    $plan = @()
    foreach ($t in $script:ZenTweaks) {
        if ($States[$t.Id] -ne 'off') { continue }
        $use = [bool]$t.Rec; $why = ''
        switch ($t.Id) {
            'UltimatePower' { if ($laptop) { $use = $false; $why = 'Portátil: gasta mucha batería y sube la temperatura. Mejor usa el modo de rendimiento del fabricante.' } else { $why = 'PC de escritorio: la CPU no baja su frecuencia en plena partida.' } }
            'HAGS' { if (-not $hagsOk) { $use = $false; $why = 'Tu gráfica o tu Windows no lo admiten bien.' } else { $why = 'Tu gráfica lo admite: menos carga para la CPU.' } }
            'CoreParking' { if ($laptop) { $use = $false; $why = 'Portátil: más consumo y calor.' } elseif ($threads -le 8) { $use = $true; $why = "Con $threads hilos, que ningún núcleo «se duerma» ayuda a los FPS mínimos." } }
            'PowerThrottling' { if ($laptop) { $use = $false; $why = 'Portátil: Windows lo usa para ahorrar batería.' } }
            'PcieAspm' { if ($laptop) { $use = $false; $why = 'Portátil: más consumo en reposo.' } else { $use = $true; $why = 'Escritorio: sin coste y algo menos de latencia.' } }
            'UsbSuspend' { $use = -not $laptop; if ($laptop) { $why = 'Portátil: ahorra batería.' } else { $why = 'Evita que el mouse o el teclado «se duerman».' } }
            'NicPowerSaving' { if ($laptop) { $use = $false; $why = 'Portátil: la red ahorra batería.' } }
            'VisualFX' { if ($weak) { $use = $true; $why = 'Tu PC es justo: las animaciones de Windows le restan recursos.' } else { $use = $false; $why = 'Tu PC va sobrado: no notarías diferencia y perderías estética.' } }
            'Transparency' { if ($weak) { $use = $true; $why = 'Libera algo de GPU en equipos justos.' } else { $use = $false; $why = 'Tu gráfica va sobrada: no hace falta.' } }
            'TimerRes' { if ($threads -le 4) { $use = $false; $why = "Con $threads hilos suele causar tirones." } }
            'InterruptModeration' { if ($threads -le 4) { $use = $false; $why = "Con $threads hilos sobrecarga la CPU." } }
            'SvcSysMain' { if ($hdd) { $use = $false; $why = 'Windows está en un disco mecánico: SysMain lo acelera.' } elseif ($ramGb -ge 16) { $use = $true; $why = "SSD y $ramGb GB de RAM: SysMain apenas aporta." } }
            'SvcXbox' { if ($xbox) { $use = $false; $why = 'Tienes juegos de Xbox / Microsoft Store: los necesitan.' } }
            'SvcPrint' { if ($printers) { $use = $false; $why = 'Tienes impresoras instaladas.' } else { $use = $true; $why = 'No hay impresoras instaladas.' } }
            'SvcSearch' { $use = $false; $why = 'La búsqueda de Windows se volvería lenta; solo vale la pena en PCs muy justos.' }
            'HVCI' { $use = $false; $why = 'Ajuste de seguridad: se decide uno mismo, nunca automáticamente.' }
            'DynamicTick' { $use = $false; $why = 'Avanzado: actívalo a mano si quieres probarlo.' }
            'InputQueue' { $use = $false; $why = 'Avanzado: actívalo a mano si quieres probarlo.' }
            'FSO' { $use = $false; $why = 'Solo ayuda en juegos DirectX 9/11 antiguos.' }
            'MsiMode' { $use = $false; $why = 'Avanzado: actívalo a mano.' }
            'DefenderGames' { $use = $false; $why = 'Reduce la protección: se decide uno mismo.' }
            'Hibernation' { if ($laptop) { $use = $false; $why = 'Portátil: la hibernación protege tu trabajo si se agota la batería.' } }
        }
        if ($t.Risk -eq 'Avanzado' -and -not $why) { $use = $false; $why = 'Avanzado: se activa a mano.' }
        # 2.7: solo se aplica automáticamente lo que tiene evidencia sólida o depende del equipo (y el equipo encaja)
        $ev = Get-ZenEvidence $t.Id
        if ($use -and -not $ev.Auto) {
            $use = $false
            $why = $(switch ($ev.Level) { 'none' { 'Sin beneficio demostrado en juegos actuales.' } 'harmful' { 'Puede perjudicar más de lo que ayuda.' } 'nonperf' { 'No mejora los FPS (privacidad o comodidad): está en su pestaña si lo quieres.' } default { 'Experimental: pruébalo a mano y mide si te ayuda.' } })
        }
        $plan += @{ Id = $t.Id; Name = $t.Name; Use = $use; Why = $why; Risk = $t.Risk; Impact = $t.Impact; Evidence = $ev.Level }
    }
    $summary = "$(if ($laptop) { 'Portátil' } else { 'PC de escritorio' }) · $($Inv.Cpu.Short) ($threads hilos) · $($gpuName -replace '^(NVIDIA|AMD)\s+(GeForce\s+)?', '') · $ramGb GB · $(if ($hdd) { 'disco mecánico' } else { 'SSD' })"
    return @{ Items = $plan; Summary = $summary }
}

# ============================================================================= rutas de juegos (para la exclusión de Defender)
function Get-ZenGameFolder([string]$ExePath) {
    if (-not $ExePath) { return $null }
    $p = [string]$ExePath
    foreach ($rx in '(?i)^(.+?\\steamapps\\common\\[^\\]+)', '(?i)^(.+?\\Epic Games\\[^\\]+)', '(?i)^(.+?\\Riot Games\\[^\\]+)', '(?i)^(.+?\\(Ubisoft Game Launcher\\games|EA Games|Battle\.net|GOG Galaxy\\Games|XboxGames)\\[^\\]+)') {
        $m = [regex]::Match($p, $rx); if ($m.Success) { return $m.Groups[1].Value }
    }
    return (Split-Path -Parent $p)
}

function Get-ZenGameFolders {
    $out = @()
    foreach ($g in @(Read-ZenGames)) { $f = Get-ZenGameFolder $g.Path; if ($f -and (Test-Path -LiteralPath $f) -and $out -notcontains $f) { $out += $f } }
    return $out
}

# Dispositivos PCI de gráfica y red (para el modo MSI)
function Get-ZenMsiDevices {
    if ($script:ZenMsiCache) { return $script:ZenMsiCache }
    $res = @()
    try {
        foreach ($d in Get-PnpDevice -PresentOnly -ErrorAction Stop | Where-Object { $_.Class -in 'Display', 'Net' -and $_.InstanceId -like 'PCI\*' }) {
            $res += @{ Id = $d.InstanceId; Name = $d.FriendlyName; Class = $d.Class }
        }
    } catch { }
    $script:ZenMsiCache = $res
    return $res
}
