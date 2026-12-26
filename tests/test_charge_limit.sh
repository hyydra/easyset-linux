#!/usr/bin/env bash
# Battery charge limit module against a fake battery directory (sandboxed).
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
sandbox
cd "$TEST_ROOT"

M=hardware/thinkpad-x280/set-charge-limit.sh
export ES_BAT="$SB/bat" EASYLINUX_ETC="$SB/etc" EASYLINUX_SBIN="$SB/sbin"
mkdir -p "$ES_BAT"
echo 0 > "$ES_BAT/charge_control_start_threshold"; echo 100 > "$ES_BAT/charge_control_end_threshold"
echo 63 > "$ES_BAT/capacity"; echo Discharging > "$ES_BAT/status"

echo "-- status"
bash $M status > "$SB/out" 2>&1
assert_contains "$SB/out" "Thresholds: start 0%, stop 100%" "status shows the thresholds"
assert_contains "$SB/out" "Boot limit: none" "no boot limit yet"

echo "-- set 80"
bash $M 80 > "$SB/out" 2>&1
assert_eq "$(cat "$ES_BAT/charge_control_end_threshold")" 80 "stop threshold is 80"
assert_eq "$(cat "$ES_BAT/charge_control_start_threshold")" 75 "start threshold is 75"
assert_file "$SB/etc/easyset/charge-limit" "limit is stored"
assert_file "$SB/sbin/easylinux-charge-limit" "boot helper is installed"
assert_contains "$SB/etc/systemd/system/easylinux-charge-limit.service" "ExecStart=$SB/sbin/easylinux-charge-limit" "boot service runs the helper"

echo "-- the boot helper re-applies the limit"
echo 0 > "$ES_BAT/charge_control_start_threshold"; echo 100 > "$ES_BAT/charge_control_end_threshold"
sh "$SB/sbin/easylinux-charge-limit"
assert_eq "$(cat "$ES_BAT/charge_control_end_threshold")" 80 "helper restores the stop threshold"

echo "-- input check"
bash $M 40 > "$SB/out" 2>&1; assert_eq "$?" 1 "limits below 50 are refused"
bash $M abc > "$SB/out" 2>&1; assert_eq "$?" 1 "non-numbers are refused"
assert_eq "$(cat "$ES_BAT/charge_control_end_threshold")" 80 "refused input leaves the thresholds alone"

echo "-- off"
bash $M off > "$SB/out" 2>&1
assert_eq "$(cat "$ES_BAT/charge_control_end_threshold")" 100 "stop threshold back to 100"
assert_no_file "$SB/etc/easyset/charge-limit" "stored limit removed"
assert_no_file "$SB/sbin/easylinux-charge-limit" "helper removed"

echo "-- no thresholds on this machine"
rm -f "$ES_BAT/charge_control_end_threshold"
bash $M 80 > "$SB/out" 2>&1
assert_eq "$?" 0 "unsupported machine exits 0"
assert_contains "$SB/out" "[skip]" "unsupported machine is skipped"

finish
