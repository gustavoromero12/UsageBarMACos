# CCUsageBar

> ⚠️ **Solo macOS.** Usa AppKit/Cocoa (barra de menú nativa) y `openpty()` de Darwin — no funciona en Windows ni Linux tal cual.

Icono de barra de menú para macOS que muestra el uso de [Claude Code](https://claude.com/claude-code) (`/usage`) sin abrir una terminal ni interrumpir tu sesión actual.

Clic en el icono → corre `/usage` en una pseudo-terminal oculta → te muestra el resultado en un popover con barras de progreso.

## Por qué existe

`/usage` es un comando de barra que solo funciona dentro de una sesión interactiva de Claude Code — no hay un `claude usage` como comando de terminal directo. Esta app abre esa sesión en segundo plano (usando una pseudo-terminal real, no una simulación), le manda `/usage`, reconstruye la pantalla con un mini-emulador de terminal escrito desde cero, y te muestra solo el resultado.

## Seguridad

- 100% Swift, un solo archivo, sin dependencias de terceros.
- No hace ninguna llamada de red propia — solo lee la salida local de tu `claude` ya instalado y autenticado.
- No toca, guarda ni transmite tu token de Claude (vive en el Llavero de macOS; solo `claude` lo usa, esta app nunca lo lee).
- Se compila localmente con `swiftc` (el compilador de Apple) — no hay binario de terceros que descargar ni Gatekeeper que saltar.

## Requisitos

- macOS con Xcode Command Line Tools instaladas (`xcode-select --install` si no las tienes).
- [Claude Code](https://claude.com/claude-code) instalado y autenticado (`claude` debe funcionar desde tu terminal).

## Instalación

```bash
git clone <URL-de-este-repo>
cd CCUsageBar
swiftc CCUsageBar.swift -o CCUsageBar
open CCUsageBar
```

Aparece un icono con forma de gauge en tu barra de menú. Clic para ver tu uso (tarda unos 3-8 segundos en cargar).

Muévelo a `~/Applications` si quieres tenerlo ordenado:

```bash
mkdir -p ~/Applications
mv CCUsageBar ~/Applications/
```

## Arranque automático (opcional)

Para que se abra solo al iniciar sesión o al despertar la Mac, créate un LaunchAgent. Copia esto en `~/Library/LaunchAgents/com.tuusuario.ccusagebar.plist` (ajusta `TU_USUARIO` y la ruta al binario):

```xml
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key>
    <string>com.TU_USUARIO.ccusagebar</string>
    <key>ProgramArguments</key>
    <array>
        <string>/Users/TU_USUARIO/CCUsageBar/CCUsageBar</string>
    </array>
    <key>RunAtLoad</key>
    <true/>
    <key>KeepAlive</key>
    <false/>
    <key>ProcessType</key>
    <string>Interactive</string>
</dict>
</plist>
```

Luego:

```bash
launchctl bootstrap gui/$(id -u) ~/Library/LaunchAgents/com.TU_USUARIO.ccusagebar.plist
```

## Cómo funciona (por dentro)

1. Abre una pseudo-terminal real (`openpty`) y lanza `claude` conectado a ella.
2. Detecta el diálogo de "trust this folder" (si aparece) y lo acepta automáticamente.
3. Manda `/usage` cuando la sesión está lista.
4. Espera a que la pantalla se estabilice (sin nuevos bytes por ~1.4s).
5. Reconstruye la pantalla final con un mini-emulador de terminal (interpreta cursor, colores, bordes ANSI) — no depende de ninguna librería de terminal externa.
6. Parsea el texto reconstruido buscando los porcentajes de uso y las fechas de reset, y los dibuja como tarjetas con barra de progreso.
7. Cierra la sesión de `claude` que abrió.

## Limitaciones conocidas

- Depende del texto que imprime `/usage`. Si una actualización de Claude Code cambia ese formato, la detección puede fallar — en ese caso el popover cae a mostrar el texto plano en vez de romperse en silencio.
- Cada clic abre y cierra una sesión real de Claude Code en segundo plano (toma unos segundos).

## Licencia

MIT — ver [LICENSE](LICENSE).
