# =============================================================================
#  MancoLab - Panel principal personalizable (tarjetas arrastrables, tamaños,
#  estilos número / indicador / gráfico, módulos ocultos)
# =============================================================================

$script:WidgetDefs = [ordered]@{
    score    = @{ Title = 'Estado del PC'; Kind = 'stat'; Icon = 'E9F9'; Modes = @('number', 'gauge') }
    cpu      = @{ Title = 'Procesador'; Kind = 'stat'; Icon = 'E950'; Modes = @('number', 'gauge', 'chart') }
    gpu      = @{ Title = 'Tarjeta gráfica'; Kind = 'stat'; Icon = 'E1E4'; Modes = @('number', 'gauge', 'chart') }
    ram      = @{ Title = 'Memoria'; Kind = 'stat'; Icon = 'E964'; Modes = @('number', 'gauge', 'chart') }
    disk     = @{ Title = 'Disco del sistema'; Kind = 'stat'; Icon = 'EDA2'; Modes = @('number', 'gauge') }
    temp     = @{ Title = 'Temperatura GPU'; Kind = 'stat'; Icon = 'E9CA'; Modes = @('number', 'gauge', 'chart') }
    fps      = @{ Title = 'FPS última partida'; Kind = 'stat'; Icon = 'E7FC'; Modes = @('number') }
    ping     = @{ Title = 'Ping'; Kind = 'stat'; Icon = 'E704'; Modes = @('number', 'chart') }
    activity = @{ Title = 'Actividad en tiempo real'; Kind = 'activity'; Icon = 'E9D2'; Modes = @('chart') }
    issues   = @{ Title = 'Diagnóstico'; Kind = 'issues'; Icon = 'E9D9'; Modes = @() }
    games    = @{ Title = 'Tus juegos'; Kind = 'games'; Icon = 'E7FC'; Modes = @() }
    profiles = @{ Title = 'Perfiles'; Kind = 'profiles'; Icon = 'E9E9'; Modes = @() }
    quick    = @{ Title = 'Acciones rápidas'; Kind = 'quick'; Icon = 'E945'; Modes = @() }
    summary  = @{ Title = 'Tu sistema'; Kind = 'summary'; Icon = 'E7F8'; Modes = @() }
    recs     = @{ Title = 'Recomendaciones'; Kind = 'recs'; Icon = 'E946'; Modes = @() }
    lastgame = @{ Title = 'Última partida'; Kind = 'lastgame'; Icon = 'E7FC'; Modes = @() }
    parts    = @{ Title = 'Componentes'; Kind = 'parts'; Icon = 'E950'; Modes = @() }
    recent   = @{ Title = 'Actividad reciente'; Kind = 'recent'; Icon = 'E81C'; Modes = @() }
}

function Get-ZenDefaultLayout {
    return @{
        # 2.9: arriba las métricas con mini gráfico; al medio la actividad y, al lado, el medidor del estado del PC
        # con los perfiles debajo; abajo recomendaciones, última partida, componentes y actividad reciente
        Order  = @('cpu', 'gpu', 'ram', 'temp', 'activity', 'score', 'profiles', 'recs', 'lastgame', 'parts', 'recent', 'issues', 'quick', 'games', 'summary', 'disk', 'fps', 'ping')
        Hidden = @('issues', 'quick', 'games', 'summary', 'disk', 'fps', 'ping')
        Sizes  = @{ score = 1; cpu = 1; gpu = 1; ram = 1; disk = 1; temp = 1; fps = 1; ping = 1; activity = 3; issues = 1; games = 4; profiles = 1; quick = 2; summary = 2; recs = 2; lastgame = 1; parts = 2; recent = 2 }
        Modes  = @{ score = 'gauge'; cpu = 'chart'; gpu = 'chart'; ram = 'number'; disk = 'gauge'; temp = 'number'; fps = 'number'; ping = 'number' }
        Pos    = @{}
    }
}

function Get-ZenLayout {
    $l = $script:Settings.Dashboard
    $d = Get-ZenDefaultLayout
    if (-not ($l -is [hashtable]) -or -not $l.Order) { return $d }
    foreach ($k in 'Sizes', 'Modes', 'Pos') { if (-not ($l[$k] -is [hashtable])) { $l[$k] = $(if ($k -eq 'Pos') { @{} } else { $d[$k] }) } }
    $l.Order = @(@($l.Order) | Where-Object { $script:WidgetDefs.Contains([string]$_) })
    # widgets nuevos: «Recomendaciones», «Última partida» (2.7), «Componentes» y «Actividad reciente» (2.8) aparecen visibles; el resto, ocultos
    foreach ($id in $script:WidgetDefs.Keys) { if ($l.Order -notcontains $id) { $l.Order += $id; if ($id -notin 'recs', 'lastgame', 'parts', 'recent') { $l.Hidden = @($l.Hidden) + $id }; if (-not $l.Sizes[$id]) { $l.Sizes[$id] = $d.Sizes[$id] } } }
    $l.Hidden = @(@($l.Hidden) | Where-Object { $_ })
    return $l
}

function Save-ZenLayout { $script:Settings.Dashboard = $script:Layout; Save-ZenJson 'settings.json' $script:Settings }

$script:Layout = Get-ZenLayout
$script:W = @{}
$script:DashEdit = $false
$script:PingHist = New-Object System.Collections.Generic.List[double]
$script:CpuHist = New-Object System.Collections.Generic.List[double]
$script:GpuHist = New-Object System.Collections.Generic.List[double]
$script:RamHist = New-Object System.Collections.Generic.List[double]
$script:TempHist = New-Object System.Collections.Generic.List[double]

# ----------------------------------------------------------------------------- piezas comunes
function New-ZenRingXaml([int]$Size, [double]$Thick, [string]$Name) {
    return @"
<Grid Width="$Size" Height="$Size">
  <Ellipse Stroke="{DynamicResource TrackBrush}" StrokeThickness="$Thick"/>
  <Ellipse x:Name="$Name" StrokeThickness="$Thick" Stroke="{DynamicResource TextBrush}" StrokeDashCap="Round" StrokeDashArray="0 100" RenderTransformOrigin="0.5,0.5"><Ellipse.RenderTransform><RotateTransform Angle="-90"/></Ellipse.RenderTransform></Ellipse>
  <TextBlock x:Name="${Name}Text" Text="—" FontFamily="{DynamicResource DisplayFont}" FontSize="$([int]($Size/4.4))" FontWeight="Light" HorizontalAlignment="Center" VerticalAlignment="Center"/>
</Grid>
"@
}

function Set-ZenRing($El, [double]$Size, [double]$Thick, [double]$Pct) {
    if (-not $El) { return }
    $p = [math]::Min(100, [math]::Max(0, $Pct))
    $c = [math]::PI * ($Size - $Thick)
    $len = [math]::Max(0.01, ($c * $p / 100) / $Thick - 1)
    $dc = New-Object Windows.Media.DoubleCollection
    $dc.Add($len); $dc.Add($c / $Thick + 20)
    $El.StrokeDashArray = $dc
    $El.Opacity = $(if ($p -lt 0.8) { 0 } else { 1 })
}

function Set-ZenSpark($Line, $Hist, [double]$Max = 100, $Area = $null) {
    if (-not $Line) { return }
    $cv = $Line.Parent
    $w = $cv.ActualWidth; $h = $cv.ActualHeight
    if ($w -le 4 -or $h -le 4) { return }
    # 2.10: los puntos se calculan en C# (MancoLab.Chart) y WPF los lee de una vez: 10-20 veces más rápido
    if ($script:HasChart -or ($null -eq $script:HasChart -and ($script:HasChart = [bool]('MancoLab.Chart' -as [type])))) {
        $arr = $(if ($Hist -is [Collections.Generic.List[double]]) { $Hist.ToArray() } else { [double[]]@($Hist) })
        $s = [MancoLab.Chart]::Spark($arr, $w, $h, $Max, $false)
        if (-not $s) { $Line.Points = $null; return }
        $Line.Points = [Windows.Media.PointCollection]::Parse($s)
        if ($Area -and $arr.Length -gt 1) { $Area.Points = [Windows.Media.PointCollection]::Parse([MancoLab.Chart]::Spark($arr, $w, $h, $Max, $true)) }
        return
    }
    $n = 60; $step = $w / ($n - 1)
    $pc = New-Object Windows.Media.PointCollection
    $cnt = $Hist.Count
    for ($i = 0; $i -lt $cnt; $i++) {
        $v = [math]::Min($Max, [math]::Max(0, $Hist[$i]))
        $pc.Add((New-Object Windows.Point ($w - ($cnt - 1 - $i) * $step), ($h - ($v / $Max) * ($h - 4) - 2)))
    }
    $Line.Points = $pc
    if ($Area -and $pc.Count -gt 1) {
        $ap = New-Object Windows.Media.PointCollection
        foreach ($p in $pc) { $ap.Add($p) }
        $ap.Add((New-Object Windows.Point $pc[$pc.Count - 1].X, $h)); $ap.Add((New-Object Windows.Point $pc[0].X, $h))
        $Area.Points = $ap
    }
}

# ----------------------------------------------------------------------------- construcción de cada tarjeta
function New-ZenWidgetContent([string]$Id, [int]$Span, [string]$Mode) {
    $d = $script:WidgetDefs[$Id]
    $refs = @{}
    switch ($d.Kind) {
        'stat' {
            if ($Mode -eq 'gauge') {
                $xaml = @"
<Grid>
  <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
  $(New-ZenRingXaml 74 6 'Ring')
  <StackPanel Grid.Column="1" Margin="16,0,0,0" VerticalAlignment="Center">
    <TextBlock Text="$(X $d.Title)" Style="{DynamicResource Label}"/>
    <TextBlock x:Name="Main" Text="—" FontSize="14" FontWeight="SemiBold" Margin="0,5,0,2" TextTrimming="CharacterEllipsis"/>
    <TextBlock x:Name="Sub" Text="" FontSize="11.5" Foreground="{DynamicResource Text3Brush}" TextTrimming="CharacterEllipsis"/>
  </StackPanel>
</Grid>
"@
            } elseif ($Mode -eq 'chart') {
                $xaml = @"
<DockPanel>
  <Grid DockPanel.Dock="Top">
    <TextBlock Text="$(X $d.Title)" Style="{DynamicResource Label}"/>
    <TextBlock x:Name="Value" Text="—" FontFamily="{DynamicResource DisplayFont}" FontSize="20" FontWeight="Light" HorizontalAlignment="Right" Margin="0,-4,0,0"/>
  </Grid>
  <TextBlock x:Name="Sub" DockPanel.Dock="Bottom" Text="" FontSize="11.5" Foreground="{DynamicResource Text3Brush}" TextTrimming="CharacterEllipsis"/>
  <Canvas x:Name="SparkCanvas" ClipToBounds="True" Margin="0,8,0,6">
    <Polygon x:Name="SparkArea" Fill="{DynamicResource ChartFillBrush}"/>
    <Polyline x:Name="Spark" Stroke="{DynamicResource ChartLineBrush}" StrokeThickness="2" StrokeLineJoin="Round"/>
  </Canvas>
</DockPanel>
"@
            } else {
                $xaml = @"
<Grid>
  <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
  <StackPanel VerticalAlignment="Center">
    <TextBlock Text="$(X $d.Title)" Style="{DynamicResource Label}"/>
    <TextBlock x:Name="Value" Text="—" Style="{DynamicResource Num}" Margin="0,8,0,4"/>
    <TextBlock x:Name="Sub" Text="" FontSize="11.5" Foreground="{DynamicResource Text3Brush}" TextTrimming="CharacterEllipsis"/>
  </StackPanel>
  <Border Grid.Column="1" BorderBrush="{DynamicResource LineBrush}" BorderThickness="1,0,0,0" Margin="14,-20,-20,-20" Padding="22,0" Width="96">
    <Grid VerticalAlignment="Center" HorizontalAlignment="Center">
      <Border Width="40" Height="40" CornerRadius="11" Background="{DynamicResource IconTileBrush}" BorderBrush="{DynamicResource LineBrush}" BorderThickness="1" Margin="6,6,0,0" Opacity="0.5"/>
      <Border Style="{DynamicResource IconTile}" Margin="0,0,6,6"><TextBlock Text="&#x$($d.Icon);" Style="{DynamicResource Icon}" FontSize="15"/></Border>
    </Grid>
  </Border>
</Grid>
"@
            }
        }
        'activity' {
            $xaml = @"
<DockPanel>
  <Grid DockPanel.Dock="Top" Margin="0,0,0,4">
    <StackPanel>
      <TextBlock Text="Actividad en tiempo real" Style="{DynamicResource H3}"/>
      <TextBlock Text="Rendimiento constante, segundo a segundo." Style="{DynamicResource Body}" Margin="0,2,0,0"/>
    </StackPanel>
    <StackPanel Orientation="Horizontal" HorizontalAlignment="Right" VerticalAlignment="Top">
      <Line X1="0" X2="14" Y1="0" Y2="0" Stroke="{DynamicResource TextBrush}" StrokeThickness="1.6" VerticalAlignment="Center"/><TextBlock Text="CPU" FontSize="11.5" Foreground="{DynamicResource Text2Brush}" Margin="6,0,14,0"/>
      <Line X1="0" X2="14" Y1="0" Y2="0" Stroke="{DynamicResource Text2Brush}" StrokeThickness="1.4" StrokeDashArray="2 2" VerticalAlignment="Center"/><TextBlock Text="GPU" FontSize="11.5" Foreground="{DynamicResource Text2Brush}" Margin="6,0,14,0"/>
      <Line X1="0" X2="14" Y1="0" Y2="0" Stroke="{DynamicResource Text3Brush}" StrokeThickness="1.2" StrokeDashArray="0.5 2" StrokeDashCap="Round" VerticalAlignment="Center"/><TextBlock Text="RAM" FontSize="11.5" Foreground="{DynamicResource Text2Brush}" Margin="6,0,0,0"/>
    </StackPanel>
  </Grid>
  <StackPanel DockPanel.Dock="Top" Orientation="Horizontal" Margin="0,10,0,8">
    <TextBlock x:Name="Value" Text="—" FontFamily="{DynamicResource DisplayFont}" FontSize="21" FontWeight="Light"/>
    <TextBlock x:Name="Sub" Text="uso medio de CPU" Foreground="{DynamicResource Text2Brush}" FontSize="12" VerticalAlignment="Bottom" Margin="8,0,0,3"/>
  </StackPanel>
  <Grid>
    <Grid.ColumnDefinitions><ColumnDefinition Width="28"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
    <Grid>
      <TextBlock Text="100" FontSize="10" Foreground="{DynamicResource Text3Brush}" VerticalAlignment="Top"/>
      <TextBlock Text="50" FontSize="10" Foreground="{DynamicResource Text3Brush}" VerticalAlignment="Center"/>
      <TextBlock Text="0" FontSize="10" Foreground="{DynamicResource Text3Brush}" VerticalAlignment="Bottom"/>
    </Grid>
    <Canvas x:Name="Chart" Grid.Column="1" ClipToBounds="True">
      <Polygon x:Name="CpuArea" Fill="{DynamicResource ChartFillBrush}"/>
      <Polyline x:Name="RamLine" Stroke="{DynamicResource Text3Brush}" StrokeThickness="1.2" StrokeDashArray="0.5 2.5" StrokeDashCap="Round"/>
      <Polyline x:Name="GpuLine" Stroke="{DynamicResource Text2Brush}" StrokeThickness="1.4" StrokeDashArray="3 3"/>
      <Polyline x:Name="CpuLine" Stroke="{DynamicResource ChartLineBrush}" StrokeThickness="2.2" StrokeLineJoin="Round"/>
    </Canvas>
  </Grid>
</DockPanel>
"@
        }
        'issues' {
            $xaml = @"
<DockPanel>
  <Grid DockPanel.Dock="Top" Margin="0,0,0,10">
    <TextBlock Text="Diagnóstico" Style="{DynamicResource H3}"/>
    <Button x:Name="More" Style="{DynamicResource BtnGhost}" HorizontalAlignment="Right" Padding="6,3" Margin="0,-4,-6,0"><StackPanel Orientation="Horizontal"><TextBlock Text="Ver todo" FontSize="11.5"/><TextBlock Text="&#xE8A7;" FontFamily="{DynamicResource IconFont}" FontSize="9" Margin="6,0,0,0" VerticalAlignment="Center"/></StackPanel></Button>
  </Grid>
  <Grid DockPanel.Dock="Bottom" Margin="0,8,0,0">
    <StackPanel Orientation="Horizontal"><Ellipse x:Name="Dot" Width="6" Height="6" Fill="{DynamicResource OkBrush}" VerticalAlignment="Center" Margin="0,0,7,0"/><TextBlock x:Name="Foot" Text="Analizando…" FontSize="11" Foreground="{DynamicResource Text3Brush}"/></StackPanel>
    <Border Style="{DynamicResource Badge}" HorizontalAlignment="Right"><TextBlock x:Name="Badge" Text="—" FontSize="10.5" Foreground="{DynamicResource Text2Brush}"/></Border>
  </Grid>
  <StackPanel x:Name="List"/>
</DockPanel>
"@
        }
        'recs' {
            $xaml = @"
<DockPanel>
  <TextBlock DockPanel.Dock="Top" Text="Recomendaciones" Style="{DynamicResource H3}" Margin="0,0,0,10"/>
  <StackPanel DockPanel.Dock="Bottom" Orientation="Horizontal" Margin="0,8,0,0"><Ellipse x:Name="Dot" Width="6" Height="6" Fill="{DynamicResource OkBrush}" VerticalAlignment="Center" Margin="0,0,7,0"/><TextBlock x:Name="Foot" Text="Analizando…" FontSize="11.5" Foreground="{DynamicResource Text2Brush}"/></StackPanel>
  <StackPanel x:Name="List"/>
</DockPanel>
"@
        }
        'lastgame' {
            $xaml = @"
<DockPanel>
  <TextBlock DockPanel.Dock="Top" Text="Última partida" Style="{DynamicResource H3}" Margin="0,0,0,10"/>
  <StackPanel DockPanel.Dock="Bottom" Orientation="Horizontal" Margin="0,8,0,0"><Ellipse x:Name="Dot" Width="6" Height="6" Fill="{DynamicResource Text3Brush}" VerticalAlignment="Center" Margin="0,0,7,0"/><TextBlock x:Name="Foot" Text="" FontSize="11.5" Foreground="{DynamicResource Text2Brush}"/></StackPanel>
  <StackPanel x:Name="List"/>
</DockPanel>
"@
        }
        { $_ -in 'parts', 'recent' } {
            $xaml = @"
<DockPanel>
  <TextBlock DockPanel.Dock="Top" Text="$(X $d.Title)" Style="{DynamicResource H3}" Margin="0,0,0,12"/>
  <StackPanel DockPanel.Dock="Bottom" Orientation="Horizontal" Margin="0,8,0,0"><Ellipse x:Name="Dot" Width="6" Height="6" Fill="{DynamicResource Text3Brush}" VerticalAlignment="Center" Margin="0,0,7,0"/><TextBlock x:Name="Foot" Text="" FontSize="11.5" Foreground="{DynamicResource Text2Brush}"/></StackPanel>
  <ScrollViewer VerticalScrollBarVisibility="Auto"><StackPanel x:Name="List"/></ScrollViewer>
</DockPanel>
"@
        }
        'games' {
            $xaml = @"
<DockPanel>
  <Grid DockPanel.Dock="Top" Margin="0,0,0,14">
    <StackPanel Orientation="Horizontal">
      <TextBlock Text="Tus juegos" Style="{DynamicResource H3}" VerticalAlignment="Center"/>
      <Border Style="{DynamicResource Badge}"><TextBlock x:Name="Count" Text="0" FontSize="10.5" Foreground="{DynamicResource Text2Brush}"/></Border>
    </StackPanel>
    <Button x:Name="More" Style="{DynamicResource BtnGhost}" HorizontalAlignment="Right" Padding="6,3" Margin="0,-4,-6,0"><StackPanel Orientation="Horizontal"><TextBlock Text="Ver todos" FontSize="11.5"/><TextBlock Text="&#xE72A;" FontFamily="{DynamicResource IconFont}" FontSize="10" Margin="6,0,0,0" VerticalAlignment="Center"/></StackPanel></Button>
  </Grid>
  <UniformGrid x:Name="Cards" Rows="1" Margin="-6,0"/>
</DockPanel>
"@
        }
        'profiles' {
            $cols = $(if ($Span -ge 3) { 4 } elseif ($Span -eq 2) { 2 } else { 1 })
            $xaml = @"
<DockPanel>
  <TextBlock DockPanel.Dock="Top" Text="Perfiles de optimización" Style="{DynamicResource H3}" Margin="0,0,0,12"/>
  <UniformGrid x:Name="Grid" Columns="$cols" Margin="-4"/>
</DockPanel>
"@
        }
        'quick' {
            $cols = $(if ($Span -ge 3) { 6 } else { 3 })
            $xaml = @"
<DockPanel>
  <TextBlock DockPanel.Dock="Top" Text="Acciones rápidas" Style="{DynamicResource H3}" Margin="0,0,0,12"/>
  <UniformGrid x:Name="Grid" Columns="$cols" Margin="-4"/>
</DockPanel>
"@
        }
        'summary' {
            $xaml = @"
<DockPanel>
  <TextBlock DockPanel.Dock="Top" Text="Tu sistema" Style="{DynamicResource H3}" Margin="0,0,0,8"/>
  <StackPanel x:Name="List"/>
</DockPanel>
"@
        }
    }
    $el = New-ZenUi $xaml
    foreach ($n in 'Value', 'Sub', 'Main', 'Ring', 'RingText', 'Spark', 'SparkArea', 'Chart', 'CpuLine', 'GpuLine', 'RamLine', 'CpuArea', 'List', 'More', 'Foot', 'Dot', 'Badge', 'Count', 'Cards', 'Grid') {
        $f = $el.FindName($n); if ($f) { $refs[$n] = $f }
    }
    return @{ El = $el; Refs = $refs }
}

function Get-ZenWidgetHeight([string]$Kind, [int]$Span) {
    switch ($Kind) {
        'stat' { 132 } 'activity' { 330 } 'issues' { 330 } 'games' { 268 } 'summary' { 300 } 'recs' { 330 } 'lastgame' { 330 } 'parts' { 360 } 'recent' { 360 }
        'profiles' { if ($Span -ge 3) { 178 } elseif ($Span -eq 2) { 262 } else { 430 } }
        'quick' { if ($Span -ge 3) { 150 } else { 240 } }
        default { 200 }
    }
}

function New-ZenWidget([string]$Id, [double]$ColW) {
    $d = $script:WidgetDefs[$Id]
    $span = [int]$script:Layout.Sizes[$Id]; if ($span -lt 1) { $span = 1 }
    $mode = [string]$script:Layout.Modes[$Id]; if (-not $mode -and $d.Modes.Count) { $mode = $d.Modes[0] }
    $content = New-ZenWidgetContent $Id $span $mode
    $hasModes = $(if ($d.Modes.Count -gt 1) { 'Visible' } else { 'Collapsed' })
    $root = New-ZenUi @"
<Grid Margin="7" AllowDrop="True" Tag="$Id" VerticalAlignment="Top">
  <Border x:Name="Card" Style="{DynamicResource Glass}" Padding="20"/>
  <Button x:Name="BInfo" Style="{DynamicResource BtnSquare}" Width="22" Height="22" FontSize="11" Content="&#xE9CE;" HorizontalAlignment="Right" VerticalAlignment="Bottom" Margin="0,0,10,10" Opacity="0.7" ToolTip="¿Qué es esto?" Cursor="Hand" Visibility="Collapsed"/>
  <Border x:Name="Edit" Visibility="Collapsed" CornerRadius="14" BorderBrush="{DynamicResource Text3Brush}" BorderThickness="1.5" Background="#01000000" Cursor="SizeAll">
   <Grid>
    <Border x:Name="Grip" Width="26" Height="26" HorizontalAlignment="Right" VerticalAlignment="Bottom" Margin="0,0,3,3" Cursor="SizeWE" Background="#01000000" ToolTip="Arrastra para cambiar el ancho">
      <Path Data="M15,5 L5,15 M15,10 L10,15" Stroke="{DynamicResource Text2Brush}" StrokeThickness="1.6" StrokeStartLineCap="Round" StrokeEndLineCap="Round" HorizontalAlignment="Center" VerticalAlignment="Center"/>
    </Border>
    <StackPanel Orientation="Horizontal" HorizontalAlignment="Right" VerticalAlignment="Top" Margin="0,8,8,0">
      <Border Background="{DynamicResource PopupBrush}" BorderBrush="{DynamicResource LineHiBrush}" BorderThickness="1" CornerRadius="9" Padding="2">
        <StackPanel Orientation="Horizontal">
          <Button x:Name="BSize" Style="{DynamicResource BtnSquare}" Width="28" Height="28" FontSize="12" Content="&#xE740;" ToolTip="Cambiar tamaño" Tag="$Id" Cursor="Hand"/>
          <Button x:Name="BMode" Style="{DynamicResource BtnSquare}" Width="28" Height="28" FontSize="12" Content="&#xE9D2;" ToolTip="Número, indicador o gráfico" Tag="$Id" Visibility="$hasModes" Cursor="Hand"/>
          <Button x:Name="BHide" Style="{DynamicResource BtnSquare}" Width="28" Height="28" FontSize="12" Content="&#xED1A;" ToolTip="Ocultar" Tag="$Id" Cursor="Hand"/>
        </StackPanel>
      </Border>
    </StackPanel>
   </Grid>
  </Border>
</Grid>
"@
    $root.FindName('Card').Child = $content.El
    $root.Width = [math]::Max(120, $ColW * $span - 14)
    $root.Height = Get-ZenWidgetHeight $d.Kind $span
    $content.Refs.Root = $root
    $content.Refs.Mode = $mode
    $content.Refs.Span = $span
    $script:W[$Id] = $content.Refs
    # botón «¿qué es esto?» en las tarjetas que miden algo
    $ex = @{ score = 'health'; cpu = 'cpu'; gpu = 'gpu'; ram = 'ram'; disk = 'disk'; temp = 'gputemp'; fps = 'fps'; ping = 'ping' }[$Id]
    if ($ex -and $script:ZenExplain.ContainsKey($ex)) { $bi = $root.FindName('BInfo'); $bi.Tag = $ex; $bi.Visibility = 'Visible'; Add-ZenClick $bi { param($s) Show-ZenExplain ([string]$s.Tag) } }
    $edit = $root.FindName('Edit')
    $edit.Visibility = $(if ($script:DashEdit) { 'Visible' } else { 'Collapsed' })
    Add-ZenClick $root.FindName('BSize') { param($s) $id = [string]$s.Tag; $cur = [int]$script:Layout.Sizes[$id]; Set-ZenDashSize $id $(if ($cur -ge 4) { 1 } else { $cur + 1 }) }
    Add-ZenClick $root.FindName('BMode') { param($s) $id = [string]$s.Tag; $m = @($script:WidgetDefs[$id].Modes); $i = [array]::IndexOf($m, [string]$script:Layout.Modes[$id]); $script:Layout.Modes[$id] = $m[($i + 1) % $m.Count]; Save-ZenLayout; Show-ZenDashboard }
    Add-ZenClick $root.FindName('BHide') { param($s) $id = [string]$s.Tag; $script:Layout.Hidden = @($script:Layout.Hidden) + $id; [void]$script:Layout.Pos.Remove($id); Save-ZenLayout; Show-ZenDashboard }
    # arrastrar (mover la tarjeta) o la esquina inferior derecha (cambiar el ancho): las demás se acomodan en vivo
    $root.Add_PreviewMouseLeftButtonDown({
            param($s, $e)
            if (-not $script:DashEdit -or $script:Drag) { return }
            $grip = $false; $o = $e.OriginalSource
            while ($o -and $o -ne $s) {
                if ($o -is [Windows.Controls.Primitives.ButtonBase]) { return }
                if ($o -is [Windows.FrameworkElement] -and $o.Name -eq 'Grip') { $grip = $true }
                $o = $(if ($o -is [Windows.Media.Visual]) { [Windows.Media.VisualTreeHelper]::GetParent($o) } else { [Windows.LogicalTreeHelper]::GetParent($o) })
            }
            $id = [string]$s.Tag; $it = $script:DashItems[$id]; if (-not $it) { return }
            $script:Drag = @{ Id = $id; Resize = $grip; Start = $e.GetPosition($ui.DashHost); L = $it.X * $script:DashColW; T = [double]$it.Y; W = $it.W; Moved = $false; Key = ''; Preview = $null }
            [void]$s.CaptureMouse(); $e.Handled = $true
        })
    $root.Add_PreviewMouseMove({ param($s, $e) if ($script:Drag -and $script:Drag.Id -eq [string]$s.Tag) { Move-ZenDashDrag $s $e } })
    $root.Add_PreviewMouseLeftButtonUp({ param($s, $e) if ($script:Drag -and $script:Drag.Id -eq [string]$s.Tag) { $e.Handled = $true; $s.ReleaseMouseCapture() } })
    $root.Add_LostMouseCapture({ param($s, $e) if ($script:Drag -and $script:Drag.Id -eq [string]$s.Tag) { Complete-ZenDashDrag $s } })
    Initialize-ZenWidget $Id
    return $root
}

function Initialize-ZenWidget([string]$Id) {
    $r = $script:W[$Id]
    switch ($Id) {
        'issues' { Add-ZenClick $r.More { Show-ZenPage 'diag' }; Update-ZenIssuesWidget }
        'games' { Add-ZenClick $r.More { Show-ZenPage 'games' }; Update-ZenGamesWidget }
        'profiles' {
            $grads = @{ competitive = 'ECAD'; balanced = 'E9E9'; laptop = 'E7F8'; streaming = 'E714' }
            foreach ($k in $script:ZenProfiles.Keys) {
                $p = $script:ZenProfiles[$k]
                $b = New-ZenUi @"
<Button Style="{DynamicResource BtnCard}" Margin="4" Padding="12,11" Tag="$k" HorizontalContentAlignment="Stretch" VerticalContentAlignment="Center" ToolTip="$($p.Ids.Count) ajustes · pulsa para revisar antes de aplicar">
  <Grid>
    <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
    <Border Style="{DynamicResource IconTile}" Width="32" Height="32" CornerRadius="9" VerticalAlignment="Top"><TextBlock Text="&#x$($grads[$k]);" Style="{DynamicResource Icon}" FontSize="13"/></Border>
    <StackPanel Grid.Column="1" Margin="11,0,6,0" VerticalAlignment="Center">
      <TextBlock Text="$(X $p.Name)" FontSize="13" FontWeight="SemiBold" Foreground="{DynamicResource TextBrush}" TextTrimming="CharacterEllipsis"/>
      <TextBlock Text="$(X $p.Desc)" FontSize="11.5" LineHeight="15" LineStackingStrategy="BlockLineHeight" MaxHeight="30" Foreground="{DynamicResource Text2Brush}" TextWrapping="Wrap" TextTrimming="CharacterEllipsis" Margin="0,2,0,0"/>
    </StackPanel>
    <TextBlock Grid.Column="2" Text="&#xE76C;" FontFamily="{DynamicResource IconFont}" FontSize="10" Foreground="{DynamicResource Text3Brush}" VerticalAlignment="Center"/>
  </Grid>
</Button>
"@
                Add-ZenClick $b { param($s) Start-ZenProfile ([string]$s.Tag) }
                [void]$r.Grid.Children.Add($b)
            }
        }
        'quick' {
            foreach ($q in @(@('ram', 'E964', 'Liberar RAM'), @('clean', 'EA99', 'Limpiar'), @('boost', 'E945', 'Modo Boost'), @('speed', 'EC4A', 'Test de internet'), @('dns', 'E895', 'Vaciar DNS'), @('restore', 'E777', 'Restauración'))) {
                $b = New-ZenUi @"
<Button Style="{DynamicResource BtnCard}" Margin="4" Padding="12,14" Tag="$($q[0])">
  <StackPanel HorizontalAlignment="Center">
    <TextBlock Text="&#x$($q[1]);" Style="{DynamicResource Icon}" FontSize="19"/>
    <TextBlock Text="$(X $q[2])" FontSize="12" Foreground="{DynamicResource Text2Brush}" Margin="0,9,0,0" HorizontalAlignment="Center" TextWrapping="Wrap" TextAlignment="Center"/>
  </StackPanel>
</Button>
"@
                Add-ZenClick $b {
                    param($s)
                    switch ([string]$s.Tag) {
                        'ram' { Start-ZenRamClean 'standby' } 'clean' { Show-ZenPage 'cleaner' } 'boost' { Switch-ZenBoost }
                        'speed' { Show-ZenPage 'network'; Start-ZenSpeedTest } 'dns' { Start-ZenNetTool 'flushdns' } 'restore' { Start-ZenRestorePoint }
                    }
                }
                [void]$r.Grid.Children.Add($b)
            }
        }
        'summary' { Update-ZenSummaryWidget }
    }
}

# ----------------------------------------------------------------------------- cuadrícula libre
#  4 columnas; cada tarjeta guarda su columna y su altura en píxeles (Layout.Pos = 'x,y').
#  Al soltar una tarjeta, las que choquen se empujan hacia abajo y luego todo «sube» para no
#  dejar huecos: se puede dejar en cualquier lugar libre y el resto se acomoda solo.
$script:DashCols = 4
$script:DashItems = [ordered]@{}
$script:DashColW = 200
$script:Drag = $null

function Test-ZenDashHit($A, $B) { return ($A.X -lt $B.X + $B.W -and $B.X -lt $A.X + $A.W -and $A.Y -lt $B.Y + $B.H -and $B.Y -lt $A.Y + $A.H) }

function Copy-ZenDashItems {
    $c = [ordered]@{}
    foreach ($k in $script:DashItems.Keys) { $i = $script:DashItems[$k]; $c[$k] = @{ Id = $k; X = $i.X; Y = $i.Y; W = $i.W; H = $i.H } }
    return $c
}

function Get-ZenDashSlotH([string]$Id, [int]$Span) { return (Get-ZenWidgetHeight $script:WidgetDefs[$Id].Kind $Span) + 14 }

function Resolve-ZenDashLayout($Items, [string]$Fixed = '') {
    $rest = @($Items.Values | Where-Object { $_.Id -ne $Fixed } | Sort-Object { $_.Y }, { $_.X })
    $placed = New-Object System.Collections.ArrayList
    if ($Fixed -and $Items.Contains($Fixed)) {
        $f = $Items[$Fixed]; $f.Y = [math]::Max(0, $f.Y)
        # si cae sobre la mitad de abajo de otra tarjeta, se pone debajo de ella; si cae en la mitad de arriba, la empuja
        do {
            $moved = $false
            foreach ($o in $rest) { if ((Test-ZenDashHit $f $o) -and $f.Y -gt $o.Y + $o.H / 2) { $f.Y = $o.Y + $o.H; $moved = $true } }
        } while ($moved)
        [void]$placed.Add($f)
    }
    foreach ($o in $rest) {
        do {
            $moved = $false
            foreach ($p in $placed) { if (Test-ZenDashHit $o $p) { $o.Y = $p.Y + $p.H; $moved = $true } }
        } while ($moved)
        [void]$placed.Add($o)
    }
    # gravedad: cada tarjeta sube hasta tocar la de arriba
    $done = New-Object System.Collections.ArrayList
    foreach ($o in @($placed | Sort-Object { $_.Y }, { if ($_.Id -eq $Fixed) { 0 } else { 1 } }, { $_.X })) {
        $top = 0
        foreach ($p in $done) { if ($o.X -lt $p.X + $p.W -and $p.X -lt $o.X + $o.W -and $p.Y + $p.H -gt $top) { $top = $p.Y + $p.H } }
        $o.Y = $top
        [void]$done.Add($o)
    }
}

# primer hueco libre (de arriba abajo y de izquierda a derecha) para una tarjeta sin posición
function Add-ZenDashFirstFit($Items, $It) {
    $ys = @((@(0) + @($Items.Values | ForEach-Object { $_.Y + $_.H })) | Sort-Object -Unique)
    foreach ($y in $ys) {
        for ($x = 0; $x -le $script:DashCols - $It.W; $x++) {
            $It.X = $x; $It.Y = $y; $hit = $false
            foreach ($o in $Items.Values) { if (Test-ZenDashHit $It $o) { $hit = $true; break } }
            if (-not $hit) { $Items[$It.Id] = $It; return }
        }
    }
}

function Set-ZenDashPos($El, [double]$L, [double]$T, [bool]$Anim) {
    foreach ($pair in @(([Windows.Controls.Canvas]::LeftProperty, $L), ([Windows.Controls.Canvas]::TopProperty, $T))) {
        $prop = $pair[0]; $to = [double]$pair[1]
        $cur = [double]$El.GetValue($prop)
        if ($Anim -and -not $script:NoAnim -and -not [double]::IsNaN($cur) -and [math]::Abs($cur - $to) -gt 0.5) {
            $a = New-Object Windows.Media.Animation.DoubleAnimation $to, ([Windows.Duration][TimeSpan]::FromMilliseconds(180))
            $ea = New-Object Windows.Media.Animation.CubicEase; $ea.EasingMode = 'EaseOut'; $a.EasingFunction = $ea
            $El.BeginAnimation($prop, $a)
        } else { $El.BeginAnimation($prop, $null); $El.SetValue($prop, $to) }
    }
}

function Update-ZenDashCanvas($Items, [string]$Skip = '', [bool]$Anim = $true, [double]$Extra = 0) {
    $cw = $script:DashColW; $max = 0
    foreach ($it in $Items.Values) {
        $max = [math]::Max($max, $it.Y + $it.H)
        if ($it.Id -eq $Skip) { continue }
        $r = $script:W[$it.Id]; if ($r) { Set-ZenDashPos $r.Root ($it.X * $cw) $it.Y $Anim }
    }
    $ui.DashHost.Height = [math]::Max($max, $Extra) + 4
}

function Save-ZenDashPos {
    $pos = @{}
    foreach ($it in $script:DashItems.Values) { $pos[$it.Id] = '{0},{1}' -f [int]$it.X, [int][math]::Round($it.Y) }
    $script:Layout.Pos = $pos
    # el orden sigue la posición (sirve para compartir la configuración y como respaldo)
    $vis = @($script:DashItems.Values | Sort-Object { $_.Y }, { $_.X } | ForEach-Object { $_.Id })
    $script:Layout.Order = @($vis) + @(@($script:Layout.Order) | Where-Object { $vis -notcontains $_ })
}

function Set-ZenDashSize([string]$Id, [int]$Span) {
    $Span = [math]::Max(1, [math]::Min($script:DashCols, $Span))
    $script:Layout.Sizes[$Id] = $Span
    if ($script:DashItems.Contains($Id)) {
        $items = Copy-ZenDashItems; $me = $items[$Id]
        $me.W = $Span; $me.X = [math]::Min($me.X, $script:DashCols - $Span); $me.H = Get-ZenDashSlotH $Id $Span
        Resolve-ZenDashLayout $items $Id
        $script:DashItems = $items; Save-ZenDashPos
    }
    Save-ZenLayout; Show-ZenDashboard
}

function Move-ZenDashDrag($S, $E) {
    $d = $script:Drag
    if ($E.LeftButton -ne 'Pressed') { $S.ReleaseMouseCapture(); return }
    $p = $E.GetPosition($ui.DashHost); $dx = $p.X - $d.Start.X; $dy = $p.Y - $d.Start.Y
    if (-not $d.Moved) {
        if ([math]::Abs($dx) -lt 5 -and [math]::Abs($dy) -lt 5) { return }
        $d.Moved = $true
        [Windows.Controls.Panel]::SetZIndex($S, 100); $S.Opacity = 0.92
    }
    $cw = $script:DashColW; $items = Copy-ZenDashItems; $me = $items[$d.Id]; $extra = 0
    if ($d.Resize) {
        $wPx = [math]::Max($cw, [math]::Min(($script:DashCols - $me.X) * $cw, $d.W * $cw + $dx))
        $S.Width = $wPx - 14
        $me.W = [int][math]::Max(1, [math]::Min($script:DashCols - $me.X, [math]::Round($wPx / $cw)))
        $me.H = Get-ZenDashSlotH $d.Id $me.W
        $key = "w$($me.W)"
    } else {
        $l = [math]::Max(-10, [math]::Min(($script:DashCols - $me.W) * $cw + 10, $d.L + $dx)); $t = [math]::Max(-10, $d.T + $dy)
        Set-ZenDashPos $S $l $t $false
        $me.X = [int][math]::Max(0, [math]::Min($script:DashCols - $me.W, [math]::Round($l / $cw)))
        $me.Y = [math]::Max(0, $t)
        $extra = $t + $me.H
        $key = "$($me.X),$([math]::Round($t / 12))"
        # desplazamiento automático cerca de los bordes
        $sv = $ui.PageDashboard; $vp = $E.GetPosition($sv)
        if ($vp.Y -gt $sv.ActualHeight - 50) { $sv.ScrollToVerticalOffset($sv.VerticalOffset + 14) }
        elseif ($vp.Y -lt 50) { $sv.ScrollToVerticalOffset($sv.VerticalOffset - 14) }
    }
    if ($key -eq $d.Key) { return }
    $d.Key = $key
    Resolve-ZenDashLayout $items $d.Id
    $d.Preview = $items
    Update-ZenDashCanvas $items $d.Id $true $extra
    $g = $script:DashGhost
    $g.Width = [math]::Max(40, $me.W * $cw - 14); $g.Height = [math]::Max(40, $me.H - 14)
    $g.BeginAnimation([Windows.Controls.Canvas]::LeftProperty, $null); $g.BeginAnimation([Windows.Controls.Canvas]::TopProperty, $null)
    [Windows.Controls.Canvas]::SetLeft($g, $me.X * $cw + 7); [Windows.Controls.Canvas]::SetTop($g, $me.Y + 7)
    $g.Visibility = 'Visible'
}

function Complete-ZenDashDrag($S) {
    $d = $script:Drag; $script:Drag = $null
    if ($script:DashGhost) { $script:DashGhost.Visibility = 'Collapsed' }
    $S.Opacity = 1; [Windows.Controls.Panel]::SetZIndex($S, 0)
    if (-not $d.Moved -or -not $d.Preview) { $S.Width = [math]::Max(120, $script:DashColW * $d.W - 14); Update-ZenDashCanvas $script:DashItems '' $true; return }
    $script:DashItems = $d.Preview
    Save-ZenDashPos
    if ($d.Resize) {
        $script:Layout.Sizes[$d.Id] = $d.Preview[$d.Id].W
        Save-ZenLayout
        [void]$window.Dispatcher.BeginInvoke([Action] { Show-ZenDashboard }, [Windows.Threading.DispatcherPriority]::Background)
        return
    }
    Update-ZenDashCanvas $script:DashItems '' $true
    Save-ZenLayout
}

# ----------------------------------------------------------------------------- montaje
function Show-ZenDashboard {
    $script:DashRebuild = $false
    $script:Drag = $null
    $host_ = $ui.DashHost
    $host_.Children.Clear()
    $script:W = @{}
    $parentW = $ui.DashHost.Parent.ActualWidth
    $script:DashParentW = $parentW
    $avail = $(if ($parentW -gt 300) { $parentW + 14 } else { $window.ActualWidth - 248 - 56 - 12 + 14 })
    $colW = [math]::Floor(($avail - 3) / $script:DashCols)
    $script:DashColW = $colW
    # posiciones: las guardadas se respetan; las nuevas o sin posición van al primer hueco libre
    if (-not ($script:Layout.Pos -is [hashtable])) { $script:Layout.Pos = @{} }
    $items = [ordered]@{}; $pending = @()
    foreach ($id in $script:Layout.Order) {
        if (@($script:Layout.Hidden) -contains $id) { continue }
        $span = [int]$script:Layout.Sizes[$id]; $span = [math]::Max(1, [math]::Min($script:DashCols, $span))
        $it = @{ Id = $id; X = 0; Y = 0; W = $span; H = (Get-ZenDashSlotH $id $span) }
        if ([string]$script:Layout.Pos[$id] -match '^(\d+),(\d+)$') { $it.X = [math]::Min([int]$Matches[1], $script:DashCols - $span); $it.Y = [int]$Matches[2]; $items[$id] = $it }
        else { $pending += $it }
    }
    Resolve-ZenDashLayout $items
    foreach ($it in $pending) { Add-ZenDashFirstFit $items $it }
    $script:DashItems = $items
    $before = ($script:Layout.Pos.Keys | Sort-Object | ForEach-Object { "$_=$($script:Layout.Pos[$_])" }) -join ';'
    Save-ZenDashPos
    $after = ($script:Layout.Pos.Keys | Sort-Object | ForEach-Object { "$_=$($script:Layout.Pos[$_])" }) -join ';'
    if ($before -ne $after) { Save-ZenLayout }
    # marcador de dónde caerá la tarjeta al soltarla
    $script:DashGhost = New-ZenUi '<Border CornerRadius="14" BorderThickness="1.5" BorderBrush="{DynamicResource Text2Brush}" Background="#16FFFFFF" Visibility="Collapsed" IsHitTestVisible="False"/>'
    [Windows.Controls.Panel]::SetZIndex($script:DashGhost, -1)
    [void]$host_.Children.Add($script:DashGhost)
    foreach ($it in @($items.Values | Sort-Object { $_.Y }, { $_.X })) {
        $el = New-ZenWidget $it.Id $colW
        [void]$host_.Children.Add($el)
        Set-ZenDashPos $el ($it.X * $colW) $it.Y $false
    }
    Update-ZenDashCanvas $items '' $false
    # módulos ocultos (modo edición)
    $ui.DashHidden.Children.Clear()
    foreach ($id in @($script:Layout.Hidden)) {
        $b = New-ZenUi "<Button Style=`"{DynamicResource BtnSecondary}`" Margin=`"0,0,6,6`" Padding=`"10,5`" Tag=`"$id`"><StackPanel Orientation=`"Horizontal`"><TextBlock Text=`"&#xE710;`" Style=`"{DynamicResource BtnIcon}`" FontSize=`"10`"/><TextBlock Text=`"$(X $script:WidgetDefs[$id].Title)`"/></StackPanel></Button>"
        Add-ZenClick $b { param($s) $id = [string]$s.Tag; $script:Layout.Hidden = @(@($script:Layout.Hidden) | Where-Object { $_ -ne $id }); [void]$script:Layout.Pos.Remove($id); Save-ZenLayout; Show-ZenDashboard }
        [void]$ui.DashHidden.Children.Add($b)
    }
    if (@($script:Layout.Hidden).Count -eq 0) { [void]$ui.DashHidden.Children.Add((New-ZenUi '<TextBlock Text="Todos los módulos están visibles." FontSize="11.5" Foreground="{DynamicResource Text3Brush}"/>')) }
    $script:DashWidth = $ui.PageDashboard.ActualWidth
    Invoke-ZenMonitorTick -NoSample
    Update-ZenScore
}

function Set-ZenDashEdit([bool]$On) {
    $script:DashEdit = $On
    $ui.DashEditBar.Visibility = $(if ($On) { 'Visible' } else { 'Collapsed' })
    foreach ($id in @($script:W.Keys)) { $e = $script:W[$id].Root.FindName('Edit'); if ($e) { $e.Visibility = $(if ($On) { 'Visible' } else { 'Collapsed' }) } }
}

# ----------------------------------------------------------------------------- actualización de valores
function Set-ZenStat([string]$Id, [string]$Value, [string]$Sub, [double]$Pct = -1, $Hist = $null, [double]$Max = 100) {
    $r = $script:W[$Id]
    if (-not $r) { return }
    switch ($r.Mode) {
        'gauge' { if ($r.RingText) { $r.RingText.Text = $Value }; if ($r.Main) { $r.Main.Text = $Sub }; Set-ZenRing $r.Ring 74 6 $(if ($Pct -ge 0) { $Pct } else { 0 }); if ($r.Sub) { $r.Sub.Text = '' } }
        'chart' { if ($r.Value) { $r.Value.Text = $Value }; if ($r.Sub) { $r.Sub.Text = $Sub }; if ($Hist) { Set-ZenSpark $r.Spark $Hist $Max $r.SparkArea } }
        default { if ($r.Value) { $r.Value.Text = $Value }; if ($r.Sub) { $r.Sub.Text = $Sub } }
    }
}

function Update-ZenIssuesWidget {
    $r = $script:W['issues']; if (-not $r) { return }
    $r.List.Children.Clear()
    $d = @($script:Diagnostics | Where-Object { $_.Severity -ne 'ok' } | Select-Object -First 4)
    $sev = @{ error = @('E783', 'ErrBrush'); warn = @('E7BA', 'WarnBrush'); info = @('E946', 'Text2Brush') }
    $i = 0
    foreach ($it in $d) {
        $s = $sev[$it.Severity]
        $el = New-ZenUi @"
<Button Style="{DynamicResource BtnGhost}" HorizontalContentAlignment="Stretch" Padding="0,7" Margin="0" Tag="$i">
  <Grid>
    <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
    <Border Width="30" Height="30" CornerRadius="8" Background="{DynamicResource ChipBrush}" BorderBrush="{DynamicResource LineBrush}" BorderThickness="1" VerticalAlignment="Top"><TextBlock Text="&#x$($s[0]);" Style="{DynamicResource Icon}" FontSize="12" Foreground="{DynamicResource $($s[1])}"/></Border>
    <StackPanel Grid.Column="1" Margin="10,0,0,0">
      <TextBlock Text="$(X $it.Title)" FontSize="12.5" Foreground="{DynamicResource TextBrush}" TextTrimming="CharacterEllipsis"/>
      <TextBlock Text="$(X $it.FixLabel)" FontSize="11" Foreground="{DynamicResource Text3Brush}" TextTrimming="CharacterEllipsis"/>
    </StackPanel>
  </Grid>
</Button>
"@
        Add-ZenClick $el { param($s) Show-ZenPage 'diag' }
        [void]$r.List.Children.Add($el)
        if ($i -lt $d.Count - 1) { [void]$r.List.Children.Add((New-ZenUi '<Border Height="1" Background="{DynamicResource LineBrush}" Margin="40,2,0,2"/>')) }
        $i++
    }
    $bad = @($script:Diagnostics | Where-Object { $_.Severity -in 'error', 'warn' }).Count
    if ($d.Count -eq 0) { [void]$r.List.Children.Add((New-ZenUi '<TextBlock Text="Todo en orden. No hay problemas detectados." FontSize="12" Foreground="{DynamicResource Text2Brush}" TextWrapping="Wrap"/>')) }
    $r.Foot.Text = $(if ($bad -eq 0) { 'Todo funcionando bien' } else { "$bad problema(s) por resolver" })
    Set-ZenRes $r.Dot ([Windows.Shapes.Shape]::FillProperty) $(if ($bad -eq 0) { 'OkBrush' } else { 'WarnBrush' })
    $r.Badge.Text = $(if ($bad -eq 0) { 'Óptimo' } else { 'Revisar' })
}

function Update-ZenGamesWidget {
    $r = $script:W['games']; if (-not $r) { return }
    $r.Cards.Children.Clear()
    $r.Count.Text = [string]@($script:Games).Count
    $span = [int]$r.Span
    $max = [math]::Max(1, [math]::Min(4, $span))
    $list = @($script:Games | Sort-Object { $(if ($_.Sessions -and @($_.Sessions).Count) { @($_.Sessions)[-1].Date } else { '0' }) } -Descending | Select-Object -First $max)
    $r.Cards.Columns = $max
    if ($list.Count -eq 0) {
        $b = New-ZenUi '<Button Style="{DynamicResource BtnCard}" Margin="6"><StackPanel HorizontalAlignment="Center" VerticalAlignment="Center"><TextBlock Text="&#xE721;" Style="{DynamicResource Icon}" FontSize="20"/><TextBlock Text="Detectar mis juegos" Margin="0,10,0,0" FontWeight="SemiBold" Foreground="{DynamicResource TextBrush}" HorizontalAlignment="Center"/><TextBlock Text="Steam, Epic, Riot, GOG, Ubisoft, EA, Xbox…" FontSize="11.5" Foreground="{DynamicResource Text3Brush}" HorizontalAlignment="Center"/></StackPanel></Button>'
        Add-ZenClick $b { Show-ZenPage 'games'; Start-ZenGameScan }
        [void]$r.Cards.Children.Add($b)
        return
    }
    foreach ($g in $list) { [void]$r.Cards.Children.Add((New-ZenGameCard $g -Compact)) }
}

function Update-ZenSummaryWidget {
    $r = $script:W['summary']; if (-not $r -or -not $script:Inventory) { return }
    $inv = $script:Inventory
    $r.List.Children.Clear()
    $prim = @($inv.Displays) | Select-Object -First 1
    $net = @($inv.Net | Where-Object { $_.Status -eq 'Up' }) | Select-Object -First 1
    foreach ($row in @(
            @('Windows', "$($inv.Os.Caption -replace 'Windows ', '') $($inv.Os.DisplayVersion)"),
            @('Placa base', "$($inv.Board.Manufacturer) $($inv.Board.Product)".Trim()),
            @('Plan de energía', $inv.Power.Name),
            @('Pantalla', $(if ($prim) { "$($prim.Width)×$($prim.Height) @ $($prim.Hz) Hz" } else { '—' })),
            @('Red', $(if ($net) { "$(if ($net.Wifi) { 'Wi-Fi' } else { 'Ethernet' }) · $($net.Speed)" } else { 'Sin conexión' })),
            @('Encendido', (Format-ZenDuration ([MancoLab.Native]::UptimeSeconds()))))) { [void]$r.List.Children.Add((New-ZenKv $row[0] $row[1])) }
}

function Update-ZenActivityWidget {
    $r = $script:W['activity']; if (-not $r) { return }
    $cv = $r.Chart
    $w = $cv.ActualWidth; $h = $cv.ActualHeight
    if ($w -le 10 -or $h -le 10) { return }
    if ($r.GridW -ne $w) {
        foreach ($l in @($r.GridLines)) { $cv.Children.Remove($l) }
        $r.GridLines = @()
        foreach ($f in 0.0, 0.25, 0.5, 0.75, 1.0) {
            $ln = New-Object Windows.Shapes.Line
            $ln.X1 = 0; $ln.X2 = $w; $ln.Y1 = [math]::Round(($h - 1) * $f) + 0.5; $ln.Y2 = $ln.Y1
            Set-ZenRes $ln ([Windows.Shapes.Shape]::StrokeProperty) 'LineBrush'
            $ln.StrokeThickness = 1
            $cv.Children.Insert(0, $ln)
            $r.GridLines += $ln
        }
        $r.GridW = $w
    }
    Set-ZenSpark $r.CpuLine $script:CpuHist 100 $r.CpuArea
    Set-ZenSpark $r.RamLine $script:RamHist 100
    if ($script:GpuHist.Count) { Set-ZenSpark $r.GpuLine $script:GpuHist 100 }
    if ($script:CpuHist.Count) { $r.Value.Text = '{0:N0} %' -f $(if ($script:HasChart) { [MancoLab.Chart]::Average($script:CpuHist.ToArray()) } else { ($script:CpuHist | Measure-Object -Average).Average }) }
}

# ----------------------------------------------------------------------------- monitor (cada segundo)
function Add-ZenHist($List, [double]$V) { $List.Add($V); while ($List.Count -gt 60) { $List.RemoveAt(0) } }

function Invoke-ZenMonitorTick([switch]$NoSample) {
    $script:Tick++
    if (-not $NoSample) {
        $script:LastCpu = [MancoLab.Native]::GetCpuUsage()
        $script:LastMem = [MancoLab.Native]::GetMemory()
        Add-ZenHist $script:CpuHist $script:LastCpu
        Add-ZenHist $script:RamHist $script:LastMem[2]
        $g = $ZenSync.Gpu
        if ($g -and $null -ne $g.Load) { Add-ZenHist $script:GpuHist ([double]$g.Load) }
        if ($g -and $null -ne $g.Temp) { Add-ZenHist $script:TempHist ([double]$g.Temp) }
        if (($script:Tick % 2) -eq 0) { Invoke-ZenGameWatcher }
        if ($script:Session) { Update-ZenSessionTick }
    }
    # ligereza: con la ventana minimizada no se redibuja nada y la GPU solo se consulta si hay partida
    $visible = ($window.IsVisible -and $window.WindowState -ne 'Minimized')
    $needGpu = ($script:Session -or ($visible -and ($script:CurrentPage -eq 'dashboard' -or $script:CurrentPage -eq 'live' -or $script:CurrentPage -eq 'hardware')))
    if (-not $NoSample -and $visible -and ($script:CurrentPage -eq 'live' -or $script:CurrentPage -eq 'hardware')) { Start-ZenTempPoll }
    # leer la gráfica lanza nvidia-smi (un programa aparte): en partida o «En vivo» cada 2 s; si no, cada 5 s; con la ventana en segundo plano, cada 10 s
    $gpuEvery = $(if ($script:Session -or $script:CurrentPage -eq 'live') { 2 } elseif (-not $window.IsActive) { 10 } else { 5 })
    if (-not $NoSample -and $needGpu -and -not $script:GpuJobRunning -and ([datetime]::Now - $script:LastGpuPoll).TotalSeconds -ge $gpuEvery) {
        $script:GpuJobRunning = $true
        $script:LastGpuPoll = [datetime]::Now
        Start-ZenJob -Quiet -Label 'GPU' -Work { Get-ZenGpuLoad } -OnDone { param($r) $script:GpuJobRunning = $false; if ($r) { $ZenSync.Gpu = $r } }
    }
    if (-not $visible) { return }
    # ventana detrás de otra (por ejemplo, el juego): se redibuja 1 de cada 3 segundos
    if (-not $window.IsActive -and -not $NoSample -and ($script:Tick % 3) -ne 0) { return }
    if ($script:DashRebuild) { Show-ZenDashboard; return }
    $cpu = [double]$script:LastCpu; $mem = $script:LastMem
    if (-not $mem) { return }
    if ($script:CurrentPage -eq 'dashboard') {
        $inv = $script:Inventory
        if ($NoSample -or ($script:Tick % 3) -eq 0) { try { Update-ZenPartsWidget } catch { } }
        Set-ZenStat 'cpu' ('{0:N0} %' -f $cpu) $(if ($inv) { "$($inv.Cpu.Short -replace '^(Intel|AMD)\s+', '') · $($inv.Cpu.Threads) hilos" } else { 'Procesador' }) $cpu $script:CpuHist
        $g = $ZenSync.Gpu
        $g0 = $(if ($inv) { @($inv.Gpus) | Select-Object -First 1 })
        $gName = $(if ($g0) { ($g0.Name -replace '\(R\)|\(TM\)', '' -replace '^(NVIDIA\s+GeForce|NVIDIA|AMD\s+Radeon|AMD|Intel)\s+', '').Trim() } else { 'GPU' })
        if ($g -and $null -ne $g.Load) {
            $sub = $gName; if ($null -ne $g.Temp) { $sub += (' · {0:N0} °C' -f $g.Temp) }
            Set-ZenStat 'gpu' ('{0:N0} %' -f $g.Load) $sub $g.Load $script:GpuHist
        } else { Set-ZenStat 'gpu' '—' $gName 0 }
        Set-ZenStat 'ram' ('{0:N0} %' -f $mem[2]) ('{0:N1} de {1:N0} GB en uso' -f (($mem[0] - $mem[1]) / 1GB), ($mem[0] / 1GB)) $mem[2] $script:RamHist
        if ($script:W['temp']) {
            if ($g -and $null -ne $g.Temp) { Set-ZenStat 'temp' ('{0:N0} °C' -f $g.Temp) $(if (@($g.Zones).Count) { "Zona térmica: $(@($g.Zones)[0].Temp) °C" } else { $gName }) ([math]::Min(100, $g.Temp)) $script:TempHist }
            else { Set-ZenStat 'temp' '—' 'Sensor no disponible' 0 }
        }
        if ($script:W['disk'] -and ($NoSample -or ($script:Tick % 10) -eq 1)) {
            try {
                $dv = New-Object IO.DriveInfo $env:SystemDrive
                $used = ($dv.TotalSize - $dv.AvailableFreeSpace) / $dv.TotalSize * 100
                Set-ZenStat 'disk' ('{0:N0} %' -f $used) "$(Format-ZenBytes $dv.AvailableFreeSpace 0) libres de $(Format-ZenBytes $dv.TotalSize 0)" $used
            } catch { }
        }
        if ($script:W['fps']) {
            $last = @($script:Games | ForEach-Object { foreach ($s in @($_.Sessions)) { @{ G = $_.Name; S = $s } } } | Sort-Object { $_.S.Date } | Select-Object -Last 1)
            if ($last) { Set-ZenStat 'fps' ([string][int]$last[0].S.Avg) "$($last[0].G) · 1 % bajos $([int]$last[0].S.Low1)" } else { Set-ZenStat 'fps' '—' 'Juega una partida para medir' }
        }
        if ($script:W['ping']) {
            if ($script:PingHist.Count) { Set-ZenStat 'ping' ('{0:N0} ms' -f $script:PingHist[$script:PingHist.Count - 1]) 'Cloudflare · cada 10 s' -1 $script:PingHist 150 }
            if (($script:Tick % 10) -eq 0 -or $NoSample) { Start-ZenJob -Quiet -Label 'ping' -Work { $p = New-Object Net.NetworkInformation.Ping; try { $r = $p.Send('1.1.1.1', 1000); if ($r.Status -eq 'Success') { [double]$r.RoundtripTime } else { -1 } } catch { -1 } } -OnDone { param($r) if ($null -ne $r -and $r -ge 0) { Add-ZenHist $script:PingHist ([double]$r) } } }
        }
        Update-ZenActivityWidget
    } elseif ($script:CurrentPage -eq 'cleaner') { Update-ZenRamCard }
    elseif ($script:CurrentPage -eq 'tools') { Update-ZenTimerText }
    elseif ($script:CurrentPage -eq 'live') { Update-ZenLivePage }
    elseif ($script:CurrentPage -eq 'hardware' -and ($script:Tick % 2) -eq 0) { Update-ZenHwTemps }
    elseif ($script:CurrentPage -eq 'processes' -and ($script:Tick % 3) -eq 0) { Update-ZenProcessList }   # cada 3 s (leer todos los procesos es lo que más gastaba)
}
$script:LastGpuPoll = [datetime]::MinValue

# ----------------------------------------------------------------------------- puntuación
function Update-ZenScore {
    if ($script:TweakStates.Count -eq 0) { return }
    # 2.7: el estado del PC sale SOLO de los problemas detectados (diagnóstico), no de cuántos ajustes
    # se aplicaron. Un PC con los valores de Windows y sin problemas puntúa 100. No mide FPS.
    $score = $null; $grade = 'Analizando…'
    # 2.10.1: con CERO problemas la lista está vacía y @() cuenta como falso → quedaba en «—» (pasaba en PCs sin avisos)
    if ($script:DiagReady) {
        $err =@($script:Diagnostics | Where-Object { $_.Severity -eq 'error' }).Count
        $warn = @($script:Diagnostics | Where-Object { $_.Severity -eq 'warn' }).Count
        $score = [int][math]::Max(0, 100 - 15 * $err - 6 * $warn)
        $grade = $(if ($err + $warn -eq 0) { 'Sin problemas relevantes' } elseif ($err -eq 0) { "$warn aviso(s) a revisar" } else { "$err problema(s) importante(s)" })
    }
    $script:ScoreValue = $score
    if ($null -ne $score) {
        Set-ZenStat 'score' "$score" $grade $score
        $r = $script:W['score']
        if ($r -and $r.Mode -eq 'number' -and $r.Value) { $r.Value.Text = "$score"; $r.Sub.Text = "salud · $grade" }
    }
    # pendientes = solo los que tienen evidencia y le convienen a este equipo (no los 47)
    $pending = @($script:ZenTweaks | Where-Object { $script:TweakStates[$_.Id] -eq 'off' -and (Get-ZenEvidence $_.Id).Auto }).Count
    $ui.NavOptCount.Text = [string]$pending
    $bad = @($script:Diagnostics | Where-Object { $_.Severity -in 'error', 'warn' }).Count
    $ui.NavDiagCount.Text = [string]$bad
    $ui.NavDiagBadge.Visibility = $(if ($bad -gt 0) { 'Visible' } else { 'Collapsed' })
    Update-ZenIssuesWidget
    # 2.10: cada tarjeta en su propio paso para no congelar la ventana
    Invoke-ZenLater { try { Update-ZenRecsWidget } catch { } }
    Invoke-ZenLater { try { Update-ZenLastGameWidget; Update-ZenPartsWidget } catch { } }
    Invoke-ZenLater { try { Update-ZenRecentWidget } catch { } }
    Update-ZenBusy
}
