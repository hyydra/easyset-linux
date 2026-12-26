#!/usr/bin/env bash
# Windows-like taskbar buttons (per user): swap the XFCE window list for the "docklike" plugin, where
# right-clicking any icon, running or not, offers to pin it. Needs the official package
# xfce4-docklike-plugin.
#   docklike-taskbar.sh           switch
#   docklike-taskbar.sh --undo    back to the window list
set -euo pipefail
STATE="${XDG_STATE_HOME:-$HOME/.local/state}/easylinux/docklike-taskbar"
PLUGIN_SO="${ES_DOCKLIKE_SO:-}"
[ -n "$PLUGIN_SO" ] || PLUGIN_SO="$(ls /usr/lib/*/xfce4/panel/plugins/libdocklike.so /usr/lib*/xfce4/panel/plugins/libdocklike.so 2>/dev/null | head -1 || true)"

q() { xfconf-query -c xfce4-panel "$@"; }
panels() { q -l | sed -n 's|^\(/panels/panel-[0-9]*\)/plugin-ids$|\1|p'; }
ids() { q -p "$1/plugin-ids" | grep -E '^[0-9]+$' || true; }
type_of() { q -p "/plugins/plugin-$1" 2>/dev/null || true; }
set_ids() {
    local panel="$1" args=() i; shift
    for i in "$@"; do args+=(-t int -s "$i"); done
    [ -z "${XDG_RUNTIME_DIR:-}" ] || touch "$XDG_RUNTIME_DIR/easyset-panel-change" 2>/dev/null || true   # panel-guard.py: this change is ours
    q -p "$panel/plugin-ids" --force-array "${args[@]}"
}
restart_panel() {
    [ -n "${ES_TEST:-}" ] || ! pgrep -x xfce4-panel >/dev/null 2>&1 || xfce4-panel -r >/dev/null 2>&1 || true
}
swap() {   # $1 = old plugin id  $2 = new plugin id: in whichever panel holds the old one
    local panel i out
    for panel in $(panels); do
        ids "$panel" | grep -qx "$1" || continue
        out=(); for i in $(ids "$panel"); do [ "$i" = "$1" ] && i="$2"; out+=("$i"); done
        set_ids "$panel" "${out[@]}"; return 0
    done
    return 1
}

command -v xfconf-query >/dev/null 2>&1 || { echo "[skip] XFCE not found"; exit 0; }

if [ "${1:-}" = --undo ]; then
    [ -f "$STATE" ] || { echo "[skip] the window list was not replaced"; exit 0; }
    read -r old new < "$STATE"
    swap "$new" "$old" || true
    rm -f "$STATE"
    restart_panel
    echo "[✓] The window list is back"
    exit 0
fi

[ -n "$PLUGIN_SO" ] && [ -f "$PLUGIN_SO" ] || { echo "[-] Install it first: sudo apt install xfce4-docklike-plugin"; exit 1; }
list=""; max=0
for panel in $(panels); do
    for i in $(ids "$panel"); do
        [ "$i" -gt "$max" ] && max="$i"
        case "$(type_of "$i")" in
            docklike) echo "[skip] already using the docklike taskbar"; exit 0 ;;
            tasklist) [ -n "$list" ] || list="$i" ;;
        esac
    done
done
[ -n "$list" ] || { echo "[skip] no window list on the panel"; exit 0; }
new=$((max + 1))
while [ -n "$(type_of "$new")" ]; do new=$((new + 1)); done
q -p "/plugins/plugin-$new" -n -t string -s docklike
swap "$list" "$new"
mkdir -p "$(dirname "$STATE")"; echo "$list $new" > "$STATE"
restart_panel
echo "[✓] Taskbar: right-click any icon to pin it (undo: $0 --undo)"
