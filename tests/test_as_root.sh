#!/usr/bin/env bash
# as_root: polkit window in a graphical session, sudo elsewhere (pkexec, sudo, id and stat are stand-ins).
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
sandbox
cd "$TEST_ROOT"

CALLS="$SB/calls"; export CALLS
stub() { printf '#!/bin/sh\n%s\n' "$2" > "$SB/bin/$1"; chmod +x "$SB/bin/$1"; }
stub pkexec 'echo "pkexec $*" >> "$CALLS"; exit "${PKEXEC_RC:-0}"'
stub sudo 'echo "sudo $*" >> "$CALLS"'
stub id 'echo "${FAKE_UID:-1000}"'
stub direct 'echo "direct $*" >> "$CALLS"'
run() { : > "$CALLS"; env PATH="$SB/bin:$PATH" "$@" >/dev/null 2>&1; }
# shellcheck disable=SC2016
R='source "$0/safety/as-root.sh"; as_root "$@"'

echo "-- system commands"
run DISPLAY=:9 bash -c "$R" "$TEST_ROOT" apt-get install -y kitty
assert_eq "$(cat "$CALLS")" "pkexec apt-get install -y kitty" "graphical session: polkit window"
run WAYLAND_DISPLAY=w bash -c "$R" "$TEST_ROOT" apt-get update
assert_eq "$(cat "$CALLS")" "pkexec apt-get update" "Wayland counts as graphical"
run bash -c "$R" "$TEST_ROOT" apt-get update
assert_eq "$(cat "$CALLS")" "sudo apt-get update" "no graphical session: sudo"
run DISPLAY=:9 EASYLINUX_NO_POLKIT=1 bash -c "$R" "$TEST_ROOT" apt-get update
assert_eq "$(cat "$CALLS")" "sudo apt-get update" "EASYLINUX_NO_POLKIT=1 forces sudo"
run DISPLAY=:9 PKEXEC_RC=126 bash -c "$R" "$TEST_ROOT" apt-get update; rc=$?
assert_eq "$rc" 126 "a cancelled prompt is reported"
assert_lacks "$CALLS" "sudo" "a cancelled prompt does not fall back to sudo"
run DISPLAY=:9 FAKE_UID=0 bash -c "$R" "$TEST_ROOT" direct x
assert_eq "$(cat "$CALLS")" "direct x" "already root: runs directly"

echo "-- easyset scripts"
P="$SB/pkg"; mkdir -p "$P/safety" "$P/sub" "$SB/usr/bin"
cp safety/as-root.sh "$P/safety/"; : > "$P/sub/ok.sh"
printf '#!/bin/sh\n' > "$SB/usr/bin/easyset"; chmod +x "$SB/usr/bin/easyset"
sed "s|@PREFIX@|$SB/usr|" packaging/org.easyset.policy.in > "$SB/policy"
export EASYLINUX_POLKIT_POLICY="$SB/policy"
run DISPLAY=:9 bash -c "$R" "$P" bash "$P/sub/ok.sh" a
assert_eq "$(cat "$CALLS")" "sudo bash $P/sub/ok.sh a" "a checkout the user can write uses sudo"
if [ "$(id -u)" -ne 0 ]; then    # root can write everywhere
    stub stat 'echo root'; chmod 555 "$P"
    run DISPLAY=:9 bash -c "$R" "$P" bash "$P/sub/ok.sh" a
    assert_eq "$(cat "$CALLS")" "pkexec $SB/usr/bin/easyset --as-root sub/ok.sh a" "the installed package uses its polkit action"
    run DISPLAY=:9 bash -c "$R" "$P" bash /tmp/other.sh
    assert_lacks "$CALLS" "pkexec" "a script from elsewhere never uses the polkit action"
    chmod 755 "$P"
fi

echo "-- nothing bypasses as_root"
# help texts (echo, and the here-document of the Thunderbolt check) may mention sudo
grep -rnE '(^[[:space:]]*|[;&|] *|then |else )(\$SUDO|sudo) ' install.sh desktop hardware safety --include='*.sh' \
    | grep -v '^safety/as-root.sh:' | grep -vE ':[0-9]+: *echo |sudo (apt install fwupd|easylinux --tbt-update)' > "$SB/direct" || true
assert_eq "$(cat "$SB/direct")" "" "no module calls sudo itself"

finish
