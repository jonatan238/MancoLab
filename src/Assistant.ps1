# =============================================================================
#  MancoLab - Asistente: entiende la consulta, analiza el equipo y propone
#  acciones concretas. Nada se ejecuta sin la aprobación del usuario.
#  Funciona 100 % local (reglas + datos del sistema), sin enviar nada a internet.
# =============================================================================

$script:ZenSystemProcs = 'System|Idle|Registry|smss|csrss|wininit|winlogon|services|lsass|svchost|dwm|fontdrvhost|Memory Compression|Secure System|audiodg|MsMpEng|NisSrv|SecurityHealthService|sihost|ctfmon|explorer|conhost|RuntimeBroker|SearchHost|StartMenuExperienceHost|ShellExperienceHost|TextInputHost|WmiPrvSE|taskhostw|dllhost|spoolsv|powershell|MancoLab|LsaIso|vmmem|Interrupts|WUDFHost|SgrmBroker|MpDefenderCoreService|nvcontainer|NVDisplay.Container|atiesrxx|amdfendrsr|vgc|vgk|vgtray'

function Remove-ZenAccents([string]$s) {
    $n = $s.Normalize([Text.NormalizationForm]::FormD)
    $sb = New-Object Text.StringBuilder
    foreach ($c in $n.ToCharArray()) { if ([Globalization.CharUnicodeInfo]::GetUnicodeCategory($c) -ne 'NonSpacingMark') { [void]$sb.Append($c) } }
    return $sb.ToString().ToLower()
}

function Get-ZenIntent([string]$Text) {
    $t = Remove-ZenAccents $Text
    $game = Get-ZenGameTipsKey $t
    $map = [ordered]@{
        stutter = 'tiron|stutter|congela|trab(a|o)|lagazo|microcorte|freez|se para|se tilda|tilda|inestable'
        fps     = 'fps|cuadros|frames|rendimiento en|para jugar|mejorar.*juego|juego.*mejor'
        latency = 'input lag|latencia del|retraso del (mouse|raton)|delay|responde tarde'
        cpu     = 'procesador|cpu|100 ?%'
        disk    = 'espacio|disco lleno|liberar.*(disco|gb)|almacenamiento|gb libres'
        boot    = 'arran(c|q)|al iniciar|inicio de windows|inicio lento|encend|bootea|prender|tarda en (abrir|iniciar|prender|arrancar)'
        ping    = 'ping|internet|conexion|wifi|red\b|online|desconect'
        temp    = 'temperatura|calient|grados|ventilador|sobrecalent|termic'
        ram     = '\bram\b|memoria'
        slow    = 'lent|pesad|se cuelga|tarda|va mal|no anda'
    }
    $intents = @()
    foreach ($k in $map.Keys) { if ($t -match $map[$k]) { $intents += $k } }
    if ($game -and -not ($intents -contains 'stutter') -and -not ($intents -contains 'fps')) { $intents = @('fps') + $intents }
    if ($intents.Count -eq 0) { $intents = @('help') }
    return @{ Intent = $intents[0]; All = $intents; Game = $game; Text = $Text }
}

function New-ZenAItem([string]$Title, [string]$Desc, [string]$Sev = 'med', $Action = $null, [string]$Label = 'Aplicar', [bool]$Checked = $true) {
    return @{ Title = $Title; Desc = $Desc; Severity = $Sev; Action = $Action; Label = $Label; Checked = $Checked }
}

function Get-ZenPendingTweaks($Ctx, [string[]]$Cats, [switch]$RecOnly) {
    $ids = @()
    foreach ($t in $script:ZenTweaks) {
        if ($Cats -and $Cats -notcontains $t.Cat) { continue }
        if ($RecOnly -and -not $t.Rec) { continue }
        if ($t.Risk -eq 'Avanzado') { continue }
        if ($t.CpuCaution -and $Ctx.Threads -le 4) { continue }
        if ($Ctx.States[$t.Id] -eq 'off') { $ids += $t.Id }
    }
    return $ids
}

function Get-ZenHogs($Ctx, [string]$Exclude = '', [int]$Top = 4, [string]$By = 'Cpu') {
    # 2.10: un solo bucle con índice (Group-Object + Measure-Object tardaban 20-50 ms cada 3 s en «En vivo»).
    # Mismo criterio que antes: -notmatch no distingue mayúsculas, por eso IgnoreCase.
    $sys = [regex]::new("^($script:ZenSystemProcs)$", 'IgnoreCase'); $ex = $(if ($Exclude) { [regex]::new($Exclude, 'IgnoreCase') })
    $idx = @{}; $list = New-Object Collections.Generic.List[object]   # (no llamarlo $by: choca con el parámetro $By)
    foreach ($p in @($Ctx.Procs)) {
        if (-not $p) { continue }
        $n = [string]$p.Name
        if ($sys.IsMatch($n) -or ($ex -and $ex.IsMatch($n))) { continue }
        $g = $idx[$n]
        if (-not $g) { $g = @{ Name = $n; Cpu = 0.0; Memory = 0.0 }; $idx[$n] = $g; $list.Add($g) }
        $g.Cpu += [double]$p.Cpu; $g.Memory += [double]$p.Memory
    }
    $items = $list.ToArray(); $keys = New-Object double[] $items.Length
    for ($i = 0; $i -lt $items.Length; $i++) { $keys[$i] = - [double]$items[$i][$By] }
    [Array]::Sort([Array]$keys, [Array]$items)   # el cast evita que PowerShell ordene una copia
    return @($items | Select-Object -First $Top)
}

# -----------------------------------------------------------------------------
#  Glosario local: explica términos sin internet (respaldo cuando la IA no está disponible).
#  Clave = expresión que se busca en la pregunta (sin tildes, en minúsculas).
# -----------------------------------------------------------------------------
$script:ZenGlossary = [ordered]@{
    'ping|latencia de red' = @('Ping', 'Es el tiempo que tarda un dato en ir de tu PC al servidor del juego y volver, en milisegundos (ms). Cuanto más bajo, antes llegan tus acciones al servidor: menos de 30 ms es excelente, 30-60 ms bien, más de 100 ms se nota el retraso. Depende sobre todo de la distancia al servidor y de tu conexión, no de los FPS.')
    'jitter' = @('Jitter', 'Es cuánto varía el ping de un momento a otro. Si el ping salta entre 20 y 80 ms, tienes mucho jitter y el juego se siente irregular (teletransportes, disparos que no registran). Lo ideal es menos de 5 ms. El Wi-Fi suele tener más jitter que el cable.')
    'perdida de paquetes|packet loss' = @('Pérdida de paquetes', 'Son datos que se pierden por el camino entre tu PC y el servidor. Aunque sea un 1-2 % provoca tirones, golpes que no cuentan y rubber-banding. Lo normal es 0 %. Suele venir del Wi-Fi, del router o del proveedor de internet.')
    '1 ?% ?low|1% bajos|uno por ciento' = @('1 % low (1 % bajos)', 'Es el promedio del 1 % de fotogramas más lentos de la partida. Muestra la fluidez real: puedes tener 200 FPS de media pero un 1 % low de 60, y entonces notarás tirones. Cuanto más cerca esté de la media, más suave se siente el juego.')
    'frametime|tiempo de fotograma' = @('Frametime', 'Es lo que tarda en dibujarse cada fotograma, en milisegundos. 144 FPS ≈ 6,9 ms por fotograma. Más importante que el número es que sea parejo: si salta (por ejemplo de 6 a 30 ms) se notan tirones aunque los FPS medios sean altos.')
    '\bfps\b|fotogramas por segundo' = @('FPS', 'Fotogramas por segundo: cuántas imágenes dibuja tu PC cada segundo. Más FPS = imagen más fluida y menos input lag. Lo ideal es llegar al menos a los Hz de tu monitor.')
    'input lag|retraso de entrada' = @('Input lag', 'Es el retraso entre que haces clic o mueves el mouse y ves la acción en pantalla. Lo suman el mouse, el PC (CPU y GPU), el juego y el monitor. Más FPS, NVIDIA Reflex y desactivar V-Sync lo reducen.')
    'xmp|expo|docp|d\.o\.c\.p' = @('XMP / EXPO / DOCP', 'Es un perfil guardado en tus memorias RAM que las hace funcionar a la velocidad anunciada (por ejemplo 3200 MHz) en lugar de la básica (2133-2666). Se activa en la BIOS: XMP en Intel, EXPO o DOCP en AMD. Puede dar entre un 5 % y un 20 % más de FPS. Con módulos de marcas distintas puede dar inestabilidad.')
    'dual channel|doble canal|single channel|canal simple|modo flex' = @('Dual channel', 'Es cuando la RAM usa dos canales a la vez: el procesador recibe el doble de datos por segundo. Se consigue con dos módulos iguales en las ranuras correctas (normalmente A2 y B2). Con un solo módulo funciona en canal simple y se pierden FPS, sobre todo en juegos que dependen de la CPU. MancoLab te dice en qué modo está tu RAM en «Componentes».')
    '\bvram\b|memoria de video' = @('VRAM', 'Es la memoria propia de la tarjeta gráfica, donde se guardan texturas y efectos. Si un juego pide más VRAM de la que tienes, aparecen tirones: baja la calidad de texturas.')
    'cuello de botella|bottleneck' = @('Cuello de botella', 'Es la pieza que limita a las demás. Si la CPU va al 100 % y la GPU al 50 %, la CPU es el cuello de botella: bajar gráficos casi no sube los FPS. Si la GPU va al 99 %, ella es el límite: bajar gráficos sí ayuda. MancoLab lo detecta en «En vivo».')
    'v-?sync|sincronizacion vertical' = @('V-Sync', 'Sincroniza los FPS con los Hz del monitor para evitar el «tearing» (la imagen cortada), pero añade mucho input lag. En juegos competitivos conviene desactivarlo y usar un límite de FPS o G-Sync/FreeSync.')
    'g-?sync|freesync|vrr' = @('G-Sync / FreeSync', 'Hacen que el monitor ajuste sus Hz a los FPS del juego: sin tearing y casi sin input lag extra. Se activan en el panel de NVIDIA/AMD y en el monitor.')
    '\bhz\b|hercios|tasa de refresco|frecuencia del monitor' = @('Hz (tasa de refresco)', 'Es cuántas veces por segundo se actualiza la imagen del monitor. Un monitor de 144 Hz puede mostrar hasta 144 FPS. Revisa en «Utilidades» que Windows no lo tenga a 60 Hz por error.')
    'dlss|fsr|xess|escalado' = @('DLSS / FSR / XeSS', 'Técnicas que dibujan el juego a menor resolución y lo reescalan con un algoritmo (o IA en el caso de DLSS). Dan muchos FPS con poca pérdida de calidad. «Calidad» o «Equilibrado» son buenos puntos de partida.')
    'generacion de fotogramas|frame gen' = @('Generación de fotogramas', 'Inventa fotogramas intermedios para mostrar más FPS, pero añade input lag. En juegos competitivos conviene desactivarla.')
    'shader' = @('Shaders y caché de shaders', 'Los shaders son los programitas que dibujan luces y efectos. La primera vez que los usa, el juego los «compila» y los guarda en una caché para no repetirlo. Borrar esa caché provoca tirones las primeras 2-3 partidas mientras se vuelven a compilar.')
    'reflex|anti-?lag' = @('NVIDIA Reflex / AMD Anti-Lag', 'Reducen la cola de fotogramas entre la CPU y la GPU para bajar el input lag varios milisegundos. Si el juego trae «Reflex: Activado + Boost», actívalo.')
    'temporizador|timer resolution' = @('Resolución del temporizador', 'Es cada cuánto Windows revisa sus tareas (por defecto cada 15,6 ms). Bajarla a 0,5 ms puede dar frametimes más estables, pero carga la CPU: en procesadores de 4 hilos puede causar tirones.')
    'hags|programacion de gpu' = @('HAGS (programación de GPU acelerada por hardware)', 'Deja que la tarjeta gráfica gestione su propia memoria en vez de Windows. Quita algo de carga a la CPU y es necesario para la generación de fotogramas de DLSS 3.')
    'modo juego|game mode' = @('Modo Juego de Windows', 'Hace que Windows priorice el juego abierto y evita que Windows Update instale cosas o muestre avisos mientras juegas.')
    'sysmain|superfetch' = @('SysMain (Superfetch)', 'Es un servicio de Windows que precarga en la RAM las apps que más usas para que abran más rápido. Con un SSD aporta poco y genera actividad de disco en segundo plano; con un disco duro (HDD) conviene dejarlo activado.')
    'hvci|vbs|integridad de memoria|aislamiento del nucleo' = @('Integridad de memoria (HVCI / VBS)', 'Es una protección de Windows que aísla el núcleo del sistema en una máquina virtual para frenar malware avanzado. Cuesta entre un 5 % y un 10 % de FPS. Desactivarla da rendimiento pero quita seguridad; algunos anticheats piden tenerla activada.')
    'nagle' = @('Algoritmo de Nagle', 'Es una función de red que agrupa paquetes pequeños para ahorrar ancho de banda, a costa de enviarlos un poco más tarde. Desactivarlo puede bajar unos milisegundos la latencia en algunos juegos.')
    '\bdns\b' = @('DNS', 'Es la «agenda» que traduce nombres como google.com a direcciones IP. Un DNS rápido hace que webs y launchers conecten antes, pero no cambia el ping dentro de una partida.')
    'throttling|estrangulamiento termico' = @('Throttling', 'Es cuando la CPU o la GPU bajan su velocidad para no sobrecalentarse o ahorrar energía. Provoca bajones de FPS. Se evita con buena ventilación y el plan de energía de alto rendimiento.')
    '\bbios\b|uefi' = @('BIOS / UEFI', 'Es el programa de la placa base que arranca antes que Windows. Ahí se activan cosas como XMP o la virtualización. Se entra pulsando Supr o F2 al encender el PC.')
    '\bssd\b|nvme|\bhdd\b|disco duro' = @('SSD, NVMe y HDD', 'El HDD es un disco mecánico (lento). El SSD no tiene partes móviles y es mucho más rápido; el NVMe es un SSD aún más rápido conectado directamente a la placa. Para jugar conviene tener Windows y los juegos en un SSD.')
    'overlay' = @('Overlay', 'Es una ventanita que se dibuja encima del juego, como el contador de FPS de MancoLab. Se ve en modo «ventana sin bordes»; en pantalla completa exclusiva Windows no deja mostrarla.')
    'pantalla completa exclusiva|sin bordes|borderless' = @('Pantalla completa vs. sin bordes', 'En pantalla completa exclusiva el juego controla la pantalla directamente: un poco menos de input lag, pero cambiar de ventana es más lento y no se ven overlays. En «ventana sin bordes» se ve todo y Alt+Tab es instantáneo.')
    'modo boost|boost' = @('Modo Boost de MancoLab', 'Al empezar a jugar cierra las apps que marcaste, activa el plan de máximo rendimiento, libera la RAM en espera, vacía el DNS y fija el temporizador. Al cerrar el juego todo vuelve a como estaba.')
    'punto de restauracion' = @('Punto de restauración', 'Es una «foto» de la configuración de Windows a la que puedes volver si algo sale mal. MancoLab crea uno antes de optimizar si tienes la opción activada.')
    'standby|memoria en espera' = @('Memoria en espera (standby)', 'Es RAM que Windows usa como caché de programas cerrados. Cuenta como disponible, pero en algunos PCs Windows tarda en liberarla y aparecen tirones; «Liberar RAM» la vacía.')
}

function Get-ZenGlossaryAnswer([string]$Query) {
    $q = (Remove-ZenAccents $Query).ToLower()
    $hits = @()
    foreach ($k in $script:ZenGlossary.Keys) { if ($q -match $k) { $hits += , $script:ZenGlossary[$k] } }
    # también los ajustes de MancoLab por su nombre (ej. «qué hace el sysmain», «desactivar transparencias»)
    $tw = @()
    foreach ($t in $script:ZenTweaks) {
        $words = @((Remove-ZenAccents $t.Name).ToLower() -split '[^a-z0-9]+' | Where-Object { $_.Length -ge 5 -and $_ -notmatch '^(desactivar|activar|quitar|maxima|maximo|windows|bloquear|eliminar|reducir|respuesta|prioridad|segundo|rendimiento)$' })
        if (@($words | Where-Object { $q -match "\b$([regex]::Escape($_))" }).Count -ge 1) { $tw += $t }
    }
    if ($hits.Count -eq 0 -and $tw.Count -eq 0) { return $null }
    return @{ Terms = @($hits | Select-Object -First 3); Tweaks = @($tw | Select-Object -First 2) }
}

function Get-ZenAssistantResponse($Query, $Ctx) {
    # preguntas de «qué es / qué significa / qué hace»: se responde con el glosario y el catálogo de ajustes
    $qn = (Remove-ZenAccents $Query).ToLower()
    $asksMeaning = ($qn -match 'que (es|son|significa|significan|hace|hacen)|para que sirve|significado|explica|que quiere decir|no entiendo|definicion')
    $gl = Get-ZenGlossaryAnswer $Query
    if ($gl -and ($asksMeaning -or (Get-ZenIntent $Query).Intent -eq 'help')) {
        $parts = @()
        foreach ($h in @($gl.Terms)) { $parts += "**$($h[0])**`n$($h[1])" }
        foreach ($t in @($gl.Tweaks)) {
            $st = switch ([string]$Ctx.States[$t.Id]) { 'on' { 'Lo tienes ACTIVADO.' } 'na' { 'No está disponible en tu PC.' } default { 'Lo tienes desactivado.' } }
            $d = $script:ZenTweakDetails[$t.Id]
            $txt = "**Ajuste «$($t.Name)»** (riesgo $($t.Risk.ToLower()))`n$($t.Desc)"
            if ($d) { $txt += "`nLo que debes saber: $($d.Risk)" }
            $parts += "$txt`n$st Lo encuentras en Ajustes → $($script:ZenCategories[$t.Cat].Title)."
        }
        return @{ Intent = 'glossary'; Game = $null; Text = ($parts -join "`n`n"); Rich = $true; Sections = @(); Tips = @(); Chips = @() }
    }
    $intent = Get-ZenIntent $Query
    $sections = New-Object System.Collections.ArrayList
    $tips = @()
    $text = ''
    $inv = $Ctx.Inv
    $memPct = [double]$Ctx.Mem[2]
    $gameName = $(if ($intent.Game) { $script:ZenGameTips[$intent.Game].Name } else { $null })

    switch ($intent.Intent) {
        # --------------------------------------------------------------------- FPS
        'fps' {
            $text = $(if ($gameName) { "Analicé tu equipo pensando en $gameName. Esto es lo que te recomiendo:" } else { 'Analicé tu equipo. Para subir los FPS te recomiendo:' })
            $items = @()
            $ids = Get-ZenPendingTweaks $Ctx @('fps', 'latency') -RecOnly
            if ($ids.Count) { $items += New-ZenAItem "Aplicar $($ids.Count) optimizaciones de FPS y latencia" ((@($ids | ForEach-Object { (Get-ZenTweak $_).Name }) | Select-Object -First 5) -join ' · ') 'high' @{ Type = 'tweaks'; Ids = $ids } }
            foreach ($m in @($inv.Displays)) { if ($m.MaxHz -gt $m.Hz + 1) { $items += New-ZenAItem "Subir el monitor a $($m.MaxHz) Hz" "Ahora funciona a $($m.Hz) Hz: estás viendo menos fotogramas de los que generas." 'high' @{ Type = 'refresh'; Device = $m.Device; Hz = $m.MaxHz } 'Subir Hz' } }
            foreach ($h in Get-ZenHogs $Ctx '' 3) { if ($h.Cpu -ge 4) { $items += New-ZenAItem "Cerrar $($h.Name)" ("Está usando {0:N0} % de CPU y {1} de RAM en segundo plano." -f $h.Cpu, (Format-ZenBytes $h.Memory)) 'med' @{ Type = 'kill'; Name = $h.Name } 'Cerrar' $false } }
            if ($memPct -ge 75) { $items += New-ZenAItem 'Liberar memoria RAM' ("La RAM está al {0:N0} %. Purgar la memoria standby evita tirones al cargar zonas nuevas." -f $memPct) 'med' @{ Type = 'ram' } 'Liberar' }
            if ($Ctx.States.HVCI -eq 'off' -and $inv.Security.Hvci) { $items += New-ZenAItem 'Desactivar Integridad de memoria (opcional)' 'Puede dar un 5-10 % más de FPS a cambio de menos protección del kernel. Decídelo tú.' 'low' @{ Type = 'tweaks'; Ids = @('HVCI') } 'Aplicar' $false }
            if ($gameName) {
                $g = @($Ctx.Games | Where-Object { $_.Name -match [regex]::Escape($gameName) -or (Remove-ZenAccents $_.Name) -match $script:ZenGameTips[$intent.Game].Match }) | Select-Object -First 1
                if ($g) { $items += New-ZenAItem "Usar el perfil de juego de $($g.Name)" 'Al abrirlo, MancoLab cerrará apps innecesarias, activará el Boost y medirá tus FPS automáticamente.' 'low' @{ Type = 'page'; Page = 'games' } 'Ver perfil' $false }
                else { $items += New-ZenAItem "Añadir $gameName a Juegos" 'Detecta tus juegos instalados para aplicar perfiles automáticos y medir FPS.' 'low' @{ Type = 'page'; Page = 'games' } 'Ir a Juegos' $false }
            }
            if ($items.Count -eq 0) { $items += New-ZenAItem 'Tu sistema ya está bien optimizado' 'No encontré nada importante que corregir en Windows. Lo que más impacta ahora son los ajustes dentro del juego.' 'info' }
            [void]$sections.Add(@{ Title = 'En tu PC'; Items = $items })
            $tips = Get-ZenGameTips $intent.Game $inv
        }
        # --------------------------------------------------------------------- TIRONES
        'stutter' {
            $text = 'Los tirones y congelones de 1 segundo casi nunca son falta de potencia: suelen ser cachés, memoria o algo en segundo plano. Revisé esto:'
            $items = @()
            if ($Ctx.ShaderCleaned) { $items += New-ZenAItem 'Se borró la caché de shaders hace poco' 'Los juegos recompilan los shaders mientras juegas: es normal que haya tirones las primeras 2-3 partidas. Después desaparecen solos.' 'high' }
            if ($Ctx.Threads -le 4) {
                $bad = @('InterruptModeration', 'TimerRes') | Where-Object { $Ctx.States[$_] -eq 'on' }
                if ($bad) { $items += New-ZenAItem 'Revertir ajustes que cargan la CPU' "Tu CPU tiene $($Ctx.Threads) hilos. '$((@($bad | ForEach-Object { (Get-ZenTweak $_).Name })) -join "' y '")' aumentan las interrupciones y pueden causar microcortes." 'high' @{ Type = 'revert'; Ids = @($bad) } 'Revertir' }
            }
            if ($memPct -ge 70) { $items += New-ZenAItem 'Purgar la memoria standby' ("RAM al {0:N0} %: cuando se llena, Windows libera memoria en plena partida y se nota como un tirón." -f $memPct) 'high' @{ Type = 'ram' } 'Liberar' }
            foreach ($h in Get-ZenHogs $Ctx '' 3) { if ($h.Cpu -ge 3) { $items += New-ZenAItem "Cerrar $($h.Name)" ("Consume {0:N0} % de CPU en segundo plano." -f $h.Cpu) 'med' @{ Type = 'kill'; Name = $h.Name } 'Cerrar' $false } }
            $sys = @($inv.Disks) | Where-Object { $_.IsSystem } | Select-Object -First 1
            if ($sys -and $sys.Media -eq 'HDD') { $items += New-ZenAItem 'El juego carga desde un disco mecánico' 'Los HDD provocan tirones al cargar texturas. Mover el juego a un SSD es la solución definitiva.' 'med' }
            $ids = @('GameDVR', 'GamesPriority', 'PowerThrottling', 'UltimatePower') | Where-Object { $Ctx.States[$_] -eq 'off' }
            if ($ids) { $items += New-ZenAItem 'Activar ajustes anti-tirones' ((@($ids | ForEach-Object { (Get-ZenTweak $_).Name })) -join ' · ') 'med' @{ Type = 'tweaks'; Ids = @($ids) } }
            $g = @($inv.Gpus) | Select-Object -First 1
            if ($g -and $g.DriverAgeDays -gt 120) { $items += New-ZenAItem 'Actualiza el driver de la GPU' "Tu driver tiene $([int]($g.DriverAgeDays/30)) meses." 'med' @{ Type = 'driver' } 'Descargar' $false }
            if ($items.Count -eq 0) {
                $items += New-ZenAItem 'Windows no muestra causas evidentes ahora' 'La RAM, la CPU en segundo plano y los ajustes están bien. El tirón probablemente viene del juego (shaders, streaming de texturas) o de un límite de CPU en momentos puntuales.' 'info'
                $items += New-ZenAItem 'Mide una partida con MancoLab' 'Abre el juego con MancoLab en ejecución: la página En vivo te dirá tus 1 % bajos y si te limita la CPU o la GPU en cada momento.' 'low' @{ Type = 'page'; Page = 'live' } 'Ir a En vivo' $false
            }
            if ($Ctx.Threads -le 4) { $items += New-ZenAItem "Tu CPU tiene $($Ctx.Threads) hilos" 'En juegos competitivos es habitual que algún núcleo llegue al 100 % en peleas o cargas: eso se nota como microtirón. Limitar los FPS a tu mínimo estable lo suaviza mucho.' 'info' }
            [void]$sections.Add(@{ Title = 'Posibles causas'; Items = $items })
            $tips = @(
                @{ Setting = 'Límite de FPS'; Value = 'En tu mínimo estable'; Why = 'Si oscilan entre 120 y 200, limitar a ~140 da frametimes planos: se siente más fluido.' },
                @{ Setting = 'V-Sync del juego'; Value = 'Desactivado'; Why = 'Combinado con FPS por debajo del monitor produce saltos bruscos.' },
                @{ Setting = 'NVIDIA Reflex / AMD Anti-Lag'; Value = 'Activado'; Why = 'Reduce la cola de render y suaviza la respuesta.' },
                @{ Setting = 'Overlays (Discord, Xbox, NVIDIA)'; Value = 'Desactivados'; Why = 'Cada overlay se engancha al render del juego.' })
            if ($intent.Game) { $tips += Get-ZenGameTips $intent.Game $inv }
        }
        # --------------------------------------------------------------------- LATENCIA
        'latency' {
            $text = 'Para reducir el input lag revisé la cadena completa: mouse → Windows → juego → monitor.'
            $items = @()
            $ids = Get-ZenPendingTweaks $Ctx @('latency')
            if ($ids.Count) { $items += New-ZenAItem "Aplicar $($ids.Count) ajustes de input lag" ((@($ids | ForEach-Object { (Get-ZenTweak $_).Name })) -join ' · ') 'high' @{ Type = 'tweaks'; Ids = $ids } }
            foreach ($m in @($inv.Displays)) { if ($m.MaxHz -gt $m.Hz + 1) { $items += New-ZenAItem "Subir el monitor a $($m.MaxHz) Hz" 'Más Hz = menos latencia de pantalla.' 'high' @{ Type = 'refresh'; Device = $m.Device; Hz = $m.MaxHz } 'Subir Hz' } }
            if ($Ctx.States.HAGS -eq 'on' -and $Ctx.Threads -le 4) { $items += New-ZenAItem 'Probar sin HAGS' 'En algunos juegos competitivos (p. ej. VALORANT) la programación de GPU por hardware sube la latencia de render. Pruébalo y compara.' 'low' @{ Type = 'revert'; Ids = @('HAGS') } 'Revertir' $false }
            if ($items.Count -eq 0) { $items += New-ZenAItem 'Windows ya está ajustado para baja latencia' 'Lo siguiente está en el juego y el driver.' 'info' }
            [void]$sections.Add(@{ Title = 'En tu PC'; Items = $items })
            $tips = @(
                @{ Setting = 'NVIDIA Reflex'; Value = 'Activado + Boost'; Why = 'La mayor reducción de latencia disponible.' },
                @{ Setting = 'Modo de baja latencia (Panel NVIDIA)'; Value = 'Ultra (si el juego no tiene Reflex)'; Why = '' },
                @{ Setting = 'Modo de pantalla'; Value = 'Pantalla completa'; Why = '' },
                @{ Setting = 'Tasa de sondeo del mouse'; Value = '1000 Hz'; Why = 'Configúrala en el software del mouse.' })
        }
        # --------------------------------------------------------------------- CPU
        'cpu' {
            $cpuNow = [double]$Ctx.Cpu
            $text = ("Tu procesador está ahora al {0:N0} %. Estos son los responsables:" -f $cpuNow)
            $items = @()
            $known = @{ MsMpEng = 'Windows Defender analizando archivos. Suele bajar solo en unos minutos.'; SearchIndexer = 'La indexación de búsqueda de Windows.'; TiWorker = 'Windows Update instalando actualizaciones.'; TrustedInstaller = 'Windows Update instalando actualizaciones.'; CompatTelRunner = 'Telemetría de compatibilidad de Microsoft.'; WmiPrvSE = 'Consultas de sistema (a veces de programas de monitoreo).'; svchost = 'Servicios de Windows agrupados.' }
            $all = @($Ctx.Procs | Group-Object Name | ForEach-Object { @{ Name = $_.Name; Cpu = [double](($_.Group | ForEach-Object { $_.Cpu } | Measure-Object -Sum).Sum); Memory = [double](($_.Group | ForEach-Object { $_.Memory } | Measure-Object -Sum).Sum) } } | Where-Object { $_.Name -notin 'Idle', 'System' } | Sort-Object { - $_.Cpu } | Select-Object -First 6)
            foreach ($p in $all) {
                if ($p.Cpu -lt 2) { continue }
                $desc = ("{0:N0} % de CPU · {1} de RAM." -f $p.Cpu, (Format-ZenBytes $p.Memory))
                if ($known.ContainsKey($p.Name)) { $desc += ' ' + $known[$p.Name] }
                if ($p.Name -match "^($script:ZenSystemProcs)$") { $items += New-ZenAItem $p.Name $desc 'info' }
                else { $items += New-ZenAItem "Cerrar $($p.Name)" $desc 'med' @{ Type = 'kill'; Name = $p.Name } 'Cerrar' $false }
            }
            if ($all | Where-Object { $_.Name -eq 'MsMpEng' -and $_.Cpu -ge 10 }) { $items += New-ZenAItem 'Defender está analizando' 'Si pasa a menudo mientras juegas, añade la carpeta de tus juegos a las exclusiones de Windows Security.' 'low' @{ Type = 'url'; Url = 'windowsdefender://threatsettings' } 'Abrir' $false }
            $ids = @('Telemetry', 'SvcSearch', 'BackgroundApps') | Where-Object { $Ctx.States[$_] -eq 'off' }
            if ($ids) { $items += New-ZenAItem 'Reducir procesos de Windows en segundo plano' ((@($ids | ForEach-Object { (Get-ZenTweak $_).Name })) -join ' · ') 'med' @{ Type = 'tweaks'; Ids = @($ids) } }
            if ($cpuNow -lt 30 -and $items.Count -le 1) { $items += New-ZenAItem 'Ahora mismo la CPU está tranquila' 'Si ves picos al 100 %, vuelve a preguntarme en ese momento o mira la página Procesos.' 'info' @{ Type = 'page'; Page = 'processes' } 'Ver procesos' $false }
            [void]$sections.Add(@{ Title = 'Consumo actual'; Items = $items })
        }
        # --------------------------------------------------------------------- DISCO
        'disk' {
            $c = @($inv.Volumes) | Where-Object { $_.Letter -eq $env:SystemDrive } | Select-Object -First 1
            $text = $(if ($c) { "Tienes $(Format-ZenBytes $c.Free) libres de $(Format-ZenBytes $c.Total) en $($c.Letter). Esto es lo que puedes liberar de forma segura:" } else { 'Esto es lo que puedes liberar:' })
            $items = @()
            $scan = $Ctx.CleanScan
            if ($scan) {
                foreach ($t in $script:ZenCleanTargets) {
                    $b = [double]$scan[$t.Id]
                    if ($b -lt 20MB) { continue }
                    $safe = ($t.Id -notin 'shader', 'browsers', 'launchers', 'thumbs')
                    $desc = $t.Desc
                    if ($t.Id -eq 'shader') { $desc = 'Ojo: los juegos tendrán tirones hasta recompilar los shaders (2-3 partidas). Bórrala solo si tienes problemas gráficos.' }
                    $items += New-ZenAItem "$($t.Name) · $(Format-ZenBytes $b)" $desc $(if ($safe) { 'med' } else { 'low' }) @{ Type = 'clean'; Ids = @($t.Id) } 'Limpiar' $safe
                }
            }
            if ($Ctx.HiberBytes -gt 1GB -and $Ctx.States.Hibernation -eq 'off') { $items += New-ZenAItem "Desactivar hibernación · $(Format-ZenBytes $Ctx.HiberBytes)" 'Borra hiberfil.sys. Perderás el Inicio rápido (Windows arrancará unos segundos más lento desde apagado).' 'low' @{ Type = 'tweaks'; Ids = @('Hibernation') } 'Aplicar' $false }
            if ($Ctx.DownloadsBytes -gt 2GB) { $items += New-ZenAItem "Carpeta Descargas · $(Format-ZenBytes $Ctx.DownloadsBytes)" 'Revisa instaladores y archivos que ya no necesites.' 'info' @{ Type = 'open'; Path = (Join-Path $env:USERPROFILE 'Downloads') } 'Abrir' $false }
            $items += New-ZenAItem 'Desinstalar programas y juegos que no usas' 'El desinstalador de MancoLab además busca los restos que dejan.' 'info' @{ Type = 'page'; Page = 'uninstall' } 'Abrir' $false
            [void]$sections.Add(@{ Title = 'Espacio recuperable'; Items = $items })
        }
        # --------------------------------------------------------------------- ARRANQUE
        'boot' {
            $on = @($Ctx.Startup | Where-Object { $_.Enabled })
            $text = "Tienes $($on.Count) programas que se inician con Windows. Para arrancar más rápido:"
            $items = @()
            $keep = 'SecurityHealth|Realtek|RtkAudio|Nahimic|igfx|NVIDIA|AMD|Radeon|Synaptics|ETD|Logitech|Razer|Corsair|SteelSeries|OneDriveSetup|Voicemeeter|Vanguard|vgtray'
            foreach ($s in $on) {
                if ("$($s.Name) $($s.Exe) $($s.Publisher)" -match $keep) { continue }
                $items += New-ZenAItem "No iniciar $($s.Name)" $(if ($s.Publisher) { "$($s.Publisher). Seguirá funcionando cuando lo abras tú." } else { 'Seguirá funcionando cuando lo abras tú.' }) 'med' @{ Type = 'startup'; Approved = $s.Approved; ValueName = $s.ValueName; Name = $s.Name } 'Desactivar'
            }
            if ($Ctx.States.StartupDelay -eq 'off') { $items += New-ZenAItem 'Quitar el retraso de inicio de Windows' 'Windows espera ~10 s antes de abrir los programas de inicio.' 'med' @{ Type = 'tweaks'; Ids = @('StartupDelay') } }
            if ($Ctx.States.Hibernation -eq 'on') { $items += New-ZenAItem 'Reactivar el Inicio rápido' 'Desactivaste la hibernación, y con ella el Inicio rápido: Windows tarda más en arrancar desde apagado.' 'low' @{ Type = 'revert'; Ids = @('Hibernation') } 'Revertir' $false }
            $sys = @($inv.Disks) | Where-Object { $_.IsSystem } | Select-Object -First 1
            if ($sys -and $sys.Media -eq 'HDD') { $items += New-ZenAItem 'Windows está en un disco mecánico' 'Pasar Windows a un SSD reduce el arranque de minutos a segundos.' 'high' }
            if ($items.Count -eq 0) { $items += New-ZenAItem 'Tu arranque ya está limpio' 'No hay programas prescindibles en el inicio.' 'info' }
            [void]$sections.Add(@{ Title = 'Arranque'; Items = $items })
        }
        # --------------------------------------------------------------------- RED
        'ping' {
            $net = @($inv.Net | Where-Object { $_.Status -eq 'Up' }) | Select-Object -First 1
            $text = $(if ($net) { "Estás conectado por $(if ($net.Wifi) { 'Wi-Fi' } else { 'cable (Ethernet)' }) a $($net.Speed). Para mejorar el ping:" } else { 'No detecto conexión activa.' })
            $items = @()
            if ($net -and $net.Wifi) { $items += New-ZenAItem 'Usa cable Ethernet si puedes' 'El Wi-Fi añade jitter y pérdida de paquetes. Si no es posible, usa la banda de 5 GHz.' 'high' }
            $ids = Get-ZenPendingTweaks $Ctx @('network')
            if ($ids.Count) { $items += New-ZenAItem "Aplicar $($ids.Count) ajustes de red" ((@($ids | ForEach-Object { (Get-ZenTweak $_).Name })) -join ' · ') 'med' @{ Type = 'tweaks'; Ids = $ids } }
            foreach ($h in Get-ZenHogs $Ctx '' 6 'Memory') { if ($h.Name -match 'steam|epic|battle|origin|EADesktop|qbittorrent|utorrent|OneDrive|Dropbox|GoogleDrive|msedge|chrome|firefox') { $items += New-ZenAItem "Cerrar $($h.Name) mientras juegas" 'Puede estar descargando o sincronizando en segundo plano.' 'low' @{ Type = 'kill'; Name = $h.Name } 'Cerrar' $false } }
            $items += New-ZenAItem 'Medir ping, jitter y velocidad' 'Haz el test en la página Red para ver la calidad real de tu conexión.' 'info' @{ Type = 'page'; Page = 'network' } 'Abrir' $false
            [void]$sections.Add(@{ Title = 'Conexión'; Items = $items })
        }
        # --------------------------------------------------------------------- TEMPERATURAS
        'temp' {
            $g = $Ctx.Gpu
            $text = $(if ($g -and $null -ne $g.Temp) { "Tu GPU está ahora a $([int]$g.Temp) °C." } else { 'No puedo leer la temperatura de tu GPU (solo NVIDIA expone el sensor sin drivers adicionales).' })
            $items = @()
            if ($g -and $g.Temp -ge 83) { $items += New-ZenAItem 'La GPU está muy caliente' 'Por encima de ~83 °C baja frecuencias (thermal throttling) y pierdes FPS. Limpia el polvo y mejora el flujo de aire.' 'high' }
            elseif ($g -and $g.Temp) { $items += New-ZenAItem 'Temperatura de GPU correcta' 'Hasta ~80 °C jugando es normal.' 'info' }
            $items += New-ZenAItem 'Limita los FPS en los juegos' 'Un límite cerca de tu tasa de refresco reduce calor y ruido sin perder fluidez.' 'low'
            if ($inv.Board.IsLaptop) { $items += New-ZenAItem 'Portátil: usa una base refrigerante' 'Y mantén las rejillas despejadas. Evita jugar sobre la cama o tela.' 'low' }
            $items += New-ZenAItem 'Ver sensores en vivo' 'La página En vivo muestra temperatura, uso, consumo y reloj de la GPU.' 'info' @{ Type = 'page'; Page = 'live' } 'Abrir' $false
            [void]$sections.Add(@{ Title = 'Temperaturas'; Items = $items })
        }
        # --------------------------------------------------------------------- RAM
        'ram' {
            $text = ("Tu RAM está al {0:N0} % ({1} libres de {2})." -f $memPct, (Format-ZenBytes $Ctx.Mem[1]), (Format-ZenBytes $Ctx.Mem[0] 0))
            $items = @()
            $items += New-ZenAItem 'Purgar la memoria standby' 'Libera la caché acumulada sin cerrar nada.' $(if ($memPct -ge 70) { 'high' } else { 'low' }) @{ Type = 'ram' } 'Liberar' ($memPct -ge 70)
            foreach ($h in Get-ZenHogs $Ctx '' 4 'Memory') { if ($h.Memory -ge 300MB) { $items += New-ZenAItem "Cerrar $($h.Name)" "Usa $(Format-ZenBytes $h.Memory) de RAM." 'med' @{ Type = 'kill'; Name = $h.Name } 'Cerrar' $false } }
            if ($inv.Ram.TotalBytes -lt 15GB) { $items += New-ZenAItem 'Considera ampliar a 16 GB' 'Los juegos actuales usan 8-12 GB; con el sistema y Discord se queda justo.' 'info' }
            [void]$sections.Add(@{ Title = 'Memoria'; Items = $items })
        }
        # --------------------------------------------------------------------- LENTO
        'slow' {
            $text = 'Revisé por qué tu PC puede ir lenta:'
            $items = @()
            foreach ($h in Get-ZenHogs $Ctx '' 3) { if ($h.Cpu -ge 8) { $items += New-ZenAItem "Cerrar $($h.Name)" ("Consume {0:N0} % de CPU." -f $h.Cpu) 'high' @{ Type = 'kill'; Name = $h.Name } 'Cerrar' $false } }
            if ($memPct -ge 80) { $items += New-ZenAItem 'Memoria casi llena' ("RAM al {0:N0} %: Windows está usando el disco como memoria." -f $memPct) 'high' @{ Type = 'ram' } 'Liberar' }
            $on = @($Ctx.Startup | Where-Object { $_.Enabled }).Count
            if ($on -gt 6) { $items += New-ZenAItem "$on programas arrancan con Windows" 'Cada uno consume RAM y CPU desde el inicio.' 'med' @{ Type = 'page'; Page = 'startup' } 'Revisar' $false }
            $c = @($inv.Volumes) | Where-Object { $_.Letter -eq $env:SystemDrive } | Select-Object -First 1
            if ($c -and $c.Total -and ($c.Free / $c.Total) -lt 0.12) { $items += New-ZenAItem 'Disco del sistema casi lleno' "Solo quedan $(Format-ZenBytes $c.Free)." 'high' @{ Type = 'page'; Page = 'cleaner' } 'Limpiar' $false }
            $ids = @('VisualFX', 'BackgroundApps', 'StartupDelay', 'MenuDelay', 'Telemetry', 'Widgets') | Where-Object { $Ctx.States[$_] -eq 'off' }
            if ($ids) { $items += New-ZenAItem 'Aligerar Windows' ((@($ids | ForEach-Object { (Get-ZenTweak $_).Name })) -join ' · ') 'med' @{ Type = 'tweaks'; Ids = @($ids) } }
            $up = [MancoLab.Native]::UptimeSeconds()
            if ($up -gt 3 * 86400) { $items += New-ZenAItem ("Llevas {0} días sin reiniciar" -f [int]($up / 86400)) 'Reiniciar libera memoria y termina actualizaciones pendientes.' 'med' @{ Type = 'restart' } 'Reiniciar' $false }
            $sys = @($inv.Disks) | Where-Object { $_.IsSystem } | Select-Object -First 1
            if ($sys -and $sys.Media -eq 'HDD') { $items += New-ZenAItem 'Windows está en un disco mecánico' 'Es la causa más común de lentitud general. Un SSD lo soluciona.' 'high' }
            if ($items.Count -eq 0) { $items += New-ZenAItem 'No encuentro nada anormal ahora mismo' 'Si la lentitud es en un juego concreto, dime cuál.' 'info' }
            [void]$sections.Add(@{ Title = 'Lo que encontré'; Items = $items })
        }
        default {
            $text = "Puedo explicarte qué significa un término (ping, jitter, XMP, input lag, 1 % low, VRAM…) o qué hace un ajuste de MancoLab, y ayudarte si tienes tirones, pocos FPS, la PC lenta o poco espacio. Sin conexión a la IA respondo con mi guía básica; con la IA puedo responder cualquier duda."
        }
    }
    return @{ Intent = $intent.Intent; Game = $gameName; Where = $(if ($intent.Game) { (Get-ZenGameInfo $intent.Game).Where } else { '' }); Text = $text; Sections = @($sections); Tips = @($tips)
        Chips = @('Quiero más FPS en Valorant', 'Tengo tirones en los juegos', 'Mi PC está lenta', 'Quiero liberar espacio', '¿Por qué mi CPU está al 100 %?', 'Que Windows arranque más rápido') }
}
