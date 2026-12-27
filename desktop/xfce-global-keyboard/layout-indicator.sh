#!/usr/bin/env bash
# Replace the xkb panel plugin with a Generic Monitor (genmon) that shows the layout in capitals
# ("HU") in the normal panel font. The xkb plugin hard-codes a bold monospace font and lowercase
# codes. Clicking switches to the next layout, like before. Per user, no root.
# A panel without an xkb plugin gets the indicator next to the tray when more than one layout is set
# (Settings > Keyboard > Layout); with a single layout there is nothing to switch.
#   layout-indicator.sh          install
#   layout-indicator.sh --undo   put the xkb plugin back (or take the added indicator off)
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BIN="$HOME/.local/bin/easylinux-layout"
FONT="${EASYLINUX_LAYOUT_FONT:-Noto Sans 10}"
q() { xfconf-query -c xfce4-panel "$@"; }

echo "==> Keyboard layout indicator"
if ! command -v xfconf-query >/dev/null 2>&1; then echo "[skip] not XFCE"; exit 0; fi

panel_ids() { q -p "$1/plugin-ids" 2>/dev/null | sed -n 's/^\([0-9][0-9]*\)$/\1/p'; }
set_ids() {   # $1 = panel path, rest = ids
    local panel="$1"; shift
    local args=() id
    for id in "$@"; do args+=(-t int -s "$id"); done
    [ -z "${XDG_RUNTIME_DIR:-}" ] || touch "$XDG_RUNTIME_DIR/easyset-panel-change" 2>/dev/null || true   # panel-guard.py: this change is ours
    q -p "$panel/plugin-ids" --force-array "${args[@]}"
}
find_panel_with() {   # plugin type -> "panel-path id"
    local panel id
    for panel in $(q -p /panels 2>/dev/null | sed -n 's/^\([0-9][0-9]*\)$/\/panels\/panel-\1/p'); do
        for id in $(panel_ids "$panel"); do
            [ "$(q -p "/plugins/plugin-$id" 2>/dev/null)" = "$1" ] && { echo "$panel $id"; return 0; }
        done
    done
    return 1
}
swap() {   # replace plugin id $2 by $3 in panel $1, same position
    local panel="$1" old="$2" new="$3" ids=() id
    for id in $(panel_ids "$panel"); do [ "$id" = "$old" ] && ids+=("$new") || ids+=("$id"); done
    set_ids "$panel" "${ids[@]}"
}
add_after_tray() {   # put id $1 after the tray, or before the clock, or last; prints nothing
    local new="$1" panel anchor id ids=() after=1
    if read -r panel anchor < <(find_panel_with systray); then :
    elif read -r panel anchor < <(find_panel_with clock); then after=0
    else panel="/panels/panel-$(q -p /panels 2>/dev/null | sed -n 's/^\([0-9][0-9]*\)$/\1/p' | head -1)"; anchor=""; fi
    [ -n "$(panel_ids "$panel")" ] || return 1
    for id in $(panel_ids "$panel"); do
        if [ "$id" = "$anchor" ] && [ "$after" = 0 ]; then ids+=("$new"); fi
        ids+=("$id")
        if [ "$id" = "$anchor" ] && [ "$after" = 1 ]; then ids+=("$new"); fi
    done
    [ -n "$anchor" ] || ids+=("$new")
    set_ids "$panel" "${ids[@]}"
}
several_layouts() {   # "us,hu" from the X server, or from the XFCE settings if those are not applied yet
    case "$(setxkbmap -query 2>/dev/null | sed -n 's/^layout: *//p')" in *,*) return 0 ;; esac
    [ "$(xfconf-query -c keyboard-layout -p /Default/XkbDisable 2>/dev/null)" = false ] || return 1
    case "$(xfconf-query -c keyboard-layout -p /Default/XkbLayout 2>/dev/null)" in *,*) return 0 ;; esac
    return 1
}
# genmon before 4.2 (Ubuntu 24.04, Mint 22, Debian 12) reads its settings from a file, not from xfconf:
# without it the panel shows "(genmon)XXX"
RC_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/xfce4/panel"
rc_ok() { grep -qs '^Command=.*easylinux-layout' "$RC_DIR/genmon-$1.rc"; }
write_rc() {
    mkdir -p "$RC_DIR"
    printf 'Command=%s genmon-%s\nUseLabel=0\nText=\nUpdatePeriod=30000\nFont=%s\n' "$BIN" "$1" "$FONT" > "$RC_DIR/genmon-$1.rc"
}
restart_panel() { [ -n "${ES_TEST:-}" ] || (setsid xfce4-panel -r >/dev/null 2>&1 &); }

if [ "${1:-}" = --undo ]; then
    if read -r panel gid < <(find_panel_with genmon) && [ -n "$(q -p "/plugins/plugin-$gid/easylinux-replaced" 2>/dev/null)" ]; then
        xid="$(q -p "/plugins/plugin-$gid/easylinux-replaced")"
        if [ "$xid" = 0 ]; then   # added by us, there was no xkb plugin
            keep=(); for id in $(panel_ids "$panel"); do [ "$id" = "$gid" ] || keep+=("$id"); done
            set_ids "$panel" "${keep[@]}"
        else
            swap "$panel" "$gid" "$xid"
        fi
        q -p "/plugins/plugin-$gid" -r -R
        rm -f "$RC_DIR/genmon-$gid.rc"
        restart_panel
        if [ "$xid" = 0 ]; then echo "[✓] Layout indicator taken off the panel"; else echo "[✓] xkb plugin restored"; fi
    else
        echo "[skip] no easylinux layout indicator found"
    fi
    exit 0
fi

if ! dpkg -s xfce4-genmon-plugin >/dev/null 2>&1 && [ -z "${ES_TEST:-}" ]; then
    echo "[!] xfce4-genmon-plugin is not installed: sudo apt install xfce4-genmon-plugin"
    exit 1
fi
mkdir -p "$(dirname "$BIN")"
install -m 755 "$SCRIPT_DIR/easylinux-layout" "$BIN"

if read -r panel gid < <(find_panel_with genmon) && [ -n "$(q -p "/plugins/plugin-$gid/easylinux-replaced" 2>/dev/null)" ]; then
    if ! rc_ok "$gid"; then   # set up by an older version
        write_rc "$gid"
        # a running plugin would save its empty settings over the file when the panel restarts
        if [ -z "${ES_TEST:-}" ]; then pkill -9 -u "$(id -u)" -f "wrapper-2\\.0 .*libgenmon\\.so $gid " 2>/dev/null || true; fi
        restart_panel
        echo "[✓] Layout indicator settings repaired (plugin-$gid)"
        exit 0
    fi
    echo "[✓] Layout indicator already installed (plugin-$gid)"
    exit 0
fi
if ! read -r panel xid < <(find_panel_with xkb); then
    if ! several_layouts; then
        echo "[skip] only one keyboard layout is set: no indicator needed (add one in Settings > Keyboard > Layout)"
        exit 0
    fi
    xid=0
fi

gid=$(( $(q -l | sed -n 's|^/plugins/plugin-\([0-9][0-9]*\).*|\1|p' | sort -n | tail -1) + 1 ))
P="/plugins/plugin-$gid"
q -p "$P" -n -t string -s genmon
q -p "$P/command" -n -t string -s "$BIN genmon-$gid"
q -p "$P/use-label" -n -t bool -s false
q -p "$P/update-period" -n -t int -s 30000      # clicks redraw at once; this only catches outside changes
q -p "$P/font" -n -t string -s "$FONT"
q -p "$P/enable-single-row" -n -t bool -s true
q -p "$P/easylinux-replaced" -n -t int -s "$xid"
write_rc "$gid"
if [ "$xid" = 0 ]; then
    if ! add_after_tray "$gid"; then q -p "$P" -r -R; rm -f "$RC_DIR/genmon-$gid.rc"; echo "[skip] no panel to put the indicator on"; exit 0; fi
    restart_panel
    echo "[✓] Layout indicator: genmon plugin-$gid added to the panel (undo: $0 --undo)"
    exit 0
fi
swap "$panel" "$xid" "$gid"
restart_panel
echo "[✓] Layout indicator: genmon plugin-$gid replaces xkb plugin-$xid (undo: $0 --undo)"
