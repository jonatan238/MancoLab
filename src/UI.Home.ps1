# =============================================================================
#  MancoLab - Inicio (Etapa 4): estado de cada componente y actividad reciente
#  Cada dato dice de dónde sale: «ahora» (medición actual), una fecha (medición anterior)
#  o «no disponible». Nunca se rellena con datos inventados.
# =============================================================================

# Fila de componente: nombre · valor · estado (icono + texto) · origen del dato
function New-ZenPartRow([string]$Name, [string]$Value, [string]$State, [string]$Note, [string]$Source, [string]$Explain = '') {
    $s = $script:ZenStates[$State]; if (-not $s) { $s = $script:ZenStates.nodata }
    $row = New-ZenUi @"
<Grid Margin="0,0,0,9">
  <Grid.ColumnDefinitions><ColumnDefinition Width="22"/><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
  <TextBlock Text="&#x$($s.Icon);" FontFamily="{DynamicResource IconFont}" FontSize="12" Foreground="{DynamicResource $($s.Brush)}" VerticalAlignment="Top" Margin="0,2,0,0" ToolTip="$(X $s.Label)"/>
  <StackPanel Grid.Column="1">
    <StackPanel Orientation="Horizontal"><TextBlock Text="$(X $Name)" FontSize="12.5" FontWeight="SemiBold"/><TextBlock Text="$(X $Value)" FontSize="12.5" Foreground="{DynamicResource TextBrush}" Margin="8,0,0,0"/></StackPanel>
    <TextBlock Text="$(X $Note)" FontSize="11" Foreground="{DynamicResource Text2Brush}" TextWrapping="Wrap"/>
  </StackPanel>
  <TextBlock Grid.Column="2" Text="$(X $Source)" FontSize="10.5" Foreground="{DynamicResource Text3Brush}" VerticalAlignment="Top" Margin="8,2,0,0"/>
</Grid>
"@
    return $row
}

# Estado de cada componente con criterios explícitos (los mismos que usa el diagnóstico)
function Get-ZenPartsState {
    $out = @()
    $inv = $script:Inventory; $g = $ZenSync.Gpu; $t = $script:Temps; $mem = $script:LastMem
    # CPU
    $cpu = [double]$script:LastCpu
    $ct = $(if ($t -and $null -ne $t.CpuTemp) { [double]$t.CpuTemp } else { $null })
    $st = $(if ($null -ne $ct -and $ct -ge 90) { 'problem' } elseif ($null -ne $ct -and $ct -ge 80) { 'warn' } else { 'ok' })
    $out += @{ Name = 'Procesador'; Value = ('{0:N0} %' -f $cpu); State = $st; Source = 'ahora'; Explain = 'cpu'
        Note = $(if ($null -ne $ct) { "Temperatura $([int]$ct) °C$(if ($ct -ge 90) { ': demasiado caliente, puede bajar su velocidad' } elseif ($ct -ge 80) { ': algo alta' })." } else { 'Temperatura no disponible (Windows no la entrega sin LibreHardwareMonitor).' }) }
    # GPU
    if ($g -and $null -ne $g.Load) {
        $gt = $(if ($null -ne $g.Temp) { [double]$g.Temp } else { $null })
        $st = $(if ($null -ne $gt -and $gt -ge 87) { 'problem' } elseif ($null -ne $gt -and $gt -ge 80) { 'warn' } else { 'ok' })
        $out += @{ Name = 'Tarjeta gráfica'; Value = ('{0:N0} %' -f $g.Load); State = $st; Source = 'ahora'; Explain = 'gpu'
            Note = $(if ($null -ne $gt) { "Temperatura $([int]$gt) °C$(if ($gt -ge 87) { ': puede bajar su velocidad' } elseif ($gt -ge 80) { ': algo alta' })." } else { 'Temperatura no disponible para esta marca sin su software.' }) }
        if ($g.MemUsed -and $g.MemTotal) {
            $vp = $g.MemUsed / $g.MemTotal * 100
            $out += @{ Name = 'Memoria de la gráfica'; Value = ('{0:N1} de {1:N0} GB' -f ($g.MemUsed / 1GB), ($g.MemTotal / 1GB)); State = $(if ($vp -ge 95) { 'warn' } else { 'ok' }); Source = 'ahora'; Explain = 'vram'
                Note = $(if ($vp -ge 95) { 'Casi llena: si ves tirones en partida, baja la calidad de texturas.' } else { 'Hay sitio de sobra ahora mismo.' }) }
        }
    } else { $out += @{ Name = 'Tarjeta gráfica'; Value = '—'; State = 'nodata'; Source = 'no disponible'; Explain = 'gpu'; Note = 'Aún no hay lectura de la gráfica.' } }
    # RAM
    if ($mem) {
        $used = ($mem[0] - $mem[1]); $pct = [double]$mem[2]
        $out += @{ Name = 'Memoria RAM'; Value = ('{0:N1} de {1:N0} GB' -f ($used / 1GB), ($mem[0] / 1GB)); State = $(if ($pct -ge 92) { 'warn' } else { 'ok' }); Source = 'ahora'; Explain = 'ram'
            Note = $(if ($pct -ge 92) { 'Casi llena: cierra programas que no uses antes de jugar.' } else { 'Memoria disponible suficiente.' }) }
    }
    # disco del sistema
    try {
        $dv = New-Object IO.DriveInfo $env:SystemDrive; $free = $dv.AvailableFreeSpace / $dv.TotalSize * 100
        $media = $(if ($inv) { (@($inv.Disks) | Where-Object { $_.IsSystem } | Select-Object -First 1).Media })
        $out += @{ Name = "Disco $($env:SystemDrive)"; Value = "$(Format-ZenBytes $dv.AvailableFreeSpace 0) libres"; State = $(if ($free -lt 10) { 'warn' } else { 'ok' }); Source = 'ahora'; Explain = 'disk'
            Note = "$(if ($media) { "$media · " })$([int]$free) % libre$(if ($free -lt 10) { ': libera espacio con Limpieza' })." }
    } catch { }
    # red: solo el último diagnóstico (no se mide sola en segundo plano)
    $n = $script:Settings.NetLast
    if ($n -and $n.Internet) {
        $bad = @($n.Findings | Where-Object { $_.Sev -in 'warn', 'error' }).Count
        $out += @{ Name = 'Conexión'; Value = "$([math]::Round([double]$n.Internet.Avg)) ms$(if ($n.BloatValid) { " · bufferbloat $($n.Bloat)" })"; State = $(if ($bad) { 'warn' } else { 'ok' }); Source = ([datetime]$n.Date).ToString('dd/MM'); Explain = 'ping'
            Note = $(if ($bad) { (@($n.Findings | Where-Object { $_.Sev -in 'warn', 'error' })[0]).Title } else { 'Sin problemas en la última prueba.' }) }
    } else { $out += @{ Name = 'Conexión'; Value = '—'; State = 'nodata'; Source = 'sin medir'; Explain = 'ping'; Note = 'Analízala en Red para saber si está bien para jugar.' } }
    return $out
}

function Update-ZenPartsWidget {
    $r = $script:W['parts']; if (-not $r) { return }
    $parts = @(Get-ZenPartsState)
    # 2.10: solo se redibuja si algo cambió (antes se rehacía entera cada 3 s)
    $sig = ($parts | ForEach-Object { "$($_.Name)|$($_.Value)|$($_.State)|$($_.Note)|$($_.Source)" }) -join '¦'
    if ($r.Sig -eq $sig -and $r.List.Children.Count) { return }
    $r.Sig = $sig
    $r.List.Children.Clear()
    foreach ($p in $parts) { [void]$r.List.Children.Add((New-ZenPartRow $p.Name $p.Value $p.State $p.Note $p.Source $p.Explain)) }
    $bad = @($parts | Where-Object { $_.State -in 'warn', 'problem' }).Count
    $r.Foot.Text = $(if ($bad) { "$bad componente(s) para revisar" } else { 'Todo en orden' })
    Set-ZenRes $r.Dot ([Windows.Shapes.Shape]::FillProperty) $(if ($bad) { 'WarnBrush' } else { 'OkBrush' })
}

# Actividad reciente: cambios, partidas, pruebas del Laboratorio y análisis de red, lo más nuevo primero
function Get-ZenRecentActivity {
    $items = @()
    foreach ($c in @(Get-ZenChanges | Sort-Object { $_.Date } -Descending | Select-Object -First 6)) { $items += @{ Date = [datetime]$c.Date; Icon = 'E70F'; Text = $c.Text } }
    foreach ($g in @($script:Games)) { foreach ($s in @($g.Sessions | Select-Object -Last 2)) { if ($s -and $s.Date) { $items += @{ Date = [datetime]$s.Date; Icon = 'E7FC'; Text = "Partida de $($g.Name): $([int]$s.Avg) FPS de media, $([int]$s.Minutes) min" } } } }
    foreach ($l in @(Get-ZenLabResults | Sort-Object { $_.Date } -Descending | Select-Object -First 2)) { $ad = Get-ZenLabAdvice $l; $items += @{ Date = [datetime]$l.Date; Icon = 'E9F9'; Text = "Laboratorio · $($l.TweakName): $($ad.Label)" } }
    $n = $script:Settings.NetLast; if ($n -and $n.Date) { $items += @{ Date = [datetime]$n.Date; Icon = 'E704'; Text = "Análisis de red$(if ($n.BloatValid) { ": bufferbloat $($n.Bloat)" })" } }
    return @($items | Sort-Object { $_.Date } -Descending | Select-Object -First 7)
}

function Update-ZenRecentWidget {
    $r = $script:W['recent']; if (-not $r) { return }
    $items = @(Get-ZenRecentActivity)
    $sig = ($items | ForEach-Object { "$($_.Date.Ticks)|$($_.Text)" }) -join '¦'
    if ($r.Sig -eq $sig -and $r.List.Children.Count) { return }
    $r.Sig = $sig
    $r.List.Children.Clear()
    if (-not $items.Count) { [void]$r.List.Children.Add((New-ZenUi '<TextBlock Text="Todavía no hay actividad: aquí aparecerán tus cambios, partidas y pruebas." FontSize="12" Foreground="{DynamicResource Text2Brush}" TextWrapping="Wrap"/>')); $r.Foot.Text = ''; return }
    foreach ($it in $items) {
        [void]$r.List.Children.Add((New-ZenUi @"
<Grid Margin="0,0,0,8">
  <Grid.ColumnDefinitions><ColumnDefinition Width="22"/><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
  <TextBlock Text="&#x$($it.Icon);" FontFamily="{DynamicResource IconFont}" FontSize="12" Foreground="{DynamicResource Text2Brush}" Margin="0,2,0,0"/>
  <TextBlock Grid.Column="1" Text="$(X $it.Text)" FontSize="12" TextTrimming="CharacterEllipsis" ToolTip="$(X $it.Text)"/>
  <TextBlock Grid.Column="2" Text="$(X $it.Date.ToString('dd/MM HH:mm'))" FontSize="10.5" Foreground="{DynamicResource Text3Brush}" Margin="8,1,0,0"/>
</Grid>
"@))
    }
    $r.Foot.Text = "Últimos $($items.Count) movimientos"
}
