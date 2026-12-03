# =============================================================================
#  Propuestas de logo de MancoLab (fondo oscuro + «M»). Genera una lámina para elegir
#  y, con -Pick <letra>, el archivo src\logo.png definitivo.
#  Uso: powershell -STA -File build\Logo-Designs.ps1 [-Pick B]
# =============================================================================
param([string]$Pick = '', [string]$Out = '')
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName PresentationCore, PresentationFramework, WindowsBase
$root = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)

function C($h) { [Windows.Media.ColorConverter]::ConvertFromString($h) }
function B($h) { $b = New-Object Windows.Media.SolidColorBrush (C $h); $b.Freeze(); $b }
function Grad($a, $b, [double]$angle = 45) { New-Object Windows.Media.LinearGradientBrush (C $a), (C $b), $angle }
function Geo($d, $s) { $g = [Windows.Media.Geometry]::Parse($d).Clone(); $g.Transform = New-Object Windows.Media.ScaleTransform $s, $s; $g }
function Pen($brush, $w) { $p = New-Object Windows.Media.Pen $brush, $w; $p.StartLineCap = 'Round'; $p.EndLineCap = 'Round'; $p.LineJoin = 'Round'; $p }
function Pt($x, $y, $s) { New-Object Windows.Point ($x * $s), ($y * $s) }

function Draw-Tile($dc, $s) {
    $bg = New-Object Windows.Media.RadialGradientBrush (C '#1A1A1E'), (C '#09090B')
    $bg.Center = '0.35,0.25'; $bg.GradientOrigin = '0.35,0.25'; $bg.RadiusX = 1; $bg.RadiusY = 1
    $dc.DrawRoundedRectangle($bg, (New-Object Windows.Media.Pen (B '#24FFFFFF'), (0.8 * $s)), (New-Object Windows.Rect (0.5 * $s), (0.5 * $s), (63 * $s), (63 * $s)), (15 * $s), (15 * $s))
}

$designs = [ordered]@{
    A = @{ Name = 'Línea fina'; Draw = {
            param($dc, $s)
            $dc.DrawGeometry($null, (Pen (B '#F4F4F2') (3.4 * $s)), (Geo 'M18,46 L18,18 L32,34 L46,18 L46,46' $s))
        } }
    B = @{ Name = 'Bloque degradado'; Draw = {
            param($dc, $s)
            $dc.DrawGeometry((Grad '#3B82F6' '#22D3EE' 35), $null, (Geo 'M13,48 L13,16 L22,16 L32,29.5 L42,16 L51,16 L51,48 L43,48 L43,30 L32,44 L21,30 L21,48 Z' $s))
        } }
    C = @{ Name = 'Pulso de FPS'; Draw = {
            param($dc, $s)
            $g = Geo 'M8,37 L17,37 L22,20 L32,44 L42,20 L47,37 L56,37' $s
            $dc.DrawGeometry($null, (Pen (B '#2622D3EE') (7 * $s)), $g)
            $dc.DrawGeometry($null, (Pen (B '#22D3EE') (3.6 * $s)), $g)
            $dc.DrawEllipse((B '#FFFFFF'), $null, (Pt 56 37 $s), (2.6 * $s), (2.6 * $s))
        } }
    D = @{ Name = 'Anillo'; Draw = {
            param($dc, $s)
            $dc.DrawEllipse($null, (Pen (B '#A78BFA') (2.6 * $s)), (Pt 32 32 $s), (21 * $s), (21 * $s))
            $dc.DrawGeometry($null, (Pen (B '#F4F4F2') (3.6 * $s)), (Geo 'M23,41 L23,24 L32,33.5 L41,24 L41,41' $s))
        } }
    E = @{ Name = 'M partida'; Draw = {
            param($dc, $s)
            $w = B '#F4F4F2'
            $dc.DrawRoundedRectangle($w, $null, (New-Object Windows.Rect (14 * $s), (16 * $s), (7 * $s), (32 * $s)), (3.5 * $s), (3.5 * $s))
            $dc.DrawRoundedRectangle($w, $null, (New-Object Windows.Rect (43 * $s), (16 * $s), (7 * $s), (32 * $s)), (3.5 * $s), (3.5 * $s))
            $dc.DrawGeometry($null, (Pen $w (6.2 * $s)), (Geo 'M26,20 L32,30 L38,20' $s))
            $dc.DrawEllipse((B '#34D399'), $null, (Pt 32 42 $s), (3.4 * $s), (3.4 * $s))
        } }
    F = @{ Name = 'm redondeada'; Draw = {
            param($dc, $s)
            $dc.DrawGeometry($null, (Pen (Grad '#F97316' '#EC4899' 0) (5.6 * $s)), (Geo 'M15,46 L15,31 A8.5,8.5 0 0 1 32,31 L32,46 M32,31 A8.5,8.5 0 0 1 49,31 L49,46' $s))
        } }
}

function Render-Logo($key, [int]$Size) {
    $dv = New-Object Windows.Media.DrawingVisual
    $dc = $dv.RenderOpen()
    $s = $Size / 64.0
    Draw-Tile $dc $s
    & $designs[$key].Draw $dc $s
    $dc.Close()
    $bmp = New-Object Windows.Media.Imaging.RenderTargetBitmap $Size, $Size, 96, 96, ([Windows.Media.PixelFormats]::Pbgra32)
    $bmp.Render($dv)
    return $bmp
}
function Save-Png($bmp, $path) {
    $enc = New-Object Windows.Media.Imaging.PngBitmapEncoder; $enc.Frames.Add([Windows.Media.Imaging.BitmapFrame]::Create($bmp))
    $fs = [IO.File]::Create($path); $enc.Save($fs); $fs.Close()
}

if ($Pick) {
    $k = $Pick.ToUpper()
    if (-not $designs.Contains($k)) { throw "Diseño '$Pick' no existe (A-F)." }
    Save-Png (Render-Logo $k 512) (Join-Path $root 'src\logo.png')
    "src\logo.png = diseño $k ($($designs[$k].Name))"
    return
}

# lámina comparativa: 3 x 2, cada uno grande + tamaños de icono reales (32 y 16 px)
$cell = 300; $W = 3 * $cell; $H = 2 * ($cell + 70)
$dv = New-Object Windows.Media.DrawingVisual
$dc = $dv.RenderOpen()
$dc.DrawRectangle((B '#1F1F23'), $null, (New-Object Windows.Rect 0, 0, $W, $H))
$tf = New-Object Windows.Media.Typeface 'Segoe UI Semibold'
$i = 0
foreach ($k in $designs.Keys) {
    $x = ($i % 3) * $cell + 22; $y = [math]::Floor($i / 3) * ($cell + 70) + 18
    $dc.DrawImage((Render-Logo $k 256), (New-Object Windows.Rect $x, $y, 256, 256))
    $ft = New-Object Windows.Media.FormattedText "$k · $($designs[$k].Name)", ([Globalization.CultureInfo]::InvariantCulture), 'LeftToRight', $tf, 17, (B '#F2F2F0'), 1.0
    $dc.DrawText($ft, (New-Object Windows.Point $x, ($y + 268)))
    $dc.DrawImage((Render-Logo $k 32), (New-Object Windows.Rect ($x + 200), ($y + 266), 32, 32))
    $dc.DrawImage((Render-Logo $k 16), (New-Object Windows.Rect ($x + 240), ($y + 274), 16, 16))
    $i++
}
$dc.Close()
$sheet = New-Object Windows.Media.Imaging.RenderTargetBitmap $W, $H, 96, 96, ([Windows.Media.PixelFormats]::Pbgra32)
$sheet.Render($dv)
if (-not $Out) { $Out = Join-Path $root 'assets\logo-propuestas.png' }
Save-Png $sheet $Out
"Lámina: $Out"
