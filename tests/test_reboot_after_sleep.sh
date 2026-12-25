#!/usr/bin/env bash
# Reboot-after-sleep module: fake reboot command and flag, sandboxed.
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
sandbox
cd "$TEST_ROOT"

H=desktop/auto-updates/reboot-if-needed.sh
export ES_REBOOT_FLAG="$SB/flag" ES_REBOOT_DELAY=0 ES_BUSY_WAIT=0 ES_BUSY_CMD=false
export ES_REBOOT_CMD="touch $SB/rebooted"

echo "-- helper"
bash $H > "$SB/out" 2>&1
assert_no_file "$SB/rebooted" "no restart required: no reboot"
touch "$SB/flag"
ES_BUSY_CMD=true bash $H > "$SB/out" 2>&1
assert_no_file "$SB/rebooted" "package install running: no reboot"
bash $H > "$SB/out" 2>&1
assert_file "$SB/rebooted" "restart required: reboots"

rm -f "$SB/rebooted"
printf '#!/bin/sh\nexit 10\n' > "$SB/bin/postpone"; chmod +x "$SB/bin/postpone"
ES_SCREEN_CMD="$SB/bin/postpone" bash $H > "$SB/out" 2>&1
assert_no_file "$SB/rebooted" "Postpone on the screen: no reboot"
assert_contains "$SB/out" "postponed" "and says so"

echo "-- setup and undo"
export EASYLINUX_ETC="$SB/etc" EASYLINUX_SBIN="$SB/sbin" EASYLINUX_LIB="$SB/lib"
S=desktop/auto-updates/setup-reboot-after-sleep.sh
U="$SB/etc/systemd/system/easylinux-reboot-after-sleep.service"
bash $S > "$SB/out" 2>&1
assert_file "$SB/sbin/easylinux-reboot-if-needed" "helper installed"
assert_contains "$U" "WantedBy=suspend.target" "runs on wake-up"
assert_file "$SB/lib/reboot-screen.py" "countdown screen installed"
bash $S --undo > "$SB/out" 2>&1
assert_no_file "$U" "undo removes the unit"
assert_no_file "$SB/sbin/easylinux-reboot-if-needed" "undo removes the helper"
finish
