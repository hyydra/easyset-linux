#!/usr/bin/env bash
# --dry-run only lists the steps; EASYLINUX_HARDWARE forces the hardware profile (sandboxed).
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
sandbox
cd "$TEST_ROOT"

echo "-- dry run lists the steps and runs nothing"
EASYLINUX_HARDWARE=thinkpad-x280 bash install.sh --dry-run --system > "$SB/out" 2>&1
assert_eq "$?" 0 "dry run exits 0"
assert_contains "$SB/out" "[dry-run] would run:" "steps are only listed"
assert_contains "$SB/out" "### ThinkPad X280 fixes" "X280 profile forced: hardware step listed"
assert_lacks "$SB/out" "failed" "nothing failed"
assert_lacks "$SB/out" "Hardening" "nothing is run (no module output)"

echo "-- generic profile skips the X280 steps"
EASYLINUX_HARDWARE=generic bash install.sh --dry-run --system > "$SB/out" 2>&1
assert_contains "$SB/out" "[skip] Not a ThinkPad X280" "generic profile forced: X280 steps skipped"
assert_lacks "$SB/out" "### ThinkPad X280 fixes" "no X280 step under the generic profile"

echo "-- only the step-based commands accept --dry-run"
bash install.sh --dry-run --rollback > "$SB/out" 2>&1
assert_eq "$?" 1 "--dry-run with --rollback is refused"
assert_contains "$SB/out" "previews the module steps" "refusal says what --dry-run is for"

finish
