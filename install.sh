#!/bin/bash
# Compila CCUsageBar en esta Mac y la deja arrancando al iniciar sesión.
# Uso:  bash install.sh            instalar o actualizar
#       bash install.sh --quitar   desinstalar
set -euo pipefail

LABEL="local.ccusagebar"
APP_DIR="$HOME/Library/Application Support/CCUsageBar"
BIN="$APP_DIR/CCUsageBar"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
SRC="$(cd "$(dirname "$0")" && pwd)/CCUsageBar.swift"

[ "$(uname)" = "Darwin" ] || { echo "Solo funciona en macOS."; exit 1; }

launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null || true

if [ "${1:-}" = "--quitar" ]; then
    pkill -x CCUsageBar || true
    rm -f "$PLIST" "$BIN"
    echo "Desinstalado."
    exit 0
fi

xcode-select -p >/dev/null 2>&1 || { echo "Faltan las herramientas de Apple. Ejecuta: xcode-select --install"; exit 1; }
command -v claude >/dev/null 2>&1 || [ -x "$HOME/.local/bin/claude" ] || \
    echo "Aviso: no encuentro 'claude'. Instala Claude Code e inicia sesión antes de usar la app."

mkdir -p "$APP_DIR/workspace" "$HOME/Library/LaunchAgents"
echo "Compilando…"
swiftc "$SRC" -o "$BIN"

cat > "$PLIST" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key><string>$LABEL</string>
    <key>ProgramArguments</key><array><string>$BIN</string></array>
    <key>RunAtLoad</key><true/>
    <key>ProcessType</key><string>Interactive</string>
</dict>
</plist>
PLIST

pkill -x CCUsageBar || true
launchctl bootstrap "gui/$(id -u)" "$PLIST"
echo "Listo. Busca el porcentaje en la barra de menú."
