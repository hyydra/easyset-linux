#!/usr/bin/env bash
# X280 fingerprint reader: the resume step restarts the driver; skipped without the driver.
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
sandbox
cd "$TEST_ROOT" || exit 1
F=hardware/thinkpad-x280/setup-fingerprint-resume.sh
D="$SB/etc/systemd/system/open-fprintd-resume.service.d/easylinux.conf"
export EASYLINUX_ETC="$SB/etc" EASYLINUX_UNITS="$SB/units"
mkdir -p "$SB/units"

echo "-- fingerprint reader after sleep"
bash "$F" > "$SB/out" 2>&1; assert_eq "$?" 0 "no driver: not an error"
assert_contains "$SB/out" "[skip]" "no driver: skipped"
assert_no_file "$D" "no driver: nothing written"

touch "$SB/units/python3-validity.service" "$SB/units/open-fprintd-resume.service"
bash "$F" > "$SB/out" 2>&1; assert_eq "$?" 0 "with the driver: installs"
assert_eq "$(grep -n '^ExecStart=$' "$D" | wc -l | tr -d ' ')" 1 "the failing resume command is cleared"
assert_contains "$D" "systemctl restart open-fprintd.service python3-validity.service" "both services are restarted"
cp "$D" "$SB/first"; bash "$F" > /dev/null 2>&1
assert_eq "$(cat "$D")" "$(cat "$SB/first")" "running it again changes nothing"
assert_file "$(find "$SB/bk" -maxdepth 1 -name '*fingerprint-resume*' | head -1)" "the snapshot exists"
finish
