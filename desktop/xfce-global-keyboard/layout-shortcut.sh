#!/usr/bin/env bash
# Left Shift + left Alt switches to the next keyboard layout (XKB: grp:lalt_lshift_toggle). The right Alt
# stays AltGr. Per user, no root. A switching key that is already set, here or system-wide, is kept.
#   layout-shortcut.sh          install
#   layout-shortcut.sh --undo   take it off again
set -euo pipefail
OPTION=grp:lalt_lshift_toggle
GROUP=/Default/XkbOptions/Group
q() { xfconf-query -c keyboard-layout "$@"; }
x() { setxkbmap -query 2>/dev/null | sed -n "s/^$1: *//p"; }

echo "==> Keyboard layout shortcut"
if ! command -v xfconf-query >/dev/null 2>&1; then echo "[skip] not XFCE"; exit 0; fi
current="$(q -p "$GROUP" 2>/dev/null || true)"

if [ "${1:-}" = --undo ]; then
    if [ "$current" = "$OPTION" ]; then q -p "$GROUP" -r; echo "[✓] Left Shift+Alt no longer switches the layout"
    else echo "[skip] the shortcut is not set by easyset"; fi
    exit 0
fi

if [ "$current" = "$OPTION" ]; then echo "[✓] Left Shift+Alt already switches the layout"; exit 0; fi
if [ -n "$current" ]; then echo "[skip] another switching key is set and kept: $current"; exit 0; fi
case "$(x options)" in *grp:*) echo "[skip] the system already has a switching key: $(x options)"; exit 0 ;; esac

q -p "$GROUP" -n -t string -s "$OPTION"
# XFCE applies its keyboard settings only when "Use system defaults" is off. Take the system's layouts
# over first, so that nothing but the shortcut changes.
if [ "$(q -p /Default/XkbDisable 2>/dev/null || echo true)" != false ]; then
    layout="$(x layout)"
    case "$layout" in
        *,*) q -p /Default/XkbLayout -n -t string -s "$layout"
             q -p /Default/XkbVariant -n -t string -s "$(x variant)"
             q -p /Default/XkbModel -n -t string -s "$(x model)"
             q -p /Default/XkbDisable -n -t bool -s false ;;
        *)   echo "[i] Only one layout is set: add another in Settings > Keyboard > Layout"; exit 0 ;;
    esac
fi
echo "[✓] Left Shift+Alt switches the keyboard layout (undo: $0 --undo)"
