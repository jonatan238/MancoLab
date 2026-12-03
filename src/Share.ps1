# =============================================================================
#  MancoLab - Compartir configuración entre amigos (exportar / importar).
#
#  Formato: una sola línea «MANCOLAB1:<datos>» (JSON comprimido en GZip y codificado en
#  Base64), fácil de pegar por WhatsApp o Discord. El archivo .mancolab contiene lo mismo.
#  Incluye: ajustes de Windows activos, perfiles de juegos, apps del Modo Boost,
#  preferencias de MancoLab y diseño del panel. Sin datos personales ni rutas de carpetas.
# =============================================================================

$script:ZenShareSettingKeys = @('Theme', 'Accent', 'Glass', 'Animations', 'AssistantVisible', 'GameWatcher', 'Overlay', 'OverlayCorner',
    'RestorePointBeforeOptimize', 'ConfirmAdvanced', 'TimerOnStart', 'AutoUpdate')

function Export-ZenConfigText($States, $Settings, $Games, $Inventory) {
    $tweaks = @($script:ZenTweaks | Where-Object { [string]$States[$_.Id] -eq 'on' } | ForEach-Object { $_.Id })
    $prefs = [ordered]@{}
    foreach ($k in $script:ZenShareSettingKeys) { if ($Settings.ContainsKey($k)) { $prefs[$k] = $Settings[$k] } }
    $games = @()
    foreach ($g in @($Games)) {
        if (-not $g) { continue }
        $f = @{ HighPriority = $false; GpuHigh = $false; NoFso = $false }
        try { $f = Get-ZenGameFlags $g.Path } catch { }
        $games += [ordered]@{
            Name = [string]$g.Name; Process = [string]$g.Process
            HighPriority = [bool]$f.HighPriority; GpuHigh = [bool]$f.GpuHigh; NoFso = [bool]$f.NoFso
            Boost = [bool]$g.Profile.Boost; CloseApps = [bool]$g.Profile.CloseApps; Overlay = [bool]$g.Profile.Overlay
        }
    }
    $data = [ordered]@{
        Format = 'MancoLab'; Version = 1; App = $script:ZenVersion; Date = (Get-Date).ToString('yyyy-MM-dd HH:mm')
        SourceCpu = $(if ($Inventory) { "$($Inventory.Cpu.Short) · $($Inventory.Cpu.Threads) hilos" } else { '' })
        Tweaks = $tweaks; Settings = $prefs; Dashboard = $Settings.Dashboard
        BoostApps = @($Settings.BoostApps | Where-Object { $_ }); Games = $games
    }
    $json = $data | ConvertTo-Json -Depth 8 -Compress
    $raw = [Text.Encoding]::UTF8.GetBytes($json)
    $ms = New-Object IO.MemoryStream
    $gz = New-Object IO.Compression.GZipStream ($ms, [IO.Compression.CompressionMode]::Compress)
    $gz.Write($raw, 0, $raw.Length); $gz.Close()
    return 'MANCOLAB1:' + [Convert]::ToBase64String($ms.ToArray())
}

# Lee el texto (o el contenido del archivo). Acepta saltos de línea o espacios que meta
# WhatsApp al pegar, y también el JSON sin comprimir. Devuelve un hashtable o lanza error.
function ConvertFrom-ZenConfigText([string]$Text) {
    $t = ([string]$Text).Trim()
    if (-not $t) { throw 'No hay nada para importar: pega el texto o elige el archivo.' }
    $json = $null
    if ($t -match '^MANCOLAB1:(.+)$' -or $t -match '(?s)MANCOLAB1:(.+)') {
        $b64 = $Matches[1] -replace '[^A-Za-z0-9+/=]', ''
        try {
            $bytes = [Convert]::FromBase64String($b64)
            $gz = New-Object IO.Compression.GZipStream ((New-Object IO.MemoryStream (, $bytes)), [IO.Compression.CompressionMode]::Decompress)
            $rd = New-Object IO.StreamReader ($gz, [Text.Encoding]::UTF8)
            $json = $rd.ReadToEnd(); $rd.Close()
        } catch { throw 'El texto está incompleto o dañado. Pídele a tu amigo que lo copie de nuevo (completo, desde «MANCOLAB1:»).' }
    } elseif ($t.StartsWith('{')) { $json = $t }
    else { throw 'Esto no es una configuración de MancoLab. Debe empezar por «MANCOLAB1:».' }
    try { $obj = ConvertTo-ZenHashtable ($json | ConvertFrom-Json) } catch { throw 'No se pudo leer la configuración (formato inválido).' }
    if ($obj.Format -ne 'MancoLab') { throw 'Esto no es una configuración de MancoLab.' }
    if ([int]$obj.Version -gt 1) { throw 'Esta configuración es de una versión más nueva de MancoLab: actualiza primero (Ajustes y copias → Actualizaciones).' }
    foreach ($k in 'Tweaks', 'BoostApps', 'Games') { $obj[$k] = @($obj[$k] | Where-Object { $_ }) }
    $obj.Tweaks = @($obj.Tweaks | ForEach-Object { [string]$_ } | Select-Object -Unique)
    $obj.BoostApps = @($obj.BoostApps | ForEach-Object { [string]$_ } | Select-Object -Unique)
    if (-not ($obj.Settings -is [hashtable])) { $obj.Settings = @{} }
    return $obj
}
