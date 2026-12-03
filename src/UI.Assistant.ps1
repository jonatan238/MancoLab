# =============================================================================
#  MancoLab - Interfaz del asistente (burbuja minimizable + conversación)
# =============================================================================

$script:AsstActions = @{}
$script:AsstSeq = 0

function Open-ZenAssistant {
    $ui.AsstBubble.Visibility = 'Collapsed'
    $ui.AsstPanel.Visibility = 'Visible'
    Start-ZenAnim $ui.AsstPanel ([Windows.UIElement]::OpacityProperty) 0 1 180
    Start-ZenAnim $ui.AsstPanel.RenderTransform ([Windows.Media.TranslateTransform]::YProperty) 24 0 280
    if ($ui.AsstMessages.Children.Count -eq 0) { Add-ZenAsstWelcome }
    $ui.AsstInput.Focus() | Out-Null
}

function Close-ZenAssistant {
    $ui.AsstPanel.Visibility = 'Collapsed'
    $ui.AsstBubble.Visibility = $(if ($script:Settings.AssistantVisible) { 'Visible' } else { 'Collapsed' })
}

function Add-ZenAsstElement($El) {
    [void]$ui.AsstMessages.Children.Add($El)
    Start-ZenAnim $El ([Windows.UIElement]::OpacityProperty) 0 1 220
    $ui.AsstScroll.ScrollToEnd()
}

function Add-ZenAsstUser([string]$Text) {
    Add-ZenAsstElement (New-ZenUi @"
<Border HorizontalAlignment="Right" MaxWidth="300" Margin="40,10,0,2" Padding="12,8" CornerRadius="14,14,4,14" Background="{DynamicResource InverseBrush}">
  <TextBlock Text="$(X $Text)" TextWrapping="Wrap" FontSize="12.5" Foreground="{DynamicResource InverseTextBrush}"/>
</Border>
"@)
}

function Add-ZenAsstText([string]$Text) {
    Add-ZenAsstElement (New-ZenUi @"
<Border HorizontalAlignment="Left" MaxWidth="340" Margin="0,10,30,2" Padding="12,9" CornerRadius="14,14,14,4" Background="{DynamicResource ChipBrush}" BorderBrush="{DynamicResource LineBrush}" BorderThickness="1">
  <TextBlock Text="$((X $Text) -replace "`r?`n", '&#10;')" TextWrapping="Wrap" FontSize="12.5" Foreground="{DynamicResource TextBrush}" LineHeight="18"/>
</Border>
"@)
}

function Add-ZenAsstChips([string[]]$Chips) {
    $wp = New-Object Windows.Controls.WrapPanel
    $wp.Margin = '0,8,0,0'
    foreach ($c in $Chips) {
        $b = New-ZenUi "<Button Style=`"{DynamicResource BtnSecondary}`" Margin=`"0,0,6,6`" Padding=`"10,5`" FontSize=`"11.5`" Content=`"$(X $c)`" Tag=`"$(X $c)`"/>"
        Add-ZenClick $b { param($s) Send-ZenAsst ([string]$s.Tag) }
        [void]$wp.Children.Add($b)
    }
    Add-ZenAsstElement $wp
}

function Add-ZenAsstWelcome {
    $name = $(if ($script:UserFirst) { ", $($script:UserFirst)" } else { '' })
    Add-ZenAsstText "Hola$name. Soy MancoLab, el asistente de MancoLab. Conozco tu PC: componentes, temperaturas, procesos y ajustes.`n`nEscríbeme cualquier duda: qué hace un ajuste, qué significa una palabra (por ejemplo XMP), por qué algo va lento o qué te está consumiendo recursos."
    Update-ZenAiQuota
}

# Texto con formato simple (**negrita**, listas con - o *) para las respuestas de la IA
function Add-ZenAsstRich([string]$Text) {
    $tb = New-Object Windows.Controls.TextBlock
    $tb.TextWrapping = 'Wrap'; $tb.FontSize = 12.5; $tb.LineHeight = 18
    Set-ZenRes $tb ([Windows.Controls.TextBlock]::ForegroundProperty) 'TextBrush'
    $lines = @(($Text -replace "`r", '').Trim() -split "`n")
    for ($i = 0; $i -lt $lines.Count; $i++) {
        $l = $lines[$i] -replace '^\s*#{1,6}\s*', '' -replace '^\s*[-*]\s+', '• '
        $parts = $l -split '\*\*'
        for ($k = 0; $k -lt $parts.Count; $k++) {
            if (-not $parts[$k]) { continue }
            $run = New-Object Windows.Documents.Run ($parts[$k] -replace '(?<=\S)\*(?=\s|$|[.,;:)!?])|(?<=^|\s)\*(?=\S)', '' -replace '`', '')
            if ($k % 2 -eq 1) { $run.FontWeight = 'SemiBold' }
            $tb.Inlines.Add($run)
        }
        if ($i -lt $lines.Count - 1) { $tb.Inlines.Add((New-Object Windows.Documents.LineBreak)) }
    }
    $b = New-ZenUi '<Border HorizontalAlignment="Left" MaxWidth="350" Margin="0,10,20,2" Padding="12,9" CornerRadius="14,14,14,4" Background="{DynamicResource ChipBrush}" BorderBrush="{DynamicResource LineBrush}" BorderThickness="1"/>'
    $b.Child = $tb
    Add-ZenAsstElement $b
}

# ---------------------------------------------------------------- cuota diaria (30 preguntas)
function Get-ZenAiUsed {
    $today = (Get-Date).ToString('yyyy-MM-dd')
    if ([string]$script:Settings.AiDay -ne $today) { $script:Settings.AiDay = $today; $script:Settings.AiCount = 0 }
    return [int]$script:Settings.AiCount
}
function Update-ZenAiQuota {
    $cfg = Get-ZenAiConfig
    $ui.AsstMode.Text = $(if ($cfg.Url) { 'IA conectada · lee tu PC desde MancoLab' } else { 'Analiza tu PC · 100 % local' })
    $used = Get-ZenAiUsed
    if (-not $cfg.Url -or $used -le 0) { $ui.AsstQuota.Visibility = 'Collapsed'; return }
    $max = $script:ZenAiDailyLimit
    $ui.AsstQuota.Visibility = 'Visible'
    $ui.AsstQuotaText.Text = $(if ($used -ge $max) { "Usaste las $max preguntas de hoy · mañana se reinician" } else { "$used de $max preguntas de hoy" })
    $w = [math]::Max(4, [math]::Min(1.0, $used / $max) * [math]::Max(40, $ui.AsstQuotaTrack.ActualWidth))
    Start-ZenAnim $ui.AsstQuotaFill ([Windows.FrameworkElement]::WidthProperty) ([double]::NaN) $w 420
    Set-ZenRes $ui.AsstQuotaFill ([Windows.Controls.Border]::BackgroundProperty) $(if ($used -ge $max) { 'ErrBrush' } elseif ($used -ge $max * 0.8) { 'WarnBrush' } else { 'AccentBrush' })
}

# ---------------------------------------------------------------- resumen del PC para la IA
# Solo lectura y sin datos personales: ni nombre de usuario ni rutas de carpetas.
function Get-ZenAiContext([string]$Question = '') {
    $sb = New-Object Text.StringBuilder
    $ln = { param($t) [void]$sb.AppendLine($t) }
    # ficha oficial de lo que se pregunta (ajustes de MancoLab y términos del glosario): la IA
    # debe basar su respuesta en esto y no contradecirlo
    $gl = $(if ($Question) { Get-ZenGlossaryAnswer $Question } else { $null })
    if ($gl) {
        & $ln '== FICHA OFICIAL DE MANCOLAB (fuente de verdad para esta pregunta; no la contradigas) =='
        foreach ($t in @($gl.Tweaks)) {
            $st = switch ([string]$script:TweakStates[$t.Id]) { 'on' { 'ACTIVO en este PC' } 'na' { 'NO DISPONIBLE en este PC' } default { 'inactivo en este PC' } }
            & $ln "Ajuste «$($t.Name)» · riesgo $($t.Risk) · impacto $($t.Impact) · $st · sección Ajustes → $($script:ZenCategories[$t.Cat].Title)"
            & $ln "  Descripción: $($t.Desc)"
            $evi = Get-ZenEvidence $t.Id
            & $ln "  Evidencia (clasificación de MancoLab): $($evi.Label). $($evi.Note) No prometas mejoras de FPS si la evidencia no es sólida."
            $d = $script:ZenTweakDetails[$t.Id]
            if ($d) { & $ln "  Qué cambia: $($d.What)"; & $ln "  Qué se nota: $($d.Feel)"; & $ln "  Riesgo / cuándo NO usarlo: $($d.Risk)"; & $ln "  Cómo deshacerlo: $($d.Undo)" }
            if ($t.CpuCaution) { & $ln "  Aviso: carga la CPU; NO recomendado en CPUs de 4 hilos o menos (este PC tiene $(if ($script:Inventory) { $script:Inventory.Cpu.Threads } else { '?' }) hilos)." }
        }
        foreach ($h in @($gl.Terms)) { & $ln "Término «$($h[0])»: $($h[1])" }
        & $ln ''
    }
    $inv = $script:Inventory
    $gb = { param($b) if ($b) { '{0:N0} GB' -f ($b / 1GB) } else { '?' } }
    if ($inv) {
        & $ln '== EQUIPO =='
        & $ln "Windows: $($inv.Os.Caption) $($inv.Os.DisplayVersion) (build $($inv.Os.Build))"
        & $ln "Placa: $($inv.Board.Manufacturer) $($inv.Board.Product) · $(if ($inv.Board.IsLaptop) { 'portátil' } else { 'PC de escritorio' })"
        & $ln "CPU: $($inv.Cpu.Name) · $($inv.Cpu.Cores) núcleos / $($inv.Cpu.Threads) hilos · $($inv.Cpu.MaxClock) MHz base"
        foreach ($g in @($inv.Gpus)) { if ($g) { & $ln "GPU: $($g.Name) · $(& $gb $g.VramBytes) VRAM · driver $($g.DriverFriendly) ($($g.DriverAgeDays) días)" } }
        $r = $inv.Ram
        & $ln "RAM: $(& $gb $r.InstalledBytes) $($r.Type) a $($r.Configured) MT/s (nominal $($r.Rated)) · $($r.SlotsUsed) de $($r.SlotsTotal) ranuras · $($r.ChannelText). $($r.ChannelDetail)"
        foreach ($m in @($r.Modules)) { if ($m) { & $ln "  módulo $($m.Slot): $(& $gb $m.CapBytes) $($m.Manufacturer) $($m.Part) canal $($m.Channel)" } }
        foreach ($d in @($inv.Disks)) { if ($d) { & $ln "Disco: $($d.Name) · $($d.Media) · $(& $gb $d.SizeBytes) · salud $($d.Health)$(if ($d.IsSystem) { ' · disco de Windows' })" } }
        foreach ($v in @($inv.Volumes)) { if ($v -and $v.Letter) { & $ln "Unidad $($v.Letter) libre $(& $gb $v.Free) de $(& $gb $v.Total)" } }
        foreach ($m in @($inv.Displays)) { if ($m) { & $ln "Monitor: $($m.Monitor) · $($m.Width)x$($m.Height) a $($m.Hz) Hz (máximo $($m.MaxHz) Hz)" } }
        & $ln "Plan de energía: $($inv.Power.Name) · Integridad de memoria (HVCI): $(if ($inv.Security.Hvci) { 'activa' } else { 'inactiva' })"
    }
    & $ln ''
    & $ln '== AHORA MISMO =='
    $mem = $script:LastMem
    & $ln ("CPU {0:N0} % · RAM {1:N0} % ({2:N1} de {3:N0} GB)" -f [double]$script:LastCpu, $(if ($mem) { $mem[2] } else { 0 }), $(if ($mem) { ($mem[0] - $mem[1]) / 1GB } else { 0 }), $(if ($mem) { $mem[0] / 1GB } else { 0 }))
    $g = $ZenSync.Gpu
    if ($g -and $null -ne $g.Load) { & $ln ("GPU {0:N0} %{1}{2}" -f $g.Load, $(if ($null -ne $g.Temp) { " · $([int]$g.Temp) °C" } else { '' }), $(if ($g.MemTotal) { ' · VRAM {0:N1}/{1:N0} GB' -f ($g.MemUsed / 1GB), ($g.MemTotal / 1GB) } else { '' })) }
    $t = $script:Temps
    if ($t) {
        & $ln "Temperatura CPU: $(if ($null -ne $t.Cpu) { "$($t.Cpu) °C ($($t.CpuSource))" } else { 'no disponible (Windows no la expone sin driver)' })"
        foreach ($d in @($t.Disks)) { if ($d -and $null -ne $d.Temp) { & $ln "Temperatura disco $($d.Name): $($d.Temp) °C" } }
    }
    $procs = @($script:LastProcs | Where-Object { $_ -and $_.Name -and $_.Name -notmatch '^(Idle|System Idle Process|_Total)$' })
    if ($procs.Count) {
        & $ln 'Procesos que más CPU usan:'
        foreach ($p in @($procs | Sort-Object Cpu -Descending | Select-Object -First 10)) { & $ln ("  {0}: CPU {1:N1} % · RAM {2:N0} MB" -f $p.Name, $p.Cpu, ($p.Memory / 1MB)) }
        & $ln 'Procesos que más RAM usan:'
        foreach ($p in @($procs | Sort-Object Memory -Descending | Select-Object -First 6)) { & $ln ("  {0}: RAM {1:N0} MB" -f $p.Name, ($p.Memory / 1MB)) }
    }
    if ($script:Session) { & $ln "Juego en curso: $(if ($script:Session.Game) { $script:Session.Game.Name } else { 'app en primer plano' }) · FPS ahora $([int]$script:Session.LastFps)" }
    & $ln ''
    & $ln '== AJUSTES DE MANCOLAB (estado en este PC) =='
    foreach ($tw in $script:ZenTweaks) {
        $st = switch ([string]$script:TweakStates[$tw.Id]) { 'on' { 'ACTIVO' } 'na' { 'NO DISPONIBLE' } default { 'inactivo' } }
        & $ln "[$st] $($tw.Name) (riesgo $($tw.Risk), impacto $($tw.Impact), sección $($script:ZenCategories[$tw.Cat].Title)): $($tw.Desc)"
        $det = $script:ZenTweakDetails[$tw.Id]
        if ($det) { & $ln "    riesgo: $($det.Risk)" }
    }
    if (@($script:Diagnostics).Count) {
        & $ln ''
        & $ln '== DIAGNÓSTICO =='
        foreach ($d in @($script:Diagnostics)) { if ($d) { & $ln "[$($d.Severity)] $($d.Title): $($d.Desc)" } }
    }
    $games = @($script:Games | Where-Object { $_ })
    if ($games.Count) {
        & $ln ''
        & $ln '== JUEGOS =='
        foreach ($gm in $games) {
            $last = @($gm.Sessions) | Select-Object -Last 1
            & $ln "$($gm.Name) ($($gm.Source))$(if ($last) { " · última partida: media $($last.Avg) FPS, 1 % bajos $($last.Low1)" })"
        }
    }
    & $ln ''
    & $ln '== SECCIONES DE MANCOLAB =='
    & $ln (($script:PageDefs.Values | ForEach-Object { $_.Title }) -join ' · ')
    if (@($script:AsstHistory).Count) {
        & $ln ''
        & $ln '== CONVERSACIÓN PREVIA =='
        foreach ($h in @($script:AsstHistory)) { & $ln "Usuario: $($h.Q)"; & $ln "Asistente: $($h.A)" }
    }
    return $sb.ToString()
}

function Add-ZenAsstTyping {
    $el = New-ZenUi @"
<Border HorizontalAlignment="Left" Margin="0,10,0,2" Padding="12,9" CornerRadius="14,14,14,4" Background="{DynamicResource ChipBrush}">
  <StackPanel Orientation="Horizontal">
    <Grid Width="12" Height="12" RenderTransformOrigin="0.5,0.5" VerticalAlignment="Center">
      <Grid.RenderTransform><RotateTransform/></Grid.RenderTransform>
      <Ellipse Stroke="{DynamicResource TrackBrush}" StrokeThickness="1.6"/>
      <Path Stroke="{DynamicResource TextBrush}" StrokeThickness="1.6" StrokeStartLineCap="Round" StrokeEndLineCap="Round" Data="M6,0.8 A5.2,5.2 0 0 1 11.2,6"/>
      <Grid.Triggers><EventTrigger RoutedEvent="FrameworkElement.Loaded"><BeginStoryboard><Storyboard RepeatBehavior="Forever"><DoubleAnimation Storyboard.TargetProperty="(UIElement.RenderTransform).(RotateTransform.Angle)" From="0" To="360" Duration="0:0:0.9"/></Storyboard></BeginStoryboard></EventTrigger></Grid.Triggers>
    </Grid>
    <TextBlock Text="Analizando tu PC…" FontSize="12" Foreground="{DynamicResource Text2Brush}" Margin="8,0,0,0"/>
  </StackPanel>
</Border>
"@
    Add-ZenAsstElement $el
    return $el
}

function Send-ZenAsst([string]$Text) {
    $Text = $Text.Trim()
    if (-not $Text -or $script:AsstBusy) { return }
    # con la IA conectada y cuota disponible, responde Gemini (vía el Worker de Cloudflare)
    $cfg = Get-ZenAiConfig
    if ($cfg.Url -and (Get-ZenAiUsed) -lt $script:ZenAiDailyLimit -and -not $script:PreviewMode) { Send-ZenAsstAi $Text $cfg.Url; return }
    if ($cfg.Url -and (Get-ZenAiUsed) -ge $script:ZenAiDailyLimit) { $script:AsstLimitNote = $true }
    Send-ZenAsstLocal $Text
}

function Send-ZenAsstAi([string]$Text, [string]$Url) {
    $ui.AsstInput.Text = ''
    Add-ZenAsstUser $Text
    $typing = Add-ZenAsstTyping
    $script:AsstBusy = $true
    $ctxText = ''
    try { $ctxText = Get-ZenAiContext $Text } catch { $ctxText = "(no se pudo armar el resumen: $($_.Exception.Message))" }
    if (-not $script:AiPcId) { $script:AiPcId = Get-ZenPcId }
    Start-ZenJob -Label 'Asistente IA' -Arguments @($Url, $Text, $ctxText, $script:AiPcId) -Context @{ Typing = $typing; Q = $Text } -Work {
        param($u, $q, $c, $pc)
        $r = Invoke-ZenAiAsk $u $q $c $pc
        # un reintento si Gemini estaba saturado o la conexión falló
        if (-not $r.Ok -and $r.Status -in 0, 502, 503) { Start-Sleep -Seconds 3; $r = Invoke-ZenAiAsk $u $q $c $pc }
        $r
    } -OnDone {
        param($r, $err, $ctx)
        $script:AsstBusy = $false
        $ui.AsstMessages.Children.Remove($ctx.Typing)
        if ($r -and $r.Ok) {
            [void](Get-ZenAiUsed); $script:Settings.AiCount = [int]$script:Settings.AiCount + 1; Save-ZenJson 'settings.json' $script:Settings
            Add-ZenAsstRich $r.Answer
            $script:AsstHistory = @(@($script:AsstHistory) + @{ Q = $ctx.Q; A = $(if ($r.Answer.Length -gt 600) { $r.Answer.Substring(0, 600) + '…' } else { $r.Answer }) } | Select-Object -Last 3)
            Update-ZenAiQuota
            return
        }
        if ($r -and $r.Status -eq 429) {
            $script:Settings.AiCount = $script:ZenAiDailyLimit; Save-ZenJson 'settings.json' $script:Settings; Update-ZenAiQuota
            Add-ZenAsstText "Llegaste a las $($script:ZenAiDailyLimit) preguntas de hoy con la IA. Mañana se reinician; mientras tanto te respondo con el análisis local."
        } else {
            Add-ZenAsstText "No pude hablar con la IA ($(if ($r) { $r.Error } else { $err })). Te respondo con el análisis local de MancoLab:"
        }
        Send-ZenAsstLocal $ctx.Q -NoEcho
    }
}

function Send-ZenAsstLocal([string]$Text, [switch]$NoEcho) {
    $ui.AsstInput.Text = ''
    if (-not $NoEcho) { Add-ZenAsstUser $Text }
    if ($script:AsstLimitNote) { $script:AsstLimitNote = $false; Add-ZenAsstText "Ya usaste las $($script:ZenAiDailyLimit) preguntas de hoy con la IA: te respondo con el análisis local." }
    $typing = Add-ZenAsstTyping
    $script:AsstBusy = $true
    $ctx = @{
        Inv = $script:Inventory; States = $script:TweakStates; Procs = @($script:LastProcs); Games = @($script:Games)
        Mem = [MancoLab.Native]::GetMemory(); Cpu = [double]$script:LastCpu; Gpu = $ZenSync.Gpu
        Threads = $(if ($script:Inventory) { [int]$script:Inventory.Cpu.Threads } else { 8 })
        Startup = $script:StartupItems; CleanScan = $script:LastCleanScan; LogFile = $script:LogFile
    }
    Start-ZenJob -Label 'Asistente analizando' -Arguments @($Text, $ctx) -Context $typing -Work {
        param($q, $ctx)
        $i = Get-ZenIntent $q
        if ($i.Intent -in 'boot', 'slow' -and -not $ctx.Startup) { $ctx.Startup = @(Get-ZenStartupItems) }
        if ($i.Intent -eq 'disk') {
            if (-not $ctx.CleanScan) { $ctx.CleanScan = Get-ZenCleanScan }
            $hf = Join-Path $env:SystemDrive 'hiberfil.sys'
            try { $ctx.HiberBytes = [double](Get-Item -LiteralPath $hf -Force -ErrorAction Stop).Length } catch { $ctx.HiberBytes = 0 }
            $ctx.DownloadsBytes = Get-ZenFolderSize (Join-Path $env:USERPROFILE 'Downloads')
        }
        if ($i.Intent -eq 'stutter') {
            $shader = (Get-ZenFolderSize "$env:LOCALAPPDATA\NVIDIA\DXCache") + (Get-ZenFolderSize "$env:LOCALAPPDATA\D3DSCache") + (Get-ZenFolderSize "$env:LOCALAPPDATA\AMD\DxCache")
            $recentClean = $false
            foreach ($lf in @($ctx.LogFile, (Join-Path $env:ProgramData 'ZENITH\zenith.log'))) {
                if ($lf -and (Test-Path -LiteralPath $lf)) {
                    foreach ($l in (Get-Content -LiteralPath $lf -Tail 400 -ErrorAction SilentlyContinue)) {
                        if ($l -match '^(\d{4}-\d{2}-\d{2}).*Limpieza completada') { if (((Get-Date) - [datetime]$Matches[1]).TotalDays -le 7) { $recentClean = $true } }
                    }
                }
            }
            $ctx.ShaderCleaned = ($recentClean -and $shader -lt 600MB)
        }
        Get-ZenAssistantResponse $q $ctx
    } -OnDone {
        param($r, $err, $typing)
        $script:AsstBusy = $false
        $ui.AsstMessages.Children.Remove($typing)
        if (-not $r) { Add-ZenAsstText "Uy, no pude completar el análisis: $err"; return }
        Show-ZenAsstResponse $r
    }
}

function Show-ZenAsstResponse($r) {
    if ($r.Rich) { Add-ZenAsstRich $r.Text } else { Add-ZenAsstText $r.Text }
    if ($r.Intent -eq 'help') { return }   # sin recuadros predefinidos: solo el texto
    $all = New-Object System.Collections.ArrayList
    foreach ($sec in @($r.Sections)) {
        if (-not $sec) { continue }
        $card = New-ZenUi @"
<Border Margin="0,8,0,0" Padding="12,10" CornerRadius="12" Background="{DynamicResource CardBrush}" BorderBrush="{DynamicResource LineHiBrush}" BorderThickness="1">
  <StackPanel>
    <TextBlock Text="$(X $sec.Title.ToUpper())" Style="{DynamicResource Caps}" Margin="0,0,0,4"/>
    <StackPanel x:Name="Items"/>
  </StackPanel>
</Border>
"@
        $list = $card.FindName('Items')
        foreach ($it in @($sec.Items)) {
            if (-not $it) { continue }
            $dot = @{ high = 'ErrBrush'; med = 'WarnBrush'; low = 'Text3Brush'; info = 'OkBrush' }[[string]$it.Severity]
            $script:AsstSeq++
            $key = "a$($script:AsstSeq)"
            if ($it.Action) { $script:AsstActions[$key] = $it.Action; if ($it.Checked) { [void]$all.Add($key) } }
            $row = New-ZenUi @"
<Grid Margin="0,7">
  <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
  <Ellipse Width="6" Height="6" Fill="{DynamicResource $dot}" VerticalAlignment="Top" Margin="0,6,10,0"/>
  <StackPanel Grid.Column="1">
    <TextBlock Text="$(X $it.Title)" FontSize="12.5" FontWeight="SemiBold" TextWrapping="Wrap" Foreground="{DynamicResource TextBrush}"/>
    <TextBlock Text="$(X $it.Desc)" FontSize="11.5" TextWrapping="Wrap" Foreground="{DynamicResource Text2Brush}" Margin="0,2,0,0"/>
  </StackPanel>
  <Button x:Name="Act" Grid.Column="2" Style="{DynamicResource $(if ($it.Checked) { 'BtnPrimary' } else { 'BtnSecondary' })}" Padding="10,5" FontSize="11.5" Margin="10,0,0,0" VerticalAlignment="Top" Content="$(X $it.Label)" Tag="$key" Visibility="$(if ($it.Action) { 'Visible' } else { 'Collapsed' })"/>
</Grid>
"@
            Add-ZenClick $row.FindName('Act') { param($s) Invoke-ZenAsstAction ([string]$s.Tag) $s }
            [void]$list.Children.Add($row)
        }
        Add-ZenAsstElement $card
    }
    if ($all.Count -gt 1) {
        $b = New-ZenUi "<Button Style=`"{DynamicResource BtnPrimary}`" HorizontalAlignment=`"Left`" Margin=`"0,10,0,0`" Padding=`"14,7`"><StackPanel Orientation=`"Horizontal`"><TextBlock Text=`"&#xE73E;`" Style=`"{DynamicResource BtnIcon}`"/><TextBlock Text=`"Aplicar las $($all.Count) recomendadas`"/></StackPanel></Button>"
        $b.Tag = ($all -join ',')
        Add-ZenClick $b { param($s) Invoke-ZenAsstAll ([string]$s.Tag) $s }
        Add-ZenAsstElement $b
    }
    $tips = @($r.Tips | Where-Object { $_ })
    if ($tips.Count) {
        $card = New-ZenUi @"
<Border Margin="0,10,0,0" Padding="12,10" CornerRadius="12" Background="{DynamicResource CardBrush}" BorderBrush="{DynamicResource LineBrush}" BorderThickness="1">
  <StackPanel>
    <TextBlock Text="$(X $(if ($r.Game) { "AJUSTES RECOMENDADOS EN $($r.Game.ToUpper())" } else { 'AJUSTES RECOMENDADOS EN EL JUEGO' }))" Style="{DynamicResource Caps}" Margin="0,0,0,4"/>
    <TextBlock Text="$(X $(if ($r.Where) { "Dónde: $($r.Where)" } else { '' }))" FontSize="11" Foreground="{DynamicResource Text2Brush}" TextWrapping="Wrap" Margin="0,0,0,4" Visibility="$(if ($r.Where) { 'Visible' } else { 'Collapsed' })"/>
    <StackPanel x:Name="Tips"/>
    <TextBlock Text="Estos se cambian dentro del juego: MancoLab no modifica archivos de configuración de los juegos para no afectar al anticheat." FontSize="10.5" Foreground="{DynamicResource Text3Brush}" TextWrapping="Wrap" Margin="0,8,0,0"/>
  </StackPanel>
</Border>
"@
        $tp = $card.FindName('Tips')
        foreach ($t in $tips) {
            [void]$tp.Children.Add((New-ZenUi @"
<StackPanel Margin="0,5">
  <Grid><TextBlock Text="$(X $t.Setting)" FontSize="12" TextWrapping="Wrap" Margin="0,0,110,0" Foreground="{DynamicResource TextBrush}"/><TextBlock Text="$(X $t.Value)" FontSize="12" FontWeight="SemiBold" HorizontalAlignment="Right" MaxWidth="130" TextAlignment="Right" TextWrapping="Wrap" Foreground="{DynamicResource TextBrush}"/></Grid>
  <TextBlock Text="$(X $t.Why)" FontSize="10.5" TextWrapping="Wrap" Foreground="{DynamicResource Text3Brush}" Visibility="$(if ($t.Why) { 'Visible' } else { 'Collapsed' })"/>
</StackPanel>
"@))
        }
        Add-ZenAsstElement $card
    }
}

function Set-ZenAsstDone($Btn, [string]$Text = 'Hecho') {
    if (-not $Btn) { return }
    $Btn.Content = $Text; $Btn.IsEnabled = $false
}

function Invoke-ZenAsstAction([string]$Key, $Btn) {
    $a = $script:AsstActions[$Key]
    if (-not $a) { return }
    switch ($a.Type) {
        'tweaks' { Confirm-ZenTweakBatch @($a.Ids) 'Aplicar recomendaciones'; Set-ZenAsstDone $Btn 'Revisado' }
        'revert' { Start-ZenBatch -Ids @($a.Ids) -Apply $false -Title 'Revirtiendo ajustes'; Set-ZenAsstDone $Btn 'Revirtiendo…' }
        'refresh' { Invoke-ZenRefreshFix $a.Device ([int]$a.Hz); Set-ZenAsstDone $Btn }
        'kill' { try { $n = Stop-ZenProcessByName $a.Name; Show-ZenToast "$($a.Name) cerrado ($n proceso(s))" 'ok'; Set-ZenAsstDone $Btn 'Cerrado' } catch { Show-ZenToast $_.Exception.Message 'error' } }
        'ram' { Start-ZenRamClean 'standby'; Set-ZenAsstDone $Btn }
        'clean' { Start-ZenClean -Ids @($a.Ids); Set-ZenAsstDone $Btn 'Ver diálogo' }
        'startup' {
            try { Set-ZenStartupItem $a.Approved $a.ValueName $false; $script:StartupLoaded = $false; Show-ZenToast "$($a.Name) ya no se iniciará con Windows" 'ok'; Set-ZenAsstDone $Btn 'Desactivado' }
            catch { Show-ZenToast "No se pudo cambiar: $($_.Exception.Message)" 'error' }
        }
        'page' { Show-ZenPage $a.Page }
        'url' { Start-Process $a.Url }
        'open' { Start-Process explorer.exe $a.Path }
        'driver' { Open-ZenDriverPage }
        'restart' { Show-ZenDialog -Title '¿Reiniciar ahora?' -Text 'Guarda tu trabajo. El PC se reiniciará en 5 segundos.' -Ok 'Reiniciar' -Kind 'warn' -OnOk { & shutdown.exe /r /t 5 /c "MancoLab: reinicio" } }
    }
}

function Invoke-ZenAsstAll([string]$Keys, $Btn) {
    if (-not $script:IsAdmin) { Show-ZenToast 'Abre MancoLab como administrador para aplicar cambios.' 'warn'; return }
    $tw = @(); $rv = @()
    foreach ($k in ($Keys -split ',')) {
        $a = $script:AsstActions[$k]; if (-not $a) { continue }
        switch ($a.Type) {
            'tweaks' { $tw += @($a.Ids) }
            'revert' { $rv += @($a.Ids) }
            default { Invoke-ZenAsstAction $k $null }
        }
    }
    if ($rv.Count) { Start-ZenBatch -Ids @($rv | Select-Object -Unique) -Apply $false -Title 'Revirtiendo ajustes' }
    elseif ($tw.Count) { Confirm-ZenTweakBatch @($tw) 'Aplicar recomendaciones' }
    Set-ZenAsstDone $Btn 'Aplicado'
}
