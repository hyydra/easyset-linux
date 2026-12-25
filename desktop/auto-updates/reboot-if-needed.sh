#!/usr/bin/env bash
# Run as root by easylinux-reboot-after-sleep.service when the machine wakes up: reboot if an update
# asked for it. Never in the middle of a package install. Cancel the countdown with
#   sudo systemctl stop easylinux-reboot-after-sleep
set -uo pipefail
FLAG="${ES_REBOOT_FLAG:-/var/run/reboot-required}"
DELAY="${ES_REBOOT_DELAY:-60}"      # seconds of warning before the reboot
BUSY_WAIT="${ES_BUSY_WAIT:-900}"    # how long to wait for a running package install
SCREEN="${ES_SCREEN:-/usr/local/lib/easylinux/reboot-screen.py}"

[ -e "$FLAG" ] || exit 0

package_busy() {
    if [ -n "${ES_BUSY_CMD:-}" ]; then "$ES_BUSY_CMD"; return; fi
    pgrep -x 'apt|apt-get|aptitude|dpkg|aptd' >/dev/null 2>&1 && return 0
    command -v fuser >/dev/null 2>&1 &&
        fuser /var/lib/dpkg/lock-frontend /var/lib/dpkg/lock >/dev/null 2>&1
}

# Show the full-screen countdown on the logged-in desktop. Returns the screen's exit status
# (0 = reboot, 10 = postponed), or 127 when there is no desktop to show it on.
show_screen() {
    if [ -n "${ES_SCREEN_CMD:-}" ]; then "$ES_SCREEN_CMD" "$DELAY"; return; fi
    [ -n "${ES_TEST:-}" ] && return 127
    command -v runuser >/dev/null 2>&1 || return 127
    local pid user display xauth bus
    for pid in $(pgrep -x 'xfce4-session|gnome-shell|plasmashell|cinnamon|mate-session' 2>/dev/null); do
        user="$(ps -o user= -p "$pid" | tr -d ' ')"
        display="$(tr '\0' '\n' < "/proc/$pid/environ" 2>/dev/null | sed -n 's/^DISPLAY=//p' | head -1)"
        xauth="$(tr '\0' '\n' < "/proc/$pid/environ" 2>/dev/null | sed -n 's/^XAUTHORITY=//p' | head -1)"
        bus="$(tr '\0' '\n' < "/proc/$pid/environ" 2>/dev/null | sed -n 's/^DBUS_SESSION_BUS_ADDRESS=//p' | head -1)"
        [ -n "$display" ] && [ -n "$user" ] || continue
        # never wait forever: a screen that hangs must not block or force anything
        runuser -u "$user" -- env DISPLAY="$display" ${xauth:+XAUTHORITY="$xauth"} \
            DBUS_SESSION_BUS_ADDRESS="$bus" timeout $((DELAY + 30)) python3 "$SCREEN" "$DELAY"
        return
    done
    return 127
}

waited=0
while package_busy; do
    if [ "$waited" -ge "$BUSY_WAIT" ]; then
        echo "a package install is still running: not rebooting this time"
        exit 0
    fi
    sleep 10; waited=$((waited + 10))
done

echo "restart required: rebooting in $DELAY s"
rc=0
show_screen || rc=$?
case "$rc" in
    0) ;;
    10) echo "postponed by the user: will ask again after the next wake-up"; exit 0 ;;
    *) sleep "$DELAY" ;;     # no desktop (or the screen failed): just wait, then go on
esac
# the situation may have changed while waiting
[ -e "$FLAG" ] || exit 0
package_busy && { echo "a package install started: not rebooting this time"; exit 0; }
# programs that block shutdown (an inhibitor, e.g. a disc burn) are respected
${ES_REBOOT_CMD:-systemctl reboot --check-inhibitors=yes}
