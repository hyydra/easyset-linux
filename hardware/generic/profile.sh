#!/usr/bin/env bash
# Hardware profile of this machine, from hardware/profiles.tsv (source this file, then call hw_profile).
# A new model is one row in the table, not new code. EASYLINUX_HARDWARE=<id> forces a profile,
# EASYLINUX_DMI_DIR points at another DMI directory (tests, previews).
_HW_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"

hw_dmi() {   # value of one DMI field
    if [ "$1" = product_version ] && [ -n "${EASYLINUX_DMI_FILE:-}" ]; then
        head -1 "$EASYLINUX_DMI_FILE" 2>/dev/null
    else
        head -1 "${EASYLINUX_DMI_DIR:-/sys/class/dmi/id}/$1" 2>/dev/null
    fi
}

hw_profile() {
    if [ -n "${EASYLINUX_HARDWARE:-}" ]; then echo "$EASYLINUX_HARDWARE"; return; fi
    local id field regex status note value
    while IFS=$'\t' read -r id field regex status note; do
        case "$id" in ''|'#'*) continue ;; esac
        value="$(hw_dmi "$field")"
        if printf '%s\n' "$value" | grep -qE -- "$regex"; then echo "$id"; return; fi
    done < "${EASYLINUX_PROFILES:-$_HW_ROOT/hardware/profiles.tsv}"
    echo generic
}
