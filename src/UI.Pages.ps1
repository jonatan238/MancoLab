# =============================================================================
#  MancoLab - Interfaz: páginas (componentes, diagnóstico, ajustes, red,
#  limpieza, inicio, desinstalador, personalización, utilidades, ajustes)
# =============================================================================

# ============================================================================= piezas reutilizables
# 2.10: pone filas «clave / valor» en un panel reutilizando las que ya están (solo cambia el texto).
# Crearlas de nuevo cada segundo (un XAML por fila) era lo que trababa «En vivo».
function Set-ZenKvRows($Panel, $Rows) {
    $Rows = @($Rows)
    $same = ($Panel.Tag -eq 'kv' -and $Panel.Children.Count -eq $Rows.Count)
    if ($same) {
        for ($i = 0; $i -lt $Rows.Count; $i++) {
            $tb = $Panel.Children[$i].Child.Children
            $k = [string]$Rows[$i][0]; $v = [string]$Rows[$i][1]; if (-not $v) { $v = '—' }
            if ($tb[0].Text -ne $k) { $tb[0].Text = $k }
            if ($tb[1].Text -ne $v) { $tb[1].Text = $v }
        }
        return
    }
    $Panel.Children.Clear()
    foreach ($r in $Rows) { [void]$Panel.Children.Add((New-ZenKv $r[0] $r[1])) }
    $Panel.Tag = 'kv'
}

function New-ZenKv([string]$K, [string]$V, [string]$ColorKey = '') {
    if (-not $V) { $V = '—' }
    $fg = $(if ($ColorKey) { "Foreground=`"{DynamicResource $ColorKey}`"" } else { 'Foreground="{DynamicResource TextBrush}"' })
    return New-ZenUi @"
<Border BorderBrush="{DynamicResource LineBrush}" BorderThickness="0,0,0,1" Padding="0,8">
  <Grid>
    <Grid.ColumnDefinitions><ColumnDefinition Width="0.42*"/><ColumnDefinition Width="0.58*"/></Grid.ColumnDefinitions>
    <TextBlock Text="$(X $K)" Foreground="{DynamicResource Text2Brush}" FontSize="12.5"/>
    <TextBlock Grid.Column="1" Text="$(X $V)" FontSize="12.5" FontWeight="SemiBold" TextWrapping="Wrap" TextAlignment="Right" $fg/>
  </Grid>
</Border>
"@
}

# ----------------------------------------------------------------------------- temperaturas en un solo lugar
function New-ZenTempRow([string]$Icon, [string]$Name, [string]$Sub, $Temp, [int]$Warn, [int]$Err) {
    $has = ($null -ne $Temp -and "$Temp" -ne '')
    $col = $(if (-not $has) { 'Text3Brush' } elseif ([double]$Temp -ge $Err) { 'ErrBrush' } elseif ([double]$Temp -ge $Warn) { 'WarnBrush' } else { 'OkBrush' })
    $pct = $(if ($has) { [math]::Max(2, [math]::Min(100, [double]$Temp)) } else { 0 })
    return New-ZenUi @"
<Border BorderBrush="{DynamicResource LineBrush}" BorderThickness="0,0,0,1" Padding="0,9">
  <Grid>
    <Grid.ColumnDefinitions><ColumnDefinition Width="26"/><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
    <TextBlock Text="&#x$Icon;" FontFamily="{DynamicResource IconFont}" FontSize="14" Foreground="{DynamicResource Text2Brush}" Margin="0,2,0,0"/>
    <StackPanel Grid.Column="1" Margin="0,0,10,0">
      <TextBlock Text="$(X $Name)" FontSize="12.5" FontWeight="SemiBold" TextTrimming="CharacterEllipsis"/>
      <TextBlock Text="$(X $Sub)" FontSize="11" Foreground="{DynamicResource Text3Brush}" TextWrapping="Wrap" Visibility="$(if ($Sub) { 'Visible' } else { 'Collapsed' })"/>
      <Grid Height="3" Margin="0,6,0,0" Visibility="$(if ($has) { 'Visible' } else { 'Collapsed' })">
        <Border CornerRadius="1.5" Background="{DynamicResource TrackBrush}"/>
        <Border CornerRadius="1.5" Background="{DynamicResource $col}" HorizontalAlignment="Left" Width="$([math]::Round($pct * 1.6))"/>
      </Grid>
    </StackPanel>
    <TextBlock Grid.Column="2" Text="$(if ($has) { '{0:N0} °C' -f [double]$Temp } else { '—' })" FontSize="17" FontWeight="SemiBold" Foreground="{DynamicResource $col}" VerticalAlignment="Center"/>
  </Grid>
</Border>
"@
}

# Pinta CPU, GPU y discos en el panel indicado (En vivo y Componentes usan el mismo)
function Add-ZenTempRows($Panel) {
    $t = $script:Temps; $g = $ZenSync.Gpu; $inv = $script:Inventory
    $cpuName = $(if ($inv) { $inv.Cpu.Short } else { 'Procesador' })
    if ($t -and $null -ne $t.Cpu) {
        $src = $(if ($t.CpuSource -eq 'ACPI') { 'Zona térmica de la placa (aproximada)' } else { "Sensor real vía $($t.CpuSource)" })
        if (@($t.CpuCores).Count) { $src += " · núcleos: $((@($t.CpuCores) | ForEach-Object { "$_°" }) -join ' ')" }
        [void]$Panel.Children.Add((New-ZenTempRow 'E950' "Procesador · $cpuName" $src $t.Cpu 80 90))
    } else {
        $why = $(if (-not $t) { 'Leyendo sensores…' }
            elseif ($t.Lhm -eq 'noaccess') { 'LibreHardwareMonitor está abierto, pero MancoLab no puede leerlo. Ábrelo como administrador (clic derecho → Ejecutar como administrador), o en LibreHardwareMonitor activa Opciones → Servidor web remoto → Ejecutar.' }
            else { 'Windows no da la temperatura del procesador sin un driver especial. Abre LibreHardwareMonitor (gratis) como administrador y MancoLab la leerá sola.' })
        [void]$Panel.Children.Add((New-ZenTempRow 'E950' "Procesador · $cpuName" $why $null 80 90))
    }
    $g0 = $(if ($inv) { @($inv.Gpus) | Select-Object -First 1 })
    $gName = $(if ($g0) { ($g0.Name -replace '\(R\)|\(TM\)', '').Trim() } else { 'Tarjeta gráfica' })
    if ($g -and $null -ne $g.Temp) {
        $sub = @(); if ($null -ne $g.Fan) { $sub += "ventilador $([int]$g.Fan) %" }; if ($g.Power) { $sub += ('{0:N0} W' -f $g.Power) }
        [void]$Panel.Children.Add((New-ZenTempRow 'E7F4' $gName ($sub -join ' · ') $g.Temp 75 83))
    } else {
        [void]$Panel.Children.Add((New-ZenTempRow 'E7F4' $gName $(if ($g0 -and $g0.Vendor -ne 'NVIDIA') { 'Solo se lee en tarjetas NVIDIA. En AMD o Intel mírala en el panel de su driver.' } else { 'Leyendo sensor…' }) $null 75 83))
    }
    if ($t) {
        foreach ($d in @($t.Disks)) {
            if (-not $d) { continue }
            $nv = ($d.Bus -eq 'NVMe')
            $sub = $(if ($null -eq $d.Temp) { $(if ($script:IsAdmin) { 'Este disco no informa su temperatura.' } else { 'Abre MancoLab como administrador para leerla.' }) } else { $(if ($nv) { 'SSD NVMe' } elseif ($d.Media -eq 'HDD') { 'Disco duro' } else { $d.Media }) })
            [void]$Panel.Children.Add((New-ZenTempRow 'EDA2' $d.Name $sub $d.Temp $(if ($nv) { 65 } else { 50 }) $(if ($nv) { 75 } else { 60 })))
        }
    }
}

function Start-ZenTempPoll([switch]$Now) {
    if ($script:TempJobRunning) { return }
    if (-not $Now -and $script:LastTempPoll -and ([datetime]::Now - $script:LastTempPoll).TotalSeconds -lt 15) { return }
    $script:TempJobRunning = $true; $script:LastTempPoll = [datetime]::Now
    Start-ZenJob -Quiet -Label 'Temperaturas' -Work { Get-ZenTemps } -OnDone { param($r) $script:TempJobRunning = $false; if ($r) { $script:Temps = $r } }
}

function Update-ZenHwTemps {
    if (-not $script:HwTempPanel) { return }
    $script:HwTempPanel.Children.Clear()
    Add-ZenTempRows $script:HwTempPanel
}

function New-ZenInfoCard([string]$Icon, [string]$Label, [string]$Title, [object[]]$Rows) {
    $el = New-ZenUi @"
<Border Style="{DynamicResource Card}" Margin="0,0,0,14">
  <StackPanel>
    <Grid Margin="0,0,0,8">
      <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
      <Border Style="{DynamicResource IconTile}"><TextBlock Text="&#x$Icon;" Style="{DynamicResource Icon}" FontSize="16"/></Border>
      <StackPanel Grid.Column="1" Margin="14,0,0,0" VerticalAlignment="Center">
        <TextBlock Text="$(X $Label)" Style="{DynamicResource Label}"/>
        <TextBlock Text="$(X $Title)" FontSize="15" FontWeight="SemiBold" Margin="0,2,0,0" TextWrapping="Wrap"/>
      </StackPanel>
    </Grid>
    <StackPanel x:Name="Rows"/>
  </StackPanel>
</Border>
"@
    $panel = $el.FindName('Rows')
    foreach ($r in $Rows) {
        if ($null -eq $r) { continue }
        if ($r -is [System.Windows.UIElement]) { [void]$panel.Children.Add($r) }
        else { [void]$panel.Children.Add((New-ZenKv $r[0] $r[1] $(if ($r.Count -gt 2) { $r[2] } else { '' }))) }
    }
    return $el
}

function New-ZenSubTitle([string]$Text) { New-ZenUi "<TextBlock Text=`"$(X $Text)`" FontSize=`"11`" FontWeight=`"SemiBold`" Foreground=`"{DynamicResource Text3Brush}`" Margin=`"0,14,0,2`"/>" }

function New-ZenUsageBar([string]$Label, [string]$Right, [double]$Pct) {
    $col = $(if ($Pct -ge 90) { 'WarnBrush' } else { 'AccentBrush' })
    New-ZenUi @"
<StackPanel Margin="0,8,0,6">
  <Grid Margin="0,0,0,6">
    <TextBlock Text="$(X $Label)" FontSize="12.5" FontWeight="SemiBold"/>
    <TextBlock Text="$(X $Right)" FontSize="11.5" Foreground="{DynamicResource Text2Brush}" HorizontalAlignment="Right"/>
  </Grid>
  <ProgressBar Style="{DynamicResource Bar}" Foreground="{DynamicResource $col}" Maximum="100" Value="$([math]::Round($Pct,1).ToString([Globalization.CultureInfo]::InvariantCulture))"/>
</StackPanel>
"@
}

function New-ZenStatTile([string]$Icon, [string]$Label, [string]$Value, [string]$Sub) {
    New-ZenUi @"
<Border Style="{DynamicResource Glass}" Margin="7">
  <Grid>
    <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
    <StackPanel>
      <TextBlock Text="$(X $Label)" Style="{DynamicResource Label}"/>
      <TextBlock Text="$(X $Value)" FontSize="15" FontWeight="SemiBold" Margin="0,8,0,2" TextTrimming="CharacterEllipsis"/>
      <TextBlock Text="$(X $Sub)" FontSize="11.5" Foreground="{DynamicResource Text3Brush}" TextTrimming="CharacterEllipsis"/>
    </StackPanel>
    <Border Grid.Column="1" Style="{DynamicResource IconTile}" Margin="10,0,0,0"><TextBlock Text="&#x$Icon;" Style="{DynamicResource Icon}" FontSize="15"/></Border>
  </Grid>
</Border>
"@
}

# ============================================================================= análisis inicial
function Start-ZenAnalysis {
    Start-ZenJob -Label 'Leyendo componentes' -Work { Get-ZenInventory } -OnDone {
        param($r, $err)
        if (-not $r) { Show-ZenToast "No se pudo leer el hardware: $err" 'error'; return }
        $script:Inventory = $r
        Show-ZenInventory
        Update-ZenDiagnostics
        Update-ZenSummaryWidget
    }
    Start-ZenJob -Label 'Comprobando ajustes' -Work { Get-ZenAllTweakStates } -OnDone {
        param($r, $err)
        if (-not $r) { return }
        foreach ($k in @($r.Keys)) { $script:TweakStates[$k] = $r[$k] }
        # 2.10: en pasos (antes todo junto congelaba la ventana ~0,8 s); la puntuación ya la calcula Update-ZenDiagnostics
        Update-ZenAllTweakUI
        Invoke-ZenLater { Update-ZenDiagnostics }
        Invoke-ZenLater { try { Test-ZenRevertedNotice } catch { } }
    }
}

# ============================================================================= componentes
function Show-ZenInventory {
    $script:DriverCard = $null
    $inv = $script:Inventory
    $ui.HwLoading.Visibility = 'Collapsed'
    $ui.HwLeft.Children.Clear(); $ui.HwRight.Children.Clear(); $ui.HwStrip.Children.Clear()
    # temperaturas (CPU, GPU y discos) arriba a la derecha, se actualizan solas
    $tc = New-ZenInfoCard 'E9CA' 'Temperaturas' 'CPU, GPU y discos' @()
    $script:HwTempPanel = $tc.FindName('Rows')
    [void]$ui.HwRight.Children.Add($tc)
    Update-ZenHwTemps
    $ci = [Globalization.CultureInfo]::InvariantCulture
    $g0 = @($inv.Gpus) | Select-Object -First 1
    $sys = @($inv.Disks) | Where-Object { $_.IsSystem } | Select-Object -First 1
    $totalDisk = (@($inv.Disks) | ForEach-Object { $_.SizeBytes } | Measure-Object -Sum).Sum

    [void]$ui.HwStrip.Children.Add((New-ZenStatTile 'E950' 'Procesador' $inv.Cpu.Short "$($inv.Cpu.Cores) núcleos · $($inv.Cpu.Threads) hilos"))
    [void]$ui.HwStrip.Children.Add((New-ZenStatTile 'E1E4' 'Gráfica' $(if ($g0) { $g0.Name } else { '—' }) $(if ($g0) { "$(Format-ZenBytes $g0.VramBytes 0) VRAM" } else { '' })))
    [void]$ui.HwStrip.Children.Add((New-ZenStatTile 'E964' 'Memoria' "$(Format-ZenBytes $inv.Ram.InstalledBytes 0) $($inv.Ram.Type)" "$($inv.Ram.Configured) MT/s · $(switch ([string]$inv.Ram.ChannelMode) { 'dual' { 'Dual channel' } 'flex' { 'Dual parcial' } 'single' { 'Canal simple' } default { "$($inv.Ram.SlotsUsed) módulo(s)" } })"))
    [void]$ui.HwStrip.Children.Add((New-ZenStatTile 'EDA2' 'Almacenamiento' (Format-ZenBytes $totalDisk 1) "Sistema en $(if ($sys) { $sys.Media } else { '—' })"))

    $c = $inv.Cpu
    [void]$ui.HwLeft.Children.Add((New-ZenInfoCard 'E950' 'Procesador' $c.Name @(
                @('Fabricante', ($c.Manufacturer -replace 'GenuineIntel', 'Intel' -replace 'AuthenticAMD', 'AMD')),
                @('Núcleos / hilos', "$($c.Cores) / $($c.Threads)"),
                @('Frecuencia base', "$($c.MaxClock) MHz"),
                @('Caché L2 / L3', "$([math]::Round($c.L2 / 1024, 1).ToString($ci)) MB / $([math]::Round($c.L3 / 1024, 1).ToString($ci)) MB"),
                $(if ($c.Socket -and $c.Socket -notmatch '^\s*CPU ?Socket\s*$|^\s*SOCKET 0\s*$') { @('Socket', $c.Socket) }),
                @('Virtualización', $(if ($c.Virt) { 'Activada' } else { 'Desactivada' }))
            )))

    $r = $inv.Ram
    $rows = @(
        @('Total instalado', (Format-ZenBytes $r.InstalledBytes 0)), @('Tipo', $r.Type),
        @('Velocidad actual', "$($r.Configured) MT/s", $(if ($r.Rated -gt 0 -and $r.Configured -lt $r.Rated - 100) { 'WarnBrush' } else { '' })),
        $(if ($r.Rated -gt 0) { @('Velocidad nominal', "$($r.Rated) MT/s") }),
        @('Ranuras', "$($r.SlotsUsed) de $($r.SlotsTotal)"),
        @('Canales', [string]$r.ChannelText, $(switch ([string]$r.ChannelMode) { 'dual' { 'OkBrush' } 'flex' { 'WarnBrush' } 'single' { 'WarnBrush' } default { '' } })))
    if ($r.ChannelDetail -and $r.ChannelMode -ne 'dual') { $rows += , @('', [string]$r.ChannelDetail, 'Text3Brush') }
    $rows += (New-ZenSubTitle 'MÓDULOS')
    foreach ($m in @($r.Modules)) { $rows += , @($m.Slot, "$(Format-ZenBytes $m.CapBytes 0) · $($m.Manufacturer) · $($m.Part)$(if ($m.Channel) { " · canal $($m.Channel)" })") }
    [void]$ui.HwLeft.Children.Add((New-ZenInfoCard 'E964' 'Memoria RAM' "$(Format-ZenBytes $r.InstalledBytes 0) $($r.Type) @ $($r.Configured) MT/s" $rows))

    $rows = @()
    foreach ($dk in @($inv.Disks)) {
        $rows += (New-ZenSubTitle $dk.Name)
        $rows += , @('Tipo', "$($dk.Media) · $($dk.Bus)")
        $rows += , @('Capacidad', (Format-ZenBytes $dk.SizeBytes 0))
        $rows += , @('Estado', $(if ($dk.Health -eq 'Healthy') { 'Correcto' } else { $dk.Health }), $(if ($dk.Health -eq 'Healthy') { 'OkBrush' } else { 'ErrBrush' }))
        if ($dk.Temp) { $rows += , @('Temperatura', "$($dk.Temp) °C") }
        if ($null -ne $dk.Wear -and "$($dk.Wear)" -ne '') { $rows += , @('Desgaste', "$($dk.Wear) %") }
    }
    $rows += (New-ZenSubTitle 'VOLÚMENES')
    foreach ($v in @($inv.Volumes)) { $rows += (New-ZenUsageBar "$($v.Letter) $($v.Label)" "$(Format-ZenBytes $v.Free) libres de $(Format-ZenBytes $v.Total)" $(if ($v.Total) { ($v.Total - $v.Free) / $v.Total * 100 } else { 0 })) }
    [void]$ui.HwLeft.Children.Add((New-ZenInfoCard 'EDA2' 'Almacenamiento' "$(@($inv.Disks).Count) unidad(es) · $(Format-ZenBytes $totalDisk 1)" $rows))

    foreach ($g in @($inv.Gpus)) {
        $age = ''
        if ($null -ne $g.DriverAgeDays) { $age = $(if ($g.DriverAgeDays -lt 2) { ' (reciente)' } elseif ($g.DriverAgeDays -lt 60) { " (hace $($g.DriverAgeDays) días)" } else { " (hace $([int]($g.DriverAgeDays / 30)) meses)" }) }
        [void]$ui.HwRight.Children.Add((New-ZenInfoCard 'E1E4' $(if ($g.Integrated) { 'Gráfica integrada' } else { 'Tarjeta gráfica' }) $g.Name @(
                    @('Fabricante', $g.Vendor), @('Memoria de vídeo', (Format-ZenBytes $g.VramBytes 0)), @('Driver', $g.DriverFriendly),
                    @('Fecha del driver', $(if ($g.DriverDate) { $g.DriverDate.ToString('dd/MM/yyyy') + $age } else { '—' }), $(if ($g.DriverAgeDays -gt 180) { 'WarnBrush' } else { '' })),
                    @('Resolución actual', "$($g.Res) @ $($g.Hz) Hz"))))
    }
    $rows = @()
    foreach ($m in @($inv.Displays)) {
        $rows += (New-ZenSubTitle $(if ($m.Monitor) { $m.Monitor } else { $m.Device }))
        $rows += , @('Resolución', "$($m.Width)×$($m.Height)$(if ($m.Primary) { ' (principal)' })")
        $rows += , @('Frecuencia', "$($m.Hz) Hz (máx. $($m.MaxHz) Hz)", $(if ($m.MaxHz -gt $m.Hz + 1) { 'WarnBrush' } else { 'OkBrush' }))
        $rows += , @('Conectado a', $m.Adapter)
    }
    [void]$ui.HwRight.Children.Add((New-ZenInfoCard 'E7F4' 'Pantallas' "$(@($inv.Displays).Count) monitor(es)" $rows))
    $b = $inv.Board; $o = $inv.Os
    [void]$ui.HwRight.Children.Add((New-ZenInfoCard 'EEA1' 'Placa base y sistema' "$($b.Manufacturer) $($b.Product)".Trim() @(
                @('Equipo', $b.System), @('BIOS / UEFI', "$($b.BiosVendor) · $($b.BiosVersion)"), @('Fecha BIOS', $(if ($b.BiosDate) { $b.BiosDate.ToString('dd/MM/yyyy') } else { '—' })),
                @('Windows', "$($o.Caption) $($o.DisplayVersion)"), @('Compilación', "$($o.Build).$($o.Ubr) · $($o.Arch)"), @('Integridad de memoria', $(if ($inv.Security.Hvci) { 'Activa' } else { 'Inactiva' })))))
    $rows = @()
    foreach ($n in @($inv.Net)) { $rows += , @($n.Name, "$($n.Desc) · $(if ($n.Status -eq 'Up') { $n.Speed } else { 'Desconectado' })", $(if ($n.Status -eq 'Up') { '' } else { 'Text3Brush' })) }
    if (@($inv.Audio).Count) { $rows += (New-ZenSubTitle 'AUDIO'); foreach ($a in @($inv.Audio)) { $rows += , @('Dispositivo', $a) } }
    [void]$ui.HwRight.Children.Add((New-ZenInfoCard 'E839' 'Red y audio' "$(@($inv.Net | Where-Object { $_.Status -eq 'Up' }).Count) adaptador(es) conectado(s)" $rows))

    Update-ZenGreeting
    $ui.DashSub.Text = "$($inv.Cpu.Short) · $(if ($g0) { $g0.Name -replace '\(R\)|\(TM\)', '' } else { '' }) · $(Format-ZenBytes $inv.Ram.InstalledBytes 0) $($inv.Ram.Type). Tu PC de un vistazo."
    try { Start-ZenDriverCard } catch { }
    try { Start-ZenPeripheralCard } catch { }
}

# ============================================================================= diagnóstico
function Update-ZenDiagnostics {
    if (-not $script:Inventory -or $script:TweakStates.Count -eq 0) { return }
    try { $script:Diagnostics = @(Get-ZenDiagnostics $script:Inventory $script:TweakStates) }
    catch { $script:Diagnostics = @(); Write-ZenLog "Diagnóstico: $($_.Exception.Message)" 'warn' }
    $script:DiagReady = $true
    # aviso específico: ajustes que cargan la CPU en procesadores de 4 hilos
    if ($script:Inventory.Cpu.Threads -le 4) {
        $bad = @('InterruptModeration', 'TimerRes') | Where-Object { $script:TweakStates[$_] -eq 'on' }
        if ($bad) {
            $script:Diagnostics = @(@{ Severity = 'warn'; Title = 'Ajustes que pueden causar tirones en tu CPU'; Desc = "Tu procesador tiene $($script:Inventory.Cpu.Threads) hilos. '$((@($bad | ForEach-Object { (Get-ZenTweak $_).Name })) -join "' y '")' añaden carga constante de interrupciones; en CPUs de 4 hilos pueden provocar microcortes."; FixType = 'revert'; FixArg = ($bad -join ','); FixLabel = 'Revertir' }) + $script:Diagnostics
        }
    }
    try { $extra = @(Get-ZenExtraDiagnostics); if ($extra.Count) { $script:Diagnostics = @(@($extra | Where-Object { $_.Severity -in 'error', 'warn' }) + @($script:Diagnostics) + @($extra | Where-Object { $_.Severity -notin 'error', 'warn' })) } } catch { Write-ZenLog "Diagnóstico extra: $($_.Exception.Message)" 'warn' }
    try { Show-ZenDiagnostics } catch { Write-ZenLog "Lista de diagnóstico: $($_.Exception.Message)" 'warn' }
    Invoke-ZenLater { Update-ZenScore }
    Invoke-ZenLater { try { Update-ZenDiagSessionCard } catch { } }
}

function Show-ZenDiagnostics {
    $ui.DiagList.Children.Clear()
    $d = $script:Diagnostics
    $ui.DiagErrCount.Text = @($d | Where-Object { $_.Severity -eq 'error' }).Count
    $ui.DiagWarnCount.Text = @($d | Where-Object { $_.Severity -eq 'warn' }).Count
    $ui.DiagInfoCount.Text = @($d | Where-Object { $_.Severity -eq 'info' }).Count
    $ui.DiagOkCount.Text = @($d | Where-Object { $_.Severity -eq 'ok' }).Count
    $sev = @{ error = @('E783', 'ErrBrush'); warn = @('E7BA', 'WarnBrush'); info = @('E946', 'Text2Brush'); ok = @('E73E', 'OkBrush') }
    try { [void]$ui.DiagList.Children.Add((New-ZenDiagSummary $d)) } catch { Write-ZenLog "Resumen del diagnóstico: $($_.Exception.Message)" 'warn' }
    # en modo simple, lo que está bien se agrupa en una sola línea (se despliega al pulsar)
    $okBox = $null; $tg = $null
    $okN = @($d | Where-Object { $_.Severity -eq 'ok' }).Count
    if (-not (Test-ZenAdvanced) -and $okN -gt 0) {
        $tg = New-ZenUi "<Button Style=`"{DynamicResource BtnGhost}`" HorizontalAlignment=`"Left`" Margin=`"0,4,0,8`"><StackPanel Orientation=`"Horizontal`"><TextBlock Text=`"&#xE73E;`" FontFamily=`"{DynamicResource IconFont}`" Foreground=`"{DynamicResource OkBrush}`" Margin=`"0,0,8,0`" VerticalAlignment=`"Center`"/><TextBlock Text=`"$okN cosa(s) están bien · ver cuáles`" VerticalAlignment=`"Center`"/></StackPanel></Button>"
        $okBox = New-Object Windows.Controls.StackPanel; $okBox.Visibility = 'Collapsed'; $tg.Tag = $okBox
        Add-ZenClick $tg { param($s) $s.Tag.Visibility = $(if ($s.Tag.Visibility -eq 'Visible') { 'Collapsed' } else { 'Visible' }) }
    }
    for ($i = 0; $i -lt $d.Count; $i++) {
        $it = $d[$i]; $s = $sev[$it.Severity]
        $el = New-ZenUi @"
<Border Style="{DynamicResource Card}" Padding="16,14" Margin="0,0,0,8">
  <Grid>
    <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
    <Border Style="{DynamicResource IconTile}" Width="36" Height="36" CornerRadius="10" VerticalAlignment="Center"><TextBlock Text="&#x$($s[0]);" Style="{DynamicResource Icon}" FontSize="14" Foreground="{DynamicResource $($s[1])}"/></Border>
    <StackPanel Grid.Column="1" Margin="14,0,14,0" VerticalAlignment="Center">
      <TextBlock Text="$(X $it.Title)" FontSize="13.5" FontWeight="SemiBold" TextWrapping="Wrap"/>
      <TextBlock Text="$(X $it.Desc)" Style="{DynamicResource Body}" Margin="0,3,0,0"/>
    </StackPanel>
    <Button x:Name="Fix" Grid.Column="2" Style="{DynamicResource $(if ($it.Severity -in 'error','warn') { 'BtnPrimary' } else { 'BtnSecondary' })}" Content="$(X $it.FixLabel)" VerticalAlignment="Center" Visibility="$(if ($it.FixType) { 'Visible' } else { 'Collapsed' })" Tag="$i"/>
  </Grid>
</Border>
"@
        Add-ZenClick $el.FindName('Fix') { param($s) Invoke-ZenDiagFix $script:Diagnostics[[int]$s.Tag] }
        if ($okBox -and $it.Severity -eq 'ok') { [void]$okBox.Children.Add($el) } else { [void]$ui.DiagList.Children.Add($el) }
    }
    if ($okBox) { [void]$ui.DiagList.Children.Add($tg); [void]$ui.DiagList.Children.Add($okBox) }
}

# Informe arriba del diagnóstico: estado general, qué atender primero (con prioridad) y la carga actual con contexto
function New-ZenDiagSummary($d) {
    $err = @($d | Where-Object { $_.Severity -eq 'error' }); $warn = @($d | Where-Object { $_.Severity -eq 'warn' }); $ok = @($d | Where-Object { $_.Severity -eq 'ok' })
    $state = $(if ($err.Count) { 'problem' } elseif ($warn.Count) { 'warn' } else { 'ok' })
    $head = $(if ($err.Count) { "Hay $($err.Count) problema(s) importante(s) que conviene resolver" } elseif ($warn.Count) { "Tu PC está bien, con $($warn.Count) aviso(s) a revisar" } else { 'Tu PC está en buen estado' })
    $card = New-ZenUi @"
<Border Style="{DynamicResource Hero}" Margin="0,0,0,14">
  <StackPanel>
    <TextBlock Text="Informe" Style="{DynamicResource Label}"/>
    <StackPanel x:Name="Head" Margin="0,6,0,10"/>
    <StackPanel x:Name="Prio"/>
    <Border Height="1" Background="{DynamicResource LineBrush}" Margin="0,10"/>
    <TextBlock Text="Carga del equipo ahora" Style="{DynamicResource Label}"/>
    <StackPanel x:Name="Load" Margin="0,6,0,0"/>
  </StackPanel>
</Border>
"@
    $h = New-ZenStatusBadge $state $head; $h.Children[1].FontSize = 15; $h.Children[1].FontWeight = 'SemiBold'
    [void]$card.FindName('Head').Children.Add($h)
    $n = 0
    foreach ($x in @(@($err) + @($warn) | Select-Object -First 3)) {
        $n++
        $prio = $(if ($x.Severity -eq 'error') { 'prioridad alta' } else { 'prioridad media' })
        [void]$card.FindName('Prio').Children.Add((New-ZenUi "<TextBlock FontSize=`"12.5`" TextWrapping=`"Wrap`" Margin=`"0,0,0,3`"><Run Text=`"$(X "$n. $($x.Title)")`"/><Run Text=`"  · $prio`" Foreground=`"{DynamicResource Text3Brush}`" FontSize=`"11`"/></TextBlock>"))
    }
    if (-not $n) { [void]$card.FindName('Prio').Children.Add((New-ZenUi "<TextBlock Text=`"$(X "No hay nada urgente. $($ok.Count) comprobaciones están bien.")`" FontSize=`"12.5`" Foreground=`"{DynamicResource Text2Brush}`"/>")) }
    # carga actual con contexto (no solo «CPU 100 %»)
    $cpuAvg = $(if ($script:CpuHist.Count) { [double]($script:CpuHist | Measure-Object -Average).Average } else { 0 })
    $gpuAvg = $(if ($script:GpuHist.Count) { [double]($script:GpuHist | Measure-Object -Average).Average } else { $null })
    $sp = $script:Session
    $top = @($script:LastProcs | Where-Object { $_.Name -notin 'Idle', 'System', '_Total', 'MancoLab', 'powershell' -and (-not $sp -or $_.Pid -ne $sp.Pid) } | Sort-Object Cpu -Descending | Select-Object -First 1)
    $li = Get-ZenLoadInsight $cpuAvg $gpuAvg $script:CpuHist.Count ([bool]$sp) $(if ($top.Count) { [string]$top[0].Name } else { '' }) $(if ($top.Count) { [double]$top[0].Cpu } else { 0 })
    $sev = $(switch ($li.Sev) { 'warn' { 'warn' } 'ok' { 'ok' } default { 'info' } })
    $txt = (@($li.Meaning, $li.Consequence, $li.Rec) | Where-Object { $_ }) -join ' '
    $meta = $(if (Test-ZenAdvanced) { "Evidencia: $($li.Evidence) Confianza $($li.Conf)." } else { "Confianza $($li.Conf)." })
    [void]$card.FindName('Load').Children.Add((New-ZenFindingRow $sev $li.Title $txt $meta))
    return $card
}


function Invoke-ZenDiagFix($d) {
    if (-not $d) { return }
    switch ($d.FixType) {
        'tweak' { $u = $script:TweakUI[$d.FixArg]; if ($u) { $u.Toggle.IsChecked = $true }; Invoke-ZenTweakToggle $d.FixArg $true }
        'revert' { Start-ZenBatch -Ids @($d.FixArg -split ',') -Apply $false -Title 'Revirtiendo ajustes' }
        'page' { Show-ZenPage $d.FixArg }
        'url' { Start-Process $d.FixArg }
        'refresh' { $p = $d.FixArg -split '\|'; Invoke-ZenRefreshFix $p[0] ([int]$p[1]) }
        'reapply' { Start-ZenBatch -Ids @($d.FixArg -split ',') -Apply $true -Title 'Reaplicando los ajustes que Windows deshizo' }
        'trim' { Invoke-ZenTrimFix }
    }
}

# ============================================================================= ajustes (pestañas)
$script:TweakUI = @{}
$script:OptTabs = [ordered]@{
    fps     = @{ Title = 'FPS'; Cats = @('fps') }
    latency = @{ Title = 'Input lag'; Cats = @('latency') }
    network = @{ Title = 'Red'; Cats = @('network') }
    windows = @{ Title = 'Windows'; Cats = @('windows') }
    privacy = @{ Title = 'Privacidad y servicios'; Cats = @('privacy', 'services') }
}
$script:OptPanels = @{}
$script:OptTab = 'fps'

$script:TweakClickHandler = [System.Windows.RoutedEventHandler] {
    param($s, $e)
    try { Invoke-ZenTweakToggle ([string]$s.Tag) ([bool]$s.IsChecked) }
    catch { Write-ZenLog "Error: $($_.Exception.Message)" 'error'; Show-ZenToast "Error: $($_.Exception.Message)" 'error' }
}

function New-ZenTweakCard($t) {
    $risk = @{ Seguro = 'OkBrush'; Moderado = 'WarnBrush'; Avanzado = 'ErrBrush' }[$t.Risk]
    $vis = { param($b) if ($b) { 'Visible' } else { 'Collapsed' } }
    $caution = ($t.CpuCaution -and $script:Inventory -and $script:Inventory.Cpu.Threads -le 4)
    $ev = Get-ZenEvidence $t.Id
    $el = New-ZenUi @"
<Border Style="{DynamicResource Card}" Padding="16,14" Margin="0,0,0,8">
  <Grid>
    <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
    <Border Style="{DynamicResource IconTile}" Width="36" Height="36" CornerRadius="10" VerticalAlignment="Center"><TextBlock Text="&#x$($t.Icon);" Style="{DynamicResource Icon}" FontSize="14"/></Border>
    <StackPanel Grid.Column="1" Margin="14,0,18,0" VerticalAlignment="Center">
      <WrapPanel>
        <TextBlock Text="$(X $t.Name)" FontSize="13.5" FontWeight="SemiBold" VerticalAlignment="Center" Margin="0,0,0,3"/>
        <Border Style="{DynamicResource Badge}"><TextBlock Text="$(X $script:ZenImpactNames[(Get-ZenTweakImpact $t)])" FontSize="10.5" Foreground="{DynamicResource Text2Brush}"/></Border>
        <Border Style="{DynamicResource Badge}" ToolTip="$(X $script:ZenLevelNames[(Get-ZenTweakLevel $t)])"><StackPanel Orientation="Horizontal"><Ellipse Width="5" Height="5" Fill="{DynamicResource $risk}" VerticalAlignment="Center" Margin="0,0,5,0"/><TextBlock Text="Nivel $(Get-ZenTweakLevel $t) · $($t.Risk)" FontSize="10.5" Foreground="{DynamicResource Text2Brush}"/></StackPanel></Border>
        <Border Style="{DynamicResource Badge}" Visibility="$(& $vis $t.Reboot)"><TextBlock Text="Reinicio" FontSize="10.5" Foreground="{DynamicResource Text2Brush}"/></Border>
        <Border Style="{DynamicResource Badge}" ToolTip="$(X $ev.Note)"><StackPanel Orientation="Horizontal"><Ellipse Width="5" Height="5" Fill="{DynamicResource $($ev.Brush)}" VerticalAlignment="Center" Margin="0,0,5,0"/><TextBlock Text="$(X $ev.Label)" FontSize="10.5" Foreground="{DynamicResource TextBrush}"/></StackPanel></Border>
        <Border Style="{DynamicResource Badge}" Background="{DynamicResource WarnSoftBrush}" BorderThickness="0" Visibility="$(& $vis $caution)"><TextBlock Text="No recomendado en CPUs de 4 hilos" FontSize="10.5" Foreground="{DynamicResource WarnBrush}"/></Border>
      </WrapPanel>
      <TextBlock Text="$(X $t.Desc)" Style="{DynamicResource Body}" Margin="0,4,0,0"/>
      <TextBlock Text="$(X "Evidencia: $($ev.Note)")" FontSize="11" Foreground="{DynamicResource Text3Brush}" TextWrapping="Wrap" Margin="0,4,0,0"/>
      <Button x:Name="Sheet" Style="{DynamicResource BtnGhost}" HorizontalAlignment="Left" Padding="0,3" Margin="0,4,0,0" Tag="$($t.Id)"><StackPanel Orientation="Horizontal"><TextBlock Text="&#xE8A5;" FontFamily="{DynamicResource IconFont}" FontSize="11" VerticalAlignment="Center" Margin="0,0,6,0"/><TextBlock Text="Ficha completa" FontSize="11.5"/></StackPanel></Button>
      <Border x:Name="Na" Visibility="Collapsed" Background="{DynamicResource InfoSoftBrush}" CornerRadius="8" Padding="10,7" Margin="0,8,0,0">
        <Grid>
          <Grid.ColumnDefinitions><ColumnDefinition Width="20"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
          <TextBlock Text="&#xE946;" FontFamily="{DynamicResource IconFont}" FontSize="12" Foreground="{DynamicResource InfoBrush}" Margin="0,1,0,0"/>
          <TextBlock x:Name="NaText" Grid.Column="1" FontSize="12" TextWrapping="Wrap" Foreground="{DynamicResource TextBrush}"/>
        </Grid>
      </Border>
    </StackPanel>
    <StackPanel Grid.Column="2" VerticalAlignment="Center" MinWidth="90">
      <CheckBox x:Name="Tg" Style="{DynamicResource Toggle}" HorizontalAlignment="Right" Tag="$($t.Id)" IsEnabled="False"/>
      <TextBlock x:Name="St" Text="Comprobando…" FontSize="11" Foreground="{DynamicResource Text3Brush}" HorizontalAlignment="Right" Margin="0,6,0,0"/>
    </StackPanel>
  </Grid>
</Border>
"@
    $tg = $el.FindName('Tg')
    $tg.Add_Click($script:TweakClickHandler)
    Add-ZenClick $el.FindName('Sheet') { param($s) Show-ZenTweakSheet ([string]$s.Tag) }
    $script:TweakUI[$t.Id] = @{ Toggle = $tg; State = $el.FindName('St'); Card = $el; Na = $el.FindName('Na'); NaText = $el.FindName('NaText') }
    return $el
}

function Initialize-ZenOptimize {
    if (-not $ui.OptModes) { $ui.OptModes = $window.FindName('OptModes') }
    try { Initialize-ZenOptModes } catch { Write-ZenLog "Modos de optimización: $($_.Exception.Message)" 'warn' }
    $ui.OptTabs.Children.Clear(); $ui.OptHost.Children.Clear(); $script:TweakUI = @{}
    foreach ($k in $script:OptTabs.Keys) {
        $tab = $script:OptTabs[$k]
        $rb = New-ZenUi "<RadioButton GroupName=`"OptTab`" Style=`"{DynamicResource Seg}`" Content=`"$(X $tab.Title)`" Tag=`"$k`"/>"
        $rb.Add_Click({ param($s) Select-ZenOptTab ([string]$s.Tag) })
        [void]$ui.OptTabs.Children.Add($rb)
        $tab.Radio = $rb
        $panel = New-Object Windows.Controls.StackPanel
        $panel.Visibility = 'Collapsed'
        foreach ($c in $tab.Cats) {
            if ($tab.Cats.Count -gt 1) { [void]$panel.Children.Add((New-ZenUi "<StackPanel Margin=`"0,10,0,10`"><TextBlock Text=`"$(X $script:ZenCategories[$c].Title)`" Style=`"{DynamicResource H2}`"/><TextBlock Text=`"$(X $script:ZenCategories[$c].Sub)`" Style=`"{DynamicResource Body}`" Margin=`"0,2,0,0`"/></StackPanel>")) }
            foreach ($t in @($script:ZenTweaks | Where-Object { $_.Cat -eq $c })) { [void]$panel.Children.Add((New-ZenTweakCard $t)) }
        }
        $script:OptPanels[$k] = $panel
        [void]$ui.OptHost.Children.Add($panel)
    }
    Select-ZenOptTab $script:OptTab
}

function Select-ZenOptTab([string]$Key) {
    if (-not $script:OptTabs.Contains($Key)) { $Key = 'fps' }
    $script:OptTab = $Key
    foreach ($k in $script:OptPanels.Keys) { $script:OptPanels[$k].Visibility = $(if ($k -eq $Key) { 'Visible' } else { 'Collapsed' }) }
    $script:OptTabs[$Key].Radio.IsChecked = $true
    $ui.OptSub.Text = ($script:OptTabs[$Key].Cats | ForEach-Object { $script:ZenCategories[$_].Sub }) -join ' '
    Start-ZenStagger $script:OptPanels[$Key] 8
    Update-ZenSections
}

function Update-ZenTweakUI([string]$Id) {
    $u = $script:TweakUI[$Id]
    if (-not $u) { return }
    $st = $script:TweakStates[$Id]
    $u.Card.Opacity = 1
    if ($u.Na) { $u.Na.Visibility = 'Collapsed' }
    switch ($st) {
        'on' { $u.Toggle.IsChecked = $true; $u.Toggle.IsEnabled = $script:IsAdmin; $u.State.Text = 'Activo'; Set-ZenRes $u.State ([Windows.Controls.TextBlock]::ForegroundProperty) 'OkBrush'; Set-ZenRes $u.Card ([Windows.Controls.Border]::BorderBrushProperty) 'LineHiBrush' }
        'na' {
            $u.Toggle.IsChecked = $false; $u.Toggle.IsEnabled = $false; $u.State.Text = 'No disponible'; Set-ZenRes $u.State ([Windows.Controls.TextBlock]::ForegroundProperty) 'Text3Brush'
            # se explica el motivo en la propia tarjeta en lugar de dejarla apagada sin más
            if ($u.Na) { $u.NaText.Text = Get-ZenNaReason (Get-ZenTweak $Id); $u.Na.Visibility = 'Visible'; $u.Card.Opacity = 0.9 } else { $u.Card.Opacity = 0.55 }
            $u.Toggle.ToolTip = 'No disponible en este PC: lee el motivo en la tarjeta'
        }
        default { $u.Toggle.IsChecked = $false; $u.Toggle.IsEnabled = $script:IsAdmin; $u.State.Text = 'Inactivo'; Set-ZenRes $u.State ([Windows.Controls.TextBlock]::ForegroundProperty) 'Text3Brush'; Set-ZenRes $u.Card ([Windows.Controls.Border]::BorderBrushProperty) 'LineBrush' }
    }
}

function Update-ZenSections {
    $cats = $script:OptTabs[$script:OptTab].Cats
    $ts = @($script:ZenTweaks | Where-Object { $cats -contains $_.Cat -and $script:TweakStates[$_.Id] -ne 'na' })
    $on = @($ts | Where-Object { $script:TweakStates[$_.Id] -eq 'on' }).Count
    $pct = $(if ($ts.Count) { [math]::Round($on / $ts.Count * 100) } else { 0 })
    if ($script:TweakStates.Count) {
        $ui.OptTitle.Text = "$on de $($ts.Count) optimizaciones activas en $($script:OptTabs[$script:OptTab].Title)"
        Start-ZenAnim $ui.OptBar ([Windows.Controls.Primitives.RangeBase]::ValueProperty) ([double]::NaN) $pct 450
        $ui.OptPct.Text = "$pct %"
    }
}

function Update-ZenAllTweakUI { foreach ($id in @($script:TweakUI.Keys)) { Update-ZenTweakUI $id }; Update-ZenSections }

function Invoke-ZenTweakToggle([string]$Id, [bool]$On) {
    $t = Get-ZenTweak $Id
    $u = $script:TweakUI[$Id]
    if (-not $script:IsAdmin) { if ($u) { $u.Toggle.IsChecked = -not $On }; Show-ZenToast 'Abre MancoLab como administrador para aplicar ajustes.' 'warn'; return }
    $warnCpu = ($On -and $t.CpuCaution -and $script:Inventory -and $script:Inventory.Cpu.Threads -le 4)
    $delicate = ($t.Risk -eq 'Avanzado' -or $t.Risk -eq 'Moderado')
    if ($On -and (($delicate -and $script:Settings.ConfirmAdvanced) -or $warnCpu)) {
        if ($u) { $u.Toggle.IsChecked = $false }
        $rows = @(Get-ZenTweakDetailRows $Id $t.Desc)
        $evd = Get-ZenEvidence $Id
        $rows += , @("Evidencia: $($evd.Label)", $evd.Note, $(if ($evd.Level -in 'harmful', 'experimental', 'none') { 'warn' } else { 'what' }))
        if ($warnCpu) { $rows += , @("Tu CPU tiene $($script:Inventory.Cpu.Threads) hilos", 'Este ajuste añade carga constante al procesador y en equipos como el tuyo suele provocar tirones. MancoLab no lo recomienda aquí.', 'warn') }
        if ($t.Reboot) { $rows += , @('Necesita reiniciar', 'El cambio surte efecto después de reiniciar Windows.', 'what') }
        $adv = ($t.Risk -eq 'Avanzado' -or $warnCpu)
        # modo prueba: si no confirmas en 10 minutos que te gusta, se revierte solo (no vale para los que piden reiniciar)
        $trial = $(if (-not $t.Reboot) { @(@{ Text = "Modo prueba de $($script:TrialMinutes) minutos"; Sub = 'Pruébalo jugando: si al terminar no confirmas que te gusta, MancoLab lo revierte solo.'; Checked = $true; Value = 'trial' }) } else { $null })
        Show-ZenDialog -Title "Vas a activar: $($t.Name)" -Text "Ajuste de riesgo $($t.Risk.ToLower()). Lee qué cambia antes de continuar; MancoLab guarda el valor original para poder revertirlo." `
            -Details $rows -Items $trial -Ack $(if ($adv) { 'Entiendo los riesgos y quiero aplicarlo' } else { '' }) `
            -Ok 'Aplicar ajuste' -Kind $(if ($adv) { 'danger' } else { 'warn' }) -Context $Id -OnOk {
            param($c)
            $id = $(if ($c -is [hashtable] -and $c.ContainsKey('Selected')) { [string]$c.Context } else { [string]$c })
            $uu = $script:TweakUI[$id]; if ($uu) { $uu.Toggle.IsChecked = $true }
            if ($c -is [hashtable] -and @($c.Selected) -contains 'trial') { $script:PendingTrial = $id }
            Start-ZenTweakJob $id $true
        }
        return
    }
    Start-ZenTweakJob $Id $On
}

function Start-ZenTweakJob([string]$Id, [bool]$On) {
    $t = Get-ZenTweak $Id
    $u = $script:TweakUI[$Id]
    if ($u) { $u.Toggle.IsEnabled = $false; $u.State.Text = $(if ($On) { 'Aplicando…' } else { 'Revirtiendo…' }) }
    Start-ZenJob -Serial -Label $(if ($On) { "Aplicando: $($t.Name)" } else { "Revirtiendo: $($t.Name)" }) -Arguments @($Id, $On) -Context @{ Id = $Id; On = $On } -Work {
        param($id, $on)
        $t = Get-ZenTweak $id
        $r = if ($on) { Invoke-ZenTweakApply $t } else { Invoke-ZenTweakRevert $t }
        @{ Ok = $r.Ok; Error = $r.Error; State = (Get-ZenTweakState $t) }
    } -OnDone {
        param($r, $err, $ctx)
        $t = Get-ZenTweak $ctx.Id
        if ($r) { $script:TweakStates[$ctx.Id] = $r.State }
        Update-ZenTweakUI $ctx.Id; Update-ZenSections
        if ($r -and $r.Ok) {
            Add-ZenChange $(if ($ctx.On) { 'apply' } else { 'revert' }) $(if ($ctx.On) { "Activaste «$($t.Name)»." } else { "Revertiste «$($t.Name)» a su valor original." }) @($ctx.Id)
            if ($ctx.On -and $script:PendingTrial -eq $ctx.Id) { $script:PendingTrial = $null; Start-ZenTrial $ctx.Id }
            if (-not $ctx.On -and $script:Settings.Trials -is [hashtable] -and $script:Settings.Trials.ContainsKey($ctx.Id)) { [void]$script:Settings.Trials.Remove($ctx.Id); Save-ZenJson 'settings.json' $script:Settings }
            if ($ctx.On -and $t.Reboot) { $script:RebootPending = $true; Show-ZenToast "Aplicado: $($t.Name). Reinicia para que surta efecto." 'ok' }
            elseif ($ctx.On) { Show-ZenToast "Aplicado: $($t.Name)" 'ok' } else { Show-ZenToast "Revertido: $($t.Name)" 'info' }
        } else { Show-ZenToast "No se pudo completar «$($t.Name)»: $(if ($r -and $r.Error) { $r.Error } else { $err })" 'error' }
        Update-ZenDiagnostics
        if ($script:CurrentPage -eq 'settings') { Show-ZenApplied }
    }
}

function Get-ZenPending([string[]]$Ids) {
    $weak = ($script:Inventory -and $script:Inventory.Cpu.Threads -le 4)
    @($Ids | Where-Object { ($script:TweakStates[$_] -eq 'off' -or -not $script:TweakStates.ContainsKey($_)) -and -not ($weak -and (Get-ZenTweak $_).CpuCaution) })
}

function Invoke-ZenSectionAction([bool]$Apply) {
    $cats = $script:OptTabs[$script:OptTab].Cats
    $ts = @($script:ZenTweaks | Where-Object { $cats -contains $_.Cat })
    $title = $script:OptTabs[$script:OptTab].Title
    if ($Apply) {
        $ids = Get-ZenPending @($ts | Where-Object { $_.Risk -ne 'Avanzado' } | ForEach-Object { $_.Id })
        if ($ids.Count -eq 0) { Show-ZenToast 'Esta sección ya está optimizada. Los ajustes avanzados se activan uno a uno.' 'info'; return }
        # lista revisable: los seguros vienen marcados, los moderados desmarcados y con su advertencia
        $items = @($ids | ForEach-Object {
                $t = Get-ZenTweak $_; $mod = ($t.Risk -eq 'Moderado'); $ev = Get-ZenEvidence $_
                $sub = $(if ($mod -and $script:ZenTweakDetails[$_]) { "Moderado · $($script:ZenTweakDetails[$_].Risk)" } else { "Impacto $($t.Impact.ToLower()) · $($t.Risk)" })
                $sub = "$($ev.Label) · $sub"
                @{ Text = $t.Name; Sub = $sub; Checked = (-not $mod -and ($ev.Auto -or $ev.Level -eq 'nonperf')); Value = $_ } })
        Show-ZenDialog -Title "Optimizar: $title" -Text 'Revisa la lista. Los ajustes moderados vienen desmarcados: márcalos solo si has leído su aviso. Los avanzados se activan uno a uno desde su tarjeta.' `
            -Ok 'Aplicar seleccionados' -Kind 'bolt' -Items $items -Context $title -OnOk {
            param($c) if (@($c.Selected).Count) { Start-ZenBatch -Ids @($c.Selected) -Apply $true -Title "Optimizando: $($c.Context)" }
        }
    } else {
        $ids = @($ts | Where-Object { $script:TweakStates[$_.Id] -eq 'on' } | ForEach-Object { $_.Id })
        if ($ids.Count -eq 0) { Show-ZenToast 'No hay ajustes activos en esta sección.' 'info'; return }
        Show-ZenDialog -Title '¿Revertir esta sección?' -Text "Se restaurarán los valores originales de $($ids.Count) ajustes." -Ok 'Revertir' -Kind 'danger' -Context @{ Ids = $ids; Title = $title } -OnOk { param($c) Start-ZenBatch -Ids $c.Ids -Apply $false -Title "Revirtiendo: $($c.Title)" }
    }
}

# Aplica una lista de ajustes. Si todos son seguros va directo; si hay alguno delicado
# se muestra la lista para revisar (los delicados desmarcados y con su aviso), y si es
# uno solo, su ventana de explicación completa.
function Confirm-ZenTweakBatch([string[]]$Ids, [string]$Title, [bool]$RestorePoint = $false) {
    $Ids = @($Ids | Where-Object { $_ } | Select-Object -Unique)
    if ($Ids.Count -eq 0) { Show-ZenToast 'No hay ajustes pendientes.' 'info'; return }
    $delicate = @($Ids | Where-Object { (Get-ZenTweak $_).Risk -ne 'Seguro' })
    if ($delicate.Count -eq 0 -or -not $script:Settings.ConfirmAdvanced) { Start-ZenBatch -Ids $Ids -Apply $true -Title $Title -RestorePoint $RestorePoint; return }
    if ($Ids.Count -eq 1) { Invoke-ZenTweakToggle $Ids[0] $true; return }
    $items = @($Ids | ForEach-Object {
            $t = Get-ZenTweak $_; $det = $script:ZenTweakDetails[$_]; $safe = ($t.Risk -eq 'Seguro')
            $sub = $(if (-not $safe -and $det) { "$($t.Risk) · $($det.Risk)" } else { "Impacto $($t.Impact.ToLower()) · $($t.Risk)" })
            @{ Text = $t.Name; Sub = $sub; Checked = $safe; Value = $_ } })
    Show-ZenDialog -Title $Title -Text 'Los ajustes seguros vienen marcados. Los delicados están desmarcados: léelos y márcalos solo si estás de acuerdo.' `
        -Ok 'Aplicar seleccionados' -Kind 'bolt' -Items $items -Context @{ Title = $Title; Rp = $RestorePoint } -OnOk {
        param($c) if (@($c.Selected).Count) { Start-ZenBatch -Ids @($c.Selected) -Apply $true -Title $c.Context.Title -RestorePoint $c.Context.Rp }
    }
}

# ============================================================================= lotes con progreso
function Add-ZenOvItem($Item) {
    $ok = [bool]$Item.Ok
    $el = New-ZenUi @"
<StackPanel Orientation="Horizontal" Margin="0,3">
  <TextBlock Text="&#x$(if ($ok) { 'E73E' } else { 'E711' });" FontFamily="{DynamicResource IconFont}" FontSize="11" VerticalAlignment="Center" Foreground="{DynamicResource $(if ($ok) { 'OkBrush' } else { 'ErrBrush' })}"/>
  <TextBlock Text="$(X $(if ($ok) { $Item.Name } else { "$($Item.Name) — $($Item.Error)" }))" Margin="10,0,0,0" FontSize="12" TextWrapping="Wrap" MaxWidth="440" Foreground="{DynamicResource $(if ($ok) { 'TextBrush' } else { 'ErrBrush' })}"/>
</StackPanel>
"@
    [void]$ui.OvList.Children.Add($el)
    $ui.OvScroll.ScrollToEnd()
}

function Show-ZenProgressOverlay([string]$Title) {
    $ui.OvTitle.Text = $Title; $ui.OvStep.Text = 'Preparando…'
    $ui.OvBar.BeginAnimation([Windows.Controls.Primitives.RangeBase]::ValueProperty, $null); $ui.OvBar.Value = 0
    $ui.OvCount.Text = ''; $ui.OvList.Children.Clear()
    $ui.OvButtons.Visibility = 'Collapsed'; $ui.OvReboot.Visibility = 'Collapsed'; $ui.OvRetry.Visibility = 'Collapsed'
    $ui.OvBar.SetResourceReference([Windows.Controls.Control]::ForegroundProperty, 'AccentBrush')
    $ui.OvSpinner.Visibility = 'Visible'; $ui.OvDoneIcon.Visibility = 'Collapsed'
    $ui.OverlayProgress.Visibility = 'Visible'
    Start-ZenAnim $ui.OverlayProgress ([Windows.UIElement]::OpacityProperty) 0 1 180
}

function Update-ZenProgressOverlay {
    $p = $ZenSync.Progress
    if (-not $p) { return }
    $ui.OvStep.Text = [string]$p.Step
    $pct = $(if ($p.Total) { [math]::Min(100, $p.Index / $p.Total * 100) } else { 0 })
    if ([math]::Abs($ui.OvBar.Value - $pct) -gt 0.5) { Start-ZenAnim $ui.OvBar ([Windows.Controls.Primitives.RangeBase]::ValueProperty) ([double]::NaN) $pct 300 }
    $ui.OvCount.Text = "$($p.Index) de $($p.Total)"
    $items = @($p.Items)
    while ($script:OvShown -lt $items.Count) { Add-ZenOvItem $items[$script:OvShown]; $script:OvShown++ }
}

function Start-ZenBatch {
    param([string[]]$Ids, [bool]$Apply, [string]$Title, [bool]$RestorePoint = $false)
    if (-not $script:IsAdmin) { Show-ZenToast 'Abre MancoLab como administrador para aplicar ajustes.' 'warn'; return }
    if (-not $Ids -or $Ids.Count -eq 0) { Show-ZenToast 'No hay ajustes pendientes.' 'info'; return }
    Show-ZenProgressOverlay $Title
    $script:OvActive = $true; $script:OvShown = 0
    $ZenSync.Progress = @{ Step = 'Preparando…'; Index = 0; Total = $Ids.Count; Items = @() }
    Start-ZenJob -Serial -Label $Title -Arguments @($Ids, $Apply, $RestorePoint) -Context @{ Apply = $Apply; Title = $Title } -Work {
        param($ids, $apply, $rp) Invoke-ZenTweakBatch -Ids $ids -Apply $apply -RestorePoint $rp
    } -OnDone { param($r, $err, $ctx) Complete-ZenBatch $r $err $ctx }
}

function Complete-ZenBatch($r, $err, $ctx) {
    $script:OvActive = $false
    Update-ZenProgressOverlay
    $ui.OvSpinner.Visibility = 'Collapsed'; $ui.OvDoneIcon.Visibility = 'Visible'; $ui.OvButtons.Visibility = 'Visible'
    Start-ZenAnim $ui.OvBar ([Windows.Controls.Primitives.RangeBase]::ValueProperty) ([double]::NaN) 100 300
    $script:OvRetryCtx = $null
    if (-not $r) {
        $ui.OvTitle.Text = 'Algo salió mal'; $ui.OvStep.Text = "Error: $err"; $ui.OvDoneIcon.Text = G 'E711'
        Set-ZenRes $ui.OvDoneIcon ([Windows.Controls.TextBlock]::ForegroundProperty) 'ErrBrush'
        $ui.OvBar.SetResourceReference([Windows.Controls.Control]::ForegroundProperty, 'ErrBrush'); return
    }
    $items = @($r.Items)
    $ok = @($items | Where-Object { $_.Ok }).Count
    $okIds = @($items | Where-Object { $_.Ok -and $_.Id } | ForEach-Object { $_.Id })
    $failIds = @($items | Where-Object { -not $_.Ok -and $_.Id } | ForEach-Object { $_.Id })
    $verb = $(if ($ctx.Apply) { 'aplicaron' } else { 'revirtieron' })
    $kind = $(if (-not $ctx.Apply) { 'revert' } elseif ([string]$ctx.Title -match 'perfil') { 'profile' } else { 'apply' })
    $label = [string]$ctx.Title -replace '…$', ''
    if ($okIds.Count) {
        $names = @($okIds | ForEach-Object { (Get-ZenTweak $_).Name })
        $txt = "${label}: $($okIds.Count) ajuste(s) $(if ($ctx.Apply) { 'aplicados' } else { 'revertidos' })$(if ($names.Count -le 4) { ' (' + ($names -join ', ') + ')' })."
        Add-ZenChange $kind $txt $okIds
    }
    if ($failIds.Count) {
        # el registro de actividad usa las mismas palabras que el cartel
        $fn = @($failIds | ForEach-Object { (Get-ZenTweak $_).Name })
        Add-ZenChange $kind "${label}: no se $(if ($ctx.Apply) { 'pudieron aplicar' } else { 'pudieron revertir' }) $($failIds.Count) ajuste(s) ($($fn -join ', '))." $failIds
    }
    # título, ícono y barra según el resultado real: ✓ todo bien · ⚠ en parte · ✕ nada
    if ($ok -eq $items.Count) {
        $res = 'OkBrush'; $ui.OvDoneIcon.Text = G 'E73E'
        $ui.OvTitle.Text = $(if ($ctx.Apply) { 'Optimización completada' } else { 'Cambios revertidos' })
    } elseif ($ok -gt 0) {
        $res = 'WarnBrush'; $ui.OvDoneIcon.Text = G 'E7BA'
        $ui.OvTitle.Text = "Se $verb $ok de $($items.Count)"
    } else {
        $res = 'ErrBrush'; $ui.OvDoneIcon.Text = G 'E711'
        $ui.OvTitle.Text = $(if ($ctx.Apply) { 'No se pudo aplicar' } else { 'No se pudo revertir' })
    }
    Set-ZenRes $ui.OvDoneIcon ([Windows.Controls.TextBlock]::ForegroundProperty) $res
    $ui.OvBar.SetResourceReference([Windows.Controls.Control]::ForegroundProperty, $res)
    $msg = "$ok de $($items.Count) operaciones completadas."
    if ($items.Count - $ok -gt 0) { $msg += " $($items.Count - $ok) no se $(if ($ctx.Apply) { 'pudieron aplicar' } else { 'pudieron revertir' }); el motivo está en la lista." }
    if ($failIds.Count) {
        $msg += ' La copia original se conserva: puedes reintentarlo.'
        $script:OvRetryCtx = @{ Ids = $failIds; Apply = [bool]$ctx.Apply; Title = $ctx.Title }
        $ui.OvRetry.Visibility = 'Visible'
    }
    if ($r.Reboot) { $msg += ' Algunos cambios necesitan reiniciar.'; $script:RebootPending = $true; $ui.OvReboot.Visibility = 'Visible' }
    if ($r.RestorePoint -and -not $r.RestorePoint.Ok) { $msg += ' No se pudo crear el punto de restauración, pero cada cambio tiene su copia en MancoLab.' }
    $ui.OvStep.Text = $msg; $ui.OvCount.Text = ''
    if ($r.States) { foreach ($k in @($r.States.Keys)) { $script:TweakStates[$k] = $r.States[$k] }; Update-ZenAllTweakUI }
    Update-ZenDiagnostics
    Show-ZenApplied
}

function Start-ZenOptimize {
    if ($script:Inventory) { Start-ZenSmartOptimize; return }
    if (-not $script:IsAdmin) { Show-ZenToast 'Abre MancoLab como administrador para optimizar.' 'warn'; return }
    if ($script:TweakStates.Count -eq 0) { Show-ZenToast 'Espera a que termine el análisis inicial…' 'info'; return }
    $laptop = ($script:Inventory -and $script:Inventory.Board.IsLaptop)
    $ids = $(if ($laptop) { $script:ZenProfiles.laptop.Ids } else { @($script:ZenTweaks | Where-Object { $_.Rec } | ForEach-Object { $_.Id }) })
    $pending = Get-ZenPending $ids
    if ($pending.Count -eq 0) { Show-ZenToast 'Todo lo recomendado ya está aplicado.' 'ok'; return }
    $rp = [bool]$script:Settings.RestorePointBeforeOptimize
    if (@($pending | Where-Object { (Get-ZenTweak $_).Risk -ne 'Seguro' }).Count -and $script:Settings.ConfirmAdvanced) { Confirm-ZenTweakBatch $pending 'Optimizar ahora' $rp; return }
    $txt = "Se aplicarán $($pending.Count) ajustes recomendados$(if ($laptop) { ' (perfil Portátil)' })."
    if ($rp) { $txt += ' Antes se creará un punto de restauración.' }
    $txt += "`n`nCada cambio guarda su valor original y se puede revertir."
    Show-ZenDialog -Title 'Optimizar ahora' -Text $txt -Ok 'Optimizar' -Kind 'bolt' -Context @{ Ids = $pending; Rp = $rp } -OnOk { param($c) Start-ZenBatch -Ids $c.Ids -Apply $true -Title 'Optimizando tu PC' -RestorePoint $c.Rp }
}

function Start-ZenProfile([string]$Key) {
    if (-not $script:IsAdmin) { Show-ZenToast 'Abre MancoLab como administrador para aplicar perfiles.' 'warn'; return }
    if ($script:TweakStates.Count -eq 0) { Show-ZenToast 'Espera a que termine el análisis…' 'info'; return }
    $p = $script:ZenProfiles[$Key]
    $pending = Get-ZenPending $p.Ids
    if ($pending.Count -eq 0) { Show-ZenToast "El perfil $($p.Name) ya está aplicado." 'ok'; return }
    # la plantilla se cruza con el análisis del equipo: lo que no le conviene viene desmarcado y explicado
    $plan = @{}
    if ($script:Inventory) { foreach ($it in @((Get-ZenSmartPlan $script:Inventory $script:TweakStates $script:Games).Items)) { $plan[$it.Id] = $it } }
    $items = @($pending | ForEach-Object {
            $t = Get-ZenTweak $_; $det = $script:ZenTweakDetails[$_]; $pi = $plan[$_]
            $sub = $(if ($t.Risk -ne 'Seguro' -and $det) { "$($t.Risk) · $($det.Risk)" } else { "Impacto $($t.Impact.ToLower()) · $($t.Risk)" })
            $ok = ($t.Risk -eq 'Seguro')
            if ($pi -and $pi.Evidence -eq 'nonperf') { $sub = "Comodidad (no cambia los FPS) · $((Get-ZenEvidence $_).Note)" }
            elseif ($pi -and -not $pi.Use -and $pi.Why) { $ok = $false; $sub = "No conviene en tu PC: $($pi.Why)" } elseif ($pi -and $pi.Why) { $sub = "En tu PC: $($pi.Why)" }
            @{ Text = $t.Name; Sub = $sub; Checked = $ok; Value = $_ } })
    Show-ZenDialog -Title "Perfil $($p.Name)" -Text "$($p.Desc) Es una plantilla: lo que no le conviene a tu equipo viene desmarcado con el motivo. Los ajustes no seguros también vienen desmarcados." -Ok 'Aplicar perfil' -Kind 'bolt' -Items $items -Context $p.Name -OnOk {
        param($c) if (@($c.Selected).Count) { Start-ZenBatch -Ids @($c.Selected) -Apply $true -Title "Aplicando perfil $($c.Context)" -RestorePoint ([bool]$script:Settings.RestorePointBeforeOptimize) }
    }
}

# ============================================================================= red
function Show-ZenPingBars([object[]]$Samples) {
    $cv = $ui.PingCanvas
    $cv.Children.Clear()
    $w = $cv.ActualWidth; $h = $cv.ActualHeight
    if ($w -le 0 -or $h -le 0) { return }
    $slots = 25; $bw = $w / $slots
    $max = [math]::Max([double]60, [double]((@($Samples | Where-Object { $_ -ge 0 }) + 0 | Measure-Object -Maximum).Maximum) * 1.15)
    for ($i = 0; $i -lt $Samples.Count -and $i -lt $slots; $i++) {
        $v = [double]$Samples[$i]
        $rect = New-Object Windows.Shapes.Rectangle
        $rect.Width = [math]::Max(2, $bw - 4); $rect.RadiusX = 2; $rect.RadiusY = 2
        if ($v -lt 0) { $rect.Height = $h; Set-ZenRes $rect ([Windows.Shapes.Shape]::FillProperty) 'ErrSoftBrush' }
        else { $rect.Height = [math]::Max(3, $v / $max * $h); Set-ZenRes $rect ([Windows.Shapes.Shape]::FillProperty) $(if ($v -lt 80) { 'TextBrush' } elseif ($v -lt 130) { 'WarnBrush' } else { 'ErrBrush' }) }
        [Windows.Controls.Canvas]::SetLeft($rect, $i * $bw + 2); [Windows.Controls.Canvas]::SetTop($rect, $h - $rect.Height)
        [void]$cv.Children.Add($rect)
    }
}

function Start-ZenPing {
    if ($script:PingRunning) { return }
    $target = $null
    foreach ($n in 'PingCf', 'PingGg', 'PingQ9', 'PingCustomOpt') { if ($ui[$n].IsChecked) { $target = [string]$ui[$n].Tag } }
    if ($target -eq 'custom') { $target = $ui.PingCustom.Text.Trim() }
    if (-not $target -or $target -notmatch '^[A-Za-z0-9.\-:]+$') { Show-ZenToast 'Escribe una IP o un dominio válido.' 'warn'; return }
    $script:PingRunning = $true; $ZenSync.PingLive = @(); $ui.BtnPing.IsEnabled = $false
    foreach ($n in 'PingAvg', 'PingMinMax', 'PingJitter', 'PingLoss') { $ui[$n].Text = '…' }
    $ui.PingQuality.Text = "Midiendo la latencia hacia $target…"
    Start-ZenJob -Label "Ping a $target" -Arguments @($target) -Work { param($t) Invoke-ZenPing $t 25 } -OnDone {
        param($r, $err)
        $script:PingRunning = $false; $ui.BtnPing.IsEnabled = $true
        if (-not $r) { $ui.PingQuality.Text = "Error: $err"; return }
        Show-ZenPingBars @($r.Samples)
        if ($r.Received -eq 0) { foreach ($n in 'PingAvg', 'PingMinMax', 'PingJitter') { $ui[$n].Text = '—' }; $ui.PingLoss.Text = '100 %'; $ui.PingQuality.Text = 'Sin respuesta.'; return }
        $ui.PingAvg.Text = [string]$r.Avg; $ui.PingMinMax.Text = "$($r.Min)/$($r.Max)"; $ui.PingJitter.Text = [string]$r.Jitter; $ui.PingLoss.Text = "$($r.Loss) %"
        Add-ZenHist $script:PingHist ([double]$r.Avg)
        $ui.PingQuality.Text = $(if ($r.Avg -lt 30 -and $r.Jitter -lt 5 -and $r.Loss -eq 0) { 'Excelente: ideal para juegos competitivos.' } elseif ($r.Avg -lt 60 -and $r.Jitter -lt 10 -and $r.Loss -lt 1) { 'Buena: juego online fluido.' } elseif ($r.Avg -lt 100 -and $r.Loss -lt 3) { 'Aceptable: puede notarse en shooters.' } else { 'Mala: revisa el Wi-Fi o las descargas en segundo plano.' })
    }
}

function Start-ZenSpeedTest {
    if ($script:SpeedRunning) { return }
    $script:SpeedRunning = $true; $ui.BtnSpeed.IsEnabled = $false
    foreach ($n in 'SpeedDown', 'SpeedUp', 'SpeedPing', 'SpeedLoss') { $ui[$n].Text = '…' }
    $ui.SpeedBar.Value = 0
    $ZenSync.SpeedStep = 'Preparando…'; $ZenSync.SpeedValue = 0
    Start-ZenJob -Label 'Test de velocidad' -Work { Invoke-ZenSpeedTest } -OnDone {
        param($r, $err)
        $script:SpeedRunning = $false; $ui.BtnSpeed.IsEnabled = $true; $ZenSync.SpeedStep = $null
        if (-not $r) { $ui.SpeedStatus.Text = "No se pudo completar: $err"; return }
        $ui.SpeedDown.Text = $(if ($r.Down) { [string]$r.Down } else { '—' }); $ui.SpeedUp.Text = $(if ($r.Up) { [string]$r.Up } else { '—' })
        $ui.SpeedPing.Text = $(if ($null -ne $r.Ping) { [string]$r.Ping } else { '—' }); $ui.SpeedLoss.Text = $(if ($null -ne $r.Loss) { "$($r.Loss) %" } else { '—' })
        $ui.SpeedBar.Value = 100
        $ui.SpeedStatus.Text = "Servidor: Cloudflare · $(Get-Date -Format 'HH:mm')$(if ($r.DownError) { ' · error en descarga' })$(if ($r.UpError) { ' · error en subida' })"
        if ($null -ne $r.Ping) { Add-ZenHist $script:PingHist ([double]$r.Ping) }
    }
}

function Update-ZenDnsCurrent {
    Start-ZenJob -Quiet -Label 'DNS' -Work { Get-ZenDnsCurrent } -OnDone {
        param($r)
        $txt = (@(@($r | Where-Object { $_ }) | ForEach-Object { if ($_.Servers) { "$($_.Adapter): $(@($_.Servers) -join ', ')" } }) -join '  ·  ')
        $ui.DnsCurrent.Text = $(if ($txt) { "Actual · $txt" } else { 'Actual: automático' })
    }
}

function Set-ZenDnsUi([string]$Provider, [switch]$Confirmed) {
    if (-not $script:IsAdmin) { Show-ZenToast 'Necesitas permisos de administrador para cambiar el DNS.' 'warn'; return }
    if (-not $Confirmed) {
        $names = @{ cloudflare = 'Cloudflare (1.1.1.1)'; google = 'Google (8.8.8.8)'; quad9 = 'Quad9 (9.9.9.9)'; auto = 'automático' }
        $n = $(if ($names[$Provider]) { $names[$Provider] } else { $Provider })
        $rows = @(
            @('Qué cambia', "Tus adaptadores de red activos usarán el DNS $n para traducir nombres de webs y servidores a direcciones IP.", 'what'),
            @('Qué vas a notar', 'Las webs y los launchers pueden conectar algo más rápido. No cambia el ping dentro de las partidas.', 'feel'),
            @('Lo que debes saber', 'Algunas redes de empresa, universidad o con control parental necesitan su propio DNS; si algo deja de cargar, vuelve a «Automático».', 'warn'),
            @('Cómo deshacerlo', 'Pulsa «Automático»: MancoLab vuelve exactamente al DNS que tenías antes (lo guarda la primera vez que lo cambias).', 'undo'))
        if ($Provider -eq 'auto') { $rows = @(, @('Qué cambia', $(if ($script:Settings.DnsBackup) { 'Tus adaptadores vuelven exactamente al DNS que tenían antes de cambiarlo con MancoLab.' } else { 'Tus adaptadores volverán a usar el DNS que les asigne el router o tu proveedor de internet.' }), 'what')) }
        Show-ZenDialog -Title "¿Usar DNS $n?" -Text '' -Details $rows -Ok 'Cambiar DNS' -Kind 'info' -Context $Provider -OnOk { param($p) Set-ZenDnsUi $p -Confirmed }
        return
    }
    $bk = $script:Settings.DnsBackup
    if ($Provider -eq 'auto' -and $bk -and @($bk).Count) {
        # «Automático» con copia guardada = volver exactamente a lo que había antes de MancoLab
        Start-ZenJob -Label 'Restaurando DNS' -Arguments @(, @($bk)) -Work { param($b) Restore-ZenDns $b } -OnDone {
            param($r, $err)
            if ($r -and $r.Ok) { [void]$script:Settings.Remove('DnsBackup'); Save-ZenJson 'settings.json' $script:Settings; Add-ZenChange 'revert' "Restauraste tu DNS anterior ($($r.Label))."; Show-ZenToast "DNS restaurado: $($r.Label)" 'ok' }
            else { Show-ZenToast "No se pudo restaurar el DNS: $(if ($r) { $r.Error } else { $err })" 'error' }
            Update-ZenDnsCurrent
        }
        return
    }
    Start-ZenJob -Label 'Cambiando DNS' -Arguments @($Provider) -Work { param($p) $b = Get-ZenDnsBackup; if ($p -eq 'auto') { $p = '' }; $r = Set-ZenDns $p; $r.Backup = $b; $r } -OnDone {
        param($r, $err)
        if ($r -and $r.Ok) {
            # la copia se guarda solo la primera vez: así «volver» siempre lleva al DNS original
            if (-not $script:Settings.DnsBackup -and $r.Backup) { $script:Settings.DnsBackup = @($r.Backup); Save-ZenJson 'settings.json' $script:Settings }
            Add-ZenChange 'apply' "Cambiaste el DNS a $($r.Label). Se guardó el anterior para poder volver."
            Show-ZenToast "DNS cambiado a $($r.Label)" 'ok'
        } else { Show-ZenToast "No se pudo cambiar el DNS: $err" 'error' }
        Update-ZenDnsCurrent
    }
}

function Start-ZenDnsBench {
    $ui.BtnDnsBench.IsEnabled = $false; $ui.DnsResults.Children.Clear()
    Start-ZenJob -Label 'Probando servidores DNS' -Work { Test-ZenDnsSpeed } -OnDone {
        param($r, $err)
        $ui.BtnDnsBench.IsEnabled = $true
        $list = @($r | Where-Object { $_ })
        if ($list.Count -eq 0) { Show-ZenToast 'No se pudo completar la prueba de DNS.' 'error'; return }
        $max = [math]::Max([double]1, [double](($list | ForEach-Object { $_.Ms } | Measure-Object -Maximum).Maximum))
        $first = $true
        foreach ($d in $list) {
            $el = New-ZenUi @"
<Grid Margin="0,4">
  <Grid.ColumnDefinitions><ColumnDefinition Width="110"/><ColumnDefinition Width="*"/><ColumnDefinition Width="60"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
  <TextBlock Text="$(X $d.Name)" FontWeight="$(if ($first) { 'SemiBold' } else { 'Normal' })" VerticalAlignment="Center"/>
  <ProgressBar Grid.Column="1" Style="{DynamicResource Bar}" Maximum="100" Value="$([math]::Round([math]::Max(4, $d.Ms / $max * 100)))" VerticalAlignment="Center"/>
  <TextBlock Grid.Column="2" Text="$($d.Ms) ms" FontSize="11.5" Foreground="{DynamicResource Text2Brush}" HorizontalAlignment="Right" VerticalAlignment="Center"/>
  <Button x:Name="Use" Grid.Column="3" Style="{DynamicResource BtnGhost}" Content="Usar" Margin="8,0,0,0" Tag="$($d.Key)" Visibility="$(if ($d.Key -ne 'current') { 'Visible' } else { 'Hidden' })"/>
</Grid>
"@
            Add-ZenClick $el.FindName('Use') { param($s) Set-ZenDnsUi ([string]$s.Tag) }
            [void]$ui.DnsResults.Children.Add($el); $first = $false
        }
    }
}

function Start-ZenNetTool([string]$Tool, [switch]$Confirmed) {
    if (-not $script:IsAdmin) { Show-ZenToast 'Necesitas permisos de administrador.' 'warn'; return }
    if (-not $Confirmed) {
        $info = @{
            renew   = @('Renovar la dirección IP', @(
                    @('Qué hace', 'Libera la IP que te dio el router y pide una nueva (ipconfig /release + /renew).', 'what'),
                    @('Lo que debes saber', 'Te quedarás sin internet unos segundos: no lo hagas en mitad de una partida online o de una descarga.', 'warn')), '', 'Renovar')
            winsock = @('Restablecer Winsock', @(
                    @('Qué hace', 'Devuelve el catálogo de Winsock (la capa que usan los programas para conectarse a internet) a su estado de fábrica.', 'what'),
                    @('Cuándo usarlo', 'Si ningún programa tiene internet pero el cable o el Wi-Fi están conectados, o tras desinstalar un antivirus o VPN.', 'feel'),
                    @('Lo que debes saber', 'Algunas VPN, proxies o filtros de antivirus pueden dejar de funcionar y habrá que reinstalarlos. Necesita reiniciar el PC.', 'warn'),
                    @('Cómo deshacerlo', 'No tiene «deshacer»: es un restablecimiento. Si algo deja de funcionar, reinstala la VPN o el antivirus afectado.', 'undo')), 'Entiendo que necesita reiniciar y puede afectar a VPNs', 'Restablecer')
            tcpip   = @('Restablecer TCP/IP', @(
                    @('Qué hace', 'Borra toda la configuración de red de Windows (netsh int ip reset): IPs fijas, puertas de enlace y ajustes avanzados de los adaptadores.', 'what'),
                    @('Cuándo usarlo', 'Solo si tienes problemas de conexión graves que no se arreglan de otra forma.', 'feel'),
                    @('Lo que debes saber', 'Si usas una IP fija o una configuración manual de red, tendrás que volver a escribirla. Necesita reiniciar el PC.', 'warn'),
                    @('Cómo deshacerlo', 'No tiene «deshacer». Apunta antes tu configuración si la pusiste a mano.', 'undo')), 'Entiendo que se borra la configuración de red y necesita reiniciar', 'Restablecer')
        }
        if ($info.ContainsKey($Tool)) {
            $i = $info[$Tool]
            Show-ZenDialog -Title "¿$($i[0])?" -Text '' -Details $i[1] -Ack $i[2] -Ok $i[3] -Kind $(if ($i[2]) { 'danger' } else { 'warn' }) -Context $Tool -OnOk { param($t) Start-ZenNetTool $t -Confirmed }
            return
        }
    }
    Start-ZenJob -Label 'Herramienta de red' -Arguments @($Tool) -Work { param($t) Invoke-ZenNetTool $t } -OnDone {
        param($r, $err) if ($r -and $r.Ok) { Show-ZenToast $r.Msg 'ok'; if ($r.Reboot) { $script:RebootPending = $true } } else { Show-ZenToast "La operación falló: $err" 'error' }
    }
}

# ============================================================================= limpieza
$script:CleanUI = @{}
function Initialize-ZenCleaner {
    foreach ($t in $script:ZenCleanTargets) {
        $el = New-ZenUi @"
<Border Style="{DynamicResource Inset}" Margin="0,0,0,6" Padding="12,10">
  <Grid>
    <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
    <CheckBox x:Name="Chk" Style="{DynamicResource Check}" IsChecked="$(if ($t.Default) { 'True' } else { 'False' })" Tag="$($t.Id)"/>
    <Border Grid.Column="1" Style="{DynamicResource IconTile}" Width="32" Height="32" CornerRadius="9" Margin="4,0,0,0" VerticalAlignment="Center"><TextBlock Text="&#x$($t.Icon);" Style="{DynamicResource Icon}" FontSize="13"/></Border>
    <StackPanel Grid.Column="2" Margin="12,0,12,0" VerticalAlignment="Center">
      <TextBlock Text="$(X $t.Name)" FontWeight="SemiBold" FontSize="13"/>
      <TextBlock Text="$(X $t.Desc)" FontSize="11.5" Foreground="{DynamicResource Text3Brush}" TextWrapping="Wrap" Margin="0,2,0,0"/>
    </StackPanel>
    <TextBlock x:Name="Size" Grid.Column="3" Text="—" FontFamily="{DynamicResource DisplayFont}" FontSize="15" VerticalAlignment="Center" Foreground="{DynamicResource Text2Brush}"/>
  </Grid>
</Border>
"@
        $chk = $el.FindName('Chk')
        $chk.Add_Click({ Update-ZenCleanTotal })
        $script:CleanUI[$t.Id] = @{ Check = $chk; Size = $el.FindName('Size'); Bytes = 0.0 }
        [void]$ui.CleanList.Children.Add($el)
    }
}

function Update-ZenCleanTotal {
    $sum = 0.0
    foreach ($k in $script:CleanUI.Keys) { if ($script:CleanUI[$k].Check.IsChecked) { $sum += $script:CleanUI[$k].Bytes } }
    if ($script:CleanScanned) { $ui.CleanTotal.Text = Format-ZenBytes $sum }
}

function Start-ZenCleanScan {
    $ui.BtnScan.IsEnabled = $false; $ui.BtnClean.IsEnabled = $false; $ui.CleanStatus.Text = 'Analizando…'
    foreach ($k in $script:CleanUI.Keys) { $script:CleanUI[$k].Size.Text = '…' }
    Start-ZenJob -Label 'Analizando archivos' -Work { Get-ZenCleanScan } -OnDone {
        param($r, $err)
        $ui.BtnScan.IsEnabled = $true; $ui.BtnClean.IsEnabled = $true
        if (-not $r) { $ui.CleanStatus.Text = "Error al analizar: $err"; return }
        $total = 0.0
        foreach ($k in @($r.Keys)) {
            $u = $script:CleanUI[$k]; if (-not $u) { continue }
            $u.Bytes = [double]$r[$k]; $u.Size.Text = Format-ZenBytes $u.Bytes
            Set-ZenRes $u.Size ([Windows.Controls.TextBlock]::ForegroundProperty) $(if ($u.Bytes -gt 500MB) { 'TextBrush' } else { 'Text3Brush' })
            $total += $u.Bytes
        }
        $script:CleanScanned = $true
        $script:LastCleanScan = $r
        Update-ZenCleanTotal
        $ui.CleanStatus.Text = "Encontrados $(Format-ZenBytes $total) en total. Marca lo que quieras limpiar."
    }
}

function Start-ZenClean([string[]]$Ids) {
    if (-not $Ids) { $Ids = @($script:CleanUI.Keys | Where-Object { $script:CleanUI[$_].Check.IsChecked }) }
    if (-not $script:IsAdmin) { Show-ZenToast 'La limpieza completa requiere permisos de administrador.' 'warn'; return }
    if ($Ids.Count -eq 0) { Show-ZenToast 'Selecciona al menos una categoría.' 'warn'; return }
    # la caché de shaders tiene su propia confirmación, separada y con explicación
    if ($Ids -contains 'shader') {
        $rows = @(
            @('Qué es', 'Cuando abres un juego, la tarjeta gráfica «compila» sus efectos (shaders) y los guarda en esta caché para no repetir el trabajo. Por eso la segunda partida va más fluida que la primera.', 'what'),
            @('Qué pasará si la borras', 'Cada juego tendrá que volver a compilar sus shaders mientras juegas. Durante las primeras 2-3 partidas notarás tirones, congelamientos de un segundo y bajadas de FPS, sobre todo en Valorant, Fortnite, CS2 o juegos de Unreal Engine.', 'warn'),
            @('Cuándo tiene sentido', 'Solo si tienes fallos gráficos o tirones que empezaron justo después de actualizar el driver de la GPU. Para ganar FPS no sirve: los empeora temporalmente.', 'feel'),
            @('Cómo deshacerlo', 'No se puede recuperar. La caché se reconstruye sola jugando normalmente.', 'undo'))
        Show-ZenDialog -Title '¿Borrar también la caché de shaders?' -Text 'Recomendación: no la borres si tus juegos funcionan bien.' -Details $rows `
            -Ack 'Entiendo que mis juegos tendrán tirones las primeras partidas' -Ok 'Borrar shaders también' -Cancel 'Limpiar sin shaders' -Kind 'danger' -Context $Ids `
            -OnOk { param($ids) Confirm-ZenClean @($ids) } `
            -OnCancel { param($ids) $rest = @($ids | Where-Object { $_ -ne 'shader' }); if ($script:CleanUI['shader']) { $script:CleanUI['shader'].Check.IsChecked = $false }; if ($rest.Count) { Confirm-ZenClean $rest } }
        return
    }
    Confirm-ZenClean $Ids
}

function Confirm-ZenClean([string[]]$Ids) {
    $names = @($script:ZenCleanTargets | Where-Object { $Ids -contains $_.Id } | ForEach-Object { '• ' + $_.Name }) -join "`n"
    $extra = ''
    if ($Ids -contains 'recycle') { $extra += "`n`nLa papelera se vaciará de forma permanente." }
    if ($Ids -contains 'shader') { $extra += "`n`nIncluye la caché de shaders: habrá tirones las primeras partidas." }
    Show-ZenDialog -Title '¿Limpiar archivos?' -Text "Se eliminará:`n$names$extra" -Ok 'Limpiar' -Kind 'trash' -Context $Ids -OnOk {
        param($ids)
        $ui.BtnScan.IsEnabled = $false; $ui.BtnClean.IsEnabled = $false
        Start-ZenJob -Label 'Limpiando archivos' -Arguments @(, $ids) -Work { param($i) Invoke-ZenClean $i } -OnDone {
            param($r, $err)
            $ui.BtnScan.IsEnabled = $true; $ui.BtnClean.IsEnabled = $true
            if ($r) { Show-ZenToast "Limpieza completada: $(Format-ZenBytes $r.Freed) liberados" 'ok' } else { Show-ZenToast "Error durante la limpieza: $err" 'error' }
            Show-ZenDiskBars; Start-ZenCleanScan
        }
    }
}

function Start-ZenRamClean([string]$Mode = 'standby', [switch]$Confirmed) {
    if (-not $script:IsAdmin) { Show-ZenToast 'Liberar memoria requiere permisos de administrador.' 'warn'; return }
    if (-not $Confirmed) {
        # 2.7: antes de vaciar nada se mira si hace falta (una sola herramienta de purga para toda la app)
        Start-ZenJob -Label 'Analizando la memoria' -Arguments @($Mode) -Context $Mode -Work { param($m) Get-ZenMemoryVerdict (Get-ZenMemoryState) } -OnDone {
            param($v, $err, $mode)
            if (-not $v) { return }
            $rows = @(@('Qué se ve', $v.Evidence, 'what'), @('Qué significa', $v.Text, $(if ($v.Kind -eq 'ok') { 'ok' } else { 'warn' })))
            $rows += , @('Qué hace «liberar»', $(if ($mode -eq 'full') { 'Vacía la caché en espera y además la memoria de los programas abiertos: se ralentizarán un momento al volver a usarlos.' } else { 'Vacía la caché en espera. Windows tendrá que volver a leer del disco esos datos cuando los necesite.' }), 'what')
            $rows += , @('Reversible', 'No hace falta revertirlo: Windows vuelve a llenar la caché solo con el uso.', 'undo')
            Show-ZenDialog -Title $v.Title -Text $(if ($v.Purge) { 'En este caso liberar la caché puede ayudar.' } else { 'Recomendación: no liberes la memoria ahora.' }) -Details $rows `
                -Ok $(if ($v.Purge) { 'Liberar' } else { 'Liberar igualmente' }) -Cancel 'No hacer nada' -Kind $(if ($v.Purge) { 'info' } else { 'warn' }) -Context $mode -OnOk { param($m) Start-ZenRamClean $m -Confirmed }
        }
        return
    }
    Start-ZenJob -Label 'Liberando memoria' -Arguments @($Mode) -Work { param($m) Invoke-ZenRamClean $m } -OnDone {
        param($r) if ($r -and $r.Ok) { Show-ZenToast "Memoria liberada: $(Format-ZenBytes $r.Freed)" 'ok'; $ui.RamResult.Text = "Liberados $(Format-ZenBytes $r.Freed) · $(Get-Date -Format 'HH:mm:ss')" } else { Show-ZenToast 'No se pudo liberar la memoria.' 'error' }; Update-ZenRamCard
    }
}

function Update-ZenRamCard {
    $mem = [MancoLab.Native]::GetMemory()
    Set-ZenRing $ui.RamRing2 96 6 $mem[2]
    $ui.RamPct2.Text = '{0:N0}%' -f $mem[2]
    $ui.RamUsed2.Text = '{0} en uso' -f (Format-ZenBytes ($mem[0] - $mem[1]) 1)
    $ui.RamFree2.Text = '{0} disponibles de {1}' -f (Format-ZenBytes $mem[1] 1), (Format-ZenBytes $mem[0] 0)
}

function Show-ZenDiskBars {
    $ui.DiskBars.Children.Clear()
    foreach ($dv in [IO.DriveInfo]::GetDrives()) {
        try {
            if ($dv.DriveType -ne 'Fixed' -or -not $dv.IsReady) { continue }
            [void]$ui.DiskBars.Children.Add((New-ZenUsageBar "$($dv.Name.TrimEnd('\')) $($dv.VolumeLabel)" "$(Format-ZenBytes $dv.AvailableFreeSpace) libres de $(Format-ZenBytes $dv.TotalSize 0)" (($dv.TotalSize - $dv.AvailableFreeSpace) / $dv.TotalSize * 100)))
        } catch { }
    }
}

# ============================================================================= iconos de archivos
$script:IconCache = @{}
function Get-ZenIcon([string]$Path) {
    if (-not $Path) { return $null }
    if ($script:IconCache.ContainsKey($Path)) { return $script:IconCache[$Path] }
    $src = $null
    try {
        if (Test-Path -LiteralPath $Path -PathType Leaf) {
            $ico = [System.Drawing.Icon]::ExtractAssociatedIcon($Path)
            if ($ico) {
                $src = [System.Windows.Interop.Imaging]::CreateBitmapSourceFromHIcon($ico.Handle, [System.Windows.Int32Rect]::Empty, [System.Windows.Media.Imaging.BitmapSizeOptions]::FromEmptyOptions())
                $src.Freeze(); $ico.Dispose()
            }
        }
    } catch { }
    $script:IconCache[$Path] = $src
    return $src
}

# ============================================================================= inicio de Windows
function Update-ZenStartup {
    $ui.StartupList.Children.Clear()
    Start-ZenJob -Label 'Leyendo programas de inicio' -Work { Get-ZenStartupItems } -OnDone {
        param($r)
        $script:StartupItems = @($r | Where-Object { $_ })
        $ui.StartupList.Children.Clear()
        if ($script:StartupItems.Count -eq 0) { [void]$ui.StartupList.Children.Add((New-ZenUi '<TextBlock Text="No hay programas configurados para iniciarse con Windows." Foreground="{DynamicResource Text3Brush}"/>')) }
        for ($i = 0; $i -lt $script:StartupItems.Count; $i++) {
            $it = $script:StartupItems[$i]
            $sub = (@($it.Publisher, $it.Command) | Where-Object { $_ }) -join '  ·  '
            $el = New-ZenUi @"
<Border Style="{DynamicResource Card}" Padding="14,11" Margin="0,0,0,8">
  <Grid>
    <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
    <Border Style="{DynamicResource IconTile}" Width="36" Height="36" CornerRadius="10" VerticalAlignment="Center"><Grid><TextBlock x:Name="Fallback" Text="&#xE768;" Style="{DynamicResource Icon}" FontSize="13"/><Image x:Name="Img" Width="20" Height="20"/></Grid></Border>
    <StackPanel Grid.Column="1" Margin="14,0,16,0" VerticalAlignment="Center">
      <StackPanel Orientation="Horizontal">
        <TextBlock Text="$(X $it.Name)" FontWeight="SemiBold" FontSize="13"/>
        <Border Style="{DynamicResource Badge}"><TextBlock Text="$(X $it.Scope)" FontSize="10.5" Foreground="{DynamicResource Text2Brush}"/></Border>
      </StackPanel>
      <TextBlock Text="$(X $sub)" FontSize="11" Foreground="{DynamicResource Text3Brush}" TextTrimming="CharacterEllipsis" Margin="0,3,0,0"/>
    </StackPanel>
    <StackPanel Grid.Column="2" Orientation="Horizontal" VerticalAlignment="Center">
      <CheckBox x:Name="Dl" Style="{DynamicResource Check}" Content="Retrasar" Tag="$i" Margin="0,0,16,0" VerticalAlignment="Center" ToolTip="Abrir 60 s después de iniciar sesión"/>
      <CheckBox x:Name="Tg" Style="{DynamicResource Toggle}" IsChecked="$(if ($it.Enabled) { 'True' } else { 'False' })" Tag="$i" VerticalAlignment="Center"/>
    </StackPanel>
  </Grid>
</Border>
"@
            $img = Get-ZenIcon $it.Exe
            if ($img) { $el.FindName('Img').Source = $img; $el.FindName('Fallback').Visibility = 'Collapsed' }
            $tg = $el.FindName('Tg'); $dl = $el.FindName('Dl')
            $it.Delayed = [bool](@(Get-ZenDelayed) | Where-Object { $_.ValueName -eq $it.ValueName -and $_.Approved -eq $it.Approved })
            $dl.IsChecked = $it.Delayed
            if ($it.Delayed) { $tg.IsChecked = $true; $tg.IsEnabled = $false; $tg.ToolTip = 'Retrasado: se abre 60 s después de iniciar sesión' }
            if (-not $script:IsAdmin -and $it.Approved -like 'HKLM:*') { $tg.IsEnabled = $false; $dl.IsEnabled = $false }
            # lo que debe arrancar con Windows sí o sí (anticheat, seguridad, audio, drivers) no se puede retrasar
            if ("$($it.Name) $($it.Command)" -match '(?i)vgtray|vanguard|SecurityHealth|Defender|RtkAud|RAVCpl|Realtek|igfx|Nahimic|ctfmon|nvcontainer|NVIDIA|AMD|Radeon|Synaptics|ETD|Elan|ASUS.*ACPI|Armoury|Lenovo|Dolby') { $dl.Visibility = 'Hidden'; $dl.IsChecked = $false }
            $dl.Add_Click({
                    param($s, $e)
                    $item = $script:StartupItems[[int]$s.Tag]
                    $ok = Set-ZenStartupDelay $item ([bool]$s.IsChecked)
                    if (-not $ok) { $s.IsChecked = -not $s.IsChecked; return }
                    $t2 = $s.Parent.Children[1]
                    $t2.IsChecked = $true; $t2.IsEnabled = (-not $s.IsChecked)
                })
            $tg.Add_Click({
                    param($s, $e)
                    $item = $script:StartupItems[[int]$s.Tag]
                    try { Set-ZenStartupItem $item.Approved $item.ValueName ([bool]$s.IsChecked); $item.Enabled = [bool]$s.IsChecked; Update-ZenStartupCount; Show-ZenToast "$($item.Name): $(if ($item.Enabled) { 'se iniciará con Windows' } else { 'ya no se iniciará con Windows' })" 'ok' }
                    catch { $s.IsChecked = -not $s.IsChecked; Show-ZenToast "No se pudo cambiar: $($_.Exception.Message)" 'error' }
                })
            [void]$ui.StartupList.Children.Add($el)
        }
        Update-ZenStartupCount
    }
}

function Update-ZenStartupCount {
    $on = @($script:StartupItems | Where-Object { $_.Enabled }).Count
    $ui.StartupCountText.Text = "$on activos de $(@($script:StartupItems).Count)"
    if ($script:Inventory) { $script:Inventory.StartupCount = $on }
}

# ============================================================================= desinstalador
function Update-ZenUninstallList {
    $ui.UninList.Children.Clear()
    [void]$ui.UninList.Children.Add((New-ZenUi '<TextBlock Text="Leyendo programas instalados…" Foreground="{DynamicResource Text3Brush}"/>'))
    Start-ZenJob -Label 'Leyendo programas instalados' -Work { Get-ZenInstalledPrograms } -OnDone {
        param($r)
        $script:Programs = @($r | Where-Object { $_ })
        $total = (@($script:Programs | ForEach-Object { $_.SizeBytes }) | Measure-Object -Sum).Sum
        $ui.UninCount.Text = "$($script:Programs.Count) programas · $(Format-ZenBytes $total 1)"
        Show-ZenUninstallList
        try { Show-ZenBloatCard } catch { Write-ZenLog "Software del fabricante: $($_.Exception.Message)" 'warn' }
    }
}

function Show-ZenUninstallList {
    $ui.UninList.Children.Clear()
    $q = Remove-ZenAccents $ui.UninSearch.Text.Trim()
    $list = @($script:Programs | Where-Object { -not $q -or (Remove-ZenAccents "$($_.Name) $($_.Publisher)").Contains($q) })
    if ($ui.UninSortSize.IsChecked) { $list = @($list | Sort-Object { - $_.SizeBytes }) }
    elseif ($ui.UninSortDate.IsChecked) { $list = @($list | Sort-Object { if ($_.Date) { [datetime]::ParseExact($_.Date, 'dd/MM/yyyy', $null) } else { [datetime]::MinValue } } -Descending) }
    $shown = 0
    foreach ($p in $list) {
        if ($shown -ge 150) { break }
        $idx = [array]::IndexOf($script:Programs, $p)
        $meta = (@($p.Publisher, $(if ($p.Version) { "v$($p.Version)" }), $p.Date) | Where-Object { $_ }) -join '  ·  '
        $el = New-ZenUi @"
<Border Style="{DynamicResource Card}" Padding="14,10" Margin="0,0,0,6">
  <Grid>
    <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/><ColumnDefinition Width="90"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
    <Border Style="{DynamicResource IconTile}" Width="34" Height="34" CornerRadius="9" VerticalAlignment="Center"><Grid><TextBlock x:Name="Fallback" Text="&#xE7B8;" Style="{DynamicResource Icon}" FontSize="13"/><Image x:Name="Img" Width="20" Height="20"/></Grid></Border>
    <StackPanel Grid.Column="1" Margin="14,0,12,0" VerticalAlignment="Center">
      <TextBlock Text="$(X $p.Name)" FontWeight="SemiBold" FontSize="13" TextTrimming="CharacterEllipsis"/>
      <TextBlock Text="$(X $meta)" FontSize="11" Foreground="{DynamicResource Text3Brush}" TextTrimming="CharacterEllipsis"/>
    </StackPanel>
    <TextBlock Grid.Column="2" Text="$(if ($p.SizeBytes) { Format-ZenBytes $p.SizeBytes } else { '—' })" Foreground="{DynamicResource Text2Brush}" HorizontalAlignment="Right" VerticalAlignment="Center" Margin="0,0,14,0"/>
    <Button x:Name="Un" Grid.Column="3" Style="{DynamicResource BtnSecondary}" Content="Desinstalar" Tag="$idx" VerticalAlignment="Center"/>
  </Grid>
</Border>
"@
        $img = Get-ZenIcon $p.Icon
        if ($img) { $el.FindName('Img').Source = $img; $el.FindName('Fallback').Visibility = 'Collapsed' }
        Add-ZenClick $el.FindName('Un') { param($s) Start-ZenUninstall $script:Programs[[int]$s.Tag] }
        [void]$ui.UninList.Children.Add($el)
        $shown++
    }
    if ($list.Count -gt 150) { [void]$ui.UninList.Children.Add((New-ZenUi "<TextBlock Text=`"… y $($list.Count - 150) más. Usa la búsqueda para filtrar.`" Foreground=`"{DynamicResource Text3Brush}`" Margin=`"4,6`"/>")) }
}

function Start-ZenUninstall($Program) {
    if (-not $script:IsAdmin) { Show-ZenToast 'Desinstalar requiere permisos de administrador.' 'warn'; return }
    Show-ZenDialog -Title "¿Desinstalar $($Program.Name)?" -Text 'Se abrirá el desinstalador del programa. Cuando termine, MancoLab buscará carpetas y claves de registro que hayan quedado.' -Ok 'Desinstalar' -Kind 'trash' -Context $Program -OnOk {
        param($p)
        Start-ZenJob -Label "Desinstalando $($p.Name)" -Arguments @($p) -Context $p -Work { param($p) Invoke-ZenUninstall $p } -OnDone {
            param($r, $err, $p)
            if (-not $r -or -not $r.Ok) { Show-ZenToast "No se pudo iniciar el desinstalador: $(if ($r) { $r.Error } else { $err })" 'error'; return }
            $left = @($r.Leftovers | Where-Object { $_ })
            if ($left.Count -eq 0) { Show-ZenToast "$($p.Name): desinstalación terminada, sin restos." 'ok'; Update-ZenUninstallList; return }
            $items = @($left | ForEach-Object { @{ Text = $_.Path; Sub = "$($_.Type)$(if ($_.Bytes) { ' · ' + (Format-ZenBytes $_.Bytes) })"; Checked = (-not $r.StillInstalled); Value = $_ } })
            Show-ZenDialog -Title "Restos de $($p.Name)" -Text $(if ($r.StillInstalled) { 'El programa sigue registrado (quizá cancelaste el desinstalador). Revisa con cuidado antes de borrar.' } else { 'Las carpetas irán a la Papelera y las claves de registro se exportan a un .reg antes de borrarse.' }) -Ok 'Eliminar seleccionados' -Kind 'trash' -Items $items -OnOk {
                param($c)
                if (@($c.Selected).Count -eq 0) { return }
                Start-ZenJob -Label 'Eliminando restos' -Arguments @(, @($c.Selected)) -Work { param($i) Remove-ZenLeftovers $i } -OnDone { param($r) Show-ZenToast "Restos eliminados: $($r.Removed)" 'ok'; Update-ZenUninstallList }
            }
            Update-ZenUninstallList
        }
    }
}

# ============================================================================= utilidades
function Update-ZenTimerText {
    $t = [MancoLab.Native]::GetTimerResolution()
    $ci = [Globalization.CultureInfo]::InvariantCulture
    $ui.TimerCur.Text = $t[0].ToString('0.###', $ci)
    $ui.TimerRange.Text = "Mínima posible: $($t[2].ToString('0.###', $ci)) ms · por defecto: $($t[1].ToString('0.###', $ci)) ms"
}

function Show-ZenDisplays {
    $ui.DisplayList.Children.Clear()
    $known = $(if ($script:Inventory) { @($script:Inventory.Displays) } else { @() })
    foreach ($d in [MancoLab.Native]::GetDisplays()) {
        $k = $known | Where-Object { $_.Device -eq $d.Device } | Select-Object -First 1
        $label = $(if ($k -and $k.Monitor) { $k.Monitor } elseif ($d.Monitor) { $d.Monitor } else { $d.Device })
        $canUp = $d.MaxHz -gt ($d.Hz + 1)
        $el = New-ZenUi @"
<Border Style="{DynamicResource Inset}" Margin="0,0,0,6">
  <Grid>
    <StackPanel>
      <TextBlock Text="$(X $label)$(if ($d.Primary) { ' · principal' })" FontWeight="SemiBold"/>
      <TextBlock Text="$($d.Width)×$($d.Height) · máximo $($d.MaxHz) Hz" FontSize="11.5" Foreground="{DynamicResource Text3Brush}"/>
    </StackPanel>
    <StackPanel Orientation="Horizontal" HorizontalAlignment="Right" VerticalAlignment="Center">
      <TextBlock Text="$($d.Hz) Hz" FontFamily="{DynamicResource DisplayFont}" FontSize="20" FontWeight="Light" VerticalAlignment="Center" Foreground="{DynamicResource $(if ($canUp) { 'WarnBrush' } else { 'TextBrush' })}" Margin="0,0,10,0"/>
      <Button x:Name="Up" Style="{DynamicResource BtnPrimary}" Content="Subir a $($d.MaxHz) Hz" Tag="$(X $d.Device)|$($d.MaxHz)" Visibility="$(if ($canUp) { 'Visible' } else { 'Collapsed' })"/>
    </StackPanel>
  </Grid>
</Border>
"@
        Add-ZenClick $el.FindName('Up') { param($s) $p = ([string]$s.Tag) -split '\|'; Invoke-ZenRefreshFix $p[0] ([int]$p[1]) }
        [void]$ui.DisplayList.Children.Add($el)
    }
}

function Invoke-ZenRefreshFix([string]$Device, [int]$Hz) {
    $cur = [MancoLab.Native]::GetDisplays() | Where-Object { $_.Device -eq $Device } | Select-Object -First 1
    if (-not $cur) { Show-ZenToast 'No se encontró la pantalla.' 'error'; return }
    $prev = $cur.Hz
    $code = [MancoLab.Native]::SetRefreshRate($Device, $Hz, $false)
    if ($code -ne 0) { Show-ZenToast "Windows rechazó el modo de $Hz Hz (código $code)." 'error'; return }
    Write-ZenLog "Frecuencia de ${Device}: $prev → $Hz Hz" 'ok'
    Show-ZenDialog -Title "¿Se ve bien a $Hz Hz?" -Text "Si la imagen es correcta, pulsa Mantener. Si no respondes, volverá a $prev Hz." -Ok 'Mantener' -Cancel 'Revertir' -Kind 'info' -Countdown 15 -Context @{ Device = $Device; Prev = $prev; Hz = $Hz } -OnOk {
        param($c) Show-ZenToast "Pantalla a $($c.Hz) Hz" 'ok'; Update-ZenAfterDisplayChange
    } -OnCancel { param($c) [void][MancoLab.Native]::SetRefreshRate($c.Device, $c.Prev, $false); Show-ZenToast "Frecuencia restaurada a $($c.Prev) Hz" 'info'; Update-ZenAfterDisplayChange }
}

function Update-ZenAfterDisplayChange {
    if ($script:Inventory) {
        $old = @($script:Inventory.Displays); $new = @()
        foreach ($d in [MancoLab.Native]::GetDisplays()) {
            $o = $old | Where-Object { $_.Device -eq $d.Device } | Select-Object -First 1
            $new += @{ Device = $d.Device; Adapter = $d.Adapter; Monitor = $(if ($o) { $o.Monitor } else { $d.Monitor }); Primary = $d.Primary; Width = $d.Width; Height = $d.Height; Hz = $d.Hz; MaxHz = $d.MaxHz; NativeW = $d.NativeWidth; NativeH = $d.NativeHeight }
        }
        $script:Inventory.Displays = $new
        Update-ZenDiagnostics
    }
    if ($script:CurrentPage -eq 'tools') { Show-ZenDisplays }
}

$script:React = @{ State = 'idle'; Times = (New-Object System.Collections.ArrayList); Sw = (New-Object Diagnostics.Stopwatch) }
$script:ReactTimer = New-Object Windows.Threading.DispatcherTimer
$script:ReactTimer.Add_Tick({
        $script:ReactTimer.Stop()
        if ($script:React.State -ne 'wait') { return }
        $script:React.State = 'go'
        $ui.ReactArea.Background = (New-Object Windows.Media.BrushConverter).ConvertFromString('#2FBF71')
        $ui.ReactIcon.Text = G 'E945'; $ui.ReactText.Text = '¡Clic!'; $ui.ReactSub.Text = ''
        $script:React.Sw.Restart()
    })

function Invoke-ZenReactClick {
    $r = $script:React
    switch ($r.State) {
        'wait' { $script:ReactTimer.Stop(); $r.State = 'early'; Set-ZenRes $ui.ReactArea ([Windows.Controls.Border]::BackgroundProperty) 'WarnSoftBrush'; $ui.ReactIcon.Text = G 'E7BA'; $ui.ReactText.Text = 'Demasiado pronto'; $ui.ReactSub.Text = 'Clic para reintentar' }
        'go' {
            $ms = [int]$r.Sw.Elapsed.TotalMilliseconds
            $r.State = 'result'; [void]$r.Times.Add($ms)
            Set-ZenRes $ui.ReactArea ([Windows.Controls.Border]::BackgroundProperty) 'ChipBrush'
            $ui.ReactIcon.Text = G 'E916'; $ui.ReactText.Text = "$ms ms"
            $ui.ReactSub.Text = $(if ($ms -lt 180) { 'Reflejos de profesional' } elseif ($ms -lt 230) { 'Muy rápido' } elseif ($ms -lt 290) { 'Normal' } else { 'Puedes mejorar' }) + ' · clic para repetir'
            $ui.ReactStats.Text = "Mejor: $(($r.Times | Measure-Object -Minimum).Minimum) ms   ·   Media: $([int]($r.Times | Measure-Object -Average).Average) ms   ·   Intentos: $($r.Times.Count)"
        }
        default {
            $r.State = 'wait'; Set-ZenRes $ui.ReactArea ([Windows.Controls.Border]::BackgroundProperty) 'ErrSoftBrush'
            $ui.ReactIcon.Text = G 'E916'; $ui.ReactText.Text = 'Espera al verde…'; $ui.ReactSub.Text = 'No hagas clic todavía'
            $script:ReactTimer.Interval = [TimeSpan]::FromMilliseconds((Get-Random -Minimum 1500 -Maximum 4500)); $script:ReactTimer.Start()
        }
    }
}

function Start-ZenRestorePoint([switch]$Enable) {
    if (-not $script:IsAdmin) { Show-ZenToast 'Crear un punto de restauración requiere permisos de administrador.' 'warn'; return }
    $ui.BtnRestore.IsEnabled = $false; $ui.RestoreStatus.Text = 'Creando… puede tardar hasta un minuto.'
    Start-ZenJob -Serial -Label 'Creando punto de restauración' -Arguments @([bool]$Enable) -Work { param($en) if ($en) { New-ZenRestorePoint -Enable } else { New-ZenRestorePoint } } -OnDone {
        param($r, $err)
        $ui.BtnRestore.IsEnabled = $true
        if ($r -and $r.Ok) { $ui.RestoreStatus.Text = "Último: $(Get-Date -Format 'dd/MM/yyyy HH:mm')"; Show-ZenToast 'Punto de restauración creado' 'ok' }
        elseif ($r -and $r.Disabled) {
            $ui.RestoreStatus.Text = 'La Protección del sistema está desactivada.'
            Show-ZenDialog -Title 'Protección del sistema desactivada' -Text "Windows no puede crear puntos de restauración en $($env:SystemDrive). ¿Activarla y crear el punto ahora?" -Ok 'Activar y crear' -Kind 'info' -OnOk { Start-ZenRestorePoint -Enable }
        } else { $ui.RestoreStatus.Text = "No se pudo crear: $(if ($r) { $r.Error } else { $err })"; Show-ZenToast 'No se pudo crear el punto de restauración' 'error' }
    }
}

function Export-ZenReportUi {
    if (-not $script:Inventory) { Show-ZenToast 'Espera a que termine el análisis.' 'info'; return }
    $path = Join-Path ([Environment]::GetFolderPath('Desktop')) ("MancoLab-Informe-{0}.html" -f (Get-Date -Format 'yyyyMMdd-HHmm'))
    $extra = ''; try { $extra = Get-ZenReportExtraHtml } catch { Write-ZenLog "Informe: $($_.Exception.Message)" 'warn' }
    Export-ZenHtmlReport $script:Inventory $script:Diagnostics $script:TweakStates $path $extra $script:ScoreValue | Out-Null
    Write-ZenLog "Informe exportado: $path" 'ok'; Show-ZenToast 'Informe guardado en el Escritorio' 'ok'
    Start-Process $path
}

function Copy-ZenSpecs {
    if (-not $script:Inventory) { Show-ZenToast 'Espera a que termine el análisis.' 'info'; return }
    [System.Windows.Clipboard]::SetText((Get-ZenSpecsText $script:Inventory)); Show-ZenToast 'Especificaciones copiadas' 'ok'
}

function Open-ZenDriverPage {
    $g = $(if ($script:Inventory) { @($script:Inventory.Gpus) | Select-Object -First 1 })
    Start-Process $(switch ($g.Vendor) { 'NVIDIA' { 'https://www.nvidia.com/es-la/geforce/drivers/' } 'AMD' { 'https://www.amd.com/es/support/download/drivers.html' } 'Intel' { 'https://www.intel.com/content/www/us/en/support/detect.html' } default { 'ms-settings:windowsupdate-optionalupdates' } })
}

function Start-ZenRepairTool([string]$Tool) {
    if (-not $script:IsAdmin) { Show-ZenToast 'Estas herramientas necesitan permisos de administrador.' 'warn'; return }
    $cmd = switch ($Tool) {
        'sfc' { @('cmd.exe', '/k title MancoLab - SFC & sfc /scannow') }
        'dism' { @('cmd.exe', '/k title MancoLab - DISM & DISM /Online /Cleanup-Image /RestoreHealth') }
        'chkdsk' { @('cmd.exe', "/k title MancoLab - CHKDSK & chkdsk $($env:SystemDrive) /scan") }
        'trim' { @('powershell.exe', "-NoProfile -NoExit -Command `"Optimize-Volume -DriveLetter $($env:SystemDrive.Substring(0,1)) -ReTrim -Verbose`"") }
    }
    Start-Process -FilePath $cmd[0] -ArgumentList $cmd[1]
    Write-ZenLog "Herramienta iniciada: $Tool" 'info'
}

# ============================================================================= ajustes y copias
function Show-ZenApplied {
    try { Show-ZenChangeLog } catch { }
    $b = Read-ZenBackup
    $ids = @($b.tweaks.Keys | Where-Object { $b.tweaks[$_].applied })
    $ui.AppliedCount.Text = [string]$ids.Count
    $ui.AppliedList.Children.Clear()
    if ($ids.Count -eq 0) { [void]$ui.AppliedList.Children.Add((New-ZenUi '<TextBlock Text="Todavía no has aplicado ningún ajuste." FontSize="12" Foreground="{DynamicResource Text3Brush}"/>')); return }
    foreach ($id in ($ids | Sort-Object { $b.tweaks[$_].date } -Descending)) {
        $e = $b.tweaks[$id]; $t = Get-ZenTweak $id
        $el = New-ZenUi @"
<Border BorderBrush="{DynamicResource LineBrush}" BorderThickness="0,0,0,1" Padding="0,8">
  <Grid>
    <StackPanel Margin="0,0,80,0">
      <TextBlock Text="$(X $(if ($t) { $t.Name } elseif ($e.name) { $e.name } else { $id }))" FontSize="12.5" FontWeight="SemiBold" TextTrimming="CharacterEllipsis"/>
      <TextBlock Text="Aplicado el $(X $e.date) · $(@($e.reg).Count) valor(es) respaldados" FontSize="11" Foreground="{DynamicResource Text3Brush}"/>
    </StackPanel>
    <Button x:Name="Rv" Style="{DynamicResource BtnGhost}" Content="Revertir" HorizontalAlignment="Right" VerticalAlignment="Center" Tag="$id"/>
  </Grid>
</Border>
"@
        $rv = $el.FindName('Rv'); if (-not $t -or -not $script:IsAdmin) { $rv.IsEnabled = $false }
        Add-ZenClick $rv { param($s) Start-ZenTweakJob ([string]$s.Tag) $false; $s.IsEnabled = $false }
        [void]$ui.AppliedList.Children.Add($el)
    }
}

function Start-ZenRevertAll {
    $b = Read-ZenBackup
    $ids = @($b.tweaks.Keys | Where-Object { $b.tweaks[$_].applied -and (Get-ZenTweak $_) })
    $gf = @(Get-ZenGameFlagBackups).Count; $dns = [bool]$script:Settings.DnsBackup
    if ($ids.Count -eq 0 -and -not $gf -and -not $dns) { Show-ZenToast 'No hay cambios que revertir.' 'info'; return }
    $txt = "Se restaurarán los valores originales de: $($ids.Count) ajuste(s)$(if ($gf) { ", $gf opción(es) de perfiles de juego" })$(if ($dns) { ' y tu DNS anterior' }). No incluye limpiezas ni desinstalaciones (no se pueden deshacer)."
    Show-ZenDialog -Title '¿Revertir todos los cambios?' -Text $txt -Ok 'Revertir todo' -Kind 'danger' -Context $ids -OnOk {
        param($i)
        Restore-ZenGameFlagsAll
        if ($script:Settings.DnsBackup) { Set-ZenDnsUi 'auto' -Confirmed }
        if (@($i).Count) { Start-ZenBatch -Ids @($i) -Apply $false -Title 'Revirtiendo todos los cambios' }
    }
}

$script:ZenAutostartTask = 'MancoLab - Inicio'
# ============================================================================= compartir configuración
function Start-ZenConfigExport([switch]$File) {
    if ($script:TweakStates.Count -eq 0) { Show-ZenToast 'Espera a que termine el análisis inicial…' 'info'; return }
    try { $txt = Export-ZenConfigText $script:TweakStates $script:Settings $script:Games $script:Inventory }
    catch { Show-ZenToast "No se pudo exportar: $($_.Exception.Message)" 'error'; return }
    $n = @($script:ZenTweaks | Where-Object { [string]$script:TweakStates[$_.Id] -eq 'on' }).Count
    if ($File) {
        $dlg = New-Object Microsoft.Win32.SaveFileDialog
        $dlg.Title = 'Guardar mi configuración de MancoLab'; $dlg.Filter = 'Configuración de MancoLab|*.mancolab'
        $dlg.FileName = "MancoLab-config-$((Get-Date).ToString('yyyy-MM-dd')).mancolab"
        $dlg.InitialDirectory = [Environment]::GetFolderPath('Desktop')
        if (-not $dlg.ShowDialog($window)) { return }
        [IO.File]::WriteAllText($dlg.FileName, $txt, (New-Object Text.UTF8Encoding $false))
        Write-ZenLog "Configuración exportada ($n ajustes) a $($dlg.FileName)" 'ok'
        Show-ZenToast "Configuración guardada ($n ajustes). Pásale el archivo a tu amigo." 'ok'
        Start-Process explorer.exe "/select,`"$($dlg.FileName)`""
    } else {
        [Windows.Clipboard]::SetText($txt)
        Show-ZenToast "Texto copiado ($n ajustes). Pégalo en WhatsApp o Discord para tu amigo." 'ok'
    }
}

function Start-ZenConfigImport([string]$Text) {
    if ($script:TweakStates.Count -eq 0) { Show-ZenToast 'Espera a que termine el análisis inicial…' 'info'; return }
    try { $cfg = ConvertFrom-ZenConfigText $Text } catch { Show-ZenToast $_.Exception.Message 'warn'; return }
    $weak = ($script:Inventory -and $script:Inventory.Cpu.Threads -le 4)
    $items = @(); $skipNa = @(); $already = 0
    # ajustes de Windows: los seguros marcados; moderados, avanzados y los que cargan una CPU débil, desmarcados y con su aviso
    foreach ($id in @($cfg.Tweaks)) {
        $t = Get-ZenTweak ([string]$id); if (-not $t) { continue }
        $st = [string]$script:TweakStates[$t.Id]
        if ($st -eq 'on') { $already++; continue }
        if ($st -eq 'na') { $skipNa += $t.Name; continue }
        $det = $script:ZenTweakDetails[$t.Id]
        $caution = ($t.CpuCaution -and $weak)
        $sub = $(if ($caution) { "⚠ No recomendado en tu CPU de $($script:Inventory.Cpu.Threads) hilos: puede dar tirones." }
            elseif ($t.Risk -ne 'Seguro' -and $det) { "⚠ $($t.Risk): $($det.Risk)" }
            else { "Ajuste · impacto $($t.Impact.ToLower()) · $($t.Risk)$(if ($t.Reboot) { ' · requiere reinicio' })" })
        $items += @{ Text = $t.Name; Sub = $sub; Checked = ($t.Risk -eq 'Seguro' -and -not $caution); Value = "tw:$($t.Id)" }
    }
    # perfiles de juegos que también tiene este PC
    foreach ($gp in @($cfg.Games)) {
        $mine = @($script:Games | Where-Object { $_ -and ($_.Process -and $_.Process -eq $gp.Process -or $_.Name -eq $gp.Name) }) | Select-Object -First 1
        if (-not $mine) { continue }
        $parts = @(); if ($gp.HighPriority) { $parts += 'prioridad alta' }; if ($gp.GpuHigh) { $parts += 'GPU dedicada' }; if ($gp.Boost) { $parts += 'Boost' }; if ($gp.CloseApps) { $parts += 'cerrar apps' }; if ($gp.Overlay) { $parts += 'overlay' }
        $fso = $(if ($gp.NoFso) { ' · ⚠ pantalla completa exclusiva (el overlay no se verá)' } else { '' })
        $items += @{ Text = "Perfil de $($mine.Name)"; Sub = "Juego · $(if ($parts.Count) { $parts -join ', ' } else { 'todo desactivado' })$fso"; Checked = $true; Value = "game:$($mine.Id)|$($gp.Name)" }
    }
    if (@($cfg.BoostApps).Count) { $items += @{ Text = 'Apps que cierra el Modo Boost'; Sub = "MancoLab · $(@($cfg.BoostApps) -join ', ')"; Checked = $true; Value = 'boost' } }
    if ($cfg.Settings.Count) {
        $s = $cfg.Settings
        $acc = $(if ($s.Accent -and $script:ZenAccents.Contains([string]$s.Accent)) { $script:ZenAccents[[string]$s.Accent][0] } else { 'Grafito' })
        $items += @{ Text = 'Preferencias de MancoLab'; Sub = "MancoLab · tema $(if ($s.Theme -eq 'light') { 'claro' } elseif ($s.Theme -eq 'system') { 'igual que Windows' } else { 'oscuro' }), bordes $acc, vidrio $(if ($s.Glass) { 'sí' } else { 'no' }), animaciones $(if ($s.Animations -ne $false) { 'sí' } else { 'no' })"; Checked = $true; Value = 'prefs' }
    }
    if ($cfg.Dashboard) { $items += @{ Text = 'Diseño del panel'; Sub = 'MancoLab · orden, tamaño y módulos visibles del Panel'; Checked = $false; Value = 'dash' } }
    if ($items.Count -eq 0) { Show-ZenToast "No hay nada nuevo: ya tienes todo lo de esa configuración$(if ($skipNa.Count) { " (y $($skipNa.Count) ajuste(s) no están disponibles en tu PC)" })." 'info'; return }
    $nTw = @($items | Where-Object { $_.Value -like 'tw:*' }).Count
    $txt = "Exportada el $($cfg.Date) desde MancoLab $($cfg.App)$(if ($cfg.SourceCpu) { " (PC con $($cfg.SourceCpu))" }). Trae $nTw ajuste(s) nuevos para ti"
    if ($already) { $txt += "; $already ya los tienes activos" }
    if ($skipNa.Count) { $txt += "; $($skipNa.Count) no están disponibles en tu PC y se omiten" }
    $txt += '. Los ajustes delicados vienen desmarcados con su aviso: márcalos solo si estás de acuerdo.'
    Show-ZenDialog -Title 'Importar configuración' -Text $txt -Items $items -Ok 'Aplicar seleccionados' -Kind 'bolt' -Context $cfg -OnOk { param($c) Invoke-ZenConfigImport $c.Context @($c.Selected) }
}

function Invoke-ZenConfigImport($Cfg, [string[]]$Sel) {
    if (-not $Sel -or $Sel.Count -eq 0) { Show-ZenToast 'No elegiste nada para importar.' 'info'; return }
    $tw = @($Sel | Where-Object { $_ -like 'tw:*' } | ForEach-Object { $_.Substring(3) })
    $adv = @($tw | Where-Object { (Get-ZenTweak $_).Risk -eq 'Avanzado' })
    if ($adv.Count -and $script:Settings.ConfirmAdvanced) {
        # los avanzados piden una confirmación extra con «Entiendo los riesgos»
        $rows = @($adv | ForEach-Object { $t = Get-ZenTweak $_; $d = $script:ZenTweakDetails[$_]; , @($t.Name, $(if ($d) { $d.Risk } else { $t.Desc }), 'warn') })
        Show-ZenDialog -Title "Vas a activar $($adv.Count) ajuste(s) avanzado(s)" -Text 'Vienen de la configuración de tu amigo. Lee qué implican antes de seguir; todos se pueden revertir desde MancoLab.' -Details $rows `
            -Ack 'Entiendo los riesgos y quiero aplicarlos' -Ok 'Aplicar todo' -Cancel 'Sin los avanzados' -Kind 'danger' -Context @{ Cfg = $Cfg; Sel = $Sel } `
            -OnOk { param($c) Complete-ZenConfigImport $c.Cfg $c.Sel } `
            -OnCancel { param($c) Complete-ZenConfigImport $c.Cfg @($c.Sel | Where-Object { -not ($_ -like 'tw:*' -and (Get-ZenTweak $_.Substring(3)).Risk -eq 'Avanzado') }) }
        return
    }
    Complete-ZenConfigImport $Cfg $Sel
}

function Complete-ZenConfigImport($Cfg, [string[]]$Sel) {
    $done = @()
    if ($Sel -contains 'prefs') {
        foreach ($k in $script:ZenShareSettingKeys) { if ($Cfg.Settings.ContainsKey($k)) { $script:Settings[$k] = $Cfg.Settings[$k] } }
        $script:NoAnim = -not [bool]$script:Settings.Animations
        Set-ZenTheme ([string]$script:Settings.Theme)
        $map = @{ SetAutoUpd = 'AutoUpdate'; SetGlass = 'Glass'; SetAnim = 'Animations'; SetAssistant = 'AssistantVisible'; SetWatcher = 'GameWatcher'; SetRestore = 'RestorePointBeforeOptimize'; SetConfirmAdv = 'ConfirmAdvanced'; SetTimerStart = 'TimerOnStart' }
        foreach ($n in $map.Keys) { if ($ui[$n]) { $ui[$n].IsChecked = [bool]$script:Settings[$map[$n]] } }
        if ($ui.ToggleOverlay) { $ui.ToggleOverlay.IsChecked = [bool]$script:Settings.Overlay }
        $done += 'preferencias'
    }
    if ($Sel -contains 'dash' -and $Cfg.Dashboard) { $script:Settings.Dashboard = $Cfg.Dashboard; $script:Layout = Get-ZenLayout; Show-ZenDashboard; $done += 'panel' }
    if ($Sel -contains 'boost') { $script:Settings.BoostApps = @(@($script:Settings.BoostApps) + @($Cfg.BoostApps) | Where-Object { $_ } | Select-Object -Unique); $done += 'apps del Boost' }
    $gameErr = 0
    foreach ($v in @($Sel | Where-Object { $_ -like 'game:*' })) {
        $gid = ($v.Substring(5) -split '\|', 2)[0]
        $g = @($script:Games | Where-Object { $_.Id -eq $gid }) | Select-Object -First 1
        $gp = @($Cfg.Games | Where-Object { $_.Name -eq ($v -split '\|', 2)[1] }) | Select-Object -First 1
        if (-not $g -or -not $gp) { continue }
        $g.Profile.Boost = [bool]$gp.Boost; $g.Profile.CloseApps = [bool]$gp.CloseApps; $g.Profile.Overlay = [bool]$gp.Overlay
        if ($script:IsAdmin) { foreach ($f in 'HighPriority', 'GpuHigh', 'NoFso') { try { Set-ZenGameFlag $g.Path $f ([bool]$gp[$f]) } catch { $gameErr++ } } }
        $done += "perfil de $($g.Name)"
    }
    if (@($Sel | Where-Object { $_ -like 'game:*' }).Count) { Save-ZenGamesUi }
    Save-ZenJson 'settings.json' $script:Settings
    $tw = @($Sel | Where-Object { $_ -like 'tw:*' } | ForEach-Object { $_.Substring(3) })
    Write-ZenLog "Configuración importada: $(@($done) -join ', ')$(if ($tw.Count) { " y $($tw.Count) ajuste(s)" })" 'ok'
    if ($tw.Count) {
        if (-not $script:IsAdmin) { Show-ZenToast 'Preferencias importadas. Para aplicar los ajustes de Windows abre MancoLab como administrador e importa de nuevo.' 'warn'; return }
        Start-ZenBatch -Ids $tw -Apply $true -Title 'Importando configuración' -RestorePoint ([bool]$script:Settings.RestorePointBeforeOptimize)
    } else { Show-ZenToast "Importado: $(@($done) -join ', ')." 'ok' }
    if ($gameErr) { Show-ZenToast 'Algunos perfiles de juego no se pudieron escribir en el registro.' 'warn' }
    $ui.ImportText.Text = ''
}

# ============================================================================= actualizaciones
function Set-ZenUpdStatus([string]$Text) { $ui.UpdStatus.Text = "Tienes la versión $($script:ZenVersion). $Text".Trim() }

function Initialize-ZenUpdates {
    # restos de la actualización anterior
    if ($env:MANCOLAB_EXE) { Remove-Item -LiteralPath "$($env:MANCOLAB_EXE).old" -Force -ErrorAction SilentlyContinue }
    $cfg = Get-ZenUpdateConfig
    if (-not $cfg.Repo) { Set-ZenUpdStatus 'Las actualizaciones automáticas todavía no están configuradas (falta el repositorio de GitHub en src\update.json).'; $ui.BtnUpdCheck.IsEnabled = $false; return }
    Set-ZenUpdStatus "Se publican en github.com/$($cfg.Repo)."
    if (-not $script:Settings.AutoUpdate -or $script:PreviewMode) { return }
    # se busca SIEMPRE al abrir (a los pocos segundos, para no retrasar el arranque) y después
    # cada 4 horas mientras MancoLab siga abierto (por ejemplo si arranca con Windows)
    $script:UpdTimer = New-Object Windows.Threading.DispatcherTimer
    $script:UpdTimer.Interval = [TimeSpan]::FromSeconds(8)
    $script:UpdTimer.Add_Tick({
            $script:UpdTimer.Interval = [TimeSpan]::FromHours(4)
            if ($script:Settings.AutoUpdate -and -not $script:UpdInfo) { Start-ZenUpdateCheck -Quiet }
        })
    $script:UpdTimer.Start()
}

function Start-ZenUpdateCheck([switch]$Quiet) {
    $cfg = Get-ZenUpdateConfig
    if (-not $cfg.Repo -or $script:UpdBusy) { return }
    $script:UpdBusy = $true; $ui.BtnUpdCheck.IsEnabled = $false
    Set-ZenUpdStatus 'Buscando actualizaciones…'
    Start-ZenJob -Quiet:$Quiet -Label 'Buscar actualizaciones' -Arguments @($cfg.Repo, [string]$cfg.Api, $script:ZenVersion) -Context @{ Quiet = [bool]$Quiet } -Work {
        param($repo, $api, $cur)
        $r = Get-ZenLatestRelease $repo $api
        # si hay varias versiones nuevas, se juntan las novedades de todas
        if ($r -and (Test-ZenNewerVersion $r.Version $cur)) { try { $r.AllNotes = Get-ZenReleaseNotesSince $repo $cur $api } catch { } }
        $r
    } -OnDone {
        param($r, $err, $ctx)
        $script:UpdBusy = $false; $ui.BtnUpdCheck.IsEnabled = $true
        $script:Settings.LastUpdateCheck = (Get-Date).ToString('o'); Save-ZenJson 'settings.json' $script:Settings
        if (-not $r) {
            if ("$err" -match '404') {
                Set-ZenUpdStatus 'Todavía no hay versiones publicadas en GitHub.'
                if (-not $ctx.Quiet) { Show-ZenToast 'Todavía no hay versiones publicadas.' 'info' }
            } else {
                Set-ZenUpdStatus "No se pudo consultar GitHub ($err)."
                if (-not $ctx.Quiet) { Show-ZenToast 'No se pudo buscar actualizaciones. ¿Hay internet?' 'warn' }
            }
            return
        }
        if (Test-ZenNewerVersion $r.Version $script:ZenVersion) {
            $script:UpdInfo = $r
            Update-ZenUpdPill
            Set-ZenUpdStatus "Hay una versión nueva: $($r.Version)."
            $ui.BtnUpdText.Text = "Actualizar a $($r.Version)"
            if ($script:Session) { Show-ZenToast "MancoLab $($r.Version) disponible: actualiza en Ajustes cuando termines de jugar." 'info' }
            else { Show-ZenUpdateDialog $r }
        } else {
            Set-ZenUpdStatus 'Es la última.'
            if (-not $ctx.Quiet) { Show-ZenToast 'MancoLab está actualizado.' 'ok' }
        }
    }
}

function Show-ZenUpdateDialog($Info) {
    $notes = $(if ($Info.AllNotes) { [string]$Info.AllNotes } else { ConvertFrom-ZenReleaseMarkdown ([string]$Info.Notes) })
    if ($notes.Length -gt 1800) { $notes = $notes.Substring(0, 1800).TrimEnd() + '…' }
    $rows = @()
    if ($notes) { $rows += , @('Novedades', $notes, 'feel') }
    $rows += , @('Qué va a pasar', 'Se descarga el nuevo MancoLab.exe, se reemplaza el actual y la app se vuelve a abrir. Tus ajustes, copias de seguridad, juegos y configuración se conservan.', 'what')
    $rows += , @('Seguridad', 'Se descarga solo desde la página oficial de GitHub del proyecto y se comprueba su huella SHA-256 antes de instalarlo. Si no coincide, se descarta.', 'ok')
    $mb = $(if ($Info.Size) { ' ({0:N1} MB)' -f ($Info.Size / 1MB) } else { '' })
    Show-ZenDialog -Title "MancoLab $($Info.Version) disponible" -Text "Tienes la versión $($script:ZenVersion).$mb" -Details $rows `
        -Ok 'Actualizar ahora' -Cancel 'Más tarde' -Kind 'info' -Context $Info -OnOk { param($i) Start-ZenUpdateInstall $i }
}

# Novedades acumuladas desde $From (la versión que se tenía antes). Sin $From: historial completo.
function Show-ZenWhatsNew([string]$From) {
    $entries = @($(if ($From) { Get-ZenChangesSince $From } else { $script:ZenChangelog }))
    if (-not $entries.Count) { return }
    $rows = @()
    $first = $true
    foreach ($e in $entries) {
        $label = $(if ($e.Version -eq $script:ZenVersion) { "Versión $($e.Version) · la que tienes ahora" } else { "Versión $($e.Version)" })
        $rows += , @($label, (($e.Items | ForEach-Object { "• $_" }) -join "`n"), $(if ($first) { 'ok' } else { 'feel' }))
        $first = $false
    }
    if ($From) {
        $n = $entries.Count
        $txt = $(if ($n -gt 1) { "Venías de la versión $From y desde entonces salieron $n versiones. Esto es todo lo nuevo:" } else { "Venías de la versión $From. Esto es lo nuevo:" })
        Show-ZenDialog -Title "MancoLab se actualizó a la $($script:ZenVersion)" -Text $txt -Details $rows -Ok 'Entendido' -Cancel '' -Kind 'ok'
    } else {
        Show-ZenDialog -Title 'Novedades de MancoLab' -Text "Tienes la versión $($script:ZenVersion). Esto cambió en cada versión:" -Details $rows -Ok 'Cerrar' -Cancel '' -Kind 'info'
    }
}

function Start-ZenUpdateInstall($Info) {
    if ($script:Session) { Show-ZenToast 'Termina tu partida antes de actualizar.' 'warn'; return }
    $ui.BtnUpdCheck.IsEnabled = $false
    Show-ZenToast "Descargando MancoLab $($Info.Version)…" 'info'
    Start-ZenJob -Label 'Descargando actualización' -Arguments @(, $Info) -Context $Info -Work { param($i) Save-ZenUpdate $i } -OnDone {
        param($path, $err, $info)
        $ZenSync.UpdStep = $null
        $ui.BtnUpdCheck.IsEnabled = $true
        if (-not $path -or -not (Test-Path -LiteralPath ([string]$path))) { Set-ZenUpdStatus "La actualización falló: $err"; Show-ZenToast "No se pudo actualizar: $err" 'error'; return }
        $cur = $env:MANCOLAB_EXE
        if (-not $cur -or -not (Test-Path -LiteralPath $cur)) {
            # abierto desde los scripts (no desde el .exe): se deja el .exe nuevo a mano
            Set-ZenUpdStatus "Descargada la $($info.Version): usa ese MancoLab.exe."
            Start-Process explorer.exe "/select,`"$path`""
            return
        }
        $r = Invoke-ZenExeSwap $cur ([string]$path)
        if (-not $r.Ok) { Set-ZenUpdStatus "No se pudo reemplazar el archivo: $($r.Error)"; Show-ZenToast "No se pudo reemplazar MancoLab.exe: $($r.Error)" 'error'; return }
        Write-ZenLog "Actualizado a MancoLab $($info.Version). Reiniciando…" 'ok'
        Invoke-ZenLogDrain
        Start-Process -FilePath $cur
        $window.Close()
    }
}

function Set-ZenAutostart([bool]$On) {
    try { Unregister-ScheduledTask -TaskName $script:ZenAutostartTask -Confirm:$false -ErrorAction SilentlyContinue } catch { }
    if (-not $On) { return }
    $exe = $(if ($env:MANCOLAB_EXE -and (Test-Path -LiteralPath $env:MANCOLAB_EXE)) { $env:MANCOLAB_EXE } else { $null })
    if ($exe) { $action = New-ScheduledTaskAction -Execute $exe -Argument '-minimized' }
    else { $action = New-ScheduledTaskAction -Execute (Join-Path $PSHOME 'powershell.exe') -Argument "-NoProfile -ExecutionPolicy Bypass -STA -WindowStyle Hidden -File `"$(Join-Path $ZenRoot 'MancoLab.ps1')`" -Minimized" }
    $trigger = New-ScheduledTaskTrigger -AtLogOn -User "$env:USERDOMAIN\$env:USERNAME"
    $principal = New-ScheduledTaskPrincipal -UserId "$env:USERDOMAIN\$env:USERNAME" -LogonType Interactive -RunLevel Highest
    $settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit ([TimeSpan]::Zero)
    Register-ScheduledTask -TaskName $script:ZenAutostartTask -Action $action -Trigger $trigger -Principal $principal -Settings $settings -Force -ErrorAction Stop | Out-Null
}
