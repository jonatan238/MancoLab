# =============================================================================
#  Publica una versión nueva de MancoLab en GitHub Releases para que los demás
#  la reciban con el actualizador automático.
#
#  Antes de usarlo (solo la primera vez):
#   1. Crea un repositorio PÚBLICO en GitHub, por ejemplo «MancoLab».
#   2. Escribe su nombre en src\update.json:   { "repo": "tu-usuario/MancoLab" }
#   3. Instala GitHub CLI (https://cli.github.com) y ejecuta:  gh auth login
#
#  Cada vez que quieras publicar:
#   1. Sube la versión en src\Core.ps1  ($script:ZenVersion = '2.4.0')
#   2. powershell -STA -ExecutionPolicy Bypass -File build\Publish-Release.ps1 -Notes "Qué cambió"
#
#  Sin GitHub CLI: ejecuta build\Build-MancoLab.ps1, entra en tu repositorio → Releases →
#  «Draft a new release», etiqueta v<versión> y arrastra MancoLab.exe y MancoLab.exe.sha256.
# =============================================================================
param([string]$Notes = '', [switch]$Draft)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)

$cfg = [IO.File]::ReadAllText((Join-Path $root 'src\update.json'), [Text.Encoding]::UTF8) | ConvertFrom-Json
$repo = [string]$cfg.repo
if (-not $repo -or $repo -match '^TU-USUARIO/') { throw 'Primero escribe tu repositorio en src\update.json (ej. "tu-usuario/MancoLab").' }
$ver = [regex]::Match([IO.File]::ReadAllText((Join-Path $root 'src\Core.ps1')), "ZenVersion\s*=\s*'([0-9.]+)'").Groups[1].Value
$tag = "v$ver"

$gh = Get-Command gh -ErrorAction SilentlyContinue
if (-not $gh) { throw 'No se encontró GitHub CLI (gh). Instálalo desde https://cli.github.com o sube los archivos a mano (ver instrucciones arriba).' }
& gh release view $tag --repo $repo 2>$null | Out-Null
if ($LASTEXITCODE -eq 0) { throw "La versión $tag ya está publicada. Sube el número en src\Core.ps1 antes de publicar." }

Write-Host "Compilando MancoLab $ver…"
& powershell -STA -NoProfile -ExecutionPolicy Bypass -File (Join-Path $root 'build\Build-MancoLab.ps1')
if ($LASTEXITCODE -ne 0) { throw 'La compilación falló.' }

$exe = Join-Path $root 'MancoLab.exe'
$sha = "$exe.sha256"
if (-not $Notes) { $Notes = "MancoLab $ver" }
$ghArgs = @('release', 'create', $tag, $exe, $sha, '--repo', $repo, '--title', "MancoLab $ver", '--notes', $Notes)
if ($Draft) { $ghArgs += '--draft' }
& gh @ghArgs
if ($LASTEXITCODE -ne 0) { throw 'No se pudo publicar la versión.' }
Write-Host "Publicada $tag en https://github.com/$repo/releases. Los demás la recibirán al abrir MancoLab."
