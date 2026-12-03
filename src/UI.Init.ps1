# =============================================================================
#  MancoLab - Interfaz: conexión de todos los controles
# =============================================================================

function Initialize-ZenUi {
    foreach ($k in $script:PageDefs.Keys) { $script:PageEls[$k] = $ui[$script:PageDefs[$k].Page] }

    # ---------------- navegación y ventana
    foreach ($k in $script:PageDefs.Keys) {
        $nav = $ui[$script:PageDefs[$k].Nav]
        if ($nav) { $nav.Uid = "nav:$k"; $nav.Add_Click({ param($s) Show-ZenPage (([string]$s.Uid) -replace '^nav:', '') }) }
    }
    Add-ZenClick $ui.BtnMin { $window.WindowState = 'Minimized' }
    Add-ZenClick $ui.BtnMax { $window.WindowState = $(if ($window.WindowState -eq 'Maximized') { 'Normal' } else { 'Maximized' }) }
    Add-ZenClick $ui.BtnClose { $window.Close() }
    $window.Add_StateChanged({ Update-ZenWinState })
    Update-ZenWinState
    # escala automática: en pantallas pequeñas (netbooks, 1366x768, zoom de Windows al 125-150 %)
    # toda la interfaz se reduce proporcionalmente en lugar de cortarse
    $script:UiScale = New-Object Windows.Media.ScaleTransform 1, 1
    $ui.RootGrid.LayoutTransform = $script:UiScale
    $window.Add_SizeChanged({ Update-ZenScale })
    Add-ZenClick $ui.BtnTheme { Set-ZenTheme $(if ($script:EffectiveTheme -eq 'light') { 'dark' } else { 'light' }) -Save }
    Add-ZenClick $ui.BtnHelp { if ($ui.AsstPanel.Visibility -eq 'Visible') { Close-ZenAssistant } else { Open-ZenAssistant } }
    Add-ZenClick $ui.WorkspaceBtn { Show-ZenPage 'dashboard' }
    Add-ZenClick $ui.UserCard { Show-ZenPage 'settings' }
    Add-ZenClick $ui.PromoClose { $ui.PromoCard.Visibility = 'Collapsed'; $script:Settings.PromoHidden = $true; Save-ZenJson 'settings.json' $script:Settings }
    Add-ZenClick $ui.PromoBoost { Switch-ZenBoost }
    if ($script:Settings.PromoHidden) { $ui.PromoCard.Visibility = 'Collapsed' }
    Set-ZenUserName (Get-ZenUserName)
    if (-not $script:IsAdmin) { $ui.UserRole.Text = 'Solo lectura'; Set-ZenRes $ui.AdminDot ([Windows.Shapes.Shape]::FillProperty) 'WarnBrush' } else { $ui.UserRole.Text = 'Administrador' }

    # ---------------- búsqueda global
    $ui.SearchBox.Add_TextChanged({ Update-ZenSearch })
    $ui.SearchBox.Add_KeyDown({
            param($s, $e)
            if ($e.Key -eq 'Return' -and $script:SearchHits -and @($script:SearchHits).Count) { Invoke-ZenSearchHit @($script:SearchHits)[0]; $e.Handled = $true }
            elseif ($e.Key -eq 'Escape') { $ui.SearchBox.Text = ''; $ui.SearchPopup.Visibility = 'Collapsed'; [Windows.Input.Keyboard]::ClearFocus() }
        })
    $ui.SearchBox.Add_LostKeyboardFocus({
            $script:SearchHide = New-Object Windows.Threading.DispatcherTimer
            $script:SearchHide.Interval = [TimeSpan]::FromMilliseconds(220)
            $script:SearchHide.Add_Tick({ $script:SearchHide.Stop(); if (-not $ui.SearchBox.IsKeyboardFocused) { $ui.SearchPopup.Visibility = 'Collapsed' } })
            $script:SearchHide.Start()
        })
    $window.Add_PreviewTextInput({
            param($s, $e)
            if ($e.Text -eq '/' -and -not ([Windows.Input.Keyboard]::FocusedElement -is [Windows.Controls.TextBox])) { $ui.SearchBox.Focus() | Out-Null; $e.Handled = $true }
        })

    # ---------------- diálogo y progreso
    Add-ZenClick $ui.DlgOk { Close-ZenDialog 'ok' }
    Add-ZenClick $ui.DlgCancel { Close-ZenDialog 'cancel' }
    $ui.DlgAck.Add_Click({ $ui.DlgOk.IsEnabled = [bool]$ui.DlgAck.IsChecked })
    # Esc cierra lo que esté encima (diálogo, ficha del juego, asistente)
    $window.Add_PreviewKeyDown({
            param($s, $e)
            if ($e.Key -ne 'Escape') { return }
            if ($ui.OverlayDialog.Visibility -eq 'Visible') { Close-ZenDialog 'cancel'; $e.Handled = $true }
            elseif ($ui.GameSheet.Visibility -eq 'Visible') { Close-ZenGameSheet; $e.Handled = $true }
            elseif ($ui.AsstPanel.Visibility -eq 'Visible' -and -not $ui.SearchBox.IsKeyboardFocused) { Close-ZenAssistant; $e.Handled = $true }
        })
    Add-ZenClick $ui.OvClose { $ui.OverlayProgress.Visibility = 'Collapsed' }
    # reintenta solo lo que falló, con la misma copia de seguridad guardada
    Add-ZenClick $ui.OvRetry { $r = $script:OvRetryCtx; if ($r -and @($r.Ids).Count) { Start-ZenBatch -Ids @($r.Ids) -Apply $r.Apply -Title $r.Title } }
    Add-ZenClick $ui.OvReboot { Show-ZenDialog -Title '¿Reiniciar ahora?' -Text 'Guarda tu trabajo. El PC se reiniciará en 5 segundos.' -Ok 'Reiniciar' -Kind 'warn' -OnOk { & shutdown.exe /r /t 5 /c "MancoLab: reinicio para aplicar optimizaciones" } }

    # ---------------- panel
    Add-ZenClick $ui.BtnOptimize { Start-ZenOptimize }
    Add-ZenClick $ui.BtnCustomize { Set-ZenDashEdit (-not $script:DashEdit) }
    Add-ZenClick $ui.BtnDashDone { Set-ZenDashEdit $false }
    Add-ZenClick $ui.BtnDashReset { $script:Layout = Get-ZenDefaultLayout; Save-ZenLayout; Show-ZenDashboard; Show-ZenToast 'Panel restablecido' 'info' }

    # ---------------- componentes / diagnóstico
    Add-ZenClick $ui.BtnHwRefresh { $ui.HwLoading.Visibility = 'Visible'; Start-ZenAnalysis }
    Add-ZenClick $ui.BtnHwCopy { Copy-ZenSpecs }
    Add-ZenClick $ui.BtnHwReport { Export-ZenReportUi }
    Add-ZenClick $ui.BtnDiagRefresh { Start-ZenAnalysis; Show-ZenToast 'Analizando de nuevo…' 'info' }

    # ---------------- juegos
    Add-ZenClick $ui.BtnScanGames { Start-ZenGameScan }
    Add-ZenClick $ui.BtnAddGame { Add-ZenGameManual }
    Add-ZenClick $ui.GsCloseBtn { Close-ZenGameSheet }
    $ui.GameSheet.Add_MouseLeftButtonDown({ param($s, $e) if ($e.OriginalSource -eq $ui.GameSheet) { Close-ZenGameSheet } })
    foreach ($pair in @(@('GsHigh', 'HighPriority'), @('GsGpu', 'GpuHigh'), @('GsFso', 'NoFso'), @('GsBoost', 'Boost'), @('GsCloseApps', 'CloseApps'), @('GsOverlay', 'Overlay'))) {
        $cb = $ui[$pair[0]]; $cb.Tag = $pair[1]
        $cb.Add_Click({ param($s) Set-ZenSheetFlag ([string]$s.Tag) ([bool]$s.IsChecked) })
    }
    Add-ZenClick $ui.GsPlay { Start-ZenGame $script:SheetGame }
    Add-ZenClick $ui.GsFolder { if ($script:SheetGame) { Start-Process explorer.exe "/select,`"$($script:SheetGame.Path)`"" } }
    Add-ZenClick $ui.GsRemove {
        $g = $script:SheetGame
        Show-ZenDialog -Title "¿Quitar $($g.Name)?" -Text 'Se quitará de la lista y se eliminarán sus ajustes individuales (prioridad, GPU y pantalla completa). El juego no se desinstala.' -Ok 'Quitar' -Kind 'danger' -Context $g -OnOk {
            param($g)
            foreach ($fl in 'HighPriority', 'GpuHigh', 'NoFso') { try { Set-ZenGameFlag $g.Path $fl $false } catch { } }
            $script:Games = @($script:Games | Where-Object { $_.Id -ne $g.Id })
            Save-ZenGamesUi; Close-ZenGameSheet
        }
    }

    # ---------------- en vivo
    $ui.ToggleOverlay.IsChecked = [bool]$script:Settings.Overlay
    $ui.ToggleOverlay.Add_Click({ $script:Settings.Overlay = [bool]$ui.ToggleOverlay.IsChecked; Save-ZenJson 'settings.json' $script:Settings; if ($script:Session) { if ($script:Settings.Overlay) { Show-ZenOverlay } else { Hide-ZenOverlay } } })
    $ui.ToggleFps.Add_Click({ Switch-ZenFpsCounter ([bool]$ui.ToggleFps.IsChecked) })

    # ---------------- procesos
    $ui.ProcSearch.Add_TextChanged({ Update-ZenProcessList })
    foreach ($n in 'ProcSortCpu', 'ProcSortMem', 'ProcSortName') { $ui[$n].Add_Click({ Update-ZenProcessList }) }

    # ---------------- ajustes de optimización
    Initialize-ZenOptimize
    Add-ZenClick $ui.BtnOptApply { Invoke-ZenSectionAction $true }
    Add-ZenClick $ui.BtnOptRevert { Invoke-ZenSectionAction $false }

    # ---------------- red
    Add-ZenClick $ui.BtnSpeed { Start-ZenSpeedTest }
    Add-ZenClick $ui.BtnPing { Start-ZenPing }
    foreach ($n in 'PingCf', 'PingGg', 'PingQ9', 'PingCustomOpt') { $ui[$n].Add_Checked({ $ui.PingCustom.Visibility = $(if ($ui.PingCustomOpt.IsChecked) { 'Visible' } else { 'Collapsed' }) }) }
    foreach ($n in 'DnsCf', 'DnsGg', 'DnsQ9', 'DnsAuto') { Add-ZenClick $ui[$n] { param($s) Set-ZenDnsUi ([string]$s.Tag) } }
    Add-ZenClick $ui.BtnDnsBench { Start-ZenDnsBench }
    foreach ($n in 'NetFlush', 'NetRenew', 'NetWinsock', 'NetTcp') { Add-ZenClick $ui[$n] { param($s) Start-ZenNetTool ([string]$s.Tag) } }

    # ---------------- limpieza
    Initialize-ZenCleaner
    Add-ZenClick $ui.BtnScan { Start-ZenCleanScan }
    Add-ZenClick $ui.BtnClean { Start-ZenClean }
    Add-ZenClick $ui.BtnRamStandby { Start-ZenRamClean 'standby' }
    Add-ZenClick $ui.BtnRamFull { Start-ZenRamClean 'full' }

    # ---------------- inicio / desinstalador
    Add-ZenClick $ui.BtnStartupRefresh { Update-ZenStartup }
    Add-ZenClick $ui.BtnUninRefresh { Update-ZenUninstallList }
    $script:UninTimer = New-Object Windows.Threading.DispatcherTimer
    $script:UninTimer.Interval = [TimeSpan]::FromMilliseconds(280)
    $script:UninTimer.Add_Tick({ $script:UninTimer.Stop(); if ($script:Programs) { Show-ZenUninstallList } })
    $ui.UninSearch.Add_TextChanged({ $script:UninTimer.Stop(); $script:UninTimer.Start() })
    foreach ($n in 'UninSortName', 'UninSortSize', 'UninSortDate') { $ui[$n].Add_Click({ if ($script:Programs) { Show-ZenUninstallList } }) }

    # ---------------- utilidades
    $ui.ToggleTimer.Add_Click({
            $on = [bool]$ui.ToggleTimer.IsChecked
            $res = [MancoLab.Native]::SetTimerResolution(0.5, $on)
            Update-ZenTimerText
            Show-ZenToast $(if ($on) { "Temporizador forzado a 0.5 ms (actual: $res ms)" } else { 'Temporizador liberado' }) $(if ($on) { 'ok' } else { 'info' })
        })
    $ui.ReactArea.Add_MouseLeftButtonDown({ Invoke-ZenReactClick })
    Add-ZenClick $ui.BtnRestore { Start-ZenRestorePoint }
    foreach ($n in 'ToolSfc', 'ToolDism', 'ToolTrim', 'ToolChk') { Add-ZenClick $ui[$n] { param($s) Start-ZenRepairTool ([string]$s.Tag) } }
    Add-ZenClick $ui.ToolReport { Export-ZenReportUi }
    Add-ZenClick $ui.ToolCopy { Copy-ZenSpecs }
    Add-ZenClick $ui.ToolDriver { Open-ZenDriverPage }
    foreach ($l in @(@('Administrador de dispositivos', 'devmgmt.msc'), @('Gráficos', 'ms-settings:display-advancedgraphics'), @('Pantalla', 'ms-settings:display'),
            @('Modo de juego', 'ms-settings:gaming-gamemode'), @('Energía', 'powercfg.cpl'), @('Monitor de recursos', 'resmon.exe'), @('Administrador de tareas', 'taskmgr.exe'),
            @('Programas', 'appwiz.cpl'), @('Sonido', 'mmsys.cpl'), @('Mouse', 'main.cpl'), @('Windows Update', 'ms-settings:windowsupdate'), @('Visor de eventos', 'eventvwr.msc'), @('Seguridad', 'windowsdefender:'))) {
        $b = New-ZenUi "<Button Style=`"{DynamicResource BtnSecondary}`" Content=`"$(X $l[0])`" Tag=`"$(X $l[1])`" Padding=`"11,6`" FontSize=`"12`" Margin=`"0,0,6,6`"/>"
        Add-ZenClick $b { param($s) Start-Process ([string]$s.Tag) }
        [void]$ui.LinksPanel.Children.Add($b)
    }

    # ---------------- ajustes de la app
    foreach ($n in 'ThemeDark', 'ThemeLight', 'ThemeSystem') { $ui[$n].Add_Click({ param($s) Set-ZenTheme ([string]$s.Tag) -Save }) }
    foreach ($k in $script:ZenAccents.Keys) {
        $a = $script:ZenAccents[$k]
        $dot = $(if ($a[1]) { "<Ellipse Width=`"9`" Height=`"9`" Fill=`"$($a[1])`" VerticalAlignment=`"Center`" Margin=`"0,0,7,0`"/>" } else { '<Ellipse Width="9" Height="9" Stroke="{DynamicResource Text2Brush}" StrokeThickness="1.4" VerticalAlignment="Center" Margin="0,0,7,0"/>' })
        $rb = New-ZenUi "<RadioButton GroupName=`"Accent`" Style=`"{DynamicResource Chip}`" Tag=`"$k`"><StackPanel Orientation=`"Horizontal`">$dot<TextBlock Text=`"$(X $a[0])`"/></StackPanel></RadioButton>"
        if ([string]$script:Settings.Accent -eq $k -or (-not $script:Settings.Accent -and $k -eq 'none')) { $rb.IsChecked = $true }
        $rb.Add_Click({ param($s) Set-ZenAccent ([string]$s.Tag) -Save })
        [void]$ui.AccentPanel.Children.Add($rb)
    }
    Add-ZenClick $ui.BtnExportFile { Start-ZenConfigExport -File }
    Add-ZenClick $ui.BtnExportCopy { Start-ZenConfigExport }
    Add-ZenClick $ui.BtnImportText { Start-ZenConfigImport $ui.ImportText.Text }
    Add-ZenClick $ui.BtnImportFile {
        $dlg = New-Object Microsoft.Win32.OpenFileDialog
        $dlg.Title = 'Elige la configuración de tu amigo'; $dlg.Filter = 'Configuración de MancoLab|*.mancolab;*.txt|Todos los archivos|*.*'
        if ($dlg.ShowDialog($window)) {
            try { Start-ZenConfigImport ([IO.File]::ReadAllText($dlg.FileName, [Text.Encoding]::UTF8)) } catch { Show-ZenToast "No se pudo leer el archivo: $($_.Exception.Message)" 'error' }
        }
    }
    Add-ZenClick $ui.BtnWhatsNew { Show-ZenWhatsNew '' }
    Add-ZenClick $ui.BtnUpdCheck { if ($script:UpdInfo) { Show-ZenUpdateDialog $script:UpdInfo } else { Start-ZenUpdateCheck } }
    $map = @{ SetAutoUpd = 'AutoUpdate'; SetGlass = 'Glass'; SetAnim = 'Animations'; SetAssistant = 'AssistantVisible'; SetWatcher = 'GameWatcher'; SetRestore = 'RestorePointBeforeOptimize'; SetConfirmAdv = 'ConfirmAdvanced'; SetTimerStart = 'TimerOnStart' }
    foreach ($n in $map.Keys) {
        $ui[$n].IsChecked = [bool]$script:Settings[$map[$n]]
        $ui[$n].Tag = $map[$n]
        $ui[$n].Add_Click({
                param($s)
                $script:Settings[[string]$s.Tag] = [bool]$s.IsChecked
                Save-ZenJson 'settings.json' $script:Settings
                switch ([string]$s.Tag) {
                    'Glass' {
                        Update-ZenGlass
                        if ($s.IsChecked) {
                            if ([Environment]::OSVersion.Version.Build -lt 22621) { Show-ZenToast 'El efecto vidrio necesita Windows 11 22H2 o posterior.' 'warn'; return }
                            if ([int](Read-ZenReg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize' 'EnableTransparency').Value -eq 0) {
                                Show-ZenToast 'Para verlo, activa «Efectos de transparencia» en Configuración de Windows › Personalización › Colores.' 'warn'; return
                            }
                        }
                    }
                    'Animations' { $script:NoAnim = -not $s.IsChecked }
                    'AssistantVisible' { if ($ui.AsstPanel.Visibility -ne 'Visible') { $ui.AsstBubble.Visibility = $(if ($s.IsChecked) { 'Visible' } else { 'Collapsed' }) } }
                }
                Show-ZenToast 'Preferencia guardada' 'ok'
            })
    }
    $ui.SetAutostart.IsChecked = [bool](Get-ScheduledTask -TaskName $script:ZenAutostartTask -ErrorAction SilentlyContinue)
    $ui.SetAutostart.Add_Click({
            if (-not $script:IsAdmin) { $ui.SetAutostart.IsChecked = -not $ui.SetAutostart.IsChecked; Show-ZenToast 'Necesitas permisos de administrador.' 'warn'; return }
            try { Set-ZenAutostart ([bool]$ui.SetAutostart.IsChecked); Show-ZenToast $(if ($ui.SetAutostart.IsChecked) { 'MancoLab se iniciará con Windows' } else { 'Inicio automático desactivado' }) 'ok' }
            catch { $ui.SetAutostart.IsChecked = -not $ui.SetAutostart.IsChecked; Show-ZenToast "No se pudo: $($_.Exception.Message)" 'error' }
        })
    foreach ($n in 'OvTL', 'OvTR', 'OvBL', 'OvBR') {
        if ([string]$ui[$n].Tag -eq [string]$script:Settings.OverlayCorner) { $ui[$n].IsChecked = $true }
        $ui[$n].Add_Click({ param($s) $script:Settings.OverlayCorner = [string]$s.Tag; Save-ZenJson 'settings.json' $script:Settings; Set-ZenOverlayPos })
    }
    Add-ZenClick $ui.BtnRevertAll { if (-not $script:IsAdmin) { Show-ZenToast 'Necesitas permisos de administrador.' 'warn' } else { Start-ZenRevertAll } }
    Add-ZenClick $ui.BtnOpenData { Start-Process explorer.exe (Get-ZenDataDir) }
    Add-ZenClick $ui.BtnOpenLog { if (Test-Path -LiteralPath $script:LogFile) { Start-Process notepad.exe $script:LogFile } else { Show-ZenToast 'Todavía no hay registro.' 'info' } }
    $ui.DataPathText.Text = "Copias de seguridad, ajustes y registro en $(Get-ZenDataDir)"
    $ui.AboutText.Text = "MancoLab v$script:ZenVersion · Optimizador de FPS e input lag. Sin telemetría: todo se queda en tu PC."

    # ---------------- asistente
    Add-ZenClick $ui.AsstBubble { Open-ZenAssistant }
    Add-ZenClick $ui.AsstMin { Close-ZenAssistant }
    Add-ZenClick $ui.AsstClear { $ui.AsstMessages.Children.Clear(); $script:AsstActions = @{}; $script:AsstHistory = @(); Add-ZenAsstWelcome }
    Add-ZenClick $ui.AsstSend { Send-ZenAsst $ui.AsstInput.Text }
    $ui.AsstInput.Add_KeyDown({ param($s, $e) if ($e.Key -eq 'Return') { Send-ZenAsst $ui.AsstInput.Text; $e.Handled = $true } })
    $ui.AsstBubble.Visibility = $(if ($script:Settings.AssistantVisible) { 'Visible' } else { 'Collapsed' })

    # ---------------- recolocar tarjetas al cambiar el tamaño (incluida la aparición de la barra de desplazamiento)
    $window.Add_SizeChanged({ if ($script:CurrentPage -eq 'games' -and $ui.PageGames.IsVisible) { Show-ZenGames } })
    $ui.DashHost.Parent.Add_SizeChanged({
            param($s, $e)
            if ($e.WidthChanged -and [math]::Abs($e.NewSize.Width - [double]$script:DashParentW) -gt 2 -and -not $script:DashRelayout) {
                $script:DashRelayout = $true
                [void]$window.Dispatcher.BeginInvoke([Action] { $script:DashRelayout = $false; if ($script:Started) { Show-ZenDashboard } }, [Windows.Threading.DispatcherPriority]::Background)
            }
        })
}
