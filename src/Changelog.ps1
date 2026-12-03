# =============================================================================
#  MancoLab - Historial de cambios.
#
#  Va dentro del .exe, así que la versión nueva conoce todo lo anterior: al abrirse
#  después de actualizar muestra TODO lo nuevo desde la versión que tenía cada persona
#  (alguien que viene de la 2.4.0 ve la 2.5.0, la 2.5.2 y la 2.5.4; alguien que venía
#  de la 2.5.2 ve solo la 2.5.4).
#  Al publicar una versión nueva: añadir su entrada ARRIBA (la más nueva primero).
# =============================================================================

$script:ZenChangelog = @(
    @{ Version = '2.11.0'; Items = @(
            'Resultados más claros al aplicar y revertir ajustes, con opción de reintentar.'
            'Nuevos accesos en Ayuda: comunidad de Discord y «Reportar un error».'
            'MancoLab ahora es de código abierto.'
            'Mayor protección para los antitrampas de los juegos.'
            'Corrección de errores y mejoras de estabilidad.'
        )
    }
    @{ Version = '2.10.1'; Items = @(
            'Corrección de errores y mejoras de estabilidad.'
        )
    }
    @{ Version = '2.10.0'; Items = @(
            'Interfaz mucho más fluida: sin tirones en el Inicio, Procesos y En vivo, y las páginas abren al instante.'
            'Pantalla de carga al abrir MancoLab: ves el progreso desde el primer segundo.'
            'Nuevo ajuste: Optimizaciones para juegos en ventana (menos retraso en ventana sin bordes).'
            'Nuevo ajuste: «Finalizar tarea» con clic derecho en la barra de tareas.'
            'Nuevo ajuste: desactivar la ubicación.'
            'Nueva herramienta en Utilidades: quitar apps preinstaladas de Windows (se pueden volver a instalar).'
        )
    }
    @{ Version = '2.9.1'; Items = @(
            'MancoLab gasta mucho menos procesador: dos animaciones de «cargando» seguían girando escondidas y obligaban a redibujar la ventana todo el tiempo.'
        )
    }
    @{ Version = '2.9.0'; Items = @(
            'Diseño nuevo: tarjetas de vidrio, luces de fondo y el azul de MancoLab.'
            'El menú tiene una píldora que se estira al cambiar de sección.'
            'Las páginas entran con una animación suave y los medidores tienen aguja.'
            'El color que elijas cambia el fondo, el menú y los gráficos.'
            'MancoLab gasta menos procesador: lee menos veces la gráfica y casi no trabaja en segundo plano.'
            'Si tu PC va justo, desactiva «Animaciones» en Configuración y todo queda quieto.'
        )
    }
    @{ Version = '2.8.2'; Items = @(
            'Temperatura del procesador con LibreHardwareMonitor: ahora se lee también sin abrirlo como administrador (con su servidor web).'
            'Si LibreHardwareMonitor está abierto pero no se puede leer, MancoLab te dice exactamente qué activar.'
        )
    }
    @{ Version = '2.8.1'; Items = @(
            'Nuevo «Preparar y cerrar MancoLab» (en Juegos): deja el PC listo para jugar y MancoLab se cierra para no gastar nada.'
            'Al volver a abrir MancoLab, todo vuelve a como estaba.'
            'Arreglado: ya se puede volver del modo Avanzado al Simple.'
        )
    }
    @{ Version = '2.8.0'; Items = @(
            'Optimización con 3 modos: Equilibrado, Rendimiento máximo y Personalizado.'
            'Antes de aplicar ves qué ganas y qué sacrificas; cada ajuste tiene su ficha.'
            'Modo Simple o Avanzado (Configuración) y botón «?» que explica cada dato.'
            'Diagnóstico con informe, prioridades y por qué va al máximo tu procesador.'
            'Laboratorio con gráfico de FPS; cada partida se compara con la anterior.'
            'Nueva sección Ayuda, tarjeta de Periféricos y VRAM en gráficas AMD e Intel.'
        )
    }
    @{ Version = '2.7.1'; Items = @(
            'Más seguro: si un archivo de MancoLab se daña, se recupera la copia anterior.'
            'Si MancoLab se cierra en mitad de una prueba, el ajuste vuelve a como estaba.'
            'MancoLab comprueba que cada ajuste quedó bien aplicado o revertido.'
        )
    }
    @{ Version = '2.7.0'; Items = @(
            'Laboratorio: prueba si un ajuste te sirve en tu juego y te dice si ponerlo o sacarlo.'
            'El Laboratorio te guía paso a paso y te marca qué ajuste probar primero.'
            'Nuevo Inicio con el estado de tu PC y recomendaciones.'
            'Red: revisa tu conexión para jugar (router, internet y Wi-Fi).'
            'Cada partida tiene su línea de tiempo y un diagnóstico.'
            'Cada ajuste dice si está comprobado que sirve.'
            'La RAM solo se libera cuando de verdad hace falta.'
            'Puedes deshacer todos los cambios con un botón.'
        )
    }
    @{ Version = '2.6.0'; Items = @(
            'Modo juego automático: el PC se prepara solo al abrir un juego.'
            'Detector de tirones y qué los causó en cada partida.'
            'Antes y después: mira si tus optimizaciones dieron más FPS.'
            'Estimador de FPS y qué pieza conviene mejorar.'
            '«Optimizar ahora» aplica solo lo que le sirve a tu PC.'
            'Modo prueba de 10 minutos en ajustes delicados.'
            'Historial de cambios y aviso si Windows deshace tus ajustes.'
            'Nuevas utilidades: polling del mouse, sensibilidad, latencia de drivers.'
            'Más diagnóstico: SSD, antivirus, USB y drivers.'
        )
    }
    @{ Version = '2.5.4'; Items = @(
            'Panel: mueve las tarjetas a cualquier lugar.'
            'Nuevo icono de IA.'
            'Al actualizar ves todas las novedades desde tu versión.'
        )
    }
    @{ Version = '2.5.2'; Items = @(
            'La IA responde más rápido y con más precisión.'
        )
    }
    @{ Version = '2.5.1'; Items = @(
            'El asistente explica términos («qué es XMP»), incluso sin internet.'
        )
    }
    @{ Version = '2.5.0'; Items = @(
            'Asistente con IA: 30 preguntas por día sobre tu PC.'
            'Compartir configuración con amigos.'
        )
    }
    @{ Version = '2.4.0'; Items = @(
            'Actualizaciones automáticas.'
        )
    }
    @{ Version = '2.3.0'; Items = @(
            'Temperaturas en una sola tarjeta y RAM en dual channel.'
            'Nuevo logo.'
        )
    }
    @{ Version = '2.2.0'; Items = @(
            'Temas negros con bordes de color.'
            'Guías de ajustes dentro de los juegos.'
        )
    }
)

# Entradas más nuevas que $From y que no superan la versión instalada (de la más nueva a la más vieja)
function Get-ZenChangesSince([string]$From) {
    return @($script:ZenChangelog | Where-Object { (Test-ZenNewerVersion $_.Version $From) -and -not (Test-ZenNewerVersion $_.Version $script:ZenVersion) })
}

# Versión que se usó antes de esta. Si los ajustes todavía no la guardan (versiones viejas),
# se busca en el registro de la app la última línea «MancoLab vX iniciado» de otra versión.
function Get-ZenPreviousVersion {
    $v = [string]$script:Settings.LastVersion
    if ($v) { return $v }
    try {
        if ($script:LogFile -and (Test-Path -LiteralPath $script:LogFile)) {
            $fs = [IO.File]::Open($script:LogFile, 'Open', 'Read', 'ReadWrite')
            try {
                $len = $fs.Length; $take = [math]::Min($len, 400KB); [void]$fs.Seek($len - $take, 'Begin')
                $buf = New-Object byte[] $take; [void]$fs.Read($buf, 0, $take)
            } finally { $fs.Close() }
            $txt = [Text.Encoding]::UTF8.GetString($buf)
            $ms = [regex]::Matches($txt, 'MancoLab v(\d+\.\d+(?:\.\d+)?)\S* iniciado')
            for ($i = $ms.Count - 1; $i -ge 0; $i--) {
                $mv = $ms[$i].Groups[1].Value
                if ($mv -ne $script:ZenVersion) { return $mv }
            }
        }
    } catch { }
    return ''
}

# Texto compacto con los cambios (para el aviso de actualización)
function Format-ZenChanges($Entries, [int]$Max = 1600) {
    $sb = New-Object Text.StringBuilder
    foreach ($e in $Entries) {
        [void]$sb.AppendLine("Versión $($e.Version)")
        foreach ($t in $e.Items) { [void]$sb.AppendLine("• $t") }
        [void]$sb.AppendLine()
    }
    $s = $sb.ToString().Trim()
    if ($s.Length -gt $Max) { $s = $s.Substring(0, $Max).TrimEnd() + '…' }
    return $s
}
