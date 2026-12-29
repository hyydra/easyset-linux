#!/usr/bin/env bash
# Phone widgets: resources are well-formed and the APK builds when the Android tools exist.
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
sandbox
cd "$TEST_ROOT" || exit 1
W=phone/widgets

echo "-- phone widgets: sources"
for f in "$W"/AndroidManifest.xml "$W"/res/*/*.xml; do
    if python3 -c 'import sys, xml.dom.minidom as m; m.parse(sys.argv[1])' "$f" 2>/dev/null; then
        ok "well-formed $f"
    else
        bad "well-formed $f"
    fi
done
for r in WifiDebugWidget WifiDebugWidget\$Toggle MuteWidget MuteWidget\$Toggle; do
    assert_contains "$W/AndroidManifest.xml" "\".$r\"" "manifest declares .$r"
done
assert_contains "$W/AndroidManifest.xml" 'android:name=".WifiDebugWidget$Toggle" android:exported="false"' "Wi-Fi debugging toggle is not exported"
assert_contains "$W/AndroidManifest.xml" 'android.permission.WRITE_SECURE_SETTINGS' "manifest asks for the secure-settings permission"
assert_contains "$W/build.sh" 'pm grant "$PKG" android.permission.WRITE_SECURE_SETTINGS' "build.sh grants it over adb"

echo "-- phone widgets: build (needs the Android tools, skipped otherwise)"
if command -v javac >/dev/null && command -v aapt >/dev/null && command -v apksigner >/dev/null \
    && command -v zipalign >/dev/null && [ -f /usr/lib/android-sdk/platforms/android-23/android.jar ] \
    && [ -x /usr/lib/android-sdk/build-tools/debian/dx ]; then
    OUT="$SB/out" KEYSTORE="$SB/test.keystore" bash "$W/build.sh" --no-install >/dev/null 2>&1
    assert_file "$SB/out/easylinux-widgets.apk" "APK built and signed"
else
    echo "  skip Android build tools not installed"
fi
finish
