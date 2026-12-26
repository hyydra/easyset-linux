#!/usr/bin/env bash
# Automatic software updates (root): unattended-upgrades for the Ubuntu archive and for every
# third-party apt repository that is configured right now (Chrome, Tailscale, vendor repos ...).
# No automatic reboot. Opt-in (easyset --auto-updates), not part of --system: auto-updating
# third-party repositories is a trust decision. Re-run it after adding a new apt repository.
set -euo pipefail

if [ "$EUID" -ne 0 ] && [ -z "${ES_TEST:-}" ]; then
    echo "[-] Please run as root: sudo $0"
    exit 1
fi

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ETC="${EASYLINUX_ETC:-/etc}"
LISTS="${ES_APT_LISTS:-/var/lib/apt/lists}"
CONF="$ETC/apt/apt.conf.d/51easylinux-auto-updates"

# shellcheck source=../../safety/lib.sh
source "$SCRIPT_DIR/../../safety/lib.sh"

echo "=== Automatic software updates ==="
if [ -z "${ES_TEST:-}" ] && ! command -v apt-get >/dev/null 2>&1; then
    echo "[skip] No apt: this module is for Debian and Ubuntu"
    exit 0
fi

es_begin auto-updates
es_backup "$CONF"
es_arm

if [ -z "${ES_TEST:-}" ]; then
    DEBIAN_FRONTEND=noninteractive apt-get install -y unattended-upgrades >/dev/null
fi

# Origin and Suite of every configured repository, from the Release files apt already verified.
patterns=()
for f in "$LISTS"/*InRelease "$LISTS"/*_Release; do
    [ -f "$f" ] || continue
    origin="$(sed -n 's/^Origin: //p' "$f" | head -1)"
    suite="$(sed -n 's/^Suite: //p' "$f" | head -1)"
    codename="$(sed -n 's/^Codename: //p' "$f" | head -1)"
    [ -n "$origin" ] || continue
    key=suite; value="$suite"
    [ -n "$value" ] || { key=codename; value="$codename"; }   # some vendors (Tailscale) give only a codename
    [ -n "$value" ] || continue
    case "$origin$value" in *,*|*\"*) continue ;; esac     # cannot be written as a pattern
    case "$value" in *backports*|*proposed*) continue ;; esac   # only what the vendor ships as stable
    patterns+=("origin=$origin,$key=$value")
done

mkdir -p "$(dirname "$CONF")"
{
    echo "// easylinux: automatic updates (easyset --auto-updates). Remove this file to stop."
    echo 'APT::Periodic::Update-Package-Lists "1";'
    echo 'APT::Periodic::Unattended-Upgrade "1";'
    echo 'Unattended-Upgrade::Automatic-Reboot "false";'
    echo 'Unattended-Upgrade::Origins-Pattern {'
    printf '%s\n' "${patterns[@]}" | sort -u | while IFS= read -r p; do printf '    "%s";\n' "$p"; done
    echo '};'
} > "$CONF"
echo "[✓] Wrote $CONF ($(printf '%s\n' "${patterns[@]}" | sort -u | wc -l) repositories)"
printf '    %s\n' "$(printf '%s\n' "${patterns[@]}" | sort -u)"

if [ -z "${ES_TEST:-}" ] && [ -d /run/systemd/system ]; then
    systemctl enable --now apt-daily.timer apt-daily-upgrade.timer >/dev/null 2>&1 || true
    unattended-upgrade --dry-run 2>&1 | tail -3 || true
fi
echo "=== Done ==="
