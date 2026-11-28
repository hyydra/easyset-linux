#!/usr/bin/env bash
# easyset --clean-xfce, with a stand-in for xfconf-query.
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
sandbox
cd "$TEST_ROOT" || exit 1
R=desktop/xfce-base/reset-xfce.sh
export HOME="$SB/home" XDG_CONFIG_HOME="$SB/cfg" XDG_CACHE_HOME="$SB/cache" XDG_STATE_HOME="$SB/state" CALLS="$SB/calls"
X="$SB/cfg/xfce4"; XML="$X/xfconf/xfce-perchannel-xml"; ST="$SB/state/easylinux"
mkdir -p "$HOME" "$XML" "$X/panel/launcher-1" "$X/desktop" "$SB/cfg/autostart" "$SB/cache/sessions" "$ST"
for c in displays xfwm4 xsettings; do echo "old $c" > "$XML/$c.xml"; done
echo mine > "$X/panel/launcher-1/a.desktop"; echo icons > "$X/desktop/icons.rc"; echo TerminalEmulator=x > "$X/helpers.rc"
echo session > "$SB/cache/sessions/xfce4-session-host:0"; echo 0.4.0 > "$ST/applied"; echo conf > "$ST/other"
printf '[Desktop Entry]\nExec=plank\n' > "$SB/cfg/autostart/plank.desktop"
printf '[Desktop Entry]\nExec=/x/touchpad-setup.sh\n' > "$SB/cfg/autostart/touchpad.desktop"
cat > "$SB/bin/xfconf-query" <<'STUB'
#!/bin/sh
echo "$*" >> "$CALLS"
case "$*" in
    -l) [ -n "${NO_LIST:-}" ] || printf 'Channels:\n  displays\n  keyboards\n  pointers\n  xfwm4\n  xfce4-panel\n  xsettings\n' ;;
    "-c xsettings -l") printf '/Gdk/WindowScalingFactor\n/Net/ThemeName\n/Xft/DPI\n' ;;
    *"-c xfwm4"*) exit "${XFWM_RC:-0}" ;;
esac
STUB
chmod +x "$SB/bin/xfconf-query"; export PATH="$SB/bin:$PATH"; : > "$CALLS"

echo "-- nothing happens without consent"
bash "$R" < /dev/null >/dev/null 2>&1; assert_eq "$?" 1 "refuses when it cannot ask"
bash "$R" --bogus >/dev/null 2>&1; assert_eq "$?" 1 "unknown option refused"
NO_LIST=1 bash "$R" --yes >/dev/null 2>&1; assert_eq "$?" 1 "stops if settings cannot be listed"
bash "$R" --undo >/dev/null 2>&1; assert_eq "$?" 1 "undo without a backup is refused"
assert_lacks "$CALLS" " -r" "nothing was reset"
assert_file "$X/panel/launcher-1/a.desktop" "files untouched"
for f in packaging/debian/postinst packaging/easyset-user-setup; do assert_lacks "$f" "clean-xfce" "never automatic: $f"; done
awk '/^apply_user\(\)|^apply_system\(\)|^install_all\(\)/{p=1} p{print} /^}/{p=0}' install.sh > "$SB/auto"
assert_lacks "$SB/auto" "reset-xfce" "not part of --user, --system or --all"

echo "-- reset"
bash install.sh --clean-xfce --yes > "$SB/out" 2>&1; assert_eq "$?" 0 "reset succeeds through install.sh"
B="$(find "$ST/xfce-reset" -mindepth 1 -maxdepth 1 -type d)"
assert_file "$B/complete" "backup is complete"
assert_contains "$B/xfce4/panel/launcher-1/a.desktop" mine "panel launchers are in the backup"
assert_contains "$CALLS" "-c xfwm4 -p / -r -R" "window manager settings reset"
assert_contains "$CALLS" "-c xfce4-panel -p / -r -R" "panel settings reset"
assert_contains "$CALLS" "-c xsettings -p /Net/ThemeName -r" "theme reset"
for c in displays keyboards pointers; do assert_lacks "$CALLS" "-c $c -p" "$c kept"; done
for p in /Gdk/WindowScalingFactor /Xft/DPI; do assert_lacks "$CALLS" "$p -r" "$p kept"; done
assert_lacks "$CALLS" "-c xsettings -p / " "xsettings is never reset as a whole"
assert_no_file "$X/panel" "panel files removed"
assert_no_file "$X/helpers.rc" "default apps reset"
assert_no_file "$SB/cache/sessions/xfce4-session-host:0" "saved session removed"
assert_no_file "$SB/cfg/autostart/plank.desktop" "dock no longer starts"
assert_file "$SB/cfg/autostart/touchpad.desktop" "other autostart entries kept"
assert_no_file "$ST/applied" "user settings will be applied again"
assert_file "$ST/other" "unrelated state kept"

echo "-- undo"
echo new > "$XML/xfwm4.xml"; echo new > "$XML/extra.xml"; echo newer > "$XML/displays.xml"; mkdir -p "$X/panel"; echo new > "$X/panel/new"
bash install.sh --clean-xfce --undo > "$SB/out" 2>&1; assert_eq "$?" 0 "undo succeeds"
assert_eq "$(cat "$XML/xfwm4.xml")" "old xfwm4" "settings restored"
assert_no_file "$XML/extra.xml" "settings added later removed"
assert_eq "$(cat "$XML/displays.xml")" newer "current display settings kept"
assert_contains "$X/panel/launcher-1/a.desktop" mine "launchers restored"
assert_no_file "$X/panel/new" "new panel files removed"
assert_file "$X/helpers.rc" "default apps restored"
assert_file "$SB/cfg/autostart/plank.desktop" "dock restored"
assert_file "$SB/cache/sessions/xfce4-session-host:0" "saved session restored"
assert_file "$ST/applied" "module state restored"
mkdir "$SB/partial"; bash "$R" --undo "$SB/partial" >/dev/null 2>&1; assert_eq "$?" 1 "incomplete backup refused"

echo "-- a failed reset is reported"
sleep 1; XFWM_RC=1 bash "$R" --yes > "$SB/out" 2>&1; assert_eq "$?" 1 "exits with an error"
assert_contains "$SB/out" "--undo" "says how to go back"
finish
