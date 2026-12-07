# Recorte

Herramienta ligera de capturas de región con anotación, **nativa para Apple Silicon** (arm64, macOS 14+).
Pensada como alternativa moderna a utilidades clásicas de captura que ya no se actualizan y solo
funcionan bajo Rosetta.

*Lightweight region screenshot tool with annotations, native for Apple Silicon (macOS 14+). English summary below.*

## Funciones

- **⌘⇧9** (configurable) o el icono de la barra de menús → la pantalla se congela.
- Arrastra para seleccionar (Shift = cuadrado). Mueve/redimensiona con los tiradores o con las flechas (Shift = 10 px). ⌘A = pantalla completa.
- Herramientas: lápiz (P), línea (L), flecha (A), rectángulo (R), elipse (E), marcador (M), texto (T), color, deshacer (⌘Z). Shift = 45° / proporción.
- Acciones: copiar (⌘C, ↩ o doble clic), guardar (⌘S, PNG/JPEG), imprimir (⌘P), compartir (menú del sistema), cerrar (Esc).
- Preferencias: atajo, formato, guardado directo en carpeta, reducir Retina a 1x, abrir al iniciar sesión.
- Varios monitores. Sin conexión a internet, sin analíticas, sin cuentas.

## Instalación

### Opción A: descargar el release

1. Descarga `Recorte.zip` desde [Releases](../../releases) y descomprímelo.
2. Mueve `Recorte.app` a **Aplicaciones**.
3. La app no está notarizada por Apple, así que la primera vez macOS la bloquea. Quita la cuarentena:
   ```bash
   xattr -dr com.apple.quarantine /Applications/Recorte.app
   ```
   (o en Ajustes del Sistema › Privacidad y seguridad › «Abrir de todos modos»).
4. Ábrela y concede **Grabación de pantalla** en Ajustes del Sistema › Privacidad y seguridad. Reabre la app.

### Opción B: compilar desde el código

Solo necesitas las Command Line Tools (`xcode-select --install`), no Xcode completo.

```bash
git clone https://github.com/gilllan/recorte-mac.git
cd recorte-mac
./build.sh install
```

**Consejo:** con firma ad-hoc, macOS olvida el permiso de pantalla en cada recompilación. Si creas un
certificado de firma de código autofirmado llamado `Recorte Dev` en tu llavero, `build.sh` lo usa
automáticamente y el permiso se conserva. También puedes indicar otro: `SIGN_ID="Mi certificado" ./build.sh`.

## Cómo está hecho

| Pieza | Implementación |
|---|---|
| Icono en barra de menús | `NSStatusItem` |
| Atajo global | Carbon `RegisterEventHotKey` (no requiere permiso de Accesibilidad) |
| Captura | ScreenCaptureKit (`SCScreenshotManager`), una imagen congelada por pantalla |
| Selección y anotación | `SelectionView` (AppKit) dentro de un `NSPanel` no activante |
| Preferencias | SwiftUI |

Autoprueba de extremo a extremo (simula ratón y teclado, escribe resultados en una carpeta):

```bash
open -W -n --env RECORTE_SELFTEST=/tmp/recorte-test /Applications/Recorte.app && cat /tmp/recorte-test/log.txt
```

## English

Recorte is a menu-bar app for macOS 14+ on Apple Silicon: press ⌘⇧9, drag a region, annotate it
(pencil, line, arrow, rectangle, ellipse, highlighter, text, colors, undo), then copy, save, print or share.
No network access, no analytics. Install from Releases (remove quarantine with the `xattr` command above,
since the app is not notarized) or build with `./build.sh install`. Grant Screen Recording permission on first run.

## Licencia

[MIT](LICENSE)
