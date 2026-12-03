# =============================================================================
#  MancoLab - Desinstalador avanzado: lista de programas, desinstalación y
#  búsqueda de restos (carpetas y claves de registro) al terminar
# =============================================================================

$script:ZenUninstallRoots = @(
    'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall',
    'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall',
    'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall'
)

# ----------------------------------------------------------------------------- apps preinstaladas (2.10)
# Solo apps que se pueden volver a instalar desde Microsoft Store. Las de Xbox NO están: rompen Game Pass.
# Se quitan solo para el usuario actual (no se toca la imagen de Windows), así que no afecta a otras cuentas.
#   Pick = $true -> viene marcada (no la usa casi nadie)
$script:ZenBloatApps = @(
    @{ Pkg = 'Microsoft.BingNews'; Name = 'Noticias'; Pick = $true }
    @{ Pkg = 'Microsoft.GetHelp'; Name = 'Obtener ayuda'; Pick = $true }
    @{ Pkg = 'Microsoft.Getstarted'; Name = 'Consejos (Introducción)'; Pick = $true }
    @{ Pkg = 'Microsoft.MicrosoftSolitaireCollection'; Name = 'Microsoft Solitaire'; Pick = $true }
    @{ Pkg = 'Microsoft.WindowsFeedbackHub'; Name = 'Centro de opiniones'; Pick = $true }
    @{ Pkg = 'Microsoft.WindowsMaps'; Name = 'Mapas'; Pick = $true }
    @{ Pkg = 'Clipchamp.Clipchamp'; Name = 'Clipchamp (editor de vídeo)'; Pick = $true }
    @{ Pkg = 'Microsoft.ZuneVideo'; Name = 'Películas y TV'; Pick = $true }
    @{ Pkg = 'Microsoft.549981C3F5F10'; Name = 'Cortana'; Pick = $true }
    @{ Pkg = 'Microsoft.Microsoft3DViewer'; Name = 'Visor 3D'; Pick = $true }
    @{ Pkg = 'Microsoft.MixedReality.Portal'; Name = 'Portal de realidad mixta'; Pick = $true }
    @{ Pkg = 'Microsoft.BingSearch'; Name = 'Búsqueda de Bing'; Pick = $true }
    @{ Pkg = 'Microsoft.BingWeather'; Name = 'El Tiempo'; Pick = $false }
    @{ Pkg = 'Microsoft.People'; Name = 'Contactos'; Pick = $false }
    @{ Pkg = 'Microsoft.MicrosoftOfficeHub'; Name = 'Microsoft 365 (Office)'; Pick = $false }
    @{ Pkg = 'Microsoft.Todos'; Name = 'Microsoft To Do'; Pick = $false }
    @{ Pkg = 'Microsoft.PowerAutomateDesktop'; Name = 'Power Automate'; Pick = $false }
    @{ Pkg = 'MicrosoftCorporationII.QuickAssist'; Name = 'Asistencia rápida'; Pick = $false }
    @{ Pkg = 'MSTeams'; Name = 'Microsoft Teams'; Pick = $false }
    @{ Pkg = 'MicrosoftTeams'; Name = 'Microsoft Teams (personal)'; Pick = $false }
    @{ Pkg = 'Microsoft.YourPhone'; Name = 'Enlace Móvil'; Pick = $false }
    @{ Pkg = 'Microsoft.OutlookForWindows'; Name = 'Outlook (nuevo)'; Pick = $false }
    @{ Pkg = 'Microsoft.Windows.DevHome'; Name = 'Dev Home'; Pick = $false }
    @{ Pkg = 'Microsoft.MSPaint'; Name = 'Paint 3D'; Pick = $false }
    @{ Pkg = 'Microsoft.SkypeApp'; Name = 'Skype'; Pick = $false }
)

# Cuáles de la lista están instaladas para este usuario
function Get-ZenBloatApps {
    $have = @{}
    try { foreach ($p in @(Get-AppxPackage -ErrorAction Stop)) { if (-not $have.ContainsKey($p.Name)) { $have[$p.Name] = $p.PackageFullName } } } catch { return @() }
    $out = @()
    foreach ($a in $script:ZenBloatApps) {
        if ($have.ContainsKey($a.Pkg)) { $out += @{ Pkg = $a.Pkg; Name = $a.Name; Pick = [bool]$a.Pick; Full = $have[$a.Pkg] } }
    }
    return , $out
}

# Quita las apps indicadas (solo nombres de la lista; nunca otra cosa)
function Remove-ZenBloatApps([string[]]$Pkgs) {
    $allowed = @($script:ZenBloatApps | ForEach-Object { $_.Pkg })
    $res = @()
    foreach ($n in @($Pkgs)) {
        if ($allowed -notcontains $n) { continue }
        $label = ($script:ZenBloatApps | Where-Object { $_.Pkg -eq $n } | Select-Object -First 1).Name
        try {
            $pk = @(Get-AppxPackage -Name $n -ErrorAction Stop)
            foreach ($p in $pk) { Remove-AppxPackage -Package $p.PackageFullName -ErrorAction Stop }
            $res += @{ Pkg = $n; Name = $label; Ok = $true }
        } catch { $res += @{ Pkg = $n; Name = $label; Ok = $false; Error = $_.Exception.Message } }
    }
    return , $res
}

function Get-ZenInstalledPrograms {
    $list = @()
    $seen = @{}
    foreach ($root in $script:ZenUninstallRoots) {
        foreach ($k in Get-ZenRegSubKeys $root) {
            $p = "$root\$k"
            $name = [string](Read-ZenReg $p 'DisplayName').Value
            if (-not $name) { continue }
            if ((Read-ZenReg $p 'SystemComponent').Value -eq 1) { continue }
            if ((Read-ZenReg $p 'ParentKeyName').Value) { continue }
            if ($name -match '^(Update for|Security Update|Hotfix)|\(KB\d+\)') { continue }
            $un = [string](Read-ZenReg $p 'UninstallString').Value
            if (-not $un) { continue }
            $key = "$name|$((Read-ZenReg $p 'DisplayVersion').Value)"
            if ($seen.ContainsKey($key)) { continue }
            $seen[$key] = $true
            $size = (Read-ZenReg $p 'EstimatedSize').Value
            $date = [string](Read-ZenReg $p 'InstallDate').Value
            $icon = [string](Read-ZenReg $p 'DisplayIcon').Value
            $icon = ($icon -replace '^"', '' -replace '",?-?\d*$', '' -replace ',-?\d+$', '').Trim()
            $list += @{
                Name = $name; Publisher = [string](Read-ZenReg $p 'Publisher').Value; Version = [string](Read-ZenReg $p 'DisplayVersion').Value
                SizeBytes = $(if ($size) { [double]$size * 1KB } else { 0 })
                Date = $(if ($date -match '^\d{8}$') { "$($date.Substring(6,2))/$($date.Substring(4,2))/$($date.Substring(0,4))" } else { '' })
                Uninstall = $un; Quiet = [string](Read-ZenReg $p 'QuietUninstallString').Value
                Location = [string](Read-ZenReg $p 'InstallLocation').Value; Icon = $icon; RegKey = $p
            }
        }
    }
    return @($list | Sort-Object { $_.Name })
}

function Split-ZenCommand([string]$Cmd) {
    $c = $Cmd.Trim()
    if ($c -match '^"([^"]+)"\s*(.*)$') { return @($Matches[1], $Matches[2]) }
    $m = [regex]::Match($c, '^(.+?\.exe)\s*(.*)$', 'IgnoreCase')
    if ($m.Success) { return @($m.Groups[1].Value, $m.Groups[2].Value) }
    return @($c, '')
}

function Invoke-ZenUninstall($Program) {
    $cmd = $Program.Uninstall
    try {
        if ($cmd -match 'msiexec' -and $cmd -match '\{[0-9A-Fa-f\-]{36}\}') {
            $guid = $Matches[0]
            $p = Start-Process -FilePath 'msiexec.exe' -ArgumentList "/x $guid" -PassThru -ErrorAction Stop
        } else {
            $parts = Split-ZenCommand $cmd
            $p = Start-Process -FilePath $parts[0] -ArgumentList $parts[1] -PassThru -ErrorAction Stop
        }
        $p.WaitForExit()
        # Muchos desinstaladores lanzan un proceso hijo y salen: esperar unos segundos más
        $deadline = (Get-Date).AddMinutes(30)
        do {
            Start-Sleep -Seconds 2
            $busy = @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -match '^(Au_|Un_A|unins\d*|uninstall|msiexec)' -and $_.Id -ne $PID })
        } while ($busy.Count -gt 0 -and (Get-Date) -lt $deadline)
        $still = Test-Path ($Program.RegKey -replace '^HKLM:', 'Registry::HKEY_LOCAL_MACHINE' -replace '^HKCU:', 'Registry::HKEY_CURRENT_USER')
        Write-ZenLog "Desinstalador de '$($Program.Name)' finalizado$(if ($still) { ' (el programa sigue registrado)' })" 'info'
        return @{ Ok = $true; StillInstalled = $still; Leftovers = @(Find-ZenLeftovers $Program) }
    } catch {
        Write-ZenLog "No se pudo desinstalar '$($Program.Name)': $($_.Exception.Message)" 'error'
        return @{ Ok = $false; Error = $_.Exception.Message; Leftovers = @() }
    }
}

function Find-ZenLeftovers($Program) {
    $res = @()
    $names = @($Program.Name, ($Program.Name -replace '\s+\d+(\.\d+)*.*$', '' -replace '\s*\(.*\)\s*', '').Trim()) | Where-Object { $_ -and $_.Length -ge 3 } | Select-Object -Unique
    $pub = ($Program.Publisher -replace ',?\s*(Inc|LLC|Ltd|GmbH|Corporation|Corp|S\.A\.|Co)\.?$', '').Trim()
    $protected = @($env:ProgramFiles, ${env:ProgramFiles(x86)}, $env:ProgramData, $env:APPDATA, $env:LOCALAPPDATA, $env:SystemRoot, $env:USERPROFILE, "$env:USERPROFILE\Documents") |
        Where-Object { $_ } | ForEach-Object { $_.TrimEnd('\') }
    $dirs = @()
    if ($Program.Location) { $dirs += $Program.Location.TrimEnd('\') }
    foreach ($base in @($env:ProgramFiles, ${env:ProgramFiles(x86)}, $env:ProgramData, $env:APPDATA, $env:LOCALAPPDATA, "$env:LOCALAPPDATA\Programs")) {
        if (-not $base) { continue }
        foreach ($n in $names) { $dirs += (Join-Path $base $n) }
        if ($pub -and $pub.Length -ge 3) { foreach ($n in $names) { $dirs += (Join-Path (Join-Path $base $pub) $n) } }
    }
    foreach ($d in ($dirs | Select-Object -Unique)) {
        if (-not $d -or $protected -contains $d.TrimEnd('\') -or $d.Length -lt 12) { continue }
        if (Test-Path -LiteralPath $d -PathType Container) {
            $size = (Get-ChildItem -LiteralPath $d -Recurse -Force -File -ErrorAction SilentlyContinue | Measure-Object Length -Sum).Sum
            $res += @{ Type = 'Carpeta'; Path = $d; Bytes = [double]$size }
        }
    }
    $regs = @()
    foreach ($hive in 'HKCU:\Software', 'HKLM:\SOFTWARE', 'HKLM:\SOFTWARE\WOW6432Node') {
        foreach ($n in $names) {
            $regs += "$hive\$n"
            if ($pub -and $pub.Length -ge 3) { $regs += "$hive\$pub\$n" }
        }
    }
    foreach ($r in ($regs | Select-Object -Unique)) {
        $h = Get-ZenRegHive $r
        $key = $h.Base.OpenSubKey($h.Sub, $false)
        if ($key) { $key.Close(); $res += @{ Type = 'Registro'; Path = $r; Bytes = 0 } }
        $h.Base.Close()
    }
    return $res
}

function Remove-ZenLeftovers([object[]]$Items) {
    Add-Type -AssemblyName Microsoft.VisualBasic
    $ok = 0
    $backupDir = Join-Path (Get-ZenDataDir) 'registro-eliminado'
    foreach ($it in $Items) {
        try {
            if ($it.Type -eq 'Carpeta') {
                [Microsoft.VisualBasic.FileIO.FileSystem]::DeleteDirectory($it.Path, 'OnlyErrorDialogs', 'SendToRecycleBin')
            } else {
                if (-not (Test-Path -LiteralPath $backupDir)) { New-Item -ItemType Directory -Path $backupDir -Force | Out-Null }
                $native = $it.Path -replace '^HKLM:\\', 'HKLM\' -replace '^HKCU:\\', 'HKCU\'
                $file = Join-Path $backupDir (($native -replace '[\\:/ ]', '_') + "_$(Get-Date -Format 'yyyyMMddHHmmss').reg")
                & reg.exe export $native $file /y 2>&1 | Out-Null
                & reg.exe delete $native /f 2>&1 | Out-Null
            }
            $ok++
        } catch { Write-ZenLog "No se pudo eliminar $($it.Path): $($_.Exception.Message)" 'warn' }
    }
    Write-ZenLog "Restos eliminados: $ok (carpetas a la papelera, registro respaldado en $backupDir)" 'ok'
    return @{ Removed = $ok; BackupDir = $backupDir }
}
