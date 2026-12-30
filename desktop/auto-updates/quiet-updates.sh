#!/usr/bin/env bash
# No update window or popup opens by itself; an icon in the tray says when updates are waiting.
# Per user, no root. The updates themselves install in the background (setup-system.sh).
#   quiet-updates.sh          install
#   quiet-updates.sh --undo   back to the distribution's behaviour
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CONFIG="${XDG_CONFIG_HOME:-$HOME/.config}"
AUTOSTART="$CONFIG/autostart"
SYSTEM_AUTOSTART="${ES_XDG_AUTOSTART:-/etc/xdg/autostart}"
BIN="$HOME/.local/bin/easylinux-update-tray"
MARK="X-Easyset-Quiet=true"

echo "==> Quiet system updates"
mint() {   # key value|reset
    gsettings writable com.linuxmint.updates "$1" >/dev/null 2>&1 || return 0
    if [ "$2" = reset ]; then gsettings reset com.linuxmint.updates "$1"; else gsettings set com.linuxmint.updates "$1" "$2"; fi
}

if [ "${1:-}" = --undo ]; then
    if grep -qs "$MARK" "$AUTOSTART/update-notifier.desktop"; then rm -f "$AUTOSTART/update-notifier.desktop"; fi
    rm -f "$AUTOSTART/easylinux-update-tray.desktop" "$BIN"
    mint hide-systray reset; mint tracker-disable-notifications reset
    echo "[✓] Update windows are back to the distribution's behaviour, from the next login"
    exit 0
fi
mkdir -p "$AUTOSTART" "$(dirname "$BIN")"

# The Easyset session started by an older easyset has no link to the saved settings yet (see easyset-session)
if [ "$CONFIG" = "$HOME/.easyset/config" ] && [ ! -e "$CONFIG/dconf" ] && [ ! -L "$CONFIG/dconf" ]; then
    mkdir -p -m 700 "$HOME/.config/dconf"
    ln -s "$HOME/.config/dconf" "$CONFIG/dconf"
fi

# Ubuntu's update-notifier opens Update Manager. Its "no-show-notifications" setting does not stop that
# window, and an interval of 0 means "always", so it must not start at all.
if [ -e "$SYSTEM_AUTOSTART/update-notifier.desktop" ] && [ ! -e "$AUTOSTART/update-notifier.desktop" ]; then
    printf '[Desktop Entry]\nType=Application\nName=Update Notifier\nExec=update-notifier\nHidden=true\n%s\n' "$MARK" \
        > "$AUTOSTART/update-notifier.desktop"
    echo "[✓] Update Manager no longer opens by itself, from the next login"
fi

# the easyset update window used to open after wake-up
if [ -e "$HOME/.local/bin/windows-update-listener.py" ] && [ -z "${ES_TEST:-}" ]; then
    bash "$SCRIPT_DIR/../windows-update/install.sh"
fi

if [ -e "$SYSTEM_AUTOSTART/mintupdate.desktop" ]; then
    # Linux Mint has its own tray icon: show it only when there is something to do, without popups
    mint hide-systray true
    mint tracker-disable-notifications true
    rm -f "$AUTOSTART/easylinux-update-tray.desktop"
    echo "[✓] Mint's update icon shows in the tray only when updates are waiting (undo: $0 --undo)"
    exit 0
fi
if ! command -v apt-get >/dev/null 2>&1 || ! python3 -c "import gi; gi.require_version('Gtk','3.0'); from gi.repository import Gtk" >/dev/null 2>&1; then
    echo "[skip] tray icon: needs apt, python3-gi and gir1.2-gtk-3.0"
    exit 0
fi
install -m 755 "$SCRIPT_DIR/easylinux-update-tray" "$BIN"
printf '[Desktop Entry]\nType=Application\nName=Update icon\nComment=Tray icon while system updates are waiting\nExec="%s"\nIcon=software-update-available\nNoDisplay=true\n' "$BIN" \
    > "$AUTOSTART/easylinux-update-tray.desktop"
if [ -z "${ES_TEST:-}" ] && [ -n "${DISPLAY:-}" ]; then setsid "$BIN" >/dev/null 2>&1 & fi
echo "[✓] A tray icon shows when updates are waiting (undo: $0 --undo)"
