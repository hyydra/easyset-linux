#!/usr/bin/env bash
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
command -v dpkg-deb >/dev/null || { echo "  skip (dpkg-deb not installed)"; exit 0; }
sandbox
cd "$TEST_ROOT" || exit 1
VERSION="$(cat VERSION)"; DEB="dist/easyset_${VERSION}_all.deb"
# a leftover Python cache in the source tree (the other tests create some) must not be packaged
PYC="desktop/theme/__pycache__/package-test-$$.pyc"
trap 'rm -f "$TEST_ROOT/$PYC"; rmdir "$TEST_ROOT/${PYC%/*}" 2>/dev/null; rm -rf "$SB"' EXIT
mkdir -p "${PYC%/*}"; : > "$PYC"
make deb >/dev/null 2>&1
assert_file "$DEB" "make deb builds the package"
dpkg-deb -I "$DEB" > "$SB/info"
assert_contains "$SB/info" "Package: easyset" "package name"
assert_contains "$SB/info" "Version: $VERSION" "package version matches VERSION"
assert_contains "$SB/info" "WARNING: experimental and risky" "risk warning is in the description"
assert_contains "$SB/info" "Recommends: kitty" "kitty is a recommended package"
mkdir -p "$SB/root"; dpkg-deb -x "$DEB" "$SB/root"; dpkg-deb -e "$DEB" "$SB/ctl"
assert_contains "$SB/ctl/conffiles" "/etc/easyset/easyset.conf" "config file is a conffile"
assert_contains "$SB/ctl/conffiles" "/etc/lightdm/lightdm.conf.d/90-easyset.conf" "LightDM default session drop-in is a conffile"
assert_file "$SB/root/usr/bin/easyset" "easylinux command shipped"
assert_file "$SB/root/usr/bin/easyset-session" "easyset session wrapper shipped"
assert_file "$SB/root/usr/share/xsessions/easyset.desktop" "Easyset login session entry shipped"
assert_contains "$SB/root/usr/share/xsessions/easyset.desktop" "Exec=/usr/bin/easyset-session" "session Exec points to easyset-session"
assert_contains "$SB/root/usr/share/xsessions/easyset.desktop" "DesktopNames=XFCE;Easyset" "session sets DesktopNames"
assert_file "$SB/root/etc/lightdm/lightdm.conf.d/90-easyset.conf" "LightDM default session drop-in shipped"
assert_contains "$SB/root/etc/lightdm/lightdm.conf.d/90-easyset.conf" "user-session=easyset" "LightDM default session is easyset"
assert_file "$SB/root/etc/xdg/autostart/easyset-user.desktop" "per-user autostart shipped"
assert_contains "$SB/root/etc/xdg/autostart/easyset-user.desktop" "OnlyShowIn=XFCE;" "per-user autostart is one xfce4-session starts (it only knows the name XFCE)"
assert_eq "$(find "$SB/root" -name __pycache__ -o -name '*.pyc' | wc -l | tr -d ' ')" 0 "no Python cache files shipped"
assert_eq "$(find "$SB/root" -type d ! -perm 755 | wc -l | tr -d ' ')" 0 "all directories are 0755"
assert_eq "$("$SB/root/usr/bin/easyset" --version)" "$VERSION" "installed command runs from the extracted package"
SH="$(command -v dash || command -v sh)"; "$SH" -n "$SB/ctl/postinst"; assert_eq "$?" 0 "postinst syntax"
"$SH" -n "$SB/ctl/prerm"; assert_eq "$?" 0 "prerm syntax"
assert_contains "$SB/ctl/postinst" "auto-update.sh setup" "installing turns automatic updates on"
for f in /usr/share/keyrings/easyset-archive-keyring.gpg /usr/lib/systemd/system/easyset-update.service /usr/lib/systemd/system/easyset-update.timer /usr/share/easyset/desktop/update/auto-update.sh; do
    assert_file "$SB/root$f" "$f shipped"
done
"$SH" -n "$SB/root/usr/bin/easyset-session"; assert_eq "$?" 0 "easyset-session syntax"

echo "-- easyset-session isolates XDG dirs under ~/.easyset and execs startxfce4"
mkdir -p "$SB/bin" "$SB/shome"
printf '#!/bin/sh\necho "$XDG_CONFIG_HOME|$XDG_CACHE_HOME|$XDG_STATE_HOME|$EASYSET_SESSION" > "%s/sess_env"\n' "$SB" > "$SB/bin/startxfce4"
printf '#!/bin/sh\necho "$*" >> "%s/sc"\n' "$SB" > "$SB/bin/systemctl"
chmod +x "$SB/bin/startxfce4" "$SB/bin/systemctl"
HOME="$SB/shome" PATH="$SB/bin:$PATH" "$SB/root/usr/bin/easyset-session"
assert_eq "$(cat "$SB/sess_env")" "$SB/shome/.easyset/config|$SB/shome/.easyset/cache|$SB/shome/.easyset/state|1" "easyset-session exports isolated XDG dirs and marks the session"
assert_contains "$SB/sc" "--user import-environment EASYSET_SESSION" "systemd is told that this is the Easyset session"

echo "-- per-user first-login setup runs once per version"
printf '#!/bin/sh\necho "$@" >> %s/calls\n' "$SB" > "$SB/fake"; chmod +x "$SB/fake"
export EASYLINUX_DELAY=0 EASYLINUX_BIN="$SB/fake" XDG_STATE_HOME="$SB/state" HOME="$SB/home"
export PATH="$SB/bin:$PATH"; : > "$SB/sc"
env -u EASYSET_SESSION "$SB/root/usr/bin/easyset-user-setup"
assert_no_file "$SB/calls" "a plain Xfce session is left alone"
assert_eq "$(cat "$SB/sc")" "--user unset-environment EASYSET_SESSION" "and the easyset units stay idle there"
export EASYSET_SESSION=1
"$SB/root/usr/bin/easyset-user-setup"; "$SB/root/usr/bin/easyset-user-setup"
assert_eq "$(wc -l < "$SB/calls" | tr -d ' ')" 1 "second login does not re-apply"
assert_contains "$SB/calls" "--user" "runs the --user settings"
assert_contains "$SB/sc" "--user start easylinux-panel-guard.service" "the panel guard starts with the session"
echo 0.0.1 > "$SB/state/easylinux/applied"; "$SB/root/usr/bin/easyset-user-setup"
assert_eq "$(wc -l < "$SB/calls" | tr -d ' ')" 2 "the first login after an update applies the new version"
printf '#!/bin/sh\nexit 1\n' > "$SB/fail"; chmod +x "$SB/fail"; rm -rf "$SB/state"
EASYLINUX_BIN="$SB/fail" "$SB/root/usr/bin/easyset-user-setup"
assert_no_file "$SB/state/easylinux/applied" "a failed run is retried at the next login"
finish
