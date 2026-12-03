## MancoLab 2.11.0

**MancoLab** es un optimizador de Windows para gamers: diagnostica qué frena tu PC, aplica ajustes con evidencia (cada uno guarda el valor original y se puede revertir) y mide tus partidas para que veas si algo mejoró de verdad.

### Qué descargar

| Archivo | Para qué sirve |
|---|---|
| **MancoLab.exe** | La aplicación. Es portable: no se instala, se abre con doble clic. |
| MancoLab.exe.sha256 | La huella del archivo, para comprobar que es el original. No hace falta descargarlo. |

### Cómo empezar

1. Descarga **MancoLab.exe** y guárdalo en una carpeta fija.
2. Ábrelo con doble clic y acepta el permiso de administrador.
3. Si Windows muestra «Windows protegió su PC», pulsa **Más información → Ejecutar de todas formas**. Aparece porque el programa es nuevo y no tiene firma digital de pago.
4. Empieza por **Diagnóstico** y después **Optimización → Equilibrado**.

Requisitos: Windows 10 u 11 de 64 bits. No necesita instalar nada más.

### Novedades

- Resultados más claros al aplicar y revertir ajustes, con opción de reintentar.
- Nuevos accesos en Ayuda: comunidad de [Discord](https://discord.gg/pEgjnVzAg) y «Reportar un error».
- MancoLab ahora es de código abierto (licencia MIT).
- Mayor protección para los antitrampas de los juegos.
- Corrección de errores y mejoras de estabilidad.

### Verificación

| Archivo | SHA-256 |
|---|---|
| MancoLab.exe | `9c58e97ce90d43dfe42da461e974ce5b83180e337adf23e4d2828e9b86355ba7` |

Comprobar en PowerShell: `Get-FileHash .\MancoLab.exe -Algorithm SHA256`

Análisis en VirusTotal: [ver el informe](https://www.virustotal.com/gui/file/9c58e97ce90d43dfe42da461e974ce5b83180e337adf23e4d2828e9b86355ba7). Microsoft Defender, Kaspersky, ESET, Bitdefender, Norton y McAfee no detectan nada. Algunos motores marcan el archivo solo por detección automática (aprendizaje automático), algo habitual en programas nuevos sin firma digital.
