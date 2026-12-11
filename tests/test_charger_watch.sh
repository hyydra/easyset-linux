#!/usr/bin/env bash
# X280 charger watcher: logs one snapshot when AC flaps, stays silent otherwise, never writes to sysfs.
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
sandbox
cd "$TEST_ROOT" || exit 1
W=hardware/thinkpad-x280/charger-watch.sh

fake_sys() {
    mkdir -p "$SB/sys/class/power_supply/AC" "$SB/sys/class/power_supply/BAT0" "$SB/sys/class/typec/port1" "$SB/sys/class/typec/port1-partner"
    echo 1 > "$SB/sys/class/power_supply/AC/online"
    echo Discharging > "$SB/sys/class/power_supply/BAT0/status"; echo 17 > "$SB/sys/class/power_supply/BAT0/capacity"
    echo 3.0A > "$SB/sys/class/typec/port1/power_operation_mode"
    echo no > "$SB/sys/class/typec/port1-partner/supports_usb_power_delivery"
}

echo "-- charger watcher"
fake_sys
( for i in 1 2 3 4 5 6 7 8 9 10; do echo $((i % 2)) > "$SB/sys/class/power_supply/AC/online"; sleep 0.15; done ) &
CW_SYSFS="$SB/sys" CW_INTERVAL=0.05 CW_WINDOW=10 timeout 3 bash "$W" run > "$SB/flap.out" 2>/dev/null
wait
assert_contains "$SB/flap.out" "charger flapping detected" "a flapping AC logs a snapshot"
assert_contains "$SB/flap.out" "port1: mode=3.0A" "snapshot has the USB-C mode"
assert_contains "$SB/flap.out" "partner_pd=no" "snapshot has the PD support of the partner"
assert_contains "$SB/flap.out" "battery: Discharging 17%" "snapshot has the battery state"
assert_eq "$(grep -c '=== charger flapping detected' "$SB/flap.out")" 1 "one snapshot per cooldown, not a flood"

fake_sys
CW_SYSFS="$SB/sys" CW_INTERVAL=0.05 timeout 1 bash "$W" run > "$SB/quiet.out" 2>/dev/null
assert_eq "$(wc -c < "$SB/quiet.out" | tr -d ' ')" 0 "a steady charger logs nothing"
assert_eq "$(find "$SB/sys" -type f -newer "$SB/quiet.out" | wc -l | tr -d ' ')" 0 "the watcher never writes to sysfs"
assert_contains "$W" "never writes to /sys" "the read-only promise is documented"

echo "-- charger watcher: install / uninstall (fake systemctl)"
printf '#!/bin/sh\necho "$*" >> "$SCLOG"\n' > "$SB/bin/systemctl"; chmod +x "$SB/bin/systemctl"
export SCLOG="$SB/systemctl.log"
HOME="$SB/home" XDG_CONFIG_HOME="$SB/home/.config" PATH="$SB/bin:$PATH" timeout 10 bash "$W" install >/dev/null 2>&1
assert_file "$SB/home/.local/bin/x280-charger-watch" "install puts the program in ~/.local/bin"
assert_contains "$SB/home/.config/systemd/user/x280-charger-watch.service" "ExecStart=$SB/home/.local/bin/x280-charger-watch run" "unit runs the installed program"
assert_contains "$SCLOG" "--user enable --now x280-charger-watch.service" "unit is enabled and started"
HOME="$SB/home" XDG_CONFIG_HOME="$SB/home/.config" PATH="$SB/bin:$PATH" timeout 10 bash "$W" uninstall >/dev/null 2>&1
assert_no_file "$SB/home/.local/bin/x280-charger-watch" "uninstall removes the program"
assert_no_file "$SB/home/.config/systemd/user/x280-charger-watch.service" "uninstall removes the unit"
finish
