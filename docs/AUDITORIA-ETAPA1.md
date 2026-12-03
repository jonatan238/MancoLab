# MancoLab — Etapa 1: auditoría del código real y plan técnico

Fecha: 26/11/2026 · Versión auditada: 2.7.0 (publicada) · Sin cambios de código en esta etapa.

Método: lectura del código fuente (no de la documentación), análisis automático de funciones con el parser de PowerShell, búsqueda de todas las operaciones que modifican Windows, y datos reales de este PC (log, `lab.json`, `games.json`).

---

## 1. Estado actual

### Arquitectura

| Capa | Archivos | Qué hace |
|---|---|---|
| Arranque | `MancoLab.ps1` | Carga módulos, elevación, modo vista previa. |
| Núcleo | `Core.ps1` | Datos (`%ProgramData%\MancoLab`), JSON atómico, registro, servicios, powercfg. |
| Motor de ajustes | `Tweaks.ps1` | 47 ajustes, evidencia por ajuste, copia de seguridad y reversión. |
| Análisis | `Insights.ps1`, `Engine.ps1`, `Hardware.ps1`, `Network.ps1` | Modo juego, culpables, estimador, diagnóstico de partida, veredicto del Laboratorio, drivers, red. |
| Funciones extra | `Booster.ps1`, `Games.ps1`, `Cleaner.ps1`, `Uninstall.ps1`, `Update.ps1`, `Share.ps1`, `AI.ps1`, `Assistant.ps1` | Procesos, juegos, limpieza, desinstalador, actualizaciones, exportar configuración, asistente. |
| Nativo | `Native.cs` (C#, compilado en caliente) | FPS por ETW, latencia DPC/ISR, polling del mouse, Wi-Fi, generador de carga. |
| Interfaz | `MainWindow.xaml`, `UI.*.ps1` (8 archivos) | WPF. Trabajos en segundo plano con dos grupos de runspaces (uno en serie para cambios, otro en paralelo para lecturas). |

Tamaño: ~13 500 líneas, **458 funciones** en 24 archivos.

### Funciones por área

| Área | Estado | Observaciones |
|---|---|---|
| Ajustes (aplicar/revertir) | ✅ Funciona | Probado en real a lo largo del desarrollo; sin pruebas automáticas. |
| Revertir todo / quitar rastro | ✅ Funciona | Cubre ajustes, perfiles de juego y DNS. |
| Modo juego automático | ✅ Funciona | Restaura prioridades, afinidad y servicios al cerrar el juego; guarda el estado por si MancoLab se cierra. |
| Medición de FPS | ⚠️ Parcial | Solo DirectX (DXGI/D3D9). **Vulkan y OpenGL no se miden.** |
| Laboratorio A-B-A-B | ⚠️ Recién corregido | Se rehízo esta semana con datos reales. Falta validarlo en más juegos y PCs. |
| Diagnóstico de partida | ✅ Funciona | Las reglas se probaron con datos simulados. |
| GPU (uso, temperatura, VRAM) | ⚠️ Solo NVIDIA | Usa `nvidia-smi`. En AMD/Intel no hay uso ni temperatura de GPU, así que tampoco hay análisis de cuello de botella. |
| Temperatura de CPU | ⚠️ Limitada | Solo con LibreHardwareMonitor abierto o si la placa expone ACPI. |
| Red | ✅ Probado en real (Ethernet) | Wi-Fi sin probar con datos reales. |
| Drivers / estado de Windows | ✅ Probado en real | Solo lectura. |
| Actualizaciones | ✅ Funciona | Verifica la huella SHA-256. La firma RSA está programada pero no activa (falta crear la clave). |
| Asistente IA | ✅ Funciona | La clave vive solo en el Worker de Cloudflare. |
| Modo simple / avanzado | ❌ No existe | Toda la interfaz tiene un único nivel. |
| Pruebas automáticas | ❌ No existen | No hay carpeta de pruebas ni Pester. Solo vista previa y pruebas manuales. |

---

## 2. Problemas encontrados

### Críticos (pueden hacer perder la reversibilidad)

> **Estado (26/11/2026): los tres están corregidos en la 2.7.1** y cubiertos por pruebas (ver `docs/PRUEBAS.md`). La recuperación del Laboratorio tras un cierre está pendiente de probarse en real.

1. **Si `backup.json` se corrompe, se pierden todas las copias de seguridad.** `Read-ZenJson` (Core.ps1:205) devuelve un objeto vacío ante cualquier error de lectura, sin avisar. El siguiente ajuste guarda encima y los valores originales desaparecen para siempre. Hoy solo protege la escritura atómica: no hay copia de respaldo del archivo ni verificación de integridad.
2. **Si MancoLab se cierra durante una prueba del Laboratorio, el ajuste puede quedar en el estado contrario.** El estado de la prueba solo está en memoria (`$script:Lab`). Si se cuelga o se cierra a mitad de prueba, al volver a abrir nada lo devuelve a como estaba. El modo juego sí guarda su estado (`GmRestore`); el Laboratorio no.
3. **No se comprueba que un ajuste haya quedado aplicado o revertido.** `Invoke-ZenTweakApply` y `Invoke-ZenTweakRevert` (Tweaks.ps1:794 y 852) escriben y dan el resultado por bueno sin volver a leer el estado. Si Windows o una directiva de grupo pisa el valor, MancoLab dice «aplicado» igual.

### Importantes

4. **«Revertir» usa valores por defecto en dos casos, no el valor original:**
   - Si no hay copia del ajuste (Tweaks.ps1:871). Por ejemplo, ajustes aplicados por otra herramienta.
   - Si el valor ya era el del ajuste antes de aplicarlo (Tweaks.ps1:806): en ese caso guarda «el de Windows» en lugar del que había.
   Es una decisión de diseño razonable, pero choca con la regla del plan «recuperar los valores originales» y no se le explica al usuario.
5. **`Hibernation`, `DynamicTick` y otros ajustes con reversión fija.** El revert ejecuta un comando fijo (`powercfg /hibernate on`, `bcdedit /deletevalue`) en lugar de volver al valor leído antes. Es correcto en el caso normal, pero no si el valor original era otro.
6. **Errores silenciados.** Hay 105 `catch { }` vacíos y 63 `-ErrorAction SilentlyContinue`. Muchos son legítimos (lecturas opcionales), pero en operaciones que modifican Windows ocultan fallos. Por ejemplo, `Start-Service` al revertir servicios no avisa si falla.
7. **Medición de FPS incompleta.** Solo escucha a DXGI y D3D9 (Native.cs:519-520). Los juegos Vulkan u OpenGL (algunos con anticheat, emuladores, Minecraft Java, juegos Linux-port) quedan sin FPS y sin diagnóstico. PresentMon resuelve esto con el proveedor `Microsoft-Windows-DxgKrnl`.
8. **La GPU y la VRAM dependen de NVIDIA.** Windows ya ofrece contadores de rendimiento «GPU Engine» y «GPU Adapter Memory» para cualquier marca, y no se usan.
9. **Consumo propio de MancoLab sin medir.** El panel lanza `nvidia-smi.exe` como proceso nuevo en cada lectura de GPU (UI.Dashboard.ps1:728). No hay medición de cuánta CPU y RAM gasta MancoLab mientras juegas.

### Menores

10. **Función duplicada:** `ConvertTo-ZenHtmlText` está definida dentro de dos funciones (Hardware.ps1:542 y UI.Platform.ps1:820). Hoy son iguales, pero es un riesgo si una cambia.
11. **Cinco funciones sin uso:** `Get-ZenProcesses`, `Format-ZenChanges`, `Add-ZenAsstChips`, `Get-ZenRes`, `Get-ZenLabFor`. (`New-ZenFileSignature` sí se usa, desde el build.)
12. **Archivos grandes** que mezclan muchas responsabilidades: `UI.Pages.ps1` (1415 líneas, 76 funciones) y `UI.Extras.ps1` (1015 líneas, 53 funciones). Hacen más lento revisar y probar.
13. **La documentación se desfasa.** `INVENTARIO-TECNICO.md` y `AUDITORIA-2.7.md` describen la 2.7.0 inicial, no los cambios del Laboratorio de esta semana.

### Operaciones que modifican Windows y cómo se revierten

| Operación | Dónde | Reversión |
|---|---|---|
| 47 ajustes (registro, servicios, powercfg, bcdedit, red, Defender) | Tweaks.ps1 | ✅ Copia en `backup.json` antes de tocar nada; deshace cambios parciales si falla. |
| Perfiles por juego (prioridad, pantalla completa, GPU) | Booster.ps1 | ✅ Copia exacta en `gameflags.json`. |
| Modo juego (prioridad, afinidad, pausa de servicios) | Insights.ps1 | ✅ Temporal; se restaura al cerrar el juego y queda guardado por si MancoLab se cierra. |
| DNS | Network.ps1 | ✅ Copia en `settings.DnsBackup`. |
| Laboratorio (activa y desactiva un ajuste) | UI.Platform.ps1 | ⚠️ Vuelve a como estaba al terminar o cancelar, pero **no si MancoLab se cierra a mitad de prueba**. |
| Reset de Winsock / TCP-IP | Network.ps1 | ❌ No reversible, pero se avisa antes. |
| Limpieza de archivos y papelera | Cleaner.ps1 | ❌ No reversible por naturaleza; se avisa. |
| Cerrar procesos (Boost) | Booster.ps1 | ❌ No reversible por naturaleza. |
| Activar TRIM | UI.Extras.ps1:557 | Corrige un problema, no necesita reversión. |
| Tareas programadas (inicio automático, inicio diferido) | UI.Pages.ps1, UI.Extras.ps1 | ✅ Se eliminan al desactivar la opción. |

### Seguridad y permisos

- ✅ No usa `Invoke-Expression`. Las salidas de red son solo GitHub, Cloudflare (prueba de velocidad), el Worker de IA y webs de drivers.
- ✅ Las actualizaciones verifican SHA-256 y la cabecera del exe; la firma RSA está lista pero sin clave.
- ✅ Cada función de administrador comprueba `$script:IsAdmin` (41 comprobaciones).
- ⚠️ Los datos (`backup.json` y demás) están en `%ProgramData%\MancoLab` sin verificar integridad (ver problema 1).

---

## 3. Riesgos del plan de 10 etapas

| Riesgo | Detalle | Cómo lo manejaría |
|---|---|---|
| **Probar ajustes en Windows real** | Las pruebas de la Etapa 2 que aplican y revierten ajustes tocan el sistema. | Usar **Windows Sandbox** (incluido en Windows 11 Pro): una Windows desechable donde aplicar y revertir sin tocar tu PC. Sin Sandbox, solo pruebas de lectura y en `HKCU` de prueba. |
| **Herramientas de prueba** | PowerShell 5.1 trae Pester 3.4 (viejo). Instalar Pester 5 requiere descargarlo. | Pedir permiso para instalar Pester 5 desde PowerShell Gallery, o usar un arnés propio sin dependencias. |
| **Etapa 6 contra la filosofía actual** | Hoy MancoLab oculta o desaconseja ajustes «sin evidencia» o «perjudiciales» (por ejemplo, el Laboratorio esconde los que no cambian FPS). La Etapa 6 pide mostrar todo y dejar decidir. | No es un conflicto técnico, sino una decisión: hay que definir qué ajustes van a **Nivel 4 (bloqueado)**. Mi propuesta: `InputQueue` (puede perder pulsaciones) y `AutoMaintenance` (apaga el TRIM) a Nivel 3 con confirmación; nada de lo actual merece Nivel 4. |
| **Modo simple / avanzado afecta a todo** | La Etapa 3 cambia cómo se muestran todas las pantallas. | Hacerla antes de rediseñar el dashboard y el diagnóstico (como pide el plan), con componentes reutilizables para no duplicar texto. |
| **Archivos grandes** | Agregar las etapas 4 a 10 sobre `UI.Pages.ps1` y `UI.Extras.ps1` los haría inmanejables. | En la Etapa 3, separar por página (`UI.Optimize.ps1`, `UI.Diagnose.ps1`…) sin cambiar comportamiento. |
| **Hardware sin probar** | Sin AMD, sin Intel Arc, sin Windows 10, sin HDD, sin Wi-Fi. | Pruebas simuladas y marcar claramente como «pendiente de validar en real». |

---

## 4. Archivos a modificar por etapa

| Etapa | Archivos principales |
|---|---|
| 2 · Pruebas y reversibilidad | `Core.ps1` (lectura segura de JSON y copia rotativa de `backup.json`), `Tweaks.ps1` (verificación posterior, valor original en reverts fijos), `UI.Platform.ps1` (recuperar el Laboratorio tras un cierre), nueva carpeta `tests/` |
| 3 · Sistema visual y modos | `MainWindow.xaml`, `Theme.*.xaml`, `UI.Core.ps1` (componentes), división de `UI.Pages.ps1` y `UI.Extras.ps1` |
| 4 · Dashboard | `UI.Dashboard.ps1`, `Hardware.ps1` (GPU por contadores de Windows) |
| 5 · Diagnóstico | `Engine.ps1`, `Insights.ps1`, `Hardware.ps1` |
| 6 · Motor de optimización | `Tweaks.ps1` (niveles de riesgo e impacto, fichas), `UI.Pages.ps1` → `UI.Optimize.ps1`, `Share.ps1` (perfiles) |
| 7 · Laboratorio | `Native.cs` (proveedor DxgKrnl para Vulkan/OpenGL), `Engine.ps1`, `UI.Platform.ps1` |
| 8 · Sesiones y perfiles | `UI.Games.ps1`, `Games.ps1`, `Booster.ps1` |
| 9 · Hardware, red y periféricos | `Hardware.ps1`, `Network.ps1`, `Native.cs` |
| 10 · Ayuda y asistente | `Assistant.ps1`, `UI.Assistant.ps1`, nuevo contenido de ayuda |

## Avance del plan (26/11/2026)

| Etapa | Estado | Versión |
|---|---|---|
| 1 · Auditoría | ✅ | — |
| 2 · Pruebas y reversibilidad | ✅ salvo 15 ajustes que necesitan Windows real (Sandbox) | 2.7.1 |
| GPU de cualquier marca | ✅ VRAM y uso por contadores de Windows (temperatura AMD/Intel: no disponible) | 2.8.0 |
| FPS en Vulkan/OpenGL | ⏳ Pendiente: necesita un juego Vulkan para validarlo. Hoy MancoLab avisa cuando no puede medir | — |
| 3 · Sistema visual, modo simple/avanzado | ✅ (`docs/DISENO.md`) | 2.8.0 |
| 4 · Inicio | ✅ Componentes y actividad reciente, con origen de cada dato | 2.8.0 |
| 5 · Diagnóstico | ✅ Informe con prioridades y carga con contexto | 2.8.0 |
| 6 · Motor de optimización | ✅ 3 modos, niveles 1-4, impacto, resumen antes de aplicar, ficha por ajuste | 2.8.0 |
| 7 · Laboratorio | ✅ Gráfico por segundo; tramos inestables se repiten. Pendiente: medir procesos de fondo por tramo | 2.8.0 |
| 8 · Sesiones | ✅ Comparación con la partida anterior. Ya existían perfiles por juego y modo juego temporal | 2.8.0 |
| 9 · Hardware y periféricos | ✅ Tarjeta de periféricos (monitor Hz actual frente al máximo). Ya existían drivers y red | 2.8.0 |
| 10 · Ayuda | ✅ Primeros pasos con estado real, diccionario con buscador, preguntas frecuentes | 2.8.0 |

## 5. Orden recomendado

El orden del plan es correcto. Solo propongo dos ajustes:

1. **Etapa 2 primero, empezando por los 3 problemas críticos.** Son pequeños, protegen a los usuarios que ya tienen la 2.7.0 y conviene publicarlos pronto como 2.7.1 antes de seguir.
2. **Mover la medición de FPS en Vulkan/OpenGL (Etapa 7) y la GPU de cualquier marca (Etapa 9) antes de la Etapa 4.** El dashboard y el diagnóstico de las etapas 4 y 5 dependen de esos datos. Sin ellos, quien tenga AMD o juegue títulos Vulkan vería pantallas vacías.

Queda: **2 → (GPU genérica + FPS Vulkan) → 3 → 4 → 5 → 6 → 7 → 8 → 9 → 10**.

## 6. Pruebas necesarias

| Tipo | Qué cubre | Dónde |
|---|---|---|
| Automáticas sin tocar Windows | Veredicto del Laboratorio, diagnóstico de partida, veredicto de RAM, red, lectura y escritura de JSON (incluido archivo corrupto), copia de seguridad | En cualquier PC |
| Automáticas de ajustes | Aplicar → verificar → revertir → comparar con el original, para los 47 ajustes; fallos a mitad; sin permisos de administrador | Windows Sandbox |
| Simuladas | Sin NVIDIA, portátil, sin sensores, Windows 10, HDD | Datos de inventario simulados |
| Reales (tu PC) | Medición de FPS, Laboratorio, modo juego, red | Manual, con tu aprobación |
| Pendientes | AMD/Intel reales, Windows 10 real, Wi-Fi real, firma de actualizaciones | Necesitan otro equipo o la clave |

---

## 7. Decisiones que necesito antes de empezar la Etapa 2

1. **¿Puedo usar Windows Sandbox** para las pruebas que aplican y revierten ajustes? Hay que activarlo una vez en «Características de Windows» y reiniciar.
2. **¿Puedo instalar Pester 5** (el framework de pruebas estándar de PowerShell) desde PowerShell Gallery, o prefieres un arnés propio sin descargas?
3. **¿Publicamos como 2.7.1 los 3 arreglos críticos** apenas estén probados, antes de seguir con el resto de la Etapa 2?
