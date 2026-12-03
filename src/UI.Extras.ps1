# =============================================================================
#  MancoLab 2.6 - Interfaz de las funciones de rendimiento avanzadas
#
#   Registro de cambios · ajustes que Windows deshizo · modo prueba de 10 minutos ·
#   modo juego automático · tirones, temperaturas y GPU durante la partida ·
#   antes y después · diagnósticos extra · test de polling · sensibilidad ·
#   latencia de drivers · guía del panel de la gráfica · estimador de FPS ·
#   arranque escalonado · software del fabricante · optimizar según tu PC ·
#   botón de actualización en la barra superior
# =============================================================================

function ConvertTo-ZenNum([string]$Text) {
    $t = ($Text -replace ',', '.').Trim()
    $v = 0.0
    if ([double]::TryParse($t, [Globalization.NumberStyles]::Float, [Globalization.CultureInfo]::InvariantCulture, [ref]$v)) { return $v }
    return $null
}

function Format-ZenNum([double]$V, [int]$Dec = 2) { $V.ToString("N$Dec", [Globalization.CultureInfo]::GetCultureInfo('es-ES')) }

function New-ZenCardHeader([string]$Icon, [string]$Title, [string]$Sub) {
    @"
<Grid Margin="0,0,0,12">
  <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
  <Border Style="{DynamicResource IconTile}" Width="36" Height="36" CornerRadius="10" VerticalAlignment="Top"><TextBlock Text="&#x$Icon;" Style="{DynamicResource Icon}" FontSize="14"/></Border>
  <StackPanel Grid.Column="1" Margin="12,0,0,0" VerticalAlignment="Center">
    <TextBlock Text="$(X $Title)" Style="{DynamicResource H3}" Margin="0"/>
    <TextBlock Text="$(X $Sub)" Style="{DynamicResource Body}" Margin="0,2,0,0" TextWrapping="Wrap"/>
  </StackPanel>
</Grid>
"@
}

# ============================================================================= registro de cambios
function Get-ZenChanges {
    if ($null -eq $script:Changes) { $script:Changes = @(@(Read-ZenJson 'changes.json' @()) | Where-Object { $_ -and $_.Date }) }
    return $script:Changes
}

function Add-ZenChange([string]$Kind, [string]$Text, [string[]]$Ids = @()) {
    $list = @(Get-ZenChanges) + @(@{ Date = (Get-Date).ToString('s'); Kind = $Kind; Text = $Text; Ids = @($Ids | Where-Object { $_ }) })
    if ($list.Count -gt 400) { $list = @($list | Select-Object -Last 400) }
    $script:Changes = $list
    try { Save-ZenJson 'changes.json' $list } catch { }
    if ($ui.ChangeList -and $script:CurrentPage -eq 'settings') { Show-ZenChangeLog }
}

function Initialize-ZenChangeCard {
    $card = New-ZenUi @"
<Border Style="{DynamicResource Card}" Margin="0,14,0,0">
  <StackPanel>
    $(New-ZenCardHeader 'E81C' 'Historial de cambios' 'Todo lo que se cambió en tu PC, en palabras simples: lo que aplicaste, lo que revertiste y lo que Windows deshizo por su cuenta.')
    <WrapPanel Margin="0,0,0,10">
      <Button x:Name="BtnFootprint" Style="{DynamicResource BtnDanger}" Margin="0,0,8,0" ToolTip="Revierte todo y quita las tareas programadas de MancoLab"><StackPanel Orientation="Horizontal"><TextBlock Text="&#xE7A7;" Style="{DynamicResource BtnIcon}"/><TextBlock Text="Dejar Windows como antes de MancoLab"/></StackPanel></Button>
      <Button x:Name="BtnUndoWeek" Style="{DynamicResource BtnSecondary}" Margin="0,0,8,0"><StackPanel Orientation="Horizontal"><TextBlock Text="&#xE7A7;" Style="{DynamicResource BtnIcon}"/><TextBlock Text="Volver a como estaba hace 7 días"/></StackPanel></Button>
      <Button x:Name="BtnRstrui" Style="{DynamicResource BtnGhost}" Content="Puntos de restauración de Windows"/>
    </WrapPanel>
    <Border Style="{DynamicResource Inset}" Padding="12,6">
      <ScrollViewer MaxHeight="300" VerticalScrollBarVisibility="Auto"><StackPanel x:Name="ChangeList"/></ScrollViewer>
    </Border>
  </StackPanel>
</Border>
"@
    $stack = $ui.SettingsStack
    $stack.Children.Insert([math]::Min([double]3, $stack.Children.Count), $card)
    foreach ($n in 'BtnUndoWeek', 'BtnRstrui', 'ChangeList', 'BtnFootprint') { $ui[$n] = $card.FindName($n) }
    Add-ZenClick $ui.BtnFootprint { Start-ZenRemoveFootprint }
    Add-ZenClick $ui.BtnUndoWeek { Start-ZenUndoWeek }
    Add-ZenClick $ui.BtnRstrui { Start-Process rstrui.exe }
}

function Show-ZenChangeLog {
    if (-not $ui.ChangeList) { return }
    $ui.ChangeList.Children.Clear()
    $list = @(Get-ZenChanges | Sort-Object { $_.Date } -Descending | Select-Object -First 80)
    if ($list.Count -eq 0) { [void]$ui.ChangeList.Children.Add((New-ZenUi '<TextBlock Text="Aún no hay cambios registrados. A partir de ahora, cada ajuste que apliques o reviertas aparecerá aquí." FontSize="12" Foreground="{DynamicResource Text3Brush}" TextWrapping="Wrap" Margin="0,6"/>')); return }
    $icons = @{ apply = @('E73E', 'OkBrush'); revert = @('E7A7', 'Text2Brush'); windows = @('E7BA', 'WarnBrush'); trial = @('E916', 'Text2Brush'); profile = @('E945', 'OkBrush'); info = @('E946', 'Text2Brush') }
    $es = [Globalization.CultureInfo]::GetCultureInfo('es-ES')
    foreach ($c in $list) {
        $ic = $icons[[string]$c.Kind]; if (-not $ic) { $ic = $icons.info }
        $d = [datetime]$c.Date
        [void]$ui.ChangeList.Children.Add((New-ZenUi @"
<Grid Margin="0,6">
  <Grid.ColumnDefinitions><ColumnDefinition Width="24"/><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
  <TextBlock Text="&#x$($ic[0]);" FontFamily="{DynamicResource IconFont}" FontSize="12" Foreground="{DynamicResource $($ic[1])}" Margin="0,2,0,0"/>
  <TextBlock Grid.Column="1" Text="$(X $c.Text)" FontSize="12.5" TextWrapping="Wrap" Foreground="{DynamicResource TextBrush}"/>
  <TextBlock Grid.Column="2" Text="$(X $d.ToString('ddd dd/MM HH:mm', $es))" FontSize="11" Foreground="{DynamicResource Text3Brush}" Margin="12,1,0,0"/>
</Grid>
"@))
    }
}

# Revierte todo lo que MancoLab puede revertir y no deja tareas programadas huérfanas.
# Úsalo antes de borrar MancoLab. No deshace limpiezas ni desinstalaciones (no son reversibles).
function Start-ZenRemoveFootprint {
    if (-not $script:IsAdmin) { Show-ZenToast 'Abre MancoLab como administrador para revertir todo.' 'warn'; return }
    $b = Read-ZenBackup
    $ids = @($b.tweaks.Keys | Where-Object { $b.tweaks[$_].applied -and (Get-ZenTweak $_) })
    $rows = @(
        @('Se revierte', "$($ids.Count) ajuste(s) con copia de seguridad, perfiles de juego ($(@(Get-ZenGameFlagBackups).Count) valores)$(if ($script:Settings.DnsBackup) { ', tu DNS anterior' }) y el arranque escalonado ($(@(Get-ZenDelayed).Count) programas vuelven a abrirse al iniciar Windows).", 'undo'),
        @('Se quita', 'Las tareas programadas «MancoLab - Inicio» y «MancoLab - Inicio escalonado».', 'what'),
        @('No se puede deshacer', 'Limpiezas de archivos y desinstalaciones de programas: no son reversibles.', 'warn'),
        @('Tus datos', 'Las copias, el historial y tus partidas medidas se conservan en la carpeta de datos por si vuelves a usar MancoLab.', 'ok'))
    Show-ZenDialog -Title 'Dejar Windows como antes de MancoLab' -Text 'Ideal antes de borrar MancoLab o si algo no va bien y quieres empezar de cero.' -Details $rows -Ok 'Revertir todo' -Kind 'danger' -Context $ids -OnOk {
        param($i)
        try { Restore-ZenGameFlagsAll } catch { }
        try { foreach ($d in @(Get-ZenDelayed)) { Set-ZenStartupItem $d.Approved $d.ValueName $true }; $script:Settings.DelayedStartup = @(); [void](Register-ZenDelayTask @()) } catch { }
        try { Set-ZenAutostart $false; if ($ui.SetAutostart) { $ui.SetAutostart.IsChecked = $false } } catch { }
        Save-ZenJson 'settings.json' $script:Settings
        if ($script:Settings.DnsBackup) { Set-ZenDnsUi 'auto' -Confirmed }
        # el resultado de los ajustes lo anota el lote (con las mismas palabras que el cartel)
        Add-ZenChange 'revert' 'Dejar Windows como antes de MancoLab: perfiles de juego, DNS, arranque escalonado y tareas programadas restaurados.'
        if (@($i).Count) { Start-ZenBatch -Ids @($i) -Apply $false -Title 'Dejando Windows como antes de MancoLab' } else { Show-ZenToast 'Listo: no quedan cambios de MancoLab en Windows.' 'ok' }
    }
}

function Start-ZenUndoWeek {
    if (-not $script:IsAdmin) { Show-ZenToast 'Abre MancoLab como administrador para revertir ajustes.' 'warn'; return }
    $since = (Get-Date).AddDays(-7)
    $b = Read-ZenBackup
    $ids = @($b.tweaks.Keys | Where-Object { $b.tweaks[$_].applied -and $b.tweaks[$_].date -and ([datetime]::ParseExact([string]$b.tweaks[$_].date, 'yyyy-MM-dd HH:mm', $null) -ge $since) -and (Get-ZenTweak $_) })
    if ($ids.Count -eq 0) { Show-ZenToast 'No aplicaste ningún ajuste en los últimos 7 días.' 'info'; return }
    $items = @($ids | ForEach-Object { $t = Get-ZenTweak $_; @{ Text = $t.Name; Sub = "Aplicado el $($b.tweaks[$_].date)"; Checked = $true; Value = $_ } })
    Show-ZenDialog -Title 'Volver a como estaba hace 7 días' -Text "Se revertirán los $($ids.Count) ajustes que aplicaste desde el $($since.ToString('dd/MM')). Cada uno vuelve a su valor original guardado. Desmarca los que quieras conservar." `
        -Ok 'Revertir seleccionados' -Kind 'warn' -Items $items -OnOk {
        param($c) if (@($c.Selected).Count) { Start-ZenBatch -Ids @($c.Selected) -Apply $false -Title 'Volviendo a como estaba hace 7 días' }
    }
}

# ============================================================================= ajustes que se deshicieron solos
function Get-ZenRevertedTweaks {
    if ($script:TweakStates.Count -eq 0) { return @() }
    $b = Read-ZenBackup
    return @($b.tweaks.Keys | Where-Object { $b.tweaks[$_].applied -and $script:TweakStates[$_] -eq 'off' -and (Get-ZenTweak $_) } | Sort-Object)
}

function Test-ZenRevertedNotice {
    $rv = @(Get-ZenRevertedTweaks)
    $sig = ($rv -join ',')
    if ($sig -and $sig -ne [string]$script:Settings.LastRevertedSig) {
        $names = @($rv | ForEach-Object { (Get-ZenTweak $_).Name })
        Add-ZenChange 'windows' "Windows (o otro programa) deshizo $($rv.Count) ajuste(s): $($names -join ', ')." $rv
        Show-ZenToast "Windows deshizo $($rv.Count) ajuste(s) que habías aplicado. Míralo en Diagnóstico para reaplicarlos." 'warn'
    }
    if ($sig -ne [string]$script:Settings.LastRevertedSig) { $script:Settings.LastRevertedSig = $sig; Save-ZenJson 'settings.json' $script:Settings }
}

# ============================================================================= modo prueba de 10 minutos
$script:TrialMinutes = 10

function Start-ZenTrial([string]$Id) {
    $t = Get-ZenTweak $Id
    $until = (Get-Date).AddMinutes($script:TrialMinutes)
    $tr = @{}; if ($script:Settings.Trials -is [hashtable]) { $tr = $script:Settings.Trials }
    $tr[$Id] = $until.ToString('s')
    $script:Settings.Trials = $tr; Save-ZenJson 'settings.json' $script:Settings
    Add-ZenChange 'trial' "Empezaste a probar «$($t.Name)» durante $($script:TrialMinutes) minutos." @($Id)
    Show-ZenToast "Modo prueba: «$($t.Name)» se revertirá a las $($until.ToString('HH:mm')) si no confirmas que te gusta." 'info'
}

function Invoke-ZenTrialTick {
    if (-not ($script:Settings.Trials -is [hashtable]) -or $script:Settings.Trials.Count -eq 0) { return }
    if ($script:Session -or $ui.OverlayDialog.Visibility -eq 'Visible' -or $script:OvActive) { return }   # nunca en mitad de una partida
    foreach ($id in @($script:Settings.Trials.Keys)) {
        $until = [datetime]$script:Settings.Trials[$id]
        if ((Get-Date) -lt $until) { continue }
        [void]$script:Settings.Trials.Remove($id); Save-ZenJson 'settings.json' $script:Settings
        $t = Get-ZenTweak $id
        if (-not $t -or $script:TweakStates[$id] -ne 'on') { continue }
        Show-ZenDialog -Title "¿Te quedas con «$($t.Name)»?" -Text "Pasaron $($script:TrialMinutes) minutos de prueba. Si notaste el PC igual o mejor, mantenlo. Si no respondes, se revierte solo." `
            -Ok 'Mantener' -Cancel 'Revertir' -Kind 'info' -Countdown 45 -Context $id -OnOk {
            param($i) Add-ZenChange 'apply' "Decidiste mantener «$((Get-ZenTweak $i).Name)» tras probarlo." @($i)
        } -OnCancel { param($i) Start-ZenTweakJob $i $false }
        return
    }
}

# ============================================================================= modo juego automático (tarjeta en Juegos)
$script:GmOptions = [ordered]@{
    GmAuto      = @('Modo juego automático', 'Al detectar un juego de tu lista, MancoLab prepara el PC y lo deja todo como estaba al cerrarlo.')
    GmPriority  = @('Prioridad para el juego', 'El juego pasa a prioridad alta; navegador, Discord, Spotify y similares bajan a prioridad baja.')
    GmAffinity  = @('Apps de fondo en núcleos aparte', 'Las apps de fondo se mueven al último núcleo para que no interrumpan al juego (como Process Lasso).')
    GmPause     = @('Pausar descargas y tareas pesadas', 'Windows Update, la indexación y las descargas de Steam, Epic y OneDrive esperan a que termines.')
    GmRamAuto   = @('Vigilar la memoria', 'Detecta si falta RAM durante la partida. Solo vacía la caché en el caso concreto en que ayuda (memoria libre agotada con mucha caché en espera y lecturas del disco).')
    GmStutter   = @('Detectar tirones', 'Registra cada tirón con la hora y qué programa lo causó.')
    GmTempAlert = @('Avisar si algo se calienta', 'Aviso si la gráfica pasa de 85 °C, la CPU de 92 °C o la gráfica baja su velocidad.')
}

function Initialize-ZenGameModeCard {
    if ($script:GmCard) { return }
    $rows = ($script:GmOptions.Keys | ForEach-Object {
            $o = $script:GmOptions[$_]
            $sep = $(if ($_ -eq 'GmAuto') { '<Border Height="1" Background="{DynamicResource LineBrush}" Margin="0,4,0,8"/>' } else { '' })
            "<Grid Margin=`"0,6`"><StackPanel Margin=`"0,0,60,0`"><TextBlock Text=`"$(X $o[0])`" FontWeight=`"$(if ($_ -eq 'GmAuto') { 'SemiBold' } else { 'Normal' })`"/><TextBlock Text=`"$(X $o[1])`" Style=`"{DynamicResource Body}`" FontSize=`"11.5`" TextWrapping=`"Wrap`"/></StackPanel><CheckBox x:Name=`"$_`" Style=`"{DynamicResource Toggle}`" HorizontalAlignment=`"Right`" VerticalAlignment=`"Center`"/></Grid>$sep"
        }) -join "`n"
    $card = New-ZenUi @"
<Border Style="{DynamicResource Card}" Margin="0,0,0,16">
  <StackPanel>
    $(New-ZenCardHeader 'E7FC' 'Durante la partida' 'Lo que MancoLab hace solo mientras juegas. Todo vuelve a como estaba al cerrar el juego, incluso si MancoLab se cerrara de golpe.')
    <TextBlock x:Name="GmState" Text="" Style="{DynamicResource Body}" FontSize="11.5" Margin="0,0,0,6" TextWrapping="Wrap"/>
    $rows
  </StackPanel>
</Border>
"@
    $parent = $ui.GamesHost.Parent
    $idx = $(if ($script:BoostCard) { $parent.Children.IndexOf($script:BoostCard) + 1 } else { 1 })
    $parent.Children.Insert([math]::Min($idx, $parent.Children.Count), $card)
    $script:GmCard = $card
    $ui.GmState = $card.FindName('GmState')
    foreach ($k in $script:GmOptions.Keys) {
        $cb = $card.FindName($k); $ui["Tg$k"] = $cb
        $cb.IsChecked = [bool]$script:Settings[$k]
        $cb.Tag = $k
        $cb.Add_Click({ param($s) $script:Settings[[string]$s.Tag] = [bool]$s.IsChecked; Save-ZenJson 'settings.json' $script:Settings; Update-ZenGameModeCard })
    }
    Update-ZenGameModeCard
}

function Update-ZenGameModeCard {
    if (-not $script:GmCard) { return }
    $on = [bool]$script:Settings.GmAuto
    foreach ($k in $script:GmOptions.Keys) { if ($k -ne 'GmAuto') { $ui["Tg$k"].IsEnabled = $on } }
    $ui.GmState.Text = $(if (-not $script:IsAdmin) { 'Necesita abrir MancoLab como administrador para cambiar prioridades y servicios.' }
        elseif ($script:GmState -and $script:Session) { 'Activo ahora: ' + (@($script:GmState.Notes) -join ' · ') }
        elseif ($on) { 'Listo: se activará al abrir un juego de tu lista.' } else { 'Desactivado.' })
}

function Start-ZenSessionGameMode($Game, [int]$ProcId) {
    if (-not $Game -or -not $script:IsAdmin -or -not $script:Settings.GmAuto) { return }
    $opt = @{ Priority = [bool]$script:Settings.GmPriority; Affinity = [bool]$script:Settings.GmAffinity; Pause = [bool]$script:Settings.GmPause }
    if (-not ($opt.Priority -or $opt.Affinity -or $opt.Pause)) { return }
    Start-ZenJob -Serial -Quiet -Label 'Modo juego' -Arguments @($ProcId, $opt) -Work { param($p, $o) Start-ZenGameMode $p $o } -OnDone {
        param($r)
        if (-not $r) { return }
        $script:GmState = $r
        $script:Settings.GmRestore = $r; Save-ZenJson 'settings.json' $script:Settings   # por si MancoLab se cierra en plena partida
        if ($script:Session) { $script:Session.GmNotes = @($r.Notes) }
        Update-ZenGameModeCard
    }
}

function Stop-ZenSessionGameMode {
    $st = $script:GmState
    if (-not $st) { return }
    $script:GmState = $null
    Start-ZenJob -Serial -Quiet -Label 'Restaurando modo juego' -Arguments @(, $st) -Work { param($s) Stop-ZenGameMode $s } -OnDone {
        [void]$script:Settings.Remove('GmRestore'); Save-ZenJson 'settings.json' $script:Settings; Update-ZenGameModeCard
    }
}

# Al abrir MancoLab: avisa si algún archivo de datos se dañó (se recuperó de la copia anterior o no se pudo)
function Show-ZenDataIssues {
    $dir = Get-ZenDataDir
    $seen = @($script:Settings.DataIssuesSeen)
    $new = @(Get-ChildItem -LiteralPath $dir -Filter '*.danado-*' -ErrorAction SilentlyContinue | Where-Object { $seen -notcontains $_.Name })
    if (-not $new.Count) { return }
    $rows = @()
    foreach ($f in $new) {
        $base = ($f.Name -replace '\.danado-.*$', '')
        $ok = Test-Path -LiteralPath (Join-Path $dir $base)
        $rows += , @($base, $(if ($ok) { 'Estaba dañado y se recuperó la copia anterior. Puede faltar el último cambio que hiciste.' } else { 'Estaba dañado y no había copia. MancoLab empezó con ese archivo vacío.' }), $(if ($ok) { 'ok' } else { 'warn' }))
    }
    $rows += , @('Qué se hizo con el dañado', "Se guardó aparte en $dir (no se borró), por si hay que revisarlo.", 'what')
    Show-ZenDialog -Title 'Se recuperaron datos de MancoLab' -Text 'Uno o más archivos de datos de MancoLab estaban dañados (por ejemplo, por un corte de luz).' -Details $rows -Ok 'Entendido' -Cancel '' -Kind 'warn' -Context @($new | ForEach-Object { $_.Name }) -OnOk {
        param($names) $script:Settings.DataIssuesSeen = @(@($script:Settings.DataIssuesSeen) + @($names) | Where-Object { $_ } | Select-Object -Last 50); Save-ZenJson 'settings.json' $script:Settings
    }
}

# Al abrir MancoLab: si quedó algo a medias de una partida anterior, se restaura
function Restore-ZenPendingGameMode {
    $st = $script:Settings.GmRestore
    if (-not $st -or -not $script:IsAdmin) { return }
    Start-ZenJob -Serial -Quiet -Label 'Restaurando modo juego' -Arguments @(, $st) -Work { param($s) Stop-ZenGameMode $s } -OnDone {
        [void]$script:Settings.Remove('GmRestore'); Save-ZenJson 'settings.json' $script:Settings
        Write-ZenLog 'Se restauró el modo juego de una partida anterior que no terminó bien' 'info'
    }
}

# ============================================================================= durante la partida: tirones, temperaturas, GPU y RAM
function Initialize-ZenSessionExtras($S) {
    $S.Stutters = New-Object System.Collections.ArrayList
    $S.SpikeCount = 0; $S.Culprits = @{}; $S.HotTicks = 0; $S.TempWarned = $false; $S.CpuTempMax = 0
    $S.Throttle = @{}; $S.ThrottleWarned = $false; $S.MemPressure = 0; $S.MemWarned = $false; $S.RamCleans = 0; $S.RamFreed = 0.0; $S.LastRamClean = [datetime]::MinValue; $S.Ticks = 0; $S.GmNotes = @()
}

function Update-ZenSessionExtras($S) {
    if ($null -eq $S.Stutters) { Initialize-ZenSessionExtras $S }
    $S.Ticks++
    # ---- tirones
    if ($S.Current -and [double]$S.LastFps -gt 0) { if ($null -eq $S.BKind) { $S.BKind = @{} }; $S.BKind[[string]$S.Current.Kind] = 1 + [int]$S.BKind[[string]$S.Current.Kind] }
    if ($script:Settings.GmStutter -and $script:IsAdmin -and -not $script:LabRun) {
        $sp = [MancoLab.Fps]::TakeSpikes($S.Pid)
        if ($sp -and $sp.Length -gt 0 -and ((Get-Date) - $S.Start).TotalSeconds -gt 20) {
            $worst = ($sp | ForEach-Object { $_[1] } | Measure-Object -Maximum).Maximum
            $c = Get-ZenCulprit $script:LastProcs $S.Pid $(if ($S.Game) { $S.Game.Process } else { '' })
            $S.SpikeCount += $sp.Length
            $key = $(if ($c.Name) { $c.Name } else { '(juego)' })
            $S.Culprits[$key] = 1 + [int]$S.Culprits[$key]
            if ($null -eq $S.CKinds) { $S.CKinds = @{} }; $S.CKinds[[string]$c.Kind] = 1 + [int]$S.CKinds[[string]$c.Kind]
            $S.TickSpikes = [int]$S.TickSpikes + $sp.Length
            if ($S.Stutters.Count -lt 200) { [void]$S.Stutters.Add(@{ Time = (Get-Date).ToString('HH:mm:ss'); Ms = [math]::Round($worst, 0); Count = $sp.Length; Text = $c.Text; Kind = $c.Kind }) }
            $S.LastStutter = "Tirón de $([int]$worst) ms a las $((Get-Date).ToString('HH:mm:ss')): $($c.Text)."
        }
    }
    # ---- temperaturas (cada 15 s se piden; la de CPU solo si hay un sensor real)
    if (($S.Ticks % 15) -eq 1) { Start-ZenTempPoll -Now }
    $g = $ZenSync.Gpu
    $gt = $(if ($g -and $null -ne $g.Temp) { [double]$g.Temp } else { 0 })
    $ct = $(if ($script:Temps -and $script:Temps.Cpu -and $script:Temps.CpuSource -match 'Hardware') { [double]$script:Temps.Cpu } else { 0 })
    if ($ct -gt $S.CpuTempMax) { $S.CpuTempMax = $ct }
    if ($gt -ge 85 -or $ct -ge 92) { $S.HotTicks++ } else { $S.HotTicks = [math]::Max([double]0, $S.HotTicks - 1) }
    if ($script:Settings.GmTempAlert -and -not $S.TempWarned -and $S.HotTicks -ge 15) {
        $S.TempWarned = $true
        $what = $(if ($gt -ge 85) { "la gráfica está a $([int]$gt) °C" } else { "el procesador está a $([int]$ct) °C" })
        Show-ZenToast "Cuidado: $what. A esas temperaturas baja su velocidad y pierdes FPS. Revisa ventiladores, polvo y la ventilación de la caja." 'warn'
        Write-ZenLog "Temperatura alta en partida: $what" 'warn'
    }
    # ---- ¿la GPU baja su velocidad? (NVIDIA, cada 5 s con carga alta)
    if (($S.Ticks % 5) -eq 0 -and $g -and $g.Load -ge 70 -and -not $script:ThrottleJob) {
        $script:ThrottleJob = $true
        Start-ZenJob -Quiet -Label 'GPU' -Work { Get-ZenGpuThrottle } -OnDone {
            param($r)
            $script:ThrottleJob = $false
            $s2 = $script:Session
            if (-not $r -or -not $s2 -or -not $r.Kind) { return }
            $s2.Throttle[$r.Kind] = 1 + [int]$s2.Throttle[$r.Kind]
            $s2.ThrottleText = "por $($r.Reasons -join ' y ')$(if ($r.Clock -and $r.MaxClock) { " ($([int]$r.Clock) de $([int]$r.MaxClock) MHz)" })"
            if ($script:Settings.GmTempAlert -and -not $s2.ThrottleWarned -and [int]$s2.Throttle[$r.Kind] -ge 3) {
                $s2.ThrottleWarned = $true
                $tip = $(switch ($r.Kind) { 'thermal' { 'Mejora la ventilación o limpia el polvo.' } 'power' { 'Es su límite de consumo: normal en gráficas de portátil; en escritorio revisa la fuente y los cables de alimentación.' } default { 'Revisa la temperatura y la fuente de alimentación.' } })
                Show-ZenToast "La gráfica está bajando su velocidad $($s2.ThrottleText). $tip" 'warn'
            }
        }
    }
    # ---- RAM: liberar la caché en espera solo cuando la memoria libre se agota
    # ---- RAM (2.7): cada 15 s se mira la presión de memoria; solo se libera la caché en el caso técnico
    # en que ayuda (libre agotada + mucha caché en espera + lecturas del disco). Si falta memoria de verdad,
    # se registra y se avisa: purgar no lo arreglaría.
    if ($script:Settings.GmRamAuto -and $script:IsAdmin -and ($S.Ticks % 15) -eq 0 -and -not $script:MemJob) {
        $script:MemJob = $true
        $canPurge = (((Get-Date) - $S.LastRamClean).TotalSeconds -gt 120)
        Start-ZenJob -Quiet -Label 'Memoria' -Arguments @($canPurge) -Work {
            param($cp)
            $v = Get-ZenMemoryVerdict (Get-ZenMemoryState)
            if ($cp -and $v.Purge) { $v.Clean = Invoke-ZenRamClean 'standby' }
            $v
        } -OnDone {
            param($v)
            $script:MemJob = $false
            $s2 = $script:Session
            if (-not $v -or -not $s2) { return }
            if ($v.Clean) { $s2.LastRamClean = Get-Date; $s2.RamCleans++; $s2.RamFreed += [double]$v.Clean.Freed; Write-ZenLog "Caché de memoria liberada en partida (motivo: $($v.Evidence))" 'info' }
            if ($v.Kind -eq 'pressure') {
                $s2.MemPressure++
                if (-not $s2.MemWarned) { $s2.MemWarned = $true; Show-ZenToast "Presión de memoria: $($v.Text)" 'warn' }
            }
        }
    }
    try { Add-ZenTimelineSample $S } catch { }
    if ($script:CurrentPage -eq 'live' -and ($S.Ticks % 5) -eq 0) { Show-ZenTimeline }
    if ($S.LastStutter -and $script:CurrentPage -eq 'live' -and $S.LastFps -gt 0) { $ui.LiveFpsStatus.Text = "$($S.SpikeCount) tirones en esta partida. Último: $($S.LastStutter)" }
}

function Get-ZenSessionExtrasSummary($S) {
    if ($null -eq $S.Stutters) { return @{} }
    $top = ($S.Culprits.GetEnumerator() | Sort-Object Value -Descending | Select-Object -First 3 | ForEach-Object {
            $n = $_.Key
            $txt = $(if ($n -eq '(juego)') { 'el propio juego' } elseif ($script:ZenCulpritNames.ContainsKey($n)) { $script:ZenCulpritNames[$n] } else { $n })
            "$txt ($($_.Value))"
        }) -join ', '
    $gtMax = $null
    return @{
        Stutters = [int]$S.SpikeCount; StutterTop = $top; StutterList = @($S.Stutters | Select-Object -First 40)
        CpuTempMax = $(if ($S.CpuTempMax) { [int]$S.CpuTempMax } else { $null })
        Throttle = $(if ($S.ThrottleText) { $S.ThrottleText } else { '' }); RamCleans = [int]$S.RamCleans; RamFreed = [double]$S.RamFreed; MemPressure = [int]$S.MemPressure
        GameMode = @($S.GmNotes)
        BottleShare = $(if ($S.BKind) { $t = [math]::Max([double]1, ($S.BKind.Values | Measure-Object -Sum).Sum); $h = @{}; foreach ($k in @($S.BKind.Keys)) { $h[$k] = [math]::Round($S.BKind[$k] / $t * 100) }; $h } else { @{} })
        StutterKinds = $(if ($S.CKinds) { $S.CKinds } else { @{} })
        Timeline = $(if ($S.Tl -and $S.Tl.Count -ge 10) { @(Compress-ZenTimeline $S.Tl 240) } else { $null })
    }
}

function Show-ZenSessionDetail([string]$Name, $s) {
    if (-not $s) { return }
    $d = [datetime]$s.Date
    $rows = @()
    $rows += , @('Rendimiento', "Media $([int]$s.Avg) FPS · 1 % bajos $([int]$s.Low1)$(if ($s.Low01) { " · 0,1 % bajos $([int]$s.Low01)" }) · mín/máx $([int]$s.Min)/$([int]$s.Max). Cuello de botella principal: $($s.Bottleneck).", 'feel')
    if ($null -ne $s.Stutters) {
        if ([int]$s.Stutters -eq 0) { $rows += , @('Tirones', 'Ningún tirón detectado: la partida fue fluida.', 'ok') }
        else {
            $lines = @(@($s.StutterList) | Select-Object -First 8 | ForEach-Object { "• $($_.Time) · $($_.Ms) ms · $($_.Text)" }) -join "`n"
            $rows += , @("$($s.Stutters) tirones", "Causas más frecuentes: $($s.StutterTop).`n$lines", 'warn')
        }
    }
    # comparación con la partida anterior del mismo juego
    $g = @($script:Games | Where-Object { $_.Name -eq $Name }) | Select-Object -First 1
    if ($g) {
        $prev = @(@($g.Sessions) | Where-Object { $_ -and $_.Date -and [datetime]$_.Date -lt $d } | Sort-Object { [datetime]$_.Date }) | Select-Object -Last 1
        $cmp = Compare-ZenSessions $s $prev
        if ($cmp) { $rows += , @("$($cmp.Head) ($(([datetime]$prev.Date).ToString('dd/MM')))", $cmp.Text, $cmp.Sev) }
    }
    $temp = @()
    if ($s.TempMax) { $temp += "gráfica máx. $([int]$s.TempMax) °C" }
    if ($s.CpuTempMax) { $temp += "procesador máx. $([int]$s.CpuTempMax) °C" }
    if ($s.Throttle) { $temp += "la gráfica bajó su velocidad $($s.Throttle)" }
    if ($temp.Count) { $rows += , @('Temperaturas', (($temp -join ' · ') + '.'), $(if ($s.Throttle -or $s.TempMax -ge 85) { 'warn' } else { 'what' })) }
    $gm = @()
    if (@($s.GameMode).Count) { $gm += @($s.GameMode) }
    if ($s.MemPressure) { $gm += "presión de memoria detectada $($s.MemPressure) vez/veces (faltó RAM)" }
    if ($s.RamCleans) { $gm += "RAM liberada sola $(if ([int]$s.RamCleans -eq 1) { 'una vez' } else { "$($s.RamCleans) veces" }) ($(Format-ZenBytes $s.RamFreed) en total)" }
    if ($gm.Count -and ((Test-ZenAdvanced) -or $s.MemPressure)) { $rows += , @('Modo juego', (($gm -join ' · ') + '.'), 'what') }
    foreach ($f in @(Get-ZenSessionDiagnosis $s)) { $rows += , @("$($f.Title) · confianza $($f.Conf)", "$($f.Meaning) Evidencia: $($f.Evidence) $($f.Rec)", $(if ($f.Sev -eq 'ok') { 'ok' } elseif ($f.Sev -eq 'info') { 'what' } else { 'warn' })) }
    if ($s.Timeline) { $script:TlPinned = @{ Name = $Name; S = $s }; Show-ZenTimeline }
    Show-ZenDialog -Title "$Name · $($d.ToString('dd/MM HH:mm'))" -Text "Partida de $([int]$s.Minutes) minutos.$(if ($s.Timeline) { ' Su línea de tiempo queda abierta en «En vivo».' })" -Details $rows -Ok 'Cerrar' -Cancel '' -Kind 'info'
}

# ============================================================================= antes y después
function Get-ZenLastOptimization {
    $c = @(Get-ZenChanges | Where-Object { $_.Kind -in 'apply', 'profile' } | Sort-Object { $_.Date } -Descending) | Select-Object -First 1
    return $c
}

function Get-ZenBeforeAfter($Game, $Change) {
    if (-not $Game -or -not $Change) { return $null }
    $cd = [datetime]$Change.Date
    $ss = @(@($Game.Sessions) | Where-Object { $_ -and [double]$_.Minutes -ge 2 -and [double]$_.Avg -gt 0 })
    $before = @($ss | Where-Object { [datetime]$_.Date -lt $cd } | Select-Object -Last 3)
    $after = @($ss | Where-Object { [datetime]$_.Date -gt $cd } | Select-Object -Last 3)
    $r = @{ Game = $Game.Name; Before = $before.Count; After = $after.Count; Change = $Change }
    if ($before.Count -and $after.Count) {
        $avgB = ($before | ForEach-Object { [double]$_.Avg } | Measure-Object -Average).Average
        $avgA = ($after | ForEach-Object { [double]$_.Avg } | Measure-Object -Average).Average
        $lowB = ($before | ForEach-Object { [double]$_.Low1 } | Measure-Object -Average).Average
        $lowA = ($after | ForEach-Object { [double]$_.Low1 } | Measure-Object -Average).Average
        $r.AvgPct = $(if ($avgB -gt 0) { ($avgA - $avgB) / $avgB * 100 } else { 0 })
        $r.LowPct = $(if ($lowB -gt 0) { ($lowA - $lowB) / $lowB * 100 } else { 0 })
        $r.AvgB = $avgB; $r.AvgA = $avgA; $r.LowB = $lowB; $r.LowA = $lowA
        $stB = @($before | Where-Object { $null -ne $_.Stutters }); $stA = @($after | Where-Object { $null -ne $_.Stutters })
        if ($stB.Count -and $stA.Count) {
            $r.StutB = ($stB | ForEach-Object { [double]$_.Stutters / [math]::Max([double]1, [double]$_.Minutes) } | Measure-Object -Average).Average * 10
            $r.StutA = ($stA | ForEach-Object { [double]$_.Stutters / [math]::Max([double]1, [double]$_.Minutes) } | Measure-Object -Average).Average * 10
        }
    }
    return $r
}

function Format-ZenPct([double]$P) { $(if ($P -ge 0) { '+' } else { '−' }) + ('{0:N0} %' -f [math]::Abs($P)) }

function New-ZenBeforeAfterEl($R, [switch]$Compact) {
    $c = $R.Change; $cd = ([datetime]$c.Date).ToString('dd/MM')
    if ($null -eq $R.AvgPct) {
        $msg = $(if ($R.Before -eq 0) { "Aún no hay partidas de $($R.Game) de antes del $cd para comparar." } else { "Juega una partida de $($R.Game) (2 minutos o más) para ver si los cambios del $cd te dieron más FPS." })
        return New-ZenUi "<TextBlock Text=`"$(X $msg)`" Style=`"{DynamicResource Body}`" TextWrapping=`"Wrap`" Margin=`"0,4`"/>"
    }
    $good = ($R.AvgPct -ge 2 -or $R.LowPct -ge 4); $bad = ($R.AvgPct -le -5 -and $R.LowPct -le 0)
    $col = $(if ($bad) { 'ErrBrush' } elseif ($good) { 'OkBrush' } else { 'Text2Brush' })
    $verdict = $(if ($bad) { 'Rinde peor que antes: puedes deshacer esos cambios.' } elseif ($good) { 'Los cambios te dieron más rendimiento.' } else { 'Sin diferencia clara: los cambios no afectaron mucho a este juego.' })
    $stut = $(if ($null -ne $R.StutB) { " · tirones cada 10 min: $([math]::Round($R.StutB,1)) → $([math]::Round($R.StutA,1))" } else { '' })
    $el = New-ZenUi @"
<Border BorderBrush="{DynamicResource LineBrush}" BorderThickness="0,0,0,1" Padding="0,10">
  <Grid>
    <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
    <StackPanel>
      <TextBlock Text="$(X $R.Game)" FontWeight="SemiBold" FontSize="13"/>
      <TextBlock Text="$(X "$verdict $($R.Before) partida(s) antes del $cd y $($R.After) después$stut.")" Style="{DynamicResource Body}" FontSize="11.5" TextWrapping="Wrap"/>
    </StackPanel>
    <StackPanel Grid.Column="1" Margin="16,0,0,0" HorizontalAlignment="Right"><TextBlock Text="$(Format-ZenPct $R.AvgPct)" FontSize="18" Foreground="{DynamicResource $col}" HorizontalAlignment="Right"/><TextBlock Text="FPS medio" FontSize="10.5" Foreground="{DynamicResource Text3Brush}" HorizontalAlignment="Right"/></StackPanel>
    <StackPanel Grid.Column="2" Margin="16,0,0,0" HorizontalAlignment="Right"><TextBlock Text="$(Format-ZenPct $R.LowPct)" FontSize="18" Foreground="{DynamicResource $col}" HorizontalAlignment="Right"/><TextBlock Text="1 % bajos" FontSize="10.5" Foreground="{DynamicResource Text3Brush}" HorizontalAlignment="Right"/></StackPanel>
  </Grid>
</Border>
"@
    if ($bad -and @($c.Ids).Count -and -not $Compact) {
        $b = New-ZenUi '<Button Style="{DynamicResource BtnSecondary}" Content="Deshacer esos cambios" HorizontalAlignment="Left" Margin="0,6,0,4"/>'
        $b.Tag = @($c.Ids)
        Add-ZenClick $b { param($s) Start-ZenBatch -Ids @($s.Tag | Where-Object { $script:TweakStates[$_] -eq 'on' }) -Apply $false -Title 'Deshaciendo los últimos cambios' }
        $sp = New-Object Windows.Controls.StackPanel; [void]$sp.Children.Add($el); [void]$sp.Children.Add($b); return $sp
    }
    return $el
}

function Initialize-ZenBeforeAfterCard {
    $card = New-ZenUi @"
<Border Style="{DynamicResource Card}" Margin="0,0,0,14">
  <StackPanel>
    $(New-ZenCardHeader 'E9D2' 'Antes y después' 'Compara tus partidas de cada juego antes y después de tu última optimización: así sabes qué funcionó.')
    <StackPanel x:Name="BaList"/>
    <TextBlock Text="Se comparan partidas del mismo juego de 2 minutos o más. El mapa, el modo y la gente en pantalla también influyen: cuantas más partidas, más fiable." FontSize="11" Foreground="{DynamicResource Text3Brush}" TextWrapping="Wrap" Margin="0,10,0,0"/>
  </StackPanel>
</Border>
"@
    $ui.LiveStack.Children.Insert(1, $card)
    $ui.BaList = $card.FindName('BaList')
}

function Show-ZenBeforeAfter {
    if (-not $ui.BaList) { return }
    $ui.BaList.Children.Clear()
    $c = Get-ZenLastOptimization
    if (-not $c) { [void]$ui.BaList.Children.Add((New-ZenUi '<TextBlock Text="Cuando apliques ajustes o un perfil, MancoLab comparará automáticamente tus partidas de antes y de después." Style="{DynamicResource Body}" TextWrapping="Wrap"/>')); return }
    [void]$ui.BaList.Children.Add((New-ZenUi "<TextBlock Text=`"$(X "Última optimización: $(([datetime]$c.Date).ToString('dd/MM HH:mm')) · $($c.Text)")`" FontSize=`"11.5`" Foreground=`"{DynamicResource Text2Brush}`" TextWrapping=`"Wrap`" Margin=`"0,0,0,4`"/>"))
    $any = $false
    foreach ($g in @($script:Games | Where-Object { @($_.Sessions).Count })) {
        $r = Get-ZenBeforeAfter $g $c
        if ($r -and ($r.Before -or $r.After)) { [void]$ui.BaList.Children.Add((New-ZenBeforeAfterEl $r)); $any = $true }
    }
    if (-not $any) { [void]$ui.BaList.Children.Add((New-ZenUi '<TextBlock Text="Juega con MancoLab abierto: cada partida se mide sola y aquí verás la diferencia." Style="{DynamicResource Body}" TextWrapping="Wrap" Margin="0,4"/>')) }
}

# ============================================================================= diagnósticos extra
function Start-ZenExtraChecks {
    if ($script:ExtraRunning) { return }
    $script:ExtraRunning = $true
    $paths = @(@($script:Games) | ForEach-Object { @{ Name = $_.Name; Path = $_.Path; Source = $_.Source } })
    Start-ZenJob -Quiet -Label 'Comprobaciones extra' -Arguments @(, $paths) -Work { param($p) Get-ZenExtraChecks $p } -OnDone {
        param($r)
        $script:ExtraRunning = $false
        if ($r) { $script:Extra = $r; Update-ZenDiagnostics; if ($script:CurrentPage -eq 'uninstall') { Show-ZenBloatCard } }
    }
}

function Get-ZenExtraDiagnostics {
    $out = @()
    $inv = $script:Inventory; $x = $script:Extra
    # ---- ajustes que se deshicieron
    $rv = @(Get-ZenRevertedTweaks)
    if ($rv.Count) {
        $out += @{ Severity = 'warn'; Title = "Windows deshizo $($rv.Count) ajuste(s) que habías aplicado"; Desc = "$(@($rv | ForEach-Object { (Get-ZenTweak $_).Name }) -join ', '). Suele pasar tras una actualización grande de Windows o si otro programa los cambió."; FixType = 'reapply'; FixArg = ($rv -join ','); FixLabel = 'Reaplicar' }
    }
    # ---- salud del SSD
    foreach ($d in @($inv.Disks)) {
        if ($null -eq $d.Wear -or [string]$d.Media -notmatch 'SSD') { continue }
        $hrs = $(if ($d.Hours) { " · $('{0:N0}' -f [double]$d.Hours) horas de uso" } else { '' })
        if ($d.Wear -ge 90) { $out += @{ Severity = 'error'; Title = "SSD casi agotado: $($d.Name) ($($d.Wear) % de desgaste)"; Desc = "Le queda poca vida útil$hrs. Haz copia de tus archivos importantes y plantéate cambiarlo pronto." } }
        elseif ($d.Wear -ge 70) { $out += @{ Severity = 'warn'; Title = "SSD con bastante desgaste: $($d.Name) ($($d.Wear) %)"; Desc = "Todavía funciona bien$hrs, pero conviene tener copias de seguridad." } }
        else { $out += @{ Severity = 'ok'; Title = "SSD sano: $($d.Name)"; Desc = "Desgaste $($d.Wear) %$hrs." } }
    }
    if (-not $x) { return $out }
    # ---- TRIM
    $hasSsd = [bool](@($inv.Disks) | Where-Object { [string]$_.Media -match 'SSD' })
    if ($hasSsd -and $x.Trim -eq $false) { $out += @{ Severity = 'warn'; Title = 'TRIM desactivado en tu SSD'; Desc = 'Sin TRIM el SSD se vuelve más lento con el tiempo y se desgasta más. Windows debería tenerlo siempre activo.'; FixType = 'trim'; FixArg = ''; FixLabel = 'Activar TRIM' } }
    elseif ($hasSsd -and $x.Trim) { $out += @{ Severity = 'ok'; Title = 'TRIM activo en tu SSD'; Desc = 'El SSD mantiene su velocidad con el tiempo. Puedes lanzarlo a mano en Utilidades → Optimizar SSD.' } }
    # ---- antivirus duplicados
    $av = @($x.Av | Where-Object { $_.On })
    if ($av.Count -ge 2) { $out += @{ Severity = 'error'; Title = "Tienes $($av.Count) antivirus activos a la vez"; Desc = "$(@($av | ForEach-Object { $_.Name }) -join ' y '). Dos antivirus analizan cada archivo dos veces y chocan entre sí: más tirones y cargas lentas. Deja solo uno (Defender es suficiente)."; FixType = 'page'; FixArg = 'uninstall'; FixLabel = 'Ir al desinstalador' } }
    elseif ($av.Count -eq 1 -and -not $av[0].Defender) { $out += @{ Severity = 'info'; Title = "Antivirus: $($av[0].Name)"; Desc = 'Usas un solo antivirus, correcto. Si lo instaló el fabricante como prueba, Windows Defender protege igual y pesa menos.' } }
    # ---- juegos en disco mecánico
    $hddGames = @($x.Games | Where-Object { $_.Media -eq 'HDD' })
    if ($hddGames.Count) {
        $ssdVol = @($inv.Volumes | Where-Object { $m = $x.Media[([string]$_.Letter).ToUpper()]; $m -and $m.Media -eq 'SSD' -and $_.Free -gt 60GB }) | Select-Object -First 1
        if ($ssdVol) {
            $names = @($hddGames | Select-Object -First 4 | ForEach-Object { $_.Name }) -join ', '
            $out += @{ Severity = 'warn'; Title = "$($hddGames.Count) juego(s) en el disco mecánico"; Desc = "$names. Tu SSD $($ssdVol.Letter) tiene $(Format-ZenBytes $ssdVol.Free 0) libres: moverlos acaba con los tirones al cargar texturas. Steam: Propiedades → Archivos instalados → Mover carpeta. Epic: Ajustes del juego → Mover (o desinstalar y reinstalar en el SSD)."; FixType = 'page'; FixArg = 'games'; FixLabel = 'Ver mis juegos' }
        }
    }
    # ---- USB
    foreach ($u in @($x.Usb | Where-Object { $_.Hub })) {
        $out += @{ Severity = 'info'; Title = "Tu $(if ($u.Kind -eq 'Mouse') { 'mouse' } else { 'teclado' }) está conectado a través de un hub USB"; Desc = "$($u.Name) pasa por «$($u.Hub)». Para la menor latencia y sin cortes, conéctalo directo a un puerto trasero de la placa base (no al frontal de la caja ni a un hub o al monitor)." }
    }
    # ---- latencia de drivers
    $dl = $script:Settings.DpcLast
    if ($dl -and $dl.Worst) {
        $top = @($dl.Rows)[0]
        $who = $(if ($top.Friendly) { "$($top.Friendly) ($($top.File))" } else { $top.File })
        if ($dl.Worst -ge 1000) { $out += @{ Severity = 'error'; Title = "Driver con picos de latencia: $who"; Desc = "Llegó a $($dl.Worst) µs en la última medición ($(([datetime]$dl.Date).ToString('dd/MM'))). Por encima de 1000 µs causa tirones y crujidos de audio. Actualiza o reinstala ese driver desde la web del fabricante."; FixType = 'page'; FixArg = 'tools'; FixLabel = 'Medir de nuevo' } }
        elseif ($dl.Worst -ge 500) { $out += @{ Severity = 'warn'; Title = "Latencia de drivers algo alta: $who"; Desc = "Máximo de $($dl.Worst) µs. No es grave, pero si notas tirones o cortes de audio, actualiza ese driver."; FixType = 'page'; FixArg = 'tools'; FixLabel = 'Medir de nuevo' } }
        else { $out += @{ Severity = 'ok'; Title = 'Latencia de drivers correcta'; Desc = "Ningún driver pasó de $($dl.Worst) µs en la última medición." } }
    } elseif ($x.Irq -and ($x.Irq.Dpc + $x.Irq.Isr) -ge 5) {
        $out += @{ Severity = 'warn'; Title = ('Muchas interrupciones de drivers ({0:N1} % de la CPU en reposo)' -f ($x.Irq.Dpc + $x.Irq.Isr)); Desc = 'Algún driver está ocupando el procesador más de la cuenta, algo que causa tirones. Mide la latencia de drivers para saber cuál es.'; FixType = 'page'; FixArg = 'tools'; FixLabel = 'Medir latencia' }
    }
    # ---- red (último análisis, si tiene menos de 7 días)
    $n = $script:Settings.NetLast
    if ($n -and ((Get-Date) - [datetime]$n.Date).TotalDays -lt 7) {
        foreach ($f in @($n.Findings | Where-Object { $_.Sev -in 'warn', 'error', 'ok' } | Select-Object -First 3)) { $out += @{ Severity = $f.Sev; Title = "Red: $($f.Title)"; Desc = "$($f.Text) (medido el $(([datetime]$n.Date).ToString('dd/MM')), confianza $($f.Conf))"; FixType = 'page'; FixArg = 'network'; FixLabel = 'Ver la red' } }
    }
    # ---- software del fabricante
    $bl = @($x.Bloat | Where-Object { $_.V -ne 'keep' })
    if ($bl.Count) { $out += @{ Severity = 'info'; Title = "$($bl.Count) programa(s) del fabricante o extras que puedes quitar"; Desc = "$(@($bl | Select-Object -First 4 | ForEach-Object { $_.Group } | Select-Object -Unique) -join ', '). En el Desinstalador verás cuáles son seguros de quitar y por qué."; FixType = 'page'; FixArg = 'uninstall'; FixLabel = 'Revisar' } }
    return $out
}

function Invoke-ZenTrimFix {
    if (-not $script:IsAdmin) { Show-ZenToast 'Abre MancoLab como administrador para activar TRIM.' 'warn'; return }
    Start-ZenJob -Label 'Activando TRIM' -Work { & fsutil.exe behavior set DisableDeleteNotify 0 | Out-Null; Get-ZenTrimEnabled } -OnDone {
        param($r)
        if ($r) { Add-ZenChange 'apply' 'Activaste TRIM en el SSD.'; Show-ZenToast 'TRIM activado.' 'ok'; if ($script:Extra) { $script:Extra.Trim = $true }; Update-ZenDiagnostics }
        else { Show-ZenToast 'No se pudo activar TRIM.' 'error' }
    }
}

# ============================================================================= utilidades: test de polling del mouse
function Initialize-ZenToolCards {
    # ---------- polling
    $poll = New-ZenUi @"
<Border Style="{DynamicResource Card}" Margin="0,0,0,14">
  <StackPanel>
    $(New-ZenCardHeader 'E962' 'Test de polling del mouse' 'Mide cuántas veces por segundo informa tu mouse al PC (125, 500, 1000 Hz…). Pulsa Empezar y muévelo en círculos rápidos 5 segundos.')
    <Grid>
      <StackPanel Orientation="Horizontal">
        <TextBlock x:Name="PollHz" Text="—" Style="{DynamicResource Num}" FontSize="38"/>
        <TextBlock Text="Hz" FontSize="14" Foreground="{DynamicResource Text2Brush}" VerticalAlignment="Bottom" Margin="6,0,0,8"/>
      </StackPanel>
      <Button x:Name="BtnPoll" Style="{DynamicResource BtnPrimary}" Content="Empezar" HorizontalAlignment="Right" VerticalAlignment="Center"/>
    </Grid>
    <TextBlock x:Name="PollText" Text="Funciona con cualquier mouse por cable o inalámbrico." Style="{DynamicResource Body}" TextWrapping="Wrap" Margin="0,6,0,0"/>
  </StackPanel>
</Border>
"@
    $ui.ToolsColL.Children.Insert([math]::Min([double]2, $ui.ToolsColL.Children.Count), $poll)
    foreach ($n in 'PollHz', 'BtnPoll', 'PollText') { $ui[$n] = $poll.FindName($n) }
    Add-ZenClick $ui.BtnPoll { Start-ZenPollTest }

    # ---------- sensibilidad
    $chips = ($script:ZenSensGames.Keys | ForEach-Object { "<RadioButton GroupName=`"SensFrom`" Style=`"{DynamicResource Chip}`" Tag=`"$_`" Content=`"$(X ($script:ZenSensGames[$_].Name -replace '\s*\(.*\)$', ''))`" Margin=`"0,0,6,6`"/>" }) -join ''
    $sens = New-ZenUi @"
<Border Style="{DynamicResource Card}" Margin="0,0,0,14">
  <StackPanel>
    $(New-ZenCardHeader 'E7FC' 'Calculadora de sensibilidad' 'Pasa tu sensibilidad de un juego a otro para que la puntería se sienta igual (mismos cm por vuelta de 360°).')
    <TextBlock Text="Juego de origen" Style="{DynamicResource Label}" Margin="0,0,0,6"/>
    <WrapPanel x:Name="SensChips">$chips</WrapPanel>
    <Grid Margin="0,8,0,0">
      <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="12"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
      <StackPanel><TextBlock Text="Sensibilidad en el juego" Style="{DynamicResource Label}" Margin="0,0,0,6"/><TextBox x:Name="SensIn" Tag="Ej. 0,4"/></StackPanel>
      <StackPanel Grid.Column="2"><TextBlock Text="DPI del mouse" Style="{DynamicResource Label}" Margin="0,0,0,6"/><TextBox x:Name="SensDpi" Tag="Ej. 800" Text="800"/></StackPanel>
    </Grid>
    <TextBlock x:Name="SensCm" Text="" FontSize="12.5" FontWeight="SemiBold" Margin="0,12,0,4" TextWrapping="Wrap"/>
    <StackPanel x:Name="SensOut"/>
  </StackPanel>
</Border>
"@
    $ui.ToolsColR.Children.Insert([math]::Min([double]1, $ui.ToolsColR.Children.Count), $sens)
    foreach ($n in 'SensChips', 'SensIn', 'SensDpi', 'SensCm', 'SensOut') { $ui[$n] = $sens.FindName($n) }
    $first = $true
    foreach ($c in $ui.SensChips.Children) { if ($first) { $c.IsChecked = $true; $first = $false }; $c.Add_Checked({ Update-ZenSensCalc }) }
    $ui.SensIn.Add_TextChanged({ Update-ZenSensCalc })
    $ui.SensDpi.Add_TextChanged({ Update-ZenSensCalc })

    # ---------- latencia de drivers
    $dpc = New-ZenUi @"
<Border Style="{DynamicResource Card}" Margin="0,0,0,14">
  <StackPanel>
    $(New-ZenCardHeader 'E9D9' 'Latencia de drivers' 'Mide durante 10 segundos qué drivers ocupan el procesador más tiempo (como LatencyMon). Úsalo si notas tirones aunque tengas buenos FPS o si el audio cruje.')
    <Grid><TextBlock x:Name="DpcStatus" Text="Cierra juegos y programas pesados antes de medir." Style="{DynamicResource Body}" TextWrapping="Wrap" Margin="0,0,130,0" VerticalAlignment="Center"/><Button x:Name="BtnDpc" Style="{DynamicResource BtnPrimary}" Content="Medir 10 s" HorizontalAlignment="Right"/></Grid>
    <StackPanel x:Name="DpcList" Margin="0,10,0,0"/>
  </StackPanel>
</Border>
"@
    $ui.ToolsColR.Children.Insert([math]::Min([double]2, $ui.ToolsColR.Children.Count), $dpc)
    foreach ($n in 'DpcStatus', 'BtnDpc', 'DpcList') { $ui[$n] = $dpc.FindName($n) }
    Add-ZenClick $ui.BtnDpc { Start-ZenDpcMeasure }
    if ($script:Settings.DpcLast) { Show-ZenDpcResult $script:Settings.DpcLast }

    # ---------- guía del panel de la gráfica
    $gg = New-ZenUi @"
<Border Style="{DynamicResource Card}" Margin="0,0,0,14">
  <StackPanel>
    $(New-ZenCardHeader 'E1E4' 'Panel de tu gráfica' 'Las opciones del driver que más se notan en juegos, adaptadas a tu gráfica y tu monitor. MancoLab no las cambia: te dice dónde están y para qué sirven.')
    <StackPanel x:Name="GpuGuideList"/>
    <Button x:Name="BtnGpuPanel" Style="{DynamicResource BtnSecondary}" Content="Abrir el panel de la gráfica" HorizontalAlignment="Left" Margin="0,8,0,0"/>
  </StackPanel>
</Border>
"@
    $ui.ToolsColL.Children.Add($gg) | Out-Null
    foreach ($n in 'GpuGuideList', 'BtnGpuPanel') { $ui[$n] = $gg.FindName($n) }
    Add-ZenClick $ui.BtnGpuPanel { Open-ZenGpuPanel }

    # ---------- apps preinstaladas (2.10)
    $bl = New-ZenUi @"
<Border Style="{DynamicResource Card}" Margin="0,0,0,14">
  <StackPanel>
    $(New-ZenCardHeader 'E74D' 'Quitar apps preinstaladas' 'Apps que vienen con Windows y casi nadie usa. Se quitan solo para tu usuario y puedes volver a instalarlas gratis desde Microsoft Store. Las de Xbox no aparecen para no romper Game Pass.')
    <Grid><TextBlock x:Name="BloatStatus" Text="Pulsa Buscar para ver cuáles tienes instaladas." Style="{DynamicResource Body}" TextWrapping="Wrap" Margin="0,0,130,0" VerticalAlignment="Center"/><Button x:Name="BtnBloatScan" Style="{DynamicResource BtnSecondary}" Content="Buscar" HorizontalAlignment="Right"/></Grid>
    <WrapPanel x:Name="BloatList" Margin="0,10,0,0"/>
    <Button x:Name="BtnBloatRemove" Style="{DynamicResource BtnPrimary}" Content="Quitar las marcadas" HorizontalAlignment="Left" Margin="0,8,0,0" Visibility="Collapsed"/>
  </StackPanel>
</Border>
"@
    $ui.ToolsColL.Children.Add($bl) | Out-Null
    foreach ($n in 'BloatStatus', 'BtnBloatScan', 'BloatList', 'BtnBloatRemove') { $ui[$n] = $bl.FindName($n) }
    Add-ZenClick $ui.BtnBloatScan { Start-ZenBloatScan }
    Add-ZenClick $ui.BtnBloatRemove { Confirm-ZenBloatRemove }
}

function Start-ZenBloatScan {
    $ui.BtnBloatScan.IsEnabled = $false; $ui.BloatStatus.Text = 'Buscando…'
    Start-ZenJob -Quiet -Label 'Apps preinstaladas' -Work { Get-ZenBloatApps } -OnDone {
        param($r)
        $ui.BtnBloatScan.IsEnabled = $true; $ui.BtnBloatScan.Content = 'Volver a buscar'
        Show-ZenBloatList @($r | Where-Object { $_ })
    }
}

function Show-ZenBloatList($Apps) {
    $ui.BloatList.Children.Clear()
    if (@($Apps).Count -eq 0) { $ui.BloatStatus.Text = 'No tienes ninguna de estas apps instaladas. Nada que quitar.'; $ui.BtnBloatRemove.Visibility = 'Collapsed'; return }
    foreach ($a in @($Apps | Sort-Object { -[int]$_.Pick }, { $_.Name })) {
        $cb = New-ZenUi "<CheckBox Style=`"{DynamicResource Check}`" Content=`"$(X $a.Name)`" Tag=`"$(X $a.Pkg)`" Margin=`"0,0,16,8`" MinWidth=`"190`"/>"
        $cb.IsChecked = [bool]$a.Pick
        [void]$ui.BloatList.Children.Add($cb)
    }
    $ui.BloatStatus.Text = "Tienes $(@($Apps).Count) de estas apps. Vienen marcadas las que casi nadie usa; desmarca las que quieras conservar."
    $ui.BtnBloatRemove.Visibility = 'Visible'
}

function Confirm-ZenBloatRemove {
    $pick = @($ui.BloatList.Children | Where-Object { $_.IsChecked })
    if ($pick.Count -eq 0) { Show-ZenToast 'Marca al menos una app' 'warn'; return }
    $names = @($pick | ForEach-Object { [string]$_.Content })
    Show-ZenDialog -Title "¿Quitar $($pick.Count) app(s)?" -Text "Se quitarán para tu usuario: $($names -join ', '). Puedes volver a instalarlas cuando quieras desde Microsoft Store." -Ok 'Quitar' -Kind 'trash' -Context @($pick | ForEach-Object { [string]$_.Tag }) -OnOk {
        param($pkgs)
        $ui.BtnBloatRemove.IsEnabled = $false; $ui.BloatStatus.Text = 'Quitando apps…'
        if ($script:PreviewMode) { $ui.BtnBloatRemove.IsEnabled = $true; return }
        Start-ZenJob -Label 'Quitando apps preinstaladas' -Work { param($p) Remove-ZenBloatApps $p } -Arguments @(, [string[]]$pkgs) -OnDone {
            param($r)
            $ui.BtnBloatRemove.IsEnabled = $true
            $ok = @($r | Where-Object { $_ -and $_.Ok }); $bad = @($r | Where-Object { $_ -and -not $_.Ok })
            foreach ($x in $ok) { Write-ZenLog "App quitada: $($x.Name)" 'ok' }
            foreach ($x in $bad) { Write-ZenLog "No se pudo quitar $($x.Name): $($x.Error)" 'warn' }
            Show-ZenToast $(if ($bad.Count) { "Quitadas $($ok.Count); $($bad.Count) no se pudieron quitar (mira el registro)" } else { "Listo: $($ok.Count) app(s) quitada(s)" }) $(if ($bad.Count) { 'warn' } else { 'ok' })
            Start-ZenBloatScan
        }
    }
}

function Start-ZenPollTest {
    if ($script:PollTimer -and $script:PollTimer.IsEnabled) { return }
    if (-not [MancoLab.MouseRate]::Start()) { $ui.PollText.Text = "No se pudo iniciar la medición: $([MancoLab.MouseRate]::LastError)"; return }
    $script:PollEnd = (Get-Date).AddSeconds(5)
    $ui.BtnPoll.IsEnabled = $false
    $ui.PollText.Text = '¡Mueve el mouse en círculos rápidos!'
    $script:PollTimer = New-Object Windows.Threading.DispatcherTimer
    $script:PollTimer.Interval = [TimeSpan]::FromMilliseconds(250)
    $script:PollTimer.Add_Tick({
            $st = [MancoLab.MouseRate]::GetStats()
            if ($st[0] -gt 0) { $ui.PollHz.Text = [string][int]$st[0] }
            $left = ($script:PollEnd - (Get-Date)).TotalSeconds
            if ($left -gt 0) { $ui.BtnPoll.Content = "{0:N0} s" -f [math]::Ceiling($left); return }
            $script:PollTimer.Stop()
            [MancoLab.MouseRate]::Stop()
            $ui.BtnPoll.IsEnabled = $true; $ui.BtnPoll.Content = 'Repetir'
            Show-ZenPollResult ([MancoLab.MouseRate]::GetStats())
        })
    $script:PollTimer.Start()
}

function Show-ZenPollResult($St) {
    $med = [double]$St[0]; $peak = [double]$St[1]; $moving = [double]$St[3]
    if ($med -le 0 -or $moving -lt 0.8) { $ui.PollHz.Text = '—'; $ui.PollText.Text = 'No se detectó suficiente movimiento. Pulsa Repetir y mueve el mouse sin parar durante los 5 segundos.'; return }
    $nominal = $(foreach ($n in 8000, 4000, 2000, 1000, 500, 250, 125) { if ($med -ge $n * 0.8) { $n; break } })
    if (-not $nominal) { $nominal = 125 }
    $ui.PollHz.Text = [string][int]$med
    $txt = "Tu mouse funciona a $nominal Hz (medidos $([int]$med) Hz de media). "
    if ($nominal -le 250) { $txt += 'Es una frecuencia de mouse de oficina. Si es un mouse gamer, súbela a 1000 Hz en su programa (Logitech G HUB, Razer Synapse, SteelSeries GG…): menos input lag y movimiento más fluido.' }
    elseif ($nominal -eq 500) { $txt += 'Está bien. Si tu mouse lo permite, 1000 Hz da algo menos de retraso.' }
    elseif ($nominal -ge 2000) { $txt += 'Frecuencia muy alta: con CPUs de 4-6 hilos puede costar FPS. Si notas tirones, prueba con 1000 Hz.' }
    else { $txt += 'Perfecto para jugar.' }
    if ($peak -gt $med * 1.7 -and $nominal -le 1000) { $txt += ' La medición es irregular: conecta el receptor o el cable directo a un puerto trasero de la placa (no al frontal ni a un hub).' }
    $hub = @($script:Extra.Usb | Where-Object { $_.Kind -eq 'Mouse' -and $_.Hub }) | Select-Object -First 1
    if ($hub) { $txt += " Además, está conectado a través de «$($hub.Hub)»: mejor directo a la placa." }
    $ui.PollText.Text = $txt
}

function Update-ZenSensCalc {
    $from = $null
    foreach ($c in $ui.SensChips.Children) { if ($c.IsChecked) { $from = [string]$c.Tag } }
    $sens = ConvertTo-ZenNum $ui.SensIn.Text; $dpi = ConvertTo-ZenNum $ui.SensDpi.Text
    $ui.SensOut.Children.Clear()
    if (-not $from -or -not $sens -or -not $dpi) { $ui.SensCm.Text = 'Escribe tu sensibilidad y los DPI de tu mouse.'; return }
    $r = Convert-ZenSens $from $sens ([int]$dpi)
    if (-not $r) { return }
    $ui.SensCm.Text = "$(Format-ZenNum $r.Cm360 1) cm por vuelta de 360° · eDPI $(Format-ZenNum $r.Edpi 0)"
    foreach ($row in $r.Rows) {
        $dec = $(if ($row.Sens -ge 10) { 2 } elseif ($row.Sens -ge 1) { 3 } else { 4 })
        [void]$ui.SensOut.Children.Add((New-ZenUi @"
<Grid Margin="0,4"><TextBlock Text="$(X $row.Name)" FontSize="12.5" Foreground="{DynamicResource Text2Brush}" Margin="0,0,90,0" TextTrimming="CharacterEllipsis"/><TextBlock Text="$(Format-ZenNum $row.Sens $dec)" FontSize="13" FontWeight="SemiBold" HorizontalAlignment="Right"/></Grid>
"@))
    }
}

function Start-ZenDpcMeasure {
    if (-not $script:IsAdmin) { Show-ZenToast 'Medir la latencia de drivers necesita permisos de administrador.' 'warn'; return }
    if ($script:Session) { Show-ZenToast 'Termina la partida antes de medir.' 'warn'; return }
    $ui.BtnDpc.IsEnabled = $false; $ui.DpcStatus.Text = 'Midiendo durante 10 segundos… no muevas ventanas ni abras programas.'
    Start-ZenJob -Serial -Label 'Midiendo latencia de drivers' -Work { Invoke-ZenDpcMeasure 10 } -OnDone {
        param($r, $err)
        $ui.BtnDpc.IsEnabled = $true
        if (-not $r -or -not $r.Ok) { $ui.DpcStatus.Text = "No se pudo medir: $(if ($r) { $r.Error } else { $err })"; return }
        $script:Settings.DpcLast = $r; Save-ZenJson 'settings.json' $script:Settings
        Show-ZenDpcResult $r
        Update-ZenDiagnostics
    }
}

function Show-ZenDpcResult($R) {
    $ui.DpcList.Children.Clear()
    $w = [int]$R.Worst
    $verdict = $(if ($w -ge 1000) { "Hay picos de $w µs: suficiente para causar tirones y cortes de audio. Actualiza o reinstala el primer driver de la lista." } elseif ($w -ge 500) { "Máximo de $w µs: aceptable, aunque mejorable." } else { "Máximo de $w µs: excelente, ningún driver molesta." })
    $ui.DpcStatus.Text = "Medido el $(([datetime]$R.Date).ToString('dd/MM HH:mm')). $verdict"
    foreach ($row in @($R.Rows) | Select-Object -First 6) {
        $col = $(if ($row.MaxUs -ge 1000) { 'ErrBrush' } elseif ($row.MaxUs -ge 500) { 'WarnBrush' } else { 'Text2Brush' })
        [void]$ui.DpcList.Children.Add((New-ZenUi @"
<Border BorderBrush="{DynamicResource LineBrush}" BorderThickness="0,0,0,1" Padding="0,7">
  <Grid>
    <StackPanel Margin="0,0,90,0"><TextBlock Text="$(X $(if ($row.Friendly) { $row.Friendly } else { $row.File }))" FontSize="12.5" FontWeight="SemiBold" TextTrimming="CharacterEllipsis"/><TextBlock Text="$(X "$($row.File) · $('{0:N0}' -f $row.Count) interrupciones")" FontSize="11" Foreground="{DynamicResource Text3Brush}"/></StackPanel>
    <TextBlock Text="$($row.MaxUs) µs" FontSize="14" Foreground="{DynamicResource $col}" HorizontalAlignment="Right" VerticalAlignment="Center"/>
  </Grid>
</Border>
"@))
    }
}

function Show-ZenGpuGuide {
    if (-not $ui.GpuGuideList -or -not $script:Inventory) { return }
    $gg = Get-ZenGpuGuide $script:Inventory
    $ui.GpuGuideList.Children.Clear()
    if (-not $gg.Vendor) { [void]$ui.GpuGuideList.Children.Add((New-ZenUi '<TextBlock Text="No se reconoció el fabricante de tu gráfica." Style="{DynamicResource Body}"/>')); $ui.BtnGpuPanel.Visibility = 'Collapsed'; return }
    $ui.BtnGpuPanel.Content = $(switch ($gg.Vendor) { 'nvidia' { 'Abrir el Panel de control de NVIDIA' } 'amd' { 'Abrir AMD Software' } default { 'Abrir el centro de control de Intel' } })
    foreach ($r in $gg.Rows) {
        [void]$ui.GpuGuideList.Children.Add((New-ZenUi @"
<Border BorderBrush="{DynamicResource LineBrush}" BorderThickness="0,0,0,1" Padding="0,8">
  <StackPanel>
    <TextBlock Text="$(X $r.T)" FontSize="12.5" FontWeight="SemiBold" TextWrapping="Wrap"/>
    <TextBlock Text="$(X $r.W)" FontSize="11" Foreground="{DynamicResource Text3Brush}" TextWrapping="Wrap" Margin="0,1,0,2"/>
    <TextBlock Text="$(X $r.Why)" Style="{DynamicResource Body}" FontSize="11.5" TextWrapping="Wrap"/>
  </StackPanel>
</Border>
"@))
    }
}

function Open-ZenGpuPanel {
    $gg = Get-ZenGpuGuide $script:Inventory
    $paths = $(switch ($gg.Vendor) {
            'nvidia' { @("$env:ProgramFiles\NVIDIA Corporation\Control Panel Client\nvcplui.exe", 'shell:AppsFolder\NVIDIACorp.NVIDIAControlPanel_56jnwqm4t4fq2!NVIDIACorp.NVIDIAControlPanel', "$env:ProgramFiles\NVIDIA Corporation\NVIDIA App\CEF\NVIDIA App.exe") }
            'amd' { @("$env:ProgramFiles\AMD\CNext\CNext\RadeonSoftware.exe") }
            default { @('shell:AppsFolder\AppUp.IntelGraphicsExperience_8j3eq9eme6ctt!App', 'shell:AppsFolder\AppUp.IntelArcSoftware_8j3eq9eme6ctt!App') }
        })
    foreach ($p in $paths) {
        try {
            if ($p -like 'shell:*') { Start-Process explorer.exe $p; return }
            if (Test-Path -LiteralPath $p) { Start-Process -FilePath $p; return }
        } catch { }
    }
    Show-ZenToast 'No encontré el panel del driver. Ábrelo con clic derecho en el escritorio.' 'warn'
}

# ============================================================================= estimador de FPS
$script:EstRes = 1080

function Show-ZenEstimatePage {
    if (-not $script:EstBuilt) {
        $script:EstBuilt = $true
        $page = New-ZenUi @"
<StackPanel>
  <StackPanel Margin="0,0,0,20">
    <TextBlock Text="Estimador de FPS" Style="{DynamicResource H1}"/>
    <TextBlock Text="¿Cuánto te corre cada juego? Estimación según tu procesador y tu gráfica, comparada con lo que de verdad mides en tus partidas." Style="{DynamicResource Sub}" TextWrapping="Wrap"/>
  </StackPanel>
  <Grid Margin="0,0,0,14">
    <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="14"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
    <Border Style="{DynamicResource Hero}">
      <StackPanel>
        <TextBlock Text="Tu PC para juegos" Style="{DynamicResource Label}"/>
        <StackPanel x:Name="EstHw" Margin="0,6,0,0"/>
        <TextBlock Text="Índices aproximados: RTX 3060 = 100 en gráficas e i5-12400 = 100 en procesadores." FontSize="11" Foreground="{DynamicResource Text3Brush}" TextWrapping="Wrap" Margin="0,8,0,0"/>
      </StackPanel>
    </Border>
    <Border Grid.Column="2" Style="{DynamicResource Card}">
      <StackPanel>
        <TextBlock Text="¿Qué mejorar primero?" Style="{DynamicResource H3}" Margin="0,0,0,6"/>
        <StackPanel x:Name="EstUpgrade"/>
      </StackPanel>
    </Border>
  </Grid>
  <Grid Margin="0,0,0,12">
    <TextBox x:Name="EstSearch" Tag="Busca un juego (ej. Call of Duty, Fortnite, Cyberpunk)…" Width="380" HorizontalAlignment="Left"/>
    <StackPanel Orientation="Horizontal" HorizontalAlignment="Right">
      <TextBlock Text="Resolución" Foreground="{DynamicResource Text3Brush}" VerticalAlignment="Center" Margin="0,0,10,6"/>
      <RadioButton x:Name="EstR1080" GroupName="EstRes" Style="{DynamicResource Chip}" Content="1080p" Tag="1080" IsChecked="True"/>
      <RadioButton x:Name="EstR1440" GroupName="EstRes" Style="{DynamicResource Chip}" Content="1440p" Tag="1440"/>
      <RadioButton x:Name="EstR2160" GroupName="EstRes" Style="{DynamicResource Chip}" Content="4K" Tag="2160"/>
    </StackPanel>
  </Grid>
  <StackPanel x:Name="EstList"/>
  <TextBlock Text="Las cifras son estimaciones (±25 %) a partir de pruebas públicas con equipos parecidos. El mapa, la cantidad de jugadores, los drivers y otros programas abiertos hacen variar el resultado real: por eso MancoLab lo compara con tus partidas medidas." FontSize="11" Foreground="{DynamicResource Text3Brush}" TextWrapping="Wrap" Margin="0,10,0,0"/>
</StackPanel>
"@
        [void]$ui.EstimateHost.Children.Add($page)
        foreach ($n in 'EstHw', 'EstUpgrade', 'EstSearch', 'EstR1080', 'EstR1440', 'EstR2160', 'EstList') { $ui[$n] = $page.FindName($n) }
        $ui.EstSearch.Add_TextChanged({ Update-ZenEstimateList })
        foreach ($r in $ui.EstR1080, $ui.EstR1440, $ui.EstR2160) { $r.Add_Checked({ param($s) $script:EstRes = [int]$s.Tag; Update-ZenEstimateList }) }
    }
    if (-not $script:Inventory) { $ui.EstList.Children.Clear(); [void]$ui.EstList.Children.Add((New-ZenUi '<TextBlock Text="Leyendo tus componentes…" Style="{DynamicResource Body}"/>')); return }
    $script:EstHwScores = Get-ZenHwScores $script:Inventory
    $hw = $script:EstHwScores
    $ui.EstHw.Children.Clear()
    $gpuLabel = ($hw.GpuName -replace '^(NVIDIA|AMD)\s+(GeForce\s+|Radeon\s+)?', '')
    [void]$ui.EstHw.Children.Add((New-ZenUsageBar "Gráfica · $gpuLabel" $(if ($hw.Gpu) { "índice $([int]$hw.Gpu)" } else { 'no reconocida' }) ([math]::Min([double]100, [double]$hw.Gpu / 2.5))))
    [void]$ui.EstHw.Children.Add((New-ZenUsageBar "Procesador · $($hw.CpuName) ($($hw.Threads) hilos)" $(if ($hw.Cpu) { "índice $([int]$hw.Cpu)" } else { 'no reconocido' }) ([math]::Min([double]100, [double]$hw.Cpu / 1.6))))
    [void]$ui.EstHw.Children.Add((New-ZenUi "<TextBlock Text=`"$(X "$($hw.RamGb) GB de RAM$(if ($script:Inventory.Ram.ChannelText) { " · $($script:Inventory.Ram.ChannelText)" })")`" Style=`"{DynamicResource Body}`" Margin=`"0,4,0,0`"/>"))
    # mejoras
    $ui.EstUpgrade.Children.Clear()
    $mine = @(Get-ZenMyDbGames)
    foreach ($a in @(Get-ZenUpgradeAdvice $script:Inventory $hw $mine) | Select-Object -First 3) {
        [void]$ui.EstUpgrade.Children.Add((New-ZenUi @"
<StackPanel Margin="0,6">
  <StackPanel Orientation="Horizontal"><Border Style="{DynamicResource Badge}" Margin="0,0,8,0"><TextBlock Text="$(X $a.Part)" FontSize="10.5" Foreground="{DynamicResource Text2Brush}"/></Border><TextBlock Text="$(X $a.Title)" FontWeight="SemiBold" FontSize="12.5" TextWrapping="Wrap" MaxWidth="380"/></StackPanel>
  <TextBlock Text="$(X $a.Text)" Style="{DynamicResource Body}" FontSize="11.5" TextWrapping="Wrap" Margin="0,3,0,0"/>
</StackPanel>
"@))
    }
    Update-ZenEstimateList
}

function Get-ZenMyDbGames {
    $seen = @{}; $out = @()
    foreach ($g in @($script:Games)) { $d = Find-ZenGameDb $g.Name; if ($d -and -not $seen.ContainsKey($d.Name)) { $seen[$d.Name] = $true; $out += $d } }
    return $out
}

function Get-ZenMeasured([string]$DbName, $Db) {
    foreach ($g in @($script:Games)) {
        if (-not (Find-ZenGameDb $g.Name) -or (Find-ZenGameDb $g.Name).Name -ne $DbName) { continue }
        $ss = @(@($g.Sessions) | Where-Object { $_ -and [double]$_.Avg -gt 0 } | Select-Object -Last 5)
        if ($ss.Count) { return @{ Avg = ($ss | ForEach-Object { [double]$_.Avg } | Measure-Object -Average).Average; Low = ($ss | ForEach-Object { [double]$_.Low1 } | Measure-Object -Average).Average; Count = $ss.Count; Mine = $true } }
        return @{ Count = 0; Mine = $true }
    }
    return $null
}

function Update-ZenEstimateList {
    if (-not $ui.EstList -or -not $script:EstHwScores) { return }
    $ui.EstList.Children.Clear()
    $hw = $script:EstHwScores
    if (-not $hw.Gpu -or -not $hw.Cpu) {
        [void]$ui.EstList.Children.Add((New-ZenUi "<TextBlock Text=`"$(X "No reconozco tu $(if (-not $hw.Gpu) { "gráfica ($($hw.GpuName))" } else { "procesador ($($hw.CpuName))" }) en la base de datos, así que no puedo estimar. Pregúntale a la IA: conoce tu equipo y puede orientarte.")`" Style=`"{DynamicResource Body}`" TextWrapping=`"Wrap`"/>"))
        return
    }
    $q = ($ui.EstSearch.Text).Trim()
    $hz = [int](@($script:Inventory.Displays) | Select-Object -First 1).Hz
    $list = @()
    if ($q) {
        $qn = Remove-ZenAccents $q
        $list = @($script:ZenGameDb | Where-Object { (Remove-ZenAccents $_.Name).Contains($qn) -or $q -match $_.Alias })
    } else {
        $mine = @(Get-ZenMyDbGames)
        $names = @($mine | ForEach-Object { $_.Name })
        $list = @($mine) + @($script:ZenGameDb | Where-Object { $names -notcontains $_.Name } | Select-Object -First ([math]::Max([double]6, 12 - $mine.Count)))
    }
    if ($list.Count -eq 0) {
        $el = New-ZenUi @"
<Border Style="{DynamicResource Card}">
  <Grid>
    <StackPanel Margin="0,0,170,0"><TextBlock Text="$(X "«$q» no está en la base de datos de MancoLab")" FontWeight="SemiBold"/><TextBlock Text="La IA conoce tu equipo y puede darte una estimación y los ajustes recomendados." Style="{DynamicResource Body}"/></StackPanel>
    <Button x:Name="AskAi" Style="{DynamicResource BtnPrimary}" Content="Preguntar a la IA" HorizontalAlignment="Right" VerticalAlignment="Center"/>
  </Grid>
</Border>
"@
        $el.FindName('AskAi').Tag = $q
        Add-ZenClick $el.FindName('AskAi') { param($s) Open-ZenAssistant; Send-ZenAsst "¿Cuántos FPS me daría $([string]$s.Tag) en mi PC a $($script:EstRes)p y qué ajustes gráficos me recomiendas?" }
        [void]$ui.EstList.Children.Add($el)
        return
    }
    foreach ($g in $list) {
        $e = Get-ZenFpsEstimate $g $hw $script:EstRes
        if (-not $e) { continue }
        $meas = Get-ZenMeasured $g.Name $g
        $cols = ($e.Presets | ForEach-Object {
                $col = $(if ($hz -and $_.Fps -ge $hz) { 'OkBrush' } elseif ($_.Fps -ge 60) { 'TextBrush' } elseif ($_.Fps -ge 40) { 'WarnBrush' } else { 'ErrBrush' })
                $lim = $(switch ($_.Limit) { 'cpu' { 'limita la CPU' } 'gpu' { 'limita la gráfica' } default { 'tope del juego' } })
                "<StackPanel Margin=`"18,0,0,0`" MinWidth=`"74`"><TextBlock Text=`"$($_.Fps)`" FontSize=`"22`" Foreground=`"{DynamicResource $col}`" HorizontalAlignment=`"Right`"/><TextBlock Text=`"$($_.Name)`" FontSize=`"11`" Foreground=`"{DynamicResource Text2Brush}`" HorizontalAlignment=`"Right`"/><TextBlock Text=`"$lim`" FontSize=`"10`" Foreground=`"{DynamicResource Text3Brush}`" HorizontalAlignment=`"Right`"/></StackPanel>"
            }) -join ''
        $notes = @()
        if ($e.ThreadWarn) { $notes += "Pide $($g.Threads) hilos o más y tu CPU tiene $($hw.Threads): $(if ($hw.Threads -le $g.Threads / 2) { 'habrá tirones aunque la media parezca buena' } else { 'puede haber algún tirón en momentos de mucha acción' })." }
        if ($e.VramWarn) { $notes += "Con $([math]::Round($hw.GpuVram / 1GB)) GB de memoria de vídeo, en Alto conviene bajar texturas." }
        if ($g.Note -and -not ($e.ThreadWarn -and $g.Note -match 'hilos')) { $notes += $g.Note }
        $mtxt = ''
        if ($meas -and $meas.Count) {
            $ref = $e.Presets | Sort-Object { [math]::Abs($_.Fps - $meas.Avg) } | Select-Object -First 1
            $low = $e.Presets[0].Fps
            $cmp = $(if ($meas.Avg -lt $e.Presets[2].Fps * 0.7) { " Rindes menos de lo esperado incluso para «Alto»: revisa el Diagnóstico (XMP, Hz, temperaturas, apps de fondo)." } elseif ($meas.Avg -ge $low * 0.9) { ' Rindes como debería en ajustes bajos.' } else { " Lo que mides encaja con ajustes «$($ref.Name)»." })
            $mtxt = "Tú mides: $([int]$meas.Avg) FPS de media y $([int]$meas.Low) en 1 % bajos ($($meas.Count) partida(s)).$cmp"
        } elseif ($meas -and $meas.Mine) { $mtxt = 'Está en tu lista: juega una partida con MancoLab abierto para comparar con lo que mides de verdad.' }
        $el = New-ZenUi @"
<Border Style="{DynamicResource Card}" Margin="0,0,0,8" Padding="16,12">
  <Grid>
    <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
    <StackPanel VerticalAlignment="Center" Margin="0,0,12,0">
      <StackPanel Orientation="Horizontal"><TextBlock Text="$(X $g.Name)" FontWeight="SemiBold" FontSize="14"/>$(if ($meas -and $meas.Mine) { '<Border Style="{DynamicResource Badge}" Margin="8,0,0,0"><TextBlock Text="En tu lista" FontSize="10.5" Foreground="{DynamicResource Text2Brush}"/></Border>' })</StackPanel>
      <TextBlock Text="$(X $mtxt)" Style="{DynamicResource Body}" FontSize="11.5" TextWrapping="Wrap" Margin="0,3,0,0" Visibility="$(if ($mtxt) { 'Visible' } else { 'Collapsed' })"/>
      <TextBlock Text="$(X ($notes -join ' '))" FontSize="11" Foreground="{DynamicResource Text3Brush}" TextWrapping="Wrap" Margin="0,3,0,0" Visibility="$(if ($notes.Count) { 'Visible' } else { 'Collapsed' })"/>
    </StackPanel>
    <StackPanel Grid.Column="1" Orientation="Horizontal" VerticalAlignment="Center">$cols</StackPanel>
  </Grid>
</Border>
"@
        [void]$ui.EstList.Children.Add($el)
    }
}

# ============================================================================= arranque escalonado (Inicio de Windows)
$script:DelayTask = 'MancoLab - Inicio escalonado'

function Initialize-ZenDelayCard {
    $card = New-ZenUi @"
<Border Style="{DynamicResource Card}" Margin="0,0,0,14">
  <StackPanel>
    $(New-ZenCardHeader 'E916' 'Arranque escalonado' 'Marca «Retrasar» en los programas pesados que no necesitas nada más encender (Discord, Steam, Spotify…). Se abrirán 60 segundos después de entrar a Windows: el escritorio está listo antes y no compiten con tu primer juego.')
    <TextBlock x:Name="DelayState" Text="" Style="{DynamicResource Body}" FontSize="11.5"/>
  </StackPanel>
</Border>
"@
    $p = $ui.StartupList.Parent
    $p.Children.Insert($p.Children.IndexOf($ui.StartupList), $card)
    $ui.DelayState = $card.FindName('DelayState')
    Update-ZenDelayState
}

function Get-ZenDelayed { @(@($script:Settings.DelayedStartup) | Where-Object { $_ -and $_.ValueName }) }

function Update-ZenDelayState {
    if (-not $ui.DelayState) { return }
    $d = @(Get-ZenDelayed)
    $ui.DelayState.Text = $(if ($d.Count) { "$($d.Count) programa(s) se abren 60 s después de iniciar sesión: $(@($d | ForEach-Object { $_.Name }) -join ', ')." } else { 'Ningún programa retrasado por ahora.' })
}

function Register-ZenDelayTask($Items) {
    Unregister-ScheduledTask -TaskName $script:DelayTask -Confirm:$false -ErrorAction SilentlyContinue
    $items = @($Items | Where-Object { $_ } | Select-Object -First 30)
    if ($items.Count -eq 0) { return $true }
    $acts = @()
    foreach ($it in $items) {
        $cmd = [Environment]::ExpandEnvironmentVariables([string]$it.Command).Trim()
        if ($cmd -match '\.lnk$' -or $it.Type -eq 'Carpeta Inicio') { $acts += New-ScheduledTaskAction -Execute "$env:WINDIR\explorer.exe" -Argument "`"$cmd`""; continue }
        $exe = Get-ZenExeFromCommand $cmd
        $argStr = $cmd.Substring([math]::Min($cmd.Length, $(if ($cmd.StartsWith('"')) { $exe.Length + 2 } else { $exe.Length }))).Trim()
        if ($argStr) { $acts += New-ScheduledTaskAction -Execute $exe -Argument $argStr } else { $acts += New-ScheduledTaskAction -Execute $exe }
    }
    $trg = New-ScheduledTaskTrigger -AtLogOn -User "$env:USERDOMAIN\$env:USERNAME"
    $trg.Delay = 'PT60S'
    $set = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit ([TimeSpan]::Zero) -MultipleInstances IgnoreNew
    $pr = New-ScheduledTaskPrincipal -UserId "$env:USERDOMAIN\$env:USERNAME" -LogonType Interactive -RunLevel Limited
    Register-ScheduledTask -TaskName $script:DelayTask -Action $acts -Trigger $trg -Settings $set -Principal $pr -Description 'MancoLab: abre los programas de inicio retrasados 60 s después de iniciar sesión.' -Force | Out-Null
    return $true
}

function Set-ZenStartupDelay($Item, [bool]$Delay) {
    $list = @(Get-ZenDelayed | Where-Object { $_.ValueName -ne $Item.ValueName -or $_.Approved -ne $Item.Approved })
    if ($Delay) { $list += @{ Name = $Item.Name; Command = $Item.Command; ValueName = $Item.ValueName; Approved = $Item.Approved; Type = $Item.Type } }
    try {
        Set-ZenStartupItem $Item.Approved $Item.ValueName (-not $Delay)
        [void](Register-ZenDelayTask $list)
        $script:Settings.DelayedStartup = $list; Save-ZenJson 'settings.json' $script:Settings
        $Item.Enabled = (-not $Delay); $Item.Delayed = $Delay
        Add-ZenChange $(if ($Delay) { 'apply' } else { 'revert' }) $(if ($Delay) { "«$($Item.Name)» ahora se abre 60 s después de iniciar Windows." } else { "«$($Item.Name)» vuelve a abrirse al iniciar Windows." })
        Show-ZenToast $(if ($Delay) { "$($Item.Name) se abrirá 60 s después de iniciar sesión." } else { "$($Item.Name) vuelve a abrirse al iniciar Windows." }) 'ok'
        Update-ZenDelayState; Update-ZenStartupCount
        return $true
    } catch {
        Show-ZenToast "No se pudo cambiar: $($_.Exception.Message)" 'error'
        return $false
    }
}

# ============================================================================= software del fabricante (Desinstalador)
function Show-ZenBloatCard {
    $found = @()
    if ($script:Programs) { $found = @(Find-ZenBloat $script:Programs) }
    if ($ui.BloatCard) { [void]$ui.BloatCard.Parent.Children.Remove($ui.BloatCard); $ui.BloatCard = $null }
    if ($found.Count -eq 0) { return }
    $card = New-ZenUi @"
<Border Style="{DynamicResource Card}" Margin="0,0,0,14">
  <StackPanel>
    $(New-ZenCardHeader 'E7BA' "Software del fabricante y extras ($($found.Count))" 'Programas que suelen venir con el equipo o que trabajan en segundo plano. Te decimos cuáles se pueden quitar sin problemas y cuáles conviene dejar.')
    <StackPanel x:Name="BloatList"/>
  </StackPanel>
</Border>
"@
    $p = $ui.UninList.Parent
    $p.Children.Insert(1, $card)
    $ui.BloatCard = $card
    $list = $card.FindName('BloatList')
    $badge = @{ remove = @('Se puede quitar', 'OkBrush'); depends = @('Depende de ti', 'WarnBrush'); keep = @('Mejor dejarlo', 'Text2Brush') }
    foreach ($b in @($found | Sort-Object { @{ remove = 0; depends = 1; keep = 2 }[$_.V] })) {
        $bd = $badge[$b.V]
        $el = New-ZenUi @"
<Border BorderBrush="{DynamicResource LineBrush}" BorderThickness="0,0,0,1" Padding="0,9">
  <Grid>
    <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
    <StackPanel Margin="0,0,12,0">
      <StackPanel Orientation="Horizontal"><TextBlock Text="$(X $b.Name)" FontWeight="SemiBold" FontSize="12.5"/><Border Style="{DynamicResource Badge}" Margin="8,0,0,0"><TextBlock Text="$($bd[0])" FontSize="10.5" Foreground="{DynamicResource $($bd[1])}"/></Border></StackPanel>
      <TextBlock Text="$(X $b.Why)" Style="{DynamicResource Body}" FontSize="11.5" TextWrapping="Wrap" Margin="0,2,0,0"/>
    </StackPanel>
    <Button x:Name="Un" Grid.Column="1" Style="{DynamicResource BtnSecondary}" Content="Desinstalar" VerticalAlignment="Center" Visibility="$(if ($b.V -eq 'keep') { 'Collapsed' } else { 'Visible' })"/>
  </Grid>
</Border>
"@
        $el.FindName('Un').Tag = $b.Program
        Add-ZenClick $el.FindName('Un') { param($s) Start-ZenUninstall $s.Tag }
        [void]$list.Children.Add($el)
    }
}

# ============================================================================= optimizar según tu PC
function Start-ZenSmartOptimize {
    if (-not $script:IsAdmin) { Show-ZenToast 'Abre MancoLab como administrador para optimizar.' 'warn'; return }
    if ($script:TweakStates.Count -eq 0 -or -not $script:Inventory) { Show-ZenToast 'Espera a que termine el análisis inicial…' 'info'; return }
    $plan = Get-ZenSmartPlan $script:Inventory $script:TweakStates $script:Games
    $use = @($plan.Items | Where-Object { $_.Use })
    $skip = @($plan.Items | Where-Object { -not $_.Use -and $_.Why })
    if ($use.Count -eq 0) { Show-ZenToast 'Tu PC ya tiene aplicado todo lo que le conviene.' 'ok'; return }
    $items = @($use | ForEach-Object {
            $det = $script:ZenTweakDetails[$_.Id]
            $sub = $(if ($_.Why) { "En tu PC: $($_.Why)" } else { "Impacto $($_.Impact.ToLower()) · $($_.Risk)" })
            if ($_.Risk -ne 'Seguro' -and $det) { $sub += " · Ojo: $($det.Risk)" }
            @{ Text = $_.Name; Sub = $sub; Checked = ($_.Risk -eq 'Seguro' -or $_.Why); Value = $_.Id } })
    $details = @()
    if ($skip.Count) {
        $lines = (@($skip | Select-Object -First 9 | ForEach-Object { "• $($_.Name): $($_.Why)" }) -join "`n")
        if ($skip.Count -gt 9) { $lines += "`n• … y $($skip.Count - 9) más." }
        $details += , @("No se aplicarán ($($skip.Count)): no le convienen a tu equipo", $lines, 'what')
    }
    $rp = [bool]$script:Settings.RestorePointBeforeOptimize
    Show-ZenDialog -Title 'Optimizar según tu PC' -Text "Analicé tu equipo: $($plan.Summary). Estos $($use.Count) ajustes le sirven; los demás se omiten. Puedes desmarcar lo que no quieras.$(if ($rp) { ' Antes se crea un punto de restauración.' })" `
        -Ok 'Aplicar' -Kind 'bolt' -Items $items -Details $details -Context @{ Rp = $rp } -OnOk {
        param($c) if (@($c.Selected).Count) { Start-ZenBatch -Ids @($c.Selected) -Apply $true -Title 'Optimizando según tu PC' -RestorePoint $c.Context.Rp }
    }
}

# ============================================================================= actualización en la barra superior
function Update-ZenUpdPill {
    if ($script:UpdInfo -and (Test-ZenNewerVersion $script:UpdInfo.Version $script:ZenVersion)) {
        $ui.UpdPillText.Text = "Actualizar a la $($script:UpdInfo.Version)"
        $ui.BtnUpdPill.Visibility = 'Visible'; $ui.BtnUpdTop.Visibility = 'Collapsed'
    } else { $ui.BtnUpdPill.Visibility = 'Collapsed'; $ui.BtnUpdTop.Visibility = 'Visible' }
}

# ============================================================================= arranque de todo lo anterior
function Initialize-ZenExtras {
    try { Initialize-ZenChangeCard } catch { Write-ZenLog "Historial: $($_.Exception.Message)" 'warn' }
    try { Initialize-ZenBeforeAfterCard } catch { Write-ZenLog "Antes/después: $($_.Exception.Message)" 'warn' }
    try { Initialize-ZenToolCards } catch { Write-ZenLog "Utilidades: $($_.Exception.Message)" 'warn' }
    try { Initialize-ZenDelayCard } catch { Write-ZenLog "Arranque escalonado: $($_.Exception.Message)" 'warn' }
    Add-ZenClick $ui.BtnUpdTop { if ($script:UpdInfo -and (Test-ZenNewerVersion $script:UpdInfo.Version $script:ZenVersion)) { Show-ZenUpdateDialog $script:UpdInfo } else { Start-ZenUpdateCheck } }
    Add-ZenClick $ui.BtnUpdPill { if ($script:UpdInfo) { Show-ZenUpdateDialog $script:UpdInfo } }
    # modo prueba: se revisa cada 20 s
    $script:TrialTimer = New-Object Windows.Threading.DispatcherTimer
    $script:TrialTimer.Interval = [TimeSpan]::FromSeconds(20)
    $script:TrialTimer.Add_Tick({ try { Invoke-ZenTrialTick } catch { } })
    $script:TrialTimer.Start()
}

function Start-ZenExtrasAfterLoad {
    Restore-ZenPendingGameMode
    try { Restore-ZenPendingPrep } catch { Write-ZenLog "Preparación pendiente: $($_.Exception.Message)" 'warn' }
    try { Restore-ZenPendingLab } catch { Write-ZenLog "Laboratorio pendiente: $($_.Exception.Message)" 'warn' }
    [void]$script:InfoModeHooks.Add({ if ($ui.LabResults) { Show-ZenLabResults } })
    [void]$script:InfoModeHooks.Add({ if ($script:DiagReady) { Show-ZenDiagnostics } })
    try { Update-ZenInfoMode } catch { }
    try { Show-ZenDataIssues } catch { Write-ZenLog "Aviso de datos dañados: $($_.Exception.Message)" 'warn' }
    $t = New-Object Windows.Threading.DispatcherTimer
    $t.Interval = [TimeSpan]::FromSeconds(6)
    $t.Add_Tick({ param($s) $s.Stop(); try { Start-ZenExtraChecks } catch { } })
    $t.Start()
}
