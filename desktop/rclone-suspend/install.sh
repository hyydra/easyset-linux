#!/usr/bin/env bash
# Install the rclone suspend hook (root). Only for a machine that mounts Google Drive with a user
# unit named rclone-gdrive.service. Remove again with: install.sh --uninstall
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DEST="${ES_SLEEP_DIR:-/etc/systemd/system-sleep}/rclone-gdrive-sleep"

if [ "${1:-}" = "--uninstall" ]; then
    rm -f "$DEST"
    echo "[✓] Removed $DEST"
    exit 0
fi
mkdir -p "$(dirname "$DEST")"
install -m 755 "$SCRIPT_DIR/rclone-gdrive-sleep.sh" "$DEST"
echo "[✓] Installed $DEST (stops rclone-gdrive.service before suspend, starts it after)"
