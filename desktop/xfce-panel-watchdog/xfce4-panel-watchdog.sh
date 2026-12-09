#!/usr/bin/env bash

# Description: Watchdog script to ensure xfce4-panel stays running.
# Automatically relaunches xfce4-panel if it crashes or terminates.

export DISPLAY="${DISPLAY:-:0}"
if [ -z "$XAUTHORITY" ]; then
    if [ -f "/run/user/$(id -u)/gdm/Xauthority" ]; then
        export XAUTHORITY="/run/user/$(id -u)/gdm/Xauthority"
    elif [ -f "$HOME/.Xauthority" ]; then
        export XAUTHORITY="$HOME/.Xauthority"
    fi
fi

# As a systemd --user service, this watchdog survives a session switch (log out to a
# different session without a full logout), so DISPLAY/XAUTHORITY captured once at startup
# can point at an X server that's gone, or at one that's still alive but running a
# different (non-XFCE) session -- e.g. the user switched to GNOME. Before every check,
# re-read DISPLAY/XAUTHORITY from a live xfwm4/xfce4-session process (same trick already
# used below for SESSION_MANAGER) so the panel only ever gets (re)launched into an XFCE
# session that is actually running right now; otherwise it segfaults in libX11 on a
# stale/mismatched auth cookie, or runs with no window manager at all. Returns 1 (and
# leaves DISPLAY/XAUTHORITY untouched) when no such session exists, so callers can skip
# acting entirely.
refresh_display_env() {
    WM_PID=$(pgrep -u "$(id -u)" -x xfwm4 | head -n 1)
    [ -n "$WM_PID" ] || WM_PID=$(pgrep -u "$(id -u)" -x xfce4-session | head -n 1)
    [ -n "$WM_PID" ] && [ -r "/proc/$WM_PID/environ" ] || return 1
    LIVE_DISPLAY=$(tr '\0' '\n' < "/proc/$WM_PID/environ" | grep '^DISPLAY=' | cut -d= -f2-)
    LIVE_XAUTHORITY=$(tr '\0' '\n' < "/proc/$WM_PID/environ" | grep '^XAUTHORITY=' | cut -d= -f2-)
    [ -n "$LIVE_DISPLAY" ] && export DISPLAY="$LIVE_DISPLAY"
    [ -n "$LIVE_XAUTHORITY" ] && export XAUTHORITY="$LIVE_XAUTHORITY"
}

# Ensure single watchdog instance
LOCKFILE="${XDG_RUNTIME_DIR:-/tmp}/xfce4-panel-watchdog.lock"
exec 200>"$LOCKFILE"
flock -n 200 || {
    echo "Watchdog is already running." >&2
    exit 0
}

LOG_FILE="${HOME}/.cache/xfce4-panel-watchdog.log"
mkdir -p "$(dirname "$LOG_FILE")"

log() {
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] $*" >> "$LOG_FILE"
}

log "XFCE panel watchdog started (PID $$)."

# Grace period: xfce4-session launches the real xfce4-panel itself a few
# seconds into a fresh login (after D-Bus/Xfconf/at-spi activation). Without
# this, the watchdog's first check races that startup, sees no panel yet,
# and launches a second one -- the two instances collide over the panel's
# D-Bus name and take xfce4-session down with them (segfault, logged out).
sleep 20

RESTART_COUNT=0
WINDOW_START=$(date +%s)

while true; do
    # Re-sync DISPLAY/XAUTHORITY before even checking the display, and skip this round
    # entirely if no XFCE session is running right now (e.g. the user switched to GNOME):
    # a stale pair would otherwise make `xset q` fail and silently stop all monitoring,
    # and a live-but-foreign display would get a bare, WM-less xfce4-panel launched into it.
    if ! refresh_display_env; then
        sleep 2
        continue
    fi

    # Only monitor while the X display is currently active
    if xset q >/dev/null 2>&1; then
        if ! pgrep -u "$(id -u)" -x "xfce4-panel" >/dev/null 2>&1; then
            CURRENT_TIME=$(date +%s)

            # Reset crash throttle counter every 60 seconds
            if (( CURRENT_TIME - WINDOW_START > 60 )); then
                RESTART_COUNT=0
                WINDOW_START=$CURRENT_TIME
            fi

            RESTART_COUNT=$((RESTART_COUNT + 1))

            if (( RESTART_COUNT > 5 )); then
                log "Warning: xfce4-panel restarted $RESTART_COUNT times within 60s. Throttling for 10s..."
                sleep 10
            fi

            # Export SESSION_MANAGER from running window manager if not present
            if [ -z "$SESSION_MANAGER" ]; then
                WM_PID=$(pgrep -u "$(id -u)" -x xfwm4 | head -n 1)
                if [ -n "$WM_PID" ] && [ -r "/proc/$WM_PID/environ" ]; then
                    SM=$(tr '\0' '\n' < "/proc/$WM_PID/environ" | grep '^SESSION_MANAGER=' | cut -d= -f2-)
                    [ -n "$SM" ] && export SESSION_MANAGER="$SM"
                fi
            fi

            log "xfce4-panel is not running. Restarting..."
            nohup xfce4-panel >> "$LOG_FILE" 2>&1 &
            sleep 2
        fi
    fi

    sleep 2
done
