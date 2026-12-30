#!/usr/bin/env bash
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
sandbox
cd "$TEST_ROOT" || exit 1

echo "-- windows-clipboard module"
export XDG_CONFIG_HOME="$SB/cfg"; mkdir -p "$SB/cfg/xfce4" "$SB/cfg/kitty"
printf 'font_size 12\n' > "$SB/cfg/kitty/kitty.conf"
printf 'TerminalEmulator=xfce4-terminal\nWebBrowser=firefox\n' > "$SB/cfg/xfce4/helpers.rc"
printf '#!/bin/sh\n' > "$SB/bin/kitty"; chmod +x "$SB/bin/kitty"
mkdir -p "$SB/sysapps"; printf '[Desktop Entry]\nName=Terminal\nExec=xfce4-terminal\nNoDisplay=false\n' > "$SB/sysapps/xfce4-terminal.desktop"
export EASYLINUX_SYS_APPS="$SB/sysapps" XDG_DATA_HOME="$SB/data"
PATH="$SB/bin:$PATH" bash desktop/windows-clipboard/install.sh >/dev/null 2>&1
PATH="$SB/bin:$PATH" bash desktop/windows-clipboard/install.sh >/dev/null 2>&1
assert_contains "$SB/data/applications/xfce4-terminal.desktop" "NoDisplay=true" "other terminals are hidden from the menu"
assert_eq "$(grep -c '^NoDisplay=' "$SB/data/applications/xfce4-terminal.desktop")" 1 "single NoDisplay line"
assert_contains "$SB/cfg/kitty/easylinux.conf" "map ctrl+c copy_and_clear_or_interrupt" "Ctrl+C = copy or interrupt"
assert_contains "$SB/cfg/kitty/easylinux.conf" "map ctrl+v paste_from_clipboard" "Ctrl+V = paste"
assert_eq "$(grep -c '^include easylinux.conf$' "$SB/cfg/kitty/kitty.conf")" 1 "include line added once (idempotent)"
assert_contains "$SB/cfg/xfce4/helpers.rc" "TerminalEmulator=kitty" "default terminal switched to kitty"
bash desktop/windows-clipboard/uninstall.sh >/dev/null 2>&1
assert_no_file "$SB/data/applications/xfce4-terminal.desktop" "uninstall lists the other terminals again"
assert_contains "$SB/cfg/xfce4/helpers.rc" "TerminalEmulator=xfce4-terminal" "uninstall restores the old terminal"
assert_lacks "$SB/cfg/kitty/kitty.conf" "easylinux" "uninstall removes the include"
assert_contains "$SB/cfg/kitty/kitty.conf" "font_size 12" "user's own kitty settings kept"
unset EASYLINUX_SYS_APPS XDG_DATA_HOME

echo "-- windows-clipboard: VS Code-family integrated terminal"
rm -rf "$SB/cfg"; mkdir -p "$SB/cfg/xfce4" "$SB/cfg/Code - Insiders/User" "$SB/cfg/VSCodium"
KB="$SB/cfg/Code - Insiders/User/keybindings.json"
printf '// my bindings\n[\n    // save all\n    { "key": "ctrl+alt+s", "command": "workbench.action.files.saveAll" },\n]\n' > "$KB"
PATH="$SB/bin:$PATH" bash desktop/windows-clipboard/install.sh >/dev/null 2>&1
PATH="$SB/bin:$PATH" bash desktop/windows-clipboard/install.sh >/dev/null 2>&1
assert_contains "$KB" "workbench.action.terminal.copySelection" "Insiders: Ctrl+C copies in the terminal"
assert_contains "$KB" "terminalTextSelected" "Insiders: Ctrl+C copies only with a selection (else interrupt)"
assert_contains "$KB" "workbench.action.terminal.paste" "Insiders: Ctrl+V pastes in the terminal"
assert_eq "$(grep -c 'clipboard in the terminal (begin)' "$KB")" 1 "block added once (idempotent)"
assert_contains "$KB" "// save all" "user's comments kept"
assert_contains "$KB" "workbench.action.files.saveAll" "user's own bindings kept"
assert_file "$KB.easylinux-bak" "backup of the user's keybindings saved"
assert_file "$SB/cfg/VSCodium/User/keybindings.json" "VSCodium: keybindings created"
assert_no_file "$SB/cfg/Code/User/keybindings.json" "editors that are not installed are left alone"
python3 - "$KB" "$SB/cfg/VSCodium/User/keybindings.json" > "$SB/out" 2>&1 <<'PY'
import importlib.util, json, sys
spec = importlib.util.spec_from_file_location("v", "desktop/windows-clipboard/vscode-terminal.py")
v = importlib.util.module_from_spec(spec); spec.loader.exec_module(v)
for p in sys.argv[1:]:
    print(len(json.loads(v.strip_jsonc(open(p).read()))))
PY
assert_eq "$(tr '\n' ' ' < "$SB/out")" "3 2 " "both files stay valid JSONC with the right number of bindings"
printf '[ { "key": broken' > "$SB/cfg/VSCodium/User/keybindings.json"
PATH="$SB/bin:$PATH" bash desktop/windows-clipboard/install.sh >/dev/null 2>&1
assert_eq "$(cat "$SB/cfg/VSCodium/User/keybindings.json")" '[ { "key": broken' "a broken keybindings.json is left untouched"
bash desktop/windows-clipboard/uninstall.sh >/dev/null 2>&1
assert_lacks "$KB" "easylinux" "uninstall removes the block"
assert_contains "$KB" "workbench.action.files.saveAll" "uninstall keeps the user's bindings"

echo "-- missing kitty without package install: default terminal untouched"
rm -rf "$SB/cfg"; mkdir -p "$SB/cfg/xfce4" "$SB/min"; printf 'TerminalEmulator=xfce4-terminal\n' > "$SB/cfg/xfce4/helpers.rc"
# a PATH that has the basic tools but certainly no kitty, whatever is installed on this machine
for c in bash mkdir install touch grep sed cp dirname cat rm mv; do ln -sf "$(command -v "$c")" "$SB/min/$c"; done
EASYLINUX_NO_PKG=1 PATH="$SB/min" bash desktop/windows-clipboard/install.sh >/dev/null 2>&1
assert_eq "$?" 1 "install reports failure when kitty is missing"
assert_contains "$SB/cfg/xfce4/helpers.rc" "TerminalEmulator=xfce4-terminal" "terminal not switched"
assert_file "$SB/cfg/kitty/easylinux.conf" "config is still written, ready for later"

echo "-- windows-update module"
W_BIN="$SB/wbin"; W_DESK="$SB/wdesk"; W_SYS="$SB/wsys"
mkdir -p "$W_BIN"; touch "$W_BIN/windows-update-listener.py"
EASYLINUX_TEST=1 EASYLINUX_BIN_DIR="$W_BIN" EASYLINUX_DESKTOP_DIR="$W_DESK" EASYLINUX_SYSTEMD_USER_DIR="$W_SYS" bash desktop/windows-update/install.sh >/dev/null 2>&1
assert_file "$W_BIN/windows-update-gui.py" "gui binary installed"
assert_file "$W_BIN/windows_update_core.py" "update logic installed"
assert_no_file "$W_BIN/windows-update-listener.py" "the old listener, which opened the window, is removed"
assert_file "$W_BIN/windows-update-agent.sh" "agent binary installed"
assert_file "$W_DESK/windows-update.desktop" "desktop entry installed"
assert_contains "$W_DESK/windows-update.desktop" "Icon=easylinux-update" "desktop entry uses our own update icon"
assert_file "$W_SYS/windows-update-agent.service" "systemd user service installed"
EASYLINUX_TEST=1 EASYLINUX_BIN_DIR="$W_BIN" EASYLINUX_DESKTOP_DIR="$W_DESK" EASYLINUX_SYSTEMD_USER_DIR="$W_SYS" bash desktop/windows-update/uninstall.sh >/dev/null 2>&1
assert_no_file "$W_BIN/windows-update-gui.py" "uninstall removes gui"
assert_no_file "$W_BIN/windows_update_core.py" "uninstall removes update logic"
assert_no_file "$W_DESK/windows-update.desktop" "uninstall removes desktop entry"
assert_no_file "$W_SYS/windows-update-agent.service" "uninstall removes systemd service"

echo "-- install.sh dispatch"
assert_eq "$(bash install.sh --version)" "$(cat VERSION)" "--version prints VERSION"
bash install.sh --bogus >"$SB/out" 2>&1; assert_eq "$?" 1 "unknown option exits 1"
assert_contains "$SB/out" "Usage:" "usage is printed"
if [ "$(id -u)" -eq 0 ]; then echo "  skip --system dispatch (running as root would execute for real)"; else
    printf '#!/bin/sh\necho "WOULD-RUN $@"\n' > "$SB/bin/sudo"; chmod +x "$SB/bin/sudo"
    echo "ThinkPad X280" > "$SB/dmi"
    EASYLINUX_DMI_FILE="$SB/dmi" PATH="$SB/bin:$PATH" bash install.sh --system > "$SB/out" 2>&1
    assert_contains "$SB/out" "harden-boot.sh" "--system hardens the boot everywhere"
    assert_contains "$SB/out" "fix-system-errors.sh" "--system applies ThinkPad fixes on an X280"
    assert_contains "$SB/out" "setup-touchpad-split.sh" "--system applies the touchpad split on an X280"
    assert_contains "$SB/out" "setup-fingerprint-resume.sh" "--system fixes the fingerprint reader on an X280"
    assert_contains "$SB/out" "Thunderbolt firmware" "--system checks the Thunderbolt firmware on an X280"
    echo "ThinkPad T14" > "$SB/dmi"
    EASYLINUX_DMI_FILE="$SB/dmi" PATH="$SB/bin:$PATH" bash install.sh --system > "$SB/out" 2>&1
    assert_contains "$SB/out" "harden-boot.sh" "other laptop: boot hardening still applied"
    assert_lacks "$SB/out" "fix-system-errors.sh" "other laptop: hardware fixes skipped"
fi

echo "-- graphical admin prompt: --as-root only runs shipped scripts"
mkdir -p "$SB/rd/sub" "$SB/rd/hardware/generic" "$SB/rd/safety"; cp safety/as-root.sh "$SB/rd/safety/"; cp install.sh VERSION "$SB/rd/"; cp hardware/generic/profile.sh "$SB/rd/hardware/generic/"; cp hardware/profiles.tsv "$SB/rd/hardware/"; printf '#!/bin/sh\necho "RAN $*"\n' > "$SB/rd/sub/ok.sh"; printf 'x\n' > "$SB/rd/plain.txt"
ar() { ES_TEST=1 bash "$SB/rd/install.sh" --as-root "$@" > "$SB/out" 2>&1; }
ar sub/ok.sh a b; assert_contains "$SB/out" "RAN a b" "a shipped script runs, with its arguments"
ar ../etc/passwd.sh; assert_contains "$SB/out" "Refusing" "path traversal is refused"
ar /bin/true.sh;     assert_contains "$SB/out" "Refusing" "absolute paths are refused"
ar plain.txt;        assert_contains "$SB/out" "Refusing" "non-script files are refused"
ar sub/missing.sh;   assert_contains "$SB/out" "Refusing" "unknown scripts are refused"
if [ "$(id -u)" -eq 0 ]; then
    echo "  skip a normal user cannot call --as-root directly (the tests run as root here)"
else
    env -u ES_TEST bash install.sh --as-root sub/ok.sh > "$SB/out" 2>&1; assert_contains "$SB/out" "pkexec (root) only" "a normal user cannot call --as-root directly"
fi
sed 's|@PREFIX@|/usr|' packaging/org.easyset.policy.in > "$SB/policy"
assert_contains "$SB/policy" 'org.freedesktop.policykit.exec.path">/usr/bin/easyset<' "polkit action is bound to the easyset command"
assert_contains "$SB/policy" "<allow_active>auth_admin_keep</allow_active>" "an administrator password is required (remembered briefly)"
assert_lacks "$SB/policy" "yes</allow" "no action is granted without authentication"

echo "-- set-scroll-direction"
S=hardware/thinkpad-x280/set-scroll-direction.sh
bash "$S" bogus >/dev/null 2>&1; assert_eq "$?" 1 "invalid direction rejected"
cp hardware/thinkpad-x280/70-synaptics.conf "$SB/syn.conf"
EASYLINUX_SCROLL_CONFS="$SB/syn.conf" bash "$S" --persist-only traditional >/dev/null 2>&1
assert_contains "$SB/syn.conf" 'Option "VertScrollDelta" "111"' "traditional = positive delta"
assert_contains "$SB/syn.conf" 'Option "HorizScrollDelta" "111"' "traditional also horizontal"
EASYLINUX_SCROLL_CONFS="$SB/syn.conf" bash "$S" --persist-only natural >/dev/null 2>&1
assert_contains "$SB/syn.conf" 'Option "VertScrollDelta" "-111"' "natural = negative delta"
assert_file "$SB/bk" "scroll change was snapshotted first"

echo "-- safety lib survives set -euo pipefail (ls of missing kernel globs must not abort)"
bash -c 'set -euo pipefail; source safety/lib.sh; es_begin pf; es_arm' >/dev/null 2>&1
assert_eq "$?" 0 "es_arm completes under pipefail"

echo "-- touchpad split is computed from the pad's real range"
S=hardware/thinkpad-x280/setup-touchpad-split.sh
mkdir -p "$SB/xorg"
EASYLINUX_NO_PKG=1 EASYLINUX_XORG_DIR="$SB/xorg" EASYLINUX_TOUCHPAD_X_RANGE="1266 5676" bash "$S" >/dev/null 2>&1
assert_contains "$SB/xorg/70-synaptics.conf" 'Option "SoftButtonAreas" "3471 0 0 0 0 0 0 0"' "PS/2 range 1266..5676 -> split 3471"
assert_contains "$SB/xorg/99-synaptics-custom.conf" 'Option "SoftButtonAreas" "3471 ' "second config gets the same split"
EASYLINUX_NO_PKG=1 EASYLINUX_XORG_DIR="$SB/xorg" EASYLINUX_TOUCHPAD_X_RANGE="0 1936" bash "$S" >/dev/null 2>&1
assert_contains "$SB/xorg/70-synaptics.conf" 'Option "SoftButtonAreas" "968 0 0 0 0 0 0 0"' "SMBus range 0..1936 -> split 968"
assert_contains "$SB/xorg/70-synaptics.conf" 'Option "VertScrollDelta" "-111"' "scroll settings kept"

echo "-- kbd-backlight helper"
K=desktop/kbd-backlight/easylinux-kbd-backlight
cat > "$SB/bin/busctl" <<'STUB'
#!/bin/sh
case "$*" in
    *GetMaxBrightness*) echo "i 2" ;;
    *GetBrightness*)    echo "i $(cat "$KBD_STATE")" ;;
    *SetBrightness*)    for last; do :; done; echo "$last" > "$KBD_STATE" ;;
esac
STUB
chmod +x "$SB/bin/busctl"; export KBD_STATE="$SB/kbd"
kbd() { PATH="$SB/bin:$PATH" sh "$K" "$1"; cat "$KBD_STATE"; }
echo 0 > "$KBD_STATE"
assert_eq "$(kbd cycle)" 1 "cycle: off -> dim"
assert_eq "$(kbd cycle)" 2 "cycle: dim -> bright"
assert_eq "$(kbd cycle)" 0 "cycle: bright -> off"
assert_eq "$(kbd up; kbd up)" "1
2" "up steps through the levels"
assert_eq "$(kbd up)" 2 "up stops at the maximum"
assert_eq "$(kbd off)" 0 "off"
assert_eq "$(kbd down)" 0 "down stops at 0"

echo "-- kbd-backlight at boot and wake-up"
mkdir -p "$SB/etcb" "$SB/sbinb"
EASYLINUX_ETC="$SB/etcb" EASYLINUX_SBIN="$SB/sbinb" bash desktop/kbd-backlight/setup-boot.sh >/dev/null 2>&1
assert_file "$SB/sbinb/easylinux-kbd-backlight-max" "helper installed"
assert_contains "$SB/etcb/systemd/system/easylinux-kbd-backlight.service" "ExecStart=$SB/sbinb/easylinux-kbd-backlight-max" "boot service runs the helper"
assert_contains "$SB/etcb/systemd/system/easylinux-kbd-backlight.service" "WantedBy=multi-user.target" "boot service is enabled for normal boots (after systemd-backlight)"
assert_no_file "$SB/etcb/udev/rules.d/90-easylinux-kbd-backlight.rules" "old udev rule is not used on systemd"
assert_contains "$SB/etcb/systemd/system/easylinux-kbd-backlight-resume.service" "WantedBy=suspend.target" "resume service is tied to suspend.target"
assert_contains "$SB/etcb/systemd/system/easylinux-kbd-backlight-resume.service" "sleep 1; $SB/sbinb/easylinux-kbd-backlight-max" "resume service waits, then calls the helper"
assert_no_file "$SB/etcb/systemd/system-sleep/easylinux-kbd-backlight" "no sleep hook on systemd (the resume service replaces it)"
mkdir -p "$SB/led"; echo 2 > "$SB/led/max_brightness"; echo 0 > "$SB/led/brightness"
sed "s|/sys/class/leds/\*kbd_backlight|$SB/led|" "$SB/sbinb/easylinux-kbd-backlight-max" > "$SB/helper-test"
sh "$SB/helper-test"; assert_eq "$(cat "$SB/led/brightness")" 2 "helper sets the LED to max_brightness"

echo "-- suspend keys"
printf '#!/bin/sh\necho "$@" >> %s/xfconf\n' "$SB" > "$SB/bin/xfconf-query"; chmod +x "$SB/bin/xfconf-query"
PATH="$SB/bin:$PATH" bash desktop/suspend-keys/install.sh >/dev/null 2>&1
assert_contains "$SB/xfconf" "/xfce4-power-manager/logind-handle-suspend-key -n -t bool -s true" "xfpm leaves the suspend key to logind"
assert_contains "$SB/xfconf" "/xfce4-power-manager/logind-handle-power-key -n -t bool -s true" "xfpm leaves the power key to logind"
assert_contains "$SB/xfconf" "/xfce4-power-manager/power-button-action -n -t uint -s 0" "xfpm's own power-button action is off (no second handler)"
EASYLINUX_LOGIND_DROPIN="$SB/logind.conf" bash desktop/suspend-keys/setup-system.sh >/dev/null 2>&1
assert_contains "$SB/logind.conf" "HandlePowerKey=suspend" "logind: power button suspends"
assert_contains "$SB/logind.conf" "HandleSuspendKey=suspend" "logind: suspend key suspends"

echo "-- Thunderbolt firmware check"
C=hardware/thinkpad-x280/check-thunderbolt-firmware.sh
mkdir -p "$SB/tbt"; echo "ThinkPad X280" > "$SB/dmi-x280"; echo "ThinkPad T14" > "$SB/dmi-t14"
tbt() { EASYLINUX_DMI_FILE="$SB/$1" EASYLINUX_TBT_SYSFS="$SB/tbt" PATH="$SB/bin:$PATH" bash "$C" ${2:-} > "$SB/out" 2>&1; }
echo "14.0" > "$SB/tbt/nvm_version"; tbt dmi-x280
assert_eq "$?" 0 "an outdated firmware is a warning, not a failure"
assert_contains "$SB/out" "NVM 14.0 is OLDER than 20" "NVM 14.0 is reported as affected"
assert_contains "$SB/out" "easylinux --tbt-update" "the fix command is shown"
printf '#!/bin/sh\necho "$@" >> %s/notified\n' "$SB" > "$SB/bin/notify-send"; chmod +x "$SB/bin/notify-send"
tbt dmi-x280 --notify
assert_contains "$SB/notified" "Thunderbolt firmware is outdated" "--notify shows a desktop notification"
assert_lacks "$SB/notified" "--action" "no button where notify-send does not support one"
printf '#!/bin/sh\n[ "$1" = --help ] && { echo "  -A, --action=[NAME=]Text"; exit 0; }\necho "$@" >> %s/notified\n' "$SB" > "$SB/bin/notify-send"
rm -f "$SB/notified"; tbt dmi-x280 --notify
for _ in $(seq 50); do [ -s "$SB/notified" ] && break; sleep 0.1; done
assert_contains "$SB/notified" "--action=dismiss=Dismiss" "the notification has a Dismiss button"
echo "20.0" > "$SB/tbt/nvm_version"; rm -f "$SB/notified"; tbt dmi-x280 --notify
assert_contains "$SB/out" "not affected" "NVM 20.0 is fine"
assert_no_file "$SB/notified" "no notification when the firmware is fixed"
echo "14.0" > "$SB/tbt/nvm_version"; tbt dmi-t14
assert_contains "$SB/out" "Not a ThinkPad X280" "other laptops are skipped"
rm -f "$SB/tbt/nvm_version"; tbt dmi-x280
assert_contains "$SB/out" "Thunderbolt controller not visible" "missing controller is skipped, not an error"

echo "-- Yaru theme with light/dark cycle"
mkdir -p "$SB/themes/Yaru/gtk-3.0" "$SB/themes/Yaru/xfwm4" "$SB/themes/Yaru-hdpi/xfwm4" "$SB/themes/Yaru-dark/xfwm4" "$SB/themes/Yaru-dark-hdpi/xfwm4" \
         "$SB/icons/Yaru" "$SB/icons/Yaru-dark" "$SB/xf" "$SB/home"; export XF="$SB/xf"
cat > "$SB/bin/xfconf-query" <<'STUB'
#!/bin/sh
# tiny xfconf: one file per channel+property
c=""; p=""; v=""; mode=get
while [ $# -gt 0 ]; do case "$1" in -c) c="$2"; shift ;; -p) p="$2"; shift ;; -s) v="$2"; mode=set; shift ;; -r) mode=rm ;; esac; shift; done
f="$XF/$c$(echo "$p" | tr / _)"
case $mode in get) [ -f "$f" ] && cat "$f" || exit 1 ;; set) echo "$v" > "$f" ;; rm) rm -f "$f" ;; esac
STUB
cat > "$SB/bin/gsettings" <<'STUB'
#!/bin/sh
f="$XF/gs_$3"; [ "$2" != org.x.apps.portal ] || f="$XF/portal_$3"
case "$1" in set) echo "$4" > "$f" ;; get) [ -f "$f" ] && echo "'$(cat "$f")'" ;; esac
exit 0
STUB
echo prefer-light > "$XF/portal_color-scheme"
chmod +x "$SB/bin/xfconf-query" "$SB/bin/gsettings"
echo Greybird > "$XF/xsettings_Net_ThemeName"; echo Default-xhdpi > "$XF/xfwm4_general_theme"; echo 144 > "$XF/xsettings_Xft_DPI"
th() { EASYLINUX_THEMES_DIR="$SB/themes" EASYLINUX_ICONS_DIR="$SB/icons" HOME="$SB/home" XDG_STATE_HOME="$SB/state" XDG_CONFIG_HOME="$SB/cfgt" PATH="$SB/bin:$PATH" "$@" >/dev/null 2>&1; }
TB="$SB/home/.local/bin/easylinux-theme"
EASYLINUX_NOW=12:00 th bash desktop/theme/install.sh; EASYLINUX_NOW=12:00 th bash desktop/theme/install.sh
assert_eq "$(cat "$XF/xsettings_Net_ThemeName")" Yaru "noon: light Yaru"
assert_eq "$(cat "$XF/xfwm4_general_theme")" Yaru-hdpi "window frame follows the DPI (144 -> hdpi)"
assert_eq "$(cat "$XF/gs_color-scheme")" default "noon: apps told light"
assert_contains "$SB/cfgt/systemd/user/easylinux-theme.timer" "OnCalendar=*:0/10" "timer checks the schedule every 10 minutes"
assert_contains "$SB/state/easylinux/theme-backup" "Greybird" "original theme saved (not overwritten by the second run)"
EASYLINUX_NOW=21:30 th "$TB" --timer
assert_eq "$(cat "$XF/xsettings_Net_ThemeName")" Yaru-dark "21:30: timer switches to dark"
assert_eq "$(cat "$XF/xsettings_Net_IconThemeName")" Yaru-dark "dark icons (Yaru without elementary)"
assert_eq "$(cat "$XF/portal_color-scheme")" prefer-dark "the desktop portal is told dark (tray icons of Electron apps)"
echo default > "$XF/portal_color-scheme"; EASYLINUX_NOW=21:35 th "$TB" --timer
assert_eq "$(cat "$XF/portal_color-scheme")" prefer-dark "a portal that missed the switch is corrected by the timer"
mkdir -p "$SB/icons/elementary"; : > "$SB/icons/elementary/index.theme"
EASYLINUX_NOW=21:40 th "$TB" auto
assert_eq "$(cat "$XF/xsettings_Net_IconThemeName")" elementary "with elementary installed: elementary icons at night"
EASYLINUX_NOW=10:00 th "$TB" auto
assert_eq "$(cat "$XF/xsettings_Net_IconThemeName")" elementary "and by day"
mkdir -p "$SB/home/.local/share/icons/easylinux"; : > "$SB/home/.local/share/icons/easylinux/index.theme"
th "$TB" refresh
assert_eq "$(cat "$XF/xsettings_Net_IconThemeName")" easylinux "the generated minimalist overlay is used when installed"
rm -rf "$SB/home/.local/share/icons/easylinux"
rm -rf "$SB/icons/elementary"; EASYLINUX_NOW=21:30 th "$TB" auto
assert_eq "$(cat "$XF/xfwm4_general_theme")" Yaru-dark-hdpi "dark window frame at hdpi"
assert_eq "$(cat "$XF/gs_color-scheme")" prefer-dark "apps told dark"
EASYLINUX_NOW=06:59 th "$TB" --timer
assert_eq "$(cat "$XF/xsettings_Net_ThemeName")" Yaru-dark "06:59: still dark"
EASYLINUX_NOW=07:00 th "$TB" --timer
assert_eq "$(cat "$XF/xsettings_Net_ThemeName")" Yaru "07:00: light again"
assert_eq "$(cat "$XF/portal_color-scheme")" default "and the portal is told light"
sed -i 's/^case "$1" in/[ "$1" != get ] || { echo "'"'default'"'"; exit 0; }\n&/' "$SB/bin/gsettings"   # as in the Easyset session
echo prefer-dark > "$XF/portal_color-scheme"; EASYLINUX_NOW=12:00 th "$TB" --timer
assert_eq "$(cat "$XF/portal_color-scheme")" default "also where reading the setting always says default"
sed -i '/^\[ "$1" != get \]/d' "$SB/bin/gsettings"
th "$TB" toggle
assert_eq "$(cat "$XF/xsettings_Net_ThemeName")" Yaru-dark "toggle flips to dark"
EASYLINUX_NOW=12:00 th "$TB" --timer
assert_eq "$(cat "$XF/xsettings_Net_ThemeName")" Yaru-dark "after a manual choice the timer leaves it alone"
EASYLINUX_NOW=12:00 th "$TB" auto
assert_eq "$(cat "$XF/xsettings_Net_ThemeName")" Yaru "auto returns to the schedule"
th bash desktop/theme/uninstall.sh
assert_eq "$(cat "$XF/xsettings_Net_ThemeName")" Greybird "uninstall restores the GTK theme"
assert_eq "$(cat "$XF/xfwm4_general_theme")" Default-xhdpi "uninstall restores the window frame"
assert_eq "$(cat "$XF/portal_color-scheme")" prefer-light "uninstall restores the portal's colour scheme"
assert_no_file "$XF/xsettings_Net_IconThemeName" "a value that was unset before is unset again"
assert_no_file "$SB/cfgt/systemd/user/easylinux-theme.timer" "uninstall removes the timer"
rm -rf "$SB/themes/Yaru"; th bash desktop/theme/install.sh; rc=$?
EASYLINUX_THEMES_DIR="$SB/themes" HOME="$SB/home" XDG_STATE_HOME="$SB/state" PATH="$SB/bin:$PATH" bash desktop/theme/install.sh > "$SB/out" 2>&1
assert_eq "$rc" 1 "missing Yaru theme is reported as a failure"
assert_contains "$SB/out" "apt install yaru-theme-gtk" "and says how to install it"
unset XF

echo "-- global keyboard: layout indicator as text"
cat > "$SB/bin/xfconf-query" <<'STUB'
#!/bin/sh
case "$*" in
    *" -l"*) echo /plugins/plugin-18 ;;
    *"-p /plugins/plugin-18") echo xkb ;;
    *" -s "*) echo "$@" >> "$KB" ;;
esac
STUB
chmod +x "$SB/bin/xfconf-query"; export KB="$SB/kb"
PATH="$SB/bin:$PATH" bash desktop/xfce-global-keyboard/set-global-keyboard.sh >/dev/null 2>&1
assert_contains "$KB" "/plugins/plugin-18/group-policy -n -t uint -s 0" "layout is global"
assert_contains "$KB" "/plugins/plugin-18/display-type -n -t uint -s 1" "indicator shows text, not a flag"
assert_contains "$KB" "/plugins/plugin-18/display-name -n -t uint -s 1" "indicator shows the language"
unset KB

echo "-- IBus tray icon is hidden only when IBus has no real input method"
cat > "$SB/bin/gsettings" <<'STUB'
#!/bin/sh
case "$1 $2 $3" in
    "get org.freedesktop.ibus.general preload-engines") echo "$IBUS_ENGINES" ;;
    "set org.freedesktop.ibus.panel show-icon-on-systray") echo "$4" >> "$GS" ;;
esac
STUB
chmod +x "$SB/bin/gsettings"; export GS="$SB/gs"
printf '#!/bin/sh\nexit 0\n' > "$SB/bin/xfconf-query"; chmod +x "$SB/bin/xfconf-query"
printf '#!/bin/sh\nexit 0\n' > "$SB/bin/ibus-daemon"; chmod +x "$SB/bin/ibus-daemon"
gk() { rm -f "$GS"; IBUS_ENGINES="$1" PATH="$SB/bin:$PATH" bash desktop/xfce-global-keyboard/set-global-keyboard.sh >/dev/null 2>&1; }
gk "['xkb:us::eng']";                assert_contains "$GS" "false" "single xkb engine: tray icon hidden"
gk "@as []";                         assert_contains "$GS" "false" "no engine: tray icon hidden"
gk "['xkb:us::eng', 'mozc-jp']";     assert_no_file "$GS" "a real input method keeps the tray icon"
gk "['xkb:us::eng', 'xkb:hu::hun']"; assert_no_file "$GS" "more than one engine keeps the tray icon"
rm -f "$SB/bin/ibus-daemon"
# a minimal PATH without ibus-daemon (IBus uninstalled): the IBus step is skipped entirely
mkdir -p "$SB/noibus"; for c in bash grep sed cat dirname printf rm mkdir basename env; do ln -sf "$(command -v "$c")" "$SB/noibus/$c"; done
ln -sf "$SB/bin/gsettings" "$SB/noibus/gsettings"; ln -sf "$SB/bin/xfconf-query" "$SB/noibus/xfconf-query"
rm -f "$GS"; IBUS_ENGINES="['xkb:us::eng']" PATH="$SB/noibus" "$SB/noibus/bash" desktop/xfce-global-keyboard/set-global-keyboard.sh > "$SB/out" 2>&1
assert_no_file "$GS" "without IBus installed the IBus step does nothing"
assert_lacks "$SB/out" "IBus" "and does not mention IBus"
unset GS IBUS_ENGINES; rm -f "$SB/bin/gsettings"

echo "-- left Shift+Alt switches the layout"
mkdir -p "$SB/ls"
cat > "$SB/ls/xfconf-query" <<'STUB'
#!/bin/sh
while [ $# -gt 0 ]; do case "$1" in -p) p=$2; shift ;; -s) v=$2; s=1; shift ;; -r) r=1 ;; -c|-t) shift ;; esac; shift; done
f="$LS/$(echo "$p" | tr / _)"
if [ "${s:-}" ]; then echo "$v" > "$f"; elif [ "${r:-}" ]; then rm -f "$f"; else cat "$f" 2>/dev/null; fi
STUB
printf '#!/bin/sh\nprintf "model:  pc105\\nlayout:  us,hu\\nvariant:  ,\\n$XOPT"\n' > "$SB/ls/setxkbmap"
chmod +x "$SB/ls/"*; export LS="$SB/ls/db"; mkdir "$LS"; G="$LS/_Default_XkbOptions_Group"
ls_() { PATH="$SB/ls:$PATH" bash desktop/xfce-global-keyboard/layout-shortcut.sh "$@" > "$SB/out" 2>&1; }
XOPT='options:  grp:caps_toggle\n' ls_; assert_no_file "$G" "a system-wide switching key is kept"
echo grp:win_space_toggle > "$G"; ls_; assert_eq "$(cat "$G")" "grp:win_space_toggle" "the user's own switching key is kept"
rm "$G"; echo false > "$LS/_Default_XkbDisable"; ls_
assert_eq "$(cat "$G")" "grp:lalt_lshift_toggle" "left Shift+Alt is set"
assert_no_file "$LS/_Default_XkbLayout" "layouts set in XFCE are left alone"
ls_ --undo; assert_no_file "$G" "undo removes it"
rm "$LS/_Default_XkbDisable"; ls_
assert_eq "$(cat "$LS/_Default_XkbLayout") $(cat "$LS/_Default_XkbDisable")" "us,hu false" "system layouts are taken over, so that XFCE applies the key"
unset LS

echo "-- layout indicator replaces the xkb plugin"
mkdir -p "$SB/xp"
cat > "$SB/bin/xfconf-query" <<'STUB'
#!/bin/sh
# xfconf stub: one file per property (arrays = one value per line), channel ignored
p=""; vals=""; mode=get; arr=0
while [ $# -gt 0 ]; do case "$1" in
    -p) p="$2"; shift ;; -s) vals="$vals$2
"; mode=set; shift ;; -l) mode=list ;; -r) mode=rm ;; --force-array) arr=1 ;; esac; shift; done
f="$XP/$(echo "$p" | tr / _)"
case $mode in
    list) for x in "$XP"/*; do basename "$x" | tr _ /; done ;;
    get)  [ -f "$f" ] || exit 1
          if [ "$(wc -l < "$f")" -gt 1 ] || [ -f "$f.arr" ]; then printf 'Value is an array with %s items:\n\n' "$(wc -l < "$f")"; fi
          cat "$f" ;;
    set)  printf '%s' "$vals" > "$f"; if [ "$arr" = 1 ]; then : > "$f.arr"; fi ;;
    rm)   rm -f "$f" "$f.arr" "$f"_* ;;
esac
STUB
chmod +x "$SB/bin/xfconf-query"; export XP="$SB/xp"
printf '1\n' > "$XP/_panels"; : > "$XP/_panels.arr"
printf '1\n6\n18\n8\n' > "$XP/_panels_panel-1_plugin-ids"; : > "$XP/_panels_panel-1_plugin-ids.arr"
echo whiskermenu > "$XP/_plugins_plugin-1"; echo systray > "$XP/_plugins_plugin-6"; echo xkb > "$XP/_plugins_plugin-18"; echo clock > "$XP/_plugins_plugin-8"
li() { HOME="$SB/home" XDG_CONFIG_HOME="$SB/licfg" PATH="$SB/bin:$PATH" bash desktop/xfce-global-keyboard/layout-indicator.sh "$@" > "$SB/out" 2>&1; }
li; li
assert_eq "$(paste -sd' ' "$XP/_panels_panel-1_plugin-ids")" "1 6 19 8" "genmon takes the xkb plugin's place on the panel"
assert_eq "$(cat "$XP/_plugins_plugin-19")" genmon "new plugin is a Generic Monitor"
assert_contains "$XP/_plugins_plugin-19_command" "easylinux-layout genmon-19" "it runs easylinux-layout with its own name"
assert_contains "$SB/out" "already installed" "second run changes nothing"
assert_file "$SB/home/.local/bin/easylinux-layout" "helper installed"
RC="$SB/licfg/xfce4/panel/genmon-19.rc"
assert_contains "$RC" "Command=$SB/home/.local/bin/easylinux-layout genmon-19" "genmon before 4.2 gets its settings file too"
echo "Command=" > "$RC"; li
assert_contains "$RC" "easylinux-layout genmon-19" "an indicator without that file is repaired"
li --undo
assert_eq "$(paste -sd' ' "$XP/_panels_panel-1_plugin-ids")" "1 6 18 8" "undo puts the xkb plugin back"
assert_no_file "$XP/_plugins_plugin-19" "undo removes the genmon plugin"
assert_no_file "$RC" "and its settings file"
printf '1\n6\n8\n' > "$XP/_panels_panel-1_plugin-ids"; rm -f "$XP/_plugins_plugin-18"
printf '#!/bin/sh\necho "layout:     ${LAYOUTS}"\n' > "$SB/bin/setxkbmap"; chmod +x "$SB/bin/setxkbmap"
LAYOUTS=us li
assert_eq "$(paste -sd' ' "$XP/_panels_panel-1_plugin-ids")" "1 6 8" "one layout, no xkb plugin: nothing is added"
mkdir -p "$SB/run"; LAYOUTS=us,hu XDG_RUNTIME_DIR="$SB/run" li; LAYOUTS=us,hu li
assert_eq "$(paste -sd' ' "$XP/_panels_panel-1_plugin-ids")" "1 6 9 8" "two layouts, no xkb plugin: the indicator goes next to the tray, once"
assert_file "$SB/run/easyset-panel-change" "the panel guard is told about the change"
li --undo
assert_eq "$(paste -sd' ' "$XP/_panels_panel-1_plugin-ids")" "1 6 8" "undo takes the added indicator off"
printf 'false\n' > "$XP/_Default_XkbDisable"; printf 'us,hu\n' > "$XP/_Default_XkbLayout"; echo other > "$XP/_plugins_plugin-6"
LAYOUTS=us li
assert_eq "$(paste -sd' ' "$XP/_panels_panel-1_plugin-ids")" "1 6 9 8" "layouts from the XFCE settings count too; without a tray it goes before the clock"
li --undo; rm -f "$SB/bin/setxkbmap"
unset XP

echo "-- panel look"
mkdir -p "$SB/pl/xp" "$SB/pl/conf/xfce4/panel" "$SB/pl/weather/simplistic" "$SB/pl/icons/elementary/status/32" "$SB/pl/data"
cat > "$SB/pl/xfconf-query" <<'STUB'
#!/bin/sh
p=""; v=""; mode=get
while [ $# -gt 0 ]; do case "$1" in -p) p="$2"; shift ;; -s) v="$v$2
"; mode=set; shift ;; -l) mode=list ;; -r) mode=rm ;; esac; shift; done
f="$XPL/$(echo "$p" | tr / _)"
case $mode in
    list) for x in "$XPL"/*; do basename "$x" | tr _ /; done ;;
    get)  [ -f "$f" ] && cat "$f" || exit 1 ;;
    set)  printf '%s' "$v" > "$f" ;;
    rm)   rm -f "$f" ;;
esac
STUB
chmod +x "$SB/pl/xfconf-query"; export XPL="$SB/pl/xp"
printf '#!/bin/sh\necho "  dimensions:    1280x720 pixels (339x191 millimeters)"\n' > "$SB/pl/xdpyinfo"; chmod +x "$SB/pl/xdpyinfo"
echo 36 > "$XPL/_panels_panel-1_size"; echo 0 > "$XPL/_panels_panel-1_icon-size"; echo false > "$XPL/_panels_panel-1_position-locked"
echo directorymenu > "$XPL/_plugins_plugin-5"
printf '1\n2\n4\n5\n10\n12\n' > "$XPL/_panels_panel-1_plugin-ids"; echo pager > "$XPL/_plugins_plugin-4"; echo actions > "$XPL/_plugins_plugin-10"
echo whiskermenu > "$XPL/_plugins_plugin-1"; printf '/* user css */\n.dim-label { color: #404040; }\n' > "$SB/pl/gtk.css"; mkdir -p "$SB/pl/conf/gtk-3.0"; cp "$SB/pl/gtk.css" "$SB/pl/conf/gtk-3.0/gtk.css"
echo tasklist > "$XPL/_plugins_plugin-2"; echo systray > "$XPL/_plugins_plugin-6"; echo battery > "$XPL/_plugins_plugin-12"; echo weather > "$XPL/_plugins_plugin-17"
echo /usr/share/xfce4/weather/icons/liquid > "$XPL/_plugins_plugin-17_theme-dir"
printf 'display_icon=false\ndisplay_bar=true\ndisplay_percentage=true\n' > "$SB/pl/conf/xfce4/panel/battery-12.rc"
pl() { ES_TEST=1 EASYLINUX_ICONS_DIR="$SB/pl/icons" EASYLINUX_WEATHER_ICONS="$SB/pl/weather" XDG_CONFIG_HOME="$SB/pl/conf" XDG_STATE_HOME="$SB/pl/state" XDG_DATA_HOME="$SB/pl/data" HOME="$SB/pl/home" PATH="$SB/pl:$PATH" bash desktop/theme/panel-look.sh "$@" > "$SB/out" 2>&1; }
pl; pl
assert_eq "$(cat "$XPL/_panels_panel-1_size")" 48 "roomy 48 px bar"
assert_eq "$(cat "$XPL/_panels_panel-1_icon-size")" 32 "menu/task icons 32 px"
assert_eq "$(paste -sd' ' "$XPL/_panels_panel-1_plugin-ids")" "1 2 12 18" "user-name (actions), workspace switcher (pager) and home-folder buttons removed, show-desktop added"
assert_file "$SB/pl/data/icons/easylinux/index.theme" "minimalist icon overlay generated"
assert_eq "$(cat "$XPL/_panels_panel-1_position-locked")" true "position locked (no drag handles)"
assert_eq "$(cat "$XPL/_panels_panel-1_position")" "p=10;x=0;y=0" "bar moved to the bottom of the screen"
assert_eq "$(cat "$XPL/_plugins_plugin-18")" showdesktop "Show Desktop button added"
assert_eq "$(paste -sd' ' "$XPL/_panels_panel-1_plugin-ids" | grep -o '[0-9]*$')" 18 "Show Desktop stays at the far right"
assert_eq "$(cat "$XPL/_plugins_plugin-6_icon-size")" 22 "tray icons 22 px"
assert_contains "$XPL/_plugins_plugin-6_hidden-items" tailscale "background apps go behind the tray arrow"
assert_lacks "$XPL/_plugins_plugin-6_hidden-items" nm-applet "the network icon stays visible"
assert_eq "$(cat "$XPL/_plugins_plugin-2_show-handle")" false "task-list handle off"
assert_eq "$(cat "$XPL/_plugins_plugin-17_theme-dir")" "$SB/pl/weather/simplistic" "flat weather icons"
assert_eq "$(cat "$XPL/_plugins_plugin-1_menu-height")" 632 "start menu fits the screen: 720 - 48 bar - 40 margin"
assert_contains "$SB/pl/conf/gtk-3.0/gtk.css" "#whiskermenu-window" "start menu outline removed through GTK CSS"
assert_eq "$(cat "$XPL/_plugins_plugin-1_button-title")" Start "the menu button says Start"
assert_eq "$(cat "$XPL/_plugins_plugin-1_show-button-title")" true "and shows the title (wide click target)"
assert_contains "$SB/pl/conf/gtk-3.0/gtk.css" "easylinux-panel-padding" "panel buttons get padding"
assert_eq "$(grep -c 'easylinux-whisker: start menu' "$SB/pl/conf/gtk-3.0/gtk.css")" 1 "CSS block added once (second run changes nothing)"
assert_contains "$SB/pl/conf/xfce4/panel/battery-12.rc" "display_icon=true" "battery shows an icon"
assert_contains "$SB/pl/conf/xfce4/panel/battery-12.rc" "display_bar=false" "battery bar off"
assert_contains "$SB/pl/state/easylinux/panel-look-backup" "/usr/share/xfce4/weather/icons/liquid" "original weather theme saved (not overwritten by the second run)"
pl --undo
assert_eq "$(cat "$XPL/_panels_panel-1_icon-size")" 0 "undo restores the icon size"
assert_eq "$(paste -sd' ' "$XPL/_panels_panel-1_plugin-ids")" "1 2 4 5 10 12" "undo puts the user-name and workspace switcher buttons back"
assert_no_file "$SB/pl/data/icons/easylinux/index.theme" "undo removes the icon overlay"
assert_eq "$(cat "$XPL/_plugins_plugin-17_theme-dir")" /usr/share/xfce4/weather/icons/liquid "undo restores the weather icons"
assert_contains "$SB/pl/conf/xfce4/panel/battery-12.rc" "display_bar=true" "undo restores the battery plugin settings"
assert_no_file "$XPL/_plugins_plugin-6_icon-size" "undo removes values that were not set before"
assert_no_file "$XPL/_plugins_plugin-6_hidden-items" "undo shows every tray icon again"
assert_no_file "$XPL/_panels_panel-1_position" "undo removes the position override (it wasn't set before)"
assert_file "$XPL/_plugins_plugin-18" "undo leaves the created show-desktop plugin in place, just off the bar"
assert_lacks "$SB/pl/conf/gtk-3.0/gtk.css" "easylinux-whisker" "undo removes the CSS blocks"
assert_lacks "$SB/pl/conf/gtk-3.0/gtk.css" "easylinux-panel-padding" "including the padding block"
assert_contains "$SB/pl/conf/gtk-3.0/gtk.css" ".dim-label" "and keeps the user's own CSS"
unset XPL

echo "-- desktop layout"
mkdir -p "$SB/dl/xp"
cat > "$SB/dl/xfconf-query" <<'STUB'
#!/bin/sh
c=""; p=""; v=""; mode=get
while [ $# -gt 0 ]; do case "$1" in -c) c="$2"; shift ;; -p) p="$2"; shift ;; -s) v="$2"; mode=set; shift ;; -r) mode=rm ;; esac; shift; done
f="$XDL/$c$(echo "$p" | tr / _)"
case $mode in get) [ -f "$f" ] && cat "$f" || exit 1 ;; set) echo "$v" > "$f" ;; rm) rm -f "$f" ;; esac
STUB
chmod +x "$SB/dl/xfconf-query"; export XDL="$SB/dl/xp"
echo 0 > "$XDL/xfce4-desktop_desktop-icons_gravity"; echo 4 > "$XDL/xfwm4_general_workspace_count"
dl() { ES_TEST=1 XDG_STATE_HOME="$SB/dl/state" PATH="$SB/dl:$PATH" bash desktop/theme/desktop-layout.sh "$@" > "$SB/out" 2>&1; }
dl; dl
assert_eq "$(cat "$XDL/xfce4-desktop_desktop-icons_gravity")" 2 "icons at the far right (top right, by columns)"
assert_eq "$(cat "$XDL/xfce4-desktop_desktop-icons_confirm-sorting")" false "no arrange confirmation"
assert_eq "$(cat "$XDL/xfwm4_general_workspace_count")" 1 "a single workspace"
assert_eq "$(cat "$XDL/xfce4-desktop_backdrop_single-workspace-mode")" true "same desktop on every workspace"
assert_contains "$SB/dl/state/easylinux/desktop-layout-backup" "workspace_count	int	4" "original workspace count saved (not overwritten by the second run)"
dl --undo
assert_eq "$(cat "$XDL/xfce4-desktop_desktop-icons_gravity")" 0 "undo restores the icon placement"
assert_eq "$(cat "$XDL/xfwm4_general_workspace_count")" 4 "undo restores the workspace count"
assert_no_file "$XDL/xfce4-desktop_desktop-icons_confirm-sorting" "undo unsets values that were not set before"
unset XDL

echo "-- minimalist, colourless icon set"
MI=desktop/theme/minimal-icons.sh
XDG_DATA_HOME="$SB/mi" bash "$MI" > "$SB/out" 2>&1
D="$SB/mi/icons/easylinux"
# the installer and the enforce timer can overlap: both runs must finish and leave a whole theme
one="$(find "$D" -name '*.svg' | wc -l)"
rm -rf "$SB/mi"
XDG_DATA_HOME="$SB/mi" bash "$MI" > "$SB/par1" 2>&1 & p1=$!
XDG_DATA_HOME="$SB/mi" bash "$MI" > "$SB/par2" 2>&1 & p2=$!
r1=0; wait "$p1" || r1=$?; r2=0; wait "$p2" || r2=$?
assert_eq "$r1 $r2" "0 0" "two icon builds at once both succeed"
assert_eq "$(find "$D" -name '*.svg' | wc -l)" "$one" "and the icon set is complete"
assert_eq "$(find "$SB/mi/icons" -maxdepth 1 -name '*.new' -o -maxdepth 1 -name '*.old' | wc -l)" 0 "no half-built theme is left behind"
par="$(for _ in 1 2 3 4 5 6 7 8; do XDG_CONFIG_HOME="$SB/parconf" XDG_DATA_HOME="$SB/mi" ES_NO_RESTART=1 sh desktop/theme/easylinux-theme refresh 2>&1 & done; wait)"
case "$par" in *"cannot stat"*) bad "theme refreshes at once do not take each other's files" ;; *) ok "theme refreshes at once do not take each other's files" ;; esac
assert_eq "$(grep -c EASYSET_ACCENT_BEGIN "$SB/parconf/gtk-3.0/gtk.css")" 1 "and the accent is written once"
assert_eq "$(grep -c EASYSET_BUTTONS_BEGIN "$SB/parconf/gtk-3.0/gtk.css")" 1 "and the square window buttons too"
assert_contains "$SB/parconf/gtk-4.0/gtk.css" "windowcontrols > button > image { border-radius: 4px; }" "GTK 4 window buttons are square"
before="$(wc -l < "$SB/parconf/gtk-4.0/gtk.css")"
XDG_CONFIG_HOME="$SB/parconf" XDG_DATA_HOME="$SB/mi" ES_NO_RESTART=1 sh desktop/theme/easylinux-theme refresh >/dev/null 2>&1
assert_eq "$(wc -l < "$SB/parconf/gtk-4.0/gtk.css")" "$before" "a refresh does not make the file longer"
for n in scalable/battery-full-charging scalable/battery-low scalable/xfce4-battery-ok-charging status/symbolic/battery-level-50-symbolic scalable/user-home scalable/user-trash scalable/drive-harddisk scalable/drive-removable-media scalable/easylinux-update; do assert_file "$D/$n.svg" "icon $n"; done
for n in mintreport mintupdate mintupdate-updates-available mintupdate-up-to-date mintupdate-checking mintupdate-installing mintupdate-error mintupdate-type-kernel; do assert_file "$D/scalable/$n-symbolic.svg" "symbolic $n"; done
assert_contains "$D/index.theme" "Inherits=elementary,hicolor" "overlay inherits the main icon theme (only adds icons)"
python3 -I -c "
import glob, sys, xml.etree.ElementTree as ET
bad = []
for f in glob.glob('$D/**/*.svg', recursive=True):
    try: ET.parse(f)
    except Exception as e: bad.append(f)
print(len(bad))" > "$SB/xml"
assert_eq "$(cat "$SB/xml")" 0 "every generated icon is valid SVG"
colours="$(grep -rhoE '#[0-9a-fA-F]{6}' "$D" | sort -u | while read -r c; do r=$((16#${c:1:2})); g=$((16#${c:3:2})); b=$((16#${c:5:2})); d=$(( r>g ? r-g : g-r )); e=$(( g>b ? g-b : b-g )); [ $d -gt 40 ] || [ $e -gt 40 ] && echo "$c"; done)"
assert_eq "$colours" "" "no colour at all: only grey tones"
XDG_DATA_HOME="$SB/mi" bash "$MI" --undo > /dev/null 2>&1
assert_no_file "$D" "--undo removes the overlay"

echo "-- standalone icon theme package"
if ! (cd "$TEST_ROOT" && bash packaging/build-icons.sh >"$SB/icons.log" 2>&1); then
    cat "$SB/icons.log"
fi
IC="dist/easyset-icons-$(cat VERSION).tar.gz"
assert_file "$IC" "make icons builds the tarball"
tar -tzf "$IC" > "$SB/ic"
assert_contains "$SB/ic" "easyset/index.theme" "it has an index.theme"
assert_contains "$SB/ic" "easyset/LICENSE" "it ships the CC0 license"
assert_contains "$SB/ic" "easyset/scalable/user-home.svg" "and the icons"

echo "-- doctor (read-only hardware report)"
mkdir -p "$SB/dmid"; echo "LENOVO" > "$SB/dmid/sys_vendor"; echo "20KES1F400" > "$SB/dmid/product_name"; echo "ThinkPad X280" > "$SB/dmid/product_version"
EASYLINUX_DMI_DIR="$SB/dmid" bash install.sh --doctor > "$SB/out" 2>&1; assert_eq "$?" 0 "doctor runs"
assert_contains "$SB/out" "ThinkPad X280 (touchpad" "recognises the X280 profile"
echo "Apple Inc." > "$SB/dmid/sys_vendor"; echo "MacBookPro" > "$SB/dmid/product_name"; : > "$SB/dmid/product_version"
EASYLINUX_DMI_DIR="$SB/dmid" bash install.sh --doctor > "$SB/out" 2>&1
assert_contains "$SB/out" "Hardware profile: Apple" "recognises a Mac"
rm -rf "$SB/dmid"; EASYLINUX_DMI_DIR="$SB/dmid" bash install.sh --doctor > "$SB/out" 2>&1; assert_eq "$?" 0 "unknown hardware does not break it"

echo "-- XFCE base installer"
mkdir -p "$SB/xb"; printf '#!/bin/sh\nexit 1\n' > "$SB/xb/dpkg"; printf '#!/bin/sh\nexit 0\n' > "$SB/xb/apt-cache"; printf '#!/bin/sh\necho "apt-get $*" >> %s/aptlog\n' "$SB" > "$SB/xb/apt-get"
chmod +x "$SB/xb/"*
PATH="$SB/xb:$PATH" bash desktop/xfce-base/setup-xfce.sh > "$SB/out" 2>&1
assert_contains "$SB/aptlog" "install -y" "missing XFCE packages are installed through apt"
assert_contains "$SB/aptlog" "xfce4" "including xfce4"
rm -f "$SB/aptlog"; EASYLINUX_NO_PKG=1 PATH="$SB/xb:$PATH" bash desktop/xfce-base/setup-xfce.sh > "$SB/out" 2>&1
assert_no_file "$SB/aptlog" "with package installation disabled nothing is installed"

echo "-- keyring module"
S=desktop/keyring/setup-keyring.sh
mkdir -p "$SB/pam"; printf '@include common-auth\n@include common-session\n' > "$SB/pam/lightdm"
printf 'auth optional pam_gnome_keyring.so\n' > "$SB/pam/common-auth"; : > "$SB/pam/common-session"
EASYLINUX_NO_PKG=1 EASYLINUX_PAM_DIR="$SB/pam" bash "$S" > "$SB/out" 2>&1
assert_contains "$SB/out" "unlocks with your login" "PAM stack with pam_gnome_keyring is recognised"
: > "$SB/pam/common-auth"
EASYLINUX_NO_PKG=1 EASYLINUX_PAM_DIR="$SB/pam" bash "$S" > "$SB/out" 2>&1
assert_contains "$SB/out" "does not load pam_gnome_keyring" "missing PAM module is reported"

finish
