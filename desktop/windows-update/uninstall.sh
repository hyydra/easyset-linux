#!/usr/bin/env bash
set -euo pipefail

BIN_DIR="${EASYLINUX_BIN_DIR:-$HOME/.local/bin}"
DESKTOP_DIR="${EASYLINUX_DESKTOP_DIR:-$HOME/.local/share/applications}"
SYSTEMD_USER_DIR="${EASYLINUX_SYSTEMD_USER_DIR:-$HOME/.config/systemd/user}"

echo "==> Uninstalling Windows-style Update Manager..."
if command -v systemctl >/dev/null 2>&1 && [ -z "${EASYLINUX_TEST:-}" ]; then
    if systemctl --user is-active --quiet windows-update-agent.service 2>/dev/null; then
        systemctl --user stop windows-update-agent.service || true
    fi
    systemctl --user disable windows-update-agent.service 2>/dev/null || true
    systemctl --user daemon-reload || true
fi

rm -f "$SYSTEMD_USER_DIR/windows-update-agent.service"
rm -f "$BIN_DIR/windows_update_core.py"
rm -f "$BIN_DIR/windows-update-gui.py"
rm -f "$BIN_DIR/windows-update-listener.py"
rm -f "$BIN_DIR/windows-update-agent.sh"
rm -f "$DESKTOP_DIR/windows-update.desktop"
rm -f "$DESKTOP_DIR/windows-update-sleep.desktop"

echo "[✓] Windows-style Update Manager uninstalled."
