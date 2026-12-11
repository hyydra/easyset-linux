#!/usr/bin/env bash
# Build and install the phone widgets (WireGuard switch, Wi-Fi debugging switch, iPhone-style mute switch).
#
#   build.sh [--tunnel NAME] [--no-install]
#
# Needs only packages from the distribution archive:
#   sudo apt install default-jdk-headless aapt apksigner zipalign dalvik-exchange android-sdk-platform-23
# Installing needs the phone on USB with USB debugging allowed (adb).
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ANDROID_JAR="${ANDROID_JAR:-/usr/lib/android-sdk/platforms/android-23/android.jar}"
OUT="${OUT:-$SCRIPT_DIR/build}"
KEYSTORE="${KEYSTORE:-$HOME/.config/easylinux/widgets.keystore}"
PKG=hu.easylinux.widgets
TUNNEL=wg0
INSTALL=1

while [ $# -gt 0 ]; do
    case "$1" in
        --tunnel) TUNNEL="$2"; shift 2 ;;
        --no-install) INSTALL=0; shift ;;
        *) echo "usage: build.sh [--tunnel NAME] [--no-install]" >&2; exit 2 ;;
    esac
done

DX="$(command -v dx || true)"
[ -n "$DX" ] || DX=/usr/lib/android-sdk/build-tools/debian/dx
[ -x "$DX" ] || DX=""
for tool in javac aapt apksigner zipalign; do
    command -v "$tool" >/dev/null 2>&1 || { echo "[x] missing: $tool (see the apt line at the top of this file)" >&2; exit 1; }
done
[ -n "$DX" ] || { echo "[x] missing: dx (apt install dalvik-exchange)" >&2; exit 1; }
[ -f "$ANDROID_JAR" ] || { echo "[x] missing: $ANDROID_JAR (apt install android-sdk-platform-23)" >&2; exit 1; }

echo "==> Building the widgets (tunnel name: $TUNNEL)"
rm -rf "$OUT"
mkdir -p "$OUT/gen" "$OUT/obj" "$OUT/res"
cp -r "$SCRIPT_DIR/res/." "$OUT/res/"
sed -i "s|<string name=\"tunnel\">[^<]*</string>|<string name=\"tunnel\">$TUNNEL</string>|" "$OUT/res/values/strings.xml"

aapt package -f -m -J "$OUT/gen" -M "$SCRIPT_DIR/AndroidManifest.xml" -S "$OUT/res" -I "$ANDROID_JAR"
javac -nowarn --release 8 -classpath "$ANDROID_JAR" -d "$OUT/obj" \
    "$OUT"/gen/hu/easylinux/widgets/R.java "$SCRIPT_DIR"/src/hu/easylinux/widgets/*.java 2>&1 | grep -v -E '^(warning|Note):|^[0-9]+ warning' || true
"$DX" --dex --output="$OUT/classes.dex" "$OUT/obj"

aapt package -f -M "$SCRIPT_DIR/AndroidManifest.xml" -S "$OUT/res" -I "$ANDROID_JAR" -F "$OUT/unsigned.apk"
(cd "$OUT" && aapt add unsigned.apk classes.dex >/dev/null)
zipalign -f 4 "$OUT/unsigned.apk" "$OUT/aligned.apk"

if [ ! -f "$KEYSTORE" ]; then
    mkdir -p "$(dirname "$KEYSTORE")"
    keytool -genkeypair -keystore "$KEYSTORE" -storepass easylinux -keypass easylinux \
        -alias widgets -keyalg RSA -keysize 2048 -validity 9125 -dname "CN=easylinux widgets" >/dev/null 2>&1
    chmod 600 "$KEYSTORE"
fi
apksigner sign --ks "$KEYSTORE" --ks-pass pass:easylinux --key-pass pass:easylinux \
    --min-sdk-version 23 --out "$OUT/easylinux-widgets.apk" "$OUT/aligned.apk"
apksigner verify "$OUT/easylinux-widgets.apk"
echo "[✓] Built $OUT/easylinux-widgets.apk"

[ "$INSTALL" -eq 1 ] || exit 0
command -v adb >/dev/null 2>&1 || { echo "[x] adb not found: copy the APK to the phone and open it" >&2; exit 1; }
adb get-state >/dev/null 2>&1 || { echo "[x] no phone on adb (USB cable, USB debugging allowed)" >&2; exit 1; }

adb install -r "$OUT/easylinux-widgets.apk"
# The WireGuard app only obeys apps that hold its CONTROL_TUNNELS permission.
adb shell pm grant "$PKG" com.wireguard.android.permission.CONTROL_TUNNELS \
    || echo "[!] could not grant CONTROL_TUNNELS (is the WireGuard app installed?)"
# Switching Wireless debugging needs WRITE_SECURE_SETTINGS, which only adb can grant.
adb shell pm grant "$PKG" android.permission.WRITE_SECURE_SETTINGS \
    || echo "[!] could not grant WRITE_SECURE_SETTINGS: the Wi-Fi debugging switch will not work"
# Setting the ringer to silent needs Do Not Disturb access; without it the switch only vibrates.
adb shell cmd notification allow_dnd "$PKG" \
    || echo "[!] could not grant Do Not Disturb access: the mute switch will only vibrate"
echo "[✓] Installed. Long-press the home screen > Widgets > easylinux widgets."
echo "    In the WireGuard app turn on: menu > Settings > Allow remote control apps."
