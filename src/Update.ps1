# =============================================================================
#  MancoLab - Actualizaciones automáticas desde GitHub Releases (se busca cada vez que se abre y cada 4 h mientras sigue abierto).
#
#  Cómo funciona:
#   1. src\update.json dice en qué repositorio público se publican las versiones
#      (ej. {"repo": "tu-usuario/MancoLab"}).
#   2. Se consulta la última «release» (etiqueta v2.4.0, etc.) con la API pública de GitHub.
#   3. Si es más nueva, se descarga MancoLab.exe y se comprueba su huella SHA-256 (la que
#      calcula GitHub o el archivo MancoLab.exe.sha256 publicado junto al .exe).
#      Si no coincide, se descarta: nunca se ejecuta un archivo sin verificar.
#   4. Se reemplaza el .exe y se reinicia la app. Nada se instala sin que el usuario acepte.
#  No se envía ningún dato del usuario: solo se pide la página pública de la release.
# =============================================================================

function Get-ZenUpdateConfig {
    $p = Join-Path $ZenRoot 'src\update.json'
    $cfg = @{ Repo = '' }
    try {
        if (Test-Path -LiteralPath $p) {
            $j = [IO.File]::ReadAllText($p, [Text.Encoding]::UTF8) | ConvertFrom-Json
            if ($j.repo -match '^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$' -and $j.repo -notmatch '^TU-USUARIO/') { $cfg.Repo = [string]$j.repo }
            if ($j.api) { $cfg.Api = [string]$j.api }   # solo para pruebas locales
        }
    } catch { }
    return $cfg
}

function Test-ZenNewerVersion([string]$Remote, [string]$Local) {
    try { return ([version]($Remote -replace '^[vV]', '' -replace '[-+].*$', '')) -gt ([version]($Local -replace '[-+].*$', '')) }
    catch { return $false }
}

function Get-ZenLatestRelease([string]$Repo, [string]$Api = '') {
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    $base = $(if ($Api) { $Api.TrimEnd('/') } else { 'https://api.github.com' })
    $hdr = @{ 'User-Agent' = 'MancoLab-Updater'; 'Accept' = 'application/vnd.github+json' }
    try { $rel = Invoke-RestMethod -Uri "$base/repos/$Repo/releases/latest" -Headers $hdr -TimeoutSec 15 -UseBasicParsing -ErrorAction Stop }
    catch {
        $code = 0; try { $code = [int]$_.Exception.Response.StatusCode } catch { }
        if ($code -eq 404) { throw 'Todavía no hay versiones publicadas (404).' }
        # límite de consultas de la API de GitHub (60 por hora y conexión) u otro fallo: ruta alternativa
        if (-not $Api) { return Get-ZenLatestReleaseDirect $Repo }
        throw
    }
    $exe = @($rel.assets | Where-Object { $_.name -eq 'MancoLab.exe' }) | Select-Object -First 1
    if (-not $exe) { throw 'La última versión publicada no incluye MancoLab.exe.' }
    $sha = ''
    if ([string]$exe.digest -match '^sha256:([0-9a-fA-F]{64})$') { $sha = $Matches[1] }
    if (-not $sha) {
        $sa = @($rel.assets | Where-Object { $_.name -eq 'MancoLab.exe.sha256' }) | Select-Object -First 1
        if ($sa) {
            $wc = New-Object Net.WebClient; $wc.Headers['User-Agent'] = 'MancoLab-Updater'; $wc.Encoding = [Text.Encoding]::UTF8
            try { $txt = $wc.DownloadString($sa.browser_download_url) } finally { $wc.Dispose() }
            if ($txt -match '([0-9a-fA-F]{64})') { $sha = $Matches[1] }
        }
    }
    $sigA = @($rel.assets | Where-Object { $_.name -eq 'MancoLab.exe.sig' }) | Select-Object -First 1
    return @{
        Version = ([string]$rel.tag_name -replace '^[vV]', ''); Tag = [string]$rel.tag_name; Name = [string]$rel.name
        Notes = [string]$rel.body; Url = [string]$exe.browser_download_url; Size = [double]$exe.size
        Sha = $sha.ToLower(); Page = [string]$rel.html_url; Date = [string]$rel.published_at
        SigUrl = $(if ($sigA) { [string]$sigA.browser_download_url } else { '' })
    }
}

function Save-ZenUpdate($Info) {
    if (-not $Info.Sha) { throw 'La versión publicada no tiene huella SHA-256: por seguridad no se descarga.' }
    if ($Info.Url -notmatch '^https://' -and $Info.Url -notmatch '^http://(127\.0\.0\.1|localhost)[:/]') { throw 'La dirección de descarga no es segura (https).' }
    if ($Info.Size -gt 60MB) { throw 'El archivo publicado es demasiado grande para ser MancoLab.' }
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    $dir = Join-Path $env:LOCALAPPDATA 'MancoLab\update'
    New-Item -ItemType Directory -Path $dir -Force | Out-Null
    Get-ChildItem -LiteralPath $dir -Filter '*.part' -ErrorAction SilentlyContinue | Remove-Item -Force -ErrorAction SilentlyContinue
    $part = Join-Path $dir ("MancoLab-{0}.exe.part" -f ($Info.Version -replace '[^0-9A-Za-z.-]', ''))
    $ZenSync.UpdStep = 'Descargando…'
    $wc = New-Object Net.WebClient
    $wc.Headers['User-Agent'] = 'MancoLab-Updater'
    try { $wc.DownloadFile($Info.Url, $part) } finally { $wc.Dispose() }
    $ZenSync.UpdStep = 'Verificando la huella SHA-256…'
    $hash = (Get-FileHash -LiteralPath $part -Algorithm SHA256).Hash.ToLower()
    if ($hash -ne $Info.Sha) { Remove-Item -LiteralPath $part -Force -ErrorAction SilentlyContinue; throw 'La huella SHA-256 no coincide con la publicada: la descarga se descartó.' }
    $fs = [IO.File]::OpenRead($part); $mz = New-Object byte[] 2; [void]$fs.Read($mz, 0, 2); $fs.Close()
    if ($mz[0] -ne 0x4D -or $mz[1] -ne 0x5A) { Remove-Item -LiteralPath $part -Force -ErrorAction SilentlyContinue; throw 'El archivo descargado no es un ejecutable válido.' }
    # firma digital (2.7): si la app trae clave pública, la versión descargada DEBE estar firmada con la
    # clave privada del autor. Así no basta con cambiar el .exe y su huella en GitHub para colar otro archivo.
    $pub = Get-ZenUpdatePublicKey
    if ($pub) {
        $ZenSync.UpdStep = 'Comprobando la firma digital…'
        if (-not $Info.SigUrl) { Remove-Item -LiteralPath $part -Force -ErrorAction SilentlyContinue; throw 'La versión publicada no está firmada: por seguridad no se instala.' }
        $sig = $null
        try { $wc2 = New-Object Net.WebClient; $wc2.Headers['User-Agent'] = 'MancoLab-Updater'; $sig = $wc2.DownloadData($Info.SigUrl); $wc2.Dispose() } catch { }
        if (-not $sig -or -not (Test-ZenFileSignature $part $sig $pub)) { Remove-Item -LiteralPath $part -Force -ErrorAction SilentlyContinue; throw 'La firma digital no es válida: la descarga se descartó.' }
        Write-ZenLog 'Firma digital de la actualización verificada' 'ok'
    }
    $final = $part -replace '\.part$', ''
    Move-Item -LiteralPath $part -Destination $final -Force
    $ZenSync.UpdStep = $null
    Write-ZenLog "Actualización $($Info.Version) descargada y verificada (SHA-256 $hash)" 'ok'
    return $final
}

# Cambia el MancoLab.exe en uso por el nuevo. El lanzador no queda abierto (solo arranca la app
# y se cierra), así que el archivo no está bloqueado. Si algo falla se deja el original.
function Invoke-ZenExeSwap([string]$Current, [string]$New) {
    $old = "$Current.old"
    Remove-Item -LiteralPath $old -Force -ErrorAction SilentlyContinue
    try {
        Move-Item -LiteralPath $Current -Destination $old -Force -ErrorAction Stop
        Copy-Item -LiteralPath $New -Destination $Current -Force -ErrorAction Stop
        return @{ Ok = $true }
    } catch {
        $msg = $_.Exception.Message
        if (-not (Test-Path -LiteralPath $Current) -and (Test-Path -LiteralPath $old)) { Move-Item -LiteralPath $old -Destination $Current -Force -ErrorAction SilentlyContinue }
        return @{ Ok = $false; Error = $msg }
    }
}

# Ruta alternativa sin la API de GitHub (no tiene el límite de 60 consultas por hora):
# github.com/<repo>/releases/latest redirige a .../tag/vX.Y.Z y los archivos se bajan por su URL fija.
function Get-ZenLatestReleaseDirect([string]$Repo) {
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    $req = [Net.HttpWebRequest]::Create("https://github.com/$Repo/releases/latest")
    $req.AllowAutoRedirect = $false; $req.UserAgent = 'MancoLab-Updater'; $req.Timeout = 15000; $req.Method = 'HEAD'
    try { $resp = $req.GetResponse() } catch [Net.WebException] { $resp = $_.Exception.Response }
    if (-not $resp) { throw 'No se pudo consultar GitHub.' }
    $loc = [string]$resp.Headers['Location']; $resp.Close()
    if ($loc -notmatch '/releases/tag/([^/?#]+)$') { throw 'Todavía no hay versiones publicadas (404).' }
    $tag = [uri]::UnescapeDataString($Matches[1])
    $dl = "https://github.com/$Repo/releases/download/$tag"
    $sha = ''
    try {
        $wc = New-Object Net.WebClient; $wc.Headers['User-Agent'] = 'MancoLab-Updater'; $wc.Encoding = [Text.Encoding]::UTF8
        try { $txt = $wc.DownloadString("$dl/MancoLab.exe.sha256") } finally { $wc.Dispose() }
        if ($txt -match '([0-9a-fA-F]{64})') { $sha = $Matches[1].ToLower() }
    } catch { }
    return @{ Version = ($tag -replace '^[vV]', ''); Tag = $tag; Name = "MancoLab $($tag -replace '^[vV]', '')"; Notes = ''
        Url = "$dl/MancoLab.exe"; Size = 0; Sha = $sha; Page = "https://github.com/$Repo/releases/tag/$tag"; Date = ''; SigUrl = "$dl/MancoLab.exe.sig" }
}

# Notas de TODAS las versiones publicadas más nuevas que la instalada (la más nueva primero),
# para que quien se saltó varias versiones vea todo lo que cambió. Si falla, se usan solo las de la última.
function Get-ZenReleaseNotesSince([string]$Repo, [string]$Current, [string]$Api = '') {
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    $base = $(if ($Api) { $Api.TrimEnd('/') } else { 'https://api.github.com' })
    $hdr = @{ 'User-Agent' = 'MancoLab-Updater'; 'Accept' = 'application/vnd.github+json' }
    try { $raw = Invoke-RestMethod -Uri "$base/repos/$Repo/releases?per_page=20" -Headers $hdr -TimeoutSec 15 -UseBasicParsing -ErrorAction Stop }
    catch { return '' }
    $list = @($raw | ForEach-Object { $_ })   # PowerShell 5.1 entrega la lista JSON como un solo objeto
    $parts = @()
    foreach ($r in @($list | Where-Object { -not $_.draft -and -not $_.prerelease })) {
        $v = [string]$r.tag_name -replace '^[vV]', ''
        if (-not (Test-ZenNewerVersion $v $Current)) { continue }
        $body = ConvertFrom-ZenReleaseMarkdown ([string]$r.body)
        $parts += , @{ V = $v; Text = $(if ($body) { "Versión $v`n$body" } else { "Versión $v" }) }
    }
    $parts = @($parts | Sort-Object { try { [version]($_.V -replace '[-+].*$', '') } catch { [version]'0.0' } } -Descending)
    return (($parts | ForEach-Object { $_.Text }) -join "`n`n").Trim()
}

# Quita el formato Markdown de GitHub (#, **, viñetas) para mostrarlo como texto simple
function ConvertFrom-ZenReleaseMarkdown([string]$Md) {
    $out = foreach ($l in ($Md -split "`r?`n")) {
        $t = $l.Trim()
        if ($t -match '^<!--' -or $t -match '^-{3,}$') { continue }
        $t = $t -replace '^#{1,6}\s*', '' -replace '\*\*(.+?)\*\*', '$1' -replace '`([^`]+)`', '$1' -replace '^[-*]\s+', '• '
        $t
    }
    return (($out -join "`n") -replace "(`n){3,}", "`n`n").Trim()
}
