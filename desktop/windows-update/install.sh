#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BIN_DIR="${EASYLINUX_BIN_DIR:-$HOME/.local/bin}"
DESKTOP_DIR="${EASYLINUX_DESKTOP_DIR:-$HOME/.local/share/applications}"
SYSTEMD_USER_DIR="${EASYLINUX_SYSTEMD_USER_DIR:-$HOME/.config/systemd/user}"

echo "==> Installing Windows-style Update Manager..."
mkdir -p "$BIN_DIR" "$DESKTOP_DIR" "$SYSTEMD_USER_DIR"

install -m 644 "$SCRIPT_DIR/windows_update_core.py" "$BIN_DIR/windows_update_core.py"
install -m 755 "$SCRIPT_DIR/windows-update-gui.py" "$BIN_DIR/windows-update-gui.py"
install -m 755 "$SCRIPT_DIR/windows-update-agent.sh" "$BIN_DIR/windows-update-agent.sh"

sed "s|%h|$HOME|g" "$SCRIPT_DIR/windows-update.desktop" > "$DESKTOP_DIR/windows-update.desktop"
sed "s|%h|$HOME|g" "$SCRIPT_DIR/windows-update-sleep.desktop" > "$DESKTOP_DIR/windows-update-sleep.desktop"
chmod +x "$DESKTOP_DIR/windows-update.desktop" "$DESKTOP_DIR/windows-update-sleep.desktop"

rm -f "$BIN_DIR/windows-update-listener.py"   # up to 0.4.14
cp "$SCRIPT_DIR/windows-update-agent.service" "$SYSTEMD_USER_DIR/windows-update-agent.service"
if command -v systemctl >/dev/null 2>&1 && [ -z "${EASYLINUX_TEST:-}" ]; then
    systemctl --user daemon-reload || true
    systemctl --user enable windows-update-agent.service || true
    # restart, not just start: the listener of an older version, which opened the window, may still be running
    systemctl --user restart windows-update-agent.service || true
fi

echo "[✓] Windows-style Update Manager installed."
