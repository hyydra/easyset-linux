#!/usr/bin/env bash
# Start from a clean XFCE: put this user's XFCE settings back to the distribution's defaults,
# as for a newly created user. Per user, no root. Never run automatically by the package.
#   reset-xfce.sh [--yes]        back up, then reset (asks first unless --yes)
#   reset-xfce.sh --undo [DIR]   restore the latest (or the given) backup
# Kept: displays, keyboards and pointers (a wrong mode or driver setting can make the machine
# unusable), the display scaling, and all autostart entries except docks. Files, apps and their
# settings outside XFCE are not touched.
set -euo pipefail

. "$(dirname "${BASH_SOURCE[0]}")/../user-units.sh"
CONFIG="${XDG_CONFIG_HOME:-$HOME/.config}"
XFCE="$CONFIG/xfce4"
XML="$XFCE/xfconf/xfce-perchannel-xml"
SESSIONS="${XDG_CACHE_HOME:-$HOME/.cache}/sessions"
STATE="${XDG_STATE_HOME:-$HOME/.local/state}/easylinux"
BACKUPS="$STATE/xfce-reset"
KEEP_CHANNELS=" displays keyboards keyboard-layout pointers "
KEEP_XSETTINGS=" /Gdk/WindowScalingFactor /Xft/DPI "
DOCKS="plank cairo-dock docky latte-dock"
# first-run backups of the other modules: they describe the desktop before the reset
MODULE_STATE="applied theme-backup panel-look-backup desktop-layout-backup"
WATCHDOG=xfce4-panel-watchdog.service
GUARD=easylinux-panel-guard.service   # puts removed panel items back, so it must not run meanwhile

die() { echo "[-] $*" >&2; exit 1; }
live() { [ -z "${ES_TEST:-}" ]; }
pause() { if live; then sleep "$1"; fi; }
kept_channel() { case "$KEEP_CHANNELS" in *" $1 "*) return 0 ;; esac; return 1; }

# Plank can ignore SIGTERM, so check that the dock is really gone
stop_dock() {
    pkill -u "$(id -u)" -x "$1" || return 0
    local i
    for i in 1 2 3; do pgrep -u "$(id -u)" -x "$1" >/dev/null || return 0; sleep 1; done
    pkill -KILL -u "$(id -u)" -x "$1" || true
}

watchdog_was_on=0; guard_was_on=0
stop_panel() {
    live || return 0
    if systemctl --user is-active --quiet "$WATCHDOG" 2>/dev/null; then
        watchdog_was_on=1; systemctl --user stop "$WATCHDOG"
    fi
    if systemctl --user is-active --quiet "$GUARD" 2>/dev/null; then
        guard_was_on=1; systemctl --user stop "$GUARD"
    fi
    xfce4-panel -q >/dev/null 2>&1 || true
    local i
    for i in 1 2 3 4 5 6 7 8 9 10; do pgrep -u "$(id -u)" -x xfce4-panel >/dev/null || return 0; sleep 1; done
    die "The panel did not stop. Nothing was reset or restored."
}
start_panel() {
    live || return 0
    # with no saved layout, use the default one instead of asking
    if ! pgrep -u "$(id -u)" -x xfce4-panel >/dev/null; then
        (XFCE_PANEL_MIGRATE_DEFAULT=1 setsid xfce4-panel >/dev/null 2>&1 < /dev/null &)
    fi
    if [ "$watchdog_was_on" = 1 ]; then sleep 3; systemctl --user start "$WATCHDOG" || true; fi
    if [ "$guard_was_on" = 1 ]; then systemctl --user start "$GUARD" || true; fi
}

[ "$(id -u)" -ne 0 ] || [ -n "${ES_TEST:-}" ] || die "Run this as your normal user, not as root."
command -v xfconf-query >/dev/null 2>&1 || { echo "[skip] not XFCE"; exit 0; }
if live && [ -z "${DISPLAY:-}" ]; then die "Run this inside the XFCE session."; fi

undo() {
    local from="${1:-}" f
    [ -n "$from" ] || from="$(find "$BACKUPS" -mindepth 1 -maxdepth 1 -type d -name '2*' 2>/dev/null | sort | tail -n 1)"
    if [ -z "$from" ] || [ ! -f "$from/complete" ]; then die "No complete backup found in ${from:-$BACKUPS}"; fi
    echo "==> Restoring XFCE settings from $from"
    trap start_panel EXIT
    stop_panel
    pause 6   # xfconfd saves changes after a few seconds; let pending ones finish first
    mkdir -p "$XML"
    for f in "$XML"/*.xml; do
        [ -f "$f" ] || continue
        kept_channel "$(basename "$f" .xml)" || rm -f "$f"
    done
    for f in "$from/xfce4/xfconf/xfce-perchannel-xml"/*.xml; do
        [ -f "$f" ] || continue
        kept_channel "$(basename "$f" .xml)" || cp -a "$f" "$XML/"
    done
    # SIGKILL on purpose: a normal stop would write its old values over the restored files
    if live; then pkill -KILL -u "$(id -u)" -x xfconfd || true; fi
    for f in panel desktop helpers.rc; do
        rm -rf "${XFCE:?}/$f"
        if [ -e "$from/xfce4/$f" ]; then cp -a "$from/xfce4/$f" "$XFCE/"; fi
    done
    if [ -d "$from/sessions" ]; then mkdir -p "$SESSIONS"; cp -a "$from/sessions/." "$SESSIONS/"; fi
    if [ -d "$from/autostart" ]; then mkdir -p "$CONFIG/autostart"; cp -a "$from/autostart/." "$CONFIG/autostart/"; fi
    if [ -d "$from/state" ]; then cp -a "$from/state/." "$STATE/"; fi
    if live && [ -f "$(es_unit_dir)/$GUARD" ]; then systemctl --user enable "$GUARD" >/dev/null 2>&1 || true; fi
    echo "[✓] Restored. Log out and back in now, so that every part of XFCE reads the old settings."
}

reset() {
    local to f name channel channels prop failed=0
    channels="$(xfconf-query -l | sed -n 's/^[[:space:]][[:space:]]*\([^[:space:]]\{1,\}\)$/\1/p')"
    [ -n "$channels" ] || die "Could not list the XFCE settings. Nothing was changed."

    echo "==> Clean XFCE"
    pause 6   # let xfconfd save recent changes, so that the backup has them
    to="$BACKUPS/$(date +%Y%m%d-%H%M%S)"
    mkdir -p "$BACKUPS"; chmod 700 "$BACKUPS"
    mkdir "$to" || die "Could not create the backup. Nothing was changed."
    mkdir "$to/sessions" "$to/autostart" "$to/state"
    if [ -d "$XFCE" ]; then cp -a "$XFCE" "$to/xfce4"; else mkdir "$to/xfce4"; fi
    for f in "$SESSIONS"/xfce4-session-* "$SESSIONS"/xfwm4-*; do
        if [ -f "$f" ]; then cp -a "$f" "$to/sessions/"; fi
    done
    for name in $MODULE_STATE; do
        if [ -f "$STATE/$name" ]; then cp -a "$STATE/$name" "$to/state/"; fi
    done
    for f in "$CONFIG"/autostart/*.desktop; do
        [ -f "$f" ] || continue
        for name in $DOCKS; do
            if grep -qE "^Exec=([^ ]*/)?$name( |\$)" "$f"; then cp -a "$f" "$to/autostart/"; fi
        done
    done
    touch "$to/complete"
    echo "[✓] Backup: $to"

    trap start_panel EXIT
    stop_panel
    for channel in $channels; do
        if kept_channel "$channel"; then echo "[keep] $channel"; continue; fi
        if [ "$channel" = xsettings ]; then
            while IFS= read -r prop; do
                case "$KEEP_XSETTINGS" in *" $prop "*) echo "[keep] $prop"; continue ;; esac
                xfconf-query -c xsettings -p "$prop" -r || failed=1
            done < <(xfconf-query -c xsettings -l)
        else
            xfconf-query -c "$channel" -p / -r -R || { echo "[!] could not reset $channel" >&2; failed=1; }
        fi
    done
    rm -rf "${XFCE:?}/panel" "${XFCE:?}/desktop" "${XFCE:?}/helpers.rc"
    for f in "$to/sessions"/*; do if [ -f "$f" ]; then rm -f "$SESSIONS/$(basename "$f")"; fi; done
    for f in "$to/state"/*; do if [ -f "$f" ]; then rm -f "$STATE/$(basename "$f")"; fi; done
    for f in "$to/autostart"/*.desktop; do
        if [ -f "$f" ]; then rm -f "$CONFIG/autostart/$(basename "$f")"; echo "[✓] Dock no longer starts: $(basename "$f")"; fi
    done
    if live; then
        for name in $DOCKS; do stop_dock "$name"; done
    fi

    # a clean XFCE lets items be removed again; easyset --user turns the guard back on
    if live; then systemctl --user disable "$GUARD" >/dev/null 2>&1 || true; guard_was_on=0; fi
    start_panel
    trap - EXIT
    if live; then
        local i
        for i in 1 2 3 4 5 6 7 8 9 10; do xfconf-query -c xfce4-panel -p /panels >/dev/null 2>&1 && break; sleep 1; done
        xfconf-query -c xfce4-panel -p /panels >/dev/null 2>&1 || { echo "[!] the default panel was not created" >&2; failed=1; }
        xfdesktop --reload >/dev/null 2>&1 || true
    fi
    [ "$failed" = 0 ] || die "Some settings were not reset. Go back with: $0 --undo $to"
    echo "[✓] XFCE is back to its defaults. Next: easyset --user (undo: easyset --clean-xfce --undo)"
}

case "${1:-}" in
    --undo) undo "${2:-}" ;;
    --yes) reset ;;
    "")
        [ -t 0 ] || die "Not a terminal, so it cannot ask. Use --yes to reset without asking."
        echo "This resets your XFCE panel, theme, shortcuts, wallpaper and window settings."
        echo "A backup is made first. Display, keyboard and pointer settings are kept."
        read -rp "Type yes to continue: " answer
        [ "$answer" = yes ] || { echo "Nothing was changed."; exit 1; }
        reset
        ;;
    *) die "Usage: $0 [--yes | --undo [backup-dir]]" ;;
esac
