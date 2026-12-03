# =============================================================================
#  MancoLab - Core: logging, registry, JSON storage, native loader, power helpers
#  Este archivo se carga tanto en la interfaz como en los hilos de trabajo.
# =============================================================================

$script:ZenVersion = '2.11.0'
$script:ZenAppName = 'MancoLab'

# ----------------------------------------------------------------------------- Data dir
function Get-ZenDataDir {
    if ($script:ZenDataDirCache) { return $script:ZenDataDirCache }
    $candidates = @((Join-Path $env:ProgramData 'MancoLab'), (Join-Path $env:LOCALAPPDATA 'MancoLab'))
    if ($env:MANCOLAB_DATA) { $candidates = @($env:MANCOLAB_DATA) }   # carpeta de datos alternativa (pruebas)
    foreach ($dir in $candidates) {
        try {
            if (-not (Test-Path -LiteralPath $dir)) {
                New-Item -ItemType Directory -Path $dir -Force -ErrorAction Stop | Out-Null
                # Migración desde ZENITH (versión anterior): conserva las copias de seguridad
                $old = Join-Path (Split-Path $dir -Parent) 'ZENITH'
                foreach ($f in 'backup.json', 'settings.json', 'games.json', 'zenith.log') {
                    $src = Join-Path $old $f
                    if (Test-Path -LiteralPath $src) {
                        $dst = Join-Path $dir $(if ($f -eq 'zenith.log') { 'mancolab.log' } else { $f })
                        Copy-Item -LiteralPath $src -Destination $dst -Force -ErrorAction SilentlyContinue
                    }
                }
            }
            $probe = Join-Path $dir '.probe'
            [IO.File]::WriteAllText($probe, 'ok')
            Remove-Item -LiteralPath $probe -Force -ErrorAction SilentlyContinue
            $script:ZenDataDirCache = $dir
            return $dir
        } catch { }
    }
    $script:ZenDataDirCache = $env:TEMP
    return $env:TEMP
}

# ----------------------------------------------------------------------------- Logging
function Write-ZenLog {
    param([string]$Message, [ValidateSet('info', 'ok', 'warn', 'error')][string]$Level = 'info')
    $entry = @{ Time = (Get-Date); Message = $Message; Level = $Level }
    if ($ZenSync -and $ZenSync.LogQueue) { $ZenSync.LogQueue.Enqueue($entry) }
}

function Test-ZenAdmin {
    ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
        [Security.Principal.WindowsBuiltInRole]::Administrator)
}

# ----------------------------------------------------------------------------- Native
function Initialize-ZenNative {
    if ('MancoLab.Native' -as [type]) { return }
    $src = Join-Path $ZenRoot 'src\Native.cs'
    $code = [IO.File]::ReadAllText($src)
    try {
        $hash = (Get-FileHash -LiteralPath $src -Algorithm SHA1).Hash.Substring(0, 12)
        $binDir = Join-Path (Get-ZenDataDir) 'bin'
        $dll = Join-Path $binDir "MancoLab.Native.$hash.dll"
        if (-not (Test-Path -LiteralPath $dll)) {
            if (-not (Test-Path -LiteralPath $binDir)) { New-Item -ItemType Directory -Path $binDir -Force | Out-Null }
            Add-Type -TypeDefinition $code -OutputAssembly $dll -OutputType Library -ErrorAction Stop
        }
        if (-not ('MancoLab.Native' -as [type])) { Add-Type -Path $dll -ErrorAction Stop }
    } catch {
        if (-not ('MancoLab.Native' -as [type])) { Add-Type -TypeDefinition $code }
    }
}

# ----------------------------------------------------------------------------- Formatting
function Format-ZenBytes([double]$Bytes, [int]$Decimals = 1) {
    if ($Bytes -lt 0) { return '—' }
    $units = 'B', 'KB', 'MB', 'GB', 'TB'
    $i = 0
    while ($Bytes -ge 1024 -and $i -lt $units.Count - 1) { $Bytes /= 1024; $i++ }
    if ($i -le 1) { $Decimals = 0 }
    return ('{0:N' + $Decimals + '} {1}') -f $Bytes, $units[$i]
}

function Format-ZenDuration([double]$Seconds) {
    $ts = [TimeSpan]::FromSeconds($Seconds)
    if ($ts.TotalDays -ge 1) { return '{0} d {1} h' -f [int][math]::Floor($ts.TotalDays), $ts.Hours }
    if ($ts.TotalHours -ge 1) { return '{0} h {1} min' -f $ts.Hours, $ts.Minutes }
    return '{0} min' -f [math]::Max(1, $ts.Minutes)
}

# ----------------------------------------------------------------------------- Registry
function Get-ZenRegHive([string]$Path) {
    if ($Path -notmatch '^(HKLM|HKCU|HKCR|HKU):\\(.+)$') { throw "Ruta de registro no válida: $Path" }
    $hive = switch ($Matches[1]) {
        'HKLM' { [Microsoft.Win32.RegistryHive]::LocalMachine }
        'HKCU' { [Microsoft.Win32.RegistryHive]::CurrentUser }
        'HKCR' { [Microsoft.Win32.RegistryHive]::ClassesRoot }
        'HKU' { [Microsoft.Win32.RegistryHive]::Users }
    }
    $base = [Microsoft.Win32.RegistryKey]::OpenBaseKey($hive, [Microsoft.Win32.RegistryView]::Registry64)
    return @{ Base = $base; Sub = $Matches[2] }
}

function Read-ZenReg([string]$Path, [string]$Name) {
    $r = @{ Exists = $false; Value = $null; Kind = $null }
    try {
        $h = Get-ZenRegHive $Path
        $key = $h.Base.OpenSubKey($h.Sub, $false)
        if ($key) {
            try {
                if ($key.GetValueNames() -contains $Name) {
                    $r.Exists = $true
                    $r.Kind = [string]$key.GetValueKind($Name)
                    $r.Value = $key.GetValue($Name, $null, [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
                }
            } finally { $key.Close() }
        }
        $h.Base.Close()
    } catch { }
    return $r
}

function Write-ZenReg([string]$Path, [string]$Name, $Value, [string]$Kind = 'DWord') {
    $h = Get-ZenRegHive $Path
    try {
        $key = $h.Base.CreateSubKey($h.Sub)
        if (-not $key) { throw "No se pudo abrir $Path" }
        try {
            $k = [Microsoft.Win32.RegistryValueKind]$Kind
            # (sin 'switch': su salida desenrollaría los arrays de bytes / cadenas)
            if ($Kind -eq 'DWord') { $key.SetValue($Name, [int]$Value, $k) }
            elseif ($Kind -eq 'QWord') { $key.SetValue($Name, [long]$Value, $k) }
            elseif ($Kind -eq 'Binary') { [byte[]]$bytes = @($Value | ForEach-Object { [byte]$_ }); $key.SetValue($Name, $bytes, $k) }
            elseif ($Kind -eq 'MultiString') { [string[]]$strs = @($Value | ForEach-Object { [string]$_ }); $key.SetValue($Name, $strs, $k) }
            else { $key.SetValue($Name, [string]$Value, $k) }
        } finally { $key.Close() }
    } finally { $h.Base.Close() }
}

function Remove-ZenReg([string]$Path, [string]$Name) {
    try {
        $h = Get-ZenRegHive $Path
        $key = $h.Base.OpenSubKey($h.Sub, $true)
        if ($key) { try { $key.DeleteValue($Name, $false) } finally { $key.Close() } }
        $h.Base.Close()
    } catch { }
}

function Get-ZenRegSubKeys([string]$Path) {
    try {
        $h = Get-ZenRegHive $Path
        $key = $h.Base.OpenSubKey($h.Sub, $false)
        if (-not $key) { return @() }
        try { return @($key.GetSubKeyNames()) } finally { $key.Close(); $h.Base.Close() }
    } catch { return @() }
}

function Get-ZenRegValueNames([string]$Path) {
    try {
        $h = Get-ZenRegHive $Path
        $key = $h.Base.OpenSubKey($h.Sub, $false)
        if (-not $key) { return @() }
        try { return @($key.GetValueNames()) } finally { $key.Close(); $h.Base.Close() }
    } catch { return @() }
}

function Test-ZenValueEqual($A, $B) {
    if ($null -eq $A -and $null -eq $B) { return $true }
    if ($null -eq $A -or $null -eq $B) { return $false }
    if ($A -is [array] -or $B -is [array]) {
        $a1 = @($A); $b1 = @($B)
        if ($a1.Count -ne $b1.Count) { return $false }
        for ($i = 0; $i -lt $a1.Count; $i++) { if ([string]$a1[$i] -ne [string]$b1[$i]) { return $false } }
        return $true
    }
    return ([string]$A -eq [string]$B)
}

function ConvertFrom-ZenStoredValue($Value, [string]$Kind) {
    if ($null -eq $Value) { return $null }
    if ($Kind -eq 'DWord') { return [int]$Value }
    if ($Kind -eq 'QWord') { return [long]$Value }
    if ($Kind -eq 'Binary') { return , ([byte[]]@($Value | ForEach-Object { [byte]$_ })) }
    if ($Kind -eq 'MultiString') { return , ([string[]]@($Value)) }
    return [string]$Value
}

# ----------------------------------------------------------------------------- JSON storage
function ConvertTo-ZenHashtable($Obj) {
    if ($null -eq $Obj) { return $null }
    if ($Obj -is [System.Collections.IDictionary]) {
        $h = @{}
        foreach ($k in $Obj.Keys) { $h[$k] = ConvertTo-ZenHashtable $Obj[$k] }
        return $h
    }
    if ($Obj -is [System.Management.Automation.PSCustomObject]) {
        $h = @{}
        foreach ($p in $Obj.PSObject.Properties) { $h[$p.Name] = ConvertTo-ZenHashtable $p.Value }
        return $h
    }
    if ($Obj -is [array]) {
        $list = New-Object System.Collections.ArrayList
        foreach ($i in $Obj) { [void]$list.Add((ConvertTo-ZenHashtable $i)) }
        return , $list.ToArray()
    }
    return $Obj
}

# Archivos que guardan valores originales de Windows o decisiones del usuario: se conserva siempre la versión
# anterior (.bak) y, si uno se daña, se recupera de ella en lugar de empezar de cero en silencio.
$script:ZenCriticalJson = @('backup.json', 'gameflags.json', 'settings.json')

function Read-ZenJson([string]$Name, $Default = @{}) {
    $file = Join-Path (Get-ZenDataDir) $Name
    if (-not (Test-Path -LiteralPath $file)) { return $Default }
    $critical = ($script:ZenCriticalJson -contains $Name)
    try { $txt = [IO.File]::ReadAllText($file, [Text.Encoding]::UTF8) }
    catch {
        # bloqueado o sin permiso: en un archivo crítico se detiene la operación (devolver vacío haría que se sobrescriba)
        Write-ZenLog "No se pudo leer $Name : $($_.Exception.Message)" 'error'
        if ($critical) { throw "No se pudo leer $Name (puede que otro programa lo tenga abierto). No se cambió nada." }
        return $Default
    }
    $bad = $false; $h = $null
    if (-not $txt.Trim()) { $bad = $critical }
    else { try { $h = ConvertTo-ZenHashtable ($txt | ConvertFrom-Json -ErrorAction Stop) } catch { $bad = $true } }
    if (-not $bad) { if ($null -eq $h) { return $Default }; return $h }
    return (Repair-ZenJson $Name $Default)
}

# Archivo dañado: se aparta (no se borra) y se intenta recuperar la última versión buena (.bak)
function Repair-ZenJson([string]$Name, $Default) {
    $file = Join-Path (Get-ZenDataDir) $Name
    $kept = "$file.danado-$((Get-Date).ToString('yyyyMMdd-HHmmss'))"
    try { Move-Item -LiteralPath $file -Destination $kept -Force -ErrorAction Stop }
    catch { try { Copy-Item -LiteralPath $file -Destination $kept -Force -ErrorAction Stop } catch { } }
    $bak = "$file.bak"
    if (Test-Path -LiteralPath $bak) {
        try {
            $h = ConvertTo-ZenHashtable ([IO.File]::ReadAllText($bak, [Text.Encoding]::UTF8) | ConvertFrom-Json -ErrorAction Stop)
            if ($null -ne $h) {
                Copy-Item -LiteralPath $bak -Destination $file -Force -ErrorAction Stop
                Write-ZenLog "$Name estaba dañado: se recuperó la copia anterior. El archivo dañado se guardó como $(Split-Path $kept -Leaf)" 'warn'
                return $h
            }
        } catch { }
    }
    Write-ZenLog "$Name estaba dañado y no había una copia buena. Se guardó como $(Split-Path $kept -Leaf)" 'error'
    return $Default
}

function Save-ZenJson([string]$Name, $Data) {
    $dir = Get-ZenDataDir
    $file = Join-Path $dir $Name
    $tmp = "$file.tmp"
    $json = ConvertTo-Json -InputObject $Data -Depth 12
    # nunca se guarda algo que luego no se pueda leer
    try { $null = $json | ConvertFrom-Json -ErrorAction Stop } catch { throw "No se guardó $Name : los datos no son válidos ($($_.Exception.Message))" }
    [IO.File]::WriteAllText($tmp, $json, (New-Object Text.UTF8Encoding $false))
    $bak = $(if ($script:ZenCriticalJson -contains $Name) { "$file.bak" } else { $null })   # versión anterior de los archivos críticos
    # sustitución atómica: nunca hay un instante sin archivo (antes se borraba y luego se movía:
    # un cierre o una lectura en ese momento perdía la copia de seguridad)
    for ($i = 0; $i -lt 5; $i++) {
        try {
            if (Test-Path -LiteralPath $file) { [IO.File]::Replace($tmp, $file, $bak) } else { [IO.File]::Move($tmp, $file) }
            return
        } catch { Start-Sleep -Milliseconds 60 }
    }
    Copy-Item -LiteralPath $tmp -Destination $file -Force
    Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue
}

function Read-ZenSettings {
    $s = Read-ZenJson 'settings.json' @{}
    $defaults = @{
        RestorePointBeforeOptimize = $true; ConfirmAdvanced = $true; BoostApps = @(); TimerOnStart = $false
        Theme = 'dark'; Accent = 'none'; AutoUpdate = $true; LastUpdateCheck = ''; AiDay = ''; AiCount = 0; Glass = $false; Animations = $true; LastVersion = ''; GmAuto = $true; GmPriority = $true; GmAffinity = $true; GmPause = $true; GmRamAuto = $true; GmStutter = $true; GmTempAlert = $true; AssistantVisible = $true; GameWatcher = $true; Overlay = $true; OverlayCorner = 'tl'; InfoMode = 'simple'
        Dashboard = $null
    }
    # v2.1: el vidrio pasa a estar desactivado por defecto (rendimiento); quien lo quiera lo activa
    if (-not $s.ContainsKey('SettingsVer')) { $s['Glass'] = $false; $s['SettingsVer'] = 2 }
    foreach ($k in 'Shortcuts', 'AutoTheme', 'LightTime', 'DarkTime', 'WolDevices') { [void]$s.Remove($k) }
    foreach ($k in $defaults.Keys) { if (-not $s.ContainsKey($k)) { $s[$k] = $defaults[$k] } }
    return $s
}

# ----------------------------------------------------------------------------- Power plans
$script:ZenGuidRx = '[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}'
$script:ZenSchemeName = 'MancoLab Ultimate Performance'
$script:ZenGuidBalanced = '381b4222-f694-41f0-9685-ff5bb260df2e'
$script:ZenGuidHighPerf = '8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c'
$script:ZenGuidUltimateBase = 'e9a42b02-d5df-448d-aa00-03f14749eb61'

function Get-ZenActiveScheme {
    $out = (& powercfg.exe /getactivescheme 2>$null | Out-String)
    $m = [regex]::Match($out, $script:ZenGuidRx)
    if ($m.Success) { return $m.Value.ToLower() }
    return $null
}

function Get-ZenActiveSchemeName {
    $out = (& powercfg.exe /getactivescheme 2>$null | Out-String)
    $m = [regex]::Match($out, '\(([^)]+)\)')
    if ($m.Success) { return $m.Groups[1].Value.Trim() }
    return 'Desconocido'
}

function Get-ZenSchemes {
    $list = @()
    foreach ($line in (& powercfg.exe /list 2>$null)) {
        $m = [regex]::Match([string]$line, "($script:ZenGuidRx)\s+\(([^)]+)\)")
        if ($m.Success) { $list += @{ Guid = $m.Groups[1].Value.ToLower(); Name = $m.Groups[2].Value.Trim() } }
    }
    return $list
}

function Get-ZenUltimateScheme([switch]$Create) {
    $existing = Get-ZenSchemes | Where-Object { $_.Name -eq $script:ZenSchemeName -or $_.Name -eq 'ZENITH Ultimate Performance' } | Select-Object -First 1
    if ($existing) { return $existing.Guid }
    if (-not $Create) { return $null }
    $out = (& powercfg.exe -duplicatescheme $script:ZenGuidUltimateBase 2>&1 | Out-String)
    $m = [regex]::Match($out, $script:ZenGuidRx)
    if ($m.Success) {
        $g = $m.Value.ToLower()
        & powercfg.exe -changename $g $script:ZenSchemeName 'Plan de maximo rendimiento creado por MancoLab' | Out-Null
        return $g
    }
    # Fallback: plan de alto rendimiento clasico
    return $script:ZenGuidHighPerf
}

function Set-ZenActiveScheme([string]$Guid) {
    & powercfg.exe -setactive $Guid 2>&1 | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "No se pudo activar el plan de energía $Guid" }
}

function Test-ZenHighPerfActive {
    $g = Get-ZenActiveScheme
    if (-not $g) { return $false }
    if ($g -eq $script:ZenGuidHighPerf) { return $true }
    $name = Get-ZenActiveSchemeName
    return ($name -match 'MancoLab|ZENITH|Ultimate|M.ximo rendimiento|Alto rendimiento|High performance|Bitsum|Ultra')
}

function Get-ZenPowerValue([string]$Sub, [string]$Setting) {
    $out = (& powercfg.exe /qh scheme_current $Sub $Setting 2>$null | Out-String)
    $hex = @([regex]::Matches($out, '0x([0-9a-fA-F]{8})') | ForEach-Object { [Convert]::ToInt64($_.Groups[1].Value, 16) })
    if ($hex.Count -ge 2) { return $hex[$hex.Count - 2] }
    return $null
}

function Set-ZenPowerValue([string]$Sub, [string]$Setting, [int]$Value, [switch]$AlsoDC) {
    & powercfg.exe /setacvalueindex scheme_current $Sub $Setting $Value 2>&1 | Out-Null
    if ($AlsoDC) { & powercfg.exe /setdcvalueindex scheme_current $Sub $Setting $Value 2>&1 | Out-Null }
    & powercfg.exe /setactive scheme_current 2>&1 | Out-Null
}

# ----------------------------------------------------------------------------- Network adapters
# Consulta CIM directa: no depende de las propiedades de script del módulo NetAdapter,
# que pueden no cargarse cuando varios hilos importan el módulo a la vez.
function Get-ZenNetAdapters([switch]$UpOnly) {
    $list = @()
    for ($try = 0; $try -lt 2; $try++) {
        try {
            foreach ($a in Get-CimInstance -Namespace 'root/StandardCimv2' -ClassName MSFT_NetAdapter -ErrorAction Stop) {
                if ($a.Virtual -eq $true) { continue }
                if (-not ($a.HardwareInterface -or $a.ConnectorPresent)) { continue }
                $up = ([int]$a.InterfaceOperationalStatus -eq 1) -or ([int]$a.MediaConnectState -eq 1 -and [int]$a.InterfaceOperationalStatus -ne 2)
                if ($UpOnly -and -not $up) { continue }
                $bps = [double]$a.Speed
                $speed = ''
                if ($bps -ge 1e9) { $speed = '{0:0.#} Gbps' -f ($bps / 1e9) } elseif ($bps -gt 0) { $speed = '{0:0} Mbps' -f ($bps / 1e6) }
                $wifi = ([int]$a.NdisPhysicalMedium -eq 9) -or ([string]$a.InterfaceDescription -match 'Wi-?Fi|Wireless|WLAN|802\.11')
                $list += @{ Name = [string]$a.Name; ifIndex = [int]$a.InterfaceIndex; Desc = [string]$a.InterfaceDescription; Up = [bool]$up
                    Status = $(if ($up) { 'Up' } else { 'Desconectado' }); Speed = $speed; Wifi = [bool]$wifi }
            }
            return $list
        } catch { Start-Sleep -Milliseconds 400 }
    }
    return $list
}

# ----------------------------------------------------------------------------- Services
function Get-ZenServiceStart([string]$Name) {
    $p = "HKLM:\SYSTEM\CurrentControlSet\Services\$Name"
    $s = Read-ZenReg $p 'Start'
    if (-not $s.Exists) { return $null }
    $d = Read-ZenReg $p 'DelayedAutostart'
    switch ([int]$s.Value) {
        2 { if ($d.Exists -and [int]$d.Value -eq 1) { return 'delayed' } else { return 'auto' } }
        3 { return 'manual' }
        4 { return 'disabled' }
        default { return 'other' }
    }
}

function Set-ZenServiceStart([string]$Name, [string]$Mode) {
    $map = @{ auto = 'auto'; delayed = 'delayed-auto'; manual = 'demand'; disabled = 'disabled' }
    if (-not $map.ContainsKey($Mode)) { return }
    & sc.exe config $Name start= $map[$Mode] 2>&1 | Out-Null
    if ($Mode -eq 'disabled') { Stop-Service -Name $Name -Force -ErrorAction SilentlyContinue }
}
