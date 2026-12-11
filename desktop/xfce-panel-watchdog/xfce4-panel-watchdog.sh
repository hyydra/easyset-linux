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

read_proc_env() {
    tr '\0' '\n' < "/proc/$1/environ" 2>/dev/null | grep -m 1 "^$2=" | cut -d= -f2-
}

# As a systemd --user service, this watchdog survives a session switch (log out to a
# different session without a full logout), so DISPLAY/XAUTHORITY/SESSION_MANAGER/XDG_*
# captured once at startup can point at an X server that's gone, or at one that's still
# alive but running a different (non-XFCE) session -- e.g. the user switched to GNOME.
# Before every check, re-read session env from a live xfwm4/xfce4-session process so the
# panel only ever gets (re)launched into an XFCE session that is actually running right now,
# and only after the session has passed its startup grace period (checked per-session, so
# logging out and back into XFCE/Easyset without rebooting never races xfce4-session).
refresh_display_env() {
    local session_pid wm_pid env_pid session_age val var
    session_pid=$(pgrep -u "$(id -u)" -x xfce4-session | head -n 1)
    wm_pid=$(pgrep -u "$(id -u)" -x xfwm4 | head -n 1)
    env_pid="${wm_pid:-$session_pid}"
    [ -n "$env_pid" ] && [ -r "/proc/$env_pid/environ" ] || return 1

    # Per-session startup grace period: xfce4-session launches the real xfce4-panel
    # itself a few seconds into every login (after D-Bus/Xfconf/at-spi activation).
    # Without checking the live session's age, a fresh login or session switch races
    # xfce4-session, spawns a duplicate panel, and crashes xfce4-session with SIGSEGV.
    local age_pid="${session_pid:-$wm_pid}"
    session_age=$(ps -o etimes= -p "$age_pid" 2>/dev/null | tr -d ' ')
    if [ -z "$session_age" ] || [ "$session_age" -lt 20 ]; then
        return 1
    fi

    for var in DISPLAY XAUTHORITY; do
        val=$(read_proc_env "$env_pid" "$var")
        [ -n "$val" ] && export "$var=$val"
    done
    for var in SESSION_MANAGER XDG_CONFIG_HOME XDG_CACHE_HOME XDG_STATE_HOME XDG_CURRENT_DESKTOP; do
        val=$(read_proc_env "$env_pid" "$var")
        if [ -n "$val" ]; then
            export "$var=$val"
        else
            unset "$var"
        fi
    done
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

            log "xfce4-panel is not running. Restarting..."
            nohup xfce4-panel >> "$LOG_FILE" 2>&1 200>&- &
            sleep 2
        fi
    fi

    sleep 2
done
