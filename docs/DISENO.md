# MancoLab — Sistema de diseño (Etapa 3)

Reglas y componentes que deben usar todos los módulos nuevos. Código en `src/UI.Design.ps1`.

## 1. Dos niveles de información

| | Simple (predeterminado) | Avanzado |
|---|---|---|
| Texto | Lenguaje cotidiano, lo importante primero | Todas las cifras, rutas y parámetros |
| Datos | **Los mismos.** El modo simple nunca oculta un problema | Los mismos |

- Preguntar el modo: `Test-ZenAdvanced`.
- Elementos de XAML: `Tag="only:adv"` solo se ven en avanzado; `Tag="only:simple"` solo en simple (con prefijo para no chocar con otros `Tag`). `Update-ZenInfoMode` los actualiza.
- Contenido que se construye por código: añadir una función de redibujado a `$script:InfoModeHooks` (ver `Start-ZenExtrasAfterLoad`).
- Ejemplos: los resultados del Laboratorio añaden las cifras en avanzado; el diagnóstico agrupa «lo que está bien» en simple; la ficha de un ajuste muestra registro y valores originales en avanzado.

## 2. Estados

`New-ZenStatusBadge <estado> [texto]` → icono + texto + color. **Nunca solo color.**

| Estado | Icono | Color | Uso |
|---|---|---|---|
| `ok` | ✓ | OkBrush | Correcto |
| `warn` | ⚠ | WarnBrush | Atención |
| `problem` | ⨂ | ErrBrush | Problema detectado |
| `nodata` | ? | Text3Brush | Información insuficiente |
| `unsupported` | ✕ | Text3Brush | No compatible |
| `progress` | ⟳ | Text2Brush | Operación en curso |
| `done` | ✓ | OkBrush | Operación completada |
| `error` | ⨂ | ErrBrush | Error |

Filas de hallazgos: `New-ZenFindingRow <ok|warn|error|info> título texto meta`.

## 3. Explicaciones

Cada explicación responde **qué es · para qué sirve · por qué debería importarte · a tener en cuenta · qué puedes hacer**, más un **detalle técnico** que solo se ve en avanzado.

- Datos: `$script:ZenExplain['clave']` (`Title, What, For, Matters, Consequence, Action, Tech`).
- Abrir: `Show-ZenExplain 'clave'`.
- Botón «?»: `New-ZenInfoButton 'clave'` por código, o en XAML un botón llamado `InfoBtn_<clave>` (se conecta solo).
- Claves actuales: health, cpu, gpu, ram, vram, disk, gputemp, cputemp, fps, low1, frametime, stutter, ping, jitter, bufferbloat, evidence, risk, bottleneck.
- El mismo contenido alimenta el **Diccionario** del centro de ayuda.

## 4. Origen de los datos

Todo dato visible dice de dónde sale: **«ahora»** (medición actual), **una fecha** (medición anterior) o **«no disponible» / «sin medir»**. Nunca se rellena con un valor inventado. Ejemplo: la tarjeta «Componentes» del Inicio (`src/UI.Home.ps1`).

## 5. Componentes por pantalla

| Pantalla | Componentes nuevos |
|---|---|
| Inicio | Tarjetas «Componentes» y «Actividad reciente»; botón «?» en cada medición |
| Diagnóstico | Tarjeta «Informe» (estado, prioridades, carga con contexto); «lo que está bien» agrupado en simple |
| Optimización | Tres modos (Equilibrado, Rendimiento máximo, Personalizado), resumen antes de aplicar y «Ficha completa» de cada ajuste |
| Laboratorio | Gráfico de FPS segundo a segundo en «Ver detalles» |
| Hardware | Tarjeta «Periféricos» |
| Ayuda | Primeros pasos, diccionario, preguntas frecuentes, seguridad y asistente |
