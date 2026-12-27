#!/usr/bin/env bash
# Read-only watcher for the X280 "charger flaps" problem (see README: stuck USB-C PD state).
# When the AC state flips 4+ times in 12 s it writes one full snapshot to the journal, so the
# next episode is documented while it happens, before anyone reboots.
#
#   charger-watch.sh install      per-user systemd service, starts at login (no root)
#   charger-watch.sh uninstall
#   charger-watch.sh status       is it running, and the last snapshots
#   charger-watch.sh run          the loop itself (what the service runs)
#
# Read the result with:  journalctl --user -t x280-charger-watch
# It never writes to /sys and never touches the charger or the firmware.
set -u

SYS="${CW_SYSFS:-/sys}"
INTERVAL="${CW_INTERVAL:-1}"       # seconds between AC reads
WINDOW="${CW_WINDOW:-12}"          # seconds
MIN_FLIPS="${CW_MIN_FLIPS:-4}"     # flips inside the window that count as flapping
COOLDOWN="${CW_COOLDOWN:-300}"     # seconds between two snapshots
UNIT="x280-charger-watch.service"
BIN="${HOME}/.local/bin/x280-charger-watch"
CONFIG="${XDG_CONFIG_HOME:-$HOME/.config}"
# systemd --user does not read the profile of the Easyset session (see desktop/user-units.sh)
[ "$CONFIG" != "$HOME/.easyset/config" ] || CONFIG="$HOME/.config"
UNIT_FILE="$CONFIG/systemd/user/$UNIT"

rd() { cat "$1" 2>/dev/null || echo "-"; }

snapshot() {
    local p
    echo "=== charger flapping detected ($1 flips in ${WINDOW}s) $(date '+%F %T')"
    echo "uptime: $(uptime -p)   load: $(cut -d' ' -f1-3 /proc/loadavg)"
    echo "AC online: $(rd "$SYS/class/power_supply/AC/online")   battery: $(rd "$SYS/class/power_supply/BAT0/status") $(rd "$SYS/class/power_supply/BAT0/capacity")%  power_now=$(rd "$SYS/class/power_supply/BAT0/power_now")"
    for p in "$SYS"/class/typec/port?; do
        [ -d "$p" ] || continue
        echo "$(basename "$p"): mode=$(rd "$p/power_operation_mode") power_role=$(rd "$p/power_role") partner_pd=$(rd "$p-partner/supports_usb_power_delivery")"
    done
    for p in "$SYS"/class/power_supply/ucsi-source-psy-*; do
        [ -d "$p" ] || continue
        echo "$(basename "$p"): online=$(rd "$p/online") v=$(rd "$p/voltage_now") i=$(rd "$p/current_now")"
    done
    echo "thunderbolt nvm: $(rd "$SYS/bus/thunderbolt/devices/0-0/nvm_version")   thunderbolt devices on pci: $(lspci 2>/dev/null | grep -c 'Thunderbolt')"
    echo "last resume: $(journalctl -k -b --no-pager -o short-iso 2>/dev/null | grep 'PM: suspend exit' | tail -1 | cut -d' ' -f1)"
    echo "--- last kernel lines"
    journalctl -k -b --no-pager -n 15 -o short 2>/dev/null | cut -c1-200
    echo "--- units started in the last 2 min"
    journalctl --no-pager --since "2 min ago" -o cat 2>/dev/null | grep -E '^(Starting|Started) ' | tail -12 | cut -c1-160
    echo "=== end of snapshot"
}

run() {
    local prev="" cur now last_snap=0 flips=() kept t
    while :; do
        cur="$(rd "$SYS/class/power_supply/AC/online")"
        # EPOCHREALTIME uses a comma in some locales (e.g. hu_HU); keep only whole seconds.
        now="${EPOCHREALTIME%%[.,]*}"
        if [ -n "$prev" ] && [ "$cur" != "$prev" ]; then flips+=("$now"); fi
        prev="$cur"
        kept=()
        for t in "${flips[@]}"; do [ $((now - t)) -le "$WINDOW" ] && kept+=("$t"); done
        flips=("${kept[@]}")
        if [ "${#flips[@]}" -ge "$MIN_FLIPS" ] && [ $((now - last_snap)) -ge "$COOLDOWN" ]; then
            snapshot "${#flips[@]}"
            last_snap="$now"
        fi
        sleep "$INTERVAL"
    done
}

install_service() {
    mkdir -p "$(dirname "$BIN")" "$(dirname "$UNIT_FILE")"
    install -m 755 "${BASH_SOURCE[0]}" "$BIN"
    cat > "$UNIT_FILE" <<EOF
[Unit]
Description=X280 charger flapping watcher (read-only, logs a snapshot to the journal)

[Service]
ExecStart=$BIN run
SyslogIdentifier=x280-charger-watch
Restart=on-failure
RestartSec=5
Nice=10

[Install]
WantedBy=default.target
EOF
    systemctl --user daemon-reload
    # A transient unit of the same name (systemd-run) would block enabling: stop it first.
    if systemctl --user show -p FragmentPath --value "$UNIT" 2>/dev/null | grep -q '/transient/'; then
        systemctl --user stop "$UNIT"
    fi
    if systemctl --user enable --now "$UNIT"; then
        echo "[✓] Watching. Snapshots: journalctl --user -t x280-charger-watch"
    else
        echo "[x] Could not enable $UNIT" >&2
        return 1
    fi
}

case "${1:-}" in
    run) run ;;
    install) install_service ;;
    uninstall)
        systemctl --user disable --now "$UNIT" 2>/dev/null
        rm -f "$UNIT_FILE" "$BIN"; systemctl --user daemon-reload
        echo "[✓] Removed" ;;
    status)
        systemctl --user is-active "$UNIT"
        journalctl --user -t x280-charger-watch --no-pager -n 40 2>/dev/null ;;
    *) echo "usage: charger-watch.sh install|uninstall|status|run" >&2; exit 2 ;;
esac
