#!/usr/bin/env bash
# Generated icon set: XFCE names are covered, the charging bolt is solid with a gap, weather theme exists.
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
sandbox
cd "$TEST_ROOT"
python3 -c 'import gi' 2>/dev/null || { echo "  skip  python3-gi not installed"; exit 0; }

OUT="$SB/icons"
python3 -I desktop/theme/make-icons.py "$OUT" --ink '#ffffff' --weather > "$SB/out" 2>&1 || { cat "$SB/out"; exit 1; }
D="$OUT/scalable"

echo "-- XFCE and weather names"
for n in weather-clear weather-few-clouds-night weather-storm weather-severe-alert org.xfce.panel.weather \
         xfsm-shutdown xfsm-suspend xfce-wm-close org.xfce.settings.display org.xfce.panel.cpugraph \
         display-brightness microphone-sensitivity-muted ac-adapter notification-disabled mail-unread; do
    assert_file "$D/$n.svg" "icon $n exists"
done

echo "-- symbolic icons keep their outline when GTK recolors them"
assert_contains "$D/system-reboot-symbolic.svg" 'style="fill:none !important;stroke:#ffffff !important"' "outline stays an outline"
assert_contains "desktop/theme/easylinux-theme" "reload_icon_users" "a mode switch reloads programs that cache icons"

assert_contains "$D/window-close-symbolic.svg" 'class="transparent-fill foreground-stroke"' "GTK 4 draws the close button's lines"
assert_contains "$D/battery-level-50-symbolic.svg" 'class="foreground-fill"' "solid parts stay solid in GTK 4"
if grep -l "<mask" "$D"/*-symbolic.svg > "$SB/masks"; then bad "symbolic icons with a mask (GTK 4 recolors it): $(wc -l < "$SB/masks")"; else ok "no symbolic icon uses a mask"; fi

echo "-- restart-required / updates icon is its own, not the power symbol"
assert_contains "$D/system-reboot-symbolic.svg" '<clipPath id="badge">' "restart notifier has the dot badge"
assert_contains "$D/software-update-available-symbolic.svg" '<clipPath id="badge">' "updates icon has the dot badge"
assert_lacks "$D/system-reboot.svg" '<mask id="badge">' "menu restart stays plain"

echo "-- folders carry the thin 45-degree hatch"
for n in folder folder-download folder-recent; do assert_contains "$D/$n.svg" '<clipPath id="fh">' "$n is hatched"; done

echo "-- charging bolt is solid and cuts a gap into the battery"
assert_contains "$D/battery-good-charging.svg" '<mask id="gap">' "bolt has a knock-out mask"
assert_contains "$D/battery-good-charging.svg" 'fill="#ffffff" stroke="#ffffff" stroke-width=".6"' "bolt is filled with the ink"
assert_contains "$D/battery-level-60-charging-symbolic.svg" '<clipPath id="gap">' "symbolic charging icon too"

echo "-- weather panel theme"
assert_file "$OUT/weather/theme.info" "theme.info is written"
for s in 22 48 128; do assert_file "$OUT/weather/$s/lightrainthundersun-night.png" "weather PNG at $s px"; done

echo "-- window frame theme (xfwm4)"
if [ -d /usr/share/themes/Yaru-dark/xfwm4 ]; then
    python3 -I desktop/theme/make-xfwm4-theme.py "$SB/themes" > "$SB/out" 2>&1 || { cat "$SB/out"; exit 1; }
    for b in close hide maximize maximize-toggled shade; do
        for st in active inactive prelight pressed; do
            [ -f "$SB/themes/easylinux-dark/xfwm4/$b-$st.png" ] || bad "missing $b-$st"
        done
    done
    assert_file "$SB/themes/easylinux-dark/xfwm4/themerc" "frame keeps the Yaru themerc"
    assert_file "$SB/themes/easylinux-dark/xfwm4/top-left-active.png" "frame keeps the Yaru borders"
    assert_file "$SB/themes/easylinux/xfwm4/close-prelight.png" "light variant built too"
    assert_contains "desktop/theme/easylinux-theme" 'button_layout -n -t string -s "|HMC"' "theme switch sets one button layout"
else
    echo "  skip  Yaru frames not installed"
fi
echo "-- apps keep their own logo"
mkdir -p "$SB/share/applications" "$SB/share/icons/hicolor/48x48/apps" "$SB/share/icons/hicolor/256x256/apps"
printf '[Desktop Entry]\nIcon=google-chrome\n' > "$SB/share/applications/google-chrome.desktop"
touch "$SB/share/icons/hicolor/48x48/apps/google-chrome.png" "$SB/share/icons/hicolor/256x256/apps/google-chrome.png"
printf '[Desktop Entry]\nIcon=org.xfce.settings.mouse\nCategories=XFCE;Settings;\n' > "$SB/share/applications/mouse.desktop"
touch "$SB/share/icons/hicolor/48x48/apps/org.xfce.settings.mouse.png"
ES_SHARE_DIRS="$SB/share" python3 desktop/theme/make-icons.py "$SB/orig" --originals > "$SB/out" 2>&1
assert_eq "$(readlink "$SB/orig/scalable/google-chrome.png")" "$SB/share/icons/hicolor/256x256/apps/google-chrome.png" "the largest original is linked"
assert_no_file "$SB/orig/scalable/google-chrome.svg" "our glyph no longer covers it"
assert_file "$SB/orig/scalable/web-browser.svg" "generic names keep the line glyph"
assert_no_file "$SB/orig/scalable/org.xfce.settings.mouse.png" "settings panels are not apps: no logo linked"

echo "-- icons of open windows"
python3 -I - "$SB" > "$SB/out" 2>&1 <<'PY'
import importlib.util, os, sys
spec = importlib.util.spec_from_file_location("rw", "desktop/theme/refresh-window-icons.py")
rw = importlib.util.module_from_spec(spec); spec.loader.exec_module(rw)
sb = sys.argv[1]; apps = os.path.join(sb, "winapps"); theme = os.path.join(sb, "wintheme")
os.makedirs(apps); os.makedirs(os.path.join(theme, "scalable"))
open(os.path.join(apps, "org.gnome.Ptyxis.desktop"), "w").write("[Desktop Entry]\nIcon=org.gnome.Ptyxis\n")
open(os.path.join(theme, "scalable", "org.gnome.Ptyxis.svg"), "w").close()
known = rw.desktop_icons([apps])
print("ptyxis:", os.path.basename(rw.icon_file(theme, ["ptyxis", "ptyxis"], known) or "none"))
print("other:", rw.icon_file(theme, ["someapp"], known))
PY
assert_contains "$SB/out" "ptyxis: org.gnome.Ptyxis.svg" "a window is matched to its icon through its .desktop file"
assert_contains "$SB/out" "other: None" "windows of unknown programs are left alone"
case "$HOME" in "$SB"/*) ok "tests cannot reach the user's home" ;; *) bad "tests run with the real HOME" ;; esac

finish
