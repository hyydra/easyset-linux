#!/usr/bin/env bash
# Usage: fix-alsa-snd.sh [alsa-base.conf]
# Early in the boot "snd" is loaded before its optional helpers (snd-ioctl32, snd-seq) can be,
# and udev then logs "Error running install command ... for module snd". End that line in ":"
# like its neighbours, so only a failure of snd itself is reported. Safe to run repeatedly;
# it also removes the "|| true" that earlier versions added again on every run.
set -euo pipefail
CONF="${1:-/etc/modprobe.d/alsa-base.conf}"
[ -f "$CONF" ] || exit 0

NEW="$(mktemp)"
trap 'rm -f "$NEW"' EXIT
sed -E '/^install snd .*snd-ioctl32/ {
    s#(snd-ioctl32)( 2>/dev/null \|\| true)+#\1#
    /; : ; \}[[:space:]]*$/! s#;[[:space:]]*\}[[:space:]]*$#; : ; }#
}' "$CONF" > "$NEW"

if cmp -s "$NEW" "$CONF"; then
    echo "[✓] ALSA module line needs no change in $CONF"
else
    cat "$NEW" > "$CONF"    # keeps the owner and mode of the file
    echo "[✓] Optional ALSA modules no longer cause boot errors ($CONF)"
fi
