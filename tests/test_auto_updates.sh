#!/usr/bin/env bash
# Automatic updates modules against fake apt lists and a fake home (sandboxed).
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
sandbox
cd "$TEST_ROOT"

L="$SB/lists"; mkdir -p "$L"
printf 'Origin: Ubuntu\nLabel: Ubuntu\nSuite: resolute-security\nCodename: resolute\n' > "$L/archive_resolute-security_InRelease"
printf 'Origin: Ubuntu\nSuite: resolute-updates\n' > "$L/archive_resolute-updates_InRelease"
printf 'Origin: Ubuntu\nSuite: resolute-backports\n' > "$L/archive_resolute-backports_InRelease"
printf 'Origin: Google LLC\nLabel: Google\nSuite: stable\n' > "$L/dl.google.com_InRelease"
printf 'Origin: Odd,Vendor\nSuite: stable\n' > "$L/odd_InRelease"
printf 'Origin: Tailscale\nLabel: Tailscale\nCodename: resolute\n' > "$L/pkgs.tailscale.com_InRelease"
printf 'Label: no origin here\nSuite: stable\n' > "$L/noorigin_InRelease"
export ES_APT_LISTS="$L" EASYLINUX_ETC="$SB/etc"
C="$SB/etc/apt/apt.conf.d/51easylinux-auto-updates"

echo "-- system part"
bash desktop/auto-updates/setup-system.sh > "$SB/out" 2>&1
assert_eq "$?" 0 "setup runs"
assert_file "$C" "config is written"
assert_contains "$C" 'APT::Periodic::Unattended-Upgrade "1";' "unattended upgrades are switched on"
assert_contains "$C" 'Unattended-Upgrade::Automatic-Reboot "false";' "no automatic reboot"
assert_contains "$C" '"origin=Ubuntu,suite=resolute-security";' "Ubuntu security is allowed"
assert_contains "$C" '"origin=Ubuntu,suite=resolute-updates";' "Ubuntu updates are allowed"
assert_contains "$C" '"origin=Google LLC,suite=stable";' "a third-party repository is allowed"
assert_lacks "$C" 'backports' "backports are left out"
assert_lacks "$C" 'Odd' "an origin that cannot be written as a pattern is left out"
assert_contains "$C" '"origin=Tailscale,codename=resolute";' "a repository with only a codename is allowed"
assert_eq "$(grep -c '"origin=' "$C")" 4 "exactly the four expected repositories"

echo "-- user part (Flatpak)"
mkdir -p "$SB/bin" "$SB/home"
printf '#!/bin/sh\nexit 0\n' > "$SB/bin/flatpak"; chmod +x "$SB/bin/flatpak"
XDG_CONFIG_HOME="$SB/home" PATH="$SB/bin:$PATH" bash desktop/auto-updates/install.sh > "$SB/out" 2>&1
assert_file "$SB/home/systemd/user/easylinux-flatpak-update.timer" "daily timer is written"
assert_contains "$SB/home/systemd/user/easylinux-flatpak-update.service" "flatpak update --user --noninteractive -y" "service updates the user's Flatpaks"
XDG_CONFIG_HOME="$SB/home" PATH="$SB/bin:$PATH" bash desktop/auto-updates/install.sh --undo > "$SB/out" 2>&1
assert_no_file "$SB/home/systemd/user/easylinux-flatpak-update.timer" "--undo removes the timer"
PATH="/usr/bin:/bin" ; EMPTY="$SB/empty"; mkdir -p "$EMPTY"
env PATH="$EMPTY" /bin/bash desktop/auto-updates/install.sh > "$SB/out" 2>&1
assert_contains "$SB/out" "[skip] flatpak not installed" "no Flatpak: skipped"

finish
