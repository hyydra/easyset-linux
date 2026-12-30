#!/usr/bin/env bash
# Fingerprint reader (Synaptics 06cb:009a, python3-validity driver) after sleep.
# On wake-up the reader comes back as a new USB device, but the driver opens it only when it starts:
# its own resume step then fails with "No such device" and the reader is dead until a restart.
# So the resume step restarts the driver instead. Nothing is installed; without the driver this skips.
set -euo pipefail

if [ "$EUID" -ne 0 ] && [ -z "${ES_TEST:-}" ]; then
    echo "[-] Please run as root: sudo $0"
    exit 1
fi

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ETC="${EASYLINUX_ETC:-/etc}"
UNITS="${EASYLINUX_UNITS:-/usr/lib/systemd/system}"
DROPIN="$ETC/systemd/system/open-fprintd-resume.service.d/easylinux.conf"

echo "=== Fingerprint reader after sleep ==="
if [ ! -f "$UNITS/python3-validity.service" ] || [ ! -f "$UNITS/open-fprintd-resume.service" ]; then
    echo "[skip] The python3-validity fingerprint driver is not installed"
    exit 0
fi

# shellcheck source=../../safety/lib.sh
source "$SCRIPT_DIR/../../safety/lib.sh"
es_begin fingerprint-resume
es_backup "$DROPIN"
es_arm

mkdir -p "$(dirname "$DROPIN")"
cat > "$DROPIN" << 'CONF'
# easylinux: the reader is a new USB device after sleep, so restart its driver.
# open-fprintd too, or it would still take the reader for suspended.
[Service]
ExecStart=
ExecStart=/bin/sh -c 'sleep 1; exec systemctl restart open-fprintd.service python3-validity.service'
CONF
echo "[✓] The fingerprint driver restarts after every wake-up ($DROPIN)"

if [ -z "${ES_TEST:-}" ] && [ -d /run/systemd/system ]; then
    systemctl daemon-reload
    systemctl reset-failed open-fprintd-resume.service 2>/dev/null || true
    # the same step as after a wake-up, so a reader that is dead now works again
    if systemctl restart open-fprintd-resume.service; then
        echo "[✓] Fingerprint driver restarted now"
    else
        echo "[!] The fingerprint driver did not restart; see: systemctl status python3-validity" >&2
    fi
fi
echo "=== Done ==="
