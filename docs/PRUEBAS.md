# MancoLab — Pruebas

Ejecutar todas las pruebas:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tests\Run-Tests.ps1
```

Una sola parte: `-Filter Tweaks` (o `Logic`, `Storage`). Cada archivo corre en su propio proceso con una carpeta de datos temporal; **nunca toca `%ProgramData%\MancoLab` ni el Windows real**.

Sistema propio, sin descargas (`tests/TestKit.ps1`: `Describe`, `It`, `Assert-*`). No necesita Pester.

---

## Resultado actual — 26/11/2026, versión 2.8.0

**101 correctas · 0 fallidas.** Además: las 17 páginas abren en la vista previa sin errores en el registro (tema oscuro y claro).

Pruebas añadidas en 2.8.0: carga con contexto del diagnóstico (6), motor de optimización — niveles, impacto, modos Equilibrado y Rendimiento máximo, resumen (9), comparación de partidas (5).
Comprobado en Windows real (solo lectura): VRAM por contadores de Windows = nvidia-smi (0,64 de 6,0 GB); lectura de periféricos (1 mouse, 3 teclados, 3 audio + 16 virtuales, 25 USB).

### 1. Pruebas automáticas `[AUTO]` — lógica pura, sin tocar Windows

| Área | Pruebas | Qué comprueba |
|---|---|---|
| Laboratorio · veredicto | 8 | Mejora, empeora, sin diferencia, no comparable, datos insuficientes, tramo inestable; no declara mejora si solo gana una ronda. |
| Laboratorio · FPS por segundo | 3 | La mediana ignora un menú; detecta el bajón real de la prueba del 24/11 (tramo 1, 56 % estable). |
| Laboratorio · consejo | 5 | Te sirve / no te conviene / no cambia nada / repetir, incluido el caso real mixto de Power Throttling. |
| Memoria | 4 | Liberar solo en el caso concreto; con presión real diagnosticar y nunca liberar. |
| Red | 3 | Notas de bufferbloat. |
| Registro (utilidades) | 4 | Comparación de valores y recuperación del tipo guardado. |
| Guardado de datos | 4 | Ida y vuelta; `.bak` solo en archivos críticos. |
| Archivos dañados | 5 | `backup.json` cortado a mitad se recupera del `.bak`; sin copia se aparta el dañado; vacío = dañado; bloqueado = la operación se detiene. |
| Catálogo de ajustes | 5 | Identificadores únicos, campos válidos, evidencia, reversión para todo ajuste con aplicación propia, **sin conflictos** entre ajustes. |

### 2. Pruebas simuladas `[SIMULADO]` — motor real, registro y servicios en memoria

Se ejecuta el código real de `Invoke-ZenTweakApply` / `Invoke-ZenTweakRevert`, pero `Read/Write/Remove-ZenReg` y los servicios se sustituyen por un almacén en memoria con valores originales realistas: la mitad no existe y la otra mitad tiene otro valor.

| Prueba | Resultado |
|---|---|
| **32 ajustes de registro y servicios**: aplicar → comprobar estado → revertir → **comparar con el original exacto** (incluido «no existía») | ✅ los 32 |
| Aplicar dos veces no pisa el valor original guardado | ✅ |
| Falla a mitad (acceso denegado en el 2.º valor) → deshace lo que alcanzó a cambiar | ✅ |
| Sin permisos (falla la 1.ª escritura) → no cambia nada | ✅ |
| Una directiva bloquea el valor → avisa en vez de decir «aplicado» y se puede revertir | ✅ |
| Al revertir un valor no vuelve → conserva la copia para reintentar | ✅ |
| `backup.json` dañado → se revierte igual con la copia anterior | ✅ |
| Lote de 6 ajustes: aplicar y revertir todo | ✅ |

### 3. Pruebas en Windows real

| Prueba | Cómo | Resultado |
|---|---|---|
| La verificación nueva reconoce los ajustes realmente aplicados (sin falsos fallos) | Solo lectura en el PC del desarrollador: 22 ajustes aplicados | ✅ 22/22 |
| Aviso de archivo dañado | Vista previa con un `backup.json.danado-*` en una carpeta temporal | ✅ se muestra |
| Laboratorio con datos reales | Valorant, 24/11 (5 pruebas) | ✅ motivó los arreglos de esta versión |

### 4. Pendientes (no probados todavía)

| Qué | Por qué falta | Cómo se probaría |
|---|---|---|
| **15 ajustes con powercfg, bcdedit, red, Defender o comprobación propia**: UltimatePower, GameMode, CoreParking, HVCI, MouseAccel, UsbSuspend, PcieAspm, DynamicTick, KeyboardRepeat, Nagle, InterruptModeration, NicPowerSaving, Hibernation, MsiMode, DefenderGames | Cambian Windows de verdad; no se simulan | Windows Sandbox (Windows 11 Pro) o un PC de pruebas |
| Aplicar y revertir los 32 de registro **en el Windows real** | La simulación prueba el motor, no el registro real | Windows Sandbox |
| Recuperar el Laboratorio tras cerrar MancoLab a mitad de prueba | Necesita una prueba real como administrador | Manual: empezar una prueba, cerrar MancoLab, volver a abrirlo |
| PCs sin NVIDIA (AMD, Intel) | No hay hardware | Datos de inventario simulados (próxima etapa) y usuarios con ese hardware |
| Windows 10, disco mecánico, Wi-Fi | No hay hardware | Ídem |
| Actualización firmada | La clave de firma no está creada | Cuando se cree la clave |
