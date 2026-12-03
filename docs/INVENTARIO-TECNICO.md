# MancoLab 2.6 · Inventario técnico

Inventario de **todo lo que MancoLab hace hoy**, sacado del código (no de memoria), para decidir qué corregir, qué fusionar y qué quitar **antes** de agregar nada nuevo.

Para cada función: **qué hace · cómo · condiciones · riesgos · cómo se revierte · cómo se comprueba · equivalentes**. Al final están los [duplicados](#9-duplicados-y-solapamientos) y los [hallazgos](#10-hallazgos-qué-corregir) que salieron al hacer el inventario.

> Fecha: 24/11/2026 · versión 2.6.0 · 47 ajustes · archivos principales: `src/Tweaks.ps1`, `src/Insights.ps1`, `src/Hardware.ps1`, `src/Booster.ps1`, `src/Cleaner.ps1`, `src/Network.ps1`, `src/UI.*.ps1`, `src/Native.cs`.

---

## 0. Cómo leer este documento

**Mecanismos de reversión** (se citan por su código para no repetir):

| Código | Cómo revierte |
|---|---|
| **R-reg** | Antes de tocar nada guarda en `backup.json` el valor exacto de cada clave (o que no existía). Al revertir lo restaura o lo borra. Si no hay copia, usa el valor por defecto de Windows (`D`). |
| **R-svc** | Guarda el modo de inicio del servicio (auto / manual / delayed) y al revertir lo restaura; si era automático lo vuelve a iniciar. |
| **R-pow** | Guarda el valor anterior del plan de energía (`powercfg`) y lo restaura. |
| **R-cmd** | Revierte con el comando contrario (`bcdedit`, `powercfg /hibernate on`…). No guarda estado previo propio. |
| **R-nic** | Guarda el valor de cada opción avanzada de cada adaptador de red y lo restaura. |
| **R-def** | Quita exactamente las exclusiones de Defender que añadió (guardadas en la copia). |

**Mecanismos de comprobación:**

| Código | Cómo se comprueba que está aplicado |
|---|---|
| **T-reg** | Lee cada valor del registro y compara con el esperado. |
| **T-svc** | El servicio está en «deshabilitado». |
| **T-fn** | Función propia (plan activo, valor de energía, `bcdedit`, opciones del adaptador, Defender…). |
| **T-bak** | No hay forma de leerlo del sistema: se fía de que la copia diga «aplicado». |

Después de aplicar o revertir, MancoLab **vuelve a leer el estado real** de todos los ajustes (`Get-ZenAllTweakStates`).

**Condiciones comunes:** todos los ajustes necesitan MancoLab **como administrador**. Los de riesgo Moderado o Avanzado piden confirmación con explicación (si «Pedir confirmación» está activo). Los Avanzados piden además marcar «Entiendo los riesgos». Los que no piden reinicio ofrecen el **modo prueba de 10 minutos**.

---

## 1. Optimizaciones (47)

### 1.1 Rendimiento FPS (13)

| Ajuste | Qué hace · cómo | Condiciones | Riesgo | Revertir | Comprobar | Equivalente / nota |
|---|---|---|---|---|---|---|
| **UltimatePower** — Plan Máximo Rendimiento | Crea (si no existe) y activa el plan oculto *Ultimate Performance*. | — | Seguro · más consumo y calor; en portátil gasta batería | R-pow (vuelve al plan anterior) | T-fn: plan activo es de alto rendimiento | **Duplicado** con el Modo Boost (también cambia el plan) |
| **GameMode** — Modo Juego | `HKCU\…\GameBar\AutoGameModeEnabled=1`, `AllowAutoGameMode=1` | — | Seguro | R-reg | T-reg | En Windows 10/11 viene **activado por defecto** sin esas claves → MancoLab puede mostrarlo como «pendiente» cuando ya está activo |
| **HAGS** — GPU acelerada por hardware | `GraphicsDrivers\HwSchMode=2` (def. 1) | GPU compatible (GTX 10xx / RX 5000 o superior) | Seguro · reinicio | R-reg | T-reg | Optimizar según tu PC lo omite si la GPU no es compatible |
| **GameDVR** — Sin grabación en segundo plano | `GameConfigStore\GameDVR_Enabled=0`, `AppCaptureEnabled=0`, política `AllowGameDVR=0` | — | Seguro · deja de funcionar la grabación de Xbox Game Bar | R-reg | T-reg | — |
| **GamesPriority** — MMCSS para juegos | `…\SystemProfile\Tasks\Games`: Priority 6, Scheduling Category High, SFIO High, GPU Priority 8 | — | Seguro | R-reg | T-reg | `GPU Priority=8` **ya es el valor por defecto** (no cambia nada) |
| **SystemResponsiveness** | `SystemProfile\SystemResponsiveness=0` (def. 20) | — | Seguro | R-reg | T-reg | Efecto discutido: Windows aplica un mínimo interno |
| **PowerThrottling** | `Power\PowerThrottling\PowerThrottlingOff=1` | — | Seguro · más consumo en portátil | R-reg | T-reg | — |
| **CoreParking** | Plan de energía: núcleos mínimos (`CPMINCORES`) = 100 % | La opción debe existir en el plan | Seguro · más consumo | R-pow | T-fn | Sin efecto si el plan ya es Máximo Rendimiento |
| **BackgroundApps** | `BackgroundAccessApplications\GlobalUserDisabled=1`, `BackgroundAppGlobalToggle=0` | — | Seguro · apps de la Tienda sin notificaciones en segundo plano | R-reg | T-reg | — |
| **VisualFX** — Efectos visuales | `VisualFXSetting=3`, `UserPreferencesMask`, animaciones, sombras, Aero Peek | — | Seguro · Windows se ve más simple | R-reg | T-reg | Beneficio solo en PCs justos |
| **Transparency** | `Personalize\EnableTransparency=0` | — | Seguro · estética | R-reg | T-reg | Beneficio solo en GPUs justas |
| **HVCI** — Integridad de memoria | `DeviceGuard\…\HypervisorEnforcedCodeIntegrity\Enabled=0` | — | **Avanzado** · baja la protección del kernel · reinicio | R-reg | T-fn: registro o WMI `Win32_DeviceGuard` | Nunca automático (ni perfiles ni Optimizar) |
| **DefenderGames** — Excluir juegos de Defender | `Add-MpPreference -ExclusionPath` con las carpetas de los juegos de la lista | Defender activo · juegos en la lista | **Avanzado** · esas carpetas sin análisis en tiempo real | R-def | T-fn: todas las carpetas en `ExclusionPath` | Nunca automático. Sin probar en vivo como administrador |

### 1.2 Input lag (11)

| Ajuste | Qué hace · cómo | Condiciones | Riesgo | Revertir | Comprobar | Equivalente / nota |
|---|---|---|---|---|---|---|
| **MouseAccel** — Sin aceleración | `Control Panel\Mouse`: MouseSpeed 0, Threshold 0/0 + aplica en vivo (`SystemParametersInfo`) | — | Seguro · cambia la sensación del mouse | R-reg + resincroniza | T-reg | El diagnóstico también lo revisa |
| **Win32Priority** | `PriorityControl\Win32PrioritySeparation=38` (def. 2) | — | Seguro | R-reg | T-reg | Beneficio no demostrado |
| **FSO** — Sin optimizaciones de pantalla completa | `GameConfigStore`: FSEBehaviorMode 2, HonorUserFSE 1, FSEBehavior 2, DXGIHonorFSE 1 | — | Moderado · Alt+Tab más lento | R-reg | T-reg | **Duplicado parcial** con la opción por juego «Sin optimización de pantalla completa» |
| **UsbSuspend** — Sin suspensión USB | Plan de energía: suspensión selectiva USB = 0 | La opción debe existir | Seguro · algo más de consumo | R-pow (vuelve a 1, no al valor original) | T-fn | Revierte a «1», no al valor guardado |
| **PcieAspm** — Sin ahorro PCIe | Plan de energía: ASPM = 0 | La opción debe existir | Seguro | R-pow | T-fn | — |
| **TimerRes** — Temporizador global | `kernel\GlobalTimerResolutionRequests=1` | Windows 11 | Moderado · carga en CPUs de 4 hilos · reinicio | R-reg | T-reg | **4 funciones** tocan el temporizador (ver §9) |
| **DynamicTick** | `bcdedit /set disabledynamictick yes` | — | **Avanzado** · BitLocker puede pedir la clave · reinicio | R-cmd (`/deletevalue`) | T-fn (`bcdedit /enum`) | Beneficio no demostrado |
| **KeyboardRepeat** | `Control Panel\Keyboard`: retardo 0, velocidad 31 + aplica en vivo | — | Seguro | R-reg + resincroniza | T-reg | `KeyboardSpeed=31` ya es el valor por defecto |
| **StickyKeys** | Flags de StickyKeys, Keyboard Response y ToggleKeys (quita el atajo) | — | Seguro | R-reg | T-reg | — |
| **InputQueue** — Búfer de mouse/teclado | `mouclass` y `kbdclass`: QueueSize = 20 | — | **Avanzado** · puede perder entradas con mouse de 4000-8000 Hz · reinicio | R-reg | T-reg | Beneficio no demostrado |
| **MsiMode** — Modo MSI | `Enum\<dispositivo>\…\MessageSignaledInterruptProperties\MSISupported=1` para gráfica y red PCI | Dispositivos PCI de gráfica / red | **Avanzado** · dispositivos antiguos pueden fallar · reinicio | R-reg (valor exacto por dispositivo) | T-reg | En gráficas modernas ya viene activo de fábrica. Sin probar en vivo |

### 1.3 Red (5)

| Ajuste | Qué hace · cómo | Condiciones | Riesgo | Revertir | Comprobar | Equivalente / nota |
|---|---|---|---|---|---|---|
| **Nagle** | `TcpAckFrequency=1`, `TCPNoDelay=1` en cada interfaz con IP | Interfaz conectada | Seguro | R-reg | T-reg | Solo afecta a TCP; la mayoría de juegos usan **UDP** → efecto casi nulo |
| **NetThrottling** | `SystemProfile\NetworkThrottlingIndex=0xFFFFFFFF` (def. 10) | — | Seguro | R-reg | T-reg | Efecto no medible en Windows 10/11 actuales |
| **DeliveryOpt** — Sin actualizaciones P2P | Política `DeliveryOptimization\DODownloadMode=0` | — | Seguro | R-reg | T-reg | — |
| **InterruptModeration** | Opción avanzada `*InterruptModeration=0` en cada adaptador | El driver debe ofrecerla | Moderado · más carga de CPU · la red se corta unos segundos | R-nic | T-fn | El perfil Competitivo la marca aunque la CPU tenga 4 hilos (ver §10) |
| **NicPowerSaving** — Sin Ethernet de bajo consumo | Pone a 0 EEE, Green Ethernet, GigaLite, PowerSavingMode, ULP… | El driver debe ofrecerlas | Seguro | R-nic | T-fn | — |

### 1.4 Windows (8)

| Ajuste | Qué hace · cómo | Condiciones | Riesgo | Revertir | Comprobar | Equivalente / nota |
|---|---|---|---|---|---|---|
| **MenuDelay** | `MenuShowDelay=0` (def. 400) | — | Seguro | R-reg | T-reg | Solo velocidad percibida del escritorio |
| **StartupDelay** | `Explorer\Serialize`: `StartupDelayInMSec=0`, `WaitForIdleState=0` | — | Seguro | R-reg | T-reg | Relacionado con el arranque escalonado (§7) |
| **Hibernation** | `powercfg /hibernate off` | — | Seguro · sin hibernación ni inicio rápido | R-cmd | T-fn (`HibernateEnabled`) | Libera espacio, no da FPS |
| **AutoMaintenance** | `Schedule\Maintenance\MaintenanceDisabled=1` | — | Moderado · Windows deja de optimizar discos (TRIM) solo | R-reg | T-reg | Choca con el diagnóstico de TRIM: hay que lanzarlo a mano |
| **NtfsLastAccess** | `NtfsDisableLastAccessUpdate=0x80000001` | — | Seguro | R-reg | T-reg | Efecto mínimo en SSD |
| **Widgets** | Política `AllowNewsAndInterests=0` | — | Seguro | R-reg | T-reg | — |
| **Copilot** | Política `TurnOffWindowsCopilot=1` (usuario y equipo) | — | Seguro | R-reg | T-reg | — |
| **BingSearch** | `DisableSearchBoxSuggestions=1`, `BingSearchEnabled=0` | — | Seguro | R-reg | T-reg | — |

### 1.5 Privacidad (5) y Servicios (5)

| Ajuste | Qué hace · cómo | Condiciones | Riesgo | Revertir | Comprobar | Equivalente / nota |
|---|---|---|---|---|---|---|
| **Telemetry** | Políticas `AllowTelemetry=0` + servicios DiagTrack y dmwappushservice deshabilitados | — | Seguro | R-reg + R-svc | T-reg + T-svc | Privacidad, no FPS |
| **AdsSuggestions** | 8 valores de `ContentDeliveryManager` y `AdvertisingInfo` a 0 | — | Seguro | R-reg | T-reg | Privacidad |
| **ActivityHistory** | Políticas `EnableActivityFeed`, `PublishUserActivities`, `UploadUserActivities` = 0 | — | Seguro | R-reg | T-reg | Privacidad |
| **Recall** | Política `DisableAIDataAnalysis=1` | Copilot+ PC | Seguro | R-reg | T-reg | Privacidad |
| **ErrorReporting** | `Windows Error Reporting\Disabled=1` | — | Seguro | R-reg | T-reg | Privacidad |
| **SvcSysMain** | Servicio SysMain deshabilitado | Servicio instalado | Moderado · peor con disco mecánico | R-svc | T-svc | Optimizar según tu PC lo omite con HDD |
| **SvcSearch** | Servicio WSearch deshabilitado | — | Moderado · búsqueda de Windows lenta | R-svc | T-svc | **Duplicado** con la pausa temporal del modo juego |
| **SvcXbox** | XblAuthManager, XblGameSave, XboxNetApiSvc deshabilitados | — | Moderado · rompe Game Pass / Store | R-svc | T-svc | Optimizar lo omite si hay juegos Xbox |
| **SvcPrint** | Spooler deshabilitado | — | Moderado · sin impresión ni «Imprimir en PDF» | R-svc | T-svc | Optimizar lo omite si hay impresoras |
| **SvcMisc** | Fax, MapsBroker, RetailDemo, WMPNetworkSvc, diagnosticshub deshabilitados | — | Seguro | R-svc | T-svc | — |

---

## 2. Formas de aplicar ajustes

| Función | Qué hace | Cómo | Condiciones | Riesgos | Revertir | Comprobar | Equivalente |
|---|---|---|---|---|---|---|---|
| **Interruptor de cada ajuste** | Aplica o revierte uno | Trabajo en segundo plano (cola serie) → `Invoke-ZenTweakApply/Revert` | Admin | Los del ajuste | Mismo interruptor | Relee el estado real | — |
| **Optimizar sección** | Aplica los pendientes de una pestaña | Lista revisable: Seguros marcados, Moderados desmarcados, Avanzados excluidos | Admin | Bajo | Revertir sección | Relee estados | Perfiles |
| **Perfiles** (Competitivo, Equilibrado, Portátil, Streaming) | Lista fija de ajustes | Diálogo con casillas: marca Seguros **y Moderados**; Avanzados desmarcados | Admin | **Moderados vienen marcados** | Revertir todo / individual | Relee estados | Optimizar ahora |
| **Optimizar ahora** (según tu PC) | Elige ajustes según portátil/escritorio, hilos, GPU, disco, RAM, impresoras, juegos Xbox | `Get-ZenSmartPlan` → diálogo con el porqué de cada uno y lista de omitidos | Inventario leído · admin | Bajo | Ídem | Ídem | Sustituye al antiguo «recomendados» |
| **Modo prueba 10 min** | Revierte solo si no confirmas | Guarda la hora en `settings.json → Trials`; cada 20 s revisa; diálogo con cuenta atrás de 45 s (si no respondes → revierte) | Ajustes sin reinicio · nunca durante una partida | — | Automático | Diálogo | — |
| **Punto de restauración** | Instantánea de Windows antes de optimizar | `Checkpoint-Computer` (quita temporalmente el límite de 24 h) | Protección del sistema activa | Puede fallar en silencio si está desactivada (se avisa) | Restaurar sistema de Windows | Resultado del comando | — |

---

## 3. Seguridad, reversión y confianza

| Mecanismo | Qué hace | Cómo | Límites |
|---|---|---|---|
| **Copia de seguridad (`backup.json`)** | Guarda el valor original antes de cambiar nada | Se escribe **antes** del primer cambio; si un ajuste falla a medias, se deshace con esa copia | Solo cubre los 47 ajustes, no DNS, perfiles de juego, Hz, inicio escalonado ni modo juego |
| **Revertir todo** | Revierte todos los ajustes con copia | Lote con progreso | Mismo alcance que la copia |
| **Historial de cambios (`changes.json`)** | Lo que aplicaste, revertiste, probaste o Windows deshizo, en palabras simples | Se registra al terminar cada acción (últimos 400) | No registra: DNS, perfiles de juego, Hz, limpieza, desinstalaciones |
| **Volver a hace 7 días** | Revierte lo aplicado en la última semana | Fecha de la copia de cada ajuste | Ídem |
| **Ajustes que Windows deshizo** | Detecta ajustes con copia «aplicado» que ya no lo están | Al terminar el análisis inicial compara copia y estado real; aviso + diagnóstico con «Reaplicar» | Ajustes T-bak nunca se detectan |
| **Restauración del modo juego** | Si MancoLab se cierra en plena partida, al volver a abrirlo restaura prioridades, núcleos y servicios | Guarda el estado en `settings.json → GmRestore` | Si no se abre MancoLab, los servicios vuelven solos al reiniciar Windows (no se cambia su modo de inicio) |
| **Confirmaciones** | Explicación Qué cambia / Qué notarás / Lo que debes saber / Cómo deshacerlo | `ZenTweakDetails` | Solo 13 ajustes tienen explicación completa; el resto muestra la descripción corta |
| **Modo solo lectura** | Sin admin no cambia nada | Comprobación en cada acción | — |
| **Actualizador** | Descarga desde GitHub, comprueba SHA-256 y que sea un `.exe` válido; solo HTTPS | `Save-ZenUpdate` → `Invoke-ZenExeSwap` (guarda `.old`) | La huella viene de la misma release: no protege si alguien entra en la cuenta de GitHub (falta firma) |

---

## 4. Funciones automáticas

| Función | Qué hace | Cómo | Condiciones | Riesgos | Revertir | Comprobar | Equivalente |
|---|---|---|---|---|---|---|---|
| **Detección de juegos abiertos** | Inicia la sesión de medición | Cada 2 s compara procesos con la lista de juegos | «Detectar juegos al abrirlos» | — | Se apaga en Ajustes | Punto verde en «En vivo» | — |
| **Boost automático por juego** | Activa el Modo Boost al abrir ese juego | Perfil del juego → `Start-ZenBoost` | Admin · perfil con Boost | Cierra apps marcadas · **purga RAM siempre** | Se desactiva al cerrar el juego | Toast | **Solapa** con el modo juego |
| **Modo juego automático** | Prioridad alta al juego; apps de fondo a prioridad baja y al último núcleo; descargadores a prioridad mínima; pausa Windows Update, BITS, DoSvc y WSearch | `Start-ZenGameMode` (job) → `Stop-ZenGameMode` al cerrar | Admin · 7 interruptores en Juegos | Discord/OBS más lentos durante la partida | Automático al cerrar el juego | Probado con procesos de prueba: aplica y restaura | **Solapa** con Boost y con «Prioridad alta» por juego (IFEO) |
| **Liberar RAM automática** | Purga la memoria en espera | Cada 10 s: si memoria libre < 15 % (máx. 1 vez cada 2 min) | Admin · en partida | Regla fija, sin mirar paginación | — | Contador en la sesión | **Solapa** con Boost y acción rápida |
| **Detector de tirones** | Registra fotogramas que tardan ≥ 2,5× lo normal y ≥ 12 ms más, con el culpable | ETW (DXGI/D3D9) + procesos (CPU y E/S por proceso) | Admin · DirectX | — | — | Lista en el detalle de la sesión | — |
| **Avisos de temperatura** | Aviso si GPU ≥ 85 °C o CPU ≥ 92 °C durante 15 s | nvidia-smi + LibreHardwareMonitor (CPU solo con sensor real) | NVIDIA / LHM | — | — | Toast | — |
| **Gráfica bajando velocidad** | Aviso si la GPU limita por temperatura o consumo | `nvidia-smi clocks_event_reasons` cada 5 s con carga ≥ 70 % | Solo NVIDIA | — | — | Toast + sesión | — |
| **Búsqueda de actualizaciones** | Al abrir y cada 4 h | API de GitHub + ruta alternativa sin límite | `AutoUpdate` | — | — | Botón arriba | — |
| **Novedades al actualizar** | Cambios desde tu versión anterior | `LastVersion` o registro de la app | — | — | — | — | — |
| **Comprobaciones extra** | TRIM, antivirus, USB, discos, software del fabricante, interrupciones | Job 6 s después de abrir | — | — | — | Diagnóstico | — |
| **Inicio con Windows** | Abre MancoLab minimizado | Tarea programada «MancoLab - Inicio» | Opción en Ajustes | — | Quitar opción | — | — |
| **Arranque escalonado** | Abre programas 60 s después de iniciar sesión | Desactiva su entrada de inicio + tarea «MancoLab - Inicio escalonado» | — | Si se borra MancoLab, la tarea queda | Desmarcar «Retrasar» | Probado: crea tarea con retraso PT1M | — |

---

## 5. Diagnóstico

Todos salen de `Get-ZenDiagnostics` (Hardware.ps1) + `Get-ZenExtraDiagnostics` (UI.Extras.ps1). Ninguno cambia nada por sí solo; el botón de cada uno lleva a la solución.

| Comprobación | Fuente del dato | Condición | Arreglo |
|---|---|---|---|
| Portátil con batería | `Win32_Battery` | Sin cargador | Consejo |
| Plan de energía | Plan activo | No es alto rendimiento | Ajuste UltimatePower |
| Monitor por debajo de sus Hz | `EnumDisplaySettings` (Hz actuales vs máximos) | Hz < máximo | Cambia los Hz (con cuenta atrás para revertir) |
| Resolución por debajo de la nativa | Ídem | — | Consejo |
| RAM por debajo de su velocidad / XMP | `Win32_PhysicalMemory` (ConfiguredClockSpeed vs nominal / SPD) | — | Consejo (BIOS) |
| Canal simple / dual parcial / módulos mezclados | Ranuras y etiquetas de la placa | — | Consejo |
| Poca RAM | Total instalado | < 16 GB | Consejo |
| Windows en HDD | `Get-PhysicalDisk` | — | Consejo |
| Salud y temperatura de discos | `HealthStatus`, `Get-StorageReliabilityCounter` | No sano / ≥ 65 °C | Consejo |
| **Desgaste del SSD** | Contador de fiabilidad (Wear, horas) | ≥ 70 % / ≥ 90 % | Consejo · necesita admin |
| Poco espacio en C: | Volúmenes | < 12 % | Limpieza |
| Driver de GPU antiguo | Fecha del driver | > ~6 meses | Página del driver |
| HAGS / Game DVR / Modo Juego / aceleración del mouse | Estado de los ajustes | Desactivado | Ajuste |
| VBS / HVCI activo | `Win32_DeviceGuard` | — | Información |
| Wi-Fi | Adaptador activo | Wi-Fi | Consejo |
| Red sin optimizar | Ajustes Nagle / NetThrottling | — | Información (**poco útil**, ver §10) |
| Muchos programas de inicio | Registro Run + carpetas | > 10 | Página Inicio |
| Días sin reiniciar | Uptime | > 7 días | Consejo |
| Telemetría activa | Ajuste | — | Información |
| Ajustes de CPU para 4 hilos activos | TimerRes / InterruptModeration con ≤ 4 hilos | — | Revertir |
| **Ajustes que Windows deshizo** | Copia vs estado real | — | Reaplicar |
| **TRIM** | `DisableDeleteNotification` | Desactivado con SSD | `fsutil` (admin) |
| **Dos antivirus** | `SecurityCenter2\AntiVirusProduct` | ≥ 2 activos | Desinstalador |
| **Juegos en HDD** | Letra de unidad → disco físico | Hay SSD con > 60 GB libres | Instrucciones por tienda |
| **Mouse/teclado en hub USB** | Árbol PnP hasta el hub raíz | Pasa por un hub externo | Consejo |
| **Interrupciones altas en reposo** | `PercentDPCTime + PercentInterruptTime` | ≥ 5 % | Medir latencia de drivers |
| **Driver con picos de latencia** | Última medición DPC | ≥ 500 / 1000 µs | Medir de nuevo |
| **Software del fabricante** | Lista de programas vs base de 24 patrones | Quitar / depende | Desinstalador |

**Puntuación del Panel:** 65 % = ajustes recomendados aplicados (ponderados por impacto) + 35 % = diagnósticos correctos. **Premia aplicar ajustes** (ver §10).

---

## 6. Medición y herramientas

| Función | Qué hace | Cómo | Condiciones | Fiabilidad / límites |
|---|---|---|---|---|
| **Contador de FPS** | FPS, media, 1 % y 0,1 % bajos, mín/máx, frametime | ETW de DXGI y D3D9 (eventos Present), como PresentMon | Admin · DirectX 9-12 | No mide Vulkan ni OpenGL |
| **Overlay** | FPS, CPU, GPU, temperatura y cuello de botella sobre el juego | Ventana transparente «siempre encima» | Ventana o sin bordes | No dibuja sobre pantalla completa exclusiva (avisa) |
| **Cuello de botella** | CPU / GPU / límite de Hz / límite del juego | Reglas: GPU ≥ 92 %; GPU < 80 % y CPU ≥ 85 % o núcleo al límite… | En partida | Reglas simples, sin paginación ni frametime |
| **Sesiones** | Guarda cada partida (últimas 15 por juego) con FPS, tirones, temperaturas, modo juego | Al cerrar el juego, si hay ≥ 10 muestras | — | Partidas con contenido distinto no son comparables |
| **Antes y después** | Compara las últimas 3 partidas antes y 3 después de la última optimización | Media simple de FPS medio, 1 % bajos y tirones cada 10 min | Partidas ≥ 2 min | **Sin control de variables ni nivel de confianza** |
| **Estimador de FPS** | FPS estimados por juego, preset y resolución + qué mejorar | Tablas: ~110 GPU, ~200 CPU, 32 juegos (índices aproximados) | Hardware reconocido | Datos cargados a mano, ±25 %, sin fuentes citadas |
| **Temperaturas** | CPU, GPU y discos en una tarjeta | LibreHardwareMonitor/OpenHardwareMonitor → ACPI; nvidia-smi; SMART | — | CPU real solo con LHM abierto |
| **Latencia de drivers** | Peor DPC/ISR por driver en 10 s | ETW del kernel (NT Kernel Logger), dirección → driver | Admin · que nada más use el registro del kernel | **Sin probar en vivo como admin** |
| **Test de polling** | Hz reales del mouse | Raw Input en ventana invisible, mediana de intervalos | — | Necesita mover el mouse 5 s |
| **Sensibilidad entre juegos** | Convierte sensibilidad y cm/360° | Yaw por juego (7 juegos verificados) | — | Solo sin apuntar con mira |
| **Test de reacción** | Tiempo de reacción | Clic al cambiar de color | — | Incluye latencia del sistema |
| **Temporizador 0,5 ms** | Fuerza 0,5 ms mientras MancoLab está abierto | `NtSetTimerResolution` | — | Ver duplicados (§9) |
| **Test de internet** | Descarga, subida, ping, jitter, pérdida | Cloudflare (`speed.cloudflare.com`) + 10 pings a 1.1.1.1 | — | No mide router vs internet ni bufferbloat |
| **Ping y jitter** | 25 pings con gráfica | `Invoke-ZenPing` | — | — |
| **Banco de DNS** | El DNS más rápido | Resolución repetida por proveedor | — | — |
| **Cambiar DNS** | Pone el DNS elegido o automático | `Set-DnsClientServerAddress` | Admin | **No guarda el DNS anterior**: «revertir» = automático (DHCP) |
| **Herramientas de red** | Vaciar DNS, renovar IP, reiniciar Winsock / TCP/IP | `ipconfig`, `netsh` | Admin · confirmación | Winsock/TCP-IP borran configuraciones manuales (no reversible) |
| **Frecuencia de pantalla** | Sube los Hz | `ChangeDisplaySettingsEx` con prueba y 15 s para confirmar | — | Reversible |
| **SFC, DISM, TRIM, CHKDSK** | Reparación y mantenimiento | Consola aparte | Admin | — |
| **Informe y copiar specs** | Exporta HTML / texto | — | — | — |

---

## 7. Mantenimiento

| Función | Qué hace | Cómo | Riesgo | Revertir |
|---|---|---|---|---|
| **Limpieza** (11 categorías) | Temporales, Windows Update, entrega, volcados, miniaturas, registros, launchers, navegadores, papelera, **caché de shaders** | Borra el contenido de rutas en lista blanca (`Test-ZenSafeCleanPath`) | Shaders: tirones las primeras partidas (doble confirmación). Papelera: permanente | **No reversible** (lo avisa) |
| **Liberar RAM** | Purga memoria en espera (o «completa»: también working sets) | `NtSetSystemInformation` | Puede empeorar si se abusa | — |
| **Inicio de Windows** | Activa/desactiva programas de inicio | `StartupApproved` (como el Administrador de tareas) | Bajo | Mismo interruptor |
| **Retrasar (arranque escalonado)** | Ver §4 | — | No disponible para Vanguard, Seguridad, audio y drivers | Desmarcar |
| **Desinstalador** | Lanza el desinstalador oficial y busca restos | Restos: carpetas → Papelera; registro → exporta `.reg` y borra | Medio (restos marcados con cuidado si sigue instalado) | Papelera / `.reg` |
| **Software del fabricante** | Clasifica: se puede quitar / depende / dejar | 24 patrones con explicación | — | — |
| **Modo Boost** | Cierra apps marcadas, plan Máximo Rendimiento, purga RAM, vacía DNS, temporizador 0,5 ms | `Start-ZenBoost` | Cierra apps (puedes perder trabajo sin guardar) | Restaura plan anterior al desactivar |
| **Perfil por juego** | Prioridad alta permanente (IFEO), GPU dedicada, sin FSO, Boost, cerrar apps, overlay | Registro `Image File Execution Options`, `UserGpuPreferences`, `AppCompatFlags\Layers` | Bajo | Desmarcar · **sin copia del valor previo ni historial** |

---

## 8. Otras funciones

| Función | Qué hace | Cómo | Notas |
|---|---|---|---|
| **Asistente local** | Responde intenciones (más FPS, tirones, espacio…) y explica 35 términos | Reglas + glosario, sin internet | Propone acciones con botón, nunca ejecuta solo |
| **Asistente con IA** | Preguntas libres, 30 al día por PC | Worker de Cloudflare → Gemini; resumen del PC sin nombre ni rutas + «ficha oficial» del ajuste | La clave no está en MancoLab |
| **Compartir configuración** | Exporta e importa ajustes, perfiles de juegos, apps del Boost, preferencias y panel | `MANCOLAB1:` + base64(gzip(JSON)) | Al importar: delicados desmarcados, avanzados con «Entiendo» |
| **Panel personalizable** | Tarjetas movibles (cuadrícula libre), ancho, estilo, ocultar | Posiciones en `settings.json` | — |
| **Temas y apariencia** | Oscuro, claro, sistema, 7 colores, vidrio, animaciones | — | — |
| **Guías de juegos** | Ajustes recomendados dentro de 12 juegos | Texto revisado a mano (nov. 2026) | Hay que revisarlas cuando los juegos cambian sus menús |

---

## 9. Duplicados y solapamientos

| Tema | Funciones que hacen lo mismo (o casi) | Propuesta |
|---|---|---|
| **Temporizador** | Ajuste TimerRes (global) · interruptor «Temporizador 0,5 ms» (Utilidades) · opción «Temporizador al abrir MancoLab» (Ajustes) · Modo Boost | Una sola opción clara |
| **Plan de energía** | Ajuste UltimatePower · Modo Boost | Que el Boost no cambie el plan si ya está aplicado (ya lo comprueba) o quitarlo del Boost |
| **Purgar RAM** | Acción rápida · Limpieza · Modo Boost (siempre) · modo juego (< 15 %) | Boost sin purga; automática con mejor criterio |
| **Prioridad del juego** | «Prioridad alta» por juego (IFEO, permanente) · modo juego (temporal) | Dejar solo la del modo juego |
| **Cerrar / frenar apps de fondo** | Modo Boost (las cierra) · modo juego (baja prioridad y núcleos) | Elegir uno como método principal |
| **Pantalla completa (FSO)** | Ajuste FSO global · opción por juego | Dejar solo la opción por juego |
| **Indexación** | Ajuste SvcSearch (permanente) · pausa del modo juego (temporal) | Recomendar la pausa temporal en lugar del ajuste |
| **«Optimizar»** | Optimizar ahora · 4 perfiles · Optimizar sección | Perfiles como «plantillas», Optimizar ahora como camino principal |

---

## 10. Hallazgos: qué corregir

> Estado actualizado en [AUDITORIA-2.7.md](AUDITORIA-2.7.md). En el 16, AutoMaintenance ahora figura como «Puede perjudicar» y no se aplica solo.

Ordenados por importancia. Ninguno es un fallo que rompa el PC; son incoherencias con el criterio «medir y no tocar de más».

1. ✅ *(corregido en 2.7, etapa 1)* **La puntuación premia aplicar ajustes** (65 % del total). Un PC con todos los ajustes aplicados puntúa alto aunque rinda mal. Debería basarse en diagnósticos y mediciones.
2. ✅ *(corregido en 2.7, etapa 1)* **El Modo Boost purga la RAM siempre.** Contradice el criterio acordado; el modo juego ya lo hace solo si falta memoria.
3. ✅ *(corregido en 2.7, etapa 1)* **El perfil Competitivo marca los Moderados**, incluida *Moderación de interrupciones*, aunque la CPU tenga 4 hilos. «Optimizar ahora» sí lo evita; los perfiles no.
4. ✅ *(corregido en 2.7, etapa 1)* **Ajustes con beneficio no demostrado** en perfiles o recomendados: Nagle, NetThrottling, Win32Priority, SystemResponsiveness, CoreParking (con plan Máximo), NtfsLastAccess. Candidatos a la etiqueta «Sin beneficio demostrado».
5. ✅ *(corregido en 2.7, etapa 1)* **Valores que no cambian nada:** `GPU Priority=8` (GamesPriority) y `KeyboardSpeed=31` (KeyboardRepeat) ya son los valores por defecto.
6. ✅ *(corregido en 2.7, etapa 1)* **Modo Juego puede aparecer como «pendiente» estando activo** (Windows lo activa por defecto sin crear las claves).
7. ✅ *(corregido en 2.7, etapa 1)* **UsbSuspend revierte a «1»**, no al valor original guardado.
8. ✅ *(corregido en 2.7, etapa 1)* **DNS: no guarda el anterior.** Si el usuario tenía un DNS propio, «volver» pone el automático.
9. ✅ *(corregido en 2.7, etapa 1)* **Perfil por juego sin copia ni historial** (prioridad IFEO, GPU, FSO): no aparece en Revertir todo ni en el historial.
10. ✅ *(corregido en 2.7, etapa 1)* **Revertir todo e historial no cubren** DNS, Hz, perfiles por juego, arranque escalonado, limpieza ni desinstalaciones. Hay que decir claramente qué cubre.
11. **Antes y después sin estadística:** compara medias de 3 partidas sin control ni nivel de confianza. Base para la prueba A/B.
12. ✅ *(corregido en 2.7, etapa 1)* **Diagnóstico «Red sin optimizar»** se apoya en ajustes de poco efecto; debería sustituirse por diagnóstico real (router vs internet, bufferbloat, Wi-Fi).
13. **Sin probar en vivo como administrador:** latencia de drivers, pausa de servicios del modo juego, exclusiones de Defender, TRIM con `fsutil`.
14. **Estimador:** datos cargados a mano, sin fuentes; conviene citar de dónde sale cada índice o marcarlo como aproximado en cada fila.
15. **Explicaciones completas solo en 13 de 47 ajustes**; el resto solo tiene la descripción corta.
16. ✅ *(corregido en 2.7, etapa 1)* **AutoMaintenance desactiva el TRIM automático**, y el diagnóstico luego pide TRIM: incoherencia a avisar en el ajuste.
17. ✅ *(corregido en 2.7, etapa 1: «Dejar Windows como antes de MancoLab»)* **Arranque escalonado:** la tarea programada queda si se elimina MancoLab sin desmarcar antes.
18. **Actualizador sin firma propia** (solo SHA-256 de la misma release).
