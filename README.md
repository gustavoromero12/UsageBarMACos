# CCUsageBar

> ⚠️ **Solo macOS.** Usa AppKit y `openpty()` de Darwin.

Icono en la barra de menú que muestra tu uso de [Claude Code](https://claude.com/claude-code) (`/usage`) sin abrir una terminal ni interrumpir tu sesión.

## Qué hace

- Porcentaje de la sesión actual y una mini barra de color en la barra de menú.
- Se actualiza sola cada 5 minutos y al despertar la Mac.
- Avisos al pasar el 80% y el 95%, y cuando un límite se reinicia.
- Panel en español con tarjetas y cuenta regresiva ("Se reinicia en 2 h 15 min").
- Modo pequeño y grande.
- Panel flotante: botón de pin o arrastrarlo fuera de la barra. Recuerda tamaño y posición.

## Requisitos

- macOS 11 o posterior (Apple Silicon o Intel). Probada en macOS 26.
- Herramientas de línea de comandos de Apple: `xcode-select --install`
- [Claude Code](https://claude.com/claude-code) instalado y con sesión iniciada con un plan de suscripción: abre `claude` una vez y comprueba que `/usage` muestre porcentajes. Probada con la versión 2.1.358.

## Instalación

```bash
git clone https://github.com/gustavoromero12/UsageBarMACos.git
cd UsageBarMACos
bash install.sh
```

El script compila la app en tu Mac, la copia a `~/Library/Application Support/CCUsageBar/` y la deja arrancando al iniciar sesión.

**Actualizar:** `git pull && bash install.sh`
**Desinstalar:** `bash install.sh --quitar`

Si instalaste una versión anterior creando tu propio LaunchAgent a mano, quítalo primero para no tener dos:

```bash
launchctl bootout gui/$(id -u)/NOMBRE_DE_TU_AGENTE
rm ~/Library/LaunchAgents/NOMBRE_DE_TU_AGENTE.plist
```

## Uso

| Acción | Cómo |
|---|---|
| Abrir el panel | Clic en el icono |
| Menú (actualizar, tamaño, flotante, salir) | Clic derecho |
| Mover el icono | ⌘ + arrastrar |
| Dejar el panel fijo | Botón de pin, o arrastrarlo fuera de la barra |

**Avisos:** se envían con `osascript`. Si no aparecen, activa las notificaciones de **Editor de Scripts** en Ajustes del Sistema → Notificaciones.

## Consumo

En reposo usa unos 30 MB de memoria. Cada actualización abre Claude Code unos segundos en segundo plano (pico de unos 200 MB). Consultar `/usage` no envía ningún mensaje al modelo.

## Seguridad

- Un solo archivo Swift, sin dependencias de terceros, compilado en tu propia Mac.
- No hace llamadas de red propias: la conexión la hace tu `claude`.
- No lee ni guarda tu token.
- Abre `claude` siempre en una carpeta propia y vacía (`~/Library/Application Support/CCUsageBar/workspace`), y solo ahí acepta el diálogo "trust this folder".
- La sesión oculta arranca con `--safe-mode`: no carga plugins, hooks, conectores MCP ni CLAUDE.md, y no escribe en tu historial de prompts. En versiones de Claude Code sin esa opción, reintenta sin ella.

## Cómo funciona

1. Lanza `claude` en una pseudo-terminal oculta.
2. Envía `/usage` y espera a que la pantalla se estabilice.
3. Reconstruye la pantalla con un mini emulador de terminal y extrae porcentajes y reinicios.
4. Cierra la sesión.

## Limitaciones

- Depende del texto en inglés que imprime `/usage`. Si Claude Code cambia ese formato, la app puede dejar de leerlo hasta que se ajuste.
- Si no hay sesión iniciada, muestra un error tras 30 segundos.

## Licencia

MIT — ver [LICENSE](LICENSE).
