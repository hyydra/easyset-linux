#!/usr/bin/env python3
"""easylinux self-update (per user). Never installs anything without a click or an explicit command;
the installed package updates itself, see auto-update.sh. This one then only says when to log in again.

  easylinux-update check [--notify] [--force]   is a newer release on GitHub? (max. once per 6 h)
  easylinux-update apply                        update now (asks for the administrator password if needed)
  easylinux-update status                       installed and latest version

How it updates, safest channel first:
  1. installed from the signed apt repo  -> apt-get install --only-upgrade easyset   (pkexec)
  2. a git clone (the installer records where) -> git pull --ff-only, then install.sh --user
  Otherwise it only tells you where to get the release. Nothing downloaded is run directly.

Switch: "check_easylinux_updates" in ~/.config/easylinux/settings.json (default: on).
"""
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import time
import urllib.request

REPO = 'hyydra/easyset-linux'
API = 'https://api.github.com/repos/%s/releases?per_page=10' % REPO
RELEASES_URL = 'https://github.com/%s/releases' % REPO
CONF_DIR = Path(os.environ.get('XDG_CONFIG_HOME') or Path.home() / '.config') / 'easylinux'
STATE_DIR = Path(os.environ.get('XDG_STATE_HOME') or Path.home() / '.local/state') / 'easylinux'
SETTINGS = CONF_DIR / 'settings.json'
SOURCE_FILE = CONF_DIR / 'source'          # written by install.sh: path of the git clone, if any
STATE = STATE_DIR / 'update.json'
CHECK_EVERY = 6 * 3600


def parse_version(text):
    """'v0.4.1' / 'easyset linux v0.10.0' -> (0, 4, 1); None if there is no number."""
    m = re.search(r'(\d+)\.(\d+)(?:\.(\d+))?', text or '')
    return tuple(int(x or 0) for x in m.groups()) if m else None


def is_newer(latest, installed):
    a, b = parse_version(latest), parse_version(installed)
    return bool(a and b and a > b)


def pick_latest(releases):
    """Highest version among published (non-draft) releases; pre-releases count (all are today)."""
    best = None
    for r in releases if isinstance(releases, list) else []:
        if not isinstance(r, dict) or r.get('draft'):
            continue
        v = parse_version(r.get('tag_name') or r.get('name'))
        if v and (best is None or v > best[0]):
            best = (v, r.get('tag_name') or r.get('name'), r.get('html_url') or RELEASES_URL)
    return best and {'version': '.'.join(map(str, best[0])), 'tag': best[1], 'url': best[2]}


def fetch_releases(timeout=10):
    req = urllib.request.Request(API, headers={'Accept': 'application/vnd.github+json',
                                               'User-Agent': 'easylinux-update'})
    with urllib.request.urlopen(req, timeout=timeout) as r:
        return json.loads(r.read().decode('utf-8'))


def load_settings():
    try:
        d = json.loads(SETTINGS.read_text())
        v = d.get('check_easylinux_updates', True)
        return {'check_easylinux_updates': v if isinstance(v, bool) else True}
    except Exception:
        return {'check_easylinux_updates': True}


def load_state():
    try:
        d = json.loads(STATE.read_text())
        return d if isinstance(d, dict) else {}
    except Exception:
        return {}


def save_state(d):
    STATE_DIR.mkdir(parents=True, exist_ok=True)
    tmp = STATE.with_suffix('.tmp')
    tmp.write_text(json.dumps(d, indent=2) + '\n')
    tmp.replace(STATE)


def source_clone():
    try:
        p = Path(SOURCE_FILE.read_text().strip())
        return p if (p / '.git').exists() and (p / 'install.sh').exists() else None
    except Exception:
        return None


def installed_version():
    exe = shutil.which('easyset')
    if exe:
        try:
            out = subprocess.run([exe, '--version'], capture_output=True, text=True, timeout=10).stdout
            if parse_version(out):
                return out.strip()
        except Exception:
            pass
    clone = source_clone()
    if clone and (clone / 'VERSION').exists():
        return (clone / 'VERSION').read_text().strip()
    return None


def from_apt_repo():
    """True when the installed easyset package comes from the easylinux apt repo."""
    if not shutil.which('apt-cache'):
        return False
    try:
        out = subprocess.run(['apt-cache', 'policy', 'easyset'], capture_output=True, text=True, timeout=20).stdout
    except Exception:
        return False
    return 'hyydra.github.io/easyset-linux' in out


def updates_itself():
    """True when the package installs new versions by itself (auto-update.sh): no need to ask."""
    if not shutil.which('systemctl'):
        return False
    try:
        return subprocess.run(['systemctl', 'is-enabled', '--quiet', 'easyset-update.timer'], timeout=10).returncode == 0
    except Exception:
        return False


def waiting_for_login(installed):
    """True when a newer version is installed than the one applied to this user at login."""
    try:
        return is_newer(installed, (STATE.parent / 'applied').read_text().strip())
    except OSError:
        return False


def notify(title, body, actions=None):
    """Desktop notification. With actions ({key: label}) waits for a click and returns the key;
    without, it has a Dismiss button. notify-send before 0.8 has no buttons: a plain popup then."""
    exe = shutil.which('notify-send')
    if not exe:
        return None
    cmd = [exe, '-a', 'easylinux', '-i', 'software-update-available']
    try:
        usage = subprocess.run([exe, '--help'], capture_output=True, text=True, timeout=15).stdout
        if '--action' not in usage:
            if actions:
                body += ' To update, run: easylinux-update apply'
            subprocess.run(cmd + [title, body], capture_output=True, timeout=15)
            return None
        if not actions:
            # it runs until the popup is closed, so do not wait for it
            subprocess.Popen(cmd + ['-A', 'dismiss=Dismiss', title, body], stdin=subprocess.DEVNULL,
                             stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)
            return None
        for k, label in actions.items():
            cmd += ['-A', '%s=%s' % (k, label)]
        r = subprocess.run(cmd + ['--wait', '-t', '0', title, body], capture_output=True, text=True, timeout=900)
        return r.stdout.strip()
    except Exception:
        return None


def check(force=False, announce=False, fetch=fetch_releases, now=None):
    """Returns {'installed','latest','newer','url'} or None when the check is off / not due / offline."""
    now = now if now is not None else time.time()
    if not load_settings()['check_easylinux_updates'] and not force:
        return None
    state = load_state()
    if not force and now - float(state.get('checked', 0)) < CHECK_EVERY and state.get('latest'):
        latest = {'version': state['latest'], 'url': state.get('url', RELEASES_URL)}
    else:
        try:
            latest = pick_latest(fetch())
        except Exception:
            return None                                  # offline or rate limited: try again later
        if not latest:
            return None
        state.update({'checked': now, 'latest': latest['version'], 'url': latest['url']})
        save_state(state)
    installed = installed_version()
    newer = is_newer(latest['version'], installed)
    result = {'installed': installed, 'latest': latest['version'], 'newer': newer, 'url': latest['url']}
    if announce and waiting_for_login(installed) and state.get('login_notified') != installed:
        state['login_notified'] = installed
        save_state(state)
        notify('easylinux', 'Updated to %s. Log out and in to use everything.' % installed)
    if announce and newer and state.get('notified') != latest['version'] and not updates_itself():
        state['notified'] = latest['version']
        save_state(state)
        choice = notify('easylinux %s is available' % latest['version'],
                        'You have %s. Update now?' % (installed or 'an unknown version'),
                        {'update': 'Update now', 'later': 'Later'})
        if choice == 'update':
            apply()
    return result


def _run(cmd, **kw):
    return subprocess.run(cmd, **kw).returncode == 0


def apply():
    """Update through the safest channel available. Returns True on success."""
    if from_apt_repo():
        pkexec = shutil.which('pkexec')
        if not pkexec:
            print('The administrator prompt (pkexec) is not installed. Run: sudo apt update && sudo apt install --only-upgrade easyset')
            return False
        before = installed_version()
        ok = _run([pkexec, '--disable-internal-agent', 'sh', '-c',
                   'apt-get update && DEBIAN_FRONTEND=noninteractive apt-get install --only-upgrade -y '
                   '-o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold easyset'])
        if not ok:
            notify('easylinux', 'The update did not finish. Nothing was changed by easylinux.')
            return False
        # apt also succeeds when it has nothing newer: look at what is installed now
        after = installed_version()
        state = load_state()
        if is_newer(after, before):
            notify('easylinux', 'Updated to %s. Log out and in to use everything.' % after)
        elif is_newer(state.get('latest'), after):
            state.pop('notified', None)                  # announce it again at the next check
            save_state(state)
            notify('easylinux', '%s is not in the apt repo yet. You will be asked again later.' % state['latest'])
            return False
        else:
            notify('easylinux', 'easyset is already up to date.')
        return True
    clone = source_clone()
    if clone:
        if subprocess.run(['git', '-C', str(clone), 'status', '--porcelain', '--untracked-files=no'],
                          capture_output=True, text=True).stdout.strip():
            print('%s has uncommitted changes: not updating it. Commit or stash them first.' % clone)
            return False
        ok = _run(['git', '-C', str(clone), 'pull', '--ff-only']) and _run(['bash', str(clone / 'install.sh'), '--user'])
        notify('easylinux', 'Updated from %s. Log out and in to use everything.' % clone if ok
               else 'The update did not finish (git pull needs a clean fast-forward).')
        return ok
    print('This copy of easylinux was not installed from the apt repo or a git clone.')
    print('Get the latest release from %s' % RELEASES_URL)
    return False


def main(argv):
    cmd = argv[1] if len(argv) > 1 else 'status'
    flags = set(argv[2:])
    if cmd == 'check':
        r = check(force='--force' in flags, announce='--notify' in flags)
        if r is None:
            print('No check done (turned off, not due yet, or offline).')
            return 0
        print('installed: %s   latest: %s   %s' % (r['installed'] or '?', r['latest'],
              'UPDATE AVAILABLE' if r['newer'] else 'up to date'))
        return 0
    if cmd == 'apply':
        return 0 if apply() else 1
    if cmd == 'status':
        r = check(force=True)
        if r is None:
            print('installed: %s   latest: unknown (offline?)' % (installed_version() or '?'))
        else:
            print('installed: %s   latest: %s' % (r['installed'] or '?', r['latest']))
        return 0
    print(__doc__)
    return 2


if __name__ == '__main__':
    sys.exit(main(sys.argv))
