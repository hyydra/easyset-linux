#!/usr/bin/env bash
# Desktop layout for XFCE (per user, no root):
#   - desktop icons in columns at the far right edge of the screen (gravity "top right, by columns")
#   - no "Arrange Icons: are you sure?" confirmation, ever
#   - a single workspace, and the same desktop (background, icons) on every workspace
# The previous values are saved once; desktop-layout.sh --undo puts them back.
set -euo pipefail

STATE="${XDG_STATE_HOME:-$HOME/.local/state}/easylinux"
BACKUP="$STATE/desktop-layout-backup"

echo "==> Desktop layout"
if ! command -v xfconf-query >/dev/null 2>&1; then echo "[skip] not XFCE"; exit 0; fi

# channel<TAB>property<TAB>type<TAB>value
settings() {
    printf 'xfce4-desktop\t/desktop-icons/gravity\tint\t2\n'
    printf 'xfce4-desktop\t/desktop-icons/confirm-sorting\tbool\tfalse\n'
    printf 'xfce4-desktop\t/backdrop/single-workspace-mode\tbool\ttrue\n'
    printf 'xfce4-desktop\t/backdrop/single-workspace-number\tint\t0\n'
    printf 'xfwm4\t/general/workspace_count\tint\t1\n'
    printf 'xfwm4\t/general/workspace_names\tstring\t[Workspace 1]\n'
    printf 'xfwm4\t/general/scroll_workspaces\tbool\tfalse\n'
    printf 'xfwm4\t/general/wrap_workspaces\tbool\tfalse\n'
}

# xfdesktop's own "arrange" re-lays the existing icons for the new gravity; it may leave a small
# notice window behind, which is closed again (only windows that belong to xfdesktop itself).
arrange_icons() {
    [ -n "${ES_NO_RESTART:-}" ] && return 0
    pgrep -x xfdesktop >/dev/null 2>&1 && [ -z "${ES_TEST:-}" ] || return 0
    sleep 1; xfdesktop --arrange >/dev/null 2>&1 || true; sleep 2
    command -v wmctrl >/dev/null 2>&1 || return 0
    local pid id
    for pid in $(pgrep -x xfdesktop); do
        for id in $(wmctrl -lp | awk -v p="$pid" '$3==p && $1 !~ /^$/ && $0 !~ /Desktop$/ {print $1}'); do wmctrl -ic "$id" || true; done
    done
}

# Block all Super+workspace keybindings so user cannot switch workspaces.
block_ws_keys() {
    local mapfile="${XDG_CONFIG_HOME:-$HOME/.config}/xfce4/xfwm4/keybindings.xml"
    mkdir -p "$(dirname "$mapfile")"
    # Idempotent: skip if our block already exists
    grep -q 'easyset.*block workspace navigation' "$mapfile" 2>/dev/null && return 0

    # Build the keybinding overrides
    local ws_block=""
    ws_block+='<!-- easyset: block workspace navigation -->\n'
    ws_block+='<keybindings>\n'
    for key in W-Up W-Down W-Right W-Left W-Prior W-Next W-Space \
               C-A-Right C-A-Left C-A-Up C-A-Down C-A-Prior C-A-Next; do
        ws_block+="  <keybind key=\"$key\"><action name=\"NoAction\"/></keybind>\n"
    done
    ws_block+='</keybindings>\n'

    if [ -f "$mapfile" ]; then
        local tmpf="${mapfile}.tmp"
        : > "$tmpf"
        while IFS= read -r line; do
            if [[ "$line" =~ \<\/keyboard\> ]]; then
                printf '%b\n' "$ws_block" >> "$tmpf"
            fi
            echo "$line" >> "$tmpf"
        done < "$mapfile"
        mv "$tmpf" "$mapfile"
    else
        {
            echo '<?xml version="1.0" encoding="UTF-8"?>'
            echo '<keyboard>'
            printf '%b' "$ws_block"
            echo '</keyboard>'
        } > "$mapfile"
    fi
}

if [ "${1:-}" = --undo ]; then
    if [ ! -f "$BACKUP" ]; then echo "[skip] no saved desktop layout"; exit 0; fi
    while IFS=$'\t' read -r channel prop type value; do
        if [ "$value" = "<unset>" ]; then xfconf-query -c "$channel" -p "$prop" -r 2>/dev/null || true
        else xfconf-query -c "$channel" -p "$prop" -n -t "$type" -s "$value"; fi
    done < "$BACKUP"
    rm -f "$BACKUP"
    # Remove our workspace-keybinding overrides if present
    mapfile="${XDG_CONFIG_HOME:-$HOME/.config}/xfce4/xfwm4/keybindings.xml"
    [ -f "$mapfile" ] && sed -i '/easyset.*block workspace navigation/,/<\/keybindings>/d' "$mapfile" 2>/dev/null || true
    arrange_icons
    echo "[✓] Desktop layout restored"
    exit 0
fi

if [ ! -f "$BACKUP" ]; then
    mkdir -p "$STATE"; : > "$BACKUP"
    while IFS=$'\t' read -r channel prop type value; do
        printf '%s\t%s\t%s\t%s\n' "$channel" "$prop" "$type" "$(xfconf-query -c "$channel" -p "$prop" 2>/dev/null || echo '<unset>')" >> "$BACKUP"
    done < <(settings)
fi
while IFS=$'\t' read -r channel prop type value; do xfconf-query -c "$channel" -p "$prop" -n -t "$type" -s "$value"; done < <(settings)
# keep a single workspace name too (array property)
xfconf-query -c xfwm4 -p /general/workspace_names --force-array -t string -s 'Workspace 1' 2>/dev/null || true
block_ws_keys
arrange_icons
echo "[✓] Icons at the far right, no arrange prompt, one workspace (undo: $0 --undo)"
