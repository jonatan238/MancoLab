# =============================================================================
#  MancoLab - Game Booster, procesos, programas de inicio y perfiles por juego
# =============================================================================

$script:ZenBoostCandidates = @(
    @{ Exe = 'OneDrive'; Name = 'OneDrive'; Default = $true }
    @{ Exe = 'Teams'; Name = 'Microsoft Teams (clásico)'; Default = $true }
    @{ Exe = 'ms-teams'; Name = 'Microsoft Teams'; Default = $true }
    @{ Exe = 'Skype'; Name = 'Skype'; Default = $true }
    @{ Exe = 'PhoneExperienceHost'; Name = 'Vincular al teléfono'; Default = $true }
    @{ Exe = 'Widgets'; Name = 'Widgets'; Default = $true }
    @{ Exe = 'WidgetService'; Name = 'Servicio de Widgets'; Default = $true }
    @{ Exe = 'Copilot'; Name = 'Copilot'; Default = $true }
    @{ Exe = 'GoogleDriveFS'; Name = 'Google Drive'; Default = $true }
    @{ Exe = 'Dropbox'; Name = 'Dropbox'; Default = $true }
    @{ Exe = 'iCloudServices'; Name = 'iCloud'; Default = $true }
    @{ Exe = 'AdobeARM'; Name = 'Adobe Updater'; Default = $true }
    @{ Exe = 'Creative Cloud'; Name = 'Adobe Creative Cloud'; Default = $true }
    @{ Exe = 'CCXProcess'; Name = 'Adobe CCX'; Default = $true }
    @{ Exe = 'AdobeCollabSync'; Name = 'Adobe Collab Sync'; Default = $true }
    @{ Exe = 'MicrosoftEdgeUpdate'; Name = 'Actualizador de Edge'; Default = $true }
    @{ Exe = 'GoogleUpdate'; Name = 'Actualizador de Google'; Default = $true }
    @{ Exe = 'CompPkgSrv'; Name = 'Component Package Support'; Default = $false }
    @{ Exe = 'Spotify'; Name = 'Spotify'; Default = $false }
    @{ Exe = 'Discord'; Name = 'Discord'; Default = $false }
    @{ Exe = 'msedge'; Name = 'Microsoft Edge'; Default = $false }
    @{ Exe = 'chrome'; Name = 'Google Chrome'; Default = $false }
    @{ Exe = 'firefox'; Name = 'Firefox'; Default = $false }
    @{ Exe = 'opera'; Name = 'Opera / Opera GX'; Default = $false }
    @{ Exe = 'steamwebhelper'; Name = 'Steam (navegador interno)'; Default = $false }
    @{ Exe = 'EpicWebHelper'; Name = 'Epic (navegador interno)'; Default = $false }
)

$script:ZenProtectedProcs = @('System', 'Idle', 'Registry', 'smss', 'csrss', 'wininit', 'winlogon', 'services', 'lsass', 'lsaiso', 'svchost', 'dwm', 'fontdrvhost',
    'Memory Compression', 'Secure System', 'audiodg', 'MsMpEng', 'NisSrv', 'SecurityHealthService', 'spoolsv', 'sihost', 'ctfmon', 'explorer', 'conhost', 'dllhost',
    'RuntimeBroker', 'SearchHost', 'StartMenuExperienceHost', 'ShellExperienceHost', 'TextInputHost', 'WmiPrvSE', 'taskhostw', 'powershell', 'pwsh', 'LsaIso', 'MpDefenderCoreService', 'vmmem', 'vmcompute',
    # antitrampas: cerrarlos rompe el juego o puede verse como manipulación → nunca se finalizan desde MancoLab
    'vgc', 'vgtray', 'EasyAntiCheat', 'EasyAntiCheat_EOS', 'EasyAntiCheat_Setup', 'BEService', 'BEService_x64', 'BattlEye', 'FACEIT', 'FACEITService', 'faceit-ac',
    'EAAntiCheat.GameService', 'EAAntiCheat.GameServiceLauncher', 'GameGuard', 'GameMon', 'GameMon64', 'xigncode', 'nProtect', 'mhyprot2', 'ACE-Tray', 'SGuardSvc64', 'SGuard64')

# ----------------------------------------------------------------------------- procesos
function Get-ZenProcesses([int]$Top = 30) {
    $list = @()
    $procs = Get-Process -ErrorAction SilentlyContinue | Sort-Object WorkingSet64 -Descending
    $grouped = $procs | Group-Object ProcessName | ForEach-Object {
        $first = $_.Group | Select-Object -First 1
        $path = $null; try { $path = $first.Path } catch { }
        $title = ($_.Group | Where-Object { $_.MainWindowTitle } | Select-Object -First 1).MainWindowTitle
        @{
            Name = $_.Name; Count = $_.Count; Ids = @($_.Group | ForEach-Object { $_.Id })
            Bytes = [double](($_.Group | Measure-Object WorkingSet64 -Sum).Sum); Path = $path; Title = $title
            Protected = ($script:ZenProtectedProcs -contains $_.Name); Priority = [string]$first.PriorityClass
        }
    }
    $list = @($grouped | Sort-Object { - $_.Bytes } | Select-Object -First $Top)
    return $list
}

function Stop-ZenProcessByName([string]$Name) {
    if ($script:ZenProtectedProcs -contains $Name) { throw "El proceso '$Name' está protegido" }
    $p = @(Get-Process -Name $Name -ErrorAction SilentlyContinue)
    $p | Stop-Process -Force -ErrorAction SilentlyContinue
    return $p.Count
}

function Set-ZenProcessPriority([string]$Name, [string]$Priority = 'High') {
    $n = 0
    foreach ($p in Get-Process -Name $Name -ErrorAction SilentlyContinue) { try { $p.PriorityClass = $Priority; $n++ } catch { } }
    return $n
}

function Get-ZenRunningBoostApps {
    $names = @(Get-Process -ErrorAction SilentlyContinue | ForEach-Object { $_.ProcessName } | Select-Object -Unique)
    $res = @()
    foreach ($c in $script:ZenBoostCandidates) {
        if ($names -contains $c.Exe) {
            $mem = [double]((Get-Process -Name $c.Exe -ErrorAction SilentlyContinue | Measure-Object WorkingSet64 -Sum).Sum)
            $res += @{ Exe = $c.Exe; Name = $c.Name; Default = $c.Default; Bytes = $mem }
        }
    }
    return $res
}

# ----------------------------------------------------------------------------- modo boost
function Start-ZenBoost([string[]]$CloseApps) {
    $res = @{ Closed = @(); PrevScheme = $null; Freed = 0.0 }
    foreach ($exe in @($CloseApps)) {
        if (-not $exe) { continue }
        try { if ((Stop-ZenProcessByName $exe) -gt 0) { $res.Closed += $exe } } catch { }
    }
    try {
        $res.PrevScheme = Get-ZenActiveScheme
        if (-not (Test-ZenHighPerfActive)) { Set-ZenActiveScheme (Get-ZenUltimateScheme -Create) } else { $res.PrevScheme = $null }
    } catch { Write-ZenLog "Boost: no se pudo cambiar el plan de energía ($($_.Exception.Message))" 'warn' }
    try { Clear-DnsClientCache -ErrorAction SilentlyContinue } catch { }
    # 2.7: ya no se purga la RAM aquí (vaciar la caché sin motivo empeora más de lo que ayuda);
    # la memoria se vigila durante la partida y solo se libera si hay una razón técnica
    Write-ZenLog ("Modo Boost activado: {0} apps cerradas" -f $res.Closed.Count) 'ok'
    return $res
}

function Stop-ZenBoost([string]$PrevScheme) {
    if ($PrevScheme) { try { Set-ZenActiveScheme $PrevScheme } catch { } }
    Write-ZenLog 'Modo Boost desactivado' 'info'
    return @{ Ok = $true }
}

# ----------------------------------------------------------------------------- preparar para jugar y cerrar MancoLab
# Deja el PC listo para jugar SIN MancoLab abierto (para equipos justos). Todo lo que cambia queda anotado y se deshace
# la próxima vez que se abre MancoLab. Los servicios solo se detienen (no se desactivan): si reinicias, vuelven solos.
function Start-ZenPrepForGame([string[]]$CloseApps, [string[]]$GamePaths) {
    $st = @{ Date = (Get-Date).ToString('s'); Closed = @(); PrevScheme = $null; Svc = @(); Prio = @() }
    foreach ($exe in @($CloseApps)) { if ($exe) { try { if ((Stop-ZenProcessByName $exe) -gt 0) { $st.Closed += $exe } } catch { } } }
    try { if (-not (Test-ZenHighPerfActive)) { $st.PrevScheme = Get-ZenActiveScheme; Set-ZenActiveScheme (Get-ZenUltimateScheme -Create) } } catch { Write-ZenLog "Preparar: no se pudo cambiar el plan de energía ($($_.Exception.Message))" 'warn' }
    foreach ($s in $script:ZenPauseServices) {
        try {
            $svc = Get-Service -Name $s.N -ErrorAction Stop
            if ($svc.Status -eq 'Running' -and [string]$svc.StartType -ne 'Disabled') { Stop-Service -Name $s.N -Force -ErrorAction Stop -WarningAction SilentlyContinue; $st.Svc += $s.N }
        } catch { }
    }
    # prioridad alta guardada en Windows para cada juego: se aplica sola al abrirlo, sin MancoLab
    foreach ($p in @($GamePaths)) {
        if (-not $p) { continue }
        $cur = Read-ZenReg "$script:ZenIfeo\$([IO.Path]::GetFileName($p))\PerfOptions" 'CpuPriorityClass'
        if (-not ($cur.Exists -and [int]$cur.Value -eq 3)) { try { Set-ZenGameFlag $p 'HighPriority' $true; $st.Prio += $p } catch { } }
    }
    Write-ZenLog "Preparado para jugar: $(@($st.Closed).Count) apps cerradas, $(@($st.Svc).Count) servicios en pausa, $(@($st.Prio).Count) juego(s) en prioridad alta" 'ok'
    return $st
}

function Undo-ZenPrepForGame($St) {
    $r = @{ Ok = $true; Svc = 0 }
    foreach ($n in @($St.Svc)) { if ($n) { try { Start-Service -Name $n -ErrorAction Stop -WarningAction SilentlyContinue; $r.Svc++ } catch { } } }
    if ($St.PrevScheme) { try { Set-ZenActiveScheme $St.PrevScheme } catch { $r.Ok = $false } }
    foreach ($p in @($St.Prio)) { if ($p) { try { Set-ZenGameFlag $p 'HighPriority' $false } catch { $r.Ok = $false } } }
    Write-ZenLog 'Se deshizo la preparación para jugar' 'info'
    return $r
}

# ----------------------------------------------------------------------------- programas de inicio
function Get-ZenExeFromCommand([string]$Cmd) {
    if (-not $Cmd) { return $null }
    $c = [Environment]::ExpandEnvironmentVariables($Cmd.Trim())
    $m = [regex]::Match($c, '^"([^"]+)"')
    if ($m.Success) { return $m.Groups[1].Value }
    $m = [regex]::Match($c, '^(.+?\.(exe|bat|cmd|lnk|vbs|ps1))(\s|$)', 'IgnoreCase')
    if ($m.Success) { return $m.Groups[1].Value }
    return ($c -split '\s+')[0]
}

function Get-ZenStartupItems {
    $items = @()
    $approvedBase = 'Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved'
    $sources = @(
        @{ Key = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'; Approved = "HKCU:\$approvedBase\Run"; Scope = 'Usuario' }
        @{ Key = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run'; Approved = "HKLM:\$approvedBase\Run"; Scope = 'Todos los usuarios' }
        @{ Key = 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Run'; Approved = "HKLM:\$approvedBase\Run32"; Scope = 'Todos (32 bits)' }
    )
    foreach ($s in $sources) {
        foreach ($name in Get-ZenRegValueNames $s.Key) {
            if (-not $name) { continue }
            $cmd = [string](Read-ZenReg $s.Key $name).Value
            $ap = Read-ZenReg $s.Approved $name
            $enabled = $true
            if ($ap.Exists -and $ap.Value -is [byte[]] -and $ap.Value.Length -gt 0) { $enabled = (($ap.Value[0] -band 1) -eq 0) }
            $items += @{ Name = $name; Command = $cmd; Exe = (Get-ZenExeFromCommand $cmd); Scope = $s.Scope; Approved = $s.Approved; ValueName = $name; Enabled = $enabled; Type = 'Registro' }
        }
    }
    $folders = @(
        @{ Path = [Environment]::GetFolderPath('Startup'); Approved = "HKCU:\$approvedBase\StartupFolder"; Scope = 'Usuario' }
        @{ Path = [Environment]::GetFolderPath('CommonStartup'); Approved = "HKLM:\$approvedBase\StartupFolder"; Scope = 'Todos los usuarios' }
    )
    foreach ($f in $folders) {
        if (-not $f.Path -or -not (Test-Path -LiteralPath $f.Path)) { continue }
        foreach ($file in Get-ChildItem -LiteralPath $f.Path -File -Force -ErrorAction SilentlyContinue) {
            if ($file.Name -eq 'desktop.ini') { continue }
            $ap = Read-ZenReg $f.Approved $file.Name
            $enabled = $true
            if ($ap.Exists -and $ap.Value -is [byte[]] -and $ap.Value.Length -gt 0) { $enabled = (($ap.Value[0] -band 1) -eq 0) }
            $target = $file.FullName
            if ($file.Extension -eq '.lnk') {
                try { $sh = New-Object -ComObject WScript.Shell; $target = $sh.CreateShortcut($file.FullName).TargetPath } catch { }
            }
            $items += @{ Name = [IO.Path]::GetFileNameWithoutExtension($file.Name); Command = $file.FullName; Exe = $target; Scope = $f.Scope; Approved = $f.Approved; ValueName = $file.Name; Enabled = $enabled; Type = 'Carpeta Inicio' }
        }
    }
    foreach ($it in $items) {
        $it.Publisher = $null
        try { if ($it.Exe -and (Test-Path -LiteralPath $it.Exe)) { $it.Publisher = (Get-Item -LiteralPath $it.Exe).VersionInfo.CompanyName } } catch { }
    }
    return @($items | Sort-Object { -[int]$_.Enabled }, { $_.Name })
}

function Set-ZenStartupItem([string]$Approved, [string]$ValueName, [bool]$Enable) {
    if ($Enable) {
        $bytes = [byte[]](2, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0)
    } else {
        $ft = [BitConverter]::GetBytes([DateTime]::Now.ToFileTime())
        $bytes = [byte[]](@(3, 0, 0, 0) + @($ft))
    }
    Write-ZenReg $Approved $ValueName $bytes 'Binary'
    Write-ZenLog ("Inicio: '{0}' {1}" -f $ValueName, $(if ($Enable) { 'habilitado' } else { 'deshabilitado' })) 'info'
}

# ----------------------------------------------------------------------------- perfiles por juego
$script:ZenIfeo = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Image File Execution Options'
$script:ZenGpuPref = 'HKCU:\Software\Microsoft\DirectX\UserGpuPreferences'
$script:ZenLayers = 'HKCU:\Software\Microsoft\Windows NT\CurrentVersion\AppCompatFlags\Layers'

function Get-ZenGameFlags([string]$Path) {
    $exe = [IO.Path]::GetFileName($Path)
    $prio = Read-ZenReg "$script:ZenIfeo\$exe\PerfOptions" 'CpuPriorityClass'
    $gpu = Read-ZenReg $script:ZenGpuPref $Path
    $lay = Read-ZenReg $script:ZenLayers $Path
    return @{
        HighPriority = ($prio.Exists -and [int]$prio.Value -eq 3)
        GpuHigh      = ($gpu.Exists -and [string]$gpu.Value -match 'GpuPreference=2')
        NoFso        = ($lay.Exists -and [string]$lay.Value -match 'DISABLEDXMAXIMIZEDWINDOWEDMODE')
    }
}

# Copias de los perfiles por juego (archivo propio para no competir con backup.json, que escriben los trabajos en segundo plano)
function Get-ZenGameFlagStore { $s = Read-ZenJson 'gameflags.json' @{}; if (-not ($s -is [hashtable])) { $s = @{} }; return $s }
function Get-ZenGameFlagBackups { $s = Get-ZenGameFlagStore; return @($s.Keys) }

# Guarda el valor que había ANTES de que MancoLab lo cambiara (solo la primera vez)
function Save-ZenGameFlagBackup([string]$Key, [string]$RegPath, [string]$Name) {
    $s = Get-ZenGameFlagStore
    if ($s.ContainsKey($Key)) { return }
    $cur = Read-ZenReg $RegPath $Name
    $s[$Key] = @{ P = $RegPath; N = $Name; Existed = [bool]$cur.Exists; Value = $(if ($cur.Exists) { [string]$cur.Value } else { $null }); Kind = $(if ($cur.Kind) { [string]$cur.Kind } else { '' }); Date = (Get-Date).ToString('s') }
    Save-ZenJson 'gameflags.json' $s
}

# Devuelve exactamente lo que había; si no hay copia (cambio anterior a 2.7), borra el valor como antes
function Restore-ZenGameFlagBackup([string]$Key, [string]$RegPath, [string]$Name) {
    $s = Get-ZenGameFlagStore
    $b = $s[$Key]
    if ($b) {
        if ($b.Existed) { Write-ZenReg $b.P $b.N $(if ($b.Kind -eq 'DWord') { [int]$b.Value } else { [string]$b.Value }) $(if ($b.Kind) { $b.Kind } else { 'String' }) }
        else { Remove-ZenReg $b.P $b.N }
        [void]$s.Remove($Key); Save-ZenJson 'gameflags.json' $s
    } else { Remove-ZenReg $RegPath $Name }
}

function Restore-ZenGameFlagsAll {
    $s = Get-ZenGameFlagStore
    foreach ($k in @($s.Keys)) { $b = $s[$k]; try { Restore-ZenGameFlagBackup $k $b.P $b.N } catch { } }
    if ($s.Count) { Write-ZenLog "Perfiles de juego restaurados ($($s.Count) valores)" 'info' }
}

function Set-ZenGameFlag([string]$Path, [string]$Flag, [bool]$On) {
    $exe = [IO.Path]::GetFileName($Path)
    switch ($Flag) {
        'HighPriority' {
            $rp = "$script:ZenIfeo\$exe\PerfOptions"; $key = "prio|$exe"
            if ($On) { Save-ZenGameFlagBackup $key $rp 'CpuPriorityClass'; Write-ZenReg $rp 'CpuPriorityClass' 3 'DWord' }
            else { Restore-ZenGameFlagBackup $key $rp 'CpuPriorityClass' }
        }
        'GpuHigh' {
            $key = "gpu|$Path"
            if ($On) { Save-ZenGameFlagBackup $key $script:ZenGpuPref $Path; Write-ZenReg $script:ZenGpuPref $Path 'GpuPreference=2;' 'String' }
            else { Restore-ZenGameFlagBackup $key $script:ZenGpuPref $Path }
        }
        'NoFso' {
            $cur = [string](Read-ZenReg $script:ZenLayers $Path).Value
            $tokens = @($cur -split '\s+' | Where-Object { $_ -and $_ -ne '~' -and $_ -ne 'DISABLEDXMAXIMIZEDWINDOWEDMODE' })
            if ($On) { $tokens += 'DISABLEDXMAXIMIZEDWINDOWEDMODE' }
            if ($tokens.Count -gt 0) { Write-ZenReg $script:ZenLayers $Path ('~ ' + ($tokens -join ' ')) 'String' }
            else { Remove-ZenReg $script:ZenLayers $Path }
        }
    }
    Write-ZenLog ("Juego {0}: {1} = {2}" -f $exe, $Flag, $On) 'info'
}

function Read-ZenGames { @(@(Read-ZenJson 'games.json' @()) | Where-Object { $_ -and $_.Path } | ForEach-Object { ConvertTo-ZenGame $_ }) }
function Save-ZenGames($Games) { Save-ZenJson 'games.json' @($Games) }
