# =============================================================================
#  MancoLab - Interfaz: juegos, perfiles, detección automática, sesiones con
#  FPS, cuello de botella, overlay en el juego, Modo Boost y procesos
# =============================================================================

# ============================================================================= tarjetas de juego
function New-ZenGameCard($g, [switch]$Compact) {
    $last = @($g.Sessions) | Select-Object -Last 1
    $hz = $(if ($script:Inventory) { [int](@($script:Inventory.Displays) | Select-Object -First 1).Hz } else { 0 })   # sin dato: no se inventa una frecuencia
    $avg = $(if ($last) { [int]$last.Avg } else { 0 })
    $pct = $(if ($avg -and $hz -gt 0) { [math]::Min(100, [math]::Round($avg / $hz * 100)) } else { 0 })
    $status = $(if ($last) { "$avg FPS medios · 1 % bajos $([int]$last.Low1)" } else { 'Sin partidas medidas' })
    $when = $(if ($last) { ([datetime]$last.Date).ToString('dd MMM', [Globalization.CultureInfo]'es-ES') } else { $g.Source })
    $idx = [array]::IndexOf(@($script:Games), $g)
    $exists = Test-Path -LiteralPath $g.Path
    $el = New-ZenUi @"
<Border Style="{DynamicResource Card}" Margin="6" Padding="16">
  <StackPanel>
    <Grid>
      <Grid Width="64" Height="48" HorizontalAlignment="Left">
        <Border Width="26" Height="10" CornerRadius="4,4,0,0" Background="{DynamicResource IconTileBrush}" BorderBrush="{DynamicResource LineBrush}" BorderThickness="1,1,1,0" HorizontalAlignment="Left" VerticalAlignment="Top"/>
        <Border Height="41" CornerRadius="3,8,8,8" Background="{DynamicResource IconTileBrush}" BorderBrush="{DynamicResource LineHiBrush}" BorderThickness="1" VerticalAlignment="Bottom">
          <Border.Effect><DropShadowEffect Color="#000000" BlurRadius="10" ShadowDepth="2" Direction="270" Opacity="0.3"/></Border.Effect>
          <Grid><TextBlock x:Name="Fallback" Text="&#xE7FC;" Style="{DynamicResource Icon}" FontSize="15"/><Image x:Name="Img" Width="24" Height="24"/></Grid>
        </Border>
      </Grid>
      <Border Style="{DynamicResource Badge}" HorizontalAlignment="Right" VerticalAlignment="Top"><TextBlock Text="$(X $g.Source)" FontSize="10.5" Foreground="{DynamicResource Text2Brush}"/></Border>
    </Grid>
    <TextBlock Text="$(X $g.Name)" FontFamily="{DynamicResource DisplayFont}" FontSize="16" Margin="0,14,0,3" TextTrimming="CharacterEllipsis" Foreground="{DynamicResource TextBrush}"/>
    <TextBlock Text="$(X $status)" FontSize="12" Foreground="{DynamicResource Text2Brush}" TextTrimming="CharacterEllipsis"/>
    <Grid Margin="0,14,0,6">
      <StackPanel Orientation="Horizontal"><Ellipse Width="5" Height="5" Fill="{DynamicResource $(if ($exists) { 'OkBrush' } else { 'ErrBrush' })}" VerticalAlignment="Center" Margin="0,0,6,0"/><TextBlock Text="$(if ($exists) { 'Perfil activo' } else { 'No encontrado' })" FontSize="11" Foreground="{DynamicResource Text3Brush}"/><TextBlock Text="$(if ($avg -and $hz -gt 0) { "  ·  $pct % de $hz Hz" })" FontSize="11" Foreground="{DynamicResource Text3Brush}"/></StackPanel>
      <TextBlock Text="$(X $when)" FontSize="11" Foreground="{DynamicResource Text3Brush}" HorizontalAlignment="Right"/>
    </Grid>
    <ProgressBar Style="{DynamicResource Bar}" Maximum="100" Value="$pct" Height="3"/>
    <Grid Margin="0,14,0,0">
      <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
      <Button x:Name="Play" Style="{DynamicResource BtnSecondary}" HorizontalAlignment="Stretch" Tag="$idx"><StackPanel Orientation="Horizontal"><TextBlock Text="Jugar"/><TextBlock Text="&#xE8A7;" FontFamily="{DynamicResource IconFont}" FontSize="10" Margin="8,0,0,0" VerticalAlignment="Center"/></StackPanel></Button>
      <Button x:Name="Prof" Grid.Column="1" Style="{DynamicResource BtnSquare}" Content="&#xE713;" Margin="6,0,0,0" Tag="$idx" ToolTip="Perfil y ajustes del juego"/>
    </Grid>
  </StackPanel>
</Border>
"@
    $img = Get-ZenIcon $g.Path
    if ($img) { $el.FindName('Img').Source = $img; $el.FindName('Fallback').Visibility = 'Collapsed' }
    Add-ZenClick $el.FindName('Play') { param($s) Start-ZenGame $script:Games[[int]$s.Tag] }
    Add-ZenClick $el.FindName('Prof') { param($s) Open-ZenGameSheet $script:Games[[int]$s.Tag] }
    return $el
}

function Show-ZenGames {
    Initialize-ZenBoostCard
    Initialize-ZenGameModeCard
    $ui.GamesHost.Children.Clear()
    $list = @($script:Games)
    $ui.GamesCount.Text = [string]$list.Count
    $ui.NavGamesCount.Text = [string]$list.Count
    $ui.GamesEmpty.Visibility = $(if ($list.Count) { 'Collapsed' } else { 'Visible' })
    $w = $ui.PageGames.ActualWidth - 56 + 12
    if ($w -lt 400) { $w = 1000 }
    $cols = $(if ($w -gt 1350) { 4 } else { 3 })
    $cw = [math]::Floor($w / $cols) - 0.5
    foreach ($g in ($list | Sort-Object { $_.Name })) { $c = New-ZenGameCard $g; $c.Width = $cw - 12; [void]$ui.GamesHost.Children.Add($c) }
    Start-ZenStagger $ui.GamesHost 12
    Update-ZenGamesWidget
}

function Save-ZenGamesUi { Save-ZenGames $script:Games; $ui.NavGamesCount.Text = [string]@($script:Games).Count }

function Start-ZenGameScan {
    $ui.BtnScanGames.IsEnabled = $false
    Start-ZenJob -Label 'Buscando juegos instalados' -Work { Find-ZenInstalledGames } -OnDone {
        param($r, $err)
        $ui.BtnScanGames.IsEnabled = $true
        $found = @($r | Where-Object { $_ })
        $new = @($found | Where-Object { $p = $_.Path; -not (@($script:Games) | Where-Object { $_.Path -eq $p }) })
        if ($new.Count -eq 0) { Show-ZenToast $(if ($found.Count) { "Ya tienes todos tus juegos ($($found.Count)) en la lista." } else { 'No encontré juegos instalados en los launchers conocidos.' }) 'info'; return }
        $items = @($new | ForEach-Object { @{ Text = $_.Name; Sub = "$($_.Source) · $($_.Path)"; Checked = $true; Value = $_ } })
        Show-ZenDialog -Title "Encontré $($new.Count) juego(s)" -Text 'Se añadirán con un perfil optimizado: prioridad alta de CPU y GPU de alto rendimiento. Puedes cambiarlo después en cada juego.' -Ok 'Añadir seleccionados' -Kind 'ok' -Items $items -OnOk {
            param($c)
            $n = 0
            foreach ($g in @($c.Selected)) {
                $g = ConvertTo-ZenGame $g
                try { Set-ZenGameFlag $g.Path 'GpuHigh' $true } catch { }
                if ($script:IsAdmin) { try { Set-ZenGameFlag $g.Path 'HighPriority' $true } catch { } }
                $script:Games = @($script:Games) + @($g); $n++
            }
            Save-ZenGamesUi; Show-ZenGames
            Show-ZenToast "$n juego(s) añadidos con perfil optimizado" 'ok'
        }
    }
}

function Add-ZenGameManual {
    $dlg = New-Object Microsoft.Win32.OpenFileDialog
    $dlg.Title = 'Selecciona el ejecutable del juego'; $dlg.Filter = 'Ejecutables (*.exe)|*.exe'
    if (-not $dlg.ShowDialog($window)) { return }
    $path = $dlg.FileName
    if (@($script:Games | Where-Object { $_.Path -eq $path }).Count) { Show-ZenToast 'Ese juego ya está en la lista.' 'info'; return }
    $name = [IO.Path]::GetFileNameWithoutExtension($path)
    try { $vi = (Get-Item -LiteralPath $path).VersionInfo; if ($vi.ProductName -and $vi.ProductName.Trim().Length -gt 1) { $name = $vi.ProductName.Trim() } } catch { }
    $g = New-ZenGameRecord $name $path 'Manual'
    try { Set-ZenGameFlag $path 'GpuHigh' $true } catch { }
    if ($script:IsAdmin) { try { Set-ZenGameFlag $path 'HighPriority' $true } catch { } }
    $script:Games = @($script:Games) + @($g)
    Save-ZenGamesUi; Show-ZenGames
    Show-ZenToast "$name añadido" 'ok'
}

function Start-ZenGame($g) {
    if (-not $g) { return }
    if (-not (Test-Path -LiteralPath $g.Path) -and -not $g.Launch) { Show-ZenToast 'No se encuentra el juego. ¿Se movió o desinstaló?' 'error'; return }
    try {
        if ($g.Launch) {
            if ($g.Launch -match '^[a-z\-]+://') { Start-Process $g.Launch }
            else { $p = Split-ZenCommand $g.Launch; Start-Process -FilePath $p[0] -ArgumentList $p[1] }
        } else { Start-Process -FilePath $g.Path -WorkingDirectory ([IO.Path]::GetDirectoryName($g.Path)) }
        Write-ZenLog "Juego iniciado: $($g.Name)" 'ok'
        Show-ZenToast "Iniciando $($g.Name)… MancoLab aplicará su perfil al detectarlo." 'ok'
    } catch { Show-ZenToast "No se pudo iniciar: $($_.Exception.Message)" 'error' }
}

# ============================================================================= ficha del juego
function Open-ZenGameSheet($g) {
    $script:SheetGame = $g
    $script:SheetLoading = $true
    $ui.GsName.Text = $g.Name
    $ui.GsSource.Text = "$($g.Source) · proceso: $($g.Process).exe"
    $ui.GsPath.Text = $g.Path
    $ui.GsIcon.Source = Get-ZenIcon $g.Path
    $f = Get-ZenGameFlags $g.Path
    $ui.GsHigh.IsChecked = $f.HighPriority; $ui.GsGpu.IsChecked = $f.GpuHigh; $ui.GsFso.IsChecked = $f.NoFso
    $ui.GsBoost.IsChecked = [bool]$g.Profile.Boost; $ui.GsCloseApps.IsChecked = [bool]$g.Profile.CloseApps; $ui.GsOverlay.IsChecked = [bool]$g.Profile.Overlay
    $ui.GsHigh.IsEnabled = $script:IsAdmin
    $ui.GsTips.Children.Clear()
    $key = Get-ZenGameTipsKey (Remove-ZenAccents "$($g.Name) $($g.Process)")
    $info = Get-ZenGameInfo $key
    [void]$ui.GsTips.Children.Add((New-ZenUi @"
<Border Style="{DynamicResource Inset}" Padding="12,9" Margin="0,0,0,6">
  <StackPanel>
    <Grid><Grid.ColumnDefinitions><ColumnDefinition Width="18"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions><TextBlock Text="&#xE713;" FontFamily="{DynamicResource IconFont}" FontSize="11" Foreground="{DynamicResource AccentBrush}" Margin="0,2,0,0"/><TextBlock Grid.Column="1" Text="Dónde: $(X $info.Where)" FontSize="11.5" TextWrapping="Wrap" Foreground="{DynamicResource Text2Brush}"/></Grid>
    <TextBlock Text="$(if ($key) { "Guía específica para $(X $script:ZenGameTips[$key].Name) · revisada en $($info.Rev)" } else { 'Guía general (este juego no tiene guía propia todavía)' })" FontSize="10.5" Foreground="{DynamicResource Text3Brush}" Margin="18,3,0,0"/>
  </StackPanel>
</Border>
"@))
    foreach ($n in @($info.Notes)) {
        if (-not $n) { continue }
        [void]$ui.GsTips.Children.Add((New-ZenUi "<Grid Margin=`"0,4,0,2`"><Grid.ColumnDefinitions><ColumnDefinition Width=`"18`"/><ColumnDefinition Width=`"*`"/></Grid.ColumnDefinitions><TextBlock Text=`"&#xE946;`" FontFamily=`"{DynamicResource IconFont}`" FontSize=`"11`" Foreground=`"{DynamicResource WarnBrush}`" Margin=`"0,2,0,0`"/><TextBlock Grid.Column=`"1`" Text=`"$(X $n)`" FontSize=`"11.5`" TextWrapping=`"Wrap`" Foreground=`"{DynamicResource Text2Brush}`"/></Grid>"))
    }
    $lastSec = $null
    foreach ($t in Get-ZenGameTips $key $script:Inventory) {
        if ($t.Section -and $t.Section -ne $lastSec) {
            $lastSec = $t.Section
            [void]$ui.GsTips.Children.Add((New-ZenUi "<TextBlock Text=`"$(X $t.Section.ToUpper())`" FontSize=`"10.5`" FontWeight=`"SemiBold`" Foreground=`"{DynamicResource Text3Brush}`" Margin=`"0,14,0,2`"/>"))
        }
        [void]$ui.GsTips.Children.Add((New-ZenUi @"
<Border BorderBrush="{DynamicResource LineBrush}" BorderThickness="0,0,0,1" Padding="0,8">
  <StackPanel>
    <Grid><TextBlock Text="$(X $t.Setting)" FontSize="12.5" Margin="0,0,120,0" TextWrapping="Wrap"/><TextBlock Text="$(X $t.Value)" FontSize="12.5" FontWeight="SemiBold" HorizontalAlignment="Right" TextAlignment="Right" MaxWidth="150" TextWrapping="Wrap"/></Grid>
    <TextBlock Text="$(X $t.Why)" FontSize="11" Foreground="{DynamicResource Text3Brush}" TextWrapping="Wrap" Visibility="$(if ($t.Why) { 'Visible' } else { 'Collapsed' })" Margin="0,2,0,0"/>
  </StackPanel>
</Border>
"@))
    }
    $ui.GsSessions.Children.Clear()
    $ss = @(@($g.Sessions) | Select-Object -Last 8)
    [array]::Reverse($ss)
    if ($ss.Count -eq 0) { [void]$ui.GsSessions.Children.Add((New-ZenUi '<TextBlock Text="Juega una partida con MancoLab abierto para ver aquí tus FPS." FontSize="12" Foreground="{DynamicResource Text3Brush}" TextWrapping="Wrap"/>')) }
    foreach ($s in $ss) { [void]$ui.GsSessions.Children.Add((New-ZenSessionRow $g.Name $s)) }
    $ba = Get-ZenBeforeAfter $g (Get-ZenLastOptimization)
    if ($ba -and $ba.Before -and $ba.After) { $ui.GsSessions.Children.Insert(0, (New-ZenBeforeAfterEl $ba -Compact)) }
    $script:SheetLoading = $false
    $ui.GameSheet.Visibility = 'Visible'; $ui.AsstBubble.Visibility = 'Collapsed'
    Start-ZenAnim $ui.GameSheet ([Windows.UIElement]::OpacityProperty) 0 1 160
    Start-ZenAnim $ui.GameSheetPanel.RenderTransform ([Windows.Media.TranslateTransform]::XProperty) 60 0 280
}

function Close-ZenGameSheet { $ui.GameSheet.Visibility = 'Collapsed'; if ($script:Settings.AssistantVisible -and $ui.AsstPanel.Visibility -ne 'Visible') { $ui.AsstBubble.Visibility = 'Visible' }; Show-ZenGames }

function Set-ZenSheetFlag([string]$What, [bool]$On) {
    if ($script:SheetLoading -or -not $script:SheetGame) { return }
    $g = $script:SheetGame
    try {
        switch ($What) {
            'HighPriority' { Set-ZenGameFlag $g.Path 'HighPriority' $On }
            'GpuHigh' { Set-ZenGameFlag $g.Path 'GpuHigh' $On }
            'NoFso' { Set-ZenGameFlag $g.Path 'NoFso' $On }
            default { $g.Profile[$What] = $On }
        }
        $lbl = @{ HighPriority = 'prioridad alta permanente'; GpuHigh = 'GPU de alto rendimiento'; NoFso = 'sin optimización de pantalla completa' }[$What]
        if ($lbl) { Add-ZenChange $(if ($On) { 'apply' } else { 'revert' }) "$($g.Name): $(if ($On) { 'activaste' } else { 'quitaste' }) $lbl." }
        Save-ZenGamesUi
    } catch { Show-ZenToast "No se pudo guardar: $($_.Exception.Message)" 'error' }
}

function New-ZenSessionRow([string]$Name, $s) {
    $d = [datetime]$s.Date
    $row = New-ZenUi @"
<Border BorderBrush="{DynamicResource LineBrush}" BorderThickness="0,0,0,1" Padding="0,9">
  <Grid>
    <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="70"/><ColumnDefinition Width="70"/><ColumnDefinition Width="70"/></Grid.ColumnDefinitions>
    <StackPanel>
      <TextBlock Text="$(X $Name)" FontSize="12.5" FontWeight="SemiBold" TextTrimming="CharacterEllipsis"/>
      <TextBlock Text="$($d.ToString('dd/MM HH:mm')) · $([int]$s.Minutes) min · $(X $s.Bottleneck)$(if ($null -ne $s.Stutters) { " · $([int]$s.Stutters) tirones" })" FontSize="11" Foreground="{DynamicResource Text3Brush}" TextTrimming="CharacterEllipsis"/>
    </StackPanel>
    <StackPanel Grid.Column="1" HorizontalAlignment="Right"><TextBlock Text="$([int]$s.Avg)" FontSize="15" HorizontalAlignment="Right"/><TextBlock Text="media" FontSize="10.5" Foreground="{DynamicResource Text3Brush}" HorizontalAlignment="Right"/></StackPanel>
    <StackPanel Grid.Column="2" HorizontalAlignment="Right"><TextBlock Text="$([int]$s.Low1)" FontSize="15" HorizontalAlignment="Right"/><TextBlock Text="1 % bajos" FontSize="10.5" Foreground="{DynamicResource Text3Brush}" HorizontalAlignment="Right"/></StackPanel>
    <StackPanel Grid.Column="3" HorizontalAlignment="Right"><TextBlock Text="$([int]$s.Min)/$([int]$s.Max)" FontSize="15" HorizontalAlignment="Right"/><TextBlock Text="mín/máx" FontSize="10.5" Foreground="{DynamicResource Text3Brush}" HorizontalAlignment="Right"/></StackPanel>
  </Grid>
</Border>
"@
    # clic: detalle de la partida (tirones y su causa, temperaturas, modo juego)
    $row.Cursor = 'Hand'; $row.Background = [Windows.Media.Brushes]::Transparent
    $row.ToolTip = 'Ver el detalle de la partida'
    $row.Tag = @{ Name = $Name; S = $s }
    $row.Add_MouseLeftButtonUp({ param($sender) Show-ZenSessionDetail $sender.Tag.Name $sender.Tag.S })
    return $row
}

function Show-ZenSessionHistory {
    $ui.LiveHistory.Children.Clear()
    $all = @(foreach ($g in @($script:Games)) { foreach ($s in @($g.Sessions)) { if ($s) { @{ Name = $g.Name; S = $s } } } }) | Sort-Object { $_.S.Date } -Descending | Select-Object -First 10
    if (@($all).Count -eq 0) { [void]$ui.LiveHistory.Children.Add((New-ZenUi '<TextBlock Text="Aún no hay sesiones. Abre un juego de tu lista con MancoLab en ejecución." FontSize="12" Foreground="{DynamicResource Text3Brush}"/>')); return }
    foreach ($x in $all) { [void]$ui.LiveHistory.Children.Add((New-ZenSessionRow $x.Name $x.S)) }
}

# ============================================================================= Modo Boost
function Initialize-ZenBoostCard {
    if ($script:BoostCard) { Update-ZenBoostApps; return }
    $card = New-ZenUi @"
<Border Style="{DynamicResource Hero}" Margin="0,0,0,16">
  <Grid>
    <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="20"/><ColumnDefinition Width="1.2*"/></Grid.ColumnDefinitions>
    <StackPanel>
      <StackPanel Orientation="Horizontal">
        <Border Style="{DynamicResource IconTile}"><TextBlock Text="&#xE945;" Style="{DynamicResource Icon}" FontSize="16"/></Border>
        <StackPanel Margin="14,0,0,0" VerticalAlignment="Center">
          <TextBlock Text="Modo Boost" Style="{DynamicResource H2}"/>
          <TextBlock x:Name="BoostState" Text="Inactivo" FontSize="12" Foreground="{DynamicResource Text2Brush}"/>
        </StackPanel>
      </StackPanel>
      <TextBlock Text="Manual: cierra las apps marcadas, activa el plan Máximo Rendimiento, vacía el DNS y fija el temporizador a 0.5 ms. Lo automático de cada partida (prioridades, pausas, memoria) está en «Durante la partida». Se activa solo al abrir un juego con perfil." Style="{DynamicResource Body}" Margin="0,14,0,14"/>
      <StackPanel Orientation="Horizontal">
        <Button x:Name="BtnBoost" Style="{DynamicResource BtnPrimary}" Padding="18,9"><StackPanel Orientation="Horizontal"><TextBlock Text="&#xE945;" Style="{DynamicResource BtnIcon}"/><TextBlock x:Name="BoostBtnText" Text="Activar Boost"/></StackPanel></Button>
        <Button x:Name="BtnPrepExit" Style="{DynamicResource BtnSecondary}" Padding="14,9" Margin="8,0,0,0" ToolTip="Para PCs justos: deja todo listo y cierra MancoLab para que no gaste nada mientras juegas"><StackPanel Orientation="Horizontal"><TextBlock Text="&#xE7E8;" Style="{DynamicResource BtnIcon}"/><TextBlock Text="Preparar y cerrar MancoLab"/></StackPanel></Button>
        <TextBlock x:Name="BoostResult" Text="" Style="{DynamicResource Body}" VerticalAlignment="Center" Margin="14,0,0,0"/>
      </StackPanel>
    </StackPanel>
    <Border Grid.Column="2" Style="{DynamicResource Inset}">
      <DockPanel>
        <Grid DockPanel.Dock="Top" Margin="0,0,0,8"><TextBlock Text="Apps a cerrar (abiertas ahora)" Style="{DynamicResource Label}"/><Button x:Name="BtnBoostApps" Style="{DynamicResource BtnSquare}" Width="24" Height="24" FontSize="11" Content="&#xE72C;" HorizontalAlignment="Right" Margin="0,-4,-6,0"/></Grid>
        <ScrollViewer MaxHeight="150" VerticalScrollBarVisibility="Auto"><StackPanel x:Name="BoostAppsList"/></ScrollViewer>
      </DockPanel>
    </Border>
  </Grid>
</Border>
"@
    $parent = $ui.GamesHost.Parent
    $parent.Children.Insert(1, $card)
    $script:BoostCard = $card
    foreach ($n in 'BoostState', 'BtnBoost', 'BoostBtnText', 'BoostResult', 'BtnBoostApps', 'BoostAppsList') { $ui[$n] = $card.FindName($n) }
    Add-ZenClick $ui.BtnBoost { Switch-ZenBoost }
    Add-ZenClick $card.FindName('BtnPrepExit') { Start-ZenPrepAndExit }
    Add-ZenClick $ui.BtnBoostApps { Update-ZenBoostApps }
    Update-ZenBoostUI
    Update-ZenBoostApps
}

# «Preparar y cerrar»: para jugar sin MancoLab abierto (no se mide la partida). Se deshace al volver a abrir MancoLab.
function Start-ZenPrepAndExit {
    if (-not $script:IsAdmin) { Show-ZenToast 'Necesita MancoLab como administrador.' 'warn'; return }
    $apps = @(Get-ZenSelectedBoostApps)
    if ($ui.BoostAppsList -and $ui.BoostAppsList.Children.Count) { $script:Settings.BoostApps = $apps; Save-ZenJson 'settings.json' $script:Settings }
    $games = @($script:Games | Where-Object { $_.Path -and (Test-Path -LiteralPath $_.Path) })
    $rows = @(
        @('Qué hace', "Cierra $(if ($apps.Count) { "$($apps.Count) app(s) marcada(s) en la lista de la derecha" } else { 'las apps marcadas (ahora ninguna)' }), pausa Windows Update, las descargas de fondo y el indexador de búsqueda, activa el plan de energía de máximo rendimiento$(if ($games.Count) { " y deja en prioridad alta $($games.Count) juego(s) de tu lista" }). Después MancoLab se cierra del todo: no gasta nada mientras juegas.", 'what'),
        @('Qué pierdes', 'Con MancoLab cerrado no se miden los FPS ni se guarda el resumen de la partida, y el Laboratorio no funciona. Para medir, juega con MancoLab abierto.', 'warn'),
        @('Cómo se deshace', 'Al volver a abrir MancoLab, todo vuelve a como estaba. Si reinicias el PC antes, los servicios vuelven solos; el resto se deshace la próxima vez que abras MancoLab.', 'undo'))
    Show-ZenDialog -Title 'Preparar para jugar y cerrar MancoLab' -Text 'Para equipos justos: deja el PC listo para jugar y cierra MancoLab.' -Details $rows -Ok 'Preparar y cerrar' -Kind 'bolt' -Context @{ Apps = $apps; Games = @($games | ForEach-Object { $_.Path }) } -OnOk {
        param($c)
        Start-ZenJob -Serial -Label 'Preparando para jugar' -Arguments @($c.Apps, $c.Games) -Work { param($a, $g) Start-ZenPrepForGame $a $g } -OnDone {
            param($r, $err)
            if (-not $r) { Show-ZenToast "No se pudo preparar: $err" 'error'; return }
            $script:Settings.PrepRestore = $r; Save-ZenJson 'settings.json' $script:Settings
            Show-ZenToast "Listo: $(@($r.Closed).Count) apps cerradas y $(@($r.Svc).Count) servicios en pausa. MancoLab se cierra… ¡buena partida!" 'ok'
            $t = New-Object Windows.Threading.DispatcherTimer; $t.Interval = [TimeSpan]::FromSeconds(2.5)
            $t.Add_Tick({ param($s) $s.Stop(); $window.Close() }); $t.Start()
        }
    }
}

# Al abrir MancoLab: deshace «Preparar y cerrar» de la vez anterior
function Restore-ZenPendingPrep {
    $st = $script:Settings.PrepRestore
    if (-not $st) { return }
    if (-not $script:IsAdmin) { Show-ZenToast 'Quedó una preparación para jugar sin deshacer. Abre MancoLab como administrador para dejarlo todo como estaba.' 'warn'; return }
    Start-ZenJob -Serial -Quiet -Label 'Deshaciendo la preparación' -Arguments @(, $st) -Work { param($s) Undo-ZenPrepForGame $s } -OnDone {
        param($r)
        if ($r -and $r.Ok) { [void]$script:Settings.Remove('PrepRestore'); Save-ZenJson 'settings.json' $script:Settings; Show-ZenToast 'Bienvenido de vuelta: el PC volvió a como estaba antes de preparar el juego.' 'info' }
        else { Show-ZenToast 'No se pudo deshacer todo lo de la preparación anterior; se volverá a intentar la próxima vez.' 'warn' }
    }
}

function Update-ZenBoostApps {
    if (-not $ui.BoostAppsList) { return }
    Start-ZenJob -Quiet -Label 'Apps' -Work { Get-ZenRunningBoostApps } -OnDone {
        param($r)
        $ui.BoostAppsList.Children.Clear()
        $list = @($r | Where-Object { $_ })
        if ($list.Count -eq 0) { [void]$ui.BoostAppsList.Children.Add((New-ZenUi '<TextBlock Text="No hay apps innecesarias abiertas." FontSize="12" Foreground="{DynamicResource Text3Brush}"/>')); return }
        $saved = @($script:Settings.BoostApps)
        foreach ($a in $list) {
            $checked = $(if ($saved.Count) { $saved -contains $a.Exe } else { [bool]$a.Default })
            [void]$ui.BoostAppsList.Children.Add((New-ZenUi @"
<Grid Margin="0,3"><CheckBox x:Name="Chk" Style="{DynamicResource Check}" IsChecked="$(if ($checked) { 'True' } else { 'False' })" Tag="$(X $a.Exe)" Content="$(X $a.Name)"/><TextBlock Text="$(Format-ZenBytes $a.Bytes)" HorizontalAlignment="Right" VerticalAlignment="Center" FontSize="11.5" Foreground="{DynamicResource Text3Brush}"/></Grid>
"@))
        }
    }
}

function Get-ZenSelectedBoostApps {
    if (-not $ui.BoostAppsList -or $ui.BoostAppsList.Children.Count -eq 0) { return @($script:Settings.BoostApps) }
    $sel = @()
    foreach ($el in $ui.BoostAppsList.Children) { try { $c = $el.FindName('Chk'); if ($c -and $c.IsChecked) { $sel += [string]$c.Tag } } catch { } }
    return $sel
}

function Update-ZenBoostUI {
    $ui.PromoBoost.Content = $(if ($script:BoostActive) { 'Desactivar Boost' } else { 'Activar Boost' })
    if (-not $ui.BoostState) { return }
    if ($script:BoostActive) { $ui.BoostState.Text = "Activo desde las $($script:BoostSince.ToString('HH:mm'))"; $ui.BoostBtnText.Text = 'Desactivar Boost' }
    else { $ui.BoostState.Text = 'Inactivo'; $ui.BoostBtnText.Text = 'Activar Boost' }
}

function Switch-ZenBoost([switch]$Auto, [object[]]$Apps = $null) {
    if (-not $script:IsAdmin) { Show-ZenToast 'El Modo Boost necesita permisos de administrador.' 'warn'; return }
    if ($script:BoostActive) {
        Start-ZenJob -Serial -Label 'Desactivando Boost' -Arguments @($script:BoostPrevScheme) -Work { param($p) Stop-ZenBoost $p } -OnDone {
            param($r)
            $script:BoostActive = $false; $script:BoostAuto = $false
            if (-not $ui.ToggleTimer.IsChecked) { [void][MancoLab.Native]::SetTimerResolution(0.5, $false) }
            if ($ui.BoostResult) { $ui.BoostResult.Text = 'Plan de energía restaurado.' }
            Update-ZenBoostUI; Show-ZenToast 'Modo Boost desactivado' 'info'
        }
    } else {
        if ($null -ne $Apps) { $apps = @($Apps) }
        else {
            $apps = @(Get-ZenSelectedBoostApps)
            if ($ui.BoostAppsList -and $ui.BoostAppsList.Children.Count) { $script:Settings.BoostApps = $apps; Save-ZenJson 'settings.json' $script:Settings }
        }
        Start-ZenJob -Serial -Label 'Activando Boost' -Arguments @(, $apps) -Context ([bool]$Auto) -Work { param($a) Start-ZenBoost $a } -OnDone {
            param($r, $err, $auto)
            if (-not $r) { Show-ZenToast "No se pudo activar el Boost: $err" 'error'; return }
            $script:BoostActive = $true; $script:BoostAuto = $auto; $script:BoostSince = Get-Date; $script:BoostPrevScheme = $r.PrevScheme
            [void][MancoLab.Native]::SetTimerResolution(0.5, $true)
            if ($ui.BoostResult) { $ui.BoostResult.Text = "$(@($r.Closed).Count) apps cerradas" }
            Update-ZenBoostUI
            Show-ZenToast "Boost activado: $(@($r.Closed).Count) apps cerradas" 'ok'
            Update-ZenBoostApps
        }
    }
}

# ============================================================================= detección de juegos y sesiones
function Invoke-ZenGameWatcher {
    $script:LastProcs = [MancoLab.Native]::GetProcesses()
    if ($script:Session) {
        if (-not ($script:LastProcs | Where-Object { $_.Pid -eq $script:Session.Pid })) { Stop-ZenSession }
        return
    }
    if (-not $script:Settings.GameWatcher) { return }
    # 2.10: un índice por nombre en una sola pasada (antes se recorrían ~170 procesos por cada juego, cada 2 s)
    $want = @{}
    foreach ($g in @($script:Games)) { if ($g.Process) { $want[[string]$g.Process] = $true } }
    if ($want.Count -eq 0) { return }
    $best = @{}
    foreach ($p in $script:LastProcs) { $n = $p.Name; if ($want.ContainsKey($n) -and (-not $best.ContainsKey($n) -or $p.Memory -gt $best[$n].Memory)) { $best[$n] = $p } }
    if ($best.Count -eq 0) { return }
    foreach ($g in @($script:Games)) {
        if ($g.Process -and $best.ContainsKey([string]$g.Process)) { Start-ZenSession $g $best[[string]$g.Process].Pid; break }
    }
}

function Start-ZenSession($Game, [int]$ProcId) {
    $script:Session = @{
        Game = $Game; Pid = $ProcId; Start = Get-Date; Fps = (New-Object System.Collections.Generic.List[double])
        Cpu = (New-Object System.Collections.Generic.List[double]); Gpu = (New-Object System.Collections.Generic.List[double]); TempMax = 0
        Bottle = @{}; GameCpu = 0.0; GameMem = 0.0; AutoBoost = $false
    }
    Initialize-ZenSessionExtras $script:Session
    Start-ZenSessionGameMode $Game $ProcId
    $prof = $(if ($Game) { $Game.Profile } else { @{} })
    $name = $(if ($Game) { $Game.Name } else { 'App en primer plano' })
    Write-ZenLog "Sesión iniciada: $name (PID $ProcId)" 'info'
    if ($script:IsAdmin) {
        if (-not [MancoLab.Fps]::Start()) { Write-ZenLog "Contador de FPS no disponible: $([MancoLab.Fps]::LastError)" 'warn' }
        [MancoLab.Fps]::BeginRecording($ProcId)
        if ($Game -and $prof.Boost -and -not $script:BoostActive) {
            $script:Session.AutoBoost = $true
            Switch-ZenBoost -Auto -Apps $(if ($prof.CloseApps) { @($script:Settings.BoostApps) } else { @() })
        }
    }
    if ($script:Settings.Overlay -and (-not $Game -or $prof.Overlay)) { Show-ZenOverlay }
    $ui.NavLiveDot.Visibility = 'Visible'
    if ($Game) { Show-ZenToast "$name detectado: perfil aplicado y medición de FPS en marcha" 'ok' }
    Update-ZenLivePage
}

function Update-ZenSessionTick {
    $s = $script:Session
    $fps = [MancoLab.Fps]::GetFps($s.Pid)
    if ($fps -le 0 -and $s.Game) {
        # el proceso que presenta puede ser otro con el mismo nombre
        $same = @($script:LastProcs | Where-Object { $_.Name -eq $s.Game.Process } | ForEach-Object { $_.Pid })
        foreach ($p in $same) { $f2 = [MancoLab.Fps]::GetFps($p); if ($f2 -gt 0) { $s.Pid = $p; [MancoLab.Fps]::BeginRecording($p); $fps = $f2; break } }
    }
    if ($fps -gt 0 -and ((Get-Date) - $s.Start).TotalSeconds -gt 5) { $s.Fps.Add($fps) }
    $s.Cpu.Add([double]$script:LastCpu)
    $g = $ZenSync.Gpu
    if ($g -and $null -ne $g.Load) { $s.Gpu.Add([double]$g.Load) }
    if ($g -and $g.Temp -gt $s.TempMax) { $s.TempMax = $g.Temp }
    $gp = @($script:LastProcs | Where-Object { $_.Pid -eq $s.Pid }) | Select-Object -First 1
    if ($gp) { $s.GameCpu = $gp.Cpu; $s.GameMem = $gp.Memory }
    $cores = [MancoLab.Native]::GetCoreUsage(); $script:LastCores = $cores
    $maxCore = $(if ($cores.Count) { ($cores | Measure-Object -Maximum).Maximum } else { 0 })
    $hz = $(if ($script:Inventory) { [int](@($script:Inventory.Displays) | Select-Object -First 1).Hz } else { 0 })
    $threads = $(if ($script:Inventory) { [int]$script:Inventory.Cpu.Threads } else { 8 })
    $b = Get-ZenBottleneck $script:LastCpu $maxCore $(if ($g -and $null -ne $g.Load) { $g.Load } else { -1 }) $fps $hz $threads
    $s.Current = $b
    if ($fps -gt 0) { $s.Bottle[$b.Title] = 1 + [int]$s.Bottle[$b.Title] }
    $s.LastFps = $fps
    Update-ZenOverlay
    try { Update-ZenSessionExtras $s } catch { }
}

function Stop-ZenSession {
    $s = $script:Session
    if (-not $s) { return }
    $script:Session = $null
    $stats = [MancoLab.Fps]::GetStats($s.Pid)
    [MancoLab.Fps]::EndRecording($s.Pid); [MancoLab.Fps]::Forget($s.Pid)
    Hide-ZenOverlay
    $ui.NavLiveDot.Visibility = 'Collapsed'
    $minutes = ((Get-Date) - $s.Start).TotalMinutes
    $fpsList = @($s.Fps)
    if ($s.Game -and $fpsList.Count -ge 10) {
        $bottle = ($s.Bottle.GetEnumerator() | Sort-Object Value -Descending | Select-Object -First 1).Key
        $sum = @{
            Date = (Get-Date).ToString('s'); Minutes = [math]::Round($minutes, 1)
            Avg = [math]::Round($(if ($stats[0] -gt 0) { $stats[0] } else { ($fpsList | Measure-Object -Average).Average }), 0)
            Low1 = [math]::Round($stats[1], 0); Low01 = [math]::Round($stats[2], 0)
            Min = [int]($fpsList | Measure-Object -Minimum).Minimum; Max = [int]($fpsList | Measure-Object -Maximum).Maximum
            Cpu = [math]::Round((@($s.Cpu) | Measure-Object -Average).Average, 0); Gpu = $(if ($s.Gpu.Count) { [math]::Round((@($s.Gpu) | Measure-Object -Average).Average, 0) } else { $null })
            TempMax = $s.TempMax; Bottleneck = $(if ($bottle) { $bottle } else { '—' })
        }
        $extra = Get-ZenSessionExtrasSummary $s
        foreach ($k in @($extra.Keys)) { $sum[$k] = $extra[$k] }
        $s.Game.Sessions = @(@(@($s.Game.Sessions) | Where-Object { $_ }) + @($sum) | Select-Object -Last 15)
        # solo las 5 últimas partidas guardan su línea de tiempo (para no inflar games.json)
        $ss = @($s.Game.Sessions); for ($q = 0; $q -lt $ss.Count - 5; $q++) { if ($ss[$q] -is [hashtable]) { [void]$ss[$q].Remove('Timeline') } }
        Save-ZenGamesUi
        Write-ZenLog "Sesión de $($s.Game.Name): $($sum.Avg) FPS medios, 1 % bajos $($sum.Low1), $([int]$minutes) min" 'ok'
        $ba = Get-ZenBeforeAfter $s.Game (Get-ZenLastOptimization)
        $baTxt = $(if ($ba -and $null -ne $ba.AvgPct) { " · desde tu última optimización: $(Format-ZenPct $ba.AvgPct) FPS medio, $(Format-ZenPct $ba.LowPct) en 1 % bajos" } else { '' })
        $stTxt = $(if ($null -ne $sum.Stutters) { " · $($sum.Stutters) tirones" } else { '' })
        Show-ZenToast "$($s.Game.Name): $($sum.Avg) FPS medios · 1 % bajos $($sum.Low1)$stTxt$baTxt" 'info'
    } elseif ($s.Game) { Write-ZenLog "Sesión de $($s.Game.Name) terminada (sin datos de FPS suficientes)" 'info' }
    if ($s.AutoBoost -and $script:BoostActive -and $script:BoostAuto) { Switch-ZenBoost }
    Stop-ZenSessionGameMode
    if ($script:CurrentPage -eq 'live') { Show-ZenBeforeAfter; $script:TlPinned = $null; Show-ZenTimeline }
    try { Update-ZenLastGameWidget; Update-ZenRecsWidget; Update-ZenDiagSessionCard } catch { }
    if (-not $ui.ToggleFps.IsChecked) { [MancoLab.Fps]::Stop() }
    Update-ZenLivePage; Show-ZenSessionHistory
    if ($script:CurrentPage -eq 'games') { Show-ZenGames } else { Update-ZenGamesWidget }
}

function Switch-ZenFpsCounter([bool]$On) {
    if ($On) {
        if (-not $script:IsAdmin) { $ui.ToggleFps.IsChecked = $false; Show-ZenToast 'El contador de FPS necesita permisos de administrador.' 'warn'; return }
        if (-not [MancoLab.Fps]::Start()) { $ui.ToggleFps.IsChecked = $false; Show-ZenToast "No se pudo iniciar el contador: $([MancoLab.Fps]::LastError)" 'error'; return }
        $ui.LiveFpsStatus.Text = 'Contador activo: abre un juego (DirectX 9/10/11/12). Vulkan y OpenGL no se pueden medir con este método.'
    } else {
        if (-not $script:Session) { [MancoLab.Fps]::Stop() }
        $ui.LiveFpsStatus.Text = ''
    }
}

# ============================================================================= overlay de FPS en el juego
function Show-ZenOverlay {
    if ($script:Overlay) { $script:Overlay.Show(); Set-ZenOverlayPos; return }
    $ow = New-ZenUi @"
<Window WindowStyle="None" AllowsTransparency="True" Background="Transparent" Topmost="True" ShowInTaskbar="False" ShowActivated="False" SizeToContent="WidthAndHeight" ResizeMode="NoResize" Focusable="False" IsHitTestVisible="False">
  <Border Background="#B30B0B0C" BorderBrush="#33FFFFFF" BorderThickness="1" CornerRadius="10" Padding="11,7" Margin="2">
    <StackPanel Orientation="Horizontal" TextBlock.FontFamily="Segoe UI Variable Display, Segoe UI" TextBlock.Foreground="#F2F2F0">
      <TextBlock x:Name="OFps" Text="—" FontSize="20" FontWeight="SemiBold" VerticalAlignment="Center"/>
      <TextBlock Text="FPS" FontSize="10" Foreground="#A3A3A8" VerticalAlignment="Center" Margin="4,3,10,0"/>
      <Border Width="1" Height="16" Background="#33FFFFFF" Margin="0,0,10,0"/>
      <StackPanel VerticalAlignment="Center">
        <TextBlock x:Name="OLine1" Text="" FontSize="11"/>
        <TextBlock x:Name="OLine2" Text="" FontSize="10.5" Foreground="#A3A3A8"/>
      </StackPanel>
    </StackPanel>
  </Border>
</Window>
"@
    $ow.Add_SourceInitialized({
            try {
                $script:OverlayHwnd = (New-Object Windows.Interop.WindowInteropHelper $script:Overlay).Handle
                [MancoLab.Native]::MakeClickThrough($script:OverlayHwnd)
                [MancoLab.Native]::BringToTopMost($script:OverlayHwnd)
            } catch { }
        })
    $script:Overlay = $ow
    $script:OvFps = $ow.FindName('OFps'); $script:OvL1 = $ow.FindName('OLine1'); $script:OvL2 = $ow.FindName('OLine2')
    $ow.Show()
    Set-ZenOverlayPos
}

function Set-ZenOverlayPos {
    if (-not $script:Overlay) { return }
    $ow = $script:Overlay
    $ow.UpdateLayout()
    $wa = [System.Windows.SystemParameters]::WorkArea
    $sw = [System.Windows.SystemParameters]::PrimaryScreenWidth; $sh = [System.Windows.SystemParameters]::PrimaryScreenHeight
    $w = [math]::Max(160, $ow.ActualWidth); $h = [math]::Max(40, $ow.ActualHeight)
    switch ([string]$script:Settings.OverlayCorner) {
        'tr' { $ow.Left = $sw - $w - 12; $ow.Top = 12 }
        'bl' { $ow.Left = 12; $ow.Top = $sh - $h - 60 }
        'br' { $ow.Left = $sw - $w - 12; $ow.Top = $sh - $h - 60 }
        default { $ow.Left = 12; $ow.Top = 12 }
    }
}

function Hide-ZenOverlay { if ($script:Overlay) { $script:Overlay.Hide() } }

function Update-ZenOverlay {
    if (-not $script:Overlay -or -not $script:Overlay.IsVisible -or -not $script:Session) { return }
    $s = $script:Session
    $g = $ZenSync.Gpu
    # los juegos en ventana sin bordes también se ponen "encima de todo": se recupera la
    # primera posición cada segundo para que el contador no quede detrás del juego
    if ($script:OverlayHwnd) { [MancoLab.Native]::BringToTopMost($script:OverlayHwnd) }
    if (-not $s.FsWarned -and [MancoLab.Native]::NotificationState() -eq 3) {
        $s.FsWarned = $true
        $gn = $(if ($s.Game) { $s.Game.Name } else { 'El juego' })
        Write-ZenLog "$gn está en pantalla completa exclusiva: el overlay no puede dibujarse encima." 'warn'
        Show-ZenToast "$gn está en pantalla completa exclusiva y Windows no deja mostrar el contador encima. Ponlo en «Ventana sin bordes» (opciones de vídeo del juego). Los FPS se siguen midiendo en «En vivo»." 'warn'
    }
    $script:OvFps.Text = $(if ($s.LastFps -gt 0) { [string][int]$s.LastFps } else { '—' })
    $ft = $(if ($s.LastFps -gt 0) { '{0:N1} ms' -f (1000 / $s.LastFps) } else { '' })
    $script:OvL1.Text = ("CPU {0:N0} %   GPU {1}" -f $script:LastCpu, $(if ($g -and $null -ne $g.Load) { '{0:N0} %' -f $g.Load } else { '—' })) + $(if ($g -and $null -ne $g.Temp) { '  {0:N0} °C' -f $g.Temp } else { '' })
    $script:OvL2.Text = $(if ($script:LabStatus) { $script:LabStatus } else { "$ft$(if ($s.Current -and $s.Current.Kind -in 'cpu','gpu') { '  ·  ' + $s.Current.Title })" })
}

# ============================================================================= página En vivo
function Update-ZenLivePage {
    $s = $script:Session
    $g = $ZenSync.Gpu
    if ($s) {
        $name = $(if ($s.Game) { $s.Game.Name } else { 'App en primer plano' })
        $ui.LiveGame.Text = $name
        $ui.LiveSub.Text = ("Proceso: PID {0} · {1:N0} % de CPU · {2} de RAM" -f $s.Pid, $s.GameCpu, (Format-ZenBytes $s.GameMem))
        $ui.LiveDuration.Text = "En sesión · $(Format-ZenDuration ((Get-Date) - $s.Start).TotalSeconds)"
        Set-ZenRes $ui.LiveDot ([Windows.Shapes.Shape]::FillProperty) 'OkBrush'
        $ui.LiveFps.Text = $(if ($s.LastFps -gt 0) { [string][int]$s.LastFps } else { '—' })
        $ui.LiveFrametime.Text = $(if ($s.LastFps -gt 0) { '{0:N1}' -f (1000 / $s.LastFps) } else { '—' })
        $fl = @($s.Fps)
        if ($fl.Count -ge 3) {
            $st = [MancoLab.Fps]::GetStats($s.Pid)
            $ui.LiveAvg.Text = [string][int]$(if ($st[0] -gt 0) { $st[0] } else { ($fl | Measure-Object -Average).Average })
            $ui.LiveLow.Text = $(if ($st[1] -gt 0) { [string][int]$st[1] } else { '—' })
            $ui.LiveMinMax.Text = "$([int]($fl | Measure-Object -Minimum).Minimum)/$([int]($fl | Measure-Object -Maximum).Maximum)"
        }
        if ($s.Current) {
            $ui.LiveBottleTitle.Text = $s.Current.Title; $ui.LiveBottleText.Text = $s.Current.Text
            $ui.LiveBottleIcon.Text = G $(switch ($s.Current.Kind) { 'gpu' { 'E1E4' } 'cpu' { 'E950' } 'cap' { 'E916' } default { 'E9D9' } })
        }
        if ($s.LastFps -le 0 -and -not $script:IsAdmin) { $ui.LiveFpsStatus.Text = 'Abre MancoLab como administrador para medir FPS.' }
        elseif ($s.LastFps -le 0) { $ui.LiveFpsStatus.Text = 'Sin fotogramas detectados: el juego puede usar Vulkan/OpenGL o estar minimizado.' }
        else { $ui.LiveFpsStatus.Text = 'Midiendo con eventos de DirectX (como PresentMon).' }
        Show-ZenFpsChart $fl
    } else {
        $ui.LiveGame.Text = 'Ningún juego en ejecución'
        $ui.LiveSub.Text = 'Abre un juego de tu lista y MancoLab aplicará su perfil y medirá los FPS automáticamente.'
        $ui.LiveDuration.Text = 'Inactivo'; Set-ZenRes $ui.LiveDot ([Windows.Shapes.Shape]::FillProperty) 'Text3Brush'
        $ui.LiveFps.Text = '—'
        if ($ui.ToggleFps.IsChecked) {
            $top = [MancoLab.Fps]::TopPresenter(@([int]$PID))
            if ($top -gt 0) {
                $f = [MancoLab.Fps]::GetFps($top); $pn = ($script:LastProcs | Where-Object { $_.Pid -eq $top } | Select-Object -First 1).Name
                $ui.LiveFps.Text = [string][int]$f; $ui.LiveGame.Text = $(if ($pn) { $pn } else { "PID $top" }); $ui.LiveFrametime.Text = $(if ($f) { '{0:N1}' -f (1000 / $f) } else { '—' })
            }
        }
    }
    # CPU por núcleo
    $cores = $(if ($script:Session -and $script:LastCores) { $script:LastCores } else { [MancoLab.Native]::GetCoreUsage() })
    $ui.LiveCpu.Text = '{0:N0} %' -f $script:LastCpu
    if (-not $script:CoreBars -or $script:CoreBars.Count -ne $cores.Count) {
        $script:CoreBars = @()
        $panel = New-Object Windows.Controls.Primitives.UniformGrid
        $panel.Columns = [math]::Min(8, [math]::Max(1, $cores.Count))
        for ($i = 0; $i -lt $cores.Count; $i++) {
            $col = New-ZenUi "<StackPanel Margin=`"2,0`"><Border Height=`"54`" CornerRadius=`"4`" Background=`"{DynamicResource TrackBrush}`" VerticalAlignment=`"Bottom`"><Border x:Name=`"Fill`" CornerRadius=`"4`" Background=`"{DynamicResource TextBrush}`" VerticalAlignment=`"Bottom`" Height=`"2`"/></Border><TextBlock Text=`"$i`" FontSize=`"9.5`" Foreground=`"{DynamicResource Text3Brush}`" HorizontalAlignment=`"Center`" Margin=`"0,3,0,0`"/></StackPanel>"
            $script:CoreBars += $col.FindName('Fill')
            [void]$panel.Children.Add($col)
        }
        $ui.LiveCores.Items.Clear(); [void]$ui.LiveCores.Items.Add($panel)
    }
    for ($i = 0; $i -lt $cores.Count; $i++) { $script:CoreBars[$i].Height = [math]::Max(2, $cores[$i] / 100 * 54) }
    $maxC = $(if ($cores.Count) { ($cores | Measure-Object -Maximum).Maximum } else { 0 })
    $ui.LiveCpuSub.Text = ('Núcleo más cargado: {0:N0} %' -f $maxC)
    # GPU
    # 2.10: las filas se reutilizan (solo cambia el texto) en lugar de crearse de nuevo cada segundo
    if ($g -and $null -ne $g.Load) {
        $ui.LiveGpu.Text = '{0:N0} %' -f $g.Load
        Set-ZenKvRows $ui.LiveGpuRows @(
            , @('Temperatura', $(if ($null -ne $g.Temp) { '{0:N0} °C' -f $g.Temp } else { '—' }))
            , @('Reloj', $(if ($g.Clock) { '{0:N0} MHz' -f $g.Clock } else { '—' }))
            , @('VRAM', $(if ($g.MemTotal) { '{0:N1} / {1:N0} GB' -f ($g.MemUsed / 1GB), ($g.MemTotal / 1GB) } else { '—' }))
            , @('Consumo', $(if ($g.Power) { '{0:N0} W' -f $g.Power } else { '—' }))
            , @('Ventilador', $(if ($null -ne $g.Fan) { '{0:N0} %' -f $g.Fan } else { '—' })))
    } else { $ui.LiveGpu.Text = '—'; Set-ZenKvRows $ui.LiveGpuRows @(, @('Sensores', 'No disponibles')) }
    # temperaturas y memoria: se rehacen solo si cambió algún dato
    $mem = $script:LastMem
    if ($mem) { $ui.LiveRam.Text = '{0:N0} % RAM' -f $mem[2] }
    $memTxt = $(if ($mem) { '{0:N1} de {1:N0} GB' -f (($mem[0] - $mem[1]) / 1GB), ($mem[0] / 1GB) } else { '' })
    $t = $script:Temps
    $tsig = "$(if ($t) { "$($t.Cpu)|$(@($t.CpuCores) -join ',')|$($t.CpuSource)|$($t.Lhm)|$(@($t.Disks | ForEach-Object { "$($_.Name)=$($_.Temp)" }) -join ',')" })|$(if ($g) { "$($g.Temp)|$($g.Fan)|$($g.Power)|$(@($g.Zones | ForEach-Object { $_.Temp }) -join ',')" })|$([bool]$script:Inventory)|$memTxt|$(if ($s) { [int]$s.TempMax })"
    if ($ui.LiveTemps.Tag -ne $tsig) {
        $ui.LiveTemps.Tag = $tsig
        $ui.LiveTemps.Children.Clear()
        Add-ZenTempRows $ui.LiveTemps
        if ($mem) { [void]$ui.LiveTemps.Children.Add((New-ZenKv 'Memoria en uso' $memTxt)) }
        if ($s -and $s.TempMax) { [void]$ui.LiveTemps.Children.Add((New-ZenKv 'Máx. GPU en la sesión' "$([int]$s.TempMax) °C")) }
    }
    # consumo en segundo plano
    if (($script:Tick % 3) -eq 0 -or $ui.LiveHogs.Children.Count -eq 0) {
        $excl = $(if ($s -and $s.Game) { "^$([regex]::Escape($s.Game.Process))$" } else { '' })
        $hogs = Get-ZenHogs @{ Procs = $script:LastProcs } $excl 5
        # 2.10: solo se rehace si cambió lo que se muestra
        $hsig = (@($hogs) | ForEach-Object { "$($_.Name)|$('{0:N1}' -f $_.Cpu)|$(Format-ZenBytes $_.Memory)" }) -join '¦'
        if ($ui.LiveHogs.Tag -eq $hsig -and $ui.LiveHogs.Children.Count) { return }
        $ui.LiveHogs.Tag = $hsig
        $ui.LiveHogs.Children.Clear()
        foreach ($h in $hogs) {
            $el = New-ZenUi @"
<Grid Margin="0,4">
  <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="56"/><ColumnDefinition Width="70"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
  <TextBlock Text="$(X $h.Name)" FontSize="12.5" VerticalAlignment="Center" TextTrimming="CharacterEllipsis"/>
  <TextBlock Grid.Column="1" Text="$('{0:N1} %' -f $h.Cpu)" FontSize="12" Foreground="{DynamicResource Text2Brush}" HorizontalAlignment="Right" VerticalAlignment="Center"/>
  <TextBlock Grid.Column="2" Text="$(Format-ZenBytes $h.Memory)" FontSize="12" Foreground="{DynamicResource Text3Brush}" HorizontalAlignment="Right" VerticalAlignment="Center"/>
  <Button x:Name="K" Grid.Column="3" Style="{DynamicResource BtnGhost}" Content="Cerrar" FontSize="11.5" Margin="8,0,0,0" Tag="$(X $h.Name)"/>
</Grid>
"@
            Add-ZenClick $el.FindName('K') { param($b) Confirm-ZenKill ([string]$b.Tag) }
            [void]$ui.LiveHogs.Children.Add($el)
        }
        if (@($hogs).Count -eq 0) { [void]$ui.LiveHogs.Children.Add((New-ZenUi '<TextBlock Text="Nada relevante consumiendo recursos." FontSize="12" Foreground="{DynamicResource Text3Brush}"/>')) }
    }
}

function Show-ZenFpsChart($Fps) {
    $cv = $ui.FpsCanvas
    $w = $cv.ActualWidth; $h = $cv.ActualHeight
    if ($w -le 10 -or $h -le 10) { return }
    $data = @($Fps | Select-Object -Last 120)
    if ($data.Count -lt 2) { $ui.FpsLine.Points = $null; $ui.FpsArea.Points = $null; return }
    $max = [math]::Max([double]60, [double](($data | Measure-Object -Maximum).Maximum) * 1.15)
    $step = $w / 119
    $pc = New-Object Windows.Media.PointCollection
    for ($i = 0; $i -lt $data.Count; $i++) { $pc.Add((New-Object Windows.Point ($w - ($data.Count - 1 - $i) * $step), ($h - ($data[$i] / $max) * ($h - 4) - 2))) }
    $ui.FpsLine.Points = $pc
    $ap = New-Object Windows.Media.PointCollection
    foreach ($p in $pc) { $ap.Add($p) }
    $ap.Add((New-Object Windows.Point $pc[$pc.Count - 1].X, $h)); $ap.Add((New-Object Windows.Point $pc[0].X, $h))
    $ui.FpsArea.Points = $ap
}

# ============================================================================= procesos
# 2.10: «filas fijas». Las 60 filas se crean una sola vez (un único XAML) y en cada actualización solo cambian
# sus textos. Antes se vaciaba la lista y se volvían a añadir las filas cada 3 s, y WPF recolocaba todo (~110 ms).
$script:ProcSlots = @()
$script:ProcIcons = @{}          # nombre -> imagen ($false si no tiene)
$script:IconQueue = New-Object Collections.Generic.Queue[object]
$script:IconTimer = New-Object Windows.Threading.DispatcherTimer ([Windows.Threading.DispatcherPriority]::Background)
$script:IconTimer.Interval = [TimeSpan]::FromMilliseconds(40)
$script:IconTimer.Add_Tick({
        # los íconos se cargan de a 3 cada 40 ms con la lista ya visible
        for ($k = 0; $k -lt 3 -and $script:IconQueue.Count -gt 0; $k++) {
            $it = $script:IconQueue.Dequeue()
            if ($script:ProcIcons.ContainsKey($it.Name)) { continue }
            $img = $false
            try { $path = (Get-Process -Id $it.Pid -ErrorAction Stop).Path; $x = Get-ZenIcon $path; if ($x) { $img = $x } } catch { }
            $script:ProcIcons[$it.Name] = $img
            foreach ($s in $script:ProcSlots) { if ($s.Name -eq $it.Name) { Set-ZenProcSlotIcon $s } }
        }
        if ($script:IconQueue.Count -eq 0) { $script:IconTimer.Stop() }
    })

function Set-ZenProcSlotIcon($S) {
    $img = $script:ProcIcons[$S.Name]
    if ($img) { $S.Img.Source = $img; $S.Fb.Visibility = 'Collapsed' } else { $S.Img.Source = $null; $S.Fb.Visibility = 'Visible' }
}

function Initialize-ZenProcSlots {
    if ($script:ProcSlots.Count) { return }
    $sb = New-Object Text.StringBuilder
    [void]$sb.Append('<StackPanel>')
    for ($i = 0; $i -lt 60; $i++) {
        [void]$sb.Append(@"
<Border x:Name="R$i" CornerRadius="9" Padding="12,7" Margin="0,1" Background="Transparent" Visibility="Collapsed">
  <Grid>
    <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/><ColumnDefinition Width="90"/><ColumnDefinition Width="110"/><ColumnDefinition Width="200"/></Grid.ColumnDefinitions>
    <Grid Width="22" Height="22"><TextBlock x:Name="F$i" Text="&#xE7C3;" Style="{DynamicResource Icon}" FontSize="12" Foreground="{DynamicResource Text3Brush}"/><Image x:Name="I$i" Width="18" Height="18"/></Grid>
    <StackPanel Grid.Column="1" Orientation="Horizontal" Margin="12,0,0,0" VerticalAlignment="Center">
      <TextBlock x:Name="N$i" FontSize="12.5" TextTrimming="CharacterEllipsis"/>
      <Border x:Name="B$i" Style="{DynamicResource Badge}" Visibility="Collapsed"><TextBlock Text="Sistema" FontSize="10" Foreground="{DynamicResource Text3Brush}"/></Border>
    </StackPanel>
    <TextBlock x:Name="C$i" Grid.Column="2" FontSize="12.5" HorizontalAlignment="Right" VerticalAlignment="Center"/>
    <TextBlock x:Name="M$i" Grid.Column="3" FontSize="12.5" Foreground="{DynamicResource Text2Brush}" HorizontalAlignment="Right" VerticalAlignment="Center"/>
    <StackPanel x:Name="A$i" Grid.Column="4" Orientation="Horizontal" HorizontalAlignment="Right">
      <Button x:Name="P$i" Style="{DynamicResource BtnGhost}" FontSize="11.5"><StackPanel Orientation="Horizontal"><TextBlock Text="Prioridad"/><TextBlock Text="&#xE70D;" FontFamily="{DynamicResource IconFont}" FontSize="9" Margin="5,0,0,0" VerticalAlignment="Center"/></StackPanel></Button>
      <Button x:Name="K$i" Style="{DynamicResource BtnGhost}" Content="Finalizar" FontSize="11.5" Foreground="{DynamicResource ErrBrush}"/>
    </StackPanel>
  </Grid>
</Border>
"@)
    }
    [void]$sb.Append('</StackPanel>')
    $host_ = New-ZenUi $sb.ToString()
    # un solo menú de prioridad para todas las filas: el nombre se toma de la fila pulsada
    $menu = New-Object Windows.Controls.ContextMenu
    foreach ($lvl in @(@('Alta', 'High'), @('Superior a lo normal', 'AboveNormal'), @('Normal', 'Normal'), @('Inferior a lo normal', 'BelowNormal'), @('Baja', 'Idle'))) {
        $mi = New-Object Windows.Controls.MenuItem
        $mi.Header = $lvl[0]; $mi.Tag = $lvl[1]
        $mi.Add_Click({ param($m) $name = [string]$script:ProcMenuName; if (-not $name) { return }; $n = Set-ZenProcessPriority $name ([string]$m.Tag); if ($n) { Show-ZenToast "${name}: prioridad $($m.Header.ToString().ToLower())" 'ok' } else { Show-ZenToast "No se pudo cambiar la prioridad de $name" 'warn' } })
        [void]$menu.Items.Add($mi)
    }
    $script:ProcMenu = $menu
    $slots = @()
    for ($i = 0; $i -lt 60; $i++) {
        $s = @{ El = $host_.FindName("R$i"); N = $host_.FindName("N$i"); C = $host_.FindName("C$i"); M = $host_.FindName("M$i"); Img = $host_.FindName("I$i"); Fb = $host_.FindName("F$i")
            Badge = $host_.FindName("B$i"); Act = $host_.FindName("A$i"); Pr = $host_.FindName("P$i"); K = $host_.FindName("K$i"); Name = $null; Prot = $null; Brush = $null }
        $s.El.Add_MouseEnter({ param($x) Set-ZenRes $x ([Windows.Controls.Border]::BackgroundProperty) 'ChipBrush' })
        $s.El.Add_MouseLeave({ param($x) $x.Background = [Windows.Media.Brushes]::Transparent })
        Add-ZenClick $s.K { param($b) Confirm-ZenKill ([string]$b.Tag) }
        $s.Pr.Add_Click({ param($b) $script:ProcMenuName = [string]$b.Tag; $script:ProcMenu.PlacementTarget = $b; $script:ProcMenu.IsOpen = $true })
        $slots += $s
    }
    $script:ProcSlots = $slots
    $ui.ProcList.Children.Clear()
    [void]$ui.ProcList.Children.Add($host_)
}

function Update-ZenProcessList([switch]$Force) {
    if ($Force -or -not $script:LastProcs -or @($script:LastProcs).Count -eq 0) { $script:LastProcs = [MancoLab.Native]::GetProcesses() }
    $q = Remove-ZenAccents $ui.ProcSearch.Text.Trim()
    # 2.10: agrupado en un solo bucle (Group-Object + Measure-Object tardaban ~300 ms con 170 procesos)
    $byName = @{}; $groups = New-Object Collections.Generic.List[object]; $totalCpu = 0.0
    foreach ($pr in $script:LastProcs) {
        if ($pr.Pid -eq 0) { continue }
        $g = $byName[$pr.Name]
        if (-not $g) { $g = @{ Name = $pr.Name; Count = 0; Cpu = 0.0; Mem = 0.0; Pid = $pr.Pid }; $byName[$pr.Name] = $g; $groups.Add($g) }
        $g.Count++; $g.Cpu += [double]$pr.Cpu; $g.Mem += [double]$pr.Memory; $totalCpu += [double]$pr.Cpu
    }
    $groups = $groups.ToArray()
    $ui.ProcSummary.Text = ("{0} procesos · CPU {1:N0} % · RAM {2:N0} %" -f @($script:LastProcs).Count, [math]::Min(100, $totalCpu), $script:LastMem[2])
    if ($q) { $groups = @($groups | Where-Object { (Remove-ZenAccents $_.Name).Contains($q) }) }
    # orden con Array.Sort (Sort-Object con bloques es lento); CPU desempata por memoria
    $items = [object[]]@($groups)
    # ojo: sin el cast a [Array], PowerShell ordena una COPIA de $items y la lista queda sin ordenar
    if ($ui.ProcSortName.IsChecked) { $keys = [string[]]@($items | ForEach-Object { [string]$_.Name }); [Array]::Sort([Array]$keys, [Array]$items, [Collections.IComparer][StringComparer]::OrdinalIgnoreCase) }
    else {
        $keys = New-Object double[] $items.Length
        $byMem = [bool]$ui.ProcSortMem.IsChecked
        for ($i = 0; $i -lt $items.Length; $i++) { $keys[$i] = $(if ($byMem) { - $items[$i].Mem } else { - ([math]::Round($items[$i].Cpu, 1) * 1e13 + $items[$i].Mem) }) }
        [Array]::Sort([Array]$keys, [Array]$items)
    }
    $sorted = @($items | Select-Object -First 60)
    Initialize-ZenProcSlots
    for ($i = 0; $i -lt 60; $i++) {
        $s = $script:ProcSlots[$i]
        if ($i -ge $sorted.Count) { if ($s.El.Visibility -ne 'Collapsed') { $s.El.Visibility = 'Collapsed'; $s.Name = $null }; continue }
        $p = $sorted[$i]
        # solo se toca lo que cambió: cada cambio de texto o de color obliga a WPF a recolocar la fila
        if ($s.Name -ne $p.Name) {
            $s.Name = $p.Name
            $prot = ($script:ZenProtectedProcs -contains $p.Name)
            if ($s.Prot -ne $prot) { $s.Prot = $prot; $s.Badge.Visibility = $(if ($prot) { 'Visible' } else { 'Collapsed' }); $s.Act.Visibility = $(if ($prot) { 'Hidden' } else { 'Visible' }) }
            $s.Pr.Tag = $p.Name; $s.K.Tag = $p.Name
            if ($script:ProcIcons.ContainsKey($p.Name)) { Set-ZenProcSlotIcon $s }
            else { $s.Img.Source = $null; $s.Fb.Visibility = 'Visible'; $script:IconQueue.Enqueue(@{ Name = $p.Name; Pid = $p.Pid }); if (-not $script:IconTimer.IsEnabled) { $script:IconTimer.Start() } }
        }
        $nt = $(if ($p.Count -gt 1) { "$($p.Name) ($($p.Count))" } else { $p.Name }); if ($s.N.Text -ne $nt) { $s.N.Text = $nt }
        $ct = '{0:N1} %' -f $p.Cpu; if ($s.C.Text -ne $ct) { $s.C.Text = $ct }
        $mt = Format-ZenBytes $p.Mem; if ($s.M.Text -ne $mt) { $s.M.Text = $mt }
        $br = $(if ($p.Cpu -ge 20) { 'WarnBrush' } elseif ($p.Cpu -ge 1) { 'TextBrush' } else { 'Text3Brush' })
        if ($s.Brush -ne $br) { $s.Brush = $br; Set-ZenRes $s.C ([Windows.Controls.TextBlock]::ForegroundProperty) $br }
        if ($s.El.Visibility -ne 'Visible') { $s.El.Visibility = 'Visible' }
    }
}

function Confirm-ZenKill([string]$Name) {
    Show-ZenDialog -Title "¿Finalizar $Name?" -Text 'El proceso se cerrará de inmediato. Perderás lo que no hayas guardado en él.' -Ok 'Finalizar tarea' -Kind 'danger' -Context $Name -OnOk {
        param($n)
        try { $c = Stop-ZenProcessByName $n; Show-ZenToast "$n finalizado ($c proceso(s))" 'ok'; Write-ZenLog "Proceso finalizado: $n" 'info' } catch { Show-ZenToast $_.Exception.Message 'error' }
        Update-ZenProcessList -Force
    }
}
