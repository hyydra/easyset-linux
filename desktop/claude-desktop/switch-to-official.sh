#!/usr/bin/env bash
# Switch from a hand-unpacked (unofficial) Claude Desktop to Anthropic's official apt package:
# close the running old app, start the new one, move the old copy to the trash.
#   switch-to-official.sh [--dry-run]
# Runs detached from the terminal (closing the old app also closes its terminal panel).
# Your data in ~/.config/Claude and the Claude Code CLI (~/.local/bin/claude) are not touched.
set -euo pipefail

NEW="${CLAUDE_NEW_BIN:-/usr/bin/claude-desktop}"
OLD_DIR="${CLAUDE_OLD_DIR:-$HOME/.local/opt/claude-desktop}"
OLD_WRAPPER="${CLAUDE_OLD_WRAPPER:-$HOME/.local/bin/claude-desktop}"
APPS="${XDG_DATA_HOME:-$HOME/.local/share}/applications"
LOG="${XDG_STATE_HOME:-$HOME/.local/state}/claude-desktop-switch.log"
DRY=""; [ "${1:-}" = --dry-run ] && DRY=1

say() { echo "[claude-switch] $*"; }
run() { if [ -n "$DRY" ]; then say "would run: $*"; else "$@"; fi; }

if ! dpkg -s claude-desktop >/dev/null 2>&1 || [ ! -x "$NEW" ]; then
    say "The official package is not installed (apt install claude-desktop). Nothing changed."
    exit 1
fi
if [ ! -d "$OLD_DIR" ] && [ ! -e "$OLD_WRAPPER" ]; then
    say "No old copy found ($OLD_DIR). Nothing to remove."
    exit 0
fi

# Desktop entries that start the old wrapper (the package ships its own launcher)
old_entries=()
for f in "$APPS"/*.desktop; do
    [ -f "$f" ] || continue
    grep -qE "^Exec=.*(\.local/bin/claude-desktop|$OLD_WRAPPER)" "$f" && old_entries+=("$f")
done

say "Will close the running old app, start $NEW, and trash:"
say "  $OLD_DIR"
say "  $OLD_WRAPPER"
for f in "${old_entries[@]}"; do say "  $f"; done
if [ -n "$DRY" ]; then say "(dry run: nothing is closed or removed)"; exit 0; fi

# Everything below runs detached, so it survives the old app (and this terminal) closing.
if [ -z "${CLAUDE_SWITCH_DETACHED:-}" ]; then
    mkdir -p "$(dirname "$LOG")"
    CLAUDE_SWITCH_DETACHED=1 setsid nohup "$0" "$@" >"$LOG" 2>&1 < /dev/null &
    say "Running in the background; log: $LOG"
    exit 0
fi

sleep 2
say "Closing the old app"
pkill -TERM -f "$OLD_DIR/" 2>/dev/null || true
for _ in $(seq 1 20); do pgrep -f "$OLD_DIR/" >/dev/null 2>&1 || break; sleep 0.5; done
pkill -KILL -f "$OLD_DIR/" 2>/dev/null || true

say "Starting the official app"
setsid nohup "$NEW" >/dev/null 2>&1 < /dev/null &
sleep 3

trash() { if command -v gio >/dev/null 2>&1; then gio trash "$1" 2>/dev/null || rm -rf "$1"; else rm -rf "$1"; fi; }
say "Removing the old copy"
[ -d "$OLD_DIR" ] && trash "$OLD_DIR"
[ -e "$OLD_WRAPPER" ] && trash "$OLD_WRAPPER"
for f in "${old_entries[@]}"; do trash "$f"; done
command -v update-desktop-database >/dev/null 2>&1 && update-desktop-database "$APPS" 2>/dev/null || true
say "Done"
