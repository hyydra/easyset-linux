#!/usr/bin/env bash
# Opt-in (easyset --reboot-after-sleep): when the machine wakes from sleep and an update requires a
# restart, reboot by itself. Unsaved work is lost after the warning, so it is never on by default.
#   setup-reboot-after-sleep.sh            install
#   setup-reboot-after-sleep.sh --undo     remove
set -euo pipefail

if [ "$EUID" -ne 0 ] && [ -z "${ES_TEST:-}" ]; then
    echo "[-] Please run as root: sudo $0"
    exit 1
fi

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ETC="${EASYLINUX_ETC:-/etc}"
SBIN="${EASYLINUX_SBIN:-/usr/local/sbin}"
NAME=easylinux-reboot-after-sleep
HELPER="$SBIN/easylinux-reboot-if-needed"
LIB="${EASYLINUX_LIB:-/usr/local/lib/easylinux}"
SCREEN="$LIB/reboot-screen.py"
UNIT="$ETC/systemd/system/$NAME.service"
TARGETS="suspend.target hibernate.target hybrid-sleep.target suspend-then-hibernate.target"
sysd() { [ -n "${ES_TEST:-}" ] || systemctl "$@"; }

if [ "${1:-}" = --undo ]; then
    sysd disable --now "$NAME.service" >/dev/null 2>&1 || true
    rm -f "$UNIT" "$HELPER" "$SCREEN"
    sysd daemon-reload
    echo "[✓] No automatic reboot after sleep anymore"
    exit 0
fi

# shellcheck source=../../safety/lib.sh
source "$SCRIPT_DIR/../../safety/lib.sh"
es_begin reboot-after-sleep
es_backup "$HELPER"
es_backup "$UNIT"
es_backup "$SCREEN"
es_arm

mkdir -p "$SBIN" "$LIB" "$(dirname "$UNIT")"
install -m 644 "$SCRIPT_DIR/reboot-screen.py" "$SCREEN"
install -m 755 "$SCRIPT_DIR/reboot-if-needed.sh" "$HELPER"
cat > "$UNIT" <<UNIT
[Unit]
Description=easylinux: reboot after wake-up when an update requires it
After=$TARGETS

[Service]
Type=simple
ExecStart=$HELPER

[Install]
WantedBy=$TARGETS
UNIT
sysd daemon-reload
sysd enable "$NAME.service" >/dev/null 2>&1
echo "[✓] After waking from sleep, a required restart now happens by itself (full-screen 60 s countdown, can be postponed)"
echo "    undo: sudo $0 --undo"
