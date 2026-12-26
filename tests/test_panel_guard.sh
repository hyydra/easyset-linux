#!/usr/bin/env bash
# panel-guard.py: a removed panel item comes back, an unpinned one does not.
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
command -v python3 >/dev/null || { echo "  skip (python3 not installed)"; exit 0; }
sandbox
cd "$TEST_ROOT" || exit 1
export PYTHONDONTWRITEBYTECODE=1 XDG_CONFIG_HOME="$SB/cfg" XDG_DATA_DIRS="$SB/share:/usr/local/share:/usr/share"
mkdir -p "$SB/share/xfce4/panel/plugins"
for t in launcher tasklist systray clock; do touch "$SB/share/xfce4/panel/plugins/$t.desktop"; done

echo "-- logic"
python3 - > "$SB/out" 2>&1 <<'PY'
import importlib.util
spec = importlib.util.spec_from_file_location('guard', 'desktop/theme/panel-guard.py')
g = importlib.util.module_from_spec(spec); spec.loader.exec_module(g)
def check(cond, msg): print(('OK|' if cond else 'BAD|') + msg)
check(g.merge([20, 2, 6, 8], [2, 6, 8], [20]) == [20, 2, 6, 8], 'the first item goes back to the front')
check(g.merge([20, 2, 6, 8], [20, 8, 2], [6]) == [20, 8, 2, 6], 'items moved meanwhile keep their new order')
check(g.missing_items({'a': [1, 2], 'b': [3]}, {'a': [1], 'b': [3, 2]}) == {}, 'moving to another panel is not a removal')
check(g.missing_items({'a': [1, 2]}, {'a': [1, 5]}) == {'a': [2]}, 'a lost item is noticed')
check(g.missing_items({'a': [1], 'b': [3]}, {'a': [1]}) == {}, 'deleting a whole panel is left alone')
print('END')
PY
while IFS='|' read -r status msg; do
    case "$status" in OK) ok "$msg" ;; END) ;; *) bad "$status $msg" ;; esac
done < "$SB/out"
assert_contains "$SB/out" END "all checks ran"

if ! command -v dbus-run-session >/dev/null || ! command -v xfconf-query >/dev/null || ! python3 -c 'from gi.repository import Gio' 2>/dev/null; then
    echo "  skip (no dbus-run-session, xfconf or python3-gi: live part)"; finish; exit
fi

echo "-- live, on a private bus with its own xfconfd"
cat > "$SB/live.sh" <<'LIVE'
q() { xfconf-query -c xfce4-panel "$@"; }
ids() { q -p /panels/panel-1/plugin-ids | grep -E '^[0-9]+$' | paste -sd' '; }
set_ids() { local a=() i; for i in "$@"; do a+=(-t int -s "$i"); done; q -p /panels/panel-1/plugin-ids -n --force-array "${a[@]}"; }
wait_ids() { local i; for i in $(seq 40); do [ "$(ids)" = "$1" ] && return; sleep 0.2; done; }
P="$XDG_CONFIG_HOME/xfce4/panel"
mkdir -p "$P/launcher-20" "$P/launcher-21"
ln -s /x/start.desktop "$P/launcher-20/start.desktop"; ln -s /x/app.desktop "$P/launcher-21/app.desktop"
for t in 20:launcher 21:launcher 2:tasklist 6:systray 8:clock; do q -p "/plugins/plugin-${t%%:*}" -n -t string -s "${t#*:}"; done
q -p /plugins/plugin-20/items -n -a -t string -s start.desktop
q -p /plugins/plugin-21/items -n -a -t string -s app.desktop
q -p /plugins/plugin-8/mode -n -t uint -s 2
set_ids 20 21 2 6 8
# a deleted second panel left its list behind: item 8 is on both, item 11 no longer exists
q -p /panels -n -a -t int -s 1; q -p /panels/panel-2/plugin-ids -n -a -t int -s 11 -t int -s 8
python3 desktop/theme/panel-guard.py & guard=$!
sleep 1.5
# what the panel does on "Remove"
q -p /plugins/plugin-20 -r -R; rm -r "$P/launcher-20"; set_ids 21 2 6 8
wait_ids "20 21 2 6 8"
echo "start|$(ids)|$(q -p /plugins/plugin-20)|$(q -p /plugins/plugin-20/items | tail -1)|$(readlink "$P/launcher-20/start.desktop")"
sleep 2
q -p /plugins/plugin-8 -r -R; set_ids 20 21 2 6
wait_ids "20 21 2 6 8"
echo "clock|$(ids)|$(q -p /plugins/plugin-8/mode)"
sleep 2
q -p /plugins/plugin-9 -n -t string -s clock; set_ids 20 21 2 6 8 9; sleep 3
echo "added|$(ids)"
python3 - <<'PY'
import importlib.util
spec = importlib.util.spec_from_file_location('sm', 'desktop/theme/start-menu/easylinux-start-menu.py')
sm = importlib.util.module_from_spec(spec); spec.loader.exec_module(sm)
sm.unpin_from_taskbar('app.desktop')
PY
sleep 3
echo "unpin|$(ids)"
rm -f "$XDG_RUNTIME_DIR/easyset-panel-change"
set_ids 20; sleep 3
echo "layout|$(ids)"
kill $guard
LIVE
unset DBUS_SESSION_BUS_ADDRESS
dbus-run-session -- bash "$SB/live.sh" > "$SB/live" 2>&1
assert_contains "$SB/live" "start|20 21 2 6 8|launcher|start.desktop|/x/start.desktop" "a removed Start button is back in its place, with its files"
assert_contains "$SB/live" "clock|20 21 2 6 8|2" "a removed clock is back with its settings"
assert_contains "$SB/live" "added|20 21 2 6 8 9" "adding an item still works"
assert_contains "$SB/live" "unpin|20 2 6 8 9" "Unpin from taskbar takes the app off for good"
assert_contains "$SB/live" "layout|20" "loading another layout is not undone"
finish
