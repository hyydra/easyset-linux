#!/usr/bin/env bash
# One consistent, modern look for XFCE: Yaru for GTK widgets and window frames, elementary icons, Noto Sans,
# with automatic light/dark switching by time of day (default 07:00 light, 19:00 dark).
# The stock Xubuntu setup mixes Greybird (flat grey GTK) with the plain Default xfwm4 frame, so
# dialogs look unpolished. Per user, no root; the previous values are saved once and
# uninstall.sh puts them back. Needs yaru-theme-gtk; elementary-icon-theme and fonts-noto-core are
# used when installed. Only packages from the distribution's official archive; nothing is
# installed from here (and no third-party snaps).
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
THEMES="${EASYLINUX_THEMES_DIR:-/usr/share/themes}"
STATE="${XDG_STATE_HOME:-$HOME/.local/state}/easylinux"
BACKUP="$STATE/theme-backup"
BIN="$HOME/.local/bin/easylinux-theme"
. "$SCRIPT_DIR/../user-units.sh"
UNITS="$(es_unit_dir)"

echo "==> Yaru theme with light/dark cycle"
if ! command -v xfconf-query >/dev/null 2>&1; then
    echo "[skip] xfconf-query not found: this module is for XFCE"
    exit 0
fi
if [ ! -d "$THEMES/Yaru/gtk-3.0" ] || [ ! -d "$THEMES/Yaru/xfwm4" ]; then
    echo "[!] The Yaru theme is not installed: sudo apt install yaru-theme-gtk yaru-theme-icon"
    exit 1
fi

get() { xfconf-query -c "$1" -p "$2" 2>/dev/null || true; }

# save what the user had, once, so a re-run never overwrites the original
if [ ! -f "$BACKUP" ]; then
    mkdir -p "$STATE"
    {
        printf 'xsettings\t/Net/ThemeName\t%s\n'     "$(get xsettings /Net/ThemeName)"
        printf 'xsettings\t/Net/IconThemeName\t%s\n' "$(get xsettings /Net/IconThemeName)"
        printf 'xsettings\t/Gtk/FontName\t%s\n'      "$(get xsettings /Gtk/FontName)"
        printf 'xfwm4\t/general/theme\t%s\n'         "$(get xfwm4 /general/theme)"
        printf 'xfwm4\t/general/title_font\t%s\n'    "$(get xfwm4 /general/title_font)"
        if command -v gsettings >/dev/null 2>&1; then
            printf 'gsettings\tcolor-scheme\t%s\n' "$(gsettings get org.gnome.desktop.interface color-scheme 2>/dev/null | tr -d "'")"
            printf 'gsettings\taccent-color\t%s\n' "$(gsettings get org.gnome.desktop.interface accent-color 2>/dev/null | tr -d "'")"
            printf 'gsettings\tgtk-theme\t%s\n' "$(gsettings get org.gnome.desktop.interface gtk-theme 2>/dev/null | tr -d "'")"
            printf 'gsettings\ticon-theme\t%s\n' "$(gsettings get org.gnome.desktop.interface icon-theme 2>/dev/null | tr -d "'")"
        fi
    } > "$BACKUP"
fi
# added later, so it can be missing from an older backup; saved before the first change to it
if command -v gsettings >/dev/null 2>&1 && ! grep -q '^portal' "$BACKUP"; then
    printf 'portal\tcolor-scheme\t%s\n' "$(gsettings get org.x.apps.portal color-scheme 2>/dev/null | tr -d "'")" >> "$BACKUP"
fi

ICONS="${EASYLINUX_ICONS_DIR:-/usr/share/icons}"
if [ ! -f "$ICONS/elementary/index.theme" ]; then
    echo "[i] elementary icons not installed (official package): sudo apt install elementary-icon-theme; using Yaru icons until then"
fi
if command -v fc-list >/dev/null 2>&1 && fc-list : family | grep -qx 'Noto Sans'; then
    xfconf-query -c xsettings -p /Gtk/FontName -n -t string -s "Noto Sans 10"
    xfconf-query -c xfwm4 -p /general/title_font -n -t string -s "Noto Sans Bold 10"
fi

mkdir -p "$(dirname "$BIN")"
install -m 755 "$SCRIPT_DIR/easylinux-theme" "$BIN"

# check the schedule every 10 minutes and at login; the switch itself only happens when it changes
mkdir -p "$UNITS"
# up to 0.4.8 the Easyset session got them in its own profile, where systemd never looks
if [ "$UNITS" != "${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user" ]; then
    for u in theme.service theme.timer enforce.service enforce.timer panel-guard.service; do
        rm -f "$XDG_CONFIG_HOME/systemd/user/easylinux-$u"
    done
fi
cat > "$UNITS/easylinux-theme.service" <<EOF
[Unit]
Description=easylinux: light/dark theme by time of day
$(es_unit_condition)

[Service]
Type=oneshot
$(es_unit_env)
ExecStart=$BIN --timer
EOF
cat > "$UNITS/easylinux-theme.timer" <<EOF
[Unit]
Description=easylinux: light/dark theme by time of day

[Timer]
OnStartupSec=5s
OnCalendar=*:0/10
Persistent=true

[Install]
WantedBy=timers.target
EOF

# Re-apply easyset panel/layout/start-menu on login and periodically, so updates don't leave
# settings half-overwritten. Stage scripts to a stable per-user location so the timer works
# even when the source repo is moved/removed.
STAGE="${XDG_DATA_HOME:-$HOME/.local/share}/easylinux/theme"
mkdir -p "$STAGE/start-menu"
install -m 755 "$SCRIPT_DIR/panel-look.sh" "$STAGE/panel-look.sh"
install -m 755 "$SCRIPT_DIR/desktop-layout.sh" "$STAGE/desktop-layout.sh"
install -m 755 "$SCRIPT_DIR/minimal-icons.sh" "$STAGE/minimal-icons.sh"
install -m 755 "$SCRIPT_DIR/nm-signal-icons.sh" "$STAGE/nm-signal-icons.sh"
install -m 755 "$SCRIPT_DIR/make-icons.py" "$STAGE/make-icons.py"
install -m 755 "$SCRIPT_DIR/refresh-window-icons.py" "$STAGE/refresh-window-icons.py"
install -m 755 "$SCRIPT_DIR/make-xfwm4-theme.py" "$STAGE/make-xfwm4-theme.py"
install -m 755 "$SCRIPT_DIR/spellcheck-off.sh" "$STAGE/spellcheck-off.sh"
install -m 755 "$SCRIPT_DIR/easylinux-enforce" "$STAGE/easylinux-enforce"
install -m 755 "$SCRIPT_DIR/panel-guard.py" "$STAGE/panel-guard.py"
install -m 755 "$SCRIPT_DIR/start-menu/install.sh" "$STAGE/start-menu/install.sh"
install -m 755 "$SCRIPT_DIR/start-menu/easylinux-start-menu.py" "$STAGE/start-menu/easylinux-start-menu.py"
cat > "$HOME/.local/bin/easylinux-enforce" <<WRAP
#!/usr/bin/env bash
exec "$STAGE/easylinux-enforce" "\$@"
WRAP
chmod +x "$HOME/.local/bin/easylinux-enforce"

cat > "$UNITS/easylinux-enforce.service" <<EOF
[Unit]
Description=easylinux: re-apply desktop settings
$(es_unit_condition)

[Service]
Type=oneshot
$(es_unit_env)
ExecStart=$HOME/.local/bin/easylinux-enforce
EOF
cat > "$UNITS/easylinux-enforce.timer" <<EOF
[Unit]
Description=easylinux: re-apply desktop settings (drift guard)

[Timer]
OnStartupSec=45s
OnUnitActiveSec=6h
Persistent=true

[Install]
WantedBy=timers.target
EOF

# Panel items taken off with XFCE's own "Remove" come back; only Unpin takes an app off the taskbar.
cat > "$UNITS/easylinux-panel-guard.service" <<EOF
[Unit]
Description=easylinux: keep the taskbar items in place
$(es_unit_condition)

[Service]
$(es_unit_env)
ExecStart=$STAGE/panel-guard.py
Restart=on-failure
RestartSec=5

[Install]
WantedBy=default.target
EOF

if [ -z "${ES_TEST:-}" ] && systemctl --user daemon-reload 2>/dev/null; then
    systemctl --user enable --now easylinux-theme.timer >/dev/null 2>&1 || true
    systemctl --user enable --now easylinux-enforce.timer >/dev/null 2>&1 || true
    systemctl --user enable easylinux-panel-guard.service >/dev/null 2>&1 || true
    systemctl --user restart easylinux-panel-guard.service >/dev/null 2>&1 || true
    echo "[✓] Light/dark + enforce timers enabled (systemd --user)"
else
    echo "[!] systemd --user not available: switch by hand with 'easylinux-theme light|dark|toggle'"
fi

CONF="${XDG_CONFIG_HOME:-$HOME/.config}/easylinux/theme.conf"
if [ -f "$CONF" ]; then "$BIN" --timer; else "$BIN" auto; fi
echo "[✓] Yaru theme on; $("$BIN" status). Change the times in $CONF (undo: desktop/theme/uninstall.sh)"
