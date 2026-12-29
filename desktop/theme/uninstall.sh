#!/usr/bin/env bash
# Put back the look the user had before desktop/theme/install.sh, and stop the light/dark timer.
set -euo pipefail
BACKUP="${XDG_STATE_HOME:-$HOME/.local/state}/easylinux/theme-backup"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
. "$SCRIPT_DIR/../user-units.sh"
UNITS="$(es_unit_dir)"

if [ -z "${ES_TEST:-}" ]; then
    systemctl --user disable --now easylinux-theme.timer >/dev/null 2>&1 || true
    systemctl --user disable --now easylinux-enforce.timer >/dev/null 2>&1 || true
    systemctl --user disable --now easylinux-panel-guard.service >/dev/null 2>&1 || true
fi
rm -f "$UNITS/easylinux-theme.timer" "$UNITS/easylinux-theme.service"       "$UNITS/easylinux-enforce.timer" "$UNITS/easylinux-enforce.service" "$UNITS/easylinux-panel-guard.service"       "$HOME/.local/bin/easylinux-theme" "$HOME/.local/bin/easylinux-enforce"
rm -f "${XDG_CONFIG_HOME:-$HOME/.config}/easylinux/theme.conf"
# remove the managed CSS blocks (keep user CSS)
for f in "${XDG_CONFIG_HOME:-$HOME/.config}/gtk-3.0/gtk.css" "${XDG_CONFIG_HOME:-$HOME/.config}/gtk-4.0/gtk.css"; do
    [ -f "$f" ] || continue
    awk '/\/\* EASYSET_(ACCENT|BUTTONS)_BEGIN \*\//{skip=1;next} /\/\* EASYSET_(ACCENT|BUTTONS)_END \*\//{skip=0;next} !skip{print}' "$f" > "$f.easylinux.$$.tmp" && mv "$f.easylinux.$$.tmp" "$f"
done

if [ ! -f "$BACKUP" ]; then echo "[skip] No saved theme settings ($BACKUP)"; exit 0; fi
while IFS=$'\t' read -r channel prop value; do
    if [ "$channel" = gsettings ]; then
        command -v gsettings >/dev/null 2>&1 && gsettings set org.gnome.desktop.interface "$prop" "${value:-default}" 2>/dev/null || true
    elif [ "$channel" = portal ]; then
        command -v gsettings >/dev/null 2>&1 && gsettings set org.x.apps.portal "$prop" "${value:-default}" 2>/dev/null || true
    elif [ -n "$value" ]; then
        xfconf-query -c "$channel" -p "$prop" -n -t string -s "$value"
    else
        xfconf-query -c "$channel" -p "$prop" -r 2>/dev/null || true
    fi
done < "$BACKUP"
rm -f "$BACKUP"
echo "[✓] Previous theme, icons and fonts restored; light/dark timer removed"
