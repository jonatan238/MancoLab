# =============================================================================
#  MancoLab - Interfaz: núcleo (temas, vidrio, toasts, diálogos, tareas en
#  segundo plano, navegación y búsqueda global)
# =============================================================================

function X([object]$s) { [System.Security.SecurityElement]::Escape([string]$s) }
function G([string]$Hex) { [string][char][Convert]::ToInt32($Hex, 16) }

function New-ZenUi([string]$Xaml) {
    $Xaml = $Xaml.Trim()
    if ($Xaml -notmatch '^<\w+[^>]*xmlns=') {
        $Xaml = $Xaml -replace '^<(\w+)', '<$1 xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"'
    }
    return [Windows.Markup.XamlReader]::Parse($Xaml)
}

function Set-ZenRes($El, $Prop, [string]$Key) { $El.SetResourceReference($Prop, $Key) }
function Get-ZenRes([string]$Key) { $window.FindResource($Key) }

function Start-ZenAnim($Target, $Prop, [double]$From, [double]$To, [int]$Ms = 260) {
    if ($script:NoAnim) { $Target.BeginAnimation($Prop, $null); $Target.SetValue($Prop, $To); return }
    $a = New-Object Windows.Media.Animation.DoubleAnimation
    if (-not [double]::IsNaN($From)) { $a.From = $From }
    $a.To = $To
    $a.Duration = New-Object Windows.Duration ([TimeSpan]::FromMilliseconds($Ms))
    $ease = New-Object Windows.Media.Animation.CubicEase
    $ease.EasingMode = [Windows.Media.Animation.EasingMode]::EaseOut
    $a.EasingFunction = $ease
    $Target.BeginAnimation($Prop, $a)
}

# Entrada escalonada y sutil de los elementos de un panel (aparecen uno tras otro).
# Usa fotogramas clave que arrancan ya en 0, así nada parpadea antes de su turno, y al
# terminar la animación se suelta (FillBehavior Stop) para no bloquear la opacidad.
function New-ZenKeyAnim([double]$From, [double]$To, [int]$DelayMs, [int]$Ms) {
    $a = New-Object Windows.Media.Animation.DoubleAnimationUsingKeyFrames
    [void]$a.KeyFrames.Add((New-Object Windows.Media.Animation.DiscreteDoubleKeyFrame $From, ([Windows.Media.Animation.KeyTime]::FromTimeSpan([TimeSpan]::Zero))))
    if ($DelayMs -gt 0) { [void]$a.KeyFrames.Add((New-Object Windows.Media.Animation.DiscreteDoubleKeyFrame $From, ([Windows.Media.Animation.KeyTime]::FromTimeSpan([TimeSpan]::FromMilliseconds($DelayMs))))) }
    $k = New-Object Windows.Media.Animation.EasingDoubleKeyFrame $To, ([Windows.Media.Animation.KeyTime]::FromTimeSpan([TimeSpan]::FromMilliseconds($DelayMs + $Ms)))
    $e = New-Object Windows.Media.Animation.CubicEase; $e.EasingMode = 'EaseOut'; $k.EasingFunction = $e
    [void]$a.KeyFrames.Add($k)
    $a.FillBehavior = 'Stop'
    return $a
}
function Start-ZenStagger($Panel, [int]$Max = 14, [int]$Step = 30) {
    if ($script:NoAnim -or -not $Panel) { return }
    $i = 0
    foreach ($c in @($Panel.Children)) {
        if ($i -ge $Max) { break }
        if ($c.Visibility -ne 'Visible') { continue }
        $tt = $c.RenderTransform
        if (-not ($tt -is [Windows.Media.TranslateTransform]) -or $tt.IsFrozen) { $tt = New-Object Windows.Media.TranslateTransform; $c.RenderTransform = $tt }
        $c.BeginAnimation([Windows.UIElement]::OpacityProperty, (New-ZenKeyAnim 0 1 ($i * $Step) 240))
        $tt.BeginAnimation([Windows.Media.TranslateTransform]::YProperty, (New-ZenKeyAnim 8 0 ($i * $Step) 300))
        $i++
    }
}

# ----------------------------------------------------------------------------- registro central de clics
$script:ClickMap = @{}
$script:ClickSeq = 0
$script:ClickHandler = [System.Windows.RoutedEventHandler] {
    param($s, $e)
    $a = $script:ClickMap[[string]$s.Uid]
    if ($a) {
        try { & $a $s $e }
        catch {
            Write-ZenLog "Error en la interfaz: $($_.Exception.Message)" 'error'
            Show-ZenToast "Error: $($_.Exception.Message)" 'error'
        }
    }
}
function Add-ZenClick($Ctrl, [scriptblock]$Action) {
    if (-not $Ctrl) { return }
    $script:ClickSeq++
    $Ctrl.Uid = "zc$($script:ClickSeq)"
    $script:ClickMap[$Ctrl.Uid] = $Action
    $Ctrl.Add_Click($script:ClickHandler)
}

# ----------------------------------------------------------------------------- estado global
$script:Inventory = $null
$script:TweakStates = @{}
$script:Diagnostics = @()
$script:DiagReady = $false
$script:Settings = Read-ZenSettings
$script:NoAnim = -not [bool]$script:Settings.Animations
$script:Games = @(Read-ZenGames)
$script:BoostActive = $false
$script:BoostPrevScheme = $null
$script:RebootPending = $false
$script:CurrentPage = 'dashboard'
$script:Tick = 0
$script:LogFile = Join-Path (Get-ZenDataDir) 'mancolab.log'
$script:EffectiveTheme = 'dark'
$script:LastProcs = @()

# ----------------------------------------------------------------------------- usuario, saludo y escala
# Nombre visible de quien usa el PC: el de la pantalla de inicio de sesión (sirve también con
# cuentas Microsoft y cuando se eleva con otra cuenta de administrador); si no, el de Windows.
function Get-ZenUserName {
    # capturas para el README: nombre de ejemplo en vez del real (solo en vista previa)
    if ($script:PreviewMode -and $env:MANCOLAB_PVNAME) { return [string]$env:MANCOLAB_PVNAME }
    $n = ''
    try { $n = [string](Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Authentication\LogonUI' -Name LastLoggedOnDisplayName -ErrorAction Stop).LastLoggedOnDisplayName } catch { }
    if (-not $n.Trim()) { $n = [string]$env:USERNAME }
    if (-not $n.Trim()) { $n = [Environment]::UserName }
    if (-not $n.Trim()) { $n = 'Jugador' }
    return $n.Trim()
}
function Set-ZenUserName([string]$Name) {
    $script:UserFull = $Name
    $script:UserFirst = ($Name -split '\s+')[0]
    $ui.UserName.Text = $Name
    $parts = @($Name -split '\s+' | Where-Object { $_ })
    $ui.UserInitials.Text = $(if ($parts.Count -ge 2) { "$($parts[0][0])$($parts[1][0])" } else { $Name.Substring(0, [math]::Min(2, $Name.Length)) }).ToUpper()
    Update-ZenGreeting
}
function Update-ZenGreeting {
    $hour = (Get-Date).Hour
    $saludo = $(if ($hour -lt 6) { 'Buenas noches' } elseif ($hour -lt 13) { 'Buenos días' } elseif ($hour -lt 20) { 'Buenas tardes' } else { 'Buenas noches' })
    $ui.Greeting.Text = $(if ($script:UserFirst) { "$saludo, $($script:UserFirst)." } else { "$saludo." })
}

# al maximizar, Windows deja el borde fuera de la pantalla: se compensa según el DPI
function Update-ZenWinState {
    $rb = [Windows.SystemParameters]::WindowResizeBorderThickness
    if ($window.WindowState -eq 'Maximized') { $ui.WinBorder.Margin = New-Object Windows.Thickness ($rb.Left + 3), ($rb.Top + 3), ($rb.Right + 3), ($rb.Bottom + 3); $ui.BtnMax.Content = G 'E923' }
    else { $ui.WinBorder.Margin = New-Object Windows.Thickness 0; $ui.BtnMax.Content = G 'E922' }
}

# Diseño pensado para 1180x720 (en píxeles de Windows). Si la ventana es más chica, todo se
# reduce en proporción (mínimo 70 %) para que nada quede cortado en netbooks o con zoom alto.
function Update-ZenScale {
    if (-not $script:UiScale) { return }
    $w = $window.ActualWidth; $h = $window.ActualHeight
    if ($w -le 0 -or $h -le 0) { return }
    $s = [math]::Min(1.0, [math]::Min($w / 1180.0, $h / 720.0))
    $s = [math]::Round([math]::Max(0.7, $s), 3)
    if ([math]::Abs($script:UiScale.ScaleX - $s) -gt 0.004) { $script:UiScale.ScaleX = $s; $script:UiScale.ScaleY = $s }
    # en pantallas bajas la tarjeta de Boost del menú lateral se oculta para que entre todo el menú
    $ui.PromoCard.Visibility = $(if ($script:Settings.PromoHidden -or ($h / $s) -lt 800) { 'Collapsed' } else { 'Visible' })
}

# ----------------------------------------------------------------------------- tema y vidrio
function Get-ZenWindowsLight { [int](Read-ZenReg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize' 'AppsUseLightTheme').Value -eq 1 }

function Set-ZenTheme([string]$Mode, [switch]$Save) {
    $eff = $Mode
    if ($Mode -eq 'system') { $eff = $(if (Get-ZenWindowsLight) { 'light' } else { 'dark' }) }
    if ($eff -ne 'light') { $eff = 'dark' }
    $file = Join-Path $ZenRoot ("src\Theme.{0}.xaml" -f $(if ($eff -eq 'light') { 'Light' } else { 'Dark' }))
    $dict = [Windows.Markup.XamlReader]::Parse([IO.File]::ReadAllText($file, [Text.Encoding]::UTF8))
    $md = $window.Resources.MergedDictionaries
    if ($md.Count -gt 0) { $md[0] = $dict } else { $md.Add($dict) }
    $script:EffectiveTheme = $eff
    $ui.BtnTheme.Content = G $(if ($eff -eq 'light') { 'E708' } else { 'E706' })
    if ($Save) { $script:Settings.Theme = $Mode; Save-ZenJson 'settings.json' $script:Settings }
    Set-ZenAccent ([string]$script:Settings.Accent)
    Update-ZenGlass
    foreach ($n in 'ThemeDark', 'ThemeLight', 'ThemeSystem') { if ($ui[$n] -and [string]$ui[$n].Tag -eq $Mode) { $ui[$n].IsChecked = $true } }
}

# Temas de color: el fondo sigue negro (o claro) y solo cambian los bordes finos, el indicador
# del menú y los acentos. Los pinceles se ponen en la ventana y tapan a los del tema base.
$script:ZenAccents = [ordered]@{
    none   = @('Grafito', '')
    purple = @('Morado', '#A78BFA')
    blue   = @('Azul', '#4D8DFF')
    cyan   = @('Cian', '#22D3EE')
    green  = @('Verde', '#34D399')
    red    = @('Rojo', '#F2555A')
    gold   = @('Dorado', '#F5C451')
}
function Set-ZenAccent([string]$Key, [switch]$Save) {
    if (-not $script:ZenAccents.Contains($Key)) { $Key = 'none' }
    foreach ($k in 'LineBrush', 'LineHiBrush', 'AccentBrush', 'NavActiveBrush') { if ($window.Resources.Contains($k)) { $window.Resources.Remove($k) } }
    $hex = $script:ZenAccents[$Key][1]
    if ($hex) {
        $c = [Windows.Media.ColorConverter]::ConvertFromString($hex)
        $light = ($script:EffectiveTheme -eq 'light')
        $mk = { param([byte]$a) [Windows.Media.Color]::FromArgb($a, $c.R, $c.G, $c.B) }
        $line = New-Object Windows.Media.SolidColorBrush (& $mk $(if ($light) { 0x70 } else { 0x55 })); $line.Freeze()
        $hi = New-Object Windows.Media.LinearGradientBrush
        $hi.StartPoint = '0,0'; $hi.EndPoint = '0,1'
        $hi.GradientStops.Add((New-Object Windows.Media.GradientStop (& $mk $(if ($light) { 0xD0 } else { 0xC0 })), 0))
        $hi.GradientStops.Add((New-Object Windows.Media.GradientStop (& $mk $(if ($light) { 0x80 } else { 0x60 })), 1))
        $hi.Freeze()
        $acc = New-Object Windows.Media.SolidColorBrush $c; $acc.Freeze()
        $nav = New-Object Windows.Media.SolidColorBrush (& $mk 0x1F); $nav.Freeze()
        # .Add (llamada a método) entrega el pincel real a WPF; con el indexador llega envuelto
        $window.Resources.Add('LineBrush', $line); $window.Resources.Add('LineHiBrush', $hi)
        $window.Resources.Add('AccentBrush', $acc); $window.Resources.Add('NavActiveBrush', $nav)
    }
    $script:Settings.Accent = $Key
    if ($Save) { Save-ZenJson 'settings.json' $script:Settings }
    if ($ui.AccentPanel) { foreach ($rb in $ui.AccentPanel.Children) { if ([string]$rb.Tag -eq $Key) { $rb.IsChecked = $true } } }
}

function Update-ZenGlass {
    $hwnd = (New-Object Windows.Interop.WindowInteropHelper $window).Handle
    if ($hwnd -eq [IntPtr]::Zero) { return }
    $dark = ($script:EffectiveTheme -ne 'light')
    $build = [Environment]::OSVersion.Version.Build
    $want = ($script:Settings.Glass -and $build -ge 22621 -and -not $script:PreviewMode)
    $wc = New-Object System.Windows.Shell.WindowChrome
    $wc.CaptionHeight = 52; $wc.ResizeBorderThickness = New-Object Windows.Thickness 6; $wc.CornerRadius = New-Object Windows.CornerRadius 0; $wc.UseAeroCaptionButtons = $false
    $src = [Windows.Interop.HwndSource]::FromHwnd($hwnd)
    $ok = $false
    if ($want) {
        $wc.GlassFrameThickness = New-Object Windows.Thickness -1
        [System.Windows.Shell.WindowChrome]::SetWindowChrome($window, $wc)
        $window.Background = [Windows.Media.Brushes]::Transparent
        if ($src) { $src.CompositionTarget.BackgroundColor = [Windows.Media.Colors]::Transparent }
        # WindowChrome no siempre extiende el vidrio a toda la ventana: se hace explícitamente,
        # si no el acrílico queda tapado y solo se ve un gris
        [void][MancoLab.Native]::ExtendFrame($hwnd, $true)
        $ok = [MancoLab.Native]::StyleWindow($hwnd, $dark, 3)
    }
    if ($ok) {
        Set-ZenRes $ui.WinBorder ([Windows.Controls.Border]::BackgroundProperty) 'BgTintBrush'
    } else {
        $wc.GlassFrameThickness = New-Object Windows.Thickness 0
        [System.Windows.Shell.WindowChrome]::SetWindowChrome($window, $wc)
        [void][MancoLab.Native]::ExtendFrame($hwnd, $false)
        Set-ZenRes $window ([Windows.Controls.Control]::BackgroundProperty) 'BgBrush'
        Set-ZenRes $ui.WinBorder ([Windows.Controls.Border]::BackgroundProperty) 'BgBrush'
        [void][MancoLab.Native]::StyleWindow($hwnd, $dark, $(if ($build -ge 22621) { 1 } else { -1 }))
    }
}

# ----------------------------------------------------------------------------- toast
$script:ToastTimer = New-Object Windows.Threading.DispatcherTimer
$script:ToastTimer.Interval = [TimeSpan]::FromSeconds(4)
$script:ToastTimer.Add_Tick({
        $script:ToastTimer.Stop()
        Start-ZenAnim $ui.Toast ([Windows.UIElement]::OpacityProperty) 1 0 220
        $script:ToastHide = New-Object Windows.Threading.DispatcherTimer
        $script:ToastHide.Interval = [TimeSpan]::FromMilliseconds(240)
        $script:ToastHide.Add_Tick({ $script:ToastHide.Stop(); if ($ui.Toast.Opacity -lt 0.05) { $ui.Toast.Visibility = 'Collapsed' } })
        $script:ToastHide.Start()
    })

function Show-ZenToast([string]$Msg, [string]$Kind = 'ok') {
    $map = @{ ok = @('E73E', 'OkBrush'); info = @('E946', 'TextBrush'); warn = @('E7BA', 'WarnBrush'); error = @('E783', 'ErrBrush') }
    $m = $map[$Kind]; if (-not $m) { $m = $map.info }
    $ui.ToastIcon.Text = G $m[0]
    Set-ZenRes $ui.ToastIcon ([Windows.Controls.TextBlock]::ForegroundProperty) $m[1]
    $ui.ToastText.Text = $Msg
    $ui.Toast.Visibility = 'Visible'
    Start-ZenAnim $ui.Toast ([Windows.UIElement]::OpacityProperty) 0 1 180
    Start-ZenAnim $ui.Toast.RenderTransform ([Windows.Media.TranslateTransform]::YProperty) 16 0 300
    $script:ToastTimer.Stop(); $script:ToastTimer.Start()
}

# ----------------------------------------------------------------------------- diálogo (opcionalmente con lista de casillas)
$script:Dlg = @{ OnOk = $null; OnCancel = $null; Ctx = $null; Left = 0; CancelText = ''; Checks = @() }
$script:DlgTimer = New-Object Windows.Threading.DispatcherTimer
$script:DlgTimer.Interval = [TimeSpan]::FromSeconds(1)
$script:DlgTimer.Add_Tick({
        $script:Dlg.Left--
        if ($script:Dlg.Left -le 0) { Close-ZenDialog 'cancel'; return }
        $ui.DlgCancel.Content = "$($script:Dlg.CancelText) ($($script:Dlg.Left))"
    })

function Show-ZenDialog {
    param([string]$Title, [string]$Text, [string]$Ok = 'Aceptar', [string]$Cancel = 'Cancelar', [string]$Kind = 'warn',
        [scriptblock]$OnOk, [scriptblock]$OnCancel, $Context, [int]$Countdown = 0, [object[]]$Items,
        [object[]]$Details, [string]$Ack)
    $map = @{ warn = @('E7BA', 'WarnBrush'); info = @('E946', 'TextBrush'); danger = @('E7BA', 'ErrBrush'); ok = @('E73E', 'OkBrush'); bolt = @('E945', 'TextBrush'); trash = @('E74D', 'ErrBrush') }
    $m = $map[$Kind]; if (-not $m) { $m = $map.warn }
    $ui.DlgIcon.Text = G $m[0]
    Set-ZenRes $ui.DlgIcon ([Windows.Controls.TextBlock]::ForegroundProperty) $m[1]
    $ui.DlgTitle.Text = $Title
    $ui.DlgText.Text = $Text
    $ui.DlgText.Visibility = $(if ($Text) { 'Visible' } else { 'Collapsed' })
    $ui.DlgOk.Content = $Ok
    $ui.DlgCancel.Content = $Cancel
    $ui.DlgCancel.Visibility = $(if ($Cancel) { 'Visible' } else { 'Collapsed' })
    # secciones explicativas: @( @('Qué hace', 'texto'), @('Riesgo', 'texto', 'warn'), ... )
    $ui.DlgDetails.Children.Clear()
    if ($Details -and $Details.Count) {
        $icons = @{ what = 'E946'; feel = 'E7B3'; warn = 'E7BA'; undo = 'E7A7'; ok = 'E73E' }
        foreach ($d in $Details) {
            $k = $(if ($d.Count -ge 3) { [string]$d[2] } else { 'what' })
            if (-not $icons.ContainsKey($k)) { $k = 'what' }
            $brush = $(if ($k -eq 'warn') { 'WarnBrush' } elseif ($k -eq 'ok') { 'OkBrush' } else { 'Text2Brush' })
            $el = New-ZenUi @"
<Grid Margin="0,0,0,12">
  <Grid.ColumnDefinitions><ColumnDefinition Width="26"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
  <TextBlock Text="&#x$($icons[$k]);" FontFamily="{DynamicResource IconFont}" FontSize="13" Foreground="{DynamicResource $brush}" Margin="0,2,0,0"/>
  <StackPanel Grid.Column="1">
    <TextBlock Text="$(X $d[0])" FontSize="12" FontWeight="SemiBold" Foreground="{DynamicResource TextBrush}"/>
    <TextBlock Text="$((X $d[1]) -replace "`r?`n", '&#10;')" FontSize="12.5" LineHeight="18" TextWrapping="Wrap" Foreground="{DynamicResource Text2Brush}" Margin="0,2,0,0"/>
  </StackPanel>
</Grid>
"@
            [void]$ui.DlgDetails.Children.Add($el)
        }
        $ui.DlgDetailsBox.Visibility = 'Visible'
    } else { $ui.DlgDetailsBox.Visibility = 'Collapsed' }
    # casilla "lo entiendo": el botón principal queda bloqueado hasta marcarla
    if ($Ack) {
        $ui.DlgAckText.Text = $Ack
        $ui.DlgAck.IsChecked = $false
        $ui.DlgAck.Visibility = 'Visible'
        $ui.DlgOk.IsEnabled = $false
    } else { $ui.DlgAck.Visibility = 'Collapsed'; $ui.DlgOk.IsEnabled = $true }
    $ui.DlgList.Children.Clear()
    $script:Dlg.Checks = @()
    if ($Items -and $Items.Count) {
        foreach ($it in $Items) {
            $el = New-ZenUi @"
<CheckBox Style="{DynamicResource Check}" IsChecked="$(if ($it.Checked) { 'True' } else { 'False' })" Margin="0,5">
  <StackPanel>
    <TextBlock Text="$(X $it.Text)" TextWrapping="Wrap" MaxWidth="390" Foreground="{DynamicResource TextBrush}"/>
    <TextBlock Text="$(X $it.Sub)" TextWrapping="Wrap" MaxWidth="390" FontSize="11" Foreground="{DynamicResource Text3Brush}" Visibility="$(if ($it.Sub) { 'Visible' } else { 'Collapsed' })"/>
  </StackPanel>
</CheckBox>
"@
            $script:Dlg.Checks += @{ Box = $el; Value = $it.Value }
            [void]$ui.DlgList.Children.Add($el)
        }
        $ui.DlgListBox.Visibility = 'Visible'
    } else { $ui.DlgListBox.Visibility = 'Collapsed' }
    $script:Dlg.OnOk = $OnOk; $script:Dlg.OnCancel = $OnCancel; $script:Dlg.Ctx = $Context; $script:Dlg.CancelText = $Cancel
    $script:DlgTimer.Stop()
    if ($Countdown -gt 0) { $script:Dlg.Left = $Countdown; $ui.DlgCancel.Content = "$Cancel ($Countdown)"; $script:DlgTimer.Start() }
    $ui.OverlayDialog.Visibility = 'Visible'
    Start-ZenAnim $ui.OverlayDialog ([Windows.UIElement]::OpacityProperty) 0 1 160
    Start-ZenAnim $ui.DlgCard.RenderTransform ([Windows.Media.ScaleTransform]::ScaleXProperty) 0.96 1 220
    Start-ZenAnim $ui.DlgCard.RenderTransform ([Windows.Media.ScaleTransform]::ScaleYProperty) 0.96 1 220
    if ($Ack) { [void]$ui.DlgCancel.Focus() } else { [void]$ui.DlgOk.Focus() }
}

function Close-ZenDialog([string]$Result) {
    $script:DlgTimer.Stop()
    $ui.OverlayDialog.Visibility = 'Collapsed'
    $cb = $(if ($Result -eq 'ok') { $script:Dlg.OnOk } else { $script:Dlg.OnCancel })
    $ctx = $script:Dlg.Ctx
    if ($script:Dlg.Checks.Count -gt 0) {
        $sel = @($script:Dlg.Checks | Where-Object { $_.Box.IsChecked } | ForEach-Object { $_.Value })
        $ctx = @{ Context = $script:Dlg.Ctx; Selected = $sel }
    }
    $script:Dlg.OnOk = $null; $script:Dlg.OnCancel = $null; $script:Dlg.Ctx = $null; $script:Dlg.Checks = @()
    if ($cb) { & $cb $ctx }
}

# ----------------------------------------------------------------------------- tareas en segundo plano
$script:Jobs = New-Object System.Collections.ArrayList
$script:JobBootstrap = @'
param($__code, $__args)
if (-not $global:__ZenLoaded) {
    foreach ($__f in $ZenModules) { . $__f }
    $global:__ZenLoaded = $true
}
$__sb = [scriptblock]::Create($__code)
& $__sb @__args
'@

function New-ZenPool([int]$Max) {
    $iss = [System.Management.Automation.Runspaces.InitialSessionState]::CreateDefault()
    try { $iss.ExecutionPolicy = [Microsoft.PowerShell.ExecutionPolicy]::Bypass } catch { }
    foreach ($v in @(@('ZenRoot', $ZenRoot), @('ZenSync', $ZenSync), @('ZenModules', $script:ZenModuleFiles))) {
        $iss.Variables.Add((New-Object System.Management.Automation.Runspaces.SessionStateVariableEntry $v[0], $v[1], ''))
    }
    $pool = [runspacefactory]::CreateRunspacePool(1, $Max, $iss, $Host)
    $pool.ApartmentState = [Threading.ApartmentState]::STA
    $pool.Open()
    return $pool
}

function Start-ZenJob {
    param([scriptblock]$Work, [object[]]$Arguments = @(), [scriptblock]$OnDone, $Context, [string]$Label = '', [switch]$Serial, [switch]$Quiet)
    $ps = [powershell]::Create()
    $ps.RunspacePool = $(if ($Serial) { $script:PoolSerial } else { $script:PoolPar })
    [void]$ps.AddScript($script:JobBootstrap).AddArgument($Work.ToString()).AddArgument($Arguments)
    $h = $ps.BeginInvoke()
    [void]$script:Jobs.Add(@{ PS = $ps; Handle = $h; OnDone = $OnDone; Context = $Context; Label = $Label; Quiet = [bool]$Quiet })
    Set-ZenJobPace $true
    Update-ZenBusy
}

function Update-ZenBusy {
    $visible = @($script:Jobs | Where-Object { -not $_.Quiet })
    if ($visible.Count -gt 0) {
        $ui.BusySpin.Visibility = 'Visible'; $ui.StatusDot.Visibility = 'Collapsed'
        $ui.StatusText.Text = $(if ($visible.Count -gt 1) { "$($visible[-1].Label) (+$($visible.Count - 1))" } else { $visible[-1].Label })
    } else {
        $ui.BusySpin.Visibility = 'Collapsed'; $ui.StatusDot.Visibility = 'Visible'
        $ui.StatusText.Text = $(if ($script:RebootPending) { 'Reinicio pendiente para aplicar cambios' } else { 'Todos los cambios guardados' })
        Set-ZenRes $ui.StatusDot ([Windows.Shapes.Shape]::FillProperty) $(if ($script:RebootPending) { 'WarnBrush' } else { 'OkBrush' })
    }
}

function Invoke-ZenJobTick {
    for ($i = $script:Jobs.Count - 1; $i -ge 0; $i--) {
        $j = $script:Jobs[$i]
        if (-not $j.Handle.IsCompleted) { continue }
        $script:Jobs.RemoveAt($i)
        $res = $null; $err = $null
        try { $res = $j.PS.EndInvoke($j.Handle) } catch { $err = $_.Exception.Message }
        if (-not $j.Quiet) { foreach ($e in @($j.PS.Streams.Error | Select-Object -First 3)) { Write-ZenLog "[$($j.Label)] $e" 'warn' } }
        if ($err -and -not $j.Quiet) { Write-ZenLog "[$($j.Label)] $err" 'error' }
        try { $j.PS.Dispose() } catch { }
        $out = $null
        if ($res -and $res.Count -eq 1) { $out = $res[0] } elseif ($res -and $res.Count -gt 1) { $out = @($res) }
        if ($j.OnDone) {
            $__t0 = $(if ($script:ProfSw) { $script:ProfSw.Elapsed.TotalMilliseconds })
            try { & $j.OnDone $out $err $j.Context }
            catch { Write-ZenLog "Error al procesar '$($j.Label)': $($_.Exception.Message)" 'error' }
            if ($script:ProfSw) { $__d = $script:ProfSw.Elapsed.TotalMilliseconds - $__t0; if ($__d -gt 4) { Add-ZenProf "done:$($j.Label)" $__d } }
        }
    }
    Update-ZenBusy
    Invoke-ZenLogDrain
    if ($script:OvActive) { Update-ZenProgressOverlay }
    if ($script:PingRunning) { Show-ZenPingBars @($ZenSync.PingLive) }
    if ($ZenSync.CleanStep -and $script:CurrentPage -eq 'cleaner') { $ui.CleanStatus.Text = "Procesando: $($ZenSync.CleanStep)…" }
    if ($ZenSync.UpdStep) { $ui.UpdStatus.Text = [string]$ZenSync.UpdStep }
    if ($ZenSync.SpeedStep) { $ui.SpeedStatus.Text = "$($ZenSync.SpeedStep) $(if ($ZenSync.SpeedValue) { "$($ZenSync.SpeedValue) Mbps" })" }
    # en reposo el sondeo baja de 120 ms a 600 ms para no gastar CPU
    Set-ZenJobPace ($script:Jobs.Count -gt 0 -or $script:OvActive -or $script:PingRunning)
}

# 2.10: trabajo en pasos. Cada bloque se ejecuta en su propio turno del hilo de la ventana, con prioridad baja:
# entre uno y otro WPF puede dibujar y responder al mouse, en lugar de congelarse hasta que termine todo junto.
$script:LaterQ = New-Object Collections.Generic.Queue[scriptblock]
function Invoke-ZenLater([scriptblock]$Do) {
    $script:LaterQ.Enqueue($Do)
    if (-not $script:LaterBusy) { $script:LaterBusy = $true; [void]$window.Dispatcher.BeginInvoke([Action] { Invoke-ZenLaterStep }, [Windows.Threading.DispatcherPriority]::Background) }
}
function Invoke-ZenLaterStep {
    if ($script:LaterQ.Count) {
        $d = $script:LaterQ.Dequeue()
        try { & $d } catch { Write-ZenLog "Tarea diferida: $($_.Exception.Message)" 'warn' }
    }
    if ($script:LaterQ.Count) { [void]$window.Dispatcher.BeginInvoke([Action] { Invoke-ZenLaterStep }, [Windows.Threading.DispatcherPriority]::Background) }
    else { $script:LaterBusy = $false }
}

function Set-ZenJobPace([bool]$Fast) {
    if (-not $script:JobTimer) { return }
    $ms = $(if ($Fast) { 120 } else { 600 })
    if ([int]$script:JobTimer.Interval.TotalMilliseconds -ne $ms) { $script:JobTimer.Interval = [TimeSpan]::FromMilliseconds($ms) }
}

# ----------------------------------------------------------------------------- registro
function Add-ZenLogLine($Entry) {
    $keys = @{ info = 'Text2Brush'; ok = 'OkBrush'; warn = 'WarnBrush'; error = 'ErrBrush' }
    $tb = New-Object Windows.Controls.TextBlock
    $tb.TextWrapping = 'Wrap'; $tb.FontFamily = 'Cascadia Mono, Consolas'; $tb.FontSize = 11; $tb.Margin = '0,2,0,2'
    $r1 = New-Object Windows.Documents.Run ($Entry.Time.ToString('HH:mm:ss') + '  ')
    Set-ZenRes $r1 ([Windows.Documents.TextElement]::ForegroundProperty) 'Text3Brush'
    $r2 = New-Object Windows.Documents.Run ([string]$Entry.Message)
    Set-ZenRes $r2 ([Windows.Documents.TextElement]::ForegroundProperty) $keys[[string]$Entry.Level]
    $tb.Inlines.Add($r1); $tb.Inlines.Add($r2)
    $ui.LogList.Children.Insert(0, $tb)
    while ($ui.LogList.Children.Count -gt 300) { $ui.LogList.Children.RemoveAt($ui.LogList.Children.Count - 1) }
    try { [IO.File]::AppendAllText($script:LogFile, ("{0} [{1}] {2}`r`n" -f $Entry.Time.ToString('yyyy-MM-dd HH:mm:ss'), $Entry.Level.ToUpper(), $Entry.Message), [Text.Encoding]::UTF8) } catch { }
}

function Invoke-ZenLogDrain {
    $item = $null; $n = 0
    while ($n -lt 50 -and $ZenSync.LogQueue.TryDequeue([ref]$item)) { Add-ZenLogLine $item; $n++ }
}

# ----------------------------------------------------------------------------- navegación
$script:PageDefs = [ordered]@{
    dashboard   = @{ Nav = 'NavDashboard'; Page = 'PageDashboard'; Title = 'Inicio'; Keys = 'inicio panel resumen estado salud recomendaciones' }
    hardware    = @{ Nav = 'NavHardware'; Page = 'PageHardware'; Title = 'Hardware'; Keys = 'componentes cpu gpu ram placa disco monitor specs drivers' }
    lab         = @{ Nav = 'NavLab'; Page = 'PageLab'; Title = 'Laboratorio'; Keys = 'prueba ab benchmark comparar medir funciona ajuste' }
    diag        = @{ Nav = 'NavDiag'; Page = 'PageDiag'; Title = 'Diagnóstico'; Keys = 'problemas analisis xmp hz' }
    games       = @{ Nav = 'NavGames'; Page = 'PageGames'; Title = 'Juegos'; Keys = 'juegos steam epic valorant perfiles' }
    live        = @{ Nav = 'NavLive'; Page = 'PageLive'; Title = 'En vivo'; Keys = 'fps overlay temperaturas cuello de botella sensores' }
    processes   = @{ Nav = 'NavProcesses'; Page = 'PageProcesses'; Title = 'Procesos'; Keys = 'administrador de tareas finalizar prioridad' }
    estimate    = @{ Nav = 'NavEstimate'; Page = 'PageEstimate'; Title = 'Estimador de FPS'; Keys = 'cuanto me corre fps juego requisitos mejorar pc comprar grafica procesador' }
    optimize    = @{ Nav = 'NavOptimize'; Page = 'PageOptimize'; Title = 'Optimización'; Keys = 'ajustes tweaks input lag privacidad servicios evidencia' }
    network     = @{ Nav = 'NavNetwork'; Page = 'PageNetwork'; Title = 'Red'; Keys = 'ping velocidad dns internet latencia bufferbloat wifi router' }
    cleaner     = @{ Nav = 'NavCleaner'; Page = 'PageCleaner'; Title = 'Limpieza'; Keys = 'espacio temporales ram memoria' }
    startup     = @{ Nav = 'NavStartup'; Page = 'PageStartup'; Title = 'Inicio de Windows'; Keys = 'arranque programas inicio' }
    uninstall   = @{ Nav = 'NavUninstall'; Page = 'PageUninstall'; Title = 'Desinstalador'; Keys = 'desinstalar programas restos' }
    tools       = @{ Nav = 'NavTools'; Page = 'PageTools'; Title = 'Utilidades'; Keys = 'temporizador reaccion restauracion sfc dism hz' }
    help        = @{ Nav = 'NavHelp'; Page = 'PageHelp'; Title = 'Ayuda'; Keys = 'ayuda tutorial guía preguntas diccionario qué es cómo primeros pasos' }
    settings    = @{ Nav = 'NavSettings'; Page = 'PageSettings'; Title = 'Configuración'; Keys = 'ajustes y copias tema claro oscuro copias revertir registro historial' }
}
$script:PageEls = [ordered]@{}

function Show-ZenPage([string]$Key) {
    if (-not $script:PageEls.Contains($Key)) { return }
    foreach ($k in @($script:PageEls.Keys)) { if ($k -ne $Key) { $script:PageEls[$k].Visibility = 'Collapsed' } }
    $el = $script:PageEls[$Key]
    $el.Visibility = 'Visible'
    $nav = $ui[$script:PageDefs[$Key].Nav]
    if ($nav -and -not $nav.IsChecked) { $nav.IsChecked = $true }
    $ui.Crumb.Text = $script:PageDefs[$Key].Title
    $tt = New-Object Windows.Media.TranslateTransform 0, 6
    $el.RenderTransform = $tt
    Start-ZenAnim $el ([Windows.UIElement]::OpacityProperty) 0 1 200
    Start-ZenAnim $tt ([Windows.Media.TranslateTransform]::YProperty) 6 0 260
    $script:CurrentPage = $Key
    try { Invoke-ZenPageEnter $Key } catch { Write-ZenLog "Error al abrir la página: $($_.Exception.Message)" 'error' }
}

function Invoke-ZenPageEnter([string]$Key) {
    switch ($Key) {
        'dashboard' { Invoke-ZenMonitorTick -NoSample; Start-ZenStagger $ui.DashHost 14 30 }
        'diag' { if ($script:DiagReady) { Show-ZenDiagnostics } }
        'games' { Show-ZenGames }
        'live' { Start-ZenTempPoll -Now; Update-ZenLivePage; Show-ZenSessionHistory; Show-ZenBeforeAfter }
        'hardware' { Start-ZenTempPoll -Now; Update-ZenHwTemps }
        'processes' { $null = $window.Dispatcher.BeginInvoke([Action] { Update-ZenProcessList -Force }, [Windows.Threading.DispatcherPriority]::ContextIdle) }   # la página aparece al instante y la lista se llena después
        'optimize' { Update-ZenSections }
        'startup' { if (-not $script:StartupLoaded) { $script:StartupLoaded = $true; Update-ZenStartup } }
        'cleaner' { Show-ZenDiskBars; Update-ZenRamCard; if (-not $script:CleanScanned) { $script:CleanScanned = $true; Start-ZenCleanScan } }
        'tools' { Show-ZenDisplays; Update-ZenTimerText; Show-ZenGpuGuide; Update-ZenWinStatus }
        'settings' { Show-ZenApplied }
        'network' { Update-ZenDnsCurrent }
        'uninstall' { if (-not $script:UninLoaded) { $script:UninLoaded = $true; Update-ZenUninstallList } }
        # estas páginas solo se rearman si algo cambió (rearmarlas en cada visita frenaba el cambio de pantalla)
        'estimate' { $sig = "$(@($script:Games).Count)|$([bool]$script:Inventory)"; if ($sig -ne $script:EstimateSig) { $script:EstimateSig = $sig; Show-ZenEstimatePage } }
        'lab' {
            $lf = Join-Path (Get-ZenDataDir) 'lab.json'
            $sig = "$(if (Test-Path -LiteralPath $lf) { (Get-Item -LiteralPath $lf).LastWriteTimeUtc.Ticks })|$(@($script:Games).Count)|$(@($script:TweakStates.Values | Where-Object { $_ -eq 'on' }).Count)|$($script:Settings.InfoMode)|$([bool]$script:Session)"
            if ($sig -ne $script:LabSig -or $script:Lab) { $script:LabSig = $sig; Show-ZenLabPage }
        }
        'help' { if (-not $script:HelpBuilt) { $script:HelpBuilt = $true; Show-ZenHelpPage } }
    }
}

# ----------------------------------------------------------------------------- búsqueda global (paleta de comandos)
function Get-ZenSearchIndex {
    $idx = New-Object System.Collections.ArrayList
    foreach ($k in $script:PageDefs.Keys) { [void]$idx.Add(@{ Text = $script:PageDefs[$k].Title; Sub = 'Página'; Icon = 'E8A7'; Keys = $script:PageDefs[$k].Keys; Action = @{ Type = 'page'; Page = $k } }) }
    foreach ($t in $script:ZenTweaks) { [void]$idx.Add(@{ Text = $t.Name; Sub = "Ajuste · $($script:ZenCategories[$t.Cat].Title)"; Icon = $t.Icon; Keys = $t.Desc; Action = @{ Type = 'tweak'; Id = $t.Id; Cat = $t.Cat } }) }
    foreach ($a in @(
            @('Liberar memoria RAM', 'E964', 'ram standby purgar', @{ Type = 'run'; Run = 'ram' }),
            @('Test de velocidad de internet', 'EC4A', 'speedtest mbps descarga subida', @{ Type = 'run'; Run = 'speed' }),
            @('Activar Modo Boost', 'E945', 'boost jugar preparar', @{ Type = 'run'; Run = 'boost' }),
            @('Crear punto de restauración', 'E777', 'restaurar seguridad', @{ Type = 'run'; Run = 'restore' }),
            @('Detectar juegos instalados', 'E7FC', 'steam epic riot', @{ Type = 'run'; Run = 'scangames' }),
            @('Cambiar tema claro / oscuro', 'E706', 'tema modo', @{ Type = 'run'; Run = 'theme' }),
            @('Preguntar al asistente', 'E945', 'ayuda asistente', @{ Type = 'run'; Run = 'assistant' }))) {
        [void]$idx.Add(@{ Text = $a[0]; Sub = 'Acción'; Icon = $a[1]; Keys = $a[2]; Action = $a[3] })
    }
    return $idx
}

function Update-ZenSearch {
    $q = Remove-ZenAccents $ui.SearchBox.Text.Trim()
    $ui.SearchResults.Children.Clear()
    if (-not $q) { $ui.SearchPopup.Visibility = 'Collapsed'; return }
    if (-not $script:SearchIndex) { $script:SearchIndex = Get-ZenSearchIndex }
    $hits = @($script:SearchIndex | Where-Object { (Remove-ZenAccents "$($_.Text) $($_.Keys)").Contains($q) } |
            Sort-Object { if ((Remove-ZenAccents $_.Text).StartsWith($q)) { 0 } elseif ($_.Sub -eq 'Página') { 1 } else { 2 } } | Select-Object -First 8)
    $script:SearchHits = $hits
    if ($hits.Count -eq 0) {
        [void]$ui.SearchResults.Children.Add((New-ZenUi '<TextBlock Text="Sin resultados. Prueba con el asistente." Margin="10,8" FontSize="12" Foreground="{DynamicResource Text3Brush}"/>'))
    }
    for ($i = 0; $i -lt $hits.Count; $i++) {
        $h = $hits[$i]
        $b = New-ZenUi @"
<Button Style="{DynamicResource BtnGhost}" HorizontalContentAlignment="Stretch" Padding="8,7" Tag="$i">
  <Grid>
    <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
    <Border Width="28" Height="28" CornerRadius="8" Background="{DynamicResource ChipBrush}"><TextBlock Text="&#x$($h.Icon);" Style="{DynamicResource Icon}" FontSize="12"/></Border>
    <StackPanel Grid.Column="1" Margin="10,0,0,0" VerticalAlignment="Center">
      <TextBlock Text="$(X $h.Text)" Foreground="{DynamicResource TextBrush}" FontSize="12.5" TextTrimming="CharacterEllipsis"/>
      <TextBlock Text="$(X $h.Sub)" Foreground="{DynamicResource Text3Brush}" FontSize="10.5"/>
    </StackPanel>
  </Grid>
</Button>
"@
        Add-ZenClick $b { param($s) Invoke-ZenSearchHit $script:SearchHits[[int]$s.Tag] }
        [void]$ui.SearchResults.Children.Add($b)
    }
    $ui.SearchPopup.Visibility = 'Visible'
}

function Invoke-ZenSearchHit($Hit) {
    if (-not $Hit) { return }
    $ui.SearchPopup.Visibility = 'Collapsed'
    $ui.SearchBox.Text = ''
    $a = $Hit.Action
    switch ($a.Type) {
        'page' { Show-ZenPage $a.Page }
        'tweak' {
            $tab = $(if ($a.Cat -eq 'services') { 'privacy' } else { $a.Cat })
            Show-ZenPage 'optimize'; Select-ZenOptTab $tab
            $u = $script:TweakUI[$a.Id]
            if ($u) { $u.Card.BringIntoView(); Start-ZenAnim $u.Card ([Windows.UIElement]::OpacityProperty) 0.3 1 700 }
        }
        'run' {
            switch ($a.Run) {
                'ram' { Start-ZenRamClean 'standby' }
                'speed' { Show-ZenPage 'network'; Start-ZenSpeedTest }
                'boost' { Switch-ZenBoost }
                'restore' { Start-ZenRestorePoint }
                'scangames' { Show-ZenPage 'games'; Start-ZenGameScan }
                'theme' { Set-ZenTheme $(if ($script:EffectiveTheme -eq 'light') { 'dark' } else { 'light' }) -Save }
                'assistant' { Open-ZenAssistant }
            }
        }
    }
}
