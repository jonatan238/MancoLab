# =============================================================================
#  MancoLab - Detección de hardware, monitorización y diagnóstico inteligente
# =============================================================================

function Get-ZenShortCpu([string]$Name) {
    $n = $Name -replace '\(R\)|\(TM\)|®|™', '' -replace '\s+CPU\s*@.*$', '' -replace '\d+-Core Processor', '' -replace '\s+with Radeon.*$', '' -replace '\s+Processor$', '' -replace '\s+', ' '
    return $n.Trim()
}

function Convert-ZenNvidiaVersion([string]$Ver) {
    # 32.0.15.6636 -> 566.36
    $parts = $Ver -split '\.'
    if ($parts.Count -lt 4) { return $Ver }
    $digits = ($parts[2] + $parts[3]) -replace '\D', ''
    if ($digits.Length -lt 5) { return $Ver }
    $last5 = $digits.Substring($digits.Length - 5)
    return $last5.Substring(0, 3) + '.' + $last5.Substring(3)
}

function Get-ZenRamVendor([string]$Code) {
    $c = ([string]$Code).Trim()
    $map = @{
        '80CE' = 'Samsung'; 'CE00' = 'Samsung'; '802C' = 'Micron'; '2C00' = 'Micron'; '80AD' = 'SK Hynix'; 'AD00' = 'SK Hynix'
        '04CD' = 'G.Skill'; 'CD04' = 'G.Skill'; '029E' = 'Corsair'; '9E02' = 'Corsair'; '0198' = 'Kingston'; '9801' = 'Kingston'
        '859B' = 'Crucial'; '9B85' = 'Crucial'; '04CB' = 'ADATA'; 'CB04' = 'ADATA'; '0B4C' = 'XPG'; '04EF' = 'Team Group'; 'EF04' = 'Team Group'
        '0783' = 'Transcend'; '014F' = 'Transcend'; '8551' = 'Qimonda'; '0420' = 'Patriot'
    }
    if ($map.ContainsKey($c.ToUpper())) { return $map[$c.ToUpper()] }
    if (-not $c -or $c -match '^(0+|Unknown|Undefined)$') { return 'Desconocido' }
    return $c
}

function Get-ZenRamRatedSpeed([string[]]$Parts) {
    # Devuelve la velocidad nominal del módulo MÁS LENTO (la RAM funciona a la del peor módulo)
    $short = @{ '21' = 2133; '24' = 2400; '26' = 2666; '29' = 2933; '30' = 3000; '32' = 3200; '33' = 3333; '34' = 3466; '36' = 3600; '37' = 3733; '38' = 3800; '40' = 4000;
        '44' = 4400; '48' = 4800; '52' = 5200; '56' = 5600; '60' = 6000; '62' = 6200; '64' = 6400; '66' = 6600; '68' = 6800; '72' = 7200; '76' = 7600; '80' = 8000 }
    $speeds = @()
    foreach ($p in $Parts) {
        if (-not $p) { continue }
        $m = [regex]::Match($p, '(?<!\d)(2133|2400|2666|2933|3000|3200|3333|3466|3600|3733|3800|4000|4133|4266|4400|4600|4800|5200|5600|6000|6200|6400|6600|6800|7000|7200|7600|8000|8200|8400)(?!\d)')
        if ($m.Success) { $speeds += [int]$m.Value; continue }
        $m = [regex]::Match($p, '^KF[45](\d{2})C')                 # Kingston Fury: KF436C17 -> 3600
        if ($m.Success -and $short.ContainsKey($m.Groups[1].Value)) { $speeds += $short[$m.Groups[1].Value]; continue }
        $m = [regex]::Match($p, '^BLS?\d+G4D(\d{2})')              # Crucial Ballistix Sport: BLS4G4D26 -> 2666
        if ($m.Success -and $short.ContainsKey($m.Groups[1].Value)) { $speeds += $short[$m.Groups[1].Value]; continue }
        $m = [regex]::Match($p, '^BL\d+G(\d{2})C')                 # Crucial Ballistix: BL8G32C16 -> 3200
        if ($m.Success -and $short.ContainsKey($m.Groups[1].Value)) { $speeds += $short[$m.Groups[1].Value] }
    }
    if ($speeds.Count -eq 0) { return 0 }
    return [int](($speeds | Measure-Object -Minimum).Minimum)
}

function Get-ZenStartupCountQuick {
    try { return @(Get-ZenStartupItems | Where-Object { $_.Enabled }).Count } catch { return 0 }
}

function Get-ZenInventory {
    $inv = @{ Time = Get-Date }

    # ---------------- Sistema operativo
    try {
        $os = Get-CimInstance Win32_OperatingSystem -ErrorAction Stop
        $cv = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
        $inv.Os = @{
            Caption        = ($os.Caption -replace '^Microsoft\s+', '')
            Version        = $os.Version
            Build          = $os.BuildNumber
            Ubr            = (Read-ZenReg $cv 'UBR').Value
            DisplayVersion = (Read-ZenReg $cv 'DisplayVersion').Value
            Arch           = $os.OSArchitecture
            InstallDate    = $os.InstallDate
            LastBoot       = $os.LastBootUpTime
            Computer       = $env:COMPUTERNAME
            User           = $env:USERNAME
        }
    } catch { $inv.Os = @{ Caption = 'Windows'; Computer = $env:COMPUTERNAME; User = $env:USERNAME } }

    # ---------------- Equipo / placa base
    try {
        $cs = Get-CimInstance Win32_ComputerSystem -ErrorAction Stop
        $bb = Get-CimInstance Win32_BaseBoard -ErrorAction SilentlyContinue | Select-Object -First 1
        $bios = Get-CimInstance Win32_BIOS -ErrorAction SilentlyContinue | Select-Object -First 1
        $encl = Get-CimInstance Win32_SystemEnclosure -ErrorAction SilentlyContinue | Select-Object -First 1
        $chassis = @($encl.ChassisTypes)
        $isLaptop = ([int]$cs.PCSystemType -eq 2) -or ($chassis | Where-Object { $_ -in 8, 9, 10, 11, 12, 14, 18, 21, 30, 31, 32 })
        $junk = 'To Be Filled|System manufacturer|System Product|Default string|O\.E\.M\.|Not Applicable|^\s*$'
        $system = ("{0} {1}" -f $cs.Manufacturer, $cs.Model).Trim()
        if ($cs.Manufacturer -match $junk -or $cs.Model -match $junk) { $system = 'PC de montaje propio' }
        $inv.Board = @{
            Manufacturer = ([string]$bb.Manufacturer).Trim()
            Product      = ([string]$bb.Product).Trim()
            BiosVendor   = $bios.Manufacturer
            BiosVersion  = $bios.SMBIOSBIOSVersion
            BiosDate     = $bios.ReleaseDate
            System       = $system
            IsLaptop     = [bool]$isLaptop
        }
    } catch { $inv.Board = @{ IsLaptop = $false } }

    # ---------------- CPU
    try {
        $cpus = @(Get-CimInstance Win32_Processor -ErrorAction Stop)
        $c = $cpus[0]
        $inv.Cpu = @{
            Name         = (([string]$c.Name) -replace '\s+', ' ').Trim()
            Short        = Get-ZenShortCpu $c.Name
            Manufacturer = $c.Manufacturer
            Cores        = [int](($cpus | Measure-Object NumberOfCores -Sum).Sum)
            Threads      = [int](($cpus | Measure-Object NumberOfLogicalProcessors -Sum).Sum)
            MaxClock     = [int]$c.MaxClockSpeed
            L2           = [int]$c.L2CacheSize
            L3           = [int]$c.L3CacheSize
            Socket       = $c.SocketDesignation
            Virt         = [bool]$c.VirtualizationFirmwareEnabled
            Sockets      = $cpus.Count
        }
    } catch { $inv.Cpu = @{ Name = 'Desconocido'; Short = 'CPU' } }

    # ---------------- GPU
    $gpus = @()
    try {
        $classKey = 'HKLM:\SYSTEM\CurrentControlSet\Control\Class\{4d36e968-e325-11ce-bfc1-08002be10318}'
        $regGpus = @()
        foreach ($sk in Get-ZenRegSubKeys $classKey) {
            if ($sk -notmatch '^\d{4}$') { continue }
            $p = "$classKey\$sk"
            $desc = (Read-ZenReg $p 'DriverDesc').Value
            $mem = (Read-ZenReg $p 'HardwareInformation.qwMemorySize').Value
            if (-not $mem) {
                $m2 = (Read-ZenReg $p 'HardwareInformation.MemorySize').Value
                if ($m2 -is [byte[]] -and $m2.Length -ge 4) { $mem = [BitConverter]::ToUInt32($m2, 0) }
                elseif ($null -ne $m2) { $mem = [BitConverter]::ToUInt32([BitConverter]::GetBytes([int]$m2), 0) }
            }
            $regGpus += @{ Desc = $desc; Mem = $mem }
        }
        foreach ($v in Get-CimInstance Win32_VideoController -ErrorAction Stop) {
            if ($v.Name -match 'Remote Display|Virtual Display|Parsec|Mirage|Meta Virtual|Citrix|DisplayLink|Idd') { continue }
            $rg = $regGpus | Where-Object { $_.Desc -eq $v.Name -and $_.Mem } | Select-Object -First 1
            $vram = if ($rg) { [double]$rg.Mem } else { [double][uint32]$v.AdapterRAM }
            $vendor = 'Otro'
            if ("$($v.Name) $($v.AdapterCompatibility)" -match 'NVIDIA') { $vendor = 'NVIDIA' }
            elseif ("$($v.Name) $($v.AdapterCompatibility)" -match 'AMD|Radeon|Advanced Micro') { $vendor = 'AMD' }
            elseif ("$($v.Name) $($v.AdapterCompatibility)" -match 'Intel') { $vendor = 'Intel' }
            $age = $null; if ($v.DriverDate) { $age = [int]((Get-Date) - $v.DriverDate).TotalDays }
            $friendly = $v.DriverVersion; if ($vendor -eq 'NVIDIA') { $friendly = Convert-ZenNvidiaVersion $v.DriverVersion }
            $integrated = ($vendor -eq 'Intel' -and $v.Name -notmatch 'Arc') -or ($vendor -eq 'AMD' -and $v.Name -match 'Radeon\(TM\) Graphics|Vega \d+ Graphics|Radeon Graphics$') -or $v.Name -match 'Basic Display'
            $gpus += @{
                Name = $v.Name; Vendor = $vendor; VramBytes = $vram; Driver = $v.DriverVersion; DriverFriendly = $friendly
                DriverDate = $v.DriverDate; DriverAgeDays = $age; Processor = $v.VideoProcessor; Integrated = [bool]$integrated
                Res = "$($v.CurrentHorizontalResolution)x$($v.CurrentVerticalResolution)"; Hz = $v.CurrentRefreshRate
            }
        }
    } catch { }
    $inv.Gpus = @($gpus | Sort-Object @{ Expression = { [int]$_.Integrated } }, @{ Expression = { - $_.VramBytes } })

    # ---------------- RAM
    # Canal de cada módulo según cómo lo nombra la placa:
    #   «ChannelA-DIMM0», «P0 CHANNEL A», «DIMM_A1», «A1_DIMM0», «CHANNEL B DIMM 1» → letra del canal
    #   solo «BANK 0..3» (muchos portátiles): 0-1 = canal A, 2-3 = canal B (deducido)
    function Get-ZenRamChannelOf($Slot, $Bank) {
        foreach ($t in @([string]$Slot, [string]$Bank)) {
            if ($t -match '(?i)channel\s*([A-H])\b') { return @($Matches[1].ToUpper(), $true) }
            if ($t -match '(?i)(?:^|[\s_-])DIMM[\s_-]*([A-H])\d') { return @($Matches[1].ToUpper(), $true) }
            if ($t -match '(?i)^\s*([A-H])\d[\s_-]*DIMM') { return @($Matches[1].ToUpper(), $true) }
        }
        if ([string]$Bank -match '(?i)^\s*BANK\s*(\d)\s*$') { return @($(if ([int]$Matches[1] -le 1) { 'A' } else { 'B' }), $false) }
        return @($null, $false)
    }
    try {
        $mods = @(Get-CimInstance Win32_PhysicalMemory -ErrorAction Stop)
        $slots = [int]((Get-CimInstance Win32_PhysicalMemoryArray -ErrorAction SilentlyContinue | Where-Object { $_.Use -eq 3 } | Measure-Object MemoryDevices -Sum).Sum)
        $typeMap = @{ 20 = 'DDR'; 21 = 'DDR2'; 24 = 'DDR3'; 26 = 'DDR4'; 27 = 'LPDDR'; 28 = 'LPDDR2'; 29 = 'LPDDR3'; 30 = 'LPDDR4'; 34 = 'DDR5'; 35 = 'LPDDR5' }
        $list = @()
        foreach ($m in $mods) {
            $list += @{
                Slot = $m.DeviceLocator; Bank = $m.BankLabel; CapBytes = [double]$m.Capacity; Speed = [int]$m.Speed
                Configured = [int]$m.ConfiguredClockSpeed; Manufacturer = (Get-ZenRamVendor $m.Manufacturer)
                Part = ([string]$m.PartNumber).Trim(); Type = $typeMap[[int]$m.SMBIOSMemoryType]
            }
        }
        $configured = [int](($list | ForEach-Object { $_.Configured } | Where-Object { $_ -gt 0 } | Measure-Object -Minimum).Minimum)
        $speed = [int](($list | ForEach-Object { $_.Speed } | Measure-Object -Maximum).Maximum)
        $rated = Get-ZenRamRatedSpeed @($list | ForEach-Object { $_.Part })
        $type = ($list | Where-Object { $_.Type } | Select-Object -First 1).Type
        if (-not $type) { $type = if ($configured -ge 4800) { 'DDR5' } elseif ($configured -ge 2133) { 'DDR4' } else { 'DDR' } }
        # modo de canal: simple, dual (simétrico) o dual asimétrico (flex)
        $chan = @{}; $sure = $true
        foreach ($l in $list) {
            $c = Get-ZenRamChannelOf $l.Slot $l.Bank
            $l.Channel = $c[0]
            if (-not $c[0]) { $sure = $false; continue }
            if (-not $c[1]) { $sure = $false }
            if (-not $chan.ContainsKey($c[0])) { $chan[$c[0]] = 0.0 }
            $chan[$c[0]] += $l.CapBytes
        }
        $gb = { param($b) '{0:N0} GB' -f ($b / 1GB) }
        $chMode = 'unknown'; $chText = 'No se pudo determinar'; $chDetail = 'La placa no indica en qué canal está cada módulo.'
        if ($list.Count -eq 1) {
            $chMode = 'single'; $chText = 'Canal simple (single channel)'; $chDetail = 'Con un solo módulo la CPU tiene la mitad del ancho de banda de memoria.'
        } elseif ($chan.Count -ge 2 -and @($list | Where-Object { -not $_.Channel }).Count -eq 0) {
            $caps = @($chan.Values | Sort-Object)
            $per = (@($chan.Keys | Sort-Object) | ForEach-Object { "$_ $(& $gb $chan[$_])" }) -join ' · '
            if ($caps[0] -eq $caps[-1]) { $chMode = 'dual'; $chText = 'Dual channel'; $chDetail = "Simétrico: $per." }
            else {
                $chMode = 'flex'; $chText = 'Dual channel parcial (modo flex)'
                $chDetail = "Asimétrico: $per. Solo $(& $gb ($caps[0] * 2)) funcionan en dual channel; el resto va en canal simple."
            }
            if (-not $sure) { $chText += ' (probable)' }
        } elseif ($chan.Count -eq 1 -and $list.Count -ge 2 -and @($list | Where-Object { -not $_.Channel }).Count -eq 0) {
            $chMode = 'single'; $chText = 'Canal simple (single channel)'
            $chDetail = "Todos los módulos están en el canal $(@($chan.Keys)[0]). Mueve uno a la otra ranura de color (normalmente A2 y B2) para activar dual channel."
            if (-not $sure) { $chText += ' (probable)' }
        }
        $mem = [MancoLab.Native]::GetMemory()
        $inv.Ram = @{
            ChannelMode = $chMode; ChannelText = $chText; ChannelDetail = $chDetail
            TotalBytes = [double]$mem[0]; InstalledBytes = [double](($list | ForEach-Object { $_.CapBytes } | Measure-Object -Sum).Sum)
            Modules = $list; SlotsTotal = $slots; SlotsUsed = $mods.Count; Type = $type
            Configured = $configured; Speed = $speed; Rated = $rated
        }
    } catch { $inv.Ram = @{ TotalBytes = 0; Modules = @(); SlotsUsed = 0 } }

    # ---------------- Almacenamiento
    $disks = @()
    try {
        $sysDisk = $null
        try {
            $ld = Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='$($env:SystemDrive)'" -ErrorAction Stop
            $part = Get-CimAssociatedInstance -InputObject $ld -ResultClassName Win32_DiskPartition -ErrorAction Stop | Select-Object -First 1
            if ($part) { $sysDisk = [string]$part.DiskIndex }
        } catch { }
        foreach ($d in Get-PhysicalDisk -ErrorAction Stop) {
            $rel = $null
            try { $rel = $d | Get-StorageReliabilityCounter -ErrorAction Stop } catch { }
            $media = [string]$d.MediaType
            if ([string]$d.BusType -eq 'NVMe') { $media = 'SSD NVMe' } elseif ($media -eq 'Unspecified') { $media = 'Desconocido' }
            $disks += @{
                Name = $d.FriendlyName; Media = $media; Bus = [string]$d.BusType; SizeBytes = [double]$d.Size
                Health = [string]$d.HealthStatus; Temp = $rel.Temperature; Wear = $rel.Wear; Hours = $rel.PowerOnHours
                IsSystem = ($null -ne $sysDisk -and [string]$d.DeviceId -eq $sysDisk)
            }
        }
    } catch { }
    $inv.Disks = $disks
    $vols = @()
    foreach ($dv in [IO.DriveInfo]::GetDrives()) {
        try {
            if ($dv.DriveType -ne 'Fixed' -or -not $dv.IsReady) { continue }
            $vols += @{ Letter = $dv.Name.TrimEnd('\'); Label = $dv.VolumeLabel; Total = [double]$dv.TotalSize; Free = [double]$dv.AvailableFreeSpace; Fs = $dv.DriveFormat }
        } catch { }
    }
    $inv.Volumes = $vols

    # ---------------- Pantallas
    # El nombre real de cada monitor (EDID) se empareja por su identificador de dispositivo,
    # no por orden: el orden de WMI no coincide con el de Windows y con dos monitores los
    # nombres salían cruzados.
    $names = @(); $byId = @{}
    try {
        foreach ($m in Get-CimInstance -Namespace root\wmi -ClassName WmiMonitorID -ErrorAction Stop) {
            $n = (@($m.UserFriendlyName) | Where-Object { $_ -ne 0 } | ForEach-Object { [char]$_ }) -join ''
            $mf = (@($m.ManufacturerName) | Where-Object { $_ -ne 0 } | ForEach-Object { [char]$_ }) -join ''
            $label = $(if ($n) { $n } elseif ($mf) { $mf } else { '' })
            if (-not $label) { continue }
            $names += $label
            $key = ([string]$m.InstanceName -replace '_\d+$', '').ToUpper()   # DISPLAY\GSM5B7F\5&...&UID4352
            if ($key) { $byId[$key] = $label }
        }
    } catch { }
    $displays = @()
    try {
        $i = 0
        foreach ($d in [MancoLab.Native]::GetDisplays()) {
            $mon = $d.Monitor
            $real = $null
            if ($d.MonitorPath -match '^\\\\\?\\(.+?)#\{') { $real = $byId[($Matches[1] -replace '#', '\').ToUpper()] }
            if ($real) { $mon = $real }
            elseif ((-not $mon -or $mon -match 'Generic|gen.rico|PnP') -and $names.Count -eq 1) { $mon = $names[0] }
            $displays += @{ Device = $d.Device; Adapter = $d.Adapter; Monitor = $mon; Primary = $d.Primary; Width = $d.Width; Height = $d.Height; Hz = $d.Hz; MaxHz = $d.MaxHz; NativeW = $d.NativeWidth; NativeH = $d.NativeHeight }
            $i++
        }
    } catch { }
    $inv.Displays = @($displays | Sort-Object @{ Expression = { - [int]$_.Primary } })

    # ---------------- Red
    $nets = @(Get-ZenNetAdapters)
    if ($nets.Count -eq 0) {
        # Alternativa vía WMI clásico
        try {
            foreach ($a in Get-CimInstance Win32_NetworkAdapter -Filter 'PhysicalAdapter=True' -ErrorAction Stop) {
                $up = ([int]$a.NetConnectionStatus -eq 2)
                $speed = if ($a.Speed) { '{0} Mbps' -f [math]::Round([double]$a.Speed / 1e6) } else { '' }
                $nets += @{ Name = $a.NetConnectionID; Desc = $a.Name; Speed = $speed; Status = $(if ($up) { 'Up' } else { 'Disconnected' }); Wifi = [bool]($a.Name -match 'Wi-?Fi|Wireless|WLAN|802\.11') }
            }
        } catch { }
    }
    $inv.Net = $nets

    # ---------------- Audio
    try { $inv.Audio = @(Get-CimInstance Win32_SoundDevice -ErrorAction Stop | ForEach-Object { $_.Name } | Select-Object -Unique) } catch { $inv.Audio = @() }

    # ---------------- Batería
    try {
        $b = Get-CimInstance Win32_Battery -ErrorAction Stop | Select-Object -First 1
        if ($b) { $inv.Battery = @{ Present = $true; Charge = [int]$b.EstimatedChargeRemaining; OnAC = ([int]$b.BatteryStatus -ne 1) } }
        else { $inv.Battery = @{ Present = $false } }
    } catch { $inv.Battery = @{ Present = $false } }

    # ---------------- Seguridad (VBS / HVCI)
    try {
        $dg = Get-CimInstance -Namespace 'root\Microsoft\Windows\DeviceGuard' -ClassName Win32_DeviceGuard -ErrorAction Stop
        $inv.Security = @{ Vbs = [int]$dg.VirtualizationBasedSecurityStatus; Hvci = (@($dg.SecurityServicesRunning) -contains 2) }
    } catch { $inv.Security = @{ Vbs = 0; Hvci = $false } }

    # ---------------- Energía y extras
    $inv.Power = @{ Name = (Get-ZenActiveSchemeName); Guid = (Get-ZenActiveScheme) }
    $inv.Timer = [MancoLab.Native]::GetTimerResolution()
    $inv.StartupCount = Get-ZenStartupCountQuick
    $inv.MouseAccel = ([string](Read-ZenReg 'HKCU:\Control Panel\Mouse' 'MouseSpeed').Value -ne '0')
    try { $inv.CpuTemp = $null; $tz = Get-CimInstance -Namespace root/wmi -ClassName MSAcpi_ThermalZoneTemperature -ErrorAction Stop | Select-Object -First 1; if ($tz) { $inv.CpuTemp = [math]::Round(($tz.CurrentTemperature / 10) - 273.15, 0) } } catch { }
    return $inv
}

# ----------------------------------------------------------------------------- temperaturas (CPU y discos)
# CPU: Windows no da la temperatura real del procesador sin un driver de kernel. Por orden:
#   1) LibreHardwareMonitor / OpenHardwareMonitor abiertos COMO ADMINISTRADOR → su WMI tiene el sensor real
#   2) LibreHardwareMonitor con «Servidor web remoto» activado → http://localhost:8085/data.json (sin administrador)
#   3) zona térmica ACPI de la placa → aproximada
# $r.Lhm dice qué pasó con LibreHardwareMonitor para poder explicarlo: wmi | web | noaccess | off
# Discos: contador de fiabilidad de Windows (SMART), requiere administrador.
function Get-ZenTemps {
    $r = @{ Cpu = $null; CpuSource = ''; CpuCores = @(); Disks = @(); Zones = @(); Time = Get-Date; Lhm = 'off' }
    $lhmRunning = [bool](Get-Process -Name 'LibreHardwareMonitor', 'OpenHardwareMonitor' -ErrorAction SilentlyContinue)
    foreach ($ns in 'root/LibreHardwareMonitor', 'root/OpenHardwareMonitor') {
        try {
            $sens = @(Get-CimInstance -Namespace $ns -ClassName Sensor -ErrorAction Stop | Where-Object { $_.SensorType -eq 'Temperature' })
            $cpu = @($sens | Where-Object { $_.Parent -match '/(intelcpu|amdcpu)/' })
            if ($cpu.Count) {
                $pkg = @($cpu | Where-Object { $_.Name -match 'Package|Tctl|Tdie|Average' }) | Select-Object -First 1
                if (-not $pkg) { $pkg = $cpu | Sort-Object Value -Descending | Select-Object -First 1 }
                $r.Cpu = [math]::Round([double]$pkg.Value, 0)
                $r.CpuSource = $(if ($ns -match 'Libre') { 'LibreHardwareMonitor' } else { 'OpenHardwareMonitor' })
                $r.CpuCores = @($cpu | Where-Object { $_.Name -match '^(CPU )?Core #\d+$' } | Sort-Object Name | ForEach-Object { [math]::Round([double]$_.Value, 0) })
                $r.Lhm = 'wmi'
                break
            }
        } catch { }
    }
    if ($null -eq $r.Cpu -and $lhmRunning) {
        $web = Get-ZenLhmWebTemps
        if ($web -and $null -ne $web.Cpu) { $r.Cpu = $web.Cpu; $r.CpuCores = @($web.Cores); $r.CpuSource = 'LibreHardwareMonitor'; $r.Lhm = 'web' }
        else { $r.Lhm = 'noaccess' }   # abierto, pero sin permisos de administrador y sin servidor web
    }
    try {
        foreach ($z in Get-CimInstance -ClassName Win32_PerfFormattedData_Counters_ThermalZoneInformation -ErrorAction Stop) {
            $c = [math]::Round(([double]$z.HighPrecisionTemperature / 10) - 273.15, 0)
            if ($c -gt 5 -and $c -lt 120) { $r.Zones += @{ Name = ($z.Name -replace '^\\_TZ\.', ''); Temp = $c } }
        }
    } catch { }
    if ($null -eq $r.Cpu) {
        try {
            $tz = @(Get-CimInstance -Namespace root/wmi -ClassName MSAcpi_ThermalZoneTemperature -ErrorAction Stop | ForEach-Object { [math]::Round(($_.CurrentTemperature / 10) - 273.15, 0) } | Where-Object { $_ -gt 5 -and $_ -lt 120 })
            if ($tz.Count) { $r.Cpu = ($tz | Measure-Object -Maximum).Maximum; $r.CpuSource = 'ACPI' }
        } catch { }
        if ($null -eq $r.Cpu -and $r.Zones.Count) { $r.Cpu = (@($r.Zones | ForEach-Object { $_.Temp }) | Measure-Object -Maximum).Maximum; $r.CpuSource = 'ACPI' }
    }
    try {
        foreach ($d in Get-PhysicalDisk -ErrorAction Stop) {
            $t = $null
            try { $t = (Get-StorageReliabilityCounter -PhysicalDisk $d -ErrorAction Stop).Temperature } catch { }
            $r.Disks += @{ Name = $d.FriendlyName; Temp = $(if ($t -gt 0) { [int]$t } else { $null }); Media = [string]$d.MediaType; Bus = [string]$d.BusType }
        }
    } catch { }
    return $r
}

# ----------------------------------------------------------------------------- periféricos (Etapa 9, solo lectura)
function Get-ZenPeripherals {
    $r = @{ Mice = @(); Keyboards = @(); Audio = @(); AudioVirtual = 0; Usb = 0; Problems = @(); Ok = $false }
    try {
        foreach ($d in Get-CimInstance Win32_PnPEntity -Filter "PNPClass='Mouse' OR PNPClass='Keyboard' OR PNPClass='AudioEndpoint'" -ErrorAction Stop) {
            if (-not $d.Name) { continue }
            if ([string]$d.Status -and [string]$d.Status -ne 'OK') { $r.Problems += "$($d.Name) ($($d.Status))" }
            switch ([string]$d.PNPClass) {
                'Mouse' { $r.Mice += [string]$d.Name }
                'Keyboard' { $r.Keyboards += [string]$d.Name }
                'AudioEndpoint' { if ($d.Name -match 'Voicemeeter|VB-Audio|Virtual|Steam Streaming|Broadcast|CABLE') { $r.AudioVirtual++ } else { $r.Audio += [string]$d.Name } }
            }
        }
        $r.Usb = @(Get-CimInstance Win32_USBControllerDevice -ErrorAction Stop).Count
        $r.Ok = $true
    } catch { }
    return $r
}

# Lee el «Servidor web remoto» de LibreHardwareMonitor (Opciones → Servidor web remoto → Ejecutar).
# Funciona aunque LibreHardwareMonitor no esté abierto como administrador.
function Get-ZenLhmWebTemps([int]$Port = 8085) {
    try {
        $req = [Net.WebRequest]::Create("http://127.0.0.1:$Port/data.json"); $req.Timeout = 1500
        $resp = $req.GetResponse(); try { $txt = (New-Object IO.StreamReader($resp.GetResponseStream())).ReadToEnd() } finally { $resp.Close() }
        return (ConvertFrom-ZenLhmJson $txt)
    } catch { return $null }
}

# Recorre el árbol de LibreHardwareMonitor y saca la temperatura del procesador (separado para poder probarlo)
function ConvertFrom-ZenLhmJson([string]$Json) {
    $root = $Json | ConvertFrom-Json
    $temps = New-Object System.Collections.ArrayList
    $walk = {
        param($n, [bool]$inCpu)
        $cpuHere = $inCpu -or ([string]$n.ImageURL -match 'cpu') -or ([string]$n.SensorId -match '/(intelcpu|amdcpu)/')
        $m = [regex]::Match([string]$n.Value, '(-?\d+(?:[.,]\d+)?)\s*°C')
        if ($m.Success -and $cpuHere) { [void]$temps.Add(@{ Name = [string]$n.Text; Value = [double]($m.Groups[1].Value -replace ',', '.') }) }
        foreach ($c in @($n.Children)) { if ($c) { & $walk $c $cpuHere } }
    }
    & $walk $root $false
    if (-not $temps.Count) { return @{ Cpu = $null; Cores = @() } }
    $pkg = @($temps | Where-Object { $_.Name -match 'Package|Tctl|Tdie|Average' }) | Select-Object -First 1
    if (-not $pkg) { $pkg = @($temps | Sort-Object { $_.Value } -Descending) | Select-Object -First 1 }
    $cores = @($temps | Where-Object { $_.Name -match '^(CPU )?Core #\d+$' } | Sort-Object { $_.Name } | ForEach-Object { [math]::Round($_.Value, 0) })
    return @{ Cpu = [math]::Round($pkg.Value, 0); Cores = $cores }
}

# ----------------------------------------------------------------------------- GPU en vivo
function Get-ZenNvidiaSmi {
    foreach ($p in @("$env:SystemRoot\System32\nvidia-smi.exe", "$env:ProgramFiles\NVIDIA Corporation\NVSMI\nvidia-smi.exe")) {
        if (Test-Path -LiteralPath $p) { return $p }
    }
    return $null
}

function Get-ZenGpuLoad {
    $r = @{ Load = $null; Temp = $null; MemUsed = $null; MemTotal = $null; Clock = $null; Power = $null; Fan = $null; MemClock = $null; Zones = @(); Source = $null }
    # Zonas térmicas ACPI (contador de rendimiento, no requiere drivers)
    try {
        foreach ($z in Get-CimInstance -ClassName Win32_PerfFormattedData_Counters_ThermalZoneInformation -ErrorAction Stop) {
            $c = [math]::Round(([double]$z.HighPrecisionTemperature / 10) - 273.15, 0)
            if ($c -gt 5 -and $c -lt 120) { $r.Zones += @{ Name = ($z.Name -replace '^\\_TZ\.', ''); Temp = $c } }
        }
    } catch { }
    $smi = Get-ZenNvidiaSmi
    if ($smi) {
        try {
            $line = (& $smi --query-gpu=utilization.gpu,temperature.gpu,memory.used,memory.total,clocks.gr,power.draw,fan.speed,clocks.mem --format=csv,noheader,nounits 2>$null | Select-Object -First 1)
            $v = @($line -split ',' | ForEach-Object { $_.Trim() })
            if ($v.Count -ge 5) {
                $ci = [Globalization.CultureInfo]::InvariantCulture
                $r.Load = [double]::Parse($v[0], $ci); $r.Temp = [double]::Parse($v[1], $ci)
                $r.MemUsed = [double]::Parse($v[2], $ci) * 1MB; $r.MemTotal = [double]::Parse($v[3], $ci) * 1MB
                $r.Clock = [double]::Parse($v[4], $ci)
                if ($v.Count -ge 6 -and $v[5] -match '^[\d.]+$') { $r.Power = [double]::Parse($v[5], $ci) }
                if ($v.Count -ge 7 -and $v[6] -match '^[\d.]+$') { $r.Fan = [double]::Parse($v[6], $ci) }
                if ($v.Count -ge 8 -and $v[7] -match '^[\d.]+$') { $r.MemClock = [double]::Parse($v[7], $ci) }
                $r.Source = 'nvidia-smi'
                return $r
            }
        } catch { }
    }
    try {
        $by = @{}
        foreach ($e in Get-CimInstance -ClassName Win32_PerfFormattedData_GPUPerformanceCounters_GPUEngine -ErrorAction Stop) {
            if ($e.Name -notlike '*engtype_3D*') { continue }
            $m = [regex]::Match($e.Name, 'luid_0x[0-9A-Fa-f]+_0x[0-9A-Fa-f]+')
            $k = if ($m.Success) { $m.Value } else { 'gpu' }
            if (-not $by.ContainsKey($k)) { $by[$k] = 0.0 }
            $by[$k] += [double]$e.UtilizationPercentage
        }
        if ($by.Count) { $r.Load = [math]::Min([double]100, [double](($by.Values | Measure-Object -Maximum).Maximum)); $r.Source = 'windows' }
    } catch { }
    # VRAM en cualquier marca (AMD, Intel): contadores de Windows + tamaño real de la memoria de la gráfica
    try {
        $mu = 0.0
        foreach ($a in Get-CimInstance -ClassName Win32_PerfFormattedData_GPUPerformanceCounters_GPUAdapterMemory -ErrorAction Stop) { $mu = [math]::Max($mu, [double]$a.DedicatedUsage) }
        if ($mu -gt 0) { $r.MemUsed = $mu; $r.MemTotal = Get-ZenVramTotal }
    } catch { }
    return $r
}

# Memoria de la gráfica dedicada (bytes). WMI se queda en 4 GB; el registro del driver tiene el valor real.
function Get-ZenVramTotal {
    if ($script:ZenVramTotal) { return $script:ZenVramTotal }
    $best = 0.0
    $cls = 'HKLM:\SYSTEM\CurrentControlSet\Control\Class\{4d36e968-e325-11ce-bfc1-08002be10318}'
    foreach ($k in @(Get-ZenRegSubKeys $cls | Where-Object { $_ -match '^\d{4}$' })) {
        $v = Read-ZenReg "$cls\$k" 'HardwareInformation.qwMemorySize'
        if ($v.Exists) { try { $best = [math]::Max($best, [double]$v.Value) } catch { } }
        else { $v = Read-ZenReg "$cls\$k" 'HardwareInformation.MemorySize'; if ($v.Exists -and $v.Value -is [int]) { $best = [math]::Max($best, [double][uint32]$v.Value) } }
    }
    if ($best -gt 0) { $script:ZenVramTotal = $best; return $best }
    return $null
}

# ----------------------------------------------------------------------------- diagnóstico
function Get-ZenDiagnostics($Inv, $States) {
    $d = New-Object System.Collections.ArrayList
    function Add-Diag([string]$Sev, [string]$Title, [string]$Desc, [string]$FixType = '', [string]$FixArg = '', [string]$FixLabel = '') {
        [void]$d.Add(@{ Severity = $Sev; Title = $Title; Desc = $Desc; FixType = $FixType; FixArg = $FixArg; FixLabel = $FixLabel })
    }
    if (-not $States) { $States = @{} }

    # Energía
    if ($Inv.Battery.Present -and -not $Inv.Battery.OnAC) {
        Add-Diag 'warn' 'Portátil funcionando con batería' 'Con batería la CPU y la GPU reducen su rendimiento de forma agresiva. Conecta el cargador para jugar.'
    }
    if ($States.UltimatePower -eq 'on') { Add-Diag 'ok' 'Plan de energía de alto rendimiento activo' "Plan actual: $($Inv.Power.Name)." }
    elseif ($Inv.Board.IsLaptop) { Add-Diag 'info' "Plan de energía: $($Inv.Power.Name)" 'En portátiles es mejor usar el modo de rendimiento del fabricante al jugar enchufado: el plan Máximo Rendimiento gasta batería y sube la temperatura.' }
    else { Add-Diag 'warn' 'Plan de energía no optimizado' "Usas el plan '$($Inv.Power.Name)'. En PCs de escritorio, un plan de máximo rendimiento evita que la CPU baje de frecuencia en mitad de la partida." 'tweak' 'UltimatePower' 'Activar' }

    # Pantallas
    foreach ($m in @($Inv.Displays)) {
        $label = if ($m.Monitor) { $m.Monitor } else { $m.Device }
        if ($m.MaxHz -gt ($m.Hz + 1)) {
            Add-Diag 'error' "Monitor a $($m.Hz) Hz (soporta $($m.MaxHz) Hz)" "$label está limitado a $($m.Hz) Hz. Subirlo a $($m.MaxHz) Hz hace el juego mucho más fluido y reduce el input lag." 'refresh' "$($m.Device)|$($m.MaxHz)" "Subir a $($m.MaxHz) Hz"
        } elseif ($m.Hz -gt 0) {
            Add-Diag 'ok' "Monitor a su frecuencia máxima ($($m.Hz) Hz)" "$label · $($m.Width)×$($m.Height)."
        }
        if ($m.NativeW -gt 0 -and ($m.Width * $m.Height) -lt ($m.NativeW * $m.NativeH) -and $m.Width -gt 0) {
            Add-Diag 'info' "Resolución por debajo de la nativa en $label" "Usas $($m.Width)×$($m.Height) y el panel soporta $($m.NativeW)×$($m.NativeH). Si no es intencional, revísalo en Configuración de pantalla." 'url' 'ms-settings:display' 'Abrir pantalla'
        }
    }

    # RAM
    $ram = $Inv.Ram
    if ($ram -and $ram.Configured -gt 0) {
        $isLp = ($ram.Type -match 'LP')
        if ($ram.Rated -gt 0 -and $ram.Configured -lt ($ram.Rated - 100)) {
            Add-Diag 'error' "RAM a $($ram.Configured) MT/s (certificada para $($ram.Rated) MT/s)" 'Tu memoria funciona por debajo de su velocidad. Activa el perfil XMP (Intel) o EXPO / DOCP (AMD) en la BIOS: puede dar entre un 5% y un 20% más de FPS en juegos que dependen de la CPU.'
        } elseif ($ram.Rated -gt 0) {
            Add-Diag 'ok' "RAM $($ram.Type) a su velocidad nominal ($($ram.Configured) MT/s)" 'La memoria funciona a la velocidad para la que está certificada.'
        } elseif (-not $isLp -and (($ram.Type -eq 'DDR4' -and $ram.Configured -le 2666) -or ($ram.Type -eq 'DDR5' -and $ram.Configured -le 4800))) {
            Add-Diag 'warn' "RAM $($ram.Type) a $($ram.Configured) MT/s: posible XMP / EXPO desactivado" 'La velocidad coincide con la base JEDEC. Si tus módulos son de mayor velocidad, activa XMP / EXPO en la BIOS para ganar FPS.'
        } else {
            Add-Diag 'ok' "RAM $($ram.Type) a $($ram.Configured) MT/s" 'La memoria funciona a una velocidad adecuada.'
        }
        if ($ram.SlotsUsed -eq 1 -and -not $Inv.Board.IsLaptop) {
            Add-Diag 'warn' 'Memoria RAM en canal simple' 'Con un solo módulo la CPU dispone de la mitad del ancho de banda. Añadir un segundo módulo idéntico (dual channel) mejora mucho los FPS, sobre todo con gráficos integrados.'
        } elseif ($ram.ChannelMode -eq 'single' -and $ram.SlotsUsed -ge 2) {
            Add-Diag 'warn' 'RAM en canal simple aunque tienes varios módulos' $ram.ChannelDetail
        }
        $mods = @($ram.Modules)
        $caps = @($mods | ForEach-Object { [math]::Round($_.CapBytes / 1GB) } | Select-Object -Unique)
        $parts = @($mods | ForEach-Object { $_.Part } | Select-Object -Unique)
        if ($mods.Count -ge 2 -and ($caps.Count -gt 1 -or $parts.Count -gt 1 -or ($mods.Count % 2) -eq 1)) {
            $layout = (@($mods | ForEach-Object { '{0} GB' -f [math]::Round($_.CapBytes / 1GB) }) -join ' + ')
            Add-Diag 'info' "Módulos de RAM mezclados ($layout)" 'Los módulos de distinta capacidad o modelo funcionan a la velocidad del más lento y en dual channel parcial (modo flex). Un kit de 2 módulos idénticos rinde mejor y permite activar XMP con estabilidad.'
        }
        if ($ram.TotalBytes -gt 0 -and $ram.TotalBytes -lt 15GB) {
            Add-Diag 'info' ("{0:N0} GB de RAM instalados" -f ($ram.TotalBytes / 1GB)) 'Para juegos actuales se recomiendan 16 GB o más. Cierra apps en segundo plano con Game Booster antes de jugar.' 'page' 'booster' 'Game Booster'
        }
    }

    # Disco
    $sys = @($Inv.Disks) | Where-Object { $_.IsSystem } | Select-Object -First 1
    if ($sys -and $sys.Media -eq 'HDD') {
        Add-Diag 'warn' 'Windows está instalado en un disco duro mecánico' 'Un SSD reduce drásticamente los tiempos de carga y los tirones al cargar texturas. Es la mejora de hardware con mejor relación precio/impacto.'
    }
    foreach ($dk in @($Inv.Disks)) {
        if ($dk.Health -and $dk.Health -notin 'Healthy', 'Correcto', '0') { Add-Diag 'error' "Disco con problemas de salud: $($dk.Name)" "Estado: $($dk.Health). Haz una copia de seguridad de tus datos cuanto antes." }
        if ($dk.Temp -and $dk.Temp -ge 65) { Add-Diag 'warn' "Disco caliente: $($dk.Name) a $($dk.Temp) °C" 'Las temperaturas altas reducen el rendimiento (thermal throttling) y la vida útil. Mejora la ventilación o añade un disipador.' }
    }
    $c = @($Inv.Volumes) | Where-Object { $_.Letter -eq $env:SystemDrive } | Select-Object -First 1
    if ($c -and $c.Total -gt 0) {
        $pct = $c.Free / $c.Total * 100
        if ($pct -lt 12) { Add-Diag 'warn' ("Poco espacio libre en {0} ({1:N0}%)" -f $c.Letter, $pct) 'Windows y los juegos necesitan espacio para la memoria virtual y las cachés de shaders. Libera espacio con el Limpiador.' 'page' 'cleaner' 'Abrir limpiador' }
        else { Add-Diag 'ok' ("Espacio libre suficiente en {0}" -f $c.Letter) ("{0} libres de {1}." -f (Format-ZenBytes $c.Free), (Format-ZenBytes $c.Total)) }
    }

    # GPU
    $g = @($Inv.Gpus) | Select-Object -First 1
    if ($g -and $g.DriverAgeDays) {
        $url = switch ($g.Vendor) { 'NVIDIA' { 'https://www.nvidia.com/es-la/geforce/drivers/' } 'AMD' { 'https://www.amd.com/es/support/download/drivers.html' } 'Intel' { 'https://www.intel.com/content/www/us/en/support/detect.html' } default { '' } }
        if ($g.DriverAgeDays -gt 180) {
            Add-Diag 'warn' ("Driver de GPU de hace {0} meses" -f [int]($g.DriverAgeDays / 30)) "Los drivers nuevos traen optimizaciones específicas para juegos recientes. Versión instalada: $($g.DriverFriendly)." $(if ($url) { 'url' } else { '' }) $url 'Descargar driver'
        } else {
            Add-Diag 'ok' 'Driver de GPU actualizado' "$($g.Name) · versión $($g.DriverFriendly)."
        }
    }
    if ($States.HAGS -eq 'off') { Add-Diag 'warn' 'Programación de GPU por hardware desactivada' 'Reduce la latencia de renderizado y es necesaria para la generación de fotogramas (DLSS 3/4, FSR 3).' 'tweak' 'HAGS' 'Activar' }
    if ($States.GameDVR -eq 'off') { Add-Diag 'warn' 'Grabación en segundo plano de Xbox activada' 'Game DVR graba continuamente y roba rendimiento a la GPU.' 'tweak' 'GameDVR' 'Desactivar' }
    if ($States.GameMode -eq 'off') { Add-Diag 'warn' 'Modo Juego desactivado' 'El Modo Juego da prioridad al juego y bloquea instalaciones de drivers durante la partida.' 'tweak' 'GameMode' 'Activar' }
    if ($Inv.Security.Hvci) { Add-Diag 'info' 'Integridad de memoria (VBS) activa' 'Protege el kernel pero puede costar entre un 5% y un 10% de FPS. Decide si prefieres seguridad o rendimiento.' 'tweak' 'HVCI' 'Desactivar' }

    # Entrada
    if ($States.MouseAccel -eq 'off') { Add-Diag 'warn' 'Aceleración del mouse activada' '"Mejorar precisión del puntero" hace que la distancia recorrida dependa de la velocidad del movimiento: arruina la puntería en shooters.' 'tweak' 'MouseAccel' 'Desactivar' }
    else { Add-Diag 'ok' 'Aceleración del mouse desactivada' 'El movimiento del mouse es 1:1.' }

    # Red
    $up = @($Inv.Net) | Where-Object { $_.Status -eq 'Up' }
    if ($up.Count -gt 0 -and -not ($up | Where-Object { -not $_.Wifi })) {
        Add-Diag 'info' 'Conectado por Wi-Fi' 'Un cable Ethernet ofrece menos ping, menos jitter y cero interferencias. Si no es posible, usa la banda de 5 GHz o 6 GHz.' 'page' 'network' 'Test de ping'
    }

    # Sistema
    if ($Inv.StartupCount -gt 10) { Add-Diag 'warn' "$($Inv.StartupCount) programas se inician con Windows" 'Muchos programas en el arranque consumen RAM y CPU todo el tiempo. Desactiva los que no necesitas.' 'page' 'startup' 'Gestionar' }
    $up2 = [MancoLab.Native]::UptimeSeconds()
    if ($up2 -gt 7 * 86400) { Add-Diag 'info' ("Tu PC lleva {0} días sin reiniciar" -f [int]($up2 / 86400)) 'Reiniciar libera memoria fragmentada y aplica actualizaciones pendientes. Recomendado antes de una sesión importante.' }

    $order = @{ error = 0; warn = 1; info = 2; ok = 3 }
    return @($d | Sort-Object { $order[$_.Severity] })
}

# ----------------------------------------------------------------------------- informes
function Get-ZenSpecsText($Inv) {
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.AppendLine('=== MancoLab · Especificaciones del sistema ===')
    [void]$sb.AppendLine("Equipo: $($Inv.Os.Computer)  ·  $($Inv.Board.System)")
    [void]$sb.AppendLine("Sistema: $($Inv.Os.Caption) $($Inv.Os.DisplayVersion) (build $($Inv.Os.Build).$($Inv.Os.Ubr))")
    [void]$sb.AppendLine("CPU: $($Inv.Cpu.Name)  ·  $($Inv.Cpu.Cores) núcleos / $($Inv.Cpu.Threads) hilos")
    foreach ($g in @($Inv.Gpus)) { [void]$sb.AppendLine("GPU: $($g.Name)  ·  $(Format-ZenBytes $g.VramBytes 0)  ·  driver $($g.DriverFriendly)") }
    [void]$sb.AppendLine("RAM: $(Format-ZenBytes $Inv.Ram.InstalledBytes 0) $($Inv.Ram.Type) a $($Inv.Ram.Configured) MT/s  ·  $($Inv.Ram.SlotsUsed)/$($Inv.Ram.SlotsTotal) ranuras")
    [void]$sb.AppendLine("Placa base: $($Inv.Board.Manufacturer) $($Inv.Board.Product)  ·  BIOS $($Inv.Board.BiosVersion)")
    foreach ($dk in @($Inv.Disks)) { [void]$sb.AppendLine("Disco: $($dk.Name)  ·  $($dk.Media)  ·  $(Format-ZenBytes $dk.SizeBytes 0)") }
    foreach ($m in @($Inv.Displays)) { [void]$sb.AppendLine("Pantalla: $($m.Monitor)  ·  $($m.Width)x$($m.Height) @ $($m.Hz) Hz (máx. $($m.MaxHz) Hz)") }
    foreach ($n in @($Inv.Net | Where-Object { $_.Status -eq 'Up' })) { [void]$sb.AppendLine("Red: $($n.Desc)  ·  $($n.Speed)") }
    return $sb.ToString()
}

function Export-ZenHtmlReport($Inv, $Diag, $States, [string]$Path, [string]$Extra = '', $Score = $null) {
    function ConvertTo-ZenHtmlText([object]$s) { [System.Net.WebUtility]::HtmlEncode([string]$s) }
    $rows = {
        param($pairs)
        ($pairs | ForEach-Object { "<tr><td>$(ConvertTo-ZenHtmlText $_[0])</td><td>$(ConvertTo-ZenHtmlText $_[1])</td></tr>" }) -join ''
    }
    $cards = New-Object System.Collections.ArrayList
    [void]$cards.Add("<div class='card'><h2>Procesador</h2><table>$(& $rows @(@('Modelo', $Inv.Cpu.Name), @('Núcleos / hilos', "$($Inv.Cpu.Cores) / $($Inv.Cpu.Threads)"), @('Frecuencia base', "$($Inv.Cpu.MaxClock) MHz"), @('Caché L2 / L3', "$([math]::Round($Inv.Cpu.L2/1024,1)) MB / $([math]::Round($Inv.Cpu.L3/1024,1)) MB"), @('Socket', $Inv.Cpu.Socket)))</table></div>")
    foreach ($g in @($Inv.Gpus)) {
        [void]$cards.Add("<div class='card'><h2>Tarjeta gráfica</h2><table>$(& $rows @(@('Modelo', $g.Name), @('Memoria de vídeo', (Format-ZenBytes $g.VramBytes 0)), @('Driver', $g.DriverFriendly), @('Fecha del driver', $(if ($g.DriverDate) { $g.DriverDate.ToString('dd/MM/yyyy') } else { '—' }))))</table></div>")
    }
    $mods = (@($Inv.Ram.Modules) | ForEach-Object { "<tr><td>$(ConvertTo-ZenHtmlText $_.Slot)</td><td>$(ConvertTo-ZenHtmlText (Format-ZenBytes $_.CapBytes 0)) · $(ConvertTo-ZenHtmlText $_.Manufacturer) · $(ConvertTo-ZenHtmlText $_.Part) · $(ConvertTo-ZenHtmlText $_.Configured) MT/s</td></tr>" }) -join ''
    [void]$cards.Add("<div class='card'><h2>Memoria RAM</h2><table>$(& $rows @(@('Total', (Format-ZenBytes $Inv.Ram.InstalledBytes 0)), @('Tipo', $Inv.Ram.Type), @('Velocidad', "$($Inv.Ram.Configured) MT/s"), @('Ranuras', "$($Inv.Ram.SlotsUsed) de $($Inv.Ram.SlotsTotal)")))$mods</table></div>")
    [void]$cards.Add("<div class='card'><h2>Placa base y sistema</h2><table>$(& $rows @(@('Placa base', "$($Inv.Board.Manufacturer) $($Inv.Board.Product)"), @('BIOS', "$($Inv.Board.BiosVersion)"), @('Equipo', $Inv.Board.System), @('Windows', "$($Inv.Os.Caption) $($Inv.Os.DisplayVersion)"), @('Compilación', "$($Inv.Os.Build).$($Inv.Os.Ubr)")))</table></div>")
    $dk = (@($Inv.Disks) | ForEach-Object { "<tr><td>$(ConvertTo-ZenHtmlText $_.Name)</td><td>$(ConvertTo-ZenHtmlText $_.Media) · $(ConvertTo-ZenHtmlText $_.Bus) · $(ConvertTo-ZenHtmlText (Format-ZenBytes $_.SizeBytes 0)) · $(ConvertTo-ZenHtmlText $_.Health)</td></tr>" }) -join ''
    [void]$cards.Add("<div class='card'><h2>Almacenamiento</h2><table>$dk</table></div>")
    $ds = (@($Inv.Displays) | ForEach-Object { "<tr><td>$(ConvertTo-ZenHtmlText $_.Monitor)</td><td>$(ConvertTo-ZenHtmlText $_.Width)×$(ConvertTo-ZenHtmlText $_.Height) @ $(ConvertTo-ZenHtmlText $_.Hz) Hz (máx. $(ConvertTo-ZenHtmlText $_.MaxHz) Hz)</td></tr>" }) -join ''
    [void]$cards.Add("<div class='card'><h2>Pantallas</h2><table>$ds</table></div>")

    $sevName = @{ error = 'Crítico'; warn = 'Advertencia'; info = 'Info'; ok = 'Correcto' }
    $diagHtml = (@($Diag) | ForEach-Object { "<div class='diag $($_.Severity)'><b>$(ConvertTo-ZenHtmlText $sevName[$_.Severity])</b> · $(ConvertTo-ZenHtmlText $_.Title)<br><span>$(ConvertTo-ZenHtmlText $_.Desc)</span></div>" }) -join ''
    $on = @($States.Keys | Where-Object { $States[$_] -eq 'on' }).Count

    $html = @"
<!doctype html><html lang="es"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>MancoLab · Informe del sistema</title>
<style>
:root{--bg:#07080d;--card:#0f121b;--line:#1b2030;--txt:#eef1f8;--sub:#97a0b5;--a1:#00e5ff;--a2:#7c5cff}
*{box-sizing:border-box}body{margin:0;background:radial-gradient(1200px 600px at 80% -10%,#1a1450 0,transparent 60%),var(--bg);color:var(--txt);font:14px/1.5 'Segoe UI',system-ui,sans-serif;padding:32px}
h1{margin:0;font-size:30px;background:linear-gradient(90deg,var(--a1),var(--a2));-webkit-background-clip:text;background-clip:text;color:transparent}
.sub{color:var(--sub);margin:4px 0 24px}.grid{display:grid;grid-template-columns:repeat(auto-fit,minmax(340px,1fr));gap:16px}
.card{background:var(--card);border:1px solid var(--line);border-radius:16px;padding:18px 20px}h2{font-size:13px;letter-spacing:.08em;text-transform:uppercase;color:var(--a1);margin:0 0 10px}
table{width:100%;border-collapse:collapse}td{padding:6px 0;border-bottom:1px solid var(--line);vertical-align:top}td:first-child{color:var(--sub);width:38%;padding-right:12px}
.diag{background:var(--card);border:1px solid var(--line);border-left:4px solid var(--sub);border-radius:12px;padding:12px 16px;margin-bottom:10px}.diag span{color:var(--sub)}
.error{border-left-color:#ff4d6d}.warn{border-left-color:#ffb547}.ok{border-left-color:#2ee6a6}.info{border-left-color:#00e5ff}
.score{font-size:15px;color:var(--sub);margin-bottom:28px}
.sec{margin:28px 0 12px;font-size:13px;letter-spacing:.08em;text-transform:uppercase;color:var(--a1)}.tag{font-size:10px;letter-spacing:0;text-transform:none;border:1px solid var(--line);border-radius:6px;padding:1px 6px;color:var(--sub);margin-left:6px}
.t{width:100%;border-collapse:collapse;background:var(--card);border:1px solid var(--line);border-radius:12px}.t th{text-align:left;color:var(--sub);font-weight:600;padding:8px 10px;border-bottom:1px solid var(--line)}.t td{padding:7px 10px;width:auto;color:var(--txt)}
.row{padding:6px 0;border-bottom:1px solid var(--line)}.row span{color:var(--sub);margin-right:10px}.foot{color:var(--sub);font-size:12px;margin-top:24px}
</style></head><body>
<h1>MancoLab · Informe del sistema</h1>
<div class="sub">$(ConvertTo-ZenHtmlText $Inv.Os.Computer) · generado el $(Get-Date -Format 'dd/MM/yyyy HH:mm')</div>
<div class="score">Estado del PC (salud según el diagnóstico, no mide FPS): <b>$(if ($null -ne $Score) { "$Score / 100" } else { '—' })</b> · ajustes aplicados: $on</div>
<div class="grid">$($cards -join '')</div>
<h2 class="sec">Diagnóstico<span class='tag'>Medido</span></h2>
$diagHtml
$Extra
</body></html>
"@
    [IO.File]::WriteAllText($Path, $html, (New-Object Text.UTF8Encoding $false))
    return $Path
}
