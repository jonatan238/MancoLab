# MancoLab 2.7 · Auditoría de arquitectura y hoja de ruta

Complementa a [INVENTARIO-TECNICO.md](INVENTARIO-TECNICO.md) (qué hace cada función). Este documento cubre **cómo está construido**, qué se corrigió en la etapa 1 y cómo se van a construir las siguientes etapas sin romper lo que funciona.

---

## 1. Arquitectura actual (revisada sobre el código)

```
MancoLab.exe (lanzador C#) → MancoLab.ps1 (PowerShell 5.1 + WPF)
├── Módulos de lógica (se cargan también en los trabajos en segundo plano)
│   Core · Tweaks · Hardware · Cleaner · Network · Booster · Games · Uninstall
│   Assistant · Update · Changelog · AI · Share · Insights
├── Interfaz (solo en el hilo de la ventana)
│   UI.Core · UI.Dashboard · UI.Pages · UI.Games · UI.Assistant · UI.Extras · UI.Init
├── Native.cs (C# compilado y cacheado por hash): CPU, procesos, memoria, pantallas,
│   ETW de FPS (DXGI/D3D9), ETW del kernel (DPC), Raw Input (polling), temporizador
└── Datos (%ProgramData%\MancoLab o %LOCALAPPDATA%\MancoLab)
    settings.json · backup.json · games.json · changes.json · gameflags.json · mancolab.log
```

**Modelo de concurrencia:** dos grupos de runspaces: uno **en serie** (cambios en el sistema: un solo cambio a la vez) y otro **paralelo** de 4 (lecturas: hardware, GPU, ping…). El resultado de cada trabajo se procesa en el hilo de la ventana (`Invoke-ZenJobTick`, cada 120 ms con trabajo y 600 ms en reposo). Las variables `$script:` de la interfaz solo se tocan desde ese hilo; los trabajos devuelven datos.

**Fuente central de información** (ya existe, se mantiene):
| Dato | Dónde vive | Quién lo rellena |
|---|---|---|
| Hardware | `$script:Inventory` | `Get-ZenInventory` al abrir |
| Estado de los 47 ajustes | `$script:TweakStates` | `Get-ZenAllTweakStates` al abrir y tras cada cambio |
| Diagnósticos | `$script:Diagnostics` | `Update-ZenDiagnostics` (+ comprobaciones extra) |
| Comprobaciones lentas | `$script:Extra` | job 6 s después de abrir |
| Sensores en vivo | `$ZenSync.Gpu`, `$script:Temps`, `$script:LastProcs` | temporizador de 1 s |
| Juegos y sesiones | `$script:Games` (`games.json`) | detección + fin de partida |
| Copias | `backup.json` (ajustes), `gameflags.json` (perfiles de juego), `settings.DnsBackup` | antes de cada cambio |
| Historial | `changes.json` | al terminar cada acción |

**Conclusión:** la base es correcta y no conviene reescribirla. Los problemas están en puntos concretos (abajo), no en el diseño general.

---

## 2. Problemas encontrados

### Persistencia
| Problema | Impacto | Estado |
|---|---|---|
| `Save-ZenJson` borraba el archivo y después movía el nuevo: un cierre o una lectura en ese instante dejaba **sin copia de seguridad** | Alto | ✅ Corregido: sustitución atómica (`File.Replace`) con reintentos |
| `backup.json` lo escriben los trabajos en serie y lo leen funciones de la interfaz | Bajo (ahora atómico) | ✅ Mitigado |
| Los perfiles de juego no tenían copia | Medio | ✅ Corregido: `gameflags.json` propio (no compite con `backup.json`) |
| El DNS anterior no se guardaba | Medio | ✅ Corregido: `settings.DnsBackup` (solo la primera vez, para volver siempre al original) |

### Lógica y coherencia
| Problema | Estado |
|---|---|
| La puntuación premiaba aplicar ajustes (65 %) | ✅ Ahora es **salud**: 100 − 15 por problema − 6 por aviso, solo del diagnóstico. Un PC sano con valores de Windows = 100 |
| Contador «ajustes pendientes» del menú contaba los 47 | ✅ Solo cuenta los que tienen evidencia y pueden aplicarse solos |
| Modo Juego figuraba «pendiente» estando activo | ✅ `Test` propio: solo está apagado si la clave vale 0 |
| `GPU Priority=8` y `KeyboardSpeed=31` eran valores por defecto | ✅ Quitados (las copias antiguas siguen restaurando bien) |
| Suspensión USB revertía a un valor fijo | ✅ Guarda y restaura el valor anterior |
| Perfiles con ajustes sin evidencia (Nagle, NetThrottling, TimerRes…) y Moderados marcados | ✅ Perfiles = plantillas con evidencia + cruzados con «Optimizar según tu PC» |
| Diagnósticos «Red sin optimizar» y «Telemetría activa» empujaban ajustes sin efecto en FPS | ✅ Quitados. Plan de energía en portátil = información, no aviso |
| Boost purgaba la RAM siempre; 4 sitios purgaban con criterios distintos | ✅ Una sola regla (`Get-ZenMemoryVerdict`) para todo |

### Consumo de la propia app (medido en el código)
| Punto | Situación | Decisión |
|---|---|---|
| Temporizador de 1 s | CPU total, memoria, procesos cada 2 s | Correcto. Con la ventana minimizada no redibuja |
| GPU (`nvidia-smi`) | Lanza un proceso cada 2-3 s solo si el Panel, En vivo o Componentes están a la vista, o hay partida | Correcto, pero **lanzar procesos es caro**: etapa 6 → NVML directo desde C# |
| Memoria en partida | Consulta CIM cada 15 s en segundo plano | Correcto |
| Ping del widget | Cada 10 s solo si el widget está visible | Correcto |
| ETW de FPS | Solo con el contador activo o en partida; se detiene al terminar | Correcto |
| Cola de trabajos | 120 ms con trabajo / 600 ms en reposo | Correcto |

### Permisos y seguridad
- Toda modificación comprueba administrador antes de actuar; sin admin la app es de solo lectura. ✅
- El actualizador solo acepta HTTPS (o localhost en pruebas), comprueba SHA-256 y cabecera MZ. ⚠️ La huella viene de la misma release → **falta firma** (etapa 8).
- Las tareas programadas quedaban si se borraba MancoLab. ✅ Nuevo «Dejar Windows como antes de MancoLab».

### Compatibilidad
- Windows 10/11: HAGS (2004+), temporizador global (solo 11), Recall (Copilot+ PC), Modo Juego (1903+). Cada ajuste que no aplica sale «No disponible» con el motivo.
- Sin NVIDIA: GPU por contadores de Windows (uso), sin temperatura ni throttling. Sin LibreHardwareMonitor: temperatura de CPU solo por ACPI (aproximada). Ya se degrada sin errores.

---

## 3. Estrategia de migración desde 2.6

Nada de lo existente cambia de formato; todo lo nuevo es **aditivo**:
| Dato | Cambio | Compatibilidad |
|---|---|---|
| `backup.json` | Igual | Las copias de 2.6 siguen restaurando (incluidas las que tenían `GPU Priority` o `KeyboardSpeed`, porque la copia guarda sus propias claves) |
| `settings.json` | Claves nuevas opcionales: `DnsBackup` | Si no existe, comportamiento de antes |
| `gameflags.json` | Nuevo | Perfiles de juego activados en 2.6 no tienen copia: al quitarlos se borra el valor (como en 2.6) |
| `changes.json` | Igual | — |
| Puntuación | Cambia el cálculo, no se guarda | Sin migración |
| Perfiles | Listas más cortas | Lo ya aplicado sigue aplicado; nada se revierte solo |

---

## 4. Etapas (estado al 24/11/2026)

| Etapa | Contenido | Estado |
|---|---|---|
| **1 · Auditoría** | Inventario, auditoría, migración | ✅ |
| **2 · Núcleo** | Guardado atómico; copias de ajustes (`backup.json`), perfiles de juego (`gameflags.json`) y DNS; «Revertir todo» y «Dejar Windows como antes de MancoLab» | ✅ |
| **3 · Interfaz** | Navegación en 9 áreas (Inicio · Diagnóstico · Optimización · Laboratorio · Rendimiento · Red · Hardware · Mantenimiento · Configuración). Inicio con estado de salud, **Recomendaciones** y **Última partida** | ✅ |
| **4 · Diagnóstico** | Diagnóstico de partida (`Engine.ps1`): CPU limitante, GPU al máximo (normal), FPS limitados, presión de memoria, temperatura/throttling y frametime irregular con su causa probable. Cada conclusión trae evidencia y confianza; si no hay nada, «No se detectaron problemas relevantes». Drivers (versión, fecha, dispositivos con error) y estado de Windows | ✅ |
| **5 · Optimización** | Evidencia de los 47 ajustes, perfiles-plantilla, puntuación de salud, RAM unificada, reversiones exactas. Boost = manual; lo automático de cada partida = modo juego | ✅ |
| **6 · Rendimiento y Laboratorio** | Línea de tiempo por partida (FPS, frametime, CPU, GPU, RAM, temperatura, E/S y tirones; métricas elegibles, muestreo cada 1 s, guardada comprimida en las 5 últimas partidas). **Laboratorio A-B-A-B**: 4 tramos, 15 s de estabilización tras cada cambio; veredicto mejora / empeora / sin diferencia clara / no comparable / datos insuficientes, sin afirmar significancia estadística | ✅ |
| **7 · Red** | Router vs internet (latencia, variación, pérdida). **Bufferbloat con carga real verificada**: si no se consigue cargar la línea, no se da nota. Wi-Fi por API nativa (señal, banda, canal, estándar, velocidad), adaptador y driver. DNS con copia y restauración exacta | ✅ |
| **8 · Seguridad y final** | Firma RSA-3072 de actualizaciones (`New-SigningKey.ps1`, `MANCOLAB_SIGNKEY` al compilar, verificación antes de reemplazar el `.exe`); informe que separa medido / estimado / recomendación; pruebas | ✅ (la firma se activa cuando crees la clave) |

### Activar la firma de actualizaciones
1. Una sola vez: `build\New-SigningKey.ps1 -PrivateKeyPath E:\MancoLab-firma.xml`. Usa un pendrive: nunca dentro del proyecto ni en OneDrive.
2. Al compilar: `$env:MANCOLAB_SIGNKEY = 'E:\MancoLab-firma.xml'` y compilar → se genera `MancoLab.exe.sig`.
3. Publicar `MancoLab.exe`, `MancoLab.exe.sha256` y `MancoLab.exe.sig`.
4. Las versiones anteriores, que no traen la clave pública, siguen actualizándose como siempre. Desde la primera versión con la clave, solo se instalan versiones firmadas.

## 5. Pruebas

| Prueba | Resultado |
|---|---|
| Sintaxis de todos los scripts | ✅ 0 errores |
| Guardado atómico sobre archivo existente | ✅ Sin archivo temporal huérfano |
| Clasificación de los 47 ajustes | ✅ 47/47 (3 sólidos, 13 dependen, 6 experimentales, 9 sin beneficio, 2 perjudiciales, 14 no afectan a FPS) |
| Modo Juego en Windows 11 por defecto | ✅ Detectado como activo |
| Plan inteligente con evidencia (este PC) | ✅ Solo propone ajustes con evidencia |
| Regla de memoria: falta RAM / caché atascada / normal | ✅ No purga / purga / no purga |
| Perfil de juego: copia y restauración exacta (HKCU) | ✅ Vuelve al valor previo, no a vacío |
| Copia del DNS (lectura) | ✅ |
| Interfaz: tarjetas con evidencia, ventana de RAM, perfil, revertir todo, quitar huella | ✅ Vista previa |

**No probadas (necesitan administrador o hardware que no hay aquí):**
- Restaurar DNS de verdad.
- Prioridad IFEO por juego (HKLM).
- Purga de RAM en partida.
- Revertir todo y quitar la huella con cambios reales.
- PC sin NVIDIA, HDD o Windows 10.

### Pruebas de las etapas 3, 4, 6, 7 y 8
| Prueba | Resultado |
|---|---|
| Diagnóstico de red real (este PC) | ✅ Router 0,4 ms, internet 10,5 ms; bufferbloat A+ con la línea cargada a 42 / 45 Mbps (verificado contando bytes). Detectó el enlace a 100 Mbps de una tarjeta gigabit |
| Primera versión del bufferbloat | ❌→✅ La carga con WebClient no descargaba nada (0 MB) y daba un A+ falso. Rehecha en C# contando bytes; sin carga real no hay nota |
| Reglas de red con casos de ejemplo | ✅ Bufferbloat D, red local mala, Wi-Fi débil y 2,4 GHz |
| Veredicto del Laboratorio | ✅ Mejora, ruido, escena irrepetible y datos insuficientes |
| Firma | ✅ Válida con el archivo original, rechazada con el archivo alterado |
| Diagnóstico de partida | ✅ CPU limitante (confianza alta), tirones (media) |
| Drivers y estado de Windows (este PC) | ✅ Encontró 3 dispositivos sin driver (código 28) y el driver de red de 2021 |
| Línea de tiempo | ❌→✅ `[math]::Min(1, 0.55)` usaba la versión de enteros y redondeaba: las líneas salían en escalón. Corregido en todo el código nuevo (26 llamadas) |
| Informe HTML | ❌→✅ **No funcionaba desde versiones anteriores**: la función `H` chocaba con el alias `h` de PowerShell. Corregido |
| Interfaz | ✅ Vista previa de Inicio, Laboratorio, Red, Diagnóstico, Hardware, Utilidades y línea de tiempo |
| Compilación | ✅ MancoLab.exe 2.7.0 |

**Sin probar aquí:**
- El Laboratorio completo dentro de un juego real: necesita administrador y jugar unos 7 minutos.
- Wi-Fi con datos reales: este PC usa Ethernet.
- La firma de una versión real: falta crear tu clave.
- PC sin NVIDIA, Windows 10 y disco HDD.
