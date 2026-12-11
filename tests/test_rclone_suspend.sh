#!/usr/bin/env bash
# rclone suspend hook: stops the user's mount before sleep and restarts it after, only if it ran.
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
sandbox
cd "$TEST_ROOT" || exit 1
H=desktop/rclone-suspend/rclone-gdrive-sleep.sh

echo "-- rclone suspend hook"
mkdir -p "$SB/run/user/1000" "$SB/state"
python3 -c 'import socket,sys; s=socket.socket(socket.AF_UNIX); s.bind(sys.argv[1])' "$SB/run/user/1000/bus"
printf '#!/bin/sh\necho tester\n' > "$SB/bin/id"
printf '#!/bin/sh\necho "$*" >> "$RLOG"\ncase "$*" in *is-active*) exit "${ACTIVE:-0}" ;; esac\nexit 0\n' > "$SB/bin/runuser"
chmod +x "$SB/bin/id" "$SB/bin/runuser"
export RLOG="$SB/calls" RUN_DIR="$SB/run/user" STATE_DIR="$SB/state"

: > "$RLOG"; ACTIVE=0 PATH="$SB/bin:$PATH" sh "$H" pre suspend
assert_contains "$RLOG" "stop rclone-gdrive.service" "pre: an active mount is stopped"
assert_file "$SB/state/easylinux-rclone-was-active-1000" "pre: remembers it was running"

: > "$RLOG"; PATH="$SB/bin:$PATH" sh "$H" post suspend
assert_contains "$RLOG" "start --no-block rclone-gdrive.service" "post: the mount is started again"
assert_no_file "$SB/state/easylinux-rclone-was-active-1000" "post: the marker is cleared"

: > "$RLOG"; ACTIVE=3 PATH="$SB/bin:$PATH" sh "$H" pre suspend
assert_lacks "$RLOG" "stop rclone-gdrive.service" "pre: an inactive mount is left alone"
: > "$RLOG"; PATH="$SB/bin:$PATH" sh "$H" post suspend
assert_lacks "$RLOG" "start " "post: nothing is started that was not running"

ES_SLEEP_DIR="$SB/sleep" bash desktop/rclone-suspend/install.sh >/dev/null 2>&1
assert_file "$SB/sleep/rclone-gdrive-sleep" "install puts the hook into the sleep directory"
ES_SLEEP_DIR="$SB/sleep" bash desktop/rclone-suspend/install.sh --uninstall >/dev/null 2>&1
assert_no_file "$SB/sleep/rclone-gdrive-sleep" "uninstall removes it"
finish
