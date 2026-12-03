# =============================================================================
#  MancoLab - Limpieza de archivos y memoria RAM
# =============================================================================

$script:ZenCleanTargets = @(
    @{ Id = 'usertemp'; Icon = 'E8B7'; Default = $true; Name = 'Temporales del usuario'
        Desc = 'Archivos temporales de programas e instaladores.'
        Paths = { @($env:TEMP) } }
    @{ Id = 'wintemp'; Icon = 'E770'; Default = $true; Name = 'Temporales de Windows'
        Desc = 'Carpeta Temp del sistema.'
        Paths = { @("$env:SystemRoot\Temp") } }
    @{ Id = 'shader'; Icon = 'E1E4'; Default = $false; Name = 'Caché de shaders (DirectX / NVIDIA / AMD / Intel)'
        Desc = 'Solo si tienes fallos gráficos tras actualizar el driver. Borrarla provoca tirones las primeras 2-3 partidas mientras los juegos la reconstruyen.'
        Paths = { @("$env:LOCALAPPDATA\D3DSCache", "$env:LOCALAPPDATA\NVIDIA\DXCache", "$env:LOCALAPPDATA\NVIDIA\GLCache", "$env:ProgramData\NVIDIA Corporation\NV_Cache",
                "$env:LOCALAPPDATA\AMD\DxCache", "$env:LOCALAPPDATA\AMD\DxcCache", "$env:LOCALAPPDATA\AMD\GLCache", "$env:LOCALAPPDATA\AMD\VkCache", "$env:LOCALAPPDATA\Intel\ShaderCache") } }
    @{ Id = 'wu'; Icon = 'E896'; Default = $true; Name = 'Caché de Windows Update'
        Desc = 'Instaladores de actualizaciones ya aplicadas.'
        Paths = { @("$env:SystemRoot\SoftwareDistribution\Download") }
        Before = { Stop-Service -Name wuauserv, bits -Force -ErrorAction SilentlyContinue }
        After = { Start-Service -Name wuauserv -ErrorAction SilentlyContinue } }
    @{ Id = 'delivery'; Icon = 'EBD3'; Default = $true; Name = 'Caché de Optimización de distribución'
        Desc = 'Copias de actualizaciones compartidas por P2P.'
        Paths = { @("$env:SystemRoot\ServiceProfiles\NetworkService\AppData\Local\Microsoft\Windows\DeliveryOptimization\Cache") }
        Custom = { try { Delete-DeliveryOptimizationCache -Force -ErrorAction Stop } catch { } } }
    @{ Id = 'dumps'; Icon = 'E783'; Default = $true; Name = 'Volcados de memoria e informes de errores'
        Desc = 'Minidumps, crash dumps y reportes de errores de Windows.'
        Paths = { @("$env:LOCALAPPDATA\CrashDumps", "$env:ProgramData\Microsoft\Windows\WER\ReportArchive", "$env:ProgramData\Microsoft\Windows\WER\ReportQueue", "$env:SystemRoot\Minidump", "$env:SystemRoot\LiveKernelReports") }
        Files = { @("$env:SystemRoot\MEMORY.DMP") } }
    @{ Id = 'thumbs'; Icon = 'E91B'; Default = $false; Name = 'Caché de miniaturas e iconos'
        Desc = 'Windows la regenera automáticamente. Útil si ves miniaturas incorrectas.'
        Paths = { @() }
        Files = { @(Get-ChildItem -Path "$env:LOCALAPPDATA\Microsoft\Windows\Explorer" -Filter '*cache_*.db' -Force -ErrorAction SilentlyContinue | ForEach-Object { $_.FullName }) } }
    @{ Id = 'logs'; Icon = 'E9F9'; Default = $true; Name = 'Registros antiguos del sistema'
        Desc = 'Logs de instalación y servicio de Windows (CBS, DISM).'
        Paths = { @("$env:SystemRoot\Logs\CBS", "$env:SystemRoot\Logs\DISM", "$env:SystemRoot\Logs\MeasuredBoot") } }
    @{ Id = 'launchers'; Icon = 'E7FC'; Default = $false; Name = 'Caché web de launchers y Discord'
        Desc = 'Caché de navegador interno de Steam, Epic Games, Battle.net y Discord. Cierra esas apps antes.'
        Paths = { @("$env:LOCALAPPDATA\Steam\htmlcache", "$env:LOCALAPPDATA\EpicGamesLauncher\Saved\webcache", "$env:LOCALAPPDATA\EpicGamesLauncher\Saved\webcache_4147", "$env:LOCALAPPDATA\EpicGamesLauncher\Saved\webcache_4430",
                "$env:APPDATA\discord\Cache", "$env:APPDATA\discord\Code Cache", "$env:APPDATA\discord\GPUCache", "$env:LOCALAPPDATA\Battle.net\BrowserCache", "$env:ProgramData\Battle.net\Agent\data\cache") } }
    @{ Id = 'browsers'; Icon = 'E774'; Default = $false; Name = 'Caché de navegadores'
        Desc = 'Chrome, Edge, Brave, Opera GX y Firefox. No borra contraseñas ni historial. Cierra los navegadores antes.'
        Paths = {
            $p = @()
            foreach ($root in @("$env:LOCALAPPDATA\Google\Chrome\User Data", "$env:LOCALAPPDATA\Microsoft\Edge\User Data", "$env:LOCALAPPDATA\BraveSoftware\Brave-Browser\User Data")) {
                if (Test-Path -LiteralPath $root) {
                    foreach ($prof in Get-ChildItem -LiteralPath $root -Directory -ErrorAction SilentlyContinue | Where-Object { $_.Name -eq 'Default' -or $_.Name -like 'Profile *' }) {
                        $p += Join-Path $prof.FullName 'Cache'; $p += Join-Path $prof.FullName 'Code Cache'; $p += Join-Path $prof.FullName 'GPUCache'
                    }
                }
            }
            $p += "$env:APPDATA\Opera Software\Opera GX Stable\Cache"
            foreach ($prof in Get-ChildItem -LiteralPath "$env:LOCALAPPDATA\Mozilla\Firefox\Profiles" -Directory -ErrorAction SilentlyContinue) { $p += Join-Path $prof.FullName 'cache2' }
            $p
        } }
    @{ Id = 'recycle'; Icon = 'E74D'; Default = $true; Name = 'Papelera de reciclaje'
        Desc = 'Vacía la papelera de todas las unidades.'
        Paths = { @() }
        Measure = {
            $sum = 0.0
            foreach ($dv in [IO.DriveInfo]::GetDrives()) {
                if ($dv.DriveType -ne 'Fixed' -or -not $dv.IsReady) { continue }
                $rb = Join-Path $dv.RootDirectory.FullName '$Recycle.Bin'
                if (Test-Path -LiteralPath $rb) { $s = (Get-ChildItem -LiteralPath $rb -Recurse -Force -File -ErrorAction SilentlyContinue | Measure-Object Length -Sum).Sum; if ($s) { $sum += $s } }
            }
            $sum
        }
        Custom = { Clear-RecycleBin -Force -ErrorAction SilentlyContinue } }
)

function Test-ZenSafeCleanPath([string]$Path) {
    if (-not $Path -or $Path.Length -lt 8) { return $false }
    $full = [IO.Path]::GetFullPath($Path).TrimEnd('\')
    $forbidden = @($env:SystemRoot, "$env:SystemRoot\System32", $env:ProgramData, $env:LOCALAPPDATA, $env:APPDATA, $env:USERPROFILE, $env:ProgramFiles, ${env:ProgramFiles(x86)}, "$env:SystemDrive") |
        Where-Object { $_ } | ForEach-Object { $_.TrimEnd('\') }
    return -not ($forbidden -contains $full)
}

function Get-ZenFolderSize([string]$Path) {
    if (-not (Test-Path -LiteralPath $Path)) { return 0.0 }
    $s = (Get-ChildItem -LiteralPath $Path -Recurse -Force -File -ErrorAction SilentlyContinue | Measure-Object Length -Sum).Sum
    if ($s) { return [double]$s } else { return 0.0 }
}

function Get-ZenCleanTargetSize($t) {
    if ($t.Measure) { return [double](& $t.Measure) }
    $sum = 0.0
    foreach ($p in @(& $t.Paths)) { if ($p -and (Test-ZenSafeCleanPath $p)) { $sum += Get-ZenFolderSize $p } }
    if ($t.Files) { foreach ($f in @(& $t.Files)) { if ($f -and (Test-Path -LiteralPath $f)) { $sum += (Get-Item -LiteralPath $f -Force -ErrorAction SilentlyContinue).Length } } }
    return $sum
}

function Get-ZenCleanScan {
    $ErrorActionPreference = 'SilentlyContinue'
    $res = @{}
    foreach ($t in $script:ZenCleanTargets) {
        $ZenSync.CleanStep = $t.Name
        try { $res[$t.Id] = Get-ZenCleanTargetSize $t } catch { $res[$t.Id] = 0.0 }
    }
    $ZenSync.CleanStep = $null
    return $res
}

function Invoke-ZenClean([string[]]$Ids) {
    $ErrorActionPreference = 'SilentlyContinue'
    $freed = 0.0
    $details = @{}
    foreach ($id in $Ids) {
        $t = $script:ZenCleanTargets | Where-Object { $_.Id -eq $id } | Select-Object -First 1
        if (-not $t) { continue }
        $ZenSync.CleanStep = $t.Name
        $before = 0.0; try { $before = Get-ZenCleanTargetSize $t } catch { }
        try {
            if ($t.Before) { $null = & $t.Before }
            foreach ($p in @(& $t.Paths)) {
                if (-not $p -or -not (Test-ZenSafeCleanPath $p) -or -not (Test-Path -LiteralPath $p)) { continue }
                Get-ChildItem -LiteralPath $p -Force -ErrorAction SilentlyContinue | ForEach-Object {
                    Remove-Item -LiteralPath $_.FullName -Recurse -Force -ErrorAction SilentlyContinue
                }
            }
            if ($t.Files) { foreach ($f in @(& $t.Files)) { if ($f) { Remove-Item -LiteralPath $f -Force -ErrorAction SilentlyContinue } } }
            if ($t.Custom) { $null = & $t.Custom }
        } catch { Write-ZenLog "Limpieza '$($t.Name)': $($_.Exception.Message)" 'warn' }
        finally { if ($t.After) { $null = & $t.After } }
        $after = 0.0; try { $after = Get-ZenCleanTargetSize $t } catch { }
        $f = [math]::Max([double]0, [double]($before - $after))
        $details[$id] = $f
        $freed += $f
    }
    $ZenSync.CleanStep = $null
    Write-ZenLog ("Limpieza completada: {0} liberados" -f (Format-ZenBytes $freed)) 'ok'
    return @{ Freed = $freed; Details = $details }
}

function Invoke-ZenRamClean([string]$Mode = 'standby') {
    $before = [MancoLab.Native]::GetMemory()[1]
    $codes = @()
    if ($Mode -eq 'full') {
        $codes += [MancoLab.Native]::MemoryCommand(2)   # vaciar working sets
        $codes += [MancoLab.Native]::MemoryCommand(3)   # vaciar lista modificada
    }
    $codes += [MancoLab.Native]::MemoryCommand(4)       # purgar lista standby
    Start-Sleep -Milliseconds 400
    $after = [MancoLab.Native]::GetMemory()[1]
    $ok = ($codes | Where-Object { $_ -eq 0 }).Count -gt 0
    $freed = [math]::Max([double]0, [double]($after - $before))
    if ($ok) { Write-ZenLog ("Memoria liberada: {0}" -f (Format-ZenBytes $freed)) 'ok' }
    else { Write-ZenLog ('No se pudo liberar la memoria (código {0:X})' -f $codes[-1]) 'warn' }
    return @{ Ok = $ok; Freed = $freed; Codes = $codes }
}
