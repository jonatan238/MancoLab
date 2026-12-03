# =============================================================================
#  MancoLab - Centro de ayuda (Etapa 10): primeros pasos, diccionario, preguntas frecuentes y seguridad
#  Todo el contenido sale de datos reales de MancoLab (las explicaciones son las mismas que los botones «?»).
# =============================================================================

$script:ZenFaq = @(
    @{ Q = '¿MancoLab me va a subir los FPS?'; A = 'Depende de tu PC. Muchos «trucos» de internet no cambian nada. MancoLab te dice qué ajustes tienen evidencia, y con el Laboratorio puedes comprobar en tu propio juego si un ajuste te sirve.' }
    @{ Q = '¿Puedo romper Windows con MancoLab?'; A = 'Cada ajuste guarda primero el valor original y comprueba después que quedó bien. Puedes revertir uno, una sección o todos desde Configuración → Revertir todo. Lo único que no se puede deshacer son las limpiezas de archivos y las desinstalaciones, y siempre se avisa antes.' }
    @{ Q = '¿Por qué el Laboratorio me pide repetir la prueba?'; A = 'Porque el juego varió más por sí solo que lo que cambió el ajuste: con esos datos no se puede decidir. Repite la prueba en el campo de tiro, mirando siempre el mismo punto, sin límite de FPS.' }
    @{ Q = '¿Qué es mejor: modo Equilibrado o Rendimiento máximo?'; A = 'Equilibrado aplica solo lo que tiene evidencia y le conviene a tu PC, sin tocar funciones que usas. Rendimiento máximo te ofrece todo lo compatible, incluso lo pequeño, y te enseña qué sacrificas antes de aplicarlo. Si no sabes cuál, empieza por Equilibrado.' }
    @{ Q = '¿Por qué no veo la temperatura del procesador?'; A = 'Windows no la entrega de forma fiable sin un driver especial. Si abres LibreHardwareMonitor (gratis), MancoLab la leerá de ahí.' }
    @{ Q = '¿Por qué no mide los FPS de mi juego?'; A = 'MancoLab mide juegos DirectX (la gran mayoría). Los juegos Vulkan u OpenGL todavía no se pueden medir. También necesita abrirse como administrador.' }
    @{ Q = '¿Envía mis datos a algún sitio?'; A = 'No hay telemetría: todo se guarda en tu PC. Solo se conecta a internet para buscar actualizaciones, para la prueba de velocidad de Red y si usas el asistente con IA.' }
    @{ Q = '¿Qué hago si algo va peor después de optimizar?'; A = 'Ve a Configuración → Revertir todo. Vuelve exactamente a los valores que tenía tu Windows. Después puedes probar los ajustes de uno en uno con el Laboratorio.' }
    @{ Q = '¿Me pueden banear en VALORANT u otro juego?'; A = 'No. MancoLab solo cambia opciones de Windows (registro, servicios, energía). No modifica archivos de juegos, no lee ni escribe su memoria, no se inyecta en ellos y nunca cierra antitrampas como Vanguard, EasyAntiCheat o BattlEye.' }
    @{ Q = 'Windows dice «Windows protegió su PC». ¿Es un virus?'; A = 'No. Es el aviso SmartScreen que aparece con programas nuevos que todavía no tienen firma digital de pago. Pulsa «Más información» → «Ejecutar de todas formas». Puedes comprobar que el archivo es el original con su huella SHA-256 publicada en GitHub.' }
    @{ Q = '¿Sirve en una notebook?'; A = 'Sí. MancoLab detecta si es portátil y no te recomienda ajustes que gastan más batería o calientan más. Con la notebook enchufada vas a notar más diferencia.' }
)

$script:ZenDiscordUrl = 'https://discord.gg/pEgjnVzAg'

# Abre el formulario de errores en GitHub con la versión y Windows ya completados y copia el registro reciente.
function Open-ZenBugReport {
    $cfg = Get-ZenUpdateConfig
    $repo = $(if ($cfg.Repo) { $cfg.Repo } else { 'jonatan238/MancoLab' })
    $win = ''
    if ($script:Inventory) { $o = $script:Inventory.Os; $win = "$($o.Caption) $($o.DisplayVersion) (compilación $($o.Build))".Trim() }
    $log = ''
    try { if (Test-Path -LiteralPath $script:LogFile) { $log = (@(Get-Content -LiteralPath $script:LogFile -Tail 60 -Encoding UTF8) -join "`r`n") } } catch { }
    # por las dudas se quitan las rutas personales del registro antes de copiarlo
    if ($env:USERPROFILE) { $log = $log -replace [regex]::Escape($env:USERPROFILE), '%USERPROFILE%' }
    try { Set-Clipboard -Value $log } catch { try { [Windows.Clipboard]::SetText($log) } catch { } }
    $q = "template=reporte-de-error.yml&version=$([uri]::EscapeDataString($script:ZenVersion))&windows=$([uri]::EscapeDataString($win))"
    Start-Process "https://github.com/$repo/issues/new?$q"
    Show-ZenToast 'Se abrió el formulario en GitHub. El registro de actividad quedó copiado: pégalo en el campo «Registro».' 'ok'
}

# Pasos del primer uso, con su estado real (hecho / pendiente)
function Get-ZenFirstSteps {
    $b = $null; try { $b = Read-ZenBackup } catch { }
    $applied = $(if ($b) { @($b.tweaks.Keys | Where-Object { $b.tweaks[$_].applied }).Count } else { 0 })
    $sessions = @($script:Games | ForEach-Object { @($_.Sessions) } | Where-Object { $_ }).Count
    return @(
        @{ Title = 'Revisa el diagnóstico'; Text = 'Qué está bien, qué conviene revisar y con qué prioridad.'; Done = [bool]$script:Diagnostics; Btn = 'Abrir diagnóstico'; Act = { Show-ZenPage 'diag' } }
        @{ Title = 'Optimiza en modo Equilibrado'; Text = 'Aplica solo lo que tiene evidencia y le conviene a tu PC. Todo se puede revertir.'; Done = ($applied -gt 0); Btn = 'Ir a Optimización'; Act = { Show-ZenPage 'optimize' } }
        @{ Title = 'Juega una partida con MancoLab abierto'; Text = 'Como administrador. Al cerrar el juego verás FPS, tirones y qué limitó tu PC.'; Done = ($sessions -gt 0); Btn = 'Ver tus juegos'; Act = { Show-ZenPage 'games' } }
        @{ Title = 'Prueba un ajuste en el Laboratorio'; Text = 'Comprueba en tu juego si un cambio te sirve de verdad.'; Done = (@(Get-ZenLabResults).Count -gt 0); Btn = 'Cómo hacer la prueba'; Act = { Show-ZenPage 'lab'; Show-ZenLabGuide } }
        @{ Title = 'Sabe cómo deshacer todo'; Text = 'Configuración → Revertir todo devuelve tu Windows a como estaba antes de MancoLab.'; Done = $false; Info = $true; Btn = 'Abrir Configuración'; Act = { Show-ZenPage 'settings' } }
    )
}

function Show-ZenHelpPage {
    if (-not $ui.HelpHost) { return }
    $ui.HelpHost.Children.Clear()
    [void]$ui.HelpHost.Children.Add((New-ZenUi @"
<StackPanel Margin="0,0,0,20">
  <TextBlock Text="Ayuda" Style="{DynamicResource H1}"/>
  <TextBlock Text="Aprende a usar MancoLab y a entender tu PC sin salir de aquí." Style="{DynamicResource Sub}"/>
</StackPanel>
"@))
    # primeros pasos
    $steps = @(Get-ZenFirstSteps); $done = @($steps | Where-Object { $_.Done }).Count
    $card = New-ZenUi @"
<Border Style="{DynamicResource Hero}" Margin="0,0,0,14">
  <StackPanel>
    $(New-ZenCardHeader 'E7C1' 'Primeros pasos' "$done de $(@($steps | Where-Object { -not $_.Info }).Count) hechos. Cinco pasos cortos para sacarle partido a MancoLab.")
    <StackPanel x:Name="Steps"/>
  </StackPanel>
</Border>
"@
    $i = 0
    foreach ($s in $steps) {
        $i++
        $row = New-ZenUi @"
<Grid Margin="0,0,0,10">
  <Grid.ColumnDefinitions><ColumnDefinition Width="30"/><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
  <TextBlock Text="$(if ($s.Done) { '&#xE73E;' } elseif ($s.Info) { '&#xE946;' } else { "$i" })" FontFamily="$(if ($s.Done -or $s.Info) { '{DynamicResource IconFont}' } else { 'Segoe UI' })" FontSize="13" Foreground="{DynamicResource $(if ($s.Done) { 'OkBrush' } else { 'Text2Brush' })}" VerticalAlignment="Center"/>
  <StackPanel Grid.Column="1" VerticalAlignment="Center">
    <TextBlock Text="$(X $s.Title)$(if ($s.Done) { ' · hecho' })" FontSize="13" FontWeight="SemiBold"/>
    <TextBlock Text="$(X $s.Text)" FontSize="12" Foreground="{DynamicResource Text2Brush}" TextWrapping="Wrap"/>
  </StackPanel>
  <Button x:Name="Go" Grid.Column="2" Style="{DynamicResource BtnSecondary}" Content="$(X $s.Btn)" VerticalAlignment="Center" Margin="12,0,0,0"/>
</Grid>
"@
        $go = $row.FindName('Go'); $go.Tag = $s.Act
        Add-ZenClick $go { param($b) & $b.Tag }
        [void]$card.FindName('Steps').Children.Add($row)
    }
    [void]$ui.HelpHost.Children.Add($card)

    # diccionario (mismas explicaciones que los botones «?»), con buscador
    $dict = New-ZenUi @"
<Border Style="{DynamicResource Card}" Margin="0,0,0,14">
  <StackPanel>
    $(New-ZenCardHeader 'E82D' 'Diccionario' 'Qué significa cada cosa que ves en MancoLab. Pulsa una para ver la explicación completa.')
    <TextBlock Text="Buscar" Style="{DynamicResource Label}" Margin="0,0,0,4"/><TextBox x:Name="DictSearch" Margin="0,0,0,10" ToolTip="Escribe una palabra, por ejemplo «tirones»"/>
    <WrapPanel x:Name="DictList"/>
  </StackPanel>
</Border>
"@
    $list = $dict.FindName('DictList'); $script:HelpDict = $list
    foreach ($k in @($script:ZenExplain.Keys | Sort-Object { $script:ZenExplain[$_].Title })) {
        $b = New-ZenUi "<Button Style=`"{DynamicResource BtnSecondary}`" Content=`"$(X $script:ZenExplain[$k].Title)`" Margin=`"0,0,6,6`"/>"
        $b.Tag = $k; Add-ZenClick $b { param($s) Show-ZenExplain ([string]$s.Tag) }
        [void]$list.Children.Add($b)
    }
    $dict.FindName('DictSearch').Add_TextChanged({
            param($s)
            $q = $s.Text.Trim().ToLower()
            foreach ($b in $script:HelpDict.Children) { $e = $script:ZenExplain[[string]$b.Tag]; $hit = (-not $q) -or ("$($e.Title) $($e.What)".ToLower().Contains($q)); $b.Visibility = $(if ($hit) { 'Visible' } else { 'Collapsed' }) }
        })
    [void]$ui.HelpHost.Children.Add($dict)

    # preguntas frecuentes (se despliegan al pulsar)
    $faq = New-ZenUi @"
<Border Style="{DynamicResource Card}" Margin="0,0,0,14">
  <StackPanel>
    $(New-ZenCardHeader 'E897' 'Preguntas frecuentes' 'Respuestas cortas a lo que más se pregunta.')
    <StackPanel x:Name="FaqList"/>
  </StackPanel>
</Border>
"@
    foreach ($f in $script:ZenFaq) {
        $q = New-ZenUi "<Button Style=`"{DynamicResource BtnGhost}`" HorizontalContentAlignment=`"Left`" Padding=`"0,6`"><StackPanel Orientation=`"Horizontal`"><TextBlock Text=`"&#xE76C;`" FontFamily=`"{DynamicResource IconFont}`" FontSize=`"10`" VerticalAlignment=`"Center`" Margin=`"0,0,10,0`"/><TextBlock Text=`"$(X $f.Q)`" FontSize=`"13`" FontWeight=`"SemiBold`" TextWrapping=`"Wrap`"/></StackPanel></Button>"
        $a = New-ZenUi "<TextBlock Text=`"$(X $f.A)`" FontSize=`"12.5`" Foreground=`"{DynamicResource Text2Brush}`" TextWrapping=`"Wrap`" Margin=`"20,0,0,10`" Visibility=`"Collapsed`"/>"
        $q.Tag = $a; Add-ZenClick $q { param($s) $s.Tag.Visibility = $(if ($s.Tag.Visibility -eq 'Visible') { 'Collapsed' } else { 'Visible' }) }
        [void]$faq.FindName('FaqList').Children.Add($q); [void]$faq.FindName('FaqList').Children.Add($a)
    }
    [void]$ui.HelpHost.Children.Add($faq)

    # seguridad y asistente
    $safe = New-ZenUi @"
<Grid Margin="0,0,0,14">
  <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="14"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
  <Border Style="{DynamicResource Card}">
    <StackPanel>
      $(New-ZenCardHeader 'E72E' 'Lo que MancoLab nunca hace' 'Para que sepas qué esperar.')
      <TextBlock FontSize="12.5" Foreground="{DynamicResource Text2Brush}" TextWrapping="Wrap" LineHeight="20" Text="· Cambiar la BIOS, voltajes o frecuencias.&#10;· Instalar drivers por su cuenta.&#10;· Aplicar un ajuste sin guardar antes el valor original.&#10;· Tocar archivos de juegos o antitrampas.&#10;· Enviar tus datos a ningún sitio (sin telemetría).&#10;· Prometer un porcentaje de FPS."/>
    </StackPanel>
  </Border>
  <Border Grid.Column="2" Style="{DynamicResource Card}">
    <StackPanel>
      $(New-ZenCardHeader 'E99A' 'Pregúntale al asistente' 'Te explica tu diagnóstico, tus partidas y tus resultados usando los datos reales de MancoLab.')
      <Button x:Name="BtnAsk" Style="{DynamicResource BtnPrimary}" Content="Abrir el asistente" HorizontalAlignment="Left"/>
    </StackPanel>
  </Border>
</Grid>
"@
    Add-ZenClick $safe.FindName('BtnAsk') { Open-ZenAssistant }
    [void]$ui.HelpHost.Children.Add($safe)

    # comunidad y reportar un error
    $bug = New-ZenUi @"
<Border Style="{DynamicResource Card}" Margin="0,0,0,14">
  <Grid>
    <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
    <StackPanel>
      $(New-ZenCardHeader 'E716' 'Comunidad y soporte' 'Pregunta, comparte tus resultados y entérate de las novedades en el Discord. Si algo falló, el formulario de errores se abre con tu versión y tu Windows ya completados y el registro copiado.')
    </StackPanel>
    <Button x:Name="BtnDiscord" Grid.Column="1" Style="{DynamicResource BtnPrimary}" Content="Unirse al Discord" VerticalAlignment="Center" Margin="12,0,0,0"/>
    <Button x:Name="BtnBug" Grid.Column="2" Style="{DynamicResource BtnSecondary}" Content="Reportar un error" VerticalAlignment="Center" Margin="8,0,0,0"/>
  </Grid>
</Border>
"@
    Add-ZenClick $bug.FindName('BtnDiscord') { Start-Process $script:ZenDiscordUrl }
    Add-ZenClick $bug.FindName('BtnBug') { Open-ZenBugReport }
    [void]$ui.HelpHost.Children.Add($bug)
}
