# =============================================================================
#  Genera el logo (PNG + ICO) y compila MancoLab.exe con la aplicación incrustada.
#  Uso:  powershell -STA -ExecutionPolicy Bypass -File build\Build-MancoLab.ps1
#  No necesita descargar nada: usa el compilador de C# incluido en Windows (.NET Framework 4).
# =============================================================================
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
$build = Join-Path $root 'build'
$assets = Join-Path $root 'assets'
New-Item -ItemType Directory -Path $assets -Force | Out-Null
Add-Type -AssemblyName PresentationCore, PresentationFramework, WindowsBase

# ----------------------------------------------------------------------------- logo (src/Logo.ps1)
. (Join-Path $root 'src\Logo.ps1')
function New-MancoLogo([int]$Size, [bool]$Dark = $true) { New-ZenLogo $Size $Dark }

function Get-PngBytes($Bmp) {
    $enc = New-Object Windows.Media.Imaging.PngBitmapEncoder
    $enc.Frames.Add([Windows.Media.Imaging.BitmapFrame]::Create($Bmp))
    $ms = New-Object IO.MemoryStream
    $enc.Save($ms)
    return $ms.ToArray()
}

[IO.File]::WriteAllBytes((Join-Path $assets 'MancoLab-logo.png'), (Get-PngBytes (New-MancoLogo 512 $true)))
[IO.File]::WriteAllBytes((Join-Path $assets 'MancoLab-logo-light.png'), (Get-PngBytes (New-MancoLogo 512 $false)))

# ICO con entradas PNG (16 a 256 px)
$sizes = 16, 24, 32, 48, 64, 128, 256
$pngs = @($sizes | ForEach-Object { , (Get-PngBytes (New-MancoLogo $_ $true)) })
$ico = New-Object IO.MemoryStream
$w = New-Object IO.BinaryWriter $ico
$w.Write([uint16]0); $w.Write([uint16]1); $w.Write([uint16]$sizes.Count)
$offset = 6 + 16 * $sizes.Count
for ($i = 0; $i -lt $sizes.Count; $i++) {
    $sz = $sizes[$i]
    $w.Write([byte]$(if ($sz -ge 256) { 0 } else { $sz })); $w.Write([byte]$(if ($sz -ge 256) { 0 } else { $sz }))
    $w.Write([byte]0); $w.Write([byte]0); $w.Write([uint16]1); $w.Write([uint16]32)
    $w.Write([uint32]$pngs[$i].Length); $w.Write([uint32]$offset)
    $offset += $pngs[$i].Length
}
foreach ($p in $pngs) { $w.Write([byte[]]$p) }
$w.Flush()
$icoPath = Join-Path $assets 'MancoLab.ico'
[IO.File]::WriteAllBytes($icoPath, $ico.ToArray())
Write-Host "Logo e icono generados en $assets"

# ----------------------------------------------------------------------------- recursos
$files = @(Get-Item (Join-Path $root 'MancoLab.ps1')) + @(Get-ChildItem (Join-Path $root 'src') -File)
$sha = [Security.Cryptography.SHA1]::Create()
$all = New-Object IO.MemoryStream
foreach ($f in $files) { $b = [IO.File]::ReadAllBytes($f.FullName); $all.Write($b, 0, $b.Length) }
# la versión sale de un solo lugar: $script:ZenVersion en src\Core.ps1
$appVer = [regex]::Match([IO.File]::ReadAllText((Join-Path $root 'src\Core.ps1')), "ZenVersion\s*=\s*'([0-9.]+)'").Groups[1].Value
if (-not $appVer) { throw 'No se encontró $script:ZenVersion en src\Core.ps1' }
$asmVer = (@($appVer.Split('.')) + @('0', '0', '0'))[0..3] -join '.'
$version = "$appVer-" + ([BitConverter]::ToString($sha.ComputeHash($all.ToArray())) -replace '-', '').Substring(0, 10).ToLower()
$verFile = Join-Path $build 'payload.version'
[IO.File]::WriteAllText($verFile, $version)

$resArgs = @("/resource:`"$verFile`",payload.version")
foreach ($f in $files) {
    $rel = $f.FullName.Substring($root.Length + 1) -replace '\\', '/'
    $resArgs += "/resource:`"$($f.FullName)`",app/$rel"
}

# ----------------------------------------------------------------------------- compilar
$csc = Join-Path ([Runtime.InteropServices.RuntimeEnvironment]::GetRuntimeDirectory()) 'csc.exe'
if (-not (Test-Path $csc)) { $csc = "$env:WINDIR\Microsoft.NET\Framework64\v4.0.30319\csc.exe" }
$out = Join-Path $root 'MancoLab.exe'
# copias temporales del lanzador y del manifiesto con la versión actual
$tmpCs = Join-Path $env:TEMP 'MancoLab.Launcher.cs'; $tmpMan = Join-Path $env:TEMP 'MancoLab.app.manifest'
[IO.File]::WriteAllText($tmpCs, ([IO.File]::ReadAllText((Join-Path $build 'Launcher.cs')) -replace 'Version\("[0-9.]+"\)', "Version(`"$asmVer`")"), (New-Object Text.UTF8Encoding $true))
[IO.File]::WriteAllText($tmpMan, ([IO.File]::ReadAllText((Join-Path $build 'app.manifest')) -replace 'version="[0-9.]+" name="MancoLab.App"', "version=`"$asmVer`" name=`"MancoLab.App`""), (New-Object Text.UTF8Encoding $true))
$cscArgs = @('/nologo', '/target:winexe', '/optimize+', "/out:`"$out`"", "/win32icon:`"$icoPath`"", "/win32manifest:`"$tmpMan`"",
    '/reference:System.Windows.Forms.dll', '/reference:System.Drawing.dll', '/reference:System.Core.dll',
    "/resource:`"$(Join-Path $assets 'MancoLab-logo.png')`",splash.png") + $resArgs + @("`"$tmpCs`"")
$p = Start-Process -FilePath $csc -ArgumentList $cscArgs -NoNewWindow -Wait -PassThru -RedirectStandardOutput (Join-Path $build 'csc.log')
Get-Content (Join-Path $build 'csc.log') | Write-Host
if ($p.ExitCode -ne 0) { throw "csc terminó con código $($p.ExitCode)" }
Remove-Item (Join-Path $build 'csc.log') -ErrorAction SilentlyContinue
Remove-Item $tmpCs, $tmpMan -ErrorAction SilentlyContinue
# huella SHA-256 para el actualizador (se publica junto al .exe)
$hash = (Get-FileHash -LiteralPath $out -Algorithm SHA256).Hash.ToLower()
[IO.File]::WriteAllText("$out.sha256", "$hash  MancoLab.exe`n")
Write-Host ("MancoLab.exe generado ({0:N0} KB) · versión {1} · SHA-256 {2}" -f ((Get-Item $out).Length / 1KB), $version, $hash)
# firma digital: la clave privada NUNCA está en el proyecto. Indica su ruta con la variable MANCOLAB_SIGNKEY
# (por ejemplo, un archivo en un pendrive). Se publica MancoLab.exe.sig junto al .exe.
$keyPath = $env:MANCOLAB_SIGNKEY
$pubPath = Join-Path $root 'src\update-pubkey.xml'
if ($keyPath -and (Test-Path -LiteralPath $keyPath)) {
    $ZenRoot = $root; . (Join-Path $root 'src\Engine.ps1')
    $sigBytes = New-ZenFileSignature $out ([IO.File]::ReadAllText($keyPath))
    [IO.File]::WriteAllBytes("$out.sig", $sigBytes)
    if (Test-ZenFileSignature $out $sigBytes ([IO.File]::ReadAllText($pubPath))) { Write-Host 'Firmado: MancoLab.exe.sig (verificado con la clave pública de la app).' }
    else { throw 'La firma no coincide con src\update-pubkey.xml: ¿clave equivocada?' }
} elseif (Test-Path -LiteralPath $pubPath) {
    Write-Warning 'Esta versión NO está firmada (falta MANCOLAB_SIGNKEY). Las copias de MancoLab con firma activada no podrán actualizarse a ella.'
}
