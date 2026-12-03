<p align="center"><img src="assets/MancoLab-logo.png" width="96" alt="MancoLab"></p>

<h1 align="center">MancoLab</h1>

<p align="center"><b>Optimizador de Windows para gamers que te dice qué cambia, por qué, y si de verdad te sirve.</b><br>
Para quien quiere más FPS estables y menos tirones sin romper su PC. Windows 10 y 11.</p>

<p align="center">
  <a href="https://github.com/jonatan238/MancoLab/releases/latest/download/MancoLab.exe"><img src="https://img.shields.io/badge/Descargar-MancoLab.exe-2ea44f?style=for-the-badge" alt="Descargar MancoLab"></a>
</p>

<p align="center"><a href="https://github.com/jonatan238/MancoLab/releases/latest">Todas las versiones y notas</a> · <a href="https://discord.gg/pEgjnVzAg">Discord</a> · <a href="#preguntas-frecuentes">Preguntas frecuentes</a> · <a href="#english">English</a></p>

---

## Capturas

| Inicio | Diagnóstico |
|---|---|
| ![Inicio](docs/capturas/inicio.png) | ![Diagnóstico](docs/capturas/diagnostico.png) |
| **Optimización** | **Juegos** |
| ![Optimización](docs/capturas/optimizacion.png) | ![Juegos](docs/capturas/juegos.png) |

## Qué hace

- **Diagnóstico:** detecta lo que frena tu PC (monitor por debajo de sus Hz, RAM en un solo canal, XMP apagado, drivers viejos, SSD gastado…) y cómo arreglarlo.
- **Optimización con evidencia:** cada ajuste dice si tiene evidencia sólida, si depende de tu PC o si no sirve. Modo Equilibrado, Rendimiento máximo o Personalizado.
- **Laboratorio:** prueba un ajuste en tu propio juego y te dice si mejoró, empeoró o no cambió nada.
- **Juegos:** detecta tus juegos (Steam, Epic, Riot, Xbox y más), mide FPS, 1 % bajos y tirones, y explica qué limitó cada partida.
- **Modo juego:** mientras juegas, prioriza el juego y pausa lo que molesta; al cerrar todo vuelve a como estaba.
- **Red:** ping, pérdida, jitter y bufferbloat, separando router de internet.
- **Mantenimiento:** limpieza, programas de inicio, desinstalador y apps preinstaladas.
- **Asistente con IA (opcional):** te explica tu diagnóstico y tus partidas con los datos reales de tu PC.

## Qué NO hace

- No «limpia el registro» ni «vacía la RAM» a lo bruto: eso no da FPS.
- No toca archivos de juegos ni interactúa con antitrampas.
- No cambia la BIOS, voltajes ni frecuencias, y no instala drivers.
- No promete «+50 % de FPS». Te muestra lo que se puede medir.

> **MancoLab no modifica archivos de juegos ni interactúa con antitrampas.** No lee ni escribe la memoria de los juegos, no se inyecta en ellos y nunca cierra procesos como Vanguard (`vgc`), EasyAntiCheat o BattlEye.

## Requisitos

- Windows 10 u 11 de 64 bits.
- Permisos de administrador para aplicar ajustes (para mirar, no hacen falta).
- Nada más: usa PowerShell y .NET Framework, que ya vienen con Windows.

## Instalación

MancoLab es **portable**: es un solo archivo y no necesita instalarse.

1. Descarga **[MancoLab.exe](https://github.com/jonatan238/MancoLab/releases/latest/download/MancoLab.exe)**.
2. Guárdalo en una carpeta fija (por ejemplo, `Documentos\MancoLab`).
3. Ábrelo con doble clic y acepta el permiso de administrador.
4. La primera vez, Windows puede mostrar el aviso de SmartScreen (ver abajo).

Se actualiza solo: cuando hay una versión nueva te avisa, la descarga, comprueba su huella SHA-256 y recién ahí la instala.

### Aviso «Windows protegió su PC»

Aparece con programas nuevos que todavía no tienen una firma digital de pago. No significa que tenga un virus.

Pulsa **Más información → Ejecutar de todas formas**.

Si quieres asegurarte de que el archivo es el original, compara su huella (abajo).

## Seguridad

- **Antes de cambiar algo, guarda el valor original.** Cada ajuste se puede revertir de a uno, por sección o todos juntos.
- **Comprueba cada cambio:** después de aplicar o revertir vuelve a leer Windows y te avisa si algo no quedó como debía.
- **Punto de restauración** de Windows antes de optimizar (activado por defecto).
- **Configuración → Dejar Windows como antes de MancoLab** revierte todo con un clic: ajustes, perfiles de juego, DNS, programas de inicio y tareas programadas.

### Verificar la descarga

Cada versión publica la huella SHA-256 de `MancoLab.exe` en el archivo `MancoLab.exe.sha256` y en sus notas. Para comprobarla, abre PowerShell en la carpeta de la descarga:

```powershell
Get-FileHash .\MancoLab.exe -Algorithm SHA256
```

El resultado tiene que ser igual al publicado. Las notas de cada versión también incluyen el enlace a su análisis en VirusTotal.

## Privacidad

MancoLab **no tiene telemetría** ni estadísticas de uso. Todo se guarda en tu PC, en `C:\ProgramData\MancoLab`.

Solo se conecta a internet para:

| Cuándo | A dónde | Qué envía |
|---|---|---|
| Buscar actualizaciones (al abrir y cada 4 h) | GitHub | Nada tuyo: solo pide la página pública de la última versión. |
| Prueba de velocidad (solo si la inicias en Red) | Cloudflare | Datos de relleno para medir la velocidad. |
| Asistente con IA (solo si le preguntas algo) | Servidor de MancoLab en Cloudflare → Google Gemini | Tu pregunta y un resumen de tu PC: componentes, uso actual y estado de los ajustes. Sin tu nombre, sin el nombre del equipo y sin rutas de carpetas. Un identificador anónimo sirve para el límite de 30 preguntas por día. |

**Compartir configuración** crea un texto o archivo con tus ajustes, perfiles de juego y preferencias. No incluye tu nombre, el nombre del equipo ni rutas de carpetas.

## Desinstalar

1. Abre MancoLab y ve a **Configuración → Dejar Windows como antes de MancoLab**.
2. Cierra MancoLab y borra `MancoLab.exe`.
3. Si quieres borrar también tus datos: las carpetas `C:\ProgramData\MancoLab` y `%LOCALAPPDATA%\MancoLab`.

## Preguntas frecuentes

**¿Me pueden banear en VALORANT u otro juego?**
No. MancoLab solo cambia opciones de Windows (registro, servicios y energía). No toca archivos de juegos, no lee su memoria, no se inyecta en ellos y nunca cierra antitrampas.

**¿Cuántos FPS voy a ganar?**
Depende de tu PC. En un equipo con Windows mal configurado se nota mucho; en uno ya bien configurado, poco. Por eso MancoLab no promete números: mide tus partidas antes y después, y el Laboratorio te dice si un ajuste te sirvió.

**¿Es un virus?**
No. El aviso de SmartScreen aparece porque el programa es nuevo y no tiene firma de pago. Puedes comprobar la huella SHA-256 y ver el análisis de VirusTotal de cada versión.

**¿Sirve en notebook?**
Sí. MancoLab detecta si es portátil y no te recomienda ajustes que gastan más batería o calientan más. Con la notebook enchufada se nota más.

**¿Algo anda peor después de optimizar?**
Configuración → Dejar Windows como antes de MancoLab. Después puedes probar los ajustes de a uno con el Laboratorio.

## Comunidad y soporte

- **Discord:** [discord.gg/pEgjnVzAg](https://discord.gg/pEgjnVzAg) para preguntas, resultados y novedades.
- **Errores:** usa **Ayuda → Reportar un error** dentro de MancoLab. Abre el formulario con tu versión y tu Windows ya completados y copia el registro de actividad para que lo pegues. También puedes abrirlo directamente: [Nuevo reporte de error](https://github.com/jonatan238/MancoLab/issues/new?template=reporte-de-error.yml).
- **Ideas y preguntas:** en [Discussions](https://github.com/jonatan238/MancoLab/discussions).

## Código fuente

MancoLab es de código abierto: todo lo que hace está en este repositorio, escrito en PowerShell y WPF.

- `MancoLab.ps1` y `src/`: la aplicación.
- `tests/`: pruebas automáticas (`powershell -ExecutionPolicy Bypass -File tests\Run-Tests.ps1`). Simulan el registro y los servicios, así que no cambian nada en tu Windows.
- `build/Build-MancoLab.ps1`: genera `MancoLab.exe` y su huella SHA-256.
- Para abrirlo sin compilar: `Iniciar MancoLab.bat`.

## Licencia

[MIT](LICENSE): puedes usarlo, estudiarlo, modificarlo y compartirlo libremente, manteniendo el aviso de copyright. Se ofrece tal cual, sin garantía: cada cambio se puede revertir, pero lo usas bajo tu propia responsabilidad.

---

## English

**MancoLab** is a free Windows 10/11 optimizer for gamers. It diagnoses what is holding your PC back, applies evidence-based tweaks (each one saves the original value and can be reverted), measures your games (FPS, 1 % lows, stutters) and lets you A/B test a tweak in your own game.

- **[Download MancoLab.exe](https://github.com/jonatan238/MancoLab/releases/latest/download/MancoLab.exe)**: portable, no installation needed. Requires 64-bit Windows 10 or 11 and administrator rights to apply changes.
- **SmartScreen warning:** the app is new and not code-signed yet. Click *More info → Run anyway*. You can verify the file with `Get-FileHash .\MancoLab.exe -Algorithm SHA256`.
- **Anti-cheat safe:** MancoLab never modifies game files, never reads or writes game memory, never injects into games and never closes anti-cheat processes.
- **Privacy:** no telemetry. It only goes online to check for updates, for the network speed test you start, and for the optional AI assistant.
- **Undo everything:** Settings → *Dejar Windows como antes de MancoLab*.
- **Open source** under the [MIT license](LICENSE). Community: [Discord](https://discord.gg/pEgjnVzAg).

The app is currently in Spanish.
