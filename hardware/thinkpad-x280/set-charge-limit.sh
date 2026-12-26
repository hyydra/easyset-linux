#!/usr/bin/env bash
# Battery charge limit (ThinkPad, thinkpad_acpi): stop charging at N% to wear the battery less.
#   set-charge-limit.sh status        show the thresholds and the charge (no root)
#   set-charge-limit.sh 80            stop at 80%, start again below 75% (root; 50-100)
#   set-charge-limit.sh off           back to 0%/100% and remove the boot service (root)
# The limit is applied again at every boot by a systemd service. Idea: the charge limit setting of
# KDE Plasma and GNOME, see CREDITS.md. Not part of --system: it is a personal choice.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BAT="${ES_BAT:-/sys/class/power_supply/BAT0}"
ETC="${EASYLINUX_ETC:-/etc}"
SBIN="${EASYLINUX_SBIN:-/usr/local/sbin}"
CONF="$ETC/easyset/charge-limit"
HELPER="$SBIN/easylinux-charge-limit"
UNIT="$ETC/systemd/system/easylinux-charge-limit.service"
START="$BAT/charge_control_start_threshold"
END="$BAT/charge_control_end_threshold"

usage() { echo "Usage: ${0##*/} status | <50-100> | off"; exit 1; }

show() {
    echo "Battery:    $(cat "$BAT/capacity")% ($(cat "$BAT/status"))"
    echo "Thresholds: start $(cat "$START")%, stop $(cat "$END")%"
    if [ -f "$CONF" ]; then echo "Boot limit: $(sed -n 's/^LIMIT=//p' "$CONF")% (service easylinux-charge-limit)"; else echo "Boot limit: none"; fi
}

[ $# -eq 1 ] || usage
if [ ! -w "$END" ] && [ ! -r "$END" ]; then
    echo "[skip] No battery charge thresholds ($END): not supported on this machine"
    exit 0
fi
[ "$1" = status ] && { show; exit 0; }

if [ "$EUID" -ne 0 ] && [ -z "${ES_TEST:-}" ]; then
    echo "[-] Please run as root: sudo $0 $1"
    exit 1
fi

# shellcheck source=../../safety/lib.sh
source "$SCRIPT_DIR/../../safety/lib.sh"

write_limit() {   # $1 = stop percentage; the start threshold is 5 below it
    local stop="$1" start=$(( $1 - 5 ))
    [ "$start" -lt 0 ] && start=0
    # the kernel refuses a start threshold at or above the stop threshold: clear it first
    echo 0 > "$START"
    echo "$stop" > "$END"
    echo "$start" > "$START"
}

case "$1" in
    off)
        es_begin charge-limit
        es_backup "$CONF"; es_backup "$HELPER"; es_backup "$UNIT"
        es_arm
        if [ -z "${ES_TEST:-}" ] && [ -d /run/systemd/system ]; then
            systemctl disable --now easylinux-charge-limit.service >/dev/null 2>&1 || true
        fi
        rm -f "$CONF" "$HELPER" "$UNIT"
        echo 0 > "$START"; echo 100 > "$END"
        [ -z "${ES_TEST:-}" ] && [ -d /run/systemd/system ] && systemctl daemon-reload
        echo "[✓] Charge limit removed (0%/100%)"
        ;;
    [0-9]|[0-9][0-9]|100)
        limit="$1"
        { [ "$limit" -ge 50 ] && [ "$limit" -le 100 ]; } || { echo "[-] The limit must be 50-100"; usage; }
        es_begin charge-limit
        es_backup "$CONF"; es_backup "$HELPER"; es_backup "$UNIT"
        es_arm
        mkdir -p "$(dirname "$CONF")" "$SBIN" "$(dirname "$UNIT")"
        printf 'LIMIT=%s\n' "$limit" > "$CONF"
        cat > "$HELPER" <<EOS
#!/bin/sh
# easylinux: apply the battery charge limit from $CONF
. "$CONF"
BAT="\${ES_BAT:-/sys/class/power_supply/BAT0}"
[ -w "\$BAT/charge_control_end_threshold" ] || exit 0
start=\$((LIMIT - 5)); [ "\$start" -lt 0 ] && start=0
echo 0 > "\$BAT/charge_control_start_threshold"
echo "\$LIMIT" > "\$BAT/charge_control_end_threshold"
echo "\$start" > "\$BAT/charge_control_start_threshold"
EOS
        chmod 755 "$HELPER"
        cat > "$UNIT" <<EOS
[Unit]
Description=easylinux: battery charge limit

[Service]
Type=oneshot
ExecStart=$HELPER

[Install]
WantedBy=multi-user.target
EOS
        write_limit "$limit"
        if [ -z "${ES_TEST:-}" ] && [ -d /run/systemd/system ]; then
            systemctl daemon-reload
            systemctl enable easylinux-charge-limit.service >/dev/null 2>&1
        fi
        echo "[✓] Charging stops at $limit% and starts again below $(( limit >= 55 ? limit - 5 : 0 ))% (applied at every boot)"
        ;;
    *) usage ;;
esac
