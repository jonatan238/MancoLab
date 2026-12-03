# =============================================================================
#  MancoLab - Juegos: detección, perfiles, sesiones, cuellos de botella y
#  recomendaciones de ajustes dentro de cada juego
# =============================================================================

$script:ZenExeExclude = 'unins|setup|install|crash|report|redist|vcredist|dxsetup|launcher|helper|updater|update|benchmark|config|editor|easyanticheat|eac_|beservice|battleye|unitycrashhandler|cef|webhelper|dotnet|python|7z|prereq|overlay|uploader|diagnostic|bugsplat|vc_|directx|physx|oalinst|touchup|cleanup|repair|server|tool'

function Find-ZenGameExe([string]$Dir, [string]$Hint) {
    if (-not $Dir -or -not (Test-Path -LiteralPath $Dir)) { return $null }
    $exes = @(Get-ChildItem -LiteralPath $Dir -Filter *.exe -Recurse -Depth 4 -File -ErrorAction SilentlyContinue |
            Where-Object { $_.BaseName -notmatch $script:ZenExeExclude -and $_.Length -gt 300KB })
    if ($exes.Count -eq 0) { return $null }
    $h = ($Hint -replace '[^a-zA-Z0-9]', '').ToLower()
    $scored = foreach ($e in $exes) {
        $n = ($e.BaseName -replace '[^a-zA-Z0-9]', '').ToLower()
        $score = [math]::Log($e.Length)
        if ($h -and $n -and ($h.Contains($n) -or $n.Contains($h))) { $score += 12 }
        if ($e.FullName -match '\\(Binaries\\Win64|bin\\x64|x64|Win64)\\') { $score += 3 }
        if ($e.BaseName -match 'Shipping') { $score += 4 }
        [pscustomobject]@{ Path = $e.FullName; Score = $score }
    }
    return ($scored | Sort-Object Score -Descending | Select-Object -First 1).Path
}

function New-ZenGameRecord([string]$Name, [string]$Path, [string]$Source, [string]$Launch = '', [string]$Process = '') {
    if (-not $Process) { $Process = [IO.Path]::GetFileNameWithoutExtension($Path) }
    return @{
        Id = ([guid]::NewGuid().ToString('N').Substring(0, 10)); Name = $Name; Path = $Path; Process = $Process
        Launch = $Launch; Source = $Source; Added = (Get-Date).ToString('yyyy-MM-dd')
        Profile = @{ HighPriority = $true; GpuHigh = $true; NoFso = $false; Boost = $true; CloseApps = $true; Overlay = $true }
        Sessions = @()
    }
}

function Get-ZenSteamLibraries {
    $root = (Read-ZenReg 'HKCU:\Software\Valve\Steam' 'SteamPath').Value
    if (-not $root) { $root = (Read-ZenReg 'HKLM:\SOFTWARE\WOW6432Node\Valve\Steam' 'InstallPath').Value }
    if (-not $root) { return @() }
    $root = $root -replace '/', '\'
    $libs = @($root)
    $vdf = Join-Path $root 'steamapps\libraryfolders.vdf'
    if (Test-Path -LiteralPath $vdf) {
        foreach ($m in [regex]::Matches([IO.File]::ReadAllText($vdf), '"path"\s+"([^"]+)"')) { $libs += ($m.Groups[1].Value -replace '\\\\', '\') }
    }
    return @($libs | Select-Object -Unique)
}

function Find-ZenInstalledGames {
    $found = New-Object System.Collections.ArrayList
    $add = { param($g) if ($g -and $g.Path -and (Test-Path -LiteralPath $g.Path) -and -not ($found | Where-Object { $_.Path -eq $g.Path })) { [void]$found.Add($g) } }

    # ---- Steam
    foreach ($lib in Get-ZenSteamLibraries) {
        $apps = Join-Path $lib 'steamapps'
        foreach ($acf in Get-ChildItem -LiteralPath $apps -Filter 'appmanifest_*.acf' -ErrorAction SilentlyContinue) {
            $t = [IO.File]::ReadAllText($acf.FullName)
            $name = ([regex]::Match($t, '"name"\s+"([^"]+)"')).Groups[1].Value
            $dir = ([regex]::Match($t, '"installdir"\s+"([^"]+)"')).Groups[1].Value
            $appid = ([regex]::Match($t, '"appid"\s+"(\d+)"')).Groups[1].Value
            if (-not $name -or $appid -in '228980', '1070560', '1391110', '1628350', '431960', '250820', '993090' -or $name -match 'Proton|Redistributable|SDK|Dedicated Server|Soundtrack|Steam Linux|Steamworks|Wallpaper Engine|SteamVR|Lossless Scaling|Soundpad|OBS Studio|Blender|RPG Maker|Aseprite|3DMark|Benchmark') { continue }
            $exe = Find-ZenGameExe (Join-Path $apps "common\$dir") $name
            if ($exe) { & $add (New-ZenGameRecord $name $exe 'Steam' "steam://rungameid/$appid") }
        }
    }

    # ---- Epic Games
    $man = Join-Path $env:ProgramData 'Epic\EpicGamesLauncher\Data\Manifests'
    foreach ($item in Get-ChildItem -LiteralPath $man -Filter *.item -ErrorAction SilentlyContinue) {
        try {
            $j = [IO.File]::ReadAllText($item.FullName) | ConvertFrom-Json
            if (-not $j.LaunchExecutable -or @($j.AppCategories) -contains 'addons') { continue }
            $exe = Join-Path $j.InstallLocation $j.LaunchExecutable
            # Algunos juegos arrancan con un lanzador propio: buscar el ejecutable real del juego
            if ([IO.Path]::GetFileNameWithoutExtension($exe) -match $script:ZenExeExclude) {
                $alt = Find-ZenGameExe $j.InstallLocation $j.DisplayName
                if ($alt) { $exe = $alt }
            }
            $launch = "com.epicgames.launcher://apps/$($j.CatalogNamespace)%3A$($j.CatalogItemId)%3A$($j.AppName)?action=launch&silent=true"
            & $add (New-ZenGameRecord ($j.DisplayName -replace '[®™]', '').Trim() $exe 'Epic Games' $launch)
        } catch { }
    }

    # ---- Riot Games
    $riotClient = $null
    foreach ($drv in [IO.DriveInfo]::GetDrives() | Where-Object { $_.DriveType -eq 'Fixed' -and $_.IsReady }) {
        $base = Join-Path $drv.RootDirectory.FullName 'Riot Games'
        if (-not (Test-Path -LiteralPath $base)) { continue }
        $rc = Join-Path $base 'Riot Client\RiotClientServices.exe'
        if (Test-Path -LiteralPath $rc) { $riotClient = $rc }
        $val = Join-Path $base 'VALORANT\live\ShooterGame\Binaries\Win64\VALORANT-Win64-Shipping.exe'
        if (Test-Path -LiteralPath $val) { & $add (New-ZenGameRecord 'VALORANT' $val 'Riot Games' $(if ($riotClient) { "`"$riotClient`" --launch-product=valorant --launch-patchline=live" } else { '' })) }
        $lol = Join-Path $base 'League of Legends\Game\League of Legends.exe'
        if (Test-Path -LiteralPath $lol) { & $add (New-ZenGameRecord 'League of Legends' $lol 'Riot Games' $(if ($riotClient) { "`"$riotClient`" --launch-product=league_of_legends --launch-patchline=live" } else { '' })) }
    }

    # ---- GOG
    foreach ($k in Get-ZenRegSubKeys 'HKLM:\SOFTWARE\WOW6432Node\GOG.com\Games') {
        $p = "HKLM:\SOFTWARE\WOW6432Node\GOG.com\Games\$k"
        $exe = (Read-ZenReg $p 'exe').Value
        $name = (Read-ZenReg $p 'gameName').Value
        if ($exe -and $name) { & $add (New-ZenGameRecord $name $exe 'GOG') }
    }

    # ---- Ubisoft Connect
    foreach ($k in Get-ZenRegSubKeys 'HKLM:\SOFTWARE\WOW6432Node\Ubisoft\Launcher\Installs') {
        $dir = (Read-ZenReg "HKLM:\SOFTWARE\WOW6432Node\Ubisoft\Launcher\Installs\$k" 'InstallDir').Value
        if (-not $dir) { continue }
        $name = Split-Path ($dir.TrimEnd('/', '\')) -Leaf
        $exe = Find-ZenGameExe $dir $name
        if ($exe) { & $add (New-ZenGameRecord $name $exe 'Ubisoft' "uplay://launch/$k/0") }
    }

    # ---- Battle.net / EA (vía desinstaladores)
    foreach ($root in 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall', 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall') {
        foreach ($k in Get-ZenRegSubKeys $root) {
            $p = "$root\$k"
            $pub = [string](Read-ZenReg $p 'Publisher').Value
            if ($pub -notmatch 'Blizzard|Electronic Arts|Rockstar Games') { continue }
            $name = [string](Read-ZenReg $p 'DisplayName').Value
            if ($name -match '^(Battle\.net|EA app|Origin|Rockstar Games Launcher)$|Social Club') { continue }
            $dir = [string](Read-ZenReg $p 'InstallLocation').Value
            $exe = Find-ZenGameExe $dir $name
            $src = $(if ($pub -match 'Blizzard') { 'Battle.net' } elseif ($pub -match 'Rockstar') { 'Rockstar' } else { 'EA' })
            if ($exe) { & $add (New-ZenGameRecord $name $exe $src) }
        }
    }

    # ---- Xbox / Microsoft Store (carpeta XboxGames)
    foreach ($drv in [IO.DriveInfo]::GetDrives() | Where-Object { $_.DriveType -eq 'Fixed' -and $_.IsReady }) {
        $xb = Join-Path $drv.RootDirectory.FullName 'XboxGames'
        foreach ($g in Get-ChildItem -LiteralPath $xb -Directory -ErrorAction SilentlyContinue) {
            $content = Join-Path $g.FullName 'Content'
            $cfg = Join-Path $content 'MicrosoftGame.config'
            $exe = $null
            if (Test-Path -LiteralPath $cfg) {
                $m = [regex]::Match([IO.File]::ReadAllText($cfg), '<Executable\s+Name="([^"]+)"')
                if ($m.Success) { $exe = Join-Path $content $m.Groups[1].Value }
            }
            if (-not $exe) { $exe = Find-ZenGameExe $content $g.Name }
            if ($exe) { & $add (New-ZenGameRecord $g.Name $exe 'Xbox') }
        }
    }
    return @($found | Sort-Object { $_.Name })
}

# ----------------------------------------------------------------------------- normalización (juegos de la v1)
function ConvertTo-ZenGame($g) {
    if (-not $g.Id) { $g.Id = ([guid]::NewGuid().ToString('N').Substring(0, 10)) }
    if (-not $g.Process) { $g.Process = [IO.Path]::GetFileNameWithoutExtension([string]$g.Path) }
    if (-not $g.Source) { $g.Source = 'Manual' }
    if (-not ($g.Profile -is [hashtable])) { $g.Profile = @{ HighPriority = $true; GpuHigh = $true; NoFso = $false; Boost = $true; CloseApps = $true; Overlay = $true } }
    if ($null -eq $g.Sessions) { $g.Sessions = @() }
    return $g
}

# ----------------------------------------------------------------------------- cuello de botella
function Get-ZenBottleneck([double]$Cpu, [double]$MaxCore, [double]$Gpu, [double]$Fps, [int]$Hz, [int]$Threads) {
    if ($Fps -le 0 -and $Gpu -lt 0) { return @{ Kind = 'none'; Title = 'Sin datos'; Text = 'Inicia un juego para analizar el rendimiento.' } }
    if ($Gpu -ge 92) { return @{ Kind = 'gpu'; Title = 'Limitado por la GPU'; Text = 'La tarjeta gráfica trabaja al máximo. Baja la resolución, las sombras o activa DLSS/FSR para ganar FPS.' } }
    $coreLimit = $(if ($Threads -le 4) { 88 } else { 92 })
    if ($Gpu -ge 0 -and $Gpu -lt 80 -and ($Cpu -ge 85 -or $MaxCore -ge $coreLimit)) {
        return @{ Kind = 'cpu'; Title = 'Limitado por la CPU'; Text = 'El procesador no da abasto y la GPU espera. Baja ajustes de CPU (distancia de visión, física, NPC), cierra programas en segundo plano y activa el renderizado multihilo si el juego lo tiene.' }
    }
    if ($Hz -gt 0 -and $Fps -gt 0 -and [math]::Abs($Fps - $Hz) -le 3) { return @{ Kind = 'cap'; Title = 'Limitado por V-Sync / tasa de refresco'; Text = "Los FPS coinciden con los $Hz Hz del monitor. Si buscas menor latencia, desactiva V-Sync y usa un límite de FPS o NVIDIA Reflex." } }
    if ($Gpu -ge 0 -and $Gpu -lt 70 -and $Cpu -lt 70 -and $MaxCore -lt 80) { return @{ Kind = 'cap'; Title = 'Limitado por el propio juego'; Text = 'Ni la CPU ni la GPU están al límite: probablemente hay un límite de FPS en el juego o el motor está esperando (red, disco o un solo hilo).' } }
    return @{ Kind = 'balanced'; Title = 'Equilibrado'; Text = 'CPU y GPU trabajan de forma equilibrada. Buen balance para este juego.' }
}

# -----------------------------------------------------------------------------
#  Ajustes recomendados DENTRO de cada juego (revisados nov. 2026).
#  Cada fila: ,@('Opción', 'Valor', 'Por qué', 'Sección del menú')
#  Where = dónde están en el juego · Notes = avisos generales
#  (las filas internas van con coma delante para que PowerShell no las aplane)
# -----------------------------------------------------------------------------
$script:ZenGameTipsRev = 'nov. 2026'
$script:ZenGameTips = [ordered]@{
    valorant  = @{ Name = 'VALORANT'; Match = 'valorant'; Where = 'Ajustes (Esc) → Vídeo → General / Calidad de gráficos / Estadísticas'
        Notes = @('VALORANT depende sobre todo de la CPU: bajar gráficos ayuda más a los FPS mínimos que a los máximos.', 'Si tienes tirones justo después de borrar la caché de shaders o actualizar el driver, juega 2-3 partidas: se recompilan solos.')
        Tips = @(
            ,@('Modo de pantalla', 'Pantalla completa', 'Menor input lag que ventana sin bordes. (Con «Sin bordes» verás el overlay de MancoLab.)', 'General')
            ,@('Límite de FPS siempre', 'Activado, en tu monitor +10 o en tu mínimo estable', 'Unos FPS estables dan mejor sensación que picos altos con caídas.', 'General')
            ,@('Renderizado multihilo', 'Activado', 'Imprescindible: reparte el trabajo entre los núcleos de la CPU.', 'Calidad de gráficos')
            ,@('Calidad de materiales / texturas / detalles', 'Baja', 'En Alta casi no mejora la imagen y cuesta FPS.', 'Calidad de gráficos')
            ,@('Calidad de la interfaz', 'Baja', 'Libera algo de CPU.', 'Calidad de gráficos')
            ,@('Viñeta', 'Desactivado', '', 'Calidad de gráficos')
            ,@('Sincronización vertical', 'Desactivado', 'V-Sync añade mucho input lag.', 'Calidad de gráficos')
            ,@('Antialiasing', 'Ninguno o MSAA 2x', 'MSAA 4x apenas se nota y baja FPS.', 'Calidad de gráficos')
            ,@('Filtrado anisotrópico', '2x - 4x', 'Equilibrio entre nitidez y rendimiento.', 'Calidad de gráficos')
            ,@('Claridad mejorada / Nitidez experimental', 'Desactivado', 'Cuestan FPS en equipos modestos.', 'Calidad de gráficos')
            ,@('Bloom, Distorsión y Sombras proyectadas', 'Desactivado', 'Solo restan claridad y FPS.', 'Calidad de gráficos')
            ,@('NVIDIA Reflex Low Latency', 'Activado + Boost', 'Reduce la latencia del sistema varios ms.', 'Calidad de gráficos')
        )
    }
    cs2       = @{ Name = 'Counter-Strike 2'; Match = 'cs2|counter-strike|counterstrike'; Where = 'Ajustes → Vídeo → Vídeo / Vídeo avanzado'
        Notes = @('CS2 calienta mucho la CPU con humos y molotovs: si tus FPS caen en peleas, baja Partículas y Sombreado primero.')
        Tips = @(
            ,@('Modo de pantalla', 'Pantalla completa', 'Menor latencia.', 'Vídeo')
            ,@('Mejorar contraste de jugadores', 'Activado', 'Ves mejor a los rivales.', 'Vídeo avanzado')
            ,@('Esperar a la sincronización vertical', 'Desactivado', '', 'Vídeo avanzado')
            ,@('Modo antialiasing multimuestreo', '2x MSAA (4x si te sobra GPU)', 'Sin MSAA los bordes parpadean y distraen.', 'Vídeo avanzado')
            ,@('Calidad de sombras global', 'Media (Baja si vas justo)', 'Las sombras delatan a los rivales; Media es el equilibrio.', 'Vídeo avanzado')
            ,@('Detalle de modelos y texturas', 'Bajo', 'Apenas cambia la visibilidad.', 'Vídeo avanzado')
            ,@('Filtrado de texturas', 'Anisotrópico 4x', 'Barato en rendimiento.', 'Vídeo avanzado')
            ,@('Detalle de sombreado / partículas', 'Bajo', 'Lo que más cuesta en humos y fuego.', 'Vídeo avanzado')
            ,@('Oclusión ambiental', 'Desactivado', '', 'Vídeo avanzado')
            ,@('Alto rango dinámico (HDR)', 'Rendimiento', '', 'Vídeo avanzado')
            ,@('FidelityFX Super Resolution', 'Desactivado (calidad máxima)', 'Solo actívalo si no llegas a 60 FPS: emborrona a los rivales lejanos.', 'Vídeo avanzado')
            ,@('NVIDIA Reflex', 'Activado + Boost', '', 'Vídeo avanzado')
            ,@('Opción de lanzamiento (Steam)', '-fullscreen', 'Propiedades del juego → Opciones de lanzamiento.', 'Steam')
        )
    }
    fortnite  = @{ Name = 'Fortnite'; Match = 'fortnite'; Where = 'Menú → Configuración (engranaje) → Vídeo / Gráficos'
        Notes = @('El modo «Rendimiento» es el cambio que más FPS da en PCs de gama baja y media, y evita los tirones de compilar shaders de DirectX 12.', 'Tras cada temporada nueva, la primera partida puede ir a tirones mientras se generan shaders: es normal.')
        Tips = @(
            ,@('Modo de ventana', 'Pantalla completa', 'Menor latencia. (Con «Ventana sin bordes» verás el overlay de MancoLab.)', 'Pantalla')
            ,@('Resolución', 'La nativa de tu monitor', '', 'Pantalla')
            ,@('Sincronización vertical', 'Desactivado', '', 'Pantalla')
            ,@('Límite de FPS', 'Igual a los Hz de tu monitor', 'Frametimes más estables y menos calor.', 'Pantalla')
            ,@('Modo de renderizado', 'Rendimiento', 'DirectX 12 solo si tienes GPU potente: compila shaders y da tirones al principio.', 'Gráficos')
            ,@('Resolución 3D', '100 %', 'En modo Rendimiento cuesta poco. Si vas muy justo, bájala a 75-85 %.', 'Gráficos')
            ,@('Malla (Mesh)', 'Baja', '', 'Gráficos')
            ,@('Distancia de visión', 'Lejana (Media si tu CPU va justa)', 'Ves construcciones y jugadores lejos.', 'Gráficos')
            ,@('Texturas', 'Baja / Media según tu VRAM', '', 'Gráficos')
            ,@('Sombras / Efectos / Posprocesado', 'Desactivado / Bajo / Bajo', 'Los ajustes que más FPS dan.', 'Gráficos')
            ,@('Mostrar hierba', 'Desactivado', 'Más visibilidad y FPS.', 'Gráficos')
            ,@('Desenfoque de movimiento', 'Desactivado', '', 'Gráficos')
            ,@('NVIDIA Reflex Low Latency (si aparece)', 'Activado + Boost', '', 'Gráficos')
            ,@('Mostrar FPS', 'Activado', 'Para comprobar los cambios.', 'Gráficos')
        )
    }
    rocket    = @{ Name = 'Rocket League'; Match = 'rocket'; Where = 'Configuración → Vídeo (y pestaña de red/interfaz para los envíos)'
        Notes = @('La física de Rocket League funciona a 120 Hz: intenta no bajar nunca de 120 FPS, aunque tu monitor sea de 60 Hz.', 'En «Pantalla completa» Windows no deja dibujar encima: para ver el overlay de MancoLab usa «Sin bordes». Los FPS se siguen midiendo en «En vivo».')
        Tips = @(
            ,@('Modo de ventana', 'Pantalla completa', 'La menor latencia (Sin bordes si quieres el overlay).', 'Vídeo')
            ,@('Resolución', 'Nativa (720p en PCs muy justos)', '', 'Vídeo')
            ,@('Sincronización vertical', 'Desactivado', 'Añade mucho input lag.', 'Vídeo')
            ,@('FPS máximos', 'El valor más alto que tu PC mantenga (≥ tu monitor, nunca < 120)', '', 'Vídeo')
            ,@('Antialiasing', 'Desactivado', '', 'Vídeo')
            ,@('Calidad de render', 'Alto rendimiento', '', 'Vídeo')
            ,@('Detalle de render', 'Personalizado', 'Para poder ajustar cada opción.', 'Vídeo')
            ,@('Detalle de texturas', 'Rendimiento (Calidad si te sobra VRAM)', '', 'Vídeo')
            ,@('Detalle del mundo / partículas', 'Rendimiento', 'Menos carga de CPU en el estadio.', 'Vídeo')
            ,@('Intensidad de efectos', 'Baja', '', 'Vídeo')
            ,@('Sombreadores de alta calidad, Oclusión ambiental, Profundidad de campo', 'Desactivado', '', 'Avanzado')
            ,@('Bloom, Rayos de luz, Destellos de lente, Sombras dinámicas', 'Desactivado', '', 'Avanzado')
            ,@('Desenfoque de movimiento, Efectos meteorológicos', 'Desactivado', '', 'Avanzado')
            ,@('Porterías transparentes', 'Activado', 'Ves la pelota cuando defiendes.', 'Avanzado')
            ,@('Tasa de envío cliente / servidor y límite de ancho de banda', 'Alta', 'Partidas más precisas con buena conexión.', 'Red')
        )
    }
    lol       = @{ Name = 'League of Legends'; Match = 'league|lol\b'; Where = 'En partida: Esc → Vídeo'
        Notes = @('En League pesa más la CPU que la GPU: las peleas en equipo son el peor momento para los FPS.')
        Tips = @(
            ,@('Modo de ventana', 'Pantalla completa', '', 'Vídeo')
            ,@('Límite de FPS', 'Tu tasa de refresco (o 240)', 'Sin límite la GPU trabaja de más sin beneficio.', 'Vídeo')
            ,@('Esperar sincronización vertical', 'Desactivado', '', 'Vídeo')
            ,@('Antialiasing', 'Desactivado', '', 'Vídeo')
            ,@('Sombras', 'Desactivadas', 'Lo que más FPS da.', 'Gráficos')
            ,@('Calidad de personajes / efectos / entorno', 'Media / Baja / Baja', '', 'Gráficos')
            ,@('Contorno de personajes', 'Desactivado', '', 'Gráficos')
        )
    }
    apex      = @{ Name = 'Apex Legends'; Match = 'apex|r5apex'; Where = 'Ajustes → Vídeo'
        Notes = @('Si tienes tirones al girar, el primer culpable es el presupuesto de texturas demasiado alto para tu VRAM.')
        Tips = @(
            ,@('Modo de pantalla', 'Pantalla completa', '', 'Pantalla')
            ,@('Resolución adaptativa (objetivo de FPS)', '0 (desactivado)', 'Evita que el juego emborrone la imagen.', 'Pantalla')
            ,@('Sincronización vertical', 'Desactivado', '', 'Pantalla')
            ,@('NVIDIA Reflex', 'Activado + Boost', '', 'Pantalla')
            ,@('Antialiasing', 'TSAA (Ninguno si vas muy justo)', '', 'Gráficos')
            ,@('Presupuesto de transmisión de texturas', 'Según VRAM (Bajo con 4 GB, Medio con 6 GB)', 'Evita tirones por falta de VRAM.', 'Gráficos')
            ,@('Filtrado de texturas', 'Anisotrópico 4x', '', 'Gráficos')
            ,@('Oclusión ambiental / Iluminación volumétrica', 'Desactivado', '', 'Gráficos')
            ,@('Cobertura y detalle de sombras del sol', 'Baja', '', 'Gráficos')
            ,@('Sombras de foco / dinámicas', 'Desactivado', '', 'Gráficos')
            ,@('Detalle de modelos / efectos / marcas de impacto', 'Bajo / Bajo / Desactivado', '', 'Gráficos')
        )
    }
    warzone   = @{ Name = 'Call of Duty'; Match = 'warzone|call of duty|cod\b|modern warfare|black ops'; Where = 'Ajustes → Gráficos → Pantalla / Calidad / Vista'
        Notes = @('Con 6 GB de VRAM o menos, baja la «Escala de VRAM objetivo» al 70-80 % para evitar cierres y tirones.')
        Tips = @(
            ,@('Modo de pantalla', 'Pantalla completa exclusiva', '', 'Pantalla')
            ,@('NVIDIA Reflex Low Latency', 'Activado + Boost', '', 'Pantalla')
            ,@('Límite de FPS personalizado', 'Tu monitor (en menús: 60)', '', 'Pantalla')
            ,@('Escalado / Nitidez', 'DLSS / FSR / XeSS en Calidad o Equilibrado', 'Gran ganancia de FPS con poca pérdida visual.', 'Calidad')
            ,@('Generación de fotogramas', 'Desactivado', 'Más FPS en pantalla pero más input lag.', 'Calidad')
            ,@('Resolución de texturas', 'Normal / Baja según VRAM', '', 'Calidad')
            ,@('Calidad de sombras y sombras del espacio de pantalla', 'Baja / Desactivado', '', 'Calidad')
            ,@('Oclusión ambiental', 'Desactivado', '', 'Calidad')
            ,@('Transmisión de texturas a demanda', 'Desactivado', 'Evita tirones si tu internet no es muy rápido.', 'Calidad')
            ,@('Profundidad de campo, desenfoque, grano', 'Desactivado / 0', '', 'Vista')
        )
    }
    marvel    = @{ Name = 'Marvel Rivals'; Match = 'marvel'; Where = 'Ajustes → Pantalla / Gráficos'
        Notes = @('Es un juego exigente en Unreal Engine 5: en PCs modestos el escalado (DLSS/FSR/XeSS) es casi obligatorio.')
        Tips = @(
            ,@('Modo de pantalla', 'Pantalla completa', '', 'Pantalla')
            ,@('Sincronización vertical', 'Desactivado', '', 'Pantalla')
            ,@('NVIDIA Reflex', 'Activado + Boost', '', 'Pantalla')
            ,@('Escalado', 'DLSS / FSR / XeSS en Equilibrado', '', 'Gráficos')
            ,@('Generación de fotogramas', 'Desactivado', 'Añade latencia.', 'Gráficos')
            ,@('Iluminación global / Reflejos', 'Baja', 'Lumen es lo más caro del juego.', 'Gráficos')
            ,@('Sombras / Efectos / Vegetación / Posprocesado', 'Bajo', '', 'Gráficos')
            ,@('Texturas', 'Según VRAM', '', 'Gráficos')
        )
    }
    minecraft = @{ Name = 'Minecraft'; Match = 'minecraft|javaw'; Where = 'Opciones → Configuración de vídeo'
        Notes = @('En Java, los mods de rendimiento (Fabric + Sodium, Lithium y FerriteCore) pueden multiplicar los FPS sin cambiar el juego.')
        Tips = @(
            ,@('Distancia de renderizado', '8-12 chunks', 'El ajuste que más impacta.', 'Vídeo')
            ,@('Distancia de simulación', '6-8 chunks', 'Alivia la CPU.', 'Vídeo')
            ,@('Gráficos', 'Rápidos', '', 'Vídeo')
            ,@('Iluminación suave / Nubes / Sombras de entidades', 'Mínima / Desactivado / Desactivado', '', 'Vídeo')
            ,@('Mezcla de biomas', 'Desactivado', '', 'Vídeo')
            ,@('Sincronización vertical', 'Desactivado', '', 'Vídeo')
            ,@('FPS máximos', 'Tu monitor', '', 'Vídeo')
            ,@('RAM asignada (launcher)', '4-6 GB', 'Más RAM no es mejor: alarga las pausas del recolector de basura.', 'Launcher')
        )
    }
    overwatch = @{ Name = 'Overwatch 2'; Match = 'overwatch'; Where = 'Opciones → Vídeo / Gráficos avanzados'
        Notes = @()
        Tips = @(
            ,@('Modo de pantalla', 'Pantalla completa', '', 'Vídeo')
            ,@('NVIDIA Reflex', 'Activado + Boost', '', 'Vídeo')
            ,@('Búfer triple / V-Sync', 'Desactivado', '', 'Vídeo')
            ,@('Reducir búfer', 'Activado', 'Menos latencia.', 'Vídeo')
            ,@('Escala de render', '100 % (FSR al 75 % si vas justo)', '', 'Gráficos')
            ,@('Calidad de texturas', 'Según VRAM', '', 'Gráficos avanzados')
            ,@('Sombras / Oclusión / Reflejos locales', 'Bajo / Desactivado / Desactivado', '', 'Gráficos avanzados')
            ,@('Detalle de modelos / efectos / iluminación', 'Bajo', '', 'Gráficos avanzados')
        )
    }
    gta       = @{ Name = 'GTA V'; Match = 'gta|grand theft auto'; Where = 'Ajustes → Gráficos / Gráficos avanzados'
        Notes = @('GTA V Enhanced (DirectX 12) admite DLSS/FSR; la versión Legacy funciona mejor en PCs viejos.')
        Tips = @(
            ,@('Densidad y variedad de población / Escalado de distancia', 'Bajo / Medio', 'Muy dependiente de la CPU.', 'Gráficos')
            ,@('Calidad de hierba', 'Normal', 'Es el ajuste más caro del juego.', 'Gráficos')
            ,@('MSAA y MSAA de reflejos', 'Desactivado (usa FXAA o TAA)', '', 'Gráficos')
            ,@('Sombras suaves', 'Más nítido', '', 'Gráficos')
            ,@('Trazado de rayos (Enhanced)', 'Desactivado', '', 'Gráficos')
            ,@('Gráficos avanzados', 'Todo desactivado', '', 'Gráficos avanzados')
        )
    }
    roblox    = @{ Name = 'Roblox'; Match = 'roblox'; Where = 'En el juego: menú (logo) → Configuración'
        Notes = @('Cada experiencia de Roblox rinde distinto: estos ajustes son generales.')
        Tips = @(
            ,@('Modo de gráficos', 'Manual, 3-6 barras', 'El modo automático cambia de calidad y provoca tirones.', 'Configuración')
            ,@('Límite de velocidad de fotogramas', 'Tu monitor (144 / 240)', 'Por defecto Roblox se queda en 60.', 'Configuración')
            ,@('Pantalla completa', 'Activado (F11)', '', 'Configuración')
        )
    }
}

function Get-ZenGameTipsKey([string]$Text) {
    $t = $Text.ToLower()
    foreach ($k in $script:ZenGameTips.Keys) { if ($t -match $script:ZenGameTips[$k].Match) { return $k } }
    return $null
}

# Dónde están los ajustes y avisos generales del juego
function Get-ZenGameInfo([string]$Key) {
    $g = $script:ZenGameTips[$Key]
    if (-not $g) { return @{ Where = 'Opciones del juego → Vídeo / Gráficos'; Notes = @(); Rev = $script:ZenGameTipsRev } }
    return @{ Where = $g.Where; Notes = @($g.Notes); Rev = $script:ZenGameTipsRev }
}

function Get-ZenGameTips([string]$Key, $Inv) {
    $tips = New-Object System.Collections.ArrayList
    $g = $script:ZenGameTips[$Key]
    if ($g) { foreach ($t in $g.Tips) { [void]$tips.Add(@{ Setting = $t[0]; Value = $t[1]; Why = $t[2]; Section = $(if ($t.Count -ge 4) { $t[3] } else { '' }) }) } }
    else {
        foreach ($t in @(
                @('Modo de pantalla', 'Pantalla completa', 'Menos latencia que ventana sin bordes.'),
                @('V-Sync', 'Desactivado', 'Añade input lag; usa un límite de FPS.'),
                @('Sombras y oclusión ambiental', 'Bajo', 'Los efectos más caros.'),
                @('Desenfoque de movimiento / profundidad de campo', 'Desactivado', ''),
                @('Escalado', 'DLSS / FSR / XeSS en Calidad', 'Más FPS con poca pérdida visual.'))) { [void]$tips.Add(@{ Setting = $t[0]; Value = $t[1]; Why = $t[2]; Section = 'General' }) }
    }
    if ($Inv) {
        $has = { param($rx) @($tips | Where-Object { $_.Setting -match $rx }).Count -gt 0 }
        $gpu = @($Inv.Gpus) | Select-Object -First 1
        if ($gpu -and $gpu.Vendor -eq 'NVIDIA' -and -not (& $has 'Reflex')) { [void]$tips.Add(@{ Setting = 'NVIDIA Reflex (si el juego lo tiene)'; Value = 'Activado + Boost'; Why = 'Reduce la latencia del sistema varios milisegundos.'; Section = 'Para tu PC' }) }
        elseif ($gpu -and $gpu.Vendor -eq 'AMD') { [void]$tips.Add(@{ Setting = 'AMD Anti-Lag (Adrenalin)'; Value = 'Activado'; Why = 'Reduce la latencia de entrada.'; Section = 'Para tu PC' }) }
        if ($gpu -and $gpu.VramBytes -gt 0 -and $gpu.VramBytes -le 6.5GB) { [void]$tips.Add(@{ Setting = 'Calidad de texturas'; Value = 'Media o inferior'; Why = "Tu GPU tiene $(Format-ZenBytes $gpu.VramBytes 0) de VRAM: si se llena aparecen tirones."; Section = 'Para tu PC' }) }
        if ($Inv.Cpu.Threads -and $Inv.Cpu.Threads -le 4) {
            $cpuTip = switch ($Key) {
                'fortnite' { 'Modo Rendimiento y Distancia de visión Media' }
                'rocket' { 'Detalle del mundo y partículas en Rendimiento' }
                'valorant' { 'Todo en Bajo y límite de FPS fijo' }
                'cs2' { 'Partículas y sombreado en Bajo' }
                default { 'Distancia, física y multitudes en Bajo' }
            }
            [void]$tips.Add(@{ Setting = 'Ajustes que cargan la CPU'; Value = $cpuTip; Why = "Tu $($Inv.Cpu.Short) tiene $($Inv.Cpu.Threads) hilos: es el cuello de botella más probable. Cierra Discord/navegador mientras juegas (Modo Boost)."; Section = 'Para tu PC' })
        }
        $mon = @($Inv.Displays) | Select-Object -First 1
        if ($mon -and $mon.Hz -ge 120) { [void]$tips.Add(@{ Setting = 'Frecuencia del juego / límite de FPS'; Value = "$($mon.Hz) Hz"; Why = 'Comprueba que el juego no se quede en 60 Hz.'; Section = 'Para tu PC' }) }
    }
    return @($tips)
}
