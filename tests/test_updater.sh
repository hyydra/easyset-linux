#!/usr/bin/env bash
# easylinux self-update check (sandboxed, offline, no root).
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
command -v python3 >/dev/null || { echo "  skip (python3 not installed)"; exit 0; }
sandbox
export PYTHONDONTWRITEBYTECODE=1
UPD="$TEST_ROOT/desktop/update/easylinux-update.py"
python3 -m py_compile "$UPD"; assert_eq "$?" 0 "update script syntax"

echo "-- update check logic (no network)"
UPD_PY="$UPD" SB_DIR="$SB" python3 - > "$SB/out" 2>&1 <<'PY'
import importlib.util, json, os, sys
from pathlib import Path
sb = Path(os.environ['SB_DIR'])
os.environ['XDG_CONFIG_HOME'] = str(sb / 'cfg'); os.environ['XDG_STATE_HOME'] = str(sb / 'state')
spec = importlib.util.spec_from_file_location('upd', os.environ['UPD_PY']); u = importlib.util.module_from_spec(spec); spec.loader.exec_module(u)
def check(c, m): print(('OK' if c else 'BAD') + '|' + m)

check(u.parse_version('v0.4.1') == (0, 4, 1) and u.parse_version('easyset linux v0.10.0') == (0, 10, 0), 'parses tags and release names')
check(u.parse_version('nonsense') is None, 'no number -> None')
check(u.is_newer('0.10.0', '0.9.9') and not u.is_newer('0.4.1', '0.4.1') and not u.is_newer('0.3.0', '0.4.1'), 'numeric (not text) comparison')
check(not u.is_newer('0.5.0', None), 'unknown installed version never claims an update')

rel = [{'tag_name': 'v0.4.0', 'html_url': 'u0', 'draft': False},
       {'tag_name': 'v0.5.0', 'html_url': 'u5', 'draft': False, 'prerelease': True},
       {'tag_name': 'v0.9.0', 'html_url': 'u9', 'draft': True},
       'junk']
best = u.pick_latest(rel)
check(best and best['version'] == '0.5.0' and best['url'] == 'u5', 'highest published release wins, drafts ignored')
check(u.pick_latest([]) is None and u.pick_latest('x') is None, 'empty / bad API answer is None')

u.installed_version = lambda: '0.4.1'
calls = []
def fetch(): calls.append(1); return rel
r = u.check(fetch=fetch, now=1000.0)
check(r and r['newer'] and r['latest'] == '0.5.0' and r['installed'] == '0.4.1', 'newer release detected')
u.check(fetch=fetch, now=1000.0 + 3600)
check(len(calls) == 1, 'second check within 6 h does not hit the network')
u.check(fetch=fetch, now=1000.0 + 7 * 3600)
check(len(calls) == 2, 'checks again after 6 h')
def offline(): raise OSError('offline')
check(u.check(force=True, fetch=offline, now=99999.0) is None, 'offline: no result, no crash')

# switch off: no check at all
(sb / 'cfg' / 'easylinux').mkdir(parents=True, exist_ok=True)
(sb / 'cfg' / 'easylinux' / 'settings.json').write_text('{"check_easylinux_updates": false}')
n = len(calls)
check(u.check(fetch=fetch, now=99999999.0) is None and len(calls) == n, 'switch off: nothing is checked')
check(u.load_settings()['check_easylinux_updates'] is False, 'switch off is read')
(sb / 'cfg' / 'easylinux' / 'settings.json').write_text('{')
check(u.load_settings()['check_easylinux_updates'] is True, 'check is on by default (broken file)')

# popups: a Dismiss button, or a plain popup where notify-send has no buttons (libnotify before 0.8)
real_run, real_popen, real_which = u.subprocess.run, u.subprocess.Popen, u.shutil.which
sent, helptext = [], ['  -A, --action=[NAME=]Text']
def fake_run(cmd, **kw):
    if '--help' not in cmd: sent.append(cmd)
    return u.subprocess.CompletedProcess(cmd, 0, stdout=helptext[0] if '--help' in cmd else 'update\n')
u.subprocess.run, u.subprocess.Popen, u.shutil.which = fake_run, lambda cmd, **kw: sent.append(cmd), lambda n: '/usr/bin/' + n
u.notify('T', 'B')
check('dismiss=Dismiss' in sent[-1], 'a message popup has a Dismiss button')
check(u.notify('T', 'B', {'update': 'Update now', 'later': 'Later'}) == 'update' and 'later=Later' in sent[-1], 'the update popup returns the clicked button')
helptext[0] = ''
u.notify('T', 'B')
check('-A' not in sent[-1] and sent[-1][-2:] == ['T', 'B'], 'old notify-send: plain popup')
check(u.notify('T', 'B', {'update': 'Update now'}) is None and '-A' not in sent[-1] and 'easylinux-update apply' in sent[-1][-1], 'old notify-send: the update popup says which command to run')
u.subprocess.run, u.subprocess.Popen, u.shutil.which = real_run, real_popen, real_which

# notified once per version
(sb / 'cfg' / 'easylinux' / 'settings.json').write_text('{}')
shown = []
u.notify = lambda t, b, a=None: (shown.append(t), 'later')[1]
u.save_state({})
u.updates_itself = lambda: True
u.check(force=True, announce=True, fetch=fetch, now=4.0)
check(not shown, 'no question when the package updates itself')
(sb / 'state' / 'easylinux' / 'applied').write_text('0.4.0\n')
u.check(force=True, announce=True, fetch=fetch, now=4.0); u.check(force=True, announce=True, fetch=fetch, now=4.5)
check(len(shown) == 1, 'an update that waits for the next login is announced once')
(sb / 'state' / 'easylinux' / 'applied').write_text('0.4.1\n')
u.save_state({}); shown.clear()
u.check(force=True, announce=True, fetch=fetch, now=4.0)
check(not shown, 'and not when it is already applied')
u.updates_itself = lambda: False
u.check(force=True, announce=True, fetch=fetch, now=5.0)
u.check(force=True, announce=True, fetch=fetch, now=6.0)
check(len(shown) == 1, 'the same new version is announced only once')

# apply without a known channel never runs anything
u.from_apt_repo = lambda: False
u.source_clone = lambda: None
import contextlib, io
with contextlib.redirect_stdout(io.StringIO()):
    res = u.apply()
check(res is False, 'unknown install channel: apply does nothing')

# apt channel: "Updated" only when the installed version really changed
u.from_apt_repo = lambda: True
u.shutil.which = lambda name: '/usr/bin/' + name
told = []
u.notify = lambda t, b, a=None: told.append(b)
def apt_run(before, after, ok=True):
    """apply() with apt going from version before to after, when 0.5.0 was announced."""
    cur = {'v': before}
    u.installed_version = lambda: cur['v']
    def run(cmd, **kw):
        cur['v'] = after
        return ok
    u._run = run
    u.save_state({'checked': 5.0, 'latest': '0.5.0', 'notified': '0.5.0'})
    told.clear()
    return u.apply()
check(apt_run('0.4.1', '0.5.0') is True and told == ['Updated to 0.5.0. Log out and in to use everything.'], 'apt update that worked is reported')
check(u.load_state().get('notified') == '0.5.0', 'after an update the version is not announced again')
check(apt_run('0.4.1', '0.4.1') is False and 'not in the apt repo yet' in told[0], 'apt has no newer version yet: says so, not "Updated"')
check('notified' not in u.load_state(), 'and the version is announced again at the next check')
check(apt_run('0.5.0', '0.5.0') is True and 'already up to date' in told[0], 'nothing newer to install: already up to date')
check(apt_run('0.4.1', '0.4.1', ok=False) is False and 'did not finish' in told[0], 'a failed update is reported')
PY
while IFS='|' read -r status msg; do
    if [ "$status" = "OK" ]; then ok "$msg"; else bad "$msg"; fi
done < "$SB/out"
assert_contains "$SB/out" "OK|unknown install channel" "all python assertions ran"

echo "-- installer"
bash "$TEST_ROOT/desktop/update/install.sh" > "$SB/inst" 2>&1; assert_eq "$?" 0 "installer succeeds"
if cmp -s "$UPD" "$HOME/.local/bin/easylinux-update" && [ -x "$HOME/.local/bin/easylinux-update" ]; then ok "command installed"; else bad "command installed"; fi
printf '#!/bin/sh\nexit 0\n' > "$SB/bin/xfconf-query"; chmod +x "$SB/bin/xfconf-query"
PATH="$SB/bin:$PATH" bash "$TEST_ROOT/install.sh" --dry-run --user > "$SB/dry" 2>&1
assert_contains "$SB/dry" "would run: bash desktop/update/install.sh" "part of easyset --user"
finish
