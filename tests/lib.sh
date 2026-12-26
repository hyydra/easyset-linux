#!/usr/bin/env bash
# Tiny test helpers (no dependencies). Every test runs in a sandbox: system paths are
# redirected with the ES_* variables, so nothing outside a temp dir is ever touched.
T_PASS=0; T_FAIL=0
TEST_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

ok()  { T_PASS=$((T_PASS + 1)); echo "  ok   $*"; }
bad() { T_FAIL=$((T_FAIL + 1)); echo "  FAIL $*"; }

assert_eq()       { if [ "$1" = "$2" ]; then ok "$3"; else bad "$3 (expected '$2', got '$1')"; fi; }
assert_file()     { if [ -e "$1" ]; then ok "$2"; else bad "$2 (missing $1)"; fi; }
assert_no_file()  { if [ ! -e "$1" ]; then ok "$2"; else bad "$2 (still exists: $1)"; fi; }
assert_contains() { if grep -qF -- "$2" "$1" 2>/dev/null; then ok "$3"; else bad "$3 ('$2' not in $1)"; fi; }
assert_lacks()    { if ! grep -qF -- "$2" "$1" 2>/dev/null; then ok "$3"; else bad "$3 ('$2' found in $1)"; fi; }

sandbox() {
    SB="$(mktemp -d)"
    trap 'rm -rf "$SB"' EXIT
    export ES_TEST=1 ES_NO_GRUB=1 ES_BACKUP_DIR="$SB/bk" ES_STATE_DIR="$SB/st"
    # the user's own home, settings daemon and screen are out of reach as well
    export HOME="$SB/userhome" XDG_RUNTIME_DIR="$SB/run" DBUS_SESSION_BUS_ADDRESS="unix:path=$SB/no-bus"
    unset XDG_CONFIG_HOME XDG_DATA_HOME XDG_STATE_HOME XDG_CACHE_HOME DISPLAY WAYLAND_DISPLAY
    mkdir -p "$SB/etc" "$SB/bin" "$HOME"
    mkdir -m 700 -p "$XDG_RUNTIME_DIR"
}

finish() {
    echo "  -> $T_PASS passed, $T_FAIL failed"
    [ "$T_FAIL" -eq 0 ]
}
