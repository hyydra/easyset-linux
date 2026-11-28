#!/usr/bin/env bash
# Command-line entry point for the easyset update manager. All update logic is in
# windows_update_core.py; installing always goes through the window, which asks first.
set -euo pipefail
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

open_window() {
    if [ -z "${DISPLAY:-}${WAYLAND_DISPLAY:-}" ]; then
        echo "[-] No graphical session. Update with: sudo apt update && sudo apt upgrade" >&2
        exit 1
    fi
    exec "$DIR/windows-update-gui.py" "$@"
}

case "${1:-}" in
    --check-boot)       exec python3 -B "$DIR/windows_update_core.py" --check-boot ;;
    --now)              open_window ;;
    --sleep-and-update) open_window --then-sleep ;;
    --listen)           exec "$DIR/windows-update-listener.py" ;;
    *)
        echo "Usage: $0 {--now | --listen | --sleep-and-update | --check-boot}"
        exit 1
        ;;
esac
