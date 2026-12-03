# =============================================================================
#  MancoLab - Logo: la «M» de neón azul (src/logo.png, 512 px con esquinas redondeadas).
#  Lo usan la ventana, la barra lateral y el script de compilación (PNG + ICO).
# =============================================================================
function Get-ZenLogoSource {
    $p = Join-Path (Split-Path -Parent $PSCommandPath) 'logo.png'
    if (-not (Test-Path -LiteralPath $p)) { $p = Join-Path $PSScriptRoot 'logo.png' }
    $bi = New-Object Windows.Media.Imaging.BitmapImage
    $bi.BeginInit(); $bi.CacheOption = 'OnLoad'; $bi.UriSource = New-Object Uri $p; $bi.EndInit(); $bi.Freeze()
    return $bi
}

function New-ZenLogo([int]$Size, [bool]$Dark = $true) {
    $src = Get-ZenLogoSource
    $dv = New-Object Windows.Media.DrawingVisual
    [Windows.Media.RenderOptions]::SetBitmapScalingMode($dv, 'HighQuality')
    $dc = $dv.RenderOpen()
    $dc.DrawImage($src, (New-Object Windows.Rect 0, 0, $Size, $Size))
    $dc.Close()
    $bmp = New-Object Windows.Media.Imaging.RenderTargetBitmap $Size, $Size, 96, 96, ([Windows.Media.PixelFormats]::Pbgra32)
    $bmp.Render($dv)
    return $bmp
}
