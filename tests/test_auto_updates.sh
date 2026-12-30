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

echo "-- distribution archive only"
D="$SB/etc/apt/apt.conf.d/51easylinux-distro-updates"
export ES_MINT_STATE="$SB/mint"; mkdir -p "$SB/mint" "$SB/etc/easyset"
printf 'ID=linuxmint\nID_LIKE="ubuntu debian"\nVERSION_ID="22.1"\n' > "$SB/etc/os-release"
distro() { bash desktop/auto-updates/setup-system.sh --distro > "$SB/out" 2>&1; }
distro; assert_no_file "$D" "nothing to add when all repositories are on already"
rm "$C"; touch "$SB/mint/mintupdate-automatic-upgrades-enabled"; distro
assert_no_file "$D" "Mint's own automatic updates are left to do it"
rm "$SB/mint/mintupdate-automatic-upgrades-enabled"; echo AUTO_OS_UPDATES=0 > "$SB/etc/easyset/easyset.conf"; distro
assert_no_file "$D" "AUTO_OS_UPDATES=0 turns it off"
rm "$SB/etc/easyset/easyset.conf"; distro
assert_contains "$D" '"origin=Ubuntu,suite=resolute-security";' "the distribution's archive is allowed"
assert_eq "$(grep -c '"origin=' "$D")" 2 "third-party repositories are not"
assert_contains "$D" 'Automatic-Reboot "false"' "no automatic reboot here either"
rm "$D"; printf 'ID=other\n' > "$SB/etc/os-release"; distro
assert_eq "$?" 0 "an unknown distribution is no error"; assert_no_file "$D" "and gets no file"

echo "-- quiet updates"
X="$SB/xdg"; mkdir -p "$X" "$SB/gsbin"; touch "$X/update-notifier.desktop" "$X/mintupdate.desktop"
printf '#!/bin/sh\necho "$*" >> "%s/gs"\n' "$SB" > "$SB/gsbin/gsettings"; chmod +x "$SB/gsbin/gsettings"
A="$HOME/.easyset/config/autostart"
quiet() { ES_XDG_AUTOSTART="$X" XDG_CONFIG_HOME="$HOME/.easyset/config" PATH="$SB/gsbin:$PATH" bash desktop/auto-updates/quiet-updates.sh "$@" > "$SB/out" 2>&1; }
quiet; assert_eq "$?" 0 "runs"
assert_contains "$A/update-notifier.desktop" "Hidden=true" "Update Manager no longer opens by itself"
assert_eq "$(readlink "$HOME/.easyset/config/dconf")" "$HOME/.config/dconf" "a session of an older version gets its settings link"
assert_contains "$SB/gs" "set com.linuxmint.updates hide-systray true" "Mint's icon shows only when needed"
assert_contains "$SB/gs" "set com.linuxmint.updates tracker-disable-notifications true" "without popups"
assert_no_file "$A/easylinux-update-tray.desktop" "no second icon on Mint"
quiet --undo; assert_no_file "$A/update-notifier.desktop" "undo lets it start again"
echo "Hidden=false" > "$A/update-notifier.desktop"; quiet; quiet --undo
assert_contains "$A/update-notifier.desktop" "Hidden=false" "the user's own file is kept"
if python3 -c "import gi; gi.require_version('Gtk','3.0'); from gi.repository import Gtk" 2>/dev/null; then
    rm "$X/mintupdate.desktop"; quiet
    assert_file "$A/easylinux-update-tray.desktop" "elsewhere the easyset tray icon starts at login"
    quiet --undo; assert_no_file "$A/easylinux-update-tray.desktop" "undo removes it"
fi
T=desktop/auto-updates/easylinux-update-tray
apt() { printf '#!/bin/sh\nprintf "%s"\n' "$1" > "$SB/gsbin/apt-get"; chmod +x "$SB/gsbin/apt-get"; EASYLINUX_REBOOT_FILE="$SB/reboot" PATH="$SB/gsbin:$PATH" python3 "$T" --status; }
assert_eq "$(apt '')" "nothing to do" "no updates: no icon"
assert_eq "$(apt 'Inst a [1] (2)\\nInst b [1] (2)\\nConf a\\n')" "2 updates available" "updates are counted"
touch "$SB/reboot"; assert_eq "$(apt '')" "Restart the computer to finish the updates" "a waiting restart is shown"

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
