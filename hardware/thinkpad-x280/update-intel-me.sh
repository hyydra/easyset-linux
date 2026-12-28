#!/usr/bin/env bash
# Intel Management Engine (ME) firmware update for the ThinkPad X280, with a guarded reboot.
# Run as your normal user; the root steps ask for your password (polkit window, or sudo without a graphical session). Never runs by itself.
#
#   (no option) / --check   read-only checks: charger, battery, UEFI boot, EFI partition space,
#                           fwupd's UEFI updater, Secure Boot, GRUB menu, unconfirmed easylinux
#                           changes, and whether LVFS offers an ME update
#   --update                checks, then (after you type "yes") stage the LVFS update with fwupd
#                           WITHOUT fwupd's own reboot, verify it is really staged for the next
#                           boot and that Ubuntu stays first in BootOrder, and reboot only after
#                           you type REBOOT. Run it again after the reboot: it reports the result.
#   --verify                after-reboot report only
#
# The ME update is applied by the UEFI firmware during the reboot (UEFI capsule). A reboot is
# only offered when the capsule is staged, so a reboot never happens for nothing.
set -uo pipefail

DMI="${EASYLINUX_DMI_FILE:-/sys/class/dmi/id/product_version}"
POWER="${EASYLINUX_POWER_SYSFS:-/sys/class/power_supply}"
EFI_SYSFS="${EASYLINUX_EFI_SYSFS:-/sys/firmware/efi}"
ESP_MOUNTS="${EASYLINUX_ESP_MOUNTS:-/boot/efi /efi /boot}"
FWUPD_EFI_DIRS="${EASYLINUX_FWUPD_EFI_DIRS:-/usr/libexec/fwupd/efi /usr/lib/fwupd/efi}"
GRUB_DEFAULT="${EASYLINUX_GRUB_DEFAULT:-/etc/default/grub}"
GUARD_STATE="${ES_STATE_DIR:-/var/lib/easylinux}"
ME_STATE="${EASYLINUX_ME_STATE:-${XDG_STATE_HOME:-$HOME/.local/state}/easylinux/intel-me-staged}"
# shellcheck source=../../safety/as-root.sh
source "$(dirname "${BASH_SOURCE[0]}")/../../safety/as-root.sh"
MIN_BATTERY=30
MIN_ESP_MB=32

WARNINGS=0; FAILS=0
ok()   { echo "  [ok]   $*"; }
warn() { echo "  [warn] $*"; WARNINGS=$((WARNINGS + 1)); }
stop() { echo "  [STOP] $*"; FAILS=$((FAILS + 1)); }

# fwupd JSON -> "DeviceId<TAB>Version<TAB>Flags<TAB>OfferedVersion" for the Intel ME
me_info() {
    local devs upd
    devs="$(fwupdmgr get-devices --json 2>/dev/null)"
    upd="$(fwupdmgr get-updates --json 2>/dev/null)"
    DEVS="$devs" UPD="$upd" python3 -I -c '
import json, os
def load(s):
    try: return json.loads(s).get("Devices", [])
    except Exception: return []
def is_me(d): return "management engine" in d.get("Name", "").lower()
me = next((d for d in load(os.environ["DEVS"]) if is_me(d)), None)
if me is None: raise SystemExit(0)
offered = ""
for d in load(os.environ["UPD"]):
    if is_me(d) or d.get("DeviceId") == me.get("DeviceId"):
        rel = d.get("Releases", [])
        if rel: offered = rel[0].get("Version", "")
        break
print(me.get("DeviceId", ""), me.get("Version", ""), ",".join(me.get("Flags", [])), offered, sep="\t")
'
}
read_me() { IFS=$'\t' read -r ME_ID ME_VER ME_FLAGS ME_OFFER < <(me_info) || true; }
has_flag() { [[ ",$ME_FLAGS," == *",$1,"* ]]; }

boot_next() { efibootmgr 2>/dev/null | sed -n 's/^BootNext: //p'; }

verify_after_reboot() {
    local before target
    before="$(cut -f1 "$ME_STATE" 2>/dev/null)"; target="$(cut -f2 "$ME_STATE" 2>/dev/null)"
    read_me
    echo "=== Intel ME after the reboot ==="
    echo "  before: ${before:-unknown}"
    echo "  now:    ${ME_VER:-unknown}"
    if [ -n "$target" ] && [ "${ME_VER:-}" = "$target" ]; then
        echo "  [ok]   Intel ME is on $target: the update worked."
        rm -f "$ME_STATE"
        return 0
    fi
    echo "  [!]    Intel ME is not on ${target:-the new version}. fwupd's record of the attempt:"
    fwupdmgr get-history 2>/dev/null | sed -n '1,40p'
    echo "  The old firmware is still running, so the laptop works as before."
    return 1
}

checks() {
    echo "=== Intel ME update: checks (nothing is changed) ==="
    if ! grep -qs 'ThinkPad X280' "$DMI"; then
        echo "[skip] Not a ThinkPad X280: Intel ME update not applicable"; exit 0
    fi
    ok "ThinkPad X280"
    if ! command -v fwupdmgr >/dev/null 2>&1; then
        stop "fwupd missing: sudo apt install fwupd"
    fi

    local ac=0 p t cap
    for p in "$POWER"/*; do
        t="$(cat "$p/type" 2>/dev/null)"
        case "$t" in Mains|USB*) [ "$(cat "$p/online" 2>/dev/null)" = 1 ] && ac=1 ;; esac
    done
    if [ "$ac" = 1 ]; then ok "charger connected"; else stop "plug in the charger"; fi
    cap="$(cat "$POWER/BAT0/capacity" 2>/dev/null || echo 0)"
    if [ "$cap" -ge "$MIN_BATTERY" ] 2>/dev/null; then ok "battery $cap%"; else stop "battery ${cap}%: charge to at least $MIN_BATTERY% first"; fi

    if [ -d "$EFI_SYSFS" ]; then ok "booted in UEFI mode"; else stop "not booted in UEFI mode: the update needs UEFI"; fi

    local m line fs avail esp=""
    for m in $ESP_MOUNTS; do
        line="$(findmnt -n -b -o FSTYPE,AVAIL --mountpoint "$m" 2>/dev/null | head -n 1)"
        read -r fs avail <<<"$line"
        if [ "${fs:-}" = vfat ]; then esp="$m"; break; fi
    done
    if [ -z "$esp" ]; then stop "EFI partition not mounted (expected at /boot/efi)"
    elif [ $(( ${avail:-0} / 1048576 )) -ge "$MIN_ESP_MB" ]; then ok "EFI partition $esp: $(( avail / 1048576 )) MB free"
    else stop "EFI partition $esp has only $(( ${avail:-0} / 1048576 )) MB free (need $MIN_ESP_MB MB)"; fi

    local d bin="" signed="" sb
    for d in $FWUPD_EFI_DIRS; do
        for f in "$d"/fwupd*.efi*; do
            [ -e "$f" ] || continue
            [ -n "$bin" ] || bin="$f"
            case "$f" in *.signed) signed="$f" ;; esac
        done
    done
    if [ -n "$bin" ]; then ok "fwupd UEFI updater: $bin"
    else warn "no fwupd UEFI updater found (fwupd may use capsule-on-disk; the staging check after the update decides)"; fi
    sb="$(mokutil --sb-state 2>/dev/null | head -n 1)"
    case "$sb" in
        *enabled*)  if [ -n "$signed" ]; then ok "Secure Boot on, signed fwupd updater present"
                    else warn "Secure Boot on but no signed fwupd updater: if staging fails, sudo apt install fwupd-signed"; fi ;;
        *disabled*) ok "Secure Boot off" ;;
        *)          warn "Secure Boot state unknown (mokutil not installed)" ;;
    esac

    local style tmo
    style="$(cat "$GRUB_DEFAULT" "$GRUB_DEFAULT".d/*.cfg 2>/dev/null | sed -n 's/^GRUB_TIMEOUT_STYLE=//p' | tail -n 1 | tr -d '"')"
    tmo="$(cat "$GRUB_DEFAULT" "$GRUB_DEFAULT".d/*.cfg 2>/dev/null | sed -n 's/^GRUB_TIMEOUT=//p' | tail -n 1 | tr -d '"')"
    if [ "${style:-menu}" = menu ] && [ "${tmo:-5}" != 0 ]; then ok "GRUB menu is shown (${tmo:-5} s)"
    else warn "GRUB menu is hidden (style=${style:-menu}, timeout=${tmo:-5}); hold Shift or press Esc at boot to reach it (sudo easyset --boot shows it)"; fi

    if [ -s "$GUARD_STATE/pending" ]; then
        stop "easylinux has unconfirmed system changes: boot to the desktop once first, so the boot guard cannot mistake the firmware reboot for a failed boot (sudo easylinux-rollback --status)"
    else ok "no unconfirmed easylinux changes"; fi

    read_me
    if [ -z "${ME_ID:-}" ]; then stop "fwupd does not list the Intel Management Engine"
    elif [ -z "${ME_OFFER:-}" ]; then
        echo "  [done] Intel ME ${ME_VER}: no newer version offered by LVFS (run 'sudo fwupdmgr refresh' if the metadata is old)."
        UP_TO_DATE=1
    elif ! has_flag updatable; then stop "Intel ME $ME_VER is not updatable right now (fwupd flags: $ME_FLAGS)"
    else ok "Intel ME $ME_VER -> $ME_OFFER offered by LVFS"; fi

    echo
    echo "  Check yourself (Linux cannot read it): BIOS setup (F1) > Security > UEFI BIOS Update Option >"
    echo "  'Windows UEFI Firmware Update' must be Enabled, or the firmware ignores the update."
    echo
    if [ "$FAILS" -gt 0 ]; then echo "=== $FAILS check(s) failed. Nothing was changed. ==="; return 1; fi
    echo "=== Checks passed ($WARNINGS warning(s)). ==="
}

stage() {
    echo "=== Staging the update (asks for your password) ==="
    as_root fwupdmgr refresh --force || echo "  [warn] metadata refresh failed; using the cached metadata"
    read_me
    if [ -z "${ME_OFFER:-}" ]; then echo "  [done] LVFS offers no newer Intel ME version. Nothing to do."; return 2; fi
    if ! as_root fwupdmgr update "$ME_ID" --no-reboot-check; then
        echo "=== fwupd could not stage the update. Not rebooting. ==="; return 1
    fi
}

verify_staged() {
    echo "=== Is the update waiting for the next boot? ==="
    local staged=0 eb next order first name
    read_me
    if has_flag needs-reboot; then ok "fwupd marks the Intel ME as waiting for a reboot"; staged=1; fi
    if command -v efibootmgr >/dev/null 2>&1; then
        eb="$(efibootmgr 2>/dev/null)"
        next="$(sed -n 's/^BootNext: //p' <<<"$eb")"
        if [ -n "$next" ]; then
            name="$(grep "^Boot$next" <<<"$eb" | cut -c11- | cut -d$'\t' -f1)"
            ok "next boot runs: $name"; staged=1
        fi
        order="$(sed -n 's/^BootOrder: //p' <<<"$eb")"; first="${order%%,*}"
        name="$(grep "^Boot${first:-none}" <<<"$eb" | cut -c11- | cut -d$'\t' -f1)"
        if grep -qiE 'ubuntu|shim|grub' <<<"$name"; then ok "afterwards the laptop starts $name again (first in BootOrder)"
        else warn "first BootOrder entry is '${name:-?}', not Ubuntu: if it doesn't come back to Ubuntu, press F12 at the Lenovo logo and pick ubuntu"; fi
    fi
    if [ "$staged" = 0 ]; then
        echo "=== The update is NOT staged, so a reboot would change nothing. Not rebooting. ==="; return 1
    fi
}

guarded_reboot() {
    mkdir -p "$(dirname "$ME_STATE")"
    printf '%s\t%s\n' "$ME_VER" "$ME_OFFER" > "$ME_STATE"
    cat <<'EOF'

=== Ready. What the reboot will look like ===
  - The Lenovo logo with an update message or a progress bar; the screen may go black and the
    laptop may restart 2-3 times. Up to ~10 minutes is normal.
  - Do NOT power off, close the lid or unplug the charger until you see the login screen.
  - If it starts but not into Ubuntu: press F12 at the Lenovo logo and choose ubuntu.
  - After login, run 'easyset --me-update' again: it shows whether the update worked.

EOF
    local ans
    read -rp "Save your work, then type REBOOT to restart now (anything else cancels): " ans
    if [ "$ans" = REBOOT ]; then
        sync
        as_root systemctl reboot
    else
        echo "Cancelled. The update stays staged and runs at your next reboot."
    fi
}

UP_TO_DATE=0
case "${1:---check}" in
    --check)
        checks; exit $?
        ;;
    --verify)
        verify_after_reboot; exit $?
        ;;
    --update)
        if [ -s "$ME_STATE" ]; then
            read_me
            still_staged=0
            if has_flag needs-reboot || [ -n "$(boot_next)" ]; then still_staged=1; fi
            if [ "${ME_VER:-}" != "$(cut -f1 "$ME_STATE")" ] || [ "$still_staged" = 0 ]; then
                verify_after_reboot; exit $?
            fi
            echo "[i] An Intel ME update is already staged; it runs at the next reboot."
            ME_OFFER="$(cut -f2 "$ME_STATE")"
            verify_staged || exit 1
            guarded_reboot; exit 0
        fi
        checks || exit 1
        [ "$UP_TO_DATE" = 0 ] || exit 0
        read -rp "Stage the Intel ME update now? Type yes to continue: " go
        [ "$go" = yes ] || { echo "Cancelled. Nothing was changed."; exit 0; }
        stage; rc=$?
        [ "$rc" = 2 ] && exit 0
        [ "$rc" = 0 ] || exit 1
        verify_staged || exit 1
        guarded_reboot
        ;;
    *)
        echo "Usage: ${0##*/} [--check | --update | --verify]"; exit 1
        ;;
esac
