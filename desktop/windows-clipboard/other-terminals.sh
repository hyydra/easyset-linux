#!/usr/bin/env bash
# Hide the other terminal apps from the menus so kitty (with Ctrl+C / Ctrl+V) is the only one.
# Per user, reversible: a copy of each launcher with NoDisplay=true goes to ~/.local/share/applications
# (marked, so "show" removes only our own copies). The programs themselves stay installed.
#   other-terminals.sh hide | show
set -euo pipefail
SYS_APPS="${EASYLINUX_SYS_APPS:-/usr/share/applications}"
USER_APPS="${XDG_DATA_HOME:-$HOME/.local/share}/applications"
MARK="# easylinux-hidden-terminal"
IDS="xfce4-terminal org.gnome.Ptyxis org.gnome.Terminal org.gnome.Console xterm uxterm"

case "${1:-}" in
    hide)
        mkdir -p "$USER_APPS"
        for id in $IDS; do
            src="$SYS_APPS/$id.desktop"; dst="$USER_APPS/$id.desktop"
            [ -f "$src" ] || continue
            if [ -f "$dst" ] && ! grep -qxF "$MARK" "$dst"; then continue; fi   # the user's own override: leave it
            { echo "$MARK"; grep -v '^NoDisplay=' "$src" | sed '/^\[Desktop Entry\]$/a NoDisplay=true'; } > "$dst"
            echo "[✓] hidden from the menu: $id"
        done ;;
    show)
        for id in $IDS; do
            dst="$USER_APPS/$id.desktop"
            [ -f "$dst" ] && grep -qxF "$MARK" "$dst" && rm -f "$dst"
        done
        echo "[✓] other terminals are listed in the menu again" ;;
    *) echo "usage: $0 hide|show" >&2; exit 2 ;;
esac
command -v update-desktop-database >/dev/null 2>&1 && update-desktop-database "$USER_APPS" >/dev/null 2>&1 || true
