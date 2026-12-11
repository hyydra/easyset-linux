#!/usr/bin/env bash
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
sandbox
cd "$TEST_ROOT" || exit 1

echo "-- desktop widgets (WireGuard switch, mute switch)"
python3 -m py_compile desktop/widgets/easylinux-widgets 2>/dev/null && ok "widgets program compiles" || bad "widgets program compiles"
rm -rf desktop/widgets/__pycache__

HOME="$SB/home" bash desktop/widgets/install.sh >/dev/null 2>&1
HOME="$SB/home" bash desktop/widgets/install.sh >/dev/null 2>&1
assert_file "$SB/home/.local/bin/easylinux-widgets" "program installed (twice, idempotent)"
assert_contains "$SB/home/.local/share/applications/easylinux-wg-switch.desktop" "easylinux-widgets wg" "WireGuard launcher"
assert_contains "$SB/home/.local/share/applications/easylinux-mute-switch.desktop" "easylinux-widgets mute" "mute launcher"
HOME="$SB/home" bash desktop/widgets/install.sh --uninstall >/dev/null 2>&1
assert_no_file "$SB/home/.local/bin/easylinux-widgets" "uninstall removes the program"
assert_no_file "$SB/home/.local/share/applications/easylinux-wg-switch.desktop" "uninstall removes the launchers"
finish
