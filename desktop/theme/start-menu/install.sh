#!/usr/bin/env bash
# Install the easyset Win11-style Start menu (per user, no root).
# Adds a panel launcher button (icon) that opens the menu and removes the old Whisker menu button. Uses python3+GTK3 (stock on Ubuntu/XFCE).
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BIN="$HOME/.local/bin/easylinux-start-menu"
APP_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/applications"
DESK="$APP_DIR/easylinux-start-menu.desktop"
CONF="${XDG_CONFIG_HOME:-$HOME/.config}/easylinux/start-menu.json"

echo "==> easyset Start menu"
if ! command -v xfconf-query >/dev/null 2>&1; then
  echo "[skip] xfconf-query not found: this module is for XFCE"
  exit 0
fi
if ! python3 -c "import gi; gi.require_version('Gtk','3.0'); from gi.repository import Gtk" >/dev/null 2>&1; then
  echo "[skip] python3-gi (GTK3) not available: install python3-gi gir1.2-gtk-3.0"
  exit 0
fi

mkdir -p "$(dirname "$BIN")" "$APP_DIR" "$(dirname "$CONF")"
install -m 755 "$SCRIPT_DIR/easylinux-start-menu.py" "$BIN.py"
# $BIN is a tiny shell wrapper: when the resident menu runs it only sends SIGUSR1 (a few ms,
# no Python/GTK start-up); otherwise it starts the menu.
cat > "$BIN" <<'WRAP'
#!/bin/sh
# easyset Start menu launcher: toggle the resident menu, or start it.
pidf="${XDG_RUNTIME_DIR:-/tmp}/easylinux-start-menu.pid"
if [ -r "$pidf" ]; then
  pid=$(cat "$pidf" 2>/dev/null)
  if [ -n "$pid" ] && grep -aq easylinux-start-menu "/proc/$pid/cmdline" 2>/dev/null; then
    [ "$1" = "--daemon" ] && exit 0
    kill -USR1 "$pid" 2>/dev/null && exit 0
  fi
fi
exec python3 "$(dirname "$0")/easylinux-start-menu.py" "$@"
WRAP
chmod 755 "$BIN"

# icon name resolved by the icon theme on the target system
ICON="easylinux-start"

cat > "$DESK" <<EOF
[Desktop Entry]
Type=Application
Name=Start
Comment=easyset Start menu
Exec=$BIN
Icon=$ICON
Terminal=false
Categories=Utility;
NoDisplay=true
EOF

# Keep the menu resident: started at login, a click only shows/hides the window
# (a cold start costs ~1 s of Python + GTK start-up, much more on a busy machine).
AUTOSTART_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/autostart"
mkdir -p "$AUTOSTART_DIR"
cat > "$AUTOSTART_DIR/easylinux-start-menu.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=Start menu (resident)
Comment=Keeps the easyset Start menu loaded so it opens instantly
Exec=$BIN --daemon
Terminal=false
X-GNOME-Autostart-enabled=true
NoDisplay=true
EOF
# replace a running (older, non-resident) instance and start the resident one now; not from the
# easylinux-enforce timer (ES_NO_RESTART): systemd stops whatever its service started when it ends
if [ -z "${ES_TEST:-}" ] && [ -z "${ES_NO_RESTART:-}" ] && [ -n "${DISPLAY:-}" ]; then
  OLD_PID=$(cat "${XDG_RUNTIME_DIR:-/tmp}/easylinux-start-menu.pid" 2>/dev/null || true)
  if [ -n "$OLD_PID" ] && grep -aq easylinux-start-menu "/proc/$OLD_PID/cmdline" 2>/dev/null; then
    kill "$OLD_PID" 2>/dev/null || true
    sleep 0.5
  fi
  nohup "$BIN" --daemon >/dev/null 2>&1 &
  disown 2>/dev/null || true
fi

# default config (pinned apps) if missing
if [ ! -f "$CONF" ]; then
  cat > "$CONF" <<'JSON'
{
  "pinned": [
    "xfce4-web-browser.desktop",
    "xfce4-mail-reader.desktop",
    "xfce4-file-manager.desktop",
    "xfce4-terminal-emulator.desktop",
    "xfce-settings-manager.desktop",
    "org.xfce.mousepad.desktop"
  ],
  "recent": []
}
JSON
fi

# add a launcher to an XFCE panel, idempotently (works on any XFCE panel layout)
add_panel_launcher() {
  local panel ids id wid have max nid new inserted sd rest final args
  # pick a panel: prefer one containing whiskermenu, else first panel
  for panel in $(xfconf-query -c xfce4-panel -p /panels -lv 2>/dev/null | sed -n 's|^/panels/panel-\([0-9][0-9]*\).*|\1|p' | sort -u); do
    ids=$(xfconf-query -c xfce4-panel -p "/panels/panel-$panel/plugin-ids" 2>/dev/null | sed -n 's/^[0-9][0-9]*$/&/p' || true)
    [ -n "$ids" ] || continue
    for id in $ids; do
      [ "$(xfconf-query -c xfce4-panel -p "/plugins/plugin-$id" 2>/dev/null || true)" = "whiskermenu" ] && { echo "$panel"; return 0; }
    done
  done
  panel=$(xfconf-query -c xfce4-panel -p /panels -lv 2>/dev/null | sed -n 's|^/panels/panel-\([0-9][0-9]*\).*|\1|p' | sort -u | head -1)
  [ -n "$panel" ] && { echo "$panel"; return 0; }
  return 1
}

PANEL=$(add_panel_launcher || true)
if [ -z "${PANEL:-}" ]; then
  echo "[skip] No XFCE panel found; launcher not added (command installed: $BIN)"
  echo "[✓] Start menu installed"
  exit 0
fi

ids=$(xfconf-query -c xfce4-panel -p "/panels/panel-$PANEL/plugin-ids" 2>/dev/null | sed -n 's/^[0-9][0-9]*$/&/p' || true)
wid=""; for id in $ids; do [ "$(xfconf-query -c xfce4-panel -p "/plugins/plugin-$id" 2>/dev/null || true)" = "whiskermenu" ] && wid=$id; done
have=""; for id in $ids; do
  if [ "$(xfconf-query -c xfce4-panel -p "/plugins/plugin-$id" 2>/dev/null || true)" = "launcher" ]; then
    items=$(xfconf-query -c xfce4-panel -p "/plugins/plugin-$id/items" 2>/dev/null | grep -o 'easylinux-start-menu.desktop' || true)
    [ -n "$items" ] && have=$id
  fi
done
if [ -z "$have" ]; then
  max=0; for id in $ids; do [ "$id" -gt "$max" ] && max=$id; done
  nid=$((max+1))
  xfconf-query -c xfce4-panel -p "/plugins/plugin-$nid" -n -t string -s launcher
  mkdir -p "${XDG_CONFIG_HOME:-$HOME/.config}/xfce4/panel/launcher-$nid"
  ln -sf "$DESK" "${XDG_CONFIG_HOME:-$HOME/.config}/xfce4/panel/launcher-$nid/easylinux-start-menu.desktop"
  xfconf-query -c xfce4-panel -p "/plugins/plugin-$nid/items" -n -a -t string -s easylinux-start-menu.desktop
  # insert right after whisker (or at start); the whisker button is removed below
  new=(); inserted=0
  for id in $ids; do
    new+=("$id")
    if [ -n "$wid" ] && [ "$id" = "$wid" ]; then new+=("$nid"); inserted=1; fi
  done
  [ "$inserted" = 0 ] && new=("$nid" "${new[@]}")
  # keep showdesktop last
  sd=""; rest=(); for id in "${new[@]}"; do [ "$(xfconf-query -c xfce4-panel -p "/plugins/plugin-$id" 2>/dev/null || true)" = "showdesktop" ] && sd="$id" || rest+=("$id"); done
  final=("${rest[@]}"); [ -n "$sd" ] && final+=("$sd")
  args=(); for id in "${final[@]}"; do args+=(-t int -s "$id"); done
  xfconf-query -c xfce4-panel -p "/panels/panel-$PANEL/plugin-ids" --force-array "${args[@]}"
  echo "[ok] Panel launcher added (panel $PANEL, plugin $nid)."
else
  echo "[skip] Panel launcher already present (plugin $have)."
fi
# This Start menu replaces the Whisker menu: take the old button off the panel. Its settings stay in
# xfconf, so adding "Whisker Menu" again from the panel preferences brings the old menu back.
if [ -n "$wid" ]; then
  cur=$(xfconf-query -c xfce4-panel -p "/panels/panel-$PANEL/plugin-ids" 2>/dev/null | sed -n 's/^[0-9][0-9]*$/&/p' || true)
  keep=(); for id in $cur; do [ "$id" = "$wid" ] || keep+=("$id"); done
  args=(); for id in "${keep[@]}"; do args+=(-t int -s "$id"); done
  [ -z "${XDG_RUNTIME_DIR:-}" ] || touch "$XDG_RUNTIME_DIR/easyset-panel-change" 2>/dev/null || true   # panel-guard.py: this change is ours
  xfconf-query -c xfce4-panel -p "/panels/panel-$PANEL/plugin-ids" --force-array "${args[@]}"
  echo "[ok] Whisker menu button removed from the panel (plugin $wid)."
fi
if [ -z "${ES_TEST:-}" ] && [ -z "${ES_NO_RESTART:-}" ]; then xfce4-panel -r >/dev/null 2>&1 || true; fi

echo "[✓] Start menu installed. Command: $BIN (config: $CONF)"
