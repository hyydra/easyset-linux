#!/usr/bin/env bash
# A tidier XFCE panel to go with the Yaru/elementary theme (per user, no root):
#   - roomy bar: 48 px high, 32 px icons for the menu button and task list, 22 px status tray icons,
#     and 4x8 px padding on the panel buttons (bigger click targets)
#   - a larger clock: date (11 pt) above the time (15 pt bold)
#   - the menu button shows its icon plus the word "Start": a wide target that is easy to hit
#   - bar lives at the bottom of the screen, position locked, no task-list handle (no dotted
#     drag-handle marks at the ends)
#   - a Show Desktop button (far right) is added to the bar if none is already there
#   - the home-folder menu and the Application Finder launcher are removed (the Start menu covers both)
#   - Windows-like split: app buttons on the left; tray, keyboard, battery, weather and clock on the right
#   - weather plugin: flat "simplistic" icon set instead of the glossy "liquid" one
#   - battery plugin: an icon next to the percentage instead of the coloured bar
#   - taller start (Whisker) menu that fits the screen, without the dark outline (GTK CSS block)
#   - the user-name menu button (log out / lock) is removed; the Start menu has those buttons
#   - the workspace switcher (pager) is removed; only one workspace is used
#   - a minimalist, colourless icon set for the battery and the desktop icons (minimal-icons.sh)
#   - nm-applet in indicator mode + Wi-Fi signal icons from the icon theme (nm-signal-icons.sh)
# The previous values are saved once; panel-look.sh --undo puts them back.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
STATE="${XDG_STATE_HOME:-$HOME/.local/state}/easylinux"
BACKUP="$STATE/panel-look-backup"
PANEL_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/xfce4/panel"
AUTOSTART="${XDG_CONFIG_HOME:-$HOME/.config}/autostart/nm-applet.desktop"
GTK_CSS="${XDG_CONFIG_HOME:-$HOME/.config}/gtk-3.0/gtk.css"
WEATHER="${EASYLINUX_WEATHER_ICONS:-/usr/share/xfce4/weather/icons}"
SIZE=48; ICON_SIZE=32; TRAY_ICON_SIZE=22; POSITION="p=10;x=0;y=0"
q() { xfconf-query -c xfce4-panel "$@"; }

# start menu: spacious, fits above the bar (screen height - bar - margin)
screen_h="$(xdpyinfo 2>/dev/null | sed -n 's/.*dimensions: *[0-9]*x\([0-9]*\) pixels.*/\1/p' | head -1 || true)"
MENU_H=$(( ${screen_h:-0} > 0 ? screen_h - SIZE - 40 : 700 ))
[ "$MENU_H" -lt 560 ] && MENU_H=560; [ "$MENU_H" -gt 860 ] && MENU_H=860
MENU_W=820
CSS_BEGIN="/* easylinux-whisker: start menu without the dark outline */"
CSS_END="/* end easylinux-whisker */"

echo "==> Panel look"
if ! command -v xfconf-query >/dev/null 2>&1; then echo "[skip] not XFCE"; exit 0; fi

plugin_ids() {   # $1 = plugin type -> ids
    local p
    for p in $(q -l 2>/dev/null | sed -n 's|^/plugins/plugin-\([0-9][0-9]*\)$|\1|p'); do
        [ "$(q -p "/plugins/plugin-$p" 2>/dev/null)" = "$1" ] && echo "$p"
    done
    return 0
}
panel_paths() { q -l 2>/dev/null | sed -n 's|^\(/panels/panel-[0-9][0-9]*\)/size$|\1|p'; }
panel_running() { pgrep -x xfce4-panel >/dev/null 2>&1 && [ -z "${ES_TEST:-}" ]; }

# every xfconf property this script writes: "path<TAB>type<TAB>value"
writes() {
    local panel id panel_dark
    panel_dark="${EASYLINUX_PANEL_DARK:-}"
    if [ -z "$panel_dark" ]; then
        panel_dark=false
        case "$(xfconf-query -c xsettings -p /Net/ThemeName 2>/dev/null || true)" in
            *-dark*|*Dark*) panel_dark=true ;;
        esac
    fi
    printf '/panels/dark-mode	bool	%s
' "$panel_dark"
    for panel in $(panel_paths); do
        printf '%s/size\tuint\t%s\n' "$panel" "$SIZE"
        printf '%s/icon-size\tuint\t%s\n' "$panel" "$ICON_SIZE"
        printf '%s/position-locked\tbool\ttrue\n' "$panel"
        printf '%s/position\tstring\t%s\n' "$panel" "$POSITION"
    done
    for id in $(plugin_ids tasklist); do printf '/plugins/plugin-%s/show-handle\tbool\tfalse\n' "$id"; done
    for id in $(plugin_ids whiskermenu); do
        printf '/plugins/plugin-%s/menu-height\tint\t%s\n' "$id" "$MENU_H"
        printf '/plugins/plugin-%s/menu-width\tint\t%s\n' "$id" "$MENU_W"
        printf '/plugins/plugin-%s/show-button-title\tbool\ttrue\n' "$id"
        printf '/plugins/plugin-%s/button-title\tstring\tStart\n' "$id"
        printf '/plugins/plugin-%s/show-button-icon\tbool\ttrue\n' "$id"
        printf '/plugins/plugin-%s/button-icon\tstring\teasylinux-start\n' "$id"
        # spacious layout: top icon-only category strip, power/commands at bottom
        printf '/plugins/plugin-%s/position-categories-horizontal\tbool\ttrue\n' "$id"
        printf '/plugins/plugin-%s/position-categories-alternate\tbool\tfalse\n' "$id"
        printf '/plugins/plugin-%s/category-show-name\tbool\tfalse\n' "$id"
        printf '/plugins/plugin-%s/category-icon-size\tint\t2\n' "$id"
        printf '/plugins/plugin-%s/launcher-icon-size\tint\t1\n' "$id"
        printf '/plugins/plugin-%s/view-mode\tint\t1\n' "$id"
        printf '/plugins/plugin-%s/hover-switch-category\tbool\ttrue\n' "$id"
        printf '/plugins/plugin-%s/position-search-alternate\tbool\tfalse\n' "$id"
        printf '/plugins/plugin-%s/position-commands-alternate\tbool\tfalse\n' "$id"
        printf '/plugins/plugin-%s/position-profile-alternate\tbool\tfalse\n' "$id"
        printf '/plugins/plugin-%s/launcher-show-description\tbool\tfalse\n' "$id"
        printf '/plugins/plugin-%s/launcher-show-tooltip\tbool\tfalse\n' "$id"
        printf '/plugins/plugin-%s/show-command-settings\tbool\ttrue\n' "$id"
        printf '/plugins/plugin-%s/show-command-lockscreen\tbool\ttrue\n' "$id"
        printf '/plugins/plugin-%s/show-command-logout\tbool\ttrue\n' "$id"
        printf '/plugins/plugin-%s/show-command-restart\tbool\ttrue\n' "$id"
        printf '/plugins/plugin-%s/show-command-shutdown\tbool\ttrue\n' "$id"
        printf '/plugins/plugin-%s/show-command-suspend\tbool\ttrue\n' "$id"
        printf '/plugins/plugin-%s/show-command-switchuser\tbool\tfalse\n' "$id"
        printf '/plugins/plugin-%s/show-command-hibernate\tbool\tfalse\n' "$id"
        printf '/plugins/plugin-%s/show-command-menueditor\tbool\tfalse\n' "$id"
        printf '/plugins/plugin-%s/show-command-profile\tbool\tfalse\n' "$id"
        printf '/plugins/plugin-%s/confirm-session-command\tbool\ttrue\n' "$id"
    done
    for id in $(plugin_ids clock); do
        printf '/plugins/plugin-%s/mode\tuint\t2\n' "$id"
        printf '/plugins/plugin-%s/digital-layout\tuint\t0\n' "$id"
        printf '/plugins/plugin-%s/digital-date-format\tstring\t%%Y-%%m-%%d\n' "$id"
        printf '/plugins/plugin-%s/digital-time-format\tstring\t%%H:%%M\n' "$id"
        printf '/plugins/plugin-%s/digital-date-font\tstring\tNoto Sans 11\n' "$id"
        printf '/plugins/plugin-%s/digital-time-font\tstring\tNoto Sans Bold 15\n' "$id"
    done
    for id in $(plugin_ids systray); do
        printf '/plugins/plugin-%s/icon-size\tuint\t%s\n' "$id" "$TRAY_ICON_SIZE"
        printf '/plugins/plugin-%s/square-icons\tbool\ttrue\n' "$id"
    done
    if [ -d "$WEATHER/simplistic" ]; then
        for id in $(plugin_ids weather); do printf '/plugins/plugin-%s/theme-dir\tstring\t%s/simplistic\n' "$id" "$WEATHER"; done
    fi
}

# plugin-ids of a panel as a space-separated list, and the reverse
panel_ids() { q -p "$1/plugin-ids" 2>/dev/null | sed -n 's/^\([0-9][0-9]*\)$/\1/p' | paste -sd' '; }
set_panel_ids() {
    local panel="$1"; shift
    local args=() id
    for id in "$@"; do args+=(-t int -s "$id"); done
    [ -z "${XDG_RUNTIME_DIR:-}" ] || touch "$XDG_RUNTIME_DIR/easyset-panel-change" 2>/dev/null || true   # panel-guard.py: this change is ours
    q -p "$panel/plugin-ids" --force-array "${args[@]}"
}

if [ "${1:-}" = --undo ]; then
    if [ ! -f "$BACKUP" ]; then echo "[skip] no saved panel settings"; exit 0; fi
    stopped=0; if panel_running; then xfce4-panel -q || true; stopped=1; sleep 1; fi
    while IFS=$'\t' read -r kind path type value; do
        case "$kind" in
            x) if [ "$value" = "<unset>" ]; then q -p "$path" -r 2>/dev/null || true; else q -p "$path" -n -t "$type" -s "$value"; fi ;;
            f) cp -f "$STATE/$path" "$PANEL_DIR/$(basename "$path" .bak)" 2>/dev/null || true ;;
            a) # shellcheck disable=SC2086
               set_panel_ids "$path" $value ;;
        esac
    done < "$BACKUP"
    if [ -f "$GTK_CSS" ] && grep -qE "easylinux-(whisker|panel-padding)" "$GTK_CSS"; then
        sed -i '/easylinux-whisker: start menu/,/end easylinux-whisker/d' "$GTK_CSS"
        sed -i '/easylinux-panel-padding/,/end easylinux-panel-padding/d' "$GTK_CSS"
        sed -i -e :a -e '/^\n*$/{$d;N;ba' -e '}' "$GTK_CSS"
    fi
    rm -f "$AUTOSTART" "$BACKUP"
    bash "$SCRIPT_DIR/nm-signal-icons.sh" --undo
    bash "$SCRIPT_DIR/minimal-icons.sh" --undo
    [ -x "$HOME/.local/bin/easylinux-theme" ] && "$HOME/.local/bin/easylinux-theme" refresh || true
    if [ "$stopped" = 1 ]; then (setsid xfce4-panel >/dev/null 2>&1 &); fi
    echo "[✓] Panel look restored"
    exit 0
fi

# save the originals once
if [ ! -f "$BACKUP" ]; then
    mkdir -p "$STATE"
    : > "$BACKUP"
    while IFS=$'\t' read -r path type value; do
        old="$(q -p "$path" 2>/dev/null || echo "<unset>")"
        printf 'x\t%s\t%s\t%s\n' "$path" "$type" "$old" >> "$BACKUP"
    done < <(writes)
    for panel in $(panel_paths); do
        printf 'a\t%s\t-\t%s\n' "$panel" "$(panel_ids "$panel")" >> "$BACKUP"
    done
    for rc in "$PANEL_DIR"/battery-*.rc; do
        [ -f "$rc" ] || continue
        cp -f "$rc" "$STATE/$(basename "$rc").bak"
        printf 'f\t%s\t-\t-\n' "$(basename "$rc").bak" >> "$BACKUP"
    done
fi

# the battery plugin rewrites its rc file when the panel quits, so edit it with the panel stopped
stopped=0
if compgen -G "$PANEL_DIR/battery-*.rc" >/dev/null && panel_running; then xfce4-panel -q || true; stopped=1; sleep 1; fi
while IFS=$'\t' read -r path type value; do q -p "$path" -n -t "$type" -s "$value"; done < <(writes)
for rc in "$PANEL_DIR"/battery-*.rc; do
    [ -f "$rc" ] || continue
    sed -i 's/^display_icon=.*/display_icon=true/; s/^display_bar=.*/display_bar=false/' "$rc"
done
# Show Desktop: added once if not already on the bar
next_id() { q -l 2>/dev/null | sed -n 's|^/plugins/plugin-\([0-9][0-9]*\)$|\1|p' | sort -n | tail -1; }
bar="$(panel_paths | head -1)"
if [ -n "$bar" ]; then
    new=()
    if [ -z "$(plugin_ids showdesktop)" ]; then
        id=$(( $(next_id) + 1 )); q -p "/plugins/plugin-$id" -n -t string -s showdesktop; new+=("$id")
    fi
    if [ "${#new[@]}" -gt 0 ]; then
        set_panel_ids "$bar" $(panel_ids "$bar") "${new[@]}"
    fi
fi
# drop the user-name menu button ("actions" plugin) from the panels
actions="$(plugin_ids actions | paste -sd' ')"
if [ -n "$actions" ]; then
    for panel in $(panel_paths); do
        keep=(); for id in $(panel_ids "$panel"); do case " $actions " in *" $id "*) ;; *) keep+=("$id") ;; esac; done
        set_panel_ids "$panel" "${keep[@]}"
    done
fi
# drop the workspace switcher ("pager") plugin from the panels: a single workspace is used
pagers="$(plugin_ids pager | paste -sd' ')"
if [ -n "$pagers" ]; then
    for panel in $(panel_paths); do
        keep=(); for id in $(panel_ids "$panel"); do case " $pagers " in *" $id "*) ;; *) keep+=("$id") ;; esac; done
        set_panel_ids "$panel" "${keep[@]}"
    done
fi
# drop the home-folder menu and the Application Finder launcher: the Start menu covers both
drop="$(plugin_ids directorymenu | tr '\n' ' ')"
for id in $(plugin_ids launcher); do
    if grep -qs '^Exec=xfce4-appfinder' "$PANEL_DIR/launcher-$id"/*.desktop 2>/dev/null; then drop="$drop $id"; fi
done
if [ -n "${drop// /}" ]; then
    for panel in $(panel_paths); do
        keep=(); for id in $(panel_ids "$panel"); do case " $drop " in *" $id "*) ;; *) keep+=("$id") ;; esac; done
        set_panel_ids "$panel" "${keep[@]}"
    done
fi
# Tray overflow, as in Windows: background apps go behind the tray's arrow button. Network, Bluetooth and
# restart/update notices stay visible (charge, weather and the clock are separate panel items). Set once:
# a choice made later in the tray's own settings is kept.
hide_in_tray() {   # $1 = property, then names
    local prop="$1" args=() name; shift
    q -p "$prop" >/dev/null 2>&1 && return 0
    for name in "$@"; do args+=(-t string -s "$name"); done
    q -p "$prop" -n --force-array "${args[@]}"
    if [ -f "$BACKUP" ]; then printf 'x\t%s\t-\t<unset>\n' "$prop" >> "$BACKUP"; fi
}
for id in $(plugin_ids systray); do
    hide_in_tray "/plugins/plugin-$id/hidden-items" ViberPC Antigravity_status_icon_1 Claude_status_icon_1 tailscale
    hide_in_tray "/plugins/plugin-$id/hidden-legacy-items" notes evolution-alarm-notify reminders "ibus panel"
done
# Windows-like split: every app button (Start, launchers, window list) on the left, then a
# gap and a divider, then the background apps (tray), keyboard, battery, weather and clock on the right.
for panel in $(panel_paths); do
    ids="$(panel_ids "$panel" | tr '\n' ' ')"
    lists=" $(plugin_ids tasklist | tr '\n' ' ') $(plugin_ids docklike | tr '\n' ' ') "
    apps=" $(plugin_ids launcher | tr '\n' ' ') "
    list=""; for id in $ids; do case "$lists" in *" $id "*) list="$id"; break ;; esac; done
    [ -n "$list" ] || continue
    left=(); move=(); right=()
    for id in $ids; do case "$apps" in *" $id "*) move+=("$id") ;; esac; done
    seen=0
    for id in $ids; do
        case "$apps" in *" $id "*) continue ;; esac
        if [ "$id" = "$list" ]; then seen=1; continue; fi
        if [ "$seen" = 0 ]; then left+=("$id"); else right+=("$id"); fi
    done
    # shellcheck disable=SC2086
    [ "$(echo ${left[@]+"${left[@]}"} ${move[@]+"${move[@]}"} $list ${right[@]+"${right[@]}"})" = "$(echo $ids)" ] ||
        set_panel_ids "$panel" ${left[@]+"${left[@]}"} ${move[@]+"${move[@]}"} "$list" ${right[@]+"${right[@]}"}
    # the separator right before the tray is drawn as a line
    prev=""
    for id in $(panel_ids "$panel"); do
        case " $(plugin_ids systray | tr '\n' ' ') " in
            *" $id "*) case " $(plugin_ids separator | tr '\n' ' ') " in *" $prev "*) q -p "/plugins/plugin-$prev/style" -n -t uint -s 1 ;; esac ;;
        esac
        prev="$id"
    done
done
# the show-desktop button stays at the far right of the bar (and nothing may sit after it)
sd="$(plugin_ids showdesktop | paste -sd' ')"
if [ -n "$sd" ]; then
    for panel in $(panel_paths); do
        rest=(); last=(); for id in $(panel_ids "$panel"); do case " $sd " in *" $id "*) last+=("$id") ;; *) rest+=("$id") ;; esac; done
        set_panel_ids "$panel" "${rest[@]}" "${last[@]}"
    done
fi
if [ "$stopped" = 1 ]; then (setsid xfce4-panel >/dev/null 2>&1 &); fi
echo "[✓] Panel $SIZE px, icons $ICON_SIZE px (tray $TRAY_ICON_SIZE px), locked, battery icon, flat weather icons, start menu ${MENU_H}px, wide Start button"

# start menu without the dark outline: one marked block in the user's GTK CSS (kept idempotent)
mkdir -p "$(dirname "$GTK_CSS")"; touch "$GTK_CSS"
if ! grep -qF "easylinux-whisker" "$GTK_CSS"; then
    cat >> "$GTK_CSS" <<EOF

$CSS_BEGIN
#whiskermenu-window,
#whiskermenu-window decoration,
#whiskermenu-window > box {
    border: none;
    box-shadow: none;
    outline: none;
}
$CSS_END
EOF
fi
if ! grep -qF "easylinux-panel-padding" "$GTK_CSS"; then
    cat >> "$GTK_CSS" <<'EOF'

/* easylinux-panel-padding: roomier panel buttons, bigger click targets */
.xfce4-panel button {
    padding: 4px 8px;
    min-height: 36px;
}
/* end easylinux-panel-padding */
EOF
fi
if [ -z "${ES_NO_RESTART:-}" ] && [ "$stopped" = 0 ] && panel_running; then (setsid xfce4-panel -r >/dev/null 2>&1 &); fi

# Wi-Fi: nm-applet in indicator mode, icons from the icon theme
if [ -f /etc/xdg/autostart/nm-applet.desktop ]; then
    mkdir -p "$(dirname "$AUTOSTART")"
    sed 's|^Exec=nm-applet.*|Exec=nm-applet --indicator|' /etc/xdg/autostart/nm-applet.desktop > "$AUTOSTART"
    if [ -z "${ES_NO_RESTART:-}" ] && pgrep -x nm-applet >/dev/null 2>&1 && [ -z "${ES_TEST:-}" ]; then
        pkill -x nm-applet || true; (setsid nm-applet --indicator >/dev/null 2>&1 &)
    fi
fi
bash "$SCRIPT_DIR/minimal-icons.sh" || echo "[!] The icon set was not built; run $SCRIPT_DIR/minimal-icons.sh again"
[ -x "$HOME/.local/bin/easylinux-theme" ] && "$HOME/.local/bin/easylinux-theme" refresh || true
bash "$SCRIPT_DIR/nm-signal-icons.sh" || true
