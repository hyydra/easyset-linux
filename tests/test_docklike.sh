#!/usr/bin/env bash
# Docklike taskbar switch against a fake panel, and the start menu's pin file handling.
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
sandbox
cd "$TEST_ROOT"

export XPL="$SB/xp" XDG_STATE_HOME="$SB/state" XDG_CONFIG_HOME="$SB/conf" ES_DOCKLIKE_SO="$SB/libdocklike.so"
mkdir -p "$XPL"; touch "$ES_DOCKLIKE_SO"
cat > "$SB/bin/xfconf-query" <<'STUB'
#!/bin/sh
p=""; v=""; mode=get
while [ $# -gt 0 ]; do case "$1" in -p) p="$2"; shift ;; -s) v="$v$2
"; mode=set; shift ;; -l) mode=list ;; -c|-t) shift ;; esac; shift; done
f="$XPL/$(echo "$p" | tr / _)"
case $mode in
    list) for x in "$XPL"/*; do basename "$x" | tr _ /; done ;;
    get)  [ -f "$f" ] && cat "$f" || exit 1 ;;
    set)  printf '%s' "$v" > "$f" ;;
esac
STUB
chmod +x "$SB/bin/xfconf-query"; export PATH="$SB/bin:$PATH"
printf '20\n2\n6\n' > "$XPL/_panels_panel-1_plugin-ids"
echo launcher > "$XPL/_plugins_plugin-20"; echo tasklist > "$XPL/_plugins_plugin-2"; echo systray > "$XPL/_plugins_plugin-6"
ids() { paste -sd' ' "$XPL/_panels_panel-1_plugin-ids"; }

S=desktop/theme/docklike-taskbar.sh
bash $S > "$SB/out" 2>&1
assert_eq "$(ids)" "20 21 6" "the window list is replaced in place"
assert_eq "$(cat "$XPL/_plugins_plugin-21")" docklike "by the docklike plugin"
bash $S > "$SB/out" 2>&1
assert_eq "$(ids)" "20 21 6" "running it again changes nothing"

if python3 -c 'import gi' 2>/dev/null; then
    python3 - > "$SB/py" 2>&1 <<'PY'
import importlib.util
spec = importlib.util.spec_from_file_location("sm", "desktop/theme/start-menu/easylinux-start-menu.py")
sm = importlib.util.module_from_spec(spec); spec.loader.exec_module(sm)
sm.pin_to_taskbar({'id': 'org.xfce.mousepad.desktop', 'path': '/x'})
print(sm.docklike_pinned(21), sm.is_pinned_to_taskbar('org.xfce.mousepad.desktop'))
sm.unpin_from_taskbar('org.xfce.mousepad.desktop')
print(sm.docklike_pinned(21))
PY
    assert_contains "$SB/py" "['org.xfce.mousepad'] True" "start menu pins into the dock"
    assert_eq "$(tail -1 "$SB/py")" "[]" "and unpins again"
fi

bash $S --undo > "$SB/out" 2>&1
assert_eq "$(ids)" "20 2 6" "undo brings the window list back"
# the lines under running apps take the accent
eval "$(sed -n '/^is_hex_accent()/,/^}/p;/^docklike_accent()/,/^}/p' desktop/theme/easylinux-theme)"
rcf="$SB/conf/xfce4/panel/docklike-21.rc"
docklike_accent '#112233'; docklike_accent '#112233'
assert_eq "$(grep -c '^indicatorColor=#112233' "$rcf")" 1 "a hex accent colours the line of the window in use, once"
assert_contains "$rcf" "inactiveColor=#112233" "and the lines of the other open apps"
docklike_accent blue
assert_contains "$rcf" "indicatorColorFromTheme=true" "a named accent follows the theme"
finish
