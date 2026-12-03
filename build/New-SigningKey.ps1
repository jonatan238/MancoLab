# =============================================================================
#  MancoLab - Crea la clave de firma de las actualizaciones (se hace UNA sola vez)
#
#  · La clave PRIVADA se guarda donde digas con -PrivateKeyPath. Guárdala en un pendrive
#    o en un lugar que NO se sincronice ni se suba a GitHub. Si la pierdes, tendrás que crear
#    otra y repartir una versión nueva a mano; si alguien la roba, podría firmar versiones.
#  · La clave PÚBLICA se escribe en src\update-pubkey.xml y va dentro de MancoLab.exe:
#    desde esa versión, MancoLab solo instala actualizaciones firmadas con tu clave privada.
#
#  Uso:
#    powershell -ExecutionPolicy Bypass -File build\New-SigningKey.ps1 -PrivateKeyPath E:\MancoLab-firma.xml
#  Para firmar al compilar:
#    $env:MANCOLAB_SIGNKEY = 'E:\MancoLab-firma.xml'; powershell -ExecutionPolicy Bypass -File build\Build-MancoLab.ps1
#    (publica MancoLab.exe, MancoLab.exe.sha256 y MancoLab.exe.sig)
# =============================================================================
param([Parameter(Mandatory = $true)][string]$PrivateKeyPath, [switch]$Force)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
$pub = Join-Path $root 'src\update-pubkey.xml'
if ((Test-Path $pub) -and -not $Force) { throw "Ya existe una clave pública ($pub). Usa -Force solo si de verdad quieres cambiar de clave: las copias instaladas con la clave anterior no aceptarán versiones firmadas con la nueva." }
$full = [IO.Path]::GetFullPath($PrivateKeyPath)
if ($full.StartsWith($root, [StringComparison]::OrdinalIgnoreCase)) { throw 'La clave privada no puede guardarse dentro de la carpeta del proyecto.' }
if ($full -match '\\OneDrive\\|\\Dropbox\\|\\Google Drive\\') { Write-Warning 'Esa carpeta parece sincronizarse con la nube. Mejor un pendrive.' }
$rsa = New-Object System.Security.Cryptography.RSACryptoServiceProvider 3072
[IO.File]::WriteAllText($full, $rsa.ToXmlString($true))
[IO.File]::WriteAllText($pub, $rsa.ToXmlString($false))
$rsa.Dispose()
Write-Host "Clave privada: $full  (guárdala a salvo y no la compartas)"
Write-Host "Clave pública: $pub  (va dentro de la app)"
