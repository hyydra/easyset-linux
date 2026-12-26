#!/usr/bin/env bash
# Install the easylinux update check (per user, no root): a daily timer that tells you when a newer
# easylinux release exists and updates only after you click "Update now".
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/../.." && pwd)"
BIN_DIR="$HOME/.local/bin"
CONF_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/easylinux"
UNIT_DIR="$HOME/.config/systemd/user"
if [ -z "${ES_TEST:-}" ] && command -v systemctl >/dev/null 2>&1; then
  UD="$(systemctl --user show -p UnitPath --value 2>/dev/null | tr ' ' '\n' | grep -m1 "^$HOME/.*/systemd/user$" || true)"
  [ -n "$UD" ] && UNIT_DIR="$UD"
fi

echo "==> easylinux update check"
command -v python3 >/dev/null 2>&1 || { echo "[skip] python3 not found"; exit 0; }
mkdir -p "$BIN_DIR" "$CONF_DIR"
install -m 755 "$SCRIPT_DIR/easylinux-update.py" "$BIN_DIR/easylinux-update"

# remember where the git clone is, so "update" can fast-forward it (not when installed from a package)
if [ -d "$ROOT_DIR/.git" ] && [ -w "$ROOT_DIR" ]; then
  printf '%s\n' "$ROOT_DIR" > "$CONF_DIR/source"
fi

if command -v systemctl >/dev/null 2>&1 && [ -z "${ES_TEST:-}" ]; then
  mkdir -p "$UNIT_DIR"
  {
    echo "[Unit]"
    echo "Description=easylinux: look for a newer release"
    echo
    echo "[Service]"
    echo "Type=oneshot"
    echo "PassEnvironment=DISPLAY XAUTHORITY DBUS_SESSION_BUS_ADDRESS"
    [ -z "${XDG_CONFIG_HOME:-}" ] || echo "Environment=XDG_CONFIG_HOME=$XDG_CONFIG_HOME"
    [ -z "${XDG_STATE_HOME:-}" ] || echo "Environment=XDG_STATE_HOME=$XDG_STATE_HOME"
    echo "ExecStart=$BIN_DIR/easylinux-update check --notify"
  } > "$UNIT_DIR/easylinux-update-check.service"
  cat > "$UNIT_DIR/easylinux-update-check.timer" <<EOF
[Unit]
Description=easylinux: look for a newer release (daily)

[Timer]
OnStartupSec=10min
OnUnitActiveSec=1d
Persistent=true

[Install]
WantedBy=timers.target
EOF
  systemctl --user daemon-reload >/dev/null 2>&1 || true
  systemctl --user enable --now easylinux-update-check.timer >/dev/null 2>&1 \
    || echo "[!] could not start the update timer (no systemd user session here); it starts at the next login"
fi
echo "[✓] Update check installed: it looks once a day and asks before updating. Run: easylinux-update status"
