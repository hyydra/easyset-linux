#!/usr/bin/env bash
# Per-user automatic updates (no root): update the user's Flatpak apps once a day.
set -euo pipefail

UNITS="${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user"
echo "==> Flatpak auto-update"
if ! command -v flatpak >/dev/null 2>&1; then
    echo "[skip] flatpak not installed"
    exit 0
fi

if [ "${1:-}" = --undo ]; then
    systemctl --user disable --now easylinux-flatpak-update.timer >/dev/null 2>&1 || true
    rm -f "$UNITS/easylinux-flatpak-update.timer" "$UNITS/easylinux-flatpak-update.service"
    echo "[✓] Flatpak auto-update removed"
    exit 0
fi

mkdir -p "$UNITS"
cat > "$UNITS/easylinux-flatpak-update.service" <<'EOS'
[Unit]
Description=easylinux: update the user's Flatpak apps

[Service]
Type=oneshot
ExecStart=/usr/bin/flatpak update --user --noninteractive -y
EOS
cat > "$UNITS/easylinux-flatpak-update.timer" <<'EOS'
[Unit]
Description=easylinux: daily Flatpak update

[Timer]
OnCalendar=daily
RandomizedDelaySec=1h
Persistent=true

[Install]
WantedBy=timers.target
EOS
if [ -z "${ES_TEST:-}" ]; then
    systemctl --user daemon-reload
    systemctl --user enable --now easylinux-flatpak-update.timer >/dev/null 2>&1 || true
fi
echo "[✓] Flatpak apps update once a day (undo: $0 --undo)"
