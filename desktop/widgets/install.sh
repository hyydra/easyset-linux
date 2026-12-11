#!/usr/bin/env bash
# Two small desktop widgets (per user, no root): a WireGuard on/off switch and an
# iPhone-style mute switch. Installs the program and two application launchers;
# nothing starts by itself. Remove again with: install.sh --uninstall
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BIN="$HOME/.local/bin/easylinux-widgets"
APPS="$HOME/.local/share/applications"

if [ "${1:-}" = "--uninstall" ]; then
    rm -f "$BIN" "$APPS/easylinux-wg-switch.desktop" "$APPS/easylinux-mute-switch.desktop"
    echo "[✓] Removed the widgets"
    exit 0
fi

echo "==> Desktop widgets (WireGuard switch, mute switch)"
mkdir -p "$(dirname "$BIN")" "$APPS"
install -m 755 "$SCRIPT_DIR/easylinux-widgets" "$BIN"

launcher() {
    cat > "$APPS/$1.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=$2
Comment=$3
Exec=$BIN $4
Icon=$5
Categories=Utility;
EOF
}
launcher easylinux-wg-switch "WireGuard switch" "Turn the WireGuard connection on or off" wg network-vpn
launcher easylinux-mute-switch "Mute switch" "iPhone-style mute switch" mute audio-volume-muted
echo "[✓] Installed $BIN and two launchers (search for 'WireGuard switch' / 'Mute switch')"

if ! python3 -c "import gi; gi.require_version('Gtk', '3.0'); from gi.repository import Gtk" 2>/dev/null; then
    echo "[!] python3-gi / GTK 3 not found: the widgets will not start (sudo apt install python3-gi gir1.2-gtk-3.0)"
fi
