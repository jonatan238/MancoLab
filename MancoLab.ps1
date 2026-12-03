#Requires -Version 5.1
<#
    MancoLab · Optimizador de FPS e input lag para gamers (Windows 10 / 11)

    Uso normal : MancoLab.exe  o  "Iniciar MancoLab.bat"  (pide permisos de administrador)
    Parámetros :
      -NoElevate        Abre sin pedir administrador (modo solo lectura)
      -Minimized        Inicia minimizado (inicio con Windows)
      -Preview <dir>    Modo prueba: renderiza la interfaz a PNG en <dir> y se cierra
      -PreviewPages     Páginas separadas por comas. Extras: light, dark, overlay, dialog,
                        assistant, edit, sheet
#>
param(
    [switch]$NoElevate,
    [switch]$Minimized,
    [string]$Preview,
    [string]$PreviewPages = 'dashboard',
    [int]$PreviewDelay = 10,
    [int]$PreviewHeight = 900
)

$ErrorActionPreference = 'Continue'
$ZenRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
$psExe = Join-Path $PSHOME 'powershell.exe'

# ----------------------------------------------------------------------------- elevación y STA
$isAdminNow = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdminNow -and -not $NoElevate -and -not $Preview) {
    try {
        $a = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-STA', '-WindowStyle', 'Hidden', '-File', "`"$PSCommandPath`"")
        if ($Minimized) { $a += '-Minimized' }
        Start-Process -FilePath $psExe -Verb RunAs -ArgumentList $a -ErrorAction Stop
        exit
    } catch { }
}
if ([Threading.Thread]::CurrentThread.ApartmentState -ne 'STA') {
    $argList = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-STA', '-File', "`"$PSCommandPath`"")
    if ($NoElevate) { $argList += '-NoElevate' }
    if ($Preview) { $argList += @('-Preview', "`"$Preview`"", '-PreviewPages', $PreviewPages) }
    Start-Process -FilePath $psExe -ArgumentList $argList
    exit
}

# ----------------------------------------------------------------------------- pantalla de carga (2.10)
# El lanzador (MancoLab.exe) muestra la pantalla de carga; aquí se le cuenta en qué paso vamos.
# «100|…» le dice que la ventana ya está a la vista y que se cierre.
function Set-ZenSplash([int]$Pct, [string]$Text) {
    if ($env:MANCOLAB_SPLASH -ne '1') { return }
    try {
        $m = [IO.MemoryMappedFiles.MemoryMappedFile]::OpenExisting('Local\MancoLab.Splash')
        try {
            $b = [Text.Encoding]::UTF8.GetBytes("$Pct|$Text" + [char]0)
            $v = $m.CreateViewStream(0, 512); try { $v.Write($b, 0, [math]::Min($b.Length, 511)) } finally { $v.Dispose() }
        } finally { $m.Dispose() }
    } catch { }
}

# ----------------------------------------------------------------------------- carga
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase, System.Xaml, System.Drawing, System.Core
Set-ZenSplash 32 'Cargando módulos…'

$ZenSync = [hashtable]::Synchronized(@{
        LogQueue = New-Object 'System.Collections.Concurrent.ConcurrentQueue[object]'
        Progress = $null; Gpu = $null; PingLive = @(); CleanStep = $null; DnsStep = $null; SpeedStep = $null; SpeedValue = 0
    })
$script:ZenModuleFiles = @('Core', 'Tweaks', 'Hardware', 'Cleaner', 'Network', 'Booster', 'Games', 'Uninstall', 'Assistant', 'Update', 'Changelog', 'AI', 'Share', 'Insights', 'Engine') | ForEach-Object { Join-Path $ZenRoot "src\$_.ps1" }
foreach ($f in $script:ZenModuleFiles) { . $f }
Set-ZenSplash 48 'Preparando el motor…'

try { Initialize-ZenNative }
catch {
    [System.Windows.MessageBox]::Show("No se pudo compilar el módulo nativo de MancoLab:`n$($_.Exception.Message)", 'MancoLab', 'OK', 'Error') | Out-Null
    exit 1
}
$script:IsAdmin = Test-ZenAdmin
$script:PreviewMode = [bool]$Preview
[MancoLab.Native]::SetAppId('MancoLab.App')
if (-not $Preview) { [MancoLab.Native]::HideOwnConsole() }

# ----------------------------------------------------------------------------- ventana
Set-ZenSplash 60 'Construyendo la interfaz…'
try {
    $xamlText = [IO.File]::ReadAllText((Join-Path $ZenRoot 'src\MainWindow.xaml'), [Text.Encoding]::UTF8)
    $window = [Windows.Markup.XamlReader]::Parse($xamlText)
} catch {
    [System.Windows.MessageBox]::Show("Error al cargar la interfaz:`n$($_.Exception.Message)", 'MancoLab', 'OK', 'Error') | Out-Null
    exit 1
}
$ui = @{}
foreach ($m in [regex]::Matches($xamlText, 'x:Name="([^"]+)"')) { $n = $m.Groups[1].Value; $el = $window.FindName($n); if ($el) { $ui[$n] = $el } }

foreach ($f in 'UI.Core', 'UI.Design', 'UI.Home', 'UI.Dashboard', 'UI.Pages', 'UI.Games', 'UI.Assistant', 'UI.Extras', 'UI.Platform', 'UI.Optimize', 'UI.Help', 'UI.Motion', 'UI.Init') { . (Join-Path $ZenRoot "src\$f.ps1") }

$script:PoolSerial = New-ZenPool 1
$script:PoolPar = New-ZenPool 4
Set-ZenTheme ([string]$script:Settings.Theme)
Set-ZenSplash 72 'Leyendo tu PC…'
Initialize-ZenUi
Set-ZenSplash 84 'Preparando las herramientas…'
Initialize-ZenExtras
Initialize-ZenPlatform
Set-ZenSplash 94 'Últimos detalles…'

# icono de la ventana (logo MancoLab)
try {
    . (Join-Path $ZenRoot 'src\Logo.ps1')
    $bmp = New-ZenLogo 64 $true; $bmp.Freeze()
    $ui.LogoImg.Source = Get-ZenLogoSource
    $window.Icon = $bmp
} catch { }

# ----------------------------------------------------------------------------- temporizadores
$script:JobTimer = New-Object Windows.Threading.DispatcherTimer
$script:JobTimer.Interval = [TimeSpan]::FromMilliseconds(120)
$script:MonTimer = New-Object Windows.Threading.DispatcherTimer
$script:MonTimer.Interval = [TimeSpan]::FromSeconds(1)
if ($env:MANCOLAB_PROF) {
    # medidor de fluidez (solo pruebas): anota cuánto tarda cada tarea del hilo de la interfaz y los cuadros perdidos
    $script:ProfSw = [Diagnostics.Stopwatch]::StartNew(); $script:ProfLast = 0.0; $script:ProfLog = New-Object Collections.Generic.List[string]
    function Add-ZenProf([string]$What, [double]$Ms) { $script:ProfLog.Add(([string]::Format([Globalization.CultureInfo]::InvariantCulture, "{0:F0}`t{1}`t{2}`t{3:F1}", $script:ProfSw.Elapsed.TotalMilliseconds, $script:CurrentPage, $What, $Ms))) }
    $script:JobTimer.Add_Tick({ $t0 = $script:ProfSw.Elapsed.TotalMilliseconds; try { Invoke-ZenJobTick } catch { }; $d = $script:ProfSw.Elapsed.TotalMilliseconds - $t0; if ($d -gt 4) { Add-ZenProf 'jobs' $d } })
    $script:MonTimer.Add_Tick({ $t0 = $script:ProfSw.Elapsed.TotalMilliseconds; try { Invoke-ZenMonitorTick } catch { }; $d = $script:ProfSw.Elapsed.TotalMilliseconds - $t0; if ($d -gt 4) { Add-ZenProf 'monitor' $d } })
    [Windows.Media.CompositionTarget]::add_Rendering({ $n = $script:ProfSw.Elapsed.TotalMilliseconds; $g = $n - $script:ProfLast; if ($script:ProfLast -gt 0 -and $g -gt 34) { Add-ZenProf 'frame' $g }; $script:ProfLast = $n })
    $window.Add_Closing({ try { [IO.File]::WriteAllLines($env:MANCOLAB_PROF, $script:ProfLog) } catch { } })
    # cada función de esta lista se envuelve para medir cuánto tarda (tiempo inclusivo)
    foreach ($fn in @(($env:MANCOLAB_PROFFN -split ',') | Where-Object { $_ })) {
        $fi = Get-Item "function:$fn" -ErrorAction SilentlyContinue; if (-not $fi) { continue }
        $fd = $fi.ScriptBlock.Ast; $sb = $(if ($fd -is [Management.Automation.Language.FunctionDefinitionAst]) { $fd.Body } else { $fd })
        $params = $(if ($fd -is [Management.Automation.Language.FunctionDefinitionAst] -and $fd.Parameters) { '(' + (($fd.Parameters | ForEach-Object { $_.Extent.Text }) -join ', ') + ')' } else { '' })
        $pblock = $(if ($sb.ParamBlock) { $sb.ParamBlock.Extent.Text } else { '' })
        $body = $sb.EndBlock.Extent.Text
        Invoke-Expression "function script:$fn $params { $pblock `$__t0 = `$script:ProfSw.Elapsed.TotalMilliseconds; try { $body } finally { `$__d = `$script:ProfSw.Elapsed.TotalMilliseconds - `$__t0; if (`$__d -gt 2) { Add-ZenProf 'fn:$fn' `$__d } } }"
    }
} else {
    $script:JobTimer.Add_Tick({ try { Invoke-ZenJobTick } catch { } })
    $script:MonTimer.Add_Tick({ try { Invoke-ZenMonitorTick } catch { Write-ZenLog "Monitor: $($_.Exception.Message)" 'warn' } })
}

# ----------------------------------------------------------------------------- eventos de ventana
$window.Add_SourceInitialized({ try { Update-ZenGlass } catch { Write-ZenLog "Vidrio: $($_.Exception.Message)" 'warn' } })
$window.Add_ContentRendered({
        if ($script:Started) { return }
        $script:Started = $true
        Set-ZenSplash 97 'Preparando tu panel…'
        # respaldo: si algo fallara al armar el Inicio, la pantalla de carga se cierra igual a los 10 s
        $sf = New-Object Windows.Threading.DispatcherTimer; $sf.Interval = [TimeSpan]::FromSeconds(10)
        $sf.Add_Tick({ param($s) $s.Stop(); Set-ZenSplash 100 '¡Listo!' }); $sf.Start()
        Update-ZenWinState; Update-ZenScale
        Initialize-ZenUpdates
        Show-ZenPage 'dashboard'
        Show-ZenDashboard
        Start-ZenStagger $ui.DashHost 14 40
        # novedades: si antes se usaba una versión más vieja, se muestra todo lo nuevo desde esa versión
        try {
            $prevVer = Get-ZenPreviousVersion
            if ($script:Settings.LastVersion -ne $script:ZenVersion) { $script:Settings.LastVersion = $script:ZenVersion; Save-ZenJson 'settings.json' $script:Settings }
            if ($prevVer -and (Test-ZenNewerVersion $script:ZenVersion $prevVer) -and -not $Preview) {
                $script:WhatsNewFrom = $prevVer
                $t = New-Object Windows.Threading.DispatcherTimer; $t.Interval = [TimeSpan]::FromMilliseconds(1200)
                $t.Add_Tick({ param($s) $s.Stop(); Show-ZenWhatsNew $script:WhatsNewFrom }); $t.Start()
            }
        } catch { Write-ZenLog "Novedades: $($_.Exception.Message)" 'warn' }
        Write-ZenLog ("MancoLab v{0} iniciado ({1})" -f $script:ZenVersion, $(if ($script:IsAdmin) { 'administrador' } else { 'solo lectura' })) 'info'
        [void][MancoLab.Native]::GetCpuUsage(); [void][MancoLab.Native]::GetProcesses()
        Start-ZenAnalysis
        Start-ZenExtrasAfterLoad
        # 2.10: la consulta de impresoras (WMI, ~200 ms) se hace en segundo plano para que no frene la ventana
        Start-ZenJob -Quiet -Label 'Impresoras' -Work { try { [bool](@(Get-CimInstance Win32_Printer -ErrorAction Stop | Where-Object { $_.Name -notmatch 'PDF|XPS|OneNote|Fax' }).Count) } catch { $null } } -OnDone { param($r) if ($null -ne $r) { $script:ZenPrinters = [bool]$r; $script:ZenPrintersAt = [datetime]::Now } }
        $script:JobTimer.Start(); $script:MonTimer.Start()
        if ($script:Settings.TimerOnStart) { [void][MancoLab.Native]::SetTimerResolution(0.5, $true); $ui.ToggleTimer.IsChecked = $true }
        if (-not $script:IsAdmin) { Show-ZenToast 'Modo solo lectura: abre MancoLab como administrador para aplicar optimizaciones.' 'warn' }
        # 2.10: la pantalla de carga (que está encima) se va cuando el panel ya está dibujado, no antes:
        # así no se ve la ventana congelada mientras se arma el Inicio
        [void]$window.Dispatcher.BeginInvoke([Action] { Set-ZenSplash 100 '¡Listo!' }, [Windows.Threading.DispatcherPriority]::ContextIdle)
    })
$window.Add_Closing({
        try { $script:MonTimer.Stop(); $script:JobTimer.Stop() } catch { }
        try { if ($script:Session) { Stop-ZenSession } } catch { }
        try { if ($script:Overlay) { $script:Overlay.Close() } } catch { }
        try { [MancoLab.Fps]::Stop() } catch { }
        try { if ($script:BoostActive -and $script:BoostPrevScheme) { Set-ZenActiveScheme $script:BoostPrevScheme } } catch { }
        try { [void][MancoLab.Native]::SetTimerResolution(0.5, $false) } catch { }
        try { Invoke-ZenLogDrain } catch { }
    })
$window.Dispatcher.Add_UnhandledException({ param($s, $e) try { Write-ZenLog "Error no controlado: $($e.Exception.Message)" 'error' } catch { }; $e.Handled = $true })
# tamaño inicial según la pantalla: nunca más grande que el área de trabajo
if (-not $Preview) {
    $wa = [Windows.SystemParameters]::WorkArea
    $window.Width = [math]::Min(1400, [math]::Max(800, $wa.Width - 48))
    $window.Height = [math]::Min(900, [math]::Max(520, $wa.Height - 48))
    if ($wa.Width -lt 1240 -or $wa.Height -lt 740) { $window.WindowState = 'Maximized' }
}
if ($Minimized) { $window.WindowState = 'Minimized' }

# ----------------------------------------------------------------------------- modo vista previa (pruebas)
if ($Preview) {
    if (-not (Test-Path -LiteralPath $Preview)) { New-Item -ItemType Directory -Path $Preview -Force | Out-Null }
    $window.WindowStartupLocation = 'Manual'; $window.Left = -32000; $window.Top = 0
    $window.Height = $PreviewHeight; $window.ShowActivated = $false; $window.ShowInTaskbar = $false
    $script:PvPages = @($PreviewPages -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ })
    $script:PvIndex = -1
    $script:PvTimer = New-Object Windows.Threading.DispatcherTimer
    $script:PvTimer.Interval = [TimeSpan]::FromSeconds($PreviewDelay)
    $script:PvTimer.Add_Tick({
            try {
                if ($script:PvIndex -ge 0 -and -not $env:MANCOLAB_PVNOSHOT) {
                    $root = $ui.WinBorder
                    $rtb = New-Object Windows.Media.Imaging.RenderTargetBitmap ([int]$root.ActualWidth), ([int]$root.ActualHeight), 96, 96, ([Windows.Media.PixelFormats]::Pbgra32)
                    $rtb.Render($root)
                    $enc = New-Object Windows.Media.Imaging.PngBitmapEncoder
                    $enc.Frames.Add([Windows.Media.Imaging.BitmapFrame]::Create($rtb))
                    $fs = [IO.File]::Create((Join-Path $Preview ("{0:D2}-{1}.png" -f $script:PvIndex, $script:PvPages[$script:PvIndex]))); $enc.Save($fs); $fs.Close()
                    # página completa (todo el contenido desplazable, no solo lo que cabe en la ventana)
                    $sv = $script:PageEls[$script:CurrentPage]
                    if ($env:MANCOLAB_PVFULL -and $sv -and $sv.Content -and $ui.OverlayDialog.Visibility -ne 'Visible' -and $ui.GameSheet.Visibility -ne 'Visible') {
                        $c = $sv.Content; $cw = [int]$sv.ActualWidth; $ch = [int]($c.ActualHeight + $c.Margin.Top + $c.Margin.Bottom)
                        if ($cw -gt 100 -and $ch -gt 100) {
                            $dv = New-Object Windows.Media.DrawingVisual; $dc = $dv.RenderOpen()
                            $rect = New-Object Windows.Rect 0, 0, $cw, $ch
                            $dc.DrawRectangle($ui.WinBorder.Background, $null, $rect)
                            $vb = New-Object Windows.Media.VisualBrush $c; $vb.Stretch = 'None'; $vb.AlignmentX = 'Left'; $vb.AlignmentY = 'Top'
                            $dc.DrawRectangle($vb, $null, (New-Object Windows.Rect $c.Margin.Left, $c.Margin.Top, $c.ActualWidth, $c.ActualHeight))
                            $dc.Close()
                            $rt2 = New-Object Windows.Media.Imaging.RenderTargetBitmap $cw, $ch, 96, 96, ([Windows.Media.PixelFormats]::Pbgra32)
                            $rt2.Render($dv)
                            $e2 = New-Object Windows.Media.Imaging.PngBitmapEncoder; $e2.Frames.Add([Windows.Media.Imaging.BitmapFrame]::Create($rt2))
                            $f2 = [IO.File]::Create((Join-Path $Preview ("{0:D2}-{1}-full.png" -f $script:PvIndex, $script:PvPages[$script:PvIndex]))); $e2.Save($f2); $f2.Close()
                        }
                    }
                }
                $script:PvIndex++
                if ($script:PvIndex -ge $script:PvPages.Count) { $script:PvTimer.Stop(); $window.Close(); return }
                $pg = $script:PvPages[$script:PvIndex]
                $ui.OverlayProgress.Visibility = 'Collapsed'; $ui.OverlayDialog.Visibility = 'Collapsed'; $ui.GameSheet.Visibility = 'Collapsed'
                switch ($pg) {
                    'light' { Set-ZenTheme 'light'; Show-ZenPage 'dashboard' }
                    'dark' { Set-ZenTheme 'dark'; Show-ZenPage 'dashboard' }
                    'overlay' {
                        Show-ZenProgressOverlay 'Optimizando tu PC'
                        foreach ($nm in 'Punto de restauración del sistema', 'Plan de energía Máximo Rendimiento', 'Modo Juego de Windows') { Add-ZenOvItem @{ Name = $nm; Ok = $true } }
                        Add-ZenOvItem @{ Name = 'Desactivar moderación de interrupciones'; Ok = $false; Error = 'Acceso denegado' }
                        $ui.OvStep.Text = 'Prioridad MMCSS máxima para juegos'; $ui.OvBar.Value = 42; $ui.OvCount.Text = '5 de 12'
                    }
                    # cartel final con resultado parcial (solo pinta el resultado: no toca Windows)
                    'overlayfail' {
                        Show-ZenProgressOverlay 'Revirtiendo todos los cambios'; $script:OvShown = 0
                        $ZenSync.Progress = @{ Step = ''; Index = 3; Total = 3; Items = @(@{ Name = 'Modo Juego de Windows'; Ok = $true; Id = 'GameMode' }, @{ Name = 'Desactivar telemetría de Windows'; Ok = $false; Id = 'Telemetry'; Error = 'No se pudo dejar como estaba: el valor AllowTelemetry no se pudo borrar (sigue con el valor que puso MancoLab). La copia original se conserva para reintentarlo.' }, @{ Name = 'Desactivar grabación en segundo plano (Game DVR)'; Ok = $true; Id = 'GameDVR' }) }
                        Complete-ZenBatch @{ Items = $ZenSync.Progress.Items; States = $null; Reboot = $false } $null @{ Apply = $false; Title = 'Revirtiendo todos los cambios' }
                    }
                    'dialog' { Start-ZenProfile 'competitive'; if ($ui.OverlayDialog.Visibility -ne 'Visible') { Show-ZenDialog -Title 'Perfil Competitivo' -Text 'Vista previa' -Items @(@{ Text = 'Modo Juego de Windows'; Sub = 'Impacto alto · Seguro'; Checked = $true; Value = 1 }, @{ Text = 'Desactivar Game DVR'; Sub = 'Impacto alto · Seguro'; Checked = $true; Value = 2 }) } }
                    'assistant' { Open-ZenAssistant; Send-ZenAsst 'Quiero más FPS en Valorant' }
                    # diálogos de confirmación: solo se muestran, en vista previa nunca se pulsa «Aceptar»
                    'shaderdlg' { $a = $script:IsAdmin; $script:IsAdmin = $true; Start-ZenClean @('usertemp', 'shader'); $script:IsAdmin = $a }
                    'tweakdlg' { $a = $script:IsAdmin; $script:IsAdmin = $true; Show-ZenPage 'optimize'; Invoke-ZenTweakToggle 'HVCI' $true; $script:IsAdmin = $a }
                    'moddlg' { $a = $script:IsAdmin; $script:IsAdmin = $true; Show-ZenPage 'optimize'; Invoke-ZenTweakToggle 'SvcSysMain' $true; $script:IsAdmin = $a }
                    'netdlg' { $a = $script:IsAdmin; $script:IsAdmin = $true; Show-ZenPage 'network'; Start-ZenNetTool 'winsock'; $script:IsAdmin = $a }
                    'edit' { Show-ZenPage 'dashboard'; Set-ZenDashEdit $true }
                    'dragtest' {
                        # simula arrastrar «Acciones rápidas» hasta arriba a la derecha (sin soltar: se ve el marcador)
                        Show-ZenPage 'dashboard'; Set-ZenDashEdit $true
                        $it = $script:DashItems['quick']; $el = $script:W['quick'].Root
                        $script:Drag = @{ Id = 'quick'; Resize = $false; Start = [Windows.Point]::new(10, 10); L = $it.X * $script:DashColW; T = [double]$it.Y; W = $it.W; Moved = $false; Key = ''; Preview = $null }
                        $script:FakeP = [Windows.Point]::new(10 - 30, 10 - $it.Y + 40)
                        $ev = [pscustomobject]@{ LeftButton = 'Pressed' } | Add-Member -MemberType ScriptMethod -Name GetPosition -Value { param($r) $script:FakeP } -PassThru
                        Move-ZenDashDrag $el $ev
                    }
                    # ---- 2.6
                    'estimate' { Show-ZenPage 'estimate' }
                    'estsearch' { Show-ZenPage 'estimate'; $ui.EstSearch.Text = 'call of duty' }
                    'gmcard' { Show-ZenPage 'games' }
                    'toolsx' { Show-ZenPage 'tools'; Show-ZenPollResult @(498, 512, 2400, 4.2); $ui.SensIn.Text = '0,4' }
                    'diagx' { Show-ZenPage 'diag' }
                    'startupx' { Show-ZenPage 'startup' }
                    'uninstallx' { Show-ZenPage 'uninstall' }
                    'settingsx' { Show-ZenPage 'settings' }
                    'smartopt' { $a = $script:IsAdmin; $script:IsAdmin = $true; Show-ZenPage 'dashboard'; Start-ZenSmartOptimize; $script:IsAdmin = $a }
                    'trialdlg' { $a = $script:IsAdmin; $script:IsAdmin = $true; Show-ZenPage 'optimize'; Invoke-ZenTweakToggle 'FSO' $true; $script:IsAdmin = $a }
                    'livex' {
                        $now = Get-Date
                        Add-ZenChange 'apply' 'Optimizar según tu PC: 6 ajuste(s) aplicados.' @('GameDVR')
                        $mk = { param($m, $avg, $low, $st) @{ Date = $now.AddMinutes($m).ToString('s'); Minutes = 18; Avg = $avg; Low1 = $low; Low01 = $low - 20; Min = $low - 30; Max = $avg + 60; Cpu = 70; Gpu = 60; TempMax = 71; Bottleneck = 'Procesador al límite'; Stutters = $st; StutterTop = 'Steam (descarga o actualización) (4), el propio juego (2)'; StutterList = @(@{ Time = '21:14:05'; Ms = 96; Count = 1; Text = 'Steam (descarga o actualización) usaba el disco (85 MB/s)' }, @{ Time = '21:20:41'; Ms = 61; Count = 2; Text = 'sin culpable externo: probablemente el propio juego (carga de mapa, shaders o recolector de memoria)' }); CpuTempMax = 78; Throttle = ''; RamCleans = 0; RamFreed = 0; MemPressure = 0; BottleShare = @{ cpu = 62; gpu = 8; cap = 4; balanced = 26 }; StutterKinds = @{ disk = 2; game = 1 }; GameMode = @('juego en prioridad alta', '5 apps de fondo con menos prioridad', '3 servicios en pausa')
                            Timeline = @(for ($q = 0; $q -lt 200; $q++) { $f = 200 + 25 * [math]::Sin($q / 9) - $(if ($q % 47 -eq 0) { 90 } else { 0 }); ,@(($q * 5), [math]::Round($f), [math]::Round(1000 / $f, 1), [math]::Round(80 + 10 * [math]::Sin($q / 7)), [math]::Round(55 + 8 * [math]::Cos($q / 11)), 62, [math]::Round(66 + $q / 40), $(if ($q % 47 -eq 0) { 85 } else { [math]::Round(2 + 3 * [math]::Abs([math]::Sin($q))) }), $(if ($q % 47 -eq 0) { 1 } else { 0 })) }) } }
                        $fake = @{ Name = 'VALORANT'; Path = 'C:\Riot Games\VALORANT\live\VALORANT.exe'; Process = 'VALORANT-Win64-Shipping'; Source = 'Riot'; Profile = @{}; Sessions = @((& $mk -2900 212 128 11), (& $mk -1500 220 131 9), (& $mk 1 236 152 3), (& $mk 2 241 149 2)) }
                        $script:Games = @($fake) + @($script:Games)
                        Show-ZenPage 'live'
                    }
                    'sessiondlg' { Show-ZenPage 'live'; $g = @($script:Games)[0]; if ($g -and @($g.Sessions).Count) { Show-ZenSessionDetail $g.Name @($g.Sessions)[-1] } }
                    'sessionflow' {
                        $np = Start-Process notepad.exe -PassThru -WindowStyle Minimized
                        Start-Sleep -Milliseconds 600
                        $fg = @{ Name = 'Juego de prueba'; Path = 'C:\Windows
otepad.exe'; Process = 'notepad'; Source = 'x'; Profile = @{ Overlay = $false }; Sessions = @() }
                        Start-ZenSession $fg $np.Id
                        for ($k = 0; $k -lt 12; $k++) { Update-ZenSessionTick }
                        Stop-ZenSession
                        Stop-Process -Id $np.Id -Force -ErrorAction SilentlyContinue
                        Show-ZenPage 'live'
                    }
                    'optlatency' { Show-ZenPage 'optimize'; Select-ZenOptTab 'latency' }
                    'optnetwork' { Show-ZenPage 'optimize'; Select-ZenOptTab 'network' }
                    'optwindows' { Show-ZenPage 'optimize'; Select-ZenOptTab 'windows' }
                    'optprivacy' { Show-ZenPage 'optimize'; Select-ZenOptTab 'privacy' }
                    'ramdlg' { $a = $script:IsAdmin; $script:IsAdmin = $true; Show-ZenPage 'cleaner'; Start-ZenRamClean 'standby'; $script:IsAdmin = $a }
                    'profdlg' { $a = $script:IsAdmin; $script:IsAdmin = $true; Show-ZenPage 'dashboard'; Start-ZenProfile 'competitive'; $script:IsAdmin = $a }
                    'revertdlg' { Show-ZenPage 'settings'; Start-ZenRevertAll }
                    'footdlg' { $a = $script:IsAdmin; $script:IsAdmin = $true; Show-ZenPage 'settings'; Start-ZenRemoveFootprint; $script:IsAdmin = $a }
                    'labpage' { Show-ZenPage 'lab' }
                    'animtest' {
                        Show-ZenPage 'diag'
                        foreach ($ms in 120, 900) {
                            $tp = New-Object Windows.Threading.DispatcherTimer; $tp.Interval = [TimeSpan]::FromMilliseconds($ms); $tp.Tag = $ms
                            $tp.Add_Tick({ param($s) $s.Stop(); $pn = $script:PageEls['diag'].Content; $ops = @($pn.Children | Select-Object -First 4 | ForEach-Object { '{0:N2}' -f $_.Opacity }); Write-ZenLog "Prueba animación a los $($s.Tag) ms: opacidad de las tarjetas = $($ops -join ' · ')" 'info' })
                            $tp.Start()
                        }
                    }
                    'purple' { Set-ZenAccent 'purple'; Show-ZenPage 'dashboard' }
                    'green' { Set-ZenAccent 'green'; Show-ZenPage 'live' }
                    'prepdlg' { $a = $script:IsAdmin; $script:IsAdmin = $true; Show-ZenPage 'games'; Start-ZenPrepAndExit; $script:IsAdmin = $a }
                    'modeswap' { Show-ZenPage 'settings'; $ui.InfoAdv.IsChecked = $true; $ui.InfoSimple.IsChecked = $true; Write-ZenLog "Prueba nivel: simple visible=$($ui.InfoSimple.Visibility) avanzado visible=$($ui.InfoAdv.Visibility) modo=$($script:Settings.InfoMode)" 'info' }
                    'sessdetail' { Show-ZenPage 'live'; $g = @($script:Games | Where-Object { @($_.Sessions).Count -ge 2 })[0]; if ($g) { Show-ZenSessionDetail $g.Name (@($g.Sessions | Sort-Object { [datetime]$_.Date })[-1]) } }
                    'optmax' { $a = $script:IsAdmin; $script:IsAdmin = $true; Show-ZenPage 'optimize'; Start-ZenOptMode 'max'; $script:IsAdmin = $a }
                    'optsheet' { $script:Settings.InfoMode = 'advanced'; Show-ZenPage 'optimize'; Show-ZenTweakSheet 'GameDVR' }
                    'explain' { $script:Settings.InfoMode = 'advanced'; Show-ZenPage 'live'; Show-ZenExplain 'low1' }
                    'dataissues' { Show-ZenPage 'dashboard'; Show-ZenDataIssues }
                    'labguide' { Show-ZenPage 'lab'; Show-ZenLabGuide }
                    'labdetail' { Show-ZenPage 'lab'; Show-ZenLabDetail (@(Get-ZenLabResults | Sort-Object { $_.Date })[-1]) }
                    'netpage' { Show-ZenPage 'network'; $script:Settings.NetLast = @{ Date = (Get-Date).ToString('s'); Router = @{ Received = 25; Avg = 0.4; Jitter = 0.1; Loss = 0 }; Internet = @{ Received = 25; Avg = 10.5; Jitter = 1.8; Loss = 0 }; LoadedDown = @{ Avg = 10.6; Mbps = 41.8 }; LoadedUp = @{ Avg = 10.1; Mbps = 45.2 }; BloatValid = $true; Bloat = 'A+'; BloatMs = 0; Adapter = @{ Desc = 'Intel(R) Ethernet Connection (7) I219-V'; Speed = '100 Mbps'; DriverDate = '21/06/2021' }; Findings = @(@{ Sev = 'ok'; Where = 'Conexión'; Title = 'Tu conexión está bien para jugar'; Text = 'Red local estable, sin pérdida y bufferbloat A+.'; Conf = 'alta' }, @{ Sev = 'info'; Where = 'Cable'; Title = 'El enlace va a 100 Mbps'; Text = 'Tu tarjeta admite 1 Gbps. Un enlace a 100 Mbps suele indicar un cable dañado o CAT5.'; Conf = 'media' }) }; Show-ZenNetResult $script:Settings.NetLast }
                    'bloat' { Show-ZenPage 'tools'; Start-ZenBloatScan; $ui.BtnBloatScan.BringIntoView() }
                    'reportx' { $p = Join-Path $Preview 'informe.html'; Export-ZenHtmlReport $script:Inventory $script:Diagnostics $script:TweakStates $p (Get-ZenReportExtraHtml) $script:ScoreValue | Out-Null; Show-ZenPage 'tools' }
                    'whatsnew26' { Show-ZenPage 'dashboard'; Show-ZenWhatsNew '2.5.4' }
                    'whatsnew' { Show-ZenPage 'dashboard'; Show-ZenWhatsNew '2.4.0' }
                    'whatsnew52' { Show-ZenPage 'dashboard'; Show-ZenWhatsNew '2.5.2' }
                    'dragdone' { if ($script:Drag) { Complete-ZenDashDrag $script:W[$script:Drag.Id].Root } }
                    'importdlg' {
                        Show-ZenPage 'settings'
                        $exp = Export-ZenConfigText $script:TweakStates $script:Settings $script:Games $script:Inventory
                        [IO.File]::WriteAllText((Join-Path $Preview 'export.txt'), $exp)
                        $cfg = ConvertFrom-ZenConfigText $exp
                        [IO.File]::WriteAllText((Join-Path $Preview 'export-decoded.json'), ($cfg | ConvertTo-Json -Depth 8))
                        $cfg.Tweaks = @($cfg.Tweaks) + @('HVCI', 'SvcSysMain', 'TimerRes', 'FSO', 'Nagle')
                        $cfg.Games = @(@{ Name = 'VALORANT'; Process = 'VALORANT-Win64-Shipping'; HighPriority = $true; GpuHigh = $true; NoFso = $false; Boost = $true; CloseApps = $true; Overlay = $true })
                        $cfg.BoostApps = @('Discord', 'chrome', 'Spotify'); $cfg.Settings.Accent = 'purple'
                        foreach ($tid in 'GameDVR', 'GameMode') { $script:TweakStates[$tid] = 'off' }
                        $cfg.Tweaks = @($cfg.Tweaks) + @('GameDVR', 'GameMode')
                        Start-ZenConfigImport ($cfg | ConvertTo-Json -Depth 8 -Compress)
                    }
                    'asstai' {
                        $script:AiUrlOverride = 'https://preview.workers.dev'; $script:Settings.AiDay = (Get-Date).ToString('yyyy-MM-dd'); $script:Settings.AiCount = 7
                        [IO.File]::WriteAllText((Join-Path $Preview 'ai-context.txt'), (Get-ZenAiContext), (New-Object Text.UTF8Encoding $true))
                        Open-ZenAssistant; Update-ZenAiQuota
                        Add-ZenAsstUser '¿Qué es XMP y me conviene activarlo?'
                        Add-ZenAsstRich "**XMP** es un perfil guardado en tus memorias RAM que les permite funcionar a su velocidad anunciada en lugar de la básica.`n`nEn tu PC:`n- Tus 3 módulos ya van a **2400 MT/s**, el máximo del Kingston.`n- Son de marcas distintas, así que activar XMP podría impedir que arranque.`n`nConclusión: **no te aporta nada ahora**. Lo que más te ayudaría es dejar 2 módulos iguales en dual channel (lo ves en *Componentes*)."
                    }
                    'upddlg' { Show-ZenPage 'settings'; Show-ZenUpdateDialog @{ Version = '2.4.0'; Size = 690000; Notes = "- Nuevo actualizador automático`n- Temperaturas en una sola tarjeta`n- Dual channel en Componentes" } }
                    'sheetrl' { Show-ZenPage 'games'; $g = @($script:Games | Where-Object { $_.Name -match 'Rocket' }) | Select-Object -First 1; if (-not $g) { $g = New-ZenGameRecord 'Rocket League' 'C:\Games\rocketleague\Binaries\Win64\RocketLeague.exe' 'Epic Games' }; Open-ZenGameSheet $g }
                    'purple' { Set-ZenAccent 'purple'; Show-ZenPage 'dashboard' }
                    'green' { Set-ZenAccent 'green'; Show-ZenPage 'settings' }
                    'small' { Set-ZenAccent 'none'; $window.Width = 1100; $window.Height = 640; Show-ZenPage 'dashboard' }
                    'sheet' { Show-ZenPage 'games'; $g = @($script:Games) | Select-Object -First 1; if (-not $g) { $g = New-ZenGameRecord 'VALORANT' 'C:\Riot Games\VALORANT\live\ShooterGame\Binaries\Win64\VALORANT-Win64-Shipping.exe' 'Riot Games' }; Open-ZenGameSheet $g }
                    default { Set-ZenDashEdit $false; Close-ZenAssistant; Show-ZenPage $pg }
                }
                $script:PvTimer.Interval = [TimeSpan]::FromSeconds($(if ($pg -in 'assistant', 'cleaner', 'uninstall', 'startup', 'processes', 'hardware', 'estimate', 'network', 'livex') { 8 } else { 2.5 }))
            } catch {
                [IO.File]::AppendAllText((Join-Path $Preview 'preview-error.txt'), "$($_.Exception.Message)`r`n$($_.ScriptStackTrace)`r`n")
                $script:PvTimer.Stop(); $window.Close()
            }
        })
    $window.Add_ContentRendered({ $script:PvTimer.Start() })
}

# ----------------------------------------------------------------------------- ejecutar
[void]$window.ShowDialog()
foreach ($j in @($script:Jobs)) { try { [void]$j.PS.BeginStop($null, $null) } catch { } }
try { $script:PoolSerial.Dispose() } catch { }
try { $script:PoolPar.Dispose() } catch { }
