#!/usr/bin/env bash
# Per-user systemd units: written where systemd reads them, with the settings folder of the Easyset session.
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
sandbox
cd "$TEST_ROOT"

mkdir -p "$SB/themes/Yaru/gtk-3.0" "$SB/themes/Yaru/xfwm4"
for c in xfconf-query gsettings flatpak; do printf '#!/bin/sh\nexit 0\n' > "$SB/bin/$c"; chmod +x "$SB/bin/$c"; done
export PATH="$SB/bin:$PATH" EASYLINUX_THEMES_DIR="$SB/themes" EASYLINUX_ICONS_DIR="$SB/icons"
READ="$HOME/.config/systemd/user" PROFILE="$HOME/.easyset"
COND="ConditionEnvironment=EASYSET_SESSION=1"

echo "-- installed from the Easyset session"
mkdir -p "$PROFILE/config/systemd/user"
touch "$PROFILE/config/systemd/user/easylinux-theme.timer" "$PROFILE/config/systemd/user/mine.timer"
in_easyset() { XDG_CONFIG_HOME="$PROFILE/config" XDG_CACHE_HOME="$PROFILE/cache" XDG_STATE_HOME="$PROFILE/state" bash "$@" >/dev/null 2>&1; }
in_easyset desktop/theme/install.sh
for u in theme.timer enforce.timer; do assert_file "$READ/easylinux-$u" "easylinux-$u is where systemd reads it"; done
for u in theme enforce panel-guard; do
    assert_contains "$READ/easylinux-$u.service" "Environment=\"XDG_CONFIG_HOME=$PROFILE/config\"" "$u uses the profile's settings"
    assert_contains "$READ/easylinux-$u.service" "$COND" "$u leaves the plain Xfce session alone"
done
assert_no_file "$PROFILE/config/systemd/user/easylinux-theme.timer" "the unused copy in the profile is removed"
assert_file "$PROFILE/config/systemd/user/mine.timer" "other files there stay"
if command -v systemd-analyze >/dev/null 2>&1; then
    out="$(systemd-analyze verify --user "$READ"/easylinux-*.service "$READ"/easylinux-*.timer 2>&1 | grep -i "$READ.*\(unknown\|invalid\|failed to parse\)" || true)"
    assert_eq "$out" "" "systemd accepts the units"
fi
in_easyset desktop/auto-updates/install.sh
assert_file "$READ/easylinux-flatpak-update.timer" "the Flatpak timer too"
in_easyset desktop/theme/uninstall.sh
assert_no_file "$READ/easylinux-theme.timer" "uninstall finds them there"

echo "-- installed from a plain Xfce session"
bash desktop/theme/install.sh >/dev/null 2>&1
assert_file "$READ/easylinux-theme.timer" "same folder"
assert_lacks "$READ/easylinux-theme.service" "Environment" "no profile, no condition"

echo "-- reloaded programs keep their options and the profile"
printf '#!/bin/sh\nfor a; do echo "$a"; done > "%s/started"\n' "$SB" > "$SB/bin/systemd-run"
printf '#!/bin/sh\n[ "$*" != "${*%%nm-applet}" ] && echo %s || exit 1\n' '$FAKE_PID' > "$SB/bin/pgrep"
printf '#!/bin/sh\nexit 0\n' > "$SB/bin/pkill"
chmod +x "$SB"/bin/*
eval "$(sed -n '/^start_detached()/,/^}/p;/^reload_icon_users()/,/^}/p' desktop/theme/easylinux-theme)"
bash -c 'exec -a nm-applet sleep 30' & FAKE_PID=$!; export FAKE_PID
for _ in 1 2 3 4 5 6 7 8 9 10; do grep -q nm-applet "/proc/$FAKE_PID/cmdline" && break; sleep 0.1; done
( unset ES_TEST ES_NO_RESTART; export XDG_CONFIG_HOME="$PROFILE/my config"; reload_icon_users )
kill "$FAKE_PID" 2>/dev/null
assert_contains "$SB/started" "--setenv=XDG_CONFIG_HOME=$PROFILE/my config" "the settings folder is passed on"
assert_eq "$(tail -n 2 "$SB/started" | tr '\n' ' ')" "nm-applet 30 " "started again with its options"
finish
