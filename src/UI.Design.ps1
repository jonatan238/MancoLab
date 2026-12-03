# =============================================================================
#  MancoLab - Sistema de diseño (Etapa 3)
#  · Nivel de información: Simple / Avanzado (mismos datos, distinto detalle)
#  · Estados estándar con icono + texto + color (nunca solo color)
#  · Explicaciones reutilizables: qué es, para qué sirve, por qué importa, consecuencias, qué hacer
#  Ver docs\DISENO.md para cómo usarlo en módulos nuevos.
# =============================================================================

# ----------------------------------------------------------------------------- nivel de información
function Test-ZenAdvanced { return ([string]$script:Settings.InfoMode -eq 'advanced') }

# Funciones que redibujan su contenido al cambiar de nivel (cada módulo añade la suya)
$script:InfoModeHooks = New-Object System.Collections.ArrayList

function Set-ZenInfoMode([string]$Mode) {
    if ($Mode -notin 'simple', 'advanced') { return }
    $script:Settings.InfoMode = $Mode; Save-ZenJson 'settings.json' $script:Settings
    Update-ZenInfoMode
    Show-ZenToast $(if ($Mode -eq 'advanced') { 'Modo avanzado: verás todas las cifras y detalles técnicos.' } else { 'Modo simple: explicaciones cortas y lo importante primero.' }) 'info'
}

# Elementos con Tag="only:adv" solo se ven en avanzado; con Tag="only:simple", solo en simple
# (marcas con prefijo para no chocar con otros Tag, como los del selector de nivel)
function Update-ZenInfoMode {
    $adv = Test-ZenAdvanced
    $walk = {
        param($el)
        if ($el -is [Windows.FrameworkElement]) {
            if ([string]$el.Tag -eq 'only:adv') { $el.Visibility = $(if ($adv) { 'Visible' } else { 'Collapsed' }) }
            elseif ([string]$el.Tag -eq 'only:simple') { $el.Visibility = $(if ($adv) { 'Collapsed' } else { 'Visible' }) }
        }
        if ($el -is [Windows.DependencyObject]) { foreach ($c in [Windows.LogicalTreeHelper]::GetChildren($el)) { if ($c -is [Windows.DependencyObject]) { & $walk $c } } }
    }
    if ($window) { & $walk $window }
    foreach ($h in @($script:InfoModeHooks)) { try { & $h } catch { Write-ZenLog "Nivel de información: $($_.Exception.Message)" 'warn' } }
}

# ----------------------------------------------------------------------------- estados estándar
$script:ZenStates = [ordered]@{
    ok          = @{ Icon = 'E73E'; Brush = 'OkBrush'; Label = 'Correcto' }
    warn        = @{ Icon = 'E7BA'; Brush = 'WarnBrush'; Label = 'Atención' }
    problem     = @{ Icon = 'E783'; Brush = 'ErrBrush'; Label = 'Problema detectado' }
    nodata      = @{ Icon = 'E9CE'; Brush = 'Text3Brush'; Label = 'Información insuficiente' }
    unsupported = @{ Icon = 'E711'; Brush = 'Text3Brush'; Label = 'No compatible' }
    progress    = @{ Icon = 'E895'; Brush = 'Text2Brush'; Label = 'En curso' }
    done        = @{ Icon = 'E930'; Brush = 'OkBrush'; Label = 'Completado' }
    error       = @{ Icon = 'EA39'; Brush = 'ErrBrush'; Label = 'Error' }
}

# Insignia de estado: icono + texto (el color nunca es la única señal)
function New-ZenStatusBadge([string]$State, [string]$Text = '') {
    $s = $script:ZenStates[$State]; if (-not $s) { $s = $script:ZenStates.nodata }
    if (-not $Text) { $Text = $s.Label }
    New-ZenUi @"
<StackPanel Orientation="Horizontal" ToolTip="$(X $s.Label)">
  <TextBlock Text="&#x$($s.Icon);" FontFamily="{DynamicResource IconFont}" FontSize="12" Foreground="{DynamicResource $($s.Brush)}" VerticalAlignment="Center" Margin="0,0,6,0"/>
  <TextBlock Text="$(X $Text)" FontSize="12" Foreground="{DynamicResource $($s.Brush)}" VerticalAlignment="Center" TextWrapping="Wrap"/>
</StackPanel>
"@
}

# ----------------------------------------------------------------------------- explicaciones
# Cada una responde: qué es · para qué sirve · por qué debería importarte · consecuencias · qué puedo hacer.
# Tech = detalle para el modo avanzado.
$script:ZenExplain = @{
    health      = @{ Title = 'Estado del PC'; What = 'Una nota de 0 a 100 que resume los problemas que MancoLab encontró en tu PC.'; For = 'Saber de un vistazo si hay algo que revisar.'; Matters = 'Cada problema real (un driver que falta, temperaturas altas, poco espacio…) puede quitarte rendimiento o estabilidad.'; Consequence = 'No sube por aplicar más ajustes: solo baja con problemas detectados.'; Action = 'Si no está en 100, abre Diagnóstico y mira qué baja la nota.'; Tech = '100 − 15 por cada error − 6 por cada aviso del diagnóstico. Sin diagnóstico no se muestra nota.' }
    cpu         = @{ Title = 'Uso del procesador'; What = 'Cuánto está trabajando tu procesador ahora mismo, en porcentaje.'; For = 'Ver si el procesador da abasto con lo que estás haciendo.'; Matters = 'Si va al 100 % mientras juegas, puede estar frenando a la gráfica y limitando tus FPS.'; Consequence = 'Un uso alto no es malo por sí solo: solo importa si la gráfica queda esperando.'; Action = 'Cierra programas de fondo pesados. Para saber si limita tus FPS, juega con MancoLab abierto y mira el diagnóstico de la partida.'; Tech = 'Media de todos los hilos (NtQuerySystemInformation). El cuello de botella se decide en partida con uso de GPU < 85 % y CPU alta.' }
    gpu         = @{ Title = 'Uso de la tarjeta gráfica'; What = 'Cuánto está trabajando la gráfica, en porcentaje.'; For = 'Saber si la gráfica es la que pone el límite a tus FPS.'; Matters = 'En un juego, lo ideal es que la gráfica vaya cerca del 95-100 %: significa que la aprovechas entera.'; Consequence = 'Si va baja mientras juegas sin límite de FPS, algo la está frenando (normalmente el procesador).'; Action = 'Si la gráfica va baja en partida, revisa el procesador y los programas de fondo.'; Tech = 'NVIDIA: nvidia-smi. Otras marcas: contadores de Windows «GPU Engine» (motor 3D).' }
    ram         = @{ Title = 'Memoria RAM'; What = 'La memoria de trabajo de Windows y los programas.'; For = 'Saber si tienes memoria suficiente para jugar sin que Windows use el disco.'; Matters = 'Si se llena, Windows usa el disco como memoria y aparecen tirones.'; Consequence = 'La «caché en espera» no es memoria perdida: Windows la reutiliza al instante. Vaciarla sin motivo empeora las cosas.'; Action = 'Si se llena en partida, cierra el navegador y programas pesados. MancoLab solo libera la caché cuando de verdad hace falta.'; Tech = 'Disponible, libre, en espera, comprometida y lecturas del disco (páginas/s). Ver el veredicto de memoria.' }
    vram        = @{ Title = 'Memoria de la gráfica (VRAM)'; What = 'La memoria propia de la tarjeta gráfica, donde se guardan texturas y efectos.'; For = 'Saber si la calidad de texturas que usas entra en tu gráfica.'; Matters = 'Si se llena, el juego tiene que traer texturas de la RAM y aparecen tirones.'; Consequence = 'Es normal que los juegos la usen casi entera: lo preocupante es pasarse.'; Action = 'Si ves tirones con la VRAM llena, baja la calidad de texturas un nivel.'; Tech = 'NVIDIA: nvidia-smi. Otras marcas: contador «GPU Adapter Memory» (memoria dedicada) y tamaño del registro del driver.' }
    disk        = @{ Title = 'Disco del sistema'; What = 'Cuánto espacio queda en el disco donde está Windows.'; For = 'Evitar que Windows y los juegos se queden sin sitio.'; Matters = 'Con muy poco espacio, Windows no puede actualizarse ni usar bien la memoria virtual, y los SSD van más lentos.'; Consequence = 'Por debajo del 10 % libre empiezan los problemas.'; Action = 'Usa Limpieza o desinstala lo que no uses.'; Tech = 'Espacio libre de la unidad del sistema (Win32_LogicalDisk).' }
    gputemp     = @{ Title = 'Temperatura de la gráfica'; What = 'A cuántos grados funciona la tarjeta gráfica.'; For = 'Detectar si se calienta tanto que baja su velocidad.'; Matters = 'Por encima de ~83-87 °C muchas gráficas bajan la velocidad para protegerse y pierdes FPS.'; Consequence = 'Una gráfica caliente de forma continua también envejece antes.'; Action = 'Limpia el polvo, mejora la ventilación de la caja o ajusta la curva de ventiladores.'; Tech = 'NVIDIA: nvidia-smi (también motivo de bajada de velocidad). Otras marcas: no disponible sin el software del fabricante.' }
    cputemp     = @{ Title = 'Temperatura del procesador'; What = 'A cuántos grados funciona el procesador.'; For = 'Detectar si se calienta tanto que baja su velocidad.'; Matters = 'Por encima de ~90 °C el procesador baja su velocidad y pierdes FPS.'; Consequence = 'Windows no la muestra de forma fiable: muchas veces no hay dato.'; Action = 'Si no ves la temperatura, abre LibreHardwareMonitor y MancoLab la leerá de ahí.'; Tech = 'LibreHardwareMonitor/OpenHardwareMonitor (WMI) o zonas térmicas ACPI si la placa las expone.' }
    fps         = @{ Title = 'FPS (imágenes por segundo)'; What = 'Cuántas imágenes por segundo muestra el juego.'; For = 'Medir la fluidez del juego.'; Matters = 'Más FPS = imagen más fluida y menos retraso entre lo que haces y lo que ves.'; Consequence = 'Por encima de la frecuencia de tu monitor sigue bajando el retraso, aunque no lo veas más fluido.'; Action = 'Para mejorarlos: baja ajustes gráficos, revisa el cuello de botella y prueba ajustes en el Laboratorio.'; Tech = 'Eventos de presentación de DirectX (DXGI/D3D9) por ETW, como PresentMon. Vulkan y OpenGL no se miden.' }
    low1        = @{ Title = '1 % bajos'; What = 'Los FPS en los peores momentos: el 1 % de imágenes más lentas.'; For = 'Medir los bajones, que es lo que de verdad se nota al jugar.'; Matters = 'Puedes tener muchos FPS de media y aun así notar el juego trabado si los 1 % bajos son bajos.'; Consequence = 'Cuanto más cerca de la media, más estable se siente el juego.'; Action = 'Si son muy bajos respecto a la media, busca tirones: programas de fondo, RAM llena o temperaturas.'; Tech = 'Percentil 99 del tiempo de fotograma, convertido a FPS.' }
    frametime   = @{ Title = 'Tiempo de fotograma'; What = 'Cuánto tarda en salir cada imagen, en milisegundos.'; For = 'Ver si las imágenes salen a ritmo parejo.'; Matters = 'Un ritmo irregular se siente como tirones aunque los FPS sean altos.'; Consequence = 'A 144 FPS, cada imagen tarda unos 7 ms.'; Action = 'Si ves picos, revisa la sección de tirones de la partida.'; Tech = '1000 / FPS. Desviación estándar del tiempo de fotograma en el Laboratorio.' }
    stutter     = @{ Title = 'Tirones'; What = 'Imágenes que tardan mucho más de lo normal: el juego «se traba» un instante.'; For = 'Detectar microcortes y qué los causó.'; Matters = 'Son lo que más se nota al jugar, más que una pequeña bajada de FPS.'; Consequence = 'MancoLab intenta decir qué programa estaba trabajando en ese momento.'; Action = 'Mira la causa más frecuente en el resumen de la partida.'; Tech = 'Fotograma > 2,5 × el típico, > típico + 12 ms y > 22 ms.' }
    ping        = @{ Title = 'Ping'; What = 'Lo que tarda un mensaje en ir y volver hasta un servidor.'; For = 'Medir el retraso de tu conexión.'; Matters = 'Con ping alto, lo que haces llega tarde al servidor del juego.'; Consequence = 'El ping al servidor del juego depende sobre todo de la distancia.'; Action = 'Usa cable en vez de Wi-Fi y evita descargas mientras juegas.'; Tech = 'ICMP a 1.1.1.1 y a la puerta de enlace (router).' }
    jitter      = @{ Title = 'Jitter'; What = 'Cuánto cambia el ping de un momento a otro.'; For = 'Saber si tu conexión es estable.'; Matters = 'Un jitter alto se nota como saltos o «teletransportes» en el juego.'; Consequence = 'Puede venir de la Wi-Fi o de la red de tu casa.'; Action = 'Prueba con cable. Si con cable sigue alto, puede ser el router o el proveedor.'; Tech = 'Variación media entre pings consecutivos.' }
    bufferbloat = @{ Title = 'Bufferbloat'; What = 'Cuánto sube tu ping cuando la conexión se usa a tope (descargas, streaming).'; For = 'Saber si tu conexión aguanta jugar mientras alguien descarga.'; Matters = 'Con bufferbloat alto, el juego va bien hasta que alguien de tu casa descarga algo.'; Consequence = 'Nota A+ o A: no hay problema. C o peor: se notará.'; Action = 'Activa SQM / QoS en tu router si lo tiene, o limita las descargas mientras juegas.'; Tech = 'Ping con carga real de descarga y subida (Cloudflare) menos ping en reposo. Válido solo con ≥ 2 Mbps de carga.' }
    evidence    = @{ Title = 'Evidencia de un ajuste'; What = 'Cuánto está comprobado que un ajuste sirve.'; For = 'Distinguir lo que funciona de verdad de los «mitos» de optimización.'; Matters = 'Muchos ajustes que circulan por internet no cambian nada o empeoran el juego.'; Consequence = 'Sólida: comprobado. Depende: según tu PC. Sin evidencia o experimental: no está demostrado.'; Action = 'Para saber si un ajuste te sirve a ti, pruébalo en el Laboratorio.'; Tech = 'Clasificación por ajuste en Tweaks.ps1 (solid, depends, none, experimental, harmful, nonperf).' }
    risk        = @{ Title = 'Riesgo de un ajuste'; What = 'Qué tan probable es que un ajuste cause algún problema.'; For = 'Decidir con información qué cambios hacer.'; Matters = 'Algunos ajustes pueden afectar funciones de Windows que usas.'; Consequence = 'Todos se pueden revertir: MancoLab guarda el valor original antes de cambiar nada.'; Action = 'Lee qué cambia y qué puedes perder antes de aplicar uno moderado o avanzado.'; Tech = 'Nivel 1 Seguro · 2 Moderado · 3 Avanzado (con confirmación).' }
    bottleneck  = @{ Title = 'Cuello de botella'; What = 'La pieza que pone el límite a tus FPS en un momento dado.'; For = 'Saber qué mejorar o ajustar.'; Matters = 'Mejorar otra pieza no sube los FPS si el límite está en otra parte.'; Consequence = 'Cambia según el juego, la escena y los ajustes gráficos: no es una etiqueta fija de tu PC.'; Action = 'Juega con MancoLab abierto: el resumen de la partida dice qué limitó y durante cuánto tiempo.'; Tech = 'Por muestra: GPU ≥ 95 % → GPU; GPU < 85 % con algún hilo de CPU saturado → CPU; con límite de FPS → límite.' }
}

function Show-ZenExplain([string]$Key) {
    $e = $script:ZenExplain[$Key]; if (-not $e) { return }
    $rows = @(
        @('Qué es', $e.What, 'what'),
        @('Para qué sirve', $e.For, 'what'),
        @('Por qué debería importarte', $e.Matters, 'feel'),
        @('A tener en cuenta', $e.Consequence, 'warn'),
        @('Qué puedes hacer', $e.Action, 'ok'))
    if ((Test-ZenAdvanced) -and $e.Tech) { $rows += , @('Detalle técnico', $e.Tech, 'what') }
    Show-ZenDialog -Title $e.Title -Text '' -Details $rows -Ok 'Entendido' -Cancel '' -Kind 'info'
}

# Botón pequeño «?» que abre la explicación. Uso: [void]$panel.Children.Add((New-ZenInfoButton 'fps'))
function New-ZenInfoButton([string]$Key, [string]$Margin = '6,0,0,0') {
    $b = New-ZenUi "<Button Style=`"{DynamicResource BtnSquare}`" Width=`"22`" Height=`"22`" FontSize=`"11`" Content=`"&#xE9CE;`" Margin=`"$Margin`" VerticalAlignment=`"Center`" Cursor=`"Hand`" ToolTip=`"¿Qué es esto?`"/>"
    $b.Tag = $Key
    Add-ZenClick $b { param($s) Show-ZenExplain ([string]$s.Tag) }
    return $b
}

# ----------------------------------------------------------------------------- inicio
function Initialize-ZenDesign {
    if (-not $script:Settings.InfoMode) { $script:Settings.InfoMode = 'simple' }
    # botones «?» puestos en el XAML con el nombre InfoBtn_<clave>
    foreach ($k in @($script:ZenExplain.Keys)) { $b = $window.FindName("InfoBtn_$k"); if ($b) { $b.Tag = $k; Add-ZenClick $b { param($s) Show-ZenExplain ([string]$s.Tag) } } }
    foreach ($n in 'InfoSimple', 'InfoAdv') {
        $rb = $window.FindName($n); if (-not $rb) { continue }
        $rb.IsChecked = ([string]$rb.Tag -eq [string]$script:Settings.InfoMode)
        $rb.Add_Checked({ param($s) if ([string]$s.Tag -ne [string]$script:Settings.InfoMode) { Set-ZenInfoMode ([string]$s.Tag) } })
    }
}
