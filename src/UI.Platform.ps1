# =============================================================================
#  MancoLab 2.7 - Interfaz de la plataforma: Red · Laboratorio · Línea de tiempo ·
#  Diagnóstico de partida · Inicio (recomendaciones y última partida) · Drivers ·
#  Estado de Windows · Informe
# =============================================================================

$script:SevIcon = @{ error = @('E783', 'ErrBrush'); warn = @('E7BA', 'WarnBrush'); info = @('E946', 'Text2Brush'); ok = @('E73E', 'OkBrush') }

function New-ZenFindingRow([string]$Sev, [string]$Title, [string]$Text, [string]$Meta = '') {
    $s = $script:SevIcon[$Sev]; if (-not $s) { $s = $script:SevIcon.info }
    New-ZenUi @"
<Border BorderBrush="{DynamicResource LineBrush}" BorderThickness="0,0,0,1" Padding="0,9">
  <Grid>
    <Grid.ColumnDefinitions><ColumnDefinition Width="26"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
    <TextBlock Text="&#x$($s[0]);" FontFamily="{DynamicResource IconFont}" FontSize="13" Foreground="{DynamicResource $($s[1])}" Margin="0,2,0,0"/>
    <StackPanel Grid.Column="1">
      <TextBlock Text="$(X $Title)" FontSize="13" FontWeight="SemiBold" TextWrapping="Wrap"/>
      <TextBlock Text="$(X $Text)" Style="{DynamicResource Body}" FontSize="12" TextWrapping="Wrap" Margin="0,2,0,0"/>
      <TextBlock Text="$(X $Meta)" FontSize="11" Foreground="{DynamicResource Text3Brush}" TextWrapping="Wrap" Margin="0,3,0,0" Visibility="$(if ($Meta) { 'Visible' } else { 'Collapsed' })"/>
    </StackPanel>
  </Grid>
</Border>
"@
}

# ============================================================================= Red
function Initialize-ZenNetCard {
    $card = New-ZenUi @"
<Border Style="{DynamicResource Hero}" Margin="0,0,0,14">
  <StackPanel>
    <Grid>
      <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
      $(New-ZenCardHeader 'E968' 'Diagnóstico de conexión para juegos' 'Mide tu red local, internet y el bufferbloat (cuánto sube el ping con la línea ocupada) y te dice dónde está el problema: tu PC, el Wi-Fi o el router, o tu proveedor. No cambia nada.')
      <Button x:Name="BtnNetDiag" Grid.Column="1" Style="{DynamicResource BtnPrimary}" Margin="16,0,0,0" VerticalAlignment="Top" Content="Analizar conexión"/>
    </Grid>
    <TextBlock x:Name="NetDiagState" Text="Tarda unos 25 segundos y usa la conexión a fondo durante unos 10 (no lo hagas en mitad de una partida online)." Style="{DynamicResource Body}" FontSize="11.5" TextWrapping="Wrap"/>
    <UniformGrid x:Name="NetTiles" Columns="3" Margin="-6,10,-6,0" Visibility="Collapsed"/>
    <TextBlock x:Name="NetMeta" Text="" FontSize="11.5" Foreground="{DynamicResource Text2Brush}" TextWrapping="Wrap" Margin="0,10,0,0"/>
    <StackPanel x:Name="NetFindings" Margin="0,6,0,0"/>
  </StackPanel>
</Border>
"@
    $host_ = $ui.PageNetwork.Content
    $host_.Children.Insert(1, $card)
    foreach ($n in 'BtnNetDiag', 'NetDiagState', 'NetTiles', 'NetMeta', 'NetFindings') { $ui[$n] = $card.FindName($n) }
    Add-ZenClick $ui.BtnNetDiag { Start-ZenNetDiagnosis }
    if ($script:Settings.NetLast) { Show-ZenNetResult $script:Settings.NetLast }
}

function Start-ZenNetDiagnosis {
    if ($script:NetRunning) { return }
    $script:NetRunning = $true; $ui.BtnNetDiag.IsEnabled = $false
    $script:NetTimer = New-Object Windows.Threading.DispatcherTimer
    $script:NetTimer.Interval = [TimeSpan]::FromMilliseconds(400)
    $script:NetTimer.Add_Tick({ if ($ZenSync.NetStep) { $ui.NetDiagState.Text = [string]$ZenSync.NetStep } })
    $script:NetTimer.Start()
    Start-ZenJob -Label 'Analizando la conexión' -Work { Invoke-ZenNetDiagnosis } -OnDone {
        param($r, $err)
        $script:NetRunning = $false; $ui.BtnNetDiag.IsEnabled = $true; $script:NetTimer.Stop()
        if (-not $r) { $ui.NetDiagState.Text = "No se pudo completar: $err"; return }
        $script:Settings.NetLast = $r; Save-ZenJson 'settings.json' $script:Settings
        Show-ZenNetResult $r
        Update-ZenDiagnostics
    }
}

function New-ZenNetTile([string]$Label, [string]$Value, [string]$Sub, [string]$Brush = 'TextBrush') {
    New-ZenUi @"
<Border Style="{DynamicResource Inset}" Margin="6" Padding="14,12">
  <StackPanel>
    <TextBlock Text="$(X $Label)" Style="{DynamicResource Label}"/>
    <TextBlock Text="$(X $Value)" FontSize="24" Foreground="{DynamicResource $Brush}" Margin="0,4,0,2"/>
    <TextBlock Text="$(X $Sub)" FontSize="11" Foreground="{DynamicResource Text3Brush}" TextWrapping="Wrap"/>
  </StackPanel>
</Border>
"@
}

function Show-ZenNetResult($R) {
    $ui.NetTiles.Children.Clear(); $ui.NetFindings.Children.Clear()
    $ui.NetTiles.Visibility = 'Visible'
    $ms = { param($p) if ($p -and $null -ne $p.Avg) { "$($p.Avg) ms" } else { '—' } }
    $sub = { param($p) if ($p -and $null -ne $p.Avg) { "variación $($p.Jitter) ms · pérdida $($p.Loss) %" } else { 'no responde' } }
    [void]$ui.NetTiles.Children.Add((New-ZenNetTile 'Hasta el router' (& $ms $R.Router) (& $sub $R.Router)))
    [void]$ui.NetTiles.Children.Add((New-ZenNetTile 'Hasta internet' (& $ms $R.Internet) (& $sub $R.Internet)))
    $bb = $(if ($R.BloatValid) { $R.Bloat } else { '—' })
    $bbBrush = $(if (-not $R.BloatValid) { 'Text2Brush' } elseif ($R.Bloat -in 'A+', 'A') { 'OkBrush' } elseif ($R.Bloat -eq 'B') { 'TextBrush' } elseif ($R.Bloat -eq 'C') { 'WarnBrush' } else { 'ErrBrush' })
    $bbSub = $(if ($R.BloatValid) { "+$($R.BloatMs) ms con la línea ocupada (medido con ↓ $($R.LoadedDown.Mbps) / ↑ $($R.LoadedUp.Mbps) Mbps)" } else { 'no se pudo cargar la línea' })
    [void]$ui.NetTiles.Children.Add((New-ZenNetTile 'Bufferbloat' $bb $bbSub $bbBrush))
    $meta = @()
    if ($R.Adapter) { $meta += "Adaptador: $($R.Adapter.Desc) · enlace $($R.Adapter.Speed)$(if ($R.Adapter.DriverDate) { " · driver del $($R.Adapter.DriverDate)" })" }
    if ($R.Wifi) { $meta += "Wi-Fi «$($R.Wifi.Ssid)»: señal $($R.Wifi.Signal) % · $($R.Wifi.Band) · canal $($R.Wifi.Channel) · $($R.Wifi.Phy) · $($R.Wifi.RxMbps) Mbps" }
    $ui.NetMeta.Text = ($meta -join "`n")
    foreach ($f in @($R.Findings)) { [void]$ui.NetFindings.Children.Add((New-ZenFindingRow $f.Sev $f.Title $f.Text "Dónde: $($f.Where) · confianza $($f.Conf)")) }
    $ui.NetDiagState.Text = "Último análisis: $(([datetime]$R.Date).ToString('dd/MM HH:mm')). La latencia hasta el servidor de cada juego depende de la ruta hasta él y no se puede medir desde aquí."
}

# ============================================================================= Laboratorio (A-B-A-B)
$script:LabSegLen = 90
$script:LabWarm = 15
$script:LabFirstWarm = 30   # antes del primer tramo: tiempo para volver al juego y que se asiente
$script:LabSettle = 240     # el primer tramo no empieza hasta que el juego lleva ~4 min abierto (carga de sombreadores)

# 2.10: lab.json guarda las muestras de cada prueba y leerlo tarda ~170 ms. Se lee una vez y se reutiliza
# mientras el archivo no cambie (misma carpeta, fecha y tamaño); al guardar una prueba nueva se vuelve a leer.
function Get-ZenLabResults {
    $f = Join-Path (Get-ZenDataDir) 'lab.json'
    $fi = New-Object IO.FileInfo $f
    $sig = $(if ($fi.Exists) { "$f|$($fi.LastWriteTimeUtc.Ticks)|$($fi.Length)" } else { "$f|-" })
    if ($script:LabCacheSig -ne $sig) {
        $script:LabCache = @(@(Read-ZenJson 'lab.json' @()) | Where-Object { $_ -and $_.Date })
        $script:LabCacheSig = $sig
    }
    return @($script:LabCache)
}
function Get-ZenLabFor([string]$Id) { @(Get-ZenLabResults | Where-Object { $_.TweakId -eq $Id } | Sort-Object { $_.Date } -Descending) | Select-Object -First 1 }

function Get-ZenLabTweaks {
    # sin reinicio, que se puedan aplicar y revertir en caliente; fuera los que cortan la red
    @($script:ZenTweaks | Where-Object { -not $_.Reboot -and $script:TweakStates[$_.Id] -in 'on', 'off' -and $_.Id -notin 'InterruptModeration', 'NicPowerSaving', 'Hibernation', 'DefenderGames' -and (Get-ZenEvidence $_.Id).Level -ne 'nonperf' })
}

function Show-ZenLabPage {
    if (-not $script:LabBuilt) {
        $script:LabBuilt = $true
        $page = New-ZenUi @"
<StackPanel>
  <StackPanel Margin="0,0,0,20">
    <TextBlock Text="Laboratorio" Style="{DynamicResource H1}"/>
    <TextBlock Text="Comprueba si un cambio mejora TU PC en TU juego, midiendo varias veces en lugar de fiarte de una guía." Style="{DynamicResource Sub}" TextWrapping="Wrap"/>
  </StackPanel>
  <Border Style="{DynamicResource Hero}" Margin="0,0,0,14">
    <StackPanel>
      $(New-ZenCardHeader 'E9F9' 'Nueva prueba A-B-A-B' 'Te quedas en el mismo sitio del juego mirando siempre el mismo punto (por ejemplo, en el campo de tiro), moviéndote solo un poco y siempre igual. MancoLab mide 4 tramos alternando la configuración original (A) y la modificada (B), descarta los primeros segundos tras cada cambio y al final lo deja todo como estaba.')
      <TextBlock Text="1 · Juego (ábrelo antes de empezar)" Style="{DynamicResource Label}" Margin="0,4,0,6"/>
      <WrapPanel x:Name="LabGames"/>
      <Grid Margin="0,10,0,6">
        <TextBlock Text="2 · Qué quieres probar" Style="{DynamicResource Label}"/>
        <TextBlock x:Name="LabProgress" HorizontalAlignment="Right" FontSize="11.5" Foreground="{DynamicResource Text2Brush}"/>
      </Grid>
      <WrapPanel x:Name="LabTweaks"/>
      <StackPanel x:Name="LabDoneBox" Visibility="Collapsed">
        <TextBlock Text="Ya probados (puedes repetirlos si quieres)" Style="{DynamicResource Label}" Margin="0,8,0,6"/>
        <WrapPanel x:Name="LabDone"/>
      </StackPanel>
      <Button x:Name="BtnLabMore" Style="{DynamicResource BtnGhost}" Content="Ver todos los ajustes" HorizontalAlignment="Left" Margin="0,4,0,0"/>
      <StackPanel x:Name="LabMoreBox" Visibility="Collapsed">
        <TextBlock Text="Estos ajustes no cambian los FPS (sirven para otras cosas, como la latencia o las tareas de fondo), así que el Laboratorio no puede medir si te sirven." Style="{DynamicResource Body}" FontSize="11.5" TextWrapping="Wrap" Margin="0,4,0,8"/>
        <WrapPanel x:Name="LabOthers"/>
      </StackPanel>
      <TextBlock Text="3 · Duración de cada tramo" Style="{DynamicResource Label}" Margin="0,10,0,6"/>
      <WrapPanel x:Name="LabLen">
        <RadioButton GroupName="LabLen" Style="{DynamicResource Chip}" Content="60 s (recomendado)" Tag="60" IsChecked="True" Margin="0,0,6,6"/>
        <RadioButton GroupName="LabLen" Style="{DynamicResource Chip}" Content="90 s" Tag="90" Margin="0,0,6,6"/>
        <RadioButton GroupName="LabLen" Style="{DynamicResource Chip}" Content="120 s" Tag="120" Margin="0,0,6,6"/>
      </WrapPanel>
      <Grid Margin="0,12,0,0">
        <TextBlock x:Name="LabState" Text="" Style="{DynamicResource Body}" TextWrapping="Wrap" Margin="0,0,380,0" VerticalAlignment="Center"/>
        <StackPanel Orientation="Horizontal" HorizontalAlignment="Right">
          <Button x:Name="BtnLabHelp" Style="{DynamicResource BtnSecondary}" Content="¿Cómo hago la prueba?" Margin="0,0,8,0"/>
          <Button x:Name="BtnLabCancel" Style="{DynamicResource BtnDanger}" Content="Cancelar prueba" Margin="0,0,8,0" Visibility="Collapsed"/>
          <Button x:Name="BtnLabStart" Style="{DynamicResource BtnPrimary}" Content="Empezar prueba"/>
        </StackPanel>
      </Grid>
      <ProgressBar x:Name="LabBar" Style="{DynamicResource Bar}" Maximum="100" Value="0" Margin="0,10,0,0" Visibility="Collapsed"/>
    </StackPanel>
  </Border>
  <Border Style="{DynamicResource Card}">
    <StackPanel>
      <TextBlock Text="Resultados" Style="{DynamicResource H3}" Margin="0,0,0,4"/>
      <TextBlock Text="La última prueba de cada ajuste. «No cambia nada» es lo más habitual y también sirve: es un cambio menos en tu Windows." Style="{DynamicResource Body}" FontSize="11.5" TextWrapping="Wrap" Margin="0,0,0,8"/>
      <StackPanel x:Name="LabResults"/>
    </StackPanel>
  </Border>
</StackPanel>
"@
        [void]$ui.LabHost.Children.Add($page)
        foreach ($n in 'LabGames', 'LabTweaks', 'LabState', 'BtnLabCancel', 'BtnLabStart', 'LabBar', 'LabResults', 'LabProgress', 'LabDone', 'LabDoneBox', 'LabOthers') { $ui[$n] = $page.FindName($n) }
        $more = $page.FindName('BtnLabMore'); $more.Tag = $page.FindName('LabMoreBox')
        Add-ZenClick $more { param($s) $open = ($s.Tag.Visibility -ne 'Visible'); $s.Tag.Visibility = $(if ($open) { 'Visible' } else { 'Collapsed' }); $s.Content = $(if ($open) { 'Ocultar los demás ajustes' } else { 'Ver todos los ajustes' }) }
        $script:LabLenPanel = $page.FindName('LabLen')
        Add-ZenClick $ui.BtnLabStart { Start-ZenLab }
        Add-ZenClick $page.FindName('BtnLabHelp') { Show-ZenLabGuide }
        Add-ZenClick $ui.BtnLabCancel { Stop-ZenLab -Reason 'Cancelada por ti' }
    }
    $ui.LabGames.Children.Clear()
    $games = @($script:Games | Where-Object { $_.Process })
    if ($games.Count -eq 0) { [void]$ui.LabGames.Children.Add((New-ZenUi '<TextBlock Text="Añade tus juegos en «Juegos» para poder probarlos aquí." Style="{DynamicResource Body}"/>')) }
    $first = $true
    foreach ($g in $games) { $rb = New-ZenUi "<RadioButton GroupName=`"LabGame`" Style=`"{DynamicResource Chip}`" Margin=`"0,0,6,6`" Content=`"$(X $g.Name)`"/>"; $rb.Tag = $g.Name; $rb.Add_Checked({ Update-ZenLabTweakList }); if ($script:Session -and $script:Session.Game -and $script:Session.Game.Name -eq $g.Name) { $rb.IsChecked = $true; $first = $false }; [void]$ui.LabGames.Children.Add($rb) }
    if ($first) {
        # sin juego abierto: el de la última prueba; si no hay pruebas, el primero
        $lastGame = @(Get-ZenLabResults | Sort-Object { $_.Date } -Descending | ForEach-Object { $_.Game }) | Select-Object -First 1
        $pick = @($ui.LabGames.Children | Where-Object { $_ -is [Windows.Controls.RadioButton] -and [string]$_.Tag -eq $lastGame }) | Select-Object -First 1
        if (-not $pick) { $pick = @($ui.LabGames.Children | Where-Object { $_ -is [Windows.Controls.RadioButton] }) | Select-Object -First 1 }
        if ($pick) { $pick.IsChecked = $true }
    }
    if (-not $script:Lab) { $ui.LabState.Text = $(if (-not $script:IsAdmin) { 'Necesita abrir MancoLab como administrador (para medir FPS y cambiar el ajuste).' } else { 'Abre el juego, entra al campo de tiro, quédate mirando un punto fijo y pulsa «Empezar prueba». Si es tu primera vez, mira «¿Cómo hago la prueba?».' }) }
    Show-ZenLabResults
}

# Ajustes que el Laboratorio puede medir (cambian los FPS), en orden de probabilidad de notarse cuando el procesador es el límite
$script:ZenLabTestable = [ordered]@{
    Win32Priority        = 'Le da más tiempo de procesador al juego que a lo que corre de fondo.'
    GamesPriority        = 'Windows da prioridad a los juegos al repartir el procesador.'
    SystemResponsiveness = 'Windows reserva menos procesador para tareas de fondo.'
    GameMode             = 'El modo juego de Windows aparta tareas de fondo mientras juegas.'
    UltimatePower        = 'El procesador no baja la velocidad para ahorrar energía.'
    CoreParking          = 'Todos los núcleos del procesador quedan despiertos.'
    PowerThrottling      = 'Windows no frena programas para ahorrar energía.'
    FSO                  = 'Cambia cómo Windows muestra el juego en pantalla completa.'
    GameDVR              = 'Apaga la grabación de fondo de la Xbox Game Bar.'
}

# Traduce el resultado A/B a lo que importa, en palabras simples: ¿te sirve, no te conviene, no cambia nada o hay que repetir?
function Get-ZenLabAdvice($R) {
    $v = $R.Verdict; $was = ($R.Orig -eq 'on')
    $a = @{ Action = 'none'; Sev = 'info'; Btn = ''; Status = 'repeat'; Label = 'Repetir' }
    # cifras CON y SIN el ajuste (A es como estaba; B es lo contrario)
    $with = $null; $without = $null
    if ($null -ne $v.AAvg) {
        $with = $(if ($was) { @($v.AAvg, $v.ALow) } else { @($v.BAvg, $v.BLow) }); $without = $(if ($was) { @($v.BAvg, $v.BLow) } else { @($v.AAvg, $v.ALow) })
        $a.Numbers = "Con el ajuste: $($with[0]) FPS de media y $($with[1]) en 1 % bajos · Sin el ajuste: $($without[0]) FPS de media y $($without[1]) en 1 % bajos."
    }
    # por qué, en una frase: FPS si la diferencia de FPS es la que cuenta; si no, los bajones
    $explain = {
        param($hi, $lo, $who)
        if ([math]::Abs([double]$v.DAvg) -ge [double]$v.Threshold -and [double]$lo[0] -gt 0) { "$who tienes más FPS: unos $($hi[0]) contra $($lo[0]) ($([math]::Round(([double]$hi[0] - [double]$lo[0]) / [double]$lo[0] * 100)) % más)." }
        else { "$who el juego va más fluido: los bajones de FPS son más suaves (casi nunca baja de $($hi[1]), contra $($lo[1]))." }
    }
    switch ($v.Kind) {
        'better' {   # B (lo contrario de como estaba) fue mejor
            if ($was) { $a.Head = 'No te conviene: sácalo'; $a.Action = 'remove'; $a.Btn = 'Sacar el ajuste'; $a.Status = 'bad'; $a.Label = 'No te conviene'; $a.Why = & $explain $without $with 'Sin este ajuste' }
            else { $a.Head = 'Te sirve: ponlo'; $a.Action = 'apply'; $a.Btn = 'Poner el ajuste'; $a.Status = 'good'; $a.Label = 'Te sirve'; $a.Why = & $explain $with $without 'Con este ajuste' }
            $a.Sev = 'ok'
        }
        'worse' {    # B fue peor: lo que estaba era mejor
            if ($was) { $a.Head = 'Te sirve: déjalo puesto'; $a.Status = 'good'; $a.Label = 'Te sirve'; $a.Why = & $explain $with $without 'Con este ajuste' }
            else { $a.Head = 'No te conviene: no lo pongas'; $a.Status = 'bad'; $a.Label = 'No te conviene'; $a.Why = & $explain $without $with 'Sin este ajuste' }
            $a.Sev = 'ok'
        }
        'nodiff' {
            $dA = 0; $dL = 0
            if ($with -and [double]$without[0] -gt 0) { $dA = ([double]$with[0] - [double]$without[0]) / [double]$without[0] * 100; $dL = $(if ([double]$without[1] -gt 0) { ([double]$with[1] - [double]$without[1]) / [double]$without[1] * 100 } else { 0 }) }
            $mixed = ([math]::Abs($dA) -ge 3 -and [math]::Abs($dL) -ge 3 -and [math]::Sign($dA) -ne [math]::Sign($dL))
            $noisy = ([double]$v.Noise -ge 6)
            if ($mixed -or $noisy) {
                $a.Head = 'La prueba no salió clara: repítela'; $a.Sev = 'warn'; $a.Action = 'repeat'
                $a.Why = $(if ($mixed) { "Con el ajuste hubo $(if ($dA -gt 0) { 'más' } else { 'menos' }) FPS pero $(if ($dL -gt 0) { 'menos' } else { 'más' }) bajones, así que no queda claro si te conviene." } else { 'Los FPS cambiaron mucho por sí solos durante la prueba, más que lo que cambió el ajuste: puede ser casualidad.' })
            }
            else {
                $a.Status = 'same'; $a.Label = 'No cambia nada'
                $n = $(if ($with) { [math]::Round(([double]$with[0] + [double]$without[0]) / 2) } else { '?' })
                if ($was) { $a.Head = 'No cambia nada: puedes sacarlo'; $a.Action = 'remove'; $a.Btn = 'Sacar el ajuste'; $a.Why = "Con y sin el ajuste tienes casi los mismos FPS (unos $n). Si no aporta nada, mejor tener un cambio menos en Windows." }
                else { $a.Head = 'No cambia nada: no hace falta ponerlo'; $a.Why = "Con y sin el ajuste tienes casi los mismos FPS (unos $n)." }
            }
        }
        default {
            $a.Head = 'La prueba no salió bien: repítela'; $a.Sev = 'warn'; $a.Action = 'repeat'
            $a.Why = $(if ($v.Kind -eq 'insufficient') { 'El juego estuvo en un menú, minimizado o cerrado durante la prueba.' }
                elseif ($v.Unstable) { 'El juego tuvo bajones grandes durante la prueba que no tienen que ver con el ajuste.' }
                else { 'Los FPS cambiaron mucho por sí solos entre una medición y otra, así que no se puede saber qué hizo el ajuste.' })
        }
    }
    $a.Detail = $a.Why
    $a.Meta = "$(([datetime]$R.Date).ToString('dd/MM HH:mm')) · $($R.Game)"
    return $a
}

# Todos los números de una prueba, para quien quiera verlos
function Show-ZenLabDetail($R) {
    $ad = Get-ZenLabAdvice $R; $v = $R.Verdict
    $rows = @(, @('En pocas palabras', $ad.Why, $(if ($ad.Status -eq 'good') { 'ok' } elseif ($ad.Status -eq 'repeat') { 'warn' } else { 'what' })))
    if ($ad.Numbers) { $rows += , @('Lo que se midió', $ad.Numbers, 'feel') }
    $i = 0
    foreach ($sg in @($R.Segs)) {
        $i++
        $on = $(if ($sg.Cond -eq 'A') { $R.Orig -eq 'on' } else { $R.Orig -ne 'on' })
        $rows += , @("Medición $i · $(if ($on) { 'con el ajuste' } else { 'sin el ajuste' })", "$($sg.Avg) FPS típicos$(if ($null -ne $sg.Min) { " (entre $($sg.Min) y $($sg.Max) según el segundo)" }) · 1 % bajos $($sg.Low1) · $($sg.Stutters) tirones$(if ($null -ne $sg.GpuTemp) { " · GPU $([int]$sg.GpuTemp) °C" })", 'what')
    }
    if ($null -ne $v.Noise) { $rows += , @('Cuánto varió el juego solo', "Entre mediciones con la misma configuración, los FPS variaron un $($v.Noise) %. Para dar por buena una diferencia tiene que ser mayor que $($v.Threshold) %.", 'what') }
    foreach ($n in @($v.Notes)) { if ($n) { $rows += , @('Nota', $n, 'what') } }
    Show-ZenDialog -Title "$($R.TweakName): $($ad.Head)" -Text "$($R.Game) · $(([datetime]$R.Date).ToString('dd/MM/yyyy HH:mm')) · antes de la prueba estaba $(if ($R.Orig -eq 'on') { 'puesto' } else { 'sin poner' })." -Details $rows -Ok 'Cerrar' -Cancel '' -Kind 'info'
    try { $ch = New-ZenLabChart $R; if ($ch) { $ui.DlgDetails.Children.Insert([math]::Min(1, $ui.DlgDetails.Children.Count), $ch) } } catch { Write-ZenLog "Gráfico del Laboratorio: $($_.Exception.Message)" 'warn' }
}

# Gráfico de FPS segundo a segundo de toda la prueba: verde = con el ajuste, gris = sin el ajuste
function New-ZenLabChart($R) {
    $segs = @($R.Segs | Where-Object { @($_.Trace).Count -gt 1 })
    if ($segs.Count -lt 2) { return $null }
    $all = @($segs | ForEach-Object { @($_.Trace) } | ForEach-Object { [double]$_ })
    $s = @($all | Sort-Object); $lo = $s[[int][math]::Floor($s.Count * 0.02)]; $hi = $s[$s.Count - 1]
    if ($hi -le $lo) { $hi = $lo + 1 }
    $W = 440.0; $H = 110.0; $n = $all.Count; $step = $W / [math]::Max(1, $n - 1)
    $root = New-ZenUi @"
<StackPanel Margin="0,0,0,12">
  <TextBlock Text="FPS segundo a segundo" FontSize="12" FontWeight="SemiBold"/>
  <Canvas x:Name="Cv" Width="$W" Height="$($H + 16)" HorizontalAlignment="Left" Margin="0,6,0,0" ClipToBounds="True"/>
  <TextBlock FontSize="11" Foreground="{DynamicResource Text2Brush}" Margin="0,4,0,0"><Run Text="━ con el ajuste" Foreground="{DynamicResource OkBrush}"/><Run Text="   ━ sin el ajuste" Foreground="{DynamicResource Text2Brush}"/><Run Text="$(X "   · eje: $([int]$lo)–$([int]$hi) FPS")"/></TextBlock>
</StackPanel>
"@
    $cv = $root.FindName('Cv'); $i = 0
    foreach ($sg in $segs) {
        $on = $(if ($sg.Cond -eq 'A') { $R.Orig -eq 'on' } else { $R.Orig -ne 'on' })
        $pl = New-Object Windows.Shapes.Polyline; $pl.StrokeThickness = 1.6
        Set-ZenRes $pl ([Windows.Shapes.Shape]::StrokeProperty) $(if ($on) { 'OkBrush' } else { 'Text2Brush' })
        $pc = New-Object Windows.Media.PointCollection; $x0 = $i * $step
        foreach ($v in @($sg.Trace)) { $y = 14 + $H - ([math]::Min([double]$hi, [math]::Max([double]$lo, [double]$v)) - $lo) / ($hi - $lo) * $H; $pc.Add((New-Object Windows.Point ($i * $step), $y)); $i++ }
        $pl.Points = $pc; [void]$cv.Children.Add($pl)
        $lb = New-ZenUi "<TextBlock Text=`"$(X "$($sg.Cond) · $([int]$sg.Avg)")`" FontSize=`"10`" Foreground=`"{DynamicResource Text3Brush}`"/>"; [Windows.Controls.Canvas]::SetLeft($lb, $x0 + 2); [Windows.Controls.Canvas]::SetTop($lb, 0); [void]$cv.Children.Add($lb)
        if ($i -lt $n) { $sep = New-Object Windows.Shapes.Line; $sep.X1 = $i * $step; $sep.X2 = $i * $step; $sep.Y1 = 12; $sep.Y2 = $H + 16; $sep.StrokeThickness = 1; $sep.StrokeDashArray = (New-Object Windows.Media.DoubleCollection (, [double[]]@(2, 3))); Set-ZenRes $sep ([Windows.Shapes.Shape]::StrokeProperty) 'LineHiBrush'; [void]$cv.Children.Add($sep) }
    }
    return $root
}

function New-ZenLabResultRow($R, [bool]$Latest) {
    $ad = Get-ZenLabAdvice $R
    $sev = $(switch ($ad.Status) { 'good' { 'ok' } 'bad' { 'error' } 'same' { 'info' } default { 'warn' } })
    $txt = $(if ((Test-ZenAdvanced) -and $ad.Numbers) { "$($ad.Why) $($ad.Numbers)" } else { $ad.Why })
    $row = New-ZenFindingRow $sev "$($R.TweakName): $($ad.Head)" $txt $ad.Meta
    $bar = New-Object Windows.Controls.WrapPanel; $bar.Margin = '26,0,0,8'
    if ($Latest) {
        # botón para hacer lo recomendado, si sigue haciendo falta
        $st = [string]$script:TweakStates[$R.TweakId]
        if (($ad.Action -eq 'remove' -and $st -eq 'on') -or ($ad.Action -eq 'apply' -and $st -eq 'off')) {
            $b = New-ZenUi "<Button Style=`"{DynamicResource BtnSecondary}`" Content=`"$(X $ad.Btn)`" Margin=`"0,0,8,0`"/>"
            $b.Tag = @{ Id = $R.TweakId; On = ($ad.Action -eq 'apply') }
            Add-ZenClick $b { param($s) Start-ZenTweakJob $s.Tag.Id $s.Tag.On; $s.IsEnabled = $false }
            [void]$bar.Children.Add($b)
        }
        elseif (($ad.Action -eq 'remove' -and $st -eq 'off') -or ($ad.Action -eq 'apply' -and $st -eq 'on')) {
            $row.Child.Children[1].Children[2].Text = "$($ad.Meta) · ya está hecho"
        }
    }
    $d = New-ZenUi '<Button Style="{DynamicResource BtnGhost}" Content="Ver detalles"/>'
    $d.Tag = $R
    Add-ZenClick $d { param($s) Show-ZenLabDetail $s.Tag }
    [void]$bar.Children.Add($d)
    $sp = New-Object Windows.Controls.StackPanel; [void]$sp.Children.Add($row); [void]$sp.Children.Add($bar)
    return $sp
}

function Show-ZenLabResults {
    if (-not $ui.LabResults) { return }
    $ui.LabResults.Children.Clear()
    $all = @(Get-ZenLabResults | Sort-Object { $_.Date } -Descending)
    if ($all.Count -eq 0) { [void]$ui.LabResults.Children.Add((New-ZenUi '<TextBlock Text="Todavía no hiciste ninguna prueba." Style="{DynamicResource Body}"/>')) }
    else {
        # solo la última prueba de cada ajuste en cada juego; las anteriores, plegadas
        $latest = @(); $older = @(); $seen = @{}
        foreach ($r in $all) { $k = "$($r.TweakId)|$($r.Game)"; if ($seen.ContainsKey($k)) { $older += $r } else { $seen[$k] = $true; $latest += $r } }
        foreach ($r in $latest) { [void]$ui.LabResults.Children.Add((New-ZenLabResultRow $r $true)) }
        if ($older.Count) {
            $tg = New-ZenUi "<Button Style=`"{DynamicResource BtnGhost}`" Content=`"Ver pruebas anteriores ($($older.Count))`" HorizontalAlignment=`"Left`" Margin=`"0,8,0,0`"/>"
            $box = New-Object Windows.Controls.StackPanel; $box.Visibility = 'Collapsed'; $box.Opacity = 0.75
            foreach ($r in @($older | Select-Object -First 30)) { [void]$box.Children.Add((New-ZenLabResultRow $r $false)) }
            $tg.Tag = $box
            Add-ZenClick $tg { param($s) $s.Tag.Visibility = $(if ($s.Tag.Visibility -eq 'Visible') { 'Collapsed' } else { 'Visible' }) }
            [void]$ui.LabResults.Children.Add($tg); [void]$ui.LabResults.Children.Add($box)
        }
    }
    Update-ZenLabTweakList
}

# Chip de un ajuste para elegirlo, con etiqueta de color opcional (Recomendado, Repetir, Te sirve…)
function New-ZenLabTweakChip($T, [string]$Badge = '', [string]$Brush = 'Text3Brush') {
    $why = $script:ZenLabTestable[$T.Id]
    $tip = "$(if ($why) { "$why " })Ahora está $(if ($script:TweakStates[$T.Id] -eq 'on') { 'puesto: la prueba lo comparará sin él' } else { 'sin poner: la prueba lo comparará puesto' })."
    $bx = $(if ($Badge) { "<TextBlock Text=`"● $(X $Badge)`" FontSize=`"11`" FontWeight=`"SemiBold`" Foreground=`"{DynamicResource $Brush}`" Margin=`"7,0,0,0`" VerticalAlignment=`"Center`"/>" } else { '' })
    $rb = New-ZenUi "<RadioButton GroupName=`"LabTweak`" Style=`"{DynamicResource Chip}`" Margin=`"0,0,6,6`" ToolTip=`"$(X $tip)`"><StackPanel Orientation=`"Horizontal`"><TextBlock Text=`"$(X $T.Name)`" VerticalAlignment=`"Center`"/>$bx</StackPanel></RadioButton>"
    $rb.Tag = $T.Id
    $script:LabTweakRadios = @($script:LabTweakRadios) + @($rb)
    return $rb
}

# Arma las listas «Para probar», «Ya probados» y «Ver todos» según las pruebas hechas en el juego elegido
function Update-ZenLabTweakList {
    if (-not $ui.LabTweaks) { return }
    $game = $null; foreach ($c in $ui.LabGames.Children) { if ($c -is [Windows.Controls.RadioButton] -and $c.IsChecked) { $game = [string]$c.Tag } }
    $prev = $null; foreach ($rb in @($script:LabTweakRadios)) { if ($rb -and $rb.IsChecked) { $prev = [string]$rb.Tag } }
    $script:LabTweakRadios = @()
    $ui.LabTweaks.Children.Clear(); $ui.LabDone.Children.Clear(); $ui.LabOthers.Children.Clear()
    if ($script:TweakStates.Count -eq 0) { [void]$ui.LabTweaks.Children.Add((New-ZenUi '<TextBlock Text="Analizando los ajustes…" Style="{DynamicResource Body}"/>')); return }
    $avail = @(Get-ZenLabTweaks)
    $res = @(Get-ZenLabResults | Where-Object { -not $game -or $_.Game -eq $game } | Sort-Object { $_.Date } -Descending)
    $todo = @(); $done = @()
    foreach ($id in $script:ZenLabTestable.Keys) {
        $t = @($avail | Where-Object { $_.Id -eq $id }) | Select-Object -First 1
        if (-not $t) { continue }
        $last = @($res | Where-Object { $_.TweakId -eq $id }) | Select-Object -First 1
        $ad = $(if ($last) { Get-ZenLabAdvice $last })
        if ($ad -and $ad.Status -in 'good', 'bad', 'same') { $done += , @($t, $ad) } else { $todo += , @($t, $ad) }
    }
    $first = $true; $rec = $null
    foreach ($p in $todo) {
        $badge = ''; $brush = 'Text3Brush'
        if ($p[1]) { $badge = 'Repetir'; $brush = 'WarnBrush' } elseif ($first) { $badge = 'Recomendado'; $brush = 'OkBrush' }
        $chip = New-ZenLabTweakChip $p[0] $badge $brush
        if ($first) { $rec = $chip }
        $first = $false
        [void]$ui.LabTweaks.Children.Add($chip)
    }
    if ($todo.Count -eq 0) { [void]$ui.LabTweaks.Children.Add((New-ZenUi "<TextBlock Text=`"$(X "¡Listo! Ya probaste todos los ajustes que pueden cambiar tus FPS$(if ($game) { " en $game" }). Mira abajo cuáles te sirven.")`" Style=`"{DynamicResource Body}`" TextWrapping=`"Wrap`"/>")) }
    foreach ($p in $done) {
        $brush = $(switch ($p[1].Status) { 'good' { 'OkBrush' } 'bad' { 'ErrBrush' } default { 'Text3Brush' } })
        [void]$ui.LabDone.Children.Add((New-ZenLabTweakChip $p[0] $p[1].Label $brush))
    }
    $ui.LabDoneBox.Visibility = $(if ($done.Count) { 'Visible' } else { 'Collapsed' })
    $tot = $todo.Count + $done.Count
    $ui.LabProgress.Text = $(if ($tot) { "$($done.Count) de $tot probados$(if ($game) { " en $game" })" } else { '' })
    foreach ($t in $avail) { if (-not $script:ZenLabTestable.Contains($t.Id)) { [void]$ui.LabOthers.Children.Add((New-ZenLabTweakChip $t)) } }
    # mantiene la elección; si no había, propone el recomendado
    $sel = $null; if ($prev) { $sel = @($script:LabTweakRadios | Where-Object { [string]$_.Tag -eq $prev }) | Select-Object -First 1 }
    if (-not $sel) { $sel = $rec }
    if ($sel) { $sel.IsChecked = $true }
}

# minutos aproximados que dura la prueba con la duración elegida
function Get-ZenLabMinutes {
    $len = 60; if ($script:LabLenPanel) { foreach ($c in $script:LabLenPanel.Children) { if ($c.IsChecked) { $len = [int]$c.Tag } } }
    return [int][math]::Round((4 * ($len + $script:LabWarm + 5) + ($script:LabFirstWarm - $script:LabWarm)) / 60.0)
}

# Guía paso a paso para hacer bien la prueba (botón «¿Cómo hago la prueba?»)
function Show-ZenLabGuide {
    $min = Get-ZenLabMinutes
    $rows = @(
        @('1 · Prepara el juego', 'Quita el límite de FPS y el VSync (en el juego y en el panel de NVIDIA/AMD o RTSS si los usas). Cierra lo pesado: Chrome con videos, descargas, grabación. Vuelve a ponerlo todo al terminar.', 'warn'),
        @('2 · Entra a un sitio que siempre se vea igual', 'Valorant: Práctica → Campo de tiro. CS2: un mapa vacío sin bots. Fortnite: modo Creativo. Otros juegos: su benchmark o un lugar sin gente. Nunca en una partida real: allí la imagen cambia todo el tiempo y te pueden echar por inactividad.', 'what'),
        @('3 · Mira siempre el mismo punto', 'Ponte frente a una pared o un objeto con detalle (no el cielo ni el suelo vacío). Para que el juego no te saque por inactividad, cada 20-30 segundos agáchate y levántate (Ctrl) o da un paso adelante y otro atrás, y vuelve a mirar el mismo punto. No abras menús ni cambies de sitio: MancoLab compara tramos entre sí y la imagen tiene que ser la misma en todos.', 'feel'),
        @('No uses nada que presione por ti', 'Ni programas de autoclic ni objetos sobre el mouse o el teclado: el juego igual puede detectarte como inactivo y el antitrampas (por ejemplo Vanguard) puede tomarlo como una macro. Muévete tú con la mano.', 'warn'),
        @('4 · Empieza la prueba', 'Con Alt+Tab vuelve a MancoLab, elige el juego, el ajuste y la duración, pulsa «Empezar prueba» y vuelve al juego, al mismo sitio. Tienes $($script:LabFirstWarm) segundos antes de que empiece a medir. Si acabas de abrir el juego, MancoLab espera un poco más (hasta que lleve unos 4 minutos abierto), porque al principio el juego aún está cargando y da tirones que no tienen nada que ver con el ajuste.', 'what'),
        @("5 · Espera unos $min minutos sin tocar nada", 'MancoLab cambia el ajuste solo entre tramos. En «pantalla completa en ventana» (o ventana sin bordes) verás el overlay con el tramo y el tiempo que falta; en pantalla completa no se ve, pero la prueba sigue igual. Puedes dejar el mouse y esperar.', 'feel'),
        @('6 · Mira el resultado', 'Al terminar, vuelve con Alt+Tab: MancoLab te dice si sacar, poner o dejar el ajuste. El ajuste ya volvió a como estaba. Si te dice que la repitas, revisa el paso 3: casi siempre es porque la imagen cambió entre tramos.', 'ok'))
    Show-ZenDialog -Title 'Cómo hacer la prueba del Laboratorio' -Text 'Lo más importante: sin límite de FPS, mirando siempre el mismo punto y moviéndote solo un poco, igual en todos los tramos.' -Details $rows -Ok 'Entendido' -Cancel '' -Kind 'info'
}

function Start-ZenLab {
    if (-not $script:IsAdmin) { Show-ZenToast 'El Laboratorio necesita MancoLab como administrador.' 'warn'; return }
    if ($script:Lab) { return }
    $game = $null; foreach ($c in $ui.LabGames.Children) { if ($c -is [Windows.Controls.RadioButton] -and $c.IsChecked) { $game = [string]$c.Tag } }
    $tid = $null; foreach ($c in @($script:LabTweakRadios)) { if ($c -and $c.IsChecked) { $tid = [string]$c.Tag } }
    foreach ($c in $script:LabLenPanel.Children) { if ($c.IsChecked) { $script:LabSegLen = [int]$c.Tag } }
    if (-not $game) { Show-ZenToast 'Elige un juego.' 'warn'; return }
    if (-not $tid) { Show-ZenToast 'Elige qué quieres probar.' 'warn'; return }
    if (-not $script:Session -or -not $script:Session.Game -or $script:Session.Game.Name -ne $game) { Show-ZenToast "Abre $game primero: MancoLab lo detecta solo y entonces puedes empezar." 'warn'; return }
    $t = Get-ZenTweak $tid
    $orig = [string]$script:TweakStates[$tid]
    $rows = @(
        @('Qué va a pasar', "Se medirán 4 tramos de $($script:LabSegLen) s: A (como está ahora), B ($(if ($orig -eq 'on') { 'desactivado' } else { 'activado' })), A y B. MancoLab cambia el ajuste solo entre tramos y espera $($script:LabWarm) s antes de medir ($($script:LabFirstWarm) s la primera vez, para que te dé tiempo a volver al juego).", 'what'),
        @('Qué tienes que hacer', "Vuelve al juego (tienes $($script:LabFirstWarm) s) y mira siempre el mismo punto durante unos $(Get-ZenLabMinutes) minutos. Cada 20-30 s agáchate o da un paso y vuelve, para que el juego no te saque por inactividad. No abras menús ni cambies de sitio.", 'feel'),
        @('Antes de empezar', 'Quita el límite de FPS y el VSync del juego (y del panel de NVIDIA o RTSS si lo usas). Si no, los FPS quedan topados y no se ve la diferencia.', 'warn'),
        @('Al terminar', 'El ajuste vuelve a como estaba. Si el resultado es bueno, podrás dejarlo aplicado.', 'undo'))
    if ($t.Risk -ne 'Seguro' -and $script:ZenTweakDetails[$tid]) { $rows += , @('Riesgo del ajuste', $script:ZenTweakDetails[$tid].Risk, 'warn') }
    Show-ZenDialog -Title "Probar «$($t.Name)» en $game" -Text 'Prueba A-B-A-B: compara la configuración actual con el cambio, dos veces cada una.' -Details $rows -Ok 'Empezar' -Kind 'info' -Context @{ Game = $game; Id = $tid; Orig = $orig } -OnOk {
        param($c)
        $script:Lab = @{ Game = $c.Game; Id = $c.Id; Orig = $c.Orig; Seg = 0; Order = @('A', 'B', 'A', 'B'); Phase = 'switch'; Busy = $false; Segs = @(); Started = Get-Date; SegLen = $script:LabSegLen; Retries = 0; Discarded = @() }
        $script:LabRun = $true
        $ui.BtnLabStart.IsEnabled = $false; $ui.BtnLabCancel.Visibility = 'Visible'; $ui.LabBar.Visibility = 'Visible'; $ui.LabBar.Value = 0
        Add-ZenChange 'trial' "Laboratorio: empezaste a probar «$((Get-ZenTweak $c.Id).Name)» en $($c.Game)." @($c.Id)
        # por si MancoLab se cierra a mitad de prueba: al volver a abrirlo, el ajuste vuelve a como estaba
        $script:Settings.LabPending = @{ Id = $c.Id; Orig = $c.Orig; Game = $c.Game; Date = (Get-Date).ToString('s') }; Save-ZenJson 'settings.json' $script:Settings
        $script:LabTimer = New-Object Windows.Threading.DispatcherTimer
        $script:LabTimer.Interval = [TimeSpan]::FromMilliseconds(500)
        $script:LabTimer.Add_Tick({ try { Invoke-ZenLabTick } catch { Write-ZenLog "Laboratorio: $($_.Exception.Message)" 'error'; Stop-ZenLab -Reason "Error: $($_.Exception.Message)" } })
        $script:LabTimer.Start()
    }
}

function Set-ZenLabState([string]$Want) {
    # $Want = 'on' | 'off'; aplica/revierte con el mismo motor (y la misma copia de seguridad)
    $L = $script:Lab
    if ($script:TweakStates[$L.Id] -eq $Want) { return $true }
    if ($L.Busy) { return $false }
    $L.Busy = $true
    Start-ZenJob -Serial -Quiet -Label 'Laboratorio' -Arguments @($L.Id, ($Want -eq 'on')) -Work {
        param($id, $on) $t = Get-ZenTweak $id; $r = $(if ($on) { Invoke-ZenTweakApply $t } else { Invoke-ZenTweakRevert $t }); @{ Ok = $r.Ok; State = (Get-ZenTweakState $t); Error = $r.Error }
    } -OnDone {
        param($r)
        if ($script:Lab) { $script:Lab.Busy = $false }
        if ($r) { $script:TweakStates[$script:Lab.Id] = $r.State; Update-ZenTweakUI $script:Lab.Id }
        if (-not $r -or -not $r.Ok) { Stop-ZenLab -Reason "No se pudo cambiar el ajuste: $(if ($r) { $r.Error })" }
    }
    return $false
}

function Invoke-ZenLabTick {
    $L = $script:Lab; if (-not $L) { return }
    $s = $script:Session
    if (-not $s -or -not $s.Game -or $s.Game.Name -ne $L.Game) { Stop-ZenLab -Reason 'Se cerró el juego'; return }
    $cond = $L.Order[$L.Seg]
    $want = $(if ($cond -eq 'A') { $L.Orig } elseif ($L.Orig -eq 'on') { 'off' } else { 'on' })
    $now = Get-Date
    switch ($L.Phase) {
        'switch' {
            if (Set-ZenLabState $want) {
                $w = $script:LabWarm
                if ($L.Seg -eq 0) {
                    # recién abierto, el juego carga sombreadores y texturas unos minutos: los primeros tirones no son del ajuste
                    $age = $(if ($s.Start) { ($now - [datetime]$s.Start).TotalSeconds } else { 9999 })
                    $w = [int][math]::Max([double]$script:LabFirstWarm, $script:LabSettle - $age); $L.FirstWarm = $w
                }
                $L.Phase = 'warm'; $L.PhaseEnd = $now.AddSeconds($w)
            }
        }
        'warm' {
            [void][MancoLab.Fps]::TakeSpikes($s.Pid)   # los tirones del cambio no cuentan
            if ($now -ge $L.PhaseEnd) {
                $L.Phase = 'measure'; $L.PhaseEnd = $now.AddSeconds($L.SegLen); $L.Pid = $s.Pid
                $L.F0 = [MancoLab.Fps]::GetFrameCount($s.Pid); $L.Spk = 0; $L.Cpu = @(); $L.Gpu = @(); $L.Temp = @()
            }
        }
        'measure' {
            if ($s.Pid -ne $L.Pid) { Stop-ZenLab -Reason 'El juego cambió de proceso a mitad del tramo'; return }
            $sp = [MancoLab.Fps]::TakeSpikes($s.Pid); if ($sp -and $sp.Length) { $L.Spk += $sp.Length; $s.SpikeCount += $sp.Length; $s.TickSpikes = [int]$s.TickSpikes + $sp.Length }
            $L.Cpu += [double]$script:LastCpu
            $g = $ZenSync.Gpu; if ($g -and $null -ne $g.Load) { $L.Gpu += [double]$g.Load }; if ($g -and $null -ne $g.Temp) { $L.Temp += [double]$g.Temp }
            if ($now -ge $L.PhaseEnd) {
                $f1 = [MancoLab.Fps]::GetFrameCount($s.Pid)
                $st = [MancoLab.Fps]::GetStatsRange($s.Pid, $L.F0, $f1)
                # FPS segundo a segundo: la mediana ignora los saltos sueltos (un menú, un tirón, algo en segundo plano)
                $sec = Get-ZenLabSecondStats @([MancoLab.Fps]::GetSecondFps($s.Pid, $L.F0, $f1))
                # tramo con un bajón largo (el juego o Windows hicieron algo): se repite solo, hasta 3 veces por prueba
                if ($null -ne $sec.Steady -and $sec.Steady -lt 85 -and [int]$L.Retries -lt 3) {
                    $L.Retries = [int]$L.Retries + 1
                    $L.Discarded = @($L.Discarded) + @(@{ Seg = $L.Seg + 1; Cond = $cond; Median = $sec.Median; Min = $sec.Min; Max = $sec.Max; Steady = $sec.Steady; Trace = $sec.Trace })
                    Write-ZenLog "Laboratorio: tramo $($L.Seg + 1) repetido (solo $($sec.Steady) % de segundos estables, FPS entre $($sec.Min) y $($sec.Max))"
                    $L.Phase = 'warm'; $L.PhaseEnd = $now.AddSeconds($script:LabWarm); $L.RetryNote = $true
                    return
                }
                $L.RetryNote = $false
                $avg = { param($a) if (@($a).Count) { [math]::Round((@($a) | Measure-Object -Average).Average, 1) } else { $null } }
                $L.Segs += @{ Cond = $cond; Avg = $(if ($sec.Median) { $sec.Median } else { [math]::Round($st[0], 1) }); Mean = [math]::Round($st[0], 1); Kept = $sec.Kept; Steady = $sec.Steady; Min = $sec.Min; Max = $sec.Max; Trace = $sec.Trace; Low1 = [math]::Round($st[1], 1); Low01 = [math]::Round($st[2], 1); Frames = [int]$st[3]; FtSd = [math]::Round($st[5], 2); Stutters = $L.Spk; Seconds = $L.SegLen; Cpu = (& $avg $L.Cpu); Gpu = (& $avg $L.Gpu); GpuTemp = (& $avg $L.Temp) }
                $L.Seg++
                if ($L.Seg -ge 4) { Complete-ZenLab; return }
                $L.Phase = 'switch'
            }
        }
    }
    # progreso
    $extra = $(if ($L.FirstWarm) { $L.FirstWarm } else { $script:LabFirstWarm }) - $script:LabWarm; $w = $(if ($L.Seg -eq 0) { $script:LabWarm + $extra } else { $script:LabWarm })
    $total = (4 + [int]$L.Retries) * ($L.SegLen + $script:LabWarm) + $extra
    $done = ($L.Seg + [int]$L.Retries) * ($L.SegLen + $script:LabWarm) + $(if ($L.Seg -gt 0) { $extra } else { 0 }) + $(if ($L.Phase -eq 'warm') { $w - [math]::Max([double]0, ($L.PhaseEnd - $now).TotalSeconds) } elseif ($L.Phase -eq 'measure') { $w + $L.SegLen - [math]::Max([double]0, ($L.PhaseEnd - $now).TotalSeconds) } else { 0 })
    if ($ui.LabBar) { $ui.LabBar.Value = [math]::Min([double]100, $done / $total * 100) }
    $left = $(if ($L.PhaseEnd) { [int][math]::Max([double]0, ($L.PhaseEnd - $now).TotalSeconds) } else { 0 })
    $script:LabStatus = "Laboratorio $($L.Seg + 1)/4 ($cond) · $(switch ($L.Phase) { 'switch' { 'cambiando el ajuste…' } 'warm' { $(if ($L.Seg -eq 0 -and [int]$L.FirstWarm -gt $script:LabFirstWarm) { "esperando a que el juego termine de cargar $left s" } else { "estabilizando $left s" }) } default { "midiendo $left s" } })$(if ($L.RetryNote) { ' · repitiendo el tramo: hubo un bajón de FPS' })"
    if ($ui.LabState) { $ui.LabState.Text = "$script:LabStatus. Mira siempre el mismo punto." }
}

# Deja el ajuste como estaba antes de la prueba. Lee el estado real dentro del trabajo (no el de la interfaz, que
# puede ir por detrás si hay un cambio en curso) y borra la marca de «prueba en curso» solo cuando terminó.
function Restore-ZenLabOrig([string]$Id, [string]$Orig, [switch]$Silent) {
    Start-ZenJob -Serial -Quiet -Label 'Laboratorio' -Arguments @($Id, $Orig) -Context @{ Id = $Id; Silent = [bool]$Silent } -Work {
        param($id, $orig)
        $t = Get-ZenTweak $id; $st = Get-ZenTweakState $t; $r = @{ Ok = $true }
        if ($st -ne $orig -and $st -ne 'na') { $r = $(if ($orig -eq 'on') { Invoke-ZenTweakApply $t } else { Invoke-ZenTweakRevert $t }) }
        @{ Ok = [bool]$r.Ok; Error = $r.Error; State = (Get-ZenTweakState $t); Changed = ($st -ne $orig) }
    } -OnDone {
        param($r, $err, $c)
        if ($r -and $r.State) { $script:TweakStates[$c.Id] = $r.State; Update-ZenTweakUI $c.Id }
        if ($r -and $r.Ok) { [void]$script:Settings.Remove('LabPending'); Save-ZenJson 'settings.json' $script:Settings }
        else { Show-ZenToast "No se pudo devolver «$((Get-ZenTweak $c.Id).Name)» a como estaba: $(if ($r) { $r.Error } else { $err }). Revísalo en Optimización." 'error' }
        if (Get-Command Show-ZenLabResults -ErrorAction SilentlyContinue) { Show-ZenLabResults }
    }
}

# Al abrir MancoLab: si una prueba quedó a medias (MancoLab se cerró), el ajuste vuelve a como estaba
function Restore-ZenPendingLab {
    $p = $script:Settings.LabPending
    if (-not $p -or -not $p.Id) { return }
    if (-not $script:IsAdmin) { Show-ZenToast 'Una prueba del Laboratorio quedó a medias. Abre MancoLab como administrador para dejar el ajuste como estaba.' 'warn'; return }
    $t = Get-ZenTweak $p.Id; if (-not $t) { [void]$script:Settings.Remove('LabPending'); Save-ZenJson 'settings.json' $script:Settings; return }
    Write-ZenLog "Laboratorio: la prueba de «$($t.Name)» quedó a medias; se deja el ajuste como estaba" 'warn'
    Show-ZenToast "La prueba de «$($t.Name)» quedó a medias: el ajuste vuelve a como estaba." 'info'
    Restore-ZenLabOrig $p.Id $p.Orig
}

function Stop-ZenLab([string]$Reason) {
    $L = $script:Lab; if (-not $L) { return }
    if ($script:LabTimer) { $script:LabTimer.Stop() }
    $script:Lab = $null; $script:LabRun = $false; $script:LabStatus = $null
    # vuelve a como estaba (también si había un cambio en curso: el grupo en serie lo ejecuta después)
    Restore-ZenLabOrig $L.Id $L.Orig
    if ($ui.BtnLabStart) { $ui.BtnLabStart.IsEnabled = $true; $ui.BtnLabCancel.Visibility = 'Collapsed'; $ui.LabBar.Visibility = 'Collapsed'; $ui.LabState.Text = "Prueba detenida: $Reason. El ajuste volvió a como estaba." }
    Show-ZenToast "Laboratorio detenido: $Reason. El ajuste volvió a como estaba." 'warn'
}

function Complete-ZenLab {
    $L = $script:Lab
    if ($script:LabTimer) { $script:LabTimer.Stop() }
    $script:Lab = $null; $script:LabRun = $false; $script:LabStatus = $null
    $v = Get-ZenLabVerdict $L.Segs
    $t = Get-ZenTweak $L.Id
    $rec = @{ Date = (Get-Date).ToString('s'); Game = $L.Game; TweakId = $L.Id; TweakName = $t.Name; Orig = $L.Orig; Segs = @($L.Segs); Verdict = $v; Discarded = @($L.Discarded) }
    if (@($L.Discarded).Count) { $v.Notes = @("Se repitió $(@($L.Discarded).Count) tramo(s) que tuvieron un bajón de FPS ajeno a la prueba (por ejemplo, el juego cargando algo o Windows trabajando de fondo).") + @($v.Notes) }
    $all = @(Get-ZenLabResults) + @($rec); if ($all.Count -gt 60) { $all = @($all | Select-Object -Last 60) }
    Save-ZenJson 'lab.json' $all
    Add-ZenChange 'trial' "Laboratorio: «$($t.Name)» en $($L.Game) → $($v.Title)." @($L.Id)
    # vuelve a A (como estaba) y ofrece dejar B si mejoró
    Restore-ZenLabOrig $L.Id $L.Orig
    if ($ui.BtnLabStart) { $ui.BtnLabStart.IsEnabled = $true; $ui.BtnLabCancel.Visibility = 'Collapsed'; $ui.LabBar.Visibility = 'Collapsed'; $ui.LabState.Text = 'Prueba terminada. El ajuste volvió a como estaba.' }
    Show-ZenLabResults
    $ad = Get-ZenLabAdvice $rec
    $rows = @()
    if ($ad.Numbers) { $rows += , @('Lo que se midió', $ad.Numbers, 'feel') }
    $rows += , @('En pocas palabras', $ad.Why, 'what')
    foreach ($sg in $L.Segs) {
        $on = $(if ($sg.Cond -eq 'A') { $L.Orig -eq 'on' } else { $L.Orig -ne 'on' })
        $rows += , @("Tramo $($sg.Cond) · $(if ($on) { 'con el ajuste' } else { 'sin el ajuste' })", "$($sg.Avg) FPS típicos$(if ($null -ne $sg.Min) { " (entre $($sg.Min) y $($sg.Max) según el segundo)" }) · 1 % bajos $($sg.Low1) · 0,1 % $($sg.Low01) · $($sg.Stutters) tirones$(if ($null -ne $sg.GpuTemp) { " · GPU $([int]$sg.GpuTemp) °C" })", 'what')
    }
    foreach ($n in @($v.Notes)) { $rows += , @('Nota', $n, 'what') }
    $act = ($ad.Action -in 'remove', 'apply')
    Show-ZenDialog -Title $ad.Head -Text "«$($t.Name)» en $($L.Game). Durante la prueba el ajuste volvió a como estaba." -Details $rows `
        -Ok $(if ($act) { $ad.Btn } else { 'Entendido' }) -Cancel $(if ($act) { 'Dejarlo como está' } else { '' }) -Kind $(if ($ad.Sev -eq 'warn') { 'warn' } elseif ($act) { 'ok' } else { 'info' }) `
        -Context @{ Id = $L.Id; On = ($ad.Action -eq 'apply'); Act = $act } -OnOk {
        param($c) if ($c.Act) { Start-ZenTweakJob $c.Id $c.On }
    }
}

# ============================================================================= línea de tiempo de la partida
$script:TlMetrics = [ordered]@{
    fps  = @{ Name = 'FPS'; Color = '#60A5FA'; Idx = 1; Fixed = 0 }
    ft   = @{ Name = 'Frametime'; Color = '#F59E0B'; Idx = 2; Fixed = 0 }
    cpu  = @{ Name = 'CPU'; Color = '#A78BFA'; Idx = 3; Fixed = 100 }
    gpu  = @{ Name = 'GPU'; Color = '#34D399'; Idx = 4; Fixed = 100 }
    ram  = @{ Name = 'RAM'; Color = '#F472B6'; Idx = 5; Fixed = 100 }
    temp = @{ Name = 'Temp. GPU'; Color = '#F87171'; Idx = 6; Fixed = 100 }
    io   = @{ Name = 'Disco (E/S)'; Color = '#94A3B8'; Idx = 7; Fixed = 0 }
}

function Add-ZenTimelineSample($S) {
    if ($null -eq $S.Tl) { $S.Tl = New-Object System.Collections.ArrayList }
    if ($S.Tl.Count -ge 7200) { return }
    $g = $ZenSync.Gpu
    $io = 0.0; foreach ($p in @($script:LastProcs)) { $io += [double]$p.Io }
    $fps = [double]$S.LastFps
    [void]$S.Tl.Add(@([int]((Get-Date) - $S.Start).TotalSeconds, [math]::Round($fps), $(if ($fps -gt 0) { [math]::Round(1000 / $fps, 1) } else { 0 }),
            [math]::Round([double]$script:LastCpu), $(if ($g -and $null -ne $g.Load) { [math]::Round([double]$g.Load) } else { -1 }),
            $(if ($script:LastMem) { [math]::Round([double]$script:LastMem[2]) } else { -1 }), $(if ($g -and $null -ne $g.Temp) { [math]::Round([double]$g.Temp) } else { -1 }),
            [math]::Round($io / 1MB, 1), $(if ($S.TickSpikes) { 1 } else { 0 })))
    $S.TickSpikes = 0
}

# reduce a como mucho $Max puntos (media por tramo; el tirón se conserva si hubo alguno)
function Compress-ZenTimeline($Tl, [int]$Max = 240) {
    $n = @($Tl).Count; if ($n -le $Max) { return @($Tl) }
    $step = [math]::Ceiling($n / $Max); $out = @()
    for ($i = 0; $i -lt $n; $i += $step) {
        $chunk = @($Tl)[$i..([math]::Min($n - 1, $i + $step - 1))]
        $row = @($chunk[0][0])
        for ($k = 1; $k -le 7; $k++) { $vals = @($chunk | ForEach-Object { $_[$k] } | Where-Object { $_ -ge 0 }); $row += $(if ($vals.Count) { [math]::Round(($vals | Measure-Object -Average).Average, 1) } else { -1 }) }
        $row += $(if (@($chunk | Where-Object { $_[8] -gt 0 }).Count) { 1 } else { 0 })
        $out += , $row
    }
    return $out
}

function Initialize-ZenTimelineCard {
    $chips = ($script:TlMetrics.Keys | ForEach-Object { $m = $script:TlMetrics[$_]; "<CheckBox Style=`"{DynamicResource Check}`" Tag=`"$_`" IsChecked=`"$(if ($_ -in 'fps','cpu','gpu') { 'True' } else { 'False' })`" Margin=`"0,0,14,4`"><StackPanel Orientation=`"Horizontal`"><Border Width=`"10`" Height=`"3`" Background=`"$($m.Color)`" CornerRadius=`"1`" VerticalAlignment=`"Center`" Margin=`"0,0,6,0`"/><TextBlock Text=`"$(X $m.Name)`" FontSize=`"12`"/></StackPanel></CheckBox>" }) -join ''
    $card = New-ZenUi @"
<Border Style="{DynamicResource Card}" Margin="0,0,0,14">
  <StackPanel>
    $(New-ZenCardHeader 'E9D2' 'Línea de tiempo' 'Qué pasaba con la CPU, la gráfica, la memoria, la temperatura y el disco en cada momento de la partida. Las marcas rojas son tirones.')
    <TextBlock x:Name="TlLabel" Text="Sin partidas medidas todavía." FontSize="11.5" Foreground="{DynamicResource Text2Brush}" Margin="0,0,0,6"/>
    <WrapPanel x:Name="TlChips">$chips</WrapPanel>
    <Border Style="{DynamicResource Inset}" Padding="8" Height="190" Margin="0,8,0,0"><Canvas x:Name="TlCanvas" ClipToBounds="True"/></Border>
    <TextBlock x:Name="TlLegend" Text="" FontSize="11" Foreground="{DynamicResource Text3Brush}" TextWrapping="Wrap" Margin="0,8,0,0"/>
  </StackPanel>
</Border>
"@
    $idx = [math]::Min([double]2, $ui.LiveStack.Children.Count)
    $ui.LiveStack.Children.Insert($idx, $card)
    foreach ($n in 'TlLabel', 'TlChips', 'TlCanvas', 'TlLegend') { $ui[$n] = $card.FindName($n) }
    foreach ($c in $ui.TlChips.Children) { $c.Add_Click({ Show-ZenTimeline }) }
    $ui.TlCanvas.Add_SizeChanged({ Show-ZenTimeline })
}

function Show-ZenTimeline {
    if (-not $ui.TlCanvas) { return }
    $pts = $null; $label = ''
    if ($script:Session -and $script:Session.Tl -and $script:Session.Tl.Count -ge 3 -and -not $script:TlPinned) { $pts = @($script:Session.Tl); $label = "Partida en curso: $(if ($script:Session.Game) { $script:Session.Game.Name } else { 'app en primer plano' })" }
    elseif ($script:TlPinned) { $pts = @($script:TlPinned.S.Timeline); $label = "$($script:TlPinned.Name) · $(([datetime]$script:TlPinned.S.Date).ToString('dd/MM HH:mm'))" }
    else {
        $last = @(foreach ($g in @($script:Games)) { foreach ($s in @($g.Sessions)) { if ($s -and $s.Timeline) { @{ Name = $g.Name; S = $s } } } }) | Sort-Object { $_.S.Date } | Select-Object -Last 1
        if ($last) { $pts = @($last.S.Timeline); $label = "Última partida: $($last.Name) · $(([datetime]$last.S.Date).ToString('dd/MM HH:mm'))" }
    }
    $cv = $ui.TlCanvas; $cv.Children.Clear()
    if (-not $pts -or $pts.Count -lt 3) { $ui.TlLabel.Text = 'Sin partidas medidas todavía: juega con MancoLab abierto (como administrador) y aquí verás tu partida.'; $ui.TlLegend.Text = ''; return }
    $ui.TlLabel.Text = $label
    if ($pts.Count -gt 400) { $pts = @(Compress-ZenTimeline $pts 400) }   # dibujar miles de puntos cada pocos segundos es caro
    $w = [math]::Max([double]50, $cv.ActualWidth); $h = [math]::Max([double]50, $cv.ActualHeight)
    $t0 = [double]$pts[0][0]; $t1 = [math]::Max($t0 + 1, [double]$pts[-1][0])
    $mkB = { param([string]$hex, [byte]$a = 255) $col = [Windows.Media.ColorConverter]::ConvertFromString($hex); $col.A = $a; New-Object Windows.Media.SolidColorBrush $col }
    $bottom = $h - 10   # franja inferior para los tirones
    # líneas guía punteadas
    foreach ($f in 0.25, 0.5, 0.75) { $y = $bottom - $f * ($bottom - 6); $gl = New-Object Windows.Shapes.Line; $gl.X1 = 0; $gl.X2 = $w; $gl.Y1 = $y; $gl.Y2 = $y; $gl.Stroke = & $mkB '#FFFFFF' 0x14; $gl.StrokeDashArray = (New-Object Windows.Media.DoubleCollection (, [double[]]@(3, 5))); [void]$cv.Children.Add($gl) }
    # tirones: puntos rojos abajo (no rayas que tapan el gráfico)
    foreach ($p in $pts) { if ($p[8] -gt 0) { $x = ([double]$p[0] - $t0) / ($t1 - $t0) * $w; $d = New-Object Windows.Shapes.Ellipse; $d.Width = 5; $d.Height = 5; $d.Fill = & $mkB '#F43F5E'; [Windows.Controls.Canvas]::SetLeft($d, $x - 2.5); [Windows.Controls.Canvas]::SetTop($d, $h - 6); [void]$cv.Children.Add($d) } }
    $legend = @(); $first = $true
    foreach ($c in $ui.TlChips.Children) {
        if (-not $c.IsChecked) { continue }
        $m = $script:TlMetrics[[string]$c.Tag]
        $vals = @($pts | ForEach-Object { [double]$_[$m.Idx] } | Where-Object { $_ -ge 0 })
        if ($vals.Count -lt 2) { $legend += "$($m.Name): sin dato"; continue }
        $max = $(if ($m.Fixed) { $m.Fixed } else { [math]::Max([double]1, ($vals | Measure-Object -Maximum).Maximum * 1.1) })
        $u = $(switch ([string]$c.Tag) { 'fps' { '' } 'ft' { ' ms' } 'temp' { ' °C' } 'io' { ' MB/s' } default { ' %' } })
        $yOf = { param($v) $bottom - [math]::Min([double]1, $v / $max) * ($bottom - 6) }
        $pc = New-Object Windows.Media.PointCollection
        foreach ($p in $pts) { $v = [double]$p[$m.Idx]; if ($v -lt 0) { continue }; $pc.Add((New-Object Windows.Point ((([double]$p[0] - $t0) / ($t1 - $t0) * $w), (& $yOf $v)))) }
        $col = [Windows.Media.ColorConverter]::ConvertFromString($m.Color)
        if ($first -and $pc.Count -gt 1) {
            # la métrica principal: relleno degradado, brillo, línea de media y escala
            $ap = New-Object Windows.Media.PointCollection; foreach ($q in $pc) { $ap.Add($q) }; $ap.Add((New-Object Windows.Point $pc[$pc.Count - 1].X, $bottom)); $ap.Add((New-Object Windows.Point $pc[0].X, $bottom))
            $area = New-Object Windows.Shapes.Polygon; $area.Points = $ap
            $g = New-Object Windows.Media.LinearGradientBrush; $g.StartPoint = '0,0'; $g.EndPoint = '0,1'; $c1 = $col; $c1.A = 0x66; $c2 = $col; $c2.A = 0; $g.GradientStops.Add((New-Object Windows.Media.GradientStop $c1, 0)); $g.GradientStops.Add((New-Object Windows.Media.GradientStop $c2, 1)); $area.Fill = $g
            [void]$cv.Children.Add($area)
            $avg = ($vals | Measure-Object -Average).Average; $ya = & $yOf $avg
            $al = New-Object Windows.Shapes.Line; $al.X1 = 0; $al.X2 = $w; $al.Y1 = $ya; $al.Y2 = $ya; $al.Stroke = & $mkB $m.Color 0x99; $al.StrokeDashArray = (New-Object Windows.Media.DoubleCollection (, [double[]]@(6, 4))); [void]$cv.Children.Add($al)
            $at = New-Object Windows.Controls.TextBlock; $at.Text = "media $([math]::Round($avg))$u"; $at.FontSize = 10.5; $at.Foreground = & $mkB $m.Color; [Windows.Controls.Canvas]::SetLeft($at, 6); [Windows.Controls.Canvas]::SetTop($at, $ya - 15); [void]$cv.Children.Add($at)
            $mt = New-Object Windows.Controls.TextBlock; $mt.Text = "$([math]::Round($max))$u"; $mt.FontSize = 10; $mt.Foreground = & $mkB '#FFFFFF' 0x66; [Windows.Controls.Canvas]::SetRight($mt, 4); [Windows.Controls.Canvas]::SetTop($mt, 0); [void]$cv.Children.Add($mt)
        }
        $pl = New-Object Windows.Shapes.Polyline; $pl.Points = $pc; $pl.StrokeLineJoin = 'Round'
        $pl.Stroke = New-Object Windows.Media.SolidColorBrush $col
        if ($first) { $pl.StrokeThickness = 2.2; $sh = New-Object Windows.Media.Effects.DropShadowEffect; $sh.Color = $col; $sh.BlurRadius = 12; $sh.ShadowDepth = 0; $sh.Opacity = 0.55; $pl.Effect = $sh }
        else { $pl.StrokeThickness = 1.4; $pl.Opacity = 0.8 }
        [void]$cv.Children.Add($pl); $first = $false
        $st = $vals | Measure-Object -Average -Minimum -Maximum
        $legend += "$($m.Name): mín $([math]::Round($st.Minimum))$u · media $([math]::Round($st.Average))$u · máx $([math]::Round($st.Maximum))$u"
    }
    $dur = [int]($t1 - $t0)
    $ui.TlLegend.Text = "Duración $([int]($dur / 60)) min $($dur % 60) s · " + ($legend -join '   ·   ')
}

# ============================================================================= diagnóstico de partida (Diagnóstico)
function Initialize-ZenDiagSessionCard {
    $card = New-ZenUi @"
<Border Style="{DynamicResource Card}" Margin="0,0,0,12">
  <StackPanel>
    <Grid>
      <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
      $(New-ZenCardHeader 'E7FC' 'Tu última partida' 'Relaciona lo que pasó en la partida (CPU, gráfica, memoria, temperatura, tirones) y explica posibles causas. Son correlaciones, no certezas: cada conclusión indica su confianza.')
      <Button x:Name="BtnDiagSession" Grid.Column="1" Style="{DynamicResource BtnGhost}" Content="Ver la partida" Margin="16,0,0,0" VerticalAlignment="Top"/>
    </Grid>
    <StackPanel x:Name="DiagSessionList"/>
  </StackPanel>
</Border>
"@
    $p = $ui.DiagList.Parent
    $p.Children.Insert($p.Children.IndexOf($ui.DiagList), $card)
    foreach ($n in 'BtnDiagSession', 'DiagSessionList') { $ui[$n] = $card.FindName($n) }
    $script:DiagSessionCard = $card
    Add-ZenClick $ui.BtnDiagSession { $l = Get-ZenLastSession; if ($l) { Show-ZenSessionDetail $l.Name $l.S } }
}

function Get-ZenLastSession {
    @(foreach ($g in @($script:Games)) { foreach ($s in @($g.Sessions)) { if ($s -and $s.Date) { @{ Name = $g.Name; S = $s } } } }) | Sort-Object { $_.S.Date } | Select-Object -Last 1
}

function Update-ZenDiagSessionCard {
    if (-not $ui.DiagSessionList) { return }
    $ui.DiagSessionList.Children.Clear()
    $l = Get-ZenLastSession
    if (-not $l) { $script:DiagSessionCard.Visibility = 'Collapsed'; return }
    $script:DiagSessionCard.Visibility = 'Visible'
    [void]$ui.DiagSessionList.Children.Add((New-ZenUi "<TextBlock Text=`"$(X "$($l.Name) · $(([datetime]$l.S.Date).ToString('dd/MM HH:mm')) · $([int]$l.S.Minutes) min · $([int]$l.S.Avg) FPS de media")`" FontSize=`"11.5`" Foreground=`"{DynamicResource Text2Brush}`" Margin=`"0,0,0,4`"/>"))
    foreach ($f in @(Get-ZenSessionDiagnosis $l.S)) { [void]$ui.DiagSessionList.Children.Add((New-ZenFindingRow $f.Sev $f.Title "$($f.Meaning) $($f.Rec)" "Evidencia: $($f.Evidence) · confianza $($f.Conf)")) }
}

# ============================================================================= Inicio: recomendaciones y última partida
function Get-ZenRecommendations {
    $out = @()
    foreach ($d in @($script:Diagnostics | Where-Object { $_.Severity -in 'error', 'warn' } | Select-Object -First 3)) { $out += @{ Sev = $d.Severity; Title = $d.Title; Sub = $(if ($d.FixLabel) { "$($d.FixLabel) · Diagnóstico" } else { 'Diagnóstico' }); Act = 'diag'; Diag = $d } }
    $l = Get-ZenLastSession
    if ($l) { foreach ($f in @(Get-ZenSessionDiagnosis $l.S | Where-Object { $_.Sev -eq 'warn' } | Select-Object -First 1)) { $out += @{ Sev = 'warn'; Title = "$($l.Name): $($f.Title)"; Sub = "Tu última partida · confianza $($f.Conf)"; Act = 'page'; Page = 'diag' } } }
    if ($script:Inventory -and $script:TweakStates.Count) {
        # 2.10: el plan evalúa los ~50 ajustes (~200 ms); se recalcula solo si cambian los estados, el equipo o los juegos
        $sb = New-Object Text.StringBuilder
        [void]$sb.Append([Runtime.CompilerServices.RuntimeHelpers]::GetHashCode($script:Inventory)).Append('|').Append(@($script:Games).Count)
        foreach ($t in $script:ZenTweaks) { [void]$sb.Append('|').Append($script:TweakStates[$t.Id]) }
        $key = $sb.ToString()
        if ($script:RecPlanKey -ne $key) { $script:RecPlanN = @((Get-ZenSmartPlan $script:Inventory $script:TweakStates $script:Games).Items | Where-Object { $_.Use }).Count; $script:RecPlanKey = $key }
        $n = $script:RecPlanN
        if ($n) { $out += @{ Sev = 'info'; Title = "$n ajuste(s) con evidencia que le convienen a tu PC"; Sub = 'Optimizar según tu PC'; Act = 'optimize' } }
    }
    if (-not $script:Settings.NetLast) { $out += @{ Sev = 'info'; Title = 'Analiza tu conexión para juegos'; Sub = 'Red · router, internet y bufferbloat'; Act = 'page'; Page = 'network' } }
    if (@(Get-ZenLabResults).Count -eq 0 -and @($script:Games).Count) { $out += @{ Sev = 'info'; Title = '¿Un ajuste te sirve de verdad? Pruébalo'; Sub = 'Laboratorio A-B-A-B'; Act = 'page'; Page = 'lab' } }
    return @($out | Select-Object -First 5)
}

function Update-ZenRecsWidget {
    $r = $script:W['recs']; if (-not $r) { return }
    $recs = @(Get-ZenRecommendations)
    # 2.10: solo se redibuja si cambió alguna recomendación
    $sig = ($recs | ForEach-Object { "$($_.Sev)|$($_.Title)|$($_.Sub)|$($_.Act)" }) -join '¦'
    if ($r.Sig -eq $sig -and $r.List.Children.Count) { return }
    $r.Sig = $sig
    $r.List.Children.Clear()
    $bad = @($recs | Where-Object { $_.Sev -in 'error', 'warn' }).Count
    $needOpt = [bool]@($recs | Where-Object { $_.Act -eq 'optimize' })
    if ($bad -eq 0 -and -not $needOpt) {
        [void]$r.List.Children.Add((New-ZenUi '<TextBlock Text="Tu PC no necesita cambios ahora. Juega con MancoLab abierto: si algo empeora, aparecerá aquí." FontSize="12" Foreground="{DynamicResource Text2Brush}" TextWrapping="Wrap" Margin="0,4,0,8"/>'))
    }
    $i = 0
    foreach ($it in $recs) {
        $s = $script:SevIcon[$it.Sev]
        $el = New-ZenUi @"
<Button Style="{DynamicResource BtnGhost}" HorizontalContentAlignment="Stretch" Padding="0,7" Margin="0">
  <Grid>
    <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
    <Border Width="30" Height="30" CornerRadius="8" Background="{DynamicResource ChipBrush}" BorderBrush="{DynamicResource LineBrush}" BorderThickness="1" VerticalAlignment="Top"><TextBlock Text="&#x$($s[0]);" FontFamily="{DynamicResource IconFont}" FontSize="12" Foreground="{DynamicResource $($s[1])}" HorizontalAlignment="Center" VerticalAlignment="Center"/></Border>
    <StackPanel Grid.Column="1" Margin="10,0,0,0">
      <TextBlock Text="$(X $it.Title)" FontSize="12.5" Foreground="{DynamicResource TextBrush}" TextTrimming="CharacterEllipsis"/>
      <TextBlock Text="$(X $it.Sub)" FontSize="11" Foreground="{DynamicResource Text3Brush}" TextTrimming="CharacterEllipsis"/>
    </StackPanel>
  </Grid>
</Button>
"@
        $el.Tag = $it
        Add-ZenClick $el { param($b) $x = $b.Tag; switch ($x.Act) { 'diag' { if ($x.Diag.FixType) { Invoke-ZenDiagFix $x.Diag } else { Show-ZenPage 'diag' } } 'optimize' { Start-ZenOptimize } default { Show-ZenPage $x.Page } } }
        [void]$r.List.Children.Add($el)
        $i++
    }
    $r.Foot.Text = $(if ($bad) { "$bad cosa(s) para revisar" } else { 'Nada urgente' })
    Set-ZenRes $r.Dot ([Windows.Shapes.Shape]::FillProperty) $(if ($bad) { 'WarnBrush' } else { 'OkBrush' })
}

function Update-ZenLastGameWidget {
    $r = $script:W['lastgame']; if (-not $r) { return }
    $r.List.Children.Clear()
    $l = Get-ZenLastSession
    if (-not $l) { [void]$r.List.Children.Add((New-ZenUi '<TextBlock Text="Juega una partida con MancoLab abierto (como administrador) y aquí verás cómo fue: FPS, tirones y qué la limitó." FontSize="12" Foreground="{DynamicResource Text2Brush}" TextWrapping="Wrap"/>')); $r.Foot.Text = 'Sin partidas'; return }
    $s = $l.S
    [void]$r.List.Children.Add((New-ZenUi @"
<StackPanel>
  <TextBlock Text="$(X $l.Name)" FontSize="13.5" FontWeight="SemiBold"/>
  <TextBlock Text="$(X "$(([datetime]$s.Date).ToString('dd/MM HH:mm')) · $([int]$s.Minutes) min")" FontSize="11" Foreground="{DynamicResource Text3Brush}"/>
  <UniformGrid Columns="3" Margin="0,10,0,6">
    <StackPanel><TextBlock Text="$([int]$s.Avg)" FontSize="20"/><TextBlock Text="FPS medio" FontSize="10.5" Foreground="{DynamicResource Text3Brush}"/></StackPanel>
    <StackPanel><TextBlock Text="$([int]$s.Low1)" FontSize="20"/><TextBlock Text="1 % bajos" FontSize="10.5" Foreground="{DynamicResource Text3Brush}"/></StackPanel>
    <StackPanel><TextBlock Text="$(if ($null -ne $s.Stutters) { [int]$s.Stutters } else { '—' })" FontSize="20"/><TextBlock Text="tirones" FontSize="10.5" Foreground="{DynamicResource Text3Brush}"/></StackPanel>
  </UniformGrid>
</StackPanel>
"@))
    $f = @(Get-ZenSessionDiagnosis $s | Select-Object -First 1)
    if ($f.Count) { [void]$r.List.Children.Add((New-ZenUi "<TextBlock Text=`"$(X "$($f[0].Title) (confianza $($f[0].Conf))")`" FontSize=`"12`" Foreground=`"{DynamicResource $(if ($f[0].Sev -eq 'ok') { 'OkBrush' } else { 'WarnBrush' })}`" TextWrapping=`"Wrap`"/>")) }
    $r.Foot.Text = 'Medido en tu PC'
}

# ============================================================================= Hardware: drivers
# Periféricos: monitores (frecuencia actual frente a la máxima), mouse, teclado, audio y USB
function Start-ZenPeripheralCard {
    if ($script:PeriphJob) { return }
    $script:PeriphJob = $true
    Start-ZenJob -Quiet -Label 'Periféricos' -Work { Get-ZenPeripherals } -OnDone {
        param($r)
        $script:PeriphJob = $false
        if (-not $ui.HwRight -or -not $r) { return }
        if ($script:PeriphCard) { [void]$script:PeriphCard.Parent.Children.Remove($script:PeriphCard) }
        $card = New-ZenUi @"
<Border Style="{DynamicResource Card}" Margin="0,0,0,14">
  <StackPanel>
    $(New-ZenCardHeader 'E7FC' 'Periféricos' 'Monitores, mouse, teclado, audio y USB. Solo lectura: MancoLab no cambia nada aquí.')
    <StackPanel x:Name="PerList"/>
  </StackPanel>
</Border>
"@
        $pl = $card.FindName('PerList')
        foreach ($d in @($script:Inventory.Displays)) {
            if (-not $d) { continue }
            $low = ([int]$d.MaxHz -gt [int]$d.Hz + 5)
            [void]$pl.Children.Add((New-ZenFindingRow $(if ($low) { 'warn' } else { 'ok' }) "Monitor: $($d.Monitor)" $(if ($low) { "Está a $($d.Hz) Hz pero admite $($d.MaxHz) Hz: estás viendo menos imágenes de las que puede mostrar. Súbelo en Utilidades → Pantallas." } else { "$($d.Width)×$($d.Height) a $($d.Hz) Hz (su máximo)." })))
        }
        if ($r.Ok) {
            [void]$pl.Children.Add((New-ZenFindingRow 'info' "Mouse: $(@($r.Mice).Count) detectado(s)" 'Windows no dice su frecuencia de sondeo: mídela moviendo el mouse en Utilidades → Prueba del mouse.'))
            [void]$pl.Children.Add((New-ZenFindingRow 'ok' "Teclado: $(@($r.Keyboards).Count) dispositivo(s)" 'Un mismo teclado puede aparecer varias veces (teclas multimedia, macros).'))
            [void]$pl.Children.Add((New-ZenFindingRow 'ok' "Audio: $(@($r.Audio).Count) dispositivo(s)$(if ($r.AudioVirtual) { " + $($r.AudioVirtual) virtuales" })" $((@($r.Audio) | Select-Object -First 4) -join ' · ')))
            [void]$pl.Children.Add((New-ZenFindingRow 'ok' "USB: $($r.Usb) dispositivos conectados" 'Incluye hubs y dispositivos internos de la placa.'))
            if (@($r.Problems).Count) { [void]$pl.Children.Add((New-ZenFindingRow 'error' 'Periféricos con problemas' ((@($r.Problems) | Select-Object -First 5) -join ' · '))) }
        } else { [void]$pl.Children.Add((New-ZenFindingRow 'info' 'No se pudo leer la lista de dispositivos' 'Windows no respondió a tiempo. Vuelve a abrir Hardware.')) }
        $script:PeriphCard = $card
        [void]$ui.HwRight.Children.Add($card)
    }
}

function Start-ZenDriverCard {
    if ($script:DriverJob) { return }
    $script:DriverJob = $true
    Start-ZenJob -Quiet -Label 'Drivers' -Work { Get-ZenDriverList } -OnDone {
        param($r)
        $script:DriverJob = $false
        $list = @($r | Where-Object { $_ })
        if (-not $ui.HwRight -or $list.Count -eq 0) { return }
        if ($script:DriverCard) { [void]$script:DriverCard.Parent.Children.Remove($script:DriverCard) }
        $card = New-ZenUi @"
<Border Style="{DynamicResource Card}" Margin="0,0,0,14">
  <StackPanel>
    $(New-ZenCardHeader 'E964' 'Drivers' 'Versión y fecha de los drivers que más influyen en juegos. MancoLab no instala drivers: descárgalos siempre de la web del fabricante.')
    <StackPanel x:Name="DrvList"/>
  </StackPanel>
</Border>
"@
        $dl = $card.FindName('DrvList')
        foreach ($d in $list) {
            $old = ($d.AgeDays -and $d.AgeDays -gt 400)
            $sub = $(if ($d.Error -and $d.Code -eq 28) { "Sin driver instalado. Suele ser un driver del chipset de la placa: descárgalo de la web del fabricante de tu placa base (sección Soporte → Drivers)." } elseif ($d.Error) { "Dispositivo con error: $($d.Version). Revísalo en el Administrador de dispositivos." } else { "$($d.Version)$(if ($d.Maker) { " · $($d.Maker)" })$(if ($d.Date) { " · $($d.Date)" })$(if ($old) { ' · tiene más de un año: busca uno más nuevo en la web del fabricante' })" })
            [void]$dl.Children.Add((New-ZenFindingRow $(if ($d.Error) { 'error' } elseif ($old) { 'info' } else { 'ok' }) "$($d.Kind): $($d.Name)" $sub))
        }
        [void]$ui.HwRight.Children.Add($card)
        $script:DriverCard = $card
    }
}

# ============================================================================= Mantenimiento: estado de Windows
function Initialize-ZenWinStatusCard {
    $card = New-ZenUi @"
<Border Style="{DynamicResource Card}" Margin="0,0,0,14">
  <StackPanel>
    $(New-ZenCardHeader 'E83D' 'Estado de Windows' 'Seguridad, actualizaciones e integridad. Solo lectura: los cambios se hacen desde Windows.')
    <StackPanel x:Name="WinStList"/>
    <WrapPanel Margin="0,8,0,0">
      <Button x:Name="BtnWinSec" Style="{DynamicResource BtnSecondary}" Content="Seguridad de Windows" Margin="0,0,8,0"/>
      <Button x:Name="BtnWinUpd" Style="{DynamicResource BtnSecondary}" Content="Windows Update"/>
    </WrapPanel>
  </StackPanel>
</Border>
"@
    $ui.ToolsColR.Children.Insert(0, $card)
    foreach ($n in 'WinStList', 'BtnWinSec', 'BtnWinUpd') { $ui[$n] = $card.FindName($n) }
    Add-ZenClick $ui.BtnWinSec { Start-Process 'windowsdefender:' }
    Add-ZenClick $ui.BtnWinUpd { Start-Process 'ms-settings:windowsupdate' }
}

function Update-ZenWinStatus {
    if (-not $ui.WinStList -or $script:WinStJob) { return }
    if ($script:WinStAt -and ((Get-Date) - $script:WinStAt).TotalMinutes -lt 5) { return }
    $script:WinStJob = $true
    Start-ZenJob -Quiet -Label 'Estado de Windows' -Work { Get-ZenWindowsStatus } -OnDone {
        param($r)
        $script:WinStJob = $false; $script:WinStAt = Get-Date
        if (-not $r) { return }
        $l = $ui.WinStList; $l.Children.Clear()
        if ($r.Os) { [void]$l.Children.Add((New-ZenFindingRow 'info' $r.Os $(if ($r.Win11) { 'Windows 11: todas las funciones de MancoLab disponibles.' } else { 'Windows 10: algunas opciones (temporizador global, Recall) no aplican.' }))) }
        if ($r.Defender) { [void]$l.Children.Add((New-ZenFindingRow $(if ($r.Defender.Rtp) { 'ok' } else { 'warn' }) "Microsoft Defender: protección en tiempo real $(if ($r.Defender.Rtp) { 'activa' } else { 'desactivada' })" "Firmas de hace $($r.Defender.SigAge) día(s)$(if ($r.Defender.Tamper) { ' · protección contra alteraciones activa' }).")) }
        else { [void]$l.Children.Add((New-ZenFindingRow 'info' 'Microsoft Defender no informa su estado' 'Puede que uses otro antivirus (Diagnóstico te avisa si hay dos a la vez).')) }
        $fw = @($r.Firewall); if ($fw.Count) { $off = @($fw | Where-Object { -not $_.On }); [void]$l.Children.Add((New-ZenFindingRow $(if ($off.Count) { 'warn' } else { 'ok' }) "Firewall: $(if ($off.Count) { "desactivado en $(@($off | ForEach-Object { $_.Name }) -join ', ')" } else { 'activo en todas las redes' })" 'Mejor dejarlo activo: no afecta a los FPS.')) }
        if ($r.LastUpdate) { [void]$l.Children.Add((New-ZenFindingRow $(if ($r.UpdateAge -gt 60) { 'warn' } else { 'ok' }) "Última actualización instalada: $($r.LastUpdate)" $(if ($r.UpdateAge -gt 60) { 'Hace más de 2 meses: revisa Windows Update.' } else { 'Windows está al día.' }))) }
        if ($r.RebootPending) { [void]$l.Children.Add((New-ZenFindingRow 'warn' 'Reinicio pendiente' 'Windows terminó de instalar algo y necesita reiniciar. Hazlo antes de jugar.')) }
    }
}

# ============================================================================= informe completo
function Get-ZenReportExtraHtml {
    function ConvertTo-ZenHtmlText([object]$s) { [System.Net.WebUtility]::HtmlEncode([string]$s) }
    $sb = New-Object Text.StringBuilder
    $tag = { param($t) "<span class='tag'>$t</span>" }
    # recomendaciones
    [void]$sb.Append("<h2 class='sec'>Recomendaciones $(& $tag 'Recomendación')</h2>")
    $recs = @(Get-ZenRecommendations)
    if ($recs.Count) { foreach ($x in $recs) { [void]$sb.Append("<div class='diag $(ConvertTo-ZenHtmlText $x.Sev)'>$(ConvertTo-ZenHtmlText $x.Title)<br><span>$(ConvertTo-ZenHtmlText $x.Sub)</span></div>") } } else { [void]$sb.Append("<div class='diag ok'>Tu PC no necesita cambios ahora.</div>") }
    # sesiones
    [void]$sb.Append("<h2 class='sec'>Partidas medidas $(& $tag 'Medido')</h2><table class='t'><tr><th>Juego</th><th>Fecha</th><th>Min</th><th>FPS medio</th><th>1 % bajos</th><th>Tirones</th><th>Conclusión</th></tr>")
    $ss = @(foreach ($g in @($script:Games)) { foreach ($s in @($g.Sessions)) { if ($s -and $s.Date) { @{ N = $g.Name; S = $s } } } }) | Sort-Object { $_.S.Date } -Descending | Select-Object -First 12
    foreach ($x in $ss) { $f = @(Get-ZenSessionDiagnosis $x.S | Select-Object -First 1); [void]$sb.Append("<tr><td>$(ConvertTo-ZenHtmlText $x.N)</td><td>$(ConvertTo-ZenHtmlText (([datetime]$x.S.Date).ToString('dd/MM HH:mm')))</td><td>$([int]$x.S.Minutes)</td><td>$([int]$x.S.Avg)</td><td>$([int]$x.S.Low1)</td><td>$(if ($null -ne $x.S.Stutters) { [int]$x.S.Stutters } else { '—' })</td><td>$(if ($f.Count) { ConvertTo-ZenHtmlText "$($f[0].Title) (confianza $($f[0].Conf))" })</td></tr>") }
    if (-not $ss) { [void]$sb.Append("<tr><td colspan='7'>Sin partidas medidas.</td></tr>") }
    [void]$sb.Append('</table>')
    # laboratorio
    [void]$sb.Append("<h2 class='sec'>Laboratorio $(& $tag 'Medido')</h2>")
    $lab = @(Get-ZenLabResults | Sort-Object { $_.Date } -Descending | Select-Object -First 15)
    if ($lab.Count) { foreach ($x in $lab) { [void]$sb.Append("<div class='diag info'><b>$(ConvertTo-ZenHtmlText $x.TweakName)</b> en $(ConvertTo-ZenHtmlText $x.Game): $(ConvertTo-ZenHtmlText $x.Verdict.Title)<br><span>$(ConvertTo-ZenHtmlText $x.Verdict.Text)</span></div>") } } else { [void]$sb.Append("<div class='diag info'>Sin pruebas todavía.</div>") }
    # red
    $n = $script:Settings.NetLast
    [void]$sb.Append("<h2 class='sec'>Conexión $(& $tag 'Medido')</h2>")
    if ($n) { [void]$sb.Append("<div class='diag info'>Router $(ConvertTo-ZenHtmlText $n.Router.Avg) ms · internet $(ConvertTo-ZenHtmlText $n.Internet.Avg) ms (variación $(ConvertTo-ZenHtmlText $n.Internet.Jitter) ms, pérdida $(ConvertTo-ZenHtmlText $n.Internet.Loss) %) · bufferbloat $(if ($n.BloatValid) { ConvertTo-ZenHtmlText "$($n.Bloat) (+$($n.BloatMs) ms)" } else { 'no medido' }) · $(ConvertTo-ZenHtmlText (([datetime]$n.Date).ToString('dd/MM HH:mm')))</div>"); foreach ($f in @($n.Findings)) { [void]$sb.Append("<div class='diag $(ConvertTo-ZenHtmlText $f.Sev)'>$(ConvertTo-ZenHtmlText $f.Title)<br><span>$(ConvertTo-ZenHtmlText $f.Text)</span></div>") } } else { [void]$sb.Append("<div class='diag info'>Sin análisis de red todavía.</div>") }
    # ajustes aplicados con evidencia
    [void]$sb.Append("<h2 class='sec'>Ajustes aplicados</h2><table class='t'><tr><th>Ajuste</th><th>Evidencia</th><th>Aplicado</th></tr>")
    $b = Read-ZenBackup
    foreach ($id in @($b.tweaks.Keys | Where-Object { $b.tweaks[$_].applied } | Sort-Object)) { $t = Get-ZenTweak $id; if (-not $t) { continue }; [void]$sb.Append("<tr><td>$(ConvertTo-ZenHtmlText $t.Name)</td><td>$(ConvertTo-ZenHtmlText (Get-ZenEvidence $id).Label)</td><td>$(ConvertTo-ZenHtmlText $b.tweaks[$id].date)</td></tr>") }
    [void]$sb.Append('</table>')
    # historial
    [void]$sb.Append("<h2 class='sec'>Últimos cambios</h2>")
    foreach ($c in @(Get-ZenChanges | Sort-Object { $_.Date } -Descending | Select-Object -First 25)) { [void]$sb.Append("<div class='row'><span>$(ConvertTo-ZenHtmlText (([datetime]$c.Date).ToString('dd/MM HH:mm')))</span> $(ConvertTo-ZenHtmlText $c.Text)</div>") }
    [void]$sb.Append("<p class='foot'>«Medido» = datos de este PC. Las estimaciones (Estimador de FPS) no se incluyen como datos medidos. Las recomendaciones se basan en el diagnóstico y en la evidencia de cada ajuste.</p>")
    return $sb.ToString()
}

# ============================================================================= arranque
function Initialize-ZenPlatform {
    foreach ($f in 'Initialize-ZenDesign', 'Initialize-ZenMotion', 'Initialize-ZenNetCard', 'Initialize-ZenTimelineCard', 'Initialize-ZenDiagSessionCard', 'Initialize-ZenWinStatusCard') {
        try { & $f } catch { Write-ZenLog "$f : $($_.Exception.Message)" 'warn' }
    }
}
