#!/usr/bin/env bash
# Start menu Windows-style Recent section logic (sandboxed, headless-safe).
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
command -v python3 >/dev/null || { echo "  skip (python3 not installed)"; exit 0; }
sandbox

SM="$TEST_ROOT/desktop/theme/start-menu/easylinux-start-menu.py"
export PYTHONDONTWRITEBYTECODE=1

python3 -m py_compile "$SM" 2>/dev/null
assert_eq "$?" 0 "start menu python syntax"

echo "-- Windows-style Recent logic"
SM_PATH="$SM" SB_DIR="$SB" python3 - > "$SB/out" 2>&1 <<'PY'
import importlib.util
import os
from pathlib import Path
import time

spec = importlib.util.spec_from_file_location('start_menu', os.environ['SM_PATH'])
sm = importlib.util.module_from_spec(spec)
spec.loader.exec_module(sm)

sb = Path(os.environ['SB_DIR'])
now = 1750000000.0

def check(cond, msg):
    print(f"{'OK' if cond else 'BAD'}|{msg}")

# 1. Relative time formatting
check(sm.format_relative_time(now - 20, now=now) == 'Just now', 'under 1m -> Just now')
check(sm.format_relative_time(now - 300, now=now) == '5m ago', '5 minutes -> 5m ago')
check(sm.format_relative_time(now - 7200, now=now) == '2h ago', '2 hours -> 2h ago')
check(sm.format_relative_time(now - 86400, now=now) == 'Yesterday', 'previous day -> Yesterday')
check(sm.format_relative_time(now - 500, now=now, reason='added') == 'Recently added', 'added reason -> Recently added')
check(sm.format_relative_time(0, now=now) == 'Recently used', 'zero ts -> Recently used')

# 2. Load apps from sandbox .desktop directory
app_dir = sb / 'apps'
app_dir.mkdir(parents=True)
def write_desktop(fname, name, exec_cmd, wm_class='', mtime=None):
    p = app_dir / fname
    lines = [
        '[Desktop Entry]',
        'Type=Application',
        f'Name={name}',
        f'Exec={exec_cmd}',
        'Icon=application-x-executable',
    ]
    if wm_class:
        lines.append(f'StartupWMClass={wm_class}')
    p.write_text('\n'.join(lines) + '\n')
    if mtime is not None:
        os.utime(p, (mtime, mtime))
    return p

write_desktop('google-chrome.desktop', 'Google Chrome', '/usr/bin/google-chrome-stable %U', 'google-chrome', now - 40 * 86400)
write_desktop('org.xfce.mousepad.desktop', 'Mousepad', 'mousepad %F', 'mousepad', now - 40 * 86400)
write_desktop('new-tool.desktop', 'New Tool', '/usr/bin/new-tool', '', now - 3600)
write_desktop('xfce4-terminal.desktop', 'Terminal', 'xfce4-terminal', 'xfce4-terminal', now - 40 * 86400)

apps = sm.load_apps([app_dir])
check(len(apps) == 4, 'loaded 4 sandbox apps')
check(sm.match_app(apps, wm_class='google-chrome.Google-chrome') == 'google-chrome.desktop', 'matches StartupWMClass')
check(sm.match_app(apps, wm_class='mousepad.Mousepad') == 'org.xfce.mousepad.desktop', 'matches reverse-DNS desktop stem')
check(sm.match_app(apps, exec_name='/usr/bin/google-chrome-stable') == 'google-chrome.desktop', 'matches Exec binary')
check(sm.match_app(apps, wm_class='xfce4-panel.Xfce4-panel') is None, 'ignores panel window class')

# 3. wmctrl running-window detection excludes desktop -1 panels
wm_out = (
    "0x01000001 -1 100 xfce4-panel.Xfce4-panel host panel\n"
    "0x01000002  0 999999 google-chrome.Google-chrome host Chrome\n"
    "0x01000003  0 999998 xfce4-terminal.Xfce4-terminal host Term\n"
)
running = sm.detect_running_apps(apps, wmctrl_output=wm_out)
check('google-chrome.desktop' in running and 'xfce4-terminal.desktop' in running, 'detects open user apps')
check(len(running) == 2, 'ignores desktop -1 panel windows')

# 4. Bulk OS install guard for recently added apps
bulk_dir = sb / 'bulk_apps'
bulk_dir.mkdir()
for i in range(18):
    p = bulk_dir / f'pkg-{i}.desktop'
    p.write_text(f'[Desktop Entry]\nType=Application\nName=Pkg {i}\nExec=pkg-{i}\n')
    os.utime(p, (now - 1000, now - 1000))
p_solo = bulk_dir / 'solo.desktop'
p_solo.write_text('[Desktop Entry]\nType=Application\nName=Solo App\nExec=solo\n')
os.utime(p_solo, (now - 300, now - 300))
bulk_apps = sm.load_apps([bulk_dir])
added = sm.recent_added_apps(bulk_apps, now=now)
check([a for a, _ in added] == ['solo.desktop'], 'bulk-install guard skips 18-file batch and keeps single new app')

# 5. XBEL parsing: keeps existing files, skips missing/hidden/tmp, extracts app events
from datetime import datetime, timezone
def iso(ts):
    return datetime.fromtimestamp(ts, tz=timezone.utc).strftime('%Y-%m-%dT%H:%M:%SZ')

# Verify /tmp filtering works by default, then allow sandbox under /tmp while still filtering /var/tmp
check(sm._is_hidden_or_temp_path('/tmp/scratch.txt'), 'default filter skips /tmp files')
sm.TEMP_PREFIXES = ('/var/tmp/',)

docs = sb / 'Documents'
proj = sb / 'Projects'
docs.mkdir(); proj.mkdir()
f1 = docs / 'notes.md'
f2 = proj / 'notes.md'
f3 = docs / 'My Report.pdf'
f_gone = docs / 'deleted.txt'
f_hidden = sb / '.secret' / 'hidden.txt'
f_hidden.parent.mkdir()
f1.write_text('a'); f2.write_text('b'); f3.write_text('c'); f_hidden.write_text('x')

xbel = sb / 'recently-used.xbel'
xbel.write_text(f'''<?xml version="1.0" encoding="UTF-8"?>
<xbel version="1.0"
      xmlns:bookmark="http://www.freedesktop.org/standards/desktop-bookmarks"
      xmlns:mime="http://www.freedesktop.org/standards/shared-mime-info">
  <bookmark href="file://{f1}" added="{iso(now - 1800)}" modified="{iso(now - 1200)}" visited="{iso(now - 900)}">
    <info><metadata owner="http://freedesktop.org">
      <mime:mime-type type="text/markdown"/>
      <bookmark:applications>
        <bookmark:application name="mousepad" exec="mousepad %u" modified="{iso(now - 900)}" count="1"/>
      </bookmark:applications>
    </metadata></info>
  </bookmark>
  <bookmark href="file://{f2}" added="{iso(now - 2400)}" modified="{iso(now - 2400)}" visited="{iso(now - 2400)}"/>
  <bookmark href="file://{docs}/My%20Report.pdf" visited="{iso(now - 600)}"/>
  <bookmark href="file://{f_gone}" visited="{iso(now - 300)}"/>
  <bookmark href="file://{f_hidden}" visited="{iso(now - 300)}"/>
  <bookmark href="file:///var/tmp/temp.txt" visited="{iso(now - 300)}"/>
</xbel>
''')
xfiles, xapps = sm.parse_xbel([xbel])
check(str(f1.resolve()) in xfiles and str(f2.resolve()) in xfiles, 'parses existing XBEL files')
check(str(f3.resolve()) in xfiles, 'decodes percent-encoded file names')
check(str(f_gone) not in xfiles, 'drops deleted files automatically')
check(str(f_hidden.resolve()) not in xfiles, 'skips hidden dot-directory files')
check(len(xapps) == 1 and xapps[0]['name'] == 'mousepad', 'extracts bookmark application event')

# 6. Full sync + build_recent_items + Windows update rules
conf = sm.load_conf(sb / 'start-menu.json')
changed, xfiles = sm.sync_recent_state(conf, apps, xbel_paths=[xbel], running_apps={'google-chrome.desktop': now - 120}, whisker_ids=[])
check(changed, 'sync detects new recent app activity')
check('org.xfce.mousepad.desktop' in conf['recent_apps'], 'sync records app from XBEL bookmark')
check('google-chrome.desktop' in conf['recent_apps'], 'sync records running GUI app')

items = sm.build_recent_items(conf, apps, xbel_files=xfiles, now=now)
keys = [it['key'] for it in items]
check(keys[0] == 'app:google-chrome.desktop', 'most recent item is first')
new_tool_item = next(it for it in items if it['key'] == 'app:new-tool.desktop')
check(new_tool_item['subtitle'] == 'Recently added', 'unlaunched new app says Recently added')

# Duplicate file names disambiguated by parent folder
notes_items = [it for it in items if it['name'] == 'notes.md']
check(len(notes_items) == 2 and any('Documents' in it['subtitle'] for it in notes_items) and any('Projects' in it['subtitle'] for it in notes_items),
      'duplicate file basenames show parent folder')

# Launching the newly installed app transitions it from Recently added -> Just now at top
sm.record_app_launch(conf, 'new-tool.desktop', now=now)
items2 = sm.build_recent_items(conf, apps, xbel_files=xfiles, now=now)
check(items2[0]['key'] == 'app:new-tool.desktop' and items2[0]['subtitle'] == 'Just now',
      'launching new app moves it to top as Just now')

# Removing an item hides it; reopening later with a newer timestamp brings it back
sm.hide_recent_item(conf, items2[0], now=now + 10)
items3 = sm.build_recent_items(conf, apps, xbel_files=xfiles, now=now + 15)
check(all(it['key'] != 'app:new-tool.desktop' for it in items3), 'Remove from list hides item')

sm.record_app_launch(conf, 'new-tool.desktop', now=now + 20)
items4 = sm.build_recent_items(conf, apps, xbel_files=xfiles, now=now + 25)
check(items4[0]['key'] == 'app:new-tool.desktop', 'reopening dismissed item brings it back')

# Deleting a tracked file removes it on next sync/build
sm.record_file_open(conf, str(f3), now=now + 30)
items5 = sm.build_recent_items(conf, apps, xbel_files=xfiles, now=now + 35)
check(items5[0]['key'] == f'file:{f3.resolve()}', 'opening a file moves it to top')
f3.unlink()
sm.sync_recent_state(conf, apps, xbel_paths=[xbel], running_apps={}, whisker_ids=[])
items6 = sm.build_recent_items(conf, apps, xbel_files=sm.parse_xbel([xbel])[0], now=now + 40)
check(all(it['key'] != f'file:{f3.resolve()}' for it in items6), 'deleted file automatically vanishes from Recent')

# Window placement: the menu stays inside the work area (screen minus panel), above the taskbar
x, y, w, h = sm.fit_menu_geometry(0, 0, 1280, 671)   # X280 at 1280x720 with a 49 px bottom panel
check(y + h <= 671, 'menu bottom edge stays above the bottom panel')
check(y >= 0 and x >= 0 and x + w <= 1280, 'menu stays inside the work area')
x, y, w, h = sm.fit_menu_geometry(0, 0, 1920, 1032)
check((w, h) == (700, 620) and y + h <= 1032, 'menu keeps its normal size on a big screen')
x, y, w, h = sm.fit_menu_geometry(0, 40, 500, 400)   # small screen, panel on top
check(y >= 40 and y + h <= 440 and w <= 500 and h <= 400, 'menu shrinks to fit a small work area')

# Pin to taskbar helpers (pure parsing and ordering; the xfconf calls are not run here)
check(sm.parse_xfconf_ints('Value is an array with 3 items:\n\n1\n20\n2\n') == [1, 20, 2], 'xfconf int array is parsed')
check(sm.parse_xfconf_strings('Value is an array with 2 items:\n\na.desktop\nb.desktop\n') == ['a.desktop', 'b.desktop'], 'xfconf string array is parsed')
check(sm.parse_xfconf_strings('only.desktop\n') == ['only.desktop'], 'single xfconf string is parsed')
check(sm.insert_before([1, 20, 2, 3], 21, 2) == [1, 20, 21, 2, 3], 'new launcher goes before the window list')
check(sm.insert_before([1, 20, 2], 21, None) == [21, 1, 20, 2], 'new launcher goes first without a window list')
check(sm.insert_before([1, 21, 2], 21, 2) == [1, 21, 2], 'inserting twice does not duplicate the plugin')
PY

while IFS='|' read -r status msg; do
    if [ "$status" = "OK" ]; then ok "$msg"; else bad "$msg"; fi
done < "$SB/out"
assert_contains "$SB/out" "OK|deleted file automatically vanishes from Recent" "all python assertions ran"

echo "-- the installer replaces a running menu, but the background timer leaves it alone"
# stand-ins: no real panel, Python or menu is touched
printf '#!/bin/sh\nexit 0\n' > "$SB/bin/xfconf-query"; cp "$SB/bin/xfconf-query" "$SB/bin/xfce4-panel"
printf '#!/bin/sh\ncase "$*" in *--daemon*) echo started >> "%s/daemon" ;; esac\n' "$SB" > "$SB/bin/python3"
chmod +x "$SB/bin/xfconf-query" "$SB/bin/xfce4-panel" "$SB/bin/python3"
install_menu() { env -u ES_TEST DISPLAY=:99 PATH="$SB/bin:$PATH" "$@" bash "$TEST_ROOT/desktop/theme/start-menu/install.sh" >/dev/null 2>&1; }
bash -c 'exec -a easylinux-start-menu sleep 60' & MENU=$!
trap 'kill "$MENU" 2>/dev/null; rm -rf "$SB"' EXIT
echo "$MENU" > "$XDG_RUNTIME_DIR/easylinux-start-menu.pid"
for _ in $(seq 50); do grep -aq easylinux-start-menu "/proc/$MENU/cmdline" && break; sleep 0.1; done
: > "$SB/daemon"
install_menu ES_NO_RESTART=1; assert_eq "$?" 0 "timer run succeeds"
sleep 1   # a wrongly started menu would show up by now
if kill -0 "$MENU" 2>/dev/null; then ok "timer run keeps the running menu"; else bad "timer run keeps the running menu"; fi
assert_eq "$(wc -l < "$SB/daemon" | tr -d ' ')" 0 "timer run starts no menu (systemd would stop it with the service)"
install_menu; assert_eq "$?" 0 "normal install succeeds"
for _ in $(seq 50); do [ -s "$SB/daemon" ] && break; sleep 0.1; done
if kill -0 "$MENU" 2>/dev/null; then bad "normal install stops the old menu"; else ok "normal install stops the old menu"; fi
assert_eq "$(wc -l < "$SB/daemon" | tr -d ' ')" 1 "normal install starts the resident menu"

finish
