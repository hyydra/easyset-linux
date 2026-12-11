#!/bin/sh
# systemd-sleep hook: stop the user's rclone Google Drive mount before suspend, start it after.
# A FUSE mount whose network is gone while suspending leaves readers stuck in D state, and the
# suspend then fails with "Freezing user space processes failed". Stopping rclone first ends the
# FUSE connection, so nothing is left waiting. Installed by install.sh as
# /etc/systemd/system-sleep/rclone-gdrive-sleep.
#
# systemd calls it as: rclone-gdrive-sleep pre|post suspend|hibernate|hybrid-sleep|...
UNIT="${RCLONE_UNIT:-rclone-gdrive.service}"
RUN_DIR="${RUN_DIR:-/run/user}"
STATE_DIR="${STATE_DIR:-/run}"

for rt in "$RUN_DIR"/*; do
    [ -S "$rt/bus" ] || continue
    uid="${rt##*/}"
    user="$(id -nu "$uid" 2>/dev/null)" || continue
    mark="$STATE_DIR/easylinux-rclone-was-active-$uid"
    ctl() { runuser -u "$user" -- env XDG_RUNTIME_DIR="$rt" systemctl --user "$@"; }
    case "$1" in
        pre)
            if ctl is-active --quiet "$UNIT"; then
                : > "$mark"
                ctl stop "$UNIT"
            fi ;;
        post)
            if [ -e "$mark" ]; then
                rm -f "$mark"
                ctl start --no-block "$UNIT"
            fi ;;
    esac
done
exit 0
