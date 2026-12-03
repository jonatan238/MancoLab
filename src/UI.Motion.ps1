# =============================================================================
#  MancoLab - Movimiento (diseño 2.9): píldora del menú que se estira, entrada de página
#  con desenfoque y medidores semicirculares con aguja.
#  El motor solo se engancha al refresco de pantalla mientras hay algo moviéndose y
#  respeta «Animaciones» desactivadas (todo salta directo al valor final).
# =============================================================================

$script:ZenTweens = New-Object System.Collections.ArrayList
$script:ZenTweenOn = $false
$script:ZenInv = [Globalization.CultureInfo]::InvariantCulture

function Get-ZenEase([string]$E, [double]$t) {
    switch ($E) {
        'out3' { return 1 - [math]::Pow(1 - $t, 3) }
        'inout3' { if ($t -lt 0.5) { return 4 * $t * $t * $t } else { return 1 - [math]::Pow(-2 * $t + 2, 3) / 2 } }
        'back' { return 1 + 2.4 * [math]::Pow($t - 1, 3) + 1.4 * [math]::Pow($t - 1, 2) }
        default { return $t }
    }
}

$script:ZenTweenTick = [EventHandler] {
    $now = [DateTime]::Now
    for ($i = $script:ZenTweens.Count - 1; $i -ge 0; $i--) {
        $tw = $script:ZenTweens[$i]; $prog = ($now - $tw.S).TotalMilliseconds / $tw.D
        if ($prog -lt 0) { continue }
        if ($prog -gt 1) { $prog = 1 }
        try { & $tw.Set ($tw.F + ($tw.T - $tw.F) * (Get-ZenEase $tw.E $prog)) } catch { }
        if ($prog -ge 1) { $script:ZenTweens.RemoveAt($i); if ($tw.Done) { try { & $tw.Done } catch { } } }
    }
    if ($script:ZenTweens.Count -eq 0) { [Windows.Media.CompositionTarget]::remove_Rendering($script:ZenTweenTick); $script:ZenTweenOn = $false }
}

# Anima un valor de $From a $To. $Set recibe el valor en cada fotograma (usar .GetNewClosure() y solo variables capturadas).
function Add-ZenTween([double]$From, [double]$To, [double]$Ms, [string]$Ease, [scriptblock]$Set, [double]$Delay = 0, [scriptblock]$Done = $null) {
    if ($script:NoAnim -or -not $script:Settings.Animations) { try { & $Set $To; if ($Done) { & $Done } } catch { }; return }
    [void]$script:ZenTweens.Add(@{ S = [DateTime]::Now.AddMilliseconds($Delay); D = [math]::Max(1, $Ms); F = $From; T = $To; E = $Ease; Set = $Set; Done = $Done })
    if (-not $script:ZenTweenOn) { [Windows.Media.CompositionTarget]::add_Rendering($script:ZenTweenTick); $script:ZenTweenOn = $true }
}

# ----------------------------------------------------------------------------- píldora del menú
$script:NavPillState = @{ T = 0.0; B = 0.0; Ready = $false }
function Update-ZenNavPill([switch]$Instant) {
    $stack = $ui.NavStack; $pill = $ui.NavPill
    if (-not $stack -or -not $pill) { return }
    $rb = @($stack.Children | Where-Object { $_ -is [Windows.Controls.RadioButton] -and $_.IsChecked }) | Select-Object -First 1
    if (-not $rb -or $rb.ActualHeight -le 0) { return }
    $y = $rb.TranslatePoint((New-Object Windows.Point 0, 0), $stack).Y + 1; $h = $rb.ActualHeight - 2
    $s = $script:NavPillState; $pill.Width = $stack.ActualWidth; $pill.Opacity = 1
    if ($Instant -or -not $s.Ready) { $s.T = $y; $s.B = $y + $h; $s.Ready = $true; [Windows.Controls.Canvas]::SetTop($pill, $y); $pill.Height = $h; return }
    $ss = $s; $pp = $pill
    $setT = { param($v) $ss.T = $v; [Windows.Controls.Canvas]::SetTop($pp, $ss.T); $pp.Height = [math]::Max(8, $ss.B - $ss.T) }.GetNewClosure()
    $setB = { param($v) $ss.B = $v; [Windows.Controls.Canvas]::SetTop($pp, $ss.T); $pp.Height = [math]::Max(8, $ss.B - $ss.T) }.GetNewClosure()
    # el borde que va delante llega rápido y el de atrás lo sigue más lento: la píldora se estira y se encoge
    if ($y -gt $s.T) { Add-ZenTween $s.B ($y + $h) 360 'out3' $setB; Add-ZenTween $s.T $y 560 'inout3' $setT }
    else { Add-ZenTween $s.T $y 360 'out3' $setT; Add-ZenTween $s.B ($y + $h) 560 'inout3' $setB }
}

# ----------------------------------------------------------------------------- cambio de página: entra desde abajo, de borroso a nítido
function Show-ZenPage([string]$Key) {
    if (-not $script:PageEls.Contains($Key)) { return }
    foreach ($k in @($script:PageEls.Keys)) { if ($k -ne $Key) { $script:PageEls[$k].Visibility = 'Collapsed' } }
    $el = $script:PageEls[$Key]
    $el.Visibility = 'Visible'
    $nav = $ui[$script:PageDefs[$Key].Nav]
    if ($nav -and -not $nav.IsChecked) { $nav.IsChecked = $true }
    $ui.Crumb.Text = $script:PageDefs[$Key].Title
    $el.Opacity = 1; $el.RenderTransform = $null; $el.Effect = $null
    $script:CurrentPage = $Key
    $sw = [Diagnostics.Stopwatch]::StartNew()
    try { Invoke-ZenPageEnter $Key } catch { Write-ZenLog "Error al abrir la página: $($_.Exception.Message)" 'error' }
    if ($env:MANCOLAB_DEBUGANIM) { Write-ZenLog "Tiempo al abrir «$Key»: $($sw.ElapsedMilliseconds) ms" 'info' }
    # entrada de las tarjetas: después de que la página construya su contenido
    # (un [Action] de PowerShell no guarda las variables locales: se pasa la página por el ámbito del script)
    $script:ZenRevealEl = $el
    $null = $window.Dispatcher.BeginInvoke([Action] { Start-ZenReveal $script:ZenRevealEl }, [Windows.Threading.DispatcherPriority]::Loaded)
}

# Entrada rápida en cada visita: las tarjetas suben y aparecen en cascada (≈0,45 s en total, sin desenfoque:
# el desenfoque de toda la página es caro y en PCs justos se notaba a saltos).
function Start-ZenReveal($Root) {
    if (-not $Root -or $script:NoAnim -or -not $script:Settings.Animations) { return }
    $panel = $Root
    $isDash = ($script:PageEls -and $Root -eq $script:PageEls['dashboard'])
    if ($isDash) { $panel = $ui.DashHost }   # en el Inicio se animan las tarjetas del panel, no el contenedor
    if ($panel -is [Windows.Controls.ScrollViewer]) { $panel = $panel.Content }
    # baja mientras haya un único contenedor
    for ($k = 0; $k -lt 4; $k++) {
        if ($panel -is [Windows.Controls.Panel]) { $vis = @($panel.Children | Where-Object { $_.Visibility -eq 'Visible' }); if ($vis.Count -eq 1 -and $vis[0] -is [Windows.Controls.Panel]) { $panel = $vis[0]; continue } }
        break
    }
    if (-not ($panel -is [Windows.Controls.Panel])) { return }
    if ($env:MANCOLAB_DEBUGANIM) { Write-ZenLog "Animación de entrada: $(@($panel.Children | Where-Object { $_.Visibility -eq 'Visible' }).Count) tarjetas en $($Root.Name)" 'info' }
    # animación NATIVA de WPF (la hace el motor gráfico, sin ejecutar PowerShell en cada fotograma) y, mientras
    # dura, cada tarjeta se dibuja una sola vez como imagen (BitmapCache): moverla y fundirla no la vuelve a pintar.
    $ease = New-Object Windows.Media.Animation.CubicEase; $ease.EasingMode = 'EaseOut'; $ease.Freeze()
    $i = 0
    foreach ($c in @($panel.Children)) {
        if ($i -ge 16) { break }
        if ($c.Visibility -ne 'Visible') { continue }
        $tt = New-Object Windows.Media.TranslateTransform 0, 18; $c.RenderTransform = $tt
        $cache = New-Object Windows.Media.BitmapCache; $cache.RenderAtScale = 1; $c.CacheMode = $cache
        $begin = [TimeSpan]::FromMilliseconds([math]::Min(10, $i) * 32); $dur = New-Object Windows.Duration ([TimeSpan]::FromMilliseconds(300))
        $ao = New-Object Windows.Media.Animation.DoubleAnimation 0, 1, $dur; $ao.BeginTime = $begin; $ao.EasingFunction = $ease; $ao.FillBehavior = 'Stop'
        $ay = New-Object Windows.Media.Animation.DoubleAnimation 18, 0, $dur; $ay.BeginTime = $begin; $ay.EasingFunction = $ease; $ay.FillBehavior = 'Stop'
        $cc = $c
        $ao.Add_Completed({ $cc.CacheMode = $null; $cc.RenderTransform = $null }.GetNewClosure())
        $tt.Y = 0; $c.Opacity = 1   # valores finales (la animación los cubre mientras dura)
        $c.BeginAnimation([Windows.UIElement]::OpacityProperty, $ao)
        $tt.BeginAnimation([Windows.Media.TranslateTransform]::YProperty, $ay)
        $i++
    }
    # medidores: vuelven a barrer desde cero hasta su valor
    if ($isDash -and $script:W) {
        foreach ($r in @($script:W.Values)) {
            if (-not $r.Ring -or -not ($r.Ring.Tag -is [string])) { continue }
            $pp = ([string]$r.Ring.Tag).Split('|'); if ($pp.Count -lt 4) { continue }
            $target = [double]::Parse($pp[3], $script:ZenInv); if ($target -le 0) { continue }
            $r.Ring.Tag = "$($pp[0])|$($pp[1])|$($pp[2])|0"
            Set-ZenRing $r.Ring 0 0 $target
        }
    }
    # números del Inicio que suben
    if ($isDash -and $script:W) {
        foreach ($r in @($script:W.Values)) {
            $tb = $r.Value; if (-not ($tb -is [Windows.Controls.TextBlock])) { continue }
            $m = [regex]::Match([string]$tb.Text, '^(\d+)(.*)$'); if (-not $m.Success) { continue }
            $n = [double]$m.Groups[1].Value; $suf = $m.Groups[2].Value; $t = $tb
            Add-ZenTween 0 $n 650 'out3' { param($v) $t.Text = "$([int][math]::Round($v))$suf" }.GetNewClosure() 80
        }
    }
}
function Start-ZenStagger($Panel, [int]$Max = 14, [int]$Step = 30) { if ($Panel -ne $ui.DashHost) { Start-ZenReveal $Panel } }   # el Inicio ya lo anima Show-ZenPage

# ----------------------------------------------------------------------------- color: cambia el fondo y el acento (no los bordes)
$script:ZenAccents = [ordered]@{
    none   = @('MancoLab', '#4D8DFF', '#22D3EE', @('#2E6BFF', '#22D3EE', '#7C5CFF'))
    purple = @('Morado', '#A78BFA', '#E879F9', @('#7C3AED', '#C026D3', '#4F46E5'))
    blue   = @('Azul', '#4D8DFF', '#60A5FA', @('#1D4ED8', '#3B82F6', '#1E3A8A'))
    cyan   = @('Cian', '#22D3EE', '#34D399', @('#0891B2', '#10B981', '#2563EB'))
    green  = @('Verde', '#34D399', '#A3E635', @('#059669', '#65A30D', '#0D9488'))
    red    = @('Rojo', '#F2555A', '#FB923C', @('#DC2626', '#EA580C', '#BE185D'))
    gold   = @('Dorado', '#F5C451', '#FB923C', @('#D97706', '#EA580C', '#CA8A04'))
}
function Set-ZenAccent([string]$Key, [switch]$Save) {
    if (-not $script:ZenAccents.Contains($Key)) { $Key = 'none' }
    $a = $script:ZenAccents[$Key]
    $cv = { param([string]$h, [byte]$al = 255) $c = [Windows.Media.ColorConverter]::ConvertFromString($h); $c.A = $al; $c }
    $grad = { param($c1, $c2, [string]$end = '1,1') $g = New-Object Windows.Media.LinearGradientBrush; $g.StartPoint = '0,0'; $g.EndPoint = $end; $g.GradientStops.Add((New-Object Windows.Media.GradientStop $c1, 0)); $g.GradientStops.Add((New-Object Windows.Media.GradientStop $c2, 1)); $g.Freeze(); $g }
    $light = ($script:EffectiveTheme -eq 'light')
    $res = @{
        PrimaryBrush      = & $grad (& $cv $a[1]) (& $cv $a[2])
        PrimaryHoverBrush = & $grad (& $cv $a[2]) (& $cv $a[1])
        ChartLineBrush    = & $grad (& $cv $a[1]) (& $cv $a[2]) '1,0'
        ChartFillBrush    = & $grad (& $cv $a[1] 0x66) (& $cv $a[1] 0) '0,1'
    }
    foreach ($k in 'LineBrush', 'LineHiBrush', 'AccentBrush', 'NavActiveBrush') { if ($window.Resources.Contains($k)) { $window.Resources.Remove($k) } }
    foreach ($k in $res.Keys) { if ($window.Resources.Contains($k)) { $window.Resources.Remove($k) }; $window.Resources.Add($k, $res[$k]) }
    # luces del fondo con la gama elegida
    $i = 0
    foreach ($n in 'AmbA', 'AmbB', 'AmbC') {
        $el = $window.FindName($n); if (-not $el) { continue }
        $rg = New-Object Windows.Media.RadialGradientBrush; $rg.GradientStops.Add((New-Object Windows.Media.GradientStop (& $cv $a[3][$i] $(if ($i -eq 0) { 0x55 } else { 0x38 })), 0)); $rg.GradientStops.Add((New-Object Windows.Media.GradientStop (& $cv $a[3][$i] 0), 1)); $rg.Freeze()
        $el.Fill = $rg; $i++
    }
    try { if ($ui.NavPill -and $ui.NavPill.Effect) { $ui.NavPill.Effect.Color = & $cv $a[1] } } catch { }
    $script:Settings.Accent = $Key
    if ($Save) { Save-ZenJson 'settings.json' $script:Settings }
    if ($ui.AccentPanel) { foreach ($rb in $ui.AccentPanel.Children) { if ([string]$rb.Tag -eq $Key) { $rb.IsChecked = $true } } }
}

# ----------------------------------------------------------------------------- medidor semicircular con aguja (sustituye al anillo)
function Format-ZenNum([double]$n) { return $n.ToString('0.##', $script:ZenInv) }
function New-ZenRingXaml([int]$Size, [double]$Thick, [string]$Name) {
    $w = $Size; $h = [int]($Size * 0.58); $cx = $w / 2; $cy = $h - [math]::Ceiling($Thick / 2) - 1; $r = [math]::Min($w / 2 - $Thick / 2 - 1, $cy - $Thick / 2)
    $f = { param($n) Format-ZenNum $n }
    return @"
<Grid Width="$w" Height="$($h + [int]($Size / 4) + 4)">
  <Canvas Width="$w" Height="$h" VerticalAlignment="Top">
    <Path Data="M $(& $f ($cx - $r)),$(& $f $cy) A $(& $f $r),$(& $f $r) 0 0 1 $(& $f ($cx + $r)),$(& $f $cy)" Stroke="{DynamicResource TrackBrush}" StrokeThickness="$(& $f $Thick)" StrokeStartLineCap="Round" StrokeEndLineCap="Round"/>
    <Path x:Name="$Name" Stroke="{DynamicResource ChartLineBrush}" StrokeThickness="$(& $f $Thick)" StrokeStartLineCap="Round" StrokeEndLineCap="Round" Tag="$(& $f $cx)|$(& $f $cy)|$(& $f $r)|0">
      <Path.Effect><DropShadowEffect Color="#4D8DFF" BlurRadius="14" ShadowDepth="0" Opacity="0.45"/></Path.Effect>
    </Path>
    <Path Data="M $(& $f $cx),$(& $f ($cy - 2)) L $(& $f ($cx + $r * 0.74)),$(& $f $cy) L $(& $f $cx),$(& $f ($cy + 2)) Z" Fill="{DynamicResource TextBrush}">
      <Path.RenderTransform><RotateTransform Angle="180" CenterX="$(& $f $cx)" CenterY="$(& $f $cy)"/></Path.RenderTransform>
    </Path>
    <Ellipse Width="8" Height="8" Canvas.Left="$(& $f ($cx - 4))" Canvas.Top="$(& $f ($cy - 4))" Fill="{DynamicResource TextBrush}"/>
  </Canvas>
  <TextBlock x:Name="${Name}Text" Text="—" FontFamily="{DynamicResource DisplayFont}" FontSize="$([int]($Size / 5.6))" FontWeight="Light" HorizontalAlignment="Center" VerticalAlignment="Bottom" Margin="0,6,0,0"/>
</Grid>
"@
}

function Set-ZenRing($El, [double]$Size, [double]$Thick, [double]$Pct) {
    if (-not $El -or -not ($El.Tag -is [string])) { return }
    $p = [math]::Min(100, [math]::Max(0, $Pct))
    $parts = ([string]$El.Tag).Split('|'); $cx = [double]::Parse($parts[0], $script:ZenInv); $cy = [double]::Parse($parts[1], $script:ZenInv); $r = [double]::Parse($parts[2], $script:ZenInv); $last = [double]::Parse($parts[3], $script:ZenInv)
    $El.Tag = "$($parts[0])|$($parts[1])|$($parts[2])|$(Format-ZenNum $p)"
    $needle = $(if ($El.Parent -and $El.Parent.Children.Count -ge 3) { $El.Parent.Children[2].RenderTransform } else { $null })
    $path = $El
    $draw = {
        param($v)
        $a = [math]::PI + [math]::PI * [math]::Max(0.4, $v) / 100
        $fig = New-Object Windows.Media.PathFigure; $fig.StartPoint = New-Object Windows.Point ($cx - $r), $cy
        $fig.Segments.Add((New-Object Windows.Media.ArcSegment (New-Object Windows.Point ($cx + $r * [math]::Cos($a)), ($cy + $r * [math]::Sin($a))), (New-Object Windows.Size $r, $r), 0, $false, ([Windows.Media.SweepDirection]::Clockwise), $true))
        $g = New-Object Windows.Media.PathGeometry; $g.Figures.Add($fig); $path.Data = $g
        $path.Opacity = $(if ($v -lt 0.5) { 0 } else { 1 })
        if ($needle) { $needle.Angle = 180 + 180 * $v / 100 }
    }.GetNewClosure()
    if ([math]::Abs($p - $last) -lt 0.6) { & $draw $p; return }
    Add-ZenTween $last $p $(if ($last -eq 0) { 1100 } else { 600 }) $(if ($last -eq 0) { 'back' } else { 'out3' }) $draw
}

# ----------------------------------------------------------------------------- inicio
function Initialize-ZenMotion {
    if ($ui.NavStack) {
        foreach ($rb in @($ui.NavStack.Children | Where-Object { $_ -is [Windows.Controls.RadioButton] })) { $rb.Add_Checked({ Update-ZenNavPill }) }
        $ui.NavStack.Add_SizeChanged({ Update-ZenNavPill -Instant })
        $ui.NavStack.Add_Loaded({ Update-ZenNavPill -Instant })
    }
    # pantallas pesadas: se preparan de a una, en segundo plano, poco después de abrir MancoLab,
    # para que la primera visita también sea instantánea
    # 2.10: además de preparar los datos (estimate, help, lab), se arma el diseño de cada página pesada: se pone
    # «oculta» (WPF calcula su diseño sin dibujarla) y se vuelve a esconder. La primera visita deja de trabarse.
    # Solo cuando no estás usando el mouse ni el teclado sobre MancoLab.
    $script:ZenLastInput = [datetime]::Now
    $window.Add_PreviewMouseMove({ $script:ZenLastInput = [datetime]::Now })
    $window.Add_PreviewKeyDown({ $script:ZenLastInput = [datetime]::Now })
    $script:ZenWarmQueue = [System.Collections.ArrayList]@()
    foreach ($k in 'estimate', 'help', 'lab') { [void]$script:ZenWarmQueue.Add(@{ Key = $k; Enter = $true }) }
    foreach ($k in 'live', 'diag', 'optimize', 'games', 'hardware', 'processes', 'network', 'settings', 'tools', 'cleaner', 'uninstall', 'startup') {
        if ($script:PageEls.Contains($k)) { [void]$script:ZenWarmQueue.Add(@{ Key = $k; Enter = $false }) }
    }
    # empieza cuando ya terminaron los análisis del arranque (~12 s), para no sumarse a ellos
    $wt = New-Object Windows.Threading.DispatcherTimer; $wt.Interval = [TimeSpan]::FromSeconds(13)
    $wt.Add_Tick({
            param($s)
            $s.Interval = [TimeSpan]::FromMilliseconds(900)
            if ($script:ZenWarmQueue.Count -eq 0) { $s.Stop(); return }
            if ($script:Session -or $script:ZenTweenOn) { return }   # nunca mientras juegas o mientras algo se anima
            if (([datetime]::Now - $script:ZenLastInput).TotalMilliseconds -lt 1200) { return }
            $w = $script:ZenWarmQueue[0]; $script:ZenWarmQueue.RemoveAt(0)
            $k = $w.Key
            if ($script:CurrentPage -eq $k) { return }
            if ($w.Enter) { try { Invoke-ZenPageEnter $k } catch { } }
            if ($k -eq 'processes') { try { Initialize-ZenProcSlots } catch { } }
            try {
                $pe = $script:PageEls[$k]
                if ($pe -and $pe.Visibility -eq 'Collapsed') { $pe.Visibility = 'Hidden'; $pe.UpdateLayout(); if ($script:CurrentPage -ne $k) { $pe.Visibility = 'Collapsed' } }
            } catch { }
        })
    $wt.Start()
    # una sola vez: el «Estado del PC» del Inicio pasa a medidor con aguja (luego se puede cambiar con su botón)
    if ([int]$script:Settings.DesignVer -lt 3) {
        try { if ($script:Layout -and $script:Layout.Modes) { $script:Layout.Modes.score = 'gauge'; Save-ZenLayout; $script:DashRebuild = $true } } catch { }
        $script:Settings.DesignVer = 3; Save-ZenJson 'settings.json' $script:Settings
    }
    # una sola vez: quien tenía el panel por defecto antiguo pasa al nuevo (los paneles personalizados no se tocan)
    if ([int]$script:Settings.DesignVer -lt 4) {
        $old = 'score,cpu,gpu,ram,recs,lastgame,issues,parts,recent,activity,games,profiles,quick,summary,disk,temp,fps,ping'
        try {
            if ($script:Layout -and ((@($script:Layout.Order) -join ',') -eq $old) -and ((@($script:Layout.Hidden) | Sort-Object) -join ',') -eq 'disk,fps,ping,summary,temp') {
                $script:Layout = Get-ZenDefaultLayout; Save-ZenLayout; $script:DashRebuild = $true
            }
        } catch { }
        $script:Settings.DesignVer = 4; Save-ZenJson 'settings.json' $script:Settings
    }
}
