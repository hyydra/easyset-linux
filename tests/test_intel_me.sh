#!/usr/bin/env bash
# Intel ME update: checks, staging and the guarded reboot, with fwupd, efibootmgr, findmnt,
# sudo and systemctl replaced by stubs. Nothing is flashed and nothing reboots.
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
sandbox
cd "$TEST_ROOT" || exit 1
S=hardware/thinkpad-x280/update-intel-me.sh
M="$SB/me"; mkdir -p "$M/power/AC" "$M/power/BAT0" "$M/efi" "$M/fwupd-efi"

dev_json() {   # dev_json VERSION FLAGS...
    local v="$1"; shift; local f; f="$(printf '"%s",' "$@")"
    printf '{"Devices":[{"Name":"Intel Management Engine","DeviceId":"84bf","Version":"%s","Flags":[%s]}]}\n' "$v" "${f%,}" > "$M/devices.json"
}
upd_json() { printf '{"Devices":[{"Name":"Intel Management Engine","DeviceId":"84bf","Releases":[{"Version":"%s"}]}]}\n' "$1" > "$M/updates.json"; }

cat > "$SB/bin/fwupdmgr" <<EOF
#!/bin/sh
echo "fwupdmgr \$*" >> "$M/calls"
case "\$1" in
    get-devices) cat "$M/devices.json" ;;
    get-updates) cat "$M/updates.json" 2>/dev/null ;;
    get-history) echo "HISTORY" ;;
    update) [ -e "$M/update-fails" ] && exit 1
            [ -e "$M/update-noop" ] && exit 0
            sed 's/"updatable"/"updatable","needs-reboot"/' "$M/devices.json" > "$M/d.new" && mv "$M/d.new" "$M/devices.json" ;;
esac
exit 0
EOF
printf '#!/bin/sh\ncat "%s/efiboot" 2>/dev/null\n' "$M" > "$SB/bin/efibootmgr"
printf '#!/bin/sh\nfor a; do last="$a"; done\n[ "$last" = /boot/efi ] && cat "%s/esp"\nexit 0\n' "$M" > "$SB/bin/findmnt"
printf '#!/bin/sh\necho "SecureBoot enabled"\n' > "$SB/bin/mokutil"
printf '#!/bin/sh\necho "sudo $*" >> "%s/calls"\nexec "$@"\n' "$M" > "$SB/bin/sudo"
printf '#!/bin/sh\necho "systemctl $*" >> "%s/calls"\n' "$M" > "$SB/bin/systemctl"
chmod +x "$SB/bin/"*

reset_state() {
    echo "ThinkPad X280" > "$M/dmi"
    echo Mains > "$M/power/AC/type"; echo 1 > "$M/power/AC/online"
    echo Battery > "$M/power/BAT0/type"; echo 80 > "$M/power/BAT0/capacity"
    echo "vfat 104857600" > "$M/esp"
    : > "$M/fwupd-efi/fwupdx64.efi.signed"
    printf 'GRUB_TIMEOUT_STYLE=menu\nGRUB_TIMEOUT=5\n' > "$M/grub"
    printf 'BootCurrent: 0001\nBootOrder: 0001,0002\nBoot0001* ubuntu\tHD(1)\nBoot0002* Windows\tHD(1)\n' > "$M/efiboot"
    dev_json 184.65.3590 internal updatable; upd_json 184.96.4657
    rm -rf "$M/calls" "$M/update-fails" "$M/update-noop" "$M/state" "$SB/st"
}
me() {   # me ARGS... ; stdin = answers
    EASYLINUX_DMI_FILE="$M/dmi" EASYLINUX_POWER_SYSFS="$M/power" EASYLINUX_EFI_SYSFS="$M/efi" \
    EASYLINUX_ESP_MOUNTS="/boot/efi" EASYLINUX_FWUPD_EFI_DIRS="$M/fwupd-efi" EASYLINUX_GRUB_DEFAULT="$M/grub" \
    EASYLINUX_ME_STATE="$M/state" PATH="$SB/bin:$PATH" bash "$S" "$@" > "$SB/out" 2>&1
}

echo "-- Intel ME: checks"
reset_state; me --check
assert_eq "$?" 0 "all checks pass on a ready X280"
assert_contains "$SB/out" "Intel ME 184.65.3590 -> 184.96.4657 offered by LVFS" "current and offered version shown"
assert_contains "$SB/out" "Secure Boot on, signed fwupd updater present" "Secure Boot with the signed updater is fine"
assert_contains "$SB/out" "Windows UEFI Firmware Update" "the BIOS setting to check is named"
assert_lacks "$M/calls" "fwupdmgr update" "--check never updates"
assert_lacks "$M/calls" "sudo" "--check needs no root"

echo "ThinkPad T14" > "$M/dmi"; me --check
assert_eq "$?" 0 "other laptops: skipped, not an error"
assert_contains "$SB/out" "Not a ThinkPad X280" "other laptops are skipped"

reset_state; echo 0 > "$M/power/AC/online"; echo 20 > "$M/power/BAT0/capacity"; me --check
assert_eq "$?" 1 "no charger and low battery stop it"
assert_contains "$SB/out" "plug in the charger" "missing charger reported"
assert_contains "$SB/out" "battery 20%" "low battery reported"

reset_state; rm -rf "$M/efi"; echo "vfat 1048576" > "$M/esp"; me --check
assert_contains "$SB/out" "not booted in UEFI mode" "legacy boot is stopped"
assert_contains "$SB/out" "only 1 MB free" "full EFI partition is stopped"
mkdir -p "$M/efi"

reset_state; rm -f "$M/fwupd-efi/"*; printf 'GRUB_TIMEOUT_STYLE=hidden\nGRUB_TIMEOUT=0\n' > "$M/grub"; me --check
assert_eq "$?" 0 "warnings alone do not stop it"
assert_contains "$SB/out" "no signed fwupd updater" "Secure Boot without the signed updater is a warning"
assert_contains "$SB/out" "GRUB menu is hidden" "hidden GRUB menu is a warning"

reset_state; mkdir -p "$SB/st"; echo "/var/backups/easylinux/x" > "$SB/st/pending"; me --check
assert_eq "$?" 1 "unconfirmed easylinux changes stop it"
assert_contains "$SB/out" "unconfirmed system changes" "the boot guard conflict is explained"

reset_state; printf '{"Devices":[]}\n' > "$M/updates.json"; me --check
assert_eq "$?" 0 "nothing offered is not an error"
assert_contains "$SB/out" "no newer version offered" "up to date reported"

echo "-- Intel ME: update and guarded reboot"
reset_state; printf 'no\n' | me --update
assert_lacks "$M/calls" "fwupdmgr update" "answering no stages nothing"

reset_state
printf 'BootCurrent: 0001\nBootNext: 0005\nBootOrder: 0001,0002\nBoot0001* ubuntu\tHD(1)\nBoot0005* Linux-Firmware-Updater\tHD(1)\n' > "$M/efiboot.staged"
cp "$M/efiboot.staged" "$M/efiboot"
printf 'yes\nnot now\n' | me --update
assert_contains "$M/calls" "sudo fwupdmgr refresh --force" "metadata refreshed with sudo"
assert_contains "$M/calls" "sudo fwupdmgr update 84bf --no-reboot-check" "update staged without fwupd's own reboot"
assert_contains "$SB/out" "fwupd marks the Intel ME as waiting for a reboot" "staging is verified"
assert_contains "$SB/out" "next boot runs: Linux-Firmware-Updater" "BootNext is shown"
assert_contains "$SB/out" "starts ubuntu again" "Ubuntu stays first in BootOrder"
assert_lacks "$M/calls" "systemctl reboot" "no reboot without typing REBOOT"
assert_contains "$M/state" "184.65.3590" "old version recorded for the after-reboot report"

printf 'REBOOT\n' | me --update
assert_contains "$SB/out" "already staged" "running again while staged does not flash twice"
assert_eq "$(grep -c "^fwupdmgr update" "$M/calls")" 1 "fwupd update ran only once"
assert_contains "$M/calls" "sudo systemctl reboot" "typing REBOOT reboots"

echo "-- Intel ME: after the reboot"
dev_json 184.96.4657 internal updatable; printf 'BootCurrent: 0001\nBootOrder: 0001\nBoot0001* ubuntu\tHD(1)\n' > "$M/efiboot"
me --update
assert_eq "$?" 0 "successful update reported"
assert_contains "$SB/out" "the update worked" "success message"
assert_no_file "$M/state" "state cleared after success"

reset_state; printf '184.65.3590\t184.96.4657\n' > "$M/state"; printf 'BootCurrent: 0001\nBootOrder: 0001\nBoot0001* ubuntu\tHD(1)\n' > "$M/efiboot"
me --update
assert_eq "$?" 1 "failed update reported as failure"
assert_contains "$SB/out" "HISTORY" "fwupd history shown on failure"
assert_lacks "$M/calls" "fwupdmgr update" "a failed attempt is not retried automatically"

reset_state; touch "$M/update-fails"; printf 'yes\n' | me --update
assert_eq "$?" 1 "fwupd error stops it"
assert_lacks "$M/calls" "systemctl reboot" "no reboot after a failed staging"

reset_state; touch "$M/update-noop"
printf 'yes\nREBOOT\n' | me --update
assert_eq "$?" 1 "update that is not staged is caught"
assert_contains "$SB/out" "NOT staged" "unstaged update explained"
assert_lacks "$M/calls" "systemctl reboot" "no pointless reboot"

echo "-- install.sh dispatch"
reset_state
EASYLINUX_DMI_FILE="$M/dmi" EASYLINUX_POWER_SYSFS="$M/power" EASYLINUX_EFI_SYSFS="$M/efi" EASYLINUX_ESP_MOUNTS="/boot/efi" \
    EASYLINUX_FWUPD_EFI_DIRS="$M/fwupd-efi" EASYLINUX_GRUB_DEFAULT="$M/grub" EASYLINUX_ME_STATE="$M/state" \
    PATH="$SB/bin:$PATH" bash install.sh --me-check > "$SB/out" 2>&1
assert_contains "$SB/out" "offered by LVFS" "--me-check runs the checks"
for fn in apply_user apply_system install_all; do
    body="$(sed -n "/^$fn()/,/^}/p" install.sh)"
    if grep -q update-intel-me <<<"$body"; then bad "$fn must not run the ME update"; else ok "$fn does not run the ME update"; fi
done
finish
