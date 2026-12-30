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

echo "-- a switch that may not restart anything is finished by the timer"
cat > "$SB/bin/xfconf-query" <<'EOF'
#!/bin/sh
# keeps values in files, like the real one: -c channel -p property [-s value | -r] | -l
while [ $# -gt 0 ]; do case "$1" in -c) c=$2; shift ;; -p) p=$2; shift ;; -s) v=$2; set_=1; shift ;; -t) shift ;; -r) r=1 ;; -l) l=1 ;; esac; shift; done
d="$XFDB/$c"; mkdir -p "$d"
if [ "${l:-}" = 1 ]; then ls "$d" | tr '~' '/'; exit 0; fi
f="$d/$(echo "$p" | tr '/' '~')"
if [ "${r:-}" = 1 ]; then rm -f "$f"; echo "$p reset" >> "$XFDB/log"
elif [ "${set_:-}" = 1 ]; then echo "$v" > "$f"; echo "$p $v" >> "$XFDB/log"
else cat "$f" 2>/dev/null; fi
EOF
bash -c 'exec -a xfce4-panel sleep 60' & PANEL=$!; export PANEL
sleep 1.1   # ps gives the panel's age in whole seconds: the mark must not fall in the same one
printf '#!/bin/sh\ncase "$*" in *"-x xfce4-panel"*) echo "$PANEL" ;; *libsystray*) echo 77 ;; *) exit 1 ;; esac\n' > "$SB/bin/pgrep"
printf '#!/bin/sh\necho "$*" >> "%s/panel-calls"\n' "$SB" > "$SB/bin/xfce4-panel"
chmod +x "$SB"/bin/*
export XFDB="$SB/xfdb" XDG_STATE_HOME="$SB/st"; MARK="$XDG_STATE_HOME/easylinux/icon-reload-pending"
theme() { env -u ES_TEST EASYLINUX_NOW=12:00 "$@"; }
SW="$TEST_ROOT/desktop/theme/easylinux-theme"
xfconf-query -c xsettings -p /Net/ThemeName -s Yaru-dark
theme ES_NO_RESTART=1 sh "$SW" --timer
assert_eq "$(xfconf-query -c xsettings -p /Net/ThemeName | grep -c dark)" 0 "the drift guard switched the theme"
assert_file "$MARK" "and left a mark for the icons"
assert_no_file "$SB/panel-calls" "without restarting the panel"
theme sh "$SW" --timer
assert_contains "$SB/panel-calls" "-r" "the timer restarts the panel"
assert_no_file "$MARK" "once"
assert_contains "$SB/started" "--redraw-tray" "and has the tray redrawn"
theme ES_NO_RESTART=1 sh "$SW" refresh
assert_no_file "$MARK" "re-applying the same look leaves no mark"
rm -f "$SB/panel-calls"; mkdir -p "${MARK%/*}"; touch -d '1 hour ago' "$MARK"
theme sh "$SW" --timer
assert_no_file "$SB/panel-calls" "a mark from before the login restarts nothing"
assert_no_file "$MARK" "and is dropped"
kill "$PANEL" 2>/dev/null

echo "-- old-style tray icons are drawn again by a short size change"
xfconf-query -c xfce4-panel -p /plugins/plugin-6 -s systray; xfconf-query -c xfce4-panel -p /plugins/plugin-6/icon-size -s 22
xfconf-query -c xfce4-panel -p /plugins/plugin-7 -s systray; xfconf-query -c xfce4-panel -p /plugins/plugin-8 -s clock
: > "$XFDB/log"
ES_TRAY_DELAY=0 ES_TRAY_PAUSE=0 sh "$SW" --redraw-tray 5
assert_eq "$(tr '\n' ' ' < "$XFDB/log")" "/plugins/plugin-6/icon-size 16 /plugins/plugin-6/icon-size 22 /plugins/plugin-7/icon-size 16 /plugins/plugin-7/icon-size reset " "the size the user had comes back, set or not"
finish
